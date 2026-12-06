# Immutable EIP-1167 clone accounts with no admin

Each `QleanPQAccount` is an EIP-1167 minimal-proxy clone of one immutable implementation: cheap to
deploy, but with no upgrade path, no admin and no owner role. A key-holder cannot be overruled by Qlean,
and there is no admin key for a quantum attacker to target. The only replaceable dependency is the
Verifier, changed by the account holder through a PQ-signed, 48-hour Sensitive Change. A new account
version is adopted by swapping owners in each Safe, not by upgrading code.
