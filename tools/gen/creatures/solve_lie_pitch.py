"""Root pitch of each lie-down stage, solved against the real meshes (Blender, read-only: no .blend is saved).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/creatures/solve_lie_pitch.py -- [Deer,Wolf,...]

While a deer (or any quadruped) kneels with its hind legs still standing, the body must be tipped nose down so that the
front legs (or knees) touch the ground at the same height as the hind hooves; otherwise the tucked front hangs in the air.
For every stage of wildlife_motion.lie_stages this scans the root pitch and prints the one that puts the front and the hind
legs closest to the lowest point. Paste the printed dicts into wildlife_motion.DEER_LIE_PITCH and quad_motion.LIE_PITCH.
export_wildlife.py then proves the result for every sample of the clip.
"""
import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import export_wildlife as ew  # noqa: E402
import quad_motion as qm  # noqa: E402
import wildlife_motion as wm  # noqa: E402

ASSETS = {"Deer": "deer", "Wolf": "wolf", "Pig": "pig", "Sheep": "sheep", "Goat": "goat", "Cow": "cow"}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    names = argv[0].split(",") if argv else list(ASSETS)
    for key in names:
        sp = ASSETS[key]
        asset = f"creatures-{sp}-v1"
        spec = json.loads((ew.REPO / "assets/specs" / f"{asset}.json").read_text(encoding="utf-8"))
        bpy.ops.wm.open_mainfile(filepath=str(ew.REPO / "assets/source" / f"{asset}-fur.blend"))
        parts = ew.wc.WOLF_PARTS if spec["creature"] == "Wolf" else ew.RIGS[spec["rigKind"]][0]
        prefix = spec["creature"] + "_"

        def short(n):
            return n if n == "HumanoidRootPart" else n.removeprefix(prefix)
        by_child = {short(j["childPart"]): j for j in spec["joints"]}
        verts = {p: [ew.cr.to_roblox(v.co) for v in bpy.data.objects[prefix + p].data.vertices] for p in parts}
        joints = [(j["name"], short(j["parentPart"]), short(j["childPart"]), tuple(j["positionStuds"]))
                  for j in spec["joints"] if j["parentPart"] != "HumanoidRootPart"]
        pivot = Vector(by_child[parts[0]]["positionStuds"])
        fold = wm.DEER_FOLD if sp == "deer" else qm.LIES[sp]["fold"]
        out = {}
        kneel = {} if sp == "deer" or "kneel" not in qm.LIES[sp] else {"kneel": qm.LIES[sp]["kneel"]}
        stages = wm.lie_stages(*fold, **kneel)
        for stage in wm.LIE_PITCHED:
            joints_deg = stages[stage]
            pose = {j: (0.0, 0.0, 0.0) for j in wm.JOINTS}
            for name, value in joints_deg.items():
                for j in wm.GROUPS.get(name, (name,)):
                    pose[j] = (value, 0.0, 0.0)
            best = None
            for tenth in range(-600, 201):
                pitch = tenth / 10
                world = ew.posed_parts(joints, verts, parts[0], pivot, pose, {"pitch": pitch, "yaw": 0, "roll": 0})
                f, h = ew.end_gaps(world)
                if best is None or max(f, h) < best[0] - 1e-9:
                    best = (max(f, h), pitch, f, h)
            out[stage] = round(best[1], 1)
            print(f"SOLVED {key} {stage}: pitch {best[1]} front {best[2]:.2f} hind {best[3]:.2f}")
        print(f"PITCH {key} = {out}")


main()
