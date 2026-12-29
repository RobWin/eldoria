"""Horse in the faceted low-poly toy style: 12 rigid parts on the current horse rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/horse.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names and joint order equal assets/specs/creatures-horse-v1.json (checked on every run), so the
existing clips drive it. Brown coat, dark mane and tail in thick separate locks, big head block with a
cream muzzle block and blaze, white socks, dark hooves. Base animal only: no saddle, bridle or other accessory. Procedural, own work.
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
    "ToyHorse_Coat": ((172, 96, 52), 0.0, 0.85),
    "ToyHorse_CoatLight": ((190, 110, 60), 0.0, 0.85),
    "ToyHorse_CoatDark": ((142, 76, 42), 0.0, 0.85),
    "ToyHorse_Mane": ((92, 54, 44), 0.0, 0.85),
    "ToyHorse_ManeLight": ((112, 68, 52), 0.0, 0.85),
    "ToyHorse_Muzzle": ((232, 204, 164), 0.0, 0.85),
    "ToyHorse_MuzzleShade": ((208, 176, 138), 0.0, 0.85),
    "ToyHorse_Sock": ((242, 230, 208), 0.0, 0.85),
    "ToyHorse_SockShade": ((222, 206, 180), 0.0, 0.85),
    "ToyHorse_Hoof": ((66, 50, 48), 0.0, 0.7),
    "ToyHorse_Black": ((16, 12, 14), 0.0, 0.45),
    "ToyHorse_White": ((255, 255, 255), 0.0, 0.4),
    "ToyHorse_Nostril": ((120, 84, 70), 0.0, 0.85),
})
COAT, LIGHT, DARK = "ToyHorse_Coat", "ToyHorse_CoatLight", "ToyHorse_CoatDark"
MANE, MANEL = "ToyHorse_Mane", "ToyHorse_ManeLight"
MUZZLE, MSHADE = "ToyHorse_Muzzle", "ToyHorse_MuzzleShade"
SOCK, SSHADE, HOOF = "ToyHorse_Sock", "ToyHorse_SockShade", "ToyHorse_Hoof"
BLACK, WHITE, NOSTRIL = "ToyHorse_Black", "ToyHorse_White", "ToyHorse_Nostril"

# Pivots of assets/specs/creatures-horse-v1.json, right side (x >= 0).
ROOT_POS, NECK, TAIL1, TAIL2 = (0.0, 4.3, 0.0), (0.0, 5.1, -2.05), (0.0, 5.55, 2.5), (0.0, 4.55, 3.22)
TAIL_TIP = (0.0, 3.05, 3.38)
SHOULDER, CARPUS, HIP, STIFLE = (0.72, 3.9, -1.6), (0.7, 1.8, -1.62), (0.75, 4.1, 1.8), (0.8, 2.8, 1.45)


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


# --------------------------------------------------------------------------- torso
def build_torso():
    g = cr.Geo()
    block(g, [(-2.45, 3.6, 5.7, .9, .4), (-2.12, 2.98, 5.95, 1.16, .5), (-1.4, 2.8, 6.1, 1.3, .55, .93),
              (0.0, 2.88, 6.0, 1.3, .55, .93), (1.4, 2.9, 6.08, 1.3, .55, .93), (2.3, 3.5, 5.98, 1.14, .5, .93),
              (2.68, 4.1, 5.82, .84, .4)], COAT, DARK)
    return g


# --------------------------------------------------------------------------- neck, head, mane
def build_neck(g):
    r = tc.box_ring
    tc.loft(g, [r(3.7, -.6, .6, -2.2, -1.3, .25), r(4.5, -.95, .95, -2.5, -1.2, .25), r(5.3, -1.04, 1.04, -2.72, -1.2, .25),
                r(6.3, -.98, .98, -3.0, -1.65, .25), r(7.3, -.9, .9, -3.2, -2.0, .25)],
            lambda p, i, t: COAT, diag=lambda p, i: i < 4)


def build_skull(g):
    """Big head block with a flat face, separate cream muzzle block and a clean blaze."""
    block(g, [(-2.2, 6.9, 8.5, .78, .34), (-2.45, 6.6, 8.75, 1.0, .42), (-3.4, 6.35, 8.8, 1.1, .45, .95),
              (-4.15, 6.35, 8.55, 1.05, .42, .94), (-4.33, 6.5, 8.4, .9, .34, .94)], COAT, DARK)
    block(g, [(-4.0, 5.9, 7.12, .94, .33), (-5.02, 5.9, 7.1, .98, .34), (-5.22, 6.06, 6.95, .84, .28)], MUZZLE, MSHADE)
    tc.loft(g, [[Vector((x * w, y, z)) for x, z in ((-1, -4.27), (-.8, -4.37), (.8, -4.37), (1, -4.27))]
                for y, w in ((6.9, .34), (7.5, .24), (8.35, .2))], lambda p, i, t: SOCK)


def build_face(g):
    f = (0, 0, -1)
    for s in (1, -1):
        tc.plate(g, (.55, 7.62, -4.33), f, oval(.17, .33), BLACK, .06, .03, s)
        tc.plate(g, (s * .55 + .05, 7.77, -4.37), f, oval(.05, .085, 6), WHITE, .04, .01)
        tc.loft(g, [[Vector((x, y + dy, z)) for dy, z in ((-h, -4.26), (h, -4.26), (h, -4.42), (-h, -4.42))]
                    for x, y, h in ((.27, 7.94, .05), (.55, 8.06, .07), (.86, 8.16, .035))], lambda p, i, t: MANE, s)
        tc.plate(g, (.36, 6.52, -5.22), f, oval(.1, .2, 8), NOSTRIL, .06, .015, s)


def build_ear(g, s):
    a, b, n = Vector((.62, 8.45, -2.95)), Vector((.92, 9.6, -2.95)), Vector((.3, .05, -1)).normalized()
    d, off = b - a, n * .03
    tc.blade(g, a, b, n, [(0, .3), (.3, .4), (.6, .34), (.84, .18)], .0, .24, (COAT,) * 3, s)
    tc.blade(g, a + d * .16 + off, a + d * .84 + off, n, [(0, .16), (.34, .23), (.7, .15)], -.01, .06, (DARK,) * 3, s)


def build_mane(g):
    """Thick rounded separate locks: a row down each side of the neck and a row over the crest, tips flaring back."""
    for s in (1, -1):
        for k, (y, z, mat) in enumerate(((8.85, -2.6, MANE), (8.05, -2.2, MANEL), (7.2, -1.85, MANE), (6.4, -1.6, MANEL))):
            out = .04 * k
            lock(g, [(.2, y + .1, z), (.95 + out, y - .02, z + .3), (1.2 + out, y - .5, z + .85),
                     (1.25 + out, y - .75, z + 1.6)], (.32, .52, .46, .05), mat, s, .55, (1, .35, 0), 4)
    for y, z, mat in ((9.1, -2.85, MANEL), (8.45, -2.2, MANE), (7.6, -1.85, MANEL), (6.75, -1.55, MANE)):
        lock(g, [(0, y - .1, z), (0, y + .12, z + .6), (0, y - .15, z + 1.2), (0, y - .55, z + 1.75)],
             (.36, .6, .52, .05), mat, 1, .55, (0, 1, 1), 4)


def build_forelock(g):
    up = (0, 1, 0)
    # Forelock swept to one side, between the ears down over the forehead.
    lock(g, [(-.2, 8.65, -2.8), (.0, 9.0, -3.4), (.3, 8.85, -4.2), (.62, 8.25, -4.5)], (.3, .46, .4, .06), MANE, 1, .5, up)
    lock(g, [(-.4, 8.6, -2.85), (-.4, 8.9, -3.4), (-.32, 8.75, -4.1), (-.02, 8.3, -4.46)], (.24, .38, .32, .06), MANEL,
         1, .5, up)


HEAD_SCALE, HEAD_AT = 1.16, Vector((0, 7.2, -2.7))


def build_head():
    g, h = cr.Geo(), cr.Geo()
    build_neck(g)
    build_mane(g)
    build_skull(h)
    build_face(h)
    build_forelock(h)
    for s in (1, -1):
        build_ear(h, s)
    at = len(g.verts)  # the head block is drawn at rig size and enlarged as a whole: big toy head
    big = [HEAD_AT + (v - HEAD_AT) * HEAD_SCALE for v in h.verts]
    n = len(g.faces)
    g.verts += big
    g.faces += [[at + i for i in f] for f in h.faces]
    g.mats += h.mats
    g.islands += [(a + n, b + n) for a, b in h.islands]
    return g


# --------------------------------------------------------------------------- tail
def build_tail1():
    """The tail arches up from the rump and falls in thick separate locks whose tips flare back."""
    g, back = cr.Geo(), (0, 0, 1)
    lock(g, [(0, 5.4, 2.15), (0, 5.95, 2.75), (0, 5.45, 3.4), (0, 4.5, 3.55), (0, 3.95, 3.6)], (.3, .5, .6, .55, .25),
         MANEL, 1, .8, back, 6)
    for s in (1, -1):
        lock(g, [(.12, 5.45, 2.3), (.4, 5.7, 2.9), (.66, 4.95, 3.5), (.72, 4.0, 4.1)], (.22, .4, .42, .05), MANE, s, .85,
             back, 4)
    return g


def build_tail2():
    g, back = cr.Geo(), (0, 0, 1)
    lock(g, [(0, 5.0, 3.3), (0, 4.25, 3.6), (0, 3.3, 3.9), (0, 2.2, 4.75)], (.4, .64, .6, .05), MANE, 1, .85, back, 5)
    for s in (1, -1):
        lock(g, [(.2, 4.8, 3.25), (.58, 4.1, 3.4), (.7, 3.3, 3.65), (.62, 2.3, 4.2)], (.28, .48, .44, .05), MANEL, s, .9,
             back, 4)
    return g


# --------------------------------------------------------------------------- legs
def legs(s, keys, z0, z1, knee):
    """Straight chunky leg with a clean white sock and a dark hoof with a notch."""
    up, low, r = cr.Geo(), cr.Geo(), tc.box_ring

    def coat(p, i, t):
        return DARK if i in (5, 6, 7) else COAT

    def sock(p, i, t):
        return coat(p, i, t) if p < 3 else SSHADE if i in (5, 6, 7) else SOCK
    d = {"diag": lambda p, i: i < 4}
    tc.loft(up, [r(*k, .22) for k in keys] + [r(knee - .24, .26, 1.3, z0 + .09, z1 - .02, .22)], coat, s, **d)
    tc.loft(low, [r(knee + .45, .29, 1.27, z0 + .06, z1 - .06, .22), r(knee - .22, .29, 1.27, z0 + .06, z1 - .06, .22),
                  r(knee - .26, .25, 1.31, z0 + .02, z1 - .02, .22), r(1.5, .25, 1.31, z0 + .02, z1 - .02, .22),
                  r(1.48, .23, 1.33, z0, z1, .22), r(.5, .23, 1.33, z0, z1, .22)], sock, s, **d)
    tc.loft(low, [r(0, .16, 1.4, z0 - .1, z1 + .04, .2), r(.5, .2, 1.36, z0 - .04, z1 + .02, .2),
                  r(.56, .26, 1.3, z0 + .03, z1 - .04, .2)], lambda p, i, t: HOOF, s, **d)
    tc.loft(low, [[Vector((x, y, z)) for x, z in ((.75, z0 - .06), (.81, z0 - .06), (.78, z0 - (.115 if y < .2 else .075)))]
                  for y in (.02, .34)], lambda p, i, t: BLACK, s)
    return up, low


def build_front(s):
    return legs(s, [(4.7, .4, 1.1, -2.0, -1.2), (4.0, .28, 1.3, -2.18, -1.02), (3.0, .24, 1.33, -2.19, -1.0)],
                -2.18, -1.0, CARPUS[1])


def build_back(s):
    return legs(s, [(4.95, .4, 1.08, 1.2, 2.35), (4.2, .26, 1.32, .9, 2.62), (3.2, .24, 1.33, 1.0, 2.5)],
                1.04, 2.3, 2.5)


def build_all():
    out = {"Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    for leg, s in (("L", -1), ("R", 1)):
        out["UpperLeg_F" + leg], out["LowerLeg_F" + leg] = build_front(s)
        out["UpperLeg_B" + leg], out["LowerLeg_B" + leg] = build_back(s)
    return {k: tidy(g) for k, g in out.items()}


JOINTS = [("Root", "HumanoidRootPart", "Torso", ROOT_POS), ("Neck", "Torso", "Head", NECK),
          ("Tail1", "Torso", "Tail1", TAIL1), ("Tail2", "Tail1", "Tail2", TAIL2)]
for _name, _parent, _part, _pos in (("Shoulder_F", "Torso", "UpperLeg_F", SHOULDER), ("Hip_B", "Torso", "UpperLeg_B", HIP),
                                    ("Knee_F", "UpperLeg_F", "LowerLeg_F", CARPUS),
                                    ("Knee_B", "UpperLeg_B", "LowerLeg_B", STIFLE)):
    JOINTS += [(_name + e, _parent if _parent == "Torso" else _parent + e, _part + e, tuple(V(k, _pos)))
               for e, k in (("L", -1), ("R", 1))]

SPECIES = wc.Species(
    name="Horse", asset_id="eldoria-creatures-horse-toy-v1",
    description="Horse in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/horse.py",
    min_tris=60, max_tris=3000, max_total=3500, max_materials=13,
    withers_range=(5.9, 6.2), max_torso_top=6.3, ball_radius=0.07, root_pos=ROOT_POS,
    root_box={"sizeStuds": [2.3, 3.0, 5.6], "centreStuds": [0, 4.3, 0]}, hip_height=2.8,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=89.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all)


def check_pivots():
    """The clips only fit when every joint equals the current horse spec."""
    spec = json.loads((wc.REPO / "assets/specs/creatures-horse-v1.json").read_text(encoding="utf-8"))
    old = [(j["name"], j["parentPart"].removeprefix("Horse_"), j["childPart"].removeprefix("Horse_"),
            tuple(j["positionStuds"])) for j in spec["joints"]]
    worst = max(abs(a - b) for o, n in zip(old, JOINTS) for a, b in zip(o[3], n[3]))
    if [o[:3] for o in old] != [n[:3] for n in JOINTS] or worst > 1e-6:
        raise SystemExit(f"joints differ from creatures-horse-v1.json (largest deviation {worst})")
    rb = spec["rootBox"]
    if rb["sizeStuds"] != SPECIES.root_box["sizeStuds"] or rb["centreStuds"] != SPECIES.root_box["centreStuds"]:
        raise SystemExit("rootBox differs from creatures-horse-v1.json")
    print(f"PIVOTS and rootBox equal to creatures-horse-v1.json, largest deviation {worst}")


if __name__ == "__main__":
    check_pivots()
    tc.run(SPECIES, "toy/horse.py")
