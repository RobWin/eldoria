"""Pure rules of the modular race kit (export_hero.py --kit): which slot and tint a face belongs to, mesh names, colourway
dedupe and the Luau writer. No bpy, so it runs under any Python (test_kit_split.py).

A mesh is named <slot>__<option>__<Part>__<skin|hair|fixed>. skin and hair vertex colours are RATIOS to one tint colour
(MeshPart.Color); the second tone of a kind (skin shade: lips, creases; side hair: brows, grey braids) is a mesh of its own
under <option>.shade / <option>.side, so that every preset's colours come back exactly. fixed meshes keep their baked colour.
"""
import json

# base material (mesh slot, before the object-linked recolour) -> (kind, tint channel)
SKIN_CHANNELS = {"Orc_Body_Skin": ("skin", "skin"), "Orc_Body_SkinDark": ("skin", "skinShade")}
HAIR_CHANNELS = {"DwarfH_Beard": ("hair", "hair"), "DwarfH_BeardGrey": ("hair", "hairSide")}
SUFFIX = {"skinShade": ".shade", "hairSide": ".side"}
SKIN_TONE_PREFIX = "OrcV_Skin"  # OrcV_Skin_<tone>, OrcV_SkinDark_<tone>: the effective material of bare skin


def classify(base, effective):
    """(kind, channel) of a face. Skin covered by a cloth override (skinOverrides) is a fixed, baked colour."""
    if base in SKIN_CHANNELS:
        return SKIN_CHANNELS[base] if effective.startswith(SKIN_TONE_PREFIX) else ("fixed", None)
    return HAIR_CHANNELS.get(base, ("fixed", None))


def ratio(colour, tint):
    """Vertex colour that MeshPart.Color = tint multiplies back to colour (both sRGB 0..1)."""
    out = []
    for c, t in zip(colour, tint):
        if t <= 0 or c > t + 1e-6:
            raise ValueError(f"colour {colour} cannot be a ratio of tint {tint}")
        out.append(min(c / t, 1.0))
    return out


def short_id(preset_id):
    """dwarf_forgemaster_v1 -> forgemaster"""
    return preset_id.split("_", 1)[1].rsplit("_v", 1)[0]


def slot_of(part, style, options):
    """(slot, option) of a module. style None = body module (its body style in options["face"] on the Head).
    options: {"face": [...], "headgear": [...], "beard": [...]}; every other garment belongs to the outfit (option None)."""
    if style is None:
        return ("face", None) if part == "Head" else ("body", None)
    for slot in ("headgear", "beard"):
        if style in options[slot]:
            return slot, style
    return "outfit", None


def mesh_name(slot, option, part, kind, channel, colourway=None):
    tail = SUFFIX.get(channel, "") + (f".{colourway}" if colourway else "")
    return f"{slot}__{option}{tail}__{part}__{kind}"


def content_key(faces):
    """Order-free identity of a mesh: faces = [(positions, colour, payload)]."""
    return tuple(sorted((tuple(p), tuple(c)) for p, c, _payload in faces))


def partition(presets, override_parts=()):
    """presets: {preset id: {(slot, option, part, kind, channel): faces}}, override_parts: {(preset id, part)} whose whole body
    part belongs to the outfit (skinOverrides). Body faces of fixed colour stay in the body only when every preset has the
    same ones, otherwise they go to the preset's outfit. Identical meshes are stored once.
    Returns ({mesh name: (key, faces)}, {preset id: [mesh names]})."""
    moved = {(k[2], k[3], k[4]) for rows in presets.values() for k in rows if k[0] == "body" and k[3] == "fixed"
             and len({content_key(r.get(k, [])) for r in presets.values()}) > 1}
    per = {}
    for pid, rows in presets.items():
        out = per[pid] = {}
        for (slot, option, part, kind, channel), faces in rows.items():
            if slot == "body" and ((part, kind, channel) in moved or (pid, part) in override_parts):
                slot, option = "outfit", short_id(pid)
            out.setdefault((slot, option, part, kind, channel), []).extend(faces)
    variants = {}  # key -> {content: (colourway, faces)}, in preset order
    for pid, rows in per.items():
        for k, faces in rows.items():
            variants.setdefault(k, {}).setdefault(content_key(faces), (short_id(pid), faces))
    meshes, names = {}, {}
    for k, found in variants.items():
        for content, (way, faces) in found.items():
            name = mesh_name(*k, way if len(found) > 1 and k[0] != "outfit" else None)
            if name in meshes:
                raise ValueError(f"two different meshes named {name}")
            meshes[name] = (k, faces)
            names[(k, content)] = name
    return meshes, {pid: [names[(k, content_key(f))] for k, f in rows.items()] for pid, rows in per.items()}


def lua(v, indent=0):
    """Deterministic Luau literal of dict (keys in insertion order), list, str, bool and numbers."""
    pad = "\t" * (indent + 1)
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return json.dumps(v)  # plain ASCII ids and names
    if isinstance(v, (int, float)):
        return repr(round(v, 4) + 0)
    if isinstance(v, (list, tuple)):
        if all(isinstance(x, (str, int, float)) for x in v):
            return "{ " + ", ".join(lua(x) for x in v) + " }" if v else "{}"
        items = [pad + lua(x, indent + 1) + "," for x in v]
    else:
        items = [f"{pad}{k if k.isidentifier() else '[' + json.dumps(k) + ']'} = {lua(x, indent + 1)}," for k, x in v.items()]
    return "\n".join(["{", *items, "\t" * indent + "}"]) if items else "{}"
