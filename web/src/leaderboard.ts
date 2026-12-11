import type { Contract, Result } from "ethers";
import type { Mode } from "./contract";

const PAGE_SIZE = 50;
const STAT_NAMES = ["games", "wins", "losses", "pveWins", "pvpWins", "streak", "bestStreak", "rating"] as const;
type Stats = Record<typeof STAT_NAMES[number], number> & { address: string };

export async function leaderboardPage(
  leaderboard: Contract, blockTag: number, owner: string | undefined, offset: number, limit: number, mode: Mode,
) {
  const count: bigint = await leaderboard.playerCount({ blockTag });
  const entries: { address: string; stats: Result }[] = [];
  for (let start = 0n; start < count; start += BigInt(PAGE_SIZE)) {
    const [addresses, stats] = await leaderboard.page(start, PAGE_SIZE, { blockTag }) as [string[], Result[]];
    entries.push(...addresses.map((address, index) => ({ address, stats: stats[index] })));
  }
  const score = mode === "pve" ? "pveWins" : "rating";
  entries.sort((left, right) => {
    if (left.stats[score] !== right.stats[score]) return left.stats[score] > right.stats[score] ? -1 : 1;
    const leftAddress = left.address.toLowerCase();
    const rightAddress = right.address.toLowerCase();
    return leftAddress === rightAddress ? 0 : leftAddress < rightAddress ? -1 : 1;
  });
  const row = ({ address, stats }: typeof entries[number]): Stats => ({
    address,
    ...Object.fromEntries(STAT_NAMES.map((key) => [key, Number(stats[key])])) as Omit<Stats, "address">,
  });
  const rank = entries.findIndex(({ address }) => address === owner);
  return {
    offset,
    total: entries.length,
    rows: entries.slice(offset, offset + Math.min(limit, PAGE_SIZE)).map((entry, index) => ({
      ...row(entry), rank: offset + index + 1,
    })),
    you: rank === -1 ? null : { rank: rank + 1, stats: row(entries[rank]) },
  };
}
