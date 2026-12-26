---
id: "DR-016"
type: "decision-record"
title: "Roblox-native monetization policy and safe defaults"
status: "draft"
created: "2026-12-20"
updated: "2026-12-26"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-011-respect-roblox-purchase-and-trading-policies]]","[[FR-052-disclose-optional-purchase-terms]]","[[FR-053-fulfill-verified-purchase-receipts-once]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-019-safe-free-player-progression]]","[[FR-010-offer-transparent-optional-purchases]]","[[FR-110-establish-earnable-gold-and-resource-sources-and-sinks]]"]
tags: ["decision-record","monetization","security"]
aliases: ["ADR-0018"]
kind: "architecture"
drivers: ["[[FR-011-respect-roblox-purchase-and-trading-policies]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-019-safe-free-player-progression]]"]
---

# ADR 0018: Roblox-native monetization policy and safe defaults

**Status:** Proposed

## Context

Issue #17 (research gate under epic #6) asks which monetization features Eldoria may use and how to enforce user-specific policies. Requirement FR-011 in the [PRD](../PRD.md) demands policy enforcement and forbids assuming that Robux transfers authorize item trading. This ADR uses only the facts below; everything else is listed as unverified.

### Sourced facts (all accessed 2026-12-20)

| Fact | Source |
| --- | --- |
| `PolicyService:GetPolicyInfoForPlayerAsync` is a server-side call that yields; the docs list errors for non-Player arguments and for more than 100 concurrent requests, so Eldoria always wraps it in `pcall` (our rule). The docs' own sample uses LocalPlayer. Fields include `ArePaidRandomItemsRestricted`, `IsPaidItemTradingAllowed`, `IsEligibleToPurchaseCommerceProduct`, `IsEligibleToPurchaseSubscription`, `IsSubjectToChinaPolicies`, `AreAdsAllowed`. `AllowedExternalLinkReferences` is legacy and always empty. Failing closed on error is our design choice, not documented by Roblox. | https://create.roblox.com/docs/reference/engine/classes/PolicyService |
| If `IsPaidItemTradingAllowed` is false, paid items must not be tradable. | https://create.roblox.com/docs/production/monetization/virtual-items |
| Paid random items need numeric odds for all users; restricted users need an approved treatment. Eldoria forbids paid random loot entirely (issue #6). | https://create.roblox.com/docs/production/monetization/paid-random-items |
| Creator receives 70% of Robux on products, passes and subscriptions. | https://create.roblox.com/docs/en-us/get-started/monetization |
| Developer products: grant when receipt status is Open, return `PurchaseGranted`, else `NotProcessedYet`. Roblox keeps no per-user purchase history. `BindReceiptHandler` is the newer API than `ProcessReceipt`. | https://create.roblox.com/docs/production/monetization/developer-products and https://create.roblox.com/docs/reference/engine/classes/MarketplaceService |
| Subscriptions: minimum 49 Robux, 70% share, max 50 per game; local-currency subscriptions need ID/phone verification. | https://create.roblox.com/docs/production/monetization/subscriptions |
| Private servers: the game must be public. Fee percentage is unverified. | https://create.roblox.com/docs/production/monetization/private-servers |
| Regional pricing is 30-100% of the default price and managed by Roblox. | https://create.roblox.com/docs/production/monetization/managed-pricing |
| Creator Rewards: revenue must not be assumed. Daily Engagement pays 5 Robux per Active Spender; Audience Expansion needs ID verification and 100+ DAU; 60-day hold; programs can change. Engagement-Based Payouts are discontinued. | https://create.roblox.com/docs/creator-rewards |
| Official Robux transfers: sender needs Roblox Plus, 10-500 Robux, recipient gets 90%, experience 10%; `PromptRobuxTransferAsync` is server-side and receipts arrive via `BindReceiptHandler`. No official statement permits a custom Robux-for-item exchange. | https://create.roblox.com/docs/production/monetization/robux-transfers |
| Commerce products: US only, 13+ (18+ in Texas). `IsEligibleToPurchaseCommerceProduct` covers commerce products only, not developer products or passes. | https://create.roblox.com/docs/production/monetization/commerce-products |
| Bundles feature package needs the Core package and records receipt IDs, but you still wire your own receipt handling. | https://create.roblox.com/docs/resources/feature-packages/bundles |

### Definition

A "paid item" is an item obtained with Robux or real currency. Earned gold is a separate in-game currency and is not a paid item; bought gold, and anything obtained with it, is treated as a paid item (amended 2026-12-25, second version). No paid-item exchange exists unless `IsPaidItemTradingAllowed == true` AND the owner explicitly approves it.

## Decision

Platform eligibility is not product authorization. The module exposes eligibility facts and a product-class approval gate only; the future server checkout boundary must check concrete product allowlisting, applicable player policy and current durable receipt readiness. No sales or paid-item exchange may be enabled by this PR.

1. Approved scope is nothing enabled. All sales stay disabled until the owner approves each product class.
2. Add the pure module `src/server/PolicyGate.luau`. It evaluates a policy fetch function fail-closed: every capability is false unless the Roblox field is exactly `true`.
3. Paid random loot is never allowed in v1; custom Robux-for-item exchange is always disabled (gold-for-item trade: see the 2026-12-25 amendment).
4. Developer products and passes are gated by an owner-approval flag (`PolicyGate.canSellProduct(decision, productClass, approved)`), because PolicyService has no flag for them. Every sale also needs a successful policy read and `chinaPolicyApplies == false`; subscriptions and commerce products additionally need their eligibility flag. Unknown product classes are refused.
5. Receipt handling, persistence and state ownership are coordinated with #18/#40 and #12; this ADR adds no overlapping framework or state owner.

Reuse gate (#6/#17): no new dependency is added. Eligibility checks use native PolicyService; `PolicyGate` is a small custom decision layer because no native API combines fail-closed handling with owner approval. See docs/REUSE-STRATEGY.md (FR-010/FR-011 rows); #18, #39 and #40 are not resolved by this ADR.

### Eligibility and restriction matrix

| Feature | Gate in v1 | Enabled now |
| --- | --- | --- |
| Developer products | Owner approval + durable idempotent receipts | No |
| Passes | Owner approval | No |
| Subscriptions | `IsEligibleToPurchaseSubscription == true` + owner approval | No |
| Private servers | Public game, fee unverified, owner approval | No |
| Commerce products | `IsEligibleToPurchaseCommerceProduct == true` + owner approval (US only, age rules) | No |
| Robux transfers (official) | Roblox Plus sender, owner approval | No |
| Custom Robux-for-item exchange | Unverified | Hard disabled |
| Paid random items | Forbidden by #6 | Hard disabled |
| Paid-item trading | `IsPaidItemTradingAllowed == true` + owner approval | No |
| Creator Rewards | Revenue not assumed | n/a |
| Bundles/Core | Evaluate with #18/#40, #12 | No |

### Failure modes and safe defaults

| Failure | Safe default |
| --- | --- |
| Fetch throws or yields an error | All capabilities false, `ok=false`, China-restricted and random-restricted assumed |
| Result is nil or not a table | Same |
| Field missing, non-boolean (e.g. string "true") | That capability false / restriction assumed |
| Permissive input | Random items and robux exchange still false |
| Product sale without owner approval | `canSellProduct` returns false |

## Rationale

Roblox documents the fields but not behavior on error, so failing closed is the only choice that cannot grant an unlawful or unapproved capability. Restriction-polarity fields are compared explicitly with `== false` so a missing value never reads as permitted.

## Consequences

- Nothing can be sold yet; enabling a product needs an owner decision and a later ADR or amendment.
- Callers must use the `Decision` table, not raw PolicyService results.
- Issue #15 status: only the pure catalog rules `src/server/ProductCatalog.luau` (BB-057) exist. They validate entries (disclosure fields, non-tradable paid items, no random contents, no stored price) and compute availability from injected `canSell` and price providers. They are wired only into the Studio-only test shop (`src/server/EldoriaDevShop.server.luau`, active only when `RunService:IsStudio()`, see docs/PLAYTEST-SHOP.md), together with PolicyGate and the real PolicyService read; they are not wired to MarketplaceService, a real prompt or a durable grant. Tested in Lune; the Studio-wired test shop itself has not been run in the real places yet. Purchases stay disabled until #12/#16.
- #16 status: `src/server/ReceiptLedger.luau` is a pure decision module with the store contract `store.commit(receipt, grant) -> "committed" | "duplicate" | "unknown"` (receipt marker and grant durable together, "committed" only after durable confirmation). The per-product map is the allowlist. It is NOT wired to MarketplaceService or `ProcessReceipt`, no real store exists, and real wiring is blocked by #12; only the Studio-only test shop drives it, with an in-memory fake store and no persistence. Tests are Lune only (`tests/shared/ReceiptLedgerCases.luau`, `tests/shared/DevShop*Cases.luau`). Sales stay disabled.
- The sys42 wiki page for FR-011 is not updated here; the PRD stays authoritative per ADR-0003 (follow-up).

## Unverified / open questions

- Meaning of `PurchaseIdLog`.
- Private-server fee percentage.
- Affected ages/regions for the restricted flags.
- Legality of custom Robux-for-item trading (treated as disabled).

## Limitations

Tests run in Lune only (`tests/shared/PolicyGateCases.luau`, `tests/shared/DevShopRulesCases.luau`), not in Studio. The native Studio run and a capability check in an authorized environment were NOT executed.

## Amendment 2026-12-25: bought gold in trade and combat gear (owner decision, chat)

This is the second version of this amendment. The earlier version of the same day (variant B: bought gold never in player trade, never combat gear) is superseded. Anything not marked PROPOSAL below is the owner's statement or unchanged rule.

Options weighed (see [ECONOMY-CONCEPT](../ECONOMY-CONCEPT.md) section 5): A, Robux only for space, land and cosmetics (the rule until now); B, additionally gold for the player's own upgrades; C, everything, including gear from other players. The owner chose B first and then went beyond B towards C: "Gekauftes Gold sollte auch erlaubt sein im Handel auf dem Marktplatz sowie Kampfausrüstung ... Ein bisschen Pay to Win ist okay."

Owner decisions:

- Robux to bought gold is one-way: gold is never converted back to Robux or money.
- Bought gold MAY be used in player trade and the marketplace and MAY buy combat gear, from merchants or from players. Some pay-to-win is accepted by the owner and stated here openly. Bought gold also pays the gold share of the player's own upgrades, account-bound building material and cosmetics.
- Balancing principle (owner): bought gold is priced high, so that a few hours of play earn more gold than buying it. Interpretation used here: this limits the pay-to-win effect alongside the permissions above; it does not replace them. Exact rates, hours and pack sizes are open tuning.
- Unchanged: no paid random loot (point 3); no Robux-priced player listings and no real-money trade; relics from runs stay required for strong upgrades; everything stays obtainable by play (no Robux-only item or gate: FR-007, QR-004, QR-019); a run that only gathers resources is a full extraction (FR-003).
- Nothing is enabled. Sales, trading and the market stay disabled until #12, #16 and the per-class owner approval above pass; issues #80 and #133 are still to be aligned.

Design consequences (PROPOSAL, not said by the owner):

- Earned gold and bought gold stay tracked as separate balances. Sale proceeds keep their origin (bought stays bought). Items bought with bought gold are marked as paid items.
- Every trade involving paid gold or paid items requires `IsPaidItemTradingAllowed` for BOTH players, fail closed. Players without it can still trade earned gold and earned items: UNVERIFIED, because Roblox's text covers items bought with "in-experience currency" and does not distinguish earned from bought. Fail closed until verified.
- Relics must not be listed for bought gold. Whether relics are account-bound is still undecided.
- A weekly purchase limit for bought gold (concept only), because a high price alone does not stop someone buying many packs.
- Market fee and price limits as mitigations for the risks below.

Named risks: third-party real-money trading of gold and items; account theft; refunds for gold purchases unverified; whether Roblox accepts this design is unverified; bought gold gives a pace and gear advantage that other players feel in PvP.

Known gap: buying with bought gold frees earned gold, which could buy relics if relics are tradable. Blocking bought-gold listings of relics does not prevent that; only account-binding of relics would (undecided).

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0018-monetization-policy.md)
