import { FhevmType } from "@fhevm/mock-utils";
import { expect } from "chai";
import { ethers, fhevm } from "hardhat";

import { approveGame, confirmed, decryptPending, Item, Pending, startPve } from "./duel-client";
import { deployEconomy, deployHarness, expectDenied, measureHcu, position } from "./duel-fixture";

const CHIP = 1_000_000n;

describe("StaticRoulette stakes", function () {
  before(function () {
    if (!fhevm.isMock) this.skip();
  });

  it("rejects a funded start before the leaderboard recognizes the PvE contract", async function () {
    const [player] = await ethers.getSigners();
    const { chips, leaderboard } = await deployEconomy();
    const token = await chips.getAddress();
    const board = await leaderboard.getAddress();
    const roulette = await ethers.deployContract("StaticRoulette", [token, board]);
    const game = await roulette.getAddress();
    await confirmed(chips.mint(game, 1_000n * CHIP));
    await confirmed(chips.faucet());
    await approveGame(token, game, player);

    const balance = await chips.confidentialBalanceOf(player.address);
    await expect(startPve(roulette, player, player.address, 1_000n * CHIP)).to.be.revertedWithCustomError(
      roulette,
      "InvalidLeaderboardWriter",
    );
    expect(await chips.confidentialBalanceOf(player.address)).to.equal(balance);
    expect(await roulette.currentGameOf(player.address)).to.equal(0n);
  });

  it("rejects a stale start without abandoning or debiting the newer game", async function () {
    const { roulette, player, outsider, chips, leaderboard } = await deployHarness(1_000n * CHIP);
    await confirmed(chips.faucet());
    await approveGame(await chips.getAddress(), await roulette.getAddress(), player);

    await expect(startPve(roulette, player, player.address, CHIP, 1n))
      .to.be.revertedWithCustomError(roulette, "UnexpectedPreviousGame")
      .withArgs(1n, 0n);
    await confirmed(startPve(roulette, player, player.address, CHIP));
    const first = await roulette.currentGameOf(player.address);
    await expect(startPve(roulette, player, player.address, CHIP, first))
      .to.emit(roulette, "GameAbandoned")
      .withArgs(first);
    const newer = await roulette.currentGameOf(player.address);
    const pending = await roulette.getGame(newer);
    const balance = await chips.confidentialBalanceOf(player.address);

    await expect(startPve(roulette, player, outsider.address, CHIP, first))
      .to.be.revertedWithCustomError(roulette, "UnexpectedPreviousGame")
      .withArgs(first, newer);
    expect(await roulette.currentGameOf(player.address)).to.equal(newer);
    expect(await roulette.getGame(newer)).to.deep.equal(pending);
    expect(await chips.confidentialBalanceOf(player.address)).to.equal(balance);
    expect((await leaderboard.stats(player.address)).losses).to.equal(1n);
  });

  it("clamps and escrows an encrypted stake, then pays twice the actual stake to the main wallet", async function () {
    const { roulette, player, outsider: session, chips, leaderboard } = await deployHarness(2_000n * CHIP);
    const [, , keeper] = await ethers.getSigners();
    const gameAddress = await roulette.getAddress();
    const tokenAddress = await chips.getAddress();
    await confirmed(chips.faucet());
    await approveGame(tokenAddress, gameAddress, player);

    measureHcu(
      "PvE Start, funded maximum stake",
      await confirmed(startPve(roulette, player, session.address, 1_500n * CHIP)),
    );
    const id = await roulette.currentGameOf(player.address);
    const { stakes } = await roulette.stakeHandles(id);
    const readStake = () => fhevm.userDecryptEuint(FhevmType.euint64, stakes[0], gameAddress, player);
    expect(await readStake()).to.equal(1_000n * CHIP);
    await expectDenied(fhevm.userDecryptEuint(FhevmType.euint64, stakes[0], gameAddress, session));
    await expectDenied(fhevm.publicDecrypt([stakes[0]]));

    await confirmed(roulette.configureStaked(position([true], { sanity: [5, 1], items: [[Item.Oscilloscope], []] })));
    await expect(roulette.play(id, true)).to.be.revertedWithCustomError(roulette, "WrongTurn");
    await confirmed(roulette.connect(session).useItem(id, Item.Oscilloscope));
    const { contaminated } = await roulette.tapeHandles(id);
    expect(await fhevm.userDecryptEbool(contaminated[0], gameAddress, session)).to.equal(true);
    await expectDenied(fhevm.userDecryptEbool(contaminated[0], gameAddress, player));
    await confirmed(roulette.connect(session).play(id, true));
    const play = await decryptPending(roulette, id);

    // Operator approval is only used to debit. Revocation cannot prevent settlement.
    await confirmed(chips.setOperator(gameAddress, 0));
    measureHcu(
      "PvE resolve winning play and payout",
      await confirmed(roulette.connect(keeper).resolve(id, play.cleartexts, play.proof)),
    );
    const { payout } = await roulette.stakeHandles(id);
    expect(await fhevm.userDecryptEuint(FhevmType.euint64, payout, gameAddress, player)).to.equal(2_000n * CHIP);
    await expectDenied(fhevm.userDecryptEuint(FhevmType.euint64, payout, gameAddress, session));
    await expectDenied(fhevm.publicDecrypt([payout]));
    expect(
      await fhevm.userDecryptEuint(
        FhevmType.euint64,
        await chips.confidentialBalanceOf(player.address),
        tokenAddress,
        player,
      ),
    ).to.equal(2_000n * CHIP);
    expect((await leaderboard.stats(player.address)).wins).to.equal(1n);
    expect((await leaderboard.stats(player.address)).losses).to.equal(0n);
    await expect(roulette.resolve(id, play.cleartexts, play.proof)).to.be.revertedWithCustomError(
      roulette,
      "GameNotPlaying",
    );
  });

  it("reserves house capital across owners, releases on abandon and handles insufficient funds as free play", async function () {
    const { roulette, player, outsider, chips, leaderboard } = await deployHarness(1_000n * CHIP);
    const address = await roulette.getAddress();
    const token = await chips.getAddress();
    for (const owner of [player, outsider]) {
      await confirmed(chips.connect(owner).faucet());
      await approveGame(token, address, owner);
    }

    await confirmed(startPve(roulette, player, player.address, 1_000n * CHIP));
    const first = await roulette.currentGameOf(player.address);
    const firstReveal = await decryptPending(roulette, first);
    await confirmed(startPve(roulette, outsider, outsider.address, 1_000n * CHIP));
    const overlapping = await roulette.currentGameOf(outsider.address);
    const { stakes: overlappingStakes } = await roulette.stakeHandles(overlapping);
    expect(await fhevm.userDecryptEuint(FhevmType.euint64, overlappingStakes[0], address, outsider)).to.equal(0n);

    // The first deposit stays in the bankroll. Replacing with a new stake from the
    // empty player wallet still pulls zero, even though the reserve has been released.
    const abandon = startPve(roulette, player, player.address, 1_000n * CHIP, first);
    await expect(abandon).to.emit(roulette, "GameAbandoned").withArgs(first);
    measureHcu("PvE Start, abandon previous game and escrow again", await confirmed(abandon));
    const replacement = await roulette.currentGameOf(player.address);
    const { stakes: replacementStakes } = await roulette.stakeHandles(replacement);
    expect(await fhevm.userDecryptEuint(FhevmType.euint64, replacementStakes[0], address, player)).to.equal(0n);
    expect((await roulette.getGame(first)).winner).to.equal(2n);
    expect((await roulette.getPending(first)).kind).to.equal(Pending.None);
    expect((await leaderboard.stats(player.address)).losses).to.equal(1n);
    await expect(roulette.resolve(first, firstReveal.cleartexts, firstReveal.proof)).to.be.revertedWithCustomError(
      roulette,
      "GameNotPlaying",
    );

    await confirmed(startPve(roulette, outsider, outsider.address, 1_000n * CHIP, overlapping));
    const next = await roulette.currentGameOf(outsider.address);
    const { stakes } = await roulette.stakeHandles(next);
    expect(await fhevm.userDecryptEuint(FhevmType.euint64, stakes[0], address, outsider)).to.equal(1_000n * CHIP);
    await confirmed(roulette.connect(outsider).configureStaked(position([true], { sanity: [1, 5] })));
    await confirmed(roulette.connect(outsider).play(next, false));
    const pending = await decryptPending(roulette, next);
    await confirmed(roulette.resolve(next, pending.cleartexts, pending.proof));
    expect((await roulette.stakeHandles(next)).payout).to.equal(ethers.ZeroHash);
    expect((await leaderboard.stats(outsider.address)).losses).to.equal(2n);
    expect(await fhevm.debugger.decryptEuint(FhevmType.euint64, await chips.confidentialBalanceOf(address))).to.equal(
      3_000n * CHIP,
    );
  });
});
