import {
  BrowserProvider, getAddress, toQuantity, type Eip1193Provider, type TransactionReceipt,
  type Wallet,
} from "ethers";
import { SEPOLIA_ID } from "./contract";
import { InterfaceError, withDeadline } from "./deadline";
import { definitelyRejected, TransactionJournal, UNSEEN_WAIT, type OwnerIntent, type PendingTransaction } from "./transaction-journal";

export type InjectedWallet = Eip1193Provider & {
  on?: (event: string, listener: () => void) => void;
};

export function injectedWallet(): InjectedWallet | undefined {
  return (window as Window & { ethereum?: InjectedWallet }).ethereum;
}

export class MainWallet {
  constructor(
    readonly address: string,
    private readonly injected: InjectedWallet,
    private readonly journal: TransactionJournal,
  ) {}

  static async account(prompt: boolean): Promise<{ address: string; injected: InjectedWallet } | undefined> {
    const injected = injectedWallet();
    if (!injected) {
      if (prompt) throw new InterfaceError("ERR_NO_WALLET");
      return;
    }
    const [account] = await injected.request({
      method: prompt ? "eth_requestAccounts" : "eth_accounts",
    }) as string[];
    if (!account) {
      if (prompt) throw new InterfaceError("ERR_NO_WALLET");
      return;
    }
    if (prompt) {
      await injected.request({
        method: "wallet_switchEthereumChain", params: [{ chainId: toQuantity(SEPOLIA_ID) }],
      });
    }
    if (!await MainWallet.onGameChain(injected)) {
      if (prompt) throw new InterfaceError("ERR_WALLET_CHAIN");
      return;
    }
    return { address: getAddress(account), injected };
  }

  private static async onGameChain(injected: InjectedWallet): Promise<boolean> {
    return BigInt(await injected.request({ method: "eth_chainId" }) as string) === SEPOLIA_ID;
  }

  private async checkAccount(): Promise<void> {
    if (!await MainWallet.onGameChain(this.injected)) throw new InterfaceError("ERR_WALLET_CHAIN");
    const [account] = await this.injected.request({ method: "eth_accounts" }) as string[];
    if (!account || getAddress(account) !== this.address) throw new InterfaceError("ERR_NO_WALLET");
  }

  signTypedData: Wallet["signTypedData"] = async (domain, types, value) => {
    await this.checkAccount();
    const signer = await new BrowserProvider(this.injected).getSigner(this.address);
    const signature = await signer.signTypedData(domain, types, value);
    await this.checkAccount();
    return signature;
  };

  async send(
    intent: OwnerIntent, request: { to: string; data?: string; value?: string; gas?: string },
    game?: PendingTransaction["game"],
  ): Promise<TransactionReceipt> {
    await this.checkAccount();
    const pending: PendingTransaction = {
      hash: null, sender: this.address, nonce: null, intent, unseenSince: Date.now(), ...(game ? { game } : {}),
    };
    this.journal.record(pending);
    try {
      // The injected wallet allocates the nonce against its own mempool.
      const reply = this.injected.request({
        method: "eth_sendTransaction", params: [{ from: this.address, ...request }],
      }).then((hash: string) => {
        // A wallet can reply after the UI deadline. Keep the hash if this intent is still current.
        const current = this.journal.read();
        if (current?.hash === null && current.unseenSince === pending.unseenSince) {
          pending.hash = hash;
          this.journal.record(pending);
        }
        return hash;
      });
      await withDeadline(reply, UNSEEN_WAIT, new InterfaceError("ERR_TX_PENDING"));
    } catch (error) {
      if (definitelyRejected(error) || (error as { code?: number } | null)?.code === 4001) {
        this.journal.discard();
        throw error;
      }
      throw new InterfaceError("ERR_TX_PENDING");
    }
    const receipt = await this.journal.confirm(pending);
    if (receipt?.status !== 1) throw new InterfaceError("ERR_TX_FAILED");
    return receipt;
  }
}
