import { Contract, ZeroAddress, ZeroHash, getBigInt, getNumber, isError, type Block, type JsonRpcProvider, type Log, type TransactionReceipt, type Wallet } from "ethers";
import { BurnerTransactions, type FeeBlock } from "./burner-transactions";
import { Pending, Status, pendingHandles, rollPurposes, toView, type GameView, type Mode, type TapeKnowledge } from "./contract";
import { Decryption } from "./decryption";
import { InterfaceError, withDeadline } from "./deadline";
import { DuelHistory } from "./duel-history";
import { timed, timing, waitEstimates, type ProgressStage } from "./timing";
import type { PendingTransaction } from "./transaction-journal";

export const DEAL_GAS = 12_000_000n;
const PLAY_GAS = 1_000_000n;
const ITEM_GAS = 1_500_000n;
const OBSERVED_BLOCKS = 128;
const SPENT_RETRY_MS = 1_500;
const SPENT_RETRY_MAX_MS = 30_000;

type SpentRestore = {
  gameId: bigint;
  view: GameView;
  block: number;
  retryAt: number;
  delay: number;
};
// Give the actor time to decrypt and mine a settlement while the peer watches.
const PVP_SETTLE_GRACE_MS = 30_000;

export class DuelSession {
  private readonly decryption: Decryption;
  private readonly history: DuelHistory;
  private readonly restoration: Decryption;
  private restoring: Promise<void> = Promise.resolve();
  private snapshotVersion = 0;
  private shown?: GameView;
  private gameId = 0n;
  private lastBlock?: Block;
  private seat = -1;
  private matchKey?: string;
  private queueKey?: string;
  private rollGeneration = 0;
  private rollCursor?: number;
  private rollStart?: Block;
  private rollTarget?: Block;
  private rollReading = false;
  private spentRestore?: SpentRestore;
  private spentReading = false;
  private transport?: { stage: ProgressStage; side: number; key?: string };
  private progressSequence = 0;
  private pendingObserved?: { seed: GameView["pendingSeed"]; since: number; startedAt: number };

  constructor(
    rpc: string,
    private readonly provider: JsonRpcProvider,
    readonly duel: Contract,
    readonly address: string,
    readonly mode: Mode,
    private readonly owner: string,
    private readonly burner: Wallet,
    private readonly transactions: BurnerTransactions,
    private readonly emit: (message: object) => void,
    private readonly revealAmounts: (game: DuelSession, view: GameView) => void,
    private readonly isConnected: () => boolean,
    private readonly refunded: () => void,
  ) {
    this.decryption = new Decryption(rpc, [address], burner.address, burner);
    this.restoration = new Decryption(rpc, [address], burner.address, burner);
    this.history = new DuelHistory(provider, duel, address);
  }

  get id(): bigint { return this.gameId; }
  get view(): GameView | undefined { return this.shown; }
  get observing(): boolean {
    return this.mode === "pvp" && (this.shown?.status === Status.Waiting || this.shown?.status === Status.Playing);
  }

  dispose(): void {
    this.snapshotVersion++;
    this.spentRestore = undefined;
    this.rollGeneration++;
    this.decryption.dispose();
    this.restoration.dispose();
  }

  warm(): void {
    this.decryption.warm();
  }

  encryptStake(amount: bigint) {
    return this.decryption.encryptStake(this.address, this.owner, amount);
  }

  async currentId(): Promise<bigint> {
    return this.duel.currentGameOf(this.owner);
  }

  async sync(current: bigint): Promise<GameView | undefined> {
    if (current !== this.gameId) this.selectGame(current);
    if (this.gameId) return (await this.refresh()).view;
  }

  reopen(): void {
    this.matchKey = undefined;
    this.queueKey = undefined;
    this.spentRestore = undefined;
    this.pendingObserved = undefined;
    this.shown = undefined;
    this.lastBlock = undefined;
    this.snapshotVersion++;
    this.resetRolls();
  }

  private resetRolls(): void {
    this.rollGeneration++;
    this.rollCursor = undefined;
    this.rollStart = undefined;
    this.rollTarget = undefined;
    this.matchKey = undefined;
    this.queueKey = undefined;
    this.transport = undefined;
    this.progressSequence = 0;
    this.emit({ type: "deskReset" });
  }

  async afterEntry(receipt: TransactionReceipt, knownId?: bigint): Promise<void> {
    const topics = ["GameCreated", ...(this.mode === "pvp" ? ["GameMatched"] : [])]
      .map((name) => this.duel.interface.getEvent(name)!.topicHash);
    const created = receipt.logs.find((log) => log.address === this.address && topics.includes(log.topics[0]));
    const current = await this.currentId();
    const entered = knownId ?? (created ? BigInt(created.topics[1]) : current);
    if (!current) throw new InterfaceError("ERR_TX_FAILED");
    if (entered !== current) {
      await this.sync(current);
      return;
    }
    if (current !== this.gameId) this.selectGame(current);
    await timed("receipt.apply", this.applyReceipt(receipt));
  }

  async move(method: "useItem" | "play", argument: number | boolean): Promise<void> {
    if (!this.gameId) throw new InterfaceError("ERR_NO_GAME");
    const { view, changed, block } = await this.refresh();
    if (!changed && view.status === Status.Playing && view.activeSide === this.seat && !view.pending &&
        (!view.deadline || view.deadline > block.timestamp)) {
      if (view.session[this.seat] !== this.burner.address) throw new InterfaceError("ERR_SESSION_KEY");
      const gas = method === "play" ? PLAY_GAS : ITEM_GAS;
      this.warm();
      this.emitProgress("tx", this.seat);
      const receipt = await this.submit(method, [this.gameId, argument], gas, block,
        (submittedAt) => this.emitProgress("block", this.seat, undefined, submittedAt));
      if (receipt?.status !== 1) {
        const latest = await this.refresh();
        if (latest.changed) {
          if (this.transport?.stage === "tx" || this.transport?.stage === "block") this.resetProgress();
          return;
        }
        throw new InterfaceError("ERR_TX_FAILED");
      }
      await this.progress((await timed("receipt.apply", this.applyReceipt(receipt))).view);
      return;
    }
    await this.progress(view);
  }

  async claimTimeout(gameId: bigint): Promise<void> {
    if (this.mode !== "pvp" || !this.gameId || gameId !== this.gameId) return;
    // Bypass the display cache and pin the game read to the timestamp's block.
    const header: { hash: string; timestamp: string; baseFeePerGas: string } | null =
      await this.provider.send("eth_getBlockByNumber", ["latest", false]);
    if (!header?.hash) throw new InterfaceError("ERR_CHAIN");
    const data = this.duel.interface.encodeFunctionData("getGame", [gameId]);
    const result: string = await this.provider.send("eth_call", [
      { to: this.address, data }, { blockHash: header.hash, requireCanonical: true },
    ]);
    const view = toView(this.duel.interface.decodeFunctionResult("getGame", result)[0]);
    const seat = view.owner.indexOf(this.owner);
    if (gameId !== this.gameId || seat === -1 || view.status !== Status.Playing || view.activeSide !== 1 - seat ||
        view.pending || !view.deadline || view.deadline > getNumber(header.timestamp)) return;
    await this.settle("claimTimeout", [gameId], { hash: header.hash, baseFeePerGas: getBigInt(header.baseFeePerGas) });
  }

  private canSettlePending(view: GameView): boolean {
    if (this.mode === "pve") return true;
    const seat = view.owner.indexOf(this.owner);
    if (seat === -1) return false;
    const actor = this.pendingActor(view);
    if (seat === actor) return true;
    return performance.now() - this.observePending(view).since >= PVP_SETTLE_GRACE_MS;
  }

  private observePending(view: GameView) {
    if (this.pendingObserved?.seed !== view.pendingSeed) {
      this.pendingObserved = { seed: view.pendingSeed, since: performance.now(), startedAt: Date.now() };
    }
    return this.pendingObserved;
  }

  async progress(initial = this.shown): Promise<boolean> {
    let view = initial;
    let progressed = false;
    while (view?.status === Status.Playing && (view.pending || (this.mode === "pve" && view.activeSide === 1))) {
      if (view.pending && !this.canSettlePending(view)) break;
      progressed = true;
      this.emit({ type: "waiting", command: "settle", stage: this.mode === "pve" && view.activeSide === 1 ? "entity" : "deck" });
      if (view.pending) {
        // getGame carries every handle in the verifier's order, including Arena deposits.
        this.emitProgress("kms", this.pendingActor(view), view.pendingSeed);
        const handles = pendingHandles(view);
        let block = this.lastBlock!;
        const [proof] = await Promise.all([
          this.decryption.publicValues(handles),
          this.mode === "pve" ? this.transactions.prepareFees(block) : undefined,
        ]);
        if (this.mode === "pvp") {
          const latest = await timed("settle.refresh", this.refresh());
          if (latest.view.pendingSeed !== view.pendingSeed) {
            view = latest.view;
            continue;
          }
          block = latest.block;
        }
        this.emitProgress("rx", this.pendingActor(view), view.pendingSeed);
        view = await this.settle("resolve", [this.gameId, proof.abiEncodedClearValues, proof.decryptionProof], block);
      } else {
        this.emitProgress("rx", view.activeSide);
        view = await this.settle("advanceEntity", [this.gameId], this.lastBlock!);
      }
    }
    return progressed;
  }

  private pendingActor(view: GameView): number {
    // The guest publishes the initial commitment before Arena draws the first turn.
    return view.pending === Pending.Start && this.mode === "pvp" ? 1 : view.activeSide;
  }

  private emitProgress(stage: ProgressStage, side: number, key?: string, startedAt = Date.now()): void {
    if (!this.isConnected() || !this.gameId || side < 0 || side > 1) return;
    if (this.transport?.stage === stage && this.transport.side === side && this.transport.key === key) return;
    this.transport = stage === "clear" ? undefined : { stage, side, key };
    this.emit({ type: "progress", mode: this.mode, gameId: this.gameId.toString(),
      stage, side, startedAt, sequence: ++this.progressSequence, expectedMs: waitEstimates[stage] });
  }

  showRecovery(pending: PendingTransaction): void {
    if (pending.game?.id !== this.gameId.toString() || pending.game.contract !== this.address) return;
    if (this.shown?.status !== Status.Playing) return;
    const startedAt = pending.submittedAt ?? pending.unseenSince;
    if (pending.intent === "play" || pending.intent === "useItem") {
      this.emitProgress("block", this.seat, undefined, startedAt);
    } else if (this.shown?.pending && this.shown.pendingSeed === pending.game.pendingSeed && pending.intent === "resolve") {
      this.emitProgress("rx", this.pendingActor(this.shown), this.shown.pendingSeed, startedAt);
    } else if (pending.intent === "advanceEntity") {
      this.emitProgress("rx", 1, undefined, startedAt);
    }
  }

  resetProgress(keepPendingTransaction = false): void {
    if (!this.transport) return;
    if (keepPendingTransaction && (this.transport.stage === "block" || this.transport.stage === "rx")) return;
    this.emitProgress("clear", this.transport.side);
  }

  private syncProgress(view: GameView): void {
    if (view.status !== Status.Playing || !view.pending) this.pendingObserved = undefined;
    if (view.status !== Status.Playing || (!view.pending && (this.mode === "pvp" || view.activeSide === this.seat))) {
      this.resetProgress();
      return;
    }
    if (this.mode !== "pvp" || !view.roundNumber || !view.pending || this.pendingActor(view) === this.seat) return;
    const observation = this.observePending(view);
    if (this.transport?.key === view.pendingSeed && (this.transport.stage === "kms" || this.transport.stage === "rx")) return;
    // The peer's internal stages are only visible if this desk takes over settlement.
    this.emitProgress("peer", this.pendingActor(view), view.pendingSeed, observation.startedAt);
  }

  private submit(
    intent: Parameters<BurnerTransactions["submit"]>[1], args: unknown[], gas: bigint, block: FeeBlock,
    onBroadcast?: (submittedAt: number) => void,
  ) {
    if (!this.isConnected()) throw new InterfaceError("ERR_NO_WALLET");
    return this.transactions.submit(this.duel, intent, args, gas, block, {
      contract: this.address, id: this.gameId.toString(), pendingSeed: this.shown?.pendingSeed,
    }, onBroadcast);
  }

  private async settle(
    method: "resolve" | "advanceEntity" | "claimTimeout", args: unknown[], block: FeeBlock,
  ): Promise<GameView> {
    const seed = this.shown?.pendingSeed;
    let receipt: TransactionReceipt | null = null;
    try {
      receipt = await this.submit(method, args, DEAL_GAS, block);
    } catch (error) {
      if (!isError(error, "CALL_EXCEPTION") &&
          !(method === "resolve" && error instanceof InterfaceError && error.message === "ERR_TX_FAILED")) throw error;
    }
    if (receipt?.status === 1) return (await timed("receipt.apply", this.applyReceipt(receipt))).view;
    // A failed resolve receipt can share a block with the successful settlement.
    const next = receipt && method === "resolve"
      ? await this.applyReceipt(receipt)
      : await this.refresh();
    if (next.view.status === Status.Playing &&
        (method === "resolve" ? next.view.pendingSeed === seed : !next.changed)) {
      throw new InterfaceError("ERR_TX_FAILED");
    }
    return next.view;
  }

  private selectGame(gameId: bigint): void {
    this.gameId = gameId;
    this.seat = -1;
    this.reopen();
    this.decryption.reset();
    this.restoration.reset();
  }

  private async latestBlock(): Promise<Block> {
    const block = await this.provider.getBlock("latest");
    if (!block?.hash) throw new InterfaceError("ERR_CHAIN");
    return block;
  }

  private async isCanonical(number: number, header: Block | Promise<Block | null>): Promise<boolean> {
    const cursor = this.lastBlock;
    if (!cursor) return true;
    if (number < cursor.number) return false;
    if (number > cursor.number + 1) return (await this.provider.getBlock(cursor.number))?.hash === cursor.hash;
    const block = await header;
    return (number === cursor.number ? block?.hash : block?.parentHash) === cursor.hash;
  }

  private async readView(blockTag: number): Promise<GameView> {
    return toView(await this.duel.getGame(this.gameId, { blockTag }));
  }

  private async refresh(): Promise<{ view: GameView; changed: boolean; block: Block }> {
    const block = await this.latestBlock();
    // A lagging endpoint cannot invalidate a head it has not reached yet.
    if (this.shown && this.lastBlock && block.number < this.lastBlock.number) {
      this.syncProgress(this.shown);
      return { view: this.shown, changed: false, block: this.lastBlock };
    }
    // A matching block hash also rules out a write from another tab.
    if (this.shown && block.hash === this.lastBlock?.hash) {
      this.syncProgress(this.shown);
      return { view: this.shown, changed: false, block };
    }
    const [view, canonical] = await Promise.all([this.readView(block.number), this.isCanonical(block.number, block)]);
    const changed = !canonical || !sameView(this.shown, view);
    if (!canonical) this.transactions.invalidateNonce();
    if (changed) {
      if (!canonical) this.resetRolls();
      const cursor = this.lastBlock;
      const logs = canonical && cursor && block.number === cursor.number + 1
        ? await this.animationLogs(block.number)
        : undefined;
      this.emitLifecycle(view, block.timestamp);
      if (logs?.length && logs.every((log) => log.transactionHash === logs[0].transactionHash)) {
        this.emitUpdate(view, block, logs);
      } else {
        this.emitSnapshot(view, block);
      }
    } else if (this.mode === "pvp" && view.status === Status.Playing && !view.pending && view.deadline &&
        this.lastBlock && this.lastBlock.timestamp < view.deadline && view.deadline <= block.timestamp) {
      // Expiry can happen in a block that leaves the game view unchanged.
      this.emitState(view, block.timestamp, [], [], null);
    }
    this.syncProgress(view);
    this.trackRolls(block);
    this.lastBlock = block;
    return { view, changed, block };
  }

  async applyReceipt(receipt: TransactionReceipt): Promise<{ view: GameView; changed: boolean }> {
    const number = receipt.blockNumber;
    // Recovery may already have published the head. Recheck that head, never replay backward.
    if (this.lastBlock && number <= this.lastBlock.number) return this.refresh();
    const started = performance.now();
    const header = this.provider.getBlock(number);
    const reads = Promise.all([
      this.shown && this.lastBlock?.number !== number - 1 ? this.readView(number - 1) : this.shown,
      this.animationLogs(number),
    ]);
    void reads.catch(() => {});
    const [block, view, canonical] = await Promise.all([
      header, this.readView(number), this.isCanonical(number, header),
    ]);
    if (!canonical || block?.hash !== receipt.blockHash) {
      this.transactions.invalidateNonce();
      return this.refresh();
    }
    timing("receipt.view", started);
    const prefetch = this.mode === "pve" && view.pending && view.status === Status.Playing;
    const decryptStartedAt = Date.now();
    if (prefetch) {
      // Start decryption while optional animation data is still in flight.
      void this.decryption.publicValues(pendingHandles(view)).catch(() => {});
    }
    const [parent, blockLogs] = await reads;
    const logs = receipt.logs.filter((log) => log.address === this.address &&
      log.topics[1] && BigInt(log.topics[1]) === this.gameId);
    this.emitLifecycle(view, block.timestamp);
    const changed = !sameView(this.shown, view);
    const blockMatches = blockLogs?.length === logs.length &&
      blockLogs.every((log) => log.transactionHash === receipt.hash);
    // Block logs often miss the one-second window. A PvE game only moves through this
    // session, so its receipt is enough unless the block shows another writer. Without
    // this, a hit healed in the same settlement collapses into a snapshot with no hurt.
    const receiptSuffices = this.mode === "pve" &&
      !blockLogs?.some((log) => log.transactionHash !== receipt.hash);
    if (sameView(this.shown, parent) && (blockMatches || receiptSuffices)) {
      this.emitUpdate(view, block, logs);
    } else {
      this.emitSnapshot(view, block);
    }
    this.syncProgress(view);
    if (prefetch) this.emitProgress("kms", this.pendingActor(view), view.pendingSeed, decryptStartedAt);
    this.lastBlock = block;
    this.trackRolls(block, number - 1);
    return { view, changed };
  }

  private animationLogs(block: number): Promise<Log[] | undefined> {
    // Public state should only wait briefly for optional animation history.
    return withDeadline(this.history.logs(this.gameId, block, block), 1_000, new Error("Animation logs unavailable"))
      .catch(() => undefined);
  }

  private trackRolls(block: Block, precedingBlock?: number): void {
    if (!this.rollStart && this.rollCursor === undefined) {
      if (precedingBlock !== undefined) this.rollCursor = precedingBlock;
      else this.rollStart = block;
    }
    this.rollTarget = block;
    this.retryRolls();
  }

  retryReads(): void {
    this.retryRolls();
    this.retrySpent();
  }

  private retryRolls(): void {
    if (this.rollReading || !this.rollTarget || this.rollCursor === this.rollTarget.number) return;
    this.rollReading = true;
    const generation = this.rollGeneration;
    void this.readRolls(generation).catch(() => {
      // Leave the cursor in place so idle desks also retry the same interval.
    }).finally(() => { this.rollReading = false; });
  }

  private async readRolls(generation: number): Promise<void> {
    const gameId = this.gameId;
    const start = this.rollStart;
    if (this.rollCursor === undefined && start) {
      const log = await this.history.latestRoll(gameId, start.number);
      if (!(await this.rollHeadIsCurrent(start, generation))) return;
      if (log) this.emitRoll(log);
      this.rollCursor = start.number;
      this.rollStart = undefined;
    }
    while (generation === this.rollGeneration && this.rollTarget && this.rollCursor !== undefined &&
        this.rollCursor < this.rollTarget.number) {
      const target = this.rollTarget;
      const from = this.rollCursor + 1;
      const end = Math.min(target.number, from + OBSERVED_BLOCKS - 1);
      const logs = await this.history.logs(gameId, from, end, ["SeedRevealed"]);
      if (!(await this.rollHeadIsCurrent(target, generation))) return;
      for (const log of logs) this.emitRoll(log);
      this.rollCursor = end;
    }
  }

  private async rollHeadIsCurrent(block: Block, generation: number): Promise<boolean> {
    const header = await this.provider.getBlock(block.number);
    return generation === this.rollGeneration && header?.hash === block.hash;
  }

  private emitRoll(log: Log): void {
    const parsed = this.duel.interface.parseLog(log);
    if (parsed?.name !== "SeedRevealed") return;
    this.emit({
      type: "roll", gameId: this.gameId.toString(), mode: this.mode,
      seed: parsed.args.seed.toString(), txHash: log.transactionHash, purpose: rollPurposes[Number(parsed.args.kind)],
    });
  }

  private emitUpdate(view: GameView, block: Block, logs: readonly Log[]): void {
    const hasEjection = logs.some((log) =>
      log.topics[0] === this.duel.interface.getEvent("TapeEjected")!.topicHash);
    if (!this.shown?.roundNumber || !logs.length || (hasEjection && this.mode === "pvp")) {
      this.emitSnapshot(view, block);
      return;
    }
    // A PvE receipt can contain other moves with an ejection. Replay in log order
    // and restore the spent labels independently of animation and turn settlement.
    const events = this.history.decode(logs);
    this.shown = view;
    this.emitState(view, block.timestamp, events, [], null);
    const needsSpent = hasEjection || this.spentRestore?.view.roundNumber === view.roundNumber;
    this.restoreLabels(this.gameId, view, block.number, ++this.snapshotVersion, needsSpent);
  }

  private emitLifecycle(view: GameView, chainTime: number): void {
    this.seat = view.owner.indexOf(this.owner);
    if (this.seat === -1) return;
    const gameId = this.gameId.toString();
    if (this.mode === "pvp" && (view.status === Status.Waiting ||
        view.status === Status.Playing || view.status === Status.Cancelled)) {
      let status = "playable";
      if (view.status === Status.Waiting) status = "waiting";
      if (view.pending === Pending.Start) status = "verifying";
      if (view.status === Status.Cancelled) status = view.owner[1] === ZeroAddress ? "cancelled" : "refunded";
      const key = gameId + status;
      if (this.queueKey !== key) {
        this.queueKey = key;
        this.emit({ type: "queue", gameId, tier: view.tier, private: view.privateGame, status });
        if (status === "refunded") this.refunded();
      }
    }
    if (!view.roundNumber || view.status === Status.Cancelled) {
      this.emitClock(view, gameId, chainTime);
      return;
    }
    const opponent = view.owner[1 - this.seat];
    const sessionReady = view.session[this.seat] === this.burner.address;
    const terminal = view.status === Status.Finished || view.status === Status.Abandoned;
    const key = [gameId, this.seat, opponent, sessionReady, terminal].join(":");
    if (this.matchKey !== key) {
      this.matchKey = key;
      this.emit({
        type: "match", gameId, mode: this.mode, seat: this.seat, opponent: opponent === ZeroAddress ? null : opponent,
        tier: this.mode === "pvp" ? view.tier : null, sessionReady, terminal,
      });
    }
    this.emitClock(view, gameId, chainTime);
  }

  private emitClock(view: GameView, gameId: string, chainTime: number): void {
    if (this.mode !== "pvp") return;
    const deadline = view.status === Status.Playing && !view.pending ? view.deadline || null : null;
    this.emit({ type: "clock", mode: this.mode, gameId, deadline, chainTime });
  }

  private emitState(view: GameView, chainTime: number, events: object[], knowledge: TapeKnowledge[], spent: boolean[] | null): void {
    if (this.seat === -1 || !view.roundNumber) return;
    const identity = { mode: this.mode, gameId: this.gameId.toString() };
    this.emit({ type: "state", ...identity, view, chainTime, events, knowledge, spent });
    if (view.status === Status.Finished || (this.mode === "pve" && view.roundNumber === 1)) this.revealAmounts(this, view);
  }

  private emitSnapshot(view: GameView, block: Block): void {
    this.shown = view;
    this.emitState(view, block.timestamp, [], [], []);
    this.restoreLabels(this.gameId, view, block.number, ++this.snapshotVersion, true);
  }

  private restoreLabels(gameId: bigint, view: GameView, block: number, version: number, needsSpent: boolean): void {
    const previous = this.spentRestore;
    const sameRound = previous?.gameId === gameId && previous.view.roundNumber === view.roundNumber;
    this.spentRestore = needsSpent && this.seat !== -1 && view.roundNumber && view.head
      ? { gameId, view, block, retryAt: sameRound ? previous.retryAt : 0,
        delay: sameRound ? previous.delay : SPENT_RETRY_MS }
      : undefined;
    this.retrySpent();
    if (this.seat === -1 || !view.roundNumber) return;
    const round = view.roundNumber;
    const isCurrent = () => this.gameId === gameId && this.snapshotVersion === version && this.shown?.roundNumber === round;
    // Labels are optional and use a separate worker so a relayer outage cannot block a turn.
    this.restoring = this.restoring.then(async () => {
      if (!isCurrent()) return;
      const identity = { mode: this.mode, gameId: gameId.toString(), round };
      try {
        const knowledge = await this.readTapes(view, block, this.restoration, gameId);
        if (knowledge.length && isCurrent()) this.emit({ type: "knowledge", ...identity, knowledge });
      } catch {
        // Keep the confirmed view when private labels cannot be read.
      }
    }).catch(() => { /* The public turn remains usable. */ });
  }

  private retrySpent(): void {
    const request = this.spentRestore;
    if (!request || this.spentReading || performance.now() < request.retryAt) return;
    this.spentReading = true;
    const { gameId, view, block } = request;
    // The restoration worker serves one request at a time.
    this.restoring = this.restoring.then(async () => {
      if (this.spentRestore !== request) return;
      const spent = await this.history.spent(gameId, view, block, this.restoration);
      if (this.spentRestore !== request) return;
      this.spentRestore = undefined;
      this.emit({ type: "spent", mode: this.mode, gameId: gameId.toString(), round: view.roundNumber, spent });
    }).catch(() => {
      if (this.spentRestore !== request) return;
      request.retryAt = performance.now() + request.delay;
      request.delay = Math.min(request.delay * 2, SPENT_RETRY_MAX_MS);
    }).finally(() => { this.spentReading = false; });
  }

  private async readTapes(
    view: GameView, blockTag: number, decryption = this.decryption, gameId = this.gameId,
  ): Promise<TapeKnowledge[]> {
    const seat = view.owner.indexOf(this.owner);
    if (seat < 0 || view.session[seat] !== this.burner.address) return [];
    const positionIsKnown = (position: number) => (view.knownMask[seat] & (1 << position)) !== 0;
    const hasOverwrite = (position: number) => (view.overwriteUsed & (1 << position)) !== 0;
    const positions = Array.from({ length: view.tapeCount }, (_, position) => position)
      .slice(view.head).filter(positionIsKnown);
    if (positions.length === 0) return [];

    const [contaminated, overwritten] = await this.duel.tapeHandles(gameId, { blockTag }) as [
      `0x${string}`[], `0x${string}`[],
    ];
    const acl = new Contract(await decryption.aclAddress(), [
      "function persistAllowed(bytes32 handle, address account) view returns (bool)",
    ], this.provider);

    const handlePairs = await Promise.all(positions.map(async (position) => {
      const wasWritten = hasOverwrite(position);
      const overwriteHandle = overwritten[position];
      const canReadOverwrite = wasWritten && overwriteHandle !== ZeroHash &&
        await acl.persistAllowed(overwriteHandle, this.burner.address, { blockTag });
      return {
        position,
        wasWritten,
        kindHandle: wasWritten ? undefined : contaminated[position],
        overwriteHandle: canReadOverwrite ? overwriteHandle : undefined,
      };
    }));
    const handles = handlePairs.flatMap(({ kindHandle, overwriteHandle }) =>
      [kindHandle, overwriteHandle].filter((handle) => handle !== undefined));
    const values = await decryption.privateValues(this.address, handles);
    return handlePairs.map(({ position, wasWritten, kindHandle, overwriteHandle }) => ({
      position,
      contaminated: wasWritten || (kindHandle !== undefined && values.get(kindHandle) === true),
      overwritten: overwriteHandle ? values.get(overwriteHandle) === true : null,
    }));
  }
}

function sameView(left?: GameView, right?: GameView): boolean {
  return JSON.stringify(left) === JSON.stringify(right);
}
