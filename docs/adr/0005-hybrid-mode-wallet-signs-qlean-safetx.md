---
status: accepted (2026-12-06, decisions Q6, Q36, Q58)
---
# Hybrid Mode by default; the wallet signs a Qlean-branded SafeTx bound to safeTxHash

Accounts start in Hybrid Mode: an approval needs a PQ signature **and** the user's wallet ECDSA
signature, so during the transition an attacker must break both. The wallet signs the Qlean-domain
EIP-712 struct `QleanSafeTx` (all SafeTx fields plus the Safe address), so MetaMask and Rabby show
"Qlean PQ Account" together with every transaction field. Because Safe only hands the account the
`safeTxHash`, the approval carries the SafeTx fields and the account recomputes Safe's hash from them
and requires an exact match before checking the wallet signature; this binds what the wallet displayed
to what Safe executes. PQ keys sign the compact `QleanApproval(hash)` digest. ECDSA never authorizes
configuration changes; Quantum Mode drops the wallet part entirely.

## Considered Options

- Wallet signs Safe's own `SafeTx` typed data: simplest contract and smallest calldata, and Rabby
  decodes Safe transactions natively, but the prompt shows the Safe instead of the Qlean name. Rejected
  by the owner for branding consistency.
- Wallet signs a Qlean struct containing only the hash: cheapest, but blind signing in the wallet.
  Rejected.

## Consequences

About 400-500 extra calldata bytes per Hybrid approval for simple transactions (more for large call
data), roughly +25-35k gas; slightly more contract code to audit (SafeTx re-hashing). Rabby's
Safe-specific decoding is not used.
