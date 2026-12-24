# Baked navigation data (archive)

`greenvale-zentrum-NavRealmData.luau`: NavRealmData with a baked 128x128 terrain grid (extents +-500) and 13 POIs, taken from the Studio place "Zentrum" (hub) on 2026-12-22 before main was synced into it. It validates against `NavigationRealm.validate`.

Not wired into `src/`: a baked grid overrides the runtime terrain survey, and this grid is the hub terrain, not the Humans realm. To use it, copy it over `src/shared/Eldoria/NavRealmData.luau` only for a map that matches this terrain; for the Humans realm bake a new one with `scripts/studio/GenerateNavMap.luau`.
