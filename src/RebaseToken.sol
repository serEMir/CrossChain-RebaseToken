// SPDX-License-Identifier: SEE LICENSE IN LICENSE
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

/**
 * @title RebaseToken
 * @author SerEMir
 * @notice This is a cross-chain rebase token that incentivizes users to deposit into a vault
 * @notice The interest rate in this contract can only decrease
 * @notice Each user will have their own interest rate i.e the global interest rate at the time of their deposit
 */
contract RebaseToken is ERC20, Ownable, AccessControl {
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error RebaseToken__InterestCanOnlyDecrease(uint256 oldInterestRate, uint256 newInterestRate);

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    uint256 private s_interestRate = (5 * PRECISION_FACTOR) / 1e8;
    uint256 private constant PRECISION_FACTOR = 1e18;
    bytes32 private constant MINT_AND_BURN_ROLE = keccak256("MINT_AND_BURN_ROLE");
    mapping(address => uint256) private s_userInterestRate;
    mapping(address => uint256) private s_userLastUpdatedTimestamp;

    /*//////////////////////////////////////////////////////////////
                            EVENTS
    //////////////////////////////////////////////////////////////*/

    event InterestRateUpdated(uint256 newInterestRate);

    /*//////////////////////////////////////////////////////////////
                                FUNCTION
    //////////////////////////////////////////////////////////////*/

    constructor() ERC20("Rebase Token", "RBT") Ownable(msg.sender) {}

    /*//////////////////////////////////////////////////////////////
                           EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function grantMintAndBurnRole(address account) external onlyOwner {
        _grantRole(MINT_AND_BURN_ROLE, account);
    }

    /**
     * @notice Sets a new interest rate for the rebase token
     * @param newInterestRate The new interest rate to be set
     * @dev The interest rate can only decrease
     */
    function setInterestRate(uint256 newInterestRate) external onlyOwner {
        if (newInterestRate >= s_interestRate) {
            revert RebaseToken__InterestCanOnlyDecrease(s_interestRate, newInterestRate);
        }
        s_interestRate = newInterestRate;

        emit InterestRateUpdated(newInterestRate);
    }

    /**
     * @notice Gets the principal balance of the user (number of tokens minted) without any interest that has accrued
     * @param user The user to get the principal balance for
     * @return The principal balance of the user
     */
    function principalBalanceOf(address user) external view returns (uint256) {
        return super.balanceOf(user);
    }

    /**
     * @notice Mint the user tokens when they deposit into the vault
     * @param to The user to mint the tokens to
     * @param amount The amount of tokens to mint
     */
    function mint(address to, uint256 amount, uint256 userInterestRate) external onlyRole(MINT_AND_BURN_ROLE) {
        _mintAccruedInterest(to);
        s_userInterestRate[to] = userInterestRate;
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlyRole(MINT_AND_BURN_ROLE) {
        if (amount == type(uint256).max) {
            amount = balanceOf(from);
        }
        _mintAccruedInterest(from);
        _burn(from, amount);
    }

    /*//////////////////////////////////////////////////////////////
                           PUBLIC FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Calculate the balance for the user including the interest rate that has accumulated since the last update
     * (pricipal balance) + some interest that has accrued
     * @param user The user to calculate the balance for
     */
    function balanceOf(address user) public view override returns (uint256) {
        return super.balanceOf(user) * _calculateUserAccumulatedInterestSinceLastUpdate(user) / PRECISION_FACTOR;
    }

    /**
     * @notice Transfer tokens from one user to another
     * @param recipient The user to transfer the tokens to
     * @param amount The amount of tokens to transfer
     * @dev If the amount is max uint256, transfer the entire balance
     * @dev If the recipient has no balance, set their interest rate to the sender's interest rate
     * @return True if the transfer was successful
     */
    function transfer(address recipient, uint256 amount) public override returns (bool) {
        _mintAccruedInterest(msg.sender);
        _mintAccruedInterest(recipient);
        if (amount == type(uint256).max) {
            amount = balanceOf(msg.sender);
        }
        if (balanceOf(recipient) == 0) {
            s_userInterestRate[recipient] = s_userInterestRate[msg.sender];
        }
        return super.transfer(recipient, amount);
    }

    /**
     * @notice Transfer tokens from one user to another on behalf of the sender
     * @param sender The user to transfer the tokens from
     * @param recipient The user to transfer the tokens to
     * @param amount The amount of tokens to transfer
     * @dev If the amount is max uint256, transfer the entire balance
     * @dev If the recipient has no balance, set their interest rate to the sender's interest rate
     * @return True if the transfer was successful
     */
    function transferFrom(address sender, address recipient, uint256 amount) public override returns (bool) {
        _mintAccruedInterest(sender);
        _mintAccruedInterest(recipient);
        if (amount == type(uint256).max) {
            amount = balanceOf(sender);
        }
        if (balanceOf(recipient) == 0) {
            s_userInterestRate[recipient] = s_userInterestRate[sender];
        }
        return super.transferFrom(sender, recipient, amount);
    }

    /*//////////////////////////////////////////////////////////////
                           INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Mint the user any interest that has accrued since the last they interacted with the contract
     * @param user The user to mint the interest to
     */
    function _mintAccruedInterest(address user) internal {
        // find the user's current balance of rebase tokens that have been minted to them -> principal
        // calculate their current balance including any interest
        // calculate the number of tokens that need to be minted to the user
        // call _mint to alot the tokens to the user
        uint256 previousPrincipalBalance = super.balanceOf(user);
        uint256 currentBalance = balanceOf(user);
        uint256 balanceIncrease = currentBalance - previousPrincipalBalance;
        s_userLastUpdatedTimestamp[user] = block.timestamp;
        _mint(user, balanceIncrease);
    }

    /*//////////////////////////////////////////////////////////////
              INTERNAL AND PRIVATE VIEW AND PURE FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Calculate the interest that has accumulated since the last update
     * @param user The user to calculate the interest for
     */
    function _calculateUserAccumulatedInterestSinceLastUpdate(address user) internal view returns (uint256) {
        uint256 timeElapsed = block.timestamp - s_userLastUpdatedTimestamp[user];
        uint256 linearInterest = PRECISION_FACTOR + (s_userInterestRate[user] * timeElapsed);
        return linearInterest;
    }

    /*//////////////////////////////////////////////////////////////
              EXTERNAL AND PUBLIC VIEW AND PURE FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get the current global interest rate
     */
    function getInterestRate() external view returns (uint256) {
        return s_interestRate;
    }

    /**
     * @notice Get the interest rate for the user
     * @param user The user to get the interest rate for
     */
    function getUserInterestRate(address user) external view returns (uint256) {
        return s_userInterestRate[user];
    }

    function getMintAndBurnRole() external pure returns (bytes32) {
        return MINT_AND_BURN_ROLE;
    }
}
