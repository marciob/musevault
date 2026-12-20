// Minimal JSON-RPC reader and EIP-1193 wallet bridge for Base Mainnet (chainId 8453).

import { VIEW_SELECTORS, decodeAddress, decodeBool, decodeUint, isAddress } from "./codec.js";

export const BASE_CHAIN_ID_HEX = "0x2105"; // 8453
export const DEFAULT_BASE_RPC = "https://mainnet.base.org";

async function rpcCall(rpcUrl, method, params) {
  const res = await fetch(rpcUrl, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params })
  });
  if (!res.ok) throw new Error(`RPC HTTP ${res.status}`);
  const json = await res.json();
  if (json.error) throw new Error(json.error.message || "RPC call failed");
  return json.result;
}

export async function readVaultState(rpcUrl, vaultAddress) {
  if (!isAddress(vaultAddress)) throw new Error("Enter a valid 42-character vault address.");
  const keys = Object.keys(VIEW_SELECTORS);
  const results = await Promise.all(
    keys.map((k) => rpcCall(rpcUrl, "eth_call", [{ to: vaultAddress, data: VIEW_SELECTORS[k] }, "latest"]))
  );
  const raw = Object.fromEntries(keys.map((k, i) => [k, results[i]]));
  return {
    token: decodeAddress(raw.token),
    owner: decodeAddress(raw.owner),
    guardian: decodeAddress(raw.guardian),
    pocket: decodeAddress(raw.pocket),
    frozen: decodeBool(raw.frozen),
    frozenPocket: decodeAddress(raw.frozenPocket),
    guardianArmed: decodeBool(raw.guardianArmed),
    minDelay: decodeUint(raw.minDelay),
    timelockDelay: decodeUint(raw.timelockDelay),
    capacity: decodeUint(raw.capacity),
    refillRatePerSec: decodeUint(raw.refillRatePerSec),
    availableToRefill: decodeUint(raw.availableToRefill),
    epoch: decodeUint(raw.epoch)
  };
}

export async function connectWallet() {
  if (!window.ethereum) {
    throw new Error("No browser wallet detected. Use Copy Safe calldata for Safe or offline signing.");
  }
  const accounts = await window.ethereum.request({ method: "eth_requestAccounts" });
  const chainId = await window.ethereum.request({ method: "eth_chainId" });
  return { account: accounts[0], chainId };
}

export async function sendVaultTx(from, to, data) {
  if (!window.ethereum) {
    throw new Error("No browser wallet connected. Copy Safe calldata instead.");
  }
  const chainId = await window.ethereum.request({ method: "eth_chainId" });
  if (chainId.toLowerCase() !== BASE_CHAIN_ID_HEX) {
    throw new Error(`Wrong network (${chainId}). Switch your wallet to Base Mainnet (8453).`);
  }
  return window.ethereum.request({
    method: "eth_sendTransaction",
    params: [{ from, to, data, value: "0x0" }]
  });
}
