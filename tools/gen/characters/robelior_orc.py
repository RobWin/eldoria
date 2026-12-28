"""Robelior orc man, visual DRAFT (design sheet 16): modular slot meshes on the Robelior human builders.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/robelior_orc.py -- [--render DIR] [--views all|front,side,...] [--res N] [--samples N] [--sheet SHEET16.webp] [--stats] [--posecheck]

Writes NOTHING into the repository: only pictures (and the comparison image ork-vergleich.png, koepfe.png) into --render. It reuses the builders of
robelior_human.py (body, skull, carve, hair wig, beard shell, pauldron) and export_robelior_kit.py (bake_kit, dress, shot_figure; its main,
save_blend and write_spec are never called). Orc part scales: the single in-process
ORC_SCALES table below (proposed fit change, printed as multiples of the human; the json is not edited). Clothes, fists and fur are modelled in studs on the finished
orc rig and mapped back to the base rig (world()), so bake_kit puts them exactly where they were modelled; head, hair and beards stay in base coordinates.
Mesh names: <slot>__<option>__<Part>__<skin|hair|fixed>. Skin is modelled in the neutral human tint and rendered with the orc green
(ORC_SKIN); hair palettes are registered in-process in R.HAIRS (nothing is written back). Own procedural work, deterministic.
The sheet shows the steel pauldron on the viewer's left (= the character's RIGHT arm); PAULDRON_SIDE flips it.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_robelior_kit as X  # noqa: E402  (importing is side-effect free; its main is never run)
import lowpoly_build as lb  # noqa: E402
import robelior_head as HD  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_human as H  # noqa: E402
import toy_lib as T  # noqa: E402
from toy_lib import A, Block, ball, box, mirror, mix, plate, sheet, step, sweep, unit  # noqa: E402

ORC_SKIN = (139, 163, 62)                      # #8BA33E
SKIN = R.SKIN                                  # skin meshes are modelled in the neutral tint, MeshPart.Color multiplies the green back
SKIN_DEEP = "#b2704e"                          # carved scar / shade, in neutral-tint space
DARKBROW = "#14100e"
CREAM, CREAMS = "#EDE3CC", ["#d8c7a0", "#c9b68c", "#e6d8b8", "#b9a478"]
STEEL_O, STEEL_O2, SILVER, GOLDK = "#4A4C50", "#37383c", "#c9ccd2", "#d9a43a"
LEATHER_O, LEATHER_D, STRAP, MANTLE = "#6E4A2C", "#4a3220", "#3a2616", "#6E4A2C"
RED, RED2 = "#8e2125", "#7e1f1f"
CLOTH, LEGS_C, BOOT_C, SOLE_C = "#3a281c", "#3a2a20", "#4a2e1c", "#2a1b14"
PAINT = "#b02a2a"
HAIR_TIP = "#3a363c"
# The ONE in-process override table: absolute part scales of the orc (Roblox part axes: x width, y height/length, z depth). Measured on sheet 16 in head-block
# widths (see SHEET_PX). robelior-fit.json is never edited here; report() prints the table as multiples of the human = the proposed fit change.
ORC_SCALES = {"Head": (1.21, 1.18, 1.20), "UpperTorso": (1.30, 1.06, 1.50), "LowerTorso": (1.50, 1.50, 1.50), "UpperArm": (1.39, 1.10, 1.39), "LowerArm": (1.45, 1.05, 1.45),
              "Hand": (1.25, 2.40, 1.22), "UpperLeg": (1.42, 1.32, 1.50), "LowerLeg": (1.42, 1.21, 1.50), "Foot": (1.50, 1.90, 2.10)}
HEAD_DROP = 0.0                               # studs the head joint sits lower than the rig rule puts it (0: the short torso alone brings the chin onto the scarf)
PAULDRON_SIDE = "Right"                       # character's right = viewer's left in the front view of sheet 16 (task text said "left": flip here)

STAND_POSE = {**X.BASE_POSE, "LeftUpperArm": (2, -3, 0), "RightUpperArm": (2, -3, 0), "LeftLowerArm": (-10, 0, 0), "RightLowerArm": (-10, 0, 0),
              "LeftUpperLeg": (0, -8, 5), "RightUpperLeg": (0, -8, 5), "LeftFoot": (0, 8, 0), "RightFoot": (0, 8, 0)}   # sheet stance: arms straight down, feet apart and flat
X.AO.update({p: (.42, .28) for p in ("UpperTorso", "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg", "LeftLowerArm", "RightLowerArm")})   # in-process: the default occlusion blackens the gaps between fur locks
CTX = {}                                       # base rig, orc rig (set by build_meshes)
FACES = ["orc_m_angry", "orc_m_tusk_grin", "orc_m_warpaint"]
HAIRS = {"orc_m_topknot": ("#0d0c11", "#1d1c25", HAIR_TIP), "orc_m_dreads": ("#0d0c11", "#1b1a20", HAIR_TIP), "orc_m_mohawk": ("#0b0909", "#151111", "#1e1a1a")}
BEARDS = ["orc_m_full_long", "orc_m_braided", "orc_m_goatee"]
O_OUTFIT, O_SHOULDERS, O_BELT, O_LEGS, O_BRACERS, O_BOOTS = "orc_harness", "orc_spiked_fur", "orc_buckle", "orc_leather", "orc_studded", "orc_fur_boots"
OUTFIT_OPTS = {O_OUTFIT, O_SHOULDERS, O_BELT, O_LEGS, O_BRACERS, O_BOOTS}
R.HAIRS.update(HAIRS)                          # tint_of reads R.HAIRS[option][2]; registered in-process only


# ---------------------------------------------------------------- small builders
FUR_ROOT, FUR_TIP = np.array(T.rgb("#957a5d")), np.array(T.rgb("#dcc9ac"))


def world(part, comps):
    """Components modelled in studs on the orc rig -> base-rig coordinates (inverse of R.place)."""
    base, rig = CTX["base"], CTX["rig"]
    n, o = rig.s[part], base.s[part]
    k = A([n[0] / o[0], n[2] / o[2], n[1] / o[1]])
    a, b = A(base.centre[part][:]), A(rig.centre[part][:])
    for c in comps:
        c.v = a + (c.v - b) / k
    return comps


def wput(kit, slot, option, part, comps, kind="fixed"):
    kit.put(slot, option, part, kind, world(part, comps))


def wlr(kit, slot, option, key, comps, kind="fixed"):
    right = mirror(comps)
    wput(kit, slot, option, "Left" + key, comps, kind)
    wput(kit, slot, option, "Right" + key, right, kind)


def tuft(p, d, n, L, W, rng, dark=0.0):
    """One soft fur lock: a thick creased leaf that leaves p along d, arches off the surface (normal n) and ends in a point that flicks outwards."""
    d, n, p = unit(A(d, float)), unit(A(n, float)), A(p, float)
    side = np.cross(d, n) * rng.uniform(-.10, .10)
    ts = np.linspace(0, 1, 5)[:, None]
    pts = p + d * L * ts + n * L * (.10 * np.sin(np.pi * ts) + .05 * ts ** 3) + side * L * ts ** 2
    c0 = FUR_ROOT * (1 - dark) * rng.uniform(.92, 1.08)
    c1 = FUR_TIP * (1 - .5 * dark) * rng.uniform(.93, 1.0)
    prof = lambda k: (1 - k ** 2.8) ** .9 * (.72 + .28 * np.sin(np.pi * np.clip(k * 1.25, 0, 1))) + .01  # noqa: E731
    g = sweep(pts, lambda k: W * prof(k), lambda k: W * .42 * prof(k), n, lambda k: c0[None] + (c1 - c0)[None] * (np.clip(k * 1.5, 0, 1) ** .8)[:, None], 6, 5, 2.0, ridge=.25)
    g.sharp = 75
    return g


def fur_dome(c, r, pole, rows, L, W, rng, keep=None, drop=.7):
    """Shingled rows of locks on an ellipsoid; they run away from the pole and down. rows: (degrees from the pole, count)."""
    c, r = A(c, float), A(r, float)
    fr = T.frame(pole, (0, 1, 0))
    out = []
    for i, (phi, n) in list(enumerate(rows))[::-1]:
        for j in range(n):
            t = 2 * math.pi * (j + .5 * (i % 2) + rng.uniform(-.2, .2)) / n
            ph = math.radians(phi + rng.uniform(-4, 4))
            u = A([math.sin(ph) * math.cos(t), math.sin(ph) * math.sin(t), math.cos(ph)]) @ fr
            p = u / np.linalg.norm(u / r)
            nn = unit(p / r ** 2)
            if keep and not keep(c + p):
                continue
            g = -fr[2] * (1 - drop) + A([0, 0, -1.0]) * drop
            d = unit(g - nn * (g @ nn)) + nn * .10
            out.append(tuft(c + p - nn * .03, d, nn, L * rng.uniform(.85, 1.15), W * rng.uniform(.88, 1.12), rng))
    return out


def fur_hem(b, z, n, L, W, rng, off=0.0, flare=.35, keep=None, dark=0.0):
    """A ring of hanging locks along the outline of a Block at height z."""
    q = b.section(z, off, 6, 6)
    q = np.vstack([q, q[:1]])
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))]
    cx, cy = b.at(z)[:2]
    out = []
    for i in range(n):
        t = s[-1] * ((i + rng.uniform(-.18, .18)) % n) / n
        p = A([np.interp(t, s, q[:, k]) for k in range(3)])
        e = A([np.interp((t + .02) % s[-1], s, q[:, k]) for k in range(3)]) - p
        nn = unit(A([e[1], -e[0], 0]) + 1e-9)
        if nn @ (p - A([cx, cy, z])) < 0:
            nn = -nn
        if keep and not keep(p, nn):
            continue
        out.append(tuft(p, A([0, 0, -1.0]) + nn * flare, nn, L * rng.uniform(.82, 1.18), W * rng.uniform(.9, 1.12), rng, dark))
    return out


def band(p0, p1, wd):
    (x0, z0), (x1, z1) = p0, p1
    d = unit(A([x1 - x0, z1 - z0], float))
    n = A([-d[1], d[0]]) * wd / 2
    return [(x0 - n[0], z0 - n[1]), (x1 - n[0], z1 - n[1]), (x1 + n[0], z1 + n[1]), (x0 + n[0], z0 + n[1])]


def ring(c, axis, r, wd, th, col=GOLDK, m=18):
    """Flat metal hair ring around an axis: wd half width along the axis, th half thickness."""
    fr = T.frame(axis, (1, 0, 0) if abs(unit(A(axis, float))[0]) < .9 else (0, 1, 0))
    t = np.linspace(0, 2 * math.pi, m, endpoint=False)
    rad = np.cos(t)[:, None] * fr[0] + np.sin(t)[:, None] * fr[1]
    return sweep(A(c, float) + rad * r, wd, th, rad, col, 8, m, 3.0, True)


def ribtube(path, rfn, ribs, amp, pal, twist=0.0, n=32, m=40, ref=(1, 0, 0)):
    """Bundle of hair: a tube whose surface is divided into rounded strands (ribs), light on the strands and dark in the gaps."""
    p = T.curve(path, m)
    t = unit(np.gradient(p, axis=0))
    s = unit(A(ref, float) - t * (t @ A(ref, float))[:, None])
    nn = np.cross(t, s)
    k = np.linspace(0, 1, m)
    a = np.linspace(0, 2 * math.pi, n, endpoint=False)
    rib = np.abs(np.cos(ribs * a[None] / 2 + twist * k[:, None] * math.pi)) ** .7
    rad = rfn(k)[:, None] * (1 - amp + amp * rib)
    pts = p[:, None] + s[:, None] * (rad * np.cos(a))[..., None] + nn[:, None] * (rad * np.sin(a))[..., None]
    g = T.grid(pts, mix(pal[0], pal[1], np.clip(rib * 1.1 - .1, 0, 1)))
    g.sharp = 70
    return g


def beads_profile(knots, tops, neck):
    """Radius along a tied tail: thin at the knots, swelling between them, a point at the end."""
    def fn(k):
        r = np.zeros_like(k)
        for a, b, top in zip(knots[:-1], knots[1:], tops):
            q = (k >= a) & (k <= b)
            u = (k[q] - a) / (b - a)
            r[q] = neck + (top - neck) * np.sin(np.pi * u) ** .75 if b < 1 else (neck + (top - neck) * np.sin(np.pi * np.clip(u * 1.6, 0, 1))) * (1 - u) ** .7 + .008
        return r
    return fn


# ---------------------------------------------------------------- head
def head_form(f):
    """The shared head of all races on the orc head part, jaw mildly wider than the crown."""
    return HD.Form(f.z0, HD.proportion(CTX["base"], CTX["rig"]), lower=1.07, upper=.96)


def heavy_brow(s, eye, tilt, lift):
    """Thick straight bar, low at the nose root: heavier than HD.brow. The long edges are divided so that the bar follows the rounded head."""
    u = np.linspace(0, 1, 6)
    lo = np.stack([.050 + .435 * u, .085 + .150 * u + .010 * np.sin(np.pi * u)], 1)
    up = np.stack([.040 + .425 * u, .215 + .175 * u + .015 * np.sin(np.pi * u)], 1)[::-1]
    q = np.vstack([lo, up])
    q[:, 1] += eye + lift + tilt * (q[:, 0] - .05)
    q[:, 0] *= s
    return plate([[tuple(e) for e in (q if s > 0 else q[::-1])]], .050, .018, DARKBROW)


def tusk(s, x, z, ln, r):
    """Triangular tusk: broad base under the lip, straight taper to the point (form units, front at y = 0)."""
    return sweep([(s * x, -.010, z), (s * (x + .008), -.050, z + ln * .5), (s * (x + .004), -.050, z + ln)], lambda k: r * (1 - k) ** .95 + .005, lambda k: r * .80 * (1 - k) ** .95 + .005,
                 (0, -1, 0), lambda k: mix("#d8c49a", "#fbf2dd", np.clip(k * 1.8, 0, 1)), 10, 9, 2.3)


# brows: (tilt, lift); mouth / open / scar as in robelior_head.EXPRESSIONS; tusks: (x, foot below the eye line, length, half width)
FACE = {
    "orc_m_angry": dict(brows=(.10, -.02), mouth=[(-.235, -.345), (-.12, -.312), (0, -.302), (.12, -.312), (.235, -.345)], tusks=(.300, -.400, .270, .082)),
    "orc_m_tusk_grin": dict(brows=(-.12, .02), open=(.265, .135), tusks=(.315, -.410, .280, .082), scar=[([(.385, -.07), (.450, -.15), (.500, -.25), (.530, -.35)], .050, .050)]),
    "orc_m_warpaint": dict(brows=(.20, -.02), mouth=[(-.235, -.335), (-.12, -.312), (0, -.306), (.12, -.312), (.235, -.335)], tusks=(.300, -.400, .270, .082)),
}


def orc_face(kit, f, option):
    """Shared head without a nose, heavy brows, tusks. angry: mouth line; tusk_grin: open grin, scar cut into the cheek; warpaint: red paint."""
    hd, e = head_form(f), FACE[option]
    eye = hd.eye
    skull = hd.solid(SKIN, m=36, arc=36, flat=4, seg=8) if e.get("scar") else hd.solid(SKIN)
    for pts, depth, hw in e.get("scar", ()):
        HD.carve(skull, [(x / hd.scale[0], eye + z) for x, z in pts], depth, hw, SKIN_DEEP)
    feat = HD.eyes(eye) + [heavy_brow(s, eye, *e["brows"]) for s in (-1, 1)]
    feat += HD.mouth_open(eye, *e["open"]) if "open" in e else [HD.mouth(eye, e["mouth"])]
    x, z, ln, r = e["tusks"]
    feat += [tusk(s, x, eye + z, ln, r) for s in (-1, 1)]
    if option == "orc_m_warpaint":
        def stripe(p0, p1, wd):
            q = A(band(p0, p1, wd))

            def fn(u, v):
                p = (q[0] * (1 - u[..., None]) + q[1] * u[..., None]) * (1 - v[..., None]) + (q[3] * (1 - u[..., None]) + q[2] * u[..., None]) * v[..., None]
                return np.stack([p[..., 0], 0 * p[..., 0], p[..., 1]], -1)
            return sheet(fn, .012, PAINT, (0, -1, 0), .012, 8, 3, -.03)
        feat += [stripe((.238, eye + .20), (.238, eye + .47), .15), stripe((.238, eye - .10), (.238, eye - .27), .14), stripe((-.40, eye - .09), (-.60, eye - .14), .07),
                 stripe((-.40, eye - .20), (-.60, eye - .25), .07), stripe((-.20, eye + .37), (.06, eye + .37), .08)]
    kit.put("face", option, "Head", "skin", [skull, HD.neck(hd, SKIN)])
    kit.put("face", option, "Head", "fixed", hd.on(feat))


def orc_ears(kit, f):
    z0 = f.z0
    out = []
    for s in (-1, 1):
        pts = [(s * .66, .06, z0 + .56), (s * .90, .10, z0 + .72), (s * 1.10, .20, z0 + .92)]
        out.append(sweep(pts, lambda k: .19 * (1 - k ** 1.6) ** .9 * (.8 + .2 * np.sin(np.pi * k)) + .008, lambda k: .075 * (1 - k) ** .7 + .01, (0, -1, 0), SKIN, 10, 12, 2.2))
        e = out[-1]                                                          # hollow, darker ear shell
        rows = np.arange(12)[2:10, None] * 10 + A([2, 3])
        e.v[rows, 1] += .045
        e.c[rows] = T.rgb(SKIN_DEEP)
    kit.put("ears", "orc_pointed", "Head", "skin", out)


# ---------------------------------------------------------------- hair
def swept_back(lock, root_el=60):
    """Full locks from the hairline over the crown and the temples to the tie at the back of the head."""
    for az in (112, 135, 158, 180, 202, 225, 248):                           # nape: hair falls behind the ears down to the collar
        f = (az - 180) / 68
        lock([(180 + 40 * f, 52, .04), (az, 22, .13), (az, -14, .15), (az - 3 * f, -46, .10 + .03 * abs(f))], .25, .13, 13, start=.6)
    for s in (-1, 1):                                                        # temples, swept over the ears
        lock([(s * 57, 2, -.14), (s * 76, 13, .10), (s * 118, 30, .16), (s * 158, 46, .15), (180 * s, root_el - 4, .12)], .19, .12, 16, start=.5)
        lock([(s * 53, 18, -.14), (s * 74, 32, .11), (s * 120, 46, .18), (s * 160, 56, .16), (180 * s, root_el, .12)], .21, .13, 16, start=.5)
        lock([(s * 44, 33, -.13), (s * 56, 46, .10), (s * 100, 62, .17), (s * 158, 66, .17), (180 * s, root_el + 3, .12)], .21, .13, 16, start=.5)
    for az in (-33, 33, -20, 20, -7, 7):                                     # forehead: rounded fronts, a small widow's peak
        lock([(az, 35 - (4 if abs(az) < 10 else 0), -.13), (az * .98, 47, .075), (az * .9, 66, .15), (az * .4 + (180 if az > 0 else -180) * .55, 84, .16), (180 if az > 0 else -180, root_el + 8, .12)], .15, .11, 18, start=.6)


def braid_strand(s, z0, ln, pal, x=.80, y=-.42):
    """Braided strand in front of the ear, from the temple to the collar."""
    pts = [(s * (x - .08), y + .10, z0 + 1.08), (s * x, y, z0 + .75), (s * (x + .02), y - .04, z0 + .30), (s * x, y - .10, z0 + .75 - ln)]
    kn = np.linspace(0, 1, 9)
    return ribtube(pts, beads_profile(list(kn), [.105, .11, .11, .105, .10, .095, .09, .08], .066), 3, .20, pal, 5.0, 9, 34, (0, 1, 0))


def hair_topknot(kit, f):
    """Swept-back black hair, braided strands in front of the ears and a thick tied tail with gold rings (sheet 16)."""
    z0, pal = f.z0, HAIRS["orc_m_topknot"]
    hair, lock = H.wig(f.rig, pal, ns=8, mscale=.9)
    swept_back(lock)
    fixed = []
    light = (pal[0], pal[2])
    hair += [braid_strand(s, z0, 1.02, light) for s in (-1, 1)]
    path = [(0, .42, z0 + 1.42), (0, .64, z0 + 1.70), (0, 1.05, z0 + 1.68), (0, 1.40, z0 + 1.36), (0, 1.54, z0 + .84), (0, 1.52, z0 + .24), (0, 1.44, z0 - .34)]
    knots = [0, .10, .47, .72, .91, 1.0]
    hair.append(ribtube(path, beads_profile(knots, [.26, .53, .40, .31, .19], .17), 11, .17, light, .5, 33, 46))
    c = T.curve(path, 200)
    tg = unit(np.gradient(c, axis=0))
    for k, r in ((.10, .21), (.47, .21), (.72, .20), (.91, .18)):
        i = int(k * 199)
        fixed.append(ring(c[i], tg[i], r, .062, .038))
    for x, a_, l in ((-.26, .5, .62), (.26, .55, .66), (-.10, .9, .70), (.12, .95, .62)):                                                     # a few full locks over the plume
        p = A([x, 1.02, z0 + 1.93])
        hair.append(sweep([p + [-x * .4, -.34, -.16], p + [0, 0, .12], p + [x * .5, l * .62, -.06], p + [x * .8, l * a_, -.55]], lambda k: .15 * (1 - k ** 2.4) ** .8 + .006, lambda k: .09 * (1 - k ** 2.4) ** .8 + .006,
                          (0, .2, 1), lambda k: mix(pal[1], pal[2], k), 8, 10, 2.2, ridge=.3))
    kit.put("hairstyle", "orc_m_topknot", "Head", "hair", hair)
    kit.put("hairstyle", "orc_m_topknot", "Head", "fixed", fixed)


def hair_dreads(kit, f):
    """Thick twisted ropes from a middle parting, framing the face, with gold and bone rings."""
    z0, pal = f.z0, HAIRS["orc_m_dreads"]
    out, lock = H.wig(f.rig, pal, ns=8, mscale=.6)
    rng = np.random.default_rng(16)
    fixed = []
    for az in (-60, -36, -13, 13, 36, 60, 95, -95, 130, -130, 165, -165):     # scalp: flat locks from the parting
        lock([(az * .5, 84, .04), (az, 62, .13), (az * 1.02, 40, .12), (az * 1.03, 24 if abs(az) < 70 else 5, .06)], .22, .10, 12, start=.8)
    rows = [(a, 30, 1.0) for a in (52, 72, 92, 112, 132, 152, 172, 192, 212, 232, 252, 272, 292, 308)] + [(a, 56, 1.25) for a in (62, 98, 124, 148, 180, 212, 236, 262, 298)]
    for i, (a, el, ln) in enumerate(rows):
        r_, e = math.radians(a), math.radians(el)
        ou = A([math.sin(r_), -math.cos(r_), 0])
        p0 = A([0, .08, z0 + .76]) + ou * .80 * math.cos(e) ** .35 + [0, 0, .74 * math.sin(e) + .04]
        ln = ln * rng.uniform(.95, 1.25) * (1.15 if math.cos(r_) < 0 else .95)
        k_ = .16 if el > 40 else .07
        pts = [p0 - ou * .12, p0 + ou * k_ + [0, 0, .0], p0 + ou * (k_ + .05) - [0, 0, .40 * ln], p0 + ou * (k_ + .03) - [0, 0, .85 * ln], p0 + ou * (k_ + .08) - [0, 0, 1.15 * ln]]
        out.append(ribtube(pts, lambda k: .115 * (1 - .35 * k) * (1 - np.clip((k - .9) / .1, 0, 1) ** 2 * .7) * (1 + .07 * np.sin(k * 34)), 3, .22, (pal[0], pal[2]), 5.0, 9, 18, (ou[1], -ou[0], 0)))
        if i % 2 == 0:
            c = T.curve(pts, 50)
            fixed.append(ring(c[38], c[39] - c[37], .108, .060, .030, GOLDK if i % 4 else "#e6d9b8", 12))
    kit.put("hairstyle", "orc_m_dreads", "Head", "hair", out)
    kit.put("hairstyle", "orc_m_dreads", "Head", "fixed", fixed)


def hair_mohawk(kit, f):
    """Tall crest of full leaf locks from the forehead to the nape, short cropped sides and one braid at the back."""
    z0, pal = f.z0, HAIRS["orc_m_mohawk"]
    rng = np.random.default_rng(18)
    crop = Block([(z0 + .42, 0, .12, .725, .555, .24), (z0 + 1.10, 0, .06, .728, .610, .25), (z0 + 1.425, 0, .04, .728, .600, .25)]).solid(mix(pal[0], pal[1], .6), bevel=.03, top=.23, m=12, arc=10, flat=8, seg=7)
    out = [crop]
    arc = T.curve([(0, -.56, z0 + 1.34), (0, -.20, z0 + 1.44), (0, .35, z0 + 1.42), (0, .66, z0 + 1.10), (0, .70, z0 + .55)], 100)
    n = 12
    for i in range(n):
        u = i / (n - 1)
        p = arc[int(u * 99)]
        a = math.radians(105 - 150 * u)                                      # fan: forwards at the brow, backwards at the nape
        d = A([0, -math.cos(a), math.sin(a)])
        h = .62 + .30 * math.sin(math.pi * min(1, u * 1.25 + .1)) - .22 * u
        for s in (-1, 1, 0):
            q = p + A([s * .09, 0, 0]) - d * .06
            back = A([0, .22, -.02]) * h
            hh = h * (1.12 if s == 0 else rng.uniform(.82, .98))
            out.append(sweep([q, q + d * hh * .5 + A([s * .05, 0, 0]), q + d * hh + back + A([s * .07, 0, 0])], lambda k: .17 * (1 - k ** 1.8) ** .8 * (.75 + .25 * np.sin(np.pi * np.clip(k * 1.4, 0, 1))) + .006,
                             lambda k: .105 * (1 - k ** 1.8) ** .8 + .006, (s or .01, 0, .001), lambda k: mix(pal[0], pal[2], np.clip(k * 1.3, 0, 1)), 8, 9, 2.2, ridge=.3))
    path = [(0, .62, z0 + .72), (0, .92, z0 + .55), (0, 1.02, z0 + .10), (0, 1.04, z0 - .45)]
    out.append(ribtube(path, beads_profile(list(np.linspace(0, 1, 7)), [.17, .18, .17, .16, .15, .13], .11), 3, .20, (pal[0], pal[2]), 4.0, 14, 40))
    c = T.curve(path, 50)
    kit.put("hairstyle", "orc_m_mohawk", "Head", "hair", out)
    kit.put("hairstyle", "orc_m_mohawk", "Head", "fixed", [ring(c[i], c[i + 1] - c[i - 1], .135, .055, .034) for i in (8, 41)])


# ---------------------------------------------------------------- beards
def _beard_shell(kit, f, human_style, option):
    tmp = R.Kit()
    R.beard(tmp, f, human_style, "A", joined=True)
    comps = tmp.rows.pop(("beard", human_style, "Head", "hair"))
    for c in comps:
        c.c[:] = T.rgb("#c8c0c0")                  # beards are multiplied by the hair tint undivided: store a light grey, the hair colour darkens it
    return comps


def beard_full_long(kit, f):
    z0 = f.z0
    out = _beard_shell(kit, f, "human_m_full", "orc_m_full_long")
    for row, (dy, l0) in enumerate(((0, 1.0), (-.07, .78))):
        for i, x in enumerate((-.52, -.35, -.18, 0, .18, .35, .52) if row == 0 else (-.42, -.25, -.08, .09, .26, .43)):
            ln = l0 * (1.10 - .62 * abs(x)) + (.10 if i % 2 else 0)
            y0 = float(-.74 + .22 * (x / .5) ** 2) + dy
            y1 = float(-1.17 + .10 * (x / .5) ** 2) + dy                      # hangs in front of the scarf and the necklace
            out.append(sweep([(x, y0 + .06, z0 + .24), (x * 1.04, y1 + .16, z0 + .06), (x * 1.02, y1, z0 - ln * .40), (x * .80 + .03 * (-1) ** i, y1 - .15, z0 - ln)], lambda k: .140 * (1 - k ** 2) ** .8 + .008, lambda k: .10 * (1 - k ** 2) ** .8 + .008,
                             (0, -1, 0), lambda k, i=i: mix("#a69e9e", "#efe8e8", np.clip(.25 * (i % 2) + k, 0, 1)), 8, 11, 2.2, ridge=.35))
    kit.put("beard", "orc_m_full_long", "Head", "hair", out)


def beard_braided(kit, f):
    z0 = f.z0
    out = _beard_shell(kit, f, "human_m_short_boxed", "orc_m_braided")
    beads = []
    pal = ("#6f6868", "#e8e0e0")
    for x, ln, r in ((-.33, .95, .115), (.33, .95, .115), (0, 1.25, .145)):
        y = -.72
        path = [(x, y + .10, z0 + .26), (x, y - .22, z0 + .06), (x * 1.04, y - .52, z0 - ln * .50), (x * 1.02, y - .64, z0 - ln)]
        kn = list(np.linspace(0, 1, 8))
        out.append(ribtube(path, beads_profile(kn, [r, r, r, r * .95, r * .9, r * .85, r * .7], r * .66), 3, .20, pal, 5.0, 12, 42))
        c = T.curve(path, 50)
        for i, col in ((18, GOLDK), (42, "#cfd2d8")):
            beads.append(ring(c[i], c[i + 1] - c[i - 1], r * .96, .055, .030, col, 14))
    kit.put("beard", "orc_m_braided", "Head", "hair", out)
    kit.put("beard", "orc_m_braided", "Head", "fixed", beads)


def beard_goatee(kit, f):
    z0 = f.z0
    out = []
    for i, (x, ln, r) in enumerate(((-.20, .42, .12), (.20, .42, .12), (-.09, .60, .13), (.09, .62, .13), (0, .74, .14))):
        y = -.70 - .02 * i
        out.append(sweep([(x * 1.2, y + .08, z0 + .30), (x * 1.1, y - .20, z0 + .06), (x * .5, y - .36, z0 + .06 - ln)], lambda k, r=r: r * (1 - k ** 2) ** .8 + .008, lambda k, r=r: r * .75 * (1 - k ** 2) ** .8 + .008,
                         (0, -1, 0), lambda k: mix("#a69e9e", "#efe8e8", k), 8, 10, 2.2, ridge=.35))
    kit.put("beard", "orc_m_goatee", "Head", "hair", out)


# ---------------------------------------------------------------- body and clothes, in studs on the orc rig
class Fig:
    """Joint heights of the orc rig and the blocks the clothes share."""

    def __init__(self, rig):
        p, c = rig.pivot, rig.centre
        self.w, self.hp, self.kn, self.an = p["UpperTorso"].z, p["LeftUpperLeg"].z, p["LeftLowerLeg"].z, p["LeftFoot"].z
        self.sh, self.el, self.wr, self.z0 = p["LeftUpperArm"].z, p["LeftLowerArm"].z, p["LeftHand"].z, p["Head"].z
        self.xa, self.xl = c["LeftUpperArm"].x, p["LeftUpperLeg"].x
        w = self.w
        self.vest = Block([(w - .12, 0, 0, 1.13, .82, .30), (w + .65, 0, 0, 1.21, .87, .32), (w + 1.25, 0, 0, 1.31, .92, .34), (w + 1.68, 0, 0, 1.16, .80, .34)])


def fists(kit, g):
    """Very big plain block fists with a thumb, replacing the small human ones."""
    for s in ("Left", "Right"):
        kit.rows.pop(("body", "base", s + "Hand", "skin"))
    x, wr = g.xa, g.wr
    taper = lambda v: v * (1 - .07 * np.clip(-v[:, 2:] / .55, -1, 1)) ** [1, 1, 0]  # noqa: E731
    out = [box((x, 0, wr - .04), (.50, .52, .22), .10, SKIN, seg=4), box((x, -.02, wr - .60), (.665, .690, .550), .140, SKIN, seg=5, shape=taper),
           box((x - .49, -.50, wr - .50), (.215, .245, .330), .110, SKIN, T.frame((.06, -.16, 1), (0, 1, 0)), 4)]
    wlr(kit, "body", "base", "Hand", out, "skin")
    for k in ("skin", "fixed"):                                              # the hip joints sit wide for the stance, the waist itself stays narrow
        for c in kit.rows[("body", "base", "LowerTorso", k)]:
            c.v[:, 0] *= .84


def saw(u, n):
    return np.abs(((u * n) % 1.0) - .5) * 2


def rag(x0, half, half2, zt, zb, side, y, n, amp, vee):
    """fn(u, v) of a torn cloth with a jagged, pointed hem and soft folds; its burnt border is the same cloth, a little larger, behind it."""
    def make(inset, shorter):
        def fn(u, v):
            uu = inset + (1 - 2 * inset) * u
            c = 2 * uu - 1
            x = x0 + c * (half + (half2 - half) * v)
            hem = zb + shorter + vee * np.abs(c) ** 1.2 + amp * saw(uu, n) * (.75 + .25 * np.sin(uu * 17))
            z = zt + (hem - zt) * v
            return np.stack([x, y(z) + side * .035 * np.cos(c * 7.5) * v, z], -1)
        return fn
    return make


def outfit(kit, g):
    w, z0, xa, b = g.w, g.z0, g.xa, g.vest
    rng = np.random.default_rng(1601)
    F = (0, -1, 0)
    out = [b.solid("#33241b", bevel=.05, top=.20, m=5, arc=4, flat=3)]
    front = lambda x, z: b.y(x, z)  # noqa: E731
    for sg in (-1, 1):
        def chest(u, v, sg=sg):                                              # two hard leather breast plates with a rounded lower edge
            x = sg * (.055 + 1.10 * u)
            z = w + 1.62 - (.66 + .10 * np.sin(np.pi * u)) * v
            return np.stack([x, front(x, z), z], -1)
        out += [sheet(chest, .105, "#65432b", F, .05, 8, 4, -.06, .03), sheet(lambda u, v: chest(u, .86 + .14 * v), .130, "#3b2618", F, .025, 7, 1, -.05)]
        out += [H.rivet(chest(u, .93) + A([0, -.13, 0]), F, .032, "#c9a24a") for u in (.12, .34, .56, .78)]
        for j in range(3):                                                   # layered belly bands
            def belly(u, v, sg=sg, j=j):
                x = sg * (.03 + .50 * u)
                z = w + .98 - .24 * j - .25 * v - .05 * u
                return np.stack([x, front(x, z), z], -1)
            out.append(sheet(belly, .075 - .012 * j, ("#5a4a2c", "#524328", "#4a3b25")[j], F, .045, 4, 3, -.05, .02))
        def flank(u, v, sg=sg):
            x = sg * (.60 + .52 * u)
            z = w + 1.0 - .84 * v
            return np.stack([x, front(x, z), z], -1)
        out += [sheet(flank, .070, "#4b3222", F, .04, 4, 4, -.06), sheet(lambda u, v: flank(u, .46 + .16 * v), .105, STRAP, F, .025, 6, 2, -.05), H.rivet(flank(.35, .54) + A([0, -.105, 0]), F, .034, "#c9a24a")]
    # dark scarf: three loose rolls that sag in front, one fold hanging down
    t = np.linspace(0, 2 * math.pi, 28, endpoint=False)
    for r_, z_, sag, th, col in ((.95, w + 1.64, .26, .185, "#2b1f1a"), (.90, w + 1.82, .17, .165, "#3a2a23"), (.82, w + 1.95, .22, .130, "#30231d")):
        fr_ = np.clip(-np.sin(t), 0, 1)
        pts = np.stack([r_ * np.cos(t), r_ * .92 * np.sin(t) + .02, z_ - sag * fr_ ** 2 + .025 * np.sin(3 * t + r_ * 9)], 1)
        out.append(sweep(pts, th, th * .85, np.stack([np.cos(t), np.sin(t), 0 * t + .2], 1), col, 8, 28, 2.2, True))
    out.append(sweep([(.42, -.80, w + 1.72), (.18, -.96, w + 1.50), (-.30, -.93, w + 1.42), (-.62, -.72, w + 1.62)], lambda k: .10 + .05 * np.sin(np.pi * k), .06, (0, -1, .1), "#43322a", 8, 14, 2.2, ends=.08))
    # tooth necklace: cord, beads, seven teeth, the middle one longest
    cord = lambda x: A([x, float(front(x, w + 1.05)) - .20, w + 1.52 - .36 * (1 - (x / .84) ** 2)])  # noqa: E731
    out.append(sweep([cord(x) for x in np.linspace(-.84, .84, 9)], .032, .032, F, "#2a1a10", 6, 26, 2.0))
    for i, x in enumerate((-.72, -.50, -.26, 0, .26, .50, .72)):
        c, ln = cord(x), (.24, .32, .38, .52, .38, .32, .24)[i]
        r = .062 + .045 * (ln - .24) / .28
        out.append(sweep([c + [0, -.02, .03], c + [x * .05, -.10, -ln * .5], c + [x * .02, -.06, -ln]], lambda k, r=r: r * (1 - k ** 1.7) ** .8 + .006, lambda k, r=r: r * .85 * (1 - k ** 1.7) ** .8 + .006, F,
                         lambda k: mix("#b99a68", "#f3e6c6", np.clip(k * 2.2, 0, 1)), 8, 9, 2.2))
        out.append(ring(c + [0, -.02, -.01], (0, .1, 1), r * 1.0, .026, .020, "#7a4a26", 10))
    for x in (-.61, -.38, -.13, .13, .38, .61):
        out.append(ball(cord(x) + [0, -.02, 0], (.055, .055, .055), "#8a5a30", 8, 6))
    # back banner: torn red cloth with a burnt border and a horned skull
    yb = lambda z: 1.04 + .38 * np.clip((w + .9 - z) / 2.6, 0, 1)  # noqa: E731
    cloth = rag(0, 1.04, 1.17, w + .98, g.hp - 1.66, 1, yb, 7, .52, .80)
    B = (0, 1, 0)
    ban = [sheet(cloth(0, 0), .030, "#a84a22", B, .02, 28, 7, -.03), sheet(cloth(.045, .17), .062, RED, B, .02, 28, 7, -.0)]
    ez = w - .86
    half = [(0, .30), (.17, .28), (.25, .33), (.30, .56), (.22, .74), (.44, .60), (.50, .36), (.42, .12), (.44, -.04), (.33, -.16), (.25, -.14), (.24, -.40), (.18, -.46), (.15, -.26), (.10, -.27), (.085, -.52), (.03, -.54), (0, -.30)]
    half = [(x * .84, z * .80) for x, z in half]
    skull = half + [(-x, z) for x, z in half[-2:0:-1]]
    eyes_ = [[(s * x, z) for x, z in ((.05, .02), (.09, -.06), (.20, -.04), (.27, .11))] for s in (-1, 1)]
    holes = eyes_ + [[(-.05, -.16), (0, -.09), (.05, -.16), (0, -.19)]]
    sk = [plate([[(x, z + ez) for x, z in o] for o in [skull] + holes], .022, .006, "#ecdcc0", 1)]
    ban += R.on(sk, lambda x, z: yb(z) + .035 * np.cos(x / 1.1 * 7.5) * .6 + .085)
    wput(kit, "outfit", O_OUTFIT, "UpperTorso", out + ban)
    # short leather sleeves with a torn edge
    sl = Block([(g.el + .30, xa, 0, .665, .695, .22), (g.sh - .12, xa, 0, .640, .680, .24)])
    sleeve = [sl.solid("#4b3222", bevel=.03, top=.22, m=4, arc=5), sl.solid("#38251a", g.el + .30, g.el + .42, .025, .025, m=2, arc=5)]
    sleeve += fur_hem(sl, g.el + .40, 34, .30, .092, rng, .0, .15, None, .32)
    wlr(kit, "outfit", O_OUTFIT, "UpperArm", sleeve)
    # tunic skirt, belt pouches, front tabard
    sk_ = Block([(w - .78, 0, 0, 1.47, 1.00, .42), (w - .10, 0, 0, 1.20, .88, .34)])
    low = [sk_.solid("#4b3222", bevel=.05, top=.04, m=5, arc=5, flat=4), sk_.solid("#33221a", w - .78, w - .64, .025, .03, m=2, arc=5, flat=4)]
    for sg in (-1, 1):
        def pouch(u, v, sg=sg):
            x = sg * (.70 + .50 * u)
            z = w - .22 - (.36 - .06 * u) * v
            return np.stack([x, sk_.y(x, z), z], -1)
        low += [sheet(pouch, .15, "#3a271c", F, .05, 5, 5, -.04), sheet(lambda u, v: pouch(u, v * .52), .19, "#6b4a30", F, .035, 5, 3, -.04), H.rivet(pouch(.5, .40) + A([0, -.19, 0]), F, .040, "#c9a24a")]
    yf = lambda z: -(1.01 + .36 * np.clip((w - .1 - z) / .9, 0, 1))  # noqa: E731
    tab = rag(0, .56, .66, w - .06, g.hp - 1.52, -1, yf, 5, .36, .55)
    low += [sheet(tab(0, 0), .030, "#a84a22", F, .02, 30, 10, -.03), sheet(tab(.075, .16), .062, RED, F, .02, 30, 10, -.0)]
    k = .46
    dark = [plate([[(x * k, z * k + w - 1.02) for x, z in o] for o in [skull] + holes], .016, .004, "#5d1717", 1)]
    low += R.on(dark, lambda x, z: yf(z) - .075 - .02)
    wput(kit, "outfit", O_OUTFIT, "LowerTorso", low)


def spike(p, n, L, r):
    """Steel cone, slightly bent upwards, in a dark collar."""
    n = unit(A(n, float))
    tip = p + n * L + A([0, 0, .10 * L])
    up = (0, 1, 0) if abs(n[1]) < .8 else (1, 0, 0)
    return [sweep([p - n * .08, p + n * L * .45, tip], lambda k: r * (1 - k) ** .92 + .006, lambda k: r * (1 - k) ** .92 + .006, up, lambda k: mix("#77787f", "#dfe1e6", k ** .7), 14, 8, 2.0),
            sweep([p - n * .06, p + n * .06], lambda k: r * 1.22 - .03 * k, lambda k: r * 1.22 - .03 * k, up, "#3c3d44", 14, 3, 2.0)]


def pauldron(g):
    """Large domed steel pauldron, highest beside the neck, with a riveted gold rim and three spikes (left-arm coordinates; the caller mirrors it)."""
    L, D, Hh, p = 1.80, 1.08, 1.00, 2.35
    m = Matrix.Translation((1.02, 0, g.sh - .14)) @ Matrix.Rotation(math.radians(15), 4, "Y")
    a = np.linspace(0, 1, 15) * math.pi / 2
    q = np.stack([L * np.sin(a) ** (2 / p), -D * np.cos(a) ** (2 / p), 0 * a], 1)
    low = np.vstack([q, q[-2::-1] * [1, -1, 1]])
    e = np.linspace(0, math.pi, 21)
    arch = np.stack([0 * e, -D * np.sign(np.cos(e)) * np.abs(np.cos(e)) ** (2 / p), Hh * np.sin(e) ** (2 / p)], 1)
    nl = unit(low * [1 / L ** 2, 1 / D ** 2, 0] + [1e-6, 0, 0])
    na = unit(arch * [0, 1 / D ** 2, 1 / Hh ** 2] + [0, 0, 1e-6])
    dome = H.pauldron(L, D, Hh, "#474a54", p=p, m=16, n=30)
    dome.tint(lambda v, c: c * (1 + .22 * np.clip(v[:, 2:] / Hh - .35, -.5, 1)))
    out = [dome, sweep(low + [0, 0, .07], .105, .050, nl, GOLDK, 12, 44, 5, ends=.02), sweep(arch + [.06, 0, 0], .105, .050, na, GOLDK, 12, 38, 5, ends=.02),
           sweep(low * [.985, .985, 1] + [0, 0, .20], .034, .034, nl, "#8b8d96", 8, 40, 2.6, ends=.02)]
    for i in range(9):
        d = math.radians(10 + 20 * i)
        kk = (abs(math.sin(d) / L) ** p + abs(math.cos(d) / D) ** p) ** (-1 / p)
        c = A([kk * math.sin(d), -kk * math.cos(d), .07])
        n = unit(A([c[0] / L ** 2, c[1] / D ** 2, 0]))
        out.append(H.rivet(c + n * .05, n, .042, "#f0c860"))
    for i in (4, 7, 10, 13, 16):
        out.append(H.rivet(arch[i] + na[i] * .05 + [.06, 0, 0], na[i], .040, "#f0c860"))

    def top(x, y):
        r = 1 - (abs(x) / L) ** p - (abs(y) / D) ** p
        z = Hh * max(r, .02) ** (1 / p)
        gr = A([np.sign(x) * (abs(x) / L) ** (p - 1) / L, np.sign(y) * (abs(y) / D) ** (p - 1) / D, (z / Hh) ** (p - 1) / Hh])
        return A([x, y, z]), unit(gr)
    for x, y, ln, r, tilt in ((1.36, .06, .86, .215, (.35, 0, 0)), (.52, .22, .90, .215, (.35, .10, .2)), (.80, -.62, .62, .185, (.10, -.35, .3))):
        c, n = top(x, y)
        out += spike(c, n + tilt, ln, r)
    for q_ in out:
        q_.bend(H.dip(D, L, .26)).move(m)
    return out


def fur_collar(g):
    """One soft fur collar over both shoulders and the nape with a pointed bib down the back; the outermost shoulder locks sit on the arm (shoulders())."""
    w, rng = g.w, np.random.default_rng(1606)
    fur = [ball((0, .16, w + 1.44), (1.40, .92, .52), "#9a8062", 22, 12, 2.6)]
    fur[0].v[:, 1] = np.maximum(fur[0].v[:, 1], -.40)
    keep = lambda p: p[1] > -.15 or abs(p[0]) > .80  # noqa: E731
    fur += fur_dome((0, .14, w + 1.46), (1.45, .97, .60), (0, 0, 1), ((36, 16), (50, 24), (64, 32), (78, 36), (90, 36)), .54, .155, rng, keep)
    fur.append(sheet(lambda u, v: np.stack([(2 * u - 1) * (1.22 - 1.05 * v ** 1.3), .92 + 0 * u + .06 * (1 - v), w + 1.45 - 1.10 * v], -1), .06, "#9a8062", (0, 1, 0), .03, 6, 8, -.10))
    rows = ((1.46, 1.28, 13), (1.28, 1.26, 14), (1.10, 1.14, 13), (.93, .98, 11), (.76, .80, 9), (.60, .60, 7), (.46, .38, 5), (.33, .16, 3))
    for j, (z, hw, n) in list(enumerate(rows))[::-1]:
        for i in range(n):
            x = -hw + 2 * hw * (i + .5 + rng.uniform(-.25, .25)) / n
            y = 1.01 + .030 * (7 - j) + .22 * min(1, max(0, 1.05 - z) / .7) - .10 * (abs(x) / 1.3) ** 2
            fur.append(tuft((x, y, w + z + rng.uniform(-.05, .05)), (x * .30 + rng.uniform(-.08, .08), .10, -1), (x * .25, 1, .05), .62 * rng.uniform(.85, 1.15), .165 * rng.uniform(.85, 1.15), rng))
    return fur


def shoulders(kit, g):
    rng = np.random.default_rng(1602)
    wput(kit, "shoulders", O_SHOULDERS, "UpperTorso", fur_collar(g))
    c = (g.xa - .15, .02, g.sh + .02)
    furs = [ball(c, (.93, .90, .52), "#9a8062", 20, 12, 2.5)]
    furs += fur_dome(c, (.97, .95, .58), (-.55, .05, .83), ((16, 8), (32, 14), (48, 22), (64, 27), (80, 30), (94, 30)), .58, .165, rng, lambda p: p[0] > 1.0, .55)
    for c_ in furs:                                                          # the inner front edge leans outwards, clear of the jaw when the arm swings in
        c_.v[:, 0] += .14 * np.clip((-.20 - c_.v[:, 1]) / .30, 0, 1) * np.clip((1.65 - c_.v[:, 0]) / .45, 0, 1)
    steel = pauldron(g)
    lining = Block([(g.sh - .52, g.xa, 0, .70, .74, .24), (g.sh - .10, g.xa, 0, .72, .78, .24)])
    steel += fur_hem(lining, g.sh - .40, 34, .36, .125, rng, .02, .12)
    other = "Right" if PAULDRON_SIDE == "Left" else "Left"
    for side, comps in ((PAULDRON_SIDE, steel), (other, furs)):
        wput(kit, "shoulders", O_SHOULDERS, side + "UpperArm", mirror(comps) if side == "Right" else comps)


def legs(kit, g):
    rng = np.random.default_rng(1604)
    x, hp, kn = g.xl, g.hp, g.kn
    thigh = Block([(kn - .44, x + .03, 0, .690, .730, .26), (hp + .30, x + .02, 0, .710, .750, .28)])
    flap = Block([(hp - .56, x + .10, 0, .82, 1.03, .38), (hp + .01, x + .06, 0, .74, .94, .34)])
    up = [thigh.solid("#2c211c", bevel=.16, top=.10, m=4, arc=5), flap.solid("#4b3222", bevel=.03, top=.06, m=4, arc=5, flat=4), flap.solid("#5e4029", hp - .30, hp - .16, .03, .03, m=2, arc=5, flat=4)]
    keep = lambda p, n: n[0] > -.75  # noqa: E731
    up += fur_hem(flap, hp - .50, 34, .43, .150, rng, .0, .10, keep) + fur_hem(flap, hp - .39, 34, .42, .150, rng, .03, .17, keep) + fur_hem(flap, hp - .28, 34, .40, .140, rng, .06, .24, keep)
    wlr(kit, "legs", O_LEGS, "UpperLeg", up)
    shin = Block([(g.an - .06, x + .04, 0, .66, .72, .26), (kn + .41, x + .03, 0, .69, .74, .26)])
    wlr(kit, "legs", O_LEGS, "LowerLeg", [shin.solid("#2c211c", bevel=.05, top=.14, m=4, arc=5)])
    wput(kit, "legs", O_LEGS, "LowerTorso", [Block([(hp - .20, 0, 0, 1.30, .80, .30), (g.w, 0, 0, 1.16, .80, .30)]).solid("#2c211c", bevel=.10, top=.03, m=3)])


def belt(kit, g):
    bz = g.w + .0
    bl = Block([(bz - .19, 0, 0, 1.285, .97, .36), (bz + .19, 0, 0, 1.255, .95, .36)])
    out = [bl.solid("#4a2d1b", bevel=.05, m=3, arc=6, flat=4)]
    out += [bl.solid("#2f1c11", bz + z - .022, bz + z + .022, .016, .012, m=2, seg=2, arc=6) for z in (-.135, .135)]
    for x in (-.95, -.72, -.50, .50, .72, .95):
        for s in (-1, 1):
            out.append(H.rivet((x, float(bl.y(x, bz, s)) + s * .008, bz), (0, s, 0), .040, "#d8b45a"))
    sq = lambda r, h: [(-r, bz - h), (r, bz - h), (r, bz + h), (-r, bz + h)]  # noqa: E731
    y = -.97
    q = [plate([sq(.375, .305), sq(.245, .175)], .075, .026, "#e0aa3c", 2), plate([sq(.27, .20)], .030, .008, "#6b4429", 1)]
    for sx in (-1, 1):
        q += [plate([[(sx * .235 - .055, bz - .05 + dz), (sx * .235 + .055, bz - .05 + dz), (sx * .235 + .055, bz + .05 + dz), (sx * .235 - .055, bz + .05 + dz)]], .072, .018, "#c48a2c", 1) for dz in (-.12, .12)]
    q.append(plate([[(-.30, bz - .035), (.06, bz - .035), (.06, bz + .035), (-.30, bz + .035)]], .085, .020, "#f0c860", 1))
    q += [plate([sq(.09, .07)], .055, .014, "#5b3a24", 1)]
    for c in q:
        c.v[:, 1] += y - .02
    wput(kit, "belt", O_BELT, "LowerTorso", out + q)


def bracers(kit, g):
    x, el, wr = g.xa, g.el, g.wr
    rng = np.random.default_rng(1605)
    zb, zt = wr - .12, el - .26
    v = Block([(zb, x, 0, .665, .700, .20), (zt, x, 0, .700, .735, .20)])
    out = [v.solid("#4f3121", bevel=.03, m=4, arc=5), v.solid("#3a2317", zb, zb + .14, .035, .03, m=2, arc=5), v.solid("#6b452c", zb + .26, zb + .42, .030, .03, m=2, arc=5)]
    out += fur_hem(v, zt - .02, 38, .22, .098, rng, .01, .22)
    out += fur_hem(v, zt + .0, 34, .16, .098, rng, -.07, 1.3)
    hx, hy = v.at(zb + .34)[2] + .03, v.at(zb + .34)[3] + .03
    for dx in (-.36, 0, .36):
        out += [H.rivet((x + dx, s * hy, zb + .34), (0, s, 0), .044, "#d8b45a") for s in (-1, 1)] + [H.rivet((x + s * hx, dx, zb + .34), (s, 0, 0), .044, "#d8b45a") for s in (-1, 1)]
    wlr(kit, "bracers", O_BRACERS, "LowerArm", out)


def boots(kit, g):
    x, kn, an = g.xl + .09, g.kn, g.an
    lower = []
    shaft = Block([(an - .16, x, .02, .735, .800, .30), (kn - .30, x, .0, .720, .780, .28)])
    lower.append(shaft.solid("#573723", bevel=.04, m=5, arc=5))
    wrap = Block([(kn - .52, x, 0, .775, .835, .28), (kn - .02, x, 0, .740, .800, .28)])            # two overlapping dark leg wraps under the knee
    lower += [wrap.solid("#2b2523", bevel=.04, top=.05, m=3, arc=5), wrap.solid("#3b3331", kn - .56, kn - .30, .045, .035, m=2, arc=5), wrap.solid("#37302e", kn - .20, kn - .02, .035, .03, m=2, arc=5)]
    lower.append(shaft.solid("#3b2417", an + .02, an + .10, .02, .02, m=2, arc=5))
    for z in (kn - .43, kn - .11):
        lower += [H.rivet((x + dx, -(wrap.at(z)[3] + .042), z), (0, -1, 0), .042, "#d8b45a") for dx in (-.30, .30)] + [H.rivet((x + wrap.at(z)[2] + .042, 0, z), (1, 0, 0), .046, "#d8b45a")]
    wlr(kit, "footwear", O_BOOTS, "LowerLeg", lower)
    fx, cy = x + .02, -.36
    sole = Block([(0, fx, cy, .825, 1.15, .36), (.28, fx, cy, .835, 1.16, .36)])
    out = [sole.solid("#33241d", bevel=.05, top=.04, m=3, arc=6, flat=4), sole.solid("#1f1511", .10, .15, .012, .01, m=2, seg=2, arc=6)]
    out.append(Block([(.24, fx, cy + .02, .775, 1.07, .34), (.52, fx, cy + .10, .765, .96, .34), (.86, fx, .0, .745, .82, .30)]).solid("#573723", bevel=.02, top=.16, m=4, arc=6, flat=4, seg=4))
    cap = lambda k, h, dz: (lambda t_, q: np.stack([fx + k * .785 * np.sign(np.cos(t_)) * np.abs(np.cos(t_)) ** .55, 0 * t_ + q, dz + h * np.sin(t_) ** .62], -1))  # noqa: E731
    ys = [(-.62, 1.02, .66), (-.86, 1.015, .62), (-1.06, 1.0, .545), (-1.24, .96, .45), (-1.38, .86, .33), (-1.465, .70, .19)]
    e = np.linspace(0, math.pi, 17)
    rows = [np.vstack([cap(k, h, .26)(e, q), np.stack([np.linspace(fx - k * .785, fx + k * .785, 9)[1:-1], np.full(7, q), np.full(7, .24)], -1)]) for q, k, h in ys]
    steel = T.grid(A(rows), "#5f636d")
    steel.sharp = 32
    out.append(steel)
    hoop = cap(1.04, .72, .24)(e, -.60)
    out.append(sweep(hoop + np.stack([0 * e, .16 - .42 * np.sin(e) ** .8, -.02 * np.sin(e)], 1), .085, .060, unit(hoop - [fx, -.60, .24] + [0, 0, 1e-6]), "#b9742c", 8, 30, 4, ends=.02))
    pl = R.on([plate([[(fx - .30, .36), (fx + .30, .36), (fx + .27, .70), (fx - .27, .70)]], .045, .016, "#b9742c", 1), plate([[(fx - .235, .41), (fx + .235, .41), (fx + .21, .655), (fx - .21, .655)]], .065, .014, "#8d919b", 1)],
              lambda x_, z_: -np.interp(z_, [.40, .45, .59, .71, .81], [1.47, 1.465, 1.38, 1.24, 1.06]))
    out += pl + [H.rivet((fx + dx, -1.0, .83), (0, -.3, 1), .040, "#c9ccd2") for dx in (-.40, .40)]
    wlr(kit, "footwear", O_BOOTS, "Foot", out)


# ---------------------------------------------------------------- assembly
def build_kit(f, g):
    kit = R.Kit()
    R.body(kit, f)
    fists(kit, g)
    for o in FACES:
        orc_face(kit, f, o)
    orc_ears(kit, f)
    for fn in (hair_topknot, hair_dreads, hair_mohawk, beard_full_long, beard_braided, beard_goatee):
        fn(kit, f)
    hd = head_form(f)
    for (slot, *_), comps in kit.rows.items():                               # modelled on the old block with corner A, carried onto the shared head
        if slot in ("ears", "hairstyle", "beard"):
            HD.carry(hd, comps, "A")
    for fn in (outfit, shoulders, legs, belt, bracers, boots):
        fn(kit, g)
    return kit


def build_meshes():
    base, rig = R.base_rig(), R.Rig(dict(ORC_SCALES))
    if HEAD_DROP:
        for d in (rig.pivot, rig.centre):
            d["Head"] = d["Head"].copy()
            d["Head"].z -= HEAD_DROP
    CTX.update(base=base, rig=rig)
    kit = build_kit(R.Frame(base), Fig(rig))
    meshes = X.bake_kit(kit, base, rig)
    over = {n: len(m["f"]) for n, m in meshes.items() if len(m["f"]) >= 19000 or (m["key"][0] in ("hairstyle", "beard") and len(m["f"]) >= 12000)}
    assert not over, f"over the triangle limits: {over}"
    assert max(map(len, meshes)) <= 63
    return rig, meshes


# Landmarks measured on sheet 16 (front/side/back crops, pixels of a 3.26x / 2.99x enlargement): (sole line, head block width, {landmark: pixel row or width}).
SHEET_PX = {
    "front": (1155, 225, {"chin": 322, "belt": 620, "fist bottom": 835, "hair top": 85, "tail top": 10}, {"both arms": 895, "waist": 385, "one sole": 295, "one fist": 240}),
    "side": (1060, 207, {"chin": 315, "belt": 592, "fist bottom": 750, "hair top": 85, "tail top": 15}, {"sole length": 358}),
    "back": (1060, 207, {"belt": 592, "fist bottom": 757, "tail top": 12}, {"both arms": 738, "waist": 360, "one sole": 268}),
}


def report(rig, meshes):
    hum = R.fit_scales("human")
    print("PROPOSED FIT races.orc.multiplesOfHuman:", {k: tuple(round(a / b, 3) for a, b in zip(v, hum[k])) for k, v in ORC_SCALES.items()}, f"; proposed head joint drop {HEAD_DROP} studs")
    ext = lambda pred, ax, hi: (max if hi else min)(float((m["v"][:, ax].max() if hi else m["v"][:, ax].min())) for m in meshes.values() if pred(m["key"]))  # noqa: E731
    span = lambda pred, ax: ext(pred, ax, True) - ext(pred, ax, False)  # noqa: E731
    hw = 2 * HD.FORM["halfWidth"] * rig.s["Head"][1] / 1.16
    hs = lambda k: k[:2] == ("hairstyle", "orc_m_topknot") and k[3] == "hair"  # noqa: E731
    chin = float(rig.pivot["Head"].z + HD.CHIN * rig.s["Head"][1] / 1.16)
    skull = float(rig.centre["Head"].z + (R.Frame(CTX["base"]).z0 + HD.CROWN + .13 - CTX["base"].centre["Head"].z) * rig.s["Head"][1] / 1.16)
    mine = {"chin": chin, "belt": float(rig.pivot["UpperTorso"].z), "fist bottom": ext(lambda k: k[0] == "body" and k[2] == "LeftHand", 2, False), "hair top": skull, "tail top": ext(hs, 2, True),
            "both arms": span(lambda k: k[0] == "body" and k[2].endswith("Hand"), 0), "waist": span(lambda k: k[0] == "belt", 0), "one sole": span(lambda k: k[0] == "footwear" and k[2] == "LeftFoot", 0),
            "one fist": span(lambda k: k[0] == "body" and k[2] == "LeftHand", 0), "sole length": span(lambda k: k[0] == "footwear" and k[2] == "LeftFoot", 1)}
    print(f"RATIOS in head block widths (mine {hw:.3f} studs), heights from the soles; rest pose; joints: neck {rig.pivot['Head'].z:.3f}, waist {rig.pivot['UpperTorso'].z:.3f}, shoulder {rig.pivot['LeftUpperArm'].z:.3f}, hip {rig.pivot['LeftUpperLeg'].z:.3f}, knee {rig.pivot['LeftLowerLeg'].z:.3f}")
    for n, v in mine.items():
        px = {view: ((r[0] - r[2][n]) if n in r[2] else r[3][n]) / r[1] for view, r in SHEET_PX.items() if n in r[2] or n in r[3]}
        ref = sum(px.values()) / len(px)
        print(f"  {n:12s} sheet {' '.join(f'{k} {q:.2f}' for k, q in px.items()):36s} mean {ref:.2f} | mine {v / hw:.2f} ({v:.2f} studs) | {100 * (v / hw / ref - 1):+.1f}%")


# ---------------------------------------------------------------- pictures
def hair_rgb(style):
    return X.hex_rgb(T.rgb(HAIRS[style][2]))


def render(rig, meshes, out, views, res, samples):
    out.mkdir(parents=True, exist_ok=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    sc = bpy.context.scene
    want = set(views)
    body = sorted(n for n, m in meshes.items() if m["key"][0] == "body")
    mk = lambda *keys: [n for n, m in meshes.items() if (m["key"][0], m["key"][1]) in keys]  # noqa: E731
    outfit_names = sorted(n for n, m in meshes.items() if m["key"][1] in OUTFIT_OPTS)
    ears = mk(("ears", "orc_pointed"))
    height = (rig.centre["Head"].z + rig.size("Head")[1] / 2 + .6) * X.STUD

    def go(label, names, az, el=5, hair="orc_m_topknot", close=False, clear=False, pose=None):
        if label not in want and "all" not in want and not any(w.endswith("*") and label.startswith(w[:-1]) for w in want):
            return
        F = X.dress(rig, meshes, names, ORC_SKIN, hair_rgb(hair), mat)
        lb.pose_worn(F, pose or dict(STAND_POSE))
        sc.render.film_transparent = bpy.data.objects["Backdrop"].hide_render = clear
        sc.render.image_settings.color_mode = "RGBA" if clear else "RGB"
        if close:
            lb.shot(cam, tt, out / f"{label}.png", (0, 0, rig.centre["Head"].z * X.STUD + .02), 2.05, az, el, 85, (res, res))
        else:
            lb.shot(cam, tt, out / f"{label}.png", (0, 0, height * .51), height * 3.2, az, el, 85, (res, res))
        X.clear(F)
    full = body + outfit_names + ears + mk(("face", "orc_m_angry"), ("hairstyle", "orc_m_topknot"))   # the sheet's hero orc has no beard
    for v, az, el in (("front", -13, 1), ("side", -90, 1), ("back", 180, 1)):                          # the three sheet views: front slightly from his right, side on the pauldron arm
        go(v, full, az, el, clear=True)
    for v, az in (("straight-front", 0), ("three-quarter", -38), ("three-quarter-left", 38), ("back-left", 145)):
        go(v, full, az, 6)
    for p in ("bent", "crouch", "swing"):
        go("pose-" + p, full, -30, 6, pose={**STAND_POSE, **X.POSES[p]})
    go("base", body + ears + mk(("face", "orc_m_angry"), ("hairstyle", "orc_m_topknot")), -20, 5)
    go("variant-grin-mohawk-braided", body + outfit_names + ears + mk(("face", "orc_m_tusk_grin"), ("hairstyle", "orc_m_mohawk"), ("beard", "orc_m_braided")), -20, 6, "orc_m_mohawk")
    go("variant-paint-dreads-long", body + outfit_names + ears + mk(("face", "orc_m_warpaint"), ("hairstyle", "orc_m_dreads"), ("beard", "orc_m_full_long")), -20, 6, "orc_m_dreads")
    torso = [n for n in outfit_names if meshes[n]["key"][2] == "UpperTorso"]
    for fc in FACES:
        for az, tag in ((0, "front"), (-32, "34"), (-90, "side")):
            go(f"face-{fc}-{tag}", body + mk(("face", fc)) + ears, az, 3, close=True)
    for hs in HAIRS:
        names = body + mk(("face", FACES[list(HAIRS).index(hs)])) + ears + mk(("hairstyle", hs)) + torso
        for az, tag in ((0, "front"), (-35, "34"), (-90, "side"), (180, "back")):
            go(f"hair-{hs}-{tag}", names, az, 3, close=True, hair=hs)
    for bd in BEARDS:
        for az, tag in ((0, "front"), (-30, "34"), (-90, "side")):
            go(f"beard-{bd}-{tag}", body + mk(("face", "orc_m_angry")) + ears + mk(("beard", bd), ("hairstyle", "orc_m_topknot")), az, 3, close=True)


def load(path):
    im = bpy.data.images.load(str(path))
    return np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)[::-1].copy()


def save_png(rgb_, path):
    a = np.ones((*rgb_.shape[:2], 4), np.float32)
    a[..., :3] = np.clip(rgb_[::-1], 0, 1)
    im = bpy.data.images.new(Path(path).stem, a.shape[1], a.shape[0])
    im.pixels.foreach_set(a.reshape(-1))
    im.filepath_raw, im.file_format = str(path), "PNG"
    im.save()


def resize(a, h):
    """Bilinear, keeps the aspect."""
    w = max(1, round(a.shape[1] * h / a.shape[0]))
    y, x = np.linspace(0, a.shape[0] - 1.001, h), np.linspace(0, a.shape[1] - 1.001, w)
    j, i = y.astype(int), x.astype(int)
    fy, fx = (y - j)[:, None, None], (x - i)[None, :, None]
    return (a[j][:, i] * (1 - fy) + a[j + 1][:, i] * fy) * (1 - fx) + (a[j][:, i + 1] * (1 - fy) + a[j + 1][:, i + 1] * fy) * fx


def compose(out, sheet_path, th=700):
    """Sheet on top, mine below: front | side | back with the same figure height (tip of the tail to the soles) -> ork-vergleich.png."""
    px = load(sheet_path)[..., :3]
    s = px.shape[1] / 1671
    tops, bots, cx = [], [], []
    for x0, x1, y0, y1 in ((285, 585, 7, 361), (588, 760, 9, 359), (765, 1050, 8, 359)):          # y0, y1: top of the tail and sole line on the sheet
        m = 8                                                                # sheet pixels of margin above and below
        k = th / (y1 - y0)
        tops.append(resize(px[max(0, int((y0 - m + 2) * s)):int((y1 + m) * s), int(x0 * s):int(x1 * s)], int((y1 - y0 + 2 * m - 2) * k)))
    H_ = max(t.shape[0] for t in tops)
    for v, t in zip(("front", "side", "back"), tops):
        im = load(out / f"{v}.png")
        ys, xs = np.where(im[..., 3] > .5)
        im = im[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
        im = resize(im, th)
        g = np.linspace(.50, .36, H_)[:, None, None] * A([1.0, .93, .90])
        bots.append((im, g))
    row0, row1 = [], []
    for t, (im, g) in zip(tops, bots):
        w = max(t.shape[1], im.shape[1] + 24)
        c = np.broadcast_to(g, (H_, w, 3)).copy()
        c0 = c.copy()
        o = (w - t.shape[1]) // 2
        c0[:t.shape[0], o:o + t.shape[1]] = t
        o, y = (w - im.shape[1]) // 2, H_ - th - 14
        al = im[..., 3:]
        c[y:y + th, o:o + im.shape[1]] = c[y:y + th, o:o + im.shape[1]] * (1 - al) + im[..., :3] * al
        row0.append(c0)
        row1.append(c)
    save_png(np.concatenate([np.concatenate(row0, 1), np.concatenate(row1, 1)], 0), out / "ork-vergleich.png")


def contact(out, h=330):
    """Faces (rows 1-3), hair (rows 4-6) and beards (rows 7-9) that were rendered -> koepfe.png, two blocks side by side."""
    rows = [[f"face-{x}-{t}" for t in ("front", "34", "side")] for x in FACES] + [[f"beard-{x}-{t}" for t in ("front", "34", "side")] for x in BEARDS]
    hair = [[f"hair-{x}-{t}" for t in ("front", "34", "side", "back")] for x in HAIRS]
    pic = lambda n: resize(load(out / f"{n}.png")[..., :3], h) if (out / f"{n}.png").exists() else np.full((h, h, 3), .2)  # noqa: E731
    left = np.concatenate([np.concatenate([pic(n) for n in r], 1) for r in rows[:3]], 0)
    mid = np.concatenate([np.concatenate([pic(n) for n in r], 1) for r in hair], 0)
    right = np.concatenate([np.concatenate([pic(n) for n in r], 1) for r in rows[3:]], 0)
    save_png(np.concatenate([left, mid], 1), out / "koepfe.png")
    save_png(right, out / "baerte.png")


# ---------------------------------------------------------------- pose check
def pose_check(rig, meshes, hs, strict=("bent", "crouch", "swing"), limit=.08):
    """Studs one group of pieces cuts into another per pose (depth_inside of every second vertex). In the strict poses the pauldron and the
    shoulder fur (arm parts) must stay under the limit against head and hair, and the collar, in which the neck stub sits at rest already, must not cut in deeper than at rest by more than the limit."""
    mat = lb.material()
    key = lambda n: meshes[n]["key"]  # noqa: E731
    names = [n for n in meshes if key(n)[1] in OUTFIT_OPTS | {"base", "orc_pointed", "orc_m_angry", hs}]
    F = X.dress(rig, meshes, names, ORC_SKIN, hair_rgb(hs), mat)
    pick = lambda fn: [n for n in names if fn(*key(n))]  # noqa: E731
    head = pick(lambda s, o, p, k: p == "Head")
    sets = {"arm armour~head/hair": (pick(lambda s, o, p, k: s == "shoulders" and p.endswith("Arm")), head),
            "collar~head/hair": (pick(lambda s, o, p, k: s == "shoulders" and p == "UpperTorso"), head),
            "fists~torso/legs": (pick(lambda s, o, p, k: s == "body" and p.endswith("Hand")), pick(lambda s, o, p, k: s in ("outfit", "belt", "legs") and not p.endswith("Arm"))),
            "thigh fur~boots": (pick(lambda s, o, p, k: s == "legs" and p.endswith("UpperLeg")), pick(lambda s, o, p, k: s == "footwear")),
            "thighs~tabard/banner": (pick(lambda s, o, p, k: s == "legs" and p.endswith("UpperLeg")), pick(lambda s, o, p, k: s == "outfit" and p.endswith("Torso")))}
    worst, rest = 0.0, 0.0
    for pose, pd in X.POSES.items():
        lb.pose_worn(F, {**STAND_POSE, **pd})
        row = []
        for label, (a_, b_) in sets.items():
            bv = [X.bvh_of(F["objs"][b]) for b in b_]
            d = max(max(X.depth_inside(b, p) for b in bv) for a in a_ for p in X.world_points(F["objs"][a])[::2])
            row.append(f"{label} {max(d, 0):.3f}")
            if label.startswith("collar") and pose == "rest":
                rest = d
            if pose in strict and label.startswith(("arm armour", "collar")):
                worst = max(worst, d - (rest if label.startswith("collar") else 0))
        print(f"POSE [{hs}] {pose}: " + "; ".join(row))
    X.clear(F)
    return worst


def main():
    ap = argparse.ArgumentParser(prog="robelior_orc.py")
    ap.add_argument("--render")
    ap.add_argument("--views", default="all", help="comma list of labels, 'all', or a prefix with *")
    ap.add_argument("--sheet")
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    ap.add_argument("--stats", action="store_true")
    ap.add_argument("--posecheck", action="store_true")
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rig, meshes = build_meshes()
    tri = sum(len(m["f"]) for m in meshes.values())
    worst = max(meshes, key=lambda n: len(meshes[n]["f"]))
    print(f"ORC: {len(meshes)} meshes, {tri} triangles, max {len(meshes[worst]['f'])} ({worst})")
    report(rig, meshes)
    if a.stats:
        for n in sorted(meshes):
            print(f"  {n}: {len(meshes[n]['f'])}")
    if a.posecheck:
        w = {hs: pose_check(rig, meshes, hs) for hs in HAIRS}
        print("POSE worst arm armour~head/hair (collar: change against rest) in bent/crouch/swing (limit .08):", {k: round(v, 3) for k, v in w.items()})
        assert max(w.values()) <= .08, w
    if a.render:
        out = Path(a.render).resolve()
        render(rig, meshes, out, a.views.split(","), a.res, a.samples)
        if a.sheet and all((out / f"{v}.png").exists() for v in ("front", "side", "back")):
            compose(out, a.sheet)
        if any(out.glob("hair-*.png")):
            contact(out)


if __name__ == "__main__":
    main()
