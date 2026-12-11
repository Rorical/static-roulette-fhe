import type { Wallet } from "ethers";
import { InterfaceError, pause, withDeadline } from "./deadline";
import { timed } from "./timing";
import type { Handle, Operations } from "./decryption-worker";

class RelayerError extends Error {
  constructor(readonly retryable: boolean) {
    super("Relayer request failed");
  }
}

export class Decryption {
  private worker?: Worker;
  private initialization?: Promise<string>;
  private disposed = false;
  private session?: { signature: string; expires: number };
  private readonly known = new Map<string, bigint | boolean | string>();
  private readonly published = new Map<string, Promise<Operations["public"]["output"]>>();

  private privateQueue: Promise<unknown> = Promise.resolve();

  constructor(
    private readonly rpc: string,
    private readonly contracts: string[],
    private readonly player: string,
    private readonly signer: Pick<Wallet, "signTypedData">,
  ) {}

  reset(): void {
    this.known.clear();
    this.published.clear();
  }

  async publicValue(handle: Handle): Promise<boolean | bigint | string> {
    return (await this.publicValues([handle])).clearValues[handle];
  }

  publicValues(handles: Handle[]): Promise<Operations["public"]["output"]> {
    const key = handles.join(",");
    const cached = this.published.get(key);
    if (cached) return cached;
    const request = this.aclAddress().then(() => timed("decrypt.total",
      retryDecryption(() => timed("decrypt.attempt", this.call("public", handles))),
    )).catch((error: unknown) => {
      if (this.published.get(key) === request) this.published.delete(key);
      throw error;
    });
    this.published.set(key, request);
    return request;
  }

  async encryptStake(contract: string, owner: string, amount: bigint) {
    await this.aclAddress();
    return this.call("encryptStake", { contract, owner, amount });
  }

  warm(): void {
    void this.aclAddress().catch(() => { /* The next decrypt can retry startup. */ });
  }

  aclAddress(): Promise<string> {
    if (this.disposed) return Promise.reject(new InterfaceError("ERR_RELAYER"));
    return this.initialization ??= timed("sdk.initialize", this.initialize()).catch(() => {
      this.initialization = undefined;
      throw new InterfaceError("ERR_RELAYER");
    });
  }

  private async initialize(): Promise<string> {
    this.worker = new Worker(new URL("./decryption-worker.ts", import.meta.url), { type: "module" });
    return this.call("initialize", { rpc: this.rpc, contracts: this.contracts, player: this.player });
  }

  get expiresAt(): number | undefined { return this.session?.expires; }

  get authorized(): boolean {
    return this.session !== undefined && Date.now() < this.session.expires;
  }

  dispose(): void {
    this.disposed = true;
    this.worker?.terminate();
    this.initialization = undefined;
    this.session = undefined;
    this.reset();
  }

  privateValues(contract: string, handles: Handle[], authorize = true) {
    // Balance and payout reads share a worker and an authorization.
    const task = this.privateQueue.then(() => this.readPrivateValues(contract, handles, authorize));
    this.privateQueue = task.catch(() => {});
    return task;
  }

  private async readPrivateValues(contract: string, handles: Handle[], authorize: boolean) {
    const result = new Map<Handle, bigint | boolean | string>();
    if (!this.authorized) {
      this.known.clear();
      if (!authorize) return result;
      await this.aclAddress();
      const expires = Date.now() + 23 * 60 * 60_000;
      const { domain, types, message } = await this.call("authorize", null);
      const signature = await withDeadline(this.signer.signTypedData(
        domain, { UserDecryptRequestVerification: [...types.UserDecryptRequestVerification] }, message,
      ), 120_000, new InterfaceError("ERR_WALLET_CANCELLED"));
      if (this.disposed) throw new InterfaceError("ERR_RELAYER");
      this.session = { signature, expires };
    }
    const key = (handle: Handle) => contract + handle;
    const unread = [...new Set(handles)].filter((handle) => !this.known.has(key(handle)));
    if (unread.length) {
      const signature = this.session!.signature;
      const values = await retryDecryption(() => this.call("private", { contract, handles: unread, signature }));
      for (const handle of unread) {
        const value = values[handle];
        if (value === undefined) throw new InterfaceError("ERR_RELAYER");
        this.known.set(key(handle), value);
      }
    }
    for (const handle of handles) result.set(handle, this.known.get(key(handle))!);
    return result;
  }

  private async call<Method extends keyof Operations>(
    method: Method, input: Operations[Method]["input"],
  ): Promise<Operations[Method]["output"]> {
    if (this.disposed) throw new InterfaceError("ERR_RELAYER");
    const worker = this.worker!;
    const task = new Promise<Operations[Method]["output"]>((resolve, reject) => {
      worker.onmessage = ({ data }) => data.error ? reject(new RelayerError(data.retryable)) : resolve(data.value);
      worker.onerror = () => reject(new RelayerError(false));
      worker.postMessage({ method, input });
    });
    try {
      return await withDeadline(task, 45_000, new InterfaceError("ERR_RELAYER"));
    } catch (error) {
      if (method === "initialize" || !(error instanceof RelayerError) || !error.retryable) {
        worker.terminate();
        this.worker = undefined;
        if (method !== "initialize") this.initialization = undefined;
        this.session = undefined;
      }
      if (error instanceof RelayerError && (method === "initialize" || !error.retryable)) {
        throw new InterfaceError("ERR_RELAYER");
      }
      throw error;
    }
  }
}

async function retryDecryption<T>(read: () => Promise<T>): Promise<T> {
  for (const delay of [2_000, 4_000]) {
    try {
      return await read();
    } catch (error) {
      // The receipt can arrive before the coprocessor has the handle.
      if (!(error instanceof RelayerError) || !error.retryable) throw error;
      await pause(delay);
    }
  }
  try {
    return await read();
  } catch (error) {
    if (error instanceof RelayerError) throw new InterfaceError("ERR_RELAYER");
    throw error;
  }
}
