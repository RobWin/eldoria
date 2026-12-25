"""Shared fur for the race heroes: a closed, uneven base shell plus many overlapping tapered locks in layers.

Used by hero_orc_outfits.py, hero_dwarf_kit.py and heroes.py. A lock is one closed island of 6 triangles (buried root point, a
three-point ring with a raised ridge, a tip), never an open card: the mesh QA rejects open edges and Roblox culls back faces.
Locks follow gravity along the surface, lean and bunch in clumps, and carry two of three shades by face band (root band darker
than the tip band), so the per-material colour bake of export_hero.py keeps the depth. Every pelt has its own seeded generator.
"""
import math
import random
import zlib

from mathutils import Vector

import chars_common as cc
import variant_common as vc

MID, UNDER, TIP = "OrcV_Fur_Grey", "OrcV_Fur_Under", "OrcV_Fur_Tip"  # base materials every fur garment is built with
MATS = (MID, UNDER, TIP)
LOCK_TRIS = 6
MIN_THICK = 0.0135  # studs, 3 * volume / area of a lock; the module QA rejects islands below 0.012
MIN_STEP = 18  # smallest accepted difference of summed sRGB channels between two shades of one pelt


# --------------------------------------------------------------------------- shades
def _under(rgb):
    return tuple(round(c * 0.60) for c in rgb)


def _tip(rgb):
    return tuple(round(c + (min(255, c * 1.5) - c) * 0.42) for c in rgb)


def register_shades():
    """Two extra shades for every fur colour of the palette: <material>_Under and <material>_Tip. Call after the race palette is set."""
    for name in [n for n in cc.PALETTE if "_Fur" in n and not n.endswith(("_Under", "_Tip"))]:
        rgb, metal, rough = cc.PALETTE[name]
        cc.PALETTE[f"{name}_Under"], cc.PALETTE[f"{name}_Tip"] = (_under(rgb), metal, rough), (_tip(rgb), metal, rough)
    cc.PALETTE[UNDER], cc.PALETTE[TIP] = cc.PALETTE[f"{MID}_Under"], cc.PALETTE[f"{MID}_Tip"]


def with_shades(recolor):
    """The recolour map plus the under and tip shade of the pelt colour it picks for MID (none picked: the MID shades themselves)."""
    to = recolor.get(MID)
    return {**recolor, UNDER: f"{to}_Under", TIP: f"{to}_Tip"} if to else dict(recolor)


def shade_errors(presets):
    """Every preset must show three clearly different shades, dark to light: under, mid, tip."""
    errors = []
    for p in presets:
        rgb = [cc.PALETTE[p["recolor"].get(m, m)][0] for m in (UNDER, MID, TIP)]
        for a, b in zip(rgb, rgb[1:]):
            if sum(b) - sum(a) < MIN_STEP:
                errors.append(f"{p['id']}: fur shades {rgb} are not distinct")
    return errors


# --------------------------------------------------------------------------- where locks are rooted
def generator(name, side=None):
    return random.Random(zlib.crc32(f"{name}|{side or ''}".encode()))


def uneven(name, amount, shape=None):
    """shape() for ShellCtx.wrap: bumps over a coarse lattice, so the base is never a smooth drum. amount in studs, outward only."""
    ph = [generator(name).uniform(0, 2 * math.pi) for _ in range(3)]

    def fn(y, a, r):
        t = math.radians(a)
        w = math.sin(5 * t + 7 * y + ph[0]) + math.sin(9 * t - 11 * y + ph[1]) + math.sin(3 * t + 17 * y + ph[2])
        return (shape(y, a, r) if shape else r) + amount * (0.5 + w / 6)
    return fn


def two_tone(c, first, y):
    """Dark under-fur only below height y: higher up the base takes the middle shade, so a gap between locks does not read as a hole."""
    for k in range(first, len(c.geo.faces)):
        f = c.geo.faces[k]
        if c.geo.mats[k] == UNDER and sum(c.geo.verts[i].y for i in f) / len(f) > y:
            c.geo.mats[k] = MID


def ring(y, a0=0.0, a1=360.0):
    """Lock row at height y between two azimuths: f(u, v) -> ray; v is the jitter across the row in studs."""
    def ray(u, v):
        a = math.radians(a0 + (a1 - a0) * u)
        d = Vector((math.sin(a), 0.0, -math.cos(a)))
        return Vector((0, y + v, 0)) + d * 3.0, -d
    return ray


def dome(elev, a0=0.0, a1=360.0, centre=(0.0, 0.25, 0.0)):
    """Lock row on a rounded top, elev degrees above the horizon as seen from centre."""
    def ray(u, v):
        a, e = math.radians(a0 + (a1 - a0) * u), math.radians(elev + 60 * v)
        d = Vector((math.sin(a) * math.cos(e), math.sin(e), -math.cos(a) * math.cos(e)))
        return Vector(centre) + d * 3.0, -d
    return ray


# --------------------------------------------------------------------------- locks
def settle(tree, q, off):
    """q moved to off studs above the nearest surface, so a lock lies on the pelt; below the hem it hangs free."""
    loc, nrm, _i, _d = tree.find_nearest(q)
    if loc is None or loc.y - q.y > 0.03:
        return q
    if (q - loc).dot(nrm) < 0 or (q - loc).length > off:
        return loc + nrm * off
    return q


def lock(geo, tree, p, n, flow, length, width, lift, lean, skew, mats, floor=None):
    """One lock lying along flow: buried root point, widest just below the root, long drooping tip. mats = (root band, tip band)."""
    side = n.cross(flow).normalized()
    t = max(width * 0.30, 0.042)
    d = (flow + side * lean * 0.4 + n * lift).normalized()
    m = settle(tree, p + d * (length * 0.24), t * 0.9)
    tip = settle(tree, m + (flow * 0.7 + Vector((0, -0.3, 0)) + side * lean + n * lift).normalized() * (length * 0.76), 0.03 + lift * length)
    if floor is not None and tip.y < floor < m.y:
        tip = m + (tip - m) * ((m.y - floor) / (m.y - tip.y))
    w = width / 2
    faces = [(0, 2, 1), (0, 3, 2), (0, 1, 3), (4, 1, 2), (4, 2, 3), (4, 3, 1)]
    for _ in range(6):  # a lock bent flat over an edge gets a higher ridge until it is no sliver
        verts = [p - n * 0.05 - flow * 0.03, m - side * w - n * t * 0.5, m + n * t * 0.6 + side * skew * w, m + side * w - n * t * 0.5, tip]
        area = sum((verts[j] - verts[i]).cross(verts[k] - verts[i]).length / 2 for i, j, k in faces)
        if 3 * abs(vc.signed_volume(verts, faces)) >= MIN_THICK * area:
            break
        t *= 1.25
    geo.add(verts, faces, [mats[0]] * 3 + [mats[1]] * 3)


def pelt(c, name, rows, tris, shades=True, floor=None):
    """Fill the garment up to `tris` triangles with locks. rows: (ray function, weight, length, width, lift), lowest row first; the
    weight shares out the locks. shades False: one material only (garments that have no free material slot).
    floor: no tip hangs below this height (part-local studs); the cut lengths vary so that the hem stays ragged."""
    rng, surf = generator(name, c.side), vc.Surface(c.geo)
    count = (tris - c.geo.tris()) // LOCK_TRIS
    total, acc, given = sum(r[1] for r in rows), 0.0, 0
    for k, (ray, weight, length, width, lift) in enumerate(rows):
        acc += weight
        n = round(count * acc / total) - given
        given += n
        i = 0
        while i < n:
            size = min(rng.choice((2, 3, 3, 4)), n - i)  # one clump: common length, lean and colour, tips drawn together
            c_len, c_lean, c_v = rng.uniform(0.78, 1.25), rng.uniform(-0.28, 0.28), rng.uniform(-0.05, 0.05)
            pick = rng.random()
            for j in range(size):
                off = j - (size - 1) / 2
                u = min(max((i + j + 0.5 + rng.uniform(-0.25, 0.25) + 0.5 * (k % 2)) / n, 0.012), 0.988)
                h = None
                for v in (c_v + rng.uniform(-0.03, 0.03), 0.0, -0.03, -0.06):  # an uneven rim can lie on either side of the row,
                    for e in (1.0, 0.94, 0.88):  # and so can the side edge of an open garment
                        h = h or surf.ray(*ray(0.5 + (u - 0.5) * e, v))
                if not h:
                    raise SystemExit(f"{name}: lock row {k} misses the base shell at {u:.2f}")
                p, nrm = h
                out = -ray(u, 0.0)[1]
                if nrm.dot(out) < 0.05:  # rim or underside: treat as the outer wall
                    nrm = Vector((out.x, 0, out.z)).normalized()
                g = (Vector((0, -1, 0)) + Vector((out.x, 0, out.z)) * 0.35).normalized()
                flow = (g - nrm * g.dot(nrm)).normalized()
                q = 0.7 * pick + 0.3 * rng.random()
                bands = (UNDER, UNDER) if q < 0.20 else (UNDER, MID) if q < 0.42 else (MID, MID) if q < 0.62 else (MID, TIP)
                lock(c.geo, surf.tree, p, nrm, flow, length * c_len * rng.uniform(0.80, 1.18), width * rng.uniform(0.78, 1.22),
                     lift * rng.uniform(0.5, 1.5), c_lean + 0.16 * off + rng.uniform(-0.10, 0.10), rng.uniform(-0.28, 0.28),
                     bands if shades else (MID, MID), None if floor is None else floor + 0.12 * pick * rng.random())
            i += size
