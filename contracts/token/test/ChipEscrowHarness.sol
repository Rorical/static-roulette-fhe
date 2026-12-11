// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaEthereumConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC7984} from "../../interfaces/IERC7984.sol";

/// @title CHIP escrow test harness
/// @author Static Roulette contributors
/// @notice Exercises game-style transfers across the token's FHE access boundary.
contract ChipEscrowHarness is ZamaEthereumConfig {
    /// @notice Forward only the amount that the token actually pulled.
    /// @param chips Token to exercise via the game-facing interface.
    /// @param recipient Payout recipient.
    /// @param amount Requested stake in base units.
    function escrowAndPay(IERC7984 chips, address recipient, uint64 amount) external {
        euint64 stake = FHE.asEuint64(amount);
        FHE.allowTransient(stake, address(chips));
        euint64 transferred = chips.confidentialTransferFrom(msg.sender, address(this), stake);

        // Payout uses the actual deposit, including an encrypted zero after a failed pull.
        FHE.allowTransient(transferred, address(chips));
        chips.confidentialTransfer(recipient, transferred);
    }
}
