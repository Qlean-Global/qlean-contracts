# Testing and internal audit

Status: plan (2026-12-06). Qlean is audited **internally** by the team. This document defines the
minimum evidence that audit relies on. Every invariant in [security-model.md](security-model.md) §4
must map to at least one test below.

## Tooling

| Tool | Purpose |
|---|---|
| Foundry `forge test` | Unit tests, fuzz tests, invariant (stateful) tests, gas snapshots |
| Foundry fork tests | Run against the real canonical Safe v1.3.0, v1.4.1 and v1.5.0 bytecode |
| Foundry FFI | Call the pinned C13 Rust signer to produce real signatures in tests |
| Slither | Static analysis (CI gate: no high/medium findings) |
| `forge lint` | Second static analyzer (replaces Aderyn, which Cyfrin retired; `forge lint src -D warnings` in CI) |
| Halmos | Symbolic tests for `_validate`, config-change paths and initialization |

## Test categories

1. **Verifier vendoring**: byte-for-byte identical source to the pinned upstream commit; upstream
   known-answer tests pass; a script re-checks the pin in CI.
2. **`QleanPQAccount` unit tests**: initialization rules, both EIP-1271 entry points, encoding edge
   cases (wrong version, wrong lengths, unknown keyId, bad wallet signature, high-s, wrong v, SafeTx
   fields that do not hash to `safeTxHash`, wallet signature over different fields), modes,
   every ChangeType, delay boundaries (just before / at / after 48 h), veto, nonce replay.
3. **Fuzz tests**: random signature bytes and hashes never yield a magic value (I3, I12); random change
   payloads never break I7/I8.
4. **Invariant tests**: stateful sequences of request/execute/veto/approve keep I4-I9 true.
5. **Symbolic tests (Halmos)**: no path returns a magic value without a successful Verifier call (I1,
   I3); implementation cannot be initialized (I10).
6. **Safe integration (fork) tests** per Safe version: create Safe with PQ owners; 1-of-1, 2-of-3,
   3-of-5 executions; Hybrid and Quantum Mode; mixed classical + PQ owners during Migration;
   `swapOwner` migration; Rejection at the same nonce; owners sorted correctly; DelegateCall refused
   by the Signer (app-level test).
7. **Factory tests**: deterministic address prediction, salt bound to caller, front-running attempt
   fails, atomic initialization.
8. **Gas benchmarks**: approval size, verify cost, 1/2/3-approval executions; record results in
   `docs/contracts.md` §7.
9. **Sepolia end-to-end** (milestone M5): full flows F1-F10 from `docs/flows.md` with real browsers,
   Passkeys, MetaMask and Rabby.

## Status (2026-12-06, end of M1 implementation)

105 tests pass (`forge test`): 55 unit, 7 factory, 6 fuzz (256 runs each), 5 invariant (64 runs x 32
calls), 5 real-C13, 27 Safe integration (9 per Safe version, real C13 signatures).

| Invariant | Covered by |
|---|---|
| I1 PQ signature required | unit `test_Rejects_*`, `test_Hybrid_ValidApproval`; real `test_Account_RealHybridApproval`; Safe `test_TamperedApproval_Reverts`; Halmos `check_UnregisteredKeyNeverValid` |
| I2 Hybrid wallet + SafeTx binding | unit `test_Hybrid_Rejects_*` (fields mismatch, other fields, wrong safe, high-s, wrong wallet); fuzz `testFuzz_HybridBinding`; Safe `test_HybridAccount_RejectsQuantumOnlyApproval` |
| I3 nothing without PQ | fuzz `testFuzz_RandomSignatureNeverValid`, `testFuzz_RandomPQSigWithRealKeyId`; real `testFuzz_Verifier_RandomSignatureNeverVerifies`; unit `test_Quantum_RejectsWalletOnly`, `test_Request_WalletCannotAuthorize` |
| I4 config only via PQ | unit `test_Request_*`, `test_Veto_RequiresRegisteredKey`; Halmos `check_RequestChangeNonce` |
| I5 48 h delay | unit `test_AddKey_DelayedThenExecuted` (boundary), `test_SetVerifier_DelayedAndProtected`; invariant `invariant_NoEarlyExecution` |
| I6 veto by any key | unit `test_Veto_*` |
| I7 2-8 canonical distinct keys | unit `test_Initialize_Rejects_*`, `test_*Minimum*`, `test_*Maximum*`, `test_Execution_RechecksConstraints`; invariants `invariant_KeyCountWithinBounds`, `invariant_KeysCanonicalAndDistinct`; fuzz `testFuzz_*Change*` |
| I8 wallet 0 => Quantum | unit `test_SetWallet_ZeroInHybrid_Reverts`, `test_SetMode_Hybrid_RequiresWallet`; invariant `invariant_ZeroWalletImpliesQuantum` |
| I9 no replay | unit `test_Request_SignatureCannotBeReplayed`, `test_Execute_Twice_Reverts`; invariant `invariant_NonceNeverDecreases` |
| I10 init once | unit `test_Initialize_OnlyOnce`, `test_Initialize_OnlyFactory`, `test_Implementation_CannotBeInitialized`; factory `test_CloneIsInitializedAtomically`; Halmos `check_NoReinitialization` |
| I11 no outgoing value/calls | by construction (no `call`/`delegatecall`/`selfdestruct` in source); unit `test_RejectsEther`; Slither clean |
| I12 never reverts | unit `test_Hybrid_Rejects_GarbageSafeTxEncoding`, `test_RevertingVerifier_CountsAsInvalid`, `test_Rejects_BadLengths`; fuzz; Halmos `check_IsValidSignatureNeverReverts` |
| I13 both entry points agree | unit `test_Legacy_EntryPoint_SameDecision`; fuzz `testFuzz_EntryPointsAgree`; Safe v1.3.0/v1.4.1 (legacy) and v1.5.0 suites |

Tooling status (first CI run, 2026-12-06): tests, Slither (`--fail-high`, findings triaged in
`docs/audit/slither.md`), **Halmos: 4/4 properties pass** (`FOUNDRY_PROFILE=halmos`), and `forge lint -D warnings`
clean. Aderyn was dropped: Cyfrin retired it and its installer no longer runs. Halmos does not install on the
Windows dev machine (needs MSVC for `safe-pysha3`); it runs in CI on Linux.

## Audit checklist (before mainnet use)

- [x] All invariants I1-I13 covered and passing
- [x] Slither + forge lint clean (or every finding triaged in writing)
- [x] Halmos properties proven (4/4 in CI)
- [x] Safe integration green for v1.3.0, v1.4.1, v1.5.0 (unmodified sources compiled locally; mainnet-fork run against canonical bytecode still to do)
- [x] Verifier pin re-checked against upstream (`script/check-verifier-pin.sh`)
- [x] Gas benchmarks recorded (`docs/contracts.md` §7)
- [ ] Sepolia E2E checklist complete
- [ ] Manual line-by-line review of `QleanPQAccount` and factory, written up in `docs/audit/`
