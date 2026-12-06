#!/usr/bin/env bash
# Fails if the vendored C13 verifier differs from the pinned upstream file.
set -euo pipefail
cd "$(dirname "$0")/.."
PIN=61b63f1aa07c630747db080f65fc5f9e23141d2d
VENDORED=src/vendor/sphincs-minus/SPHINCs-C13Asm.sol
UPSTREAM=lib/sphincs-minus/src/keccak/SPHINCs-C13Asm.sol
actual=$(git -C lib/sphincs-minus rev-parse HEAD)
[ "$actual" = "$PIN" ] || { echo "lib/sphincs-minus is at $actual, expected $PIN"; exit 1; }
cmp -s "$VENDORED" "$UPSTREAM" || { echo "vendored verifier differs from upstream at $PIN"; exit 1; }
echo "OK: vendored C13 verifier matches upstream $PIN"
