"""Axe knight as pieces of the modular Robelior human kit, after the owner's cardboard figure (photos of 2026-12-30).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/robelior_axe_knight.py -- \\
    [--qa] [--save] [--out DIR] [--render DIR] [--views a,b] [--res N] [--samples N]

The enemy is the base body of the human man (robelior_human.py, the body male human players wear) plus separate pieces. Every piece is modelled on the same
base frame and placed with the same fit spec as the clothes of the kit, so a player can wear each one: ITEMS groups the meshes into the things that can drop
(helmet, cuirass, shoulders, wrist straps, belt, leg armour, shoes, axe). The hairs on the forearms belong to the enemy and are no item.
Names <slot>__axe_knight[_x]__<R15 part>__fixed with the wear slots of the runtime kit. The axe is modelled in final studs with its origin at the grip.
--save writes the .blend (one collection per item, origins at the R15 part centres, the axe at the grip), the spec and the parts file. --out writes the kit GLB
(rest pose, worn coordinates) and the axe GLB (grip at the origin). Own procedural work, deterministic. No upload, no runtime wiring.
"""
import argparse
import importlib.util
import json
import math
import sys
from pathlib import Path

import bpy
import bmesh
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_robelior_kit as X  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_lib as T  # noqa: E402
from toy_lib import A, Block, ball, grid, mirror, plate, sweep  # noqa: E402

REPO, STUD, lb, eh = X.eh.REPO, X.STUD, X.lb, X.eh
ID, OPT = "enemy-axe-knight-v1", "axe_knight"
BLEND, SPEC, PARTS_FILE = f"assets/source/{ID}.blend", f"assets/specs/{ID}.json", "assets/characters/robelior-axe-knight.parts.json"
MAX_ENEMY, MAX_WORN = 62000, 37000                    # triangles of the dressed enemy: body, plain face and every piece (the uploaded bandit figures have about 65000)
FACE = "human_m_neutral"                # the face under the helm
C = dict(hair="#94603F", steel="#8D97A8", steel_hi="#B4BECC", steel_dk="#596273", seam="#20232B", ink="#121318", brass="#D9A23C", brass_hi="#F0C365", cloth="#A5262B", cloth_dk="#741A20",
         leather="#6E4530", leather_dk="#432A1E", pad="#5B4334", trousers="#352B2B", wood="#8A5A34", edge="#DDE3EA", sole="#2C2F38")
# item id -> (item slot, wear slots, what it is)
ITEMS = {
    "helmet": ("helmet", ("headgear",), "Close-fitting steel helm with an angry V-shaped eye and nose slit, breathing slits and free-standing brass wings. Hides hair, beard and ears."),
    "cuirass": ("torso", ("outfit",), "V-shaped cuirass of three curved overlapping plates with a round neck plate, over padded sleeves."),
    "shoulders": ("shoulders", ("shoulders",), "Boxy two-plate shoulder caps with a brass chevron."),
    "wrist_straps": ("bracers", ("bracers",), "Leather straps on the wrists; the forearms stay bare."),
    "belt": ("belt", ("belt",), "Leather belt with a square brass buckle and a split red cloth in front and behind."),
    "leg_armour": ("legs", ("legs", "shins"), "Dark trousers with curved overlapping plates on thighs and shins."),
    "shoes": ("boots", ("footwear",), "Steel shoes with toe caps and dark soles."),
    "axe": ("weapon", ("weapon",), "Long axe with one horned crescent blade, for the right hand."),
}

# item id -> body parts whose skin the item replaces (field replacesBody of the kit manifests): the round knees leave no room for the square skin corners
REPLACES = {"leg_armour": ["LeftUpperLeg", "LeftLowerLeg", "RightUpperLeg", "RightLowerLeg"]}


# ---------------------------------------------------------------- helpers
def lame(block, zb, zt, off, col, rise=0.0, lip=.045, flat=4, arc=3, seam=False):
    """Armour plate wrapped round a block, its lower edge a smile curve: zb in the middle of the front and back, rise higher at the sides."""
    zm = (zb + zt) / 2
    base = block.section(zm, off, arc, flat)
    cx = block.at(zm)[0]
    low = zb + rise * np.clip(np.abs(base[:, 0] - cx) / np.abs(base[:, 0] - cx).max(), 0, 1) ** 2
    rows = []
    for t, dz, o in ((0, 0, -.05), (0, 0, 0), (1, 0, 0)) if seam else ((0, 0, -lip), (0, .012, 0), (.5, 0, 0), (.82, 0, 0), (1, -.03, 0), (1, 0, -lip)):
        rows.append([block.section(q, off + o, arc, flat)[i] for i, q in enumerate(low + (zt - low) * t + dz)])
    g = grid(A(rows), col)
    g.sharp = 50
    return g


def plates(block, rows, cols, off=.03, **k):
    """Overlapping plates from bottom to top, rows (zb, zt, rise): each stands .04 further out and has a dark line under its edge."""
    out = []
    for i, (zb, zt, rise) in enumerate(rows):
        out.append(lame(block, zb, zt, off + .04 * i, cols[i], rise, **k))
        if i:
            out.append(lame(block, zb - .055, zb + .05, off + .04 * i - .012, C["seam"], rise, seam=True, **k))
    return out


def hinge(g, joint, radius, side, corner=.17):
    """Round one end of a limb piece to a cylinder about the joint axis (x), so that it turns in place when the limb bends instead of
    pushing its rim through the neighbouring part. side -1: the part below the joint, +1: above. The radius shrinks towards the left and right edge like the rounded corners of the limb."""
    x = np.abs(g.v[:, 0] - (g.v[:, 0].min() + g.v[:, 0].max()) / 2)
    q = np.clip(x - x.max() + corner, 0, corner)
    radius = radius - corner + np.sqrt(corner ** 2 - q ** 2)
    d = g.v[:, 1:] - A([0.0, joint])
    past = d[:, 1] * side > 0
    n = np.maximum(np.hypot(d[:, 0], d[:, 1]), 1e-9)
    k = np.where(past & (n > radius), radius / n, 1.0)
    g.v[:, 1:] = A([0.0, joint]) + d * k[:, None]
    return g


def joint_ball(g, joint, radius, side, s):
    """Like hinge, but round in every direction: the walk and idle clips also twist the shin by about 40 degrees. Towards the limb the limit widens again.
    s: how R.place stretches the part afterwards (x, y, z); without it the ball becomes an egg."""
    c = A([(g.v[:, 0].min() + g.v[:, 0].max()) / 2, 0.0, joint])
    d = (g.v - c) * s
    n = np.maximum(np.linalg.norm(d, axis=1), 1e-9)
    g.v[:] = c + d / s * np.minimum(1, (radius + 2.0 * np.maximum(-d[:, 2] * side, 0)) / n)[:, None]
    return g


def grow(outline, d):
    """Closed outline moved out by d (mitred, mitres limited)."""
    o = A(outline, float)
    if np.sum(o[:, 0] * np.roll(o[:, 1], -1) - np.roll(o[:, 0], -1) * o[:, 1]) < 0:
        o = o[::-1]
    e = np.roll(o, -1, 0) - o
    n = np.stack([e[:, 1], -e[:, 0]], 1) / np.linalg.norm(e, axis=1)[:, None]
    m = n + np.roll(n, 1, 0)
    return o + 2 * d * m / np.maximum((m * m).sum(1), .9)[:, None]


def fine(c, size=.13):
    """The component with every edge shorter than about size, so that it can be laid on a curved surface."""
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in c.v]
    for q in c.f:
        bm.faces.new([vs[i] for i in q])
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    for _ in range(4):
        long = [e for e in bm.edges if e.calc_length() > size]
        if not long:
            break
        bmesh.ops.subdivide_edges(bm, edges=long, cuts=1)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
    g = T.from_bmesh(bm, "#000000")
    g.c[:] = c.c[0]
    return g


def disc(c, r, col, side, h=.03):
    return ball(c, (r, h, r), col, 8, 5) if side else ball(c, (h, r, r), col, 10, 5)


# ---------------------------------------------------------------- helm
class Helm:
    """Steel shell close round the shared head form: soft crown, slight jaw taper and a keel down the middle of the face. Heights h over the neck joint, form units."""
    LOW, TOP, EDGE, OFF = -.12, None, .58, .085
    RISE, DOME = .24, .66      # the dome stands this much higher over the head than the shell does at the sides; height of its curve

    def __init__(self, hd):
        self.hd, self.TOP = hd, hd.crown - hd.z0 + self.OFF + self.RISE
        self.w, self.d, self.r = hd.w + self.OFF, hd.d + self.OFF, hd.r + .02

    def inset(self, h):
        t = np.clip((np.asarray(h, float) - (self.TOP - self.DOME)) / self.DOME, 0, 1)
        return self.EDGE * (1 - np.sqrt(1 - t * t)) + .075 * np.clip((.42 - h) / .54, 0, 1) ** 1.6

    def keel(self, x, h):
        return .065 * np.clip(1 - np.abs(x) / .42, 0, 1) * np.clip((self.TOP - self.RISE - .28 - h) / .35, 0, 1)

    def ring(self, h, off=0.0, arc=6, flat=7):
        i = float(self.inset(h)) - off
        p = Block([(0, 0, 0, self.w, self.d, self.r)]).section(0, off=-i, arc=arc, flat=flat)
        front = p[:, 1] < 0
        p[front, 1] -= self.keel(p[front, 0], h)
        p[:, 2] = self.hd.z0 + h
        return p

    def y(self, x, h, off=0.0):
        """Front surface at x."""
        i = float(self.inset(h)) - off
        w, d, r = self.w - i, self.d - i, max(self.r - i, .02)
        q = min(max(abs(x) - (w - r), 0.0), r)
        return -(d - r + math.sqrt(r * r - q * q)) - float(self.keel(x, h))

    def x(self, h):
        return self.w - float(self.inset(h))

    def shell(self, col, h0, h1, off=0.0, n=8, bevel=.02):
        """Closed band between two heights; up to the crown it closes in a soft dome."""
        if h1 >= self.TOP:
            hs = np.r_[np.linspace(h0, self.TOP - self.DOME, n), self.TOP - self.DOME * (1 - np.sin(np.linspace(0, 1, 7)[1:] * math.pi / 2 * .985))]
            rows = [self.ring(h0, off - .05)] + [self.ring(h, off) for h in hs]
        else:
            rows = [self.ring(h0, off - .05), self.ring(h0, off - bevel), self.ring(h0 + bevel, off), self.ring(h1 - bevel, off), self.ring(h1, off - bevel), self.ring(h1, off - .05)]
        return grid(A(rows), col)

    def lay(self, comps, off):
        out = [fine(c) for c in comps]
        for c in out:
            c.v[:, 1] += [self.y(x, z - self.hd.z0) - off for x, z in c.v[:, [0, 2]]]
        return out


def helmet(kit, f):
    hd = R.head_form(f)
    H, z = Helm(hd), hd.z0
    shell = [H.shell(C["steel"], H.LOW, H.TOP), H.shell(C["steel_dk"], H.LOW - .03, H.LOW + .10, .028), H.shell(C["brass"], H.LOW + .10, H.LOW + .145, .020, bevel=.012)]
    # low crest over the crown, from the brow to the nape
    line = []
    for h in np.linspace(1.04, H.TOP, 10)[:-1]:
        line.append((0, H.y(0, h), z + h))
    back = [(0, -(p[1] + float(H.keel(0, p[2] - z))), p[2]) for p in line[::-1]]
    path = A([*line, (0, 0, z + H.TOP), *back])
    t = np.gradient(path[:, 1:], axis=0)
    t /= np.linalg.norm(t, axis=1)[:, None]
    shell.append(sweep(path, .055, .045, np.stack([0 * t[:, 0], -t[:, 1], t[:, 0]], 1), C["steel_dk"], 6, 26, 3.0, ends=.05))
    # visor
    e = z + .60
    half = [(0, .02), (.10, .04), (.23, .11), (.43, .20), (.455, .13), (.385, -.015), (.23, -.095), (.072, -.115), (.050, -.50), (0, -.52)]
    slit = [(x, q + e) for x, q in [*half, *[(-x, q) for x, q in half[::-1] if x > 0]]]
    visor = [plate([grow(slit, .055), slit], .036, .016, C["steel_hi"], 1), plate([grow(slit, .02)], .014, .005, C["ink"], 0)]
    for s in (-1, 1):
        for x, h in ((.20, -.31), (.32, -.23)):
            visor.append(plate([[(s * x + dx, e + h + dz) for dx, dz in ((-.024, -.07), (.024, -.07), (.024, .07), (-.024, .07))]], .014, .005, C["ink"], 0))
    visor = H.lay(visor, .006)
    # wings: separate thick feathers fanning back and up from a round boss, standing clear of the helm
    left = []
    root = A([H.x(.62) + .085, -.02, z + .62])
    left += [disc((H.x(.62) + .02, -.02, z + .62), .125, C["steel_dk"], 0, .05), disc((H.x(.62) + .075, -.02, z + .62), .095, C["brass"], 0, .045), disc((H.x(.62) + .12, -.02, z + .62), .04, C["brass_hi"], 0, .025)]
    for k, (ang, length, width) in enumerate(((66, .70, .085), (44, .66, .088), (22, .56, .085), (0, .44, .075))):
        a = math.radians(ang)
        d = A([0, math.cos(a), math.sin(a)])
        up = A([0, -math.sin(a), math.cos(a)])
        p = [root + d * length * q + up * .05 * math.sin(math.pi * q) + A([.02 * k + .20 * length * q ** 1.4, 0, 0]) for q in (.03, .30, .55, .80, 1.0)]
        blade = lambda q, w=width: w * (np.clip(q / .25, .45, 1)) * np.sqrt(np.clip(1 - q ** 3.2, .004, 1))  # noqa: E731
        left.append(sweep(p, blade, .030, (1, -.25, 0), C["brass"] if k % 2 else C["brass_hi"], 8, 10, 2.6, ridge=.45))
    parts = {"axe_knight": shell, "axe_knight_visor": visor, "axe_knight_wings": left + mirror(left)}
    for opt, comps in parts.items():
        for c in comps:
            c.v = c.v / hd.scale
        kit.put("headgear", opt, "Head", "fixed", comps)


# ---------------------------------------------------------------- body armour
def cuirass(kit, f):
    b, w, z0 = f.torso, f.w, f.z0
    top = w + 1.62
    out = [b.solid(C["pad"], bevel=.05, top=.16, m=3, arc=4, flat=2, seg=2)]
    out += plates(b, [(w - .06, w + .80, 0), (w + .36, w + 1.25, .17), (w + .92, top, .17)], (C["steel"], C["steel"], C["steel_hi"]))
    for side in (-1, 1):
        t = np.linspace(math.pi, 2 * math.pi, 13)
        q = [(.46 * math.cos(a), top - .10 + .36 * math.sin(a)) for a in t]
        y = lambda x, z: float(b.y(x, z, side)) + side * .125  # noqa: E731
        g = fine(plate([q], .04, .015, C["steel_dk"], 1), .2)
        if side > 0:
            g.v[:, :2] *= -1
        g.v[:, 1] += [y(x, z) - side * .02 for x, z in g.v[:, [0, 2]]]
        out += [g, sweep([(x * 1.04, y(x, z), z) for x, z in q], .034, .034, (0, side, 0), C["brass"], 6, 20, 2.4)]
        for s in (-1, 1):
            for x, z, o in ((.72, w + 1.18, .115), (.70, w + .68, .075)):
                out.append(ball((s * x, float(b.y(s * x, z, side)) + side * o, z), (.036, .028, .036), C["brass"], 8, 5))
    ring = np.radians(np.linspace(0, 360, 20, endpoint=False))
    out.append(sweep(np.stack([.52 * np.sin(ring), -.40 * np.cos(ring), 0 * ring + z0 - .03], 1), .10, .10, (0, 0, 1), C["leather_dk"], 6, 20, 2.6, True))
    kit.put("outfit", OPT, "UpperTorso", "fixed", out)
    kit.lr("outfit", OPT, "UpperArm", "fixed", [hinge(f.uarm.solid(C["pad"], f.el - .36, off=.02, bevel=.10, top=.12, m=6, arc=4, flat=1, seg=3), f.el, .365, -1)])


def shoulders(kit, f):
    xa, sh = f.xa + .075, f.sh
    b = Block([(sh - .56, xa + .01, 0, .385, .42, .15), (sh + .0, xa, 0, .39, .44, .17), (sh + .26, xa - .0, 0, .34, .38, .19)])
    out = [lame(b, sh - .56, sh, 0, C["steel"], 0), lame(b, sh - .315, sh - .20, .028, C["seam"], .10, seam=True),
           lame(b, sh - .26, sh - .02, .04, C["steel_hi"], .10), b.solid(C["steel_hi"], sh - .10, sh + .28, off=.04, bevel=.03, top=.17, m=2, arc=4, flat=3, seg=3)]
    for side in (-1, 1):
        out.append(sweep([(x, side * (.44 + .045), z) for x, z in ((xa - .15, sh + .05), (xa, sh - .08), (xa + .15, sh + .05))], .032, .026, (0, side, 0), C["brass"], 6, 9, 3.0))
    kit.lr("shoulders", OPT, "UpperArm", "fixed", out)


def wrist_straps(kit, f):
    wr = f.wr
    kit.lr("bracers", OPT, "LowerArm", "fixed", [f.larm.solid(C["leather"], wr + .02, wr + .20, off=.035, bevel=.025, m=2, arc=3, flat=1, seg=1),
                                                  f.larm.solid(C["leather_dk"], wr + .09, wr + .13, off=.050, bevel=.012, m=2, arc=3, flat=1, seg=1)])


def arm_hair(kit, f):
    """Bent hairs between a few curls, as drawn on the cardboard; they stay on the enemy."""
    xa, wr = f.xa, f.wr
    rows = ((-.15, .28, .4, .07, .35), (.02, .31, 2.6, .045, .80), (.14, .38, 4.0, .08, .30), (-.08, .46, 5.2, .08, .33), (.09, .53, .9, .05, .85), (-.15, .60, 3.4, .045, .75), (.14, .64, 1.7, .07, .32))
    out = []
    for face in range(3):
        for k, (x, h, turn, size, share) in enumerate(rows):
            t = np.linspace(0, 2 * math.pi * share, 5 if share < .5 else 7) + turn + face * (1.1 + .5 * k)
            u, q = x + size * np.cos(t), wr + h + .03 * math.sin(3 * face + k) + size * .85 * np.sin(t)
            _cx, _cy, hx, hy, _r = f.larm.at(wr + h)
            hx, hy = hx + R.SKIN_OFF + .003, hy + R.SKIN_OFF + .003
            pts = {0: [(xa + a, -hy, c) for a, c in zip(u, q)], 1: [(xa + hx, a, c) for a, c in zip(u, q)], 2: [(xa - a, hy, c) for a, c in zip(u, q)]}[face]
            out.append(sweep(pts, .009, .009, ((0, -1, 0), (1, 0, 0), (0, 1, 0))[face], C["hair"], 3, len(pts), 2.0))
    kit.lr("body", "axe_knight_armhair", "LowerArm", "fixed", out)


def belt(kit, f):
    bz, hp = f.w - .02, f.hp
    b = Block([(bz - .16, 0, 0, .96, .62, .20), (bz + .16, 0, 0, .96, .62, .20)])
    sq = lambda r: [(-r, bz - r), (r, bz - r), (r, bz + r), (-r, bz + r)]  # noqa: E731
    buckle = [plate([sq(.22), sq(.11)], .05, .02, C["brass"], 1), plate([sq(.13)], .02, .006, C["leather_dk"], 0)]
    for g in buckle:
        g.v[:, 1] += -.645
    kit.put("belt", OPT, "LowerTorso", "fixed", [b.solid(C["leather"], bevel=.035, m=2, arc=4, flat=2, seg=2), *buckle])
    # the cloth is split in the middle and hangs on the thighs, so it turns with the legs like the tabard of the lion knight
    top, bot = bz - .08, hp - .46
    out = []
    for side in (-1, 1):
        for o, y, c in (([(.012, top), (.27, top), (.29, bot + .17), (.012, bot)], .555, C["cloth_dk"]), ([(.012, top), (.20, top), (.215, bot + .215), (.012, bot + .10)], .580, C["cloth"])):
            g = plate([o], .028, .012, c, 1)
            if side > 0:
                g.v[:, 1] *= -1
                g.f = [q[::-1] for q in g.f]
            g.v[:, 1] += side * y
            out.append(g)
    kit.lr("belt", OPT, "UpperLeg", "fixed", out)


def leg_armour(kit, f):
    kn, hp, an = f.kn, f.hp, f.an
    su, sl = (A([f.worn.s[p][i] / f.rig.s[p][i] for i in (0, 2, 1)]) for p in ("LeftUpperLeg", "LeftLowerLeg"))
    kit.put("legs", OPT, "LowerTorso", "fixed", [f.pelvis.solid(C["trousers"], bevel=.10, top=.03, m=2, arc=4, flat=1, seg=2)])
    kit.lr("legs", OPT, "UpperLeg", "fixed", [joint_ball(f.uleg.solid(C["trousers"], kn - .37 / su[2], off=-.03, bevel=.10, top=.10, m=6, arc=4, flat=1, seg=2), kn, .375, -1, su), *plates(f.uleg, [(kn + .10, kn + .52, 0), (kn + .33, hp + .10, .09)], (C["steel"], C["steel_hi"]), flat=3)])
    kit.lr("legs", OPT, "LowerLeg", "fixed", [joint_ball(f.lleg.solid(C["trousers"], None, kn + .35 / sl[2], off=-.03, bevel=.05, top=.10, m=6, arc=4, flat=1, seg=2), kn, .36, 1, sl)])
    kit.lr("shins", OPT, "LowerLeg", "fixed", plates(f.lleg, [(an + .10, an + .50, 0), (an + .33, kn + .06, .09)], (C["steel"], C["steel_hi"]), flat=3))


def shoes(kit, f):
    fx = f.fx
    kit.lr("footwear", OPT, "Foot", "fixed", [
        f.sole.solid(C["sole"], bevel=.03, m=2, arc=4, flat=1, seg=2), f.upper.solid(C["steel_dk"], bevel=.02, top=.15, m=4, arc=6, flat=4, seg=5), f.ankle.solid(C["steel_dk"], bevel=.03, m=2, arc=4, flat=1, seg=2),
        Block([(.13, fx, -.62, .495, .285, .22), (.485, fx, -.585, .478, .27, .22)]).solid(C["steel"], bevel=.02, top=.15, m=2, arc=5, flat=1, seg=4)])
    kit.lr("footwear", OPT, "LowerLeg", "fixed", [f.lleg.solid(C["leather_dk"], f.an - .07, f.an + .16, off=.085, bevel=.03, m=2, arc=4, flat=1, seg=1)])


# ---------------------------------------------------------------- axe (final studs, grip at the origin)
def axe_parts():
    """Rest pose of the hand: haft forward (-Y), blade down (-Z). s: along the haft from the fist to the head, e: towards the edge, t: across."""
    at = lambda s, e=0.0, t=0.0: (t, -s, -e)  # noqa: E731
    out = [sweep([at(-1.25, .05), at(-.60, .01), at(.4), at(1.6), at(2.90)], .080, .100, (0, 0, 1), C["wood"], 8, 14, 2.6)]
    out += [sweep([at(a), at((a + b) / 2), at(b)], .100, .120, (0, 0, 1), c, 8, 5, 2.6, ends=.12) for a, b, c in
            ((-.60, .60, C["leather_dk"]), (1.50, 1.67, C["brass"]), (1.96, 2.68, C["steel_dk"]), (2.74, 2.94, C["brass"]))]
    out += [sweep([at(a, .01), at(a + .04, .01), at(a + .08, .01)], .114, .134, (0, 0, 1), C["leather"], 8, 4, 2.6) for a in (-.58, -.42, .36, .50)]
    out.append(sweep([at(-1.37, .055), at(-1.28, .052), at(-1.15, .045)], .108, .128, (0, 0, 1), C["steel_dk"], 8, 6, 2.6, ends=.2))
    outer = [(.56, 1.00), (.84, .74), (1.05, .38), (1.13, .02), (1.09, -.34), (.93, -.68), (.67, -.96), (.34, -1.12)]
    inner = [(.50, -.84), (.56, -.62), (.48, -.38), (.30, -.25), (.05, -.25), (.05, .22), (.27, .22), (.41, .32), (.50, .52), (.50, .76)]
    arc = [tuple(q) for q in T.curve(outer, 21)]
    move = lambda k: [(e + k * math.sin(math.pi * i / 20) ** .7, s) for i, (e, s) in enumerate(arc)]  # noqa: E731
    for o, d, bev, c in (([*arc, *inner], .070, .026, C["steel"]), ([*move(.11), *move(-.13)[::-1]], .040, .034, C["edge"])):
        p = plate([[(e * .96, s * .96) for e, s in o]], d, bev, c, 1)
        e, t, s = p.v.T.copy()
        p.v = np.stack([t, -(2.32 + s), -e], 1)
        out.append(p.outward())
    for t in (-1, 1):
        out += [ball(at(2.32 + s, .29, t * .070), (.03, .05, .05), C["brass"], 8, 5) for s in (-.12, .12)]
    return out


def grip(rig):
    g = R.FIT["grip"]["rightHandCentreStuds"]                     # Roblox axes: x is mirrored in Blender
    return A(rig.centre["RightHand"][:]) + A([-g[0], g[2], g[1]])


# ---------------------------------------------------------------- assembly
def build():
    """(rig, {name: mesh} of body, faces, hair and all pieces, {item: [mesh names]})"""
    base, rig = R.base_rig(), R.Rig(R.fit_scales("human"))
    f = R.Frame(base, rig)
    kit = R.Kit()
    for fn in (helmet, cuirass, shoulders, wrist_straps, arm_hair, belt, leg_armour, shoes):
        fn(kit, f)
    own = X.bake_kit(kit, base, rig)
    k2 = R.Kit()
    comps = axe_parts()
    for c in comps:
        c.v = c.v + grip(rig)
    k2.put("weapon", OPT, "RightHand", "fixed", comps)
    own.update(X.bake_kit(k2, rig, rig))
    items = {i: sorted(n for n, m in own.items() if m["key"][0] in wear) for i, (_s, wear, _d) in ITEMS.items()}
    named = [n for v in items.values() for n in v]
    assert len(named) == len(set(named)) and set(own) - set(named) == {n for n in own if "armhair" in n}, "a mesh is in no item or in two"
    base_meshes = X.bake_kit(R.build_base(f), base, rig)
    assert not set(base_meshes) & set(own)
    return rig, base_meshes, own, items


def enemy_names(base, own):
    return sorted([n for n, m in base.items() if m["key"][:2] in (("body", "base"), ("face", FACE))] + list(own))


def worn_enemy(base, own):
    """The enemy as the game loads it (src/server/EnemyRigBuilder.luau): one mesh body__axe_knight__<part>__fixed per R15 part and the axe, colours final, and only the
    skin that can be seen (hands, forearms). The armour is closed, so the body, face and underwear under it are left out."""
    skin = np.array(X.tone_rgb("human_light")["skin"], float) / 255
    seen = {n: m for n, m in base.items() if m["key"][:2] == ("body", "base") and m["key"][3] == "skin" and m["key"][2].endswith(("Hand", "LowerArm"))}
    out = {}
    for part in eh.PARTS:
        v, f, c, loops, off = [], [], [], [], 0
        for _n, m in sorted({**seen, **own}.items()):
            if m["key"][2] == part and m["key"][0] != "weapon":
                v.append(m["v"])
                f.append(np.asarray(m["f"]) + off)
                loops.append(np.asarray(m["loops"]))
                c.append(X.stored_colour(m) * (skin if m["key"][3] == "skin" else 1))
                off += len(m["v"])
        key = ("body", OPT, part, "fixed")
        out["__".join(key)] = {"key": key, "v": np.vstack(v), "f": np.vstack(f), "c": np.vstack(c), "loops": np.vstack(loops)}
    out.update({n: m for n, m in own.items() if m["key"][0] == "weapon"})    # its own mesh: the hand mesh must stay centred on the hand
    assert len(out) == 16 and tris(out, out) <= MAX_WORN, ("enemy file over budget", {k: len(m["f"]) for k, m in out.items()})
    return out


def tris(meshes, names):
    return sum(len(meshes[n]["f"]) for n in names)


# ---------------------------------------------------------------- checks
def qa(rig, base, own):
    """The enclosure check of the kit exporter on these pieces, and the shoulders against the helm in every pose of the kit.
    The bare hands and forearms are left out: they are not dressed, only the wrist strap and the end of the sleeve overlap them at rest; so is the skin that the leg armour replaces."""
    allm = {**{n: m for n, m in base.items() if m["key"][:2] == ("body", "base") and not m["key"][2].endswith(("Hand", "LowerArm")) and m["key"][2] not in REPLACES["leg_armour"]}, **{n: m for n, m in own.items() if m["key"][0] != "body"}}
    report, mat = [], lb.material()
    problems = X.qa(rig, allm, X.tone_rgb("human_light")["skin"], (60, 40, 30), mat, report)
    names = [n for n, m in {**base, **own}.items() if m["key"][:2] == ("face", FACE) or m["key"][0] in ("headgear", "shoulders", "outfit")]
    F = X.dress(rig, {**base, **own}, names, (255,) * 3, (255,) * 3, mat)
    of = lambda *s: [n for n in own if own[n]["key"][0] in s]  # noqa: E731
    head = [n for n in names if n.startswith("face")]
    for pose in X.POSES:
        lb.pose_worn(F, X.POSES[pose])
        solid = [X.Solid(F["objs"][n]) for n in of("headgear")]
        deep = max(max(s.depth(p) for s in solid) for n in of("shoulders") for p in X.world_points(F["objs"][n])[::3])
        report.append(f"CLASH {pose}: shoulders in helm {max(deep, 0):.3f} studs")
        if deep > .08:
            problems.append(f"{pose}: shoulders cut into the helm by {deep:.3f}")
    lb.pose_worn(F, {})                                           # puts the lowest vertex of the dressed meshes on z = 0
    low = min(({**base, **own})[n]["v"][:, 2].min() for n in names)
    shell = X.Solid(F["objs"]["headgear__axe_knight__Head__fixed"])
    out = [-shell.depth(p) for n in head for p in X.world_points(F["objs"][n]) if p[2] / STUD > rig.pivot["Head"].z - low + .02]
    report.append(f"HELM: face stands at most {max(out):.3f} studs out of the shell (negative: inside)")
    if max(out) > 0:
        problems.append("the face pokes through the helm")
    X.clear(F)
    print("\n".join(report))
    assert not problems, problems


# ---------------------------------------------------------------- files
def save_blend(rig, base, own, items):
    spec = importlib.util.spec_from_file_location("eldoria_gen_common", REPO / "tools/gen/common.py")
    G = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(G)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = lb.material()
    skin = np.array(X.tone_rgb("human_light")["skin"], float) / 255
    groups = {"Enemy body": [n for n in enemy_names(base, own) if n not in {q for v in items.values() for q in v}], **{f"Item {i}": v for i, v in items.items()}}
    allm = {**base, **own}
    for g, names in groups.items():
        col = bpy.data.collections.new(g)
        bpy.context.scene.collection.children.link(col)
        for n in names:
            m = allm[n]
            c = grip(rig) if m["key"][0] == "weapon" else A(rig.centre[m["key"][2]][:])
            me = bpy.data.meshes.new(n)
            me.from_pydata(((m["v"] - c) * STUD).tolist(), [], m["f"].tolist())
            me.polygons.foreach_set("use_smooth", np.ones(len(m["f"]), bool))
            me.normals_split_custom_set(m["loops"].tolist())
            for name, arr in (("Color", np.vectorize(X.linear)(X.stored_colour(m) * (skin if m["key"][3] == "skin" else 1))), (eh.ATTR, X.stored_colour(m))):
                a = np.ones((m["f"].size, 4), np.float32)
                a[:, :3] = arr[m["f"].reshape(-1)]
                me.color_attributes.new(name, "FLOAT_COLOR", "CORNER").data.foreach_set("color", a.reshape(-1))
            me.color_attributes.active_color_index = me.color_attributes.render_color_index = 0
            me.materials.append(mat)
            o = bpy.data.objects.new(n, me)
            o.location = tuple(c * STUD)
            col.objects.link(o)
    bpy.context.preferences.filepaths.save_version = 0
    G.save_blend(REPO / BLEND)
    assert not G.scan_blend_for_absolute_paths(REPO / BLEND)


def write_data(rig, base, own, items):
    names = enemy_names(base, own)
    allm = {**base, **own}
    rows = [{"name": n, "item": next((i for i, v in items.items() if n in v), None), "r15Part": m["key"][2], "wearSlot": m["key"][0], "triangles": len(m["f"]), "sizeStuds": X.part_info(rig, m, n)["size"]} for n, m in sorted(own.items())]
    top = max(m["v"][:, 2].max() for m in own.values())
    worn = worn_enemy(base, own)
    rob = lambda p: [round(float(q), 4) + 0.0 for q in (-p[0], p[2], p[1])]  # noqa: E731  Blender (front -Y, left +X) -> Roblox (front -Z, right +X)
    lo, hi = np.vstack([allm[n]["v"] for n in names]).min(0), np.vstack([allm[n]["v"] for n in names]).max(0)
    spec = {
        "id": ID, "category": "character-body",
        "description": "Enemy knight with an axe after the owner's cardboard figure, built from pieces of the modular Robelior human kit: base body of the human man plus helmet, cuirass, shoulders, wrist straps, "
                       "belt with red cloth, leg armour, shoes and axe as separate items that fit the male human player.",
        "status": "uploaded 2026-12-30 (enemy model, armour kit, axe; ids in assets/catalog/roblox-asset-ids.md); the enemy is wired behind EldoriaEnemyRigs (default off), its rig and clips were viewed in a throwaway Studio place, not playtested; the pieces have no item definitions and no loot entries",
        "source": BLEND, "generator": "tools/gen/characters/robelior_axe_knight.py (+ robelior_human.py, robelior_head.py, export_robelior_kit.py, toy_lib.py; fit spec assets/characters/robelior-fit.json)",
        "provenance": "procedural, own work; the design is the owner's own hand-made cardboard figure, looked at on four photos. Nothing was traced or projected, and the photos are not part of the repository.",
        "license": "project licence (see LICENSE); no third-party content",
        "referenceRig": "assets/specs/r15-reference-rig.json", "forwardAxisBlender": "-Y", "meshOrigin": "R15 part centre (rest pose) in the .blend; the axe at the right grip point",
        "units": {"blender": "metre", "studM": STUD}, "baseBody": "robelior-human-m-v1", "face": FACE,
        "heightStuds": round(float(rig.centre["Head"].z + rig.size("Head")[1] / 2), 3), "figureHeightStuds": round(float(top), 3), "restExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]],
        "partScales": {p: list(rig.s[p]) for p in eh.PARTS}, "maxTriangles": MAX_ENEMY, "triangles": tris(allm, names), "pieceTriangles": tris(own, own),
        "collision": "none defined (visual parts only); use the standard R15 hit boxes",
        "presets": [{"id": "axe_knight_common", "role": "guard", "tier": "Common", "triangles": tris(worn, worn), "meshCount": len(worn), "maxTriangles": MAX_WORN}],
        "jointPivotsStuds": {p: rob(q) for p, q in rig.pivot.items()}, "partCentresStuds": {p: rob(q) for p, q in rig.centre.items()}, "r15Parts": list(eh.PARTS),
        "weaponNote": "the axe is a mesh of the model on RightHand; the game attaches none (no entry for template AxeKnight in src/server/EnemyWeapons.luau)",
        "items": {i: {"slot": ITEMS[i][0], "wearSlots": list(ITEMS[i][1]), "triangles": tris(own, v), "meshes": v} for i, v in items.items()}, "meshes": rows,
    }
    dump = lambda rel, d, ind: (REPO / rel).write_text(json.dumps(d, indent=ind) + "\n", encoding="utf-8", newline="\n")  # noqa: E731
    dump(SPEC, spec, 2)
    none = {"state": "none"}
    KIT_ID, AXE_ID = "120995112256925", "85942232282503"                       # one Model with all armour meshes, one with the axe
    ev = "Built in Blender and reviewed on renders by the Claude worker on 2026-12-30 (not by the owner)."
    dump(PARTS_FILE, {"generatedBy": "tools/gen/characters/robelior_axe_knight.py --save", "kit": "robelior-kit", "maxTriangles": MAX_ENEMY, "owners": ["enemies"],
                      "states": {"blender": ["none", "in-progress", "done"], "uploaded": ["none", "done"], "usable": ["none", "done"]},
                      "parts": [{"id": f"{slot}.{OPT}", "item": i, "slot": slot, "wearSlots": list(wear), "fits": ["human"], "fitting": {"human": "Built on the fit spec of the human man; other races and the human woman need their own fit."},
                                 "note": note, "replacesBody": REPLACES.get(i, []), "owner": "enemies", "meshes": items[i], "states": {"blender": {"state": "done", "blend": BLEND, "evidence": ev}, "uploaded": {"state": "done", "assetId": AXE_ID if i == "axe" else KIT_ID, "evidence": "Model upload 2026-12-30, moderation Approved."}, "usable": none}} for i, (slot, wear, note) in ITEMS.items()]}, 1)


def write_glbs(rig, base, own, out):
    out.mkdir(parents=True, exist_ok=True)
    allm = {**base, **own}
    sets = {"kit_robelior_axe_knight.glb": [n for n in own if own[n]["key"][0] != "weapon"], "figure_robelior_axe_knight.glb": enemy_names(base, own), "weapon_axe_knight_axe.glb": [n for n in own if own[n]["key"][0] == "weapon"]}
    worn = worn_enemy(base, own)
    allm.update(worn)
    sets["enemy-axe_knight_common-v4.glb"] = list(worn)
    for file, names in sets.items():
        bpy.ops.wm.read_factory_settings(use_empty=True)
        objs = []
        for n in sorted(names):
            m = dict(allm[n])
            if file.startswith("weapon"):
                m["v"] = m["v"] - grip(rig)
            if file.startswith("figure") and m["key"][3] == "skin":
                m = {**m, "key": (*m["key"][:3], "fixed"), "c": X.stored_colour(m) * np.array(X.tone_rgb("human_light")["skin"]) / 255}
            if file.startswith("enemy"):
                m["v"] = np.asarray(m["v"]) / STUD                  # export_object writes metres; EnemyRigBuilder expects 1 unit = 1 stud
            objs.append(X.export_object(n, m))
        eh.write_glb(out / file, objs)
        eh.check_glb(out / file, {n: len(allm[n]["f"]) for n in names})
        print("GLB", file, len(names), "meshes", tris(allm, names), "triangles")


# ---------------------------------------------------------------- pictures
STAND = {**X.BASE_POSE, "LeftUpperLeg": (0, -2, 0), "RightUpperLeg": (0, -2, 0), "RightUpperArm": (-14, -9, 0), "RightLowerArm": (-42, 0, 0), "LeftUpperArm": (4, -11, 0), "LeftLowerArm": (-24, 0, 0)}
VIEWS = {"front": (0, 5), "left": (90, 5), "right": (-90, 5), "back": (180, 5), "three-quarter": (-36, 8), "three-quarter-left": (36, 8)}


def render(rig, base, own, items, out, views, res, samples):
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    allm = {**base, **own}
    skin = X.tone_rgb("human_light")["skin"]
    hair = X.hair_rgb("human_m_blond_messy")
    full, h = enemy_names(base, own), 5.8 * STUD
    pick = lambda *keys: [n for n, m in base.items() if m["key"][:2] in keys]  # noqa: E731
    body = pick(("body", "base"))
    armour = [n for n in own if own[n]["key"][0] not in ("body", "weapon", "headgear")]
    scenes = {v: (full, a) for v, a in VIEWS.items()}
    scenes["bare"] = ([n for n in full if n in base or "armhair" in n], (36, 8))
    bare = [n for n in body if base[n]["key"][2] not in REPLACES["leg_armour"]]
    scenes["player"] = (bare + pick(("face", "human_m_smile"), ("ears", "standard"), ("hairstyle", "human_m_blond_messy")) + armour + items["axe"], (36, 8))
    scenes["player-helm"] = (body + pick(("face", "human_m_smile")) + items["helmet"], (36, 8))
    twist = {f"twist-{b}": {"RightUpperLeg": (-b * .6, 0, 0), "RightLowerLeg": (b, 0, -40), "LeftUpperLeg": (-b * .6, 0, 0), "LeftLowerLeg": (b, 0, 40)} for b in (20, 80)}   # the clips twist the shin
    table = {**X.POSES, **twist}
    poses = {f"pose-{k}": k for k in table if k != "rest"}
    scenes.update({k: ("worn", (52, 6)) for k in poses})
    scenes.update({"worn": ("worn", (36, 8)), "worn-back": ("worn", (150, 8))})
    for v in views:
        if v == "helm":
            F = X.dress(rig, allm, items["helmet"], skin, hair, mat)
            c = float(rig.centre["Head"].z) * STUD
            for label, az in (("helm-34", 36), ("helm-front", 0), ("helm-side", 90), ("helm-back", 150)):
                lb.shot(cam, tt, out / f"{label}.png", (0, 0, c), 1.9, az, 8, 85, (res, res))
            X.clear(F)
        elif v == "items":
            spots = {"helmet": (-4.9, 3.5, 0), "cuirass": (-1.2, 3.2, 0), "shoulders": (2.4, 3.6, .95), "wrist_straps": (2.4, 2.6, 1.0), "belt": (-4.9, 1.0, 0), "leg_armour": (-1.2, .1, 0), "shoes": (2.4, .1, 0), "axe": (5.0, .3, 0)}   # x, z, how far a pair moves together
            objs = []
            for i, ns in items.items():
                F = X.dress(rig, allm, ns, skin, hair, mat)
                P = np.vstack([own[n]["v"] for n in ns])
                mid = (P.min(0) + P.max(0)) / 2
                x, z, close = spots[i]
                for n, o in F["objs"].items():
                    if i == "axe":                                # stand the axe up, blade to the side
                        o.data.vertices.foreach_set("co", (np.stack([-(own[ns[0]]["v"] - mid)[:, 2] * .8, (own[ns[0]]["v"] - mid)[:, 0], -(own[ns[0]]["v"] - mid)[:, 1] * .8], 1) * STUD).astype(np.float32).reshape(-1))
                        o.data.update()
                        o.location = (x * STUD, 0, 2.4 * STUD)
                    else:
                        half = (P.max(0) - P.min(0))[2] / 2
                        pull = close if "__Right" in n else -close
                        o.location = tuple((A([x + pull, 0, z + half]) - mid) * STUD)
                objs.append(F)
            lb.shot(cam, tt, out / "items.png", (.15 * STUD, 0, 2.6 * STUD), 34 * STUD, 0, 9, 85, (int(res * 1.6), res))
            for F in objs:
                X.clear(F)
        else:
            ns, (az, el) = scenes[v]
            if ns == "worn":
                allm.update(worn_enemy(base, own))
                ns = [n for n in allm if n.startswith("body__axe_knight__") or n.startswith("weapon__")]
            F = X.dress(rig, allm, ns, skin, hair, mat)
            lb.pose_worn(F, table[poses[v]] if v in poses else STAND)
            lb.shot(cam, tt, out / f"{v}.png", (0, 0, h * .5), h * 3.5, az, el, 85, (int(res * 1.12), res))
            X.clear(F)


def main():
    ap = argparse.ArgumentParser(prog="robelior_axe_knight.py")
    for k in ("--qa", "--save"):
        ap.add_argument(k, action="store_true")
    ap.add_argument("--out")
    ap.add_argument("--render")
    ap.add_argument("--views", default="front,left,right,back,three-quarter-left,items,helm,bare,player")
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=24)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rig, base, own, items = build()
    names = enemy_names(base, own)
    n = tris({**base, **own}, names)
    print(f"AXE KNIGHT: enemy {len(names)} meshes, {n} triangles; items " + ", ".join(f"{i} {tris(own, v)}" for i, v in items.items()))
    assert n <= MAX_ENEMY and max(map(len, own)) <= 63 and all(len(m["f"]) < X.MAX_TRIANGLES for m in own.values()), "over budget"
    if a.qa:
        qa(rig, base, own)
    if a.save:
        save_blend(rig, base, own, items)
        write_data(rig, base, own, items)
    if a.out:
        write_glbs(rig, base, own, Path(a.out).resolve())
    if a.render:
        render(rig, base, own, items, Path(a.render).resolve(), a.views.split(","), a.res, a.samples)


if __name__ == "__main__":
    main()
