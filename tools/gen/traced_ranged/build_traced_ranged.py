"""Driver of the five traced toy ranged weapons (own driver, not T.run: no fist gate, own raw-frame gates).
Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/traced_ranged/build_traced_ranged.py -- --only <asset id> [--force]
  ... -- --list | --control | --hash-only <asset id>

Without --force an existing .blend, spec or FBX of that asset id stops the run; --force replaces the outputs of that one
asset id only. The control (formula applied to the v1 meshes) runs before every build and must reproduce the numbers
of CodeWeaponMeshes.luau.
"""

import argparse
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bpy  # noqa: E402
import rlib as R  # noqa: E402

T = R.T
REPO = T.REPO
GENERATOR = "tools/gen/traced_ranged/build_traced_ranged.py"
PROVENANCE = ("original design in the owner-accepted traced toy style (chunky shapes, painted vertex-colour gradients); "
              "not redrawn after a sheet drawing of this weapon: the owner's weapons-race-kit sheet was looked at once, only "
              "for the general idea of a bow / crossbow silhouette per race; no pixel of it is used and the build never reads it")
SIDES = 4  # decimals of the numbers written for CodeWeaponMeshes


def tables():
    import bows
    import crossbows
    out = {}
    for mod, kind in ((bows, "bow"), (crossbows, "crossbow")):
        for i, d in mod.TABLE.items():
            out[i] = dict(d, mod=mod, kind=kind)
    return out


# ================================================================ control: the formula on the v1 meshes
def v1_bbox_cm(asset_id):
    bpy.ops.wm.open_mainfile(filepath=str(REPO / f"assets/source/{asset_id}.blend"), load_ui=False)
    pts = []
    for o in bpy.data.objects:
        if o.type == "MESH":
            pts += [tuple(o.matrix_world @ v.co) for v in o.data.vertices]
    lo, hi = T.bbox(pts)
    return [c * 100 for c in lo], [c * 100 for c in hi]


def control():
    """The v1 specs: bow position / string numbers of the bandit short bow and gripPosY/Z of the hunting crossbow."""
    out = {}
    sp = json.loads((REPO / "assets/specs/eldoria-weapon-bow-bandit-shortbow-v1.json").read_text(encoding="utf-8"))["points"]["raw"]
    up = sp["stringUpperEnd"]["fromGrip"]["m"]
    lo, hi = v1_bbox_cm("eldoria-weapon-bow-bandit-shortbow-v1")
    got = R.bow_entry(lo, hi, up[2] * 1000, up[1] * 1000)
    want = {"x": -0.008, "z": 0.2683}
    ok = (abs(got["position"]["x"] - want["x"]) <= 6e-4 and abs(got["position"]["z"] - want["z"]) <= 6e-4
          and abs(got["position"]["y"]) <= 6e-4 and abs(got["stringZ"] - 0.6012) <= 6e-4 and abs(got["stringLength"] - 3.72) <= 6e-3)
    out["bow"] = {"mesh": "eldoria-weapon-bow-bandit-shortbow-v1", "formulaResult": got,
                  "codeWeaponMeshesShortbow": {"position": {"x": -0.008, "y": 0, "z": 0.2683}, "stringZ": 0.6012, "stringLength": 3.72},
                  "reproduced": ok, "tolerance": "0.0006 studs (the v1 bbox is read from the .blend, the table holds 3-4 decimals)"}
    lo, hi = v1_bbox_cm("eldoria-weapon-crossbow-human-hunting-v1")
    got = R.crossbow_entry(lo, hi)
    ok2 = abs(got["gripPosY"] - 0.068) <= 6e-4 and abs(got["gripPosZ"] - 0.41) <= 6e-4
    out["crossbow"] = {"mesh": "eldoria-weapon-crossbow-human-hunting-v1", "formulaResult": got,
                       "codeWeaponMeshesHuntingCrossbow": {"gripPosY": 0.068, "gripPosZ": 0.41}, "reproduced": ok2,
                       "tolerance": "0.0006 studs"}
    return out


# ================================================================ gates on the raw FBX (mm)
def raw_gates(kind, raw_mm, meta, tag_points):
    errs, rec = [], {}
    xs, ys, zs = zip(*raw_mm)
    lo, hi = (min(xs), min(ys), min(zs)), (max(xs), max(ys), max(zs))
    rec["rawBboxMm"] = {"min": [round(v, 3) for v in lo], "max": [round(v, 3) for v in hi]}
    if kind == "bow":
        if abs(lo[2] + hi[2]) > 0.5:
            errs.append(f"limbs not symmetric about the grip: z {lo[2]:.2f} / {hi[2]:.2f}")
        pts = meta["stringPoints"]
        zs_ = [abs(q[2]) for q in pts]
        ys_ = [q[1] for q in pts]
        if len(pts) != 2 or abs(zs_[0] - zs_[1]) > 1e-3 or abs(ys_[0] - ys_[1]) > 1e-3 or abs(pts[0][0]) > 1e-3 or abs(pts[1][0]) > 1e-3:
            errs.append(f"string points not symmetric on x = 0: {pts}")
        zn, yn = zs_[0], ys_[0]
        found = [R.nearest(raw_mm, (0.0, yn, s * zn)) for s in (1, -1)]
        rec["stringPoints"] = {"unit": "mm in the raw FBX frame", "upper": [0.0, round(yn, 3), round(zn, 3)],
                               "lower": [0.0, round(yn, 3), round(-zn, 3)], "nearestFbxVertexMm": [round(f, 4) for f in found],
                               "rule": "x = 0, y = -stringZ, z = +/-stringLength/2; belly pole of the limb ring at the nock groove / lift-off"}
        if max(found) > 1.0:
            errs.append(f"string point not within 1 mm of an FBX vertex: {found}")
        cut = [q for q in raw_mm if abs(q[2]) <= zn and q[1] < yn - 1.0]
        rec["stringClear"] = {"vertexCutsBelowStringLine": len(cut), "worstMm": round(min((q[1] - yn for q in raw_mm if abs(q[2]) <= zn), default=0), 3)}
        if cut:
            errs.append(f"{len(cut)} vertices lie more than 1 mm behind the string line between the string points")
        # orientation: the arrow shelf is the only geometry on -X and sits above the grip (upper tip +Z)
        side = [q for q in raw_mm if q[0] < -(hi[0] + 1.0)]  # everything else is symmetric about x = 0
        rec["orientation"] = {"restSide": "-X", "shelfVertices": len(side),
                              "shelfZRangeMm": [round(min(q[2] for q in side), 1), round(max(q[2] for q in side), 1)] if side else None,
                              "xMinMm": round(lo[0], 3), "xMaxMm": round(hi[0], 3), "upperTip": "+Z", "stringSide": "-Y"}
        if len(side) < 12 or min(q[2] for q in side) <= 0 or -lo[0] < hi[0] + 3.0:
            errs.append("rest not on -X above the grip (+Z)")
        if not (yn < -50 and hi[1] > 5):
            errs.append("string not on -Y with the riser on +Y")
        if abs(lo[2]) < zn or abs(hi[2]) < zn:
            errs.append("tips shorter than the string points")
        rec["lengthMm"] = round(hi[2] - lo[2], 3)
    else:
        if abs(lo[0] + hi[0]) > 0.5:
            errs.append(f"prod not symmetric about x = 0: {lo[0]:.2f} / {hi[0]:.2f}")
        wide = [q for q in raw_mm if abs(q[0]) > 0.8 * hi[0]]
        mean_z = sum(q[2] for q in wide) / max(len(wide), 1)
        front = [q for q in raw_mm if q[2] > hi[2] - 6]
        rec["orientation"] = {"muzzle": "+Z", "prodAxis": "X", "grooveSide": "+Y", "prodVertices": len(wide),
                              "prodMeanZMm": round(mean_z, 1), "stirrupZMaxMm": round(hi[2], 1), "buttZMinMm": round(lo[2], 1)}
        if len(wide) < 20 or mean_z < 150 or hi[2] < 400:
            errs.append(f"prod is not at the +Z end (mean z {mean_z:.1f})")
        if not all(abs(q[0]) < 12 for q in front):
            errs.append("the +Z tip is not on the stock axis (stirrup)")
        if hi[0] - lo[0] < 2.5 * (hi[1] - lo[1]):
            errs.append("prod width is not much larger than the height")
        gz, fl = meta["grooveZ"], meta["grooveFloor"]
        near = [q for q in raw_mm if abs(q[2] - gz) < 1.0]
        floor = [q[1] for q in near if abs(q[0]) <= meta["railOuter"] - 4 and abs(q[1] - fl) < 0.5]
        rails = [q[1] for q in near if 9.5 < abs(q[0]) < meta["railOuter"] + 0.5]
        inside = [q for q in near if abs(q[0]) < 8.9 and q[1] > fl + 0.5]
        rec["groove"] = {"zMm": gz, "floorY": fl, "floorVertices": len(floor), "railTopY": round(max(rails), 3) if rails else None,
                         "geometryAboveFloorBetweenRails": len(inside), "rule": "rails rise above the floor on +Y, nothing stands in the channel"}
        if not floor or not rails or max(rails) < fl + 6.0 or inside:
            errs.append(f"flight groove (open channel between two rails) not found on +Y at z={gz}: {rec['groove']}")
        # string: centre line constant, above the rails, ends at the prod tips
        sv = meta["stringVertices"]
        miss = max(R.nearest(raw_mm, q) for q in sv)
        sy = [q[1] for q in sv]
        rec["string"] = {"vertices": len(sv), "maxDistToFbxMm": round(miss, 4), "centreY": meta["stringY"], "centreZ": meta["stringZ"],
                         "radiusMm": meta["stringR"], "clearanceAboveRailsMm": round(meta["stringY"] - meta["stringR"] - meta["railTop"], 3),
                         "xSpanMm": [round(min(q[0] for q in sv), 2), round(max(q[0] for q in sv), 2)]}
        if miss > 0.02:
            errs.append(f"string vertices missing in the FBX ({miss})")
        if rec["string"]["clearanceAboveRailsMm"] < 0.0 or max(sy) - min(sy) > 2 * meta["stringR"] + 1e-3:
            errs.append(f"string not straight above the stock: {rec['string']}")
        rec["lengthMm"] = round(hi[2] - lo[2], 3)
        rec["widthMm"] = round(hi[0] - lo[0], 3)
        rec["heightMm"] = round(hi[1] - lo[1], 3)
    return rec, errs, lo, hi


def hash_of(asset_id, d):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    P = d["make"]()
    meta = {}
    cfg = make_cfg(asset_id, d)
    me, _, _, _ = T.build_mesh(cfg, lambda p: d["mod"].build(p, P, meta), -2.0, 2.0)
    return T.mesh_hash(me)


def make_cfg(asset_id, d):
    return T.Config(asset_id=asset_id, name=d["name"], weapon_type=d["kind"], race=d["race"], v_end=-2000.0, v_tip=2000.0,
                    frame="", label=d["label"], y_extent=(-2.0, 2.0), max_tris=d.get("max_tris", 2999),
                    required_parts=tuple(d.get("parts", T.PARTS)), centre_z=False)


def run(asset_id, force):
    d = tables()[asset_id]
    kind, mod = d["kind"], d["mod"]
    out_blend = REPO / f"assets/source/{asset_id}.blend"
    spec_out = REPO / f"assets/specs/{asset_id}.json"
    handoff = REPO / f"assets/export/handoff/{asset_id}"
    present = [q for q in (out_blend, spec_out, handoff / f"{asset_id}.fbx") if q.exists()]
    if present and not force:
        raise SystemExit(f"refusing to overwrite {[str(q) for q in present]} (use --force)")
    ctrl = control()
    ctrl_errs = [f"control {k}: formula does not reproduce CodeWeaponMeshes ({v['formulaResult']})" for k, v in ctrl.items() if not v["reproduced"]]
    if ctrl_errs:
        raise SystemExit(ctrl_errs)
    for q in present:
        q.unlink()
    P = d["make"]()
    meta = {}
    cfg = make_cfg(asset_id, d)
    cfg.frame = d["frame"]
    rep, colours, stops = T.build_blend(cfg, lambda p: mod.build(p, P, meta), -2.0, 2.0, out_blend)
    path, fbx = T.export_fbx(rep, out_blend, handoff, asset_id)
    gate = T.colour_gate(path, colours, stops)
    raw = [tuple(c * 10 for c in q) for q in R.raw_vertices(path)]  # cm -> mm
    rec, gerrs, lo, hi = raw_gates(kind, raw, meta, rep["points"])
    by = {t: sum(1 for _, tag in rep["points"] if tag == t) for t in T.PARTS}
    perrs = [f"part {t} has no vertices" for t in cfg.required_parts if not by[t]]
    cm_lo, cm_hi = [c / 10 for c in lo], [c / 10 for c in hi]
    if kind == "bow":
        zs, ys = abs(meta["stringPoints"][0][2]), meta["stringPoints"][0][1]
        entry = R.bow_entry(cm_lo, cm_hi, zs, ys)
        entry_note = ("replaces the CodeWeaponMeshes.luau entry at wiring: size, expectedMeshSize / expectedMeshSizeAlt, bow.position, "
                      "bow.stringZ, bow.stringLength; gripPosZ stays 0.2 (not read for bows)")
    else:
        entry = R.crossbow_entry(cm_lo, cm_hi)
        entry_note = "replaces size, expectedMeshSize / expectedMeshSizeAlt, gripPosY and gripPosZ of the CodeWeaponMeshes.luau entry at wiring"
    if abs(entry["expectedMeshSize"]["x"] / 28 - entry["size"]["x"]) > 1e-3:
        perrs.append("entry numbers inconsistent")
    tri = rep["triangles"]
    errs = fbx["errors"] + gate["errors"] + list(rep["qa"]["issues"]) + gerrs + perrs
    if tri > cfg.max_tris:
        errs.append(f"triangles {tri} > {cfg.max_tris}")
    size = [h - l for l, h in zip(rep["min"], rep["max"])]
    spec = {
        "id": asset_id, "kind": "WEAPON", "name": d["name"], "category": "weapon", "weaponType": kind, "race": d["race"],
        "replacesRow": d["row"], "status": "candidate - not uploaded, not in Studio", "approval": "candidate - not uploaded",
        "source": str(out_blend.relative_to(REPO)).replace("\\", "/"), "generator": GENERATOR,
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "provenance": PROVENANCE, "blenderVersion": bpy.app.version_string,
        "units": "1 Blender unit = 1 m; studs = m / 0.28 (unverified); raw FBX vertices are centimetres",
        "origin": "grip (hand grip at the Blender origin = raw FBX origin; the Handle centre once wired)",
        "look": d["look"], "frame": d["frame"],
        "triangles": tri, "maxTriangles": cfg.max_tris, "meshSha256": rep["meshSha256"], "materials": 1, "materialNames": [T.MATERIAL],
        "colour": "painted vertex colours (one BYTE_COLOR/CORNER layer, linear values, per-corner gradients); no texture, no bake",
        "bbox": {"min": [round(v, 4) for v in rep["min"]], "max": [round(v, 4) for v in rep["max"]],
                 "sizeM": [round(s, 4) for s in size]},
        "dimensionsStuds": [round(s / 0.28, 3) for s in size],
        "wiring": {"entry": d["row"], **entry, "note": entry_note,
                   "formula": ("bows: position = (cx, cz, -cy) of the raw bbox centre in studs, because buildMeshBow sets the mesh CFrame to "
                               "Handle * fromMatrix(position, (-1,0,0), (0,0,-1), (0,-1,0)) and a MeshPart pivots on its bbox centre; "
                               "stringZ = -y of the string points, stringLength = 2 * z. crossbows: gripPosY = -cy, gripPosZ = +cz (raw bbox centre, studs)"),
                   "status": "computed, not Studio-verified; the v1 control reproduces the shipped numbers"},
        "orientationAsserted": {"checkedOn": "the written FBX, raw vertices (mm)", **rec},
        "orientation": {"status": "asserted on the raw FBX file; the Roblox-rendered axes are PREDICTED from the other weapon sets, not measured",
                        "exportRotation": "export copy only: Matrix.Rotation(pi, 'Z'), bake_space_transform=True (same recipe as the toy swords)"},
        "control": ctrl, "partVertices": by, "qa": rep["qa"],
        "exports": {"vertexColourFbx": fbx}, "colourGate": gate,
        "notVerified": ["Studio import / rendering (orientation, scale, pivot, vertex colours)", "collision", "grip fit with a hand",
                        "owner approval of the look", "that the wired numbers place the mesh correctly on the Handle"],
        "notDone": ["upload", "Studio", "src/ changes", "CodeWeaponMeshes.luau wiring", "arsenalId (none assigned)"],
        "errors": errs,
    }
    if kind == "bow":
        spec["stringNote"] = "no string in the mesh: BowStringView / RangedWeaponParts.forMeshBow draw the String part at stringZ"
    else:
        spec["stringNote"] = "the string is modelled (uncocked, straight between the prod nocks, above the rails)"
    spec_out.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")
    print("TRIANGLES", tri, "SIZE", [round(s, 4) for s in size], "SHA", rep["meshSha256"][:8], "PARTS", by)
    print("ENTRY", json.dumps(entry))
    print("GATES", json.dumps(rec))
    print("QA", rep["qa"], "COLOUR", {k: v for k, v in gate.items() if k != "errors"})
    if errs:
        raise SystemExit(f"ACCEPTANCE FAILED: {errs}")
    print("ACCEPTANCE OK")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--only")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--control", action="store_true")
    ap.add_argument("--hash-only", action="store_true")
    ap.add_argument("--force", action="store_true")
    a = ap.parse_args(argv)
    tab = tables()
    if a.list:
        print("ranged:", ", ".join(tab))
        return
    if a.control:
        print(json.dumps(control(), indent=1))
        return
    if a.only not in tab:
        raise SystemExit(f"--only must be one of {list(tab)}")
    if a.hash_only:
        spec = json.loads((REPO / f"assets/specs/{a.only}.json").read_text(encoding="utf-8"))
        h = hash_of(a.only, tab[a.only])
        print("HASH", "MATCH" if h == spec["meshSha256"] else "DIFFERENT", h[:12], spec["meshSha256"][:12])
        if h != spec["meshSha256"]:
            raise SystemExit(1)
        return
    run(a.only, a.force)


main()
