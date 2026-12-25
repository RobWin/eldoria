---
id: "DR-016"
type: "decision-record"
title: "Roblox-native monetization policy and safe defaults"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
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

A "paid item" is an item obtained with Robux or real currency. Earned gold is a separate in-game currency and is not a paid item; bought gold, and anything obtained with it, is treated as a paid item (amended 2026-12-25). No paid-item exchange exists unless `IsPaidItemTradingAllowed == true` AND the owner explicitly approves it.

## Decision

Platform eligibility is not product authorization. The module exposes eligibility facts and a product-class approval gate only; the future server checkout boundary must check concrete product allowlisting, applicable player policy and current durable receipt readiness. No sales or paid-item exchange may be enabled by this PR.

1. Approved scope is nothing enabled. All sales stay disabled until the owner approves each product class.
2. Add the pure module `src/server/PolicyGate.luau`. It evaluates a policy fetch function fail-closed: every capability is false unless the Roblox field is exactly `true`.
3. Paid random loot is never allowed in v1; custom Robux-for-item exchange is always disabled.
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
- Issue #15 status: only the pure catalog rules `src/server/ProductCatalog.luau` (BB-057) exist. They validate entries (disclosure fields, non-tradable paid items, no random contents, no stored price) and compute availability from injected `canSell` and price providers. They are not wired to PolicyGate, MarketplaceService, a prompt or a grant, and are tested in Lune only (no Studio run). Purchases stay disabled until #12/#16.
- #16 status: `src/server/ReceiptLedger.luau` is a pure decision module with the store contract `store.commit(receipt, grant) -> "committed" | "duplicate" | "unknown"` (receipt marker and grant durable together, "committed" only after durable confirmation). The per-product map is the allowlist. It is NOT wired to MarketplaceService, no real store exists, and wiring is blocked by #12. Tests are Lune only (`tests/shared/ReceiptLedgerCases.luau`). Sales stay disabled.
- The sys42 wiki page for FR-011 is not updated here; the PRD stays authoritative per ADR-0003 (follow-up).

## Unverified / open questions

- Meaning of `PurchaseIdLog`.
- Private-server fee percentage.
- Affected ages/regions for the restricted flags.
- Legality of custom Robux-for-item trading (treated as disabled).

## Limitations

Tests run in Lune only (`tests/shared/PolicyGateCases.luau`), not in Studio. The native Studio run and a capability check in an authorized environment were NOT executed.

## Amendment 2026-12-25: bought gold (owner decision, chat)

Options weighed (see [ECONOMY-CONCEPT](../ECONOMY-CONCEPT.md) section 5): A, Robux only for space, land and cosmetics (the rule until now); B, additionally gold for the player's own upgrades; C, everything, including gear from other players. The owner chose **B**, to balance revenue against fair play.

- Robux to bought gold is one-way: bought gold is never converted back to Robux or money.
- Earned gold and bought gold are tracked as separate balances. Bought gold is never used in player trade or the marketplace.
- Allowed uses of bought gold: the gold share of the player's own upgrades, account-bound building material, and cosmetics.
- Relics from runs stay required for strong upgrades. Bought gold never buys combat gear, relics or random items; paid random loot stays forbidden (point 3).
- A run that only gathers resources is a full extraction (FR-003); this does not change any loss rule.
- Consequence: bought gold gives a pace advantage that other players also feel in PvP.
- Known gap: paying upgrades with bought gold frees earned gold for trade.
- Open dependency: whether relics are account-bound is not decided. If relics are tradable, freed earned gold can buy them, and then "relics stay required" no longer limits what Robux achieves. Binding is not stated as decided here.
- Unverified: whether Roblox accepts the two-balance split as sufficient for its paid-item rules; refund handling for gold purchases.
- Nothing is enabled. #12, #16 and the per-class owner approval above still apply; issues #80 and #133 are still to be aligned.

[Canonical ADR](https://github.com/RobWin/eldoria/blob/main/docs/adr/0018-monetization-policy.md)
