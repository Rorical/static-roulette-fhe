import {
  createInstance, initSDK, SepoliaConfig, type FhevmInstance,
  type KmsUserDecryptEIP712Type, type PublicDecryptResults, type UserDecryptResults,
} from "@zama-fhe/relayer-sdk/web";
import { FetchRequest, JsonRpcProvider, hexlify, toQuantity } from "ethers";

import { timed } from "./timing";

export type Handle = `0x${string}`;

export interface Operations {
  initialize: { input: { rpc: string; contracts: string[]; player: string }; output: string };
  public: { input: Handle[]; output: PublicDecryptResults };
  encryptStake: { input: { contract: string; owner: string; amount: bigint }; output: { handle: string; proof: string } };
  authorize: { input: null; output: KmsUserDecryptEIP712Type };
  private: { input: { contract: string; handles: Handle[]; signature: string }; output: UserDecryptResults };
}

type Request = {
  [Method in keyof Operations]: { method: Method; input: Operations[Method]["input"] };
}[keyof Operations];

const DURATION = 1;
let sdk: FhevmInstance;
let contracts: string[];
let player: string;
let keys: ReturnType<FhevmInstance["generateKeypair"]>;
let start: number;

async function execute(request: Request) {
  switch (request.method) {
    case "initialize":
      ({ contracts, player } = request.input);
      await initSDK({ thread: 0 });
      {
        const rpc = new FetchRequest(request.input.rpc);
        rpc.timeout = 30_000;
        const provider = new JsonRpcProvider(rpc, SepoliaConfig.chainId, { staticNetwork: true });
        sdk = await createInstance({
          ...SepoliaConfig,
          network: {
            // ChainSession verifies the configured endpoint before starting the worker.
            request: ({ method, params }) => method === "eth_chainId"
              ? Promise.resolve(toQuantity(SepoliaConfig.chainId))
              : timed("sdk.rpc." + method, provider.send(method, params ?? [])),
          },
        });
      }
      return SepoliaConfig.aclContractAddress;
    case "public":
      return sdk.publicDecrypt(request.input);
    case "encryptStake": {
      const { contract, owner, amount } = request.input;
      const { handles, inputProof } = await sdk.createEncryptedInput(contract, owner).add64(amount).encrypt();
      return { handle: hexlify(handles[0]), proof: hexlify(inputProof) };
    }
    case "authorize":
      keys = sdk.generateKeypair();
      start = Math.floor(Date.now() / 1000) - 60;
      return sdk.createEIP712(keys.publicKey, contracts, start, DURATION);
    case "private": {
      const { contract, handles, signature } = request.input;
      return sdk.userDecrypt(
        handles.map((handle) => ({ handle, contractAddress: contract })),
        keys.privateKey, keys.publicKey, signature, contracts, player, start, DURATION,
      );
    }
  }
}

self.onmessage = async ({ data }: MessageEvent<Request>) => {
  try {
    self.postMessage({ value: await execute(data) });
  } catch (error) {
    // Keep SDK error details in the worker. Only classify retryable relayer delays.
    const retryable = error instanceof Error && /not.ready|not yet|timed.out|fetch|429|503/i.test(error.message);
    self.postMessage({ error: true, retryable });
  }
};
