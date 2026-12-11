import {
  Contract, FetchRequest, JsonRpcProvider, Wallet, ZeroHash, getAddress, isError, keccak256,
  parseEther, toQuantity, type Eip1193Provider, type Result, type TransactionReceipt,
} from "ethers";
import { duelAbi, type GameView, type TapeKnowledge } from "./contract";
import { Decryption } from "./decryption";
import { InterfaceError, withDeadline } from "./deadline";
import { DuelHistory, REPLAY_BLOCKS } from "./duel-history";
import { definitelyRejected, TransactionJournal, UNSEEN_WAIT, type Intent, type PendingTransaction } from "./transaction-journal";

const SEPOLIA_ID = 11155111n;
const FUND_AMOUNT = parseEther("0.01");
const MINIMUM_BALANCE = parseEther("0.0001");
// The mined block can deal more tapes than the block used by estimateGas.
const DEAL_GAS = { gasLimit: 12_000_000n };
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
  private shown?: GameView;
  private readonly journal: TransactionJournal;
  private configured = false;
  private fundingBalance?: bigint;
  private needsTopUp = false;
  private gameId = 0n;
  private lastBlock?: number;

  constructor(
    rpc: string,
    private readonly address: string,
    private readonly emit: (message: object) => void,
  ) {
    const request = new FetchRequest(rpc);
    request.timeout = 30_000;
    this.provider = new JsonRpcProvider(request, undefined, { cacheTimeout: -1, batchMaxCount: 1 });
    const existingKey = localStorage.getItem(SESSION_KEY);
    this.burner = new Wallet(existingKey ?? Wallet.createRandom().privateKey, this.provider);
    if (!existingKey) localStorage.setItem(SESSION_KEY, this.burner.privateKey);
    this.duel = new Contract(address, duelAbi, this.burner);
    this.decryption = new Decryption(rpc, address, this.burner);
    this.restoration = new Decryption(rpc, address, this.burner);
    this.history = new DuelHistory(this.provider, this.duel, address, this.decryption);
    this.journal = new TransactionJournal(this.provider, SESSION_KEY + ":pending:" + this.burner.address);
  }

  static hasBurner(): boolean {
    return localStorage.getItem(SESSION_KEY) !== null;
  }

  private async configure(): Promise<void> {
    if (!this.configured) {
      if ((await this.provider.getNetwork()).chainId !== SEPOLIA_ID) {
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
    const succeeded = await this.journal.recover(pending);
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
    const current: bigint = await this.duel.currentGameOf(this.burner.address);
    if (current !== this.gameId) this.selectGame(current);
    const balance = await this.provider.getBalance(this.burner.address);
    if (this.fundingBalance === undefined || balance > this.fundingBalance) this.needsTopUp = false;
    this.fundingBalance = balance;
    const funded = balance >= MINIMUM_BALANCE && !this.needsTopUp;
    this.emit({ type: "session", funded, hasGame: this.gameId !== 0n });
    if (!this.gameId) return;
    return { view: (await this.refresh()).view, funded };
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
    const current: bigint = await this.duel.currentGameOf(this.burner.address);
    if (current !== this.gameId || (current !== 0n && Number((await this.duel.getGame(current)).status) !== 2)) {
      await this.resume();
      return;
    }
    const receipt = await this.submit("startGame", [DEAL_GAS]);
    this.requireSuccess(receipt);
    this.selectGame(await this.duel.currentGameOf(this.burner.address, { blockTag: receipt.blockNumber }));
    this.lastBlock = receipt.blockNumber - 1;
    this.emit({ type: "session", funded: true, hasGame: true });
    await this.progress((await this.refresh(receipt)).view);
  }

  async move(method: "useItem" | "play", argument: number | boolean): Promise<void> {
    if (!this.gameId) throw new InterfaceError("ERR_NO_GAME");
    const { view, changed } = await this.refresh();
    if (view.status === 3) {
      await this.resume();
      return;
    }
    // A different tab may have acted while this one was showing the old desk.
    if (!changed && view.status === 1 && view.activeSide === 0 && !view.pending) {
      const overrides = method === "useItem" && argument === DEGAUSSER ? DEAL_GAS : {};
      const receipt = await this.submit(method, [this.gameId, argument, overrides]);
      this.requireSuccess(receipt);
      await this.progress((await this.refresh(receipt)).view);
      return;
    }
    await this.progress(view);
  }

  private async submit(intent: Exclude<Intent, "fund">, args: unknown[]): Promise<TransactionReceipt | null> {
    const request = await this.duel[intent].populateTransaction(...args);
    const transaction = await this.burner.populateTransaction(request);
    const signed = await this.burner.signTransaction(transaction);
    const pending = {
      hash: keccak256(signed), sender: this.burner.address, nonce: transaction.nonce ?? null,
      intent, signed, unseenSince: Date.now(),
    };
    // The signed hash is known before requesting broadcast, even if the RPC reply is lost.
    this.journal.record(pending);
    try {
      await this.journal.broadcast(signed);
    } catch (error) {
      // The node explicitly rejected this signed transaction before admission.
      if (definitelyRejected(error)) {
        this.journal.discard();
        if (isError(error, "INSUFFICIENT_FUNDS")) throw error;
        throw new InterfaceError("ERR_TX_FAILED");
      }
    }
    return this.journal.confirm(pending);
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
          receipt = await this.submit("resolve", [this.gameId, Number(value), proof, DEAL_GAS]);
        } else {
          receipt = await this.submit("advanceEntity", [this.gameId, DEAL_GAS]);
        }
        reverted = receipt?.status !== 1;
      } catch (error) {
        if (!isError(error, "CALL_EXCEPTION")) throw error;
        reverted = true;
      }
      const next = await this.refresh(receipt ?? undefined);
      if (reverted && !next.changed && next.view.status === 1) throw new InterfaceError("ERR_TX_FAILED");
      view = next.view;
    }
    if (view.status === 3) await this.resume();
  }

  private selectGame(gameId: bigint): void {
    this.gameId = gameId;
    this.lastBlock = undefined;
    this.shown = undefined;
    this.decryption.reset();
  }

  private async refresh(receipt?: TransactionReceipt): Promise<{ view: GameView; changed: boolean }> {
    const block = Math.max(await this.provider.getBlockNumber(), receipt?.blockNumber ?? 0, this.lastBlock ?? 0);
    const view = toView(await this.duel.getGame(this.gameId, { blockTag: block }));
    if (this.lastBlock === block) return { view, changed: false };
    const contiguous = this.lastBlock !== undefined && block - this.lastBlock <= REPLAY_BLOCKS;
    const logs = contiguous
      ? await this.history.logs(this.gameId, this.lastBlock! + 1, block).catch(() => [])
      : [];
    const changed = JSON.stringify(this.shown) !== JSON.stringify(view);
    const replay = contiguous && logs.length > 0 &&
      logs.every((log) => log.transactionHash === receipt?.hash);
    this.lastBlock = block;
    if (!changed && logs.length === 0) return { view, changed };
    this.shown = view;
    const gameId = this.gameId;
    const message = { type: "state", gameId: gameId.toString(), view };
    if (replay && !(view.status === 2 && logs.some((log) =>
      log.topics[0] === this.duel.interface.getEvent("TapeEjected")!.topicHash))) {
      try {
        const events = await this.history.decode(logs);
        const knowledge = await this.readTapes(view, block);
        this.emit({ ...message, events, knowledge, spent: null });
        return { view, changed };
      } catch {
        // The confirmed state remains usable if an animation cannot be decoded.
      }
    }
    this.emit({ ...message, events: [], knowledge: [], spent: [] });
    this.restoreLabels(gameId, view, block);
    if (view.status === 1) {
      try {
        const knowledge = await this.readTapes(view, block);
        if (knowledge.length) this.emit({ type: "knowledge", gameId: message.gameId, round: view.roundNumber, knowledge });
      } catch (error) {
        this.lastBlock = undefined;
        this.shown = undefined;
        throw error;
      }
    }
    return { view, changed };
  }

  private restoreLabels(gameId: bigint, view: GameView, block: number): void {
    const round = view.roundNumber;
    // Snapshot history must never hold the action lock or share its worker.
    this.restoring = this.restoring.then(async () => {
      if (this.gameId !== gameId || this.shown?.roundNumber !== round) return;
      const identity = { gameId: gameId.toString(), round };
      if (view.head) {
        try {
          const spent = await this.history.spent(gameId, view, block, this.restoration);
          this.emit({ type: "spent", ...identity, spent });
        } catch {
          // Spent labels are optional when historical RPC or the relayer is down.
        }
      }
      if (view.status === 2) {
        const knowledge = await this.readTapes(view, block, this.restoration, gameId);
        if (knowledge.length) this.emit({ type: "knowledge", ...identity, knowledge });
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

function toView(state: Result): GameView {
  return {
    status: Number(state.status),
    winner: Number(state.winner),
    activeSide: Number(state.activeSide),
    roundNumber: Number(state.roundNumber),
    overloaded: state.overloaded,
    amplified: state.amplified,
    sanity: state.sanity.map(Number),
    jammed: [...state.jammed],
    items: state.items.map((items: Result) => items.map(Number)),
    tapeCount: Number(state.tapeCount),
    contaminatedCount: Number(state.contaminatedCount),
    head: Number(state.head),
    knownMask: state.knownMask.map(Number),
    overwriteUsed: Number(state.overwriteUsed),
    pending: Number(state.pending),
    pendingHandle: state.pendingHandle,
  };
}
