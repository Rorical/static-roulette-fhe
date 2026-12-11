import { expect } from "chai";
import { ethers, fhevm } from "hardhat";
import type { StaticRouletteHarness } from "../types";
import { confirmed, decryptPending } from "./duel-client";

export async function deployHarness() {
  const [player, outsider] = await ethers.getSigners();
  const roulette = await ethers.deployContract("StaticRouletteHarness");
  await roulette.waitForDeployment();
  await fhevm.assertCoprocessorInitialized(await roulette.getAddress(), "StaticRouletteHarness");
  return { roulette, player, outsider };
}

export async function configure(
  roulette: StaticRouletteHarness,
  tapes: boolean[],
  overrides: Partial<Parameters<StaticRouletteHarness["configure"]>[0]> = {},
) {
  const receipt = await confirmed(
    roulette.configure({
      tapes,
      items: [[], []],
      sanity: [5, 5],
      knownMask: [0, 0],
      jammed: [false, false],
      activeSide: 0,
      amplified: false,
      overloaded: false,
      ...overrides,
    }),
  );
  return roulette.currentGameOf(receipt.from);
}

export async function resolve(roulette: StaticRouletteHarness, id: bigint) {
  const { cleartexts, proof } = await decryptPending(await roulette.getGame(id));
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
