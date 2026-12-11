// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {IStaticLeaderboard} from "../../interfaces/IStaticLeaderboard.sol";

/// @title Leaderboard writer test harness
/// @author Static Roulette contributors
/// @notice Exercises each writer role through a contract address.
contract LeaderboardWriterHarness {
    IStaticLeaderboard private immutable LEADERBOARD;

    constructor(IStaticLeaderboard leaderboard) {
        LEADERBOARD = leaderboard;
    }

    /// @notice Forward a PvE result through this writer.
    /// @param player Player's main wallet.
    /// @param won Whether the player won.
    function recordPve(address player, bool won) external {
        LEADERBOARD.recordPve(player, won);
    }

    /// @notice Forward a PvP result through this writer.
    /// @param winner Winner's main wallet.
    /// @param loser Loser's main wallet.
    function recordPvp(address winner, address loser) external {
        LEADERBOARD.recordPvp(winner, loser);
    }
}
