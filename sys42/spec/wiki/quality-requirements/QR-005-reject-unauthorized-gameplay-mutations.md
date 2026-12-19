---
id: "QR-005"
type: "quality-requirement"
title: "Reject unauthorized gameplay mutations"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-001-eldoria-vision-and-prd-baseline]]"]
related: ["[[FR-102-persistent-settlement-and-progression]]","[[FR-103-expedition-loot-state-and-extraction-resolution]]","[[FR-104-item-lifecycle-crafting-and-sustainable-economy]]","[[FR-105-player-trading-and-cross-server-marketplace]]","[[FR-108-define-item-identity-rarity-and-trade-eligibility]]","[[FR-110-establish-earnable-gold-and-resource-sources-and-sinks]]","[[FR-111-expand-crafting-repair-salvage-and-professions]]","[[FR-112-implement-recoverable-item-and-currency-transactions]]","[[FR-113-implement-secure-direct-player-trading]]","[[FR-114-build-a-cross-server-gold-marketplace]]"]
tags: ["quality-requirement"]
dimensions: ["secure"]
priority: "must"
testable: true
---

# Reject unauthorized gameplay mutations

**Scenario (Q42 quality scenario).**

- **Source.** Untrusted client
- **Stimulus.** Send forged item IDs, quantities or stale confirmations
- **Environment.** Server remote and transaction tests
- **Response.** Reject invalid request without state changes
- **Measure.** Zero unauthorized mutations in negative and concurrency tests

**Applies to.** [[FR-102-persistent-settlement-and-progression]], [[FR-103-expedition-loot-state-and-extraction-resolution]], [[FR-104-item-lifecycle-crafting-and-sustainable-economy]], [[FR-105-player-trading-and-cross-server-marketplace]], [[FR-108-define-item-identity-rarity-and-trade-eligibility]], [[FR-110-establish-earnable-gold-and-resource-sources-and-sinks]], [[FR-111-expand-crafting-repair-salvage-and-professions]], [[FR-112-implement-recoverable-item-and-currency-transactions]], [[FR-113-implement-secure-direct-player-trading]], [[FR-114-build-a-cross-server-gold-marketplace]]

**Evidence:** Linked issue plan and test results.
