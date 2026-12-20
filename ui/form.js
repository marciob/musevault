// Dynamic governance form renderer (custom toggle switches, random salt, live ERC-7730 receipt).

import { OPERATIONS, encodeCalldata, formatUSDC, formatDuration, shortAddr, isAddress } from "./codec.js";

function randomSalt() {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  return "0x" + Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function formatPreviewValue(opKey, param, raw) {
  if (param.type === "bool") return raw ? "Yes" : "No";
  if (param.type === "address" && isAddress(raw)) return shortAddr(raw);
  if (param.name === "amount" && opKey.includes("ERC20") && /^\d+$/.test(String(raw))) {
    return `${formatUSDC(BigInt(raw))} USDC`;
  }
  if ((param.name === "newDelay" || param.name === "newMinDelay") && /^\d+$/.test(String(raw))) {
    return formatDuration(Number(raw));
  }
  if (param.type === "bytes32" && String(raw).length === 66) {
    return `${String(raw).slice(0, 10)}...${String(raw).slice(-6)}`;
  }
  return String(raw ?? "");
}

export function initFormValues(state) {
  const op = OPERATIONS[state.opKey];
  const next = {};
  for (const p of op.params) {
    if (p.name === "to" && state.vault) next[p.name] = state.vault.owner;
    else if (p.name === "erc20" && state.vault) next[p.name] = state.vault.token;
    else next[p.name] = p.defaultVal;
  }
  state.formValues = next;
}

export function renderPreview(state, $) {
  const op = OPERATIONS[state.opKey];
  $("preview-intent").textContent = op.intent;
  const kv = $("preview-kv");
  kv.innerHTML = "";

  for (const p of op.params) {
    const row = document.createElement("div");
    row.className = "kv-row";
    const k = document.createElement("span");
    k.className = "kv-k";
    k.textContent = p.label.replace(/\s*\(.*?\)\s*/g, "");
    const v = document.createElement("span");
    v.className = "kv-v";
    v.textContent = formatPreviewValue(state.opKey, p, state.formValues[p.name]);
    row.append(k, v);
    kv.append(row);
  }

  const delayText = state.vault ? formatDuration(state.vault.timelockDelay) : "configured timelock";
  $("preview-timelock").textContent = op.timelocked
    ? `Executable ${delayText} after queueing. Grace period: 7 days.`
    : "Executes immediately on confirmation.";

  try {
    $("preview-calldata").textContent = encodeCalldata(state.opKey, state.formValues);
    $("submit-btn").disabled = !isAddress(state.vaultAddress);
  } catch (err) {
    $("preview-calldata").textContent = `Incomplete parameters: ${err.message}`;
    $("submit-btn").disabled = true;
  }
}

export function renderFormFields(state, $) {
  const op = OPERATIONS[state.opKey];
  const container = $("dynamic-fields");
  container.innerHTML = "";

  for (const p of op.params) {
    const wrap = document.createElement("div");
    wrap.className = "field";

    if (p.type === "bool") {
      const row = document.createElement("div");
      row.className = "switch-row";
      const lbl = document.createElement("span");
      lbl.textContent = p.label;
      const sw = document.createElement("button");
      sw.type = "button";
      sw.className = "switch-btn";
      sw.setAttribute("role", "switch");
      sw.setAttribute("aria-label", p.label);
      sw.setAttribute("aria-checked", state.formValues[p.name] ? "true" : "false");
      row.addEventListener("click", () => {
        state.formValues[p.name] = !state.formValues[p.name];
        sw.setAttribute("aria-checked", state.formValues[p.name] ? "true" : "false");
        renderPreview(state, $);
      });
      row.append(lbl, sw);
      wrap.append(row);
    } else {
      const head = document.createElement("div");
      head.className = "field-head";
      const lbl = document.createElement("label");
      lbl.htmlFor = `param-${p.name}`;
      lbl.textContent = p.label;
      head.append(lbl);

      const inp = document.createElement("input");
      inp.type = "text";
      inp.id = `param-${p.name}`;
      inp.value = String(state.formValues[p.name] ?? "");
      inp.addEventListener("input", () => {
        state.formValues[p.name] = inp.value;
        renderPreview(state, $);
      });

      if (p.type === "bytes32" && p.name === "salt") {
        const gen = document.createElement("button");
        gen.type = "button";
        gen.className = "mini-btn";
        gen.textContent = "Random salt";
        gen.addEventListener("click", () => {
          const val = randomSalt();
          inp.value = val;
          state.formValues[p.name] = val;
          renderPreview(state, $);
        });
        head.append(gen);
      }
      wrap.append(head, inp);
    }
    container.append(wrap);
  }

  $("submit-btn").textContent = op.buttonLabel;
  renderPreview(state, $);
}
