// Zero-dependency Solidity ABI encoder/decoder and formatters for MuseVault v1.1.

import { OPERATIONS } from "./operations.js";
export { VIEW_SELECTORS, OPERATIONS, EMERGENCY_FREEZE_SELECTOR } from "./operations.js";

export function isAddress(val) {
  return typeof val === "string" && /^0x[0-9a-fA-F]{40}$/.test(val.trim());
}

export function isBytes32(val) {
  return typeof val === "string" && /^0x[0-9a-fA-F]{64}$/.test(val.trim());
}

function encodeWord(type, value) {
  if (type === "address") {
    const clean = String(value || "").trim();
    if (!isAddress(clean)) throw new Error("Invalid address");
    return clean.slice(2).toLowerCase().padStart(64, "0");
  }
  if (type === "bytes32") {
    const clean = String(value || "").trim();
    if (!isBytes32(clean)) throw new Error("Invalid bytes32 hex");
    return clean.slice(2).toLowerCase();
  }
  if (type === "bool") {
    return (value ? "1" : "0").padStart(64, "0");
  }
  if (type.startsWith("uint")) {
    const clean = String(value ?? "").trim().replace(/,/g, "");
    if (!/^\d+$/.test(clean)) throw new Error("Invalid unsigned integer");
    const n = BigInt(clean);
    const bits = BigInt(type.slice(4));
    if (n >= (1n << bits)) throw new Error(`Value exceeds ${type}`);
    return n.toString(16).padStart(64, "0");
  }
  throw new Error(`Unsupported ABI type: ${type}`);
}

function encodeDynamicBytes(value) {
  const clean = String(value ?? "0x").trim();
  if (!/^0x([0-9a-fA-F]{2})*$/.test(clean)) throw new Error("Invalid hex bytes");
  const raw = clean.slice(2).toLowerCase();
  const byteLen = raw.length / 2;
  const lenWord = byteLen.toString(16).padStart(64, "0");
  const paddedLen = Math.ceil(raw.length / 64) * 64;
  return lenWord + raw.padEnd(paddedLen, "0");
}

export function encodeCalldata(opKey, values) {
  const op = OPERATIONS[opKey];
  if (!op) throw new Error(`Unknown operation: ${opKey}`);
  const headWords = [];
  const tailChunks = [];
  let tailByteOffset = op.params.length * 32;

  for (const p of op.params) {
    if (p.type === "bytes") {
      headWords.push(tailByteOffset.toString(16).padStart(64, "0"));
      const encoded = encodeDynamicBytes(values[p.name]);
      tailChunks.push(encoded);
      tailByteOffset += encoded.length / 2;
    } else {
      headWords.push(encodeWord(p.type, values[p.name]));
    }
  }
  return op.selector + headWords.join("") + tailChunks.join("");
}

export function decodeAddress(hex) {
  if (!hex || hex.length < 66) return "0x0000000000000000000000000000000000000000";
  return "0x" + hex.slice(-40);
}

export function decodeUint(hex) {
  if (!hex || hex === "0x") return 0n;
  return BigInt(hex);
}

export function decodeBool(hex) {
  return decodeUint(hex) !== 0n;
}

export function formatUSDC(baseUnits) {
  const n = BigInt(baseUnits || 0n);
  const whole = n / 1_000_000n;
  const frac = (n % 1_000_000n).toString().padStart(6, "0").slice(0, 2);
  return `${whole.toLocaleString("en-US")}.${frac}`;
}

export function formatDuration(seconds) {
  const s = Number(seconds || 0);
  if (s === 0) return "0s";
  if (s % 86400 === 0) return `${s / 86400}d`;
  if (s % 3600 === 0) return `${s / 3600}h`;
  return `${s}s`;
}

export function shortAddr(addr) {
  if (!addr || addr.length < 12) return addr || "";
  return `${addr.slice(0, 6)}...${addr.slice(-4)}`;
}
