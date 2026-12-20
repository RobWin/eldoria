# Vendored: SurvivorCore

- Upstream: https://github.com/TemujinCalidius/SurvivorCore
- Pin: `a0133473e3ce93fc805c9faf872cb750df1e11f5` (v0.10.0 pre-release)
- License: MIT, Copyright (c) 2026 Samuel Lison (see `LICENSE` in this directory)
- Vendored on: 2026-12-20
- Decision: owner decision 2026-12-20, [ADR 0004](../../docs/adr/0004-survivorcore-evaluation.md); plan in [migration plan](../../docs/evaluation/SURVIVORCORE-MIGRATION-PLAN.md)

## Status: Layer 1, mapped, booted only behind a flag (default OFF)
The repository `default.project.json` maps `src/` as `ReplicatedStorage.SurvivorCore`. `src/client/` and `src/systems/ToolEquip.luau` are glob-ignored, and `assets/` Templates are not mapped. Eldoria requires vendor modules only from `src/server/EldoriaSurvivorCorePort.luau`, and only when `SurvivorCoreConfig.ENABLE_SURVIVORCORE_INVENTORY` is true. It then boots only `systems/Inventory`, never the root `start()`. Nothing was run in Studio.

## Copied (byte-identical, verified with `diff -r`)
`src/` (68 Luau files), `assets/`, `docs/`, `default.project.json`, `LICENSE`, `README.md`, `CHANGELOG.md`.

## Omitted
`demo/`, `site/`, `plugin/`, `.git`, and upstream tooling/config files (CI, rokit, selene, stylua, wally, sourcemap, demo and plugin project files).

## Rule
Upstream files are kept unmodified in this directory. Eldoria adaptations live outside it (adapter layers) or are recorded as patches in [PATCHES.md](PATCHES.md).
Formatting and lint tools exclude this directory so provenance stays byte-identical.
