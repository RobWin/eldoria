# Development workflow

## Selected workflow

Use partially managed Rojo. Roblox recommends this model for Git-backed code with world editing in Studio/Team Create. Rojo manages `src/` while the place remains authoritative for terrain, world assets, remotes, and other Studio-authored content. The existing place is preserved as `Eldoria-original.rbxl`.

## Initial migration details

- Exported 15 Script, LocalScript, and ModuleScript instances from the open place into `src/`.
- The current source was not refactored during extraction.
- `default.project.json` maps those existing service locations.
- The place file remains required to restore the full experience.
- `.rbxl` is kept as a binary artifact; Git LFS is not enabled for the current 181 KB snapshot. Revisit LFS if large source assets are added.

## Studio collaboration

The saved place is local-only and currently reports `PlaceId=0` and `GameId=0`; it is not linked to a Roblox cloud experience. Do not start Rojo live sync until a real development place has been selected and an explicit `servePlaceIds` allowlist has been added. The project mappings set `$ignoreUnknownInstances` on mapped roots so Studio-owned children such as remotes and models are preserved during code sync. Code files mapped by Rojo are filesystem-owned; do not make competing edits to them in Studio. Studio-authored world content remains Studio-owned. Save review snapshots outside Git in `snapshots/` and record their source commit before any Syncback attempt.

Rojo Syncback is available in current versions, but it remains an evolving import workflow. Do not run it against production or an uncertain snapshot. Inspect `--dry-run --list`, stage the result, review the complete diff, and build/open a disposable result in Studio. Terrain and binary asset limitations mean a full-world migration needs a separate tested decision.

## Tool choices

- **Rokit** pins the toolchain for Windows and CI.
- **Rojo 7.8.1** maps and builds the exported code.
- **StyLua 2.7.0** formats Luau.
- **Selene 0.32.0** lints Luau.
- **Luau Language Server 1.70.1** provides editor analysis; strict-mode adoption is incremental.
- **Lune 0.11.2** runs engine-independent automation.
- **pesde 0.7.4** is selected over Wally for future dependencies because it supports both Roblox and Lune runtimes. The manifest is valid Roblox target metadata, with Wally index support. No unapproved runtime package is installed. CI requires a reviewed lockfile when real dependencies are added; use the documented Rojo sync generator/mappings at adoption.
- **Roblox TestService and Studio playtests** remain the engine-level verification path. Open Cloud Luau Execution can be evaluated after a separate test place and scopes are in place.

## Current limitation

The local executable availability and actual Rojo sync connection have not yet been verified. The expanded GitHub CI and isolated SurvivorCore demo build have passed. Local Windows tool execution, Studio sync, native test execution and full multiplayer still require verification.


## Automated checks and reusable components

For a Studio-only test shop of the monetization rules see [PLAYTEST-SHOP.md](PLAYTEST-SHOP.md). See [test strategy](TEST-STRATEGY.md) for executable commands and isolated native place, and [reuse strategy](REUSE-STRATEGY.md) for candidate pins, evaluation and adoption. No second package manager or game framework should be introduced without a specific reviewed gap.
