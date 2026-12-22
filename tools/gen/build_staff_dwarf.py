"""Dwarven runic staff (D15), one mage staff, local build only: no upload, no Studio, no src/ edits.

One parameter table per asset id (PARAMS); structure copied from tools/gen/build_staff_elf.py. Runs inside Blender's
bundled Python (set PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_staff_dwarf.py -- --only eldoria-weapon-staff-dwarf-runic-v1 [--force]

  --force       overwrite an existing .blend, spec, previews and FBX (refused otherwise); needs --only
  --hash-only   build in memory, compare the mesh hash with the spec, write nothing

Design: a short, sturdy staff. Dark dense wood shaft (octagonal section) bound with iron bands, an iron-shod pointed butt,
four hexagonal iron rune bands with raised glyph strokes, and a heavy squared head: iron socket, two iron plates joined by
four corner posts around a dark stone block whose four faces carry three rows of raised rune glyphs, and a squat iron
pyramid and four corner spikes on top. The glyph strokes are real prism geometry; the glow is only bright amber vertex colour on those faces
(no Neon, no particles, no textures).

Frames (metres unless noted; 1 stud = 0.28 m), same convention as tools/gen/build_bow_set.py
  build (.blend)      staff along Z (head +Z), square head faces on +-X and +-Y, origin = centre of the grip.
  raw FBX             (x, y, z) of the build frame, in cm: head raw +Z.
  predicted rendered  (-x, y, -z): head on part-local -Z. PREDICTED only, derived from the other weapon sets,
                      not measured in Studio for this mesh.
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
UP = Vector((0.0, 0.0, 1.0))

# rune glyphs: strokes in a unit cell (u right, v up), both -0.5..0.5; all straight, angular dwarven forms
GLYPHS = [
    [((0.0, -0.5), (0.0, 0.5)), ((0.0, 0.5), (0.42, 0.18)), ((0.0, 0.05), (0.42, -0.27))],
    [((0.0, -0.5), (0.0, 0.5)), ((-0.42, 0.34), (0.0, -0.02)), ((0.42, 0.34), (0.0, -0.02))],
    [((0.0, -0.5), (0.0, 0.5)), ((-0.4, 0.22), (0.4, 0.22)), ((-0.4, -0.2), (0.4, -0.2))],
    [((-0.36, -0.5), (-0.36, 0.5)), ((-0.36, 0.5), (0.36, 0.0)), ((0.36, 0.0), (-0.36, -0.5))],
    [((0.0, 0.5), (0.4, 0.0)), ((0.4, 0.0), (0.0, -0.5)), ((0.0, -0.5), (-0.4, 0.0))],
    [((-0.4, 0.5), (0.4, -0.5)), ((0.4, 0.5), (-0.4, -0.5)), ((0.0, 0.5), (0.0, -0.5))],
    [((-0.38, -0.5), (-0.38, 0.5)), ((-0.38, 0.0), (0.38, 0.5)), ((-0.38, 0.0), (0.38, -0.5))],
    [((-0.4, 0.5), (0.0, 0.0)), ((0.0, 0.0), (0.4, 0.5)), ((0.0, 0.0), (0.0, -0.5))],
]

PARAMS = {
    "eldoria-weapon-staff-dwarf-runic-v1": {
        "name": "Dwarven runic staff v1",
        "arsenalId": "D15",
        "people": "dwarf",
        "weaponType": "staff",
        "class": "mage",
        "lengthStuds": 5.0,
        "maxTris": 3000,
        "seed": 31,
        "sides": 8,  # octagonal shaft
        "shaftStations": [-0.540, -0.400, -0.250, -0.100, 0.050, 0.200, 0.350, 0.480],
        "shaftRadius": 0.0158,
        # iron shoe: (radius, z), point at the tip
        "shoe": [(0.0, -0.660), (0.0085, -0.610), (0.0160, -0.565), (0.0192, -0.535), (0.0192, -0.495),
                 (0.0160, -0.480)],
        # thin iron bands on the shaft (z): shoe top, grip stops, below the head
        "thinBands": [-0.455, -0.205, -0.165, 0.165, 0.205, 0.465],
        "bandR": 0.0200,
        "grip": {"lo": -0.145, "hi": 0.145, "rings": [-0.10, -0.05, 0.0, 0.05, 0.10]},  # wooden grip ridges
        # hexagonal rune bands: z, height; glyph cells on the six facets
        "runeBands": [-0.385, -0.300, 0.290, 0.375],
        "runeBandH": 0.056,
        "runeBandR": 0.0255,
        "runeStroke": 0.0030,
        "runeRaise": 0.0026,
        "runeCell": (0.0150, 0.036),
        # head
        "socket": [(0.0165, 0.452), (0.0215, 0.468), (0.0215, 0.495), (0.0330, 0.525), (0.0360, 0.536)],
        "plateHalf": 0.0465, "plateThick": 0.020, "plateZ": (0.545, 0.715),
        "blockHalf": 0.0365, "blockZ": (0.555, 0.705),
        "postSize": 0.0145, "spikeH": 0.024,
        "pyramid": [(0.0640, 0.725), (0.0, 0.745)],
        "headRows": [0.5875, 0.6300, 0.6725],
        "headStroke": 0.0050, "headRaise": 0.0040, "headCell": (0.038, 0.036),
        "materials": {
            "wood": ("Dwarf | dark dense wood", "#3A2A1F", 0.75),
            "iron": ("Dwarf | blackened iron", "#3E4048", 0.45, 1.0),
            "stone": ("Dwarf | rune stone", "#443E38", 0.85),
            "headRune": ("Dwarf | head rune glow", "#FFA81C", 0.3),
            "bandRune": ("Dwarf | band rune glow", "#FF9A18", 0.3),
        },
        "attachmentNote": "a MeshPart pivots on its bbox centre, so use fromBboxCentre for Attachment.Position. "
                          "SpellOrigin is the bbox centre of the head rune glyph faces (the centre of the rune block); "
                          "it lies on the shaft axis.",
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


def mesh_hash(me):
    h = hashlib.sha256()
    h.update(json.dumps([round(c, 6) for v in me.vertices for c in v.co]).encode())
    h.update(json.dumps([list(p.vertices) + [p.material_index] for p in me.polygons]).encode())
    ca = me.color_attributes[COLOR_ATTR]
    h.update(json.dumps([[round(c, 4) for c in d.color] for d in ca.data]).encode())
    return h.hexdigest()


def tris_of(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


def lathe(profile, sides, phase=0.0):
    """Revolve [(radius, z), ...] about the Z axis; radius 0 = pole."""
    bm = bmesh.new()
    angs = [math.radians(phase) + 2 * math.pi * i / sides for i in range(sides)]
    rings = []
    for rad, z in profile:
        if rad <= 1e-6:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            rings.append([bm.verts.new((rad * math.cos(t), rad * math.sin(t), z)) for t in angs])
    C._bridge(bm, rings)
    return bm


def add_stroke(bm, origin, n, t, p0, p1, w, raise_, sink=0.0008):
    """One raised straight rune stroke: a closed prism standing on a flat face (origin, outward normal n, right t)."""
    d = Vector(p1) - Vector(p0)
    d.normalize()
    q = Vector((-d.y, d.x))
    hw = w / 2
    a, b = Vector(p0) - d * hw, Vector(p1) + d * hw
    corners = [a + q * hw, b + q * hw, b - q * hw, a - q * hw]

    def place(c, h):
        return origin + t * c.x + UP * c.y + n * h

    bot = [bm.verts.new(place(c, -sink)) for c in corners]
    top = [bm.verts.new(place(c, raise_)) for c in corners]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((bot[i], bot[j], top[j], top[i]))


def add_glyph(bm, origin, n, t, glyph, cell, w, raise_):
    for (u0, v0), (u1, v1) in GLYPHS[glyph]:
        add_stroke(bm, origin, n, t, (u0 * cell[0], v0 * cell[1]), (u1 * cell[0], v1 * cell[1]), w, raise_)


# ---------------------------------------------------------------- build
def build_staff(a, P):
    M = {k: C.material(*v) for k, v in P["materials"].items()}
    sides, sr = P["sides"], P["shaftRadius"]

    # shaft: octagonal, a little heavier at the grip ridges
    zs = P["shaftStations"]
    C.emit(a, "shaft", C.bm_tube([Vector((0.0, 0.0, z)) for z in zs], [sr] * len(zs), sides), M["wood"], smooth=False)
    g = P["grip"]
    for i, z in enumerate(g["rings"]):
        prof = [(sr, z - 0.012), (sr + 0.0022, z - 0.0085), (sr + 0.0022, z + 0.0085), (sr, z + 0.012)]
        C.emit(a, f"grip ridge {i}", lathe(prof, sides), M["wood"], smooth=False)

    # iron shod, pointed butt
    C.emit(a, "shoe", lathe(P["shoe"], sides), M["iron"], smooth=False)

    # thin iron bands
    br = P["bandR"]
    for i, z in enumerate(P["thinBands"]):
        prof = [(sr + 0.0010, z - 0.0105), (br, z - 0.0075), (br, z + 0.0075), (sr + 0.0010, z + 0.0105)]
        C.emit(a, f"band {i}", lathe(prof, sides), M["iron"], smooth=False)

    # hexagonal rune bands (iron body) and their raised glyph strokes (own glow material)
    R, H = P["runeBandR"], P["runeBandH"]
    cell, w, rs = P["runeCell"], P["runeStroke"], P["runeRaise"]
    apothem = R * math.cos(math.radians(30.0))
    bm_glow = bmesh.new()
    for bi, z in enumerate(P["runeBands"]):
        prof = [(R - 0.0050, z - H / 2), (R, z - H / 2 + 0.0050), (R, z + H / 2 - 0.0050), (R - 0.0050, z + H / 2)]
        C.emit(a, f"rune band {bi}", lathe(prof, 6), M["iron"], smooth=False)
        for f in range(6):
            phi = math.radians(30.0 + 60.0 * f)
            n = Vector((math.cos(phi), math.sin(phi), 0.0))
            t = UP.cross(n)
            origin = n * apothem + Vector((0.0, 0.0, z))
            add_glyph(bm_glow, origin, n, t, (bi * 3 + f * 5 + 1) % len(GLYPHS), cell, w, rs)
    C.emit(a, "band runes", bm_glow, M["bandRune"], smooth=False)

    # head: socket, plates, corner posts, stone block, pyramid
    C.emit(a, "socket", lathe(P["socket"], sides), M["iron"], smooth=False)
    ph, pt = P["plateHalf"], P["plateThick"]
    for i, zc in enumerate(P["plateZ"]):
        C.emit(a, f"plate {i}", C.bm_box((2 * ph, 2 * ph, pt)), M["iron"], Matrix.Translation((0, 0, zc)),
               smooth=False, bevel=0.0030)
    bh, (bz0, bz1) = P["blockHalf"], P["blockZ"]
    C.emit(a, "rune block", C.bm_box((2 * bh, 2 * bh, bz1 - bz0)), M["stone"],
           Matrix.Translation((0, 0, (bz0 + bz1) / 2)), smooth=False, bevel=0.0020)
    ps = P["postSize"]
    pz0, pz1 = P["plateZ"][0] + pt / 2 - 0.002, P["plateZ"][1] - pt / 2 + 0.002
    for i, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        off = bh + 0.0015
        C.emit(a, f"post {i}", C.bm_box((ps, ps, pz1 - pz0)), M["iron"],
               Matrix.Translation((sx * off, sy * off, (pz0 + pz1) / 2)), smooth=False, bevel=0.0015)
    C.emit(a, "pyramid", lathe(P["pyramid"], 4, 45.0), M["iron"], smooth=False)
    for i, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):  # squat corner spikes on the top plate
        zt = P["plateZ"][1] + pt / 2
        C.emit(a, f"spike {i}", lathe([(0.0120, zt), (0.0, zt + P["spikeH"])], 4, 45.0), M["iron"],
               Matrix.Translation((sx * 0.0345, sy * 0.0345, 0.0)), smooth=False)

    # rune glyphs on the four faces of the block, three rows each
    hc, hw_, hr = P["headCell"], P["headStroke"], P["headRaise"]
    bm_head = bmesh.new()
    for fi in range(4):
        phi = math.radians(90.0 * fi)
        n = Vector((math.cos(phi), math.sin(phi), 0.0))
        t = UP.cross(n)
        for ri, z in enumerate(P["headRows"]):
            origin = n * bh + Vector((0.0, 0.0, z))
            add_glyph(bm_head, origin, n, t, (fi * 3 + ri * 2 + 2) % len(GLYPHS), hc, hw_, hr)
    C.emit(a, "head runes", bm_head, M["headRune"], smooth=False)

    return {"grip": Vector((0, 0, 0)), "gripUpperEnd": Vector((0, 0, g["hi"])), "gripLowerEnd": Vector((0, 0, g["lo"])),
            "buttTip": Vector((0, 0, P["shoe"][0][1])), "headTop": Vector((0, 0, P["pyramid"][-1][1]))}


def length_factor(zs, P):
    """Exact length: a small z scale absorbs rounding of the table values."""
    k = P["lengthStuds"] * C.STUD / (max(zs) - min(zs))
    if not 0.97 < k < 1.03:
        raise SystemExit(f"length correction out of range: {k}")
    return k


def material_bbox_centre(me, key, P):
    idx = [m.name for m in me.materials].index(P["materials"][key][0])
    cs = [me.vertices[v].co for p in me.polygons if p.material_index == idx for v in p.vertices]
    return Vector([(max(c[i] for c in cs) + min(c[i] for c in cs)) / 2 for i in range(3)])


# ---------------------------------------------------------------- colour
GLOW = {"headRune": ("#FFA81C", "#E5560A"), "bandRune": ("#FF9A18", "#D84C08")}  # (outer face, side faces)


def paint(me, P):
    """Per-corner colours (linear): material base x grain; glow = bright amber on rune faces only."""
    keys = {v[0]: k for k, v in P["materials"].items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [C.rgb(P["materials"][k][1]) for k in kinds]
    ca = me.color_attributes.new(COLOR_ATTR, "BYTE_COLOR", "CORNER")
    seed = P["seed"]
    data = []
    for p in me.polygons:
        kind = kinds[p.material_index]
        n = p.normal
        c = p.center
        rr = max(math.hypot(c.x, c.y), 1e-6)
        outward = (n.x * c.x + n.y * c.y) / rr
        facet = noise.noise(Vector((c.x * 90 + seed, c.y * 90, c.z * 60)))
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            own = list(base[p.material_index])
            if kind in GLOW:
                hot = C.rgb(GLOW[kind][0] if outward > 0.85 else GLOW[kind][1])
                own = list(hot)
                g = 1.0 + 0.05 * facet
            elif kind == "wood":
                g = 1.0 + 0.30 * noise.noise(Vector((v.x * 220 + seed, v.y * 220, v.z * 14)))
            elif kind == "iron":
                g = 0.88 + 0.30 * noise.noise(Vector((v.x * 120, v.y * 120, v.z * 70 + seed)))
                if n.z > 0.7:
                    g *= 1.08  # upward faces catch light
            else:
                g = 0.90 + 0.28 * noise.noise(Vector((v.x * 80 + seed, v.y * 80, v.z * 60)))
            data += [min(1.0, max(0.0, ch * g)) for ch in own] + [1.0]
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0


# ---------------------------------------------------------------- build entry
def build(aid):
    """Fresh scene -> (collection, Handle object, named points, QA, length factor)."""
    P = dict(PARAMS[aid])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    a = C.begin_asset(lib, aid, P["name"], kind="WEAPON", origin="grip", max_tris=P["maxTris"],
                      props={"roblox_import": "own export in tools/gen/build_staff_dwarf.py; FBX in cm, 1 stud = 28 cm",
                             "attachment_point": "SpellOrigin = centre of the head rune glyphs (empty)",
                             "eldoria_origin": "grip"})
    pts = build_staff(a, P)
    handle = C.join(a, list(a.objects), "Handle")
    handle.name = handle.data.name = "Handle"
    me = handle.data
    k = length_factor([v.co.z for v in me.vertices], P)
    me.transform(Matrix.Diagonal((1, 1, k, 1)))
    pts = {n: Vector((p.x, p.y, p.z * k)) for n, p in pts.items()}
    me.update()
    pts["SpellOrigin"] = material_bbox_centre(me, "headRune", P)
    paint(me, P)
    e = bpy.data.objects.new("SpellOrigin", None)
    e.empty_display_type, e.empty_display_size = "ARROWS", 0.03
    e.location = pts["SpellOrigin"]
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
    head = Vector((0, 0, pts["SpellOrigin"].z + 0.01))
    band = Vector((0, 0, P["runeBands"][2] * 1.0 + 0.04))
    shots = [("front", (0, -1, 0), mid, full), ("side", (1, 0, 0), mid, full), ("rear", (0, 1, 0), mid, full),
             ("three-quarter", (-1, -0.8, 0.35), mid, full), ("detail-head", (-1, -0.8, 0.25), head, 0.34),
             ("detail-bands", (-1, -0.8, 0.3), band, 0.34)]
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
    out.append(contact_sheet(outdir, ["front", "side", "rear", "three-quarter", "detail-head", "detail-bands"]))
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

    def bbox_of(vs):
        return ([min(p[i] for p in vs) / CM for i in range(3)], [max(p[i] for p in vs) / CM for i in range(3)])

    # head direction: both ends are iron, so the discriminator is the head-only rune material, which must sit on raw +Z
    hv, bv = verts_of("headRune"), verts_of("bandRune")
    hlo, hhi = bbox_of(hv)
    blo, bhi = bbox_of(bv)
    sc = [(a + b) / 2 for a, b in zip(hlo, hhi)]
    if sc[2] <= 0:
        err.append(f"head rune centre z {sc[2]} is not on raw +Z")
    if hlo[2] < 0.3:
        err.append(f"head rune faces reach down to z {hlo[2]}: not head-only")
    if bhi[2] >= hlo[2]:
        err.append("band rune faces are not entirely below the head runes")
    if blo[2] > -0.2:
        err.append("band rune faces do not reach the lower shaft")
    dev = max(abs(a - b) for a, b in zip(sc, expect["spellOrigin"]))
    if dev > 0.002:
        err.append(f"head rune bbox centre {sc} != SpellOrigin {expect['spellOrigin']}")
    allv = [g["verts"][v] for f in g["faces"] for v in f]
    if min(allv, key=lambda p: p[2]) not in verts_of("iron"):
        err.append("lowest raw vertex is not the iron-shod butt")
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
        "headOnRawPlusZ": True, "headRuneMaterialCentreRawM": vec(sc), "headRuneMaterialMinZRawM": r(hlo[2]),
        "bandRuneMaterialZRangeRawM": [r(blo[2]), r(bhi[2])], "spellOriginDeviationM": float(f"{dev:.2e}"),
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
              "spellOrigin": to_raw(pts["SpellOrigin"])}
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
        "generator": "tools/gen/build_staff_dwarf.py", "generatorParams": f"PARAMS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": "procedural, own design; no external mesh, texture or concept-board pixels read",
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "blenderVersionNote": "mise.toml pins 5.2.5; this asset was generated with the version above",
        "origin": "grip (centre of the grip at the Blender origin)",
        "tracked": False,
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
            "exportedAxes": studs, "axisOrder": "FBX raw (x, y, z) = (head width, head width, staff length)",
            "predictedRenderedAxes": studs, "unscaledImportWouldBeStuds": vec(size * CM, 2)},
        "fbxUnitNote": "FBX units are cm (UnitScaleFactor 1, 1 stud = 28 cm). An unscaled import is 28x too large; "
                       "expect expectedMeshSizeStuds after a 1/28 scale.",
        "bbox": {"buildMinM": vec(lo), "buildMaxM": vec(hi), "sizeM": vec(size)},
        "orientation": {
            "build": "staff along Z (head +Z), square head with faces on +-X and +-Y, origin = grip",
            "raw": "raw FBX = build (x, y, z) in cm: head +Z (asserted on the file via the head-only rune material)",
            "predictedRendered": "(-x, y, -z): working end (rune block head) on part-local -Z, head faces on +-X and +-Y. "
                                 + PRED,
            "status": PRED},
        "attachments": {"status": PRED, "inFbx": False, "inBlend": True, "note": P["attachmentNote"],
                        "SpellOrigin": ren["SpellOrigin"]},
        "points": {"raw": {"unit": "metres (x 100 = file values)", **points_in(d["pts"], centre, to_raw)},
                   "predictedRendered": {"status": PRED, **ren}},
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2], "metalness": m[3] if len(m) > 3 else 0.0}
                      for m in P["materials"].values()],
        "vertexColours": {"attribute": COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB",
                          "glowNote": "rune glow is only bright amber vertex colour on the glyph stroke faces "
                                      "(head runes and band runes are separate materials); no Neon material, no particles"},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"]},
        "exports": {"vertexColourFbx": {"path": rel(d["fbx"]), "sha256": sha256(d["fbx"]), "readBack": d["check"]},
                    "tracked": False},
        "previews": {"paths": d["previews"], "tracked": False,
                     "renderer": "Workbench, vertex colours (local preview, not Roblox rendering)",
                     "note": "front/rear look along the Y axis, side along X, three-quarter and details from the front-left"},
        "notDone": ["texture bake", "UV map", "textured FBX", "icon", "upload", "Studio import",
                    "WeaponDefs row, Grip data or item", "docs/WEAPON-ITEMS.md model table row", "collision geometry"],
        "notVerified": ["orientation, scale, pivot and attachments in Studio",
                        "vertex colours in Roblox (incl. how the amber glow reads)",
                        "head facing (PREDICTED, not measured)", "grip fit in the hand"],
        "weaknesses": d["weaknesses"],
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


WEAKNESSES = [
    "flat colours and vertex colours only: no UVs, no textures; the glow is bright amber vertex colour on the glyph "
    "faces, shaded by the studio light in the Workbench previews; how it reads in Roblox is unknown and no Neon is used by design",
    "rune glyph strokes are only 3-4.6 mm wide and 2.6-3.4 mm tall in a 1.40 m model: they read in close-up and "
    "in the detail renders, but at game distance the glow will shrink to coloured specks and may be lost entirely",
    "the glyphs are simple straight-stroke shapes invented for this model, not a real script; they repeat across the "
    "facets and rows",
    "the shaft is a plain octagonal prism with painted grain only; the grip is marked by wooden ridges, with no wrap, "
    "and a hand is not checked against it",
    "the head is symmetric on all four sides, so the model has no readable front; it is 0.084 m (0.3 stud) wide, which "
    "is chunky but may look top-heavy next to the thin shaft in first person",
    "all shells overlap instead of being welded; the mesh is not a single manifold shell",
    "the stone block and the iron have only slightly different tones, so from afar the head reads as one dark mass",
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
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_staff_dwarf.py --")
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
