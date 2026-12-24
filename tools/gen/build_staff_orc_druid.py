"""Orc druid staff (arsenal row O15 "Totem staff"), local build only: no upload, no Studio, no src/ edits.

A living-wood staff: a gnarled, twisting bark shaft with knots and moss, thick root claws at the foot, a burl cup at the
top that is wrapped by five thick roots which hug an amber seed stone from below and curl over it, a rounded orc skull
with tusks lashed to the shaft below the crown, crossed bones, feathers and leaves on leather bindings. Helpers are
reused from tools/gen/build_staff_archmage.py (imported as a library, its main() is guarded). Runs inside Blender's
bundled Python:

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_staff_orc_druid.py -- --only eldoria-weapon-staff-orc-druid-v1 [--force]

  --force       overwrite an existing .blend, spec and previews (refused otherwise); needs --only
  --hash-only   build twice in memory, compare the mesh hash with the spec, write nothing

Frames (metres; 1 stud = 0.28 m): staff along +Z (crown +Z), nominal grip centre at the Blender origin, front = -Y (skull,
bones and feathers face front). Length 5.5 studs (1.54 m) as arsenal row O15. The lowest vertices are the tips of the
root claws (z = zBottom), used for the foot-on-ground check of the character assembly (orc_druid.py slides the staff
along its axis inside the declared grip zone so that the claws touch the ground).

Grip zone: |z| <= gripHalfM about the origin is a plain bark shaft with leather wraps, no knot, no charm, no offset of
the shaft centre line. Its radius INCLUDING the wraps, measured from the handle axis (the Z axis through the origin)
over the whole zone, must stay below 0.108 studs = 0.030 m (hands.py grip channel rc); the build fails otherwise.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
import common as C  # noqa: E402
import build_staff_archmage as A  # noqa: E402  (library use only; its main is guarded)

COLOR_ATTR = A.COLOR_ATTR
ASSET_ID = "eldoria-weapon-staff-orc-druid-v1"
GENERATOR = "tools/gen/build_staff_orc_druid.py"
GRIP_LIMIT_STUDS = 0.108  # hands.py POSES["grip"]["rc"]: clear radius of the grip channel around the handle axis
GRIP_LIMIT_M = GRIP_LIMIT_STUDS * C.STUD

PARAMS = {
    ASSET_ID: {
        "name": "Orc druid staff v1",
        "people": "orc",
        "weaponType": "staff",
        "class": "druid",
        "arsenalId": "O15",
        "tags": ["staff", "druid", "orc", "weapon", "caster", "living-wood", "skull", "bones"],
        "lengthStuds": 5.5,
        "maxTris": 5000,
        "seed": 83,
        "zBottom": -0.974,
        "zTop": 0.567,
        "gripZ": 0.194,  # grip centre in the construction frame (foot at zBottom + gripZ); the mesh is shifted by -gripZ at the end. Raised by 0.040 m for the refit orc body (the arms got shorter, the forearm is 0.91 times as long, so the hand sits 0.040 m further up the shaft in the hold); foot and crown stay where they were
        "gripHalfM": 0.13,
        "sides": 10,
        # shaft centre line offsets (z, offset) hermite tables, radius table, knots (z, extra radius, width)
        "centreX": [(-0.78, 0.0), (-0.60, 0.010), (-0.40, -0.012), (-0.18, 0.0), (0.33, 0.0), (0.38, 0.010),
                    (0.44, -0.010), (0.50, 0.0), (0.56, 0.0)],
        "centreY": [(-0.78, 0.0), (-0.56, -0.012), (-0.36, 0.010), (-0.18, 0.0), (0.33, 0.0), (0.38, -0.008),
                    (0.44, 0.010), (0.50, 0.0), (0.56, 0.0)],
        "radius": [(-0.78, 0.0100), (-0.70, 0.0150), (-0.53, 0.0172), (-0.30, 0.0182), (-0.17, 0.0165), (0.32, 0.0165),
                   (0.38, 0.0185), (0.44, 0.0215), (0.56, 0.0290)],
        "knots": [(-0.50, 0.0065, 0.030), (-0.31, 0.0055, 0.026), (0.40, 0.0075, 0.030)],
        "shaftZ0": -0.75,
        "shaftZ1": 0.56,
        "shaftStep": 0.0437,
        # root claws at the foot: azimuth deg, tip spread (m)
        "roots": [(22.0, 0.080), (112.0, 0.062), (196.0, 0.082), (288.0, 0.068)],
        # crown: burl cup + five cradle roots around the seed (seed centre z, semi axes x/y and z)
        "seedC": 0.686, "seedA": 0.052, "seedB": 0.068,
        "tineAz": [8.0, 80.0, 152.0, 224.0, 296.0],
        "tineTip": [0.62, 1.04, 0.74, 1.12, 0.84],  # tip height as a fraction of the seed half height above the centre
        "tineTwist": 44.0,
        "seedSides": 14,
        "materials": {
            "bark": ("Druid staff | living bark", "#4A3626", 0.85),
            "leaf": ("Druid staff | leaf", "#5E8F3C", 0.7),
            "bone": ("Druid staff | bone", "#D8CBA6", 0.7),
            "cord": ("Druid staff | cord", "#6A4A2C", 0.85),
            "amber": ("Druid staff | amber seed", "#FFB534", 0.25),
            "feather": ("Druid staff | feather", "#2F8C88", 0.8),
        },
        "attachmentNote": "a MeshPart pivots on its bbox centre; use fromBboxCentre for Attachment.Position. "
                          "SpellOrigin is the centre of the amber seed stone on the staff axis, above the bbox centre.",
    },
}


# ---------------------------------------------------------------- small builders
def bm_leaf(length, width, thick, bend, curl=0.0):
    """Closed lens-shaped leaf along +Y (width X, thickness Z) with a bend towards +Z and an S curl. 6 rings x 4 (32 triangles)."""
    bm = bmesh.new()
    prof = [(0.0, 0.0), (0.16, 0.60), (0.42, 1.0), (0.70, 0.72), (0.90, 0.30), (1.0, 0.0)]
    rings = []
    for t, w in prof:
        y = t * length
        zc = bend * length * t * t + curl * length * math.sin(2.4 * t)
        if w == 0.0:
            rings.append([bm.verts.new((0.0, y, zc))])
        else:
            ring = []
            for k in range(4):
                a = math.radians(90 * k)
                ring.append(bm.verts.new((width * w * math.cos(a), y, zc + thick * w * math.sin(a))))
            rings.append(ring)
    C._bridge(bm, rings)
    return bm


def bm_feather(length, width, thick, curl):
    """Feather vane: thin closed slab of a notched teardrop outline along +Y, curled towards +Z; quill built separately."""
    out_r, out_l = [], []
    n = 9
    for i in range(n + 1):
        t = i / n
        y = t * length
        w = width * (math.sin(math.pi * min(1.0, t * 1.05)) ** 0.7) * (1.0 - 0.25 * t)
        notch = 0.0
        if 0.38 < t < 0.9 and i % 2 == 1:
            notch = 0.30 * w
        out_r.append((w * 1.0 - notch, y))
        out_l.append((-w * 0.82 + notch * 0.6, y))
    outline = [(0.0, 0.0)] + out_r[1:] + [(0.0, length)] + list(reversed(out_l[1:]))
    outline = [(u, v) for u, v in outline]
    bm = C.bm_slab(outline, thick, axis="Z")
    for v in bm.verts:
        v.co.z += curl * (v.co.y / length) ** 2 * length
    return bm


def bm_bone(length, r, sides=6):
    """Long bone with a rounded knob at each end (6 sides, 9 rings)."""
    h = length / 2
    k = 1.7 * r
    prof = [(0.0, -h), (0.70 * k, -h + 0.18 * k), (k, -h + 0.95 * k), (0.70 * r, -h + 2.0 * k),
            (0.80 * r, 0.0),
            (0.70 * r, h - 2.0 * k), (k, h - 0.95 * k), (0.70 * k, h - 0.18 * k), (0.0, h)]
    return C.bm_lathe(prof, sides)


def place(dirn, pos, roll_deg=0.0):
    """Matrix taking local +Y to `dirn` (after a roll about +Y), translated to pos."""
    rot = Vector((0, 1, 0)).rotation_difference(Vector(dirn).normalized()).to_matrix().to_4x4()
    roll = Matrix.Rotation(math.radians(roll_deg), 4, "Y")
    m = rot @ roll
    m.translation = Vector(pos)
    return m


def lathe_axis(profile, sides, centre, phase=0.0):
    bm = A.lathe_c(profile, sides, lambda z: (0.0, 0.0), phase)
    bmesh.ops.translate(bm, vec=Vector(centre), verts=bm.verts)
    return bm


def sphere(radii, rings=8, sides=12, centre=(0, 0, 0), warp=None):
    """Smooth ellipsoid (poles on +-Z of its own frame), optional warp(Vector)->Vector of the unit-sphere point."""
    bm = bmesh.new()
    rs = []
    for i in range(rings + 1):
        th = math.pi * i / rings
        if i in (0, rings):
            p = Vector((0, 0, math.cos(th)))
            p = warp(p) if warp else p
            rs.append([bm.verts.new((centre[0] + radii[0] * p.x, centre[1] + radii[1] * p.y, centre[2] + radii[2] * p.z))])
            continue
        ring = []
        for k in range(sides):
            ph = 2 * math.pi * k / sides
            p = Vector((math.sin(th) * math.cos(ph), math.sin(th) * math.sin(ph), math.cos(th)))
            p = warp(p) if warp else p
            ring.append(bm.verts.new((centre[0] + radii[0] * p.x, centre[1] + radii[1] * p.y, centre[2] + radii[2] * p.z)))
        rs.append(ring)
    C._bridge(bm, rs)
    return bm


def otube(path, radii, sides, bump=None, phase=0.0):
    """Sweep with a per-ring/per-angle radius multiplier bump(i, angle, point) (gnarled bark, knuckles)."""
    pts, frames = C._frames(path)
    bm = bmesh.new()
    rings = []
    for i, (p, (t, n, b)) in enumerate(zip(pts, frames)):
        r = radii[i]
        if r <= 1e-6:
            rings.append([bm.verts.new(p)])
            continue
        ring = []
        for k in range(sides):
            ang = 2 * math.pi * k / sides + phase
            rr = r * (bump(i, ang, p) if bump else 1.0)
            ring.append(bm.verts.new(p + n * (rr * math.cos(ang)) + b * (rr * math.sin(ang))))
        rings.append(ring)
    C._bridge(bm, rings)
    return bm


def smoothstep(e0, e1, x):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- build
def build_staff(a, P):
    S = A.Staff(P)
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    sides = P["sides"]
    seed = P["seed"]
    gh = P["gripHalfM"]
    gz = P["gripZ"]
    pts = {}

    def bark(obj_name, bm, matrix=None):
        return C.emit(a, obj_name, bm, M["bark"], matrix, smooth=True, angle=60)

    # --- shaft: gnarled twisting bark, ridges fade out inside the grip zone
    def shaft_bump(i, ang, p):
        z = p.z
        quiet = 1.0 - 0.55 * (1.0 - smoothstep(gh, gh + 0.06, abs(z - gz)))
        ridge = 0.6 * math.sin(3 * ang + 11.0 * z) + 0.4 * noise.noise(Vector((math.cos(ang) * 2.0, math.sin(ang) * 2.0, z * 9.0 + seed)))
        return 1.0 + 0.15 * quiet * ridge

    n = round((P["shaftZ1"] - P["shaftZ0"]) / P["shaftStep"])
    zs = [P["shaftZ0"] + (P["shaftZ1"] - P["shaftZ0"]) * i / n for i in range(n + 1)]
    path = [Vector((*S.c(z), z)) for z in zs]
    rads = [S.rad(z) for z in zs]
    bark("shaft", otube(path, rads, sides, shaft_bump))

    # --- root claws at the foot: five thick roots, gnarled, tips on the ground plane
    zg = P["zBottom"] + gz
    zb = P["shaftZ0"]
    # root flare where the claws leave the shaft
    bark("foot burl", A.lathe_c([(0.0, zb - 0.020), (0.020, zb - 0.012), (0.031, zb + 0.016), (0.026, zb + 0.052),
                                 (0.0185, zb + 0.080), (0.0, zb + 0.082)], sides, S.c))
    for k, (az, spread) in enumerate(P["roots"]):
        ca, sa = math.cos(math.radians(az)), math.sin(math.radians(az))
        cx, cy = S.c(zb + 0.04)
        ctrl = [Vector((cx, cy, zb + 0.075)), Vector((cx + ca * 0.020, cy + sa * 0.020, zb + 0.030)),
                Vector((cx + ca * spread * 0.55, cy + sa * spread * 0.55, zb - 0.002)),
                Vector((cx + ca * spread * 0.92, cy + sa * spread * 0.92, zg + 0.022)),
                Vector((cx + ca * spread * 1.10, cy + sa * spread * 1.10, zg))]
        pl = A.catmull(ctrl, 2)
        m = len(pl)
        radii = [0.0150 - 0.0100 * (i / (m - 1)) ** 0.75 for i in range(m)]
        radii[-1] = 0.0
        radii[-2] = max(radii[-2] * 0.6, 0.0020)
        pl[-1].z = zg
        bark(f"root {k}", otube(pl, radii, 7, lambda i, ang, p, k=k: 1.0 + 0.16 * math.sin(2.7 * i + k) *
                                (1 - i / m)))

    # --- knots with short branch stubs (outside the grip zone)
    zs_knots = ((-0.50, 150.0, 0.085), (-0.31, 40.0, 0.075), (0.40, 330.0, 0.075))
    for k, (z, az, ln) in enumerate(zs_knots):
        ca, sa = math.cos(math.radians(az)), math.sin(math.radians(az))
        cx, cy = S.c(z)
        rr = S.rad(z)
        p0 = Vector((cx + ca * rr * 0.5, cy + sa * rr * 0.5, z))
        p1 = p0 + Vector((ca * ln * 0.45, sa * ln * 0.45, ln * 0.18))
        p2 = p0 + Vector((ca * ln * 0.85, sa * ln * 0.85, ln * 0.48))
        p3 = p0 + Vector((ca * ln, sa * ln, ln * 0.72))
        pl = A.catmull([p0, p1, p2, p3], 2)
        m = len(pl)
        bark(f"twig {k}", otube(pl, [0.0105 * (1 - 0.8 * (i / (m - 1))) if i < m - 1 else 0.0 for i in range(m)], 6))
        for q in range(2):
            d = (p3 - p0).normalized() * 0.7 + Vector((math.cos(q * 2.2 + k), math.sin(q * 2.2 + k), 0.45)) * 0.8
            C.emit(a, f"twig leaf {k}.{q}", bm_leaf(0.060, 0.024, 0.004, 0.20, 0.05), M["leaf"],
                   place(d, p3 - (p3 - p0).normalized() * 0.006, 70.0 * q), smooth=True, angle=60)

    # --- vine spiral with leaves (above the grip zone only)
    z0v, z1v, turns, nn = -0.62, -0.20, 3.0, 20
    helix, vr = [], []
    for j in range(nn + 1):
        t = j / nn
        z = z0v + (z1v - z0v) * t
        ang = 2 * math.pi * turns * t + 0.6
        rc = S.rad(z) + 0.004
        cx, cy = S.c(z)
        helix.append(Vector((cx + rc * math.cos(ang), cy + rc * math.sin(ang), z)))
        vr.append(0.0 if j in (0, nn) else 0.0056)
    C.emit(a, "vine", C.bm_tube(helix, vr, 4), M["leaf"], smooth=True, angle=60)
    leaf_n = 0
    for j in range(3, nn - 1, 5):
        t = j / nn
        z = z0v + (z1v - z0v) * t
        ang = 2 * math.pi * turns * t + 0.6
        out = Vector((math.cos(ang), math.sin(ang), 0.0))
        d = (out * 0.8 + Vector((0, 0, 0.45 if leaf_n % 2 == 0 else -0.3))).normalized()
        C.emit(a, f"vine leaf {leaf_n}", bm_leaf(0.070 - 0.010 * (leaf_n % 3), 0.026, 0.0045, 0.18, 0.06), M["leaf"],
               place(d, helix[j], 40.0 * leaf_n), smooth=True, angle=60)
        leaf_n += 1

    # --- grip wraps: three leather bands (radius incl. wrap stays far below the 0.030 m limit)
    for k, zw in enumerate((gz - 0.095, gz + 0.095)):
        rr = S.rad(zw)
        C.emit(a, f"grip wrap {k}", A.lathe_c([(rr * 0.96, zw - 0.034), (rr + 0.0040, zw - 0.022),
                                              (rr + 0.0040, zw + 0.022), (rr * 0.96, zw + 0.034)],
                                             sides, S.c), M["cord"], smooth=True, angle=60)

    # --- crown: burl cup, five cradle roots, amber seed
    zc, sa_, sb = P["seedC"], P["seedA"], P["seedB"]

    def hug(z):
        u = (z - zc) / sb
        return sa_ * math.sqrt(max(0.0, 1.0 - u * u))

    zb_seed = zc - sb
    cx0, cy0 = S.c(0.52)
    burl_prof = [(0.0, zb_seed - 0.110), (0.028, zb_seed - 0.100), (0.033, zb_seed - 0.062), (0.032, zb_seed - 0.034),
                 (0.022, zb_seed - 0.010), (0.011, zb_seed + 0.005), (0.0, zb_seed + 0.010)]
    bark("burl cup", lathe_axis(burl_prof, 12, (cx0, cy0, 0.0)))
    # the seed sits in the cup
    seed_prof = []
    nseed = 10
    for i in range(nseed + 1):
        th = math.pi * i / nseed
        seed_prof.append((sa_ * math.sin(th) * (1.0 + 0.05 * math.sin(3 * th)), zc - sb * math.cos(th)))
    seed_prof[0] = (0.0, seed_prof[0][1])
    seed_prof[-1] = (0.0, seed_prof[-1][1])
    C.emit(a, "seed", lathe_axis(seed_prof, P["seedSides"], (0.0, 0.0, 0.0), phase=8.0), M["amber"], smooth=True, angle=70)
    tip_top = 0.0
    tine_end = []
    for k, az0 in enumerate(P["tineAz"]):
        frac = P["tineTip"][k]
        z_start = zb_seed - 0.085
        zt = zc + sb * min(frac, 0.96)
        rr0, rr1 = 0.0190, 0.0050
        zlist = [z_start, zb_seed - 0.040, zb_seed + 0.004, zc - 0.70 * sb, zc - 0.40 * sb, zc - 0.05 * sb, zc + 0.32 * sb]
        zlist = [z for z in zlist if z < zt - 0.03] + [zt]
        if frac > 0.96:  # tips that pass over the top of the seed
            zlist += [zc + sb * 1.02]
        ctrl = []
        for i, z in enumerate(zlist):
            f = i / max(1, len(zlist) - 1)
            ang = math.radians(az0 + P["tineTwist"] * f)
            root_r = rr0 + (rr1 - rr0) * f ** 1.3
            if z <= zb_seed + 0.004:
                rho = 0.012 + 0.020 * smoothstep(z_start, zb_seed + 0.004, z)
            else:
                rho = max(hug(z) + 0.55 * root_r, 0.010)
            if frac > 0.96 and i == len(zlist) - 1:  # curls over the pole
                rho = 0.004 + 0.4 * root_r
            cxy = S.c(min(z, 0.50))
            ctrl.append(Vector((cxy[0] * (1 - f) + rho * math.cos(ang), cxy[1] * (1 - f) + rho * math.sin(ang), z)))
        pl = A.catmull(ctrl, 2)
        m = len(pl)
        radii = [rr0 + (rr1 - rr0) * (i / (m - 1)) ** 1.3 for i in range(m)]
        radii[-1] = 0.0
        radii[-2] = max(radii[-2] * 0.7, 0.0025)
        bark(f"cradle root {k}", otube(pl, radii, 7, lambda i, ang, p, k=k, m=m: 1.0 + 0.16 * math.sin(3.1 * i + 1.7 * k) * (1 - 0.6 * i / m)))
        tine_end.append(pl[-1])
        tip_top = max(tip_top, pl[-1].z)
        # a leaf sprouting from each root where it bends in
        j = int(m * 0.62)
        d = Vector((math.cos(math.radians(az0 + 38)), math.sin(math.radians(az0 + 38)), 0.50))
        C.emit(a, f"crown leaf {k}", bm_leaf(0.060, 0.022, 0.004, 0.24, 0.05), M["leaf"],
               place(d, pl[j], 33.0 * k), smooth=True, angle=60)

    # --- orc skull lashed to the shaft below the crown, facing front (-Y)
    zs_sk = 0.393  # lower lashing starts at 0.329, above the grip zone (gripZ + gripHalfM = 0.324); the upper one stays below the charm ring (0.460)
    cxs, cys = S.c(zs_sk)
    rs = S.rad(zs_sk)
    sk = Vector((cxs, cys - rs - 0.018, zs_sk))  # cranium centre: its back touches the shaft

    def cranium_warp(p):
        q = p.copy()
        q.y *= 1.0 + 0.08 * max(0.0, -p.y)  # forehead forward
        q.z *= 1.0 - 0.06 * max(0.0, p.z) * max(0.0, p.z)
        q.x *= 1.0 - 0.10 * max(0.0, -p.y) * max(0.0, -p.z)  # narrowing towards the face
        # eye sockets and nose: dented in
        for sx in (-1, 1):
            c = Vector((0.40 * sx, -0.86, 0.02))
            d = (Vector(p) - c).length
            q.y += 0.18 * math.exp(-(d / 0.30) ** 2)
        c = Vector((0.0, -1.0, -0.38))
        q.y += 0.14 * math.exp(-((p - c).length / 0.22) ** 2)
        return q

    C.emit(a, "skull cranium", sphere((0.033, 0.038, 0.031), rings=8, sides=14, centre=tuple(sk), warp=cranium_warp), M["bone"],
           smooth=True, angle=70)
    # snout / upper jaw, lower jaw with teeth, tusks
    C.emit(a, "skull snout", sphere((0.018, 0.026, 0.016), rings=5, sides=8, centre=tuple(sk + Vector((0, -0.036, -0.018)))),
           M["bone"], smooth=True, angle=70)
    C.emit(a, "skull jaw", sphere((0.017, 0.024, 0.0105), rings=5, sides=8, centre=tuple(sk + Vector((0, -0.032, -0.043)))),
           M["bone"], smooth=True, angle=70)
    for sx in (-1, 1):
        # tusk: curved cone from the lower jaw rising beside the snout
        base = sk + Vector((0.013 * sx, -0.045, -0.047))
        pl = A.catmull([base, base + Vector((0.010 * sx, -0.010, 0.012)), base + Vector((0.016 * sx, -0.012, 0.034)),
                        base + Vector((0.012 * sx, -0.004, 0.052))], 2)
        m = len(pl)
        C.emit(a, f"skull tusk {sx}", C.bm_tube(pl, [0.0064 * (1 - (i / (m - 1)) ** 0.9) if i < m - 1 else 0.0 for i in range(m)], 5),
               M["bone"], smooth=True, angle=70)
        # eye socket, dark
        C.emit(a, f"skull socket {sx}", sphere((0.0105, 0.0085, 0.0105), rings=4, sides=7,
                                               centre=tuple(sk + Vector((0.0155 * sx, -0.0345, 0.003)))), M["cord"], smooth=True,
               angle=70)
    C.emit(a, "skull nose", sphere((0.0042, 0.006, 0.0075), rings=3, sides=5, centre=tuple(sk + Vector((0, -0.060, -0.015)))),
           M["cord"], smooth=True, angle=70)
    pts["skull"] = sk.copy()
    pts["skullSockets"] = [sk + Vector((0.0155 * sx, -0.0345, 0.003)) for sx in (-1, 1)] + [sk + Vector((0, -0.060, -0.015))]

    # leather lashing bands round the shaft above and below the skull (the skull's back rests on the shaft)
    for k, zz in enumerate((zs_sk + 0.050, zs_sk - 0.052)):
        rl = S.rad(zz)
        C.emit(a, f"lashing {k}", A.lathe_c([(rl * 0.97, zz - 0.012), (rl + 0.0055, zz - 0.006),
                                            (rl + 0.0055, zz + 0.006), (rl * 0.97, zz + 0.012)],
                                           sides, S.c), M["cord"], smooth=True, angle=60)
    pts["lashZ"] = zs_sk
    pts["_S"] = S

    # --- crossed bones under the skull, lashed to the shaft
    zb_x = -0.075
    cxb, cyb = S.c(zb_x)
    for k, rot in enumerate((38.0, -38.0)):
        d = Vector((math.sin(math.radians(rot)), 0.0, math.cos(math.radians(rot)))).normalized()
        centre = Vector((cxb, cyb - S.rad(zb_x) - 0.010 - 0.006 * k, zb_x))
        C.emit(a, f"cross bone {k}", bm_bone(0.140, 0.0078), M["bone"], place(d, centre, 0.0), smooth=True, angle=70)
    C.emit(a, "cross lashing", A.lathe_c([(S.rad(zb_x) * 0.97, zb_x - 0.020), (S.rad(zb_x) + 0.016, zb_x - 0.015),
                                          (S.rad(zb_x) + 0.018, zb_x + 0.012), (S.rad(zb_x) * 0.97, zb_x + 0.019)], sides, S.c),
           M["cord"], smooth=True, angle=60)

    # --- hanging charms below the lashing ring of the crown: feathers and small bones on cords, front and sides
    zr = 0.472
    rr = S.rad(zr)
    cx, cy = S.c(zr)
    C.emit(a, "charm ring", A.lathe_c([(rr * 0.97, zr - 0.012), (rr + 0.007, zr - 0.006), (rr + 0.007, zr + 0.006),
                                       (rr * 0.97, zr + 0.012)], sides, S.c), M["cord"], smooth=True, angle=60)
    hang = [(-160.0, "feather", 0.108), (-20.0, "feather", 0.100), (100.0, "feather", 0.104), (50.0, "bone", 0.075)]  # lowest feather tip stays above the grip zone (0.324)
    for k, (az, kind, ln) in enumerate(hang):
        ang = math.radians(az)
        out = Vector((math.cos(ang), math.sin(ang), 0.0))
        p0 = Vector((cx + (rr + 0.005) * math.cos(ang), cy + (rr + 0.005) * math.sin(ang), zr - 0.004))
        cord_end = p0 + out * 0.016 + Vector((0, 0, -0.034))
        C.emit(a, f"cord {k}", C.bm_tube([p0, p0 + out * 0.010 + Vector((0, 0, -0.012)), cord_end], 0.0048, 4), M["cord"], smooth=True,
               angle=60)
        if kind == "feather":
            tilt = out * 0.22
            d = Vector((tilt.x, tilt.y, -1.0))
            C.emit(a, f"feather {k}", bm_feather(ln, 0.021, 0.0030, 0.030), M["feather"],
                   place(d, cord_end + out * 0.002, 90.0 - az), smooth=True, angle=70)
            C.emit(a, f"quill {k}", C.bm_tube([cord_end, cord_end + d.normalized() * ln * 0.97], [0.0030, 0.0008], 4), M["bone"],
                   smooth=True, angle=70)
        elif kind == "bone":
            bl = ln
            d = Vector((out.x * 0.12, out.y * 0.12, -1.0))
            C.emit(a, f"charm bone {k}", bm_bone(bl, 0.0066), M["bone"],
                   place(d, cord_end + Vector((0, 0, -bl * 0.50)) + out * 0.004), smooth=True, angle=70)
        else:
            C.emit(a, f"tooth {k}", C.bm_lathe([(0.0, -0.034), (0.0055, -0.022), (0.0090, 0.0), (0.0075, 0.014), (0.0, 0.020)], 6),
                   M["bone"], Matrix.Translation(cord_end + out * 0.004 + Vector((0, 0, -0.026))), smooth=True, angle=70)

    ctop = tip_top
    pts.update({
        "grip": Vector((0, 0, gz)),
        "gripUpperEnd": Vector((0, 0, gz + gh)),
        "gripLowerEnd": Vector((0, 0, gz - gh)),
        "buttTip": Vector((0, 0, zg)),
        "SpellOrigin": Vector((0.0, 0.0, zc)),
        "crownTop": Vector((0, 0, ctop)),
    })
    pts["seedC"] = Vector((0.0, 0.0, zc))
    pts["skullSockets"] = list(pts["skullSockets"])
    shift = Vector((0, 0, -gz))  # the grip centre becomes the origin
    for o in a.objects:
        o.data.transform(Matrix.Translation(shift))
    for k in list(pts):
        if isinstance(pts[k], Vector):
            pts[k] = pts[k] + shift
    pts["skullSockets"] = [q + shift for q in pts["skullSockets"]]
    return pts


# ---------------------------------------------------------------- colour
def paint(me, P, pts):
    keys = {v[0]: k for k, v in P["materials"].items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [C.rgb(P["materials"][k][1]) for k in kinds]
    ca = me.color_attributes.new(COLOR_ATTR, "BYTE_COLOR", "CORNER")
    seed = P["seed"]
    sc = Vector(pts["seedC"])
    moss = C.rgb("#6E8F3A")
    leaf_dark = C.rgb("#2E5A26")
    leaf_light = C.rgb("#A6C25A")
    amber_hot = C.rgb("#FFF0B0")
    amber_edge = C.rgb("#E5731A")
    teal, ochre, plum = C.rgb("#2F8C88"), C.rgb("#D4A23C"), C.rgb("#1E3F52")
    sockets = pts.get("skullSockets", [])
    skull = pts.get("skull")
    gz = P["gripZ"]
    data = []
    for p in me.polygons:
        kind = kinds[p.material_index]
        n = p.normal
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            zo = v.z + gz
            own = list(base[p.material_index])
            g = 1.0
            if kind == "bark":
                ridge = 0.5 + 0.5 * noise.noise(Vector((v.x * 160 + seed, v.y * 160, v.z * 22)))
                g = 0.62 + 0.75 * ridge
                own = [own[0] * g * 1.06, own[1] * g, own[2] * g * 0.92]
                m_noise = 0.5 + 0.5 * noise.noise(Vector((v.x * 40, v.y * 40, v.z * 14 + seed)))
                mossy = max(0.0, (n.z * 0.5 + 0.5) - 0.30) * m_noise * (1.0 if -0.62 < zo < 0.50 else 0.2)
                if abs(zo - gz) < P["gripHalfM"]:
                    mossy *= 0.25
                if -0.76 < zo < 0.56:  # crevices darker, ridge tops lighter
                    Sf = pts["_S"]
                    cxy = Sf.c(zo)
                    ratio = math.hypot(v.x - cxy[0], v.y - cxy[1]) / Sf.rad(zo)
                    cre = smoothstep(1.0, 0.84, ratio)
                    own = [c * (1 - 0.5 * cre) + c * 0.18 * smoothstep(1.02, 1.10, ratio) for c in own]
                mossy = min(1.0, mossy * 1.7)
                own = [c * (1 - mossy) + m * mossy for c, m in zip(own, moss)]
                if zo > 0.45:  # crown wood a bit paler and warmer
                    own = [own[0] * 1.18, own[1] * 1.12, own[2] * 1.0]
                if zo < -0.70:  # root claws paler at the tips
                    t = smoothstep(-0.70, -0.82, zo)
                    own = [c * (1 - 0.3 * t) + 0.7 * 0.3 * t for c in own]
                g = 1.0
            elif kind == "leaf":
                t = 0.5 + 0.5 * noise.noise(Vector((v.x * 90 + seed, v.y * 90, v.z * 60)))
                own = [d * (1 - t) + l * t for d, l in zip(leaf_dark, leaf_light)]
                own = [c * 0.55 + b * 0.45 for c, b in zip(own, base[p.material_index])]
            elif kind == "bone":
                g = 0.86 + 0.24 * (0.5 + 0.5 * noise.noise(Vector((v.x * 120 + seed, v.y * 120, v.z * 90))))
                if skull is not None and (v - skull).length < 0.075:  # a little shading in the brow, ochre stain on the crown
                    own = [own[0] * 1.0, own[1] * 0.96, own[2] * 0.88] if v.z - skull.z > 0.02 else own
            elif kind == "cord":
                g = 0.8 + 0.4 * (0.5 + 0.5 * noise.noise(Vector((v.x * 200 + seed, v.y * 200, v.z * 100))))
                if any((v - s).length < 0.016 for s in sockets):  # eye sockets and nose cavity
                    own = [0.025, 0.02, 0.018]
                    g = 1.0
            elif kind == "feather":
                s_ = 0.5 + 0.5 * math.sin(v.z * 150 + v.x * 30)
                tip = smoothstep(0.0, 0.5, 0.5 - v.z * 0.0)  # kept simple: bands on a teal base
                own = [a_ * (1 - 0.38 * s_) + b_ * 0.38 * s_ for a_, b_ in zip(teal, ochre)]
                own = [c * 0.8 + q * 0.2 * (1 - tip * 0) for c, q in zip(own, plum)]
                g = 0.92 + 0.2 * (0.5 + 0.5 * noise.noise(Vector((v.x * 300, v.y * 300, v.z * 300))))
            else:  # amber: hot white-yellow core, orange rim, banding
                d = (Vector((v.x, v.y, v.z)) - sc).length / 0.060
                hot = max(0.0, 1.0 - d * 0.95) ** 0.8
                own = [e * (1 - hot) + h * hot for e, h in zip(amber_edge, amber_hot)]
                g = 1.0 + 0.06 * noise.noise(Vector((v.x * 200, v.y * 200, v.z * 200 + seed)))
            data += [min(1.0, max(0.0, c * g)) for c in own] + [1.0]
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0


# ---------------------------------------------------------------- measured QA of the finished mesh
def grip_measure(me, P):
    """Largest distance of any vertex inside the grip zone from the handle axis (Z axis through the origin), in metres."""
    gh = P["gripHalfM"]
    worst, worst_z = 0.0, 0.0
    for v in me.vertices:
        if abs(v.co.z) <= gh:
            r = math.hypot(v.co.x, v.co.y)
            if r > worst:
                worst, worst_z = r, v.co.z
    return worst, worst_z


# ---------------------------------------------------------------- build entry
def build(aid, reset=True):
    """Fresh scene (unless reset=False) -> (collection, Handle object, named points, QA)."""
    P = dict(PARAMS[aid])
    if reset:
        bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    a = C.begin_asset(lib, aid, P["name"], kind="WEAPON", origin="grip", max_tris=P["maxTris"],
                      props={"roblox_import": f"own export in {GENERATOR}; 1 stud = 28 cm",
                             "attachment_point": "SpellOrigin = amber seed stone centre (empty)", "eldoria_origin": "grip"})
    pts = build_staff(a, P)
    if __import__("os").environ.get("DRUID_DEBUG"):
        grp = {}
        for o in a.objects:
            k = o.name.split(" | ")[-1].rstrip("0123456789. ")
            grp[k] = grp.get(k, 0) + A.tris_of(o.data)
        print("TRIS-BY-PART", sorted(grp.items(), key=lambda kv: -kv[1]))
    handle = C.join(a, list(a.objects), "Handle")
    handle.name = handle.data.name = "Handle"
    me = handle.data
    zs = [v.co.z for v in me.vertices]
    length = max(zs) - min(zs)
    want = P["lengthStuds"] * C.STUD
    if abs(length - want) > 0.004:
        raise SystemExit(f"staff length {length:.4f} m differs from {want:.4f} m: tune the PARAMS (no rescaling)")
    if max(zs) > P["zTop"] + 1e-4 or min(zs) < P["zBottom"] - 1e-4:
        raise SystemExit(f"a part leaves the declared z range ({min(zs):.4f}..{max(zs):.4f} vs {P['zBottom']}..{P['zTop']})")
    gr, gz = grip_measure(me, P)
    if gr >= GRIP_LIMIT_M:
        raise SystemExit(f"grip zone radius {gr:.4f} m (at z {gz:.3f}) >= {GRIP_LIMIT_M:.4f} m")
    pts["gripRadiusM"] = gr
    me.update()
    paint(me, P, pts)
    e = bpy.data.objects.new("SpellOrigin", None)
    e.empty_display_type, e.empty_display_size = "ARROWS", 0.03
    e.location = pts["SpellOrigin"]
    a.collection.objects.link(e)
    e.parent = a.root
    bpy.context.view_layer.update()
    return a.collection, handle, pts, C.check_asset(a.collection)


# ---------------------------------------------------------------- spec
def write_spec(path, aid, d):
    P, lo, hi = PARAMS[aid], d["lo"], d["hi"]
    size, centre = hi - lo, (lo + hi) / 2
    studs = A.vec(size / C.STUD, 3)
    pdict = {k: v for k, v in d["pts"].items() if isinstance(v, Vector)}
    ren = A.points_in(pdict, centre, A.to_rendered)
    gr = d["pts"]["gripRadiusM"]
    spec = {
        "id": aid, "kind": "WEAPON", "name": P["name"], "category": "weapon", "weaponType": P["weaponType"],
        "class": P["class"], "people": P["people"], "arsenalId": P["arsenalId"], "tags": P["tags"],
        "status": "wip - model built locally in Blender only, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + vertex colours + local previews; no FBX, no Studio import, no upload, no src/ edits",
        "source": A.rel(d["blend"]), "sourceSha256": A.sha256(d["blend"]),
        "generator": GENERATOR, "generatorParams": f"PARAMS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": "procedural, own design (no film, book or game staff copied); no external mesh, texture or concept-board pixels",
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "origin": "grip (nominal grip centre at the Blender origin; the held position slides inside the grip zone)",
        "triangles": d["tris"], "vertexCount": d["verts"], "maxTriangles": P["maxTris"],
        "triangleBudgetNote": "5000 triangles: this EXCEEDS the 3000 weapon limit and the 4000 accessory limit of "
                              "docs/WEAPON-ARSENAL.md (line ~37), so the staff is NOT accessory-ready. A decimated or "
                              "simplified variant is needed before it could be shipped as an accessory.",
        "dimensions": {"sizeM": A.vec(size), "sizeStuds": studs},
        "meshSha256": d["hash"], "geometryDeterministic": True,
        "geometryDeterministicNote": "the generator builds twice per run and aborts on a different mesh hash (vertices, "
                                     "faces, material indices, colours); --hash-only repeats it in a separate process. "
                                     "File hashes of the .blend are not claimed to be reproducible.",
        "lengthM": A.r(size.z), "lengthStuds": A.r(size.z / C.STUD, 3), "designLengthStuds": P["lengthStuds"],
        "arsenalRow": {"id": "O15", "name": "Totem staff", "requires": "skull, bones, length 5.5 studs",
                       "satisfied": {"skull": True, "bones": True, "lengthStuds": A.r(size.z / C.STUD, 3)},
                       "note": "docs/WEAPON-ARSENAL.md row O15; the planned-weapon-o15 placeholder sidecar was removed"},
        "scaleNote": "no rescaling in the generator",
        "hands": "one or two (staff)",
        "grip": {"zone": {"halfLengthM": P["gripHalfM"], "halfLengthStuds": A.r(P["gripHalfM"] / C.STUD, 3),
                          "note": "plain shaft, three leather wraps, no knot, no charm, centre line on the handle axis"},
                 "handleAxis": "the Blender Z axis through the origin",
                 "maxRadiusFromHandleAxisM": A.r(gr, 5), "maxRadiusFromHandleAxisStuds": A.r(gr / C.STUD, 4),
                 "limitStuds": GRIP_LIMIT_STUDS, "limitM": A.r(GRIP_LIMIT_M, 5),
                 "measuredOver": "every vertex of the joined Handle mesh with |z| <= zone half length, INCLUDING wraps, "
                                 "measured from the handle axis (not from the shaft centre line)",
                 "limitSource": "tools/gen/characters/hands.py POSES['grip']['rc'] (clear radius of the grip channel)"},
        "gripOffsetStuds": ren["grip"]["fromBboxCentre"]["studs"],
        "gripOffsetNote": f"grip centre relative to the bbox centre, predicted-rendered axes; {A.PRED}",
        "edge": "none", "edgeNote": "a staff is a blunt focus; damage values are not part of the model",
        "bbox": {"buildMinM": A.vec(lo), "buildMaxM": A.vec(hi), "sizeM": A.vec(size)},
        "orientation": {
            "build": "staff along Z (crown +Z), grip at the origin, root-claw foot at -Z, skull, bones and feathers face front (-Y)",
            "raw": "raw FBX would equal build (x, y, z) in cm; no FBX is written for this asset yet",
            "predictedRendered": "(-x, y, -z): crown on part-local -Z. " + A.PRED, "status": A.PRED},
        "collision": "no separate collision mesh; Studio would use a thin box or capsule along the shaft (not authored)",
        "attachments": {"status": A.PRED, "inBlend": True, "inFbx": False, "note": P["attachmentNote"],
                        "SpellOrigin": ren["SpellOrigin"]},
        "points": {"raw": {"unit": "metres", **A.points_in(pdict, centre, A.to_raw)},
                   "predictedRendered": {"status": A.PRED, **ren}},
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2]} for m in P["materials"].values()],
        "vertexColours": {"attribute": COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB",
                          "glowNote": "the seed stone glows only as a hot vertex colour (white-yellow centre, orange rim); "
                                      "no Neon material, no particles. The Cycles preview adds emission to the amber slot only."},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"], "tris": d["qa"].get("tris"),
               "materials": d["qa"].get("materials"), "openEdges": d["qa"].get("open"),
               "nonmanifold": d["qa"].get("nonmanifold")},
        "previews": {"paths": d["previews"], "tracked": False,
                     "renderer": "Cycles CPU, studio lights, vertex-colour preview material (local, not Roblox rendering)"},
        "notDone": ["texture bake", "UV map", "FBX export", "icon", "upload", "Studio import",
                    "WeaponDefs row, Grip data or item", "collision geometry"],
        "notVerified": ["orientation, scale, pivot and attachments in Studio",
                        "vertex colours and the glow in Roblox", "grip fit in the hand (only the Blender character preview)"],
        "weaknesses": WEAKNESSES,
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


WEAKNESSES = [
    "vertex colours only: no UVs or texture; bark grain, moss and leaf variation are noise, not authored",
    "the glow is a hot vertex colour; whether it reads as light in Roblox is unverified and no Neon or particle is used",
    "about 5000 triangles: over the 3000 weapon and 4000 accessory limits, so not accessory-ready",
    "the skull (about 7 cm wide) and the cord details read in close-ups; at game distance the crown, skull and feathers carry the silhouette",
    "all shells overlap instead of being welded; the mesh is not a single manifold shell",
    "no FBX, no collision, no Studio check yet",
]


# ---------------------------------------------------------------- main
def targets(aid):
    return (REPO / f"assets/source/{aid}.blend", REPO / f"assets/specs/{aid}.json",
            REPO / f"assets/previews/{aid}")


def run(aid, args):
    blend, spec, prev = targets(aid)
    first = A.mesh_hash(build(aid)[1].data)
    coll, handle, pts, qa = build(aid)
    digest = A.mesh_hash(handle.data)
    if first != digest:
        raise SystemExit(f"geometry is not deterministic: {first} != {digest}")
    if args.hash_only:
        want = json.loads(spec.read_text(encoding="utf-8"))["meshSha256"]
        if want != digest:
            raise SystemExit(f"mesh hash {digest} differs from the spec {want}")
        print(f"HASH OK {aid} {digest}")
        return
    print(json.dumps({k2: v for k2, v in qa.items() if k2 != "collection"}, default=str))
    me = handle.data
    print(f"TRIS {A.tris_of(me)} grip radius {pts['gripRadiusM']:.5f} m ({pts['gripRadiusM'] / C.STUD:.4f} studs, limit {GRIP_LIMIT_STUDS})")
    if args.no_save:
        import druid_render
        druid_render.render_staff_views(handle, REPO / "assets/previews" / f"{aid}-scratch", pts, COLOR_ATTR, quick=True)
        return
    if not qa["ok"]:
        raise SystemExit("QA failed; nothing saved")
    d = {"pts": pts, "hash": digest, "qa": qa, "tris": A.tris_of(me), "verts": len(me.vertices), "blend": blend,
         "lo": Vector([min(v.co[i] for v in me.vertices) for i in range(3)]),
         "hi": Vector([max(v.co[i] for v in me.vertices) for i in range(3)])}
    import druid_blend
    druid_blend.save_clean(blend)  # scanned temp file replaces the target only when clean, before previews and the spec
    import druid_render
    d["previews"] = druid_render.render_staff_views(handle, prev, pts, COLOR_ATTR)
    write_spec(spec, aid, d)
    print(f"DONE {aid} tris={d['tris']} verts={d['verts']} hash={digest}")


def main():
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_staff_orc_druid.py --")
    ap.add_argument("--only", choices=sorted(PARAMS), action="append", help="asset id (default: all)")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--hash-only", action="store_true")
    ap.add_argument("--no-save", action="store_true", help="debug: build and render quick previews into <id>-scratch, save nothing else")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.force and not args.only:
        ap.error("--force needs --only <asset id>")
    ids = args.only or sorted(PARAMS)
    if not args.hash_only and not args.force and not args.no_save:
        there = [A.rel(p) for aid in ids for p in targets(aid) if p.exists()]
        if there:
            raise SystemExit(f"refusing to overwrite without --only <asset id> --force: {', '.join(there)}")
    for aid in ids:
        run(aid, args)


if __name__ == "__main__":
    main()
