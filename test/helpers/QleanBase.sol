// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {QleanPQAccount} from "../../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../../src/interfaces/IQleanPQAccount.sol";

/// @notice Shared helpers. Every digest is re-implemented here independently of the contract so tests
///         catch encoding mistakes on either side.
abstract contract QleanBase is Test {
    struct SafeTx {
        address to;
        uint256 value;
        bytes data;
        uint8 operation;
        uint256 safeTxGas;
        uint256 baseGas;
        uint256 gasPrice;
        address gasToken;
        address refundReceiver;
        uint256 nonce;
    }

    /// @dev skSeed is only meaningful for real C13 keys.
    struct TestKey {
        bytes32 pkSeed;
        bytes32 skSeed;
        bytes32 pkRoot;
    }

    bytes32 internal constant SAFE_DOMAIN_SEPARATOR_TYPEHASH =
        keccak256("EIP712Domain(uint256 chainId,address verifyingContract)");
    bytes32 internal constant SAFE_TX_TYPEHASH = keccak256(
        "SafeTx(address to,uint256 value,bytes data,uint8 operation,uint256 safeTxGas,uint256 baseGas,uint256 gasPrice,address gasToken,address refundReceiver,uint256 nonce)"
    );
    bytes32 internal constant QLEAN_DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 internal constant QLEAN_SAFE_TX_TYPEHASH = keccak256(
        "QleanSafeTx(address safe,address to,uint256 value,bytes data,uint8 operation,uint256 safeTxGas,uint256 baseGas,uint256 gasPrice,address gasToken,address refundReceiver,uint256 nonce)"
    );

    uint8 internal constant ADD_KEY = 0;
    uint8 internal constant REMOVE_KEY = 1;
    uint8 internal constant SET_WALLET = 2;
    uint8 internal constant SET_VERIFIER = 3;
    uint8 internal constant SET_MODE = 4;

    bytes4 internal constant MAGIC = 0x1626ba7e;
    bytes4 internal constant LEGACY_MAGIC = 0x20c13b0b;
    bytes4 internal constant INVALID = 0xffffffff;

    // ───────────────────────── signing (implemented by mock / real bases) ─────────────────────────

    function _newKey(string memory label) internal virtual returns (TestKey memory);
    function _pqSign(TestKey memory key, bytes32 digest) internal virtual returns (bytes memory);

    // ───────────────────────── digests ─────────────────────────

    function _qleanDomain(address account) internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                QLEAN_DOMAIN_TYPEHASH, keccak256("Qlean PQ Account"), keccak256("1"), block.chainid, account
            )
        );
    }

    function _typed(address account, bytes32 structHash) internal view returns (bytes32) {
        return keccak256(abi.encodePacked("\x19\x01", _qleanDomain(account), structHash));
    }

    function _approvalDigest(address account, bytes32 hash) internal view returns (bytes32) {
        return _typed(account, keccak256(abi.encode(keccak256("QleanApproval(bytes32 hash)"), hash)));
    }

    function _changeDigest(address account, bytes memory change, uint256 nonce) internal view returns (bytes32) {
        return _typed(
            account, keccak256(abi.encode(keccak256("QleanChange(bytes32 changeHash,uint256 nonce)"), keccak256(change), nonce))
        );
    }

    function _vetoDigest(address account, bytes32 changeId, uint256 nonce) internal view returns (bytes32) {
        return _typed(account, keccak256(abi.encode(keccak256("QleanVeto(bytes32 changeId,uint256 nonce)"), changeId, nonce)));
    }

    function _safeTxHash(address safe, SafeTx memory t) internal view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(
                SAFE_TX_TYPEHASH,
                t.to,
                t.value,
                keccak256(t.data),
                t.operation,
                t.safeTxGas,
                t.baseGas,
                t.gasPrice,
                t.gasToken,
                t.refundReceiver,
                t.nonce
            )
        );
        bytes32 domain = keccak256(abi.encode(SAFE_DOMAIN_SEPARATOR_TYPEHASH, block.chainid, safe));
        return keccak256(abi.encodePacked(bytes1(0x19), bytes1(0x01), domain, structHash));
    }

    function _walletDigest(address account, address safe, SafeTx memory t) internal view returns (bytes32) {
        return _typed(
            account,
            keccak256(
                abi.encode(
                    QLEAN_SAFE_TX_TYPEHASH,
                    safe,
                    t.to,
                    t.value,
                    keccak256(t.data),
                    t.operation,
                    t.safeTxGas,
                    t.baseGas,
                    t.gasPrice,
                    t.gasToken,
                    t.refundReceiver,
                    t.nonce
                )
            )
        );
    }

    function _encodeSafeTx(address safe, SafeTx memory t) internal pure returns (bytes memory) {
        return abi.encode(
            safe,
            t.to,
            t.value,
            t.data,
            t.operation,
            t.safeTxGas,
            t.baseGas,
            t.gasPrice,
            t.gasToken,
            t.refundReceiver,
            t.nonce
        );
    }

    // ───────────────────────── approvals ─────────────────────────

    function _keyId(TestKey memory k) internal pure returns (bytes32) {
        return keccak256(abi.encode(k.pkSeed, k.pkRoot));
    }

    function _ecdsa(uint256 pk, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        return abi.encodePacked(r, s, v);
    }

    /// @notice Quantum Mode approval: version ‖ keyId ‖ pqSig.
    function _quantumApproval(address account, TestKey memory k, bytes32 safeTxHash)
        internal
        returns (bytes memory)
    {
        return abi.encodePacked(bytes1(0x01), _keyId(k), _pqSign(k, _approvalDigest(account, safeTxHash)));
    }

    /// @notice Hybrid Mode approval: version ‖ keyId ‖ pqSig ‖ walletSig ‖ abi.encode(SafeTx fields).
    function _hybridApproval(address account, TestKey memory k, uint256 walletPk, address safe, SafeTx memory t)
        internal
        returns (bytes memory)
    {
        bytes32 h = _safeTxHash(safe, t);
        return abi.encodePacked(
            _quantumApproval(account, k, h), _ecdsa(walletPk, _walletDigest(account, safe, t)), _encodeSafeTx(safe, t)
        );
    }

    // ───────────────────────── config changes ─────────────────────────

    function _change(uint8 changeType, bytes32 a, bytes32 b) internal pure returns (bytes memory) {
        return abi.encode(uint256(changeType), a, b);
    }

    function _addKeyChange(TestKey memory k) internal pure returns (bytes memory) {
        return _change(ADD_KEY, k.pkSeed, k.pkRoot);
    }

    function _removeKeyChange(TestKey memory k) internal pure returns (bytes memory) {
        return _change(REMOVE_KEY, _keyId(k), bytes32(0));
    }

    function _addrChange(uint8 changeType, address a) internal pure returns (bytes memory) {
        return _change(changeType, bytes32(uint256(uint160(a))), bytes32(0));
    }

    function _modeChange(IQleanPQAccount.Mode m) internal pure returns (bytes memory) {
        return _change(SET_MODE, bytes32(uint256(uint8(m))), bytes32(0));
    }

    function _request(QleanPQAccount account, bytes memory change, TestKey memory signer)
        internal
        returns (bytes32 changeId)
    {
        bytes memory sig = _pqSign(signer, _changeDigest(address(account), change, account.configNonce()));
        changeId = account.requestChange(change, _keyId(signer), sig);
    }

    function _veto(QleanPQAccount account, bytes32 changeId, TestKey memory signer) internal {
        bytes memory sig = _pqSign(signer, _vetoDigest(address(account), changeId, account.configNonce()));
        account.vetoChange(changeId, _keyId(signer), sig);
    }

    // ───────────────────────── deployment ─────────────────────────

    function _pqKeys(TestKey[] memory ks) internal pure returns (IQleanPQAccount.PQKey[] memory out) {
        out = new IQleanPQAccount.PQKey[](ks.length);
        for (uint256 i = 0; i < ks.length; i++) {
            out[i] = IQleanPQAccount.PQKey(ks[i].pkSeed, ks[i].pkRoot);
        }
    }

    function _pair(TestKey memory a, TestKey memory b) internal pure returns (TestKey[] memory ks) {
        ks = new TestKey[](2);
        ks[0] = a;
        ks[1] = b;
    }

    function _createAccount(
        QleanPQAccountFactory factory,
        address creator,
        bytes32 salt,
        address walletAddr,
        IQleanPQAccount.Mode m,
        TestKey[] memory ks
    ) internal returns (QleanPQAccount) {
        vm.prank(creator);
        return QleanPQAccount(factory.createAccount(salt, walletAddr, m, _pqKeys(ks)));
    }
}

/// @notice Mock C13: keys are top-aligned label hashes; signatures are keccak tags (see MockVerifier).
abstract contract MockQleanBase is QleanBase {
    uint256 internal constant HIGH_128 = ~uint256(type(uint128).max);

    function _newKey(string memory label) internal pure override returns (TestKey memory k) {
        k.pkSeed = bytes32(uint256(keccak256(abi.encode("seed", label))) & HIGH_128);
        k.pkRoot = bytes32(uint256(keccak256(abi.encode("root", label))) & HIGH_128);
    }

    function _pqSign(TestKey memory k, bytes32 digest) internal pure override returns (bytes memory) {
        return abi.encodePacked(keccak256(abi.encode(k.pkSeed, k.pkRoot, digest)), new bytes(3688 - 32));
    }
}

/// @notice Real C13 keys and signatures from the pinned upstream signer over FFI (script/ffi/c13.py).
abstract contract RealC13Base is QleanBase {
    function _newKey(string memory label) internal override returns (TestKey memory k) {
        string[] memory cmd = new string[](4);
        cmd[0] = "python";
        cmd[1] = "script/ffi/c13.py";
        cmd[2] = "keygen";
        cmd[3] = vm.toString(keccak256(abi.encode("qlean test key", label)));
        (k.pkSeed, k.skSeed, k.pkRoot) = abi.decode(vm.ffi(cmd), (bytes32, bytes32, bytes32));
    }

    function _pqSign(TestKey memory k, bytes32 digest) internal override returns (bytes memory sig) {
        string[] memory cmd = new string[](7);
        cmd[0] = "python";
        cmd[1] = "script/ffi/c13.py";
        cmd[2] = "sign";
        cmd[3] = vm.toString(k.pkSeed);
        cmd[4] = vm.toString(k.skSeed);
        cmd[5] = vm.toString(k.pkRoot);
        cmd[6] = vm.toString(digest);
        sig = vm.ffi(cmd);
        require(sig.length == 3688, "C13 signature length");
    }
}
