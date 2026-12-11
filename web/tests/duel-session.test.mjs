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
const { arenaAbi, pveAbi, Status, Pending } = await vite.ssrLoadModule("/src/contract.ts");

const { TransactionJournal } = await vite.ssrLoadModule("/src/transaction-journal.ts");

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

function settlementFixture(t, {
  side = 0, pending = Pending.Play, deposits = ZeroHash, after, submitResult, ownerAddress = owner,
} = {}) {
  const view = {
    ...expired, activeSide: side, pending, pendingSeed: cachedHash, pendingHandle: freshHash,
    pendingDepositsOk: deposits,
  };
  const block = { number: 12, timestamp: 100, hash: cachedHash };
  const submit = t.mock.fn(async () => submitResult ?? { status: 1 });
  const emit = t.mock.fn();
  const publicValues = t.mock.fn(async () => ({ abiEncodedClearValues: "0x00", decryptionProof: "0x01" }));
  const session = new DuelSession(
    "", {}, arena, arena.target, "pvp", ownerAddress, { address: ownerAddress }, { submit },
    emit, () => {}, () => true, () => {},
  );
  const applyReceipt = t.mock.fn(async () => ({ view: after ?? expired, changed: true }));
  Object.assign(session, {
    gameId, shown: view, lastBlock: block, applyReceipt,
    decryption: { publicValues },
    refresh: async () => ({ view, changed: false, block }),
  });
  return { session, emit, submit, publicValues, applyReceipt };
}

test("the transport switches from decryption to return only after the proof arrives", async (t) => {
  const { session, emit, submit } = settlementFixture(t);
  let sign;
  session.decryption.publicValues = () => new Promise((resolve) => { sign = resolve; });
  const settling = session.progress();
  const stages = () => emit.mock.calls.map(({ arguments: [packet] }) => packet).filter(({ type }) => type === "progress");
  assert.deepEqual(stages().map(({ stage }) => stage), ["kms"]);
  assert.equal(submit.mock.callCount(), 0);
  sign({ abiEncodedClearValues: "0x00", decryptionProof: "0x01" });
  await settling;
  const [kms, rx] = stages();
  assert.equal(kms.side, 0);
  assert.equal(rx.stage, "rx");
  assert(rx.sequence > kms.sequence);
  session.resetProgress();
  assert.equal(stages().at(-1).stage, "clear");
});

test("a recovered broadcast preserves the journal time and ignores another game's write", (t) => {
  const { session, emit } = settlementFixture(t);
  session.seat = 0;
  const unseenSince = Date.now() - 9000;
  const pending = { intent: "play", unseenSince, game: { contract: arena.target, id: "8" } };
  session.showRecovery(pending);
  assert.equal(emit.mock.callCount(), 0);
  session.showRecovery({ ...pending, game: { ...pending.game, id: gameId.toString() } });
  const [packet] = emit.mock.calls[0].arguments;
  assert.deepEqual(packet, {
    type: "progress", mode: "pvp", gameId: "7", stage: "block", side: 0,
    startedAt: unseenSince, sequence: 1, expectedMs: 12_000,
  });
});

function progressFixture(t, mode, view) {
  const contract = mode === "pvp" ? arena : new Contract(arena.target, pveAbi);
  const block = { number: 20, hash: freshHash, timestamp: 100 };
  const provider = { getBlock: t.mock.fn(async () => block) };
  const packets = [];
  const session = new DuelSession("", provider, contract, contract.target, mode, owner, { address: owner }, {},
    (packet) => packets.push(packet), () => {}, () => true, () => {});
  const readView = t.mock.fn(async () => view);
  Object.assign(session, { gameId, readView, restoreLabels() {}, trackRolls() {} });
  return { session, provider, packets, readView, block,
    stages: () => packets.filter(({ type }) => type === "progress") };
}

test("a recovered confirmed PvE amp clears BLK even when the newer playable head is cached", async (t) => {
  const view = { ...expired, activeSide: 0, amplified: true };
  const { session, packets, stages, readView } = progressFixture(t, "pve", view);
  await session.sync(gameId);
  assert.equal(packets.find(({ type }) => type === "state").view.amplified, true);
  session.showRecovery({ intent: "useItem", game: { id: "7", contract: arena.target } });
  assert.equal(stages().at(-1).stage, "block");
  const recovered = await session.applyReceipt({ status: 1, blockNumber: 19 });
  assert.equal(recovered.changed, false);
  assert.equal(await session.sync(gameId), view);
  assert.equal(await session.progress(), false);
  assert.equal(readView.mock.callCount(), 1);
  assert.deepEqual(stages().map(({ stage }) => stage), ["block", "clear"]);
  assert.equal(session.transport, undefined);
});

test("a recovered write cannot relight a terminal snapshot", async (t) => {
  const { session, stages } = progressFixture(t, "pve", { ...expired, status: Status.Finished, winner: 0 });
  await session.sync(gameId);
  session.showRecovery({ intent: "useItem", game: { id: "7", contract: arena.target } });
  assert.deepEqual(stages(), []);
});

test("a transient observation error restores LINE for the cached commitment at its original age", async (t) => {
  const view = { ...expired, pending: Pending.Play, pendingSeed: cachedHash };
  const { session, provider, stages, readView } = progressFixture(t, "pvp", view);
  await session.sync(gameId);
  provider.getBlock.mock.mockImplementationOnce(async () => { throw new Error("RPC unavailable"); });
  await assert.rejects(session.sync(gameId), /RPC unavailable/);
  session.resetProgress();
  await session.sync(gameId);
  const [first, clear, resumed] = stages();
  assert.equal(first.stage, "peer");
  assert.equal(clear.stage, "clear");
  assert.equal(resumed.stage, "peer");
  assert.equal(resumed.startedAt, first.startedAt);
  assert(resumed.sequence > clear.sequence);
  assert.equal(readView.mock.callCount(), 1);
  await session.sync(0n);
  assert.equal(session.transport, undefined);
});

test("visible but unmined writes retain submission time, including when RX follows a newer LINE", async (t) => {
  const view = { ...expired, pending: Pending.Play, pendingSeed: cachedHash };
  const { session, stages } = progressFixture(t, "pvp", view);
  const submittedAt = Date.now() - 30_000;
  const entry = { hash: cachedHash, sender: owner, nonce: 4, signed: "0x1234",
    intent: "resolve", unseenSince: submittedAt, submittedAt,
    game: { id: "7", contract: arena.target, pendingSeed: cachedHash } };
  const journal = new TransactionJournal({
    getTransactionReceipt: async () => null, getTransaction: async () => ({ nonce: 4, blockNumber: null }),
    getTransactionCount: async () => 4,
  }, "test");
  journal.record = t.mock.fn();
  await assert.rejects(journal.recover(entry), { message: "ERR_TX_PENDING" });
  const [saved] = journal.record.mock.calls[0].arguments;
  assert.equal(saved.unseenSince, undefined);
  assert.equal(saved.submittedAt, submittedAt);
  await session.sync(gameId);
  session.showRecovery(saved);
  const [peer, recovered] = stages();
  assert.equal(recovered.stage, "rx");
  assert.equal(recovered.startedAt, submittedAt);
  assert(recovered.startedAt < peer.startedAt);
  assert(recovered.sequence > peer.sequence);
  assert(Date.now() - recovered.startedAt > recovered.expectedMs);
  await session.sync(gameId);
  assert.equal(stages().length, 2);
});

test("the acting seat settles a play immediately", async (t) => {
  const { session, submit, publicValues } = settlementFixture(t);
  assert.equal(await session.progress(), true);
  assert.deepEqual(publicValues.mock.calls[0].arguments, [[freshHash, cachedHash]]);
  assert.equal(submit.mock.callCount(), 1);
});

test("the guest gets first chance to settle a match before the first turn", async (t) => {
  const { session, submit, publicValues } = settlementFixture(t, {
    pending: Pending.Start, deposits: freshHash, ownerAddress: opponent,
  });
  assert.equal(await session.progress(), true);
  assert.deepEqual(publicValues.mock.calls[0].arguments, [[cachedHash, freshHash]]);
  assert.equal(submit.mock.callCount(), 1);
});

test("the observer waits for the acting seat, then settles a still-pending commitment", async (t) => {
  const { session, emit, submit, publicValues } = settlementFixture(t, { side: 1 });
  assert.equal(await session.progress(), false);
  assert.equal(publicValues.mock.callCount(), 0);
  assert.equal(submit.mock.callCount(), 0);
  assert.equal(emit.mock.callCount(), 0);

  session.pendingObserved.since = performance.now() - 30_000;
  assert.equal(await session.progress(), true);
  assert.equal(submit.mock.callCount(), 1);
});

test("the fallback rechecks the pending commitment after decryption", async (t) => {
  const { session, submit } = settlementFixture(t, { side: 1 });
  assert.equal(await session.progress(), false);
  session.pendingObserved.since = performance.now() - 30_000;
  session.refresh = async () => ({ view: expired, changed: true });
  assert.equal(await session.progress(), true);
  assert.equal(submit.mock.callCount(), 0);
});

test("a losing resolve confirms success when the receipt block consumed its commitment", async (t) => {
  const receipt = { status: 0 };
  const { session, submit, applyReceipt } = settlementFixture(t, { submitResult: receipt });
  assert.equal(await session.progress(), true);
  assert.equal(submit.mock.callCount(), 1);
  assert.deepEqual(applyReceipt.mock.calls[0].arguments, [receipt]);
});

test("a failed resolve still reports an error if the same commitment remains pending", async (t) => {
  const { session } = settlementFixture(t, {
    submitResult: { status: 0 }, after: { ...expired, pending: Pending.Play, pendingSeed: cachedHash },
  });
  await assert.rejects(session.progress(), { message: "ERR_TX_FAILED" });
});

test("PvE replays bundled ejections and plays while spent labels restore separately", (t) => {
  const { session, emit } = settlementFixture(t);
  const block = { number: 13, timestamp: 101, hash: freshHash };
  const next = { ...expired, activeSide: 0, head: 2 };
  const restoreLabels = t.mock.fn();
  Object.assign(session, { mode: "pve", seat: 0, restoreLabels });
  const logs = [
    ["ItemUsed", [gameId, 1, 2]],
    ["TapeEjected", [gameId, 0, cachedHash]],
    ["TapePlayed", [gameId, 1, true, true, false]],
  ].map(([name, args], index) => ({
    ...arena.interface.encodeEventLog(arena.interface.getEvent(name), args), index, blockNumber: block.number,
  }));

  session.emitUpdate(next, block, logs.toReversed());
  const state = emit.mock.calls[0].arguments[0];
  assert.equal(state.spent, null);
  assert.deepEqual(state.events, [
    { name: "ItemUsed", data: { side: 1, item: 2 } },
    { name: "TapeEjected", data: { position: 0, handle: cachedHash } },
    { name: "TapePlayed", data: { side: 1, toSpeaker: true, contaminated: true, doubled: false } },
  ]);
  assert.equal(restoreLabels.mock.calls[0].arguments[4], true);
  assert.equal(restoreLabels.mock.callCount(), 1);
});

test("idle reads recover spent labels after a transient failure without a new state", async (t) => {
  const { session, emit } = settlementFixture(t);
  const view = { ...expired, head: 2, activeSide: 0 };
  let attempts = 0;
  const spent = t.mock.fn(async () => {
    if (++attempts === 1) throw new Error("temporary RPC failure");
    return [false, true];
  });
  Object.assign(session, { seat: 0, shown: view, history: { spent } });
  session.restoreLabels(gameId, view, 13, session.snapshotVersion, true);
  await new Promise(setImmediate);
  assert.ok(session.spentRestore.retryAt > performance.now());
  session.retryReads();
  assert.equal(spent.mock.callCount(), 1);
  session.spentRestore.retryAt = 0;
  session.retryReads();
  session.retryReads();
  await new Promise(setImmediate);

  assert.equal(spent.mock.callCount(), 2);
  assert.equal(session.spentRestore, undefined);
  assert.deepEqual(emit.mock.calls.map((call) => call.arguments[0]), [
    { type: "spent", mode: "pvp", gameId: gameId.toString(), round: view.roundNumber, spent: [false, true] },
  ]);
});

test("spent-label retries share the restoration worker without overlapping private reads", async (t) => {
  const { session } = settlementFixture(t);
  const view = { ...expired, head: 1 };
  let finishPrivateRead;
  const privateRead = new Promise((resolve) => { finishPrivateRead = resolve; });
  const spent = t.mock.fn(async () => [true]);
  Object.assign(session, { seat: 0, shown: view, history: { spent }, readTapes: () => privateRead });
  session.restoreLabels(gameId, view, 13, session.snapshotVersion, false);
  await new Promise(setImmediate);
  session.restoreLabels(gameId, view, 14, ++session.snapshotVersion, true);
  await new Promise(setImmediate);
  assert.equal(spent.mock.callCount(), 0);
  finishPrivateRead([]);
  await session.restoring;
  assert.equal(spent.mock.callCount(), 1);
});

for (const [mode, replays] of [["pve", true], ["pvp", false]]) {
  test(`a ${mode} receipt ${replays ? "replays" : "snapshots"} when the block logs miss their window`, async (t) => {
    const block = { number: 13, timestamp: 101, hash: freshHash };
    const receipt = { status: 1, blockNumber: 13, blockHash: freshHash, hash: cachedHash, logs: [{
      ...arena.interface.encodeEventLog(arena.interface.getEvent("SanityChanged"), [gameId, 1, 4]),
      address: arena.target, transactionHash: cachedHash, index: 0, blockNumber: 13,
    }] };
    const emitUpdate = t.mock.fn();
    const emitSnapshot = t.mock.fn();
    const session = new DuelSession(
      "", { getBlock: async () => block }, arena, arena.target, mode, owner, { address: owner }, {},
      () => {}, () => {}, () => true, () => {},
    );
    Object.assign(session, {
      gameId, shown: expired, lastBlock: { number: 12, timestamp: 100, hash: cachedHash },
      readView: async () => ({ ...expired, sanity: [3, 4] }), isCanonical: async () => true,
      animationLogs: async () => undefined, emitLifecycle() {}, syncProgress() {}, trackRolls() {},
      emitUpdate, emitSnapshot,
    });
    await session.applyReceipt(receipt);
    assert.equal(emitUpdate.mock.callCount(), replays ? 1 : 0);
    assert.equal(emitSnapshot.mock.callCount(), replays ? 0 : 1);
  });
}
