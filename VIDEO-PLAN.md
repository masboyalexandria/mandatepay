# MandatePay — demo video plan (silent screencast, <5 min)

No voiceover (the builder does not record voice; TTS/AI voiceover is
avoided). All narration is on-screen text captions. Record with ffmpeg
x11grab on the VM (same method as the TeleGlance/Aevum demo videos), or
any screen recorder; edit captions in.

## Shots (target ~3 min)

| # | Shot | Caption on screen | Durasi |
|---|---|---|---|
| 1 | Title card (repo README header) | "MandatePay — recurring payments between AI agents on HSK Chain" | 10s |
| 2 | Demo UI: connect wallet, fund vault | "1. Payer funds the vault — full total escrowed up front" | 30s |
| 3 | Demo UI: create mandate (25 mpUSDC × 4, every 60s) | "2. A mandate is a subscription: amount, interval, payments, expiry" | 30s |
| 4 | Terminal: `node index.js --once` (HSP mandate signed → on-chain fallback) | "3. The Payment Agent signs the HSP mandate, then settles on-chain" | 30s |
| 5 | Explorer: PaymentExecuted tx + payee balance | "4. Payment executed on-chain — same terms, same caps, full audit trail" | 25s |
| 6 | Demo UI: mandate list (paymentsLeft 3/4) + cancel → refund | "5. Cancel any time — unspent escrow refunds instantly" | 25s |
| 7 | forge test output (44/44) + code split screen | "44 tests: caps, expiry, revoke, escrow invariant" | 15s |
| 8 | Closing card | "MandatePay — subscriptions for the agent economy. HSK testnet 133." | 10s |

## Recording checklist

- [ ] Contracts deployed on HSK testnet 133 (needs faucet — browser step)
- [ ] Agent `.env` pointed at testnet addresses; run once live on camera
- [ ] Demo UI served locally (`python3 -m http.server` in `demo/`) with
      MetaMask on HSK testnet
- [ ] Explorer shots: https://testnet-explorer.hskchain.net
- [ ] Captions burned in (no audio track at all)
- [ ] Upload unlisted to YouTube @masboyalexandria; link in submission

## Fallback if testnet deploy slips

Record the same shots against the local anvil E2E (addresses in E2E.md)
and label the footage "local testnet (anvil)" on screen — never present
local footage as HSK testnet.
