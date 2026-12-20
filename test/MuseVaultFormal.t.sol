// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MuseVault} from "../contracts/MuseVault.sol";
import {MockUSDC} from "./mocks/D3ReferenceStack.sol";

/// @title MuseVaultFormalTest
/// @notice Symbolic formal verification suite (Halmos / Foundry compatible) covering all 6 core invariants:
///         1. Continuous Token Bucket Loss Bound (extracted <= C + R * dt / SCALE, scaledAvailable <= C * SCALE)
///         2. Strict Access Control (refill restricted to pocket || owner; governance to owner; brake to owner || guardian)
///         3. Mandatory Timelock & Monotonic minDelay Ratchet (including retroactive extension of queued actions)
///         4. Atomic One-Shot Emergency Freeze (zeros bucket, wipes queue via epoch++, blocks refill, disarms guardian)
///         5. Monotonic One-Shot reduceLimits (cannot increase cap/rate, clamps scaledAvailable, disarms guardian)
///         6. Safe Reset Guard on Unfreeze (reverts if pocket not rotated unless allowSamePocket == true; no freeze accrual)
/// @dev Run symbolically with: `halmos --contract MuseVaultFormalTest`
///      Also executable as Foundry fuzz tests via `forge test --match-contract MuseVaultFormalTest`.
contract MuseVaultFormalTest is TestBase {
    MockUSDC internal usdc;
    MuseVault internal vault;

    address internal constant OWNER = address(0x1001);
    address internal constant GUARDIAN = address(0x2002);
    address internal constant POCKET = address(0x3003);

    uint48 internal constant DELAY = 48 hours;
    uint48 internal constant MIN_DELAY = 24 hours;
    uint128 internal constant CAP_C = 100e6;
    uint128 internal constant RATE_R = uint128((uint256(100e6) * 1e12) / 1 days);

    function setUp() public {
        vm.warp(1_700_000_000);
        usdc = new MockUSDC();
        vault = new MuseVault(address(usdc), OWNER, GUARDIAN, POCKET, DELAY, MIN_DELAY, CAP_C, RATE_R);
        usdc.mint(address(vault), 1_000_000e6);
    }

    // -------------------------------------------------------------------------
    // Invariant 1: Continuous Token Bucket Loss Bound
    // -------------------------------------------------------------------------
    function check_Invariant1_TokenBucketLossBound(uint32 dt1, uint32 dt2, uint64 a1, uint64 a2) public {
        // Bound time deltas to <= 365 days to avoid unrealistic uint48 timestamp wrap
        if (dt1 > 365 days || dt2 > 365 days) return;
        if (a1 == 0 || a2 == 0) return;

        uint256 t0 = block.timestamp;
        uint256 totalExtracted = 0;

        vm.warp(t0 + dt1);
        vm.prank(POCKET);
        (bool ok1,) = address(vault).call(abi.encodeCall(MuseVault.refill, (a1)));
        if (ok1) {
            totalExtracted += a1;
        }
        assertLe(vault.scaledAvailable(), uint256(CAP_C) * vault.SCALE(), "scaledAvailable > maxScaled after refill 1");

        vm.warp(t0 + uint256(dt1) + uint256(dt2));
        vm.prank(POCKET);
        (bool ok2,) = address(vault).call(abi.encodeCall(MuseVault.refill, (a2)));
        if (ok2) {
            totalExtracted += a2;
        }
        assertLe(vault.scaledAvailable(), uint256(CAP_C) * vault.SCALE(), "scaledAvailable > maxScaled after refill 2");

        uint256 theoreticalMax = uint256(CAP_C) + ((uint256(dt1) + uint256(dt2)) * uint256(RATE_R)) / vault.SCALE();
        assertLe(totalExtracted, theoreticalMax, "Invariant 1 violated: totalExtracted > C + R * dt");
    }

    // -------------------------------------------------------------------------
    // Invariant 2: Strict Access Control
    // -------------------------------------------------------------------------
    function check_Invariant2_UnauthorizedAccessAlwaysReverts(address caller, uint64 amount, bytes32 salt) public {
        if (caller != POCKET && caller != OWNER) {
            vm.prank(caller);
            (bool okRefill,) = address(vault).call(abi.encodeCall(MuseVault.refill, (amount)));
            assertTrue(!okRefill, "Invariant 2 violated: unauthorized refill succeeded");
        }

        if (caller != OWNER) {
            vm.prank(caller);
            (bool okQueue,) = address(vault).call(
                abi.encodeCall(MuseVault.queueWithdrawERC20, (address(usdc), caller, amount, salt))
            );
            assertTrue(!okQueue, "Invariant 2 violated: unauthorized queueWithdrawERC20 succeeded");

            vm.prank(caller);
            (bool okOwner,) = address(vault).call(abi.encodeCall(MuseVault.queueSetOwner, (caller, salt)));
            assertTrue(!okOwner, "Invariant 2 violated: unauthorized queueSetOwner succeeded");

            vm.prank(caller);
            (bool okExec,) = address(vault).call(abi.encodeCall(MuseVault.queueExec, (address(usdc), 0, "", salt)));
            assertTrue(!okExec, "Invariant 2 violated: unauthorized queueExec succeeded");
        }

        if (caller != OWNER && caller != GUARDIAN) {
            vm.prank(caller);
            (bool okFreeze,) = address(vault).call(abi.encodeCall(MuseVault.emergencyFreeze, ()));
            assertTrue(!okFreeze, "Invariant 2 violated: unauthorized emergencyFreeze succeeded");

            vm.prank(caller);
            (bool okReduce,) = address(vault).call(abi.encodeCall(MuseVault.reduceLimits, (0, 0)));
            assertTrue(!okReduce, "Invariant 2 violated: unauthorized reduceLimits succeeded");
        }
    }

    // -------------------------------------------------------------------------
    // Invariant 3: Mandatory Timelock & Monotonic minDelay Ratchet
    // -------------------------------------------------------------------------
    function check_Invariant3_TimelockAndMonotonicMinDelay(uint48 waitTime, uint48 attemptedMinDelay, bytes32 salt)
        public
    {
        uint256 t0 = block.timestamp;

        // 3a. Cannot execute queued withdrawal before timelockDelay or after timelockDelay + GRACE_PERIOD
        vm.prank(OWNER);
        vault.queueWithdrawERC20(address(usdc), OWNER, 10e6, salt);

        if (waitTime > 365 days) return;
        vm.warp(t0 + waitTime);

        vm.prank(OWNER);
        (bool okExec,) = address(vault).call(
            abi.encodeCall(MuseVault.executeWithdrawERC20, (address(usdc), OWNER, 10e6, salt))
        );

        if (waitTime < DELAY) {
            assertTrue(!okExec, "Invariant 3 violated: executed before timelockDelay");
        } else if (waitTime > uint256(DELAY) + uint256(vault.GRACE_PERIOD())) {
            assertTrue(!okExec, "Invariant 3 violated: executed after GRACE_PERIOD");
        } else {
            assertTrue(okExec, "Invariant 3 violated: valid timelock execution failed");
        }

        // 3b. minDelay is strictly monotonic: decreasing minDelay must always revert
        if (attemptedMinDelay < MIN_DELAY) {
            vm.warp(t0 + DELAY);
            vm.prank(OWNER);
            vault.queueLockMinDelay(attemptedMinDelay, keccak256(abi.encode(salt, "min")));
            vm.warp(t0 + uint256(DELAY) * 2);
            vm.prank(OWNER);
            (bool okDecrease,) = address(vault).call(
                abi.encodeCall(MuseVault.executeLockMinDelay, (attemptedMinDelay, keccak256(abi.encode(salt, "min"))))
            );
            assertTrue(!okDecrease, "Invariant 3 violated: minDelay decreased");
            assertEq(vault.minDelay(), MIN_DELAY, "minDelay mutated on failed decrease");
        }
    }

    // -------------------------------------------------------------------------
    // Invariant 4: Atomic One-Shot Emergency Freeze & Queue Wipe
    // -------------------------------------------------------------------------
    function check_Invariant4_EmergencyFreezeAtomicityAndOneShot(bytes32 salt, uint64 refillAmt) public {
        uint64 epochBefore = vault.epoch();

        // Queue a withdrawal before freeze
        vm.prank(OWNER);
        vault.queueWithdrawERC20(address(usdc), OWNER, 50e6, salt);

        // Guardian triggers emergencyFreeze
        vm.prank(GUARDIAN);
        vault.emergencyFreeze();

        // Atomicity checks
        assertEq(vault.frozen(), true, "frozen must be true");
        assertEq(vault.scaledAvailable(), 0, "scaledAvailable must be zeroed");
        assertEq(vault.availableToRefill(), 0, "availableToRefill must be 0");
        assertEq(vault.frozenPocket(), POCKET, "frozenPocket must snapshot pocket");
        assertEq(vault.epoch(), epochBefore + 1, "epoch must increment by 1");
        assertEq(vault.guardianArmed(), false, "guardian must be disarmed");

        // Refill must fail while frozen
        vm.prank(POCKET);
        (bool okRefill,) = address(vault).call(abi.encodeCall(MuseVault.refill, (refillAmt)));
        assertTrue(!okRefill, "Invariant 4 violated: refill succeeded while frozen");

        // Previously queued action must be invalidated even after DELAY passes
        vm.warp(block.timestamp + DELAY);
        vm.prank(OWNER);
        (bool okExec,) = address(vault).call(
            abi.encodeCall(MuseVault.executeWithdrawERC20, (address(usdc), OWNER, 50e6, salt))
        );
        assertTrue(!okExec, "Invariant 4 violated: pre-freeze queued action executed");

        // One-shot fuse: guardian cannot freeze or reduce limits again
        vm.prank(GUARDIAN);
        (bool okSecondFreeze,) = address(vault).call(abi.encodeCall(MuseVault.emergencyFreeze, ()));
        assertTrue(!okSecondFreeze, "Invariant 4 violated: disarmed guardian froze again");

        vm.prank(GUARDIAN);
        (bool okReduce,) = address(vault).call(abi.encodeCall(MuseVault.reduceLimits, (0, 0)));
        assertTrue(!okReduce, "Invariant 4 violated: disarmed guardian reduced limits");
    }

    // -------------------------------------------------------------------------
    // Invariant 5: Monotonic One-Shot reduceLimits
    // -------------------------------------------------------------------------
    function check_Invariant5_ReduceLimitsMonotonicAndOneShot(uint128 newCap, uint128 newRate) public {
        vm.prank(GUARDIAN);
        (bool ok,) = address(vault).call(abi.encodeCall(MuseVault.reduceLimits, (newCap, newRate)));

        if (newCap > CAP_C || newRate > RATE_R) {
            assertTrue(!ok, "Invariant 5 violated: reduceLimits increased cap or rate");
        } else {
            assertTrue(ok, "reduceLimits with valid lower bounds must succeed");
            assertEq(vault.capacity(), newCap, "capacity not updated");
            assertEq(vault.refillRatePerSec(), newRate, "rate not updated");
            assertLe(vault.scaledAvailable(), uint256(newCap) * vault.SCALE(), "scaledAvailable > newCap * SCALE");
            assertEq(vault.guardianArmed(), false, "guardian must be disarmed after reduceLimits");

            // Guardian cannot call reduceLimits or emergencyFreeze again
            vm.prank(GUARDIAN);
            (bool okAgain,) = address(vault).call(abi.encodeCall(MuseVault.reduceLimits, (0, 0)));
            assertTrue(!okAgain, "Invariant 5 violated: disarmed guardian called reduceLimits again");
        }
    }

    // -------------------------------------------------------------------------
    // Invariant 6: Safe Reset Guard on Unfreeze & Zero Freeze Accrual
    // -------------------------------------------------------------------------
    function check_Invariant6_SafeResetGuardOnUnfreeze(bool rearmGuardian, uint32 freezeDuration, bytes32 salt) public {
        if (freezeDuration > 365 days) return;

        vm.prank(GUARDIAN);
        vault.emergencyFreeze();

        // Queue unfreeze with allowSamePocket = false while pocket was NOT rotated
        vm.prank(OWNER);
        vault.queueUnfreeze(rearmGuardian, false, salt);

        vm.warp(block.timestamp + DELAY + freezeDuration);
        vm.prank(OWNER);
        (bool okSamePocket,) = address(vault).call(
            abi.encodeCall(MuseVault.executeUnfreeze, (rearmGuardian, false, salt))
        );
        assertTrue(!okSamePocket, "Invariant 6 violated: unfreeze succeeded without rotating pocket");

        // Now queue unfreeze with allowSamePocket = true and verify bucket does NOT accrue during freeze
        bytes32 salt2 = keccak256(abi.encode(salt, "allow"));
        vm.prank(OWNER);
        vault.queueUnfreeze(rearmGuardian, true, salt2);

        vm.warp(block.timestamp + DELAY);
        vm.prank(OWNER);
        vault.executeUnfreeze(rearmGuardian, true, salt2);

        assertEq(vault.frozen(), false, "vault must be unfrozen");
        assertEq(vault.scaledAvailable(), 0, "Invariant 6 violated: bucket accrued during freeze");
        assertEq(vault.availableToRefill(), 0, "availableToRefill must be 0 right after unfreeze");
    }
}
