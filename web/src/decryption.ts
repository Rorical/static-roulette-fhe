import type { Wallet } from "ethers";
import { InterfaceError, pause, withDeadline } from "./deadline";
import type { Handle, Operations } from "./decryption-worker";

class RelayerError extends Error {
  constructor(readonly retryable: boolean) {
    super("Relayer request failed");
  }
}

export class Decryption {
  private worker?: Worker;
  private initialization?: Promise<string>;
  private session?: { signature: string; expires: number };
  private readonly known = new Map<string, boolean>();
  private readonly published = new Map<string, Operations["public"]["output"]>();

  constructor(
    private readonly rpc: string,
    private readonly contract: string,
    private readonly burner: Wallet,
  ) {}

  reset(): void {
    this.known.clear();
    this.published.clear();
  }

  async publicValue(handle: Handle): Promise<Operations["public"]["output"]> {
    const cached = this.published.get(handle);
    if (cached) return cached;
    await this.aclAddress();
    const result = await retryDecryption(() => this.call("public", handle));
    this.published.set(handle, result);
    return result;
  }

  warm(): void {
    void this.aclAddress().catch(() => { /* The next decrypt can retry startup. */ });
  }

  aclAddress(): Promise<string> {
    return this.initialization ??= this.initialize().catch(() => {
      this.initialization = undefined;
      throw new InterfaceError("ERR_RELAYER");
    });
  }

  private async initialize(): Promise<string> {
    this.worker = new Worker(new URL("./decryption-worker.ts", import.meta.url), { type: "module" });
    return this.call("initialize", { rpc: this.rpc, contract: this.contract, player: this.burner.address });
  }

  async privateValues(handles: Handle[]): Promise<ReadonlyMap<string, boolean>> {
    const unread = [...new Set(handles)].filter((handle) => !this.known.has(handle));
    if (unread.length === 0) return this.known;
    await this.aclAddress();
    if (!this.session || Date.now() >= this.session.expires) {
      const { domain, types, message } = await this.call("authorize", null);
      const signature = await this.burner.signTypedData(
        domain, { UserDecryptRequestVerification: [...types.UserDecryptRequestVerification] }, message,
      );
      this.session = { signature, expires: Date.now() + 23 * 60 * 60_000 };
    }
    const signature = this.session.signature;
    const values = await retryDecryption(() => this.call("private", { handles: unread, signature }));
    for (const handle of unread) {
      const value = values[handle];
      if (typeof value !== "boolean") throw new Error("Expected a tape bit");
      this.known.set(handle, value);
    }
    return this.known;
  }

  private async call<Method extends keyof Operations>(
    method: Method, input: Operations[Method]["input"],
  ): Promise<Operations[Method]["output"]> {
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
