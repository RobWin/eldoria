"""Elven moonwood staff (E15), one mage staff, local build only: no upload, no Studio, no src/ edits.

One parameter table per asset id (PARAMS); a sibling staff copies this file and changes the table and, where the
silhouette differs, build(). Runs inside Blender's bundled Python (set PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_staff_elf.py -- --only eldoria-weapon-staff-elf-moonwood-v1 [--force]

  --force       overwrite an existing .blend, spec, previews and FBX (refused otherwise); needs --only
  --hash-only   build in memory, compare the mesh hash with the spec, write nothing

Design: a slender pale moonwood shaft with a gentle S-curve in the Y-Z plane, green cord grip between two thin mithril
bands, a tapered mithril-capped butt, and at the top a crook of two wooden arms that end in leaf blades and cradle a
faceted pale crystal (bright vertex colours stand for glow; no Neon, no particles). Two hanging charms (leaf, feather).

Frames (metres unless noted; 1 stud = 0.28 m), same convention as tools/gen/build_bow_set.py
  build (.blend)      staff along Z (crystal head +Z), S-curve and crook in the Y-Z plane (crook opens toward +Y),
                      thin dimension along X, origin = centre of the grip.
  raw FBX             (x, y, z) of the build frame, in cm: head raw +Z, crook raw +Y.
  predicted rendered  (-x, y, -z): head on part-local -Z, crook +Y. PREDICTED only, derived from the other weapon
                      sets, not measured in Studio for this mesh.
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
import common as C  # noqa: E402

COLOR_ATTR = "EldoriaBake"
CM = 100.0
MAX_MATERIALS = 5
PRED = "PREDICTED - not measured in Studio"

PARAMS = {
    "eldoria-weapon-staff-elf-moonwood-v1": {
        "name": "Elven moonwood staff v1",
        "arsenalId": "E15",
        "people": "elf",
        "weaponType": "staff",
        "class": "mage",
        "lengthStuds": 5.6,
        "maxTris": 3000,
        "seed": 15,
        "sides": 10,  # points round the shaft
        # centre line of the shaft in the Y-Z plane: z, y (hermite). S-curve: bows back below the grip, forward above.
        "centre": [(-0.56, 0.000), (-0.46, -0.010), (-0.30, -0.026), (-0.14, -0.018), (0.00, 0.000), (0.14, 0.018),
                   (0.32, 0.030), (0.48, 0.024), (0.60, 0.012), (0.64, 0.008)],
        "radius": [(-0.50, 0.0098), (-0.30, 0.0106), (0.00, 0.0110), (0.30, 0.0104), (0.52, 0.0108), (0.64, 0.0130)],
        "shaftStations": [-0.470, -0.380, -0.280, -0.180, -0.080, 0.020, 0.120, 0.220, 0.320, 0.420, 0.520, 0.585,
                          0.625, 0.650],
        "buttCap": [(0.0, -0.560), (0.0042, -0.5585), (0.0082, -0.5400), (0.0112, -0.5050), (0.0130, -0.4700),
                    (0.0140, -0.4500), (0.0126, -0.4420)],
        "gripHalf": 0.155,
        "gripTurns": 14,
        "gripSegs": 8,
        "gripStrand": 0.0048,
        "gripBands": [-0.165, 0.165],  # thin mithril bands at both ends of the grip
        "ringZ": 0.585,  # thin mithril band under the collar
        "collar": [(0.0134, 0.598), (0.0163, 0.608), (0.0170, 0.622), (0.0156, 0.640), (0.0138, 0.653)],
        # crook arms: path in (y, z), radius start -> end, then a leaf blade that continues the last tangent
        "armFront": {
            "path": [(0.008, 0.625), (0.014, 0.675), (0.038, 0.740), (0.064, 0.805), (0.074, 0.865), (0.064, 0.915),
                     (0.044, 0.948)],
            "r": (0.0125, 0.0045), "leaf": (0.068, 0.030, 0.0030, 0.34)},
        "armRear": {
            "path": [(0.008, 0.625), (0.004, 0.672), (-0.014, 0.730), (-0.029, 0.790), (-0.032, 0.835),
                     (-0.024, 0.868)],
            "r": (0.0095, 0.0034), "leaf": (0.042, 0.018, 0.0024, -0.30)},
        "crystal": {"z": 0.790, "ringZ": 0.775, "sides": 6,
                    # half-turn alternating rings give the facets: dz, circumradius, phase (deg)
                    "rings": [(-0.105, 0.0, 0), (-0.062, 0.018, 0), (-0.010, 0.034, 30), (0.045, 0.032, 0),
                              (0.090, 0.016, 30), (0.130, 0.0, 0)]},
        "ring": (0.0036, 14),  # minor radius, segments of the mithril ring that holds the crystal in the arms
        "cup": [(0.0100, 0.650), (0.0150, 0.672), (0.0230, 0.700), (0.0270, 0.725), (0.0225, 0.737), (0.0, 0.737)],
        # small wooden leaves at the foot of the crystal: tilt from Z (deg), side (+-X)
        "sepals": {"z": 0.668, "tilt": 30.0, "length": 0.078, "width": 0.032, "thick": 0.0030, "curve": 0.25},
        # small leaf buds on the shaft: z, side (+-X), length, width
        "buds": [(0.300, -1, 0.058, 0.020), (0.415, 1, 0.050, 0.018)],
        # hanging charms: cord start (offset from the centre line at z), drop, blade (length, width, thick, curve)
        "charms": {
            "leaf": {"z": 0.598, "x": -0.0138, "drop": 0.060, "blade": (0.072, 0.032, 0.0028, 0.18), "normalDeg": 40.0},
            "feather": {"z": 0.598, "x": 0.0138, "drop": 0.050, "blade": (0.120, 0.026, 0.0022, 0.14), "normalDeg": 20.0},
        },
        "materials": {
            "wood": ("Moonwood | pale wood", "#E2D9C2", 0.65),
            "silver": ("Moonwood | mithril", "#D6DDE5", 0.3, 1.0),
            "green": ("Moonwood | green cord and leaf", "#3F7058", 0.8),
            "crystal": ("Moonwood | moon crystal", "#CDF3FF", 0.2),
            "feather": ("Moonwood | feather", "#F4F7F6", 0.8),
        },
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "SpellOrigin is the centre of the crystal; it lies off the bbox centre line because of the crook.",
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
    return Vector((v[0], v[1], v[2]))


def to_rendered(v):
    return Vector((-v[0], v[1], -v[2]))


def hermite(table, z, col=1):
    """C1 interpolation of table[*][col] over table[*][0], clamped at both ends."""
    n = len(table)
    if z <= table[0][0]:
        return table[0][col]
    if z >= table[-1][0]:
        return table[-1][col]
    i = next(k for k in range(n - 1) if z <= table[k + 1][0])

    def slope(k):
        a, b = max(k - 1, 0), min(k + 1, n - 1)
        return (table[b][col] - table[a][col]) / (table[b][0] - table[a][0])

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


def catmull(pts, per=3):
    """Uniform Catmull-Rom through pts (Vectors), `per` samples per segment, end points kept."""
    ext = [pts[0] * 2 - pts[1]] + list(pts) + [pts[-1] * 2 - pts[-2]]
    out = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        for k in range(per):
            t = k / per
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(pts[-1].copy())
    return out


def lathe_curve(profile, sides, phase=0.0, yfun=None):
    """Revolve [(radius, z), ...] about a centre line x = 0, y = yfun(z); radius 0 = pole."""
    bm = bmesh.new()
    angs = [math.radians(phase) + 2 * math.pi * i / sides for i in range(sides)]
    rings = []
    for rad, z in profile:
        yc = yfun(z) if yfun else 0.0
        if rad <= 1e-6:
            rings.append([bm.verts.new((0.0, yc, z))])
        else:
            rings.append([bm.verts.new((rad * math.cos(t), yc + rad * math.sin(t), z)) for t in angs])
    C._bridge(bm, rings)
    return bm


def leaf_bm(length, width, thick, curve):
    """Leaf blade along local +Z, width along local X, thickness along local Y; diamond sections, pole at both ends.
    curve = tip offset along +X as a fraction of the length."""
    sections = []
    for s in (0.0, 0.16, 0.38, 0.60, 0.80, 0.93, 1.0):
        cx = curve * length * s * s
        if s in (0.0, 1.0):
            sections.append((s * length, [(cx, 0.0)]))
            continue
        w = width * 0.5 * math.sin(math.pi * s ** 0.8) ** 0.85
        t = thick * math.sin(math.pi * s ** 0.9) ** 0.7 + 0.0004
        sections.append((s * length, [(cx - w, 0.0), (cx, t), (cx + w, 0.0), (cx, -t)]))
    return C.bm_loft(sections)


def leaf_matrix(base, axis, normal):
    """Local (x, y, z) -> width, normal, axis; width = normal x axis, so the basis is right-handed."""
    a = Vector(axis).normalized()
    n = Vector(normal)
    n = (n - a * n.dot(a)).normalized()
    w = n.cross(a).normalized()
    m = Matrix((w, n, a)).transposed().to_4x4()
    m.translation = Vector(base)
    return m


class Staff:
    def __init__(self, P):
        self.P = P

    def y(self, z):
        return hermite(self.P["centre"], z, 1)

    def rad(self, z):
        return hermite(self.P["radius"], z, 1)


# ---------------------------------------------------------------- build
def build_staff(a, P):
    S = Staff(P)
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    sides = P["sides"]
    pts = {}

    # shaft
    path = [Vector((0.0, S.y(z), z)) for z in P["shaftStations"]]
    C.emit(a, "shaft", C.bm_tube(path, [S.rad(z) for z in P["shaftStations"]], sides), M["wood"], smooth=True, angle=50)

    # butt cap
    C.emit(a, "butt cap", lathe_curve(P["buttCap"], sides, 0.0, S.y), M["silver"], smooth=True, angle=55)

    # cord grip: one helical strand, triangular section
    z0, z1, turns, segs = -P["gripHalf"], P["gripHalf"], P["gripTurns"], P["gripSegs"]
    n = turns * segs
    helix, rads = [], []
    for j in range(n + 1):
        t = j / n
        z = z0 + (z1 - z0) * t
        ang = 2 * math.pi * turns * t
        rc = S.rad(z) + 0.0013
        helix.append(Vector((rc * math.cos(ang), S.y(z) + rc * math.sin(ang), z)))
        rads.append(0.0 if j in (0, n) else P["gripStrand"])
    C.emit(a, "grip wrap", C.bm_tube(helix, rads, 3), M["green"], smooth=False)

    # thin mithril bands
    for i, z in enumerate(P["gripBands"] + [P["ringZ"]]):
        prof = [(S.rad(z) + 0.0036, z - 0.0065), (S.rad(z) + 0.0062, z - 0.0040), (S.rad(z) + 0.0062, z + 0.0040),
                (S.rad(z) + 0.0036, z + 0.0065)]
        C.emit(a, f"band {i}", lathe_curve(prof, sides, 0.0, S.y), M["silver"], smooth=True, angle=55)
    C.emit(a, "collar", lathe_curve(P["collar"], sides, 0.0, S.y), M["silver"], smooth=True, angle=55)

    # crook: two arms that end in leaf blades
    arms = {}
    for key in ("armFront", "armRear"):
        A = P[key]
        ctrl = [Vector((0.0, y, z)) for y, z in A["path"]]
        pl = catmull(ctrl, 3)
        total, cum = 0.0, [0.0]
        for p, q in zip(pl, pl[1:]):
            total += (q - p).length
            cum.append(total)
        r0, r1 = A["r"]
        radii = [r0 + (r1 - r0) * (c / total) ** 0.85 for c in cum]
        C.emit(a, key, C.bm_tube(pl, radii, 7), M["wood"], smooth=True, angle=50)
        tang = (pl[-1] - pl[-3]).normalized()
        length, width, thick, curve = A["leaf"]
        base = pl[-1] - tang * 0.006
        C.emit(a, key + " leaf", leaf_bm(length, width, thick, curve),
               M["wood"], leaf_matrix(base, tang, (1, 0, 0)), smooth=False)
        arms[key] = (pl, base + tang * length)

    def arm_y(key, z):
        pl = arms[key][0]
        for p, q in zip(pl, pl[1:]):
            if p.z <= z <= q.z:
                return p.y + (q.y - p.y) * (z - p.z) / (q.z - p.z)
        raise SystemExit(f"{key} does not reach z={z}")

    # crystal and the mithril ring that holds it between the arms
    cz = P["crystal"]["ringZ"]
    yf, yr = arm_y("armFront", cz), arm_y("armRear", cz)
    yc, ring_r = (yf + yr) / 2, (yf - yr) / 2
    zc = P["crystal"]["z"]
    secs = []
    for dz, rad, ph in P["crystal"]["rings"]:
        if rad <= 1e-6:
            secs.append((dz, [(0.0, 0.0)]))
        else:
            k = P["crystal"]["sides"]
            secs.append((dz, [(rad * math.cos(math.radians(ph) + 2 * math.pi * i / k),
                               rad * math.sin(math.radians(ph) + 2 * math.pi * i / k)) for i in range(k)]))
    C.emit(a, "crystal", C.bm_loft(secs), M["crystal"], Matrix.Translation((0.0, yc, zc)), smooth=False)
    minor, seg = P["ring"]
    ring = [Vector((ring_r * math.cos(2 * math.pi * i / seg), yc + ring_r * math.sin(2 * math.pi * i / seg), cz))
            for i in range(seg)]
    C.emit(a, "crystal ring", C.bm_tube(ring, minor, 4, closed=True), M["silver"], smooth=False)

    def ycup(z):
        t = min(1.0, max(0.0, (z - 0.650) / 0.060))
        return S.y(0.64) + (yc - S.y(0.64)) * t * t * (3 - 2 * t)

    C.emit(a, "calyx", lathe_curve(P["cup"], P["crystal"]["sides"], 0.0, ycup), M["silver"], smooth=False)

    # wooden sepals at the foot of the crystal, splayed to +-X
    sp = P["sepals"]
    for s in (-1, 1):
        t = math.radians(sp["tilt"])
        axis = Vector((s * math.sin(t), 0.0, math.cos(t)))
        C.emit(a, f"sepal {s}", leaf_bm(sp["length"], sp["width"], sp["thick"], sp["curve"] * -s),
               M["wood"], leaf_matrix(Vector((s * 0.012, yc, sp["z"])), axis, (0, 1, 0)), smooth=False)

    # leaf buds sprouting from the shaft
    for i, (bz, side, bl, bw) in enumerate(P["buds"]):
        t = math.radians(38.0)
        base = Vector((side * S.rad(bz) * 0.8, S.y(bz), bz))
        C.emit(a, f"bud {i}", leaf_bm(bl, bw, 0.0026, 0.2 * side), M["wood"],
               leaf_matrix(base, (side * math.sin(t), 0.0, math.cos(t)), (0, 1, 0)), smooth=False)

    # hanging charms
    for key, ch in P["charms"].items():
        z = ch["z"]
        top = Vector((ch["x"], S.y(z), z))
        dx = math.copysign(0.016, ch["x"])
        cord = [top, top + Vector((dx * 0.5, 0.0, -ch["drop"] * 0.5)), top + Vector((dx, 0.0, -ch["drop"]))]
        C.emit(a, f"{key} cord", C.bm_tube(cord, 0.0017, 3), M["green"], smooth=False)
        length, width, thick, curve = ch["blade"]
        nd = math.radians(ch["normalDeg"])
        mat = M["green"] if key == "leaf" else M["feather"]
        C.emit(a, f"{key} charm", leaf_bm(length, width, thick, curve), mat,
               leaf_matrix(cord[-1] + Vector((0, 0, 0.004)), (0, 0, -1), (math.cos(nd), math.sin(nd), 0)), smooth=False)

    pts.update({
        "grip": Vector((0, 0, 0)), "gripUpperEnd": Vector((0, S.y(P["gripHalf"]), P["gripHalf"])),
        "gripLowerEnd": Vector((0, S.y(-P["gripHalf"]), -P["gripHalf"])),
        "buttTip": Vector((0, S.y(P["buttCap"][0][1]), P["buttCap"][0][1])),
        "SpellOrigin": Vector((0, yc, zc + 0.5 * (P["crystal"]["rings"][0][0] + P["crystal"]["rings"][-1][0]))),
        "crystalTop": Vector((0, yc, zc + P["crystal"]["rings"][-1][0])),
        "crystalBottom": Vector((0, yc, zc + P["crystal"]["rings"][0][0])),
        "crookFrontTip": arms["armFront"][1], "crookRearTip": arms["armRear"][1],
    })
    return pts


def length_factor(zs, P):
    """Exact length: a small z scale absorbs the leaf tip and the cap."""
    k = P["lengthStuds"] * C.STUD / (max(zs) - min(zs))
    if not 0.97 < k < 1.03:
        raise SystemExit(f"length correction out of range: {k}")
    return k


# ---------------------------------------------------------------- colour
def paint(me, P):
    """Per-corner colours (linear): material base x grain / facets / glow."""
    keys = {v[0]: k for k, v in P["materials"].items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [C.rgb(P["materials"][k][1]) for k in kinds]
    ca = me.color_attributes.new(COLOR_ATTR, "BYTE_COLOR", "CORNER")
    seed = P["seed"]
    zc, half = P["crystal"]["z"] * P["_k"], P["crystal"]["rings"][-1][0] * P["_k"]
    data = []
    for p in me.polygons:
        kind = kinds[p.material_index]
        n = p.normal
        facet = noise.noise(Vector((p.center.x * 90 + seed, p.center.y * 90, p.center.z * 60)))
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            own = list(base[p.material_index])
            if kind == "wood":
                g = 1.0 + 0.28 * noise.noise(Vector((v.x * 70 + seed, v.y * 60, v.z * 11)))
                if abs(v.z) < 0.18:
                    g *= 0.9  # handled
                cool = min(1.0, max(0.0, (v.z + 0.4) / 1.4))  # warmer pale at the butt, cooler toward the crook
                own = [own[0] * (1.0 - 0.07 * cool), own[1] * (1.0 + 0.01 * cool), own[2] * (1.0 + 0.08 * cool)]
            elif kind == "crystal":
                d = min(1.0, abs(v.z - zc) / abs(half))
                glow = 1.0 - d  # whitest around the middle, which reads as the glow
                g = 1.0 + 0.10 * (n.z * 0.5 + 0.5) + 0.10 * facet
                own = [c + (1.0 - c) * 0.75 * glow for c in own]
            elif kind == "silver":
                g = 0.92 + 0.22 * noise.noise(Vector((v.x * 90, v.y * 90, v.z * 60 + seed)))
            elif kind == "green":
                g = 1.0 + 0.35 * noise.noise(Vector((v.x * 50, v.y * 50, v.z * 70 + seed)))
            else:
                g = 0.94 + 0.16 * noise.noise(Vector((v.x * 60, v.y * 60, v.z * 40 + seed)))
            data += [min(1.0, max(0.0, c * g)) for c in own] + [1.0]
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0


# ---------------------------------------------------------------- build entry
def build(aid):
    """Fresh scene -> (collection, Handle object, named points, QA)."""
    P = dict(PARAMS[aid])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    a = C.begin_asset(lib, aid, P["name"], kind="WEAPON", origin="grip", max_tris=P["maxTris"],
                      props={"roblox_import": "own export in tools/gen/build_staff_elf.py; FBX in cm, 1 stud = 28 cm",
                             "attachment_point": "SpellOrigin = crystal centre (empty)", "eldoria_origin": "grip"})
    pts = build_staff(a, P)
    handle = C.join(a, list(a.objects), "Handle")
    handle.name = handle.data.name = "Handle"
    me = handle.data
    k = length_factor([v.co.z for v in me.vertices], P)
    me.transform(Matrix.Diagonal((1, 1, k, 1)))
    pts = {n: Vector((p.x, p.y, p.z * k)) for n, p in pts.items()}
    P["_k"] = k
    me.update()
    paint(me, P)
    for name in ("SpellOrigin",):
        e = bpy.data.objects.new(name, None)
        e.empty_display_type, e.empty_display_size = "ARROWS", 0.03
        e.location = pts[name]
        a.collection.objects.link(e)
        e.parent = a.root
    bpy.context.view_layer.update()
    return a.collection, handle, pts, C.check_asset(a.collection), k


# ---------------------------------------------------------------- previews
def render(handle, outdir, P, pts):
    """Workbench views of the baked vertex colours in a temporary scene."""
    outdir.mkdir(parents=True, exist_ok=True)
    cs = [v.co for v in handle.data.vertices]
    lo = Vector([min(c[i] for c in cs) for i in range(3)])
    hi = Vector([max(c[i] for c in cs) for i in range(3)])
    mid, full = (lo + hi) / 2, (hi.z - lo.z) * 1.06
    head = Vector((0, pts["SpellOrigin"].y, pts["SpellOrigin"].z + 0.04))
    shots = [("front", (0, -1, 0), mid, full), ("side", (1, 0, 0), mid, full), ("rear", (0, 1, 0), mid, full),
             ("three-quarter", (-1, -0.8, 0.35), mid, full), ("detail-head", (1, -0.5, 0.2), head, 0.42),
             ("detail-grip", (-1, -0.8, 0.3), Vector((0, 0, 0)), 0.46)]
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
    rd.resolution_x, rd.resolution_y, rd.resolution_percentage = 560, 1000, 100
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
    out.append(contact_sheet(outdir, ["front", "side", "rear", "three-quarter", "detail-head"]))
    return out


def contact_sheet(dirpath, names):
    import numpy as np

    crops = []
    for nme in names:
        img = bpy.data.images.load(str(dirpath / f"{nme}.png"))
        w, h = img.size
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        bg = px[2, 2, :3]
        ys, xs = np.where(np.abs(px[:, :, :3] - bg).sum(axis=2) > 0.02)
        x0, x1 = max(0, xs.min() - 24), min(w, xs.max() + 24)
        y0, y1 = max(0, ys.min() - 12), min(h, ys.max() + 12)
        crops.append(px[y0:y1, x0:x1])
        bpy.data.images.remove(img)
    hmax = max(c.shape[0] for c in crops)
    cols = []
    for c in crops:
        pad = np.empty((hmax, c.shape[1], 4), dtype=np.float32)
        pad[:] = c[2, 2]
        pad[:c.shape[0]] = c
        cols.append(pad)
    sheet = np.hstack(cols)
    out = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0])
    out.pixels = sheet.ravel().tolist()
    out.filepath_raw = str(dirpath / "contact-sheet.png")
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)
    return rel(dirpath / "contact-sheet.png")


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


def check_fbx(path, expect, P):
    """Assert the raw file content (not a Blender re-import); raises on any violated group."""
    info, err = read_fbx(path), []
    names = {k: v[0] for k, v in P["materials"].items()}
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
    if sorted(info["materials"]) != sorted(names.values()) or len(info["materials"]) > MAX_MATERIALS:
        raise SystemExit(f"FBX read-back failed: materials {info['materials']} do not match the parameter table")

    def verts_of(key):
        i = info["materials"].index(names[key])
        return [g["verts"][v] for f, m in zip(g["faces"], g["matIdx"]) if m == i for v in f]

    # head direction: raw +Z end is wood (leaf tip), raw -Z end is the mithril butt; the crook opens toward raw +Y
    allv = [g["verts"][v] for f in g["faces"] for v in f]
    top = max(allv, key=lambda p: p[2])
    bottom = min(allv, key=lambda p: p[2])
    if top not in verts_of("wood"):
        err.append("highest raw vertex is not wood (head not on raw +Z)")
    if bottom not in verts_of("silver"):
        err.append("lowest raw vertex is not the mithril butt cap")
    cv = verts_of("crystal")
    cc = [(max(p[i] for p in cv) + min(p[i] for p in cv)) / 2 / CM for i in range(3)]
    dev = max(abs(a - b) for a, b in zip(cc, expect["crystalCentre"]))
    if dev > 0.002:
        err.append(f"crystal centre {cc} != {expect['crystalCentre']}")
    wy = max(p[1] for p in verts_of("wood")) / CM
    if wy < 0.05:
        err.append("the crook does not open toward raw +Y")
    if g["colorLayers"] != 1 or len(g["colors"]) != 3 * len(g["faces"]):
        err.append("vertex colour layer missing or incomplete")
    mean = [sum(c[i] for c in g["colors"]) / max(1, len(g["colors"])) for i in range(3)]
    if max(abs(a - b) for a, b in zip(mean, expect["meanSrgb"])) > 0.004:
        err.append(f"mean vertex colour {mean} != {expect['meanSrgb']} (sRGB)")
    if err:
        raise SystemExit("FBX read-back failed: " + "; ".join(err))
    size = [b - a for a, b in zip(lo, hi)]
    return {
        "pass": True, "models": [m[0] for m in info["models"]], "geometries": 1,
        "lclTransforms": lcl or "absent (identity)", "unitScaleFactor": info["unit"], "fbxVersion": info["version"],
        "rawBboxMinCm": vec([c * CM for c in lo], 3), "rawBboxMaxCm": vec([c * CM for c in hi], 3),
        "rawSizeCm": vec([c * CM for c in size], 3), "bboxWorstDeviationM": float(f"{worst:.2e}"),
        "triangles": len(g["faces"]), "rawVertexCount": len(g["verts"]), "materials": info["materials"],
        "colourLayers": g["colorLayers"],
        "distinctColours": len({tuple(round(x, 4) for x in c) for c in g["colors"]}), "meanVertexColourSrgb": vec(mean),
        "headOnRawPlusZ": True, "crookOnRawPlusY": True, "crystalCentreRawM": vec(cc),
        "rawVertexSha256": hashlib.sha256(json.dumps([[round(c, 4) for c in p] for p in g["verts"]]).encode()).hexdigest(),
    }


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
    ca = me.color_attributes[COLOR_ATTR]
    expect = {"lo": to_raw([min(v.co[i] for v in me.vertices) for i in range(3)]),
              "hi": to_raw([max(v.co[i] for v in me.vertices) for i in range(3)]), "triangles": tris_of(me),
              "meanSrgb": [sum(d.color_srgb[i] for d in ca.data) / len(ca.data) for i in range(3)],
              "crystalCentre": to_raw(pts["SpellOrigin"])}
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
    spec = {
        "id": aid, "kind": "WEAPON", "name": P["name"], "category": "weapon", "weaponType": P["weaponType"],
        "class": P["class"], "people": P["people"], "arsenalId": P["arsenalId"], "arsenalLengthStuds": P["lengthStuds"],
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + vertex colours + local FBX export; no Studio import, no upload, no src/ edits",
        "source": rel(d["blend"]), "sourceSha256": sha256(d["blend"]),
        "generator": "tools/gen/build_staff_elf.py", "generatorParams": f"PARAMS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": "procedural, own design; no external mesh, texture or concept-board pixels read",
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "blenderVersionNote": "mise.toml pins 5.2.5; this asset was generated with the version above",
        "origin": "grip (centre of the cord grip at the Blender origin)",
        "triangles": d["tris"], "vertexCount": d["verts"], "maxTriangles": P["maxTris"],
        "dimensions": {"sizeM": vec(size), "sizeStuds": studs},
        "meshSha256": d["hash"], "geometryDeterministic": True,
        "geometryDeterministicNote": "the generator builds twice per run and aborts on a different mesh hash (vertices, "
                                     "faces, material indices, colours); --hash-only repeats it in a separate process. "
                                     "File hashes of the .blend and FBX are not claimed to be reproducible.",
        "lengthM": r(size.z), "lengthStuds": r(size.z / C.STUD, 3), "lengthCorrectionFactorZ": r(d["k"], 5),
        "hands": "one or two (staff)",
        "gripOffsetStuds": ren["grip"]["fromBboxCentre"]["studs"],
        "gripOffsetNote": f"grip centre relative to the bbox centre, predicted-rendered axes; {PRED}",
        "edge": "none", "edgeNote": "a staff is a blunt focus; damage values are not part of the model",
        "wearOverlay": "none authored; wear is only the painted vertex-colour variation",
        "expectedMeshSizeStuds": {
            "exportedAxes": studs, "axisOrder": "FBX raw (x, y, z) = (thickness, crook/curve plane, staff length)",
            "predictedRenderedAxes": studs, "unscaledImportWouldBeStuds": vec(size * CM, 2)},
        "fbxUnitNote": "FBX units are cm (UnitScaleFactor 1, 1 stud = 28 cm). An unscaled import is 28x too large; "
                       "expect expectedMeshSizeStuds after a 1/28 scale.",
        "bbox": {"buildMinM": vec(lo), "buildMaxM": vec(hi), "sizeM": vec(size)},
        "orientation": {
            "build": "staff along Z (head +Z), S-curve and crook in the Y-Z plane, crook opens toward +Y, thin dimension X, origin = grip",
            "raw": "raw FBX = build (x, y, z) in cm: head +Z, crook +Y (asserted on the file)",
            "predictedRendered": "(-x, y, -z): working end (crystal head) on part-local -Z, crook +Y, flats on +-X. " + PRED,
            "status": PRED},
        "attachments": {"status": PRED, "inFbx": False, "inBlend": True, "note": P["attachmentNote"],
                        "SpellOrigin": ren["SpellOrigin"]},
        "points": {"raw": {"unit": "metres (x 100 = file values)", **points_in(d["pts"], centre, to_raw)},
                   "predictedRendered": {"status": PRED, **ren}},
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2], "metalness": m[3] if len(m) > 3 else 0.0}
                      for m in P["materials"].values()],
        "vertexColours": {"attribute": COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB",
                          "glowNote": "crystal glow is only brighter vertex colour toward the middle; no Neon material, no particles"},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"]},
        "exports": {"vertexColourFbx": {"path": rel(d["fbx"]), "sha256": sha256(d["fbx"]), "readBack": d["check"]},
                    "tracked": False},
        "previews": {"paths": d["previews"], "tracked": False,
                     "renderer": "Workbench, vertex colours (local preview, not Roblox rendering)",
                     "note": "front looks along +Y at the thin profile, side shows the S-curve and the crook, rear looks along -Y"},
        "notDone": ["texture bake", "UV map", "textured FBX", "icon", "upload", "Studio import",
                    "WeaponDefs row, Grip data or item", "docs/WEAPON-ITEMS.md model table row", "collision geometry",
                    "separate or animated charms"],
        "notVerified": ["orientation, scale, pivot and attachments in Studio",
                        "vertex colours in Roblox (incl. how the glow reads)",
                        "crook and crystal facing (PREDICTED, not measured)", "grip fit in the hand"],
        "weaknesses": d["weaknesses"],
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


WEAKNESSES = [
    "flat colours and vertex colours only: no UVs, no wood grain texture; in the Workbench previews the crystal reads "
    "pale grey-blue rather than glowing, because the studio light shades it (the vertex colours themselves are near white "
    "in the middle); how it reads in Roblox is unknown and no Neon is used by design",
    "the S-curve is only about 6 cm peak to peak (about 0.2 stud), so it reads as gentle, as intended, but can be lost at "
    "small icon size or at game distance",
    "leaf blades are diamond-section lofts without veins; the big crook leaf renders olive-dark in some views",
    "charms and buds are rigid, unanimated and overlap the shaft instead of being welded; the pale feather has low "
    "contrast against the pale wood",
    "the grip wrap is one helical strand with dark gaps, not individual cords, and a hand is not checked against it",
    "crystal facets are a simple 6-sided lofted shape with alternating ring phases, not a cut gem; the collar and calyx "
    "read slightly bulb-like",
    "front view (looking along the crook plane) is slender but plain; the crook is only readable from side and three-quarter",
    "all shells overlap instead of being welded; the mesh is not a single manifold shell",
]


# ---------------------------------------------------------------- main
def targets(aid):
    return (REPO / f"assets/source/{aid}.blend", REPO / f"assets/specs/{aid}.json",
            REPO / f"assets/previews/{aid}", REPO / f"assets/export/handoff/{aid}/{aid}.fbx")


def run(aid, args):
    blend, spec, prev, fbx = targets(aid)
    first = mesh_hash(build(aid)[1].data)
    coll, handle, pts, qa, k = build(aid)
    digest = mesh_hash(handle.data)
    if first != digest:
        raise SystemExit(f"geometry is not deterministic: {first} != {digest}")
    if args.hash_only:
        want = json.loads(spec.read_text(encoding="utf-8"))["meshSha256"]
        if want != digest:
            raise SystemExit(f"mesh hash {digest} differs from the spec {want}")
        print(f"HASH OK {aid} {digest}")
        return
    print(json.dumps({k2: v for k2, v in qa.items() if k2 != "collection"}, default=str))
    if not qa["ok"]:
        raise SystemExit("QA failed; nothing saved")
    me = handle.data
    d = {"pts": pts, "hash": digest, "qa": qa, "tris": tris_of(me), "verts": len(me.vertices), "blend": blend, "k": k,
         "weaknesses": WEAKNESSES,
         "lo": Vector([min(v.co[i] for v in me.vertices) for i in range(3)]),
         "hi": Vector([max(v.co[i] for v in me.vertices) for i in range(3)])}
    C.save_blend(blend)
    hits = C.scan_blend_for_absolute_paths(blend)
    if hits:
        blend.unlink()
        raise SystemExit(f"absolute paths in the .blend, file removed: {hits}")
    d["previews"] = render(handle, prev, PARAMS[aid], pts)
    d["fbx"] = fbx
    d["check"] = export_fbx(handle, pts, fbx, PARAMS[aid])
    write_spec(spec, aid, d)
    print(f"DONE {aid} tris={d['tris']} verts={d['verts']} hash={digest}")
    print("READBACK " + json.dumps(d["check"]))


def main():
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_staff_elf.py --")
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
