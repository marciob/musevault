// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MuseVaultFactory} from "../contracts/MuseVaultFactory.sol";

interface VmScript {
    function startBroadcast() external;
    function stopBroadcast() external;
}

/// @title DeployMuseVaultFactory
/// @notice Deterministic deployment script for MuseVaultFactory via Foundry's canonical CREATE2 deployer.
/// @dev Usage:
///   forge script script/DeployMuseVaultFactory.s.sol:DeployMuseVaultFactory \
///     --rpc-url https://mainnet.base.org \
///     --broadcast \
///     --verify --verifier sourcify
contract DeployMuseVaultFactory {
    VmScript internal constant vm = VmScript(address(uint160(uint256(keccak256("hevm cheat code")))));

    bytes32 public constant FACTORY_SALT = keccak256("MUSE_VAULT_FACTORY_V1_1");

    function run() external returns (MuseVaultFactory factory) {
        vm.startBroadcast();
        factory = new MuseVaultFactory{salt: FACTORY_SALT}();
        vm.stopBroadcast();
    }
}
