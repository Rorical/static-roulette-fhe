import { appendFileSync } from "node:fs";
import type { TransactionReceipt } from "ethers";
import { expect } from "chai";
import { ethers, fhevm } from "hardhat";
import type { StaticRouletteHarness } from "../types";
import { confirmed, decryptPending } from "./duel-client";

export async function deployHarness(bankroll = 0n) {
  const [player, outsider] = await ethers.getSigners();
  const { chips, leaderboard } = await deployEconomy();
  const roulette = await ethers.deployContract("StaticRouletteHarness", [
    await chips.getAddress(),
    await leaderboard.getAddress(),
  ]);
  const arena = await ethers.deployContract("StaticRouletteArena", [
    await chips.getAddress(),
    await leaderboard.getAddress(),
  ]);
  await confirmed(leaderboard.configureWriters(roulette, arena));
  if (bankroll > 0n) await confirmed(chips.mint(roulette, bankroll));
  await fhevm.assertCoprocessorInitialized(await roulette.getAddress(), "StaticRouletteHarness");
  return { roulette, player, outsider, chips, leaderboard };
}

export async function deployEconomy() {
  const chips = await ethers.deployContract("StaticChips");
  const leaderboard = await ethers.deployContract("StaticLeaderboard");
  return { chips, leaderboard };
}

export async function configure(
  roulette: StaticRouletteHarness,
  tapes: boolean[],
  overrides: Partial<StaticRouletteHarness.PositionStruct> = {},
) {
  const receipt = await confirmed(roulette.configure(position(tapes, overrides)));
  return roulette.currentGameOf(receipt.from);
}

export function position(
  tapes: boolean[],
  overrides: Partial<StaticRouletteHarness.PositionStruct> = {},
): StaticRouletteHarness.PositionStruct {
  return {
    tapes,
    items: [[], []],
    sanity: [5, 5],
    knownMask: [0, 0],
    jammed: [false, false],
    activeSide: 0,
    amplified: false,
    overloaded: false,
    ...overrides,
  };
}

export async function resolve(roulette: StaticRouletteHarness, id: bigint) {
  const { cleartexts, proof } = await decryptPending(roulette, id);
  return confirmed(roulette.resolve(id, cleartexts, proof));
}

export async function play(roulette: StaticRouletteHarness, id: bigint, toSpeaker: boolean) {
  await confirmed(roulette.play(id, toSpeaker));
  return resolve(roulette, id);
}

export async function expectDenied(decrypt: Promise<unknown>) {
  const result = await Promise.allSettled([decrypt]);
  expect(result[0].status).to.equal("rejected");
}

export function expandSeed(seed: bigint, gameId: bigint, bounds: number[]) {
  const coder = ethers.AbiCoder.defaultAbiCoder();
  return bounds.map((bound, counter) => {
    const digest = ethers.keccak256(coder.encode(["uint64", "uint256", "uint256"], [seed, gameId, counter]));
    return Number(BigInt(digest) % BigInt(bound));
  });
}

export async function setFixtureRolls(
  roulette: StaticRouletteHarness,
  gameId: bigint,
  bounds: number[],
  accepts: (rolls: number[]) => boolean,
) {
  for (let seed = 0n; ; ++seed) {
    if (accepts(expandSeed(seed, gameId, bounds))) {
      await confirmed(roulette.setNextSeed(seed));
      return;
    }
  }
}

export function measureHcu(operation: string, receipt: TransactionReceipt) {
  const { globalHCU, maxHCUDepth } = fhevm.computeTransactionHCU(receipt);
  expect(globalHCU).to.be.greaterThan(0).and.lessThan(20_000_000);
  expect(maxHCUDepth).to.be.greaterThan(0).and.lessThan(5_000_000);
  const metrics = process.env.STATIC_ROULETTE_HCU;
  if (metrics)
    appendFileSync(metrics, JSON.stringify({ operation, globalHCU, maxHCUDepth, gas: Number(receipt.gasUsed) }) + "\n");
}
