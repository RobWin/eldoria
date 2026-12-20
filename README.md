# Eldoria

**Public source, proprietary game.** Eldoria is source-available under the [Eldoria Source-Available License 1.0](LICENSE), not open source. Private noncommercial study, local testing and contributions are permitted. Unauthorized redistribution, derivative game publication and commercial exploitation are not permitted. Third-party rights and GitHub platform terms remain unaffected.

Eldoria is a multiplayer fantasy survival RPG with exploration, races, combat, gathering, crafting, loot, and persistent progression. This repository brings the existing Roblox Studio experience under version control without replacing the current world or gameplay.

## Current project state

- `Eldoria-original.rbxl` is the untouched Studio snapshot saved before migration.
- `src/` contains the 15 existing Luau scripts exported from the open Studio place.
- Rojo manages code in a partially managed workflow. Studio remains authoritative for the world, terrain, and unexported model assets.
- `default.project.json` maps the exported source into Roblox services. Its build is a code snapshot, not a complete playable world.
- Asset IDs, licenses, and ownership have not yet been audited. The saved place remains necessary to restore the complete current experience.

## Windows setup

Install mise once and reopen the terminal:

```powershell
winget install --id jdx.mise --exact
```

Review the project configuration, then in this repository:

```powershell
mise trust
mise run setup
# Use mise exec for tools in non-interactive shells (or activate mise).
mise exec -- rojo --version
mise exec -- rojo plugin install
mise exec -- stylua --check src
mise exec -- selene src
mise exec -- rojo build default.project.json --output builds/code-snapshot.rbxl
mise exec -- lune run scripts/validate-source-inventory.luau
```

To restore the current world, open `Eldoria-original.rbxl` in Roblox Studio. Connect Rojo only after reviewing the project mappings and enabling the Studio plugin. Keep Studio changes and repository changes coordinated; never apply an old place snapshot over newer source changes.

## Development workflow

1. Use Git branches and pull requests for code changes.
2. Edit Rojo-managed code in `src/`; do not hand-edit those scripts in Studio while Rojo is connected.
3. Use Studio for world, terrain, and art changes. Save a new snapshot under ignored `snapshots/` before any controlled Syncback/import step.
4. Review the Syncback dry run and every resulting Git change before applying it.
5. Run the relevant local checks and a Studio playtest before merging.
6. Never publish to a live Roblox experience from CI.

## Commands

| Command | Purpose |
| --- | --- |
| `rokit install` | Install the pinned toolchain |
| `stylua src tests scripts` | Format Luau source and tests |
| `selene src tests/shared tests/engine` | Lint Luau source and engine tests |
| `rojo build default.project.json --output builds/code-snapshot.rbxl` | Build the mapped code snapshot |
| `rojo serve default.project.json` | Serve mapped source to Studio |
| `lune run scripts/validate-source-inventory.luau` | Check required exported files |

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for workflow limits and [docs/TEST-STRATEGY.md](docs/TEST-STRATEGY.md) for verification scope.


## Automated verification and reuse

After `rokit install`, run `lune run tests/run.luau` and `luau-lsp analyze --platform=standard tests/shared`. Build the isolated native test place with `rojo build tests.project.json --output builds/engine-tests.rbxl` (create `builds/` first) and open it in a disposable Studio playtest. CI builds the pinned SurvivorCore demo separately; it is not part of the production game. See [test strategy](docs/TEST-STRATEGY.md), [reuse strategy](docs/REUSE-STRATEGY.md), and [Systems42](docs/SYSTEMS42.md).

## Local 3D asset development

Coding agents can start Blender headlessly, generate or edit an asset, export GLB and render review images without leaving Blender open. After the mise setup above, run:

```powershell
mise run doctor
mise run test:assets
mise run assets build demo-crate
```

See [docs/LOCAL-ASSET-STACK.md](docs/LOCAL-ASSET-STACK.md) for Blender and Roblox Studio setup, optional upstream agent skills, and the test-place handoff. This does not change the Rojo code mapping or the baseline Studio world.
