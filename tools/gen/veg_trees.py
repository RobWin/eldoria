"""Vegetation kit, trees: broadleaf (oak x3, ancient oak, birch x2, maple x2, blossom, fruit), conifers (spruce/pine,
plain and snow-dusted), weeping willow, dead/gnarled trees, saplings. Every tree: LOD0/LOD1/LOD2; all but the saplings
also get a trunk-only collision hull. Foliage never collides.

Foliage technique (no alpha): a dark closed core blob per cluster hides gaps and carries the shadow, real leaf-shaped
polygons (4 triangles, folded along the midrib) sit on a shell around it, vertex normals blend toward the radial
direction so the crown shades softly while the silhouette stays leafy. LOD1 = core blobs only (80 tris each),
LOD2 = icosahedra.
"""
from __future__ import annotations

import math
import random

from mathutils import Vector as V

import veg_lib as VL
from veg_lib import (UP, WHITE, hexlin, jit, ico, leaf, lathe, planar_uv, ribbon, star_leaf, tube)
import veg_trim as T


def rot_z(v, ang):
    c, s = math.cos(ang), math.sin(ang)
    return V((v.x * c - v.y * s, v.x * s + v.y * c, v.z))


def unit_in_cone(rnd, up_bias=0.0, down_cut=-0.55):
    while True:
        d = V((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1) + up_bias))
        if d.length > 1e-3:
            d.normalize()
            if d.z > down_cut:
                return d


# ------------------------------------------------------------------ skeleton (no mesh calls: identical for all LODs)
def skeleton(p):
    rnd = random.Random(p["seed"])
    H = p["h"]                       # trunk height (to the top of the main stem)
    n = 8
    pts, rad = [], []
    lean = V(p.get("lean", (0.0, 0.0, 0.0)))
    wob = p.get("wobble", 0.12)
    ph = rnd.uniform(0, 6.28)
    for i in range(n):
        t = i / (n - 1)
        x = lean.x * t * t * H * 0.1 + wob * math.sin(ph + t * 5.0) * (0.4 + t)
        y = lean.y * t * t * H * 0.1 + wob * math.cos(ph * 1.3 + t * 4.0) * (0.4 + t)
        pts.append(V((x, y, H * t)))
        r = p["tr0"] * (1 - t) ** p.get("taper", 0.55) + p["tr1"] * t
        r *= 1.0 + p.get("flare", 0.5) * math.exp(-H * t / 0.9)
        rad.append(r)
    trunk = (pts, rad)

    def trunk_at(t):
        f = t * (n - 1)
        i = min(int(f), n - 2)
        a, b = pts[i], pts[i + 1]
        return a.lerp(b, f - i), rad[i] * (1 - (f - i)) + rad[i + 1] * (f - i)

    limbs, tips, mids = [], [], []
    nl = p["nlimbs"]
    az0 = rnd.uniform(0, 6.28)
    for i in range(nl):
        t0 = p["fork"] + (0.97 - p["fork"]) * (i / max(1, nl - 1)) ** 0.9
        base, r0 = trunk_at(t0)
        az = az0 + i * 2.39996 + rnd.uniform(-0.3, 0.3)
        el = math.radians(p["rise"] * rnd.uniform(0.7, 1.15)) * (1.0 - 0.45 * (i / max(1, nl - 1)))
        ln = p["limb_len"] * rnd.uniform(0.8, 1.15) * (1.0 - 0.35 * (i / max(1, nl - 1)))
        d = rot_z(V((1, 0, 0)), az)
        lp, lr = [], []
        for k in range(5):
            s = k / 4
            lp.append(base + d * (ln * s) + V((0, 0, ln * math.sin(el) * s - p.get("sag", 0.15) * ln * s * s * 0.5 + ln * 0.15 * s * s)))
            lr.append(max(0.03, r0 * 0.62 * (1 - s) ** 0.8 + 0.03 * s))
        limbs.append((lp, lr, 0))
        tips.append((lp[-1], 1.0, d))
        mids.append((lp[3], 0.75, d))
        for j in range(p.get("subs", 1)):
            s = 0.5 + 0.2 * j
            sb = lp[int(s * 4)].lerp(lp[min(4, int(s * 4) + 1)], (s * 4) % 1)
            saz = az + rnd.choice((-1, 1)) * rnd.uniform(0.6, 1.1)
            sd = rot_z(V((1, 0, 0)), saz)
            sl = ln * rnd.uniform(0.4, 0.55)
            sp = [sb + sd * (sl * u) + V((0, 0, sl * 0.42 * u + 0.1 * sl * u * u)) for u in (0, 0.33, 0.66, 1.0)]
            limbs.append((sp, [lr[2] * 0.6, lr[2] * 0.45, lr[2] * 0.3, 0.04], 1))
            tips.append((sp[-1], 0.62, sd))
    for extra in p.get("leaders", []):        # (t, azimuth, elevation deg, length) extra thick limbs (forked trunks)
        t0, az, eld, ln = extra
        base, r0 = trunk_at(t0)
        d = rot_z(V((1, 0, 0)), az)
        el = math.radians(eld)
        lp = [base + d * (ln * s) + V((0, 0, ln * math.sin(el) * s + ln * 0.25 * s * s)) for s in (0, 0.25, 0.5, 0.75, 1.0)]
        lr = [r0 * 0.78 * (1 - s) ** 0.7 + 0.06 for s in (0, 0.25, 0.5, 0.75, 1.0)]
        limbs.append((lp, lr, 0))
        tips.append((lp[-1], 1.05, d))
        mids.append((lp[3], 0.8, d))
    top = pts[-1] + V((0, 0, 0.3))
    tips.append((top, 1.0, UP))
    roots = []
    r0 = p["tr0"]
    for i in range(p.get("roots", 6)):
        ang = 6.283 * i / p.get("roots", 6) + rnd.uniform(-0.25, 0.25)
        d = V((math.cos(ang), math.sin(ang), 0))
        ln = r0 * rnd.uniform(1.8, 2.7)
        roots.append(([d * (r0 * 0.4) + V((0, 0, 0.6 + r0 * 0.5)), d * (r0 * 1.0) + V((0, 0, 0.18)), d * ln + V((0, 0, -0.1))],
                      [r0 * 0.5, r0 * 0.34, max(0.08, r0 * 0.16)]))
    clusters = []
    for pos, w, d in tips + (mids[::2] if p.get("mid_clusters", True) else []):
        clusters.append((pos + V((0, 0, p["crown_R"] * 0.28)) + d * (p["crown_R"] * 0.12), p["crown_R"] * w * rnd.uniform(0.9, 1.12)))
    return {"trunk": trunk, "limbs": limbs, "roots": roots, "clusters": clusters, "top": top, "rnd_state": rnd.getstate()}


# ------------------------------------------------------------------ crown clusters
def leaf_cluster(vm, c, R, rnd, cells, tints, nleaves, leaf_len, squash=0.78, ncen=None, kind="ovate", hang=0.0,
                 core_col=0.5, core_cell=None, regions=None, double=False, widths=0.62, diamond=True, core=0.84, shell=0.84):
    c = V(c)
    tone = (rnd.uniform(-0.07, 0.07), rnd.uniform(-0.05, 0.05), rnd.uniform(-0.07, 0.07))      # per-cluster hue drift
    tints = [tuple(max(0.0, min(1.25, x * (1.0 + tone[i]))) for i, x in enumerate(tt[:3])) + tuple(tt[3:]) for tt in tints]
    core_cell = core_cell or ('leaf light' if cells[0] == 'petals' else cells[0])
    ico(vm, c, R * core, 1, (1, 1, squash), 0.14, rnd.randrange(1000), planar_uv(core_cell, (0, 0, 1, 1)),
        tuple(x * core_col for x in tints[0]), ncen=ncen or c)
    placed = 0
    tries = 0
    while placed < nleaves and tries < nleaves * 6:
        tries += 1
        d = unit_in_cone(rnd, 0.35, -0.5 + 0.35 * hang * 0)
        s = rnd.uniform(shell, 1.0)
        pos = c + V((d.x * R * s, d.y * R * s, d.z * R * s * squash))
        grav = V((0, 0, -1)) - d * (-d.z)
        tang = V((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1)))
        tang = tang - d * tang.dot(d)
        if tang.length < 1e-4:
            continue
        axis = (tang.normalized() * (1.0 - hang) + (grav.normalized() if grav.length > 1e-4 else tang.normalized()) * hang)
        if axis.length < 1e-4:
            continue
        axis.normalize()
        ci = rnd.randrange(len(cells))
        L_ = leaf_len * rnd.uniform(0.8, 1.2)
        sh = 0.45 + 0.55 * (d.z * 0.5 + 0.5)
        sh *= 0.8 + 0.2 * s
        tint = jit(rnd, tints[ci % len(tints)], 0.12, sh)
        base = pos - axis * (L_ * 0.35)
        reg = regions[ci] if regions else (0, 0, 1, 1)
        if kind == "star":
            star_leaf(vm, base, axis, d, L_, cells[ci], tint, ncen=ncen or c, mixr=0.5, region=reg, double=double)
        else:
            leaf(vm, base, axis, d, L_, L_ * widths, cells[ci], tint, ncen=ncen or c, mixr=0.5, region=reg, double=double,
                 curl=0.08, shape=("ovate" if (double and not diamond) else "diamond"))
        placed += 1


def blob_cluster(vm, c, R, rnd, cell, tint, sub, squash=0.78, jag=0.2, ncen=None, region=(0, 0, 1, 1)):
    ico(vm, V(c), R, sub, (1, 1, squash), jag, rnd.randrange(1000), planar_uv(cell, region), tint, ncen=ncen or V(c))


# ------------------------------------------------------------------ broadleaf trees
def render_broadleaf(vm, p, lod):
    sk = skeleton(p)
    rnd = random.Random(sk["rnd_state"][1][0] if False else p["seed"] * 7 + 3)
    bark = p.get("bark", "bark oak")
    bcol = p.get("bark_col", WHITE)
    tp, tr = sk["trunk"]
    sides = (11, 7, 5)[lod]
    H = p["h"] + p["crown_R"] * 1.6
    ao = VL.ao_by_height(H, 0.5, 1.0)
    tube(vm, tp, tr, sides, bark, 2.8, bcol, ao, tip=True)
    if lod < 2:
        for rp, rr in sk["roots"][:(6, 4)[lod] if lod < 2 else 0]:
            tube(vm, rp, rr, max(4, sides - 3), bark, 2.4, bcol, ao)
    for lp, lr, sub in sk["limbs"]:
        if lod == 2 and sub:
            continue
        tube(vm, lp, lr, max(4, (7, 5, 4)[lod] - sub), bark, 2.4, jit(rnd, bcol, 0.07, rnd.uniform(0.82, 1.05)), ao, tip=(lod < 2))
    crown_c = V((0, 0, 0))
    for pos, R in sk["clusters"]:
        crown_c += V(pos)
    crown_c /= max(1, len(sk["clusters"]))
    crown_c.z -= p["crown_R"] * 1.2
    cells = p["cells"]
    tints = p["tints"]
    for k, (pos, R) in enumerate(sk["clusters"]):
        if lod == 0:
            leaf_cluster(vm, pos, R, rnd, cells, tints, max(6, int(p["nleaves"] * (R / p["crown_R"]) ** 2)), p["leaf_len"], p.get("squash", 0.78), crown_c,
                         p.get("kind", "ovate"), p.get("hang", 0.0), regions=p.get("regions"), double=p.get("double", False),
                         widths=p.get("leaf_w", 0.62), diamond=p.get("diamond", True), core=p.get("core", 0.84), shell=p.get("shell", 0.84))
            for _ in range(p.get("sat", 0)):      # small satellite tufts break the pad silhouette
                d = unit_in_cone(rnd, 0.1, -0.35)
                sc = V(pos) + V((d.x, d.y, d.z * 0.7)) * (R * 0.95)
                leaf_cluster(vm, sc, R * 0.38, rnd, cells, tints, p.get("sat_leaves", 9), p["leaf_len"] * 0.9, 0.8, crown_c, p.get("kind", "ovate"), 0.0,
                             regions=p.get("regions"), double=p.get("double", False), widths=p.get("leaf_w", 0.62), diamond=p.get("diamond", True), core=0.6)
            if p.get("extras"):
                p["extras"](vm, pos, R, rnd, crown_c)
        else:
            blob_cluster(vm, pos, R * (1.0 if lod == 1 else 0.95), rnd, cells[0], tuple(x * 0.85 for x in tints[0]), 1 if lod == 1 else 0,
                         p.get("squash", 0.78), 0.2, crown_c, (p.get("regions") or [(0, 0, 1, 1)])[0])
    return sk


def trunk_hull(p):
    def collide(b):
        sk = skeleton(p)
        tp, tr = sk["trunk"]
        pts = []
        for (q, r) in list(zip(tp, tr))[:max(3, len(tp) // 2 + 1)]:
            r = max(r * 0.92, 0.12)
            pts += [(q.x + r * math.cos(2 * math.pi * i / 8), q.y + r * math.sin(2 * math.pi * i / 8), q.z) for i in range(8)]
        pts = [(x, y, max(z, 0.0)) for x, y, z in pts]
        b.col_hull("trunk", pts, "mesh")
    return collide


LEAF = hexlin("#FFFFFF")


def oak_params(**kw):
    p = dict(seed=11, h=4.6, tr0=0.55, tr1=0.2, flare=0.55, taper=0.6, nlimbs=6, fork=0.5, rise=38, limb_len=4.0, subs=1, crown_R=1.9,
             nleaves=52, leaf_len=0.8, squash=0.74, cells=["leaf oak", "leaf light"], tints=[hexlin("#F2F6E4"), hexlin("#FFFFE0", 1.0)],
             bark="bark oak", roots=6, wobble=0.14, lean=(0.6, 0.2, 0), mid_clusters=True)
    p.update(kw)
    return p


OAK = {
    "a": oak_params(seed=11, h=6.4, tr0=0.62, nlimbs=6, fork=0.4, limb_len=2.8, crown_R=2.5, rise=50, subs=1, nleaves=60, squash=0.68, core=0.7, shell=0.7, sat=1, sat_leaves=10),
    "b": oak_params(seed=29, h=8.6, tr0=0.48, tr1=0.15, nlimbs=7, fork=0.45, rise=56, limb_len=2.7, crown_R=2.0, lean=(-1.0, 0.5, 0),
                    nleaves=52, leaf_len=0.72, subs=1, squash=0.72, core=0.7, shell=0.7, sat=1, sat_leaves=10),
    "c": oak_params(seed=47, h=5.4, tr0=0.58, nlimbs=5, fork=0.36, rise=30, limb_len=4.6, crown_R=2.1, subs=1, nleaves=54, squash=0.66, core=0.7, shell=0.7, sat=1, sat_leaves=10,
                    leaders=[(0.55, 1.1, 50, 4.2), (0.62, 4.0, 42, 3.6)], lean=(1.2, -0.4, 0), wobble=0.22, leaf_len=0.74,
                    tints=[hexlin("#E8F4D0"), hexlin("#FFFFD8")]),
}
ANCIENT = oak_params(seed=71, h=11.2, tr0=1.5, tr1=0.5, flare=0.9, taper=0.5, nlimbs=8, fork=0.42, rise=40, limb_len=5.0, subs=1,
                     crown_R=3.3, nleaves=40, leaf_len=1.1, core=0.72, shell=0.72, sat=0, roots=9, wobble=0.35, lean=(0.5, 0.3, 0),
                     leaders=[(0.6, 0.6, 52, 5.8)], tints=[hexlin("#E6F0D0"), hexlin("#F6F6D0")])
MAPLE = {
    "a": oak_params(seed=83, h=4.8, tr0=0.45, tr1=0.16, nlimbs=6, fork=0.48, rise=40, limb_len=3.3, crown_R=1.75, cells=["leaf maple"],
                    tints=[hexlin("#FFD9A0"), hexlin("#FFB070")], kind="star", leaf_len=0.95, nleaves=17, bark="bark conifer"),
    "b": oak_params(seed=89, h=5.4, tr0=0.4, tr1=0.15, nlimbs=6, fork=0.5, rise=44, limb_len=3.0, crown_R=1.65, cells=["leaf maple"],
                    tints=[hexlin("#FF9A80"), hexlin("#FF7060")], kind="star", leaf_len=0.9, nleaves=17, bark="bark conifer"),
}
BIRCH = {
    "a": oak_params(seed=101, h=7.6, tr0=0.2, tr1=0.07, flare=0.35, taper=0.8, nlimbs=7, fork=0.35, rise=52, limb_len=2.2, crown_R=1.25,
                    cells=["leaf light"], tints=[hexlin("#F6FFD6"), hexlin("#FFFFC8")], nleaves=58, leaf_len=0.6, core=0.62, squash=0.85,
                    bark="bark birch", subs=0, roots=4, wobble=0.18, hang=0.28, lean=(0.4, -0.2, 0), mid_clusters=False),
    "b": oak_params(seed=113, h=6.2, tr0=0.17, tr1=0.06, flare=0.3, taper=0.8, nlimbs=6, fork=0.32, rise=46, limb_len=2.0, crown_R=1.15,
                    cells=["leaf light"], tints=[hexlin("#FFF5B8"), hexlin("#F0FFC0")], nleaves=52, leaf_len=0.58, core=0.62, squash=0.85,
                    bark="bark birch", subs=0, roots=4, wobble=0.26, hang=0.3, lean=(-0.6, 0.5, 0), mid_clusters=False,
                    leaders=[(0.08, 2.4, 78, 4.6), (0.1, 5.4, 70, 3.8)]),
}


def apple_extras(color_idx=0, count=9):
    def ex(vm, pos, R, rnd, crown_c):
        for _ in range(max(1, count // 4)):
            d = unit_in_cone(rnd, 0.0, -0.9)
            c = V(pos) + V((d.x * R * 0.8, d.y * R * 0.8, d.z * R * 0.6))
            ico(vm, c, 0.17, 0, (1, 1, 0.92), 0.0, 1, lambda u: VL.palette_uv(color_idx), WHITE, ncen=c + V((0, 0, 0.0)))
    return ex


def blossom_extras(vm, pos, R, rnd, crown_c):
    pass


FRUIT = oak_params(seed=131, h=2.6, tr0=0.34, tr1=0.14, flare=0.4, nlimbs=6, fork=0.4, rise=42, limb_len=2.6, crown_R=1.45, nleaves=34,
                   leaf_len=0.6, cells=["leaf light", "leaf oak"], tints=[hexlin("#F2FFD8"), hexlin("#E4F0D0")], roots=5,
                   bark="bark oak", extras=apple_extras(0, 20), wobble=0.2)
BLOSSOM = oak_params(seed=137, h=2.9, tr0=0.3, tr1=0.12, flare=0.4, nlimbs=7, fork=0.38, rise=45, limb_len=2.5, crown_R=1.4,
                     leaf_len=0.55, nleaves=44, cells=["petals", "petals", "leaf light"], tints=[WHITE, WHITE, hexlin("#F2FFD8")],
                     regions=[T.swatch(4, 5), T.swatch(4, 0), (0, 0, 1, 1)], roots=5, bark="bark dead", wobble=0.24,
                     widths=0.8, double=True, diamond=True)


def sapling(cells, tints, seed, h, bark="bark oak", kind="ovate", regions=None, bcol=WHITE):
    return oak_params(seed=seed, h=h, tr0=0.08, tr1=0.03, flare=0.2, nlimbs=4, fork=0.35, rise=50, limb_len=h * 0.45, crown_R=h * 0.2,
                      nleaves=14, leaf_len=0.4, cells=cells, tints=tints, bark=bark, roots=0, wobble=0.04, subs=0, kind=kind,
                      mid_clusters=False, regions=regions, lean=(0.2, 0.1, 0), bark_col=bcol)


SAPLINGS = {
    "oak": sapling(["leaf oak"], [hexlin("#F2F6E4")], 151, 2.3),
    "birch": sapling(["leaf light"], [hexlin("#F6FFD6")], 157, 2.6, "bark birch"),
}


# ------------------------------------------------------------------ conifers
def tier(vm, z, R, droop, spikes, rnd, cell, region, col, lod):
    """One drooping bough layer: closed spiky skirt (top, rim, underside) with polar UVs (needle strokes run radially)."""
    S = spikes * 2
    nrm_up = V((0, 0, 1))
    rise = R * 0.16
    rings = {}

    def ring(r_fn, z_fn, name, colk=1.0):
        vs = []
        for k in range(S + 1):
            kk = k % S
            th = 2 * math.pi * kk / S
            r = r_fn(kk)
            zz = z_fn(kk)
            u = k / S
            vs.append((V((r * math.cos(th), r * math.sin(th), zz)), u, r))
        rings[name] = vs
    tipr = [rnd.uniform(0.92, 1.06) for _ in range(S)]
    ring(lambda k: R * (tipr[k] if k % 2 == 0 else 0.6 * tipr[k]), lambda k: z - droop * (1.0 if k % 2 == 0 else 0.7), "O")
    ring(lambda k: R * 0.52, lambda k: z + rise * 0.2 - droop * 0.2, "M")
    thick = 0.11 + 0.05 * (R / 3.0)
    ring(lambda k: R * (tipr[k] if k % 2 == 0 else 0.6 * tipr[k]) * 0.94, lambda k: z - droop * (1.0 if k % 2 == 0 else 0.7) - thick, "U")
    ring(lambda k: R * 0.4, lambda k: z - droop * 0.35 - thick, "N")
    apex = V((0, 0, z + rise))
    bot = V((0, 0, z - droop * 0.35 - thick * 1.4))
    Rmax = R * 1.06

    def mk(pos, u, r, colk, up=True):
        v = r / Rmax
        uv = T.uv(cell, u, v, region)
        n = V((pos.x, pos.y, 0.0))
        n = (n.normalized() * 0.55 + (nrm_up if up else -nrm_up) * 0.9) if n.length > 1e-6 else (nrm_up if up else -nrm_up)
        return vm.vert(pos + V((0, 0, 0)) + V((0, 0, 0)), uv, tuple(x * colk for x in col), n)
    top_apex = vm.vert(apex, T.uv(cell, 0.5, 0.0, region), tuple(x * 1.0 for x in col), nrm_up)
    Mv = [mk(p, u, r, 1.0) for p, u, r in rings["M"]]
    Ov = [mk(p, u, r, 1.0) for p, u, r in rings["O"]]
    # top: apex -> M (tris), M -> O (quads) ; winding CCW seen from above
    for k in range(S):
        vm.face(top_apex, Mv[k + 1], Mv[k])
        vm.face(Mv[k], Mv[k + 1], Ov[k + 1], Ov[k])
    # rim O -> U (outward)
    Ob = [mk(p, u, r, 0.7) for p, u, r in rings["O"]]
    Uv = [mk(p, u, r, 0.45, False) for p, u, r in rings["U"]]
    for k in range(S):
        vm.face(Ob[k], Ob[k + 1], Uv[k + 1], Uv[k])
    # underside U -> N -> bottom
    Nv = [mk(p, u, r, 0.4, False) for p, u, r in rings["N"]]
    bv = vm.vert(bot, T.uv(cell, 0.5, 0.0, region), tuple(x * 0.35 for x in col), -nrm_up)
    for k in range(S):
        vm.face(Uv[k], Uv[k + 1], Nv[k + 1], Nv[k])
        vm.face(Nv[k], Nv[k + 1], bv)


def render_conifer(vm, p, lod):
    rnd = random.Random(p["seed"])
    H = p["h"]
    n = p["tiers"] if lod == 0 else (max(4, p["tiers"] - 2) if lod == 1 else max(3, p["tiers"] // 2))
    spikes = (p["spikes"], max(5, p["spikes"] - 3), 4)[lod]
    cell = "needles"
    region = (0, 0.5, 1, 1.0) if p.get("snow") else (0, 0, 1, 0.5)
    col = hexlin(p.get("tint", "#F4FFF0"))
    ztop = H * 0.97
    zb = p["zb"]
    sides = (9, 6, 4)[lod]
    tp = [V((0.0 + 0.05 * math.sin(i), 0.04 * math.cos(i * 1.3), H * i / 6)) for i in range(7)]
    tr = [p["tr0"] * (1 - i / 6) ** 0.7 + 0.02 for i in range(7)]
    tr = [r * (1 + 0.55 * math.exp(-H * i / 6 / 0.7)) for i, r in enumerate(tr)]
    tube(vm, tp, tr, sides, "bark conifer", 2.8, WHITE, VL.ao_by_height(H, 0.45, 1.0), tip=False)
    for i in range(n):
        t = i / max(1, n - 1)
        z = zb + (ztop - zb) * t
        R = p["rb"] * (1 - t) ** 0.85 + 0.35
        tier(vm, z, R, R * 0.42 + 0.1, spikes, rnd, cell, region, col, lod)
    # leader spire
    spire = [V((0, 0, ztop - 0.6)), V((0, 0, ztop + 0.7)), V((0, 0, ztop + 1.5))]
    sp = p["rb"]
    lathe(vm, [(0.0, ztop - 0.15 * sp), (0.11 * sp, ztop - 0.08 * sp), (0.07 * sp, ztop + 0.15 * sp), (0.0, ztop + 0.5 * sp)], max(5, sides - 2), (0, 0, 0), "needles",
          region, "cyl", col)
    if p.get("snow"):
        pass


def conifer_collide(p):
    def f(b):
        H = p["h"]
        pts = []
        for z, r in ((0.0, p["tr0"] * 1.5), (H * 0.2, p["tr0"] * 1.1), (H * 0.42, p["tr0"] * 0.8)):
            pts += [(r * math.cos(2 * math.pi * i / 8), r * math.sin(2 * math.pi * i / 8), z) for i in range(8)]
        b.col_hull("trunk", pts, "mesh")
    return f


SPRUCE = {
    "small": dict(seed=201, h=8.5, rb=2.3, tiers=7, spikes=9, zb=1.3, tr0=0.26),
    "large": dict(seed=203, h=15.5, rb=3.6, tiers=11, spikes=11, zb=2.0, tr0=0.45),
}
SAPLING_SPRUCE = dict(seed=207, h=2.8, rb=0.85, tiers=4, spikes=7, zb=0.95, tr0=0.07)


# ------------------------------------------------------------------ willow
def render_willow(vm, p, lod):
    sk = skeleton(p)
    rnd = random.Random(p["seed"] * 5 + 1)
    tp, tr = sk["trunk"]
    ao = VL.ao_by_height(9.0, 0.5, 1.0)
    sides = (11, 7, 5)[lod]
    tube(vm, tp, tr, sides, "bark oak", 2.8, hexlin("#E0D8CC"), ao, tip=True)
    if lod < 2:
        for rp, rr in sk["roots"]:
            tube(vm, rp, rr, 6 if lod == 0 else 4, "bark oak", 2.4, WHITE, ao)
    for lp, lr, sub in sk["limbs"]:
        if lod == 2 and sub:
            continue
        tube(vm, lp, lr, (7, 5, 4)[lod], "bark oak", 2.4, hexlin("#E0D8CC"), ao, tip=lod < 2)
    cl = sk["clusters"]
    cc = V((0, 0, 0))
    for pos, R in cl:
        cc += V(pos)
    cc /= len(cl)
    cc.z -= 2.0
    tint = hexlin("#F6FFE0")
    for pos, R in cl:
        if lod == 0:
            leaf_cluster(vm, pos, R, rnd, ["leaf long"], [tint], 26, 0.9, 0.7, cc, "ovate", 0.35, widths=0.35)
            # hanging strands around the dome rim
            for _ in range(8):
                a = rnd.uniform(0, 6.28)
                rr = R * rnd.uniform(0.55, 1.0)
                top = V(pos) + V((math.cos(a) * rr, math.sin(a) * rr, -R * 0.15))
                Lh = rnd.uniform(4.2, 7.0)
                sway = rot_z(V((1, 0, 0)), rnd.uniform(0, 6.28)) * rnd.uniform(0.1, 0.5)
                pts = [top + V((math.cos(a) * 0.25 * k / 6 * 1.0, math.sin(a) * 0.25 * k / 6, -Lh * k / 6)) + sway * math.sin(k / 6 * 3.0) for k in range(7)]
                if pts[-1].z < 0.15:
                    f = (top.z - 0.15) / max(1e-3, top.z - pts[-1].z)
                    pts = [top.lerp(q, f) for q in pts]
                w = [0.22, 0.28, 0.3, 0.3, 0.26, 0.2, 0.0]
                ribbon(vm, pts, w, "leaf long", (0, 0, 1, 1), jit(rnd, tint, 0.12, 0.85), face=V((math.cos(a), math.sin(a), 0)), double=True,
                       ncen=cc, mixr=0.3)
        elif lod == 1:
            blob_cluster(vm, pos, R, rnd, "leaf long", tuple(x * 0.85 for x in tint), 1, 0.78, 0.2, cc)
            # curtain as a flattened skirt
            ico(vm, V(pos) + V((0, 0, -R * 1.4)), R * 0.95, 1, (1, 1, 1.35), 0.12, rnd.randrange(99), planar_uv("leaf long"), tuple(x * 0.7 for x in tint),
                ncen=cc)
        else:
            blob_cluster(vm, pos, R, rnd, "leaf long", tuple(x * 0.85 for x in tint), 0, 0.78, 0.2, cc)
            ico(vm, V(pos) + V((0, 0, -R * 1.4)), R * 0.95, 0, (1, 1, 1.35), 0.1, rnd.randrange(99), planar_uv("leaf long"), tuple(x * 0.7 for x in tint),
                ncen=cc)


WILLOW = oak_params(seed=301, h=4.4, tr0=0.66, tr1=0.3, flare=0.5, taper=0.5, nlimbs=5, fork=0.55, rise=50, limb_len=3.6, crown_R=1.9,
                    subs=1, lean=(0.9, 0.3, 0), wobble=0.2, mid_clusters=False, roots=5, tints=[hexlin("#F6FFE0")])


# ------------------------------------------------------------------ dead / gnarled trees
def render_dead(vm, p, lod):
    rnd = random.Random(p["seed"])
    BK = p.get("bark", "bark dead")
    H = p["h"]
    bcol = hexlin(p.get("tint", "#E8E4DC"))
    ao = VL.ao_by_height(H * 1.2, 0.45, 1.0)
    sides = (8, 5, 4)[lod]
    pts, rad = [], []
    n = 8
    twist = p.get("twist", 1.2)
    for i in range(n):
        t = i / (n - 1)
        a = t * twist * 3.0 + p["seed"]
        pts.append(V((math.sin(a) * 0.22 * t * H * 0.25 + p.get("lean", 0) * t * t, math.cos(a * 0.8) * 0.18 * t * H * 0.2, H * t)))
        r = p["tr0"] * (1 - t) ** 0.65 + 0.05
        r *= 1.0 + 0.7 * math.exp(-H * t / 0.8)
        rad.append(r * (1.0 + 0.12 * math.sin(t * 17 + p["seed"])))
    tube(vm, pts, rad, sides, BK, 2.6, bcol, ao, tip=True)
    if lod < 2:
        for i in range(p.get("roots", 7)):
            ang = 6.283 * i / p.get("roots", 7) + rnd.uniform(-0.2, 0.2)
            d = V((math.cos(ang), math.sin(ang), 0))
            r0 = p["tr0"]
            tube(vm, [d * (r0 * 0.4) + V((0, 0, 0.9)), d * (r0 * 1.1) + V((0, 0, 0.2)), d * (r0 * rnd.uniform(1.9, 2.5)) + V((0, 0, -0.1))],
                 [r0 * 0.55, r0 * 0.38, max(0.1, r0 * 0.16)], max(4, sides - 2), BK, 2.4, bcol, ao)

    def branch(start, d, ln, r, depth):
        steps = 4 if depth < 2 else 3
        bp, br = [start], [r]
        cur = V(start)
        dd = V(d).normalized()
        for k in range(steps):
            dd = (dd + V((rnd.gauss(0, 0.2), rnd.gauss(0, 0.2), rnd.gauss(0, 0.12)))).normalized()
            cur = cur + dd * (ln / steps)
            bp.append(cur.copy())
            br.append(max(0.025, r * (1 - (k + 1) / steps * 0.8)))
        tube(vm, bp, br, max(3, sides - 2 - depth), BK, 2.2, bcol, ao, tip=True)
        if depth < p.get("depth", 2):
            for _ in range(2 if lod == 0 else 1):
                s = rnd.randint(1, steps - 1)
                nd = (dd + V((rnd.gauss(0, 0.6), rnd.gauss(0, 0.6), 0.25))).normalized()
                branch(bp[s], nd, ln * rnd.uniform(0.45, 0.65), br[s] * 0.7, depth + 1)
    nb = p.get("nbranch", 6) if lod < 2 else 3
    for i in range(nb):
        t = 0.3 + 0.62 * (i / max(1, nb - 1)) ** 0.9
        f = t * (n - 1)
        j = min(int(f), n - 2)
        base = pts[j].lerp(pts[j + 1], f - j)
        az = i * 2.39996 + p["seed"]
        d = V((math.cos(az), math.sin(az), 0.35 + 0.35 * t))
        branch(base, d, p["blen"] * (1.15 - 0.55 * t), rad[j] * 0.55, 0 if lod < 2 else 2)
    # leader tip
    tube(vm, [pts[-1], pts[-1] + V((0.1, 0.05, 0.9))], [0.07, 0.02], 4, BK, 2.0, bcol, ao, tip=True)


DEAD = {
    "a": dict(seed=401, h=6.8, tr0=0.5, tint="#E8E4DC", blen=3.4, nbranch=7, depth=2, roots=8, lean=0.5, twist=1.0),
    "b": dict(seed=409, h=5.0, tr0=0.72, tint="#D4CCC0", blen=3.8, nbranch=5, depth=2, roots=8, lean=-0.9, twist=1.8),
}


def dead_collide(p):
    def f(b):
        pts = []
        for z, r in ((0.0, p["tr0"] * 1.45), (p["h"] * 0.25, p["tr0"] * 0.9), (p["h"] * 0.5, p["tr0"] * 0.55)):
            pts += [(r * math.cos(2 * math.pi * i / 8) + 0.2 * z / p["h"], r * math.sin(2 * math.pi * i / 8), z) for i in range(8)]
        b.col_hull("trunk", pts, "mesh")
    return f


# ------------------------------------------------------------------ registry
def _spec(id_, name, realm, make, max_tris, collide=None, **kw):
    d = dict(id=id_, name=name, realm=realm, make=make, max_tris=max_tris, collide=collide, xy_tol=kw.pop("xy_tol", 4.5), embed=kw.pop("embed", 0.2))
    d.update(kw)
    return d


def registry():
    R = {}
    for k, p in OAK.items():
        R[f"env-veg-oak-{k}"] = _spec(f"env-veg-oak-{k}", f"Broadleaf Oak {k.upper()}", "human",
                                      lambda vm, lod, p=p: render_broadleaf(vm, p, lod), 3800, trunk_hull(p), seed=p["seed"])
    R["env-veg-oak-ancient"] = _spec("env-veg-oak-ancient", "Ancient Oak", "human", lambda vm, lod: render_broadleaf(vm, ANCIENT, lod), 4300,
                                     trunk_hull(ANCIENT), seed=ANCIENT["seed"], xy_tol=7.0, allow_wide=True, embed=0.4)
    for k, p in BIRCH.items():
        R[f"env-veg-birch-{k}"] = _spec(f"env-veg-birch-{k}", f"Birch {k.upper()}", "human",
                                        lambda vm, lod, p=p: render_broadleaf(vm, p, lod), 3600, trunk_hull(p), seed=p["seed"])
    for k, p in MAPLE.items():
        R[f"env-veg-maple-autumn-{k}"] = _spec(f"env-veg-maple-autumn-{k}", f"Autumn Maple {k.upper()}", "human",
                                               lambda vm, lod, p=p: render_broadleaf(vm, p, lod), 3800, trunk_hull(p), seed=p["seed"])
    R["env-veg-blossom-tree"] = _spec("env-veg-blossom-tree", "Blossom Tree", "elf", lambda vm, lod: render_broadleaf(vm, BLOSSOM, lod), 3800,
                                      trunk_hull(BLOSSOM), seed=BLOSSOM["seed"])
    R["env-veg-fruit-tree"] = _spec("env-veg-fruit-tree", "Apple Tree", "human", lambda vm, lod: render_broadleaf(vm, FRUIT, lod), 3800,
                                    trunk_hull(FRUIT), seed=FRUIT["seed"])
    for k, p in SPRUCE.items():
        for snow in (False, True):
            q = dict(p, snow=snow)
            id_ = f"env-veg-spruce-{k}" + ("-snow" if snow else "")
            R[id_] = _spec(id_, f"Spruce {k}" + (" (snow)" if snow else ""), "dwarf", lambda vm, lod, q=q: render_conifer(vm, q, lod), 3600,
                           conifer_collide(q), seed=q["seed"], xy_tol=1.5)
    R["env-veg-willow"] = _spec("env-veg-willow", "Weeping Willow", "human", lambda vm, lod: render_willow(vm, WILLOW, lod), 3800,
                                trunk_hull(WILLOW), seed=WILLOW["seed"])
    for k, p in DEAD.items():
        R[f"env-veg-dead-tree-{k}"] = _spec(f"env-veg-dead-tree-{k}", f"Gnarled Dead Tree {k.upper()}", "orc",
                                            lambda vm, lod, p=p: render_dead(vm, p, lod), 3200, dead_collide(p), seed=p["seed"], embed=0.25)
    for k, p in SAPLINGS.items():
        R[f"env-veg-sapling-{k}"] = _spec(f"env-veg-sapling-{k}", f"{k.title()} Sapling", "human",
                                          lambda vm, lod, p=p: render_broadleaf(vm, p, lod), 1200, None, seed=p["seed"], xy_tol=1.2)
    q = dict(SAPLING_SPRUCE, snow=False)
    R["env-veg-sapling-spruce"] = _spec("env-veg-sapling-spruce", "Spruce Sapling", "dwarf", lambda vm, lod: render_conifer(vm, q, lod), 1200, None,
                                        seed=q["seed"], xy_tol=1.0)
    return R


# ------------------------------------------------------------------ soft foot: moss, litter or snow around the trunk base
def foot(vm, lod, p):
    """Low, irregular mounds of moss (litter on the ash sheet, clean snow for snow variants) hugging the trunk foot, so a tree
    grows out of the ground instead of being cut off by it. The mound edge is flat on the ground and darker than the
    surroundings; root flares from the trunk generators stay visible on top. Geometry only (no collision)."""
    import veg_plants as P
    rnd = random.Random(p["seed"] * 13 + 5)
    r0 = max(0.05, p["tr0"])
    if p.get("snow"):
        cell, region, col = "palette", T.swatch(4, 11), WHITE
    elif T.SHEET_KEY == "ash":
        cell, region, col = "litter", (0, 0, 1, 1), (0.8, 0.78, 0.76)
    else:
        cell, region, col = "moss clover", (0, 0, 1, 1), (0.72, 0.85, 0.66)
    sub = 0
    k = 1.5 if p.get("snow") else 1.0
    r0 = min(max(r0, 0.12), 0.9)
    P.mound(vm, V((0, 0, -0.02)), r0 * 4.2 * k, r0 * 0.75 * k, rnd, cell, region, col, sub, 0.16)
    for i in range(p.get("foot_n", 3)):
        a = rnd.uniform(0, 6.283)
        d = r0 * rnd.uniform(2.4, 5.0) * k
        P.mound(vm, V((math.cos(a) * d, math.sin(a) * d, -0.02)), r0 * rnd.uniform(1.1, 2.0) * k, r0 * rnd.uniform(0.2, 0.4) * k, rnd, cell, region, col, 0, 0.18)


def with_foot(fn):
    def wrapped(vm, p, lod):
        out = fn(vm, p, lod)
        foot(vm, lod, p)
        return out
    return wrapped


BLOSSOM["foot_n"] = 0
render_broadleaf = with_foot(render_broadleaf)
render_conifer = with_foot(render_conifer)
render_dead = with_foot(render_dead)
render_willow = with_foot(render_willow)
