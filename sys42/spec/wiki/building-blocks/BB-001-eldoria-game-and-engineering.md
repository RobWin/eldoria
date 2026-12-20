---
id: "BB-001"
type: "building-block"
title: "Eldoria game and engineering"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","architecture","current-architecture"]
parent: "[[CTX-001-eldoria-technical-context]]"
drivers: ["[[FR-001-customize-fantasy-characters]]","[[FR-002-explore-connected-fantasy-regions]]","[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
decisions: []
uses: ["[[BB-002-roblox-client-presentation]]","[[BB-003-roblox-server-gameplay]]","[[BB-004-shared-definitions-and-procedural-models]]","[[BB-005-studio-owned-world-and-runtime-objects]]","[[BB-006-visual-asset-intake-and-model-library]]","[[BB-007-engineering-and-documentation]]"]
location: "Repository root; default.project.json; Eldoria-original.rbxl"
state: "current"
superseded-by: 
---

# Eldoria game and engineering

## Purpose / Responsibility

Composition boundary for the Roblox game, its Studio-owned world and engineering workflows. The children distinguish runtime code, asset authoring and delivery infrastructure. A successful Rojo code build does not reconstruct the full game.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: Repository root; default.project.json; Eldoria-original.rbxl.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
