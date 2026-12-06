# Security model

Status: design (2026-12-06). Audit approach: **internal audit by the Qlean team** (see
[testing.md](testing.md)). Terms follow [GLOSSARY.md](../GLOSSARY.md).

## 1. What Qlean protects

**Authorization of Safe transactions.** After Qlean, moving assets out of a protected Safe requires
valid hash-based PQ signatures from enough PQ Accounts, even if every elliptic-curve key involved is
broken.

What Qlean does **not** protect:

- Ethereum L1 itself (validator BLS keys, transaction ECDSA, KZG blob commitments). If Ethereum
  consensus were broken, no application could be safe.
- Safes that keep a bypass path: classical owners, modules, guards or a fallback handler that can move
  assets (Protection Status **Not protected**).
- Assets held outside the Safe (for example in the Executor's Wallet).

## 2. Adversaries

| Adversary | Capability | Main defence |
|---|---|---|
| Quantum attacker | Recovers any secp256k1 private key whose public key is exposed (every Wallet that ever sent a transaction) | PQ signature required for every Approval and every config change; Wallet signature is never sufficient |
| Device thief / malware on one device | Steals or uses one PQ Key (for example a Device Key with a weak password) | Team Safe: Threshold of other Owners. Any account: Sensitive Changes delayed 48 h and vetoable; Hybrid Mode also needs the Wallet |
| Compromised web app (XSS, supply chain) | Shows false data, drafts malicious Proposals | Signer on a separate origin recomputes `safeTxHash` and displays its own decoded summary; passkeys bound to the Signer origin; Signer refuses DelegateCall and bare hashes |
| Compromised Signer build | Could exfiltrate keys | Pinned dependencies, SRI, strict CSP, no third-party scripts, reproducible builds as a goal; second factor (Wallet) in Hybrid Mode |
| Malicious Coordination Server | Drops, delays or forges stored data | Trusted for availability only: every signature is verified on-chain; status is computed from chain state; signatures are public data |
| Malicious Executor | Submits the transaction | Cannot change any SafeTx field without invalidating `safeTxHash`; gains no authority |
| Phishing | Tricks a user into approving a bad Proposal | Readable Signer summary; Wallet shows the decoded Qlean-domain `QleanSafeTx` EIP-712, cryptographically bound to `safeTxHash` by the account; warnings on owner/threshold changes and self-calls |
| Front-runner | Races account creation | Factory salt bound to `msg.sender`; create + initialize atomic |

## 3. Assumptions

1. Keccak-256 and SHA-256 remain secure (Grover only halves effective security; C13 targets 128-bit
   post-quantum security).
2. The vendored C13 verifier is correct. Its model is formally verified (Lean/Verity upstream), but the
   code is labelled "research prototype, not audited" upstream.
3. Canonical Safe contracts behave as published (battle-tested, unmodified).
4. Passkey providers protect PRF secrets and their sync accounts (iCloud, Google, password managers).
5. The user's browser and OS are not fully compromised at signing time.
6. Ethereum L1 consensus remains secure.

## 4. Invariants (each must have a test, see testing.md)

| ID | Invariant |
|---|---|
| I1 | `isValidSignature` returns the magic value only if a registered PQ Key's C13 signature over `QleanApproval(hash)` (domain bound to chain id and this account) verifies. |
| I2 | In Hybrid Mode, `isValidSignature` additionally requires (a) SafeTx fields whose recomputed Safe hash equals `hash`, and (b) an ECDSA signature by `wallet` over the `QleanSafeTx` digest of those fields (low-s, v in {27,28}). |
| I3 | No input without a valid PQ signature ever yields a magic value or changes account state. |
| I4 | Account configuration changes only through PQ-signed `requestChange` / `executeChange` / `vetoChange`. |
| I5 | Every Sensitive Change takes effect no earlier than 48 h after its request; only `SetMode(Quantum)` is immediate. |
| I6 | Any registered PQ Key can veto any Pending Change before it executes. |
| I7 | `2 <= keyCount <= 8` at all times; all registered keys are canonical and distinct. |
| I8 | `wallet == 0` implies `mode == Quantum`. |
| I9 | Config signatures cannot be replayed (`configNonce` strictly increases on every request and veto). |
| I10 | The account is initialized exactly once, by the factory, atomically with deployment; the implementation itself cannot be initialized. |
| I11 | The account has no code path that performs `call`, `delegatecall`, `selfdestruct` or ETH transfers; the only external call is a `staticcall` to the Verifier. |
| I12 | `isValidSignature` never reverts on malformed input (returns `0xffffffff`). |
| I13 | Both EIP-1271 entry points give identical decisions for the same `safeTxHash`. |

## 5. Known limitations and residual risks

- **Single compromised key in a Personal Vault**: one PQ Key (plus the Wallet in Hybrid Mode) is enough
  to approve transactions, so a fully compromised device can drain a Personal Vault. The Change Delay
  protects the account's configuration, not its spending. Users holding large amounts should prefer a
  Team-style threshold across their own devices or people they trust.
- **Veto griefing**: an attacker holding one key can veto legitimate changes. In a Team Safe, the other
  Owners swap the compromised account out; in a Personal Vault, the user should move funds to a new
  Personal Vault.
- **Executor transaction is ECDSA**: after Q-day, a Wallet used as Executor can be drained of its gas
  ETH, but it never controls Safe assets. Relayer/paymaster support is planned after the MVP.
- **Verifier is unaudited upstream**; the Qlean internal audit must cover it as vendored.
- **Key Usage** is tracked off-chain; if a user signs from many devices without syncing counts, counts
  may be underestimated. Limits are far beyond realistic multisig usage.
- **Lattice exposure**: none by design (no ML-DSA/Falcon).
- **Safe modules**: unsupported in the MVP; existing ones are flagged during Migration.
