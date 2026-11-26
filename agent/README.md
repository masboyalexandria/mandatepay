# MandatePay Payment Agent

Off-chain scheduler for MandatePay (replaces Reactive Cron, which does not
exist on HSK Chain). Polls `MandateVault.dueMandateIds(now)`, and for each
due mandate:

1. Builds the **HSP Payment Mandate** from the on-chain terms
   (`agent/hsp.js`: payer, payee, token, amount, interval, paymentsTotal,
   expiry, nonce = mandateId).
2. **EIP-712-signs** it with the payer's wallet (the "wallet signature"
   step of the HSP flow).
3. Submits it to the **HSP Gateway** — if one is configured and reachable.
4. **Falls back to direct on-chain settlement** (`executePayment`) when the
   Gateway is unavailable. Same terms, same caps, same audit trail; the
   fallback is logged, never silent.

## HSP status (27 Nov 2026)

The HSP docs host (`hsp-hackathon.hashkeymerchant.com/docs`) does not
resolve, the SDK repo (`github.com/project-hsp/hsp`) is 404, and no usable
HSP API surfaced in web search. The Gateway URL is therefore **not
configured** (`HSP_GATEWAY_URL` empty) and the agent settles on-chain.
The adapter is complete and ready: set `HSP_GATEWAY_URL` to the verified
Gateway base URL and the agent will attempt HSP first. See the root README
for the exact verification step still needed (HashFans manual, browser).

## Run

```bash
cd agent
npm install
cp .env.example .env   # fill in VAULT_ADDRESS, TOKEN_ADDRESS, keys
node setup-demo.js     # mint mpUSDC, deposit, create mandate + session (demo)
node index.js --once   # single polling pass
node index.js --watch  # poll every POLL_SECONDS
```

Keys: `PAYER_KEY` signs the HSP mandate; `EXECUTOR_KEY` executes due
payments on-chain and must hold a session from the payer (created by
`setup-demo.js`). Testnet keys only — never a mainnet or personal key.

## Notes

- **NonceManager:** anvil's pending-nonce query lags briefly behind mining,
  so both scripts wrap sending wallets in `ethers.NonceManager` (fetch once,
  increment locally). On HSK testnet this is harmless.
- Polling reads the latest block timestamp; on chains that only mine on
  transactions, a due mandate is picked up at the next mined block.
- Every run logs `HSP_SETTLED` or `ONCHAIN_FALLBACK` with tx hash, plus
  `WARN` when the Gateway is unreachable.
