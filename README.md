# MandatePay — Recurring A2A Payment Mandates on HSK Chain

**HSK Chain Horizon Hackathon (DoraHacks) — Track 2: Agent Payments & A2A Settlement.**
Solo build by masboyalexandria. Deadline: 3 Dec 2026 12:00 WITA.

Not another one-off x402 payment. MandatePay is a **subscription between
agents**: Agent A subscribes to Agent B's service. Funds are escrowed in
full, and the Payment Agent pays out on schedule — under on-chain-enforced
limits (per-payment cap, total budget cap, expiry, instant revoke). The
track requires HSP; MandatePay implements the full HSP mandate flow and
settles on-chain when the HSP Gateway is unreachable (see "HSP status").

## How it works

```
Payee agent publishes payment terms
        │
        ▼
Payer creates a Mandate in MandateVault  ── full total escrowed up front
        │   (amount × payments, interval, expiry)
        ▼
Payer authorizes the Payment Agent key (session: perPaymentCap, budgetCap, expiry)
        │
        ▼
Payment Agent polls dueMandateIds(now) every POLL_SECONDS
        │
        ├─► HSP: build Payment Mandate → EIP-712 sign (payer wallet)
        │        → submit to HSP Gateway → receipt
        │
        └─► Fallback (Gateway unreachable): executePayment() on-chain
             with the executor session key → PaymentExecuted event
```

## Contracts (HSK testnet, chain 133)

| Contract | Address | Notes |
|---|---|---|
| MockUSDC (mpUSDC, 6 dec) | [0x1F0a5b061A9efFF3d27bCEfCe16E5F890b73f6A9](https://testnet-explorer.hskchain.net/address/0x1F0a5b061A9efFF3d27bCEfCe16E5F890b73f6A9) | Mintable test stablecoin; deploy tx [0x119822d8…](https://testnet-explorer.hskchain.net/tx/0x119822d83ce6a2d67f2180421d17942f168ddf82746be99a10137dff53511faa) |
| MandateVault | [0x46Bcf7E15420B3D3336B8a2257708d0953817CF6](https://testnet-explorer.hskchain.net/address/0x46Bcf7E15420B3D3336B8a2257708d0953817CF6) | Escrow + sessions + due execution; deploy tx [0x4ce78dbe…](https://testnet-explorer.hskchain.net/tx/0x4ce78dbeb3bfe94a375fc70d0a68eab25b6185d262f80e6e4ed4ab7732840dff) |

Deployed 27 Nov 2026 ~02:13 WITA (faucet drip was 0.1 HSK, not 1 — verified on-chain). Testnet E2E verified (see `E2E.md`): mandate #0 (25 mpUSDC × 2, every 15s) paid twice by the agent — tx `0xfa53e7ad…` (block 36265141) and `0x5b1d3a4e…` (block 36265162); vault 100 → 50 mpUSDC, payee 0 → 50 mpUSDC, mandate completed (`paymentsLeft: 0`, `active: false`).

Local anvil E2E addresses are in `E2E.md` (ephemeral — anvil restarts).

`src/MandateVault.sol` merges two proven, audited-in-production patterns:

- **AgentPayVault** (Aevum Builder Challenge #1, 26/26 tests): session key
  with per-payment cap, budget cap, expiry, instant revoke, audit events.
- **SetPayVault** (Reactive Omni Buildathon): Plan escrow in full,
  `duePlanIds()`, `cancelPlan()` with refund — ported from tick-based to
  **time-based** (`block.timestamp`), since HSK has no Reactive Cron.

## Repo layout

```
src/MandateVault.sol   core vault (escrow + sessions + due execution)
src/MockUSDC.sol       mintable 6-decimal test stablecoin
src/IERC20.sol         minimal ERC-20 interface
test/MandateVault.t.sol  44 forge tests (funding, sessions, caps, expiry,
                         revoke, due listing, cancel/refund, escrow invariant)
script/Deploy.s.sol    forge deploy script (testnet 133)
agent/                 Payment Agent service (Node + ethers v6)
  index.js             scheduler: --once / --watch
  hsp.js               HSP adapter (mandate build + EIP-712 sign + Gateway submit)
  setup-demo.js        demo setup: mint, deposit, mandate, session
demo/                  static demo UI (MetaMask, no build step)
```

## Run it

```bash
forge install            # forge-std
forge test               # 44/44
```

Local E2E (anvil):

```bash
anvil --port 8545 --chain-id 31337   # keep running in its own terminal
PRIVATE_KEY=<anvil key 0> forge script script/Deploy.s.sol \
  --rpc-url http://127.0.0.1:8545 --broadcast
cd agent && npm install
# fill .env with the deployed addresses + the anvil key for PAYER/EXECUTOR
node setup-demo.js       # mandate every 15s, 4 payments (demo)
node index.js --once     # pays what is due; repeat as mandates fall due
```

Testnet (chain 133) — DEPLOYED 27 Nov 2026 ~02:13 WITA:

```bash
PRIVATE_KEY=<agent-ops-key> forge script script/Deploy.s.sol \
  --rpc-url hsk_testnet --broadcast
# then fill agent/.env with the deployed addresses and run the agent
cd agent && node setup-demo.js   # mint, deposit, mandate, session
node index.js --once             # pays what is due; repeat as mandates fall due
```

The deployer needs testnet HSK from the official faucet
(https://faucet.hsk.xyz → https://faucet.hskchain.net/faucet). The faucet
requires a reCAPTCHA solve, so the claim is a browser step. **Note: the
faucet drip is 0.1 HSK, not 1 HSK** (verified on-chain, tx
`0xb502794066b312e7dc9ebce0c13615259612021bb03eb9656a159a233a02b89c`).

## HSP status (honest)

- Track 2 requires HSP: Payment Mandate → wallet signature → HSP Gateway
  verifies + executes.
- **Verified 27 Nov 2026:** the HSP docs host does not resolve, the SDK
  repo is 404, and no usable HSP API surfaced in search. The HashFans
  manual (linked from the hackathon page) needs a live browser to read.
- What MandatePay does about it: the agent implements the complete HSP
  flow (mandate object + EIP-712 signature + Gateway submit) and degrades
  to on-chain settlement with the **same terms, caps, and audit trail**
  when the Gateway is unreachable. `mandateTermsHash()` on-chain lets the
  agent cross-check that the signed mandate never drifts from the vault.
- If the HSP Gateway URL is verified before submission, one env var
  (`HSP_GATEWAY_URL`) switches the agent to attempt HSP first.

## Differentiation vs AgentSettle (same track)

AgentSettle (Ultravioleta DAO) does one-off x402 + EIP-3009 payments with
an on-chain receipt — already on HSK mainnet. MandatePay is the other half
of agent commerce: **recurring** mandates (subscriptions, retainers,
pay-per-period) with pre-funded escrow and revocable session keys. A
payee agent that charges monthly cannot live on one-off payments alone.

## Demo video plan

See `VIDEO-PLAN.md`. Silent screencast (<5 min, text captions only — no
voiceover): create mandate in the UI → agent executes due payments →
on-chain proof in the explorer → HSP fallback explained.

## Submission (draft fields in SUBMISSION-DRAFT.md)

DoraHacks Build, Track 2. Repo + README + demo video. Demo Day 5 Dec
(online allowed); winners 6 Dec; prizes paid ≤14 business days. Winners
must deploy on HSK mainnet to claim (estimated <$1 of HSK) — only if we
win, and only with the owner's approval.
