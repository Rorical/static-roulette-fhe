import { appendFileSync, writeFileSync } from "node:fs";
import { deployments, ethers, fhevm } from "hardhat";

import { playFullGame } from "./duel-client";

describe("StaticRoulette Sepolia", function () {
  it("plays a full game and records transaction gas and decryption latency", async function () {
    if (fhevm.isMock) this.skip();
    this.timeout(30 * 60_000);

    const deployment = await deployments.get("StaticRoulette");
    const [player] = await ethers.getSigners();
    const roulette = await ethers.getContractAt("StaticRoulette", deployment.address, player);
    const metrics = process.env.STATIC_ROULETTE_METRICS;
    if (metrics) writeFileSync(metrics, JSON.stringify({ address: deployment.address }) + "\n");

    // A mined block can deal more tapes than the block used for gas estimation.
    const result = await playFullGame(
      roulette,
      player.address,
      (sample) => {
        if (metrics) appendFileSync(metrics, JSON.stringify(sample) + "\n");
      },
      12_000_000n,
    );
    if (metrics) {
      const { gameId, winner, rounds } = result;
      appendFileSync(
        metrics,
        JSON.stringify({ gameId: Number(gameId), winner: Number(winner), rounds: Number(rounds) }) + "\n",
      );
    }
  });
});
