---
id: "DR-001"
type: "decision-record"
title: "Adopt Systems42 in the game repository"
status: "draft"
created: "2026-12-19"
updated: "2026-12-19"
sources: ["[[SRC-001-eldoria-vision-and-prd-baseline]]"]
related: []
tags: ["decision-record"]
kind: "architecture"
---

# Adopt Systems42 in the game repository

Status: Proposed.

## Context
Robotelos-Arc demonstrates typed requirements, quality scenarios and architecture traceability. Eldoria has a growing backlog and existing partially managed Rojo source. Current Systems42 upstream uses sys42/method, sys42/spec and sys42/custom and a supported installer.

## Decision
Prefer an in-repository specification to a second architecture repo, so requirements and source evolve in one PR. Use the official installer from pinned commit 1a4c968195a3f27a22c06dd4c98aee3926ea5b98 and dashboard 0.29.0. Keep upstream method generated locally/CI and project content committed. Existing Vision and PRD remain authoritative until explicitly migrated; typed draft wiki is a traceable projection. GitHub is authority for delivery and task progress.

## Alternatives
Flat docs only (low overhead, weak traceability); separate architecture repo (clean boundary, extra sync). The in-repo approach is reversible and does not change gameplay.

## Consequences
Schema/trace checks run independently of Roblox builds. Upstream method licenses are preserved by installer. Public repo/Pages are allowed by owner but must not expose secrets, player data or unlicensed assets. Review Git history and assets before changing visibility. Publish static reviewed wiki only; no production Roblox publishing.

[ADR](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/adr/0003-systems42.md)
