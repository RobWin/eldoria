"""Enemy "Bandit" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_bandit.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Tan head (the shared player head) with angry brows and smirk under a slate hood, red scarf (mantle slot), dark leather jacket with a diagonal front strap and crossed
straps on the back, shoulder pads, bracers with gold bands, belt with pouch, ragged skirt, dark gloved block fists and brown boots. Hands stay empty (no daggers).
Head part top 5.3 studs; the hood reaches higher. Shared body and gear: enemy_toy_common.py. Own procedural work, deterministic.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402
import enemy_toy_robe as RB  # noqa: E402

np = D.np
from toy_lib import sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-bandit-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-bandit.parts.json", "assets/characters/robelior-bandit.presets.json"
DEFAULT_PRESET = "bandit_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.3
SCALES = TC.fit_scales(TARGET_TOP)

BASE = dict(skin="#DE9345", ink="#22150c", hood="#4F4652", hood_in="#241F28", trim="#7A5540", scarf="#B42A28", scarf_dk="#8C1E20", cloth="#46342F", cloth_dk="#322521",
            glove="#3D2C28", trousers="#362B29", leather="#6E4530", leather_dk="#4A2D20", strap="#553423", boot="#75492F", cuff="#53362A", sole="#35231B", gold="#D9A23C", rim="#9A6E3C")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, skin="#C98C54", hood="#55525A", hood_in="#29272D", trim="#6B5A4A", scarf="#8E4A3C", scarf_dk="#6E382E", leather="#5E4838", leather_dk="#3F3025", gold="#998159", rim="#6E5A44", boot="#634C3A")
TIERS["Rare"] = dict(BASE, hood="#36503A", hood_in="#1B2A1F", trim="#4E6E50", scarf="#2F6A52", scarf_dk="#22503E", cloth="#3A3A30", cloth_dk="#29291F")
TIERS["Legendary"] = dict(BASE, hood="#2E2A30", hood_in="#141116", trim="#B98A3C", scarf="#C4161E", scarf_dk="#8E0E16", cloth="#2E272B", cloth_dk="#1F1A1D", leather="#3C2C2C", leather_dk="#281D1E", gold="#F2C34C", rim="#D8A83E", boot="#43343A", cuff="#2C2227")
P = {}


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["cloth_dk"], pelvis=P["trousers"], upper_arm=P["skin"], lower_arm=P["cloth_dk"], hand=P["glove"], leg=P["trousers"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["skin"])


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"])


def face(kit, g, slot, opt):
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"]))


def hood(kit, g, slot, opt):
    TC.hood(kit, g, slot, opt, P["hood"], P["hood_in"], P["trim"], collar=False)


def scarf(kit, g, slot, opt):
    """Red scarf: a thick rolled cowl round the neck and shoulders and a pointed cloth hanging over the chest."""
    z0 = g.z0
    t = np.radians(np.linspace(0, 360, 22, endpoint=False))
    back = np.clip(-np.cos(t), 0, 1)                              # the roll hangs lower and further out at the back, below the hood
    ring = np.stack([.84 * np.sin(t), -(.64 + .06 * back) * np.cos(t), z0 - .07 - .08 * np.clip(np.cos(t), 0, 1) ** 2 - .16 * back], 1)
    out = [sweep(ring, .19, .17, (0, 0, 1), P["scarf"], 10, 24, 2.3, True)]
    low = np.stack([.86 * np.sin(t), -(.66 + .05 * back) * np.cos(t), z0 - .26 - .12 * np.clip(np.cos(t), 0, 1) ** 2 - .18 * back], 1)
    out.append(sweep(low, .09, .08, (0, 0, 1), P["scarf_dk"], 8, 24, 2.3, True))
    surf = TC.chest(g)
    rows = [(z0 - .10, .76), (z0 - .19, .71), (z0 - .42, .58), (z0 - .72, .31), (z0 - 1.00, .02)]
    pts = lambda o: [[(x, surf(x, z, o), z) for x in np.linspace(-hw, hw, 9)] for z, hw in rows]  # noqa: E731
    out.append(RB.slab(pts(.10), pts(-.01), P["scarf"]))
    for x0, x1, z1 in ((-.50, -.07, z0 - .82), (.42, .06, z0 - .70)):
        fold = TC.lay(surf, ((x0, z0 - .30), ((x0 + x1) / 2, (z0 - .30 + z1) / 2 - .03), (x1, z1)), .105, step=.10)
        out.append(sweep(fold, .030, .02, (0, -1, 0), P["scarf_dk"], 4, len(fold), 3.0))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def jacket(kit, g, slot, opt):
    w, z0 = g.w, g.z0
    out = [TC.jacket(g, P["cloth"])]
    left, right = (.68, z0 - .36), (-.60, w + .12)
    surf = TC.chest(g)
    out.append(TC.strap(g, left, right, P["strap"], -1, off=.025, surf=surf))
    x = .06
    z = left[1] + (right[1] - left[1]) * (left[0] - x) / (left[0] - right[0])      # on the strap
    out += [TC.diamond((x, surf(x, z, .05), z), .17, .17, P["gold"]), TC.diamond((x, surf(x, z, .10), z), .075, .075, P["leather_dk"], depth=.025)]
    out.append(TC.strap(g, (-.68, z0 - .22), (.60, w + .12), P["strap"], 1, off=.022, surf=surf))
    out.append(TC.strap(g, left, right, P["strap"], 1, off=.032, surf=surf))
    z = w + .66
    out += [TC.diamond((0, surf(0, z, .055, 1), z), .15, .15, P["gold"], (0, 1, 0)), TC.diamond((0, surf(0, z, .10, 1), z), .065, .065, P["leather_dk"], (0, 1, 0), .025)]
    kit.put(slot, opt, "UpperTorso", "fixed", out)
    xa, sh = g.xa, g.sh                                           # short sleeves: only a strip of the arm stays bare above the bracers
    kit.lr(slot, opt, "UpperArm", "fixed", [TC.blk([(sh - .42, xa, 0, .385, .385, .16), (sh + .23, xa, 0, .39, .39, .18)], P["cloth"], bevel=.12)])


def pads(kit, g, slot, opt):
    TC.shoulders(kit, g, slot, opt, P["leather_dk"], P["rim"])


def bracers(kit, g, slot, opt):
    TC.bracers(kit, g, slot, opt, P["leather"], P["gold"])


def belt(kit, g, slot, opt):
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["strap"], pouches=((-.58, -1),))


def tasset(kit, g, slot, opt):
    TC.tasset(kit, g, slot, opt, P["cloth"], P["leather"], depth=.55)


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.bandit_body": (body, "bandit_body"), "head.bandit_head": (head, "bandit_head"), "eyes.bandit_ink": (eyes, "bandit_ink"), "face.bandit_smirk": (face, "bandit_smirk"),
    "hood.bandit_hood": (hood, "bandit_hood"), "mantle.bandit_scarf": (scarf, "bandit_scarf"), "torso.bandit_jacket": (jacket, "bandit_jacket"),
    "shoulders.bandit_pads": (pads, "bandit_pads"), "bracers.bandit_bands": (bracers, "bandit_bands"), "belt.bandit_pouch": (belt, "bandit_pouch"),
    "tasset.bandit_leather": (tasset, "bandit_leather"), "boots.bandit_boots": (boots, "bandit_boots"),
}
NOTES = {
    "body.bandit_body": "Blocky R15 body: tan upper arms, dark gloved block fists, dark trousers.", "head.bandit_head": "Tan head in the shape of the player head (shared Robelior form).",
    "eyes.bandit_ink": "Black oval eyes.", "face.bandit_smirk": "Angry slanted brows and a smirk.", "hood.bandit_hood": "Slate hood with face trim and a flush back seam.",
    "mantle.bandit_scarf": "Red scarf: rolled cowl and pointed cloth over the chest (mantle slot).", "torso.bandit_jacket": "Dark jacket with a diagonal front strap and crossed back straps with gold buckles.",
    "shoulders.bandit_pads": "Dark leather shoulder pads with rims.", "bracers.bandit_bands": "Leather bracers with gold bands.", "belt.bandit_pouch": "Broad belt with square gold buckle and a pouch.",
    "tasset.bandit_leather": "Split dark skirt with a leather hem.", "boots.bandit_boots": "Big brown boots with cuffs and dark soles.",
}
_all = ["body.bandit_body", "head.bandit_head", "eyes.bandit_ink", "face.bandit_smirk", "hood.bandit_hood", "mantle.bandit_scarf", "torso.bandit_jacket", "shoulders.bandit_pads",
        "bracers.bandit_bands", "belt.bandit_pouch", "tasset.bandit_leather", "boots.bandit_boots"]
PRESETS = {"bandit_common": ("Common", [p for p in _all if not p.startswith("shoulders.")]), "bandit_uncommon": ("Uncommon", _all),
           "bandit_rare": ("Rare", _all), "bandit_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="BANDIT", id=ID, script="enemy_bandit.py", race="bandit", role="raider", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=19000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("hood",),
    current_ids=True, helpers="enemy_toy_robe.py, enemy_common.py",
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without shoulder pads.",
    description="Enemy Bandit in the blocky toy style of the owner's enemy overview sheet: tan head shaped like the player head with brows and smirk under a slate hood, red scarf, dark jacket with straps, shoulder pads, bracers, belt with pouch, split skirt, dark gloved fists and brown boots. 15 rigid R15 parts plus separate gear meshes; head part top 5.3 studs, the hood reaches higher; hands empty.",
    weapon_note="hands stay empty, the daggers of the sheet are not baked; the game attaches one weapon at runtime (src/server/EnemyWeapons.luau, template Bandit, also the Bandit Captain). This model is wired behind the switch EldoriaEnemyRigs (default off), melee only; not playtested.", wired=True,
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
