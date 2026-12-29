"""Cow in the faceted low-poly toy style: 12 rigid parts on the current cow rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/cow.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names and joint order equal assets/specs/creatures-cow-v1.json (checked on every run), so the
existing clips drive it. Cream body with rounded dark patches cut cleanly into the facets, block head with a separate
pink muzzle, pink udder, short curved horns. Base animal only: no bell, collar or other accessory. Procedural, own work.
"""
import json
import math
import sys
from pathlib import Path

import bmesh
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_common as tc  # noqa: E402

wc, cr, cc, V = tc.wc, tc.cr, tc.cc, tc.V

cc.PALETTE.update({
    "ToyCow_Cream": ((240, 226, 204), 0.0, 0.85),
    "ToyCow_CreamShade": ((222, 204, 180), 0.0, 0.85),
    "ToyCow_Patch": ((72, 62, 68), 0.0, 0.85),
    "ToyCow_PatchLight": ((92, 80, 86), 0.0, 0.85),
    "ToyCow_Pink": ((238, 160, 158), 0.0, 0.85),
    "ToyCow_PinkLight": ((248, 190, 184), 0.0, 0.85),
    "ToyCow_PinkDark": ((206, 120, 124), 0.0, 0.85),
    "ToyCow_Horn": ((236, 214, 168), 0.0, 0.7),
    "ToyCow_HornTip": ((250, 238, 206), 0.0, 0.7),
    "ToyCow_Hoof": ((70, 54, 52), 0.0, 0.7),
    "ToyCow_Black": ((16, 12, 14), 0.0, 0.45),
    "ToyCow_White": ((255, 255, 255), 0.0, 0.4),
})
CREAM, SHADE, PATCH, PATCHL = "ToyCow_Cream", "ToyCow_CreamShade", "ToyCow_Patch", "ToyCow_PatchLight"
PINK, PINKL, PINKD = "ToyCow_Pink", "ToyCow_PinkLight", "ToyCow_PinkDark"
HORN, TIP, HOOF, BLACK, WHITE = "ToyCow_Horn", "ToyCow_HornTip", "ToyCow_Hoof", "ToyCow_Black", "ToyCow_White"

# Pivots of assets/specs/creatures-cow-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 2.9, 0.0), (0.0, 3.6, -2.0), (0.0, 3.76, 2.46), (0.0, 2.9, 2.93)
TAIL_TIP = (0.0, 1.85, 2.98)
SHOULDER, CARPUS, HIP, STIFLE = (0.75, 2.6, -1.45), (0.74, 1.18, -1.48), (0.78, 2.75, 1.75), (0.82, 1.8, 1.45)


# --------------------------------------------------------------------------- own mesh helpers
def rrect(z, y0, y1, hw, r, top=1.0):
    """Rounded rectangle ring in the plane z, 12 points: right flank is side 2, top 5, left flank 8, bottom 11.

    top: width factor of the upper edge (below 1 = narrower at the top).
    """
    k, t = r * 0.3, hw * top
    half = [(hw - r, y0), (hw - k, y0 + k), (hw, y0 + r), (t, y1 - r), (t - k, y1 - k), (t - r, y1)]
    return [Vector((x, y, z)) for x, y in half] + [Vector((-x, y, z)) for x, y in reversed(half)]


def block(g, rows, mat, under=None):
    """Chunky bevelled block through rrect rows; under = colour of the bottom facets (the end faces stay plain)."""
    last = len(rows) - 2
    tc.loft(g, [rrect(*r) for r in rows],
            lambda p, i, t: under if under and i in (0, 10, 11) and p < last and (p or last < 2) else mat,
            diag=lambda p, i: i < 6)


def lock(g, ctrl, widths, mat, side=1, thick=0.6, normal=(0, 0, 1), rings=5):
    """Thick rounded pointed lock along a smooth curve: eight-sided oval cross-section. widths: per control point."""
    pts = [Vector(p) for p in ctrl]
    cols = list(zip(*[tuple(p) for p in pts]))
    at = [i * (len(pts) - 1) / rings for i in range(rings + 1)]
    line = [Vector(tuple(wc._cr(c, u) for c in cols)) for u in at]
    out = []
    for i, p in enumerate(line):
        t = (line[min(i + 1, rings)] - line[max(i - 1, 0)]).normalized()
        n = Vector(normal)
        n = (n - t * n.dot(t)).normalized()
        w, r = t.cross(n), max(wc._cr(list(widths), at[i]), 0.03)
        out.append([p + w * (r * math.cos(k * math.pi / 4)) + n * (r * thick * math.sin(k * math.pi / 4))
                    for k in range(8)])
    tc.loft(g, out, lambda p, i, t: mat, side, cap0=0.03, cap1=0.05)


def oval(rx, ry, n=10):
    return [(rx * math.cos(2 * math.pi * i / n), ry * math.sin(2 * math.pi * i / n)) for i in range(n)]


def _fill(poly, verts):
    """Triangles of a flat convex polygon that may hold collinear points: the smallest triangle is made largest."""
    best = {}

    def quality(i, j, k):
        a, b, c = (verts[poly[x]] for x in (i, j, k))
        longest = max((a - b).length, (b - c).length, (c - a).length)
        return (b - a).cross(c - a).length / (longest * longest)

    def solve(i, j):
        if j - i < 2:
            return 9.0, []
        if (i, j) not in best:
            best[i, j] = max(((min(quality(i, m, j), solve(i, m)[0], solve(m, j)[0]), m) for m in range(i + 1, j)))
        q, m = best[i, j]
        return q, solve(i, m)[1] + solve(m, j)[1] + [[poly[i], poly[m], poly[j]]]
    return solve(0, len(poly) - 1)[1]


def patch(g, island, centre, direction, rx, ry, turn=0.0, mat=PATCH, base=(CREAM, SHADE), depth=0.9, n=14):
    """Cut a clean oval colour patch into one closed island: the facets are split exactly along the outline.

    The oval lies in the plane through centre facing direction and is projected onto the facets that look that way.
    """
    f0, f1 = g.islands[island]
    faces, mats, verts = [list(f) for f in g.faces[f0:f1]], g.mats[f0:f1], g.verts
    u, v, d = tc.basis(direction)
    c = Vector(centre)
    ids = {i for f in faces for i in f}
    body = sum((verts[i] for i in ids), Vector()) / len(ids)

    def looks(f):
        a, b, e = (verts[i] for i in f[:3])
        nor, mid = (b - a).cross(e - a).normalized(), (a + b + e) / 3
        if nor.dot(mid - body) < 0:
            nor = -nor
        return nor.dot(d) > 0.0 and (mid - c).dot(d) > -depth
    region = {k for k, f in enumerate(faces) if mats[k] in base and looks(f)}
    ct, st = math.cos(turn), math.sin(turn)
    ring = [(x * ct - y * st, x * st + y * ct) for x, y in oval(rx, ry, n)]
    for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1]):
        ln = math.hypot(bx - ax, by - ay)
        mx, my = -(by - ay) / ln, (bx - ax) / ln
        dist, cut = {}, {}

        def side(i):
            if i not in dist:
                q = verts[i] - c
                x = (q.dot(u) - ax) * mx + (q.dot(v) - ay) * my
                dist[i] = 0.0 if abs(x) < 0.02 else x
            return dist[i]
        for k in sorted(region):
            f = faces[k]
            if min(side(i) for i in f) >= 0:
                continue
            if max(side(i) for i in f) <= 0:
                region.discard(k)
                continue
            pos, neg = [], []
            for i, j in zip(f, f[1:] + f[:1]):
                if side(i) >= 0:
                    pos.append(i)
                if side(i) <= 0:
                    neg.append(i)
                if side(i) * side(j) < 0:
                    key = (min(i, j), max(i, j))
                    if key not in cut:
                        t = side(key[0]) / (side(key[0]) - side(key[1]))
                        verts.append(verts[key[0]].lerp(verts[key[1]], t))
                        cut[key] = len(verts) - 1
                    pos.append(cut[key])
                    neg.append(cut[key])
            faces[k] = pos
            faces.append(neg)
            mats.append(mats[k])
        for k, f in enumerate(faces):  # neighbours outside the patch get the same edge points: stays watertight
            if any((min(i, j), max(i, j)) in cut for i, j in zip(f, f[1:] + f[:1])):
                faces[k] = [x for i, j in zip(f, f[1:] + f[:1])
                            for x in ([i, cut[min(i, j), max(i, j)]] if (min(i, j), max(i, j)) in cut else [i])]
    for k in region:
        mats[k] = mat
    tris, cols = [], []
    for f, m in zip(faces, mats):
        t = _fill(f, verts)
        tris += t
        cols += [m] * len(t)
    grow = len(tris) - (f1 - f0)
    g.faces[f0:f1], g.mats[f0:f1] = tris, cols
    g.islands = [(a + grow, b + grow) if a >= f1 else (a, b + grow) if a == f0 else (a, b) for a, b in g.islands]


def tidy(g):
    """Merge flat neighbouring facets of one colour and triangulate again: same shape and outline, far fewer triangles."""
    out = cr.Geo()
    for f0, f1 in g.islands:
        ids = sorted({i for f in g.faces[f0:f1] for i in f})
        names = sorted(set(g.mats[f0:f1]))
        bm = bmesh.new()
        vs = {i: bm.verts.new(g.verts[i]) for i in ids}
        for f, m in zip(g.faces[f0:f1], g.mats[f0:f1]):
            bm.faces.new([vs[i] for i in f]).material_index = names.index(m)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(1.0), use_dissolve_boundaries=False, verts=bm.verts,
                                 edges=bm.edges, delimit={"MATERIAL"})
        bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
        bm.verts.index_update()
        tc._add(out, [v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces],
                [names[f.material_index] for f in bm.faces])
        bm.free()
    return out


# --------------------------------------------------------------------------- patches
# (centre, direction, rx along the body, ry upwards, turn); overlapping ovals form one lobed patch. They are cut into
# the torso and into the upper leg below, so an outline runs on across the joint.
RIGHT = [((1.3, 3.25, -1.3), (1, 0, 0), .72, .62, .3), ((1.3, 2.85, -.95), (1, 0, 0), .46, .5, 0),
         ((1.3, 2.7, .55), (1, 0, 0), .5, .66, -.15),
         ((1.05, 4.15, 1.35), (.75, .65, 0), 1.05, .62, 0), ((1.25, 3.4, 1.9), (1, 0, .35), .55, .72, .2)]
LEFT = [((-1.05, 4.1, -.9), (-.75, .65, 0), .85, .7, 0), ((-1.3, 3.2, -1.25), (-1, 0, 0), .5, .55, 0),
        ((-1.3, 2.55, .05), (-1, 0, 0), .5, .52, .3),
        ((-1.3, 3.45, 1.45), (-1, 0, 0), .8, .66, .2), ((-1.3, 2.95, 1.85), (-1, 0, 0), .5, .6, 0)]
REAR = [((-.72, 2.95, 2.4), (-.35, 0, 1), .4, .52, -.2)]


# --------------------------------------------------------------------------- torso
def build_torso():
    g = cr.Geo()
    block(g, [(-2.32, 2.35, 3.95, .85, .4), (-2.1, 1.75, 4.25, 1.14, .5), (-1.5, 1.5, 4.42, 1.3, .55, .95),
              (0.0, 1.5, 4.42, 1.33, .55, .95), (1.5, 1.55, 4.44, 1.32, .55, .95), (2.25, 1.85, 4.3, 1.2, .5, .95),
              (2.62, 2.4, 3.98, .86, .4)], CREAM, SHADE)
    for p in RIGHT + LEFT + REAR:
        patch(g, 0, *p)
    # Big rounded udder in front of the hind legs with four teats.
    r = tc.box_ring
    tc.loft(g, [r(1.8, -.62, .62, -.1, 1.3), r(1.42, -.68, .68, -.14, 1.34), r(1.24, -.6, .6, -.04, 1.24),
                r(1.14, -.4, .4, .16, 1.04)], lambda p, i, t: PINK if p < 2 else PINKL)
    for x, z in ((.3, .3), (.3, .9), (-.3, .3), (-.3, .9)):
        tc.stick(g, [(x, 1.3, z), (x, 1.05, z), (x, 0.97, z), (x, 0.94, z)], (.15, .13, .08), (PINKD, PINKD, PINKD), 6)
    return g


# --------------------------------------------------------------------------- head, neck, horns
def build_skull(g):
    # Head block with a flat face, dark patch on the right cheek and temple; separate muzzle block; short neck.
    block(g, [(-2.2, 3.35, 5.15, .85, .4), (-2.45, 3.1, 5.45, 1.1, .5), (-3.4, 3.05, 5.55, 1.18, .5, .97),
              (-3.95, 3.15, 5.45, 1.12, .45, .96), (-4.12, 3.3, 5.28, .96, .36, .96)], CREAM, SHADE)
    patch(g, 0, (1.1, 4.55, -3.1), (1, .1, -.2), .72, .95, .15)
    patch(g, 0, (-1.0, 5.2, -2.9), (-.8, .6, 0), .5, .42, 0)
    block(g, [(-3.8, 2.8, 4.02, .98, .34), (-4.66, 2.8, 4.02, 1.02, .34), (-4.84, 2.94, 3.88, .88, .28)], PINK)
    block(g, [(-1.55, 2.6, 4.25, .85, .4), (-2.7, 3.0, 4.8, .95, .4)], CREAM, SHADE)


def build_face(g):
    f = (0, 0, -1)
    for s in (1, -1):
        c = Vector((.52, 4.6, -4.12))
        tc.plate(g, c, f, oval(.17, .33), BLACK, .06, .03, s)
        # highlight on the same side of both eyes, like the sheet
        tc.plate(g, Vector((s * .52 + .05, 4.74, -4.16)), f, oval(.05, .085, 6), WHITE, .04, .01)
        tc.loft(g, [[Vector((x, y + dy, z)) for dy, z in ((-h, -4.06), (h, -4.06), (h, -4.2), (-h, -4.2))]
                    for x, y, h in ((.22, 4.93, .05), (.5, 5.05, .07), (.82, 5.13, .035))], lambda p, i, t: BLACK, s)
        tc.plate(g, (.36, 3.45, -4.84), f, oval(.1, .2, 8), PINKD, .06, .015, s)


def build_ear(g, s):
    a, b, n = Vector((.95, 4.8, -2.95)), Vector((2.3, 5.12, -3.0)), Vector((0, .3, -1)).normalized()
    d, off = b - a, n * .03
    tc.blade(g, a, b, n, [(0, .22), (.25, .42), (.55, .47), (.82, .3)], .0, .26, (PATCH,) * 3, s)
    tc.blade(g, a + d * .16 + off, a + d * .86 + off, n, [(0, .12), (.28, .26), (.6, .28), (.84, .15)], -.01, .06,
             (PINK,) * 3, s)


def build_horn(g, s):
    pts = [(.62, 5.3, -3.05), (.88, 5.62, -3.05), (1.0, 5.95, -3.07), (.95, 6.25, -3.1), (.84, 6.42, -3.12)]
    tc.stick(g, pts, (.29, .27, .21, .12), (HORN, HORN, TIP, TIP), 7, s)


def build_head():
    g = cr.Geo()
    build_skull(g)
    build_face(g)
    for s in (1, -1):
        build_ear(g, s)
        build_horn(g, s)
    # Cream forelock: three thick locks swept over the forehead.
    up = (0, 1, 0)
    lock(g, [(-.1, 5.45, -2.7), (.0, 5.68, -3.3), (.15, 5.6, -3.95), (.3, 5.3, -4.3)], (.24, .38, .34, .06), CREAM, 1, .5, up)
    lock(g, [(-.35, 5.4, -2.75), (-.4, 5.62, -3.3), (-.36, 5.55, -3.9), (-.2, 5.32, -4.25)], (.2, .34, .3, .06), CREAM,
         1, .5, up)
    lock(g, [(.35, 5.4, -2.75), (.42, 5.6, -3.25), (.5, 5.52, -3.8), (.62, 5.3, -4.15)], (.2, .3, .26, .06), CREAM,
         1, .5, up)
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    g = cr.Geo()
    tc.stick(g, [(0, 3.72, 2.1), (0, 3.84, 2.48), (0, 3.76, 2.84), (0, 3.3, 2.99), (0, 2.75, 2.96), (0, 2.7, 2.96)],
             (.27, .27, .24, .21, .17), (CREAM,) * 5, 8)
    return g


def build_tail2():
    g = cr.Geo()
    tc.stick(g, [(0, 3.05, 2.95), (0, 2.6, 2.98), (0, 2.1, 3.02), (0, 2.0, 3.02)], (.19, .16, .14), (CREAM,) * 3, 8)
    # drop-shaped dark tuft
    lock(g, [(0, 2.42, 3.0), (0, 1.95, 3.04), (0, 1.45, 3.08), (0, .85, 3.0)], (.14, .38, .43, .06), PATCH, 1, .9,
         (0, 0, 1), 6)
    return g


# --------------------------------------------------------------------------- legs
def leg_colour(p, i, t):
    return SHADE if i in (5, 6, 7) else CREAM


def hoof(g, s, z0, z1):
    """Two bevelled toes with a slit between them, as wide as the leg; the sole is at y = 0."""
    for x0, x1 in ((.2, .77), (.81, 1.38)):
        tc.loft(g, [tc.box_ring(0, x0, x1, z0 - .03, z1, .16), tc.box_ring(.42, x0, x1, z0, z1 - .02, .16),
                    tc.box_ring(.5, x0 + .03, x1 - .03, z0 + .03, z1 - .05, .16)], lambda p, i, t: HOOF, s)


def legs(s, keys, z0, z1, knee):
    """Straight chunky leg: upper part with a rounded shoulder that runs into the body, lower part with the hoof."""
    up, low, r = cr.Geo(), cr.Geo(), tc.box_ring
    tc.loft(up, [r(*k, .22) for k in keys] + [r(knee - .22, .24, 1.34, z0 + .10, z1 - .02, .22)], leg_colour, s,
            diag=lambda p, i: i < 4)
    tc.loft(low, [r(knee + .5, .27, 1.31, z0 + .05, z1 - .05, .22), r(knee - .28, .27, 1.31, z0 + .05, z1 - .05, .22),
                  r(knee - .32, .23, 1.35, z0 + .01, z1 - .01, .22), r(.44, .23, 1.35, z0 + .01, z1 - .01, .22)],
            leg_colour, s, diag=lambda p, i: i < 4)
    hoof(low, s, z0, z1)
    return up, low


def build_front(s):
    return legs(s, [(3.35, .35, 1.12, -1.8, -1.0), (2.8, .25, 1.33, -1.96, -0.85), (2.2, .22, 1.37, -1.96, -0.84)],
                -1.95, -0.84, CARPUS[1])


def build_back(s):
    return legs(s, [(3.55, .35, 1.1, 1.15, 2.3), (2.95, .25, 1.33, .92, 2.55), (2.3, .22, 1.37, .93, 2.6)],
                1.12, 2.4, 1.5)


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg], out["LowerLeg_F" + leg] = build_front(s)
        out["UpperLeg_B" + leg], out["LowerLeg_B" + leg] = build_back(s)
        for p in (RIGHT if s > 0 else LEFT) + REAR:
            for part in ("UpperLeg_F", "UpperLeg_B"):
                patch(out[part + leg], 0, *p)
    return {k: tidy(g) for k, g in out.items()}


JOINTS = [("Root", "HumanoidRootPart", "Torso", ROOT_POS), ("Neck", "Torso", "Head", NECK),
          ("Tail1", "Torso", "Tail1", TAIL1), ("Tail2", "Tail1", "Tail2", TAIL2)]
for _name, _parent, _part, _pos in (("Shoulder_F", "Torso", "UpperLeg_F", SHOULDER), ("Hip_B", "Torso", "UpperLeg_B", HIP),
                                    ("Knee_F", "UpperLeg_F", "LowerLeg_F", CARPUS),
                                    ("Knee_B", "UpperLeg_B", "LowerLeg_B", STIFLE)):
    JOINTS += [(_name + e, _parent if _parent == "Torso" else _parent + e, _part + e, tuple(V(k, _pos)))
               for e, k in (("L", -1), ("R", 1))]

SPECIES = wc.Species(
    name="Cow", asset_id="eldoria-creatures-cow-toy-v1",
    description="Cow in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/cow.py",
    min_tris=60, max_tris=3000, max_total=3500, max_materials=13,
    withers_range=(4.2, 4.55), max_torso_top=4.65, ball_radius=0.07, root_pos=ROOT_POS,
    root_box={"sizeStuds": [2.4, 2.4, 5.4], "centreStuds": [0, 2.9, 0]}, hip_height=1.7,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=89.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)


def check_pivots():
    """The clips only fit when every joint equals the current cow spec."""
    spec = json.loads((wc.REPO / "assets/specs/creatures-cow-v1.json").read_text(encoding="utf-8"))
    old = [(j["name"], j["parentPart"].removeprefix("Cow_"), j["childPart"].removeprefix("Cow_"),
            tuple(j["positionStuds"])) for j in spec["joints"]]
    worst = max(abs(a - b) for o, n in zip(old, JOINTS) for a, b in zip(o[3], n[3]))
    if [o[:3] for o in old] != [n[:3] for n in JOINTS] or worst > 1e-6:
        raise SystemExit(f"joints differ from creatures-cow-v1.json (largest deviation {worst})")
    rb = spec["rootBox"]
    if rb["sizeStuds"] != SPECIES.root_box["sizeStuds"] or rb["centreStuds"] != SPECIES.root_box["centreStuds"]:
        raise SystemExit("rootBox differs from creatures-cow-v1.json")
    print(f"PIVOTS and rootBox equal to creatures-cow-v1.json, largest deviation {worst}")


if __name__ == "__main__":
    check_pivots()
    tc.run(SPECIES, "toy/cow.py")
