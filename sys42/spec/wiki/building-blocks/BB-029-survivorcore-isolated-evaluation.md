---
id: "BB-029"
type: "building-block"
title: "SurvivorCore isolated evaluation"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]","[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","engineering","current-architecture"]
parent: "[[BB-007-engineering-and-documentation]]"
drivers: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
decisions: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]","[[DR-005-prefer-component-composition-before-adopting-ecs]]","[[DR-007-use-a-shared-lightweight-ability-and-effect-model]]","[[DR-013-use-deterministic-gameplay-tests-and-isolated-engine-verification]]"]
uses: ["[[EIF-004-github-repository-and-actions]]"]
location: ".github/workflows/reuse-poc.yml"
state: "current"
superseded-by: 
---

# SurvivorCore isolated evaluation

## Purpose / Responsibility

The pinned upstream CI demo still builds independently. The adapted MIT code in src/shared/SurvivorCore is active via the server port under ADR-0017. This engineering block describes the comparison workflow only.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: .github/workflows/reuse-poc.yml.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.


Current audit: [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
