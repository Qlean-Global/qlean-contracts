// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {QleanPQAccountFactory} from "../src/QleanPQAccountFactory.sol";
import {IQleanPQAccount} from "../src/interfaces/IQleanPQAccount.sol";

/// @notice Creates the public Sepolia smoke-test PQ Account (Quantum Mode, no wallet) with two
///         DETERMINISTIC PUBLIC TEST KEYS: C13 seed material = keccak256("qlean sepolia smoke key 0" / "... 1").
///         Anyone can sign for this account. Testnet demo only.
/// @dev forge script script/Smoke.s.sol --rpc-url <sepolia rpc> --account <keystore> --broadcast --slow --skip-simulation
///      with QLEAN_FACTORY set to the deployed factory.
contract Smoke is Script {
    bytes32 constant SEED0 = 0xc01d5ae9da65626c8d81f334707f362c00000000000000000000000000000000;
    bytes32 constant ROOT0 = 0x304c0cbd7614f66caba045ccaca42e9c00000000000000000000000000000000;
    bytes32 constant SEED1 = 0xc8fa5e090f6dff4b76daac7763cf4c3b00000000000000000000000000000000;
    bytes32 constant ROOT1 = 0x71fc2931196dd19131765a7e2fa5058000000000000000000000000000000000;

    function run() external returns (address account) {
        require(block.chainid == 11155111, "Qlean smoke account: Sepolia only");
        QleanPQAccountFactory factory = QleanPQAccountFactory(vm.envAddress("QLEAN_FACTORY"));
        IQleanPQAccount.PQKey[] memory keys = new IQleanPQAccount.PQKey[](2);
        keys[0] = IQleanPQAccount.PQKey(SEED0, ROOT0);
        keys[1] = IQleanPQAccount.PQKey(SEED1, ROOT1);
        bytes32 salt = keccak256("qlean sepolia smoke 1");

        vm.startBroadcast();
        account = factory.createAccount(salt, address(0), IQleanPQAccount.Mode.Quantum, keys);
        vm.stopBroadcast();
        console.log("smoke PQ Account", account);
    }
}
