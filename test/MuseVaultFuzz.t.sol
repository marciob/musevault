// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MuseVault} from "../contracts/MuseVault.sol";
import {MockUSDC} from "./mocks/D3ReferenceStack.sol";

contract MuseVaultFuzzTest is TestBase {
    MockUSDC usdc;
    MuseVault vault;

    address owner = address(0x1001);
    address guardian = address(0x2002);
    address pocket = address(0x3003);

    uint128 constant CAP_C = 100e6;
    uint128 constant RATE_R = uint128((uint256(100e6) * 1e12) / 1 days);

    function setUp() public {
        vm.warp(1_700_000_000);
        usdc = new MockUSDC();
        vault = new MuseVault(address(usdc), owner, guardian, pocket, 48 hours, 24 hours, CAP_C, RATE_R);
        usdc.mint(address(vault), 1_000_000e6);
    }

    function testFuzz_TokenBucketNeverExceedsMathematicalBound(uint32 dt1, uint32 dt2, uint64 w1, uint64 w2) public {
        uint256 t0 = block.timestamp;
        uint256 totalExtracted = 0;
        uint256 d1 = uint256(dt1) % (30 days);
        uint256 d2 = uint256(dt2) % (30 days);

        vm.warp(t0 + d1);
        uint256 avail1 = vault.availableToRefill();
        uint256 pull1 = avail1 > 0 ? (uint256(w1) % avail1) + 1 : 0;
        if (pull1 > 0) { vm.prank(pocket); vault.refill(pull1); totalExtracted += pull1; }

        vm.warp(t0 + d1 + d2);
        uint256 avail2 = vault.availableToRefill();
        uint256 pull2 = avail2 > 0 ? (uint256(w2) % avail2) + 1 : 0;
        if (pull2 > 0) { vm.prank(pocket); vault.refill(pull2); totalExtracted += pull2; }

        uint256 theoreticalMax = uint256(CAP_C) + ((d1 + d2) * uint256(RATE_R)) / vault.SCALE();
        assertLe(totalExtracted, theoreticalMax, "Token bucket bound violated!");
    }

    function testFuzz_UnauthorizedCannotRefill(address caller, uint64 amount) public {
        if (caller == pocket || caller == owner) return;
        uint256 amt = (uint256(amount) % CAP_C) + 1;
        vm.prank(caller);
        vm.expectRevert(MuseVault.Unauthorized.selector);
        vault.refill(amt);
    }

    function test_BytecodeContainsNoDelegatecallOrSelfdestruct() public view {
        bytes memory code = address(vault).code;
        uint256 i = 0;
        uint256 metaLen = (uint256(uint8(code[code.length - 2])) << 8) | uint256(uint8(code[code.length - 1]));
        uint256 executableLen = code.length - metaLen - 2;
        while (i < executableLen) {
            uint8 op = uint8(code[i]);
            assertTrue(op != 0xf4, "DELEGATECALL opcode found!");
            assertTrue(op != 0xff, "SELFDESTRUCT opcode found!");
            if (op >= 0x60 && op <= 0x7f) i += (op - 0x5f);
            i += 1;
        }
    }

    function test_Critique4_UnfreezeBeforeSetPocketBlockedAndBucketZeroed() public {
        vm.prank(guardian); vault.emergencyFreeze();
        assertEq(vault.scaledAvailable(), 0, "Bucket zeroed");

        vm.prank(owner); vault.queueUnfreeze(false, false, bytes32("u1"));
        vm.warp(block.timestamp + 48 hours);
        vm.prank(owner); vm.expectRevert(MuseVault.PocketNotRotated.selector);
        vault.executeUnfreeze(false, false, bytes32("u1"));

        vm.prank(owner); vault.queueUnfreeze(false, true, bytes32("u2"));
        vm.warp(block.timestamp + 48 hours);
        vm.prank(owner); vault.executeUnfreeze(false, true, bytes32("u2"));
        assertEq(vault.availableToRefill(), 0, "Available is 0");
        vm.prank(pocket); vm.expectRevert(MuseVault.LimitExceeded.selector); vault.refill(1e6);
    }

    function test_Critique5_RatchetExtendsAlreadyQueuedActions() public {
        MuseVault v1 = new MuseVault(address(usdc), owner, guardian, pocket, 1 hours, 0, CAP_C, RATE_R);
        usdc.mint(address(v1), 1_000e6);
        vm.startPrank(owner);
        v1.queueWithdrawERC20(address(usdc), owner, 500e6, bytes32("w"));
        v1.queueLockMinDelay(48 hours, bytes32("r"));
        vm.stopPrank();

        vm.warp(block.timestamp + 1 hours);
        vm.prank(owner); v1.executeLockMinDelay(48 hours, bytes32("r"));
        vm.prank(owner); vm.expectRevert(MuseVault.TimelockNotReady.selector);
        v1.executeWithdrawERC20(address(usdc), owner, 500e6, bytes32("w"));

        vm.warp(block.timestamp + 47 hours);
        vm.prank(owner); v1.executeWithdrawERC20(address(usdc), owner, 500e6, bytes32("w"));
        assertEq(usdc.balanceOf(owner), 500e6, "Succeeded after 48h");
    }

    function test_Critique7_ReduceLimitsConsumesGuardianFuse() public {
        vm.prank(guardian); vault.reduceLimits(0, 0);
        assertEq(vault.guardianArmed(), false, "Disarmed");
        vm.prank(guardian); vm.expectRevert(MuseVault.GuardianDisarmed.selector); vault.reduceLimits(0, 0);
        vm.prank(guardian); vm.expectRevert(MuseVault.GuardianDisarmed.selector); vault.emergencyFreeze();
    }
}
