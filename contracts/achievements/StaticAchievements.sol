// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IStaticLeaderboard} from "../interfaces/IStaticLeaderboard.sol";
import {StaticLeaderboard} from "../leaderboard/StaticLeaderboard.sol";
import {StaticRouletteGame} from "../StaticRouletteGame.sol";
import {StaticRouletteRules} from "../StaticRouletteRules.sol";
import {AchievementMetadata} from "./AchievementMetadata.sol";

/// @title Static Achievements
/// @author Static Roulette contributors
/// @notice Permanently bound cassettes claimed from public Static Roulette results.
contract StaticAchievements is ERC721 {
    enum Kind {
        STATS,
        GAME
    }

    struct Achievement {
        uint8 id;
        string key;
        string title;
        string rarity;
        Kind kind;
    }

    struct OwnedAchievement {
        uint8 id;
        uint64 claimedAt;
        uint256 tokenId;
    }

    struct Token {
        uint8 id;
        uint64 claimedAt;
    }

    uint8 private constant FIRST_LISTEN = 1;
    uint8 private constant BANISHED = 2;
    uint8 private constant BY_A_THREAD = 3;
    uint8 private constant STATIC_STORM = 4;
    uint8 private constant LONG_NIGHT = 5;
    uint8 private constant STEADY_HAND = 6;
    uint8 private constant UNTOUCHABLE = 7;
    uint8 private constant OPEN_LINE = 8;
    uint8 private constant HIGH_WIRE = 9;
    uint8 private constant SIGNAL_STRENGTH = 10;
    uint8 private constant REGULAR = 11;
    uint8 private constant CATALOG_SIZE = REGULAR;
    uint8 private constant TOP_ARENA_TIER = 3;
    bytes4 private constant ERC5192_INTERFACE_ID = 0xb45a3c0e;

    /// @notice Source of public lifetime stats.
    IStaticLeaderboard public immutable LEADERBOARD;
    /// @notice Allowlisted PvE game.
    address public immutable PVE;
    /// @notice Allowlisted Arena game.
    address public immutable ARENA;

    uint256 private _lastTokenId;
    mapping(address owner => mapping(uint8 id => uint256 tokenId)) private _ownedTokens;
    mapping(uint256 tokenId => Token token) private _tokens;
    mapping(address game => mapping(uint256 gameId => mapping(uint8 id => bool used))) private _usedGames;

    error InvalidGameSources();
    error InvalidAchievement();
    error WrongClaimKind();
    error AlreadyClaimed();
    error GameAlreadyUsed();
    error NotEligible();
    error Soulbound();

    /// @notice A token was minted with transfers permanently disabled.
    /// @param tokenId The newly locked token.
    event Locked(uint256 tokenId);

    /// @notice Configure the immutable public sources for claims.
    /// @param board The deployed v2 leaderboard.
    /// @param pveGame The leaderboard's PvE writer.
    /// @param arenaGame The leaderboard's Arena writer.
    constructor(StaticLeaderboard board, address pveGame, address arenaGame) ERC721("Static Achievements", "STATIC") {
        if (pveGame == address(0) || arenaGame == address(0) || pveGame == arenaGame) revert InvalidGameSources();
        if (board.pveWriter() != pveGame || board.pvpWriter() != arenaGame) revert InvalidGameSources();
        LEADERBOARD = board;
        PVE = pveGame;
        ARENA = arenaGame;
    }

    /// @notice Claim an achievement based on the caller's leaderboard stats.
    /// @param id The achievement ID.
    /// @return tokenId The minted token.
    function claim(uint8 id) external returns (uint256 tokenId) {
        if (_kind(id) != Kind.STATS) revert WrongClaimKind();
        if (_ownedTokens[msg.sender][id] != 0) revert AlreadyClaimed();
        if (!_meetsStats(msg.sender, id)) revert NotEligible();
        return _issue(id);
    }

    /// @notice Claim an achievement with an unused finished game.
    /// @param id The achievement ID.
    /// @param game The allowlisted game contract.
    /// @param gameId The finished game's ID.
    /// @return tokenId The minted token.
    function claim(uint8 id, address game, uint256 gameId) external returns (uint256 tokenId) {
        if (_kind(id) != Kind.GAME) revert WrongClaimKind();
        if (_ownedTokens[msg.sender][id] != 0) revert AlreadyClaimed();
        if (_usedGames[game][gameId][id]) revert GameAlreadyUsed();
        if (!_meetsGame(msg.sender, id, game, gameId)) revert NotEligible();
        _usedGames[game][gameId][id] = true;
        return _issue(id);
    }

    /// @notice List all achievement definitions in ID order.
    /// @return achievements The collection catalog.
    function catalog() external pure returns (Achievement[] memory achievements) {
        achievements = new Achievement[](CATALOG_SIZE);
        for (uint8 id = 1; id <= CATALOG_SIZE; ++id) achievements[id - 1] = _definition(id);
    }

    /// @notice List the owner's claimed achievements in ID order.
    /// @param owner The main wallet.
    /// @return achievements The owned achievement IDs, token IDs and Unix claim times.
    function ownedBy(address owner) external view returns (OwnedAchievement[] memory achievements) {
        if (owner == address(0)) return new OwnedAchievement[](0);
        achievements = new OwnedAchievement[](balanceOf(owner));
        uint256 index;
        for (uint8 id = 1; id <= CATALOG_SIZE; ++id) {
            uint256 tokenId = _ownedTokens[owner][id];
            if (tokenId == 0) continue;
            achievements[index++] = OwnedAchievement(id, _tokens[tokenId].claimedAt, tokenId);
        }
    }

    /// @notice Check whether the owner can currently claim an achievement.
    /// @param owner The main wallet.
    /// @param id The achievement ID.
    /// @param game An allowlisted game contract, or zero for a stats claim.
    /// @param gameId A finished game ID, or zero for a stats claim.
    /// @return eligible Whether the claim would pass eligibility and uniqueness checks.
    function isClaimable(address owner, uint8 id, address game, uint256 gameId) external view returns (bool eligible) {
        if (owner == address(0) || id == 0 || id > CATALOG_SIZE || _ownedTokens[owner][id] != 0) return false;
        if (_kind(id) == Kind.STATS) return game == address(0) && gameId == 0 && _meetsStats(owner, id);
        return !_usedGames[game][gameId][id] && _meetsGame(owner, id, game, gameId);
    }

    /// @notice Report the permanent lock on an existing token as specified by ERC-5192.
    /// @param tokenId The token to query.
    /// @return Whether the token is locked.
    function locked(uint256 tokenId) external view returns (bool) {
        _requireOwned(tokenId);
        return true;
    }

    /// @inheritdoc ERC721
    function supportsInterface(bytes4 interfaceId) public view override returns (bool) {
        return interfaceId == ERC5192_INTERFACE_ID || super.supportsInterface(interfaceId);
    }

    /// @inheritdoc ERC721
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        Token memory token = _tokens[tokenId];
        Achievement memory achievement = _definition(token.id);
        return AchievementMetadata.uri(achievement.title, achievement.rarity, token.claimedAt);
    }

    function _issue(uint8 id) private returns (uint256 tokenId) {
        tokenId = ++_lastTokenId;
        // Reserve the claim before the receiver callback in _safeMint.
        _ownedTokens[msg.sender][id] = tokenId;
        _tokens[tokenId] = Token(id, uint64(block.timestamp));
        _safeMint(msg.sender, tokenId);
        emit Locked(tokenId);
    }

    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        if (_ownerOf(tokenId) != address(0)) revert Soulbound();
        return super._update(to, tokenId, auth);
    }

    function _meetsStats(address owner, uint8 id) private view returns (bool) {
        IStaticLeaderboard.Stats memory stats = LEADERBOARD.stats(owner);
        if (id == BANISHED) return stats.pveWins >= 1;
        if (id == STEADY_HAND) return stats.bestStreak >= 3;
        if (id == UNTOUCHABLE) return stats.bestStreak >= 5;
        if (id == OPEN_LINE) return stats.pvpWins >= 1;
        if (id == SIGNAL_STRENGTH) return stats.rating >= 1300;
        return stats.games >= 10;
    }

    function _meetsGame(address owner, uint8 id, address game, uint256 gameId) private view returns (bool) {
        if (game != PVE && game != ARENA) return false;
        if (id == HIGH_WIRE && game != ARENA) return false;
        StaticRouletteRules.GameView memory state = StaticRouletteGame(game).getGame(gameId);
        if (state.status != StaticRouletteRules.Status.FINISHED) return false;
        if (id == FIRST_LISTEN) return owner == state.owner[0] || owner == state.owner[1];
        if (owner != state.owner[state.winner]) return false;
        if (id == BY_A_THREAD) return state.sanity[state.winner] == 1;
        if (id == STATIC_STORM) return state.overloaded;
        if (id == LONG_NIGHT) return state.roundNumber >= 4;
        return state.tier == TOP_ARENA_TIER;
    }

    function _kind(uint8 id) private pure returns (Kind) {
        if (id == 0 || id > CATALOG_SIZE) revert InvalidAchievement();
        if (id == FIRST_LISTEN || (id >= BY_A_THREAD && id <= LONG_NIGHT) || id == HIGH_WIRE) return Kind.GAME;
        return Kind.STATS;
    }

    // solhint-disable-next-line code-complexity
    function _definition(uint8 id) private pure returns (Achievement memory) {
        Kind kind = _kind(id);
        if (id == FIRST_LISTEN) return Achievement(id, "first_listen", "First Listen", "Common", kind);
        if (id == BANISHED) return Achievement(id, "banished", "Banished", "Common", kind);
        if (id == BY_A_THREAD) return Achievement(id, "by_a_thread", "By a Thread", "Rare", kind);
        if (id == STATIC_STORM) return Achievement(id, "static_storm", "Static Storm", "Uncommon", kind);
        if (id == LONG_NIGHT) return Achievement(id, "long_night", "Long Night", "Rare", kind);
        if (id == STEADY_HAND) return Achievement(id, "steady_hand", "Steady Hand", "Uncommon", kind);
        if (id == UNTOUCHABLE) return Achievement(id, "untouchable", "Untouchable", "Epic", kind);
        if (id == OPEN_LINE) return Achievement(id, "open_line", "Open Line", "Common", kind);
        if (id == HIGH_WIRE) return Achievement(id, "high_wire", "High Wire", "Epic", kind);
        if (id == SIGNAL_STRENGTH) return Achievement(id, "signal_strength", "Signal Strength", "Rare", kind);
        return Achievement(id, "regular", "Regular", "Uncommon", kind);
    }
}
