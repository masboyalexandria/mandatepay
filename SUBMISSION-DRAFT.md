# MandatePay — DoraHacks Build submission draft (DO NOT SUBMIT YET)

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

- Public repo: https://github.com/masboyalexandria/mandatepay _(create before submit)_
- Demo video: _(YouTube unlisted link — record per VIDEO-PLAN.md)_
- Live contracts (HSK testnet 133): _(fill after faucet + deploy)_
  - MockUSDC: _
  - MandateVault: _
- Demo UI: `demo/` in the repo (static page, MetaMask)

## Demo Day note

Presenter available online (outside Korea). Pitch: 3 min — problem (agents
need subscriptions, not just one-off payments), live mandate execution,
on-chain proof, HSP fallback honesty.

## Prize-claim note (for the team, not the form)

Winners must deploy on HSK mainnet to claim (est. <$1 of HSK). Only if we
win, and only with the owner's approval.
