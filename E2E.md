# MandatePay — local E2E evidence (anvil, chain 31337)

Run 27 Nov 2026 ~02:06 WITA. Anvil is ephemeral; these addresses are NOT
stable across restarts. The same flow will be re-run on HSK testnet 133
once the deployer wallet is funded from the official faucet.

## Deploy (forge script, anvil key 0)

- MockUSDC: `0x5FbDB2315678afecb367f032d93F642f64180aa3`
- MandateVault: `0xe7f1725E7734CE288F8367e1Bb143E90bb3F0512`
- `forge test`: **44/44 passed** (`test/MandateVault.t.sol`)

## Demo flow (agent/setup-demo.js + agent/index.js --once)

Setup: minted 200 mpUSDC, deposited 200 mpUSDC, created mandate #0 and
mandate #1 (25 mpUSDC × 4 payments, every 15s), session for the executor
key (perPayment 25, budget 100, expiry +1 day).

Agent run (poll, both mandates due):

- `Mandate #0 paid on-chain` — tx
  `0x3252133c6497cc87701356d6aef540fb66b22cb90daa896787c4631801c716a6`,
  block 15, 25,000,000 mpUSDC to payee.
- `Mandate #1 paid on-chain` — tx
  `0xc5384fd05bc4ac85861b92196396345c8aca6901f8a746ea85dfd7fd563d583f`,
  block 16, 25,000,000 mpUSDC to payee.
- Both runs logged `Mandate #N: HSP mandate signed` (EIP-712) followed by
  `no HSP Gateway configured — on-chain fallback`.
- After: payee mpUSDC balance `250000000` (= 200 un-deposited mint
  remainder + 2 × 25 payments); both mandates `paymentsLeft: 3`,
  `active: true`.

## Gotchas found while testing (documented, not hidden)

1. A stale `broadcast/.../run-latest.json` from an interrupted deploy
   blocks every later `forge script --broadcast` ("unfinished operations").
   Fix: `--start-fresh`. Always check the forge exit code, not just the
   printed addresses (simulation prints them even when broadcast fails).
2. Anvil started with a bare `&` inside a one-shot shell does not reliably
   survive between shells. Start it as a tracked background process (or in
   its own terminal) and verify `eth_blockNumber` before deploying.
3. Anvil's pending-nonce query lags briefly behind mining; sequential
   sends with plain ethers wallets reuse a stale nonce (`NONCE_EXPIRED`).
   Both agent scripts wrap sending wallets in `ethers.NonceManager`.
4. Anvil block timestamps only advance when blocks are mined (on tx).
   Polling with `eth_call` sees a frozen timestamp; the E2E mines a dummy
   tx to advance time before polling.

---

# MandatePay — testnet E2E evidence (HSK testnet, chain 133)

Run 27 Nov 2026 ~02:13–02:17 WITA. Faucet drip verified on-chain: **0.1 HSK**
(not 1 HSK as the faucet button implies), tx
`0xb502794066b312e7dc9ebce0c13615259612021bb03eb9656a159a233a02b89c`
(from `0x126a6bac…`, block 36265023). Deployer wallet
`0x723C179BF1359e484ACf6E624837673cBa37F247`, balance after deploy ≈ 0.098 HSK.

## Deploy (forge script)

- MockUSDC: `0x1F0a5b061A9efFF3d27bCEfCe16E5F890b73f6A9` — tx
  `0x119822d83ce6a2d67f2180421d17942f168ddf82746be99a10137dff53511faa`
  (block 36265075, gas 489,713 @ 1 gwei, cost 0.00049 HSK)
- MandateVault: `0x46Bcf7E15420B3D3336B8a2257708d0953817CF6` — tx
  `0x4ce78dbeb3bfe94a375fc70d0a68eab25b6185d262f80e6e4ed4ab7732840dff`
  (block 36265075, gas 1,400,267 @ 1 gwei, cost 0.0014 HSK)
- Both contracts verified live via `eth_getCode` (MockUSDC 1,779 bytes;
  MandateVault 6,223 bytes). Broadcast artifact:
  `broadcast/Deploy.s.sol/133/run-latest.json`.

## Demo flow (agent/setup-demo.js + agent/index.js --once)

Setup: minted 100 mpUSDC, deposited 100 mpUSDC, created mandate #0
(25 mpUSDC × 2 payments, every 15s), session for the executor key
(perPayment 25, budget 50, expiry +1 day). Payer = executor = payee =
deployer wallet (demo default).

- Payment 1 — agent run at block time 1795716932: `Mandate #0 paid
  on-chain` — tx
  `0xfa53e7adbe8fefb7c57afaf15ebbb29fde0712aaab09694708055e47883a104e`,
  block 36265141, gas 80,255, status 1, 25,000,000 mpUSDC.
  Verified on-chain after: vault 75,000,000 mpUSDC; payee 25,000,000
  mpUSDC; mandate `paymentsLeft: 1`, `active: true`.
- Payment 2 — agent run at block time 1795716976: `Mandate #0 paid
  on-chain` — tx
  `0x5b1d3a4eae8a8a177158f216e9387537e14b1a9ab101b5168bcfe19411d44710`,
  block 36265162, gas 56,585, status 1, 25,000,000 mpUSDC.
  Verified on-chain after: vault 50,000,000 mpUSDC; payee 50,000,000
  mpUSDC; mandate `paymentsLeft: 0`, `active: false` — mandate complete.
- Both runs logged `Mandate #0: HSP mandate signed` (EIP-712,
  termsHash `0x2c369caf…`) followed by `no HSP Gateway configured —
  on-chain fallback`.
- Explorer: https://testnet-explorer.hskchain.net/address/0x46Bcf7E15420B3D3336B8a2257708d0953817CF6

---

# MandatePay — demo-video run (HSK testnet, chain 133)

Run 28 Nov 2026 ~16:31–16:37 WITA, fresh run for the silent demo video
(`video/mandatepay-demo.mp4`, 2:24, 1920×1080, no audio). All footage is
real terminal output + live RPC data; the receipt frame is rendered from
`cast receipt` / `cast call` output, not a screenshot.

## Stale-session gotcha (found + fixed during this run)

`setup-demo.js` failed at `createSession` with custom error
`SessionAlreadyActive()` (`0x27a7585d`, confirmed via `cast sig`): the 27 Nov
session was still flagged `active: true` on-chain even though its
`expiresAt` had passed, and `createSession` reverts while `active` is true.
Fix (committed): `setup-demo.js` now revokes an existing active session
before creating a new one (idempotent setup); new helper
`agent/refresh-session.js` does the same standalone. Verified live:
the fixed script printed "Revoked existing active session for executor"
during the mandate #2 setup.

## Demo flow

Setup: minted 100 mpUSDC, deposited 100 mpUSDC, created mandate #1
(25 mpUSDC × 2 payments, every 60s), session refreshed for the executor
key (perPayment 25, budget 50, expiry +1 day). Payer = executor = payee =
deployer wallet (demo default), `0x723C179BF1359e484ACf6E624837673cBa37F247`.

- Payment 1 — agent run at block time 1795854824: `Mandate #1 paid
  on-chain` — tx
  `0x6bade14ec38fde0ca8dd676da07d7b5e7a30551eb09a7ba929e09cf9c59e39b9`,
  block 36334087, gas 63,167, status 1, 25,000,000 mpUSDC.
  Verified on-chain after: vault 125,000,000 mpUSDC; payee 75,000,000
  mpUSDC; mandate `paymentsLeft: 1`, `active: true`. Receipt logs:
  ERC-20 Transfer (vault → payee, 25,000,000) + PaymentExecuted
  (mandate #1, paymentsLeft 1).
- Payment 2 — agent run at block time 1795854906: `Mandate #1 paid
  on-chain` — tx
  `0xa4d5202590dd8def7e1d31f4510508fecbb9e178a9b786ccdf0ffe5488f7f3d5`,
  block 36334128, gas 56,597, status 1, 25,000,000 mpUSDC.
  Verified on-chain after: mandate `paymentsLeft: 0`, `active: false` —
  mandate complete. Receipt logs: Transfer + PaymentExecuted
  (mandate #1, paymentsLeft 0).
- Cancel demo — mandate #2 (25 mpUSDC × 4, every 60s) created, then
  cancelled before any payment (`agent/cancel-demo.js`): tx
  `0xae4009c8ddd2fb9799cbbef1b0868b4c6d3d54f83447a430ebffee727a3fca12`,
  block 36334158, gas 34,163, status 1. Before: paymentsLeft 4,
  active true, payer free vault balance 200,000,000, vault total
  300,000,000. After: paymentsLeft 0, active false, payer free vault
  balance 300,000,000 — **100,000,000 mpUSDC refunded instantly**.
  MandateCancelled log confirms the 100,000,000 refund.
- Final state (block 36334164): mandateCount 3; mandate #1 complete
  (0/2, inactive); mandate #2 cancelled (0/4, inactive); vault
  300,000,000 mpUSDC; payee (ops wallet) 100,000,000 mpUSDC
  (= 50 from mandate #0 + 50 from mandate #1); ops HSK ≈ 0.0965
  (gas for the whole video run ≈ 0.001 HSK).
- Both agent runs logged `Mandate #1: HSP mandate signed` (EIP-712,
  termsHash `0xa596c0b6…`) followed by `no HSP Gateway configured —
  on-chain fallback`.
- `forge test` re-run 28 Nov: **44/44 passed**.

## Demo honesty notes

- No browser/MetaMask footage: no live browser was available to the
  video builder, so the demo UI (`demo/`) is shown only as a repo
  reference on the closing card; all video frames are real terminal
  output or live RPC data. Nothing is presented as HSK testnet that
  isn't (no anvil footage used).
- Demo default payer = executor = payee (single ops wallet), so the
  on-chain payments execute via the payer path; the executor-session
  cap path (perPaymentCap/budgetCap/expiry/revoke) is covered by the
  44 forge tests, not by these live transactions.
