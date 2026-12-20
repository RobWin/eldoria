---
id: "QR-011"
type: "quality-requirement"
title: "Keep equipment visuals and actions consistent"
status: "draft"
created: "2026-12-20"
updated: "2026-12-20"
sources: ["[[SRC-003-inventory-equipment-and-loadout-concept]]"]
related: ["[[FR-125-modular-equipment-combat-loadouts-and-spellbook]]","[[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]]","[[FR-132-render-equipped-gear-on-all-playable-races]]","[[FR-133-implement-quick-access-hotbar-and-active-weapon-selection]]","[[FR-134-implement-learned-spellbook-and-bounded-spell-loadouts]]","[[FR-137-add-character-preview-item-tooltips-and-gear-comparison]]"]
tags: ["quality-requirement"]
dimensions: ["reliable","usable"]
priority: "must"
testable: true
---

# Keep equipment visuals and actions consistent

**Scenario (Q42 quality scenario).**

- **Source.** Player changes gear, respawns or activates quick slot
- **Stimulus.** Equip, unequip, swap, respawn or cast
- **Environment.** All four playable races and two-client Studio test
- **Response.** Render only authoritative equipment, enforce hand/slot rules and invalidate stale references
- **Measure.** All required armor/weapon/backpack examples match state across four races; zero duplicate visuals and invalid actions; screenshot matrix reviewed

**Applies to.** [[FR-125-modular-equipment-combat-loadouts-and-spellbook]], [[FR-131-implement-equipment-slots-and-atomic-weapon-and-armor-swaps]], [[FR-132-render-equipped-gear-on-all-playable-races]], [[FR-133-implement-quick-access-hotbar-and-active-weapon-selection]], [[FR-134-implement-learned-spellbook-and-bounded-spell-loadouts]], [[FR-137-add-character-preview-item-tooltips-and-gear-comparison]]
