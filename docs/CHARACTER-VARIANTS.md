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

Bandits: 14 recipes in `tools/gen/characters/human_bandit.py`, renders in
`assets/previews/characters-human-bandits-v1/`. "built" means draft art, Blender renders looked at by the
authoring session only (no independent review); not wired into the game, not uploaded, not studio verified.
The human body underneath is a preview draft.

Skin-gap check (`coverage` in `human_bandit.py`, part of its QA; per-recipe counts in the bandit spec under
`skinCoverage`): rays from outside at the waist band, shins, shoulders (cloth-claimed only) and knee fronts, in
the standing and `BENT_POSE` poses. Named allowances: shirt holes, sleeveless arms, torn hem without boot or
wraps, peg leg (right lower leg). QA fails on any bare ray standing (waist, shin, shoulder) or bent at the knee.
Bent shoulder rays are recorded, not gated. Bare rays before -> after the fix:

| Recipe | Waist | Shin (standing) | Shoulder (standing) | Knee (bent) | Shoulder (bent) |
|---|---|---|---|---|---|
| fat-odo | 0 -> 0 | 697 -> 0 | 0 -> 0 | 24 -> 0 | 4 -> 3 |
| big-bram | 0 -> 0 | 697 -> 0 | 0 -> 0 | 24 -> 0 | 68 -> 21 |
| greasy-hamm | 0 -> 0 | 0 -> 0 | 0 -> 0 | 13 -> 0 | 4 -> 2 |
| thin-wat | 18 -> 0 | 697 -> 0 | 6 -> 0 | 50 -> 0 | 18 -> 0 |
| nib | 126 -> 0 | 0 -> 0 | 0 -> 0 | 50 -> 0 | 0 -> 0 |
| bull-garr | 0 -> 0 | 0 -> 0 | 0 -> 0 | 14 -> 0 | 60 -> 15 |
| stumpy-jek | 144 -> 0 | 0 -> 0 | 0 -> 0 | 10 -> 0 | 5 -> 3 |
| old-tam | 0 -> 0 | 697 -> 0 | 0 -> 0 | 19 -> 0 | 5 -> 3 |
| long-silas | 142 -> 0 | 0 -> 0 | 2 -> 0 | 108 -> 0 | 11 -> 0 |
| hook-harl | 0 -> 0 | 697 -> 0 | 2 -> 0 | 108 -> 0 | 59 -> 9 |
| rusk | 0 -> 0 | 697 -> 0 | 0 -> 0 | 0 -> 0 | 1 -> 0 |
| gallows-finn | 131 -> 0 | 697 -> 0 | 0 -> 0 | 0 -> 0 | 1 -> 0 |
| crow-pell | 18 -> 0 | 697 -> 0 | 6 -> 0 | 0 -> 0 | 12 -> 0 |
| peg-orrin | 130 -> 0 | 0 -> 0 | 2 -> 0 | 42 -> 0 | 10 -> 0 |

The check samples fixed windows in two poses only; it says nothing about other poses, animations or Studio.

Dyes: every recipe remaps a few `Bandit_` materials (moss, rust, slate, ochre, mud, faded plum, undyed linen;
patches included) on object-linked slots, like the skin tone. Meshes and triangle counts are shared and unchanged;
the vest cloth has its own material `Bandit_Jerkin` so a dye leaves belts and boots alone. Each recipe's remap and
target sRGB values are in the bandit spec under `samples.<name>.palette`. QA fails on a remap key that is not on a
worn piece, an unknown target, two materials of one piece becoming equal, two bandits with the same torso colours,
or a recipe without a torso or leg window in the skin-gap check.

Unverified: per-recipe palette in Studio (the blend holds library pieces only, so the dyes appear only in renders
and in the spec).

## Orcs — second session

| Item | State |
|---|---|
| Body shapes on the orc body | planned |
| Faces, tusks, hair, injuries | planned |
| Clothes and armour sets | planned |
| Assembled orc enemies (needed first: enemies of human and elf players) | planned |

## Elves — second session

| Item | State |
|---|---|
| Elf body, shapes, faces, hair | planned |
| Clothes, armour, assembled variants | planned |

## Dwarves — second session

| Item | State |
|---|---|
| Dwarf body, shapes, faces, beards | planned |
| Clothes, armour, assembled variants | planned |
