// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {RealC13Base} from "./helpers/QleanBase.sol";
import {SphincsC13Asm} from "../src/vendor/sphincs-minus/SPHINCs-C13Asm.sol";
import {QleanPQAccount} from "../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../src/interfaces/IQleanPQAccount.sol";

/// @notice Real C13 keys and signatures (pinned upstream signer over FFI) against the vendored verifier.
contract RealC13Test is RealC13Base {
    SphincsC13Asm verifier;
    QleanPQAccountFactory factory;
    QleanPQAccount account;
    TestKey k0;
    TestKey k1;
    uint256 walletPk;
    address walletAddr;

    function setUp() public {
        verifier = new SphincsC13Asm();
        factory = new QleanPQAccountFactory(address(verifier));
        k0 = _newKey("real k0");
        k1 = _newKey("real k1");
        (walletAddr, walletPk) = makeAddrAndKey("real wallet");
        account = _createAccount(factory, address(this), bytes32("real"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pair(k0, k1));
    }

    function test_Verifier_AcceptsRealSignature() public {
        bytes32 msgHash = keccak256("qlean real c13");
        bytes memory sig = _pqSign(k0, msgHash);
        assertTrue(verifier.verify(k0.pkSeed, k0.pkRoot, msgHash, sig));
        assertFalse(verifier.verify(k0.pkSeed, k0.pkRoot, keccak256("other"), sig), "other message");
        assertFalse(verifier.verify(k1.pkSeed, k1.pkRoot, msgHash, sig), "other key");
        sig[100] = bytes1(uint8(sig[100]) ^ 0x01);
        assertFalse(verifier.verify(k0.pkSeed, k0.pkRoot, msgHash, sig), "tampered signature");
    }

    function test_Verifier_RevertsOnBadLength() public {
        vm.expectRevert(bytes("Invalid sig length"));
        verifier.verify(k0.pkSeed, k0.pkRoot, bytes32(0), new bytes(3687));
    }

    function testFuzz_Verifier_RandomSignatureNeverVerifies(bytes32 msgHash, bytes32 seed) public view {
        bytes memory sig = new bytes(3688);
        for (uint256 i = 0; i < 3688; i += 32) {
            bytes32 w = keccak256(abi.encode(seed, i));
            for (uint256 j = 0; j < 32 && i + j < 3688; j++) {
                sig[i + j] = w[j];
            }
        }
        assertFalse(verifier.verify(k0.pkSeed, k0.pkRoot, msgHash, sig));
    }

    function test_Account_RealHybridApproval() public {
        SafeTx memory t;
        t.to = makeAddr("recipient");
        t.value = 1 ether;
        address safe = makeAddr("safe");
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = _hybridApproval(address(account), k1, walletPk, safe, t);
        uint256 g = gasleft();
        bytes4 result = account.isValidSignature(h, sig);
        emit log_named_uint("isValidSignature gas (real C13, Hybrid)", g - gasleft());
        assertEq(result, MAGIC);
        sig[50] = bytes1(uint8(sig[50]) ^ 0x80);
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Account_RealConfigChange() public {
        _request(account, _modeChange(IQleanPQAccount.Mode.Quantum), k0);
        assertEq(uint8(account.mode()), uint8(IQleanPQAccount.Mode.Quantum));
    }
}
