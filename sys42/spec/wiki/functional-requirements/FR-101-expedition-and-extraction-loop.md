---
id: "FR-101"
type: "functional-requirement"
title: "Expedition and Extraction Loop"
status: "draft"
created: "2026-12-19"
updated: "2026-12-25"
sources: ["[[SRC-002-github-delivery-backlog-baseline]]"]
related: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-003-secure-expedition-loot]]","[[FR-013-adventure-alone-or-cooperatively]]","[[FR-014-resume-saved-progression]]","[[QR-001-conserve-items-and-gold]]","[[QR-002-recover-interrupted-transactions]]","[[QR-006-support-accessible-multiplayer-performance]]"]
tags: ["functional-requirement"]
stereotype: "agile"
level: "epic"
parent: []
building-blocks: []
priority: "Must"
lane: "backbone"
order: 1
goal: ["[[GOAL-002-enjoy-repeatable-expeditions]]"]
delivery: 
delivery-checked: 
---

# Expedition and Extraction Loop

## Description and player value
Players need a repeatable reason to leave a safe settlement, take risks in the world, and return with meaningful rewards. This epic delivers Eldoria's first complete extraction loop.

## Functional requirements
- Prepare a character and loadout at a safe settlement.
- Enter an expedition region with optional objectives, resources, PvE threats, and extraction choices.
- Distinguish secured settlement resources from unsecured expedition loot.
- Resolve successful extraction, death, disconnect, and reconnect consistently.
- Explain item loss before a run begins.

## Non-functional requirements
- Server-authoritative loot ownership, extraction, death and persistence.
- Mobile-readable objectives, timers and interaction prompts.
- No production player data in tests and no automatic production publishing.

## Dependencies
- Existing inventory and persistence behavior review.
- Settlement storage and item identity contract.

## Acceptance criteria
- A player can prepare, deploy, collect loot, and successfully extract it to persistent storage.
- A run that only gathers resources can be extracted successfully without an artifact, relic or kill.
- A player who dies or fails to extract loses only the documented unsecured items.
- Rejoining during a run returns the player to a defined recovery state without duplicating or silently erasing items.
- Two players can contest extraction without duplicating rewards.

## Testing requirements
- Deterministic tests for loot state transitions and item conservation.
- Studio tests for solo, two-player contest, death, disconnect, reconnect, and duplicate extraction requests.

## Definition of Done
- Acceptance criteria pass in a disposable development place.
- Data migration and recovery behavior are documented.
- User-facing loss rules and controls are reviewed on desktop and mobile.

## Child issues
Will be linked after the implementation slices are created.

## Delivery trace

- [GitHub issue #1](https://github.com/RobWin/eldoria/issues/1)
- [Implementation plan and checklist](https://github.com/RobWin/eldoria/issues/1#issuecomment-7876049582)
- Product requirements: [[FR-002-explore-connected-fantasy-regions]], [[FR-003-secure-expedition-loot]], [[FR-013-adventure-alone-or-cooperatively]], [[FR-014-resume-saved-progression]]
- Quality goals: [[QR-001-conserve-items-and-gold]], [[QR-002-recover-interrupted-transactions]], [[QR-006-support-accessible-multiplayer-performance]]
- Target strategy: [[SOL-001-eldoria-target-architecture]] / [SOL-001](https://github.com/RobWin/eldoria/blob/docs/systems42-integration/docs/SOLUTION-STRATEGY.md#sol-001)

> [!note] Open points
> Review scope and acceptance evidence; no implementation status inferred from backlog.
