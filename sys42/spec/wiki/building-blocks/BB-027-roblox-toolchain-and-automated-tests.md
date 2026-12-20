---
id: "BB-027"
type: "building-block"
title: "Roblox toolchain and automated tests"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","testing","current-architecture"]
parent: "[[BB-007-engineering-and-documentation]]"
drivers: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
decisions: []
uses: ["[[BB-018-item-and-recipe-model]]","[[EIF-004-github-repository-and-actions]]","[[EIF-005-development-package-and-tool-sources]]"]
location: "rokit.toml; pesde.toml; tests/; tests.project.json; .github/workflows/ci.yml"
state: "current"
superseded-by: 
---

# Roblox toolchain and automated tests

## Purpose / Responsibility

Rokit pins Rojo, StyLua, Selene, Luau LSP, Lune and pesde. Lune executes catalog tests; native TestService place is built but not engine-executed. pesde manifest has no declared gameplay dependencies.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: rokit.toml; pesde.toml; tests/; tests.project.json; .github/workflows/ci.yml.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
