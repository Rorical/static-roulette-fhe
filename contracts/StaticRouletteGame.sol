// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint8, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteRules} from "./StaticRouletteRules.sol";

/// @title Static Roulette game lifecycle
/// @author Static Roulette contributors
/// @notice Commits turn actions and verifies KMS proofs before applying them.
abstract contract StaticRouletteGame is StaticRouletteRules {
    uint256 internal _gameCount;
    mapping(uint256 gameId => Game game) internal _games;
    /// @notice ID of the owner's latest game, or zero before their first game.
    mapping(address owner => uint256 gameId) public currentGameOf;

    error GameNotPlaying();
    error WrongTurn();
    error OutcomeAlreadyPending();
    error NoOutcomePending();
    error InvalidSession();

    /// @notice Use an item from the active session's inventory.
    /// @param gameId The active game.
    /// @param item The item type to consume.
    function useItem(uint256 gameId, Item item) external {
        Game storage game = _sessionTurn(gameId);
        GameView storage state = game.state;
        uint256 index = _itemIndex(state, item);
        if (index == ITEM_SLOTS) revert ItemUnavailable();
        if (_randomItem(item)) {
            state.pendingItem = item;
            _publish(gameId, state, Pending.ITEM, euint8.wrap(0));
        } else {
            _useItem(gameId, game, item, index, Rolls(0, 0));
        }
        _afterAction(gameId, game);
    }

    /// @notice Commit the current tape to a target and publish its encrypted outcome.
    /// @param gameId The active game.
    /// @param toSpeaker True to target the opponent, false to use headphones.
    function play(uint256 gameId, bool toSpeaker) external {
        Game storage game = _sessionTurn(gameId);
        game.state.pendingToSpeaker = toSpeaker;
        _publish(gameId, game.state, Pending.PLAY, _playOutcome(game, toSpeaker));
        _afterAction(gameId, game);
    }

    /// @notice Verify and settle the current pending action.
    /// @param gameId The active game.
    /// @param cleartexts ABI-encoded public decrypt values in stored handle order.
    /// @param proof The relayer's KMS proof for the stored handles and values.
    function resolve(uint256 gameId, bytes calldata cleartexts, bytes calldata proof) external {
        Game storage game = _playingGame(gameId);
        GameView storage state = game.state;
        Pending kind = state.pending;
        if (kind == Pending.NONE) revert NoOutcomePending();

        FHE.checkSignatures(_pendingHandles(state, kind), cleartexts, proof);
        _settle(gameId, game, kind, cleartexts);
    }

    function _pendingHandles(GameView storage state, Pending kind) private view returns (bytes32[] memory handles) {
        bool hasOutcome = kind == Pending.PLAY || kind == Pending.ENTITY;
        bool hasDeposits = kind == Pending.START && state.pendingDepositsOk != bytes32(0);
        handles = new bytes32[](
            hasDeposits
                ? 3
                : hasOutcome
                    ? 2
                    : 1
        );
        if (hasOutcome) handles[0] = state.pendingHandle;
        handles[hasOutcome ? 1 : 0] = state.pendingSeed;
        if (hasDeposits) handles[1] = state.pendingDepositsOk;
    }

    function _settle(uint256 gameId, Game storage game, Pending kind, bytes calldata cleartexts) private {
        GameView storage state = game.state;
        Item item = state.pendingItem;
        uint32 round = state.roundNumber;
        _clearPending(state);
        uint64 seed;
        uint8 outcome;
        if (kind == Pending.PLAY || kind == Pending.ENTITY) (outcome, seed) = abi.decode(cleartexts, (uint8, uint64));
        else seed = abi.decode(cleartexts, (uint64));
        emit SeedRevealed(gameId, kind, seed);

        Rolls memory rolls = Rolls(seed, 0);
        if (kind == Pending.START) {
            if (_acceptStart(gameId, game, cleartexts)) _dealFirst(gameId, game, rolls);
        } else if (kind == Pending.ITEM) {
            _useItem(gameId, game, item, _itemIndex(state, item), rolls);
        } else {
            _applyOutcome(gameId, game, outcome, rolls);
        }
        _afterAction(gameId, game);
        if (state.roundNumber == round) _afterResolve(gameId, game);
    }

    /// @notice Read the commitment and ordered decrypt handles for a game.
    /// @param gameId The game to read.
    /// @return kind The pending action kind.
    /// @return side The committed side, when an action is pending.
    /// @return item The committed ITEM type.
    /// @return toSpeaker The committed PLAY target.
    /// @return handles The handles to pass to publicDecrypt.
    function getPending(
        uint256 gameId
    ) external view returns (Pending kind, uint8 side, Item item, bool toSpeaker, bytes32[] memory handles) {
        GameView storage state = _games[gameId].state;
        kind = state.pending;
        return (
            kind,
            state.activeSide,
            state.pendingItem,
            state.pendingToSpeaker,
            kind == Pending.NONE ? new bytes32[](0) : _pendingHandles(state, kind)
        );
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

    function _dealFirst(uint256 gameId, Game storage game, Rolls memory rolls) private {
        GameView storage state = game.state;
        state.sanity = [MAX_SANITY, MAX_SANITY];
        state.activeSide = _roll(gameId, rolls, 2);
        emit GameStarted(gameId, state.owner[0], state.activeSide);
        _startRound(gameId, game, rolls);
    }

    function _applyOutcome(uint256 gameId, Game storage game, uint8 outcome, Rolls memory rolls) private {
        uint8 decision = outcome >> 2;
        if (decision < SPEAKER) {
            Item item = Item(decision);
            _useItem(gameId, game, item, _itemIndex(game.state, item), rolls);
        } else {
            _applyPlay(gameId, game, decision == SPEAKER, (outcome & 1) != 0, (outcome & 2) != 0, rolls);
        }
    }

    function _playingGame(uint256 gameId) internal view returns (Game storage game) {
        game = _games[gameId];
        if (game.state.status != Status.PLAYING) revert GameNotPlaying();
    }

    function _sessionTurn(uint256 gameId) private view returns (Game storage game) {
        game = _playingGame(gameId);
        GameView storage state = game.state;
        if (msg.sender != state.session[state.activeSide]) revert WrongTurn();
        if (state.pending != Pending.NONE) revert OutcomeAlreadyPending();
        _checkTurn(state);
    }

    function _setSeat(GameView storage state, uint8 side, address owner, address session) internal {
        if (session == address(0)) revert InvalidSession();
        state.owner[side] = owner;
        state.session[side] = session;
    }

    function _clearPending(GameView storage state) internal {
        delete state.pending;
        delete state.pendingHandle;
        delete state.pendingSeed;
        delete state.pendingItem;
        delete state.pendingToSpeaker;
        delete state.pendingDepositsOk;
    }

    function _publish(uint256 gameId, GameView storage state, Pending kind, euint8 outcome) internal {
        if (kind == Pending.PLAY || kind == Pending.ENTITY) {
            FHE.makePubliclyDecryptable(outcome);
            state.pendingHandle = euint8.unwrap(outcome);
        }
        euint64 seed = _newSeed();
        FHE.makePubliclyDecryptable(seed);
        state.pending = kind;
        state.pendingSeed = euint64.unwrap(seed);
        emit OutcomePending(gameId, state.activeSide, state.pendingHandle);
    }

    function _newSeed() internal virtual returns (euint64) {
        return FHE.randEuint64();
    }

    function _acceptStart(uint256, Game storage, bytes calldata) internal virtual returns (bool) {
        return true;
    }

    // solhint-disable no-empty-blocks
    function _checkTurn(GameView storage) internal view virtual {
        // Only timed games restrict how long the active session may act.
    }

    function _afterAction(uint256, Game storage) internal virtual {
        // Timed games refresh their deadline here.
    }

    function _afterResolve(uint256, Game storage) internal virtual {
        // Games with an entity may commit its next action here.
    }

    // solhint-enable no-empty-blocks

    function _playOutcome(Game storage game, bool toSpeaker) internal returns (euint8) {
        GameView storage state = game.state;
        Tape storage tape = game.tapes[state.head];
        uint8 decision = (toSpeaker ? SPEAKER : HEADPHONES) << 2;
        if (!(state.amplified && toSpeaker)) {
            return FHE.add(FHE.asEuint8(tape.contaminated), decision);
        }

        if ((state.overwriteUsed & _bit(state.head)) == 0) {
            return FHE.select(tape.contaminated, FHE.asEuint8(decision | 3), FHE.asEuint8(decision));
        }

        // An overwritten position is always contaminated. Only actual changes prevent doubling.
        return FHE.select(tape.overwritten, FHE.asEuint8(decision | 1), FHE.asEuint8(decision | 3));
    }
}
