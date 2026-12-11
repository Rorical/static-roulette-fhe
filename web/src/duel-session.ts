import { Contract, ZeroAddress, ZeroHash, isError, type Block, type JsonRpcProvider, type Log, type TransactionReceipt, type Wallet } from "ethers";
import { BurnerTransactions } from "./burner-transactions";
import { Pending, Status, pendingHandles, rollPurposes, toView, type GameView, type Mode, type TapeKnowledge } from "./contract";
import { Decryption } from "./decryption";
import { InterfaceError } from "./deadline";
import { DuelHistory } from "./duel-history";

export const DEAL_GAS = 12_000_000n;
const PLAY_GAS = 1_000_000n;
const ITEM_GAS = 1_500_000n;
const OBSERVED_BLOCKS = 128;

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
  private readonly shownRolls = new Set<string>();
  private deadline?: number | null;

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
  ) {
    this.decryption = new Decryption(rpc, [address], burner.address, burner);
    this.restoration = new Decryption(rpc, [address], burner.address, burner);
    this.history = new DuelHistory(provider, duel, address, this.decryption);
  }

  get id(): bigint { return this.gameId; }
  get view(): GameView | undefined { return this.shown; }
  get observing(): boolean {
    return this.mode === "pvp" && (this.shown?.status === Status.Waiting || this.shown?.status === Status.Playing);
  }

  dispose(): void {
    this.snapshotVersion++;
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
    this.deadline = undefined;
    this.shown = undefined;
    this.lastBlock = undefined;
    this.snapshotVersion++;
  }

  async afterEntry(receipt: TransactionReceipt, knownId?: bigint): Promise<GameView> {
    const topics = ["GameCreated", ...(this.mode === "pvp" ? ["GameMatched"] : [])]
      .map((name) => this.duel.interface.getEvent(name)!.topicHash);
    const created = receipt.logs.find((log) => log.address === this.address && topics.includes(log.topics[0]));
    const id = knownId ?? (created ? BigInt(created.topics[1]) : await this.currentId());
    if (!id) throw new InterfaceError("ERR_TX_FAILED");
    this.selectGame(id);
    return (await this.applyReceipt(receipt)).view;
  }

  async move(method: "useItem" | "play", argument: number | boolean): Promise<void> {
    if (!this.gameId) throw new InterfaceError("ERR_NO_GAME");
    const { view, changed, block } = await this.refresh();
    if (!changed && view.status === Status.Playing && view.activeSide === this.seat && !view.pending &&
        (!view.deadline || view.deadline > block.timestamp)) {
      if (view.session[this.seat] !== this.burner.address) throw new InterfaceError("ERR_SESSION_KEY");
      const gas = method === "play" ? PLAY_GAS : ITEM_GAS;
      this.warm();
      const receipt = await this.submit(method, [this.gameId, argument], gas, block);
      if (receipt?.status !== 1) {
        if ((await this.refresh()).changed) return;
        throw new InterfaceError("ERR_TX_FAILED");
      }
      await this.progress((await this.applyReceipt(receipt)).view);
      return;
    }
    await this.progress(view);
  }

  async claimTimeout(gameId: bigint): Promise<void> {
    if (this.mode !== "pvp" || !this.gameId || gameId !== this.gameId) return;
    const { view, block } = await this.refresh();
    if (view.status !== Status.Playing || view.pending || !view.deadline || view.deadline > block.timestamp) return;
    await this.settle("claimTimeout", [this.gameId], block);
  }

  async progress(initial = this.shown): Promise<void> {
    let view = initial;
    while (view?.status === Status.Playing && (view.pending || (this.mode === "pve" && view.activeSide === 1))) {
      this.emit({ type: "waiting", stage: this.mode === "pve" && view.activeSide === 1 ? "entity" : "deck" });
      if (view.pending) {
        const pending = await this.duel.getPending(this.gameId, { blockTag: this.lastBlock!.number });
        const handles = [...pending.handles] as `0x${string}`[];
        // The getter gives the relayer order. The view also identifies the commitment on refresh.
        if (!sameHandles(handles, pendingHandles(view))) throw new InterfaceError("ERR_CHAIN");
        const { abiEncodedClearValues, decryptionProof } = await this.decryption.publicValues(handles);
        const latest = await this.refresh();
        if (latest.view.pending !== view.pending || !sameHandles(handles, pendingHandles(latest.view))) {
          view = latest.view;
          continue;
        }
        view = await this.settle("resolve", [this.gameId, abiEncodedClearValues, decryptionProof], latest.block);
      } else {
        const latest = await this.refresh();
        view = latest.changed ? latest.view : await this.settle("advanceEntity", [this.gameId], latest.block);
      }
    }
  }

  private submit(
    intent: Parameters<BurnerTransactions["submit"]>[1], args: unknown[], gas: bigint, block: Block,
  ) {
    if (!this.isConnected()) throw new InterfaceError("ERR_NO_WALLET");
    return this.transactions.submit(this.duel, intent, args, gas, block, {
      contract: this.address, id: this.gameId.toString(), pendingSeed: this.shown?.pendingSeed,
    });
  }

  private async settle(
    method: "resolve" | "advanceEntity" | "claimTimeout", args: unknown[], block: Block,
  ): Promise<GameView> {
    let receipt: TransactionReceipt | null = null;
    try {
      receipt = await this.submit(method, args, DEAL_GAS, block);
    } catch (error) {
      if (!isError(error, "CALL_EXCEPTION")) throw error;
    }
    if (receipt?.status === 1) return (await this.applyReceipt(receipt)).view;
    const next = await this.refresh();
    if (!next.changed && next.view.status === Status.Playing) throw new InterfaceError("ERR_TX_FAILED");
    return next.view;
  }

  private selectGame(gameId: bigint): void {
    this.gameId = gameId;
    this.shownRolls.clear();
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
    // A matching block hash also rules out a write from another tab.
    if (this.shown && block.hash === this.lastBlock?.hash) return { view: this.shown, changed: false, block };
    const [view, canonical] = await Promise.all([this.readView(block.number), this.isCanonical(block.number, block)]);
    const changed = !canonical || !sameView(this.shown, view);
    if (!canonical) this.transactions.invalidateNonce();
    if (changed) {
      // Replay a single foreign write when its pre-state is still the displayed desk.
      const cursor = this.lastBlock;
      if (canonical && cursor) {
        const from = Math.max(cursor.number + 1, block.number - OBSERVED_BLOCKS + 1);
        const logs = await this.history.logs(this.gameId, from, block.number).catch(() => []);
        this.emitLifecycle(view);
        this.emitRolls(logs);
        if (from === cursor.number + 1 && logs.length &&
            logs.every((log) => log.transactionHash === logs[0].transactionHash)) {
          await this.emitUpdate(view, block.number, logs);
        } else {
          await this.emitSnapshot(view, block.number);
        }
      } else {
        await this.emitSnapshot(view, block.number);
      }
    }
    this.lastBlock = block;
    return { view, changed, block };
  }

  async applyReceipt(receipt: TransactionReceipt): Promise<{ view: GameView; changed: boolean }> {
    const number = receipt.blockNumber;
    const header = this.provider.getBlock(number);
    const [block, view, parent, canonical, blockLogs] = await Promise.all([
      header,
      this.readView(number),
      this.shown && this.lastBlock?.number !== number - 1 ? this.readView(number - 1) : this.shown,
      this.isCanonical(number, header),
      this.history.logs(this.gameId, number, number).catch(() => undefined),
    ]);
    if (block?.hash !== receipt.blockHash) {
      this.transactions.invalidateNonce();
      return this.refresh();
    }
    if (!canonical) this.transactions.invalidateNonce();
    const logs = receipt.logs.filter((log) => log.address === this.address &&
      log.topics[1] && BigInt(log.topics[1]) === this.gameId);
    this.emitLifecycle(view);
    this.emitRolls(logs);
    const changed = !canonical || !sameView(this.shown, view);
    if (canonical && sameView(this.shown, parent) && blockLogs?.length === logs.length &&
        blockLogs.every((log) => log.transactionHash === receipt.hash)) {
      await this.emitUpdate(view, number, logs);
    } else {
      await this.emitSnapshot(view, number);
    }
    this.lastBlock = block;
    return { view, changed };
  }

  private emitRolls(logs: readonly Log[]): void {
    for (const log of logs) {
      const parsed = this.duel.interface.parseLog(log);
      const key = log.blockHash + log.transactionHash;
      if (parsed?.name !== "SeedRevealed" || this.shownRolls.has(key)) continue;
      this.shownRolls.add(key);
      const purpose = rollPurposes[Number(parsed.args.kind)];
      this.emit({
        type: "roll", gameId: this.gameId.toString(), mode: this.mode,
        seed: parsed.args.seed.toString(), txHash: log.transactionHash, purpose, kind: purpose.toUpperCase(),
      });
    }
  }

  private async emitUpdate(view: GameView, block: number, logs: readonly Log[]): Promise<void> {
    if (this.shown?.roundNumber && logs.length && !(view.status === Status.Finished && logs.some((log) =>
      log.topics[0] === this.duel.interface.getEvent("TapeEjected")!.topicHash))) {
      this.emitLifecycle(view);
      try {
        const events = await this.history.decode([...logs]);
        const knowledge = await this.readTapes(view, block);
        this.shown = view;
        this.emitState(view, events, knowledge, null);
        return;
      } catch {
        // The confirmed state remains usable if an animation cannot be decoded.
      }
    }
    await this.emitSnapshot(view, block);
  }

  private emitLifecycle(view: GameView): void {
    this.seat = view.owner.indexOf(this.owner);
    if (this.seat === -1) return;
    const gameId = this.gameId.toString();
    if (this.mode === "pvp") {
      let status = "playable";
      if (view.status === Status.Waiting) status = "waiting";
      if (view.pending === Pending.Start) status = "verifying";
      if (view.status === Status.Cancelled) status = view.owner[1] === ZeroAddress ? "cancelled" : "refunded";
      const key = gameId + status;
      if (this.queueKey !== key) {
        this.queueKey = key;
        this.emit({ type: "queue", gameId, tier: view.tier, private: view.privateGame, status });
      }
    }
    if (!view.roundNumber || view.status === Status.Cancelled) {
      this.emitClock(view, gameId);
      return;
    }
    const opponent = view.owner[1 - this.seat];
    const sessionReady = view.session[this.seat] === this.burner.address;
    const key = [gameId, this.seat, opponent, sessionReady].join(":");
    if (this.matchKey !== key) {
      this.matchKey = key;
      this.emit({
        type: "match", gameId, mode: this.mode, seat: this.seat, opponent: opponent === ZeroAddress ? null : opponent,
        tier: this.mode === "pvp" ? view.tier : null, sessionReady,
      });
    }
    this.emitClock(view, gameId);
  }

  private emitClock(view: GameView, gameId: string): void {
    if (this.mode !== "pvp") return;
    const deadline = view.status === Status.Playing && !view.pending ? view.deadline || null : null;
    if (deadline === this.deadline) return;
    this.deadline = deadline;
    this.emit({ type: "clock", mode: this.mode, gameId, deadline });
  }

  private emitState(view: GameView, events: object[], knowledge: TapeKnowledge[], spent: boolean[] | null): void {
    if (this.seat === -1 || !view.roundNumber) return;
    const identity = { mode: this.mode, gameId: this.gameId.toString() };
    this.emit({ type: "state", ...identity, view, events, knowledge, spent });
    if (view.status === Status.Finished || (this.mode === "pve" && view.roundNumber === 1)) this.revealAmounts(this, view);
  }

  private async emitSnapshot(view: GameView, block: number): Promise<void> {
    this.shown = view;
    const gameId = this.gameId.toString();
    this.emitLifecycle(view);
    this.emitState(view, [], [], []);
    this.restoreLabels(this.gameId, view, block, ++this.snapshotVersion);
    if (view.status === Status.Playing && !view.pending) {
      try {
        const knowledge = await this.readTapes(view, block);
        if (knowledge.length) this.emit({ type: "knowledge", mode: this.mode, gameId, round: view.roundNumber, knowledge });
      } catch (error) {
        this.lastBlock = undefined;
        this.shown = undefined;
        throw error;
      }
    }
  }

  private restoreLabels(gameId: bigint, view: GameView, block: number, version: number): void {
    const round = view.roundNumber;
    const isCurrent = () => this.snapshotVersion === version && this.shown?.roundNumber === round;
    // Snapshot history must never hold the action lock or share its worker.
    this.restoring = this.restoring.then(async () => {
      if (!isCurrent()) return;
      const identity = { mode: this.mode, gameId: gameId.toString(), round };
      if (view.head) {
        try {
          const spent = await this.history.spent(gameId, view, block, this.restoration);
          if (isCurrent()) this.emit({ type: "spent", ...identity, spent });
        } catch {
          // Spent labels are optional when historical RPC or the relayer is down.
        }
      }
      if (view.status === Status.Finished && isCurrent()) {
        const knowledge = await this.readTapes(view, block, this.restoration, gameId);
        if (knowledge.length && isCurrent()) this.emit({ type: "knowledge", ...identity, knowledge });
      }
    }).catch(() => { /* The publicly confirmed verdict remains usable. */ });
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

function sameHandles(left: string[], right: string[]): boolean {
  return left.length === right.length && left.every((handle, index) => handle === right[index]);
}
