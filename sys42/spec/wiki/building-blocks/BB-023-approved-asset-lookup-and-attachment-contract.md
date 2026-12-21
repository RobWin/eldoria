---
id: "BB-023"
type: "building-block"
title: "Approved asset lookup and attachment contract"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","assets","current-architecture"]
parent: "[[BB-006-visual-asset-intake-and-model-library]]"
drivers: ["[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: []
uses: ["[[EIF-003-roblox-asset-service]]"]
location: "src/server_storage/EldoriaAssets/AssetLibrary.luau; ImportGuide.luau"
state: "current"
superseded-by: 
---

# Approved asset lookup and attachment contract

## Purpose / Responsibility

Bodies: race-keyed HumanoidDescription. Weapons: item-keyed Tool with MeshPart Handle and non-empty MeshId. Creatures: Type_Variant or Type_Default Model with root, Humanoid and Animator. Hair, Faces, Clothing, Armor and Accessories use fitted Accessory handles/attachments. ReviewStatus=Approved is necessary; runtime code does not prove asset approval or license. Folder presence and real asset IDs in Studio must be enumerated separately. The code-mesh path (CodeWeaponVisual) is a separate, INTERIM lookup that never reads AssetLibrary: precedence in makeToolInstance is Approved template, then code mesh, then prototype.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server_storage/EldoriaAssets/AssetLibrary.luau; ImportGuide.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
