"""One ready-made full-colour Robelior figure for the elf, dwarf or orc man as one GLB + JSON (Roblox Studio tests, character selection).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_robelior_race_figure.py -- --race elf|dwarf|orc --out DIR [--preview DIR] [--version vN] [--date YYYYMMDD] [--without-cape] [--res N] [--samples N]
  ... export_robelior_race_figure.py -- --check SHEET.png FILE.glb [FILE.glb ...]

Same conventions as export_robelior_figure.py, whose merge, checks and render are reused read-only: one mesh per R15 part named after it (a part over
the triangle budget continues as <Part>__2, ...), COLOR_0 = sRGB numbers of stored colour x tint, MeshPart.Color stays white, front +Z.
The look is the default look of the race draft (robelior_elf / robelior_dwarf / robelior_orc), one face, hair and beard each.
--without-cape leaves out every mesh of slot "cape" (UpperTorso and LowerTorso): the cape is then the skinned mesh of export_robelior_cloak.py.
One race per Blender process: importing or building a draft changes shared module globals (tints, occlusion, hair palettes).
--check imports finished GLBs again, compares them with their JSON and renders all of them, at one scale, into one picture.
Output files are created exclusively (an existing file aborts the run). export_robelior_bandit_figure.py uses finish() and bake_colours() too.
"""
import argparse
import importlib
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
import export_robelior_kit as K  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_lib as T  # noqa: E402
from export_lowpoly_kit import read_glb  # noqa: E402
from lowpoly_body import RIG  # noqa: E402

STUD = eh.STUD
DATE = "20261228"
MAX_BYTES = 20_000_000
PREVIEWS = Path(__file__).resolve().parents[3] / "assets" / "previews"


# ---------------------------------------------------------------- races: module -> rig, baked meshes and the default look
def elf():
    E = importlib.import_module("robelior_elf")
    R.HAIRS.update(E.HAIRS)
    base, rig = R.base_rig(), R.Rig(E.elf_scales())
    E.set_head_fit(base, rig)
    meshes = K.bake_kit(E.build_kit(R.Frame(base)), base, rig)
    look = {"face": "elf_m_calm", "ears": "elf_long", "hairstyle": "elf_m_cream_long", "headgear": "laurel_circlet"}
    return dict(rig=rig, meshes=meshes, look=look, worn=set(E.WORN_OPTIONS), skin=E.ELF_TONE["skin"], hairs=E.HAIRS,
                colours={"UpperTorso": ("outfit", E.GREEN), "LeftFoot": ("footwear", E.BOOT)}, label="Robelior elf (man), green ranger")


def dwarf():
    D = importlib.import_module("robelior_dwarf")
    rig, meshes, *_ = D.build()
    look = {"face": "dwarf_m_stern", "ears": "standard", "hairstyle": "dwarf_m_back_braid_red", "beard": "dwarf_m_three_braids_red", "headgear": D.HELM}
    worn = {D.OUTFIT, D.LEGS, D.BELT, D.SHOULDERS, D.BRACERS, D.GLOVES, D.SHINS, D.FOOT}
    return dict(rig=rig, meshes=meshes, look=look, worn=worn, skin=D.SKINRGB, hairs=D.PAL, extra={"neckDropStuds": D.HEAD_DROP},
                colours={"UpperTorso": ("outfit", D.LEATHER)}, label="Robelior dwarf (man), rune leather and steel plate")


def orc():
    O = importlib.import_module("robelior_orc")
    rig, meshes = O.build_meshes()
    look = {"face": "orc_m_angry", "ears": "orc_pointed", "hairstyle": "orc_m_topknot"}
    return dict(rig=rig, meshes=meshes, look=look, worn=set(O.OUTFIT_OPTS), skin=O.ORC_SKIN, hairs=O.HAIRS,
                colours={"LeftHand": ("skin", "#%02x%02x%02x" % O.ORC_SKIN)}, label="Robelior orc (man), spiked fur harness")


RACES = {"elf": elf, "dwarf": dwarf, "orc": orc}
LOOK_SLOTS = ("face", "ears", "hairstyle", "beard", "headgear")


def pick(meshes, look, worn):
    """Body, the options of the look and the worn clothes; every wanted option must exist."""
    out = {n: m for n, m in meshes.items() if m["key"][0] == "body" or look.get(m["key"][0]) == m["key"][1]
           or (m["key"][0] not in LOOK_SLOTS and m["key"][1] in worn)}
    have = {m["key"][1] for m in out.values()}
    missing = (set(look.values()) | set(worn)) - have
    assert not missing, ("options not built", sorted(missing))
    return out


def without_cape(meshes):
    out = {n: m for n, m in meshes.items() if m["key"][0] != "cape"}
    assert len(out) < len(meshes), "this figure has no cape"
    return out


# ---------------------------------------------------------------- shared with the bandit exporter
def bake_colours(meshes, skin_rgb, hair_of):
    """Multiply the tints into the vertex colours (sRGB numbers). hair_of(slot, option) -> (reference tint the mesh is a ratio to, wanted colour)."""
    out = {}
    for n, m in meshes.items():
        slot, option, part, kind = m["key"]
        c = m["c"]
        if kind == "skin":
            c = np.minimum(c / K.NEUTRAL, 1) * np.array(skin_rgb, float) / 255
        elif kind == "hair":
            ref, want = hair_of(slot, option)
            c = np.minimum(c / np.array(ref, float), 1) * np.array(want, float)
        out[n] = dict(m, c=np.clip(c, 0, 1), key=(slot, option, part, "fixed"))      # "fixed": F.merge must not tint it a second time
    return out


def verify(path, merged, colours, rig, report):
    """Read the written file back as numbers. Like F.verify_glb, but the front is judged against the ankle joint: F.verify_glb uses the mean of the foot
    vertices, which moves to the toe where a boot carries its detail there (dwarf caps, orc fur)."""
    stored = read_glb(path)
    assert set(stored) == set(merged), (sorted(set(stored) ^ set(merged)), "mesh names differ")
    stored = {n: (np.array(pos), np.array(col)[:, :3]) for n, (pos, col) in stored.items()}
    for n, (pos, col) in stored.items():
        want = merged[n]["v"][:, [0, 2, 1]] * [1, 1, -1] * STUD                    # Blender z up, front -y -> glTF y up, front +z
        assert max(np.abs(pos.min(0) - want.min(0)).max(), np.abs(pos.max(0) - want.max(0)).max()) < .0005, (n, "position, size or direction differs")
        assert col.min() >= 0 and col.max() <= 1, (n, "colour out of range")
        have, exp = (np.unique(np.round(c, 4), axis=0) for c in (col, merged[n]["c"]))
        assert max(F.nearest_gap(have, exp).max(), F.nearest_gap(exp, have).max()) < .004, (n, "stored colour differs from stored colour x tint")
    for part, (slot, hexc) in colours.items():
        gap = np.abs(stored[part][1] - T.rgb(hexc)).max(1).min()
        assert gap < .03, (part, hexc, "colour not found as sRGB", gap)
        report.append(f"COLOUR {part}: {slot} {hexc} found as sRGB (gap {gap:.4f})")
    for part in ("LeftFoot", "RightFoot"):
        z, ankle = stored[part][0][:, 2] / STUD, -rig.pivot[part].y
        toe, heel = z.max() - ankle, ankle - z.min()
        assert toe > heel + .1, (part, toe, heel, "front is not +Z")
        report.append(f"FRONT {part}: toe {toe:.2f} studs towards +Z of the ankle joint, heel {heel:.2f} behind it")


def finish(stem, race, label, contents, rig, meshes, colours, out, preview, res, samples, extra=None):
    """Merge per R15 part, write and check <stem>.glb and <stem>.json, render the previews. meshes: colours already final (bake_colours)."""
    out = Path(out).resolve()
    glb, js = out / f"{stem}.glb", out / f"{stem}.json"
    for p in (glb, js):
        assert not p.exists(), f"{p} exists already; this tool never overwrites"
    floor = float(min(m["v"][:, 2].min() for m in meshes.values()))
    merged = F.merge({n: dict(m, v=m["v"] - np.array([0, 0, floor])) for n, m in meshes.items()}, None)
    assert {m["part"] for m in merged.values()} == set(eh.PARTS), "an R15 part has no mesh"
    assert max(len(m["f"]) for m in merged.values()) <= F.HARD_LIMIT
    top = float(max(m["v"][:, 2].max() for m in merged.values()))
    report = []
    with tempfile.TemporaryDirectory(prefix="figure-") as tmp:
        tmp_glb = Path(tmp) / "figure.glb"
        objs = {n: F.make_object(n, m) for n, m in merged.items()}
        eh.write_glb(tmp_glb, list(objs.values()))
        size, worst, tris = eh.check_glb(tmp_glb, {n: len(o.data.loop_triangles) for n, o in objs.items()})
        for o in objs.values():
            bpy.data.meshes.remove(o.data)
        verify(tmp_glb, merged, colours, rig, report)
        data = tmp_glb.read_bytes()
    assert len(data) <= MAX_BYTES, (stem, len(data), "file too large")
    root = rig.centre["LowerTorso"].z + eh.mul(RIG["parts"]["LowerTorso"]["attachments"]["RootRigAttachment"][:3], rig.s["LowerTorso"])[1] - floor
    head_top = rig.centre["Head"].z + rig.size("Head")[1] / 2 - floor
    rows = F.table_of(merged, rig, floor)
    doc = {
        "id": stem, "race": race, "label": label, "glb": glb.name, "contents": contents,
        "units": "studs unless named otherwise; Roblox axes (X wide with character-left = -X, Y up, Z depth, front -Z) in figure space: X=0 and Z=0 on the body axis, Y=0 on the floor (lowest vertex)",
        "glbAxes": "glTF Y up, metres (1 stud = 0.28 m), front +Z, rest pose, nodes at identity, vertex positions already in figure space",
        "frontAxis": "+Z in the GLB (glTF); -Z in Roblox after the importer/Studio turns it: derive the turn from the measured result",
        "scaleNote": "Roblox importers may scale the file by about 1/3.57 (1/0.28): measure the imported size and derive scale and turn from it (compare with meshes[*].sizeStuds and heightStuds)",
        "colour": "COLOR_0 holds sRGB numbers: stored colour x tint (skin and hair included); MeshPart.Color stays white",
        "heightStuds": round(top, 4), "bodyHeightStuds": round(float(head_top), 4), "hipHeightStuds": round(float(root), 4),
        "hipHeightNote": "Root joint height above the floor (lowest boot vertex)", **(extra or {}),
        "partScales": {p: [round(float(q), 4) for q in rig.s[p]] for p in eh.PARTS},
        "r15PartSizesStuds": {p: [round(float(q), 4) for q in rig.size(p)] for p in eh.PARTS},
        "r15PartCentresStuds": {p: F.rob(np.array(rig.centre[p][:]) - np.array([0, 0, floor])) for p in eh.PARTS},
        "triangles": sum(r["triangles"] for r in rows.values()), "meshCount": len(rows), "fileBytes": size, "meshes": rows,
    }
    out.mkdir(parents=True, exist_ok=True)
    with open(glb, "xb") as fh:
        fh.write(data)
    with open(js, "x", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(doc, indent=1) + "\n")
    F.render(merged, top, Path(preview).resolve(), res, samples)
    print("\n".join(report))
    print(f"FIGURE {stem}: meshes {len(rows)}, triangles {doc['triangles']}, max {tris} ({worst}), {size} bytes, height {top:.3f} studs, hip {root:.3f}")


# ---------------------------------------------------------------- re-import check
def check(sheet, files, res=620, samples=32, cols=5):
    """Import every GLB, compare it with its JSON and with the raw numbers in the file, render it three-quarter; all figures at the same scale."""
    cells = []
    for path in map(Path, files):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        doc = json.loads(path.with_suffix(".json").read_text(encoding="utf-8"))
        raw = read_glb(path)
        bpy.ops.import_scene.gltf(filepath=str(path))
        objs = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
        assert set(objs) == set(doc["meshes"]), (path.name, sorted(set(objs) ^ set(doc["meshes"])))
        mat, tris, low, high = lb.material(), 0, 9.0, -9.0
        for n, o in objs.items():
            me = o.data
            me.calc_loop_triangles()
            assert len(me.loop_triangles) == doc["meshes"][n]["triangles"], (path.name, n, "triangle count")
            tris += len(me.loop_triangles)
            v = K.world_points(o)
            size = (v.max(0) - v.min(0))[[0, 2, 1]] / STUD
            assert np.abs(size - doc["meshes"][n]["sizeStuds"]).max() < .003, (path.name, n, size)
            assert np.abs(np.array(F.rob((v.max(0) + v.min(0)) / 2 / STUD)) - doc["meshes"][n]["centreStuds"]).max() < .003, (path.name, n, "position or direction")
            low, high = min(low, v[:, 2].min()), max(high, v[:, 2].max())
            assert len(me.color_attributes) == 1, (path.name, n, "colour layers")
            at = me.color_attributes[0]
            c = np.empty(len(at.data) * 4, np.float32)
            at.data.foreach_get("color", c)                                       # the importer keeps the file's numbers; they are sRGB, not linear
            c = c.reshape(-1, 4)
            want = np.array(raw[n][1])[:, :3]
            assert max(np.abs(c[:, :3].min(0) - want.min(0)).max(), np.abs(c[:, :3].max(0) - want.max(0)).max()) < .006, (path.name, n, "colours changed by the import")
            lin = np.ones_like(c)
            lin[:, :3] = np.where(c[:, :3] <= .04045, c[:, :3] / 12.92, ((c[:, :3] + .055) / 1.055) ** 2.4)
            domain = at.domain
            me.color_attributes.remove(at)
            me.color_attributes.new("Color", "FLOAT_COLOR", domain).data.foreach_set("color", lin.reshape(-1))
            me.materials.clear()
            me.materials.append(mat)
        assert abs(low) < .001 and abs(high / STUD - doc["heightStuds"]) < .003, (path.name, low, high)
        cam, tt = lb.stage(1, samples)
        with tempfile.TemporaryDirectory(prefix="check-") as tmp:
            png = Path(tmp) / "view.png"
            lb.shot(cam, tt, png, (0, 0, 1.0), 6.9, -36, 8, 85, (int(res * .84), res))
            im = bpy.data.images.load(str(png))
            cells.append(np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4))
        print(f"REIMPORT {path.name}: {len(objs)} meshes, {tris} triangles, positions, sizes, floor, height and colours match")
    cells += [np.ones_like(cells[0])] * (-len(cells) % cols if len(cells) > cols else 0)
    rows = [np.concatenate(cells[i:i + cols], 1) for i in range(0, len(cells), cols)]
    full = np.concatenate(rows[::-1], 0)                                          # image rows run bottom-up
    img = bpy.data.images.new("sheet", full.shape[1], full.shape[0])
    img.pixels.foreach_set(full.reshape(-1))
    img.filepath_raw, img.file_format = str(Path(sheet).resolve()), "PNG"
    img.save()


def main():
    ap = argparse.ArgumentParser(prog="export_robelior_race_figure.py")
    ap.add_argument("--race", choices=sorted(RACES))
    ap.add_argument("--out")
    ap.add_argument("--preview", help="default: assets/previews/characters-robelior-<race>-<version> (ignored by git)")
    ap.add_argument("--version", default="v1")
    ap.add_argument("--date", default=DATE, help="date in the file stem")
    ap.add_argument("--without-cape", action="store_true")
    ap.add_argument("--check", nargs="+", metavar=("SHEET.png", "FILE.glb"))
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if a.check:
        assert len(a.check) > 1, "--check needs a picture path and at least one GLB"
        return check(a.check[0], a.check[1:])
    if not (a.race and a.out):
        ap.error("--race and --out are needed")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    q = RACES[a.race]()
    ref = lambda slot, option: (T.rgb(q["hairs"][option][2]),) * 2  # noqa: E731  (every style keeps its own colour)
    meshes = bake_colours(pick(q["meshes"], q["look"], q["worn"]), q["skin"], ref)
    contents = "base body; " + ", ".join(f"{k} {v}" for k, v in q["look"].items()) + "; worn: " + ", ".join(sorted(q["worn"]))
    if a.without_cape:
        meshes = without_cape(meshes)
        contents += "; without the cape (separate skinned mesh, export_robelior_cloak.py)"
    finish(f"robelior_figure_{a.race}-{a.version}-{a.date}", f"{a.race}_m", q["label"], contents, q["rig"], meshes, q["colours"], a.out,
           a.preview or PREVIEWS / f"characters-robelior-{a.race}-{a.version}", a.res, a.samples, q.get("extra"))


if __name__ == "__main__":
    main()
