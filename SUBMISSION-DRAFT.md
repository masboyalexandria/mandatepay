# MandatePay — DoraHacks Build submission draft (READY except YouTube link — parent uploads video + submits)

Hackathon: HSK Chain Horizon Hackathon — https://dorahacks.io/hackathon/hskchainseoul/detail
Track: **Track 2 — Agent Payments & A2A Settlement**
Deadline: **3 Dec 2026 12:00 WITA** (13:00 KST). Demo Day 5 Dec (online).
Builder: masboyalexandria (solo). Contacts: Telegram @ramone_01, Discord cryptoramone24.

## Project name

MandatePay

## Short description (ready to paste)

MandatePay turns one-off agent payments into **recurring mandates** on HSK
Chain: a payer agent subscribes to a payee agent's service, escrows the
full total up front, and the Payment Agent pays out on schedule under
on-chain-enforced limits — per-payment cap, total budget cap, expiry, and
instant revoke. It implements the HSP flow end to end (Payment Mandate →
EIP-712 wallet signature → HSP Gateway) and settles directly on-chain with
the same terms, caps, and audit trail when the Gateway is unreachable.

## Long description (ready to paste)

Agent commerce today is one-off: x402-style payments settle a single
purchase. But agents sell subscriptions — data feeds, API access,
monitoring, retainers. MandatePay is the recurring half of agent commerce
on HSK Chain.

A payer creates a Mandate in MandateVault: payee agent, amount per payment,
interval, number of payments, expiry. The full total is escrowed at
creation, so a payment can never bounce for lack of funds. The payer then
authorizes the Payment Agent's key with a session policy (per-payment cap,
budget cap, expiry) — the same pattern as AgentPayVault (Aevum, 26/26
tests) — and can revoke it instantly. The off-chain Payment Agent polls
for due mandates, builds the HSP Payment Mandate from the on-chain terms,
signs it with the payer's wallet (EIP-712), submits it to the HSP Gateway,
and falls back to direct on-chain settlement when the Gateway is
unreachable. Every payment emits an on-chain event: a complete audit trail.

Built by porting two proven systems: AgentPayVault session keys and
SetPayVault plan escrow / due-listing / cancel-refund (time-based instead
of tick-based, since HSK has no Reactive Cron). 44 forge tests pass;
end-to-end verified live (mandate creation → agent execution → on-chain
payment events).

Differentiation: AgentSettle (same track) covers one-off x402 + EIP-3009
payments. MandatePay covers recurring mandates — the payment shape a
subscription business actually needs.

## Links

- Public repo: https://github.com/masboyalexandria/mandatepay
- Demo video: file `video/mandatepay-demo.mp4` (2:24, silent, 1920×1080) — **YouTube unlisted link TBD: upload by parent, then paste here**. Video evidence (28 Nov 2026, HSK testnet 133, fresh run for the video): mandate #1 (25 mpUSDC × 2, every 60s) paid in full — tx 0x6bade14ec38fde0ca8dd676da07d7b5e7a30551eb09a7ba929e09cf9c59e39b9 (block 36334087) + tx 0xa4d5202590dd8def7e1d31f4510508fecbb9e178a9b786ccdf0ffe5488f7f3d5 (block 36334128); mandate #2 (25 × 4) created then cancelled — 100 mpUSDC escrow refunded instantly, tx 0xae4009c8ddd2fb9799cbbef1b0868b4c6d3d54f83447a430ebffee727a3fca12 (block 36334158). `forge test`: 44/44 passed. Full receipts in repo `E2E.md`.
- Live contracts (HSK testnet 133, verified live via `eth_getCode` + `cast call` 28 Nov 2026):
  - MockUSDC: 0x1F0a5b061A9efFF3d27bCEfCe16E5F890b73f6A9
  - MandateVault: 0x46Bcf7E15420B3D3336B8a2257708d0953817CF6
- Demo UI: `demo/` in the repo (static page, MetaMask)

## Demo Day note

Presenter available online (outside Korea). Pitch: 3 min — problem (agents
need subscriptions, not just one-off payments), live mandate execution,
on-chain proof, HSP fallback honesty.

## Prize-claim note (for the team, not the form)

Winners must deploy on HSK mainnet to claim (est. <$1 of HSK). Only if we
win, and only with the owner's approval.
