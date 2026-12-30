"""Enemy "Kobold" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_kobold.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Orange head (the shared player head) with wide pointed side ears, an open leather headband with side flaps and brass goggles on the forehead, brown leather vest with a diagonal strap, belt with a square buckle and a wrench,
split leather skirt, bracers, orange block fists, dark trousers, big boots and a backpack with a bedroll on top. Hands stay empty. Head part top 5.0 studs.
Shared body and gear: enemy_toy_common.py. Own procedural work, deterministic.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402

np = D.np
from toy_lib import ball, box, sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-kobold-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-kobold.parts.json", "assets/characters/robelior-kobold.presets.json"
DEFAULT_PRESET = "kobold_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.0
SCALES = TC.fit_scales(TARGET_TOP)

PLAYED = "Studio playtest in a throwaway place 2026-12-29 with the previous v2 meshes: 4 goblins and 2 kobolds spawned rigged with weapons, walked and attacked (not all presets, not the Warlord); the current uploaded meshes were not playtested"

BASE = dict(skin="#E8821F", skin_dk="#B55A14", ink="#241509", shirt="#4A3027", leather="#70462F", leather_dk="#4A2E20", strap="#573522", trousers="#48342B",
            boot="#7D5238", cuff="#5B3A28", sole="#3A281F", gold="#E2A93C", brass="#B5813A", lens="#5CA9E2", lens_hi="#D5F0FF", steel="#B9BDC6", roll="#B98957", roll_dk="#8A603A")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, skin="#C87A33", skin_dk="#97561F", leather="#5F4536", leather_dk="#402E24", strap="#4A362A", gold="#A88A52", lens="#7E99A8", roll="#9C8565", roll_dk="#736048")
TIERS["Rare"] = dict(BASE, leather="#4F4A38", leather_dk="#35321F", strap="#3D3522", roll="#7C8C5A", roll_dk="#55633C", lens="#62D08A")
TIERS["Legendary"] = dict(BASE, skin="#F08C1C", leather="#3B2F36", leather_dk="#261D23", strap="#2E232A", gold="#F0C04A", brass="#E0B048", lens="#E0524A", roll="#7A2C34", roll_dk="#4E1A22", boot="#45353A", cuff="#2D2227")
P = {}
DROP = .07                               # the face sits a little lower than on the player: the goggles cover the forehead


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["shirt"], pelvis=P["trousers"], upper_arm=P["skin"], lower_arm=P["skin"], hand=P["skin"], leg=P["trousers"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["skin"])


def ears(kit, g, slot, opt):
    TC.ears(kit, g, slot, opt, P["skin"], P["skin_dk"], 1.70, 1.10, root_h=.62, width=.33)     # wide, tips below the head top


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"], drop=DROP)


def face(kit, g, slot, opt):
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"], drop=DROP, lift=-.05))


def goggles(kit, g, slot, opt):
    """Open leather headband dipping at the back (the orange crown stays bare), side flaps down to the jaw in front of the ears, and two brass rims with blue
    lenses on the forehead. Everything follows the curved surface of the head."""
    hc, dip = 1.05, .50                                    # form height of the band in front, studs it drops at the back
    zc = g.hz(hc)
    flatring = g.ring(hc)
    back = np.clip(flatring[:, 1] / np.hypot(flatring[:, 0], flatring[:, 1]), 0, 1)   # 1 at the middle of the back, 0 at the sides and in front
    band = np.array([g.ring(hc - dip * b ** 1.6 / g.k, .025)[i] for i, b in enumerate(back)])
    out = [sweep(band, .04, .075, (0, 0, 1), P["leather_dk"], 4, len(band), 4.0, True)]
    for s in (-1, 1):
        flap = [(s * g.hx(y, z, .015), y, z) for y, z in ((-.30, zc), (-.32, g.hz(.84)), (-.32, g.hz(.60)), (-.30, g.hz(.36)), (-.28, g.hz(.14)))]
        out.append(sweep(flap, lambda t: .11 - .055 * t, .025, (s, 0, 0), P["leather_dk"], 4, 9, 4.0))
        z = zc - dip + .03
        out.append(box((s * .24, g.hy(s * .24, z, .06, 1), z), (.05, .025, .055), .015, P["brass"], seg=1))     # rivet tabs
    for s in (-1, 1):
        x = s * .27
        n = g.normal(x, zc)
        fr = D.T.frame(tuple(n), (0, 0, 1))
        c = np.array((x, g.hy(x, zc), zc)) + n * .06
        t = np.radians(np.linspace(0, 360, 12, endpoint=False))
        rim = c + .19 * (np.cos(t)[:, None] * fr[0] + np.sin(t)[:, None] * fr[1])
        out.append(sweep(rim, .062, .065, tuple(n), P["brass"], 4, 12, 3.0, True))
        out.append(ball(tuple(c), (.17, .17, .065), P["lens"], 10, 6, 2.2, fr))
        out.append(ball(tuple(c - fr[0] * .06 + fr[1] * .06 + n * .065), (.048, .048, .014), P["lens_hi"], 8, 5, 2.0, fr))
    out.append(box((0, g.hy(0, zc, .06), zc), (.085, .04, .045), .02, P["brass"], seg=1))
    kit.put(slot, opt, "Head", "fixed", out)


def vest(kit, g, slot, opt):
    w, z0 = g.w, g.z0
    out = [TC.jacket(g, P["leather"])] + TC.neckline(g, P["shirt"]) + [TC.collar_edge(g, P["leather_dk"], r=.05)]
    out.append(TC.strap(g, (.66, z0 - .18), (-.62, w + .12), P["strap"], over=True))
    z = w + .98
    x = .26
    out += [TC.diamond((x, g.fy(x, z, .11), z), .18, .18, P["gold"]), TC.diamond((x, g.fy(x, z, .16), z), .08, .08, P["leather_dk"], depth=.025)]
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def bracers(kit, g, slot, opt):
    TC.bracers(kit, g, slot, opt, P["leather"], P["leather_dk"])


def wrench(x, y, z, side, tilt):
    """A spanner lying flat on a front (side -1) or back surface: shaft and open jaw ring."""
    d = np.array((math.sin(tilt), 0, math.cos(tilt)))
    c = np.array((x, y, z))
    tip = c + d * .28
    out = [sweep([c - d * .28, c, tip - d * .05], .055, .03, (0, side, 0), P["steel"], 4, 5, 3.0)]
    base = math.atan2(d[2], d[0])
    t = np.linspace(base + .6, base + 2 * math.pi - .6, 9)
    ring = np.stack([tip[0] + .09 * np.cos(t) + d[0] * .06, y + 0 * t, tip[2] + .09 * np.sin(t) + d[2] * .06], 1)
    out.append(sweep(ring, .04, .032, (0, side, 0), P["steel"], 4, 9, 3.0))
    t = np.linspace(0, 2 * math.pi, 8, endpoint=False)
    low = c - d * .33
    out.append(sweep(np.stack([low[0] + .055 * np.cos(t), y + 0 * t, low[2] + .055 * np.sin(t)], 1), .03, .03, (0, side, 0), P["steel"], 4, 7, 3.0, True))
    return out


def belt(kit, g, slot, opt):
    bz, x = g.w - .08, -.50
    pouch = [TC.prism(bz - .56, bz - .18, x, -.61, .19, .11, .06, P["leather"], bevel=.04, m=1), TC.prism(bz - .28, bz - .15, x, -.625, .21, .115, .06, P["leather_dk"], bevel=.03, m=1),
             box((x, -.745, bz - .30), (.035, .02, .05), .012, P["gold"], seg=1)]
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["strap"], pouches=((.58, -1),), extra=pouch + wrench(x, -.61, bz + .03, -1, .25))


def tasset(kit, g, slot, opt):
    TC.tasset(kit, g, slot, opt, P["leather"], P["leather_dk"])


def pads(kit, g, slot, opt):
    TC.shoulders(kit, g, slot, opt, P["leather_dk"], P["gold"])


def backpack(kit, g, slot, opt):
    """Pack on the back with a rolled bedroll on top, buckled flap, two side pockets, shoulder straps and a wrench on the side."""
    w, z0 = g.w, g.z0
    zb, zt = w - .12, z0 - .34
    out = [TC.blk([(zb, 0, .82, .70, .32, .17), (zt, 0, .78, .66, .30, .17)], P["leather"], bevel=.10, m=2)]
    out.append(TC.blk([(zt - .50, 0, .85, .73, .33, .18), (zt + .04, 0, .81, .68, .31, .18)], P["leather_dk"], bevel=.08, m=1))
    out.append(TC.prism(zb + .02, zb + .52, 0, 1.13, .44, .06, .04, P["leather_dk"], bevel=.03, m=1))
    for x in (-.33, .33):
        out.append(TC.prism(zt - .62, zt - .08, x, 1.12, .07, .045, .02, P["strap"], bevel=.015, m=1, seg=1))
        out.append(TC.prism(zt - .50, zt - .28, x, 1.17, .11, .025, .02, P["gold"], bevel=.012, m=1, seg=1))
    for x in (-.75, .75):
        out.append(TC.prism(zb + .06, zb + .58, x, .80, .11, .20, .08, P["leather"], bevel=.05, m=1))
    rz, ry, r = z0 - .07, .92, .29
    roll = [(x, ry, rz) for x in (-.92, 0, .92)]
    out.append(sweep(roll, r, r, (0, 0, 1), P["roll"], 10, 3, 2.4))
    for s in (-1, 1):
        for rr, depth, col in ((.17, .012, P["roll_dk"]), (.09, .030, P["roll"])):
            out.append(ball((s * (.92 + depth), ry, rz), (.012, rr, rr), col, 8, 5, 2.0))
        t = np.radians(np.linspace(0, 360, 10, endpoint=False))
        ring = np.stack([0 * t + s * .50, ry + (r + .012) * np.cos(t), rz + (r + .012) * np.sin(t)], 1)
        out.append(sweep(ring, .07, .025, np.stack([0 * t, np.cos(t), np.sin(t)], 1).tolist(), P["strap"], 4, 10, 4.0, True))
        out.append(TC.strap(g, (s * .58, z0 - .08), (s * .62, w + .25), P["strap"], -1, width=.075, off=.085, over=True, back_z=z0 - .26))
    out += wrench(-.57, 1.16, w + .45, 1, -.15)
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.kobold_body": (body, "kobold_body"), "head.kobold_head": (head, "kobold_head"), "ears.kobold_tall": (ears, "kobold_tall"), "eyes.kobold_ink": (eyes, "kobold_ink"),
    "face.kobold_smirk": (face, "kobold_smirk"), "goggles.kobold_goggles": (goggles, "kobold_goggles"), "torso.kobold_vest": (vest, "kobold_vest"),
    "bracers.kobold_leather": (bracers, "kobold_leather"), "belt.kobold_wrench": (belt, "kobold_wrench"), "tasset.kobold_leather": (tasset, "kobold_leather"),
    "shoulders.kobold_pads": (pads, "kobold_pads"), "accessory.kobold_backpack": (backpack, "kobold_backpack"), "boots.kobold_boots": (boots, "kobold_boots"),
}
NOTES = {
    "body.kobold_body": "Blocky R15 body: dark shirt, orange arms and block fists, dark trousers.", "head.kobold_head": "Orange head in the shape of the player head (shared Robelior form).",
    "ears.kobold_tall": "Wide pointed ears, sideways, tips below the head top.", "eyes.kobold_ink": "Black oval eyes.", "face.kobold_smirk": "Angry slanted brows and a smirk.",
    "goggles.kobold_goggles": "Goggles on the forehead: open headband dipping at the back, side flaps to the jaw, brass rims, blue lenses.", "torso.kobold_vest": "Brown leather vest with a diagonal strap and square gold buckle.",
    "bracers.kobold_leather": "Leather bracers with two dark bands.", "belt.kobold_wrench": "Broad belt with square gold buckle, a pouch at the left and a pouch with the wrench at the right.",
    "tasset.kobold_leather": "Split leather skirt with a dark hem over the thighs.", "shoulders.kobold_pads": "Leather shoulder pads with a gold rim (Rare, Legendary).",
    "accessory.kobold_backpack": "Backpack with bedroll, buckled flap, side pockets, shoulder straps and a wrench.", "boots.kobold_boots": "Big brown boots with cuffs and dark soles.",
}
_common = ["body.kobold_body", "head.kobold_head", "ears.kobold_tall", "eyes.kobold_ink", "face.kobold_smirk", "goggles.kobold_goggles", "torso.kobold_vest",
           "bracers.kobold_leather", "belt.kobold_wrench", "tasset.kobold_leather", "accessory.kobold_backpack", "boots.kobold_boots"]
PRESETS = {"kobold_common": ("Common", _common), "kobold_uncommon": ("Uncommon", _common),
           "kobold_rare": ("Rare", _common + ["shoulders.kobold_pads"]), "kobold_legendary": ("Legendary", _common + ["shoulders.kobold_pads"])}

MODEL = TC.Model(D, dict(
    name="KOBOLD", id=ID, script="enemy_kobold.py", race="kobold", role="scavenger", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=19000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("ears", "goggles"),
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull; Rare and Legendary add shoulder pads.",
    description="Enemy Kobold in the blocky toy style of the owner's enemy overview sheet: orange head shaped like the player head with wide pointed ears, headband with side flaps and goggles on the forehead, brown leather vest with diagonal strap, belt with square gold buckle, two pouches and a wrench, split leather skirt, bracers, orange block fists, dark trousers, big brown boots and a backpack with a bedroll. 15 rigid R15 parts plus separate gear meshes; head part top 5.0 studs; hands empty.",
    weapon_note="hands stay empty, no weapon is baked; the game attaches weapons at runtime (src/server/EnemyWeapons.luau, template Kobold). The backpack and belt wrench are worn gear. This model is wired behind the switch EldoriaEnemyRigs (default off). Studio playtest in a throwaway place 2026-12-29 with the previous v2 meshes: 4 goblins and 2 kobolds spawned rigged with weapons, walked and attacked (not all presets, not the Warlord); the current uploaded meshes were not playtested.", wired=True, played=PLAYED, current_ids=True, upload_date="2026-12-30",
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
