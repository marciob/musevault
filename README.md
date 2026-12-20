# MuseVault

Let Muse hold and spend onchain assets safely. MuseVault is an open-source, immutable smart-contract vault (~360 LOC) that holds tokens and NFTs, funds Muse through a continuous spending limit, and keeps full control with the human owner behind a timelock and kill switch.

![MuseVault Architecture](assets/musevault-architecture.png)

> [!CAUTION]
> Do not store high-value mainnet funds in MuseVault before an independent security audit is complete. The current release (`v1.1`) passes 45 Foundry tests, 6 Halmos symbolic proofs, and 3 Base Mainnet fork tests.

## Why MuseVault

- **Onchain loss bound:** A continuous token bucket limits agent refills to `B0 + C + R * dt` (pocket balance plus burst capacity plus refill rate over time). No 2X period-boundary jump occurs.
- **No guardian deadlock:** Calling `emergencyFreeze()` or `reduceLimits()` consumes the one-shot fuse of the guardian. A compromised guardian cannot block owner recovery.
- **Clear Signing and future assets:** Daily governance uses typed functions with ERC-7730 hardware-wallet descriptors. The vault also accepts ERC-721 and ERC-1155 NFTs and provides an owner-only, timelocked `queueExec` escape hatch for NFTs, airdrops, and future token standards.
- **Auditable in 15 minutes:** One immutable Solidity contract (`contracts/MuseVault.sol`, ~360 LOC, MIT) with zero proxy, zero `DELEGATECALL`, and zero `SELFDESTRUCT`.

## How It Works

1. **Deploy a vault:** The owner deploys an immutable `MuseVault` through `MuseVaultFactory` (`CREATE2`) and funds it with a budget token such as Base USDC.
2. **Agent operates safely:** The AI agent holds a disposable Pocket EOA. The agent calls `refill(amount)` up to the continuous bucket limit and pays merchants directly (for example via x402 / EIP-3009).
3. **Human governs or freezes:** The owner queues withdrawals, pocket rotations, or `queueExec` calls behind a mandatory timelock. If the agent is compromised, the owner or guardian calls `emergencyFreeze()` to zero the bucket and wipe all queued actions.

## Repository Layout

| Path | Contents |
|---|---|
| `contracts/` | `MuseVault.sol` (immutable vault) and `MuseVaultFactory.sol` (`CREATE2` factory) |
| `test/` | 45 Foundry tests (adversarial proofs, 22-attack benchmark, fuzzing, NFT/`queueExec`, factory, Base fork) and 6 Halmos symbolic proofs |
| `script/` | Deterministic Foundry deploy script (`DeployMuseVaultFactory.s.sol`) |
| `erc7730/` | ERC-7730 Clear Signing descriptor (`calldata-MuseVault.json`) and exact ABI |
| `ui/` | 100% static, zero-dependency approval and emergency console with deterministic SHA-256 manifest |

## Quick Start

### 1. Run local Foundry tests (45 tests)

```bash
forge test --no-match-contract BaseMainnetForkTest -vv
```

### 2. Run Halmos symbolic formal verification (6 core invariants)

```bash
uvx halmos --contract MuseVaultFormalTest
```

### 3. Run Base Mainnet fork tests (3 tests)

```bash
forge test --match-contract BaseMainnetForkTest --fork-url https://mainnet.base.org -vv
```

### 4. Preview the static approval UI locally

```bash
python3 -m http.server 4173 --directory ui
```

Open `http://localhost:4173/?state=default` in your browser. To verify the reproducible UI bundle hash, run `node ui/build-manifest.mjs --check`.

## License

MIT. See [LICENSE](LICENSE).
