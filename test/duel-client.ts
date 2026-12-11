import type { ContractTransactionResponse, TransactionReceipt } from "ethers";
import { expect } from "chai";
import { fhevm } from "hardhat";

import type { StaticRoulette } from "../types";

export const Item = {
  Oscilloscope: 0,
  Monitor: 1,
  Degausser: 2,
  Overwrite: 3,
  Jammer: 4,
  Grapple: 5,
  Amp: 6,
  Earplugs: 7,
} as const;

export const Pending = { None: 0n, Play: 1n, Entity: 2n, Start: 3n, Item: 4n };

type PendingState = {
  pending: bigint;
  pendingHandle: string;
  pendingSeed: string;
  pendingHostOk: string;
  pendingGuestOk: string;
};

export async function decryptPending(game: PendingState) {
  const start = Date.now();
  const handles = [game.pendingSeed];
  if (game.pending === Pending.Play || game.pending === Pending.Entity) {
    handles.unshift(game.pendingHandle);
  } else if (game.pending === Pending.Start && BigInt(game.pendingHostOk) !== 0n) {
    handles.push(game.pendingHostOk, game.pendingGuestOk);
  }
  const result = await fhevm.publicDecrypt(handles);
  return {
    value: result.clearValues[game.pendingHandle as `0x${string}`] as bigint | undefined,
    seed: result.clearValues[game.pendingSeed as `0x${string}`] as bigint,
    cleartexts: result.abiEncodedClearValues,
    proof: result.decryptionProof,
    decryptMs: Date.now() - start,
  };
}

export async function confirmed(transaction: Promise<ContractTransactionResponse>): Promise<TransactionReceipt> {
  const receipt = await (await transaction).wait();
  if (!receipt) throw new Error("Transaction receipt unavailable");
  return receipt;
}

type TransactionSample = {
  action: string;
  hash: string;
  gas: string;
  decryptMs?: number;
  outcome?: number;
};

export async function playFullGame(
  roulette: StaticRoulette,
  player: string,
  record: (sample: TransactionSample) => void,
  gasLimit?: bigint,
) {
  const randomActionGas = { gasLimit };
  function recordReceipt(action: string, receipt: TransactionReceipt, decryptMs?: number, outcome?: number) {
    record({ action, hash: receipt.hash, gas: receipt.gasUsed.toString(), decryptMs, outcome });
  }

  async function submit(action: string, transaction: Promise<ContractTransactionResponse>) {
    recordReceipt(action, await confirmed(transaction));
  }

  await submit("startGame", roulette.startGame(player, randomActionGas));
  const gameId = await roulette.currentGameOf(player);

  for (let step = 0; step < 200; ++step) {
    const game = await roulette.getGame(gameId);
    if (game.status === 2n) {
      expect(game.winner).to.be.oneOf([0n, 1n]);
      expect(game.sanity[1 - Number(game.winner)]).to.equal(0n);
      return { gameId, winner: game.winner, rounds: game.roundNumber };
    }

    if (game.pending !== 0n || game.activeSide === 1n) {
      const decrypted = game.pending !== 0n ? await decryptPending(game) : undefined;
      let receipt: TransactionReceipt;
      try {
        receipt = await confirmed(
          decrypted
            ? roulette.resolve(gameId, decrypted.cleartexts, decrypted.proof, randomActionGas)
            : roulette.advanceEntity(gameId, randomActionGas),
        );
      } catch (error) {
        // Another EOA can settle this outcome or advance the entity while we submit.
        const refreshed = await roulette.getGame(gameId);
        const encode = (state: typeof game) => roulette.interface.encodeFunctionResult("getGame", [state]);
        if (encode(game) === encode(refreshed)) throw error;
        continue;
      }
      if (decrypted) {
        recordReceipt(
          "resolve",
          receipt,
          decrypted.decryptMs,
          decrypted.value === undefined ? undefined : Number(decrypted.value),
        );
      } else {
        recordReceipt("advanceEntity", receipt);
      }
      continue;
    }

    const items = game.items[0];
    if (!game.jammed[0] && items.includes(BigInt(Item.Overwrite)) && !(game.overwriteUsed & (1n << game.head))) {
      await submit("useItem:overwrite", roulette.useItem(gameId, Item.Overwrite));
    } else if (!game.jammed[0] && !game.overloaded && game.sanity[0] < 5n && items.includes(BigInt(Item.Earplugs))) {
      await submit("useItem:earplugs", roulette.useItem(gameId, Item.Earplugs));
    } else {
      await submit("play:speaker", roulette.play(gameId, true));
    }
  }
  throw new Error("Game did not reach a winner in 200 transactions");
}
