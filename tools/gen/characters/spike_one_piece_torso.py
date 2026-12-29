"""THROWAWAY SPIKE: one-piece torso (garment over UpperTorso+LowerTorso) per race, reusing export_robelior_race_figure.

  mise exec -- blender --background --factory-startup --python tools/gen/characters/spike_one_piece_torso.py -- --race dwarf|orc|elf --out DIR

Writes spike_onepiece_<race>-20261228.glb/.json (new files only) with the meshes garment_onepiece, body_torso_onepiece, body_UpperTorso,
body_LowerTorso, plus front/side preview PNGs. Garment = every torso-hosted mesh whose generator slot is not "body"; body = slot "body".
"""
import argparse
import json
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_hero as eh  # noqa: E402
import export_robelior_figure as F  # noqa: E402
import export_robelior_race_figure as X  # noqa: E402
import lowpoly_build as lb  # noqa: E402
from export_lowpoly_kit import read_glb  # noqa: E402

STUD = eh.STUD
TORSO = ("UpperTorso", "LowerTorso")
GROUPS = ("garment_onepiece", "body_torso_onepiece", "body_UpperTorso", "body_LowerTorso")


def classify(baked):
    """group name -> {mesh name: mesh}; plus the decision list for the report."""
    out = {g: {} for g in GROUPS}
    log = []
    for n, m in sorted(baked.items()):
        slot, option, part, kind = m["key"]
        if part not in TORSO:
            continue
        if slot == "body":
            out["body_torso_onepiece"][n] = dict(m, key=(slot, option, "body_torso_onepiece", kind))
            out[f"body_{part}"][n] = dict(m, key=(slot, option, f"body_{part}", kind))
            log.append(f"BODY    {n} slot={slot} part={part} tris={len(m['f'])}")
        else:
            out["garment_onepiece"][n] = dict(m, key=(slot, option, "garment_onepiece", kind))
            log.append(f"GARMENT {n} slot={slot} part={part} tris={len(m['f'])}")
    return out, log


def rows_of(merged, rig, floor):
    rows = {}
    for name, m in merged.items():
        mn, mx = m["v"].min(0), m["v"].max(0)
        centre = F.rob((mn + mx) / 2)
        pc = {p: F.rob(np.array(rig.centre[p][:]) - np.array([0, 0, floor])) for p in TORSO}
        off = {p: [round(a - b, 4) for a, b in zip(centre, pc[p])] for p in TORSO}
        one = m["part"].endswith("onepiece")
        host = "+".join(TORSO) if one else m["part"].split("_", 1)[1]
        rows[name] = {
            "hostPart": host, "triangles": int(len(m["f"])),
            "sizeStuds": [round(float(q), 4) for q in (mx - mn)[[0, 2, 1]]], "centreStuds": centre,
            "offsetFromUpperTorsoCentreStuds": off["UpperTorso"], "offsetFromLowerTorsoCentreStuds": off["LowerTorso"],
            **({} if one else {"offsetFromPartCentreStuds": off[host]}),
        }
    return rows


def preview(merged, rig, floor, outdir, stem, res, samples):
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    show = {n: m for n, m in merged.items() if m["part"] in ("garment_onepiece", "body_torso_onepiece")}
    objs = [F.preview_object(n, m, mat) for n, m in show.items()]
    allv = np.vstack([m["v"] for m in show.values()])
    mn, mx = allv.min(0) * STUD, allv.max(0) * STUD
    ctr = tuple((mn + mx) / 2)
    ext = float((mx - mn).max())
    for v, az in (("front", 0), ("side", 90)):
        path = outdir / f"{stem}_{v}.png"
        assert not path.exists(), path
        lb.shot(cam, tt, path, ctr, (ext + .1) * 3.0, az, 5, 85, (int(res * .84), res))
    for o in objs:
        bpy.data.meshes.remove(o.data)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--race", required=True, choices=sorted(X.RACES))
    ap.add_argument("--out", required=True)
    ap.add_argument("--res", type=int, default=700)
    ap.add_argument("--samples", type=int, default=24)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    stem = f"spike_onepiece_{a.race}-{X.DATE}"
    glb, js = out / f"{stem}.glb", out / f"{stem}.json"
    for p in (glb, js):
        assert not p.exists(), f"{p} exists; never overwrite"
    bpy.ops.wm.read_factory_settings(use_empty=True)
    q = X.RACES[a.race]()
    ref = lambda slot, option: (X.T.rgb(q["hairs"][option][2]),) * 2  # noqa: E731
    baked = X.bake_colours(X.pick(q["meshes"], q["look"], q["worn"]), q["skin"], ref)
    floor = float(min(m["v"][:, 2].min() for m in baked.values()))      # same floor as the full figure
    groups, log = classify(baked)
    merged = {}
    keep = eh.PARTS
    try:
        eh.PARTS = list(GROUPS)                                        # F.merge walks eh.PARTS; our groups are the "parts"
        for g in GROUPS:
            if not groups[g]:
                log.append(f"EMPTY   {g}")
                continue
            sub = {n: dict(m, v=m["v"] - np.array([0, 0, floor])) for n, m in groups[g].items()}
            merged.update(F.merge(sub, None))
    finally:
        eh.PARTS = keep
    assert max(len(m["f"]) for m in merged.values()) <= F.HARD_LIMIT
    with tempfile.TemporaryDirectory(prefix="spike-") as tmp:
        tmp_glb = Path(tmp) / "s.glb"
        objs = {n: F.make_object(n, m) for n, m in merged.items()}
        eh.write_glb(tmp_glb, list(objs.values()))
        size, worst, tris = eh.check_glb(tmp_glb, {n: len(o.data.loop_triangles) for n, o in objs.items()})
        for o in objs.values():
            bpy.data.meshes.remove(o.data)
        stored = read_glb(tmp_glb)
        assert set(stored) == set(merged), sorted(set(stored) ^ set(merged))
        for n, (pos, col) in stored.items():
            want = merged[n]["v"][:, [0, 2, 1]] * [1, 1, -1] * STUD
            pos = np.array(pos)
            assert max(np.abs(pos.min(0) - want.min(0)).max(), np.abs(pos.max(0) - want.max(0)).max()) < .0005, n
        data = tmp_glb.read_bytes()
    rows = rows_of(merged, q["rig"], floor)
    doc = {
        "id": stem, "race": f"{a.race}_m", "glb": glb.name, "spike": True,
        "units": "studs; Roblox axes (X wide, character-left = -X, Y up, Z depth) in figure space, Y=0 on the floor of the full figure; same convention as the race figure JSON",
        "glbAxes": "glTF Y up, metres (1 stud = 0.28 m), front +Z, vertex positions in figure space (same floor as robelior_figure_<race>)",
        "separation": log, "triangles": sum(r["triangles"] for r in rows.values()), "meshCount": len(rows), "fileBytes": size, "meshes": rows,
    }
    with open(glb, "xb") as fh:
        fh.write(data)
    with open(js, "x", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(doc, indent=1) + "\n")
    preview(merged, q["rig"], floor, out, stem, a.res, a.samples)
    print("\n".join(log))
    for n, r in rows.items():
        print(f"MESH {n}: host {r['hostPart']}, tris {r['triangles']}, size {r['sizeStuds']}")
    print(f"SPIKE {stem}: meshes {len(rows)}, triangles {doc['triangles']}, {size} bytes")


if __name__ == "__main__":
    main()
