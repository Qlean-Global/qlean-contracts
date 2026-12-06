// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockQleanBase} from "./helpers/QleanBase.sol";
import {MockVerifier} from "./mocks/MockVerifier.sol";
import {QleanPQAccount} from "../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../src/interfaces/IQleanPQAccount.sol";

/// @notice Fuzz tests for I3, I12, I13 and change-payload parsing (docs/security-model.md).
contract QleanPQAccountFuzzTest is MockQleanBase {
    QleanPQAccountFactory factory;
    QleanPQAccount hybrid;
    QleanPQAccount quantum;
    TestKey k0;
    TestKey k1;
    uint256 walletPk;

    function setUp() public {
        factory = new QleanPQAccountFactory(address(new MockVerifier()));
        k0 = _newKey("k0");
        k1 = _newKey("k1");
        address w;
        (w, walletPk) = makeAddrAndKey("wallet");
        hybrid = _createAccount(factory, address(this), bytes32("h"), w, IQleanPQAccount.Mode.Hybrid, _pair(k0, k1));
        quantum =
            _createAccount(factory, address(this), bytes32("q"), address(0), IQleanPQAccount.Mode.Quantum, _pair(k0, k1));
    }

    /// Random bytes never validate and never revert (I3, I12).
    function testFuzz_RandomSignatureNeverValid(bytes32 hash, bytes calldata sig) public view {
        assertEq(hybrid.isValidSignature(hash, sig), INVALID);
        assertEq(quantum.isValidSignature(hash, sig), INVALID);
        assertEq(hybrid.isValidSignature(abi.encode(hash), sig), INVALID);
    }

    /// A correctly shaped approval with a random PQ signature never validates.
    function testFuzz_RandomPQSigWithRealKeyId(bytes32 hash, bytes32 seed) public view {
        bytes memory pq = new bytes(3688);
        for (uint256 i = 0; i < 3688; i += 32) {
            bytes32 w = keccak256(abi.encode(seed, i));
            for (uint256 j = 0; j < 32 && i + j < 3688; j++) {
                pq[i + j] = w[j];
            }
        }
        bytes memory sig = abi.encodePacked(bytes1(0x01), _keyId(k0), pq);
        assertEq(quantum.isValidSignature(hash, sig), INVALID);
    }

    /// Both EIP-1271 entry points agree for any preimage (I13).
    function testFuzz_EntryPointsAgree(bytes calldata preimage) public view {
        bytes32 h = keccak256(preimage);
        bytes memory sig =
            abi.encodePacked(bytes1(0x01), _keyId(k1), _pqSign(k1, _approvalDigest(address(quantum), h)));
        assertEq(quantum.isValidSignature(h, sig), MAGIC);
        assertEq(quantum.isValidSignature(preimage, sig), LEGACY_MAGIC);
    }

    /// A valid Hybrid approval for random SafeTx fields validates; changing any bound field breaks it.
    function testFuzz_HybridBinding(
        address safe,
        address to,
        uint256 value,
        bytes calldata data,
        uint256 nonce,
        uint8 which
    ) public {
        SafeTx memory t;
        t.to = to;
        t.value = value;
        t.data = data;
        t.nonce = nonce;
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = _hybridApproval(address(hybrid), k0, walletPk, safe, t);
        assertEq(hybrid.isValidSignature(h, sig), MAGIC);

        SafeTx memory u = t;
        which = which % 3;
        if (which == 0) u.to = address(uint160(to) ^ 1);
        else if (which == 1) u.value = value ^ 1;
        else u.nonce = nonce ^ 1;
        assertEq(hybrid.isValidSignature(_safeTxHash(safe, u), sig), INVALID);
    }

    /// Random change payloads either revert or leave the account within bounds (I7, I8).
    function testFuzz_RandomChangePayload(bytes memory change) public {
        bytes memory sig = _pqSign(k0, _changeDigest(address(hybrid), change, hybrid.configNonce()));
        try hybrid.requestChange(change, _keyId(k0), sig) {
            vm.warp(vm.getBlockTimestamp() + 48 hours);
            try hybrid.executeChange(change, 0) {} catch {}
        } catch {}
        uint256 n = hybrid.keyCount();
        assertGe(n, 2);
        assertLe(n, 8);
        if (hybrid.wallet() == address(0)) assertEq(uint8(hybrid.mode()), uint8(IQleanPQAccount.Mode.Quantum));
    }

    /// Structured random changes (valid shapes) keep the account within bounds (I7, I8).
    function testFuzz_StructuredChange(uint8 changeType, bytes32 a, bytes32 b, bool mask) public {
        changeType = changeType % 5;
        if (mask) {
            a = bytes32(uint256(a) & ~uint256(type(uint128).max));
            b = bytes32(uint256(b) & ~uint256(type(uint128).max));
        }
        if (changeType != ADD_KEY) b = bytes32(0);
        if (changeType == SET_WALLET || changeType == SET_VERIFIER) a = bytes32(uint256(uint160(uint256(a))));
        if (changeType == SET_MODE) a = bytes32(uint256(a) % 2);
        bytes memory change = _change(changeType, a, b);
        testFuzz_RandomChangePayload(change);
    }
}
