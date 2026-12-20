# Asset pipeline

## Current source of truth

Studio world content and embedded model instances are preserved in `Eldoria-original.rbxl`. Some referenced assets may be hosted on Roblox and are not represented as editable source files. No completeness or licensing claim is made until the asset audit is done.

## Catalog fields

For each production asset, record a stable project key, category, Roblox asset ID or repository path, creator/source, license/permission, import date, owner account/group, intended use, rig/texture dependencies, performance budget, and approval status.

## Workflow

Preserve original source files where available. Review every imported model and its descendants for scripts, external references, scale, anchoring, collisions, texture resolution, and mobile cost. Keep reusable templates separate from gameplay stats. Do not upload or republish assets until ownership, license, and required permissions have been verified.

## Storage policy

Use ordinary Git for the current small `.rbxl` snapshot and text/config sources. Add Git LFS only when large, source-owned binaries make normal Git history unwieldy; keep Roblox asset IDs documented either way. Never commit generated Studio lock files, player data, or secrets.

## Local agent-assisted production

See [Local Asset Stack](LOCAL-ASSET-STACK.md) for installation, commands, upstream Blender skills, Roblox Studio MCP integration and the acceptance checklist. Editable sources and asset briefs are tracked separately from generated exports, previews and reports. The headless workflow is an authoring tool, not a replacement for Studio's world or Rojo's code management. Only an authorized test-place import can verify actual engine compatibility.


## Source-backed inventory

See [MODEL-INVENTORY.md](MODEL-INVENTORY.md) for verified source definitions, model templates, visual maturity and unverified Studio assets. Do not equate procedural variants, item definitions or design entries with approved mesh files.
