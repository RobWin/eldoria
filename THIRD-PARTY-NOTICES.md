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
- Status: adopted as Eldoria code in `src/server/ProfileStore.luau`, copied verbatim and not wired
  (ADR-0019). Any later modification must be a separate commit, carry a modification notice in the file and
  record its diff. The Apache-2.0 licence text must stay with every copy or substantial portion.
