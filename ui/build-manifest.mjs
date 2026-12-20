#!/usr/bin/env node
// Generates a deterministic SHA-256 manifest of the static UI files for IPFS + Sigstore attestation.
// Usage: node ui/build-manifest.mjs [--check]

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const uiDir = path.dirname(fileURLToPath(import.meta.url));
const STATIC_FILES = ["index.html", "tokens.css", "styles.css", "dropdown.js", "form.js", "operations.js", "codec.js", "rpc.js", "fixtures.js", "app.js"];

const entries = {};
for (const file of STATIC_FILES) {
  const buf = fs.readFileSync(path.join(uiDir, file));
  entries[file] = crypto.createHash("sha256").update(buf).digest("hex");
}

const bundleHash = crypto
  .createHash("sha256")
  .update(STATIC_FILES.map((f) => `${f}:${entries[f]}`).join("\n") + "\n")
  .digest("hex");

const manifest = JSON.stringify({ bundleSha256: bundleHash, files: entries }, null, 2) + "\n";
const manifestPath = path.join(uiDir, "manifest.json");

if (process.argv.includes("--check")) {
  const existing = fs.readFileSync(manifestPath, "utf8");
  if (existing !== manifest) {
    console.error("ERROR: ui/manifest.json is out of date. Run `node ui/build-manifest.mjs`.");
    process.exit(1);
  }
  console.log(`OK: Static UI manifest verified (bundleSha256=${bundleHash}).`);
} else {
  fs.writeFileSync(manifestPath, manifest);
  console.log(`Wrote ui/manifest.json (bundleSha256=${bundleHash}).`);
}
