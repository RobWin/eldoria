---
id: "BB-037"
type: "building-block"
title: "Quest and encounter progression"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","exploration","target-architecture"]
parent: "[[BB-003-roblox-server-gameplay]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-028-guide-players-through-their-first-expedition]]","[[FR-029-discover-optional-landmarks-and-rewards]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-015-first-session-comprehension]]"]
decisions: ["[[DR-005-prefer-component-composition-before-adopting-ecs]]","[[DR-011-use-state-machines-before-complex-npc-planners]]"]
uses: ["[[BB-012-combat-and-enemy-spawning]]","[[BB-031-expedition-and-settlement-progression]]"]
location: "Target quest and progression capability"
state: "target"
superseded-by: 
---

# Quest and encounter progression

## Purpose / Responsibility

First-adventure guidance, optional discoveries and repeatable encounters. Evaluate SurvivorCore quests or Roblox Missions feature packages before new logic; no existing full quest engine verified.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **target**. Target means a proposed responsibility, not an implemented module.
- Location: Target quest and progression capability.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
