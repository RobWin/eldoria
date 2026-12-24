# Human caster kit, slices 1 and 2a (men only)

Kit id `characters-human-casters-v1`. Draft art, **nothing verified in Studio**. A seeded, composable kit of human casters built on the existing composer (`tools/human-compose.mjs`, unchanged) and the dark sorcerer pieces of `characters-human-mage-v1` (see `docs/BOSS-MAGE-HUMAN.md`). Slice 1 added no pieces and no `Caster_` duplicates (the only extra mesh is `Mage_Beard_LongMoustache`, beard and moustache merged, because a beard option is one mesh). Slice 2a adds five mage pieces for a grey old wizard in an original design: `Hat_Wizard`, `Robe_Plain_Torso`, `Robe_Plain_Skirt`, `Sleeve_Bell_Left/Right` (26 pieces in the mage kit, no new joints, no cloak work).

## Files

- Generator `tools/gen/characters/human_mage.py`: a write run also writes the spec `assets/specs/characters-human-casters-v1.json`; `--recipes FILE --render DIR` renders composed casters (no QA) to `DIR/casters/`; `--export DIR` also writes the merged beard to `DIR/casters/`.
- Manifest `assets/characters/human-casters.manifest.json`, parts file `assets/characters/human-casters.parts.json` (generated), wrapper `tools/caster-compose.mjs`, tests `tests/caster-compose.test.mjs`, sidecar `assets/catalog/models/characters-human-casters-v1.json`.

## Schema mapping (docs/CHARACTER-VARIANTS.md, "Part schema")

The spec has the shape of `characters-human-people-v1`: `meshes[]` (name, r15Part, sizeStuds, centre, triangles), `fits.male` (piece to mesh), `headFits.man`, `triangles` by mesh name including the base `Human_*` limbs and `Human_Head` (plain head), `qa` per body type, `unverified`. The mage spec `pieces` is the manifest `baseSpec` (materials). Slots: `top robe-long` (Robe_Torso, Robe_Skirt), `sleeves drape`, `legwear under-robe`, `outer` none / over-sleeves / cloak-ragged, the last two only on `top.robe-long` (`tops`; the composer has no hat or outer exclusion, so the cloak and over-sleeves are not offered on the bell sleeves; the cloak carries the over-sleeves so one recolour covers both), `top` robe-long / **simple-long** (Robe_Plain_Torso, Robe_Plain_Skirt: the same cut and slit without wine hem, placket, cords or runes, one cloth colour; its sleeves are `sleeves.simple-long-bell` = Sleeve_Upper + Sleeve_Bell, a wide open bell that widens to 0.30 studs beyond the forearm, hem lifted at the front so the hand stays free), `hat` none / cowl / **wizard-pointed** (Hat_Wizard: tall cone 0.5 m above the band that bends back and sags at the tip, dented in front, over a wide soft irregular brim: front turned up, sides sag, back kept clear of the cloak collar; band 0.40 studs above the head origin, 0.07 above the white brows), `belt` sash / none, `footwear slippers`, `hair` none / Hair_Sides, `beard` none / Long / LongMoustache (ids keep the piece name case), brows `Mage_Brows_White` as a family addon (always worn). `arms`, `mask`, `pouch`, `face` (plain) and `injury` (none) have one option. Skin tones: the five body tones plus `aged`. White is a dye, not a second robe: `Pale` (214,210,198) is a palette colour of the simple robe (also Charcoal, Soot, Slate, Mist, Linen); the pointed hat is dyed from Ash (Ash, Mist, Slate, Charcoal, Soot, Navy, Plum). Recolours (palette only, not in the mesh hash): robe, hood Charcoal; under-robe Soot; cloak and over-sleeves Ash; colours Slate, Plum, Moss, Umber, Navy, Mist, Linen.

## Compose

```
node tools/caster-compose.mjs compose --seed 1 --count 8 --out recipes.json
node tools/caster-compose.mjs select --pick body.tall --pick skin.aged --pick hairColour.black --pick face.plain --pick top.robe-long --pick sleeves.robe-long-drape --pick legwear.under-robe --pick outer.cloak-ragged --pick hat.cowl --pick beard.LongMoustache --pick hair.Hair_Sides --pick footwear.slippers --pick belt.sash --colour outer=Moss
node tools/caster-compose.mjs stats --count 1000
node tools/caster-compose.mjs parts [--check]
blender ... --python tools/gen/characters/human_mage.py -- --recipes recipes.json --render assets/previews/characters-human-casters-v1
```
Roles (weights in the manifest): apprentice (often bare-headed, no beard, plain robe), wandering-mage, dark-sorcerer (aged skin, cowl and cloak), archmage-boss (always tall, aged, cowl, cloak, LongMoustache, side hair, sash), **wise-wanderer** (simple robe with bell sleeves, pointed hat, no outer, Long or LongMoustache beard, side hair, mostly no sash). The new options have weight 0 in the four old roles (an unlisted weight would default to 1). Roles cannot weight colours (the composer draws each dye uniformly from the option's colour list) and the beards are white only, so a wise-wanderer is grey or white only through the colour lists of its robe and hat (the robe list also holds Charcoal and Soot, so a dark old wizard is possible); `select --colour top=Pale --colour hat=Ash` picks the pale wizard. No colour weighting was invented.

## Bodies, measured

Each of the six male body types runs the full mage gates (hem above soles, bare-skin rays in six poses, clearance and two-way contact between pieces, staff, hand cover, face visibility, silhouette) once per VALID loadout: 24 of them (robe-long x 3 outers x 3 hats x 2 belts = 18, simple-long x outer none x 3 hats x 2 belts = 6; beard, moustache, side hair and brows worn in all). Earlier the gates wore every piece at once, which with two hats or two robes proves nothing. Gates skip pieces that are not worn. The crown-width gate (0.12 m, no point) stays COWL-ONLY: a pointed hat is a point by design, its own checks are clearance and two-way contact against cloak, robe, sleeves, hair and beard in neutral, nod and turn, the face-visibility gates with the hat as blocker, the staff gap, and a brim width limit of 0.70 m. Only passing types are in the manifest.

| Body | Result | Reason |
| --- | --- | --- |
| tall | pass (24 loadouts) | fitted body; height 1.788 m with the cowl (1.959 m with the pointed hat), shoulders 0.881 m |
| thin | pass (24 loadouts) | height 1.621 m (1.789 m with the hat), shoulders 0.650 m, hem 0.027 m above the soles |
| reference | FAIL (60 errors) | also Sleeve_Bell vertices inside the simple skirt and under-robe (relaxed); beard vertices inside the cloak (nod 1, turn 1) and inside Sleeve_Upper_Right (neutral 2), 1 cloak vertex inside Sleeve_Upper_Right (carry); before the seam fix it failed with 1 beard vertex in nod and 1 in turn (2 clearance hits) |
| lean | FAIL (42) | also 1 Sleeve_Bell vertex inside the simple skirt or under-robe (relaxed); 1 beard vertex inside the cloak (turn) and 1 inside Sleeve_Upper_Right (nod) |
| strong | FAIL (69) | also Sleeve_Bell vertices inside the sash (relaxed, carry); beard vertices inside the cloak (3 to 8) and inside Sleeve_Upper_Right (nod 2), right over-sleeve crosses the cloak (bent), cloak shoulder ledge 0.073 m |
| short | FAIL (69) | also Sleeve_Bell vertices inside the simple skirt and sash; staff foot 0.086 m below the ground in the neutral pose, 1 beard vertex inside Sleeve_Upper_Right (nod) |

Shoulder-top seam: earlier measurements of this table (and PR #253's branch, which has the older geometry) had a bare-skin slit of about 1.4 x 5.6 cm per side at the shoulder tops of every body and variant (top-down rays, tall: standing 70, relaxed 11, bent 19, carry 35, hold 36, cast 3). The Sleeve_Upper cap now covers the skin dome (see `docs/BOSS-MAGE-HUMAN.md`, "Shoulder-top seam"): 0 bare rays in all six poses at step 0.02 on all six bodies. tall and thin still pass every gate; the other four still fail. The raised sleeve cap is itself a cause of some of the failures: it pushed beard and cloak vertices into Sleeve_Upper_Right on reference, lean, short and strong (clearance hits on reference 2 -> 5), see the table; a 0.02 lift would have failed tall as well (see the doc). Staff foot and cloak ledge are older failures. The generator writes the gated loadout names (`qa.<body>.loadoutNames`) and a test compares them with the manifest options both ways.

Failures are recorded, not fixed or relaxed. The staff gates are mage gates: composed casters carry no staff. The new pieces pass on tall and thin in all their loadouts (the hat is gated against beard, cloak and the face views; no gate checks hat against hair or brows, a measurement showed 0 overlaps on tall and thin; hat-to-cloak gap at most 3.9 cm tall and 4.9 cm thin in neutral and turn, 8.2 and 7.9 cm in nod; hat to hair 1.5 cm; brim 0.576 m wide on tall; hand cover of the bell sleeves 0 percent; face visibility minima over all loadouts are tall 87.8 / 77.5 / 81.9 / 74.8 percent (front, left 30, right 30, 15 above; gates 80, 75, 75, 65), the worst case is the cowl, the hat's own worst case on tall is 78.8 percent from 15 degrees above in the nod (a first hat with a flat front brim failed this at 62 percent and 74.8 percent at left 30 in the turn; the front brim is now turned up); staff gap to the head set at least 0.165 m, it was 0.211 m with the cowl only, gate 0.02). On the four failing bodies the hat itself adds no error, the bell sleeve does (see the table).

## Budgets

Character limit 24,000 (manifest `maxTriangles`, as the people kit). The budget counts what is WORN: the heaviest valid loadout (robe-long, cloak, cowl, sash) is 8,702 mage triangles (limit 8,800, unchanged; with the pointed hat the same loadout is 8,664). The sum of all 26 meshes is 11,434 and is above the cap by design, because no loadout wears them all. New pieces: Hat_Wizard 792, Robe_Plain_Torso 640, Robe_Plain_Skirt 628, Sleeve_Bell 336 each; the lightest-to-heaviest simple loadouts are 4,884 to 6,026. Body with plain head 12,940, so the heaviest caster is 21,642 and the limit is never reached; `dropOrder` (belt) exists only for the schema. The old mage limit of 20,000 no longer held on the #261 body (21,642) and was raised.

## How much variety (honest)

Counted from the manifest: 2 bodies x 2 hair x 3 beard x 2 belt x (robe-long: 3 outer x 3 hat, simple-long: 1 outer x 3 hat) = **288 distinct mesh sets**; 1,000 seeds produce 112 of them. With 6 skin tones and the recolours the manifest allows 838,080 colour variants, 967 of 1,000 seeds look different, but that is mostly colour on the same silhouette. All casters share one face, two robe cuts, one pair of slippers, white hair, white brows and white beard.

## Weaknesses

- Two robes, one head, one face; 288 shapes. It reads as one old wizard in different colours. The simple robe differs from the long robe mainly by trim and sleeves (same torso and skirt cut, one cloth colour), and the hat is one hat with one dent: see the honest look notes in `docs/BOSS-MAGE-HUMAN.md`.
- White heavy brows and white hair are always worn or fixed: apprentices look like bald young men with an old man's brows. Hair colour is a single option because the pieces carry their own.
- Under-robe and robe are recoloured independently; the trim, lining and belt stay the same.
- Rigid cloth on rigid parts (see the mage weaknesses); only the checked poses are clip-free.
- Only 2 of 6 body types pass; the four failures are beard, sleeve cap, staff foot and cloak ledge issues (table above); none is repaired.
- Previews were judged by eye on one contact sheet of 7 casters (front, three-quarter, side, back).

## Planned slices (not built)

Female and heavy bodies, other races, new robe cuts and heads, a second hat shape (floppy or wide-brimmed), fixing the failing body types, staff as a part.

## NOT verified

Studio import, welding, body scaling, animations, FBX vertex colours, Roblox limits, the composer on a live server. `docs/CHARACTER-VARIANTS.md` is not updated (a note is for the PR owner).
