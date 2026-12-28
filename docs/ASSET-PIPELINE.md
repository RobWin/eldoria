# Asset pipeline

## Current source of truth

Studio world content and embedded model instances are preserved in `Eldoria-original.rbxl`. Some referenced assets may be hosted on Roblox and are not represented as editable source files. No completeness or licensing claim is made until the asset audit is done.

## Catalog fields

For each production asset, record a stable project key, category, Roblox asset ID or repository path, creator/source, license/permission, import date, owner account/group, intended use, rig/texture dependencies, performance budget, and approval status.

## Workflow

Preserve original source files where available. Review every imported model and its descendants for scripts, external references, scale, anchoring, collisions, texture resolution, and desktop (PC) rendering cost. Eldoria targets PC players and favours detail over phone budgets (owner decision 2026-12-20). Keep reusable templates separate from gameplay stats. Do not upload or republish assets until ownership, license, and required permissions have been verified.

Post-save step for every `.blend`: run `mise exec -- node tools/scrub-blend-paths.mjs FILE` to remove personal absolute paths (user folders, including stale bytes behind a NUL) by an in-place byte patch; it refuses and reports quoted or mid-string paths, and `tests/blend-paths.test.mjs` fails on any detected path, in tracked `.blend` files and in tracked text files (docs, configs, scripts; use `%USERPROFILE%`, repo-relative paths or placeholders such as `<name>` there).

## Storage policy

Use ordinary Git for the current small `.rbxl` snapshot and text/config sources. Add Git LFS only when large, source-owned binaries make normal Git history unwieldy; keep Roblox asset IDs documented either way. Never commit generated Studio lock files, player data, or secrets.

## Local agent-assisted production

See [Local Asset Stack](LOCAL-ASSET-STACK.md) for installation, commands, upstream Blender skills, Roblox Studio MCP integration and the acceptance checklist. Editable sources and asset briefs are tracked separately from generated exports, previews and reports. The headless workflow is an authoring tool, not a replacement for Studio's world or Rojo's code management. Only an authorized test-place import can verify actual engine compatibility.


## Source-backed inventory

See [MODEL-INVENTORY.md](MODEL-INVENTORY.md) for verified source definitions, model templates, visual maturity and unverified Studio assets. Do not equate procedural variants, item definitions or design entries with approved mesh files.

## Environment slice (candidates)

See [ENVIRONMENT-SLICE-CATALOG.md](ENVIRONMENT-SLICE-CATALOG.md): 46 first-party prototype models (35 environment, 8 weapons, 3 items) with the editable source in `assets/source/eldoria-environment-library.blend`. They are candidates only; Studio import is unverified and nothing is uploaded.

## Generators

`tools/gen/` holds Blender-headless generators that rebuild kit assets from code (Blender's bundled Python only).

- `tools/gen/common.py` is the shared, frozen helper API (palettes per world, `_Neon` materials, bevelled builders, `begin_asset`/`finish_asset`, `check_asset` QA, four-view Workbench previews, FBX export (`export_fbx`) with the settings of `tools/export-roblox-fbx.py`, run in the current scene with a per-file check that the FBX holds at least one Geometry entry per mesh object (it raises otherwise), and `main`, which never overwrites an existing .blend). Its docstring lists the API; extend in your own generator instead of changing it.
- `tools/gen/upgrade_existing.py` writes `assets/source/eldoria-environment-library-v2.blend`: 25 owned assets rebuilt, the other 21 appended from the v1 file with modifiers and transforms baked (shape unchanged). Inherited v1 defects are explicit QA waivers in `assets/specs/environment-library-v2.json`.
- Run a generator (delete or rename the old output first; previews go to the ignored `assets/previews/`):
  `blender --background --factory-startup --disable-autoexec --python tools/gen/upgrade_existing.py -- assets/source --previews assets/previews/environment-library-v2`
- `npm run assets -- prepare <id>` handles one asset per .blend and cannot process multi-asset kit files. Check a kit with
  `blender --background --factory-startup --disable-autoexec assets/source/eldoria-environment-library-v2.blend --python tools/gen/validate_kit.py -- assets/specs/environment-library-v2.json` (exit code 1 on failure).
- Export FBX for Studio with `tools/export-roblox-fbx.py -- <out-dir> [<library-collection>] [<root-prefixes>]`.
- Passing QA and previews are not production approval: Studio import, collision, pivots and the art review against the concept boards are still manual.

## Ashlands kit (candidate)

See [ASHLANDS-KIT.md](ASHLANDS-KIT.md): two landmarks (war gate, obsidian forge spire) twelve scatter assets (first slice plus orc dwelling pieces, lava bank and volcano rim) and the volcano cone landmark, same conventions as the Greenvale slice, generator `tools/gen/ashlands_kit.py`.

## Greenvale hero slice (candidates)

See [GREENVALE-HERO-KIT.md](GREENVALE-HERO-KIT.md): three landmarks (Willowmill, Kingsbridge, Sunken Abbey), seventeen scatter assets and two abbey add-ons, each one `.blend` per id at stud scale (1 unit = 1 stud) with modules and collision proxies (LODs for the scatter assets). Candidates only; see `assets/catalog/models/` for which ids were uploaded.

Vegetation kit (`env-veg-*`): [VEGETATION-KIT.md](VEGETATION-KIT.md).

Elf realm landscape kit (`env-elfland-*`, giant trees, platforms, bridges, stairs, roots, glow plants, ground tiles, chunky toy style): [ELFLAND-KIT.md](ELFLAND-KIT.md).

Texturing: one shared trim-sheet set per realm, convention and measured costs in [TRIM-SHEET-CONVENTION.md](TRIM-SHEET-CONVENTION.md); Studio import test procedure in [GREENVALE-STUDIO-IMPORT-TEST.md](GREENVALE-STUDIO-IMPORT-TEST.md) (first run recorded 2026-12-21; partly executed, see the file; Ashlands checklist in [ASHLANDS-STUDIO-IMPORT-TEST.md](ASHLANDS-STUDIO-IMPORT-TEST.md), not executed).
