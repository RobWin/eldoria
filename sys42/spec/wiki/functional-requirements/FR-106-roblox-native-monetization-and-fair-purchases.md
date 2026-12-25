---
id: "FR-106"
type: "functional-requirement"
title: "Roblox-Native Monetization and Fair Purchases"
status: "draft"
created: "2026-12-19"
updated: "2026-12-25"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-010-offer-transparent-optional-purchases]]","[[FR-011-respect-roblox-purchase-and-trading-policies]]","[[QR-002-recover-interrupted-transactions]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-004-preserve-fair-free-player-progression]]","[[QR-009-protect-data-and-public-documentation]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Should"
lane: "backbone"
order: 6
goal: ["[[GOAL-005-earn-voluntary-fair-revenue]]"]
delivery: 
delivery-checked: 
---

# Roblox-Native Monetization and Fair Purchases

## Player value
Players can optionally purchase cosmetics and clearly described products through trusted Roblox payment flows without being disadvantaged in the free progression if they do not pay; a pace and gear advantage from bought gold is accepted by the owner (see requirements).

## Requirements
- Prefer native Roblox Shop, Developer Products, passes, regional pricing and MarketplaceService receipt handling; evaluate official Bundles/Core feature packages.
- Prioritize cosmetics and optional benefits (noncompetitive except bought gold, see below); any limited-use products must be transparent, balanced and have equivalent earnable gameplay opportunities.
- No paid random loot, pressure prompts, artificial scarcity, pay-to-win (except the owner-accepted bought gold below) or purchase-linked loss of permanent progression. Exception ([[DR-016-roblox-native-monetization-policy-and-safe-defaults]], amendment 2026-12-25): bought gold, bought with Robux one way only, may speed up a player's own upgrades, buy combat gear (from merchants or players) and be used in player trade and the marketplace. The owner accepts some pay-to-win and this is stated openly: other players feel it in PvP. Bought gold is priced high so that a few hours of play earn more gold than buying it (rates open). Still no paid random items, no Robux-priced listings or real-money trade, and no Robux-only item or gate; relics stay required for strong upgrades (proposal: not listable for bought gold).
- Validate PolicyService restrictions and current Roblox policies, including any paid-item trading and Robux transfer rules.
- Evaluate Creator Rewards and optional private servers/subscriptions without assuming revenue eligibility.
## Acceptance criteria
- Native purchase flow grants the exact disclosed entitlement once even on retries, disconnects and failed writes.
- UI uses actual applicable prices, clearly states uses/duration and respects restrictions.
- Free players can complete the core gameplay loop and remain competitive through play, even though bought gold gives paying players a pace advantage.
- No production purchases or player data are used in automated tests.
## Testing / DoD
Mock receipt/policy tests and authorized development-place tests pass; document any platform tests not executable and leave unapproved products disabled.
## Priority
P1 after fun and economy fundamentals.

## Child stories
- [ ] #15
- [ ] #16
- [ ] #17

## Delivery trace

- [GitHub issue #6](https://github.com/RobWin/eldoria/issues/6)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/6#issuecomment-7876051776)
- Product requirements: [[FR-010-offer-transparent-optional-purchases]], [[FR-011-respect-roblox-purchase-and-trading-policies]]
- Quality goals: [[QR-002-recover-interrupted-transactions]], [[QR-003-fulfill-purchases-exactly-once]], [[QR-004-preserve-fair-free-player-progression]], [[QR-009-protect-data-and-public-documentation]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-004](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-004)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
