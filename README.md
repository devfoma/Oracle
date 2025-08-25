# Oracle – Decentralized Prediction Market 🔮

## Description

A *sophisticated prediction market protocol* built on the *Stacks blockchain*.
Users can create markets, buy/sell outcome shares, resolve events, claim winnings, provide liquidity, and dispute results.
The protocol features *dynamic odds, liquidity pools, protocol fees, user reputation, and governance controls*.

## Installation / Deployment

sh
clarinet check
clarinet deploy


## Features

* *Market Creation* → Launch prediction markets with liquidity, deadlines, and categories.
* *Trading Shares* → Buy & sell YES/NO shares dynamically priced by liquidity.
* *Resolution & Claims* → Creators or admins resolve markets; users claim winnings.
* *Dispute System* → Challenge resolutions with on-chain disputes.
* *Liquidity Providers* → Supply liquidity, earn fees, and withdraw later.
* *User Reputation* → Tracks participation, earnings, and reliability.
* *Admin Controls* → Protocol fees, emergency pause, fee withdrawals.

## Usage

### Market Lifecycle

* create-market(title, description, resolution-source, deadline, category, initial-liquidity) → Create new market.
* resolve-market(market-id, outcome) → Resolve market (creator or owner only).
* dispute-market(market-id, reason) → File a dispute against resolution.
* claim-winnings(market-id) → Claim payout from resolved market.

### Trading

* buy-shares(market-id, outcome, amount) → Buy YES/NO shares.
* sell-shares(market-id, outcome, shares) → Sell shares back to pool.
* Prices adjust automatically via liquidity-based formulas.

### Liquidity & Fees

* Liquidity providers earn protocol fees from trading activity.
* Protocol owner can adjust fee % (max 10%) and withdraw collected fees.

### Read-Only Queries

* get-market(market-id) → Fetch market details.
* get-user-position(market-id, user) → View user’s shares & claim status.
* get-user-stats(user) → See participation, staked funds, earnings, reputation.
* get-market-odds(market-id) → Returns implied probabilities (YES/NO odds).
* calculate-buy-price(market-id, outcome, shares) → Estimate buy price.
* calculate-sell-price(market-id, outcome, shares) → Estimate sell payout.
* get-protocol-info() → Protocol-wide configuration and stats.

### Admin Functions

* set-protocol-fee(new-fee) → Update trading fee (owner only).
* toggle-emergency-pause(pause) → Pause/resume trading globally.
* withdraw-fees() → Collect protocol fees.

---

⚡ *Oracle lets anyone trade the future. Bet, dispute, and win on-chain.*
