// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MuseVault} from "../contracts/MuseVault.sol";
import {MuseVaultFactory} from "../contracts/MuseVaultFactory.sol";
import {MockUSDC} from "./mocks/D3ReferenceStack.sol";

contract MuseVaultFactoryTest is TestBase {
    MuseVaultFactory factory;
    MockUSDC usdc;

    address owner = address(0x1001);
    address guardian = address(0x2002);
    address pocket = address(0x3003);

    uint48 constant INITIAL_DELAY = 48 hours;
    uint48 constant INITIAL_MIN_DELAY = 24 hours;
    uint128 constant CAP_C = 100e6;
    uint128 constant RATE_R = uint128((uint256(100e6) * 1e12) / 1 days);

    function setUp() public {
        vm.warp(1_700_000_000);
        factory = new MuseVaultFactory();
        usdc = new MockUSDC();
    }

    function test_ComputeSaltMatchesSpec() public view {
        bytes32 userSalt = bytes32(uint256(42));
        bytes32 expected = keccak256(abi.encode(owner, pocket, userSalt));
        bytes32 actual = factory.computeSalt(owner, pocket, userSalt);
        assertTrue(actual == expected, "Salt mismatch");
    }

    function test_CreateVaultMatchesPredictedAddressAndInitializesState() public {
        bytes32 userSalt = bytes32("vault-1");
        address predicted = factory.predictVaultAddress(
            address(usdc), owner, guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, userSalt
        );

        MuseVault vault = factory.createVault(
            address(usdc), owner, guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, userSalt
        );

        assertEq(address(vault), predicted, "Deployed address must match predicted CREATE2 address");
        assertEq(vault.token(), address(usdc), "token");
        assertEq(vault.owner(), owner, "owner");
        assertEq(vault.guardian(), guardian, "guardian");
        assertEq(vault.pocket(), pocket, "pocket");
        assertEq(vault.timelockDelay(), INITIAL_DELAY, "delay");
        assertEq(vault.minDelay(), INITIAL_MIN_DELAY, "minDelay");
        assertEq(vault.capacity(), CAP_C, "capacity");
        assertEq(vault.refillRatePerSec(), RATE_R, "rate");
        assertEq(vault.guardianArmed(), true, "guardianArmed");
    }

    function test_DuplicateDeploymentReverts() public {
        bytes32 userSalt = bytes32("dup");
        factory.createVault(
            address(usdc), owner, guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, userSalt
        );

        vm.expectRevert();
        factory.createVault(
            address(usdc), owner, guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, userSalt
        );
    }

    function test_CounterfactualFrontRunProducesDifferentAddress() public {
        bytes32 userSalt = bytes32("shared-salt");
        address attacker = address(0xDEAD);

        address victimPredicted = factory.predictVaultAddress(
            address(usdc), owner, guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, userSalt
        );

        // Attacker deploys first with the same userSalt but attacker as owner
        MuseVault attackerVault = factory.createVault(
            address(usdc), attacker, guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, userSalt
        );
        assertTrue(address(attackerVault) != victimPredicted, "Attacker must not claim victim address");

        // Victim deployment still succeeds at exact predicted address
        MuseVault victimVault = factory.createVault(
            address(usdc), owner, guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, userSalt
        );
        assertEq(address(victimVault), victimPredicted, "Victim gets exact predicted address");
    }

    function test_InvalidConstructorParamsRevert() public {
        vm.expectRevert(MuseVault.ZeroAddress.selector);
        factory.createVault(
            address(usdc), address(0), guardian, pocket, INITIAL_DELAY, INITIAL_MIN_DELAY, CAP_C, RATE_R, bytes32(0)
        );

        vm.expectRevert(MuseVault.InvalidDelay.selector);
        factory.createVault(
            address(usdc), owner, guardian, pocket, 1 hours, 24 hours, CAP_C, RATE_R, bytes32(0)
        );
    }

    function testFuzz_PredictMatchesDeploy(
        address _owner,
        address _guardian,
        address _pocket,
        uint48 _minDelay,
        uint48 _extraDelay,
        uint128 _cap,
        uint128 _rate,
        bytes32 _salt
    ) public {
        if (_owner == address(0)) return;
        uint48 minD = uint48(uint256(_minDelay) % (30 days + 1));
        uint48 maxExtra = uint48(30 days) - minD;
        uint48 delay = minD + uint48(uint256(_extraDelay) % (uint256(maxExtra) + 1));

        address predicted = factory.predictVaultAddress(
            address(usdc), _owner, _guardian, _pocket, delay, minD, _cap, _rate, _salt
        );
        MuseVault deployed = factory.createVault(
            address(usdc), _owner, _guardian, _pocket, delay, minD, _cap, _rate, _salt
        );
        assertEq(address(deployed), predicted, "Fuzz CREATE2 address mismatch");
    }

    function test_FactoryBytecodeContainsNoDelegatecallOrSelfdestruct() public view {
        bytes memory code = address(factory).code;
        uint256 metaLen = (uint256(uint8(code[code.length - 2])) << 8) | uint256(uint8(code[code.length - 1]));
        uint256 executableLen = code.length - metaLen - 2;
        uint256 i = 0;
        while (i < executableLen) {
            uint8 op = uint8(code[i]);
            assertTrue(op != 0xf4, "DELEGATECALL opcode found in factory!");
            assertTrue(op != 0xff, "SELFDESTRUCT opcode found in factory!");
            if (op >= 0x60 && op <= 0x7f) i += (op - 0x5f);
            i += 1;
        }
    }
}
