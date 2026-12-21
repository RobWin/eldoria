---
id: "BB-056"
type: "building-block"
title: "Pure receipt decision ledger"
status: "draft"
created: "2026-12-21"
updated: "2026-12-21"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: ["[[BB-033-economy-trade-and-optional-commerce]]"]
tags: ["building-block","monetization","current-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-010-offer-transparent-optional-purchases]]","[[FR-052-disclose-optional-purchase-terms]]","[[FR-053-fulfill-verified-purchase-receipts-once]]","[[QR-003-fulfill-purchases-exactly-once]]","[[QR-019-safe-free-player-progression]]","[[QR-021-prevent-unsafe-inventory-and-trade-commands]]"]
decisions: ["[[DR-016-roblox-native-monetization-policy-and-safe-defaults]]"]
uses: []
location: "src/server/ReceiptLedger.luau; tests/shared/ReceiptLedgerCases.luau"
state: "current"
superseded-by: 
---

# Pure receipt decision ledger

## Purpose / Responsibility

Pure injected receipt decision: the store contract commit(receipt, grant) -> committed | duplicate | unknown requires receipt marker and grant to be durable together; committed and duplicate map to PurchaseGranted, anything else to NotProcessedYet. Per-server re-entry guard only. NOT wired to MarketplaceService; no real store, fencing or retention until #12. ADR-0018 (#16 status); tested in Lune only.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: src/server/ReceiptLedger.luau; tests/shared/ReceiptLedgerCases.luau. Review: PR 59.

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
