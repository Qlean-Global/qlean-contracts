# Background research (dated facts)

Compiled 2026-12-06 from public sources. Facts about the outside world change quickly: **re-verify
before relying on anything here**. Each item lists where it came from.

## 1. Why quantum matters for Ethereum

- Shor's algorithm breaks elliptic-curve and pairing cryptography (secp256k1 ECDSA, BLS, KZG,
  Groth16/PLONK on BN254). Grover only weakens hash functions, which stay safe at adequate sizes.
- An Ethereum address is `keccak(pubkey)[12:]`; the public key becomes visible once the account signs a
  transaction, after which a quantum attacker could derive the private key.
- NIST plans to deprecate ECDSA by 2030 and disallow it by 2035 (ethereum.org quantum-resistance page).
- The EF post-quantum team (pq.ethereum.org) places cryptographically relevant quantum computers in the
  early-to-mid 2030s but stresses migration lead time.

## 2. Vitalik Buterin's post-quantum direction

- **Quantum emergency hard fork (ethresear.ch, 2024-03-09)**: on a sudden quantum break, roll back to
  before mass theft, disable ECDSA transactions, and let users recover funds with a STARK proving
  knowledge of the hash preimage (seed) behind their key.
- **Quantum resistance roadmap (X thread, 2026-02-26)**: four vulnerable areas and fixes:
  consensus BLS -> hash-based signatures (Winternitz variants, leanXMSS) aggregated with STARKs;
  data availability KZG -> STARK-based, max out 1D DAS (PeerDAS); EOA ECDSA -> native account
  abstraction (EIP-8141) with quantum-resistant signatures; application ZK proofs -> STARKs with
  protocol-level recursive aggregation. Choosing "Ethereum's last hash function" (Poseidon2 with extra
  rounds, Poseidon1, or BLAKE3) is an upstream decision.
- **leanPCS (X, 2026-11-16)**: Vitalik went "from thinking leanPCS is total bull to being a total bull".
  EIP-8288 aggregation can be built three ways: leanSPHINCS (one hash-based signature type), leanSTARK
  (fully general, needs a new ISA, "Ethereum moving beyond the EVM"), and leanPCS (general and quick to
  ship; his preferred route to "the cryptographic proof singularity").
- **Execution-layer PQ transition (X, 2026-12-04)**: protocol needs EIP-8141 (Frames) plus a way to set
  code permanently for existing accounts (e.g. SETCODEFROM) and a leanSPHINCS frame. "The bulk of the
  work is on the wallet side": a standardized, formally verified leanSPHINCS smart account usable today
  via an EVM implementation. "For most users, you basically just need to wait for the leanSPHINCS
  wallet to come out, and then switch to it - **and if you have a multisig, switch the signers to it**."
  This is the direct inspiration for Qlean.
- **Privacy is slower (X, 2026-12-04)**: gas today: ECDSA sig 4,160; ZK-SNARK ~250k; leanSPHINCS sig
  ~100-300k; quantum-safe STARK ~8M. EIP-8288 would bring STARK and leanSPHINCS verification under 25k,
  ultimately ~4k gas. Short term: keep pairing-based privacy tools but keep less money in them.
- **L2 reframing (X, 2026-02)**: the original rollup-centric vision "no longer makes sense"; do not
  build "copypasta EVM chains"; L2s should bring something new (privacy, app-specific efficiency,
  ultra-low latency). Relevant if Qlean ever considers its own chain.
- **Lattice news (ethresear.ch, 2026-12-01)**: after the 2026-11-30 results, ring-LWE and module-LWE
  were hit by "for now galactic, but nevertheless serious" quantum attacks; plain LWE untouched; we need
  alternative primitives as backup. On 2026-12-03 he criticised "vagueposting" of cryptographic results.

## 3. Ethereum protocol status

| Item | Status (2026-12-06) | Source |
|---|---|---|
| EIP-8141 Frame Transactions (native AA) | Scheduled for Inclusion in Hegota (2027), devnets running, design may still change; 100k-gas validation cap in the canonical mempool | christinedkim.substack.com ACDE #244; eip8141.io FAQ |
| EIP-8288 In-mempool signature and proof aggregation | **Draft** (created 2026-06-03, Buterin + Coratger); reference implementation "TBD"; spec lists leanSPHINCS (0x10) and leanSTARK (0x11), not yet leanPCS | eips.ethereum.org/EIPS/eip-8288 |
| EF roadmap (strawmap) | I*: PQ key registry; J*: PQ sig precompiles; L*: PQ attestations, leanVM; M*: PQ sig aggregation, PQ blobs | pq.ethereum.org |
| Lean Ethereum code | github.com/leanEthereum (leanSpec, leanSig, leanMultisig) | pq.ethereum.org |

## 4. Anthropic lattice papers (2026-11-30)

Four theoretical papers describing a quantum algorithm asymptotically faster against the structured
lattice problems behind ML-KEM and ML-DSA. Only effective at sizes far beyond deployed parameters
("galactic"); at real sizes slower than existing attacks; not peer reviewed at the time. Consequence for
Qlean: prefer hash-based signatures; avoid ML-DSA/Falcon as the primary scheme.

## 5. SPHINCS- (Ethereum-optimised SPHINCS+ variants)

Repo `nconsigny/SPHINCs-` (MIT, Nicolas Consigny, nicolas@ethereum.org); ethresear.ch post "SPHINCS
minus: efficient stateless post-quantum signature verification on the EVM". All labelled "research
prototype, not audited". Data from the README (October/November 2026):

| Scheme | Sig | Verify (pure) | Signing (hashes) | Security notes |
|---|---|---|---|---|
| **C13** (Qlean choice) | 3,688 B | ~105k | ~10 M, stateless | 128-bit up to 2^20 sigs; verifier pinned by a Lean model |
| C7 | 3,704 B | ~96k | 4.3 M | 128-bit up to 2^20 |
| C12 | 6,592 B | ~204k | 37 K | degrades past 2^14; past signer bug B-01 |
| leanSphincs-f | 4,660 B | ~44k | small, needs cached keygen | 2^21-2^26 estimated |
| leanSphincs-layered (EthLib spec) | 7,740 B | ~82k | ~0.5 M | 2^30 proved; Python signer only |
| SLH-DSA-SHA2-128-24 (FIPS 205 style) | 3,856 B | ~142k | ~1 B | NIST-aligned, slow signer |

- Transactions are priced by the calldata floor (~64 gas per signature byte), so smaller signatures win
  on mainnet.
- C13 Sepolia verifier: `0xc6f4009D4a8220527b849670431Cbde5FeD8A5F2` (263,064 gas standalone verify tx).
- C13 signer: Rust crate `sphincs-c13-signer` in `signers/signer-wasm` (WASM-capable).
- `SphincsOwnerAccount` prototype: unmodified Safe (v1.4.1, v1.5.0, main) with leanSphincs-f owners on an
  EIP-8141 chain; 2-signer tx 647,674 gas, 3-signer 952,826 gas. Validates the Qlean concept.

## 6. Other ecosystems

- **BNB Chain**: BEP-713 four-phase PQ roadmap (draft); BEP-736 precompiles ML-DSA-44 at `0x101`
  (10,000 gas) and SLH-DSA-SHA2-128s at `0x102` (60,000 gas), merged as draft 2026-12-03; testnet target
  4-8 weeks from 2026-12-03. May 2026 test replacing ECDSA with ML-DSA cut throughput by ~35-40%.
  45 active validators (21 per epoch). Out of scope for Qlean (Ethereum only).
- **Starknet**: STARK proofs (hash-based) + native AA; Falcon-512 account on mainnet since July 2026;
  full PQ targeted for 2027. Non-EVM (not MetaMask/Rabby compatible).
- **ZK rollups in general**: most wrap STARKs in Groth16/PLONK over BN254 for cheap L1 verification;
  that wrapper is quantum-vulnerable.
- **L2 maturity**: Base, Arbitrum One, OP Mainnet are Stage 1 (ETHBEAT, formerly L2BEAT). Arbitrum paused
  new Stylus activations on 2026-10-02.

## 7. Safe

- Safe Ecosystem Foundation Q3 2026: $57.64B held in Safe accounts, 65.7M accounts, 400+ chains.
- Ethereum held ~86.6% of Safe value in Q1 2025 (Blockworks).
- Canonical deployments exist for v1.3.0, v1.4.1 and v1.5.0 (`safe-global/safe-deployments`); v1.5.0
  is canonical on Ethereum mainnet and Sepolia.
- EIP-1271: v1.3.0 and v1.4.1 call legacy `isValidSignature(bytes,bytes)` -> `0x20c13b0b`; v1.5.0 calls
  `isValidSignature(bytes32,bytes)` -> `0x1626ba7e`.
- Licenses: `safe-smart-account` LGPL-3.0; `safe-wallet-monorepo` GPL-3.0. Trademark policy: use the
  name only descriptively; no logo as part of another brand.

## 8. Wallets and passkeys

- Rabby does **not** support MetaMask Snaps; Snaps exist only in the MetaMask extension, and key-deriving
  Snaps need a security audit before listing. This is why Qlean's PQ signing lives in its own Signer.
- WebAuthn PRF support: see [signer.md](signer.md) §2.

## 9. Existing post-quantum wallet projects (prototypes)

ZKNox `pq-account` (ERC-4337 hybrid ECDSA + Falcon/ML-DSA), `krzysu/pq-wallet` (ERC-7579 validator),
LimeChain FlyFlow, QuantumShield (OP Stack L2 + ML-DSA Snap), Quantum Wallet Snap (ML-DSA-65),
EthVaultPQ, winternitz.app (quantum emergency docs), ETHGlobal projects Agile Wallet (crypto agility,
break signals) and Winterlock (WOTS+ with keyed nonces). None targets "PQ owners for existing Safes with
passkeys and any wallet" as a product, which is Qlean's niche.

## 10. Mainnet cost snapshot (2026-12-06)

Gas price ~0.127 gwei (base fee 0.09-0.33 gwei over ~1,024 blocks); ETH ~$1,387 (Coinbase spot).
