"""Shared helpers for the surprise-site pieces (tools/gen/surprises*.py).

Blender-embedded Python only. Builds on tools/gen/common.py (frozen) and gv_lib.Build/finalize.
All geometry is authored in metres, Z up, front = -Y, ground at z = 0, centred on x/y = 0, then scaled
to studs on save (1 stud = 0.28 m) by gv_lib.finalize. One asset id = one single-mesh module.
"""
import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import gv_lib  # noqa: E402
from gv_lib import Build  # noqa: E402
from greenvale_scatter import merge, sit  # noqa: E402

WORLD_OF = {"hum": "greenvale", "elf": "silverwood", "dwa": "ironpeak", "orc": "ashlands"}
REALM_OF = {"hum": "humans", "elf": "elves", "dwa": "dwarves", "orc": "orcs"}


def pm(world, key):
    return C.pmat(world, key)


def sm(name, color, rough=0.8):
    return C.material(f"Surprise | {name}", color, rough)


def bx(a, name, size, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.03):
    return C.box(a, name, size, mat, loc, rot, bevel=min(bevel, 0.3 * min(size)) if bevel > 0.004 else 0.0)


def rk(a, name, size, mat, loc, seed, rot=(0, 0, 0), jag=0.2, detail=0, flat=True):
    return C.rock(a, name, size, mat, loc=loc, rot=rot, seed=seed, detail=detail, jag=jag, flat_bottom=flat)


def wall(a, name, p0, p1, h, thick, mat, rng, step=0.9, broken=0.0, base=0.0, bevel=0.0):
    """Wall of short boxes along p0->p1 (x, y); top height varies by `broken` (0..1)."""
    p0, p1 = Vector((p0[0], p0[1], 0)), Vector((p1[0], p1[1], 0))
    L = (p1 - p0).length
    n = max(1, round(L / step))
    d = (p1 - p0) / n
    yaw = math.degrees(math.atan2(d.y, d.x))
    out = []
    for i in range(n):
        hh = max(0.25, h * (1 - broken * rng.random()))
        c = p0 + d * (i + 0.5)
        out.append(bx(a, f"{name} {i}", (L / n + 0.02, thick, hh), mat, loc=(c.x, c.y, base + hh / 2), rot=(0, 0, yaw), bevel=bevel))
    return out


def ring_pts(n, r, start=0.0):
    return [(r * math.cos(math.radians(start + 360.0 * i / n)), r * math.sin(math.radians(start + 360.0 * i / n))) for i in range(n)]


def plant(a, reach=0.35, bury=0.03, tol=0.03):
    """Anchor parts to the ground before merge (metres): a part whose lowest point is below the ground is lifted to `-bury`
    (so one centre-on-ground rock no longer lifts the whole piece in sit()), and a part that floats within `reach` of the ground
    without touching anything grounded is moved down to `-bury`. Higher parts are left alone (they are decor or elevated by design)."""
    objs = [o for o in a.collection.objects if o.type == "MESH" and o.data.vertices]

    def box(o):
        pts = [o.matrix_world @ v.co for v in o.data.vertices]
        return [min(p[i] for p in pts) for i in range(3)], [max(p[i] for p in pts) for i in range(3)]
    boxes = {o: box(o) for o in objs}
    for o, (lo, hi) in list(boxes.items()):
        if lo[2] < -bury - 0.005:
            o.data.transform(Matrix.Translation((0, 0, -bury - lo[2])))
            boxes[o] = ([lo[0], lo[1], -bury], [hi[0], hi[1], hi[2] - lo[2] - bury])

    def touch(x, y):
        return all(x[0][i] <= y[1][i] + tol and y[0][i] <= x[1][i] + tol for i in range(3))
    grounded = {o for o, b in boxes.items() if b[0][2] <= tol}
    moved = 0
    for _ in range(12):
        changed = False
        for o, b in boxes.items():
            if o in grounded:
                continue
            if any(touch(b, boxes[g]) for g in grounded):
                grounded.add(o)
                changed = True
        if changed:
            continue
        loose = [(b[0][2], o) for o, b in boxes.items() if o not in grounded and b[0][2] <= reach]
        if not loose:
            break
        z, o = min(loose, key=lambda t: t[0])
        lo, hi = boxes[o]
        o.data.transform(Matrix.Translation((0, 0, -(z + bury))))
        boxes[o] = ([lo[0], lo[1], -bury], [hi[0], hi[1], hi[2] - z - bury])
        grounded.add(o)
        moved += 1
    return moved


def lod_none(b, make):
    mk = b.new_parts()
    make(b.a)
    plant(b.a)
    obj = merge(b, b.a, "MOD mesh")
    sit(obj, 0.0)
    b.module("mesh", [obj], (0, 0, 0), (1, 1, 1), "surprise-piece", "single mesh, ground pivot, front -Y")
    return obj


def rune_glow():
    """Dwarf rune cyan (owner direction, flame/magic accent, Neon suffix = emissive mask in Studio)."""
    return C.material("Ironpeak | rune glow", "#5FD4E8", 0.4, 0.0, neon=True)


PASSABLE = {}  # asset id -> {"passable": [(name, size, loc)], "nocol": [text]}; clearance volumes in metres
SNAPS = {}     # asset id -> {"snapPoints": [...], "loot": {...}}; written into the asset spec by surprises_trim


def make_piece(pid, title, desc, realm3, fn, max_tris=3000, col=None, solid=True, pivot_note="ground z=0, centred on x/y, front -Y", lod1=None, snaps=None, loot=None, passable=None, nocol=None, hulls=None):
    """Registers a builder. fn(a, rng, world) draws the piece; col = list of (name, size, loc) collision boxes."""
    def build():
        asset_id = f"env-surprise-{realm3}-{pid}"
        world = WORLD_OF[realm3]
        b = Build(asset_id, title, max_tris=max_tris, xy_tol=100.0,
                  props={"eldoria_world": world, "eldoria_surprise_realm": REALM_OF[realm3],
                         "eldoria_pivot_note": pivot_note})
        b.a.root["eldoria_solid"] = solid
        PASSABLE[asset_id] = {"passable": list(passable or []), "nocol": list(nocol or [])}
        all_snaps = list(snaps or [])
        if not any(sp[0] == "Front" for sp in all_snaps):
            all_snaps.insert(0, ("Front", "front", 0.0, -1.0, 0.0, 0))   # convention: the front faces -Y
        if all_snaps or loot:
            k = 1.0 / 0.28                       # metres -> studs (the spec and the GLB are in studs)
            pts = [{"name": n, "kind": kd, "posStuds": [round(x * k, 2), round(y * k, 2), round(z * k, 2)], "yawDeg": yaw}
                   for (n, kd, x, y, z, yaw) in all_snaps]
            SNAPS[asset_id] = {"snapPoints": pts, "loot": loot}
            b.a.root["eldoria_snap_points"] = json.dumps(pts)
            if loot:
                b.a.root["eldoria_loot_container"] = json.dumps(loot)
        rng = random.Random(asset_id)
        lod_none(b, lambda a: fn(a, rng, world))
        if lod1 is not None:
            la = b.lod_asset(1)
            lod1(la, random.Random(asset_id), world)
            o = merge(b, la, "LOD1")
            o.hide_render = True
            o["eldoria_lod"] = 1
            sit(o, 0.0)
        for name, size, loc in (col or []):
            b.col_box(name, size, loc, "mesh")
        for name, pts in (hulls or []):
            b.col_hull(name, pts, "mesh")
        return b, {"description": desc, "max_triangles": max_tris,
                   "generator": "tools/gen/surprises.py (tools/gen/surprises_%s.py)" % realm3,
                   "pivot": pivot_note,
                   "notes": "Surprise-site piece for docs/maps/SURPRISES-CONCEPT.md; static, anchored; not uploaded."}
    return asset_id_of(realm3, pid), build


def asset_id_of(realm3, pid):
    return f"env-surprise-{realm3}-{pid}"
