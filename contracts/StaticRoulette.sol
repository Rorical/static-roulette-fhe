// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {euint8} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteEntity} from "./StaticRouletteEntity.sol";

/// @title Static Roulette
/// @author Static Roulette contributors
/// @notice A one-player tape duel against an entity whose decisions use encrypted tape state.
contract StaticRoulette is StaticRouletteEntity {
    /// @notice Commit a duel and abandon any live game belonging to the caller.
    /// @param session The key authorized to play and read private tapes.
    /// @return gameId The newly committed game.
    function startGame(address session) external returns (uint256 gameId) {
        GameView storage previous = _games[currentGameOf[msg.sender]].state;
        if (previous.status == Status.PLAYING) {
            previous.status = Status.ABANDONED;
            _clearPending(previous);
        }

        gameId = ++_gameCount;
        currentGameOf[msg.sender] = gameId;
        GameView storage state = _games[gameId].state;
        _setSeat(state, 0, msg.sender, session);
        state.status = Status.PLAYING;
        state.winner = NO_WINNER;
        _publish(gameId, state, Pending.START, euint8.wrap(0));
    }

    /// @notice Progress an entity turn with no outcome pending.
    /// @param gameId The active game.
    function advanceEntity(uint256 gameId) external {
        Game storage game = _playingGame(gameId);
        if (game.state.pending != Pending.NONE) revert OutcomeAlreadyPending();
        if (game.state.activeSide != 1) revert WrongTurn();
        _actEntity(gameId, game);
    }

    function _afterResolve(uint256 gameId, Game storage game) internal override {
        _actEntity(gameId, game);
    }
}
