---
id: "FR-132"
type: "functional-requirement"
title: "Render equipped gear on all playable races"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-020-display-modular-equipment-on-every-playable-race]]","[[QR-006-support-accessible-multiplayer-performance]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "story"
parent: ["[[FR-125-modular-equipment-combat-loadouts-and-spellbook]]"]
building-blocks: []
priority: "Must"
lane: "backbone"
order: 32
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Render equipped gear on all playable races

Parent epic: #25

## User story / scope
Use Roblox Tool/Accessory and race-compatible attachments as presentation of authoritative equipment. Define rig and attachment contracts, fallback visuals and cleanup on respawn/unequip. Preserve original models and verify body proportions.

## Priority / dependencies
P0. Equipment slots and existing CreatureFactory/RaceData/asset catalog.

## Acceptance criteria
- [ ] Helmet, chest armor, boots, sword, shield and backpack visibly attach to Elf, Dwarf, Human and Orc; no duplicate attachments, severe clipping or invisible gameplay gear; visuals update after swap and respawn.

## Verification
Four-race Studio screenshot matrix, attachment validation, respawn and two-client replication tests.

## Definition of Done
Acceptance criteria and automated tests pass; record Studio evidence where needed, link requirements and solution strategy, and update the implementation-plan comment after every verified slice. Preserve existing behavior and saves. No production data or automatic publishing.

## Delivery trace

- [GitHub issue #32](https://github.com/RobWin/eldoria/issues/32)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/32#issuecomment-7882796940)
- Product requirements: [[FR-020-display-modular-equipment-on-every-playable-race]]
- Quality goals: [[QR-006-support-accessible-multiplayer-performance]], [[QR-011-keep-equipment-visuals-and-actions-consistent]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-008](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-008)

> [!note] Open points
> Scope and implementation evidence pending review.
