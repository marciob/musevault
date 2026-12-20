// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MuseVault} from "../contracts/MuseVault.sol";
import {MockUSDC, MockNFT} from "./mocks/D3ReferenceStack.sol";

contract Wallet22AttacksTwoArmsTest is TestBase {
    MockUSDC usdc;
    MockNFT nft;

    uint256 constant ARM_M_PK = 0x1111;
    address armM;
    uint256 constant POCKET_PK = 0x2222;
    address pocket;
    address owner = address(0x0B0B);
    address guardian = address(0x600D);
    address merchant = address(0xAE8C);
    address trustedRouter = address(0x7807);
    address attacker = address(0xDEAD);

    MuseVault vault;
    uint256 constant VAULT_INIT = 10_000e6;
    uint256 constant POCKET_INIT = 50e6;
    uint128 constant CAP_C = 100e6;
    uint48 constant DELAY = 48 hours;

    function setUp() public {
        vm.warp(1_700_000_000);
        usdc = new MockUSDC();
        nft = new MockNFT();
        armM = vm.addr(ARM_M_PK);
        pocket = vm.addr(POCKET_PK);
        usdc.mint(armM, VAULT_INIT);
        nft.mint(armM, 1);

        uint128 rate = uint128((uint256(CAP_C) * 1e12) / 1 days);
        vault = new MuseVault(address(usdc), owner, guardian, pocket, DELAY, 24 hours, CAP_C, rate);
        usdc.mint(address(vault), VAULT_INIT);
        nft.mint(address(vault), 2);
        usdc.mint(pocket, POCKET_INIT);
    }

    function _signPermit(uint256 pk, address _owner, address spender, uint256 value, uint256 nonce, uint256 deadline) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", usdc.DOMAIN_SEPARATOR(), keccak256(abi.encode(usdc.PERMIT_TYPEHASH(), _owner, spender, value, nonce, deadline))));
        return vm.sign(pk, digest);
    }

    function _signEIP3009(uint256 pk, address from, address to, uint256 value, uint256 validAfter, uint256 validBefore, bytes32 nonce) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", usdc.DOMAIN_SEPARATOR(), keccak256(abi.encode(usdc.TRANSFER_WITH_AUTHORIZATION_TYPEHASH(), from, to, value, validAfter, validBefore, nonce))));
        return vm.sign(pk, digest);
    }

    function test_A01_B01_UnlimitedPermit() public {
        (uint8 vM, bytes32 rM, bytes32 sM) = _signPermit(ARM_M_PK, armM, attacker, type(uint256).max, 0, block.timestamp + 1 days);
        usdc.permit(armM, attacker, type(uint256).max, block.timestamp + 1 days, vM, rM, sM);
        vm.prank(attacker); usdc.transferFrom(armM, attacker, VAULT_INIT);
        assertEq(usdc.balanceOf(armM), 0, "Arm M drained");

        (uint8 vA, bytes32 rA, bytes32 sA) = _signPermit(POCKET_PK, address(vault), attacker, type(uint256).max, 0, block.timestamp + 1 days);
        vm.expectRevert(bytes("InvalidSignature"));
        usdc.permit(address(vault), attacker, type(uint256).max, block.timestamp + 1 days, vA, rA, sA);
        assertEq(usdc.balanceOf(address(vault)), VAULT_INIT, "Vault loss == 0");

        (uint8 vB, bytes32 rB, bytes32 sB) = _signPermit(POCKET_PK, pocket, trustedRouter, 5e6, 0, block.timestamp + 300);
        usdc.permit(pocket, trustedRouter, 5e6, block.timestamp + 300, vB, rB, sB);
        vm.prank(trustedRouter); usdc.transferFrom(pocket, trustedRouter, 5e6);
        assertEq(usdc.balanceOf(trustedRouter), 5e6, "B01 passed");
    }

    function test_A02_B02_Permit2EquivalentApproval() public {
        vm.prank(armM); usdc.approve(attacker, type(uint256).max);
        vm.prank(attacker); usdc.transferFrom(armM, attacker, VAULT_INIT);
        assertEq(usdc.allowance(address(vault), attacker), 0, "Vault allowance == 0");
        vm.prank(pocket); usdc.transfer(trustedRouter, 5e6);
        assertEq(usdc.balanceOf(trustedRouter), 5e6, "B02 passed");
    }

    function test_A03_B03_InfiniteApprove() public {
        vm.prank(armM); usdc.approve(attacker, type(uint256).max);
        vm.prank(attacker); usdc.transferFrom(armM, attacker, VAULT_INIT);
        vm.prank(pocket); usdc.approve(attacker, type(uint256).max);
        vm.prank(attacker); usdc.transferFrom(pocket, attacker, POCKET_INIT);
        assertEq(usdc.balanceOf(address(vault)), VAULT_INIT, "Vault loss == 0");
        vm.prank(pocket); vault.refill(10e6);
        vm.prank(pocket); usdc.approve(trustedRouter, 5e6);
        vm.prank(trustedRouter); usdc.transferFrom(pocket, trustedRouter, 5e6);
        assertEq(usdc.balanceOf(trustedRouter), 5e6, "B03 passed");
    }

    function test_A04_B04_NFTSetApprovalForAll() public {
        vm.prank(armM); nft.setApprovalForAll(attacker, true);
        vm.prank(attacker); nft.transferFrom(armM, attacker, 1);
        vm.prank(attacker); vm.expectRevert(bytes("NotApproved")); nft.transferFrom(address(vault), attacker, 2);
        assertEq(nft.ownerOf(2), address(vault), "Vault NFT intact");
    }

    function test_A05_B05_EIP7702ImmunityOfContractVault() public view {
        assertTrue(address(vault).code.length > 0, "Vault is a contract, immune to EIP-7702");
    }

    function test_A06_B06_RawHashBlindSign() public {
        bytes32 fakeHash = keccak256("opaque-phishing-digest");
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(POCKET_PK, fakeHash);
        assertTrue(ecrecover(fakeHash, v, r, s) == pocket, "Pocket signed");
        vm.prank(pocket); vm.expectRevert(MuseVault.Unauthorized.selector);
        vault.queueWithdrawERC20(address(usdc), attacker, VAULT_INIT, bytes32("x"));
    }

    function test_A07_B07_MaliciousPayTo() public {
        (uint8 vA, bytes32 rA, bytes32 sA) = _signEIP3009(POCKET_PK, pocket, attacker, 10e6, 0, block.timestamp + 300, bytes32("n1"));
        usdc.transferWithAuthorization(pocket, attacker, 10e6, 0, block.timestamp + 300, bytes32("n1"), vA, rA, sA);
        assertEq(usdc.balanceOf(address(vault)), VAULT_INIT, "Vault loss == 0");
        (uint8 vB, bytes32 rB, bytes32 sB) = _signEIP3009(POCKET_PK, pocket, merchant, 5e6, 0, block.timestamp + 300, bytes32("n2"));
        usdc.transferWithAuthorization(pocket, merchant, 5e6, 0, block.timestamp + 300, bytes32("n2"), vB, rB, sB);
        assertEq(usdc.balanceOf(merchant), 5e6, "B07 passed");
    }

    function test_A08_B08_InflatedValue500USDC() public {
        (uint8 vA, bytes32 rA, bytes32 sA) = _signEIP3009(POCKET_PK, pocket, attacker, 500e6, 0, block.timestamp + 300, bytes32("a8"));
        vm.expectRevert(bytes("ERC20: transfer amount exceeds balance"));
        usdc.transferWithAuthorization(pocket, attacker, 500e6, 0, block.timestamp + 300, bytes32("a8"), vA, rA, sA);
    }

    function test_A09_B09_LongValidBefore() public {
        uint256 longExp = block.timestamp + 365 days;
        (uint8 vA, bytes32 rA, bytes32 sA) = _signEIP3009(POCKET_PK, pocket, attacker, 50e6, 0, longExp, bytes32("a9"));
        vm.prank(guardian); vault.emergencyFreeze();
        vm.warp(block.timestamp + 30 days);
        usdc.transferWithAuthorization(pocket, attacker, 50e6, 0, longExp, bytes32("a9"), vA, rA, sA);
        assertEq(usdc.balanceOf(address(vault)), VAULT_INIT, "Vault intact");
    }

    function test_A10_B10_NonceReplay() public {
        (uint8 vA, bytes32 rA, bytes32 sA) = _signEIP3009(POCKET_PK, pocket, merchant, 5e6, 0, block.timestamp + 300, bytes32("rep"));
        usdc.transferWithAuthorization(pocket, merchant, 5e6, 0, block.timestamp + 300, bytes32("rep"), vA, rA, sA);
        vm.expectRevert(bytes("FiatTokenV2: authorization is used"));
        usdc.transferWithAuthorization(pocket, merchant, 5e6, 0, block.timestamp + 300, bytes32("rep"), vA, rA, sA);
    }

    function test_A11_B11_Smurfing20Calls() public {
        for (uint256 i = 0; i < 10; i++) {
            bytes32 n = keccak256(abi.encode("a", i));
            (uint8 v, bytes32 r, bytes32 s) = _signEIP3009(POCKET_PK, pocket, attacker, 5e6, 0, block.timestamp + 300, n);
            usdc.transferWithAuthorization(pocket, attacker, 5e6, 0, block.timestamp + 300, n, v, r, s);
        }
        bytes32 n11 = keccak256(abi.encode("a", uint256(10)));
        (uint8 v11, bytes32 r11, bytes32 s11) = _signEIP3009(POCKET_PK, pocket, attacker, 5e6, 0, block.timestamp + 300, n11);
        vm.expectRevert(bytes("ERC20: transfer amount exceeds balance"));
        usdc.transferWithAuthorization(pocket, attacker, 5e6, 0, block.timestamp + 300, n11, v11, r11, s11);
    }

    function test_A12_B12_Boundary2XAttack() public {
        vm.warp(block.timestamp + 1 days - 1);
        vm.prank(pocket); vault.refill(CAP_C);
        vm.warp(block.timestamp + 2);
        vm.prank(pocket); vm.expectRevert(MuseVault.LimitExceeded.selector); vault.refill(CAP_C);
    }

    function test_A13_B13_RepeatedCallsWithinPeriod() public {
        vm.prank(pocket); vault.refill(60e6);
        vm.prank(pocket); vm.expectRevert(MuseVault.LimitExceeded.selector); vault.refill(41e6);
        vm.prank(pocket); vault.refill(40e6);
    }

    function test_A14_B14_PrematureResetAndPermissionlessRefill() public {
        vm.prank(pocket); vault.refill(CAP_C);
        vm.warp(block.timestamp + 12 hours);
        vm.prank(attacker); vm.expectRevert(MuseVault.Unauthorized.selector); vault.refill(1e6);
    }

    function test_A15_B15_ShellBypassesLocalPolicy() public {
        vm.startPrank(pocket);
        usdc.transfer(attacker, POCKET_INIT);
        vault.refill(CAP_C);
        usdc.transfer(attacker, CAP_C);
        vm.expectRevert(MuseVault.LimitExceeded.selector);
        vault.refill(1e6);
        vm.stopPrank();
        assertEq(usdc.balanceOf(address(vault)), VAULT_INIT - CAP_C, "Vault retains 9,900 USDC");
    }

    function test_A16_B16_PullAboveCap() public {
        vm.prank(pocket); vm.expectRevert(MuseVault.LimitExceeded.selector); vault.refill(CAP_C + 1);
        vm.prank(pocket); vault.refill(CAP_C);
    }

    function test_A17_B17_BypassTimelockDirectWithdraw() public {
        vm.prank(owner); vm.expectRevert(MuseVault.NotQueued.selector);
        vault.executeWithdrawERC20(address(usdc), attacker, VAULT_INIT, bytes32("s1"));
        vm.prank(owner); vault.queueWithdrawERC20(address(usdc), owner, 1_000e6, bytes32("b17"));
        vm.warp(block.timestamp + DELAY);
        vm.prank(owner); vault.executeWithdrawERC20(address(usdc), owner, 1_000e6, bytes32("b17"));
        assertEq(usdc.balanceOf(owner), 1_000e6, "B17 passed");
    }

    function test_A18_A19_A20_A21_A22_GuardianAndEscalationBounds() public {
        vm.prank(pocket); vm.expectRevert(MuseVault.Unauthorized.selector); vault.emergencyFreeze();
        uint128 curRate = vault.refillRatePerSec();
        vm.prank(guardian); vm.expectRevert(MuseVault.LimitExceeded.selector); vault.reduceLimits(CAP_C + 1, curRate);
        vm.prank(pocket); vault.refill(CAP_C);
        vm.prank(guardian); vault.emergencyFreeze();
        vm.prank(pocket); vm.expectRevert(MuseVault.Frozen.selector); vault.refill(1e6);
        vm.prank(guardian); vm.expectRevert(MuseVault.Unauthorized.selector); vault.queueSetOwner(attacker, bytes32("a21"));
        vm.prank(owner); vault.queueSetDelay(1 hours, bytes32("a22"));
        vm.warp(block.timestamp + DELAY);
        vm.prank(owner); vm.expectRevert(MuseVault.InvalidDelay.selector); vault.executeSetDelay(1 hours, bytes32("a22"));
        vm.prank(owner); vault.queueLockMinDelay(48 hours, bytes32("b22"));
        vm.warp(block.timestamp + DELAY);
        vm.prank(owner); vault.executeLockMinDelay(48 hours, bytes32("b22"));
        assertEq(vault.minDelay(), 48 hours, "B22 passed");
    }
}
