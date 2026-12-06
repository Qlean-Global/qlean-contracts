// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title ISphincsVerifier
/// @notice Interface of the stateless SPHINCS- verifiers (C13: `SphincsC13Asm`, vendored unchanged).
/// @dev The C13 verifier reverts on a signature length other than 3,688 bytes and on non-canonical
///      public keys (low 128 bits of `pkSeed` / `pkRoot` must be zero).
interface ISphincsVerifier {
    function verify(bytes32 pkSeed, bytes32 pkRoot, bytes32 message, bytes calldata sig)
        external
        pure
        returns (bool valid);
}
