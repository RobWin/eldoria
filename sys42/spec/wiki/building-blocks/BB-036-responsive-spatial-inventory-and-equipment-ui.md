---
id: "BB-036"
type: "building-block"
title: "Responsive spatial inventory and equipment UI"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","accessibility","target-architecture"]
parent: "[[BB-002-roblox-client-presentation]]"
drivers: ["[[FR-023-manage-inventory-across-supported-devices]]","[[FR-049-manage-inventory-without-drag-only-controls]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-012-make-inventory-interaction-accessible-and-understandable]]"]
decisions: ["[[DR-009-replicate-authoritative-state-with-bounded-prediction]]"]
uses: ["[[BB-030-canonical-item-inventory-and-equipment-domain]]","[[BB-019-remote-and-bindable-contracts]]","[[BB-023-approved-asset-lookup-and-attachment-contract]]"]
location: "Target evolution of EldoriaClient"
state: "target"
superseded-by: 
---

# Responsive spatial inventory and equipment UI

## Purpose / Responsibility

Grid and character preview, tooltip comparison, non-drag touch/gamepad interactions and revision reconciliation. Evaluate native UI vs React Luau OR Fusion; not both.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: Target evolution of EldoriaClient.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
