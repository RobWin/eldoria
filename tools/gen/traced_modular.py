"""Modular parts of the traced toy swords (Blender's bundled Python only; driver: build_traced_modular.py).

A whole sword mesh (as built by a tools/gen/traced module, base or rarity/wear variant) is split into the parts Blade,
Guard, Grip, Pommel and Glow WITHOUT touching traced_lib.py:

- Blade/Guard/Grip/Pommel come from the per-vertex part tags of the Painter. Every triangle must have three equal tags,
  a mixed triangle is a failure.
- Glow = triangles whose three vertices all use a stop with the prefix "glow.", evaluated per connected component of the
  glow triangles (connected through shared edges). A component moves to Glow only if none of its edges is shared with a
  non-glow triangle (closed rune prisms); polished-edge strips and wing roots touch other faces and stay in their tag part.
  Gem stops (gem., pgem., plate.gem) are NOT glow here.

Everything is computed from plain Python data (Mesh) taken from the Blender mesh, so the splitting is deterministic and
the part meshes are rebuilt from the same corner colours. Frames: the whole frame is the .blend frame (grip at the origin,
blade +Y, metres); the raw FBX export frame is (-x, z, y) in centimetres (verified against the re-imported FBX by the
gates below). Roblox axis signs are predicted, not verified in Studio.
"""

import hashlib
import json
import math
from collections import defaultdict

import bpy
from mathutils import Matrix

import export_vertex_colors as VC
import traced_lib as T

PARTS = ("Blade", "Guard", "Grip", "Pommel", "Glow")
TAG_PART = {"blade": "Blade", "guard": "Guard", "grip": "Grip", "pommel": "Pommel"}
GLOW_PREFIX = "glow."
STUD = 0.28  # metres per stud, same (unverified) conversion as the specs
POS_TOL_CM = 1e-3  # reassembly tolerance on positions (raw FBX centimetres)
COL_TOL = 1.0 / 255  # reassembly tolerance on vertex colours (imported values)


class Mesh:
    """verts: [(x,y,z)], tris: [(a,b,c)], corners: per triangle three RGBA tuples (the BYTE_COLOR corner layer)."""

    def __init__(self, verts, tris, corners):
        self.verts, self.tris, self.corners = verts, tris, corners


def extract(me):
    data = me.color_attributes[0].data
    verts = [tuple(v.co) for v in me.vertices]
    tris, corners = [], []
    for poly in me.polygons:
        if len(poly.vertices) != 3:
            raise SystemExit("mesh is not triangulated")
        tris.append(tuple(poly.vertices))
        corners.append(tuple(tuple(data[li].color) for li in poly.loop_indices))
    return Mesh(verts, tris, corners)


# ================================================================ splitting
def split(mesh, tags, stops):
    """-> ({part name: [triangle index]}, info). Raises SystemExit on a triangle with mixed tags."""
    tri_tag = []
    for i, tri in enumerate(mesh.tris):
        ts = {tags[v] for v in tri}
        if len(ts) != 1 or None in ts:
            raise SystemExit(f"triangle {i} has mixed or missing part tags {sorted(map(str, ts))}")
        tri_tag.append(next(iter(ts)))
    glow_tri = {i for i, tri in enumerate(mesh.tris) if all(stops.get(v, "").startswith(GLOW_PREFIX) for v in tri)}
    edge_tris = defaultdict(list)
    for i, tri in enumerate(mesh.tris):
        for k in range(3):
            edge_tris[tuple(sorted((tri[k], tri[(k + 1) % 3])))].append(i)
    seen, glow = set(), set()
    comps, kept = 0, 0
    for start in sorted(glow_tri):
        if start in seen:
            continue
        comp, stack = [], [start]
        seen.add(start)
        while stack:
            t = stack.pop()
            comp.append(t)
            tri = mesh.tris[t]
            for k in range(3):
                for o in edge_tris[tuple(sorted((tri[k], tri[(k + 1) % 3])))]:
                    if o in glow_tri and o not in seen:
                        seen.add(o)
                        stack.append(o)
        comps += 1
        closed = all(o in glow_tri for t in comp for k in range(3)
                     for o in edge_tris[tuple(sorted((mesh.tris[t][k], mesh.tris[t][(k + 1) % 3])))])
        if closed:
            glow.update(comp)
        else:
            kept += 1
    parts = {n: [] for n in PARTS}
    for i, tag in enumerate(tri_tag):
        parts["Glow" if i in glow else TAG_PART[tag]].append(i)
    info = {"glowFaceComponents": comps, "glowComponentsKeptInTagPart": kept, "glowFaceTriangles": len(glow_tri)}
    return parts, info


def sub_mesh(mesh, tri_idx):
    used = sorted({v for i in tri_idx for v in mesh.tris[i]})
    remap = {v: n for n, v in enumerate(used)}
    return Mesh([mesh.verts[v] for v in used], [tuple(remap[v] for v in mesh.tris[i]) for i in tri_idx],
                [mesh.corners[i] for i in tri_idx])


def open_edges(mesh):
    n = defaultdict(int)
    for tri in mesh.tris:
        for k in range(3):
            n[tuple(sorted((tri[k], tri[(k + 1) % 3])))] += 1
    return sum(1 for c in n.values() if c == 1), sum(1 for c in n.values() if c > 2)


def geometry_hash(mesh):
    h = hashlib.sha256()
    h.update(json.dumps([round(c, 6) for v in mesh.verts for c in v]).encode())
    h.update(json.dumps([list(t) for t in mesh.tris]).encode())
    return h.hexdigest()


# ================================================================ frames and boxes
def raw_cm(v):
    """Blender whole frame (m) -> raw FBX export frame (cm): the export copy is rotated pi about Z, then axes -Z/Y."""
    return (-v[0] * 100.0, v[2] * 100.0, v[1] * 100.0)


def raw_box(mesh):
    pts = [raw_cm(v) for v in mesh.verts]
    return [min(p[i] for p in pts) for i in range(3)], [max(p[i] for p in pts) for i in range(3)]


def centre_of(box):
    return [(a + b) / 2 for a, b in zip(*box)]


def r6(xs):
    return [round(x, 6) + 0.0 for x in xs]


def blender_mesh(mesh, name="Handle"):
    me = bpy.data.meshes.new(name)
    me.from_pydata(mesh.verts, [], mesh.tris)
    me.update()
    layer = me.color_attributes.new(T.LAYER, "BYTE_COLOR", "CORNER")
    layer.data.foreach_set("color", [c for tri in mesh.corners for corner in tri for c in corner])
    mat = bpy.data.materials.get(T.MATERIAL) or T.paint_material()
    me.materials.append(mat)
    return me


# ================================================================ export and re-import
def export_fbx(mesh, path):
    """Same recipe as traced_lib.export_fbx (export copy rotated pi about Z, bake_space_transform, authored colours)."""
    me = blender_mesh(mesh)
    obj = bpy.data.objects.new("Handle", me)
    bpy.context.scene.collection.objects.link(obj)
    me.transform(Matrix.Rotation(math.pi, 4, "Z"))
    me.update()
    try:
        VC.export([obj], path, bake_space_transform=True, keep_authored=True)
    finally:
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.meshes.remove(me)


def import_fbx(path):
    """-> (verts [(x,y,z) local, = raw FBX centimetres], polys [(vertex ids, 3 RGBA corners)])."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=str(path), colors_type="SRGB")
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    if len(objs) != 1:
        raise SystemExit(f"{path}: {len(objs)} mesh objects after import")
    obj = objs[0]
    me = obj.data
    data = me.color_attributes[0].data
    verts = [tuple(v.co) for v in me.vertices]
    polys = [(tuple(p.vertices), tuple(tuple(data[li].color) for li in p.loop_indices)) for p in me.polygons]
    for o in [o for o in bpy.data.objects if o not in before]:
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.meshes.remove(me)
    return verts, polys


def reassembly_gate(whole_imp, part_imp, part_of_tri, offsets_cm):
    """Roblox recentres every MeshPart on its own bbox centre. Re-imported part vertices, recentred on the part's own bbox
    centre and shifted by the manifest offset, must coincide (positions and corner colours) with the re-imported whole
    mesh, itself expressed relative to its own bbox centre. Triangle i of the whole is the next triangle of its part."""
    wv, wp = whole_imp
    wc = centre_of(([min(v[i] for v in wv) for i in range(3)], [max(v[i] for v in wv) for i in range(3)]))
    cursor = {n: 0 for n in part_imp}
    worst_pos = worst_col = 0.0
    errs = []
    if len(wp) != len(part_of_tri):
        errs.append(f"whole re-import has {len(wp)} triangles, expected {len(part_of_tri)}")
    centres = {n: centre_of(([min(v[i] for v in pv) for i in range(3)], [max(v[i] for v in pv) for i in range(3)]))
               for n, (pv, _) in part_imp.items()}
    for i, (ids, cols) in enumerate(wp):
        name = part_of_tri[i]
        pv, pp = part_imp[name]
        j = cursor[name]
        cursor[name] += 1
        pids, pcols = pp[j]
        for k in range(3):
            w = [wv[ids[k]][a] - wc[a] for a in range(3)]
            q = [pv[pids[k]][a] - centres[name][a] + offsets_cm[name][a] for a in range(3)]
            worst_pos = max(worst_pos, max(abs(a - b) for a, b in zip(w, q)))
            worst_col = max(worst_col, max(abs(a - b) for a, b in zip(cols[k], pcols[k])))
    for n, (_, pp) in part_imp.items():
        if cursor[n] != len(pp):
            errs.append(f"{n}: {len(pp)} triangles re-imported, {cursor[n]} used")
    if worst_pos > POS_TOL_CM:
        errs.append(f"positions differ by {worst_pos:.6f} cm (tolerance {POS_TOL_CM})")
    if worst_col > COL_TOL:
        errs.append(f"corner colours differ by {worst_col:.5f} (tolerance {COL_TOL:.5f})")
    return {"ok": not errs, "trianglesCompared": len(wp), "worstPositionCm": round(worst_pos, 6),
            "positionToleranceCm": POS_TOL_CM, "worstColourDeviation": round(worst_col, 6),
            "colourTolerance": round(COL_TOL, 6), "errors": errs}


# ================================================================ one build -> manifest record
def process_build(label, mesh, tags, stops, whole_hash, outdir):
    """Split, rebuild, hash, export, re-import and gate one whole mesh. Returns (record, part meshes {name: Mesh},
    triangle -> part name). Raises SystemExit if the rebuilt whole hash differs from `whole_hash`."""
    parts_idx, info = split(mesh, tags, stops)
    part_of_tri = [None] * len(mesh.tris)
    for n, idx in parts_idx.items():
        for i in idx:
            part_of_tri[i] = n
    me = blender_mesh(mesh)
    rebuilt = T.mesh_hash(me)
    bpy.data.meshes.remove(me)
    if rebuilt != whole_hash:
        raise SystemExit(f"{label}: rebuilt whole mesh hash {rebuilt} != {whole_hash}")
    if sum(len(v) for v in parts_idx.values()) != len(mesh.tris):
        raise SystemExit(f"{label}: parts do not cover every triangle")
    wbox = raw_box(mesh)
    wcen = centre_of(wbox)
    wsize = [b - a for a, b in zip(*wbox)]
    meshes = {n: sub_mesh(mesh, idx) for n, idx in parts_idx.items() if idx}
    outdir.mkdir(parents=True, exist_ok=True)
    export_fbx(mesh, outdir / "whole.fbx")
    rec_parts, offsets = {}, {}
    boxes = []
    for n, pm in meshes.items():
        export_fbx(pm, outdir / f"{n}.fbx")
        box = raw_box(pm)
        boxes.append(box)
        cen = centre_of(box)
        offsets[n] = [round(c - w, 4) + 0.0 for c, w in zip(cen, wcen)]
        size = [b - a for a, b in zip(*box)]
        open_n, nonman = open_edges(pm)
        pme = blender_mesh(pm)
        phash = T.mesh_hash(pme)
        bpy.data.meshes.remove(pme)
        rec_parts[n] = {
            "triangles": len(pm.tris), "vertices": len(pm.verts), "meshSha256": phash, "geometrySha256": geometry_hash(pm),
            "openBoundaryEdges": open_n, "nonManifoldEdges": nonman,
            "rawBboxMinCm": r6(box[0]), "rawBboxMaxCm": r6(box[1]),
            "offsetFromWholeCentreCm": offsets[n], "offsetFromWholeCentreM": r6([o / 100 for o in offsets[n]]),
            "offsetFromWholeCentreStuds": [round(o / 100 / STUD, 3) + 0.0 for o in offsets[n]],
            "sizeM": r6([s / 100 for s in size]), "sizeStuds": [round(s / 100 / STUD, 3) for s in size],
        }
    union = ([min(b[0][i] for b in boxes) for i in range(3)], [max(b[1][i] for b in boxes) for i in range(3)])
    # raw FBX frame, verified against the re-imported whole FBX (local frame of the import = raw centimetres)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    whole_imp = import_fbx(outdir / "whole.fbx")
    ibox = ([min(v[i] for v in whole_imp[0]) for i in range(3)], [max(v[i] for v in whole_imp[0]) for i in range(3)])
    frame_dev = max(abs(a - b) for a, b in zip(ibox[0] + ibox[1], wbox[0] + wbox[1]))
    part_imp = {n: import_fbx(outdir / f"{n}.fbx") for n in meshes}
    gate = reassembly_gate(whole_imp, part_imp, part_of_tri, offsets)
    errs = list(gate["errors"])
    if frame_dev > 1e-3:
        errs.append(f"raw frame prediction differs from the re-imported whole FBX by {frame_dev} cm")
    if max(abs(a - b) for a, b in zip(union[0] + union[1], wbox[0] + wbox[1])) > 1e-6:
        errs.append("union of the part boxes is not the whole box")
    gate["ok"] = not errs
    gate["errors"] = errs
    gate["rawFrameWorstDeviationCm"] = round(frame_dev, 6)
    # anchors: points on the grip-origin axis (x = z = 0), blender whole frame in metres
    blade_y = [v[1] for v in meshes["Blade"].verts]
    grip_y = [v[1] for v in meshes["Grip"].verts]
    ys = {"bladeMinY": min(blade_y), "gripMaxY": max(grip_y), "gripMinY": min(grip_y)}
    anchors = {k: {"blenderM": [0.0, round(y, 6), 0.0],
                   "offsetFromWholeCentreCm": [round(a - w, 4) + 0.0 for a, w in zip(raw_cm((0.0, y, 0.0)), wcen)]}
               for k, y in ys.items()}
    record = {
        "build": label, "meshSha256": whole_hash, "triangles": len(mesh.tris), "vertices": len(mesh.verts),
        "whole": {"rawBboxMinCm": r6(wbox[0]), "rawBboxMaxCm": r6(wbox[1]), "centreCm": r6(wcen),
                  "sizeM": r6([s / 100 for s in wsize]), "sizeStuds": [round(s / 100 / STUD, 3) for s in wsize]},
        "splitInfo": info, "parts": rec_parts, "anchors": anchors, "reassemblyGate": gate,
    }
    return record, meshes, part_of_tri
