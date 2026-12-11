// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {euint64, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";

/// @title Static Roulette ERC-7984 interface
/// @author Static Roulette contributors
/// @notice Confidential token operations used for stakes and payouts.
interface IERC7984 {
    /// @notice An unfunded account may return an uninitialized handle.
    /// @param account Balance holder.
    function confidentialBalanceOf(address account) external view returns (euint64);

    /// @notice Delegate transfers until the given timestamp, inclusive.
    /// @param operator Delegate to authorize.
    /// @param until Unix timestamp in seconds. Set to zero to revoke.
    function setOperator(address operator, uint48 until) external;

    /// @notice A holder can always operate on its own balance.
    /// @param holder Balance holder.
    /// @param operator Account whose approval is checked.
    function isOperator(address holder, address operator) external view returns (bool);

    /// @notice Spend from the caller's balance. Insufficient funds move encrypted zero.
    /// @param to Recipient.
    /// @param encryptedAmount External handle bound to the caller and token.
    /// @param inputProof Proof for the external handle.
    function confidentialTransfer(
        address to,
        externalEuint64 encryptedAmount,
        bytes calldata inputProof
    ) external returns (euint64);

    /// @notice Pay from the caller's balance using a handle the token can access.
    /// @param to Recipient.
    /// @param amount Amount to attempt, in base units.
    function confidentialTransfer(address to, euint64 amount) external returns (euint64);

    /// @notice Spend as an authorized operator. The return handle records what moved.
    /// @param from Balance holder.
    /// @param to Recipient.
    /// @param encryptedAmount External handle bound to the operator and token.
    /// @param inputProof Proof for the external handle.
    function confidentialTransferFrom(
        address from,
        address to,
        externalEuint64 encryptedAmount,
        bytes calldata inputProof
    ) external returns (euint64);

    /// @notice Pull a stake using a handle the token can access. The operator can use the result in this transaction.
    /// @param from Balance holder.
    /// @param to Recipient.
    /// @param amount Amount to attempt, in base units.
    function confidentialTransferFrom(address from, address to, euint64 amount) external returns (euint64);
}
