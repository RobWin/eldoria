"""Shared helpers for Eldoria character accessory generators.

Runs only inside Blender's bundled Python (bpy, bmesh, mathutils). It is
deliberately independent of tools/gen/common.py (owned by another work
package); function names follow the same spirit so the two can be merged later.

Conventions
- Builders take dimensions in Roblox studs; geometry is stored in metres
  (1 stud = 0.28 m, 1 Blender unit = 1 m, Z up). The character faces -Y.
- Every builder returns an object whose modifiers are applied when the
  accessory is assembled (assemble_accessory joins all parts into ONE mesh,
  because a Roblox Accessory has a single Handle MeshPart).
- Accessory origin = its standard R15 attachment point (see R15_ATTACHMENTS).
- Deterministic: no unseeded randomness (SEED below).

The R15 dummy below is APPROXIMATE (block sizes from memory of the default
blocky R15 rig, not measured in Studio). It is for fitting and renders only
and is never exported as an asset.
"""
import json
import math
import random
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

STUD_M = 0.28
SEED = 1919
RNG = random.Random(SEED)


def m(value):
    """Studs to metres."""
    return value * STUD_M


def mv(vec):
    return Vector((vec[0] * STUD_M, vec[1] * STUD_M, vec[2] * STUD_M))


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


# --------------------------------------------------------------------------- materials
# name: (sRGB 0-255, metallic, roughness). Matte painted look: low metallic, no mirror metal.
PALETTE = {
    "Steel": ((156, 164, 176), 0.35, 0.5),
    "Steel_Dark": ((86, 92, 104), 0.3, 0.55),
    "Brass": ((206, 154, 64), 0.45, 0.45),
    "Cloth_Blue": ((34, 64, 150), 0.0, 0.85),
    "Cloth_BlueDark": ((20, 36, 92), 0.0, 0.85),
    "Cloth_Green": ((62, 96, 46), 0.0, 0.85),
    "Cloth_GreenDark": ((40, 64, 34), 0.0, 0.85),
    "Cloth_Ochre": ((168, 126, 64), 0.0, 0.85),
    "Cloth_Cream": ((226, 214, 184), 0.0, 0.85),
    "Leather": ((112, 66, 34), 0.0, 0.7),
    "Leather_Dark": ((64, 40, 24), 0.0, 0.7),
    "Wood": ((128, 86, 46), 0.0, 0.8),
    "Feather": ((232, 226, 210), 0.0, 0.9),
    "Hair_Brown": ((98, 60, 32), 0.0, 0.75),
    "Hair_Honey": ((168, 118, 64), 0.0, 0.75),
    "Brow_Dark": ((52, 34, 22), 0.0, 0.8),
    "Glass_Teal": ((56, 112, 124), 0.2, 0.25),
    "Arcane_Neon": ((96, 176, 255), 0.0, 0.4),
    # Reference dummy only (never exported)
    "Dummy_Skin": ((232, 197, 166), 0.0, 0.7),
    "Dummy_Body": ((70, 90, 130), 0.0, 0.8),
    "Dummy_Eye": ((28, 22, 20), 0.0, 0.5),
}


def material(name):
    """Material factory by name; emissive when the name ends in _Neon."""
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    if name not in PALETTE:
        raise KeyError(f"Unknown palette material {name}")
    rgb, metallic, roughness = PALETTE[name]
    lin = tuple(srgb_to_linear(c / 255.0) for c in rgb)
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*lin, 1.0)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*lin, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if name.endswith("_Neon"):
        bsdf.inputs["Emission Color"].default_value = (*lin, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 3.0
    mat["eldoria_srgb"] = list(rgb)
    return mat


# --------------------------------------------------------------------------- primitives
_PARTS = []  # objects created by builders and not yet assembled


def _scratch_collection():
    col = bpy.data.collections.get("_build_scratch")
    if col is None:
        col = bpy.data.collections.new("_build_scratch")
        bpy.context.scene.collection.children.link(col)
    return col


def _object_from_bmesh(name, bm, mat, loc, rot_deg):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    _scratch_collection().objects.link(obj)
    obj.location = mv(loc)
    obj.rotation_euler = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ")
    if mat is not None:
        me.materials.append(material(mat) if isinstance(mat, str) else mat)
    _PARTS.append(obj)
    return obj


def add_bevel(obj, width, segments=1, angle=40.0):
    if width <= 0:
        return obj
    mod = obj.modifiers.new("Bevel", "BEVEL")
    mod.width = m(width)
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle)
    mod.harden_normals = False
    return obj


def add_solidify(obj, thickness, offset=0.0, inner_material=None):
    mod = obj.modifiers.new("Solidify", "SOLIDIFY")
    mod.thickness = m(thickness)
    mod.offset = offset
    mod.use_even_offset = True
    mod.use_rim = True
    if inner_material:
        obj.data.materials.append(material(inner_material))
        mod.material_offset = 1
        mod.material_offset_rim = 1
    return obj


def box(name, size, loc, mat, bevel=0.06, segments=1, rot=(0, 0, 0), top_scale=(1.0, 1.0),
        top_shift=(0.0, 0.0)):
    """Bevelled box. size/loc in studs. top_scale tapers the +Z face (x, y)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        x, y, z = v.co
        if z > 0:
            x, y = x * top_scale[0] + top_shift[0] / size[0], y * top_scale[1] + top_shift[1] / size[1]
        v.co = Vector((m(x * size[0]), m(y * size[1]), m(z * size[2])))
    obj = _object_from_bmesh(name, bm, mat, loc, rot)
    return add_bevel(obj, min(bevel, min(size) * 0.45), segments)


def cylinder(name, radius, depth, loc, mat, verts=8, rot=(0, 0, 0), bevel=0.0, segments=1,
             radius_top=None, scale_xy=(1.0, 1.0)):
    """Cylinder / frustum / cone along local Z. Caps are triangulated later."""
    bm = bmesh.new()
    rt = radius if radius_top is None else radius_top
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=verts,
                          radius1=m(radius), radius2=m(rt), depth=m(depth))
    for v in bm.verts:
        v.co.x *= scale_xy[0]
        v.co.y *= scale_xy[1]
    if rt == 0:
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    obj = _object_from_bmesh(name, bm, mat, loc, rot)
    return add_bevel(obj, bevel, segments)


def wedge(name, size, loc, mat, rot=(0, 0, 0), bevel=0.03):
    """Triangular prism: full width at the bottom (-Z), ridge at the top along Y."""
    sx, sy, sz = size
    bm = bmesh.new()
    pts = [(-sx / 2, -sz / 2), (sx / 2, -sz / 2), (0, sz / 2)]
    front = [bm.verts.new((m(x), m(-sy / 2), m(z))) for x, z in pts]
    back = [bm.verts.new((m(x), m(sy / 2), m(z))) for x, z in pts]
    bm.faces.new(front)
    bm.faces.new(list(reversed(back)))
    for i in range(3):
        j = (i + 1) % 3
        bm.faces.new((front[i], back[i], back[j], front[j]))
    obj = _object_from_bmesh(name, bm, mat, loc, rot)
    return add_bevel(obj, bevel, 1)


def ico(name, radius, loc, mat, rot=(0, 0, 0), scale=(1, 1, 1)):
    """Low octahedron-like gem / knob (8 tris)."""
    bm = bmesh.new()
    r = m(radius)
    pts = [(r * scale[0], 0, 0), (-r * scale[0], 0, 0), (0, r * scale[1], 0), (0, -r * scale[1], 0),
           (0, 0, r * scale[2]), (0, 0, -r * scale[2])]
    v = [bm.verts.new(p) for p in pts]
    for a, b in ((0, 2), (2, 1), (1, 3), (3, 0)):
        bm.faces.new((v[a], v[b], v[4]))
        bm.faces.new((v[b], v[a], v[5]))
    return _object_from_bmesh(name, bm, mat, loc, rot)


def arc_plate(name, center, radius, thickness, angle0, angle1, length, mat, side=1, segments=6,
              end_taper=0.0, bevel=0.03):
    """Curved plate around the Y axis (shoulder lames, bands).

    Angles in degrees: 0 = straight up (+Z), positive = outward (towards +X*side).
    length is the extent along Y (front-back); end_taper shrinks the length at the
    arc ends (0..1) for a rounded, shell-like plan shape.
    """
    bm = bmesh.new()
    rows = []
    for i in range(segments + 1):
        t = i / segments
        a = math.radians(angle0 + (angle1 - angle0) * t)
        taper = 1.0 - end_taper * (2 * t - 1) ** 2
        half = length * taper / 2
        ring = []
        for r in (radius, radius + thickness):
            x = side * r * math.sin(a)
            z = r * math.cos(a)
            ring.append((x, z))
        rows.append([bm.verts.new((m(x), m(y), m(z))) for (x, z) in ring for y in (-half, half)])
    # vertex order per row: inner-front, inner-back, outer-front, outer-back
    for i in range(segments):
        a, b = rows[i], rows[i + 1]
        bm.faces.new((a[0], b[0], b[1], a[1]))  # inner
        bm.faces.new((a[2], a[3], b[3], b[2]))  # outer
        bm.faces.new((a[0], a[2], b[2], b[0]))  # front
        bm.faces.new((a[1], b[1], b[3], a[3]))  # back
    for r, rev in ((rows[0], False), (rows[-1], True)):
        f = (r[0], r[1], r[3], r[2])
        bm.faces.new(tuple(reversed(f)) if rev else f)
    obj = _object_from_bmesh(name, bm, mat, center, (0, 0, 0))
    return add_bevel(obj, bevel, 1, angle=50)


def outline_plate(name, points, thickness, loc, mat, rot=(0, 0, 0), bevel=0.0):
    """Extrude a 2D outline (x, z in studs, facing -Y) by thickness along +Y."""
    bm = bmesh.new()
    front = [bm.verts.new((m(x), 0.0, m(z))) for x, z in points]
    back = [bm.verts.new((m(x), m(thickness), m(z))) for x, z in points]
    bm.faces.new(front)
    bm.faces.new(list(reversed(back)))
    n = len(points)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((front[i], back[i], back[j], front[j]))
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], ngon_method="EAR_CLIP")
    obj = _object_from_bmesh(name, bm, mat, loc, rot)
    return add_bevel(obj, bevel, 1)


def superellipse(rx, ry, segments, exponent):
    pts = []
    for i in range(segments):
        a = 2 * math.pi * i / segments - math.pi / 2  # start at the front (-Y)
        c, s = math.cos(a), math.sin(a)
        x = rx * math.copysign(abs(c) ** (2 / exponent), c)
        y = ry * math.copysign(abs(s) ** (2 / exponent), s)
        pts.append((x, y))
    return pts


def loft(name, rings, mat, segments=12, exponent=2.0, cap_top=False, cap_bottom=False,
         thickness=0.0, inner_material=None, delete=None, bevel=0.0):
    """Loft through rings [(rx, ry, z, cx, cy), ...] (studs, bottom to top).

    exponent 2 = ellipse, higher = rounded rectangle. delete(center_studs) -> bool removes
    faces (e.g. a hood's face opening) before thickness is added.
    """
    bm = bmesh.new()
    loops = []
    for ring in rings:
        rx, ry, z = ring[0], ring[1], ring[2]
        cx = ring[3] if len(ring) > 3 else 0.0
        cy = ring[4] if len(ring) > 4 else 0.0
        loops.append([bm.verts.new((m(cx + x), m(cy + y), m(z)))
                      for x, y in superellipse(rx, ry, segments, exponent)])
    for a, b in zip(loops, loops[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if cap_bottom:
        bm.faces.new(list(reversed(loops[0])))
    if cap_top:
        bm.faces.new(loops[-1])
    if delete:
        doomed = [f for f in bm.faces if delete(f.calc_center_median() / STUD_M)]
        bmesh.ops.delete(bm, geom=doomed, context="FACES")
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], ngon_method="BEAUTY")
    obj = _object_from_bmesh(name, bm, mat, (0, 0, 0), (0, 0, 0))
    if thickness:
        add_solidify(obj, thickness, offset=1.0, inner_material=inner_material)
    return add_bevel(obj, bevel, 1)


def torus(name, rx, ry, minor, loc, mat, major_segments=10, minor_segments=5, rot=(0, 0, 0),
          minor_scale_z=1.0):
    bm = bmesh.new()
    loops = []
    for i in range(major_segments):
        a = 2 * math.pi * i / major_segments
        ca, sa = math.cos(a), math.sin(a)
        loop = []
        for k in range(minor_segments):
            b = 2 * math.pi * k / minor_segments
            radial = minor * math.cos(b)
            x = (rx + radial) * ca
            y = (ry + radial) * sa
            z = minor * math.sin(b) * minor_scale_z
            loop.append(bm.verts.new((m(x), m(y), m(z))))
        loops.append(loop)
    for i in range(major_segments):
        a, b = loops[i], loops[(i + 1) % major_segments]
        for k in range(minor_segments):
            kk = (k + 1) % minor_segments
            bm.faces.new((a[k], b[k], b[kk], a[kk]))
    return _object_from_bmesh(name, bm, mat, loc, rot)


def cloth_panel(name, width_top, width_bottom, height, loc, mat, cols=8, rows=5, fold=0.05,
                curve=0.0, thickness=0.05, inner_material=None, rot=(0, 0, 0), flare_back=0.0):
    """Hanging cloth (cape): grid from the top edge down, folds grow towards the hem.

    curve bends the sides towards -Y (around the body); flare_back pushes the hem +Y.
    """
    bm = bmesh.new()
    grid = []
    for r in range(rows + 1):
        v = r / rows
        w = width_top + (width_bottom - width_top) * v
        z = -height * v
        row = []
        for c in range(cols + 1):
            u = c / cols * 2 - 1
            x = u * w / 2
            y = -curve * u * u + flare_back * v * v + fold * math.sin(u * math.pi * cols / 2.5) * (v ** 1.3)
            row.append(bm.verts.new((m(x), m(y), m(z))))
        grid.append(row)
    for r in range(rows):
        for c in range(cols):
            bm.faces.new((grid[r][c], grid[r + 1][c], grid[r + 1][c + 1], grid[r][c + 1]))
    obj = _object_from_bmesh(name, bm, mat, loc, rot)
    return add_solidify(obj, thickness, offset=0.0, inner_material=inner_material)


# --------------------------------------------------------------------------- R15 reference dummy
# APPROXIMATE default blocky R15 (studs, Blender axes, feet at z=0, facing -Y, character left = +X).
# To be checked against a Rig Builder block rig in Studio before final fitting.
R15_PARTS = {
    "Head": ((0.0, 0.0, 4.6), (1.2, 1.2, 1.2)),
    "UpperTorso": ((0.0, 0.0, 3.2), (2.0, 1.0, 1.6)),
    "LowerTorso": ((0.0, 0.0, 2.2), (2.0, 1.0, 0.4)),
    "LeftUpperArm": ((1.5, 0.0, 3.55), (1.0, 1.0, 0.9)),
    "LeftLowerArm": ((1.5, 0.0, 2.7), (1.0, 1.0, 0.8)),
    "LeftHand": ((1.5, 0.0, 2.15), (1.0, 1.0, 0.3)),
    "RightUpperArm": ((-1.5, 0.0, 3.55), (1.0, 1.0, 0.9)),
    "RightLowerArm": ((-1.5, 0.0, 2.7), (1.0, 1.0, 0.8)),
    "RightHand": ((-1.5, 0.0, 2.15), (1.0, 1.0, 0.3)),
    "LeftUpperLeg": ((0.5, 0.0, 1.525), (1.0, 1.0, 0.95)),
    "LeftLowerLeg": ((0.5, 0.0, 0.675), (1.0, 1.0, 0.75)),
    "LeftFoot": ((0.5, 0.0, 0.15), (1.0, 1.0, 0.3)),
    "RightUpperLeg": ((-0.5, 0.0, 1.525), (1.0, 1.0, 0.95)),
    "RightLowerLeg": ((-0.5, 0.0, 0.675), (1.0, 1.0, 0.75)),
    "RightFoot": ((-0.5, 0.0, 0.15), (1.0, 1.0, 0.3)),
}

# Standard R15 accessory attachments: (body part, world position in studs, Blender axes). APPROXIMATE.
R15_ATTACHMENTS = {
    "HairAttachment": ("Head", (0.0, 0.0, 5.2)),
    "HatAttachment": ("Head", (0.0, 0.0, 5.2)),
    "FaceFrontAttachment": ("Head", (0.0, -0.6, 4.6)),
    "FaceCenterAttachment": ("Head", (0.0, 0.0, 4.6)),
    "NeckAttachment": ("UpperTorso", (0.0, 0.0, 4.0)),
    "BodyFrontAttachment": ("UpperTorso", (0.0, -0.5, 3.2)),
    "BodyBackAttachment": ("UpperTorso", (0.0, 0.5, 3.2)),
    "LeftCollarAttachment": ("UpperTorso", (1.0, 0.0, 4.0)),
    "RightCollarAttachment": ("UpperTorso", (-1.0, 0.0, 4.0)),
    "LeftShoulderAttachment": ("LeftUpperArm", (1.5, 0.0, 4.0)),
    "RightShoulderAttachment": ("RightUpperArm", (-1.5, 0.0, 4.0)),
    "WaistFrontAttachment": ("LowerTorso", (0.0, -0.5, 2.0)),
    "WaistBackAttachment": ("LowerTorso", (0.0, 0.5, 2.0)),
    "WaistCenterAttachment": ("LowerTorso", (0.0, 0.0, 2.0)),
    "LeftGripAttachment": ("LeftHand", (1.5, 0.0, 2.0)),
    "RightGripAttachment": ("RightHand", (-1.5, 0.0, 2.0)),
    "LeftFootAttachment": ("LeftFoot", (0.5, 0.0, 0.0)),
    "RightFootAttachment": ("RightFoot", (-0.5, 0.0, 0.0)),
}


def blender_to_roblox(vec):
    """Blender axes (character faces -Y, left = +X) to Roblox axes (faces -Z, left = -X).

    ASSUMPTION to verify in Studio: the 3D Importer presents the -Y-facing Blender
    front as the Roblox front (-Z). If the import turns out rotated by 180 degrees,
    negate x and z.
    """
    return (-vec[0] + 0.0, vec[2] + 0.0, vec[1] + 0.0)  # + 0.0 avoids "-0.0" in JSON


def build_r15_dummy(parent_collection, name="REF | R15 Dummy (APPROXIMATE, not exported)"):
    """Reference dummy for fitting and renders. Never exported."""
    col = bpy.data.collections.new(name)
    parent_collection.children.link(col)
    col["eldoria_export"] = False
    objs = []
    for part, (loc, size) in R15_PARTS.items():
        skin = part == "Head" or part.endswith("Hand")
        bevel = 0.22 if part == "Head" else 0.05
        segs = 3 if part == "Head" else 1
        o = box(f"R15 | {part}", size, loc, "Dummy_Skin" if skin else "Dummy_Body", bevel=bevel,
                segments=segs)
        objs.append(o)
    # Render-only face (Roblox uses a face decal / dynamic head instead).
    for sx in (1, -1):
        objs.append(box(f"R15 | Eye.{'L' if sx > 0 else 'R'}", (0.11, 0.04, 0.2), (0.24 * sx, -0.6, 4.62),
                        "Dummy_Eye", bevel=0.02))
    objs.append(box("R15 | Mouth", (0.3, 0.04, 0.045), (0.04, -0.6, 4.3), "Dummy_Eye", bevel=0.01,
                    rot=(0, -6, 0)))
    for o in objs:
        _apply_modifiers(o)
        _scratch_collection().objects.unlink(o)
        col.objects.link(o)
        o["eldoria_export"] = False
        if o in _PARTS:
            _PARTS.remove(o)
    for att, (part, pos) in R15_ATTACHMENTS.items():
        e = bpy.data.objects.new(f"ATT | {att}", None)
        e.empty_display_type = "SPHERE"
        e.empty_display_size = 0.03
        e.location = mv(pos)
        e["eldoria_body_part"] = part
        e["eldoria_export"] = False
        col.objects.link(e)
    return col


# --------------------------------------------------------------------------- assembly
def _apply_modifiers(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev, depsgraph=dg)
    old = obj.data
    obj.modifiers.clear()
    obj.data = me
    if old.users == 0:
        bpy.data.meshes.remove(old)
    me.transform(obj.matrix_basis)
    obj.matrix_basis = Matrix.Identity(4)
    return obj


def assemble_accessory(collection, name, attachment, parts=None, meta=None):
    """Join parts into one mesh; origin at the R15 attachment; parent under ROOT empty.

    Creates collection 'ACC | <name>' with 'ROOT | <name>' (empty at the attachment
    position) and mesh '<name>' with identity local transform.
    """
    parts = list(_PARTS) if parts is None else parts
    if not parts:
        raise ValueError(f"{name}: no parts")
    _, pos = R15_ATTACHMENTS[attachment]
    origin = mv(pos)
    verts, faces, mat_idx, mats = [], [], [], []
    for p in parts:
        _apply_modifiers(p)
        me = p.data
        base = len(verts)
        verts.extend([v.co - origin for v in me.vertices])
        slot_map = []
        for s in me.materials:
            if s.name not in [x.name for x in mats]:
                mats.append(s)
            slot_map.append([x.name for x in mats].index(s.name))
        for poly in me.polygons:
            faces.append([base + i for i in poly.vertices])
            mat_idx.append(slot_map[poly.material_index] if slot_map else 0)
    for p in parts:
        me = p.data
        bpy.data.objects.remove(p)
        if me.users == 0:
            bpy.data.meshes.remove(me)
        if p in _PARTS:
            _PARTS.remove(p)
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    for mat in mats:
        me.materials.append(mat)
    for poly, idx in zip(me.polygons, mat_idx):
        poly.material_index = idx
    bm = bmesh.new()
    bm.from_mesh(me)
    # No cross-part vertex merge: touching parts must stay separate closed islands.
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], ngon_method="BEAUTY")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.validate()
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(35))
    palette_uvs(me)

    acc = bpy.data.collections.new(f"ACC | {name}")
    collection.children.link(acc)
    root = bpy.data.objects.new(f"ROOT | {name}", None)
    root.empty_display_type = "ARROWS"
    root.empty_display_size = 0.08
    root.location = origin
    acc.objects.link(root)
    obj = bpy.data.objects.new(name, me)
    acc.objects.link(obj)
    obj.parent = root
    obj.matrix_parent_inverse = Matrix.Identity(4)
    root["eldoria_attachment"] = attachment
    root["eldoria_body_part"] = R15_ATTACHMENTS[attachment][0]
    for k, v in (meta or {}).items():
        root[f"eldoria_{k}"] = v
    return root, obj


def palette_uvs(me, cells=8):
    """Map every face of material slot k into palette cell k (flat colour atlas prep)."""
    uv = me.uv_layers.new(name="PaletteUV") if not me.uv_layers else me.uv_layers[0]
    for poly in me.polygons:
        k = poly.material_index
        u = (k % cells + 0.5) / cells
        v = 1.0 - (k // cells + 0.5) / cells
        for li in poly.loop_indices:
            uv.data[li].uv = (u, v)


# --------------------------------------------------------------------------- QA
def triangle_count(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    ev.to_mesh_clear()
    return tris


def qa_mesh(obj, max_tris=None, max_materials=6):
    """Static mesh checks. Does not judge art quality, rigging or Studio behaviour."""
    me = obj.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.edges.ensure_lookup_table()
    non_manifold = sum(1 for e in bm.edges if not e.is_manifold)
    ngons = sum(1 for f in bm.faces if len(f.verts) > 4)
    degenerate = sum(1 for f in bm.faces if f.calc_area() < 1e-10)
    # Flipped normals: every closed island must have positive signed volume.
    flipped = 0
    seen = set()
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, island = [f], []
        seen.add(f.index)
        while stack:
            cur = stack.pop()
            island.append(cur)
            for e in cur.edges:
                for nf in e.link_faces:
                    if nf.index not in seen:
                        seen.add(nf.index)
                        stack.append(nf)
        vol = 0.0
        for face in island:
            vs = [v.co for v in face.verts]
            for i in range(1, len(vs) - 1):
                vol += vs[0].dot(vs[i].cross(vs[i + 1])) / 6.0
        if vol < 0:
            flipped += 1
    bm.free()
    tris = triangle_count(obj)
    loc, rot, scale = obj.matrix_basis.decompose()
    transforms_applied = (loc.length < 1e-6 and abs(rot.angle) < 1e-6 and
                          all(abs(s - 1) < 1e-6 for s in scale) and not obj.modifiers)
    mats = len([s for s in me.materials if s])
    report = {
        "triangles": tris, "ngons": ngons, "non_manifold_edges": non_manifold,
        "flipped_islands": flipped, "degenerate_faces": degenerate,
        "transforms_applied": transforms_applied, "materials": mats,
        "material_names": [s.name for s in me.materials if s],
    }
    errors = []
    if max_tris is not None and tris > max_tris:
        errors.append(f"triangles {tris} > {max_tris}")
    if ngons:
        errors.append(f"{ngons} ngons")
    if non_manifold:
        errors.append(f"{non_manifold} non-manifold edges")
    if flipped:
        errors.append(f"{flipped} islands with inward normals")
    if degenerate:
        errors.append(f"{degenerate} degenerate faces")
    if not transforms_applied:
        errors.append("local transform not identity")
    if mats > max_materials:
        errors.append(f"{mats} materials > {max_materials}")
    report["errors"] = errors
    return report


def qa_paths():
    """Fail on absolute external paths stored in the file."""
    bad = []
    for img in bpy.data.images:
        if img.filepath and not img.filepath.startswith("//"):
            bad.append(img.filepath)
    for lib in bpy.data.libraries:
        if not lib.filepath.startswith("//"):
            bad.append(lib.filepath)
    rp = bpy.context.scene.render.filepath
    if rp and not rp.startswith("//"):
        bad.append(rp)
    return bad


def write_json(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def bounds(obj):
    pts = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    lo = Vector(tuple(min(p[i] for p in pts) for i in range(3)))
    hi = Vector(tuple(max(p[i] for p in pts) for i in range(3)))
    return lo, hi


def local_bounds(obj):
    vs = [v.co for v in obj.data.vertices]
    lo = Vector(tuple(min(v[i] for v in vs) for i in range(3)))
    hi = Vector(tuple(max(v[i] for v in vs) for i in range(3)))
    return lo, hi


# --------------------------------------------------------------------------- rendering
def setup_render(threads=2, resolution=640, samples=24):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.threads_mode = "FIXED"
    scene.render.threads = threads
    scene.render.resolution_x = resolution
    scene.render.resolution_y = resolution
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.get("Preview world") or bpy.data.worlds.new("Preview world")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.09, 0.1, 0.12, 1)
    bg.inputs[1].default_value = 1.0
    return scene


def _light(name, kind, energy, loc, target, size=1.0):
    data = bpy.data.lights.get(name) or bpy.data.lights.new(name, kind)
    data.energy = energy
    if kind == "AREA":
        data.size = size
    if kind == "SUN":
        data.angle = math.radians(8)
    obj = bpy.data.objects.get(name) or bpy.data.objects.new(name, data)
    if obj.name not in bpy.context.scene.collection.objects:
        bpy.context.scene.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    return obj


def render_views(out_dir, prefix, lo, hi, views=("front", "side", "back", "three-quarter"),
                 resolution=(640, 640), threads=2, samples=24, margin=1.12):
    """Orthographic QA renders around the bounds lo..hi (metres). Returns written files."""
    scene = setup_render(threads=threads, resolution=resolution[0], samples=samples)
    scene.render.resolution_x, scene.render.resolution_y = resolution
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    center = (lo + hi) / 2
    size = hi - lo
    _light("Key", "SUN", 3.2, center + Vector((-2.0, -3.0, 4.0)), center)
    _light("Fill", "AREA", 120.0, center + Vector((3.0, -2.5, 1.0)), center, size=2.0)
    _light("Rim", "AREA", 160.0, center + Vector((1.5, 3.5, 2.5)), center, size=2.0)
    cam = bpy.data.objects.get("QA camera")
    if cam is None:
        cam = bpy.data.objects.new("QA camera", bpy.data.cameras.new("QA camera"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.type = "ORTHO"
    dirs = {"front": (0, -1, 0.08), "side": (1, 0, 0.08), "back": (0, 1, 0.08),
            "three-quarter": (0.8, -1, 0.35), "left-three-quarter": (-0.8, -1, 0.35)}
    aspect = resolution[0] / resolution[1]
    written = []
    for view in views:
        d = Vector(dirs[view]).normalized()
        if view in ("front", "back"):
            horiz = size.x
        elif view == "side":
            horiz = size.y
        else:
            horiz = max(size.x, size.y) * 1.05
        # ortho_scale spans the larger image dimension
        if aspect >= 1:
            cam.data.ortho_scale = max(horiz, size.z * aspect) * margin
        else:
            cam.data.ortho_scale = max(size.z, horiz / aspect) * margin
        cam.location = center + d * (size.length * 3 + 2)
        cam.data.clip_end = size.length * 10 + 10
        cam.rotation_euler = (center - cam.location).to_track_quat("-Z", "Y").to_euler()
        path = out_dir / f"{prefix}{view}.png"
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        written.append(path)
    scene.render.filepath = "//"  # never keep an absolute output path
    return written


# --------------------------------------------------------------------------- export
def _layer_collection(layer, name):
    if layer.collection.name == name:
        return layer
    for child in layer.children:
        found = _layer_collection(child, name)
        if found:
            return found
    return None


def export_fbx(root, out_dir):
    """Export one accessory (mesh children of ROOT) as FBX with the mesh at the origin.

    ROOT is moved to the world origin during export and restored; the file is not saved.
    """
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    for coll in root.users_collection:
        lc = _layer_collection(bpy.context.view_layer.layer_collection, coll.name)
        if lc:
            lc.exclude = False
            lc.hide_viewport = False
    meshes = [c for c in root.children if c.type == "MESH"]
    previous = root.location.copy()
    name = root.name.split(" | ", 1)[-1]
    dest = out_dir / f"{name}.fbx"
    try:
        root.location = (0, 0, 0)
        bpy.context.view_layer.update()
        bpy.ops.object.select_all(action="DESELECT")
        for o in meshes:
            o.hide_set(False)
            o.select_set(True)
        bpy.context.view_layer.objects.active = meshes[0]
        result = bpy.ops.export_scene.fbx(
            filepath=str(dest), use_selection=True, apply_unit_scale=True, global_scale=1.0,
            axis_forward="-Z", axis_up="Y", add_leaf_bones=False, object_types={"MESH"},
            path_mode="STRIP", embed_textures=False, use_mesh_modifiers=True)
        if "FINISHED" not in result or not dest.exists():
            raise RuntimeError(f"FBX export failed: {name}")
    finally:
        root.location = previous
        bpy.context.view_layer.update()
    return dest
