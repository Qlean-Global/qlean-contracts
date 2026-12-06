// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {IQleanPQAccount} from "./interfaces/IQleanPQAccount.sol";
import {ISphincsVerifier} from "./interfaces/ISphincsVerifier.sol";

/// @title QleanPQAccount
/// @notice Post-quantum owner for canonical Safe v1.3.0 / v1.4.1 / v1.5.0. Approves Safe transactions
///         through EIP-1271 with a SPHINCS- C13 signature from one registered PQ Key and, in Hybrid Mode,
///         an ECDSA signature by the owner's wallet over the Qlean-domain `QleanSafeTx` typed data.
/// @dev    Deployed as EIP-1167 clones by QleanPQAccountFactory. No admin, no upgrades, no outgoing calls
///         other than staticcalls (Verifier, own `hashSafeTx`), never holds ETH. Spec: docs/contracts.md.
contract QleanPQAccount is IQleanPQAccount {
    // ─────────────────────────────── constants ───────────────────────────────

    uint256 public constant MIN_KEYS = 2;
    uint256 public constant MAX_KEYS = 8;
    uint256 public constant CHANGE_DELAY = 48 hours;

    /// @notice Change types. A change is `abi.encode(uint256 changeType, bytes32 a, bytes32 b)`.
    uint8 public constant CHANGE_ADD_KEY = 0; //      a = pkSeed, b = pkRoot
    uint8 public constant CHANGE_REMOVE_KEY = 1; //   a = keyId,  b = 0
    uint8 public constant CHANGE_SET_WALLET = 2; //   a = address, b = 0
    uint8 public constant CHANGE_SET_VERIFIER = 3; // a = address, b = 0
    uint8 public constant CHANGE_SET_MODE = 4; //     a = Mode,   b = 0

    uint8 internal constant SIG_VERSION = 0x01;
    uint256 internal constant PQ_SIG_OFFSET = 33; //        version (1) + keyId (32)
    uint256 internal constant WALLET_SIG_OFFSET = 3721; //  PQ_SIG_OFFSET + 3,688-byte C13 signature
    uint256 internal constant SAFE_TX_OFFSET = 3786; //     WALLET_SIG_OFFSET + 65-byte ECDSA signature
    uint256 internal constant CHANGE_LENGTH = 96;

    bytes4 internal constant MAGIC_VALUE = 0x1626ba7e; // isValidSignature(bytes32,bytes)
    bytes4 internal constant LEGACY_MAGIC_VALUE = 0x20c13b0b; // isValidSignature(bytes,bytes)
    bytes4 internal constant INVALID_SIGNATURE = 0xffffffff;

    bytes32 internal constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 internal constant NAME_HASH = keccak256("Qlean PQ Account");
    bytes32 internal constant VERSION_HASH = keccak256("1");
    bytes32 internal constant APPROVAL_TYPEHASH = keccak256("QleanApproval(bytes32 hash)");
    bytes32 internal constant QLEAN_SAFE_TX_TYPEHASH = keccak256(
        "QleanSafeTx(address safe,address to,uint256 value,bytes data,uint8 operation,uint256 safeTxGas,uint256 baseGas,uint256 gasPrice,address gasToken,address refundReceiver,uint256 nonce)"
    );
    bytes32 internal constant CHANGE_TYPEHASH = keccak256("QleanChange(bytes32 changeHash,uint256 nonce)");
    bytes32 internal constant VETO_TYPEHASH = keccak256("QleanVeto(bytes32 changeId,uint256 nonce)");

    /// @dev Identical in Safe v1.3.0, v1.4.1 and v1.5.0.
    bytes32 internal constant SAFE_DOMAIN_SEPARATOR_TYPEHASH =
        0x47e79534a245952e8b16893a336b85a3d9ea9fa8c573f3d803afb92a79469218;
    bytes32 internal constant SAFE_TX_TYPEHASH = 0xbb8310d486368db6bd6f849402fdd73ad53d316b5a4b2644ad6efe0f941286d8;

    // ─────────────────────────────── storage ───────────────────────────────

    /// @notice The factory allowed to initialize clones (immutable, shared by every clone).
    address public immutable factory;

    bool private _initialized;
    /// @inheritdoc IQleanPQAccount
    address public wallet;
    /// @inheritdoc IQleanPQAccount
    Mode public mode;
    /// @inheritdoc IQleanPQAccount
    address public verifier;
    /// @inheritdoc IQleanPQAccount
    uint256 public configNonce;
    /// @inheritdoc IQleanPQAccount
    mapping(bytes32 changeId => uint256 executeAfter) public pendingChanges;

    bytes32[] private _keyIds;
    mapping(bytes32 keyId => PQKey) private _keys;

    // ─────────────────────────────── setup ───────────────────────────────

    /// @param factory_ The factory that deploys and initializes clones of this implementation.
    constructor(address factory_) {
        factory = factory_;
        _initialized = true; // the implementation itself can never be initialized
    }

    /// @notice Initializes a freshly deployed clone. Callable once, only by the factory.
    function initialize(address verifier_, address wallet_, Mode mode_, PQKey[] calldata keys_) external {
        if (msg.sender != factory) revert OnlyFactory();
        if (_initialized) revert AlreadyInitialized();
        _initialized = true;

        if (keys_.length < MIN_KEYS || keys_.length > MAX_KEYS) revert InvalidKeyCount();
        if (verifier_.code.length == 0) revert InvalidVerifier();
        if (mode_ == Mode.Hybrid && wallet_ == address(0)) revert InvalidWallet();

        verifier = verifier_;
        wallet = wallet_;
        mode = mode_;
        for (uint256 i = 0; i < keys_.length; i++) {
            _addKey(keys_[i].pkSeed, keys_[i].pkRoot);
        }
        emit Initialized(verifier_, wallet_, mode_, _keyIds);
    }

    // ─────────────────────────────── EIP-1271 ───────────────────────────────

    /// @notice EIP-1271 entry point used by Safe v1.5.0.
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4) {
        return _validate(hash, signature) ? MAGIC_VALUE : INVALID_SIGNATURE;
    }

    /// @notice Legacy EIP-1271 entry point used by Safe v1.3.0 and v1.4.1 (`data` hashes to safeTxHash).
    function isValidSignature(bytes calldata data, bytes calldata signature) external view returns (bytes4) {
        return _validate(keccak256(data), signature) ? LEGACY_MAGIC_VALUE : INVALID_SIGNATURE;
    }

    /// @dev Approval layout: version (1) ‖ keyId (32) ‖ C13 sig (3,688)
    ///      [‖ wallet ECDSA sig (65) ‖ abi.encode(safe, to, value, data, operation, safeTxGas, baseGas,
    ///      gasPrice, gasToken, refundReceiver, nonce)]   (bracketed part required in Hybrid Mode).
    function _validate(bytes32 hash, bytes calldata sig) internal view returns (bool) {
        uint256 len = sig.length;
        if (len < WALLET_SIG_OFFSET || uint8(sig[0]) != SIG_VERSION) return false;
        bool hasWalletPart = len > SAFE_TX_OFFSET;
        if (!hasWalletPart && len != WALLET_SIG_OFFSET) return false;

        if (mode == Mode.Hybrid) {
            if (!hasWalletPart) return false;
            if (!_verifyWallet(hash, sig[WALLET_SIG_OFFSET:SAFE_TX_OFFSET], sig[SAFE_TX_OFFSET:])) return false;
        }
        return _verifyPQ(bytes32(sig[1:PQ_SIG_OFFSET]), approvalDigest(hash), sig[PQ_SIG_OFFSET:WALLET_SIG_OFFSET]);
    }

    /// @dev The wallet signs QleanSafeTx; the decoded fields must reproduce Safe's own `hash` (binding check).
    function _verifyWallet(bytes32 hash, bytes calldata walletSig, bytes calldata safeTx) internal view returns (bool) {
        address w = wallet;
        if (w == address(0)) return false;
        try this.hashSafeTx(safeTx) returns (bytes32 safeTxHash, bytes32 walletDigest) {
            if (safeTxHash != hash) return false;
            (address recovered, ECDSA.RecoverError err,) = ECDSA.tryRecover(walletDigest, walletSig);
            return err == ECDSA.RecoverError.NoError && recovered == w;
        } catch {
            return false;
        }
    }

    /// @dev A reverting or malformed Verifier response counts as invalid.
    function _verifyPQ(bytes32 keyId, bytes32 digest, bytes calldata pqSig) internal view returns (bool) {
        PQKey storage key = _keys[keyId];
        bytes32 pkSeed = key.pkSeed;
        if (pkSeed == bytes32(0)) return false;
        try ISphincsVerifier(verifier).verify(pkSeed, key.pkRoot, digest, pqSig) returns (bool ok) {
            return ok;
        } catch {
            return false;
        }
    }

    // ─────────────────────────────── configuration ───────────────────────────────

    /// @notice Requests a configuration change authorized by a registered PQ Key. `SetMode(Quantum)` from
    ///         Hybrid applies immediately; every other change becomes a Pending Change for CHANGE_DELAY.
    function requestChange(bytes calldata change, bytes32 keyId, bytes calldata pqSig)
        external
        returns (bytes32 changeId)
    {
        (uint8 changeType, bytes32 a, bytes32 b) = _decodeChange(change);
        uint256 nonce = configNonce;
        if (!_verifyPQ(keyId, changeDigest(keccak256(change), nonce), pqSig)) revert InvalidPQSignature();
        _checkChange(changeType, a, b);
        configNonce = nonce + 1;
        changeId = computeChangeId(change, nonce);

        if (changeType == CHANGE_SET_MODE && Mode(uint8(uint256(a))) == Mode.Quantum) {
            emit ChangeRequested(changeId, nonce, change, block.timestamp);
            _applyChange(changeType, a, b);
            emit ChangeExecuted(changeId);
            return changeId;
        }

        uint256 executeAfter = block.timestamp + CHANGE_DELAY;
        pendingChanges[changeId] = executeAfter;
        emit ChangeRequested(changeId, nonce, change, executeAfter);
    }

    /// @notice Applies a Pending Change once its delay has passed. Callable by anyone.
    function executeChange(bytes calldata change, uint256 nonce) external {
        bytes32 changeId = computeChangeId(change, nonce);
        uint256 executeAfter = pendingChanges[changeId];
        if (executeAfter == 0) revert UnknownChange();
        // forge-lint: disable-next-line(block-timestamp)
        if (block.timestamp < executeAfter) revert ChangeNotReady(executeAfter); // 48 h delay; seconds of drift are irrelevant
        delete pendingChanges[changeId];

        (uint8 changeType, bytes32 a, bytes32 b) = _decodeChange(change);
        _checkChange(changeType, a, b);
        _applyChange(changeType, a, b);
        emit ChangeExecuted(changeId);
    }

    /// @notice Cancels a Pending Change. Any registered PQ Key may veto.
    function vetoChange(bytes32 changeId, bytes32 keyId, bytes calldata pqSig) external {
        if (pendingChanges[changeId] == 0) revert UnknownChange();
        uint256 nonce = configNonce;
        if (!_verifyPQ(keyId, vetoDigest(changeId, nonce), pqSig)) revert InvalidPQSignature();
        configNonce = nonce + 1;
        delete pendingChanges[changeId];
        emit ChangeVetoed(changeId, keyId);
    }

    /// @dev Strict format check of a change payload (no state access).
    function _decodeChange(bytes calldata change) internal pure returns (uint8 changeType, bytes32 a, bytes32 b) {
        if (change.length != CHANGE_LENGTH) revert InvalidChange();
        (uint256 t, bytes32 a_, bytes32 b_) = abi.decode(change, (uint256, bytes32, bytes32));
        if (t > CHANGE_SET_MODE) revert InvalidChange();
        // forge-lint: disable-next-line(unsafe-typecast)
        changeType = uint8(t); // safe: t <= CHANGE_SET_MODE (4) checked above
        if (changeType != CHANGE_ADD_KEY && b_ != bytes32(0)) revert InvalidChange();
        if (
            (changeType == CHANGE_SET_WALLET || changeType == CHANGE_SET_VERIFIER)
                && uint256(a_) > type(uint160).max
        ) revert InvalidChange();
        if (changeType == CHANGE_SET_MODE && uint256(a_) > uint8(Mode.Quantum)) revert InvalidChange();
        return (changeType, a_, b_);
    }

    /// @dev Semantic validation against current state; run at request time and again at execution.
    function _checkChange(uint8 changeType, bytes32 a, bytes32 b) internal view {
        if (changeType == CHANGE_ADD_KEY) {
            if (!_isCanonical(a) || !_isCanonical(b)) revert InvalidKey();
            if (_keys[computeKeyId(a, b)].pkSeed != bytes32(0)) revert DuplicateKey();
            if (_keyIds.length >= MAX_KEYS) revert InvalidKeyCount();
        } else if (changeType == CHANGE_REMOVE_KEY) {
            if (_keys[a].pkSeed == bytes32(0)) revert UnknownKey();
            if (_keyIds.length <= MIN_KEYS) revert InvalidKeyCount();
        } else if (changeType == CHANGE_SET_WALLET) {
            if (address(uint160(uint256(a))) == address(0) && mode != Mode.Quantum) revert InvalidWallet();
        } else if (changeType == CHANGE_SET_VERIFIER) {
            if (address(uint160(uint256(a))).code.length == 0) revert InvalidVerifier();
        } else {
            Mode target = Mode(uint8(uint256(a)));
            if (target == mode) revert InvalidMode();
            if (target == Mode.Hybrid && wallet == address(0)) revert InvalidWallet();
        }
    }

    function _applyChange(uint8 changeType, bytes32 a, bytes32 b) internal {
        if (changeType == CHANGE_ADD_KEY) {
            _addKey(a, b);
        } else if (changeType == CHANGE_REMOVE_KEY) {
            _removeKey(a);
        } else if (changeType == CHANGE_SET_WALLET) {
            wallet = address(uint160(uint256(a)));
            emit WalletChanged(wallet);
        } else if (changeType == CHANGE_SET_VERIFIER) {
            verifier = address(uint160(uint256(a)));
            emit VerifierChanged(verifier);
        } else {
            mode = Mode(uint8(uint256(a)));
            emit ModeChanged(mode);
        }
    }

    function _addKey(bytes32 pkSeed, bytes32 pkRoot) internal {
        if (!_isCanonical(pkSeed) || !_isCanonical(pkRoot)) revert InvalidKey();
        bytes32 keyId = computeKeyId(pkSeed, pkRoot);
        if (_keys[keyId].pkSeed != bytes32(0)) revert DuplicateKey();
        if (_keyIds.length >= MAX_KEYS) revert InvalidKeyCount();
        _keys[keyId] = PQKey(pkSeed, pkRoot);
        _keyIds.push(keyId);
        emit KeyAdded(keyId);
    }

    function _removeKey(bytes32 keyId) internal {
        uint256 n = _keyIds.length;
        for (uint256 i = 0; i < n; i++) {
            if (_keyIds[i] == keyId) {
                _keyIds[i] = _keyIds[n - 1];
                _keyIds.pop();
                delete _keys[keyId];
                emit KeyRemoved(keyId);
                return;
            }
        }
        revert UnknownKey();
    }

    /// @dev C13 public-key words are non-zero 16-byte values, top-aligned (low 128 bits zero).
    function _isCanonical(bytes32 word) internal pure returns (bool) {
        return word != bytes32(0) && uint256(word) & type(uint128).max == 0;
    }

    // ─────────────────────────────── views ───────────────────────────────

    /// @notice keyId = keccak256(abi.encode(pkSeed, pkRoot)).
    function computeKeyId(bytes32 pkSeed, bytes32 pkRoot) public pure returns (bytes32) {
        return keccak256(abi.encode(pkSeed, pkRoot));
    }

    function computeChangeId(bytes calldata change, uint256 nonce) public pure returns (bytes32) {
        return keccak256(abi.encode(change, nonce));
    }

    function keyCount() external view returns (uint256) {
        return _keyIds.length;
    }

    function keyIds() external view returns (bytes32[] memory) {
        return _keyIds;
    }

    function getKey(bytes32 keyId) external view returns (PQKey memory) {
        return _keys[keyId];
    }

    function domainSeparator() public view returns (bytes32) {
        return keccak256(abi.encode(DOMAIN_TYPEHASH, NAME_HASH, VERSION_HASH, block.chainid, address(this)));
    }

    /// @notice Digest a PQ Key signs to approve a Safe transaction (`hash` = safeTxHash).
    function approvalDigest(bytes32 hash) public view returns (bytes32) {
        return _typedDigest(keccak256(abi.encode(APPROVAL_TYPEHASH, hash)));
    }

    function changeDigest(bytes32 changeHash, uint256 nonce) public view returns (bytes32) {
        return _typedDigest(keccak256(abi.encode(CHANGE_TYPEHASH, changeHash, nonce)));
    }

    function vetoDigest(bytes32 changeId, uint256 nonce) public view returns (bytes32) {
        return _typedDigest(keccak256(abi.encode(VETO_TYPEHASH, changeId, nonce)));
    }

    /// @notice Decodes an ABI-encoded SafeTx and returns Safe's safeTxHash and the QleanSafeTx digest the
    ///         wallet signs. Pure helper; also used internally through a staticcall so malformed input
    ///         cannot make isValidSignature revert.
    function hashSafeTx(bytes calldata safeTx) external view returns (bytes32 safeTxHash, bytes32 walletDigest) {
        (
            address safe,
            address to,
            uint256 value,
            bytes memory data,
            uint8 operation,
            uint256 safeTxGas,
            uint256 baseGas,
            uint256 gasPrice,
            address gasToken,
            address refundReceiver,
            uint256 nonce
        ) = abi.decode(
            safeTx, (address, address, uint256, bytes, uint8, uint256, uint256, uint256, address, address, uint256)
        );
        bytes32 dataHash = keccak256(data);
        bytes32 safeStructHash = keccak256(
            abi.encode(
                SAFE_TX_TYPEHASH,
                to,
                value,
                dataHash,
                operation,
                safeTxGas,
                baseGas,
                gasPrice,
                gasToken,
                refundReceiver,
                nonce
            )
        );
        bytes32 safeDomain = keccak256(abi.encode(SAFE_DOMAIN_SEPARATOR_TYPEHASH, block.chainid, safe));
        safeTxHash = keccak256(abi.encodePacked(bytes1(0x19), bytes1(0x01), safeDomain, safeStructHash));
        walletDigest = _typedDigest(
            keccak256(
                abi.encode(
                    QLEAN_SAFE_TX_TYPEHASH,
                    safe,
                    to,
                    value,
                    dataHash,
                    operation,
                    safeTxGas,
                    baseGas,
                    gasPrice,
                    gasToken,
                    refundReceiver,
                    nonce
                )
            )
        );
    }

    function _typedDigest(bytes32 structHash) internal view returns (bytes32) {
        return keccak256(abi.encodePacked(bytes2(0x1901), domainSeparator(), structHash));
    }
}
