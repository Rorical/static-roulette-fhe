import { toBeHex, isError, type Contract, type Log, type JsonRpcProvider } from "ethers";
import type { DuelEvent, GameView } from "./contract";
import type { Decryption } from "./decryption";
import type { Handle } from "./decryption-worker";

const HISTORY_BLOCKS = 128;
const SPENT_EVENTS = ["TapePlayed", "TapeEjected"];

export class DuelHistory {
  constructor(
    private readonly provider: JsonRpcProvider,
    private readonly duel: Contract,
    private readonly address: string,
  ) {}

  async logs(gameId: bigint, fromBlock: number, toBlock: number, events?: string[]): Promise<Log[]> {
    if (fromBlock > toBlock) return [];
    const topics = events?.map((name) => this.duel.interface.getEvent(name)!.topicHash) ?? null;
    const filter = [topics, toBeHex(gameId, 32)];
    const logs = await this.range(filter, fromBlock, toBlock);
    return logs.sort((a, b) => a.blockNumber - b.blockNumber || a.index - b.index);
  }

  async latestRoll(gameId: bigint, block: number): Promise<Log | undefined> {
    let end = block;
    let width = HISTORY_BLOCKS;
    while (end >= 0) {
      const start = Math.max(0, end - width + 1);
      const roll = (await this.logs(gameId, start, end, ["SeedRevealed"])).at(-1);
      if (roll || start === 0) return roll;
      const state = await this.duel.getGame(gameId, { blockTag: start - 1 }).catch((error: unknown) => {
        if (isError(error, "BAD_DATA") && error.value === "0x") return undefined;
        throw error;
      });
      // Before the first deal, only a rejected match can have consumed a seed.
      if (!state || (Number(state.roundNumber) === 0 && Number(state.status) !== 5)) return;
      end = start - 1;
      width *= 2;
    }
  }

  private async range(topics: (string[] | string | null)[], fromBlock: number, toBlock: number): Promise<Log[]> {
    try {
      return await this.provider.getLogs({ address: this.address, topics, fromBlock, toBlock });
    } catch (error) {
      const response = error as {
        message?: string;
        error?: { message?: string };
        info?: { error?: { message?: string } };
      } | null;
      const message = response?.error?.message ?? response?.info?.error?.message ?? response?.message ?? "";
      if (fromBlock === toBlock || !/range|too many (?:blocks|logs|results)|more than .*results|limit exceeded|response size/i.test(message)) {
        throw error;
      }
      const middle = Math.floor((fromBlock + toBlock) / 2);
      return [
        ...await this.range(topics, fromBlock, middle),
        ...await this.range(topics, middle + 1, toBlock),
      ];
    }
  }

  decode(logs: readonly Log[]): DuelEvent[] {
    const events: DuelEvent[] = [];
    for (const log of [...logs].sort((a, b) => a.blockNumber - b.blockNumber || a.index - b.index)) {
      const parsed = this.duel.interface.parseLog(log);
      if (!parsed || parsed.name === "SeedRevealed") continue;
      const data: DuelEvent["data"] = {};
      for (const [key, value] of Object.entries(parsed.args.toObject())) {
        if (key !== "gameId") data[key] = typeof value === "bigint" ? Number(value) : value;
      }
      events.push({ name: parsed.name, data });
    }
    return events;
  }

  async spent(gameId: bigint, view: GameView, block: number, decryption: Decryption): Promise<boolean[]> {
    let missing = view.head;
    let end = block;
    const spentLogs: Log[] = [];
    while (missing > 0) {
      const start = Math.max(0, end - HISTORY_BLOCKS + 1);
      const found = (await this.logs(gameId, start, end, SPENT_EVENTS)).slice(-missing);
      spentLogs.unshift(...found);
      missing -= found.length;
      if (missing > 0) end = await this.spendBlock(gameId, view.roundNumber, missing, start - 1);
    }
    // The last head-many spends belong to this round, including ejections.
    const events = this.decode(spentLogs);
    const handles = events.filter(({ name }) => name === "TapeEjected").map(({ data }) => data.handle as Handle);
    const ejected = handles.length ? (await decryption.publicValues([...new Set(handles)])).clearValues : {};
    return events.map(({ name, data }) =>
      Boolean(name === "TapeEjected" ? ejected[data.handle as Handle] : data.contaminated),
    );
  }

  private async spendBlock(gameId: bigint, round: number, head: number, latest: number): Promise<number> {
    const alreadySpent = async (blockTag: number) => {
      try {
        const state = await this.duel.getGame(gameId, { blockTag });
        return Number(state.roundNumber) > round ||
          (Number(state.roundNumber) === round && Number(state.head) >= head);
      } catch (error) {
        if (isError(error, "BAD_DATA") && error.value === "0x") return false;
        throw error;
      }
    };
    if (latest < 1 || !await alreadySpent(latest)) throw new Error("Missing spent tape history");
    // Skip long idle stretches without asking the RPC for an oversized log range.
    let upper = latest;
    let distance = HISTORY_BLOCKS;
    let lower = Math.max(0, upper - distance);
    while (lower > 0 && await alreadySpent(lower)) {
      upper = lower;
      distance *= 2;
      lower = Math.max(0, upper - distance);
    }
    while (upper - lower > 1) {
      const middle = Math.floor((upper + lower) / 2);
      if (await alreadySpent(middle)) upper = middle;
      else lower = middle;
    }
    return upper;
  }
}
