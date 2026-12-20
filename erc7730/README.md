# ERC-7730 Clear Signing Descriptors

Typed calldata descriptors for `MuseVault` (`contracts/MuseVault.sol`) formatted according to the [ERC-7730 v1 specification](https://github.com/LedgerHQ/clear-signing-erc7730-registry).

## Files

- `calldata-MuseVault.json` — ERC-7730 descriptor covering all 22 external state-changing functions (`refill`, `emergencyFreeze`, `reduceLimits`, `cancelAction`, and all 9 `queue*`/`execute*` governance pairs).
- `MuseVault.abi.json` — Exact ABI generated via `forge inspect MuseVault abi --json`.

## Before Registry Submission

1. Deploy `MuseVaultFactory` on Base Mainnet (`chainId: 8453`) and verify with Sourcify Exact Match.
2. Add the factory deployment (or canonical vault deployments) under `context.contract.deployments` / `context.contract.factory` in `calldata-MuseVault.json`.
3. Validate with the official `erc7730` CLI (`erc7730 lint erc7730/calldata-MuseVault.json`) and open a PR to `LedgerHQ/clear-signing-erc7730-registry`.
