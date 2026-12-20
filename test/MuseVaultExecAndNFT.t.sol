// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TestBase} from "./TestBase.sol";
import {MuseVault} from "../contracts/MuseVault.sol";
import {MockUSDC} from "./mocks/D3ReferenceStack.sol";

interface IERC721Receiver {
    function onERC721Received(address operator, address from, uint256 tokenId, bytes calldata data)
        external
        returns (bytes4);
}

interface IERC1155Receiver {
    function onERC1155Received(address operator, address from, uint256 id, uint256 value, bytes calldata data)
        external
        returns (bytes4);
    function onERC1155BatchReceived(
        address operator,
        address from,
        uint256[] calldata ids,
        uint256[] calldata values,
        bytes calldata data
    ) external returns (bytes4);
}

contract MockERC721 {
    mapping(uint256 => address) public ownerOf;

    function mint(address to, uint256 tokenId) external {
        ownerOf[tokenId] = to;
    }

    function safeTransferFrom(address from, address to, uint256 tokenId) external {
        require(ownerOf[tokenId] == from && msg.sender == from, "not owner");
        ownerOf[tokenId] = to;
        if (to.code.length > 0) {
            bytes4 retval = IERC721Receiver(to).onERC721Received(msg.sender, from, tokenId, "");
            require(retval == IERC721Receiver.onERC721Received.selector, "bad 721 receiver");
        }
    }
}

contract MockERC1155 {
    mapping(uint256 => mapping(address => uint256)) public balanceOf;

    function mint(address to, uint256 id, uint256 amount) external {
        balanceOf[id][to] += amount;
    }

    function safeTransferFrom(address from, address to, uint256 id, uint256 amount, bytes calldata data) external {
        require(msg.sender == from && balanceOf[id][from] >= amount, "insufficient");
        balanceOf[id][from] -= amount;
        balanceOf[id][to] += amount;
        if (to.code.length > 0) {
            bytes4 retval = IERC1155Receiver(to).onERC1155Received(msg.sender, from, id, amount, data);
            require(retval == IERC1155Receiver.onERC1155Received.selector, "bad 1155 receiver");
        }
    }

    function safeBatchTransferFrom(
        address from,
        address to,
        uint256[] calldata ids,
        uint256[] calldata amounts,
        bytes calldata data
    ) external {
        require(msg.sender == from && ids.length == amounts.length, "bad batch");
        for (uint256 i = 0; i < ids.length; i++) {
            require(balanceOf[ids[i]][from] >= amounts[i], "insufficient");
            balanceOf[ids[i]][from] -= amounts[i];
            balanceOf[ids[i]][to] += amounts[i];
        }
        if (to.code.length > 0) {
            bytes4 retval = IERC1155Receiver(to).onERC1155BatchReceived(msg.sender, from, ids, amounts, data);
            require(retval == IERC1155Receiver.onERC1155BatchReceived.selector, "bad 1155 batch receiver");
        }
    }
}

contract MuseVaultExecAndNFTTest is TestBase {
    MockUSDC usdc;
    MockERC721 nft721;
    MockERC1155 nft1155;
    MuseVault vault;

    address owner = address(0x1001);
    address guardian = address(0x2002);
    address pocket = address(0x3003);
    address sender = address(0x4004);

    uint48 constant DELAY = 48 hours;
    uint128 constant CAP_C = 100e6;
    uint128 constant RATE_R = uint128((uint256(100e6) * 1e12) / 1 days);

    function setUp() public {
        vm.warp(1_700_000_000);
        usdc = new MockUSDC();
        nft721 = new MockERC721();
        nft1155 = new MockERC1155();
        vault = new MuseVault(address(usdc), owner, guardian, pocket, DELAY, 24 hours, CAP_C, RATE_R);
    }

    function test_SupportsERC165AndNFTReceiverInterfaces() public view {
        assertEq(vault.supportsInterface(0x01ffc9a5), true, "ERC-165");
        assertEq(vault.supportsInterface(0x150b7a02), true, "ERC-721 receiver");
        assertEq(vault.supportsInterface(0x4e2312e0), true, "ERC-1155 receiver");
        assertEq(vault.supportsInterface(0xffffffff), false, "Invalid interface");
    }

    function test_ReceiveAndWithdrawERC721ViaQueueExec() public {
        nft721.mint(sender, 777);
        vm.prank(sender);
        nft721.safeTransferFrom(sender, address(vault), 777);
        assertEq(nft721.ownerOf(777), address(vault), "Vault holds ERC-721");

        bytes memory callData = abi.encodeCall(MockERC721.safeTransferFrom, (address(vault), owner, 777));
        bytes32 salt = bytes32(uint256(1));

        vm.prank(owner);
        vault.queueExec(address(nft721), 0, callData, salt);

        // Cannot execute before timelock
        vm.prank(owner);
        vm.expectRevert(MuseVault.TimelockNotReady.selector);
        vault.executeExec(address(nft721), 0, callData, salt);

        // Succeeds after timelock
        vm.warp(block.timestamp + DELAY);
        vm.prank(owner);
        vault.executeExec(address(nft721), 0, callData, salt);
        assertEq(nft721.ownerOf(777), owner, "Owner received ERC-721");
    }

    function test_ReceiveAndBatchReceiveERC1155AndWithdrawViaQueueExec() public {
        nft1155.mint(sender, 1, 10);
        nft1155.mint(sender, 2, 20);

        vm.prank(sender);
        nft1155.safeTransferFrom(sender, address(vault), 1, 4, "");
        assertEq(nft1155.balanceOf(1, address(vault)), 4, "Vault received single ERC-1155");

        uint256[] memory ids = new uint256[](2);
        uint256[] memory amounts = new uint256[](2);
        ids[0] = 1;
        ids[1] = 2;
        amounts[0] = 6;
        amounts[1] = 20;

        vm.prank(sender);
        nft1155.safeBatchTransferFrom(sender, address(vault), ids, amounts, "");
        assertEq(nft1155.balanceOf(1, address(vault)), 10, "Vault received batch id 1");
        assertEq(nft1155.balanceOf(2, address(vault)), 20, "Vault received batch id 2");

        bytes memory callData = abi.encodeCall(MockERC1155.safeTransferFrom, (address(vault), owner, 2, 20, ""));
        bytes32 salt = bytes32(uint256(2));

        vm.prank(owner);
        vault.queueExec(address(nft1155), 0, callData, salt);
        vm.warp(block.timestamp + DELAY);
        vm.prank(owner);
        vault.executeExec(address(nft1155), 0, callData, salt);
        assertEq(nft1155.balanceOf(2, owner), 20, "Owner withdrew ERC-1155");
    }

    function test_PocketCannotCallQueueExecOrExecuteExec() public {
        bytes memory callData = abi.encodeCall(MockERC721.safeTransferFrom, (address(vault), pocket, 1));
        vm.prank(pocket);
        vm.expectRevert(MuseVault.Unauthorized.selector);
        vault.queueExec(address(nft721), 0, callData, bytes32(0));

        vm.prank(pocket);
        vm.expectRevert(MuseVault.Unauthorized.selector);
        vault.executeExec(address(nft721), 0, callData, bytes32(0));
    }

    function test_GuardianFreezeWipesQueuedExec() public {
        nft721.mint(sender, 99);
        vm.prank(sender);
        nft721.safeTransferFrom(sender, address(vault), 99);

        bytes memory callData = abi.encodeCall(MockERC721.safeTransferFrom, (address(vault), owner, 99));
        bytes32 salt = bytes32(uint256(3));

        vm.prank(owner);
        vault.queueExec(address(nft721), 0, callData, salt);

        vm.prank(guardian);
        vault.emergencyFreeze();

        vm.warp(block.timestamp + DELAY);
        vm.prank(owner);
        vm.expectRevert(MuseVault.NotQueued.selector);
        vault.executeExec(address(nft721), 0, callData, salt);
    }

    function test_InvalidTargetsRevert() public {
        vm.startPrank(owner);
        vm.expectRevert(MuseVault.InvalidTarget.selector);
        vault.queueExec(address(0), 0, "", bytes32(0));

        vm.expectRevert(MuseVault.InvalidTarget.selector);
        vault.queueExec(address(vault), 0, "", bytes32(0));
        vm.stopPrank();
    }
}
