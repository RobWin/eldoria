---
id: "QR-007"
type: "quality-requirement"
title: "Reproduce managed source and builds"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-001-eldoria-vision-and-prd-baseline]]"]
related: ["[[FR-107-economy-analytics-live-balancing-and-native-feature-reuse]]","[[FR-108-define-item-identity-rarity-and-trade-eligibility]]","[[FR-118-evaluate-official-roblox-feature-packages-and-reusable-economy-components]]","[[FR-121-systems42-requirements-and-architecture-governance]]"]
tags: ["quality-requirement"]
dimensions: ["maintainable"]
priority: "must"
testable: true
---

# Reproduce managed source and builds

**Scenario (Q42 quality scenario).**

- **Source.** Contributor or CI
- **Stimulus.** Restore from a clean checkout
- **Environment.** Pinned toolchain and isolated Studio copy
- **Response.** Restore managed source, run checks, document world boundary
- **Measure.** All configured build/lint/source checks pass; no claim that code snapshot restores whole world

**Applies to.** [[FR-107-economy-analytics-live-balancing-and-native-feature-reuse]], [[FR-108-define-item-identity-rarity-and-trade-eligibility]], [[FR-118-evaluate-official-roblox-feature-packages-and-reusable-economy-components]], [[FR-121-systems42-requirements-and-architecture-governance]]

**Evidence:** Linked issue plan and test results.
