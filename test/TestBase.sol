// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface Vm {
    function addr(uint256 privateKey) external pure returns (address);
    function sign(uint256 privateKey, bytes32 digest) external pure returns (uint8 v, bytes32 r, bytes32 s);
    function prank(address msgSender) external;
    function startPrank(address msgSender) external;
    function stopPrank() external;
    function warp(uint256 newTimestamp) external;
    function deal(address who, uint256 newBalance) external;
    function expectRevert() external;
    function expectRevert(bytes4 revertData) external;
    function expectRevert(bytes calldata revertData) external;
}

abstract contract TestBase {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function assertEq(uint256 a, uint256 b, string memory msg_) internal pure { require(a == b, msg_); }
    function assertEq(address a, address b, string memory msg_) internal pure { require(a == b, msg_); }
    function assertEq(bool a, bool b, string memory msg_) internal pure { require(a == b, msg_); }
    function assertLe(uint256 a, uint256 b, string memory msg_) internal pure { require(a <= b, msg_); }
    function assertTrue(bool cond, string memory msg_) internal pure { require(cond, msg_); }
}
