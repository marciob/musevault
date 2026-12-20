// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {MuseVault} from "./MuseVault.sol";

/// @title MuseVaultFactory
/// @notice Minimal, immutable CREATE2 factory for deterministic MuseVault deployments.
/// @dev Salt binds (initialOwner, initialPocket, userSalt) and CREATE2 initCodeHash binds all
///      constructor arguments, preventing front-running of counterfactual vault addresses.
///      Zero proxy, zero delegatecall, zero selfdestruct.
contract MuseVaultFactory {
    event VaultCreated(
        address indexed vault,
        address indexed token,
        address indexed initialOwner,
        address initialGuardian,
        address initialPocket,
        bytes32 userSalt,
        bytes32 create2Salt
    );

    /// @notice Computes the CREATE2 salt bound to initialOwner, initialPocket, and userSalt.
    function computeSalt(address initialOwner, address initialPocket, bytes32 userSalt)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(initialOwner, initialPocket, userSalt));
    }

    /// @notice Predicts the deterministic CREATE2 address for a MuseVault with the given parameters.
    function predictVaultAddress(
        address token,
        address initialOwner,
        address initialGuardian,
        address initialPocket,
        uint48 initialDelay,
        uint48 initialMinDelay,
        uint128 capacity,
        uint128 refillRatePerSec,
        bytes32 userSalt
    ) external view returns (address) {
        bytes32 salt = computeSalt(initialOwner, initialPocket, userSalt);
        bytes32 initCodeHash = keccak256(
            abi.encodePacked(
                type(MuseVault).creationCode,
                abi.encode(
                    token,
                    initialOwner,
                    initialGuardian,
                    initialPocket,
                    initialDelay,
                    initialMinDelay,
                    capacity,
                    refillRatePerSec
                )
            )
        );
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), address(this), salt, initCodeHash)))));
    }

    /// @notice Deploys a new immutable MuseVault at its deterministic CREATE2 address.
    function createVault(
        address token,
        address initialOwner,
        address initialGuardian,
        address initialPocket,
        uint48 initialDelay,
        uint48 initialMinDelay,
        uint128 capacity,
        uint128 refillRatePerSec,
        bytes32 userSalt
    ) external returns (MuseVault vault) {
        bytes32 salt = computeSalt(initialOwner, initialPocket, userSalt);
        vault = new MuseVault{salt: salt}(
            token,
            initialOwner,
            initialGuardian,
            initialPocket,
            initialDelay,
            initialMinDelay,
            capacity,
            refillRatePerSec
        );
        emit VaultCreated(address(vault), token, initialOwner, initialGuardian, initialPocket, userSalt, salt);
    }
}
