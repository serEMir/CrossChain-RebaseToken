// SPDX-License-Identifier: SEE LICENSE IN LICENSE
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {RebaseToken} from "../src/RebaseToken.sol";
import {Vault} from "../src/Vault.sol";
import {IRebaseToken} from "../src/interfaces/IRebaseToken.sol";
import {TokenAndTokenPoolDeployer, VaultDeployer} from "../script/Deployer.s.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

contract TestRebaseToken is Test {
    TokenAndTokenPoolDeployer tokenAndPoolDeployer;
    VaultDeployer vaultDeployer;
    RebaseToken public rebaseToken;
    Vault public vault;

    address public USER = makeAddr("user");
    address public USER2 = makeAddr("user2");

    function setUp() public {
        tokenAndPoolDeployer = new TokenAndTokenPoolDeployer();
        (rebaseToken,) = tokenAndPoolDeployer.run();

        vaultDeployer = new VaultDeployer();
        (vault) = vaultDeployer.run(address(rebaseToken));
        payable(address(vault)).call{value: 1 ether}("");
    }

    function addRewardsToVault(uint256 rewardAmount) internal {
        payable(address(vault)).call{value: rewardAmount}("");
    }

    function testDepositLinear(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        vm.deal(USER, amount);
        vm.startPrank(USER);
        vault.deposit{value: amount}();

        uint256 startBalance = rebaseToken.balanceOf(USER);
        console.log("Start balance:", startBalance);
        assertEq(startBalance, amount);

        vm.warp(block.timestamp + 1 hours);
        uint256 middleBalance = rebaseToken.balanceOf(USER);
        assertGt(middleBalance, startBalance);

        vm.warp(block.timestamp + 1 hours);
        uint256 endBalance = rebaseToken.balanceOf(USER);
        assertGt(endBalance, middleBalance);

        assertApproxEqAbs(middleBalance - startBalance, endBalance - middleBalance, 1);
        vm.stopPrank();
    }

    function testRedeemStraightAway(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);

        vm.startPrank(USER);
        vm.deal(USER, amount);
        vault.deposit{value: amount}();

        vault.redeem(type(uint256).max);
        assertEq(rebaseToken.balanceOf(USER), 0);
        assertEq(USER.balance, amount);
        vm.stopPrank();
    }

    function testRedeemAfterSomeTime(uint256 amount, uint256 time) public {
        time = bound(time, 1000, type(uint96).max);
        amount = bound(amount, 1e5, type(uint96).max);
        vm.deal(USER, amount);

        vm.prank(USER);
        vault.deposit{value: amount}();

        vm.warp(block.timestamp + time);
        uint256 balanceAfterSomeTime = rebaseToken.balanceOf(USER);

        vm.deal(msg.sender, balanceAfterSomeTime - amount);
        vm.prank(msg.sender);
        addRewardsToVault(balanceAfterSomeTime - amount);

        vm.prank(USER);
        vault.redeem(type(uint256).max);

        uint256 ethBaalance = USER.balance;

        assertEq(ethBaalance, balanceAfterSomeTime);
        assertGt(ethBaalance, amount);
    }

    function testTransfer(uint256 amount, uint256 amountToSend) public {
        amount = bound(amount, 1e5 + 1e5, type(uint96).max);
        amountToSend = bound(amountToSend, 1e5, amount - 1e5);

        vm.deal(USER, amount);
        vm.prank(USER);
        vault.deposit{value: amount}();

        uint256 userBalance = rebaseToken.balanceOf(USER);

        vm.prank(msg.sender);
        rebaseToken.setInterestRate(4e10);

        vm.prank(USER);
        rebaseToken.transfer(USER2, amountToSend);
        uint256 userBalanceAfterTransfer = rebaseToken.balanceOf(USER);
        uint256 user2BalanceAfterTransfer = rebaseToken.balanceOf(USER2);

        assertEq(userBalanceAfterTransfer, userBalance - amountToSend);
        assertEq(user2BalanceAfterTransfer, amountToSend);

        assertEq(rebaseToken.getUserInterestRate(USER), rebaseToken.getUserInterestRate(USER2));
    }

    function testCannotSetInterestRate(uint256 newInterestRate) public {
        vm.prank(USER);
        vm.expectPartialRevert(Ownable.OwnableUnauthorizedAccount.selector);
        rebaseToken.setInterestRate(newInterestRate);
    }

    function testCannotCallMintAndBurn() public {
        uint256 interestRate = rebaseToken.getInterestRate();
        vm.startPrank(USER);
        //vm.expectRevert();
        vm.expectPartialRevert(IAccessControl.AccessControlUnauthorizedAccount.selector);
        rebaseToken.mint(
            USER,
            1e18,
            interestRate /*rebaseToken.getInterestRate()*/
        );
        //vm.expectRevert();
        vm.expectPartialRevert(IAccessControl.AccessControlUnauthorizedAccount.selector);
        rebaseToken.burn(USER, 1e18);
        vm.stopPrank();
    }

    function testGetPrincipalAmount(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        vm.deal(USER, amount);
        vm.prank(USER);
        vault.deposit{value: amount}();

        uint256 principalBalance = rebaseToken.principalBalanceOf(USER);
        assertEq(principalBalance, amount);

        vm.warp(block.timestamp + 1 days);
        assertEq(principalBalance, amount);
    }

    function testGetRebaseTokenAddress() public view {
        assertEq(vault.getRebaseTokenAddress(), address(rebaseToken));
    }

    function testInterestRateCanOnlyDecrease(uint256 newInterestRate) public {
        newInterestRate = bound(newInterestRate, rebaseToken.getInterestRate(), type(uint96).max);

        vm.startPrank(msg.sender);
        vm.expectRevert(
            abi.encodeWithSelector(
                RebaseToken.RebaseToken__InterestCanOnlyDecrease.selector,
                rebaseToken.getInterestRate(),
                newInterestRate
            )
        );
        rebaseToken.setInterestRate(newInterestRate);
        vm.stopPrank();
    }
}
