"""Enemy "Skeleton warrior" (undead, R15, rigid per-part meshes) in the toy / low-poly style of the Robelior figures.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_skeleton_warrior.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR            (front view of every preset into DIR/<preset>/front.png)
  ... -- --compare SHEET.webp --render DIR [--hero]                      (separate process: sheet crops above the renders -> DIR/vergleich.png)
  ... -- --compare-variants SHEET.webp --render DIR --out FILE.png      (sheet variants row above the three preset fronts)

Design sheet: owner's "Skelettkrieger (Untote)" sheet (read from a path on the command line, never copied into the repository). Own proportions: the SCALES table below is fed to the pinned rig R.Rig(...)
(no post-scaling of any mesh): long thin legs (hip joint about 44 % of the height), slim arms, narrow torso, small head; total about 5.7 studs at the helmet top (HELMET_TARGET), the Head part top about 5.5.
All meshes are built in final studs on the Frame of that rig (the head is built at the old size and scaled by HS about the neck pivot). The bones are rigid "fixed" meshes per R15 part (skull with jaw and teeth, rib cage and spine, pelvis, arm and leg bones with joint knobs, bony block fists); the armour
is separate parts per slot (ridged helmet, breastplate, layered pauldrons, bracers, gauntlets, belt, torn loincloth, neck cowl, torn cape, greaves, boots). The eye glow is its own part (off in Common: dark sockets).
Units: kit coordinates are studs (Blender axes, front -Y, left +X, feet z = 0); the .blend holds metres (1 stud = 0.28 m), every mesh origin at its R15 part centre. Mesh names: <slot>__<option>__<Part>__fixed.
Reuses the pinned generator of commit aceea9a9 through enemy_common.py (rig, kit baking, toy helpers); nothing of the orc enemy is imported or changed. Own procedural work, deterministic.
"""
import argparse
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
np, bpy, R, X, T, H, lb = D.np, D.bpy, D.R, D.X, D.T, D.H, D.lb
from toy_lib import A, Block, ball, box, mirror, mix, plate, sheet, sweep, unit  # noqa: E402

REPO = EC.REPO
ID = "enemy-skeleton-warrior-v1"
SPEC_REL, BLEND_REL = f"assets/specs/{ID}.json", f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-skeleton.parts.json", "assets/characters/robelior-skeleton.presets.json"
DEFAULT_PRESET = "skeleton_warrior_uncommon"       # "Verstaerkt": the base view of the sheet (helmet, glowing blue eyes)
HUMAN_HEIGHT = EC.HUMAN_HEIGHT
HELMET_TARGET = 5.6                   # design sheet: whole figure 5.6 studs incl. the helmet
# Part scales (w, h, d) of the Roblox part, fed to R.Rig. Human fit values for comparison: Head 1.25/1.16/1.2, UpperTorso 1.14/1.0/1.16, UpperArm .94/1.0/.94, UpperLeg 1.0/.8/1.02, LowerLeg 1.0/.74/1.02.
SCALES = {"Head": (.92, .80, .92), "UpperTorso": (.72, .9, .85), "LowerTorso": (.85, 1.0, .85), "UpperArm": (.58, 1.1, .58), "LowerArm": (.58, 1.05, .58), "Hand": (.6, 1.5, .6),
          "UpperLeg": (.6, 1.24, .62), "LowerLeg": (.58, 1.04, .62), "Foot": (.8, 1.3, 1.2)}
HS = .78                              # head meshes are modelled at the old human head size and scaled by this about the neck pivot (the sheet head is small)
LEG_SHARE = (.43, .50)                # asserted: hip joint height / helmet top
MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = 2500, 10000
SHEET_TRIANGLES = 6000                # design sheet: LOD0 target <= 6000 triangles (4500 - 6500)
STAND_POSE = {**X.BASE_POSE, "LeftUpperArm": (2, -3, 0), "RightUpperArm": (2, -3, 0)}

BASE = dict(bone="#E6DCC2", bone_dk="#B5A685", socket="#09080c", teeth="#F1E9D0", core="#1b1519", eye="#4fd6ff", eye_core="#e6fbff",
            steel="#8a8c92", steel_dk="#55565d", steel_hi="#c3c5ca", rim="#a9aab0", stud="#d2cfc6", leather="#5b3b24", leather_dk="#3a2517", boot="#4a3426", sole="#251a14",
            cloth="#7a2a30", cloth_dk="#4a171c", gold="#a8873c")
TIERS = {"Uncommon": dict(BASE)}    # "Verstaerkt": the sheet's base view, silver plates, dark red cloth
TIERS["Common"] = dict(BASE, bone="#c9bb98", bone_dk="#9c8e6c", steel="#5a5852", steel_dk="#3a3935", steel_hi="#77746c", rim="#66625a", stud="#8d887c", leather="#4a3322", leather_dk="#2e2018",
                       boot="#3b2b20", cloth="#4d2a26", cloth_dk="#2d1816", socket="#050407")   # "Verfallen": weathered, dull, no helmet
TIERS["Rare"] = dict(BASE, steel="#77808c", steel_dk="#474e5a", steel_hi="#aeb6c2", rim="#d3d9e2", stud="#e6ebf2", cloth="#2c55a8", cloth_dk="#17306a", leather="#4d3a2c")
TIERS["Legendary"] = dict(BASE, steel="#2b2a35", steel_dk="#18181f", steel_hi="#4c4a5c", rim="#dcb54a", stud="#f2d070", cloth="#33183a", cloth_dk="#1a0c20", leather="#2c2018",
                          leather_dk="#1a120d", boot="#221915", gold="#e3b945", bone="#EFE6CC")
P = {}


def use_tier(name):
    P.clear()
    P.update(TIERS[name])


use_tier("Uncommon")


# ---------------------------------------------------------------- helpers
_solid = Block.solid


def _low_solid(self, col, *a, **k):
    """Toy / low-poly budget: every rounded block of this generator uses at most 2 corner arcs, 1 flat step, 1 bevel row and 1 body row."""
    for key, cap, dflt in (("arc", 2, 4), ("flat", 1, 3), ("seg", 1, 3), ("m", 1, 3)):
        k[key] = min(k.get(key, dflt), cap)
    return _solid(self, col, *a, **k)


Block.solid = _low_solid


def tube(a, b, r, col, n=6, m=5, waist=.22, r1=None):
    """Bone shaft from a to b, slightly narrower in the middle."""
    a, b = A(a, float), A(b, float)
    d = unit(b - a)
    nrm = (0, -1, 0) if abs(d[1]) < .9 else (1, 0, 0)
    r1 = r if r1 is None else r1
    return sweep([a, (a + b) / 2, b], lambda k: (r + (r1 - r) * k) * (1 - waist * np.sin(np.pi * k)), lambda k: (r + (r1 - r) * k) * (1 - waist * np.sin(np.pi * k)), nrm, col, n, min(m, 3), 2.0)


def knob(c, r, col, n=8, m=6):
    return ball(c, (r, r, r), col, min(n, 7), min(m, 5), 2.2)


def stud(p, nrm, r, col):
    up = (0, 0, 1) if abs(unit(A(nrm, float))[2]) < .9 else (0, 1, 0)
    return ball(p, (r, r, r * .55), col, 6, 4, 2.0, T.frame(nrm, up))


def flat(comps):
    for c in comps:
        c.sharp = 1
    return comps


def dome(c, rad, col, flat_h=.06, n=12, m=7):
    g = ball(c, rad, col, n, m, 2.3)
    g.v[:, 2] = np.maximum(g.v[:, 2], c[2] - flat_h)
    return g


def ring(c, rx, ry, z, w, h, col, m=16, n=4):
    m = min(m, 12)
    t = np.radians(np.linspace(0, 360, m, endpoint=False))
    pts = np.stack([c[0] + rx * np.cos(t), c[1] + ry * np.sin(t), 0 * t + z], 1)
    return sweep(pts, w, h, (0, 0, 1), col, n, m, 2.2, True)


def saw(u, n):
    return np.abs(((u * n) % 1.0) - .5) * 2


def tilt(comps, px, pz, ang):
    """Rotate about the y axis through (px, pz): the outer edge (+x) turns down."""
    a = math.radians(ang)
    ca, sa = math.cos(a), math.sin(a)
    for c in comps:
        dx, dz = c.v[:, 0] - px, c.v[:, 2] - pz
        c.v[:, 0], c.v[:, 2] = px + dx * ca + dz * sa, pz - dx * sa + dz * ca
    return comps


# ---------------------------------------------------------------- hands
def fist(f, col_palm, col, grow=0.0):
    """Plain block fist like the playable races (left hand): palm block, slightly tapered fist block, one blocky thumb on the inner front side."""
    x, wr, g = f.xa, f.wr, grow
    taper = lambda v: v * (1 - .09 * np.clip(-v[:, 2:] / .16, -1, 1)) ** [1, 1, 0]  # noqa: E731
    return flat([box((x, 0, wr - .10), (.11 + g, .12 + g, .09), .035, col_palm, seg=1),
                 box((x, -.01, wr - .31), (.15 + g, .16 + g, .16 + g), .045, col, seg=2, shape=taper),
                 box((x - .16 - g, -.10 - g, wr - .28), (.055 + g * .5, .065 + g * .5, .11 + g * .5), .025, col, T.frame((.06, -.22, 1), (0, 1, 0)), 1)])


# ---------------------------------------------------------------- bones (all rigid, "fixed"); everything is built in final studs on the final rig (Frame of R.Rig(SCALES))
def bones(kit, f, slot, opt):
    B, Bd = P["bone"], P["bone_dk"]
    w, hp, kn, an, sh, el, wr, xa, xl = f.w, f.hp, f.kn, f.an, f.sh, f.el, f.wr, f.xa, f.xl
    put = lambda part, comps: kit.put(slot, opt, part, "fixed", comps)  # noqa: E731
    # pelvis and lumbar spine (the spine stays bare between belt and breastplate)
    pel = []
    for s in (-1, 1):
        pel.append(ball((s * .36, .05, hp + .36), (.22, .12, .27), B, 7, 5, 2.2))              # iliac wing
        pel.append(ball((s * .12, -.17, hp + .05), (.09, .08, .13), B, 7, 5, 2.2))             # pubic bone
    pel.append(ball((0, .18, hp + .20), (.16, .08, .22), Bd, 8, 6, 2.2))                       # sacrum
    pel += [knob((0, .22, w - .30 + .20 * i), .075, B, 6, 4) for i in range(4)]                  # lumbar vertebrae
    pel.append(tube((0, .22, hp + .3), (0, .22, w + .35), .04, Bd, 5, 3))
    put("LowerTorso", pel)
    # rib cage, spine, sternum, collar bones, dark core so the cage is not see-through
    up = [Block([(w + .06, 0, 0, .34, .20, .10), (w + 1.30, 0, 0, .40, .24, .12)]).solid(P["core"], bevel=.05, m=2, arc=3, flat=1, seg=2)]
    up += [knob((0, .27, w + .12 + .28 * i), .07, B, 6, 4) for i in range(5)]
    up.append(tube((0, .27, w + .05), (0, .27, w + 1.50), .035, Bd, 5, 3))
    up.append(ball((0, -.29, w + .95), (.06, .04, .34), B, 7, 5, 2.2))                          # sternum
    for i, z in enumerate((w + 1.12, w + .92, w + .72, w + .52, w + .32)):
        k = 1.0 - .05 * i
        for s in (-1, 1):
            p = [(s * .08, .25, z), (s * .42 * k, .22, z - .02), (s * .54 * k, -.02, z - .05), (s * .42 * k, -.26, z - .09), (s * .10, -.30, z - .16 - .01 * i)]
            up.append(sweep(p, .035, .035, (0, 0, 1), B, 4, 6, 2.0))
    for s in (-1, 1):
        up.append(tube((s * .08, -.22, w + 1.52), (s * .66, -.04, w + 1.50), .04, B, 5, 4))      # collar bone
    put("UpperTorso", up)
    # arms (left, mirrored): thin bones, bare upper arm
    ua = [knob((xa, 0, sh - .10), .15, B, 8, 6), tube((xa, 0, sh - .12), (xa, 0, el + .08), .075, B, 6, 5, .12), knob((xa, 0, el + .03), .12, B, 8, 6)]
    kit.lr(slot, opt, "UpperArm", "fixed", ua)
    la = [knob((xa, .02, el - .04), .085, B, 7, 5), tube((xa + .04, -.02, el - .08), (xa + .06, -.02, wr + .08), .042, B, 5, 5), tube((xa - .04, .03, el - .08), (xa - .06, .03, wr + .08), .038, Bd, 5, 5),
          knob((xa + .06, -.02, wr + .05), .065, B, 6, 4)]
    kit.lr(slot, opt, "LowerArm", "fixed", la)
    kit.lr(slot, opt, "Hand", "fixed", fist(f, P["bone_dk"], B))
    # legs: bare thigh bone, bare knee, shin bones (the boot covers the lower part)
    ul = [knob((xl, 0, hp - .02), .18, B, 8, 6), tube((xl, -.02, hp - .08), (xl, -.02, kn + .10), .115, B, 6, 5, .12), knob((xl, -.03, kn + .06), .16, B, 8, 6)]
    kit.lr(slot, opt, "UpperLeg", "fixed", ul)
    ll = [knob((xl, -.05, kn - .04), .14, B, 8, 6), tube((xl, -.04, kn - .06), (xl, -.03, an + .10), .085, B, 6, 5, .12), tube((xl + .14, .03, kn - .06), (xl + .14, .03, an + .10), .05, Bd, 5, 5),
          knob((xl - .02, -.02, an + .05), .095, B, 7, 5)]
    kit.lr(slot, opt, "LowerLeg", "fixed", ll)
    kit.lr(slot, opt, "Foot", "fixed", [ball((f.fx, -.10, .17), (.17, .34, .10), Bd, 7, 5, 2.2)])


# ---------------------------------------------------------------- head (built at the old human head size, then scaled by HS about the neck pivot)
def head_put(kit, f, slot, opt, comps):
    z0 = f.z0
    for c in comps:
        c.v = np.stack([c.v[:, 0] * HS, c.v[:, 1] * HS, z0 + (c.v[:, 2] - z0) * HS], 1)
    kit.put(slot, opt, "Head", "fixed", comps)


def skull(kit, f, slot, opt):
    z0, B = f.z0, P["bone"]
    out = [ball((0, .05, z0 + .92), (.44, .50, .42), B, 10, 7, 2.2), ball((0, -.16, z0 + .52), (.34, .30, .32), B, 8, 6, 2.2), ball((0, -.30, z0 + .30), (.25, .17, .17), B, 8, 6, 2.2)]
    for s in (-1, 1):
        out.append(ball((s * .34, -.28, z0 + .50), (.12, .10, .09), B, 7, 5, 2.2))                              # cheek bone
        out.append(ball((s * .18, -.41, z0 + .70), (.115, .075, .125), P["socket"], 8, 6, 2.2))                   # eye socket
    out.append(ball((0, -.47, z0 + .46), (.06, .04, .09), P["socket"], 6, 5, 2.2))                              # nose hole
    for x in np.linspace(-.15, .15, 5):                                                                         # upper teeth
        out.append(ball((x, -.44 + .8 * x * x, z0 + .22), (.04, .035, .07), P["teeth"], 6, 4, 2.2))
    out += [knob((0, .08, z0 - .28 + .14 * i), .09, B, 7, 5) for i in range(3)]                               # neck vertebrae
    head_put(kit, f, slot, opt, out)


def jaw(kit, f, slot, opt):
    z0, B = f.z0, P["bone"]
    p = [(-.34, .12, z0 + .42), (-.32, -.05, z0 + .10), (-.22, -.34, z0 + .02), (0, -.42, z0 - .03), (.22, -.34, z0 + .02), (.32, -.05, z0 + .10), (.34, .12, z0 + .42)]
    out = [sweep(p, .06, .07, (0, 0, 1), B, 4, 12, 2.0)]
    for x in np.linspace(-.13, .13, 5):
        out.append(ball((x, -.39 + .8 * x * x, z0 + .10), (.04, .032, .06), P["teeth"], 6, 4, 2.2))
    out.append(ball((0, -.42, z0 - .02), (.12, .06, .07), B, 7, 5, 2.2))
    head_put(kit, f, slot, opt, out)


def eyes(kit, f, slot, opt):
    z0 = f.z0
    out = []
    for s in (-1, 1):
        out.append(ball((s * .18, -.46, z0 + .70), (.09, .04, .10), P["eye"], 9, 6, 2.2))
        out.append(ball((s * .18, -.49, z0 + .70), (.045, .02, .05), P["eye_core"], 6, 4, 2.2))
    head_put(kit, f, slot, opt, out)


def helmet(kit, f, slot, opt):
    """Ridged helm: dome, brim ring, tall centre ridge and two flutes, long cheek guards, neck guard, brow plate, rivets."""
    z0, st, sd, sh_, rm = f.z0, P["steel"], P["steel_dk"], P["steel_hi"], P["rim"]
    c, r = (0, .04, z0 + .90), (.57, .62, .56)
    out = [dome(c, r, st, .04, 12, 7), ring((0, .04), .585, .635, z0 + .87, .045, .055, rm, 18)]

    def surf(x, y, lift=.0):
        q = max(0.0, 1 - (x / r[0]) ** 2 - ((y - c[1]) / r[1]) ** 2)
        return (x, y, c[2] + r[2] * math.sqrt(q) + lift)
    for x0, hw, hh, lift in ((0, .07, .13, .05), (-.30, .04, .05, .015), (.30, .04, .05, .015)):
        pts = [surf(x0, y, lift) for y in (-.50, -.30, -.05, .22, .50)]
        pts[0] = (pts[0][0], pts[0][1], pts[0][2] - .02)
        out.append(sweep(pts, hw, hh, [(0, -1, .4), (0, -.3, 1), (0, 0, 1), (0, .3, 1), (0, 1, .4)], sh_ if x0 == 0 else rm, 4, 7, 2.0, ridge=.3))
    for s in (-1, 1):
        out.append(ball((s * .53, .0, z0 + .46), (.07, .27, .40), sd, 7, 5, 2.4))                          # cheek guard, reaches down along the jaw
        out.append(ball((s * .56, -.10, z0 + .70), (.025, .06, .06), P["stud"], 5, 4, 2.0))
    out.append(ball((0, .55, z0 + .52), (.46, .09, .40), sd, 9, 6, 2.4))                                    # neck guard
    out.append(ball((0, -.60, z0 + .95), (.30, .06, .07), sh_, 8, 5, 2.4))                                  # brow plate
    for a in np.radians((-60, -20, 20, 60)):
        out.append(stud((.58 * math.sin(a), .04 - .64 * math.cos(a) * 1.0, z0 + .87), (math.sin(a), -math.cos(a), 0), .028, P["stud"]))
    head_put(kit, f, slot, opt, flat(out[:2]) + out[2:])


def crown(kit, f, slot, opt):
    """Legendary helmet trim: gold brow band and crown-like spikes along the helm."""
    z0, g = f.z0, P["gold"]
    out = [ring((0, .04), .60, .65, z0 + .95, .05, .06, g, 18)]
    for k, a in enumerate(np.radians(np.linspace(-70, 70, 5))):
        x, y = .60 * math.sin(a), .04 - .65 * math.cos(a)
        ln = .62 if k == 2 else .44 if k in (1, 3) else .30
        out.append(sweep([(x, y, z0 + .95), (x * 1.08, y * 1.04, z0 + .95 + ln * .5), (x * 1.12, y * 1.08, z0 + .95 + ln)], lambda t: .075 * (1 - t) + .008, lambda t: .05 * (1 - t) + .008, (0, 0, 1), g, 4, 5, 2.0))
    head_put(kit, f, slot, opt, flat(out))


# ---------------------------------------------------------------- armour
def breastplate(kit, f, slot, opt):
    """Two shaped chest plates with a centre ridge, a gorget ring at the neck and a lower lame; the ribs and the spine show below."""
    w, st, sd, sh_, rm = f.w, P["steel"], P["steel_dk"], P["steel_hi"], P["rim"]
    out = []
    for s in (-1, 1):
        pl = Block([(w + .52, s * .28, -.10, .26, .20, .09), (w + 1.00, s * .33, -.12, .33, .23, .10), (w + 1.38, s * .32, -.12, .32, .23, .10), (w + 1.62, s * .25, -.09, .25, .19, .09)])
        out.append(pl.solid(st, w + .54, w + 1.62, 0, .05, m=2, top=.08, arc=3, flat=1, seg=2))
    out.append(Block([(w + .30, 0, 0, .42, .27, .10), (w + .56, 0, 0, .48, .30, .10)]).solid(sd, w + .32, w + .58, 0, .04, m=2, top=.03, arc=3, flat=1, seg=2))
    out.append(ring((0, 0), .40, .32, w + 1.58, .07, .07, sd, 12))                                        # gorget
    out.append(sweep([(0, -.36, w + 1.56), (0, -.38, w + 1.15), (0, -.34, w + .62)], .045, .05, (0, -1, 0), sh_, 4, 8, 2.0, ridge=.3))   # centre ridge
    for s in (-1, 1):
        out.append(sweep([(s * .10, -.34, w + 1.55), (s * .38, -.33, w + 1.28), (s * .56, -.20, w + 1.10)], .03, .03, (0, -1, 0), rm, 4, 8, 2.0))   # chest rim line
        out += [stud((s * x, -.33, w + z), (0, -1, 0), .03, P["stud"]) for x, z in ((.30, .80), (.44, .98))]
    kit.put(slot, opt, "UpperTorso", "fixed", flat(out[:3]) + out[3:])


def pauldrons(kit, f, slot, opt):
    """Layered pauldron (left, mirrored), seated on the shoulder: domed cap with rim and rivets over two lames stepping down the outer arm."""
    xa, sh, st, sd, rm = f.xa, f.sh, P["steel"], P["steel_dk"], P["rim"]
    cx = xa - .10
    top = (cx, 0, sh - .02)
    out = [dome(top, (.52, .48, .31), st, .10, 10, 6), ring((cx, 0), .50, .46, sh - .13, .05, .05, rm, 12, 3)]
    out += [stud((cx + .50 * math.cos(a), .46 * math.sin(a), sh - .07), (math.cos(a), math.sin(a), .3), .028, P["stud"]) for a in np.radians((-120, -60))]
    for z, rx, ry, hh, col in ((sh - .32, .50, .46, .11, sd), (sh - .52, .46, .42, .10, st)):
        ang = np.radians(np.linspace(-105, 105, 7))
        pts = np.stack([cx + rx * np.cos(ang), ry * np.sin(ang), 0 * ang + z], 1)
        out.append(sweep(pts, .045, hh, (0, 0, 1), col, 4, 7, 4.0))
        out.append(sweep(pts - [0, 0, hh * .9], .055, .02, (0, 0, 1), rm, 3, 6, 3.0))
    kit.lr(slot, opt, "UpperArm", "fixed", flat(tilt(out, cx, sh - .12, 8)))


def bracers(kit, f, slot, opt):
    xa, wr, sd, st = f.xa, f.wr, P["steel_dk"], P["steel"]
    v = Block([(wr + .06, xa, 0, .17, .18, .08), (wr + .64, xa, 0, .22, .22, .09)])
    out = [v.solid(P["leather"], wr + .06, wr + .64, 0, .03, m=2, arc=3, flat=1, seg=2)]
    out.append(v.solid(sd, wr + .44, wr + .58, .04, .03, m=2, arc=3, flat=1, seg=1))
    out.append(ball((xa + .17, 0, wr + .36), (.06, .13, .20), st, 7, 5, 2.4))
    kit.lr(slot, opt, "LowerArm", "fixed", flat(out[1:]) + out[:1])


def gauntlets(kit, f, slot, opt):
    xa, wr, sd, st = f.xa, f.wr, P["steel_dk"], P["steel"]
    cuff = Block([(wr - .14, xa, 0, .19, .20, .08), (wr + .04, xa, 0, .21, .22, .08)])
    out = [cuff.solid(sd, wr - .14, wr + .04, 0, .03, m=2, arc=3, flat=1, seg=2)] + fist(f, sd, st, .025)[1:]                  # the cuff covers the palm block
    kit.lr(slot, opt, "Hand", "fixed", flat(out))


def belt(kit, f, slot, opt):
    """Narrow leather belt (one hand wide) with a rectangular buckle, a pouch and a strap tail."""
    w = f.w
    bz = w - .20
    bl = Block([(bz - .11, 0, 0, .56, .38, .14), (bz + .11, 0, 0, .56, .38, .14)])
    out = [bl.solid(P["leather"], bz - .10, bz + .10, 0, .03, m=2, arc=3, flat=1, seg=2)]
    buckle = Block([(bz - .13, 0, -.38, .17, .045, .02), (bz + .13, 0, -.38, .17, .045, .02)])
    out += [buckle.solid(P["rim"], bz - .13, bz + .13, 0, .02, m=1, arc=2, flat=1, seg=1), Block([(bz - .08, 0, -.40, .10, .04, .02), (bz + .08, 0, -.40, .10, .04, .02)]).solid(P["steel_dk"], bz - .08, bz + .08, 0, .01, m=1, arc=2, flat=1, seg=1)]
    out.append(ball((.46, -.28, bz - .04), (.12, .09, .13), P["leather_dk"], 6, 5, 2.4))                 # pouch
    kit.put(slot, opt, "LowerTorso", "fixed", flat(out[1:]) + out[:1])


def loincloth(kit, f, slot, opt):
    """Long torn cloth in front, hung from the belt, jagged hem and two darker stains."""
    w, kn = f.w, f.kn
    zt, zb, hw = w - .26, kn - .22, .32
    L = zt - zb

    def fn(u, v):
        x = (2 * u - 1) * (hw - .05 * v)
        z = zt - (L - .12 * np.abs(2 * u - 1) - .75 * saw(u, 5) * (.5 + .5 * np.sin(u * 13 + 1)) - .15 * np.sin(u * 31)) * v
        return np.stack([x, -(.37 + .06 * v) + 0 * x, z], -1)
    out = [sheet(fn, .035, P["cloth"], (0, -1, 0), .03, 5, 4, -.06)]
    out += H.on([ball((.08, 0, zt - .45), (.10, .03, .18), P["cloth_dk"], 7, 5, 2.4), ball((-.12, 0, zt - .80), (.06, .03, .12), P["cloth_dk"], 7, 5, 2.4)], lambda x, z: -(.37 + .06 * (zt - z) / L) - .03)
    kit.put(slot, opt, "LowerTorso", "fixed", out)


def cowl(kit, f, slot, opt):
    """Neck cowl (ring) with a torn drape over the front of the breastplate."""
    w, z0 = f.w, f.z0
    out = [ring((0, .02), .44, .34, z0 - .06, .10, .11, P["cloth"], 12, 4)]
    zt, L = w + 1.62, .55

    def fn(u, v):
        x = (2 * u - 1) * (.36 - .14 * v) + .08 * v
        z = zt - (L - .09 * np.abs(2 * u - 1) - .28 * saw(u, 4) * (.5 + .5 * np.sin(u * 9 + 2))) * v
        return np.stack([x, -(.40 + .04 * v), z], -1)
    out.append(sheet(fn, .03, P["cloth"], (0, -1, 0), .03, 4, 4, -.05))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def cape(kit, f, slot, opt):
    """Torn cape hanging from the shoulders down the back, heavily ragged hem."""
    w, kn = f.w, f.kn
    zt, L = w + 1.52, w + 1.52 - (kn + .35)

    def fn(u, v):
        x = (2 * u - 1) * (.62 + .22 * v)
        z = zt - (L - .15 * np.abs(2 * u - 1) - 1.05 * saw(u, 7) * (.5 + .5 * np.sin(u * 15 + 1)) - .25 * np.sin(u * 37)) * v
        return np.stack([x, .36 + .26 * v ** 1.3 + .02 * np.sin(u * 20), z], -1)
    out = [sheet(fn, .045, P["cloth"], (0, 1, 0), .03, 9, 2, -.06)]
    out.append(ring((0, .04), .60, .38, w + 1.46, .05, .05, P["cloth_dk"], 14, 4))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def greaves(kit, f, slot, opt):
    """Shin plate on the front of the lower leg above the boot; thighs and knees stay bare bone."""
    xl, kn, an, st = f.xl, f.kn, f.an, P["steel"]
    low = [ball((xl, -.17, kn - .20), (.12, .06, .20), st, 8, 6, 2.4), sweep([(xl, -.22, kn - .02), (xl, -.23, kn - .20), (xl, -.21, kn - .38)], .03, .03, (0, -1, 0), P["steel_hi"], 4, 6, 2.0)]
    kit.lr(slot, opt, "LowerLeg", "fixed", flat(low))


def boots(kit, f, slot, opt):
    """Tall boots to the calf with a steel cuff; narrower than before."""
    xl, kn, an, fx = f.xl, f.kn, f.an, f.fx
    top = kn - .34
    b = Block([(an - .04, xl, 0, .25, .27, .10), (an + .30, xl, 0, .27, .29, .11), (top, xl, 0, .30, .30, .12)])
    cuff = Block([(top - .16, xl, 0, .31, .31, .12), (top + .02, xl, 0, .33, .33, .12)])
    low = [b.solid(P["boot"], an - .03, top, 0, .04, m=2, arc=3, flat=1, seg=2), cuff.solid(P["steel_dk"], top - .16, top + .02, 0, .03, m=2, arc=3, flat=1, seg=1)]
    low += [stud((xl + dx, -.26, an + .26), (0, -1, 0), .026, P["stud"]) for dx in (-.09, .09)]
    sole = Block([(0, fx, -.14, .31, .50, .17), (.11, fx, -.14, .32, .51, .17)])
    upper = Block([(.09, fx, -.14, .29, .46, .16), (.26, fx, -.12, .28, .42, .15), (.36, fx, -.09, .26, .37, .14)])
    foot = [sole.solid(P["sole"], bevel=.03, m=2, arc=3, flat=1, seg=1), upper.solid(P["boot"], bevel=.02, top=.15, m=2, arc=4, flat=1, seg=2),
            Block([(.08, fx, -.50, .24, .20, .13), (.26, fx, -.46, .22, .18, .12)]).solid(P["steel"], bevel=.02, top=.15, m=2, arc=3, flat=1, seg=1)]
    kit.lr(slot, opt, "LowerLeg", "fixed", low)
    kit.lr(slot, opt, "Foot", "fixed", foot)


# Part id -> (builder, option name). Mesh slot = part slot.
BUILDERS = {
    "body.skel_bones": (bones, "skel_bones"), "face.skel_skull": (skull, "skel_skull"), "jaw.skel_jaw": (jaw, "skel_jaw"), "eyes.skel_glow": (eyes, "skel_glow"),
    "helmet.skel_ridged": (helmet, "skel_ridged"), "helmet_trim.skel_crown": (crown, "skel_crown"), "cowl.skel_red": (cowl, "skel_red"), "cape.skel_torn": (cape, "skel_torn"),
    "torso.skel_breastplate": (breastplate, "skel_breastplate"), "shoulders.skel_layered": (pauldrons, "skel_layered"), "bracers.skel_vambrace": (bracers, "skel_vambrace"),
    "gloves.skel_gauntlet": (gauntlets, "skel_gauntlet"), "belt.skel_buckle": (belt, "skel_buckle"), "accessory.skel_loincloth": (loincloth, "skel_loincloth"),
    "legs.skel_greaves": (greaves, "skel_greaves"), "boots.skel_boots": (boots, "skel_boots"),
}
PART_NOTES = {
    "body.skel_bones": "Bare skeleton bones, rigid per R15 part: pelvis, lumbar and thoracic spine, five rib pairs with sternum and collar bones (spine and lower ribs bare between belt and breastplate), thin bare upper arms, thigh bones, knees and shin bones, bony block fists.",
    "face.skel_skull": "Skull: cranium, mid face, cheek bones, dark eye sockets, nose hole, upper teeth and three neck vertebrae (built at the old head size, scaled to the small head).",
    "jaw.skel_jaw": "Mandible with lower teeth and chin, closed.", "eyes.skel_glow": "Bright blue eye glow (own part; the Common tier 'Verfallen' has dark sockets only). Neon material is a later import step.",
    "helmet.skel_ridged": "Ridged helm: dome, brim ring, tall centre ridge and two flutes, long cheek guards, brow plate, neck guard, rivets.",
    "helmet_trim.skel_crown": "Gold brow band and crown-like spikes on the helm (Legendary).", "cowl.skel_red": "Red neck cowl ring and torn drape over the front of the breastplate.",
    "cape.skel_torn": "Heavily torn cape from the shoulders down the back.", "torso.skel_breastplate": "Two shaped chest plates with a centre ridge, gorget, rim lines, rivets and a lower lame; the lower ribs and spine show below it.",
    "shoulders.skel_layered": "Layered pauldrons seated on the shoulders: domed cap with rim and rivets over two lames, both sides.", "bracers.skel_vambrace": "Leather vambraces with a steel band and an outer plate.",
    "gloves.skel_gauntlet": "Steel block gauntlets: cuff and block glove with thumb.", "belt.skel_buckle": "Narrow leather belt with a rectangular buckle, a pouch.",
    "accessory.skel_loincloth": "Long torn loincloth in front with a jagged hem.", "legs.skel_greaves": "Front shin plate above the boot; thighs and knees stay bare bone.", "boots.skel_boots": "Tall leather boots to the calf with a steel cuff and toe cap.",
}
SLOT_ORDER = ["body", "face", "jaw", "eyes", "helmet", "helmet_trim", "cowl", "cape", "torso", "shoulders", "bracers", "gloves", "belt", "accessory", "legs", "boots"]
MANDATORY = ("body", "face", "jaw")


def part_slot(pid):
    return pid.split(".")[0]


def build_kit(f, picked):
    kit = R.Kit()
    for pid in picked:
        fn, opt = BUILDERS[pid]
        fn(kit, f, part_slot(pid), opt)
    return kit


def kit_mesh_names(kit):
    return sorted(D.ks.mesh_name(*k, None) for k in kit.rows)


def part_mesh_names():
    f = R.Frame(R.Rig(SCALES))
    out = {}
    for pid, (fn, opt) in BUILDERS.items():
        k = R.Kit()
        fn(k, f, part_slot(pid), opt)
        out[pid] = kit_mesh_names(k)
    return out


def build_meshes(preset_id=DEFAULT_PRESET):
    parts, presets = EC.load_kit_data(PARTS_REL, PRESETS_REL)
    if preset_id not in presets:
        raise SystemExit(f"unknown preset {preset_id}; known: {sorted(presets)}")
    preset = presets[preset_id]
    picked = EC.resolve_preset(preset, parts, BUILDERS, SLOT_ORDER, TIERS, MANDATORY)
    use_tier(preset["tier"])
    rig = R.Rig(SCALES)
    kit = build_kit(R.Frame(rig), picked)      # built in final studs on the final rig: base = rig, so the bake places nothing
    meshes = X.bake_kit(kit, rig, rig)
    rig.picked = picked
    EC.check_part_meshes(preset, parts, picked, meshes)
    return rig, meshes, preset


def helmet_top(meshes):
    """Top of the helmet meshes, or of the skull when the preset has no helmet."""
    sel = [m["v"][:, 2].max() for m in meshes.values() if m["key"][0] in ("helmet", "helmet_trim")] or [m["v"][:, 2].max() for m in meshes.values() if m["key"][0] == "face"]
    return float(max(sel))


def hip_height(rig):
    return float(rig.pivot["LeftUpperLeg"].z)


def check(rig, meshes, preset):
    EC.check(D, meshes, preset, MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES)
    assert 5.3 <= EC.head_top(rig) <= 5.7, f"head top {EC.head_top(rig)}"
    top = helmet_top(meshes)
    if any(k[0] == "helmet" for k in (m["key"] for m in meshes.values())):
        assert 5.45 <= top <= 5.85, f"helmet top {top}"
    share = hip_height(rig) / max(top, HELMET_TARGET * .95)
    assert LEG_SHARE[0] <= share <= LEG_SHARE[1], f"hip joint share {share}"


def figure_names(meshes):
    return sorted(meshes)


def summarise(pid):
    rig, meshes, preset = build_meshes(pid)
    check(rig, meshes, preset)
    tri = sum(len(m["f"]) for m in meshes.values())
    return {"id": preset["id"], "role": preset["role"], "tier": preset["tier"], "triangles": tri, "meshCount": len(meshes), "maxTriangles": preset.get("maxTriangles", MAX_TOTAL_TRIANGLES), "parts": rig.picked}


# ---------------------------------------------------------------- data files and spec
def write_data():
    """parts and presets files from the tables here and the meshes the builders really make."""
    names = part_mesh_names()
    evidence = "Built in Blender and reviewed on front, left, right, back and three-quarter renders against the design sheet by the build agent on 2026-12-27 (not by the owner); part of the default Uncommon preset (Verstaerkt) whose meshes are in the .blend. Not exported, not uploaded, not imported into Studio."
    base = {"body": "body.skel_bones", "face": "face.skel_skull", "jaw": "jaw.skel_jaw", "cowl": "cowl.skel_red", "cape": "cape.skel_torn", "torso": "torso.skel_breastplate",
            "shoulders": "shoulders.skel_layered", "bracers": "bracers.skel_vambrace", "gloves": "gloves.skel_gauntlet", "belt": "belt.skel_buckle", "accessory": "accessory.skel_loincloth",
            "legs": "legs.skel_greaves", "boots": "boots.skel_boots"}
    uncommon = dict(base, helmet="helmet.skel_ridged", eyes="eyes.skel_glow")
    in_common = set(uncommon.values())
    parts = []
    for pid, (fn, opt) in BUILDERS.items():
        st = {"blender": {"state": "done", "blend": BLEND_REL, "evidence": evidence} if pid in in_common else
              {"state": "in-progress", "evidence": "Built and rendered in the Legendary preset by the build agent on 2026-12-27; its meshes are not in the Uncommon .blend."},
              "uploaded": {"state": "none"}, "usable": {"state": "none"}}
        parts.append({"id": pid, "slot": part_slot(pid), "fits": ["skeleton"],
                      "fitting": {"skeleton": "Own proportions: R15 rig R.Rig(SCALES) of the generator (long thin legs, slim arms, narrow torso, small head, helmet top about 5.7 studs), built in final studs, no post-scaling; mesh origins at the R15 part centres; see assets/specs/enemy-skeleton-warrior-v1.json."},
                      "sheet": "enemy-skelettkrieger-a", "note": PART_NOTES[pid], "owner": "enemies", "meshes": names[pid], "states": st})
    head = {"generatedBy": "tools/gen/characters/enemy_skeleton_warrior.py --write-data (tables PART_NOTES / BUILDERS there)", "kit": "robelior-enemies", "maxTriangles": MAX_TOTAL_TRIANGLES, "owners": ["enemies"],
            "ownerSessions": {"enemies": "enemy session (tools/gen/characters/enemy_skeleton_warrior.py, preset file assets/characters/robelior-skeleton.presets.json)"},
            "states": {"blender": ["none", "in-progress", "done"], "uploaded": ["none", "done"], "usable": ["none", "done"]}}
    (REPO / PARTS_REL).write_text(json.dumps({**head, "parts": parts}, indent=1) + "\n", encoding="utf-8", newline="\n")
    rare = dict(uncommon)
    leg = dict(rare, helmet_trim="helmet_trim.skel_crown")
    pres = [{"id": "skeleton_warrior_common", "race": "skeleton", "role": "warrior", "tier": "Common", "maxTriangles": MAX_TOTAL_TRIANGLES, "picks": base},
            {"id": "skeleton_warrior_uncommon", "race": "skeleton", "role": "warrior", "tier": "Uncommon", "maxTriangles": MAX_TOTAL_TRIANGLES, "picks": uncommon},
            {"id": "skeleton_warrior_rare", "race": "skeleton", "role": "warrior", "tier": "Rare", "maxTriangles": MAX_TOTAL_TRIANGLES, "picks": rare},
            {"id": "skeleton_warrior_legendary", "race": "skeleton", "role": "warrior", "tier": "Legendary", "maxTriangles": MAX_TOTAL_TRIANGLES, "picks": leg}]
    ph = {"generatedBy": "tools/gen/characters/enemy_skeleton_warrior.py --write-data; presets of assets/characters/robelior-skeleton.parts.json", "kit": "robelior-enemies",
          "tiers": "names follow the item rarities (src/shared/Eldoria/UiTheme.luau); the palette per tier is data in the generator (TIERS). Common = 'Verfallen' (no helmet, dark sockets, weathered), Uncommon = 'Verstaerkt' (default, the sheet's base view: helmet, glowing blue eyes), Rare = blue cloth, Legendary = gold/dark with crown"}
    (REPO / PRESETS_REL).write_text(json.dumps({**ph, "presets": pres}, indent=1) + "\n", encoding="utf-8", newline="\n")


def write_spec(rig, meshes, preset, summaries, path):
    rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]  # noqa: E731
    lo, hi = EC.figure_extent(D, meshes)
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    top = helmet_top(meshes)
    spec = {
        "id": ID, "category": "character-body",
        "description": "Enemy Skeleton warrior (undead), default Uncommon tier 'Verstaerkt' (the base view of the owner's design sheet 'Skelettkrieger (Untote)': helmet, glowing blue eyes), own tall slim proportions (long legs, hip joint about 44 % of the height, slim arms, small head, about 5.7 studs at the helmet top), "
                       "bare bones (skull with jaw and teeth, thin bare upper arms, thighs, knees and shins, spine and lower ribs bare at the waist, pelvis, bony block fists) under armour: ridged helm with cheek guards, two-plate silver breastplate with ridge, pauldrons seated on the shoulders, vambraces, gauntlets, narrow belt with rectangular buckle, torn loincloth, red neck cowl, torn cape, tall boots. "
                       "Tiers: Common 'Verfallen' (no helmet, dark sockets, weathered), Uncommon 'Verstaerkt' (default), Rare (blue cloth), Legendary (gold/dark, crown). "
                       "15 rigid R15 parts plus separate gear meshes per part; hands empty. Toy / low-poly style of the Robelior figures.",
        "status": "built in Blender, rendered and compared with the design sheet; uploaded 2026-12-29, not inserted or tested in Studio; not walk-tested, no animation test",
        "source": BLEND_REL, "generator": "tools/gen/characters/enemy_skeleton_warrior.py (shared helpers: tools/gen/characters/enemy_common.py)",
        "provenance": "procedural, own work: generated by the script above on top of the pinned generator of commit " + EC.DEPS_COMMIT + "; the owner's design sheet was looked at for proportions, colours and gear only. Nothing was traced, projected or copied from it, and the sheet is not part of the repository.",
        "license": "project licence (see LICENSE); no third-party content",
        "base": {"status": "PROVISIONAL", "sourceCommit": EC.DEPS_COMMIT, "sourceBranch": "feat/robelior-characters", "blobHashes": dict(sorted(EC.EXPECTED_BLOBS.items())),
                 "reused": ["R15 rig and frame (robelior_human.Rig fed with the own SCALES table, Frame, Kit)", "bake_kit, dress (export_robelior_kit)", "toy helpers (toy_lib)"],
                 "newlyBuilt": ["all bone and armour meshes of this model"]},
        "tierPalette": {"tier": preset["tier"], "tiers": {k: v for k, v in TIERS.items()}},
        "partsFile": PARTS_REL, "presetsFile": PRESETS_REL, "preset": preset["id"], "presets": summaries,
        "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
        "units": {"blender": "metre", "studM": X.STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y",
        "meshOrigin": "R15 part centre (rest pose) of the part the mesh belongs to; the objects sit under ROOT at the part centres",
        "colouring": "per-corner vertex colours (sRGB numbers, attribute EldoriaBake; 'Color' holds the linear render colour); all meshes are kind fixed (colour kept), soft occlusion baked in",
        "heightStuds": round(EC.head_top(rig), 3), "humanHeightStuds": HUMAN_HEIGHT, "helmetTopStuds": round(top, 3), "figureHeightStuds": round(float(hi[2]), 3),
        "heightRatio": {"headTop": round(EC.head_top(rig) / HUMAN_HEIGHT, 3), "headTopExact": EC.head_top(rig), "scaleFactor": 1.0, "helmetTarget": HELMET_TARGET, "hipJointStuds": round(hip_height(rig), 3),
                        "legShare": round(hip_height(rig) / max(top, HELMET_TARGET * .95), 3), "legShareRequired": list(LEG_SHARE), "headScaleHS": HS, "scales": {k: list(v) for k, v in SCALES.items()},
                        "note": "own proportions: the SCALES table is fed to R.Rig, every mesh is built in final studs (no post-scaling; the head is modelled at the old size and scaled by HS about the neck pivot). The design sheet gives 5.6 studs for the whole figure and legs about 48 % (crotch about 45 %); the helmet reaches helmetTopStuds, the Legendary crown trim is higher. humanHeightStuds is the old player-human reference only."},
        "sheetProportions": {"source": "design sheet 'Proportionen (Richtwerte)'", "totalHeight": 5.6, "head": .9, "torso": 2.0, "legs": 2.7, "shoulderWidth": 2.6, "torsoDepth": 1.6},
        "restExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]], "figureExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]],
        "triangleBudget": {"maxPerMesh": MAX_MESH_TRIANGLES, "maxTotal": MAX_TOTAL_TRIANGLES, "sheetTarget": SHEET_TRIANGLES,
                           "deviation": f"the design sheet asks for LOD0 <= {SHEET_TRIANGLES} triangles (4500 - 6500); the cap here is {MAX_TOTAL_TRIANGLES} by the owner's brief; this build has {sum(tri.values())} in the default Uncommon preset; LOD is a later slice"},
        "maxTrianglesPerMesh": MAX_MESH_TRIANGLES, "maxTriangles": MAX_TOTAL_TRIANGLES, "triangles": sum(tri.values()), "meshCount": len(meshes),
        "partScales": {p: [round(x, 6) for x in rig.s[p]] for p in D.PARTS},
        "jointPivotsStuds": {p: rob(v) for p, v in rig.pivot.items()}, "partCentresStuds": {p: rob(v) for p, v in rig.centre.items()},
        "r15Parts": list(D.PARTS),
        "weapons": [], "weaponNote": "hands stay empty; the intended sword is eldoria-weapon-toy-undead-grave-v2 (built on another branch, not uploaded); the shield of the sheet is missing",
        "validation": "assets prepare was NOT run; replaced by the generator asserts (R15 parts, feet at z = 0, head top 5.3-5.7, helmet top 5.45-5.85, hip joint 44-50 % of the height, triangle caps, mesh name length, no absolute paths in the .blend) and tests/enemy-skeleton-warrior.test.mjs; nonManifoldEdges are measured per mesh",
        "collision": "none defined (visual parts only); for gameplay use the standard R15 hit boxes",
        "meshes": [{"name": n, "r15Part": m["key"][2], "slot": m["key"][0], "option": m["key"][1], "kind": m["key"][3], "triangles": tri[n],
                    "sizeStuds": X.part_info(rig, m, n)["size"], "nonManifoldEdges": EC.non_manifold_edges(D, m)} for n, m in sorted(meshes.items())],
    }
    Path(path).write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- main
SHEET_VIEWS = [(590, 745, 35, 305), (775, 880, 35, 305), (885, 1045, 35, 305), (1045, 1125, 35, 305)]   # front, left, back, right of the sheet (1536 px wide)
SHEET_HERO = (0, 470, 0, 345)
SHEET_VARIANTS = (0, 603, 385, 685)


def main():
    ap = argparse.ArgumentParser(prog="enemy_skeleton_warrior.py")
    for k in ("--render", "--views", "--preset", "--compare", "--compare-variants", "--out", "--render-presets", "--deps"):
        ap.add_argument(k)
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    for k in ("--stats", "--save", "--list", "--hero", "--write-data", "--no-check"):
        ap.add_argument(k, action="store_true")
    a = ap.parse_args(ARGV)
    views = (a.views or "all").split(",")
    if a.compare:
        out = Path(a.render).resolve()
        boxes, names = SHEET_VIEWS, ["front", "left", "back", "right"]
        if a.hero:
            boxes, names = [SHEET_HERO] + boxes, ["three-quarter"] + names
        EC.compare(D, a.compare, boxes, [out / f"{n}.png" for n in names], Path(a.out).resolve() if a.out else out / "vergleich.png")
        return
    if a.compare_variants:
        out = Path(a.render).resolve()
        ids = list(EC.load_kit_data(PARTS_REL, PRESETS_REL)[1])
        EC.compare(D, a.compare_variants, [SHEET_VARIANTS], [out / i / "front.png" for i in ids], Path(a.out).resolve())
        return
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if a.write_data:
        write_data()
        print("WROTE", PARTS_REL, PRESETS_REL)
        return
    if a.list:
        for pid in EC.load_kit_data(PARTS_REL, PRESETS_REL)[1]:
            r = summarise(pid)
            print(f"PRESET {r['id']}: {r['triangles']} triangles in {r['meshCount']} meshes (cap {r['maxTriangles']}), tier {r['tier']}")
        return
    if a.render_presets:
        for pid in EC.load_kit_data(PARTS_REL, PRESETS_REL)[1]:
            rig, meshes, preset = build_meshes(pid)
            EC.render(D, rig, meshes, figure_names(meshes), Path(a.render_presets).resolve() / pid, ["front"], a.res, a.samples, STAND_POSE)
        return
    summaries = [summarise(pid) for pid in EC.load_kit_data(PARTS_REL, PRESETS_REL)[1]] if a.save else []
    rig, meshes, preset = build_meshes(a.preset or DEFAULT_PRESET)
    tri = sum(len(m["f"]) for m in meshes.values())
    print(f"ENEMY SKELETON {preset['id']}: {len(meshes)} meshes, {tri} triangles; head top {EC.head_top(rig):.3f}, helmet top {helmet_top(meshes):.3f}, figure top {EC.figure_extent(D, meshes)[1][2]:.3f}")
    if a.stats:
        for n in sorted(meshes):
            print(f"  {n}: {len(meshes[n]['f'])}")
    if "--no-check" not in ARGV:
        check(rig, meshes, preset)
    if a.save:
        assert preset["id"] == DEFAULT_PRESET
        EC.save_blend(D, ID, rig, meshes, REPO / BLEND_REL)
        write_spec(rig, meshes, preset, summaries, REPO / SPEC_REL)
        print("SAVED", BLEND_REL, SPEC_REL)
    if a.render:
        EC.render(D, rig, meshes, figure_names(meshes), Path(a.render).resolve(), views, a.res, a.samples, STAND_POSE)


if __name__ == "__main__":
    main()
