"""Enemy "Cave troll" (monster, R15, rigid per-part meshes) in the toy / low-poly style of the Robelior figures.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_cave_troll.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --compare SHEET.webp --render DIR [--hero] --out FILE.png     (separate process: sheet crops above the renders)

Design sheet: owner's "Hoehlentroll (klein)" sheet (read from a path on the command line, never copied into the repository). Own proportions: the SCALES table below is fed to the pinned rig
R.Rig(...) (no post-scaling of any mesh): a heavy hunched brute, hip joint about 33 % of the height, very broad chest and shoulders, a hump on the back, long thick arms with big fists
that hang to the knees, short thick legs, small head pushed forward and low between the shoulders; Head part top about 9.6 studs, mane tips about 11 (sheet: 2.2 m = 11 studs).
All meshes are built in final studs on the Frame of that rig. The hunch is modelled in the blocks (chest and head forward of the hips), the rig itself stays upright.
The body is sculpted from rounded blocks and ellipsoids; blotches and warts, mane, beard, tusks, eyes, tooth necklace, bandolier, bracers, spiked shoulder, skull belt and loincloth are separate parts.
Static model: no rig and no animation yet (explicitly a later slice). Moss and rocks: the sheet shows none on the body (only blotches that look like rock), so none are built.
Units: kit coordinates are studs (Blender axes, front -Y, left +X, feet z = 0); the .blend holds metres (1 stud = 0.28 m), every mesh origin at its R15 part centre. Mesh names: <slot>__<option>__<Part>__fixed.
Reuses the pinned generator of commit aceea9a9 through enemy_common.py; nothing of the other enemies is imported or changed. Own procedural work, deterministic.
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
from toy_lib import A, Block, ball, mirror, mix, sheet, sweep, unit  # noqa: E402

REPO = EC.REPO
ID = "enemy-cave-troll-v1"
SPEC_REL, BLEND_REL = f"assets/specs/{ID}.json", f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-cave-troll.parts.json", "assets/characters/robelior-cave-troll.presets.json"
DEFAULT_PRESET = "cave_troll_common"
HUMAN_HEIGHT = EC.HUMAN_HEIGHT
TOP_TARGET = 11.0                     # design sheet: 2.2 m = 11 studs incl. the mane spikes
# Part scales (w, h, d) of the Roblox part, fed to R.Rig. Human fit values for comparison: Head 1.25/1.16/1.2, UpperTorso 1.14/1.0/1.16, UpperArm .94/1.0/.94, UpperLeg 1.0/.8/1.02.
SCALES = {"Head": (1.35, 1.15, 1.45), "UpperTorso": (2.4, 2.15, 2.2), "LowerTorso": (2.5, 2.55, 2.1), "UpperArm": (2.0, 2.9, 2.0), "LowerArm": (2.0, 3.1, 2.0), "Hand": (2.1, 2.4, 2.1),
          "UpperLeg": (1.8, 1.85, 1.9), "LowerLeg": (1.6, 1.45, 1.7), "Foot": (1.9, 1.7, 2.6)}
LEG_SHARE = (.29, .38)                # asserted: hip joint height / figure top
MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = 4500, 13000
SHEET_TRIANGLES = 6000                # design sheet: LOD0 4500 - 6000 triangles
STAND_POSE = {**X.BASE_POSE, "LeftUpperArm": (2, -3, 0), "RightUpperArm": (2, -3, 0)}

BASE = dict(leg="#4d4a58", leg_dk="#37343f", leg_hi="#615e6e", skin="#767b8b", skin_dk="#555b6b", skin_hi="#8b90a1", blotch="#6a7ca8", blotch_lt="#9da2b1", belly="#8c909f", wart="#666b79", nail="#2c2a30", socket="#15111a",
            ear_in="#c88a86", tusk="#efe3c0", tusk_dk="#b9a982", tooth="#e8dcb8", mane="#2e2118", mane_lt="#4b3626", beard="#1d1511", eye="#ffb320", eye_core="#fff1a8",
            leather="#6a4426", leather_dk="#40281a", hide="#8e5c2e", hide_dk="#5e3b1c", fur="#4e3320", steel="#767a84", steel_dk="#4b4e57", steel_hi="#a4a8b2", stud="#cfd0d4",
            brass="#b58a3c", bone="#eadfc0", cord="#3c2a1c")
TIERS = {"Common": dict(BASE)}        # "Gewoehnlich": the hero view of the sheet (grey-blue skin)
P = {}


def use_tier(name):
    P.clear()
    P.update(TIERS[name])


use_tier("Common")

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


def ring(c, rx, ry, z, w, h, col, m=12, n=4):
    t = np.radians(np.linspace(0, 360, m, endpoint=False))
    pts = np.stack([c[0] + rx * np.cos(t), c[1] + ry * np.sin(t), 0 * t + z], 1)
    return sweep(pts, w, h, (0, 0, 1), col, n, m, 2.2, True)


def stud(p, nrm, r, col):
    up = (0, 0, 1) if abs(unit(A(nrm, float))[2]) < .9 else (0, 1, 0)
    return ball(p, (r, r, r * .55), col, 6, 4, 2.0, T.frame(nrm, up))


def spot(p, nrm, rx, ry, col, th=.16):
    """Flat blotch lying on the skin: an ellipsoid squashed along the surface normal."""
    nrm = unit(A(nrm, float))
    up = (0, 0, 1) if abs(nrm[2]) < .9 else (0, 1, 0)
    return ball(p, (rx, ry, th), col, 7, 4, 2.2, T.frame(nrm, up))


def saw(u, n):
    return np.abs(((u * n) % 1.0) - .5) * 2


def tuft(b, d, ln, wd, c_base, c_tip, bend=(0, 0, 0), n=4):
    """One spike or clump: a tapered curved spike from b along d."""
    b, d = A(b, float), unit(A(d, float))
    bend = A(bend, float)
    nrm = np.cross(d, (0, 0, 1)) if abs(d[2]) < .9 else np.cross(d, (1, 0, 0))
    path = [b, b + d * ln * .5 + bend * .3, b + d * ln + bend]
    return sweep(path, lambda k: wd * (1 - .8 * k ** 1.3) + .02, lambda k: wd * .6 * (1 - .8 * k) + .02, nrm, lambda k: mix(c_base, c_tip, k), n, 3, 2.0)


def clump(c, d, ln, wd, col):
    """Big rounded faceted hair clump: an ellipsoid whose long axis (half length ln) runs along d (swept back or hanging down)."""
    d = unit(A(d, float))
    up = (0, 0, 1) if abs(d[2]) < .9 else (0, 1, 0)
    return ball(c, (wd, wd * .85, ln), col, 7, 5, 2.4, T.frame(d, up))


def tb(f):
    """Torso block (UpperTorso): hunched, the chest leans forward, broad shoulders, a hump behind."""
    w = f.w
    return Block([(w - .4, 0, -.05, 1.55, 1.05, .45), (w + .6, 0, -.25, 2.0, 1.2, .55), (w + 1.7, 0, -.5, 2.45, 1.35, .65), (w + 2.7, 0, -.65, 2.35, 1.2, .65), (w + 3.35, 0, -.55, 1.7, 1.0, .5)])


def pelvis(f):
    return Block([(f.hp - .3, 0, 0, 1.8, 1.1, .5), (f.hp + .7, 0, -.1, 2.0, 1.2, .55), (f.w + .4, 0, -.15, 1.7, 1.1, .5)])


# ---------------------------------------------------------------- body (muscle, fixed colours)
def body(kit, f, slot, opt):
    w, hp, kn, an, sh, el, wr, xa, xl = f.w, f.hp, f.kn, f.an, f.sh, f.el, f.wr, f.xa, f.xl
    SK, SD, SH = P["skin"], P["skin_dk"], P["skin_hi"]
    put = lambda part, comps: kit.put(slot, opt, part, "fixed", comps)  # noqa: E731
    t = tb(f)
    up = [t.solid(SK, w - .4, w + 3.35, 0, .08, m=5, top=.3)]
    for s in (-1, 1):
        up.append(blob((s * 1.05, -1.25, w + 2.2), (1.15, .75, .85), SH, 10, 7, 2.3))                    # pec
        up.append(blob((s * 1.0, -1.55, w + 1.45), (.95, .38, .30), SD, 8, 5, 2.2))                      # under-pec shadow
        up.append(blob((s * 1.75, -.15, w + 1.2), (.7, .95, 1.0), SK, 8, 6, 2.2))                        # side / obliques
        up.append(blob((s * 1.5, .6, w + 2.1), (1.0, .8, 1.15), SH, 9, 6, 2.2))                          # lats
        up.append(blob((s * 1.0, .45, w + 3.2), (1.15, .8, .6), SD, 8, 6, 2.2))                          # traps, lift the neck
    up.append(blob((0, .95, w + 2.9), (2.0, 1.25, 1.25), SK, 10, 7, 2.3))                                # hump on the back
    up.append(blob((0, -.55, w + 3.55), (1.1, .9, .55), SK, 8, 6, 2.2))                                  # neck base
    put("UpperTorso", up)
    lo = [pelvis(f).solid(SK, hp - .3, w + .4, 0, .08, m=3), blob((0, -.95, hp + 1.0), (1.65, .95, 1.0), P["belly"], 10, 7, 2.3), blob((0, .85, hp + .6), (1.5, .7, .9), SD, 8, 6, 2.2)]
    put("LowerTorso", lo)
    # arms (left; mirrored): thick, leaning slightly forward
    ua = Block([(el - .2, xa + .05, -.55, .80, .78, .36), (el + .8, xa + .10, -.40, .98, .96, .45), (sh - .4, xa, -.25, 1.05, 1.02, .48), (sh + .3, xa - .10, -.15, .90, .90, .38)])
    mid = (sh + el) / 2
    uarm = [ua.solid(SK, el - .2, sh + .3, 0, .08, m=4, top=.3),
            blob((xa + .1, -.1, sh - .35), (1.30, 1.20, 1.10), SH, 10, 7, 2.2),                          # deltoid cap
            blob((xa + .55, -.15, sh - 1.05), (.75, .85, .70), SK, 8, 6, 2.2),                           # outer head of the deltoid
            blob((xa + .05, -1.02, mid + .35), (.88, .70, 1.05), SK, 10, 7, 2.2),                        # biceps, a big belly
            blob((xa + .05, -.55, mid - .55), (.62, .45, .55), SD, 8, 5, 2.2),                           # biceps / brachialis valley
            blob((xa + .08, .50, mid + .25), (.82, .62, .98), SD, 9, 6, 2.2),                            # triceps
            blob((xa - .55, .25, mid + .1), (.5, .55, .85), SK, 8, 6, 2.2)]                              # triceps long head
    kit.lr(slot, opt, "UpperArm", "fixed", uarm)
    la = Block([(wr + .1, xa + .10, -.85, .90, .85, .35), (wr + 1.0, xa + .10, -.75, 1.20, 1.14, .42), (el - .4, xa + .05, -.55, 1.12, 1.08, .42), (el + .2, xa, -.50, 1.05, 1.00, .40)])
    larm = [la.solid(SK, wr + .1, el + .2, 0, .08, m=4, top=.3),
            blob((xa + .15, -1.05, el - .75), (.95, .72, 1.0), SH, 9, 6, 2.2),                            # forearm flexors, thick near the elbow
            blob((xa + .85, -.3, el - .85), (.58, .72, .88), SK, 8, 6, 2.2),                              # brachioradialis
            blob((xa - .55, -.2, el - .90), (.55, .65, .85), SD, 8, 6, 2.2)]
    kit.lr(slot, opt, "LowerArm", "fixed", larm)
    fx_ = [blob((xa + .10, -1.0, wr - .95), (1.12, 1.15, 1.02), SK, 10, 7, 2.5), blob((xa + .10, -.85, wr + .1), (.80, .78, .45), SD, 8, 5, 2.2)]
    for k in range(4):
        fx_.append(blob((xa + .66 - .42 * k, -1.78, wr - 1.42 + .04 * (k % 2)), (.30, .32, .36), SH, 6, 5, 2.3))   # knuckles
        fx_.append(blob((xa + .66 - .42 * k, -2.04, wr - 1.54), (.11, .08, .15), P["nail"], 5, 4, 2.2))           # claw nails
    fx_.append(blob((xa - .90, -1.35, wr - .65), (.32, .52, .36), SH, 7, 5, 2.2))                         # thumb
    kit.lr(slot, opt, "Hand", "fixed", fx_)
    # legs: short and thick
    ul = Block([(kn - .1, xl, -.10, .85, .90, .35), (kn + .8, xl, -.10, 1.10, 1.10, .45), (hp - .3, xl, -.05, 1.20, 1.20, .50), (hp + .3, xl, 0, 1.10, 1.15, .45)])
    mt = (hp + kn) / 2
    LG, LD, LH = P["leg"], P["leg_dk"], P["leg_hi"]
    uleg = [ul.solid(LG, kn - .1, hp + .3, 0, .08, m=4, top=.3), blob((xl + .05, -.85, mt + .1), (.85, .55, .85), LH, 9, 6, 2.2), blob((xl, .75, mt + .1), (.85, .55, .85), LD, 8, 6, 2.2)]
    kit.lr(slot, opt, "UpperLeg", "fixed", uleg)
    ll = Block([(an + .05, xl, -.10, .90, .95, .35), (kn - .7, xl, .05, 1.05, 1.10, .40), (kn + .1, xl, -.05, .95, 1.00, .40)])
    lleg = [ll.solid(LG, an + .05, kn + .1, 0, .08, m=3, top=.3), blob((xl, .6, kn - .55), (.75, .5, .65), LD, 8, 6, 2.2), blob((xl, -.78, kn - .35), (.5, .35, .7), LH, 7, 5, 2.2)]
    kit.lr(slot, opt, "LowerLeg", "fixed", lleg)
    fo = Block([(0, xl, -.55, 1.0, 1.45, .35), (.6, xl, -.45, .95, 1.30, .45)])
    foot = [fo.solid(LD, 0, .6, 0, .12, m=2, top=.2), blob((xl, -.15, .6), (.85, .95, .35), LG, 8, 5, 2.2)]
    for k in range(4):
        x = xl + .66 - .44 * k
        foot.append(blob((x, -1.78 + .05 * (k % 2), .32), (.28, .34, .27), LH, 6, 5, 2.2))                # toes
        foot.append(blob((x, -2.06 + .05 * (k % 2), .30), (.10, .08, .12), P["nail"], 5, 4, 2.2))
    kit.lr(slot, opt, "Foot", "fixed", foot)


# ---------------------------------------------------------------- head (small, forward and low between the shoulders)
HS = 1.34                             # head meshes are modelled at the old size and scaled by this about the pivot below, then sunk between the shoulders
HEAD_SHIFT = (0.0, .18, -.62)


def head_put(kit, f, slot, opt, comps):
    pv = np.array([0.0, -1.4, f.z0 + .3])
    for c in comps:
        c.v = pv + (c.v - pv) * HS + np.array(HEAD_SHIFT)
    kit.put(slot, opt, "Head", "fixed", comps)


def face(kit, f, slot, opt):
    z0 = f.z0
    SK, SD, SH = P["skin"], P["skin_dk"], P["skin_hi"]
    out = [blob((0, -1.35, z0 + .55), (1.05, 1.02, .78), SK, 11, 8, 2.2),                                 # cranium
           blob((0, -2.05, z0 + .25), (.82, .70, .52), SH, 9, 6, 2.3),                                    # mid face
           blob((0, -2.20, z0 - .22), (.95, .82, .45), SK, 10, 7, 2.3),                                   # heavy lower jaw (underbite)
           blob((0, -2.35, z0 - .52), (.55, .45, .28), SD, 8, 5, 2.2),                                    # chin
           blob((0, -2.72, z0 + .33), (.36, .34, .40), SH, 8, 6, 2.3),                                    # broad nose
           blob((0, -2.80, z0 + .10), (.50, .20, .20), SD, 7, 5, 2.3),                                    # nose tip / nostril pad
           blob((0, -2.62, z0 - .08), (.62, .26, .09), P["socket"], 8, 4, 2.2)]                           # mouth
    for s in (-1, 1):
        out.append(blob((s * .30, -2.52, z0 + .84), (.40, .32, .20), SD, 8, 6, 2.2))                      # heavy brow ridge, inner end low (angry)
        out.append(blob((s * .78, -2.38, z0 + 1.02), (.42, .32, .20), SD, 8, 6, 2.2))                     # brow ridge, outer end high
        out.append(blob((s * .92, -1.98, z0 + .12), (.40, .55, .42), SK, 8, 6, 2.2))                      # cheek
        out.append(blob((s * .55, -2.55, z0 + .62), (.34, .14, .16), P["socket"], 7, 5, 2.2))             # eye socket
        out.append(blob((s * .18, -2.88, z0 + .08), (.09, .07, .06), P["socket"], 5, 4, 2.2))             # nostril
        out.append(blob((s * 1.08, -1.40, z0 + .40), (.18, .38, .30), SD, 6, 5, 2.2))                     # ear root
        ear = sweep([(s * 1.05, -1.35, z0 + .55), (s * 1.75, -1.20, z0 + .85), (s * 2.55, -1.05, z0 + 1.35)], lambda k: .48 * (1 - .8 * k) + .03, lambda k: .16 * (1 - .6 * k) + .03, (0, -1, 0), SK, 5, 5, 2.0)
        inner = sweep([(s * 1.20, -1.42, z0 + .58), (s * 1.78, -1.30, z0 + .86), (s * 2.35, -1.18, z0 + 1.22)], lambda k: .24 * (1 - .8 * k) + .02, lambda k: .10, (0, -1, 0), P["ear_in"], 5, 5, 2.0)
        out += [ear, inner]
    for x in np.linspace(-.40, .40, 5):                                                                    # lower teeth
        out.append(blob((x, -2.62 + .5 * x * x, z0 - .02), (.07, .06, .10), P["tooth"], 5, 4, 2.2))
    head_put(kit, f, slot, opt, out)


def tusks(kit, f, slot, opt):
    """Short thick lower tusks: they grow from the lower jaw at both sides of the mouth and curve up by about half a stud."""
    z0 = f.z0
    out = []
    for s in (-1, 1):
        path = [(s * .60, -2.62, z0 - .22), (s * .68, -2.78, z0 - .02), (s * .66, -2.80, z0 + .30)]
        out.append(sweep(path, lambda k: .25 * (1 - .8 * k ** 1.2) + .03, lambda k: .22 * (1 - .8 * k ** 1.2) + .03, (0, -1, 0), lambda k: mix(P["tusk_dk"], P["tusk"], np.clip(k * 3, 0, 1)), 6, 6, 2.0, ends=.06))
    head_put(kit, f, slot, opt, out)


def eyes(kit, f, slot, opt):
    z0 = f.z0
    out = []
    for s in (-1, 1):
        out.append(blob((s * .55, -2.66, z0 + .62), (.27, .09, .14), P["eye"], 8, 6, 2.2))
        out.append(blob((s * .50, -2.74, z0 + .62), (.11, .04, .07), P["eye_core"], 6, 4, 2.2))
    head_put(kit, f, slot, opt, out)


# ---------------------------------------------------------------- hair (dark shaggy mane, beard)
def mane(kit, f, slot, opt):
    """Shaggy dark mane of big rounded faceted clumps: swept back over the crown (the face stays free), clumps behind the ears and overlapping rows hanging down the back to the hips."""
    z0, w = f.z0, f.w
    rng = np.random.default_rng(5)
    c1, c2 = P["mane"], P["mane_lt"]
    pick = lambda: c2 if rng.random() < .35 else c1  # noqa: E731
    hd = [blob((0, -1.1, z0 + 1.0), (1.0, .95, .5), c1, 9, 6, 2.2)]                      # low base on the crown
    for i, x in enumerate((-.75, -.25, .25, .75)):                                       # front row over the brow, swept back
        hd.append(clump((x, -.95, z0 + 1.1 + .05 * (i % 2)), (x * .3, 1, -.35), .85, .5, pick()))
    for x in (-.5, 0, .5):                                                               # second row, longer, a little higher
        hd.append(clump((x, -.35, z0 + 1.15), (x * .3, 1, -.4), 1.1, .6, pick()))
    for i, x in enumerate((-.55, 0, .55)):                                               # rounded crest rising up and back from the crown (tousled, no spikes)
        hd.append(clump((x, -.55 + .1 * (i % 2), z0 + 1.55 + .12 * (i == 1)), (x * .3, .7, 1), 1.0, .6, pick()))
    for s in (-1, 1):
        for i in range(2):                                                               # side clumps behind the ears
            hd.append(clump((s * (.95 + .1 * i), -.75 + .55 * i, z0 + .7 - .3 * i), (s * .35, 1, -.7), .95, .5, pick()))
    head_put(kit, f, slot, opt, hd)
    ut = []
    rows = ((w + 3.7, 1.6, (-1.2, 0, 1.2), 1.0), (w + 3.0, 2.2, (-1.6, -.55, .55, 1.6), 1.15), (w + 2.2, 2.4, (-1.8, -.9, 0, .9, 1.8), 1.3), (w + 1.5, 2.2, (-1.5, -.5, .5, 1.5), 1.2), (w + .85, 1.9, (-.9, 0, .9), 1.0))
    for r, (z, y, xs, ln) in enumerate(rows):                # rows from the neck down to the lower back, upper rows overlap the lower ones
        for x in xs:
            ut.append(clump((x + .15 * (r % 2), y + .05 * r, z - ln * .45), (x * .06, .2, -1), ln * (.9 + .2 * rng.random()), .78 - .03 * r, pick()))
    kit.put(slot, opt, "UpperTorso", "fixed", ut)


def beard(kit, f, slot, opt):
    """Dark beard around the jaw with one short thick braid hanging from the chin (braided link by link, tied with a leather cord); short so the tooth necklace stays visible."""
    z0 = f.z0
    out = []
    for i in range(5):                                       # jaw beard, short and kept low so the mouth and tusks stay visible
        a = math.radians(-60 + 30 * i)
        x, y = 1.0 * math.sin(a) * .8, -2.1 - .35 * math.cos(a)
        out.append(blob((x, y, z0 - .62 - .05 * abs(i - 2)), (.30, .24, .34), P["beard"], 6, 5, 2.2))
    for k in range(4):                                       # braid: stacked links, slight S shape, tapering
        z = z0 - .85 - .36 * k
        out.append(blob((.10 * math.sin(k * 1.6), -2.40 - .05 * k, z), (.36 - .025 * k, .26, .24), P["beard"] if k % 2 else P["mane"], 7, 5, 2.2))
    out.append(blob((0, -2.44, z0 - 2.35), (.26, .2, .16), P["leather"], 6, 4, 2.2))
    out.append(tuft((0, -2.44, z0 - 2.45), (0, -.05, -1), .4, .2, P["beard"], P["beard"]))
    head_put(kit, f, slot, opt, out)


# ---------------------------------------------------------------- blotches and warts (rock-like patches on the skin)
def blotches(kit, f, slot, opt):
    w, hp, kn, an, sh, el, wr, xa, xl, z0 = f.w, f.hp, f.kn, f.an, f.sh, f.el, f.wr, f.xa, f.xl, f.z0
    t = tb(f)
    B, BL, W = P["blotch"], P["blotch_lt"], P["wart"]
    ut = []
    for x, z, rx, ry, col in ((-1.7, w + 2.4, .62, .48, B), (1.9, w + 2.0, .55, .42, B), (-.6, w + 1.0, .50, .38, BL), (.9, w + 2.6, .5, .36, B), (2.1, w + 1.2, .45, .4, BL)):
        y = float(t.y(x, z)) + .04
        ut.append(spot((x, y, z), (x * .25, -1, .15), rx, ry, col))
    ut += [spot((-1.9, .6, w + 2.0), (-.4, 1, .1), .6, .5, B), spot((1.5, 1.45, w + 2.3), (.3, 1, .2), .7, .5, BL), spot((0, 2.05, w + 2.9), (0, 1, .35), .8, .55, B)]
    ut += [blob((-2.15, -.5, w + 3.15), (.14, .14, .12), W, 5, 4, 2.2), blob((1.4, -1.45, w + 2.9), (.12, .12, .1), W, 5, 4, 2.2)]
    kit.put(slot, opt, "UpperTorso", "fixed", ut)
    lo = [spot((-.9, -1.62, hp + 1.5), (-.2, -1, 0), .55, .45, B), spot((1.1, -1.5, hp + .9), (.3, -1, 0), .5, .4, BL)]
    kit.put(slot, opt, "LowerTorso", "fixed", lo)
    ua = [spot((xa + 1.1, -.2, sh - .5), (1, 0, .2), .5, .55, B), spot((xa + .9, .35, sh - 1.7), (.8, .6, 0), .5, .45, BL), spot((xa + .1, -1.66, sh - 1.2), (0, -1, .1), .45, .4, B), blob((xa + .55, -.8, sh - .15), (.13, .13, .11), W, 5, 4, 2.2)]
    kit.lr(slot, opt, "UpperArm", "fixed", ua)
    la = [spot((xa + 1.12, -.5, el - .9), (1, -.2, 0), .5, .45, B), spot((xa + .1, -1.8, el - 1.1), (0, -1, 0), .4, .36, BL)]
    kit.lr(slot, opt, "LowerArm", "fixed", la)
    ul = [spot((xl + 1.0, -.1, hp - 1.0), (1, 0, 0), .55, .55, B), spot((xl + .1, -1.4, hp - .6), (0, -1, .1), .55, .45, BL), spot((xl - .9, -.4, (hp + kn) / 2), (-1, 0, 0), .45, .5, B)]
    kit.lr(slot, opt, "UpperLeg", "fixed", ul)
    ll = [spot((xl + .95, -.05, kn - .7), (1, 0, 0), .45, .45, B), spot((xl + .1, -1.1, kn - .5), (0, -1, 0), .4, .38, BL)]
    kit.lr(slot, opt, "LowerLeg", "fixed", ll)
    ut += [spot((-2.0, -.1, w + 1.2), (-1, -.1, .1), .55, .5, B), spot((2.05, .2, w + 2.7), (1, .1, .1), .55, .5, BL), spot((-1.1, 1.9, w + 1.7), (-.2, 1, .1), .7, .5, BL), spot((1.4, 1.75, w + 1.2), (.3, 1, .1), .6, .45, B),
           spot((-.2, -1.7, w + 2.9), (0, -1, .3), .45, .38, B), spot((-1.8, 1.2, w + 2.8), (-.5, .8, .5), .5, .4, B)]
    kit.put(slot, opt, "UpperTorso", "fixed", ut[-6:])
    hd = [blob((.35, -2.78, z0 + .62), (.11, .1, .1), W, 5, 4, 2.2), blob((-.82, -2.08, z0 + .36), (.1, .1, .09), W, 5, 4, 2.2), blob((.55, -1.0, z0 + 1.18), (.13, .12, .1), W, 5, 4, 2.2),
          spot((-.45, -1.55, z0 + 1.15), (-.2, -.4, 1), .38, .3, B, .1), spot((.5, -.85, z0 + 1.1), (.2, 0, 1), .35, .28, B, .1)]
    head_put(kit, f, slot, opt, hd)


# ---------------------------------------------------------------- gear
def necklace(kit, f, slot, opt):
    """Cord of tusks and fangs hanging over the chest."""
    w, t = f.w, tb(f)
    yy = lambda x, z: min(t.y(x, z) - .3, -2.2)  # noqa: E731  in front of the pecs
    pts = [(-1.7, yy(-1.7, w + 2.5), w + 2.5), (-.9, yy(-.9, w + 1.8), w + 1.8), (0, yy(0, w + 1.5), w + 1.5), (.9, yy(.9, w + 1.8), w + 1.8), (1.7, yy(1.7, w + 2.5), w + 2.5)]
    out = [sweep(pts, .12, .09, (0, -1, 0), P["cord"], 4, 14, 2.0)]
    for i, x in enumerate((-1.5, -1.15, -.75, 0, .75, 1.15, 1.5)):
        zc = w + 1.5 + 1.0 * (abs(x) / 1.7) ** 1.3
        ln = (.95, 1.1, 1.2, 1.4, 1.2, 1.1, .95)[i]
        out.append(tuft((x, yy(x, zc) - .08, zc - .02), (x * .12, -.2, -1), ln, .27, P["bone"], P["tusk_dk"], n=5))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def bandolier(kit, f, slot, opt):
    """Leather strap from the right shoulder across the chest to the left hip (and across the back) with a brass buckle."""
    w, t = f.w, tb(f)
    fr = [(-1.8, t.y(-1.8, w + 3.0) - .14, w + 3.05), (-.9, t.y(-.9, w + 2.1) - .22, w + 2.1), (.0, t.y(0, w + 1.2) - .26, w + 1.2), (.9, t.y(.9, w + .35) - .20, w + .35), (1.6, t.y(1.6, w - .1) - .1, w - .1)]
    out = [sweep(fr, .34, .08, (0, -1, 0), P["leather"], 4, 10, 2.0, ridge=.15)]
    bk = (-.45, t.y(-.45, w + 1.65) - .36, w + 1.65)
    out.append(ball(bk, (.30, .08, .30), P["brass"], 8, 5, 2.6))
    out.append(ball((bk[0], bk[1] - .06, bk[2]), (.17, .05, .17), P["leather_dk"], 6, 4, 2.4))
    bk2 = [(-1.8, t.y(-1.8, w + 3.0) + .0 + 2.35, w + 3.0), (-1.2, 1.95, w + 2.2), (.0, 2.1, w + 1.4), (1.3, 1.75, w + .6), (1.9, .9, w + .2)]
    out.append(sweep(bk2, .34, .08, (0, 1, 0), P["leather"], 4, 8, 2.0))
    kit.put(slot, opt, "UpperTorso", "fixed", flat(out[1:2]) + out[:1] + out[2:])


def spiked_shoulder(kit, f, slot, opt):
    """Studded leather shoulder cap with steel spikes on the troll's right shoulder (the viewer's left)."""
    xa, sh = f.xa, f.sh
    cx = -(xa + .25)
    out = [ball((cx, -.05, sh - .1), (1.25, 1.15, .75), P["leather"], 9, 6, 2.3), ring((cx, -.05), 1.25, 1.15, sh - .3, .12, .12, P["leather_dk"], 10, 3)]
    for a, ln in ((math.radians(-25), 1.15), (math.radians(35), .95), (math.radians(-80), .8)):
        b = (cx - .78 * math.cos(a) * 1.0, -.05 + .8 * math.sin(a), sh + .35)
        out.append(tuft(b, (-math.cos(a) * .7, math.sin(a) * .7, 1), ln, .24, P["steel"], P["steel_hi"], n=5))
    out += [stud((cx - 1.1 * math.cos(a), -.05 + 1.0 * math.sin(a), sh - .35), (-math.cos(a), math.sin(a), .2), .13, P["stud"]) for a in np.radians((-70, -35, 0, 35, 70))]
    kit.put(slot, opt, "RightUpperArm", "fixed", flat(out[:1]) + out[1:])


def bracers(kit, f, slot, opt):
    """Leather wrist bands on both arms; the right arm (viewer's left) carries a heavy steel-plated bracer with spikes."""
    xa, wr, el = f.xa, f.wr, f.el
    z0, z1 = wr + .25, wr + 1.55
    v = Block([(z0, xa + .10, -.85, 1.0, .96, .30), (z1, xa + .10, -.78, 1.15, 1.10, .34)])
    band = v.solid(P["leather"], z0, z1, .09, .05, m=2, top=.05)
    ring2 = ring((xa + .10, -.80), 1.2, 1.15, wr + 1.05, .08, .10, P["leather_dk"], 10, 3)
    left = [band, ring2] + [stud((xa + .10 + 1.15 * math.cos(a), -.8 + 1.1 * math.sin(a), wr + .8), (math.cos(a), math.sin(a), 0), .09, P["brass"]) for a in np.radians((-130, -90, -50))]
    kit.put(slot, opt, "LeftLowerArm", "fixed", left)
    z2 = wr + 2.15
    big = Block([(z0, xa + .10, -.85, 1.0, .96, .30), (z2, xa + .08, -.70, 1.20, 1.15, .36)])
    right = [big.solid(P["leather"], z0, z2, .10, .05, m=3, top=.05), big.solid(P["steel_dk"], z0 + .55, z2 - .2, .22, .06, m=2, top=.05)]
    right += [ring((xa + .10, -.80), 1.28, 1.22, z0 + .3, .09, .10, P["leather_dk"], 10, 3)]
    right += [tuft((xa + .1 + 1.2 * math.cos(a), -.78 + 1.15 * math.sin(a), z0 + .95 + .55 * k), (math.cos(a), math.sin(a), .25), .75, .2, P["steel"], P["steel_hi"], n=5)
              for k, a in enumerate(np.radians((-20, 0, 20)))]
    right += [stud((xa + .1 + 1.38 * math.cos(a), -.78 + 1.3 * math.sin(a), z0 + 1.0 + .0 * k), (math.cos(a), math.sin(a), 0), .1, P["stud"]) for k, a in enumerate(np.radians((-50, -75)))]
    kit.put(slot, opt, "RightLowerArm", "fixed", mirror(flat(right[1:2]) + right[:1] + right[2:]))


def skull_belt(kit, f, slot, opt):
    w, hp = f.w, f.hp
    pv = pelvis(f)
    bz = w - .45
    out = [pv.solid(P["leather"], bz - .3, bz + .3, .12, .06, m=2, top=.06)]
    sx, sy, sz = 0, -2.3, bz + .1                                                              # in front of the loincloth panel (its front is at y about -1.95)
    out.append(ball((sx, sy + .25, sz), (.78, .12, .78), P["leather_dk"], 8, 5, 2.4))          # leather plate behind the skull
    out.append(ball((sx, sy, sz + .05), (.62, .46, .56), P["bone"], 8, 6, 2.2))                # cranium
    out.append(ball((sx, sy - .12, sz - .50), (.42, .32, .26), P["bone"], 7, 5, 2.2))          # jaw
    out += [ball((s * .24, sy - .36, sz + .1), (.17, .08, .17), P["socket"], 6, 4, 2.2) for s in (-1, 1)]
    out.append(ball((0, sy - .44, sz - .22), (.08, .05, .11), P["socket"], 5, 4, 2.2))         # nose hole
    out.append(ball((0, sy - .38, sz - .52), (.26, .06, .07), P["socket"], 5, 4, 2.2))         # teeth gap
    kit.put(slot, opt, "LowerTorso", "fixed", flat(out[:1]) + out[1:])


def loincloth(kit, f, slot, opt):
    """Hide loincloth: ragged front panel with a fur hem, a longer back flap."""
    w, hp, kn = f.w, f.hp, f.kn
    zt, zb = w - .55, kn - .2
    L = zt - zb
    rng = np.random.default_rng(3)

    def front(u, v):
        x = (2 * u - 1) * (1.55 - .25 * v)
        z = zt - (L - .14 * np.abs(2 * u - 1) - .65 * saw(u, 5) * (.5 + .5 * np.sin(u * 11 + 1)) - .1 * np.sin(u * 29)) * v
        return np.stack([x, -(1.95 - .4 * v) + 0 * x, z], -1)
    out = [sheet(front, .10, P["hide"], (0, -1, 0), .05, 6, 4, -.08)]
    out.append(sheet(lambda u, v: np.stack([(2 * u - 1) * (1.65 - .15 * v), (1.75 - .1 * v) + 0 * u, zt - (L * .92 - .7 * saw(u, 4)) * v], -1), .10, P["hide_dk"], (0, 1, 0), .05, 5, 4, -.08))
    for i in range(6):                                                  # fur tufts along the front hem
        x = -1.2 + .48 * i
        out.append(tuft((x, -1.7 + .1 * abs(i - 2.5), zb + .5), (x * .1, -.3, -1), .8 + .2 * rng.random(), .26, P["fur"], P["hide_dk"]))
    kit.put(slot, opt, "LowerTorso", "fixed", out)


# Part id -> (builder, option name). Mesh slot = part slot.
BUILDERS = {
    "body.troll_hunched": (body, "troll_hunched"), "face.troll_brute": (face, "troll_brute"), "tusks.troll_ivory": (tusks, "troll_ivory"), "eyes.troll_glow": (eyes, "troll_glow"),
    "hair.troll_mane": (mane, "troll_mane"), "beard.troll_goatee": (beard, "troll_goatee"), "spots.troll_blotches": (blotches, "troll_blotches"),
    "necklace.troll_fangs": (necklace, "troll_fangs"), "torso.troll_bandolier": (bandolier, "troll_bandolier"), "shoulders.troll_spiked": (spiked_shoulder, "troll_spiked"),
    "bracers.troll_wrist": (bracers, "troll_wrist"), "belt.troll_skull": (skull_belt, "troll_skull"), "accessory.troll_loincloth": (loincloth, "troll_loincloth"),
}
PART_NOTES = {
    "body.troll_hunched": "Hunched muscular grey-blue body, rigid per R15 part: chest leaning forward with pecs, lats, traps and a hump on the back, round belly, thick long arms with big fists (knuckles, claw nails, thumb), short thick legs and broad bare feet with four toes and nails (legs and feet in darker grey-brown); sculpted arms with deltoid, biceps and triceps masses and tapered forearms.",
    "face.troll_brute": "Forward head (a little bigger than before): cranium, angry heavy brow ridges (inner ends low), broad nose, underbite jaw with lower teeth, cheeks, large pointed ears with pink inner side.",
    "tusks.troll_ivory": "Two short, thick ivory tusks growing up from the lower jaw at both sides of the mouth.", "eyes.troll_glow": "Amber eye glow (own part). Neon material is a later import step.",
    "hair.troll_mane": "Dark brown shaggy mane of big rounded faceted clumps: swept back over the crown, clumps behind the ears, and five rows of overlapping clumps hanging down the back from the neck to the hips.", "beard.troll_goatee": "Dark jaw beard with one short thick braid hanging from the chin, tied with a leather cord.",
    "spots.troll_blotches": "Darker and lighter blue rock-like blotches on chest, belly, shoulders, arms, legs and head, plus a few warts.", "necklace.troll_fangs": "Cord with seven large fangs hanging low over the chest.",
    "torso.troll_bandolier": "Leather bandolier across chest and back with a brass buckle.", "shoulders.troll_spiked": "Studded leather shoulder cap with steel spikes on the right shoulder (viewer's left).",
    "bracers.troll_wrist": "Leather wrist bands on both arms; the right arm has a heavy steel-plated spiked bracer.", "belt.troll_skull": "Wide leather belt with a large skull buckle in front of the loincloth.",
    "accessory.troll_loincloth": "Long hide loincloth down to the knees with a ragged hem, fur tufts and a longer back flap.",
}
SLOT_ORDER = ["body", "face", "tusks", "eyes", "hair", "beard", "spots", "necklace", "torso", "shoulders", "bracers", "belt", "accessory"]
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
    kit = build_kit(R.Frame(rig), picked)      # built in final studs on the final rig: base = rig, so the bake places nothing
    meshes = X.bake_kit(kit, rig, rig)
    rig.picked = picked
    EC.check_part_meshes(preset, parts, picked, meshes)
    return rig, meshes, preset


def figure_top(meshes):
    return float(EC.figure_extent(D, meshes)[1][2])


def hip_height(rig):
    return float(rig.pivot["LeftUpperLeg"].z)


def check(rig, meshes, preset):
    EC.check(D, meshes, preset, MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES)
    assert 9.2 <= EC.head_top(rig) <= 9.9, f"head top {EC.head_top(rig)}"
    top = figure_top(meshes)
    assert 10.5 <= top <= 11.5, f"figure top {top}"
    share = hip_height(rig) / top
    assert LEG_SHARE[0] <= share <= LEG_SHARE[1], f"hip joint share {share}"
    lo, hi = EC.figure_extent(D, meshes)
    assert 8.0 <= hi[0] - lo[0] <= 10.5, f"width {hi[0] - lo[0]}"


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
    evidence = "Built in Blender and reviewed on front, left, right, back and three-quarter renders against the design sheet by the build agent on 2026-12-28 (not by the owner); part of the default Common preset whose meshes are in the .blend. Not exported, not uploaded, not imported into Studio."
    picks = {part_slot(pid): pid for pid in BUILDERS}
    parts = []
    for pid, (fn, opt) in BUILDERS.items():
        st = {"blender": {"state": "done", "blend": BLEND_REL, "evidence": evidence}, "uploaded": {"state": "none"}, "usable": {"state": "none"}}
        parts.append({"id": pid, "slot": part_slot(pid), "fits": ["troll"],
                      "fitting": {"troll": "Own proportions: R15 rig R.Rig(SCALES) of the generator (hunched, very broad chest, long thick arms, short thick legs, small forward head, mane tips about 11 studs), built in final studs, no post-scaling; mesh origins at the R15 part centres; see assets/specs/enemy-cave-troll-v1.json."},
                      "sheet": "enemy-hoehlentroll-a", "note": PART_NOTES[pid], "owner": "enemies", "meshes": names[pid], "states": st})
    head = {"generatedBy": "tools/gen/characters/enemy_cave_troll.py --write-data (tables PART_NOTES / BUILDERS there)", "kit": "robelior-enemies", "maxTriangles": MAX_TOTAL_TRIANGLES, "owners": ["enemies"],
            "ownerSessions": {"enemies": "enemy session (tools/gen/characters/enemy_cave_troll.py, preset file assets/characters/robelior-cave-troll.presets.json)"},
            "states": {"blender": ["none", "in-progress", "done"], "uploaded": ["none", "done"], "usable": ["none", "done"]}}
    (REPO / PARTS_REL).write_text(json.dumps({**head, "parts": parts}, indent=1) + "\n", encoding="utf-8", newline="\n")
    pres = [{"id": DEFAULT_PRESET, "race": "troll", "role": "brute", "tier": "Common", "maxTriangles": MAX_TOTAL_TRIANGLES, "picks": picks}]
    ph = {"generatedBy": "tools/gen/characters/enemy_cave_troll.py --write-data; presets of assets/characters/robelior-cave-troll.parts.json", "kit": "robelior-enemies",
          "tiers": "names follow the item rarities (src/shared/Eldoria/UiTheme.luau); the palette per tier is data in the generator (TIERS). Only Common 'Gewoehnlich' (the sheet's hero view, grey-blue skin) is built; Uncommon, Rare, Epic and Legendary of the sheet are not."}
    (REPO / PRESETS_REL).write_text(json.dumps({**ph, "presets": pres}, indent=1) + "\n", encoding="utf-8", newline="\n")


def write_spec(rig, meshes, preset, summaries, path):
    rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]  # noqa: E731
    lo, hi = EC.figure_extent(D, meshes)
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    top = figure_top(meshes)
    spec = {
        "id": ID, "category": "character-body",
        "description": "Enemy Cave troll (monster), default Common tier 'Gewoehnlich' (the hero view of the owner's design sheet 'Hoehlentroll (klein)'): heavy hunched brute, mane top about 11 studs (head top about 9.6, about twice a player), "
                       "very broad chest with a hump on the back, round belly, long thick arms with big fists, short thick legs and bare feet, head pushed forward between the shoulders with angry heavy brow, underbite, two short thick ivory tusks, pointed ears, "
                       "glowing amber eyes, shaggy dark mane of big rounded clumps swept back and hanging down the back, short braided beard, blue rock-like blotches and warts, darker legs and feet, sculpted arms, tooth necklace, leather bandolier, studded spiked shoulder cap, wrist bands with a spiked steel bracer on the right arm, skull belt with a large skull in front and long hide loincloth with a back flap. "
                       "13 parts, rigid R15 meshes; hands empty. Toy / low-poly style of the Robelior figures. Static: no rig, no animation yet.",
        "status": "built in Blender, rendered and compared with the design sheet; not exported, not uploaded, not imported into Studio, not walk-tested, no rig, no animation",
        "source": BLEND_REL, "generator": "tools/gen/characters/enemy_cave_troll.py (shared helpers: tools/gen/characters/enemy_common.py)",
        "provenance": "procedural, own work: generated by the script above on top of the pinned generator of commit " + EC.DEPS_COMMIT + "; the owner's design sheet was looked at for proportions, colours and gear only. Nothing was traced, projected or copied from it, and the sheet is not part of the repository.",
        "license": "project licence (see LICENSE); no third-party content",
        "base": {"status": "PROVISIONAL", "sourceCommit": EC.DEPS_COMMIT, "sourceBranch": "feat/robelior-characters", "blobHashes": dict(sorted(EC.EXPECTED_BLOBS.items())),
                 "reused": ["R15 rig and frame (robelior_human.Rig fed with the own SCALES table, Frame, Kit)", "bake_kit, dress (export_robelior_kit)", "toy helpers (toy_lib)"],
                 "newlyBuilt": ["all body, head and gear meshes of this model"]},
        "tierPalette": {"tier": preset["tier"], "tiers": {k: v for k, v in TIERS.items()}},
        "partsFile": PARTS_REL, "presetsFile": PRESETS_REL, "preset": preset["id"], "presets": summaries,
        "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
        "units": {"blender": "metre", "studM": X.STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y",
        "meshOrigin": "R15 part centre (rest pose) of the part the mesh belongs to; the objects sit under ROOT at the part centres",
        "colouring": "per-corner vertex colours (sRGB numbers, attribute EldoriaBake; 'Color' holds the linear render colour); all meshes are kind fixed (colour kept), soft occlusion baked in",
        "heightStuds": round(EC.head_top(rig), 3), "humanHeightStuds": HUMAN_HEIGHT, "topStuds": round(top, 3), "figureHeightStuds": round(float(hi[2]), 3),
        "heightRatio": {"headTop": round(EC.head_top(rig) / HUMAN_HEIGHT, 3), "headTopExact": EC.head_top(rig), "scaleFactor": 1.0, "topTarget": TOP_TARGET, "hipJointStuds": round(hip_height(rig), 3),
                        "legShare": round(hip_height(rig) / top, 3), "legShareRequired": list(LEG_SHARE), "scales": {k: list(v) for k, v in SCALES.items()},
                        "note": "own proportions: the SCALES table is fed to R.Rig, every mesh is built in final studs (no post-scaling). The design sheet gives 2.2 m = 11 studs for the whole figure and a width of about 9 and a depth of about 7 studs; the Head part top is lower, topStuds is the top of the mane. "
                                "The hunch is in the mesh shapes (chest and head forward), the rig is upright. humanHeightStuds is the old player-human reference only."},
        "sheetProportions": {"source": "design sheet 'Proportionen & Masse'", "totalHeight": 11.0, "width": 9.0, "depth": 7.0, "playerHeight": 9.0},
        "restExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]], "figureExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]],
        "triangleBudget": {"maxPerMesh": MAX_MESH_TRIANGLES, "maxTotal": MAX_TOTAL_TRIANGLES, "sheetTarget": SHEET_TRIANGLES,
                           "deviation": f"the design sheet asks for LOD0 4500 - {SHEET_TRIANGLES} triangles (LOD1 2000-3000, LOD2 800-1200); the cap here is {MAX_TOTAL_TRIANGLES} by the generator; this build has {sum(tri.values())} in the default Common preset; the per-mesh cap of {MAX_MESH_TRIANGLES} is respected; LOD is a later slice"},
        "maxTrianglesPerMesh": MAX_MESH_TRIANGLES, "maxTriangles": MAX_TOTAL_TRIANGLES, "triangles": sum(tri.values()), "meshCount": len(meshes),
        "partScales": {p: [round(x, 6) for x in rig.s[p]] for p in D.PARTS},
        "jointPivotsStuds": {p: rob(v) for p, v in rig.pivot.items()}, "partCentresStuds": {p: rob(v) for p, v in rig.centre.items()},
        "r15Parts": list(D.PARTS),
        "weapons": [], "weaponNote": "hands stay empty; the sheet shows no weapon for the troll (it fights with its fists); a club or hammer from the weapon set of another sheet would be a later slice; no shield",
        "validation": "assets prepare was NOT run; replaced by the generator asserts (R15 parts, feet at z = 0, head top 9.2-9.9, figure top 10.5-11.5, width 8-10.5, hip joint 29-38 % of the figure top, triangle caps, mesh name length, no absolute paths in the .blend) and tests/enemy-cave-troll.test.mjs; nonManifoldEdges are measured per mesh",
        "collision": "none defined (visual parts only); for gameplay use a capsule or box collider as the sheet says",
        "meshes": [{"name": n, "r15Part": m["key"][2], "slot": m["key"][0], "option": m["key"][1], "kind": m["key"][3], "triangles": tri[n],
                    "sizeStuds": X.part_info(rig, m, n)["size"], "nonManifoldEdges": EC.non_manifold_edges(D, m)} for n, m in sorted(meshes.items())],
    }
    Path(path).write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- main
SHEET_VIEWS = [(450, 630, 125, 340), (650, 775, 125, 340), (775, 960, 125, 340), (965, 1085, 125, 340)]   # front, left, back, right of the sheet (1536 px wide)
SHEET_HERO = (0, 385, 0, 390)


def main():
    ap = argparse.ArgumentParser(prog="enemy_cave_troll.py")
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
    lo, hi = EC.figure_extent(D, meshes)
    print(f"ENEMY CAVE TROLL {preset['id']}: {len(meshes)} meshes, {tri} triangles; head top {EC.head_top(rig):.3f}, figure top {hi[2]:.3f}, width {hi[0] - lo[0]:.2f}, depth {hi[1] - lo[1]:.2f}")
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
