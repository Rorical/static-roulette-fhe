import { expect } from "chai";
import { fhevm } from "hardhat";

import { confirmed, playFullGame } from "./duel-client";
import { deployHarness } from "./duel-fixture";

describe("StaticRoulette PvE cycles", function () {
  it("reports decrypt cycles and transactions per player move across 48 seeded games", async function () {
    if (!fhevm.isMock) this.skip();
    this.timeout(300_000);

    const { roulette, player } = await deployHarness();
    let moves = 0;
    let cycles = 0;
    let transactions = 0;
    let advances = 0;
    for (let seed = 1n; seed <= 48n; ++seed) {
      await confirmed(roulette.seedSimulation(seed));
      let inMove = false;
      await playFullGame(roulette, player, ({ action }) => {
        // Exclude setup and any opening entity turn. A move runs through the next
        // player action or game end, including any automatic entity responses.
        if (action.startsWith("play:") || action.startsWith("useItem:")) {
          ++moves;
          inMove = true;
        }
        if (!inMove) return;
        ++transactions;
        if (action === "resolve") ++cycles;
        if (action === "advanceEntity") ++advances;
      });
    }
    expect(moves).to.be.greaterThan(48);
    expect(transactions).to.equal(moves + cycles + advances);
    console.table({
      PvE: {
        games: 48,
        moves,
        cycles,
        transactions,
        advances,
        cyclesPerMove: cycles / moves,
        txsPerMove: transactions / moves,
      },
    });
  });
});
