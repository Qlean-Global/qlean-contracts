// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockQleanBase} from "./helpers/QleanBase.sol";
import {MockVerifier} from "./mocks/MockVerifier.sol";
import {QleanPQAccount} from "../src/QleanPQAccount.sol";
import {QleanPQAccountFactory} from "../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../src/interfaces/IQleanPQAccount.sol";

contract QleanPQAccountFactoryTest is MockQleanBase {
    MockVerifier verifier;
    QleanPQAccountFactory factory;
    address alice = makeAddr("alice");
    address mallory = makeAddr("mallory");
    address walletAddr = makeAddr("wallet");

    event AccountCreated(address indexed account, address indexed creator, address wallet, IQleanPQAccount.Mode mode);

    function setUp() public {
        verifier = new MockVerifier();
        factory = new QleanPQAccountFactory(address(verifier));
    }

    function test_Constructor_RejectsVerifierWithoutCode() public {
        vm.expectRevert(QleanPQAccountFactory.InvalidVerifier.selector);
        new QleanPQAccountFactory(makeAddr("eoa"));
    }

    function test_ImplementationBoundToFactory() public view {
        assertEq(QleanPQAccount(factory.implementation()).factory(), address(factory));
        assertEq(factory.defaultVerifier(), address(verifier));
    }

    function test_PredictMatchesCreate() public {
        address predicted = factory.predictAccount(alice, bytes32("salt"));
        vm.expectEmit(true, true, false, true);
        emit AccountCreated(predicted, alice, walletAddr, IQleanPQAccount.Mode.Hybrid);
        QleanPQAccount a = _createAccount(
            factory, alice, bytes32("salt"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pair(_newKey("a"), _newKey("b"))
        );
        assertEq(address(a), predicted);
        assertEq(a.verifier(), address(verifier));
        assertGt(address(a).code.length, 0);
    }

    function test_AddressIndependentOfKeys() public view {
        // The Signer derives keys from the predicted address, so it must not depend on them.
        assertEq(factory.predictAccount(alice, bytes32("s")), factory.predictAccount(alice, bytes32("s")));
        assertTrue(factory.predictAccount(alice, bytes32("s")) != factory.predictAccount(alice, bytes32("t")));
    }

    function test_SaltBoundToCreator_FrontRunGetsOtherAddress() public {
        address predicted = factory.predictAccount(alice, bytes32("salt"));
        // Mallory front-runs with the same userSalt and her own keys.
        QleanPQAccount m = _createAccount(
            factory, mallory, bytes32("salt"), mallory, IQleanPQAccount.Mode.Hybrid, _pair(_newKey("m1"), _newKey("m2"))
        );
        assertTrue(address(m) != predicted);
        QleanPQAccount a = _createAccount(
            factory, alice, bytes32("salt"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pair(_newKey("a"), _newKey("b"))
        );
        assertEq(address(a), predicted);
        assertEq(a.wallet(), walletAddr);
    }

    function test_SameCreatorSameSalt_Reverts() public {
        _createAccount(factory, alice, bytes32("s"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pair(_newKey("a"), _newKey("b")));
        vm.prank(alice);
        vm.expectRevert();
        factory.createAccount(bytes32("s"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(_newKey("c"), _newKey("d"))));
    }

    function test_CloneIsInitializedAtomically() public {
        QleanPQAccount a = _createAccount(
            factory, alice, bytes32("s"), walletAddr, IQleanPQAccount.Mode.Hybrid, _pair(_newKey("a"), _newKey("b"))
        );
        vm.prank(address(factory));
        vm.expectRevert(IQleanPQAccount.AlreadyInitialized.selector);
        a.initialize(address(verifier), mallory, IQleanPQAccount.Mode.Hybrid, _pqKeys(_pair(_newKey("x"), _newKey("y"))));
    }
}
