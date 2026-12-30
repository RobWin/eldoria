"""Shared helpers for the farm birds in the faceted toy style (hen.py, rooster.py, goose.py), Blender's bundled Python only.

The toy helpers of toy_common are quadruped-only at the pipeline level (wildlife_common.run), so the birds run through
bird_common.run with the flat-shaded mesh builder swapped in. This module adds that wrapper, a joint check against the
current v1 spec of the species (bird_common never compares joints), and a few bird-only mesh helpers.
Everything is authored in Roblox studs, rest pose (X right, Y up, Z back, front = -Z). Nothing runs on import.
"""
import json
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))
import toy_common as tc  # noqa: E402
import bird_common as bc  # noqa: E402

wc, cr, cc, V = tc.wc, tc.cr, tc.cc, tc.V


# --------------------------------------------------------------------------- pipeline
def run(species, prog):
    """bird_common.run with flat-shaded meshes; this Blender process only. Use --out/--spec scratch paths for drafts."""
    cr.make_mesh = tc.flat_mesh
    try:
        bc.run(species, prog)
    finally:
        cr.make_mesh = tc._smooth_mesh


def check_pivots(spec_name, species):
    """Joint names, parents, children, order, positions and rootBox must equal assets/specs/creatures-<n>-v1.json."""
    spec = json.loads((wc.REPO / f"assets/specs/creatures-{spec_name}-v1.json").read_text(encoding="utf-8"))
    pre = species.name + "_"
    old = [(j["name"], j["parentPart"].removeprefix(pre), j["childPart"].removeprefix(pre), tuple(j["positionStuds"]))
           for j in spec["joints"]]
    new = list(species.joints)
    worst = max(abs(a - b) for o, n in zip(old, new) for a, b in zip(o[3], n[3]))
    if [o[:3] for o in old] != [n[:3] for n in new] or worst > 1e-6:
        raise SystemExit(f"joints differ from creatures-{spec_name}-v1.json (largest deviation {worst})")
    box = spec["rootBox"]
    same = all(abs(a - b) < 1e-9 for k in ("sizeStuds", "centreStuds") for a, b in zip(box[k], species.root_box[k]))
    if not same or abs(box["hipHeightStuds"] - species.hip_height) > 1e-9:
        raise SystemExit(f"rootBox differs from creatures-{spec_name}-v1.json")
    print(f"PIVOTS and rootBox equal to creatures-{spec_name}-v1.json, largest deviation {worst}")


# --------------------------------------------------------------------------- helpers
def scale_geo(g, k):
    g.verts = [v * k for v in g.verts]
    return g


def hexring(y, cx, cz, hw, hd, cut=0.3):
    """Horizontal bevelled rectangle (eight points, right-hand sense does not matter, normals are recalculated)."""
    cw, cd = hw * cut, hd * cut
    pts = [(-hw + cw, -hd), (hw - cw, -hd), (hw, -hd + cd), (hw, hd - cd), (hw - cw, hd), (-hw + cw, hd), (-hw, hd - cd),
           (-hw, -hd + cd)]
    return [Vector((cx + x, y, cz + z)) for x, z in pts]


def column(g, stations, mat, side=1, cap0=0.0, cap1=0.0, cut=0.3, colour=None):
    """Closed faceted column: stations (y, cx, cz, hw, hd) from top to bottom or the reverse."""
    tc.loft(g, [hexring(*s, cut=cut) for s in stations], colour or (lambda p, i, t: mat), side, cap0, cap1)


def toe(g, base, tip, hw, h, mat, side=1):
    """Flat-soled toe from base to tip on the ground (y = 0): six-sided cross-section, blunt tip."""
    base, tip = Vector(base), Vector(tip)
    base.y = tip.y = 0.0
    d = (tip - base).normalized()
    u = Vector((0, 1, 0)).cross(d).normalized()
    rings = []
    for t, kw, kh in ((0.0, 1.0, 1.0), (0.55, 0.85, 0.85), (1.0, 0.45, 0.55)):
        c = base + (tip - base) * t
        w, hh = hw * kw, h * kh
        pts = [(-w, 0), (w, 0), (w, hh * 0.55), (w * 0.55, hh), (-w * 0.55, hh), (-w, hh * 0.55)]
        rings.append([c + u * a + Vector((0, b, 0)) for a, b in pts])
    tc.loft(g, rings, lambda p, i, t: mat, side, cap0=0.0, cap1=0.01)


def eye(g, centre, normal, r, side, ring, black, white, lid_r=1.5):
    """Round toy eye: cream lid ring, black eye, white highlight."""
    u, v, n = tc.basis(normal)
    c = Vector(centre)
    import math
    oct_ = [(math.cos(a * math.pi / 4), math.sin(a * math.pi / 4)) for a in range(8)]
    tc.plate(g, c - n * 0.01, normal, [(x * r * lid_r, y * r * lid_r) for x, y in oct_], ring, r * 0.7, 0.0, side)
    tc.plate(g, c, normal, [(x * r, y * r) for x, y in oct_], black, r * 0.5, r * 0.2, side)
    hl = [(-.3, -.3), (.3, -.3), (.3, .3), (-.3, .3)]
    tc.plate(g, c + n * r * 0.18 + u * r * 0.3 + v * r * 0.3, normal, [(x * r * .45, y * r * .45) for x, y in hl], white,
             r * 0.2, r * 0.04, side)
