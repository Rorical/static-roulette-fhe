// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteArena} from "../StaticRouletteArena.sol";

/// @title Arena first-deal fixture
/// @author Static Roulette contributors
/// @notice Allows deterministic public rolls while using the production deposit and tape flows.
contract StaticRouletteArenaHarness is StaticRouletteArena {
    uint64 private immutable FIXTURE_SEED;

    constructor(
        address chipsAddress,
        address leaderboardAddress,
        uint64 seed
    ) StaticRouletteArena(chipsAddress, leaderboardAddress) {
        FIXTURE_SEED = seed;
    }

    function _newSeed() internal override returns (euint64) {
        if (_gameCount == 1 && _games[1].state.roundNumber == 0) return FHE.asEuint64(FIXTURE_SEED);
        return super._newSeed();
    }
}
