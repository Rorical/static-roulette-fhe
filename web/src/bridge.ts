import { getAddress, isError } from "ethers";
import { ChainSession } from "./chain-session";
import { InterfaceError } from "./deadline";

type Command = "resume" | "fund" | "startGame" | "useItem" | "play";

export function createBridge() {
  const messages: string[] = [];
  let session: ChainSession | undefined;
  let busy = false;
  const emit = (message: object) => messages.push(JSON.stringify(message));

  function run(command: Command, argument?: number | boolean): void {
    if (busy) return;
    busy = true;
    emit({ type: "waiting", stage: command === "fund" ? "fund" : "deck" });

    const getSession = () => {
      if (!session) {
        const rpc = import.meta.env.VITE_SEPOLIA_RPC_URL;
        const address = import.meta.env.VITE_STATIC_ROULETTE_ADDRESS;
        if (!rpc || !address) throw new InterfaceError("ERR_CONFIG");
        session = new ChainSession(rpc, getAddress(address), emit);
      }
      return session;
    };

    const execute = async () => {
      const session = getSession();
      if (await session.prepare()) return;
      switch (command) {
        case "resume": await session.resume(); break;
        case "fund": await session.fund(); break;
        case "startGame": await session.startGame(); break;
        case "useItem":
          if (typeof argument === "number") await session.move(command, argument);
          break;
        case "play":
          if (typeof argument === "boolean") await session.move(command, argument);
          break;
      }
    };

    const task = (async () => {
      if (command === "resume" && ChainSession.hasBurner()) await getSession().showSession();
      if (!navigator.locks) throw new InterfaceError("ERR_BROWSER");
      await navigator.locks.request("static-roulette:sepolia", execute);
    })();
    task.then(() => emit({ type: "idle" })).catch((error: unknown) => {
      const needsFunds = isError(error, "INSUFFICIENT_FUNDS") && command !== "fund";
      if (needsFunds) session?.requireTopUp();
      const code = (error as { code?: string | number } | null)?.code;
      const message = error instanceof InterfaceError ? error.message
        : needsFunds ? "ERR_FUNDS"
        : isError(error, "ACTION_REJECTED") || code === 4001 ? "ERR_WALLET_CANCELLED"
        : "ERR_CHAIN";
      // RPC errors can include the configured URL. Only log an error code or class.
      if (!(error instanceof InterfaceError)) {
        console.warn("Static Roulette", command, code ??
          (error instanceof Error ? error.name : "UnknownError"));
      }
      emit({ type: "error", message, needsFunds });
    }).finally(() => { busy = false; });
  }

  return {
    resume: () => run("resume"),
    fund: () => run("fund"),
    startGame: () => run("startGame"),
    useItem: (item: number) => run("useItem", item),
    play: (toSpeaker: boolean) => run("play", toSpeaker),
    poll: () => messages.shift() ?? "",
  };
}
