"""Driver for the modular parts of the traced toy swords (see tools/gen/traced_modular.py for the rules).

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_traced_modular.py -- [--only <asset id> ...] [--no-images]

For every sword module of SWORDS the base mesh is rebuilt WITHOUT writing any tracked blend/spec and must hash to the
spec's meshSha256; longsword and elf leaf blade additionally rebuild all 15 rarity x wear variants, each of which must hash
to assets/variants/<id>.json. Every whole mesh is split into Blade, Guard, Grip, Pommel and Glow, the parts are exported
(gitignored: assets/export/modular/<id>/<build>/), re-imported and compared with the re-imported whole (reassembly gate).
Tracked output: assets/modular/<id>.json. Gitignored images: assets/previews/modular/.
"""

import argparse
import importlib.util
import json
import sys
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build_traced_variants as BV  # noqa: E402  (importable: main() is guarded)
import traced_lib as T  # noqa: E402
import traced_modular as M  # noqa: E402
import traced_variants as V  # noqa: E402

SWORDS = ("dwarf_broadsword_v2", "dwarf_shortsword_v2", "elf_leafblade_v2", "elf_shortsword_v2", "goblin_rusty_v2",
          "goblin_scrap_v2", "human_arming_v2", "human_bastard_v2", "longsword_v2", "orc_slab_v2", "undead_grave_v2")
EXPORT = T.REPO / "assets/export/modular"
PREVIEWS = T.REPO / "assets/previews/modular"
MANIFESTS = T.REPO / "assets/modular"
ASSET_ID = {s: "eldoria-weapon-toy-" + s.removesuffix("_v2").replace("_", "-") + "-v2" for s in SWORDS}
GLOW_TRIS_RULE = ("Glow = triangles whose three vertices all carry a stop with prefix 'glow.', per connected component "
                  "(shared edges); a component moves to Glow only if none of its edges is shared with a non-glow triangle. "
                  "Gem stops stay in their tag part. Required: Glow triangles == glow.runeTriangles of the variant manifest "
                  "for Rare, Epic, Legendary and 0 everywhere else.")


def load_module(stem):
    path = HERE / "traced" / f"{stem}.py"
    spec = importlib.util.spec_from_file_location(f"traced_{stem}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def whole_mesh(cfg, build, ymin, ytip):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    me, _, stops, tags = T.build_mesh(cfg, build, ymin, ytip)
    return M.extract(me), tags, stops, T.mesh_hash(me)


def check_glow(label, rec, expected):
    got = rec["parts"].get("Glow", {}).get("triangles", 0)
    if got != expected:
        raise SystemExit(f"{label}: Glow triangles {got} != expected {expected} (glow rule not met; not loosened)")


def uniques(records):
    per = {"colourAndGeometry": {}, "geometryOnly": {}}
    for n in M.PARTS:
        have = [r["parts"][n] for r in records if n in r["parts"]]
        per["colourAndGeometry"][n] = len({p["meshSha256"] for p in have})
        per["geometryOnly"][n] = len({p["geometrySha256"] for p in have})
    return {"variantBuilds": len(records), "wholeMeshes": len({r["meshSha256"] for r in records}),
            "colourAndGeometry": {"perPart": per["colourAndGeometry"], "total": sum(per["colourAndGeometry"].values())},
            "geometryOnly": {"perPart": per["geometryOnly"], "total": sum(per["geometryOnly"].values())},
            "note": "unique part meshes over the 15 builds (vertex order and corner colours count as given by the "
                    "generator); total = number of part uploads needed instead of wholeMeshes whole-sword uploads; "
                    "Glow exists in 9 of 15 builds"}


def build_sword(stem, keep):
    asset_id = ASSET_ID[stem]
    mod = load_module(stem)
    cfg = mod.CONFIG
    if cfg.asset_id != asset_id:
        raise SystemExit(f"{stem}: CONFIG.asset_id {cfg.asset_id!r} != {asset_id!r}")
    spec = json.loads((T.REPO / f"assets/specs/{asset_id}.json").read_text(encoding="utf-8"))
    ymin, ytip = BV.y_extent(cfg)
    mesh, tags, stops, h = whole_mesh(cfg, mod.build, ymin, ytip)
    if h != spec["meshSha256"] or len(mesh.tris) != spec["triangles"]:
        raise SystemExit(f"{asset_id}: rebuilt base hash {h} != spec {spec['meshSha256']}")
    out = EXPORT / asset_id
    base, parts, tri_part = M.process_build("base", mesh, tags, stops, h, out / "base")
    check_glow(f"{asset_id} base", base, 0)
    keep[(asset_id, "base")] = (base, parts, tri_part)
    manifest = {
        "asset": asset_id, "generator": "tools/gen/build_traced_modular.py", "partNames": list(M.PARTS),
        "specMeshSha256": spec["meshSha256"], "glowRule": GLOW_TRIS_RULE,
        "frames": {
            "whole": "the .blend frame: grip origin at (0,0,0), blade along +Y, width Z, thickness X, metres",
            "raw": "raw FBX export frame in centimetres = (-x, z, y) of the whole frame; verified against the re-imported "
                   "FBX by the reassembly gate",
            "offsets": "offsetFromWholeCentre = part bbox centre minus whole bbox centre in the raw FBX frame (a Roblox "
                       "MeshPart is recentred on its bbox centre); a Roblox axis sign mapping is predicted, not verified "
                       "in Studio",
            "studs": "metres / 0.28, the same unverified conversion as the specs"},
        "exports": f"assets/export/modular/{asset_id}/<build>/<Part>.fbx and whole.fbx (gitignored; object name Handle)",
        "base": base,
    }
    records = [base]
    if asset_id in V.PROFILES:
        mod2, prof, vcfg, vymin, vytip, bhash, _ = BV.prepare_sword(asset_id)
        vm = json.loads((T.REPO / f"assets/variants/{asset_id}.json").read_text(encoding="utf-8"))
        want = {(v["rarity"], v["wear"]): v for v in vm["variants"]}
        vrecs = []
        for rarity in V.RARITIES:
            for wear in V.WEARS:
                build = V.variant_build(mod2, prof, vcfg, vymin, vytip, rarity, wear)
                vmesh, vtags, vstops, vh = whole_mesh(vcfg, build, vymin, vytip)
                w = want[(rarity, wear)]
                if vh != w["meshSha256"] or len(vmesh.tris) != w["triangles"]:
                    raise SystemExit(f"{asset_id} {rarity}-{wear}: rebuilt hash {vh} != variant manifest {w['meshSha256']}")
                label = f"{rarity}-{wear}"
                rec, vparts, vtp = M.process_build(label, vmesh, vtags, vstops, vh, out / label)
                check_glow(f"{asset_id} {label}", rec, w["glow"]["runeTriangles"] if rarity in V.RUNE else 0)
                rec["rarity"], rec["wear"] = rarity, wear
                rec["variantManifestMeshSha256"] = w["meshSha256"]
                if rarity in V.RUNE:
                    rec["variantManifestRuneTriangles"] = w["glow"]["runeTriangles"]
                vrecs.append(rec)
                records.append(rec)
                if (rarity, wear) in (("Legendary", "good"), ("Rare", "good")):
                    keep[(asset_id, label)] = (rec, vparts, vtp)
                print(f"  {asset_id} {label:16} parts {{{', '.join(f'{n}:{p['triangles']}' for n, p in rec['parts'].items())}}} "
                      f"gate {rec['reassemblyGate']['ok']}")
        manifest["variants"] = vrecs
        manifest["uniqueParts"] = uniques(vrecs)
    anchors = base["anchors"]
    manifest["anchors"] = anchors
    manifest["anchorsIdenticalAcrossBuilds"] = all(r["anchors"] == anchors for r in records)
    manifest["reassemblyGateOk"] = all(r["reassemblyGate"]["ok"] for r in records)
    manifest["buildsChecked"] = len(records)
    manifest["notVerified"] = ["Studio import, MeshPart recentring and axis signs", "owner approval of the part split",
                               "upload"]
    if not manifest["anchorsIdenticalAcrossBuilds"]:
        raise SystemExit(f"{asset_id}: anchors differ between builds")
    if not manifest["reassemblyGateOk"]:
        bad = [(r["build"], r["reassemblyGate"]["errors"]) for r in records if not r["reassemblyGate"]["ok"]]
        raise SystemExit(f"{asset_id}: reassembly gate failed {bad}")
    MANIFESTS.mkdir(parents=True, exist_ok=True)
    (MANIFESTS / f"{asset_id}.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"{asset_id}: {len(records)} builds OK, parts "
          f"{ {n: p['triangles'] for n, p in base['parts'].items()} } glow components {base['splitInfo']}")
    return manifest


# ================================================================ images
EXPLODE = {"Pommel": -0.16, "Grip": -0.08, "Guard": 0.0, "Blade": 0.10, "Glow": 0.10}
BG = (0.30, 0.32, 0.38)


def scene_of(placed):
    """placed: [(name, Mesh, dy, dz)] -> a fresh scene holding them (vertex colours, original x)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for name, m, dy, dz in placed:
        verts = [(x, y + dy, z + dz) for x, y, z in m.verts]
        me = M.blender_mesh(M.Mesh(verts, m.tris, m.corners), name)
        me.color_attributes.active_color = me.color_attributes[0]
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)


def exploded(parts, width, gap=1.0):
    sep = width + 0.14  # Glow sits to the right of the sword (image right = -z), the pair is centred on the camera
    placed = []
    for n, m in parts.items():
        dz = 0.0 if "Glow" not in parts else -sep / 2 if n == "Glow" else sep / 2
        placed.append((n, m, EXPLODE[n] * gap, dz))
    return placed


def y_range(parts):
    ys = [v[1] for m in parts.values() for v in m.verts]
    return min(ys), max(ys)


def render(path, placed, ymin, ytip, w, h):
    BV.CELL_W, BV.CELL_H = w, h
    scene_of(placed)
    BV.render_cell(path, ymin, ytip, bg=BG)


def compose(paths, out):
    import numpy as np
    arrs = []
    for p in paths:
        im = bpy.data.images.load(str(p))
        arrs.append(np.array(im.pixels[:], dtype=np.float32).reshape(im.size[1], im.size[0], 4))
        bpy.data.images.remove(im)
    grid = np.concatenate(arrs, axis=1)
    img = bpy.data.images.new("compose", grid.shape[1], grid.shape[0])
    img.pixels = grid.ravel().tolist()
    img.filepath_raw = str(out)
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def make_images(keep, manifests):
    PREVIEWS.mkdir(parents=True, exist_ok=True)
    tmp = PREVIEWS / "_cells"
    tmp.mkdir(exist_ok=True)
    made = []
    base_ids = [a for a in ASSET_ID.values() if (a, "base") in keep]
    lo = min(y_range(keep[(a, "base")][1])[0] for a in base_ids) - 0.18
    hi = max(y_range(keep[(a, "base")][1])[1] for a in base_ids) + 0.14
    for a in base_ids:
        rec, parts, _ = keep[(a, "base")]
        width = rec["whole"]["sizeM"][1]  # raw y = blender z
        render(PREVIEWS / f"{a}-exploded.png", exploded(parts, width), lo, hi, 340, 900)
        render(tmp / f"{a}.png", exploded(parts, width), lo, hi, 250, 800)
        made.append(PREVIEWS / f"{a}-exploded.png")
    if len(base_ids) == len(SWORDS):
        compose([tmp / f"{a}.png" for a in base_ids], PREVIEWS / "overview-exploded.png")
        made.append(PREVIEWS / "overview-exploded.png")
    for a in base_ids:  # variants with a Glow part
        for label in ("Legendary-good", "Rare-good"):
            if (a, label) in keep:
                rec, parts, _ = keep[(a, label)]
                y0, y1 = y_range(parts)
                render(PREVIEWS / f"{a}-{label}-exploded.png", exploded(parts, rec["whole"]["sizeM"][1]),
                       y0 - 0.2, y1 + 0.16, 700, 900)
                made.append(PREVIEWS / f"{a}-{label}-exploded.png")
    ls, el = "eldoria-weapon-toy-longsword-v2", "eldoria-weapon-toy-elf-leafblade-v2"
    if (ls, "base") in keep and (el, "base") in keep:
        hilt = {n: m for n, m in keep[(ls, "base")][1].items() if n != "Blade"}
        blade = keep[(el, "base")][1]["Blade"]
        a_ls = manifests[ls]["anchors"]["bladeMinY"]["blenderM"][1]
        a_el = manifests[el]["anchors"]["bladeMinY"]["blenderM"][1]
        dy = a_ls - a_el  # the leaf blade's blade-min-Y anchor onto the longsword's
        swapped = {**hilt, "Blade": M.Mesh([(x, y + dy, z) for x, y, z in blade.verts], blade.tris, blade.corners)}
        swapped = {n: swapped[n] for n in ("Blade", "Guard", "Grip", "Pommel")}
        wide = max(keep[(ls, "base")][0]["whole"]["sizeM"][1], keep[(el, "base")][0]["whole"]["sizeM"][1])
        cells = []
        for key, parts, ex in (("a", keep[(ls, "base")][1], False), ("b", keep[(el, "base")][1], False),
                               ("c", swapped, False), ("d", swapped, True)):
            placed = exploded(parts, wide) if ex else [(n, m, 0.0, 0.0) for n, m in parts.items()]
            render(tmp / f"swap-{key}.png", placed, lo, hi, 300, 800)
            cells.append(tmp / f"swap-{key}.png")
        compose(cells, PREVIEWS / "swap-demo.png")
        made.append(PREVIEWS / "swap-demo.png")
        print(f"swap demo: elf leaf blade moved by dy={dy:.4f} m so its bladeMinY anchor meets the longsword's")
    return made


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_traced_modular.py --")
    ap.add_argument("--only", action="append", help="asset id (repeatable); default all 11")
    ap.add_argument("--no-images", action="store_true")
    args = ap.parse_args(argv)
    stems = [s for s in SWORDS if not args.only or ASSET_ID[s] in args.only]
    if not stems:
        raise SystemExit(f"--only matches nothing; known: {', '.join(ASSET_ID.values())}")
    keep, manifests = {}, {}
    for stem in stems:
        manifests[ASSET_ID[stem]] = build_sword(stem, keep)
    if not args.no_images:
        for p in make_images(keep, manifests):
            print("IMAGE", p)
    print("ALL OK")


if __name__ == "__main__":
    main()
