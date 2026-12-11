import { time } from "@nomicfoundation/hardhat-network-helpers";
import type { ContractTransactionResponse } from "ethers";
import { ethers } from "hardhat";

import type { StaticRoulette, StaticRouletteArena } from "../../types";
import { approveGame, confirmed, decryptPending } from "../duel-client";
import { deployEconomy } from "../duel-fixture";

export const Id = {
  FirstListen: 1,
  Banished: 2,
  ByAThread: 3,
  StaticStorm: 4,
  LongNight: 5,
  SteadyHand: 6,
  Untouchable: 7,
  OpenLine: 8,
  HighWire: 9,
  SignalStrength: 10,
  Regular: 11,
};

export async function setup() {
  const [host, guest, hostSession, guestSession, keeper] = await ethers.getSigners();
  const { chips, leaderboard } = await deployEconomy();
  const sources = [await chips.getAddress(), await leaderboard.getAddress()];
  const pve = await ethers.deployContract("StaticRouletteHarness", sources);
  const arena = await ethers.deployContract("StaticRouletteArena", sources);
  return { chips, leaderboard, sources, pve, arena, host, guest, hostSession, guestSession, keeper };
}

export async function collection(leaderboard: string, pve: string, arena: string) {
  const achievements = await ethers.deployContract("StaticAchievements", [leaderboard, pve, arena]);
  await achievements.waitForDeployment();
  return achievements;
}

export async function setupAchievements() {
  const games = await setup();
  const { chips, leaderboard, pve, arena, host, guest } = games;
  await confirmed(leaderboard.configureWriters(pve, arena));
  const pveAddress = await pve.getAddress();
  const arenaAddress = await arena.getAddress();
  await approveGame(await chips.getAddress(), pveAddress, host);
  for (const owner of [host, guest]) await approveGame(await chips.getAddress(), arenaAddress, owner);
  const achievements = await collection(await leaderboard.getAddress(), pveAddress, arenaAddress);
  return { ...games, pveAddress, arenaAddress, achievements };
}

export async function resolve(game: Pick<StaticRoulette, "getPending" | "resolve">, id: bigint) {
  const { cleartexts, proof } = await decryptPending(game, id);
  return confirmed(game.resolve(id, cleartexts, proof));
}

export async function timeout(arena: StaticRouletteArena, id: bigint) {
  await time.setNextBlockTimestamp((await arena.getGame(id)).deadline);
  return confirmed(arena.claimTimeout(id));
}

export async function measuredClaim(id: number, transaction: Promise<ContractTransactionResponse>) {
  const receipt = await confirmed(transaction);
  if (process.env.ACHIEVEMENT_GAS) console.log(`  Achievement ${id} claim gas: ${receipt.gasUsed}`);
  return receipt;
}
