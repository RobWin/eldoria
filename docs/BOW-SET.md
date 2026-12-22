# Bow set (2 bows, 1 crossbow, 3 arrows, 1 bolt, local only)

Status: candidate models built locally. Nothing is uploaded, imported in Studio or wired into `src/`. Generator:
`tools/gen/build_bow_set.py` (one parameter table per asset id, one set of hooks per family: builder, file checks,
render shots, spec texts). Specs: `assets/specs/<id>.json`.

| id | people | arsenal id | length | triangles (cap) | size x, y, z (studs) |
|---|---|---|---|---|---|
| `eldoria-weapon-bow-bandit-shortbow-v1` | bandit | B09 | 4.00 studs (1.12 m) | 1444 (1500) | 0.220, 0.717, 4.000 |
| `eldoria-weapon-bow-elf-yewrecurve-v1` | elf | E14 | 5.00 studs (1.40 m) | 1498 (1500) | 0.152, 0.749, 5.000 |
| `eldoria-weapon-crossbow-human-hunting-v1` | human | H14 | 3.00 studs (0.84 m) incl. stirrup | 1476 (1500) | 2.071, 0.482, 3.000 |

Arsenal rows taken by this set:

| Arsenal id | Working title | Asset id | State |
|---|---|---|---|
| B09 | Short bow | `eldoria-weapon-bow-bandit-shortbow-v1` | built locally, not uploaded |
| E14 | Yew recurve bow | `eldoria-weapon-bow-elf-yewrecurve-v1` | built locally, not uploaded |
| H14 | Hunting crossbow | `eldoria-weapon-crossbow-human-hunting-v1` | built locally, not uploaded |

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

### Quiver

There is no quiver model in this set. The existing accessories are used: `Quiver` (human,
`rbxassetid://76198985993728`) and `Elf_Quiver` (elf, `rbxassetid://77077923444182`), listed in
`assets/catalog/roblox-asset-ids.md` and in the specs `characters-human-v2.json` and `characters-elf-v2.json`.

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
- Nothing is verified in Studio: scale, orientation, pivot, attachments, vertex colours and grip fit.

## Next steps (owner)

1. Review the previews. Upload only with the owner's approval, and only into a disposable test place.
2. For that test, copy the FBX to the owner upload folder `Documents\EldoriaUpload\weapons\bows\` (not done yet).
3. Check in Studio that the size matches the table, for the bows the upper tip points to -Z and the string to -Y,
   for the crossbow the muzzle points to -Z and the groove to +Y, and for arrows and the bolt the tip points to -Z.
   Report a mismatch instead of rotating the part.
4. Item, grip and attachment data follow after that check; see [RANGED-ANIMATION.md](RANGED-ANIMATION.md).
