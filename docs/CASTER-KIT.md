# Human caster kit, slice 1 (men only)

Kit id `characters-human-casters-v1`. Draft art, **nothing verified in Studio**. A seeded, composable kit of human casters built on the existing composer (`tools/human-compose.mjs`, unchanged) and the dark sorcerer pieces of `characters-human-mage-v1` (see `docs/BOSS-MAGE-HUMAN.md`). No new pieces and no `Caster_` duplicates: the only extra mesh is `Mage_Beard_LongMoustache` (beard and moustache merged, because a beard option is one mesh).

## Files

- Generator `tools/gen/characters/human_mage.py`: a write run also writes the spec `assets/specs/characters-human-casters-v1.json`; `--recipes FILE --render DIR` renders composed casters (no QA) to `DIR/casters/`; `--export DIR` also writes the merged beard to `DIR/casters/`.
- Manifest `assets/characters/human-casters.manifest.json`, parts file `assets/characters/human-casters.parts.json` (generated), wrapper `tools/caster-compose.mjs`, tests `tests/caster-compose.test.mjs`, sidecar `assets/catalog/models/characters-human-casters-v1.json`.

## Schema mapping (docs/CHARACTER-VARIANTS.md, "Part schema")

The spec has the shape of `characters-human-people-v1`: `meshes[]` (name, r15Part, sizeStuds, centre, triangles), `fits.male` (piece to mesh), `headFits.man`, `triangles` by mesh name including the base `Human_*` limbs and `Human_Head` (plain head), `qa` per body type, `unverified`. The mage spec `pieces` is the manifest `baseSpec` (materials). Slots: `top robe-long` (Robe_Torso, Robe_Skirt), `sleeves drape`, `legwear under-robe`, `outer` none / over-sleeves / cloak-ragged (the cloak carries the over-sleeves so one recolour covers both), `hat` none / cowl, `belt` sash / none, `footwear slippers`, `hair` none / Hair_Sides, `beard` none / Long / LongMoustache (ids keep the piece name case), brows `Mage_Brows_White` as a family addon (always worn). `arms`, `mask`, `pouch`, `face` (plain) and `injury` (none) have one option. Skin tones: the five body tones plus `aged`. Recolours (palette only, not in the mesh hash): robe, hood Charcoal; under-robe Soot; cloak and over-sleeves Ash; colours Slate, Plum, Moss, Umber, Navy, Mist, Linen.

## Compose

```
node tools/caster-compose.mjs compose --seed 1 --count 8 --out recipes.json
node tools/caster-compose.mjs select --pick body.tall --pick skin.aged --pick hairColour.black --pick face.plain --pick top.robe-long --pick sleeves.robe-long-drape --pick legwear.under-robe --pick outer.cloak-ragged --pick hat.cowl --pick beard.LongMoustache --pick hair.Hair_Sides --pick footwear.slippers --pick belt.sash --colour outer=Moss
node tools/caster-compose.mjs stats --count 1000
node tools/caster-compose.mjs parts [--check]
blender ... --python tools/gen/characters/human_mage.py -- --recipes recipes.json --render assets/previews/characters-human-casters-v1
```
Roles (weights in the manifest): apprentice (often bare-headed, no beard, plain robe), wandering-mage, dark-sorcerer (aged skin, cowl and cloak), archmage-boss (always tall, aged, cowl, cloak, LongMoustache, side hair, sash).

## Bodies, measured

Each of the six male body types runs the mage gates (hem above soles, bare-skin rays in six poses, clearance and two-way contact between pieces, staff, hand cover, face visibility, silhouette) plus the bare-skin rays of all 12 outer x hat x belt combinations. Only passing types are in the manifest.

| Body | Result | Reason |
| --- | --- | --- |
| tall | pass | fitted body; height 1.788 m, shoulders 0.881 m |
| thin | pass | height 1.621 m, shoulders 0.650 m, hem 0.027 m above the soles |
| reference | FAIL | beard vertices inside the cloak (nod 1, turn 1) and inside Sleeve_Upper_Right (neutral 2), 1 cloak vertex inside Sleeve_Upper_Right (carry); before the seam fix it failed with 1 beard vertex in nod and 1 in turn (2 clearance hits) |
| lean | FAIL | 1 beard vertex inside the cloak (turn) and 1 inside Sleeve_Upper_Right (nod) |
| strong | FAIL | beard vertices inside the cloak (3 to 8) and inside Sleeve_Upper_Right (nod 2), right over-sleeve crosses the cloak (bent), cloak shoulder ledge 0.073 m |
| short | FAIL | staff foot 0.086 m below the ground in the neutral pose, 1 beard vertex inside Sleeve_Upper_Right (nod) |

Shoulder-top seam: earlier measurements of this table (and PR #253's branch, which has the older geometry) had a bare-skin slit of about 1.4 x 5.6 cm per side at the shoulder tops of every body and variant (top-down rays, tall: standing 70, relaxed 11, bent 19, carry 35, hold 36, cast 3). The Sleeve_Upper cap now covers the skin dome (see `docs/BOSS-MAGE-HUMAN.md`, "Shoulder-top seam"): 0 bare rays in all six poses at step 0.02 on all six bodies. tall and thin still pass every gate; the other four still fail. The raised sleeve cap is itself a cause of some of the failures: it pushed beard and cloak vertices into Sleeve_Upper_Right on reference, lean, short and strong (clearance hits on reference 2 -> 5), see the table; a 0.02 lift would have failed tall as well (see the doc). Staff foot and cloak ledge are older failures. The generator writes the gated variant names (`qa.<body>.variantNames`) and a test compares them with the manifest options both ways.

Failures are recorded, not fixed or relaxed. The staff gates are mage gates: composed casters carry no staff.

## Budgets

Character limit 24,000 (manifest `maxTriangles`, as the people kit). Body with plain head 12,940, mage pieces at most 8,702 (limit 8,800), so the full caster is 21,642 and the limit is never reached; `dropOrder` (belt) exists only for the schema. The old mage limit of 20,000 no longer held on the #261 body (21,642) and was raised.

## How much variety (honest)

Counted from the manifest: 2 bodies x 3 outer x 2 hat x 2 belt x 2 hair x 3 beard = **144 distinct mesh sets**; 1,000 seeds produce 103 of them. With 6 skin tones and the recolours the manifest allows 419,328 colour variants, 949 of 1,000 seeds look different, but that is mostly colour on the same silhouette. All casters share one face, one robe cut, one pair of slippers, white hair, white brows and white beard.

## Weaknesses

- One robe, one head, one face; 144 shapes. It reads as one old wizard in different colours.
- White heavy brows and white hair are always worn or fixed: apprentices look like bald young men with an old man's brows. Hair colour is a single option because the pieces carry their own.
- Under-robe and robe are recoloured independently; the trim, lining and belt stay the same.
- Rigid cloth on rigid parts (see the mage weaknesses); only the checked poses are clip-free.
- Only 2 of 6 body types pass; the four failures are beard, sleeve cap, staff foot and cloak ledge issues (table above); none is repaired.
- Previews were judged by eye on one contact sheet of 7 casters (front, three-quarter, side, back).

## Planned slices (not built)

Female and heavy bodies, other races, new robe cuts and heads, hats other than the cowl, fixing the failing body types, staff as a part.

## NOT verified

Studio import, welding, body scaling, animations, FBX vertex colours, Roblox limits, the composer on a live server. `docs/CHARACTER-VARIANTS.md` is not updated (a note is for the PR owner).
