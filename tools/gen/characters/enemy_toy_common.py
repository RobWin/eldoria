"""Shared blocky "toy" R15 body, gear builders and command line of the toy enemies (goblin, kobold, zombie, skeleton archer).

Import only AFTER EC.load_deps(argv) (it puts the pinned modules of commit aceea9a9 on sys.path). Everything is built in final studs on the Frame of the
own rig R.Rig(SCALES); no mesh is scaled afterwards. All meshes are kind "fixed" (the exporter accepts no tinted kind for these families), rigid per R15 part,
slot__option__Part__fixed. The pinned robelior_human.body() is therefore not used (it emits "skin"); Frame, Kit and fist() are. Own procedural work, deterministic.

Head: the common head of the player races (commit f27af97b, robelior_head.Form, no nose, flat features) from the second pinned root builds/robelior-deps/f27af97b-head, as
enemy_orc_warrior.py does it (own copy of HEAD_BLOBS and import_shared_head; recorded as spec field sharedHead). It is modelled on R.base_rig(), moved onto the own rig
with R.place and then lifted so that its crown is the head-top target. Head features and gear follow its surface (Figure.hy / hx / hz / ring / normal).
"""
import argparse
import copy
import importlib.util
import json
import math
import sys
from pathlib import Path

import numpy as np
import robelior_human as R
import lowpoly_body as LB
import toy_lib as T
from toy_lib import A, Block, ball, box, plate, sweep

import enemy_common as EC

MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = 8000, 16000
SLOT_ORDER = ["body", "head", "ears", "hair", "eyes", "face", "hood", "goggles", "torso", "mantle", "cape", "shoulders", "bracers", "belt", "tasset", "accessory", "boots", "horns", "crown"]
MANDATORY = ("body", "head", "face")
# Part scales (w, h, d) before the heights are fitted to the head-top target: big head, short legs, chunky limbs.
BASE_SCALES = {"Head": (1.15, 1.15, 1.1), "UpperTorso": (.85, .95, .9), "LowerTorso": (.9, .9, .9), "UpperArm": (.85, .9, .85), "LowerArm": (.85, .85, .85),
               "Hand": (.85, 1.6, .85), "UpperLeg": (.9, .65, .9), "LowerLeg": (.9, .75, .9), "Foot": (.95, 1.2, 1.0)}
STAND_POSE_ARMS = (3, -3, 0)

# Second pinned root: the common head of the races session (local commit f27af97b); copy of the table and loader in enemy_orc_warrior.py.
HEAD_COMMIT = "f27af97b"
HEAD_DEFAULT = EC.REPO / "builds" / "robelior-deps" / (HEAD_COMMIT + "-head")
HEAD_HOWTO = (f"git archive {HEAD_COMMIT} -- tools/gen/characters/robelior_head.py assets/characters/robelior-fit.json"
              f" | tar -x -C builds/robelior-deps/{HEAD_COMMIT}-head")
HEAD_BLOBS = {
    "tools/gen/characters/robelior_head.py": "70230c478613080a56de514e848886a0f65c57ab",
    "assets/characters/robelior-fit.json": "d1d98821b98e0b912869b9314e6b5d77c86024a9",
}
HEAD_MESH = dict(m=16, arc=10, flat=12, seg=9)   # the smooth head of the player races (the defaults of robelior_head.Form.solid)


def import_shared_head(root):
    """Import robelior_head from the second pinned root. It reads head.form from lowpoly_body.REPO / assets/characters/robelior-fit.json AT IMPORT, so lowpoly_body.REPO is redirected for
    that one import only and restored; the body data (R.FIT, the fit scales) must stay exactly as it was."""
    fit0, scales0, repo0 = copy.deepcopy(R.FIT), {r: R.fit_scales(r) for r in ("human", "orc")}, LB.REPO
    LB.REPO = root
    try:
        sp = importlib.util.spec_from_file_location("robelior_head", root / EC.CHAR_DIR / "robelior_head.py")
        mod = importlib.util.module_from_spec(sp)
        sys.modules["robelior_head"] = mod
        sp.loader.exec_module(mod)
    finally:
        LB.REPO = repo0
    assert LB.REPO == repo0 and R.FIT == fit0, "importing the shared head changed the body fit data"
    assert {r: R.fit_scales(r) for r in ("human", "orc")} == scales0, "importing the shared head changed the fit scales"
    assert "form" in mod.HEAD, "shared head fit file has no head.form"
    return mod


HEAD_DEPS = Path(sys.argv[sys.argv.index("--head-deps") + 1]).resolve() if "--head-deps" in sys.argv else HEAD_DEFAULT
EC.verify_deps(HEAD_DEPS, HEAD_BLOBS, HEAD_COMMIT, HEAD_HOWTO)
HD = import_shared_head(HEAD_DEPS)


def fit_scales(target):
    """BASE_SCALES with all heights multiplied by one factor so that R.Rig has its Head part top at target studs (the rig is linear in the heights)."""
    k = target / EC.head_top(R.Rig(BASE_SCALES))
    return {p: (w, round(h * k, 6), d) for p, (w, h, d) in BASE_SCALES.items()}


# ---------------------------------------------------------------- geometry helpers
def flat(comps):
    for c in comps:
        c.sharp = 1
    return comps


def blk(rows, col, z0=None, z1=None, off=0.0, bevel=.07, m=2, arc=3, flat_=0, seg=1, top=None):
    """One rounded toy block from rows (z, cx, cy, half width, half depth, corner radius). m is at least 2 (Block.solid needs both rim rows)."""
    g = Block(rows).solid(col, z0, z1, off=off, bevel=bevel, top=top, m=max(m, 2), arc=arc, flat=flat_, seg=seg)
    g.sharp = 55                                          # one-row rim: the 45 degree steps shade round
    return g


def prism(z0, z1, cx, cy, hw, hd, r, col, **k):
    k.setdefault("arc", 2)
    return blk([(z0, cx, cy, hw, hd, r), (z1, cx, cy, hw, hd, r)], col, **k)


def stitch(p0, p1, n, col, out=(0, -1, 0), length=.07, m=3):
    """A sewn scar: a line with n cross bars, lying flat on the surface. m: samples along the line (more when it is laid on a curved surface)."""
    p0, p1, out = A(p0, float), A(p1, float), A(out, float)
    d = p1 - p0
    side = np.cross(d, out)
    side /= np.linalg.norm(side)
    res = [sweep([p0, (p0 + p1) / 2, p1], .024, .009, out, col, 3, m, 2.0)]
    for i in range(n):
        c = p0 + d * ((i + .5) / n)
        res.append(sweep([c - side * length, c, c + side * length], .022, .009, out, col, 3, 3, 2.0))
    return res


def jagged(x0, x1, teeth, z_top, depth, jag, pt, thick, col, top=None):
    """Flat torn flap with a saw-tooth hem (cheap: one quad column per half tooth). pt(x, z, t) places a point, t = 0 the back face and t = thick the front.
    top: optional heights of the upper edge (2 * teeth + 1 values) instead of the straight z_top."""
    xs = np.linspace(x0, x1, 2 * teeth + 1)
    low = [z_top - depth - (jag if i % 2 else 0.0) for i in range(len(xs))]
    n = len(xs)
    up = [z_top] * n if top is None else top
    v = [pt(x, z, t) for t in (thick, 0.0) for x, z in zip(xs, up)] + [pt(x, z, t) for t in (thick, 0.0) for x, z in zip(xs, low)]
    top_f, top_b, low_f, low_b = 0, n, 2 * n, 3 * n
    f = []
    for i in range(n - 1):
        f += [[low_f + i, low_f + i + 1, top_f + i + 1, top_f + i], [top_b + i, top_b + i + 1, low_b + i + 1, low_b + i],
              [top_f + i, top_f + i + 1, top_b + i + 1, top_b + i], [low_b + i, low_b + i + 1, low_f + i + 1, low_f + i]]
    f += [[top_b, low_b, low_f, top_f], [top_f + n - 1, low_f + n - 1, low_b + n - 1, top_b + n - 1]]
    c = T.Comp(np.array(v, float), f, col).outward()
    c.sharp = 30
    return c


def diamond(c, rx, rz, col, out=(0, -1, 0), depth=.05):
    """Flat faceted diamond or square standing out of a front (out -Y) or back (+Y) surface."""
    s = -out[1]
    c = A(c, float)
    g = T.grid(A([[c + (dx * k, s * -y, dz * k) for dx, dz in ((0, -rz), (rx, 0), (0, rz), (-rx, 0))] for k, y in ((1, 0.0), (1, depth * .6), (.45, depth))]), col)
    g.sharp = 12
    return g


class Figure:
    """Joint heights of the rig and the surfaces the clothing follows."""

    def __init__(self, rig):
        f = R.Frame(rig)
        self.f, self.rig = f, rig
        self.w, self.hp, self.kn, self.an, self.sh, self.el, self.wr, self.xa, self.xl, self.z0, self.fx = f.w, f.hp, f.kn, f.an, f.sh, f.el, f.wr, f.xa, f.xl, f.z0, f.fx
        self.top = EC.head_top(rig)                       # top of the bare head mesh
        w, z0 = self.w, self.z0
        self.torso = Block([(w - .05, 0, 0, .74, .44, .17), (w + .45, 0, 0, .77, .47, .19), (z0 - .55, 0, 0, .86, .50, .20), (z0 - .12, 0, 0, .84, .48, .20), (z0 + .02, 0, 0, .70, .40, .20)])
        # shared head: form on the base rig; k = studs per form unit on this rig (the part proportion is divided out, so the same in x, y, z)
        self.base = R.base_rig()
        self.hd = HD.Form(R.Frame(self.base).z0, HD.proportion(self.base, rig))
        self.k = rig.s["Head"][1] / self.base.s["Head"][1]
        crown = float(rig.centre["Head"].z) + (self.hd.crown - float(self.base.centre["Head"].z)) * self.k
        self.lift = self.top - crown                      # the crown of the form lands on the head-top target

    def fy(self, x, z, off=0.0, side=-1):
        """Front (side -1) or back (+1) surface of the torso block at x, z, moved out by off."""
        z = float(np.clip(z, self.w - .05, self.z0))
        return float(self.torso.y(x, z, side)) + side * off

    # ---- shared head, final studs. h: height over the neck joint of the base rig in form units (chin HD.CHIN, eyes HD.EYE, crown HD.CROWN)
    def hz(self, h):
        return self.top - (HD.CROWN - h) * self.k

    def hh(self, z):
        return HD.CROWN - (self.top - z) / self.k

    def hy(self, x, z, off=0.0, side=-1):
        """Front (side -1) or back (+1) of the head at x, z, moved out by off."""
        return side * (-float(self.hd.y(x / self.k, self.hd.z0 + self.hh(z))) * self.k + off)

    def hx(self, y, z, off=0.0):
        """Half width of the head at depth y and height z, moved out by off."""
        hd, h = self.hd, self.hh(z)
        r = max(hd.r - float(hd.inset(h - hd.mid)), .02)
        q = min(max(abs(y / self.k) - (hd.d - hd.r), 0.0), r)
        return (hd.w - hd.r + math.sqrt(r * r - q * q)) * float(hd.widen(h)) * self.k + off

    def ring(self, h, off=0.0):
        """Outline of the head at form height h: the same 68 points (by index) at every height."""
        hd = self.hd
        i = float(hd.inset(h - hd.mid))
        p = Block([(0, 0, 0, hd.w, hd.d, hd.r)]).section(0, off=-i, arc=10, flat=6)
        out = np.hypot(p[:, 0], p[:, 1])[:, None]
        p = p * self.k * [float(hd.widen(h)), 1, 1]
        p[:, :2] += p[:, :2] / (out * self.k) * off
        p[:, 2] = self.hz(h)
        return p

    def normal(self, x, z, e=.02):
        """Outward normal of the front of the head at x, z."""
        dx = (self.hy(x + e, z) - self.hy(x - e, z)) / (2 * e)
        dz = (self.hy(x, z + e) - self.hy(x, z - e)) / (2 * e)
        n = A((dx, -1.0, dz))
        return n / np.linalg.norm(n)

    def on_head(self, comps):
        """Components modelled in the base frame of the form -> this rig."""
        R.place(comps, "Head", self.base, self.rig)
        for c in comps:
            c.v[:, 2] += self.lift
        return comps


def block_fist(f, col):
    """Block fist of the left hand with a wrist stub and a blocky thumb: the shape of the pinned robelior_human.fist() with far fewer bevel segments."""
    x, wr = f.xa, f.wr
    taper = lambda v: v * (1 - .10 * np.clip(-v[:, 2:] / .30, -1, 1)) ** [1, 1, 0]  # noqa: E731
    return [box((x, 0, wr - .07), (.25, .26, .13), .07, col, seg=1),
            box((x, .02, wr - .40), (.345, .33, .30), .12, col, seg=2, shape=taper),
            box((x - .28, -.16, wr - .34), (.125, .13, .19), .08, col, T.frame((.06, -.22, 1), (0, 1, 0)), 2)]


# ---------------------------------------------------------------- body (all "fixed", palette colours)
def body(kit, g, slot, opt, col):
    """col: dict torso, pelvis, upper_arm, lower_arm, hand, leg. Clothes of the other slots cover most of it."""
    f, w, hp, kn, an, el, sh, wr, xa, xl = g.f, g.w, g.hp, g.kn, g.an, g.el, g.sh, g.wr, g.xa, g.xl
    kit.put(slot, opt, "UpperTorso", "fixed", [g.torso.solid(col["torso"], bevel=.08, top=.14, m=2, arc=3, flat=0, seg=2)])
    kit.put(slot, opt, "LowerTorso", "fixed", [prism(hp - .14, w + .06, 0, 0, .76, .43, .18, col["pelvis"])])
    kit.lr(slot, opt, "UpperArm", "fixed", [blk([(el - .08, xa, 0, .34, .34, .15), (sh + .22, xa, 0, .37, .37, .18)], col["upper_arm"], bevel=.14)])
    kit.lr(slot, opt, "LowerArm", "fixed", [blk([(wr - .06, xa, 0, .31, .31, .14), (el + .08, xa, 0, .34, .34, .15)], col["lower_arm"], bevel=.08)])
    for side, key in (("Left", "hand"), ("Right", "hand_r" if "hand_r" in col else "hand")):
        fist = block_fist(f, col[key])
        kit.put(slot, opt, side + "Hand", "fixed", fist if side == "Left" else T.mirror(fist))
    kit.lr(slot, opt, "UpperLeg", "fixed", [blk([(kn - .10, xl, 0, .37, .38, .15), (hp + .10, xl, 0, .39, .40, .17)], col["leg"], bevel=.08)])
    kit.lr(slot, opt, "LowerLeg", "fixed", [blk([(an - .06, xl, 0, .34, .36, .13), (kn + .10, xl, 0, .37, .38, .15)], col["leg"], bevel=.08)])
    kit.lr(slot, opt, "Foot", "fixed", [prism(.06, an + .10, f.fx, -.04, .30, .34, .12, col["leg"])])


def head(kit, g, slot, opt, col):
    """The shared player head (plain widths) and a short neck stub inside collar and chin; the crown is the head-top target of the rig."""
    hd = g.hd
    neck = Block([(hd.z0 - .22, 0, .02, .40, .38, .14), (hd.chin + .24, 0, .02, .40, .38, .14)]).solid(col, bevel=.02, m=2, arc=3, flat=0, seg=1)
    kit.put(slot, opt, "Head", "fixed", g.on_head([hd.solid(col, **HEAD_MESH), neck]))


def eyes(kit, g, slot, opt, ink, drop=0.0):
    """The black oval eyes with glint of the player head, with far fewer segments than robelior_head.eyes (triangle budget). drop lowers the eye line."""
    eye = g.hd.eye - drop
    t, a = (np.linspace(0, 2 * math.pi, n, endpoint=False) for n in (16, 8))
    p = lambda q: np.sign(q) * np.abs(q) ** .86  # noqa: E731
    out = [plate([np.stack([s * .238 + .078 * p(np.cos(t)), eye + .132 * p(np.sin(t))], 1)], .016, .010, ink, 1) for s in (-1, 1)]
    out += [plate([np.stack([s * .238 + .024 + .024 * np.cos(a), eye + .058 + .030 * np.sin(a)], 1)], .024, .006, HD.WHITE, 0) for s in (-1, 1)]
    kit.put(slot, opt, "Head", "fixed", g.on_head(g.hd.on(out)))


def brows_mouth(g, ink, drop=0.0, lift=0.0):
    """Angry brows and the smirk of the player head (robelior_head), in the colour ink; drop moves the whole face down, lift the brows."""
    hd = g.hd
    eye = hd.eye - drop
    out = [HD.brow(s, eye, 1.0, lift, ink) for s in (-1, 1)]
    mouth = HD.mouth(eye, HD.EXPRESSIONS["smirk"]["mouth"])
    mouth.c[:] = T.rgb(ink)
    return g.on_head(hd.on(out + [mouth]))


def head_stitch(g, a, b, n, col, back=False, length=.07):
    """A stitched scar lying flush on the front or back of the head; a, b: (x, h) in form units."""
    hd = g.hd
    s = -1 if back else 1                                  # the back is the front turned by 180 degrees
    comps = hd.on(stitch((s * a[0], 0, hd.z0 + a[1]), (s * b[0], 0, hd.z0 + b[1]), n, col, length=length, m=4 * n + 1))
    if back:
        for c in comps:
            c.v[:, :2] *= -1
    return g.on_head(comps)


def ears(kit, g, slot, opt, col, inner, tip_x, tip_h, root_h=.62, width=.27):
    """Long pointed ears from the sides of the head to (tip_x, height tip_h); heights in form units of the head. A darker inner leaf on the front."""
    out = []
    for s in (-1, 1):
        root = g.hz(root_h)
        a, b = A((s * (g.hx(.06, root) - .10), .06, root)), A((s * tip_x, .10, g.hz(tip_h)))
        mid = a + (b - a) * .5 + A((0, 0, -.07))
        out.append(sweep([a, mid, b], lambda t: width * (1 - t) ** .8 + .015, lambda t: .10 * (1 - t) + .02, (0, -1, 0), col, 8, 9, 2.4))
        lift = A((0, -.085, .01))
        out.append(sweep([a + (b - a) * .10 + lift, mid + lift * .9, a + (b - a) * .72 + lift * .6], lambda t: width * .52 * np.sin(np.pi * np.clip(t, .05, .93)) + .01, .025, (0, -1, 0), inner, 6, 8, 2.0))
    kit.put(slot, opt, "Head", "fixed", out)


# ---------------------------------------------------------------- the meshed chest (for straps and trims that must not stand clear of it)
def chest(g, off=.045, z0=None, z1=None):
    """Surface of the meshed torso and the jacket over it (jacket(g, col, z0, z1, off)) as surf(x, z, add, side) -> y, add studs outside it. Figure.fy follows all rows
    of the torso block, but the meshes have only two straight rows and rounded rims: what is placed with fy stands clear of them."""
    meshes = ((g.w - .05, g.z0 + .02, 0.0), (g.w - .04 if z0 is None else z0, g.z0 - .05 if z1 is None else z1, off))
    k = 1 - math.cos(math.pi / 4)

    def depth(x, z, o):
        _cx, _cy, hx, hy, r = g.torso.at(z)
        hx, hy = hx + o, hy + o
        r = min(max(r + o, .02), hx, hy)
        q = min(max(abs(x) - (hx - r), 0.0), r)
        return hy - r + math.sqrt(r * r - q * q)

    def surf(x, z, add=0.0, side=-1):
        best = []
        for a, b, o in meshes:
            rows = ((a, o - .08), (a + .08 * k, o - .08 * k), (a + .08, o), (b - .14, o), (b - .14 * k, o - .14 * k), (b, o - .14))
            if a <= z <= b:
                best.append(float(np.interp(z, [r[0] for r in rows], [depth(x, zr, orr) for zr, orr in rows])))
        return side * ((max(best) if best else depth(x, float(np.clip(z, g.w - .05, g.z0 + .02)), -.14)) + add)

    return surf


def lay(surf, path, add, side=-1, step=.08):
    """The polyline path of (x, z) points, sampled every step studs and laid add studs outside surf."""
    out = []
    for (x0, z0), (x1, z1) in zip(path, path[1:]):
        for t in np.linspace(0, 1, max(2, int(math.hypot(x1 - x0, z1 - z0) / step) + 1))[:-1]:
            out.append((x0 + (x1 - x0) * t, z0 + (z1 - z0) * t))
    out.append(tuple(path[-1]))
    return [(x, surf(x, z, add, side), z) for x, z in out]


# ---------------------------------------------------------------- gear
def strap(g, p0, p1, col, side=-1, width=.085, off=.07, n=7, over=False, over_z=.045, over_off=None, back_z=None, surf=None):
    """Flat strap on the torso surface from (x, z) p0 to p1. over (front straps, p0 at the shoulder): the strap runs on over the top of the shoulder to the back
    of the torso top, at height z0 + over_z and (just below the top) over_off instead of off from the surface, and with back_z further down the back to that height (to meet a rear strap).
    surf (chest(g, ...)): lie on the meshed chest, off studs outside it, instead of on the torso block (not with over)."""
    if surf is not None:
        pts = lay(surf, (p0, p1), off, side)
        return sweep(pts, width, .035, (0, side, 0), col, 4, len(pts) + 3, 4.0)
    pts, normals = [], []
    if over:
        x, top = math.copysign(min(abs(p0[0]), .63), p0[0]), g.z0 + over_z
        if back_z is not None:
            pts += [(x, g.fy(x, back_z, off, 1), back_z), (x, g.fy(x, g.z0 - .09, off, 1), g.z0 - .09)]
            normals += [(0, 1, 0), (0, 1, .4)]
        pts += [(x, .36, top), (x, 0, top + .008), (x, -.36, top), (x, g.fy(x, g.z0 - .09, off if over_off is None else over_off), g.z0 - .09)]
        normals += [(0, .3, 1), (0, 0, 1), (0, -.3, 1), (0, -1, .4)]
    for t in np.linspace(0, 1, n):
        x, z = p0[0] + (p1[0] - p0[0]) * t, p0[1] + (p1[1] - p0[1]) * t
        pts.append((x, g.fy(x, z, off, side), z))
        normals.append((0, side, 0))
    return sweep(pts, width, .035, normals if over else (0, side, 0), col, 4, n + (15 if over else 3), 4.0)


def jacket(g, col, z0=None, z1=None, off=.045):
    """Jerkin over the chest (closed block)."""
    return g.torso.solid(col, g.w - .04 if z0 is None else z0, g.z0 - .05 if z1 is None else z1, off=off, bevel=.08, top=.14, m=2, arc=3, flat=0, seg=2)


def neckline(g, col, depth=.62, half=.34):
    """V opening of a jerkin: a flat triangle of the colour below (undershirt or skin) with a point downwards."""
    top = g.z0 - .10
    pts = lambda k: [(x * k, g.fy(x * k, z, .075 + .012 * (1 - k)), z) for x, z in ((-half, top), (0, top - depth), (half, top))]  # noqa: E731
    rows = A([pts(1), pts(.7)])
    c = T.grid(rows, col)
    c.sharp = 12
    return [c]


def collar_edge(g, col, depth=.62, half=.34, r=.035):
    top = g.z0 - .10
    return sweep([(x, g.fy(x, z, .10), z) for x, z in ((-half - .02, top + .02), (-half * .5, top - depth * .55), (0, top - depth - .01), (half * .5, top - depth * .55), (half + .02, top + .02))], r, .03, (0, -1, 0), col, 4, 11, 3.0)


def belt(kit, g, slot, opt, leather, gold, dark, pouches=((-.60, -1),), extra=()):
    """Broad belt with a square gold buckle; pouches: (x, side)."""
    bz = g.w - .08
    out = [prism(bz - .14, bz + .14, 0, 0, .86, .55, .20, leather, bevel=.04, m=1)]
    fy = -.55
    buckle = [prism(bz - .20, bz + .20, 0, fy - .02, .22, .045, .04, gold, bevel=.025, m=1), prism(bz - .09, bz + .09, 0, fy - .06, .10, .02, .015, dark, bevel=.01, m=1, seg=1)]
    for x, side in pouches:
        y = side * .60
        out.append(prism(bz - .34, bz + .02, x, y, .17, .10, .06, leather, bevel=.04, m=1))
        out.append(prism(bz - .10, bz + .06, x, y + side * .02, .19, .11, .06, dark, bevel=.03, m=1))
        out.append(box((x, y + side * .12, bz - .08), (.035, .02, .05), .012, gold, seg=1))
    kit.put(slot, opt, "LowerTorso", "fixed", buckle + out + list(extra))


def tasset(kit, g, slot, opt, col, edge, depth=.55, jag=0.0, stain=None):
    """Split jerkin skirt: a shell over the top of each thigh with a hem band (front, side and back), optionally ragged."""
    hp, xl = g.hp, g.xl
    top, bot = hp + .24, hp - depth
    for part, s in (("LeftUpperLeg", 1), ("RightUpperLeg", -1)):
        cx = s * (xl + .02)
        rows = [(bot, cx + s * .03, 0, .43, .52, .14), (top, cx - s * .02, 0, .41, .49, .14)]
        out = [blk(rows, col, bot + (.16 if jag else 0.0), top, bevel=.03, m=2)]
        if jag:
            for side in (-1, 1):
                z1 = bot + .22

                pt = lambda x, z, t, side=side: (x, side * (.50 + t), z)  # noqa: E731
                out.append(jagged(cx - .42, cx + .42, 3 if side < 0 else 2, z1, .14, jag, pt, .05, col))
                if stain and (s, side) in ((1, -1), (-1, 1)):
                    # covers the hem teeth it lies on (same sample points); uneven upper edge
                    x1, tops = (cx + .14, (.58, .49, .55, .36, .22)) if side < 0 else (cx + .42, (.44, .38, .40, .28, .25))
                    out.append(jagged(cx - .42, x1, 2, z1, .14, jag, pt, .066, stain, top=[bot + h for h in tops]))
        else:
            out.append(blk(rows, edge, bot - .005, bot + .09, off=.02, bevel=.02, m=1))
            for side in (-1, 1):
                out.append(prism(bot + .02, top - .10, s * .075, side * .50, .05, .035, .02, edge, bevel=.015, m=1, seg=1))
        kit.put(slot, opt, part, "fixed", out)


def bracers(kit, g, slot, opt, leather, band, stud=None):
    xa, el, wr = g.xa, g.el, g.wr
    out = [blk([(wr + .02, xa, 0, .36, .36, .14), (el - .02, xa, 0, .39, .39, .15)], leather, bevel=.05, m=2)]
    out += [prism(z, z + .09, xa, 0, hw, hw, .15, band, bevel=.025, m=1) for z, hw in ((wr + .03, .39), (el - .16, .42))]
    if stud:
        out.append(diamond((xa, -.40, (wr + el) / 2), .07, .09, stud))
    kit.lr(slot, opt, "LowerArm", "fixed", out)


def shoulders(kit, g, slot, opt, col, rim):
    """Rounded pauldron over each shoulder with a rim band."""
    xa, sh = g.xa, g.sh
    out = [blk([(sh - .08, xa + .03, 0, .44, .45, .17), (sh + .32, xa - .02, 0, .42, .43, .20)], col, bevel=.14, top=.20, arc=2), prism(sh - .14, sh - .04, xa + .04, 0, .47, .48, .18, rim, bevel=.03, m=1),
           diamond((xa, -.45, sh + .12), .08, .09, rim)]
    kit.lr(slot, opt, "UpperArm", "fixed", out)


def boots(kit, g, slot, opt, leather, cuff, sole, toe=None):
    xl, kn, an, fx = g.xl, g.kn, g.an, g.fx
    top = kn - .16
    shaft = [blk([(an - .05, xl, 0, .39, .41, .15), (top, xl, 0, .42, .43, .16)], leather, bevel=.05, m=2),
             prism(top - .10, top + .09, xl, 0, .45, .46, .17, cuff, bevel=.035, m=1), prism(an + .10, an + .19, xl, 0, .43, .45, .16, cuff, bevel=.025, m=1)]
    foot = [prism(0.0, .16, fx, -.17, .43, .62, .20, sole, bevel=.04, m=1),
            blk([(.13, fx, -.17, .41, .60, .20), (an + .14, fx, -.12, .40, .53, .20)], toe or leather, bevel=.03, top=.15, m=2, seg=3)]
    kit.lr(slot, opt, "LowerLeg", "fixed", shaft)
    kit.lr(slot, opt, "Foot", "fixed", foot)


# ---------------------------------------------------------------- hood
# rows from the face opening to the back: (y, half width, apex over the head top, spring line over the head top, pointed ridge, hem over z0)
HOOD_OUTER = ((-.74, .93, .22, -.50, .17, -.02), (-.55, .99, .27, -.48, .16, -.02), (-.15, 1.01, .29, -.48, .14, -.04), (.30, .99, .25, -.52, .12, -.09),
              (.62, .92, .12, -.62, .09, -.12), (.85, .78, -.10, -.75, .05, -.12), (.98, .57, -.42, -.92, .02, -.09))
HOOD_INNER = ((-.74, .81, .07, -.48, .12, -.02), (-.58, .815, .09, -.46, .11, -.02), (-.20, .815, .10, -.46, .10, -.03), (.20, .81, .09, -.48, .08, -.06),
              (.50, .78, .05, -.54, .06, -.09), (.68, .68, -.07, -.66, .04, -.09), (.80, .48, -.34, -.86, .02, -.06))
HOOD_BACK = ((1.04, .62), (.86, .62))     # (y, height over z0) of the middle of the outer and inner back
HOOD_TIP = ((.95, -.34), (.84, -.29))     # the point of the drape below the back, outer and inner


def ridge(x, half):
    """1 on the middle line, 0 from .55 half widths: the weight of the pointed peak."""
    return np.clip(1 - np.abs(x) / (.55 * half), 0, 1) ** 1.5


def arch(g, row, flare):
    """Cross section of one hood row, from the left hem over the pointed top to the right hem (29 points, the middle one is the apex): soft sides that
    draw in a little over the hem, a round top (superellipse) and a pointed ridge."""
    _y, half, apex, spring, peak, hem = row
    z_low, z_s, z_a = g.z0 + hem, g.top + spring, g.top + apex
    t = np.linspace(0, 1, 5)[:-1]
    side = np.stack([-half * (1 - .04 * np.sin(np.pi * t) + flare * (1 - t) ** 3), z_low + (z_s - z_low) * t], 1)
    a = np.linspace(0, math.pi / 2, 11)
    top = np.stack([-half * np.clip(np.cos(a), 0, 1) ** (2 / 2.3), z_s + (z_a - z_s) * np.sin(a) ** (2 / 2.3)], 1)
    top[:, 1] += peak * ridge(top[:, 0], half)
    left = np.vstack([side, top])
    return np.vstack([left, left[:-1][::-1] * [-1, 1]])


def hood_shell(g, col, col_in):
    """Thick closed hood: pointed arch sections swept from the face opening to a rounded back that ends in a soft point between the shoulders; the tip of
    the peak leans forward. Returns
    (component, outer rows as (rows x points x 3), inner rows)."""
    def rows(table, flare):
        out = []
        for k, row in enumerate(table):
            a = arch(g, row, flare)
            y = row[0] - (.11, .04)[k] * ridge(a[:, 0], row[1]) if k < 2 else np.full(len(a), row[0])
            if k < 3:                                            # the face opening falls back towards the chin, so the side view is not a straight wall
                z_s = g.top + row[3]
                y = y + (.17, .10, .03)[k] * np.clip((z_s - a[:, 1]) / (z_s - g.z0), 0, 1) ** 1.3
            out.append(np.stack([a[:, 0], y, a[:, 1]], 1))
        return np.array(out)

    o, i = rows(HOOD_OUTER, .09), rows(HOOD_INNER, .03)
    m, n = o.shape[:2]
    verts = np.vstack([o.reshape(-1, 3), i.reshape(-1, 3), [(0, y, g.z0 + z) for y, z in HOOD_BACK], [(0, y, g.z0 + z) for y, z in HOOD_TIP]])
    out_id = lambda a, b: a * n + b  # noqa: E731
    in_id = lambda a, b: m * n + a * n + b  # noqa: E731
    back, inback, tip, intip = range(2 * m * n, 2 * m * n + 4)
    faces = []
    for a in range(m - 1):
        faces += [[out_id(a, j), out_id(a, j + 1), out_id(a + 1, j + 1), out_id(a + 1, j)] for j in range(n - 1)]
        faces += [[in_id(a, j + 1), in_id(a, j), in_id(a + 1, j), in_id(a + 1, j + 1)] for j in range(n - 1)]
        faces += [[out_id(a, 0), out_id(a + 1, 0), in_id(a + 1, 0), in_id(a, 0)], [out_id(a, n - 1), in_id(a, n - 1), in_id(a + 1, n - 1), out_id(a + 1, n - 1)]]
    faces += [[out_id(0, j + 1), out_id(0, j), in_id(0, j), in_id(0, j + 1)] for j in range(n - 1)]
    faces += [[out_id(m - 1, j), out_id(m - 1, j + 1), back] for j in range(n - 1)] + [[out_id(m - 1, n - 1), tip, back], [tip, out_id(m - 1, 0), back]]
    faces += [[in_id(m - 1, j + 1), in_id(m - 1, j), inback] for j in range(n - 1)] + [[in_id(m - 1, 0), intip, inback], [intip, in_id(m - 1, n - 1), inback]]
    faces += [q[::-1] for q in ([out_id(m - 1, 0), tip, intip, in_id(m - 1, 0)], [tip, out_id(m - 1, n - 1), in_id(m - 1, n - 1), intip])]
    c = T.Comp(verts, faces, "#000000")
    c.c = np.array([T.rgb(col)] * (m * n) + [T.rgb(col_in)] * (m * n) + [T.rgb(col), T.rgb(col_in), T.rgb(col), T.rgb(col_in)])
    c.outward()
    c.sharp = 50
    return c, o, i


def flush_seam(g, outer, col):
    """Seam lying on the hood shell at x = 0, from the tip of the face opening over the top and down the back to the hem (it stands .012 out, no fin)."""
    mid = outer.shape[1] // 2
    line = np.array([(p[mid, 1], p[mid, 2]) for p in outer] + [(HOOD_BACK[0][0], g.z0 + HOOD_BACK[0][1]), (HOOD_TIP[0][0] + .004, g.z0 + HOOD_TIP[0][1] + .09)])
    run = np.r_[0, np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))]
    s = np.linspace(0, run[-1], 48)
    y, z = np.interp(s, run, line[:, 0]), np.interp(s, run, line[:, 1])
    t = np.stack([np.gradient(y), np.gradient(z)], 1)
    t /= np.linalg.norm(t, axis=1)[:, None]
    normals = np.stack([0 * s, -t[:, 1], t[:, 0]], 1)
    return sweep(np.stack([0 * s, y, z], 1) - normals * .008, .028, .022, normals, col, 4, len(s), 2.4)


def hood(kit, g, slot, opt, col, col_in, trim, seam_col=None, collar=True):
    """Hood shell with a trim round the face opening and a seam over the back (seam_col, default the trim), plus its collar on the chest (collar)."""
    z0 = g.z0
    shell, outer, inner = hood_shell(g, col, col_in)
    rim = (outer[0] + inner[0]) / 2 + [0, -.015, 0]
    out = [shell, sweep(rim, .042, .036, (0, -1, 0), trim, 6, 48, 2.4), flush_seam(g, outer, seam_col or trim)]
    kit.put(slot, opt, "Head", "fixed", out)
    if collar:
        t = np.radians(np.linspace(0, 360, 28, endpoint=False))
        ring = np.stack([.80 * np.sin(t), -.58 * np.cos(t), z0 - .05 - .14 * np.clip(np.cos(t), 0, 1) ** 2], 1)
        kit.put(slot, opt, "UpperTorso", "fixed", [sweep(ring, .12, .11, (0, 0, 1), col, 8, 28, 2.4, True)])


# ---------------------------------------------------------------- model (kit assembly, data files, spec, command line)
class Model:
    """One enemy family. cfg: name, asset id, parts/presets paths, SCALES, TIERS, P (the live palette dict), BUILDERS, NOTES, PICKS (preset id -> (tier, part ids)),
    weapon_note, description, script (file name), target (head top), extra_tops (slot names whose tops are reported); optional maxTriangles (total cap of this model,
    default MAX_TOTAL_TRIANGLES), extra_check(rig, meshes), run on every checked preset, wired (in src/server/EnemyRigData.luau behind the switch
    EldoriaEnemyRigs), seen (default True: the uploaded static Models were loaded in a Studio edit view), current_ids (default False: the status says that the uploaded ids are the previous head version; True: they are the current meshes), uploaded (default True; False: nothing was uploaded and
    no Studio claim is made), upload_date (default 2026-12-29: day of the upload) and played (sentence about a Studio playtest of a wired model, replaces "rig and clips not Studio-tested").
    Also optional, the defaults are those of the first eight families: review_date (day of the worker's render review), sheet (sheet id of the parts), test (test file named in
    the spec), stand_arms (arm angles of the review renders), figure (class derived from Figure) and base_scales: the kit is modelled on R.Rig(base_scales) and R.place carries it
    onto R.Rig(scales); scales must be base_scales times one common factor."""

    def __init__(self, D, cfg):
        self.D, self.c = D, cfg
        self.review_date, self.sheet = cfg.get("review_date", "2026-12-29"), cfg.get("sheet", "enemy-humanoids-20261229")
        self.test, self.stand_arms = cfg.get("test", "tests/enemy-toy.test.mjs"), cfg.get("stand_arms", STAND_POSE_ARMS)
        self.figure, self.base_scales = cfg.get("figure", Figure), cfg.get("base_scales", cfg["scales"])
        self.cap = cfg.get("maxTriangles", MAX_TOTAL_TRIANGLES)
        self.preset_ids = list(cfg["presets"])

    def build_kit(self, rig, picked):
        g = self.figure(rig)
        kit = R.Kit()
        for pid in picked:
            fn, opt = self.c["builders"][pid]
            fn(kit, g, pid.split(".")[0], opt)
        return kit

    def part_mesh_names(self):
        rig = R.Rig(self.base_scales)
        self.c["palette"].update(self.c["tiers"][self.c["presets"][self.c["default"]][0]])
        out = {}
        for pid in self.c["builders"]:
            out[pid] = sorted(self.D.ks.mesh_name(*k, None) for k in self.build_kit(rig, [pid]).rows)
        return out

    def build_meshes(self, preset_id=None):
        c = self.c
        preset_id = preset_id or c["default"]
        parts, presets = EC.load_kit_data(c["parts_rel"], c["presets_rel"])
        if preset_id not in presets:
            raise SystemExit(f"unknown preset {preset_id}; known: {sorted(presets)}")
        preset = presets[preset_id]
        picked = EC.resolve_preset(preset, parts, c["builders"], SLOT_ORDER, c["tiers"], MANDATORY)
        c["palette"].clear()
        c["palette"].update(c["tiers"][preset["tier"]])
        rig = R.Rig(c["scales"])
        base = rig if self.base_scales is c["scales"] else R.Rig(self.base_scales)
        meshes = self.D.X.bake_kit(self.build_kit(base, picked), base, rig)
        rig.picked = picked
        EC.check_part_meshes(preset, parts, picked, meshes)
        return rig, meshes, preset

    def tops(self, meshes):
        """Highest point per gear slot on the head (hood, goggles, ears) and the bare head mesh top."""
        res = {}
        for slot in ("head",) + tuple(self.c["extra_tops"]):
            zs = [m["v"][:, 2].max() for m in meshes.values() if m["key"][0] == slot]
            if zs:
                res[slot] = round(float(max(zs)), 3)
        return res

    def check(self, rig, meshes, preset):
        EC.check(self.D, meshes, preset, MAX_MESH_TRIANGLES, self.cap)
        target = self.c["target"]
        assert abs(EC.head_top(rig) - target) < 1e-3, f"rig head top {EC.head_top(rig)} != {target}"
        top = self.tops(meshes)["head"]
        assert abs(top - target) < .01, f"head mesh top {top} != {target}"
        assert not [n for n in meshes if not n.endswith("__fixed")], "a mesh with a tint kind"
        if "extra_check" in self.c:
            self.c["extra_check"](rig, meshes)

    def summarise(self, pid):
        rig, meshes, preset = self.build_meshes(pid)
        self.check(rig, meshes, preset)
        return {"id": preset["id"], "role": preset["role"], "tier": preset["tier"], "triangles": sum(len(m["f"]) for m in meshes.values()), "meshCount": len(meshes),
                "maxTriangles": preset["maxTriangles"], "parts": rig.picked}

    # -------- data files
    def write_data(self):
        c = self.c
        names = self.part_mesh_names()
        default = set(c["presets"][c["default"]][1])
        head = {"generatedBy": f"tools/gen/characters/{c['script']} --write-data (tables NOTES / BUILDERS there)", "kit": "robelior-enemies", "maxTriangles": self.cap, "owners": ["enemies"],
                "ownerSessions": {"enemies": f"enemy session (tools/gen/characters/{c['script']}, preset file {c['presets_rel']})"},
                "states": {"blender": ["none", "in-progress", "done"], "uploaded": ["none", "done"], "usable": ["none", "done"]}}
        is_up = c.get("uploaded", True)
        upload_date = c.get("upload_date", "2026-12-29")
        uploaded = {"state": "done", "evidence": f"Uploaded {upload_date} (moderation Approved) inside the static preset Models of this enemy, see assets/catalog/roblox-asset-ids.md."} if is_up else {"state": "none"}
        parts = []
        for pid in c["builders"]:
            if pid in default:
                blender = {"state": "done", "blend": c["blend_rel"], "evidence": f"Built in Blender and reviewed on front, side, rear and three-quarter renders against the owner's sheet by the Claude worker on {self.review_date} (not by the owner); in the .blend of the default preset. For the upload state see states.uploaded."}
            else:
                blender = {"state": "in-progress", "evidence": f"Built by the Claude worker on {self.review_date} for another tier; its meshes are not in the default .blend and it was not render-reviewed on its own."}
            parts.append({"id": pid, "slot": pid.split(".")[0], "fits": [c["race"]],
                          "fitting": {c["race"]: f"Own R15 rig R.Rig(SCALES) with the head part top at {c['target']} studs, built in final studs, no post-scaling; mesh origins at the R15 part centres; see assets/specs/{c['id']}.json."},
                          "sheet": self.sheet, "note": c["notes"][pid], "owner": "enemies", "meshes": names[pid],
                          "states": {"blender": blender, "uploaded": uploaded if any(pid in ids for _, ids in c["presets"].values()) else {"state": "none"}, "usable": {"state": "none"}}})
        self._dump(c["parts_rel"], {**head, "parts": parts})
        pres = []
        for pid, (tier, ids) in c["presets"].items():
            picks = {i.split(".")[0]: i for i in sorted(ids, key=lambda i: SLOT_ORDER.index(i.split(".")[0]))}
            assert len(picks) == len(ids), f"{pid}: two parts in one slot"
            pres.append({"id": pid, "race": c["race"], "role": c["role"], "tier": tier, "maxTriangles": self.cap, "picks": picks})
        self._dump(c["presets_rel"], {"generatedBy": f"tools/gen/characters/{c['script']} --write-data; presets of {c['parts_rel']}", "kit": "robelior-enemies",
                                      "tiers": c["tier_note"], "presets": pres})

    @staticmethod
    def _dump(rel, data):
        (EC.REPO / rel).write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8", newline="\n")

    def status(self):
        if not self.c.get("uploaded", True):
            return "built in Blender, rendered and compared with the owner's sheet; not uploaded, not imported or tested in Studio; not wired into the game, no rig or animation"
        seen = "loaded in a Studio edit view (static)" if self.c.get("seen", True) else "not loaded or tested in Studio"
        game = f"wired behind switch EldoriaEnemyRigs (default off); {self.c.get('played', 'rig and clips not Studio-tested')}" if self.c.get("wired") else "not wired into the game, no rig or animation"
        old = "" if self.c.get("current_ids") else "; the uploaded ids are the previous head version (not re-uploaded)"
        return f"built in Blender, rendered and compared with the owner's sheet; uploaded {self.c.get('upload_date', '2026-12-29')}, {seen}; {game}{old}"

    def write_spec(self, rig, meshes, preset, summaries):
        c, D = self.c, self.D
        rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]  # noqa: E731
        lo, hi = EC.figure_extent(D, meshes)
        tri = {n: len(m["f"]) for n, m in meshes.items()}
        tops = self.tops(meshes)
        spec = {
            "id": c["id"], "category": "character-body", "description": c["description"],
            "status": self.status(),
            "source": c["blend_rel"], "generator": f"tools/gen/characters/{c['script']} (shared body: tools/gen/characters/enemy_toy_common.py; helpers: {c.get('helpers', 'enemy_common.py')})",
            "provenance": "procedural, own work: generated by the script above on top of the pinned generator of commit " + EC.DEPS_COMMIT + "; the owner's design sheet was looked at for shape, colours, face and clothing only. Nothing was traced, projected or copied from it, and the sheet is not part of the repository.",
            "license": "project licence (see LICENSE); no third-party content",
            "base": {"status": "PROVISIONAL", "sourceCommit": EC.DEPS_COMMIT, "sourceBranch": "feat/robelior-characters", "blobHashes": dict(sorted(EC.EXPECTED_BLOBS.items())),
                     "reused": ["R15 rig and frame (robelior_human.Rig with the own SCALES, Frame, Kit, fist)", "bake_kit (export_robelior_kit)", "toy helpers (toy_lib)"], "newlyBuilt": ["all other meshes"]},
            "sharedHead": {"sourceCommit": HEAD_COMMIT, "blobHashes": dict(sorted(HEAD_BLOBS.items())), "module": "robelior_head.Form (widths lower = upper = 1)",
                           "reused": ["head form, brows, smirk mouth, front laying (on)"], "lighter": ["head mesh", "eyes", "neck"], "crownLiftStuds": round(self.figure(rig).lift, 4)},
            "tierPalette": {"tier": preset["tier"], "tiers": c["tiers"]},
            "partsFile": c["parts_rel"], "presetsFile": c["presets_rel"], "preset": preset["id"], "presets": summaries,
            "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
            "units": {"blender": "metre", "studM": D.X.STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
            "forwardAxisBlender": "-Y", "meshOrigin": "R15 part centre (rest pose) of the part the mesh belongs to",
            "colouring": "per-corner vertex colours (sRGB numbers, attribute EldoriaBake; 'Color' holds the linear render colour); all meshes are kind fixed, soft occlusion baked in",
            "heightStuds": round(EC.head_top(rig), 3), "headMeshTopStuds": tops["head"], "targetHeadTopStuds": c["target"], "gearTopsStuds": {k: v for k, v in tops.items() if k != "head"},
            "figureHeightStuds": round(float(hi[2]), 3), "hipJointStuds": round(float(rig.pivot["LeftUpperLeg"].z), 3),
            "restExtentStuds": [round(float(q), 3) for q in (hi - lo)[[0, 2, 1]]],
            "triangleBudget": {"maxPerMesh": MAX_MESH_TRIANGLES, "maxTotal": self.cap},
            "maxTrianglesPerMesh": MAX_MESH_TRIANGLES, "maxTriangles": self.cap, "triangles": sum(tri.values()), "meshCount": len(meshes),
            "partScales": {p: [round(x, 6) for x in rig.s[p]] for p in D.PARTS},
            "jointPivotsStuds": {p: rob(v) for p, v in rig.pivot.items()}, "partCentresStuds": {p: rob(v) for p, v in rig.centre.items()},
            "r15Parts": list(D.PARTS), "weapons": [], "weaponNote": c["weapon_note"],
            "validation": f"assets prepare was NOT run; replaced by the generator asserts (15 R15 parts, feet at z = 0, head part and head mesh top {c['target']} studs, triangle caps, mesh name length, no absolute paths in the .blend) and {self.test}; nonManifoldEdges are measured per mesh",
            "collision": "none defined (visual parts only); for gameplay use the standard R15 hit boxes",
            "meshes": [{"name": n, "r15Part": m["key"][2], "slot": m["key"][0], "option": m["key"][1], "kind": m["key"][3], "triangles": tri[n],
                        "sizeStuds": D.X.part_info(rig, m, n)["size"], "nonManifoldEdges": EC.non_manifold_edges(D, m)} for n, m in sorted(meshes.items())],
        }
        (EC.REPO / f"assets/specs/{c['id']}.json").write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")

    # -------- command line
    def main(self, argv):
        c, D = self.c, self.D
        ap = argparse.ArgumentParser(prog=c["script"])
        for k in ("--render", "--views", "--preset", "--render-presets", "--deps", "--head-deps"):
            ap.add_argument(k)
        ap.add_argument("--res", type=int, default=800)
        ap.add_argument("--samples", type=int, default=40)
        for k in ("--stats", "--save", "--list", "--write-data", "--no-check"):
            ap.add_argument(k, action="store_true")
        a = ap.parse_args(argv)
        views = (a.views or "all").split(",")
        stand = {**D.X.BASE_POSE, "LeftUpperArm": self.stand_arms, "RightUpperArm": self.stand_arms, "LeftLowerArm": (-6, 0, 0), "RightLowerArm": (-6, 0, 0), "LeftUpperLeg": (0, -1, 0), "RightUpperLeg": (0, -1, 0)}
        D.bpy.ops.wm.read_factory_settings(use_empty=True)
        if a.write_data:
            self.write_data()
            print("WROTE", c["parts_rel"], c["presets_rel"])
            return
        ids = list(EC.load_kit_data(c["parts_rel"], c["presets_rel"])[1])
        if a.list:
            for pid in ids:
                r = self.summarise(pid)
                print(f"PRESET {r['id']}: {r['triangles']} triangles in {r['meshCount']} meshes (cap {r['maxTriangles']}), tier {r['tier']}")
            return
        if a.render_presets:
            for pid in ids:
                rig, meshes, _ = self.build_meshes(pid)
                EC.render(D, rig, meshes, sorted(meshes), Path(a.render_presets).resolve() / pid, ["front"], a.res, a.samples, stand, top_pad=1.0)
            return
        summaries = [self.summarise(pid) for pid in ids] if a.save else []
        rig, meshes, preset = self.build_meshes(a.preset or c["default"])
        tri = sum(len(m["f"]) for m in meshes.values())
        print(f"ENEMY {c['name']} {preset['id']}: {len(meshes)} meshes, {tri} triangles; head part top {EC.head_top(rig):.3f}, tops {self.tops(meshes)}, figure top {EC.figure_extent(D, meshes)[1][2]:.3f}")
        if a.stats:
            for n in sorted(meshes):
                print(f"  {n}: {len(meshes[n]['f'])}")
        if not a.no_check:
            self.check(rig, meshes, preset)
        if a.save:
            assert preset["id"] == c["default"]
            EC.save_blend(D, c["id"], rig, meshes, EC.REPO / c["blend_rel"])
            self.write_spec(rig, meshes, preset, summaries)
            print("SAVED", c["blend_rel"])
        if a.render:
            EC.render(D, rig, meshes, sorted(meshes), Path(a.render).resolve(), views, a.res, a.samples, stand, top_pad=1.0)
