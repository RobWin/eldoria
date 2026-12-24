"""Human archmage boss staff, local build only: no upload, no Studio, no src/ edits.

One parameter table per asset id (PARAMS). Structure copied from tools/gen/build_staff_elf.py. Runs inside Blender's
bundled Python (set PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_staff_archmage.py -- --only eldoria-weapon-staff-human-archmage-v1 [--force]

  --force       overwrite an existing .blend, spec, previews and FBX (refused otherwise); needs --only
  --hash-only   build in memory, compare the mesh hash with the spec, write nothing

Design: a blackened ebony shaft with a gnarled slight bend, knots, a spiral of tarnished dark-gold wire on the upper
shaft, tarnished gold bands and an iron-shod butt spike. The head is an ARMILLARY SPHERE: a floating faceted crystal
orb (cold pale cyan-white glow as bright vertex colours, a hint of violet at the edges) with a small glowing inner
core, inside two tilted tarnished-gold rings and a thin glow ring, held by three slender, curved, barbed prongs that
rise from a gold collar on the shaft top. The orb, its core and the glow ring do not touch the prongs (a small gap);
they are separate shells inside the single Handle mesh. No Neon, no particles. Scale is 1 (nothing is rescaled).

Frames (metres unless noted; 1 stud = 0.28 m), same convention as tools/gen/build_bow_set.py
  build (.blend)      staff along Z (head +Z), bend in the Y-Z plane, origin = centre of the grip. Head is three-fold,
                      so there is no crook direction.
  raw FBX             (x, y, z) of the build frame, in cm: head raw +Z.
  predicted rendered  (-x, y, -z): head on part-local -Z. PREDICTED only, not measured in Studio for this mesh.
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
    "eldoria-weapon-staff-human-archmage-v1": {
        "name": "Human archmage staff v1 (boss)",
        "people": "human",
        "weaponType": "staff",
        "class": "mage",
        "tags": ["boss", "archmage", "staff", "weapon", "human"],
        "lengthStuds": 6.5,
        "maxTris": 3000,
        "seed": 61,
        "sides": 8,
        # shaft centre line offsets: z, y and z, x (hermite); both return to 0 at the head so the head is on the axis
        "centreY": [(-0.52, 0.000), (-0.34, -0.014), (-0.10, 0.006), (0.12, 0.022), (0.30, 0.036), (0.48, 0.030),
                    (0.62, 0.008), (0.70, 0.000)],
        "centreX": [(-0.52, 0.000), (-0.20, 0.006), (0.08, -0.004), (0.32, 0.008), (0.52, 0.004), (0.70, 0.000)],
        "radius": [(-0.52, 0.0108), (-0.30, 0.0118), (0.00, 0.0124), (0.25, 0.0128), (0.50, 0.0134), (0.66, 0.0150),
                   (0.70, 0.0165)],
        # gnarl: (z, extra radius, width)
        "knots": [(0.34, 0.0052, 0.030), (-0.33, 0.0042, 0.026), (0.545, 0.0048, 0.030), (0.09, 0.0028, 0.020), (0.44, 0.0030, 0.020)],
        "shaftZ0": -0.52,
        "shaftZ1": 0.70,
        "shaftStep": 0.03,
        "wire": {"z0": 0.20, "z1": 0.655, "turns": 7, "segs": 10, "r": 0.0030, "lift": 0.0014},
        "bands": [-0.20, 0.20],  # tarnished gold bands around the grip
        "bandsIron": [-0.455],
        # iron-shod butt: (radius, z) bottom to top; the spike tip is the lowest point of the staff
        "ferrule": [(0.0, -0.680), (0.0030, -0.660), (0.0075, -0.600), (0.0112, -0.545), (0.0152, -0.505),
                    (0.0156, -0.470), (0.0136, -0.458)],
        "collar": [(0.0185, 0.640), (0.0235, 0.656), (0.0262, 0.676), (0.0228, 0.700), (0.0160, 0.718)],
        # armillary head
        "cz": 0.985,  # centre of the orb = SpellOrigin
        "orb": {"sides": 10, "rings": [(-0.096, 0.0, 0), (-0.070, 0.064, 0), (-0.035, 0.088, 18), (0.0, 0.096, 0),
                                       (0.035, 0.088, 18), (0.070, 0.064, 0), (0.096, 0.0, 0)]},
        "core": 0.046,
        "rings": [  # gold: radius, minor, tilt (deg), azimuth of the tilt axis (deg), segments
            {"R": 0.150, "minor": 0.0052, "tilt": 30.0, "az": 90.0, "seg": 22},
            {"R": 0.140, "minor": 0.0048, "tilt": -34.0, "az": 330.0, "seg": 22}],
        "glowRing": {"R": 0.118, "minor": 0.0032, "tilt": 62.0, "az": 200.0, "seg": 18},
        # prongs: path (radius from axis, z), start radius -> tip radius, azimuths; jag = lateral kink at the tip
        "prongAz": [90.0, 210.0, 330.0],
        "prongPath": [(0.012, 0.700), (0.042, 0.742), (0.095, 0.810), (0.138, 0.900), (0.148, 0.985), (0.136, 1.060),
                      (0.108, 1.108), (0.080, 1.128), (0.066, 1.140)],
        "prongJag": [0.0, 0.0, 0.0, 0.0, 0.010, -0.012, 0.013, -0.009, 0.0],  # sideways kink per path point
        "prongR": (0.0125, 0.0024),
        # barbs: (index of the path point where it sprouts, outward length, up-angle from the radial dir in deg,
        #         sideways share)
        "barbs": [(3, 0.040, 60.0, 0.0), (6, 0.036, 55.0, 0.35)],
        "materials": {
            "ebony": ("Archmage | blackened ebony", "#1D1916", 0.55),
            "gold": ("Archmage | tarnished gold", "#8F7330", 0.45, 1.0),
            "iron": ("Archmage | dark iron", "#4A5058", 0.5, 1.0),
            "crystal": ("Archmage | cold crystal", "#9FE8FF", 0.2),
            "glow": ("Archmage | inner glow", "#EAFDFF", 0.2),
        },
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "SpellOrigin is the centre of the crystal orb; it lies on the staff axis, off the bbox centre.",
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


def lathe_c(profile, sides, centre, phase=0.0):
    """Revolve [(radius, z), ...] about a centre line (x, y) = centre(z); radius 0 = pole."""
    bm = bmesh.new()
    angs = [math.radians(phase) + 2 * math.pi * i / sides for i in range(sides)]
    rings = []
    for rad, z in profile:
        cx, cy = centre(z)
        if rad <= 1e-6:
            rings.append([bm.verts.new((cx, cy, z))])
        else:
            rings.append([bm.verts.new((cx + rad * math.cos(t), cy + rad * math.sin(t), z)) for t in angs])
    C._bridge(bm, rings)
    return bm


class Staff:
    def __init__(self, P):
        self.P = P

    def c(self, z):
        return hermite(self.P["centreX"], z, 1), hermite(self.P["centreY"], z, 1)

    def rad(self, z):
        base = hermite(self.P["radius"], z, 1)
        return base + sum(a * math.exp(-(((z - z0) / w) ** 2)) for z0, a, w in self.P["knots"])


def ring_points(centre, R, tilt_deg, az_deg, seg):
    """Circle of radius R about `centre`, tilted about the horizontal axis at azimuth az (points on that axis stay level)."""
    axis = Vector((math.cos(math.radians(az_deg)), math.sin(math.radians(az_deg)), 0.0))
    rot = Matrix.Rotation(math.radians(tilt_deg), 3, axis)
    return [centre + rot @ Vector((R * math.cos(2 * math.pi * i / seg), R * math.sin(2 * math.pi * i / seg), 0.0))
            for i in range(seg)]


# ---------------------------------------------------------------- build
def build_staff(a, P):
    S = Staff(P)
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    sides = P["sides"]
    pts = {}

    # shaft (gnarled, bent, with knots)
    n = round((P["shaftZ1"] - P["shaftZ0"]) / P["shaftStep"])
    zs = [P["shaftZ0"] + (P["shaftZ1"] - P["shaftZ0"]) * i / n for i in range(n + 1)]
    path = [Vector((*S.c(z), z)) for z in zs]
    C.emit(a, "shaft", C.bm_tube(path, [S.rad(z) for z in zs], sides), M["ebony"], smooth=True, angle=50)

    # iron-shod butt spike
    C.emit(a, "ferrule", lathe_c(P["ferrule"], sides, S.c), M["iron"], smooth=True, angle=55)

    # wire wrap: one helical strand of dark gold on the upper shaft
    w = P["wire"]
    nn = w["turns"] * w["segs"]
    helix, rads = [], []
    for j in range(nn + 1):
        t = j / nn
        z = w["z0"] + (w["z1"] - w["z0"]) * t
        ang = 2 * math.pi * w["turns"] * t
        rc = S.rad(z) + w["lift"]
        cx, cy = S.c(z)
        helix.append(Vector((cx + rc * math.cos(ang), cy + rc * math.sin(ang), z)))
        rads.append(0.0 if j in (0, nn) else w["r"])
    C.emit(a, "wire wrap", C.bm_tube(helix, rads, 3), M["gold"], smooth=False)

    # bands
    for i, z in enumerate(P["bands"]):
        rr = S.rad(z)
        prof = [(rr + 0.0034, z - 0.0070), (rr + 0.0062, z - 0.0044), (rr + 0.0062, z + 0.0044), (rr + 0.0034, z + 0.0070)]
        C.emit(a, f"band {i}", lathe_c(prof, sides, S.c), M["gold"], smooth=True, angle=55)
    for i, z in enumerate(P["bandsIron"]):
        rr = S.rad(z)
        prof = [(rr + 0.0030, z - 0.0060), (rr + 0.0055, z - 0.0038), (rr + 0.0055, z + 0.0038), (rr + 0.0030, z + 0.0060)]
        C.emit(a, f"iron band {i}", lathe_c(prof, sides, S.c), M["iron"], smooth=True, angle=55)
    C.emit(a, "collar", lathe_c(P["collar"], sides, lambda z: (0.0, 0.0)), M["gold"], smooth=True, angle=55)

    # prongs: three slender curved jagged arms that rise from the collar and arch around the orb
    ctrl_rz = P["prongPath"]
    top = None
    for k, az in enumerate(P["prongAz"]):
        ca, sa = math.cos(math.radians(az)), math.sin(math.radians(az))
        sgn = 1.0 if k % 2 == 0 else -1.0
        ctrl = [Vector((rr * ca - sa * j * sgn, rr * sa + ca * j * sgn, z)) for (rr, z), j in zip(ctrl_rz, P["prongJag"])]
        pl = catmull(ctrl, 2)
        total, cum = 0.0, [0.0]
        for p, q in zip(pl, pl[1:]):
            total += (q - p).length
            cum.append(total)
        r0, r1 = P["prongR"]
        radii = [r0 + (r1 - r0) * (c / total) ** 0.8 for c in cum]
        radii[-1] = 0.0
        C.emit(a, f"prong {k}", C.bm_tube(pl, radii, 5), M["ebony"], smooth=True, angle=50)
        top = pl[-1] if top is None else (pl[-1] if pl[-1].z > top.z else top)
        for bi, (idx, length, up, side) in enumerate(P["barbs"]):
            base = ctrl[idx]
            out = Vector((ca, sa, 0.0))
            tang = Vector((-sa, ca, 0.0)) * (side if k % 2 == 0 else -side)
            d = (out * math.cos(math.radians(up)) + Vector((0, 0, math.sin(math.radians(up)))) + tang).normalized()
            seg = [base - d * 0.004, base + d * length * 0.5, base + d * length]
            C.emit(a, f"barb {k}.{bi}", C.bm_tube(seg, [0.0052, 0.0034, 0.0], 4), M["iron"], smooth=False)

    # the orb: faceted, alternating ring phases, with a small inner glow core (separate shells, floating)
    cz = P["cz"]
    centre = Vector((0.0, 0.0, cz))
    secs = []
    for dz, rad, ph in P["orb"]["rings"]:
        if rad <= 1e-6:
            secs.append((dz, [(0.0, 0.0)]))
        else:
            k = P["orb"]["sides"]
            secs.append((dz, [(rad * math.cos(math.radians(ph) + 2 * math.pi * i / k),
                               rad * math.sin(math.radians(ph) + 2 * math.pi * i / k)) for i in range(k)]))
    C.emit(a, "orb", C.bm_loft(secs), M["crystal"], Matrix.Translation(centre), smooth=False)
    c0 = P["core"]
    C.emit(a, "core", lathe_c([(0.0, -c0), (c0, 0.0), (0.0, c0)], 6, lambda z: (0.0, 0.0), 0.0), M["glow"],
           Matrix.Translation(centre), smooth=False)

    # armillary rings
    for i, rg in enumerate(P["rings"]):
        pr = ring_points(centre, rg["R"], rg["tilt"], rg["az"], rg["seg"])
        C.emit(a, f"ring {i}", C.bm_tube(pr, rg["minor"], 4, closed=True), M["gold"], smooth=False)
    g = P["glowRing"]
    C.emit(a, "glow ring", C.bm_tube(ring_points(centre, g["R"], g["tilt"], g["az"], g["seg"]), g["minor"], 4, closed=True),
           M["glow"], smooth=False)

    ctop = cz + P["orb"]["rings"][-1][0]
    cbot = cz + P["orb"]["rings"][0][0]
    pts.update({
        "grip": Vector((0, 0, 0)),
        "gripUpperEnd": Vector((*S.c(P["bands"][1]), P["bands"][1])),
        "gripLowerEnd": Vector((*S.c(P["bands"][0]), P["bands"][0])),
        "buttTip": Vector((0, 0, P["ferrule"][0][1])),
        "SpellOrigin": centre.copy(),
        "orbTop": Vector((0, 0, ctop)), "orbBottom": Vector((0, 0, cbot)),
        "prongTip": top,
    })
    return pts


# ---------------------------------------------------------------- colour
def paint(me, P):
    """Per-corner colours (linear): material base x grain / tarnish / facets / glow with a violet hint at the edges."""
    keys = {v[0]: k for k, v in P["materials"].items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [C.rgb(P["materials"][k][1]) for k in kinds]
    ca = me.color_attributes.new(COLOR_ATTR, "BYTE_COLOR", "CORNER")
    seed = P["seed"]
    cz = P["cz"]
    orb_r = P["orb"]["rings"][3][1]
    violet = C.rgb("#9C86F2")
    data = []
    for p in me.polygons:
        kind = kinds[p.material_index]
        n = p.normal
        facet = noise.noise(Vector((p.center.x * 90 + seed, p.center.y * 90, p.center.z * 60)))
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            own = list(base[p.material_index])
            if kind == "ebony":
                g = 0.75 + 0.5 * (0.5 + 0.5 * noise.noise(Vector((v.x * 80 + seed, v.y * 80, v.z * 14))))
                if 0.20 < v.z < 0.66 and abs(math.sin(v.z * 150)) > 0.97:
                    g *= 0.8
                own = [own[0] * g * 1.05, own[1] * g, own[2] * g * 0.95]
                g = 1.0
            elif kind == "gold":
                # tarnish: patches of green-brown dark over dull gold
                t = 0.5 + 0.5 * noise.noise(Vector((v.x * 55, v.y * 55, v.z * 38 + seed)))
                g = 0.55 + 0.75 * t
                own = [own[0] * (1.0 - 0.15 * (1 - t)), own[1] * (1.0 + 0.05 * (1 - t)), own[2] * (1.0 + 0.10 * (1 - t))]
            elif kind == "iron":
                g = 0.8 + 0.35 * (0.5 + 0.5 * noise.noise(Vector((v.x * 70, v.y * 70, v.z * 50 + seed))))
            elif kind == "crystal":
                d = (Vector((v.x, v.y, v.z - cz))).length / orb_r
                glow = max(0.0, 1.0 - d)  # centre of the orb is whitest
                edge = min(1.0, max(0.0, 1.0 - abs(n.z)) * 0.55 + max(0.0, -n.z) * 0.45 + 0.30 * abs(facet))
                own = [c + (1.0 - c) * min(1.0, 0.55 * glow + 0.12) for c in own]
                own = [c * (1.0 - 0.50 * edge) + vv * 0.50 * edge for c, vv in zip(own, violet)]
                g = 1.0 + 0.08 * (n.z * 0.5 + 0.5) + 0.05 * facet
            else:  # glow
                g = 0.94 + 0.10 * noise.noise(Vector((v.x * 60, v.y * 60, v.z * 40 + seed)))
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
                      props={"roblox_import": "own export in tools/gen/build_staff_archmage.py; FBX in cm, 1 stud = 28 cm",
                             "attachment_point": "SpellOrigin = orb centre (empty)", "eldoria_origin": "grip"})
    pts = build_staff(a, P)
    handle = C.join(a, list(a.objects), "Handle")
    handle.name = handle.data.name = "Handle"
    me = handle.data
    zs = [v.co.z for v in me.vertices]
    length = max(zs) - min(zs)
    want = P["lengthStuds"] * C.STUD
    if abs(length - want) > 0.004:
        raise SystemExit(f"staff length {length:.4f} m differs from {want:.4f} m: tune the PARAMS (no rescaling)")
    me.update()
    paint(me, P)
    e = bpy.data.objects.new("SpellOrigin", None)
    e.empty_display_type, e.empty_display_size = "ARROWS", 0.03
    e.location = pts["SpellOrigin"]
    a.collection.objects.link(e)
    e.parent = a.root
    bpy.context.view_layer.update()
    return a.collection, handle, pts, C.check_asset(a.collection)


# ---------------------------------------------------------------- previews
def render(handle, outdir, P, pts):
    """Workbench views of the baked vertex colours in a temporary scene."""
    outdir.mkdir(parents=True, exist_ok=True)
    cs = [v.co for v in handle.data.vertices]
    lo = Vector([min(c[i] for c in cs) for i in range(3)])
    hi = Vector([max(c[i] for c in cs) for i in range(3)])
    mid, full = (lo + hi) / 2, (hi.z - lo.z) * 1.06
    head = Vector((0, 0, pts["SpellOrigin"].z))
    shots = [("front", (0, -1, 0), mid, full), ("side", (1, 0, 0), mid, full), ("rear", (0, 1, 0), mid, full),
             ("three-quarter", (-1, -0.8, 0.35), mid, full), ("detail-head", (1, -0.7, 0.25), head, 0.46),
             ("detail-head-front", (0, -1, 0.1), head, 0.46),
             ("detail-grip", (-1, -0.8, 0.3), Vector((0, 0, 0.12)), 0.62)]
    scene = bpy.data.scenes.new("QA | render")
    world = bpy.data.worlds.new("QA | world")
    world.color = (0.40, 0.42, 0.45)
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

    # head discriminator: the lowest raw vertex is the iron butt spike, the orb (crystal) centre is on the head side
    # (raw z > 0, above the grip) and matches SpellOrigin within 2 mm; the highest vertex is not iron or glow.
    allv = [g["verts"][v] for f in g["faces"] for v in f]
    top = max(allv, key=lambda p: p[2])
    bottom = min(allv, key=lambda p: p[2])
    if bottom not in verts_of("iron"):
        err.append("lowest raw vertex is not the iron butt spike")
    if top in verts_of("glow") or top in verts_of("crystal"):
        err.append("highest raw vertex is the orb or glow, expected a prong tip")
    cv = verts_of("crystal")
    cc = [(max(p[i] for p in cv) + min(p[i] for p in cv)) / 2 / CM for i in range(3)]
    mid_z = (lo[2] + hi[2]) / 2
    if not (cc[2] > 0 and cc[2] > mid_z):
        err.append(f"orb centre z {cc[2]} is not on the raw +Z (head) side")
    dev = max(abs(a - b) for a, b in zip(cc, expect["orbCentre"]))
    if dev > 0.002:
        err.append(f"orb centre {cc} != {expect['orbCentre']}")
    ctrd = [sum(p[i] for p in cv) / len(cv) / CM for i in range(3)]
    if abs(ctrd[2] - cc[2]) > 0.002:
        err.append(f"orb vertex centroid z {ctrd[2]} differs from its bbox centre {cc[2]}")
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
        "headOnRawPlusZ": True, "lowestVertexIsIronSpike": True, "orbCentreRawM": vec(cc),
        "orbCentreDeviationFromSpellOriginM": float(f"{dev:.2e}"),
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
              "orbCentre": to_raw(pts["SpellOrigin"])}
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
        "class": P["class"], "people": P["people"], "tags": P["tags"],
        "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + vertex colours + local FBX export; no Studio import, no upload, no src/ edits",
        "source": rel(d["blend"]), "sourceSha256": sha256(d["blend"]),
        "generator": "tools/gen/build_staff_archmage.py", "generatorParams": f"PARAMS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": "procedural, own design (no film or book staff copied); no external mesh, texture or concept-board "
                      "pixels read",
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "blenderVersionNote": "mise.toml pins 5.2.5; this asset was generated with the version above",
        "origin": "grip (centre of the grip at the Blender origin)",
        "triangles": d["tris"], "vertexCount": d["verts"], "maxTriangles": P["maxTris"],
        "dimensions": {"sizeM": vec(size), "sizeStuds": studs},
        "meshSha256": d["hash"], "geometryDeterministic": True,
        "geometryDeterministicNote": "the generator builds twice per run and aborts on a different mesh hash (vertices, "
                                     "faces, material indices, colours); --hash-only repeats it in a separate process. "
                                     "File hashes of the .blend and FBX are not claimed to be reproducible.",
        "lengthM": r(size.z), "lengthStuds": r(size.z / C.STUD, 3), "designLengthStuds": P["lengthStuds"],
        "scaleNote": "no rescaling in the generator; a boss is scaled uniformly in Studio together with the body",
        "hands": "one or two (staff)",
        "gripOffsetStuds": ren["grip"]["fromBboxCentre"]["studs"],
        "gripOffsetNote": f"grip centre relative to the bbox centre, predicted-rendered axes; {PRED}",
        "edge": "none", "edgeNote": "a staff is a blunt focus; the iron butt spike is decorative; damage values are not part of the model",
        "wearOverlay": "none authored; wear is only the painted vertex-colour variation",
        "expectedMeshSizeStuds": {
            "exportedAxes": studs, "axisOrder": "FBX raw (x, y, z) = (width, bend plane, staff length)",
            "predictedRenderedAxes": studs, "unscaledImportWouldBeStuds": vec(size * CM, 2)},
        "fbxUnitNote": "FBX units are cm (UnitScaleFactor 1, 1 stud = 28 cm). An unscaled import is 28x too large; "
                       "expect expectedMeshSizeStuds after a 1/28 scale.",
        "bbox": {"buildMinM": vec(lo), "buildMaxM": vec(hi), "sizeM": vec(size)},
        "orientation": {
            "build": "staff along Z (head +Z), bend in the Y-Z plane, three-fold head, origin = grip",
            "raw": "raw FBX = build (x, y, z) in cm: head +Z (asserted on the file: iron spike lowest, orb centre above the middle)",
            "predictedRendered": "(-x, y, -z): working end (orb head) on part-local -Z. " + PRED,
            "status": PRED},
        "attachments": {"status": PRED, "inFbx": False, "inBlend": True, "note": P["attachmentNote"],
                        "SpellOrigin": ren["SpellOrigin"]},
        "points": {"raw": {"unit": "metres (x 100 = file values)", **points_in(d["pts"], centre, to_raw)},
                   "predictedRendered": {"status": PRED, **ren}},
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2], "metalness": m[3] if len(m) > 3 else 0.0}
                      for m in P["materials"].values()],
        "vertexColours": {"attribute": COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB",
                          "glowNote": "orb glow is only brighter vertex colour toward the middle with a violet hint toward the "
                                      "edges; no Neon material, no particles"},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"]},
        "exports": {"vertexColourFbx": {"path": rel(d["fbx"]), "sha256": sha256(d["fbx"]), "readBack": d["check"]},
                    "tracked": False},
        "previews": {"paths": d["previews"], "tracked": False,
                     "renderer": "Workbench, vertex colours (local preview, not Roblox rendering)",
                     "note": "front looks along +Y, side along -X, rear along -Y; detail-head-front looks straight at the head"},
        "notDone": ["texture bake", "UV map", "textured FBX", "icon", "upload", "Studio import",
                    "WeaponDefs row, Grip data or item", "docs/WEAPON-ITEMS.md model table row", "collision geometry",
                    "separate or animated rings"],
        "notVerified": ["orientation, scale, pivot and attachments in Studio",
                        "vertex colours in Roblox (incl. how the glow reads)",
                        "head facing (PREDICTED, not measured)", "grip fit in the hand",
                        "fit against the archmage boss body (only the local mage-kit preview showed it)"],
        "weaknesses": d["weaknesses"],
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


WEAKNESSES = [
    "flat colours and vertex colours only: no UVs, no texture; in the Workbench previews the orb is shaded by the studio "
    "light and reads grey-blue rather than glowing; how it reads in Roblox is unknown and no Neon is used by design",
    "the orb is a simple 10-sided faceted shape (about 120 triangles) and the inner core is hidden inside an opaque shell, "
    "so it contributes nothing visible; at game distance the head reads as a gold ring cage with a pale ball",
    "the ebony shaft is near black; against a dark scene the silhouette may rely on the gold rings and the wire wrap, and the "
    "gnarl (about 3 mm knots, about 5 cm bend) is subtle at a distance",
    "rings touch only the prongs they were aligned with (two of three); the third prong holds nothing, and the glow ring "
    "floats free of everything",
    "the tarnish and ebony grain are noise-painted per vertex, not authored; wear is not tied to the geometry",
    "the barbs are plain thin cones, not carved; the prongs are smooth tubes, not hand-bent iron",
    "the head is about 0.27 m wide and 0.30 m tall on a 1.82 m staff: slim for a boss prop and may need a Studio-side "
    "uniform scale-up with the body",
    "all shells overlap instead of being welded; the mesh is not a single manifold shell",
]


# ---------------------------------------------------------------- main
def targets(aid):
    return (REPO / f"assets/source/{aid}.blend", REPO / f"assets/specs/{aid}.json",
            REPO / f"assets/previews/{aid}", REPO / f"assets/export/handoff/{aid}/{aid}.fbx")


def run(aid, args):
    blend, spec, prev, fbx = targets(aid)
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
    print(json.dumps({k2: v for k2, v in qa.items() if k2 != "collection"}, default=str))
    if not qa["ok"]:
        raise SystemExit("QA failed; nothing saved")
    me = handle.data
    d = {"pts": pts, "hash": digest, "qa": qa, "tris": tris_of(me), "verts": len(me.vertices), "blend": blend,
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
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_staff_archmage.py --")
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
