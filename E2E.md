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
