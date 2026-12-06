# Deployments

## Sepolia (chain id 11155111) - 2026-12-06

| Contract | Address | Tx | Block | Gas used |
|---|---|---|---|---|
| C13 Verifier (`SphincsC13Asm`, vendored @ `61b63f1`) | `0xd9813FEfbe3A40A42ecFCb8062c1056f143A107b` | `0xf01e7e6c42ec5efd423a38cf97f13ce570948dee53ccc8dbfd17138131206d48` | 12281214 | 2,049,608 |
| `QleanPQAccountFactory` | `0xeCa747D2F618e2A1b230794f3Aa014a889B8aD47` | `0x54c477d8cf39e25fe0019405ebc1ea65cc705de63c411693422f214eadfc4929` | 12281215 | 12,739,462 (incl. implementation) |
| `QleanPQAccount` implementation (deployed by the factory) | `0xE60Dbe82864964F84DCE6D91a8De20D81b916E26` | same as factory | 12281215 | - |

- Deployer: `0xD23e3af00A85D2e5dcdF60Bf508462B31d5AE021` (**testnet deployer; never use this key for mainnet
  deployments**).
- Deployed with `script/Deploy.s.sol`; broadcast logs in `broadcast/Deploy.s.sol/11155111/`.
- Not yet verified on Etherscan (no API key configured).
- Post-deployment checks: `factory.implementation()`, `factory.defaultVerifier()` and `implementation.factory()`
  all point at each other; runtime code sizes 1,191 / 1,126 / 6,774 bytes.

### Public smoke-test account

| Item | Value |
|---|---|
| PQ Account | `0xfb3db17446989916d53E5752B62C181c286f6e07` (Quantum Mode, no wallet, 2 keys) |
| Created by | `script/Smoke.s.sol`, tx `0xf2f7bdee12055a8aa784f338976089bafeedefd768e21fdeccbc6eed6ce621b5`, block 12281218, **1,293,172 gas** |
| Keys | **Deterministic public test keys**: C13 seed material = `keccak256("qlean sepolia smoke key 0")` and `keccak256("qlean sepolia smoke key 1")`. Anyone can sign for this account; testnet demo only |

Verified against this account (automated, `qlean-app` protocol tests): every Qlean digest computed off-chain
matches the contract, and an approval signed by the in-browser WASM signer returns `0x1626ba7e` from
`isValidSignature` (a different hash returns `0xffffffff`).

### Notes

- **Sepolia runs Glamsterdam** (since 2026-10-06), including **EIP-8037** state-creation repricing (1,530 gas
  per new state byte, metered separately). Foundry's local EVM does not model it, so local simulations
  underestimate contract creation and new storage by roughly 5x. Deploy with node-side gas estimation:
  `forge script ... --broadcast --slow --skip-simulation`.
- Public RPC reliability varied; `https://sepolia.gateway.tenderly.co` worked well for broadcasting.
- Product impact once Glamsterdam reaches mainnet: creating a PQ Account costs ~1.3M gas (about $0.23 at
  0.13 gwei and ETH $1,387). Optimisation candidate: pack each 16-byte `pkSeed`/`pkRoot` pair into one storage
  slot and avoid storing keys twice (array + mapping).

## Canonical Safe contracts used by Qlean (not deployed by Qlean)

Qlean never deploys or modifies Safe (ADR-0001). The app creates users' Safes through Safe's own canonical
v1.5.0 deployments (from `safe-global/safe-deployments`; same addresses on Sepolia and Ethereum mainnet,
code presence checked on both on 2026-12-06):

| Contract | Address |
|---|---|
| `Safe` v1.5.0 (L1 singleton, used on mainnet) | `0xFf51A5898e281Db6DfC7855790607438dF2ca44b` |
| `SafeL2` v1.5.0 | `0xEdd160fEBBD92E350D4D398fb636302fccd67C7e` |
| `SafeProxyFactory` v1.5.0 | `0x14F2982D601c9458F93bd70B218933A6f8165e7b` |
| `CompatibilityFallbackHandler` v1.5.0 | `0x3EfCBb83A4A7AfcB4F68D501E2c2203a38be77f4` |

No Safe has been created on Sepolia yet; Safe integration is tested locally against the unmodified Safe
v1.3.0 / v1.4.1 / v1.5.0 sources (`test/SafeIntegration.t.sol`). Real Safes on Sepolia come with the web app
(milestones M4/M5).

## Ethereum mainnet

Not deployed. Mainnet will use a new deployer key that has never been exposed (hardware wallet or encrypted
keystore).
