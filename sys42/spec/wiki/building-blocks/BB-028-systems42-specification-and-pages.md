---
id: "BB-028"
type: "building-block"
title: "Systems42 specification and Pages"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","documentation","current-architecture"]
parent: "[[BB-007-engineering-and-documentation]]"
drivers: ["[[FR-025-evaluate-and-verify-reusable-gameplay-capabilities]]","[[FR-055-find-specification-content-by-topic-and-synonym]]","[[QR-007-reproduce-managed-source-and-builds]]","[[QR-020-discoverable-published-requirements]]"]
decisions: ["[[DR-001-adopt-systems42-in-the-game-repository]]"]
uses: ["[[EIF-004-github-repository-and-actions]]","[[EIF-006-github-pages-and-systems42-upstream]]"]
location: "sys42/; scripts/setup-systems42.py; scripts/build-systems42-site.py; .github/workflows/systems42-pages.yml"
state: "current"
superseded-by: 
---

# Systems42 specification and Pages

## Purpose / Responsibility

Pinned method and dashboard export to public GitHub Pages; schema, traceability, search regression and anonymous HTTPS verification. Documentation tooling is build-time only.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: sys42/; scripts/setup-systems42.py; scripts/build-systems42-site.py; .github/workflows/systems42-pages.yml.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
