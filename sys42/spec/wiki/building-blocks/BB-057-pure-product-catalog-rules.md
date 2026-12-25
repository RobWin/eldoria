---
id: "BB-057"
type: "building-block"
title: "Pure product catalog rules"
status: "draft"
created: "2026-12-21"
updated: "2026-12-26"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-033-economy-trade-and-optional-commerce]]","[[BB-055-pure-monetization-policy-gate]]"]
tags: ["building-block","monetization","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-010-offer-transparent-optional-purchases]]","[[FR-052-disclose-optional-purchase-terms]]","[[FR-053-fulfill-verified-purchase-receipts-once]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-019-safe-free-player-progression]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-016-roblox-native-monetization-policy-and-safe-defaults]]"]
uses: []
location: "src/server/ProductCatalog.luau; tests/shared/ProductCatalogCases.luau"
state: "current"
superseded-by: 
---

# Pure product catalog rules

## Purpose / Responsibility

Pure validation of catalog entries (disclosed benefit, duration and usage limits, non-tradable paid items, no paid random contents, no stored price) and fail-closed availability from injected sale and price providers. Wired only into the Studio-only test shop (PolicyGate, ReceiptLedger and the real PolicyService read; active only when `RunService:IsStudio()`, in-memory fake store, nothing saved); not wired to MarketplaceService, a real purchase prompt or a durable entitlement grant. Blocked by #12 and #16; purchases stay disabled.

## Evidence and location

Current source responsibility (Lune tests only; the test shop was not run in Studio in the real places yet). Location: src/server/ProductCatalog.luau; tests/shared/ProductCatalogCases.luau. Issue #15 pure slice. Test-shop users: src/server/EldoriaDevShop.server.luau, src/server/DevShopSession.luau (tests/shared/DevShopSessionCases.luau, DevShopRulesCases.luau); see docs/PLAYTEST-SHOP.md.

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
