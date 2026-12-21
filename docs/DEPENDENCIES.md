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

## Adopted source and isolated upstream comparison

SurvivorCore v0.10.0-derived MIT code is maintained as Eldoria source under ADR-0017 in src/shared/SurvivorCore. Provenance commit a0133473e3ce93fc805c9faf872cb750df1e11f5; retain full MIT notice and copyright (LICENSES/SurvivorCore-MIT.txt, init header, THIRD-PARTY-NOTICES.md). This is copied source, not a pesde runtime package. Selected Inventory, Mobs, Combat, Crafting, Harvesting, Progression, Achievements, Quests, SurvivalStats and Movement are used through EldoriaSurvivorCorePort. Upstream root boot, client UI, ToolEquip and lethal consequences are excluded/not started. The tree is compile-checked but excluded from full format/lint until migration S3; address in #39/#40. The separate pinned upstream CI demo remains a comparison artifact. Persistence writes OFF; no production readiness. See [review](evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md).

ProfileStore v1.0.3 (MadStudioRoblox/ProfileStore commit 45c9847cbcf1fc260369c50eb335aba7c35aecdd, Apache-2.0, no NOTICE file, reviewed 2026-12-21) is adopted as modified Eldoria code in src/server/ProfileStore.luau under ADR-0019 (no longer equal to upstream; modification notice in the file) and is not wired: nothing requires it. Requiring it does nothing; the upstream import-time work (Studio write to a `____PS` DataStore, Heartbeat connection, BindToClose) now runs only in `ProfileStore.Start()`, and `ProfileStore.New` fails before `Start()`. It is excluded from stylua/selene; guards allow only that exact path to contain write calls. Licence: LICENSES/ProfileStore-Apache-2.0.txt, THIRD-PARTY-NOTICES.md. It is not a pesde package.

## Target candidates (not installed)

| Capability | Candidate(s) | Gate |
| --- | --- | --- |
| Profile persistence | ProfileStore (selected, adopted and modified in src/server/ProfileStore.luau with an explicit Start lifecycle, unwired, ADR-0019); Lyra not selected | #12 fault-matrix evidence before wiring |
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
