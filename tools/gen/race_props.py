"""Race props (env-<race>-prop-*): loot containers for the race interiors (chest, barrel, shelf, rack, ...), built from code in the flat-colour toy style.
Notes, commands and the review record: docs/RACE-PROPS.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/race_props.py -- [--race orc] [--only chest,barrel] [--replace] [--list] [--sync-specs]
  blender --background --factory-startup --python-exit-code 1 --python tools/gen/race_props.py -- --data        # only rewrite tools/studio/race_props_data.luau
  node tools/assets.mjs prepare env-orc-prop-<name>

Per race one file race_props_<race>.py (RACE, PREFIX, ITEMS); race_props_core.py is the bpy-free schema (frames, hinge signs, data text), race_props_geo.py the shared
geometry. A moving part (Leaf) is its own mesh object whose ORIGIN is the hinge point, taken from the same Leaf field that the data file is computed from.
Authored in studs, z up, floor z = 0, pivot = middle of the footprint on the floor, front = -Y (glTF +Z). The Studio front is FRONT_STUDIO in race_props_core.py (UNVERIFIED).
"""
from __future__ import annotations

import importlib
import json
import sys
from pathlib import Path

import bpy  # noqa: F401
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402
from toy_orc_landscape_geo import S, bvh_of  # noqa: E402

import race_props_core as K  # noqa: E402

GEN = "tools/gen/race_props.py"
DATA = L.REPO / "tools/studio/race_props_data.luau"
REVIEW_DATE = "2026-12-28"
PIVOT = "middle of the footprint on the floor, x = y = 0, z = 0 is the lowest point; a Leaf* mesh has its own origin at its hinge (glTF node translation)"
STATUS = "built only: not uploaded, not imported into Studio, not placed, not walk-tested"
BUDGET = "at most 3000 triangles per mesh, 6000 per prop, 4 meshes (as the Crown props, docs/RACE-PROPS.md)"
FRONT_NOTE_OLD = "UNVERIFIED (recorded for the Crown props, not yet measured on a race prop)"
# the review text of an item is mod.REVIEW[<name>] in its race file (docs/RACE-PROPS.md); a missing key says no review
# the upload record of an item is mod.UPLOADS[<name>] (assetId, date, moderation); without one the item is built only


def upload_of(mod, item):
    return getattr(mod, "UPLOADS", {}).get(item.name)


def tested_of(item):
    """What the Studio test showed, by the kind of item."""
    if item.leaves:
        return "opens and can be searched in play"
    return "can be searched in play" if item.kind is not None else "no loot prompt, as intended (decoration)"


def review_of(mod, item):
    text = getattr(mod, "REVIEW", {}).get(item.name, "built; renders not reviewed yet")
    return text.removeprefix("built only; ") if upload_of(mod, item) else text


def status_of(mod, item):
    up = upload_of(mod, item)
    if not up:
        return STATUS
    return (f"uploaded {up['date']} (Model {up['assetId']}, moderation: {up['moderation']}; upload approved by the owner); tested the same day in an unpublished local Studio "
            f"test place: front faces -Z (measured), size matches, {tested_of(item)}; not placed in any live place, not walk-tested")


def races():
    found = {}
    for f in sorted(Path(__file__).resolve().parent.glob("race_props_*.py")):
        name = f.stem
        if name in ("race_props_core", "race_props_geo", "race_props_preview"):
            continue
        mod = importlib.import_module(name)
        found[mod.RACE] = mod
    return found


def asset_id(mod, item):
    return item.asset or mod.PREFIX + item.name


def key_of(mod, item):
    return f"{mod.RACE}-{item.name}"


def points(part):
    return [tuple(v) for f in part.faces for v in f[0]]


def construct(mod, item):
    built = item.build(item)
    want = sorted(lf.name for lf in item.leaves)
    if sorted(built.leaves) != want:
        raise SystemExit(f"{item.name}: builder leaves {sorted(built.leaves)} differ from the item leaves {want}")
    for lf in item.leaves:
        K.check_leaf(lf)
    K.check_leaves(item)
    return built


def back_swing(item, built, rows):
    """How far the open leaves reach behind the closed body, in studs (0 for none): computed from the built mesh, not typed."""
    fv = K.FRONT_VECTOR[K.FRONT_STUDIO]
    back = lambda p: -K.dot(p, fv)  # noqa: E731
    body = [K.to_studio(v) for q in built.parts for v in points(q)]
    limit = max(back(v) for v in body)
    worst = 0.0
    for r in rows:
        if r["mode"] == "drawer":
            continue
        rot = K.rot_x if r["mode"] == "lid" else K.rot_y
        for v in points(built.leaves[r["name"]]):
            s = K.to_studio(v)
            moved = K.add(rot(K.sub(s, r["hinge"]), r["sign"] * r["openAngle"]), r["hinge"])
            worst = max(worst, back(moved) - limit)
    return round(worst, 2)


def rows_of(item, built):
    rows = []
    for lf in item.leaves:
        r = K.leaf_row(lf)
        if lf.mode != "drawer":
            r["openAngle"] = lf.open
        rows.append(r)
    return rows


def piece_text(mod, item, built):
    rows = rows_of(item, built) if built else []
    if built:
        pts = [K.to_studio(v) for q in list(built.parts) + list(built.leaves.values()) for v in points(q)]
        lo = [min(p[i] for p in pts) for i in range(3)]
        hi = [max(p[i] for p in pts) for i in range(3)]
        bounds = ([hi[i] - lo[i] for i in range(3)], [(hi[i] + lo[i]) / 2 for i in range(3)])
    else:                                                                       # a reused asset: its layout size, assumed centred on the footprint
        w, h, d = K.size_to_studio(item.size)
        bounds = ([w, h, d], [0.0, h / 2, 0.0])
    stands = [{"name": b.name, "size": K.size_to_studio(b.size), "center": K.to_studio(b.c)} for b in item.boxes]
    swing = back_swing(item, built, rows) if built else 0.0
    return K.piece_row(key_of(mod, item), mod.RACE, item, asset_id(mod, item), bounds, rows, stands, swing), rows, swing


def write_data(rows_text):
    DATA.write_text(K.data_text(rows_text), encoding="utf-8", newline="\n")


def build(mod, item, replace):
    aid = asset_id(mod, item)
    built = construct(mod, item)
    body = [q for q in built.parts if q.faces]
    leaves = {n: q for n, q in built.leaves.items() if q.faces}
    allp = body + list(leaves.values())
    for q in allp:
        if q.tris() > 3000:
            raise SystemExit(f"{aid}: mesh {q.name} has {q.tris()} triangles (> 3000), split it")
    total = sum(q.tris() for q in allp)
    if total > 6000 or len(allp) > 4:
        raise SystemExit(f"{aid}: {total} triangles in {len(allp)} meshes (limit 6000 in 4 meshes)")
    lo = [min(v[i] for q in allp for v in points(q)) for i in range(3)]
    hi = [max(v[i] for q in allp for v in points(q)) for i in range(3)]
    dims = (hi[0] - lo[0], hi[1] - lo[1], hi[2])
    bad = [f"{'xyz'[i]} {dims[i]:.2f} (item {item.size[i]})" for i in range(3) if abs(dims[i] - item.size[i]) > 0.08 * item.size[i]]
    if bad:
        raise SystemExit(f"{aid}: size off target: " + "; ".join(bad))
    if abs(lo[2]) > 0.05 or abs((hi[0] + lo[0]) / 2) > 0.3 or abs((hi[1] + lo[1]) / 2) > 0.3:
        raise SystemExit(f"{aid}: pivot not the footprint middle on the floor: lo {lo} hi {hi}")
    b = L.Build(aid, f"{mod.RACE.title()} Prop " + item.title.title(), max_tris=3000 * len(allp), xy_tol=0.25,
                props={"eldoria_world": mod.REALM, "eldoria_solid": False, "eldoria_ground_embed": 0.01, "eldoria_kit": f"race props {mod.RACE}"})
    bvh = bvh_of(allp)
    first = None
    for q in body:
        o = q.emit(b.a, bvh)
        b.module(q.name, [o], (0, 0, 0), (1, 1, 1), "glow" if q.glow else "body")
        first = first or q.name
    for n, q in leaves.items():
        lf = next(x for x in item.leaves if x.name == n)
        o = q.emit(b.a, bvh)
        b.module(lf.mesh, [o], tuple(Vector(lf.hinge) * S), (1, 1, 1), "leaf", note=f"origin = hinge {tuple(lf.hinge)} (Blender studs); {lf.mode}, opens {lf.open:g}")
    for bx in item.boxes:
        b.col_box(bx.name, [v * S for v in bx.size], [v * S for v in bx.c], first)
    extra = dict(description=item.summary + ".", generator=GEN, pivot=PIVOT, max_triangles=3000,
                 notes=f"Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Material: {mod.MATERIAL_NOTE}. Notes and review record: docs/RACE-PROPS.md.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    text, rows, swing = piece_text(mod, item, built)
    sp = L.REPO / "assets/specs" / f"{aid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["maxTriangles"] = 6000
    spec["budgetBasis"] = BUDGET
    spec["textures"] = None
    spec["subcategory"], spec["realm"], spec["group"] = "prop", mod.REALM, "race props"
    spec["targetSizeStuds"] = list(item.size)
    spec["collision"]["note"] = ("Box stand-ins named in `wiring.stand` (single source tools/gen/race_props_" + mod.RACE + ".py, Studio data tools/studio/race_props_data.luau); "
                                 "the Leaf* meshes never collide (the server forces CanCollide and CanQuery false on them); the invisible stand-ins are never named Collider")
    up = upload_of(mod, item)
    status = status_of(mod, item)
    front_state = (f"measured {up['date']} in an unpublished local test place" if up else FRONT_NOTE_OLD)
    spec["front"] = ("-Y in Blender (+Z in glTF). Studio front after import: " + K.FRONT_STUDIO + " " + front_state + ". " + item.front)
    spec["colour"] = {"method": "flat palette colour per face x tint x ambient occlusion in the vertex colour attribute Col (sRGB), exported as COLOR_0 (Roblox reads COLOR_0 as sRGB)",
                      "material": mod.MATERIAL_NOTE, "glowMeshes": [q.name for q in body if q.glow], "studioStatus": status + "; the vertex colour imports grey in Studio, set MeshPart.Color white"}
    if up:
        spec["upload"] = dict(up)
    spec["exportVertexColor"] = True
    spec["provenance"] = ("procedural (generated from code; no third-party meshes or textures; the owner's design sheet was used as private style reference only, "
                          "nothing copied, traced or embedded)")
    spec["approval"] = "candidate - " + status + "; no owner approval of the design is recorded"
    spec["reviewStatus"] = review_of(mod, item)
    spec["wiring"] = {
        "key": key_of(mod, item), "dataFile": "tools/studio/race_props_data.luau", "frontStudio": K.FRONT_STUDIO, "frontStudioStatus": (f"measured {up['date']} (unpublished local test place)" if up else "UNVERIFIED"),
        "openable": bool(rows), "container": item.kind is not None, "kind": item.kind, "label": item.label,
        "leaves": [{**r, "hinge": list(r["hinge"]), **({"edge": list(r["edge"])} if "edge" in r else {})} for r in rows], "backSwingStuds": swing,
        "stand": [{"name": s.name, "size": list(K.size_to_studio(s.size)), "center": list(K.to_studio(s.c))} for s in item.boxes],
        "leafMeshOrigin": "Blender origin of each Leaf mesh = its hinge (Leaf.hinge); the wiring tool recomputes the Hinge attachment from the placed part, so an importer pivot quirk does not move the hinge",
    }
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return text, rep["dimensions_studs"], total, [(q.name, q.tris()) for q in allp]


def sync_status(mod, item):
    """Rewrite only the upload-dependent fields of an existing spec (no rebuild, no mesh change); the same texts build() writes."""
    up = upload_of(mod, item)
    sp = L.REPO / "assets/specs" / f"{asset_id(mod, item)}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    status = status_of(mod, item)
    front_state = (f"measured {up['date']} in an unpublished local test place" if up else FRONT_NOTE_OLD)
    spec["front"] = ("-Y in Blender (+Z in glTF). Studio front after import: " + K.FRONT_STUDIO + " " + front_state + ". " + item.front)
    spec["colour"]["studioStatus"] = status + "; the vertex colour imports grey in Studio, set MeshPart.Color white"
    spec["approval"] = "candidate - " + status + "; no owner approval of the design is recorded"
    spec["reviewStatus"] = review_of(mod, item)
    spec["wiring"]["frontStudioStatus"] = f"measured {up['date']} (unpublished local test place)" if up else "UNVERIFIED"
    if up:
        spec["upload"] = dict(up)
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def sidecar_data(mod, item):
    """The generated catalogue sidecar of an item (container or decoration)."""
    aid = asset_id(mod, item)
    modes = sorted({lf.mode for lf in item.leaves})
    openable = f"openable ({', '.join(modes)})" if item.leaves else "search-only (no moving part)"
    what = f"Loot container, {openable}." if item.kind is not None else "Decoration only (no container, no loot, stand-in collision only)."
    up = upload_of(mod, item)
    if up:
        state = (f"Uploaded {up['date']} (moderation Approved). Tested the same day in an unpublished local Studio test place: front faces -Z, size matches, "
                 f"{tested_of(item)}{up.get('note', '')}. Not placed in any live place; no walk test. No approval of the design is recorded. Nothing is removed or replaced.")
    else:
        state = ("Built only: not uploaded, not imported into Studio, not placed, not walk-tested. "
                 "The Studio front (-Z) is UNVERIFIED until one imported prop is measured. No approval of the design is recorded. Nothing is removed or replaced.")
    return {"id": aid, "summary": item.summary + ".", "category": "prop", "realms": [mod.REALM], "tags": sorted({mod.RACE, "toy", "prop", "interior", *item.tags}), "ids": [],
            "placement": item.placement,
            "notes": (f"Pivot, front, collision stand-ins and Studio wiring: assets/specs/{aid}.json (key `wiring`), tools/studio/race_props_data.luau, tools/studio/wire_race_props.luau. "
                      f"Notes: docs/RACE-PROPS.md. {what} {state}")}


def sidecar(mod, item):
    """Write the catalogue sidecar. An existing one is overwritten only while it is still the generated one (ids empty, notes identical to the generated text);
    once hand-written review notes or ids are in it, it is never touched."""
    aid = asset_id(mod, item)
    path = L.REPO / "assets/catalog/models" / f"{aid}.json"
    data = sidecar_data(mod, item)
    if path.exists():
        old = json.loads(path.read_text(encoding="utf-8"))
        if old.get("ids") or old.get("notes") != data["notes"]:
            return
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    rs = races()
    only_race = argv[argv.index("--race") + 1] if "--race" in argv else None
    only = set(argv[argv.index("--only") + 1].split(",")) if "--only" in argv else None
    if "--list" in argv:
        for r, mod in rs.items():
            for it in mod.ITEMS.values():
                print(asset_id(mod, it), "(reused)" if it.asset else "")
        return
    if "--sync-specs" in argv:                                                  # only the upload-dependent fields of the existing specs, no rebuild
        for r, mod in rs.items():
            for it in mod.ITEMS.values():
                if not it.asset and upload_of(mod, it) and (not only or it.name in only):
                    sync_status(mod, it)
                    print("SYNCED", asset_id(mod, it))
        return
    # the data file always covers every race and every item
    rows_text = []
    for r, mod in rs.items():
        for it in mod.ITEMS.values():
            built = construct(mod, it) if it.build else None
            rows_text.append(piece_text(mod, it, built)[0])
    write_data(rows_text)
    if "--data" in argv:
        print("DATA written", DATA)
        return
    failed = []
    for r, mod in rs.items():
        if only_race and r != only_race:
            continue
        for it in mod.ITEMS.values():
            if it.asset or (only and it.name not in only):
                continue
            try:
                text, dims, tris, per = build(mod, it, "--replace" in argv)
            except SystemExit as e:
                failed.append(f"{it.name}: {e}")
                continue
            sidecar(mod, it)
            print("RACEPROP", asset_id(mod, it), tris, dims, per)
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
