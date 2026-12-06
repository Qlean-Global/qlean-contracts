# Contract specification

Status: design (2026-12-06), to be implemented in milestone M1. This document is the source of truth
for on-chain behaviour. Terms follow [GLOSSARY.md](../GLOSSARY.md).

## 1. Contracts

| Contract | Origin | Deployed by | Upgradeable |
|---|---|---|---|
| `QleanPQAccount` (implementation) | Qlean | Qlean, once per version | No |
| `QleanPQAccount` clones (one per person) | EIP-1167 minimal proxy | `QleanPQAccountFactory` | No |
| `QleanPQAccountFactory` | Qlean | Qlean, once per version | No |
| `SphincsC13Asm` (C13 Verifier) | Vendored, **unchanged**, from `nconsigny/SPHINCs-` | Qlean, once | No (stateless `pure`) |
| Safe singleton / `SafeProxyFactory` / `CompatibilityFallbackHandler` | Canonical Safe | Already deployed | n/a, never touched |

No contract has an owner, admin, pauser, fee recipient, `selfdestruct`, arbitrary `call` or
`delegatecall`. `QleanPQAccount` has no `receive`/`fallback` (it never holds funds) and cannot make
outgoing calls other than the `staticcall` to its Verifier, so it can never be used to call Safe's
`approveHash`.

Dependencies: OpenZeppelin Contracts (MIT) for `Clones`, `ECDSA` (malleability-safe recovery) and
EIP-712 helpers. Pin versions at scaffold time.

## 2. C13 Verifier (vendored)

- Source: `src/keccak/SPHINCs-C13Asm.sol`, contract `SphincsC13Asm`, MIT, Nicolas Consigny.
- Pin: **`61b63f1aa07c630747db080f65fc5f9e23141d2d`** (upstream `main`, 2026-11-19). Vendored at
  `src/vendor/sphincs-minus/SPHINCs-C13Asm.sol`; `script/check-verifier-pin.sh` checks it is byte-identical to
  the pinned submodule `lib/sphincs-minus`. The code must stay identical to upstream so the Lean/Verity proofs in
  upstream `verity/` keep applying.
- Interface:
  ```solidity
  function verify(bytes32 pkSeed, bytes32 pkRoot, bytes32 message, bytes calldata sig)
      external pure returns (bool valid);
  ```
- Behaviour to respect: **reverts** if `sig.length != 3688`; rejects non-canonical public keys (the low
  128 bits of `pkSeed` and `pkRoot` must be zero; values are 16-byte, top-aligned).
- Parameters: WOTS+C / FORS+C, h=22, d=2, a=19, k=7, w=8, 3,688-byte signatures, 128-bit security up
  to 2^20 signatures per key (stateless).
- Upstream already deployed one on Sepolia: `0xc6f4009D4a8220527b849670431Cbde5FeD8A5F2` (standalone
  verify tx measured at 263,064 gas, dominated by calldata). Qlean deploys its own pinned copy.

## 3. `QleanPQAccount`

### 3.1 State

```solidity
enum Mode { Hybrid, Quantum }

struct PQKey { bytes32 pkSeed; bytes32 pkRoot; }     // C13 public key, both top-aligned 16 bytes

mapping(bytes32 keyId => PQKey) keys;                // keyId = keccak256(abi.encode(pkSeed, pkRoot))
uint256 keyCount;                                    // MIN_KEYS <= keyCount <= MAX_KEYS
address wallet;                                      // ECDSA factor; may be 0 only in Quantum Mode
Mode    mode;
address verifier;                                    // C13 Verifier
uint256 configNonce;                                 // replay protection for config signatures
mapping(bytes32 changeId => uint256 executeAfter) pendingChanges;
```

Constants: `MIN_KEYS = 2`, `MAX_KEYS = 8`, `CHANGE_DELAY = 48 hours`.

### 3.2 Initialization

`initialize(address verifier, address wallet, Mode mode, PQKey[] keys)`: callable once, only by the
factory, in the same transaction as the clone deployment. The implementation contract disables
initialization in its constructor. Requirements: `MIN_KEYS <= keys.length <= MAX_KEYS`, no duplicate
keys, every key canonical (low 128 bits zero), `verifier` has code, `wallet != 0` if `mode == Hybrid`.

### 3.3 EIP-1271: approving Safe transactions

Two entry points, because canonical Safe versions use different EIP-1271 flavours (verified against
Safe sources on 2026-12-06):

| Safe version | Call made by Safe | Hash used by Qlean | Magic value on success |
|---|---|---|---|
| v1.5.0 | `isValidSignature(bytes32 dataHash, bytes sig)` | `dataHash` | `0x1626ba7e` |
| v1.3.0, v1.4.1 | `isValidSignature(bytes data, bytes sig)` (legacy) | `keccak256(data)` (equals `safeTxHash`) | `0x20c13b0b` |

On failure both return `0xffffffff` (never the magic value). Both are `view` and must not revert on
malformed input; a reverting Verifier call counts as invalid (use a `staticcall`/try pattern).

**Approval signature encoding** (`sig`, tightly packed where possible to minimise calldata, which
costs about 64 gas per byte under the current calldata floor):

```
offset  size      field
0       1         version         = 0x01
1       32        keyId
33      3688      pqSig           C13 signature over QleanApproval(hash)
--- Hybrid Mode only (absent in Quantum Mode) ---
3721    65        walletSig       r ‖ s ‖ v over the QleanSafeTx digest (section 3.5)
3786    variable  safeTx          abi.encode(safe, to, value, data, operation, safeTxGas, baseGas,
                                             gasPrice, gasToken, refundReceiver, nonce)
```

Quantum Mode approvals are exactly 3,721 bytes. Hybrid Mode approvals are 3,786 bytes plus the
ABI-encoded SafeTx (about 400-500 bytes for a simple transfer; the call `data` is duplicated, so large
calls add more).

**Validation `_validate(hash, sig)`**:

1. `version == 0x01`; length is exactly 3,721 (no wallet part) or greater than 3,786 (wallet part).
2. `keys[keyId]` exists.
3. `digest = approvalDigest(hash)` (section 3.5) and `verifier.verify(pkSeed, pkRoot, digest, pqSig)`
   returns `true` without reverting.
4. If `mode == Hybrid`:
   1. The wallet part is present and `safeTx` decodes.
   2. **Binding check**: recompute Safe's own hash from the decoded fields and require it to equal `hash`:
      `keccak256(0x19 ‖ 0x01 ‖ safeDomainSeparator(safe) ‖ keccak256(abi.encode(SAFE_TX_TYPEHASH, to,
      value, keccak256(data), operation, safeTxGas, baseGas, gasPrice, gasToken, refundReceiver, nonce)))`
      with `safeDomainSeparator(safe) = keccak256(abi.encode(DOMAIN_SEPARATOR_TYPEHASH, block.chainid,
      safe))`. Constants (identical in Safe v1.3.0, v1.4.1 and v1.5.0, verified 2026-12-06):
      `DOMAIN_SEPARATOR_TYPEHASH = 0x47e79534a245952e8b16893a336b85a3d9ea9fa8c573f3d803afb92a79469218`
      (`EIP712Domain(uint256 chainId,address verifyingContract)`),
      `SAFE_TX_TYPEHASH = 0xbb8310d486368db6bd6f849402fdd73ad53d316b5a4b2644ad6efe0f941286d8`.
      Without this check a compromised frontend could show the wallet different details from the
      transaction actually executed.
   3. `ECDSA.recover(qleanSafeTxDigest(safeTx), walletSig) == wallet` (low-s enforced, `v` in {27, 28}).
      The Wallet signs the **Qlean-domain `QleanSafeTx` typed data**, so MetaMask and Rabby show
      "Qlean PQ Account" plus every transaction field (ADR-0005).
5. If `mode == Quantum`: any wallet part is ignored.

There is **no** code path in which an ECDSA signature alone, or any non-PQ input, yields the magic
value.

### 3.4 Configuration changes

All configuration changes are authorized **only by a PQ Key signature** (never by `wallet`), may be
submitted by anyone (relaying is safe), and consume `configNonce`.

A change is `abi.encode(uint256 changeType, bytes32 a, bytes32 b)` (exactly 96 bytes; unused words must be
zero):

| Change (`changeType`) | Payload | Class | Effective |
|---|---|---|---|
| `SetMode` (4) to Quantum, from Hybrid | `a` = 1 | Tightening | Immediately |
| `SetMode` (4) to Hybrid, from Quantum | `a` = 0 (requires `wallet != 0`) | Sensitive | After 48 h |
| `AddKey` (0) | `a` = pkSeed, `b` = pkRoot | Sensitive | After 48 h |
| `RemoveKey` (1) | `a` = keyId | Sensitive | After 48 h |
| `SetWallet` (2) | `a` = address (0 allowed only in Quantum Mode) | Sensitive | After 48 h |
| `SetVerifier` (3) | `a` = address (must have code) | Sensitive | After 48 h |

Functions:

```solidity
function requestChange(bytes calldata change, bytes32 keyId, bytes calldata pqSig) external;
function executeChange(bytes calldata change, uint256 nonce) external;      // anyone, after the delay
function vetoChange(bytes32 changeId, bytes32 keyId, bytes calldata pqSig) external;
function computeChangeId(bytes calldata change, uint256 nonce) external pure returns (bytes32);
```

- Semantic constraints are checked both at request time (fail early) and again at execution.
- Setting the mode to the current mode reverts (`InvalidMode`).
- `requestChange`: PQ signature over `changeDigest(keccak256(change), configNonce)`. Tightening changes
  apply at once. Sensitive changes store `pendingChanges[id] = block.timestamp + CHANGE_DELAY` where
  `id = keccak256(abi.encode(change, nonce))`. Increments `configNonce`.
- `executeChange`: requires the pending entry to exist and its time to have passed; re-checks every
  constraint at execution time (`MIN_KEYS`/`MAX_KEYS`, canonical and non-duplicate key, code at the
  verifier, wallet rule); applies; deletes the entry.
- `vetoChange`: PQ signature from **any registered key** over `vetoDigest(id, configNonce)`; deletes the
  pending entry; increments `configNonce`.
- Several pending changes may coexist. A change is applied only if it is still valid when executed.
- **Scheme changes**: `SetVerifier` is meant for verifiers of the **same scheme** (for example a future
  C13 precompile or frame-based implementation). Moving to a different scheme (for example the final
  leanSPHINCS) means creating a new PQ Account and swapping it into each Safe with `swapOwner`,
  because registered keys are scheme-specific.

### 3.5 Signed digests (EIP-712)

Domain for every Qlean digest (PQ Key and Wallet signatures):
`EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)` with
`name = "Qlean PQ Account"`, `version = "1"`, `verifyingContract = this account`.

| Type | Struct | Used for |
|---|---|---|
| `QleanApproval` | `QleanApproval(bytes32 hash)` | Approving a Safe transaction (`hash` = `safeTxHash`) |
| `QleanSafeTx` | `QleanSafeTx(address safe,address to,uint256 value,bytes data,uint8 operation,uint256 safeTxGas,uint256 baseGas,uint256 gasPrice,address gasToken,address refundReceiver,uint256 nonce)` | **Wallet** (ECDSA) signature in Hybrid Mode; same domain, signed by the Wallet, not by a PQ Key |
| `QleanChange` | `QleanChange(bytes32 changeHash,uint256 nonce)` | `requestChange` |
| `QleanVeto` | `QleanVeto(bytes32 changeId,uint256 nonce)` | `vetoChange` |

For PQ Keys, the 32-byte EIP-712 digest is passed as `message` to the C13 Verifier. Binding to `chainId` and the
account address prevents cross-chain and cross-account replay; `safeTxHash` already binds the Safe
address, the chain and the Safe nonce.

### 3.6 Events

`Initialized(verifier, wallet, mode, keyIds)`, `ChangeRequested(changeId, nonce, change, executeAfter)`,
`ChangeExecuted(changeId)`, `ChangeVetoed(changeId, vetoKeyId)`, `KeyAdded(keyId)`,
`KeyRemoved(keyId)`, `WalletChanged(wallet)`, `VerifierChanged(verifier)`, `ModeChanged(mode)`.

The app shows a prominent warning for any `ChangeRequested` on an account the user owns.

## 4. `QleanPQAccountFactory`

```solidity
constructor(address defaultVerifier);   // deploys the implementation itself; both stored as immutables
function createAccount(bytes32 userSalt, address wallet, Mode mode, PQKey[] calldata keys)
    external returns (address account);
function predictAccount(address creator, bytes32 userSalt) external view returns (address);
```

- `salt = keccak256(abi.encode(msg.sender, userSalt))`: binding the salt to the caller prevents
  front-running an address with different keys.
- Deploys the clone with CREATE2 and calls `initialize` in the same transaction.
- The clone address does not depend on the keys, so the Signer can learn the address first and use it
  in key derivation (`info = account ‖ keyIndex`, see [signer.md](signer.md)).
- Emits `AccountCreated(account, creator, wallet, mode)`.

## 5. Creating Safes (no Qlean contract involved)

New Safes are created by the app through the canonical `SafeProxyFactory.createProxyWithNonce` with the
canonical Safe **v1.5.0** singleton (`Safe`, the L1 variant, on mainnet) and the canonical
`CompatibilityFallbackHandler`. Owners are PQ Account addresses. No modules, no guard.

- Personal Vault: owners = [one PQ Account], threshold = 1.
- Team Safe: owners = the PQ Accounts of all members, threshold chosen by the creator.

## 6. Executing (no Qlean contract involved)

Any Executor calls `Safe.execTransaction(...)` with `signatures` in Safe's contract-signature format,
owners sorted ascending by address:

```
static part, 65 bytes per owner:  r = owner address (left-padded) | s = offset of dynamic part | v = 0
dynamic part, per owner:          uint256 length | approval signature bytes (3,721, or 3,786 + SafeTx)
```

During a Migration the Safe still has classical owners; their standard 65-byte ECDSA signatures
(Safe `SafeTx` EIP-712) are packed in the static part as usual.

Rejection of a queued Proposal = a Safe transaction to the Safe itself, value 0, empty data, same
nonce, approved with the same Threshold.

## 7. Gas (measured in M1, 2026-12-06)

Execution gas measured in Foundry with real C13 signatures against unmodified Safe (excludes the 21k
intrinsic cost and calldata). Identical within ~1% across Safe v1.3.0, v1.4.1 and v1.5.0.

| Scenario | Execution gas | Signatures blob |
|---|---|---|
| `isValidSignature`, Hybrid, one approval | ~137k | 4,267 B (approval incl. SafeTx for a simple transfer) |
| Personal Vault 1-of-1, Hybrid (`execTransaction`) | ~217k | 4,267 B |
| Personal Vault 1-of-1, Quantum | ~207k | 3,818 B |
| Team Safe 2-of-3, Hybrid | ~365k | 8,534 B |

Total transaction gas = max(21k + calldata + execution, calldata floor). With today's mainnet rules (EIP-7623
floor, 16 gas per non-zero calldata byte) a 2-of-3 Hybrid execution is about **0.5-0.55M gas**; under a
64-gas-per-byte floor (as already measured on Sepolia upstream) it would be about 0.6M gas. At 0.13 gwei
and ETH at about $1,387 that is roughly **$0.10 per execution**.

Configuration changes measured on Sepolia (Glamsterdam) from the browser Signer: `requestChange` (AddKey, real C13
signature, new pending-change slot) **428,292 gas**; `vetoChange` succeeded (pending entry cleared).

**Glamsterdam (EIP-8037) changes creation costs.** Measured on Sepolia, where Glamsterdam is live: verifier
deployment 2.05M gas, factory + implementation 12.74M gas, **PQ Account creation 1.29M gas** (local
pre-Glamsterdam estimates: ~0.4M, ~2.4M, ~0.2M). Safe executions create almost no new state, so they are
mostly unaffected apart from calldata pricing. See [deployments.md](deployments.md).
