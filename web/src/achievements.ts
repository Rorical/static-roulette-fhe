import { ZeroAddress, type Contract } from "ethers";
import { SEPOLIA_ID, type Mode } from "./contract";
import { InterfaceError } from "./deadline";

export const achievementsAbi = [
  "function catalog() pure returns ((uint8 id, string key, string title, string rarity, uint8 kind)[] achievements)",
  "function ownedBy(address owner) view returns ((uint8 id, uint64 claimedAt, uint256 tokenId)[] achievements)",
  "function isClaimable(address owner, uint8 id, address game, uint256 gameId) view returns (bool eligible)",
  "function claim(uint8 id) returns (uint256 tokenId)",
  "function claim(uint8 id, address game, uint256 gameId) returns (uint256 tokenId)",
  "function LEADERBOARD() view returns (address)",
  "function PVE() view returns (address)",
  "function ARENA() view returns (address)",
];

const STATS = 0;

interface Definition {
  id: number;
  key: string;
  title: string;
  rarity: string;
  kind: number;
}

interface Owned {
  id: bigint;
  claimedAt: bigint;
  tokenId: bigint;
}

export interface AchievementGame {
  mode: Mode;
  gameId: string;
}

type GameReferences = Record<number, AchievementGame[]>;

export class Achievements {
  private definitions?: Promise<Definition[]>;

  constructor(
    readonly contract: Contract,
    private readonly games: Record<Mode, string>,
  ) {}

  async verifySources(leaderboard: string): Promise<void> {
    const actual = await Promise.all([this.contract.PVE(), this.contract.ARENA(), this.contract.LEADERBOARD()]);
    if (actual[0] !== this.games.pve || actual[1] !== this.games.pvp || actual[2] !== leaderboard) {
      throw new InterfaceError("ERR_CONFIG");
    }
  }

  private catalog(): Promise<Definition[]> {
    return this.definitions ??= this.contract.catalog().then((rows: Definition[]) => rows.map((row) => ({
      id: Number(row.id), key: row.key, title: row.title, rarity: row.rarity, kind: Number(row.kind),
    }))).catch((error: unknown) => {
      this.definitions = undefined;
      throw error;
    });
  }

  private key(owner: string): string {
    return `static-roulette:${SEPOLIA_ID}:achievements:${this.contract.target}:${owner}`;
  }

  private references(owner: string): GameReferences {
    return JSON.parse(localStorage.getItem(this.key(owner)) ?? "{}");
  }

  private remember(owner: string, entries: { id: number; game: AchievementGame }[]): void {
    if (!entries.length) return;
    const references = this.references(owner);
    for (const { id, game } of entries) {
      const previous = references[id] ?? [];
      references[id] = [game, ...previous.filter((candidate) => !sameGame(game, candidate))];
    }
    localStorage.setItem(this.key(owner), JSON.stringify(references));
  }

  private async isClaimable(owner: string, id: number, game?: AchievementGame): Promise<boolean> {
    return this.contract.isClaimable(owner, id, game ? this.games[game.mode] : ZeroAddress, game?.gameId ?? 0n);
  }

  async items(owner?: string, latest: AchievementGame[] = []) {
    const [definitions, claimed] = await Promise.all([
      this.catalog(), owner ? this.contract.ownedBy(owner) as Promise<Owned[]> : [],
    ]);
    const byId = new Map(claimed.map((item) => [Number(item.id), item]));
    const references = owner ? this.references(owner) : {};
    const items = await Promise.all(definitions.map(async (definition) => {
      const { id, kind } = definition;
      const owned = byId.get(id);
      let claimable = false;
      let game: AchievementGame | undefined;
      if (owner && !owned) {
        if (kind === STATS) {
          claimable = await this.isClaimable(owner, id);
        } else {
          const candidates = [...(references[id] ?? []), ...latest];
          for (const candidate of candidates) {
            if (await this.isClaimable(owner, id, candidate)) {
              game = candidate;
              claimable = true;
              break;
            }
          }
        }
      }
      return {
        ...definition, owned: !!owned, claimable,
        tokenId: owned?.tokenId.toString() ?? null, claimedAt: owned ? Number(owned.claimedAt) : null,
        gameId: game?.gameId ?? null, mode: game?.mode ?? null,
      };
    }));
    if (owner) {
      this.remember(owner, items.flatMap(({ id, mode, gameId }) => mode && gameId ? [{ id, game: { mode, gameId } }] : []));
    }
    return items;
  }

  async unlockable(owner: string, game: AchievementGame): Promise<number[]> {
    const definitions = await this.catalog();
    const eligibility = await Promise.all(definitions.map(({ id, kind }) =>
      this.isClaimable(owner, id, kind === STATS ? undefined : game)));
    const unlocked = definitions.filter((_, index) => eligibility[index]);
    this.remember(owner, unlocked.filter(({ kind }) => kind !== STATS).map(({ id }) => ({ id, game })));
    return unlocked.map(({ id }) => id);
  }

  async claimData(owner: string, id: number, gameId?: string, mode?: Mode): Promise<string> {
    const definition = (await this.catalog()).find((entry) => entry.id === id);
    if (!definition || (definition.kind === STATS ? gameId !== undefined : !gameId) || (mode && !gameId)) {
      throw new InterfaceError("ERR_INPUT");
    }
    if (definition.kind === STATS) {
      if (!await this.isClaimable(owner, id)) throw new InterfaceError("ERR_TX_FAILED");
      return this.contract.interface.encodeFunctionData("claim(uint8)", [id]);
    }
    if (!gameId) throw new InterfaceError("ERR_INPUT");
    const modes: Mode[] = mode ? [mode] : ["pve", "pvp"];
    const candidates = modes.map((candidate) => ({ mode: candidate, gameId }));
    const eligibility = await Promise.all(candidates.map((candidate) => this.isClaimable(owner, id, candidate)));
    const eligible = candidates.filter((_, index) => eligibility[index]);
    if (eligible.length > 1) throw new InterfaceError("ERR_INPUT");
    if (!eligible.length) throw new InterfaceError("ERR_TX_FAILED");
    const game = eligible[0];
    return this.contract.interface.encodeFunctionData("claim(uint8,address,uint256)", [id, this.games[game.mode], game.gameId]);
  }
}

function sameGame(left: AchievementGame, right: AchievementGame): boolean {
  return left.mode === right.mode && left.gameId === right.gameId;
}
