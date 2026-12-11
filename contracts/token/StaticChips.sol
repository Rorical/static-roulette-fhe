// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaEthereumConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {ERC7984} from "@openzeppelin/confidential-contracts/token/ERC7984/ERC7984.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title Static Chips
/// @author Static Roulette contributors
/// @notice Confidential stakes and winnings for Static Roulette.
contract StaticChips is ERC7984, ZamaEthereumConfig, Ownable {
    /// @notice Faucet grant in six-decimal base units.
    uint64 public constant FAUCET_AMOUNT = 1_000 * 10 ** 6;
    /// @notice Minimum elapsed time between claims by the same wallet.
    uint256 public constant FAUCET_COOLDOWN = 1 days;

    uint64 private _issued;
    /// @notice Bankroll recipient, or zero before the one-time house mint.
    address public houseRecipient;
    /// @notice Earliest eligible claim time, or zero before the first claim.
    mapping(address player => uint256 nextClaim) public nextFaucetAt;

    error FaucetCooldown(uint256 nextClaim);
    error HouseAlreadyFunded();
    error EmptyBankroll();
    error HouseRecipientHasNoCode(address recipient);

    constructor() ERC7984("Static Chips", "CHIP", "") Ownable(msg.sender) {}

    /// @notice Claim 1,000 CHIP once per 24 hours.
    function faucet() external {
        uint256 nextClaim = nextFaucetAt[msg.sender];
        if (block.timestamp < nextClaim) revert FaucetCooldown(nextClaim);

        nextFaucetAt[msg.sender] = block.timestamp + FAUCET_COOLDOWN;
        _issue(msg.sender, FAUCET_AMOUNT);
    }

    /// @notice Initialize the house bankroll once.
    /// @param to Deployed game contract that receives the bankroll.
    /// @param amount CHIP in six-decimal base units.
    function mint(address to, uint64 amount) external onlyOwner {
        if (houseRecipient != address(0)) revert HouseAlreadyFunded();
        if (amount == 0) revert EmptyBankroll();
        if (to.code.length == 0) revert HouseRecipientHasNoCode(to);
        houseRecipient = to;
        _issue(to, amount);
    }

    function _issue(address to, uint64 amount) private {
        // Mint amounts are public. Checked addition keeps a failed mint from consuming a faucet claim.
        _issued += amount;
        _mint(to, FHE.asEuint64(amount));
    }
}
