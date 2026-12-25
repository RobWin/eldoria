---
id: "EIF-007"
type: "external-interface"
title: "Roblox commerce and live operations APIs"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: ["[[FR-009-buy-and-sell-items-across-servers]]","[[FR-010-offer-transparent-optional-purchases]]","[[FR-012-measure-and-balance-the-economy]]"]
tags: ["external-interface","monetization","target-dependency"]
partner: "Roblox MarketplaceService, PolicyService, AnalyticsService, MemoryStoreService, MessagingService and configuration APIs"
tier: "core-operations"
short-title: "Planned Roblox services"
flows: [{"data":"Purchase and policy checks; telemetry; listing coordination","direction":"outbound","format":"Roblox managed APIs","label":"planned requests"},{"data":"Receipts, eligibility, configuration and notifications","direction":"inbound","format":"Roblox managed APIs","label":"planned responses"}]
---

# Roblox commerce and live operations APIs

**Purpose.** TARGET ONLY. These are recommended platform dependencies for #5–#7; no current source integration verified. ConfigService/Experiments and availability require review. No external payment gateway; no conversion of gold back to Robux.

**Flows.** See the typed data-flow records. Not connected to the current context projection because it is not implemented.

**Target boundary.** [[BB-033-economy-trade-and-optional-commerce]]

> [!note] Open points
> Confirm API availability and adoption through linked issues.
