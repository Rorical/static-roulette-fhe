import { setPrevRandao } from "@nomicfoundation/hardhat-network-helpers";
import { expect } from "chai";
import { ethers, fhevm } from "hardhat";
import type { StaticRouletteHarness } from "../types";
import { confirmed, decryptOutcome } from "./duel-client";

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
  const { value, proof } = await decryptOutcome((await roulette.getGame(id)).pendingHandle);
  return confirmed(roulette.resolve(id, value, proof));
}

export async function play(roulette: StaticRouletteHarness, id: bigint, toSpeaker: boolean) {
  await confirmed(roulette.play(id, toSpeaker));
  return resolve(roulette, id);
}

export async function expectDenied(decrypt: Promise<unknown>) {
  const result = await Promise.allSettled([decrypt]);
  expect(result[0].status).to.equal("rejected");
}

export async function setFixtureRolls(
  gameId: bigint,
  modulus: number,
  count: number,
  accepts: (rolls: number[]) => boolean,
) {
  const coder = ethers.AbiCoder.defaultAbiCoder();
  // A configured game starts at nonce zero, so the next block can target exact public draws.
  for (let prevRandao = 0n; ; ++prevRandao) {
    const rolls = Array.from({ length: count }, (_, nonce) => {
      const digest = ethers.keccak256(coder.encode(["uint256", "uint256", "uint256"], [prevRandao, gameId, nonce]));
      return Number(BigInt(digest) % BigInt(modulus));
    });
    if (accepts(rolls)) {
      await setPrevRandao(prevRandao);
      return;
    }
  }
}
