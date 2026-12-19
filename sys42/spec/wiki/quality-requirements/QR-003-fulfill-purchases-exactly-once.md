---
id: "QR-003"
type: "quality-requirement"
title: "Fulfill purchases exactly once"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-001-eldoria-vision-and-prd-baseline]]"]
related: ["[[FR-106-roblox-native-monetization-and-fair-purchases]]","[[FR-115-integrate-roblox-native-shop-and-transparent-product-catalog]]","[[FR-116-implement-idempotent-roblox-purchase-receipt-fulfillment]]","[[FR-117-evaluate-policyservice-creator-rewards-and-robux-transfer-eligibility]]"]
tags: ["quality-requirement"]
dimensions: ["reliable"]
priority: "must"
testable: true
---

# Fulfill purchases exactly once

**Scenario (Q42 quality scenario).**

- **Source.** Roblox or mock provider
- **Stimulus.** Repeat receipt or fail a persistence write
- **Environment.** Isolated profile and payment mocks
- **Response.** Grant only after verified durable processing; retry safely
- **Measure.** Zero duplicate or unverified grants across replay scenarios

**Applies to.** [[FR-106-roblox-native-monetization-and-fair-purchases]], [[FR-115-integrate-roblox-native-shop-and-transparent-product-catalog]], [[FR-116-implement-idempotent-roblox-purchase-receipt-fulfillment]], [[FR-117-evaluate-policyservice-creator-rewards-and-robux-transfer-eligibility]]

**Evidence:** Linked issue plan and test results.
