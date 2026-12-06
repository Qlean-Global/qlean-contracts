# qlean-contracts: agent guide

Read the workspace guide first: `../AGENTS.md` (golden rules, reading order).

## What lives here

Public (MIT) Solidity contracts and the public technical specification for Qlean.

- `GLOSSARY.md`: domain language. Use these exact terms in code, comments and docs.
- `docs/`: specification. `contracts.md` is the source of truth for contract behaviour.
- `docs/adr/`: technical decisions. Do not reverse one silently; write a superseding ADR.

## Contract rules (summary of decisions; details in docs/contracts.md)

- `QleanPQAccount`: EIP-1271 owner for canonical Safe v1.3.0 / v1.4.1 / v1.5.0. Must implement both
  `isValidSignature(bytes32,bytes)` (magic `0x1626ba7e`, used by v1.5.0) and the legacy
  `isValidSignature(bytes,bytes)` (magic `0x20c13b0b`, used by v1.3.0 and v1.4.1).
- Deployed as **EIP-1167 clones** of one immutable implementation by `QleanPQAccountFactory`
  (CREATE2, salt bound to `msg.sender`, create + initialize atomically).
- No proxy upgrades, no admin, no owner role, no `selfdestruct`, no `delegatecall`, no on-chain fees.
- At least **2 PQ keys** at all times.
- Modes: `Hybrid` (default: PQ + ECDSA) and `Quantum` (PQ only).
- Config changes are authorized **only by PQ signatures**. `Hybrid -> Quantum` is immediate; every
  other change waits **48 hours** and can be vetoed by any registered PQ key.
- Signature scheme: **SPHINCS- C13**. The verifier is vendored **unchanged** from
  `nconsigny/SPHINCs-` at a pinned commit (record the commit hash in `docs/contracts.md` when vendored).
- Key usage counting is off-chain. Do not add on-chain counters.

## Commands

Prerequisites (Windows paths shown; both tools live in the user profile and are not on PATH by default):

```bash
export PATH="$HOME/.foundry/bin:$HOME/.cargo/bin:$PATH" FOUNDRY_DISABLE_NIGHTLY_WARNING=1
git submodule update --init                     # NOT --recursive (lib/sphincs-minus has its own submodules)
(cd lib/sphincs-minus/signers/signer-wasm && cargo build --release --bin signer-c13)   # test-only C13 signer
python -m pip install --user pycryptodome slither-analyzer
```

| Task | Command |
|---|---|
| Build | `forge build` |
| All tests | `forge test` (first run signs with real C13 keys, ~3.5 s per signature; cached in `.c13cache/` afterwards) |
| Unit / fuzz / invariant | `forge test --match-contract "QleanPQAccount(Test|FuzzTest|InvariantTest)"` |
| Real C13 signatures | `forge test --match-contract RealC13Test -vv` |
| Safe integration (v1.3.0 / v1.4.1 / v1.5.0) | `forge test --match-contract SafeIntegration -vv` (prints gas) |
| Verifier pin check | `bash script/check-verifier-pin.sh` |
| Static analysis | `python -m slither .` (config in `slither.config.json`; triage in `docs/audit/slither.md`) |
| Deploy (dry run) | `forge script script/Deploy.s.sol --fork-url <sepolia rpc> --sender <addr>` |
| Deploy (Sepolia) | `forge script script/Deploy.s.sol --rpc-url <sepolia rpc> --account <keystore> --broadcast --slow --skip-simulation` (node-side gas estimation is required: Sepolia runs Glamsterdam/EIP-8037, which local simulation underestimates ~5x). Record results in `docs/deployments.md`. |

Notes:

- Tests use `vm.getBlockTimestamp()` instead of `block.timestamp` after `vm.warp` (via_ir caches `block.timestamp`).
- Unit tests use `test/mocks/MockVerifier.sol`; `RealC13Test` and `SafeIntegration*` use the vendored verifier
  and real signatures through `script/ffi/c13.py` (FFI enabled in `foundry.toml`).
- Safe sources compile with solc 0.7.6 via `compilation_restrictions`; tests load artifacts by path
  (`test/helpers/SafeHarness.sol`). Never import Safe sources from 0.8 code.
- Deployed addresses: `docs/deployments.md` (Sepolia, 2026-12-06).
- Halmos: `FOUNDRY_PROFILE=halmos halmos --match-contract QleanPQAccountHalmos` (Linux/CI only; it does not install
  on this Windows machine). Second static analyzer: `forge lint src -D warnings` (Aderyn is retired).
- CI: GitHub Actions on `Qlean-Global/qlean-contracts` (tests, Slither, Halmos, forge lint).

## Conventions

- Solidity `0.8.28` (pinned pragma), via_ir, optimizer 200 runs; Safe test artifacts with solc 0.7.6.
- Dependencies pinned as submodules: forge-std v1.17.0, OpenZeppelin v5.7.0, Safe v1.3.0 / v1.4.1 / v1.5.0,
  sphincs-minus `61b63f1`.
- NatSpec on every external function. English only.
- Every invariant listed in `docs/security-model.md` must have a matching invariant or symbolic test.
