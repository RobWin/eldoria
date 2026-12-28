"""Export the human bandit pieces as ONE modular kit (GLB plus manifest), so the runtime can mix bandits.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_bandit_kit.py -- \\
    [--out assets/export/bandit-kit-v1] [--manifest src/server/KitManifestBandit.luau] \\
    [--render assets/previews/bandit-kit-v1] [--seed N] [--threads N]

Reads assets/source/eldoria-characters-human-bandits-v1.blend (meshes, never saved) and its spec (dyes of the reviewed
samples). Writes kit_bandit.glb with meshes <slot>__<option>__<Part>__<skin|hair|fixed> and the manifest in the shape of
src/server/KitManifest.luau plus the optional slots hairstyle, legs, shins and footwear (KitRules).
assets/export is ignored by git, so the upload limits are asserted here on the written file.

Why not CharacterKit.enemy (src/shared/Eldoria/CharacterKit.luau): it picks whole presets baked by tools/kit-bake.mjs. Their
meshes were never uploaded, and a baked preset cannot be mixed at runtime. The uploaded dwarf kit (KitManifest, KitRules,
FigureLibrary) is the path that works in the game, so bandits use its format.

Rules of this kit:
- reference body size only: no scaled bodies, belly, peg leg or hook;
- belts, pouches, arm bands and arm wraps belong to the outfit, leg wraps to shins, boot shafts to footwear. Face mask and
  eyepatch belong to face options, because KitRules drops the hairstyle as soon as any headgear is worn;
- one colourway per option: the dye of one reviewed sample. Only skin and hair are tinted (vertex colour = ratio to the tint);
- lips and nails are ratios to the skin tone, stubble is the second tone (skinShade), brows and beard follow the hair colour;
- "conflicts" lists pairs that must not be worn together, "order" what a random bandit may wear. outfit/legs "none" exist for
  KitRules but are not in "order";
- no bodyVariants: without the thighs the seat could open when the hips bend, so every mix keeps the whole body.
"""
import argparse
import json
import math
import random
import struct
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import orc_body as orc  # noqa: E402
import human_body as hb  # noqa: E402
import human_bandit as hbn  # noqa: E402
import kit_split as ks  # noqa: E402  (naming, ratio)

REPO = HERE.parents[2]
RACE, LABEL, BODY = "bandit", "Bandit", "reference"
ATTR = "EldoriaBake"
MAX_FILE_BYTES = 20_000_000  # Roblox import limits, as export_hero.py
MAX_MESH_TRIANGLES = 20_000
MAX_SOURCE_CHARS = 200_000  # Script.Source
COLUMN_WIDTH = 110  # stylua.toml: the manifest is written as stylua formats it
SLOTS = ("body", "face", "beard", "hairstyle", "headgear", "outfit", "legs", "shins", "footwear")
B = hbn.PREFIX

# --------------------------------------------------------------------------- options
TORSO = ("Shirt_Torn", "Vest_Patched", "Coat_Upper", "Coat_Flaps", "Tunic_Top", "Tunic_Skirt", "Belt_Rope", "Belt_Leather",
         "Pouch_Left", "Pouch_Right", "ArmBand_Left", *hbn.SLEEVES, "Sleeve_Lower_Left", *hbn.TUNIC_SLEEVES,
         *hbn.COAT_SLEEVES, *hbn.ARM_WRAPS)
TROUSERS = ("Trousers_Hips", *hbn.LEGS, *hbn.SHINS)
# (slot, option) -> (sample whose dye it has, pieces, None = every TORSO piece of that sample)
WORN = {
    ("outfit", "ochre_coat"): ("crow-pell", None),
    ("outfit", "mud_coat"): ("thin-wat", None),
    ("outfit", "linen_shirt"): ("nib", None),
    ("outfit", "rust_vest"): ("stumpy-jek", None),
    ("outfit", "plum_vest"): ("gallows-finn", None),
    ("outfit", "moss_tunic"): ("bull-garr", None),
    ("outfit", "ochre_tunic"): ("rusk", None),
    ("legs", "trousers_mud"): ("rusk", TROUSERS),
    ("legs", "trousers_moss"): ("crow-pell", TROUSERS),
    ("legs", "trousers_slate"): ("gallows-finn", TROUSERS),
    ("shins", "leg_wraps"): ("nib", hbn.LEG_WRAPS),
    ("footwear", "shoes"): ("bull-garr", hbn.FEET),
    ("footwear", "boots"): ("rusk", hbn.BOOTS),
    ("headgear", "hood_rust"): ("rusk", ("Hood_Ragged",)),
    ("headgear", "hood_moss"): ("thin-wat", ("Hood_Ragged",)),
    ("headgear", "headscarf"): ("fat-odo", ("Headscarf",)),
    ("headgear", "floppy_hat"): ("crow-pell", ("Hat_Floppy",)),
    ("hairstyle", "messy"): ("old-tam", ("Hair_Messy",)),
    ("hairstyle", "ponytail"): ("gallows-finn", ("Hair_Ponytail",)),
    ("hairstyle", "mohawk"): ("long-silas", ("Mohawk",)),
    ("face", "mask"): ("hook-harl", ("Face_Mask",)),  # meshes shared by the face options below
    ("face", "eyepatch"): ("stumpy-jek", ("Eyepatch_Left",)),
}
# face option -> (description, head kind, extra face piece)
FACES = {
    "plain": ("weathered, nothing special", "plain", None),
    "broken_nose": ("a bent, humped nose", "broken-nose", None),
    "scar": ("a cut through the left brow down the cheek", "scar", None),
    "missing_tooth": ("grins with a gap in the teeth", "missing-tooth", None),
    "missing_ear": ("the left ear is gone", "missing-ear", None),
    "stubble": ("unshaven", "stubble", None),
    "masked": ("a cloth mask over nose and mouth", "plain", "mask"),
    "scar_eyepatch": ("a patch over the left eye and the scar", "scar", "eyepatch"),
    "stubble_eyepatch": ("a patch over the left eye, unshaven", "stubble", "eyepatch"),
}
NAMES = {"ochre_coat": "Ochre Coat", "mud_coat": "Mud Coat", "linen_shirt": "Linen Shirt", "rust_vest": "Rust Vest",
         "plum_vest": "Plum Vest", "moss_tunic": "Moss Tunic", "ochre_tunic": "Ochre Tunic", "none": "None"}
OPTIONAL = ("beard", "hairstyle", "headgear", "outfit", "legs", "shins", "footwear")
NOT_RANDOM = ("outfit", "legs")  # "none" is an option but not in order
CONFLICTS = [
    {"face": "masked", "beard": "full"},  # the beard stands out through the mask
    {"shins": "leg_wraps", "footwear": "boots"},  # both wrap the shin at the same distance
]
HAIR_COLOURS = {"black": hbn._COLOURS["HairSheen"], "ginger": hbn._COLOURS["HairGinger"], "ash": hbn._COLOURS["HairAsh"],
                "brown": cc.PALETTE["Human_Hair"][0]}
# id: outfit, legs, shins, footwear, face, beard, headgear, hairstyle, skin tone, hair colour
PRESETS = {
    "bandit_crow_v1": ("ochre_coat", "trousers_moss", "none", "boots", "broken_nose", "none", "floppy_hat", "none", "medium", "brown"),
    "bandit_wat_v1": ("mud_coat", "trousers_slate", "none", "boots", "masked", "none", "hood_moss", "none", "medium", "black"),
    "bandit_nib_v1": ("linen_shirt", "trousers_moss", "leg_wraps", "none", "missing_ear", "none", "none", "none", "tan", "brown"),
    "bandit_garr_v1": ("moss_tunic", "trousers_slate", "leg_wraps", "shoes", "broken_nose", "none", "none", "mohawk", "tan", "ginger"),
    "bandit_jek_v1": ("rust_vest", "trousers_moss", "none", "boots", "scar_eyepatch", "none", "none", "messy", "brown", "ash"),
    "bandit_rusk_v1": ("ochre_tunic", "trousers_mud", "none", "boots", "plain", "full", "hood_rust", "none", "dark", "black"),
    "bandit_finn_v1": ("plum_vest", "trousers_slate", "none", "boots", "missing_tooth", "none", "none", "ponytail", "fair", "black"),
    "bandit_odo_v1": ("linen_shirt", "trousers_mud", "none", "shoes", "stubble", "none", "headscarf", "none", "fair", "brown"),
}
# Bare rays of about 4500 tolerated on bent thighs: the top of the thigh stands out of the trouser leg at the seat. Every other
# window, standing and bent, must be free of bare skin.
BENT_THIGH_RAYS = 6
PRESET_KEYS = ("outfit", "legs", "shins", "footwear", "face", "beard", "headgear", "hairstyle", "skinTone")

# --------------------------------------------------------------------------- skin | hair | fixed
# material -> (kind, tint channel, reference material the vertex colour is a ratio of)
TINTED = {
    hb.SKIN: ("skin", "skin", hb.SKIN), hb.LIP: ("skin", "skin", hb.SKIN), hb.NAIL: ("skin", "skin", hb.SKIN),
    hb.STUBBLE: ("skin", "skinShade", hb.STUBBLE), hb.HAIR: ("hair", "hair", hb.HAIR),
    hbn.ASH: ("hair", "hair", hbn.ASH), hbn.GINGER: ("hair", "hair", hbn.GINGER),
    hbn.SHEEN: ("hair", "hair", hbn.SHEEN), hbn.BLACK: ("hair", "hair", hbn.SHEEN),
}


def srgb(name):
    return [v / 255 for v in cc.PALETTE[name][0]]


def classify(material, iris=False):
    """(kind, tint channel, vertex colour). The irises share the hair material but never take the hair colour."""
    if iris or material not in TINTED:
        return "fixed", None, srgb(material)
    kind, channel, base = TINTED[material]
    return kind, channel, ks.ratio(srgb(material), srgb(base))


def islands(me):
    """Connected components: [polygon indices]."""
    parent = list(range(len(me.vertices)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b in (e.vertices for e in me.edges):
        parent[root(a)] = root(b)
    out = {}
    for poly in me.polygons:
        out.setdefault(root(poly.vertices[0]), []).append(poly.index)
    return list(out.values())


# --------------------------------------------------------------------------- faces of the library meshes
def read_library(items, pieces):
    """The meshes of the .blend, proven to be the ones human_bandit.py builds (the coverage check runs on those)."""
    bpy.ops.wm.open_mainfile(filepath=str(REPO / hbn.SOURCE_REL))
    spec = json.loads((REPO / f"assets/specs/{hbn.KIT_ID}.json").read_text(encoding="utf-8"))
    declared = {p["name"]: p for p in spec["pieces"]}
    for name, s in spec["samples"].items():
        assert s["palette"]["remap"] == hbn.SAMPLES[name]["remap"], (name, "dye differs between spec and generator")
    objs = {}
    used = {"Human_" + p for p in hb.PARTS if p != "Head"} | {hb.head_name(k) for k in hb.HEADS}
    used |= {B + n for sample, names in WORN.values() for n in option_pieces(sample, names)}
    for name in sorted(used):
        me = bpy.data.objects[name].data
        geo = items[name]["geo"]
        assert len(me.vertices) == len(geo.verts), (name, "the .blend is older than its generator")
        off = max((v.co - orc.to_blender(g)).length for v, g in zip(me.vertices, geo.verts))
        assert off < 1e-5, (name, off, "the .blend is older than its generator")
        for mat in me.materials:
            base = mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value
            assert all(abs(cc.srgb_to_linear(c) - b) < 0.002 for c, b in zip(srgb(mat.name), base)), (mat.name, "colour")
        if name in pieces:
            tris = sum(len(p.vertices) - 2 for p in me.polygons)
            assert tris == declared[name]["triangles"], (name, tris, "triangles differ from the spec")
        objs[name] = me
    return objs


def option_pieces(sample, names):
    if names is None:
        worn = [n.removeprefix(B).removesuffix("_Belly") for n in hbn.SAMPLES[sample]["pieces"]]
        names = [n for n in worn if n in TORSO]
    return tuple(names)


def add_faces(rows, key, name, me, matrix, remap=None, pick=None, iris=()):
    """Faces of one library mesh into rows[(slot, option, part, kind, channel)]. pick: polygon indices, None = all."""
    slot, option, part = key
    me = me.copy()
    me.transform(matrix)
    normals = [c.vector.copy() for c in me.corner_normals]
    mats = [m.name for m in me.materials]
    for poly in me.polygons:
        if pick is not None and poly.index not in pick:
            continue
        mat = mats[poly.material_index]
        kind, channel, colour = classify((remap or {}).get(mat, mat), poly.index in iris)
        rows.setdefault((slot, option, part, kind, channel), []).append(
            ([(name, v, me.vertices[v].co.copy()) for v in poly.vertices], [normals[i] for i in poly.loop_indices], colour))
    bpy.data.meshes.remove(me)


def head_pieces(name, me, centre):
    """(iris polygons, brow polygons, beard polygons) of a head: its islands of hair material by place."""
    hair = {i for i, m in enumerate(me.materials) if m.name == hb.HAIR}
    iris, brows, beard = set(), set(), set()
    counts = [0, 0, 0]
    for polys in islands(me):
        if me.polygons[polys[0]].material_index not in hair:
            continue
        pts = [orc.to_roblox(me.vertices[v].co) + centre for p in polys for v in me.polygons[p].vertices]
        lo, hi = hb.bbox(pts)
        mid, size = (lo + hi) / 2, hi - lo
        k = 0 if size.y < 0.08 and abs(abs(mid.x) - 0.17) < 0.02 and abs(mid.y - 0.105) < 0.02 else 1 if mid.y > 0.15 else 2
        (iris, brows, beard)[k].update(polys)
        counts[k] += 1
    assert counts == [2, 2, 4 if name.endswith("_Beard") else 0], (name, counts, "irises, brows, beard islands")
    return iris, brows, beard


def build_rows(items, objs, frames):
    rows = {}
    place = lambda n: orc.blender_matrix(frames[n][0]) @ Matrix.Diagonal((*(frames[n][1][i] for i in (0, 2, 1)), 1.0))  # noqa: E731
    for part in hb.PARTS:
        if part != "Head":
            add_faces(rows, ("body", RACE, part), "Human_" + part, objs["Human_" + part], place("Human_" + part))
    for kind in hb.HEADS:
        name = hb.head_name(kind)
        me = objs[name]
        iris, _brows, beard = head_pieces(name, me, items[name]["centre"])
        if kind == "beard":  # the plain head with a beard on it: only the beard is new
            add_faces(rows, ("beard", "full", "Head"), name, me, place(name), pick=beard)
            assert len(me.polygons) - len(beard) == len(objs[hb.head_name("plain")].polygons), "bearded head is not the plain one"
        else:
            add_faces(rows, ("face", kind.replace("-", "_"), "Head"), name, me, place(name), iris=iris)
    for (slot, option), (sample, names) in WORN.items():
        for piece in option_pieces(sample, names):
            add_faces(rows, (slot, option, items[B + piece]["host"]), B + piece, objs[B + piece], place(B + piece),
                      hbn.SAMPLES[sample]["remap"])
    return rows


def kit_object(name, faces):
    """A mesh object of the faces with the split normals of the library meshes and the vertex colour per corner."""
    index, verts, polys, normals, colours = {}, [], [], [], []
    for corners, nrm, colour in faces:
        poly = []
        for mesh, v, co in corners:
            if (mesh, v) not in index:
                index[mesh, v] = len(verts)
                verts.append(co)
            poly.append(index[mesh, v])
        polys.append(poly)
        normals += nrm
        colours += [*colour, 1.0] * len(poly)
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], polys)
    for poly in me.polygons:
        poly.use_smooth = True
    me.normals_split_custom_set(normals)
    me.color_attributes.new(ATTR, "FLOAT_COLOR", "CORNER").data.foreach_set("color", colours)
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    assert obj.name == me.name == name, (obj.name, me.name, name, "name taken or too long")
    me.calc_loop_triangles()
    return obj


# --------------------------------------------------------------------------- coverage
def allowed(choice):
    return not any(all(choice.get(k) == v for k, v in c.items()) for c in CONFLICTS)


def coverage(items, solid):
    """human_bandit's bare-skin rays for every allowed mix that differs in shape below the neck (dyes do not matter).
    solid: pieces built without the shirt's torn holes, which are meant to show skin."""
    shapes = {}
    for (slot, option), (sample, names) in WORN.items():
        if slot in ("outfit", "legs", "shins", "footwear"):
            shapes.setdefault(slot, {}).setdefault(option_pieces(sample, names), option)
    for slot in shapes:
        if slot not in NOT_RANDOM:
            shapes[slot].setdefault((), "none")
    checked, seen, errors = 0, {}, []

    def desc(worn, drop=()):
        return {"body": BODY, "swaps": [], "addons": [B + n for n in worn if n not in drop], "peg": False, "extra": True,
                "worn": set(worn)}

    every = {**items, **solid}
    for o, outfit in shapes["outfit"].items():
        for l_, legs in shapes["legs"].items():
            for s, shins in shapes["shins"].items():
                for f, footwear in shapes["footwear"].items():
                    if not allowed({"shins": shins, "footwear": footwear}):
                        continue
                    label = f"{outfit}/{legs}/{shins}/{footwear}"
                    for pose, joints in (("standing", None), ("bent", orc.BENT_POSE)):
                        rays = hbn.coverage_sample(every, None, joints, desc=desc((*o, *l_, *s, *f)))
                        checked += 1
                        for k, n in rays.items():
                            if n:
                                seen.setdefault(f"{pose} {k}", {})[label] = n
                            if n > (BENT_THIGH_RAYS if (pose, k) == ("bent", "thigh") else 0):
                                errors.append(f"{label}: {n} bare rays {pose} at {k}")
    # the check must fail when clothes are missing
    full = (*next(o for o, name in shapes["outfit"].items() if name == "ochre_tunic"), *TROUSERS)
    bare = hbn.coverage_sample(every, None, None, desc=desc(full, drop=full))
    assert all(bare.values()), ("a coverage window sees nothing", bare)
    print(f"COVERAGE {checked} checks, mixes over the limits: {len(errors)}, tolerated bare rays: {seen}")
    assert not errors, errors[:20]


# --------------------------------------------------------------------------- GLB
def write_glb(path, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_apply=False,
                              export_yup=True, export_normals=True, export_materials="NONE",
                              export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True,
                              export_animations=False, export_skins=False, export_cameras=False, export_lights=False)


def check_glb(path, expected):
    """Read the written file back: upload limits, node names, triangles, COLOR_0. expected: mesh name -> triangles."""
    data = path.read_bytes()
    assert len(data) < MAX_FILE_BYTES, f"{path.name}: {len(data)} bytes is over the {MAX_FILE_BYTES} byte limit"
    g = json.loads(data[20:20 + struct.unpack_from("<I", data, 12)[0]])
    found = {}
    for n in g["nodes"]:
        assert not {"rotation", "scale", "translation", "matrix"} & set(n), (n["name"], "node is not at identity")
        prims = g["meshes"][n["mesh"]]["primitives"]
        assert all("COLOR_0" in p["attributes"] for p in prims), (n["name"], "no COLOR_0")
        found[n["name"]] = sum(g["accessors"][p["indices"]]["count"] for p in prims) // 3
    assert found == expected, "mesh names or triangle counts in the GLB differ from the scene"
    worst = max(found, key=found.get)
    assert found[worst] <= MAX_MESH_TRIANGLES, (worst, found[worst], "triangles, over the limit")
    return len(data), worst, found[worst]


# --------------------------------------------------------------------------- manifest
def lua(v, indent=0, used=0):
    """Luau literal as stylua leaves it: tables of tables expanded, plain lists on one line while they fit.
    used: characters already on the line behind the indentation (key and trailing comma)."""
    if isinstance(v, str):
        return json.dumps(v)
    if isinstance(v, (int, float)):
        return repr(round(v, 4) + 0)
    if not v:
        return "{}"
    pad = "\t" * (indent + 1)
    if isinstance(v, (list, tuple)):
        if all(isinstance(x, (str, int, float)) for x in v):
            line = "{ " + ", ".join(lua(x) for x in v) + " }"
            if indent * 4 + used + len(line) <= COLUMN_WIDTH:
                return line
        items = [f"{pad}{lua(x, indent + 1, 1)}," for x in v]
    else:
        items = []
        for k, x in v.items():
            key = k if k.isidentifier() else f"[{json.dumps(k)}]"
            items.append(f"{pad}{key} = {lua(x, indent + 1, len(key) + 4)},")
    return "\n".join(["{", *items, "\t" * indent + "}"])


def make_manifest(glb_name, rows, names, objects, items, cf, worst, tris):
    scale = hb.BODY_TYPES[BODY]
    base = {p: items[hb.head_name("plain") if p == "Head" else "Human_" + p] for p in hb.PARTS}
    centre = {p: cf[p].translation for p in hb.PARTS}
    body = {}
    for p in hb.PARTS:
        s = Vector(scale[p])
        body[p] = {"size": list(base[p]["size"] * s), "attachments": {
            a: list((hb.att(p, a) - base[p]["centre"]) * s) for a in hb.RIG["parts"][p]["attachments"]}}
    root = centre["LowerTorso"].y + body["LowerTorso"]["attachments"]["RootRigAttachment"][1]
    boxes = {n: hb.bbox([orc.to_roblox(v.co) for v in objects[n].data.vertices]) for n in names}
    meshes = {}
    for n, (_slot, _option, part, kind, channel) in names.items():
        lo, hi = boxes[n]
        row = {"part": part, "kind": kind}
        if channel:
            row["tint"] = channel
        row.update(offset=list((lo + hi) / 2 - centre[part]), size=list(hi - lo),
                   triangles=len(objects[n].data.loop_triangles))
        meshes[n] = row
    of = lambda slot, option: [n for n, k in names.items() if k[:2] == (slot, option)]  # noqa: E731
    hip = lambda keys: root - min(boxes[n][0].y for n in keys if names[n][2].endswith("Foot"))  # noqa: E731
    all_body = of("body", RACE)
    slots = {"body": {"meshes": all_body}}
    slots["face"] = {"default": "plain", "order": list(FACES), "options": {
        f: {"description": text, "meshes": of("face", kind.replace("-", "_")) + (of("face", extra) if extra else [])}
        for f, (text, kind, extra) in FACES.items()}}
    barefoot = hip(all_body)
    for slot in OPTIONAL:
        found = ["full"] if slot == "beard" else [o for s, o in WORN if s == slot]
        options = {}
        for o in (*found, "none"):
            options[o] = {"meshes": of(slot, o)}
            if slot == "outfit":
                options[o] = {"name": NAMES[o], "hipHeight": barefoot, "replacesBody": [], **options[o]}
            if slot == "footwear":
                options[o]["hipHeight"] = hip(options[o]["meshes"] or all_body)
        order = found if slot in NOT_RANDOM else [*found, "none"]
        slots[slot] = {"default": order[0] if slot in NOT_RANDOM else "none", "order": order, "options": options}
    colours = {k: list(v) for k, v in HAIR_COLOURS.items()}
    return {
        "race": RACE, "label": LABEL, "glb": glb_name, "triangleMax": {"mesh": worst, "triangles": tris},
        "body": body, "meshes": meshes, "slots": slots,
        "conflicts": CONFLICTS, "hairColours": colours,
        "skinTones": {t: {"skin": list(rgb), "skinShade": list(hb.STUBBLE_TONES[t])} for t, rgb in hb.SKIN_TONES.items()},
        "presets": [{"id": pid, **dict(zip(PRESET_KEYS, row)), "hair": colours[row[-1]], "hairSide": colours[row[-1]]}
                    for pid, row in PRESETS.items()],
    }


HEADER = """--!strict
-- Generated by tools/gen/characters/export_bandit_kit.py. Studs, Roblox axes (front -Z, left -X).
-- Shape of KitManifest.luau; hairstyle, legs, shins and footwear are the optional slots of a human kit.
-- body: transparent R15 part size and attachments. meshes: offset = mesh centre relative to the body part centre.
-- MeshPart.Color: tint skin/skinShade from skinTones, hair in RGB 0-255, white for fixed meshes.
-- order: what a random bandit may wear. conflicts: pairs that must not be worn together.
"""


# --------------------------------------------------------------------------- contact sheet
def layers(manifest, choice):
    """Mesh names of a choice, as KitRules.plan picks them."""
    slots = manifest["slots"]
    out = slots["body"]["meshes"] + slots["face"]["options"][choice["face"]]["meshes"]
    for slot in OPTIONAL:
        if not (slot == "hairstyle" and choice["headgear"] != "none"):
            out += slots[slot]["options"][choice[slot]]["meshes"]
    return out


def random_mixes(manifest, count, seed):
    rng, out = random.Random(seed), []
    while len(out) < count:
        c = {s: rng.choice(manifest["slots"][s]["order"]) for s in SLOTS if s != "body"}
        c["skinTone"], c["hair"] = rng.choice(list(manifest["skinTones"])), rng.choice(list(manifest["hairColours"]))
        if allowed(c):
            out.append(c)
    return out


def render(manifest, glb, items, out_dir, seed, threads):
    """Random mixes put together from the WRITTEN GLB with the manifest's tints: front, turned to the rear, bent."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb))
    library = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
    assert set(library) == set(manifest["meshes"]), "imported names"
    mat = bpy.data.materials.new("Kit")
    mat.use_nodes = True
    attribute = mat.node_tree.nodes.new("ShaderNodeAttribute")
    attribute.attribute_name = "Tinted"
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.85
    mat.node_tree.links.new(attribute.outputs["Color"], bsdf.inputs["Base Color"])
    cf = {k: hb.assemble(items, BODY, pose=p)[1] for k, p in (("stand", None), ("bent", orc.BENT_POSE))}
    sheet = bpy.data.collections.new("PREVIEW")
    bpy.context.scene.collection.children.link(sheet)
    mixes = random_mixes(manifest, 8, seed)
    for i, c in enumerate(mixes):
        print(f"MIX {i + 1}", json.dumps(c))
        tone = manifest["skinTones"][c["skinTone"]]
        tints = {"skin": tone["skin"], "skinShade": tone["skinShade"], "hair": manifest["hairColours"][c["hair"]]}
        for n in layers(manifest, c):
            row = manifest["meshes"][n]
            me = library[n].data.copy()
            tint = [v / 255 for v in tints[row["tint"]]] if "tint" in row else (1, 1, 1)
            source = me.color_attributes[0]
            values = [cc.srgb_to_linear(v.color[k] * tint[k]) if k < 3 else 1.0 for v in source.data for k in range(4)]
            me.color_attributes.new("Tinted", "FLOAT_COLOR", source.domain).data.foreach_set("color", values)
            me.materials.clear()
            me.materials.append(mat)
            for r, (pose, turn) in enumerate((("stand", 0), ("stand", 150), ("bent", 38))):
                o = bpy.data.objects.new(f"{i}{r}{n}", me)
                sheet.objects.link(o)
                part = row["part"]
                pose_m = orc.blender_matrix(cf[pose][part] @ cf["stand"][part].inverted())
                o.matrix_world = (Matrix.Translation(((i - 3.5) * 1.15, 0, (2 - r) * 1.85))
                                  @ Matrix.Rotation(math.radians(turn), 4, "Z") @ pose_m @ library[n].matrix_world)
    for o in library.values():
        o.hide_render = True
    bpy.context.view_layer.update()
    lo, hi = orc.world_bounds(sheet)
    for f in cc.render_views(out_dir, "mixes-", lo, hi, views=("front",),
                             resolution=(2600, round(2600 * (hi.z - lo.z) / (hi.x - lo.x))), threads=threads, samples=24,
                             margin=1.03):
        print("RENDER", f)


def main():
    p = argparse.ArgumentParser(prog="export_bandit_kit.py")
    p.add_argument("--out", default=str(REPO / "assets/export/bandit-kit-v1"))
    p.add_argument("--manifest", default=str(REPO / "src/server/KitManifestBandit.luau"))
    p.add_argument("--render", default=None)
    p.add_argument("--seed", type=int, default=7)
    p.add_argument("--threads", type=int, default=8)
    args = p.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)

    items = hb.make_geos()
    pieces = hbn.make_pieces(items)
    hbn.HOLES = False
    solid = hbn.make_pieces(items)
    hbn.HOLES = True
    items.update(pieces)
    hb.weather_heads(items)  # after the fits, as human_bandit.build
    coverage(items, solid)

    objs = read_library(items, pieces)
    placed, _ = hb.assemble(items, BODY, addons=[n for n in objs if n not in {"Human_" + q for q in hb.PARTS}])
    frames = {n: (m, s) for n, m, _v, s in placed}
    cf = {q: frames["Human_" + q][0] for q in hb.PARTS}
    rows = build_rows(items, objs, frames)
    ordered = sorted(rows, key=lambda k: (SLOTS.index(k[0]), hb.PARTS.index(k[2]), ks.mesh_name(*k)))
    names = {ks.mesh_name(*k): k for k in ordered}
    assert len(names) == len(rows), "two meshes share a name"
    objects = {n: kit_object(n, rows[k]) for n, k in names.items()}
    glb = out / f"kit_{RACE}.glb"
    write_glb(glb, list(objects.values()))
    expected = {n: len(o.data.loop_triangles) for n, o in objects.items()}
    size, worst, tris = check_glb(glb, expected)
    manifest = make_manifest(glb.name, rows, names, objects, items, cf, worst, tris)
    text = f"{HEADER}return {lua(manifest)}\n"
    assert len(text) < MAX_SOURCE_CHARS, "manifest is over the limit of Script.Source"
    Path(args.manifest).write_text(text, encoding="utf-8", newline="\n")
    print(f"KIT {RACE}: {len(expected)} meshes, {size} bytes, {sum(expected.values())} triangles in all, max {tris} ({worst}), "
          f"manifest {len(text)} characters")
    worn = {pid: layers(manifest, dict(zip(PRESET_KEYS, row))) for pid, row in PRESETS.items()}
    print("PRESETS", {pid: (len(n), sum(expected[x] for x in n)) for pid, n in worn.items()})
    if args.render:
        render(manifest, glb, items, Path(args.render).resolve(), args.seed, args.threads)


if __name__ == "__main__":
    main()
