import { expect } from "chai";
import { ethers, fhevm } from "hardhat";
import type { StaticRouletteHarness } from "../types";
import { confirmed, decryptPending } from "./duel-client";

export async function deployHarness() {
  const [player, outsider] = await ethers.getSigners();
  const { chips, leaderboard } = await deployMockEconomy();
  const roulette = await ethers.deployContract("StaticRouletteHarness", [
    await chips.getAddress(),
    await leaderboard.getAddress(),
  ]);
  await roulette.waitForDeployment();
  await fhevm.assertCoprocessorInitialized(await roulette.getAddress(), "StaticRouletteHarness");
  return { roulette, player, outsider, chips, leaderboard };
}

export async function deployMockEconomy() {
  const chips = await ethers.deployContract("MockGameChips");
  const leaderboard = await ethers.deployContract("MockGameLeaderboard");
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
