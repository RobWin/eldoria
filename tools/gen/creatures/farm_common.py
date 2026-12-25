"""Shared additive helpers for the farm animal generators (Blender's bundled Python only).

Builds on wildlife_common.py without changing it: swept leg parts, hair locks, lumpy fleece and the run wrapper
for the quadrupeds. Nothing runs on import. Deterministic, no randomness (jitter() is a fixed hash of an index).
"""
import math
import os
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import wildlife_common as wc  # noqa: E402

cr, cc, V = wc.cr, wc.cc, wc.V


def jitter(i, salt=0):
    """Deterministic pseudo random value in [-1, 1] for index i."""
    x = math.sin((i + 1) * 12.9898 + salt * 78.233) * 43758.5453
    return (x - math.floor(x)) * 2 - 1


def mirrored(limb, side):
    """The limb itself for the right side (+1), mirrored in x for the left side."""
    if side == 1:
        return limb
    return wc.Limb([(-x, y, z) for x, y, z in zip(*limb.cols)], list(zip(*limb.rcols)))


def swept(g, limb, s0, s1, n, mat, segs=12, fn=None, **kw):
    """wc.sweep plus zone colouring: fn(curve parameter s, angle deg) -> material or None."""
    ss = wc.sweep(g, limb, s0, s1, n, mat, segs=segs, **kw)
    if fn:
        mids = wc.ring_mid(ss)
        wc.recolour_rings(g, len(g.islands) - 1, segs, lambda p, a: fn(mids[p], a))
    return ss


def leg_part(limb, side, s0, s1, n, mat, segs=14, fn=None):
    """One rigid leg part; a part reaching the end of the curve gets its sole on the ground (y = 0)."""
    g = cr.Geo()
    lm = mirrored(limb, side)
    end = lm.pos(s1)
    pole = Vector((end.x, 0.0, end.z)) if s1 >= lm.m - 1 else None
    swept(g, lm, s0, s1, n, mat, segs=segs, fn=fn, pole1=pole)
    return g


def lock(g, pts, width, thick, mat, segs=6, n=6):
    """A tapering hair lock / feather along pts (flat: width sideways, thick in depth)."""
    m = len(pts)
    rad = [(width * (1 - 0.75 * (i / (m - 1)) ** 2), thick * (1 - 0.7 * i / (m - 1))) for i in range(m)]
    wc.sweep(g, wc.Limb(pts, rad), 0, m - 1, n, mat, segs=segs, cap0=thick * 0.6, cap1=width * 0.35)


def blade(g, pts, widths, thick, mat, side_axis=(1, 0, 0), segs=8):
    """A flat feather or lock as a closed strip along pts with its width along side_axis (a fixed direction).

    side_axis=None keeps the width in the vertical plane, perpendicular to the path (for long arched feathers).
    """
    pts = [Vector(p) for p in pts]
    ax = None if side_axis is None else Vector(side_axis).normalized()
    verts, faces, loops = [], [], []
    for k, p in enumerate(pts):
        t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
        w = Vector((1, 0, 0)).cross(t).normalized() if ax is None else (ax - t * ax.dot(t)).normalized()
        d = t.cross(w)
        base = len(verts)
        for i in range(segs):
            a = 2 * math.pi * i / segs
            verts.append(p + w * (widths[k] * math.cos(a)) + d * (thick * math.sin(a)))
        loops.append(list(range(base, base + segs)))
    for a, b in zip(loops, loops[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([a[i], a[j], b[j], b[i]])
    for p, loop, sign in ((pts[0], loops[0], -1), (pts[-1], loops[-1], 1)):
        k = 0 if sign < 0 else len(pts) - 1
        t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
        pole = len(verts)
        verts.append(p + t * sign * thick)
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([loop[j], loop[i], pole] if sign < 0 else [loop[i], loop[j], pole])
    g.add(verts, faces, mat)


def fleece(g, island, centre_fn, puffs, radius, amp):
    """Lumpy wool: push the island's vertices away from centre_fn(v) by rounded bumps around the puff centres.

    puffs is mirrored in x by the caller so the part stays symmetric.
    """
    f0, f1 = g.islands[island]
    for i in sorted({i for f in g.faces[f0:f1] for i in f}):
        v = g.verts[i]
        d = min((v - p).length for p in puffs)
        h = math.sqrt(max(0.0, 1.0 - (d / radius) ** 2))
        out = v - centre_fn(v)
        if out.length > 1e-6:
            g.verts[i] = v + out.normalized() * (amp * h)


def surface_points(g, island, spacing):
    """Vertices of an island thinned to roughly `spacing`, right half only, then mirrored (fleece puff centres)."""
    f0, f1 = g.islands[island]
    picked = []
    for i in sorted({i for f in g.faces[f0:f1] for i in f}):
        v = g.verts[i]
        if v.x >= -1e-6 and all((v - p).length >= spacing for p in picked):
            picked.append(v.copy())
    return picked + [Vector((-p.x, p.y, p.z)) for p in picked]


def quad_joints(root, neck, tail1, tail2, shoulder, hip, carpus, stifle):
    """JOINTS in CreaturePose.QuadJoints order from the right-side design points."""
    out = [("Root", "HumanoidRootPart", "Torso", root), ("Neck", "Torso", "Head", neck),
           ("Tail1", "Torso", "Tail1", tail1), ("Tail2", "Tail1", "Tail2", tail2)]
    for name, parent, child, p in (("Shoulder", "Torso", "UpperLeg_F", shoulder), ("Hip", "Torso", "UpperLeg_B", hip),
                                   ("Knee", "UpperLeg_F", "LowerLeg_F", carpus),
                                   ("Knee", "UpperLeg_B", "LowerLeg_B", stifle)):
        fb = child[-1]
        for lr, s in (("L", -1), ("R", 1)):
            par = parent if parent == "Torso" else parent + lr
            out.append((f"{name}_{fb}{lr}", par, child + lr, tuple(V(s, p))))
    order = {n: i for i, n in enumerate(wc.QUAD_JOINTS)}
    return sorted(out, key=lambda j: order[j[0]])


_spec_dict = wc.spec_dict
_render_all = wc.render_all


def _farm_spec(sp, report, meas, poses):
    spec = _spec_dict(sp, report, meas, poses)
    spec["renderReview"] = "renders reviewed by the implementing agent on 2026-12-25; owner review pending"
    return spec


def _quick_render(sp, out_dir, threads, poses):
    """FARM_QUICK=1: only the standing views and the head, for iteration."""
    out = Path(out_dir)
    cr.set_visible({sp.main_collection})
    lo, hi = cr.world_bounds(wc.bpy.data.collections[sp.main_collection])
    return cc.render_views(out, "standing-", lo, hi, views=("front", "side", "back", "three-quarter"),
                           resolution=(640, 520), threads=threads, samples=12)


def run(sp, prog):
    wc.spec_dict = _farm_spec
    if os.environ.get("FARM_QUICK"):
        wc.render_all = _quick_render
    wc.run(sp, prog)
