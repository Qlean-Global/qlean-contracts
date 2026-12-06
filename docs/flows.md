# Flows

Status: design (2026-12-06). Terms follow [GLOSSARY.md](../GLOSSARY.md). On-chain details are in
[contracts.md](contracts.md), key handling in [signer.md](signer.md), screens in
`qlean-app/docs/ux.md` (private).

## F1. Create a PQ Account

1. User connects a **Wallet** (any EIP-6963 wallet: MetaMask, Rabby, ...) and signs in with SIWE.
2. App picks a random `userSalt` and calls `predictAccount(wallet, userSalt)` to learn the future
   **PQ Account** address.
3. The **Signer** creates the first **Key Source** (Passkey preferred, Device Key if PRF is
   unavailable) and derives key index 0 for that address.
4. The Signer creates the second Key Source: a **Recovery Phrase** (shown once, user confirms random
   words) or a Passkey on another device. Derives key index 1.
5. The Wallet sends `createAccount(userSalt, wallet, Hybrid, [key0, key1])` and pays gas.
   (Advanced users may choose Quantum Mode from the start, with or without a Wallet address.)
6. App records the account, its keys (labels, kinds, indices) and the Wallet on the Coordination
   Server.

## F2. Create a Personal Vault

1. Requires a PQ Account (F1).
2. App deploys a canonical Safe v1.5.0 with owners = [PQ Account], threshold = 1, no modules, no guard.
3. Protection Status: Hybrid protected (or Quantum mode).

## F3. Create a Team Safe (Invites)

1. Creator fills in the Safe name, the intended number of Owners and the Threshold, and creates one
   **Invite** link per co-owner.
2. Each invitee opens the link, connects a Wallet and creates their own PQ Account (F1), which accepts
   the Invite.
3. When every Invite is accepted, the creator clicks "Create Safe": canonical Safe v1.5.0 with owners
   = all PQ Accounts and the chosen Threshold.
4. Invites expire if unused; the creator can revoke or re-issue them before the Safe is created.

## F4. Propose, approve, execute

1. Any Owner drafts a **Proposal** (MVP: ETH transfer, ERC-20 transfer, custom contract call with
   address + ABI + parameters, owner/threshold management). The app assigns the next Safe nonce.
2. The proposer's **Approval**:
   - the Signer recomputes `safeTxHash`, shows the decoded summary, the user confirms with their
     Passkey (or recovery/device key), and the Signer signs `QleanApproval(safeTxHash)`;
   - in Hybrid Mode, the Wallet signs the Qlean-domain `QleanSafeTx` EIP-712 typed data (MetaMask/Rabby
     show "Qlean PQ Account" and every transaction field);
   - the app packs `version ‖ keyId ‖ pqSig [‖ walletSig ‖ safeTx]` and stores it on the Coordination
     Server.
3. Other Owners see the Proposal in their in-app "Waiting for your approval" list and approve the same
   way.
4. When Approvals reach the Threshold, any user clicks "Execute": their Wallet becomes the
   **Executor**, calls `Safe.execTransaction` with all Approvals packed in Safe's contract-signature
   format, and pays gas.
5. Safe calls `isValidSignature` on each PQ Account; execution succeeds only if every packed Approval
   is valid. The app reconciles the Proposal with the on-chain `ExecutionSuccess` / `ExecutionFailure`
   event.

## F5. Reject a queued Proposal

1. An Owner creates a **Rejection**: a Safe transaction to the Safe itself, value 0, empty data, same
   nonce as the Proposal.
2. It is approved and executed exactly like F4. Once executed, the original Proposal can never execute
   because its nonce is consumed.

## F6. Migrate an existing Safe

1. Owner opens the Migration wizard and enters the Safe address. The app reads version, owners,
   threshold, modules, guard and fallback handler.
2. Safes older than v1.3.0 are asked to upgrade first. Unknown modules, guards or fallback handlers
   are flagged with a warning and the app offers removal transactions; Migration is not blocked, but
   the Protection Status stays **Not protected** while any bypass path exists.
3. Each current owner creates a PQ Account (F1) through an Invite.
4. The app proposes one `swapOwner(prevOwner, oldOwner, newPQAccount)` Safe transaction per owner. These
   are approved with the **existing classical owners' ECDSA signatures** (standard Safe EIP-712) until
   enough PQ Accounts are owners, after which PQ Approvals are used.
5. After the last swap: Safe address, assets and history are unchanged; Protection Status becomes
   Hybrid protected. Past history is imported read-only from the Safe Transaction Service API.

## F7. Add, remove or rotate a PQ Key

1. User requests `AddKey` (new Passkey or device) or `RemoveKey`, signed by any registered PQ Key.
2. The change is a **Pending Change** for 48 hours; every Owner device of that account shows a
   prominent warning. Any registered PQ Key can **Veto** it.
3. After 48 hours anyone calls `executeChange`. Constraints are re-checked (2 to 8 keys).
4. Rotation = AddKey (new key) then RemoveKey (old key). Triggered by the Key Usage warning, a lost
   device, or routine hygiene.

## F8. Change the Wallet

`SetWallet` is a Sensitive Change (48 hours, vetoable), authorized by a PQ Key only. Used when the
user switches wallets.

## F9. Switch to Quantum Mode

1. The account holder clicks "Enable Quantum Mode" and confirms with a PQ Key.
2. `SetMode(Quantum)` is a **Tightening Change** and applies immediately. Wallet signatures are ignored
   from then on; the Wallet may still act as Executor and pay gas.
3. Going back to Hybrid is a Sensitive Change (48 hours, vetoable).
4. A Safe shows **Quantum mode** status only when all its Owners are in Quantum Mode.

## F10. Recover access

| Situation | Recovery |
|---|---|
| Lost one device, other keys available | Sign with a remaining key; rotate (F7) |
| Lost every device but has the Recovery Phrase | Restore keys from the phrase (Signer scans indices 0-15), then add new Passkeys (F7) |
| Team Safe, an Owner lost all keys | The other Owners (meeting the Threshold) `swapOwner` the lost PQ Account for the person's new PQ Account |
| Personal Vault, all keys lost | **Unrecoverable.** This is why two keys are mandatory and the Recovery Phrase confirmation step exists |
| One key compromised | Request RemoveKey with a safe key; Veto any attacker change; in a Team Safe, other Owners can swap the account out |

## F11. Subscription payment (Team Plan)

1. Team Safe admin chooses the Team Plan in the app (pricing decided during beta; free during testnet
   and beta).
2. Payment is a normal Safe transaction (USDC or ETH) from the Team Safe to Qlean's own treasury Safe
   (itself protected by Qlean).
3. The Coordination Server verifies the on-chain payment and records the Plan's paid-until date.
   No Qlean contract takes fees.
