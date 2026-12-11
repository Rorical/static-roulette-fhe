// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Mock leaderboard for game tests
/// @author Static Roulette contributors
/// @notice Counts calls from the game contracts by main wallet.
contract MockGameLeaderboard {
    /// @notice Count of recorded wins by main wallet.
    mapping(address owner => uint256 count) public wins;
    /// @notice Count of recorded losses by main wallet.
    mapping(address owner => uint256 count) public losses;

    /// @notice Record a PvE result.
    /// @param player The main wallet.
    /// @param won Whether the player won.
    function recordPve(address player, bool won) external {
        if (won) ++wins[player];
        else ++losses[player];
    }

    /// @notice Record a PvP result.
    /// @param winner The winner main wallet.
    /// @param loser The loser main wallet.
    function recordPvp(address winner, address loser) external {
        ++wins[winner];
        ++losses[loser];
    }
}
