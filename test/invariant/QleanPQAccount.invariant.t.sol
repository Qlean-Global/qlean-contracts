// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {console} from "forge-std/console.sol";
import {MockQleanBase} from "../helpers/QleanBase.sol";
import {MockVerifier} from "../mocks/MockVerifier.sol";
import {QleanPQAccount} from "../../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../../src/interfaces/IQleanPQAccount.sol";

/// @notice Drives random sequences of request / execute / veto / warp against one account.
contract AccountHandler is MockQleanBase {
    QleanPQAccount public account;
    TestKey[] internal candidates;
    mapping(bytes32 keyId => uint256 indexPlusOne) internal candidateOf;
    address[2] internal wallets;

    struct Pending {
        bytes change;
        uint256 nonce;
        uint256 requestedAt;
        bool tightening;
    }

    Pending[] internal pending;
    uint256 public ghostMaxNonce;
    bool public ghostEarlyExecution;
    uint256 public requested;
    uint256 public executed;
    uint256 public vetoed;

    constructor(QleanPQAccount account_, TestKey[] memory candidates_, address w0, address w1) {
        account = account_;
        for (uint256 i = 0; i < candidates_.length; i++) {
            candidates.push(candidates_[i]);
            candidateOf[_keyId(candidates_[i])] = i + 1;
        }
        wallets = [w0, w1];
    }

    function _signer(uint256 seed) internal view returns (TestKey memory) {
        bytes32[] memory ids = account.keyIds();
        return candidates[candidateOf[ids[seed % ids.length]] - 1];
    }

    function _submit(bytes memory change, uint256 signerSeed) internal {
        uint256 nonce = account.configNonce();
        try this.doRequest(change, signerSeed) {
            pending.push(Pending(change, nonce, vm.getBlockTimestamp(), false));
            requested++;
        } catch {}
        if (account.configNonce() > ghostMaxNonce) ghostMaxNonce = account.configNonce();
    }

    function doRequest(bytes memory change, uint256 signerSeed) external {
        _request(account, change, _signer(signerSeed));
    }

    function requestAddKey(uint256 idx, uint256 signerSeed) external {
        _submit(_addKeyChange(candidates[idx % candidates.length]), signerSeed);
    }

    function requestRemoveKey(uint256 idx, uint256 signerSeed) external {
        _submit(_removeKeyChange(candidates[idx % candidates.length]), signerSeed);
    }

    function requestSetWallet(uint256 which, uint256 signerSeed) external {
        address w = which % 3 == 2 ? address(0) : wallets[which % 2];
        _submit(_addrChange(SET_WALLET, w), signerSeed);
    }

    function requestSetMode(bool toQuantum, uint256 signerSeed) external {
        _submit(_modeChange(toQuantum ? IQleanPQAccount.Mode.Quantum : IQleanPQAccount.Mode.Hybrid), signerSeed);
    }

    /// @param warpToReady When true, first warps to the earliest allowed execution time, so the campaign
    ///        exercises successful executions as well as premature attempts.
    function execute(uint256 idx, bool warpToReady) external {
        if (pending.length == 0) return;
        Pending memory p = pending[idx % pending.length];
        if (warpToReady && vm.getBlockTimestamp() < p.requestedAt + 48 hours) vm.warp(p.requestedAt + 48 hours);
        try account.executeChange(p.change, p.nonce) {
            if (vm.getBlockTimestamp() < p.requestedAt + 48 hours) ghostEarlyExecution = true;
            executed++;
        } catch {}
    }

    function veto(uint256 idx, uint256 signerSeed) external {
        if (pending.length == 0) return;
        Pending memory p = pending[idx % pending.length];
        bytes32 id = account.computeChangeId(p.change, p.nonce);
        try this.doVeto(id, signerSeed) {
            vetoed++;
        } catch {}
        if (account.configNonce() > ghostMaxNonce) ghostMaxNonce = account.configNonce();
    }

    function doVeto(bytes32 id, uint256 signerSeed) external {
        _veto(account, id, _signer(signerSeed));
    }

    function warp(uint256 secs) external {
        vm.warp(vm.getBlockTimestamp() + (secs % 4 days));
    }
}

/// @notice Invariants I5, I7, I8, I9 under random operation sequences.
contract QleanPQAccountInvariantTest is MockQleanBase {
    AccountHandler handler;
    QleanPQAccount account;

    function setUp() public {
        QleanPQAccountFactory factory = new QleanPQAccountFactory(address(new MockVerifier()));
        TestKey[] memory c = new TestKey[](10);
        for (uint256 i = 0; i < c.length; i++) {
            c[i] = _newKey(string.concat("candidate", vm.toString(i)));
        }
        address w0 = makeAddr("w0");
        account = _createAccount(factory, address(this), bytes32("inv"), w0, IQleanPQAccount.Mode.Hybrid, _pair(c[0], c[1]));
        handler = new AccountHandler(account, c, w0, makeAddr("w1"));
        targetContract(address(handler));
        bytes4[] memory selectors = new bytes4[](7);
        selectors[0] = AccountHandler.requestAddKey.selector;
        selectors[1] = AccountHandler.requestRemoveKey.selector;
        selectors[2] = AccountHandler.requestSetWallet.selector;
        selectors[3] = AccountHandler.requestSetMode.selector;
        selectors[4] = AccountHandler.execute.selector;
        selectors[5] = AccountHandler.veto.selector;
        selectors[6] = AccountHandler.warp.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    function invariant_KeyCountWithinBounds() public view {
        uint256 n = account.keyCount();
        assertGe(n, 2);
        assertLe(n, 8);
    }

    function invariant_KeysCanonicalAndDistinct() public view {
        bytes32[] memory ids = account.keyIds();
        for (uint256 i = 0; i < ids.length; i++) {
            IQleanPQAccount.PQKey memory k = account.getKey(ids[i]);
            assertTrue(k.pkSeed != bytes32(0) && uint256(k.pkSeed) & type(uint128).max == 0);
            assertTrue(k.pkRoot != bytes32(0) && uint256(k.pkRoot) & type(uint128).max == 0);
            assertEq(keccak256(abi.encode(k.pkSeed, k.pkRoot)), ids[i]);
            for (uint256 j = i + 1; j < ids.length; j++) {
                assertTrue(ids[i] != ids[j]);
            }
        }
    }

    function invariant_ZeroWalletImpliesQuantum() public view {
        if (account.wallet() == address(0)) assertEq(uint8(account.mode()), uint8(IQleanPQAccount.Mode.Quantum));
    }

    function invariant_NonceNeverDecreases() public view {
        assertGe(account.configNonce(), handler.ghostMaxNonce());
    }

    function afterInvariant() public view {
        console.log("requested / executed / vetoed:", handler.requested(), handler.executed(), handler.vetoed());
    }

    function invariant_NoEarlyExecution() public view {
        assertFalse(handler.ghostEarlyExecution());
    }
}
