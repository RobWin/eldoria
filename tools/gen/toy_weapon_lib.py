"""Toy-style modular weapon parts (RobelioR design-sheet look): flat palette, chunky faceted geometry.

Runs inside Blender's bundled Python only (bmesh / mathutils / bpy). Imported, never executed:
tools/gen/build_toy_sword.py is the first user; later race/type variants reuse the part builders.

Frame (same as longsword v3): weapon axis = Blender +Y (tip up), width = Z, thickness = X, origin = hand grip.
Every builder appends faces to a bmesh and returns them; material slots are palette keys resolved by
`material_slots()`. Colour is carried per material base colour (exported as vertex colours); nothing here
needs UVs, textures or gloss. All detail (bevels, ridge, wraps, gems) is geometry.
"""

import math

import bmesh
import bpy
from mathutils import Vector

# sRGB hex, flat toy palette (no gradients, no gloss). Keys are the part-builder material keys.
PALETTE = {
    "steel_light": "#F2EFE9",
    "steel_mid": "#D9D4CE",
    "steel_dark": "#BFB8B0",
    "gold": "#E9B23A",
    "gold_dark": "#A9751E",
    "leather_light": "#C77C3B",
    "leather_dark": "#8A4E24",
    "blue": "#2F6FE3",
    "red": "#C9343C",
    "leaf_green": "#4FA33F",
}
MAT_PREFIX = "Toy | "


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def linear_rgb(hex_colour):
    h = hex_colour.lstrip("#")
    return tuple(srgb_to_linear(int(h[i:i + 2], 16) / 255.0) for i in (0, 2, 4))


def material_name(key):
    return MAT_PREFIX + key.replace("_", " ")


def make_material(key):
    """Flat Principled material: base colour only (matte, no metal). Reused by name."""
    name = material_name(key)
    found = bpy.data.materials.get(name)
    if found is not None:
        return found
    lin = (*linear_rgb(PALETTE[key]), 1.0)
    m = bpy.data.materials.new(name)
    m.diffuse_color = lin
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = lin
    p.inputs["Roughness"].default_value = 1.0
    p.inputs["Metallic"].default_value = 0.0
    return m


def material_slots(me, keys):
    """Attach palette materials to the mesh in `keys` order; face material_index = index into `keys`."""
    for k in keys:
        me.materials.append(make_material(k))


class Parts:
    """A bmesh plus the ordered material keys its faces refer to."""

    def __init__(self):
        self.bm = bmesh.new()
        self.keys = []

    def mat(self, key):
        if key not in self.keys:
            self.keys.append(key)
        return self.keys.index(key)

    def to_mesh(self, name):
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces[:])
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        material_slots(me, self.keys)
        return me


# ---------------------------------------------------------------- generic mesh helpers
def loft(parts, rings, key, cap_start=True, cap_end=True):
    """Bridge rings (lists of Vectors, same length; a 1-point ring is an apex). Flat shaded, ngon caps."""
    bm, mi = parts.bm, parts.mat(key)
    vs = [[bm.verts.new(p) for p in ring] for ring in rings]
    faces = []
    for a, b in zip(vs, vs[1:]):
        if len(a) == 1 or len(b) == 1:
            apex, ring = (a[0], b) if len(a) == 1 else (b[0], a)
            for i in range(len(ring)):
                faces.append(bm.faces.new((ring[i], ring[(i + 1) % len(ring)], apex)))
        else:
            n = len(a)
            for i in range(n):
                faces.append(bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i])))
    if cap_start and len(vs[0]) > 2:
        faces.append(bm.faces.new(vs[0]))
    if cap_end and len(vs[-1]) > 2:
        faces.append(bm.faces.new(list(reversed(vs[-1]))))
    for f in faces:
        f.material_index = mi
        f.smooth = False
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    return faces


def lathe_ring(r, y, sides=8, start_deg=22.5):
    """Ring around the Y axis; start 22.5 deg with 8 sides puts flat faces on +/-X and +/-Z."""
    return [Vector((r * math.cos(math.radians(start_deg) + 2 * math.pi * k / sides), y,
                    r * math.sin(math.radians(start_deg) + 2 * math.pi * k / sides))) for k in range(sides)]


def lathe(parts, profile, key, sides=8, start_deg=22.5, cap_start=True, cap_end=True):
    """profile = [(radius, y), ...]; radius 0 gives an apex."""
    rings = [[Vector((0.0, y, 0.0))] if r <= 0 else lathe_ring(r, y, sides, start_deg) for r, y in profile]
    return loft(parts, rings, key, cap_start, cap_end)


def bevel_prism(parts, outline, half_thick, bevel, key, axis="X", centre=(0.0, 0.0), offset=0.0):
    """Bevelled prism from a 2D outline [(u, v), ...] given as offsets from `centre` = (cu, cv).
    axis "X": outline plane is (u -> Z, v -> Y), the prism runs along X around `offset`;
    axis "Z": (u -> X, v -> Y), runs along Z. Both end faces are inset by `bevel` (fraction of the outline
    size), so every outline edge gets a chamfer facet."""
    cu, cv = centre
    s = 1.0 - bevel
    layers = ((offset - half_thick, s), (offset - half_thick * 0.5, 1.0), (offset + half_thick * 0.5, 1.0),
              (offset + half_thick, s))

    def pt(w, u, v):
        return Vector((w, cv + v, cu + u)) if axis == "X" else Vector((cu + u, cv + v, w))

    rings = [[pt(w, u * sc, v * sc) for u, v in outline] for w, sc in layers]
    return loft(parts, rings, key)


# ---------------------------------------------------------------- modular parts
def blade(parts, outline, half_thick, y_base=None, shoulder=(0.5, 0.78), key_main="steel_light",
          key_bevel="steel_dark", thick_of=None, key_alt="steel_mid"):
    """Broad flat blade with centre ridge and bevelled edges.
    outline = [(y, half_width), ...] bottom to top; the last entry may have half_width 0 (faceted point).
    Cross section (8 corners): ridge (+/-t, 0), shoulder (+/-s_t*t, +/-s_w*w), edge (0, +/-w). Main facets use
    `key_main` on the z>0 half and `key_alt` on the z<0 half (ridge halves in different shades), edge bevels `key_bevel`. thick_of(y) -> multiplier of half_thick (default 1)."""
    bm = parts.bm
    s_t, s_w = shoulder
    mm, mb, ma = parts.mat(key_main), parts.mat(key_bevel), parts.mat(key_alt)
    rings, tip = [], None
    for y, w in outline:
        t = half_thick * (thick_of(y) if thick_of else 1.0)
        if w <= 0:
            tip = Vector((0.0, y, 0.0))
            continue
        pts = [(t, 0.0), (s_t * t, s_w * w), (0.0, w), (-s_t * t, s_w * w), (-t, 0.0), (-s_t * t, -s_w * w),
               (0.0, -w), (s_t * t, -s_w * w)]
        rings.append([Vector((x, y, z)) for x, z in pts])
    vs = [[bm.verts.new(p) for p in ring] for ring in rings]
    apex = bm.verts.new(tip) if tip is not None else None
    faces = []

    def facet(a, b, c, d=None):
        f = bm.faces.new((a, b, c) if d is None else (a, b, c, d))
        faces.append(f)
        return f

    # corner pairs (i, i+1): 0-1 main, 1-2 bevel, 2-3 bevel, 3-4 main, 4-5 main, 5-6 bevel, 6-7 bevel, 7-0 main
    kind = [mm, mb, mb, mm, ma, mb, mb, ma]  # ridge halves: z>0 light, z<0 alt shade
    for a, b in zip(vs, vs[1:]):
        for i in range(8):
            f = facet(a[i], a[(i + 1) % 8], b[(i + 1) % 8], b[i])
            f.material_index = kind[i]
    if apex is not None:
        for i in range(8):
            f = facet(vs[-1][i], vs[-1][(i + 1) % 8], apex)
            f.material_index = kind[i]
    cap = bm.faces.new(vs[0])
    faces.append(cap)
    cap.material_index = mm
    for f in faces:
        f.smooth = False
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    return faces


def guard_rings(path, chamfer=0.55):
    """Octagon sections swept along a path in the (Z, Y) plane. path items: (z, y, half_x, half_normal) for
    z >= 0; mirrored to -z automatically. The section normal follows the path (arms curve up)."""
    pts = [(-z, y, sx, sn) for z, y, sx, sn in reversed(path[1:])] + list(path)
    rings = []
    for i, (z, y, sx, sn) in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
        tz, ty = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(tz, ty)
        tz, ty = tz / ln, ty / ln
        nz, ny = -ty, tz
        c = chamfer
        octo = ((sx, c * sn), (c * sx, sn), (-c * sx, sn), (-sx, c * sn), (-sx, -c * sn), (-c * sx, -sn),
                (c * sx, -sn), (sx, -c * sn))
        rings.append([Vector((u, y + v * ny, z + v * nz)) for u, v in octo])
    return rings


def guard(parts, path, key="gold", chamfer=0.55):
    """Chunky crossguard: swept chamfered octagon, ends flared and curved towards the blade tip."""
    return loft(parts, guard_rings(path, chamfer), key)


def diamond_mount(parts, centre, up, down, half_w, half_thick, bevel=0.25, key="gold"):
    """Gold rhombus mount (bevelled prism along X) at centre = (y, z): rises `up` above and drops `down` below
    the centre, `half_w` wide in Z. Carries the central gem of a crossguard and gives the tall sheet silhouette."""
    cy, cz = centre
    outline = [(0.0, up), (half_w, 0.0), (0.0, -down), (-half_w, 0.0)]
    return bevel_prism(parts, outline, half_thick, bevel, key, axis="X", centre=(cz, cy))


def gem(parts, centre, side, x_face, half_h, half_w, height, key="blue", table=0.45, bezel=None,
        bezel_key="gold_dark", bezel_half_thick=0.005):
    """Faceted diamond gem on the +X (side=1) or -X (side=-1) face; centre = (y, z) in the face plane.
    Four sloped facets plus a flat table. Optional gold bezel (bevelled prism of the same rhombus, scale
    `bezel`) behind it."""
    cy, cz = centre
    if bezel:
        outline = [(0.0, half_h * bezel), (half_w * bezel, 0.0), (0.0, -half_h * bezel), (-half_w * bezel, 0.0)]
        bevel_prism(parts, outline, bezel_half_thick, 0.22, bezel_key, axis="X", centre=(cz, cy),
                    offset=side * (x_face + bezel_half_thick - 0.002))

    def rh(scale, x):
        return [Vector((side * x, cy + v * scale, cz + u * scale))
                for u, v in ((0.0, half_h), (half_w, 0.0), (0.0, -half_h), (-half_w, 0.0))]

    base_x = x_face + (bezel_half_thick * 2 - 0.002 if bezel else 0.0)
    return loft(parts, [rh(1.0, base_x), rh(table, base_x + height)], key)


def helix_strip(parts, y0, y1, radius, turns, width, lift, key, sign=1, per_turn=14):
    """Leather strip following a helix around the Y axis (geometry, square section along the path)."""
    n = max(int(turns * per_turn), 2)
    pts = []
    for i in range(n + 1):
        f = i / n
        a = sign * 2 * math.pi * turns * f
        pts.append(Vector((radius * math.cos(a), y0 + (y1 - y0) * f, radius * math.sin(a))))
    rings = []
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, n)] - pts[max(i - 1, 0)]).normalized()
        nrm = Vector((p.x, 0.0, p.z)).normalized()
        bn = t.cross(nrm).normalized()
        hw = width / 2
        rings.append([p + nrm * lift + bn * hw, p + nrm * lift - bn * hw, p - nrm * 0.004 - bn * hw,
                      p - nrm * 0.004 + bn * hw])
    return loft(parts, rings, key)


def grip(parts, y0, y1, radius, turns, strip_w, lift, key_core="leather_dark", key_band="leather_light",
         sides=8):
    """Wrapped grip: dark core prism plus two crossing helical leather strips (geometry)."""
    lathe(parts, [(radius, y0), (radius, y1)], key_core, sides)
    out = []
    for sign in (1, -1):
        out += helix_strip(parts, y0 + 0.004, y1 - 0.004, radius * 0.96, turns, strip_w, lift, key_band, sign)
    return out


def tongue(parts, centre, up, down, half_w, half_thick, bevel=0.3, key="gold"):
    """Pointed gold tongue (bevelled prism along X) rising from the guard centre up the blade, both faces."""
    cy, cz = centre
    outline = [(0.0, up), (half_w, 0.0), (0.0, -down), (-half_w, 0.0)]
    return bevel_prism(parts, outline, half_thick, bevel, key, axis="X", centre=(cz, cy))


def ferrule(parts, y0, y1, radius, key="gold", chamfer=0.004, sides=8):
    """Short chamfered metal ring around the grip ends."""
    prof = [(radius - chamfer * 1.5, y0), (radius, y0 + chamfer), (radius, y1 - chamfer), (radius - chamfer * 1.5, y1)]
    return lathe(parts, prof, key, sides)


def pommel(parts, profile, key="gold", sides=8):
    """Faceted pommel: lathe profile [(r, y), ...] from the grip end down to the lowest point (flat cap)."""
    return lathe(parts, profile, key, sides)
