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
