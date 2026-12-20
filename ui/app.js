import { OPERATIONS, EMERGENCY_FREEZE_SELECTOR, encodeCalldata, formatUSDC, formatDuration, shortAddr } from "./codec.js";
import { DEFAULT_BASE_RPC, readVaultState, connectWallet, sendVaultTx } from "./rpc.js";
import { FIXTURES, ZERO_ADDR } from "./fixtures.js";
import { createOperationDropdown } from "./dropdown.js";
import { initFormValues, renderFormFields, renderPreview } from "./form.js";

const state = {
  vaultAddress: "",
  rpcUrl: DEFAULT_BASE_RPC,
  account: "",
  vault: null,
  opKey: "queueWithdrawERC20",
  formValues: {},
  error: "",
  feedback: ""
};

const $ = (id) => document.getElementById(id);

function setBanner(kind, text, showRetry = false) {
  const el = $("banner");
  if (!text) { el.hidden = true; return; }
  el.hidden = false;
  el.className = `banner ${kind}`;
  $("banner-text").textContent = text;
  $("banner-retry").hidden = !showRetry;
}

function renderStatus() {
  const v = state.vault;
  $("vault-tag").textContent = state.vaultAddress
    ? `${shortAddr(state.vaultAddress)} · Base 8453`
    : "No vault loaded · Base 8453";
  $("wallet-btn").textContent = state.account ? shortAddr(state.account) : "Connect Wallet";
  $("rpc-label").textContent = state.rpcUrl.replace(/^https?:\/\//, "").slice(0, 26);
  $("rpc-dot").className = v ? "dot" : "dot off";

  if (!v) {
    $("status-chip").className = "status-chip muted";
    $("status-chip").textContent = "Disconnected";
    $("timelock-meta").textContent = "";
    $("bucket-main").textContent = "No vault selected";
    $("bucket-cap").textContent = "";
    $("bucket-fill").style.width = "0%";
    $("bucket-fill").className = "bucket-fill";
    $("bucket-sub").textContent = "Enter a MuseVault address and Base RPC to inspect onchain state.";
    $("breaker-state").textContent = "Guardian unknown";
    $("freeze-btn").disabled = true;
    $("invariants-section").hidden = true;
    return;
  }

  $("invariants-section").hidden = false;
  $("freeze-btn").disabled = false;

  if (v.frozen) {
    $("status-chip").className = "status-chip frozen";
    $("status-chip").textContent = `Frozen · Epoch ${v.epoch}`;
    $("timelock-meta").textContent = `Timelock ${formatDuration(v.timelockDelay)} · Floor ${formatDuration(v.minDelay)}`;
    setBanner("danger", "Vault frozen. Bucket zeroed and queued actions wiped. Rotate pocket before unfreezing.");
  } else {
    $("status-chip").className = "status-chip";
    $("status-chip").textContent = "Active";
    $("timelock-meta").textContent = `Timelock ${formatDuration(v.timelockDelay)} · Floor ${formatDuration(v.minDelay)}`;
    if (!state.error && !state.feedback) setBanner("", "");
  }

  $("bucket-main").textContent = formatUSDC(v.availableToRefill);
  $("bucket-cap").textContent = `/ ${formatUSDC(v.capacity)} USDC`;
  const pct = v.capacity > 0n ? Number((v.availableToRefill * 100n) / v.capacity) : 0;
  $("bucket-fill").style.width = `${Math.max(0, Math.min(100, pct))}%`;
  $("bucket-fill").className = v.frozen ? "bucket-fill frozen" : "bucket-fill";

  const dailyUnits = (v.refillRatePerSec * 86400n) / 1_000_000_000_000n;
  $("bucket-sub").textContent = `Pocket ${shortAddr(v.pocket)} · Refill rate ${formatUSDC(dailyUnits)} USDC/day`;
  $("breaker-state").textContent = v.guardian === ZERO_ADDR
    ? "No guardian configured"
    : v.guardianArmed
      ? "Guardian fuse armed"
      : "Guardian fuse disarmed";

  $("inv-owner").textContent = v.owner;
  $("inv-pocket").textContent = v.pocket;
  $("inv-guardian").textContent = v.guardian === ZERO_ADDR ? "None configured" : v.guardian;
  $("inv-token").textContent = v.token;
}

async function refreshVault() {
  state.error = "";
  state.feedback = "";
  state.rpcUrl = $("rpc-input").value.trim() || DEFAULT_BASE_RPC;
  state.vaultAddress = $("vault-input").value.trim();

  if (!state.vaultAddress) {
    state.vault = null;
    renderStatus();
    renderPreview(state, $);
    return;
  }

  try {
    state.vault = await readVaultState(state.rpcUrl, state.vaultAddress);
    localStorage.setItem("musevault_rpc", state.rpcUrl);
    localStorage.setItem("musevault_addr", state.vaultAddress);
    setBanner("", "");
    initFormValues(state);
    renderStatus();
    renderFormFields(state, $);
  } catch (err) {
    state.error = `Could not reach Base RPC (${state.rpcUrl}): ${err.message}`;
    setBanner("danger", state.error, true);
    renderStatus();
  }
}

function wireEvents() {
  createOperationDropdown({
    root: $("op-dropdown"),
    operations: OPERATIONS,
    initialKey: state.opKey,
    onSelect: (key) => {
      state.opKey = key;
      initFormValues(state);
      renderFormFields(state, $);
    }
  });

  $("rpc-toggle").addEventListener("click", () => { $("config-bar").hidden = !$("config-bar").hidden; });
  $("load-vault-btn").addEventListener("click", refreshVault);
  $("banner-retry").addEventListener("click", refreshVault);

  $("wallet-btn").addEventListener("click", async () => {
    try {
      const { account } = await connectWallet();
      state.account = account;
      renderStatus();
    } catch (err) {
      setBanner("danger", err.message);
    }
  });

  $("copy-calldata-btn").addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(encodeCalldata(state.opKey, state.formValues));
      state.feedback = "Calldata copied for Safe Transaction Builder.";
      setBanner("ok", state.feedback);
    } catch (err) {
      setBanner("danger", err.message);
    }
  });

  $("submit-btn").addEventListener("click", async () => {
    try {
      const txHash = await sendVaultTx(state.account, state.vaultAddress, encodeCalldata(state.opKey, state.formValues));
      state.feedback = `Transaction broadcast: ${txHash}`;
      setBanner("ok", state.feedback);
    } catch (err) {
      setBanner("danger", err.message);
    }
  });

  $("freeze-btn").addEventListener("click", () => {
    $("freeze-target").textContent = state.vaultAddress || "No vault address loaded";
    $("freeze-modal").hidden = false;
    $("freeze-cancel").focus();
  });
  $("freeze-cancel").addEventListener("click", () => { $("freeze-modal").hidden = true; });
  $("freeze-confirm").addEventListener("click", async () => {
    $("freeze-modal").hidden = true;
    try {
      const txHash = await sendVaultTx(state.account, state.vaultAddress, EMERGENCY_FREEZE_SELECTOR);
      state.feedback = `Emergency freeze broadcast: ${txHash}`;
      setBanner("ok", state.feedback);
    } catch (err) {
      setBanner("danger", err.message);
    }
  });
}

function bootstrap() {
  wireEvents();
  const params = new URLSearchParams(window.location.search);
  const stateParam = params.get("state");

  if (stateParam === "disconnected") {
    $("config-bar").hidden = false;
  } else if (stateParam === "rpc-error") {
    Object.assign(state, FIXTURES.default, { vault: null });
    $("rpc-input").value = state.rpcUrl;
    $("vault-input").value = state.vaultAddress;
    setBanner("danger", `Could not reach Base RPC (${state.rpcUrl}). Check the RPC URL or try again.`, true);
  } else if (stateParam && (FIXTURES[stateParam] || stateParam === "confirm-freeze")) {
    Object.assign(state, FIXTURES[stateParam] || FIXTURES.default);
    $("rpc-input").value = state.rpcUrl;
    $("vault-input").value = state.vaultAddress;
    if (stateParam === "confirm-freeze") {
      $("freeze-target").textContent = state.vaultAddress;
      $("freeze-modal").hidden = false;
    }
  } else {
    state.rpcUrl = params.get("rpc") || localStorage.getItem("musevault_rpc") || DEFAULT_BASE_RPC;
    state.vaultAddress = params.get("vault") || localStorage.getItem("musevault_addr") || "";
    $("rpc-input").value = state.rpcUrl;
    $("vault-input").value = state.vaultAddress;
    if (state.vaultAddress) { refreshVault(); return; }
    $("config-bar").hidden = false;
  }

  initFormValues(state);
  renderStatus();
  renderFormFields(state, $);
}

bootstrap();
