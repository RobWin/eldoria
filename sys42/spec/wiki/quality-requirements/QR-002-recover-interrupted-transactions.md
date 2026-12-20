---
id: "QR-002"
type: "quality-requirement"
title: "Recover interrupted transactions"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-001-eldoria-vision-and-prd-baseline]]"]
related: ["[[FR-101-expedition-and-extraction-loop]]","[[FR-102-persistent-settlement-and-progression]]","[[FR-103-expedition-loot-state-and-extraction-resolution]]","[[FR-105-player-trading-and-cross-server-marketplace]]","[[FR-106-roblox-native-monetization-and-fair-purchases]]","[[FR-109-implement-equipment-durability-limited-use-items-and-magical-charges]]","[[FR-110-establish-earnable-gold-and-resource-sources-and-sinks]]","[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[FR-113-implement-secure-direct-player-trading]]","[[FR-114-build-a-cross-server-gold-marketplace]]","[[FR-116-implement-idempotent-roblox-purchase-receipt-fulfillment]]"]
tags: ["quality-requirement"]
dimensions: ["reliable"]
priority: "must"
testable: true
---

# Recover interrupted transactions

**Scenario (Q42 quality scenario).**

- **Source.** Server or persistence adapter
- **Stimulus.** Fail after each durable transition
- **Environment.** Fresh process with isolated durable fixtures
- **Response.** Resume to one committed or compensated outcome
- **Measure.** Zero double-spend or unauthorized balance changes across the fault matrix

**Applies to.** [[FR-101-expedition-and-extraction-loop]], [[FR-102-persistent-settlement-and-progression]], [[FR-103-expedition-loot-state-and-extraction-resolution]], [[FR-105-player-trading-and-cross-server-marketplace]], [[FR-106-roblox-native-monetization-and-fair-purchases]], [[FR-109-implement-equipment-durability-limited-use-items-and-magical-charges]], [[FR-110-establish-earnable-gold-and-resource-sources-and-sinks]], [[FR-112-implement-recoverable-item-and-currency-transactions]], [[FR-113-implement-secure-direct-player-trading]], [[FR-114-build-a-cross-server-gold-marketplace]], [[FR-116-implement-idempotent-roblox-purchase-receipt-fulfillment]]

**Evidence:** Linked issue plan and test results.
