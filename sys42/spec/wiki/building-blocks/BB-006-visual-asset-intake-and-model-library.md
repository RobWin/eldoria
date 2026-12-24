---
id: "BB-006"
type: "building-block"
title: "Visual asset intake and model library"
status: "draft"
created: "2026-12-20"
updated: "2026-12-23"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","assets","current-architecture"]
parent: "[[BB-001-eldoria-game-and-engineering]]"
drivers: ["[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-007-reproduce-managed-source-and-builds]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-010-treat-assets-as-replaceable-prefabs-with-reviewed-provenance]]"]
uses: ["[[BB-004-shared-definitions-and-procedural-models]]","[[EIF-003-roblox-asset-service]]"]
location: "src/server_storage/EldoriaAssets/; EldoriaArtDirection.luau"
state: "current"
superseded-by: 
---

# Visual asset intake and model library

## Purpose / Responsibility

Source-backed asset selection and review contract. Approved assets may exist in Studio, but none is independently confirmed by the tracked model files. GetBody, GetWeapon, GetCreature and SetAccessory gate on ReviewStatus=Approved and structural checks; fallback remains procedural. INTERIM exception: IronSword and the eight enemy weapon rows with a meshId in WeaponDefs can be built at runtime from an uploaded Blender mesh (src/server/CodeWeaponVisual.luau, data in src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau, wired in makeToolInstance) when no Approved template exists; this is not a ReviewStatus=Approved library asset and its live permission is not verified. See docs/MELEE-ANIMATION.md, v3 longsword, code mesh path.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server_storage/EldoriaAssets/; EldoriaArtDirection.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
