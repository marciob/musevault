// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MuseVault} from "../contracts/MuseVault.sol";

interface IBaseUSDC {
    function balanceOf(address) external view returns (uint256);
    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function masterMinter() external view returns (address);
    function configureMinter(address minter, uint256 minterAllowedAmount) external returns (bool);
    function mint(address to, uint256 amount) external returns (bool);
    function transferWithAuthorization(
        address from, address to, uint256 value, uint256 validAfter, uint256 validBefore, bytes32 nonce, uint8 v, bytes32 r, bytes32 s
    ) external;
}

interface ISafeProxyFactory {
    function createProxyWithNonce(address singleton, bytes memory initializer, uint256 saltNonce) external returns (address proxy);
}

interface ISafe {
    function setup(address[] calldata _owners, uint256 _threshold, address to, bytes calldata data, address fallbackHandler, address paymentToken, uint256 payment, address payable paymentReceiver) external;
    function enableModule(address module) external;
    function disableModule(address prevModule, address module) external;
    function isModuleEnabled(address module) external view returns (bool);
    function execTransactionFromModule(address to, uint256 value, bytes memory data, uint8 operation) external returns (bool success);
}

interface IAllowanceModuleReal {
    function addDelegate(address delegate) external;
    function removeDelegate(address delegate, bool removeAllowances) external;
    function setAllowance(address delegate, address token, uint96 allowanceAmount, uint16 resetTimeMin, uint32 resetBaseMin) external;
    function executeAllowanceTransfer(address safe, address token, address payable to, uint96 amount, address paymentToken, uint96 payment, address delegate, bytes memory signature) external;
}

interface IModuleProxyFactory {
    function deployModule(address masterCopy, bytes memory initializer, uint256 saltNonce) external returns (address);
}

interface IZodiacDelayReal {
    function setUp(bytes memory initializeParams) external;
    function execTransactionFromModule(address to, uint256 value, bytes calldata data, uint8 operation) external returns (bool);
    function executeNextTx(address to, uint256 value, bytes calldata data, uint8 operation) external;
    function setTxNonce(uint256 _txNonce) external;
    function txNonce() external view returns (uint256);
    function queueNonce() external view returns (uint256);
    function enableModule(address module) external;
}

contract BaseMainnetForkTest is TestBase {
    IBaseUSDC constant USDC = IBaseUSDC(0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913);
    address constant SAFE_L2_141 = 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762;
    ISafeProxyFactory constant SAFE_FACTORY = ISafeProxyFactory(0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67);
    IAllowanceModuleReal constant ALLOWANCE_V1 = IAllowanceModuleReal(0x691f59471Bfd2B7d639DCF74671a2d648ED1E331);
    IModuleProxyFactory constant ZODIAC_FACTORY = IModuleProxyFactory(0x000000000000aDdB49795b0f9bA5BC298cDda236);
    address constant DELAY_V111 = 0x824175b945838d127C1ca83CbcE11D8e44F6dF01;
    address constant SENTINEL_MODULES = address(0x1);

    bytes32 constant TRANSFER_WITH_AUTH_TYPEHASH = keccak256(
        "TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );

    uint256 constant POCKET_PK = 0xA11CE;
    address pocket;
    address ownerSafeB = address(0xB0B1);
    address guardian = address(0x600D1);
    address merchant = address(0xAE8C1);
    address attacker = address(0xBAD1);

    function setUp() public { pocket = vm.addr(POCKET_PK); }

    function _mintRealUSDC(address to, uint256 amount) internal {
        address mm = USDC.masterMinter();
        vm.prank(mm);
        USDC.configureMinter(address(this), amount * 10);
        USDC.mint(to, amount);
    }

    function _deployRealSafe(address initialOwner, uint256 salt) internal returns (ISafe) {
        address[] memory owners = new address[](1);
        owners[0] = initialOwner;
        bytes memory init = abi.encodeWithSelector(ISafe.setup.selector, owners, 1, address(0), "", address(0), address(0), 0, payable(address(0)));
        return ISafe(SAFE_FACTORY.createProxyWithNonce(SAFE_L2_141, init, salt));
    }

    function testFork_RealUSDC_MuseVaultEndToEndAndNo2X() public {
        uint128 cap = 100e6;
        uint128 rate = uint128((uint256(cap) * 1e12) / 1 days);
        MuseVault vault = new MuseVault(address(USDC), ownerSafeB, guardian, pocket, 48 hours, 24 hours, cap, rate);
        _mintRealUSDC(address(vault), 10_000e6);

        vm.prank(pocket); vault.refill(100e6);
        assertEq(USDC.balanceOf(pocket), 100e6, "Pocket received 100 real USDC");

        uint256 validBefore = block.timestamp + 300;
        bytes32 nonce = keccak256("x402-real-base-payment-1");
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", USDC.DOMAIN_SEPARATOR(), keccak256(abi.encode(TRANSFER_WITH_AUTH_TYPEHASH, pocket, merchant, uint256(5e6), uint256(0), validBefore, nonce))));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(POCKET_PK, digest);
        USDC.transferWithAuthorization(pocket, merchant, 5e6, 0, validBefore, nonce, v, r, s);
        assertEq(USDC.balanceOf(merchant), 5e6, "Merchant received 5 real USDC");

        vm.warp(block.timestamp + 60);
        vm.prank(pocket); vm.expectRevert(MuseVault.LimitExceeded.selector); vault.refill(100e6);
        assertEq(vault.availableToRefill(), 69_444, "Only ~0.069 USDC accrued in 60s");
    }

    function testFork_RealAllowanceModuleV1_Proves2XBurstAndRevival() public {
        ISafe safeA = _deployRealSafe(ownerSafeB, 1001);
        _mintRealUSDC(address(safeA), 10_000e6);

        vm.startPrank(address(safeA));
        safeA.enableModule(address(ALLOWANCE_V1));
        ALLOWANCE_V1.addDelegate(pocket);
        uint32 baseMin = uint32(block.timestamp / 60);
        ALLOWANCE_V1.setAllowance(pocket, address(USDC), 100e6, 1440, baseMin);
        vm.stopPrank();

        vm.warp(uint256(baseMin + 1439) * 60);
        vm.prank(pocket); ALLOWANCE_V1.executeAllowanceTransfer(address(safeA), address(USDC), payable(attacker), 100e6, address(0), 0, pocket, "");
        vm.warp(uint256(baseMin + 1440) * 60);
        vm.prank(pocket); ALLOWANCE_V1.executeAllowanceTransfer(address(safeA), address(USDC), payable(attacker), 100e6, address(0), 0, pocket, "");
        assertEq(USDC.balanceOf(attacker), 200e6, "AllowanceModule v1.0.0 leaks 2X in 60s");

        vm.prank(address(safeA)); ALLOWANCE_V1.removeDelegate(pocket, false);
        vm.warp(uint256(baseMin + 2880) * 60);
        vm.prank(address(safeA)); ALLOWANCE_V1.addDelegate(pocket);
        vm.prank(pocket); ALLOWANCE_V1.executeAllowanceTransfer(address(safeA), address(USDC), payable(attacker), 100e6, address(0), 0, pocket, "");
        assertEq(USDC.balanceOf(attacker), 300e6, "removeDelegate(false) revives allowance");
    }

    function testFork_RealZodiacDelayV111_ProvesGuardianDeadlock() public {
        ISafe safeA = _deployRealSafe(ownerSafeB, 2002);
        bytes memory delayInit = abi.encodeWithSelector(IZodiacDelayReal.setUp.selector, abi.encode(address(safeA), address(safeA), address(safeA), uint256(48 hours), uint256(7 days)));
        IZodiacDelayReal delay = IZodiacDelayReal(ZODIAC_FACTORY.deployModule(DELAY_V111, delayInit, 2002));

        vm.startPrank(address(safeA));
        safeA.enableModule(address(delay));
        safeA.enableModule(guardian);
        delay.enableModule(ownerSafeB);
        vm.stopPrank();

        vm.prank(address(safeA)); vm.expectRevert(bytes("Cannot be higher than queueNonce")); delay.setTxNonce(type(uint256).max);

        bytes memory disableGuardian = abi.encodeWithSelector(ISafe.disableModule.selector, SENTINEL_MODULES, guardian);
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(ownerSafeB); delay.execTransactionFromModule(address(safeA), 0, disableGuardian, 0);
            uint256 q = delay.queueNonce();
            vm.warp(block.timestamp + 48 hours - 10);
            vm.prank(guardian);
            bool ok = safeA.execTransactionFromModule(address(delay), 0, abi.encodeWithSelector(IZodiacDelayReal.setTxNonce.selector, q), 0);
            assertTrue(ok, "Guardian setTxNonce succeeded");
            vm.warp(block.timestamp + 20);
            vm.expectRevert(bytes("Transaction queue is empty"));
            delay.executeNextTx(address(safeA), 0, disableGuardian, 0);
        }
        assertTrue(safeA.isModuleEnabled(guardian), "Permanent Guardian deadlock in Delay v1.1.1");
    }
}
