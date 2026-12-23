# Third-party notices

## SurvivorCore

- Upstream: TemujinCalidius/SurvivorCore, commit `a0133473e3ce93fc805c9faf872cb750df1e11f5`.
- Licence: MIT, Copyright (c) 2026 Samuel Lison. Full text in `LICENSES/SurvivorCore-MIT.txt` and in the
  header comment of `src/shared/SurvivorCore/init.luau`.
- Status: adopted, adapted and maintained as Eldoria code in `src/shared/SurvivorCore`
  (published as `ReplicatedStorage.SurvivorCore`). See `docs/adr/0017-survivorcore-adopted-as-eldoria-code.md`.
- The MIT notice must stay in every copy or substantial portion of this code, including the shipped place.
- Asset references: the upstream HUD icon and movement-feedback audio/vignette asset IDs (10 IDs in
  `stats` and `shared/MovementConfig`) were removed as unverified origin; they are empty strings and none ship.
  A guard test scans every file under `src/` (including `src/shared/SurvivorCore`) and rejects any
  uncatalogued numeric asset id (`rbxassetid://`, `rbxthumb://`, asset URL `id=`, `fromAssetId`, `Id =`).

## ProfileStore

- Upstream: MadStudioRoblox/ProfileStore, commit `45c9847cbcf1fc260369c50eb335aba7c35aecdd`, v1.0.3, reviewed 2026-12-21.
- Licence: Apache-2.0. Full text in `LICENSES/ProfileStore-Apache-2.0.txt`. The upstream repository has no NOTICE file.
- Status: adopted as Eldoria code in `src/server/ProfileStore.luau` and not wired (ADR-0019). The file was
  first copied byte-identically (upstream blob `5b196af86a1eafa2ad5e94ef9398c483e87704ed`) and has since been modified by Eldoria: it no longer
  equals upstream and its git blob SHA is `4bb5ec9a5ebe9a369e7e5dbe76563b9299d13add`. Modifications: modification notice at the top of the file;
  the import-time bootstrap (DataStore access check, Heartbeat update loop, BindToClose hook) moved unchanged
  into the idempotent `ProfileStore.Start()`; `ProfileStore.New` errors until `Start()` ran; `Start` added to the
  type and API comment. Any later modification must be a separate commit, keep the modification notice in the
  file and record its diff. The Apache-2.0 licence text must stay with every copy or substantial portion.

## Audio

- Sounds and music are Roblox Creator Store assets by Pro Sound Effects and APM Music, referenced by id only; no audio
  file is in this repository. Titles, authors and links: `assets/catalog/roblox-audio-asset-ids.md`.
