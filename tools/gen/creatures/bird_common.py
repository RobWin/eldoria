"""Shared pipeline for the farm birds (hen.py, rooster.py, goose.py), Blender's bundled Python only.

Ten rigid named parts, RigKind "Bird" (NOT a CreaturePose rig yet: the game has no bird gait or animation):
Body, Neck, Head, Wing_L, Wing_R, UpperLeg_L, UpperLeg_R, Foot_L, Foot_R, Tail. Same conventions as the quadrupeds
(Roblox studs, front = -Z, 0.28 m per stud, "ROOT | <Name>", identity transforms). The visible backward joint of a
bird leg is the hock ("Ankle_*": UpperLeg = feathered thigh and shank top, Foot = tarsus and toes).
QA in memory -> save -> reopen -> re-measure -> spec -> preview renders (posed copies are never saved).
Nothing runs on import. Deterministic, no randomness.
"""
import argparse
import math
import os
import sys
from dataclasses import dataclass, field
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import farm_common as fc  # noqa: E402

wc, cr, cc, V = fc.wc, fc.cr, fc.cc, fc.V

PARTS = ["Body", "Neck", "Head", "Wing_L", "Wing_R", "UpperLeg_L", "UpperLeg_R", "Foot_L", "Foot_R", "Tail"]
JOINT_ORDER = ["Root", "Neck", "Head", "Tail", "Wing_L", "Wing_R", "Hip_L", "Hip_R", "Ankle_L", "Ankle_R"]


def joints(root, neck, head, tail, wing, hip, ankle):
    """Joint list from the right-side design points."""
    out = [("Root", "HumanoidRootPart", "Body", root), ("Neck", "Body", "Neck", neck), ("Head", "Neck", "Head", head),
           ("Tail", "Body", "Tail", tail)]
    for name, parent, child, p in (("Wing", "Body", "Wing", wing), ("Hip", "Body", "UpperLeg", hip),
                                   ("Ankle", "UpperLeg", "Foot", ankle)):
        for lr, s in (("L", -1), ("R", 1)):
            par = parent if parent == "Body" else f"{parent}_{lr}"
            out.append((f"{name}_{lr}", par, f"{child}_{lr}", tuple(V(s, p))))
    order = {n: i for i, n in enumerate(JOINT_ORDER)}
    return sorted(out, key=lambda j: order[j[0]])


POSES = {
    "peck": {"Neck": (-75, 0, 0), "Head": (10, 0, 0)},
    "flap": {"Wing_L": (0, -35, -65), "Wing_R": (0, 35, 65), "Neck": (8, 0, 0)},
    "step": {"Hip_L": (25, 0, 0), "Ankle_L": (-35, 0, 0), "Hip_R": (-20, 0, 0), "Neck": (-10, 0, 0)},
}


@dataclass
class Bird:
    name: str
    asset_id: str
    description: str
    generator_rel: str
    joints: list
    build_all: object  # -> {part: Geo}
    root_box: dict
    hip_height: float
    ball_radius: float
    height_range: tuple  # top of the whole bird, studs
    max_tris: int = 3000
    max_total: int = 12000
    min_tris: int = 80
    max_materials: int = 6
    colour_zones: dict = field(default_factory=dict)
    tip_checks: list = field(default_factory=list)

    def part_name(self, part):
        return f"{self.name}_{part}"


def measure(objs):
    out = {}
    for part in PARTS:
        centre, size, lo, hi = cr.bbox_studs(objs[part])
        out[part] = {"centre": [round(c + 0.0, 4) for c in centre], "size": [round(c + 0.0, 4) for c in size],
                     "lo": [round(c, 4) for c in lo], "hi": [round(c, 4) for c in hi]}
    return out


def overall(meas):
    lo = [min(meas[p]["lo"][i] for p in PARTS) for i in range(3)]
    hi = [max(meas[p]["hi"][i] for p in PARTS) for i in range(3)]
    return {"lo": lo, "hi": hi, "size": [round(hi[i] - lo[i], 4) for i in range(3)]}


def build_scene(sp):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    geos = sp.build_all()
    col = bpy.data.collections.new("Eldoria | " + sp.name)
    scene.collection.children.link(col)
    root = bpy.data.objects.new("ROOT | " + sp.name, None)
    root.empty_display_type = "ARROWS"
    root.empty_display_size = 0.1
    col.objects.link(root)
    objs = {}
    for part in PARTS:
        obj = bpy.data.objects.new(sp.part_name(part), cr.make_mesh(sp.part_name(part), geos[part]))
        col.objects.link(obj)
        obj.parent = root
        obj.matrix_parent_inverse = Matrix.Identity(4)
        objs[part] = obj
    bpy.context.view_layer.update()
    return geos, root, objs


def qa(sp, geos, root, objs):
    report = {"parts": {}, "errors": [], "warnings": []}
    err = report["errors"]
    meas = measure(objs)
    total = 0
    if [j[0] for j in sp.joints] != JOINT_ORDER:
        err.append("joint order differs")
    for part in PARTS:
        r = cc.qa_mesh(objs[part], max_tris=sp.max_tris, max_materials=sp.max_materials)
        r["bbox"] = meas[part]
        report["parts"][part] = r
        err += [f"{part}: {e}" for e in r["errors"]]
        if r["triangles"] < sp.min_tris:
            err.append(f"{part}: {r['triangles']} tris < {sp.min_tris}")
        total += r["triangles"]
        cx = meas[part]["centre"][0]
        xs = -1 if part.endswith("_L") else 1 if part.endswith("_R") else 0
        if xs and not cx * xs > 0:
            err.append(f"{part}: wrong side, x {cx}")
        if not xs and abs(cx) > 1e-3:
            err.append(f"{part}: centre part not centred (x {cx})")
    report["totalTriangles"] = total
    if total > sp.max_total:
        err.append(f"total {total} tris > {sp.max_total}")
    ov = overall(meas)
    report["bboxStuds"] = ov
    for part in ("Foot_L", "Foot_R"):
        if abs(meas[part]["lo"][1]) > 0.01:
            err.append(f"{part}: lowest y {meas[part]['lo'][1]} not at ground")
    if abs(ov["lo"][1]) > 0.01:
        err.append(f"lowest y {ov['lo'][1]} not at ground")
    if not sp.height_range[0] <= ov["hi"][1] <= sp.height_range[1]:
        err.append(f"height {ov['hi'][1]} outside {sp.height_range}")
    if abs((sp.root_box["centreStuds"][1] - sp.root_box["sizeStuds"][1] / 2) - sp.hip_height) > 1e-6:
        err.append("rootBox bottom differs from hipHeightStuds")
    solids = {p: cr.Solid(geos[p]) for p in PARTS}
    report["jointBalls"] = []
    for jn, parent, child, pos in sp.joints:
        if parent == "HumanoidRootPart":
            continue
        for part in (parent, child):
            outside, n = cr.ball_outside(solids[part], pos, sp.ball_radius)
            report["jointBalls"].append({"joint": jn, "part": part, "outside": outside, "samples": n})
            if outside:
                err.append(f"joint {jn}: ball r={sp.ball_radius} not inside {part} ({outside}/{n} outside)")
    for part, pt, radius, mat in sp.tip_checks:
        g = geos[part]
        near = [k for k, f in enumerate(g.faces)
                if (sum((g.verts[i] for i in f), Vector()) / len(f) - Vector(pt)).length <= radius]
        hit = sum(1 for k in near if g.mats[k] == mat)
        if not near or hit < len(near) / 2:
            err.append(f"tip check: {part} faces near {pt} are not {mat} ({hit}/{len(near)})")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        err.append("absolute paths stored")
    return report


def spec_dict(sp, report, meas):
    mats = []
    for name in sorted({m for p in PARTS for m in report["parts"][p]["material_names"]}):
        rgb, metallic, rough = cc.PALETTE[name]
        mats.append({"name": name, "baseColourLinearRGB": [round(cc.srgb_to_linear(c / 255.0), 5) for c in rgb],
                     "srgb255": list(rgb), "metallic": metallic, "roughness": rough})
    parts = [{"name": sp.part_name(p), "tris": report["parts"][p]["triangles"],
              "materials": report["parts"][p]["material_names"], "bboxCentreStuds": meas[p]["centre"],
              "bboxSizeStuds": meas[p]["size"]} for p in PARTS]
    total = sum(p["tris"] for p in parts)
    return {
        "id": sp.asset_id,
        "renderReview": "renders reviewed by the implementing agent on 2026-12-25; owner review pending",
        "category": "creature",
        "creature": sp.name,
        "rigKind": "Bird",
        "status": "draft, not verified in Studio",
        "description": sp.description,
        "source": f"assets/source/{sp.asset_id}.blend",
        "generator": sp.generator_rel,
        "provenance": "procedural, own work (generated by the script above; no external mesh, texture or reference "
                      "mesh was used). Project licence applies; no third-party rights involved",
        "units": {"blenderUnit": "metre", "studM": cc.STUD_M,
                  "robloxAxes": "X right, Y up, Z back, front faces Roblox -Z, ground y = 0",
                  "leftRightRule": "_L parts at Roblox X < 0, _R parts at Roblox X > 0"},
        "measuredFrom": "reopened .blend (save -> reopen -> measure)",
        "maxTriangles": wc.round_up(total * 1.1, 250),
        "maxTrianglesPerMesh": wc.round_up(max(p["tris"] for p in parts) * 1.1, 250),
        "bboxStuds": overall(meas),
        "meshTransforms": f"all 10 meshes are flat children of 'ROOT | {sp.name}' with identity transforms; vertices "
                          "baked in rest-pose space, mesh pivot = world origin",
        "rootBox": {**sp.root_box, "hipHeightStuds": sp.hip_height},
        "totalTriangles": total,
        "parts": parts,
        "joints": [{"name": n, "parentPart": p if p == "HumanoidRootPart" else sp.part_name(p),
                    "childPart": sp.part_name(c), "positionStuds": [round(x + 0.0, 4) for x in pos]}
                   for n, p, c, pos in sp.joints],
        "jointPositionNote": "design constants of the rest pose (Roblox axes); C0 = parentPart.CFrame:Inverse() * "
                             "CFrame.new(positionStuds), C1 likewise for childPart. QA checks a ball of radius "
                             f"{sp.ball_radius} studs around each rotating joint lies inside both parts",
        "anatomy": {"rig": "biped bird; no CreaturePose entry exists yet",
                    "Neck": "negative X lowers the neck and head (pecking)",
                    "Head": "pivot at the top of the neck",
                    "Wing": "pivot at the shoulder on the body side; Wing_R opens with +Y/+Z, Wing_L with -Y/-Z",
                    "Hip": "positive X swings the leg forward",
                    "Ankle": "the backward hock; negative X folds the foot back",
                    "Tail": "rotate about X to raise or lower, about Y to wag"},
        "colourZones": sp.colour_zones,
        "materials": mats,
        "vertexColourExport": {
            "command": "blender --background --factory-startup --disable-autoexec "
                       f"assets/source/{sp.asset_id}.blend --python tools/gen/export_vertex_colors.py -- "
                       f"assets/export/handoff/{sp.name.lower()}-color {sp.name}",
            "verified": "not run for this bird; how Roblox reads FBX vertex colours is UNVERIFIED"},
        "previewPosesDegrees": {"note": "preview only, Motor6D.Transform XYZ degrees; the game has no bird animation",
                                **{k: {j: list(a) for j, a in v.items()} for k, v in POSES.items()}},
        "unverified": ["Studio import and scale feel", "animation and seams", "hitbox and collision",
                       "Roblox reading of FBX vertex colours", "Motor6D C0/C1 built from these positions in Studio"],
    }


def render_all(sp, out_dir, threads, quick):
    out = Path(out_dir)
    if not out.is_absolute():
        out = wc.REPO / out
    main = bpy.data.collections["Eldoria | " + sp.name]
    cr.set_visible({main.name})
    lo, hi = cr.world_bounds(main)
    size, samples = ((640, 520), 12) if quick else ((900, 700), 32)
    views = ("front", "side", "back", "three-quarter") + (() if quick else ("left-three-quarter",))
    files = cc.render_views(out, "standing-", lo, hi, views=views, resolution=size, threads=threads, samples=samples)
    if quick:
        return files
    hlo, hhi = cc.bounds(bpy.data.objects[sp.part_name("Head")])
    pad = Vector((0.03, 0.03, 0.03))
    files += cc.render_views(out, "head-", hlo - pad, hhi + pad, views=("front", "side", "three-quarter"),
                             resolution=(640, 640), threads=threads, samples=32, margin=1.1)
    cols = {}
    for label, pose in POSES.items():
        col = bpy.data.collections.new(f"PREVIEW | {label}")
        bpy.context.scene.collection.children.link(col)
        cfs = cr.pose_matrices([j for j in sp.joints if j[1] != "HumanoidRootPart"], pose, "Body")
        for part in PARTS:
            src = bpy.data.objects[sp.part_name(part)]
            o = bpy.data.objects.new(f"{label} | {src.name}", src.data)
            o.matrix_world = cr.blender_matrix(cfs[part])
            col.objects.link(o)
        cols[label] = col
    for label, col in cols.items():
        cr.set_visible({col.name})
        lo, hi = cr.world_bounds(col)
        files += cc.render_views(out, f"{label}-PREVIEW-ONLY-", lo, hi, views=("side", "three-quarter"),
                                 resolution=size, threads=threads, samples=samples)
    return files


def run(sp, prog):
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog=prog)
    p.add_argument("--out", default=str(wc.REPO / f"assets/source/{sp.asset_id}.blend"))
    p.add_argument("--spec", default=str(wc.REPO / f"assets/specs/{sp.asset_id}.json"))
    p.add_argument("--render", default=None)
    p.add_argument("--report", default=None)
    p.add_argument("--threads", type=int, default=4)
    args = p.parse_args(argv)
    out, spec_path = Path(args.out).resolve(), Path(args.spec).resolve()
    for f in (out, spec_path):
        if f.exists():
            raise SystemExit(f"{f} exists; refusing to overwrite (use a scratch path or remove your own file)")
    print("BLENDER", bpy.app.version_string)
    geos, root, objs = build_scene(sp)
    report = qa(sp, geos, root, objs)
    for part in PARTS:
        r = report["parts"][part]
        print(f"QA {part:11s} tris={r['triangles']:5d} size={r['bbox']['size']} errors={r['errors']}")
    print(f"TOTAL tris={report['totalTriangles']} bbox={report['bboxStuds']}")
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    bpy.ops.wm.open_mainfile(filepath=str(out))
    objs2 = {p_: bpy.data.objects[sp.part_name(p_)] for p_ in PARTS}
    meas = measure(objs2)
    bad = [f"{part} {mk}" for part in PARTS for mk in ("centre", "size")
           for a, b in zip(report["parts"][part]["bbox"][mk], meas[part][mk]) if abs(a - b) > wc.BBOX_TOL]
    bad += [f"{part} tris" for part in PARTS if cc.triangle_count(objs2[part]) != report["parts"][part]["triangles"]]
    print("REOPEN re-measure mismatches:", bad)
    if bad:
        raise SystemExit("reopen check failed: " + "; ".join(bad))
    cc.write_json(spec_path, spec_dict(sp, report, meas))
    print(f"SPEC {spec_path}")
    if args.render:
        for f in render_all(sp, args.render, args.threads, bool(os.environ.get("FARM_QUICK"))):
            print("RENDER", f)


# --------------------------------------------------------------------------- shared bird anatomy
def feet(g, side, x, hock_z, ground_z, ankle_y, shank_r, toe_r, toe_len, mat, web=None):
    """Tarsus from the hock to the toes plus three front toes and one hind toe, sole at y = 0."""
    sx = side * x
    base = Vector((sx, toe_r, ground_z))
    limb = wc.Limb([(sx, ankle_y + shank_r * 1.6, hock_z + shank_r * 0.3), (sx, ankle_y, hock_z),
                    (sx, (ankle_y + toe_r) / 2, (hock_z + ground_z) / 2), tuple(base)],
                   [(shank_r * 1.15, shank_r * 1.15), (shank_r, shank_r), (shank_r * 0.85, shank_r * 0.85),
                    (toe_r * 1.2, toe_r)])
    wc.sweep(g, limb, 0, 3, 9, mat, segs=8, cap0=shank_r, cap1=toe_r * 0.8)
    tips = []
    for dx, dz, k in ((-0.62, -0.8, 0.95), (0.0, -1.0, 1.0), (0.62, -0.8, 0.95), (0.0, 1.0, 0.5)):
        tip = Vector((sx + dx * toe_len * k, toe_r * 0.55, ground_z + dz * toe_len * k))
        mid = base.lerp(tip, 0.5)
        mid.y = toe_r * 0.9
        toe = wc.Limb([tuple(base), tuple(mid), tuple(tip)],
                      [(toe_r, toe_r), (toe_r * 0.85, toe_r * 0.85), (toe_r * 0.55, toe_r * 0.55)])
        wc.sweep(g, toe, 0, 2, 7, mat, segs=8, cap0=toe_r * 0.5, cap1=toe_r)
        tips.append(tip)
    if web:
        for a, b in zip(tips[:2], tips[1:3]):
            mid = (a + b) / 2
            end = base.lerp(mid, 0.9)
            y = toe_r * 0.6
            span = Vector((b.x - a.x, 0.0, b.z - a.z))
            fc.blade(g, [(base.x, y, base.z), (mid.x * 0.5 + base.x * 0.5, y, mid.z * 0.5 + base.z * 0.5), (end.x, y, end.z)],
                     [toe_r * 0.7, span.length * 0.25, span.length * 0.47], toe_r * 0.3, web, side_axis=tuple(span))
    # Rest the sole exactly on the ground.
    low = min(v.y for v in g.verts)
    for v in g.verts:
        if v.y < low + toe_r * 0.45:
            v.y = 0.0
