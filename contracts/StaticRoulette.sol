// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteEntity} from "./StaticRouletteEntity.sol";

/// @title Static Roulette
/// @author Static Roulette contributors
/// @notice A one-player tape duel against an entity whose decisions use encrypted tape state.
contract StaticRoulette is StaticRouletteEntity {
    uint256 internal _gameCount;
    mapping(uint256 gameId => Game game) internal _games;
    /// @notice ID of the player's latest game, or zero before their first game.
    mapping(address player => uint256 gameId) public currentGameOf;

    error DirectCallerRequired();
    error GameNotPlaying();
    error WrongTurn();
    error OutcomeAlreadyPending();
    error NoOutcomePending();

    modifier directCaller() {
        // A wrapper could revert unfavorable public rolls after reading their effects.
        if (msg.sender != tx.origin || msg.sender.code.length != 0) revert DirectCallerRequired();
        _;
    }

    /// @notice Start a duel and abandon any live game belonging to the caller.
    /// @return gameId The newly dealt game.
    function startGame() external directCaller returns (uint256 gameId) {
        GameView storage previous = _games[currentGameOf[msg.sender]].state;
        if (previous.status == Status.PLAYING) {
            previous.status = Status.ABANDONED;
            _clearPending(previous);
        }

        gameId = ++_gameCount;
        currentGameOf[msg.sender] = gameId;
        Game storage game = _games[gameId];
        GameView storage state = game.state;
        state.player = msg.sender;
        state.status = Status.PLAYING;
        state.winner = NO_WINNER;
        state.sanity = [MAX_SANITY, MAX_SANITY];
        state.activeSide = _roll(gameId, game, 2);
        emit GameStarted(gameId, msg.sender, state.activeSide);
        _startRound(gameId, game);
    }

    /// @notice Use an item from the player's inventory.
    /// @param gameId The active game.
    /// @param item The item type to consume.
    function useItem(uint256 gameId, Item item) external directCaller {
        Game storage game = _playerTurn(gameId);
        _useItem(gameId, game, item, _itemIndex(game.state, item));
    }

    /// @notice Commit the current tape to a target and publish its encrypted outcome.
    /// @param gameId The active game.
    /// @param toSpeaker True to target the opponent, false to use headphones.
    function play(uint256 gameId, bool toSpeaker) external directCaller {
        Game storage game = _playerTurn(gameId);
        game.state.pendingToSpeaker = toSpeaker;
        _publish(gameId, game.state, Pending.PLAY, _playOutcome(game, toSpeaker));
    }

    /// @notice Verify and settle the current pending action and continue the entity turn if applicable.
    /// @param gameId The active game.
    /// @param outcome The decrypted action byte for the current pending handle.
    /// @param proof The relayer's KMS proof for that handle and value.
    function resolve(uint256 gameId, uint8 outcome, bytes calldata proof) external directCaller {
        Game storage game = _playingGame(gameId);
        GameView storage state = game.state;
        if (state.pending == Pending.NONE) revert NoOutcomePending();

        bytes32[] memory handles = new bytes32[](1);
        handles[0] = state.pendingHandle;
        FHE.checkSignatures(handles, abi.encode(outcome), proof);

        uint32 round = state.roundNumber;
        _clearPending(state);
        uint8 decision = outcome >> 2;
        if (decision < SPEAKER) {
            Item item = Item(decision);
            _useItem(gameId, game, item, _itemIndex(state, item));
        } else {
            _applyPlay(gameId, game, decision == SPEAKER, (outcome & 1) != 0, (outcome & 2) != 0);
        }
        if (state.roundNumber == round) _actEntity(gameId, game);
    }

    /// @notice Progress an entity turn with no outcome pending.
    /// @param gameId The active game.
    function advanceEntity(uint256 gameId) external directCaller {
        Game storage game = _playingGame(gameId);
        if (game.state.activeSide != 1) revert WrongTurn();
        if (game.state.pending != Pending.NONE) revert OutcomeAlreadyPending();
        _actEntity(gameId, game);
    }

    /// @notice Read the public state needed to reconstruct the current duel.
    /// @param gameId The game to read.
    /// @return viewState The current public game state.
    function getGame(uint256 gameId) external view returns (GameView memory viewState) {
        viewState = _games[gameId].state;
        if (viewState.status == Status.NONE) viewState.winner = NO_WINNER;
    }

    /// @notice Read original-position ciphertext handles for the current round.
    /// @param gameId The game to read.
    /// @return contaminated Handles for the current kind of each tape.
    /// @return overwritten Handles for the persistent overwrite result, or zero at unused positions.
    function tapeHandles(
        uint256 gameId
    ) external view returns (bytes32[] memory contaminated, bytes32[] memory overwritten) {
        Game storage game = _games[gameId];
        uint8 count = game.state.tapeCount;
        contaminated = new bytes32[](count);
        overwritten = new bytes32[](count);
        for (uint8 position; position < count; ++position) {
            contaminated[position] = ebool.unwrap(game.tapes[position].contaminated);
            overwritten[position] = ebool.unwrap(game.tapes[position].overwritten);
        }
    }

    function _playingGame(uint256 gameId) private view returns (Game storage game) {
        game = _games[gameId];
        if (game.state.status != Status.PLAYING) revert GameNotPlaying();
    }

    function _playerTurn(uint256 gameId) private view returns (Game storage game) {
        game = _playingGame(gameId);
        if (game.state.activeSide != 0 || game.state.player != msg.sender) revert WrongTurn();
        if (game.state.pending != Pending.NONE) revert OutcomeAlreadyPending();
    }

    function _clearPending(GameView storage state) private {
        state.pending = Pending.NONE;
        state.pendingHandle = bytes32(0);
        state.pendingToSpeaker = false;
    }
}
