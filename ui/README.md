# MuseVault Static Approval & Emergency UI

100% static, zero-runtime-dependency approval and emergency console for `MuseVault v1.1`. Designed to be hosted on IPFS/ENS, attested with GitHub Artifact Attestations (Sigstore), and opened exclusively from a saved bookmark — never from links sent by an AI agent.

## Features

- **Zero external runtime dependencies**: pure HTML, CSS, and ES modules (`index.html`, `styles.css`, `codec.js`, `rpc.js`, `app.js`).
- **User-configurable Base RPC**: defaults to `https://mainnet.base.org`; reads all onchain vault state directly via `eth_call`.
- **Emergency Brake**: guarded `emergencyFreeze()` with explicit confirmation naming the target vault and exact consequence.
- **ERC-7730 Clear Signing Preview**: live structured preview of all 21 governance/recovery operations plus raw calldata export for Safe Transaction Builder.

## Local Preview

```bash
python3 -m http.server 8080 --directory ui
# Open http://localhost:8080 (or ?state=default, ?state=frozen, ?state=confirm-freeze, ?state=rpc-error, ?state=long)
```

## Reproducible Build Manifest

```bash
# Regenerate deterministic SHA-256 manifest
node ui/build-manifest.mjs

# Verify no drift (also enforced in CI)
node ui/build-manifest.mjs --check
```
