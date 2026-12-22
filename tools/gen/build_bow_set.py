"""Parametric bow generator (bandit short bow, arsenal B09; elven yew recurve, arsenal E14).

One parameter table per asset id (PARAMS) and one builder per family (BUILDERS), so further bows or a
crossbow can be added later. Local build only: no upload, no Studio, no src/ edits. Runs inside Blender's
bundled Python (set PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_bow_set.py -- --only eldoria-weapon-bow-bandit-shortbow-v1 [--force]

  --force       overwrite an existing .blend and spec (refused otherwise); needs --only
  --hash-only   build in memory, compare the mesh hash with the spec, write nothing

Frames (metres unless noted; 1 stud = 0.28 m)
  build (.blend)      limbs Z (upper tip +Z), arrow flies toward +Y, string on -Y, thickness X, origin =
                      grip centre. The arrow rest is on -X: the left side for a right-handed archer.
  raw FBX             (x, y, z) of the build frame, in cm: upper tip raw +Z, string raw -Y, rest raw -X.
  predicted rendered  (-x, y, -z): upper tip on part-local -Z like the other weapon sets. PREDICTED only,
                      derived from their convention, not measured in Studio for this mesh.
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
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402

COLOR_ATTR = "EldoriaBake"
CM = 100.0
MAX_MATERIALS = 5

PARAMS = {
    "eldoria-weapon-bow-bandit-shortbow-v1": {
        "family": "selfbow",
        "name": "Bandit short bow v1",
        "arsenalId": "B09",
        "lengthStuds": 4.0,
        "maxTris": 1500,
        "seed": 9,
        "sides": 8,  # points per stave cross-section
        # upper limb, mirrored for the lower one: z, centre line y, half width x, half thickness y
        "limb": [
            (0.000, 0.000, 0.0170, 0.0190), (0.060, 0.000, 0.0200, 0.0195), (0.130, -0.004, 0.0235, 0.0165),
            (0.210, -0.022, 0.0225, 0.0140), (0.300, -0.057, 0.0200, 0.0125), (0.390, -0.105, 0.0165, 0.0112),
            (0.460, -0.144, 0.0135, 0.0102), (0.500, -0.157, 0.0120, 0.0096), (0.530, -0.153, 0.0112, 0.0092),
            (0.560, -0.134, 0.0085, 0.0075),
        ],
        "stations": [0.035, 0.060, 0.095, 0.130, 0.175, 0.220, 0.270, 0.320, 0.370, 0.415, 0.455, 0.485, 0.503],
        "wobble": 0.0022,
        "nockZ": 0.522,
        "nockGroove": 0.0068,
        "gripHalf": 0.056,
        "gripTurns": 6,
        "shelfZ": 0.070,
        "shelfTop": 0.128,
        "shelfCutX": -0.0045,
        "stringRadius": 0.0030,
        "bindings": [(0.185, 0.017, 3), (-0.155, 0.015, 3), (-0.330, 0.026, 4)],  # z, half length, coils
        "stubs": [(0.292, 1), (-0.243, -1)],  # pruned twig: z, x side
        "materials": {
            "wood": ("Bow | rough wood", "#80592F", 0.85), "dark": ("Bow | dark wood", "#4C321F", 0.8),
            "cut": ("Bow | cut wood", "#D2A468", 0.8), "leather": ("Bow | dark leather", "#452A1E", 0.75),
            "hemp": ("Bow | hemp", "#BBA373", 0.95),
        },
        # material keys the FBX read-back looks for; "notch" is None when the cut has no colour of its own
        "roles": {"stave": ("wood", "dark", "cut"), "notch": "cut", "pad": "leather", "string": "hemp"},
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "ArrowNock is the string centre and lies below the rest; stringLevelWithRest is the point "
                          "on the string that keeps the arrow level.",
    },
    "eldoria-weapon-bow-elf-yewrecurve-v1": {
        "family": "recurve",
        "name": "Elven yew recurve bow v1",
        "arsenalId": "E14",
        "lengthStuds": 5.0,
        "maxTris": 1500,
        "seed": 14,
        "sides": 10,
        # z, centre line y, half width x, half thickness y; the last row lies beyond the tip so the slope stays true
        "limb": [
            (0.000, 0.000, 0.0130, 0.0170), (0.060, 0.001, 0.0138, 0.0172), (0.105, 0.006, 0.0165, 0.0180),
            (0.150, 0.009, 0.0165, 0.0158), (0.200, 0.003, 0.0178, 0.0122), (0.290, -0.030, 0.0185, 0.0104),
            (0.390, -0.084, 0.0165, 0.0094), (0.480, -0.136, 0.0138, 0.0086), (0.545, -0.164, 0.0116, 0.0082),
            (0.590, -0.170, 0.0102, 0.0080), (0.628, -0.158, 0.0090, 0.0078), (0.660, -0.128, 0.0080, 0.0076),
            (0.685, -0.088, 0.0074, 0.0074), (0.700, -0.056, 0.0070, 0.0072), (0.712, -0.030, 0.0070, 0.0072),
        ],
        "wobble": 0.0,
        "stations": [0.020, 0.110, 0.155, 0.205, 0.270, 0.360, 0.450, 0.515, 0.556, 0.586, 0.612, 0.633, 0.652],
        "skip": [0.020, -0.155],  # stations left out on one side only, to stay under the cap
        "tip": 0.692,
        "nockZ": 0.671,
        "nockGroove": 0.0042,
        "gripHalf": 0.055,
        "gripTurns": 4,
        "shelfZ": 0.072,
        "shelfTop": 0.132,
        "shelfCutX": -0.0035,
        "stringRadius": 0.0025,
        # z, half length, (material per segment)
        "bindings": [(0.176, 0.013, ("silver", "leather", "silver")), (-0.176, 0.013, ("silver", "leather", "silver")),
                     (0.500, 0.011, ("silver", "silver")), (-0.500, 0.011, ("silver", "silver"))],
        # look: elf section header of the weapon arsenal plan ("pale steel, silver, green leather, pale wood"); green is
        # common.py PALETTES silverwood "cloth", silver is neutral "silver"
        "grain": 0.35,
        "handled": 0.12,
        "materials": {
            "wood": ("Elf bow | pale yew", "#E2C38E", 0.6), "dark": ("Elf bow | dark laminate", "#5F3D25", 0.55),
            "leather": ("Elf bow | green leather", "#3D6B52", 0.7),
            "silver": ("Elf bow | silver thread", "#C9D0D8", 0.35, 1.0),
            "string": ("Elf bow | pale string", "#E4DDC8", 0.8),
        },
        "roles": {"stave": ("wood", "dark"), "notch": None, "pad": "leather", "string": "string"},
        "levelNock": True,
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "ArrowNock already is the point on the string level with the rest (same height as Muzzle), "
                          "so the arrow is level; stringCentre is the point opposite the grip.",
        "views": [("detail-nock", (-1, -0.7, 0.3), "stringUpperEnd", 0.12),
                  ("detail-tip", (1, 0, 0), "stringUpperLift", 0.26)],
    },
}


# ---------------------------------------------------------------- helpers
def r(x, nd=4):
    return round(float(x), nd) + 0.0


def vec(v, nd=4):
    return [r(c, nd) for c in v]


def both(v):
    return {"m": vec(v), "studs": vec([c / C.STUD for c in v], 3)}


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def rel(p):
    return Path(p).resolve().relative_to(REPO).as_posix()


def to_raw(v):
    """build -> raw FBX axes (metres)."""
    return Vector((v[0], v[1], v[2]))


def to_rendered(v):
    """build -> PREDICTED rendered part-local axes (metres)."""
    return Vector((-v[0], v[1], -v[2]))


def hermite(table, z, col):
    """C1 interpolation of table[*][col] over table[*][0], clamped at both ends."""
    n = len(table)
    if z <= table[0][0]:
        return table[0][col]
    if z >= table[-1][0]:
        return table[-1][col]
    i = next(k for k in range(n - 1) if z <= table[k + 1][0])

    def slope(k):
        a, b = max(k - 1, 0), min(k + 1, n - 1)
        return (table[b][col] - table[a][col]) / (table[b][0] - table[a][0]) if k else 0.0

    z0, z1 = table[i][0], table[i + 1][0]
    h = z1 - z0
    t = (z - z0) / h
    return ((2 * t ** 3 - 3 * t ** 2 + 1) * table[i][col] + (t ** 3 - 2 * t ** 2 + t) * h * slope(i)
            + (-2 * t ** 3 + 3 * t ** 2) * table[i + 1][col] + (t ** 3 - t ** 2) * h * slope(i + 1))


def mesh_hash(me):
    h = hashlib.sha256()
    h.update(json.dumps([round(c, 6) for v in me.vertices for c in v.co]).encode())
    h.update(json.dumps([list(p.vertices) + [p.material_index] for p in me.polygons]).encode())
    ca = me.color_attributes[COLOR_ATTR]
    h.update(json.dumps([[round(c, 4) for c in d.color] for d in ca.data]).encode())
    return h.hexdigest()


def tris_of(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


def skin(rings, mat_of=None):
    """Closed loft through equally sized rings; mat_of(ring index, side index) -> material index."""
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(rings[0])
    for i, (a, b) in enumerate(zip(vr, vr[1:])):
        for k in range(n):
            f = bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
            f.material_index = mat_of(i, k) if mat_of else 0
    lo, hi = bm.faces.new(list(reversed(vr[0]))), bm.faces.new(vr[-1])
    if mat_of:
        lo.material_index, hi.material_index = mat_of(0, 0), mat_of(len(rings) - 2, 0)
    return bm


# ---------------------------------------------------------------- self bow
class Limb:
    """Centre line and cross-section of the whole stave (z may be negative = lower limb)."""

    def __init__(self, P):
        self.P, self.t = P, P["limb"]

    def centre(self, z):
        # the wobble fades out at the grip and at the nocks, so the string stays in the plane x = 0
        a = abs(z)
        fade = max(0.0, math.sin(math.pi * min(1.0, max(0.0, (a - 0.09) / (self.P["nockZ"] - 0.09)))))
        seed = self.P["seed"]
        wx = noise.noise(Vector((z * 9.0, seed * 1.7, 0.3))) * self.P["wobble"] * 2.0 * fade
        wy = noise.noise(Vector((z * 11.0, 4.1, seed * 2.3))) * self.P["wobble"] * fade
        return Vector((wx, hermite(self.t, a, 1) + wy, z))

    def half(self, z):
        return hermite(self.t, abs(z), 2), hermite(self.t, abs(z), 3)

    def normal(self, z):
        """Unit normal in the YZ plane toward the back of the bow (+Y at the grip)."""
        d = self.centre(z + 0.004) - self.centre(z - 0.004)
        return Vector((0.0, d.z, -d.y)).normalized()

    def ring(self, z, hw, ht, tilt=0.0, jitter=0.0, xcut=None):
        """P["sides"] points round the stave; k counter-clockwise seen from +Z, starting next to +X."""
        half = 180.0 / self.P["sides"]
        c, n = self.centre(z), self.normal(z)
        t = Vector((1, 0, 0)).cross(n)
        out = []
        for k in range(self.P["sides"]):
            a = math.radians(half + 2 * half * k)
            px, py = math.cos(a) / math.cos(math.radians(half)), math.sin(a) / math.cos(math.radians(half))
            j = 1.0 + jitter * noise.noise(Vector((z * 31.0, k * 2.7, self.P["seed"] * 0.9)))
            p = c + Vector((px * hw * j, 0, 0)) + n * (py * ht * j) + t * (tilt * (px + 0.8 * py))
            if xcut is not None:
                p.x = max(p.x, xcut)
            out.append(p)
        return out


def side_sets(n):
    """Index sets for an n-sided ring: faces on -X, belly faces (string side), rearmost and next ring points."""
    step = 2 * math.pi / n
    sf = [math.sin(step * (k + 1)) for k in range(n)]  # face k lies between the points k and k + 1
    sv = [math.sin(step * (k + 0.5)) for k in range(n)]
    left = n // 2 - 1
    return {"left": {left - 1, left, left + 1}, "belly": {k for k in range(n) if sf[k] < -0.5},
            "flank": {left, n - 1}, "rear": {k for k in range(n) if sv[k] < -0.8},
            "nearRear": {k for k in range(n) if -0.8 <= sv[k] < -0.2}}


def add_coils(a, limb, name, z0, half, coils, mat, over, tilt=0.0, crest=0.5, valley=0.2, swell=0.0,
              sink=0.003):
    """Wrapped cord (crest 0.5) or overlapping strap (crest near 1): a ridged sleeve, one ridge per coil."""
    rings = []
    pitch = 2 * half / coils

    def add(z, grow):
        hw, ht = limb.half(z)
        grow += swell * math.cos(0.5 * math.pi * (z - z0) / half)
        rings.append(limb.ring(z, hw + grow, ht + grow, tilt=tilt))

    add(z0 - half, -sink)
    for i in range(coils):
        zb = z0 - half + i * pitch
        add(zb + crest * pitch, over)
        if i < coils - 1:
            add(zb + pitch, over * valley)
    add(z0 + half, -sink)
    return C.emit(a, name, skin(rings), mat, smooth=True, angle=28)


def build_selfbow(a, P):
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    limb = Limb(P)
    S = side_sets(P["sides"])
    nz, groove = P["nockZ"], P["nockGroove"]
    tip = P["limb"][-1][0]

    # stave: one closed loft from the lower to the upper tip, notch cut into the -X side above the grip
    st = []  # z, half width, half thickness, x cut, zone
    for s in (-1, 1):
        for z in P["stations"]:
            if s > 0 and P["shelfZ"] - 0.012 < z < P["shelfTop"] + 0.012:
                continue
            st.append((s * z, *limb.half(z), None, "limb"))
        for dz, w in ((-0.0115, None), (-0.0055, groove), (0.0055, groove), (0.0115, None)):
            hw, ht = limb.half(nz + dz)
            st.append((s * (nz + dz), w or hw, ht, None, "tip" if dz > 0 else "limb"))
        hw, ht = limb.half(tip)
        st.append((s * (tip - 0.010), hw * 1.12, ht * 1.08, None, "tip"))
        st.append((s * tip, hw * 0.55, ht * 0.55, None, "tip"))
    sz, top, cut = P["shelfZ"], P["shelfTop"], P["shelfCutX"]
    for z, x, zone in ((sz - 0.001, None, "ledge"), (sz, cut, "cut"), (0.5 * (sz + top), cut, "cut"),
                       (top, cut, "cut"), (top + 0.022, None, "limb")):
        st.append((z, *limb.half(z), x, zone))
    st.sort(key=lambda s: s[0])
    rings = [limb.ring(z, hw, ht, jitter=0.0 if abs(z) < 0.15 or abs(z) > 0.49 else 0.16, xcut=x)
             for z, hw, ht, x, _ in st]

    def mat_of(i, k):
        z0, z1 = st[i], st[i + 1]
        if (z0[4] == "tip" and z1[4] == "tip"):
            return 1
        if "cut" in (z0[4], z1[4]) and k in S["left"]:  # faces on -X
            return 2
        return 1 if k in S["belly"] else 0  # belly (string side) is the darker heartwood

    C.emit(a, "stave", skin(rings, mat_of), [M["wood"], M["dark"], M["cut"]], smooth=True, angle=38)

    # arrow rest: leather pad on the ledge, overhanging to -X
    hw, ht = limb.half(sz)
    pad = [(-hw - 0.0125, -0.013), (-hw - 0.0125, 0.013), (-hw + 0.004, 0.0165), (cut + 0.003, 0.0165),
           (cut + 0.003, -0.0165), (-hw + 0.004, -0.0165)]
    lo = [Vector((x * 0.96, y * 0.86, sz - (0.004 if x < -hw else 0.007))) for x, y in pad]
    mid = [Vector((x, y, sz + 0.0035 + (0.003 if x < -hw else 0.0))) for x, y in pad]
    C.emit(a, "arrow rest", skin([lo, mid]), M["leather"], smooth=False)
    rest = Vector((0.5 * (-hw + cut), 0.0, sz + 0.0035))

    # grip: leather strap wound at an angle, a thicker end roll at the bottom
    add_coils(a, limb, "grip wrap", 0.0, P["gripHalf"], P["gripTurns"], M["leather"], 0.0034, tilt=0.0065,
              crest=0.85, valley=0.3, swell=0.0028)
    for i, (z, half, coils) in enumerate(P["bindings"]):
        add_coils(a, limb, f"binding {i}", z, half, coils, M["hemp"], 0.0030, tilt=0.0012)

    # pruned twig stubs: rough, unworked wood
    for i, (z, side) in enumerate(P["stubs"]):
        hw, ht = limb.half(z)
        base = limb.centre(z) + Vector((side * hw * 0.75, 0.2 * ht, 0))
        d = Vector((side, 0.35, 0.55 if z > 0 else -0.55)).normalized()
        u = d.orthogonal().normalized()
        w = d.cross(u)
        rr = [[base + d * dist + (u * math.cos(2 * math.pi * k / 5) + w * math.sin(2 * math.pi * k / 5)) * rad
               for k in range(5)] for dist, rad in ((-0.004, 0.0088), (0.0125, 0.0058))]
        C.emit(a, f"twig stub {i}", skin(rr, lambda _i, _k: 0), M["cut"], smooth=False)

    # string: straight between the nocks, touching the belly just inside them like on a real recurved tip
    rad = P["stringRadius"]
    belly = min(p.y for z, hw, ht, _, _ in st if 0.46 < abs(z) <= nz for p in limb.ring(z, hw, ht))
    ys = belly - rad * 0.5
    serve = rad * 1.55
    prof = [(-nz, rad), (-0.052, rad), (-0.049, serve), (0.112, serve), (0.115, rad), (nz, rad)]
    srings = [[Vector((q * math.cos(math.pi * (0.25 + 0.5 * k)), ys + q * math.sin(math.pi * (0.25 + 0.5 * k)), z))
               for k in range(4)] for z, q in prof]
    C.emit(a, "string", skin(srings), M["hemp"], smooth=False)
    # string loops in the nock grooves, widened toward the string so that they carry it
    for s in (-1, 1):
        hw, ht = limb.half(nz)
        reach = (limb.centre(nz).y - ht) - (ys - rad)
        lrings = []
        for dz, g in ((-0.0085, -0.002), (-0.0045, 0.0034), (0.0, 0.0010), (0.0045, 0.0034),
                      (0.0085, -0.002)):
            ring = limb.ring(s * nz + dz, groove + g, ht + g)
            lrings.append([p + Vector((0, -reach if k in S["rear"] else (-0.4 * reach if k in S["nearRear"] else 0), 0))
                           for k, p in enumerate(ring)])
        C.emit(a, f"string loop {s}", skin(lrings), M["hemp"], smooth=True, angle=28)

    # clear gap between string and stave inside the nocks
    gap = min(p.y for z, hw, ht, _, _ in st if abs(z) < 0.40 for p in limb.ring(z, hw, ht)) - (ys + serve)
    if gap < 0.02:
        raise SystemExit(f"string too close to the stave: {gap:.4f} m")
    return {
        "grip": Vector((0, 0, 0)), "gripUpperEnd": Vector((0, 0, P["gripHalf"])),
        "gripLowerEnd": Vector((0, 0, -P["gripHalf"])),
        "ArrowNock": Vector((0, ys, 0)), "Muzzle": rest,
        "stringUpperEnd": Vector((0, ys, nz)), "stringLowerEnd": Vector((0, ys, -nz)),
        "stringLevelWithRest": Vector((0, ys, rest.z)),
    }


# ---------------------------------------------------------------- recurve
def add_spiral(a, surface, name, half, turns, segs, mat, over):
    """One continuous leather strap wound as a helix; triangular section, the crest leans to the upper edge."""
    pitch = 2 * half / (turns + 1.15)
    total = turns * segs
    rings = []
    for j in range(total + 1):
        zc = -half + pitch * (0.575 + j / segs)
        fade = min(1.0, (j + 1) / 3, (total + 1 - j) / 3)
        rings.append([surface(zc + dz * pitch, g)[j % segs]
                      for dz, g in ((-0.575, 0.0003), (0.22, over * fade), (0.575, 0.0003))])
    return C.emit(a, name, skin(rings), mat, smooth=True, angle=50)


def sweep4(path, radii):
    """Square section swept along a path in the plane x = 0; returns the rings."""
    out = []
    for i, (p, q) in enumerate(zip(path, radii)):
        d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        n = Vector((0.0, d.z, -d.y))  # toward the back of the bow
        h = q * math.sqrt(0.5)
        out.append([p + Vector((sx * h, 0, 0)) + n * (sy * h) for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1))])
    return out


def bvh(obj):
    me = obj.data
    return BVHTree.FromPolygons([v.co.copy() for v in me.vertices], [tuple(p.vertices) for p in me.polygons])


def check_string(string, solids, contact, reach):
    """The string must not cut into any solid, and its nodes past the lift-off must lie on the stave belly."""
    tree = bvh(string)
    for o in solids:
        hits = tree.overlap(bvh(o))
        if hits:
            raise SystemExit(f"string penetrates {o.name}: {len(hits)} face pairs")
    stave = bvh(solids[0])
    gaps = [stave.find_nearest(p)[3] for p in contact]
    # overlap() only sees crossing faces, so also prove that no node lies inside the stave
    for p in contact:
        co, normal, _, _ = stave.find_nearest(p)
        if (p - co).dot(normal) <= 0:
            raise SystemExit(f"string node inside the stave at {vec(p)}")
    if max(gaps) > reach:
        raise SystemExit(f"string floats {max(gaps):.4f} m off the belly past the lift-off point")


def build_recurve(a, P):
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    limb = Limb(P)
    S = side_sets(P["sides"])
    nz, groove, tip = P["nockZ"], P["nockGroove"], P["tip"]

    def along(z, ds):
        """z after moving ds along the (steep) centre line."""
        n = limb.normal(z)
        return z + ds * n.y

    # stave: one closed loft; the shelf is cut into the -X side above the grip only
    st = []  # z, half width, half thickness, x cut, zone
    for s in (-1, 1):
        for z in P["stations"]:
            if s * z in P["skip"] or (s > 0 and P["shelfZ"] - 0.008 < z < P["shelfTop"] + 0.024):
                continue
            st.append((s * z, *limb.half(z), None, "limb"))
        for ds, w, f in ((-0.0085, None, 1.12), (-0.0035, groove, 1.0), (0.0035, groove, 1.0), (0.0085, None, 1.08)):
            z = along(nz, ds)
            hw, ht = limb.half(z)
            st.append((s * z, w or hw * f, ht * f, None, "tip"))
        hw, ht = limb.half(tip)
        st.append((s * tip, hw * 0.45, ht * 0.45, None, "cap"))
    sz, top, cut = P["shelfZ"], P["shelfTop"], P["shelfCutX"]
    for z, x, zone in ((sz - 0.001, None, "ledge"), (sz, cut, "cut"), (0.5 * (sz + top), cut, "cut"),
                       (top, cut, "cut"), (top + 0.020, None, "limb")):
        st.append((z, *limb.half(z), x, zone))
    st.sort(key=lambda q: q[0])
    rings = [limb.ring(z, hw, ht, xcut=x) for z, hw, ht, x, _ in st]

    def surface(z, grow):
        """Ring on the real (faceted) stave surface at height z, pushed outward by grow."""
        i = next(q for q in range(len(st) - 1) if st[q][0] <= z <= st[q + 1][0])
        t = (z - st[i][0]) / (st[i + 1][0] - st[i][0])
        ring = [p.lerp(q, t) for p, q in zip(rings[i], rings[i + 1])]
        mid = sum(ring, Vector()) / len(ring)
        return [p + (p - mid).normalized() * grow for p in ring]

    def mat_of(i, k):
        zones = (st[i][4], st[i + 1][4])
        if "cap" in zones:
            return 2  # silver tip
        if zones == ("tip", "tip"):
            return 1  # dark nock overlay
        if "cut" in zones and k in S["left"]:
            return 0
        return 1 if k in S["flank"] else 0  # the laminate line runs along both edges

    stave = C.emit(a, "stave", skin(rings, mat_of), [M["wood"], M["dark"], M["silver"]], smooth=True,
                   angle=50)
    solids = [stave]

    # leather pad on the shelf, overhanging to -X
    hw, ht = limb.half(sz)
    cy = limb.centre(sz).y
    pad = [(-hw - 0.0085, -0.007), (-hw - 0.0085, 0.007), (-hw + 0.004, 0.0135), (cut + 0.003, 0.0135),
           (cut + 0.003, -0.0135), (-hw + 0.004, -0.0135)]
    lo = [Vector((x * 0.96, cy + y * 0.86, sz - (0.002 if x < -hw else 0.006))) for x, y in pad]
    mid = [Vector((x, cy + y, sz + 0.0030 + (0.0025 if x < -hw else 0.0))) for x, y in pad]
    solids.append(C.emit(a, "arrow rest", skin([lo, mid]), M["leather"], smooth=False))
    rest = Vector((0.5 * (-hw + cut), cy, sz + 0.0030))

    solids.append(add_spiral(a, surface, "grip wrap", P["gripHalf"], P["gripTurns"], P["sides"], M["leather"], 0.0032))
    for i, (z0, half, keys) in enumerate(P["bindings"]):
        n = len(keys)
        rr = [surface(z0 - half + 2 * half * j / n, 0.0007 if j in (0, n) else 0.0022) for j in range(n + 1)]
        names = sorted(set(keys))
        solids.append(C.emit(a, f"binding {i}", skin(rr, lambda q, _k, nn=names, kk=keys: nn.index(kk[q])),
                             [M[q] for q in names], smooth=True, angle=60))

    # string: straight between the two lift-off points, then lying on the belly up to the nocks
    rad = P["stringRadius"]
    off = rad * math.sqrt(0.5) + 0.0004
    belly = []  # (belly point, outward normal) on the upper limb, taken from the real stave rings
    inner, end = along(nz, -0.0040), along(nz, 0.0040)  # skip the first groove ring, end inside the string loop
    for (z, _, _, _, _), ring in zip(st, rings):
        if 0.40 < z < inner or nz < z < end:
            rear = min(p.dot(limb.normal(z)) for p in ring)
            c, n = limb.centre(z), limb.normal(z)
            belly.append((c + n * (rear - c.dot(n)), -n))
    lift = min(range(len(belly)), key=lambda i: belly[i][0].y)
    ys = belly[lift][0].y - off
    onlimb = [Vector((0, ys, belly[lift][0].z))] + [p + n * off for p, n in belly[lift + 1:]]
    if len(onlimb) < 4 or max(p.y for p in onlimb) - ys < 0.03:
        raise SystemExit("the string does not follow the recurved tip")
    serve = rad * 1.5
    straight = [(rest.z - 0.095, rad), (rest.z - 0.092, serve), (rest.z + 0.052, serve), (rest.z + 0.055, rad)]
    up = [(p, rad) for p in onlimb]
    nodes = [(Vector((0, p.y, -p.z)), q) for p, q in reversed(up)] + [(Vector((0, ys, z)), q) for z, q in straight] + up
    string = C.emit(a, "string", skin(sweep4([p for p, _ in nodes], [q for _, q in nodes])), M["string"], smooth=False)
    mirrored = [Vector((0, p.y, -p.z)) for p in onlimb]
    check_string(string, solids, onlimb + mirrored, off + 0.0010)

    # string loops: seated in the nock grooves, thicker on the belly where they take the string end
    for s in (-1, 1):
        rr = []
        for ds, g in ((-0.0042, -0.0012), (0.0, 0.0026), (0.0042, -0.0012)):
            z = along(nz, ds)
            _, ht = limb.half(z)
            n = limb.normal(s * z)
            extra = 0.0034 if ds == 0.0 else 0.0016
            rr.append([p - n * (extra if k in S["rear"] else 0.0)
                       for k, p in enumerate(limb.ring(s * z, groove + g, ht + g))])
        C.emit(a, f"string loop {s}", skin(rr), M["string"], smooth=True, angle=60)

    if min(p.y for q, ring in zip(st, rings) if abs(q[0]) < 0.45 for p in ring) - (ys + serve) < 0.02:
        raise SystemExit("string too close to the stave")
    return {
        "grip": Vector((0, 0, 0)), "gripUpperEnd": Vector((0, 0, P["gripHalf"])),
        "gripLowerEnd": Vector((0, 0, -P["gripHalf"])),
        "ArrowNock": Vector((0, ys, rest.z)), "Muzzle": rest, "stringCentre": Vector((0, ys, 0)),
        "stringUpperLift": onlimb[0], "stringLowerLift": mirrored[0],
        "stringUpperEnd": onlimb[-1], "stringLowerEnd": mirrored[-1],
        "stringLevelWithRest": Vector((0, ys, rest.z)),
    }


BUILDERS = {"selfbow": build_selfbow, "recurve": build_recurve}


# ---------------------------------------------------------------- colour
def paint(me, P):
    """Per-corner colours (linear): material base x wood grain / wear / contact shading."""
    keys = {v[0]: k for k, v in P["materials"].items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [C.rgb(P["materials"][k][1]) for k in kinds]
    ca = me.color_attributes.new(COLOR_ATTR, "BYTE_COLOR", "CORNER")
    data = []
    seed = P["seed"]
    for p in me.polygons:
        kind = kinds[p.material_index]
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            if kind in ("wood", "dark"):
                g = 1.0 + P.get("grain", 0.75) * noise.noise(Vector((v.x * 70 + seed, v.y * 45, v.z * 13)))
                low = 1.0 - P.get("handled", 0.28)
                g *= low + (1.0 - low) * min(1.0, max(0.0, (abs(v.z) - P["gripHalf"]) / 0.05))  # handled, dark near grip
            elif kind == "leather":
                g = 1.0 + 0.35 * noise.noise(Vector((v.x * 40, v.y * 40, v.z * 55 + seed)))
                g *= 1.25 if v.y > 0.012 else 1.0
            elif kind == "cut":
                g = 0.92 + 0.3 * noise.noise(Vector((v.x * 60, v.y * 60, v.z * 25 + seed)))
            else:
                g = 0.95 + 0.25 * noise.noise(Vector((v.x * 90, v.y * 90, v.z * 60 + seed)))
            data += [min(1.0, max(0.0, c * g)) for c in base[p.material_index]] + [1.0]
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0


# ---------------------------------------------------------------- build
def build(aid):
    """Fresh scene -> (collection, Handle object, named points, QA)."""
    P = PARAMS[aid]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    a = C.begin_asset(lib, aid, P["name"], kind="WEAPON", origin="grip", max_tris=P["maxTris"],
                      props={"roblox_import": "own export in tools/gen/build_bow_set.py; FBX in cm, 1 stud = 28 cm"})
    pts = BUILDERS[P["family"]](a, P)
    handle = C.join(a, list(a.objects), "Handle")
    handle.name = handle.data.name = "Handle"
    me = handle.data
    # exact length: a small z scale absorbs the slanted tip ends
    zs = [v.co.z for v in me.vertices]
    k = P["lengthStuds"] * C.STUD / (max(zs) - min(zs))
    if not 0.98 < k < 1.02:
        raise SystemExit(f"length correction out of range: {k}")
    me.transform(Matrix.Diagonal((1, 1, k, 1)))
    pts = {n: Vector((p.x, p.y, p.z * k)) for n, p in pts.items()}
    if P.get("levelNock") and abs(pts["ArrowNock"].z - pts["Muzzle"].z) > 1e-6:
        raise SystemExit("ArrowNock is not level with Muzzle")
    me.update()
    paint(me, P)
    for name in ("ArrowNock", "Muzzle"):
        e = bpy.data.objects.new(name, None)
        e.empty_display_type, e.empty_display_size = "ARROWS", 0.03
        e.location = pts[name]
        a.collection.objects.link(e)
        e.parent = a.root
    bpy.context.view_layer.update()
    return a.collection, handle, pts, C.check_asset(a.collection)


# ---------------------------------------------------------------- previews
def render(handle, outdir, P, pts):
    """Workbench views of the baked vertex colours in a temporary scene; returns the four standard views + details."""
    outdir.mkdir(parents=True, exist_ok=True)
    cs = [v.co for v in handle.data.vertices]
    lo = Vector([min(c[i] for c in cs) for i in range(3)])
    hi = Vector([max(c[i] for c in cs) for i in range(3)])
    mid, full = (lo + hi) / 2, (hi.z - lo.z) * 1.08
    shots = [("front", (0, -1, 0), mid, full), ("side", (1, 0, 0), mid, full), ("rear", (0, 1, 0), mid, full),
             ("three-quarter", (-1, 0.8, 0.45), mid, full),
             ("detail-grip", (-1, 0.7, 0.5), Vector((0, 0, 0.05)), 0.30),
             ("detail-nock", (-1, -0.7, 0.3), Vector((0, lo.y + 0.02, hi.z - 0.05)), 0.16)]
    own = [(n, d, pts[p], scale) for n, d, p, scale in P.get("views", [])]
    shots = [s for s in shots if s[0] not in {o[0] for o in own}] + own
    scene = bpy.data.scenes.new("QA | render")
    world = bpy.data.worlds.new("QA | world")
    world.color = (0.33, 0.34, 0.36)
    cam = bpy.data.objects.new("QA | camera", bpy.data.cameras.new("QA | camera"))
    scene.collection.objects.link(handle)
    scene.collection.objects.link(cam)
    scene.world, scene.camera = world, cam
    rd = scene.render
    rd.engine = "BLENDER_WORKBENCH"
    rd.threads_mode, rd.threads = "FIXED", C.RENDER_THREADS
    rd.resolution_x, rd.resolution_y, rd.resolution_percentage = 700, 1000, 100
    rd.image_settings.file_format = "PNG"
    rd.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "VERTEX"
    sh.show_cavity, sh.cavity_type = True, "BOTH"
    scene.display.render_aa = "16"
    cam.data.type = "ORTHO"
    cam.data.clip_start, cam.data.clip_end = 0.01, 20
    out = []
    for name, d, target, scale in shots:
        d = Vector(d).normalized()
        cam.location = target + d * 4
        cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        cam.data.ortho_scale = scale
        rd.filepath = str(outdir / f"{name}.png")
        bpy.ops.render.render(write_still=True, scene=scene.name)
        out.append(rel(outdir / f"{name}.png"))
    bpy.data.scenes.remove(scene)
    return out


# ---------------------------------------------------------------- FBX
def read_fbx(path):
    from io_scene_fbx import parse_fbx

    root, version = parse_fbx.parse(str(path))

    def find(e, key):
        return [c for c in e.elems if c.id == key]

    def props70(e):
        return {p.props[0].decode(): list(p.props[4:]) for b in find(e, b"Properties70") for p in b.elems}

    objects = find(root, b"Objects")[0]
    models = [(e.props[1].split(b"\x00\x01")[0].decode(), e.props[2].decode(), props70(e))
              for e in find(objects, b"Model")]
    geoms = []
    for e in find(objects, b"Geometry"):
        v = list(find(e, b"Vertices")[0].props[0])
        g = {"verts": [v[i:i + 3] for i in range(0, len(v), 3)], "faces": [], "matIdx": [], "colors": [],
             "colorLayers": len(find(e, b"LayerElementColor"))}
        face = []
        for i in find(e, b"PolygonVertexIndex")[0].props[0]:
            face.append(i if i >= 0 else -i - 1)
            if i < 0:
                g["faces"].append(face)
                face = []
        for lay in find(e, b"LayerElementMaterial"):
            g["matIdx"] = list(find(lay, b"Materials")[0].props[0])
        for lay in find(e, b"LayerElementColor"):
            c = list(find(lay, b"Colors")[0].props[0])
            g["colors"] = [c[4 * i:4 * i + 3] for i in find(lay, b"ColorIndex")[0].props[0]]
        geoms.append(g)
    mats = [e.props[1].split(b"\x00\x01")[0].decode() for e in find(objects, b"Material")]
    return {"version": version, "models": models, "geoms": geoms, "materials": mats,
            "unit": props70(find(root, b"GlobalSettings")[0]).get("UnitScaleFactor", [None])[0]}


def check_notch(stave, band):
    """One-sided shelf: inside the band the stave is cut back on raw -X at +Z, but not at the mirrored -Z."""
    a, b = band[0] + 0.2 * (band[1] - band[0]), band[1] - 0.2 * (band[1] - band[0])
    upper = [p[0] for p in stave if a <= p[2] <= b]
    lower = [p[0] for p in stave if a <= -p[2] <= b]
    if not upper or not lower:
        return "no stave vertices in the notch band", None
    ext = {"notchBandRawZCm": [r(a, 3), r(b, 3)], "minRawXUpperCm": r(min(upper), 3),
           "minRawXMirroredLowerCm": r(min(lower), 3)}
    if not -min(upper) < 0.6 * -min(lower):
        return f"no one-sided notch on raw -X / +Z: {ext}", ext
    if abs(max(upper) - max(lower)) > 0.25 * max(lower):
        return f"the stave is also changed on raw +X in the notch band: {ext}", ext
    return None, ext


def check_fbx(path, expect, P):
    """Assert the raw file content (not a Blender re-import); raises on the first violated group."""
    info, err = read_fbx(path), []
    names, roles = {k: v[0] for k, v in P["materials"].items()}, P["roles"]
    if [m[:2] for m in info["models"]] != [("Handle", "Mesh")] or len(info["geoms"]) != 1:
        raise SystemExit(f"FBX must hold one mesh Model 'Handle', got {[m[:2] for m in info['models']]}")
    lcl = {k: v for k, v in info["models"][0][2].items() if k.startswith("Lcl ")}
    for k, v in lcl.items():
        ident = 1.0 if k == "Lcl Scaling" else 0.0
        if any(abs(c - ident) > 1e-6 for c in v):
            err.append(f"residual {k} {v}")
    g = info["geoms"][0]
    lo = [min(p[i] for p in g["verts"]) / CM for i in range(3)]
    hi = [max(p[i] for p in g["verts"]) / CM for i in range(3)]
    worst = max(abs(a - b) for a, b in zip(lo + hi, list(expect["lo"]) + list(expect["hi"])))
    if worst > 1e-4:
        err.append(f"bbox deviates by {worst} m")
    if info["unit"] != 1.0:
        err.append(f"UnitScaleFactor {info['unit']} != 1 (cm)")
    if len(g["faces"]) != expect["triangles"] or any(len(f) != 3 for f in g["faces"]):
        err.append(f"triangles {len(g['faces'])} != {expect['triangles']}")

    def verts_of(names):
        ids = {info["materials"].index(n) for n in names}
        return [g["verts"][i] for f, m in zip(g["faces"], g["matIdx"]) if m in ids for i in f]

    if sorted(info["materials"]) != sorted(names.values()) or len(info["materials"]) > MAX_MATERIALS:
        err.append(f"materials {info['materials']} do not match the parameter table")
        raise SystemExit("FBX read-back failed: " + "; ".join(err))
    size = [b - a for a, b in zip(lo, hi)]
    if not size[0] < size[1] < size[2]:
        err.append(f"axes: expected thickness X < arrow axis Y < limbs Z, got {size}")
    # asymmetry: the notch and the whole leather overhang sit on raw +Z / raw -X
    stave = verts_of([names[k] for k in roles["stave"]])
    problem, extents = check_notch(stave, [z * CM for z in expect["notchBand"]])
    if problem:
        err.append(problem)
    notch = [p for p in verts_of([names[roles["notch"]]]) if abs(p[2]) < 15.0] if roles["notch"] else None
    if notch is not None and (not notch or min(p[2] for p in notch) <= 0):
        err.append("arrow-rest notch is not on the raw +Z side of the grip")
    core = [p for p in stave if abs(p[2]) < 4.0]
    off = [abs(min(p[i] for p in core) + max(p[i] for p in core)) / 2 for i in (0, 1)] if core else [99.0]
    if max(off) > 0.2:
        err.append(f"grip is not centred on the origin: {off} cm")
    leather = verts_of([names[roles["pad"]]])
    pad_x = min(p[0] for p in leather)
    if not (pad_x < -max(p[0] for p in leather) and max(p[2] for p in leather if p[0] < pad_x + 0.1) > 0):
        err.append("arrow-rest pad does not overhang on raw -X above the grip")
    hemp = verts_of([names[roles["string"]]])
    centre = [p for p in hemp if abs(p[0]) < 0.6 and p[1] < expect["stringY"] * CM + 0.6]
    if not centre or expect["stringY"] >= 0 or min(p[1] for p in g["verts"]) != min(p[1] for p in centre + hemp):
        err.append("string is not the rearmost part on raw -Y")
    if g["colorLayers"] != 1 or len(g["colors"]) != 3 * len(g["faces"]):
        err.append("vertex colour layer missing or incomplete")
    mean = [sum(c[i] for c in g["colors"]) / max(1, len(g["colors"])) for i in range(3)]
    if max(abs(a - b) for a, b in zip(mean, expect["meanSrgb"])) > 0.004:
        err.append(f"mean vertex colour {mean} != {expect['meanSrgb']} (sRGB)")
    if err:
        raise SystemExit("FBX read-back failed: " + "; ".join(err))
    out = {
        "pass": True, "models": [m[0] for m in info["models"]], "geometries": 1,
        "lclTransforms": lcl or "absent (identity)", "unitScaleFactor": info["unit"], "fbxVersion": info["version"],
        "rawBboxMinCm": vec([c * CM for c in lo], 3), "rawBboxMaxCm": vec([c * CM for c in hi], 3),
        "bboxWorstDeviationM": float(f"{worst:.2e}"), "triangles": len(g["faces"]), "rawVertexCount": len(g["verts"]),
        "materials": info["materials"], "colourLayers": g["colorLayers"],
        "distinctColours": len({tuple(round(x, 4) for x in c) for c in g["colors"]}), "meanVertexColourSrgb": vec(mean),
        "notchCheck": extents,
        "arrowRestPadMinRawXCm": r(pad_x, 3), "stringRawYCm": r(expect["stringY"] * CM, 3),
        "rawVertexSha256": hashlib.sha256(json.dumps([[round(c, 4) for c in p] for p in g["verts"]]).encode()).hexdigest(),
    }
    if notch:
        out["notchRawZCm"] = [r(min(p[2] for p in notch), 3), r(max(p[2] for p in notch), 3)]
    return out


def expectation(me, pts, P):
    """What the FBX must contain, from the triangulated mesh still in the build frame."""
    ca = me.color_attributes[COLOR_ATTR]
    k = pts["gripUpperEnd"].z / P["gripHalf"]  # length correction applied in build()
    return {"lo": to_raw([min(v.co[i] for v in me.vertices) for i in range(3)]),
            "hi": to_raw([max(v.co[i] for v in me.vertices) for i in range(3)]), "triangles": tris_of(me),
            "meanSrgb": [sum(d.color_srgb[i] for d in ca.data) / len(ca.data) for i in range(3)],
            "stringY": pts["ArrowNock"].y, "notchBand": (P["shelfZ"] * k, P["shelfTop"] * k)}


def triangulate(me):
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="FIXED", ngon_method="BEAUTY")
    bm.to_mesh(me)
    bm.free()


def export_fbx(handle, pts, path, P):
    """Changes the in-memory mesh (after the .blend was saved): triangulate, turn, write, read back."""
    me = handle.data
    triangulate(me)
    expect = expectation(me, pts, P)
    # The exporter maps Blender (x, y, z) to raw (x, z, -y); +90 degrees about X first gives raw = build.
    me.transform(Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
    me.update()
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    handle.select_set(True)
    bpy.context.view_layer.objects.active = handle
    res = bpy.ops.export_scene.fbx(
        filepath=str(path), use_selection=True, apply_unit_scale=True, global_scale=1.0, axis_forward="-Z",
        axis_up="Y", bake_space_transform=True, object_types={"MESH"}, use_mesh_modifiers=False,
        add_leaf_bones=False, bake_anim=False, path_mode="STRIP", embed_textures=False, colors_type="SRGB")
    if "FINISHED" not in res:
        raise SystemExit("FBX export failed")
    return check_fbx(path, expect, P)


# ---------------------------------------------------------------- spec
def points_in(pts, centre, fn):
    return {n: {"fromGrip": both(fn(p)), "fromBboxCentre": both(fn(p - centre))} for n, p in pts.items()}


def write_spec(path, aid, d):
    P, lo, hi = PARAMS[aid], d["lo"], d["hi"]
    size, centre = hi - lo, (lo + hi) / 2
    studs = vec(size / C.STUD, 3)
    ren = points_in(d["pts"], centre, to_rendered)
    pred = "PREDICTED - not measured in Studio"
    spec = {
        "id": aid, "kind": "WEAPON", "name": P["name"], "category": "weapon", "arsenalId": P["arsenalId"],
        "arsenalLengthStuds": P["lengthStuds"],
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + vertex colours + local FBX export; no Studio import, no upload, no src/ edits",
        "source": rel(d["blend"]), "sourceSha256": sha256(d["blend"]),
        "generator": "tools/gen/build_bow_set.py", "generatorParams": f"PARAMS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": "procedural, own design, no concept pixels",
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "blenderVersionNote": "mise.toml pins 5.2.5; this asset was generated with the version above",
        "origin": "grip (centre of the hand grip at the Blender origin)",
        "triangles": d["tris"], "vertexCount": d["verts"], "maxTriangles": P["maxTris"],
        "meshSha256": d["hash"], "geometryDeterministic": True,
        "geometryDeterministicNote": "the generator builds twice per run and aborts on a different mesh hash (vertices, "
                                     "faces, material indices, colours); --hash-only repeats it in a separate process. "
                                     "File hashes of the .blend and FBX are not claimed to be reproducible.",
        "lengthM": r(size.z), "lengthStuds": r(size.z / C.STUD, 3), "hands": "two",
        "gripOffsetStuds": ren["grip"]["fromBboxCentre"]["studs"],
        "gripOffsetNote": f"grip centre relative to the bbox centre, predicted-rendered axes; {pred}",
        "edge": "none", "edgeNote": "a bow has no cutting edge",
        "wearOverlay": "none authored; wear is only the painted vertex-colour variation",
        "expectedMeshSizeStuds": {
            "exportedAxes": studs, "axisOrder": "FBX raw (x, y, z) = (thickness, arrow axis, limb length)",
            "predictedRenderedAxes": studs, "unscaledImportWouldBeStuds": vec(size * CM, 2)},
        "fbxUnitNote": "FBX units are cm (UnitScaleFactor 1, 1 stud = 28 cm). An unscaled import is 28x too large; "
                       "expect expectedMeshSizeStuds after a 1/28 scale.",
        "bbox": {"buildMinM": vec(lo), "buildMaxM": vec(hi), "sizeM": vec(size)},
        "frames": {
            "build": "limbs Z (upper tip +Z), arrow toward +Y, string on -Y, arrow rest on -X, origin = grip",
            "raw": "raw FBX = build (x, y, z) in cm: upper tip +Z, string -Y, rest -X (asserted on the file)",
            "predictedRendered": "(-x, y, -z): upper tip on part-local -Z, string -Y, rest +X. " + pred},
        "attachments": {
            "status": pred, "inFbx": False, "inBlend": True,
            "note": P["attachmentNote"],
            "ArrowNock": ren["ArrowNock"], "Muzzle": ren["Muzzle"]},
        "points": {
            "raw": {"unit": "metres (x 100 = file values)", **points_in(d["pts"], centre, to_raw)},
            "predictedRendered": {"status": pred, **ren}},
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2],
                       "metalness": m[3] if len(m) > 3 else 0.0}
                      for m in P["materials"].values()],
        "vertexColours": {"attribute": COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB"},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"]},
        "exports": {"vertexColourFbx": {"path": rel(d["fbx"]), "sha256": sha256(d["fbx"]), "readBack": d["check"]},
                    "tracked": False},
        "previews": {"paths": d["previews"], "tracked": False,
                     "renderer": "Workbench, vertex colours (local preview, not Roblox rendering)",
                     "note": "front looks along +Y and shows the string side; the bow profile is in side"},
        "notDone": ["texture bake", "UV map", "textured FBX", "icon", "upload", "Studio import",
                    "WeaponDefs row, Grip data or item", "separate or animated string, draw deformation, arrow model",
                    "collision geometry"],
        "notVerified": ["orientation, scale, pivot and attachments in Studio", "vertex colours in Roblox",
                        "grip fit in the hand"],
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- main
def targets(aid):
    return REPO / f"assets/source/{aid}.blend", REPO / f"assets/specs/{aid}.json"


def run(aid, args):
    blend, spec = targets(aid)
    first = mesh_hash(build(aid)[1].data)
    coll, handle, pts, qa = build(aid)
    digest = mesh_hash(handle.data)
    if first != digest:
        raise SystemExit(f"geometry is not deterministic: {first} != {digest}")
    if args.hash_only:
        want = json.loads(spec.read_text(encoding="utf-8"))["meshSha256"]
        if want != digest:
            raise SystemExit(f"mesh hash {digest} differs from the spec {want}")
        print(f"HASH OK {aid} {digest}")
        return
    C.print_qa_table([qa])
    if not qa["ok"]:
        raise SystemExit("QA failed; nothing saved")
    me = handle.data
    d = {"pts": pts, "hash": digest, "qa": qa, "tris": tris_of(me), "verts": len(me.vertices), "blend": blend,
         "lo": Vector([min(v.co[i] for v in me.vertices) for i in range(3)]),
         "hi": Vector([max(v.co[i] for v in me.vertices) for i in range(3)])}
    C.save_blend(blend)
    hits = C.scan_blend_for_absolute_paths(blend)
    if hits:
        blend.unlink()
        raise SystemExit(f"absolute paths in the .blend, file removed: {hits}")
    d["previews"] = render(handle, REPO / f"assets/previews/{aid}", PARAMS[aid], pts)
    d["fbx"] = REPO / f"assets/export/handoff/{aid}/{aid}.fbx"
    d["check"] = export_fbx(handle, pts, d["fbx"], PARAMS[aid])
    write_spec(spec, aid, d)
    print(f"DONE {aid} tris={d['tris']} verts={d['verts']} hash={digest}")
    print("READBACK " + json.dumps(d["check"]))


def main():
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_bow_set.py --")
    ap.add_argument("--only", choices=sorted(PARAMS), action="append", help="asset id (default: all)")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--hash-only", action="store_true")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.force and not args.only:
        ap.error("--force needs --only <asset id>")
    ids = args.only or sorted(PARAMS)
    if not args.hash_only and not args.force:
        there = [rel(p) for aid in ids for p in targets(aid) if p.exists()]
        if there:
            raise SystemExit(f"refusing to overwrite without --only <asset id> --force: {', '.join(there)}")
    for aid in ids:
        run(aid, args)


if __name__ == "__main__":
    main()
