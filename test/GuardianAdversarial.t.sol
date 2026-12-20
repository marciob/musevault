// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MuseVault} from "../contracts/MuseVault.sol";
import {
    MockUSDC,
    MockSafeA,
    MockZodiacDelay,
    MockAllowanceModule,
    MockRolesGuardianV211
} from "./mocks/D3ReferenceStack.sol";

contract GuardianAdversarialTest is TestBase {
    MockUSDC usdc;
    MockSafeA safeA;
    MockZodiacDelay delay;
    MockAllowanceModule allowanceMod;
    MockRolesGuardianV211 roles;
    MuseVault vault;

    address safeB = address(0xB0B);
    address guardianKey = address(0x600D);
    address muse = address(0xA6E0);
    address attacker = address(0xBAD);

    uint96 constant CAP_X = 100e6;
    uint256 constant DELAY = 48 hours;

    function setUp() public {
        vm.warp(1_700_000_000);
        usdc = new MockUSDC();
        safeA = new MockSafeA(address(this));
        delay = new MockZodiacDelay(address(safeA), address(safeA), safeB, DELAY);
        allowanceMod = new MockAllowanceModule();
        roles = new MockRolesGuardianV211(safeA, address(delay), address(allowanceMod), guardianKey);

        safeA.initModule(address(delay));
        safeA.initModule(address(allowanceMod));
        safeA.initModule(address(roles));

        vm.prank(address(safeA));
        allowanceMod.addDelegate(muse);
        vm.prank(address(safeA));
        allowanceMod.setAllowance(muse, address(usdc), CAP_X, 1440);
        usdc.mint(address(safeA), 10_000e6);

        uint128 ratePerSec = uint128((uint256(CAP_X) * 1e12) / 1 days);
        vault = new MuseVault(address(usdc), safeB, guardianKey, muse, uint48(DELAY), uint48(24 hours), CAP_X, ratePerSec);
        usdc.mint(address(vault), 10_000e6);
    }

    function test_G1_DelaySetTxNonce_RevertsAboveQueueNonce() public {
        vm.prank(safeB);
        delay.execTransactionFromModule(address(usdc), 0, abi.encodeWithSelector(0xa9059cbb, safeB, 1e6), 0);
        assertEq(delay.queueNonce(), 1, "queueNonce should be 1");

        vm.prank(guardianKey);
        vm.expectRevert(bytes("ModuleExecFailed"));
        roles.execTransactionWithRole(address(delay), 0, abi.encodeWithSelector(MockZodiacDelay.setTxNonce.selector, type(uint256).max), 0);

        vm.prank(guardianKey);
        vm.expectRevert(bytes("ModuleExecFailed"));
        roles.execTransactionWithRole(address(delay), 0, abi.encodeWithSelector(MockZodiacDelay.setTxNonce.selector, 2), 0);

        vm.prank(guardianKey);
        roles.execTransactionWithRole(address(delay), 0, abi.encodeWithSelector(MockZodiacDelay.setTxNonce.selector, 1), 0);
        assertEq(delay.txNonce(), 1, "txNonce should advance to 1");
    }

    function test_G2_RolesGuardian_BlocksDelegateCallAndEscalation() public {
        vm.prank(guardianKey);
        vm.expectRevert(bytes("DelegateCallNotAllowed"));
        roles.execTransactionWithRole(address(delay), 0, abi.encodeWithSelector(MockZodiacDelay.setTxNonce.selector, 1), 1);

        vm.prank(guardianKey);
        vm.expectRevert(bytes("SendNotAllowed"));
        roles.execTransactionWithRole(address(delay), 1, abi.encodeWithSelector(MockZodiacDelay.setTxNonce.selector, 1), 0);

        vm.prank(guardianKey);
        vm.expectRevert(bytes("TargetAddressNotAllowed"));
        roles.execTransactionWithRole(address(safeA), 0, abi.encodeWithSelector(MockSafeA.initModule.selector, attacker), 0);

        vm.prank(guardianKey);
        vm.expectRevert(bytes("FunctionNotAllowed"));
        roles.execTransactionWithRole(address(allowanceMod), 0, abi.encodeWithSelector(MockAllowanceModule.addDelegate.selector, attacker), 0);
    }

    function test_G3_D3Allowance_FrontRunAndBoundary2X() public {
        vm.warp(block.timestamp + 1 days - 60);
        vm.prank(muse);
        allowanceMod.executeAllowanceTransfer(safeA, address(usdc), attacker, CAP_X);
        vm.warp(block.timestamp + 60);
        vm.prank(muse);
        allowanceMod.executeAllowanceTransfer(safeA, address(usdc), attacker, CAP_X);
        vm.prank(guardianKey);
        roles.execTransactionWithRole(address(allowanceMod), 0, abi.encodeWithSelector(MockAllowanceModule.removeDelegate.selector, muse, true, address(usdc)), 0);
        assertEq(usdc.balanceOf(attacker), 2 * CAP_X, "D3 suffers 2X burst across period boundary");
        vm.prank(muse);
        vm.expectRevert(bytes("NotDelegate"));
        allowanceMod.executeAllowanceTransfer(safeA, address(usdc), attacker, 1e6);
    }

    function test_G4_AllowanceModule_RemoveFalseRevivesAllowance() public {
        vm.prank(guardianKey);
        roles.execTransactionWithRole(address(allowanceMod), 0, abi.encodeWithSelector(MockAllowanceModule.removeDelegate.selector, muse, false, address(usdc)), 0);
        vm.prank(address(safeA));
        allowanceMod.addDelegate(muse);
        vm.prank(muse);
        allowanceMod.executeAllowanceTransfer(safeA, address(usdc), muse, CAP_X);
        assertEq(usdc.balanceOf(muse), CAP_X, "Old allowance revived when removeAllowances == false");
    }

    function test_G5_DelayQueuedTxSurvivesRemoveDelegateOnly() public {
        bytes memory transferData = abi.encodeWithSelector(0xa9059cbb, muse, 500e6);
        vm.prank(safeB);
        delay.execTransactionFromModule(address(usdc), 0, transferData, 0);
        vm.prank(guardianKey);
        roles.execTransactionWithRole(address(allowanceMod), 0, abi.encodeWithSelector(MockAllowanceModule.removeDelegate.selector, muse, true, address(usdc)), 0);
        vm.warp(block.timestamp + DELAY);
        delay.executeNextTx(address(usdc), 0, transferData, 0);
        assertEq(usdc.balanceOf(muse), 500e6, "Queued Delay tx survived removeDelegate-only");
    }

    function test_G6_D3_CompromisedGuardian_PermanentDeadlock() public {
        bytes memory disableRolesData = abi.encodeWithSelector(MockSafeA.disableModule.selector, address(roles));
        for (uint256 cycle = 0; cycle < 3; cycle++) {
            vm.prank(safeB);
            delay.execTransactionFromModule(address(safeA), 0, disableRolesData, 0);
            uint256 q = delay.queueNonce();
            vm.warp(block.timestamp + DELAY - 10);
            vm.prank(guardianKey);
            roles.execTransactionWithRole(address(delay), 0, abi.encodeWithSelector(MockZodiacDelay.setTxNonce.selector, q), 0);
            vm.warp(block.timestamp + 20);
            vm.expectRevert(bytes("Transaction queue is empty"));
            delay.executeNextTx(address(safeA), 0, disableRolesData, 0);
        }
        assertTrue(safeA.modules(address(roles)), "D3 Guardian deadlock proven: Roles still active");
    }

    function test_G7_MuseVault_OneShotFuse_DefeatsDeadlockAndIsAtomic() public {
        vm.prank(safeB);
        vault.queueWithdrawERC20(address(usdc), safeB, 500e6, bytes32("w1"));
        vm.prank(guardianKey);
        vault.emergencyFreeze();
        assertTrue(vault.frozen(), "Vault must be frozen");
        assertEq(vault.guardianArmed(), false, "Guardian fuse must be disarmed");
        assertEq(vault.scaledAvailable(), 0, "Bucket must be zeroed on freeze");

        vm.prank(muse);
        vm.expectRevert(MuseVault.Frozen.selector);
        vault.refill(1e6);

        vm.warp(block.timestamp + DELAY);
        vm.prank(safeB);
        vm.expectRevert(MuseVault.NotQueued.selector);
        vault.executeWithdrawERC20(address(usdc), safeB, 500e6, bytes32("w1"));

        vm.startPrank(safeB);
        vault.queueSetGuardian(address(0x9999), true, bytes32("rot"));
        vault.queueSetPocket(address(0xA6E1), bytes32("pkt"));
        vault.queueUnfreeze(false, false, bytes32("unf"));
        vm.stopPrank();

        vm.prank(guardianKey);
        vm.expectRevert(MuseVault.GuardianDisarmed.selector);
        vault.emergencyFreeze();

        vm.warp(block.timestamp + DELAY);
        vm.startPrank(safeB);
        vault.executeSetGuardian(address(0x9999), true, bytes32("rot"));
        vault.executeSetPocket(address(0xA6E1), bytes32("pkt"));
        vault.executeUnfreeze(false, false, bytes32("unf"));
        vm.stopPrank();

        assertEq(vault.guardian(), address(0x9999), "Owner rotated compromised guardian");
        assertEq(vault.frozen(), false, "Vault unfrozen cleanly");
    }

    function test_G8_MuseVault_Eliminates2XBoundaryBurst() public {
        vm.prank(muse);
        vault.refill(CAP_X);
        vm.warp(block.timestamp + 60);
        vm.prank(muse);
        vm.expectRevert(MuseVault.LimitExceeded.selector);
        vault.refill(CAP_X);
        assertEq(vault.availableToRefill(), 69_444, "Token bucket yields exact ~0.069 USDC in 60s");
    }
}
