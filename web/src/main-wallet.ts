import {
  BrowserProvider, getAddress, toQuantity, type Eip1193Provider, type TransactionReceipt,
  type Wallet,
} from "ethers";
import { SEPOLIA_ID } from "./contract";
import { InterfaceError, withDeadline } from "./deadline";
import { definitelyRejected, TransactionJournal, UNSEEN_WAIT, type OwnerIntent, type PendingTransaction, type WalletPayment } from "./transaction-journal";

export type InjectedWallet = Eip1193Provider & {
  on?: (event: string, listener: () => void) => void;
};

export function injectedWallet(): InjectedWallet | undefined {
  return (window as Window & { ethereum?: InjectedWallet }).ethereum;
}

export class MainWallet {
  private static readonly outstanding = new Set<string>();

  static isOutstanding(id: string): boolean {
    return this.outstanding.has(id);
  }

  constructor(
    readonly address: string,
    private readonly injected: InjectedWallet,
    private readonly journal: TransactionJournal,
    private readonly isConnected: () => boolean,
  ) {}

  static async account(prompt: boolean): Promise<{ address: string; injected: InjectedWallet } | undefined> {
    const injected = injectedWallet();
    if (!injected) {
      if (prompt) throw new InterfaceError("ERR_NO_WALLET");
      return;
    }
    let [account] = await injected.request({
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
      [account] = await injected.request({ method: "eth_accounts" }) as string[];
      if (!account) throw new InterfaceError("ERR_NO_WALLET");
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
    if (!account || getAddress(account) !== this.address || !this.isConnected()) {
      throw new InterfaceError("ERR_WALLET_CHANGED");
    }
  }

  signTypedData: Wallet["signTypedData"] = async (domain, types, value) => {
    await this.checkAccount();
    const signer = await new BrowserProvider(this.injected).getSigner(this.address);
    const signature = await signer.signTypedData(domain, types, value);
    await this.checkAccount();
    return signature;
  };

  async send(
    intent: OwnerIntent, request: WalletPayment,
    game?: PendingTransaction["game"],
  ): Promise<TransactionReceipt> {
    const afterBlock = await this.journal.currentBlock();
    await this.checkAccount();
    const id = crypto.randomUUID();
    const pending: PendingTransaction = {
      hash: null, sender: this.address, nonce: null, intent, game, walletRequest: { id, payment: request, afterBlock },
    };
    this.journal.record(pending);
    // Keep tracking the injected provider after the UI deadline. The wallet allocates the nonce.
    MainWallet.outstanding.add(id);
    const reply = Promise.resolve().then(() => this.injected.request({
      method: "eth_sendTransaction", params: [{ from: this.address, ...request }],
    })).then((hash: string) => {
      const current = this.journal.read();
      if (current?.walletRequest?.id !== id) throw new InterfaceError("ERR_WALLET_PENDING");
      if (!current.hash) {
        pending.hash = hash;
        pending.unseenSince = Date.now();
        this.journal.record(pending);
      } else {
        throw new InterfaceError("ERR_TX_PENDING");
      }
    }, (error: unknown) => {
      const current = this.journal.read();
      if (definitelyRejected(error) || (error as { code?: number } | null)?.code === 4001) {
        if (current?.walletRequest?.id === id && !current.hash) this.journal.discard();
        throw error;
      }
      throw new InterfaceError("ERR_WALLET_PENDING");
    }).finally(() => { MainWallet.outstanding.delete(id); });
    await withDeadline(reply, UNSEEN_WAIT, new InterfaceError("ERR_WALLET_PENDING"));
    const receipt = await this.journal.confirm(pending);
    if (receipt?.status !== 1) throw new InterfaceError("ERR_TX_FAILED");
    return receipt;
  }
}
