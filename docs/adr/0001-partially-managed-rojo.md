# ADR 0001: Partially managed Rojo

**Status:** Accepted for the initial engineering foundation

## Context

The current experience has a Studio-authored world, terrain, models, and code. A full rewrite or full Rojo conversion risks dropping content, while Script Sync alone would keep most project content outside Git.

## Decision

Use a partially managed Rojo workflow: place the exported Luau source in Git and keep the Studio-authored world and assets in the place. Preserve `Eldoria-original.rbxl` as the baseline. Map code paths with `default.project.json` and explicitly document the limitation that a Rojo build is not a complete playable place.

## Consequences

- Code diffs, local linting, and CI become possible without replacing the world-authoring workflow.
- World, terrain, and asset changes still need Studio version history and careful snapshots.
- The baseline `.rbxl` remains necessary for restoration until a full world/assets inventory proves another representation safe.
- Reassess the boundary after a disposable Rojo syncback/build round trip and asset audit.
