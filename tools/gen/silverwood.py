"""Silverwood (elf world) kit: ten new procedural pieces ENV-201..210.

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/silverwood.py -- assets/source \
    [--previews assets/previews/silverwood-kit] [--fbx <dir>] [--save-on-fail]

Writes assets/source/eldoria-silverwood-kit.blend (common.main refuses to
overwrite). Spec: assets/specs/silverwood-kit.json, checked with
tools/gen/validate_kit.py. Style after docs/WORLD-DESIGN.md (Silverwood row):
silver-ridged bark with dark crevices, leaf-gold trim, deep forest greens and a
single teal accent (materials ending in _Neon). Sizes snap to the 4.48 m
module (16 studs); deck and stair tops sit at one module (4.48 m) so the
treehouse, stair and bridge line up. Every piece uses a fixed seed derived from
its catalogue ID (common.asset_rng), so rebuilds are deterministic.

Optional: environment variable SILVERWOOD_QA_JSON=<path> dumps the QA results
(triangles, dimensions, materials) as JSON after a successful run.
"""
import json
import math
import os
import random
import sys
from pathlib import Path

import bmesh
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

BLEND_NAME = "eldoria-silverwood-kit.blend"
M = C.MODULE           # 4.48 m
ST = C.STUD            # 0.28 m
DECK = M               # deck / stair landing height (1 module)


def S(k):
    return C.pmat("silverwood", k)


def N(k):
    return C.pmat("neutral", k)


# ------------------------------------------------------------------ mesh helpers
def bridge(bm, rings, closed=False, caps=(True, True), mat_fn=None):
    """Skin between vertex rings (len 1 = pole); mat_fn(ring, column) -> slot."""
    pairs = [(k, rings[k], rings[k + 1]) for k in range(len(rings) - 1)]
    if closed:
        pairs.append((len(rings) - 1, rings[-1], rings[0]))
    for k, A, B in pairs:
        if len(A) == 1 and len(B) == 1:
            continue
        n = max(len(A), len(B))
        for i in range(n):
            j = (i + 1) % n
            if len(A) == 1:
                f = bm.faces.new((A[0], B[i], B[j]))
            elif len(B) == 1:
                f = bm.faces.new((A[i], A[j], B[0]))
            else:
                f = bm.faces.new((A[i], A[j], B[j], B[i]))
            if mat_fn:
                f.material_index = mat_fn(k, i)
    if not closed:
        if caps[0] and len(rings[0]) > 2:
            bm.faces.new(list(reversed(rings[0])))
        if caps[1] and len(rings[-1]) > 2:
            bm.faces.new(rings[-1])


def bm_rings(rings, closed=False, mat_fn=None):
    bm = bmesh.new()
    vr = [[bm.verts.new(Vector(p)) for p in r] for r in rings]
    bridge(bm, vr, closed=closed, mat_fn=mat_fn)
    return bm


def radius_at(profile, z):
    for (r0, z0), (r1, z1) in zip(profile, profile[1:]):
        if z0 <= z <= z1 and z1 > z0:
            return r0 + (r1 - r0) * (z - z0) / (z1 - z0)
    return profile[-1][0] if z > profile[-1][1] else profile[0][0]


def bark(a, name, profile, mats, sides=15, ridges=5, amp=0.08, twist=6.0, jitter=0.03, seed=0, loc=(0, 0, 0),
         bend=None):
    """Ridged living-wood column: profile [(r, z)] bottom->top (r=0 = pole).
    sides = 3 * ridges; the flat crevice column of each ridge gets mats[1]."""
    rnd = random.Random(seed)
    rings = []
    for r, z in profile:
        dx, dy = bend(z) if bend else (0.0, 0.0)
        cx, cy, cz = loc[0] + dx, loc[1] + dy, loc[2] + z
        if r <= 1e-6:
            rings.append([(cx, cy, cz)])
            continue
        tw = math.radians(twist * z)
        ring = []
        for i in range(sides):
            base = 2 * math.pi * i / sides
            f = 1 + amp * math.cos(ridges * base) + jitter * rnd.uniform(-1, 1)
            ring.append((cx + r * f * math.cos(base + tw), cy + r * f * math.sin(base + tw), cz))
        rings.append(ring)
    per = max(1, sides // ridges)

    def mf(k, i):
        return 1 if len(mats) > 1 and i % per == per // 2 else 0

    return C.emit(a, name, bm_rings(rings, mat_fn=mf), list(mats), smooth=True, angle=72)


def soften(obj, deg=75.0):
    """Smooth-shade an organic low-side tube (sharp only above deg)."""
    obj.data.shade_smooth()
    obj.data.set_sharp_from_angle(angle=math.radians(deg))
    return obj


def lathe_mod(a, name, profile, mat, sides=12, loc=(0, 0, 0), rot=(0, 0, 0), mod=None, start=0.0, smooth=True):
    """Lathe whose vertices can be modulated: mod(ring, i, r, z) -> (r, z)."""
    rings = []
    for k, (r, z) in enumerate(profile):
        if r <= 1e-6:
            rings.append([(0.0, 0.0, z)])
            continue
        ring = []
        for i in range(sides):
            t = math.radians(start) + 2 * math.pi * i / sides
            rr, zz = mod(k, i, r, z) if mod else (r, z)
            ring.append((rr * math.cos(t), rr * math.sin(t), zz))
        rings.append(ring)
    return C.emit(a, name, bm_rings(rings), mat, C.xform(loc, rot), smooth)


def petals(tip_ring, lift, pinch=0.62):
    """Modulator: alternate vertices of ring `tip_ring` become leaf tips."""
    def mod(k, i, r, z):
        if k != tip_ring:
            return r, z
        return (r, z + lift) if i % 2 == 0 else (r * pinch, z)
    return mod


def root(a, name, mat, ang, r_in, z0, reach, thick, sides=6, wobble=0.15):
    d = Vector((math.cos(math.radians(ang)), math.sin(math.radians(ang)), 0))
    s = Vector((-d.y, d.x, 0))
    Z = Vector((0, 0, 1))
    pts = [d * r_in + Z * z0,
           d * (r_in + reach * 0.25) + Z * (z0 * 0.5 + thick * 0.3) + s * wobble,
           d * (r_in + reach * 0.55) + Z * (thick * 0.72),
           d * (r_in + reach * 0.82) + Z * (thick * 0.42) - s * wobble * 0.5,
           d * (r_in + reach) + Z * (thick * 0.24)]
    return soften(C.tube(a, name, [tuple(p) for p in pts],
                         [thick, thick * 0.88, thick * 0.68, thick * 0.46, thick * 0.24], mat, sides=sides))


def band(a, name, mat, r, z, h, drips=6, sides=15, seed=0, out=0.08, tilt=0.22):
    """Closed moss/leaf band hugging a column of outer radius r at height z,
    with a ragged dripping lower edge."""
    rnd = random.Random(seed)
    ph = rnd.uniform(0, 6.28)
    rings = [[], [], [], [], []]
    for i in range(sides):
        t = 2 * math.pi * i / sides
        c, s_ = math.cos(t), math.sin(t)
        drip = h * 1.1 * max(0.0, math.sin(drips * t + ph)) ** 2 + h * 0.2 * rnd.random()
        zt = z + tilt * math.sin(t + ph * 0.5)
        hh = h * (0.55 + 0.45 * rnd.random())
        for k, (rr, zz) in enumerate(((r - 0.22, zt - hh / 2), (r + 0.01, zt - hh / 2 - drip), (r + out, zt),
                                      (r + 0.01, zt + hh / 2), (r - 0.22, zt + hh / 2))):
            rings[k].append((rr * c, rr * s_, zz))
    return C.emit(a, name, bm_rings(rings, closed=True), mat, smooth=True, angle=45)


def leaf_pts(L, W):
    return [(0, 0), (W * 0.5, L * 0.35), (W * 0.32, L * 0.75), (0, L), (-W * 0.32, L * 0.75), (-W * 0.5, L * 0.35)]


def leaf(a, name, mat, loc, rot, L=0.3, W=0.16, t=0.02):
    return C.slab(a, name, leaf_pts(L, W), t, mat, loc=loc, rot=rot, axis="Y")


def sector(a, name, r_in, r_out, a0, a1, z0, z1, mat, bevel=0.02):
    bm = bmesh.new()
    vs = []
    for z in (z0, z1):
        for r, ang in ((r_in, a0), (r_out, a0), (r_out, a1), (r_in, a1)):
            t = math.radians(ang)
            vs.append(bm.verts.new((r * math.cos(t), r * math.sin(t), z)))
    b, t = vs[:4], vs[4:]
    bm.faces.new(list(reversed(b)))
    bm.faces.new(t)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((b[i], b[j], t[j], t[i]))
    return C.emit(a, name, bm, mat, bevel=bevel)


def lantern(a, tag, x, y, ztop, s, cage, glow):
    """Leaf-shaped lantern hanging below (x, y, ztop): ring, petal crown,
    five leaf-vein ribs, teal _Neon flame body and a drop finial."""
    C.torus(a, f"{tag} ring", 0.055 * s, 0.018 * s, cage, loc=(x, y, ztop - 0.05 * s), rot=(90, 0, 0), seg=6, rseg=3)
    zb = ztop - 0.75 * s                       # bottom of the leaf body
    prof = [(0.0, 0.0), (0.1, 0.08), (0.18, 0.27), (0.11, 0.46), (0.04, 0.55)]
    for k in range(4):
        t = 2 * math.pi * k / 4 + math.pi / 4
        pts = []
        for j, (r, z) in enumerate(prof[1:]):
            tw = t + 0.25 * (z - 0.3)
            pts.append((x + r * s * math.cos(tw), y + r * s * math.sin(tw), zb + z * s))
        pts = [(x, y, zb + 0.03 * s)] + pts
        C.tube(a, f"{tag} rib {k}", pts, 0, cage, section=(0.034 * s, 0.026 * s))
    C.lathe(a, f"{tag} flame", [(0, zb + 0.04 * s), (0.125 * s, zb + 0.2 * s), (0.1 * s, zb + 0.38 * s),
                                 (0, zb + 0.54 * s)], glow, loc=(x, y, 0), sides=6, smooth=True)
    lathe_mod(a, f"{tag} crown", [(0.03 * s, zb + 0.5 * s), (0.17 * s, zb + 0.56 * s), (0, zb + 0.7 * s)], cage,
              sides=8, loc=(x, y, 0), mod=petals(1, 0.08 * s))
    C.gem(a, f"{tag} drop", 0.04 * s, 0.05 * s, 0.11 * s, cage, loc=(x, y, zb - 0.02 * s), sides=5)


def settle(a):
    """Shift the asset's geometry vertically so its lowest point is Z = 0."""
    meshes = [o for o in a.collection.objects if o.type == "MESH"]
    if os.environ.get("SILVERWOOD_TRIS"):
        counts = sorted(((sum(len(p.vertices) - 2 for p in o.data.polygons), o.name.split(" | ")[-1]) for o in meshes),
                        reverse=True)
        print(f"TRIS {a.id}: " + ", ".join(f"{n}={t}" for t, n in counts[:30]))
    lo = min(v.co.z for o in meshes for v in o.data.vertices)
    for o in meshes:
        o.data.transform(Matrix.Translation((0, 0, -lo)))


def begin(lib, aid, name, loc, max_tris=1500, props=None):
    p = {"eldoria_seed": f"asset_rng('{aid}')", "eldoria_world": "silverwood"}
    p.update(props or {})
    return C.begin_asset(lib, aid, name, location=loc, max_tris=max_tris, props=p)


# ------------------------------------------------------------------ ENV-201
def build_trunk_module(lib, loc):
    a = begin(lib, "ENV-201", "Silverwood giant trunk module", loc,
              props={"roblox_import": "FBX per module; 1 module footprint (4.48 m); flat top at 8.96 m stacks "
                                      "the next trunk section or a canopy."})
    sil, dk, gold, moss, leafm = S("bark_silver"), S("bark_dark"), S("leaf_gold"), S("moss"), S("canopy")
    rng = a.rng
    prof = [(1.5, 0.0), (1.22, 0.35), (1.06, 1.1), (0.99, 2.2), (0.96, 3.4), (0.95, 4.6), (0.94, 5.8), (0.93, 7.0),
            (0.92, 8.0), (0.92, 2 * M)]
    bark(a, "trunk", prof, (sil, dk), sides=21, ridges=7, amp=0.12, twist=9.0, seed=201)
    for i, ang in enumerate((20, 92, 160, 232, 300)):
        root(a, f"root {i}", sil, ang + rng.uniform(-8, 8), 0.75, 1.3, 1.45 + rng.uniform(-0.1, 0.05), 0.48,
             wobble=rng.uniform(-0.25, 0.25))
    for i, z in enumerate((2.7, 6.3)):
        band(a, f"leaf-gold moss band {i}", gold, radius_at(prof, z) * 1.12, z, 0.3, drips=4 + i, seed=21 + i,
             tilt=0.35)
    for i, ang in enumerate((56, 196, 268)):
        t = math.radians(ang)
        o = C.rock(a, f"moss {i}", (0.9, 0.7, 0.28), moss, loc=(1.15 * math.cos(t), 1.15 * math.sin(t), 0.25),
                   rot=(0, 0, ang), detail=0, jag=0.25)
        del o
    soften(C.tube(a, "branch stub", [(0.5, -0.2, 5.6), (1.2, -0.35, 6.1), (1.75, -0.4, 6.75)], [0.34, 0.24, 0.16], sil,
                  sides=7))
    C.foliage(a, "stub leaves", 0.55, leafm, loc=(1.85, -0.42, 6.95), lobes=2, detail=1, squash=0.7)
    for i, (ang, z, r) in enumerate(((-70, 3.9, 0.42), (-55, 3.55, 0.3), (140, 5.2, 0.36))):
        t = math.radians(ang)
        rr = radius_at(prof, z) * 0.98
        C.lathe(a, f"shelf fungus {i}", [(0, z - 0.05), (r, z), (r * 0.9, z + 0.07), (0, z + 0.1)], gold,
                loc=(rr * math.cos(t), rr * math.sin(t), 0), sides=8)
    settle(a)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-202
def build_treehouse(lib, loc):
    a = begin(lib, "ENV-202", "Silverwood treehouse hut", loc,
              props={"roblox_import": "FBX per asset; deck top at 4.48 m (1 module); railing gaps at +X/-X for "
                                      "rope bridges, ladder at -Y. Add collision proxies in Studio."})
    sil, dk, wood, gold, leafm, teal = (S("bark_silver"), S("bark_dark"), S("wood"), S("leaf_gold"), S("canopy"),
                                        S("teal_glow"))
    rng = a.rng
    bark(a, "support trunk", [(1.1, 0), (0.82, 0.35), (0.66, 1.0), (0.6, 2.6), (0.92, DECK - 0.4),
                              (1.05, DECK - 0.2)], (sil, dk), sides=12, ridges=4, amp=0.13, twist=10.0, seed=202)
    for i, ang in enumerate((30, 150, 270)):
        root(a, f"root {i}", sil, ang + rng.uniform(-10, 10), 0.5, 0.9, 1.0, 0.32, sides=4)
    for i, ang in enumerate((45, 135, 225, 315)):
        t = math.radians(ang)
        d = Vector((math.cos(t), math.sin(t), 0))
        pts = [d * 0.35 + Vector((0, 0, 2.3)), d * 1.15 + Vector((0, 0, 3.0)), d * 1.95 + Vector((0, 0, DECK - 0.22))]
        soften(C.tube(a, f"brace {i}", [tuple(p) for p in pts], [0.2, 0.14, 0.1], sil, sides=4))
    C.lathe(a, "deck", [(0, DECK - 0.36), (2.12, DECK - 0.36), (2.3, DECK - 0.18), (2.24, DECK), (0, DECK)], wood,
            sides=12)
    posts = (25, 90, 155, 205, 245, 295, 335)
    for i, ang in enumerate(posts):
        t = math.radians(ang)
        x, y = 2.12 * math.cos(t), 2.12 * math.sin(t)
        C.cylinder(a, f"rail post {i}", 0.06, 1.02, sil, loc=(x, y, DECK + 0.5), sides=5, bevel=0.0)
    for k, (a0, a1) in enumerate(((25, 155), (205, 245), (295, 335))):
        n = max(2, int((a1 - a0) / 22))
        pts = [(2.12 * math.cos(math.radians(a0 + (a1 - a0) * i / n)), 2.12 * math.sin(math.radians(a0 + (a1 - a0) * i / n)),
                DECK + 0.9) for i in range(n + 1)]
        C.tube(a, f"rail {k}", pts, 0, gold, section=(0.08, 0.07))
    # hut
    WZ = DECK + 2.05
    C.lathe(a, "hut wall", [(1.4, DECK - 0.02), (1.4, DECK + 0.14), (1.3, DECK + 0.22), (1.26, WZ), (0, WZ)], wood,
            sides=12)
    for i, ang in enumerate((-125, -55)):
        t = math.radians(ang)
        C.box(a, f"wall rib {i}", (0.13, 0.13, 2.0), sil, loc=(1.3 * math.cos(t), 1.3 * math.sin(t), DECK + 1.04),
              rot=(0, 0, ang), bevel=0.0)
    door = [(-0.42, 0), (0.42, 0), (0.42, 1.25), (0.33, 1.55), (0.17, 1.76), (0, 1.86), (-0.17, 1.76), (-0.33, 1.55),
            (-0.42, 1.25)]
    C.slab(a, "door", door, 0.14, dk, loc=(0, -1.3, DECK), bevel=0.0)
    frame = [(-0.48, 0, 0), (-0.48, 0, 1.28), (-0.38, 0, 1.6), (-0.2, 0, 1.84), (0, 0, 1.95), (0.2, 0, 1.84),
             (0.38, 0, 1.6), (0.48, 0, 1.28), (0.48, 0, 0)]
    C.tube(a, "door frame", frame, 0, gold, loc=(0, -1.33, DECK), section=(0.1, 0.11))
    leaf(a, "door leaf emblem", gold, (0, -1.4, DECK + 0.95), (0, 0, 0), L=0.5, W=0.26, t=0.04)
    for i, ang in enumerate((-10, -170)):
        t = math.radians(ang)
        C.cylinder(a, f"window {i}", 0.27, 0.12, teal, loc=(1.24 * math.cos(t), 1.24 * math.sin(t), DECK + 1.25),
                   rot=(90, 0, ang + 90), sides=6, bevel=0.0)
        C.torus(a, f"window frame {i}", 0.3, 0.05, gold, loc=(1.3 * math.cos(t), 1.3 * math.sin(t), DECK + 1.25),
                rot=(90, 0, ang + 90), seg=6, rseg=3)
    tiers = ((2.05, WZ - 0.25, 1.2, WZ + 0.85), (1.5, WZ + 0.5, 0.75, WZ + 1.55), (1.0, WZ + 1.25, 0.0, WZ + 2.6))
    for i, (rb, zb, rt, zt) in enumerate(tiers):
        prof = [(0, zb + 0.12), (rb, zb), (rt, zt), (0, zt)] if rt > 0 else [(0, zb + 0.12), (rb, zb), (0, zt)]
        lathe_mod(a, f"roof tier {i}", prof, leafm, sides=12, start=15.0 * i, mod=petals(1, -0.18, pinch=0.82))
    soften(C.tube(a, "roof curl", [(0, 0, WZ + 2.45), (0.02, 0, WZ + 2.85), (0.16, 0, WZ + 3.1), (0.32, 0, WZ + 3.02),
                                   (0.3, 0, WZ + 2.86)], [0.08, 0.06, 0.05, 0.04, 0.03], gold, sides=4))
    for i, ang in enumerate((-40,)):
        t = math.radians(ang)
        x, y = 1.72 * math.cos(t), 1.72 * math.sin(t)
        zb = tiers[0][1] + 0.12 * (1 - 1.72 / 2.05)
        C.tube(a, f"lantern chain {i}", [(x, y, zb + 0.12), (x, y, zb - 0.42)], 0.016, gold, sides=4)
        lantern(a, f"lantern {i}", x, y, zb - 0.38, 0.75, gold, teal)
    for i, sx in enumerate((-1, 1)):
        C.beam(a, f"ladder rail {i}", (sx * 0.28, -2.62, 0.0), (sx * 0.28, -2.24, DECK + 0.55), 0.08, 0.08, sil,
               bevel=0.0)
    for k in range(7):
        z = 0.5 + k * 0.6
        y = -2.62 + 0.38 * z / (DECK + 0.55)
        C.box(a, f"rung {k}", (0.62, 0.06, 0.06), wood, loc=(0, y, z), bevel=0.0)
    settle(a)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-203
def build_bridge(lib, loc):
    a = begin(lib, "ENV-203", "Silverwood rope bridge segment", loc,
              props={"roblox_import": "FBX per module; 1 module (4.48 m) along X, deck 5 studs wide; origin at the "
                                      "deck underside centre; raise to 4.48 m to meet the treehouse deck."})
    wood, sil, rope, gold, leafm = S("wood"), S("bark_silver"), N("rope"), S("leaf_gold"), S("canopy")
    rng = a.rng
    L = M
    for sy in (-1, 1):
        C.tube(a, f"stringer {sy}", [(-L / 2, sy * 0.55, 0.09), (0, sy * 0.55, 0.08), (L / 2, sy * 0.55, 0.09)], 0.09,
               sil, sides=6)
    n = 12
    pitch = L / n
    for i in range(n):
        x = -L / 2 + pitch * (i + 0.5)
        C.plank(a, f"plank {i}", 1.52 + rng.uniform(-0.06, 0.06), pitch - 0.05, 0.08, wood,
                loc=(x, rng.uniform(-0.03, 0.03), 0.21), rot=(0, 0, 90 + rng.uniform(-3, 3)), jitter=0.008, bevel=0.012)
    PX, PY, PH = L / 2 - 0.12, 0.8, 1.34
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.cylinder(a, f"post {sx}{sy}", 0.085, PH, sil, loc=(sx * PX, sy * PY, PH / 2), sides=7, radius_top=0.07,
                       bevel=0.0)
            lathe_mod(a, f"post leaf {sx}{sy}", [(0.05, PH - 0.04), (0.14, PH + 0.03), (0, PH + 0.25)], gold, sides=6,
                      loc=(sx * PX, sy * PY, 0), mod=petals(1, 0.07))
            C.torus(a, f"post wrap {sx}{sy}", 0.09, 0.028, gold, loc=(sx * PX, sy * PY, 0.95), seg=7, rseg=3)
            C.beam(a, f"post tie {sx}{sy}", (sx * PX, sy * PY, 0.3), (sx * PX, sy * 0.5, 0.2), 0.06, 0.06, rope,
                   bevel=0.0)

    def sag(x, z0, depth):
        return z0 - depth * (1 - (x / PX) ** 2)

    for sy in (-1, 1):
        pts = [(x, sy * PY, sag(x, 1.2, 0.24)) for x in [-PX + 2 * PX * i / 8 for i in range(9)]]
        C.tube(a, f"hand rope {sy}", pts, 0.035, rope, sides=5)
        pts = [(x, sy * 0.74, sag(x, 0.33, 0.05)) for x in [-PX + 2 * PX * i / 4 for i in range(5)]]
        C.tube(a, f"edge rope {sy}", pts, 0.03, rope, sides=4)
        for k in range(5):
            x = -PX + 2 * PX * (k + 1) / 6
            C.tube(a, f"hanger {sy}{k}", [(x, sy * 0.74, sag(x, 0.33, 0.05)), (x, sy * PY, sag(x, 1.2, 0.24))], 0.018,
                   rope, sides=4)
        for k, x in enumerate((-1.1, 0.3, 1.5)):
            z = sag(x, 1.2, 0.24)
            leaf(a, f"rope leaf {sy}{k}", leafm if k % 2 else gold, (x, sy * (PY + 0.03), z - 0.02),
                 (180 + rng.uniform(-25, 25), 0, 0), L=0.26, W=0.14, t=0.02)
    settle(a)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-204
def build_spiral_stair(lib, loc):
    a = begin(lib, "ENV-204", "Silverwood spiral trunk stair", loc,
              props={"eldoria_xy_tol": 0.8,
                     "roblox_import": "FBX per module; pivot = trunk axis on the grid-cell centre; 16 steps of 1 stud "
                                      "rise make a half turn (-X to +X through -Y) up to the 4.48 m deck."})
    sil, dk, wood, gold, moss = S("bark_silver"), S("bark_dark"), S("wood"), S("leaf_gold"), S("moss")
    rng = a.rng
    prof = [(1.25, 0.0), (0.98, 0.3), (0.86, 0.9), (0.83, 2.2), (0.82, 3.4), (0.8, 4.6), (0.78, 5.6), (0.74, 6.0)]
    bark(a, "trunk", prof, (sil, dk), sides=12, ridges=4, amp=0.14, twist=12.0, seed=204)
    for i, ang in enumerate((60, 140, 240, 320)):
        root(a, f"root {i}", sil, ang + rng.uniform(-10, 10), 0.6, 0.7, 0.85, 0.26, sides=4)
    n, rise = 16, ST
    span = 180.0 / n
    for i in range(n):
        a0 = 180 + i * span
        top = (i + 1) * rise
        sector(a, f"step {i}", 0.62, 2.1, a0 - 0.6, a0 + span + 0.6, top - 0.13, top, wood, bevel=0.02)
    for k, i in enumerate((2, 7, 12)):
        ang = math.radians(180 + (i + 0.5) * span)
        d = Vector((math.cos(ang), math.sin(ang), 0))
        top = (i + 1) * rise
        pts = [d * 0.6 + Vector((0, 0, top - 0.9)), d * 1.15 + Vector((0, 0, top - 0.45)),
               d * 1.75 + Vector((0, 0, top - 0.12))]
        soften(C.tube(a, f"bracket {k}", [tuple(p) for p in pts], [0.12, 0.09, 0.07], sil, sides=5))
    rail_pts = []
    for i in range(0, n, 2):
        ang = math.radians(180 + (i + 0.5) * span)
        top = (i + 1) * rise
        x, y = 1.95 * math.cos(ang), 1.95 * math.sin(ang)
        C.cylinder(a, f"baluster {i}", 0.055, 0.98, sil, loc=(x, y, top + 0.46), sides=5, bevel=0.0)
        rail_pts.append((x, y, top + 0.92))
    ang = math.radians(180 + (n - 0.5) * span)
    rail_pts.append((1.95 * math.cos(ang), 1.95 * math.sin(ang), n * rise + 0.92))
    C.cylinder(a, "baluster end", 0.055, 0.98, sil, loc=(rail_pts[-1][0], rail_pts[-1][1], n * rise + 0.46), sides=6,
               bevel=0.0)
    soften(C.tube(a, "handrail", rail_pts, 0.05, gold, sides=4))
    for i, z in enumerate((5.3,)):
        band(a, f"leaf-gold moss band {i}", gold, radius_at(prof, z) * 1.14, z, 0.28, drips=3, sides=10, seed=24,
             tilt=0.3)
    for i, ang in enumerate((30, 110)):
        t = math.radians(ang)
        C.rock(a, f"moss {i}", (0.7, 0.55, 0.22), moss, loc=(0.95 * math.cos(t), 0.95 * math.sin(t), 0.2),
               rot=(0, 0, ang), detail=0, jag=0.25)
    settle(a)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-205
def strand_paths(centre, offset, turns, phases):
    """Helical strands around a centre polyline lying in the XZ plane."""
    pts = [Vector(p) for p in centre]
    out = []
    for ph in phases:
        path = []
        for i, p in enumerate(pts):
            t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            nrm = Vector((-t.z, 0, t.x))
            u = i / (len(pts) - 1)
            ang = 2 * math.pi * turns * u + math.radians(ph)
            path.append(tuple(p + offset * (math.cos(ang) * nrm + math.sin(ang) * Vector((0, 1, 0)))))
        out.append(path)
    return out


def build_moon_arch(lib, loc):
    a = begin(lib, "ENV-205", "Silverwood moon temple arch", loc,
              props={"roblox_import": "FBX per asset; 1 module wide; walk-through opening ~3 m wide."})
    sil, stone, silver, teal, leafm, gold = (S("bark_silver"), S("stone"), N("silver"), S("teal_glow"), S("canopy"),
                                             S("leaf_gold"))
    rng = a.rng
    X = 1.7
    for sx in (-1, 1):
        lathe_mod(a, f"plinth {sx}", [(0.62, 0), (0.62, 0.18), (0.5, 0.26), (0.46, 0.5), (0.36, 0.5), (0, 0.5)], stone,
                  sides=8, start=22.5, loc=(sx * X, 0, 0))
    C.box(a, "threshold", (2 * X, 0.95, 0.12), stone, loc=(0, 0, 0.06), bevel=0.03)
    for k, x in enumerate((-0.75, 0.0, 0.75)):
        C.box(a, f"threshold slab {k}", (0.66, 0.8, 0.05), stone, loc=(x, 0, 0.13), rot=(0, 0, rng.uniform(-4, 4)),
              bevel=0.0)
    centre = [(-X, 0, 0.35), (-X, 0, 1.2), (-X, 0, 2.1), (-X, 0, 2.9)]
    P0, P1, P2 = Vector((-X, 0, 2.9)), Vector((-X + 0.05, 0, 4.7)), Vector((0, 0, 5.55))
    for i in range(1, 8):
        u = i / 7
        p = (1 - u) ** 2 * P0 + 2 * (1 - u) * u * P1 + u ** 2 * P2
        centre.append(tuple(p))
    radii = [0.2 - 0.09 * i / (len(centre) - 1) for i in range(len(centre))]
    left = [C.tube(a, "core left", centre, radii, sil, sides=6)]
    for k, path in enumerate(strand_paths(centre, 0.17, 2.5, (0, 180))):
        left.append(C.tube(a, f"strand left {k}", path, [r * 0.55 for r in radii], sil, sides=5))
    for o in left:
        C.copy(a, o, o.name.split(" | ")[-1].replace("left", "right"), mirror="X")
    zc = 6.05
    outer = [(0.72 * math.cos(math.radians(t)), 0.72 * math.sin(math.radians(t))) for t in range(200, 341, 14)]
    inner = [(0.56 * math.cos(math.radians(t)), 0.22 + 0.56 * math.sin(math.radians(t))) for t in range(340, 199, -14)]
    C.slab(a, "crescent", outer + inner, 0.16, silver, loc=(0, 0, zc), bevel=0.02)
    C.gem(a, "moon crystal", 0.2, 0.42, 0.28, teal, loc=(0, 0, zc - 0.05), sides=6)
    for sx in (-1, 1):
        C.gem(a, f"plinth crystal {sx}", 0.09, 0.2, 0.08, teal, loc=(sx * X, -0.47, 0.32), rot=(90, 0, 0), sides=5)
        C.foliage(a, f"leaves {sx}", 0.5, leafm, loc=(sx * (X + 0.1), 0.05, 3.15), lobes=3, detail=0, squash=0.8)
        for k, (u, ang) in enumerate(((0.35, 40), (0.6, -30), (0.8, 70))):
            i = int(u * (len(centre) - 1))
            px, _, pz = centre[i]
            leaf(a, f"gold leaf {sx}{k}", gold, (sx * (abs(px) - 0.05), -0.2, pz), (0, sx * ang, 0), L=0.34, W=0.18,
                 t=0.03)
    settle(a)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-206
def build_mushrooms(lib, loc):
    a = begin(lib, "ENV-206", "Silverwood glowing mushroom cluster", loc)
    moss, petal, teal, gill, grass = S("moss"), S("petal"), S("teal_glow"), S("leaf_dark"), S("canopy")
    rng = a.rng
    C.rock(a, "mound", (1.7, 1.45, 0.34), moss, loc=(0, 0, 0.05), detail=1, jag=0.18)
    shrooms = [(0.0, 0.05, 1.3, 0.56), (0.5, -0.32, 0.78, 0.36), (-0.55, -0.22, 0.92, 0.4), (-0.22, 0.52, 0.58, 0.28),
               (0.58, 0.36, 0.46, 0.22), (0.12, -0.62, 0.36, 0.17), (-0.72, 0.28, 0.3, 0.15)]
    for i, (x, y, h, R) in enumerate(shrooms):
        lx, ly = x * 0.12 + rng.uniform(-0.05, 0.05), y * 0.12 + rng.uniform(-0.05, 0.05)
        tx, ty = x + lx, y + ly
        rs = 0.2 * R + 0.025
        C.tube(a, f"stem {i}", [(x, y, 0.05), (x + lx * 0.4, y + ly * 0.4, h * 0.5), (tx, ty, h)],
               [rs * 1.35, rs, rs * 0.9], petal, sides=7)
        C.lathe(a, f"cap {i}", [(0, h - 0.02), (R * 0.97, h + 0.01 * R), (R, h + 0.1 * R), (R * 0.82, h + 0.36 * R),
                                (R * 0.45, h + 0.56 * R), (0, h + 0.62 * R)], teal, loc=(tx, ty, 0), sides=10)
        C.lathe(a, f"gills {i}", [(rs * 0.9, h - 0.09 * R), (R * 0.93, h + 0.03 * R), (0, h + 0.04 * R)], gill,
                loc=(tx, ty, 0), sides=10)
        if R > 0.3:
            for k in range(3):
                t = rng.uniform(0, 6.28)
                rr = R * rng.uniform(0.35, 0.6)
                zz = h + 0.62 * R * (1 - (rr / R) ** 2) * 0.95 + 0.03 * R
                C.rock(a, f"spot {i}{k}", (0.11 * R * 2, 0.11 * R * 2, 0.06 * R * 2), petal,
                       loc=(tx + rr * math.cos(t), ty + rr * math.sin(t), zz), detail=0, jag=0.1, flat_bottom=False)
    for k in range(7):
        t = 2 * math.pi * k / 7 + rng.uniform(-0.2, 0.2)
        r0 = rng.uniform(0.75, 0.95)
        b = Vector((r0 * math.cos(t), r0 * math.sin(t), 0.08))
        d = Vector((math.cos(t), math.sin(t), 0))
        hgt = rng.uniform(0.32, 0.5)
        C.tube(a, f"grass {k}", [tuple(b), tuple(b + d * 0.06 + Vector((0, 0, hgt * 0.6))),
                                 tuple(b + d * 0.2 + Vector((0, 0, hgt)))], 0,
               grass, section=[(0.09, 0.03), (0.06, 0.025), (0.0, 0.0)])
    settle(a)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-207
def build_lantern_post(lib, loc):
    a = begin(lib, "ENV-207", "Silverwood hanging lantern", loc,
              props={"eldoria_xy_tol": 0.45,
                     "roblox_import": "FBX per asset; pivot at the post base; the lantern hangs toward +X."})
    sil, gold, teal, leafm, moss = S("bark_silver"), S("leaf_gold"), S("teal_glow"), S("canopy"), S("moss")
    C.rock(a, "moss mound", (0.8, 0.7, 0.22), moss, loc=(0, 0, 0.05), detail=1, jag=0.2)
    for i, ang in enumerate((40, 160, 280)):
        root(a, f"root {i}", sil, ang, 0.06, 0.35, 0.42, 0.09, sides=5, wobble=0.04)
    crook = [(0, 0, 0.0), (0.02, 0, 0.8), (-0.03, 0, 1.6), (0.02, 0, 2.3), (0.18, 0, 2.72), (0.45, 0, 2.9),
             (0.72, 0, 2.86), (0.86, 0, 2.7)]
    C.tube(a, "crook", crook, [0.1, 0.085, 0.075, 0.068, 0.06, 0.055, 0.05, 0.042], sil, sides=7)
    C.tube(a, "crook tip curl", [(0.86, 0, 2.7), (0.92, 0, 2.6), (0.88, 0, 2.52), (0.82, 0, 2.55)],
           [0.042, 0.035, 0.028, 0.02], sil, sides=6)
    for k, z in enumerate((0.55, 1.9)):
        C.torus(a, f"gold wrap {k}", 0.09 if k == 0 else 0.08, 0.025, gold, loc=(0.0, 0, z), seg=8, rseg=4)
    for k, (z, ang) in enumerate(((1.25, 35), (1.45, -40), (2.15, 50))):
        sx = 1 if k % 2 == 0 else -1
        leaf(a, f"sprout leaf {k}", leafm, (sx * 0.05, 0, z), (0, sx * ang, 0), L=0.32, W=0.17, t=0.025)
    hx = 0.62
    C.tube(a, "chain", [(hx, 0, 2.92), (hx, 0, 2.52)], 0.017, gold, sides=4)
    lantern(a, "lantern", hx, 0, 2.56, 1.0, gold, teal)
    settle(a)
    return C.finish_asset(a, join="material")


# ------------------------------------------------------------------ ENV-208
def ground_h(x, y, seed, half):
    edge = min(1.0, (half - abs(x)) / 0.6, (half - abs(y)) / 0.6)
    edge = max(0.0, edge)
    n = C.noise.noise(Vector((x * 0.6 + seed, y * 0.6 - seed, 0.3)))
    return 0.25 + 0.2 * n * edge + 0.06 * edge


def build_floor_tile(lib, loc):
    a = begin(lib, "ENV-208", "Silverwood forest floor tile", loc,
              props={"roblox_import": "FBX per module; 4.48 m x 4.48 m, edges flat at 0.25 m so tiles join."})
    moss, soil, sil, fern, teal, gold = (S("moss"), S("leaf_dark"), S("bark_silver"), S("canopy"), S("teal_glow"),
                                         S("leaf_gold"))
    stone = sil
    rng = a.rng
    half, n, seed = M / 2, 8, 2.08
    bm = bmesh.new()
    top = [[bm.verts.new((-half + M * i / n, -half + M * j / n, ground_h(-half + M * i / n, -half + M * j / n, seed, half)))
            for j in range(n + 1)] for i in range(n + 1)]
    bot = [[bm.verts.new((-half + M * i / n, -half + M * j / n, 0.0)) for j in range(n + 1)] for i in range(n + 1)]
    for i in range(n):
        for j in range(n):
            f = bm.faces.new((top[i][j], top[i + 1][j], top[i + 1][j + 1], top[i][j + 1]))
            cx, cy = -half + M * (i + 0.5) / n, -half + M * (j + 0.5) / n
            if C.noise.noise(Vector((cx * 0.9 - 3.1, cy * 0.9 + 1.7, 0.5))) < -0.18:
                f.material_index = 1
            f = bm.faces.new((bot[i][j + 1], bot[i + 1][j + 1], bot[i + 1][j], bot[i][j]))
            f.material_index = 1
    ring_t = [top[i][0] for i in range(n)] + [top[n][j] for j in range(n)] + \
             [top[i][n] for i in range(n, 0, -1)] + [top[0][j] for j in range(n, 0, -1)]
    ring_b = [bot[i][0] for i in range(n)] + [bot[n][j] for j in range(n)] + \
             [bot[i][n] for i in range(n, 0, -1)] + [bot[0][j] for j in range(n, 0, -1)]
    for k in range(len(ring_t)):
        q = (k + 1) % len(ring_t)
        f = bm.faces.new((ring_b[k], ring_b[q], ring_t[q], ring_t[k]))
        f.material_index = 1
    C.emit(a, "ground", bm, [moss, soil], smooth=False)
    roots = [[(-2.0, -1.2, -0.05), (-1.45, -0.85, 0.12), (-0.85, -0.75, 0.02), (-0.2, -0.85, 0.16), (0.6, -0.4, 0.05)],
             [(1.95, 1.5, -0.05), (1.35, 1.0, 0.14), (0.95, 0.35, 0.03), (0.6, -0.4, 0.08)],
             [(-1.7, 1.95, -0.05), (-1.1, 1.3, 0.12), (-0.4, 0.8, 0.0)]]
    for k, pts in enumerate(roots):
        path = [(x, y, ground_h(x, y, seed, half) + dz) for x, y, dz in pts]
        rad = [0.08] + [0.17 - 0.015 * i for i in range(len(pts) - 2)] + [0.11]
        C.tube(a, f"root {k}", path, rad, sil, sides=6)
    C.rock(a, "root knot", (0.55, 0.5, 0.36), sil, loc=(0.6, -0.4, ground_h(0.6, -0.4, seed, half) + 0.1), detail=0,
           jag=0.2)
    for k, (x, y, h, r) in enumerate(((0.95, -0.25, 0.32, 0.13), (1.12, -0.5, 0.22, 0.09), (-0.6, 1.0, 0.26, 0.1))):
        z = ground_h(x, y, seed, half) - 0.03
        C.cylinder(a, f"glow stem {k}", 0.035, h, sil, loc=(x, y, z + h / 2), sides=5,
                   bevel=0.0)
        C.lathe(a, f"glow cap {k}", [(0, z + h - 0.02), (r, z + h), (r * 0.6, z + h + r * 0.5), (0, z + h + r * 0.62)],
                teal, sides=8)
    for k, (x, y, s) in enumerate(((1.3, -1.3, 1.0), (-1.3, 0.2, 0.85), (0.4, 1.6, 0.75))):
        z = ground_h(x, y, seed, half)
        C.rock(a, f"moss mound {k}", (0.75 * s, 0.62 * s, 0.24 * s), moss, loc=(x, y, z + 0.03), detail=0, jag=0.25)
    for k, (x, y, s) in enumerate(((-1.0, -1.15, 1.25), (1.25, 0.35, 1.15), (-0.35, 0.05, 1.0))):
        z = ground_h(x, y, seed, half) - 0.02
        for f in range(5):
            t = 2 * math.pi * f / 5 + rng.uniform(-0.25, 0.25)
            d = Vector((math.cos(t), math.sin(t), 0))
            ln = s * rng.uniform(0.62, 0.78)
            p0 = Vector((x, y, z))
            pts = [p0 + d * 0.04, p0 + d * ln * 0.35 + Vector((0, 0, ln * 0.55)),
                   p0 + d * ln * 0.75 + Vector((0, 0, ln * 0.6)), p0 + d * ln + Vector((0, 0, ln * 0.32))]
            C.tube(a, f"fern {k}{f}", [tuple(p) for p in pts], 0, fern,
                   section=[(0.05, 0.03), (0.22 * s, 0.03), (0.16 * s, 0.025), (0.0, 0.0)])
    for k, (x, y, sz) in enumerate(((1.7, -0.5, 0.36), (-0.6, -1.85, 0.3), (-1.9, 0.9, 0.26))):
        C.rock(a, f"stone {k}", (sz, sz * 0.85, sz * 0.6), stone, loc=(x, y, ground_h(x, y, seed, half) + sz * 0.15),
               detail=0, jag=0.2)
    for k in range(7):
        x, y = rng.uniform(-1.9, 1.9), rng.uniform(-1.9, 1.9)
        z = ground_h(x, y, seed, half) + 0.012
        C.slab(a, f"fallen leaf {k}", leaf_pts(0.36, 0.2), 0.03, gold, loc=(x, y, z), rot=(0, 0, rng.uniform(0, 360)),
               axis="Z")
    settle(a)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-209
def build_gate(lib, loc):
    a = begin(lib, "ENV-209", "Silverwood elven gate", loc,
              props={"roblox_import": "FBX per asset; 1 module wide, passage ~3 m; banner hangs at the arch centre."})
    sil, dk, gold, leafm, cloth, teal = (S("bark_silver"), S("bark_dark"), S("leaf_gold"), S("canopy"), S("cloth"),
                                         S("teal_glow"))
    rng = a.rng
    X = 1.95
    prof = [(0.82, 0.0), (0.6, 0.35), (0.5, 1.0), (0.48, 2.2), (0.45, 3.6), (0.42, 4.8), (0.3, 5.35), (0, 5.6)]
    for sx in (-1, 1):
        bark(a, f"trunk {sx}", prof, (sil, dk), sides=12, ridges=4, amp=0.15, twist=-14.0 * sx, seed=209 + sx,
             loc=(sx * X, 0, 0), bend=lambda z, sx=sx: (sx * 0.12 * math.sin(z / 1.8), 0.08 * math.sin(z / 2.3)))
        for i, ang in enumerate((135, 300)):
            ang2 = ang if sx < 0 else 180 - ang
            o = root(a, f"root {sx}{i}", sil, ang2, 0.35, 0.7, 0.8, 0.26, sides=4)
            o.data.transform(Matrix.Translation((sx * X, 0, 0)))
        helix = []
        for k in range(9):
            z = 0.9 + 3.2 * k / 8
            t = 1.4 * math.pi * k / 8 * (-sx) - math.pi / 2
            r = radius_at(prof, z) * 1.1
            helix.append((sx * X + sx * 0.12 * math.sin(z / 1.8) + r * math.cos(t), 0.08 * math.sin(z / 2.3) + r * math.sin(t), z))
        soften(C.tube(a, f"carved spiral {sx}", helix, 0.05, gold, sides=4))
        leaf(a, f"trunk leaf emblem {sx}", gold, (sx * X, -0.55, 1.5), (0, 0, 0), L=0.62, W=0.32, t=0.08)
        C.foliage(a, f"crown {sx}", 1.05, leafm, loc=(sx * (X + 0.1), 0, 5.55), lobes=2, detail=1, squash=0.72)
    centre = [(-X + 2 * X * i / 10, 0, 4.55 + 1.35 * math.sin(math.pi * i / 10)) for i in range(11)]
    soften(C.tube(a, "arch core", centre, [0.22, 0.18, 0.16, 0.15, 0.14, 0.14, 0.14, 0.15, 0.16, 0.18, 0.22], dk,
                  sides=6))
    for k, path in enumerate(strand_paths(centre, 0.2, 2.5, (0, 180))):
        soften(C.tube(a, f"arch strand {k}", path, 0.1, sil if k == 0 else gold, sides=4))
    apex = 4.55 + 1.35
    C.cylinder(a, "banner rod", 0.04, 1.3, dk, loc=(0, 0, apex - 0.42), rot=(0, 90, 0), sides=6, bevel=0.0)
    for sx in (-1, 1):
        x = sx * 0.55
        zc = 4.55 + 1.35 * math.sin(math.pi * (x + X) / (2 * X))
        C.tube(a, f"banner cord {sx}", [(x, 0, apex - 0.42), (x, 0, zc)], 0.02, gold, sides=4)
    C.banner(a, "banner", 1.0, 1.85, gold, loc=(0, 0, apex - 0.42), thickness=0.04, wave=0.035, columns=6)
    leaf(a, "banner leaf", cloth, (0, -0.08, apex - 1.75), (0, 0, 0), L=0.8, W=0.42, t=0.03)
    C.gem(a, "keystone crystal", 0.16, 0.22, 0.22, teal, loc=(0, -0.2, apex), rot=(90, 0, 0), sides=6)
    for k in range(3):
        i = (2, 5, 8)[k]
        px, _, pz = centre[i]
        leaf(a, f"arch leaf {k}", gold if k % 2 else leafm, (px, -0.12, pz + 0.05),
             (0, rng.uniform(-60, 60), 0), L=0.34, W=0.18, t=0.03)
    settle(a)
    return C.finish_asset(a, join="material", recenter=True)


# ------------------------------------------------------------------ ENV-210
def build_great_tree(lib, loc):
    a = begin(lib, "ENV-210", "Silverwood great glowing tree", loc, max_tris=3000,
              props={"roblox_import": "FBX hero prop; ~3 modules footprint; teal _Neon canopy undersides, vines and "
                                      "runes. Add a trunk collision proxy in Studio."})
    sil, dk, leafm, teal, moss, gold = (S("bark_silver"), S("bark_dark"), S("canopy"), S("teal_glow"), S("moss"),
                                        S("leaf_gold"))
    rng = a.rng
    prof = [(2.7, 0.0), (2.05, 0.45), (1.65, 1.3), (1.45, 3.2), (1.32, 6.0), (1.2, 8.4), (1.0, 10.4), (0.7, 12.0),
            (0, 12.9)]
    def bend(z):
        return (0.55 * math.sin(z / 4.5), 0.3 * math.sin(z / 3.2 + 0.6) - 0.3 * math.sin(0.6))

    bark(a, "trunk", prof, (sil, dk), sides=15, ridges=5, amp=0.15, twist=7.0, seed=210, bend=bend)
    for i in range(7):
        ang = i * 360 / 7 + rng.uniform(-12, 12)
        root(a, f"root {i}", sil, ang, 1.35, 1.9, rng.uniform(2.5, 3.3), 0.62, sides=5, wobble=rng.uniform(-0.5, 0.5))
    clumps = [((4.2, -1.0, 11.4), 2.6, 3), ((-3.9, -1.7, 11.8), 2.5, 3), ((-1.3, 4.0, 12.3), 2.5, 3),
              ((3.0, 3.1, 12.9), 2.4, 3), ((0.4, -3.9, 12.6), 2.3, 3), ((0.4, 0.2, 14.6), 3.4, 4)]
    for i, ((x, y, z), r, lobes) in enumerate(clumps):
        if i < 5:
            h0 = 7.6 + 0.7 * i
            bx, by = bend(h0)
            d = Vector((x - bx, y - by, 0)).normalized()
            base = Vector((bx, by, h0))
            pts = [base + d * 0.3, base + d * 1.8 + Vector((0, 0, 1.0)), Vector((x * 0.8, y * 0.8, z - 0.8))]
            soften(C.tube(a, f"branch {i}", [tuple(p) for p in pts], [0.55, 0.36, 0.22], sil, sides=6))
        C.foliage(a, f"canopy {i}", r, leafm, loc=(x, y, z), lobes=lobes, detail=1, squash=0.58, shade_mat=teal, jag=0.22)
    zb = 5.4
    band(a, "leaf-gold rune band", gold, radius_at(prof, zb) * 1.14, zb, 0.3, drips=5, sides=12, seed=2101, tilt=0.4)
    for i in range(7):
        (x, y, z), r, _ = clumps[i % 5]
        t = rng.uniform(0, 6.28)
        px, py = x + 0.6 * r * math.cos(t), y + 0.6 * r * math.sin(t)
        top = z - 0.2 * r
        ln = rng.uniform(1.8, 3.4)
        C.tube(a, f"vine {i}", [(px, py, top), (px + 0.12, py, top - ln * 0.45), (px, py + 0.1, top - ln)],
               [0.08, 0.06, 0.045], teal, sides=4)
        C.gem(a, f"vine seed {i}", 0.13, 0.12, 0.22, teal, loc=(px, py + 0.1, top - ln - 0.08), sides=5)
    for k, (ang, z) in enumerate(((-90, 2.6), (-58, 3.5), (-122, 3.7), (-90, 4.5), (90, 3.2), (20, 3.4))):
        t = math.radians(ang)
        bx, by = bend(z)
        r = radius_at(prof, z) * 1.12
        c = Vector((bx + r * math.cos(t), by + r * math.sin(t), z))
        tang = Vector((-math.sin(t), math.cos(t), 0))
        h, w = 0.42, 0.24
        bars = [((0, -h), (0, h)), ((0, h * 0.5), (w, h)), ((0, h * 0.5), (-w, h)), ((0, -h * 0.4), (w, -h * 0.1))]
        if k % 2:
            bars = [((0, -h), (0, h)), ((-w, 0), (w, 0)), ((-w, h * 0.6), (0, h)), ((w, -h * 0.6), (0, -h))]
        for b, ((u0, v0), (u1, v1)) in enumerate(bars):
            p0 = c + tang * u0 + Vector((0, 0, v0))
            p1 = c + tang * u1 + Vector((0, 0, v1))
            C.beam(a, f"rune {k}.{b}", tuple(p0), tuple(p1), 0.09, 0.09, teal, bevel=0.0)
    for i, ang in enumerate((30, 150, 260)):
        t = math.radians(ang)
        C.rock(a, f"moss {i}", (1.4, 1.0, 0.4), moss, loc=(2.3 * math.cos(t), 2.3 * math.sin(t), 0.3), rot=(0, 0, ang),
               detail=0, jag=0.25)
    settle(a)
    return C.finish_asset(a, join="material", recenter=True)


BUILDERS = [build_trunk_module, build_treehouse, build_bridge, build_spiral_stair, build_moon_arch, build_mushrooms,
            build_lantern_post, build_floor_tile, build_gate, build_great_tree]
RESULTS = []


def run(library):
    for i, fn in enumerate(BUILDERS):
        stats = fn(library, C.grid_position(i, columns=5, spacing=22.0))
        RESULTS.append(stats)
        print(f"BUILT {stats.get('id')} {stats['collection']}: {stats.get('tris')} tris, ok={stats['ok']} "
              f"{stats['issues']}")


if __name__ == "__main__":
    C.main(run, BLEND_NAME)
    out = os.environ.get("SILVERWOOD_QA_JSON")
    if out:
        Path(out).write_text(json.dumps([{k: v for k, v in r.items() if k != "issues" or True} for r in RESULTS],
                                        indent=1, default=list), encoding="utf-8")
