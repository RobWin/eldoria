# Robelior character kit: plan and checklist

Persistent plan for the modular R15 character kit of the four races (human, elf, dwarf, orc), derived from the design
sheets. Issues: #32 and #338. Data: `assets/characters/robelior-kit.parts.json` (character and weapons items) and `assets/characters/robelior-clothing.parts.json` (clothing, maintained by the clothing session; no id appears in both), validated by
`tests/robelior-kit.test.mjs`; sidecars `characters-robelior-kit-v1` and `characters-robelior-clothing-v1`. Part schema:
[CHARACTER-VARIANTS.md](CHARACTER-VARIANTS.md#part-schema-kit-human-people) (extension fields `fits` and `states`
at the end of that section). Existing draft parts for orcs: `assets/characters/orc-variants.parts.json`.

Status: **planning, data and the human man built in Blender. The v4 kit_base and kit_knight GLBs of the human man are uploaded and used in game (male Human, Bandit; asset ids in assets/catalog/roblox-asset-ids.md; v3 is superseded; moderation of v4 is reported by another session, not verified here).** The other races and all other parts are not usable. Per-part upload states in robelior-kit.parts.json stay none on purpose: only whole-kit GLBs were uploaded. The toy human figure
(`tools/gen/characters/toy_*.py`, `assets/source/toy-human-v1.blend`) is being rebuilt: its body and
head are marked `in-progress`.

## Decisions

- Players stay R15; races differ by mesh and part scaling: orcs about 1.2-1.3x human, dwarves stocky (about 0.8x
  length, 1.1x width), elves slim. One body shape per race (human and elf male and female; dwarf and orc male only for now).
- Every item records `fits` (races) and a fitting note per race, its source sheet, planned mesh names and three states
  with evidence: **blender** (none, in-progress, done), **uploaded** (asset id listed in
  `assets/catalog/roblox-asset-ids.md`, moderation, date, SHA-256 of the uploaded file) and **usable** (= uploaded,
  Approved, wired and equipped on R15 in Studio, with place, date and evidence). A state advances only with its evidence.
- Server owns durable outcomes; this kit is presentation. Item identity stays the definition id, not the mesh.
- Upload approval, recorded 2026-12-26: asked "may I upload all files of this character kit into your Roblox account
  without asking each time?"; owner: "ja, gerne die bestehenden Modelle überschreiben". Scope: this kit only,
  into the owner's account; no publishing of the game or any production place. Uploads are NEW assets: old assets are
  kept and an existing asset id is never reused or overwritten.
- The branch must merge `origin/main` before any runtime slice.

## Ownership

| Owner | Items |
|---|---|
| `character` (this session) | bodies, heads, faces, hair, beards, ears, skin, hands, and the runtime (wear, race system) |
| `clothing` (clothing session) | torso, legs, boots, shoulders, bracers, gloves, belts, capes, helmets and hoods, backpacks, accessories |
| `weapons` (weapons session) | weapons, shields (quiver included) |

Item counts (172): character 58 (body 6, head 4, face 10, hair 19, beard 9, ears 4, skin 4, hands 2), clothing 96
(torso 16, legs 10, boots 7, shoulders 6, bracers 6, gloves 5, belt 5, cape 9, helmet 16, hood 4, backpack 5,
accessory 7), weapons 18 (weapon 11, shield 7).

## Slices

- [x] Parts file, sidecar and validation test for all sheet items (data only).
- [ ] Merge `origin/main` into the branch (required before runtime slices).
- [ ] Toy human body and head finished in Blender (`in-progress`): modular human man built and exported (see below); review of all four views per item still open.
- [ ] Bodies and heads of elf (m/f), dwarf and orc in kit format (reference: orc parts draft).
- [ ] Faces, hair, beards, ears, skin tones, hands per race.
- [ ] Export, upload to the owner's account (approval above), moderation `Approved`, record asset id and SHA-256.
- [ ] Runtime: wear on the player R15 character (`CharacterKitWear`), character creator picks, tested in a disposable
  Studio place; then `usable` per item with place, date, evidence.
- [ ] Clothing/armour items (clothing session) and weapons/shields (weapons session) tracked in the same file by their owners.
- [ ] Treasures and artifacts (later slice, owner: this session; see below).
- [ ] Hand verified fitting notes (orc 1.2-1.3x, dwarf scaling) against real meshes.

## Fit spec (`assets/characters/robelior-fit.json`)

One file that every race and every garment is built against (it is not under `assets/specs/` because
`tools/model-catalog.mjs` adapts every JSON there). Read by `tools/gen/characters/robelior_human.py`.

- **Modelling.** Each figure is modelled once at the base proportions of toy human v3 and then scaled per R15 part about
  its part centre by `races.<race>.scales / baseScales`. Body skin is the clothing block shrunk by about 0.05 studs, so
  scaling a part transforms body and garment alike and the garment still encloses the body. The export checks this at rest
  and in bent, raised and crouching poses (body vertices that were inside the worn clothes at rest must stay inside).
- **Part scales (width, height, depth).** Human is measured on the meshes (height 5.765 studs). Elf, dwarf and orc are
  **provisional multiples of the human** (about 1.05x slim, 0.81x stocky, 1.25x broad); no mesh verifies them yet.

| Part | human | elf | dwarf | orc |
|---|---|---|---|---|
| Head | [1.125, 1.044, 1.08] | [1.035, 1.044, 0.994] | [1.125, 0.96, 1.08] | [1.181, 1.065, 1.134] |
| UpperTorso | [1.14, 1, 1.16] | [0.98, 1.05, 1.021] | [1.277, 0.85, 1.276] | [1.425, 1.2, 1.45] |
| LowerTorso | [1.12, 1, 1.16] | [0.963, 1.05, 1.021] | [1.254, 0.85, 1.276] | [1.4, 1.2, 1.45] |
| UpperArm | [0.94, 1, 0.94] | [0.752, 1.05, 0.752] | [1.034, 0.85, 1.034] | [1.222, 1.25, 1.222] |
| LowerArm | [0.94, 0.95, 0.94] | [0.752, 0.997, 0.752] | [1.034, 0.807, 1.034] | [1.222, 1.188, 1.222] |
| Hand | [0.74, 1.7, 0.72] | [0.629, 1.7, 0.612] | [0.814, 1.53, 0.792] | [0.962, 2.125, 0.936] |
| UpperLeg | [1, 1.1, 1.02] | [0.85, 1.188, 0.867] | [1.1, 0.792, 1.122] | [1.2, 1.375, 1.224] |
| LowerLeg | [1, 1.034, 1.02] | [0.85, 1.117, 0.867] | [1.1, 0.744, 1.122] | [1.2, 1.293, 1.224] |
| Foot | [1.05, 1.5, 1.45] | [0.945, 1.5, 1.334] | [1.103, 1.275, 1.522] | [1.26, 1.875, 1.74] |


- **Layers and envelopes.** Standoff from the base body, in order: base (underwear 0.02) < legs and torso (0.05) <
  belt, shins, bracers (0.09 to 0.10) < shoulders (0.14, limited overhang, dome stays below the neck line and clear of the
  hair block) < cape and backpack (0.16, rigid, clear of the thigh flaps). Lower tabard halves belong to the UpperLeg parts so
  they turn with the thighs. Bracer plates stay within 0.40 studs of the forearm axis so a weapon guard has room.
- **One head for all races** (`head.form`, `tools/gen/characters/robelior_head.py`, approved by the owner on 2026-12-27): a softly rounded block
  (corner radius 0.47, chin and crown edge 0.37) without a nose; black oval eyes with a white glint, one brow shape, one mouth line. The chin lies
  0.11 below the neck joint so it sits in the scarf; the joint did not move. Built for the human; elf, dwarf and orc follow and may widen the jaw mildly
  (`Form(lower=, upper=)`). The old block (`head.corner`) stays only as the form that hair, beards and headgear are modelled on before `carry()`.
- **Speaking mouths** (`robelior_head.TALK`, `tools/gen/characters/export_robelior_mouths.py --race human|elf|dwarf|orc`): the heads have no jaw, so
  a speaking face swaps flat mouth pieces: rest, closed (m, b, p), small, mid, wide and round (o, u, sch), at most 124 triangles for an open one. The
  exporter splits the `fixed` mesh of a face into `features__*` and `mouth__*` (same points as the kit mesh) and adds the five shapes per race. The
  dwarf beards leave the mouth free since 2026-12-29 (owner: it must be visible): moustache above, beard rim below; `robelior_dwarf.py` checks that
  at least 60 % of every talk mouth shows past every beard. Built and rendered only: not uploaded, no runtime code, Studio UNVERIFIED. The dwarf
  figure uploaded earlier still has the closed beard.
- **Headgear envelope.** The cavity (`headgearEnvelope.cavity`) is a block with corner radius 0.25 around the rounded head with 0.05 standoff; it was
  moved down with the head (top 1.29, bottom -0.16 over the neck joint). `tests/robelior-kit-fit.test.mjs` checks that the head lies inside.
- **Grip and fist.** Grip attachment from the hand centre: right `[-0.03, -0.211, 0]`, left mirrored; closed smooth fist
  about `[0.645, 0.55, 0.612]` studs (human).
- **Colour.** Underwear shorts are dark (43, 42, 54). Skin meshes store sRGB ratios to the neutral tint (240, 171, 116),
  the five tones multiply it back; hair meshes store ratios to the lightest colour of their style.
- **Names.** `<slot>__<option>__<Part>__<skin|hair|fixed>`, Part = R15 part name. The Blender objects have their origin at
  the R15 part centre; the GLB holds rest-pose figure coordinates like the other kits and the manifest offset is the
  bounding-box centre relative to the part centre. The parts files name the item slot (torso, boots, helmet, hood, hair),
  the runtime kit the wear slot (outfit, footwear, headgear, hairstyle). `KitRules` wears face, beard,
  headgear, outfit, hairstyle, legs, shins, footwear, shoulders, belt and bracers; gloves and cape are manifest data (the knight pieces of the human are
  folded into his outfit). The orc man exists as such a kit since 2026-12-29, see "Orc as a modular kit" in [CHARACTER-VARIANTS.md](CHARACTER-VARIANTS.md).
- **Clothing ownership.** The knight pieces exported in `kit_robelior_human_m_knight.glb` are *fit references*. The clothing
  slots belong to the clothing session; this session does not change any state in
  `assets/characters/robelior-clothing.parts.json` (`tests/robelior-kit.test.mjs` enforces the owner per slot).

## Modular human man (built, slice 2)

`mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/export_robelior_kit.py -- --qa --save-blend`
(geometry `robelior_human.py`, reusing `toy_human.py` and `toy_lib.py`) writes `kit_robelior_human_m_base.glb` and `kit_robelior_human_m_knight.glb`
(`assets/export/robelior-kit/`, git-ignored), the manifest fragments `KitManifestRobeliorHumanM.luau` (race, label, glb, body, meshes,
bodyVariants, slots, skinTones, presets) and `KitManifestRobeliorHumanMKnight.luau` (race, glb, meshes, slots), the source
`assets/source/robelior-human-m.blend` and the spec `assets/specs/robelior-human-m-v1.json`.

- **Base GLB:** 35 meshes, 112,920 triangles, 2,800,780 bytes: body (14 skin parts plus dark shorts), five faces (smirk, open smile, neutral, scarred cheek cut
  into the skull, laughing with closed eyes), standard ears, four hairstyles (tousled brown 10,696, messy blond 10,856, swept red 9,752, tied-up black 7,464
  triangles), three beards. Largest mesh: 19,088 triangles (scar face, dense so the cut stays clean), just under the cap of 20,000 (the generator asserts every mesh stays below it).
- **Knight GLB (fit references, clothing session owns these slots):** 29 meshes, 85,456 triangles, 2,562,216 bytes: outfit (tabard, scarf, sleeves, coat
  skirt, tabard flaps), legs, belt, shoulders, bracers, gloves, shins, footwear and the rigid blue cape with a gold lion, cut at the waist (upper and
  lower piece). Largest mesh: 10,728 triangles (outfit on the upper torso). Both GLBs together hold 198,376 triangles (the `triangles` of the spec); that is
  every option at once, far above a per-character budget. The hair meshes are not thinned, no thinning is planned at the moment; a worn figure has not been
  budgeted or measured yet.
- **Human scales and hip height (v3):** height 5.765 studs (v2: 5.578). The legs grew by another 10 % (UpperLeg 1.0 to 1.1, LowerLeg 0.94 to 1.034; v1:
  0.8 and 0.74), the coat skirt and the lower tabard are shorter so more leg shows. The hip height is 2.4483 studs (root attachment above the sole)
  for bare feet and boots alike (v2: 2.2615; standard R15: 2.19); the manifest `hipHeight` is that measured value. The cape hem hangs a fixed 0.80
  studs above the floor (`CAPE_HEM`), whatever the leg length. The leg multiples of elf, dwarf and orc apply to the human legs, so their drafts grew too.
- **Upload copies:** `kit_robelior_human_m_base-v4-20261227.glb`, `kit_robelior_human_m_knight-v4-20261227.glb` and the ready-made figure
  `robelior_figure_human_m-v4-20261227.glb` with a `.json` (`export_robelior_figure.py`) replace v1 to v3 (v4: closed red hair, cape lion in the middle of the cape,
  wholly on the lower cape piece). The v4 kit files are uploaded and used in game (base 125711025222852, knight 101360452151432) and supersede v3; the ready-made figures v4 (74985343308308) and v2 are superseded and not used, the race selection preview is built from the kit.
- **Shoulders, thighs, cape:** the pauldrons are layered (dome, rim sweeps, a second gold arch with rivets, an inner steel ring) with corner studs (gold
  brackets with a rivet); the left thigh carries two steel plates with gold frames (a lower and an upper lame); the cape has a rolled collar with a
  darker lining roll behind the neck and gold leaf-and-scroll ornaments along the hem (one large, four small). All are rigid parts.
- **Flexible cape (2026-12-30, uploaded as 114153927399013):** `export_robelior_cloak.py --figure human_m_knight` joins both cape pieces into one skinned mesh (9,152
  triangles, ten bones, collar on the root bone; `robelior_cloak_human_m_knight-v1-20261230.glb`). The knight manifest names it as `cloth` with
  asset 114153927399013; the rigid pieces are the fallback. Seen in a Play session of the Hub with the code loaded at runtime.
- **Leather armour (2026-12-30, uploaded, seen in a Hub Play session with code loaded at runtime):** `export_robelior_leather.py` (geometry `robelior_leather.py`, from the clothing session's
  set, without shoulder pieces) writes `kit_robelior_human_m_leather.glb` (22 meshes, 20,376 triangles) and `KitManifestRobeliorHumanMLeather.luau`;
  `--qa` checks it, `--save-blend` writes `assets/source/robelior-human-m-leather.blend`. Its plain brown cape is skinned like the knight's
  (`export_robelior_cloak.py --figure human_m_leather`, 3,904 triangles). The torso is still two rigid pieces that meet at the waist.
- **Animation-test findings (measured by `--qa`, rigid parts, so not zero everywhere):** (1) `clash` pauldron against head: 0 points at rest, bent, swing
  and crouch, 0 points with the arms raised forward and up to 0.047 studs deep sideways (the sideways raise also puts the pauldron up to 0.057 into the
  scarf or torso); (2) the thigh against shin or boot overlap is the largest remaining gap: 0.223 studs bent, 0.098 swinging, 0.233 crouching; the
  thigh plates against shin or boot reach 0.064 at rest and 0.085 crouching; the cape against the thighs reaches 0.038 swinging, and a leg swung far back
  pushes boot and knee visibly through the rigid cape (seen in the swing render, not measured); (3) the sword is not
  part of the kit; (4) the outer pauldron overhang is 0.411 studs past the body arm and 0.352 past the clothed arm (the generator's limit is 0.45);
  (5) see hip height.
- **Enclosure QA:** skin vertices that are under clothes at rest (7,116 of 8,212) stay inside in the raised poses except the hands (0.043 studs); bent
  adds the feet (up to 0.042), crouching the feet at 0.013. The hands and feet are the worst.
- **Not matched to sheet 19:** the belt buckle and gloves are simpler, hands are plain boxes, and the pauldron layers and cape ornaments are
  approximations of the sheet, not reviewed against it. The side-by-side image is kept outside the repository with the other renders.
- **Item states:** every character-owned id that now has meshes is `in-progress`; none is `done` because not every item was reviewed in front, side,
  rear and three-quarter views. Per-part states stay as listed; only whole-kit GLBs were uploaded, and the v4 kit pair of the human man is in game (see the status line).

## Design sheet coverage

The design sheets are the owner's concept art. They are **not** in this repository (it is public); they are kept outside it, in the owner's design folder (backup `Documents\EldoriaBackup\robelior-design\`).

| Image | Status |
|---|---|
| `sheet-11` (title art: elf, dwarf, knight, orc) | covered (reference for style and weapons) |
| `sheet-12` to `sheet-15` (human kit and race line-ups) | covered |
| `sheet-16` (orc), `sheet-17` (dwarf), `sheet-18` (elf), `sheet-19` (human) | covered |
| `clothing-armor-kit-1` to `-4` | externally owned (clothing session) |
| `weapons-race-kit`, `weapons-rarity-kit`, `creatures-weapons-kit` | externally owned (weapons session) |
| treasures and artifacts sheet | not yet drawn (planned slice above) |
| `buildings-dwarf/-elf/-human/-orc` | out of scope (buildings) |
| `creature-*`, `creatures-overview`, `creatures-animation-concept` | out of scope (wildlife and creatures) |

## Treasures and artifacts (later slice, owner: this session)

Rings, amulets, talismans, crowns, rune stones, ancient coins, magic books, scrolls, gems, antique keys and mysterious
relics. Owner rule: valuable finds must differ by unmistakable shape, material and magic properties, not only by colour;
plain-looking items can also be rare and valuable. Same stylized low-poly design as the other sheets. **No design sheet
exists yet**, so these items are not in `robelior-kit.parts.json`: they are world items, not R15 body slots, and the part
schema (slot, R15 part meshes, per-race fit) does not fit them without forcing it. Decide the schema (probably the item
catalogue, not the character kit) when the sheet exists. Rarity and magic stay server-side item data.
