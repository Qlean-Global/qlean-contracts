// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {QleanPQAccount} from "./QleanPQAccount.sol";
import {IQleanPQAccount} from "./interfaces/IQleanPQAccount.sol";

/// @title QleanPQAccountFactory
/// @notice Deploys QleanPQAccount as EIP-1167 clones with CREATE2 and initializes them atomically.
/// @dev The salt is bound to msg.sender, so nobody can front-run a predicted address with other keys.
///      The account address does not depend on the keys, so the Signer can derive keys from it first.
contract QleanPQAccountFactory {
    /// @notice Immutable account implementation, deployed by this factory.
    address public immutable implementation;
    /// @notice C13 Verifier every new account starts with.
    address public immutable defaultVerifier;

    event AccountCreated(address indexed account, address indexed creator, address wallet, IQleanPQAccount.Mode mode);

    error InvalidVerifier();

    constructor(address defaultVerifier_) {
        if (defaultVerifier_.code.length == 0) revert InvalidVerifier();
        defaultVerifier = defaultVerifier_;
        implementation = address(new QleanPQAccount(address(this)));
    }

    /// @notice Creates and initializes a PQ Account for the caller.
    function createAccount(
        bytes32 userSalt,
        address wallet,
        IQleanPQAccount.Mode mode,
        IQleanPQAccount.PQKey[] calldata keys
    ) external returns (address account) {
        account = Clones.cloneDeterministic(implementation, _salt(msg.sender, userSalt));
        QleanPQAccount(account).initialize(defaultVerifier, wallet, mode, keys);
        emit AccountCreated(account, msg.sender, wallet, mode);
    }

    /// @notice Address `createAccount(userSalt, ...)` will produce when called by `creator`.
    function predictAccount(address creator, bytes32 userSalt) external view returns (address) {
        return Clones.predictDeterministicAddress(implementation, _salt(creator, userSalt), address(this));
    }

    function _salt(address creator, bytes32 userSalt) internal pure returns (bytes32) {
        return keccak256(abi.encode(creator, userSalt));
    }
}
