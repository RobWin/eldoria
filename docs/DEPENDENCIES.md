# External dependency inventory

Audit baseline: [d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51). Separate current runtime services, actual build dependencies, optional tools and candidates. No package is adopted by documenting it.

## Runtime (current)

| Dependency | Use | Evidence |
| --- | --- | --- |
| Roblox engine | Client/server, Humanoid, physics, replication, world and UI | All Luau source; platform managed |
| DataStoreService | Player profile storage | EldoriaPersistence; EldoriaPlayerData_v1 |
| Roblox asset/avatar service | Studio template IDs and FireImp particle texture | AssetLibrary, RaceSystem, CreatureFactory; actual asset rights unverified |
| Luau third-party packages | **None declared** | pesde.toml empty [dependencies]; no tracked pesde.lock |
| External custom backend | None evidenced | No external HTTP or database integration in inspected source |

## Build and development dependencies

| Tool | Pin / requirement | Responsibility |
| --- | --- | --- |
| Rokit | 1.2.0 in CI | Tool installer |
| Rojo | 7.8.1 | Mapped code and test-place build |
| StyLua | 2.7.0 | Formatting |
| Selene | 0.32.0 | Lint |
| Luau LSP | 1.70.1 | Portable type analysis |
| Lune | 0.11.2 | Compile and deterministic source tests |
| pesde | 0.7.4+registry.0.2.3 | Package manager; pesde and Wally indices configured |
| Node.js | 22+ local, 22 CI | Asset CLI and GLB unit tests; zero npm packages declared |
| Blender | 5.x-compatible starter; installed version not verified | Local model authoring/export with bundled Python |
| Roblox Studio | Platform-managed | Studio-owned world, native test/import; local connection not verified |
| Systems42 | 1a4c968195a3f27a22c06dd4c98aee3926ea5b98 | Schema/method |
| Systems42 dashboard | 018ba68a77ca1e8932b60aa34a1b1ce798002839 | Static export and search |
| Python | 3.12+ setup; 3.12 CI | Documentation tools, not game runtime |
| GitHub Actions / Pages | Workflow-defined actions and runner | CI, artifacts, deployment and HTTP verification |

Source manifests: [rokit.toml](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/rokit.toml), [pesde.toml](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/pesde.toml), [package.json](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/package.json), [.github/workflows/ci.yml](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/.github/workflows/ci.yml), [.github/workflows/asset-tests.yml](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/.github/workflows/asset-tests.yml), [.github/workflows/systems42-pages.yml](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/.github/workflows/systems42-pages.yml), [scripts/setup-systems42.py](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/scripts/setup-systems42.py). The repository's asset CLI has no npm dependency list. Workflow actions include checkout, setup-rokit, setup-node, setup-python, upload-artifact, upload-pages-artifact, deploy-pages; some are SHA pinned and others tag pinned at this baseline. See actual workflows for exact pins.

### Documentation-only Python dependencies

The pinned dashboard requirements file declares Flask 3.1.3, PyYAML 6.0.3, Markdown 3.11.2, nh3 0.3.7, gunicorn 26.2.0, tzdata 2025.2, segno 1.6.6; transitive pins Werkzeug 3.1.9, Jinja2 3.1.6, MarkupSafe 3.0.4, itsdangerous 2.2.0, click 8.5.1, blinker 1.9.0. [Upstream pinned manifest](https://github.com/systems42-org/systems42-dashboard/blob/018ba68a77ca1e8932b60aa34a1b1ce798002839/dashboard/requirements.txt). These are not game packages.

## Isolated evaluation (not production)

**Adopted (owner decision 2026-12-20, ADR 0005):** SurvivorCore is Eldoria code in `src/shared/SurvivorCore` (upstream pin a0133473e3ce93fc805c9faf872cb750df1e11f5, MIT, Copyright (c) 2026 Samuel Lison; notice kept in the `init.luau` header, `LICENSES/SurvivorCore-MIT.txt` and `THIRD-PARTY-NOTICES.md`). Since Layer 1 only `src/shared/SurvivorCore` is mapped (ReplicatedStorage.SurvivorCore) and only its Inventory, Mobs and Combat systems are booted by `EldoriaSurvivorCorePort`, permanently (the feature flags were removed 2026-12-20; revert only via git; saves are OFF and the build is not releasable before persistence v2, #12; the flag removal has not run in Studio); it is excluded from stylua/selene and only compile-checked. It may be changed and improved freely (Layer 6 changed `systems/Movement.luau`); upstream updates are no longer merged mechanically. Plan: [migration plan](evaluation/SURVIVORCORE-MIGRATION-PLAN.md). The text below predates this decision where it says no copied code.

SurvivorCore v0.10.0 pre-release at a0133473e3ce93fc805c9faf872cb750df1e11f5: separate CI demo build only. [Workflow](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/.github/workflows/reuse-poc.yml), [#40](https://github.com/RobWin/eldoria/issues/40). No source mapping into Eldoria and **no runtime dependency**: the pin is evaluated from an ignored `.evaluation/SurvivorCore` checkout. Evidence status: license (MIT) and combat-slice source reviewed; no SurvivorCore code executed; Studio playtest pending. See [evaluation](evaluation/SURVIVORCORE-COMBAT-SLICE.md) and [ADR 0004](adr/0004-survivorcore-evaluation.md) (Accepted, owner decision 2026-12-20, static review only: superseded by the full-migration decision above; T02 Studio playtest and T04 adapter spike NOT executed). Eldoria-owned pure modules without SurvivorCore code: `QuickSelect.luau`, `CooldownGate.luau`, `InventorySchema.luau`, `GridInventory.luau`.

## Target candidates (not installed)

| Capability | Candidate(s) | Gate |
| --- | --- | --- |
| Profile persistence | ProfileStore OR Lyra | #12 compare failure/recovery and choose one |
| Grid inventory / hotbar | GridPack reference, InventoryMaker, Stoway, SurvivorCore | #24, #28, #40; one authority |
| UI | React Luau OR Fusion | #26, #36; choose one |
| Melee / projectiles | ShapecastHitbox, FastCast2 | #9, #34, #40; fill verified gaps only |
| NPC AI | SimplePath, Roblox NPC Kit, SurvivorCore | #40; native pathfinding first |
| Placement | PlacementService / LibreGrid | #2; geometry only |
| Utilities / replication | RbxUtil / Replica | #18; proven need |
| Official feature packages | Missions, Core, Bundles etc. | #18 |
| Optional authoring | Blender skills, cli_blender, Baku, Meshy/Tripo; Roblox Studio MCP | Reviewed local setup and explicit upload approval, not required |
| Target native managed APIs | MarketplaceService, PolicyService, MemoryStoreService, MessagingService, AnalyticsService, configuration/experiments | #5–#7; verify eligibility/availability |

See [reuse strategy](REUSE-STRATEGY.md) for links and decision criteria. No production dependency is approved until license/version/lockfile, source mapping and actual integration tests support it.
