// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SafeHarness, ISafeLike, ISafeProxyFactoryLike} from "./helpers/SafeHarness.sol";
import {SphincsC13Asm} from "../src/vendor/sphincs-minus/SPHINCs-C13Asm.sol";
import {QleanPQAccount} from "../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../src/interfaces/IQleanPQAccount.sol";

/// @notice Unmodified canonical Safe (v1.3.0, v1.4.1, v1.5.0) with QleanPQAccount owners. Every PQ
///         signature is a real C13 signature from the pinned upstream signer (FFI, cached in .c13cache/).
abstract contract SafeIntegrationBase is SafeHarness {
    function _singletonSource() internal pure virtual returns (string memory source, string memory name);
    function _factorySource() internal pure virtual returns (string memory source, string memory name);
    function _version() internal pure virtual returns (string memory);

    QleanPQAccountFactory factory;
    address singleton;
    ISafeProxyFactoryLike proxyFactory;

    QleanPQAccount A;
    QleanPQAccount B;
    QleanPQAccount C;
    QleanPQAccount Q; // Quantum Mode, no wallet
    TestKey a0;
    TestKey b0;
    TestKey c0;
    TestKey q0;
    uint256 aPk;
    uint256 bPk;
    uint256 cPk;

    ISafeLike vault; // Personal Vault: [A], threshold 1
    ISafeLike team; // Team Safe: [A, B, C], threshold 2
    ISafeLike qvault; // Personal Vault: [Q], threshold 1
    address recipient = makeAddr("recipient");

    function setUp() public {
        factory = new QleanPQAccountFactory(address(new SphincsC13Asm()));
        (string memory s, string memory n) = _singletonSource();
        singleton = _deploy(_safeArtifact(s, n));
        (s, n) = _factorySource();
        proxyFactory = ISafeProxyFactoryLike(_deploy(_safeArtifact(s, n)));

        address w;
        a0 = _newKey("owner A key 0");
        b0 = _newKey("owner B key 0");
        c0 = _newKey("owner C key 0");
        q0 = _newKey("owner Q key 0");
        (w, aPk) = makeAddrAndKey("wallet A");
        A = _createAccount(factory, w, bytes32("A"), w, IQleanPQAccount.Mode.Hybrid, _pair(a0, _newKey("owner A key 1")));
        (w, bPk) = makeAddrAndKey("wallet B");
        B = _createAccount(factory, w, bytes32("B"), w, IQleanPQAccount.Mode.Hybrid, _pair(b0, _newKey("owner B key 1")));
        (w, cPk) = makeAddrAndKey("wallet C");
        C = _createAccount(factory, w, bytes32("C"), w, IQleanPQAccount.Mode.Hybrid, _pair(c0, _newKey("owner C key 1")));
        Q = _createAccount(
            factory, makeAddr("q creator"), bytes32("Q"), address(0), IQleanPQAccount.Mode.Quantum, _pair(q0, _newKey("owner Q key 1"))
        );

        vault = _newSafe(_list(address(A)), 1, 1);
        team = _newSafe(_list3(address(A), address(B), address(C)), 2, 2);
        qvault = _newSafe(_list(address(Q)), 1, 3);
    }

    // ───────────────────────────── helpers ─────────────────────────────

    function _newSafe(address[] memory owners, uint256 threshold, uint256 salt) internal returns (ISafeLike safe) {
        safe = ISafeLike(proxyFactory.createProxyWithNonce(singleton, _setupData(owners, threshold), salt));
        vm.deal(address(safe), 10 ether);
    }

    function _list(address a) internal pure returns (address[] memory l) {
        l = new address[](1);
        l[0] = a;
    }

    function _list3(address a, address b, address c) internal pure returns (address[] memory l) {
        l = new address[](3);
        l[0] = a;
        l[1] = b;
        l[2] = c;
    }

    function _transfer(ISafeLike safe, uint256 amount) internal view returns (SafeTx memory t) {
        t.to = recipient;
        t.value = amount;
        t.nonce = safe.nonce();
    }

    function _hybrid(QleanPQAccount acct, TestKey memory k, uint256 pk, ISafeLike safe, SafeTx memory t)
        internal
        returns (SigEntry memory)
    {
        return SigEntry(address(acct), true, _hybridApproval(address(acct), k, pk, address(safe), t));
    }

    function _quantum(QleanPQAccount acct, TestKey memory k, ISafeLike safe, SafeTx memory t)
        internal
        returns (SigEntry memory)
    {
        return SigEntry(address(acct), true, _quantumApproval(address(acct), k, _safeTxHash(address(safe), t)));
    }

    function _eoa(address owner, uint256 pk, ISafeLike safe, SafeTx memory t) internal view returns (SigEntry memory) {
        return SigEntry(owner, false, _ecdsa(pk, _safeTxHash(address(safe), t)));
    }

    function _execMeasured(ISafeLike safe, SafeTx memory t, bytes memory sigs, string memory label) internal {
        uint256 g = gasleft();
        assertTrue(_exec(safe, t, sigs), "execTransaction");
        emit log_named_uint(string.concat(label, " execution gas (excl. calldata/intrinsic)"), g - gasleft());
        emit log_named_uint(string.concat(label, " signatures bytes"), sigs.length);
    }

    function _selfCall(ISafeLike safe, bytes memory data) internal view returns (SafeTx memory t) {
        t.to = address(safe);
        t.data = data;
        t.nonce = safe.nonce();
    }

    function _prevOwner(ISafeLike safe, address owner) internal view returns (address) {
        address[] memory o = safe.getOwners();
        for (uint256 i = 0; i < o.length; i++) {
            if (o[i] == owner) return i == 0 ? SENTINEL : o[i - 1];
        }
        revert("not an owner");
    }

    // ───────────────────────────── tests ─────────────────────────────

    function test_UnmodifiedRelease() public view {
        assertEq(team.VERSION(), _version());
        assertEq(team.getThreshold(), 2);
        assertTrue(team.isOwner(address(A)) && team.isOwner(address(B)) && team.isOwner(address(C)));
        SafeTx memory t = _transfer(team, 1);
        bytes32 h = team.getTransactionHash(
            t.to, t.value, t.data, t.operation, t.safeTxGas, t.baseGas, t.gasPrice, t.gasToken, t.refundReceiver, t.nonce
        );
        assertEq(h, _safeTxHash(address(team), t), "safeTxHash matches Qlean/independent implementation");
    }

    function test_PersonalVault_Hybrid() public {
        SafeTx memory t = _transfer(vault, 1 ether);
        _execMeasured(vault, t, _pack(_one(_hybrid(A, a0, aPk, vault, t))), "1-of-1 Hybrid");
        assertEq(recipient.balance, 1 ether);
        assertEq(vault.nonce(), 1);
    }

    function test_TeamSafe_TwoOfThree_Hybrid() public {
        SafeTx memory t = _transfer(team, 2 ether);
        bytes memory sigs = _pack(_two(_hybrid(A, a0, aPk, team, t), _hybrid(C, c0, cPk, team, t)));
        _execMeasured(team, t, sigs, "2-of-3 Hybrid");
        assertEq(recipient.balance, 2 ether);
    }

    function test_TeamSafe_BelowThreshold_Reverts() public {
        SafeTx memory t = _transfer(team, 2 ether);
        bytes memory sigs = _pack(_one(_hybrid(A, a0, aPk, team, t)));
        vm.expectRevert();
        _exec(team, t, sigs);
        assertEq(team.nonce(), 0);
    }

    function test_TamperedApproval_Reverts() public {
        SafeTx memory t = _transfer(team, 2 ether);
        SigEntry memory a = _hybrid(A, a0, aPk, team, t);
        a.data[200] = bytes1(uint8(a.data[200]) ^ 0x01);
        bytes memory sigs = _pack(_two(a, _hybrid(C, c0, cPk, team, t)));
        vm.expectRevert(bytes("GS024"));
        _exec(team, t, sigs);
    }

    function test_HybridAccount_RejectsQuantumOnlyApproval() public {
        SafeTx memory t = _transfer(vault, 1 ether);
        vm.expectRevert(bytes("GS024"));
        _exec(vault, t, _pack(_one(_quantum(A, a0, vault, t))));
    }

    function test_QuantumVault_NoWalletNeeded() public {
        SafeTx memory t = _transfer(qvault, 3 ether);
        _execMeasured(qvault, t, _pack(_one(_quantum(Q, q0, qvault, t))), "1-of-1 Quantum");
        assertEq(recipient.balance, 3 ether);
    }

    function test_Rejection_InvalidatesQueuedProposal() public {
        SafeTx memory proposal = _transfer(vault, 5 ether);
        bytes memory proposalSigs = _pack(_one(_hybrid(A, a0, aPk, vault, proposal)));

        SafeTx memory rejection = _selfCall(vault, "");
        assertEq(rejection.nonce, proposal.nonce, "rejection uses the same nonce");
        assertTrue(_exec(vault, rejection, _pack(_one(_hybrid(A, a0, aPk, vault, rejection)))));

        vm.expectRevert(bytes("GS024"));
        _exec(vault, proposal, proposalSigs);
        assertEq(recipient.balance, 0);
    }

    function test_Migration_ClassicalOwnersToPQ() public {
        (address e1, uint256 e1Pk) = makeAddrAndKey("classical owner 1");
        (address e2, uint256 e2Pk) = makeAddrAndKey("classical owner 2");
        address[] memory classical = new address[](2);
        classical[0] = e1;
        classical[1] = e2;
        ISafeLike legacy = _newSafe(classical, 2, 99);

        // 1. Swap e1 -> A, approved by both classical owners (ECDSA).
        SafeTx memory s1 = _selfCall(
            legacy, abi.encodeWithSignature("swapOwner(address,address,address)", _prevOwner(legacy, e1), e1, address(A))
        );
        assertTrue(_exec(legacy, s1, _pack(_two(_eoa(e1, e1Pk, legacy, s1), _eoa(e2, e2Pk, legacy, s1)))));

        // 2. Mixed owners: swap e2 -> B, approved by e2 (ECDSA) + A (PQ).
        SafeTx memory s2 = _selfCall(
            legacy, abi.encodeWithSignature("swapOwner(address,address,address)", _prevOwner(legacy, e2), e2, address(B))
        );
        assertTrue(_exec(legacy, s2, _pack(_two(_eoa(e2, e2Pk, legacy, s2), _hybrid(A, a0, aPk, legacy, s2)))));

        // 3. Fully migrated: same Safe address and assets, PQ owners only.
        address[] memory owners = legacy.getOwners();
        assertEq(owners.length, 2);
        assertTrue(legacy.isOwner(address(A)) && legacy.isOwner(address(B)));
        assertFalse(legacy.isOwner(e1) || legacy.isOwner(e2));

        SafeTx memory t = _transfer(legacy, 4 ether);
        assertTrue(_exec(legacy, t, _pack(_two(_hybrid(A, a0, aPk, legacy, t), _hybrid(B, b0, bPk, legacy, t)))));
        assertEq(recipient.balance, 4 ether);

        // A classical signature no longer counts.
        SafeTx memory t2 = _transfer(legacy, 1 ether);
        vm.expectRevert();
        _exec(legacy, t2, _pack(_two(_eoa(e1, e1Pk, legacy, t2), _eoa(e2, e2Pk, legacy, t2))));
    }
}

contract SafeIntegration130Test is SafeIntegrationBase {
    function _singletonSource() internal pure override returns (string memory, string memory) {
        return ("lib/safe-smart-account-1.3.0/contracts/GnosisSafe.sol", "GnosisSafe");
    }

    function _factorySource() internal pure override returns (string memory, string memory) {
        return ("lib/safe-smart-account-1.3.0/contracts/proxies/GnosisSafeProxyFactory.sol", "GnosisSafeProxyFactory");
    }

    function _version() internal pure override returns (string memory) {
        return "1.3.0";
    }
}

contract SafeIntegration141Test is SafeIntegrationBase {
    function _singletonSource() internal pure override returns (string memory, string memory) {
        return ("lib/safe-smart-account-1.4.1/contracts/Safe.sol", "Safe");
    }

    function _factorySource() internal pure override returns (string memory, string memory) {
        return ("lib/safe-smart-account-1.4.1/contracts/proxies/SafeProxyFactory.sol", "SafeProxyFactory");
    }

    function _version() internal pure override returns (string memory) {
        return "1.4.1";
    }
}

contract SafeIntegration150Test is SafeIntegrationBase {
    function _singletonSource() internal pure override returns (string memory, string memory) {
        return ("lib/safe-smart-account-1.5.0/contracts/Safe.sol", "Safe");
    }

    function _factorySource() internal pure override returns (string memory, string memory) {
        return ("lib/safe-smart-account-1.5.0/contracts/proxies/SafeProxyFactory.sol", "SafeProxyFactory");
    }

    function _version() internal pure override returns (string memory) {
        return "1.5.0";
    }
}
