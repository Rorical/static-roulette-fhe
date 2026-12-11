// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaEthereumConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @title Mock CHIP token for game tests
/// @author Static Roulette contributors
/// @notice Models game-facing transfers, operator expiry and encrypted balance grants.
contract MockGameChips is ZamaEthereumConfig {
    /// @notice Mock encrypted balances.
    mapping(address account => euint64 balance) public confidentialBalanceOf;
    mapping(address owner => mapping(address operator => uint48 expiry)) private _operators;

    error UnauthorizedOperator();

    /// @notice Mint chips for a fixture.
    /// @param to Recipient.
    /// @param amount Amount in base units.
    function mint(address to, uint64 amount) external {
        _credit(to, FHE.asEuint64(amount));
    }

    /// @notice Approve a game to pull deposits.
    /// @param operator Approved address.
    /// @param until Approval expiry in seconds.
    function setOperator(address operator, uint48 until) external {
        _operators[msg.sender][operator] = until;
    }

    /// @notice Transfer the requested amount if available.
    /// @param to Recipient.
    /// @param amount Requested amount.
    /// @return Actual transferred amount.
    function confidentialTransfer(address to, euint64 amount) external returns (euint64) {
        return _transfer(msg.sender, to, amount);
    }

    /// @notice Pull the requested amount if approved and available.
    /// @param from Holder.
    /// @param to Recipient.
    /// @param amount Requested amount.
    /// @return Actual transferred amount.
    function confidentialTransferFrom(address from, address to, euint64 amount) external returns (euint64) {
        if (from != msg.sender && _operators[from][msg.sender] < block.timestamp) revert UnauthorizedOperator();
        return FHE.allowTransient(_transfer(from, to, amount), msg.sender);
    }

    function _transfer(address from, address to, euint64 amount) private returns (euint64 actual) {
        euint64 balance = confidentialBalanceOf[from];
        actual = FHE.select(FHE.ge(balance, amount), amount, FHE.asEuint64(0));
        confidentialBalanceOf[from] = FHE.allow(FHE.allowThis(FHE.sub(balance, actual)), from);
        _credit(to, actual);
        FHE.allow(actual, from);
        FHE.allow(actual, to);
    }

    function _credit(address to, euint64 amount) private {
        confidentialBalanceOf[to] = FHE.allow(FHE.allowThis(FHE.add(confidentialBalanceOf[to], amount)), to);
    }
}
