"""One ready-made full-colour Robelior figure (default: human man, blue/gold lion knight) as one GLB + JSON for Roblox Studio tests
and a character-selection ViewportFrame.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_robelior_figure.py -- [--race human] [--out DIR] [--preview DIR] [--version vN] [--res N] [--samples N]

Reuses export_robelior_kit.py (bake_kit, GLB writer/checker, read_glb) and robelior_human.py read-only; nothing of them is run as main and nothing
is written to the repository. Figure = body + smirk face + ears + tousled brown hair, no beard, the full knight_lion outfit. Colour: per vertex
stored colour x tint (skin tone, hair colour), written as sRGB numbers into the EldoriaBake attribute (exported as COLOR_0); MeshPart.Color is white.
Geometry: one mesh per R15 part named after it (a part over the triangle budget is split as <Part>__2, <Part>__3, ...). Output files are created
exclusively (an existing file aborts the run). Other races: add an entry to RACES (builder, fit, tone, hair, face); not imported here on purpose.
"""
import argparse
import json
import math
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_hero as eh  # noqa: E402
import export_robelior_kit as K  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_lib as T  # noqa: E402
from export_lowpoly_kit import linear, read_glb  # noqa: E402
from lowpoly_body import RIG  # noqa: E402

STUD = eh.STUD
DATE = "20261227"
SPLIT_AT = 19000          # triangles per mesh before the next <Part>__N starts (hard limit below 20,000)
HARD_LIMIT = 19999
DEFAULT_OUT = Path.home() / "Documents" / "EldoriaUpload"
DEFAULT_PREVIEW = Path(tempfile.gettempdir()) / "eldoria-robelior-figure"


def human():
    """Everything race-specific for the human man in one place; an elf/dwarf/orc entry fills the same keys."""
    return {
        "id": "human_m", "label": "Robelior human (man), blue/gold lion knight", "module": R, "fit": "human", "tone": "human_light",
        "hair": "human_m_tousled", "face": "human_m_smirk", "beard": None, "ears": ("ears", "standard"),
        "builders": (R.build_base, R.build_knight),
        "knight": K.KNIGHT_OPTIONS,
        "colours": {"UpperTorso": ("outfit", R.BLUE), "LeftFoot": ("footwear", R.BOOT)},
    }


RACES = {"human": human}


def wanted(row, cfg):
    slot, option = row[0], row[1]
    if slot == "body":
        return True
    if slot == "face":
        return option == cfg["face"]
    if slot == "ears":
        return (slot, option) == cfg["ears"]
    if slot == "hairstyle":
        return option == cfg["hair"]
    if slot == "beard":
        return cfg["beard"] is not None and option == cfg["beard"]
    return option in cfg["knight"]


def tint_mult(key, cfg):
    kind = key[3]
    if kind == "skin":
        return np.array(cfg["module"].FIT["skin"]["tones"][cfg["tone"]]["skin"], float) / 255
    if kind == "hair":
        return np.array(T.rgb(cfg["module"].HAIRS[key[1]][2]), float)
    return np.ones(3)


def final_colour(m, cfg):
    """sRGB number per vertex: stored colour x tint (what a white MeshPart.Color then shows)."""
    return np.clip(K.stored_colour(m) * tint_mult(m["key"], cfg), 0, 1)


def merge(meshes, cfg):
    """R15 part -> list of mesh dicts (v studs Blender axes, f, loops, c); parts over SPLIT_AT triangles are cut in chunks."""
    by_part = {}
    for n in sorted(meshes):
        by_part.setdefault(meshes[n]["key"][2], []).append(meshes[n])
    out = {}
    for part in eh.PARTS:
        group = by_part.get(part, [])
        if not group:
            continue
        v, f, loops, c, off = [], [], [], [], 0
        for m in group:
            v.append(m["v"])
            c.append(final_colour(m, cfg))
            f.append(m["f"] + off)
            loops.append(np.asarray(m["loops"]))
            off += len(m["v"])
        v, c, f, loops = np.vstack(v), np.vstack(c), np.vstack(f), np.vstack(loops)
        assert len(loops) == 3 * len(f), (part, "normals do not match corners")
        n_chunks = max(1, math.ceil(len(f) / SPLIT_AT))
        step = math.ceil(len(f) / n_chunks)
        for i in range(n_chunks):
            sel = slice(i * step, min(len(f), (i + 1) * step))
            idx, inv = np.unique(f[sel], return_inverse=True)
            name = part if i == 0 else f"{part}__{i + 1}"
            out[name] = dict(part=part, v=v[idx], c=c[idx], f=inv.reshape(-1, 3), loops=loops[sel.start * 3:sel.stop * 3])
    return out


def make_object(name, m):
    me = bpy.data.meshes.new(name)
    me.from_pydata((m["v"] * STUD).tolist(), [], m["f"].tolist())
    me.polygons.foreach_set("use_smooth", np.ones(len(m["f"]), bool))
    me.normals_split_custom_set(m["loops"].tolist())
    col = np.ones((m["f"].size, 4), np.float32)
    col[:, :3] = m["c"][m["f"].reshape(-1)]
    me.color_attributes.new(eh.ATTR, "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    assert o.name == name, (name, "object name taken")
    me.calc_loop_triangles()
    return o


def preview_object(name, m, mat):
    """Same geometry, colour as linear numbers in 'Color' for the render material (preview only)."""
    me = bpy.data.meshes.new("view | " + name)
    me.from_pydata((m["v"] * STUD).tolist(), [], m["f"].tolist())
    me.polygons.foreach_set("use_smooth", np.ones(len(m["f"]), bool))
    me.normals_split_custom_set(m["loops"].tolist())
    lin = np.vectorize(linear)(m["c"])
    col = np.ones((m["f"].size, 4), np.float32)
    col[:, :3] = lin[m["f"].reshape(-1)]
    me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
    me.materials.append(mat)
    o = bpy.data.objects.new("view | " + name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def rob(p):
    """Blender studs (x, y, z up, front -y) -> Roblox axes (X = -x, Y up, Z = y, front -Z)."""
    return [round(float(-p[0]), 4), round(float(p[2]), 4), round(float(p[1]), 4)]


def nearest_gap(a, b):
    """For each row of a the distance to the closest row of b."""
    out = np.empty(len(a))
    for i in range(0, len(a), 512):
        out[i:i + 512] = np.sqrt(((a[i:i + 512, None, :] - b[None, :, :]) ** 2).sum(2)).min(1)
    return out


def verify_glb(path, merged, cfg, report):
    """Read the written file back (not a Blender re-import: that would read COLOR_0 as linear)."""
    stored = read_glb(path)
    assert set(stored) == set(merged), (sorted(set(stored) ^ set(merged)), "mesh names differ")
    for name, (pos, col) in stored.items():
        m = merged[name]
        pos, col = np.array(pos), np.array(col)
        assert col.min() >= 0 and col.max() <= 1, (name, "colour out of range")
        size = (pos.max(0) - pos.min(0)) / STUD                       # glTF x, y (up), z
        want = (m["v"].max(0) - m["v"].min(0))[[0, 2, 1]]
        assert np.abs(size - want).max() < .002, (name, size, want)
        have = np.unique(np.round(col[:, :3], 4), axis=0)
        exp = np.unique(np.round(m["c"], 4), axis=0)
        assert nearest_gap(have, exp).max() < .004, (name, "stored colour differs from stored colour x tint")
        assert nearest_gap(exp, have).max() < .004, (name, "a colour is missing in the file")
    for part, (slot, hexc) in cfg["colours"].items():
        want = np.array([int(hexc[i:i + 2], 16) / 255 for i in (1, 3, 5)])
        col = np.array(stored[part][1])[:, :3]
        gap = np.abs(col - want).max(1).min()
        assert gap < .03, (part, hexc, "colour not found as sRGB", gap)
        report.append(f"COLOUR {part}: {slot} {hexc} found as sRGB (gap {gap:.4f})")
    # front = +Z: the boot toe reaches further forward than the heel from the foot centroid
    pos = np.array(stored["LeftFoot"][0])
    assert pos[:, 2].max() - pos[:, 2].mean() > pos[:, 2].mean() - pos[:, 2].min(), "front is not +Z (foot)"
    report.append("FRONT: boot toe points to +Z in the file")


def table_of(merged, rig, floor):
    rows = {}
    for name, m in merged.items():
        mn, mx = m["v"].min(0), m["v"].max(0)
        c = (mn + mx) / 2
        pc = np.array(rig.centre[m["part"]][:]) - np.array([0, 0, floor])
        rows[name] = {
            "part": m["part"], "triangles": int(len(m["f"])),
            "sizeStuds": [round(float(q), 4) for q in (mx - mn)[[0, 2, 1]]],
            "centreStuds": rob(c), "offsetFromPartCentreStuds": [round(a - b, 4) for a, b in zip(rob(c), rob(pc))],
        }
    return rows


def render(merged, top, out, res, samples):
    out.mkdir(parents=True, exist_ok=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    objs = [preview_object(n, m, mat) for n, m in merged.items()]
    height = top * STUD
    views = {"front": (0, 5), "side": (90, 5), "back": (180, 5), "three-quarter": (-36, 8)}
    for v, (az, el) in views.items():
        lb.shot(cam, tt, out / f"{v}.png", (0, 0, height * .5), (height + .12) * 3.05, az, el, 85, (int(res * .84), res))
    for o in objs:
        bpy.data.meshes.remove(o.data)
    imgs = []
    for v in views:
        im = bpy.data.images.load(str(out / f"{v}.png"))
        imgs.append(np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)[:, :, :3])
    full = np.concatenate(imgs, 1)
    rgba = np.ones((full.shape[0], full.shape[1], 4), np.float32)
    rgba[..., :3] = full
    img = bpy.data.images.new("combined", full.shape[1], full.shape[0])
    img.pixels.foreach_set(rgba.reshape(-1))
    img.filepath_raw = str(out / "preview.png")
    img.file_format = "PNG"
    img.save()


def main():
    ap = argparse.ArgumentParser(prog="export_robelior_figure.py")
    ap.add_argument("--race", default="human", choices=sorted(RACES))
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--preview", default=str(DEFAULT_PREVIEW))
    ap.add_argument("--name", help="full file stem, replaces the default one")
    ap.add_argument("--version", default="v4", help="version tag in the default file stem")
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=48)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    cfg = RACES[a.race]()
    stem = a.name or f"robelior_figure_{cfg['id']}-{a.version}-{DATE}"
    out = Path(a.out).resolve()
    glb_path, json_path = out / f"{stem}.glb", out / f"{stem}.json"
    for p in (glb_path, json_path):
        assert not p.exists(), f"{p} exists already; this tool never overwrites"
    bpy.ops.wm.read_factory_settings(use_empty=True)
    base, rig = R.base_rig(), R.Rig(R.fit_scales(cfg["fit"]))
    f = R.Frame(base, rig)
    meshes = {}
    for build in cfg["builders"]:
        kit = build(f)
        kit.rows = {k: v for k, v in kit.rows.items() if wanted(k, cfg)}
        for n, m in K.bake_kit(kit, base, rig).items():
            assert n not in meshes, n
            meshes[n] = m
    report = [f"SELECTED {len(meshes)} baked groups"]
    allv = np.vstack([m["v"] for m in meshes.values()])
    floor = float(allv[:, 2].min())
    for m in meshes.values():
        m["v"] = m["v"] - np.array([0, 0, floor])
    merged = merge(meshes, cfg)
    over = {n: len(m["f"]) for n, m in merged.items() if len(m["f"]) > HARD_LIMIT}
    assert not over, over
    top = float(max(m["v"][:, 2].max() for m in merged.values()))

    tmp = Path(tempfile.mkdtemp(prefix="figure-"))
    objs = {n: make_object(n, m) for n, m in merged.items()}
    tmp_glb = tmp / "figure.glb"
    eh.write_glb(tmp_glb, list(objs.values()))
    size, worst, tris = eh.check_glb(tmp_glb, {n: len(o.data.loop_triangles) for n, o in objs.items()})
    for o in objs.values():
        bpy.data.meshes.remove(o.data)
    verify_glb(tmp_glb, merged, cfg, report)

    root = rig.centre["LowerTorso"].z + eh.mul(RIG["parts"]["LowerTorso"]["attachments"]["RootRigAttachment"][:3], rig.s["LowerTorso"])[1] - floor
    head_top = rig.centre["Head"].z + rig.size("Head")[1] / 2 - floor
    rows = table_of(merged, rig, floor)
    doc = {
        "id": stem, "race": cfg["id"], "label": cfg["label"], "glb": glb_path.name,
        "contents": "base body, smirk face, standard ears, tousled brown hair, no beard, knight_lion outfit (outfit, legs, belt, shoulders, bracers, gloves, shins, footwear, cape)",
        "units": "studs unless named otherwise; Roblox axes (X wide with character-left = -X, Y up, Z depth, front -Z) in figure space: X=0 and Z=0 on the body axis, Y=0 on the floor (lowest vertex)",
        "glbAxes": "glTF Y up, metres (1 stud = 0.28 m), front +Z, rest pose, nodes at identity, vertex positions already in figure space",
        "frontAxis": "+Z in the GLB (glTF); -Z in Roblox after the importer/Studio turns it: derive the turn from the measured result",
        "scaleNote": "Roblox importers may scale the file by about 1/3.57 (1/0.28): Studio must not assume the scale, measure the imported size and derive scale and turn from it (compare with meshes[*].sizeStuds, and heightStuds)",
        "colour": "COLOR_0 holds sRGB numbers: stored colour x tint, skin tone " + cfg["tone"] + ", hair " + cfg["hair"] + "; MeshPart.Color stays white. Verified numerically from the file, not with a Blender re-import (which reads COLOR_0 as linear).",
        "heightStuds": round(top, 4), "bodyHeightStuds": round(float(head_top), 4), "hipHeightStuds": round(float(root), 4),
        "hipHeightNote": "Root joint height above the floor (lowest boot vertex)",
        "fitScales": {cfg["fit"]: {k: list(v) for k, v in R.fit_scales(cfg["fit"]).items()}},
        "r15PartSizesStuds": {p: [round(float(q), 4) for q in rig.size(p)] for p in eh.PARTS},
        "r15PartCentresStuds": {p: rob(np.array(rig.centre[p][:]) - np.array([0, 0, floor])) for p in eh.PARTS},
        "triangles": sum(r["triangles"] for r in rows.values()), "meshCount": len(rows), "fileBytes": size,
        "meshes": rows,
    }
    out.mkdir(parents=True, exist_ok=True)
    with open(glb_path, "xb") as fh:
        fh.write(tmp_glb.read_bytes())
    with open(json_path, "x", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(doc, indent=1) + "\n")
    report.append(f"WROTE {glb_path} ({size} bytes) and {json_path}")
    report.append(f"MESHES {len(rows)}, triangles {doc['triangles']}, max {tris} ({worst}), height {top:.3f} studs (body {head_top:.3f}), hip {root:.3f}")
    report.append("TRIANGLES " + ", ".join(f"{n} {r['triangles']}" for n, r in rows.items()))
    render(merged, top, Path(a.preview).resolve(), a.res, a.samples)
    report.append(f"PREVIEWS in {Path(a.preview).resolve()}")
    print("\n".join(report))


if __name__ == "__main__":
    main()
