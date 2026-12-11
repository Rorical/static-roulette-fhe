// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint8} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaEthereumConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @title Static Roulette duel rules
/// @author Static Roulette contributors
/// @notice Tracks both desks and applies the tape, item and sanity rules.
abstract contract StaticRouletteRules is ZamaEthereumConfig {
    enum Item {
        OSCILLOSCOPE,
        MONITOR_LOG,
        DEGAUSSER,
        OVERWRITE_HEAD,
        JAMMER,
        GRAPPLE_HOOK,
        AMP_KNOB,
        EARPLUGS
    }

    enum Status {
        NONE,
        PLAYING,
        FINISHED,
        ABANDONED,
        WAITING,
        CANCELLED
    }
    enum Pending {
        NONE,
        PLAY,
        ENTITY,
        START,
        ITEM
    }

    struct GameView {
        address[2] owner;
        address[2] session;
        Status status;
        uint8 winner;
        uint8 activeSide;
        uint32 roundNumber;
        bool overloaded;
        bool amplified;
        uint8[2] sanity;
        bool[2] jammed;
        Item[][2] items;
        uint8 tapeCount;
        uint8 contaminatedCount;
        uint8 head;
        uint8[2] knownMask;
        uint8 overwriteUsed;
        Pending pending;
        bytes32 pendingHandle;
        bool pendingToSpeaker;
        bytes32 pendingSeed;
        Item pendingItem;
        bytes32 pendingDepositsOk;
        uint8 tier;
        uint64 deadline;
        bool privateGame;
    }

    struct Tape {
        ebool contaminated;
        ebool overwritten;
    }

    struct Game {
        GameView state;
        Tape[8] tapes;
    }

    struct Rolls {
        uint64 seed;
        uint256 counter;
    }

    uint8 internal constant NO_WINNER = 2;
    uint8 internal constant MAX_SANITY = 5;
    uint8 internal constant OVERLOAD_SANITY = 2;
    uint8 internal constant ITEM_SLOTS = 6;
    uint8 internal constant SPEAKER = 8;
    uint8 internal constant HEADPHONES = 9;

    /// @notice An owner opened a game.
    /// @param gameId The new game.
    /// @param owner The main wallet opening the game.
    /// @param session The key authorized for seat zero.
    event GameCreated(uint256 indexed gameId, address indexed owner, address session);
    /// @notice A duel's first side was settled and its first round dealt.
    /// @param gameId The game affected.
    /// @param player The human player.
    /// @param firstSide The side that acts first.
    event GameStarted(uint256 indexed gameId, address indexed player, uint8 firstSide);
    /// @notice A fresh queue was dealt.
    /// @param gameId The game affected.
    /// @param round The new round number.
    /// @param tapeCount The initial queue size.
    /// @param contaminatedCount The announced number of contaminated tapes.
    event RoundStarted(uint256 indexed gameId, uint32 round, uint8 tapeCount, uint8 contaminatedCount);
    /// @notice An item was added to a desk.
    /// @param gameId The game affected.
    /// @param side The receiving side.
    /// @param item The item added.
    event ItemDrawn(uint256 indexed gameId, uint8 side, Item item);
    /// @notice The active side consumed an item.
    /// @param gameId The game affected.
    /// @param side The acting side.
    /// @param item The item consumed.
    event ItemUsed(uint256 indexed gameId, uint8 side, Item item);
    /// @notice A grapple hook removed an item.
    /// @param gameId The game affected.
    /// @param side The side that lost the item.
    /// @param item The item removed.
    event ItemDestroyed(uint256 indexed gameId, uint8 side, Item item);
    /// @notice A side read one or more tape positions.
    /// @param gameId The game affected.
    /// @param side The side that learned the tape kinds.
    /// @param positionsMask The positions read or made known by overwrite.
    event TapesLearned(uint256 indexed gameId, uint8 side, uint8 positionsMask);
    /// @notice A degausser removed the head tape.
    /// @param gameId The game affected.
    /// @param position The tape position in the current round.
    /// @param handle The publicly decryptable tape kind.
    event TapeEjected(uint256 indexed gameId, uint8 position, bytes32 handle);
    /// @notice An action is awaiting a KMS proof.
    /// @param gameId The game affected.
    /// @param side The acting side.
    /// @param handle The publicly decryptable action byte.
    event OutcomePending(uint256 indexed gameId, uint8 side, bytes32 handle);
    /// @notice A pending seed was verified and can be used to reproduce the public rolls.
    /// @param gameId The game affected.
    /// @param kind The action settled.
    /// @param seed The verified seed.
    event SeedRevealed(uint256 indexed gameId, Pending kind, uint64 seed);
    /// @notice A tape was played.
    /// @param gameId The game affected.
    /// @param side The acting side.
    /// @param toSpeaker Whether the opponent was targeted.
    /// @param contaminated Whether the tape was contaminated.
    /// @param doubled Whether the play dealt double damage.
    event TapePlayed(uint256 indexed gameId, uint8 side, bool toSpeaker, bool contaminated, bool doubled);
    /// @notice Damage or healing changed a side’s sanity.
    /// @param gameId The game affected.
    /// @param side The affected side.
    /// @param sanity The new sanity.
    event SanityChanged(uint256 indexed gameId, uint8 side, uint8 sanity);
    /// @notice A side reached the overload threshold.
    /// @param gameId The game affected.
    event Overloaded(uint256 indexed gameId);
    /// @notice A surviving play passed the turn.
    /// @param gameId The game affected.
    /// @param activeSide The new active side.
    event TurnPassed(uint256 indexed gameId, uint8 activeSide);
    /// @notice A side won the game.
    /// @param gameId The game affected.
    /// @param winner The surviving side.
    event GameFinished(uint256 indexed gameId, uint8 winner);

    error ItemUnavailable();

    function _startRound(uint256 gameId, Game storage game, Rolls memory rolls) internal {
        uint8 count = 3 + _roll(gameId, rolls, 6);
        _loadRound(gameId, game, count, rolls);
    }

    function _loadRound(uint256 gameId, Game storage game, uint8 count, Rolls memory rolls) internal {
        GameView storage state = game.state;
        uint8 minimum = state.overloaded ? (count + 1) / 2 : 1;
        uint8 contaminatedCount = minimum + _roll(gameId, rolls, count - minimum);
        state.roundNumber++;
        state.tapeCount = count;
        state.contaminatedCount = contaminatedCount;
        state.head = 0;
        delete state.knownMask;
        state.overwriteUsed = 0;
        emit RoundStarted(gameId, state.roundNumber, count, contaminatedCount);

        // Draw exactly the announced count without replacement. The order is approximately
        // uniform because some public moduli do not divide the 16-bit sample space.
        euint8 remaining = FHE.asEuint8(contaminatedCount);
        for (uint8 position; position < count; ++position) {
            uint8 tapesLeft = count - position;
            ebool contaminated;
            if (tapesLeft == 1) {
                contaminated = FHE.eq(remaining, 1);
            } else {
                contaminated = FHE.lt(FHE.asEuint8(FHE.rem(FHE.randEuint16(), uint16(tapesLeft))), remaining);
                remaining = FHE.sub(remaining, FHE.asEuint8(contaminated));
            }
            game.tapes[position] = Tape(FHE.allowThis(contaminated), ebool.wrap(bytes32(0)));
        }

        uint8 draws = state.roundNumber == 1 ? 2 : 2 + _roll(gameId, rolls, 2);
        for (uint8 side; side < 2; ++side) {
            for (uint8 draw; draw < draws; ++draw) _drawItem(gameId, game, side, rolls);
        }
    }

    function _roll(uint256 gameId, Rolls memory rolls, uint8 upperBound) internal pure returns (uint8) {
        return uint8(uint256(keccak256(abi.encode(rolls.seed, gameId, rolls.counter++))) % upperBound);
    }

    function _drawItem(uint256 gameId, Game storage game, uint8 side, Rolls memory rolls) private {
        GameView storage state = game.state;
        if (state.items[side].length == ITEM_SLOTS) return;
        Item item = Item(_roll(gameId, rolls, state.overloaded ? 7 : 8));
        state.items[side].push(item);
        emit ItemDrawn(gameId, side, item);
    }

    function _itemIndex(GameView storage state, Item item) internal view returns (uint256) {
        uint8 side = state.activeSide;
        uint8 opponent = 1 - side;
        if (state.jammed[side]) return ITEM_SLOTS;
        if (item == Item.JAMMER && state.jammed[opponent]) return ITEM_SLOTS;
        if (item == Item.AMP_KNOB && state.amplified) return ITEM_SLOTS;
        if (item == Item.EARPLUGS && (state.overloaded || state.sanity[side] == MAX_SANITY)) return ITEM_SLOTS;

        Item[] storage items = state.items[side];
        for (uint256 index; index < items.length; ++index) {
            if (items[index] != item) continue;
            if (item == Item.GRAPPLE_HOOK && _grappleTargets(state.items[opponent]) == 0) return ITEM_SLOTS;
            return index;
        }
        return ITEM_SLOTS;
    }

    function _grappleTargets(Item[] storage items) private view returns (uint8 count) {
        for (uint256 index; index < items.length; ++index) {
            if (items[index] != Item.GRAPPLE_HOOK) ++count;
        }
    }

    function _removeItem(Item[] storage items, uint256 index) private {
        for (; index + 1 < items.length; ++index) items[index] = items[index + 1];
        items.pop();
    }

    function _randomItem(Item item) internal pure returns (bool) {
        return item == Item.GRAPPLE_HOOK || item == Item.MONITOR_LOG || item == Item.DEGAUSSER;
    }

    function _useItem(uint256 gameId, Game storage game, Item item, uint256 index, Rolls memory rolls) internal {
        if (index == ITEM_SLOTS) revert ItemUnavailable();
        GameView storage state = game.state;
        uint8 side = state.activeSide;
        uint8 opponent = 1 - side;
        _removeItem(state.items[side], index);
        emit ItemUsed(gameId, side, item);

        if (item == Item.OSCILLOSCOPE) {
            _learn(game, side, state.head);
            emit TapesLearned(gameId, side, _bit(state.head));
        } else if (item == Item.MONITOR_LOG) {
            _readMonitor(gameId, game, side, rolls);
        } else if (item == Item.DEGAUSSER) {
            uint8 position = state.head++;
            ebool tape = game.tapes[position].contaminated;
            FHE.makePubliclyDecryptable(tape);
            emit TapeEjected(gameId, position, ebool.unwrap(tape));
            _drawItem(gameId, game, side, rolls);
            _reloadIfEmpty(gameId, game, rolls);
        } else if (item == Item.OVERWRITE_HEAD) {
            _overwrite(gameId, game, side);
        } else if (item == Item.JAMMER) {
            state.jammed[opponent] = true;
        } else if (item == Item.GRAPPLE_HOOK) {
            _grapple(gameId, game, opponent, rolls);
        } else if (item == Item.AMP_KNOB) {
            state.amplified = true;
        } else {
            emit SanityChanged(gameId, side, ++state.sanity[side]);
        }
    }

    function _learn(Game storage game, uint8 side, uint8 position) private {
        GameView storage state = game.state;
        state.knownMask[side] |= _bit(position);
        if (state.session[side] != address(0)) FHE.allow(game.tapes[position].contaminated, state.session[side]);
    }

    /// @dev Read positions are public onchain, unlike the closed monitor in the original duel.
    function _readMonitor(uint256 gameId, Game storage game, uint8 side, Rolls memory rolls) private {
        GameView storage state = game.state;
        uint8[8] memory unread;
        uint8 count;
        for (uint8 position = state.head + 1; position < state.tapeCount; ++position) {
            if ((state.knownMask[side] & _bit(position)) == 0) unread[count++] = position;
        }
        if (count == 0) {
            _drawItem(gameId, game, side, rolls);
            return;
        }

        uint8 mask;
        for (uint8 read; read < 2 && count != 0; ++read) {
            uint8 index = _roll(gameId, rolls, count);
            uint8 position = unread[index];
            unread[index] = unread[--count];
            _learn(game, side, position);
            mask |= _bit(position);
        }
        emit TapesLearned(gameId, side, mask);
    }

    function _overwrite(uint256 gameId, Game storage game, uint8 side) private {
        GameView storage state = game.state;
        uint8 mask = _bit(state.head);
        Tape storage tape = game.tapes[state.head];

        // The original change survives repeat uses. A repeat cannot change a tape
        // and must not grant access to the earlier result.
        if ((state.overwriteUsed & mask) == 0) {
            tape.overwritten = FHE.allowThis(FHE.not(tape.contaminated));
            tape.contaminated = FHE.allowThis(FHE.asEbool(true));
            state.overwriteUsed |= mask;
            if (state.session[side] != address(0)) FHE.allow(tape.overwritten, state.session[side]);
        }
        for (uint8 learner; learner < 2; ++learner) {
            state.knownMask[learner] |= mask;
            emit TapesLearned(gameId, learner, mask);
        }
    }

    function _grapple(uint256 gameId, Game storage game, uint8 opponent, Rolls memory rolls) private {
        Item[] storage items = game.state.items[opponent];
        uint8 target = _roll(gameId, rolls, _grappleTargets(items));
        for (uint256 index; index < items.length; ++index) {
            Item item = items[index];
            if (item == Item.GRAPPLE_HOOK) continue;
            if (target == 0) {
                // Each copy weights the roll, but Duel.erase removes the first matching copy.
                uint256 first;
                while (items[first] != item) ++first;
                _removeItem(items, first);
                emit ItemDestroyed(gameId, opponent, item);
                return;
            }
            --target;
        }
    }

    function _applyPlay(
        uint256 gameId,
        Game storage game,
        bool toSpeaker,
        bool contaminated,
        bool doubled,
        Rolls memory rolls
    ) internal {
        GameView storage state = game.state;
        uint8 side = state.activeSide;
        ++state.head;
        emit TapePlayed(gameId, side, toSpeaker, contaminated, doubled);
        if (contaminated) {
            _hurt(gameId, state, toSpeaker ? 1 - side : side, doubled ? 2 : 1);
            if (doubled && state.winner == NO_WINNER) _hurt(gameId, state, side, 1);
        }
        if (state.winner != NO_WINNER) return;
        if (toSpeaker || contaminated) {
            state.jammed[side] = false;
            state.amplified = false;
            state.activeSide = 1 - side;
            emit TurnPassed(gameId, state.activeSide);
        }
        _reloadIfEmpty(gameId, game, rolls);
    }

    function _hurt(uint256 gameId, GameView storage state, uint8 side, uint8 damage) private {
        uint8 sanity = state.sanity[side] > damage ? state.sanity[side] - damage : 0;
        state.sanity[side] = sanity;
        emit SanityChanged(gameId, side, sanity);
        if (sanity <= OVERLOAD_SANITY && !state.overloaded) {
            state.overloaded = true;
            emit Overloaded(gameId);
        }
        if (sanity == 0) _finishGame(gameId, state, 1 - side);
    }

    function _finishGame(uint256 gameId, GameView storage state, uint8 winner) internal {
        state.winner = winner;
        state.status = Status.FINISHED;
        emit GameFinished(gameId, winner);
    }

    function _reloadIfEmpty(uint256 gameId, Game storage game, Rolls memory rolls) private {
        if (game.state.head == game.state.tapeCount) _startRound(gameId, game, rolls);
    }

    function _bit(uint8 position) internal pure returns (uint8) {
        return uint8(1) << position;
    }
}
