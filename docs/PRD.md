# Product requirements

## Player value

Players choose a fantasy race, explore Greenvale, collect resources and loot, craft and equip useful gear, fight creatures, and retain progression after reconnecting.

## Existing capabilities observed in the Studio snapshot

- Race selection for Elf, Human, Dwarf, and Orc.
- Inventory, gathering, crafting, consumable use, weapon equip, and melee combat.
- Enemy and resource-node behavior, loot chests, pickups, day/night, and weather effects.
- Persistence logic and a modular creature/asset factory.
- Greenvale world folders, POIs, terrain, and a river crossing in the place snapshot.

These are inventory observations, not proof that each flow works correctly. The tests and playtest coverage are incomplete.

## Initial acceptance criteria for the engineering foundation

- Preserve the saved place snapshot and all existing exported scripts.
- Keep every exported script's Roblox service path represented in `default.project.json`.
- Pin the local tools and run the same formatting, lint, build, and inventory checks in CI.
- Keep secrets and local Studio artifacts out of Git.
- Document which content is Studio-managed and what a clean checkout can restore.
- Do not publish unfinished changes or access production player data in tests.

## Deferred product areas

Building, quests, expeditions, progression balance, multiplayer exploit coverage, accessibility, mobile performance, and comprehensive persistence recovery need separate issue-backed requirements and test scenarios.
