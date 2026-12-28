"""Face check for the elf landscape kit: orientation and coplanar overlaps, measured with rays on assets/source/<id>.blend.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/elfland_facecheck.py -- [--only id,id] [--self-test] [--verbose]

Every face owns its vertices (flat colours), so edge connectivity says nothing about orientation; the check is geometric.

1. Orientation: rays start just BEHIND a face (against its normal). Behind a face of a closed solid lies the inside, so no
   ray may get out. If more than MAX_ESCAPE of them reach open air, the back of the face is visible from outside: the face is
   flipped, or the solid has a hole. Roblox culls back faces, so either one is a visible defect.
2. Coplanar overlap: two faces that look the same way, lie in one plane (within COPLANAR studs) and share more than MIN_AREA
   square studs fight for the same pixels (black or flickering patches). Only overlaps visible from outside count. Faces that
   look in opposite directions are the hidden contact of two blocks and are allowed.

Open surfaces (a single sheet without thickness) cannot pass rule 1 and get a visibility rule instead: they must be seen from
the INTENDED side. There are two kinds:
  - sheets named in OPEN: the listed side must be the front side and must see open air. OPEN is empty for the kit: the ponds and falls
    have no water mesh any more (real Terrain water is built in Studio); the self-test registers a private sheet to keep the rule honest.
  - decals: a face lying at most DECAL studs in front of another front face (gold inlay, leaf flecks) must see open air from
    its front side. A decal turned round has nothing close behind it, so it falls back to rule 1 and fails.
Banner cloth, fern leaflets and vine leaves of this kit are thin CLOSED boxes, so the normal rule 1 applies to them.
A face that is completely buried is not reported by either rule: nobody can see it.
--self-test needs a flipped face, a flipped sheet, a flipped decal and a coplanar pair to FAIL and the good versions to pass.
Exit code 1 on any failure. Never writes into the repo.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

REPO = Path(__file__).resolve().parents[2]
EPS = 0.004
FAR = 1000.0
NDIR = 96
MAX_ESCAPE = 0.06
COPLANAR = 0.006
MIN_AREA = 0.01
DECAL = 0.13
OPEN = {}
DIRS = []
for _i in range(NDIR):                                  # Fibonacci sphere
    _z = 1 - 2 * (_i + 0.5) / NDIR
    _a = _i * math.pi * (3 - math.sqrt(5)) + 0.123
    _r = math.sqrt(1 - _z * _z)
    DIRS.append(Vector((math.cos(_a) * _r, math.sin(_a) * _r, _z)))


class Tri:
    __slots__ = ("p", "n", "c", "face", "obj")

    def __init__(self, p, n, face, obj):
        self.p, self.n, self.face, self.obj = p, n, face, obj
        self.c = (p[0] + p[1] + p[2]) / 3


def collect(objects):
    tris = []
    for o in objects:
        if o.type != "MESH" or o.hide_render:
            continue
        me, m = o.data, o.matrix_world
        me.calc_loop_triangles()
        vs = [m @ v.co for v in me.vertices]
        for t in me.loop_triangles:
            p = [vs[i] for i in t.vertices]
            n = (p[1] - p[0]).cross(p[2] - p[0])
            if n.length > 1e-7:
                tris.append(Tri(p, n.normalized(), (o.name, t.polygon_index), o.name.split(".")[0]))
    return tris


def area(poly):
    s = Vector()
    for i in range(1, len(poly) - 1):
        s += (poly[i] - poly[0]).cross(poly[i + 1] - poly[0])
    return s.length / 2


def clip(a, b):
    """Part of triangle a that lies inside the prism of triangle b (both in one plane)."""
    poly = list(a.p)
    for i in range(3):
        q0, q1 = b.p[i], b.p[(i + 1) % 3]
        side = b.n.cross(q1 - q0).normalized()
        out = []
        for k in range(len(poly)):
            u, v = poly[k], poly[(k + 1) % len(poly)]
            du, dv = (u - q0).dot(side), (v - q0).dot(side)
            if du >= 0:
                out.append(u)
            if (du > 0 > dv) or (du < 0 < dv):
                out.append(u + (v - u) * (du / (du - dv)))
        poly = out
        if len(poly) < 3:
            return []
    return poly


def escape(tree, p):
    return sum(tree.ray_cast(p, d, FAR)[0] is None for d in DIRS) / NDIR


def check(objects):
    """Returns (messages, number of triangles, number of open sheets and decals)."""
    tris = collect(objects)
    tree = BVHTree.FromPolygons([q for t in tris for q in t.p], [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(tris))])
    msgs, seen, nopen = [], set(), 0
    for i, t in enumerate(tris):
        if t.face in seen:
            continue
        where = f"{t.face[0]} face {t.face[1]} at ({t.c.x:.2f}, {t.c.y:.2f}, {t.c.z:.2f}) normal ({t.n.x:.2f}, {t.n.y:.2f}, {t.n.z:.2f})"
        worst = 0.0
        for w in ((1, 1, 1), (4, 1, 1), (1, 4, 1), (1, 1, 4)):
            q = (t.p[0] * w[0] + t.p[1] * w[1] + t.p[2] * w[2]) / sum(w)
            worst = max(worst, escape(tree, q - t.n * EPS))
        if worst <= MAX_ESCAPE:
            continue
        seen.add(t.face)
        front = escape(tree, t.c + t.n * EPS)
        want = OPEN.get(t.obj)
        back = tree.ray_cast(t.c - t.n * EPS, -t.n, DECAL)
        if want is not None and abs(t.n.dot(want)) > 0.99:
            nopen += 1
            if t.n.dot(want) < 0 or front < 0.1:
                msgs.append(f"open sheet not visible from its intended side: {where}")
        elif back[0] is not None and tris[back[2]].n.dot(t.n) > 0.9 and front >= 0.1:
            nopen += 1
        else:
            msgs.append(f"back side visible from outside ({worst:.0%} of the rays escape): {where}")
    # coplanar pairs: bucket by rounded normal and plane distance, look into the neighbouring buckets
    buckets = {}
    key = lambda n, d: (round(n.x * 40), round(n.y * 40), round(n.z * 40), math.floor(d / 0.25))
    for i, t in enumerate(tris):
        buckets.setdefault(key(t.n, t.n.dot(t.c)), []).append(i)
    pairs = {}
    for k, idx in buckets.items():
        near = [j for a in (-1, 0, 1) for b in (-1, 0, 1) for c in (-1, 0, 1) for d in (-1, 0, 1) for j in buckets.get((k[0] + a, k[1] + b, k[2] + c, k[3] + d), ())]
        for i in idx:
            a = tris[i]
            for j in near:
                b = tris[j]
                if j <= i or a.face == b.face or a.n.dot(b.n) < 0.9998:
                    continue
                if (a.c - b.c).length > max((q - a.c).length for q in a.p) + max((q - b.c).length for q in b.p):
                    continue
                poly = clip(a, b)
                if not poly or area(poly) < MIN_AREA or max(abs((q - b.p[0]).dot(b.n)) for q in poly) > COPLANAR:
                    continue
                c = sum(poly, Vector()) / len(poly)
                if escape(tree, c + a.n * (EPS + COPLANAR)) < 0.02:
                    continue
                pk = (a.face, b.face)
                old = pairs.get(pk, (0.0, c, a.n))
                pairs[pk] = (old[0] + area(poly), c, a.n)
    for (fa, fb), (ar, c, n) in pairs.items():
        msgs.append(f"coplanar overlap of {ar:.2f} square studs: {fa[0]} face {fa[1]} and {fb[0]} face {fb[1]} at ({c.x:.2f}, {c.y:.2f}, {c.z:.2f}) normal ({n.x:.2f}, {n.y:.2f}, {n.z:.2f})")
    return msgs, len(tris), nopen


# ------------------------------------------------------------------ self test
CUBE = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]


def _cube(x, y, z, s, flip=()):
    v = [(x, y, z), (x + s, y, z), (x + s, y + s, z), (x, y + s, z)]
    v += [(a, b, c + s) for a, b, c in v]
    return [[v[i] for i in (f[::-1] if k in flip else f)] for k, f in enumerate(CUBE)]


def _sheet(x, y, z, s, down=False):
    q = [(x, y, z), (x + s, y, z), (x + s, y + s, z), (x, y + s, z)]
    return [q[::-1] if down else q]


def _scene(parts):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for name, faces in parts:
        me = bpy.data.meshes.new(name)
        me.from_pydata([p for f in faces for p in f], [], [tuple(range(4 * i, 4 * i + 4)) for i in range(len(faces))])
        bpy.context.scene.collection.objects.link(bpy.data.objects.new(name, me))
    bpy.context.view_layer.update()
    return bpy.context.scene.objects


def self_test():
    pool = "selftest-sheet"
    OPEN[pool + "_Water"] = Vector((0, 0, 1))
    cases = [("closed cube", [("a", _cube(0, 0, 0, 2))], None),
             ("two blocks side by side", [("a", _cube(0, 0, 0, 2) + _cube(2, 0, 0, 2))], None),
             ("one flipped face", [("a", _cube(0, 0, 0, 2, flip=(3,)))], "back side"),
             ("whole cube inside out", [("a", _cube(0, 0, 0, 2, flip=range(6)))], "back side"),
             ("missing face", [("a", _cube(0, 0, 0, 2)[:5])], "back side"),
             ("coplanar pair", [("a", _cube(0, 0, 0, 2) + _cube(1, 1, 0.5, 1.5))], "coplanar"),
             ("coplanar pair 0.004 apart in two objects", [("a", _cube(0, 0, 0, 2)), ("b", _sheet(0.5, 0.5, 2.004, 1))], "coplanar"),
             ("decal", [("a", _cube(0, 0, 0, 2) + _sheet(0.5, 0.5, 2.03, 1))], None),
             ("decal turned round", [("a", _cube(0, 0, 0, 2) + _sheet(0.5, 0.5, 2.03, 1, True))], "back side"),
             ("water sheet facing up", [(pool + "_Water", _sheet(0, 0, 1, 2))], None),
             ("water sheet facing down", [(pool + "_Water", _sheet(0, 0, 1, 2, True))], "intended side"),
             ("undeclared open sheet", [("a", _sheet(0, 0, 1, 2))], "back side")]
    bad = 0
    for name, parts, expect in cases:
        msgs = check(_scene(parts))[0]
        good = not msgs if expect is None else any(expect in m for m in msgs)
        print(f"self-test {name}: {'FAIL' if msgs else 'OK'} ({'as expected' if good else 'WRONG'}) {msgs[:1]}")
        bad += not good
    OPEN.pop(pool + "_Water", None)
    if bad:
        print("SELF-TEST FAILED: the face check did not behave as expected")
        raise SystemExit(1)
    print("SELF-TEST OK")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--self-test" in argv:
        self_test()
        return
    ids = sorted(p.stem for p in (REPO / "assets" / "specs").glob("env-elfland-*.json"))
    if "--only" in argv:
        ids = [i if i.startswith("env-elfland-") else "env-elfland-" + i for i in argv[argv.index("--only") + 1].split(",")]
    failed = 0
    for aid in ids:
        bpy.ops.wm.open_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"))
        msgs, n, nopen = check(bpy.context.scene.objects)
        print(f"{'FAIL' if msgs else 'OK  '} {aid}: {n} triangles, {nopen} open sheets/decals, {len(msgs)} findings")
        for m in msgs if "--verbose" in argv else msgs[:6]:
            print("     ", m)
        failed += bool(msgs)
    print(f"face check: {len(ids)} assets checked, {failed} failed")
    if failed or not ids:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
