"""Six ready-made human bandits (a..f) as GLB + JSON: Robelior base body + bandit head + the bandit clothing set.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_robelior_bandit_figure.py -- --clothing DIR --out DIR [--previews DIR] [--only a,b] [--version vN] [--res N] [--samples N]

Clothes: clothing_lib.py, clothing_human.py and clothing_bandit.py of source commit 290972c2 (branch feat/clothing-kits). They are not part of this
branch: --clothing names a directory with these three files; it is searched after tools/gen/characters, so the body libraries are the ones here.
Heads: robelior_bandit_heads.build_heads (already on the shared head: no carry()). Beards are ratios to the hair colour, hair to its own tint.
clothing_bandit.build() returns garments that are already placed on the human rig, bake_kit() places again: the unplaced vertices (base_v) are put
back first, and the baked garments must then land exactly where the clothing set placed them, on the same body. Its neutral face is not used.
File format, checks and pictures: finish() in export_robelior_race_figure.py.
"""
import argparse
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_robelior_kit as K  # noqa: E402
import export_robelior_race_figure as X  # noqa: E402
import robelior_bandit_heads as BH  # noqa: E402
import robelior_head as HD  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_lib as T  # noqa: E402

BASIC = {"outfit": "bandit_jerkin", "legs": "bandit_trousers", "footwear": "bandit_boots", "belt": "bandit_belt"}
HOOD, MASK, CAPE = ("headgear", "bandit_hood"), ("headgear", "bandit_face_cloth"), ("cape", "bandit_ragged")
PADS, BRACERS, GLOVES = ("shoulders", "bandit_pads"), ("bracers", "bandit_leather"), ("gloves", "bandit_wraps")
# id -> label, head options, hair colour, skin tone, extra garments, sides of the shoulder pads
FIGURES = {
    "a": ("hooded enforcer", dict(face="bandit_grim", hairstyle="bandit_stubble_bald", beard="bandit_handlebar"), "dark_brown", "human_light", {HOOD, PADS, BRACERS}, ("Left", "Right")),
    "b": ("raider with dreadlocks", dict(face="bandit_stubble", hairstyle="bandit_dreads", headband="bandit_dark_studded", earring="bandit_fang"), "brown", "human_brown", {CAPE, PADS, GLOVES, BRACERS}, ("Right",)),
    "c": ("masked thief", dict(face="bandit_sneer", hairstyle="bandit_stubble_bald"), "red", "human_fair", {HOOD, MASK, CAPE, GLOVES, BRACERS}, ()),
    "d": ("one-eyed smuggler", dict(face="bandit_patched", hairstyle="bandit_topknot", beard="bandit_goatee", earring="bandit_gold_hoop"), "black", "human_tan", {PADS, GLOVES}, ("Left", "Right")),
    "e": ("scarred cutthroat", dict(face="bandit_scarred", hairstyle="bandit_mohawk", earring="bandit_iron_pair"), "red", "human_light", {BRACERS}, ()),
    "f": ("old wolf", dict(face="bandit_weathered", hairstyle="bandit_long_greasy", beard="bandit_bushy"), "grey", "human_light", {CAPE, PADS, BRACERS}, ("Left",)),
}
for _look in (q[1] for q in FIGURES.values()):
    assert not (_look["face"] == "bandit_patched" and "eyepatch" in _look), "the patched face has its own eyepatch"


def points(comps):
    return np.vstack([c.v for c in comps])


def build(CB):
    """(rig, baked meshes of body, heads and garments); stops when the garments and this body do not belong together."""
    B = CB.build()
    f, base, rig, kit = B["f"], B["rb"], B["rr"], R.Kit()
    human = R.Rig(R.fit_scales("human"))
    for p in human.centre:
        assert (human.centre[p] - rig.centre[p]).length < 1e-5, (p, "the clothing set uses another human rig")
    R.body(kit, f)
    R.ears(kit, f)
    HD.carry(R.head_form(f), kit.rows[("ears", "standard", "Head", "skin")])
    body_keys = [k for k in kit.rows if k[0] == "body"]
    for k, comps in BH.build_heads(f).rows.items():
        assert k not in kit.rows, k
        kit.rows[k] = comps
    placed = {k: points(v) for k, v in B["kit"].rows.items()}
    for k, comps in B["kit"].rows.items():
        assert k not in kit.rows, k
        i = 0
        for c in comps:
            c.v = B["base_v"][k][i:i + len(c.v)].copy()
            i += len(c.v)
        assert i == len(B["base_v"][k]), (k, "vertex count changed")
        kit.rows[k] = comps
    meshes = K.bake_kit(kit, base, rig)
    by_key = {m["key"]: m for m in meshes.values()}
    for k in body_keys:
        d = np.abs(points(kit.rows[k]) - points(B["body"].rows[k])).max()
        assert d < 1e-5, (k, d, "body differs from the body the clothes were made on")
    worst = 0.0
    for k, v in placed.items():
        d = float(np.abs(by_key[k]["v"] - v).max())
        assert d < 1e-5, (k, d, "garment is not where the clothing set placed it")
        worst = max(worst, d)
    # independent of the clothing script's own numbers: garments of a limb or the trunk enclose the body part they are worn on
    for slot, part in (("outfit", "UpperTorso"), ("legs", "LeftUpperLeg"), ("legs", "RightLowerLeg"), ("footwear", "LeftFoot"), ("footwear", "RightFoot"), ("bracers", "LeftLowerArm")):
        g = next(m["v"] for k, m in by_key.items() if k[0] == slot and k[2] == part)
        b = np.vstack([m["v"] for k, m in by_key.items() if k[0] == "body" and k[2] == part])
        gap = np.r_[b.min(0)[:2] - g.min(0)[:2], g.max(0)[:2] - b.max(0)[:2]].min()
        assert gap > 0, (slot, part, gap, "garment does not enclose the body")
    print(f"ALIGNED {len(placed)} garment rows, largest difference {worst:.2e} studs")
    return rig, meshes


def through_hood(meshes, names, rig):
    """Largest distance (studs) by which hair or beard stands out of the hood's outer wall, seen from the middle of the head."""
    hood = next(m for m in meshes.values() if m["key"][:2] == HOOD)
    bvh, o, worst = BVHTree.FromPolygons(hood["v"].tolist(), hood["f"].tolist()), Vector(rig.centre["Head"]), 0.0
    for p in np.vstack([meshes[n]["v"] for n in names]):
        d = Vector(p) - o
        far, at, u = 0.0, o.copy(), d.normalized()
        while (h := bvh.ray_cast(at, u))[0] is not None:
            far, at = (h[0] - o).length, h[0] + u * 1e-4
        if far:
            worst = max(worst, d.length - far)
    return worst


def main():
    ap = argparse.ArgumentParser(prog="export_robelior_bandit_figure.py")
    ap.add_argument("--clothing", required=True, help="directory with clothing_lib.py, clothing_human.py, clothing_bandit.py (commit 290972c2)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--previews", default=str(X.PREVIEWS), help="parent of the characters-robelior-bandit-<x>-<version> directories")
    ap.add_argument("--only", default=",".join(FIGURES))
    ap.add_argument("--version", default="v1")
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    src = Path(a.clothing).resolve()
    sys.path.append(str(src))
    import clothing_bandit as CB
    assert Path(CB.__file__).resolve().parent == src, CB.__file__
    assert Path(R.__file__).resolve().parent == Path(T.__file__).resolve().parent == Path(__file__).resolve().parent
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rig, meshes = build(CB)
    for x in a.only.split(","):
        label, look, hair, tone, extra, sides = FIGURES[x]
        want = {("ears", "standard"), *look.items(), *BASIC.items(), *extra}
        sel = {n: m for n, m in meshes.items() if m["key"][0] == "body" or (m["key"][:2] in want and (m["key"][0] != "shoulders" or m["key"][2].startswith(sides)))}
        # the sleeve encloses the upper arm; its flat top lies in the plane of the skin's top, which flickers (black in Cycles) where no pad covers it
        for n in [n for n, m in sel.items() if m["key"][0] == "body" and m["key"][2].endswith("UpperArm")]:
            skin = sel.pop(n)
            sleeve = next(m for m in sel.values() if m["key"][0] == "outfit" and m["key"][2] == skin["key"][2])
            assert (sleeve["v"].min(0) < skin["v"].min(0) + 1e-4).all() and (sleeve["v"].max(0) > skin["v"].max(0) - 1e-4).all(), (n, "skin is not inside the sleeve")
        missing = want - {m["key"][:2] for m in sel.values()}
        assert not missing, (x, missing)
        if HOOD in extra:
            d = through_hood(meshes, [n for n, m in sel.items() if m["key"][0] in ("hairstyle", "beard")], rig)
            assert d < .01, (x, d, "hair or beard stands out of the hood")
        col = T.rgb(BH.HAIR_COLOURS[hair])
        done = X.bake_colours(sel, R.FIT["skin"]["tones"][tone]["skin"], lambda slot, option: ((1, 1, 1) if slot == "beard" else T.rgb(BH.HAIRS[option][2]), col))
        contents = f"base body, skin {tone}, hair colour {hair}; " + ", ".join(sorted(f"{s} {o}" for s, o in want)) + (f"; shoulder pads: {' and '.join(sides)}" if sides else "")
        bpy.ops.wm.read_factory_settings(use_empty=True)
        X.finish(f"robelior_bandit_{x}-{a.version}-{X.DATE}", "human_m", f"Robelior bandit {x}, {label}", contents, rig, done, {"UpperTorso": ("outfit", CB.JERKIN)}, a.out,
                 Path(a.previews) / f"characters-robelior-bandit-{x}-{a.version}", a.res, a.samples, {"clothingSource": "commit 290972c2 (branch feat/clothing-kits)"})


if __name__ == "__main__":
    main()
