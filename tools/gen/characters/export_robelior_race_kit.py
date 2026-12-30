"""A Robelior race as a modular kit: body, faces, hair, beards and every garment as separate meshes, one GLB + JSON (now: orc).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_robelior_race_kit.py -- --race orc [--out DIR] [--tag vN-YYYYMMDD] [--figure FIGURE.glb]
    [--render DIR] [--res N] [--samples N]

The ready-made figure of the race (export_robelior_race_figure.py) is preset 1 of its kit: geometry, tints and default look come from the same
builder. Mesh names, bake, GLB writer and mesh rows are those of export_robelior_kit.py, the R15 body, grips and joints those of
export_race_figure_manifest.py, so a kit stands exactly like the figure. The JSON next to the GLB is the manifest (header of KitRules.luau)
without asset ids; its tracked copy in assets/characters/race-figures becomes the Luau module with export_race_kit_manifest.py.
Always checked: preset 1 has the triangles and, per body part, the bounds of the figure JSON in use (releases.json). --figure also compares
the two GLBs corner by corner: position, and stored colour x tint. Existing files are never overwritten.
Another race: an entry in KITS. One race per Blender process (importing a draft changes shared module globals).
"""
import argparse
import hashlib
import importlib
import json
import struct
import sys
from pathlib import Path

import bpy
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_hero as eh  # noqa: E402
import export_race_figure_manifest as M  # noqa: E402
import export_robelior_kit as K  # noqa: E402
import export_robelior_race_figure as XR  # noqa: E402
import kit_split as ks  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import toy_lib as T  # noqa: E402
from export_lowpoly_kit import read_glb  # noqa: E402

TAG = "v1-20261229"
WHITE = (255, 255, 255)
CLOTHES = ("outfit", "legs", "footwear", "shoulders", "belt", "bracers")
CHOSEN = ("face", "hairstyle", "beard", "headgear", *CLOTHES)          # the slots of KitRules.plan a race kit uses
VARIANTS = ("base", "shirt", "trousers", "shirt_trousers")            # the body is whole under every garment
NOTHING = {"none": "nothing"}
# race -> what the builder does not say: texts, the skin tones, the looks (hair: the style whose colour is worn). Look 1 is the ready-made figure.
KITS = {
    "orc": {
        "module": "robelior_orc", "label": "Robelior orc (man), modular", "ears": "orc_pointed",
        "options": {
            "face": {"orc_m_angry": "closed mouth, low brows, tusks", "orc_m_tusk_grin": "open grin with tusks, scar cut into the cheek",
                     "orc_m_warpaint": "red war paint, tusks"},
            "hairstyle": {"orc_m_topknot": "black topknot with a long tail", "orc_m_dreads": "long dreadlocks", "orc_m_mohawk": "mohawk", **NOTHING},
            "beard": {"orc_m_full_long": "long full beard", "orc_m_braided": "beard in three braids with rings", "orc_m_goatee": "goatee", **NOTHING},
            "headgear": NOTHING,
            "outfit": {"orc_harness": "leather harness with scarf, tabard and banner", "none": "nothing: the base body in underwear"},
            "legs": {"orc_leather": "dark trousers with fur thigh flaps", **NOTHING},
            "footwear": {"orc_fur_boots": "wrapped leather boots with steel caps", **NOTHING},
            "shoulders": {"orc_spiked_fur": "fur collar, spiked steel pauldron on the right, fur on the left", **NOTHING},
            "belt": {"orc_buckle": "studded belt with a gold buckle", **NOTHING},
            "bracers": {"orc_studded": "studded leather bracers with fur", **NOTHING},
        },
        "tones": {"orc_green": lambda O: O.ORC_SKIN},
        "looks": [("raider", "Raider", "orc_m_angry", "orc_m_topknot", "none"), ("brawler", "Brawler", "orc_m_tusk_grin", "orc_m_mohawk", "orc_m_braided"),
                  ("shaman", "Shaman", "orc_m_warpaint", "orc_m_dreads", "orc_m_full_long")],
    },
}


# ---------------------------------------------------------------- colours: ratios to a tint, as K.tint_of but with the palette of the race
def reference(key, hairs):
    slot, option, _part, kind = key
    if kind == "skin":
        return K.NEUTRAL
    return np.array(T.rgb(hairs[option][2])) if kind == "hair" and slot != "beard" else None


def stored(m, hairs):
    """The mesh as the GLB holds it; kind "fixed", so that the shared writer does not divide by a tint again."""
    t = reference(m["key"], hairs)
    return dict(m, c=np.clip(m["c"] if t is None else m["c"] / t, 0, 1), key=(*m["key"][:3], "fixed"))


def rgb255(hexc):
    return K.hex_rgb(T.rgb(hexc))


# ---------------------------------------------------------------- manifest
def manifest(race, q, data, glb_name):
    cfg, race_id = KITS[race], M.RACES[race]
    rig, meshes, hairs = q["rig"], q["meshes"], q["hairs"]
    rig_json, fit = (json.loads(p.read_text(encoding="utf-8")) for p in (M.RIG, M.FIT))
    body = M.body_of(data, rig_json, fit)
    M.check_joints(race, data, body)
    for p in eh.PARTS:
        assert M.close(rig.size(p), body[p][0]), (p, "the builder and the figure JSON have different part sizes")
    root = rig.centre["LowerTorso"].z + body["LowerTorso"][1]["RootRigAttachment"][1]
    hip = lambda slot, end: round(float(root - min(m["v"][:, 2].min() for m in meshes.values() if m["key"][0] == slot and m["key"][2].endswith(end))), 4)  # noqa: E731
    bare, booted = hip("body", "Foot"), hip("footwear", "Foot")
    assert abs(booted - data["hipHeightStuds"]) < 1e-3, ("hip height in boots", booted, data["hipHeightStuds"])
    of = lambda slot, option: sorted(n for n, m in meshes.items() if m["key"][:2] == (slot, option))  # noqa: E731
    body_meshes, slots = sorted(n for n, m in meshes.items() if m["key"][0] == "body"), {}
    used = set(body_meshes)
    first = {**dict(zip(CHOSEN[:3], cfg["looks"][0][2:5])), "headgear": "none", **{s: next(iter(cfg["options"][s])) for s in CLOTHES}}
    for slot in CHOSEN:
        options = {}
        for o, text in cfg["options"][slot].items():
            names = of(slot, o) + (of("ears", cfg["ears"]) if slot == "face" else [])
            assert bool(of(slot, o)) == (o != "none"), (slot, o, "option and meshes do not match")
            options[o] = {"description": text, "meshes": names}
            if slot == "outfit":
                options[o].update(hipHeight=bare, replacesBody=[])
            elif slot == "footwear" and o != "none":
                options[o]["hipHeight"] = booted
            used |= set(names)
        slots[slot] = {"default": first[slot], "order": list(options), "options": options}
    assert used == set(meshes), ("meshes without an option", sorted(set(meshes) - used))
    module = importlib.import_module(cfg["module"])
    # skinShade: part of the format, no Robelior mesh uses it
    tones = {t: {"skin": list(of_module(module)), "skinShade": [round(.8 * c) for c in of_module(module)]} for t, of_module in cfg["tones"].items()}
    looks = []
    for ident, name, face, hair, beard in cfg["looks"]:
        colour = rgb255(hairs[hair][2])
        looks.append({"id": f"{race_id}_{ident}", "name": name, **first, "face": face, "hairstyle": hair, "beard": beard,
                      "skinTone": next(iter(tones)), "hair": colour, "hairSide": colour})
    return {
        "race": race_id, "label": cfg["label"], "glb": glb_name,
        "body": {p: {"size": size, "attachments": attachments} for p, (size, attachments) in body.items()},
        "meshes": {n: K.part_info(rig, m, n) for n, m in meshes.items()},
        "bodyVariants": {v: body_meshes for v in VARIANTS}, "slots": slots, "skinTones": tones, "presets": looks,
    }


def plan(man, choice):
    """Worn mesh -> RGB tint, as KitRules.plan chooses them."""
    tints = {"skin": man["skinTones"][choice["skinTone"]]["skin"], "hair": choice["hair"]}
    names = list(man["bodyVariants"]["base"])
    for slot in CHOSEN:
        names += man["slots"][slot]["options"][choice[slot]]["meshes"]
    assert len(set(names)) == len(names), "a mesh is worn twice"
    return {n: tints.get(man["meshes"][n].get("tint"), WHITE) for n in names}


# ---------------------------------------------------------------- checks against the ready-made figure
def compare_json(man, data):
    """Preset 1 against the figure JSON: triangles and the union of bounds per body part (Head__2 is a second piece of Head)."""
    def union(rows):
        lo = np.min([np.array(o) - np.array(s) / 2 for o, s, _t in rows], 0)
        return np.r_[lo, np.max([np.array(o) + np.array(s) / 2 for o, s, _t in rows], 0)], sum(t for *_, t in rows)
    worn, worst, total = plan(man, man["presets"][0]), 0.0, 0
    for part in eh.PARTS:
        a, na = union([(r["offset"], r["size"], r["triangles"]) for r in (man["meshes"][n] for n in worn) if r["part"] == part])
        b, nb = union([(r["offsetFromPartCentreStuds"], r["sizeStuds"], r["triangles"]) for r in data["meshes"].values() if r["part"] == part])
        assert na == nb and np.abs(a - b).max() < 1e-3, (part, na, nb, a, b, "differs from the ready-made figure")
        worst, total = max(worst, float(np.abs(a - b).max())), total + na
    assert total == data["triangles"], total
    return f"FIGURE JSON {data['id']}: preset 1 has the same {total} triangles; bounds per part differ by {worst:.5f} studs at most"


def corners(path):
    """Mesh name -> (corners x 3 positions in studs, corners x 3 colours), in triangle order."""
    data = path.read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    g, blob, out = json.loads(data[20:20 + size]), data[28 + size:], {}
    points = read_glb(path)
    for node in g["nodes"]:
        a = g["accessors"][g["meshes"][node["mesh"]]["primitives"][0]["indices"]]
        start = g["bufferViews"][a["bufferView"]].get("byteOffset", 0) + a.get("byteOffset", 0)
        index = np.frombuffer(blob, {5123: "<u2", 5125: "<u4"}[a["componentType"]], a["count"], start)
        pos, col = points[node["name"]]
        out[node["name"]] = np.array(pos)[index] / K.STUD, np.array(col)[index, :3]
    return out


def compare_glb(man, kit_glb, figure_glb, data):
    """Every triangle corner of preset 1 in the two files: position, and stored colour x tint against the baked colour."""
    kit, figure, worn = corners(kit_glb), corners(figure_glb), plan(man, man["presets"][0])
    gaps = [0.0, 0.0, 0.0]
    for part in eh.PARTS:
        names = sorted(n for n in worn if man["meshes"][n]["part"] == part)
        chunks = M.chunk_keys(data["meshes"])
        a = [np.vstack([kit[n][0] for n in names]), np.vstack([kit[n][1] * np.array(worn[n]) / 255 for n in names])]
        b = [np.vstack([figure[n][i] for n in chunks if data["meshes"][n]["part"] == part]) for i in (0, 1)]
        assert a[0].shape == b[0].shape, (part, a[0].shape, b[0].shape)
        move, tone = np.abs(a[0] - b[0]).max(), np.abs(a[1] - b[1]).max(1)
        assert move < 2e-3, (part, move, "corner positions differ (or their order)")
        assert tone.max() < .012, (part, float(tone.max()), "stored colour x tint differs from the figure")
        gaps = [max(gaps[0], move), max(gaps[1], tone.max()), max(gaps[2], tone.mean())]
    return f"FIGURE GLB {figure_glb.name}: every corner at the same place (gap {gaps[0]:.5f} studs), stored colour x tint equal (largest gap {gaps[1]:.4f} of 1, largest mean of a part {gaps[2]:.4f})"


# ---------------------------------------------------------------- pictures
VIEWS = {"front": 0, "side": 90, "back": 180, "three-quarter": -36}


def tile(paths, cols, out):
    """Pictures of one size row by row into one PNG."""
    cells = []
    for p in paths:
        im = bpy.data.images.load(str(p))
        cells.append(np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4))
        bpy.data.images.remove(im)
    cells += [np.ones_like(cells[0])] * (-len(cells) % cols)
    full = np.concatenate([np.concatenate(cells[i:i + cols], 1) for i in range(0, len(cells), cols)][::-1], 0)
    im = bpy.data.images.new("sheet", full.shape[1], full.shape[0])
    im.pixels.foreach_set(full.reshape(-1))
    im.filepath_raw, im.file_format = str(out), "PNG"
    im.save()


def render(race, q, man, ready, out, res, samples):
    out.mkdir(parents=True, exist_ok=True)
    mat, module = lb.material(), importlib.import_module(KITS[race]["module"])
    cam, tt = lb.stage(1, samples)
    pose = dict(getattr(module, "STAND_POSE", K.BASE_POSE))

    def go(label, choice, views, close=False):
        worn, paths = plan(man, choice), []
        chosen = {n: dict(ready[n], c=ready[n]["c"] * np.array(tint) / 255) for n, tint in worn.items()}
        F = K.dress(q["rig"], chosen, list(chosen), None, None, mat)
        lb.pose_worn(F, pose)
        for view in views:
            paths.append(out / f"{label}-{view}.png")
            K.shot_figure(F, cam, tt, paths[-1], VIEWS[view], 5, res, q["rig"], close)
        K.clear(F)
        return paths
    default, four = man["presets"][0], tuple(VIEWS)
    bare = {**default, "hairstyle": "none", "beard": "none", **{s: "none" for s in CLOTHES}}
    tile(go("default", default, four) + go("bare", bare, four), 4, out / "sheet-default-and-bare.png")
    for slot in CHOSEN[:3]:
        rows = []
        for o in man["slots"][slot]["options"]:
            hair = next((p["hair"] for p in man["presets"] if p["hairstyle"] == o), default["hair"])
            rows += go(f"{slot}-{o}", {**bare, slot: o, "hair": hair}, four, True)
        tile(rows, 4, out / f"sheet-{slot}.png")
    rows = []
    for slot in CLOTHES:
        for o in man["slots"][slot]["options"]:
            if o != "none":
                rows += go(f"only-{o}", {**bare, slot: o}, four)
    tile(rows, 4, out / "sheet-clothes-alone.png")
    rows = []
    for slot in CLOTHES:
        rows += go(f"without-{slot}", {**default, slot: "none"}, ("front", "back"))
    tile(rows, 4, out / "sheet-one-garment-off.png")
    tile([p for look in man["presets"] for p in go(look["id"], look, four)], 4, out / "sheet-presets.png")


# ---------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser(prog="export_robelior_race_kit.py")
    ap.add_argument("--race", choices=sorted(KITS), required=True)
    ap.add_argument("--out", default=str(eh.REPO / "assets/export/robelior-race-kit"))
    ap.add_argument("--tag", default=TAG)
    ap.add_argument("--figure", help="GLB of the ready-made figure in use, for the comparison of colours")
    ap.add_argument("--render")
    ap.add_argument("--res", type=int, default=520)
    ap.add_argument("--samples", type=int, default=24)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    out = Path(a.out).resolve()
    glb = out / f"kit_{M.RACES[a.race]}-{a.tag}.glb"
    js = glb.with_suffix(".json")
    for p in (glb, js):
        assert not p.exists(), f"{p} exists already; this tool never overwrites"
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    q = XR.RACES[a.race]()
    order = sorted(q["meshes"], key=lambda n: (q["meshes"][n]["key"][0] != "body", q["meshes"][n]["key"][0], eh.PARTS.index(q["meshes"][n]["key"][2]), n))
    q["meshes"] = {n: q["meshes"][n] for n in order}
    for n, m in q["meshes"].items():
        limit = K.HAIR_TRIANGLE_LIMIT if m["key"][0] in ("hairstyle", "beard") else K.MAX_TRIANGLES
        assert len(m["f"]) < limit and len(n) <= 63 and n == ks.mesh_name(*m["key"], None), (n, len(m["f"]), "too heavy or badly named")
    data = M.read(json.loads(M.RELEASES.read_text(encoding="utf-8"))[a.race]["figure"])
    man = manifest(a.race, q, data, glb.name)
    report = [compare_json(man, data)]
    ready = {n: stored(m, q["hairs"]) for n, m in q["meshes"].items()}
    objects = {n: K.export_object(n, m) for n, m in ready.items()}
    eh.write_glb(glb, list(objects.values()))
    size, worst, tris = eh.check_glb(glb, {n: len(m["f"]) for n, m in ready.items()})
    for o in objects.values():
        bpy.data.meshes.remove(o.data)
    if a.figure:
        report.append(compare_glb(man, glb, Path(a.figure), data))
    man = {"triangleMax": {"mesh": worst, "triangles": tris}, **man}
    js.write_text(json.dumps(man, indent=1) + "\n", encoding="utf-8", newline="\n")
    boots = next(o["hipHeight"] for o in man["slots"]["footwear"]["options"].values() if "hipHeight" in o)
    report += [f"HIP HEIGHT bare {man['slots']['outfit']['options']['none']['hipHeight']}, boots {boots}",
               f"KIT {glb.name}: {len(ready)} meshes, {sum(len(m['f']) for m in ready.values())} triangles, largest {tris} ({worst}), {size} bytes, sha256 {hashlib.sha256(glb.read_bytes()).hexdigest()}"]
    print("\n".join(report))
    if a.render:
        render(a.race, q, man, ready, Path(a.render).resolve(), a.res, a.samples)


if __name__ == "__main__":
    main()
