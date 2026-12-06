# Hash-based SPHINCS- C13 signatures, verifier vendored unchanged

PQ Keys use SPHINCS- **C13** (WOTS+C / FORS+C, 3,688-byte signatures) because its security rests only on
hash functions, it has the smallest signature of the SPHINCS- family (calldata dominates mainnet cost),
it is stateless (keys can be re-derived from a passkey without caching), and its verifier is pinned by a
Lean formal model upstream. The verifier is vendored byte-for-byte from `nconsigny/SPHINCs-` (MIT) at a
pinned commit and must never be edited, or the formal results stop applying.

## Considered Options

- ML-DSA / Falcon (lattice): cheaper with precompiles elsewhere, but structured-lattice assumptions took
  a theoretical quantum hit on 2026-11-30; rejected as primary scheme.
- leanSphincs-f / leanSphincs-layered: closer to the leanSPHINCS name, but larger signatures, unproved
  lifetimes (-f) or immature signers (layered). Qlean can move to the final leanSPHINCS later by
  migrating owners to new PQ Accounts.
