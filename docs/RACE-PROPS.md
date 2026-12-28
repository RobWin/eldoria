# Race props (env-<race>-prop-*)

Loot containers for the race interiors, built from code in the flat-colour toy style of the race kits. Status of every prop here: **built only**: not uploaded, not
imported into Studio, not placed, not walk-tested; no owner approval of any design is recorded. The Studio front direction is **UNVERIFIED** (see below).
Style reference is the owner's private orc design sheet (rows "Handel & Vorräte", "Dekoration & Innenausstattung"); nothing of it is stored here.

## Orc set (race_props_orc.py)

| Id | Built w x d x h (studs) | Triangles | Moving part | Searchable |
| --- | --- | --- | --- | --- |
| `env-orc-prop-chest` | 4.2 x 2.84 x 2.6 | 3963 (body 2086, Leaf Lid 1877) | `LeafLid`, 80 degrees | open the lid, then search |
| `env-orc-prop-barrel` | 3.28 x 3.28 x 3.93 | 1258 (body 620, Leaf Lid 638) | `LeafLid`, 80 degrees | open the lid, then search |
| `env-orc-prop-supply-shelf` | 4.64 x 2.32 x 5.06 | 2991 | none | search only |
| `env-orc-prop-barrel-rack` | 6.6 x 3.7 x 5.8 | 3096 (frame 1248, barrels 1848) | none | search only |
| `env-toyorc-sacks` (reused, not rebuilt) | 6 x 4.4 x 4.2 | - | none | search only |

Lids are separate meshes (`Leaf Lid`) whose Blender origin is the hinge; the lid of the chest and of the barrel hinges on the back edge and lifts its front edge.
The kit's own `barrel()` and `loot-chest` builders are not used (they bake the lid into the body).

## Files

- `tools/gen/race_props_core.py` (bpy-free): item schema, Blender to Studio frame, hinge signs, data text. `FRONT_STUDIO` is the one constant.
- `tools/gen/race_props_geo.py`: stave barrel, plank lid disc, arched chest lid, jar (palette passed in).
- `tools/gen/race_props_orc.py`: the orc items. A dwarf or elf worker adds `race_props_dwarf.py` / `race_props_elf.py` with `RACE`, `PREFIX`, `REALM`, `MATERIAL_NOTE`, `ITEMS`
  and builders only; `race_props.py` finds every `race_props_<race>.py`.
- `tools/gen/race_props.py`: build, spec, sidecar (once) and the data file. `tools/gen/race_props_preview.py`: closed and open renders.
- `tools/studio/race_props_data.luau` (generated, from the same hinge points as the mesh) and `tools/studio/wire_race_props.luau` (Studio tool, not shipped).
- `tests/studio-tools/raceprops.test.luau`: Lune dry run with the client's `openedCFrame` formula (its text is pinned against `src/client/EldoriaDoors.client.luau`).

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/race_props.py -- --race orc --replace [--only chest]
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/race_props.py -- --data
node tools/assets.mjs prepare env-orc-prop-chest
blender --background --factory-startup --python-exit-code 1 --python tools/gen/race_props_preview.py -- --ids env-orc-prop-chest
```

## Wiring in Studio (after an upload and an insert)

`Wire.apply(model, "orc-chest")` names the leaf `LeafLid`, adds the `Hinge` attachment, `HingeSign`, `SlideDistance`, sets `ContainerKind`, `ContainerLabel` (German),
`Doorway = false`, tags `EldoriaPlacedContainer` (and `EldoriaOpenable` only when there is a leaf) and adds invisible stand-in boxes inside the model (never named `Collider`).
The piece frame comes from the model's bounding box and the data bounds, so an importer pivot offset does not move the hinge. The server must still register a container in
`src/server/ContainerAccess.luau` (docs/OPENABLES.md); this tool does not do that.

## Front direction: UNVERIFIED

The meshes are authored with the front at Blender -Y. The data assumes the front faces Studio -Z after import (recorded for the Crown props in
`assets/catalog/roblox-model-ids-crown.md`). No race prop has been imported: measure one (front face, hinge position) before use. A different result: change
`FRONT_STUDIO` in `race_props_core.py` and regenerate the data; every position and sign is recomputed.

## Known limits

Not checked: upload, Studio import (vertex colour imports grey: set MeshPart.Color white), the stand-in collision, the server registration, any walk test. The
shelf and the rack are flat-shaded toy shapes; the black corner patches on chamfered blocks are shading of the kit's `cb` corners. The sacks keep their own collision from the kit layout.
