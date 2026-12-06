// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {MockVerifier} from "../mocks/MockVerifier.sol";
import {QleanPQAccount} from "../../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../../src/interfaces/IQleanPQAccount.sol";

/// @notice Symbolic properties for Halmos (`halmos --match-contract QleanPQAccountHalmos`). Forge ignores
///         `check_` functions. Invariant IDs refer to docs/security-model.md.
/// @dev    Not runnable on the Windows dev machine (Halmos needs MSVC to install); executed in CI on Linux.
contract QleanPQAccountHalmos is Test {
    QleanPQAccountFactory factory;
    QleanPQAccount account;
    bytes32 constant SEED0 = bytes32(uint256(0x1111) << 128);
    bytes32 constant ROOT0 = bytes32(uint256(0x2222) << 128);
    bytes32 constant SEED1 = bytes32(uint256(0x3333) << 128);
    bytes32 constant ROOT1 = bytes32(uint256(0x4444) << 128);

    function setUp() public {
        factory = new QleanPQAccountFactory(address(new MockVerifier()));
        IQleanPQAccount.PQKey[] memory keys = new IQleanPQAccount.PQKey[](2);
        keys[0] = IQleanPQAccount.PQKey(SEED0, ROOT0);
        keys[1] = IQleanPQAccount.PQKey(SEED1, ROOT1);
        account = QleanPQAccount(
            factory.createAccount(bytes32("halmos"), address(0xBEEF), IQleanPQAccount.Mode.Hybrid, keys)
        );
    }

    /// I10: nobody can re-initialize an account or initialize the implementation.
    function check_NoReinitialization(address caller, address v, address w, uint8 m, bool impl) public {
        vm.assume(m < 2);
        IQleanPQAccount.PQKey[] memory keys = new IQleanPQAccount.PQKey[](2);
        keys[0] = IQleanPQAccount.PQKey(SEED0, ROOT0);
        keys[1] = IQleanPQAccount.PQKey(SEED1, ROOT1);
        QleanPQAccount target = impl ? QleanPQAccount(factory.implementation()) : account;
        vm.prank(caller);
        try target.initialize(v, w, IQleanPQAccount.Mode(m), keys) {
            assert(false);
        } catch {}
    }

    /// I1/I3: an approval naming an unregistered keyId never yields a magic value, whatever the bytes.
    function check_UnregisteredKeyNeverValid(bytes32 hash, bytes32 keyId, bytes calldata rest) public view {
        vm.assume(keyId != keccak256(abi.encode(SEED0, ROOT0)) && keyId != keccak256(abi.encode(SEED1, ROOT1)));
        bytes memory sig = abi.encodePacked(bytes1(0x01), keyId, rest);
        assert(account.isValidSignature(hash, sig) != bytes4(0x1626ba7e));
    }

    /// I12: isValidSignature never reverts, for any input.
    function check_IsValidSignatureNeverReverts(bytes32 hash, bytes calldata sig) public view {
        try account.isValidSignature(hash, sig) returns (bytes4 r) {
            assert(r == bytes4(0x1626ba7e) || r == bytes4(0xffffffff));
        } catch {
            assert(false);
        }
    }

    /// I4/I9: a successful requestChange strictly increases configNonce; a failed one changes nothing.
    function check_RequestChangeNonce(bytes calldata change, bytes32 keyId, bytes calldata pqSig) public {
        uint256 before = account.configNonce();
        address walletBefore = account.wallet();
        uint256 keysBefore = account.keyCount();
        try account.requestChange(change, keyId, pqSig) {
            assert(account.configNonce() == before + 1);
        } catch {
            assert(account.configNonce() == before);
            assert(account.wallet() == walletBefore);
            assert(account.keyCount() == keysBefore);
        }
    }
}
