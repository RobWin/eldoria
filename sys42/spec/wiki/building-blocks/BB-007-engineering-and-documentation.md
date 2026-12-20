---
id: "BB-007"
type: "building-block"
title: "Engineering and documentation"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","engineering","current-architecture"]
parent: "[[BB-001-eldoria-game-and-engineering]]"
drivers: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[FR-055-find-specification-content-by-topic-and-synonym]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-013-adopt-dependencies-with-reproducible-evidence]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]","[[QR-020-discoverable-published-requirements]]"]
decisions: ["[[DR-001-adopt-systems42-in-the-game-repository]]","[[DR-013-use-deterministic-gameplay-tests-and-isolated-engine-verification]]"]
uses: ["[[EIF-004-github-repository-and-actions]]","[[EIF-005-development-package-and-tool-sources]]"]
location: "rokit.toml; pesde.toml; package.json; .github/workflows; sys42/"
state: "current"
superseded-by: 
---

# Engineering and documentation

## Purpose / Responsibility

Reproducible code builds, source tests, asset CLI, dependency evaluation and published Systems42 specification. The engineering tools never map into production Roblox.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: rokit.toml; pesde.toml; package.json; .github/workflows; sys42/.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
