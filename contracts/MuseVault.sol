// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title MuseVault (v1.1)
/// @notice Minimal, immutable, single-purpose vault designed to sit behind an Owner Safe
///         (Tier 1: 1-of-1 Safe + Candide recovery -> Tier 2/3: 2-of-3 Safe -> v1.1: LeanSphincsSigner PQ).
/// @dev Zero proxy, zero delegatecall, zero selfdestruct.
///      - Fully typed governance functions for genuine ERC-7730 hardware wallet Clear Signing.
///      - Continuous Token Bucket refill (no 2X boundary jump; restricted to pocket || owner).
///      - Mandatory timelock checked against CURRENT timelockDelay on execution (ratchet closes queued txs too).
///      - Atomic One-Shot Emergency Freeze (zeros bucket, wipes queue, disarms guardian; reduceLimits also disarms).
///      - Safe Reset guard: UNFREEZE reverts by default if pocket was not rotated after freeze.
contract MuseVault {
    uint256 public constant SCALE = 1e12;
    uint48 public constant MAX_DELAY = 30 days;
    uint48 public constant GRACE_PERIOD = 7 days;

    address public immutable token; // Primary budget token (e.g., Base USDC 0x833589...)

    address public owner;
    address public guardian;
    address public pocket;
    address public frozenPocket; // Snapshot of pocket when emergencyFreeze() ran

    uint48 public minDelay;      // Monotonic floor: can only increase via queueLockMinDelay
    uint48 public timelockDelay; // Active delay: always >= minDelay && <= MAX_DELAY

    bool public frozen;
    bool public guardianArmed;   // One-shot fuse: prevents compromised guardian deadlock/griefing
    uint64 public epoch;         // O(1) queue invalidation counter

    uint128 public capacity;         // Token bucket burst cap (C)
    uint128 public refillRatePerSec; // Continuous rate (R) scaled by SCALE
    uint256 public scaledAvailable;  // Current bucket level scaled by SCALE
    uint48 public lastUpdated;       // Timestamp of last bucket accrual

    uint256 private _locked = 1;

    // queuedAt[epoch][actionId] = timestamp when queued (0 = not queued)
    // Checking `block.timestamp >= queuedAt + timelockDelay` at execution enforces current ratchet delay.
    mapping(uint64 => mapping(bytes32 => uint48)) public queuedAt;

    error Unauthorized();
    error ZeroAddress();
    error InvalidDelay();
    error InvalidAmount();
    error Frozen();
    error GuardianDisarmed();
    error LimitExceeded();
    error PocketNotRotated();
    error NotQueued();
    error AlreadyQueued();
    error TimelockNotReady();
    error ActionExpired();
    error Reentrancy();
    error TransferFailed();
    error InvalidTarget();
    error CallFailed();

    event Refilled(address indexed caller, address indexed pocket, uint256 amount, uint256 remainingScaled);
    event LimitsReduced(address indexed caller, uint128 newCapacity, uint128 newRatePerSec, bool guardianDisarmed);
    event EmergencyFrozen(address indexed caller, uint64 newEpoch, address frozenPocket, bool guardianDisarmed);
    event ActionQueued(uint64 indexed epoch, bytes32 indexed actionId, uint48 queuedAt);
    event ActionExecuted(uint64 indexed epoch, bytes32 indexed actionId);
    event ActionCancelled(uint64 indexed epoch, bytes32 indexed actionId);

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier onlyOwnerOrGuardian() {
        if (msg.sender != owner && msg.sender != guardian) revert Unauthorized();
        _;
    }

    modifier nonReentrant() {
        if (_locked != 1) revert Reentrancy();
        _locked = 2;
        _;
        _locked = 1;
    }

    constructor(
        address _token,
        address _owner,
        address _guardian,
        address _pocket,
        uint48 _initialDelay,
        uint48 _initialMinDelay,
        uint128 _capacity,
        uint128 _refillRatePerSec
    ) {
        if (_token == address(0) || _owner == address(0)) revert ZeroAddress();
        if (_initialMinDelay > MAX_DELAY || _initialDelay < _initialMinDelay || _initialDelay > MAX_DELAY) {
            revert InvalidDelay();
        }
        token = _token;
        owner = _owner;
        guardian = _guardian;
        pocket = _pocket;
        minDelay = _initialMinDelay;
        timelockDelay = _initialDelay;
        guardianArmed = _guardian != address(0);
        capacity = _capacity;
        refillRatePerSec = _refillRatePerSec;
        scaledAvailable = uint256(_capacity) * SCALE;
        lastUpdated = uint48(block.timestamp);
    }

    receive() external payable {}

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return 0x150b7a02;
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        return 0xf23a6e61;
    }

    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        return 0xbc197c81;
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a5 || interfaceId == 0x150b7a02 || interfaceId == 0x4e2312e0;
    }

    // -------------------------------------------------------------------------
    // 1. Continuous Token Bucket Refill (Restricted to Pocket or Owner)
    // -------------------------------------------------------------------------

    function availableToRefill() public view returns (uint256) {
        if (frozen) return 0;
        return _currentScaledAvailable() / SCALE;
    }

    function _currentScaledAvailable() internal view returns (uint256) {
        uint256 maxScaled = uint256(capacity) * SCALE;
        if (block.timestamp <= lastUpdated) return scaledAvailable > maxScaled ? maxScaled : scaledAvailable;
        uint256 dt = block.timestamp - lastUpdated;
        uint256 accrued = dt * uint256(refillRatePerSec);
        uint256 next = scaledAvailable + accrued;
        return next > maxScaled ? maxScaled : next;
    }

    function _accrue() internal {
        scaledAvailable = _currentScaledAvailable();
        lastUpdated = uint48(block.timestamp);
    }

    function refill(uint256 amount) external nonReentrant {
        if (msg.sender != pocket && msg.sender != owner) revert Unauthorized();
        if (frozen) revert Frozen();
        if (pocket == address(0)) revert ZeroAddress();
        if (amount == 0) revert InvalidAmount();

        _accrue();
        uint256 needed = amount * SCALE;
        if (needed > scaledAvailable) revert LimitExceeded();

        scaledAvailable -= needed;
        _safeTransfer(token, pocket, amount);
        emit Refilled(msg.sender, pocket, amount, scaledAvailable);
    }

    // -------------------------------------------------------------------------
    // 2. Monotonic Emergency Brake (One-Shot Fuse + Bucket Zeroing)
    // -------------------------------------------------------------------------

    function emergencyFreeze() external onlyOwnerOrGuardian {
        if (msg.sender != owner) {
            if (!guardianArmed) revert GuardianDisarmed();
            guardianArmed = false;
        }
        frozen = true;
        frozenPocket = pocket;
        scaledAvailable = 0;
        lastUpdated = uint48(block.timestamp);
        unchecked {
            epoch += 1;
        }
        emit EmergencyFrozen(msg.sender, epoch, frozenPocket, !guardianArmed);
    }

    function reduceLimits(uint128 newCapacity, uint128 newRatePerSec) external onlyOwnerOrGuardian {
        if (msg.sender != owner) {
            if (!guardianArmed) revert GuardianDisarmed();
            guardianArmed = false;
        }
        if (newCapacity > capacity || newRatePerSec > refillRatePerSec) revert LimitExceeded();

        _accrue();
        capacity = newCapacity;
        refillRatePerSec = newRatePerSec;
        uint256 maxScaled = uint256(newCapacity) * SCALE;
        if (scaledAvailable > maxScaled) scaledAvailable = maxScaled;
        emit LimitsReduced(msg.sender, newCapacity, newRatePerSec, !guardianArmed);
    }

    function cancelAction(bytes32 actionId) external onlyOwner {
        if (queuedAt[epoch][actionId] == 0) revert NotQueued();
        delete queuedAt[epoch][actionId];
        emit ActionCancelled(epoch, actionId);
    }

    // -------------------------------------------------------------------------
    // 3. Typed Governance & Withdrawals (ERC-7730 Clear Signing Ready)
    // -------------------------------------------------------------------------

    function _queue(bytes32 actionId) internal returns (bytes32) {
        if (queuedAt[epoch][actionId] != 0) revert AlreadyQueued();
        uint48 ts = uint48(block.timestamp);
        queuedAt[epoch][actionId] = ts;
        emit ActionQueued(epoch, actionId, ts);
        return actionId;
    }

    function _consume(bytes32 actionId) internal {
        uint48 ts = queuedAt[epoch][actionId];
        if (timelockDelay > 0) {
            if (ts == 0) revert NotQueued();
            uint256 eta = uint256(ts) + uint256(timelockDelay);
            if (block.timestamp < eta) revert TimelockNotReady();
            if (block.timestamp > eta + GRACE_PERIOD) revert ActionExpired();
            delete queuedAt[epoch][actionId];
        } else if (ts != 0) {
            delete queuedAt[epoch][actionId];
        }
        emit ActionExecuted(epoch, actionId);
    }

    function queueWithdrawERC20(address erc20, address to, uint256 amount, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("WITHDRAW_ERC20", erc20, to, amount, salt)));
    }

    function executeWithdrawERC20(address erc20, address to, uint256 amount, bytes32 salt) external onlyOwner nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        _consume(keccak256(abi.encode("WITHDRAW_ERC20", erc20, to, amount, salt)));
        _safeTransfer(erc20, to, amount);
    }

    function queueWithdrawETH(address payable to, uint256 amount, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("WITHDRAW_ETH", to, amount, salt)));
    }

    function executeWithdrawETH(address payable to, uint256 amount, bytes32 salt) external onlyOwner nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        _consume(keccak256(abi.encode("WITHDRAW_ETH", to, amount, salt)));
        (bool ok,) = to.call{value: amount}("");
        if (!ok) revert TransferFailed();
    }

    function queueSetOwner(address newOwner, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("SET_OWNER", newOwner, salt)));
    }

    function executeSetOwner(address newOwner, bytes32 salt) external onlyOwner nonReentrant {
        if (newOwner == address(0)) revert ZeroAddress();
        _consume(keccak256(abi.encode("SET_OWNER", newOwner, salt)));
        owner = newOwner;
    }

    function queueSetGuardian(address newGuardian, bool armed, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("SET_GUARDIAN", newGuardian, armed, salt)));
    }

    function executeSetGuardian(address newGuardian, bool armed, bytes32 salt) external onlyOwner nonReentrant {
        _consume(keccak256(abi.encode("SET_GUARDIAN", newGuardian, armed, salt)));
        guardian = newGuardian;
        guardianArmed = newGuardian != address(0) && armed;
    }

    function queueSetPocket(address newPocket, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("SET_POCKET", newPocket, salt)));
    }

    function executeSetPocket(address newPocket, bytes32 salt) external onlyOwner nonReentrant {
        _consume(keccak256(abi.encode("SET_POCKET", newPocket, salt)));
        pocket = newPocket;
    }

    function queueSetLimits(uint128 newCapacity, uint128 newRatePerSec, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("SET_LIMITS", newCapacity, newRatePerSec, salt)));
    }

    function executeSetLimits(uint128 newCapacity, uint128 newRatePerSec, bytes32 salt) external onlyOwner nonReentrant {
        _consume(keccak256(abi.encode("SET_LIMITS", newCapacity, newRatePerSec, salt)));
        _accrue();
        capacity = newCapacity;
        refillRatePerSec = newRatePerSec;
        uint256 maxScaled = uint256(newCapacity) * SCALE;
        if (scaledAvailable > maxScaled) scaledAvailable = maxScaled;
    }

    function queueSetDelay(uint48 newDelay, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("SET_DELAY", newDelay, salt)));
    }

    function executeSetDelay(uint48 newDelay, bytes32 salt) external onlyOwner nonReentrant {
        if (newDelay < minDelay || newDelay > MAX_DELAY) revert InvalidDelay();
        _consume(keccak256(abi.encode("SET_DELAY", newDelay, salt)));
        timelockDelay = newDelay;
    }

    function queueLockMinDelay(uint48 newMinDelay, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("LOCK_MIN_DELAY", newMinDelay, salt)));
    }

    function executeLockMinDelay(uint48 newMinDelay, bytes32 salt) external onlyOwner nonReentrant {
        if (newMinDelay < minDelay || newMinDelay > MAX_DELAY) revert InvalidDelay();
        _consume(keccak256(abi.encode("LOCK_MIN_DELAY", newMinDelay, salt)));
        minDelay = newMinDelay;
        if (timelockDelay < newMinDelay) timelockDelay = newMinDelay;
    }

    function queueUnfreeze(bool rearmGuardian, bool allowSamePocket, bytes32 salt) external onlyOwner returns (bytes32) {
        return _queue(keccak256(abi.encode("UNFREEZE", rearmGuardian, allowSamePocket, salt)));
    }

    function executeUnfreeze(bool rearmGuardian, bool allowSamePocket, bytes32 salt) external onlyOwner nonReentrant {
        _consume(keccak256(abi.encode("UNFREEZE", rearmGuardian, allowSamePocket, salt)));
        if (!allowSamePocket && pocket == frozenPocket) revert PocketNotRotated();
        frozen = false;
        if (rearmGuardian && guardian != address(0)) guardianArmed = true;
        lastUpdated = uint48(block.timestamp);
    }

    /// @notice Escape hatch for NFTs, airdrops, and future token standards.
    /// @dev Strictly CALL (never DELEGATECALL), owner-only, timelock-gated, and wiped by emergencyFreeze().
    function queueExec(address to, uint256 value, bytes calldata data, bytes32 salt)
        external
        onlyOwner
        returns (bytes32)
    {
        if (to == address(0) || to == address(this)) revert InvalidTarget();
        return _queue(keccak256(abi.encode("EXEC", to, value, keccak256(data), salt)));
    }

    function executeExec(address to, uint256 value, bytes calldata data, bytes32 salt)
        external
        onlyOwner
        nonReentrant
        returns (bytes memory result)
    {
        if (to == address(0) || to == address(this)) revert InvalidTarget();
        _consume(keccak256(abi.encode("EXEC", to, value, keccak256(data), salt)));
        bool ok;
        (ok, result) = to.call{value: value}(data);
        if (!ok) revert CallFailed();
    }

    function _safeTransfer(address erc20, address to, uint256 amount) internal {
        (bool ok, bytes memory ret) = erc20.call(abi.encodeWithSelector(0xa9059cbb, to, amount));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert TransferFailed();
    }
}
