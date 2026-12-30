# Bow set (2 bows, 1 crossbow, 3 arrows, 1 bolt, 12 quivers, local only)

Status: candidate models built locally. The v1 models are partly uploaded (see Upload state); nothing is wired into `src/` by this document except where stated. The toy-style v2 replacements were uploaded 2026-12-28 (see that section). Generator:
`tools/gen/build_bow_set.py` (one parameter table per asset id, one set of hooks per family: builder, file checks,
render shots, spec texts); the quivers have their own, see [human](#quiver-human--bandit-3-fill-levels) and
[elf](#elf-quiver-3-fill-levels), [dwarf](#dwarf-quiver-3-fill-levels) and
[orc](#orc-quiver-3-fill-levels). Specs: `assets/specs/<id>.json`.

| id | people | arsenal id | length | triangles (cap) | size x, y, z (studs) |
|---|---|---|---|---|---|
| `eldoria-weapon-bow-bandit-shortbow-v1` | bandit | B09 | 4.00 studs (1.12 m) | 1444 (1500) | 0.220, 0.717, 4.000 |
| `eldoria-weapon-bow-elf-yewrecurve-v1` | elf | E14 | 5.00 studs (1.40 m) | 1498 (1500) | 0.152, 0.749, 5.000 |
| `eldoria-weapon-crossbow-human-hunting-v1` | human | H14 | 3.00 studs (0.84 m) incl. stirrup | 1476 (1500) | 2.071, 0.482, 3.000 |

Arsenal rows taken by this set:

| Arsenal id | Working title | Asset id | State |
|---|---|---|---|
| B09 | Short bow | `eldoria-weapon-bow-bandit-shortbow-v1` | uploaded 2026-12-25, wired as code mesh, look unverified in Studio |
| E14 | Yew recurve bow | `eldoria-weapon-bow-elf-yewrecurve-v1` | uploaded 2026-12-25, wired as code mesh, look unverified in Studio |
| H14 | Hunting crossbow | `eldoria-weapon-crossbow-human-hunting-v1` | uploaded 2026-12-25, wired as code mesh, look unverified in Studio |

Upload state (2026-12-25, asset ids in `assets/catalog/roblox-landscape-asset-ids.md`): the three models above, the arrows, the bolt and the human quivers are uploaded; this supersedes the "not uploaded" remarks for them. The orc hornbow and the dwarf heavy crossbow are uploaded too, but their model files are only on branch `claude/weapon-orcbow-dwarfcrossbow` (`8f0735f1`, `d83a9e51`). All of them except the quivers are wired in `CodeWeaponMeshes.luau`.

## Bandit short bow (B09)

The short bow is a rough wooden stave with slightly recurved tips, a leather-wrapped grip, hemp bindings and a straight
hemp string between two nock grooves. The arrow-rest notch and its leather pad sit above the grip on one side only. Five
flat materials; the colours (with grain and wear variation) are carried as vertex colours.

## Elven yew recurve (E14)

A slender pale yew bow: the limbs sweep back toward the archer and curl forward again over the last 10 cm, clearly
deeper than on the short bow. A dark laminate line runs along both edges. The grip is one continuous green leather strap
wound as a real spiral; silver and green bindings sit at the limb roots, plain silver ones below the curl, and dark
carved nocks end in silver tips. The arrow shelf is cut into one side above the grip and carries a green leather pad.
The look follows the elf row of the weapon arsenal plan (pale steel, silver, green leather, pale wood) and the
`silverwood` colours in `tools/gen/common.py`. It is a new design; the older 684-triangle `GEAR-002` recurve stays
unchanged.

The string is straight between the two points where it lifts off the limbs and lies on the belly from there to the
nocks. The build aborts if the string cuts into the stave, pad, grip or bindings, or floats off the belly beyond the
lift-off.

## Human hunting crossbow (H14)

A plain hunting weapon: an oiled wooden stock with a dropped butt and steel butt plate, a leather-wrapped wrist, a
flight groove along the top and a steel prod that is lashed to the stock with leather. The prod is bent back and canted
slightly upward, so the uncocked cord string runs straight from nock to nock 1.2 mm above the stock. The lock is a horn
roller nut in two halves with a string notch, a steel plate, a trigger and a trigger guard below the stock. A horn bolt
rest closes the groove at the front, followed by a foot stirrup. It is a new design; the older 540-triangle `GEAR-006`
crossbow stays unchanged.

| Frame | Stock | Top (groove) / trigger | Prod | Status |
|---|---|---|---|---|
| Blender | Z, muzzle +Z, butt -Z | +Y / -Y | X | origin = centre of the wrist grip |
| raw FBX | muzzle +Z | +Y / -Y | X | asserted on the written file |
| rendered in Roblox | muzzle -Z | +Y / -Y | X (mirrored sign) | PREDICTED from the other weapon sets, not measured |

- If the prediction holds, the muzzle points along the Tool's forward direction and the groove up at an identity Grip.
- `ArrowNock` is the string seat of the nut (cocked position), `Muzzle` lies above the bolt rest. Both have the same x
  and y (checked by the build), so the bolt lies parallel to the stock. The string itself is modelled uncocked;
  its middle is the spec point `stringCentre`.
- Owner decisions for later: grip pitch, `gripPosZ` and the left hand (the spec point `foreGrip` is only a proposal).
- The file check covers: height < prod width < stock length, wide geometry only at the prod, mirror symmetry, groove on
  the top only, lock steel under the stock (let in by at most 1.5 mm), nut claw at the string seat, a straight string
  seated in both prod nocks and 0-3 mm above the stock, and the grip centred on the origin.

## Ammunition (3 arrows, 1 bolt)

Ammunition is not a row of the weapon arsenal, so the specs carry `arsenalId: null`. `ItemData` has one placeholder ammo
item, `Arrow` ("A plain wooden arrow for a bow."), which matches the plain arrow. No item rows were added for the others.

| id | look | length | triangles (cap) | size x, y, z (studs) | shaft radius |
|---|---|---|---|---|---|
| `eldoria-weapon-arrow-plain-v1` | ash shaft, iron leaf head, pale goose feathers with a brown cock vane, linen thread | 2.70 studs (0.756 m) | 268 (300) | 0.117, 0.101, 2.700 | 4.2 mm |
| `eldoria-weapon-arrow-war-v1` | dark stained shaft, large barbed steel head, long black fletching, red thread | 2.70 studs (0.756 m) | 288 (300) | 0.139, 0.104, 2.700 | 4.4 mm |
| `eldoria-weapon-arrow-fire-v1` | pitch-soaked cloth wrap behind a sooty bodkin point, charred shaft, singed notched fletching | 2.70 studs (0.756 m) | 288 (300) | 0.108, 0.112, 2.700 | 4.2 mm |
| `eldoria-weapon-bolt-crossbow-v1` | short oak shaft, square steel point, two horizontal leather vanes, flattened butt | 1.35 studs (0.378 m) | 232 (250) | 0.136, 0.077, 1.350 | 6.2 mm |

The fire arrow is paint only: it has no particles, glow or emission. A burning state would be a separate effect.

| Frame | Shaft | String in the nock | Vanes | Status |
|---|---|---|---|---|
| Blender | Z, tip +Z | X | arrows: cock vane +Y, then every 120 degrees; bolt: both on X | origin = nock seat |
| raw FBX | tip +Z | X | the same | asserted on the written file |
| rendered in Roblox | tip -Z | X (mirrored sign) | cock vane +Y | PREDICTED from the other weapon sets, not measured |

- The origin is the seat of the nock, the point where the string touches the arrow. With three vanes the bbox centre lies
  beside the shaft (up to 0.016 studs), and a MeshPart pivots on that centre. Use all three components of
  `fromBboxCentre` for `Nock` and `Tip` in the spec; `shaftAxis` holds the direction and a point on the axis.
- To load a bow, put `Nock` on `ArrowNock` (short bow: on `stringLevelWithRest`), aim at `Muzzle` and move the axis up by
  the shaft radius, because those points lie on top of the rest. The slot follows the string and the cock vane points
  away from the riser. The two crossbow points already lie on the bolt axis, so the bolt is not moved up.
- Every build of a projectile lays it on its weapons in this undrawn pose and aborts if any part except the bowstring is
  cut, or if the gap to the rest exceeds 1 mm. The string is left out because the crossbow string is modelled uncocked and
  crosses the bolt, and the servings of the short bow (radius 4.65 mm) and the recurve (radius 3.75 mm, slot
  half-width 1.8 mm) are wider than a nock slot. In the game the string
  therefore visibly cuts through the nock.

| Projectile | Weapon | Gap to the rest | Nearest other part |
|---|---|---|---|
| plain, fire | short bow | 0.56 mm | stave 2.36 mm |
| war | short bow | 0.59 mm | stave 2.16 mm |
| plain, fire | recurve | 0.30 mm | stave 0.58 mm |
| war | recurve | 0.31 mm | stave 0.38 mm |
| bolt | crossbow | 0.48 mm | stock 0.34 mm |

The recurve is the tight one: an arrow shaft thicker than about 4.7 mm radius would cut its riser.

### Quiver (human / bandit, 3 fill levels)

Generator: `tools/gen/build_quiver_set.py` (separate, because an accessory uses the axes of the character kits and not the
weapon axes). The human set is uploaded (2026-12-25), **not wired** into the characters or the HUD. The fill level will be chosen in
slice 3e of [RANGED-ANIMATION.md](RANGED-ANIMATION.md).

| id | arrows in the mesh | triangles (cap) | size x, y (up), z (studs) | `handleAttachmentPositionStuds` |
|---|---|---|---|---|
| `eldoria-accessory-quiver-human-empty-v1` | 0 | 500 (500) | 2.003, 1.704, 1.966 | 0.1116, -0.0577, 0.2420 |
| `eldoria-accessory-quiver-human-few-v1` | 5 | 780 (800) | 2.148, 2.114, 1.966 | 0.0392, -0.2624, 0.2420 |
| `eldoria-accessory-quiver-human-full-v1` | 12 | 1172 (1200) | 2.089, 2.136, 1.966 | 0.0688, -0.2736, 0.2420 |

A tapered ten-sided leather tube with a dark open interior, brass rim and base cap, a cord binding and one connected strap:
over the right shoulder, down the chest through a brass buckle, round the left side under the arm and back to the tube.
Without the strap the quiver is 1.59 studs high when empty and 2.04-2.06 with arrows (old `Quiver`: 1.90). At most 5
materials; the colours are vertex colours. The project budget is 4,000 triangles per accessory
([CHARACTER-PIPELINE.md](CHARACTER-PIPELINE.md)); `human.py` still enforces the older 800 on its own kit, which the full
quiver would exceed.

- **Fill rule** (absolute number of arrows, `fillRule` in the specs): 0 = empty, 1-9 = few, 10 or more = full. `maxStack`
  99 in `ItemData` is only a placeholder, so the limits do not depend on it.
- **No jump when swapping**: body and strap are bit-identical in all three meshes and share the origin
  `BodyBackAttachment`. The arrows move the centre of the bounding box, and a MeshPart pivots on that centre, so each
  variant needs its own `handleAttachmentPositionStuds` (position of the attachment inside the Handle, Roblox axes). With
  one common value the body would jump by up to 0.22 studs. The build aborts if the body differs or moves.
- **Side**: leans 20 degrees toward the character's right shoulder, for a right-handed draw. The old human `Quiver` leans
  to the left, `Elf_Quiver` to the right.
- **Torso fit** against the approximate R15 `UpperTorso` box (2 x 1 x 1.6 studs) plus 1 cm of cloth; the build aborts on a
  cut. Smallest gaps to the bare box: shoulder 15 mm, left side 16 mm, back 19 mm, front 21 mm (middle of the chest 38 mm),
  tube 36 mm. The room is meant for a jerkin: the body of `Jerkin_Leather` stays free by 7 mm.
- **Known cuts, not fixed** (measured once on the exported old accessories, not checked by the build):
  - `Jerkin_Leather`: the quiver strap cuts its skirt (20 face pairs), one of the crossed chest straps and the brass ring;
    the buckle and the loose strap end cut the ring too.
  - `Mantle_Ranger`: capelet and cloak cut the tube, rim, strap, trim and arrows.
  - `Hood_Ranger`: cuts the tube, rim and strap, and with the full quiver the arrows.
  - All three belong to the Waldlaeufer set, so the quiver does not fit that set as it is.
- **Arrow tops**: 56 triangles each, the upper 38 % of the plain arrow (nock and vanes, no head) standing in the floor of
  the opening. They are cut to the tube; a whole 2.7-stud arrow would stick out further.
- **File**: like the existing accessories, the FBX holds metres plus a -90 degree X rotation and scale 100 on the model;
  import with Mesh Scale Unit = Meter. The model carries the accessory name (`Quiver_Human_Empty`, `Quiver_Human_Few`,
  `Quiver_Human_Full`), as the old file does with `Quiver`; the MeshPart becomes `Handle` when the Accessory is built. The Roblox axes and offsets are PREDICTED from
  `chars_common.blender_to_roblox`, not measured.
- **Fallback**: the existing `Quiver` (human, `rbxassetid://76198985993728`) and `Elf_Quiver` (elf,
  `rbxassetid://77077923444182`) from `assets/catalog/roblox-asset-ids.md` stay unchanged.
- **Not checked**: anything in Studio, raised arms, hair and chest armor. On the block rig the strap runs inside
  the left arm box, because arm and torso touch.

Regenerate with the command below and `build_quiver_set.py`; `--only`, `--force` and `--hash-only` work the same way.
`--lineup [old Quiver FBX]` renders the comparison to `assets/previews/eldoria-accessory-quiver-human/`.

### Elf quiver (3 fill levels)

Same generator (`tools/gen/build_quiver_set.py`, one table per people), same file convention, fill rule and shared-body
rule as the human set. Built locally, **not uploaded, not wired** into the characters or the HUD.

| id | arrows in the mesh | triangles (cap) | size x, y (up), z (studs) | `handleAttachmentPositionStuds` |
|---|---|---|---|---|
| `eldoria-accessory-quiver-elf-empty-v1` | 0 | 472 (500) | 2.149, 1.742, 2.105 | 0.0490, -0.0972, 0.1407 |
| `eldoria-accessory-quiver-elf-few-v1` | 5 | 752 (800) | 2.160, 2.045, 2.125 | 0.0433, -0.2486, 0.1306 |
| `eldoria-accessory-quiver-elf-full-v1` | 12 | 1144 (1200) | 2.149, 2.067, 2.128 | 0.0490, -0.2598, 0.1289 |

A slim eight-sided bark tube with a straight axis, a belly, a waist and a flared mouth; silver rim and pointed silver base,
a gold band, a gold leaf with two small side leaves on the back, a dark strap with a leaf-shaped gold buckle, and arrows
with silver shafts and pale feathers (cock vane pale green). Five materials with the names and colours of the elf kit
palette. Without the strap it is 1.59 studs high when empty and 2.05-2.07 with arrows (old `Elf_Quiver`: 1.94, measured on
its git-ignored export `assets/export/handoff/elf-accessories/Elf_Quiver.fbx`). `elf.py` still enforces 900 triangles per
small accessory and 6,000 per set (5,932 used) on its own kit; the full quiver would exceed both.

- **Depth and radius are measured, not styled.** Every build loads the real `Elf_Cloak`, `Elf_Hair_Long`, `Elf_Tunic`,
  `Elf_Mantle`, `Elf_Pauldron_R`, `Elf_Belt` and `Elf_Bracer_L` read-only from
  `assets/source/eldoria-characters-elf-v2.blend` and aborts if tube, trim or arrows come closer than 5 mm to any of them.
  The old position (centre y 1.08, radius 0.22) cuts the hair sheet. That case is also the control: if it does not cut,
  the build stops, because the check would be blind. `--sweep` prints distance over depth and size:

  | tube radius (belly) | y 1.08 | y 1.12 | y 1.14 | y 1.16 | smallest y with 5 mm (0.01 steps) |
  |---|---|---|---|---|---|
  | 0.200 | cut | 7.2 mm | 12.5 mm | 17.6 mm | 1.12 |
  | **0.206** | cut | 4.9 mm | **10.2 mm** | 15.6 mm | 1.13 |
  | 0.220 | cut | cut | 4.8 mm | 10.1 mm | 1.15 |

  Chosen: centre (-0.30, 1.14, 3.20), radius 0.206 at the belly and 0.262 at the mouth.
- **Smallest distances of tube, trim and arrows** (full variant): hair sheet 10.2 mm (rim), tunic shell 10.8 mm (rim; the
  shell has thin points behind the neck), hair tips 14.6 mm, cloak collar 19.9 mm, cloak emblem 35.9 mm (base), cloak panel
  47.4 mm, cloak pins 55.5 mm, rest of the hair 58.4 mm, belt and tunic flaps over 90 mm, right pauldron 120 mm.
- **Strap**: lies on the tunic and under the cloak, over the right shoulder between tunic and hair, and passes below the
  hanging mantle leaves. It does not cut the tunic, but the gap is only 1.1 mm (trims) to 1.5 mm (shell). The distance to
  the bare R15 `UpperTorso` box is at least 16.6 mm (at least 10 mm is required), the tube is 103 mm away.
- **Known cuts, not fixed** (every build measures them; any other cut aborts):
  - `Elf_Cloak`: both lugs go through the cloak panel (the tube hangs outside, the strap inside), and the strap cuts the
    lower edge of the cloak collar by about 0.013 studs.
  - `Elf_Mantle`: the strap cuts the leaf on the right shoulder by about 0.02 studs.
  - `Elf_Bracer_L`: with the arm hanging down the strap runs through the inside of the cuff by about 0.025 studs.
- **Side**: leans 20 degrees toward the right shoulder, like the old `Elf_Quiver`.
- **No jump when swapping**: body and strap are bit-identical in the three elf meshes; with one common offset they would
  jump by up to 0.16 studs, so use the value of each variant.
- **Fallback**: `Elf_Quiver` (`rbxassetid://77077923444182`) stays unchanged.
- **Not checked**: anything in Studio, animation, raised arms, a swinging cloak or hair, `Elf_Ears`, `Elf_Circlet` and the
  boots. The tube stands about 0.2 studs off the cloak, so the two lugs are visible from the side.

Lineup: `--people elf --lineup [old Elf_Quiver FBX]`, written to `assets/previews/eldoria-accessory-quiver-elf/`.

### Dwarf and orc quivers: what they share

Same generator (`tools/gen/build_quiver_set.py`, one table per people), same file convention, fill rule and shared-body rule
as the human and elf sets. Built locally: **not imported in Studio, not uploaded, not placed, not walk-tested**, and not
wired into the characters or the HUD. Neither kit had a quiver before, so there is no old model to compare with and no
fallback asset (`fallback.accessory` is `null` in the specs).

- **Measured frame.** The worn kit pieces are placed at the attachments of `assets/specs/r15-reference-rig.json`, joined by
  the `*RigAttachment`s, not at the approximate table of `chars_common.py`. `BodyBackAttachment` stays the origin, but the
  torso top is 1.061 studs above it instead of 0.8, so neck, shoulder and head pieces sit 0.21 to 0.26 studs higher. The
  human and elf sets still use the old frame and are unchanged.
- **Girth strap.** Head, collar and pauldrons leave no room for a strap over the shoulder. The strap therefore runs round
  the chest under both arms, between bracers and pauldrons, and holds a carrier plate on the back; two lugs carry the tube.
  On the block rig it lies inside both arm boxes, because arms and torso touch.
- **Fit check.** Every build loads the real kit `.blend` read-only (all pieces except the boots) and aborts if tube, trim or
  arrows come closer than 5 mm, or if a strap part cuts anything that is not listed as known. Both lists of known cuts are
  **empty**: nothing cuts at rest pose and scale 1.0.
- **Positive control** (the build stops if it fails): a tube pushed into the kit must cut it, and a small box at the height
  a shoulder or neck piece only reaches in the measured frame must cut that piece, while the same box must be free if the
  piece sat in the approximate frame.
- **Unscaled.** Both sets are built at scale 1.0, as `orc.py` builds its kit. `EldoriaRaceSystem` scales the orc at runtime
  (`BODY_SCALES`: width 1.25, depth 1.15, height 1.1, head 0.92); the dwarf has no entry. How the non-uniform orc scale
  acts on quiver and kit, and how head pieces shift against the torso-mounted quiver, is **not verified**.
- **Materials.** At most 5 per model. Amber, ember, stone grey and bare iron patches are vertex paint only, no extra
  material and no glow.
- **Files.** `.blend` and spec are tracked; FBX (`assets/export/handoff/<id>/`) and previews (`assets/previews/<id>/`) are
  git-ignored, as for the elf set.

### Dwarf quiver (3 fill levels)

| id | arrows in the mesh | triangles (cap) | size x, y (up), z (studs) | `handleAttachmentPositionStuds` |
|---|---|---|---|---|
| `eldoria-accessory-quiver-dwarf-empty-v1` | 0 | 2220 (2300) | 2.264, 1.536, 2.127 | 0.0000, 0.0817, 0.1345 |
| `eldoria-accessory-quiver-dwarf-few-v1` | 5 | 2500 (2600) | 2.264, 1.948, 2.127 | 0.0000, -0.1241, 0.1345 |
| `eldoria-accessory-quiver-dwarf-full-v1` | 12 | 2892 (3000) | 2.264, 1.981, 2.127 | 0.0000, -0.1408, 0.1345 |

A stout twelve-sided iron tube with riveted bronze rim, bands and base, four iron ribs, a bronze-framed stone plate with the
amber rune of the kit, an iron carrier plate, a broad leather strap with a bronze buckle, and thick arrows with iron nocks
and an amber cock vane. Without the strap it is 1.54 studs high when empty and 1.95-1.98 with arrows.

- **Side**: leans 16 degrees toward the right shoulder; the tops stay between hair, helmet and right pauldron.
- **Smallest distances of tube, trim and arrows** (full variant): belt 13.1 mm (base), back ridge 23.4 mm (rim rivets),
  cuirass shell 35.3 mm, mail skirt 41.4 mm, cuirass bands 42.8 mm, right pauldron 62.2 mm, hair under the helmet 69.9 mm;
  everything else over 150 mm.
- **Strap and carrier**: cuirass shell 3.9 mm, beard 4.2 mm (the strap passes behind it), front ribs 4.8 mm, back ridge
  5.0 mm (the carrier bridges it), beard braids 11.1 mm, pauldrons and bracers over 26 mm. Bare torso 25.8 mm.
- **Known cuts**: none.
- **Control**: the tube probe cuts the back ridge (29 face pairs), the frame probe the right pauldron (15; 0 in the
  approximate frame).
- **Not checked**: anything in Studio, animation, raised arms, a turned head, the boots.

### Orc quiver (3 fill levels)

| id | arrows in the mesh | triangles (cap) | size x, y (up), z (studs) | `handleAttachmentPositionStuds` |
|---|---|---|---|---|
| `eldoria-accessory-quiver-orc-empty-v1` | 0 | 2776 (2900) | 2.252, 1.688, 2.530 | 0.0000, 0.2334, -0.0055 |
| `eldoria-accessory-quiver-orc-few-v1` | 5 | 3056 (3200) | 2.252, 2.087, 2.583 | 0.0000, 0.0335, -0.0319 |
| `eldoria-accessory-quiver-orc-full-v1` | 12 | 3448 (3600) | 2.252, 2.121, 2.581 | 0.0000, 0.0168, -0.0312 |

A sagging, rounded hide sack with a bone rim, a fur ruff, two rusted hoops with iron studs, four rib bones, a claw at the
foot, a stitched seam and a small horned skull with ember-painted eyes; a hide pad and a rawhide strap with a bone toggle
carry it. The arrows have ragged vanes and a dark red cock vane. Without the strap it is 1.69 studs high when empty and
2.09-2.12 with arrows.

- **Side**: leans 12 degrees toward the right shoulder and tips 11 degrees backwards. It hangs left of the middle, because
  the braid hangs on the right, and the tip lets the arrows clear the fur collar.
- **Smallest distances of tube, trim and arrows** (full variant): fur collar 44.1 mm (arrow vane), harness straps 56.9 mm,
  belt 64.4 mm, braid 65.9 mm, harness vest 77.9 mm, war kilt 79.3 mm; everything else over 145 mm, iron pauldron 227.7 mm.
- **Strap and carrier**: harness vest 2.4 mm, harness straps 3.6 mm, braid 7.0 mm, bracer cuffs 11.5 mm, shoulder fur
  12.7 mm, skull boss 17.2 mm (the strap sags below it). Bare torso 27.7 mm.
- **Known cuts**: none. Braid, fur collar and iron pauldron are avoided by place, lean and tip.
- **Control**: the tube probe cuts the fur collar (42 face pairs), the frame probe as well (1; 0 in the approximate frame).
- **Not checked**: anything in Studio, the runtime scale, animation, raised arms, a swinging braid, the custom orc body
  meshes, the boots. The tube stands about 0.4 studs off the torso, so the two lugs are visible from the side.

Lineups: `--people dwarf --lineup` and `--people orc --lineup`, written to `assets/previews/eldoria-accessory-quiver-dwarf/`
and `assets/previews/eldoria-accessory-quiver-orc/`.

## Toy-style v2 replacements (3 bows, 2 crossbows)

Status: candidates built locally; the five FBX were uploaded 2026-12-28 (moderation Approved, ids in `assets/catalog/roblox-weapon-toy-ids.md`) and viewed in Studio, **not wired, not walk-tested**. Own driver
`tools/gen/traced_ranged/build_traced_ranged.py` (geometry kit `rlib.py`, tables `bows.py`, `crossbows.py`, renders
`render_ranged.py`); it reuses Painter, lathe, build_blend, export_fbx and colour_gate of `tools/gen/traced_lib.py` and
changes nothing there. Reworked on 2026-12-28 after a review found the first version far from the drawings: now redrawn
after the owner's private weapons-race-kit sheet (short, thick C-shaped bows with gold fittings, compact crossbows with
thick dark prods, gold end caps and short thick stocks; painted orange-brown gradients) in the traced toy style. The
sheet was cropped and compared by eye (side by side, kept outside the repo); no pixel is used and the build never reads it.
No arsenalId. The v1 meshes and sidecars above stay unchanged.

Provenance per weapon (constant in the weapon's table, written to the spec key `provenance`):

| id | drawing followed |
|---|---|
| bandit shortbow | sheet row Menschen, the human bow (the sheet has no bandit row): same C shape and silver clamp, hemp wraps added; the nearest drawing, not a bandit drawing |
| elf yew bow | row Elfen, the elf bow (all-gold amber C bow, small gold knobs at the tips and joints) |
| orc horn bow | row Orks, the orc bow (thick C bow, wide gold wrap, round knob tips); the sheet shows no skull, so none is built (the bone toggle at the grip end is kept) |
| human hunting crossbow | row Menschen, the human crossbow (short thick stock, thick straight dark prod, gold end caps, silver butt cap and lock plate) |
| dwarf heavy crossbow | row Zwerge, the dwarf crossbow (heavier dark prod, gold end blocks, bronze butt cap); the rune plates with amber inlay are not on the sheet and are kept from the first design |

| id | replaces | triangles | size x, y, z (studs, raw FBX axes) | wiring numbers |
|---|---|---|---|---|
| `eldoria-weapon-toy-bandit-shortbow-v2` | `Shortbow` | 1984 | 0.2768, 0.8288, 3.3724 | position (-0.0188, 0, 0.3006), stringZ 0.715, stringLength 3.1276 |
| `eldoria-weapon-toy-elf-yew-bow-v2` | `BowElfYew` | 1904 | 0.2554, 0.8637, 3.8767 | position (-0.0188, 0, 0.3283), stringZ 0.7601, stringLength 3.6948 |
| `eldoria-weapon-toy-orc-horn-bow-v2` | `BowOrcHorn` | 2140 | 0.3018, 0.8976, 3.4908 | position (-0.0205, 0, 0.3248), stringZ 0.7736, stringLength 3.2234 |
| `eldoria-weapon-toy-human-hunting-crossbow-v2` | `HuntingCrossbow` | 1800 | 2.6762, 0.5265, 2.2782 | gripPosY 0.038, gripPosZ 0.411 |
| `eldoria-weapon-toy-dwarf-heavy-crossbow-v2` | `CrossbowDwarfHeavy` | 2076 | 3.014, 0.5947, 2.5496 | gripPosY 0.04, gripPosZ 0.453 |

Shape changes against the first v2: the bows are now circular-arc C shapes (depth of the limb centre line to the string
line about 0.2 of the length, limbs 15-25 % thicker, no S-curve or recurve), 3.4-3.9 studs long instead of 4.0-5.0, with the
string points on the gold tip knobs (the last ring of the limb, a 12-sided tube so that the ring has a belly pole). The
crossbows have stocks of 0.64-0.71 m (before 0.80-0.87 m) and prods 0.75-0.84 m wide, so the prod is about 1.2 times the
stock length, as on the sheet; the grip origin and the gated orientation are unchanged. Because the stock is shorter, the
flight-groove check is made at z = 130 mm (human) and 145 mm (dwarf), where a stock section exists. Known deviations from the
drawings: the drawings are 3/4 views with a slightly asymmetric C (the gate demands symmetric limbs), the crossbow prods are
only slightly curved with a straight string above the rails (the gates demand a straight uncocked string), and the sheet's
silver lock plates and gold frame lines are simplified to plates and bands.

Each spec (`assets/specs/<id>.json`, key `wiring`) holds the full replacement of the `CodeWeaponMeshes.luau` entry
(size, expectedMeshSize in raw cm). Formula, from the raw FBX bbox centre (c, studs): bows `position = (cx, cz, -cy)`
because `buildMeshBow` sets the mesh CFrame to `Handle * fromMatrix(position, (-1,0,0), (0,0,-1), (0,-1,0))` and a
MeshPart pivots on its bbox centre; `stringZ = -y` and `stringLength = 2 z` of the string points; crossbows
`gripPosY = -cy`, `gripPosZ = +cz`. Control (run before every build, stored in the spec): applied to the v1 meshes it gives
position (-0.0079, 0, 0.2683) against the table's (-0.008, 0, 0.2683), stringZ 0.6011 (0.6012), stringLength 3.72, and
gripPosY/Z 0.068 / 0.41 for the v1 hunting crossbow, within 0.0006 studs. The v1 elf yew entry in the table
(position z 0.2721, size y 0.7318) differs from its spec (0.281, 0.749); it was not used as control.

Asserted on the written FBX (raw axes, mm): bows - upper tip +Z, the arrow shelf is the only geometry on -X (above the
grip), string and belly on -Y; the string points (x = 0, y = -stringZ, z = +/-stringLength/2) are real vertices (within
0.001 mm) at the tip knobs, and no vertex lies more than 1 mm behind the string line between them (0 cuts; the lowest vertex between
the points lies 0.0 mm (yew, horn) and 2.1 mm (shortbow) above the string line, as recorded in each spec). There is no string in the bow meshes. Crossbows - muzzle +Z (prod and
stirrup at the front), flight groove open on +Y between two rails, prod along X; the modelled uncocked string is straight,
spans the prod nocks and clears the rails by 2.4-3.2 mm. All renders and the 1 mm checks are of the Blender/FBX files;
Roblox-rendered axes stay PREDICTED. Not measured: how the shorter bows and crossbows sit in a hand or on a character in
Studio. Regenerate: `blender --background --factory-startup --disable-autoexec
--python-exit-code 1 --python tools/gen/traced_ranged/build_traced_ranged.py -- --only <id> [--force]`; `--hash-only`
compares the mesh hash, `--control` prints the formula control. Overview: `assets/previews/ranged-overview.png`
(local, git-ignored; render with an absolute output path).

## Axes of the bows

| Frame | Limbs | String / arrow | Arrow rest | Status |
|---|---|---|---|---|
| Blender | Z, upper tip +Z | string -Y, arrow toward +Y | -X (left for a right-handed archer) | origin = grip centre |
| raw FBX | upper tip +Z | string -Y | -X | asserted on the written file |
| rendered in Roblox | upper tip -Z | string -Y | +X | PREDICTED from the other weapon sets, not measured |

- The FBX is in cm (1 stud = 28 cm): an unscaled import is 28x too large.
- `ArrowNock` (point on the string) and `Muzzle` (arrow rest) are empties in the `.blend` and are not in the FBX. Their
  offsets are in the spec under `attachments`; use `fromBboxCentre` for an Attachment, because a MeshPart pivots on its
  box centre.
- Recurve: `ArrowNock` is already level with `Muzzle` (the build checks it), so the arrow is level. `stringCentre` in
  the spec is the point opposite the grip. The arrow is level in height but yaws about 2.8 degrees sideways (0.032 studs
  over 0.653 studs), as is normal for a side shelf. Triangle count is 1498 of 1500, so no headroom is left; the arsenal
  plan proposes a 3000 cap (unconfirmed).
- Short bow: `ArrowNock` is the string centre. The rest lies 0.262 studs above the string centre, so an arrow from
  `ArrowNock` to `Muzzle` would tilt upward by about 23.5 degrees (atan(0.262 / 0.601)). Recommendation: put `ArrowNock`
  at the spec point `stringLevelWithRest` for a level arrow.

## Regenerate

From the repository root (built with Blender 5.3.1; `mise.toml` pins 5.2.5):

```
PYTHONDONTWRITEBYTECODE=1 "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/build_bow_set.py -- --only <id> --force
```

Without `--force` an existing `.blend` or spec is not overwritten, and `--force` is only accepted together with
`--only`. `--hash-only` rebuilds in memory and compares the mesh hash with the spec. Every build reads its FBX back and
checks the model count, transforms, size, triangle count and colours; for bows also the side of the string and the
arrow rest, including that the shelf is cut into one side and one limb only (crossbow checks: see H14 above).
For ammunition it checks the pointed tip, the straight shaft, the number, spacing and rear position of the vanes, the Z
range of every material, the open nock slot and the fit on the weapons. FBX and previews go to the git-ignored
`assets/export/handoff/<id>/` and `assets/previews/<id>/`.

## Limits

- Ammunition: the drawn pose, the release past the rest and the look in flight are not checked.
- No UV map, texture bake, textured FBX or icon. A later bake needs UVs first.
- The string is part of the single mesh, so it cannot be drawn or animated. The arrows and the bolt are
  separate meshes.
- The crossbow is one rigid mesh in the uncocked state: nut, trigger and prod do not move.
- Uploaded 2026-12-28 and only viewed in Studio; scale, orientation, pivot, attachments, vertex colours and grip fit are not verified.

## Next steps (owner)

1. Review the previews. (The five v2 FBX were uploaded 2026-12-28 with the owner's approval; any other bow-set file still needs it, only into a disposable test place.)
2. Upload files only from the owner upload folder `Documents\EldoriaUpload\`.
3. Check in Studio that the size matches the table, for the bows the upper tip points to -Z and the string to -Y,
   for the crossbow the muzzle points to -Z and the groove to +Y, and for arrows and the bolt the tip points to -Z.
   Report a mismatch instead of rotating the part.
4. Item, grip and attachment data follow after that check; see [RANGED-ANIMATION.md](RANGED-ANIMATION.md).
