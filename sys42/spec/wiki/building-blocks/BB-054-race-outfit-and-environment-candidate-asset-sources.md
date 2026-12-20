---
id: "BB-054"
type: "building-block"
title: "Race outfit and environment candidate asset sources"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","assets","current-architecture"]
parent: "[[BB-006-visual-asset-intake-and-model-library]]"
drivers: ["[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-017-playable-client-frame-rate]]"]
decisions: ["[[DR-015-survivorcore-adopted-as-eldoria-code]]","[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]"]
uses: ["[[BB-021-playable-character-visual-prototypes]]","[[BB-023-approved-asset-lookup-and-attachment-contract]]","[[BB-026-local-blender-asset-pipeline]]"]
location: "assets/source/; assets/specs/; assets/catalog/roblox-asset-ids.md; assets/studio/eldoria-assets.rbxm; tools/gen/"
state: "current"
superseded-by: 
---

# Race outfit and environment candidate asset sources

## Purpose / Responsibility

PR #56 added Blender sources for four race kits, Orc body draft and environment kits; approved Studio templates are still separate. BodyMeshes path guarded by ReviewStatus; runtime fit, swatches and imported assets unverified. Distinguish source existence, imported, and approved.

## Evidence and location

Current source responsibility (not fully runtime verified). Location: assets/source/; assets/specs/; assets/catalog/roblox-asset-ids.md; assets/studio/eldoria-assets.rbxm; tools/gen/. Audit: [bc904ef](https://github.com/RobWin/eldoria/commit/bc904ef5c2bc7b0c62da35377e68f4eb5b735157).

## Quality / Performance

See linked requirements and [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
