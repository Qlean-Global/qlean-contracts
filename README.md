# qlean-contracts

Smart contracts for **Qlean**, a post-quantum protection layer for Safe multisigs on Ethereum.

Qlean replaces each Safe owner with a **PQ Account**: a small, non-upgradeable smart contract that
approves Safe transactions with a hash-based **SPHINCS- (C13)** signature and, during the transition
period, the owner's normal wallet signature as well (Hybrid Mode). Assets stay in an unmodified,
canonical Safe.

> **Status: M1 implemented (2026-12-06).** Contracts and 105 tests (incl. real C13 signatures against Safe
> v1.3.0 / v1.4.1 / v1.5.0). Deployed on Sepolia (see docs/deployments.md). Not audited. Do not use with real funds.

Built on [Safe](https://safe.global) smart accounts. Qlean is not affiliated with or endorsed by the
Safe Ecosystem Foundation. "Safe" is a trademark of the Safe Ecosystem Foundation.

Qlean follows the direction of Ethereum's Lean post-quantum roadmap (hash-based signatures such as
leanSPHINCS). It is not an Ethereum Foundation project.

## How it works (one paragraph)

Each person creates a PQ Account holding at least two PQ keys (derived from a passkey, a recovery
phrase or a device key). PQ Accounts are registered as owners of a Safe. When a transaction is
executed, the Safe asks each owner's PQ Account, through EIP-1271 `isValidSignature`, whether its
approval is valid. The PQ Account checks the SPHINCS- signature with the C13 verifier and, in Hybrid
Mode, the owner's ECDSA wallet signature. A quantum attacker who breaks the wallet key still cannot
forge the hash-based signature.

## Documentation

| Doc | What it covers |
|---|---|
| [GLOSSARY.md](GLOSSARY.md) | Canonical domain terms |
| [docs/architecture.md](docs/architecture.md) | Components, layers, trust boundaries |
| [docs/contracts.md](docs/contracts.md) | Contract specification (`QleanPQAccount`, factory, verifier) |
| [docs/signer.md](docs/signer.md) | Key sources, key derivation, signer isolation, what gets signed |
| [docs/flows.md](docs/flows.md) | End-to-end flows (create, approve, execute, reject, migrate, rotate) |
| [docs/security-model.md](docs/security-model.md) | Threat model, invariants, assumptions, known limits |
| [docs/testing.md](docs/testing.md) | Internal audit and test strategy |
| [docs/background.md](docs/background.md) | Post-quantum research background and dated facts |
| [docs/deployments.md](docs/deployments.md) | Deployed addresses and deployment notes |
| [docs/adr/](docs/adr/) | Architecture decision records |

## License

MIT for Qlean code. Third-party components keep their own licenses (see [LICENSE](LICENSE)).
