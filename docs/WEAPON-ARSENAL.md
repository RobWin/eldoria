# Weapon arsenal plan (draft)

Status: **plan; first daggers built locally (see state), of these the old longsword (H01) and, on 2026-12-27, 22 traced toy-style weapons (11 swords, 11 bandit weapons) plus 30 rarity/wear variants were uploaded and viewed in Studio, and on 2026-12-28 19 more (7 axes, 7 spears, 3 bows, 2 crossbows); 28 of them are wired in code, not walk-tested (ids and wired status in assets/catalog/roblox-weapon-toy-ids.md; see "Studio import and upload record" in docs/WEAPON-ASSETS.md).** Owner request: a list of **100 weapons**
spread over categories, for the playable peoples and for enemies, then Blender models for all of
them. This file is that list. The owner strikes, renames or swaps rows before any model is built.
Gameplay numbers (damage, rarity rolls, drops) do not live here: they belong in the item system
(`docs/ITEM-SYSTEM.md`, `src/server/ItemRules.luau`) and the item registry (PR #72 decision open).

## How this fits the item system

- **Rarity** (ITEM-SYSTEM): Common, Uncommon, Rare, Epic, Legendary. Rarity is rolled per item
  instance and so is durability: both are item state, not a property of the mesh. Traced swords
  additionally get visual variants per rarity and wear (see "Rarity and wear variants" below). The "Look" column below is the design intent: which
  weapon models are plain (Common look), finer (Uncommon), distinctive (Rare), or special
  (Epic/Legendary, carrying their own elemental look).
- **Elements** (ITEM-SYSTEM enchantments): Fire, Frost, Storm, Venom, Holy, Shadow, as charges on
  any enchantable gear. So a "fire sword" can be an enchanted instance of a normal sword (effect
  = particles/glow added at runtime) and does not need its own model. Only the five
  Legendary/Epic models (L01-L05) carry a baked elemental look, because the owner wants some
  weapons to look magical in their own right.
- Item IDs are not chosen here (registry decision pending); the names are working titles.

### Rarity and wear variants (traced swords)

Each traced sword (`tools/gen/traced/*.py`) can be turned into 15 visual variants: rarity Common, Uncommon, Rare, Epic,
Legendary (names as in `src/server/ItemRules.luau`) times wear `good`, `used`, `broken`. Rarity and wear are independent.
A variant is the unchanged base `build(p)` plus a seeded, deterministic transform (`tools/gen/traced_variants.py`);
The base mesh hashes are unchanged; `traced_lib.py` differs only in the triangle cap check (`> cfg.max_tris`). The look is a visual proposal drawn from the owner's private
rarity sheet; which variant an item instance shows is decided by the item system, never by the mesh.

- Common: plain steel fittings, a plain grey stone, natural leather grip. Uncommon: bronze fittings, green gem, faint
  teal line along the blade, darker grip. Rare: blue-silver fittings, blue gem, blue glyph runes on the blade, blue-grey
  grip. Epic: violet fittings, larger violet gem, bright saturated violet blade (no shading: light mapped through a
  violet ramp to near-white core flanks and light edges) with a jagged flame-like contour, near-white-hot runes inside a
  colour-only dark violet rune channel, light violet blade edges, smaller wings out of the crossguard. Legendary:
  orange-gold fittings, larger red-orange gem, bright gold-orange blade gradient with near-white flanks and edges, the same
  hot runes in a dark red-brown channel, full wings, red grip (the elf blade also gets lifted guard horns).
- Wings (Epic/Legendary): five pointed feather prisms per side (own role, not guard metal), each with a root-to-tip colour
  gradient (violet or orange-to-gold); roots inside the guard arm, the inner feathers overlap the blade base; tip halves are
  `glow.wing`. Painted before the wear passes and rusted/dulled like metal. Width cap 0.448 m holds.
- Runes (Rare+) are real geometry: crisp angular glyphs as closed prisms standing slightly proud of the blade flats on
  both faces. Every prism corner samples the local blade surface X (ridge, fullers), so none floats or sinks. The glyph
  pattern is seeded from the asset id only (same in every wear row). On the longsword the variant-only table override adds
  the channel columns (ridge and +-0.26) and flank columns (+-0.44) so the channel has vertices; the elf uses its fuller
  columns F1/F2 as channel and L1/RL as flanks. Base module output is unchanged (base hash gate).
- Glow group: rune prisms and polished blade edges carry the vertex stop prefix `glow.`; the manifest records rune
  triangles/vertices and edge vertices per Epic/Legendary variant. Wing tip vertices are `glow.wing`. Gems are separate
  (large, brightened). The later Glow (Neon) part is NOT "everything glow-coloured": see "Modular parts" below, which
  holds only the closed rune prisms; polished edges, wing roots and gems stay in their Blade/Guard/Pommel part.
  `varianten.png` shows the honest vertex colours
  (Workbench, no emission). `varianten-neon.png` is an older simulation that masks faces whose vertices are all `glow.*` or
  gem vertices (blurred in numpy, added over a dark render); it is a stand-in for the in-game bloom, not a Studio result and
  not the part split.
- Colour gate (manifest `blade` per variant, test thresholds fixed before building; HSV of blade body vertices, good row,
  polished edge and channel vertices excluded): Epic/Legendary median saturation >= 0.35, median value >= 0.85, 10th
  percentile value >= 0.6, saturation >= Rare + 0.08, dark end not below Rare; rune tops value >= 0.95 and saturation <= 0.4,
  channel median value <= 0.45, rune-vs-channel contrast >= 0.5.
- Wear `used`: dulled metal, a few scratches (light/dark streaks), rust specks near the guard, 2 small notches in the
  edges, one shallow dent, worn grip. `broken`: strong dulling, wide rust patches, 4 deep edge notches, 2 dents, a chipped
  tip flank (tip Y unchanged), tarnished fittings including wings, bandaged grip. Patterns are seeded from (asset, wear)
  only, so a wear row is the same in every rarity column.
- Variants use `max_tris = 3999` (under the 4000 accessory limit; written to the manifest as `variantMaxTriangles` and
  asserted by the test); the base builds keep 2999. Rare+ variants have more triangles than Common (runes, wings). Beyond
  vertex colours and displacement the variants add rune and wing geometry; tip and pommel Y and the 0.448 m width cap
  hold, fist gates are unchanged. The elf variants use extra blade rows (table override) for the jagged contour.
- Build: `PYTHONDONTWRITEBYTECODE=1 mise exec -- blender --background --factory-startup --disable-autoexec
  --python-exit-code 1 --python tools/gen/build_traced_variants.py -- --only <base asset id> [--variant Rare-used]
  [--grid]`. All 15 are built, gated (dimension gates, FBX and vertex-colour round trip) and written to the tracked
  manifest `assets/variants/<asset id>.json` (base and variant `meshSha256`, triangles, gate result;
  `tests/variant-manifest.test.mjs` checks it against the spec). `.blend`/FBX go to `assets/export/variants/<asset id>/`
  and the grid image (columns rarity, rows wear, broad face) to `assets/previews/<asset id>/varianten.png` plus `varianten-neon.png` and `varianten-ansichten.png` (Common-good, Rare-used, Legendary-good, Legendary-broken in three-quarter, side, rear), both
  gitignored. A new sword needs a PROFILE entry in `traced_variants.py`.
- State: proof for `eldoria-weapon-toy-longsword-v2` and `eldoria-weapon-toy-elf-leafblade-v2` only. The two swords and their 15 variants each (30 in all) were uploaded 2026-12-27 and viewed in Studio (ids in
  assets/catalog/roblox-weapon-toy-ids.md), not wired into the game, not owner-approved; the other swords are not yet covered. The blade is shaded by vertex colour only, so
  scratches are streaks along the vertex columns, not fine lines. Known fault: on the longsword, used and broken rows show blocky rectangular light and rust patches that read as texture errors rather than wear.

### Modular parts (traced swords)

`tools/gen/build_traced_modular.py` (helper `traced_modular.py`) splits every whole traced toy sword (all 11 `traced/*_v2.py`
swords, plus the 15 rarity x wear variants of the longsword and the elf leaf blade) into Blade, Guard, Grip, Pommel and Glow.
Run it in Blender headless (`--python tools/gen/build_traced_modular.py -- [--only <asset id>] [--no-images]`); it writes no
tracked blend or spec.

- Split: Blade/Guard/Grip/Pommel from the existing per-vertex part tags; a triangle with mixed tags fails the run (none occur).
  Glow = triangles whose three vertices all use a `glow.` stop, per connected component over shared edges; a component moves
  to Glow only if none of its edges touches a non-glow triangle. That keeps the closed rune prisms (Rare, Epic, Legendary)
  and leaves edge glow, wing roots and all gems in their tag part. The Glow triangle count must equal `glow.runeTriangles`
  of `assets/variants/<id>.json` for Rare/Epic/Legendary and be 0 elsewhere.
- Rebuilt whole meshes must hash to the spec (base) or the variant manifest; the base hash is taken before the variant table
  overrides (`build_traced_variants.prepare_sword`, which `main()` shares).
- Tracked manifest `assets/modular/<id>.json`: whole bbox centre/size; per part triangles, open boundary edges, hash, size
  (m and studs, m/0.28 unverified) and the offset of the part bbox centre from the whole bbox centre in the raw FBX export
  frame (centimetres, (-x, z, y) of the .blend frame, checked against the re-imported FBX); Roblox axis signs are predicted,
  not verified in Studio. Anchors are three points on the grip-origin axis (blade min Y, grip max Y, grip min Y), identical in
  every build of a sword; a part from another sword is placed by moving its anchor onto the target's.
- Reassembly gate: each part FBX is re-imported, recentred on its own bbox centre (as Roblox does), shifted by the manifest
  offset and compared per triangle corner with the re-imported whole FBX (positions <= 0.001 cm, vertex colours <= 1/255);
  the result is stored in the manifest and tested by `tests/modular-manifest.test.mjs`.
- Unique parts over the 15 variants of longsword and elf leaf blade: colour+geometry Blade 15, Guard 15, Grip 15, Pommel 15,
  Glow 9 = 69 part meshes per sword (more than its 15 whole meshes); geometry only Blade 9, Guard 3, Grip 2, Pommel 3, Glow 4 = 21.
  Parts only pay off if colour can be applied separately at runtime; with baked vertex colours they do not reduce uploads.
- Part FBX files are under gitignored `assets/export/modular/<id>/<build>/` (object name `Handle`); previews (exploded view per
  sword, overview of all 11, swap demo of the elf leaf blade on the longsword hilt) under gitignored `assets/previews/modular/`.
- State: not uploaded, not in Studio, not owner-approved; the numeric gate is Blender re-import, not Roblox.

## Rules for every weapon (see `docs/WEAPON-ASSETS.md`)

- Own, generic fantasy designs. No copyrighted named items or recognisable single pieces from
  films or books; epic fantasy is expressed through general shapes. Procedural textures only;
  concept boards are style reference, never source (LS-5). The owner's RobelioR design sheets are a separate source:
  shapes and colours may be redrawn from them (hand-set numeric tables). The sheets stay private: no sheet, crop or
  pixel goes into the repo, and no build reads them.
- Export convention (shared with the pose sessions): working end/tip at RENDERED part-local
  **-Z**, flats on +/-X, edge/guard axis on +/-Y, grip point as an offset from the part centre in
  the rendered frame, weapon length in studs in the spec. Predicted until a Studio import test.
  Targets from the pose sessions: dagger pitch -70, gripPosZ 0; hammer pitch -70, gripPosZ 0.55;
  spear pitch -20, gripPosZ 2.0, shaft about 4.8 studs, hand-to-tip about 4.4.
- One Model `Handle`, one UV layer, own textures per weapon (colour/normal/roughness/metalness,
  1024; 512 allowed for small weapons; emissive mask only for the Epic/Legendary models),
  vertex-colour FBX plus textured FBX, four review renders plus an inventory icon (transparent,
  256/128/64) per weapon.
- 1 stud = 0.28 m; R15 about 5 studs tall; longsword v3 is 4.70 studs. Lengths below are targets.
- Triangle budget up to 3000 per weapon (owner to confirm; accessory limit is 4000).
- Models are built in batches from shared families (below), one batch per worker with plan
  check and acceptance. Uploads and Studio wiring: only with the owner's explicit yes per batch.

**Redesign of 2026-12-26.** The owner's RobelioR redesign replaces the older art direction (procedural
textures, baked PBR maps) for restyled weapons. A restyled weapon is derived from the owner's design sheets in a
chunky toy style, carries its colour as flat vertex colours (no textures, no metal gloss, no bake stack) and
keeps all detail (bevels, ridge, wraps, gems) as geometry. First piece: `eldoria-weapon-toy-longsword-v1`
(`tools/gen/build_toy_sword.py`, reusable parts in `tools/gen/toy_weapon_lib.py`); local candidate only, not
uploaded, not in Studio.

Traced style (accepted by the owner on 2026-12-26 on the elf sword, the style for all further weapons): `eldoria-weapon-toy-elf-leafblade-v2` (`tools/gen/build_traced_sword.py`) is the candidate for row SwordElfLeafBlade. Outline, facets and colour gradients are redrawn from the design sheet;
the vertex colours are painted gradients (light and shade included), not flat material colours. Uploaded 2026-12-27 and viewed in Studio (ids in assets/catalog/roblox-weapon-toy-ids.md); not wired into the game, not walk-tested.

Layout of the traced swords: `tools/gen/traced_lib.py` holds only reusable primitives (ramps and colour, `Painter` with part tags, `lathe`, FBX export, colour gate, dimension gates, spec writer, `Config`). Each sword is its own module `tools/gen/traced/<name>.py` with `CONFIG` and `build(p)` and its own tables; `tools/gen/build_traced_sword.py -- --only <asset id> [--force]` runs one (`--list` shows all). Every vertex must be tagged blade, guard, grip or pommel. Gates (metres, blade Y, width Z): guard and blade at y >= +0.077 within |z| < 0.087, grip half-width <= 0.06, pommel intrusion into the fist box recorded in the spec (`dimensionGates`), optional two-handed zone at y = -0.14, width <= 0.448 m, < 3000 triangles, predicted `gripPosY` recorded for uncentred single-edged blades. Second piece: `eldoria-weapon-toy-longsword-v2` (module `longsword_v2.py`, Y -0.240/+1.075 m) supersedes toy longsword v1; uploaded 2026-12-27 and viewed in Studio (ids in assets/catalog/roblox-weapon-toy-ids.md), not wired into the game, not walk-tested.

Traced sword set, one candidate per sword row of `WeaponDefs.luau` (ids `eldoria-weapon-toy-<name>-v2`): `human-arming`, `human-bastard`, `dwarf-broadsword`, `dwarf-shortsword`, `elf-leafblade`, `elf-shortsword`, `goblin-rusty`, `goblin-scrap`, `orc-slab`, `undead-grave`. Pommel end and tip equal the replaced v3 spec; width and thickness are new, so `meshSizeStuds` must change at wiring. Goblin and undead swords have no design sheet and are original designs in the same style. Known mismatches to the sheets are recorded in each sidecar. Only the elf leaf blade is accepted by the owner. All eleven swords were uploaded 2026-12-27 (moderation Approved) and viewed in Studio; none is wired into the game or walk-tested (ids: assets/catalog/roblox-weapon-toy-ids.md). Seven traced spear candidates (2026-12-28, `dwarf-spear`, `elf-spear`, `goblin-bone-spear`, `dwarf-halberd`, `human-spear`, `orc-barbed-spear`, `wraith-spear`, ids `eldoria-weapon-toy-<name>-v2`) exist locally for the spear rows: original designs, uploaded 2026-12-28 and viewed in Studio (ids: assets/catalog/roblox-weapon-toy-ids.md, wired status in its last column), not walk-tested. Traced axes (2026-12-28, ids `eldoria-weapon-toy-<name>-v3`, hatchet `-v2`; eight local candidates, not uploaded): big-head redraws. They are no longer fitted to the old Handle clearance spans (the spec reports `headFit`; the wiring must widen the name envelopes), and their `width_cap` is raised from 0.448 m to 1.0 m (cleaver 0.9 m) on the owner's chat wish "da muss die Schneideklinge deutlich größer werden"; only battle axe, bearded axe, glade axe, war axe and skull axe are wider than 0.448 m, hatchet, great bearded axe and cleaver are below it. The arsenal lengths of four rows are not built: skull axe O10 3.70 (built 3.20), great bearded axe D10 4.30 (3.00), glade axe E10 3.80 (2.80) and battle axe H10 3.80 (3.20) were shortened on the owner's wish "Die Äxte sehen noch zu lang aus". Files starting with `_` in `tools/gen/traced/` are shared helpers. Previews (`assets/previews/<id>/`, gitignored): `front` is the broad face, `side` is edge-on.

## Families (shared parametric base shapes)

| Family | Covers |
| --- | --- |
| F1 straight blade | longswords, arming/short/broad swords, rapiers, daggers |
| F2 curved blade | scimitars, sabres, cutlasses, leaf blades |
| F3 heavy chopper | cleavers, slab swords, giant blades |
| F4 axe head on haft | hatchets, bearded/double-bit axes, picks |
| F5 head on haft | hammers, maces, clubs |
| F6 shaft weapons | spears, glaives, halberds, staffs |
| F7 ranged | bows, crossbows |

Each variant must read differently at 64 px icon size (silhouette first: blade width and curve,
guard, pommel, wear), not only by colour.

## Totals

100 weapons: 27 swords, 18 daggers, 20 axes, 15 hammers/maces/clubs, 9 spears/polearms,
5 bows/crossbows, 6 staffs. By group: Human 15, Elf 15, Dwarf 15, Orc 15 (players and their
NPCs), Goblin 10, Bandit 10, Undead 10, Ogre/Troll 5, Legendary (own elemental look) 5.

State: `wip*` built locally by the dagger session on branch `claude/model-dagger-8f252a` (ids `eldoria-weapon-dagger-<people>-v1`, reported by that session, not reviewed here, not uploaded); `done` built to the v3 standard, `wip` in progress, `lib` a v1-level library model
exists (rebuild like v3), `new` to build. H05 and H06 are `wip`: models built locally (docs/WEAPON-ASSETS.md "Dagger set"), not uploaded, not imported in Studio. H02 and H03 are `wip` too ("Sword set": models built locally, not uploaded). H08 is `wip` too ("Axe set" in docs/WEAPON-ASSETS.md: model built locally, not uploaded, not imported in Studio). E01 is `wip` too ("Sword core v2 + E01": model built locally, not uploaded). E02 and D01 are `wip` too ("Sword batch S1": models built locally, not uploaded). D02 is `wip` too ("Sword batch S2": model built locally, not uploaded). O01 is `wip` too ("Sword batch S3": model built locally, not uploaded). O09 is `wip` too ("Axe batch A1": model built locally, not uploaded; O10 stays `new`: skull relief not expressible in the axe core). D08 is `wip` too ("Axe batch A2": model built locally, not uploaded). G01 is `wip` too ("Sword batch S4": model built locally, not uploaded). U01 is `wip` too ("Sword batch S5": model built locally, not uploaded). G02 is `wip` too ("Sword batch S6": model built locally, not uploaded). Look: C common, U uncommon, R rare, E epic, L legendary.
Types: S sword, D dagger, A axe, H hammer/mace/club, P spear/polearm, B bow/crossbow, T staff.

### Human (Greenvale) - steel, leather, warm gold

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| H01 | Hunter's longsword | S | broad fullered blade, gold guard, gem pommel | 4.70 | U | done |
| H02 | Arming sword | S | plain narrow blade, simple crossguard | 3.70 | C | wip |
| H03 | Bastard sword | S | long grip, tapered blade, ring pommel | 4.30 | U | wip |
| H04 | Rapier | S | thin long blade, swept hilt | 4.20 | U | new |
| H05 | Hunting dagger | D | short blade, wood grip, brass guard | 1.90 | C | wip |
| H06 | Rondel dagger | D | disc guard and pommel | 1.90 | U | wip |
| H07 | Throwing knife | D | leaf blade, no guard | 1.40 | C | wip* |
| H08 | Hatchet | A | small head, short ash haft | 2.80 | C | wip |
| H09 | Woodsman axe | A | longer haft, heavier head | 4.00 | C | hammer session |
| H10 | Battle axe | A | broad crescent head, banded haft | 3.80 | U | new |
| H11 | Flanged mace | H | steel flanged head | 3.20 | U | new |
| H12 | War hammer | H | hammer face and back spike | 3.50 | U | new |
| H13 | Spear | P | leaf head, ash shaft | 6.00 | C | new |
| H14 | Hunting crossbow | B | wooden stock, steel prod | 3.00 | U | lib |
| H15 | Quarterstaff | T | iron-capped wood | 5.50 | C | new |
| H16 | Baselard | D | human dagger with H-shaped hilt (added by the dagger session, extra to the 100; id eldoria-weapon-dagger-human-v1; length per its spec) | - | C | wip* |
| H17 | Short baselard | D | shortened H16 (extra to the 100; id eldoria-weapon-dagger-human-short-v1, requested by the owner via the dagger session; H16 stays as long variant) | 1.80 | C | wip* |

### Elf (Silverwood) - pale steel, silver, green leather, pale wood

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| E01 | Leaf-blade sword | S | long slim leaf blade, swept guard | 4.30 | U | wip |
| E02 | Elven shortsword | S | short leaf blade, curved guard | 3.10 | C | wip |
| E03 | Moon sabre | S | gently curved blade, open basket guard | 3.90 | R | new |
| E04 | Ranger's blade | S | straight narrow blade, leaf-carved hilt | 4.00 | U | new |
| E05 | Elven dagger | D | slim dagger, curved quillons (library pair, one built) | 1.80 | U | wip* |
| E06 | Thorn knife | D | thorn-shaped curved blade | 1.60 | C | wip* |
| E07 | Silk stiletto | D | thin needle blade | 1.70 | R | wip* |
| E08 | Elven hatchet | A | light crescent head, carved pale haft | 2.70 | C | hammer session |
| E09 | Crescent axe | A | moon-shaped head | 3.30 | U | hammer session |
| E10 | Glade axe | A | leaf-shaped head, long haft | 3.80 | R | new |
| E11 | Oak mace | H | carved wooden head, silver bands | 3.10 | C | new |
| E12 | Briar club | H | thorny wooden club | 3.00 | C | new |
| E13 | Elven spear | P | slim leaf head, white shaft | 6.20 | U | new |
| E14 | Yew recurve bow | B | recurve limbs | 5.00 | U | lib |
| E15 | Moonwood staff | T | curved top, crystal-like head | 5.60 | R | new |

### Dwarf (Ironpeak) - dark iron, bronze, rune inlay

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| D01 | Broad sword | S | wide short blade, heavy flat guard | 3.30 | C | wip |
| D02 | Short sword | S | stubby straight blade, round pommel | 2.90 | C | wip |
| D03 | Rune sword | S | rune-line inlay along the blade | 3.80 | R | new |
| D04 | Cleft blade | S | notched heavy single edge | 3.50 | U | new |
| D05 | Rune dagger | D | thick blade, rune line, bronze hilt | 1.80 | U | wip* |
| D06 | Mining knife | D | broad blade, worn grip | 1.70 | C | wip* |
| D07 | Chisel dagger | D | chisel-tip blade | 1.60 | C | wip* |
| D08 | Bearded axe | A | long beard, iron-banded haft | 3.70 | U | wip |
| D09 | Double-bit axe | A | two symmetric blades, short haft | 3.40 | U | hammer session |
| D10 | Great bearded axe | A | oversized head, long haft | 4.30 | R | new |
| D11 | Rune maul | H | square head with rune relief | 3.60 | R | lib |
| D12 | Forge hammer | H | smith's hammer, short haft | 3.00 | C | new |
| D13 | Halberd | P | axe blade, spike and hook | 5.80 | U | new |
| D14 | Heavy crossbow | B | iron prod, thick stock | 3.20 | U | new |
| D15 | Runic staff | T | iron-shod, rune bands | 5.00 | R | new |

### Orc (Ashlands) - blackened iron, rust, bone, hide, fur

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| O01 | Slab sword | S | broad slab blade, no guard, hide tang | 4.00 | C | wip |
| O02 | Notched scimitar | S | curved blade with notches | 3.80 | C | new |
| O03 | Jagged blade | S | serrated edge, bone grip | 3.70 | U | new |
| O04 | Hookblade | S | hook at the tip | 3.60 | U | new |
| O05 | Bone knife | D | notched blade, bone hilt | 1.70 | C | wip* |
| O06 | Jagged dirk | D | serrated dirk | 1.80 | C | wip* |
| O07 | Tusk dagger | D | dagger from a tusk | 1.70 | U | wip* |
| O08 | Iron cleaver | A | heavy cleaver head, notched back, bone haft | 4.45 | C | wip |
| O09 | War axe | A | broad bearded head, back spike | 3.90 | U | wip |
| O10 | Skull axe | A | head with a skull relief | 3.70 | R | new |
| O11 | Spiked club | H | club with iron spikes | 3.40 | C | new |
| O12 | Iron-banded maul | H | heavy head, iron bands | 3.80 | U | new |
| O13 | Barbed spear | P | barbed head, hide wraps | 6.00 | C | new |
| O14 | Horn bow | B | crude short bow with horn tips | 4.20 | C | new |
| O15 | Totem staff | T | shaman staff with bones and a skull | 5.50 | R | new |

### Goblin (enemy) - scrap metal, cloth, crude; about 55-70% of human size

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| G01 | Scrap sword | S | uneven blade from scrap, nails and wire | 2.60 | C | wip |
| G02 | Rusty shortsword | S | corroded straight blade | 2.40 | C | wip |
| G03 | Rusty shiv | D | thin bent blade, rag grip | 1.40 | C | wip* |
| G04 | Hook knife | D | hooked blade, bone handle | 1.50 | C | wip* |
| G05 | Fang dagger | D | animal fang blade | 1.30 | U | wip* |
| G06 | Notched hatchet | A | chipped head, cord binding | 2.20 | C | hammer session |
| G07 | Kitchen cleaver | A | stolen cleaver, dented | 2.30 | C | hammer session |
| G08 | Nail club | H | club with nails | 2.40 | C | new |
| G09 | Rock hammer | H | stone head bound to a stick | 2.50 | C | new |
| G10 | Pointy-stick spear | P | sharpened stick | 4.00 | C | new |

### Bandit (enemy) - mixed gear, leather, cloth, cheap steel

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| B01 | Cutlass | S | curved blade, shell guard, wood grip | 3.50 | C | new |
| B02 | Notched shortsword | S | cheap blade with chips, wrapped grip | 3.20 | C | new |
| B03 | Duelling blade | S | slim blade, cup guard | 3.80 | U | new |
| B04 | Stiletto | D | thin triangular blade | 1.70 | C | wip* |
| B05 | Boot knife | D | short broad blade | 1.50 | C | wip* |
| B06 | Cleaving axe | A | wide cheap head, long haft, burn marks | 3.90 | C | hammer session |
| B07 | Hand axe | A | small head | 2.70 | C | hammer session |
| B08 | Cudgel | H | plain thick club | 3.00 | C | new |
| B09 | Short bow | B | plain short bow | 4.00 | C | new |
| B10 | Hunting spear | P | simple spear | 5.80 | C | new |
| B11 | Bandit broad knife | D | broad knife, not a stiletto (extra to the 100; id eldoria-weapon-dagger-bandit-v1; length per its spec) | - | C | wip* |
| B12 | Short bandit knife | D | shortened B11 (extra to the 100; id eldoria-weapon-dagger-bandit-short-v1; B11 stays as long variant) | 1.70 | C | wip* |

### Undead (enemy) - rusted iron, bone, grave cloth, cold tint

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| U01 | Rusted grave sword | S | pitted straight blade, tattered grip | 4.00 | C | wip |
| U02 | Cursed bone blade | S | blade of bone with cracks | 3.60 | U | new |
| U03 | Broken longsword | S | snapped blade, jagged break | 3.30 | C | new |
| U04 | Grave dagger | D | corroded dagger | 1.70 | C | wip* |
| U05 | Executioner's axe | A | broad flat head, long haft | 4.40 | U | hammer session |
| U06 | Rotted hatchet | A | rotten haft, rusty head | 2.80 | C | hammer session |
| U07 | Grave maul | H | stone-weighted maul | 3.80 | U | new |
| U08 | Bone club | H | club from a large bone | 3.20 | C | new |
| U09 | Wraith spear | P | thin spear with a tattered pennant | 6.00 | U | new |
| U10 | Lich staff | T | skull-topped staff | 5.80 | R | new |

### Ogre / troll (enemy) - oversized, crude

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| T01 | Tree-trunk club | H | gnarled trunk club | 8.00 | C | new |
| T02 | Giant's cleaver | A | huge slab cleaver | 7.50 | U | new |
| T03 | Boulder hammer | H | boulder bound to a log | 8.00 | U | new |
| T04 | Bone-shard sword | S | oversized crude blade | 7.00 | C | new |
| T05 | Ogre spear | P | whole sapling with a stone head | 9.00 | C | new |

### Legendary (own baked elemental look, emissive mask; generic names, no existing IP)

| # | Weapon | Type | Notes | Length | Look | State |
| - | --- | --- | --- | --- | --- | --- |
| L01 | Ember greatsword | S | blade with glowing ember cracks, flame-shaped fuller (Fire) | 4.90 | L | new |
| L02 | Tide sabre | S | wave-curved blade, pearl inlay (Water) | 3.90 | L | new |
| L03 | Frostbite axe | A | crystalline edge, pale blue steel (Frost) | 3.90 | L | new |
| L04 | Stormcaller spear | P | jagged lightning-line engraving (Storm) | 6.30 | L | new |
| L05 | Dawnlight staff | T | white-gold rays, bright head (Holy) | 5.80 | L | new |

Note: Water is not an enchant element in ITEM-SYSTEM (Fire, Frost, Storm, Venom, Holy, Shadow);
L02 is a purely visual model. The owner decides whether Water becomes an element.

## Who builds what (as of 2026-12-22; reported by the coordination session, not verified row by row)

| Weapons | Models | Pose/grip data (player R15) |
| --- | --- | --- |
| swords, axes not on the hammer session list (H08, O09, D08 built; H10, E10, D10, O10, T02 open), cleaver, this list, registry data (bows/quivers/arrows: bow session B09, E14, H14 per its own report, nothing built yet) | this session (weapon-export): H02, H03, H08, E01, E02, D01, D02, O01, G01, U01, G02, O09 and D08 built, more axes next | sword/axe on main; bow PR 95 (open) |
| daggers | dagger session, except H05/H06 (this session) and B11; all rows built locally (reported 2026-12-22, branch claude/model-dagger-8f252a head 0df6c8c, 18 specs, not Studio-tested) | PR 98 (open) |
| axes H09, E08, E09, D09, G06, G07, B06, B07, U05, U06 | hammer session (reported by the coordination session 2026-12-22, unverified here; generator tools/gen/build_axe_set.py, ids eldoria-weapon-axe-<variant>-v1); this session builds no axe with these ids | PR 99/100 data by the owners of those rows |
| hammers/maces/clubs | hammer session, 8 built (bandit-mace, dwarf-greathammer, elf-oakmace, goblin-clubhammer, human-flangedmace, human-warhammer, orc-maul, undead-gravemaul); H11/H12, T01 ogre club, U08 bone club open candidates | PR 99 (open) |
| spears/polearms | spear session, 8 built (7 peoples + dwarf halberd D13) | PR 100 (open) |
| staffs | model-staff session (PR 112, elder staff 6.0 studs, owner decision 4 vs 6 open) | PR 96 (open) |

Unowned today: all other swords/axes beyond H02 and H03, polearms beyond the 8 spears, throwing/special rows. PRs 95-100 are not merged,
so dagger/hammer/spear pose data is not on main. Uploads only with the owner's yes per batch, only to a disposable test place.

## Owner requirements that affect the models (reported by the coordination session; quotes are theirs, unverified here)

- Many variants per type so that orcs, elves, humans, bandits and other enemies have different weapons they can drop; a
  whole arsenal with different characteristics; generate in large batches (2026-12-21).
- Staffs for wizards and mages; bows, arrows and other ammunition; many weapons known from fantasy epics.
- Blender models and textures first, item wiring afterwards. 2026-12-22: the new Blender objects should be available in Roblox
  as integrated weapons; the first test is one human warhammer imported manually into a throwaway place.
- NEW (paraphrase, 2026-12-22): every arsenal weapon is a Blender object AND data-driven with different stats, shown in an
  inventory hover tooltip (damage, defence bonus for shields, condition/durability, rarity); rarity tiers; visual states:
  worn weapons rusty, legendary ones shiny with gems. A design doc by the coordination session is pending the owner's OK.
- Consequences for the models (no action yet, planned): Legendary models need emissive/gem material masks; every weapon's UV
  layout and spec should allow a rust/wear overlay or tint (record a wear mask or the material split that supports it);
  specs carry stat-relevant facts (length, one/two hands). Not implemented in the current models.
- Standing rules: players stay R15; PC first; no upload without explicit approval.

## Build plan

1. Batch 0 (running): cleaver O08 and the shared material library `tools/gen/weapon_bake_lib.py`.
   The cleaver was rejected by acceptance (pale iron, sticker-like rust, loaf-like head) and is
   being fixed.
2. Batches of about 10 weapons from one family or people, in this order (matches the melee
   session's request): dagger, hammer, spear sets first, then bow/staff sets, then the
   sword/dagger/axe variants per people. Each batch: plan check, worker, acceptance, owner overview
   (names, previews, icons, specs).
3. The Legendary five come last, after an emissive-mask test in Studio (needs the owner's upload
   approval for the test assets).
4. Realistic scale: about 10 batches. Variants of one family will be recognisably related.

Upload impact: one weapon is 1 model + 4 map images = 5 Roblox assets (6 with an emissive mask),
so 100 weapons are about 500 permanent, moderated uploads. The owner decides which weapons are
uploaded (all, only those used in the game, per batch).

## Open questions for the owner

1. Is this split (four playable peoples 15 each, enemies goblin 10 / bandit 10 / undead 10 /
   ogre 5, five legendary) what you want, and are there enemy types missing (beasts carry no weapons)?
2. Triangle budget 3000 per weapon: confirm.
3. Water as an enchant element (L02), yes or no?
4. May I run the emissive-mask test with one small test upload before the Legendary batch?
