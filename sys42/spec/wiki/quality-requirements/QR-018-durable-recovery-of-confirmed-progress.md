---
id: "QR-018"
type: "quality-requirement"
title: "Durable recovery of confirmed progress"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-005-refined-eldoria-product-objectives-and-search-vocabulary]]"]
related: ["[[FR-033-separate-carried-loot-from-secured-property]]","[[FR-034-resolve-defeat-and-extraction-without-conflicting-outcomes]]","[[FR-035-resume-after-a-normal-disconnection]]","[[FR-036-store-and-retrieve-property-at-a-personal-settlement]]","[[FR-051-settle-a-marketplace-sale-once]]","[[FR-053-fulfill-verified-purchase-receipts-once]]"]
tags: ["quality-requirement","persistence"]
dimensions: ["reliable"]
priority: "must"
testable: true
---

# Durable recovery of confirmed progress

**Scenario (Q42 quality scenario).**

- **Source.** Player or server
- **Stimulus.** Disconnects or restarts after a confirmed mutation
- **Environment.** Isolated persisted profile and injected restart faults
- **Response.** Restore confirmed property and defined expedition outcome without duplicate mutation
- **Measure.** Zero loss of acknowledged secured items and zero duplicate grants across all defined recovery cases

**Applies to.** [[FR-033-separate-carried-loot-from-secured-property]], [[FR-034-resolve-defeat-and-extraction-without-conflicting-outcomes]], [[FR-035-resume-after-a-normal-disconnection]], [[FR-036-store-and-retrieve-property-at-a-personal-settlement]], [[FR-051-settle-a-marketplace-sale-once]], [[FR-053-fulfill-verified-purchase-receipts-once]]

**Delivery:** [#3](https://github.com/RobWin/eldoria/issues/3), [#12](https://github.com/RobWin/eldoria/issues/12), [#16](https://github.com/RobWin/eldoria/issues/16), [#30](https://github.com/RobWin/eldoria/issues/30).

Thresholds described as proposed are not measured baselines or release guarantees.
