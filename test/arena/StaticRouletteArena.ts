import { FhevmType } from "@fhevm/mock-utils";
import { time } from "@nomicfoundation/hardhat-network-helpers";
import { expect } from "chai";
import { ethers, fhevm } from "hardhat";

import type { StaticRouletteArena } from "../../types";
import { approveGame, confirmed, decryptPending, Item, Pending } from "../duel-client";
import { deployEconomy, expandSeed, expectDenied, measureHcu } from "../duel-fixture";

const CHIP = 1_000_000n;
const Status = { Playing: 1n, Finished: 2n, Waiting: 4n, Cancelled: 5n };

async function setup(fixtureSeed?: bigint) {
  const [host, guest, hostSession, guestSession, keeper, newcomer] = await ethers.getSigners();
  const { chips, leaderboard } = await deployEconomy();
  const arena: StaticRouletteArena =
    fixtureSeed === undefined
      ? await ethers.deployContract("StaticRouletteArena", [await chips.getAddress(), await leaderboard.getAddress()])
      : await ethers.deployContract("StaticRouletteArenaHarness", [
          await chips.getAddress(),
          await leaderboard.getAddress(),
          fixtureSeed,
        ]);
  const address = await arena.getAddress();
  const token = await chips.getAddress();
  const pve = await ethers.deployContract("StaticRoulette", [token, await leaderboard.getAddress()]);
  await confirmed(leaderboard.configureWriters(pve, arena));
  for (const owner of [host, guest, newcomer]) await approveGame(token, address, owner);

  const balance = async (owner: typeof host) =>
    fhevm.userDecryptEuint(FhevmType.euint64, await chips.confidentialBalanceOf(owner.address), token, owner);

  return { arena, chips, leaderboard, host, guest, hostSession, guestSession, keeper, newcomer, address, balance };
}

async function resolve(arena: StaticRouletteArena, id: bigint) {
  const { cleartexts, proof } = await decryptPending(arena, id);
  return arena.resolve(id, cleartexts, proof);
}

describe("StaticRoulette Arena", function () {
  before(function () {
    if (!fhevm.isMock) this.skip();
  });

  it("rejects public and private deposits when the leaderboard belongs to another Arena", async function () {
    const { chips, leaderboard, host, hostSession } = await setup();
    const token = await chips.getAddress();
    const arena = await ethers.deployContract("StaticRouletteArena", [token, await leaderboard.getAddress()]);
    await confirmed(chips.faucet());
    await approveGame(token, await arena.getAddress(), host);

    const balance = await chips.confidentialBalanceOf(host.address);
    await expect(arena.enterQueue(1, hostSession.address)).to.be.revertedWithCustomError(
      arena,
      "InvalidLeaderboardWriter",
    );
    await expect(arena.createPrivate(1, hostSession.address)).to.be.revertedWithCustomError(
      arena,
      "InvalidLeaderboardWriter",
    );
    expect(await chips.confidentialBalanceOf(host.address)).to.equal(balance);
    expect(await arena.currentGameOf(host.address)).to.equal(0n);
    expect(await arena.waitingGameByTier(1)).to.equal(0n);
  });

  it("matches the waiting game of the chosen tier and rejects duplicate owners and shared sessions", async function () {
    const { arena, host, guest, hostSession, guestSession, keeper, newcomer, chips, balance } = await setup();
    await confirmed(chips.connect(host).faucet());
    await confirmed(chips.connect(newcomer).faucet());
    await expect(arena.enterQueue(4, hostSession.address)).to.be.revertedWithCustomError(arena, "InvalidTier");
    await expect(arena.enterQueue(1, ethers.ZeroAddress)).to.be.revertedWithCustomError(arena, "InvalidSession");
    await expect(arena.enterQueue(1, hostSession.address))
      .to.emit(arena, "GameCreated")
      .withArgs(1n, host.address, hostSession.address);
    const waiting = await arena.getGame(1n);
    expect([waiting.status, waiting.deadline]).to.deep.equal([Status.Waiting, 0n]);
    expect(await balance(host)).to.equal(990n * CHIP);
    await expect(arena.enterQueue(1, hostSession.address)).to.be.revertedWithCustomError(arena, "AlreadyInGame");
    await expect(arena.createPrivate(1, hostSession.address)).to.be.revertedWithCustomError(arena, "AlreadyInGame");
    await expect(arena.connect(guest).joinPrivate(1n, guestSession.address)).to.be.revertedWithCustomError(
      arena,
      "NotPrivateGame",
    );
    await expect(arena.connect(guest).enterQueue(1, hostSession.address)).to.be.revertedWithCustomError(
      arena,
      "SharedSession",
    );
    measureHcu(
      "Arena queue, funded host deposit",
      await confirmed(arena.connect(newcomer).enterQueue(2, keeper.address)),
    );
    expect(await arena.waitingGameByTier(1)).to.equal(1n);
    expect(await arena.waitingGameByTier(2)).to.equal(2n);
    await expect(arena.connect(keeper).cancelQueue(1n)).to.be.revertedWithCustomError(arena, "NotGameOwner");
    const cancel = arena.cancelQueue(1n);
    await expect(cancel).to.emit(arena, "GameCancelled").withArgs(1n, false);
    measureHcu("Arena cancel and refund", await confirmed(cancel));
    expect(await arena.waitingGameByTier(1)).to.equal(0n);
    expect(await balance(host)).to.equal(1_000n * CHIP);
    await expect(arena.cancelQueue(1n)).to.be.revertedWithCustomError(arena, "GameNotWaiting");
  });

  it("refunds both actual amounts on a failed match and makes both owners eligible again", async function () {
    const { arena, chips, leaderboard, host, guest, hostSession, guestSession, keeper, balance } = await setup();
    await confirmed(chips.connect(host).faucet());
    await confirmed(arena.enterQueue(1, hostSession.address));
    const match = arena.connect(guest).enterQueue(1, guestSession.address);
    await expect(match).to.emit(arena, "GameMatched").withArgs(1n, guest.address, guestSession.address);
    measureHcu("Arena join, unfunded guest deposit check and seed", await confirmed(match));
    expect(await arena.waitingGameByTier(1)).to.equal(0n);
    const committed = await arena.getGame(1n);
    expect([committed.status, committed.roundNumber, committed.deadline]).to.deep.equal([Status.Playing, 0n, 0n]);
    expect(committed.owner).to.deep.equal([host.address, guest.address]);
    const pending = await arena.getPending(1n);
    expect(pending.handles).to.deep.equal([committed.pendingSeed, committed.pendingDepositsOk]);
    const result = await fhevm.publicDecrypt(pending.handles);
    expect(result.clearValues[committed.pendingDepositsOk as `0x${string}`]).to.equal(false);
    await expect(arena.cancelQueue(1n)).to.be.revertedWithCustomError(arena, "GameNotWaiting");
    await expect(arena.connect(keeper).claimTimeout(1n)).to.be.revertedWithCustomError(arena, "OutcomeAlreadyPending");
    const failed = arena.connect(keeper).resolve(1n, result.abiEncodedClearValues, result.decryptionProof);
    await expect(failed).to.emit(arena, "GameCancelled").withArgs(1n, true);
    measureHcu("Arena resolve failed deposits and refund both seats", await confirmed(failed));
    expect((await arena.getGame(1n)).status).to.equal(Status.Cancelled);
    expect(await balance(host)).to.equal(1_000n * CHIP);
    expect(await balance(guest)).to.equal(0n);
    expect((await leaderboard.stats(guest.address)).losses).to.equal(0n);
    expect((await leaderboard.stats(host.address)).wins).to.equal(0n);
    await confirmed(arena.enterQueue(0, hostSession.address));
    await confirmed(arena.connect(guest).enterQueue(0, guestSession.address));
    expect(await arena.currentGameOf(guest.address)).to.equal(2n);
    await expect(arena.resolve(2n, result.abiEncodedClearValues, result.decryptionProof)).to.be.reverted;
    await confirmed(resolve(arena, 2n));
    expect((await arena.getGame(2n)).roundNumber).to.equal(1n);
  });

  it("accepts the first eligible guest of an unlisted game and refunds an unmatched private cancellation", async function () {
    const { arena, chips, host, guest, hostSession, guestSession, keeper, newcomer, balance } = await setup();
    await confirmed(chips.connect(host).faucet());
    await confirmed(arena.createPrivate(1, hostSession.address));
    expect(await arena.waitingGameByTier(1)).to.equal(0n);
    expect((await arena.getGame(1n)).privateGame).to.equal(true);
    await expect(arena.joinPrivate(1n, guestSession.address)).to.be.revertedWithCustomError(arena, "AlreadyInGame");
    await confirmed(arena.cancelQueue(1n));
    expect(await balance(host)).to.equal(1_000n * CHIP);

    await confirmed(arena.createPrivate(0, hostSession.address));
    await confirmed(arena.connect(newcomer).enterQueue(0, keeper.address));
    expect(await arena.waitingGameByTier(0)).to.equal(3n);
    await confirmed(arena.connect(guest).joinPrivate(2n, guestSession.address));
    await expect(arena.connect(newcomer).joinPrivate(2n, keeper.address)).to.be.revertedWithCustomError(
      arena,
      "AlreadyInGame",
    );
    await expect(arena.connect(keeper).joinPrivate(2n, keeper.address)).to.be.revertedWithCustomError(
      arena,
      "GameNotWaiting",
    );
    await confirmed(resolve(arena, 2n));
    expect((await arena.getGame(2n)).roundNumber).to.equal(1n);
  });

  it("pauses during a commitment, resets on same-side continuation and settles at the timeout boundary", async function () {
    const { arena, chips, leaderboard, host, guest, hostSession, guestSession, keeper, address, balance } =
      await setup();
    const sessions = [hostSession, guestSession];
    const owners = [host, guest];
    for (const owner of owners) await confirmed(chips.connect(owner).faucet());
    await confirmed(arena.enterQueue(1, hostSession.address));
    await confirmed(arena.connect(guest).enterQueue(1, guestSession.address));
    await confirmed(resolve(arena, 1n));

    // Move to the first clean tape so headphones will retain the active side.
    let game = await arena.getGame(1n);
    const { contaminated } = await arena.tapeHandles(1n);
    while (await fhevm.debugger.decryptEbool(contaminated[Number(game.head)])) {
      await confirmed(arena.connect(sessions[Number(game.activeSide)]).play(1n, true));
      await confirmed(resolve(arena, 1n));
      game = await arena.getGame(1n);
    }
    const side = Number(game.activeSide);
    await time.setNextBlockTimestamp(game.deadline - 2n);
    await expect(arena.connect(keeper).claimTimeout(1n)).to.be.revertedWithCustomError(arena, "TurnNotExpired");
    await time.setNextBlockTimestamp(game.deadline - 1n);
    await confirmed(arena.connect(sessions[side]).play(1n, false));
    expect((await arena.getGame(1n)).deadline).to.equal(0n);
    await time.increaseTo(game.deadline + 181n);
    await expect(arena.connect(keeper).claimTimeout(1n)).to.be.revertedWithCustomError(arena, "OutcomeAlreadyPending");
    const receipt = await confirmed(resolve(arena, 1n));
    const resumed = await arena.getGame(1n);
    const resolvedAt = (await ethers.provider.getBlock(receipt.blockNumber))!.timestamp;
    expect(resumed.activeSide).to.equal(BigInt(side));
    expect(resumed.deadline).to.equal(BigInt(resolvedAt) + 180n);

    await time.increaseTo(resumed.deadline);
    await expect(arena.connect(sessions[side]).play.staticCall(1n, true)).to.be.revertedWithCustomError(
      arena,
      "TurnExpired",
    );
    await arena.connect(keeper).claimTimeout.staticCall(1n);
    const winner = 1 - side;
    const timeout = arena.connect(keeper).claimTimeout(1n);
    await expect(timeout).to.emit(arena, "GameFinished").withArgs(1n, winner);
    measureHcu("Arena claimTimeout and payout", await confirmed(timeout));
    expect(await balance(owners[winner])).to.equal(1_010n * CHIP);
    expect(await balance(owners[side])).to.equal(990n * CHIP);
    const { payout } = await arena.stakeHandles(1n);
    expect(await fhevm.userDecryptEuint(FhevmType.euint64, payout, address, owners[winner])).to.equal(20n * CHIP);
    await expectDenied(fhevm.userDecryptEuint(FhevmType.euint64, payout, address, sessions[winner]));
    expect((await leaderboard.stats(owners[winner].address)).wins).to.equal(1n);
    expect((await leaderboard.stats(owners[side].address)).losses).to.equal(1n);
    expect((await arena.getGame(1n)).deadline).to.equal(0n);
    await expect(arena.claimTimeout(1n)).to.be.revertedWithCustomError(arena, "GameNotPlaying");
  });

  it("grants seat one's private tape and overwrite reads only to its registered session", async function () {
    let seed = 0n;
    for (; ; ++seed) {
      const [side, countOffset] = expandSeed(seed, 1n, [2, 6]);
      const [, , , , , first, second] = expandSeed(seed, 1n, [2, 6, countOffset + 2, 8, 8, 8, 8]);
      if (side === 1 && countOffset === 5 && first === Item.Oscilloscope && second === Item.Overwrite) break;
    }
    const { arena, address, host, guest, hostSession, guestSession } = await setup(seed);
    await confirmed(arena.enterQueue(0, hostSession.address));
    await confirmed(arena.connect(guest).enterQueue(0, guestSession.address));
    measureHcu("Arena resolve accepted START and deal eight tapes", await confirmed(resolve(arena, 1n)));
    await expect(arena.connect(guest).useItem(1n, Item.Oscilloscope)).to.be.revertedWithCustomError(arena, "WrongTurn");
    await expect(arena.connect(hostSession).useItem(1n, Item.Oscilloscope)).to.be.revertedWithCustomError(
      arena,
      "WrongTurn",
    );
    await confirmed(arena.connect(guestSession).useItem(1n, Item.Oscilloscope));
    const { contaminated } = await arena.tapeHandles(1n);
    const headKind = await fhevm.userDecryptEbool(contaminated[0], address, guestSession);
    await expectDenied(fhevm.userDecryptEbool(contaminated[0], address, host));
    await expectDenied(fhevm.userDecryptEbool(contaminated[0], address, hostSession));
    await expectDenied(fhevm.userDecryptEbool(contaminated[0], address, guest));

    await confirmed(arena.connect(guestSession).useItem(1n, Item.Overwrite));
    const { overwritten } = await arena.tapeHandles(1n);
    expect(await fhevm.userDecryptEbool(overwritten[0], address, guestSession)).to.equal(!headKind);
    await expectDenied(fhevm.userDecryptEbool(overwritten[0], address, hostSession));
    await expectDenied(fhevm.userDecryptEbool(overwritten[0], address, guest));
    expect((await arena.getGame(1n)).knownMask).to.deep.equal([1n, 1n]);
  });

  it("plays a full PvP match using two sessions and a permissionless client settler", async function () {
    const { arena, chips, leaderboard, host, guest, hostSession, guestSession, keeper, balance } = await setup();
    const owners = [host, guest];
    const sessions = [hostSession, guestSession];
    for (const owner of owners) await confirmed(chips.connect(owner).faucet());
    await confirmed(arena.enterQueue(2, hostSession.address));
    measureHcu(
      "Arena join, funded guest deposit check and seed",
      await confirmed(arena.connect(guest).enterQueue(2, guestSession.address)),
    );

    const settler = arena.connect(keeper);
    const acted = new Set<bigint>();
    for (let step = 0; step < 200; ++step) {
      const game = await arena.getGame(1n);
      if (game.status === Status.Finished) {
        const winner = Number(game.winner);
        expect(acted.size).to.equal(2);
        expect(game.sanity[1 - winner]).to.equal(0n);
        expect(await balance(owners[winner])).to.equal(1_100n * CHIP);
        expect(await balance(owners[1 - winner])).to.equal(900n * CHIP);
        expect((await leaderboard.stats(owners[winner].address)).wins).to.equal(1n);
        expect((await leaderboard.stats(owners[1 - winner].address)).losses).to.equal(1n);
        return;
      }
      if (game.pending !== Pending.None) {
        await confirmed(resolve(settler, 1n));
      } else {
        acted.add(game.activeSide);
        await confirmed(arena.connect(sessions[Number(game.activeSide)]).play(1n, true));
      }
    }
    throw new Error("PvP game did not reach a winner in 200 transactions");
  });
});
