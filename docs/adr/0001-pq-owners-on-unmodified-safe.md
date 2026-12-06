# Post-quantum owners on an unmodified canonical Safe

Qlean adds post-quantum protection by making each Safe owner an EIP-1271 smart account (`QleanPQAccount`)
instead of writing a new multisig or forking Safe. Safe already validates contract owners through
`isValidSignature`, so all PQ logic fits in the owner, only Qlean code needs auditing, and existing Safes
migrate with `swapOwner` while keeping their address, assets and tooling. Safe contracts are used from
their canonical deployments (v1.3.0, v1.4.1, v1.5.0) and are never redeployed or modified.

## Considered Options

- Custom PQ multisig contract: more gas-efficient, but the whole multisig would need auditing and users
  would have to move assets.
- Safe module or guard: modules bypass owner checks and add attack surface; rejected.
