// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {IERC7984} from "./interfaces/IERC7984.sol";
import {StaticLeaderboard} from "./leaderboard/StaticLeaderboard.sol";

/// @title Static Roulette escrow
/// @author Static Roulette contributors
/// @notice Holds deposits and pays out CHIP to the main wallets.
abstract contract StaticRouletteEscrow {
    IERC7984 internal immutable CHIPS;
    StaticLeaderboard internal immutable LEADERBOARD;

    error InvalidLeaderboardWriter();

    struct Escrow {
        euint64[2] stakes;
        euint64 payout;
    }

    mapping(uint256 gameId => Escrow escrow) internal _escrows;

    /// @notice Set the CHIP token and leaderboard for the game.
    /// @param chipsAddress The CHIP token.
    /// @param leaderboardAddress The authorized leaderboard.
    constructor(address chipsAddress, address leaderboardAddress) {
        CHIPS = IERC7984(chipsAddress);
        LEADERBOARD = StaticLeaderboard(leaderboardAddress);
    }

    /// @notice Return the CHIP token address.
    /// @return The immutable token address.
    function chips() external view returns (address) {
        return address(CHIPS);
    }

    /// @notice Return the leaderboard address.
    /// @return The immutable leaderboard address.
    function leaderboard() external view returns (address) {
        return address(LEADERBOARD);
    }

    /// @notice Read ciphertext handles for the actual deposits and paid winnings.
    /// @param gameId The game to read.
    /// @return stakes Deposit handles, each decryptable by the corresponding main wallet.
    /// @return payout The paid winnings handle, or zero before any payout.
    function stakeHandles(uint256 gameId) external view returns (bytes32[2] memory stakes, bytes32 payout) {
        Escrow storage escrow = _escrows[gameId];
        stakes = [euint64.unwrap(escrow.stakes[0]), euint64.unwrap(escrow.stakes[1])];
        payout = euint64.unwrap(escrow.payout);
    }

    function _deposit(uint256 gameId, uint8 side, address owner, euint64 amount) internal returns (euint64 actual) {
        FHE.allowTransient(amount, address(CHIPS));
        actual = CHIPS.confidentialTransferFrom(owner, address(this), amount);
        FHE.allow(actual, owner);
        _escrows[gameId].stakes[side] = FHE.allowThis(actual);
    }

    function _sendChips(address recipient, euint64 amount) internal returns (euint64 actual) {
        FHE.allowTransient(amount, address(CHIPS));
        actual = CHIPS.confidentialTransfer(recipient, amount);
        FHE.allow(actual, recipient);
    }

    function _payWinner(uint256 gameId, address winner, euint64 amount) internal {
        _escrows[gameId].payout = FHE.allowThis(_sendChips(winner, amount));
    }
}
