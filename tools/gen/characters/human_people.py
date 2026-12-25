"""Human people variants (stage B1, bodies only): female, heavy man and woman, hair, beards, skin tones.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_people.py -- [--out FILE.blend] [--render DIR] [--only SHEETS] [--threads N]

SHEETS: lineup, hair, pose, armour (the knight set of human_armour.py), helmets (human_helmets.py in every look),
faces (every head close up, smooth beside aged, and the aged heads under beard, mask, eyepatch and open helmets).

Reuses human_body: hands and feet are its meshes under new body-type scales (registered at run time in this
process only); arms and legs are its meshes with a per-body radial profile that stays 1 at the joints; torsos,
heads, hair and beards are built here. Assembly is ONLY hb.assemble / hb.att. QA (joint balls, seam probe,
section steps, arm clearance) runs on the assembled meshes of every body. Draft art, nothing verified in Studio.
"""
import argparse
import itertools
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import human_armour as ha  # noqa: E402
import human_bandit as hbn  # noqa: E402
import human_body as hb  # noqa: E402
import human_helmets as hh  # noqa: E402
import human_outfits as ho  # noqa: E402
import orc_body as orc  # noqa: E402

KIT_ID = "characters-human-people-v1"
REPO = HERE.parents[2]
SOURCE_REL = f"assets/source/eldoria-{KIT_ID}.blend"
ORC_BLEND = REPO / "assets" / "source" / "eldoria-characters-orc-body-v2.blend"
PREFIX = "People_"
TAU = 2 * math.pi

HAIR_COLOURS = {"brown": (66, 42, 26), "black": (26, 21, 19), "blond": (176, 138, 78), "red": (128, 56, 28),
                "grey": (128, 124, 120), "white": (208, 204, 196)}
for _n, _c in HAIR_COLOURS.items():
    cc.PALETTE[f"Human_Hair_{_n.title()}"] = (_c, 0.0, 0.8)
cc.PALETTE["Human_Iris"] = ((44, 30, 24), 0.0, 0.4)
cc.PALETTE["Human_LipRose"] = ((168, 84, 82), 0.0, 0.5)
IRIS, ROSE = "Human_Iris", "Human_LipRose"


# --------------------------------------------------------------------------- body types (scale tables)
def _types(torso, arm, hand, upleg, lowleg, foot, head):
    out = hb.groups(torso, arm, hand, upleg, foot, hb.heads(*head))
    for side in ("Left", "Right"):
        out[side + "LowerLeg"] = (upleg[0], lowleg[1], upleg[2])  # one X/Z down the whole leg
    return out


# Arm and leg X/Z are the JOINT girth (hand and foot follow them); muscle and fat sit in LIMB_BULK.
BODY_TYPES = {
    "female": _types((0.90, 0.96, 0.92), (0.82, 0.95, 0.82), (0.84, 0.90, 0.86), (0.88, 0.96, 0.88),
                     (0.86, 0.96, 0.86), (0.82, 0.90, 0.86), (0.96, 0.97, 0.97)),
    "heavy-man": _types((1.22, 1.00, 1.12), (1.18, 0.96, 1.18), (1.14, 1.0, 1.14), (1.18, 0.93, 1.16),
                        (1.28, 0.93, 1.24), (1.14, 1.0, 1.04), (1.06, 0.99, 1.05)),
    "heavy-woman": _types((1.08, 0.96, 1.06), (1.00, 0.95, 1.00), (0.96, 0.92, 0.96), (1.05, 0.92, 1.05),
                          (1.10, 0.92, 1.08), (0.92, 0.90, 0.92), (1.00, 0.97, 1.00)),
}
for _name, _table in BODY_TYPES.items():
    hb.BODY_TYPES["people-" + _name] = _table  # this process only; hb and its outputs are untouched on disk

# Scale-only body types: a mesh family's table times (male type / male reference), per part. No meshes of their
# own, never a mesh-family key: MESH_FAMILY below says which meshes they wear.
SCALE_TYPES = {f"female-{_m}": ("female", _m) for _m in ("thin", "tall", "short")}
for _name, (_family, _male) in SCALE_TYPES.items():
    hb.BODY_TYPES["people-" + _name] = {
        p: tuple(round(BODY_TYPES[_family][p][i] * hb.BODY_TYPES[_male][p][i] / hb.BODY_TYPES["reference"][p][i], 4)
                 for i in range(3)) for p in orc.PARTS}

# Radius factor of (upper arm, lower arm, upper leg, lower leg) between the joints.
LIMB_BULK = {"female": (0.98, 0.99, 1.12, 1.0), "heavy-man": (1.14, 1.10, 1.18, 1.10),
             "heavy-woman": (1.19, 1.10, 1.21, 1.06)}
# part -> (builder, index into LIMB_BULK, [(y, weight)]): weight 0 at a joint, 1 where the bulk sits
LIMBS = {
    "UpperArm": (hb.build_upper_arm, 0, [(-0.40, 0.0), (-0.12, 1.0), (0.20, 0.8), (0.60, 0.35)]),
    "LowerArm": (hb.build_lower_arm, 1, [(-0.53, 0.0), (-0.34, 0.25), (0.02, 1.0), (0.275, 0.0)]),
    "UpperLeg": (hb.build_upper_leg, 2, [(-0.449, 0.0), (0.05, 0.85), (0.35, 1.0), (0.67, 0.85)]),
    "LowerLeg": (hb.build_lower_leg, 3, [(-0.596, 0.0), (-0.40, 0.2), (0.02, 1.0), (0.413, 0.0)]),
}


def build_limb(body, kind, mirror):
    """The shared limb, swollen round its own ring centres; sections at the joints stay untouched."""
    fn, index, keys = LIMBS[kind]
    g = fn()
    rings = {}
    for v in g.verts:
        rings.setdefault(round(v.y, 3), []).append(v)
    axis = {y: sum(vs, Vector()) / len(vs) for y, vs in rings.items()}
    bulk = LIMB_BULK[body][index]
    for i, v in enumerate(g.verts):
        a = axis[round(v.y, 3)]
        t = min(max(v.y, keys[0][0]), keys[-1][0])
        for (ya, wa), (yb, wb) in zip(keys, keys[1:]):
            if t <= yb:
                u = (t - ya) / (yb - ya)
                k = 1 + (bulk - 1) * (wa + (wb - wa) * u * u * (3 - 2 * u))
                break
        g.verts[i] = Vector((a.x + (v.x - a.x) * k, v.y, a.z + (v.z - a.z) * k))
    return g.mirrored_x() if mirror else g


def table(body):
    return "people-" + body if body in BODY_TYPES or body in SCALE_TYPES else body


# --------------------------------------------------------------------------- torsos
# Profiles are (H, half width, front depth, back depth) in FINAL studs; H = height above the waist joint.
PROFILES = {
    "female": [(-0.49, 0.56, 0.24, 0.27), (-0.40, 0.72, 0.33, 0.42), (-0.28, 0.83, 0.37, 0.52),
               (-0.16, 0.84, 0.38, 0.52), (-0.02, 0.73, 0.36, 0.43), (0.14, 0.58, 0.33, 0.33),
               (0.34, 0.50, 0.31, 0.28), (0.54, 0.54, 0.32, 0.30), (0.75, 0.63, 0.35, 0.34),
               (0.98, 0.69, 0.37, 0.38), (1.18, 0.73, 0.36, 0.39), (1.31, 0.75, 0.33, 0.37),
               (1.42, 0.72, 0.29, 0.34), (1.50, 0.58, 0.27, 0.30), (1.58, 0.37, 0.24, 0.26),
               (1.68, 0.23, 0.20, 0.22), (1.76, 0.17, 0.15, 0.17)],
    "heavy-man": [(-0.49, 0.66, 0.26, 0.36), (-0.40, 0.88, 0.50, 0.49), (-0.26, 0.98, 0.74, 0.57),
                  (-0.08, 1.03, 0.91, 0.56), (0.14, 1.05, 0.99, 0.53), (0.36, 1.04, 0.97, 0.50),
                  (0.56, 0.99, 0.86, 0.48), (0.74, 0.96, 0.70, 0.47), (0.90, 0.95, 0.58, 0.48),
                  (1.08, 0.97, 0.54, 0.51), (1.25, 0.99, 0.52, 0.50), (1.40, 0.93, 0.45, 0.47),
                  (1.50, 0.76, 0.40, 0.43), (1.58, 0.54, 0.36, 0.37), (1.68, 0.36, 0.30, 0.30),
                  (1.76, 0.26, 0.22, 0.23)],
    "heavy-woman": [(-0.49, 0.68, 0.27, 0.36), (-0.40, 0.91, 0.45, 0.55), (-0.26, 1.02, 0.63, 0.67),
                    (-0.08, 1.02, 0.76, 0.65), (0.14, 0.95, 0.80, 0.54), (0.36, 0.86, 0.76, 0.44),
                    (0.56, 0.80, 0.63, 0.41), (0.74, 0.79, 0.51, 0.43), (0.95, 0.82, 0.47, 0.47),
                    (1.16, 0.83, 0.45, 0.47), (1.31, 0.82, 0.40, 0.44), (1.42, 0.75, 0.35, 0.40),
                    (1.50, 0.60, 0.32, 0.36), (1.58, 0.41, 0.28, 0.31), (1.68, 0.27, 0.23, 0.25),
                    (1.76, 0.20, 0.17, 0.19)],
}
# (H centre, x, forward, width, height) of each breast; shaped into the torso surface, under the chest band.
BUST = {"female": (0.98, 0.30, 0.165, 0.20, 0.17), "heavy-man": (1.06, 0.45, 0.07, 0.27, 0.17),
        "heavy-woman": (0.98, 0.39, 0.25, 0.25, 0.20)}
CHEST_BAND = {"female": (0.77, 1.22), "heavy-woman": (0.74, 1.24)}
BRIEFS = {"female": (-0.12, -0.03), "heavy-man": (-0.30, -0.02), "heavy-woman": (-0.27, -0.02)}  # front, back top


def smooth(keys, h, col):
    """Monotone cubic (no overshoot) through the profile column."""
    xs = [k[0] for k in keys]
    ys = [k[col] for k in keys]
    if h <= xs[0]:
        return ys[0]
    if h >= xs[-1]:
        return ys[-1]
    i = max(j for j in range(len(xs) - 1) if xs[j] <= h)
    d = [(ys[j + 1] - ys[j]) / (xs[j + 1] - xs[j]) for j in range(len(xs) - 1)]

    def slope(j):
        if j in (0, len(xs) - 1):
            return d[min(j, len(d) - 1)]
        return 0.0 if d[j - 1] * d[j] <= 0 else 2 / (1 / d[j - 1] + 1 / d[j])

    w = xs[i + 1] - xs[i]
    t = (h - xs[i]) / w
    return ((2 * t ** 3 - 3 * t * t + 1) * ys[i] + (t ** 3 - 2 * t * t + t) * w * slope(i)
            + (-2 * t ** 3 + 3 * t * t) * ys[i + 1] + (t ** 3 - t * t) * w * slope(i + 1))


def build_torso(body, part):
    """UpperTorso or LowerTorso sampled from one profile, so both meet without a step at the waist."""
    keys, s = PROFILES[body], BODY_TYPES[body][part]
    upper = part == "UpperTorso"
    off = hb.att(part, "WaistRigAttachment").y  # part-local y of H = 0
    lo, hi = (-0.14, 1.75) if upper else (-0.49, 0.13)
    edges = list(CHEST_BAND.get(body, ())) + list(BRIEFS[body])
    grid = [-0.49 + 0.07 * i for i in range(33)]  # ONE grid for both parts: identical rings in the overlap
    hs = sorted([h for h in grid if all(abs(h - e) > 0.025 for e in edges)] + edges)
    hs = [h for h in hs if lo - 0.001 <= h <= hi + 0.001]
    rows = []
    for h in hs:
        # Each part is drawn in by at most 0.012 studs where the other one is the outer surface.
        k = min(1.0, max(0.0, (-h if upper else h + 0.07) / 0.14))
        inset = 0.012 * k * k * (3 - 2 * k)
        rows.append((h + off, (smooth(keys, h, 1) - inset) / s[0], (smooth(keys, h, 2) - inset) / s[2],
                     (smooth(keys, h, 3) - inset) / s[2]))
    bh, bx, bz, bw, bt = BUST[body]

    def deform(p):
        h, x = p.y - off, abs(p.x) * s[0]
        dz = 0.0
        if p.z < 0:
            sy = bt * (1.35 if h > bh else 0.85)  # soft slope above, rounder underside
            dz -= bz * hb.g2(x - bx, bw) * hb.g2(h - bh, sy)
            dz += 0.02 * hb.g2(x, 0.06) * hb.g2(h - bh, 0.3)  # between the chest
            dz -= 0.022 * hb.g2(x - 0.3, 0.22) * hb.g2(h - 1.47, 0.04)  # collar bones
            if body.startswith("heavy"):
                dz += 0.05 * hb.g2(x, 0.07) * hb.g2(h - 0.07, 0.07)  # navel
                dz += 0.015 * hb.g2(h - (bh - 0.24), 0.10) * hb.g2(x - 0.3, 0.45)  # soft fold over the belly
            else:
                dz += 0.028 * hb.g2(x, 0.045) * hb.g2(h - 0.18, 0.04) + 0.012 * hb.g2(x, 0.04) * hb.g2(h - 0.5, 0.2)
        else:
            dz -= 0.04 * hb.g2(x, 0.06) * hb.g2(h - 0.7, 0.5)  # spine groove
            dz -= 0.07 * hb.g2(x, 0.07) * hb.g2(h + 0.25, 0.16)  # between the buttocks
        return Vector((p.x, p.y, p.z + dz / s[2]))

    band, briefs = CHEST_BAND.get(body), BRIEFS[body]

    def cloth(c):
        h = c.y - off
        if band and upper and band[0] < h < band[1]:
            return hb.LINEN
        if h < (briefs[0] if c.z < 0 else briefs[1]):
            return hb.LINEN
        return None

    g = orc.Geo()
    hb.tube(g, rows, hb.SKIN, segs=30, sub=0, e=2.05 if body.startswith("heavy") else 2.2,
            bottom=rows[0][0] - 0.02, top=rows[-1][0] + 0.02, deform=deform, mat_fn=cloth, dense=0.2)
    return g


# --------------------------------------------------------------------------- heads
def _centroid(g, island):
    idx = sorted({i for f in g.faces[island[0]:island[1]] for i in f})
    return idx, sum((g.verts[i] for i in idx), Vector()) / len(idx)


def head_shape(v, female, heavy):
    """Jaw and chin reshaping of the shared head; beards go through the same function."""
    if v.y > -0.02:
        return v
    t = min(1.0, (-0.02 - v.y) / 0.33)
    kx = (1 - 0.23 * t ** 1.3 if female else 1.0) * (1 + (0.13 if heavy else 0.0) * math.sin(math.pi * min(t, 0.85)))
    y, z = v.y, v.z
    if female:
        y += 0.040 * t * t
        if z < 0:
            z *= 1 - 0.045 * t
    return Vector((v.x * kx, y, z))


def build_head(kind):
    """kind: man, woman, heavy-man, heavy-woman. A reshaped copy of the shared plain head."""
    g = hb.build_head("plain")
    female, heavy = "woman" in kind, kind.startswith("heavy")

    def scale(idx, c, kx, ky, kz=1.0, up=0.0):
        for i in idx:
            v = g.verts[i] - c
            g.verts[i] = c + Vector((v.x * kx, v.y * ky + up, v.z * kz))

    for n, isl in enumerate(g.islands):
        idx, c = _centroid(g, isl)
        mat = g.mats[isl[0]]
        side = 1 if c.x > 0 else -1
        eye = 0.03 < c.y < 0.17 and 0.10 < abs(c.x) < 0.25 and c.z < -0.25
        if n == 1:  # neck
            k = (0.80 if female else 1.0) * (1.28 if heavy else 1.0)
            for i in idx:
                v = g.verts[i]
                g.verts[i] = Vector((v.x * k, v.y, 0.02 + (v.z - 0.02) * k))
            continue
        if mat == hb.HAIR and c.y > 0.17:  # brows: thinner, higher and arched for women
            if female:
                for i in idx:
                    v = g.verts[i]
                    arch = 0.022 * max(0.0, 1 - ((v.x * side - 0.21) / 0.13) ** 2)
                    g.verts[i] = Vector((v.x, c.y + (v.y - c.y) * 0.55 + 0.020 + arch, c.z + (v.z - c.z) * 0.6 + 0.004))
        elif mat == hb.HAIR:
            for f in range(*isl):
                g.mats[f] = IRIS
            if female:
                scale(idx, c, 1.18, 1.18)
        elif eye and female:  # eye white and upper lid
            scale(idx, c, 1.14, 1.18)
        elif mat == hb.LIP and female:
            scale(idx, c, 0.90, 1.35)
            for f in range(*isl):
                g.mats[f] = ROSE
        elif female and abs(c.x) < 0.06 and -0.12 < c.y < 0.16 and c.z < -0.40:  # nose and nostrils
            for i in idx:
                v = g.verts[i]
                g.verts[i] = Vector((v.x * 0.74, v.y + 0.008, v.z + 0.022 * hb.g2(v.y + 0.02, 0.09)))
    neck = {i for f in g.faces[g.islands[1][0]:g.islands[1][1]] for i in f}
    for i, v in enumerate(g.verts):
        if i not in neck:
            g.verts[i] = head_shape(v, female, heavy)
            if female:  # higher cheekbones
                w = g.verts[i]
                if w.z < 0:
                    w.z -= 0.016 * hb.g2(abs(w.x) - 0.29, 0.09) * hb.g2(w.y + 0.01, 0.07)
    if heavy:  # double chin
        orc.ellipsoid(g, (0.0, -0.345, -0.10), (0.26, 0.105, 0.24), hb.SKIN, u=14, v=7)
    if female:  # lashes
        face = orc.Solid(g)
        for s in (1, -1):
            pts = [(x * s, y, hb.front_z(face, x * s, 0.105) - 0.034 + dz)
                   for x, y, dz in ((0.085, 0.122, 0.010), (0.145, 0.146, -0.004), (0.210, 0.146, -0.004),
                                    (0.285, 0.134, 0.018))]
            hb.sweep(g, pts, [0.004, 0.010, 0.010, 0.003], IRIS, segs=4)
    return g


def weather_heads(items):
    """Aged copies of every head, men strongly and women mildly; the lines follow head_shape."""
    hb.weather_heads(items)
    for kind in HEAD_KINDS:
        female, heavy = "woman" in kind, kind.startswith("heavy")
        items[head_item(kind)] = hb.weather(items[head_item(kind)], "mild" if female else "strong",
                                            lambda p, f=female, h=heavy: head_shape(p, f, h))


# --------------------------------------------------------------------------- hair
SKULL = [(-0.405, 0.135, 0.390, -0.16), (-0.375, 0.235, 0.455, 0.00), (-0.285, 0.345, 0.455, 0.17),
         (-0.170, 0.405, 0.455, 0.31), (-0.040, 0.440, 0.460, 0.45), (0.100, 0.452, 0.468, 0.52),
         (0.215, 0.498, 0.522, 0.545), (0.340, 0.476, 0.488, 0.532), (0.455, 0.378, 0.380, 0.450),
         (0.535, 0.260, 0.255, 0.330), (0.578, 0.130, 0.125, 0.180), (0.592, 0.0, 0.0, 0.0)]


def interp(pts, x):
    if x <= pts[0][0]:
        return pts[0][1]
    for (a, va), (b, vb) in zip(pts, pts[1:]):
        if x <= b:
            return va + (vb - va) * (x - a) / (b - a)
    return pts[-1][1]


def skull_pt(y, phi, gap):
    """Point round the skull at height y; phi = degrees from the face (0) towards the character's right (+X)."""
    rx, zf, zb = (interp([(k[0], k[i]) for k in SKULL], y) for i in (1, 2, 3))
    a = math.radians(phi) - math.pi / 2
    c, s = math.cos(a), math.sin(a)
    return Vector(((rx + gap) * orc._se(c, 2.15), y, ((zb if s >= 0 else zf) + gap) * orc._se(s, 2.15)))


def shell(g, outer, inner, mat, closed=True):
    """Closed solid between two point grids [column][row] (row 0 = lower edge)."""
    nu, nv = len(outer), len(outer[0])
    verts = [p for col in outer for p in col] + [p for col in inner for p in col]
    o = lambda i, j: (i % nu) * nv + j  # noqa: E731
    k = lambda i, j: nu * nv + (i % nu) * nv + j  # noqa: E731
    faces = []
    last = nu if closed else nu - 1
    for i in range(last):
        for j in range(nv - 1):
            faces.append([o(i, j), o(i + 1, j), o(i + 1, j + 1), o(i, j + 1)])
            faces.append([k(i + 1, j), k(i, j), k(i, j + 1), k(i + 1, j + 1)])
        faces.append([o(i + 1, 0), o(i, 0), k(i, 0), k(i + 1, 0)])
        faces.append([o(i, nv - 1), o(i + 1, nv - 1), k(i + 1, nv - 1), k(i, nv - 1)])
    if not closed:
        for j in range(nv - 1):
            faces.append([o(0, j), o(0, j + 1), k(0, j + 1), k(0, j)])
            faces.append([o(nu - 1, j + 1), o(nu - 1, j), k(nu - 1, j), k(nu - 1, j + 1)])
    g.add(verts, faces, mat)


def hang(p, y, phi, flare, wave):
    """Below the ears hair falls: width kept, flare and waves applied."""
    if y < -0.04:
        drop = -0.04 - y
        sway = 1 + flare * drop + wave * math.sin(drop * 17 + math.radians(phi) * 5)
        p.x *= sway
        p.z = p.z * sway + 0.20 * drop * (1 if abs(phi) > 75 else 0)
    p.y = y
    return p


def cap(g, hem, th=0.05, mat=hb.HAIR, segs=36, rows=10, groove=0.22, wave=0.0, flare=0.0, part=None, top=0.0,
        curl=0.0):
    """Hair cap from the hairline hem [(|phi|, y)] to the crown. Below the ears it hangs (never narrows)."""
    outer, inner = [], []
    if min(v for _a, v in hem) < -0.04:
        segs = max(segs, 40)  # steep hairline beside the face: short chords stay outside the skull
    for i in range(segs):
        phi = -180 + 360 * i / segs
        rp = math.radians(phi)
        y0 = interp(hem, abs(phi))
        if y0 < -0.3:
            y0 += 0.055 * math.sin(rp * 11) + 0.035 * math.sin(rp * 23)  # uneven ends
        co, ci = [], []
        for j in range(rows):
            t = j / (rows - 1)
            y = y0 + (0.593 - y0) * (math.sin(t * math.pi / 2) if y0 > -0.3 else t)
            wrinkle = math.sin(rp * 9 + 3.5 * t) + 0.6 * math.sin(rp * 15 - 2.0 * t + 1.3)
            lift = th * (1 + groove * wrinkle * (1 - t * t))
            lift *= 0.30 + 0.70 * min(1.0, (j + 0.3) / 2.0)  # thin edge at the hairline
            lift += top * max(0.0, math.cos(rp)) * hb.g2(y - 0.48, 0.14)  # volume above the brow
            if curl:
                lift += curl * abs(math.sin(rp * 9 + j) * math.sin(j * 2.1 + i))
            if y0 < -0.04 and 60 < abs(phi) < 135 and -0.12 < y < 0.24:
                lift = max(lift, 0.062)  # ears stay covered
            if y0 < -0.04 and 40 < abs(phi) < 90 and y > 0.0:
                lift = max(lift, 0.055)
            if part is not None:
                lift *= 1 - 0.6 * hb.g2(phi - part, 9) * hb.g2(y - 0.55, 0.2)
            yy = max(y, -0.04) if y0 < -0.04 else y  # hanging hair keeps the head's width
            p = hang(skull_pt(yy, phi, lift), y, phi, flare, wave)
            q = hang(skull_pt(yy, phi, 0.004), y, phi, flare, wave)
            if j == rows - 1:
                p, q = Vector((0, 0.592 + th * 0.8, 0.04)), Vector((0, 0.58, 0.04))
                p.x, p.z = 0.012 * math.sin(rp), 0.04 - 0.012 * math.cos(rp)
            else:
                p.y += th * max(0.0, (y - 0.35) / 0.24)
            co.append(p)
            ci.append(q)
        outer.append(co)
        inner.append(ci)
    shell(g, outer, inner, mat)


def strands(g, hem, n, r, lift, flare=0.0, wave=0.0, sweep_deg=0.0, top=0.585, tail=0.06, mat=hb.HAIR,
            span=(-180, 180)):
    """Tapered flat locks lying on the cap from near the crown to past the hairline; deterministic jitter."""
    for i in range(n):
        j1, j2 = math.sin(i * 12.9898), math.sin(i * 4.1414 + 1.0)
        end_phi = span[0] + (span[1] - span[0]) * (i + 0.5) / n + 5 * j1
        y1 = interp(hem, abs((end_phi + 180) % 360 - 180))
        face = abs((end_phi + 180) % 360 - 180) < 62
        y1 -= 0.0 if face else tail * (0.5 + 0.8 * abs(j2))
        pts, steps = [], 6
        for k in range(steps):
            t = k / (steps - 1)
            phi = end_phi - sweep_deg * (1 - t)
            y = top + (y1 - top) * t ** (1.25 if y1 > -0.3 else 1.0)
            yy = max(y, -0.04) if y1 < -0.04 else y
            gap = lift * (0.75 + 0.45 * math.sin(math.pi * t) + 0.25 * j2)
            if y1 < -0.04 and 45 < abs(phi) < 135 and y < 0.24:
                gap = max(gap, 0.07)
            pts.append(hang(skull_pt(yy, phi, gap), y, phi, flare, wave))
        a = math.radians(end_phi - sweep_deg * 0.5)
        rr = r * (1 + 0.25 * j1)
        hb.sweep(g, pts, [rr * 0.35, rr * 0.9, rr * 1.1, rr * 1.05, rr * 0.8, rr * 0.25], mat, segs=5, flat=0.42,
                 flat_axis=(math.sin(a), 0.0, -math.cos(a)))


def braid(g, pts, r, mat=hb.HAIR, knots=15):
    """A plaited strand: overlapping beads alternating left and right along the path."""
    pts = [Vector(p) for p in pts]
    path = [(y[0], y[1], y[2]) for y in hb._catmull([tuple(p) for p in pts], 4)]
    for k in range(knots):
        t = k / (knots - 1) * (len(path) - 1)
        i = min(int(t), len(path) - 2)
        p = Vector(path[i]).lerp(Vector(path[i + 1]), t - i)
        s = r * (1 - 0.4 * k / knots)
        orc.ellipsoid(g, p + Vector((s * 0.35 * (-1) ** k, 0, 0)), (s * 0.9, s * 1.5, s * 0.85), mat,
                      rot=(0, 0, 38 * (-1) ** k), u=7, v=4)
    end = Vector(path[-1])
    orc.ellipsoid(g, end + Vector((0, -r * 0.6, 0)), (r * 0.55, r * 0.35, r * 0.55), hb.LEATHER, u=8, v=3)
    hb.sweep(g, [end + Vector((0, -r * 0.7, 0)), end + Vector((0, -r * 1.9, 0.01))], [r * 0.5, 0.008], mat, segs=6)


def locks(g, side, y0, y1, r, x=0.40, z=-0.14, mat=hb.HAIR):
    """Face-framing lock hanging in front of the ear."""
    hb.sweep(g, [(x * side, y0, z - 0.14), ((x + 0.09) * side, (y0 + y1) / 2, z - 0.10),
                 ((x + 0.02) * side, y1, z - 0.06)], [r * 0.6, r, 0.008], mat, segs=7, flat=0.5,
             flat_axis=(1, 0, 0))


# hairline keys: (degrees from the face, y)
SHORT = [(0, 0.385), (35, 0.36), (55, 0.27), (75, 0.20), (95, 0.19), (120, 0.0), (150, -0.17), (180, -0.20)]
OPEN = [(0, 0.39), (35, 0.33), (55, 0.20), (75, -0.02), (95, -0.14), (130, -0.22), (180, -0.24)]


def long_hem(low, start=55):
    return [(0, 0.39), (32, 0.34), (start, 0.18), (start + 16, low * 0.6), (95, low * 0.9), (130, low), (180, low)]


def hair_long(g):
    hem = long_hem(-0.88)
    cap(g, hem, th=0.052, rows=11, flare=0.12, part=0, groove=0.3)
    strands(g, hem, 17, 0.095, 0.072, flare=0.13, wave=0.025, tail=0.10)


def hair_wavy(g):
    hem = long_hem(-0.78)
    cap(g, hem, th=0.065, rows=11, flare=0.28, wave=0.08, groove=0.35, part=-28, top=0.03)
    strands(g, hem, 15, 0.10, 0.092, flare=0.30, wave=0.11, sweep_deg=14, tail=0.11)


def hair_bob(g):
    hem = long_hem(-0.34, 46)
    cap(g, hem, th=0.065, rows=10, flare=0.28, part=25, top=0.02)
    strands(g, hem, 17, 0.085, 0.082, flare=0.30, tail=0.05)
    hb.sweep(g, [(x, y, -0.53 + 0.10 * (x / 0.4) ** 2) for x, y in
                 ((-0.40, 0.30), (-0.2, 0.355), (0.0, 0.37), (0.2, 0.41), (0.36, 0.40))],
             [0.015, 0.042, 0.048, 0.038, 0.012], hb.HAIR, segs=7, flat=0.45, flat_axis=(0, 0, 1))


def hair_bun(g):
    cap(g, OPEN, th=0.036, part=0, groove=0.35)
    strands(g, OPEN, 12, 0.07, 0.042, sweep_deg=24, tail=0.0, span=(50, 310))
    orc.ellipsoid(g, (0, 0.20, 0.64), (0.22, 0.21, 0.17), hb.HAIR, u=14, v=8)
    hb.sweep(g, [(0.19 * math.cos(a), 0.20 + 0.18 * math.sin(a), 0.69) for a in (TAU * i / 14 for i in range(14))],
             0.05, hb.HAIR, segs=6, closed=True)
    for s in (1, -1):
        locks(g, s, 0.33, -0.22, 0.04)


def hair_ponytail(g):
    cap(g, OPEN, th=0.038, top=0.035, groove=0.35)
    strands(g, OPEN, 14, 0.07, 0.045, sweep_deg=30, tail=0.0)
    hb.sweep(g, [(0, 0.34, 0.50), (0, 0.40, 0.72), (0, 0.14, 0.80), (0, -0.24, 0.72), (0.03, -0.62, 0.70)],
             [0.10, 0.16, 0.17, 0.12, 0.008], hb.HAIR, segs=12)
    for dx, dz, r in ((-0.11, 0.05, 0.085), (0.11, 0.06, 0.09), (0.0, 0.13, 0.08)):
        hb.sweep(g, [(dx * 0.4, 0.37, 0.62 + dz * 0.3), (dx, 0.16, 0.80 + dz), (dx * 1.3, -0.24, 0.72 + dz),
                     (dx * 0.9, -0.55 - dz, 0.66 + dz)], [0.05, r, r * 0.8, 0.004], hb.HAIR, segs=6)
    orc.ellipsoid(g, (0, 0.36, 0.57), (0.10, 0.10, 0.07), hb.LEATHER, u=10, v=5)


def hair_braids(g):
    cap(g, OPEN, th=0.036, part=0, groove=0.35, rows=7)
    strands(g, OPEN, 8, 0.065, 0.040, sweep_deg=22, tail=0.0, span=(48, 312))
    for s in (1, -1):
        braid(g, [(0.40 * s, -0.04, 0.24), (0.43 * s, -0.34, 0.08), (0.36 * s, -0.62, -0.20),
                  (0.30 * s, -0.94, -0.36)], 0.095, knots=12)


def hair_crown_braid(g):
    cap(g, OPEN, th=0.032, rows=7, groove=0.4)
    strands(g, OPEN, 6, 0.055, 0.034, sweep_deg=40, tail=0.0, span=(60, 300))
    ring = [skull_pt(0.34 + 0.10 * math.cos(math.radians(p)), p, 0.075) for p in range(-180, 180, 12)]
    for i, p in enumerate(ring):
        orc.ellipsoid(g, p, (0.078, 0.048, 0.078), hb.HAIR, rot=(0, 0, 34 * (-1) ** i), u=7, v=4)
    orc.ellipsoid(g, (0, 0.02, 0.56), (0.26, 0.19, 0.14), hb.HAIR, u=12, v=7)


def hair_pixie(g):
    cap(g, SHORT, th=0.045, top=0.04, part=-32, groove=0.35)
    strands(g, SHORT, 18, 0.07, 0.058, sweep_deg=-36, tail=0.05)
    hb.sweep(g, [(-0.26, 0.45, -0.46), (0.02, 0.42, -0.54), (0.24, 0.34, -0.52), (0.37, 0.22, -0.43)],
             [0.035, 0.065, 0.048, 0.008], hb.HAIR, segs=8, flat=0.45, flat_axis=(0, 0, 1))


def hair_crop(g):
    cap(g, SHORT, th=0.026, groove=0.35)
    strands(g, SHORT, 22, 0.052, 0.030, sweep_deg=28, tail=0.0)


def hair_buzz(g):
    cap(g, SHORT, th=0.012, groove=0.0)


def hair_side_part(g):
    cap(g, SHORT, th=0.040, part=-34, top=0.06, groove=0.3)
    strands(g, SHORT, 17, 0.07, 0.052, sweep_deg=-50, tail=0.02)


def hair_swept(g):
    hem = [(0, 0.40), (40, 0.34), (70, 0.17), (95, 0.14), (125, -0.20), (180, -0.34)]
    cap(g, hem, th=0.048, top=0.08, groove=0.4, rows=11)
    strands(g, hem, 18, 0.075, 0.066, sweep_deg=20, tail=0.07)


def hair_curly(g):
    cap(g, SHORT, th=0.04, curl=0.04, segs=36, rows=9, groove=0.0, top=0.03)
    for i in range(40):  # ringlet clumps on a spiral over the crown
        phi = (i * 137.5) % 360 - 180
        y0 = interp(SHORT, abs(phi)) + 0.02
        y = y0 + (0.57 - y0) * (((i * 0.618) % 1.0) ** 0.8)
        p = skull_pt(y, phi, 0.065)
        p.y += 0.05 * max(0.0, (y - 0.35) / 0.24)
        orc.ellipsoid(g, p, (0.072, 0.06, 0.072), hb.HAIR, rot=(20, 0, 30 * (-1) ** i), u=6, v=4)


def hair_shoulder(g):
    hem = long_hem(-0.50, 52)
    cap(g, hem, th=0.05, rows=10, flare=0.15, wave=0.03, groove=0.35, part=0)
    strands(g, hem, 17, 0.09, 0.068, flare=0.16, wave=0.05, sweep_deg=8, tail=0.09)


def hair_horseshoe(g):
    """Bald on top: a closed-front band round the sides and back."""
    outer, inner = [], []
    for i in range(25):
        phi = 74 + (360 - 148) * i / 24
        a = phi if phi <= 180 else 360 - phi
        y0 = interp([(74, 0.11), (90, 0.17), (105, 0.10), (140, -0.17), (180, -0.20)], a)
        y1 = interp([(74, 0.17), (90, 0.29), (120, 0.29), (180, 0.31)], a)
        ys = [y0 + (y1 - y0) * j / 5 for j in range(6)]
        outer.append([skull_pt(y, phi, 0.034 if 0 < j < 5 else 0.008) for j, y in enumerate(ys)])
        inner.append([skull_pt(y, phi, 0.003) for y in ys])
    shell(g, outer, inner, hb.HAIR, closed=False)


def hair_topknot(g):
    cap(g, [(0, 0.40), (40, 0.36), (60, 0.30), (95, 0.28), (130, 0.05), (180, -0.12)], th=0.04)
    orc.ellipsoid(g, (0, 0.66, 0.16), (0.15, 0.13, 0.15), hb.HAIR, u=12, v=7)
    orc.ellipsoid(g, (0, 0.60, 0.13), (0.11, 0.05, 0.11), hb.LEATHER, u=12, v=4)


# --------------------------------------------------------------------------- beards
def chin_pt(y, phi, gap, length):
    """Like skull_pt, continued below the chin for hanging beards."""
    if y >= -0.375:
        return skull_pt(y, phi, gap)
    t = min(1.0, (-0.375 - y) / (length + 0.07))
    p = skull_pt(-0.33, phi, gap)
    k = 1 - 0.72 * t * t
    return Vector((p.x * k, y, -0.10 + (p.z + 0.10) * (1 - 0.35 * t * t) - 0.04 * math.sin(math.pi * t)))


def beard(g, length, th, wide=100, moustache=0.03, mat=hb.HAIR, forked=False):
    outer, inner = [], []
    segs, rows = 30, 10
    for i in range(segs + 1):
        phi = -wide + 2 * wide * i / segs
        a = abs(phi)
        rp = math.radians(phi)
        top = interp([(0, -0.228), (18, -0.222), (34, -0.16), (55, -0.13), (75, -0.09), (90, 0.05),
                      (100, 0.12)], a)
        low = interp([(0, -0.40 - length), (22, -0.40 - length * 0.85), (45, -0.41 - length * 0.4),
                      (65, -0.385 - length * 0.08), (90, -0.17), (100, 0.04)], a)
        if forked and a < 12:
            low += length * 0.45
        low += min(0.045, 0.012 + 0.12 * length) * (math.sin(rp * 13) + 0.6 * math.sin(rp * 29))
        low = min(low, top - 0.03)
        side = min(1.0, 0.15 + (wide - a) / 30)  # thins out towards the sideburns
        co, ci = [], []
        for j in range(rows):
            t = j / (rows - 1)
            y = low + (top - low) * t
            fade = min(1.0, 0.04 + (top - y) / 0.17) * side * (0.35 if j == 0 else 1.0)
            tuft = 1 + 0.35 * math.sin(rp * 17 + t * 4) + 0.2 * math.sin(rp * 31 - t * 9)
            p = hb.skull_deform(chin_pt(y, phi, 0.002 + th * fade * tuft, length))
            q = hb.skull_deform(chin_pt(y, phi, -0.006, length))
            if y < -0.375:
                q.z += 0.11 * min(1.0, (-0.375 - y) / 0.2)
                q.x *= 0.8
            co.append(p)
            ci.append(q)
        outer.append(co)
        inner.append(ci)
    shell(g, outer, inner, mat, closed=False)
    if moustache:
        z = -0.478
        for s in (1, -1):
            hb.sweep(g, [(0.005 * s, -0.128, z - 0.012), (0.095 * s, -0.138, z - 0.004), (0.165 * s, -0.19, z + 0.03),
                         (0.205 * s, -0.19 - moustache * 3, z + 0.075)],
                     [moustache * 0.9, moustache, moustache * 0.75, 0.005], mat, segs=7, flat=0.75)


# Worn under open hats and headscarves instead of the chosen style: no crown, so nothing pokes through.
def under_band(g, hem, flare=0.0):
    """Closed band round the sides and back from the hat line (y 0.31) down to the hem."""
    outer, inner, n, rows = [], [], 29, 8
    for i in range(n):
        phi = 70 + 220 * i / (n - 1)
        a = phi if phi <= 180 else 360 - phi
        y0 = interp(hem, a)
        if y0 < -0.3:
            y0 += 0.04 * math.sin(math.radians(phi) * 11)
        y1 = interp([(70, 0.24), (80, 0.31), (180, 0.31)], a)
        co, ci = [], []
        for j in range(rows):
            y = y0 + (y1 - y0) * j / (rows - 1)
            lift = 0.008 if j in (0, rows - 1) else 0.028
            yy = max(y, -0.04) if y0 < -0.04 else y
            co.append(hang(skull_pt(yy, phi, lift), y, phi, flare, 0.0))
            ci.append(hang(skull_pt(yy, phi, 0.003), y, phi, flare, 0.0))
        outer.append(co)
        inner.append(ci)
    shell(g, outer, inner, hb.HAIR, closed=False)


NAPE = [(70, 0.11), (90, 0.17), (105, 0.10), (140, -0.17), (180, -0.20)]


def falls(low):
    return [(70, 0.15), (90, 0.17), (104, 0.06), (120, low * 0.75), (140, low), (180, low)]


def hang_under(g, low, flare, n):
    under_band(g, falls(low), flare)
    strands(g, falls(low), n, 0.085, 0.030, flare=flare, tail=0.09, top=-0.24, span=(140, 220))


def under_tail(g):
    under_band(g, NAPE)
    hb.sweep(g, [(0, -0.24, 0.30), (0, -0.36, 0.49), (0.02, -0.56, 0.57), (0.03, -0.82, 0.54)],
             [0.07, 0.11, 0.085, 0.008], hb.HAIR, segs=10)
    orc.ellipsoid(g, (0, -0.33, 0.45), (0.085, 0.06, 0.07), hb.LEATHER, u=10, v=5)


def under_braid(g):
    under_band(g, NAPE)
    braid(g, [(0, -0.26, 0.30), (0, -0.44, 0.53), (0, -0.70, 0.57), (0, -1.00, 0.56)], 0.095, knots=11)


HAIR_UNDER = {"under-crop": lambda g: under_band(g, NAPE), "under-long": lambda g: hang_under(g, -0.68, 0.14, 7),
              "under-bob": lambda g: hang_under(g, -0.36, 0.22, 7), "under-tail": under_tail,
              "under-braid": under_braid}
HAIR_F = {"long": hair_long, "wavy": hair_wavy, "bob": hair_bob, "bun": hair_bun, "ponytail": hair_ponytail,
          "braids": hair_braids, "crown-braid": hair_crown_braid, "pixie": hair_pixie}
HAIR_M = {"crop": hair_crop, "buzz": hair_buzz, "side-part": hair_side_part, "swept": hair_swept,
          "curly": hair_curly, "shoulder": hair_shoulder, "horseshoe": hair_horseshoe, "topknot": hair_topknot}
BEARDS = {
    "stubble-short": lambda g: beard(g, 0.0, 0.012, 98, 0.016),
    "boxed": lambda g: beard(g, 0.035, 0.038, 98, 0.028),
    "full": lambda g: beard(g, 0.17, 0.065, 100, 0.040),
    "long": lambda g: beard(g, 0.40, 0.075, 98, 0.044),
    "very-long": lambda g: beard(g, 0.66, 0.085, 96, 0.050, forked=True),
    "goatee": lambda g: beard(g, 0.09, 0.040, 36, 0.026),
    "moustache": lambda g: [hb.sweep(g, [(0.0, -0.128, -0.49), (0.11 * s, -0.142, -0.485), (0.20 * s, -0.215, -0.43),
                                         (0.23 * s, -0.30, -0.39)], [0.04, 0.045, 0.028, 0.006], hb.HAIR, segs=8)
                            for s in (1, -1)],
}
HEAD_KINDS = ("man", "woman", "heavy-man", "heavy-woman")


def head_item(kind):
    return f"{PREFIX}Head_{kind}"


def make_items():
    items = hb.make_geos()

    def add(name, g, host, limb=False):
        size, centre = hb.recentre(g)
        items[name] = {"geo": g, "size": size, "centre": centre, "host": host, "limb": limb}

    for body in BODY_TYPES:
        for part in ("UpperTorso", "LowerTorso"):
            add(f"{PREFIX}{part}_{body}", build_torso(body, part), part, limb=True)
        for kind in LIMBS:
            for side in ("Left", "Right"):
                add(f"{PREFIX}{side}{kind}_{body}", build_limb(body, kind, side == "Right"), side + kind, limb=True)
    for kind in HEAD_KINDS:
        add(head_item(kind), build_head(kind), "Head")
    for style, fn in {**HAIR_F, **HAIR_M, **HAIR_UNDER}.items():
        g = orc.Geo()
        fn(g)
        add(f"{PREFIX}Hair_{style}", g, "Head")
    for style, fn in BEARDS.items():
        g = orc.Geo()
        fn(g)
        wide = g.copy() if hasattr(g, "copy") else orc.Geo()
        if wide is not g and not wide.verts:
            wide.verts, wide.faces, wide.mats, wide.islands = list(g.verts), g.faces, g.mats, g.islands
        wide.verts = [head_shape(v, False, True) for v in wide.verts]
        add(f"{PREFIX}Beard_{style}", g, "Head")
        add(f"{PREFIX}Beard_{style}_heavy", wide, "Head")
    items.update(hbn.make_pieces(items))  # male reference and _Belly, unchanged
    items.update(fitted_pieces(items))
    items.update(ha.make_items(items, armour_ctx()))
    items.update(hh.make_items(items, armour_ctx()))
    return items


# --------------------------------------------------------------------------- bandit pieces fitted per family
BODY_FAMILIES = ("female", "heavy-man", "heavy-woman")  # male = reference meshes (scale types), fat = _Belly
HEAD_FITS = ("woman", "heavy-man", "heavy-woman")  # man = reference meshes


def fit_name(piece, family=None, head=None):
    return f"{hbn.PREFIX}{piece}_head-{head}" if head else f"{hbn.PREFIX}{piece}_{family}"


# People-owned variants with clean layering; the bandit meshes stay as they are.
LAYERED = ("Shirt_Torn", "Tunic_Top", "Trousers_Hips", "Vest_Patched", "Coat_Upper")
# rows dense where the hem lies over the trousers
HEM_TS = [0, 0.07, 0.14, 0.21, 0.28, 0.36, 0.46, 0.56, 0.71, 0.82, 0.89, 0.945, 1.0]
SCARF = {"line": (0.33, -0.03, -0.12), "gap": 0.056, "th": 0.03, "segs": 36,
         "ts": [0, 0.13, 0.25, 0.37, 0.48, 0.58, 0.68, 0.82, 0.92, 1.0]}
CLEAR = 0.008  # studs between two cloth layers
SCARF_HEADS = ("man", *HEAD_FITS)


class Layered:
    """A body envelope that also keeps a garment's inner face CLEAR outside the layers worn under it."""

    def __init__(self, env, under, gap):
        self.env, self.under, self.extra = env, hbn.Envelope(under), CLEAR - gap
        self.cx, self.cz, self.point = env.cx, env.cz, env.point

    def radius(self, *a):
        u = self.under.radius(*a)
        return max(self.env.radius(*a), u + self.extra if u else 0.0)


def moved(g, offset):
    out = orc.Geo()
    out.verts, out.faces, out.mats, out.islands = [v + offset for v in g.verts], g.faces, g.mats, g.islands
    return out


def layered_pieces(envs, heavy):
    """piece -> geometry in its host frame, plus "under": the trousers in the UpperTorso frame."""
    table_ = hbn.pieces_table()
    lift = hb.att("LowerTorso", "WaistRigAttachment") - hb.att("UpperTorso", "WaistRigAttachment")
    hips = hbn.trousers_hips(envs["LowerTorso", False], heavy, gap=0.016, th=0.016)
    under = [moved(hips, -lift)]
    for side in ("Left", "Right"):
        hip = hb.att("LowerTorso", side + "HipRigAttachment") - hb.att(side + "UpperLeg", side + "HipRigAttachment")
        leg = table_[f"Trousers_Upper_{side}"][0](envs[side + "UpperLeg", False], heavy)
        under.append(moved(leg, hip - lift))
    chest = envs["UpperTorso", heavy]
    shirt = hbn.shirt(Layered(chest, under, 0.022), heavy, ts=HEM_TS)
    return {"Trousers_Hips": hips, "Shirt_Torn": shirt, "under": under,
            "Tunic_Top": hbn.tunic_top(Layered(chest, under, 0.030), heavy, ts=HEM_TS, low=None if heavy else -0.90),
            "Vest_Patched": hbn.vest(Layered(chest, [shirt], 0.066), heavy),
            "Coat_Upper": hbn.coat_upper(Layered(chest, [shirt], 0.072), heavy)}


def family_envs(items, family):
    """(envelopes, heavy) of one body family, the same ones the other fitted pieces use."""
    if family in ("male", "fat"):
        return hbn.envelopes(items), family == "fat"
    names = {p: f"{PREFIX}{p}_{family}" for p in orc.PARTS if p != "Head" and not p.endswith(("Hand", "Foot"))}
    return hbn.envelopes(items, names, belly=None), family.startswith("heavy")


PEOPLE = json.loads((REPO / "assets/characters/human-people.manifest.json").read_text("utf-8"))
MAX_PEOPLE_TRIS = PEOPLE["maxTriangles"]
FAMILIES = ("male", "fat", *BODY_FAMILIES)
MESH_FAMILY = {b: d["family"] for b, d in PEOPLE["bodies"].items()}  # body type -> mesh family
HEAD_KIND = {b: d["headKind"] for b, d in PEOPLE["bodies"].items()}


def folk_name(piece, family=None, head=None):
    return f"{PREFIX}Folk_{piece}_head-{head}" if head else f"{PREFIX}Folk_{piece}_{family}"


def family_names(family):
    names = {p: "Human_" + p for p in orc.PARTS}
    if family in BODY_FAMILIES:
        names.update({p: f"{PREFIX}{p}_{family}" for p in orc.PARTS if p != "Head" and not p.endswith(("Hand", "Foot"))})
    return names


def folk_pieces(items, add):
    for family in FAMILIES:
        envs, heavy = family_envs(items, family)
        cenv = ho.cloak_env(items, family_names(family))
        senv = ho.skirt_env(items, family_names(family))
        for piece, (g, host) in ho.body_pieces(envs, heavy, cenv, senv, Layered).items():
            add(folk_name(piece, family), g, host)
    for kind in SCARF_HEADS:
        head = "Human_Head" if kind == "man" else head_item(kind)
        env = hbn.envelopes(items, {"Head": head}, belly=None)["Head", False]
        for piece, g in ho.head_pieces(env).items():
            add(folk_name(piece, head=kind), g, "Head")


def folk_fits():
    """Piece names of ho.body_pieces and ho.head_pieces."""
    names = ["Horse_Tunic", "Horse_Coat", "Horse_Belt", "Horse_Mantle", "Horse_Wraps_Left", "Horse_Wraps_Right",
             "Stone_Coat", "Stone_Skirt", "Stone_Sash", "Stone_Mantle", "Village_Smock", "Village_Skirt",
             "Village_Apron", "Village_Bib", "Ranger_Jerkin", "Ranger_Skirt", "Ranger_Belt", "Ranger_Mantle",
             "Ranger_Cloak"]
    for s in ("Left", "Right"):
        names += [f"{c}_Panel_{s}" for c in ("Horse", "Stone", "Village")] + [f"Village_Hem_{s}"]
        names += [f"{c}_Cap_{s}" for c in ("Horse", "Stone", "Ranger")]
    for c in ho.SLEEVES:
        names.append(c + "_Hips")
        for s in ("Left", "Right"):
            names += [f"{c}_{k}_{s}" for k in ("Sleeve_Upper", "Sleeve_Lower", "Leg", "Shin", "Boot", "Foot")]
    return names, ["Village_Hood", "Ranger_Hood"]


class KnownFlaws:
    """Measured over-limit counts the manifest's `knownFlaws` (the only list) waives, each up to its ceiling.
    A case above its ceiling, a listed case back within the normal limit and a listed case never measured fail."""

    def __init__(self, entries):
        self.entries = {(e["body"], e["garment"], e["pose"], e["measure"]): e["ceiling"] for e in entries}
        self.unseen, self.waived = set(self.entries), []
        self.errors = ["knownFlaws lists a case twice"] if len(self.entries) != len(entries) else []

    def gate(self, errors, case, value, limit, message):
        self.unseen.discard(case)
        ceiling = self.entries.get(case)
        if ceiling is None:
            if value > limit:
                errors.append(message)
        elif value > ceiling:
            errors.append(f"{message}: above the known-flaw ceiling {ceiling}")
        elif value <= limit:
            errors.append(f"stale known flaw {'/'.join(case)}: {value} is within the limit {limit}")
        else:
            body, garment, pose, measure = case
            self.waived.append({"body": body, "garment": garment, "pose": pose, "measure": measure,
                                "measured": value, "ceiling": ceiling, "limit": limit})

    def finish(self):
        return self.errors + [f"known flaw {'/'.join(c)} matches no measured case" for c in sorted(self.unseen)]


def qa_panels(items, family, body, swaps, poses, errors, report, flaws):
    """Thigh panels against the own shin and the other leg, and the hip seam; each with a counter-check."""
    skin = [family_names(family)[p] for p in ("LowerTorso", "LeftUpperLeg", "RightUpperLeg")]
    belly = ["Human_Belly_Shell"] if family == "fat" else []
    for c, panels in (("Horse", "Horse_Panel"), ("Stone", "Stone_Panel"), ("Village", "Village_Panel"),
                      ("Village", "Village_Hem"), ("Ranger", None)):
        key = f"{body}/{panels or c}"
        trousers = [folk_name(f"{c}_Hips", family)]
        trousers += [folk_name(f"{c}_{k}_{s}", family) for k in ("Leg", "Shin") for s in ("Left", "Right")]
        band = folk_name({"Horse": "Horse_Coat"}.get(c, c + "_Skirt"), family)
        halves = [folk_name(f"{panels}_{s}", family) for s in ("Left", "Right")] if panels else []
        coat = [band, *halves] + ([folk_name("Village_Apron", family)] if panels == "Village_Hem" else [])
        row = {}
        for label, pose in poses.items():
            placed, cf = hb.assemble(items, table(body), swaps=swaps, addons=[*trousers, *coat, *belly], pose=pose)
            res = {}
            for s, o in (("Left", "Right"), ("Right", "Left")) if panels else ():
                name = folk_name(f"{panels}_{s}", family)
                own = {folk_name(f"{c}_Shin_{s}", family)}
                other = {folk_name(f"{c}_{k}_{o}", family) for k in ("Leg", "Shin")}
                for what, limbs in (("shin", own), ("other", other)):
                    n = ho.limbs_through(items, placed, cf, name, limbs, part="LowerTorso")
                    res[f"{what}{s}"] = n
                    flaws.gate(errors, (body, panels, label, what + s), n, ho.PANEL_LIMIT,
                               f"{key} {s}: {n} {what} vertices through ({label})")
                if label == "standing":
                    for what, limbs in (("shin", own), ("other", other)):
                        n = ho.limbs_through(items, placed, cf, name, limbs, shrink=0.1, part="LowerTorso",
                                             long=4.0, # the front-only apron is turned towards the leg it has to catch
                                             turn=math.pi if what == "other" else 0.0 if panels != "Village_Hem"
                                             else math.pi / 2 if s == "Left" else -math.pi / 2)
                        report["nonVacuity"][f"panel {what} {key} {s}"] = n
                        if n <= ho.PANEL_LIMIT:
                            errors.append(f"{key} {s}: {what} check vacuous ({n})")
            if panels != "Village_Hem":  # the apron is open at the back by design
                low = -0.36 if panels else -0.30
                if label == "standing":
                    res["seam"] = ho.hip_rays(items, placed, cf, coat, trousers, low, 0.12)
                    bare = ho.hip_rays(items, placed, cf, [], trousers, low, 0.12)
                else:
                    cloth = [*trousers, *coat]
                    res["seam"] = ho.hip_rays(items, placed, cf, cloth, skin, low, 0.12)
                    bare = ho.hip_rays(items, placed, cf, [], skin, low, 0.12)
                flaws.gate(errors, (body, panels or c, label, "seam"), res["seam"], ho.SEAM_LIMIT,
                           f"{key}: hip seam open, {res['seam']} rays ({label})")
                if bare <= ho.SEAM_LIMIT:
                    errors.append(f"{key}: hip seam check vacuous ({bare}, {label})")
            row[label] = res
        report["panels"][key] = row


WAIST_BAND = (-0.2, 0.3)  # studs around the waist joint: up to well inside the top
WAIST_ROWS = 51


def raised_hems(items, names):
    """Counter-check: the same pieces with the torso part ending higher and the hip part lower."""
    out = dict(items)
    for name in names:
        host, g = items[name]["host"], items[name]["geo"]
        if not host.endswith("Torso"):
            continue
        ys = [v.y for v in g.verts]
        lo, hi = (min(ys) + 0.5, max(ys)) if host == "UpperTorso" else (min(ys), max(ys) - 0.25)
        short = moved(g, Vector((0, 0, 0)))
        short.verts = [Vector((v.x, min(hi, max(lo, v.y)), v.z)) for v in g.verts]
        out[name] = {**items[name], "geo": short}
    return out


def qa_waist(items, family, body, swaps, poses, errors, report):
    """No bare skin between a culture's top and its legwear; belts, sashes, mantles and cloaks do not count."""
    def meshes(slot, option):
        return [folk_name(p.removeprefix("Folk_"), family) for p in PEOPLE[slot][option]["pieces"]
                if not p.endswith("Mantle")]

    names = family_names(family)
    skin = [names[p] for p in ("LowerTorso", "UpperTorso", "LeftUpperLeg", "RightUpperLeg")]
    belly = ["Human_Belly_Shell"] if family == "fat" else []
    lower = items[names["LowerTorso"]]
    waist = (hb.att("LowerTorso", "WaistRigAttachment").y - lower["centre"].y) * hb.BODY_TYPES[table(body)]["LowerTorso"][1]
    low, high = (waist + d for d in WAIST_BAND)
    for culture, group in PEOPLE["cultureGroups"].items():
        slots = group.get("slots") or {}
        for top, legs in itertools.product(slots.get("top", ()), slots.get("legwear", ())):
            key = f"{body}/{top}+{legs}"
            upper, cloth = meshes("top", top), meshes("top", top) + meshes("legwear", legs)
            row = {}
            for label, pose in poses.items():
                if label == "raised":
                    continue
                placed, cf = hb.assemble(items, table(body), swaps=swaps, addons=[*cloth, *belly], pose=pose)
                row[label] = ho.hip_rays(items, placed, cf, cloth, [*skin, *belly], low, high, WAIST_ROWS)
                if label == "standing":
                    if row[label] > 0:
                        errors.append(f"{key}: bare skin at the waist ({row[label]} rays)")
                    short = raised_hems(items, upper)
                    placed, cf = hb.assemble(short, table(body), swaps=swaps, addons=[*cloth, *belly], pose=pose)
                    n = ho.hip_rays(short, placed, cf, cloth, [*skin, *belly], low, high, WAIST_ROWS)
                    report["nonVacuity"][f"waist {key}"] = n
                    if n == 0:
                        errors.append(f"{key}: waist check vacuous")
            report["waist"][key] = row


def torso_frame(items, name, body, swaps):
    """Piece `name` as worn by the scaled body, in the UpperTorso reference part frame."""
    placed, cf = hb.assemble(items, table(body), swaps=swaps, addons=[name])
    torso = placed[orc.PARTS.index("UpperTorso")][0]
    s = hb.BODY_TYPES[table(body)]["UpperTorso"]
    centre = Vector(tuple(items[torso]["centre"][i] * s[i] for i in range(3)))
    _n, m, verts, _s = placed[-1]
    to_torso = cf["UpperTorso"].inverted() @ m
    out = orc.Geo()
    src = items[name]["geo"]
    out.verts = [to_torso @ v + centre for v in verts]
    out.faces, out.mats, out.islands = src.faces, src.mats, src.islands
    return out


def qa_folk(items, objs):
    """Budgets, cloak and hem height, limbs through the cloak in poses, layering; each with a counter-check."""
    errors, report = [], {"cloak": {}, "hem": {}, "layers": {}, "panels": {}, "waist": {},
                  "nonVacuity": {}, "maxPiece": 0}
    for name, item in items.items():
        if "Folk_" not in name:
            continue
        r = cc.qa_mesh(objs[name], max_tris=ho.MAX_HEAD_TRIS if item["host"] == "Head" else ho.MAX_TRIS)
        errors += [f"{name}: {e}" for e in r["errors"]]
        report["maxPiece"] = max(report["maxPiece"], r["triangles"])
    poses = {"standing": None, "bent": orc.BENT_POSE, "raised": hb.RAISED_POSE, "stride": ho.STRIDE_POSE}
    flaws = KnownFlaws(PEOPLE["knownFlaws"])
    for body, family in MESH_FAMILY.items():
        scale = hb.BODY_TYPES[table(body)]
        swaps = [head_item(HEAD_KIND[body])]
        if family in BODY_FAMILIES:
            swaps += [n for n in family_names(family).values() if n.startswith(PREFIX)]
        for c in ("Ranger",):
            cloak = folk_name(c + "_Cloak", family)
            worn = [folk_name(f"{c}_{k}_{s}", family) for k in ("Sleeve_Upper", "Sleeve_Lower", "Cap", "Leg", "Shin")
                    for s in ("Left", "Right")]
            addons = [cloak, *worn] + (["Human_Belly_Shell"] if family == "fat" else [])
            legs = {n for n in worn if items[n]["host"].endswith("Leg")}
            row = {}
            for label, pose in poses.items():
                placed, cf = hb.assemble(items, table(body), swaps=swaps, addons=addons, pose=pose)
                leg = ho.limbs_through(items, placed, cf, cloak, legs)
                arm = ho.limbs_through(items, placed, cf, cloak, set(worn) - legs)
                row[label] = {"legs": leg, "arms": arm}
                if leg > ho.CLOAK_LEG_LIMIT:
                    errors.append(f"{body}/{c} cloak: {leg} leg vertices through ({label})")
                if arm > (ho.CLOAK_ARM_LIMIT if pose else 0):
                    errors.append(f"{body}/{c} cloak: {arm} arm vertices through ({label})")
                if label == "stride":
                    # counter-checks: a cloak pressed into the body must catch legs, one turned to a side the arms
                    shrunk = ho.limbs_through(items, placed, cf, cloak, legs, shrink=0.2)
                    turned = ho.limbs_through(items, placed, cf, cloak, set(worn) - legs, shrink=0.2,
                                              turn=math.pi / 2)
                    report["nonVacuity"][f"limbs {body}/{c}"] = {"legs": shrunk, "arms": turned}
                    if shrunk <= ho.CLOAK_LEG_LIMIT or turned <= ho.CLOAK_ARM_LIMIT:
                        errors.append(f"{body}/{c}: cloak limb check vacuous (legs {shrunk}, arms {turned})")
            report["cloak"][f"{body}/{c}"] = row
        hems = ["Ranger_Cloak", "Horse_Coat", "Stone_Skirt", "Village_Skirt", "Ranger_Skirt"]
        hems += [f"{c}_{s}" for c in ("Horse_Panel", "Stone_Panel", "Village_Panel", "Village_Hem")
                 for s in ("Left", "Right")]
        for piece in hems:
            placed, cf = hb.assemble(items, table(body), swaps=swaps, addons=[folk_name(piece, family)])
            _n, m, verts, _s = placed[-1]
            ys = [(m @ v).y for v in verts]
            shin = placed[orc.PARTS.index("LeftUpperLeg")][0]
            knee = (cf["LeftUpperLeg"] @ hb.pivot_of(items, shin, "LeftKneeRigAttachment", scale)).y
            low = min(ys) - knee
            longer = max(ys) + (min(ys) - max(ys)) * 3.0 - knee
            report["hem"][f"{body}/{piece}"] = round(low, 3)
            report["nonVacuity"][f"longer {body}/{piece}"] = round(longer, 3)
            if low < 0:
                errors.append(f"{body}/{piece}: hem {low:.2f} below the knee")
            if longer >= 0:
                errors.append(f"{body}/{piece}: hem check vacuous")
        qa_panels(items, family, body, swaps, poses, errors, report, flaws)
        qa_waist(items, family, body, swaps, poses, errors, report)
        def worn(piece):
            return torso_frame(items, folk_name(piece, family), body, swaps)

        sy = scale["UpperTorso"][1]
        for c, upper in (("Horse", "Horse_Tunic"), ("Stone", "Stone_Coat"), ("Village", "Village_Smock"),
                         ("Ranger", "Ranger_Jerkin")):
            g = worn(upper)
            under = [worn(c + "_Hips")]
            lo = min(v.y for v in g.verts)
            worst = layer_rays(under, g, lo, 0.4 * sy)
            shrunk = layer_rays(under, g, lo, 0.4 * sy, shrink=0.88)
            report["layers"][f"{body}/{upper}"] = worst
            report["nonVacuity"][f"layer {body}/{upper}"] = shrunk
            if worst > LAYER_LIMIT:
                errors.append(f"{body}/{upper}: trousers cut through ({worst} rays)")
            if max(v.y for v in under[0].verts) > lo + 0.02 and shrunk <= LAYER_LIMIT:
                errors.append(f"{body}/{upper}: layer check vacuous ({shrunk} rays)")
        for c, upper in (("Ranger", "Ranger_Jerkin"),):
            g, under = worn(c + "_Cloak"), worn(upper)
            worst = layer_rays([under], g, -0.6 * sy, 0.7 * sy)
            shrunk = layer_rays([under], g, -0.6 * sy, 0.7 * sy, shrink=0.8)
            report["layers"][f"{body}/{c}_Cloak"] = worst
            report["nonVacuity"][f"layer {body}/{c}_Cloak"] = shrunk
            if worst > LAYER_LIMIT:
                errors.append(f"{body}/{c}_Cloak: {upper} cuts through ({worst} rays)")
            if shrunk <= LAYER_LIMIT:
                errors.append(f"{body}/{c}_Cloak: layer check vacuous ({shrunk} rays)")
    errors += flaws.finish()
    report["knownFlaws"] = flaws.waived
    report["errors"] = errors
    return report


def fitted_pieces(items):
    out = {}

    def add(name, g, host):
        size, centre = hb.recentre(g)
        out[name] = {"geo": g, "size": size, "centre": centre, "host": host}

    table_ = hbn.pieces_table()
    for family in ("male", "fat", *BODY_FAMILIES):
        envs, heavy = family_envs(items, family)  # heavy: belly in the torso, lower hems and belt line
        own = layered_pieces(envs, heavy)
        for piece, (fn, host, _belly) in table_.items():
            if host == "Head":
                continue
            if piece in LAYERED:
                add(fit_name(piece, family), own[piece], host)
            elif family in BODY_FAMILIES:
                add(fit_name(piece, family), fn(envs[host, False], heavy), host)
    for kind in SCARF_HEADS:
        head = "Human_Head" if kind == "man" else head_item(kind)
        env = hbn.envelopes(items, {"Head": head}, belly=None)["Head", False]
        add(fit_name("Headscarf", head=kind), hbn.headscarf(env, False, **SCARF), "Head")
        for piece, (fn, host, _belly) in table_.items():
            if host == "Head" and piece != "Headscarf" and kind != "man":
                add(fit_name(piece, head=kind), fn(env, False), host)
    folk_pieces(items, add)
    return out


def fits():
    """(body family -> piece -> mesh, head kind -> head piece -> mesh)."""
    table_ = hbn.pieces_table()
    body = {p: v for p, v in table_.items() if v[1] != "Head"}
    out = {"male": {p: hbn.PREFIX + p for p in body},
           "fat": {p: hbn.PREFIX + p + ("_Belly" if v[2] else "") for p, v in body.items()}}
    for family in BODY_FAMILIES:
        out[family] = {p: fit_name(p, family) for p in body}
    for family in ("male", "fat"):
        out[family].update({p: fit_name(p, family) for p in LAYERED})
    heads = {"man": {p: hbn.PREFIX + p for p, v in table_.items() if v[1] == "Head"}}
    for kind in HEAD_FITS:
        heads[kind] = {p: fit_name(p, head=kind) for p, v in table_.items() if v[1] == "Head"}
    heads["man"]["Headscarf"] = fit_name("Headscarf", head="man")
    for family in out:
        out[family].update(ha.body_fit(family))
    for kind in heads:
        heads[kind].update(ha.head_fit(kind))
    body_names, head_names = folk_fits()
    for family in FAMILIES:
        out[family].update({f"Folk_{p}": folk_name(p, family) for p in body_names})
    for kind in heads:
        heads[kind].update({f"Folk_{p}": folk_name(p, head=kind) for p in head_names})
    return out, heads


UNDERLAYER = ("Shirt_Torn", "Sleeve_Upper_Left", "Sleeve_Upper_Right", "Sleeve_Lower_Left", "Trousers_Hips",
              *hbn.LEGS, *hbn.SHINS)


STYLE_SLOTS = ("headgear", "armour", "pelvis", "pauldrons", "bracers", "gloves", "kneeguards", "shins")
DEFAULT_STYLE = "steel"


def style_options(style):
    """(slot, option definition) of one armour style: the armour slots default to steel; elsewhere (sabatons) only an
    option that names the style has one."""
    for slot in (*STYLE_SLOTS, "footwear"):
        for option, d in PEOPLE[slot].items():
            if option != "none" and isinstance(d, dict):
                if d.get("style", DEFAULT_STYLE if slot in STYLE_SLOTS else None) == style:
                    yield slot, d


def style_pieces(style, headgear=False):
    """The fit pieces of one style: its helmets, or everything else."""
    return [p for slot, d in style_options(style) if (slot == "headgear") == headgear for p in d.get("pieces", [])]


HELMETS = style_pieces(DEFAULT_STYLE, headgear=True)


def style_meshes(style):
    body_fit, head_fit = fits()
    body, helms = style_pieces(style), style_pieces(style, headgear=True)
    families = PEOPLE["armourStyles"][style]["families"]
    return {*(body_fit[f][p] for f in families for p in body), *(head_fit[k][p] for k in HEAD_KINDS for p in helms)}


def armour_ctx(style=DEFAULT_STYLE):
    """What human_armour needs to know about this kit, for one armour style."""
    return {"fits": fits()[0], "names": family_names, "head_item": head_item, "bodies": MESH_FAMILY,
            "table": table, "beards": beard_meshes, "style": PEOPLE["armourStyles"][style],
            "styleMeshes": style_meshes(style),
            "allStyleMeshes": set().union(*(style_meshes(s) for s in PEOPLE["armourStyles"])),
            "loadout": lambda body, helmets=None: armoured(
                body, style_pieces(style, headgear=True) if helmets is None else helmets, style),
            # styles the manifest rejects with this style's pieces
            "rejectedBeards": {r.removeprefix("beard.") for _s, d in style_options(style) for r in d.get("rejects", [])
                               if r.startswith("beard.")},
            "poses": {"standing": None, "bent": orc.BENT_POSE, "raised": hb.RAISED_POSE, "stride": ho.STRIDE_POSE}}


def armour_key(style):
    """Key of one style's QA report under fitQa; the steel report keeps the plain one."""
    return "armour" if style == DEFAULT_STYLE else f"armour_{style}"


def qa_chest_only(items, objs):
    """Counter-check of the per-style plumbing on an in-memory style of the steel cuirasses alone, without pairs (never
    exported): it must pass, and an undeclared or wrong chest kind must be reported."""
    base = armour_ctx()
    meshes = {n for n in base["styleMeshes"] if ha.kind_of(n) == "Chest"}

    def loadout(body, helmets=None):
        swaps, under, armour = base["loadout"](body, helmets)
        return swaps, under, [m for m in armour if m in meshes]

    style = {**base["style"], "pairs": [], "chest": "Chest"}
    ctx = {**base, "style": style, "styleMeshes": meshes, "loadout": loadout,
           "rejectedBeards": {r.removeprefix("beard.") for r in PEOPLE["armour"]["steel_cuirass"]["rejects"]
                              if r.startswith("beard.")}}
    good = ha.qa(items, objs, ctx)
    errors = [f"chest-only style: {e}" for e in good["errors"]]
    if not good["beards"]:
        errors.append("chest-only style: beards unchecked")
    worst_poke(good)  # most kinds are missing: the summary must cope
    found = {"errors": len(good["errors"])}
    for label, changed, text in (
            ("chest kind undeclared", {k: v for k, v in style.items() if k != "chest"},
             "no chest kind declared for UpperTorso meshes of kind Chest"),
            ("chest kind wrong", {**style, "chest": "Fauld"},
             "declared chest kind Fauld, but the UpperTorso meshes are of kind Chest")):
        found[label] = ha.qa(items, objs, {**ctx, "style": changed})["errors"].count(text)
        if not found[label]:
            errors.append(f"chest-only style: {label} not reported")
    # a style whose every mesh is of a kind without limits must end in errors, not in a crash
    unknown = ha.qa(items, objs, {**ctx, "style": {**style, "buried": {}}})["errors"]
    found["unknown kind"] = sum("unknown piece kind Chest" in e for e in unknown)
    if found["unknown kind"] != len(meshes) or "no armour mesh with a triangle count" not in unknown:
        errors.append("chest-only style: unknown piece kind not reported")
    return found, errors


def worst_poke(armour):
    """Most poking rays and its body per piece kind; kinds the style lacks are left out."""
    rows = {k: [(n, b) for b, r in armour["poke"].items() for m, n in r.items() if ha.kind_of(m) == k]
            for k in ha.BUDGET}
    return {k: max(v) for k, v in rows.items() if v}


def print_armour(tag, armour):
    print(tag, "set", armour["set"])
    worst = {}
    for body, rows in armour["buried"].items():
        for name, row in rows.items():
            for label, v in row.items():
                key = (ha.kind_of(name), label)
                worst[key] = max(worst.get(key, (0, "")), (v, body))
    print(tag, "buried worst", worst)
    print(tag, "poke worst", worst_poke(armour))
    print(tag, "nonvacuity", armour["nonVacuity"])
    pairs = {}
    for body, rows in armour["pairs"].items():
        for key, row in rows.items():
            for label, v in row.items():
                k = (key.replace(" Left", "").replace(" Right", ""), label)
                pairs[k] = max(pairs.get(k, (0, "")), (v, body))
    print(tag, "pairs worst", pairs)
    print(tag, "beards", armour["beards"])
    print(tag, "beards rejected", armour["beardsRejected"])
    if "strapGaps" in armour:
        print(tag, "strap gaps (front, back per side)", armour["strapGaps"])


def armoured(body, helmets=("Armour_Helm",), style=DEFAULT_STYLE):
    """(swaps, clothes, armour) of the full knight loadout on one body type: shirt, trousers and sleeves under the
    armour, in one style only. The gates pass every helmet at once: each is measured on its own against body, clothes
    and gorget."""
    family, kind = MESH_FAMILY[body], HEAD_KIND[body]
    if family not in PEOPLE["armourStyles"][style]["families"]:
        raise ValueError(f"armour style {style} has no {family} family")
    foreign = sorted(set(helmets) - set(style_pieces(style, headgear=True)))
    if foreign:
        raise ValueError(f"helmets of another style than {style}: {foreign}")
    pieces = set(style_pieces(style))
    body_fit, head_fit = fits()
    under = [*PEOPLE["familyAddons"].get(family, []), *(body_fit[family][p] for p in UNDERLAYER)]
    armour = [*(m for p, m in body_fit[family].items() if p in pieces), *(head_fit[kind][p] for p in helmets)]
    return bare_swaps(body), under, armour


def beard_meshes(body):
    """(mesh, style) of every beard the body type's head can wear."""
    kind = HEAD_KIND[body]
    if kind.endswith("woman"):
        return []
    return [(f"{PREFIX}Beard_{s}" + ("_heavy" if kind.startswith("heavy") else ""), s) for s in BEARDS]


# Covering outfits: together they wear every body piece.
_LEGS = (*hbn.LEGS, *hbn.SHINS, "Trousers_Hips")
OUTFITS = {
    "vest": ("Shirt_Torn", "Vest_Patched", "Belt_Rope", "Pouch_Left", *hbn.SLEEVES, "Sleeve_Lower_Left",
             "Wraps_Arm_Right", *_LEGS, *hbn.BOOTS),
    "coat": ("Shirt_Torn", "Coat_Upper", "Coat_Flaps", "Belt_Leather", "Pouch_Right", *hbn.COAT_SLEEVES, *_LEGS,
             *hbn.BOOTS),
    "tunic": ("Tunic_Top", "Tunic_Skirt", "Belt_Rope", *hbn.TUNIC_SLEEVES, "ArmBand_Left", *hbn.ARM_WRAPS, *_LEGS,
              *hbn.LEG_WRAPS, *hbn.FEET),
}
POKE_GATED = ("Face_Mask", "Hood_Ragged", "Headscarf", "Folk_Village_Hood", "Folk_Ranger_Hood")
POKE_LIMIT = 12  # rays; the shrunk pieces of the non-vacuity check must exceed it


def combo(family, body, outfit):
    """Coverage description and mesh names of one covering outfit."""
    fit = fits()[0][family]
    kind = {"female": "woman", "male": "man", "fat": "man"}.get(family, family)
    head = head_item(kind)
    swaps = [head]
    if family in BODY_FAMILIES:
        swaps += [f"{PREFIX}UpperTorso_{family}", f"{PREFIX}LowerTorso_{family}"]
        swaps += [f"{PREFIX}{side}{k}_{family}" for side in ("Left", "Right") for k in LIMBS]
    extra = ["Human_Belly_Shell"] if family == "fat" else []
    addons = extra + [fit[p] for p in OUTFITS[outfit]]
    return {"body": table(body), "swaps": swaps, "addons": addons, "peg": False, "extra": True,
            "worn": set(OUTFITS[outfit])}


def poke_rays(items, head_name_, piece_name, shrink=1.0):
    """Rays where bare head is the first surface and the cloth lies just behind it (head pokes through)."""
    def solid(name, k=1.0):
        g = hbn.shifted(items[name])
        verts = [Vector((v.x * k, v.y, 0.03 + (v.z - 0.03) * k)) for v in g.verts]
        return orc.BVHTree.FromPolygons(verts, g.faces)

    head, cloth = solid(head_name_), solid(piece_name, shrink)
    n = 0
    for k in range(52):
        y = -0.42 + 0.02 * k
        for i in range(72):
            a = TAU * (i + 0.5) / 72
            d = Vector((math.cos(a), 0.0, math.sin(a)))
            o = Vector((0.0, y, 0.03)) + d * 3.0
            h = head.ray_cast(o, -d, 6.0)[3]
            c = cloth.ray_cast(o, -d, 6.0)[3]
            n += h is not None and c is not None and h < c - 0.002 and c - h < 0.12
    return n


def layer_rays(under, over, lo, hi, cz=0.0, shrink=1.0):
    """Rays where an under layer is the first surface and the over layer lies just behind it (it cuts through)."""
    def tree(g, k=1.0):
        return orc.BVHTree.FromPolygons([Vector((v.x * k, v.y, cz + (v.z - cz) * k)) for v in g.verts], g.faces)

    unders, top = [tree(g) for g in under], tree(over, shrink)
    n = 0
    for k in range(int((hi - lo) / 0.02) + 1):
        for i in range(90):
            a = TAU * (i + 0.5) / 90
            d = Vector((math.cos(a), 0.0, math.sin(a)))
            o = Vector((0.0, lo + 0.02 * k, cz)) + d * 3.0
            c = top.ray_cast(o, -d, 6.0)[3]
            hits = [t.ray_cast(o, -d, 6.0)[3] for t in unders]
            h = min((x for x in hits if x is not None), default=None)
            n += h is not None and c is not None and h < 2.9 and h < c - 0.002 and c - h < 0.15  # near side only
    return n


LAYER_LIMIT = 6  # rays per garment pair; the shrunk garment of the non-vacuity check must exceed it


def qa_layers(items, report):
    """Trousers against every torso garment, shirt against vest and coat, under-hat hair against the headscarf."""
    errors = []

    def check(label, under, over, lo, hi, cz=0.0):
        if max(v.y for g in under for v in g.verts) < lo + 0.02:  # the garment ends above the trousers
            report["layers"][label] = 0
            return
        worst = layer_rays(under, over, lo, hi, cz)
        shrunk = layer_rays(under, over, lo, hi, cz, shrink=0.88)
        report["layers"][label] = worst
        report["nonVacuity"][f"layer {label}"] = shrunk
        if worst > LAYER_LIMIT:
            errors.append(f"{label}: under layer cuts through ({worst} rays)")
        if shrunk <= LAYER_LIMIT:
            errors.append(f"{label}: layer check vacuous ({shrunk} rays)")

    for family in ("male", "fat", *BODY_FAMILIES):
        own = layered_pieces(*family_envs(items, family))
        under = own["under"]
        for piece in ("Shirt_Torn", "Tunic_Top", "Vest_Patched", "Coat_Upper"):
            below = [own["Shirt_Torn"], *under] if piece in ("Vest_Patched", "Coat_Upper") else under
            check(f"{family}/{piece}", below, own[piece], min(v.y for v in own[piece].verts), 0.4)
    for kind in SCARF_HEADS:
        scarf = hbn.shifted(items[fit_name("Headscarf", head=kind)])
        styles = ("under-crop", "under-long", "under-tail") if "woman" not in kind else \
            ("under-bob", "under-long", "under-braid")
        for style in styles:
            hair = hbn.shifted(items[f"{PREFIX}Hair_{style}"])
            check(f"{kind}/Headscarf/{style}", [hair], scarf, -0.08, 0.55, cz=0.03)  # below: hair hangs out
    return errors


def qa_fits(items, objs):
    errors, report = [], {"pieces": {}, "coverage": {}, "triangles": {}, "poke": {}, "layers": {}, "nonVacuity": {}}
    body_fit, head_fit = fits()
    unworn = {p for p in body_fit["male"] if not p.startswith(("Folk_", "Armour_"))} - {p for names in OUTFITS.values() for p in names}
    errors += [f"covering set misses {p}" for p in sorted(unworn)]
    for name in items:
        if name.startswith(hbn.PREFIX):
            r = cc.qa_mesh(objs[name], max_tris=hbn.MAX_PIECE_TRIS)
            errors += [f"{name}: {e}" for e in r["errors"]]
            report["pieces"][name] = r
    hbn.HOLES = False
    solid = {**items, **hbn.make_pieces(items), **fitted_pieces(items)}
    hbn.HOLES = True
    runs = [(family, body) for body, family in MESH_FAMILY.items()]
    for family, body in runs:
        for outfit in OUTFITS:
            label = f"{family}/{body}/{outfit}"
            desc = combo(family, body, outfit)
            row = {pose: hbn.coverage_sample(solid, None, p, desc=desc)
                   for pose, p in (("standing", None), ("bent", orc.BENT_POSE))}
            report["coverage"][label] = row
            errors += [f"{label}: {n} bare rays standing at {k}" for k, n in row["standing"].items() if n]
            if row["bent"]["knee"] > hbn.KNEE_LIMIT:
                errors.append(f"{label}: {row['bent']['knee']} bare rays bent at knee")
            placed = hb.assemble(items, desc["body"], swaps=desc["swaps"], addons=desc["addons"])[0]
            tris = sum(cc.triangle_count(objs[n]) for n, *_ in placed)
            report["triangles"][label] = tris
            if tris > MAX_PEOPLE_TRIS:
                errors.append(f"{label}: {tris} tris > {MAX_PEOPLE_TRIS}")
    heads = {"man": [hb.head_name(k) for k in hb.HEADS], **{k: [head_item(k)] for k in HEAD_FITS}}
    for kind, names in heads.items():
        for piece, mesh in head_fit[kind].items():
            worst = max(poke_rays(items, h, mesh) for h in names)
            report["poke"][f"{kind}/{piece}"] = worst
            if piece in POKE_GATED:
                shrunk = poke_rays(items, names[0], mesh, shrink=0.6 if "Folk_" in piece else 0.86)
                report["nonVacuity"][f"poke {kind}/{piece}"] = shrunk
                if worst > POKE_LIMIT:
                    errors.append(f"{kind}/{piece}: head pokes through ({worst} rays)")
                if shrunk <= POKE_LIMIT:
                    errors.append(f"{kind}/{piece}: poke check vacuous ({shrunk} rays on the shrunk piece)")
    errors += qa_layers(items, report)
    # Non-vacuity of the skin windows: without the garment the same window must report skin.
    for family, body in runs:
        desc = combo(family, body, "vest")
        drop = {body_fit[family][p] for p in ("Shirt_Torn", "Vest_Patched", "Trousers_Hips", *hbn.LEGS, *hbn.SHINS,
                                              "Boot_Shaft_Left", "Boot_Shaft_Right", *hbn.SLEEVES)}
        desc["addons"] = [a for a in desc["addons"] if a not in drop]
        bare = hbn.coverage_sample(solid, None, None, desc=desc)
        report["nonVacuity"][f"bare {body}"] = bare
        errors += [f"{body}: {k} window vacuous" for k, n in bare.items() if not n]
    report["errors"] = errors
    return report


def render_recipes(items, objs, file, out, threads):
    """Sheets of composed people (tools/human-compose.mjs)."""
    every = json.loads(Path(file).read_text(encoding="utf-8"))["recipes"]
    bpy.context.scene.collection.children["Eldoria | Human People Modules"].hide_render = True
    for culture in sorted({r["culture"] for r in every}):
        render_sheet(items, objs, [r for r in every if r["culture"] == culture], Path(out) / culture, threads)


def render_sheet(items, objs, recipes, out, threads):
    for view, turn in (("front", 0), ("three-quarter", 38), ("side", 90), ("back", 180)):
        cols = []
        for i, r in enumerate(recipes):
            placed = hb.assemble(items, table(r["body"]), swaps=r["swaps"], addons=r["addons"])[0]
            col = hb.add_character(objs, placed, f"{view}-{r['id']}", tone=r["tone"])
            at = ((i % 6) * 1.25, 0, -(i // 6) * 2.1)
            move = Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z")
            hair = f"Human_Hair_{r['hairColour'].title()}"
            for o, (name, *_rest) in zip(col.objects, placed):
                o.matrix_world = move @ o.matrix_world
                remap = r["dye"].get(name, {})
                for slot in o.material_slots:
                    m = slot.material.name if slot.material else None
                    target = hair if m == hb.HAIR or (m or "").startswith(("Bandit_Hair", "Bandit_Sheen")) \
                        else remap.get(m)
                    if target:
                        slot.link = "OBJECT"
                        slot.material = cc.material(target)
            cols.append(col)
        orc.set_visible({c.name for c in cols})
        bpy.context.view_layer.update()
        boxes = [orc.world_bounds(c) for c in cols]
        lo = Vector(tuple(min(b[0][i] for b in boxes) for i in range(3)))
        hi = Vector(tuple(max(b[1][i] for b in boxes) for i in range(3)))
        cc.render_views(out, f"seeded-{view}-", lo, hi, views=("front",), resolution=(2000, 800),
                        threads=threads, samples=24, margin=1.04)
        for c in cols:
            for o in list(c.objects):
                bpy.data.objects.remove(o)


# --------------------------------------------------------------------------- characters
def person(body, head="man", hair=None, beard_=None, tone="medium", colour="brown"):
    return {"body": body, "head": head, "hair": hair, "beard": beard_, "tone": tone, "colour": colour}


LINEUP = [
    ("male-reference", person("reference", "man", "crop", None, "medium", "brown")),
    ("female", person("female", "woman", "long", None, "fair", "red")),
    ("heavy-man", person("heavy-man", "heavy-man", "horseshoe", "full", "fair", "brown")),
    ("heavy-woman", person("heavy-woman", "heavy-woman", "bun", None, "tan", "black")),
    ("tall", person("tall", "man", "swept", "boxed", "brown", "black")),
    ("short-old", person("short", "man", "shoulder", "long", "medium", "grey")),
    ("thin", person("thin", "man", "curly", "goatee", "dark", "black")),
    ("strong", person("strong", "man", "topknot", "moustache", "tan", "blond")),
]


def assemble(items, p, pose=None):
    body = p["body"]
    family = MESH_FAMILY[body]
    swaps = [head_item(p["head"])]
    if family in BODY_TYPES:
        swaps += [f"{PREFIX}UpperTorso_{family}", f"{PREFIX}LowerTorso_{family}"]
        swaps += [f"{PREFIX}{side}{kind}_{family}" for side in ("Left", "Right") for kind in LIMBS]
    addons = [f"{PREFIX}Hair_{p['hair']}"] if p["hair"] else []
    fit = "_heavy" if p["head"].startswith("heavy") else ""
    addons += [f"{PREFIX}Beard_{p['beard']}{fit}"] if p["beard"] else []
    return hb.assemble(items, table(body), swaps=swaps, addons=addons, pose=pose)


# --------------------------------------------------------------------------- QA on the assembled meshes
def part_solids(items, pieces, drop=None):
    """Solid per R15 part from the verts hb.assemble really produced (scale included)."""
    out = {}
    for name, _m, verts, _s in pieces:
        if name.startswith((PREFIX + "Hair", PREFIX + "Beard")):
            continue
        part = items[name]["host"]
        g = orc.Geo()
        if part != drop:
            src = items[name]["geo"]
            g.verts, g.faces, g.islands = verts, src.faces, src.islands
        out[part] = (orc.Solid(g), name, g)
    return out


def qa_body(items, p, drop=None):
    """Joint balls, seam probe (standing, bent, raised) and arm clearance on one assembled character."""
    pieces, cf = assemble(items, p)
    solids = part_solids(items, pieces, drop)
    scale = hb.BODY_TYPES[table(p["body"])]

    def pivot_local(part, a):
        rel = hb.att(part, a) - items[solids[part][1]]["centre"]
        return Vector(tuple(rel[i] * scale[part][i] for i in range(3)))

    res = {"balls": {"samples": 0, "outsideFull": 0, "outsideHalf": 0, "fails": []}, "seam": {}, "arm": {}}
    for part, attachment, radius, xs, mode in hb.JOINT_BALLS:
        c = pivot_local(part, attachment)
        r = radius * min(scale[part])
        outside = 0
        for d in orc.sphere_points():
            if mode.startswith("half") and d["XYZ".index(mode[5])] * (1 if mode[4] == "+" else -1) < 0.05:
                continue
            res["balls"]["samples"] += 1
            outside += not solids[part][0].inside(c + Vector((d.x * r * xs, d.y * r, d.z * r)))
        if outside:
            res["balls"]["outsideFull" if mode == "full" else "outsideHalf"] += outside
            res["balls"]["fails"].append(f"{part}.{attachment}:{outside}")
    plain = {k: v[0] for k, v in solids.items()}
    for label, pose, bends in (("standing", None, orc.BENT_POSE), ("bent", orc.BENT_POSE, orc.BENT_POSE),
                               ("raised", hb.RAISED_POSE, hb.RAISED_POSE)):
        posed, cfp = assemble(items, p, pose=pose)
        for joint, p0, p1, a in orc.JOINTS:
            rot = bends.get(joint)
            if not rot:
                continue
            axis = Vector((1, 0, 0)) if rot[0] else Vector((0, 0, 1))
            m0, m1 = cfp[p0], cfp[p1]
            pivot = m1 @ pivot_local(p1, a)
            up = (m0.to_3x3() @ Vector((0, 1, 0))).normalized()
            down = (m1.to_3x3() @ Vector((0, -1, 0))).normalized()
            ax = (m0.to_3x3() @ axis).normalized()
            outer = -(up + down)
            if outer.length < 1e-6:
                outer = ax.cross(up) * (-1 if rot[0] < 0 or rot[2] < 0 else 1)
            outer = (outer - ax * outer.dot(ax)).normalized()
            depths = []
            for ang in range(-50, 51, 10):
                d = Matrix.Rotation(math.radians(ang), 3, ax) @ outer
                depth = 0.0
                while depth < 1.2 and orc.union_inside(pivot + d * (depth + 0.01), cfp, plain):
                    depth += 0.01
                depths.append(round(depth, 2))
            res["seam"].setdefault(joint, {})[label] = min(depths)
        # Arm clearance: how deep forearm and hand vertices sit inside the torso.
        trees = [(cfp[t].inverted(), plain[t], orc.BVHTree.FromPolygons(solids[t][2].verts, solids[t][2].faces))
                 for t in ("UpperTorso", "LowerTorso") if solids[t][2].verts]
        worst, count, tested = 0.0, 0, 0
        for name, m, verts, _s in posed:
            if items[name]["host"] not in ("LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand"):
                continue
            for v in verts:
                tested += 1
                for inv, solid, tree in trees:
                    q = inv @ (m @ v)
                    if solid.inside(q):
                        dist = tree.find_nearest(q)[3]
                        count += 1
                        worst = max(worst, dist)
                        break
        res["arm"][label] = {"tested": tested, "inside": count, "depth": round(worst, 3)}
    return res


def qa(items, objs):
    errors, report = [], {"meshes": {}, "bodies": {}, "nonVacuity": {}}
    bpy.context.view_layer.update()
    for name in items:
        if not name.startswith(PREFIX) or "Folk_" in name or name.startswith(ha.PREFIX):
            continue
        budget = hb.head_budget(items[name]) if items[name]["host"] == "Head" else hb.MAX_PART_TRIS
        r = cc.qa_mesh(objs[name], max_tris=budget)
        errors += [f"{name}: {e}" for e in r["errors"]]
        report["meshes"][name] = r["triangles"]
    bodies = dict(LINEUP)
    bodies["female-bare"] = person("female", "woman")
    bodies.update({b: person(b, "woman") for b in SCALE_TYPES})
    for label, p in bodies.items():
        res = qa_body(items, p)
        report["bodies"][label] = res
        swaps = [n for n, *_ in assemble(items, p)[0] if not n.startswith((PREFIX + "Hair", PREFIX + "Beard"))]
        swaps = [n for n in swaps if n != hb.PREFIX + items[n]["host"]]
        res["sectionSteps"] = hb.section_probe(items, table(p["body"]), swaps=swaps)
        errors += [f"{label}: section step {j} {v}" for j, v in res["sectionSteps"].items() if v > hb.MAX_SECTION_STEP]
        res["triangles"] = sum(cc.triangle_count(objs[n]) if n in objs else 0 for n, *_ in assemble(items, p)[0]
                               if not n.startswith((PREFIX + "Hair", PREFIX + "Beard")))  # bare body
        if res["triangles"] > hb.MAX_BODY_TRIS:
            errors.append(f"{label}: {res['triangles']} tris > {hb.MAX_BODY_TRIS}")
        if res["balls"]["outsideFull"] or not res["balls"]["samples"]:
            errors.append(f"{label}: joint balls {res['balls']['fails']}")
        for joint, row in res["seam"].items():
            if min(row.values()) < 0.08:
                errors.append(f"{label}: seam {joint} {row}")
        for pose, a in res["arm"].items():
            if pose == "standing" and a["depth"] > 0.08:
                errors.append(f"{label}: arm in torso {a}")
    # Non-vacuity: removing a part from the assembled character must fail both checks, and a hand that is 60 %
    # wider than its forearm must fail the section step.
    for label in ("female", "heavy-man", "heavy-woman"):
        p = bodies[label]
        cut = qa_body(items, p, drop="LeftUpperArm")
        full = report["bodies"][label]
        wide = dict(hb.BODY_TYPES[table(p["body"])])
        x, y, z = wide["LeftHand"]
        wide["LeftHand"] = (x * 1.6, y, z * 1.6)
        hb.BODY_TYPES["people-wide-hand"] = wide
        swaps = [n for n, *_ in assemble(items, p)[0] if items[n]["host"].endswith(("Arm", "Leg", "Torso"))]
        step = hb.section_probe(items, "people-wide-hand", swaps=swaps)["LeftWrist"]
        del hb.BODY_TYPES["people-wide-hand"]
        row = {"ballsOutside": cut["balls"]["outsideFull"], "shoulderFull": full["seam"]["LeftShoulder"]["bent"],
               "shoulderCut": cut["seam"]["LeftShoulder"]["bent"], "wideHandWristStep": step}
        report["nonVacuity"][label] = row
        if (not row["ballsOutside"] or not row["shoulderCut"] < row["shoulderFull"]
                or not step > hb.MAX_SECTION_STEP):
            errors.append(f"{label}: non-vacuity failed {row}")
    if cc.qa_paths():
        errors.append("absolute paths stored")
    report["errors"] = errors
    return report


# --------------------------------------------------------------------------- exported rig data and its gate
HIP_REFERENCE, HIP_TOL, PIVOT_TOL = hb.RIG["hipHeight"], 0.005, 0.001


def rnd(v):
    return [round(x + 0.0, 4) for x in v]


def spec_names(items):
    return [n for n in items if n.startswith(PREFIX) or n in fitted_names()]


def mesh_entry(items, name):
    part = items[name]["host"]
    # All reference attachments of the part, in the part frame; a rotation (grips) is the reference rig's.
    attachments = {k: rnd([*hb.att(part, k), *v[3:]]) for k, v in hb.RIG["parts"][part]["attachments"].items()}
    return {"name": name, "r15Part": part, "sizeStuds": rnd(items[name]["size"]),
            "centreInReferencePartStuds": rnd(items[name]["centre"]), "rigAttachments": attachments}


def body_types():
    return {b: {p: list(hb.BODY_TYPES[table(b)][p]) for p in orc.PARTS} for b in MESH_FAMILY}


def bare_swaps(body):
    family = MESH_FAMILY[body]
    head = [head_item(HEAD_KIND[body])] if HEAD_KIND[body] != "man" else []
    return head + [n for n in family_names(family).values() if n.startswith(PREFIX)]


def hip_height(items, body):
    """Root rig attachment above the lowest leg or foot vertex of the scaled bare body, standing."""
    placed, cf = hb.assemble(items, table(body), swaps=bare_swaps(body))
    torso = placed[orc.PARTS.index("LowerTorso")][0]
    root = cf["LowerTorso"] @ hb.pivot_of(items, torso, "RootRigAttachment", hb.BODY_TYPES[table(body)])
    return root.y - min((m @ v).y for n, m, verts, _s in placed if items[n]["host"].endswith(("Leg", "Foot"))
                        for v in verts)


def used_meshes(body):
    """(meshes that replace an R15 part, meshes worn on one) of everything the body type can use."""
    family, kind = MESH_FAMILY[body], HEAD_KIND[body]
    parts = [*bare_swaps(body), *(n for p, n in family_names(family).items() if p != "Head")]
    parts += [hb.head_name(k) for k in hb.HEADS] if kind == "man" else [head_item(kind)]
    if family in ("male", "fat"):
        parts += ["Human_RightLowerLeg_Peg", "Human_RightFoot_Peg", "Human_LeftHand_Stump"]
    body_fit, head_fit = fits()
    worn = [*body_fit[family].values(), *head_fit[kind].values()]
    worn += [f"{PREFIX}Hair_{s}" for s in {**HAIR_F, **HAIR_M, **HAIR_UNDER}]
    if not kind.endswith("woman"):
        worn += [f"{PREFIX}Beard_{s}" + ("_heavy" if kind.startswith("heavy") else "") for s in BEARDS]
    return set(parts), set(worn)


def qa_export(items, tamper=None):
    """The exported data, resized by the scale rule, must give the pivots and sizes assemble() uses.
    tamper: entries that replace exported ones, for the counter-check."""
    base = json.loads((REPO / "assets/specs" / f"{hb.KIT_ID}.json").read_text("utf-8"))["meshes"]
    data = {m["name"]: m for m in base}
    data.update({n: mesh_entry(items, n) for n in spec_names(items)})
    data.update(tamper or {})
    types = body_types()
    errors, report = [], {"checked": {}, "maxPivotError": 0.0, "hipHeightStuds": {}}
    for body, types_row in types.items():
        scale = hb.BODY_TYPES[table(body)]
        parts, worn = used_meshes(body)
        count, failed, worst = 0, 0, 0.0
        for name in sorted(parts | worn):
            entry = data.get(name)
            if entry is None:
                if name.startswith((PREFIX, hb.PREFIX)):
                    errors.append(f"{body}/{name}: no exported data")
                continue
            if "rigAttachments" not in entry:
                if entry.get("kind") != "addon":
                    errors.append(f"{body}/{name}: no rigAttachments")
                continue
            swaps = bare_swaps(body) + ([name] if name in parts else [])
            placed, cf = hb.assemble(items, table(body), swaps=swaps, addons=[name] if name in worn else [])
            part = items[name]["host"]
            host, m, verts, _s = placed[-1] if name in worn else placed[orc.PARTS.index(part)]
            if name in worn:
                host = placed[orc.PARTS.index(part)][0]
                offset = (cf[part].inverted() @ m).translation
            else:
                offset = Vector((0.0, 0.0, 0.0))
            s = types_row[part]
            size = hb.bbox(verts)[1] - hb.bbox(verts)[0]
            off = max(abs(size[i] - entry["sizeStuds"][i] * s[i]) for i in range(3))
            for a, value in entry["rigAttachments"].items():
                used = hb.pivot_of(items, host, a, scale) - offset
                told = Vector(tuple((value[i] - entry["centreInReferencePartStuds"][i]) * s[i] for i in range(3)))
                off = max(off, (used - told).length)
            count += 1
            worst = max(worst, off)
            failed += off > PIVOT_TOL
        report["checked"][body] = count
        report["maxPivotError"] = max(report["maxPivotError"], worst)
        if failed or not count:
            errors.append(f"{body}: exported pivots differ on {failed} of {count} meshes (worst {worst:.5f} stud)")
        report["hipHeightStuds"][body] = round(hip_height(items, body), 4)
    if abs(report["hipHeightStuds"]["reference"] - HIP_REFERENCE) > HIP_TOL:
        errors.append(f"reference hip height {report['hipHeightStuds']['reference']} is not {HIP_REFERENCE}")
    report["errors"] = errors
    return report


def specs(items, report, folder):
    fitted = report["fits"]
    tris = {**report["meshes"], **{n: r["triangles"] for n, r in fitted["pieces"].items()}}
    mine = spec_names(items)
    meshes = [{**mesh_entry(items, n),
               "triangles": tris.get(n) or cc.triangle_count(bpy.data.objects[n]),
               **({"materials": sorted(set(items[n]["geo"].mats))} if "Folk_" in n or n.startswith(ha.PREFIX) else {})} for n in mine]
    body_fit, head_fit = fits()
    cc.write_json(folder / f"{KIT_ID}.json", {
        "id": KIT_ID, "category": "character-body", "race": "Human",
        "description": "Modular human people: female and heavy bodies, heads, hair, beards and the bandit clothes "
                       "fitted per body family and head kind. DRAFT generator output, unverified in Studio.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/human_people.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "budgets": {"maxTrianglesPerPart": hb.MAX_PART_TRIS, "maxTrianglesPerHeadPart": hb.MAX_HEAD_TRIS,
                    "maxTrianglesWeatheredHead": hb.MAX_WEATHERED_HEAD_TRIS,
                    "maxTrianglesBody": hb.MAX_BODY_TRIS, "note": "project targets, not verified Roblox limits"},
        "requires": "characters-human-body-v1 (limbs, pivot offsets)",
        "bodyTypes": body_types(),
        "hipHeightStuds": report["export"]["hipHeightStuds"],
        "scaleRule": "For a body type: MeshPart Size = sizeStuds * scaleXYZ; attachment relative to the mesh centre "
                     "= (rigAttachment - centreInReferencePartStuds) * scaleXYZ, scaleXYZ = bodyTypes[type][r15Part]. "
                     "Human_ meshes (hands, feet, peg, stump) take sizeStuds, centreInReferencePartStuds and "
                     "rigAttachments from characters-human-body-v1.json, scaled with this file's bodyTypes. "
                     "rigAttachments are in the reference part frame and include the human-only pivot offsets; "
                     "the GripAttachment rotation (degrees) is inherited from the reference rig. hipHeightStuds "
                     "assumes the HumanoidRootPart's RootRigAttachment on its bottom face. Unverified in Studio.",
        "hairColoursSrgb": {k: list(v) for k, v in HAIR_COLOURS.items()},
        "skinTonesSrgb": {k: list(v) for k, v in hb.SKIN_TONES.items()},
        "samples": dict(LINEUP), "qa": report["bodies"], "nonVacuity": report["nonVacuity"], "meshes": meshes,
        "fits": body_fit, "headFits": head_fit,
        # every mesh not listed: one palette cell per material slot, in slot order; no looks
        "defaultUvLayout": "material-slots", "meshLooks": {n: hh.mesh_looks([n], looks)[n] for n, looks in look_meshes().items()},
        "triangles": {n: (tris[n] if n in tris else cc.triangle_count(bpy.data.objects[n])) for n in items},
        "fitQa": {k: fitted[k] for k in ("coverage", "triangles", "poke", "layers", "nonVacuity", "folk",
                                           *map(armour_key, PEOPLE["armourStyles"]))},
        "unverified": ["Studio import", "body-type scaling in Studio", "animations", "clothing fit",
                       "hair and beard against clothes or shoulders in motion", "Roblox limits and moderation"],
    })


def fitted_names():
    body_fit, head_fit = fits()
    own = {m for f in body_fit.values() for m in f.values()} | {m for f in head_fit.values() for m in f.values()}
    return {m for m in own if m.endswith(("_male", "_fat", *("_" + f for f in BODY_FAMILIES))) or "_head-" in m}


def helmet_meshes():
    """The steel helm and the look helmets, on every head kind."""
    return [ha.mesh_name("Helm", s, k) for s in (None, *ha.HELM_STYLES) for k in HEAD_KINDS]


def look_meshes():
    """mesh -> looks of its armour style, for every mesh of a style that has looks (these carry the look UV layout);
    helmets first."""
    looks = {m: d["looks"] for s, d in PEOPLE["armourStyles"].items() if d.get("looks") for m in style_meshes(s)}
    first = [m for m in helmet_meshes() if m in looks]
    return {m: looks[m] for m in (*first, *sorted(set(looks) - set(first)))}


def level_faces(item):
    """Face indices of the nearly level leather on the shoulders: straps and flaps."""
    g = item["geo"]
    ranges = [*getattr(g, "straps", ()), *([g.flaps] if hasattr(g, "flaps") else [])]
    return {k for first, end in ranges for k in range(first, end)}


def look_uvs(me, name, item):
    """Look UVs of one armour mesh. Look helmets bring their own frame (before the head kind's scaling); everything
    else is taken where the host part has it, the steel helm unrolled like the other helmets."""
    frame = item.get("frame") or [v + item["centre"] for v in item["geo"].verts]
    kind = ha.kind_of(name)
    if kind == "Helm":
        hh.look_uvs(me, frame)
    else:
        side = -1 if "_Left" in name else 1 if "_Right" in name else 0
        primary = next(d["materials"]["primary"] for s, d in PEOPLE["armourStyles"].items() if name in style_meshes(s))
        level, unroll_level = level_faces(item), None
        if level:  # leather shoulder straps and flaps
            inner = min(abs(frame[i].x) for k in level for i in item["geo"].faces[k])
            unroll_level = hh.piece_unroll(kind, side, shoulder=inner)
        hh.look_uvs(me, frame, hh.piece_unroll(kind, side), primary, level, unroll_level)


# --------------------------------------------------------------------------- blend, renders
# Leather look UVs, per group of faces: (share of the primary corners on the cell's border, share of the primary area
# that the unroll smears: under SMEAR texels per stud in its worst direction). Limits from the measured layout.
SMEAR = 8.0
LEATHER_UV_LIMITS = {"torso": (0.06, 0.15), "level": (0.02, 0.06)}  # torso clamped: the faces on the back seam


def uv_spread(me, frame, faces):
    """(clamped share, smeared share) of the primary-material faces in `faces`."""
    primary = PEOPLE["armourStyles"]["leather"]["materials"]["primary"]
    u0, v0, u1, v1 = hh.cell_box(primary)
    width, height = hh.LOOKS["image"]
    corners = clamped = 0
    area = smeared = 0.0
    for k in faces:
        poly = me.polygons[k]
        if me.materials[poly.material_index].name != primary:
            continue
        uv = [Vector(me.uv_layers[0].data[li].uv) for li in poly.loop_indices]
        corners += len(uv)
        clamped += sum(min(p.x - u0, u1 - p.x, p.y - v0, v1 - p.y) < 1e-6 for p in uv)
        uv = [Vector((p.x * width, p.y * height)) for p in uv]
        at = [frame[i] for i in poly.vertices]
        for j in range(1, len(at) - 1):
            a, b = at[j] - at[0], at[j + 1] - at[0]
            p, q = uv[j] - uv[0], uv[j + 1] - uv[0]
            twice = a.cross(b).length
            if twice < 1e-9:
                continue
            x = a.normalized()
            y = a.cross(b).normalized().cross(x)
            ax, bx, by = a.length, b.dot(x), b.dot(y)
            du = p / ax  # uv per stud along x, then along y
            dv = (q - du * bx) / by
            s = du.length_squared + dv.length_squared
            det = du.x * dv.y - du.y * dv.x
            least = math.sqrt(max(0.0, (s - math.sqrt(max(0.0, s * s - 4 * det * det))) / 2))
            area += twice / 2
            smeared += twice / 2 if least < SMEAR else 0.0
    return round(clamped / max(1, corners), 3), round(smeared / area, 3) if area else 1.0


def qa_leather_uvs(items, objs):
    """The leather unroll of every leather mesh, the level shoulder faces apart from the rest. Counter-cases: each face's
    leather on one row of its cell, and the level faces unrolled like the torso, without the way outwards."""
    errors, report = [], {"groups": {}, "nonVacuity": {}}
    for name in sorted(style_meshes("leather")):
        item, me = items[name], objs[name].data
        frame = [v + item["centre"] for v in item["geo"].verts]
        level = level_faces(item)
        groups = {"torso": [k for k in range(len(me.polygons)) if k not in level], "level": sorted(level)}
        probe = me.copy()
        for poly in probe.polygons:
            row = probe.uv_layers[0].data[poly.loop_indices[0]].uv.y
            for li in poly.loop_indices:
                probe.uv_layers[0].data[li].uv.y = row
        for group, faces in groups.items():
            if not faces:
                continue
            found = uv_spread(me, frame, faces)
            report["groups"][f"{name} {group}"] = found
            limit = LEATHER_UV_LIMITS[group]
            if found[0] > limit[0] or found[1] > limit[1]:
                errors.append(f"{name}: leather UVs of the {group} faces clamped/smeared {found}, limit {limit}")
            flat = uv_spread(probe, frame, faces)[1]
            report["nonVacuity"][f"{name} {group}, on one row"] = flat
            if flat <= limit[1]:
                errors.append(f"{name}: leather UV spread check vacuous on the {group} faces")
        if level:
            hh.look_uvs(probe, frame, hh.piece_unroll(ha.kind_of(name), 0),
                        PEOPLE["armourStyles"]["leather"]["materials"]["primary"])
            plain = uv_spread(probe, frame, groups["level"])[1]
            report["nonVacuity"][f"{name} level, without the way outwards"] = plain
            if plain <= LEATHER_UV_LIMITS["level"][1]:
                errors.append(f"{name}: leather UV spread check vacuous on the unrolled level faces")
        bpy.data.meshes.remove(probe)
    return errors, report


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.render.filepath = "//"
    items = make_items()
    weather_heads(items)  # after the fits
    library = bpy.data.collections.new("Eldoria | Human People Modules")
    scene.collection.children.link(library)
    objs, looks = {}, look_meshes()
    for name, item in items.items():
        obj = bpy.data.objects.new(name, hb.make_mesh(name, item))
        if name.startswith(ha.PREFIX):  # forged plate: creases and lame edges stay crisp
            obj.data.set_sharp_from_angle(angle=math.radians(38))
        if name in looks:
            look_uvs(obj.data, name, item)
        library.objects.link(obj)
        objs[name] = obj
    return items, objs


def add_character(objs, items, p, label, at=(0, 0, 0), pose=None, turn=0, head_only=False):
    pieces = assemble(items, p, pose)[0]
    if head_only:
        cf = assemble(items, p, pose)[1]["Head"]
        pieces = [x for x in pieces if items[x[0]]["host"] == "Head"]
        shift = orc.translation(-cf.translation)
        pieces = [(n, shift @ m, v, s) for n, m, v, s in pieces]
    col = hb.add_character(objs, pieces, label, tone=p["tone"])
    move = Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    hair = cc.material(f"Human_Hair_{p['colour'].title()}")
    for o in col.objects:
        o.matrix_world = move @ o.matrix_world
        for slot in o.material_slots:
            if slot.material and slot.material.name == hb.HAIR:
                slot.link = "OBJECT"
                slot.material = hair
    return col


def add_orc(x):
    """The orc body of the shared kit, appended from its source blend for scale (not saved)."""
    if not ORC_BLEND.exists():
        return None
    with bpy.data.libraries.load(str(ORC_BLEND), link=False) as (src, dst):
        dst.objects = [n for n in src.objects if n.startswith(("Orc_", "ROOT | Orc_"))]
    col = bpy.data.collections.new("PREVIEW | orc")
    bpy.context.scene.collection.children.link(col)
    for o in dst.objects:
        col.objects.link(o)
    for o in dst.objects:
        if o.parent is None:
            o.location.x += x
    return col


def armour_column(items, objs, label, i, body, tone, pose=None, turn=0, step=1.5, beard_=None, style=DEFAULT_STYLE,
                  look=None):
    """One posed body in the loadout of one style, in the armour's clothing colours, set into a row."""
    colours = PEOPLE["armourColours"]
    remap = {hbn.PREFIX + PEOPLE["dye"]["top"]["shirt"]["material"]: hbn.PREFIX + colours["top"],
             hbn.PREFIX + PEOPLE["dye"]["legwear"]["material"]: hbn.PREFIX + colours["legwear"]}
    swaps, under, armour = armoured(body, ("Armour_Helm",) if style == DEFAULT_STYLE else (), style)
    beards = [beard_] if beard_ else []
    placed = hb.assemble(items, table(body), swaps=swaps, addons=[*under, *armour, *beards], pose=pose)[0]
    col = hb.add_character(objs, placed, f"{label}-{i}", tone=tone)
    move = Matrix.Translation((i * step, 0, 0)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    for o, (name, *_rest) in zip(col.objects, placed):
        o.matrix_world = move @ o.matrix_world
        worn = name.startswith(hbn.PREFIX) and any(k in name for k in ("Shirt", "Sleeve", "Trousers"))
        for slot in o.material_slots:
            if look and name in look_meshes():
                slot.link, slot.material = "OBJECT", look_material(look)
                continue
            m = slot.material.name if slot.material else None
            target = remap.get(m) if worn else f"Human_Hair_Brown" if m == hb.HAIR else None
            if target:
                slot.link = "OBJECT"
                slot.material = cc.material(target)
    return col


def render_columns(cols, out, prefix, resolution, threads, crop=0.0):
    orc.set_visible({c.name for c in cols})
    bpy.context.view_layer.update()
    boxes = [orc.world_bounds(c) for c in cols]
    lo = Vector(tuple(min(b[0][i] for b in boxes) for i in range(3)))
    hi = Vector(tuple(max(b[1][i] for b in boxes) for i in range(3)))
    lo.z += crop * (hi.z - lo.z)
    cc.render_views(out, prefix, lo, hi, views=("front",), resolution=resolution, threads=threads,
                    samples=24, margin=1.04)
    for c in cols:
        for o in list(c.objects):
            bpy.data.objects.remove(o)


LEATHER_BODIES = (("reference", "medium"), ("female", "fair"), ("heavy-man", "tan"))


def render_leather(items, objs, out, threads):
    """The leather armour on each family it is fitted to, per body: four standing views, stride, bent and raised arms,
    in the flat materials and in every look of the style."""
    for look in (None, *PEOPLE["armourStyles"]["leather"]["looks"]):
        for body, tone in LEATHER_BODIES:
            cols = [armour_column(items, objs, f"leather-{body}", i, body, tone, pose=pose, turn=turn, style="leather",
                                  look=look)
                    for i, (turn, pose) in enumerate(((0, None), (-90, None), (180, None), (35, None),
                                                      (-60, ho.STRIDE_POSE), (-60, orc.BENT_POSE), (20, hb.RAISED_POSE)))]
            prefix = f"leather-looks/{look}-{body}-" if look else f"leather/{body}-"
            render_columns(cols, out, prefix, (4400, 1100), threads)


def render_armour(items, objs, out, threads):
    """The knight loadout in its own colours: standing front, side, back, three-quarter, the three test poses,
    two bearded knights and a closer view of the breastplate emblem."""
    people = (("man", "reference", "medium"), ("woman", "female", "fair"), ("heavy-man", "heavy-man", "tan"),
              ("heavy-woman", "heavy-woman", "medium"), ("fat", "fat", "brown"))
    shots = [(view, None, turn) for view, turn in (("front", 0), ("three-quarter", 35), ("side", -90), ("back", 180))]
    shots += [("posed-bent", orc.BENT_POSE, 30), ("posed-raised", hb.RAISED_POSE, 20), ("posed-stride", ho.STRIDE_POSE, -70)]
    sheets = [(label, [dict(i=i, body=body, tone=tone, pose=pose, turn=turn) for i, (_n, body, tone) in
                       enumerate(people)], (2600, 1100)) for label, pose, turn in shots]
    sheets.append(("bearded", [dict(i=0, body="reference", tone="medium", turn=0, beard_="People_Beard_full"),
                               dict(i=1, body="reference", tone="medium", turn=-70, beard_="People_Beard_full"),
                               dict(i=2, body="heavy-man", tone="tan", turn=0, beard_="People_Beard_full_heavy"),
                               dict(i=3, body="heavy-man", tone="tan", turn=-70, beard_="People_Beard_boxed_heavy")],
                   (2000, 1100)))
    sheets.append(("emblem", [dict(i=0, body="reference", tone="medium", turn=0),
                              dict(i=1, body="female", tone="fair", turn=25)], (1800, 1400)))
    for label, columns, resolution in sheets:
        cols = [armour_column(items, objs, label, **c) for c in columns]
        render_columns(cols, out, f"{label}-", resolution, threads, crop=0.42 if label == "emblem" else 0.0)  # hip up
    render_leather(items, objs, out, threads)


def look_material(look):
    """The look as a runtime would show it: one palette texture and one surface for the whole MeshPart."""
    name = f"PREVIEW_Look_{look}"
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        tree = mat.node_tree
        image = tree.nodes.new("ShaderNodeTexImage")
        image.image = bpy.data.images.load(str(REPO / hh.LOOKS["looks"][look]["file"]))
        image.interpolation = "Linear"  # as in the game
        bsdf = tree.nodes.get("Principled BSDF")
        tree.links.new(image.outputs["Color"], bsdf.inputs["Base Color"])
        leather = look in PEOPLE["armourStyles"]["leather"]["looks"]
        bsdf.inputs["Metallic"].default_value, bsdf.inputs["Roughness"].default_value = (
            (0.0, 0.7) if leather else (0.35, 0.42))
    return mat


def render_helmets(items, objs, out, threads):
    """Every look helmet on the knight set, the whole armour in the look: one look from four sides, every look, the four head kinds, three poses,
    a beard. After the blend was saved: the preview textures are not part of it."""
    def column(label, i, piece, look, body="reference", turn=0, pose=None, beard_=None):
        swaps, under, armour = armoured(body, (piece,))
        placed = hb.assemble(items, table(body), swaps=swaps, addons=[*under, *armour, *([beard_] if beard_ else [])],
                             pose=pose)[0]
        col = hb.add_character(objs, placed, f"{label}-{i}", tone="medium")
        move = Matrix.Translation((i * (1.5 if pose else 0.95), 0, 0)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
        for o, (name, *_rest) in zip(col.objects, placed):
            o.matrix_world = move @ o.matrix_world
            for slot in o.material_slots:
                if name in look_meshes():
                    slot.link, slot.material = "OBJECT", look_material(look)
                elif slot.material and slot.material.name == hb.HAIR:
                    slot.link, slot.material = "OBJECT", cc.material("Human_Hair_Brown")
        return col

    shots = []
    for piece, label in ((f"Armour_Helm_{s}", s.lower()) for s in ha.HELM_STYLES):
        shots.append((f"{label}-views", [dict(look="steel_battered", turn=t) for t in (0, 35, -90, 180)], piece))
        shots.append((f"{label}-looks", [dict(look=k, turn=35) for k in PEOPLE["armourStyles"]["steel"]["looks"]], piece))
        shots.append((f"{label}-heads", [dict(look="steel_new", turn=t, body=b) for b in
                                         ("reference", "female", "heavy-man", "heavy-woman") for t in (15,)], piece))
        shots.append((f"{label}-poses", [dict(look="steel_new", turn=t, pose=p) for p, t in
                                         ((orc.BENT_POSE, 30), (hb.RAISED_POSE, 0), (hb.RAISED_POSE, 150),
                                          (ho.STRIDE_POSE, -70))], piece))
    for s in ("Winged", "Kettle", "Officer", "Barbute"):  # the helmets a beard is worn with
        shots.append((f"{s.lower()}-beards", [dict(look="steel_used", turn=t, beard_=f"People_Beard_{b}") for b, t in
                                              (("full", 0), ("full", -60), ("boxed", 0), ("boxed", -60))], f"Armour_Helm_{s}"))
    for label, columns, piece in shots:
        cols = [column(label, i, piece, **c) for i, c in enumerate(columns)]
        orc.set_visible({c.name for c in cols})
        bpy.context.view_layer.update()
        boxes = [orc.world_bounds(c) for c in cols]
        lo = Vector(tuple(min(b[0][i] for b in boxes) for i in range(3)))
        hi = Vector(tuple(max(b[1][i] for b in boxes) for i in range(3)))
        if not label.endswith("poses"):  # chest to crest only
            lo.z += 0.62 * (hi.z - lo.z)
        cc.render_views(out, f"{label}-", lo, hi, views=("front",), resolution=(2400, 900), threads=threads,
                        samples=24, margin=1.03)
        for c in cols:
            for o in list(c.objects):
                bpy.data.objects.remove(o)


def render_faces(items, objs, out, threads):
    """Close-ups of every head, front and three-quarter: per head in two skin tones, one overview with the smooth
    head beside the aged one, and what is worn closest to the face. After the blend was saved."""
    smooth = {n: bpy.data.objects.new(f"PREVIEW_{n}", orc.make_mesh(f"PREVIEW_{n}", i["smooth"]))
              for n, i in items.items() if i.get("weathered")}
    label_mat = bpy.data.materials.new("PREVIEW | label")
    label_mat.use_nodes = True
    nodes = label_mat.node_tree.nodes
    glow = nodes.new("ShaderNodeEmission")
    glow.inputs[0].default_value = (0.9, 0.9, 0.86, 1)
    label_mat.node_tree.links.new(glow.outputs[0], nodes["Material Output"].inputs[0])

    def cell(dx, dz, col, row, text, head, turn, tone="medium", aged=True, wear=()):
        body = {"woman": "female", "heavy-man": "heavy-man", "heavy-woman": "heavy-woman"}.get(
            head.removeprefix(f"{PREFIX}Head_"), "reference")
        pieces, cf = hb.assemble(items, table(body), swaps=[head], addons=list(wear))
        shift = orc.translation(-cf["Head"].translation)
        pieces = [(n, shift @ m, v, s) for n, m, v, s in pieces if items[n]["host"] == "Head"]
        c = hb.add_character(objs if aged else {**objs, **smooth}, pieces, f"face-{col}-{row}", tone=tone)
        for o in c.objects:
            o.matrix_world = (Matrix.Translation((col * dx, 0, -row * dz)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
                              @ o.matrix_world)
        font = bpy.data.curves.new("label", "FONT")
        font.body, font.size, font.align_x = text, 0.024, "CENTER"
        font.materials.append(label_mat)
        o = bpy.data.objects.new("label", font)
        c.objects.link(o)
        o.location, o.rotation_euler = (col * dx, -0.3, -row * dz - 0.215), (math.radians(90), 0, 0)
        return c

    def sheet(name, cells, width, dx=0.36, dz=0.42):
        cols = [cell(dx, dz, *c[0], **c[1]) for c in cells]
        orc.set_visible({c.name for c in cols})
        bpy.context.view_layer.update()
        nx, nz = max(c[0][0] for c in cells) + 1, max(c[0][1] for c in cells) + 1
        lo = Vector((-dx / 2, -0.3, -(nz - 1) * dz - 0.265))
        hi = Vector(((nx - 0.5) * dx, 0.3, dz - 0.18))
        cc.render_views(out, f"{name}-", lo, hi, views=("front",), threads=threads, samples=32, margin=1.0,
                        resolution=(width, round(width * (hi.z - lo.z) / (hi.x - lo.x))))
        for c in cols:
            for o in list(c.objects):
                bpy.data.objects.remove(o)

    heads = list(smooth)
    title = {n: n.removeprefix(PREFIX).removeprefix(hb.PREFIX).removeprefix("Head").strip("_") or "Plain" for n in heads}
    for n in heads:
        sheet(f"head-{title[n].lower()}", [((i, 0, f"{title[n]}, {tone}", n, turn), dict(tone=tone)) for i, (tone, turn) in
                                          enumerate((t, a) for t in ("fair", "brown") for a in (0, 38))], 2400)
    sheet("overview", [((i + 4 * (k // 6), k % 6, f"{title[n]} {'after' if aged else 'before'}", n, turn),
                        dict(aged=aged)) for k, n in enumerate(heads) for i, (aged, turn) in
                       enumerate(((False, 0), (True, 0), (False, 38), (True, 38)))], 3000)
    man, woman, heavy = (head_item(k) for k in ("man", "woman", "heavy-man"))
    head_fit = fits()[1]
    helm = lambda s, k: ha.mesh_name("Helm", s, k)  # noqa: E731
    wear = [("full beard", man, [f"{PREFIX}Beard_full", f"{PREFIX}Hair_crop"]),
            ("moustache", heavy, [f"{PREFIX}Beard_moustache_heavy"]),
            ("eyepatch", man, [head_fit["man"]["Eyepatch_Left"]]),
            ("eyepatch, scar", hb.head_name("scar"), [head_fit["man"]["Eyepatch_Left"]]),
            ("eyepatch", woman, [head_fit["woman"]["Eyepatch_Left"]]),
            ("mask", man, [head_fit["man"]["Face_Mask"]]), ("mask", woman, [head_fit["woman"]["Face_Mask"]]),
            ("mask", heavy, [head_fit["heavy-man"]["Face_Mask"]]),
            ("kettle hat", man, [helm("Kettle", "man")]), ("officer", woman, [helm("Officer", "woman")]),
            ("winged, beard", man, [helm("Winged", "man"), f"{PREFIX}Beard_full"]),
            ("steel helm", heavy, [ha.mesh_name("Helm", family="heavy-man")])]
    for name, rows, pitch in (("worn", wear[:8], {}), ("worn-helmets", wear[8:], dict(dx=0.62, dz=0.62))):
        sheet(name, [((i, r, f"{title[n]}: {text}", n, turn), dict(wear=w, tone="fair" if r % 2 else "tan"))
                     for r, (text, n, w) in enumerate(rows) for i, turn in enumerate((0, 38, -38))], 1500, **pitch)


def render(items, objs, out, threads, only):
    out = Path(out)
    if "faces" in only:
        bpy.context.scene.collection.children["Eldoria | Human People Modules"].hide_render = True
        render_faces(items, objs, out, threads)
        if only == ["faces"]:
            return
    if "helmets" in only:
        bpy.context.scene.collection.children["Eldoria | Human People Modules"].hide_render = True
        render_helmets(items, objs, out, threads)
        if only == ["helmets"]:
            return
    if "leather" in only:
        bpy.context.scene.collection.children["Eldoria | Human People Modules"].hide_render = True
        render_leather(items, objs, out, threads)
        if only == ["leather"]:
            return
    if "armour" in only:
        bpy.context.scene.collection.children["Eldoria | Human People Modules"].hide_render = True
        render_armour(items, objs, out, threads)
        if only == ["armour"]:
            return
    bpy.context.scene.collection.children["Eldoria | Human People Modules"].hide_render = True

    def shot(cols, prefix, views, res, margin=1.04):
        orc.set_visible({c.name for c in cols})
        bpy.context.view_layer.update()
        boxes = [orc.world_bounds(c) for c in cols]
        lo = Vector(tuple(min(b[0][i] for b in boxes) for i in range(3)))
        hi = Vector(tuple(max(b[1][i] for b in boxes) for i in range(3)))
        cc.render_views(out, prefix, lo, hi, views=views, resolution=res, threads=threads, samples=20, margin=margin)

    if "lineup" in only:
        line = [add_character(objs, items, p, n, at=(i * 1.05, 0, 0)) for i, (n, p) in enumerate(LINEUP)]
        orcs = add_orc(len(LINEUP) * 1.05 + 0.25)
        line += [orcs] if orcs else []
        shot(line, "lineup-", ("front",), (2200, 700))
        four = [add_character(objs, items, p, "tq-" + n, at=(i * 1.15, 0, 0), turn=35)
                for i, (n, p) in enumerate(LINEUP[:4])]
        shot(four, "lineup-main-three-quarter-", ("front",), (1600, 1000))
        side = [add_character(objs, items, p, "side-" + n, at=(i * 1.0, 0, 0), turn=-90)
                for i, (n, p) in enumerate(LINEUP[:4])]
        shot(side, "lineup-main-side-", ("front",), (1600, 1000))
        rest = [add_character(objs, items, p, "rest-" + n, at=(i * 1.15, 0, 0), turn=35)
                for i, (n, p) in enumerate(LINEUP[4:])]
        shot(rest, "lineup-others-three-quarter-", ("front",), (1600, 1000))
        back = [add_character(objs, items, p, "back-" + n, at=(i * 1.15, 0, 0), turn=180)
                for i, (n, p) in enumerate(LINEUP[:4])]
        shot(back, "lineup-main-back-", ("front",), (1600, 1000))
    colours = ["brown", "black", "blond", "red", "grey", "white", "brown", "black"]
    tones = ["fair", "medium", "tan", "brown", "dark", "fair", "medium", "tan"]
    sheets = {
        "hair-female": [person("female", "woman", s, None, tones[i], colours[i]) for i, s in enumerate(HAIR_F)],
        "hair-male": [person("reference", "man", s, None, tones[i], colours[i]) for i, s in enumerate(HAIR_M)],
        "beards": [person("reference", "man", "crop" if i % 2 else "horseshoe", s, tones[i], colours[i])
                   for i, s in enumerate(BEARDS)],
    }
    for sheet, people in sheets.items():
        if "hair" not in only:
            break
        for view, turn in (("front", 0), ("three-quarter", 35), ("side", 90), ("back", 180)):
            if sheet == "beards" and view == "back":
                continue
            cols = [add_character(objs, items, p, f"{sheet}-{view}-{i}", at=((i % 4) * 0.46, 0, -(i // 4) * 0.62),
                                  turn=turn, head_only=True) for i, p in enumerate(people)]
            shot(cols, f"{sheet}-{view}-", ("front",), (1500, 940))
    if "pose" in only:
        for label, pose in (("bent", orc.BENT_POSE), ("raised", hb.RAISED_POSE)):
            cols = [add_character(objs, items, p, f"{label}-{n}", at=(i * 1.7, 0, 0), pose=pose, turn=25)
                    for i, (n, p) in enumerate(LINEUP[:4])]
            shot(cols, f"{label}-", ("front",), (1800, 800))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="human_people.py")
    ap.add_argument("--out", default=str(REPO / SOURCE_REL))
    ap.add_argument("--report", default=None)
    ap.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    ap.add_argument("--render", default=None)
    ap.add_argument("--only", default="lineup,hair,pose")
    ap.add_argument("--threads", type=int, default=8)
    ap.add_argument("--recipes", default=None, help="composed people to render into --render/people")
    args = ap.parse_args(argv)
    out = Path(args.out).resolve()
    items, objs = build()
    report = qa(items, objs)
    report["fits"] = qa_fits(items, objs)
    report["errors"] += report["fits"]["errors"]
    report["export"] = qa_export(items)
    report["errors"] += report["export"]["errors"]
    styles = {s: ha.qa(items, objs, armour_ctx(s)) for s in PEOPLE["armourStyles"]}
    for style, found in styles.items():
        report["errors"] += [e if style == DEFAULT_STYLE else f"{style}: {e}" for e in found["errors"]]
    armour = styles[DEFAULT_STYLE]
    armour["nonVacuity"]["chest-only style"], found = qa_chest_only(items, objs)
    report["errors"] += found
    # counter-check of the pivot gate on armour: a helm exported 0.01 studs off must fail it
    probe = ha.mesh_name("Helm", family="man")
    entry = mesh_entry(items, probe)
    entry["centreInReferencePartStuds"] = [v + 0.01 for v in entry["centreInReferencePartStuds"]]
    caught = [e for e in qa_export(items, {probe: entry})["errors"] if "exported pivots differ" in e]
    armour["nonVacuity"]["pivot gate, bodies failing on a shifted helm"] = len(caught)
    if not caught:
        report["errors"].append("armour pivot gate vacuous")
    found, armour["lookUvs"] = hh.qa_uvs(objs, list(look_meshes()))
    report["errors"] += found
    print("ARMOUR look uvs", armour["lookUvs"])
    found, styles["leather"]["lookSpread"] = qa_leather_uvs(items, objs)
    report["errors"] += found
    print("LEATHER look spread", styles["leather"]["lookSpread"])
    for style, found in styles.items():
        report["fits"][armour_key(style)] = {k: v for k, v in found.items() if k != "errors"}
        print_armour("ARMOUR" if style == DEFAULT_STYLE else f"ARMOUR[{style}]", found)
    report["errors"] += [f"armour style {s} has no QA run" for s in PEOPLE["armourStyles"]
                         if armour_key(s) not in report["fits"]]
    folk = qa_folk(items, objs)
    report["errors"] += folk["errors"]
    report["fits"]["folk"] = {k: v for k, v in folk.items() if k != "errors"}
    print("FOLK", folk["maxPiece"], "CLOAK", folk["cloak"])
    print("FOLKHEM", folk["hem"], "LAYERS", folk["layers"])
    print("FOLKPANELS", folk["panels"])
    print("FOLKWAIST", folk["waist"])
    print("FOLKNONVACUITY", folk["nonVacuity"])
    fr = report["fits"]
    print("EXPORT checked", report["export"]["checked"], "maxError", report["export"]["maxPivotError"])
    print("HIP", report["export"]["hipHeightStuds"])
    for label, row in fr["coverage"].items():
        print("COVER", label, "standing", row["standing"], "bent", row["bent"], "tris", fr["triangles"][label])
    print("POKE", fr["poke"])
    print("LAYERS", fr["layers"])
    print("FITNONVACUITY", fr["nonVacuity"])
    for name, tris in report["meshes"].items():
        print(f"MESH {name} tris={tris}")
    for label, r in report["bodies"].items():
        b = r["balls"]
        print("STEP", label, r["sectionSteps"], "tris", r["triangles"])
        print(f"QA {label}: balls full={b['outsideFull']} half={b['outsideHalf']}/{b['samples']} arm="
              + " ".join(f"{k}:{v['inside']}/{v['tested']}@{v['depth']}" for k, v in r["arm"].items()))
        print("SEAM", label, " ".join(f"{j}={'/'.join(str(v) for v in row.values())}" for j, row in r["seam"].items()))
    print("NONVACUITY", report["nonVacuity"])
    for f in folk["knownFlaws"]:
        print("KNOWN_FLAW {body} {garment} {pose} {measure}: {measured} (ceiling {ceiling}, limit {limit})".format(**f))
    print(f"ERRORS {len(report['errors'])}, KNOWN_FLAWS {len(folk['knownFlaws'])}", "; ".join(report["errors"]))
    if args.report:
        cc.write_json(args.report, report)
    if not report["errors"]:
        out.parent.mkdir(parents=True, exist_ok=True)
        bpy.context.scene.render.filepath = "//"
        bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True, check_existing=False)
        print("SAVED", out.name)
        specs(items, report, Path(args.specs))
    if args.render and args.recipes:
        render_recipes(items, objs, args.recipes, Path(args.render).resolve(), args.threads)
    elif args.render:
        render(items, objs, Path(args.render).resolve(), args.threads, args.only.split(","))
    if report["errors"]:
        raise SystemExit("QA failed")


if __name__ == "__main__":
    main()
