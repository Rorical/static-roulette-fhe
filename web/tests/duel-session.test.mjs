import assert from "node:assert/strict";
import { after, test } from "node:test";
import { Contract, ZeroHash, toQuantity } from "ethers";
import { createServer } from "vite";

const vite = await createServer({
  configFile: false,
  server: { middlewareMode: true, ws: false },
  optimizeDeps: { noDiscovery: true },
});
after(() => vite.close());
const { DuelSession } = await vite.ssrLoadModule("/src/duel-session.ts");
const { arenaAbi, Status, Pending } = await vite.ssrLoadModule("/src/contract.ts");

const arena = new Contract("0x0000000000000000000000000000000000000001", arenaAbi);
const owner = "0x0000000000000000000000000000000000000002";
const opponent = "0x0000000000000000000000000000000000000003";
const gameId = 7n;
const cachedHash = "0x" + "12".repeat(32);
const freshHash = "0x" + "11".repeat(32);
const expired = {
  owner: [owner, opponent], session: [owner, opponent], status: Status.Playing, winner: 2, activeSide: 1,
  roundNumber: 1, overloaded: false, amplified: false, sanity: [3, 3], jammed: [false, false],
  items: [[], []], tapeCount: 3, contaminatedCount: 1, head: 0, knownMask: [0, 0], overwriteUsed: 0,
  pending: Pending.None, pendingHandle: ZeroHash, pendingToSpeaker: false, pendingSeed: ZeroHash,
  pendingItem: 0, pendingDepositsOk: ZeroHash, tier: 0, deadline: 100, privateGame: false,
};

function claimFixture(t, { number = 11, timestamp = 88, hash = freshHash, view = expired } = {}) {
  const provider = {
    getBlock: async () => ({ number, timestamp, hash }),
    send: t.mock.fn(async (method, args) => {
      if (method === "eth_getBlockByNumber") {
        assert.deepEqual(args, ["latest", false]);
        return { number: toQuantity(number), timestamp: toQuantity(timestamp), hash, baseFeePerGas: "0x1" };
      }
      assert.equal(method, "eth_call");
      assert.deepEqual(args, [
        { to: arena.target, data: arena.interface.encodeFunctionData("getGame", [gameId]) },
        { blockHash: hash, requireCanonical: true },
      ]);
      return arena.interface.encodeFunctionResult("getGame", [view]);
    }),
  };
  const stop = new Error("stop at submission");
  const submit = t.mock.fn(async () => { throw stop; });
  const session = new DuelSession(
    "", provider, arena, arena.target, "pvp", owner, { address: owner }, { submit },
    () => {}, () => {}, () => true, () => {},
  );
  Object.assign(session, {
    gameId, seat: 0, shown: expired, lastBlock: { number: 12, timestamp: 100, hash: cachedHash },
  });
  return { session, provider, submit, stop };
}

test("claim checks the RPC's lower head instead of using the cached expiry", async (t) => {
  const { session, provider, submit } = claimFixture(t);
  await session.claimTimeout(gameId);
  assert.equal(provider.send.mock.callCount(), 2);
  assert.equal(submit.mock.callCount(), 0);
});

test("claim checks the current game even when the head matches the cached hash", async (t) => {
  const { session, provider, submit } = claimFixture(t, {
    number: 12, timestamp: 100, hash: cachedHash, view: { ...expired, activeSide: 0 },
  });
  await session.claimTimeout(gameId);
  assert.equal(provider.send.mock.callCount(), 2);
  assert.equal(submit.mock.callCount(), 0);
});

test("claim submits against the fresh block at the exact deadline", async (t) => {
  const { session, submit, stop } = claimFixture(t, { number: 13, timestamp: 100 });
  await assert.rejects(session.claimTimeout(gameId), stop);
  assert.equal(submit.mock.callCount(), 1);
  const [, intent, args, , block] = submit.mock.calls[0].arguments;
  assert.equal(intent, "claimTimeout");
  assert.deepEqual(args, [gameId]);
  assert.equal(block.hash, freshHash);
});
