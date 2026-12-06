#!/usr/bin/env python3
"""Foundry FFI bridge to the pinned upstream C13 signer (lib/sphincs-minus, Rust CLI `signer-c13`).

Test-only. Never use these keys for anything real.

  python script/ffi/c13.py keygen <seed_material_hex32>
      -> stdout: 0x ABI-encoded (bytes32 pkSeed, bytes32 skSeed, bytes32 pkRoot)
  python script/ffi/c13.py sign <pkSeed> <skSeed> <pkRoot> <msg>
      -> stdout: 0x raw 3,688-byte signature

Results are cached in .c13cache/ because native C13 signing takes seconds.
Build the signer first:
  (cd lib/sphincs-minus/signers/signer-wasm && cargo build --release --bin signer-c13)
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BIN_DIR = ROOT / "lib/sphincs-minus/signers/signer-wasm/target/release"
CACHE = ROOT / ".c13cache"


def signer_bin() -> Path:
    for name in ("signer-c13.exe", "signer-c13"):
        p = BIN_DIR / name
        if p.exists():
            return p
    sys.exit("signer-c13 not built: cd lib/sphincs-minus/signers/signer-wasm && cargo build --release --bin signer-c13")


def run(args):
    key = hashlib.sha256(" ".join(args).encode()).hexdigest()
    cached = CACHE / key
    if cached.exists():
        return cached.read_text().strip()
    out = subprocess.run([str(signer_bin()), *args], capture_output=True, text=True, check=True).stdout.strip()
    CACHE.mkdir(exist_ok=True)
    cached.write_text(out)
    return out


def word(h: str) -> str:
    h = h[2:] if h.startswith("0x") else h
    if len(h) != 64:
        sys.exit(f"expected 32-byte hex, got {len(h) // 2} bytes")
    return h


def main():
    if len(sys.argv) >= 2 and sys.argv[1] == "keygen" and len(sys.argv) == 3:
        k = json.loads(run(["keygen", "0x" + word(sys.argv[2])]))
        print("0x" + word(k["seed"]) + word(k["sk_seed"]) + word(k["root"]))
    elif len(sys.argv) == 6 and sys.argv[1] == "sign":
        args = ["0x" + word(a) for a in sys.argv[2:6]]
        print(run(["sign-with", *args]))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
