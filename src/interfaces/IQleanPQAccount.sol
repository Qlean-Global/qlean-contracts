// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title IQleanPQAccount
/// @notice Post-quantum Safe owner: approves Safe transactions through EIP-1271 with a SPHINCS- C13
///         signature and, in Hybrid Mode, the owner's wallet ECDSA signature. See docs/contracts.md.
interface IQleanPQAccount {
    enum Mode {
        Hybrid,
        Quantum
    }

    /// @dev C13 public key; both words are 16-byte values, top-aligned (low 128 bits zero).
    struct PQKey {
        bytes32 pkSeed;
        bytes32 pkRoot;
    }

    event Initialized(address indexed verifier, address indexed wallet, Mode mode, bytes32[] keyIds);
    event ChangeRequested(bytes32 indexed changeId, uint256 indexed nonce, bytes change, uint256 executeAfter);
    event ChangeExecuted(bytes32 indexed changeId);
    event ChangeVetoed(bytes32 indexed changeId, bytes32 indexed vetoKeyId);
    event KeyAdded(bytes32 indexed keyId);
    event KeyRemoved(bytes32 indexed keyId);
    event WalletChanged(address indexed wallet);
    event VerifierChanged(address indexed verifier);
    event ModeChanged(Mode mode);

    error AlreadyInitialized();
    error OnlyFactory();
    error InvalidKeyCount();
    error InvalidKey();
    error DuplicateKey();
    error UnknownKey();
    error InvalidWallet();
    error InvalidVerifier();
    error InvalidMode();
    error InvalidChange();
    error InvalidPQSignature();
    error UnknownChange();
    error ChangeNotReady(uint256 executeAfter);

    // EIP-1271 (Safe v1.5.0) and legacy EIP-1271 (Safe v1.3.0 / v1.4.1)
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
    function isValidSignature(bytes calldata data, bytes calldata signature) external view returns (bytes4);

    // Configuration changes (PQ-signed only)
    function requestChange(bytes calldata change, bytes32 keyId, bytes calldata pqSig)
        external
        returns (bytes32 changeId);
    function executeChange(bytes calldata change, uint256 nonce) external;
    function vetoChange(bytes32 changeId, bytes32 keyId, bytes calldata pqSig) external;

    // Views
    function wallet() external view returns (address);
    function mode() external view returns (Mode);
    function verifier() external view returns (address);
    function configNonce() external view returns (uint256);
    function keyCount() external view returns (uint256);
    function keyIds() external view returns (bytes32[] memory);
    function getKey(bytes32 keyId) external view returns (PQKey memory);
    function pendingChanges(bytes32 changeId) external view returns (uint256 executeAfter);
    function computeChangeId(bytes calldata change, uint256 nonce) external pure returns (bytes32);
    function domainSeparator() external view returns (bytes32);
    function approvalDigest(bytes32 hash) external view returns (bytes32);
    function changeDigest(bytes32 changeHash, uint256 nonce) external view returns (bytes32);
    function vetoDigest(bytes32 changeId, uint256 nonce) external view returns (bytes32);
    function hashSafeTx(bytes calldata safeTx) external view returns (bytes32 safeTxHash, bytes32 walletDigest);
}
