import { ZeroHash, type Result } from "ethers";
import type { Handle } from "./decryption-worker";

export const SEPOLIA_ID = 11155111n;

export const duelAbi = [
  "function useItem(uint256 gameId, uint8 item)",
  "function play(uint256 gameId, bool toSpeaker)",
  "function resolve(uint256 gameId, bytes cleartexts, bytes proof)",
  "function currentGameOf(address player) view returns (uint256 gameId)",
  "function getGame(uint256 gameId) view returns ((address[2] owner, address[2] session, uint8 status, uint8 winner, uint8 activeSide, uint32 roundNumber, bool overloaded, bool amplified, uint8[2] sanity, bool[2] jammed, uint8[][2] items, uint8 tapeCount, uint8 contaminatedCount, uint8 head, uint8[2] knownMask, uint8 overwriteUsed, uint8 pending, bytes32 pendingHandle, bool pendingToSpeaker, bytes32 pendingSeed, uint8 pendingItem, bytes32 pendingDepositsOk, uint8 tier, uint64 deadline, bool privateGame) viewState)",
  "function getPending(uint256 gameId) view returns (uint8 kind, uint8 side, uint8 item, bool toSpeaker, bytes32[] handles)",
  "function stakeHandles(uint256 gameId) view returns (bytes32[2] stakes, bytes32 payout)",
  "event GameCreated(uint256 indexed gameId, address indexed owner, address session)",
  "function tapeHandles(uint256 gameId) view returns (bytes32[] contaminated, bytes32[] overwritten)",
  "event GameStarted(uint256 indexed gameId, address indexed player, uint8 firstSide)",
  "event RoundStarted(uint256 indexed gameId, uint32 round, uint8 tapeCount, uint8 contaminatedCount)",
  "event ItemDrawn(uint256 indexed gameId, uint8 side, uint8 item)",
  "event ItemUsed(uint256 indexed gameId, uint8 side, uint8 item)",
  "event ItemDestroyed(uint256 indexed gameId, uint8 side, uint8 item)",
  "event TapesLearned(uint256 indexed gameId, uint8 side, uint8 positionsMask)",
  "event TapeEjected(uint256 indexed gameId, uint8 position, bytes32 handle)",
  "event OutcomePending(uint256 indexed gameId, uint8 side, bytes32 handle)",
  "event SeedRevealed(uint256 indexed gameId, uint8 kind, uint64 seed)",
  "event TapePlayed(uint256 indexed gameId, uint8 side, bool toSpeaker, bool contaminated, bool doubled)",
  "event SanityChanged(uint256 indexed gameId, uint8 side, uint8 sanity)",
  "event Overloaded(uint256 indexed gameId)",
  "event TurnPassed(uint256 indexed gameId, uint8 activeSide)",
  "event GameFinished(uint256 indexed gameId, uint8 winner)",
];

export const pveAbi = [
  ...duelAbi,
  "function startGame(bytes32 stake, bytes inputProof, address session, uint256 expectedPrevious) returns (uint256 gameId)",
  "function advanceEntity(uint256 gameId)",
  "event GameAbandoned(uint256 indexed gameId)",
];

export const arenaAbi = [
  ...duelAbi,
  "function enterQueue(uint8 tier, address session) returns (uint256 gameId)",
  "function cancelQueue(uint256 gameId)",
  "function createPrivate(uint8 tier, address session) returns (uint256 gameId)",
  "function joinPrivate(uint256 gameId, address session)",
  "function claimTimeout(uint256 gameId)",
  "event GameMatched(uint256 indexed gameId, address indexed guest, address session)",
  "event GameCancelled(uint256 indexed gameId, bool failedDeposit)",
];

export const chipAbi = [
  "function faucet()",
  "function setOperator(address operator, uint48 until)",
  "function isOperator(address holder, address operator) view returns (bool)",
  "function confidentialBalanceOf(address holder) view returns (bytes32)",
];

export const leaderboardAbi = [
  "function playerCount() view returns (uint256)",
  "function page(uint256 offset, uint256 limit) view returns (address[] players, (uint256 games, uint256 wins, uint256 losses, uint256 pveWins, uint256 pvpWins, uint256 streak, uint256 bestStreak, uint256 rating)[] rows)",
];

export type Mode = "pve" | "pvp";
export const Status = { None: 0, Playing: 1, Finished: 2, Abandoned: 3, Waiting: 4, Cancelled: 5 } as const;
export const Pending = { None: 0, Play: 1, Entity: 2, Start: 3, Item: 4 } as const;
export const rollPurposes = ["", "play", "entity", "start", "item"];

export function pendingHandles(view: GameView): Handle[] {
  switch (view.pending) {
    case Pending.Play:
    case Pending.Entity:
      return [view.pendingHandle, view.pendingSeed];
    case Pending.Start:
      return view.pendingDepositsOk === ZeroHash
        ? [view.pendingSeed]
        : [view.pendingSeed, view.pendingDepositsOk];
    case Pending.Item:
      return [view.pendingSeed];
    default:
      return [];
  }
}

export interface GameView {
  owner: string[];
  session: string[];
  status: number;
  winner: number;
  activeSide: number;
  roundNumber: number;
  overloaded: boolean;
  amplified: boolean;
  sanity: number[];
  jammed: boolean[];
  items: number[][];
  tapeCount: number;
  contaminatedCount: number;
  head: number;
  knownMask: number[];
  overwriteUsed: number;
  pending: number;
  pendingHandle: Handle;
  pendingToSpeaker: boolean;
  pendingSeed: Handle;
  pendingItem: number;
  pendingDepositsOk: Handle;
  tier: number;
  deadline: number;
  privateGame: boolean;
}

export function toView(state: Result): GameView {
  return {
    owner: [...state.owner],
    session: [...state.session],
    status: Number(state.status),
    winner: Number(state.winner),
    activeSide: Number(state.activeSide),
    roundNumber: Number(state.roundNumber),
    overloaded: state.overloaded,
    amplified: state.amplified,
    sanity: state.sanity.map(Number),
    jammed: [...state.jammed],
    items: state.items.map((items: Result) => items.map(Number)),
    tapeCount: Number(state.tapeCount),
    contaminatedCount: Number(state.contaminatedCount),
    head: Number(state.head),
    knownMask: state.knownMask.map(Number),
    overwriteUsed: Number(state.overwriteUsed),
    pending: Number(state.pending),
    pendingHandle: state.pendingHandle,
    pendingToSpeaker: state.pendingToSpeaker,
    pendingSeed: state.pendingSeed,
    pendingItem: Number(state.pendingItem),
    pendingDepositsOk: state.pendingDepositsOk,
    tier: Number(state.tier),
    deadline: Number(state.deadline),
    privateGame: state.privateGame,
  };
}

export interface TapeKnowledge {
  position: number;
  contaminated: boolean;
  overwritten: boolean | null;
}

export interface DuelEvent {
  name: string;
  data: Record<string, string | number | boolean>;
}
