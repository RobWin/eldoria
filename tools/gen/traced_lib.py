"""Reusable primitives for traced toy swords (Blender's bundled Python only; see build_traced_sword.py).

Nothing sword specific lives here: ramps and colour, Painter (bmesh with painted vertices and part tags), lathe,
FBX export, colour gate, dimension gates and the spec writer. A sword is one module tools/gen/traced/<name>.py that
defines CONFIG (a Config) and build(p) and owns all its tables. Minimal skeleton:

    import traced_lib as T
    CONFIG = T.Config(asset_id="eldoria-weapon-toy-x-v1", name="...", weapon_type="longsword", race="human",
                      v_end=-270.0, v_tip=607.0, y_extent=(-0.240, 1.075), frame="...", label="toy x v1")

    def build(p):                      # p is a T.Painter; trace units: u right, v up (front, +X); blade tip at v_tip
        with p.part("blade"):          # every vertex must be created inside a part: blade|guard|grip|pommel
            a = p.v(u, v, x, T.ramp(STOPS, v), "blade.stopname")   # u,v trace units, x = thickness, sRGB colour
            ...                        # p.f(*verts), p.grid(rows), p.fan(ring, apex), p.finish(faces)
        with p.part("grip"):
            T.lathe(p, "grip", [(radius, v, tone), ...], lambda u, v, tone, k: colour)

Run: blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
         --python tools/gen/build_traced_sword.py -- --only <asset_id> [--force]

Frame of the .blend: blade along +Y, width Z (z = -u), thickness X, grip at the origin, metres. Not Studio-verified.
"""

import hashlib
import json
import math
from dataclasses import dataclass, field
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

import common as C
import export_vertex_colors as VC

REPO = Path(__file__).resolve().parents[2]
LAYER = "Paint"
MATERIAL = "Toy | painted"
PARTS = ("blade", "guard", "grip", "pommel")
# hand boxes (metres): fist y +/- FIST_HALF_Y about the origin, hand half-width across the blade FIST_HALF_Z
FIST_HALF_Y, FIST_HALF_Z, GRIP_HALF_WIDTH = 0.077, 0.087, 0.06
SECOND_HAND_Y = -0.14  # centre of the second-hand zone of a two-handed sword
GOLD = [(0.0, "#5E2A06"), (0.18, "#8E4A0E"), (0.36, "#C47414"), (0.52, "#E89A1E"), (0.66, "#F6BC34"), (0.80, "#F8DA6A"),
        (0.91, "#FBEDA4"), (1.0, "#FFFBE4")]


@dataclass
class Config:
    asset_id: str
    name: str
    weapon_type: str
    race: str
    v_end: float  # trace v of the pommel end
    v_tip: float  # trace v of the blade tip
    frame: str  # human readable frame sentence for the spec
    label: str  # short label used in Blender names
    y_extent: tuple = None  # (ymin, ytip) metres, or None to read `measure` of v3_spec
    v3_spec: str = None  # spec id whose measure.bboxMin[1] / bboxMax[1] give the Y extents
    supersedes: str = None
    supersedes_note: str = None
    replaces_row: str = None
    provenance: str = "redrawn after the owner's RobelioR design sheet"
    centre_z: bool = True  # False for single-edged blades (cutting edge on build -Z)
    two_handed: bool = False
    width_cap: float = 0.448
    max_tris: int = 2999
    edge_build_axis: str = "-Z"  # build axis the cutting edge of a single-edged blade is on (only the gripPosY note names it)
    required_parts: tuple = PARTS  # parts that must hold vertices; clubs, maces and similar omit "guard"
    extra_spec: dict = field(default_factory=dict)  # merged into the spec last


# ================================================================ colour and tables
def poly(table, v):
    """Piecewise linear lookup, clamped at both ends."""
    if v <= table[0][0]:
        return table[0][1]
    for (a, x), (b, y) in zip(table, table[1:]):
        if v <= b:
            return x + (y - x) * (v - a) / (b - a)
    return table[-1][1]


def rgb(hex_colour):
    return tuple(int(hex_colour[i:i + 2], 16) / 255 for i in (1, 3, 5))


def ramp(stops, v):
    """stops = [(position, '#RRGGBB'), ...] -> sRGB tuple at position v."""
    return tuple(poly([(p, rgb(h)[i]) for p, h in stops], v) for i in range(3))


def mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def srgb(c):
    return c * 12.92 if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def gold(t, stops=GOLD):
    return ramp(stops, min(max(t, 0.0), 1.0))


def gem_colour(stops, cu, cv, bright):
    """Painted gloss: light from the upper left, a light vertical glint, dark lower right rim."""
    t = 0.50 - 0.34 * cu + 0.30 * cv + bright
    return ramp(stops, min(max(t, 0.0), 1.0))


# ================================================================ painter
class Painter:
    """Bmesh in trace units; every vertex carries its painted sRGB colour, a part tag and optionally a stop name."""

    def __init__(self):
        self.bm = bmesh.new()
        self.colour, self.stops, self.tags = {}, {}, {}
        self.cur = None

    def part(self, tag):
        """Context manager: vertices created inside belong to part `tag` (blade, guard, grip, pommel)."""
        if tag not in PARTS:
            raise SystemExit(f"unknown part tag {tag!r}; use one of {PARTS}")
        painter = self

        class _Ctx:
            def __enter__(self):
                self.prev, painter.cur = painter.cur, tag

            def __exit__(self, *exc):
                painter.cur = self.prev

        return _Ctx()

    def v(self, u, v, x, col, stop=None):
        vert = self.bm.verts.new((x, v, -u))
        self.colour[vert] = col
        self.tags[vert] = self.cur
        if stop:
            self.stops[vert] = stop
        return vert

    def f(self, *verts, smooth=False):
        face = self.bm.faces.new(verts)
        face.smooth = smooth
        return face

    def grid(self, rows, smooth=False, closed=False):
        faces = []
        for a, b in zip(rows, rows[1:]):
            n = len(a)
            for i in range(n if closed else n - 1):
                j = (i + 1) % n
                faces.append(self.f(a[i], a[j], b[j], b[i], smooth=smooth))
        return faces

    def fan(self, ring, apex, smooth=False):
        return [self.f(ring[i], ring[(i + 1) % len(ring)], apex, smooth=smooth) for i in range(len(ring))]

    def finish(self, faces):
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)


def lathe(p, name, profile, colour, flat=1.0, smooth=True, groove=0, sides=16):
    """Surface of revolution about the blade axis. profile = [(radius, v, tone)], colour(u, v, tone, k) -> sRGB.
    tone == 1 with groove > 0 sinks the visible half of that ring by `groove` units. Caps both ends."""
    rings = []
    for r, v, tone in profile:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            u = math.sin(a)
            rr = r - groove if groove and tone == 1 and abs(u) < .75 else r
            ring.append(p.v(rr * u, v, rr * flat * math.cos(a), colour(u, v, tone, k), f"{name}.{k}@{v}"))
        rings.append(ring)
    faces = p.grid(rings, closed=True, smooth=smooth)
    faces.append(p.f(*rings[0]))
    faces.append(p.f(*rings[-1]))
    p.finish(faces)


# ================================================================ mesh and blend
def paint_material():
    m = bpy.data.materials.new(MATERIAL)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Metallic"].default_value = 0.0
    attr = nt.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = LAYER
    nt.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def bbox(points):
    pts = [tuple(q) for q in points]
    return [min(q[i] for q in pts) for i in range(3)], [max(q[i] for q in pts) for i in range(3)]


def mesh_hash(me):
    h = hashlib.sha256()
    h.update(json.dumps([round(c, 6) for v in me.vertices for c in v.co]).encode())
    h.update(json.dumps([list(q.vertices) for q in me.polygons]).encode())
    h.update(json.dumps([[round(c, 4) for c in d.color] for d in me.color_attributes[0].data]).encode())
    return h.hexdigest()


def build_mesh(cfg, build, ymin, ytip):
    p = Painter()
    build(p)
    untagged = sum(1 for t in p.tags.values() if t is None)
    if untagged:
        raise SystemExit(f"{untagged} vertices have no part tag; create every vertex inside `with p.part(...)`")
    # triangulate here so that the exported corners are exactly the authored ones
    bmesh.ops.triangulate(p.bm, faces=p.bm.faces[:])
    p.bm.verts.index_update()
    colours = {v.index: tuple(lin(c) for c in col) for v, col in p.colour.items()}
    stops = {v.index: s for v, s in p.stops.items()}
    tags = {v.index: t for v, t in p.tags.items()}
    scale = (ytip - ymin) / (cfg.v_tip - cfg.v_end)
    for v in p.bm.verts:
        y = ymin if v.co.y == cfg.v_end else ytip if v.co.y == cfg.v_tip else ymin + (v.co.y - cfg.v_end) * scale
        v.co = Vector((v.co.x * scale, y, v.co.z * scale))
    me = bpy.data.meshes.new("Handle")
    p.bm.to_mesh(me)
    p.bm.free()
    layer = me.color_attributes.new(LAYER, "BYTE_COLOR", "CORNER")
    data = []
    for lp in me.loops:
        data.extend((*colours[lp.vertex_index], 1.0))
    layer.data.foreach_set("color", data)
    me.materials.append(paint_material())
    return me, colours, stops, tags


def build_blend(cfg, build, ymin, ytip, out_blend):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    me, colours, stops, tags = build_mesh(cfg, build, ymin, ytip)
    coll = bpy.data.collections.new(f"WEAPON | {cfg.label}")
    bpy.context.scene.collection.children.link(coll)
    root = bpy.data.objects.new(f"ROOT | {cfg.label}", None)
    coll.objects.link(root)
    for k, v in (("asset_id", cfg.asset_id), ("eldoria_origin", "grip"), ("eldoria_max_tris", cfg.max_tris),
                 ("eldoria_min_tris", 0), ("eldoria_solid", False), ("eldoria_asset_id", cfg.asset_id),
                 ("unit_scale", "1 Blender unit = 1 meter")):
        root[k] = v
    obj = bpy.data.objects.new("Handle", me)
    coll.objects.link(obj)
    obj.parent = root
    qa = C.check_asset(coll, origin="grip", max_tris=cfg.max_tris, min_tris=0, solid=True)
    C.save_blend(out_blend)
    hits = C.scan_blend_for_absolute_paths(out_blend)
    if hits:
        out_blend.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")
    lo, hi = bbox(v.co for v in me.vertices)
    return {"triangles": len(me.polygons), "meshSha256": mesh_hash(me), "min": lo, "max": hi,
            "qa": {"ok": qa.get("ok"), "issues": qa.get("issues")},
            "points": [(tuple(v.co), tags[v.index]) for v in me.vertices]}, colours, stops


# ================================================================ export and gates
def export_fbx(rep, out_blend, handoff, asset_id):
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    obj.data.transform(Matrix.Rotation(math.pi, 4, "Z"))  # copy only, never saved
    obj.data.update()
    fbx = handoff / f"{asset_id}.fbx"
    VC.export([obj], fbx, bake_space_transform=True, keep_authored=True)
    from io_scene_fbx import parse_fbx
    tree, _ = parse_fbx.parse(str(fbx))
    objects = next(e for e in tree.elems if e.id == b"Objects")
    geoms = [e for e in objects.elems if e.id == b"Geometry"]
    models = [e.props[1].split(b"\x00\x01")[0].decode() for e in objects.elems if e.id == b"Model"]
    raw = list(next(e for e in geoms[0].elems if e.id == b"Vertices").props[0])
    lo, hi = bbox(raw[i:i + 3] for i in range(0, len(raw), 3))
    ncol = sum(1 for e in geoms[0].elems if e.id == b"LayerElementColor")
    a, b = rep["min"], rep["max"]
    worst = max(abs(x - y * 100) for x, y in zip(lo + hi, [-b[0], a[2], a[1], -a[0], b[2], b[1]]))
    errs = []
    if models != ["Handle"] or len(geoms) != 1:
        errs.append(f"models {models} geometries {len(geoms)}")
    if ncol != 1:
        errs.append(f"{ncol} colour layers instead of 1")
    if worst > 0.01:
        errs.append(f"fbx bbox differs by {worst} cm")
    return fbx, {"path": str(fbx.relative_to(REPO)).replace("\\", "/"), "rawBboxMinCm": [round(v, 3) for v in lo],
                 "rawBboxMaxCm": [round(v, 3) for v in hi], "models": models, "colourLayers": ncol,
                 "bboxWorstDeviationCm": round(worst, 5), "errors": errs}


def colour_gate(fbx, colours, stops):
    """Re-import the FBX: every corner of every gradient stop must carry the authored colour (sRGB, 1.5/255)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(fbx), colors_type="SRGB")
    me = next(o for o in bpy.data.objects if o.type == "MESH").data
    if len(me.color_attributes) != 1 or len(me.vertices) != len(colours):
        return {"errors": [f"re-import: {len(me.color_attributes)} layers, {len(me.vertices)} vertices"]}
    data, seen, worst, bad = me.color_attributes[0].data, set(), 0.0, []
    for lp in me.loops:
        vi = lp.vertex_index
        dev = max(abs(srgb(g) - srgb(w)) for g, w in zip(data[lp.index].color[:3], colours[vi]))
        worst = max(worst, dev)
        seen.add(vi)
        if dev > 1.5 / 255:
            bad.append((stops.get(vi, vi), round(dev, 4)))
    errs = [f"{len(bad)} corners off, e.g. {bad[:4]}"] if bad else []
    missing = [s for i, s in stops.items() if i not in seen]
    if missing:
        errs.append(f"stops without corners: {missing[:4]}")
    return {"stopsCompared": len(stops), "cornersCompared": len(me.loops), "worstSrgbDeviation": round(worst, 5),
            "tolerance": round(1.5 / 255, 5), "errors": errs}


def dimension_gates(cfg, rep, ymin, ytip):
    """Metres, blade axis Y, width Z. Returns (record for the spec, errors)."""
    pts, errs = rep["points"], []
    lo, hi = rep["min"], rep["max"]
    eps = 1e-6
    by = {t: [c for c, tag in pts if tag == t] for t in PARTS}
    for t in cfg.required_parts:
        if not by[t]:
            errs.append(f"part {t} has no vertices")
    zones = [("fist", 0.0)] + ([("secondHand", SECOND_HAND_Y)] if cfg.two_handed else [])
    for t in ("blade", "guard"):
        low = [c for c in by[t] if abs(c[2]) < FIST_HALF_Z and c[1] < FIST_HALF_Y - eps]
        if low:
            errs.append(f"{t}: {len(low)} vertices with |z|<{FIST_HALF_Z} below y={FIST_HALF_Y}, lowest y {min(c[1] for c in low):.4f}")
    gw = max((max(abs(c[0]), abs(c[2])) for c in by["grip"]), default=0.0)
    if gw > GRIP_HALF_WIDTH + eps:
        errs.append(f"grip half-width {gw:.4f} > {GRIP_HALF_WIDTH}")
    intrusion = {}
    for name, cy in zones:
        y0, y1 = cy - FIST_HALF_Y, cy + FIST_HALF_Y
        inside = [c for c in by["pommel"] if y0 < c[1] < y1 and abs(c[2]) < FIST_HALF_Z]
        intrusion[name] = ({"vertices": len(inside), "highestY": round(max(c[1] for c in inside), 4),
                            "maxHalfWidth": round(max(max(abs(c[0]), abs(c[2])) for c in inside), 4)}
                           if inside else {"vertices": 0})
    if cfg.two_handed and by["grip"]:
        gmin = min(c[1] for c in by["grip"])
        if gmin > SECOND_HAND_Y + eps:
            errs.append(f"two-handed: grip ends at y={gmin:.4f}, above the second-hand centre {SECOND_HAND_Y}")
    width = hi[2] - lo[2]
    if width > cfg.width_cap + eps:
        errs.append(f"width {width:.4f} > {cfg.width_cap}")
    if abs(lo[1] - ymin) > 1e-6 or abs(hi[1] - ytip) > 1e-6:
        errs.append(f"y extent {lo[1]} / {hi[1]} not exactly {ymin} / {ytip}")
    if cfg.centre_z and (abs(lo[0] + hi[0]) > 1e-6 or abs(lo[2] + hi[2]) > 1e-6):
        errs.append("bbox not centred about the grip axis in X/Z")
    if rep["triangles"] > cfg.max_tris:
        errs.append(f"triangles {rep['triangles']} > {cfg.max_tris}")
    zc = (lo[2] + hi[2]) / 2
    record = {"axes": "blade Y, width Z, thickness X, metres", "fistBoxHalfY": FIST_HALF_Y, "handHalfZ": FIST_HALF_Z,
              "gripHalfWidthLimit": GRIP_HALF_WIDTH, "gripHalfWidth": round(gw, 4), "widthM": round(width, 4),
              "zCentred": bool(cfg.centre_z), "twoHanded": bool(cfg.two_handed), "pommelIntrusion": intrusion,
              "partVertices": {t: len(by[t]) for t in PARTS},
              "gripPosY": {"studs": round(-zc / 0.28, 3) + 0.0, "predicted": True,
                           "note": "grip origin relative to the bbox centre along rendered Y (= build Z), studs = m/0.28; "
                                   "predicted, not Studio-verified; 0 for a Z-centred blade; cutting edge of a "
                                   f"single-edged blade is on build {cfg.edge_build_axis}"},
              "errors": errs}
    if tuple(cfg.required_parts) != PARTS:
        record["requiredParts"] = list(cfg.required_parts)
    return record, errs


def write_spec(cfg, rep, fbx, gate, dims, spec_out, out_blend, generator="tools/gen/build_traced_sword.py"):
    size = [h - l for l, h in zip(rep["min"], rep["max"])]
    studs = [round(s / 0.28, 3) for s in size]
    spec = {
        "id": cfg.asset_id, "kind": "WEAPON", "name": cfg.name, "category": "weapon",
        "weaponType": cfg.weapon_type, "race": cfg.race,
    }
    if cfg.replaces_row:
        spec["replacesRow"] = cfg.replaces_row
    if cfg.v3_spec:
        spec["assetKey"] = cfg.v3_spec
    if cfg.supersedes:
        spec["supersedes"] = cfg.supersedes
        spec["supersedesNote"] = cfg.supersedes_note
    spec.update({
        "status": "candidate - not uploaded, not in Studio", "approval": "candidate - not uploaded",
        "source": str(out_blend.relative_to(REPO)).replace("\\", "/"), "generator": generator,
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "provenance": cfg.provenance,
        "provenanceNote": "outlines and gradient stops traced by eye into numeric tables; the build never reads the private sheet and no pixel of it is in the repo",
        "blenderVersion": bpy.app.version_string,
        "units": "1 Blender unit = 1 m; studs = m / 0.28 (unverified); raw FBX vertices are centimetres",
        "origin": "grip (hand grip at the Blender origin)",
        "frame": cfg.frame,
        "triangles": rep["triangles"], "maxTriangles": cfg.max_tris, "meshSha256": rep["meshSha256"],
        "materials": 1, "materialNames": [MATERIAL],
        "colour": "painted vertex colours (one BYTE_COLOR/CORNER layer, linear values, per-corner gradients); no texture, no bake; light and shade are painted in",
        "bbox": {"min": [round(v, 4) for v in rep["min"]], "max": [round(v, 4) for v in rep["max"]],
                 "sizeM": [round(s, 4) for s in size]},
        "dimensionsStuds": studs, "widthCapM": cfg.width_cap,
        "meshSizeStudsAtWiring": {"x": studs[0], "y": studs[2], "z": studs[1]},
        "wiringNote": "meshSizeStuds in WeaponDefs.luau must be set from these values at wiring",
        "qa": rep["qa"],
        "orientation": {"status": "same export recipe as the toy longsword v1, Studio-unverified",
                        "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z'), bake_space_transform=True"},
        "exports": {"vertexColourFbx": fbx}, "colourGate": gate, "dimensionGates": dims,
        "notVerified": ["Studio import / rendering (orientation, scale, pivot, vertex colours)", "collision",
                        "owner approval of the look"],
        "notDone": ["upload", "Studio", "Grip data", "src/ changes", "WeaponDefs.luau wiring",
                    "glow around the blade (runtime effect, not in the mesh)"],
    })
    spec.update(cfg.extra_spec)
    spec_out.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


def run(cfg, build, force):
    """Whole pipeline for one sword module. Raises SystemExit on any failed gate."""
    out_blend = REPO / f"assets/source/{cfg.asset_id}.blend"
    spec_out = REPO / f"assets/specs/{cfg.asset_id}.json"
    handoff = REPO / f"assets/export/handoff/{cfg.asset_id}"
    present = [q for q in (out_blend, spec_out, handoff / f"{cfg.asset_id}.fbx") if q.exists()]
    if present and not force:
        raise SystemExit(f"refusing to overwrite {[str(q) for q in present]} (use --force)")
    for q in present:
        q.unlink()
    if cfg.y_extent:
        ymin, ytip = cfg.y_extent
    else:
        m = json.loads((REPO / f"assets/specs/{cfg.v3_spec}.json").read_text(encoding="utf-8"))["measure"]
        ymin, ytip = float(m["bboxMin"][1]), float(m["bboxMax"][1])
    rep, colours, stops = build_blend(cfg, build, ymin, ytip, out_blend)
    path, fbx = export_fbx(rep, out_blend, handoff, cfg.asset_id)
    gate = colour_gate(path, colours, stops)
    dims, derrs = dimension_gates(cfg, rep, ymin, ytip)
    write_spec(cfg, rep, fbx, gate, dims, spec_out, out_blend)
    errs = fbx["errors"] + gate["errors"] + list(rep["qa"]["issues"]) + derrs
    lo, hi = rep["min"], rep["max"]
    print("TRIANGLES", rep["triangles"], "SIZE", [round(b - a, 4) for a, b in zip(lo, hi)], "SHA", rep["meshSha256"][:8])
    print("QA", rep["qa"], "FBX", fbx, "COLOUR", gate)
    print("DIMS", {k: v for k, v in dims.items() if k != "errors"})
    if errs:
        raise SystemExit(f"ACCEPTANCE FAILED: {errs}")
    print("ACCEPTANCE OK")
