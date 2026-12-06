// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockQleanBase} from "./helpers/QleanBase.sol";
import {MockVerifier, RevertingVerifier, AcceptAllVerifier} from "./mocks/MockVerifier.sol";
import {QleanPQAccount} from "../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../src/interfaces/IQleanPQAccount.sol";

/// @notice Unit tests with the mock verifier. Invariant IDs refer to docs/security-model.md.
contract QleanPQAccountTest is MockQleanBase {
    MockVerifier verifier;
    QleanPQAccountFactory factory;
    QleanPQAccount account; // Hybrid
    QleanPQAccount quantum; // Quantum, no wallet

    TestKey k0;
    TestKey k1;
    TestKey k2;
    TestKey stranger;
    address walletAddr;
    uint256 walletPk;
    address otherWallet;
    uint256 otherPk;
    address creator = makeAddr("creator");
    address safe = makeAddr("safe");
    SafeTx t;

    function setUp() public {
        verifier = new MockVerifier();
        factory = new QleanPQAccountFactory(address(verifier));
        k0 = _newKey("k0");
        k1 = _newKey("k1");
        k2 = _newKey("k2");
        stranger = _newKey("stranger");
        (walletAddr, walletPk) = makeAddrAndKey("wallet");
        (otherWallet, otherPk) = makeAddrAndKey("other wallet");
        account = _createAccount(factory, creator, bytes32("a"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pair(k0, k1));
        quantum = _createAccount(factory, creator, bytes32("q"), address(0), IQleanPQAccount.Mode.Quantum, _pair(k0, k1));
        t.to = makeAddr("recipient");
        t.value = 1 ether;
        t.data = hex"a9059cbb";
        t.nonce = 7;
    }

    // ───────────────────────────── initialization (I7, I8, I10) ─────────────────────────────

    function test_Initialize_State() public view {
        assertEq(account.wallet(), walletAddr);
        assertEq(uint8(account.mode()), uint8(IQleanPQAccount.Mode.Hybrid));
        assertEq(account.verifier(), address(verifier));
        assertEq(account.keyCount(), 2);
        assertEq(account.keyIds()[0], _keyId(k0));
        assertEq(account.keyIds()[1], _keyId(k1));
        assertEq(account.getKey(_keyId(k1)).pkRoot, k1.pkRoot);
        assertEq(account.configNonce(), 0);
        assertEq(account.factory(), address(factory));
        assertEq(quantum.wallet(), address(0));
    }

    function test_Initialize_OnlyOnce() public {
        vm.prank(address(factory));
        vm.expectRevert(IQleanPQAccount.AlreadyInitialized.selector);
        account.initialize(address(verifier), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(k0, k2)));
    }

    function test_Initialize_OnlyFactory() public {
        vm.expectRevert(IQleanPQAccount.OnlyFactory.selector);
        account.initialize(address(verifier), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(k0, k2)));
    }

    function test_Implementation_CannotBeInitialized() public {
        QleanPQAccount impl = QleanPQAccount(factory.implementation());
        vm.prank(address(factory));
        vm.expectRevert(IQleanPQAccount.AlreadyInitialized.selector);
        impl.initialize(address(verifier), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(k0, k1)));
    }

    function test_Initialize_Rejects_TooFewKeys() public {
        TestKey[] memory one = new TestKey[](1);
        one[0] = k0;
        vm.prank(creator);
        vm.expectRevert(IQleanPQAccount.InvalidKeyCount.selector);
        factory.createAccount(bytes32("x"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(one));
    }

    function test_Initialize_Rejects_TooManyKeys() public {
        TestKey[] memory nine = new TestKey[](9);
        for (uint256 i = 0; i < 9; i++) nine[i] = _newKey(vm.toString(i));
        vm.prank(creator);
        vm.expectRevert(IQleanPQAccount.InvalidKeyCount.selector);
        factory.createAccount(bytes32("x"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(nine));
    }

    function test_Initialize_Rejects_DuplicateKey() public {
        vm.prank(creator);
        vm.expectRevert(IQleanPQAccount.DuplicateKey.selector);
        factory.createAccount(bytes32("x"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(k0, k0)));
    }

    function test_Initialize_Rejects_NonCanonicalKey() public {
        TestKey memory bad = k1;
        bad.pkRoot = bytes32(uint256(bad.pkRoot) | 1);
        vm.prank(creator);
        vm.expectRevert(IQleanPQAccount.InvalidKey.selector);
        factory.createAccount(bytes32("x"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(k0, bad)));
    }

    function test_Initialize_Rejects_ZeroKey() public {
        TestKey memory zero;
        vm.prank(creator);
        vm.expectRevert(IQleanPQAccount.InvalidKey.selector);
        factory.createAccount(bytes32("x"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(k0, zero)));
    }

    function test_Initialize_Rejects_HybridWithoutWallet() public {
        vm.prank(creator);
        vm.expectRevert(IQleanPQAccount.InvalidWallet.selector);
        factory.createAccount(bytes32("x"), address(0), IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(k0, k1)));
    }

    function test_RejectsEther() public {
        vm.deal(address(this), 1 ether);
        (bool ok,) = address(account).call{value: 1}("");
        assertFalse(ok, "account must not accept ETH");
    }

    // ───────────────────────────── EIP-1271 Hybrid (I1, I2, I13) ─────────────────────────────

    function test_Hybrid_ValidApproval() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = _hybridApproval(address(account), k0, walletPk, safe, t);
        assertEq(account.isValidSignature(h, sig), MAGIC);
    }

    function test_Hybrid_AnyRegisteredKey() public {
        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k1, walletPk, safe, t)), MAGIC);
    }

    function test_Legacy_EntryPoint_SameDecision() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = _hybridApproval(address(account), k0, walletPk, safe, t);
        // Safe v1.3.0/1.4.1 pass the EIP-712 preimage; keccak256(data) == safeTxHash.
        bytes memory data = _safePreimage(safe, t);
        assertEq(keccak256(data), h);
        assertEq(account.isValidSignature(data, sig), LEGACY_MAGIC);
        assertEq(account.isValidSignature(bytes("other"), sig), INVALID);
    }

    function test_HashSafeTx_MatchesIndependentImplementation() public view {
        (bytes32 h, bytes32 w) = account.hashSafeTx(_encodeSafeTx(safe, t));
        assertEq(h, _safeTxHash(safe, t));
        assertEq(w, _walletDigest(address(account), safe, t));
        assertEq(account.approvalDigest(h), _approvalDigest(address(account), h));
    }

    function test_Hybrid_Rejects_MissingWalletPart() public {
        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _quantumApproval(address(account), k0, h)), INVALID);
    }

    function test_Hybrid_Rejects_WrongWallet() public {
        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k0, otherPk, safe, t)), INVALID);
    }

    function test_Hybrid_Rejects_FieldsNotMatchingHash() public {
        // Wallet signs (and the approval carries) a different transaction than the one Safe executes.
        bytes32 h = _safeTxHash(safe, t);
        SafeTx memory shown = t;
        shown.to = makeAddr("attacker");
        bytes memory sig = abi.encodePacked(
            _quantumApproval(address(account), k0, h),
            _ecdsa(walletPk, _walletDigest(address(account), safe, shown)),
            _encodeSafeTx(safe, shown)
        );
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Hybrid_Rejects_WalletSigOverOtherFields() public {
        bytes32 h = _safeTxHash(safe, t);
        SafeTx memory other = t;
        other.value = 2 ether;
        bytes memory sig = abi.encodePacked(
            _quantumApproval(address(account), k0, h),
            _ecdsa(walletPk, _walletDigest(address(account), safe, other)),
            _encodeSafeTx(safe, t)
        );
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Hybrid_Rejects_WrongSafeInFields() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = abi.encodePacked(
            _quantumApproval(address(account), k0, h),
            _ecdsa(walletPk, _walletDigest(address(account), makeAddr("other safe"), t)),
            _encodeSafeTx(makeAddr("other safe"), t)
        );
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Hybrid_Rejects_HighS() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes32 wd = _walletDigest(address(account), safe, t);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(walletPk, wd);
        uint256 n = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
        bytes memory malleated = abi.encodePacked(r, bytes32(n - uint256(s)), v == 27 ? uint8(28) : uint8(27));
        bytes memory sig =
            abi.encodePacked(_quantumApproval(address(account), k0, h), malleated, _encodeSafeTx(safe, t));
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Hybrid_Rejects_GarbageSafeTxEncoding() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = abi.encodePacked(
            _quantumApproval(address(account), k0, h), _ecdsa(walletPk, bytes32(0)), hex"deadbeef"
        );
        assertEq(account.isValidSignature(h, sig), INVALID); // must not revert (I12)
    }

    function test_Rejects_WrongVersion() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = _hybridApproval(address(account), k0, walletPk, safe, t);
        sig[0] = 0x02;
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Rejects_BadLengths() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory full = _hybridApproval(address(account), k0, walletPk, safe, t);
        uint256[5] memory lens = [uint256(0), 1, 3720, 3722, 3786];
        for (uint256 i = 0; i < lens.length; i++) {
            bytes memory cut = new bytes(lens[i]);
            for (uint256 j = 0; j < lens[i]; j++) cut[j] = full[j];
            assertEq(account.isValidSignature(h, cut), INVALID);
            assertEq(quantum.isValidSignature(h, cut), INVALID);
        }
    }

    function test_Rejects_UnknownKey() public {
        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), stranger, walletPk, safe, t)), INVALID);
    }

    function test_Rejects_PQSigOverOtherHash() public view {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = abi.encodePacked(
            bytes1(0x01),
            _keyId(k0),
            _pqSign(k0, _approvalDigest(address(account), keccak256("other"))),
            _ecdsa(walletPk, _walletDigest(address(account), safe, t)),
            _encodeSafeTx(safe, t)
        );
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Rejects_ApprovalForOtherAccount() public {
        // Same keys, same wallet, but the digest is bound to `quantum`'s address.
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = _hybridApproval(address(quantum), k0, walletPk, safe, t);
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_Rejects_OtherChain() public {
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = _hybridApproval(address(account), k0, walletPk, safe, t);
        vm.chainId(999);
        assertEq(account.isValidSignature(h, sig), INVALID);
    }

    function test_RevertingVerifier_CountsAsInvalid() public {
        RevertingVerifier rv = new RevertingVerifier();
        _request(account, _addrChange(SET_VERIFIER, address(rv)), k0);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(_addrChange(SET_VERIFIER, address(rv)), 0);
        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k0, walletPk, safe, t)), INVALID);
    }

    // ───────────────────────────── EIP-1271 Quantum ─────────────────────────────

    function test_Quantum_ValidWithoutWallet() public {
        bytes32 h = _safeTxHash(safe, t);
        assertEq(quantum.isValidSignature(h, _quantumApproval(address(quantum), k1, h)), MAGIC);
    }

    function test_Quantum_IgnoresWalletPart() public {
        bytes32 h = _safeTxHash(safe, t);
        assertEq(quantum.isValidSignature(h, _hybridApproval(address(quantum), k1, otherPk, safe, t)), MAGIC);
    }

    function test_Quantum_RejectsWalletOnly() public view {
        // A wallet signature with a garbage PQ part never validates (I3).
        bytes32 h = _safeTxHash(safe, t);
        bytes memory sig = abi.encodePacked(
            bytes1(0x01), _keyId(k0), new bytes(3688), _ecdsa(walletPk, _walletDigest(address(account), safe, t)), _encodeSafeTx(safe, t)
        );
        assertEq(account.isValidSignature(h, sig), INVALID);
        assertEq(quantum.isValidSignature(h, sig), INVALID);
    }

    // ───────────────────────────── configuration (I4-I9) ─────────────────────────────

    function test_AddKey_DelayedThenExecuted() public {
        bytes memory c = _addKeyChange(k2);
        bytes32 id = _request(account, c, k0);
        uint256 at = vm.getBlockTimestamp() + 48 hours;
        assertEq(account.pendingChanges(id), at);
        assertEq(account.configNonce(), 1);

        vm.warp(at - 1);
        vm.expectRevert(abi.encodeWithSelector(IQleanPQAccount.ChangeNotReady.selector, at));
        account.executeChange(c, 0);

        vm.warp(at);
        vm.prank(makeAddr("anyone"));
        account.executeChange(c, 0);
        assertEq(account.keyCount(), 3);
        assertEq(account.pendingChanges(id), 0);

        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k2, walletPk, safe, t)), MAGIC);
    }

    function test_RemoveKey_InvalidatesItsSignatures() public {
        _request(account, _addKeyChange(k2), k0);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(_addKeyChange(k2), 0);

        _request(account, _removeKeyChange(k0), k1);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(_removeKeyChange(k0), 1);
        assertEq(account.keyCount(), 2);

        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k0, walletPk, safe, t)), INVALID);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k1, walletPk, safe, t)), MAGIC);
    }

    function test_RemoveKey_BelowMinimum_Reverts() public {
        bytes memory c = _removeKeyChange(k0);
        bytes memory sig = _pqSign(k1, _changeDigest(address(account), c, 0));
        vm.expectRevert(IQleanPQAccount.InvalidKeyCount.selector);
        account.requestChange(c, _keyId(k1), sig);
    }

    function test_Execution_RechecksConstraints() public {
        // Two removals queued while 3 keys exist: the second one must fail at execution (I7).
        _request(account, _addKeyChange(k2), k0);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(_addKeyChange(k2), 0);

        _request(account, _removeKeyChange(k0), k2);
        _request(account, _removeKeyChange(k1), k2);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(_removeKeyChange(k0), 1);
        vm.expectRevert(IQleanPQAccount.InvalidKeyCount.selector);
        account.executeChange(_removeKeyChange(k1), 2);
        assertEq(account.keyCount(), 2);
    }

    function test_AddKey_AboveMaximum_Reverts() public {
        uint256 nonce;
        for (uint256 i = 0; i < 6; i++) {
            bytes memory c = _addKeyChange(_newKey(string.concat("extra", vm.toString(i))));
            _request(account, c, k0);
            vm.warp(vm.getBlockTimestamp() + 48 hours);
            account.executeChange(c, nonce++);
        }
        assertEq(account.keyCount(), 8);
        bytes memory c9 = _addKeyChange(_newKey("ninth"));
        bytes memory sig = _pqSign(k0, _changeDigest(address(account), c9, nonce));
        vm.expectRevert(IQleanPQAccount.InvalidKeyCount.selector);
        account.requestChange(c9, _keyId(k0), sig);
    }

    function test_Veto_ByAnyKey() public {
        bytes memory c = _addKeyChange(k2);
        bytes32 id = _request(account, c, k0);
        _veto(account, id, k1);
        assertEq(account.pendingChanges(id), 0);
        assertEq(account.configNonce(), 2);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        vm.expectRevert(IQleanPQAccount.UnknownChange.selector);
        account.executeChange(c, 0);
    }

    function test_Veto_AfterDelayButBeforeExecution() public {
        bytes32 id = _request(account, _addKeyChange(k2), k0);
        vm.warp(vm.getBlockTimestamp() + 72 hours);
        _veto(account, id, k1);
        assertEq(account.pendingChanges(id), 0);
    }

    function test_Veto_RequiresRegisteredKey() public {
        bytes32 id = _request(account, _addKeyChange(k2), k0);
        bytes memory sig = _pqSign(stranger, _vetoDigest(address(account), id, 1));
        vm.expectRevert(IQleanPQAccount.InvalidPQSignature.selector);
        account.vetoChange(id, _keyId(stranger), sig);
    }

    function test_Veto_UnknownChange_Reverts() public {
        bytes memory sig = _pqSign(k0, _vetoDigest(address(account), bytes32("nope"), 0));
        vm.expectRevert(IQleanPQAccount.UnknownChange.selector);
        account.vetoChange(bytes32("nope"), _keyId(k0), sig);
    }

    function test_Request_RequiresRegisteredKey() public {
        bytes memory c = _addKeyChange(k2);
        bytes memory sig = _pqSign(stranger, _changeDigest(address(account), c, 0));
        vm.expectRevert(IQleanPQAccount.InvalidPQSignature.selector);
        account.requestChange(c, _keyId(stranger), sig);
    }

    function test_Request_SignatureCannotBeReplayed() public {
        bytes memory c = _addKeyChange(k2);
        bytes memory sig = _pqSign(k0, _changeDigest(address(account), c, 0));
        account.requestChange(c, _keyId(k0), sig);
        vm.expectRevert(IQleanPQAccount.InvalidPQSignature.selector);
        account.requestChange(c, _keyId(k0), sig); // nonce moved on (I9)
    }

    function test_Request_WalletCannotAuthorize() public {
        // An ECDSA signature by the wallet in the PQ slot never authorizes a change (I4).
        bytes memory c = _addKeyChange(k2);
        bytes memory fake = abi.encodePacked(_ecdsa(walletPk, _changeDigest(address(account), c, 0)), new bytes(3688 - 65));
        vm.expectRevert(IQleanPQAccount.InvalidPQSignature.selector);
        account.requestChange(c, _keyId(k0), fake);
    }

    function test_SetMode_Quantum_IsImmediate() public {
        _request(account, _modeChange(IQleanPQAccount.Mode.Quantum), k0);
        assertEq(uint8(account.mode()), uint8(IQleanPQAccount.Mode.Quantum));
        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _quantumApproval(address(account), k0, h)), MAGIC);
    }

    function test_SetMode_Hybrid_IsDelayed() public {
        _request(account, _modeChange(IQleanPQAccount.Mode.Quantum), k0);
        bytes memory back = _modeChange(IQleanPQAccount.Mode.Hybrid);
        _request(account, back, k1);
        assertEq(uint8(account.mode()), uint8(IQleanPQAccount.Mode.Quantum));
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(back, 1);
        assertEq(uint8(account.mode()), uint8(IQleanPQAccount.Mode.Hybrid));
    }

    function test_SetMode_Hybrid_RequiresWallet() public {
        bytes memory c = _modeChange(IQleanPQAccount.Mode.Hybrid);
        bytes memory sig = _pqSign(k0, _changeDigest(address(quantum), c, 0));
        vm.expectRevert(IQleanPQAccount.InvalidWallet.selector);
        quantum.requestChange(c, _keyId(k0), sig);
    }

    function test_SetMode_Same_Reverts() public {
        bytes memory c = _modeChange(IQleanPQAccount.Mode.Hybrid);
        bytes memory sig = _pqSign(k0, _changeDigest(address(account), c, 0));
        vm.expectRevert(IQleanPQAccount.InvalidMode.selector);
        account.requestChange(c, _keyId(k0), sig);
    }

    function test_SetWallet_Delayed() public {
        bytes memory c = _addrChange(SET_WALLET, otherWallet);
        _request(account, c, k0);
        assertEq(account.wallet(), walletAddr);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(c, 0);
        assertEq(account.wallet(), otherWallet);
        bytes32 h = _safeTxHash(safe, t);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k0, otherPk, safe, t)), MAGIC);
        assertEq(account.isValidSignature(h, _hybridApproval(address(account), k0, walletPk, safe, t)), INVALID);
    }

    function test_SetWallet_ZeroInHybrid_Reverts() public {
        bytes memory c = _addrChange(SET_WALLET, address(0));
        bytes memory sig = _pqSign(k0, _changeDigest(address(account), c, 0));
        vm.expectRevert(IQleanPQAccount.InvalidWallet.selector);
        account.requestChange(c, _keyId(k0), sig);
    }

    function test_SetVerifier_DelayedAndProtected() public {
        AcceptAllVerifier evil = new AcceptAllVerifier();
        bytes memory c = _addrChange(SET_VERIFIER, address(evil));
        bytes32 id = _request(account, c, k0);
        assertEq(account.verifier(), address(verifier), "no effect before the delay");
        _veto(account, id, k1);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        vm.expectRevert(IQleanPQAccount.UnknownChange.selector);
        account.executeChange(c, 0);
    }

    function test_SetVerifier_NoCode_Reverts() public {
        bytes memory c = _addrChange(SET_VERIFIER, makeAddr("eoa"));
        bytes memory sig = _pqSign(k0, _changeDigest(address(account), c, 0));
        vm.expectRevert(IQleanPQAccount.InvalidVerifier.selector);
        account.requestChange(c, _keyId(k0), sig);
    }

    function test_InvalidChangeFormats_Revert() public {
        bytes[] memory bad = new bytes[](6);
        bad[0] = abi.encode(uint256(5), bytes32(0), bytes32(0)); // unknown type
        bad[1] = abi.encode(uint256(REMOVE_KEY), _keyId(k0), bytes32(uint256(1))); // non-zero b
        bad[2] = abi.encode(uint256(SET_WALLET), bytes32(type(uint256).max), bytes32(0)); // not an address
        bad[3] = abi.encode(uint256(SET_MODE), bytes32(uint256(2)), bytes32(0)); // unknown mode
        bad[4] = abi.encodePacked(uint256(ADD_KEY), k2.pkSeed); // short
        bad[5] = abi.encodePacked(_addKeyChange(k2), uint8(0)); // long
        for (uint256 i = 0; i < bad.length; i++) {
            vm.expectRevert(IQleanPQAccount.InvalidChange.selector);
            account.requestChange(bad[i], _keyId(k0), new bytes(3688));
        }
    }

    function test_Execute_UnknownChange_Reverts() public {
        vm.expectRevert(IQleanPQAccount.UnknownChange.selector);
        account.executeChange(_addKeyChange(k2), 0);
    }

    function test_Execute_Twice_Reverts() public {
        bytes memory c = _addKeyChange(k2);
        _request(account, c, k0);
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        account.executeChange(c, 0);
        vm.expectRevert(IQleanPQAccount.UnknownChange.selector);
        account.executeChange(c, 0);
    }

    // ───────────────────────────── helpers ─────────────────────────────

    function _safePreimage(address s, SafeTx memory x) internal view returns (bytes memory) {
        bytes32 structHash = keccak256(
            abi.encode(
                SAFE_TX_TYPEHASH,
                x.to,
                x.value,
                keccak256(x.data),
                x.operation,
                x.safeTxGas,
                x.baseGas,
                x.gasPrice,
                x.gasToken,
                x.refundReceiver,
                x.nonce
            )
        );
        bytes32 domain = keccak256(abi.encode(SAFE_DOMAIN_SEPARATOR_TYPEHASH, block.chainid, s));
        return abi.encodePacked(bytes1(0x19), bytes1(0x01), domain, structHash);
    }
}
