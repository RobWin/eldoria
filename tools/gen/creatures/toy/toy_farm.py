"""Helpers shared by the toy pig, sheep and goat (own module; toy_common.py stays untouched).

Rest pose in Roblox studs like toy_common: X right, Y up, Z back, front = -Z. Nothing runs on import.
"""
import json
import math
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_common as tc  # noqa: E402

wc, cr, cc, V = tc.wc, tc.cr, tc.cc, tc.V


def quad_joints(root, neck, tail1, tail2, shoulder, hip, carpus, stifle):
    """JOINTS in CreaturePose.QuadJoints order from the right-side design points (same as toy/deer.py)."""
    out = [("Root", "HumanoidRootPart", "Torso", root), ("Neck", "Torso", "Head", neck),
           ("Tail1", "Torso", "Tail1", tail1), ("Tail2", "Tail1", "Tail2", tail2)]
    for name, parent, child, pos in (("Shoulder", "Torso", "UpperLeg_F", shoulder), ("Hip", "Torso", "UpperLeg_B", hip),
                                     ("Knee", "UpperLeg_F", "LowerLeg_F", carpus),
                                     ("Knee", "UpperLeg_B", "LowerLeg_B", stifle)):
        for lr, s in (("L", -1), ("R", 1)):
            out.append((f"{name}_{child[-1]}{lr}", parent if parent == "Torso" else parent + lr, child + lr,
                        tuple(V(s, pos))))
    order = {n: i for i, n in enumerate(wc.QUAD_JOINTS)}
    return sorted(out, key=lambda j: order[j[0]])


def check_pivots(species, joints):
    """The clips only fit when every joint equals the current spec of the species (creatures-<species>-v1.json)."""
    spec = json.loads((wc.REPO / f"assets/specs/creatures-{species}-v1.json").read_text(encoding="utf-8"))
    pre = species.capitalize() + "_"
    old = [(j["name"], j["parentPart"].removeprefix(pre), j["childPart"].removeprefix(pre), tuple(j["positionStuds"]))
           for j in spec["joints"]]
    worst = max(abs(a - b) for o, n in zip(old, joints) for a, b in zip(o[3], n[3]))
    if [o[:3] for o in old] != [n[:3] for n in joints] or worst > 1e-6:
        raise SystemExit(f"joints differ from creatures-{species}-v1.json (largest deviation {worst})")
    print(f"PIVOTS equal to creatures-{species}-v1.json, largest deviation {worst}")


def check_root_box(species, root_box, hip_height):
    spec = json.loads((wc.REPO / f"assets/specs/creatures-{species}-v1.json").read_text(encoding="utf-8"))
    old = spec["rootBox"]
    if (old["sizeStuds"] != root_box["sizeStuds"] or old["centreStuds"] != root_box["centreStuds"]
            or old["hipHeightStuds"] != hip_height):
        raise SystemExit(f"rootBox differs from creatures-{species}-v1.json")
    print(f"ROOTBOX equal to creatures-{species}-v1.json")


def oval(z, cx, cy, rx, ry, n=8, turn=0.0):
    """Closed ring in the plane z (x/y radii), for snouts and horns."""
    return [Vector((cx + rx * math.cos(turn + 2 * math.pi * i / n), cy + ry * math.sin(turn + 2 * math.pi * i / n), z))
            for i in range(n)]


def interp_ring(keys, y):
    """box_ring at height y from sorted-descending keys (y, x0, x1, z0, z1[, cut]), linear in between."""
    for a, b in zip(keys, keys[1:]):
        if b[0] <= y <= a[0]:
            t = 0.0 if a[0] == b[0] else (a[0] - y) / (a[0] - b[0])
            vals = [a[i] + (b[i] - a[i]) * t for i in range(1, 5)]
            cut = (a[5] if len(a) > 5 else .3) * (1 - t) + (b[5] if len(b) > 5 else .3) * t
            return tc.box_ring(y, *vals, cut)
    raise ValueError(f"height {y} outside the leg keys")


def inset(ring, d):
    """Shrink a box_ring towards its centre by d studs (the buried end of an overlapping leg part)."""
    c = sum(ring, Vector((0, 0, 0))) / len(ring)
    return [Vector((p.x + math.copysign(d, c.x - p.x) if abs(c.x - p.x) > 1e-6 else p.x, p.y,
                    p.z + math.copysign(d, c.z - p.z) if abs(c.z - p.z) > 1e-6 else p.z)) for p in ring]


def leg(g, keys, ys, side, tone, ins=None):
    """Leg part from the rings at heights ys (descending). tone(y_mid, i) -> material; i = box_ring side index.

    ins: optional inset per ring, so that the end buried in the neighbouring part has no coplanar faces.
    """
    rings = [interp_ring(keys, y) for y in ys]
    if ins:
        rings = [inset(r, d) if d else r for r, d in zip(rings, ins)]
    tc.loft(g, rings, lambda p, i, t: tone((ys[p] + ys[p + 1]) / 2, i), side, cap0=0.02, cap1=0.0)


def eye(g, c, n, rx, ry, black, white, s, dome=0.03):
    """Black oval eye with a small white highlight; c/n for the right side, s mirrors."""
    u, v, nn = tc.basis(n)
    oval8 = [(rx * math.cos(a), ry * math.sin(a)) for a in (2 * math.pi * k / 8 for k in range(8))]
    tc.plate(g, c, n, oval8, black, 0.06, dome, s)
    dot = [(-.18 * rx, -.3 * ry), (.18 * rx, -.3 * ry), (.3 * rx, 0), (.18 * rx, .3 * ry), (-.18 * rx, .3 * ry), (-.3 * rx, 0)]
    tc.plate(g, Vector(c) + nn * (dome + 0.012) + u * rx * .3 + v * ry * .35, n, dot, white, 0.03, 0.004, s)


# --------------------------------------------------------------------------- faceted lumps (wool, tufts)
_T = (1 + 5 ** 0.5) / 2
_ICO = [(-1, _T, 0), (1, _T, 0), (-1, -_T, 0), (1, -_T, 0), (0, -1, _T), (0, 1, _T), (0, -1, -_T), (0, 1, -_T),
        (_T, 0, -1), (_T, 0, 1), (-_T, 0, -1), (-_T, 0, 1)]
_ICO_F = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6],
          [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10],
          [8, 6, 7], [9, 8, 1]]


def lump(g, c, r, mat, side=1, squash=(1.0, 1.0, 1.0), turn=0.0, mats=None):
    """Closed 20 facet lump (icosahedron) of circumradius r at c (right side point; side -1 mirrors).

    squash scales x/y/z, turn rotates about the up axis. mats: optional material per facet (20 entries).
    """
    co, si = math.cos(turn), math.sin(turn)
    verts = []
    for x, y, z in _ICO:
        n = Vector((x, y, z)).normalized()
        n = Vector((n.x * co + n.z * si, n.y, -n.x * si + n.z * co))
        verts.append(V(side, Vector(c) + Vector((n.x * r * squash[0], n.y * r * squash[1], n.z * r * squash[2]))))
    if mats:
        tc._add(g, verts, [list(f) for f in _ICO_F], list(mats))
    else:
        g.add(verts, [list(f) for f in _ICO_F], mat)
