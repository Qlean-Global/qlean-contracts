# 48-hour delay with veto for sensitive account changes

Any single PQ Key can approve Safe transactions, but adding/removing keys, replacing the wallet or the
verifier, or leaving Quantum Mode only takes effect 48 hours after a PQ-signed request, and any other
registered key can veto it in that window. Entering Quantum Mode is immediate so users can react fast at
Q-day. This stops a single leaked key (for example a weak device key) from silently taking over an
account that owns several Safes, at the cost of slower legitimate changes and possible veto griefing.
