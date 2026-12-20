"""Eldoria procedural asset helpers for Blender-headless generators (FROZEN API 1.0).

Executed by Blender's bundled Python (Blender 5.3+), never by system Python.
Generators in tools/gen/ import this module unchanged:

    import sys; from pathlib import Path
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import common as C

and run as

    blender --background --factory-startup --disable-autoexec \
      --python tools/gen/<generator>.py -- <out-dir> [--previews DIR] [--fbx DIR] [--save-on-fail]

The API below is frozen: four parallel workers depend on it. Add new helpers in
your own generator, do not change signatures or behaviour here.

Conventions
-----------
* 1 Blender unit = 1 m, Z up, the asset front faces -Y (Blender "front" view).
* STUD = 0.28 m, MODULE = 16 studs = 4.48 m (the shared snap grid).
* Every asset is one collection ``<KIND> | <name>`` (KIND = ENV, WEAPON, ITEM)
  inside the library collection ``Eldoria | Umweltbibliothek``, with exactly one
  empty ``ROOT | <name>``. All meshes are parented to the ROOT and built in
  ROOT-local coordinates with identity local transforms (rotation and scale are
  baked into the mesh data, modifiers are never left on objects).
* Origin: ENV assets ``origin="ground"`` -> ROOT at the ground centre
  (bbox XY centre, min Z = 0). WEAPON/ITEM ``origin="grip"`` -> ROOT at the
  hand grip (weapons) or ``origin="centre"`` -> geometric centre (items).
* Rotations are XYZ Euler in DEGREES. ``loc`` is relative to the ROOT.
* Centred builders (box, cylinder, rock, foliage, gem, torus) place their bbox
  centre at ``loc``. Profile builders (slab/prism, lathe, loft, tube, arch,
  roof, banner) use their own profile coordinates, offset by ``loc``.
* Colours: hex '#RRGGBB' or an sRGB 0..1 triple; converted to linear.
* Emissive accents use materials whose name ends with ``_Neon`` (Roblox does
  not import emission; Studio sets Neon by name). Max 6 materials per asset.
* Randomness is deterministic: ``asset_rng(asset_id, salt)`` / ``Asset.rng``.
* ``detail`` of rock/foliage: 0 = 20 faces (icosahedron), 1 = 80, 2 = 320 per lobe.

Frozen API
----------
Constants: API_VERSION, STUD, MODULE, LIBRARY_COLLECTION, ROOT_PREFIX, KINDS,
    NEON_SUFFIX, MAX_MATERIALS, BUDGETS, VIEWS, RENDER_SIZE, RENDER_THREADS,
    PALETTES (worlds: greenvale, silverwood, ironpeak, ashlands, shadowmarsh,
    neutral; keys ending in '_glow' are Neon accents)
Colour/material: rgb(color) -> linear tuple; material(name, color, rough=.7,
    metallic=0, neon=None); pmat(world, key, rough=None, metallic=None)
Random/layout: asset_rng(asset_id, salt=""); grid_position(index, columns=8,
    spacing=10.0, start=(0, 0)); layout_grid(collections, columns=8,
    spacing=10.0, start=(0, 0)); around(n, radius, start_deg=0) -> [(x, y, deg)]
Assets: new_library(name=LIBRARY_COLLECTION); begin_asset(collection_root,
    asset_id, name, kind="ENV", location=(0,0,0), origin="ground",
    max_tris=1500, min_tris=0, solid=True, props=None) -> Asset;
    finish_asset(a, join="none", shade=None, recenter=False) -> stats dict;
    find_root(coll); safe_name(coll)
Builders (all return the new object, first arg is the Asset):
    box(a, name, size, mat, loc, rot, bevel=.03, segments=1, smooth=True)
    cylinder(a, name, radius, height, mat, loc, rot, sides=12, radius_top=None,
             bevel=.02, segments=1, smooth=True)          # frustum if radius_top
    wedge(a, name, size, mat, loc, rot, bevel=.02)        # high side at -Y
    slab(a, name, outline, thickness, mat, loc, rot, axis="Y", bevel=.0,
         segments=1, smooth=True)                         # thickness: float|f(u,v)
    prism(...)  = slab with constant thickness
    arch(a, name, width, height, depth, frame, mat, loc, rot, segments=8,
         bevel=.03)                                       # U frame round opening
    plank(a, name, length, width, thick, mat, loc, rot, jitter=.01, bevel=.012)
    beam(a, name, p0, p1, width, height, mat, roll=0, bevel=.02)
    lathe(a, name, profile, mat, loc, rot, sides=12, bevel=0, smooth=True)
    loft(a, name, sections, mat, loc, rot, bevel=0, smooth=True)
    tube(a, name, points, radius, mat, loc, rot, sides=6, closed=False,
         section=None, smooth=True)                       # sweep along a path
    torus(a, name, major, minor, mat, loc, rot, seg=12, rseg=6, smooth=True)
    gem(a, name, radius, top, bottom, mat, loc, rot, sides=6)
    rock(a, name, size, mat, loc, rot, seed=None, detail=1, jag=.22,
         flat_bottom=True)
    foliage(a, name, radius, mat, loc, seed=None, lobes=4, detail=1,
            squash=.8, shade_mat=None, jag=.16)           # faceted blob clump
    roof(a, name, length, span, height, mat, loc, rot, kind="gable",
         overhang=.3, thickness=.16, courses=0, gable_overhang=None)
    banner(a, name, width, height, mat, loc, rot, tail="swallow",
           thickness=.03, wave=.04, columns=6)            # hangs down from loc
    copy(a, obj, name, loc=(0,0,0), rot=(0,0,0), mirror=None)
    join(a, objects, name) -> object
Low-level pure bmesh constructors: bm_box, bm_lathe, bm_loft, bm_slab, bm_tube,
    bm_rock, bm_blob_cluster; emit(a, name, bm, mats, matrix=None, smooth=True,
    angle=40, bevel=0, segments=1)
QA: check_asset(coll, origin=None, max_tris=None, min_tris=None, solid=None,
    ground_tol=.001, ground_embed=None, xy_tol=None) -> dict; unspecified
    arguments fall back to ROOT custom properties eldoria_origin,
    eldoria_max_tris, eldoria_min_tris, eldoria_solid, eldoria_ground_embed
    (allowed depth below Z=0 in m) and eldoria_xy_tol (allowed XY offset of the
    bbox centre, e.g. modular pieces pivoting on the grid-cell centre);
    eldoria_waive = comma-separated issue prefixes (e.g. "triangles,min Z")
    that are reported under "waived" instead of failing - only for inherited
    assets a generator does not own, and always listed in the kit spec;
    check_library(library) -> [dict]; print_qa_table(results);
    scan_blend_for_absolute_paths(path) -> [str]
Output: render_views(coll, outdir, views=VIEWS, size=RENDER_SIZE,
    scale_ref=None) -> [paths]; export_fbx(coll, outdir) -> path;
    save_blend(path); main(run, blend_name, argv=None)

check_asset reports: triangles after modifiers, bbox/dimensions in ROOT space,
origin rule, unapplied rotation/scale (relative to ROOT), objects not parented
to ROOT, leftover modifiers, ngons (>4 vertices), non-manifold edges (>2 faces
or wire), open edges (fail only if solid), inconsistent winding and inverted
closed shells (flipped normals), degenerate faces, material count, empty slots,
emissive materials without the _Neon suffix, packed/empty/absolute image paths.
"""
from __future__ import annotations

import argparse
import math
import random
import re
import sys
import zlib
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector, noise

API_VERSION = "1.0"
STUD = 0.28
MODULE = 16 * STUD
LIBRARY_COLLECTION = "Eldoria | Umweltbibliothek"
ROOT_PREFIX = "ROOT | "
KINDS = ("ENV", "WEAPON", "ITEM")
NEON_SUFFIX = "_Neon"
MAX_MATERIALS = 6
BUDGETS = {"module": (100, 1500), "hero": (100, 3000), "gear": (0, 1500)}
VIEWS = (("front", (0.0, -1.0, 0.0)), ("side", (1.0, 0.0, 0.0)),
         ("rear", (0.0, 1.0, 0.0)), ("three-quarter", (1.0, -1.0, 0.8)))
RENDER_SIZE = 640
RENDER_THREADS = 2
CHARACTER_HEIGHT = 5.2 * STUD  # R15 reference figure used in previews

# sRGB hex palettes per world, after docs/WORLD-DESIGN.md. '_glow' -> _Neon.
PALETTES = {
    "greenvale": {
        "grass": "#5E8C3A", "leaf": "#4E7D2E", "leaf_light": "#79A345",
        "leaf_shade": "#36592A", "oak": "#8A5A34", "oak_dark": "#5A3A24",
        "plaster": "#E6D6B0", "roof_red": "#A8462F", "barn_red": "#8E2E24",
        "stone": "#9A958A", "stone_dark": "#6B675F", "moss": "#6F8F3A",
        "steel_blue": "#2C4F8C", "brass": "#C9A043", "iron": "#3A3B3F",
        "thatch": "#C9A45A", "water": "#3C6E85", "lamp_glow": "#FFC864",
    },
    "silverwood": {
        "forest": "#2E5934", "canopy": "#3F7B47", "leaf_dark": "#28482E",
        "bark_silver": "#B9BEC2", "bark_dark": "#7C8288", "leaf_gold": "#D8B24A",
        "wood": "#A0703F", "moss": "#5D8A4A", "cloth": "#3D6B52",
        "stone": "#A8ABA4", "petal": "#DDE6F5", "teal_glow": "#3FDACB",
        "moon_glow": "#BFE3FF",
    },
    "ironpeak": {
        "slate": "#5B6169", "slate_dark": "#3C4148", "snow": "#EEF2F5",
        "iron": "#2F3135", "steel": "#8D949C", "copper": "#B06A3B",
        "brass": "#C8A04A", "wood": "#6B4A30", "stone": "#80838A",
        "leather": "#5A3A26", "amber_glow": "#FFA62B",
    },
    "ashlands": {
        "basalt": "#2B2728", "ash": "#6E6A66", "rust": "#8B3A24",
        "olive": "#6B6B33", "bone": "#D9CFB4", "iron": "#3B3634",
        "steel": "#7E7A76", "red_cloth": "#9E2A22", "hide": "#6E4B33",
        "fur": "#5E4632", "wood": "#4A3324", "lava_glow": "#FF6A1A",
    },
    "shadowmarsh": {
        "murk": "#3F5238", "peat": "#4A3A2A", "reed": "#7C7A45",
        "rot_wood": "#4D4234", "stone": "#5C625A", "water": "#2F4A45",
        "ghost_glow": "#6FFFE0",
    },
    "neutral": {
        "steel": "#A3ACB6", "steel_dark": "#5E6670", "iron": "#36383C",
        "gold": "#D4A940", "silver": "#C9D0D8", "leather": "#5B3A24",
        "leather_dark": "#3A2618", "cloth": "#C8B48A", "wood": "#7A5232",
        "glass": "#BFE3E8", "cork": "#B08A5A", "rope": "#A88A5C",
        "bread": "#C98A45", "cheese": "#E8C25A", "fur": "#8B6B4E",
        "amethyst": "#6A3FA0", "amethyst_glow": "#B66BFF",
        "moonstone_glow": "#CFEAFF", "potion_glow": "#E8333A",
        "char": "#8A8F96",
    },
}
_METAL_HINTS = ("iron", "steel", "brass", "gold", "copper", "silver")


# ---------------------------------------------------------------- colour/material
def _srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def rgb(color):
    """Hex '#RRGGBB' or sRGB triple -> linear RGB tuple."""
    if isinstance(color, str):
        h = color.lstrip("#")
        vals = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    else:
        vals = [float(v) for v in list(color)[:3]]
    return tuple(_srgb_to_linear(v) for v in vals)


def material(name, color, rough=0.7, metallic=0.0, neon=None):
    """Flat-colour Principled material, reused by name. neon=True|strength adds
    emission and the _Neon suffix. An existing material of that name is returned
    unchanged."""
    if neon and not name.endswith(NEON_SUFFIX):
        name += NEON_SUFFIX
    found = bpy.data.materials.get(name)
    if found is not None:
        return found
    lin = rgb(color)
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*lin, 1.0)
    m.roughness = rough
    m.metallic = metallic
    nt = m.node_tree
    p = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if p is None:
        p = nt.nodes.new("ShaderNodeBsdfPrincipled")
        out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None) or nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(p.outputs[0], out.inputs[0])
    p.inputs["Base Color"].default_value = (*lin, 1.0)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metallic
    if neon:
        strength = 4.0 if neon is True else float(neon)
        p.inputs["Emission Color"].default_value = (*lin, 1.0)
        p.inputs["Emission Strength"].default_value = strength
    m["eldoria_neon"] = bool(neon)
    return m


def pmat(world, key, rough=None, metallic=None):
    """Palette material named '<World> | <key words>' (+ _Neon for *_glow keys).
    Metals default to matte painted metal (rough .5, metallic .5)."""
    color = PALETTES[world][key]
    neon = key.endswith("_glow")
    metal = any(h in key for h in _METAL_HINTS)
    r = rough if rough is not None else (0.5 if metal else 0.8)
    mt = metallic if metallic is not None else (0.5 if metal else 0.0)
    return material(f"{world.capitalize()} | {key.replace('_', ' ')}", color, r, mt, neon=neon or None)


# ---------------------------------------------------------------- random/layout
def asset_rng(asset_id, salt=""):
    return random.Random(zlib.crc32(f"{asset_id}:{salt}".encode("utf-8")))


def grid_position(index, columns=8, spacing=10.0, start=(0.0, 0.0)):
    return Vector((start[0] + (index % columns) * spacing, start[1] + (index // columns) * spacing, 0.0))


def layout_grid(collections, columns=8, spacing=10.0, start=(0.0, 0.0)):
    for i, coll in enumerate(collections):
        find_root(coll).location = grid_position(i, columns, spacing, start)


def around(n, radius, start_deg=0.0):
    out = []
    for i in range(n):
        d = start_deg + 360.0 * i / n
        out.append((radius * math.cos(math.radians(d)), radius * math.sin(math.radians(d)), d))
    return out


def xform(loc=(0, 0, 0), rot=(0, 0, 0)):
    return Matrix.Translation(Vector(loc)) @ Euler([math.radians(r) for r in rot], "XYZ").to_matrix().to_4x4()


# ---------------------------------------------------------------- asset handle
class Asset:
    def __init__(self, asset_id, name, kind, collection, root, origin, max_tris, min_tris, solid):
        self.id, self.name, self.kind = asset_id, name, kind
        self.collection, self.root = collection, root
        self.origin, self.max_tris, self.min_tris, self.solid = origin, max_tris, min_tris, solid
        self.rng = asset_rng(asset_id)
        self.objects = []

    def __repr__(self):
        return f"<Asset {self.id} {self.name}>"


def _slug(name):
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")


def new_library(name=LIBRARY_COLLECTION):
    lib = bpy.data.collections.get(name) or bpy.data.collections.new(name)
    if lib.name not in bpy.context.scene.collection.children:
        bpy.context.scene.collection.children.link(lib)
    return lib


def find_root(coll):
    roots = [o for o in coll.objects if o.name.startswith(ROOT_PREFIX)]
    return roots[0] if roots else None


def safe_name(coll):
    return re.sub(r"[^A-Za-z0-9_-]+", "_", coll.name.split(" | ", 1)[-1]).strip("_")


def begin_asset(collection_root, asset_id, name, kind="ENV", location=(0, 0, 0), origin="ground",
                max_tris=1500, min_tris=0, solid=True, props=None):
    if kind not in KINDS:
        raise ValueError(f"kind must be one of {KINDS}")
    if origin not in ("ground", "grip", "centre"):
        raise ValueError("origin must be ground, grip or centre")
    cname = f"{kind} | {name}"
    if bpy.data.collections.get(cname):
        raise ValueError(f"collection exists: {cname}")
    coll = bpy.data.collections.new(cname)
    collection_root.children.link(coll)
    root = bpy.data.objects.new(f"{ROOT_PREFIX}{name}", None)
    root.empty_display_type = "CUBE" if kind == "ENV" else "PLAIN_AXES"
    root.empty_display_size = 0.22 if kind == "ENV" else 0.18
    root.location = location
    coll.objects.link(root)
    meta = {
        "asset_id": f"eldoria.{kind.lower()}.{_slug(name)}",
        "catalog_id": asset_id,
        "unit_scale": "1 Blender unit = 1 meter",
        "roblox_import": "FBX per asset; Mesh Scale Unit Meter; -Z forward, Y up. Add a simple collision proxy in Studio.",
        "eldoria_origin": origin, "eldoria_max_tris": int(max_tris), "eldoria_min_tris": int(min_tris),
        "eldoria_solid": bool(solid), "eldoria_render": True, "eldoria_api": API_VERSION,
    }
    if origin == "grip":
        meta["attachment_point"] = "Grip origin (0, 0, 0)"
    meta.update(props or {})
    for k, v in meta.items():
        root[k] = v
    return Asset(asset_id, name, kind, coll, root, origin, max_tris, min_tris, solid)


# ---------------------------------------------------------------- bmesh core
def _cleanup(bm, recalc=True):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons, quad_method="BEAUTY", ngon_method="BEAUTY")
    if recalc and bm.faces:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)


def _bevel(bm, width, segments=1, angle=30.0):
    if width <= 0:
        return
    lim = math.radians(angle)
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > lim]
    if edges:
        bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type="OFFSET", segments=segments,
                        profile=0.5, affect="EDGES", clamp_overlap=True)


def bm_box(size):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    return bm


def _bridge(bm, rings, cap_start=True, cap_end=True, closed=False):
    """rings: lists of BMVerts (len 1 = pole). Builds the skin between rings."""
    seq = list(zip(rings, rings[1:]))
    if closed:
        seq.append((rings[-1], rings[0]))
    for A, B in seq:
        if len(A) == 1 and len(B) == 1:
            continue
        n = max(len(A), len(B))
        for i in range(n):
            j = (i + 1) % n
            if len(A) == 1:
                bm.faces.new((A[0], B[i], B[j]))
            elif len(B) == 1:
                bm.faces.new((A[i], A[j], B[0]))
            else:
                bm.faces.new((A[i], A[j], B[j], B[i]))
    if not closed:
        if cap_start and len(rings[0]) > 2:
            bm.faces.new(list(reversed(rings[0])))
        if cap_end and len(rings[-1]) > 2:
            bm.faces.new(rings[-1])


def bm_lathe(profile, sides=12, start_deg=0.0):
    """Revolve [(radius, z), ...] (bottom to top) around Z; radius 0 = pole."""
    bm = bmesh.new()
    angs = [math.radians(start_deg) + 2 * math.pi * i / sides for i in range(sides)]
    rings = []
    for r, z in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            rings.append([bm.verts.new((r * math.cos(t), r * math.sin(t), z)) for t in angs])
    _bridge(bm, rings)
    return bm


def bm_loft(sections):
    """sections: [(z, [(x, y), ...]), ...] with equal point counts (1 = pole)."""
    bm = bmesh.new()
    rings = [[bm.verts.new((x, y, z)) for x, y in pts] for z, pts in sections]
    _bridge(bm, rings)
    return bm


def bm_slab(outline, thickness, axis="Y"):
    """Extrude a closed 2D outline [(u, v)] symmetrically along axis.
    thickness: float or callable(u, v) -> thickness at that outline vertex."""
    bm = bmesh.new()
    tf = thickness if callable(thickness) else (lambda u, v, t=float(thickness): t)

    def place(u, v, w):
        if axis == "Y":
            return (u, w, v)
        if axis == "X":
            return (w, u, v)
        return (u, v, w)

    front = [bm.verts.new(place(u, v, -tf(u, v) / 2)) for u, v in outline]
    back = [bm.verts.new(place(u, v, tf(u, v) / 2)) for u, v in outline]
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((front[i], front[j], back[j], back[i]))
    bm.faces.new(list(reversed(front)))
    bm.faces.new(back)
    return bm


def _frames(points):
    pts = [Vector(p) for p in points]
    tangents = []
    for i in range(len(pts)):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        t = b - a
        tangents.append(t.normalized() if t.length > 1e-9 else Vector((0, 0, 1)))
    ref = Vector((0, 0, 1)) if abs(tangents[0].z) < 0.9 else Vector((1, 0, 0))
    n = tangents[0].cross(ref).normalized()
    frames = []
    for t in tangents:
        n = (n - t * n.dot(t))
        n = n.normalized() if n.length > 1e-9 else t.orthogonal().normalized()
        frames.append((t, n, t.cross(n).normalized()))
    return pts, frames


def bm_tube(points, radius, sides=6, closed=False, section=None):
    """Sweep along points. radius: float or per-point list (0 = pole).
    section=(w, h) (or per-point list of tuples) makes a rectangular sweep."""
    pts, frames = _frames(points)
    bm = bmesh.new()
    rings = []
    for i, (p, (t, n, b)) in enumerate(zip(pts, frames)):
        if section is not None:
            w, h = section[i] if isinstance(section, list) else section
            if w <= 1e-6 and h <= 1e-6:
                rings.append([bm.verts.new(p)])
                continue
            ring = [p + n * (sx * w / 2) + b * (sy * h / 2) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        else:
            r = radius[i] if isinstance(radius, (list, tuple)) else radius
            if r <= 1e-6:
                rings.append([bm.verts.new(p)])
                continue
            ring = [p + n * (r * math.cos(2 * math.pi * k / sides)) + b * (r * math.sin(2 * math.pi * k / sides))
                    for k in range(sides)]
        rings.append([bm.verts.new(c) for c in ring])
    _bridge(bm, rings, closed=closed)
    return bm


def _noise3(v, seed):
    off = Vector(((seed % 997) * 1.37, (seed % 491) * 2.11, (seed % 263) * 0.73))
    return noise.noise(v + off)


def bm_rock(size, seed=0, detail=1, jag=0.22, flat_bottom=True):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=detail + 1, radius=0.5)
    rnd = random.Random(seed)
    stretch = Vector((rnd.uniform(0.9, 1.1), rnd.uniform(0.9, 1.1), 1.0))
    for v in bm.verts:
        d = 1.0 + jag * _noise3(v.co * 2.3, seed) + jag * 0.5 * _noise3(v.co * 5.1, seed + 17)
        c = v.co * d
        v.co = Vector((c.x * size[0] * stretch.x, c.y * size[1] * stretch.y, c.z * size[2]))
    if flat_bottom:
        cut = -0.3 * size[2]
        for v in bm.verts:
            v.co.z = max(v.co.z, cut)
        lo = min(v.co.z for v in bm.verts)
        hi = max(v.co.z for v in bm.verts)
        mid = (lo + hi) / 2
        for v in bm.verts:
            v.co.z -= mid
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    degenerate = [f for f in bm.faces if f.calc_area() < 1e-9]
    if degenerate:
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
    return bm


def bm_blob_cluster(radius, seed=0, lobes=4, detail=1, squash=0.8, jag=0.16):
    rnd = random.Random(seed)
    bm = bmesh.new()
    centres = [(Vector((0, 0, 0)), radius * 0.78)]
    for i in range(lobes - 1):
        az = 2 * math.pi * (i + rnd.uniform(-0.2, 0.2)) / max(1, lobes - 1)
        el = rnd.uniform(-0.15, 0.45)
        d = radius * rnd.uniform(0.42, 0.55)
        c = Vector((math.cos(az) * math.cos(el) * d, math.sin(az) * math.cos(el) * d, math.sin(el) * d * squash))
        centres.append((c, radius * rnd.uniform(0.5, 0.66)))
    for k, (c, r) in enumerate(centres):
        tmp = bmesh.new()
        bmesh.ops.create_icosphere(tmp, subdivisions=detail + 1, radius=1.0)
        bmesh.ops.rotate(tmp, verts=tmp.verts, cent=(0, 0, 0),
                         matrix=Euler((rnd.uniform(0, 6.28), rnd.uniform(0, 6.28), rnd.uniform(0, 6.28))).to_matrix())
        for v in tmp.verts:
            d = 1.0 + jag * _noise3(v.co * 1.9, seed + 31 * k)
            p = v.co * d * r
            p.z *= squash
            if p.z < -0.45 * r * squash:
                p.z = -0.45 * r * squash + (p.z + 0.45 * r * squash) * 0.35
            v.co = p + c
        me = bpy.data.meshes.new("_tmp_blob")
        tmp.to_mesh(me)
        tmp.free()
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    lo = min(v.co.z for v in bm.verts)
    hi = max(v.co.z for v in bm.verts)
    for v in bm.verts:
        v.co.z -= (lo + hi) / 2
    return bm


# ---------------------------------------------------------------- emit / object ops
def emit(a, name, bm, mats, matrix=None, smooth=True, angle=40.0, bevel=0.0, segments=1, recalc=True):
    """Bevel (optional), clean up, bake matrix and link a mesh object to asset a."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    if recalc and bm.faces:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _bevel(bm, bevel, segments)
    if matrix is not None:
        bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
        if matrix.determinant() < 0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
    _cleanup(bm, recalc=recalc)
    me = bpy.data.meshes.new(f"{a.name} | {name}")
    bm.to_mesh(me)
    bm.free()
    mats = mats if isinstance(mats, (list, tuple)) else [mats]
    for m in mats:
        if m is not None:
            me.materials.append(m)
    if smooth:
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(angle))
    else:
        me.shade_flat()
    obj = bpy.data.objects.new(me.name, me)
    a.collection.objects.link(obj)
    obj.parent = a.root
    obj.matrix_parent_inverse = Matrix.Identity(4)
    a.objects.append(obj)
    return obj


def box(a, name, size, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.03, segments=1, smooth=True):
    return emit(a, name, bm_box(size), mat, xform(loc, rot), smooth, bevel=bevel, segments=segments)


def cylinder(a, name, radius, height, mat, loc=(0, 0, 0), rot=(0, 0, 0), sides=12, radius_top=None,
             bevel=0.02, segments=1, smooth=True):
    rt = radius if radius_top is None else radius_top
    bm = bm_lathe([(radius, -height / 2), (rt, height / 2)], sides)
    return emit(a, name, bm, mat, xform(loc, rot), smooth, bevel=bevel, segments=segments)


def wedge(a, name, size, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.02):
    sx, sy, sz = size
    bm = bm_slab([(-sy / 2, -sz / 2), (sy / 2, -sz / 2), (-sy / 2, sz / 2)], sx, axis="X")
    return emit(a, name, bm, mat, xform(loc, rot), True, bevel=bevel)


def slab(a, name, outline, thickness, mat, loc=(0, 0, 0), rot=(0, 0, 0), axis="Y", bevel=0.0, segments=1,
         smooth=True):
    return emit(a, name, bm_slab(outline, thickness, axis), mat, xform(loc, rot), smooth, bevel=bevel,
                segments=segments)


prism = slab


def arch(a, name, width, height, depth, frame, mat, loc=(0, 0, 0), rot=(0, 0, 0), segments=8, bevel=0.03):
    """U-shaped frame around an opening `width` wide and `height` tall (round top),
    frame thickness `frame`, extruded `depth` along Y. Base at loc."""
    w2, W2 = width / 2, width / 2 + frame
    spring = max(0.0, height - w2)
    top = height + frame
    pts = [(-W2, 0), (-W2, top), (W2, top), (W2, 0), (w2, 0), (w2, spring)]
    for i in range(1, segments):
        t = math.pi * i / segments
        pts.append((w2 * math.cos(t), spring + w2 * math.sin(t)))
    pts += [(-w2, spring), (-w2, 0)]
    return slab(a, name, pts, depth, mat, loc, rot, bevel=bevel)


def plank(a, name, length, width, thick, mat, loc=(0, 0, 0), rot=(0, 0, 0), jitter=0.01, bevel=0.012):
    bm = bm_box((length, width, thick))
    r = a.rng
    for v in bm.verts:
        v.co.y += r.uniform(-jitter, jitter)
        v.co.z += r.uniform(-jitter, jitter) * 0.5
    return emit(a, name, bm, mat, xform(loc, rot), True, bevel=bevel)


def beam(a, name, p0, p1, width, height, mat, roll=0.0, bevel=0.02):
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    bm = bm_box((width, height, d.length))
    q = d.normalized().to_track_quat("Z", "Y")
    m = Matrix.Translation((p0 + p1) / 2) @ q.to_matrix().to_4x4() @ Matrix.Rotation(math.radians(roll), 4, "Z")
    return emit(a, name, bm, mat, m, True, bevel=bevel)


def lathe(a, name, profile, mat, loc=(0, 0, 0), rot=(0, 0, 0), sides=12, bevel=0.0, smooth=True):
    return emit(a, name, bm_lathe(profile, sides), mat, xform(loc, rot), smooth, bevel=bevel)


def loft(a, name, sections, mat, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.0, smooth=True):
    return emit(a, name, bm_loft(sections), mat, xform(loc, rot), smooth, bevel=bevel)


def tube(a, name, points, radius, mat, loc=(0, 0, 0), rot=(0, 0, 0), sides=6, closed=False, section=None,
         smooth=True):
    return emit(a, name, bm_tube(points, radius, sides, closed, section), mat, xform(loc, rot), smooth)


def torus(a, name, major, minor, mat, loc=(0, 0, 0), rot=(0, 0, 0), seg=12, rseg=6, smooth=True):
    pts = [(major * math.cos(2 * math.pi * i / seg), major * math.sin(2 * math.pi * i / seg), 0) for i in range(seg)]
    return emit(a, name, bm_tube(pts, minor, rseg, closed=True), mat, xform(loc, rot), smooth)


def gem(a, name, radius, top, bottom, mat, loc=(0, 0, 0), rot=(0, 0, 0), sides=6):
    bm = bm_lathe([(0, -bottom), (radius, 0), (radius * 0.8, top * 0.65), (0, top)], sides)
    for v in bm.verts:
        v.co.z -= (top - bottom) / 2
    return emit(a, name, bm, mat, xform(loc, rot), smooth=False)


def rock(a, name, size, mat, loc=(0, 0, 0), rot=(0, 0, 0), seed=None, detail=1, jag=0.22, flat_bottom=True):
    s = a.rng.randrange(1 << 30) if seed is None else seed
    return emit(a, name, bm_rock(size, s, detail, jag, flat_bottom), mat, xform(loc, rot), smooth=False)


def foliage(a, name, radius, mat, loc=(0, 0, 0), seed=None, lobes=4, detail=1, squash=0.8, shade_mat=None,
            jag=0.16):
    """Clump of overlapping, noise-displaced, flattened-bottom faceted lobes.
    shade_mat (optional) is assigned to downward-facing faces for painted depth."""
    s = a.rng.randrange(1 << 30) if seed is None else seed
    bm = bm_blob_cluster(radius, s, lobes, detail, squash, jag)
    obj = emit(a, name, bm, [mat, shade_mat] if shade_mat else mat, xform(loc), smooth=False)
    if shade_mat:
        for p in obj.data.polygons:
            p.material_index = 1 if p.normal.z < -0.25 else 0
    return obj


def _roof_profile(span, height, overhang, kind, courses):
    s = span / 2
    k = height / s
    eave = (-(s + overhang), -overhang * k)
    if kind == "gambrel":
        left = [eave, (-s * 0.62, height * 0.62), (0.0, height)]
    else:
        left = [eave, (0.0, height)]
    if courses > 0:
        stepped = []
        for (y0, z0), (y1, z1) in zip(left, left[1:]):
            for c in range(courses):
                ta, tb = c / courses, (c + 1) / courses
                pa = (y0 + (y1 - y0) * ta, z0 + (z1 - z0) * ta)
                pb = (y0 + (y1 - y0) * tb, z0 + (z1 - z0) * tb)
                lift = 0.035 * (1 if c < courses - 1 else 0)
                stepped += [pa, (pb[0], pb[1] + lift)]
        stepped.append(left[-1])
        dedup = []
        for p in stepped:
            if not dedup or (abs(dedup[-1][0] - p[0]) > 1e-6 or abs(dedup[-1][1] - p[1]) > 1e-6):
                dedup.append(p)
        left = dedup
    right = [(-y, z) for y, z in reversed(left[:-1])]
    return left + right


def roof(a, name, length, span, height, mat, loc=(0, 0, 0), rot=(0, 0, 0), kind="gable", overhang=0.3,
         thickness=0.16, courses=0, gable_overhang=None):
    """Roof shell with the ridge along X. loc = centre of the wall-top line (z of
    the eaves where they meet the walls). kind: gable | gambrel | hip."""
    go = overhang if gable_overhang is None else gable_overhang
    if kind == "hip":
        s, L = span / 2 + overhang, length / 2 + go
        k = height / (span / 2)
        ze = -overhang * k
        ridge = max(0.0, L - s)
        bm = bmesh.new()
        lo = [bm.verts.new(p) for p in ((-L, -s, ze - thickness), (L, -s, ze - thickness), (L, s, ze - thickness),
                                        (-L, s, ze - thickness))]
        hi = [bm.verts.new(p) for p in ((-L, -s, ze), (L, -s, ze), (L, s, ze), (-L, s, ze))]
        r0 = bm.verts.new((-ridge, 0, height))
        r1 = bm.verts.new((ridge, 0, height)) if ridge > 1e-6 else r0
        bm.faces.new(list(reversed(lo)))
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
        if r1 is r0:
            for i in range(4):
                bm.faces.new((hi[i], hi[(i + 1) % 4], r0))
        else:
            bm.faces.new((hi[0], hi[1], r1, r0))
            bm.faces.new((hi[1], hi[2], r1))
            bm.faces.new((hi[2], hi[3], r0, r1))
            bm.faces.new((hi[3], hi[0], r0))
        return emit(a, name, bm, mat, xform(loc, rot), True, bevel=0.02)
    top = _roof_profile(span, height, overhang, kind, courses)
    under = [(y, z - thickness) for y, z in reversed(_roof_profile(span, height, overhang, kind, 0))]
    bm = bm_slab(top + under, length + 2 * go, axis="X")
    return emit(a, name, bm, mat, xform(loc, rot), True, angle=30.0, bevel=0.015)


def banner(a, name, width, height, mat, loc=(0, 0, 0), rot=(0, 0, 0), tail="swallow", thickness=0.03,
           wave=0.04, columns=6):
    """Cloth banner hanging down from loc (top edge centre), facing -Y."""
    bm = bmesh.new()
    cut = height * 0.18
    cols = max(2, columns)
    front, back = [], []
    for i in range(cols + 1):
        u = -width / 2 + width * i / cols
        f = abs(u) / (width / 2)
        if tail == "swallow":
            zb = -height + cut * (1 - f)
        elif tail == "point":
            zb = -height - cut + cut * f
        else:
            zb = -height
        y = wave * math.sin(i / cols * math.pi * 2.0)
        for lst, s in ((front, -1), (back, 1)):
            lst.append((bm.verts.new((u, y + s * thickness / 2, 0.0)), bm.verts.new((u, y + s * thickness / 2, zb))))
    for i in range(cols):
        ft, fb = front[i]
        ft2, fb2 = front[i + 1]
        bt, bb = back[i]
        bt2, bb2 = back[i + 1]
        bm.faces.new((ft, fb, fb2, ft2))
        bm.faces.new((bt, bt2, bb2, bb))
        bm.faces.new((ft, ft2, bt2, bt))
        bm.faces.new((fb, bb, bb2, fb2))
    bm.faces.new((front[0][0], back[0][0], back[0][1], front[0][1]))
    bm.faces.new((front[-1][0], front[-1][1], back[-1][1], back[-1][0]))
    return emit(a, name, bm, mat, xform(loc, rot), True, angle=50.0)


def copy(a, obj, name, loc=(0, 0, 0), rot=(0, 0, 0), mirror=None):
    """Duplicate obj's mesh with an extra transform; mirror='X'|'Y'|'Z' flips."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    m = xform(loc, rot)
    if mirror:
        s = Vector((-1 if mirror == "X" else 1, -1 if mirror == "Y" else 1, -1 if mirror == "Z" else 1))
        m = m @ Matrix.Diagonal((*s, 1.0))
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
    if m.determinant() < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    me = bpy.data.meshes.new(f"{a.name} | {name}")
    bm.to_mesh(me)
    bm.free()
    for mt in obj.data.materials:
        me.materials.append(mt)
    out = bpy.data.objects.new(me.name, me)
    a.collection.objects.link(out)
    out.parent = a.root
    out.matrix_parent_inverse = Matrix.Identity(4)
    a.objects.append(out)
    return out


def join(a, objects, name):
    """Merge mesh objects of asset a into one (materials remapped)."""
    objects = [o for o in objects if o.type == "MESH"]
    if not objects:
        return None
    mats = []
    bm = bmesh.new()
    for o in objects:
        before = len(bm.faces)
        bm.from_mesh(o.data)
        bm.faces.ensure_lookup_table()
        remap = []
        for mt in o.data.materials:
            if mt not in mats:
                mats.append(mt)
            remap.append(mats.index(mt))
        for f in list(bm.faces)[before:]:
            f.material_index = remap[f.material_index] if remap else 0
    me = bpy.data.meshes.new(f"{a.name} | {name}")
    bm.to_mesh(me)
    bm.free()
    for mt in mats:
        me.materials.append(mt)
    out = bpy.data.objects.new(me.name, me)
    a.collection.objects.link(out)
    out.parent = a.root
    out.matrix_parent_inverse = Matrix.Identity(4)
    for o in objects:
        data = o.data
        if o in a.objects:
            a.objects.remove(o)
        bpy.data.objects.remove(o)
        if data.users == 0:
            bpy.data.meshes.remove(data)
    a.objects.append(out)
    return out


_join = join


def _bake_local(root, obj):
    """Bake obj's transform relative to root into its mesh; identity afterwards."""
    local = root.matrix_world.inverted() @ obj.matrix_world
    if obj.data.users > 1:
        obj.data = obj.data.copy()
    obj.data.transform(local)
    if local.determinant() < 0:
        obj.data.flip_normals()
    obj.parent = root
    obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.matrix_basis = Matrix.Identity(4)


def finish_asset(a, join="none", shade=None, recenter=False):
    """join: none | material | all. shade: None (keep) | flat | smooth.
    recenter (ground origin only): move geometry so bbox XY centre = 0, min Z = 0.
    Bakes any remaining transforms and returns check_asset(...) stats."""
    meshes = [o for o in a.collection.objects if o.type == "MESH"]
    for o in meshes:
        if o.modifiers:
            raise ValueError(f"{o.name}: modifiers must be applied by the builders")
        _bake_local(a.root, o)
    if join == "material":
        groups = {}
        for o in meshes:
            key = o.data.materials[0].name if o.data.materials else ""
            groups.setdefault(key, []).append(o)
        for key, objs in groups.items():
            if len(objs) > 1 or len(objs[0].data.materials) > 1:
                _join(a, objs, key.split(" | ")[-1] if key else "mesh")
    elif join == "all":
        _join(a, meshes, "mesh")
    meshes = [o for o in a.collection.objects if o.type == "MESH"]
    if shade in ("flat", "smooth"):
        for o in meshes:
            o.data.shade_flat() if shade == "flat" else o.data.shade_smooth()
    if recenter and a.origin == "ground":
        pts = [v.co for o in meshes for v in o.data.vertices]
        lo = Vector([min(p[i] for p in pts) for i in range(3)])
        hi = Vector([max(p[i] for p in pts) for i in range(3)])
        shift = Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))
        for o in meshes:
            o.data.transform(shift)
    return check_asset(a.collection, origin=a.origin, max_tris=a.max_tris, min_tris=a.min_tris, solid=a.solid)


# ---------------------------------------------------------------- QA
def _islands(bm):
    seen, islands = set(), []
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, isl = [f], []
        seen.add(f.index)
        while stack:
            g = stack.pop()
            isl.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen:
                        seen.add(h.index)
                        stack.append(h)
        islands.append(isl)
    return islands


def _mesh_stats(bm):
    bm.faces.ensure_lookup_table()
    bm.faces.index_update()
    st = {"ngons": 0, "nonmanifold": 0, "open": 0, "inconsistent": 0, "flipped": 0, "degenerate": 0}
    st["ngons"] = sum(1 for f in bm.faces if len(f.verts) > 4)
    st["degenerate"] = sum(1 for f in bm.faces if f.calc_area() < 1e-10)
    for e in bm.edges:
        n = len(e.link_faces)
        if n == 0 or n > 2:
            st["nonmanifold"] += 1
        elif n == 1:
            st["open"] += 1
        else:
            l1, l2 = e.link_loops
            if l1.vert == l2.vert:
                st["inconsistent"] += 1
    for isl in _islands(bm):
        closed = all(len(e.link_faces) == 2 for f in isl for e in f.edges)
        if not closed:
            continue
        vol = 0.0
        for f in isl:
            vs = [v.co for v in f.verts]
            for i in range(1, len(vs) - 1):
                vol += vs[0].dot(vs[i].cross(vs[i + 1])) / 6.0
        if vol < -1e-12:
            st["flipped"] += 1
    return st


def check_asset(coll, origin=None, max_tris=None, min_tris=None, solid=None, ground_tol=0.001, ground_embed=None,
                xy_tol=None):
    root = find_root(coll)
    res = {"collection": coll.name, "root": root.name if root else None, "issues": []}
    issues = res["issues"]
    if root is None:
        issues.append("no ROOT")
        res["ok"] = False
        return res
    origin = origin or root.get("eldoria_origin", "ground")
    max_tris = max_tris if max_tris is not None else root.get("eldoria_max_tris", 1500)
    min_tris = min_tris if min_tris is not None else root.get("eldoria_min_tris", 0)
    solid = solid if solid is not None else bool(root.get("eldoria_solid", True))
    if ground_embed is None and "eldoria_ground_embed" in root:
        ground_embed = float(root["eldoria_ground_embed"])
    if xy_tol is None and "eldoria_xy_tol" in root:
        xy_tol = float(root["eldoria_xy_tol"])
    res.update(id=root.get("catalog_id", ""), origin=origin, max_tris=max_tris)
    expected = ROOT_PREFIX + coll.name.split(" | ", 1)[-1]
    if root.name != expected:
        issues.append(f"ROOT name {root.name!r} != {expected!r}")
    if root.type != "EMPTY":
        issues.append("ROOT is not an empty")
    _, rq, rs = root.matrix_world.decompose()
    if rq.angle > 1e-5 or any(abs(s - 1) > 1e-5 for s in rs):
        issues.append("ROOT has rotation/scale")
    dg = bpy.context.evaluated_depsgraph_get()
    inv = root.matrix_world.inverted()
    tris, mats, empty_slots, unapplied, orphans, mods = 0, [], 0, [], [], []
    agg = {"ngons": 0, "nonmanifold": 0, "open": 0, "inconsistent": 0, "flipped": 0, "degenerate": 0}
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    meshes = [o for o in coll.all_objects if o.type == "MESH"]
    for o in coll.all_objects:
        if o is root:
            continue
        p = o.parent
        while p is not None and p is not root:
            p = p.parent
        if p is None:
            orphans.append(o.name)
    for o in meshes:
        if o.modifiers:
            mods.append(o.name)
        local = inv @ o.matrix_world
        _, q, s = local.decompose()
        if q.angle > 1e-4 or any(abs(x - 1) > 1e-4 for x in s):
            unapplied.append(o.name)
        for slot in o.material_slots:
            if slot.material is None:
                empty_slots += 1
            elif slot.material not in mats:
                mats.append(slot.material)
        eo = o.evaluated_get(dg)
        me = eo.to_mesh()
        me.calc_loop_triangles()
        tris += len(me.loop_triangles)
        m = inv @ o.matrix_world
        for v in me.vertices:
            w = m @ v.co
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.transform(m)
        if m.determinant() < 0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
        st = _mesh_stats(bm)
        bm.free()
        eo.to_mesh_clear()
        for k in agg:
            agg[k] += st[k]
    if not meshes:
        issues.append("no meshes")
        res["ok"] = False
        return res
    dims = hi - lo
    res.update(tris=tris, dims=tuple(round(x, 3) for x in dims), min=tuple(round(x, 3) for x in lo),
               max=tuple(round(x, 3) for x in hi), materials=[m.name for m in mats], **agg)
    if tris > max_tris:
        issues.append(f"triangles {tris} > {max_tris}")
    if tris < min_tris:
        issues.append(f"triangles {tris} < {min_tris}")
    for k in ("ngons", "nonmanifold", "inconsistent", "flipped", "degenerate"):
        if agg[k]:
            issues.append(f"{k} {agg[k]}")
    if solid and agg["open"]:
        issues.append(f"open edges {agg['open']}")
    if unapplied:
        issues.append(f"unapplied rotation/scale: {len(unapplied)}")
    if orphans:
        issues.append(f"not parented to ROOT: {len(orphans)}")
    if mods:
        issues.append(f"unapplied modifiers: {len(mods)}")
    if len(mats) > MAX_MATERIALS:
        issues.append(f"materials {len(mats)} > {MAX_MATERIALS}")
    if empty_slots:
        issues.append(f"empty material slots {empty_slots}")
    for m in mats:
        emissive = False
        if m.node_tree:
            for n in m.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED" and n.inputs["Emission Strength"].default_value > 0 and \
                        max(n.inputs["Emission Color"].default_value[:3]) > 0:
                    emissive = True
                if n.type == "TEX_IMAGE" and n.image is not None:
                    img = n.image
                    if img.packed_file:
                        issues.append(f"packed image {img.name}")
                    elif not img.filepath:
                        issues.append(f"empty image path {img.name}")
                    elif not img.filepath.startswith("//"):
                        issues.append(f"absolute image path {img.name}")
        if emissive and not m.name.endswith(NEON_SUFFIX):
            issues.append(f"emissive material without {NEON_SUFFIX}: {m.name}")
    cx, cy = (lo.x + hi.x) / 2, (lo.y + hi.y) / 2
    if origin == "ground":
        tol_xy = xy_tol if xy_tol is not None else 0.1 * max(dims.x, dims.y) + 0.01
        embed = ground_embed or 0.0
        if lo.z > ground_tol or lo.z < -(embed + ground_tol):
            issues.append(f"min Z {lo.z:.4f} not on ground")
        if abs(cx) > tol_xy or abs(cy) > tol_xy:
            issues.append(f"origin off ground centre ({cx:.3f}, {cy:.3f})")
    elif origin == "centre":
        c = (lo + hi) / 2
        tol = xy_tol if xy_tol is not None else 0.1 * max(dims) + 0.005
        if c.length > tol:
            issues.append(f"origin off centre ({c.x:.3f}, {c.y:.3f}, {c.z:.3f})")
    else:
        if not all(lo[i] - 0.02 <= 0.0 <= hi[i] + 0.02 for i in range(3)):
            issues.append("grip origin outside the asset bounds")
    waive = [k.strip() for k in str(root.get("eldoria_waive", "")).split(",") if k.strip()]
    res["waived"] = [i for i in issues if any(i.startswith(k) for k in waive)]
    res["issues"] = issues = [i for i in issues if i not in res["waived"]]
    res["ok"] = not issues
    return res


def check_library(library):
    return [check_asset(c) for c in library.children if find_root(c) is not None]


def print_qa_table(results):
    hdr = f"{'ID':9} {'collection':44} {'tris':>5} {'max':>5} {'mat':>3} {'ngon':>4} {'nm':>3} {'open':>4} {'flip':>4}  {'dims (m)':22} status"
    print(hdr)
    print("-" * len(hdr))
    for r in results:
        dims = "x".join(f"{d:.2f}" for d in r.get("dims", ())) if r.get("dims") else "-"
        status = "OK" if r["ok"] else "FAIL: " + "; ".join(r["issues"])
        if r.get("waived"):
            status += " (WAIVED: " + "; ".join(r["waived"]) + ")"
        print(f"{r.get('id', ''):9} {r['collection'][:44]:44} {r.get('tris', 0):5} {r.get('max_tris', 0):5} "
              f"{len(r.get('materials', [])):3} {r.get('ngons', 0):4} {r.get('nonmanifold', 0):3} "
              f"{r.get('open', 0):4} {r.get('flipped', 0) + r.get('inconsistent', 0):4}  {dims:22} {status}")
    bad = sum(1 for r in results if not r["ok"])
    print(f"QA: {len(results) - bad}/{len(results)} assets pass")


_ABS_PATTERNS = (rb"[A-Za-z]:[\\/]+(?:Users|Documents and Settings|home)[\\/]", rb"/home/[A-Za-z0-9_.-]+/",
                 rb"/Users/[A-Za-z0-9_.-]+/")


def scan_blend_for_absolute_paths(path):
    """Return absolute user-path strings found in an (uncompressed) .blend."""
    data = Path(path).read_bytes()
    hits = set()
    for pat in _ABS_PATTERNS:
        for m in re.finditer(pat + rb"[^\x00]{0,80}", data):
            hits.add(m.group(0).decode("latin-1"))
    return sorted(hits)


# ---------------------------------------------------------------- render / export / save
def _bounds_world(coll):
    pts = []
    for o in coll.all_objects:
        if o.type == "MESH":
            pts += [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = Vector([min(p[i] for p in pts) for i in range(3)])
    hi = Vector([max(p[i] for p in pts) for i in range(3)])
    return lo, hi


def render_views(coll, outdir, views=VIEWS, size=RENDER_SIZE, scale_ref=None):
    """Render orthographic Workbench views of one asset to <outdir>/<view>.png in
    a temporary scene (nothing persists). scale_ref: add a 5.2-stud figure
    (default: True for ground-origin assets)."""
    outdir = Path(outdir).resolve()
    outdir.mkdir(parents=True, exist_ok=True)
    root = find_root(coll)
    if scale_ref is None:
        scale_ref = root.get("eldoria_origin", "ground") == "ground"
    lo, hi = _bounds_world(coll)
    scene = bpy.data.scenes.new("QA | render")
    world = bpy.data.worlds.new("QA | world")
    cam_data = bpy.data.cameras.new("QA | camera")
    cam = bpy.data.objects.new("QA | camera", cam_data)
    extra = []
    written = []
    try:
        scene.collection.children.link(coll)
        scene.collection.objects.link(cam)
        world.color = (0.20, 0.21, 0.23)
        scene.world = world
        scene.camera = cam
        if scale_ref:
            me = bpy.data.meshes.new("QA | scale figure")
            bm = bm_box((0.5, 0.3, CHARACTER_HEIGHT))
            bm.transform(Matrix.Translation((hi.x + 0.6, (lo.y + hi.y) / 2, root.matrix_world.translation.z
                                             + CHARACTER_HEIGHT / 2)))
            bm.to_mesh(me)
            bm.free()
            me.materials.append(material("QA | scale figure", PALETTES["neutral"]["char"]))
            fig = bpy.data.objects.new("QA | scale figure", me)
            scene.collection.objects.link(fig)
            extra.append(fig)
            hi = Vector((hi.x + 0.85, hi.y, max(hi.z, root.matrix_world.translation.z + CHARACTER_HEIGHT)))
        center = (lo + hi) / 2
        corners = [Vector((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]
        r = scene.render
        r.engine = "BLENDER_WORKBENCH"
        r.threads_mode = "FIXED"
        r.threads = RENDER_THREADS
        r.resolution_x = r.resolution_y = size
        r.resolution_percentage = 100
        r.film_transparent = False
        r.image_settings.file_format = "PNG"
        r.image_settings.color_mode = "RGB"
        scene.view_settings.view_transform = "Standard"
        sh = scene.display.shading
        sh.light = "STUDIO"
        sh.color_type = "MATERIAL"
        sh.show_cavity = True
        sh.cavity_type = "BOTH"
        sh.show_shadows = False
        sh.show_object_outline = False
        scene.display.render_aa = "8"
        cam_data.type = "ORTHO"
        dist = (hi - lo).length * 2 + 2.0
        cam_data.clip_start = 0.01
        cam_data.clip_end = dist * 3
        for name, d in views:
            d = Vector(d).normalized()
            q = (-d).to_track_quat("-Z", "Y")
            right, up = q @ Vector((1, 0, 0)), q @ Vector((0, 1, 0))
            w = max(c.dot(right) for c in corners) - min(c.dot(right) for c in corners)
            h = max(c.dot(up) for c in corners) - min(c.dot(up) for c in corners)
            cam_data.ortho_scale = max(w, h, 0.05) * 1.12
            cam.location = center + d * dist
            cam.rotation_euler = q.to_euler()
            path = outdir / f"{name}.png"
            r.filepath = str(path)
            bpy.ops.render.render(write_still=True, scene=scene.name)
            written.append(path)
    finally:
        r = scene.render
        r.filepath = "//"
        bpy.data.scenes.remove(scene)
        for o in extra:
            me = o.data
            bpy.data.objects.remove(o)
            bpy.data.meshes.remove(me)
        bpy.data.objects.remove(cam)
        bpy.data.cameras.remove(cam_data)
        bpy.data.worlds.remove(world)
        fig_mat = bpy.data.materials.get("QA | scale figure")
        if fig_mat is not None and fig_mat.users == 0:
            bpy.data.materials.remove(fig_mat)
    return written


def export_fbx(coll, outdir):
    """Export one asset like tools/export-roblox-fbx.py, in the CURRENT scene
    (ROOT moved to the origin temporarily, selection cleared first). Verifies
    that the file holds at least one Geometry entry per mesh object and raises
    otherwise. Returns the FBX path."""
    outdir = Path(outdir).resolve()
    outdir.mkdir(parents=True, exist_ok=True)
    root = find_root(coll)
    dest = outdir / f"{safe_name(coll)}.fbx"
    scene = bpy.context.scene
    vl = bpy.context.view_layer
    if coll not in scene.collection.children_recursive:
        scene.collection.children.link(coll)
    layer = _find_layer_collection(vl.layer_collection, coll)
    if layer is None:
        raise RuntimeError(f"collection not in the current view layer: {coll.name}")
    stack = [layer]
    while stack:
        n = stack.pop()
        n.exclude = False
        n.hide_viewport = False
        stack.extend(n.children)
    objs = list(coll.objects)
    mesh_count = sum(1 for o in objs if o.type == "MESH")
    previous = root.location.copy()
    try:
        root.location = (0, 0, 0)
        vl.update()
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.hide_set(False, view_layer=vl)
            o.hide_viewport = False
            o.select_set(True, view_layer=vl)
        vl.objects.active = root
        if dest.exists():
            dest.unlink()
        result = bpy.ops.export_scene.fbx(
            filepath=str(dest), use_selection=True, apply_unit_scale=True, global_scale=1.0,
            axis_forward="-Z", axis_up="Y", add_leaf_bones=False, object_types={"EMPTY", "MESH"},
            path_mode="STRIP", embed_textures=False)
        if "FINISHED" not in result or not dest.exists():
            raise RuntimeError(f"FBX export failed: {coll.name}")
        geometry = dest.read_bytes().count(b"Geometry")
        if geometry < mesh_count:
            raise RuntimeError(f"FBX export of {coll.name} is incomplete: {geometry} Geometry entries "
                               f"for {mesh_count} mesh objects ({dest})")
    finally:
        root.location = previous
        vl.update()
        bpy.ops.object.select_all(action="DESELECT")
    return dest


def _find_layer_collection(layer_coll, coll):
    if layer_coll.collection == coll:
        return layer_coll
    for child in layer_coll.children:
        found = _find_layer_collection(child, coll)
        if found is not None:
            return found
    return None


def save_blend(path):
    """Write all scenes and their dependencies, uncompressed, relative paths.
    Uses bpy.data.libraries.write instead of wm.save_as_mainfile because the
    latter stores the OS document folder (an absolute personal path) in the
    window-manager block. The file has no UI layout; Blender opens it with the
    default UI."""
    for sc in bpy.data.scenes:
        sc.render.filepath = "//"
    bpy.data.libraries.write(str(Path(path).resolve()), set(bpy.data.scenes), path_remap="RELATIVE_ALL",
                             fake_user=False, compress=False)


def main(run, blend_name, argv=None):
    """Parse '-- <outdir> [--previews DIR] [--fbx DIR] [--save-on-fail]', start
    from factory settings, call run(library), QA every asset, save
    <outdir>/<blend_name> (never overwrites), then render/export if asked."""
    if argv is None:
        argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python <generator> --")
    ap.add_argument("outdir")
    ap.add_argument("--previews")
    ap.add_argument("--fbx")
    ap.add_argument("--save-on-fail", action="store_true")
    args = ap.parse_args(argv)
    target = Path(args.outdir).resolve() / blend_name
    if target.exists():
        raise SystemExit(f"refusing to overwrite existing {target}")
    target.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    library = new_library()
    run(library)
    results = check_library(library)
    print_qa_table(results)
    failed = [r for r in results if not r["ok"]]
    if failed and not args.save_on_fail:
        raise SystemExit(f"QA failed for {len(failed)} assets; nothing saved")
    save_blend(target)
    hits = scan_blend_for_absolute_paths(target)
    if hits:
        print("WARNING absolute paths in .blend:", hits)
    print(f"SAVED {target}")
    if args.previews:
        for coll in library.children:
            root = find_root(coll)
            if root is not None and root.get("eldoria_render", False):
                render_views(coll, Path(args.previews) / root.get("catalog_id", safe_name(coll)))
        print(f"PREVIEWS {args.previews}")
    if args.fbx:
        n = sum(1 for coll in library.children if find_root(coll) and export_fbx(coll, args.fbx))
        print(f"EXPORTED {n} FBX files to {args.fbx}")
    if failed:
        raise SystemExit(f"QA failed for {len(failed)} assets (saved because --save-on-fail)")
    return results
