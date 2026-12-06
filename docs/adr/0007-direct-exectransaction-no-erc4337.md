# Direct execTransaction, no ERC-4337

Fully approved proposals are executed by any wallet calling `Safe.execTransaction` directly; Safe checks
each PQ owner through EIP-1271. No bundler, EntryPoint, paymaster or relayer is involved in the MVP, so
there is no extra infrastructure to trust or operate. The executor only pays gas and gains no authority.
After Q-day the executor's own ECDSA transaction is still breakable, but only its gas ETH is at risk;
gasless relaying is planned after the MVP.
