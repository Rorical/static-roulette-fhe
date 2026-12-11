import { setStorageAt } from "@nomicfoundation/hardhat-network-helpers";
import { expect } from "chai";
import { ethers } from "hardhat";
import type { StaticLeaderboard } from "../../types";

async function deployLeaderboard(configure = true) {
  const [owner, alice, bob, carol] = await ethers.getSigners();
  const leaderboard = await ethers.deployContract("StaticLeaderboard");
  await leaderboard.waitForDeployment();
  const pve = await ethers.deployContract("LeaderboardWriterHarness", [leaderboard]);
  const arena = await ethers.deployContract("LeaderboardWriterHarness", [leaderboard]);
  await pve.waitForDeployment();
  await arena.waitForDeployment();
  if (configure) await leaderboard.configureWriters(pve, arena);
  return { leaderboard, owner, pve, arena, alice, bob, carol };
}

async function seedRating(leaderboard: StaticLeaderboard, player: string, rating: bigint) {
  // Seed distant rating boundaries without generating the match history needed to reach them.
  // _stats is at slot 3, following Ownable._owner and the two writers. Rating is the eighth field.
  const key = ethers.AbiCoder.defaultAbiCoder().encode(["address", "uint256"], [player, 3]);
  const slot = BigInt(ethers.keccak256(key)) + 7n;
  await setStorageAt(await leaderboard.getAddress(), slot, rating);
  expect((await leaderboard.stats(player)).rating).to.equal(rating);
}

describe("StaticLeaderboard", function () {
  it("records both modes and carries the winning streak across them", async function () {
    const { leaderboard, pve, arena, alice, bob } = await deployLeaderboard();
    expect(await leaderboard.stats(alice)).to.deep.equal([0n, 0n, 0n, 0n, 0n, 0n, 0n, 1200n]);
    expect(await leaderboard.playerCount()).to.equal(0n);

    await pve.recordPve(alice, true);
    expect((await leaderboard.stats(alice)).rating).to.equal(1200n);
    await arena.recordPvp(alice, bob);
    expect(await leaderboard.stats(alice)).to.deep.equal([2n, 2n, 0n, 1n, 1n, 2n, 2n, 1216n]);
    expect(await leaderboard.stats(bob)).to.deep.equal([1n, 0n, 1n, 0n, 0n, 0n, 0n, 1184n]);

    await pve.recordPve(alice, false);
    expect(await leaderboard.stats(alice)).to.deep.equal([3n, 2n, 1n, 1n, 1n, 0n, 2n, 1216n]);
    await pve.recordPve(alice, true);
    expect(await leaderboard.stats(alice)).to.deep.equal([4n, 3n, 1n, 2n, 1n, 1n, 2n, 1216n]);
    expect(await leaderboard.playerCount()).to.equal(2n);
  });

  it("uses equal-and-opposite Elo changes, with a larger gain for an upset", async function () {
    const { leaderboard, arena, alice, bob } = await deployLeaderboard();
    await arena.recordPvp(alice, bob);
    expect((await leaderboard.stats(alice)).rating).to.equal(1216n);
    expect((await leaderboard.stats(bob)).rating).to.equal(1184n);

    await arena.recordPvp(alice, bob);
    expect((await leaderboard.stats(alice)).rating).to.equal(1231n);
    expect((await leaderboard.stats(bob)).rating).to.equal(1169n);

    await arena.recordPvp(bob, alice);
    expect((await leaderboard.stats(alice)).rating).to.equal(1213n);
    expect((await leaderboard.stats(bob)).rating).to.equal(1187n);
  });

  it("rounds extreme Elo gaps within K and caps the shared change at either rating bound", async function () {
    const { leaderboard, pve, arena, alice, bob } = await deployLeaderboard();
    await pve.recordPve(alice, false);
    await pve.recordPve(bob, false);

    await seedRating(leaderboard, alice.address, 400n);
    await arena.recordPvp(bob, alice);
    expect((await leaderboard.stats(alice)).rating).to.equal(400n);
    expect((await leaderboard.stats(bob)).rating).to.equal(1200n);
    await arena.recordPvp(alice, bob);
    expect((await leaderboard.stats(alice)).rating).to.equal(432n);
    expect((await leaderboard.stats(bob)).rating).to.equal(1168n);

    await seedRating(leaderboard, alice.address, ethers.MaxUint256 - 2n);
    await seedRating(leaderboard, bob.address, ethers.MaxUint256 - 1n);
    await arena.recordPvp(alice, bob);
    expect((await leaderboard.stats(alice)).rating).to.equal(ethers.MaxUint256);
    expect((await leaderboard.stats(bob)).rating).to.equal(ethers.MaxUint256 - 3n);

    await seedRating(leaderboard, alice.address, 1n);
    await seedRating(leaderboard, bob.address, 2n);
    await arena.recordPvp(alice, bob);
    expect((await leaderboard.stats(alice)).rating).to.equal(3n);
    expect((await leaderboard.stats(bob)).rating).to.equal(0n);
  });

  it("locks separate writer roles after an owner-only configuration", async function () {
    const { leaderboard, owner, pve, arena, alice, bob } = await deployLeaderboard(false);
    await expect(pve.recordPve(alice, true)).to.be.revertedWithCustomError(leaderboard, "UnauthorizedWriter");
    await expect(arena.recordPvp(alice, bob)).to.be.revertedWithCustomError(leaderboard, "UnauthorizedWriter");
    await expect(leaderboard.connect(alice).configureWriters(pve, arena))
      .to.be.revertedWithCustomError(leaderboard, "OwnableUnauthorizedAccount")
      .withArgs(alice);
    await expect(leaderboard.configureWriters(pve, pve)).to.be.revertedWithCustomError(leaderboard, "InvalidWriters");
    await expect(leaderboard.configureWriters(pve, alice)).to.be.revertedWithCustomError(leaderboard, "InvalidWriters");

    await expect(leaderboard.configureWriters(pve, arena))
      .to.emit(leaderboard, "WritersConfigured")
      .withArgs(pve, arena);
    expect(await leaderboard.pveWriter()).to.equal(await pve.getAddress());
    expect(await leaderboard.pvpWriter()).to.equal(await arena.getAddress());
    await expect(leaderboard.configureWriters(arena, pve)).to.be.revertedWithCustomError(
      leaderboard,
      "WritersAlreadyConfigured",
    );
    await expect(leaderboard.connect(owner).recordPve(alice, true))
      .to.be.revertedWithCustomError(leaderboard, "UnauthorizedWriter")
      .withArgs(owner);
    await expect(arena.recordPve(alice, true)).to.be.revertedWithCustomError(leaderboard, "UnauthorizedWriter");
    await expect(pve.recordPvp(alice, bob)).to.be.revertedWithCustomError(leaderboard, "UnauthorizedWriter");
    await expect(arena.recordPvp(alice, alice)).to.be.revertedWithCustomError(leaderboard, "SamePlayer");
    expect(await leaderboard.playerCount()).to.equal(0n);
  });

  it("pages unique players in registration order and bounds the page by the available rows", async function () {
    const { leaderboard, pve, arena, alice, bob, carol } = await deployLeaderboard();
    expect(await leaderboard.page(0, 10)).to.deep.equal([[], []]);

    await arena.recordPvp(bob, carol);
    await pve.recordPve(alice, true);
    await pve.recordPve(bob, false);

    expect(await leaderboard.playerCount()).to.equal(3n);
    const first = await leaderboard.page(0, 1);
    expect(first.players).to.deep.equal([bob.address]);
    expect(first.stats).to.deep.equal([await leaderboard.stats(bob)]);

    const rest = await leaderboard.page(1, ethers.MaxUint256);
    expect(rest.players).to.deep.equal([carol.address, alice.address]);
    expect(rest.stats).to.deep.equal([await leaderboard.stats(carol), await leaderboard.stats(alice)]);
    expect(await leaderboard.page(1, 0)).to.deep.equal([[], []]);
    expect(await leaderboard.page(3, 1)).to.deep.equal([[], []]);
    expect(await leaderboard.page(ethers.MaxUint256, 1)).to.deep.equal([[], []]);
  });

  it("caps oversized page requests", async function () {
    const { leaderboard, arena } = await deployLeaderboard();
    const size = Number(await leaderboard.MAX_PAGE_SIZE());
    const players = Array.from({ length: size + 2 }, (_, index) =>
      ethers.getAddress(ethers.zeroPadValue(ethers.toBeHex(index + 1), 20)),
    );
    for (let index = 0; index < players.length; index += 2) {
      await arena.recordPvp(players[index], players[index + 1]);
    }

    const first = await leaderboard.page(0, ethers.MaxUint256);
    expect(first.players).to.deep.equal(players.slice(0, size));
    expect(first.stats).to.have.length(size);
    const rest = await leaderboard.page(size, ethers.MaxUint256);
    expect(rest.players).to.deep.equal(players.slice(size));
    expect(rest.stats).to.have.length(2);
  });
});
