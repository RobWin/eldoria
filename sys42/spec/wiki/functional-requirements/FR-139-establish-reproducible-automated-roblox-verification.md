---
id: "FR-139"
type: "functional-requirement"
title: "Establish reproducible automated Roblox verification"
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
order: 39
goal: ["[[GOAL-007-reduce-reimplementation-and-regression-risk]]"]
delivery: 
delivery-checked: 
---

# Establish reproducible automated Roblox verification

Parent epic: #7

## User value
As a contributor, I want deterministic local and CI checks plus an isolated native Roblox test place so that gameplay regressions are detected without production data or manual-only testing.

## Requirements
Keep Rokit/Rojo/pesde/StyLua/Selene/Luau LSP/Lune pinned. Run formatting, lint, compilation, strict type-check of portable modules, deterministic tests and Rojo builds in CI. Separate native TestService test place from the game build; evaluate StudioTestService and Open Cloud for authorized isolated engine and multiplayer runs. Extend test contracts with every new gameplay slice. Use versioned lockfiles for actual dependencies and no overlapping frameworks.

## Acceptance criteria
- [ ] Clean checkout executes all mandatory checks; zero skipped or failing test cases in the baseline suite.
- [ ] CI builds test place and exposes artifact; native execution is verified in Studio before claiming engine tests pass.
- [ ] Actual recipe/item tests execute source, not a copied fixture; intentionally broken rule fails the runner.
- [ ] Add independent unit/invariant, mock persistence and multiplayer test coverage in the relevant gameplay stories.
- [ ] No production place, credentials or player data in automated PR checks; document remaining full-source type and engine automation coverage.

## Priority
P0 engineering foundation. Coordinate #18, #21, #24–#26.

## Delivery trace

- [GitHub issue #39](https://github.com/RobWin/eldoria/issues/39)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/39#issuecomment-7883113819)
- Requirements: [[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]], [[QR-007-reproduce-managed-source-and-builds]], [[QR-013-adopt-dependencies-with-reproducible-evidence]], [[QR-014-verify-gameplay-changes-with-reproducible-tests]]
- Strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-010](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-010)

Implementation evidence is partial: baseline CI and candidate build passed; native execution and candidate adoption are pending.
