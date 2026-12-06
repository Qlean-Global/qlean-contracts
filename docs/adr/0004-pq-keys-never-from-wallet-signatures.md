# PQ keys come from passkey PRF, recovery phrase or device key, never from wallet signatures

PQ key material is derived (HKDF, domain-separated by account and key index) only from a WebAuthn
passkey PRF output (preferred), a Qlean-generated 24-word recovery phrase, or a password-encrypted
device key. Deriving it from a wallet signature (a common pattern) is forbidden: a quantum attacker who
recovers the ECDSA private key could reproduce that signature and therefore the PQ key, defeating the
whole product.

## Consequences

Users must manage at least two PQ key sources. Passkeys make this nearly invisible on modern devices;
Windows 10 and other non-PRF devices fall back to device keys.
