# Coding agent instructions

## Project context

- Preserve the existing Eldoria game and work incrementally.
- `Eldoria-original.rbxl` is the baseline snapshot. Do not overwrite or delete it.
- The exported scripts in `src/` were copied from Roblox Studio. Keep their Roblox service paths consistent with `default.project.json`.
- Rojo currently manages code only. Studio is authoritative for the world, terrain, and non-exported asset instances. A Rojo build is not a full playable game build.

## Before changing code

1. Read the relevant source files and documentation.
2. Identify whether the change belongs in server code, client presentation, or shared definitions.
3. Keep inventory, damage, loot, persistence, crafting, and progression decisions server-authoritative.
4. Do not add a package unless it solves a concrete need. Review maintenance, license, security, compatibility, and performance first.
5. Avoid silently editing the same scripts in Studio and the filesystem while Rojo is connected.

## Verification

- Format with StyLua and lint with Selene.
- Run `rojo build default.project.json --output builds/code-snapshot.rbxl` and `lune run scripts/validate-source-inventory.luau`.
- For engine-dependent behavior, verify in a disposable local Studio place and record any limitations.
- Never test against production player data and never publish a production place automatically.
- Do not claim the game is fully tested based only on static checks.

## Changes and documentation

- Keep `docs/` aligned with actual source and tool behavior.
- Update the relevant acceptance criteria in GitHub Issues when the backlog is available.
- Keep external asset IDs and license/source metadata in the asset catalog.
- Never add credentials, player data, or `.rbxl.lock` files to Git.

## 3D asset production
- Load the project skill eldoria-asset-workflow and read docs/ASSET-PIPELINE.md and docs/LOCAL-ASSET-STACK.md. Start with `npm run doctor`. Use Blender headless on demand, not a mandatory persistent GUI or MCP session.
- Keep editable Blender sources, reference/license metadata, asset specifications and dedicated generators. Use different asset IDs/worktrees for concurrent agents. Never overwrite another agent's scene or the original Studio snapshot.
- Review actual renders (front, side, rear and three-quarter) against art direction and reference images. Do not claim production quality from primitives or from triangle counts alone.
- Run `npm test` and `npm run assets -- prepare <id>` after edits. The GLB validator is basic; review UVs, normals, topology, textures, rigging, dimensions, origin and collision independently where applicable.
- For Roblox, discover official Studio MCP tools and import skill, verify the disposable test place and obtain explicit approval before uploading. Manual 3D Importer is a fallback. Check scale, pivot, materials, anchoring and collisions. Record asset ID, provenance, moderation and test evidence. Never publish the live game or modify its world automatically.
- Use Blender's bundled Python API; a separate Python environment or Docker is not required by the base workflow. Review and pin optional upstream tools before installation. Do not run untrusted Blender scripts.
- Report source, exports, previews, validation reports and actual verification limits.
