# Race props (env-<race>-prop-*)

Loot containers and interior furniture for the race interiors, built from code in the flat-colour toy style of the race kits. Status: the orc, dwarf and elf **chests** and the six dwarf furniture props (bed, bunk bed, table, chair, storage rack, oven) are uploaded and tested in an unpublished local test place (ids in `assets/catalog/roblox-model-ids-race-props.md`);
every other prop is **built only**: not uploaded, not imported into Studio. Nothing is placed in a live place or walk-tested; no owner approval of any design is recorded.
Style reference is the owner's private design sheet of each race (orc: rows "Handel & Vorräte", "Dekoration & Innenausstattung"; dwarf: "Dekoration & Innenausstattung", "Handwerk & Lager"); nothing of it is stored here.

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

## Dwarf set (race_props_dwarf.py)

Palette: the side colours of `toy_dwarf_landscape.py` (branch claude/dwarf-landscape-kit, read only): stone, brown timber, dark iron, gold. The meshes use the shared white material
`Toy orc | flat colour` (the exporter name; no dwarf material exists). Built w x d x h are the generator's measured studs.

| Id | Built w x d x h (studs) | Moving part | Searchable |
| --- | --- | --- | --- |
| `env-dwarf-prop-chest` | 3.98 x 2.82 x 2.47 | `LeafLid`, 80 degrees | open the lid, then search |
| `env-dwarf-prop-barrel` | 3.19 x 3.19 x 3.8 | `LeafLid`, 80 degrees | open the lid, then search |
| `env-dwarf-prop-cupboard` | 4.1 x 2.55 x 5.05 | `LeafDoorLeft`, `LeafDoorRight`, 100 degrees each, swing to the front | open the doors, then search |
| `env-dwarf-prop-forged-shelf` | 4.7 x 2.2 x 4.8 | none | search only |
| `env-dwarf-prop-ore-crate` | 3.27 x 2.77 x 1.75 | none | search only |
| `env-dwarf-prop-bed` | 6.6 x 3.57 x 2.97 | none | search only (hiding place under the frame, kind `trunk`, "Bett") |
| `env-dwarf-prop-bunk-bed` | 6.6 x 3.66 x 6.22 | none | search only (under the lower bed, kind `trunk`, "Etagenbett") |
| `env-dwarf-prop-storage-rack` | 5.04 x 2.34 x 5.31 | none | search only (kind `rack`, "Lagerregal") |
| `env-dwarf-prop-table` | 4.6 x 2.78 x 3.25 | none | decoration (stand-in collision only) |
| `env-dwarf-prop-chair` | 2.02 x 2.02 x 3.54 | none | decoration |
| `env-dwarf-prop-oven` | 4.6 x 3.38 x 5.0 | none | decoration; embers and flames are the separate glow mesh `fire-glow` (Neon) |

Furniture row (bed, bunk bed, table, chair, storage rack, oven) after the private sheet "zwerge-wohnungen-im-berg" (row "Wohn- & Innenraummodule"); the cloth is blue/navy, not the red of the sheet.
Triangles: bed 1196, bunk bed 2120, table 1414, chair 924, storage rack 2196, oven 1672. On the bed and the bunk bed the long side (Blender -Y) is the front: the
search prompt only works from there. The Neon glow mesh has no light source; add a PointLight in Studio if wanted.

## Elf set (race_props_elf.py)

Palette: hex values sampled from the private sheet row "Dekoration & Innenausstattung": honey/brown wood, sage and forest green, gold leaf trim (no foliage greens). Ambient occlusion is on. The chest has real walls with visible contents; cabinet and bookshelf have smooth arched crowns with an upright finial. Only chamfered blocks, no `boards()` (its dark backing quad gives black patches). Material: the shared white `Toy orc | flat colour`.

| Id | Built w x d x h (studs) | Moving part | Searchable |
| --- | --- | --- | --- |
| `env-elf-prop-chest` | 3.9 x 2.44 x 2.175 | `LeafLid`, 80 degrees | open the lid, then search |
| `env-elf-prop-cabinet` | 3.9 x 2.35 x 6.0 | `LeafDoorLeft`, `LeafDoorRight`, 100 degrees each, to the front | open the doors, then search |
| `env-elf-prop-dresser` | 3.9 x 2.2 x 4.3 | `LeafDrawer1..3` (mesh `Leaf Drawer 1..3`), 1 stud each, slide to the front | open a drawer, then search |
| `env-elf-prop-bookshelf` | 4.1 x 1.4 x 6.2 | none | search only |
| `env-elf-prop-herb-shelf` | 3.9 x 1.8 x 5.24 | none | search only |

Status as above: built only. The dresser has one body mesh and three drawer meshes (4-mesh cap, no glow mesh).

## Loot containers and decoration

`Item.kind` is a string for a loot container (`ContainerKind`, `ContainerLabel`, `container = true` in the data) and `None` for decoration (`container = false`, no kind and no label in the data).
A decoration gets stand-in collision boxes only: the wiring tool sets no `ContainerFront`, no `ContainerKind`/`ContainerLabel`/`Doorway`/`OpenAngle` and no tag, and `check_leaves` rejects a decoration with
leaves. Every (re-)wire first clears `ContainerFront`, `ContainerKind`, `ContainerLabel`, `Doorway`, `OpenAngle` and both tags, so a model wired earlier as a container ends clean as decoration.
The catalogue sidecar is written by `race_props.py`: a container gets the text "Loot container, ...", a decoration "Decoration only ..."; an existing sidecar is overwritten only while it is
still the generated one (`ids` empty and `notes` identical to the generated text), otherwise it is left alone.

## Moving parts: rules for every race

- A model has one mode (`lid`, `door` or `drawer`) and its turning leaves share one angle: the wiring tool takes `OpenAngle` once, from the first leaf. `race_props_core.check_leaves` enforces this.
- A leaf name or mesh token never contains another one (`Leaf Door Left` / `Leaf Door Right`); the tool also skips a part that another leaf already took.
- The open renders follow the mode: lid about X, door about Z with the free edge to the front, drawer sliding to the front (`race_props_preview.py` reads `wiring.leaves` of the spec).
- At most 4 meshes per model, 3000 triangles per mesh. Per race file: `REVIEW` (review text per item name) and `MATERIAL_NOTE` (which material is used). Do not add other `race_props_*.py` helper files:
  every such file is taken for a race (shared code goes into `race_props_core.py` or `race_props_geo.py`).

## Files

- `tools/gen/race_props_core.py` (bpy-free): item schema, Blender to Studio frame, hinge signs, data text. `FRONT_STUDIO` is the one constant.
- `tools/gen/race_props_geo.py`: stave barrel, plank lid disc, arched chest lid, jar (palette passed in).
- `tools/gen/race_props_orc.py`: the orc items. The dwarf set is `race_props_dwarf.py`; an elf worker adds `race_props_elf.py` with `RACE`, `PREFIX`, `REALM`, `MATERIAL_NOTE`, `REVIEW`, `ITEMS`
  and builders only; `race_props.py` finds every `race_props_<race>.py`.
- `tools/gen/race_props.py`: build, spec, sidecar (see "Loot containers and decoration") and the data file; `glowMeshes` of the spec are derived from the glow parts. `tools/gen/race_props_preview.py`: closed and open renders.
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
`Doorway = false`, `ContainerFront` (the front vector in the frame of the model pivot, always set for a container, also for -Z), tags `EldoriaPlacedContainer` (and `EldoriaOpenable` only when there is a leaf) and adds invisible stand-in boxes inside the model (never named `Collider`).
The piece frame comes from the model's bounding box and the data bounds, so an importer pivot offset does not move the hinge. The server picks up the tagged model and registers it itself
(`src/server/PlacedContainers.luau`, docs/OPENABLES.md); this has not been run in Studio with these props.

## Front direction: -Z, measured on the imported props

The meshes are authored with the front at Blender -Y. Measured 2026-12-29 on the imported orc, dwarf and elf chests in an unpublished test place: the front faces Studio -Z,
the size in studs matches without rescaling, the lid opens backwards and search works in play. The six dwarf furniture props were measured the same way later that day (bed, bunk bed and storage rack searchable in play). The other props have not been imported; the code and specs still mark
`FRONT_STUDIO` as UNVERIFIED for them.

## Known limits

Not checked for the props that are not uploaded (see Status above): upload, Studio import (vertex colour imports grey: set MeshPart.Color white), the stand-in collision, any walk test. Known limit: wire before turning the model, and the orientation of `GetBoundingBox` is unverified. The
shelf and the rack are flat-shaded toy shapes; the black corner patches on chamfered blocks are shading of the kit's `cb` corners (not fixed; the dwarf props use lighter iron so they show less). The sacks keep their own collision from the kit layout.
