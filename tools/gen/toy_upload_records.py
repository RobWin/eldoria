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
