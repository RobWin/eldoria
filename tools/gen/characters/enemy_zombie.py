"""Enemy "Zombie" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_zombie.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Pale green head (the shared player head) with stitched scars, angry brows, a torn shoulder mantle, a brown vest with a diagonal strap and back stitches, belt with a square
buckle, a ragged tunic skirt with red stains, bare green arms with stitches and block fists, bare green legs and brown boots. Hands stay empty.
Head part top 5.3 studs. Shared body and gear: enemy_toy_common.py. Own procedural work, deterministic.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402

from toy_lib import sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-zombie-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-zombie.parts.json", "assets/characters/robelior-zombie.presets.json"
DEFAULT_PRESET = "zombie_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.3
SCALES = TC.fit_scales(TARGET_TOP)

BASE = dict(skin="#A9C87A", ink="#23190f", stitch="#6E3022", rag="#9E7647", rag_dk="#76552F", leather="#704A34", leather_dk="#4C3224", strap="#543423",
            stain="#9C3A2D", trousers="#66633F", boot="#77503A", cuff="#573827", sole="#38271E", gold="#DDA63C")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, skin="#98AE78", rag="#837259", rag_dk="#63543F", leather="#5C4A3B", leather_dk="#3F3228", gold="#9F875A", stain="#6E3A30", trousers="#55543F")
TIERS["Rare"] = dict(BASE, skin="#93C49A", rag="#6E7C6A", rag_dk="#4E5A4B", leather="#3F5058", leather_dk="#2A373E", trousers="#3F4A54")
TIERS["Legendary"] = dict(BASE, skin="#B7D468", rag="#6A2F3C", rag_dk="#47202A", leather="#3A2D35", leather_dk="#251B22", strap="#2E2028", gold="#F0C04A", stain="#C0392B", trousers="#33303A", boot="#43343A", cuff="#2C2227")
P = {}


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["leather_dk"], pelvis=P["trousers"], upper_arm=P["skin"], lower_arm=P["skin"], hand=P["skin"], leg=P["skin"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["skin"])


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"])


def face(kit, g, slot, opt):
    """Brows, a smirk and two stitched scars lying flush on the head: cheek in front (his right side), one across the back of the head (high end on his right)."""
    out = TC.brows_mouth(g, P["ink"])
    out += TC.head_stitch(g, (-.52, .56), (-.34, .22), 4, P["stitch"])
    out += TC.head_stitch(g, (.30, .56), (-.28, .96), 5, P["stitch"], back=True, length=.08)
    kit.put(slot, opt, "Head", "fixed", out)


def rags(kit, g, slot, opt):
    """Ragged vest with a front strap from his left shoulder to his right hip; stitches down the back."""
    w, z0 = g.w, g.z0
    out = [TC.jacket(g, P["leather"])] + TC.neckline(g, P["leather_dk"], .55, .26)
    out.append(TC.strap(g, (.66, z0 - .22), (-.60, w + .10), P["strap"], -1, off=.085, over=True, over_z=-.02, over_off=.02))     # over the shoulder, under the mantle
    for z in (w + .22, w + .55):
        for p0, p1 in (((-.09, z - .09), (.09, z + .09)), ((-.09, z + .09), (.09, z - .09))):
            out.append(sweep([(p0[0], g.fy(*p0, .075, 1), p0[1]), (p1[0], g.fy(*p1, .075, 1), p1[1])], .028, .02, (0, 1, 0), P["stitch"], 4, 5, 2.0))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def mantle(kit, g, slot, opt):
    """Torn hide mantle over the shoulders: top cap, ragged front flaps and back flap, ragged caps on the upper arms."""
    w, z0, xa, sh = g.w, g.z0, g.xa, g.sh
    out = [TC.blk([(z0 - .24, 0, 0, .92, .57, .22), (z0 + .03, 0, 0, .82, .50, .24)], P["rag"], bevel=.08, top=.16, m=1)]

    def flap(x0, x1, side, depth, jag, teeth):
        return TC.jagged(x0, x1, teeth, z0 - .16, depth, jag, lambda x, z, t: (x, side * (.54 + t), z), .075, P["rag"])

    out.append(flap(-.90, -.12, -1, .16, .30, 3))
    out.append(flap(.12, .90, -1, .16, .30, 3))
    out.append(flap(-.90, .90, 1, .30, .28, 6))
    out.append(TC.collar_edge(g, P["rag_dk"], .30, .30, .06))
    kit.put(slot, opt, "UpperTorso", "fixed", out)
    cap = [TC.blk([(sh - .02, xa + .02, 0, .42, .42, .17), (sh + .30, xa, 0, .40, .40, .19)], P["rag"], bevel=.08, top=.17, m=1)]
    for side in (-1, 1):
        cap.append(TC.jagged(xa - .40, xa + .44, 2, sh + .06, .06, .22, lambda x, z, t, side=side: (x, side * (.39 + t), z), .06, P["rag"]))
    cap.append(TC.jagged(-.41, .41, 2, sh + .06, .06, .26, lambda y, z, t: (xa + .39 + t, y, z), .06, P["rag"]))
    kit.lr(slot, opt, "UpperArm", "fixed", cap)


def arm_stitches(kit, g, slot, opt):
    """Stitched scars on the outer and front side of the arms (different heights left and right)."""
    xa, el, wr = g.xa, g.el, g.wr
    for side, s in (("Left", 1), ("Right", -1)):
        ux = s * (xa + .375)
        up = TC.stitch((ux, -.20, el + .28 + .08 * s), (ux, .20, el + .40 + .08 * s), 4, P["stitch"], (s, 0, 0), .09)
        up += TC.stitch((s * (xa - .22), -.375, el + .22), (s * (xa + .22), -.375, el + .34), 3, P["stitch"], (0, -1, 0), .08)
        up += TC.stitch((s * (xa - .2), .375, el + .34), (s * (xa + .2), .375, el + .22), 3, P["stitch"], (0, 1, 0), .08)
        kit.put(slot, opt, side + "UpperArm", "fixed", up)
        lx = s * (xa + .345)
        low = TC.stitch((lx, -.18, wr + .34), (lx, .18, wr + .26), 3, P["stitch"], (s, 0, 0), .08)
        kit.put(slot, opt, side + "LowerArm", "fixed", low)


def belt(kit, g, slot, opt):
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["strap"], pouches=())


def tasset(kit, g, slot, opt):
    depth = .42
    TC.tasset(kit, g, slot, opt, P["leather"], P["leather_dk"], depth=depth, jag=.34, stain=P["stain"])
    # cross stitch on the back of the skirt: beside the centre seam on the right flap, so that it moves with that leg
    x, z = -.13, g.hp - depth + .50
    for p0, p1 in (((x - .09, z - .09), (x + .09, z + .09)), ((x - .09, z + .09), (x + .09, z - .09))):
        kit.put(slot, opt, "RightUpperLeg", "fixed", [sweep([(p0[0], .53, p0[1]), (p1[0], .53, p1[1])], .028, .02, (0, 1, 0), P["stitch"], 4, 5, 2.0)])


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.zombie_body": (body, "zombie_body"), "head.zombie_head": (head, "zombie_head"), "eyes.zombie_ink": (eyes, "zombie_ink"), "face.zombie_scarred": (face, "zombie_scarred"),
    "torso.zombie_rags": (rags, "zombie_rags"), "mantle.zombie_hide": (mantle, "zombie_hide"), "accessory.zombie_stitches": (arm_stitches, "zombie_stitches"),
    "belt.zombie_buckle": (belt, "zombie_buckle"), "tasset.zombie_torn": (tasset, "zombie_torn"), "boots.zombie_boots": (boots, "zombie_boots"),
}
NOTES = {
    "body.zombie_body": "Blocky R15 body: dark under layer, bare pale green arms, block fists and legs, olive hips.", "head.zombie_head": "Pale green head in the shape of the player head (shared Robelior form).",
    "eyes.zombie_ink": "Black oval eyes.", "face.zombie_scarred": "Angry brows, smirk, stitched scar on the cheek and on the back of the head.",
    "torso.zombie_rags": "Brown vest with a strap from the left shoulder to the right hip and cross stitches down the back.", "mantle.zombie_hide": "Torn hide mantle over the shoulders with ragged edges.",
    "accessory.zombie_stitches": "Stitched scars on both arms.", "belt.zombie_buckle": "Broad belt with square gold buckle.",
    "tasset.zombie_torn": "Ragged tunic skirt over the thighs with red stains (front left, rear right) and a cross stitch on the back.", "boots.zombie_boots": "Big brown boots with cuffs and dark soles.",
}
_all = ["body.zombie_body", "head.zombie_head", "eyes.zombie_ink", "face.zombie_scarred", "torso.zombie_rags", "mantle.zombie_hide", "accessory.zombie_stitches",
        "belt.zombie_buckle", "tasset.zombie_torn", "boots.zombie_boots"]
PRESETS = {"zombie_common": ("Common", [p for p in _all if not p.startswith("mantle.")]), "zombie_uncommon": ("Uncommon", _all),
           "zombie_rare": ("Rare", _all), "zombie_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="ZOMBIE", id=ID, script="enemy_zombie.py", race="zombie", role="shambler", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=(),
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without the mantle.",
    description="Enemy Zombie in the blocky toy style of the owner's enemy overview sheet: pale green head shaped like the player head with stitched scars, torn hide shoulder mantle, brown vest with diagonal strap, belt with square gold buckle, ragged tunic skirt with red stains, bare stitched arms with block fists, bare green legs, brown boots. 15 rigid R15 parts plus separate gear meshes; head part top 5.3 studs; hands empty.",
    weapon_note="hands stay empty, no weapon is baked and the game attaches none (no entry for template Zombie in src/server/EnemyWeapons.luau). This model is wired behind the switch EldoriaEnemyRigs (default off), melee only; not playtested.", wired=True, seen=True, current_ids=True, upload_date="2026-12-30",
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
