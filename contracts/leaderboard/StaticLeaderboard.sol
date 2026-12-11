// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IStaticLeaderboard} from "../interfaces/IStaticLeaderboard.sol";

/// @title Static Leaderboard
/// @author Static Roulette contributors
/// @notice Game contracts share one public record for each player's main wallet.
contract StaticLeaderboard is IStaticLeaderboard, Ownable {
    uint256 private constant INITIAL_RATING = 1200;
    uint256 private constant K_FACTOR = 32;
    uint256 private constant ELO_SCALE = 1000;
    uint256 private constant ELO_STEP = 25;
    uint256 private constant MAX_ELO_GAP = 800;

    /// @notice Maximum rows per request, so a page fits in a bounded RPC call.
    uint256 public constant MAX_PAGE_SIZE = 100;

    /// @notice Game contract permitted to record results against the entity.
    address public pveWriter;
    /// @notice Arena contract permitted to record results between players.
    address public pvpWriter;
    mapping(address player => Stats row) private _stats;
    address[] private _players;

    error UnauthorizedWriter(address writer);
    error WritersAlreadyConfigured();
    error InvalidWriters();
    error SamePlayer(address player);

    /// @notice Records the permanent result writers.
    /// @param pve Contract reporting duels against the entity.
    /// @param arena Contract reporting PvP matches.
    event WritersConfigured(address indexed pve, address indexed arena);

    modifier onlyWriter(address writer) {
        if (msg.sender != writer) revert UnauthorizedWriter(msg.sender);
        _;
    }

    constructor() Ownable(msg.sender) {}

    /// @notice Lock both writer roles before either game accepts deposits.
    /// @param pve Deployed contract reporting duels against the entity.
    /// @param arena Deployed contract reporting PvP matches.
    function configureWriters(address pve, address arena) external onlyOwner {
        if (pveWriter != address(0)) revert WritersAlreadyConfigured();
        if (pve == arena || pve.code.length == 0 || arena.code.length == 0) revert InvalidWriters();
        pveWriter = pve;
        pvpWriter = arena;
        emit WritersConfigured(pve, arena);
    }

    /// @inheritdoc IStaticLeaderboard
    function recordPve(address player, bool won) external onlyWriter(pveWriter) {
        Stats storage row = _register(player);
        if (won) ++row.pveWins;
        _recordResult(row, won);
    }

    /// @inheritdoc IStaticLeaderboard
    function recordPvp(address winner, address loser) external onlyWriter(pvpWriter) {
        if (winner == loser) revert SamePlayer(winner);

        Stats storage winnerRow = _register(winner);
        Stats storage loserRow = _register(loser);
        uint256 change = _eloChange(winnerRow.rating, loserRow.rating);

        // Cap the shared delta at the rating floor and storage ceiling to conserve points.
        uint256 headroom = type(uint256).max - winnerRow.rating;
        if (change > headroom) change = headroom;
        if (change > loserRow.rating) change = loserRow.rating;
        winnerRow.rating += change;
        loserRow.rating -= change;

        _recordResult(winnerRow, true);
        _recordResult(loserRow, false);
        ++winnerRow.pvpWins;
    }

    /// @inheritdoc IStaticLeaderboard
    function stats(address player) external view returns (Stats memory row) {
        row = _stats[player];
        if (row.games == 0) row.rating = INITIAL_RATING;
    }

    /// @inheritdoc IStaticLeaderboard
    function playerCount() external view returns (uint256) {
        return _players.length;
    }

    /// @inheritdoc IStaticLeaderboard
    function page(
        uint256 offset,
        uint256 limit
    ) external view returns (address[] memory players, Stats[] memory stats) {
        uint256 length = _players.length;
        if (offset >= length) return (new address[](0), new Stats[](0));

        if (limit > MAX_PAGE_SIZE) limit = MAX_PAGE_SIZE;
        uint256 remaining = length - offset;
        uint256 count = limit < remaining ? limit : remaining;
        players = new address[](count);
        stats = new Stats[](count);
        for (uint256 i; i < count; ++i) {
            address player = _players[offset + i];
            players[i] = player;
            stats[i] = _stats[player];
        }
    }

    function _register(address player) private returns (Stats storage row) {
        row = _stats[player];
        if (row.games == 0) {
            row.rating = INITIAL_RATING;
            _players.push(player);
        }
    }

    function _recordResult(Stats storage row, bool won) private {
        ++row.games;
        if (!won) {
            ++row.losses;
            row.streak = 0;
            return;
        }

        ++row.wins;
        ++row.streak;
        if (row.streak > row.bestStreak) row.bestStreak = row.streak;
    }

    function _eloChange(uint256 winnerRating, uint256 loserRating) private pure returns (uint256) {
        bool favoriteWon = winnerRating >= loserRating;
        // Carry the sign separately so even a rating above int256.max can be compared safely.
        uint256 gap = favoriteWon ? winnerRating - loserRating : loserRating - winnerRating;
        if (gap > MAX_ELO_GAP) gap = MAX_ELO_GAP;

        // Sample 1000 / (1 + 10 ** (-gap / 400)) at 25-point steps. Round table entries,
        // the lookup index, and the final K-factor change to nearest, with ties rounded up.
        uint16[33] memory favoriteScores = [
            uint16(500),
            536,
            571,
            606,
            640,
            673,
            703,
            733,
            760,
            785,
            808,
            830,
            849,
            867,
            882,
            896,
            909,
            920,
            930,
            939,
            947,
            954,
            960,
            965,
            969,
            973,
            977,
            980,
            983,
            985,
            987,
            989,
            990
        ];
        uint256 favoriteScore = favoriteScores[(gap + ELO_STEP / 2) / ELO_STEP];
        uint256 winnerScore = favoriteWon ? favoriteScore : ELO_SCALE - favoriteScore;

        return (K_FACTOR * (ELO_SCALE - winnerScore) + ELO_SCALE / 2) / ELO_SCALE;
    }
}
