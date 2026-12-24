---
name: eldoria-asset-workflow
description: Create, refine, render, validate and hand off Eldoria game-ready Blender assets to Roblox Studio, using headless tools and official Studio MCP.
---
# Eldoria asset workflow
Read root AGENTS.md. Run `mise run doctor`. Use a unique lowercase asset ID and create `assets/specs/<id>.json` with category, description, dimensions and triangle budgets. The sample generator supports only demo-crate; create a dedicated generator for new assets or save an editable .blend with the exact ID under assets/source. Use upstream Blender skills for modeling, UVs, materials, animation and QA. `mise run assets run <script.py> [args]` executes a trusted script with Blender's embedded Python; it has filesystem access. Do not run downloaded scripts without review.

For an existing source run `mise run assets prepare <id>` (export, basic GLB validation, four previews). Inspect actual rendered images, including profile and rear view. If the scene requires a different camera/lighting rig, use the Blender rendering skill. Check detailed technical requirements independently. For a character, apply Roblox-specific rigging and animation requirements; this generic GLB path is primarily a static prop starting point. Read docs/ART-DIRECTION.md, docs/CHARACTER-DESIGN.md or docs/CREATURE-DESIGN.md as applicable.

For Studio handoff: discover official Studio MCP tools, list connected instances, select and verify the test place, retrieve rbx-import-asset via the skill tool, confirm upload and approved folder/scopes. Import/insert asset, verify and capture Studio screenshot, report asset ID and moderation state. Do not upload if permission or approval is missing. Manual local alternative: import GLB/FBX in Studio's 3D Importer. Never equate saving a place with publishing the game. Keep Rojo mappings untouched; preserve Eldoria-original.rbxl and use a disposable Studio place. Record catalog fields from docs/ASSET-PIPELINE.md.

Before handing off a model, check the "Model Definition of Done" in root AGENTS.md (catalogue: docs/MODEL-CATALOG.md, `node tools/model-catalog.mjs`).
