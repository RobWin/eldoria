---
id: "BB-055"
type: "building-block"
title: "Pure monetization policy gate"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","monetization","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-011-respect-roblox-purchase-and-trading-policies]]","[[FR-052-disclose-optional-purchase-terms]]","[[FR-053-fulfill-verified-purchase-receipts-once]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-019-safe-free-player-progression]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-016-roblox-native-monetization-policy-and-safe-defaults]]"]
uses: ["[[BB-033-economy-trade-and-optional-commerce]]"]
location: "src/server/PolicyGate.luau; tests/shared/PolicyGateCases.luau"
state: "current"
superseded-by: 
---

# Pure monetization policy gate

## Purpose / Responsibility

Pure injected policy evaluation with fail-closed defaults and owner approval at product-class level. No live purchase or receipt wiring. ADR-0018; concrete product allowlist and persistence readiness remain mandatory.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/server/PolicyGate.luau; tests/shared/PolicyGateCases.luau. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
