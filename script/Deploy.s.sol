// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {SphincsC13Asm} from "../src/vendor/sphincs-minus/SPHINCs-C13Asm.sol";
import {QleanPQAccountFactory} from "../src/QleanPQAccountFactory.sol";

/// @notice Deploys the vendored C13 verifier and QleanPQAccountFactory (which deploys the implementation).
/// @dev Sepolia or Ethereum mainnet only. The signer is chosen on the CLI (keystore or hardware wallet), e.g.
///      forge script script/Deploy.s.sol --rpc-url sepolia --account deployer --broadcast --verify
///      Set QLEAN_VERIFIER to reuse an already deployed verifier.
contract Deploy is Script {
    function run() external returns (address verifier, QleanPQAccountFactory factory) {
        require(block.chainid == 11155111 || block.chainid == 1, "Qlean: Sepolia or Ethereum mainnet only");
        verifier = vm.envOr("QLEAN_VERIFIER", address(0));

        vm.startBroadcast();
        if (verifier == address(0)) verifier = address(new SphincsC13Asm());
        factory = new QleanPQAccountFactory(verifier);
        vm.stopBroadcast();

        console.log("chainId        ", block.chainid);
        console.log("C13 verifier   ", verifier);
        console.log("factory        ", address(factory));
        console.log("implementation ", factory.implementation());
    }
}
