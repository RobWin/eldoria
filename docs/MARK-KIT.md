# Mark kit (`env-markkit-*`)

Status 2026-12-24: built locally in Blender, first QA done. **Not imported, uploaded or placed.** Previews were reviewed only by the building agent; the work is a first pass, not finished art.

Two original colossal wardens that flank a river pass, carved into cliff plinths: the Spear Warden (hooded pointed helm, forked beard, long spear in the right hand, hanging lantern in the left) and the Shield Warden (winged crest helm, tower shield, grounded sword).

Generator: `tools/gen/mark_kit.py` (`-- --only key,key`). Preview: `tools/gen/mark_preview.py -- spear|shield|pair|MODULE [shot]` into `assets/previews/mark-kit-assembled/` (not in Git).
Frame: studs, front = -y, z up. Every module of one warden shares ONE origin (ground centre of the plinth top; the plinth top is at z = 50 in the module coordinates), so place all modules of a warden at the same point. Origin and ground-contact QA are waived on purpose (`eldoria_waive`).

| Module | Meshes | Tris (per mesh) |
|---|---|---|
| `warden-spear-robe` | 2 | 2856, 1684 (+28 gold) |
| `warden-spear-body` | 3 | 2850, 2010, 2460 (+206 gold) |
| `warden-spear-head` | 3 | 2896, 1392, 2728 (+160 gold) |
| `warden-spear-spear` | 1 | 780 |
| `warden-spear-lantern` | 2 (one glow, Neon) | 564, 60 |
| `warden-shield-robe` | 2 | 2772, 1388 (+264 gold) |
| `warden-shield-body` | 3 | 2850, 1362, 2460 (+542 gold) |
| `warden-shield-head` | 3 | 2896, 2120 (+184 gold) |
| `warden-shield-shield` | 3 | 1556 (+990 metal) |
| `plinth-a`, `plinth-b` | 1 each | 2900 |
| `cliff-niche` | 3 | 2899, 2900, 2899 |

Height about 362 studs from the plinth foot (figure 312 on a 50 plinth); spear tip about 410. Materials: only the uploaded Ironpeak sheets (`rock` = plaster-wall cell, never cut; gold/iron patches). Collision: box proxies per module in each spec; visual meshes CanCollide = false.

## Known limits
- 2026-12-24: `assets prepare` run for all 12 modules (four-view previews in `assets/previews/env-markkit-*`), pair rendered (`mark-kit-assembled/pair-*.png`). Robe folds were aliased (too few columns per wave: stair-stepped rear pleats); fixed by fewer, wider folds on more columns.
- Not seen in Studio: scale, vertex colours, texture look on 300-stud forms (the stone grain repeats every 18 studs).
- Shield warden and pair now rendered once by the building agent only. The cliff-niche is crude and coarsely faceted (2900 tris per 100-400 stud piece).
- Faces and hands are simplified; folds are modest.
