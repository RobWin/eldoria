# Combat arena

A local test place for fighting only: pick a race, pick weapons, spawn the existing enemies. It is generated, never
published, and changes no production behaviour.

## Build and open

```
lune run scripts/build-arena.luau
```

This writes `arena.project.json` (git-ignored; default.project.json plus a part floor, walls, a spawn, the arena scripts
and the Studio remotes), runs `rojo build` and writes `builds/combat-arena.rbxl`. The asset folders (Hair, Faces, Armor,
Clothing, Accessories, BodyMeshes) of `assets/studio/eldoria-assets.rbxm` are inserted under
`ServerStorage.EldoriaAssets`; empty `Bodies`, `Weapons` and `Creatures` folders are added. The floor is a 400 x 400 part;
there is no Terrain. Open the file in Studio (signed in, so the uploaded models load) and press Play. Do not publish it.

`ServerStorage` carries the attributes `EldoriaArena`, `EldoriaDirectionalMelee` and `EldoriaEnemyRigs`. The arena
scripts do nothing unless Studio runs, `EldoriaArena` is true and the place is unsaved (PlaceId and GameId 0).

## Controls

| Key | Effect |
| --- | --- |
| Panel (top left) | Races Elf, Mensch, Ork, Zwerg; the twelve enemy archetypes; Trainingspuppe; Alle entfernen |
| U | The existing weapon picker (weapons, shields, ammunition) |
| N | Show or hide the arena panel. While it is visible, gameplay input is off: "N: Menü ausblenden, dann kämpfen"; N shows it again |

The panel carries the tag `EldoriaCursorPanel` (set once); only its `Visible` is toggled. Holding LeftAlt frees the
cursor as everywhere. The buttons sit in a scrolling list; the panel stays at the left edge and does not cover the
screen centre. N is also the furniture search key, but the arena has no houses.

The race selection screen opens first and covers the panel, so the first race is chosen there. The race is applied through the `EldoriaSetRace` bridge only once the load state is "Ready"; the race selection screen
is then suppressed (`HasSavedRace`). Switching again works. Enemies spawn 12 studs in front of the player, at most 5 at a
time; one is refused while its figure or rig library is still loading.

## Limits

- Directional attacks only work with one-handed swords.
- The goblin is procedural (no rig).
- Studio must be signed in, otherwise fallback looks appear instead of the uploaded models.
- Runtime is not yet verified in Studio; only the build and the pure rules (`tests/shared/ArenaCases.luau`) are tested.
