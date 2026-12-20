// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IERC1271 {
    function isValidSignature(bytes32 hash, bytes memory signature) external view returns (bytes4);
}

contract MockUSDC {
    string public constant name = "USD Coin";
    string public constant symbol = "USDC";
    string public constant version = "2";
    uint8 public constant decimals = 6;

    bytes32 public immutable DOMAIN_SEPARATOR;
    bytes32 public constant PERMIT_TYPEHASH =
        keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");
    bytes32 public constant TRANSFER_WITH_AUTHORIZATION_TYPEHASH = keccak256(
        "TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => uint256) public nonces;
    mapping(address => mapping(bytes32 => bool)) public authorizationState;

    constructor() {
        DOMAIN_SEPARATOR = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                block.chainid,
                address(this)
            )
        );
    }

    function mint(address to, uint256 amount) external { balanceOf[to] += amount; }
    function approve(address spender, uint256 amount) external returns (bool) { allowance[msg.sender][spender] = amount; return true; }
    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "ERC20: transfer amount exceeds balance");
        balanceOf[msg.sender] -= amount; balanceOf[to] += amount; return true;
    }
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(allowance[from][msg.sender] >= amount, "ERC20: insufficient allowance");
        require(balanceOf[from] >= amount, "ERC20: transfer amount exceeds balance");
        if (allowance[from][msg.sender] != type(uint256).max) allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount; balanceOf[to] += amount; return true;
    }
    function permit(address owner, address spender, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external {
        require(block.timestamp <= deadline, "FiatTokenV2: permit is expired");
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR, keccak256(abi.encode(PERMIT_TYPEHASH, owner, spender, value, nonces[owner]++, deadline))));
        _verifySig(owner, digest, abi.encodePacked(r, s, v));
        allowance[owner][spender] = value;
    }
    function transferWithAuthorization(address from, address to, uint256 value, uint256 validAfter, uint256 validBefore, bytes32 nonce, uint8 v, bytes32 r, bytes32 s) external {
        _transferWithAuthorization(from, to, value, validAfter, validBefore, nonce, abi.encodePacked(r, s, v));
    }
    function transferWithAuthorization(address from, address to, uint256 value, uint256 validAfter, uint256 validBefore, bytes32 nonce, bytes memory signature) external {
        _transferWithAuthorization(from, to, value, validAfter, validBefore, nonce, signature);
    }
    function _transferWithAuthorization(address from, address to, uint256 value, uint256 validAfter, uint256 validBefore, bytes32 nonce, bytes memory signature) internal {
        require(block.timestamp > validAfter, "FiatTokenV2: authorization is not yet valid");
        require(block.timestamp < validBefore, "FiatTokenV2: authorization is expired");
        require(!authorizationState[from][nonce], "FiatTokenV2: authorization is used");
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR, keccak256(abi.encode(TRANSFER_WITH_AUTHORIZATION_TYPEHASH, from, to, value, validAfter, validBefore, nonce))));
        _verifySig(from, digest, signature);
        authorizationState[from][nonce] = true;
        require(balanceOf[from] >= value, "ERC20: transfer amount exceeds balance");
        balanceOf[from] -= value; balanceOf[to] += value;
    }
    function _verifySig(address signer, bytes32 digest, bytes memory sig) internal view {
        if (signer.code.length > 0) {
            (bool ok, bytes memory ret) = signer.staticcall(abi.encodeWithSelector(IERC1271.isValidSignature.selector, digest, sig));
            require(ok && ret.length >= 32 && abi.decode(ret, (bytes4)) == 0x1626ba7e, "InvalidSignature");
        } else {
            require(sig.length == 65, "InvalidSigLength");
            bytes32 r; bytes32 s; uint8 v;
            assembly { r := mload(add(sig, 32)) s := mload(add(sig, 64)) v := byte(0, mload(add(sig, 96))) }
            address recovered = ecrecover(digest, v, r, s);
            require(recovered != address(0) && recovered == signer, "InvalidSignature");
        }
    }
}

contract MockNFT {
    mapping(uint256 => address) public ownerOf;
    mapping(address => mapping(address => bool)) public isApprovedForAll;
    function mint(address to, uint256 id) external { ownerOf[id] = to; }
    function setApprovalForAll(address operator, bool approved) external { isApprovedForAll[msg.sender][operator] = approved; }
    function transferFrom(address from, address to, uint256 id) external {
        require(ownerOf[id] == from, "NotOwner");
        require(msg.sender == from || isApprovedForAll[from][msg.sender], "NotApproved");
        ownerOf[id] = to;
    }
}

contract MockSafeA {
    address public soleOwner;
    mapping(address => bool) public modules;
    constructor(address _soleOwner) { soleOwner = _soleOwner; }
    function initModule(address m) external { require(msg.sender == soleOwner || msg.sender == address(this), "GS026"); modules[m] = true; }
    function disableModule(address m) external { require(msg.sender == address(this) || msg.sender == soleOwner, "GS026"); modules[m] = false; }
    function execTransaction(address to, bytes calldata data) external { require(msg.sender == soleOwner, "GS026"); (bool ok,) = to.call(data); require(ok, "ExecFailed"); }
    function execTransactionFromModule(address to, uint256 value, bytes calldata data, uint8 op) external returns (bool) {
        require(modules[msg.sender], "GS104"); require(op == 0, "DelegateCallNotAllowed");
        (bool ok,) = to.call{value: value}(data); return ok;
    }
}

contract MockZodiacDelay {
    address public owner; address public target;
    mapping(address => bool) public modules;
    uint256 public txCooldown; uint256 public txNonce; uint256 public queueNonce;
    mapping(uint256 => bytes32) public txHash; mapping(uint256 => uint256) public txCreatedAt;
    constructor(address _owner, address _target, address _safeB, uint256 _cooldown) { owner = _owner; target = _target; modules[_safeB] = true; txCooldown = _cooldown; }
    function execTransactionFromModule(address to, uint256 value, bytes calldata data, uint8 op) external returns (bool) {
        require(modules[msg.sender], "NotModule");
        txHash[queueNonce] = keccak256(abi.encodePacked(to, value, data, op));
        txCreatedAt[queueNonce] = block.timestamp; queueNonce++; return true;
    }
    function setTxNonce(uint256 _txNonce) external {
        require(msg.sender == owner, "Ownable: caller is not the owner");
        require(_txNonce > txNonce, "New nonce must be higher than current txNonce");
        require(_txNonce <= queueNonce, "Cannot be higher than queueNonce");
        txNonce = _txNonce;
    }
    function executeNextTx(address to, uint256 value, bytes calldata data, uint8 op) external {
        require(txNonce < queueNonce, "Transaction queue is empty");
        require(block.timestamp - txCreatedAt[txNonce] >= txCooldown, "Transaction is still in cooldown");
        require(txHash[txNonce] == keccak256(abi.encodePacked(to, value, data, op)), "HashMismatch");
        txNonce++; require(MockSafeA(target).execTransactionFromModule(to, value, data, op), "ModuleExecFailed");
    }
}

contract MockAllowanceModule {
    struct Allowance { uint96 amount; uint96 spent; uint16 resetTimeMin; uint32 lastResetMin; uint16 nonce; }
    mapping(address => mapping(address => bool)) public delegates;
    mapping(address => mapping(address => mapping(address => Allowance))) public allowances;
    function addDelegate(address delegate) external { delegates[msg.sender][delegate] = true; }
    function removeDelegate(address delegate, bool removeAllowances, address tokenToClean) external {
        if (removeAllowances && tokenToClean != address(0)) delete allowances[msg.sender][delegate][tokenToClean];
        delegates[msg.sender][delegate] = false;
    }
    function setAllowance(address delegate, address token, uint96 amount, uint16 resetTimeMin) external {
        require(delegates[msg.sender][delegate], "DelegateNotAdded");
        uint32 currentMin = uint32(block.timestamp / 60);
        allowances[msg.sender][delegate][token] = Allowance(amount, 0, resetTimeMin, currentMin, allowances[msg.sender][delegate][token].nonce);
    }
    function executeAllowanceTransfer(MockSafeA safe, address token, address to, uint96 amount) external {
        require(delegates[address(safe)][msg.sender], "NotDelegate");
        Allowance storage a = allowances[address(safe)][msg.sender][token];
        uint32 currentMin = uint32(block.timestamp / 60);
        if (a.resetTimeMin > 0 && a.lastResetMin <= currentMin - a.resetTimeMin) {
            a.spent = 0; a.lastResetMin = currentMin - ((currentMin - a.lastResetMin) % a.resetTimeMin);
        }
        uint96 newSpent = a.spent + amount; require(newSpent <= a.amount, "AllowanceExceeded");
        a.spent = newSpent; a.nonce += 1;
        require(safe.execTransactionFromModule(token, 0, abi.encodeWithSelector(0xa9059cbb, to, amount), 0), "TransferFailed");
    }
}

contract MockRolesGuardianV211 {
    MockSafeA public immutable safeA; address public immutable delay; address public immutable allowanceMod; address public immutable guardian;
    bytes4 constant SET_TX_NONCE_SEL = bytes4(keccak256("setTxNonce(uint256)"));
    bytes4 constant REMOVE_DELEGATE_SEL = bytes4(keccak256("removeDelegate(address,bool,address)"));
    constructor(MockSafeA _safeA, address _delay, address _allowanceMod, address _guardian) { safeA = _safeA; delay = _delay; allowanceMod = _allowanceMod; guardian = _guardian; }
    function execTransactionWithRole(address to, uint256 value, bytes calldata data, uint8 op) external {
        require(msg.sender == guardian, "NotGuardian"); require(value == 0, "SendNotAllowed"); require(op == 0, "DelegateCallNotAllowed");
        require(data.length >= 4, "FunctionNotAllowed"); bytes4 sel = bytes4(data[:4]);
        if (to == delay) require(sel == SET_TX_NONCE_SEL, "FunctionNotAllowed");
        else if (to == allowanceMod) require(sel == REMOVE_DELEGATE_SEL, "FunctionNotAllowed");
        else revert("TargetAddressNotAllowed");
        require(safeA.execTransactionFromModule(to, 0, data, 0), "ModuleExecFailed");
    }
}
