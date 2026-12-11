import { getAddress, isError } from "ethers";
import { ChainSession } from "./chain-session";
import type { Mode } from "./contract";
import { InterfaceError } from "./deadline";
import { injectedWallet } from "./main-wallet";
import { insufficientFunds } from "./transaction-journal";

const LOCK = "static-roulette:sepolia";
const MAX_GAME_ID = (1n << 256n) - 1n;
const MAX_STAKE_INPUT = (1n << 64n) - 1n;

function decimal(value: string | number, maximum: bigint, minimum = 0n): bigint {
  const text = String(value);
  if ((typeof value === "number" && !Number.isSafeInteger(value)) ||
      text.length > 78 || !/^\d+$/.test(text)) throw new InterfaceError("ERR_INPUT");
  const input = BigInt(text);
  if (input < minimum || input > maximum) throw new InterfaceError("ERR_INPUT");
  return input;
}

export function createBridge() {
  const messages: string[] = [];
  let session: ChainSession | undefined;
  let commandRunning = false;
  let background: Promise<void> | undefined;
  let walletChanged = false;
  const emit = (message: object) => messages.push(JSON.stringify(message));
  const base = new URL(import.meta.env.BASE_URL, location.href);
  base.search = "";
  base.hash = "";

  const invite = new URLSearchParams(location.search).get("game");
  let inviteId = "";
  if (invite !== null) {
    try {
      inviteId = decimal(invite, MAX_GAME_ID, 1n).toString();
      emit({ type: "invite", gameId: inviteId });
    } catch {
      emit({ type: "error", message: "ERR_INPUT", needsFunds: false });
    }
  }

  function getSession(): ChainSession {
    if (!session) {
      const {
        VITE_SEPOLIA_RPC_URL: rpc, VITE_STATIC_ROULETTE_ADDRESS: pve, VITE_STATIC_ROULETTE_ARENA_ADDRESS: arena,
        VITE_STATIC_CHIPS_ADDRESS: chip, VITE_STATIC_LEADERBOARD_ADDRESS: leaderboard,
      } = import.meta.env;
      if (!rpc || !pve || !arena || !chip || !leaderboard) throw new InterfaceError("ERR_CONFIG");
      session = new ChainSession(rpc, {
        pve: getAddress(pve), arena: getAddress(arena), chip: getAddress(chip), leaderboard: getAddress(leaderboard),
      }, emit);
    }
    return session;
  }

  function report(command: string, error: unknown): void {
    const needsFunds = error instanceof InterfaceError && error.message === "ERR_FUNDS";
    if (needsFunds) session?.requireTopUp();
    const code = (error as { code?: string | number } | null)?.code;
    const message = error instanceof InterfaceError ? error.message
      : insufficientFunds(error) ? "ERR_FUNDS"
      : isError(error, "ACTION_REJECTED") || code === 4001 ? "ERR_WALLET_CANCELLED"
      : "ERR_CHAIN";
    if (!(error instanceof InterfaceError)) {
      // RPC errors can include the configured URL.
      console.warn("Static Roulette", command, code ??
        (error instanceof Error ? error.name : "UnknownError"));
    }
    emit({ type: "error", command, message, needsFunds });
  }

  function run(command: string, execute: (chain: ChainSession) => Promise<void>): void {
    if (commandRunning) return;
    commandRunning = true;
    const displayedView = session?.displayedView;
    emit({ type: "waiting", stage: command === "fund" ? "fund" : "deck" });

    void (async () => {
      await background;
      const chain = getSession();
      if (!navigator.locks) throw new InterfaceError("ERR_BROWSER");
      if (command === "resume") {
        await chain.connect(false);
        // An unresolved write must not block a confirmed read-only snapshot.
        await chain.resume(undefined, false);
      }
      await navigator.locks.request(LOCK, async () => {
        const prompt = command === "connectWallet" || command === "fund";
        await chain.connect(prompt);
        walletChanged = false;
        if (command !== "loadLeaderboard" && await chain.prepare()) return;
        // A queued click belongs to the desk that was visible before the observer ran.
        if ((command === "play" || command === "useItem") && chain.displayedView !== displayedView) return;
        await execute(chain);
      });
    })().then(() => emit({ type: "idle" })).catch((error: unknown) => report(command, error))
      .finally(() => { commandRunning = false; });
  }

  const onWalletChange = () => {
    messages.length = 0;
    session?.invalidateWallet();
    walletChanged = true;
  };
  const injected = injectedWallet();
  injected?.on?.("accountsChanged", onWalletChange);
  injected?.on?.("chainChanged", onWalletChange);

  window.setInterval(() => {
    const chain = session;
    if (!chain || commandRunning || background || (!walletChanged && !chain.observing)) return;
    background = navigator.locks?.request(LOCK, { ifAvailable: true }, async (lock) => {
      if (!lock) return;
      if (walletChanged) {
        walletChanged = false;
        await chain.connect(false);
        await chain.resume(undefined, false);
      }
      if (await chain.observe()) emit({ type: "idle" });
    }).then(() => {}).catch((error: unknown) => report("observe", error)).finally(() => { background = undefined; });
  }, 1_500);

  return {
    connectWallet: () => run("connectWallet", (chain) => chain.resume()),
    faucet: () => run("faucet", (chain) => chain.faucet()),
    approveOperator: (mode: "pve" | "arena", approved = true) => run("approveOperator", (chain) => {
      if (mode !== "pve" && mode !== "arena") throw new InterfaceError("ERR_INPUT");
      return chain.approveOperator(mode, approved);
    }),
    revealBalance: () => run("revealBalance", (chain) => chain.revealBalance()),
    startPve: (amount: string) => run("startPve", (chain) => chain.startPve(decimal(amount, MAX_STAKE_INPUT))),
    startGame: () => run("startGame", (chain) => chain.startPve(0n, false)),
    enterQueue: (tier: number) => run("enterQueue", (chain) => chain.arenaEntry("enterQueue", Number(decimal(tier, 3n)))),
    cancelQueue: (id?: string) => run("cancelQueue", (chain) => chain.cancelQueue(id === undefined ? undefined : decimal(id, MAX_GAME_ID, 1n))),
    createPrivate: (tier: number) => run("createPrivate", (chain) => chain.arenaEntry("createPrivate", Number(decimal(tier, 3n)))),
    joinPrivate: (id: string) => run("joinPrivate", (chain) => chain.arenaEntry("joinPrivate", decimal(id, MAX_GAME_ID, 1n))),
    claimTimeout: (id?: string) => run("claimTimeout", (chain) => chain.claimTimeout(id === undefined ? undefined : decimal(id, MAX_GAME_ID, 1n))),
    loadLeaderboard: (offset: number, limit: number, mode?: Mode) => run("loadLeaderboard", (chain) => {
      const max = BigInt(Number.MAX_SAFE_INTEGER);
      return chain.loadLeaderboard(Number(decimal(offset, max)), Number(decimal(limit, max)), mode);
    }),
    resume: (mode?: Mode) => run("resume", (chain) => chain.resume(mode)),
    fund: () => run("fund", (chain) => chain.fund()),
    useItem: (item: number) => run("useItem", (chain) => chain.move("useItem", Number(decimal(item, 7n)))),
    play: (toSpeaker: boolean) => run("play", (chain) => chain.move("play", toSpeaker)),
    inviteGameId: () => inviteId,
    inviteBaseUrl: () => base.href,
    copyInvite: (id: string) => {
      const task = async () => {
        const url = new URL(base);
        const gameId = decimal(id, MAX_GAME_ID, 1n).toString();
        url.searchParams.set("game", gameId);
        await navigator.clipboard.writeText(url.href);
        emit({ type: "inviteCopied", gameId, url: url.href });
      };
      // Clipboard writes run directly in the original button gesture.
      void task().catch((error: unknown) => report("copyInvite", error));
    },
    poll: () => messages.shift() ?? "",
  };
}
