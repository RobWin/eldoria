# Eldoria local asset stack

Windows-first; Blender CLI also works on macOS/Linux where Blender is installed. Roblox Studio requires a supported desktop OS. No Docker, database, separate Python installation or persistent Blender service is required. Node.js 22+ orchestrates the native Blender runtime via a small dependency-free CLI; the sample uses Blender's bundled Python API.

## Install locally

1. Install a supported Blender LTS release from https://www.blender.org/download/ (the starter targets the Blender 5.x API; verify the installed release), Node.js 22+ from https://nodejs.org/, and Roblox Studio. Use the existing Rokit/Rojo setup in the root README for Luau. No npm dependencies need installation.
2. Run `npm run doctor`. Blender is resolved from BLENDER, standard Windows/macOS locations, or PATH. PowerShell override: `$env:BLENDER = 'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe'` (replace with actual installed path). Optional uv/Rojo are reported but not required.
3. Run `npm test`. Then `npm run assets -- build demo-crate` creates a basic medieval crate .blend, .glb, JSON report and four PNG views. If the source already exists, use `npm run assets -- prepare demo-crate`. `npm run assets -- open demo-crate` opens the source in the GUI for inspection. Blender otherwise starts headlessly for each operation and exits afterwards.
4. Install upstream skills only after reviewing the repositories, licenses, and versions. Run from the project root, choose project scope and select Codex/Claude as applicable, then restart the agent:

```powershell
npx skills add EL4CTEO/blender-skills
```

The upstream skill set covers modeling, sculpting, retopology/UV, rigging, PBR, animation, QA and exports. Its optional headless runner requires system Python; the base stack does not. Alternatively use its documented marketplace integration where supported. Optional independent QA: `npx skills add kajisho5/blender-skill`. Avoid overlapping skills, review scripts and pin reviewed revisions before team-wide or CI adoption. Third-party skills are not vendored or automatically installed.

## Roblox integration

- Start Roblox Studio, enable its built-in MCP server under Assistant settings and follow official Quick connect instructions for your coding agent. Open a disposable development place; list and verify the connected Studio instance using the available MCP tools. MCP launcher detection by doctor is not a connection test.
- For a permitted **test experience**, grant only required asset permissions and approve the project's assets/export folder. Discover the official rbx-import-asset skill and review its instructions. Confirm before uploading. Upload is persistent, moderation applies. The agent can insert and inspect the resulting asset and capture Studio screenshots. Do not assume the tool has permission.
- Manual fallback: Studio 3D Importer, selecting the GLB. This starter never invokes Studio or uploads assets automatically.
- Rojo continues managing Luau sources, not mesh import. Never overwrite Eldoria-original.rbxl. Save test-place snapshots in the ignored snapshots/ directory. Record asset IDs and license/provenance as described in ASSET-PIPELINE.md.
- Future unattended CI uses Blender CLI for generation/QA and a separately approved Roblox Open Cloud publishing flow with narrowly scoped credentials. No automatic upload or live publishing is part of this PR.

## Optional warm Blender CLI

https://github.com/tobrun/cli_blender (review its version and installation instructions; optional Python/uv). Use its agent skill, start a session, inspect/save/checkpoint and stop it. Do not share sessions across unrelated concurrent workers. https://github.com/anomalyco/baku is another candidate for JavaScript-oriented modeling; evaluate against real Eldoria assets before adopting. Neither is required or invoked by this starter.

## Commands and outputs

| Command | Purpose |
| --- | --- |
| npm run doctor | Locate installed tools |
| npm test | Basic GLB unit tests |
| npm run assets -- build demo-crate | Generate, export, validate and render the demo |
| npm run assets -- prepare ID | Export, validate and render an existing source without rewriting it |
| npm run assets -- render ID | Four CPU-rendered PNG previews |
| npm run assets -- export ID | Export GLB |
| npm run assets -- validate ID | Check basic GLB structure and triangle budget |
| npm run assets -- open ID | Open editable source in Blender GUI |
| npm run assets -- run SCRIPT [ARGS] | Execute a reviewed Blender-native Python script |

- assets/specs: JSON asset briefs and budgets; assets/source: editable Blender files.
- assets/export, assets/previews, assets/reports: generated outputs ignored by Git; assets/references: concept art and license records.
- tools/assets.mjs: CLI; tools/blender_asset.py: fixture generation, render, GLB export; tools/glb.mjs: basic QA.
- AGENTS.md, CLAUDE.md, .agents/skills, .claude/skills: project instructions; keep the two skill copies in sync.
- Store large source-owned binaries according to ASSET-PIPELINE.md; do not commit secrets, third-party content without permission, or generated output.

## Example agent task

Read AGENTS.md and the Eldoria asset workflow skill. Run doctor and build demo-crate. Inspect the four images. Create a separate specification and dedicated generator for a detailed medieval supply chest. Preserve the demo source. Produce editable source, GLB, four views and validation report. Verify the Studio target and request approval before uploading. Use the official import skill to check scale, materials and collision in the development place.

## Verification and limits

The starter ZIP's five GLB validator unit tests ran successfully in the authoring environment. Blender, Roblox Studio and upstream skills were not available there. Real modeling/render/export, Windows execution and Studio import are not yet verified. The demo is a technical fixture, not production art. GLB validation is basic: no full glTF schema, texture dimensions, mesh topology, rig, collision, or Studio-specific validation. Add category-specific requirements before production use. Avoid concurrent writes to the same asset ID.

### Local acceptance checklist

- [ ] Windows: doctor resolves Blender, Node and existing Roblox tools.
- [ ] Unit tests pass from the repository root.
- [ ] Build demo-crate in a clean worktree; verify .blend, .glb, report and four PNG files.
- [ ] Inspect each preview and confirm the triangle budget.
- [ ] Re-run build and verify it refuses to overwrite an existing editable source; run prepare and confirm source remains unchanged.
- [ ] Review/install upstream skills and confirm both coding agents discover the project skill.
- [ ] Connect Studio MCP, verify the target and import into a disposable place (approval required for upload). Verify scale, orientation, materials, pivot and collision; capture screenshot and record asset ID/moderation if applicable.
- [ ] Confirm no live publishing and no changes to Eldoria-original.rbxl, src or Rojo mappings.

## Upstream references

- https://github.com/EL4CTEO/blender-skills
- https://github.com/WojciechJelen/roblox-dev-kit (reference; verify Windows compatibility)
- https://github.com/Roblox/roblox-studio-agent-plugin
- https://create.roblox.com/docs/studio/mcp
- https://create.roblox.com/docs/studio/mcp-open-cloud
- https://github.com/kajisho5/blender-skill
- https://github.com/tobrun/cli_blender
- https://github.com/anomalyco/baku
