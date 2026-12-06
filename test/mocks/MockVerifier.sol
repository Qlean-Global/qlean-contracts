// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @notice Fast stand-in for the C13 verifier in unit tests. A signature is valid iff its first word is
///         keccak256(abi.encode(pkSeed, pkRoot, message)). Mirrors the real verifier's length revert.
contract MockVerifier {
    function verify(bytes32 pkSeed, bytes32 pkRoot, bytes32 message, bytes calldata sig)
        external
        pure
        returns (bool)
    {
        require(sig.length == 3688, "Invalid sig length");
        return bytes32(sig[0:32]) == keccak256(abi.encode(pkSeed, pkRoot, message));
    }
}

/// @notice Verifier that always reverts (tests that a reverting verifier counts as invalid).
contract RevertingVerifier {
    function verify(bytes32, bytes32, bytes32, bytes calldata) external pure returns (bool) {
        revert("boom");
    }
}

/// @notice Verifier that accepts everything (tests that SetVerifier is delay-protected).
contract AcceptAllVerifier {
    function verify(bytes32, bytes32, bytes32, bytes calldata) external pure returns (bool) {
        return true;
    }
}
