---
id: "BB-026"
type: "building-block"
title: "Local Blender asset pipeline"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]","[[SRC-008-survivorcore-runtime-and-architecture-conformance-review]]"]
related: []
tags: ["building-block","assets","current-architecture"]
parent: "[[BB-007-engineering-and-documentation]]"
drivers: ["[[FR-020-display-modular-equipment-on-every-playable-race]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-014-verify-gameplay-changes-with-reproducible-tests]]"]
decisions: []
uses: []
location: "tools/assets.mjs; tools/blender_asset.py; tools/glb.mjs; assets/specs/demo-crate.json"
state: "current"
superseded-by: 
---

# Local Blender asset pipeline

## Purpose / Responsibility

Local Blender and Node CLI plus committed race and environment generators/specs/sources (PR #56). Candidate assets are not necessarily imported or approved.

## Interfaces

No additional static block dependency is recorded.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: tools/assets.mjs; tools/blender_asset.py; tools/glb.mjs; assets/specs/demo-crate.json.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.


Current audit: [architecture review](https://github.com/RobWin/eldoria/blob/main/docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).
