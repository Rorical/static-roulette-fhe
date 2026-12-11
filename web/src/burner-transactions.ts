import { getBigInt, isError, keccak256, type Block, type Contract, type JsonRpcProvider,
  type TransactionReceipt, type Wallet } from "ethers";
import { SEPOLIA_ID } from "./contract";
import { InterfaceError } from "./deadline";
import { definitelyRejected, isNonceError, TransactionJournal, type Intent } from "./transaction-journal";

export class BurnerTransactions {
  private nonce?: number;
  private fees?: {
    blockHash: string | null;
    maxFeePerGas: bigint;
    maxPriorityFeePerGas: bigint;
  };

  constructor(
    private readonly provider: JsonRpcProvider,
    private readonly duel: Contract,
    private readonly burner: Wallet,
    private readonly journal: TransactionJournal,
  ) {}

  invalidateNonce(): void {
    this.nonce = undefined;
  }

  async submit(
    intent: Exclude<Intent, "fund">, args: unknown[], gasLimit: bigint, block: Block,
  ): Promise<TransactionReceipt | null> {
    const [request, nonce, fees] = await Promise.all([
      this.duel[intent].populateTransaction(...args),
      this.nonce ?? this.provider.getTransactionCount(this.burner.address, "pending"),
      this.feesFor(block),
    ]);
    this.nonce = nonce;
    const { maxFeePerGas, maxPriorityFeePerGas } = fees;
    const signed = await this.burner.signTransaction({
      ...request, nonce, chainId: SEPOLIA_ID, type: 2, gasLimit, maxFeePerGas, maxPriorityFeePerGas,
    });
    const pending = {
      hash: keccak256(signed), sender: this.burner.address, nonce,
      intent, signed, unseenSince: Date.now(),
    };
    // Persist the signed hash before broadcast, even if the RPC reply is lost.
    this.journal.record(pending);
    let nonceError = false;
    try {
      await this.journal.broadcast(signed, pending.hash);
    } catch (error) {
      nonceError = isNonceError(error);
      if (nonceError) this.invalidateNonce();
      if (definitelyRejected(error)) {
        this.journal.discard();
        if (isError(error, "INSUFFICIENT_FUNDS")) throw error;
        throw new InterfaceError("ERR_TX_FAILED");
      }
    }
    const receipt = await this.journal.confirm(pending, nonceError);
    this.nonce = receipt ? nonce + 1 : undefined;
    return receipt;
  }

  private async feesFor(block: Block) {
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
