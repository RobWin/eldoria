"""Parity constants of the wildlife_motion.py clips that the game plays, for tests/shared/WildlifeClipsExpected.luau.

  py -I tools/gen/creatures/wildlife_clips_expected.py

No Blender needed (wildlife_motion is bpy-free). The Luau port is src/shared/Eldoria/WildlifeClips.luau; the SampleQuad
and bird clips have their own generator, farm_clips_expected.py. Rows hold the clip's real Python output at eight fixed
phases; the Luau test compares the port against them, so never edit the file by hand.
"""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import quad_motion as qm  # noqa: E402
import wildlife_motion as wm  # noqa: E402

REPO = HERE.parents[2]
# game species -> (wildlife_motion species, clips the game plays); the roe deer is the deer set with its own lie
SETS = {
    "Deer": ("deer", ["idle", "alert", "graze", "walk4", "flee", "drink", "lookback", "shake", "lie"]),
    "RoeDeer": ("roedeer", ["idle", "alert", "graze", "walk4", "flee", "drink", "lookback", "shake", "lie"]),
    "Rabbit": ("rabbit", ["idle", "nibble", "startle", "hop", "dash", "sit", "groom", "loaf"]),
}
SETS.update(qm.GAME_SETS)
AT = (0.0, 0.07, 0.19, 0.31, 0.47, 0.63, 0.88, 0.97)


def num(v):
    s = f"{v:.4f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def main():
    rows = []
    for species, (source, names) in SETS.items():
        for name in names:
            c = wm.CLIPS[source][name]
            for u in AT:
                t = round(u * c.duration, 6)
                pose, root, _ = c.sample(t)
                values = [x for j in wm.JOINTS for x in pose[j]] + [root[k] for k in wm.ROOT_KEYS]
                mark = qm.MARKS.get(source, {}).get(name)  # pounce contact / death hold seconds, when the clip has one
                extra = "" if mark is None else f", {num(mark)}"
                rows.append(f'\t{{ "{species}", "{name}", {num(t)}, {c.duration:.9f}, {c.travel:.9f}, '
                            f'{{ {", ".join(num(v) for v in values)} }}{extra} }},')
    out = REPO / "tests/shared/WildlifeClipsExpected.luau"
    out.write_text("\n".join([
        "--!strict",
        "-- GENERATED from tools/gen/creatures/wildlife_motion.py by wildlife_clips_expected.py (parity constants, do not "
        "edit by hand).",
        "-- { species, clip, t, duration, travel, { 12 joints (Jaw last) xyz..., pitch, yaw, roll, lift }, mark seconds? }",
        "-- stylua: ignore",
        "local rows: { { any } } = {", *rows, "}", "", "return rows", ""]), encoding="utf-8", newline="\n")
    print("EXPECTED", out, len(rows))


main()
