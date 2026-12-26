"""Modular human kits for players: one library GLB per body (human_m, human_f) and its generated manifest.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_human_kit.py -- [--body human_m,human_f] [--out DIR] [--manifests DIR]

Writes kit_<body>.glb (default assets/export/race-heroes-v1/kit, ignored by git) and KitManifestHumanM.luau /
KitManifestHumanF.luau (default src/server). Format: header of src/server/KitRules.luau; mesh names, tints and the Luau
writer: kit_split.py; baking and GLB checks: export_hero.py. The .blend is never saved.

Different from the dwarf kit:
  - One canonical colourway per option: the fixed colours of the first preset (spec order) that wears it. An option no preset
    shows (hair always under a hat, two body paints) comes from the .blend library in the colours of the first preset.
  - Body paint (underwear, shirt, trousers) is chosen by bodyVariants; parts that look the same are stored once.
  - Generator slot torso is the kit slot outfit, hair is hairstyle.
Every preset is rebuilt from the parts and compared with its baked meshes: triangles always; colours for tinted meshes, and
for fixed ones where the preset is the one that defines the colourway.
"""
import argparse
import json
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_hero as eh  # noqa: E402
import kit_split as ks  # noqa: E402

BODIES = {"human_m": ("Human (man)", "KitManifestHumanM.luau"), "human_f": ("Human (woman)", "KitManifestHumanF.luau")}
SLOT_NAMES = {"torso": "outfit", "hair": "hairstyle"}  # generator slot -> kit slot, others keep their name
ORDER = ["body", "face", "hairstyle", "beard", "headgear", "outfit", "legs", "shins", "footwear"]
HAIR_CHANNELS = {"HumanH_Hair": ("hair", "hair"), "HumanH_Brow": ("hair", "hairSide")}
# body variant -> paint suffixes of the body styles, the first one a part has is worn (hero_human_kit.BODY_VARIANTS)
VARIANTS = {"base": ("",), "shirt": ("+shirt", ""), "trousers": ("+trousers", ""),
            "shirt_trousers": ("+shirt+trousers", "+shirt", "+trousers", "")}


def variant_of(picks):
    """The body variant KitRules.plan picks for these generator picks."""
    shirt, trousers = picks["torso"] != "none", picks["legs"] != "none"
    return "shirt_trousers" if shirt and trousers else "shirt" if shirt else "trousers" if trousers else "base"


def paint_of(module_id):
    """body.UpperTorso.hero_human_m+shirt+trousers -> +shirt+trousers"""
    return "".join("+" + s for s in module_id.split("+")[1:])


def add_faces(rows, slot, option, part, faces, tints, warn):
    """Like export_hero.sorted_into with the human hair and brow channels."""
    for base, eff, verts, normals in faces:
        kind, channel = HAIR_CHANNELS.get(base) or ks.classify(base, eff)
        colour = eh.srgb(eh.base_colour(bpy.data.materials[eff], warn))[:3]
        if channel:
            colour = ks.ratio(colour, tints[channel])
        rows.setdefault((slot, option, part, kind, channel), []).append(
            (None, tuple(round(c, 4) for c in colour), (verts, normals, colour)))


def same_faces(a, b, colours=False):
    """The same faces in the same order (corners within 0.01 mm). By place, not by source mesh: the paint variants of the
    body are separate meshes of one topology, and presets stand at different places, which leaves float noise."""
    return len(a) == len(b) and all(
        len(fa[2][0]) == len(fb[2][0]) and (not colours or fa[1] == fb[1])
        and all((va[2] - vb[2]).length <= 1e-5 for va, vb in zip(fa[2][0], fb[2][0])) for fa, fb in zip(a, b))


def check_preset(pid, baked, worn, objects, tints, move, strict):
    """The worn meshes = the baked preset, triangle by triangle (corners within 0.01 mm, each used once). worn: {name: key}.
    Colours (within 0.002) count for tinted meshes and for the names in strict. Returns (triangles, other colours)."""
    total, other = 0, 0
    for part, obj in zip(eh.PARTS, baked):
        got = []
        for name, (_slot, _option, p, _kind, channel) in worn.items():
            if p == part:
                got += [(pts, c, bool(channel) or name in strict)
                        for pts, c in eh.mesh_triangles(objects[name], tints[channel] if channel else None)]
        want = eh.mesh_triangles(obj, None, move)
        assert len(got) == len(want), (pid, part, "triangles", len(got), len(want))
        tree = KDTree(len(got))
        for i, (pts, _c, _s) in enumerate(got):
            tree.insert(sum(pts, Vector()) / 3, i)
        tree.balance()
        used = set()
        for pts, colour in want:
            hits = []  # (colour differs, index): the same place and, when there is a choice, the same colour
            for _co, i, _d in tree.find_range(sum(pts, Vector()) / 3, 2e-5):
                gp, gc, exact = got[i]
                if i in used or not all(min((a - b).length for b in gp) <= 1e-5 for a in pts):
                    continue
                differs = max(abs(a - b) for a, b in zip(gc, colour)) > 0.002
                if not (exact and differs):
                    hits.append((differs, i))
            assert hits, (pid, part, "no kit triangle matches the baked one", [tuple(v) for v in pts], colour)
            differs, i = min(hits)
            used.add(i)
            other += differs
        total += len(want)
    return total, other


def export_body(key, out, manifests):
    label, manifest_name = BODIES[key]
    spec = json.loads((eh.REPO / f"assets/specs/characters-hero-{key.replace('_', '-')}-v1.json").read_text(encoding="utf-8"))
    recipes = [r for r in spec["recipes"] if r.get("role") == "hero"]
    picks = spec["kit"]["presetPicks"]
    slots = {SLOT_NAMES.get(s["slot"], s["slot"]): s for s in spec["kit"]["slots"]}
    assert set(slots) <= set(ORDER) and all(r["id"].startswith(key + "_") for r in recipes)
    owner = {}  # module id -> (kit slot, option)
    for slot, s in slots.items():
        for o in s["options"]:
            for mid in o["modules"].values():
                assert owner.setdefault(mid, (slot, o["option"])) == (slot, o["option"]), (mid, "is in two options")
    eh.open_blend(spec)
    warn = set()
    tint = lambda name: eh.srgb(eh.base_colour(bpy.data.materials[name], warn))[:3]  # noqa: E731

    rows_by, docs, baked, tints_by, moves, places, origin = {}, {}, {}, {}, {}, {}, None
    for r in recipes:
        pid = r["id"]
        docs[pid], baked[pid] = eh.build(spec, r, f"baked_{pid}_")
        eh.rig_checks(docs[pid])
        src = [o for o in bpy.data.collections[f"VARIANT | {pid}"].all_objects if o.type == "MESH"]
        # one common frame for all presets, that of the first one (export_hero.export_kit does the same)
        lo, hi = eh.bbox(eh.world_pts(next(o for o in src if o.name.endswith("| UpperTorso.body"))))
        c = (lo + hi) / 2
        origin = origin or Vector((0, c.y, c.z))
        shift = Matrix.Translation(origin - c)
        moves[pid] = Matrix.Translation(origin - Vector((0, c.y, c.z)))
        tone = r["skinTone"]
        tints = tints_by[pid] = {"skin": tint(f"OrcV_Skin_{tone}"), "skinShade": tint(f"OrcV_SkinDark_{tone}"),
                                 "hair": tint(r["recolor"]["HumanH_Hair"]), "hairSide": tint(r["recolor"]["HumanH_Brow"])}
        rows = rows_by[pid] = {}
        for o in src:
            part, place, mid = o.name.split(" | ")[2], o.name.split(" | ")[3], o["eldoria_module"]
            slot, option = owner.get(mid) or ("body", paint_of(mid))
            assert slot != "body" or mid.startswith("body."), (pid, mid, "is not a kit option")
            matrix = shift @ o.matrix_world
            places.setdefault(place, []).append(matrix)
            add_faces(rows, slot, option, part, eh.faces_of(o, matrix, {}), tints, warn)
        # what the picks say is what the .blend wears
        for slot in slots:
            chosen = picks[pid]["torso" if slot == "outfit" else "hair" if slot == "hairstyle" else slot]
            hidden = slot == "hairstyle" and picks[pid]["headgear"] != "none"
            has = {k[1] for k in rows if k[0] == slot}
            empty = hidden or not next(o for o in slots[slot]["options"] if o["option"] == chosen)["modules"]
            assert has == (set() if empty else {chosen}), (pid, slot, chosen, has)

    # ---- one canonical colourway per option: the first preset that wears it
    first = recipes[0]
    source, options = {}, {}  # (slot, option) -> preset id or "library"; -> {row key: faces}
    for r in recipes:
        for slot, option in dict.fromkeys(k[:2] for k in rows_by[r["id"]] if k[0] != "body"):
            if (slot, option) not in source:
                source[slot, option] = r["id"]
                options[slot, option] = {k: f for k, f in rows_by[r["id"]].items() if k[:2] == (slot, option)}
    colours = {**first["recolor"], "Orc_Body_Skin": f"OrcV_Skin_{first['skinTone']}",
               "Orc_Body_SkinDark": f"OrcV_SkinDark_{first['skinTone']}"}
    library = {o.name.split("_", 1)[1]: o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("HumanH")}

    def from_library(slot, option, modules):
        """Rows of library meshes {place (part.slot): module id}, put where presets wear modules of that place."""
        rows = {}
        for place, mid in modules.items():
            seen = places[place]
            assert all(abs(a - b) <= 1e-5 for m in seen for ra, rb in zip(m, seen[0]) for a, b in zip(ra, rb)), \
                (place, "is worn at different places")
            add_faces(rows, slot, option, place.split(".")[0], eh.faces_of(library[mid], seen[0], colours), tints_by[first["id"]], warn)
        return rows

    def same_shape(a, b):
        return a.keys() == b.keys() and all(same_faces(a[k], b[k]) for k in a)

    for o in slots["hairstyle"]["options"]:
        rows = from_library("hairstyle", o["option"], {"Head.hair": o["modules"]["Head"]})
        if ("hairstyle", o["option"]) in options:  # proves the library placement on the styles presets show
            assert same_shape(rows, options["hairstyle", o["option"]]), (o["option"], "library mesh differs from the preset")
        else:
            source["hairstyle", o["option"]], options["hairstyle", o["option"]] = "library", rows
    for slot, s in slots.items():
        for o in s["options"]:
            assert not o["modules"] or (slot, o["option"]) in options, (slot, o["option"], "is worn by no preset")

    # ---- body variants: from the first preset that wears them, else from the library
    paints = {}  # part -> {paint: module id}
    for m in spec["modules"]:
        if m["kind"] == "body" and m["r15Part"] != "Head":
            paints.setdefault(m["r15Part"], {})[paint_of(m["id"])] = m["id"]
    meshes, variants, stored = {}, {}, {}
    for variant, suffixes in VARIANTS.items():
        rows = from_library("body", variant, {f"{p}.body": ways[next(s for s in suffixes if s in ways)] for p, ways in paints.items()})
        pid = next((r["id"] for r in recipes if variant_of(picks[r["id"]]) == variant), None)
        if pid:
            worn = {}
            for k, faces in rows_by[pid].items():
                if k[0] == "body":
                    worn.setdefault(("body", variant, *k[2:]), []).extend(faces)
            assert same_shape(rows, worn), (variant, pid, "library body differs from the preset")
            rows = worn
        source["body", variant] = pid or "library"
        variants[variant] = []
        for k, faces in rows.items():
            known = stored.setdefault(k[2:], [])  # names of this part and tint
            name = next((n for n in known if same_faces(meshes[n][1], faces, colours=True)), None)
            if name is None:
                name = ks.mesh_name(*k)
                known.append(name)
                meshes[name] = (k, faces)
            variants[variant].append(name)
    for rows in options.values():
        for k, faces in rows.items():
            name = ks.mesh_name(*k)
            assert name not in meshes, (name, "twice")
            meshes[name] = (k, faces)

    ordered = sorted(meshes, key=lambda n: (ORDER.index(meshes[n][0][0]), eh.PARTS.index(meshes[n][0][2]), n))
    objects = {n: eh.kit_object(n, meshes[n][1]) for n in ordered}
    in_order = lambda names: [n for n in ordered if n in set(names)]  # noqa: E731
    of = lambda slot, option: [n for n in ordered if meshes[n][0][:2] == (slot, option)]  # noqa: E731

    # ---- every preset rebuilt from the parts
    exact = 0
    for r in recipes:
        pid = r["id"]
        body = variant_of(picks[pid])
        chosen = list(dict.fromkeys(k[:2] for k in rows_by[pid] if k[0] != "body"))
        names = variants[body] + [n for c in chosen for n in of(*c)]
        strict = {n for c in chosen if source[c] == pid for n in of(*c)} | (set(variants[body]) if source["body", body] == pid else set())
        total, other = check_preset(pid, baked[pid], {n: meshes[n][0] for n in names}, objects, tints_by[pid], moves[pid], strict)
        assert total == docs[pid]["totalTriangles"] == r["triangles"], (pid, total)
        exact += other == 0
        print(f"RECOMPOSED {pid}: {total} triangles match, {other} in another (canonical) colour")
    print(f"RECOMPOSED {key}: {len(recipes)} presets match in geometry and tints, {exact} of them in every colour")
    for (slot, option), pid in sorted(source.items(), key=lambda e: ORDER.index(e[0][0])):
        print(f"COLOURWAY {slot} {option} <- {pid}")

    glb_path = out / f"kit_{key}.glb"
    eh.write_glb(glb_path, [objects[n] for n in ordered])
    expected = {n: len(objects[n].data.loop_triangles) for n in ordered}
    size, worst, tris = eh.check_glb(glb_path, expected)

    # ---- manifest
    body = docs[first["id"]]["meshes"]
    centre = {p: Vector(body[p]["centreStudsRoblox"]) + Vector(body[p]["bodyModuleCentreOffsetFromMeshCentreStudsRoblox"])
              for p in eh.PARTS}
    mesh_rows = {}
    for n in ordered:
        _slot, _option, part, kind, channel = meshes[n][0]
        mn, mx = eh.bbox([v.co.copy() for v in objects[n].data.vertices])
        mesh_rows[n] = {"part": part, "kind": kind, **({"tint": channel} if channel else {}),
                        "offset": list(Vector(eh.rbx((mn + mx) / 2)) - centre[part]), "size": eh.size_rbx(mn, mx),
                        "triangles": expected[n]}
    # the soles decide the hip height, nothing else: every preset with the same footwear must agree
    hips = {}
    for r in recipes:
        hips.setdefault(picks[r["id"]]["footwear"], []).append(docs[r["id"]]["hipHeightStuds"])
    assert set(hips) == {o["option"] for o in slots["footwear"]["options"]}, ("footwear without a preset", sorted(hips))
    assert all(max(h) - min(h) <= 0.0005 for h in hips.values()), ("hip height depends on more than the footwear", hips)
    kit_slots = {}
    for slot, s in slots.items():
        rows = {}
        for o in s["options"]:
            names = of(slot, o["option"])
            row = rows[o["option"]] = {"description": o.get("description") or "nothing"}
            if slot in ("face", "outfit"):  # KitRules.plan reads only meshes of these two
                row["meshes"] = names
            else:
                row["meshes"] = [n for n in names if meshes[n][0][4]]
                row["colourway"] = [n for n in names if not meshes[n][0][4]]
            if slot == "outfit":
                row.update(hipHeight=hips["none"][0], replacesBody=[])
            elif slot == "footwear":
                row["hipHeight"] = hips[o["option"]][0]
        kit_slots[slot] = {"default": s["default"], "order": list(rows), "options": rows}
    hex3 = lambda c: [round(x * 255) for x in c]  # noqa: E731
    tones = {t: {"skin": v["skin"], "skinShade": v["skinDark"]} for t, v in spec["skinTones"].items()}
    for r in recipes:
        t = tints_by[r["id"]]
        assert tones[r["skinTone"]] == {"skin": hex3(t["skin"]), "skinShade": hex3(t["skinShade"])}, (r["id"], "skin tone")
    manifest = {
        "race": key, "label": label, "glb": glb_path.name, "triangleMax": {"mesh": worst, "triangles": tris},
        "body": {p: {"size": body[p]["heroBodyPartSizeStuds"], "attachments": body[p]["attachmentsRelativeToCentre"]} for p in eh.PARTS},
        "meshes": mesh_rows,
        "bodyVariants": {v: in_order(names) for v, names in variants.items()},
        "slots": {s: kit_slots[s] for s in ORDER if s in kit_slots},
        "skinTones": tones,
        "presets": [{"id": r["id"], "name": r["name"],
                     **{s: picks[r["id"]]["torso" if s == "outfit" else "hair" if s == "hairstyle" else s] for s in ORDER if s in slots},
                     "skinTone": r["skinTone"], "hair": hex3(tints_by[r["id"]]["hair"]),
                     "hairSide": hex3(tints_by[r["id"]]["hairSide"])} for r in recipes],
    }
    text = ("--!strict\n-- Generated by tools/gen/characters/export_human_kit.py. Studs, Roblox axes (front -Z, left -X).\n"
            "-- Format: header of KitRules.luau. meshes: offset = mesh centre relative to the body part centre.\n"
            "-- MeshPart.Color: tint skin/skinShade from skinTones, hair/hairSide (brows) in RGB 0-255, white for fixed meshes.\n"
            "-- colourway: the one fixed colouring of an option, whatever else is worn; face and outfit list theirs in meshes.\n"
            f"return {ks.lua(manifest)}\n")
    assert len(text) < 200_000, "manifest is over the 200000 character limit of Script.Source"
    (manifests / manifest_name).write_text(text, encoding="utf-8", newline="\n")
    print(f"KIT {key}: {len(ordered)} meshes, {size} bytes, max {tris} triangles ({worst}), {sum(expected.values())} triangles "
          f"in all, manifest {len(text)} characters, hips { {k: h[0] for k, h in hips.items()} }, warnings {sorted(warn)}")


ap = argparse.ArgumentParser(prog="export_human_kit.py")
ap.add_argument("--body", default=",".join(BODIES), help="comma list of human_m, human_f")
ap.add_argument("--out", default=str(eh.REPO / "assets/export/race-heroes-v1/kit"))
ap.add_argument("--manifests", default=str(eh.REPO / "src/server"))
args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
out_dir, manifest_dir = Path(args.out).resolve(), Path(args.manifests).resolve()
out_dir.mkdir(parents=True, exist_ok=True)
manifest_dir.mkdir(parents=True, exist_ok=True)
for wanted in args.body.split(","):
    assert wanted in BODIES, (wanted, "unknown, known:", list(BODIES))
    export_body(wanted, out_dir, manifest_dir)
