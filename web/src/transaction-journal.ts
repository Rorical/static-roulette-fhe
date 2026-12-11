import { isError, type JsonRpcProvider, type TransactionReceipt } from "ethers";
import { InterfaceError, pause, withDeadline } from "./deadline";

export type BurnerIntent = "useItem" | "play" | "resolve" | "advanceEntity" | "claimTimeout";
export type OwnerIntent = "fund" | "faucet" | "setOperator" | "startGame" |
  "enterQueue" | "cancelQueue" | "createPrivate" | "joinPrivate" | "claimAchievement";

export interface WalletPayment {
  to: string;
  data?: string;
  value?: string;
  gas?: string;
}

export interface PendingTransaction {
  hash: string | null;
  sender: string;
  nonce: number | null;
  intent: BurnerIntent | OwnerIntent;
  game?: { contract: string; id: string; pendingSeed?: string };
  signed?: string;
  walletRequest?: { id: string; payment: WalletPayment; afterBlock: number };
  submittedAt?: number;
  unseenSince?: number;
}

const RECEIPT_POLL = 750;
const RECEIPT_WAIT = 90_000;
const RPC_WAIT = 12_000;
const DROPPED_CHECK_DELAY = 15_000;
export const UNSEEN_WAIT = 120_000;

export class TransactionJournal {
  constructor(
    private readonly provider: JsonRpcProvider,
    private readonly key: string,
  ) {}

  record(transaction: PendingTransaction): void {
    localStorage.setItem(this.key, JSON.stringify(transaction));
  }

  read(): PendingTransaction | undefined {
    const entry = localStorage.getItem(this.key);
    return entry ? JSON.parse(entry) as PendingTransaction : undefined;
  }

  discard(): void {
    localStorage.removeItem(this.key);
  }

  currentBlock(): Promise<number> {
    return this.lookup(this.provider.getBlockNumber());
  }

  async identifyWalletRequest(id: string, hash: string): Promise<void> {
    const entry = this.read();
    const request = entry?.walletRequest;
    if (!entry || entry.hash || request?.id !== id) throw new InterfaceError("ERR_INPUT");
    const transaction = await this.lookup(this.provider.getTransaction(hash));
    if (!transaction) throw new InterfaceError("ERR_TX_PENDING");
    const { payment } = request;
    if ((transaction.blockNumber !== null && transaction.blockNumber <= request.afterBlock) ||
        transaction.from !== entry.sender || transaction.to !== payment.to ||
        transaction.data !== (payment.data ?? "0x") || transaction.value !== BigInt(payment.value ?? 0)) {
      throw new InterfaceError("ERR_INPUT");
    }
    const current = this.read();
    if (current?.walletRequest?.id !== id || (current.hash && current.hash !== hash)) {
      throw new InterfaceError("ERR_INPUT");
    }
    this.record({ ...entry, hash, nonce: transaction.nonce, unseenSince: undefined });
  }

  async broadcast(signed: string, hash: string): Promise<void> {
    if (await this.lookup(this.provider.send("eth_sendRawTransaction", [signed])) !== hash) {
      throw new InterfaceError("ERR_TX_PENDING");
    }
  }

  async confirm(pending: PendingTransaction, checkNonce = false): Promise<TransactionReceipt | null> {
    const stopAt = Date.now() + RECEIPT_WAIT;
    let checkAt = checkNonce ? 0 : Date.now() + DROPPED_CHECK_DELAY;
    while (Date.now() < stopAt) {
      const checkDropped = Date.now() >= checkAt;
      const status = await this.inspect(pending, checkDropped);
      if (status !== undefined) return status;
      if (checkDropped) checkAt = Date.now() + DROPPED_CHECK_DELAY;
      await pause(RECEIPT_POLL);
    }
    throw new InterfaceError("ERR_TX_PENDING");
  }

  async recover(pending: PendingTransaction): Promise<TransactionReceipt | null> {
    const checkDropped = Date.now() - (pending.unseenSince ?? 0) >= DROPPED_CHECK_DELAY;
    const status = await this.inspect(pending, checkDropped);
    if (status !== undefined) return status;

    if (pending.signed && pending.hash && pending.unseenSince !== undefined) {
      // Admission or an "already known" reply does not establish lookup visibility.
      try {
        await this.broadcast(pending.signed, pending.hash);
      } catch (error) {
        if (definitelyRejected(error)) {
          this.discard();
          return null;
        }
      }
    }
    throw new InterfaceError("ERR_TX_PENDING");
  }

  private lookup<T>(task: Promise<T>): Promise<T> {
    return withDeadline(task, RPC_WAIT, new InterfaceError("ERR_TX_PENDING"));
  }

  private async inspect(
    pending: PendingTransaction, checkDropped: boolean,
  ): Promise<TransactionReceipt | null | undefined> {
    if (!pending.hash) throw new InterfaceError("ERR_WALLET_PENDING");
    const receipt = await this.lookup(this.provider.getTransactionReceipt(pending.hash));
    if (receipt) {
      this.discard();
      return receipt;
    }
    if (!checkDropped) return undefined;

    // Read the actual nonce once a wallet transaction becomes visible.
    const [transaction, minedNonce] = await Promise.all([
      this.lookup(this.provider.getTransaction(pending.hash)),
      pending.nonce === null ? null : this.lookup(this.provider.getTransactionCount(pending.sender)),
    ]);
    if (transaction && (pending.nonce !== transaction.nonce || pending.unseenSince !== undefined)) {
      pending.nonce = transaction.nonce;
      // Older entries used the first visibility attempt as their only timestamp.
      pending.submittedAt ??= pending.unseenSince;
      delete pending.unseenSince;
      this.record(pending);
    }

    const isMined = transaction?.blockNumber != null;
    if (isMined || (minedNonce !== null && pending.nonce !== null && minedNonce > pending.nonce)) {
      // A mined hash still needs its receipt to establish success or failure.
      const mined = await this.lookup(this.provider.getTransactionReceipt(pending.hash));
      if (isMined && !mined) return undefined;
      this.discard();
      return mined;
    }

    // An injected-wallet hash can be invisible to this RPC while still pending in the wallet.
    return transaction || !pending.signed ? undefined : this.expireUnseen(pending);
  }

  private expireUnseen(pending: PendingTransaction): null | undefined {
    if (pending.unseenSince === undefined) {
      pending.unseenSince = Date.now();
      this.record(pending);
    }
    if (Date.now() - pending.unseenSince < UNSEEN_WAIT) return undefined;
    this.discard();
    return null;
  }
}

function rpcMessage(error: unknown): string {
  const response = error as {
    message?: string;
    error?: { message?: string };
    info?: { error?: { message?: string } };
  } | null;
  return response?.error?.message ?? response?.info?.error?.message ?? response?.message ?? "";
}

export function insufficientFunds(error: unknown): boolean {
  return isError(error, "INSUFFICIENT_FUNDS") || /insufficient funds|sender doesn't have enough funds/i.test(rpcMessage(error));
}

export function definitelyRejected(error: unknown): boolean {
  return insufficientFunds(error) || isError(error, "ACTION_REJECTED") ||
    isError(error, "INVALID_ARGUMENT") ||
    /fee (?:cap|too low)|fee.*exceeds.*cap|gas (?:limit|price).*exceeds.*cap|exceeds (?:the )?block gas limit|gas price below|intrinsic gas|invalid sender|invalid transaction|wrong chain|max fee per gas less than block base fee|replacement transaction underpriced/i.test(rpcMessage(error));
}

export function isNonceError(error: unknown): boolean {
  return isError(error, "NONCE_EXPIRED") || isError(error, "REPLACEMENT_UNDERPRICED") ||
    /nonce too (?:low|high)|nonce has already been used|replacement transaction underpriced/i.test(rpcMessage(error));
}
