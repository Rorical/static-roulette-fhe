// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/// @title Static Roulette leaderboard interface
/// @author Static Roulette contributors
/// @notice Public results that exclude confidential stakes and payouts.
interface IStaticLeaderboard {
    struct Stats {
        uint256 games;
        uint256 wins;
        uint256 losses;
        uint256 pveWins;
        uint256 pvpWins;
        uint256 streak;
        uint256 bestStreak;
        uint256 rating;
    }

    /// @notice Record a duel against the entity without changing the player's Elo.
    /// @param player Main wallet.
    /// @param won Whether the player won.
    function recordPve(address player, bool won) external;

    /// @notice Record both sides of a PvP match and apply one shared Elo change.
    /// @param winner Winner's main wallet.
    /// @param loser Loser's main wallet.
    function recordPvp(address winner, address loser) external;

    /// @notice Players with no recorded games have the starting Elo of 1200.
    /// @param player Main wallet.
    function stats(address player) external view returns (Stats memory);

    /// @notice Count wallets with at least one recorded result.
    function playerCount() external view returns (uint256);

    /// @notice Return players in registration order, with at most 100 rows per page.
    /// @param offset Zero-based index of the first player.
    /// @param limit Maximum number of players to return.
    /// @return players Wallet addresses in the page.
    /// @return stats Statistics in the same order as the addresses.
    function page(uint256 offset, uint256 limit) external view returns (address[] memory players, Stats[] memory stats);
}
