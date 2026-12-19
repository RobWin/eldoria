# Architecture

## Current source-of-truth boundary

| Content | Current authority | Repository representation |
| --- | --- | --- |
| Luau scripts | Git + Rojo while connected | `src/` and `default.project.json` |
| World geometry, terrain, Studio-authored models and layout | Roblox Studio place | `Eldoria-original.rbxl` baseline; future Studio versions/snapshots |
| External Roblox assets | Roblox asset service plus asset catalog | IDs and metadata still require audit |
| Toolchain and CI | Git | `rokit.toml`, config files, workflows |

This is a partially managed Rojo workflow, aligned with Roblox's current guidance for teams that want code in Git while continuing to edit levels and art in Studio. The Rojo build validates the mapped code, but it does not reconstruct the complete world.

## Runtime areas

- **ServerScriptService**: inventory, harvesting, crafting, equipment, combat, enemies, race selection, loot, pickups, day/night, and persistence.
- **ReplicatedStorage.Eldoria**: shared item/race definitions and creature factory; remotes currently live in the Studio place snapshot.
- **ServerStorage**: art direction and server-side visual asset access.
- **StarterPlayerScripts**: inventory/crafting UI, race selection, and weather presentation.
- **Workspace**: Greenvale environment and POIs in Studio; not yet managed by Rojo.

## Boundaries and risks

The initial source is a set of existing scripts, not a completed modular rewrite. Remote validation, persistence guarantees, yielding behavior, concurrent requests, and asset ownership need review. Avoid changing these behaviors without focused issues, tests, and playtest evidence.

## Evolution path

1. Establish a clean source-to-place synchronization round trip on a disposable copy.
2. Inventory all instance trees, asset IDs, and external dependencies.
3. Decide per world component whether it stays Studio-managed, becomes a versioned package, or moves into Rojo.
4. Only then consider expanding Rojo to models or terrain. Keep a clean backup and review syncback dry runs; current Rojo Syncback has important binary and terrain limitations.
