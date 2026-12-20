// Verified MuseVault v1.1 4-byte selectors and ERC-7730 operation descriptors.
// Selectors generated via `forge inspect MuseVault methodIdentifiers --json`.

export const VIEW_SELECTORS = {
  token: "0xfc0c546a",
  owner: "0x8da5cb5b",
  guardian: "0x452a9320",
  pocket: "0xcccef9e2",
  frozen: "0x054f7d9c",
  frozenPocket: "0xc778be62",
  guardianArmed: "0xf9001b9e",
  minDelay: "0xc63c4e9b",
  timelockDelay: "0xeef09bad",
  capacity: "0x5cfc1a51",
  refillRatePerSec: "0x9e5a7325",
  availableToRefill: "0x2372c3f6",
  epoch: "0x900cf0cf"
};

export const EMERGENCY_FREEZE_SELECTOR = "0xf3d4b942";

const SALT_DEFAULT = "0x0000000000000000000000000000000000000000000000000000000000007730";
const BASE_USDC = "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913";

export const OPERATIONS = {
  queueWithdrawERC20: {
    selector: "0x9dc7ec9a",
    label: "Queue ERC-20 withdrawal (queueWithdrawERC20)",
    buttonLabel: "Queue Withdrawal",
    intent: "Queue ERC-20 withdrawal from vault",
    timelocked: true,
    params: [
      { name: "erc20", type: "address", label: "ERC-20 Token", defaultVal: BASE_USDC },
      { name: "to", type: "address", label: "Recipient", defaultVal: "" },
      { name: "amount", type: "uint256", label: "Amount (base units)", defaultVal: "2500000000" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeWithdrawERC20: {
    selector: "0xc52349a1",
    label: "Execute ERC-20 withdrawal (executeWithdrawERC20)",
    buttonLabel: "Execute Withdrawal",
    intent: "Execute queued ERC-20 withdrawal",
    timelocked: false,
    params: [
      { name: "erc20", type: "address", label: "ERC-20 Token", defaultVal: BASE_USDC },
      { name: "to", type: "address", label: "Recipient", defaultVal: "" },
      { name: "amount", type: "uint256", label: "Amount (base units)", defaultVal: "2500000000" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  queueWithdrawETH: {
    selector: "0xdf6dc148",
    label: "Queue ETH withdrawal (queueWithdrawETH)",
    buttonLabel: "Queue ETH Withdrawal",
    intent: "Queue ETH withdrawal from vault",
    timelocked: true,
    params: [
      { name: "to", type: "address", label: "Recipient", defaultVal: "" },
      { name: "amount", type: "uint256", label: "Amount (wei)", defaultVal: "100000000000000000" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeWithdrawETH: {
    selector: "0xcfd07572",
    label: "Execute ETH withdrawal (executeWithdrawETH)",
    buttonLabel: "Execute ETH Withdrawal",
    intent: "Execute queued ETH withdrawal",
    timelocked: false,
    params: [
      { name: "to", type: "address", label: "Recipient", defaultVal: "" },
      { name: "amount", type: "uint256", label: "Amount (wei)", defaultVal: "100000000000000000" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  queueSetPocket: {
    selector: "0xe00e62b3",
    label: "Queue pocket rotation (queueSetPocket)",
    buttonLabel: "Queue Pocket Rotation",
    intent: "Queue agent pocket rotation",
    timelocked: true,
    params: [
      { name: "newPocket", type: "address", label: "New agent pocket", defaultVal: "" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeSetPocket: {
    selector: "0x75c5ad99",
    label: "Execute pocket rotation (executeSetPocket)",
    buttonLabel: "Execute Pocket Rotation",
    intent: "Execute agent pocket rotation",
    timelocked: false,
    params: [
      { name: "newPocket", type: "address", label: "New agent pocket", defaultVal: "" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  queueSetLimits: {
    selector: "0x5d3e1a55",
    label: "Queue budget limit update (queueSetLimits)",
    buttonLabel: "Queue Limit Update",
    intent: "Queue vault budget limit update",
    timelocked: true,
    params: [
      { name: "newCapacity", type: "uint128", label: "New burst capacity (base units)", defaultVal: "100000000" },
      { name: "newRatePerSec", type: "uint128", label: "New refill rate / sec (scaled 1e12)", defaultVal: "1157407407407407" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeSetLimits: {
    selector: "0x493d9d66",
    label: "Execute budget limit update (executeSetLimits)",
    buttonLabel: "Execute Limit Update",
    intent: "Execute vault budget limit update",
    timelocked: false,
    params: [
      { name: "newCapacity", type: "uint128", label: "New burst capacity (base units)", defaultVal: "100000000" },
      { name: "newRatePerSec", type: "uint128", label: "New refill rate / sec (scaled 1e12)", defaultVal: "1157407407407407" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  reduceLimits: {
    selector: "0x4d93e652",
    label: "Reduce limits immediately (reduceLimits)",
    buttonLabel: "Reduce Limits Now",
    intent: "Reduce vault budget limits",
    timelocked: false,
    params: [
      { name: "newCapacity", type: "uint128", label: "New burst capacity (<= current)", defaultVal: "0" },
      { name: "newRatePerSec", type: "uint128", label: "New refill rate / sec (<= current)", defaultVal: "0" }
    ]
  },
  queueUnfreeze: {
    selector: "0x45dd323b",
    label: "Queue vault unfreeze (queueUnfreeze)",
    buttonLabel: "Queue Unfreeze",
    intent: "Queue vault unfreeze",
    timelocked: true,
    params: [
      { name: "rearmGuardian", type: "bool", label: "Re-arm guardian one-shot fuse", defaultVal: true },
      { name: "allowSamePocket", type: "bool", label: "Allow unrotated pocket", defaultVal: false },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeUnfreeze: {
    selector: "0x19d69187",
    label: "Execute vault unfreeze (executeUnfreeze)",
    buttonLabel: "Execute Unfreeze",
    intent: "Execute vault unfreeze",
    timelocked: false,
    params: [
      { name: "rearmGuardian", type: "bool", label: "Re-arm guardian one-shot fuse", defaultVal: true },
      { name: "allowSamePocket", type: "bool", label: "Allow unrotated pocket", defaultVal: false },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  queueSetDelay: {
    selector: "0x2efd3910",
    label: "Queue timelock delay update (queueSetDelay)",
    buttonLabel: "Queue Delay Update",
    intent: "Queue timelock delay update",
    timelocked: true,
    params: [
      { name: "newDelay", type: "uint48", label: "New timelock delay (seconds)", defaultVal: "172800" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeSetDelay: {
    selector: "0x716421af",
    label: "Execute timelock delay update (executeSetDelay)",
    buttonLabel: "Execute Delay Update",
    intent: "Execute timelock delay update",
    timelocked: false,
    params: [
      { name: "newDelay", type: "uint48", label: "New timelock delay (seconds)", defaultVal: "172800" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  queueLockMinDelay: {
    selector: "0xfebb192f",
    label: "Queue minimum delay ratchet (queueLockMinDelay)",
    buttonLabel: "Queue Min Delay Ratchet",
    intent: "Queue permanent minimum timelock ratchet",
    timelocked: true,
    params: [
      { name: "newMinDelay", type: "uint48", label: "New minimum delay (seconds, irreversible)", defaultVal: "172800" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeLockMinDelay: {
    selector: "0x4618657a",
    label: "Execute minimum delay ratchet (executeLockMinDelay)",
    buttonLabel: "Execute Min Delay Ratchet",
    intent: "Execute permanent minimum timelock ratchet",
    timelocked: false,
    params: [
      { name: "newMinDelay", type: "uint48", label: "New minimum delay (seconds, irreversible)", defaultVal: "172800" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  queueSetGuardian: {
    selector: "0x09585b82",
    label: "Queue guardian update (queueSetGuardian)",
    buttonLabel: "Queue Guardian Update",
    intent: "Queue guardian update",
    timelocked: true,
    params: [
      { name: "newGuardian", type: "address", label: "New guardian address", defaultVal: "" },
      { name: "armed", type: "bool", label: "Arm one-shot fuse", defaultVal: true },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeSetGuardian: {
    selector: "0x0fde27df",
    label: "Execute guardian update (executeSetGuardian)",
    buttonLabel: "Execute Guardian Update",
    intent: "Execute guardian update",
    timelocked: false,
    params: [
      { name: "newGuardian", type: "address", label: "New guardian address", defaultVal: "" },
      { name: "armed", type: "bool", label: "Arm one-shot fuse", defaultVal: true },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  queueSetOwner: {
    selector: "0x62a51d81",
    label: "Queue ownership transfer (queueSetOwner)",
    buttonLabel: "Queue Owner Transfer",
    intent: "Queue vault ownership transfer",
    timelocked: true,
    params: [
      { name: "newOwner", type: "address", label: "New owner (Safe or EOA)", defaultVal: "" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeSetOwner: {
    selector: "0xd60c030d",
    label: "Execute ownership transfer (executeSetOwner)",
    buttonLabel: "Execute Owner Transfer",
    intent: "Execute vault ownership transfer",
    timelocked: false,
    params: [
      { name: "newOwner", type: "address", label: "New owner (Safe or EOA)", defaultVal: "" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  cancelAction: {
    selector: "0x781cc3d3",
    label: "Cancel queued action (cancelAction)",
    buttonLabel: "Cancel Queued Action",
    intent: "Cancel queued governance action",
    timelocked: false,
    params: [{ name: "actionId", type: "bytes32", label: "Action ID (bytes32)", defaultVal: "" }]
  },
  refill: {
    selector: "0xca9d07ba",
    label: "Refill agent pocket (refill)",
    buttonLabel: "Refill Pocket",
    intent: "Refill agent pocket from vault",
    timelocked: false,
    params: [{ name: "amount", type: "uint256", label: "Amount (base units)", defaultVal: "10000000" }]
  },
  queueExec: {
    selector: "0xf98895c6",
    label: "Queue arbitrary CALL (queueExec)",
    buttonLabel: "Queue Arbitrary Call",
    intent: "Queue arbitrary CALL from vault (NFT / recovery)",
    timelocked: true,
    params: [
      { name: "to", type: "address", label: "Target contract", defaultVal: "" },
      { name: "value", type: "uint256", label: "ETH value (wei)", defaultVal: "0" },
      { name: "data", type: "bytes", label: "Calldata (0x hex)", defaultVal: "0x" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  },
  executeExec: {
    selector: "0xfce4fdbd",
    label: "Execute arbitrary CALL (executeExec)",
    buttonLabel: "Execute Arbitrary Call",
    intent: "Execute queued arbitrary CALL from vault",
    timelocked: false,
    params: [
      { name: "to", type: "address", label: "Target contract", defaultVal: "" },
      { name: "value", type: "uint256", label: "ETH value (wei)", defaultVal: "0" },
      { name: "data", type: "bytes", label: "Calldata (0x hex)", defaultVal: "0x" },
      { name: "salt", type: "bytes32", label: "Action salt (bytes32)", defaultVal: SALT_DEFAULT }
    ]
  }
};
