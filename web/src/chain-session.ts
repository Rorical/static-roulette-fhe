import {
  Contract, FetchRequest, JsonRpcProvider, Wallet, ZeroHash, getAddress, isError,
  parseEther, toBeHex, toQuantity, type Block, type Eip1193Provider, type TransactionReceipt,
} from "ethers";
import { BurnerTransactions } from "./burner-transactions";
import { duelAbi, SEPOLIA_ID, toView, type GameView, type TapeKnowledge } from "./contract";
import { Decryption } from "./decryption";
import { InterfaceError, withDeadline } from "./deadline";
import { DuelHistory } from "./duel-history";
import { definitelyRejected, TransactionJournal, UNSEEN_WAIT, type PendingTransaction } from "./transaction-journal";

const FUND_AMOUNT = parseEther("0.01");
const MINIMUM_BALANCE = parseEther("0.0001");
// The mined block can deal more tapes than the block used by estimateGas.
const DEAL_GAS = 12_000_000n;
// Sepolia play used 548,439 gas. Non-degausser items do not deal a new round.
const PLAY_GAS = 1_000_000n;
const ITEM_GAS = 1_500_000n;
const DEGAUSSER = 2;
const SESSION_KEY = "static-roulette:sepolia:burner:v1";

export class ChainSession {
  private readonly provider: JsonRpcProvider;
  private readonly duel: Contract;
  private readonly burner: Wallet;
  private readonly decryption: Decryption;
  private readonly history: DuelHistory;
  private readonly restoration: Decryption;
  private restoring: Promise<void> = Promise.resolve();
  private snapshotVersion = 0;
  private shown?: GameView;
  private readonly journal: TransactionJournal;
  private readonly transactions: BurnerTransactions;
  private configured = false;
  private fundingBalance?: bigint;
  private needsTopUp = false;
  private gameId = 0n;
  private lastBlock?: Block;

  constructor(
    rpc: string,
    private readonly address: string,
    private readonly emit: (message: object) => void,
  ) {
    const request = new FetchRequest(rpc);
    request.timeout = 30_000;
    this.provider = new JsonRpcProvider(request, SEPOLIA_ID, { staticNetwork: true, cacheTimeout: -1 });
    const existingKey = localStorage.getItem(SESSION_KEY);
    this.burner = new Wallet(existingKey ?? Wallet.createRandom().privateKey, this.provider);
    if (!existingKey) localStorage.setItem(SESSION_KEY, this.burner.privateKey);
    this.duel = new Contract(address, duelAbi, this.burner);
    this.decryption = new Decryption(rpc, address, this.burner);
    this.restoration = new Decryption(rpc, address, this.burner);
    this.history = new DuelHistory(this.provider, this.duel, address, this.decryption);
    this.journal = new TransactionJournal(this.provider, SESSION_KEY + ":pending:" + this.burner.address);
    this.transactions = new BurnerTransactions(this.provider, this.duel, this.burner, this.journal);
  }

  static hasBurner(): boolean {
    return localStorage.getItem(SESSION_KEY) !== null;
  }

  private async configure(): Promise<void> {
    if (!this.configured) {
      if (BigInt(await this.provider.send("eth_chainId", [])) !== SEPOLIA_ID) {
        throw new InterfaceError("ERR_RPC_CHAIN");
      }
      if (await this.provider.getCode(this.address) === "0x") throw new InterfaceError("ERR_NO_CONTRACT");
      this.configured = true;
    }
  }

  async prepare(): Promise<boolean> {
    await this.configure();
    const pending = this.journal.read();
    if (!pending) return false;
    await this.readSession();
    const succeeded = (await this.journal.recover(pending))?.status === 1;
    if (pending.intent !== "fund") this.transactions.invalidateNonce();
    if (succeeded && pending.intent === "fund") this.needsTopUp = false;
    const ready = await this.readSession();
    if (!succeeded) throw new InterfaceError("ERR_TX_FAILED");
    if (ready?.funded) await this.progress(ready.view);
    return true;
  }

  async showSession(): Promise<void> {
    await this.configure();
    await this.readSession();
  }

  requireTopUp(): void {
    this.needsTopUp = true;
  }

  async resume(): Promise<void> {
    const ready = await this.readSession();
    if (ready?.funded) await this.progress(ready.view);
  }

  private async readSession(): Promise<{ view: GameView; funded: boolean } | undefined> {
    const [current, balance] = await Promise.all([
      this.duel.currentGameOf(this.burner.address) as Promise<bigint>,
      this.provider.getBalance(this.burner.address),
    ]);
    if (current !== this.gameId) this.selectGame(current);
    if (this.fundingBalance === undefined || balance > this.fundingBalance) this.needsTopUp = false;
    this.fundingBalance = balance;
    const funded = balance >= MINIMUM_BALANCE && !this.needsTopUp;
    this.emit({ type: "session", funded, hasGame: this.gameId !== 0n });
    if (!this.gameId) return;
    const { view } = await this.refresh();
    if (funded && view.status === 1) this.decryption.warm();
    return { view, funded };
  }

  async fund(): Promise<void> {
    const balance = await this.provider.getBalance(this.burner.address);
    if (balance >= MINIMUM_BALANCE && (!this.needsTopUp || balance > (this.fundingBalance ?? balance))) {
      await this.resume();
      return;
    }
    const injected = (window as Window & { ethereum?: Eip1193Provider }).ethereum;
    if (!injected) throw new InterfaceError("ERR_NO_WALLET");
    const [account] = await injected.request({ method: "eth_requestAccounts" }) as string[];
    if (!account) throw new InterfaceError("ERR_NO_WALLET");
    await injected.request({ method: "wallet_switchEthereumChain", params: [{ chainId: toQuantity(SEPOLIA_ID) }] });
    if (BigInt(await injected.request({ method: "eth_chainId" }) as string) !== SEPOLIA_ID) {
      throw new InterfaceError("ERR_WALLET_CHAIN");
    }
    const sender = getAddress(account);
    const payment: PendingTransaction = {
      hash: null, sender, nonce: null, intent: "fund", unseenSince: Date.now(),
    };
    this.journal.record(payment);
    try {
      const reply = injected.request({
        method: "eth_sendTransaction",
        params: [{ from: sender, to: this.burner.address, value: toQuantity(FUND_AMOUNT) }],
      });
      payment.hash = await withDeadline(reply, UNSEEN_WAIT, new InterfaceError("ERR_TX_PENDING")) as string;
      this.journal.record(payment);
    } catch (error) {
      if (definitelyRejected(error) || (error as { code?: number } | null)?.code === 4001) {
        this.journal.discard();
        throw error;
      }
      throw new InterfaceError("ERR_TX_PENDING");
    }
    const receipt = await this.journal.confirm(payment);
    this.requireSuccess(receipt);
    this.needsTopUp = false;
    this.emit({ type: "session", funded: true, hasGame: this.gameId !== 0n });
    await this.resume();
  }

  async startGame(): Promise<void> {
    const [block, current, predecessor] = await Promise.all([
      this.latestBlock(),
      this.duel.currentGameOf(this.burner.address) as Promise<bigint>,
      this.gameId === 0n ? undefined : this.duel.getGame(this.gameId),
    ]);
    if (current !== this.gameId || (predecessor && Number(predecessor.status) !== 2)) {
      await this.resume();
      return;
    }
    this.decryption.warm();
    const receipt = await this.transactions.submit("startGame", [], DEAL_GAS, block);
    this.requireSuccess(receipt);
    const startedTopic = this.duel.interface.getEvent("GameStarted")!.topicHash;
    const started = receipt.logs.find((log) => log.address === this.address && log.topics[0] === startedTopic);
    if (!started) throw new InterfaceError("ERR_TX_FAILED");
    this.selectGame(BigInt(started.topics[1]));
    this.emit({ type: "session", funded: true, hasGame: true });
    await this.progress((await this.applyReceipt(receipt)).view);
  }

  async move(method: "useItem" | "play", argument: number | boolean): Promise<void> {
    if (!this.gameId) throw new InterfaceError("ERR_NO_GAME");
    const { view, changed, block } = await this.refresh();
    if (view.status === 3) {
      await this.resume();
      return;
    }
    // A different tab may have acted while this one was showing the old desk.
    if (!changed && view.status === 1 && view.activeSide === 0 && !view.pending) {
      const gas = method === "play" ? PLAY_GAS : argument === DEGAUSSER ? DEAL_GAS : ITEM_GAS;
      this.decryption.warm();
      const receipt = await this.transactions.submit(method, [this.gameId, argument], gas, block);
      this.requireSuccess(receipt);
      await this.progress((await this.applyReceipt(receipt)).view);
      return;
    }
    await this.progress(view);
  }

  private requireSuccess(receipt: TransactionReceipt | null): asserts receipt is TransactionReceipt {
    if (receipt?.status !== 1) throw new InterfaceError("ERR_TX_FAILED");
  }

  private async progress(initial: GameView): Promise<void> {
    let view = initial;
    while (view.status === 1 && (view.pending !== 0 || view.activeSide === 1)) {
      this.emit({ type: "waiting", stage: view.activeSide === 1 ? "entity" : "deck" });
      let receipt: TransactionReceipt | null = null;
      let reverted = false;
      try {
        if (view.pending !== 0) {
          const handle = view.pendingHandle as `0x${string}`;
          const { value, proof } = await this.decryption.publicValue(handle);
          const latest = await this.refresh();
          if (latest.view.pendingHandle !== handle) {
            view = latest.view;
            continue;
          }
          receipt = await this.transactions.submit("resolve", [this.gameId, Number(value), proof], DEAL_GAS, latest.block);
        } else {
          const latest = await this.refresh();
          if (latest.changed) {
            view = latest.view;
            continue;
          }
          receipt = await this.transactions.submit("advanceEntity", [this.gameId], DEAL_GAS, latest.block);
        }
        reverted = receipt?.status !== 1;
      } catch (error) {
        if (!isError(error, "CALL_EXCEPTION")) throw error;
        reverted = true;
      }
      const next = receipt?.status === 1 ? await this.applyReceipt(receipt) : await this.refresh();
      if (reverted && !next.changed && next.view.status === 1) throw new InterfaceError("ERR_TX_FAILED");
      view = next.view;
    }
    if (view.status === 3) await this.resume();
  }

  private selectGame(gameId: bigint): void {
    this.gameId = gameId;
    this.snapshotVersion++;
    this.lastBlock = undefined;
    this.shown = undefined;
    this.decryption.reset();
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
    if (changed) await this.emitSnapshot(view, block.number);
    this.lastBlock = block;
    return { view, changed, block };
  }

  private async applyReceipt(receipt: TransactionReceipt): Promise<{ view: GameView; changed: boolean }> {
    const number = receipt.blockNumber;
    const header = this.provider.getBlock(number, true);
    const [block, view, parent, canonical] = await Promise.all([
      header,
      this.readView(number),
      this.shown && this.lastBlock?.number !== number - 1 ? this.readView(number - 1) : this.shown,
      this.isCanonical(number, header),
    ]);
    if (block?.hash !== receipt.blockHash) {
      this.transactions.invalidateNonce();
      return this.refresh();
    }
    if (!canonical) this.transactions.invalidateNonce();
    const gameTopic = toBeHex(this.gameId, 32);
    const startSelector = this.duel.interface.getFunction("startGame")!.selector;
    // All state-changing entry points require a direct caller. A second write in this
    // block could otherwise mix the receipt's events with a later game snapshot.
    const otherWrite = block.prefetchedTransactions.some((transaction) =>
      transaction.hash !== receipt.hash && transaction.to === this.address &&
      (transaction.data.slice(10, 74) === gameTopic.slice(2) ||
        (transaction.from === this.burner.address && transaction.data === startSelector)));
    const logs = receipt.logs.filter((log) => log.address === this.address && log.topics[1] === gameTopic);
    const changed = !canonical || !sameView(this.shown, view);
    if (canonical && sameView(this.shown, parent) && !otherWrite && logs.length > 0 &&
        !(view.status === 2 && logs.some((log) =>
          log.topics[0] === this.duel.interface.getEvent("TapeEjected")!.topicHash))) {
      try {
        const events = await this.history.decode(logs);
        const knowledge = await this.readTapes(view, number);
        this.emit({ type: "state", gameId: this.gameId.toString(), view, events, knowledge, spent: null });
        this.shown = view;
        this.lastBlock = block;
        return { view, changed };
      } catch {
        // The confirmed state remains usable if an animation cannot be decoded.
      }
    }
    await this.emitSnapshot(view, number);
    this.lastBlock = block;
    return { view, changed };
  }

  private async emitSnapshot(view: GameView, block: number): Promise<void> {
    this.shown = view;
    const gameId = this.gameId.toString();
    this.emit({ type: "state", gameId, view, events: [], knowledge: [], spent: [] });
    this.restoreLabels(this.gameId, view, block, ++this.snapshotVersion);
    if (view.status === 1) {
      try {
        const knowledge = await this.readTapes(view, block);
        if (knowledge.length) this.emit({ type: "knowledge", gameId, round: view.roundNumber, knowledge });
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
      const identity = { gameId: gameId.toString(), round };
      if (view.head) {
        try {
          const spent = await this.history.spent(gameId, view, block, this.restoration);
          if (isCurrent()) this.emit({ type: "spent", ...identity, spent });
        } catch {
          // Spent labels are optional when historical RPC or the relayer is down.
        }
      }
      if (view.status === 2 && isCurrent()) {
        const knowledge = await this.readTapes(view, block, this.restoration, gameId);
        if (knowledge.length && isCurrent()) this.emit({ type: "knowledge", ...identity, knowledge });
      }
    }).catch(() => { /* The publicly confirmed verdict remains usable. */ });
  }

  private async readTapes(
    view: GameView, blockTag: number, decryption = this.decryption, gameId = this.gameId,
  ): Promise<TapeKnowledge[]> {
    const positionIsKnown = (position: number) => (view.knownMask[0] & (1 << position)) !== 0;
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
    const values = await decryption.privateValues(handles);
    return handlePairs.map(({ position, wasWritten, kindHandle, overwriteHandle }) => ({
      position,
      contaminated: wasWritten || (kindHandle !== undefined && values.get(kindHandle) === true),
      overwritten: overwriteHandle ? values.get(overwriteHandle)! : null,
    }));
  }
}

function sameView(left?: GameView, right?: GameView): boolean {
  return JSON.stringify(left) === JSON.stringify(right);
}
