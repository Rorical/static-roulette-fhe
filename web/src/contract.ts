import type { Result } from "ethers";

export const SEPOLIA_ID = 11155111n;

export const duelAbi = [
  "function startGame() returns (uint256 gameId)",
  "function useItem(uint256 gameId, uint8 item)",
  "function play(uint256 gameId, bool toSpeaker)",
  "function resolve(uint256 gameId, uint8 outcome, bytes proof)",
  "function advanceEntity(uint256 gameId)",
  "function currentGameOf(address player) view returns (uint256 gameId)",
  "function getGame(uint256 gameId) view returns ((address player, uint8 status, uint8 winner, uint8 activeSide, uint32 roundNumber, bool overloaded, bool amplified, uint8[2] sanity, bool[2] jammed, uint8[][2] items, uint8 tapeCount, uint8 contaminatedCount, uint8 head, uint8[2] knownMask, uint8 overwriteUsed, uint8 pending, bytes32 pendingHandle, bool pendingToSpeaker) viewState)",
  "function tapeHandles(uint256 gameId) view returns (bytes32[] contaminated, bytes32[] overwritten)",
  "event GameStarted(uint256 indexed gameId, address indexed player, uint8 firstSide)",
  "event RoundStarted(uint256 indexed gameId, uint32 round, uint8 tapeCount, uint8 contaminatedCount)",
  "event ItemDrawn(uint256 indexed gameId, uint8 side, uint8 item)",
  "event ItemUsed(uint256 indexed gameId, uint8 side, uint8 item)",
  "event ItemDestroyed(uint256 indexed gameId, uint8 side, uint8 item)",
  "event TapesLearned(uint256 indexed gameId, uint8 side, uint8 positionsMask)",
  "event TapeEjected(uint256 indexed gameId, uint8 position, bytes32 handle)",
  "event OutcomePending(uint256 indexed gameId, uint8 side, bytes32 handle)",
  "event TapePlayed(uint256 indexed gameId, uint8 side, bool toSpeaker, bool contaminated, bool doubled)",
  "event SanityChanged(uint256 indexed gameId, uint8 side, uint8 sanity)",
  "event Overloaded(uint256 indexed gameId)",
  "event TurnPassed(uint256 indexed gameId, uint8 activeSide)",
  "event GameFinished(uint256 indexed gameId, uint8 winner)",
];

export interface GameView {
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
  pendingHandle: string;
}

export function toView(state: Result): GameView {
  return {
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
