# MandatePay — Recurring Agent-to-Agent Payment Mandates on HSK Chain

**Not another one-off payment. MandatePay is a subscription between agents: funds escrowed in full, paid out on schedule, under on-chain-enforced limits the payer can revoke instantly.**

[![Demo video](https://i.ytimg.com/vi/tal4qYUxm_I/hqdefault.jpg)](https://youtu.be/tal4qYUxm_I)

▶ **Demo video (2:24, real testnet execution):** https://youtu.be/tal4qYUxm_I
**Entry:** HSK Chain Horizon Hackathon (DoraHacks) — **Track 2: Agent Payments & A2A Settlement**
**Submission:** https://dorahacks.io/build/52258 · Demo Day 5 Dec 2026 · Winners announced 6 Dec 2026
**Builder:** masboyalexandria (solo) · Telegram: @ramone_01 · Discord: cryptoramone24

## TL;DR — what is proven today

| Claim | Proof |
|---|---|
| Recurring mandates execute autonomously on HSK testnet (chain 133) | Mandate #0 and #1 each paid 25 mpUSDC × 2 by the Payment Agent — txs in the proof table below, all status `1` |
| Escrow can never bounce | Full total (`amount × payments`) is escrowed at mandate creation; cancel refunds the unspent escrow instantly (100 mpUSDC refund tx below) |
| Agent spending is bounded on-chain | Session policy: per-payment cap + total budget cap + expiry + instant revoke, enforced by `MandateVault` |
| Contract logic is tested | **44/44** Foundry tests pass (`forge test`) |
| HSP flow implemented, settlement resilient | Agent builds the HSP Payment Mandate, EIP-712-signs it, submits to the HSP Gateway — and settles on-chain with identical terms/caps/audit trail when the Gateway is unreachable (see HSP status) |
| Ready for the winners' mainnet deploy | Same chain-agnostic deploy script; `hsk_mainnet` endpoint already configured; measured testnet deploy cost ≈ 0.0019 HSK total gas |

## The problem

Agent commerce today is one-off: an x402-style payment settles a single
purchase. But agents sell **subscriptions** — data feeds, API access,
monitoring, retainers. A payee agent that charges per period cannot live on
one-off payments, and a payer agent cannot hand a service its wallet keys and
hope. Recurring agent payments need three guarantees at once:

1. **The money is actually there** for every future payment (no bounced period).
2. **The paying agent cannot overspend** — caps enforced by contract, not by prompt.
3. **The payer can stop it instantly** and recover unspent funds.

MandatePay provides all three, on-chain, on HSK Chain.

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

- **Mandate** = payee, amount per payment, interval, number of payments,
  expiry. The full total is escrowed at creation, so a due payment can never
  fail for lack of funds.
- **Session** = the Payment Agent's spending policy: per-payment cap, total
  budget cap, expiry. The vault rejects any execution outside the policy,
  and the payer can revoke the session instantly.
- **Due listing** is time-based (`block.timestamp` + `dueMandateIds`), since
  HSK has no Reactive Cron — the agent polls and executes what is due.
- **Cancel** stops a mandate and refunds the unspent escrow to the payer in
  the same transaction.
- **Audit trail:** every payment emits `PaymentExecuted`; the agent
  cross-checks its signed HSP mandate against the on-chain
  `mandateTermsHash()` so the off-chain mandate can never silently drift
  from the vault's terms.

### Safety model

| Risk | Enforcement |
|---|---|
| Agent overspends on one payment | `perPaymentCap` checked in `executePayment` |
| Agent drains budget over time | `budgetCap` across the session |
| Stale authorization lives forever | Session `expiry`; `createSession` reverts while a session is active |
| Payer needs an emergency stop | Instant `revokeSession` + `cancelMandate` with same-tx refund |
| Payment bounces (insufficient funds) | Full escrow at creation — structurally impossible |
| Signed mandate ≠ vault terms | `mandateTermsHash()` cross-check before execution |
| Silent execution | `PaymentExecuted` / `MandateCancelled` events on every state change |

## On-chain proof (HSK testnet, chain 133)

Deployed 27 Nov 2026; demo-video run 28 Nov 2026. Every tx below is
status `1` — open them in the explorer:

| Item | Address / tx |
|---|---|
| MockUSDC (mpUSDC, 6 dec, mintable test stablecoin) | [0x1F0a5b061A9efFF3d27bCEfCe16E5F890b73f6A9](https://testnet-explorer.hskchain.net/address/0x1F0a5b061A9efFF3d27bCEfCe16E5F890b73f6A9) · deploy [0x119822d8…](https://testnet-explorer.hskchain.net/tx/0x119822d83ce6a2d67f2180421d17942f168ddf82746be99a10137dff53511faa) |
| MandateVault (escrow + sessions + due execution) | [0x46Bcf7E15420B3D3336B8a2257708d0953817CF6](https://testnet-explorer.hskchain.net/address/0x46Bcf7E15420B3D3336B8a2257708d0953817CF6) · deploy [0x4ce78dbe…](https://testnet-explorer.hskchain.net/tx/0x4ce78dbeb3bfe94a375fc70d0a68eab25b6185d262f80e6e4ed4ab7732840dff) |

End-to-end executions (agent-paid, verified on-chain after each run):

| Run | Tx | Result |
|---|---|---|
| Mandate #0 payment 1 (25 mpUSDC) | [0xfa53e7ad…](https://testnet-explorer.hskchain.net/tx/0xfa53e7adbe8fefb7c57afaf15ebbb29fde0712aaab09694708055e47883a104e) (block 36265141) | vault 100 → 75, payee 0 → 25 mpUSDC |
| Mandate #0 payment 2 (25 mpUSDC) | [0x5b1d3a4e…](https://testnet-explorer.hskchain.net/tx/0x5b1d3a4eae8a8a177158f216e9387537e14b1a9ab101b5168bcfe19411d44710) (block 36265162) | mandate complete (`paymentsLeft: 0`, `active: false`) |
| Mandate #1 payment 1 — demo-video run | [0x6bade14e…](https://testnet-explorer.hskchain.net/tx/0x6bade14ec38fde0ca8dd676da07d7b5e7a30551eb09a7ba929e09cf9c59e39b9) (block 36334087) | `PaymentExecuted` + ERC-20 Transfer logs |
| Mandate #1 payment 2 — demo-video run | [0xa4d52025…](https://testnet-explorer.hskchain.net/tx/0xa4d5202590dd8def7e1d31f4510508fecbb9e178a9b786ccdf0ffe5488f7f3d5) (block 36334128) | mandate complete |
| Mandate #2 cancel + refund | [0xae4009c8…](https://testnet-explorer.hskchain.net/tx/0xae4009c8ddd2fb9799cbbef1b0868b4c6d3d54f83447a430ebffee727a3fca12) (block 36334158) | **100 mpUSDC escrow refunded instantly**, `MandateCancelled` log |

Full receipts, balances, and run logs: [`E2E.md`](E2E.md). Demo-video honesty
note: all video footage is real terminal output + live RPC data from the
28 Nov run; the receipt frame is rendered from `cast receipt` / `cast call`
output. The browser demo UI (`demo/`) is shown as a repo reference — run it
yourself below.

## HSP status (honest, and designed for it)

Track 2 requires HSP: Payment Mandate → wallet signature → HSP Gateway
verifies + executes. What we verified on 27 Nov 2026: the HSP docs host did
not resolve, the SDK repo returned 404, and no usable HSP API surfaced in
search. Rather than block on infrastructure we could not reach, MandatePay
implements the **complete** HSP flow in `agent/hsp.js` (mandate object built
from on-chain terms → EIP-712 signature by the payer wallet → Gateway
submit) and degrades to direct on-chain settlement with the **same terms,
caps, and audit trail** when the Gateway is unreachable. Both paths were
exercised in every E2E run above (each log shows `HSP mandate signed`
followed by the on-chain fallback). Pointing the agent at a live Gateway is
one env var: `HSP_GATEWAY_URL`. A payment system that stops working when a
gateway is down is not a payment system; this one does not stop.

## Differentiation

AgentSettle (same track, Ultravioleta DAO) covers one-off x402 + EIP-3009
payments with an on-chain receipt — already on HSK mainnet, and good at what
it does. MandatePay is the other half of agent commerce: **recurring**
mandates (subscriptions, retainers, pay-per-period) with pre-funded escrow
and revocable session keys. One-off payments buy a single API call;
mandates buy the subscription. Agent businesses need both shapes — this
entry builds the missing one.

## Built from proven parts

`src/MandateVault.sol` merges two systems already built and tested by this
builder, adapted to HSK:

- **AgentPayVault** (Aevum Builder Challenge #1, 26/26 tests): session key
  with per-payment cap, budget cap, expiry, instant revoke, audit events.
- **SetPayVault** (Reactive Omni Buildathon): plan escrow in full,
  `duePlanIds()`, cancel-with-refund — ported from tick-based to
  **time-based** (`block.timestamp`), since HSK has no Reactive Cron.

## Run it

```bash
git clone https://github.com/masboyalexandria/mandatepay && cd mandatepay
forge install   # forge-std
forge test      # expect: 44/44 passed
```

Local end-to-end (anvil):

```bash
anvil --port 8545 --chain-id 31337   # keep running in its own terminal
PRIVATE_KEY=<anvil key 0> forge script script/Deploy.s.sol \
  --rpc-url http://127.0.0.1:8545 --broadcast
cd agent && npm install
# fill .env with the deployed addresses + the anvil key for PAYER/EXECUTOR
node setup-demo.js    # mandate every 15s, 4 payments (demo)
node index.js --once  # pays what is due; repeat as mandates fall due
```

HSK testnet (chain 133) — already deployed (addresses above); to redeploy:

```bash
PRIVATE_KEY=<your-testnet-key> forge script script/Deploy.s.sol \
  --rpc-url hsk_testnet --broadcast
cd agent && node setup-demo.js   # mint, deposit, mandate, session
node index.js --once             # pays what is due
```

Demo UI: serve `demo/` statically and connect MetaMask to HSK testnet
(chain 133, RPC `https://testnet.hsk.xyz`, explorer
`https://testnet-explorer.hskchain.net`).

Testnet HSK comes from the official faucet
(https://faucet.hsk.xyz → https://faucet.hskchain.net/faucet; reCAPTCHA
required). Measured fact from our deploy: the faucet drip is **0.1 HSK**,
not 1 HSK (tx `0xb502794066b312e7dc9ebce0c13615259612021bb03eb9656a159a233a02b89c`)
— still ~50× more than the full deploy cost.

## Mainnet readiness (winners deploy on HSK mainnet)

The prize rules require winners to deploy on HSK mainnet. MandatePay is
ready to do so without code changes:

- `script/Deploy.s.sol` is chain-agnostic (key from env only, never
  committed); `foundry.toml` already defines the `hsk_mainnet` endpoint
  (`https://mainnet.hsk.xyz`).
- `MandateVault` takes any ERC-20 in its constructor — mainnet deploy swaps
  the mintable `MockUSDC` test token for the production stablecoin.
- Measured deploy gas on testnet: MockUSDC 489,713 + MandateVault 1,400,267
  (≈ 0.0019 HSK total at 1 gwei) — the mainnet deploy is the same bytecode
  and the same script with `--rpc-url hsk_mainnet`.

## Repo layout

```
src/MandateVault.sol     core vault (escrow + sessions + due execution)
src/MockUSDC.sol         mintable 6-decimal test stablecoin (testnet only)
src/IERC20.sol           minimal ERC-20 interface
test/MandateVault.t.sol  44 forge tests (funding, sessions, caps, expiry,
                         revoke, due listing, cancel/refund, escrow invariant)
script/Deploy.s.sol      forge deploy script (testnet 133 / mainnet-ready)
agent/                   Payment Agent service (Node + ethers v6)
  index.js               scheduler: --once / --watch
  hsp.js                 HSP adapter (mandate build + EIP-712 sign + Gateway submit)
  setup-demo.js          demo setup: mint, deposit, mandate, session
  cancel-demo.js         cancel + refund demo
demo/                    static demo UI (MetaMask, no build step)
E2E.md                   full on-chain evidence: deploys, payments, refunds
```

## License

MIT — see `LICENSE`.
