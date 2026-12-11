import { isError, type JsonRpcProvider, type TransactionReceipt } from "ethers";
import { InterfaceError, pause, withDeadline } from "./deadline";

export type Intent = "fund" | "startGame" | "useItem" | "play" | "resolve" | "advanceEntity";

export interface PendingTransaction {
  hash: string | null;
  sender: string;
  nonce: number | null;
  intent: Intent;
  signed?: string;
  unseenSince?: number;
}

const RECEIPT_WAIT = 90_000;
const RPC_WAIT = 12_000;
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

  async broadcast(signed: string): Promise<void> {
    await this.lookup(this.provider.broadcastTransaction(signed));
  }

  async confirm(pending: PendingTransaction): Promise<TransactionReceipt | null> {
    const stopAt = Date.now() + RECEIPT_WAIT;
    while (Date.now() < stopAt) {
      const status = await this.inspect(pending);
      if (status !== undefined) return status;
      await pause(2_000);
    }
    throw new InterfaceError("ERR_TX_PENDING");
  }

  async recover(pending: PendingTransaction): Promise<boolean> {
    const status = await this.inspect(pending);
    if (status !== undefined) return status?.status === 1;

    if (pending.signed && pending.unseenSince !== undefined) {
      // Admission or an "already known" reply does not establish lookup visibility.
      try {
        await this.broadcast(pending.signed);
      } catch (error) {
        if (definitelyRejected(error)) {
          this.discard();
          return false;
        }
      }
    }
    throw new InterfaceError("ERR_TX_PENDING");
  }

  private lookup<T>(task: Promise<T>): Promise<T> {
    return withDeadline(task, RPC_WAIT, new InterfaceError("ERR_TX_PENDING"));
  }

  private async inspect(pending: PendingTransaction): Promise<TransactionReceipt | null | undefined> {
    if (!pending.hash) return this.expireUnseen(pending);
    const receipt = await this.lookup(this.provider.getTransactionReceipt(pending.hash));
    if (receipt) {
      this.discard();
      return receipt;
    }

    // Read the actual nonce once a wallet transaction becomes visible.
    const transaction = await this.lookup(this.provider.getTransaction(pending.hash));
    if (transaction && (pending.nonce !== transaction.nonce || pending.unseenSince !== undefined)) {
      pending.nonce = transaction.nonce;
      delete pending.unseenSince;
      this.record(pending);
    }

    const isMined = transaction?.blockNumber != null;
    if (isMined || (pending.nonce !== null &&
        await this.lookup(this.provider.getTransactionCount(pending.sender)) > pending.nonce)) {
      // A mined hash still needs its receipt to establish success or failure.
      const mined = await this.lookup(this.provider.getTransactionReceipt(pending.hash));
      if (isMined && !mined) return undefined;
      this.discard();
      return mined;
    }

    return transaction ? undefined : this.expireUnseen(pending);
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

export function definitelyRejected(error: unknown): boolean {
  return isError(error, "INSUFFICIENT_FUNDS") || isError(error, "ACTION_REJECTED") ||
    isError(error, "INVALID_ARGUMENT") ||
    /fee (?:cap|too low)|fee.*exceeds.*cap|gas (?:limit|price).*exceeds.*cap|exceeds (?:the )?block gas limit|gas price below|intrinsic gas|invalid sender|invalid transaction|wrong chain|max fee per gas less than block base fee|replacement transaction underpriced/i.test(rpcMessage(error));
}
