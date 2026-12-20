// Deterministic UI state fixtures for ?state= verification and offline review.

import { DEFAULT_BASE_RPC } from "./rpc.js";

export const ZERO_ADDR = "0x0000000000000000000000000000000000000000";

export const FIXTURES = {
  default: {
    vaultAddress: "0x742d35Cc6634C0532925a3b844Bc454e44389B1a",
    rpcUrl: DEFAULT_BASE_RPC,
    account: "0x91a48C2e70f3B6A9421D52b02348A812945e3eF0",
    vault: {
      token: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913",
      owner: "0x91a48C2e70f3B6A9421D52b02348A812945e3eF0",
      guardian: "0x200200000000000000000000000000000000881F",
      pocket: "0x300300000000000000000000000000000000a19C",
      frozen: false,
      frozenPocket: ZERO_ADDR,
      guardianArmed: true,
      minDelay: 86400n,
      timelockDelay: 172800n,
      capacity: 100_000_000n,
      refillRatePerSec: 1_157_407_407_407_407n,
      availableToRefill: 72_400_000n,
      epoch: 0n
    }
  },
  frozen: {
    vaultAddress: "0x742d35Cc6634C0532925a3b844Bc454e44389B1a",
    rpcUrl: DEFAULT_BASE_RPC,
    account: "0x91a48C2e70f3B6A9421D52b02348A812945e3eF0",
    vault: {
      token: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913",
      owner: "0x91a48C2e70f3B6A9421D52b02348A812945e3eF0",
      guardian: "0x200200000000000000000000000000000000881F",
      pocket: "0x300300000000000000000000000000000000a19C",
      frozen: true,
      frozenPocket: "0x300300000000000000000000000000000000a19C",
      guardianArmed: false,
      minDelay: 86400n,
      timelockDelay: 172800n,
      capacity: 100_000_000n,
      refillRatePerSec: 1_157_407_407_407_407n,
      availableToRefill: 0n,
      epoch: 1n
    }
  },
  long: {
    vaultAddress: "0x742d35Cc6634C0532925a3b844Bc454e44389B1a",
    rpcUrl: "https://base-mainnet.g.alchemy.com/v2/example-long-custom-endpoint-key-123456",
    account: "0x91a48C2e70f3B6A9421D52b02348A812945e3eF0",
    vault: {
      token: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913",
      owner: "0x91a48C2e70f3B6A9421D52b02348A812945e3eF0",
      guardian: ZERO_ADDR,
      pocket: "0x300300000000000000000000000000000000a19C",
      frozen: false,
      frozenPocket: ZERO_ADDR,
      guardianArmed: false,
      minDelay: 2_592_000n,
      timelockDelay: 2_592_000n,
      capacity: 9_999_999_999_999n,
      refillRatePerSec: 115_740_740_740_740_740n,
      availableToRefill: 9_999_999_999_999n,
      epoch: 12n
    }
  }
};
