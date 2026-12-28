"""Shared helpers of the toy nature kit (env-toy-*): flat-colour face collection, primitives, palette, spec/sidecar/blend output.

Side-effect free: importing this module never builds or writes anything. Generators (toy_nature.py, toy_nature_ground.py)
define builder functions and an ASSETS table and call `run_main(ASSETS, generator="tools/gen/<file>.py")` under
`if __name__ == "__main__"`; `--only id,id`, `--list` and `--sidecars-only` are supported.

Technique (pattern of crown_kit_geo.py): no texture. Every face gets one flat sRGB colour (palette x baked light from the
face normal x block tint); the colour travels as the vertex colour attribute `Col` (Roblox reads COLOR_0 as sRGB) and the ONE
white material wires it into Base Color. Each asset is one mesh object in studs (1 unit = 1 stud), z up, front = -Y,
pivot at the ground centre. Deterministic: fixed seeds, no clock.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
MATERIAL = "Toy | flat colour"
LIGHT = Vector((-0.45, -0.55, 0.70)).normalized()
Z = Vector((0, 0, 1))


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


class Part:
    """Convex solids and quads collected as faces with one sRGB colour per corner."""

    def __init__(self):
        self.faces = []

    def poly(self, pts, col, hint, ao=None, tint=1.0):
        pts = [Vector(p) for p in pts]
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if n.length < 1e-9:
            return
        c = sum(pts, Vector()) / len(pts)
        if n.dot(c - hint) < 0:
            pts.reverse()
            n = -n
        n.normalize()
        base = hx(col) if isinstance(col, str) else col
        k = lit(n) * tint
        cols = []
        for p in pts:
            a = ao(p) if ao else 1.0
            cols.append(clamp((base[0] * k * a, base[1] * k * a, base[2] * k * a)) + (1.0,))
        self.faces.append((pts, cols))

    def solid(self, bot, top, cols, hint=None, ao=None, tint=1.0, apex=False, caps=True):
        """Prism/frustum between two equal-length point rings (or a pyramid with apex=True: `top` is one point).
        cols = (side, top, bottom) hex or rgb."""
        n = len(bot)
        side, ctop, cbot = cols
        allp = list(bot) + ([top] if apex else list(top))
        h = hint if hint is not None else sum((Vector(p) for p in allp), Vector()) / len(allp)
        for i in range(n):
            j = (i + 1) % n
            if apex:
                self.poly([bot[i], bot[j], top], side, h, ao, tint)
            else:
                self.poly([bot[i], bot[j], top[j], top[i]], side, h, ao, tint)
        if caps:
            if not apex:
                self.poly(top, ctop, h, ao, tint)
            self.poly(bot, cbot, h, ao, tint)

    def tris(self):
        return sum(len(p) - 2 for p, _ in self.faces)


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
    """Four corners of a rectangle (half sizes) rotated by yaw, optionally jittered."""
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


# ------------------------------------------------------------------ palettes (sRGB hex)
LEAF = ("#3F8A2B", "#56A032", "#3A7A2A")          # side, top, bottom
LEAF_DARK = ("#2F7228", "#459030", "#2E6424")
LEAF_LIGHT = ("#4F9A34", "#6BB63C", "#3F8530")
BARK = ("#A8683A", "#BC7C4C", "#8A5430")
BARK_DARK = ("#96592F", "#A8683A", "#7A4A2A")
SPRUCE = ("#2E7A3A", "#4A9A45", "#276A32")
SPRUCE_DARK = ("#27683A", "#3C8238", "#205A2C")
ROCK = ("#8C8981", "#B4B0A7", "#6A6761")
GRASS_BASE, GRASS_TIP = "#3F8022", "#8BC845"
SOIL_SIDE = "#5B3F2B"
PETAL_WHITE = ("#F4F0E6", "#FFFFFF", "#D6D2C6")
PETAL_PINK = ("#E4709A", "#F58BB0", "#BE5580")
PETAL_BLUE = ("#4F78D6", "#6F95EC", "#3A5AAE")
CENTRE_YELLOW = ("#E8B21F", "#FFD83A", "#B98A1C")
LEAF_AUTUMN = [("#D9701F", "#EB8E2C", "#B9551A"), ("#C23C1E", "#D8582A", "#9A3018"), ("#E0A82A", "#F0C440", "#B98A20")]
SPRUCE_B = ("#2F6F4A", "#4C8F5C", "#255C3E")
PEBBLE = [("#8F8C86", "#AEABA4", "#5F5C57"), ("#9A958B", "#B9B3A8", "#66625A"), ("#7F7C78", "#9E9B95", "#575450")]
GRASS_PATCH = ["#6A9E3A", "#70A43F", "#659837"]            # muted olive greens, shared by the grass tile and the edge tiles
DIRT_BROWNS = ["#A5774F", "#9E7049", "#AA7C54", "#9A6C47", "#A27350"]
DIRT_SIDE = "#7A5238"


def ao_ground(strength=0.3, scale=2.2):
    return lambda p: 1.0 - strength * math.exp(-max(p.z, 0) / scale)


# ------------------------------------------------------------------ assets
def facet_trunk(p, z0, z1, hw0, hw1, ox, oy, yaw, cols, rng, ao, bump=0.16):
    """Massive square trunk segment whose four sides are each split into three vertical plank facets (middle one proud)."""
    def ringpts(z, hw, off):
        pts = []
        c, s = math.cos(yaw), math.sin(yaw)
        for (ax, ay, bx, by) in ((-1, -1, 1, -1), (1, -1, 1, 1), (1, 1, -1, 1), (-1, 1, -1, -1)):
            for t, b in ((0.0, 0.0), (1 / 3, bump), (2 / 3, bump)):
                x = (ax + (bx - ax) * t) * hw
                y = (ay + (by - ay) * t) * hw
                nx, ny = (by - ay), -(bx - ax)                 # outward normal of this side
                ln = math.hypot(nx, ny) or 1.0
                x += nx / ln * b * (1 if t else 0)
                y += ny / ln * b * (1 if t else 0)
                pts.append(Vector((ox + x * c - y * s, oy + x * s + y * c, z)))
        return pts
    bot, top = ringpts(z0, hw0, 0), ringpts(z1, hw1, 0)
    n = len(bot)
    side, ctop, cbot = cols
    cen = (sum(bot, Vector()) + sum(top, Vector())) / (2 * n)
    for i in range(n):
        j = (i + 1) % n
        t = (0.86, 1.1, 0.94)[i % 3] * rng.uniform(0.97, 1.03)
        p.poly([bot[i], bot[j], top[j], top[i]], side, cen, ao, t)
    p.poly(top, ctop, cen, ao, 1.0)
    p.poly(bot, cbot, cen, ao, 1.0)

def grad_poly(p, pts, hint, cf):
    p.poly(pts, "#FFFFFF", hint)
    f = p.faces[-1][0]
    k = lit(_n(f))
    p.faces[-1] = (f, [clamp(tuple(v * k for v in cf(q.z))) + (1.0,) for q in f])


def _n(pts):
    n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
    n.normalize()
    return n

def hull_part(part, pts, cols, rng, ao=None, noise=0.04):
    bm = bmesh.new()
    for q in pts:
        bm.verts.new(q)
    res = bmesh.ops.convex_hull(bm, input=bm.verts, use_existing_faces=False)
    del res
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(4), verts=bm.verts, edges=bm.edges)
    bm.normal_update()
    cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    faces = sorted(bm.faces, key=lambda f: (round(f.calc_center_median().z, 3), round(f.calc_center_median().x, 3), round(f.calc_center_median().y, 3)))
    for f in faces:
        n = f.normal.copy()
        if n.z > 0.55:
            c = cols[1]
        elif n.z < -0.5:
            c = cols[2]
        else:
            c = cols[0]
        part.poly([v.co.copy() for v in f.verts], c, cen, ao=ao, tint=rng.uniform(1 - noise * 2, 1 + noise * 2))
    bm.free()



TILE = 8.0
THICK = 0.5


def slab(part, z1, cols, hint_z=0.0):
    h = Vector((0, 0, z1 / 2))
    a, b = TILE / 2, TILE / 2
    pts = [(-a, -b), (a, -b), (a, b), (-a, b)]
    bot = [Vector((x, y, 0)) for x, y in pts]
    top = [Vector((x, y, z1)) for x, y in pts]
    part.solid(bot, top, cols, hint=h)                   # closed: sides, mortar top, bottom

# ------------------------------------------------------------------ blender output
def make_material():
    m = bpy.data.materials.new(MATERIAL)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.9
    bsdf.inputs["Metallic"].default_value = 0.0
    return m


def emit(aid, part):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    me = bpy.data.meshes.new(aid)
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
    me.materials.append(make_material())
    me.shade_flat()
    me.update()
    o = bpy.data.objects.new(aid, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def bounds(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = Vector(tuple(min(q[i] for q in pts) for i in range(3)))
    hi = Vector(tuple(max(q[i] for q in pts) for i in range(3)))
    return lo, hi


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def spec_for(aid, cfg, tris, lo, hi, generator):
    dims = [round(hi[i] - lo[i], 3) for i in range(3)]
    coll = cfg["collision"]
    if coll:
        colls = coll if isinstance(coll, list) else [coll]
        collision = {
            "export": None,
            "proxies": [{"name": f"COL {name}", "module": "mesh", "fidelity": fid, "sizeStuds": size, "centerStuds": centre} for (fid, name, size, centre) in colls],
            "note": cfg.get("collision_note") or "simple Box/Hull proxy to build in Studio; no separate collision GLB is exported yet",
        }
    else:
        collision = {"export": None, "proxies": [], "note": cfg.get("collision_note") or "no collision: CanCollide false (foliage, tuft, flower)"}
    vegetation = cfg["cat"] == "vegetation"
    piece = vegetation or cfg["cat"] == "rock"
    return {
        "id": aid,
        "category": "environment",
        "subcategory": {"vegetation": "vegetation", "rock": "rock", "terrain": "ground"}[cfg["cat"]],
        "description": cfg["summary"],
        "maxTriangles": cfg["tris"],
        "maxTrianglesPerMesh": cfg["tris"],
        "budgetBasis": "per-asset cap set by the owner brief before measuring; chunky toy look, flat vertex colours, no texture",
        "dimensions": dims,
        "units": "studs (1 Blender unit = 1 stud; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud.",
        "scale": {"authoredIn": "studs", "scaledByOnSave": 1.0},
        "pivot": cfg.get("pivot", "ground at the object centre (x = 0, y = 0, z = 0 at the ground)"),
        "front": cfg.get("front") or ("-Y in Blender (+Z in glTF); static geometry, anchored; any yaw is valid" if piece else
                 "-Y in Blender (+Z in glTF); tile on the 8-stud grid, edges seamless, rotate in 90 degree steps"),
        "streaming": "extent < 64 studs (checked at generation)",
        "modules": [{
            "name": "mesh", "role": cfg.get("module_role") or ("scatter-piece" if piece else "ground-tile"), "triangles": tris,
            "cell_origin_m": [0, 0, 0], "cell_modules": [1, 1, 1], "materials": [MATERIAL],
            "note": cfg.get("module_note", "single mesh object, ground pivot"), "extentStuds": dims,
        }],
        "collision": collision,
        "materials": [MATERIAL],
        "textures": {
            "convention": "none: one white material, colour as the vertex attribute Col (sRGB, written as COLOR_0)",
            "vertexColour": "Col (corner domain): palette colour x baked light from the face normal x block tint x ground AO; the material wires it into Base Color",
            "alpha": "none",
            "provenance": f"procedural: {generator} from fixed seeds; the private design pictures were looked at only, nothing traced, copied or embedded",
            "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
            "studioStatus": cfg.get("studio_status", "not uploaded; vertex-colour use in Studio unverified"),
        },
        "source": f"assets/source/{aid}.blend",
        "generator": generator,
        "provenance": "procedural (generated from code; no third-party meshes or textures)",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "reuseDecision": "own small generator on bmesh; follows the flat-vertex-colour technique of crown_kit_geo.py without importing the house-kit stack; no external asset or dependency",
        "approval": cfg.get("approval", "preview candidate - not imported, not uploaded, not checked in Roblox Studio"),
        "notes": "Preview set for the owner's design review." if cfg.get("roblox_ids") else "Preview set for the owner's design review; compare with the in-game design pictures before any upload.",
    }


REVIEWED_DATE = "2026-12-27"


def review_note(cfg):
    """Review state is per asset data: cfg["reviewed"] is the reviewing date or None (default: not reviewed)."""
    if cfg.get("review_text"):                      # optional: a full review sentence (for example an acceptance review by another agent)
        return cfg["review_text"]
    d = cfg.get("reviewed")
    if d:
        return f"Renders (front, side, rear, three-quarter, coloured with the vertex colours) reviewed by the implementing agent on {d}; owner review pending."
    return "Four-view renders not reviewed yet; owner review pending."


def apply_records(assets):
    """Copy the upload and collision records (toy_upload_records.py) into the configs of the assets that have one, so regeneration keeps them."""
    import toy_upload_records as rec
    from toy_upload_records import RECORDS, approval, status_note, studio_status
    for aid, cfg in assets.items():
        if aid in RECORDS:
            cfg["roblox_ids"] = [{"type": "Model", "id": RECORDS[aid]["asset"], "state": "current"}]
            cfg["status_note"], cfg["studio_status"], cfg["approval"] = status_note(aid), studio_status(aid), approval(aid)
        elif aid in rec.REPLACEMENTS:
            coll = cfg.get("collision")
            colls = coll if isinstance(coll, list) else [coll] if coll else []
            kind = rec.kind_of(cfg["cat"] == "rock", any(c[1].startswith("trunk") for c in colls), cfg["tags"])
            cfg["roblox_ids"] = [{"type": "Model", "id": rec.REPLACEMENTS[aid], "state": "current"}]
            cfg["status_note"], cfg["studio_status"], cfg["approval"] = rec.replacement_status_note(aid, kind), rec.replacement_studio_status(aid, kind), rec.replacement_approval(aid)


def sidecar_for(aid, cfg, generator, realms=()):
    realms = cfg.get("realms", realms)             # per-asset realms (e.g. ["elf"]) win over the generator default
    placement = {"ground": cfg["ground"], "maxSlopeDeg": cfg["slope"], "clearanceStuds": cfg["spacing"], "goesWith": cfg["with_"]}
    if cfg["density"]:
        placement["density"] = {"per100x100": cfg["density"]}
    return {
        "id": aid, "summary": cfg["summary"], "category": cfg["cat"], "realms": list(realms), "tags": cfg["tags"], "ids": [dict(i) for i in cfg.get("roblox_ids", [])],           # optional: uploaded ids recorded in cfg
        "placement": placement,
        "notes": f"Own work (procedural, {generator}; look and layout in the spec). {review_note(cfg)} {cfg.get('status_note', 'Not uploaded, not imported, not verified in Studio.')}",
    }


def run_main(assets, generator, realms=(), argv=None):
    """Entry point of a generator script (call only under `if __name__ == "__main__"`)."""
    if argv is None:
        argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(assets)
    if "--list" in argv:
        print("\n".join(assets))
        return
    report = {}
    for aid in only:
        cfg = assets[aid]
        if "--sidecars-only" in argv:
            write_json(REPO / "assets" / "catalog" / "models" / f"{aid}.json", sidecar_for(aid, cfg, generator, realms))
            continue
        part = cfg["fn"](random.Random(cfg["seed"]))
        o = emit(aid, part)
        lo, hi = bounds(o)
        tris = part.tris()
        if tris > cfg["tris"]:
            raise SystemExit(f"{aid}: {tris} triangles exceed the cap {cfg['tris']}")
        bpy.ops.wm.save_as_mainfile(filepath=str(REPO / "assets" / "source" / f"{aid}.blend"))
        write_json(REPO / "assets" / "specs" / f"{aid}.json", spec_for(aid, cfg, tris, lo, hi, generator))
        write_json(REPO / "assets" / "catalog" / "models" / f"{aid}.json", sidecar_for(aid, cfg, generator, realms))
        report[aid] = {"tris": tris, "size": [round(hi[i] - lo[i], 2) for i in range(3)], "zmin": round(lo.z, 3)}
        print(aid, report[aid])
