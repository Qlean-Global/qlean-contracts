# Slither triage

Slither 0.11.6, run 2026-12-06 on `src/` (vendored verifier, `lib/` and `test/` excluded via
`slither.config.json`). No high-severity findings.

| Detector | Severity | Location | Verdict |
|---|---|---|---|
| incorrect-equality | Medium | `vetoChange`: `pendingChanges[changeId] == 0` | False positive: 0 means "no pending change"; `executeAfter` is always `block.timestamp + 48 h > 0` |
| unused-return | Medium | `_verifyWallet`: third return of `ECDSA.tryRecover` ignored | Intended: the error argument is not needed; `err == NoError` and the recovered address are both checked |
| timestamp | Low | `executeChange`, `vetoChange` | Intended: 48-hour Change Delay; validator drift of seconds is irrelevant |
| missing-zero-check | Low | `QleanPQAccount` constructor `factory_` | Accepted: the implementation is only ever deployed by `QleanPQAccountFactory` with `address(this)` |
| reentrancy-events | Low | `createAccount` emits after `initialize` | Benign: the callee is the freshly created clone of Qlean's own implementation |
| unindexed-event-address | Info | events | Fixed: `Initialized`, `WalletChanged`, `VerifierChanged` now index their addresses |
| unused-state | Info | `PQ_SIG_OFFSET` | False positive: used in calldata slices in `_validate` |
| cyclomatic-complexity | Info | `_checkChange` | Accepted: one branch per change type, fully unit-tested |

CI runs `slither . --fail-high`: any new high-severity finding fails the build; medium and lower findings must be
triaged in this file.

`forge lint` (Foundry stable, CI) reports the same categories (`missing-zero-check`, `require-revert-in-loop`,
`reentrancy-events`); they are excluded in `foundry.toml` `[profile.ci.lint]` with the same justifications.
