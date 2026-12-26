---
id: "BB-035"
type: "building-block"
title: "Production mesh and animation catalog"
status: "draft"
created: "2026-12-20"
updated: "2026-12-26"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","assets","target-architecture"]
parent: "[[BB-006-visual-asset-intake-and-model-library]]"
drivers: ["[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-017-playable-client-frame-rate]]"]
decisions: ["[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-010-treat-assets-as-replaceable-prefabs-with-reviewed-provenance]]","[[DR-012-stream-worlds-and-profile-before-optimizing]]"]
uses: ["[[BB-023-approved-asset-lookup-and-attachment-contract]]","[[BB-026-local-blender-asset-pipeline]]"]
location: "assets/source/; assets/specs/; reviewed Studio asset folders"
state: "target"
superseded-by: 
---

# Production mesh and animation catalog

## Purpose / Responsibility

Author original production race body variants, hairstyles, faces, armor, weapons, backpacks, creature rigs/animations and environment kits. Keep separate editable sources and provenance, test fitting and collision, review front/side/rear views. None of these planned mesh categories is counted as a confirmed approved mesh.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: assets/source/; assets/specs/; reviewed Studio asset folders.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Current partial implementation

The converted-clip part of the animation catalog exists: `tools/anim/` (fetch, convert, preview, tests) turns licence-gated CC0
humanoid clips into procedural R15 keyframe modules in `src/shared/Eldoria/AnimationClips/`, registered by stable id in
`src/shared/Eldoria/AnimationRegistry.luau` (3 `harvest.*` one-shots and 7 `movement.*` clips: idle, walk, jog, sprint, jump start,
fall, land; loop flag and speed in studs per second for the loops, equal to `assets/animations/manifest.json`). Loops are
converted only when first and last pose close within the `loopTolerance` of `assets/animations/jobs.json`. See
`docs/ANIMATION-PIPELINE.md`. Not yet current: no movement clip is played by the client, none was verified in Studio, creature rigs
and original production animations remain target. The block state stays **target**.

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
