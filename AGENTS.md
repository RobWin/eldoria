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

## Game architecture guardrails (mandatory for new or changed code)

Read docs/GAME-ARCHITECTURE-PATTERNS.md and the relevant ADRs (0004–0015) before designing or changing gameplay. Treat the current source as a legacy baseline; migrate in small tested slices, not a wholesale rewrite.

- Use a modular game monolith; explicit server/client composition roots and lifecycle, no import side effects or require cycles. Keep pure gameplay rules independent of Roblox Instances and transport when practical. Prefer capability modules, explicit dependency injection and composition over class hierarchies. Do not create empty packages just to match the target folder tree.
- Server owns every durable or competitive outcome. Clients send intent only; validate type/bounds/finite values, permissions, ownership, range, cooldown, rate limits and stale revisions as applicable. Never trust client damage, price, quantity, or hit results; validate network-owned physics. Plan critical multi-item mutations before committing; use scoped idempotency and durable recovery for critical operations. No duplicate state or grant on reject.
- Use data-driven validated content, stable definition IDs and distinct runtime/owned item identities; no visual Instance as durable identity. Keep private rule data server-side. Prefer existing catalogs and reviewed prefabs; separate visual fitting from gameplay.
- Use engine scheduling, event-driven discrete operations and bounded simulation work. No persistence/network waits in frame callbacks, no unbounded polling, no uncancelled tasks or connections; explicitly clean up on despawn, respawn and disconnect. Use FSMs for simple NPC/run lifecycle; profile before ECS/BT, pooling, parallel Luau or custom prediction.
- Share ability/effect/cost/cooldown rules across melee, ranged, magic and NPC actions. One accepted activation consumes costs once under documented cancellation policy; invalid/replayed actions cannot mutate value. One canonical inventory, combat and profile authority.
- Separate active memory state from durable profile and recoverable transactions. Distinguish local acceptance from durable confirmation; no duplicate profile framework. Replicate owner-scoped authoritative snapshots/revisions where needed; predict presentation only and reconcile rejected/stale/gapped updates.
- Prefer native Roblox functions and proven reused components. SurvivorCore-derived MIT code in src/shared/SurvivorCore is adopted (ADR-0017), not a new external dependency. Extend the existing selected system authority through the port; do not call the upstream root start or enable disabled handlers. Keep the separate upstream demo as comparison only; ProfileStore OR Lyra, React Luau OR Fusion and ECS alternatives require reviewed evidence before adoption. No automatic dependency installation or speculative framework rewrite.
- Before implementation: map the issue to FR/QR, ADR and building block; record reuse decision and current/target responsibility in the existing implementation-plan comment. Add regression tests before or alongside each slice (fake clock/RNG where appropriate), then update checked tasks with actual CI/Studio evidence and remaining gaps. Never mark target modules current or tests passed without evidence. If an ADR conflict is necessary, propose and review the change rather than bypassing it.

## Verification

- Run `stylua --check src tests scripts`, `selene src tests/shared tests/engine`, `lune run scripts/compile-source.luau`, `luau-lsp analyze --platform=standard tests/shared` and `lune run tests/run.luau`. Extend tests with each behavior change.
- Run `rojo build default.project.json --output builds/code-snapshot.rbxl` and `lune run scripts/validate-source-inventory.luau`.
- Run `py -I tools/anim/tests/run.py` (CI: `python3 -I`; mise task `test:anim`) for the animation pipeline; it fails if too few cache-free tests ran. See docs/ANIMATION-PIPELINE.md.
- Build `rojo build tests.project.json --output builds/engine-tests.rbxl` and run the native tests in a disposable Studio place for relevant changes; record limitations. Never claim an artifact build is execution. Read docs/TEST-STRATEGY.md.
- Never test against production player data and never publish a production place automatically.
- Do not claim the game is fully tested based only on static checks.

## Changes and documentation

- Keep `docs/` aligned with actual source and tool behavior.
- Update the relevant acceptance criteria in GitHub Issues when the backlog is available.
- Keep external asset IDs and license/source metadata in the asset catalog.
- Never add credentials, player data, or `.rbxl.lock` files to Git.
- Throwaway place files (`*.rbxl`, `*.rbxlx`) made to try something out belong only in the session's own scratchpad/temp folder, not in `builds/`, `Documents` or the repository. Before reporting the work done, close their Studio window and delete them, including their Studio AutoSave copies and lock files. Build outputs from the Verification section and snapshots in `snapshots/` may stay. Where a document prescribes a scratch copy in `builds/`, use that path but still delete it afterwards. Name any file you keep in the report. Close only windows you opened, and delete only files and AutoSave copies you can attribute to your session; if unsure, keep and report them. Never delete another session's files, anything saved by hand in Studio that you did not create, or `Eldoria-original.rbxl`.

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
- Upload files only from the shared folder `%USERPROFILE%\Documents\EldoriaUpload` (copy the export there as a new file, never overwrite). Studio refuses other paths; do not ask for another folder. Every upload still needs the owner's yes.
- Use Blender's bundled Python API; a separate Python environment or Docker is not required by the base workflow. Review and pin optional upstream tools before installation. Do not run untrusted Blender scripts.
- Report source, exports, previews, validation reports and actual verification limits.

### Model Definition of Done
- Sidecar `assets/catalog/models/<id>.json` complete: summary (or a spec one), tags, placement or usage; never copy spec or scatter-guide facts into it.
- Roblox asset ids are in an `assets/catalog/*.md` table and in the sidecar (superseded ones marked).
- The validation documented for that kind has run (kits: `tools/gen/validate_kit.py`, not `assets prepare`); collision and front/pivot are stated.
- Front, side, rear and three-quarter renders were reviewed; record who and when.
- `node --test tests/model-catalog.test.mjs` passes (find existing models with `node tools/model-catalog.mjs find`, see docs/MODEL-CATALOG.md). Do not commit docs/MODEL-CATALOG.md: a workflow regenerates it on main after the merge.
- Do not commit docs/ORC-KIT.md either (orc kit overview, same workflow); its pictures docs/images/orc-kit/<id>.jpg are committed.
- Studio status is stated honestly: not imported, uploaded, placed or walk-tested are different claims.


## Current migration release gate

Read docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md before changing adopted systems. All save writes are intentionally OFF. Do not publish production gameplay, enable purchases or durable trading until #12 and the applicable recovery and authority tests pass. Treat findings SC-01–08 as open until linked evidence proves remediation. Keep Systems42 IDs stable and update Markdown and typed building blocks together; never assign an existing target ID to a different current component.
