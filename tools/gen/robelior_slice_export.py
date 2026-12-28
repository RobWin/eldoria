"""Export the volcano slice placements (ENV modules only) as compact JSON for tools/studio/vr_volcano_slice.luau.

Run: mise exec -- blender --background --factory-startup --disable-autoexec --python tools/gen/robelior_slice_export.py -- [--out PATH]
Without --out it also writes the placements, ROUTE and BRANCH into tools/studio/vr_volcano_slice.luau (asset ids stay; run stylua after
it). tests/volcano-slice-data.test.mjs checks that both files agree.
Runs _slice_build WITH houses (the house pads ENV-682/683 only exist then). Coordinates stay in Blender studs (x east, y north,
z up) and yaw in degrees about Blender Z; the Studio script maps module-local Blender (x, y, z) to Roblox (-x, z, y).
Orc house models (no ENV id) are listed under "skipped". The scene has no scale (1 Blender unit placement = 1 stud).
"""
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import robelior_rock as RR  # noqa: E402
import robelior_rock_preview as PV  # noqa: E402
import robelior_rock_scenes as SC  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
out = Path(argv[argv.index("--out") + 1]) if "--out" in argv else HERE.parents[0] / "studio" / "vr_volcano_slice_data.json"


def num(v):
    v = round(float(v), 3)
    return int(v) if v == int(v) else v


rec = []
orig_put = SC.Kit.put


def put(self, key, x, y, z=0.0, rot=0.0, **kw):
    m = orig_put(self, key, x, y, z, rot, **kw)
    assert not kw, f"variant placement not supported: {key} {kw}"
    rec.append((m.id, key, num(x), num(y), num(z), num(rot % 360)))
    return m


SC.Kit.put = put
SC.PLACED.clear()
sc, _co = PV.new_scene(64, 64, 1, sky="day")
SC._slice_build(SC.Kit(sc), houses=True)

ids = sorted({r[0] for r in rec})
by = {i: [r for r in rec if r[0] == i] for i in ids}
data = {
    "units": "Blender studs (x east, y north, z up), yaw degrees about Blender Z; no scale",
    "keys": {i: by[i][0][1] for i in ids},
    "placements": {i: [[r[2], r[3], r[4], r[5]] for r in by[i]] for i in ids},
    "skipped": [{"orc_house": h[0], "x": h[1], "y": h[2], "rot": h[3], "pad": h[4]} for h in SC.SLICE_HOUSES],
    "route": [[num(p[0]), num(p[1]), num(p[2])] for p in SC.SLICE_ROUTE],
    "branch": [[num(p[0]), num(p[1]), num(p[2])] for p in SC.SLICE_BRANCH],
}
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8", newline="\n")
print("SLICE_EXPORT placements", len(rec), "ids", len(ids), "->", out)
for i in ids:
    print("  ", i, data["keys"][i], len(by[i]))

if "--out" not in argv:
    luau = out.with_name("vr_volcano_slice.luau")
    text = luau.read_text(encoding="utf-8")

    def join(rows):
        return ";".join(",".join(str(v) for v in q) for q in rows)

    def swap(pattern, value):
        global text
        text, n = re.subn(pattern, lambda m: m.group(1) + value + '"', text, count=1)
        assert n == 1, f"no place in the Luau file for {pattern}"
    assert sorted(re.findall(r'\["(ENV-\d+)"\]\s*=', text)) == ids, "the Luau DATA table has other modules than the export (asset ids needed)"
    for i in ids:
        swap(r'(\["' + i + r'"\]\s*=\s*\{\s*\d+,\s*\d+,\s*")[^"]*"', join(data["placements"][i]))
    swap(r'(local ROUTE\s*=\s*")[^"]*"', join(data["route"]))
    swap(r'(local BRANCH\s*=\s*")[^"]*"', join(data["branch"]))
    luau.write_text(text, encoding="utf-8", newline="\n")
    print("SLICE_EXPORT updated", luau)
