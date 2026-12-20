# Eldoria local asset stack

Windows-first; Blender CLI also works on macOS/Linux where Blender is installed. Roblox Studio requires a supported desktop OS. No Docker, database, separate Python installation or persistent Blender service is required. Node.js 22+ orchestrates the native Blender runtime via a small dependency-free CLI; the sample uses Blender's bundled Python API.

## Install locally with mise (recommended)

Install mise once (version 2026.12.14 or newer). On Windows:

```powershell
winget install --id jdx.mise --exact
```

Open a new terminal, navigate to the repository, review mise.toml and the referenced upstream tools/skills, then:

```powershell
mise trust
mise run setup
mise run test:assets
mise run assets build demo-crate
```

The setup task installs Node.js (including npm/npx), Blender 5.2.5 LTS, Python 3.13 (for existing Systems42/upstream tools), and Rokit 1.2.0; Rokit installs Rojo, StyLua, Selene, luau-lsp, Lune and pesde from rokit.toml. Approve Rokit's tool trust prompts after reviewing the sources. The pinned upstream Blender skills are fetched by mise and synced to both Claude Code and Codex project skill directories; existing Eldoria-specific skills are preserved. Restart the coding agent. Do not execute third-party scripts without review; the upstream MIT license is recorded, not a complete security audit.

No global Node/npm/Python or separate Blender GUI installer is necessary. A managed Blender executable is preferred via PATH over desktop installations; set BLENDER to an explicit executable only if needed. The first download is large. Windows x64/arm64, Linux x64 and macOS arm64 are supported by the upstream Blender aqua recipe; this PR tests Windows x64 and Linux x64. No macOS Intel guarantee. Studio itself is a separately installed, auto-updating desktop application.

If Studio is not already installed on Windows, explicitly run:

```powershell
mise run setup:studio
```

This invokes WinGet; review and accept any installer agreements yourself. Studio sign-in, MCP Quick Connect, experience selection and asset-upload permission remain explicit steps. On macOS use the official Studio installer. Linux can run Blender/CLI but not native Studio.

Use `mise run assets prepare ID` to update an existing scene without overwriting it, and `mise run assets open ID` for the GUI. `mise run test:blender` performs a clean smoke test in an isolated temporary directory. Agents should use `mise run ...` or `mise exec -- COMMAND` even in noninteractive shells. Existing manual npm commands remain compatible inside the mise environment. Never install a second global copy just to fix PATH.

The existing project-specific skills are tracked; upstream skills are downloaded from the exact commit declared in mise.toml. The Python version is a minor-line constraint until a real mise.lock is generated and reviewed; all other base tool versions and the skill source are pinned. Run `mise lock` on a supported machine and review its resolved versions/checksums before committing it. See https://mise.jdx.dev/agents.html and https://mise.jdx.dev/dev-tools/packslip-resources.html for skill support.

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

The starter ZIP's five GLB validator unit tests ran successfully in the authoring environment. The mise-backed CI smoke job now exercises real Blender generation/export/render on Windows and Linux; check its actual run result before claiming success. Studio import and local agent discovery remain manual acceptance tests. The demo is a technical fixture, not production art. GLB validation is basic: no full glTF schema, texture dimensions, mesh topology, rig, collision, or Studio-specific validation. Add category-specific requirements before production use. Avoid concurrent writes to the same asset ID.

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
