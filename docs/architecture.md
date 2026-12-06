# Architecture

Status: design (2026-12-06). Terms follow [GLOSSARY.md](../GLOSSARY.md).

## Goal

Make existing and new Safes resistant to a quantum attacker who can recover private keys from
elliptic-curve public keys (Shor's algorithm), **today**, on Ethereum mainnet, without modifying Safe
and without forcing users to abandon their current wallets.

## Layers

```
 Person (one per Owner)                 Ethereum mainnet
 ┌───────────────────────────┐          ┌───────────────────────┐      ┌──────────────────────┐
 │ Signer (signer.qlean.global)│ PQ sig  │  PQ Account           │◀─────│  Safe (canonical,    │
 │  - Passkey PRF / Recovery  │────────▶│  (QleanPQAccount       │ 1271 │  unmodified)         │
 │    Phrase / Device Key     │         │   EIP-1167 clone)      │─────▶│  holds the assets    │
 │  - C13 key derivation+sign │         │  - PQ Keys (>= 2)      │magic │  threshold, owners   │
 │ Wallet (MetaMask, Rabby)   │ ECDSA   │  - Wallet address      │value │                      │
 │  - Hybrid-mode signature   │────────▶│  - Mode                │      └──────────▲───────────┘
 │  - pays gas as Executor    │         │  - Verifier address ───┼──▶ C13 Verifier│(shared, pure)
 └───────────────────────────┘          └───────────────────────┘                 │
          │  Proposals / Approvals                                                │ execTransaction
          ▼                                                                       │ (any Executor)
 ┌───────────────────────────┐                                                    │
 │ Coordination Server        │──────────── fully approved Proposal ──────────────┘
 │ (availability only)        │
 └───────────────────────────┘
```

| Component | Repo | Trust | Notes |
|---|---|---|---|
| Safe singleton, proxy factory, fallback handler | canonical (Safe) | Trusted, battle-tested | v1.3.0, v1.4.1, v1.5.0 supported; never redeployed or modified |
| `QleanPQAccount` implementation + clones | `qlean-contracts` | Trusted after internal audit | Immutable; one clone per person |
| `QleanPQAccountFactory` | `qlean-contracts` | Trusted after internal audit | CREATE2 clones, atomic init |
| C13 Verifier | vendored from `nconsigny/SPHINCs-` | Trusted (formally verified model, unaudited) | Stateless `pure` verify; shared by all accounts |
| Signer | `qlean-app` | Trusted on the user's device | Separate origin; derives keys; shows what is signed |
| Web app | `qlean-app` | Untrusted for authorization | UI, Proposal drafting, status display |
| Coordination Server + Supabase DB | `qlean-app` | **Availability only** | Stores Proposals/Approvals; every signature is re-checked on-chain |
| Wallet (MetaMask, Rabby, any EIP-6963) | user | Trusted until Q-day | Hybrid-mode factor, gas payer |
| Executor | anyone | Untrusted | Cannot alter an approved Proposal (Safe hashes all fields) |

## Why this shape

- **Safe stays unmodified** (ADR-0001): Safe already supports contract owners via EIP-1271, so all PQ
  logic lives in the owner, not the multisig. Only Qlean code needs auditing; existing Safes migrate
  with `swapOwner` and keep their address and assets.
- **One PQ Account per person, reusable across Safes**: a person can own many Safes with one account,
  and the PQ Account's Change Delay protects all of them at once.
- **Hash-based signatures** (ADR-0002): security rests only on hash functions; lattice assumptions
  behind ML-DSA were hit by a (galactic, theoretical) quantum attack on 2026-11-30.
- **Hybrid Mode by default** (ADR-0005): an attacker must break both the classical wallet and the PQ
  key during the transition period.
- **Direct `execTransaction`, no ERC-4337** (ADR-0007): fewest moving parts; the Executor is
  untrusted and only pays gas.

## Chains

- Production: **Ethereum mainnet only** (ADR-0008).
- Testing: **Sepolia**. A C13 verifier deployed by the upstream authors already exists on Sepolia at
  `0xc6f4009D4a8220527b849670431Cbde5FeD8A5F2` (useful for early tests; Qlean will deploy its own
  pinned copy).

## Data flow of one approval (Hybrid Mode, Safe v1.5.0)

1. The web app builds the SafeTx and computes `safeTxHash` (Safe EIP-712 digest).
2. The Signer independently recomputes `safeTxHash` from the SafeTx fields, shows a decoded summary,
   and signs the Qlean approval digest (see [signer.md](signer.md)) with one PQ Key.
3. The Wallet signs the Qlean-domain `QleanSafeTx` EIP-712 typed data (MetaMask/Rabby show
   "Qlean PQ Account" and every transaction field). The PQ Account later recomputes `safeTxHash`
   from those fields to bind the wallet signature to the executed transaction.
4. The app packs both into one PQ Account signature and posts the Approval to the Coordination
   Server.
5. When the Threshold is met, any Executor calls `Safe.execTransaction` with all Approvals packed in
   Safe's contract-signature format.
6. Safe calls `isValidSignature` on each owner PQ Account; each returns the magic value only if its
   checks pass.

## Out of scope for the protocol layer

- Making Ethereum L1 itself post-quantum (consensus BLS, transaction ECDSA, KZG blobs). Qlean protects
  **authorization of Safe transactions**; the Executor's own transaction is still ECDSA-signed (it only
  pays gas). See [security-model.md](security-model.md).
- Off-chain message signing through the Safe (`SafeMessage`), batch transactions (MultiSend), Safe
  modules and guards: not supported in the MVP.
