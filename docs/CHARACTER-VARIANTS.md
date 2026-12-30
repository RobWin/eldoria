# Character variant portfolio (progress tracker)

Owner request (2026-12-23): build a large modular portfolio of humans, orcs, elves and dwarves (bodies, faces,
hair, body shapes, injuries, clothes, armour, weapons). The variants serve as enemies and later as equipment for
the player's own character. Bandits are ordinary humans in ragged clothes without armour.

Enemy mapping the owner described (design intent, not implemented):

| Player race | Enemies |
|---|---|
| Orc | Humans |
| Human | Orcs |
| Elf | Orcs |
| Dwarf | Elves and Orcs |

## How to keep this file

- One section per race. A session edits **only its own section**, so parallel branches do not conflict.
- States: `planned`, `in progress`, `built` (Blender only, renders reviewed), `accepted` (independent review),
  `uploaded`, `studio verified`. Never claim a later state without evidence (commit, render, asset id).
- Sources only: nothing is uploaded or wired into the game without the owner's approval.

## Existing before this portfolio

| What | State |
|---|---|
| Accessory kits human/elf/dwarf/orc (`tools/gen/characters/*.py`) | uploaded 2026-12-20, not studio verified |
| Orc full body, 15 R15 parts (`orc_body.py`) | uploaded draft, not studio verified |
| Weapons (`docs/WEAPON-ARSENAL.md`) | own tracker there |

Robelior kit (all four races, from the design sheets): [CHARACTER-KIT-PLAN.md](CHARACTER-KIT-PLAN.md), issues #32 and #338.

## Humans (incl. bandits) — session "Zugriff auf Blender-MCP", branch `feat/humanoid-enemy-models`

| Item | State |
|---|---|
| Human R15 body (preview draft; adoption still gated by CHARACTER-PIPELINE decision 2) | in progress |
| Body shapes: thin, lean, strong, fat; short and tall | built |
| Injuries: peg leg, hook hand, eyepatch, missing ear, scars, broken nose, missing tooth | built |
| Faces, hair, beards, headwear | built |
| Ragged clothes (bandit look) | built |
| At least 12 assembled bandits with line-up render | built |
| Other human enemies (guards, soldiers, mercenaries; armour from the kits) | planned |
| Playable hero kits male and female (`hero_human_kit.py`; face, hair, beard, headgear, outfit, skin picked separately; 8 presets each) | uploaded, look choice of Human players; Studio: `LoadAsset` only, not walk-tested |

Bandits: 14 recipes in `tools/gen/characters/human_bandit.py`, renders in
`assets/previews/characters-human-bandits-v1/`. "built" means draft art, Blender renders looked at by the
authoring session only (no independent review); not wired into the game, not uploaded, not studio verified.
The human body underneath is a preview draft.

Human people variants, stage B1, bodies only (`human_people.py`, renders in
`assets/previews/characters-human-people-v1/bodies/`, previous state in `before-fix/`): female, heavy man, heavy
woman, hair, beards, skin tones. Draft art, looked at by the authoring session only; not uploaded, not studio verified.

Modular people, stage B2a (state **built** only): bandit clothes fitted per body family (male, fat, female, heavy
man, heavy woman) and head pieces per head kind, in `human_people.py`; slots, rules and roles in
`assets/characters/human-people.manifest.json`; seeded composer `tools/human-compose.mjs` (same seed, same person;
`compose --out FILE`, then `human_people.py --recipes FILE --render DIR`). 1000 seeds: 1000 distinct visible
people, 996 distinct without colours, at most 23996 triangles (59 seeds had optional pieces dropped for that).
Under floppy hats and headscarves the chosen hair style is replaced by an under-hat piece (`underHat` in the
manifest; never dropped); hoods hide hair. Shirt, tunic, hip trousers, vest, coat and headscarf have people-owned
variants (the bandit meshes are unchanged); QA rays check trousers against the torso garments, shirt against vest and
coat, and under-hat hair against the headscarf (above its hem), each with a shrunk-garment counter-check where the
two overlap. Renders (front, side, three-quarter, back) in `assets/previews/characters-human-people-v1/people/`.
Recolours (dyes, skin, hair) and animations are unverified in Studio. Known flaws: the ragged shirt hem and the belt
still make a busy waistline with small dark gaps at the back (heavy bodies most); the
layer checks are standing pose only; Mohawk and ponytail still sink into the head in places (QA reports 38-60 rays,
not gated); a few bare thigh rays in the bent pose.

Smoothing pass (human generators only):

- Elbow and knee parts end in one common section, wrist and ankle sections are matched, hands and feet take the arm
  and leg X/Z scale. Muscle and fat sit in per-body limb profiles. QA fails when the outline radius round one of these
  joints jumps by more than 0.022 studs between samples 0.02 apart (standing pose only).
- The joint and waist rings in Blender also depend on custom vertex normals (`hb.make_mesh`). Whether Studio import
  keeps them is not verified.
- Triangle limits (project targets): head parts (hair, beard, headgear) 3000, the aged head mesh itself 3300, other parts 2000, bare body 14000
  (hair and beard not counted), dressed bandit 24000.
- Still visible: the deltoid sits on the torso as a separate rounded part (R15 parts are rigid), a faint line at the
  waist on slim bodies, the heavy bellies still read as round from the side, faces and hair are stylised low poly.

Aged faces (state **built**: Blender renders looked at by the authoring session only). `weather()` in `human_body.py`
adds shallow three-sided skin folds to every human head: men (all seven `Human_Head*`, man, heavy man) nine lines, seven of
them mirrored: two on the forehead, frown line, three crow's feet, eye bag, nose-to-mouth fold, cheek crease (+300
triangles); woman and heavy woman five finer lines (+174).

- Colour: the skin under the fold (on the stubble head also its stubble material). No new material, slot or mesh.
- Order: the pass is the last step of each `build()`. Clothes, hair, helmets and masks are fitted to the smooth head;
  fitting them to the aged head would change their meshes.
- Height: at most 0.010 studs over the skull (`MAX_CREASE`; built 0.0095 men, 0.0065 women); the eyepatch sits at 0.012.
  A fold that would stand out more is lowered. The head's box, size and centre stay as they were.
- Renders: `human_people.py -- --render DIR --only faces` (local folder `assets/previews/characters-human-faces/`):
  every head in two skin tones, before/after overviews, and heads under beard, mask, eyepatch and open helmets.
- Known: with the mohawk a forehead line shows through the edge of the shaved scalp in a few spots. There is no
  permanent gate for folds against headwear; it was measured once with rays. Visibility in Studio light is unverified.

Skin-gap check (`coverage` in `human_bandit.py`, part of its QA; per-recipe counts in the bandit spec under
`skinCoverage`): rays from outside at the waist band, shins, shoulders (cloth-claimed only) and knee fronts, in
the standing and `BENT_POSE` poses. Named allowances: shirt holes, sleeveless arms, torn hem without boot or
wraps, peg leg (right lower leg). QA fails on any bare ray standing (waist, shin, shoulder) or bent at the knee.
Bent shoulder rays are recorded, not gated. Bare rays before -> after the first fix; the last column compares
that state (baseline) with the reworked body of 2026-12-23. The rework keeps every standing count and the bent
knee count at 0. The tunic sleeves were lengthened to just above the elbow, which also lowers the bent count:

| Recipe | Waist | Shin (standing) | Shoulder (standing) | Knee (bent) | Shoulder (bent) | Shoulder (bent), body rework |
|---|---|---|---|---|---|---|
| fat-odo | 0 -> 0 | 697 -> 0 | 0 -> 0 | 24 -> 0 | 4 -> 3 | 3 -> 0 |
| big-bram | 0 -> 0 | 697 -> 0 | 0 -> 0 | 24 -> 0 | 68 -> 21 | 21 -> 0 |
| greasy-hamm | 0 -> 0 | 0 -> 0 | 0 -> 0 | 13 -> 0 | 4 -> 2 | 2 -> 0 |
| thin-wat | 18 -> 0 | 697 -> 0 | 6 -> 0 | 50 -> 0 | 18 -> 0 | 0 -> 0 |
| nib | 126 -> 0 | 0 -> 0 | 0 -> 0 | 50 -> 0 | 0 -> 0 | 0 -> 0 |
| bull-garr | 0 -> 0 | 0 -> 0 | 0 -> 0 | 14 -> 0 | 60 -> 15 | 15 -> 0 |
| stumpy-jek | 144 -> 0 | 0 -> 0 | 0 -> 0 | 10 -> 0 | 5 -> 3 | 3 -> 0 |
| old-tam | 0 -> 0 | 697 -> 0 | 0 -> 0 | 19 -> 0 | 5 -> 3 | 3 -> 0 |
| long-silas | 142 -> 0 | 0 -> 0 | 2 -> 0 | 108 -> 0 | 11 -> 0 | 0 -> 0 |
| hook-harl | 0 -> 0 | 697 -> 0 | 2 -> 0 | 108 -> 0 | 59 -> 9 | 9 -> 0 |
| rusk | 0 -> 0 | 697 -> 0 | 0 -> 0 | 0 -> 0 | 1 -> 0 | 0 -> 0 |
| gallows-finn | 131 -> 0 | 697 -> 0 | 0 -> 0 | 0 -> 0 | 1 -> 0 | 0 -> 0 |
| crow-pell | 18 -> 0 | 697 -> 0 | 6 -> 0 | 0 -> 0 | 12 -> 0 | 0 -> 0 |
| peg-orrin | 130 -> 0 | 0 -> 0 | 2 -> 0 | 42 -> 0 | 10 -> 0 | 0 -> 0 |

The check samples fixed windows in two poses only; it says nothing about other poses, animations or Studio.

Body rework (owner feedback: shoulders too square and wide, arms too far from the body): the shoulder is now a ball
joint in the middle of the deltoid, the torso slopes from the neck to the shoulder, hips and heads are narrower.
Human-only pivot offsets on the reference rig (studs, `PIVOT_OFFSETS` in `human_body.py`, also in the body spec;
joint names, order and unrotated frames stay R15; `r15-reference-rig.json` and the orc body are unchanged):

| Attachment | Offset |
|---|---|
| UpperTorso.LeftShoulderRigAttachment | [0.092, -0.178, 0.0] |
| UpperTorso.RightShoulderRigAttachment | [-0.092, -0.178, 0.0] |
| LeftUpperArm.LeftShoulderRigAttachment | [-0.451, -0.029, 0.0] |
| RightUpperArm.RightShoulderRigAttachment | [0.451, -0.029, 0.0] |
| LeftUpperArm.LeftElbowRigAttachment | [-0.1, -0.045, 0.0] |
| RightUpperArm.RightElbowRigAttachment | [0.1, -0.045, 0.0] |
| LowerTorso.LeftHipRigAttachment | [0.078, 0.0, 0.0] |
| LowerTorso.RightHipRigAttachment | [-0.078, 0.0, 0.0] |

Seam probe per body type (shortest covered depth in studs round the bend; larger is better; shoulder old -> new):
(Values from the 2026-12-23 rework. The smoothing pass changed them slightly; current values are in the body spec
under `seamProbe`, e.g. reference shoulder 0.19, elbow 0.19, knee 0.23, hip 0.30.)

| Body type | Shoulder bent | Shoulder raised 125 deg | Elbow bent | Hip bent | Knee bent |
|---|---|---|---|---|---|
| reference | 0.11 -> 0.20 | 0.10 -> 0.22 | 0.19 | 0.30 | 0.22 |
| thin | 0.11 -> 0.18 | 0.10 -> 0.18 | 0.18 | 0.27 | 0.20 |
| lean | 0.11 -> 0.19 | 0.10 -> 0.20 | 0.19 | 0.29 | 0.21 |
| strong | 0.11 -> 0.20 | 0.10 -> 0.24 | 0.23 | 0.32 | 0.24 |
| fat | 0.11 -> 0.19 | 0.10 -> 0.23 | 0.23 | 0.31 | 0.24 |
| short | 0.09 -> 0.17 | 0.08 -> 0.20 | 0.18 | 0.26 | 0.20 |
| tall | 0.12 -> 0.21 | 0.11 -> 0.21 | 0.20 | 0.32 | 0.23 |

Comparison renders with a fixed camera: `tools/gen/characters/human_compare.py` (local, git-ignored output in
`assets/previews/human-body-compare/before` and `after`). Unverified: Roblox animations on the moved pivots (the
upper arm hangs about 11 degrees outward at rest), accessory attachments and armour kits on the narrower body, and
the hitbox. Forearms still touch belts, skirts and coat tails at the hips.

Dyes: every recipe remaps a few `Bandit_` materials (moss, rust, slate, ochre, mud, faded plum, undyed linen;
patches included) on object-linked slots, like the skin tone. Meshes and triangle counts are shared and unchanged;
the vest cloth has its own material `Bandit_Jerkin` so a dye leaves belts and boots alone. Each recipe's remap and
target sRGB values are in the bandit spec under `samples.<name>.palette`. QA fails on a remap key that is not on a
worn piece, an unknown target, two materials of one piece becoming equal, two bandits with the same torso colours,
or a recipe without a torso or leg window in the skin-gap check.

Unverified: per-recipe palette in Studio (the blend holds library pieces only, so the dyes appear only in renders
and in the spec).

Human base bodies, male and female, in underwear (`human_base.py`, spec `characters-human-base-v1.json`,
renders in the ignored `assets/previews/characters-human-base-v1/`): state **built** (Blender renders looked at by the
authoring session only); not uploaded, not Studio verified, not wired into the game. The underwear is painted
material on the unchanged body surface of the reference and female bodies.

## Orcs — second session

| Item | State |
|---|---|
| Body shapes on the orc body (9 body types, per-part scales, enemy rigs only) | built |
| Faces, tusks, hair, injuries (11 heads; peg leg, hook hand, eyepatch, missing ear, scars, broken tusk/nose) | built |
| Clothes and armour sets (no weapons baked in) | built |
| Assembled orc enemies (18 variants; needed first: enemies of human and elf players) | built |

Evidence: `tools/gen/characters/orc_variants.py` + `variant_common.py`, source
`assets/source/eldoria-characters-orc-variants-v1.blend`, spec `assets/specs/characters-orc-variants-v1.json`
(294 modules). Line-up renders go to the ignored
`assets/previews/characters-orc-variants-v1/`.

Review history (2026-12-23): the first round found skin and lower garments poking through outer garments, swallowed belts and bandoliers, hidden earrings, a detached eye bandage and a stray goatee fin. These were reworked until the reviewer no longer saw them as major defects; an assembled-space QA (`variant_qa.py`) now checks for them and the small residue below remains. Residue counts are derived from `qa.knownFindings` by script (see the spec-derived line below; baseline in `orc_variants_baseline.txt`, anything outside it or any eye-visibility failure is an error, `--strict` makes all errors): legwear pokes are the largest group, then foot/leg/hand wraps; scalp spots remain under hair_mohawk, helm_great and hood. Beard and eyepatch pokes no longer exist. Skin under whole-part trousers and sleeves is repainted with the garment cloth by a declared object-linked override (spec: `skinOverrides` per variant), so those spots read as cloth; knees still show slits in bent poses. Elder has no mantle (mane shredded through it); scavenger lost the loose strip and claw scars. Still visible: elder hair/beard is a white slab, veteran topknot reads as a grey block, skull helm is blocky, belts are detached rings in bent poses, shaman hump hidden. Shoulder gaps on gaunt/female torsos remain as joint-ball warnings. Studio unverified.

<!--SPEC-DERIVED-->
Spec-derived numbers (script over `assets/specs/characters-orc-variants-v1.json`, qa.knownFindings): 294 modules (39 body, 194 shell, 61 accessory), 18 recipes; spec-derived known findings: 97 total = legwear pokes 36 (trousers 20, trousers_cut 6, trousers_legs 6, shorts_rag 4), foot/leg/hand wraps pokes 18, other pokes 10 (bone_ribs 1, boots 1, fur_mantle 1, greaves 2, hair_mohawk 1, helm_great 1, hood 1, sleeves 2), same-part legacy pokes 0, needle-thin faces 28 (apron 1, belt 5, belt_pouches 5, fur_mantle 2, fur_skirt 1, hair_topknot 1, helm_great 1, helm_horned 1, helm_spiked 1, hood 1, kilt 4, tunic 5), slivers 2 (helm_great 2), low-visibility trims 3 (harness 1, scar_brow 1, trousers 1).
<!--/SPEC-DERIVED-->

Known limits (first draft, not production art): blocky shapes; stair-stepped beards; hair and leather caps read
as hard-rimmed hats; rigid kilts, manes and braids are likely to clip in motion. Skin tones and recolours are
object material overrides, so Roblox needs per-tone meshes or an atlas. Modules such as the hook hand and peg
foot differ from the R15 part box and must be sized from the spec. Nothing exported, uploaded or tried in Studio.

Parts file (same shape as the human kit, see "Part schema" below): `assets/characters/orc-variants.parts.json`, generated
by `node tools/orc-parts.mjs` (`--check` fails when stale) from the hand-authored
`assets/characters/orc-variants.manifest.json` and the spec; do not edit it. Query it with plain JSON: filter `parts`
by `slot`, `bodyFamily` (orc body types), `sex`, `cultures`, `tags` or `tiers`; each entry in `meshes` names a full
spec module id (content signature included) with its `r15Part`, `bodyType`, `bodyStyle` and `triangles`. The `slot` is
the occupied composer slot (top, legwear, armour, belt, sash, back, cape, neck, headgear, eyewear, facemark, tusks,
nosering, ears, beard, hair, plus sleeves, pauldrons, bracers, gloves, pelvis, kneeguards, shins, footwear and body);
garments that fill several slots list the others as `slot:<name>` in `excludes`. Tusks, hair, beards, face marks and
body parts take no rarity tiers; bone, gold and wood map to no material slot. Styles the spec declares without any
module (hair_crop, hair_wild, scar_claw) are not listed.
Rules and quirks of this file (`tests/orc-parts.test.mjs` pins them, except the id-scheme note):

- One option per slot per r15Part: a recipe never holds two parts of one slot on the same r15Part. This covers per-leg legwear, per-shoulder pauldrons and mixed body pieces. The `body` slot stays single: `body.<style>` parts each carry a style's pieces, and a recipe picks one piece per r15Part (base hand or hook hand, never both). Every recipe has exactly one body mesh on each of the 15 r15Parts, and obeys `excludes`.
- Ambiguous meshes: 16 keys (part, r15Part, bodyType, bodyStyle) hold two meshes, differing in the layers worn or the torso underneath. `meshFor` in `tools/kit-parts.mjs` called without its `mesh` argument picks the wrong one for 18 of the 555 recipe modules (8 recipes). The exact ids come from `spec.recipes[].moduleIds`; `orcPreset` picks carry them as `mesh`.
- Hook and peg need no extra field: a pick is invalid when no mesh exists for the chosen bodyStyle (`PEG_BAD`, `HOOK_BAD` in `orc_variants.py`, around lines 1529 and 1683). The banned styles have no hook or peg mesh on the affected r15Parts.
- `sex` is style intent: "any" for every non-body part, "female" only for the female body parts. Meshes decide availability.
- Two id schemes: `orcPreset` and `orcKit` use category ids (`clothes.jerkin`), this file uses slot ids (`top.jerkin`). Map via the spec style's `parts` slots and the manifest `slotOf`.
- There are no `hairColours` and no `recolour` fields; skin tones and recolours are in the spec recipes only.

Limits: a part is fitted per body type and over specific layers, so only the 18 recipes in the spec are checked
combinations (`tests/orc-parts.test.mjs`: every recipe module is in the file and the triangles add up). There is no
orc random composer yet and no `requires` rule; picking other combinations is unchecked. Not Studio-tested.

Render review (2026-12-23, independent agent reviewer): all line-up (front, three-quarter, rear), head, injury
and bent-pose renders were looked at, then the fixes were re-checked on the affected views. There is no standing
side view of the line-up. Validation is the generator's own QA (it replaces `validate_kit.py`, which is for
environment kits). Also visible and not fixed: the elder's tunic strap is broken into segments, the
peg leg shows bare skin at the knee when bent, and rigid kilts let the knees through.

## Elves — second session

| Item | State |
|---|---|
| Elf body, shapes, faces, hair | planned |
| Clothes, armour, assembled variants | planned |

### Part schema (kit `human-people`)

`assets/characters/human-people.parts.json` is generated from the manifest and the specs
(`node tools/human-compose.mjs parts`, `--check` fails when stale). Do not edit it. The model catalogue sidecar only
points at it. Kit fields: `kit`, `race`, `maxTriangles` (per kit, from the manifest), `skinTones`, `hairColours`,
`tierMaterialSets` (rarity name to material set). Part fields:

| Field | Meaning |
|---|---|
| `id` | stable, family-independent slot option (`hat.hood`, `sleeves.shirt-short`); "none" is no part |
| `race`, `sex`, `bodyFamily` | `sex` is male, female or any; families the part fits |
| `slot` | the occupied composer slot |
| `requires` | any one of these part ids |
| `excludes` | `slot:<name>` entries that stay empty |
| `cultures`, `tags`, `status` | from the manifest; status `built` = draft art |
| `meshes` | `mesh`, `r15Part`, `bodyType`, `bodyStyle`, `triangles`, optional `materialSlots`; `*` matches any. Body pieces vary by `bodyType` (the family), head pieces by `bodyStyle` (the head kind) |
| `materialSlots` | optional: leather, metal, cloth, trim; taken from the fitted mesh's base piece in the bandit spec (an unmapped material fails; hair has none) |
| `tiers` | allowed rarity names (`src/server/ItemRules.luau`, drift test); empty without material slots |
| `recolour` | colours this part may be dyed |
| `itemId` | optional link into `src/shared/Eldoria/ItemData.luau`; no stat values are copied into the kit |

**Extension fields of the Robelior kit** (`assets/characters/robelior-kit.parts.json`, hand-maintained, plan in [CHARACTER-KIT-PLAN.md](CHARACTER-KIT-PLAN.md)): `fits` (races: human, elf, dwarf, orc) with a `fitting` note per race, `sheet` (source design sheet), `owner` (character, clothing or weapons), `meshes` (planned mesh names) and `states`: `blender` (none, in-progress, done; done needs `blend` and `evidence`), `uploaded` (done needs `assetId` listed in `assets/catalog/roblox-asset-ids.md`, `sha256` of the uploaded file, `moderation`, `date`) and `usable` (done needs uploaded and `Approved` plus `place`, `date`, `evidence` from Studio on R15). Issues #32 and #338.

The orc variant spec reads into the same shape through `orcKit` / `orcPreset` in `tools/kit-parts.mjs` (read-only,
mesh refs keep the `~signature`, recipes as presets with every pick explicit); the orc parts file is described in the Orcs section.

`compose` (seeded) and `select` (explicit ids, also `node tools/human-compose.mjs select --pick body.female ...`) run
the same rule function; recipes carry `recipeVersion`. `select` rejects anything a rule would change, including an
over-budget set (seeded people drop optional pieces instead). A slot without a pick is "none" or its only option.
The `dropOrder` targets (a belt of "none") can be picked too, so every seeded person can be selected again.

**Planned, unverified in Studio:** tier and wear. Only `select` accepts them and nothing renders them; the rarity to
material set mapping is a placeholder. Rarity belongs to the item instance. Only NPC recipes store wear; a player's
wear is derived from `durability / maxDurability` (`wearFromDurability`) and never stored. The `itemId` links are a
proposed visual mapping. Every slot draws from its own random substream (`recipeVersion` 4);
`tests/fixtures/human-compose/seeds-0-999.sha256` guards the resulting recipes.

### Runtime kit

Game-side code so R15 characters can wear composed people and orcs. **The kit plans (`CharacterKit`, `dressNpc`) are
still not called**: spawner and race preview are unchanged, and no kit mesh library exists.

`CharacterKitWear.wear` is wired for two other plans: the player figures of Elf, Dwarf and Orc (below, "Player figures")
and the modular Human parts ("Human player look").

#### Player figures (Studio UNVERIFIED)

- The player keeps the own R15 character (Humanoid, joints, Animate, scripts, HumanoidRootPart). The 15 body parts turn
  invisible and take the figure's part sizes and full attachment CFrames (rotation included, also in the joints'
  C0/C1); the root joint takes the figure's rotation at the avatar's position. The figure's `Skin_*` meshes (at least one
  per part) are welded on.
  `player.Character` is not replaced and `ReplaceBodyPartR15` is not used.
- `FigureLibrary.wearPlan(id)` gives the plan (`hideBody = true`, `layer.frame` = the template's `SkinWeld.C0`) and the
  template, which is passed to `wear` as the library (`ReviewStatus = "Approved"`).
- `EldoriaRaceSystem` wears the chosen preset when built. Else it waits until the race's figures are settled (Elf: both
  assets) and wears the first built one (the elf man, then the women). If that fails
  or nothing is built, the look is today's. If the figure assets are still loading, the look is applied once more when
  they are there, without touching health or speed. Accessories, Shirt, Pants, ShirtGraphic and CharacterMesh are
  destroyed; the character attribute `EldoriaFigure` holds the preset id.
- On a figure, worn armour is invisible except the offhand shield, and hair, face and skin choices are stored but not
  drawn. The figure choice is a session choice; it crosses realm gates (ADR 0024).
- The figures: Robelior elf man (`robelior_elf_m_v1`, the default), dwarf (`robelior_dwarf_v1`) and orc (`robelior_orc_v1`),
  and the eight female presets of the elf roster. `src/server/RobeliorRaceFigureManifest.luau` holds the three Robelior ones;
  `tools/gen/characters/export_race_figure_manifest.py` writes it from the JSONs and `releases.json` (figure and asset id per
  race) in `assets/characters/race-figures/`, `--race elf --figure NAME ID [--cloth NAME ID]` records a new release: the joints are the reference R15 rig times
  the part scales of each figure (dwarf: neck joint 0.3 studs lower), checked against the part centres of the JSON.
- **Orc as a modular kit** (exported and uploaded 2026-12-29): `KITS.robelior_orc`, manifest
  `src/server/KitManifestRobeliorOrc.luau`. The ready-made orc in swappable parts: body, three faces (with the ears), three hairstyles,
  three beards, and one garment each for outfit, legs, footwear, shoulders, belt and bracers. The first preset of the kit has the triangles, places
  and colours of the ready-made figure; it is what every orc player wears, because the look panel offers no parts yet
  (`LookData.kitChoice("Orc")` is nil). `EldoriaFigure` is then `kit_robelior_orc`. While the asset id is 0, or if the
  kit cannot be built, players keep `robelior_orc_v1`; `OrcRaider` enemies always wear that figure.
  `tools/gen/characters/export_robelior_race_kit.py --race orc` writes GLB and JSON and compares them with the figure;
  `export_race_kit_manifest.py` writes the Luau module from the tracked JSON and `kit-releases.json` (asset ids of the kit and its mouths)
  in `assets/characters/race-figures/`. Another race needs entries in both tools and in `RACE_KIT_MANIFESTS` and `RACE_KITS` of `FigureLibrary`.
- The old orc, dwarf and male elf presets of `RosterManifest` are no longer loaded or offered. A look that arrives with
  one of their ids, or with parts of the Dwarf kit, falls back to the default figure (`PlayerLooks.seed` drops them).
- A preset may have a `cloth` entry: a skinned cloak (one mesh, ten bones) from its own asset, loaded beside the figure and
  worn as one more layer `Skin_Cloak`, never resized, because that would not move its bones. If it does not load, the figure
  has no cloak. The tag `EldoriaCloth` tells `src/client/EldoriaCloth.client.luau` to swing it (`ClothSim`). The race selection preview
  removes its bones; how the boneless cloak renders there is untested. The elf man has one, together with his figure without the rigid cape (v2,
  129003685619999).
- An option of the Robelior knight kit may have the same entry; only the cape has one. `FigureLibrary` loads it beside the two kit assets and then
  swaps it in for both rigid cape meshes, for players and for bandits that wear the kit (with their outfit tint). The asset is 114153927399013 (seen in a Hub Play session with the code loaded
  at runtime; synced boot not tested). With id 0 or after a failed load the rigid pair is worn. The race selection preview always shows the rigid pair. The id is
  `CAPE_CLOTH_ASSET_ID` in `tools/gen/characters/export_robelior_kit.py`, which writes the manifest.
- The brown cape of the leather armour works the same way (`CAPE_CLOTH_ASSET_ID` in `export_robelior_leather.py`, 90022314686970). In the mesh library it is
  `Skin_Cloak_leather`, the knight's is `Skin_Cloak`; either can fail alone.
- Enemies: `OrcRaider`, `DwarfOutlaw` and `ElfRogue` wear the same three figures. The elf women are loaded with
  `playerOnly`, so no enemy wears them, also not while the man is missing (then the `CreatureFactory` model is used).
- `InsertService:LoadAsset` was verified in Studio only, not in a published place.

| File | Role |
|---|---|
| `assets/characters/kit-presets.json`, `assets/characters/human-presets.json` | preset lists, baked together (the second holds the human hero, knights and more bandits): `id` (stable), `race`, `role`, then `picks`/`colours` (human, through `human-compose.mjs`; `seed` works too, but its person changes with `recipeVersion`) or `recipe` (orc), optional `weaponId` with its `weaponClass` (checked against WeaponDefs), `faction` (`hero`, `knight`, `bandit`), `rank` and `combatRole` (hints, see below), `look`; `heroes` names one preset per race, in one of the files only |
| `tools/kit-bake.mjs` | resolves every mesh, computes sizes, attachment positions, layer offsets and hip height, writes the data file |
| `src/shared/Eldoria/CharacterKitData.luau` | generated, do not edit |
| `src/shared/Eldoria/CharacterKit.luau` | pure: `recipe(race, seed, role?)`, `enemy(race, seed, {role?, weaponClass?, faction?})`, `preset(id)`, `hero(race)`, `plan(recipe, {playerSafe?})` |
| `src/server/CharacterKitWear.luau` | `wear(model, plan, libraryFolder)`, `restore(model)`, `release(model)`, `dressNpc(model, race, {role?, weaponClass?, faction?}, seed)`; optional `plan.hideBody`, `layer.frame` |

Bake: edit a preset list, run `node tools/kit-bake.mjs` (`--check` fails when the file is stale;
`tests/kit-bake.test.mjs` checks that too). At most 280 mesh variants for humans (raised for the ten
helmets, owner approved; no uploads), 250 for orcs, and 190000 characters: above that the script fails with the counts;
remove whole presets, never single meshes. A preset id or a hero pointer that appears twice, in one file or across both,
fails too. The human hero is the bareheaded `human-hero-knight`; `human-hero` stays a commoner preset. Culture people
can be baked but have no preset yet.

Enemies: `enemy` and `dressNpc` never pick the hero of the race (by the `heroes` pointer, not by faction).
`orc-hero` is the only orc berserker, so that role returns no enemy preset. `rank` and `combatRole` are baked as hints;
`src/server/EnemyStats.luau` stays authoritative. Gaps in `kit-presets.json`: no preset there has a `weaponClass`
(none names a weapon, and the recipes do not say which one fits), so a `weaponClass` filter finds no orc; commoners have
no `faction` (there is none for civilians), nor do orcs other than the hero. A human lookup without role or
faction can therefore return a commoner.

Goal of 20 enemy variants per race: met for humans only (31: 12 knights, 19 bandits). Orcs have 8, elves and dwarves none.

Looks: every layer whose mesh allows looks (`meshLooks` in the people spec, not the slot name) carries a look id, the
preset's `look` or else `steel_new`. The id is outside the mesh key. The bake fails for a look the mesh does not allow and
for a `look` on a preset without such a layer. `looks` in the data file maps each id to its palette file.

Sources of the human numbers: body scales, joints (`rigAttachments`) and the materials of culture clothes come from the
people spec, hands and feet from the body spec. Grips, feet, hats and other non-joint attachments come from
`r15-reference-rig.json` plus the pivot offsets. The bake fails when a joint is missing, when it differs from the rig by more
than 0.001 stud, or when the computed hip height differs from `hipHeightStuds` by more than 0.0002 stud.

Library: `ServerStorage.EldoriaAssets.KitMeshes.Human` and `.Orc`, each a Folder with the attribute
`ReviewStatus = "Approved"` holding one MeshPart per key. A key is `<mesh>__<8 hex digits>`: the spec mesh name (orc: the full
module id) and a hash of its material names after skin tone, hair colour, dye, recolour and painted skin.
`node tools/kit-bake.mjs --variants FILE` lists, per key, the mesh, which material becomes which and, for meshes with looks,
`uvLayout` and the allowed `looks`. Raise
`PALETTE_VERSION` in the script when the colour behind a material name changes. MeshPart colour, material, texture and
SurfaceAppearance are taken from the library part.

Look textures: a Folder `Looks` in the race folder (`KitMeshes.Human.Looks`) with one StringValue per look id, its value
the `TextureID` (`rbxassetid://<number>`). `wear` sets it on the cloned layer and removes any SurfaceAppearance from that clone. A look that is
missing, empty or malformed does not fail: the layer stays untextured (library texture and SurfaceAppearance are removed too) and `wear`
returns a list of warnings as third result, which `dressNpc` passes on. No wear tinting at runtime.

`playerSafe` keeps the body, face (for orcs tusks and face marks), hair, beard and underclothes, and drops every other
slot. It returns nil with a reason for presets with a hook or a peg, for skin painted as cloth, and for orcs without a
loincloth or rag shorts on the LowerTorso (the orc body has no painted underclothes), so only few orc presets suit a player.
A female torso (`female=true` on the UpperTorso in the data) also needs underclothes there for orcs. No such orc piece
exists, so **female orcs are always refused**; human female bodies have a painted chest band.

`restore` returns to the body before the first `wear`, also after a failed `wear` whose rollback failed too. `release` drops
that snapshot and keeps the look. The snapshot is held until `restore`, `release` or the destruction of the model. On a
clone of a dressed model the cloned look counts as the original, but its old layers are gone after the first `wear`.

Unverified in Studio: ApplyMesh with these meshes and sizes, SurfaceAppearance on the kit body, joints after moving attachments and Motor6Ds, layer welds
in motion, HipHeight (derived from the leg chain and the foot mesh; boot soles and foot wraps reach up to about 0.06 studs lower),
switching the Humanoid's automatic scaling off and on again. The tests use a fake ApplyMesh. Accessories, Shirt and
Pants stay on the character: a caller has to deal with them, and equip tools after dressing.

## Dwarves — second session

| Item | State |
|---|---|
| Dwarf hero kit: male body, four faces, three beards, headgear and hair, four outfits, eight presets | built in Blender (`heroes.py --race dwarf`), draft |
| Dwarf modular parts export (players pick face, beard, headgear, outfit, skin and hair colour) | uploaded as 74918127671778; Dwarf players choose the parts in the look panel; Studio UNVERIFIED |
| Further dwarf bodies (women), clothes and armour beyond the kit | planned |

### Dwarf modular parts export

`export_hero.py -- --kit` writes `assets/export/race-heroes-v1/kit/kit_dwarf.glb` and `KitManifest.luau` (ignored by git, rebuild
them). Rules are in `tools/gen/characters/kit_split.py`, tests in `test_kit_split.py`.

- Mesh names are `<slot>__<option>__<Part>__<skin|hair|fixed>`; slots are body, face, beard, headgear and outfit. The dwarf hair
  (topknot) is a headgear option, so a helmet or cap replaces it.
- `skin` and `hair` vertex colours are ratios to one `MeshPart.Color`; `fixed` meshes keep their baked colour (colour them white).
- Each second tone is its own mesh and tint: `<option>.shade` (`skinShade`: lips, creases) and `<option>.side` (`hairSide`: brows,
  grey braids). One mesh with a single ratio could not reproduce every preset.
- A beard or helmet has one `fixed` mesh per outfit colourway that a preset wears (`<option>.<outfit>`); under another outfit the
  manifest names the default colourway.
- An outfit holds the garments, shins, footwear and the cloth-coloured parts of the body of one preset. The body alone therefore
  has no LowerTorso or thighs: always dress an outfit.
- Faces: `dwarf_broadnose` (default, unchanged), `dwarf_face_young`, `dwarf_face_browscar`, `dwarf_face_clawed`. Cuts are carved
  inward; garments are fitted on the default head.
- The export fails unless every preset, rebuilt from the parts, has the triangles and colours of its baked roster meshes.

**No longer loaded by the game since 2026-12-28:** Dwarf players wear the Robelior dwarf ("Player figures"). The upload, the
manifest, the generators and the rules stay; the text below describes the wiring as it was (`FigureLibrary.KITS`/`RACE_KITS`
entry `Dwarf` and the `kit*` slots of Dwarf in `LookData`).

The upload is asset 74918127671778 and `src/server/KitManifest.luau` is a copy of the exported manifest.
`FigureLibrary` loaded it into a private mesh library (all 138 meshes or none; names, proportions within 3 %), `KitRules`
picks meshes and colours, `CharacterKitWear` wears them on the player's R15 character (`EldoriaFigure = "kit_dwarf"`).
Players choose skin, face, hair or topknot (headgear: none or `dwarf_topknot`), hair colour, beard and outfit separately;
the default is the forgemaster. Helmets are not a cosmetic choice: a worn `IronHelm` shows the kit headgear `dwarf_helm`,
a `LeatherCap` shows `miner_cap` (`src/shared/Eldoria/KitHeadgear.luau`, built by `EquipmentVisuals` from the kit plan
with the chosen outfit colourway as Model `Armor_head`; the topknot is hidden while one is worn). An old stored cosmetic
helmet value falls back to none. Only for `EldoriaFigure == "kit_dwarf"`; Studio UNVERIFIED.
While the kit is not loaded the earlier Dwarf look (procedural hair colour, kit beards, skin tone) applies. The choice
lasts for the session (#12) and crosses realm gates (ADR 0024).

Studio UNVERIFIED: loading the asset in a game, mesh names and sizes after import (13 meshes are thinner than 0.05 studs
at the imported scale; if the engine clamps them, the proportion check refuses the whole kit), and how Roblox multiplies
vertex colour by `MeshPart.Color`.

### Forearm to hand transition (orc, dwarf, elf man, elf woman)

The hands (`hands.py`, `wrist_end`) now end in a rounded carpal block almost as wide as the forearm end. `heroes.py` checks
cover, step, neck and a bent wrist per side (`qa.wristFit`).
Bounding boxes miss hollows and lips, so it also measures the outline in slices below the arm end (rear depth beside
the handle channel on wide wrists, how far the rear recedes and how fast the back-of-hand side grows per slice).
Elf wrists are narrower than a flank beside the channel, so the flank check does not apply to them. The hero rosters and the dwarf
kit were exported and uploaded again with these hands on 2026-12-26 (ids in `assets/catalog/roblox-asset-ids.md`), and
`RosterManifest`/`KitManifest` describe the new meshes. Studio UNVERIFIED in the game.

## Human body types and exported rig data (draft, not verified in Studio)

13 body types (`bodies` in the people manifest): reference, thin, lean, strong, fat, short, tall, female, heavy-man,
heavy-woman, and since `recipeVersion` 4 female-thin, female-tall, female-short. The last three are scale tables only
(female table times the male type's ratio to reference, per part) and wear the female meshes.

Rule for a consumer, with `scale = bodyTypes[type][r15Part]` from `assets/specs/characters-human-people-v1.json`:

- MeshPart `Size = sizeStuds * scale`;
- attachment relative to the mesh centre `= (rigAttachment - centreInReferencePartStuds) * scale`;
- `Human_` meshes (hands, feet, peg, stump) take `sizeStuds`, `centreInReferencePartStuds` and `rigAttachments` from
  `characters-human-body-v1.json`, scaled with the people spec's `bodyTypes`. That older spec lacks `LeftGripAttachment`,
  `LeftFootAttachment` and the `(-90, 0, 0)` rotation of `RightGripAttachment`: keep the reference rig's values for those;
- `hipHeightStuds[type]` gives the hip height, assuming the HumanoidRootPart's `RootRigAttachment` on its bottom face.

The generator checks this rule against its own assembly (tolerance 0.001 stud). Nothing is verified in Studio.

## Human culture clothes (draft, not verified in Studio)

Original designs; films and series are a mood reference only, no emblems. The composer draws the culture first
(`cultureGroups` in the people manifest). `lowfolk` is the earlier look (old `common`/`bandit` values are now tags).

| culture | silhouette (signature pieces are always worn) | palette | tells it apart from the front |
|---|---|---|---|
| horsefolk | flared split riding coat to above the knee, leather shoulder yoke with fur, braid trim, wrapped shins | green, straw, rust | brown yoke, wavy hem, wrapped shins |
| stonecity | straight long coat, tall collar, short shoulder capelet, broad sash | deep blue; white and grey as trim only | collar above the chin line, all blue, grey sash |
| village | loose smock with rolled sleeves, full apron (bib and skirt), hood or headscarf | earth brown, linen, ochre | pale apron, bare forearms |
| rangers | hip-length layered jerkin, hood up, fur-collared mantle with clasp, long asymmetric cloak, cross-straps | moss, bark, storm grey | hood and mantle, no coat skirt |

Compared on one sheet with the same two bodies: `assets/previews/characters-human-people-v1/cultures/lineup-*.png`
(local renders, not committed). Weakest pair: stonecity and horsefolk share the knee-coat outline; collar, sash,
colour and shin wraps separate them.

Long garments are split: the hip band is rigid on LowerTorso, two overlapping halves below it are rigid on the
UpperLegs, so there is no open slit. Shoulder caps are rigid on the UpperArms.

Meshes come from `tools/gen/characters/human_outfits.py`, fitted to five body families; at most 2000 triangles per
piece (head pieces 3000). A person may use at most `maxTriangles` = 36000
(a project target, not a verified Roblox limit; raised from 30000 for the detailed armour, seeded civilians stay below
30000); culture pieces are never dropped. The orc kit keeps its own limit of 30000.
Every slot draws from its own seed stream (`recipeVersion` 4). Seeds 0..999 are pinned by sha256.

Gates (`qa_folk`, every body type of the manifest, each with a counter-check):

- cloak (rangers) and every long hem end above the knee;
- cloak: at most 6 leg vertices through it standing, bent, raised or in a stride; arm vertices 0 standing, at most
  50 posed;
- thigh halves: at most 6 vertices of the own shin or of the other leg beyond them in any of the four poses;
- hip seam: at most 6 of 384 rays reach the trousers through the coat (standing) or skin through coat and trousers
  (posed).

Over-limit cases waived by the `knownFlaws` table in `assets/characters/human-people.manifest.json` (the only list;
measured values are repeated in the people spec under `fitQa.folk.knownFlaws`). Only measured thigh-half and hip-seam
counts can be waived, each up to its ceiling; a case above it, an unlisted case over the normal limit of 6, or a listed
case back within the limit fails the generator, and "check vacuous" errors cannot be waived. These civilian garments
are deferred by the owner and were not retuned:

| Body types | Garment, pose | Measured (normal limit 6) |
|---|---|---|
| thin, tall | Horse_Panel, bent | shin 8, other leg 10 vertices |
| thin, tall | Village_Panel, stride | 7-9 vertices |
| female-thin, female-tall | Horse_Panel, bent | 16-29 vertices |
| female-thin, female-tall | Stone_Panel, bent | 30-39 vertices |
| female-thin, female-tall | Village_Panel, stride | 8-9 vertices |
| female-short | Ranger hip seam, standing | 26 of 384 rays |

These counts are measurements; the local renders under `assets/previews/characters-human-people-v1/female-types/` do not
show the penetrations clearly.

Other known flaws (draft art, not verified in Studio or with real animations):

- the rigid ranger cloak does not give way to a swung arm and shows little from the front;
- sitting and running are not checked; thigh halves tip and show their inner side in the bent pose, and the band
  shows as a ledge above them;
- cloak against the thigh halves, mantle and caps against hair and hood, and pouches or arm wraps against the
  culture clothes are not checked;
- raised arms separate the shoulder caps from the mantle;
- female bodies can show a small patch of smock through the apron bib;
- bare-skin coverage (rolled sleeves included) is not sampled for culture outfits;
- the trouser layer check is only meaningful where its counter-check is non-zero;
- arm wraps, armbands and pouches are shared by several cultures and do not identify one.

## Armour styles (`steel` and `leather` built)

`armourStyles.<id>` in the human manifest declares a style's `families`, allowed `looks`, material rule, burial limits
per piece kind, checked plate `pairs` and beard rule. An option in an armour slot is `steel` unless it names another
`style`; outside those slots (`footwear.steel_sabatons`) a style must be named, and ordinary boots have none. One
person wears one style only, helmets and sabatons included (`human-compose.mjs`, `armoured()`); beard rejections stay on
the options (`rejects`). A style without helmets declares no `helm/gorget` pair. The Blender QA runs for every
declared style (`steel` reports at `fitQa.armour`, another style at `fitQa.armour_<style>`). A style with meshes on the
UpperTorso names their piece kind as `chest` (checked against the meshes; the beard rule and the chest pairs use it).

## Leather armour (humans; draft, cuirass and skirt, built in Blender only, not verified in Studio)

Armour of the poorer warrior, style `leather`: a banded cuirass (`armour.leather_cuirass`, UpperTorso, mesh
`People_Armour_LeatherChest_<family>`): overlapping horizontal hoops, laced front with brass rivets, narrow shoulder
straps from the breast to the back rim, three overlapping shoulder flaps per side outside the strap; and a leather skirt (`pelvis.leather_pteruges`, one LowerTorso mesh
`People_Armour_PteruBelt_<family>`): a waist belt over the lower edge of the cuirass with 16 short flaps round the hips.
The strips are short and hip-only because split leg strips (one mesh per UpperLeg) missed the burial limits. Families `male`, `female`, `heavy-man` (none for `fat`, `heavy-woman`). Pick only,
Common, over the shirt, not with outer, belt, pouch or arms. Looks `leather_new`, `leather_worn` and `leather_dark`
(see below). Renders: `assets/previews/characters-human-people-v1/leather/` (flat material colours) and
`leather-looks/` (the three looks), both local; `--render DIR --only leather` renders just these.

| Measure | Measured | Limit |
|---|---|---|
| triangles per mesh | 3086 | 3500 |
| buried, standing / other poses | up to 14% / 12% (burial counter-check 31-34%) | 20% / 15% |
| leather share of the outer area | 74-78% | at least 60% |
| beards inside the cuirass | long up to 9%, very-long 19-25% | 12% (`very-long` rejected) |
| shoulder strap ends off breast and back plate | at most 0.004 studs (counter-case, former fixed ends: 0.09-0.13) | 0.02 studs |
| flaps buried, standing / bent / stride | up to 5% / 9% / 6% (counter-check 86% or more); raised up to 44%, reported only | 25% / 50% / 50% |
| flaps visible, standing / raised | at least 76% / 35% (counter-case, flaps sunk: at most 5%) | at least 60% / 30% |
| rivets visible, standing | 100% (counter-case, former shoulder rivets: 0%) | at least 50% |
| leather UVs on the cell border (the faces on the back seam) / smeared, without straps and flaps | 0.8-4% / 4-10% (counter-case, one row: 100%) | 6% / 15% |
| leather UVs on the cell border / smeared, straps and flaps | 0% / up to 3% (counter-case, no outward term: 44-51%) | 2% / 6% |

Skirt (flaps 0.36 studs below the belt):

| Measure | Measured | Limit |
|---|---|---|
| triangles per mesh | 2212 | 3000 |
| buried, whole mesh, standing / posed | up to 8.8% / 4.0% | 10% / 5% |
| dark belt edges visible from outside, standing | 100% (counter-case, old radius sampling: worst edge 0 to 42%) | at least 95% |
| buried, flaps alone, standing / bent / stride (reported only) | up to 5.9% / 6.4% / 0.9% | none |
| belt top over the cuirass hem, standing and bent | at least 0.026 studs (counter-case, skirt slid down 0.1: below 0) | at least 0.02 |
| pair `waist/cuirass`, standing and posed | skirt in cuirass up to 0.1%, cuirass in skirt 3.8% (with counter-checks) | 12% / 18% |

The flaps lie 0.004 studs inside the sampled outline: what buries them standing is mostly the hanging forearms.

Rivet visibility definition: a rivet counts as seen only along its own stored outward vector (breast rivets to the
front, strap rivets up), over the samples of its outward half. A slanted ray from another side does not show that the
rivet can be seen where it sits. The flaps use the full set of level and 45-degree views and the straight top view.

## Knight armour (humans; draft, built in Blender only, not verified in Studio)

One steel set with brass trim and leather straps, original design with its own emblem: a lantern above two river waves,
raised on a dark roundel on the breastplate (`tools/gen/characters/human_armour.py`, built by `human_people.py`; renders:
`-- --render DIR --only armour`, local folder `assets/previews/characters-human-people-v1/armour/`, closest view
`emblem-front.png`). Leather and ornate tiers and wear previews are not built.

| Slot (orc vocabulary) | Part id | R15 part | Rules |
|---|---|---|---|
| headgear | `headgear.steel_helm` | Head | open face; hides hair (both sexes), keeps the beard; excludes hat and mask |
| headgear | `headgear.winged_helm` | Head | `pickOnly`; open face; hides hair, keeps the beard; excludes hat and mask |
| headgear | `headgear.hoplite_helm` | Head | `pickOnly`; closed face; hides hair and beard; excludes hat and mask |
| headgear | `headgear.great_helm` | Head | `pickOnly`; crowned great helm, closed; hides hair and beard; excludes hat and mask |
| headgear | `headgear.kettle` | Head | `pickOnly`; battered kettle hat, open; hides hair, keeps the beard; excludes hat and mask |
| headgear | `headgear.officer` | Head | `pickOnly`; crest from ear to ear, open; hides hair, keeps the beard; excludes hat and mask |
| headgear | `headgear.sallet` | Head | `pickOnly`; long tail and bevor, closed; hides hair and beard; excludes hat and mask |
| headgear | `headgear.bascinet` | Head | `pickOnly`; tall fluted skull and beaked visor, closed; hides hair and beard; excludes hat and mask |
| headgear | `headgear.barbute` | Head | `pickOnly`; T-shaped opening, horse tail; hides hair, keeps the beard; excludes hat and mask |
| headgear | `headgear.dread` | Head | `pickOnly`; spiked helm with horns and a fan of blades, closed; hides hair and beard; excludes hat and mask |
| headgear | `headgear.warlord` | Head | `pickOnly`; boss mask with crown and great horns, closed; hides hair and beard; excludes hat and mask |
| armour | `armour.steel_cuirass` | UpperTorso | top must be shirt; excludes outer; rejects the long and very long beard |
| pelvis | `pelvis.steel_fauld` | LowerTorso | top shirt; excludes outer, belt, pouch |
| pelvis | `pelvis.leather_pteruges` | LowerTorso | `pickOnly`; top shirt; excludes outer, belt, pouch; leather style (male, female, heavy-man) |
| pauldrons | `pauldrons.steel_pauldrons` | UpperArm | excludes outer, arms |
| bracers | `bracers.steel_bracers` | LowerArm | excludes outer, arms |
| gloves | `gloves.steel_gauntlets` | Hand | rejected with hook hand |
| kneeguards | `kneeguards.steel_cuisses` | UpperLeg | thigh plates and knee cop; top shirt; excludes outer, pouch |
| shins | `shins.steel_greaves` | LowerLeg | footwear shoes or sabatons; rejected with peg leg |
| footwear | `footwear.steel_sabatons` | Foot | existing slot; rejected with peg leg |

No slot name is new against the orc parts file. Armour is picked only through `select`: seeded people never wear it
(`pickOnly` footwear, armour slot keys absent from their recipes), so recipes and `recipeVersion` 4 are unchanged.
Cultures other than lowfolk cannot pick it. The eyepatch stays allowed: its strap lies inside the helm.

**Materials.** The allowed set is `Armour_Metal` (steel, primary), `Armour_Dark` (recesses, emblem field),
`Armour_Brass` (rims, crest edge, emblem), `Armour_Leather` (belt, straps, thumb of the gauntlet), `Armour_Accent`
(plume, cloth, gem) and `Armour_Bone` (horn tips, and the pale tufts and feather of the officer helm and the sallet);
at most 6 per mesh. `Armour_Metal` covers at least 50 % of the outward-facing area of every
mesh, `Armour_Accent` and `Armour_Bone` left out of that area (`fitQa.armour.metalShare`). In `materialSlots` dark
steel and brass count as `metal`, the accent as `cloth`, bone as `trim`. All armour meshes, the first set, the
steel helm and the ten `pickOnly` helmets, carry palette UVs for the looks (next section).

**Wear and rarity rule.** A mesh never differs by wear or rarity. A runtime can show wear by changing `Color` and
`Enum.Material` of a MeshPart (player wear from `wearFromDurability`, NPC wear from the recipe). There is one MeshPart
per mesh key, so such a change acts on the whole piece, brass trim, recesses and leather included; wear on the steel
alone would need separate parts or textures. Rarity stays on the item instance. The parts allow Common and Uncommon. No
runtime does this yet, and how the four materials of one mesh arrive in Studio is not verified.

**Budget.** 90 meshes, each one mesh library entry: helmets 44 (eleven, each for four head kinds), cuirass and fauld 5 each (body
families), pauldrons, bracers, cuisses and greaves 8 each (four limb families, left and right; male and fat share),
gauntlets 2, sabatons 2. The runtime bake (`tools/kit-bake.mjs`) counts only what presets wear: 251 human keys with ten
of the new helmets, each on one head kind (limit 280).
A set is the body pieces and the most expensive helmet: 16340 triangles (limit 16500; 14990 with the steel helm). Steel
helm 1516, winged helm 2520, hoplite helm 2458, great helm 2564, kettle hat 2636, officer helm 2584, sallet 2692,
bascinet 2558, barbute 2558, dread helm 2670, warlord mask 2866 (3000 each), cuirass with gorget and emblem 2962 (3000), fauld 1088 (1200),
and per side pauldron 1192 (1300), bracer 600 (700), gauntlet 608 (700), cuisse with tasset 1308 (1500), greave 718
(950), sabaton 286 (500). A full knight with shirt, trousers, sleeves, any helmet and any beard allowed with it has at most 35318
triangles (limit 36000) on all 13 body types. All limits are project targets.

**Colours.** Under picked armour a shirt defaults to `Slate` and trousers to `SlateDark` (manifest `armourColours`);
an explicit colour wins. Patches on the clothes keep their own colours.

**Gates** (`human_armour.qa`, all 13 body types, no `knownFlaws` waivers):

- triangle budgets per mesh and set; only the allowed materials, steel on at least 50 % of the outer area (above);
  counter-checks with a foreign material and with brass or accent in place of the steel;
- poke rays: body or clothes of the same part outside a plate, standing, at most 12 rays; counter-check with the plate
  shrunk to 0.65;
- clearance to the body: share of a plate's outer area inside body or clothes of another part, per pose; the
  counter-check uses the same solids, moved together into the plate;
- every helmet option of the manifest is checked on its own by all of these gates;
- armour against armour (cuisse/fauld, gauntlet/bracer, pauldron/cuirass, cuisse knee/greave, helm/gorget): share of each plate
  inside its partner's metal or behind it, both ways, at most 12 % standing and 18 % posed; counter-check by moving
  the partner into the plate (for the direction in which the partner is large enough to reach the limit; fauld in
  cuisse reaches only the 12 % standing limit and is counter-checked against that); a plate that is missing on one side
  is an error, counter-checked by leaving out each plate once;
- beards: share of each allowed beard style inside cuirass and gorget, standing, at most 12 %; counter-check by
  moving the cuirass into the beard; rejected styles are not gated, their measured share is reported
  (`fitQa.armour.beardsRejected`);
- exported pivots (the kit's pivot gate); counter-check with a helmet exported 0.01 studs off;
- breastplate side profile per body family (`fitQa.armour.profile`, held by `tests/human-compose.test.mjs` against the
  first set's values): front-back depth of the lower rim over the greatest depth at chest level is 0.93 to 1.07 (first
  set 1.17 to 1.27), and the rim does not stand out beyond the fauld's top lame (first set 0.09 to 0.14). The emblem is
  left out of this measurement, or it would flatter the ratio.

**Shape.** The fauld is fitted to body and clothes only, not to the cuisses, is short over the thighs and lies with its
top lame under the cuirass. The cuirass is drawn in towards the waist (more for women, also at the sides) and the
plackart follows its surface; women have a more pointed plackart and slimmer pauldrons, without breast cups. The
cuisses reach round the outer back of the thigh, with their front and back edges set per limb family (`CUISSE`), and a
leather strap crosses the open back. A pointed tasset hangs on each cuisse mesh (UpperLeg) in front, outside the thigh
plate. Its size per limb family (`TASSET_SIZE`) is limited by the pair gate: cuisse in fauld is 0 % standing and 17.1 %
bent (limits 12 and 18 %). Larger tassets, or thigh plates reaching up under them, measured 19 to 28 % bent.
Pauldron caps, helm and knee wings are rounded; the helm has a low crest with a brass edge.

The ceilings against the body (standing / bent, raised, stride) record overlap of rigid parts, they do not remove it:
helmet 2/2 %, cuirass 20/20, fauld 10/5, pauldrons 5/22, bracers 30/25, gauntlets 18/10, cuisses 8/25, greaves
2/12, sabatons 10/10. The largest values are on the heavy bodies, where the hanging arms rest inside hips and belly.

**Beard rule.** The steel cuirass is rejected together with `beard.long` and `beard.very-long` (they would sit more
than 12 % inside it); civilians keep them unchanged. The only source is `rejects` of `armour.steel_cuirass` in
`human-people.manifest.json`, read by `select` and by the Blender beard gate. Gap: the parts file does not show this
rule, because `excludes` there holds `slot:<name>` entries only. A consumer of `human-people.parts.json` alone would
allow the pair; it has to use `select` or read the manifest.

Still weak: a curved band of trousers stays visible between tasset and cuisse and between the two tassets (closing it
runs into the fauld in the bent pose); on the bent thigh the fauld swallows most of the tasset; bracer against the
body on the heavy woman is at 29.6 % of 30, standing (also near their limits: gauntlets 17.2 of 18 standing, cuisse
in fauld 17.1 of 18 bent); the middle and inner side of the backs of the thighs and the
whole backs of the knees show trousers; heavy bodies keep a rim slightly deeper than the chest (ratio 1.06 to 1.07);
the neck between helm and gorget, the right forearm and elbows show skin or cloth (a bracer long enough to matter puts
more than 11.5 % of itself inside the gauntlet, standing); knees open in bent poses; the female form is still modest;
the back plate is plain; sabaton toes can show specks of the foot. Unverified: how cuirass over fauld and helm over
gorget fit under Waist and Neck rotation, because no test pose turns those joints.

**Gate changes for the look helmets** (nothing else was relaxed): helmet budget 2000 -> 3000 (equal to the head cap);
set budget 15000 -> 16500, now body pieces plus the most expensive helmet; two more allowed materials; the steel share
leaves accent and bone out. New: all helmets are gated, and the helm/gorget pair with its
own counter-check. The ceilings for burial, poke, pairs and beards are unchanged. Wings against pauldrons and arms in
armour are not gated, only looked at in the renders. How a kept beard sits under the cheek plates is not gated either.

### Looks (knight and leather armour; Blender only, not verified in Studio)

A look is a palette texture on an unchanged mesh. `tools/gen/characters/human_helmets.py` puts every face in the fixed
cell of its material (UV layout `armour-look-v1`: 8 x 4 cells of 128 px in a 1024 x 512 PNG), for the helmets (steel helm
and the ten `pickOnly` ones) and for every body armour mesh; all other meshes keep one cell per material slot in slot
order (`material-slots`) and have no looks.

Body plates (`piece_unroll`) are unrolled round each piece's own axis with one fixed range per kind over all body
families, about half the circumference high; u = 0.5 is the front on breast plate and fauld and the outer side on limbs
(mirrored pieces mirror the rust), the sabaton goes round its long axis (toe at v = 0, seam under the sole), and the
pauldron's v also runs outwards over its domed cap. Faces across the seam are clamped to the cell's side edge.

Helmet steel is unrolled round the head over its whole cell: u is the angle (seam at the back), v the height in the fixed hull
frame (-0.95 to 0.90 stud round the reference head, the same on every head kind). What rises above that, such as the
wing tips, is clamped to the top edge of the cell. On the kettle hat, the officer helm, the sallet, the bascinet and the warlord mask v also runs on
with the way outwards past the skull (`folded_down`), so brim, nape guard, tail and beak do not smear one row of rust. All other materials sit on their cell's centre. UVs keep 8 px away
from the cell border (`inset`). That is one texel at mip level 3, so up to there no neighbouring cell bleeds in;
smaller mips are not covered. In rusty looks the steel cell carries a computed rust pattern: blotches and specks,
denser towards the bottom, continuous across the seam. Cell 6 (`Armour_Patch` in the table) only holds the rust colour
for that pattern; no mesh uses it.

| Look id | Reads as | Rust |
|---|---|---|
| `steel_new` | bright steel, brass, red accent | none |
| `steel_used` | dull steel | some, brownish |
| `steel_battered` | dark steel, dull brass and cloth | much, red-brown |
| `black_iron` | near-black iron, old gold, dark red | none |
| `bronze` | bronze, light rims, blue accent | none |

Leather looks, on the leather cuirass and skirt: `leather_new` (warm tan), `leather_worn` (dull brown with dark stains
and pale scuffs) and `leather_dark`. `scuff` (0..1) and `scuffColour` are fields of the look and paint the
`Armour_Leather` cell; a look is `worn` if it has rust or scuffs. The leather (the style's primary material) is unrolled
round the torso over its whole cell; on the nearly level shoulder straps and flaps v also runs with the way outwards.
Brass and dark faces sit on their cell's centre. A surface is smeared where the unroll gives less than 8 texels per stud
in its worst direction.

- Source: `assets/characters/human-armour-looks.json` (cells, inset, colours and amount of rust, read by both generators). Palettes:
  `assets/characters/human-armour-looks/<id>.png`, written by `node tools/armour-looks.mjs generate` (`--check` compares
  the pixels). Test: `tests/armour-looks.test.mjs`.
- Blender gate: every UV of the armour meshes lies in its material's cell inside the inset (`fitQa.armour.lookUvs`);
  counter-checks with one corner moved into the inset and with the default layout.
- `meshLooks` in the people spec names the UV layout and the allowed looks (stable id -> palette file) per mesh, apart
  from the geometry in `meshes`. The parts file does not show looks.
- Contract of the runtime kit (built, see "Runtime kit"; not verified in Studio): one MeshPart per mesh has one `Enum.Material`, so plume, brass and steel
  share one surface; the look is its `TextureID`, chosen outside the mesh variant key, so five looks cost no further
  mesh library entries. The look id belongs to the preset or the item instance, never to the mesh name.
- The test export (`export_human_glb.py`) carries UVs on "Helmet" only: the body looks do not reach the exported GLB
  yet, the body parts go out with vertex colours.
- Unverified in Roblox: that `TextureID` shows the cells unblurred at a distance, how it mixes with `Color` and
  `Material`, and that the import keeps these UVs. This needs a Studio test. Each PNG would be its own upload; nothing
  has been uploaded.
- Renders: `-- --render DIR --only helmets` (local folder `assets/previews/characters-human-people-v1/helmets/`).

Weak: one rust pixel is about 0.03 stud wide, so rust is soft close up; on the feathers and the comb it is stretched
or changes from one blade to the next, because they stand off the cylinder it is unrolled on; all ten helmets have the same
rust in the same places; the plume is made of flat tufts and looks
like folded paper close up; in a look the cloth shines like the metal; ten knight presets use the new helmets, all in `steel_new`. The brim of the kettle hat
hides the eyes from the front, as in the concept; the eyes show through the sights of the great helm, the sallet and the bascinet;
the glowing eyes of the dread helm and the warlord mask are dark bands (a glow needs its own part or material);
horns share the leather colour; horns, fan and crown are not gated against pauldrons and arms in armour;
the concept's mail is left out (kettle hat: leather coif; sallet, bascinet and warlord mask: neck lames; the others: bare neck above the gorget).

## Hero and enemy presets (humans; baked, not spawned)

`assets/characters/human-presets.json` holds 1 armoured hero, 12 knights and 11 bandits in the schema of the runtime
kit presets (`kit-presets.json`), with `weaponClass`, `rank`, `combatRole` and `faction` filled.
`heroes.human` is the runtime pointer to the human hero; the commoner preset `human-hero` keeps existing.
The roles `knight-soldier`, `knight-guard` and `knight-captain` have weight 0: seeded people never draw them.
Checked by `tests/human-presets.test.mjs`.

`tools/kit-bake.mjs` bakes these presets; nothing spawns them yet. `rank`, `combatRole` and `weaponId` are hints only: server stats
(`src/server/EnemyStats.luau`) stay authoritative and unchanged.

Ten knights wear one new helmet each: footman great helm, spearman winged helm, man-at-arms warlord mask, axeman kettle
hat, sergeant hoplite helm, sentinel sallet, gatewarden officer helm, champion barbute, maiden-guard bascinet, dame dread
helm. Captain, swordswoman and the hero are bareheaded. The ten kept their ids although they look different now: a one-time
exception to "ids are never reused", because nothing had been baked or spawned from them before.

| id | faction | role | rank | combatRole | weapon |
|---|---|---|---|---|---|
| human-hero-knight | hero | knight-captain | - | - | SwordHumanArming |
| human-knight-footman | knight | knight-soldier | Normal | brawler | SwordHumanArming |
| human-knight-spearman | knight | knight-guard | Normal | guard | SpearHuman |
| human-knight-man-at-arms | knight | knight-soldier | Normal | brawler | HammerHumanFlangedmace |
| human-knight-axeman | knight | knight-soldier | Veteran | brawler | AxeHumanHatchet |
| human-knight-sergeant | knight | knight-soldier | Veteran | skirmisher | SwordHumanArming |
| human-knight-sentinel | knight | knight-guard | Veteran | guard | SpearHalberd |
| human-knight-gatewarden | knight | knight-guard | Normal | guard | SpearHuman |
| human-knight-captain | knight | knight-captain | Elite | brawler | SwordHumanBastard |
| human-knight-champion | knight | knight-captain | Boss | brawler | HammerHumanWarhammer |
| human-knight-maiden-guard | knight | knight-guard | Normal | guard | SpearHuman |
| human-knight-swordswoman | knight | knight-soldier | Veteran | skirmisher | SwordHumanArming |
| human-knight-dame | knight | knight-captain | Elite | guard | SwordHumanBastard |
| human-bandit-cutpurse | bandit | bandit-thug | Normal | skirmisher | DaggerBandit |
| human-bandit-bruiser | bandit | bandit-thug | Normal | brawler | HammerBanditMace |
| human-bandit-poacher | bandit | bandit-lurker | Normal | guard | SpearBandit |
| human-bandit-hooded-knife | bandit | bandit-lurker | Veteran | skirmisher | DaggerBanditStiletto |
| human-bandit-scarfed-woman | bandit | bandit-thug | Normal | skirmisher | DaggerBanditShort |
| human-bandit-red-axe | bandit | bandit-thug | Normal | brawler | AxeHumanHatchet |
| human-bandit-old-hand | bandit | bandit-lurker | Veteran | guard | DaggerBanditBoot |
| human-bandit-scarred | bandit | bandit-thug | Veteran | brawler | AxeHumanHatchet |
| human-bandit-enforcer | bandit | bandit-thug | Veteran | guard | HammerBanditMace |
| human-bandit-lieutenant | bandit | bandit-captain | Elite | skirmisher | SwordHumanArming |
| human-bandit-chief | bandit | bandit-captain | Boss | brawler | SwordHumanBastard |

**Visible difference.** Every pair with one of these presets, among themselves and against the runtime human presets
(read from `kit-presets.json` by the test), differs on the composed person in at least 3 areas: body mesh family,
hair with colour, beard, headwear, mask, top with colour, sleeves, outer with colour, legwear colour, footwear,
injury, each armour slot. Belt, pouch and arm wraps do not count; a hider and what it hides count once. A pair with a
bandit also differs in body mesh family, top, outer or legwear colour. Two judgement calls: beards count by shape, not
colour; under a headscarf or floppy hat hair counts only if both show hair and the colours differ. Legwear colour counts
in full although cuisses and greaves leave only small parts of it visible.

**Variant cost**, from `node tools/kit-bake.mjs`: with these presets human mesh variants 188 -> 251 (limit 280), presets
14 -> 38, baked text 102650 -> 134037 characters (limit 190000; the text includes the orc presets).

Still weak: `reference`, `lean` and `strong` share meshes, so male bodies differ by scale only; several knights differ
mainly by the other armour pieces, trouser colour, hair and beard; the knights with the new helmets have not been rendered as a lineup; weapons are not rendered; the
earlier lineup is Blender only, not verified in Studio.

## Human kit format, export and player look and bandit kit

`src/server/KitRules.luau` can also describe a human kit. Every addition is optional, so the dwarf manifest plans exactly as before (golden plans in `tests/shared/KitRulesGolden.luau`, captured before the change).

- `option.colourway`: canonical colourway of an option (mesh keys), used when it has no `byOutfit`; humans need no `byOutfit`.
- `manifest.bodyVariants = { base, shirt, trousers, shirt_trousers }`: body mesh lists that replace `slots.body`. `choice.outfit` and `choice.legs` select the key (nil or `"none"` counts as no shirt or no trousers); an outfit's `replacesBody` filters the list too.
- Optional slots `beard`, `legs`, `shins`, `footwear` and `hairstyle`: a missing slot, nil choice key or `"none"` wears nothing. Layer order: body, face, hairstyle, beard, headgear, outfit, legs, shins, footwear. Layers of the optional slots, beard, headgear and outfit carry `slot`; body and face layers do not. With `bodyVariants` the `outfit` slot needs a `none` option. The human generator's `torso` and `hair` slots are named `outfit` and `hairstyle` in the manifest. An unknown id in an optional slot wears nothing.
- `hairstyle` meshes are dropped while `choice.headgear` is not `"none"`. It is independent of `slots.hair` (the headgear extra) and `choice.hair` (the rgb colour).
- A `footwear` option may carry `hipHeight`, which overrides the outfit's.
- `KitRules.problems()` checks all new mesh keys, the four variant keys and the `hipHeight` range (0 to 20 exclusive).

Export: `blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/export_human_kit.py` writes `kit_human_m.glb` (105 meshes) and `kit_human_f.glb` (103 meshes) to `assets/export/race-heroes-v1/kit/` (ignored by git) and the generated `src/server/KitManifestHumanM.luau` and `KitManifestHumanF.luau`. It reuses `kit_split.py` and the helpers of `export_hero.py`.

- One colourway per option: the fixed colours of the first preset in spec order that wears it (the run prints each as `COLOURWAY`). The body paints "shirt" and "trousers" alone and the women's ponytail, which no preset shows, come from the `.blend` library in the colours of the hero preset. So a preset worn through the manifest has the generator's geometry, skin and hair colours, but can show cloth, leather and metal in another option's canonical colour; hero, wayfarer and underwear match in every colour.
- `face` and `outfit` list all their meshes under `meshes`: `plan()` reads no `colourway` for these two. `hairSide` tints the brows.
- The export stops unless every preset, rebuilt from the parts, equals its baked meshes (all triangles; colours of tinted meshes, and of fixed ones for the preset that defines the colourway). `tests/shared/KitRulesCases.luau` checks `problems()` and compares the plan of every preset with the triangles per part of its spec recipe.

### Human player look (Studio UNVERIFIED)

A Human player wears the kit (assets 92413348831447 man, 71970169358468 woman) and picks body, skin tone, face, hairstyle, hair colour and, as
a man, beard: character sheet (K), then Look.

- `FigureLibrary.RACE_KITS` maps race and body to a `KITS` entry (`Human_m`, `Human_f`). The worn figure is named in the
  attribute `EldoriaFigure` (`kit_human_m`, `kit_human_f`).
- `KITS.Human_m_robelior` (two assets: `KitManifestRobeliorHumanM` base and `KitManifestRobeliorHumanMKnight`, ids `FigureLibrary.ROBELIOR_BASE_ASSET_ID` / `ROBELIOR_KNIGHT_ASSET_ID`) is not in `RACE_KITS`: `kitId` returns it for a male human once both assets built, else `Human_m`, else the legacy body (id 0 skips the load). While it is still loading, `kitReady` and `kitPlan` give nothing for a male human even if `Human_m` is built, so an early joiner waits (`awaitFigures`) and then gets the final kit. The knight pieces are folded into outfit `knight_lion` of a merged copy; `kitPlan` translates the whole look to Robelior ids, wears the knight outfit (or `leather`, see below) and sets headgear, legs, shins and footwear to `none`. UNVERIFIED in Studio.
- Outfit `leather` of that kit (`KitManifestRobeliorHumanMLeather`, `FigureLibrary.ROBELIOR_LEATHER_ASSET_ID` 138253540225453, seen in a Hub Play session with the code loaded at runtime) is optional: it is
  added to the built kit only after its asset loaded and passed the checks; otherwise the kit is the knight kit as before. Only a choice with
  `outfit = "leather"` wears it, and nothing makes that choice yet: `LookData`, the default, the women and the bandits are unchanged.
- `LookData` options with `body` exist for that body only. A stored choice of the other body stays stored and counts as unchosen, so
  `kitChoice` always returns ids of the worn body's manifest and changing the body back restores the look. A woman has no beard slot.
- Clothes come only from worn items (`HumanKitClothes`): `LeatherCap` = cap, `IronHelm` = kettle hat, `LeatherJerkin` = outfit `trapper`,
  `PaddedTrousers` = `trousers`, `TravelBoots` = `boots`. An empty slot is `none` (underwear); gloves stay invisible and `shins` is always `none`.
  `EldoriaRaceSystem` reads the worn items on every wear; a change of equipment dresses again only if the clothes differ
  (docs/INVENTORY-DESIGN.md, S5b).
- If the asset of the chosen body does not load, the previous human look and its hair, face and skin slots are used.
- Session only (#12); the choice for the selected race crosses realm gates.

### Bandit figures (enemies; Studio UNVERIFIED)

Bandits (the Bandit Captain and the bandit of the first quest are the same type) wear one of six ready-made Robelior bandits
(`robelior_bandit_a` to `_f`, wired in code, not walk-tested).

- `FigureLibrary.RACES` lists the six assets. `src/server/BanditFigureManifest.luau` holds their mesh sizes and offsets in the
  `RosterManifest` shape, on the body of `KitManifestRobeliorHumanM`; `tools/gen/characters/export_bandit_manifest.py <JSON folder>`
  writes it. The meshes carry bare part names; a second mesh of a part is `<Part>__2`.
- `FigureLibrary.variantFor` picks the figure from the spawn seed among the loaded ones, so a spawn point keeps its figure.
- Players do not wait for the bandit assets (`librarySettled`, `awaitLibrarySettled`); enemy spawners do. The first quest waits 6 s at most.

While none of the six is built, bandits wear the Robelior male human, the kit the male human player wears:

- `FigureLibrary.ENEMY_KITS` maps the enemy type to that entry of `KITS` (`Human_m_robelior`), an outfit and an outfit tint.
- Per spawn the face, beard, hairstyle and skin tone come from the manifest options and the hair colour from the manifest presets. Every
  bandit wears outfit `knight_lion`, no headgear; `outfitTint` (dark brown) is multiplied into the layers with `slot = "outfit"` only. The
  rolls are `EnemyStats.unit(seed, KIT_STREAM + slot)` on the server, so a spawn point keeps its look over respawns and servers.
- `FigureLibrary.enemyModel` builds a new rigid R15 model per spawn, like the roster figures (`Source`, `RigStyle = "Parts"`). Only the mesh
  library stays in memory.
- Spawners wait for `settled("Bandit")`, which is settled when the six figures and the Robelior kit are done, however their loads end. If the kit is
  not built either (an asset does not load, a mesh is missing, double or out of proportion), bandits keep the `CreatureFactory` look and the server warns once.

### Earlier bandit kit (uploaded, no longer loaded by the game)

`tools/gen/characters/export_bandit_kit.py` writes `kit_bandit.glb` (ignored by git) and `src/server/KitManifestBandit.luau`: 110 meshes in this
format, without `bodyVariants`, plus `hairColours`, a random `order` per slot and `conflicts` (pairs that must not be worn together; `KitRules`
does not read them). The upload is asset 121604607545293. Bandits wore it until 2026-12-28; the manifest and its tests stay.

- `FigureLibrary.mix` picks one option per slot from `order` (none that conflicts with an earlier slot), a skin tone and one hair colour. Only
  its tests use it now.
- 13 of the 110 meshes are thinner than 0.05 studs at the imported scale (brows, broken nose details, ponytail band, linen sleeve). If the
  engine clamps them, the proportion check refuses the whole kit; check this first in Studio.
