import { getBigInt, keccak256, type Block, type Contract, type JsonRpcProvider,
  type TransactionReceipt, type Wallet } from "ethers";
import { SEPOLIA_ID } from "./contract";
import { InterfaceError } from "./deadline";
import { definitelyRejected, insufficientFunds, isNonceError, TransactionJournal, type BurnerIntent, type PendingTransaction } from "./transaction-journal";
import { timed, timing } from "./timing";

export type FeeBlock = Pick<Block, "hash" | "baseFeePerGas">;

export class BurnerTransactions {
  private nonce?: number;
  private fees?: {
    blockHash: string | null;
    maxFeePerGas: bigint;
    maxPriorityFeePerGas: bigint;
  };

  constructor(
    private readonly provider: JsonRpcProvider,
    private readonly burner: Wallet,
    private readonly journal: TransactionJournal,
  ) {}

  invalidateNonce(): void {
    this.nonce = undefined;
  }

  async submit(
    duel: Contract, intent: BurnerIntent, args: unknown[], gasLimit: bigint, block: FeeBlock,
    game: NonNullable<PendingTransaction["game"]>,
    onBroadcast?: (submittedAt: number) => void,
  ): Promise<TransactionReceipt | null> {
    const started = performance.now();
    const [request, nonce, fees] = await Promise.all([
      duel[intent].populateTransaction(...args),
      this.nonce ?? this.provider.getTransactionCount(this.burner.address, "pending"),
      this.prepareFees(block),
    ]);
    this.nonce = nonce;
    const { maxFeePerGas, maxPriorityFeePerGas } = fees;
    const signed = await this.burner.signTransaction({
      ...request, nonce, chainId: SEPOLIA_ID, type: 2, gasLimit, maxFeePerGas, maxPriorityFeePerGas,
    });
    const submittedAt = Date.now();
    const pending = {
      hash: keccak256(signed), sender: this.burner.address, nonce,
      intent, game, signed, submittedAt, unseenSince: submittedAt,
    };
    // Persist the signed hash before broadcast, even if the RPC reply is lost.
    this.journal.record(pending);
    timing(intent + ".prepare", started);
    let nonceError = false;
    try {
      await timed(intent + ".broadcast", this.journal.broadcast(signed, pending.hash));
      onBroadcast?.(submittedAt);
    } catch (error) {
      nonceError = isNonceError(error);
      if (nonceError) this.invalidateNonce();
      if (definitelyRejected(error)) {
        this.journal.discard();
        if (insufficientFunds(error)) throw new InterfaceError("ERR_FUNDS");
        throw new InterfaceError("ERR_TX_FAILED");
      }
    }
    const receipt = await timed(intent + ".confirm", this.journal.confirm(pending, nonceError));
    this.nonce = receipt ? nonce + 1 : undefined;
    return receipt;
  }

  async prepareFees(block: FeeBlock) {
    if (this.fees?.blockHash === block.hash) return this.fees;
    if (block.baseFeePerGas === null) throw new InterfaceError("ERR_CHAIN");
    const maxPriorityFeePerGas = await this.provider.send("eth_maxPriorityFeePerGas", [])
      .then((fee) => getBigInt(fee))
      .catch(() => 1_000_000_000n);
    this.fees = {
      blockHash: block.hash,
      maxPriorityFeePerGas,
      maxFeePerGas: block.baseFeePerGas * 2n + maxPriorityFeePerGas,
    };
    return this.fees;
  }
}
