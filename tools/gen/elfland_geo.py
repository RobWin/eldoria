"""Primitives for the elf realm landscape kit (env-elfland-*): flat-colour faces, blocks, sweeps, writers.

Adapted from tools/gen/toy_nature.py of origin/claude/toy-nature-kit (commit ba51198c, "toy nature kit"), credit to that
branch. NOTE: replace with toy_common once that kit is merged; until then this file is the only copy in main.

Technique: no texture. Every face gets one flat sRGB colour per corner (palette x baked light from the face normal x
tint x AO) stored as the vertex colour attribute `Col`; one white material per mesh object wires it into Base Color.
An asset can have up to three mesh objects: `<id>` (body), `<id>_Neon` (glowing parts, material name ends with _Neon)
and `<id>_Water` (water surfaces, material name ends with _Water). Units are studs (1 Blender unit = 1 stud), z up,
front = -Y. Importing this module has no side effect (no bpy.ops call, no file write).
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
LIGHT = Vector((-0.45, -0.55, 0.70)).normalized()
Z = Vector((0, 0, 1))
MAT_BODY = "Elf | flat colour"
MAT_NEON = "Elf | glow_Neon"
MAT_WATER = "Elf | water_Water"
LICENSE = "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed"


# ------------------------------------------------------------------ colour
def hx(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def lit(n):
    """Baked light factor of a face normal: bright tops, mid sun side, dark shade side and underside."""
    if n.z < -0.5:
        return 0.64
    f = 0.60 + 0.50 * max(n.dot(LIGHT), 0.0)
    if n.z > 0.7:
        f *= 1.06
    return f


def clamp(c):
    return tuple(max(0.0, min(1.0, v)) for v in c)


def pick(col, n):
    """col: hex string, rgb tuple, or (side, top, bottom) triple of hex strings chosen by the face normal."""
    if isinstance(col, str):
        return hx(col)
    if isinstance(col[0], str):
        return hx(col[1] if n.z > 0.5 else col[2] if n.z < -0.5 else col[0])
    if isinstance(col[0], (tuple, list)) and col[0] and isinstance(col[0][0], str):     # (side palette, top palette, bottom palette)
        pal = col[1] if n.z > 0.5 else col[2] if n.z < -0.5 else col[0]
        return hx(pal[1] if n.z > 0.5 else pal[2] if n.z < -0.5 else pal[0])
    return col


def ao_ground(strength=0.3, scale=2.2):
    return lambda p: 1.0 - strength * math.exp(-max(p.z, 0) / scale)


def ao_band(z0, z1, lo=0.74):
    """Darker towards z0 (under-side of leaf masses), 1.0 at z1."""
    return lambda p: lo + (1 - lo) * max(0.0, min(1.0, (p.z - z0) / max(z1 - z0, 1e-6)))


class Part:
    """Faces with one sRGB colour per corner. `xf` (a Matrix) is applied to every point given to poly()."""

    def __init__(self):
        self.faces = []
        self.xf = None

    def at(self, matrix):
        return _At(self, matrix)

    def poly(self, pts, col, hint, ao=None, tint=1.0):
        pts = [Vector(p) for p in pts]
        hint = Vector(hint)
        if self.xf is not None:
            pts = [self.xf @ p for p in pts]
            hint = self.xf @ hint
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if n.length < 1e-9:
            return
        c = sum(pts, Vector()) / len(pts)
        if n.dot(c - hint) < 0:
            pts.reverse()
            n = -n
        n.normalize()
        base = pick(col, n)
        k = lit(n) * tint
        cols = []
        for p in pts:
            a = ao(p) if ao else 1.0
            cols.append(clamp((base[0] * k * a, base[1] * k * a, base[2] * k * a)) + (1.0,))
        self.faces.append((pts, cols))

    def solid(self, bot, top, cols, hint=None, ao=None, tint=1.0, apex=False, caps=True):
        """Prism/frustum between two equal-length point rings (apex=True: `top` is one point). cols = (side, top, bottom)."""
        n = len(bot)
        allp = list(bot) + ([top] if apex else list(top))
        h = hint if hint is not None else sum((Vector(p) for p in allp), Vector()) / len(allp)
        for i in range(n):
            j = (i + 1) % n
            if apex:
                self.poly([bot[i], bot[j], top], cols, h, ao, tint)
            else:
                self.poly([bot[i], bot[j], top[j], top[i]], cols, h, ao, tint)
        if caps:
            if not apex:
                self.poly(top, cols, h, ao, tint)
            self.poly(bot, cols, h, ao, tint)

    def tris(self):
        return sum(len(p) - 2 for p, _ in self.faces)

    def bounds(self):
        pts = [q for p, _ in self.faces for q in p]
        if not pts:
            return None
        lo = Vector(tuple(min(q[i] for q in pts) for i in range(3)))
        hi = Vector(tuple(max(q[i] for q in pts) for i in range(3)))
        return lo, hi


class _At:
    def __init__(self, part, m):
        self.part, self.m = part, m

    def __enter__(self):
        self.old = self.part.xf
        self.part.xf = self.m if self.old is None else self.old @ self.m
        return self.part

    def __exit__(self, *a):
        self.part.xf = self.old


# ------------------------------------------------------------------ point helpers
def ring(cx, cy, z, rx, ry, n, yaw=0.0, jit=0.0, rng=None, start=0.0):
    out = []
    for i in range(n):
        a = start + 2 * math.pi * i / n
        x, y = math.cos(a) * rx, math.sin(a) * ry
        c, s = math.cos(yaw), math.sin(yaw)
        px, py, pz = cx + x * c - y * s, cy + x * s + y * c, z
        if jit and rng:
            px += rng.uniform(-jit, jit)
            py += rng.uniform(-jit, jit)
            pz += rng.uniform(-jit, jit) * 0.5
        out.append(Vector((px, py, pz)))
    return out


def rect(cx, cy, z, hx_, hy_, yaw=0.0, jit=0.0, rng=None):
    out = []
    c, s = math.cos(yaw), math.sin(yaw)
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, y = sx * hx_, sy * hy_
        p = Vector((cx + x * c - y * s, cy + x * s + y * c, z))
        if jit and rng:
            p += Vector((rng.uniform(-jit, jit), rng.uniform(-jit, jit), rng.uniform(-jit, jit) * 0.5))
        out.append(p)
    return out


def block(part, cx, cy, z0, w, d, h, cols, rng, taper=0.9, yaw_deg=6.0, jit=0.1, tint=None, ao=None, shear=(0, 0)):
    """Chunky cuboid: slightly tapered towards the top, yawed and jittered so it reads hand-faceted."""
    yaw = math.radians(rng.uniform(-yaw_deg, yaw_deg))
    t = tint if tint is not None else rng.uniform(0.9, 1.1)
    bot = rect(cx, cy, z0, w / 2, d / 2, yaw, jit, rng)
    top = rect(cx + shear[0], cy + shear[1], z0 + h, w / 2 * taper, d / 2 * taper, yaw, jit, rng)
    part.solid(bot, top, cols, ao=ao, tint=t)


def box(part, x0, y0, z0, x1, y1, z1, cols, tint=1.0, ao=None, taper=1.0):
    """Axis-aligned box from corner to corner; taper scales the top rectangle about its centre."""
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hxx, hyy = (x1 - x0) / 2, (y1 - y0) / 2
    bot = rect(cx, cy, z0, hxx, hyy)
    top = rect(cx, cy, z1, hxx * taper, hyy * taper)
    part.solid(bot, top, cols, ao=ao, tint=tint)


def obox(part, centre, half, rot, cols, tint=1.0, taper=1.0, ao=None):
    """Oriented box: local half sizes (x, y, z), rotation matrix; taper scales the +z end."""
    pts = {}
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                k = taper if sz > 0 else 1.0
                pts[(sx, sy, sz)] = Vector(centre) + rot @ Vector((sx * half[0] * k, sy * half[1] * k, sz * half[2]))
    bot = [pts[(-1, -1, -1)], pts[(1, -1, -1)], pts[(1, 1, -1)], pts[(-1, 1, -1)]]
    top = [pts[(-1, -1, 1)], pts[(1, -1, 1)], pts[(1, 1, 1)], pts[(-1, 1, 1)]]
    part.solid(bot, top, cols, ao=ao, tint=tint)


def column(part, cx, cy, z0, z1, r0, r1, n, cols, yaw=0.0, tint=1.0, ao=None, caps=True):
    part.solid(ring(cx, cy, z0, r0, r0, n, yaw), ring(cx, cy, z1, r1, r1, n, yaw), cols, tint=tint, ao=ao, caps=caps)


def pyramid(part, cx, cy, z0, r, apex_z, n, cols, yaw=0.0, tint=1.0):
    part.solid(ring(cx, cy, z0, r, r, n, yaw), Vector((cx, cy, apex_z)), cols, apex=True, tint=tint)


def prism(part, poly2d, z0, z1, cols, tint=1.0, ao=None):
    """Convex 2D polygon [(x, y)...] extruded between z0 and z1."""
    part.solid([Vector((x, y, z0)) for x, y in poly2d], [Vector((x, y, z1)) for x, y in poly2d], cols, tint=tint, ao=ao)


def _frames(pts, up=Z):
    ts = []
    for i in range(len(pts)):
        a, b = Vector(pts[max(i - 1, 0)]), Vector(pts[min(i + 1, len(pts) - 1)])
        ts.append((b - a).normalized())
    ref = up if abs(ts[0].dot(up)) < 0.95 else Vector((1, 0, 0))
    n = (ref - ts[0] * ref.dot(ts[0])).normalized()
    out = []
    for t in ts:
        n = n - t * n.dot(t)
        n = n.normalized() if n.length > 1e-6 else Vector((1, 0, 0))
        out.append((t, n, t.cross(n)))
    return out


def sweep(part, pts, radii, cols, sides=4, rot=None, flat=(1.0, 1.0), tint=1.0, ao=None, tints=None, caps=(True, True), up=Z):
    """Tube along a polyline with a radius per point. sides=4 makes a square with half width = radius; otherwise a
    regular polygon (rot=pi/sides puts a flat face up). tints: optional per-segment tint list."""
    pts = [Vector(p) for p in pts]
    rings = []
    for p, (t, n, b), r in zip(pts, _frames(pts, up), radii):
        pr = []
        for k in range(sides):
            if sides == 4:
                a = math.pi / 4 + k * math.pi / 2 if rot is None else rot + k * math.pi / 2
                rr = r * math.sqrt(2)
            else:
                a = (math.pi / sides if rot is None else rot) + 2 * math.pi * k / sides
                rr = r
            pr.append(p + n * math.cos(a) * rr * flat[0] + b * math.sin(a) * rr * flat[1])
        rings.append(pr)
    for i in range(len(rings) - 1):
        h = (pts[i] + pts[i + 1]) / 2
        tt = tint * (tints[i] if tints else 1.0)
        for k in range(sides):
            j = (k + 1) % sides
            part.poly([rings[i][k], rings[i][j], rings[i + 1][j], rings[i + 1][k]], cols, h, ao, tt)
    if caps[0]:
        part.poly(rings[0], cols, pts[1] if len(pts) > 1 else pts[0], ao, tint)
        # the hint must lie inside the solid: use the point just along the tube
    if caps[1]:
        part.poly(rings[-1], cols, pts[-2] if len(pts) > 1 else pts[-1], ao, tint)
    return rings


def beam(part, p0, p1, hw, cols, tint=1.0, ao=None, taper=1.0, up=Z):
    """Square beam between two points (half width hw at p0, hw*taper at p1)."""
    return sweep(part, [p0, p1], [hw, hw * taper], cols, sides=4, tint=tint, ao=ao, up=up)


def bezier(p0, p1, p2, p3, n):
    out = []
    for i in range(n + 1):
        t = i / n
        a, b, c, d = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3
        out.append(Vector(p0) * a + Vector(p1) * b + Vector(p2) * c + Vector(p3) * d)
    return out


def hull_part(part, pts, cols, rng, ao=None, noise=0.04):
    bm = bmesh.new()
    for q in pts:
        bm.verts.new(q)
    bmesh.ops.convex_hull(bm, input=bm.verts, use_existing_faces=False)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(4), verts=bm.verts, edges=bm.edges)
    bm.normal_update()
    cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    faces = sorted(bm.faces, key=lambda f: (round(f.calc_center_median().z, 3), round(f.calc_center_median().x, 3), round(f.calc_center_median().y, 3)))
    for f in faces:
        part.poly([v.co.copy() for v in f.verts], cols, cen, ao=ao, tint=rng.uniform(1 - noise * 2, 1 + noise * 2))
    bm.free()


# ------------------------------------------------------------------ one asset: parts, sockets, lights, walk paths
class Build:
    """What a builder returns: three parts plus the data that goes into the spec (all derived from the same constants)."""

    def __init__(self):
        self.body, self.neon, self.water = Part(), Part(), Part()
        self.sockets, self.lights, self.walk, self.proxies, self.extra = [], [], [], [], {}

    def socket(self, name, typ, pos, yaw=0.0, axis="h", **kw):
        d = {"name": name, "type": typ, "position": [round(float(v), 3) for v in pos], "yawDeg": round(float(yaw), 3), "axis": axis}
        d.update(kw)
        self.sockets.append(d)

    def light(self, name, pos, color, rng_studs, brightness=1.0):
        self.lights.append({"name": name, "position": [round(float(v), 3) for v in pos], "color": [round(float(c), 3) for c in color],
                            "rangeStuds": rng_studs, "brightness": brightness})

    def walkpath(self, name, kind, pts, width, **kw):
        d = {"name": name, "kind": kind, "points": [[round(float(p[0]), 3), round(float(p[1]), 3)] for p in pts], "widthStuds": width}
        d.update(kw)
        self.walk.append(d)

    def proxy(self, kind, name, size, centre, yaw=0.0, walkable=False, rotX=0.0):
        self.proxies.append({"name": f"COL {name}", "module": "proxy", "fidelity": kind, "sizeStuds": [round(v, 3) for v in size],
                             "centerStuds": [round(v, 3) for v in centre], "yawDeg": round(yaw, 3), "rotXDeg": round(rotX, 3), "walkable": walkable})


# ------------------------------------------------------------------ blender output
def _material(name, kind):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.9 if kind == "body" else 0.5 if kind == "water" else 0.6
    bsdf.inputs["Metallic"].default_value = 0.0
    if kind == "neon":
        nt.links.new(vc.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 1.0
    return m


def _mesh_object(name, part, matname, kind):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    for pts, _ in part.faces:
        bm.faces.new([bm.verts.new(q) for q in pts])
    bm.to_mesh(me)
    bm.free()
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    flat = []
    for poly, (_, cols) in zip(me.polygons, part.faces):
        assert poly.loop_total == len(cols)
        for c in cols:
            flat.extend(c)
    attr.data.foreach_set("color", flat)
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = me.color_attributes.find("Col")
    me.materials.append(_material(matname, kind))
    me.shade_flat()
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def emit(aid, build):
    """Fresh scene with the mesh objects of one asset; returns {suffix: object}."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objs = {}
    for suffix, part, mat, kind in (("", build.body, MAT_BODY, "body"), ("_Neon", build.neon, MAT_NEON, "neon"), ("_Water", build.water, MAT_WATER, "water")):
        if part.faces:
            objs[suffix] = _mesh_object(aid + suffix, part, mat, kind)
    return objs


# ------------------------------------------------------------------ spec and sidecar
def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def spec_for(aid, cfg, build, measured):
    """measured: {suffix: (tris, lo, hi)}"""
    lo = [min(m[1][i] for m in measured.values()) for i in range(3)]
    hi = [max(m[2][i] for m in measured.values()) for i in range(3)]
    dims = [round(hi[i] - lo[i], 3) for i in range(3)]
    mods = []
    for suffix, (tris, mlo, mhi) in measured.items():
        ext = [round(mhi[i] - mlo[i], 3) for i in range(3)]
        mod = {"name": "body" if not suffix else suffix[1:].lower(), "object": aid + suffix, "triangles": tris,
               "materials": [{"": MAT_BODY, "_Neon": MAT_NEON, "_Water": MAT_WATER}[suffix]], "extentStuds": ext,
               "boundsStuds": {"min": [round(v, 3) for v in mlo], "max": [round(v, 3) for v in mhi]}}
        mods.append(mod)
    tile = cfg["cat"] == "terrain"
    cap = cfg["tris"]
    return {
        "id": aid,
        "category": "environment",
        "subcategory": {"vegetation": "vegetation", "terrain": "ground", "structure": "structure", "prop": "prop", "rock": "rock"}[cfg["cat"]],
        "realm": "elf",
        "description": cfg["summary"],
        "maxTriangles": cap,
        "maxTrianglesPerMesh": min(cap, 500 if tile else 4000),
        "budgetBasis": "per-asset cap set by the owner brief before measuring (<= 4000 per mesh, tiles <= 500); chunky toy look, flat vertex colours, no texture",
        "dimensions": dims,
        "units": "studs (1 Blender unit = 1 stud; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud.",
        "scale": {"authoredIn": "studs", "scaledByOnSave": 1.0},
        "pivot": cfg["pivot"],
        "front": cfg.get("front", "-Y in Blender (+Z in glTF)") + "; static geometry, anchored" + ("; tile on the 8-stud grid, edges seamless, rotate in 90 degree steps" if tile else ""),
        "streaming": "every mesh object extent <= 64 studs per axis (checked at generation)",
        "modules": mods,
        "sockets": build.sockets,
        "lights": build.lights,
        "walkPaths": build.walk,
        **({"stair": build.extra["stair"]} if "stair" in build.extra else {}),
        **({"water": build.extra["water"]} if "water" in build.extra else {}),
        "collision": {
            "export": None,
            "proxies": build.proxies,
            "note": cfg.get("collisionNote") or ("collision proxies are spec only (Box/Wedge parts to build in Studio, no mesh exported); everything not listed is CanCollide false" if build.proxies
                                               else "no collision: CanCollide false"),
        },
        "materials": sorted({m for mod in mods for m in mod["materials"]}),
        "textures": {
            "convention": "none: one white material per mesh, colour as the vertex attribute Col (sRGB, written as COLOR_0); _Neon material gets the same colour as emission, _Water is meant to be set to a transparent material in Studio",
            "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x block tint x AO",
            "alpha": "none",
            "provenance": f"procedural: tools/gen/elfland_kit.py from fixed seeds; the private design pictures were looked at only, nothing traced, copied or embedded",
            "license": LICENSE,
            "studioStatus": cfg.get("studioStatus", "not uploaded; vertex-colour use in Studio unverified"),
        },
        "snapRules": cfg.get("snap", "see docs/ELFLAND-KIT.md: sockets are matched by type pairs and position"),
        "source": f"assets/source/{aid}.blend",
        "generator": "tools/gen/elfland_kit.py",
        "provenance": "procedural (generated from code; no third-party meshes or textures)",
        "license": LICENSE,
        "reuseDecision": "own generator on bmesh with the flat-vertex-colour technique of toy_nature.py (elfland_geo.py, replace with toy_common once merged); no external asset or dependency",
        "approval": cfg.get("approval", "preview candidate - not imported, not uploaded, not checked in Roblox Studio"),
        "notes": cfg.get("specNotes", "Preview set for the owner's design review; compare with the design sheet before any upload."),
    }


def sidecar_for(aid, cfg):
    placement = {"ground": cfg["ground"], "maxSlopeDeg": cfg.get("slope", 20), "clearanceStuds": cfg.get("spacing", 8), "goesWith": cfg.get("with_", [])}
    if cfg.get("density"):
        placement["density"] = {"per100x100": cfg["density"]}
    return {
        "id": aid, "summary": cfg["summary"], "category": cfg["cat"], "realms": ["elf"], "tags": cfg["tags"], "ids": [],
        "placement": placement,
        "notes": "Own work (procedural, tools/gen/elfland_kit.py; look, sockets and limits in the spec). Renders (front, side, rear, three-quarter, coloured with the vertex colours) reviewed by the implementing agent on " + cfg.get("reviewDate", "2026-12-28") + "; owner review pending. Not uploaded, not imported, not verified in Studio." + (" " + cfg["sidecarNote"] if cfg.get("sidecarNote") else ""),
    }
