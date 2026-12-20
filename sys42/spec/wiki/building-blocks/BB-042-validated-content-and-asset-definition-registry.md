---
id: "BB-042"
type: "building-block"
title: "Validated content and asset definition registry"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-007-game-architecture-patterns-and-eldoria-implementation-guidance]]"]
related: []
tags: ["building-block","content","target-architecture"]
parent: "[[BB-004-shared-definitions-and-procedural-models]]"
drivers: ["[[FR-005-identify-and-own-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-010-treat-assets-as-replaceable-prefabs-with-reviewed-provenance]]"]
uses: ["[[BB-018-item-and-recipe-model]]","[[BB-020-race-data-model]]"]
location: "Target: shared/content and server-only content catalogs"
state: "target"
superseded-by: 
---

# Validated content and asset definition registry

## Purpose / Responsibility

Typed immutable/versioned definitions, stable IDs and reference validation. Public data subset replicates; private reward/rule data stays server-side. Runtime entity and asset are separate identities; the server asset adapter resolves the key, not the replicated content module.

## Interfaces

Use the explicit dependencies in the native white-box projection. The block is a responsibility boundary, not a mandatory separate package.

## Evidence and location

Target: shared/content and server-only content catalogs. Proposed, not implemented. See linked decisions and requirements.

## Quality / Performance

Verify linked quality scenarios before marking implementation current.
