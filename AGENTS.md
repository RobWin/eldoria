# Coding agent instructions

## Project context

- Preserve the existing Eldoria game and work incrementally.
- `Eldoria-original.rbxl` is the baseline snapshot. Do not overwrite or delete it.
- The exported scripts in `src/` were copied from Roblox Studio. Keep their Roblox service paths consistent with `default.project.json`.
- Rojo currently manages code only. Studio is authoritative for the world, terrain, and non-exported asset instances. A Rojo build is not a full playable game build.

## Local toolchain

- Use mise.toml as the project entry point. After reviewing the configuration, run `mise trust` and `mise run setup` once; Rokit remains the version owner for Roblox CLI tools. Use `mise exec -- COMMAND` or `mise run TASK` in non-interactive agent shells, not global npm/Python/Blender installs.
- `mise run assets ...`, `mise run test:assets`, and `mise run test:blender` share the pinned Blender/Node environment. Do not modify global agent configuration or install Studio without explicit approval; use the explicit `mise run setup:studio` task if requested.
- mise syncs pinned upstream Blender skills to both agent skill directories. Preserve project skills and Systems42-managed files, and review upstream scripts before execution.

## Before changing code

1. Read the relevant source files and documentation.
2. Identify whether the change belongs in server code, client presentation, or shared definitions.
3. Keep inventory, damage, loot, persistence, crafting, and progression decisions server-authoritative.
4. Before implementing, read docs/REUSE-STRATEGY.md and the issue reuse gate. Prefer native capabilities and proven existing components. Coordinate #18/#40 and #12; do not add overlapping framework/state owners. Pin and lock only reviewed dependencies, with test evidence.
5. Avoid silently editing the same scripts in Studio and the filesystem while Rojo is connected.

## Verification

- Run `stylua --check src tests scripts`, `selene src tests/shared tests/engine`, `lune run scripts/compile-source.luau`, `luau-lsp analyze --platform=standard tests/shared` and `lune run tests/run.luau`. Extend tests with each behavior change.
- Run `rojo build default.project.json --output builds/code-snapshot.rbxl` and `lune run scripts/validate-source-inventory.luau`.
- Build `rojo build tests.project.json --output builds/engine-tests.rbxl` and run the native tests in a disposable Studio place for relevant changes; record limitations. Never claim an artifact build is execution. Read docs/TEST-STRATEGY.md.
- Never test against production player data and never publish a production place automatically.
- Do not claim the game is fully tested based only on static checks.

## Changes and documentation

- Keep `docs/` aligned with actual source and tool behavior.
- Update the relevant acceptance criteria in GitHub Issues when the backlog is available.
- Keep external asset IDs and license/source metadata in the asset catalog.
- Never add credentials, player data, or `.rbxl.lock` files to Git.

## Requirements and delivery

- Read docs/REQUIREMENTS-TRACEABILITY.md, docs/SOLUTION-STRATEGY.md and docs/QUALITY-GOALS.md before implementing an issue.
- Locate the existing implementation-plan comment; check off only verified tasks, record commit/test evidence and next action there; do not duplicate plans.
- Run `python scripts/setup-systems42.py` before using Systems42 skills. Follow docs/SYSTEMS42.md.

<!-- sys42:begin (managed by Systems42; do not edit inside) -->
This repository holds a Systems42 specification wiki in `sys42/`. Before you
work on it, read `sys42/method/AGENTS.md`, the schema, and follow it. The
`sys42-` skills in `.agents/skills/` run its loops.
Never write a file into `sys42/spec/inbox/` before the human has approved its
text (Recover reports are exempt).
<!-- sys42:end -->

## 3D asset production
- Load the project skill eldoria-asset-workflow and read docs/ASSET-PIPELINE.md and docs/LOCAL-ASSET-STACK.md. Start with `mise run doctor`. Use Blender headless on demand, not a mandatory persistent GUI or MCP session.
- Keep editable Blender sources, reference/license metadata, asset specifications and dedicated generators. Use different asset IDs/worktrees for concurrent agents. Never overwrite another agent's scene or the original Studio snapshot.
- Review actual renders (front, side, rear and three-quarter) against art direction and reference images. Do not claim production quality from primitives or from triangle counts alone.
- Run `mise run test:assets` and `mise run assets prepare <id>` after edits. The GLB validator is basic; review UVs, normals, topology, textures, rigging, dimensions, origin and collision independently where applicable.
- For Roblox, discover official Studio MCP tools and import skill, verify the disposable test place and obtain explicit approval before uploading. Manual 3D Importer is a fallback. Check scale, pivot, materials, anchoring and collisions. Record asset ID, provenance, moderation and test evidence. Never publish the live game or modify its world automatically.
- Use Blender's bundled Python API; a separate Python environment or Docker is not required by the base workflow. Review and pin optional upstream tools before installation. Do not run untrusted Blender scripts.
- Report source, exports, previews, validation reports and actual verification limits.
