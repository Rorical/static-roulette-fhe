// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint8} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteGame} from "./StaticRouletteGame.sol";

/// @title Static Roulette entity
/// @author Static Roulette contributors
/// @notice Chooses entity actions from its known tapes and the encrypted mix of unknown tapes.
abstract contract StaticRouletteEntity is StaticRouletteGame {
    function _actEntity(uint256 gameId, Game storage game) internal {
        GameView storage state = game.state;
        uint32 round = state.roundNumber;
        // Immediate items shrink the inventory. Random items stop the batch at commitment.
        for (uint8 step; step < 8; ++step) {
            if (state.activeSide != 1 || state.winner != NO_WINNER || state.roundNumber != round) return;
            (Item item, uint256 index) = _publicItem(state);
            if (index != ITEM_SLOTS) {
                if (_randomItem(item)) {
                    state.pendingItem = item;
                    _publish(gameId, state, Pending.ITEM, euint8.wrap(0));
                    return;
                }
                _useItem(gameId, game, item, index, Rolls(0, 0));
                continue;
            }
            _publish(gameId, state, Pending.ENTITY, _entityOutcome(game));
            return;
        }
    }

    function _publicItem(GameView storage state) private view returns (Item, uint256) {
        bool knowsHead = (state.knownMask[1] & _bit(state.head)) != 0;
        Item[5] memory priority = [Item.EARPLUGS, Item.GRAPPLE_HOOK, Item.JAMMER, Item.MONITOR_LOG, Item.OSCILLOSCOPE];
        for (uint256 i; i < priority.length; ++i) {
            Item item = priority[i];
            if (item == Item.JAMMER && state.items[0].length < 2) continue;
            if (item == Item.OSCILLOSCOPE && knowsHead) continue;
            uint256 index = _itemIndex(state, item);
            if (index != ITEM_SLOTS) return (item, index);
        }
        if (!knowsHead && _itemIndex(state, Item.OVERWRITE_HEAD) == ITEM_SLOTS) {
            return (Item.DEGAUSSER, _itemIndex(state, Item.DEGAUSSER));
        }
        return (Item.EARPLUGS, ITEM_SLOTS);
    }

    function _entityOutcome(Game storage game) private returns (euint8 outcome) {
        GameView storage state = game.state;
        Tape storage head = game.tapes[state.head];
        (ebool isOne, ebool geHalf) = _contaminationEstimate(game);
        bool canOverwrite = _itemIndex(state, Item.OVERWRITE_HEAD) != ITEM_SLOTS;
        if ((state.knownMask[1] & _bit(state.head)) == 0 && _itemIndex(state, Item.DEGAUSSER) != ITEM_SLOTS) {
            // Degauss wins over every lower priority. The caller already handled the case without overwrite.
            return
                FHE.select(
                    isOne,
                    FHE.asEuint8(uint8(Item.DEGAUSSER) << 2),
                    FHE.asEuint8(uint8(Item.OVERWRITE_HEAD) << 2)
                );
        }

        outcome = FHE.select(geHalf, _playOutcome(game, true), _playOutcome(game, false));
        bool ampPays = state.sanity[0] <= 2 || state.sanity[1] > state.sanity[0];
        if (ampPays && _itemIndex(state, Item.AMP_KNOB) != ITEM_SLOTS) {
            ebool shouldAmp = isOne;
            if ((state.overwriteUsed & _bit(state.head)) != 0) {
                shouldAmp = FHE.and(isOne, FHE.not(head.overwritten));
            }
            outcome = FHE.select(shouldAmp, FHE.asEuint8(uint8(Item.AMP_KNOB) << 2), outcome);
        }
        if (canOverwrite) {
            outcome = FHE.select(isOne, outcome, FHE.asEuint8(uint8(Item.OVERWRITE_HEAD) << 2));
        }
    }

    function _contaminationEstimate(Game storage game) private returns (ebool isOne, ebool geHalf) {
        GameView storage state = game.state;
        uint8 known = state.knownMask[1];
        if ((known & _bit(state.head)) != 0) {
            ebool contaminated = game.tapes[state.head].contaminated;
            return (contaminated, contaminated);
        }

        uint8 unknown;
        euint8 count = FHE.asEuint8(0);
        for (uint8 position = state.head; position < state.tapeCount; ++position) {
            if ((known & _bit(position)) != 0) continue;
            count = FHE.add(count, FHE.asEuint8(game.tapes[position].contaminated));
            ++unknown;
        }
        return (FHE.eq(count, unknown), FHE.ge(count, (unknown + 1) / 2));
    }
}
