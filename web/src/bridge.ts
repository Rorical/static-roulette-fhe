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

function transactionPending(error: unknown): boolean {
  return error instanceof InterfaceError && error.message === "ERR_TX_PENDING";
}

function gameReference(id: string): bigint {
  if (typeof id !== "string") throw new InterfaceError("ERR_INPUT");
  return decimal(id, MAX_GAME_ID, 1n);
}

export function createBridge() {
  const messages: string[] = [];
  let session: ChainSession | undefined;
  let commandRunning = false;
  let background: Promise<void> | undefined;
  let walletChanged = false;
  let failedObservationGeneration: number | undefined;
  let nextLeaderboardRequest = 0;
  const emit = (message: object) => messages.push(JSON.stringify(message));
  const base = new URL(import.meta.env.BASE_URL, location.href);
  base.search = "";
  base.hash = "";

  const invite = new URLSearchParams(location.search).get("game");
  let inviteId = "";
  if (invite !== null) {
    try {
      inviteId = gameReference(invite).toString();
      emit({ type: "invite", gameId: inviteId });
    } catch {
      emit({ type: "error", command: "invite", message: "ERR_INPUT", needsFunds: false, requestId: null });
    }
  }

  function getSession(): ChainSession {
    if (!session) {
      const {
        VITE_SEPOLIA_RPC_URL: rpc, VITE_STATIC_ROULETTE_ADDRESS: pve, VITE_STATIC_ROULETTE_ARENA_ADDRESS: arena,
        VITE_STATIC_CHIPS_ADDRESS: chip, VITE_STATIC_LEADERBOARD_ADDRESS: leaderboard,
        VITE_STATIC_ACHIEVEMENTS_ADDRESS: achievements,
      } = import.meta.env;
      if (!rpc || !pve || !arena || !chip || !leaderboard || !achievements) throw new InterfaceError("ERR_CONFIG");
      session = new ChainSession(rpc, {
        pve: getAddress(pve), arena: getAddress(arena), chip: getAddress(chip), leaderboard: getAddress(leaderboard),
        achievements: getAddress(achievements),
      }, emit);
    }
    return session;
  }

  function report(command: string, error: unknown, requestId: number | null = null): void {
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
    if (message === "ERR_WALLET_PENDING") session?.publishWalletRequest();
    emit({ type: "error", command, message, needsFunds, requestId });
  }

  function run(command: string, execute: (chain: ChainSession) => Promise<void> | void, resumeMode?: Mode): void {
    if (commandRunning) {
      report(command, new InterfaceError("ERR_BUSY"));
      return;
    }
    commandRunning = true;
    const displayedView = session?.displayedView;
    const ownerAtDispatch = session?.walletAddress;
    const generationAtDispatch = session?.walletGeneration;
    const accountBound = command !== "connectWallet" && command !== "resume";
    emit({ type: "waiting", command, stage: command === "fund" ? "fund" : "deck" });

    void (async () => {
      await background;
      const chain = getSession();
      if (!navigator.locks) throw new InterfaceError("ERR_BROWSER");
      if (command === "resume") {
        if (resumeMode !== undefined && resumeMode !== "pve" && resumeMode !== "pvp") {
          throw new InterfaceError("ERR_INPUT");
        }
        await chain.connect(false);
        // Present the requested desk independently of the pending-write journal.
        await chain.resume(resumeMode, false, true);
        const generation = chain.walletGeneration;
        await navigator.locks.request(LOCK, { ifAvailable: true }, async (lock) => {
          if (!lock) {
            chain.publishWalletRequest();
            return;
          }
          try {
            await chain.connect(false);
            if (chain.walletGeneration !== generation) throw new InterfaceError("ERR_WALLET_CHANGED");
            await chain.prepare();
            await chain.resume(resumeMode);
          } catch (error) {
            if (chain.walletGeneration === generation) chain.resetProgress(transactionPending(error));
            report("recover", error);
          }
        });
        return;
      }
      await navigator.locks.request(LOCK, async () => {
        await chain.connect(command === "connectWallet");
        if (accountBound) {
          if (!ownerAtDispatch) throw new InterfaceError("ERR_NO_WALLET");
          if (chain.walletAddress !== ownerAtDispatch || chain.walletGeneration !== generationAtDispatch) {
            throw new InterfaceError("ERR_WALLET_CHANGED");
          }
        }
        walletChanged = false;
        const walletRecovery = command === "recoverWalletRequest" || command === "abandonWalletRequest";
        if (!walletRecovery && await chain.prepare()) {
          if (command !== "connectWallet") throw new InterfaceError("ERR_BUSY");
        }
        if ((command === "play" || command === "useItem") && chain.displayedView !== displayedView) {
          throw new InterfaceError("ERR_BUSY");
        }
        await execute(chain);
        if (accountBound && chain.walletGeneration !== generationAtDispatch) throw new InterfaceError("ERR_WALLET_CHANGED");
      });
    })().then(() => emit({ type: "idle", command })).catch((error: unknown) => {
      const advancesDesk = ["play", "useItem", "resume", "connectWallet", "fund",
        "startPve", "startGame", "enterQueue", "cancelQueue", "createPrivate", "joinPrivate"].includes(command);
      if (advancesDesk && (!accountBound || session?.walletGeneration === generationAtDispatch)) {
        session?.resetProgress(transactionPending(error));
      }
      report(command, error);
    }).finally(() => { commandRunning = false; });
  }

  const onWalletChange = () => {
    // Keep completions already queued for the UI while dropping the previous owner's data.
    const completions = messages.flatMap((packet) => {
      const message = JSON.parse(packet);
      if (message.type === "leaderboard" || message.type === "achievements") {
        return [JSON.stringify({
          type: "error", command: message.type === "leaderboard" ? "loadLeaderboard" : "loadAchievements",
          message: "ERR_WALLET_CHANGED", needsFunds: false, requestId: message.requestId ?? null,
        })];
      }
      return ["error", "idle", "invite", "inviteCopied"].includes(message.type) ? [packet] : [];
    });
    messages.splice(0, messages.length, ...completions);
    session?.invalidateWallet();
    walletChanged = true;
    failedObservationGeneration = undefined;
  };
  const injected = injectedWallet();
  injected?.on?.("accountsChanged", onWalletChange);
  injected?.on?.("chainChanged", onWalletChange);

  window.setInterval(() => {
    const chain = session;
    chain?.retryReads();
    if (!chain || commandRunning || background || (!walletChanged && !chain.observing)) return;
    const generation = chain.walletGeneration;
    background = navigator.locks?.request(LOCK, { ifAvailable: true }, async (lock) => {
      if (!lock) return;
      if (walletChanged) {
        walletChanged = false;
        await chain.connect(false);
        await chain.resume(undefined, false);
      }
      const progressed = await chain.observe();
      if (progressed || failedObservationGeneration === chain.walletGeneration) {
        failedObservationGeneration = undefined;
        emit({ type: "idle", command: "observe" });
      }
    }).then(() => {}).catch((error: unknown) => {
      if (chain.walletGeneration === generation) {
        failedObservationGeneration = generation;
        chain.resetProgress(transactionPending(error));
      }
      report("observe", error);
    }).finally(() => { background = undefined; });
  }, 1_500);

  return {
    connectWallet: (reopenDesk = false) => run("connectWallet", (chain) =>
      chain.resume(undefined, true, reopenDesk)),
    faucet: () => run("faucet", (chain) => chain.faucet()),
    approveOperator: (mode: "pve" | "arena", approved = true) => run("approveOperator", (chain) => {
      if (mode !== "pve" && mode !== "arena") throw new InterfaceError("ERR_INPUT");
      return chain.approveOperator(mode, approved);
    }),
    revealBalance: () => run("revealBalance", (chain) => chain.revealBalance()),
    startPve: (amount: string, replacementId?: string) => run("startPve", (chain) =>
      chain.startPve(decimal(amount, MAX_STAKE_INPUT),
        replacementId === undefined ? undefined : gameReference(replacementId))),
    startGame: () => run("startGame", (chain) => chain.startPve(0n)),
    enterQueue: (tier: number) => run("enterQueue", (chain) => chain.arenaEntry("enterQueue", Number(decimal(tier, 3n)))),
    cancelQueue: (id: string) => run("cancelQueue", (chain) => chain.cancelQueue(gameReference(id))),
    createPrivate: (tier: number) => run("createPrivate", (chain) => chain.arenaEntry("createPrivate", Number(decimal(tier, 3n)))),
    joinPrivate: (id: string) => run("joinPrivate", (chain) => chain.arenaEntry("joinPrivate", decimal(id, MAX_GAME_ID, 1n))),
    claimTimeout: (id: string) => run("claimTimeout", (chain) => chain.claimTimeout(gameReference(id))),
    loadAchievements: () => {
      void (async () => getSession().loadAchievements())().catch((error: unknown) => report("loadAchievements", error));
    },
    claimAchievement: (id: number, gameId?: string, mode?: Mode) => run("claimAchievement", (chain) => {
      if (mode !== undefined && mode !== "pve" && mode !== "pvp") throw new InterfaceError("ERR_INPUT");
      const reference = gameId === undefined ? undefined : gameReference(gameId).toString();
      return chain.claimAchievement(Number(decimal(id, 255n, 1n)), reference, mode);
    }),
    loadLeaderboard: (offset: number, limit: number, mode: Mode = "pvp") => {
      const requestId = ++nextLeaderboardRequest;
      void (async () => {
        if (mode !== "pve" && mode !== "pvp") throw new InterfaceError("ERR_INPUT");
        const max = BigInt(Number.MAX_SAFE_INTEGER);
        await getSession().loadLeaderboard(Number(decimal(offset, max)), Number(decimal(limit, max)), mode, requestId);
      })().catch((error: unknown) => report("loadLeaderboard", error, requestId));
      return requestId;
    },
    resume: (mode?: Mode) => run("resume", () => {}, mode),
    recoverWalletRequest: (id: string, hash: string) => run("recoverWalletRequest", (chain) => {
      if (!/^0x[0-9a-f]{64}$/i.test(hash)) throw new InterfaceError("ERR_INPUT");
      return chain.recoverWalletRequest(id, hash);
    }),
    abandonWalletRequest: (id: string) => run("abandonWalletRequest", (chain) => chain.abandonWalletRequest(id)),
    fund: () => run("fund", (chain) => chain.fund()),
    useItem: (item: number) => run("useItem", (chain) => chain.move("useItem", Number(decimal(item, 7n)))),
    play: (toSpeaker: boolean) => run("play", (chain) => {
      if (typeof toSpeaker !== "boolean") throw new InterfaceError("ERR_INPUT");
      return chain.move("play", toSpeaker);
    }),
    achievementAddress: () => import.meta.env.VITE_STATIC_ACHIEVEMENTS_ADDRESS ?? "",
    inviteGameId: () => inviteId,
    inviteBaseUrl: () => base.href,
    copyInvite: (id: string) => {
      const task = async () => {
        const url = new URL(base);
        const gameId = gameReference(id).toString();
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
