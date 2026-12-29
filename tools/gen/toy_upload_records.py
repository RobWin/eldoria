"""Upload and collision records of the 38 first toy nature kit assets (pure data, no Blender import).

Source: the upload session of 2026-12-28 (every asset uploaded once, moderation Approved; loads in Studio with one mesh and the expected size at scale 1)
and its collision test (unsaved local baseplate, server-owned R15 rig, 12 Humanoid:MoveTo runs per model). toy_common.apply_records(ASSETS) copies the
entries into the generator configs, so `--sidecars-only` regeneration keeps them. No creator ids or local paths belong in here.
"""
from __future__ import annotations

RECORDS = {
    "env-toy-autumn-oak-a": {"asset": "71802743126710", "collider": "mesh CanCollide false; invisible collider Part 8.6x12x8.6, offset x0 z+0.3", "verified": "passed 0, stopped 12"},
    "env-toy-bush-a": {"asset": "75586948956763", "collider": "mesh CanCollide false; invisible collider Part 4.9x3.4x5.0", "verified": "passed 0, stopped 12"},
    "env-toy-bush-flowering-a": {"asset": "110351329945803", "collider": "mesh CanCollide false; invisible collider Part 5.0x3.6x5.0", "verified": "passed 0, stopped 12"},
    "env-toy-dwarf-berry-bush-a": {"asset": "129383324317309", "collider": "mesh CanCollide false; invisible collider Part 5.6x3.7x5.8", "verified": "passed 0, stopped 12"},
    "env-toy-dwarf-heather-a": {"asset": "86205324417711", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-dwarf-snow-spruce-a": {"asset": "116196814404331", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 10.8x12x10.8", "verified": "passed 0, stopped 12"},
    "env-toy-elf-blossom-tree-a": {"asset": "125992314847866", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 3.8x12x3.7, offset x0 z+0.1", "verified": "passed 8, stopped 4"},
    "env-toy-elf-bush-a": {"asset": "102319730213340", "collider": "mesh CanCollide false; invisible collider Part 4.3x7.6x4.5", "verified": "passed 0, stopped 12"},
    "env-toy-elf-flower-a": {"asset": "82816116689539", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-flower-blue-a": {"asset": "131211668829734", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-flower-pink-a": {"asset": "129093372830152", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-flower-white-a": {"asset": "80271967214604", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-grass-tuft-a": {"asset": "92699923201286", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-ground-dirt-path": {"asset": "140062495978484", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-ground-edge-inner-corner": {"asset": "96582435650546", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-ground-edge-outer-corner": {"asset": "101421955135069", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-ground-edge-straight": {"asset": "90043659445970", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-ground-grass": {"asset": "70380733457806", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-hedge-corner": {"asset": "95633418342946", "collider": "mesh CanCollide false; two parts: 5.63x3.53x2.81 at (0,1.77,-1.4) and 2.81x3.53x2.81 at (+1.4,1.77,+1.4)", "verified": "passed 0, stopped 12"},
    "env-toy-hedge-straight": {"asset": "131645422161790", "collider": "mesh CanCollide false; invisible collider Part 8.1x4.1x2.8 (the mesh size)", "verified": "passed 0, stopped 12"},
    "env-toy-kerb-stone": {"asset": "78265153962575", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-oak-a": {"asset": "93750386902869", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 9.6x12x9.6, offset x+0.2 z+0.2", "verified": "passed 0, stopped 12"},
    "env-toy-oak-b": {"asset": "127816647784002", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 7.5x12x7.5, offset x+1.4 z-0.4", "verified": "passed 2, stopped 10"},
    "env-toy-oak-large-a": {"asset": "102541649472448", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 20.2x12x20.3 (includes root flare; trunk above roots is 10.9x10.9)", "verified": "passed 0, stopped 12"},
    "env-toy-oak-small-a": {"asset": "92439538092860", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 4.8x12x4.1, offset x-0.4 z+0.1", "verified": "passed 0, stopped 12"},
    "env-toy-orc-crooked-tree-a": {"asset": "86637716469699", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 4.4x12x3.3, offset x+1.2 z-1.5", "verified": "passed 4, stopped 8"},
    "env-toy-orc-flower-robust-a": {"asset": "102852877078383", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-orc-rough-tuft-a": {"asset": "91238657362438", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-orc-thorn-bush-a": {"asset": "105049002691466", "collider": "mesh CanCollide false; invisible collider Part 5.8x3.6x6.2", "verified": "passed 0, stopped 12"},
    "env-toy-paving-cobble": {"asset": "100409584249037", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-paving-flagstone": {"asset": "91767946541070", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-paving-stone-slab": {"asset": "71236873467347", "collider": "keep CanCollide true, Default fidelity", "verified": ""},
    "env-toy-pebbles-a": {"asset": "120218549216313", "collider": "CanCollide false", "verified": "passed 12, stopped 0"},
    "env-toy-rock-chunk-a": {"asset": "120789872498352", "collider": "CanCollide true (Default is fine)", "verified": ""},
    "env-toy-rock-group-a": {"asset": "98440846072262", "collider": "CanCollide true, PreciseConvexDecomposition", "verified": ""},
    "env-toy-spruce-a": {"asset": "102842833502354", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 14.8x12x14.8", "verified": "passed 0, stopped 12"},
    "env-toy-spruce-b": {"asset": "131813423782189", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 11.0x12x12.7", "verified": "passed 0, stopped 12"},
    "env-toy-spruce-small-a": {"asset": "89526317735217", "collider": "mesh CanCollide false (mesh made with PreciseConvexDecomposition); invisible anchored collider Part 7.9x12x7.9", "verified": "passed 0, stopped 12"},
}

UPLOAD_DATE = "2026-12-28"
SETUP = "Studio set-up: MeshPart.Color = white (the import is grey otherwise, the vertex colours tint it) and Anchored = true."


def status_note(aid):
    r = RECORDS[aid]
    tested = f" Walk test with this setting: {r['verified']}." if r["verified"] else ""
    return (f"Uploaded {UPLOAD_DATE}: Roblox asset {r['asset']}, moderation Approved; loads in Studio as one mesh at the expected size (scale 1); not placed in a game place by this session. "
            f"{SETUP} Recommended collision (local test {UPLOAD_DATE}, unsaved baseplate, 12 R15 rig runs): {r['collider']}.{tested}")


def studio_status(aid):
    r = RECORDS[aid]
    return (f"uploaded {UPLOAD_DATE} (Roblox asset {r['asset']}, Approved; one mesh, expected size at scale 1); not placed in a game place. "
            f"Needs MeshPart.Color = white and Anchored = true; collision: {r['collider']}")


def approval(aid):
    return f"uploaded and Approved by moderation ({UPLOAD_DATE}, asset {RECORDS[aid]['asset']}); owner review of the look pending; not placed in a game place"


# ---------------------------------------------------------------- replacement vegetation (batches A to C, 74 assets)
# Uploaded with the owner's approval, moderation Approved. Not loaded or checked in Studio by this session: size, colours and collision are unverified.
# The collider text follows the collision test of the first 38 assets by kind (it was not run on these assets).
REPLACEMENTS = {
    "env-toy-berry-bush-a": "80123631796007",
    "env-toy-berry-bush-b": "103906662077666",
    "env-toy-birch-a": "84451487130879",
    "env-toy-birch-b": "138551681945130",
    "env-toy-birch-small-a": "115010487769059",
    "env-toy-bluebell-a": "114079701935761",
    "env-toy-bramble-a": "139479816855171",
    "env-toy-bramble-b": "79221904586351",
    "env-toy-buttercup-a": "79591786967025",
    "env-toy-cattails-a": "109063612109653",
    "env-toy-clover-a": "110766635425825",
    "env-toy-daisy-a": "84155504849219",
    "env-toy-dwarf-alpine-cushion-a": "70419161443818",
    "env-toy-dwarf-alpine-willow-a": "96387672199073",
    "env-toy-dwarf-alpine-willow-a-snow": "119002781496748",
    "env-toy-dwarf-alpine-willow-b": "78080749263203",
    "env-toy-dwarf-alpine-willow-b-snow": "138952669165463",
    "env-toy-dwarf-edelweiss-a": "117646258982687",
    "env-toy-dwarf-frost-birch-a": "79539403897316",
    "env-toy-dwarf-frost-birch-a-snow": "136678102237424",
    "env-toy-dwarf-frost-fern-a": "136114330957894",
    "env-toy-dwarf-frost-heather-a": "101944185228524",
    "env-toy-dwarf-frost-heather-b": "125023490349535",
    "env-toy-dwarf-gentian-a": "128525425140313",
    "env-toy-dwarf-lichen-patch-a": "112131531990064",
    "env-toy-dwarf-mountain-pine-a": "81623544254250",
    "env-toy-dwarf-mountain-pine-a-snow": "93009795501826",
    "env-toy-dwarf-mountain-pine-b": "110546519086846",
    "env-toy-dwarf-mountain-pine-b-snow": "110407609743758",
    "env-toy-dwarf-pine-litter-a": "88584771905234",
    "env-toy-dwarf-snow-grass-a": "70369773636855",
    "env-toy-dwarf-snow-grass-b": "118930746418940",
    "env-toy-elf-glow-fern-a": "105130925263459",
    "env-toy-elf-glow-moss-a": "75925140392281",
    "env-toy-elf-lumen-blossom-tree-a": "72441098333671",
    "env-toy-elf-lumen-hazel-a": "133025473013378",
    "env-toy-elf-moon-lily-pads-a": "134446683553881",
    "env-toy-elf-moon-willow-a": "85426799429873",
    "env-toy-elf-moonbell-a": "125671025172348",
    "env-toy-elf-petal-litter-a": "80463843792668",
    "env-toy-elf-silver-grass-a": "93531981673986",
    "env-toy-elf-silver-grass-b": "132643968132868",
    "env-toy-elf-silver-reeds-a": "140423135066804",
    "env-toy-elf-silver-sapling-a": "115657264402724",
    "env-toy-elf-silverleaf-tree-a": "98789990278053",
    "env-toy-elf-silverleaf-tree-b": "107730962017952",
    "env-toy-elf-spirit-lily-a": "82620522859743",
    "env-toy-elf-starberry-bush-a": "126450030871312",
    "env-toy-elf-starberry-bush-b": "111978574541171",
    "env-toy-elf-starflower-a": "75111508065997",
    "env-toy-fern-a": "108099477484943",
    "env-toy-fern-b": "104422984735163",
    "env-toy-foxglove-a": "93390789037988",
    "env-toy-fruit-tree-a": "116583098691263",
    "env-toy-hazel-a": "133026740159167",
    "env-toy-hazel-b": "74937690252450",
    "env-toy-holly-a": "71258404560303",
    "env-toy-holly-b": "115352364684263",
    "env-toy-lavender-a": "124265620634362",
    "env-toy-leaf-litter-a": "113065586888588",
    "env-toy-leaf-litter-b": "125050742075266",
    "env-toy-lily-pads-a": "76481261323476",
    "env-toy-moss-patch-a": "91367354310692",
    "env-toy-poppy-a": "133943948800769",
    "env-toy-reeds-a": "135073839870093",
    "env-toy-rock-boulder-a": "81686797221258",
    "env-toy-rock-outcrop-a": "97100721619286",
    "env-toy-rock-standing-a": "92809241078546",
    "env-toy-rock-stepping-a": "82973277868611",
    "env-toy-sunflower-a": "136483637602157",
    "env-toy-tall-grass-a": "95382416520857",
    "env-toy-wildmix-a": "91637030121706",
    "env-toy-wildmix-b": "92435161424957",
    "env-toy-willow-a": "92670139865077",
}

KIND_COLLIDER = {
    "tree": "mesh CanCollide false; invisible anchored collider Part sized to the trunk proxy of the spec, standing on the ground",
    "shrub": "mesh CanCollide false; invisible collider Part about the mesh footprint and height from the spec dimensions",
    "plant": "CanCollide false (walk-through)",
    "rock": "CanCollide true (solid, low rocks may be stepped on); use the Box or Hull proxies of the spec if the default collision is too wide",
}


def kind_of(is_rock, has_trunk_proxy, tags):
    """Collider kind of a replacement asset: rock, tree (trunk proxy), shrub (bush, hazel, holly, bramble, berry) or plant (everything else)."""
    if is_rock:
        return "rock"
    if has_trunk_proxy:
        return "tree"
    if "heather" in tags:                                            # low heather is walk-through like env-toy-dwarf-heather-a (tested: CanCollide false)
        return "plant"
    return "shrub" if any(t in ("shrub", "bush", "hedge") for t in tags) else "plant"


def replacement_status_note(aid, kind):
    return (f"Uploaded {UPLOAD_DATE} with the owner's approval: Roblox asset {REPLACEMENTS[aid]}, moderation Approved; not loaded or checked in Studio by this session "
            f"(size, colours and collision unverified). {SETUP} Recommended collision by kind (from the collision test of the first 38 assets, not tested on this asset): {KIND_COLLIDER[kind]}.")


def replacement_studio_status(aid, kind):
    return (f"uploaded {UPLOAD_DATE} (Roblox asset {REPLACEMENTS[aid]}, Approved); not loaded or checked in Studio. "
            f"Needs MeshPart.Color = white and Anchored = true; collision by kind: {KIND_COLLIDER[kind]}")


def replacement_approval(aid):
    return f"uploaded with the owner's approval and Approved by moderation ({UPLOAD_DATE}, asset {REPLACEMENTS[aid]}); owner review of the look pending; not loaded or checked in Studio"


# ---------------------------------------------------------------- new tree set (tools/gen/toy_trees.py, 30 assets)
# Uploaded 2026-12-29 with the owner's approval, moderation Approved. Not placed in a game place, not checked in Studio by this session.
TREE_UPLOAD_DATE = "2026-12-29"
_TREE_IDS = {
    ("broadleaf", "small"): "117646703447961 118568242567718 114425171866629 118236776007518 128374277707741",
    ("broadleaf", "medium"): "92840385172876 106163257698803 73657250449639 122096183260288 123458378188426",
    ("broadleaf", "large"): "109101832934232 119843834202508 138744011810306 82497250608285 117205901877070",
    ("conifer", "small"): "129378339947176 125127149288527 80530226189041 107197374636731 104527902152663",
    ("conifer", "medium"): "139392688595491 84578152339192 129399075695046 78281215813676 72352015421035",
    ("conifer", "large"): "121777590513324 83171990763864 119742932762735 123427803701903 94699245236990",
}
TREES = {f"env-toy-{k}-{z}-{s}": a for (k, z), ids in _TREE_IDS.items() for s, a in zip(("summer", "spring", "autumn", "snow", "burnt"), ids.split())}
TREE_COLLIDER = "mesh CanCollide false; invisible anchored collider Part sized to the trunk proxy of the spec, standing on the ground (the visual mesh is NOT collidable)"


def tree_status_note(aid):
    return (f"Uploaded {TREE_UPLOAD_DATE} with the owner's approval: Roblox asset {TREES[aid]}, moderation Approved; not placed in a game place, not checked in Studio by this session "
            f"(size, colours and collision unverified). {SETUP} Recommended collision: {TREE_COLLIDER}.")


def tree_studio_status(aid):
    return (f"uploaded {TREE_UPLOAD_DATE} (Roblox asset {TREES[aid]}, Approved); not placed in a game place, not checked in Studio. "
            f"Needs MeshPart.Color = white and Anchored = true; collision: {TREE_COLLIDER}")


def tree_approval(aid):
    return f"uploaded with the owner's approval and Approved by moderation ({TREE_UPLOAD_DATE}, asset {TREES[aid]}); owner review of the look pending; not placed in a game place, not checked in Studio"
