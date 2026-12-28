"""Modular Robelior elf man (design sheet 18, hero: Waldlaeufer): VISUAL DRAFT, built on the human builders of robelior_human.py.

Run (Blender headless; writes ONLY pictures, never an .blend, GLB or manifest):

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/robelior_elf.py -- --render DIR [--views all|a,b,c] [--sheet SHEET-18.webp] [--res 700] [--samples 36]

It imports export_robelior_kit (side-effect free) for bake_kit, dress and shot_figure, but never calls its main, save_blend or write_spec.
Meshes follow <slot>__<option>__<Part>__<skin|hair|fixed>. Part scales: the table SCALE_MULT below (multiples of the human scales of robelior-fit.json, applied in-process via R.Rig; the json is NOT edited, SCALE_MULT is a proposed fit change).
Skin: the skin meshes keep the human neutral tint ratios; the elf tone (#F0C498) is passed to dress() as the wearing tone (ELF_TONE).
Head: the shared rounded head without a nose (robelior_head.Form, lower = upper = 1). Hair, ears and circlet are modelled on the old block and carried onto it.
Beards are not built (clean-shaven). Own procedural work, deterministic.
"""
import argparse
import contextlib
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_robelior_kit as E  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_head as HD  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_lib as T  # noqa: E402
from toy_lib import A, Block, Comp, ball, curve, frame, mix, plate, sheet, step, sweep, unit  # noqa: E402

GREEN_D, GREEN, GREEN_L = "#1E2F17", "#2C4420", "#3F5A2A"           # olive cloth, sampled from the sheet (#3A4F24, #4A5C2E in light)
PANEL, PANEL2 = "#2A3022", "#2E261C"                                 # dark embroidered leather (chest panel, bracers) and greaves
GOLD, GOLD2, GEM = "#C8A24A", "#8F6F2E", "#2E8A6E"
FLETCH, FLETCH_G = "#B4532A", "#4E7038"
LEAF = "#3F7A3A"
BROWN_L, BROWN_B = "#30251f", "#241a14"
BELT, BELT2 = "#5A3A20", "#3a2414"
BOOT, BOOT2 = "#3f2a1c", "#2f1f14"
CAPE_G, CAPE_L = "#274A20", "#1B3320"
# the ONE named override table: elf part scales as multiples of the human scales, set so that belt and chin (in head block widths) sit where sheet 18 has them (see ratio_table)
SCALE_MULT = {"Head": (1.17, 1.095, 1.213), "UpperTorso": (.87, .94, 1.0), "LowerTorso": (.868, .94, 1.0), "UpperArm": (.82, 1.10, .95),
              "LowerArm": (.82, 1.10, .95), "Hand": (.95, 1.0, 1.0), "UpperLeg": (.90, 1.04, 1.0), "LowerLeg": (.94, 1.04, 1.02), "Foot": (1.10, 1.0, 1.05)}
# sheet 18 in sheet pixels (1536 wide): head block width from the exploded modules and the back view, heights above the soles from the front hero (checked on the left view)
SHEET_PX = {"head block width": 72, "belt centre": 126, "chin": 202, "hair top": 271}


def elf_scales():
    h = R.fit_scales("human")
    return {k: tuple(round(a * b, 4) for a, b in zip(h[k], SCALE_MULT[k])) for k in h}


def ratio_table(base, rig):
    """Print sheet pixel ratios next to the rig landmarks, both in head block widths above the soles."""
    k = lambda ax, i: rig.s["Head"][i] / base.s["Head"][i]  # noqa: E731
    wid = 2 * HD.FORM["halfWidth"] * k("z", 1)                       # the form is given in units of the head height scale
    chin = rig.centre["Head"].z + (base.pivot["Head"].z + HD.CHIN - base.centre["Head"].z) * k("z", 1)
    top = rig.centre["Head"].z + (base.pivot["Head"].z + 1.62 + HD.CROWN - HD.OLD_CROWN - base.centre["Head"].z) * k("z", 1)
    belt = rig.centre["LowerTorso"].z + (base.pivot["UpperTorso"].z - .02 - base.centre["LowerTorso"].z) * rig.s["LowerTorso"][1] / base.s["LowerTorso"][1]
    print(f"RATIO TABLE (above the soles, in head block widths; sheet width {SHEET_PX['head block width']} px, rig width {wid:.3f} studs)")
    for name, z in (("belt centre", belt), ("chin", chin), ("hair top", top)):
        a, b = SHEET_PX[name] / SHEET_PX["head block width"], z / wid
        print(f"  {name:12} sheet {SHEET_PX[name]:4} px = {a:.2f} | rig {z:.3f} studs = {b:.2f} | {100 * (b / a - 1):+.1f} %")


# camera azimuth/elevation per sheet view: hero = the turned front hero (we see his right flank and the cape on the left), left/right = the "Links"/"Rechts" panels
SHEET_VIEWS = {"hero": (-25, 5), "back": (180, 5), "left": (90, 5), "right": (-90, 5)}
ELF_TONE = {"skin": [240, 196, 152], "skinShade": [200, 152, 112]}
HAIRS = {  # id -> (gaps, clumps, tips); tips = the tint the hair meshes store their ratios against
    "elf_m_cream_long": ("#BF966C", "#E2C09A", "#F2DABB"),
    "elf_m_auburn_braid": ("#5a2410", "#8a3a1a", "#B4532A"),
    "elf_m_black_sidebraid": ("#0d0c11", "#1d1c25", "#363440")}
FACES = ["elf_m_calm", "elf_m_smile", "elf_m_stern"]
EARS = ["elf_long", "elf_long_gold"]
OUTFIT = "ranger_green"
WORN_OPTIONS = ("ranger_green", "trousers_brown", "leather_gold", "leaf_green", "boots_ranger", "ranger_quiver", "greaves_leaf")


@contextlib.contextmanager
def patched(mod, **kw):
    old = {k: getattr(mod, k) for k in kw}
    for k, v in kw.items():
        setattr(mod, k, v)
    try:
        yield
    finally:
        for k, v in old.items():
            setattr(mod, k, v)


def rekey(kit, option):
    """Return a Kit whose rows carry another option id."""
    k = R.Kit()
    for (slot, _o, part, kind), comps in kit.rows.items():
        k.put(slot, option, part, kind, comps)
    return k


def merge(dst, src):
    for key, comps in src.rows.items():
        dst.rows.setdefault(key, []).extend(comps)


HAIR_B = {}                   # style -> HairBuilder (kept for the proof)
HEM_Z = None                  # cape hem height in the base figure
HEAD = None                   # the shared head (robelior_head.Form) in the elf's proportion; set by set_head_fit()
SKIRT = .34                   # coat skirt below the hip joint, base studs (the flaps hang up to .22 lower): short, so the legs show
HEAD_S, HEAD_C = None, None  # head part scale (new/base, Blender x, y, z) and base head centre; set by set_head_fit()


def set_head_fit(base, rig):
    global HEAD_S, HEAD_C, HEM_Z, HEAD
    HEAD = HD.Form(base.pivot["Head"].z, HD.proportion(base, rig))
    HEM_Z = base.centre["LowerTorso"].z + (.52 - rig.centre["LowerTorso"].z) * base.s["LowerTorso"][1] / rig.s["LowerTorso"][1]
    s, o = rig.s["Head"], base.s["Head"]
    HEAD_S, HEAD_C = A([s[0] / o[0], s[2] / o[2], s[1] / o[1]]), A(base.centre["Head"][:])


def sm(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def hair_map(comps, z0, kx=0.0, ky=.5):
    """Head-local hair space -> kit space. Above z0 everything scales with the head (so hair keeps hugging the shell); below z0 the hair keeps its world
    length (z is stretched by 1/HEAD_S.z, continuous at z0) and its width/depth blend (over .6 studs) to the share kx/ky of the head scale."""
    s, c = HEAD_S, HEAD_C
    for cp in comps:
        v = cp.v
        b = sm((z0 - v[:, 2]) / .6)
        o = v.copy()
        o[:, 0] = c[0] + (v[:, 0] - c[0]) / s[0] ** (kx * b)
        o[:, 1] = c[1] + (v[:, 1] - c[1]) / s[1] ** (ky * b)
        o[:, 2] = np.where(v[:, 2] < z0, z0 + (v[:, 2] - z0) / s[2], v[:, 2])
        cp.v = o
    return comps


def hem_z(z0, x, y):
    """Hairline height by direction: high at the centre parting (z0+1.27), falling to the temples (z0+.93, the ear stays free), low at the nape (z0+.39)."""
    az = np.degrees(np.arctan2(np.abs(np.asarray(x, float)), -np.asarray(y, float)))
    return z0 + 1.27 - .34 * sm(az / 62) - .54 * sm((az - 105) / 35)


def tri_bvh(comps):
    V, F, off = [], [], 0
    for c in comps:
        V += [tuple(p) for p in c.v]
        F += [(off + q[0], off + q[i], off + q[i + 1]) for q in c.f for i in range(1, len(q) - 1)]
        off += len(c.v)
    return BVHTree.FromPolygons(V, F)


# ---------------------------------------------------------------- 2D leaf ornaments
def leaf2d(cx, cz, L, Wd, ang, n=9):
    u = np.linspace(0, 1, n)
    hw = Wd * np.sin(np.pi * u) ** .8 * (1 - .25 * u)
    pts = [(a * L, h) for a, h in zip(u, hw)] + [(a * L, -h) for a, h in zip(u[::-1][1:-1], hw[::-1][1:-1])]
    ca, sa = math.cos(math.radians(ang)), math.sin(math.radians(ang))
    return [(cx + x * ca - z * sa, cz + x * sa + z * ca) for x, z in pts]


# ---------------------------------------------------------------- faces and ears
def elf_face(kit, option):
    e = option.removeprefix("elf_m_")
    if e == "calm":                                                  # the shared calm face with flatter brows
        e = dict(HD.EXPRESSIONS[e], brows=(.55, .0))
    skull, feat = HD.face(HEAD, R.SKIN, e, HD.BROW)
    kit.put("face", option, "Head", "skin", [skull, HD.neck(HEAD, R.SKIN)])
    kit.put("face", option, "Head", "fixed", feat)


def elf_ears(kit, f):
    """Long ears that sweep up and mostly back, with a hollow in a warmer tone; the gold variant adds a rim, a cuff and a gem."""
    z0 = f.z0
    for opt in EARS:
        skin, gold = [], []
        for s in (-1, 1):
            path = A([(s * .60, .02, z0 + .60), (s * .86, .20, z0 + .66), (s * 1.22, .36, z0 + .78), (s * 1.64, .54, z0 + .95)])
            face = unit(A([s * .50, -.86, .05]))
            wid = lambda k: .25 * (1 - k) ** .80 * (.80 + .20 * step(0, .25, k)) + .006  # noqa: E731
            skin.append(sweep(path, wid, lambda k: .070 * (1 - k) ** .5 + .008, face, R.SKIN, 10, 16, 2.3))
            q = curve(path, 14)
            skin.append(sweep(q[2:11] + face * .040 - A([0, 0, .015]), lambda k: .150 * (1 - k) ** .8 * (.45 + .55 * step(0, .3, k)) + .004, .034, face, mix(R.SKIN, "#c0673f", .38), 8, 12, 2.2, ends=.05))
            if opt == "elf_long_gold":
                kk = np.linspace(0, 1, 14)
                up = unit(np.cross(face, unit(path[-1] - path[0])) * -s)
                up = up if up[2] > 0 else -up
                gold.append(sweep([q[i] + up * float(wid(kk[i])) + face * .02 for i in range(4, 14)], .026, .030, face, GOLD, 6, 16, 2.4, ends=.05))
                gold.append(ball(tuple(q[4] + face * .085 - up * .10), (.075, .075, .075), GOLD, 10, 8))
                gold.append(ball(tuple(q[4] + face * .130 - up * .10), (.045, .045, .045), GEM, 8, 6))
        HD.carry(HEAD, skin + gold, "B")
        kit.put("ears", opt, "Head", "skin", skin)
        if gold:
            kit.put("ears", opt, "Head", "fixed", gold)


# ---------------------------------------------------------------- hair
def braid(pts, r, n, colA, colB, N=(0, 1, 0), seg=(10, 7)):
    """A plait: a core strand and n smooth, overlapping drops that lean in from the left and the right in turn; r(k) is the half width. N: the direction the plait faces (one, or one per point of pts)."""
    P = A(pts, float)
    q = curve(np.hstack([P, np.broadcast_to(A(N, float), P.shape)]), n)
    q, nn = q[:, :3], q[:, 3:]
    t = unit(np.gradient(q, axis=0))
    nn = unit(nn - t * (nn * t).sum(1)[:, None])
    s = np.cross(t, nn)
    pitch = np.linalg.norm(np.diff(q, axis=0), axis=1).mean()
    out = [sweep(P, lambda k: r(k) * .86, lambda k: r(k) * .55, N, mix(colA, colB, .7), 6, 11, 2.2, ends=.02)]
    for i in range(n):
        rr, sg = r(i / (n - 1)), 1 if i % 2 else -1
        ax = unit(t[i] - s[i] * sg * .52)                                  # the drop runs from the outside down to the middle
        out.append(ball(tuple(q[i] + s[i] * sg * rr * .42 + nn[i] * rr * .12), (rr * .68, rr * .62, max(rr * 1.05, pitch * 1.35)), colA if i % 2 else mix(colA, colB, .55), *seg, 2.15, frame(tuple(ax), tuple(nn[i]))))
    return out


class HairBuilder:
    """Shell (closes the skull) + crown (two smooth, softly grooved halves that fall from a centre parting) + long lens-shaped locks."""
    LOCKS = 7                 # raised strands per crown half

    def __init__(self, f, style):
        self.f, self.z0 = f, f.z0
        self.g, self.c, self.t = HAIRS[style]
        self.sk = R.Skull(f, "B")
        self.cen = A([0, 0, f.z0 + .72])
        skull = self.sk.solid(R.SKIN, m=5, arc=8, flat=4, seg=7)
        self.skull_bvh = tri_bvh([skull])
        self.hem = lambda x, y: hem_z(self.z0, x, y)
        self.shell = self.make_shell()
        nv = len(self.shell.v)
        self.bvh = tri_bvh([Comp(self.shell.v, [q for q in self.shell.f if nv - 2 not in q], self.c)])   # without the lid fan at the hem (it lies inside the head)
        self.out = [self.shell]
        self.scalp_comps = []

    def skull_r(self, d):
        return self.skull_bvh.ray_cast(Vector(self.cen), Vector(d), 6.0)[3]

    def dome_r(self, d):
        """Radius of the smooth hair dome: a soft ellipsoid blended with the skull, so the crown is round but never cuts into the head."""
        up = .90 if d[2] > 0 else 3.0
        e = (abs(d[0] / .83) ** 2.7 + abs(d[1] / .80) ** 2.7 + abs(d[2] / up) ** 2.7) ** (-1 / 2.7)
        return (e ** 10 + (self.skull_r(d) + .055) ** 10) ** .1

    def hem_dir(self, az, drop):
        """Unit direction (from the head centre) that meets the skull at the hairline minus drop, at azimuth az (0 front, 90 his left, 180 back; degrees)."""
        a, lo, hi = math.radians(az), -1.2, 1.4
        ux, uy = math.sin(a), -math.cos(a)
        zh = float(self.hem(ux, uy)) - drop
        for _ in range(26):
            e = (lo + hi) / 2
            d = A([ux * math.cos(e), uy * math.cos(e), math.sin(e)])
            if self.cen[2] + self.skull_r(d) * d[2] < zh:
                lo = e
            else:
                hi = e
        return d

    def carried_hem(self, n=91):
        """Hairline on the shared head: the hairline points of the old block, carried; returns height as a function of x, y."""
        p = A([self.cen + d * self.skull_r(d) for d in (self.hem_dir(a, 0) for a in np.linspace(0, 180, n))])
        c = Comp(np.vstack([p, p + [0, 0, .01]]), [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)], self.c)
        HD.carry(HEAD, [c], "B")
        az = np.degrees(np.arctan2(np.abs(c.v[:n, 0]), -c.v[:n, 1]))
        return lambda x, y: np.interp(np.degrees(np.arctan2(np.abs(x), -y)), az, c.v[:n, 2])

    def make_shell(self, n=40, m=9):
        rows = np.zeros((m, n, 3))
        for j in range(n):
            az = 360.0 * j / n
            d0 = self.hem_dir(az if az <= 180 else az - 360, 0)
            e0 = math.asin(d0[2])
            for i in range(m):
                e = e0 + (math.radians(88) - e0) * i / (m - 1)
                d = A([math.sin(math.radians(az)) * math.cos(e), -math.cos(math.radians(az)) * math.cos(e), math.sin(e)])
                rows[i, j] = self.cen + d * (self.skull_r(d) + .035)
        return T.grid(rows, mix(self.g, self.c, .5))

    def crown(self, nv=13, sub=5, amp=.040, swirl=0.0):
        """Every strand runs from the parting (front to whorl) over the dome to the hairline; the u direction walks from the forehead edge to the nape."""
        L = self.LOCKS
        wd = A([1 + .30 * math.sin(i * 2.3 + .6) for i in range(L)])
        b = np.r_[0, np.cumsum(wd)] / wd.sum()
        us, prof = [], []
        for i in range(L):
            x = np.arange(sub) / sub
            us += list(b[i] + (b[i + 1] - b[i]) * x)
            prof += list(np.sin(np.pi * x) ** .65)
        us, prof = A(us + [1.0]), A(prof + [0.0])
        for s in (-1, 1):
            P, col = np.zeros((len(us), nv, 3)), np.zeros((len(us), nv, 3))
            for i, u in enumerate(us):
                th = math.radians(-56 + 88 * u)
                d0 = A([0, math.sin(th), math.cos(th)])
                d1 = self.hem_dir(64 + 116 * u ** .95, .06)
                if i == len(us) - 1:
                    d1[0] = 0
                d1 = d1 * [s, 1, 1]
                om = math.acos(float(np.clip(d0 @ d1, -1, 1)))
                edge = float(step(-.02, .07, u))                       # rounded edge along the forehead
                for j in range(nv):
                    v = j / (nv - 1)
                    d = unit((math.sin((1 - v) * om) * d0 + math.sin(v * om) * d1) / math.sin(om))
                    r1, r0 = self.dome_r(d), self.skull_r(d) + .04
                    part = float(step(0, .16, v))                     # shallow valley at the parting
                    rim = float(1 - step(.80, 1.0, v)) ** .5
                    r = r0 + (r1 - r0) * (.70 + .30 * edge) * (.80 + .20 * part) * (.25 + .75 * rim) + amp * prof[i] * (.35 + .65 * part) * (.4 + .6 * rim)
                    P[i, j] = self.cen + d * r
                    col[i, j] = mix(mix(self.g, self.c, .55), mix(self.c, self.t, .65), float(.25 + .75 * prof[i]) * (.45 + .55 * part))
            nu = len(us)
            q = lambda a, e: a * nv + e  # noqa: E731
            fc = [[q(a, e), q(a, e + 1), q(a + 1, e + 1), q(a + 1, e)] for a in range(nu - 1) for e in range(nv - 1)]
            rim = [q(0, e) for e in range(nv)] + [q(a, nv - 1) for a in range(1, nu)] + [q(nu - 1, e) for e in range(nv - 2, -1, -1)] + [q(a, 0) for a in range(nu - 2, 0, -1)]
            pts = np.vstack([P.reshape(-1, 3), self.cen + [s * .05, 0, .12]])
            fc += [[rim[(a + 1) % len(rim)], rim[a], len(pts) - 1] for a in range(len(rim))]
            self.out.append(Comp(pts, fc, np.vstack([col.reshape(-1, 3), rgb_row(self.c)])).outward())
            self.scalp_comps.append(self.out[-1])

    def lock(self, P, w, h, tip=.45, m=18, N=None, root=.55, ridges=2, tone=0.0):
        """One thick soft lock: a domed cross section with shallow strand grooves, slim at the root, full in the middle, running out in a point."""
        P = A(P, float)
        if N is None:
            N = unit(P - np.stack([.25 * P[:, 0], 0 * P[:, 0], np.clip(P[:, 2], self.z0 + .3, self.z0 + .9)], 1))
        q = curve(np.hstack([P, np.broadcast_to(A(N, float), P.shape)]), m)
        p, nn = q[:, :3], q[:, 3:]
        t = unit(np.gradient(p, axis=0))
        nn = unit(nn - t * (nn * t).sum(1)[:, None])
        s = np.cross(t, nn)
        k = np.linspace(0, 1, m)
        shape = (root + (1 - root) * step(0, .30, k)) * np.where(k < tip, 1, 1 - np.clip((k - tip) / (1 - tip), 0, 1) ** 1.9) + .015
        thick = (.5 + .5 * step(0, .2, k)) * np.where(k < tip, 1, 1 - np.clip((k - tip) / (1 - tip), 0, 1) ** 2.4) + .03
        x = np.r_[np.linspace(-1, 1, 4 * ridges + 1), [.55, -.55]]
        top = 4 * ridges + 1
        g = .5 - .5 * np.cos(2 * math.pi * ridges * (x[:top] + 1) / 2)          # 0 in the grooves, 1 on the ridges
        y = np.r_[(1 - np.abs(x[:top]) ** 2.2) ** .55 * (.89 + .11 * g), [-.55, -.55]]
        pts = p[:, None] + s[:, None] * (w * shape[:, None] * x)[..., None] + nn[:, None] * (h * thick[:, None] * y)[..., None]
        n = len(x)
        col = np.zeros((m, n, 3))
        for i in range(m):
            base = mix(self.c, self.t, float(np.clip(.35 + .45 * k[i] + tone, 0, 1)))
            for j in range(n):
                col[i, j] = mix(mix(self.g, self.c, .6), base, float(.45 + .55 * g[j]) if j < top else .2)
        self.out.append(T.grid(pts, col))
        return self.out[-1]

    BACK = ((.45, .77), (.15, .87), (-.15, .99), (-.50, 1.08), (-1.0, 1.16), (-1.4, 1.17), (-1.9, 1.08))   # (height over the neck, depth): clears collar and cape, swings out, curls in

    def by(self, z):
        t = A(self.BACK)[::-1]
        return float(np.interp(z - self.z0, t[:, 0], t[:, 1]))

    def fall(self, x0, x1, zend, w, h, amp=.0, ph=0.0, dy=0.0, tip=.45, m=20, tone=0.0, waves=1.5):
        """A long lock from the back of the crown down the back; x0 root, x1 tip."""
        z0 = self.z0
        P = [(x0 * .80, .52, z0 + 1.10), (x0 * .98, .70 + dy, z0 + .78)]
        zs = np.linspace(z0 + .40, zend, 7)
        for i, z in enumerate(zs):
            k = i / 6
            x = x0 * 1.10 * (1 - k ** 1.6) + x1 * k ** 1.6 + amp * math.sin(waves * math.pi * k + ph) * min(1, 2.5 * k)
            P.append((x, self.by(z) + dy - .10 * k ** 3, z))
        N = [(p[0] * .55, 1.0, .25 if i < 2 else 0) for i, p in enumerate(P)]
        return self.lock(P, w, h, tip, m, unit(A(N)), .7, 2, tone)

    def back_mass(self, zc, drop, amp=.03, waves=1.5):
        """Filler body, then seven overlapping locks (the hem runs to a soft point: centre at zc, the outer ones end drop higher)."""
        z0 = self.z0
        zf = zc + .55 * drop
        P = [(0, .50, z0 + 1.0), (0, self.by(z0 + .4) - .08, z0 + .4), (0, self.by(z0 - .2) - .06, z0 - .2), (0, self.by((z0 + zf) / 2 - .2) - .05, (z0 + zf) / 2 - .2), (0, self.by(zf) - .07, zf)]
        self.out.append(sweep(P, lambda k: .66 * (1 - .75 * np.clip((k - .35) / .65, 0, 1) ** 1.6), .085, (0, 1, 0), mix(self.g, self.c, .55), 10, 16, 2.6, ends=.03))
        for i, xs in enumerate((-1, -.68, -.34, 0, .34, .68, 1)):
            up = drop * abs(xs) ** 1.3 + (.10 if i % 2 else 0) + .05 * math.sin(i * 2.1)
            self.fall(.66 * xs, .40 * xs, zc + up, .215 if i % 2 else .235, .13 if i % 2 else .165, amp, i * .55, .035 * (i % 2 == 0), .50 if i % 2 else .58, 17, .12 * math.sin(i * 1.9), waves)

    def sides(self, zend, amp=0.0):
        """Behind the ear: one lock per side that joins the mass on the back."""
        z0 = self.z0
        for s in (-1, 1):
            P = [(s * .62, .30, z0 + 1.10), (s * .80, .42, z0 + .72), (s * .82, .66, z0 + .28), (s * (.82 + amp), 1.02, z0 - .16), (s * (.76 - amp), 1.12, z0 - .60), (s * .64, 1.13, zend)]
            self.lock(P, .20, .13, .5, 18, unit(A([(s, .35, .2), (s, .45, 0), (s, .7, 0), (s * .6, 1, .1), (s * .4, 1, 0), (s * .3, 1, 0)])))

    def face_locks(self, w=.20, long=True, sides=(-1, 1)):
        """Locks beside the face: they leave the parting, frame the forehead and sweep under the ear and over the shoulder to the back."""
        z0 = self.z0
        for s in sides:
            up = [(s * .02, -.34, z0 + 1.48), (s * .23, -.70, z0 + 1.36), (s * .54, -.71, z0 + 1.16), (s * .76, -.46, z0 + .80), (s * .80, -.20, z0 + .46)]
            un = [(s * .3, -.4, 1), (s * .4, -.7, .8), (s * .7, -.8, .4), (s, -.6, .1), (s, -.3, .1)]
            if long:
                P, N = up + [(s * .81, .12, z0 + .20), (s * .83, .48, z0 + .09), (s * .84, .88, z0 - .02), (s * .82, 1.12, z0 - .38), (s * .78, 1.16, z0 - .78)], un + [(s, -.1, .3), (s, .2, .6), (s, .7, .6), (s * .7, 1, .2), (s * .5, 1, 0)]
            else:
                P, N = up + [(s * .81, .06, z0 + .12)], un + [(s, -.1, .1)]
            self.lock(P, w, .095, .62 if long else .45, 21, unit(A(N, float)), .22, 2, .1)
            P2 = [(s * .05, -.10, z0 + 1.50), (s * .42, -.36, z0 + 1.48), (s * .74, -.32, z0 + 1.10), (s * .82, -.12, z0 + .78), (s * .83, .14, z0 + .44), (s * .83, .45, z0 + .18)]
            self.lock(P2, w * .9, .07, .5, 12, unit(A([(s * .2, 0, 1), (s * .5, -.3, .9), (s, -.3, .4), (s, -.1, .1), (s, .1, .2), (s, .3, .3)])), .5, 2, -.05)


def rgb_row(c):
    return T.rgb(c)[None, :]


def elf_hair(kit, f, style):
    hb = HairBuilder(f, style)
    z0 = f.z0
    hb.crown()
    rings = []                                                  # gold braid rings: own mesh, not tinted with the hair
    if style == "elf_m_cream_long":
        hb.back_mass(z0 - 1.95, .78)
        hb.sides(z0 - 1.0)
        hb.face_locks(.21)
    elif style == "elf_m_auburn_braid":
        # full wavy hair to the shoulder blades; a plait runs from the parting over each temple and meets at the back, where a thick plait falls
        hb.back_mass(z0 - 1.10, .42, .045, 2.4)
        hb.sides(z0 - .72, .03)
        hb.face_locks(.20)
        cA, cB = hb.t, hb.c
        for s in (-1, 1):
            P = []
            for az, z in ((22, 1.30), (45, 1.24), (75, 1.18), (105, 1.12), (135, 1.02), (160, .92), (178, .84)):
                e = math.atan2(z - .72, .80)
                a = math.radians(az)
                d = A([math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)])
                P.append((hb.cen + d * (hb.dome_r(d) + .035)) * [s, 1, 1])
            hb.out += braid(P, lambda k: .130, 16, cA, cB, unit(A([p - hb.cen for p in P])), (8, 6))
        hb.out += braid([(0, .84, z0 + .85), (0, 1.02, z0 + .4), (0, hb.by(z0 - .2) + .19, z0 - .2), (0, hb.by(z0 - .8) + .19, z0 - .8), (0, hb.by(z0 - 1.35) + .10, z0 - 1.45)], lambda k: .20 - .07 * k, 16, cA, cB, seg=(8, 7))
        rings.append(ball((0, hb.by(z0 - 1.35) + .10, z0 - 1.43), (.15, .13, .06), GOLD, 10, 7, 2.4))
        hb.lock([(0, hb.by(z0 - 1.35) + .10, z0 - 1.40), (.01, hb.by(z0 - 1.35) + .10, z0 - 1.58), (0, hb.by(z0 - 1.35) + .06, z0 - 1.80)], .11, .09, .35, 9, (0, 1, 0), .8)
    else:
        # long black hair down the back; a thick plait with gold rings hangs over the shoulder on his left
        hb.back_mass(z0 - 1.55, .50, .03)
        hb.sides(z0 - .95)
        hb.face_locks(.20, sides=(-1,))
        hb.face_locks(.20, False, sides=(1,))
        P = [(.66, -.56, z0 + .95), (.80, -.60, z0 + .50), (.60, -.77, z0 + .08), (.32, -.86, z0 - .30), (.25, -.93, z0 - .76), (.24, -.95, z0 - 1.18)]
        hb.out += braid(P, lambda k: .155 - .045 * k, 23, hb.t, hb.c, (0, -1, 0))
        rings += [ball((.24, -.95, z0 - 1.16), (.135, .125, .06), GOLD, 10, 7, 2.4), ball((.575, -.785, z0 + .04), (.18, .16, .055), GOLD, 10, 7, 2.4)]
        hb.lock([(.24, -.95, z0 - 1.14), (.235, -.95, z0 - 1.30), (.23, -.93, z0 - 1.50)], .10, .085, .35, 9, (0, -1, 0), .8)
    hair_map(hb.out + rings, z0, .5, .5)
    HD.carry(HEAD, hb.out + rings, "B")
    for c in hb.out:
        c.sharp = 75                                            # soft shading across the strand grooves, hard only at the tips
    hb.snap = [Comp(c.v.copy(), c.f, hb.c) for c in hb.out]   # the bake scales the comps in place; the proof needs the head-local copy
    nv = len(hb.snap[0].v)
    hb.bvh = tri_bvh([Comp(hb.snap[0].v, [q for q in hb.snap[0].f if nv - 2 not in q], hb.c)])   # the carried shell without the lid fan at the hem
    hb.hem_new = hb.carried_hem()
    hb.snap_scalp = [hb.snap[i] for i, c in enumerate(hb.out) if any(c is q for q in hb.scalp_comps)]
    HAIR_B[style] = hb
    kit.put("hairstyle", style, "Head", "hair", hb.out)
    if rings:
        kit.put("hairstyle", style, "Head", "fixed", rings)


# ---------------------------------------------------------------- circlet
def leaf3d(c, ax, nrm, L, W, col, curl=.10):
    """A pointed leaf with a raised midrib: grows from c along ax, its face looks along nrm."""
    ax, nrm = unit(A(ax, float)), unit(A(nrm, float))
    c = A(c, float)
    P = [c, c + ax * L * .35 + nrm * curl * L * .5, c + ax * L * .7 + nrm * curl * L * .7, c + ax * L + nrm * curl * L * .3]
    col_ = lambda k: mix(mix(col, "#16280f", .35), mix(col, "#8fae4e", .22), k)  # noqa: E731
    return sweep(P, lambda k: W * np.sin(np.pi * np.clip(k, .02, 1) ** .72) ** .85 + .006, .022, nrm, col_, 6, 9, 1.35, ridge=.55)


def circlet(kit, f):
    """Leaf wreath on the hair: a twisted gold-green vine, two rows of real leaves (largest above the ears), berries, a gem on the forehead and one at the back."""
    hb = HAIR_B["elf_m_cream_long"]
    n = 72
    ring = []
    for i in range(n):
        az = -180 + 360.0 * i / n
        z = 1.20 - .19 * float(step(35, 100, abs(az))) + .02 * float(step(100, 180, abs(az)))
        a = math.radians(az)
        d = unit(A([math.sin(a) * .80, -math.cos(a) * .78, z - .72]))
        r = (hb.dome_r(d) + .055) if abs(az) > 38 else hb.skull_r(d) + .075 + .06 * float(step(24, 38, abs(az)))
        ring.append(hb.cen + d * r)
    ring = A(ring)
    rad = unit(np.stack([ring[:, 0], ring[:, 1], 0 * ring[:, 0] + .12], 1))
    tan = unit(np.roll(ring, -1, 0) - np.roll(ring, 1, 0))
    out = [sweep(ring, .040, .028, rad, GOLD, 6, 72, 2.4, True)]
    th = np.linspace(0, 2 * math.pi * 11, n, endpoint=False)
    out.append(sweep(ring + rad * (.030 + .022 * np.cos(th))[:, None] + A([0, 0, 1]) * (.055 * np.sin(th))[:, None], .034, .030, rad, "#3a4a1c", 5, 110, 2.0, True))
    bed = [i for i in range(n) if abs(-180 + 360.0 * i / n) >= 45]        # dark foliage bed behind the leaves, open at the forehead
    bed = [i for i in bed if i > n // 2] + [i for i in bed if i < n // 2]
    out.append(sweep(ring[bed] + rad[bed] * .012 + A([0, 0, .015]), .125, .022, rad[bed], "#22381a", 6, 64, 2.6, ends=.03))
    up = A([0, 0, 1.0])
    for i in range(n):
        az = -180 + 360.0 * i / n
        if abs(az) < 40 or abs(az) > 170 or i % 3:
            continue
        s = 1 if az > 0 else -1
        back = tan[i] * s                                            # leaves point from the forehead to the back
        big = 1.0 + .45 * math.exp(-((abs(az) - 85) / 26) ** 2)
        j = i // 3
        out.append(leaf3d(ring[i] + rad[i] * .03, back * .75 + up * (.75 + .25 * (j % 2)) + rad[i] * .22, rad[i] + up * .15, .27 * big, .072 * big, LEAF if j % 2 else GREEN_L))
        out.append(leaf3d(ring[i] + rad[i] * .035, back * 1.0 - up * (.08 + .04 * (j % 2)) + rad[i] * .05, rad[i], .22 * big, .068 * big, GREEN_L if j % 2 else LEAF))
        if j % 2:
            out.append(ball(tuple(ring[i] + rad[i] * .075 + tan[i] * .05), (.032, .032, .032), "#D59A35", 7, 5))
    dia = [(0, -.17), (.10, .0), (0, .13), (-.10, 0)]
    yf = float(ring[:, 1].min())
    zf = float(ring[n // 2, 2]) - .02
    front = [plate([[(x * 1.5, z * 1.45) for x, z in dia]], .030, .010, GOLD, 1), T.gem(dia, .055, GEM, .03)]
    for s in (-1, 1):                                                 # small gold wings beside the forehead gem
        front.append(plate([leaf2d(s * .10, .02, .34, .045, 12 if s > 0 else 168)], .022, .008, GOLD, 1))
    for g, dy in zip(front, (-.025, -.045, -.018, -.018)):
        g.v[:, 1] += yf + dy
        g.v[:, 2] += zf
    yb = float(ring[:, 1].max())
    rear = [plate([[(x * 1.9, z * 1.75) for x, z in dia]], .035, .012, GOLD, 1), T.gem([(x * 1.15, z * 1.15) for x, z in dia], .060, GEM, .03)]
    for g, dy in zip(rear, (.045, .075)):
        g.move(Matrix.Rotation(math.pi, 4, "Z"))
        g.v[:, 1] += yb + dy
        g.v[:, 2] += float(ring[0, 2]) + .02
    kit.put("headgear", "laurel_circlet", "Head", "fixed", HD.carry(HEAD, out + front + rear, "B"))


# ---------------------------------------------------------------- clothes
def bordered(poly, col, y, gold=.045, t=.030):
    """Gold-edged flat panel: poly = outline in XZ, laid on the surface y(x, z)."""
    P = A(poly, float)
    c = P.mean(0)
    e = np.roll(P, -1, 0) - P
    nrm = unit(np.stack([e[:, 1], -e[:, 0]], 1))
    if ((P - c) * nrm).sum() < 0:
        nrm = -nrm
    inner = []
    for i in range(len(P)):                                           # inset: intersection of the two shifted edges
        a, b = i - 1, i
        M = A([nrm[a], nrm[b]])
        inner.append(np.linalg.solve(M, A([nrm[a] @ P[i] - gold, nrm[b] @ P[i] - gold])))
    fine = lambda Q: [tuple(Q[i] + (Q[(i + 1) % len(Q)] - Q[i]) * k / 5) for i in range(len(Q)) for k in range(5)]  # noqa: E731
    return R.on([plate([fine(P)], t, .010, GOLD, 1)], y) + R.on([plate([fine(A(inner))], t, .008, col, 1)], lambda x, z: y(x, z) - .016)


def outfit(kit, f):
    w, b, z0 = f.w, f.torso, f.z0
    out = [f.torso.solid(GREEN_D, bevel=.05, top=.16, m=7, flat=4), f.torso.solid(GREEN, w + .16, w + 1.50, .03, .035, m=6, flat=4)]
    y = lambda x, z: b.y(x, z) - .050  # noqa: E731
    # dark embroidered front panel between two gold bands that open towards the shoulders
    pan = [(-.24, w + .16), (.24, w + .16), (.30, w + .75), (.52, w + 1.45), (-.52, w + 1.45), (-.30, w + .75)]
    fine = [tuple(A(pan[i]) + (A(pan[(i + 1) % 6]) - A(pan[i])) * k / 5) for i in range(6) for k in range(5)]
    out += R.on([plate([fine], .024, .008, PANEL, 1)], y)
    for s in (-1, 1):
        P = [(s * .24, w + .16), (s * .27, w + .48), (s * .32, w + .80), (s * .44, w + 1.18), (s * .55, w + 1.48)]
        out.append(sweep([(x, float(b.y(x, z)) - .070, z) for x, z in P], .050, .035, (0, -1, 0), GOLD, 6, 18, 3, ends=.02))
    vine = []
    for i in range(4):
        z = w + .26 + .19 * i
        vine += [plate([leaf2d(0, z, .20 + .015 * i, .030, a)], .02, .005, GOLD, 1) for a in (48, 132)]
    vine.append(plate([[(-.012, w + .22), (.012, w + .22), (.012, w + .98), (-.012, w + .98)]], .02, .005, GOLD2, 1))
    for s in (-1, 1):
        vine.append(plate([leaf2d(s * .62, w + .62, .28, .035, 90 + s * 22)], .02, .005, GOLD2, 1))
    out += R.on(vine, lambda x, z: b.y(x, z) - .068)
    # soft green collar (the rolled hood), crossing at a gold pendant
    ring = [(.60 * math.sin(a), .04 - .50 * math.cos(a), z0 - .06 - .10 * max(0, math.cos(a))) for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)]
    out.append(sweep(ring, .13, .10, [unit(A([p[0], p[1], .35])) for p in ring], GREEN, 9, 40, 2.4, True))
    for s in (-1, 1):
        P = [(s * .56, z0 - .16), (s * .36, w + 1.42), (s * .16, w + 1.20), (s * .02, w + 1.06)]
        Q = [(x, float(b.y(x, min(z, w + 1.42))) - .085, z) for x, z in P]
        out.append(sweep(Q, .115, .060, (0, -1, .15), GREEN_L, 8, 14, 2.6, ends=.05))
        out.append(sweep([(x - s * .085, yy - .045, z - .045) for x, yy, z in Q], .022, .022, (0, -1, 0), GOLD, 6, 14, 2.4, ends=.04))
    dia = [(0, -.13), (.085, 0), (0, .13), (-.085, 0)]
    pen = [plate([[(x * 1.35, z * 1.3) for x, z in dia]], .035, .010, GOLD, 1), T.gem([(x * .62, z * .62) for x, z in dia], .045, GEM, .02)]
    for g, dy in zip(pen, (-.17, -.20)):
        g.v[:, 1] += float(b.y(0, w + 1.04)) + dy
        g.v[:, 2] += w + 1.02
    kit.put("outfit", OUTFIT, "UpperTorso", "fixed", out + pen)
    pb = f.pelvis
    kit.put("outfit", OUTFIT, "LowerTorso", "fixed", bordered([(-.23, w - .02), (.23, w - .02), (.23, f.hp - .26), (0, f.hp - .54), (-.23, f.hp - .26)], GREEN, lambda x, z: pb.y(x, np.maximum(z, f.hp - .16)) - .20)
            + R.on([plate([leaf2d(0, f.hp - .36, .32, .055, 90)], .02, .005, GOLD, 1)] + [plate([leaf2d(0, f.hp - .30, .20, .035, a)], .02, .005, GOLD, 1) for a in (48, 132)], lambda x, z: pb.y(x, np.maximum(z, f.hp - .16)) - .238))
    kit.lr("outfit", OUTFIT, "UpperArm", "fixed", [f.uarm.solid(BROWN_B, f.sh - .72, f.sh - .56, .035, .03, m=2)])
    kit.lr("outfit", OUTFIT, "LowerArm", "fixed", [f.larm.solid(GREEN_D, bevel=.05, top=.24, m=4, seg=5)])
    hp = f.hp
    k = Block([(hp - SKIRT, f.xl + .055, 0, .490, .560, .18), (hp + .24, f.xl - .005, 0, .425, .480, .18)])
    flap = [(.10, hp + .16), (.92, hp + .16), (1.00, hp - SKIRT), (.62, hp - SKIRT - .05), (.20, hp - SKIRT - .22)]
    fy = lambda x, z: k.y(np.clip(x, f.xl - .28, f.xl + .32), np.clip(z, hp - SKIRT, hp + .24)) - .045 + .10 * np.clip(np.abs(x - f.xl) - .30, 0, 1)  # noqa: E731
    kit.lr("outfit", OUTFIT, "UpperLeg", "fixed", [k.solid(GREEN_D, bevel=.03, top=.10, m=4), k.solid(GOLD, hp - SKIRT - .01, hp - SKIRT + .06, .018, .02, m=2, seg=2)] + bordered(flap, GREEN, fy, .055, .030)
           + R.on([plate([leaf2d(.70, hp - SKIRT + .10, .22, .040, 60)], .02, .005, GOLD, 1), plate([leaf2d(.70, hp - SKIRT + .10, .20, .032, 10)], .02, .005, GOLD, 1)], lambda x, z: fy(x, z) - .04))


def pauldrons(kit, f):
    """Two rounded leaf shells that hug the shoulder; the lower edge is cut into leaf points with a gold rim."""
    out = []
    n, m = 48, 9
    az = np.linspace(-math.pi, math.pi, n, endpoint=False)              # 0 = outside, +-pi = towards the neck
    outw = .5 + .5 * np.cos(az)                                          # 1 outside, 0 inside
    for lo, amp, rx, ry, rz, cz, col, wv in ((-.52, .19, .46, .53, .30, -.17, GREEN_D, 5), (-.22, .17, .45, .51, .29, -.07, GREEN, 3)):
        c = A([f.xa - .04, 0, f.sh + cz])
        tooth = np.abs(((az / (2 * math.pi) * 2 * wv) + .5) % 1 - .5) * 2       # 0 at a leaf tip (one tip points straight outside), 1 between two leaves
        rim = lo + amp * tooth + (.22 - lo) * (1 - outw) ** 1.6
        ex = 2 / 2.6
        cs, sn = np.sign(np.cos(az)) * np.abs(np.cos(az)) ** ex, np.sign(np.sin(az)) * np.abs(np.sin(az)) ** ex
        rows = []
        for i in range(m):
            t = .10 + .90 * i / (m - 1)
            # quarter dome down to z 0, then nearly straight down (slightly flared) to the rim
            zt = np.where(rim < 0, rz * np.cos(np.minimum(t / .55, 1) * math.pi / 2) ** .8 + rim * np.clip((t - .55) / .45, 0, 1), rz + (rim * .9 - rz) * t)
            rr = np.sqrt(np.clip(1 - np.clip(zt / rz, 0, 1) ** 2.2, 0.0, 1)) + .10 * np.clip(-zt, 0, 1)
            rr = np.maximum(rr, .12 * t)
            rows.append(np.stack([c[0] + rx * rr * cs, c[1] + ry * rr * sn, c[2] + zt], 1))
        rows = A(rows)
        cen = A([c[0], c[1], c[2] - .1])
        inner = rows[::-1] - unit(rows[::-1] - cen) * .05
        out.append(T.grid(np.concatenate([rows, inner]), col))
        r = rows[-1]
        out.append(sweep(r + unit((r - cen) * [1, 1, 0]) * .010, .036, .036, unit((r - cen) * [1, 1, .0]), GOLD, 6, 96, 2.6, True))
        if col == GREEN:                                               # engraved leaf on the outside
            g = [plate([leaf2d(0, -.10, .30, .055, 90)], .02, .005, GOLD, 1)] + [plate([leaf2d(0, -.06, .20, .035, a)], .02, .005, GOLD, 1) for a in (42, 138)]
            for q in g:
                q.v = np.stack([c[0] + rx + .035 - q.v[:, 1] - .10 * np.clip(q.v[:, 2] / .2, 0, 1) ** 2, q.v[:, 0], c[2] + q.v[:, 2]], 1)
                out.append(q.outward())
    kit.lr("shoulders", "leaf_green", "UpperArm", "fixed", out)


def quiver(kit, f):
    """Leather quiver on the back behind his right shoulder; it leans outwards, the green-fletched arrows fan out beside the head."""
    w = f.w
    a, e = A([-.66, .80, w + .74]), A([-1.24, .88, w + 1.80])
    d = unit(e - a)
    out = [sweep([a, (a + e) / 2, e], .25, .22, (0, 1, 0), BELT, 10, 12, 2.6, ends=.03)]
    for k, r in ((.12, .27), (.60, .275), (.96, .30)):
        p = a + (e - a) * k
        out.append(sweep([p - d * .055, p + d * .055], r, r - .03, (0, 1, 0), BELT2, 10, 3, 2.6, ends=.03))
    for j in range(9):
        u, v = (j % 5 - 2) / 2, (j // 5) - .4
        st = e + A([d[2], 0, -d[0]]) * .15 * u + A([0, .11, 0]) * v - d * .15
        dd = unit(d * A([.72, 1, 1]) + A([.20 * u, .10 * v, .12]))
        L = .92 + .07 * math.sin(j * 2.3)
        out.append(sweep([st, st + dd * L], .026, .026, (0, 1, 0), BROWN_L, 5, 3, 2.2))
        for a_ in (0, 1, 2):
            n_ = frame(tuple(dd), (0, 1, 0)).T @ A([math.cos(a_ * 2.094), math.sin(a_ * 2.094), 0])
            out.append(sweep([st + dd * (L - .32) + n_ * .035, st + dd * (L - .18) + n_ * .055, st + dd * (L - .03) + n_ * .035], .10 * .5, .014, np.cross(dd, n_), FLETCH_G if j % 3 else "#7d9a55", 5, 6, 2.0, ends=.1))
        out.append(ball(tuple(st + dd * (L + .02)), (.042, .042, .085), FLETCH, 7, 6, 2.0, frame(tuple(dd), (0, 1, 0))))
    kit.put("quiver", "ranger_quiver", "UpperTorso", "fixed", out)


def legs(kit, f):
    kit.put("legs", "trousers_brown", "LowerTorso", "fixed", [f.pelvis.solid(BROWN_L, bevel=.10, top=.03, m=3)])
    kit.lr("legs", "trousers_brown", "UpperLeg", "fixed", [f.uleg.solid(BROWN_L, bevel=.22, top=.10, m=5, seg=5)])
    kit.lr("legs", "trousers_brown", "LowerLeg", "fixed", [f.lleg.solid(BROWN_L, bevel=.05, top=.22, m=4, seg=5)])


def cape_top(cloth):
    """Depth y(x, z) of the outer (back) face of a cape piece, read from its mesh."""
    bv = tri_bvh([cloth])

    def y(x, z):
        hit = [bv.ray_cast(Vector((a, 9.0, c)), Vector((0, -1, 0)))[0] for a, c in zip(np.ravel(x), np.ravel(z))]
        assert all(h is not None for h in hit), "the emblem leaves the cape piece"
        return A([h.y for h in hit]).reshape(np.shape(x))
    return y


def cape_plant(foot, H, top):
    """Three-leaf plant of sheet 18, H tall from the root point at height foot: broad pointed leaves with dark mid ribs on a stem that ends in a point.
    Every piece is a fine strip whose vertices follow the cape face top(x, z), so it lies flat over the folds; its underside is sunk .02 into the cloth."""
    def strip(P, left, right, h, col, m, lift=0.0):
        p = curve(A(P, float), m)
        t = unit(np.gradient(p, axis=0))
        k, u = np.linspace(-1, 1, 11), np.linspace(0, 1, m)
        half = np.where(k[None] < 0, right(u)[:, None], left(u)[:, None]) + .0015
        q = (p[:, None] + np.stack([-t[:, 1], t[:, 0]], 1)[:, None] * (k * half)[..., None]) * H
        x, z = q[..., 0], q[..., 1] + foot
        y = top(x, z)
        face = np.stack([x, y + lift + h * (1 - np.abs(k) ** 7 * .6), z], -1)
        back = np.stack([x, y - .02, z], -1)[:, ::-1]
        return T.grid(np.concatenate([face, back], 1), col)

    def outline(pts):                                                # half width over the length, smooth through the control points
        q = curve(A(pts, float), 80)
        return lambda u: np.interp(u, q[:, 0], np.maximum(q[:, 1], 0))
    blade = lambda wd: outline([(0, .10 * wd), (.18, .55 * wd), (.42, 1.0 * wd), (.60, .92 * wd), (.80, .50 * wd), (1, 0)])  # noqa: E731
    rib = lambda wd: (lambda u: wd * np.sin(np.pi * u ** .6))  # noqa: E731
    out = [strip([(0, .26), (0, .50), (0, .75), (0, 1.0)], blade(.135), blade(.135), .040, GOLD, 26),
           strip([(0, .0), (0, .12), (0, .26), (0, .44)], *[outline([(0, 0), (.25, .030), (.47, .062), (.62, .042), (.80, .024), (1, .010)])] * 2, .048, GOLD, 18),
           strip([(0, .43), (0, .55), (0, .68), (0, .84)], rib(.0125), rib(.0125), .010, CAPE_L, 16, .040)]
    for s in (-1, 1):
        P = A([(.02, .19), (.16, .285), (.30, .43), (.45, .635)])
        up, low = blade(.100), blade(.130)
        out.append(strip(P * [s, 1], *((up, low) if s > 0 else (low, up)), .040, GOLD, 26))
        R_ = curve(P, 41)[[10, 16, 23, 30]]
        out.append(strip(R_ * [s, 1], rib(.0115), rib(.0115), .010, CAPE_L, 16, .040))
    return out


def cape_elf(kit, f):
    """A-shaped cape with soft folds: narrow under the shoulders, wide at the hem, it leans away from the legs; gold border, three-leaf emblem and small hem leaves."""
    w, b = f.w, f.torso
    zt, zh = w + 1.50, HEM_Z                                          # hem .52 studs above the soles on the worn elf
    vw = (zt - w) / (zt - zh)
    lean = lambda z: np.where(z >= w, b.y(0, np.maximum(z, w), 1) + .13 + .10 * np.clip(1 - (z - w) / .8, 0, 1), .73 + .52 * ((w - np.minimum(z, w)) / (w - zh)) ** .9)  # noqa: E731

    def fn(u, v):
        s = 2 * u - 1
        z = zt + (zh - zt) * v + .10 * v ** 3 * (1 - s ** 2) * 1.4
        hw = .80 + .50 * v + .50 * v ** 2
        fold = .045 * v * np.cos(s * math.pi * 4)
        return np.stack([s * hw, lean(z) + fold - .30 * np.abs(s) ** 3 * v ** 1.5, z], -1)
    o = (0, 1, 0)

    def piece(va, vb, hem):
        g = lambda a, c: (lambda u, v: fn(a + (c - a) * u, va + (vb - va) * v))  # noqa: E731
        k = .010 if hem else 0
        res = [sheet(g(0, 1), .045 + k, CAPE_G, o, .03, 32, 10 if hem else 6, -.05)]
        res += [sheet(g(0, .032), .066 + k, GOLD, o, .022, 2, 12 if hem else 7, -.06), sheet(g(.968, 1), .066 + k, GOLD, o, .022, 2, 12 if hem else 7, -.06)]
        if hem:
            res.append(sheet(lambda u, v: fn(u, vb - .035 + .035 * v), .066 + k, GOLD, o, .022, 40, 2, -.06))
        return res
    surf = lambda x, z: lean(z) + .045 * np.clip((zt - z) / (zt - zh), 0, 1) * np.cos(x / (.80 + .50 * (zt - z) / (zt - zh) + .50 * ((zt - z) / (zt - zh)) ** 2) * math.pi * 4) + .075  # noqa: E731
    lower = piece(vw, 1, True)
    top, foot = float(lower[0].v[:, 2].max()), zh + .58              # the emblem stays wholly on the lower piece
    em = cape_plant(foot, 1.47, cape_top(lower[0]))
    assert max(q.v[:, 2].max() for q in em) < min(top, w) - .20, "the emblem must not cross the cut of the cape"
    lower += em
    for x in (-1.46, -.86, 0, .86, 1.46):
        zc = zh + .13 + .10 * (1 - (x / 1.8) ** 2)
        k = .80 if abs(x) == .86 else .55
        lower += R.on([plate([leaf2d(x, zc, .46 * k, .080 * k, 90)], .03, .008, GOLD, 1)] + [plate([leaf2d(x, zc + .05, .32 * k, .060 * k, a)], .03, .008, GOLD, 1) for a in (35, 145)],
                      lambda xx, z: surf(xx, z) - .30 * np.abs(xx / 1.75) ** 3 + .012)
    kit.put("cape", "leaf_green", "UpperTorso", "fixed", piece(0, vw + .03, False))
    kit.put("cape", "leaf_green", "LowerTorso", "fixed", lower)


def bracers_big(kit, f):
    """Large engraved bracers: dark olive cuffs with slim gold bands, a gold lozenge with a leaf on the outside, leaf engravings in front."""
    x, el, wr = f.xa, f.el, f.wr
    v = Block([(wr + .06, x, 0, .43, .45, .13), (el - .06, x, 0, .41, .43, .13)])
    out = [v.solid(PANEL, wr + .08, el - .06, 0, .03, m=4, arc=3), v.solid(GOLD, wr + .06, wr + .13, .028, .025, m=2, arc=3, seg=2), v.solid(GOLD, el - .12, el - .05, .028, .025, m=2, arc=3, seg=2)]
    zc = (wr + el) / 2
    loz = lambda k: [(0, zc - .24 * k), (.19 * k, zc), (0, zc + .24 * k), (-.19 * k, zc)]  # noqa: E731
    outside = [plate([loz(1), loz(.84)], .02, .005, GOLD, 1), plate([leaf2d(0, zc - .16, .32, .055, 90)], .02, .005, GOLD, 1)] + [plate([leaf2d(0, zc - .08, .18, .035, a)], .02, .005, GOLD, 1) for a in (45, 135)]
    for g in outside:
        g.v = np.stack([-g.v[:, 1] + x + .435, g.v[:, 0], g.v[:, 2]], 1)
        out.append(g.outward())
    out += R.on([plate([leaf2d(x + s * .05, zc - .16, .34, .04, 90 - s * 28)], .02, .005, GOLD, 1) for s in (-1, 1)], lambda xx, z: -.455)
    kit.lr("bracers", "leaf_green", "LowerArm", "fixed", out)


def greaves(kit, f):
    """Wide dark leather greaves with a pointed gold-edged knee and a gold leaf."""
    x, kn, an = f.xl, f.kn, f.an
    zb, zt = an + .34, kn - .04
    v = Block([(zb, x, 0, .435, .455, .16), (zt, x, 0, .425, .445, .16)])
    y = lambda xx, z: v.y(np.clip(xx, x - .40, x + .40), np.clip(z, zb, zt)) - .035  # noqa: E731
    out = [v.solid(PANEL2, zb, zt, 0, .03, m=4), v.solid(GOLD, zb, zb + .06, .022, .02, m=2, seg=2), v.solid(GOLD, zt - .05, zt + .01, .020, .02, m=2, seg=2)]
    out += bordered([(x - .32, zt - .24), (x, zt - .36), (x + .32, zt - .24), (x + .30, zt + .06), (x, zt + .20), (x - .30, zt + .06)], PANEL2, y, .045, .030)
    out += R.on([plate([leaf2d(x, zt - .24, .34, .055, 90)], .02, .005, GOLD, 1)] + [plate([leaf2d(x, zt - .16, .20, .035, a)], .02, .005, GOLD, 1) for a in (45, 135)], lambda xx, z: y(xx, z) - .036)
    kit.lr("shins", "greaves_leaf", "LowerLeg", "fixed", out)


def elf_fist(f, col, grow=0.0, cuff=0.0):
    """Fuller, rounder fist than the human one: soft knuckle edge, thumb laid across the front."""
    x, wr, g, c = f.xa, f.wr, grow, cuff
    P = lambda a, b, z: (x + a, b, wr + z)  # noqa: E731
    return [T.box(P(0, 0, -.06), (.245 + c, .255 + c, .13 + c * .6), .06, col[0], seg=4), T.box(P(0, .02, -.37), (.32 + g, .31 + g, .30 + g), .15, col[1], seg=6),
            T.box(P(-.225, -.17, -.29), (.125 + g, .13 + g, .20 + g), .10, col[1], frame((.10, -.22, 1), (0, 1, 0)), 5)]


def build_kit(f):
    kit = R.Kit()
    with patched(R, fist=elf_fist):
        R.body(kit, f)
    for o in FACES:
        elf_face(kit, o)
    elf_ears(kit, f)
    for s in HAIRS:
        elf_hair(kit, f, s)
    circlet(kit, f)
    outfit(kit, f)
    legs(kit, f)
    green = dict(STEEL=GREEN, STEEL2="#244A27", STEEL3=GREEN_L, GOLD=GOLD, GOLD2=GOLD2)
    with patched(R, **green, LEATHER=BELT, LEATHER2=BELT2):
        t = R.Kit()
        R.belt(t, f)
        hexa = [(0, -.32), (.24, -.12), (.22, .20), (0, .29), (-.22, .20), (-.24, -.12)]       # leaf buckle over the star plate
        bk = [plate([[(x, f.w - .02 + z) for x, z in hexa]], .05, .02, GOLD, 2), plate([[(x * .72, f.w - .02 + z * .72) for x, z in hexa]], .03, .01, GOLD2, 1),
              plate([leaf2d(0, f.w - .20, .36, .07, 90)], .03, .01, GOLD, 1)] + [plate([leaf2d(0, f.w - .14, .22, .045, a)], .03, .01, GOLD, 1) for a in (42, 138)]
        for q, dy in zip(bk, (-.72, -.75, -.775, -.77, -.77)):
            q.v[:, 1] += dy
        t.put("belt", "leather_star", "LowerTorso", "fixed", bk)
        merge(kit, rekey(t, "leather_gold"))
        t = R.Kit()
        pauldrons(t, f)
        merge(kit, t)
        bracers_big(kit, f)
    quiver(kit, f)
    greaves(kit, f)
    with patched(R, BOOT=BOOT, LEATHER2=BOOT2, GOLD=BELT, SOLE="#21160f"):
        t = R.Kit()
        R.footwear(t, f)
        merge(kit, rekey(t, "boots_ranger"))
    cape_elf(kit, f)
    return kit


# ---------------------------------------------------------------- pictures
def hair_hex(style):
    return E.hex_rgb(T.rgb(HAIRS[style][2]))


def render(rig, meshes, out, views, res, samples):
    out.mkdir(parents=True, exist_ok=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    want = set(views)
    mk = lambda *keys: [n for n, m in meshes.items() if (m["key"][0], m["key"][1]) in keys]  # noqa: E731
    body = sorted(n for n, m in meshes.items() if m["key"][0] == "body")
    worn = sorted(n for n, m in meshes.items() if m["key"][1] in WORN_OPTIONS)
    stand = dict(E.BASE_POSE, LeftUpperArm=(4, -3, 0), RightUpperArm=(4, -3, 0))   # arms hang closer to the body, as in the sheet
    cream = "elf_m_cream_long"

    sc = bpy.context.scene
    backdrop = bpy.data.objects["Backdrop"]

    def go(label, names, az, el=5, close=False, hair=cream):
        if label not in want and "all" not in want:
            return
        F = E.dress(rig, meshes, names, ELF_TONE["skin"], hair_hex(hair), mat)
        lb.pose_worn(F, stand)
        E.shot_figure(F, cam, tt, out / f"{label}.png", az, el, res, rig, close)
        if label.startswith("elf-") and label[4:] in SHEET_VIEWS:       # in-process mask pass: no backdrop, transparent film, alpha = silhouette
            backdrop.hide_render, sc.render.film_transparent, sc.cycles.samples = True, True, 8
            E.shot_figure(F, cam, tt, out / f"{label}-mask.png", az, el, res, rig, close)
            backdrop.hide_render, sc.render.film_transparent, sc.cycles.samples = False, False, samples
        E.clear(F)
    full = lambda hs, circ=True, ear="elf_long": body + worn + mk(("face", "elf_m_calm"), ("ears", ear), ("hairstyle", hs)) + (mk(("headgear", "laurel_circlet")) if circ else [])  # noqa: E731
    for v, (az, el) in SHEET_VIEWS.items():
        go(f"elf-{v}", full(cream), az, el)
    for fc in FACES:
        go(f"face-{fc}", body + mk(("face", fc), ("ears", "elf_long")), 0, close=True, hair=cream)
        go(f"face-{fc}-34", body + mk(("face", fc), ("ears", "elf_long_gold")), -32, close=True, hair=cream)
    for hs in HAIRS:
        circ = hs == cream
        names = body + mk(("face", "elf_m_calm"), ("ears", "elf_long_gold" if hs == "elf_m_black_sidebraid" else "elf_long"), ("hairstyle", hs)) + (mk(("headgear", "laurel_circlet")) if circ else [])
        for az, tag in ((0, "front"), (-30, "34"), (180, "back"), (90, "side")):
            go(f"hair-{hs}-{tag}", names, az, close=True, hair=hs)
        for az, tag in ((0, "front"), (180, "back")):
            go(f"hairfull-{hs}-{tag}", full(hs, circ, "elf_long_gold" if hs == "elf_m_black_sidebraid" else "elf_long"), az, hair=hs)
    go("ear-gold-close", body + mk(("face", "elf_m_calm"), ("ears", "elf_long_gold")) + mk(("hairstyle", "elf_m_black_sidebraid")), 90, close=True, hair="elf_m_black_sidebraid")


# ---------------------------------------------------------------- proof: sheet segmentation, proportion table, silhouette overlap, comparison picture
SHEET_BOX = {"hero": (150, 356, 112, 392), "back": (362, 556, 100, 392), "left": (580, 712, 100, 392), "right": (712, 870, 100, 392)}  # x0, x1, y0, y1 in sheet pixels (1536 wide)
FRACS = (.04, .14, .30, .46, .56, .66, .76, .84, .92)
FRAC_NAMES = ("boots", "shins", "knees", "hips", "waist", "chest", "shoulder", "neck", "head")


def load_rgba(path):
    im = bpy.data.images.load(str(path))
    return np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)[::-1].copy()


def save_rgb(arr, path):
    a = np.clip(arr, 0, 1)[::-1]
    im = bpy.data.images.new(Path(path).stem, a.shape[1], a.shape[0])
    rgba = np.ones((a.shape[0], a.shape[1], 4), np.float32)
    rgba[..., :3] = a[..., :3]
    im.pixels.foreach_set(rgba.reshape(-1))
    im.filepath_raw, im.file_format = str(path), "PNG"
    im.save()


def sheet_mask(px, scale, box):
    """Sheet silhouette: pixel differs from the cream/grey panel by colour saturation (max-min > .10; this keeps the pale blond hair and the skin) or darkness (luma < .62;
    keeps green/brown/gold, ignores the soft floor shadow). The dark title label (x < 422, y < 116) is blanked. Small specks are dropped by a 3x3 opening."""
    x0, x1, y0, y1 = (int(v * scale) for v in box)
    c = px[y0:y1, x0:x1, :3]
    m = ((c.max(2) - c.min(2)) > .10) | ((c * [.3, .59, .11]).sum(2) < .62)
    yy, xx = np.mgrid[y0:y1, x0:x1]
    m &= ~((xx < 422 * scale) & (yy < 116 * scale))
    up = lambda a, dy, dx: np.roll(np.roll(a, dy, 0), dx, 1)  # noqa: E731
    er = m.copy()
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            er &= up(m, dy, dx)
    op = er.copy()
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            op |= up(er, dy, dx)
    return op, c


def fit_bbox(m, c, H=500):
    ys, xs = np.where(m)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    m, c = m[y0:y1, x0:x1], c[y0:y1, x0:x1]
    W = max(1, round(m.shape[1] * H / m.shape[0]))
    ri, ci = np.linspace(0, m.shape[0] - 1, H).astype(int), np.linspace(0, m.shape[1] - 1, W).astype(int)
    return m[ri][:, ci], c[ri][:, ci], (x1 - x0, y1 - y0)


def profile(m):
    H = m.shape[0]
    return [round(100.0 * m[min(H - 1, int((1 - f) * H))].sum() / H, 1) for f in FRACS]


def analyze(out, sheet_path, views):
    img = bpy.data.images.load(str(sheet_path))
    w, h = img.size
    px = np.array(img.pixels[:], np.float32).reshape(h, w, 4)[::-1, :, :3].copy()
    rows, H = {"sheet": [], "mine": [], "overlay": []}, 500
    print("PROPORTIONS: silhouette width at height fraction from the soles, in % of figure height (soles to top of hair/quiver)")
    print("  view   | " + " ".join(f"{n:>8}" for n in FRAC_NAMES) + " | aspect w/h | IoU")
    for v in views:
        ms, cs = sheet_mask(px, w / 1536, SHEET_BOX[v])
        ms, cs, (bw, bh) = fit_bbox(ms, cs, H)
        save_rgb(np.repeat(ms[..., None] * 1.0, 3, 2), out / f"mask-sheet-{v}.png")
        al = load_rgba(out / f"elf-{v}-mask.png")
        col = load_rgba(out / f"elf-{v}.png")[..., :3]
        mm, cm, (rw, rh) = fit_bbox(al[..., 3] > .5, col, H)
        save_rgb(np.repeat(mm[..., None] * 1.0, 3, 2), out / f"mask-elf-{v}.png")
        W = max(ms.shape[1], mm.shape[1])
        pad = lambda a, fill=0: np.pad(a, [(0, 0), ((W - a.shape[1]) // 2, W - a.shape[1] - (W - a.shape[1]) // 2)] + [(0, 0)] * (a.ndim - 2), constant_values=fill)  # noqa: E731
        a, b = pad(ms), pad(mm)
        iou = (a & b).sum() / max(1, (a | b).sum())
        ov = np.zeros((H, W, 3), np.float32) + .1
        ov[a & b] = (.85, .85, .85)
        ov[a & ~b] = (.9, .2, .2)
        ov[~a & b] = (.2, .4, .95)
        ps, pm = profile(ms), profile(mm)
        print(f"  {v:6} S| " + " ".join(f"{x:8.1f}" for x in ps) + f" | {bw / bh:.3f}")
        print(f"  {'':6} R| " + " ".join(f"{x:8.1f}" for x in pm) + f" | {rw / rh:.3f}      | {iou:.3f}")
        rows["sheet"].append(pad(cs, .15))
        rows["mine"].append(pad(cm, .15))
        rows["overlay"].append(ov)
    line = {k: np.concatenate(r, 1) for k, r in rows.items()}
    save_rgb(np.concatenate([line["sheet"], line["mine"]], 0), out / "elf-vergleich.png")
    save_rgb(line["overlay"], out / "elf-overlay.png")
    print("elf-vergleich.png: sheet (top), render (bottom) at equal height; elf-overlay.png: red=sheet only, blue=render only, grey=both")


def pose_check(rig, meshes, limit=.08):
    worst = {st: pose_check_style(rig, meshes, st, limit) for st in HAIRS}
    bad = {st: w for st, w in worst.items() if w > limit}
    assert not bad, f"hair pose overrun above {limit}: {bad}"


def pose_check_style(rig, meshes, style, limit=.08):
    """Per export_robelior_kit pose: deepest vertex (studs) of pauldrons inside head/hair, hair inside body/clothes, cape inside body/clothes/pauldrons (every 3rd vertex)."""
    mat = lb.material()
    names = sorted(n for n, m in meshes.items() if m["key"][0] == "body" or (m["key"][1] in WORN_OPTIONS) or (m["key"][:2] in (("face", "elf_m_calm"), ("ears", "elf_long"), ("hairstyle", style), ("headgear", "laurel_circlet"))))
    print(f"POSE CHECK style {style}")
    F = E.dress(rig, meshes, names, ELF_TONE["skin"], hair_hex(style), mat)
    key = lambda n: meshes[n]["key"]  # noqa: E731
    head = [n for n in names if key(n)[2] == "Head" and key(n)[0] != "hairstyle"] + [n for n in names if key(n)[0] == "hairstyle"]
    other = [n for n in names if key(n)[0] not in ("hairstyle", "cape", "quiver", "headgear", "face", "ears")]
    isleg = lambda n: key(n)[2].endswith(("UpperLeg", "LowerLeg", "Foot"))  # noqa: E731
    upper, legs = [n for n in other if not isleg(n)], [n for n in other if isleg(n)]
    sets = {"pauldron~head+hair": ([n for n in names if key(n)[0] == "shoulders"], head),
            "hair~torso+arms+pauldron": ([n for n in names if key(n)[0] == "hairstyle"], upper),
            "cape~torso+arms+pauldron": ([n for n in names if key(n)[0] == "cape"], upper),
            "cape~legs(rigid cape)": ([n for n in names if key(n)[0] == "cape"], legs)}
    worst = 0.0
    for pose, pv in E.POSES.items():
        lb.pose_worn(F, pv)
        row = []
        for label, (A_, B_) in sets.items():
            bv = [E.bvh_of(F["objs"][b]) for b in B_]
            deep, who = 0.0, ""
            for a in A_:
                for pnt in E.world_points(F["objs"][a])[::3]:
                    ds = [E.depth_inside(b, pnt) for b in bv]
                    if max(ds) > deep:
                        deep, who = max(ds), f"{a.split('__')[0]}~{B_[int(np.argmax(ds))].split('__')[0]}__{B_[int(np.argmax(ds))].split('__')[2]} at z {pnt[2] / E.STUD:.2f} x {pnt[0] / E.STUD:.2f} y {pnt[1] / E.STUD:.2f}"
            if "cape" not in label:   # cape overruns are old: reported, not asserted
                worst = max(worst, deep)
            row.append(f"{label} {deep:.3f}" + (f" [{who}]" if deep > limit else ""))
        print(f"POSE {pose:11}: " + "; ".join(row))
    print(f"POSE CHECK {style}: deepest hair/pauldron value {worst:.3f} studs, limit {limit} -> {'OK' if worst <= limit else 'OVER LIMIT'}")
    E.clear(F)
    return worst


# ---------------------------------------------------------------- hair proof: (b) skull sampling, (a) enclosed background in the alpha mask, (c) contact sheet
def skull_samples(step=.03):
    sc = HEAD.solid(R.SKIN)
    V, cen = sc.v, sc.v.mean(0)
    P, N = [], []
    for q in sc.f:
        for i in range(1, len(q) - 1):
            p0, p1, p2 = V[q[0]], V[q[i]], V[q[i + 1]]
            nn = np.cross(p1 - p0, p2 - p0)
            ar = np.linalg.norm(nn)
            if ar < 1e-12:
                continue
            nn = nn / ar
            if nn.dot((p0 + p1 + p2) / 3 - cen) < 0:
                nn = -nn
            k = max(1, math.ceil(max(np.linalg.norm(p1 - p0), np.linalg.norm(p2 - p1), np.linalg.norm(p0 - p2)) / step))
            ii, jj = np.meshgrid(np.arange(k + 1), np.arange(k + 1))
            s = (ii + jj) <= k
            u, v = ii[s] / k, jj[s] / k
            P.append(p0 + np.outer(u, p1 - p0) + np.outer(v, p2 - p0))
            N.append(np.tile(nn, (len(u), 1)))
    return np.vstack(P), np.vstack(N)


def geometry_check(f, style, hb):
    """(b) Dense skull samples (grid <= .03) above the hairline; the ray along the outward normal must hit a hair component other than the shell.
    Clearance: distance of the scalp-lock vertices to the shell surface (a lock lies on the shell; its inner side sinks in a little)."""
    P, N = skull_samples()
    keep = P[:, 2] >= hb.hem_new(P[:, 0], P[:, 1]) + .03
    locks = tri_bvh(hb.snap[1:])
    miss = [p for p, n in zip(P[keep], N[keep]) if locks.ray_cast(Vector(p + n * 1e-3), Vector(n), 1.0)[0] is None]
    if miss:
        mm0 = np.array(miss)
        hh, xe, ye = np.histogram2d(mm0[:, 1], mm0[:, 2] - f.z0, bins=[np.linspace(-.7, .7, 8), [1.0, 1.05, 1.1, 1.15]])
        print("MISS histogram rows y -.7..-.5..-.3..-.1..+.1..+.3..+.5..+.7, cols z-z0 1.0-1.05/1.05-1.1/1.1-1.15:", hh.astype(int).tolist())
    mins, maxs = [], []
    for cp in hb.snap_scalp:
        d = np.array([hb.bvh.find_nearest(Vector(v))[3] for v in cp.v])
        mins.append(d.min())
        maxs.append(d.max())
    mm = np.array(miss) if miss else np.zeros((0, 3))
    if miss:
        u, cnt = np.unique(np.round(np.c_[mm[:, 0], mm[:, 1], mm[:, 2] - f.z0] / .1) * .1, axis=0, return_counts=True)
        print("MISS clusters (x, y, z-z0: count):", "; ".join(f"{a:.1f},{b:.1f},{c:.1f}: {n}" for (a, b, c), n in sorted(zip(u.tolist(), cnt.tolist()), key=lambda t: -t[1])[:10]))
    box = "" if not miss else f" bbox x {mm[:, 0].min():.2f}..{mm[:, 0].max():.2f} y {mm[:, 1].min():.2f}..{mm[:, 1].max():.2f} z-z0 {mm[:, 2].min() - f.z0:.2f}..{mm[:, 2].max() - f.z0:.2f}"
    print(f"PROOF-B {style}: skull samples {len(P)}, above hairline {int(keep.sum())}, without lock hit {len(miss)}{box}; scalp locks {len(hb.snap_scalp)}, "
          f"max lock-to-shell clearance (per-lock min vertex distance) {max(mins):.3f}, max vertex distance {max(maxs):.3f}, floating locks (min > .05): {sum(1 for x in mins if x > .05)}, "
          f"hair faces {sum(len(q.f) for q in hb.snap)}")
    return len(miss)


def connectivity_check(style, hb, gap=.02):
    """Every hair component (after the final hair_map) must be connected transitively to the shell: two components are linked when their triangles overlap (BVHTree.overlap)
    or a vertex of one lies within `gap` studs of the other's surface. Returns the number of orphan components."""
    comps = hb.snap
    bv = [tri_bvh([c]) for c in comps]
    lo = np.array([c.v.min(0) for c in comps]) - gap
    hi = np.array([c.v.max(0) for c in comps]) + gap
    n = len(comps)
    adj = [[] for _ in range(n)]
    worst = 0.0
    for i in range(n):
        for j in range(i + 1, n):
            if (lo[i] > hi[j]).any() or (lo[j] > hi[i]).any():
                continue
            if bv[i].overlap(bv[j]):
                d = 0.0
            else:
                d = min(min(bv[j].find_nearest(Vector(v))[3] for v in comps[i].v), min(bv[i].find_nearest(Vector(v))[3] for v in comps[j].v))
            if d <= gap:
                adj[i].append((j, d))
                adj[j].append((i, d))
    seen, todo = {0}, [0]
    while todo:
        k = todo.pop()
        for j, d in adj[k]:
            if j not in seen:
                seen.add(j)
                worst = max(worst, d)
                todo.append(j)
    orphans = [i for i in range(n) if i not in seen]
    print(f"PROOF-C {style}: hair components {n}, connected to the shell {len(seen)}, orphans {len(orphans)} {orphans[:8]}, largest gap used {worst:.4f} (limit {gap})")
    return len(orphans)


def enclosed_pixels(bg):
    ys, xs = np.where(~bg)
    if not len(ys):
        return 0, None
    y0, y1, x0, x1 = max(ys.min() - 2, 0), min(ys.max() + 3, bg.shape[0]), max(xs.min() - 2, 0), min(xs.max() + 3, bg.shape[1])
    b = bg[y0:y1, x0:x1]
    reach = np.zeros_like(b)
    reach[0, :], reach[-1, :], reach[:, 0], reach[:, -1] = b[0, :], b[-1, :], b[:, 0], b[:, -1]
    while True:
        n = reach.copy()
        n[1:] |= reach[:-1]
        n[:-1] |= reach[1:]
        n[:, 1:] |= reach[:, :-1]
        n[:, :-1] |= reach[:, 1:]
        n &= b
        if (n == reach).all():
            break
        reach = n
    enc = b & ~reach
    if not enc.any():
        return 0, None
    ey, ex = np.where(enc)
    return int(enc.sum()), (int(ex.min() + x0), int(ex.max() + x0), int(ey.min() + y0), int(ey.max() + y0))


def fit_sq(img, S, fill=.15):
    h, w = img.shape[:2]
    k = S / max(h, w)
    nh, nw = max(1, round(h * k)), max(1, round(w * k))
    r = img[np.linspace(0, h - 1, nh).astype(int)][:, np.linspace(0, w - 1, nw).astype(int)][..., :3]
    o = np.zeros((S, S, 3), np.float32) + fill
    o[(S - nh) // 2:(S - nh) // 2 + nh, (S - nw) // 2:(S - nw) // 2 + nw] = r
    return o


PROOF_VIEWS = {"front": (0, 5), "left": (90, 5), "right": (-90, 5), "back": (180, 5), "top": (0, 80), "q34": (-25, 5)}


def hair_proof(f, rig, meshes, out, res, samples, sheet, geo_only=False):
    out.mkdir(parents=True, exist_ok=True)
    bad_geo = 0
    for st, hb in HAIR_B.items():
        bad_geo += geometry_check(f, st, hb) + connectivity_check(st, hb)
    assert bad_geo == 0, f"hair geometry proof failed: {bad_geo}"
    if geo_only:
        return
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    sc, backdrop = bpy.context.scene, bpy.data.objects["Backdrop"]
    stand = dict(E.BASE_POSE, LeftUpperArm=(4, -3, 0), RightUpperArm=(4, -3, 0))
    mk = lambda *keys: [n for n, m in meshes.items() if (m["key"][0], m["key"][1]) in keys]  # noqa: E731
    head = [n for n, m in meshes.items() if m["key"][0] == "body"]
    rows, total, base_top = [], 0, {}
    for circ in (False, True):   # baseline: the same views without any hairstyle (the top view has a background gap between ears and shoulders that is not hair)
        F = E.dress(rig, meshes, head + mk(("face", "elf_m_calm"), ("ears", "elf_long")) + (mk(("headgear", "laurel_circlet")) if circ else []), ELF_TONE["skin"], hair_hex("elf_m_cream_long"), mat)
        lb.pose_worn(F, stand)
        backdrop.hide_render, sc.render.film_transparent, sc.cycles.samples = True, True, 8
        lb.shot(cam, tt, out / "hp-mask.png", (0, 0, rig.centre["Head"].z * E.STUD + .02), 1.55, 0, 80, 85, (res, res))
        backdrop.hide_render, sc.render.film_transparent, sc.cycles.samples = False, False, samples
        bgm = load_rgba(out / "hp-mask.png")[..., 3] < .5
        bgm[int(res * .625):] = True
        base_top[circ] = enclosed_pixels(bgm)[0]
        print(f"PROOF-A baseline (no hairstyle) top view {'with circlet' if circ else 'bare'}: enclosed background pixels {base_top[circ]}")
        E.clear(F)
    for circ in (False, True):
        for hs in HAIRS:
            names = head + mk(("face", "elf_m_calm"), ("ears", "elf_long_gold" if hs == "elf_m_black_sidebraid" else "elf_long"), ("hairstyle", hs)) + (mk(("headgear", "laurel_circlet")) if circ else [])
            F = E.dress(rig, meshes, names, ELF_TONE["skin"], hair_hex(hs), mat)
            lb.pose_worn(F, stand)
            cells, bad = [], []
            for v, (az, el) in PROOF_VIEWS.items():
                p = out / f"hp-{hs}-{'circ' if circ else 'bare'}-{v}.png"
                shoot = (lambda pth: lb.shot(cam, tt, pth, (0, 0, rig.centre["Head"].z * E.STUD + .02), 1.55, az, el, 85, (res, res))) if el > 40 else (lambda pth: E.shot_figure(F, cam, tt, pth, az, el, res, rig, True))  # noqa: E731  shot_figure ignores el for close-ups
                shoot(p)
                backdrop.hide_render, sc.render.film_transparent, sc.cycles.samples = True, True, 8
                shoot(out / "hp-mask.png")
                backdrop.hide_render, sc.render.film_transparent, sc.cycles.samples = False, False, samples
                al = load_rgba(out / "hp-mask.png")[..., 3]
                bgm = al < .5
                bgm[int(res * .625):] = True          # only the head zone counts; under the chin the body is in the picture
                n, bb = enclosed_pixels(bgm)
                n_hair = n - (min(n, base_top[circ]) if v == "top" else 0)   # top view: the baseline gap between ears and shoulders is not hair
                total += n_hair
                if n_hair:
                    bad.append(f"{v}: {n} px bbox {bb}")
                cells.append(fit_sq(load_rgba(p), 300))
            print(f"PROOF-A {hs} {'with circlet' if circ else 'no headgear'}: enclosed background pixels " + ("0 in 6 views" if not bad else "; ".join(bad)))
            rows.append(np.concatenate(cells, 1))
            E.clear(F)
    save_rgb(np.concatenate(rows, 0), out / "contact-elf-hair.png")
    print(f"PROOF-A total enclosed background pixels beyond baseline {total}")
    if sheet:
        img = bpy.data.images.load(str(sheet))
        w, h = img.size
        px = np.array(img.pixels[:], np.float32).reshape(h, w, 4)[::-1, :, :3].copy()
        top = []
        for v in ("hero", "back", "left", "right"):
            x0, x1, y0, y1 = (int(q * w / 1536) for q in SHEET_BOX[v])
            top.append(fit_sq(px[y0:y0 + int((y1 - y0) * .32), x0:x1], 300, .8))
        pick = [rows[3][:, 5 * 300:6 * 300], rows[3][:, 3 * 300:4 * 300], rows[3][:, 1 * 300:2 * 300], rows[3][:, 2 * 300:3 * 300]]   # cream+circlet: q34, back, left, right
        order = (5, 3, 1, 2)                                     # q34, back, left, right of the auburn and the black style
        more = [np.concatenate([rows[r][:, c * 300:(c + 1) * 300] for c in order], 1) for r in (1, 2)]
        save_rgb(np.concatenate([np.concatenate(top, 1), np.concatenate(pick, 1), *more], 0), out / "haare-elf.png")
    assert total == 0, f"enclosed background pixels {total}"


def main():
    ap = argparse.ArgumentParser(prog="robelior_elf.py")
    ap.add_argument("--hairproof")
    ap.add_argument("--hairgeo", action="store_true", help="with --hairproof: geometry proofs only, no renders")
    ap.add_argument("--render")
    ap.add_argument("--posecheck", action="store_true")
    ap.add_argument("--views", default="all")
    ap.add_argument("--sheet")
    ap.add_argument("--res", type=int, default=700)
    ap.add_argument("--samples", type=int, default=36)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    R.HAIRS.update(HAIRS)                                 # tint_of() and hair_rgb() read R.HAIRS
    base, rig = R.base_rig(), R.Rig(elf_scales())
    print("ELF SCALE_MULT (proposed fit change, multiples of human):", SCALE_MULT)
    print("ELF absolute part scales:", elf_scales())
    f = R.Frame(base)
    set_head_fit(base, rig)
    ratio_table(base, rig)
    meshes = E.bake_kit(build_kit(f), base, rig)
    assert max(map(len, meshes)) <= 63
    over = {n: len(m["f"]) for n, m in meshes.items() if len(m["f"]) >= 19000}
    assert not over, over
    heavy = {n: len(m["f"]) for n, m in meshes.items() if m["key"][0] == "hairstyle" and len(m["f"]) >= 12000}
    assert not heavy, heavy
    tot = sum(len(m["f"]) for m in meshes.values())
    print(f"ELF meshes {len(meshes)}, triangles {tot}, max {max(len(m['f']) for m in meshes.values())}")
    print("HAIR triangles: " + ", ".join(f"{m['key'][1]} {len(m['f'])}" for m in meshes.values() if m["key"][0] == "hairstyle" and m["key"][3] == "hair"))
    print("height studs", round(float(rig.centre["Head"].z + rig.size("Head")[1] / 2), 3), "f.w", round(float(f.w), 3), "f.z0", round(float(f.z0), 3))
    if a.posecheck:
        pose_check(rig, meshes)
    if a.hairproof:
        hair_proof(f, rig, meshes, Path(a.hairproof).resolve(), a.res, a.samples, a.sheet, a.hairgeo)
    if a.render:
        out = Path(a.render).resolve()
        render(rig, meshes, out, a.views.split(","), a.res, a.samples)
        if a.sheet and all((out / f"elf-{v}.png").exists() for v in SHEET_VIEWS):
            analyze(out, a.sheet, list(SHEET_VIEWS))


if __name__ == "__main__":
    main()
