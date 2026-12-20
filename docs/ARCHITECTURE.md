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

## Planned economy and platform integration

These are target capabilities, not claims about existing code. See [PRD](PRD.md) and epics [#4](https://github.com/RobWin/eldoria/issues/4)–[#7](https://github.com/RobWin/eldoria/issues/7).

- **Item lifecycle and inventory:** extend current shared definitions and server-owned item operations, with stable instance IDs and explicit rules for durability, use, repair, ownership and secured state.
- **Economy:** integer gold balances, operation IDs and explicit sources/sinks; deterministic conservation tests.
- **Trade and marketplace:** per-profile DataStore updates do not form an atomic multi-profile transaction. Evaluate a durable transaction state machine, reservations, idempotent application and reconciliation before enabling trading. MemoryStore may index listings; MessagingService may notify servers; neither is the durable authority.
- **Purchases:** MarketplaceService and official Roblox catalog/shop flows; durable idempotent receipt fulfillment tied to profile persistence. PolicyService checks where applicable. No unapproved Robux exchange.
- **Telemetry and configuration:** prefer AnalyticsService and evaluate ConfigService/Experiments; validate config versions and rollback. Telemetry failure must not invalidate committed gameplay.
- **Reuse:** inspect official feature packages and current code before adoption. Keep one owner of persistence and avoid overlapping systems. No external infrastructure without an evidenced requirement.

## Requirements and architecture governance (proposal)

Evaluate [Systems42](https://systems42.org/) in [#21](https://github.com/RobWin/eldoria/issues/21), using [Robotelos-Arc](https://github.com/robotelos/robotelos-arc) as a methodological reference. Prefer the in-repository integration in [ADR-0003](adr/0003-systems42.md); compare a separate architecture repo if needed. Keep Vision, PRD and accepted ADRs authoritative initially, with typed wiki pages as a traceable projection and GitHub issues as delivery authority. If adopting the wiki as the canonical source later, explicitly migrate rather than maintain conflicting documents. Use provenance, stable IDs, quality scenarios, requirement-to-test traceability, and upstream method validation. Respect CC BY-SA method attribution and review public documentation and assets before publication. Routine asset and gameplay changes should not require unnecessary architecture artifacts.


See [target solution strategy](SOLUTION-STRATEGY.md), [quality goals](QUALITY-GOALS.md), and [requirements traceability](REQUIREMENTS-TRACEABILITY.md).


## Inventory and equipment architecture (target)

Extend existing ItemData, inventory mutations and profile persistence rather than building a parallel inventory. Item definitions and instance/location contracts, pure grid algorithms, atomic server mutation and typed equipment slots are canonical. Tool/Accessory instances and client UI are derived representations. Hotbar and loadout entries reference existing items. See [inventory design](INVENTORY-DESIGN.md) and [SOL-007–009](SOLUTION-STRATEGY.md#sol-007).


## Reuse-first architecture and quality gates (target)

Prefer native services, then a coherent proven gameplay slice, then focused libraries, then only missing domain logic. The first candidate is SurvivorCore v0.10.0 (isolated pinned demo, not production-mapped). ProfileStore and Lyra are mutually exclusive persistence candidates; evaluate transaction safety before trade. Keep single authority for inventory, profiles, combat outcomes and state replication. Use reviewed adapters around replacement boundaries, not a second framework runtime. See the [complete FR-001–025 reuse matrix](REUSE-STRATEGY.md) and [SOL-010](SOLUTION-STRATEGY.md#sol-010).

CI now runs actual catalog regression tests in Lune and builds a separate native TestService place. Static checking of legacy Studio-dependent code and full native/multiplayer execution remain work under #39; only executed evidence may mark requirements verified. Preserve the existing Studio-owned world. No test scripts or candidate sources map into production.
