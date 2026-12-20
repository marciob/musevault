// Custom keyboard-accessible grouped dropdown menu (zero native <select> chrome).

const GROUPS = [
  { name: "Funds", keys: ["queueWithdrawERC20", "executeWithdrawERC20", "queueWithdrawETH", "executeWithdrawETH", "refill"] },
  { name: "Budget & Limits", keys: ["reduceLimits", "queueSetLimits", "executeSetLimits"] },
  { name: "Timelock & Recovery", keys: ["queueUnfreeze", "executeUnfreeze", "queueSetDelay", "executeSetDelay", "queueLockMinDelay", "executeLockMinDelay", "cancelAction"] },
  { name: "NFTs & Future Standards", keys: ["queueExec", "executeExec"] },
  { name: "Roles", keys: ["queueSetPocket", "executeSetPocket", "queueSetGuardian", "executeSetGuardian", "queueSetOwner", "executeSetOwner"] }
];

export function createOperationDropdown({ root, operations, initialKey, onSelect }) {
  let currentKey = initialKey;
  let open = false;
  let focusIdx = 0;

  const trigger = document.createElement("button");
  trigger.type = "button";
  trigger.className = "dd-trigger";
  trigger.setAttribute("aria-haspopup", "listbox");
  trigger.setAttribute("aria-expanded", "false");

  const triggerMain = document.createElement("span");
  triggerMain.className = "dd-trigger-main";
  const triggerTitle = document.createElement("span");
  triggerTitle.className = "dd-trigger-title";
  const triggerSig = document.createElement("span");
  triggerSig.className = "dd-trigger-sig";
  triggerMain.append(triggerTitle, triggerSig);

  const chevron = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  chevron.setAttribute("viewBox", "0 0 16 16");
  chevron.setAttribute("fill", "none");
  chevron.setAttribute("class", "dd-chevron");
  chevron.innerHTML = '<path d="M4 6l4 4 4-4" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>';
  trigger.append(triggerMain, chevron);

  const menu = document.createElement("div");
  menu.className = "dd-menu";
  menu.setAttribute("role", "listbox");
  menu.hidden = true;

  const optionEls = [];
  for (const group of GROUPS) {
    const heading = document.createElement("div");
    heading.className = "dd-group";
    heading.textContent = group.name;
    menu.append(heading);

    for (const key of group.keys) {
      const op = operations[key];
      if (!op) continue;
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "dd-option";
      btn.setAttribute("role", "option");
      btn.dataset.key = key;

      const left = document.createElement("span");
      const title = document.createElement("span");
      title.className = "dd-opt-title";
      title.textContent = op.intent;
      const sig = document.createElement("span");
      sig.className = "dd-opt-sig";
      sig.textContent = key;
      left.append(title, sig);

      const tag = document.createElement("span");
      tag.className = "dd-opt-tag";
      tag.textContent = op.timelocked ? "Timelocked" : "Immediate";

      btn.append(left, tag);
      btn.addEventListener("click", () => selectKey(key));
      menu.append(btn);
      optionEls.push(btn);
    }
  }

  function syncTrigger() {
    const op = operations[currentKey];
    triggerTitle.textContent = op.intent;
    triggerSig.textContent = currentKey;
    optionEls.forEach((el, idx) => {
      const selected = el.dataset.key === currentKey;
      el.setAttribute("aria-selected", selected ? "true" : "false");
      if (selected) focusIdx = idx;
    });
  }

  function setOpen(next) {
    open = next;
    menu.hidden = !open;
    trigger.setAttribute("aria-expanded", open ? "true" : "false");
    if (open) highlight(focusIdx);
  }

  function highlight(idx) {
    focusIdx = (idx + optionEls.length) % optionEls.length;
    optionEls.forEach((el, i) => el.classList.toggle("focused", i === focusIdx));
    optionEls[focusIdx]?.scrollIntoView({ block: "nearest" });
  }

  function selectKey(key) {
    currentKey = key;
    syncTrigger();
    setOpen(false);
    trigger.focus();
    onSelect(key);
  }

  trigger.addEventListener("click", () => setOpen(!open));
  root.addEventListener("keydown", (e) => {
    if (!open && (e.key === "ArrowDown" || e.key === "Enter" || e.key === " ")) {
      e.preventDefault();
      setOpen(true);
      return;
    }
    if (!open) return;
    if (e.key === "Escape") { e.preventDefault(); setOpen(false); trigger.focus(); }
    else if (e.key === "ArrowDown") { e.preventDefault(); highlight(focusIdx + 1); }
    else if (e.key === "ArrowUp") { e.preventDefault(); highlight(focusIdx - 1); }
    else if (e.key === "Enter") { e.preventDefault(); selectKey(optionEls[focusIdx].dataset.key); }
  });

  document.addEventListener("click", (e) => {
    if (open && !root.contains(e.target)) setOpen(false);
  });

  root.innerHTML = "";
  root.className = "dd";
  root.append(trigger, menu);
  syncTrigger();

  return {
    setValue(key) {
      if (operations[key]) { currentKey = key; syncTrigger(); }
    }
  };
}
