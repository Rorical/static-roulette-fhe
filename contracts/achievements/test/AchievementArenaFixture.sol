// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteArena} from "../../StaticRouletteArena.sol";

/// @title Achievement Arena fixture
/// @author Static Roulette contributors
/// @notice Fixes public rolls so tests can reach round four through actual Arena turns.
contract AchievementArenaFixture is StaticRouletteArena {
    uint64 private _seed;

    constructor(address chips, address leaderboard) StaticRouletteArena(chips, leaderboard) {}

    /// @notice Choose the seed for subsequent mock commitments.
    /// @param seed Seed precomputed for the desired public roll bounds.
    function setSeed(uint64 seed) external {
        _seed = seed;
    }

    function _newSeed() internal override returns (euint64) {
        return FHE.asEuint64(_seed);
    }
}
