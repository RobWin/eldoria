---
id: "FR-140"
type: "functional-requirement"
title: "Evaluate pinned SurvivorCore with an isolated vertical slice"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-004-reuse-research-and-automated-verification-evidence]]"]
related: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-107-economy-analytics-live-balancing-and-native-feature-reuse]]"]
building-blocks: []
priority: "Must"
lane: "platform"
order: 40
goal: ["[[GOAL-007-reduce-reimplementation-and-regression-risk]]"]
delivery: 
delivery-checked: 
---

# Evaluate pinned SurvivorCore with an isolated vertical slice

Parent epic: #7

## User value
As an Eldoria developer, I want to reuse tested survival gameplay where practical, rather than implement equivalent systems twice.

## Requirements
Build and inspect SurvivorCore v0.10.0 pre-release at a0133473e3ce93fc805c9faf872cb750df1e11f5. Use disposable place, isolated data and upstream license. Execute gather → craft → equip → fight → loot → trade with Eldoria-like data. Inspect dependency/API/test/architecture seams for grid inventory, unique items, persistence, combat, NPCs and quests. Compare coherent adoption, focused component reuse and retaining existing code. Keep one authority for inventory, equipment, persistence and combat; no unreviewed runtime dependency.

## Acceptance criteria
- [ ] Pinned demo builds in CI and artifact runs in disposable Roblox Studio.
- [ ] Document source-confirmed vs executed feature coverage, test gaps, license, mobile/multiplayer behavior and migration cost.
- [ ] Verify which hooks support spatial inventory, persistent item identity and secured loot; no claims based on roadmap.
- [ ] ADR selects adopt/partial reuse/reject with evidence and updates #18 and affected stories. Preserve current gameplay and saves.

## Priority
P0 evaluation before large new gameplay implementations. #18 remains the umbrella reuse assessment.

## Delivery trace

- [GitHub issue #40](https://github.com/RobWin/eldoria/issues/40)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/40#issuecomment-7883114219)
- Requirements: [[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]], [[QR-007-reproduce-managed-source-and-builds]], [[QR-013-adopt-dependencies-with-reproducible-evidence]], [[QR-014-verify-gameplay-changes-with-reproducible-tests]]
- Strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-010](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-010)

Implementation evidence is partial: baseline CI and candidate build passed; native execution and candidate adoption are pending.
