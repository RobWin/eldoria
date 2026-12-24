"""Greenvale scatter set: 2 oaks, 3 rocks, bush, fern, wooden fence segment, each with LODs.

LOD0 is the visible mesh in the .blend (exported by `assets prepare`); LOD1/LOD2 live in hidden
sibling collections and are exported by the generator as <id>-lodN.glb. Same seeds across LODs keep
the silhouettes consistent. Pivot: ground at the trunk/centre (fence: segment start, fence line).
Collision: only trunks, rocks and fence get proxies; crowns, bushes and ferns do not
collide (CanCollide off), per the curriculum rules in the landscape design notes.
"""
import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector

import common as C
from gv_lib import Build, G, MOD, X, bx


def merge(b, a, name):
    parts = [o for o in a.objects if o.type == "MESH"]
    if len(parts) > 1:
        return C.join(a, parts, name)
    parts[0].name = parts[0].data.name = f"{b.a.name} | {name}"
    return parts[0]


def sit(o, embed):
    z0 = min(v.co.z for v in o.data.vertices)
    o.data.transform(Matrix.Translation((0, 0, -embed - z0)))


def lod_loop(b, make, levels, embed=None):
    """Build LOD0 into the asset and the other levels into hidden collections."""
    mk = b.new_parts()
    make(b.a, 0)
    obj = merge(b, b.a, "MOD mesh")
    if embed is not None:
        sit(obj, embed)
    b.module("mesh", [obj], (0, 0, 0), (1, 1, 1), "scatter-piece", "single mesh, ground pivot")
    for n in levels:
        la = b.lod_asset(n)
        make(la, n)
        o = merge(b, la, f"LOD{n}")
        o.hide_render = True
        o["eldoria_lod"] = n
        if embed is not None:
            sit(o, embed)
    return obj


def trunk_pts(rnd, h, lean, n=5):
    pts, rad = [], []
    for i in range(n):
        t = i / (n - 1)
        pts.append((lean[0] * t * t * h * 0.12 + rnd.uniform(-0.03, 0.03), lean[1] * t * t * h * 0.12, h * t))
    return pts


# ------------------------------------------------------------------ oaks
OAKS = {
    "a": dict(name="Greenvale Oak A", h=5.4, tr=(0.62, 0.5, 0.4, 0.32, 0.2), lean=(0.8, 0.2), seed=11,
              crown=[(0.0, 0.0, 7.4, 3.5), (2.9, 0.4, 6.4, 2.5), (-2.6, 1.3, 6.9, 2.5), (0.7, -2.7, 6.5, 2.4),
                     (-0.9, 2.7, 8.4, 2.3), (1.8, 1.6, 8.7, 2.1)],
              limbs=[((0.2, 0.0, 4.0), (2.2, 0.3, 6.0)), ((0.2, 0.0, 4.2), (-2.0, 1.0, 6.2)), ((0.2, 0.0, 4.6), (0.3, -1.8, 6.1))],
              extra=[((0.2, 0.0, 3.0), (1.6, -0.6, 4.2)), ((0.2, 0.1, 3.4), (-1.5, -0.4, 4.6)), ((0.4, 0.1, 4.9), (0.8, 1.4, 6.6))],
              desc="broad spreading crown, about 10 m tall"),
    "b": dict(name="Greenvale Oak B", h=6.6, tr=(0.5, 0.4, 0.33, 0.26, 0.17), lean=(-1.0, 0.5), seed=29,
              crown=[(-0.6, 0.2, 9.4, 3.0), (1.9, -0.5, 8.4, 2.3), (-2.4, 0.9, 8.1, 2.2), (0.3, 2.0, 10.9, 2.1),
                     (-0.2, -2.1, 9.2, 2.0), (2.2, 1.7, 10.3, 1.7), (-1.9, -1.3, 10.6, 1.6)],
              limbs=[((-0.5, 0.3, 5.4), (1.4, -0.4, 8.0)), ((-0.5, 0.3, 5.6), (-2.0, 0.8, 7.7)), ((-0.5, 0.3, 6.0), (0.1, 1.6, 9.6))],
              extra=[((-0.5, 0.3, 4.0), (0.9, -0.3, 5.6)), ((-0.5, 0.3, 4.4), (-1.6, 0.2, 6.0)), ((-0.5, 0.3, 6.4), (-1.0, -1.0, 8.4))],
              desc="taller, narrower crown with a leaning trunk and a higher fork, about 12 m tall"),
}


def make_oak(key):
    d = OAKS[key]

    def make(a, lod):
        sides = (10, 6, 4)[lod]
        det = (1, 0, 0)[lod]
        lobes = (4, 3, 2)[lod]
        oak, leaf, light, shade = G("oak"), G("leaf"), G("leaf_light"), G("leaf_shade")
        rnd = random.Random(d["seed"])
        pts = trunk_pts(rnd, d["h"], d["lean"])
        pts = [(x - 0.0, y, z) for x, y, z in pts]
        C.tube(a, "trunk", pts, [r * 1.3 for r in d["tr"]], oak, sides=sides, smooth=(lod == 0))
        nroots = (7, 5, 3)[lod]
        for i in range(nroots):
            ang = 2 * math.pi * i / nroots + 0.4
            r0 = d["tr"][0]
            C.tube(a, f"root {i}", [(r0 * 0.5 * math.cos(ang), r0 * 0.5 * math.sin(ang), 0.55),
                                    (r0 * 1.25 * math.cos(ang), r0 * 1.25 * math.sin(ang), 0.12),
                                    (r0 * 2.0 * math.cos(ang), r0 * 2.0 * math.sin(ang), -0.04)], [0.22, 0.17, 0.05], oak, sides=max(4, sides - 2), smooth=False)
        if lod < 2:
            for k, (p0, p1) in enumerate(d["limbs"] + d["extra"]):
                mid = ((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, (p0[2] + p1[2]) / 2 - 0.2)
                C.tube(a, f"limb {k}", [p0, mid, p1], [0.2, 0.16, 0.1], oak, sides=max(4, sides - 3), smooth=False)
        crown = d["crown"] if lod < 2 else d["crown"][:4]
        for k, (x, y, z, r) in enumerate(crown):
            C.foliage(a, f"crown {k}", r, light if k % 3 == 1 else leaf, loc=(x, y, z), seed=d["seed"] * 7 + k, lobes=lobes,
                      detail=det, squash=0.78, shade_mat=shade, jag=0.17)

    def build():
        b = Build(f"env-greenvale-oak-{key}", d["name"], max_tris=3000, xy_tol=2.0,
                  props={"eldoria_pivot_note": "ground at the trunk centre; crown is asymmetric so the bbox-centre rule is waived",
                         "eldoria_ground_embed": 0.1})
        lod_loop(b, make, (1, 2))
        tp = trunk_pts(random.Random(d["seed"]), d["h"], d["lean"])
        ring = []
        for (px, py, pz), r in list(zip(tp, [r * 1.3 for r in d["tr"]]))[:4]:
            ring += [(px + r * math.cos(2 * math.pi * i / 8), py + r * math.sin(2 * math.pi * i / 8), pz) for i in range(8)]
        b.col_hull("trunk", ring, "mesh")
        return b, {"description": f"Greenvale {d['name']}: {d['desc']}; LOD0/1/2 provided.", "max_triangles": 3000,
                   "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.make_oak)",
                   "pivot": "ground at the trunk base (not bbox centre)",
                   "notes": "Flat-colour faceted crown (no leaf cards): trunk collides (hull proxy), crown does not."}
    return build


# ------------------------------------------------------------------ rocks
def moss_cap(obj, moss, thr=0.84):
    me = obj.data
    me.materials.append(moss)
    idx = len(me.materials) - 1
    for p in me.polygons:
        if p.normal.z > thr:
            p.material_index = idx


ROCKS = {
    "a": dict(name="Greenvale Boulder", seed=301, parts=[((2.5, 2.1, 1.8), (0, 0, 0.78), 0, 0.2), ((0.9, 0.8, 0.55), (1.7, -0.9, 0.2), 40, 0.18),
                                                       ((0.7, 0.6, 0.45), (-1.5, 1.1, 0.15), 100, 0.16)],
              desc="rounded mossy boulder with two small satellites"),
    "b": dict(name="Greenvale Outcrop", seed=317, parts=[((3.4, 1.7, 0.9), (0, 0, 0.35), 8, 0.24), ((2.0, 1.3, 0.8), (-0.4, 0.2, 0.95), -12, 0.26),
                                                       ((1.3, 1.1, 1.5), (1.6, 0.7, 0.62), 30, 0.3), ((0.9, 0.7, 0.6), (-1.8, -0.6, 0.2), 60, 0.25)],
              desc="flat layered outcrop: slab, capstone and a leaning block"),
    "d": dict(name="Greenvale Fieldstones", seed=347, bigs={0},
              parts=[((0.9, 0.8, 0.5), (0, 0, 0.18), 10, 0.2), ((0.6, 0.5, 0.35), (0.9, 0.3, 0.12), 80, 0.2), ((0.5, 0.45, 0.3), (-0.7, 0.5, 0.1), 140, 0.2),
                     ((0.45, 0.4, 0.28), (0.3, -0.8, 0.09), 20, 0.2), ((0.35, 0.3, 0.2), (-0.9, -0.6, 0.06), 200, 0.2), ((0.3, 0.28, 0.18), (1.4, -0.5, 0.05), 300, 0.2)],
              desc="cluster of six small fieldstones for path edges and meadows"),
    "e": dict(name="Greenvale Cliff Slab", seed=359, bigs={0, 1},
              parts=[((5.0, 2.4, 2.6), (0, 0, 1.15), 5, 0.22), ((2.2, 1.6, 1.2), (2.6, 1.3, 0.5), 40, 0.22)],
              desc="large tilted cliff slab with a rubble block, for ridge and river-bank dressing"),
    "c": dict(name="Greenvale Standing Stone", seed=331, parts=[((1.3, 1.0, 3.6), (0, 0, 1.65), 12, 0.14), ((1.0, 0.8, 0.5), (0.9, 0.5, 0.15), 70, 0.16),
                                                              ((0.8, 0.7, 0.4), (-0.7, -0.7, 0.1), 20, 0.15)],
              desc="tall weathered standing stone with rubble at its foot"),
}


def make_rock(key):
    d = ROCKS[key]

    def make(a, lod):
        stone, dk, moss = G("stone"), G("stone_dark"), G("moss")
        for k, (size, loc, rz, jag) in enumerate(d["parts"]):
            big = (k in d["bigs"]) if "bigs" in d else (k == 0 or (key != "a" and k < 2))
            det = {0: 2 if big else 1, 1: 1 if big else 0, 2: 0}[lod]
            o = C.rock(a, f"rock {k}", size, stone if k % 2 == 0 else dk, loc=loc, rot=(0, 0, rz), seed=d["seed"] + k, detail=det, jag=jag * 1.35)
            if k == 0 or key == "b":
                moss_cap(o, moss)

    def build():
        b = Build(f"env-greenvale-rock-{key}", d["name"], max_tris=800, xy_tol=1.2,
                  props={"eldoria_ground_embed": 0.35,
                         "eldoria_pivot_note": "ground at the pile centre"})
        lod_loop(b, make, (1, 2))
        o = b.modules[0]["obj"]
        pts = [tuple(v.co) for v in o.data.vertices]
        b.col_hull("rock hull", pts, "mesh")
        return b, {"description": f"Greenvale {d['name']}: {d['desc']}; LOD0/1/2 provided.", "max_triangles": 800,
                   "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.make_rock)",
                   "pivot": "ground at the pile centre; bottoms are embedded up to 0.35 m so the rock sits into terrain",
                   "notes": "Flat-shaded faceted rocks, moss on up-facing faces via a second material slot."}
    return build


# ------------------------------------------------------------------ bush and fern
def make_bush(a, lod):
    leaf, light, shade = G("leaf"), G("leaf_light"), G("leaf_shade")
    berry = G("roof_red")
    det, lobes = (1, 0, 0)[lod], (3, 3, 2)[lod]
    clumps = [(0.0, 0.0, 0.55, 0.95, leaf), (0.85, 0.35, 0.42, 0.7, light), (-0.8, 0.3, 0.4, 0.68, light), (0.05, -0.75, 0.38, 0.6, leaf)]
    if lod == 2:
        clumps = clumps[:2]
    for k, (x, y, z, r, m) in enumerate(clumps):
        C.foliage(a, f"clump {k}", r, m, loc=(x, y, z), seed=400 + k, lobes=lobes, detail=det, squash=0.9, shade_mat=shade, jag=0.18)
    if lod == 0:
        rnd = random.Random(55)
        bpy.context.view_layer.update()
        # berries sit on upward-facing vertices of the clump meshes, outside the other clumps
        spots = []
        for o in [o for o in a.objects if o.type == "MESH"]:
            for v in o.data.vertices:
                p = o.matrix_world @ v.co
                if v.normal.z > 0.35 and all(math.dist(p, (x, y, z)) > r * 0.92 for x, y, z, r, _m in clumps):
                    spots.append(p)
        for k, p in enumerate(rnd.sample(spots, min(12, len(spots)))):
            C.box(a, f"berry {k}", (0.13, 0.13, 0.13), berry, loc=tuple(p),
                  rot=(rnd.uniform(0, 90), rnd.uniform(0, 90), rnd.uniform(0, 90)), bevel=0)


def build_bush():
    b = Build("env-greenvale-bush", "Greenvale Berry Bush", max_tris=1500, xy_tol=0.6,
              props={"eldoria_ground_embed": 0.25, "eldoria_pivot_note": "ground at the clump centre"})
    lod_loop(b, make_bush, (1, 2), embed=0.04)
    return b, {"description": "Greenvale berry bush: four faceted leaf clumps with red berries; LOD0/1/2 provided.", "max_triangles": 1500,
               "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_bush)", "pivot": "ground at the clump centre",
               "notes": "Non-colliding scatter (CanCollide off, RenderFidelity Performance)."}


def make_fern(a, lod):
    leaf, light = G("leaf"), G("leaf_light")
    nf, npts = (15, 10, 6)[lod], (8, 5, 3)[lod]
    rnd = random.Random(77)
    for k in range(nf):
        yaw = 2 * math.pi * k / nf + rnd.uniform(-0.2, 0.2)
        reach = rnd.uniform(0.95, 1.35)
        hgt = rnd.uniform(0.55, 0.85)
        pts, sec = [], []
        for i in range(npts):
            t = i / (npts - 1)
            r = reach * t
            z = 0.1 + hgt * math.sin(math.pi * 0.85 * t) * (1 - 0.35 * t)
            pts.append((r * math.cos(yaw), r * math.sin(yaw), z))
            w = 0.05 + 0.2 * math.sin(math.pi * min(t * 1.1, 1.0)) ** 0.8 if i < npts - 1 else 0.0
            sec.append((max(w, 0.0), 0.03 if i < npts - 1 else 0.0))
        C.tube(a, f"frond {k}", pts, 0, leaf if k % 2 else light, section=sec, smooth=False)


def build_fern():
    b = Build("env-greenvale-fern", "Greenvale Fern", max_tris=1000, xy_tol=0.5,
              props={"eldoria_ground_embed": 0.1, "eldoria_pivot_note": "ground at the plant centre"})
    lod_loop(b, make_fern, (1, 2), embed=0.02)
    return b, {"description": "Greenvale fern: radial fronds as thin closed ribbons (no double-sided cards needed); LOD0/1/2 provided.",
               "max_triangles": 1000, "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_fern)",
               "pivot": "ground at the plant centre", "notes": "Non-colliding scatter; fronds are 3 cm thick solids."}


# ------------------------------------------------------------------ fence
def make_fence(a, lod):
    oak, tim = G("oak"), G("oak_dark")
    H = 1.0
    for x in (0.14, 2.38):
        C.box(a, f"post {x}", (0.22, 0.22, 1.2), tim, loc=(x, 0, 0.6), bevel=0.02 if lod == 0 else 0)
        if lod == 0:
            C.cylinder(a, f"post cap {x}", 0.18, 0.18, tim, loc=(x, 0, 1.29), rot=(0, 0, 45), sides=4, radius_top=0.0, bevel=0)
    if lod < 2:
        for z in (0.32, 0.78):
            C.box(a, f"rail {z}", (MOD, 0.07, 0.12), tim, loc=(MOD / 2, -0.12, z), bevel=0)
        step = (0.26, 0.56)[lod]
        n = int(round((MOD - 0.3) / step))
        for i in range(n):
            x = 0.3 + (i + 0.5) * (MOD - 0.3) / n
            w = 0.14 if lod == 0 else 0.3
            C.box(a, f"picket {i}", (w, 0.04, H - 0.1), oak, loc=(x, 0.0, (H - 0.1) / 2 + 0.05), bevel=0)
            if lod == 0:
                C.slab(a, f"tip {i}", [(-w / 2, 0), (w / 2, 0), (0, 0.12)], 0.04, oak, loc=(x, 0.0, H - 0.05), axis="Y")
    else:
        C.box(a, "panel", (MOD - 0.3, 0.05, 0.9), oak, loc=(MOD / 2 + 0.1, 0.0, 0.55), bevel=0)


def build_fence():
    b = Build("env-greenvale-fence-wood", "Greenvale Wooden Fence", max_tris=800, xy_tol=100.0,
              props={"eldoria_pivot_note": "segment start on the fence line (x = 0), one 16-stud module along +X; "
                                           "posts at x=0.14 and 2.38 m so segments chain with a constant 2.24 m post spacing"})
    lod_loop(b, make_fence, (1, 2))
    b.col_box("fence line", (MOD, 0.3, 1.2), (MOD / 2, 0.0, 0.6), "mesh")
    return b, {"description": "Greenvale wooden picket fence, one 16-stud module, snaps end to end; LOD0/1/2 provided.", "max_triangles": 800,
               "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_fence)",
               "pivot": "segment start x=0 on the fence line, ground z=0", "notes": "Single thin box collision proxy."}


def ridged(a, name, r0, r1, height, mat, sides, loc, rot=(0, 0, 0), seed=1):
    """Tapered trunk with alternating radius (bark furrows); axis = local Z, centred on loc."""
    rnd = random.Random(seed)
    k = [(1.08 if i % 2 == 0 else 0.92) + rnd.uniform(-0.03, 0.03) for i in range(sides)]
    bm = bmesh.new()
    rings = [[bm.verts.new((r * k[i] * math.cos(2 * math.pi * i / sides), r * k[i] * math.sin(2 * math.pi * i / sides), z))
              for i in range(sides)] for r, z in ((r0, -height / 2), (r1, height / 2))]
    for i in range(sides):
        j = (i + 1) % sides
        bm.faces.new((rings[0][i], rings[0][j], rings[1][j], rings[1][i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[1])
    return C.emit(a, name, bm, mat, C.xform(loc, rot), False)


# ------------------------------------------------------------------ stump, fallen log, wall remnant, fence variants, more rocks
def make_stump(a, lod):
    bark, wood, moss = G("oak_dark"), G("oak"), G("moss")
    sides = (14, 8, 6)[lod]
    ridged(a, "stump", 0.58, 0.46, 0.8, bark, sides, (0, 0, 0.4), seed=613)
    C.cylinder(a, "cut face", 0.42, 0.06, wood, loc=(0, 0, 0.82), sides=sides, bevel=0)
    n = (5, 3, 0)[lod]
    for k in range(n):
        ang = k * 360.0 / n + 20
        r = 0.62
        C.box(a, f"root {k}", (0.55, 0.2, 0.16), bark, loc=(r * math.cos(math.radians(ang)), r * math.sin(math.radians(ang)), 0.1),
              rot=(0, 0, ang), bevel=0)
    if lod < 2:
        C.rock(a, "moss tuft", (0.35, 0.3, 0.12), moss, loc=(0.38, -0.2, 0.52), seed=611, detail=0, jag=0.2, flat_bottom=True)


def build_stump():
    b = Build("env-greenvale-stump", "Greenvale Oak Stump", max_tris=500, xy_tol=0.6,
              props={"eldoria_ground_embed": 0.1, "eldoria_pivot_note": "ground at the stump centre"})
    obj = lod_loop(b, make_stump, (1, 2), embed=0.05)
    b.col_hull("stump hull", [tuple(v.co) for v in obj.data.vertices], "mesh")
    return b, {"description": "Greenvale oak stump with five root flares and a moss tuft; LOD0/1/2 provided.", "max_triangles": 500,
               "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_stump)",
               "pivot": "ground at the stump centre; bottom embedded 0.05 m", "notes": "Hull collision proxy."}


def make_log(a, lod):
    bark, wood, moss = G("oak_dark"), G("oak"), G("moss")
    sides = (14, 8, 6)[lod]
    R, L = 0.48, 4.0
    ridged(a, "trunk", R, R * 0.82, L, bark, sides, (0, 0, R - 0.02), rot=(0, 90, 0), seed=641)
    C.cylinder(a, "cut face east", R * 0.82 * 0.9, 0.05, wood, loc=(L / 2 + 0.02, 0, R - 0.02), rot=(0, 90, 0), sides=sides, bevel=0)
    C.cylinder(a, "cut face", R * 0.9, 0.05, wood, loc=(-L / 2 - 0.02, 0, R - 0.02), rot=(0, 90, 0), sides=sides, bevel=0)
    if lod < 2:
        C.cylinder(a, "branch stub", 0.13, 0.7, bark, loc=(0.5, 0.45, R + 0.28), rot=(-55, 0, 0), sides=6, radius_top=0.09, bevel=0)
        C.rock(a, "moss", (1.5, 0.45, 0.16), moss, loc=(-0.2, -0.05, R * 1.98), seed=641, detail=0, jag=0.2, flat_bottom=True)
    if lod == 0:
        C.cylinder(a, "branch stub 2", 0.1, 0.5, bark, loc=(-1.1, -0.42, R + 0.1), rot=(60, 0, 0), sides=6, radius_top=0.07, bevel=0)


def build_log():
    b = Build("env-greenvale-log", "Greenvale Fallen Log", max_tris=600, xy_tol=0.6,
              props={"eldoria_ground_embed": 0.05, "eldoria_pivot_note": "ground at the log centre; long axis +X"})
    lod_loop(b, make_log, (1, 2), embed=0.04)
    b.col_box("log", (4.0, 0.95, 0.9), (0, 0, 0.45), "mesh")
    return b, {"description": "Greenvale fallen oak log (14 studs long) with two branch stubs and a moss strip; LOD0/1/2 provided.", "max_triangles": 600,
               "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_log)",
               "pivot": "ground at the log centre, long axis +X", "notes": "Single box collision proxy."}


def make_wall(a, lod):
    st, dk, moss = G("stone"), G("stone_dark"), G("moss")
    rnd = random.Random(907)
    bev = 0.03 if lod == 0 else 0
    T = 0.55
    # course 1: full length, 4 stones; course 2: 3 stones with a gap; course 3: only the left part (broken end)
    layout = [(0.42, [1.2, 1.1, 1.15, 1.03]), (0.38, [1.3, 1.25, 0.9]), (0.34, [1.0, 0.8])]
    z = 0.0
    for c, (h, ws) in enumerate(layout):
        x = 0.0
        if lod == 2 and c > 1:
            continue
        for k, w in enumerate(ws):
            if lod == 2 and k % 2:
                x += w
                continue
            hh = h * rnd.uniform(0.9, 1.1)
            C.box(a, f"stone {c}.{k}", (w - 0.04, T * rnd.uniform(0.9, 1.0), hh), st if (c + k) % 2 == 0 else dk,
                  loc=(x + w / 2, rnd.uniform(-0.03, 0.03), z + hh / 2), rot=(0, 0, rnd.uniform(-2.5, 2.5)), bevel=bev)
            x += w
        z += h
    if lod < 2:
        C.rock(a, "moss cap", (1.4, 0.55, 0.14), moss, loc=(0.8, 0, z + 0.04), seed=671, detail=0, jag=0.2, flat_bottom=True)
        C.rock(a, "fallen stone", (0.6, 0.45, 0.35), dk, loc=(3.4, -0.55, 0.15), seed=673, detail=0, jag=0.25, flat_bottom=True)


def build_wall():
    b = Build("env-greenvale-wall-ruin", "Greenvale Ruined Wall Remnant", max_tris=1200, xy_tol=100.0,
              props={"eldoria_ground_embed": 0.1, "eldoria_pivot_note": "wall start x=0 on the wall line, one 16-stud module along +X"})
    lod_loop(b, make_wall, (1, 2), embed=0.05)
    b.col_box("wall low", (MOD, 0.6, 0.8), (MOD / 2, 0.0, 0.4), "mesh")
    b.col_box("wall high", (2.4, 0.6, 0.72), (1.2, 0.0, 1.16), "mesh")
    return b, {"description": "Greenvale ruined stone wall remnant, one 16-stud module, three courses that break off to the right; LOD0/1/2 provided.", "max_triangles": 1200,
               "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_wall)",
               "pivot": "wall start x=0 on the wall line, ground z=0", "notes": "Two box proxies (low run and the high left part)."}


def make_fence_rail(a, lod):
    tim, oak = G("oak_dark"), G("oak")
    for x in (0.14, 2.38):
        C.box(a, f"post {x}", (0.2, 0.2, 1.1), tim, loc=(x, 0, 0.55), bevel=0.02 if lod == 0 else 0)
    zs = (0.35, 0.72, 1.0) if lod == 0 else (0.4, 0.85)
    if lod == 2:
        zs = (0.65,)
    for z in zs:
        C.box(a, f"rail {z}", (MOD, 0.1, 0.11), oak, loc=(MOD / 2, 0, z), bevel=0)
    if lod < 2:
        C.box(a, "brace", (0.07, 0.07, 1.0), tim, loc=(MOD / 2, -0.09, 0.55), rot=(0, 50, 0), bevel=0)


def build_fence_rail():
    b = Build("env-greenvale-fence-rail", "Greenvale Post-and-Rail Fence", max_tris=500, xy_tol=100.0,
              props={"eldoria_pivot_note": "segment start on the fence line (x = 0), 16 studs along +X; same 2.24 m post spacing as fence-wood"})
    lod_loop(b, make_fence_rail, (1, 2))
    b.col_box("fence line", (MOD, 0.3, 1.1), (MOD / 2, 0.0, 0.55), "mesh")
    return b, {"description": "Greenvale post-and-rail pasture fence, one 16-stud module with a diagonal brace; LOD0/1/2 provided.", "max_triangles": 500,
               "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_fence_rail)",
               "pivot": "segment start x=0 on the fence line, ground z=0", "notes": "Single thin box collision proxy."}


def make_fence_broken(a, lod):
    oak, tim = G("oak"), G("oak_dark")
    rnd = random.Random(1203)
    for x in (0.14, 2.38):
        C.box(a, f"post {x}", (0.22, 0.22, 1.2), tim, loc=(x, 0, 0.6 + (0.02 if x > 1 else 0)), rot=(0, 5 if x > 1 else 0, 0), bevel=0.02 if lod == 0 else 0)
    if lod < 2:
        C.box(a, "rail low", (MOD * 0.55, 0.07, 0.12), tim, loc=(MOD * 0.28, -0.12, 0.32), bevel=0)
        C.box(a, "rail high", (MOD * 0.4, 0.07, 0.12), tim, loc=(MOD * 0.22, -0.12, 0.78), rot=(0, 0, 0), bevel=0)
        C.box(a, "rail hanging", (1.3, 0.07, 0.12), tim, loc=(3.35, -0.12, 0.42), rot=(0, 28, 0), bevel=0)
        n = 14 if lod == 0 else 7
        step = (MOD - 0.3) / n
        for i in range(n):
            if i in (5, 6, 11):
                continue
            x = 0.3 + (i + 0.5) * step
            lean = rnd.uniform(-10, 10) if i > 8 else rnd.uniform(-3, 3)
            h = rnd.choice((0.9, 0.9, 0.7)) if i > 8 else 0.9
            C.box(a, f"picket {i}", (0.14 if lod == 0 else 0.3, 0.04, h), oak, loc=(x, 0, h / 2 + 0.09), rot=(0, lean, 0), bevel=0)
    else:
        C.box(a, "panel", (1.6, 0.05, 0.9), oak, loc=(0.9, 0, 0.55), bevel=0)
    if lod == 0:
        C.box(a, "fallen picket", (0.14, 0.04, 0.8), oak, loc=(1.55, -0.35, 0.14), rot=(0, 85, 25), bevel=0)


def build_fence_broken():
    b = Build("env-greenvale-fence-broken", "Greenvale Broken Fence", max_tris=800, xy_tol=100.0,
              props={"eldoria_pivot_note": "segment start on the fence line (x = 0), 16 studs along +X; same post spacing as fence-wood"})
    lod_loop(b, make_fence_broken, (1, 2))
    b.col_box("fence line", (MOD, 0.3, 1.0), (MOD / 2, 0.0, 0.5), "mesh")
    return b, {"description": "Greenvale damaged picket fence: missing and leaning pickets, a hanging rail and a fallen picket; LOD0/1/2 provided.", "max_triangles": 800,
               "generator": "tools/gen/greenvale_hero.py (greenvale_scatter.build_fence_broken)",
               "pivot": "segment start x=0 on the fence line, ground z=0", "notes": "Single thin box collision proxy (generous, includes gaps)."}


ROCKS["f"] = dict(name="Greenvale Split Boulder", seed=373, bigs={0, 1},
                  parts=[((1.7, 1.6, 1.9), (-0.55, 0, 0.8), 15, 0.18), ((1.5, 1.5, 1.6), (0.75, 0.1, 0.68), -20, 0.18),
                         ((0.6, 0.5, 0.35), (0.1, -1.0, 0.1), 70, 0.18)],
                  desc="boulder split into two halves with a gap, plus a chip")
ROCKS["g"] = dict(name="Greenvale Stepping Stones", seed=389, bigs={0},
                  parts=[((1.1, 1.0, 0.3), (-1.85, -0.3, 0.1), 10, 0.14), ((1.0, 0.9, 0.28), (-0.55, 0.25, 0.08), 60, 0.14), ((1.0, 1.0, 0.3), (0.65, -0.2, 0.09), 100, 0.14),
                         ((0.9, 0.85, 0.26), (1.85, 0.3, 0.07), 150, 0.14)],
                  desc="four flat stepping stones in a gently curving line for stream and garden crossings")


BUILDERS = {
    "env-greenvale-oak-a": make_oak("a"),
    "env-greenvale-oak-b": make_oak("b"),
    "env-greenvale-rock-a": make_rock("a"),
    "env-greenvale-rock-b": make_rock("b"),
    "env-greenvale-rock-c": make_rock("c"),
    "env-greenvale-rock-d": make_rock("d"),
    "env-greenvale-rock-e": make_rock("e"),
    "env-greenvale-rock-f": make_rock("f"),
    "env-greenvale-rock-g": make_rock("g"),
    "env-greenvale-stump": build_stump,
    "env-greenvale-log": build_log,
    "env-greenvale-wall-ruin": build_wall,
    "env-greenvale-fence-rail": build_fence_rail,
    "env-greenvale-fence-broken": build_fence_broken,
    "env-greenvale-bush": build_bush,
    "env-greenvale-fern": build_fern,
    "env-greenvale-fence-wood": build_fence,
}
