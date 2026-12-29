"""Enemy "Minotaur" (beast, R15, rigid per-part meshes) in the toy / low-poly style of the Robelior figures.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_minotaur.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --compare SHEET.webp --render DIR [--hero] --out FILE.png     (separate process: sheet crops above the renders)

Design sheet: owner's "Minotaurus" sheet (read from a path on the command line, never copied into the repository). Own proportions: the SCALES table below is fed to the pinned rig
R.Rig(...) (no post-scaling of any mesh): a huge brute, hip joint about 35 % of the height, very broad chest and shoulders, thick arms, long heavy legs in big boots, small bull head low between the shoulders;
the Head part top is about 9.8 studs, the horn tips about 11.2 (sheet: 2.8 m = 11.2 studs). All meshes are built in final studs on the Frame of that rig.
The body is sculpted from rounded blocks and ellipsoids (pecs, abs, lats, traps, deltoids, biceps, triceps, forearms, quads, calves); fur, horns, eyes, nose ring and the gear
(layered pauldrons, harness strap, vambraces, wrist wraps, skull belt, kilt, greaves, hooves) are separate parts. Eyes glow orange.
Units: kit coordinates are studs (Blender axes, front -Y, left +X, feet z = 0); the .blend holds metres (1 stud = 0.28 m), every mesh origin at its R15 part centre. Mesh names: <slot>__<option>__<Part>__fixed.
Reuses the pinned generator of commit aceea9a9 through enemy_common.py; nothing of the orc or skeleton enemy is imported or changed. Own procedural work, deterministic.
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
from toy_lib import A, Block, ball, box, mirror, mix, step, sheet, sweep, unit  # noqa: E402

REPO = EC.REPO
ID = "enemy-minotaur-v1"
SPEC_REL, BLEND_REL = f"assets/specs/{ID}.json", f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-minotaur.parts.json", "assets/characters/robelior-minotaur.presets.json"
DEFAULT_PRESET = "minotaur_brute_uncommon"
HUMAN_HEIGHT = EC.HUMAN_HEIGHT
HORN_TARGET = 11.2                    # design sheet: 2.8 m = 11.2 studs incl. the horns
# Part scales (w, h, d) of the Roblox part, fed to R.Rig. Human fit values for comparison: Head 1.25/1.16/1.2, UpperTorso 1.14/1.0/1.16, UpperArm .94/1.0/.94, UpperLeg 1.0/.8/1.02.
SCALES = {"Head": (1.45, 1.3, 1.7), "UpperTorso": (2.4, 1.95, 1.95), "LowerTorso": (2.6, 2.4, 1.9), "UpperArm": (1.9, 2.1, 1.9), "LowerArm": (1.8, 2.0, 1.8), "Hand": (1.9, 2.0, 1.9),
          "UpperLeg": (2.0, 2.05, 2.0), "LowerLeg": (1.75, 1.5, 1.85), "Foot": (2.1, 2.3, 2.7)}
HU = .30                              # head meshes sit this much higher than the Head part centre (taller, prouder bull head)
HS = 1.12                             # head meshes are enlarged by this about (0, 0, z0 + HU): a bigger bull head without a SCALES change
LEG_SHARE = (.30, .40)                # asserted: hip joint height / horn top
MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = 3500, 17000
SHEET_TRIANGLES = 12000               # design sheet: LOD0 8000 - 12000 (about <= 12k)
STAND_POSE = {**X.BASE_POSE, "LeftUpperArm": (2, -3, 0), "RightUpperArm": (2, -3, 0)}

BASE = dict(fur="#6B4A34", fur_dk="#45301f", fur_lt="#8c6a4a", skin="#b07a52", skin_dk="#8a5c3c", skin_hi="#c9a07a", snout="#a37455", nose="#3b2a27", socket="#120d0c",
            horn="#e6d6ae", horn_dk="#6b5a46", horn_tip="#3a3029", leather="#6A4B3A", leather_dk="#3f2c20", steel="#7A8088", steel_dk="#4a4e55", steel_hi="#aab0b8", rim="#9aa0a8",
            stud="#c9c3b4", cloth="#B82E2E", cloth_dk="#7a1e1e", gold="#D4AF37", hoof="#2b231f", bone="#e6dcc2", eye="#ff9a1f", eye_core="#fff0b0")
TIERS = {"Uncommon": dict(BASE)}      # "Robust": the hero view of the sheet
P = {}


def use_tier(name):
    P.clear()
    P.update(TIERS[name])


use_tier("Uncommon")

_solid = Block.solid


def _low_solid(self, col, *a, **k):
    """Toy / low-poly budget: at most 2 corner arcs, 1 flat step, 1 bevel row, 4 body rows."""
    for key, cap, dflt in (("arc", 2, 4), ("flat", 1, 3), ("seg", 1, 3), ("m", 4, 3)):
        k[key] = min(k.get(key, dflt), cap)
    return _solid(self, col, *a, **k)


Block.solid = _low_solid


# ---------------------------------------------------------------- helpers
def blob(c, r, col, n=10, m=7, p=2.2, fr=None):
    """Ellipsoid with a toy budget: about 80 % of the requested ring points, one ring less."""
    return ball(c, r, col, max(6, round(n * .8)), max(5, m - 1), p, fr)


def flat(comps):
    for c in comps:
        c.sharp = 1
    return comps


def ring(c, rx, ry, z, w, h, col, m=14, n=4):
    t = np.radians(np.linspace(0, 360, m, endpoint=False))
    pts = np.stack([c[0] + rx * np.cos(t), c[1] + ry * np.sin(t), 0 * t + z], 1)
    return sweep(pts, w, h, (0, 0, 1), col, n, m, 2.2, True)


def dome(c, rad, col, flat_h=.1, n=12, m=7):
    g = ball(c, rad, col, n, m, 2.3)
    g.v[:, 2] = np.maximum(g.v[:, 2], c[2] - flat_h)
    return g


def stud(p, nrm, r, col):
    up = (0, 0, 1) if abs(unit(A(nrm, float))[2]) < .9 else (0, 1, 0)
    return ball(p, (r, r, r * .55), col, 6, 4, 2.0, T.frame(nrm, up))


def saw(u, n):
    return np.abs(((u * n) % 1.0) - .5) * 2


def tuft(b, d, ln, wd, c_base, c_tip, bend=(0, 0, 0), nrm=None):
    """One fur clump: a tapered curved spike from b along d."""
    b, d = A(b, float), unit(A(d, float))
    bend = A(bend, float)
    if nrm is None:
        nrm = np.cross(d, (0, 0, 1)) if abs(d[2]) < .9 else np.cross(d, (1, 0, 0))
    path = [b, b + d * ln * .5 + bend * .3, b + d * ln + bend]
    return sweep(path, lambda k: wd * (1 - .75 * k ** 1.5) + .03, lambda k: wd * .55 * (1 - .8 * k) + .03, nrm, lambda k: mix(c_base, c_tip, k), 5, 3, 2.0)


def tb(f):
    """Torso block (UpperTorso): V shape, broad chest, narrow waist."""
    w = f.w
    return Block([(w - .30, 0, 0, 1.45, .92, .35), (w + .50, 0, 0, 1.62, .98, .40), (w + 1.60, 0, -.02, 2.15, 1.08, .45), (w + 2.50, 0, 0, 2.32, 1.08, .50),
                  (w + 3.15, 0, .05, 2.05, .95, .45), (w + 3.40, 0, .10, 1.20, .80, .40)])


def pelvis(f):
    return Block([(f.hp - .3, 0, 0, 1.55, .96, .40), (f.w - .8, 0, 0, 1.58, .98, .40), (f.w + .25, 0, 0, 1.45, .93, .35)])


# ---------------------------------------------------------------- body (muscle, fixed colours)
def fist(f, col, col_hi):
    """Plain block fist like the playable races (left hand): wrist and palm block, slightly tapered fist block, one blocky thumb on the inner front side."""
    x, wr = f.xa, f.wr
    taper = lambda v: v * (1 - .09 * np.clip(-v[:, 2:] / .60, -1, 1)) ** [1, 1, 0]  # noqa: E731
    return flat([box((x, 0, wr - .16), (.52, .52, .30), .14, col, seg=3),
                 box((x, -.05, wr - .92), (.74, .72, .60), .20, col_hi, seg=4, shape=taper),
                 box((x - .72, -.46, wr - .76), (.23, .27, .42), .11, col_hi, T.frame((.08, -.20, 1), (0, 1, 0)), 3)])


def head_put(kit, f, slot, opt, comps):
    """Head meshes, enlarged by HS about (0, 0, z0 + HU)."""
    c0 = A((0, 0, f.z0 + HU), float)
    for c in comps:
        c.v = c0 + (c.v - c0) * HS
    kit.put(slot, opt, "Head", "fixed", comps)


def body(kit, f, slot, opt):
    w, hp, kn, an, sh, el, wr, xa, xl = f.w, f.hp, f.kn, f.an, f.sh, f.el, f.wr, f.xa, f.xl
    SK, SD, SH, FU = P["skin"], P["skin_dk"], P["skin_hi"], P["fur"]
    put = lambda part, comps: kit.put(slot, opt, part, "fixed", comps)  # noqa: E731
    t = tb(f)
    up = [t.solid(SK, w - .30, w + 3.4, 0, .06, m=5, top=.2),
          blob((0, -.15, w + 1.75), (1.95, 1.0, 1.55), SK, 10, 7, 2.1),                                 # round barrel chest over the block
          blob((0, -.35, w + .55), (1.45, .95, .75), SK, 9, 6, 2.1)]                                    # round belly
    for s in (-1, 1):
        up.append(blob((s * .98, -.66, w + 2.35), (1.15, .72, .80), SH, 10, 7, 2.2))                  # pec
        up.append(blob((s * .98, -.9, w + 1.85), (.80, .30, .22), SD, 8, 5, 2.2))                     # under-pec shadow
        up.append(blob((s * 1.55, -.30, w + .95), (.50, .72, .85), SK, 8, 6, 2.2))                    # obliques
        up.append(blob((s * 1.45, .62, w + 1.95), (.95, .62, 1.15), SH, 9, 6, 2.2))                   # lats
        up.append(blob((s * .85, .55, w + 3.0), (1.0, .70, .55), SD, 8, 6, 2.2))                      # traps
        up.append(blob((s * .78, .70, w + 1.7), (.55, .30, 1.0), SH, 8, 6, 2.2))                      # back muscles
        for r in range(3):
            up.append(blob((s * .36, -.92, w + .30 + .55 * r), (.34, .17, .26), SH, 8, 5, 2.3))       # abs
    up.append(blob((0, .45, w + 3.20), (1.5, 1.0, .8), FU, 9, 6, 2.2))                                  # neck hump
    up.append(blob((0, .78, w + 2.0), (2.1, .55, 1.55), P["fur_dk"], 10, 7, 2.3))                        # fur mantle over the back
    up += [blob((s * 1.2, .85, w + .8), (.8, .4, .6), FU, 8, 6, 2.2) for s in (-1, 1)]
    put("UpperTorso", up)
    lo = [pelvis(f).solid(SK, hp - .3, w + .3, 0, .08, m=3), blob((0, .65, hp + .05), (1.2, .5, .5), SK, 8, 5, 2.2)]
    put("LowerTorso", lo)
    ua = Block([(el - .15, xa, 0, .62, .60, .25), (el + .55, xa, 0, .82, .80, .30), (sh - .35, xa, 0, .90, .86, .30), (sh + .45, xa, 0, .80, .80, .30)])
    mid = (sh + el) / 2 + .15
    uarm = [ua.solid(SK, el - .15, sh + .45, 0, .08, m=5, top=.25),
            blob((xa + .05, 0, sh - .12), (1.12, 1.05, 1.0), SH, 10, 7, 2.1),                         # deltoid
            blob((xa, -.40, mid), (.78, .64, 1.05), SH, 9, 6, 2.1),                                   # biceps
            blob((xa + .02, .44, mid + .05), (.74, .56, 1.05), SD, 9, 6, 2.1)]                        # triceps
    kit.lr(slot, opt, "UpperArm", "fixed", uarm)
    la = Block([(wr + .05, xa, 0, .52, .50, .20), (wr + .55, xa, 0, .70, .66, .25), (el - .55, xa, 0, .84, .80, .30), (el + .12, xa, 0, .80, .78, .30)])
    larm = [la.solid(SK, wr + .05, el + .12, 0, .08, m=5, top=.25),
            blob((xa + .06, -.20, el - .75), (.72, .60, .90), SH, 9, 6, 2.1),                         # forearm flexors
            blob((xa - .05, .24, el - .90), (.60, .52, .85), SD, 8, 6, 2.1)]
    kit.lr(slot, opt, "LowerArm", "fixed", larm)
    kit.lr(slot, opt, "Hand", "fixed", fist(f, SK, SH))
    ul = Block([(kn - .1, xl, 0, .78, .82, .30), (kn + .75, xl, 0, 1.02, 1.06, .38), (hp - .40, xl, 0, 1.06, 1.08, .40), (hp + .15, xl, 0, .96, 1.00, .34)])
    mt = (hp + kn) / 2 + .15
    uleg = [ul.solid(FU, kn - .1, hp + .15, 0, .08, m=5, top=.25),
            blob((xl + .08, -.55, mt), (.88, .64, 1.15), FU, 9, 6, 2.1),                     # quad
            blob((xl + .55, -.08, mt), (.50, .78, 1.1), FU, 8, 6, 2.1),                               # outer thigh
            blob((xl, .60, mt + .05), (.88, .58, 1.1), FU, 8, 6, 2.1)]                       # hamstring
    kit.lr(slot, opt, "UpperLeg", "fixed", uleg)
    ll = Block([(an + .1, xl, .05, .60, .66, .24), (kn - .55, xl, .12, .84, .90, .32), (kn + .12, xl, .05, .82, .84, .30)])
    lleg = [ll.solid(FU, an + .1, kn + .12, 0, .08, m=4, top=.2), blob((xl, .50, kn - .50), (.72, .62, .85), FU, 8, 6, 2.1),
            blob((xl, .05, an + .15), (.62, .62, .42), P["fur"], 8, 5, 2.2)]                        # fetlock fur
    kit.lr(slot, opt, "LowerLeg", "fixed", lleg)
    kit.lr(slot, opt, "Foot", "fixed", [blob((xl, .05, .38), (.55, .55, .30), P["hoof"], 7, 5, 2.2)])


# ---------------------------------------------------------------- head
def face(kit, f, slot, opt):
    z0 = f.z0 + HU
    SK, FU, FD = P["snout"], P["fur"], P["fur_dk"]
    out = [blob((0, -.05, z0 - .45), (1.05, .88, .95), P["skin"], 9, 6, 2.2),                         # thick neck
           blob((0, .10, z0 + .85), (.88, .92, .78), FU, 11, 8, 2.2),                                # cranium
           blob((0, -.85, z0 + .52), (.70, .85, .56), SK, 10, 7, 2.3),                               # mid muzzle (broad bridge)
           blob((0, -1.55, z0 + .42), (.80, .62, .52), SK, 10, 7, 2.3),                              # big square bull snout
           blob((0, -2.07, z0 + .52), (.54, .22, .24), P["nose"], 10, 6, 2.5),                       # dark nose tip only
           blob((0, -1.00, z0 - .02), (.56, .90, .26), P["skin"], 9, 6, 2.2),                        # lower jaw
           blob((0, -1.70, z0 + .02), (.56, .34, .16), P["skin_dk"], 8, 5, 2.4),                     # brown lip
           blob((0, -1.12, z0 + .24), (.56, .72, .035), P["socket"], 8, 4, 2.2)]                      # mouth line
    for s in (-1, 1):
        out.append(blob((s * .62, -.90, z0 + 1.31), (.50, .16, .30), FD, 9, 6, 2.2, T.frame((0, -1, 0), (-s * .38, 0, 1))))  # heavy angry brow, outer end high
        out.append(blob((s * .16, -1.00, z0 + 1.13), (.24, .24, .17), FD, 7, 5, 2.2))                 # inner brow, low between the eyes
        out.append(blob((s * .78, -.62, z0 + 1.34), (.30, .32, .16), FD, 6, 5, 2.2))                 # outer brow, raised: slanted, angry look
        out.append(blob((s * .64, -.52, z0 + .42), (.36, .50, .42), FU, 8, 6, 2.2))                  # cheek
        out.append(blob((s * .25, -2.27, z0 + .55), (.12, .06, .09), P["socket"], 6, 5, 2.2))        # nostril
        out.append(blob((s * .70, -.88, z0 + .94), (.37, .20, .24), P["socket"], 7, 5, 2.2))         # eye socket
        ear = sweep([(s * .78, .08, z0 + .85), (s * 1.30, .12, z0 + .92), (s * 1.85, .20, z0 + .80)], lambda k: .32 * (1 - .75 * k) + .03, .11, (0, 0, 1), FD, 5, 4, 2.0)
        out += [ear, blob((s * 1.32, .02, z0 + .90), (.40, .06, .18), P["skin_hi"], 6, 4, 2.2)]
    out.append(blob((0, -.62, z0 + 1.38), (.36, .22, .16), FU, 7, 5, 2.2))                           # forehead
    head_put(kit, f, slot, opt, out)


def horn_col(k):
    return mix(mix(P["horn_dk"], P["horn"], step(0.0, .25, k)), P["horn_tip"], step(.72, .97, k))


def horns(kit, f, slot, opt):
    z0 = f.z0 + HU
    out = []
    zz = lambda v: 1.12 + (v - 1.12) * .72 - .10  # noqa: E731  keep the tips under 11.5 now the head is higher
    for s in (1, -1):
        path = [(s * .78, -.05, z0 + zz(1.12)), (s * 1.62, -.10, z0 + zz(1.20)), (s * 2.55, -.10, z0 + zz(1.62)), (s * 3.08, -.20, z0 + zz(2.40)), (s * 2.78, -.40, z0 + zz(2.97)), (s * 2.25, -.50, z0 + zz(3.12))]
        out.append(sweep(path, lambda k: .62 * (1 - k) ** .8 + .05, lambda k: .62 * (1 - k) ** .8 + .05, (0, 1, 0), horn_col, 6, 16, 2.0, ends=.08))
        out.append(ring((s * .72, -.05), .42, .42, z0 + 1.10, .12, .30, P["horn_dk"], 8, 4))
    head_put(kit, f, slot, opt, out)


def eyes(kit, f, slot, opt):
    z0 = f.z0 + HU
    out = []
    for s in (-1, 1):
        out.append(blob((s * .70, -1.04, z0 + .95), (.28, .11, .17), P["eye"], 8, 6, 2.2))
        out.append(blob((s * .66, -1.14, z0 + .94), (.11, .05, .09), P["eye_core"], 6, 4, 2.2))
    head_put(kit, f, slot, opt, out)


def nose_ring(kit, f, slot, opt):
    z0 = f.z0 + HU
    t = np.radians(np.linspace(0, 360, 12, endpoint=False))
    pts = np.stack([.30 * np.cos(t), -2.27 + 0 * t, z0 + .08 + .34 * np.sin(t)], 1)
    out = [sweep(pts, .055, .055, (0, -1, 0), P["gold"], 5, 12, 2.0, True)]
    head_put(kit, f, slot, opt, out)


# ---------------------------------------------------------------- fur (shaggy tufts, separate part)
def fur(kit, f, slot, opt):
    """Shaggy mane of tapering locks (dark base, lighter tip) framing the head, over the neck and down the upper back to a point, plus beard braid and chest locks."""
    w, z0 = f.w, f.z0 + HU
    c1, c2, c3 = P["fur_dk"], P["fur"], P["fur_lt"]
    rng = np.random.default_rng(7)

    def lock(b, d, ln, wd, col, tip):
        """A flat pointed lock lying on the body: wide across the surface, thin outward."""
        d = unit(A(d, float))
        out_ = unit(A((b[0] * .6, b[1], 0), float)) if abs(b[0]) + abs(b[1]) > .01 else A((0, 1, 0), float)
        b, bend = A(b, float), out_ * .16
        path = [b, b + d * ln * .45 + bend, b + d * ln + bend * .5]                                       # broad root, belly, sharp tip
        wdt = lambda k: wd * 1.3 * (1 - k ** 1.4) + .02  # noqa: E731
        return sweep(path, wdt, lambda k: wd * .50 * (1 - k) + .02, np.cross(d, out_), lambda k: mix(col, tip, k * k), 5, 3, 2.0)

    # head: rows of locks around the back and sides of the skull, the face stays free
    hd = flat([blob((0, .25, z0 + .80), (.98, .80, .82), c1, 10, 7, 2.2)])
    for row, (z, r, ln, col, tip) in enumerate(((1.52, .55, .80, c2, c3), (1.22, .88, .95, c1, c2), (.72, .98, 1.10, c2, c1))):
        for i, a in enumerate(np.radians(np.linspace(-112, 112, 7 + row % 2))):
            b = (r * math.sin(a), .08 + r * .92 * math.cos(a), z0 + z + .07 * (i % 2))
            hd.append(lock(b, (math.sin(a) * .65, math.cos(a) * .65, -.62), ln * (.88 + .28 * rng.random()), .34, col if i % 2 else c2, tip))
    for x, ln in ((-.34, .52), (0, .66), (.34, .52)):                                                    # forelock between the horns
        hd.append(tuft((x, -.34, z0 + 1.56), (x * .7, -.75, -.22), ln, .22, c2, c3, nrm=(1, 0, 0)))
    for s in (-1, 1):                                                                                    # jaw / cheek locks
        for k, (y, z, ln) in enumerate(((-.62, .28, .80), (-.28, .50, 1.00), (.10, .42, 1.05))):
            hd.append(tuft((s * .80, y, z0 + z), (s * .55, -.12 + .15 * k, -.78), ln, .27, c2 if k % 2 else c1, c2, nrm=(0, 1, 0)))
    hd.append(tuft((0, -1.20, z0 - .02), (0, -.35, -1), .65, .30, c1, c2, nrm=(1, 0, 0)))                # chin tuft, braid below
    for i in range(5):                                                                                   # beard braid: chain of interlocking links hanging in front of the chest
        z = z0 - .40 - .34 * i
        hd.append(ball((.09 * (-1) ** i, -1.36 - .02 * i, z), (.19 - .015 * i, .17, .25), c1 if i % 2 else c2, 6, 5, 2.2))
    hd.append(tuft((0, -1.44, z0 - 2.02), (0, -.1, -1), .52, .20, c1, c2, nrm=(1, 0, 0)))
    hd.append(ring((0, -1.43), .17, .13, z0 - 1.28, .07, .06, P["leather"], 6, 3))
    head_put(kit, f, slot, opt, hd)
    # upper back: a slim core hump with overlapping rows of locks that narrow to a point
    ut = flat([blob((0, .72, w + 2.75), (1.55, .62, .95), c1, 10, 7, 2.2), blob((0, .82, w + 1.65), (1.05, .48, .95), c1, 9, 6, 2.2)])
    rows = ((3.62, .72, 1.75, 6, 1.15, .42), (3.05, 1.15, 1.70, 7, 1.25, .42), (2.35, 1.35, 1.45, 6, 1.30, .41), (1.65, 1.33, 1.02, 5, 1.20, .38), (1.00, 1.22, .55, 3, 1.15, .36))
    for row, (z, y, hw, n, ln, wd) in enumerate(rows):
        for i, u in enumerate(np.linspace(-1, 1, n)):
            b = (u * hw, y - .30 * u * u, w + z - .14 * abs(u) + .08 * (i % 2))
            col = (c1, c2)[(i + row) % 2]
            ut.append(lock(b, (u * .36, .26, -1), ln * (.85 + .30 * rng.random()), wd, col, c3 if (i + row) % 3 == 0 else c2))
    ut.append(lock((0, 1.02, w + .45), (0, .12, -1), 1.05, .36, c2, c1))                                 # pointed end of the mane
    for s in (-1, 1):
        for k, (x, y, z) in enumerate(((1.45, .20, 3.42), (1.20, -.45, 3.30), (.62, -.78, 3.22))):       # collar locks over the trapezius and collar bones
            ut.append(tuft((s * x, y, w + z), (s * .45, -.55 if k else -.1, -.75), .95, .36, c2, c3 if k == 1 else c1, nrm=(1, 0, 0)))
        for i in range(2):                                                                               # chest locks beside the beard
            ut.append(tuft((s * (.34 + .10 * i), -1.12, w + 2.85 - .55 * i), (s * .35, -.28, -1), .80 - .10 * i, .27, c1, c2, nrm=(1, 0, 0)))
    kit.put(slot, opt, "UpperTorso", "fixed", ut)


# ---------------------------------------------------------------- gear
def pauldrons(kit, f, slot, opt):
    """Pauldron (left, mirrored) seated on the deltoid: domed cap with rim, a pointed ridge running out past the shoulder, one lame below, short spikes and rivets."""
    xa, sh, el = f.xa, f.sh, f.el
    st, sd, rm, hi, lt = P["steel"], P["steel_dk"], P["rim"], P["steel_hi"], P["leather"]
    cx = xa + .12

    def turn(comps, ang):
        """Outer edge turns down about the shoulder."""
        a = math.radians(ang)
        for c in comps:
            dx, dz = c.v[:, 0] - cx, c.v[:, 2] - (sh + .25)
            c.v[:, 0], c.v[:, 2] = cx + dx * math.cos(a) + dz * math.sin(a), sh + .25 - dx * math.sin(a) + dz * math.cos(a)
        return comps
    cap = [dome((cx, 0, sh + .22), (1.34, 1.26, .92), st, .10, 10, 7),
           ring((cx, 0), 1.30, 1.22, sh + .14, .11, .12, rm, 12, 4),
           sweep([(cx - .95, 0, sh + .88), (cx, 0, sh + 1.20), (cx + .95, 0, sh + .96), (cx + 1.82, 0, sh + .66)], lambda k: .34 * (1 - k ** 2) + .03, lambda k: .24 * (1 - k ** 2) + .03, (0, 1, 0), lambda k: mix(sd, hi, k), 4, 8, 2.0, ridge=.35)]
    for ay in (-1, 1):                                                  # a short spike front and back of the ridge
        b = A((cx + .35, ay * .66, sh + .88), float)
        d = unit(A((.35, ay * .55, 1.0), float))
        cap.append(sweep([b, b + d * .30, b + d * .62], lambda t: .22 * (1 - t) + .02, lambda t: .22 * (1 - t) + .02, (0, 1, 0), lambda t: mix(sd, hi, t), 5, 3, 2.0))
    cap += [stud((cx + 1.22 * math.cos(a), 1.16 * math.sin(a), sh + .30), (math.cos(a), math.sin(a), .35), .11, P["stud"]) for a in np.radians((-125, -90, -55, -20, 20))]
    cap.append(stud((cx + .55, -1.03, sh + .66), (.2, -1, .5), .15, P["gold"]))
    ang = np.radians(np.linspace(-115, 115, 8))                          # lower lame hugging the outer arm
    pts = np.stack([xa + .10 + 1.22 * np.cos(ang), 1.14 * np.sin(ang), 0 * ang + sh - .24], 1)
    lame = [sweep(pts, .10, .27, (0, 0, 1), sd, 4, 8, 4.0), sweep(pts - [0, 0, .25], .12, .05, (0, 0, 1), rm, 4, 8, 3.0)]
    out = turn(cap + lame, 10)
    out.append(ring((xa, 0), 1.0, .95, (sh + el) / 2 - .1, .12, .22, lt, 12, 4))                      # biceps strap
    kit.lr(slot, opt, "UpperArm", "fixed", flat(out[:-1]) + out[-1:])


def harness(kit, f, slot, opt):
    """Broad leather strap diagonally across the chest and belly, proud of the pecs, with steel edge studs and a buckle; a thinner counter strap."""
    w = f.w
    pts = [(-1.75, -.55, w + 3.32), (-1.45, -1.28, w + 2.85), (-.95, -1.47, w + 2.35), (-.25, -1.32, w + 1.82), (.45, -1.24, w + 1.28), (1.05, -1.17, w + .68), (1.45, -1.02, w + .18)]
    out = [sweep(pts, .34, .10, (0, -1, 0), P["leather"], 4, 10, 4.0),
           sweep([(1.75, -.55, w + 3.30), (1.40, -1.30, w + 2.78), (.90, -1.46, w + 2.30)], .20, .08, (0, -1, 0), P["leather_dk"], 4, 5, 4.0)]
    out.append(box((.45, -1.38, w + 1.28), (.34, .10, .30), .07, P["steel"], T.frame((.66, 0, .75), (0, 1, 0)), 3))
    out.append(ball((.45, -1.50, w + 1.28), (.14, .06, .14), P["gold"], 6, 4, 2.0))
    out += [stud((x, y - .12, z), (0, -1, 0), .09, P["stud"]) for x, y, z in (pts[1], pts[2], pts[5])]
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def bracers(kit, f, slot, opt):
    xa, wr, el = f.xa, f.wr, f.el
    z0, z1 = wr + .22, el - .22
    v = Block([(z0, xa, 0, .66, .62, .22), (z0 + (z1 - z0) * .55, xa, 0, .92, .88, .28), (z1, xa, 0, .98, .94, .28)])
    out = [v.solid(P["leather"], z0, z1, .02, .06, m=4, top=.1),
           v.solid(P["steel_dk"], z0 + (z1 - z0) * .22, z1 - .05, .14, .06, m=3, top=.06),
]
    for k in range(3):
        a = math.radians(-60 + 60 * k)
        out.append(stud((xa + .90 * math.cos(a) * 1.0, -.86 * math.sin(-a) * 0 - .80 * math.cos(a), z0 + (z1 - z0) * (.40 + .12 * k)), (0, -1, 0), .10, P["stud"]))
    kit.lr(slot, opt, "LowerArm", "fixed", flat(out[1:]) + out[:1])


def wraps(kit, f, slot, opt):
    xa, wr = f.xa, f.wr
    out = [ring((xa, 0), .70, .66, wr + .02, .14, .30, P["leather"], 12, 4), ring((xa, 0), .74, .70, wr - .22, .10, .08, P["leather_dk"], 12, 3)]
    kit.lr(slot, opt, "Hand", "fixed", out)


def skull_belt(kit, f, slot, opt):
    w, hp = f.w, f.hp
    pv = pelvis(f)
    out = [pv.solid(P["leather"], w - .72, w + .02, .10, .05, m=2, top=.05)]
    sx, sy, sz = 0, -1.30, w - .30                                         # big horned skull on the belt buckle
    out.append(ball((sx, sy + .12, sz - .30), (.92, .12, .70), P["steel_dk"], 7, 4, 2.6))                    # backing plate
    out.append(ball((sx, sy, sz + .12), (.62, .42, .52), P["bone"], 8, 6, 2.2))                               # cranium
    out.append(ball((sx, sy - .06, sz - .45), (.42, .34, .26), P["bone"], 8, 5, 2.2))                         # jaw
    out += [ball((s * .24, sy - .34, sz + .08), (.17, .08, .17), P["socket"], 6, 4, 2.2) for s in (-1, 1)]    # eye sockets
    out.append(ball((0, sy - .38, sz - .16), (.07, .05, .12), P["socket"], 5, 4, 2.2))                        # nose hole
    out += [sweep([(s * .50, sy + .02, sz + .35), (s * 1.05, sy + .02, sz + .50), (s * 1.30, sy, sz + 1.05)], lambda k: .17 * (1 - k) + .03, lambda k: .17 * (1 - k) + .03, (0, -1, 0), P["bone"], 5, 5, 2.0) for s in (-1, 1)]
    for a in np.radians((0, 120, 240)):
        out.append(stud((1.02 * math.cos(a) * .0 + .70 * math.cos(a) * 1.3, sy + .2, sz - .30 + .45 * math.sin(a)), (0, -1, 0), .07, P["stud"]))
    kit.put(slot, opt, "LowerTorso", "fixed", flat(out[1:]) + out[:1])


def kilt(kit, f, slot, opt):
    """Fur skirt of tufts around the belt, long red torn cloth hanging down the front and the back."""
    w, hp, kn = f.w, f.hp, f.kn
    rng = np.random.default_rng(11)
    zt = w - .72
    out = []
    for i in range(8):
        a = math.radians(360 * i / 8 + 18)
        x, y = 1.50 * math.cos(a), 1.08 * math.sin(a)
        if y < -.4 and abs(x) < .8:
            continue
        out.append(tuft((x, y, zt), (math.cos(a) * .35, math.sin(a) * .35, -1), 1.35 + .5 * rng.random(), .46, P["fur_dk"], P["fur"] if rng.random() < .6 else P["fur_lt"]))
    L = zt - (kn - .45)                                                  # long cloth: hangs to just below the knee guards

    def fn(u, v):
        x = (2 * u - 1) * (.92 - .10 * v)
        z = zt - (L - .15 * np.abs(2 * u - 1) - .55 * saw(u, 4) * (.5 + .5 * np.sin(u * 11 + 1)) - .1 * np.sin(u * 29)) * v
        return np.stack([x, -(1.12 + .06 * v) + 0 * x, z], -1)
    out.append(sheet(fn, .07, P["cloth"], (0, -1, 0), .05, 5, 4, -.08))
    out.append(sheet(lambda u, v: np.stack([(2 * u - 1) * (1.05 - .15 * v), (.98 + .05 * v) + 0 * u, zt - (L * .97 - .5 * saw(u, 5)) * v], -1), .07, P["cloth"], (0, 1, 0), .05, 4, 4, -.08))
    kit.put(slot, opt, "LowerTorso", "fixed", out)


def greaves(kit, f, slot, opt):
    xl, kn, an, hp = f.xl, f.kn, f.an, f.hp
    st, sd, lt = P["steel"], P["steel_dk"], P["leather"]
    sh_ = [blob((xl, -.66, kn - .62), (.52, .20, .78), st, 8, 6, 2.4), blob((xl, -.90, kn + .08), (.66, .30, .52), sd, 9, 6, 2.4),
           ring((xl, .05), .78, .80, kn - .30, .12, .16, lt, 12, 4), ring((xl, .08), .64, .68, an + .62, .12, .16, lt, 12, 4)]
    sh_.append(sweep([(xl, -.80, kn - .12), (xl, -.82, kn - .62), (xl, -.74, kn - 1.12)], .10, .05, (0, -1, 0), P["steel_hi"], 4, 6, 2.0, ridge=.3))
    sh_ += [stud((xl + dx, -1.12, kn + .20), (0, -1, 0), .09, P["stud"]) for dx in (-.34, .34)]
    wrap = Block([(an + .1, xl, .05, .60, .66, .24), (kn - .55, xl, .12, .84, .90, .32), (kn - .25, xl, .08, .82, .86, .30)])
    sh_.append(wrap.solid(P["leather_dk"], an + .25, kn - .3, .09, .06, m=3, top=.06))
    kit.lr(slot, opt, "LowerLeg", "fixed", flat(sh_[:2]) + sh_[2:])
    th = [ring((xl, 0), 1.0, 1.04, kn + .85, .12, .22, lt, 12, 4)]
    kit.lr(slot, opt, "UpperLeg", "fixed", th)


def hooves(kit, f, slot, opt):
    xl, an, kn = f.xl, f.an, f.kn
    out = []
    for dx in (-.46, .46):                                                # two big cloven hooves
        b = Block([(0, xl + dx, -.70, .42, 1.00, .14), (.32, xl + dx, -.66, .44, .92, .16), (.70, xl + dx, -.50, .40, .72, .16)])
        out.append(b.solid(P["hoof"], 0, .70, 0, .04, m=2, top=.1, arc=2, flat=1, seg=1))
    out.append(blob((xl, .25, .34), (.80, .55, .34), P["hoof"], 8, 5, 2.4))
    out.append(blob((xl, -.30, .78), (1.00, 1.15, .56), P["leather_dk"], 8, 6, 2.3))         # big boot upper over the foot
    out.append(ring((xl, -.15), .95, 1.05, .62, .14, .16, P["steel_dk"], 8, 3))               # steel toe band
    kit.lr(slot, opt, "Foot", "fixed", out)
    top = kn - .12
    wrap = Block([(an - .05, xl, .05, 1.0, 1.06, .34), (an + .70, xl, .05, 1.12, 1.16, .38), (top, xl, .02, 1.18, 1.22, .38)])
    shaft = [wrap.solid(P["leather_dk"], an - .05, top, 0, .08, m=3, top=.1)]
    shaft += [ring((xl, .03), 1.08 + .04 * k, 1.12 + .04 * k, an + z, .14, .20, P["steel_dk"] if k % 2 == 0 else P["leather"], 8, 3) for k, z in enumerate((.22, .62, 1.02, 1.42))]
    shaft.append(ring((xl, .02), 1.20, 1.24, top, .16, .22, P["steel_dk"], 8, 3))
    shaft += [stud((xl + dx, -1.17, an + z), (0, -1, 0), .09, P["stud"]) for dx in (-.42, .42) for z in (.22, 1.02)]
    kit.lr(slot, opt, "LowerLeg", "fixed", flat(shaft[1:]) + shaft[:1])


BUILDERS = {
    "body.mino_muscle": (body, "mino_muscle"), "face.mino_bull": (face, "mino_bull"), "horns.mino_curved": (horns, "mino_curved"), "eyes.mino_glow": (eyes, "mino_glow"),
    "ring.mino_gold": (nose_ring, "mino_gold"), "fur.mino_shaggy": (fur, "mino_shaggy"), "shoulders.mino_layered": (pauldrons, "mino_layered"), "torso.mino_harness": (harness, "mino_harness"),
    "bracers.mino_vambrace": (bracers, "mino_vambrace"), "gloves.mino_wraps": (wraps, "mino_wraps"), "belt.mino_skull": (skull_belt, "mino_skull"), "accessory.mino_kilt": (kilt, "mino_kilt"),
    "legs.mino_greaves": (greaves, "mino_greaves"), "boots.mino_hooves": (hooves, "mino_hooves"),
}
PART_NOTES = {
    "body.mino_muscle": "Muscular bare body, rigid per R15 part: V-shaped torso with shaped pecs, abs, obliques, lats and traps, neck hump, deltoids, biceps/triceps, forearms, plain block fists with one thumb, quads, hamstrings, calves, fur fetlocks.",
    "face.mino_bull": "Bull head: cranium, brow ridges, cheeks, long muzzle with snout and nose pad, nostrils, lower jaw and mouth line, ears, thick neck (extends in front of the Head part box).",
    "horns.mino_curved": "Two thick curved cream horns with dark base rings and dark tips, curving up and inwards (span about 6.3 studs).", "eyes.mino_glow": "Orange eye glow in dark sockets (own part; Neon material is a later import step).",
    "ring.mino_gold": "Gold nose ring.", "fur.mino_shaggy": "Shaggy mane of tapering locks around the head, over the neck and down the upper back to a point, forelock, jaw and collar locks, chin tuft, beard braid and chest locks (no tufts on arms or legs).",
    "shoulders.mino_layered": "Steel pauldrons seated on the shoulders (domed cap with rim, pointed ridge, one lame, short spikes, rivets), plus leather biceps strap (both sides).", "torso.mino_harness": "Broad leather strap diagonally across the chest with steel buckle and studs, and a shorter counter strap.",
    "bracers.mino_vambrace": "Heavy leather and steel vambraces with studs on both forearms.", "gloves.mino_wraps": "Leather wrist wraps (two rings); the fists stay bare.",
    "belt.mino_skull": "Broad leather belt with a big horned bone skull on a steel plate.", "accessory.mino_kilt": "Fur skirt of tufts, long red torn cloth hanging down the front and the back.",
    "legs.mino_greaves": "Steel knee guards and shin plates with leather straps, leather thigh strap.", "boots.mino_hooves": "Two big cloven black hooves, a leather boot upper over each foot with a steel toe band, and a tall banded leather boot shaft up to the knee with steel bands and studs.",
}
SLOT_ORDER = ["body", "face", "horns", "eyes", "ring", "fur", "torso", "shoulders", "bracers", "gloves", "belt", "accessory", "legs", "boots"]
MANDATORY = ("body", "face")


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
    kit = build_kit(R.Frame(rig), picked)
    meshes = X.bake_kit(kit, rig, rig)
    rig.picked = picked
    EC.check_part_meshes(preset, parts, picked, meshes)
    return rig, meshes, preset


def horn_top(meshes):
    return float(max(m["v"][:, 2].max() for m in meshes.values() if m["key"][0] == "horns"))


def hip_height(rig):
    return float(rig.pivot["LeftUpperLeg"].z)


def check(rig, meshes, preset):
    EC.check(D, meshes, preset, MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES)
    assert 9.2 <= EC.head_top(rig) <= 9.9, f"head top {EC.head_top(rig)}"
    top = horn_top(meshes)
    assert 10.8 <= top <= 11.5, f"horn top {top}"
    share = hip_height(rig) / top
    assert LEG_SHARE[0] <= share <= LEG_SHARE[1], f"hip joint share {share}"
    lo, hi = EC.figure_extent(D, meshes)
    assert (hi[0] - lo[0]) >= 8.0, f"figure width {hi[0] - lo[0]}"


def figure_names(meshes):
    return sorted(meshes)


def summarise(pid):
    rig, meshes, preset = build_meshes(pid)
    check(rig, meshes, preset)
    tri = sum(len(m["f"]) for m in meshes.values())
    return {"id": preset["id"], "role": preset["role"], "tier": preset["tier"], "triangles": tri, "meshCount": len(meshes), "maxTriangles": preset.get("maxTriangles", MAX_TOTAL_TRIANGLES), "parts": rig.picked}


# ---------------------------------------------------------------- data files and spec
def write_data():
    names = part_mesh_names()
    evidence = "Built in Blender and reviewed on front, left, right, back and three-quarter renders against the design sheet by the build agent on 2026-12-27 (not by the owner); part of the default Uncommon preset whose meshes are in the .blend. Not exported, not uploaded, not imported into Studio."
    picks = {s: pid for pid in BUILDERS for s in [part_slot(pid)]}
    parts = []
    for pid, (fn, opt) in BUILDERS.items():
        st = {"blender": {"state": "done", "blend": BLEND_REL, "evidence": evidence}, "uploaded": {"state": "none"}, "usable": {"state": "none"}}
        parts.append({"id": pid, "slot": part_slot(pid), "fits": ["minotaur"],
                      "fitting": {"minotaur": "Own proportions: R15 rig R.Rig(SCALES) of the generator (huge brute, broad chest, long heavy legs, small bull head, horn tips about 11.4 studs), built in final studs, no post-scaling; mesh origins at the R15 part centres; see assets/specs/enemy-minotaur-v1.json."},
                      "sheet": "enemy-minotaurus", "note": PART_NOTES[pid], "owner": "enemies", "meshes": names[pid], "states": st})
    head = {"generatedBy": "tools/gen/characters/enemy_minotaur.py --write-data (tables PART_NOTES / BUILDERS there)", "kit": "robelior-enemies", "maxTriangles": MAX_TOTAL_TRIANGLES, "owners": ["enemies"],
            "ownerSessions": {"enemies": "enemy session (tools/gen/characters/enemy_minotaur.py, preset file assets/characters/robelior-minotaur.presets.json)"},
            "states": {"blender": ["none", "in-progress", "done"], "uploaded": ["none", "done"], "usable": ["none", "done"]}}
    (REPO / PARTS_REL).write_text(json.dumps({**head, "parts": parts}, indent=1) + "\n", encoding="utf-8", newline="\n")
    pres = [{"id": DEFAULT_PRESET, "race": "minotaur", "role": "brute", "tier": "Uncommon", "maxTriangles": MAX_TOTAL_TRIANGLES, "picks": picks}]
    ph = {"generatedBy": "tools/gen/characters/enemy_minotaur.py --write-data; presets of assets/characters/robelior-minotaur.parts.json", "kit": "robelior-enemies",
          "tiers": "names follow the item rarities (src/shared/Eldoria/UiTheme.luau); the palette per tier is data in the generator (TIERS). Only Uncommon ('Robust', the hero view of the sheet) exists; Common, Rare, Epic and Legendary variants of the sheet are a later slice"}
    (REPO / PRESETS_REL).write_text(json.dumps({**ph, "presets": pres}, indent=1) + "\n", encoding="utf-8", newline="\n")


def write_spec(rig, meshes, preset, summaries, path):
    rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]  # noqa: E731
    lo, hi = EC.figure_extent(D, meshes)
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    top = horn_top(meshes)
    spec = {
        "id": ID, "category": "character-body",
        "description": "Enemy Minotaur (beast, mini-boss), default Uncommon tier 'Robust' (the hero view of the owner's design sheet 'Minotaurus'): huge brute about 11.4 studs at the horn tips (head top about 9.8), "
                       "hip joint about 35 % of the height, very broad round barrel chest (pecs, abs, lats, traps), big deltoids, biceps and forearms, narrower waist, long heavy legs with quads and calves in big boots, cloven hooves, bull head with snout, nostrils, ears, glowing orange eyes, gold nose ring and two big curved horns, "
                       "brown fur (shaggy mane of tapering locks around head, neck and upper back, beard with braid), steel pauldrons with a pointed ridge, diagonal chest strap, heavy vambraces, wrist wraps, belt with a big horned skull, fur skirt with long red cloth front and back, knee guards and tall banded boots. "
                       "14 parts as rigid R15 meshes; hands empty. Toy / low-poly style of the Robelior figures.",
        "status": "built in Blender, rendered and compared with the design sheet; uploaded 2026-12-29, not inserted or tested in Studio; not walk-tested, no animation test",
        "source": BLEND_REL, "generator": "tools/gen/characters/enemy_minotaur.py (shared helpers: tools/gen/characters/enemy_common.py)",
        "provenance": "procedural, own work: generated by the script above on top of the pinned generator of commit " + EC.DEPS_COMMIT + "; the owner's design sheet was looked at for proportions, colours and gear only. Nothing was traced, projected or copied from it, and the sheet is not part of the repository.",
        "license": "project licence (see LICENSE); no third-party content",
        "base": {"status": "PROVISIONAL", "sourceCommit": EC.DEPS_COMMIT, "sourceBranch": "feat/robelior-characters", "blobHashes": dict(sorted(EC.EXPECTED_BLOBS.items())),
                 "reused": ["R15 rig and frame (robelior_human.Rig fed with the own SCALES table, Frame, Kit)", "bake_kit, dress (export_robelior_kit)", "toy helpers (toy_lib)"],
                 "newlyBuilt": ["all body, head, fur and gear meshes of this model"]},
        "tierPalette": {"tier": preset["tier"], "tiers": {k: v for k, v in TIERS.items()}},
        "partsFile": PARTS_REL, "presetsFile": PRESETS_REL, "preset": preset["id"], "presets": summaries,
        "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
        "units": {"blender": "metre", "studM": X.STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y",
        "meshOrigin": "R15 part centre (rest pose) of the part the mesh belongs to; the objects sit under ROOT at the part centres",
        "colouring": "per-corner vertex colours (sRGB numbers, attribute EldoriaBake; 'Color' holds the linear render colour); all meshes are kind fixed (colour kept), soft occlusion baked in",
        "heightStuds": round(EC.head_top(rig), 3), "humanHeightStuds": HUMAN_HEIGHT, "hornTopStuds": round(top, 3), "figureHeightStuds": round(float(hi[2]), 3),
        "heightRatio": {"headTop": round(EC.head_top(rig) / HUMAN_HEIGHT, 3), "headTopExact": EC.head_top(rig), "scaleFactor": 1.0, "hornTarget": HORN_TARGET, "hipJointStuds": round(hip_height(rig), 3),
                        "legShare": round(hip_height(rig) / top, 3), "legShareRequired": list(LEG_SHARE), "scales": {k: list(v) for k, v in SCALES.items()},
                        "note": "own proportions: the SCALES table is fed to R.Rig, every mesh is built in final studs (no post-scaling). The design sheet gives 2.8 m = 11.2 studs for the whole figure incl. the horns; the Head part top is lower, hornTopStuds is the horn tip. "
                                "The sheet lists 1.9 - 2.2 m (7.6 - 8.8 studs) as the body height without horns; this build is about 1.2 times the sheet's R15 scale of 7.2 studs. humanHeightStuds is the old player-human reference only (about twice the player)."},
        "sheetProportions": {"source": "design sheet 'Proportionen & Masse'", "totalHeight": 11.2, "shoulderWidth": 8.8, "hipWidth": 5.6, "hipHeight": 2.8, "hornSpan": 6.4, "handSize": 1.8, "footLength": 2.4, "headSize": 2.8},
        "restExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]], "figureExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]],
        "triangleBudget": {"maxPerMesh": MAX_MESH_TRIANGLES, "maxTotal": MAX_TOTAL_TRIANGLES, "sheetTarget": SHEET_TRIANGLES,
                           "deviation": f"the design sheet gives LOD0 8000 - 12000 triangles (about <= 12k); the explicit cap here is {MAX_TOTAL_TRIANGLES} (over the sheet: domed pauldrons with a pointed ridge and short spikes, a shaggy mane of tapering locks with a beard braid, block fists, a horned belt skull, long cloth and tall banded boots); this build has {sum(tri.values())} in the default Uncommon preset; the cap per mesh is {MAX_MESH_TRIANGLES} (hard limit 19000); LOD1 - LOD3 are a later slice"},
        "maxTrianglesPerMesh": MAX_MESH_TRIANGLES, "maxTriangles": MAX_TOTAL_TRIANGLES, "triangles": sum(tri.values()), "meshCount": len(meshes),
        "partScales": {p: [round(x, 6) for x in rig.s[p]] for p in D.PARTS},
        "jointPivotsStuds": {p: rob(v) for p, v in rig.pivot.items()}, "partCentresStuds": {p: rob(v) for p, v in rig.centre.items()},
        "r15Parts": list(D.PARTS),
        "weapons": [], "weaponNote": "hands stay empty; the sheet shows a large double-bit battle axe (and a mace, a hammer and two more axes in its weapon set), none built here; no shield on the sheet",
        "validation": "assets prepare was NOT run; replaced by the generator asserts (R15 parts, feet at z = 0, head top 9.2-9.9, horn top 10.8-11.5, hip joint 30-40 % of the horn top, figure width, triangle caps, mesh name length, no absolute paths in the .blend) and tests/enemy-minotaur.test.mjs; nonManifoldEdges are measured per mesh",
        "collision": "none defined (visual parts only); for gameplay use a scaled R15 hit box",
        "meshes": [{"name": n, "r15Part": m["key"][2], "slot": m["key"][0], "option": m["key"][1], "kind": m["key"][3], "triangles": tri[n],
                    "sizeStuds": X.part_info(rig, m, n)["size"], "nonManifoldEdges": EC.non_manifold_edges(D, m)} for n, m in sorted(meshes.items())],
    }
    Path(path).write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- main
SHEET_VIEWS = [(640, 860, 85, 345), (880, 1010, 85, 345), (1010, 1200, 85, 345), (1215, 1350, 85, 345)]   # front, left, back, right of the sheet (1536 px wide)
SHEET_HERO = (190, 590, 40, 360)


def main():
    ap = argparse.ArgumentParser(prog="enemy_minotaur.py")
    for k in ("--render", "--views", "--preset", "--compare", "--out", "--deps"):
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
    summaries = [summarise(pid) for pid in EC.load_kit_data(PARTS_REL, PRESETS_REL)[1]] if a.save else []
    rig, meshes, preset = build_meshes(a.preset or DEFAULT_PRESET)
    tri = sum(len(m["f"]) for m in meshes.values())
    print(f"ENEMY MINOTAUR {preset['id']}: {len(meshes)} meshes, {tri} triangles; head top {EC.head_top(rig):.3f}, horn top {horn_top(meshes):.3f}, figure top {EC.figure_extent(D, meshes)[1][2]:.3f}, hip {hip_height(rig):.3f}")
    if a.stats:
        fr_ = R.Frame(rig)
        print("FRAME", {k: round(float(getattr(fr_, k)), 2) for k in ("w", "hp", "kn", "an", "sh", "el", "wr", "xa", "xl", "z0")})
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
        EC.render(D, rig, meshes, figure_names(meshes), Path(a.render).resolve(), views, a.res, a.samples, STAND_POSE, top_pad=1.8)


if __name__ == "__main__":
    main()
