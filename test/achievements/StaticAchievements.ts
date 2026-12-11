import { time } from "@nomicfoundation/hardhat-network-helpers";
import { expect } from "chai";
import { ethers, fhevm } from "hardhat";

import { approveGame, confirmed, startPve } from "../duel-client";
import { configure, expandSeed, play } from "../duel-fixture";
import { collection, Id, measuredClaim, resolve, setup, setupAchievements, timeout } from "./fixture";

const STATS = ethers.ZeroAddress;

function findSeed(gameId: bigint, bounds: number[], matches: (rolls: number[]) => boolean) {
  for (let seed = 0n; ; ++seed) {
    if (matches(expandSeed(seed, gameId, bounds))) return seed;
  }
}

describe("StaticAchievements", function () {
  before(function () {
    if (!fhevm.isMock) this.skip();
  });

  it("exposes the catalog and verifies its immutable sources", async function () {
    const { achievements, pveAddress, arenaAddress, leaderboard, host } = await setupAchievements();
    const catalog = await achievements.catalog();
    expect(catalog.map(({ id }) => Number(id))).to.deep.equal(Object.values(Id));
    expect(new Set(catalog.map(({ key }) => key)).size).to.equal(11);
    expect(catalog.filter(({ kind }) => kind === 1n).map(({ key }) => key)).to.deep.equal([
      "first_listen",
      "by_a_thread",
      "static_storm",
      "long_night",
      "high_wire",
    ]);
    expect(await achievements.LEADERBOARD()).to.equal(await leaderboard.getAddress());
    expect(await achievements.PVE()).to.equal(pveAddress);
    expect(await achievements.ARENA()).to.equal(arenaAddress);
    expect(await achievements.ownedBy(host.address)).to.deep.equal([]);
    expect(await achievements.isClaimable(host.address, 0, STATS, 0)).to.equal(false);
    expect(await achievements.isClaimable(host.address, 12, STATS, 0)).to.equal(false);
    await expect(achievements["claim(uint8)"](12)).to.be.revertedWithCustomError(achievements, "InvalidAchievement");
    await expect(achievements["claim(uint8)"](Id.FirstListen)).to.be.revertedWithCustomError(
      achievements,
      "WrongClaimKind",
    );
    await expect(
      achievements["claim(uint8,address,uint256)"](Id.Banished, pveAddress, 1),
    ).to.be.revertedWithCustomError(achievements, "WrongClaimKind");
    await expect(
      ethers.deployContract("StaticAchievements", [await leaderboard.getAddress(), arenaAddress, pveAddress]),
    ).to.be.revertedWithCustomError(achievements, "InvalidGameSources");
  });

  it("checks actual win, best-streak and games-played thresholds on the leaderboard", async function () {
    const { achievements, pve, host, pveAddress, leaderboard } = await setupAchievements();
    const claim = achievements["claim(uint8)"];
    const eligible = (id: number) => achievements.isClaimable(host.address, id, STATS, 0);
    const assertLocked = async (id: number) => {
      expect(await eligible(id)).to.equal(false);
      await expect(claim(id)).to.be.revertedWithCustomError(achievements, "NotEligible");
    };

    await assertLocked(Id.Banished);
    for (let count = 1; count <= 10; ++count) {
      const won = count <= 5;
      const id = await configure(pve, [true], { sanity: won ? [5, 1] : [1, 5] });
      await play(pve, id, won);
      if (count === 1) {
        expect(await eligible(Id.Banished)).to.equal(true);
        expect(await achievements.isClaimable(host.address, Id.Banished, pveAddress, id)).to.equal(false);
        expect(await achievements.isClaimable(host.address, Id.Banished, STATS, id)).to.equal(false);
        await measuredClaim(Id.Banished, claim(Id.Banished));
      }
      if (count === 2) await assertLocked(Id.SteadyHand);
      if (count === 3) {
        expect(await eligible(Id.SteadyHand)).to.equal(true);
        await measuredClaim(Id.SteadyHand, claim(Id.SteadyHand));
      }
      if (count === 4) await assertLocked(Id.Untouchable);
      if (count === 9) await assertLocked(Id.Regular);
    }

    const stats = await leaderboard.stats(host.address);
    expect([stats.streak, stats.bestStreak, stats.games]).to.deep.equal([0n, 5n, 10n]);
    expect(await eligible(Id.Untouchable)).to.equal(true);
    await measuredClaim(Id.Untouchable, claim(Id.Untouchable));
    expect(await eligible(Id.Regular)).to.equal(true);
    await measuredClaim(Id.Regular, claim(Id.Regular));
    expect(await eligible(Id.Regular)).to.equal(false);
    await expect(claim(Id.Regular)).to.be.revertedWithCustomError(achievements, "AlreadyClaimed");
  });

  it("requires an actual finished game and accepts the losing participant for First Listen", async function () {
    const { achievements, pve, arenaAddress, pveAddress, host, hostSession, keeper } = await setupAchievements();
    const claim = achievements["claim(uint8,address,uint256)"];
    const firstListen = Id.FirstListen;
    const eligible = (game: string, id: bigint) => achievements.isClaimable(host.address, firstListen, game, id);
    await confirmed(startPve(pve, host, hostSession.address));
    expect(await eligible(pveAddress, 1n)).to.equal(false);
    await expect(claim(firstListen, pveAddress, 1n)).to.be.revertedWithCustomError(achievements, "NotEligible");
    await confirmed(startPve(pve, host, hostSession.address, 0n, 1n));
    expect((await pve.getGame(1)).status).to.equal(3n);
    expect(await eligible(pveAddress, 1n)).to.equal(false);
    expect(await eligible(pveAddress, 99n)).to.equal(false);

    const lost = await configure(pve, [true], { sanity: [1, 5] });
    await play(pve, lost, false);
    expect((await pve.getGame(lost)).winner).to.equal(1n);
    expect(await eligible(arenaAddress, lost)).to.equal(false);
    expect(await eligible(keeper.address, lost)).to.equal(false);
    expect(await achievements.isClaimable(host.address, Id.ByAThread, pveAddress, lost)).to.equal(false);
    expect(await achievements.isClaimable(host.address, Id.StaticStorm, pveAddress, lost)).to.equal(false);
    expect(await eligible(pveAddress, lost)).to.equal(true);
    await measuredClaim(firstListen, claim(firstListen, pveAddress, lost));
    await expect(claim(firstListen, pveAddress, lost)).to.be.revertedWithCustomError(achievements, "AlreadyClaimed");
  });

  it("requires one remaining sanity and permits a second achievement from the same game", async function () {
    const { achievements, pve, pveAddress, host, guest } = await setupAchievements();
    const claim = achievements["claim(uint8,address,uint256)"];
    const healthy = await configure(pve, [true], { sanity: [2, 1] });
    await play(pve, healthy, true);
    expect(await achievements.isClaimable(host.address, Id.ByAThread, pveAddress, healthy)).to.equal(false);
    await expect(claim(Id.ByAThread, pveAddress, healthy)).to.be.revertedWithCustomError(achievements, "NotEligible");
    const narrow = await configure(pve, [true], { sanity: [1, 1] });
    await play(pve, narrow, true);
    const state = await pve.getGame(narrow);
    expect([state.winner, state.sanity[0], state.overloaded]).to.deep.equal([0n, 1n, true]);
    for (const id of [Id.ByAThread, Id.StaticStorm]) {
      expect(await achievements.isClaimable(guest.address, id, pveAddress, narrow)).to.equal(false);
      await expect(
        achievements.connect(guest)["claim(uint8,address,uint256)"](id, pveAddress, narrow),
      ).to.be.revertedWithCustomError(achievements, "NotEligible");
      expect(await achievements.isClaimable(host.address, id, pveAddress, narrow)).to.equal(true);
      await measuredClaim(id, claim(id, pveAddress, narrow));
    }
  });

  it("qualifies only the winning main wallet at tier 3 and consumes a game per achievement across wallets", async function () {
    const { achievements, arena, arenaAddress, pve, pveAddress, chips, host, guest, hostSession, guestSession } =
      await setupAchievements();
    const owners = [host, guest];
    const sessions = [hostSession, guestSession];
    const claim = (side: number) => achievements.connect(owners[side])["claim(uint8,address,uint256)"];
    const highWire = Id.HighWire;
    const pveId = await configure(pve, [true], { sanity: [5, 1] });
    await play(pve, pveId, true);
    await expect(claim(0)(highWire, pveAddress, pveId)).to.be.revertedWithCustomError(achievements, "NotEligible");

    for (const tier of [2, 3]) {
      for (const owner of owners) await confirmed(chips.connect(owner).faucet());
      await confirmed(arena.enterQueue(tier, hostSession.address));
      const gameId = await arena.currentGameOf(host.address);
      await confirmed(arena.connect(guest).enterQueue(tier, guestSession.address));
      await resolve(arena, gameId);
      await timeout(arena, gameId);
      const state = await arena.getGame(gameId);
      const winner = Number(state.winner);
      const loser = 1 - winner;
      expect([state.overloaded, state.roundNumber]).to.deep.equal([false, 1n]);

      if (tier === 2) {
        for (const id of [highWire, Id.LongNight, Id.StaticStorm]) {
          expect(await achievements.isClaimable(owners[winner].address, id, arenaAddress, gameId)).to.equal(false);
          await expect(claim(winner)(id, arenaAddress, gameId)).to.be.revertedWithCustomError(
            achievements,
            "NotEligible",
          );
        }
        // A PvE game with the same numeric ID is a separate source.
        await confirmed(claim(0)(Id.FirstListen, pveAddress, pveId));
        expect(await achievements.isClaimable(guest.address, Id.FirstListen, arenaAddress, gameId)).to.equal(true);
        await confirmed(claim(1)(Id.FirstListen, arenaAddress, gameId));
        await time.increase(86_400);
        for (const owner of owners) await approveGame(await chips.getAddress(), arenaAddress, owner);
        continue;
      }

      expect(await achievements.isClaimable(owners[loser].address, highWire, arenaAddress, gameId)).to.equal(false);
      await expect(claim(loser)(highWire, arenaAddress, gameId)).to.be.revertedWithCustomError(
        achievements,
        "NotEligible",
      );
      await expect(
        achievements.connect(sessions[winner])["claim(uint8,address,uint256)"](highWire, arenaAddress, gameId),
      ).to.be.revertedWithCustomError(achievements, "NotEligible");
      expect(await achievements.isClaimable(owners[winner].address, highWire, arenaAddress, gameId)).to.equal(true);
      await measuredClaim(highWire, claim(winner)(highWire, arenaAddress, gameId));
    }

    // Use a fresh collection so both players start unclaimed on the shared Arena game.
    const collection2 = await collection(await achievements.LEADERBOARD(), pveAddress, arenaAddress);
    expect(await collection2.isClaimable(guest.address, Id.FirstListen, arenaAddress, 2)).to.equal(true);
    await confirmed(collection2["claim(uint8,address,uint256)"](Id.FirstListen, arenaAddress, 2));
    expect(await collection2.isClaimable(guest.address, Id.FirstListen, arenaAddress, 2)).to.equal(false);
    await expect(
      collection2.connect(guest)["claim(uint8,address,uint256)"](Id.FirstListen, arenaAddress, 2),
    ).to.be.revertedWithCustomError(collection2, "GameAlreadyUsed");
  });

  it("uses the fourth round recorded by actual Arena turns", async function () {
    const { pve, sources, leaderboard, chips, host, guest, hostSession, guestSession } = await setup();
    const arena = await ethers.deployContract("AchievementArenaFixture", sources);
    await confirmed(leaderboard.configureWriters(pve, arena));
    const arenaAddress = await arena.getAddress();
    const achievements = await collection(await leaderboard.getAddress(), await pve.getAddress(), arenaAddress);
    for (const owner of [host, guest]) await approveGame(await chips.getAddress(), arenaAddress, owner);

    const gameId = 1n;
    const firstDealSeed = findSeed(gameId, [2, 6, 2], ([, count, contaminated]) => count === 0 && contaminated === 0);
    const redealSeed = findSeed(gameId, [6, 2], ([count, contaminated]) => count === 0 && contaminated === 0);
    await confirmed(arena.setSeed(firstDealSeed));
    await confirmed(arena.enterQueue(0, hostSession.address));
    await confirmed(arena.connect(guest).enterQueue(0, guestSession.address));
    await resolve(arena, gameId);
    await confirmed(arena.setSeed(redealSeed));

    for (let turn = 0; turn < 9; ++turn) {
      const { activeSide } = await arena.getGame(gameId);
      await confirmed(arena.connect([hostSession, guestSession][Number(activeSide)]).play(gameId, false));
      await resolve(arena, gameId);
    }
    expect((await arena.getGame(gameId)).roundNumber).to.equal(4n);
    await timeout(arena, gameId);
    const winner = [host, guest][Number((await arena.getGame(gameId)).winner)];
    expect(await achievements.isClaimable(winner.address, Id.LongNight, arenaAddress, gameId)).to.equal(true);
    await measuredClaim(
      Id.LongNight,
      achievements.connect(winner)["claim(uint8,address,uint256)"](Id.LongNight, arenaAddress, gameId),
    );
  });

  it("checks first PvP win and the 1300 Elo threshold using Arena results", async function () {
    const { achievements, arena, leaderboard, host, guest, hostSession, guestSession } = await setupAchievements();
    const claim = achievements["claim(uint8)"];
    const eligible = (id: number) => achievements.isClaimable(host.address, id, STATS, 0);
    await expect(claim(Id.OpenLine)).to.be.revertedWithCustomError(achievements, "NotEligible");

    for (let gameId = 1n; gameId <= 12n; ++gameId) {
      const previousRating = (await leaderboard.stats(host.address)).rating;
      expect(previousRating).to.be.lessThan(1300n);
      expect(await eligible(Id.SignalStrength)).to.equal(false);
      await expect(claim(Id.SignalStrength)).to.be.revertedWithCustomError(achievements, "NotEligible");
      await confirmed(arena.enterQueue(0, hostSession.address));
      await confirmed(arena.connect(guest).enterQueue(0, guestSession.address));
      await resolve(arena, gameId);
      if ((await arena.getGame(gameId)).activeSide === 0n) {
        await confirmed(arena.connect(hostSession).play(gameId, true));
        await resolve(arena, gameId);
      }
      await timeout(arena, gameId);
      if (gameId === 1n) {
        expect(await eligible(Id.OpenLine)).to.equal(true);
        expect(await achievements.isClaimable(guest.address, Id.OpenLine, STATS, 0)).to.equal(false);
        await measuredClaim(Id.OpenLine, claim(Id.OpenLine));
      }
      if ((await leaderboard.stats(host.address)).rating >= 1300n) {
        expect(await eligible(Id.SignalStrength)).to.equal(true);
        await measuredClaim(Id.SignalStrength, claim(Id.SignalStrength));
        return;
      }
    }
    throw new Error("Arena wins did not reach 1300 Elo");
  });

  it("mints a permanently locked ERC-721 with on-chain JSON and a UTC-dated cassette", async function () {
    const { achievements, pve, pveAddress, host, guest } = await setupAchievements();
    const gameId = await configure(pve, [true], { sanity: [5, 1] });
    await play(pve, gameId, true);
    const timestamp = Date.parse("2032-02-29T23:59:59Z") / 1000;
    await time.setNextBlockTimestamp(timestamp);
    await expect(achievements["claim(uint8,address,uint256)"](Id.FirstListen, pveAddress, gameId))
      .to.emit(achievements, "Transfer")
      .withArgs(ethers.ZeroAddress, host.address, 1n)
      .and.to.emit(achievements, "Locked")
      .withArgs(1n);
    expect(await achievements.ownerOf(1n)).to.equal(host.address);
    expect(await achievements.ownedBy(host.address)).to.deep.equal([[1n, BigInt(timestamp), 1n]]);
    for (const interfaceId of ["0xb45a3c0e", "0x80ac58cd", "0x5b5e139f", "0x01ffc9a7"]) {
      expect(await achievements.supportsInterface(interfaceId)).to.equal(true);
    }
    expect(await achievements.locked(1n)).to.equal(true);
    await expect(achievements.locked(2n)).to.be.revertedWithCustomError(achievements, "ERC721NonexistentToken");
    await expect(achievements.tokenURI(2n)).to.be.revertedWithCustomError(achievements, "ERC721NonexistentToken");

    for (const transfer of [
      () => achievements.transferFrom(host.address, guest.address, 1n),
      () => achievements["safeTransferFrom(address,address,uint256)"](host.address, guest.address, 1n),
      () => achievements["safeTransferFrom(address,address,uint256,bytes)"](host.address, guest.address, 1n, "0x"),
    ]) {
      await expect(transfer()).to.be.revertedWithCustomError(achievements, "Soulbound");
    }
    await confirmed(achievements.approve(guest.address, 1n));
    await expect(
      achievements.connect(guest).transferFrom(host.address, guest.address, 1n),
    ).to.be.revertedWithCustomError(achievements, "Soulbound");
    expect(await achievements.ownerOf(1n)).to.equal(host.address);

    const uri = await achievements.tokenURI(1n);
    const jsonPrefix = "data:application/json;base64,";
    expect(uri.startsWith(jsonPrefix)).to.equal(true);
    const metadata = JSON.parse(Buffer.from(uri.slice(jsonPrefix.length), "base64").toString("utf8"));
    expect(metadata.name).to.equal("First Listen");
    expect(metadata.attributes).to.deep.equal([
      { trait_type: "Rarity", value: "Common" },
      { display_type: "date", trait_type: "Claimed", value: timestamp },
    ]);
    const svgPrefix = "data:image/svg+xml;base64,";
    expect((metadata.image as string).startsWith(svgPrefix)).to.equal(true);
    const svg = Buffer.from(metadata.image.slice(svgPrefix.length), "base64").toString("utf8");
    expect(svg).to.match(/^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg"[^>]*>.*<\/svg>$/);
    expect(svg)
      .to.include(">First Listen</text>")
      .and.to.include(">Common</text>")
      .and.to.include(">2032-02-29</text>");
    expect(Buffer.byteLength(svg)).to.be.lessThan(1024);
    if (process.env.ACHIEVEMENT_GAS) console.log(`  Cassette SVG bytes: ${Buffer.byteLength(svg)}`);
  });
});
