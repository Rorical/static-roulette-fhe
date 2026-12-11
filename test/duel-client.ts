import type { ContractTransactionResponse, Signer, TransactionReceipt } from "ethers";
import { expect } from "chai";
import { ethers, fhevm } from "hardhat";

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

export async function decryptPending(roulette: Pick<StaticRoulette, "getPending">, id: bigint) {
  const start = Date.now();
  const { kind, handles } = await roulette.getPending(id);
  const outcome = kind === Pending.Play || kind === Pending.Entity ? handles[0] : undefined;
  const seed = outcome ? handles[1] : handles[0];
  const result = await fhevm.publicDecrypt(handles);
  return {
    value: outcome ? (result.clearValues[outcome as `0x${string}`] as bigint) : undefined,
    seed: result.clearValues[seed as `0x${string}`] as bigint,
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

export async function startPve(
  roulette: StaticRoulette,
  owner: Signer,
  session: string,
  stake = 0n,
  expectedPrevious = 0n,
) {
  const input = fhevm.createEncryptedInput(await roulette.getAddress(), await owner.getAddress());
  const encrypted = await input.add64(stake).encrypt();
  return roulette.connect(owner).startGame(encrypted.handles[0], encrypted.inputProof, session, expectedPrevious);
}

export async function approveGame(token: string, game: string, owner: Signer) {
  const operatorAbi = ["function setOperator(address operator, uint48 until)"];
  const chips = new ethers.Contract(token, operatorAbi, owner);
  const block = await ethers.provider.getBlock("latest");
  if (!block) throw new Error("Latest block unavailable");
  await confirmed(chips.setOperator(game, block.timestamp + 86_400));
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
  owner: Signer,
  record: (sample: TransactionSample) => void,
  gasLimit?: bigint,
  session = owner,
) {
  const randomActionGas = { gasLimit };
  function recordReceipt(action: string, receipt: TransactionReceipt, decryptMs?: number, outcome?: number) {
    record({ action, hash: receipt.hash, gas: receipt.gasUsed.toString(), decryptMs, outcome });
  }

  async function submit(action: string, transaction: Promise<ContractTransactionResponse>) {
    recordReceipt(action, await confirmed(transaction));
  }

  await approveGame(await roulette.chips(), await roulette.getAddress(), owner);
  const predecessor = await roulette.currentGameOf(await owner.getAddress());
  await submit("startGame", startPve(roulette, owner, await session.getAddress(), 0n, predecessor));
  const gameId = await roulette.currentGameOf(await owner.getAddress());
  const turns = roulette.connect(session);

  for (let step = 0; step < 200; ++step) {
    const game = await roulette.getGame(gameId);
    if (game.status === 2n) {
      expect(game.winner).to.be.oneOf([0n, 1n]);
      expect(game.sanity[1 - Number(game.winner)]).to.equal(0n);
      return { gameId, winner: game.winner, rounds: game.roundNumber };
    }

    if (game.pending !== 0n || game.activeSide === 1n) {
      let decrypted: Awaited<ReturnType<typeof decryptPending>> | undefined;
      let receipt: TransactionReceipt;
      try {
        if (game.pending !== Pending.None) decrypted = await decryptPending(roulette, gameId);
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
      await submit("useItem:overwrite", turns.useItem(gameId, Item.Overwrite));
    } else if (!game.jammed[0] && !game.overloaded && game.sanity[0] < 5n && items.includes(BigInt(Item.Earplugs))) {
      await submit("useItem:earplugs", turns.useItem(gameId, Item.Earplugs));
    } else {
      await submit("play:speaker", turns.play(gameId, true));
    }
  }
  throw new Error("Game did not reach a winner in 200 transactions");
}
