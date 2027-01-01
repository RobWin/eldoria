"""Bake the original AxeOrcWar overhead study against the four Robelior R15 manifests."""
import argparse
import json
from math import hypot, pi, sin
from pathlib import Path
import re
import sys

from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import animmath as am
import convert as cv
import emit_luau
import kaykit_axe_fit as geometry
import kaykit_weapon_review as review

FPS = 60
# Time, dominant palm right/up/forward from the shoulder midpoint (studs),
# blade pitch/yaw/roll, chest pitch/yaw. Roblox forward is negative Z.
GUIDE = (
    (0.000, 0.20, -0.33, 1.18,  68, 25, -42,   0,  0),
    (0.080, 0.24,  0.34, 1.13, 100, 31, -42,  -8, -5),
    (0.100, 0.24,  0.33, 1.16,  94, 31, -38,  -7, -4),
    (0.150, 0.13,  0.02, 1.30,  37, 51, -10,   8,  2),
    (0.205, 0.02, -0.62, 1.45,  18, 54,   6,  17,  6),
    (0.262, 0.01, -0.64, 1.44,  16, 55,   6,  17,  5),
    (0.347, 0.06, -0.53, 1.39,  31, 48,  -2,  12,  4),
    (0.520, 0.20, -0.33, 1.18,  68, 25, -42,   0,  0),
)
NEUTRAL = (0, 0, 0, 0, 0, 0)

# Small guide-space corrections measured against the registered armor meshes.
# Palm offsets are right/up/forward, and the blade angles are pitch/yaw/roll.
ARMOR_FIT = {
    "Human": ((.0084, -.472, .2022), (1.693, 17.202, 1.3954), .2239, -.078),
    "Dwarf": ((-.273, .087, .166), (9.58, 9.27, 4.11), 1.0, -.188),
    "Orc": ((-.175, .108, .350), (1.96, 8.02, -6.59), .064, -.220),
}



def timings():
    root = review.ROOT / "src/shared/Eldoria"
    pose = (root / "MeleePoseData.luau").read_text(encoding="utf-8")
    steps = (root / "MeleeAnimations.luau").read_text(encoding="utf-8")
    step = steps.split("axe2h = {", 1)[1].split("steps = {", 1)[1].split("},", 1)[0]
    delay = float(re.search(r"hitDelay = ([\d.]+)", step)[1])
    duration = float(re.search(r"duration = ([\d.]+)", step)[1])
    marker_line = pose.split('local axe2h1 = baked(', 1)[1].split("}", 1)[0]
    markers = {name: float(time) for name, time in re.findall(r"(\w+) = ([\d.]+)", marker_line)}
    if (set(markers) != {"TrailOn", "Hit", "TrailOff", "End"}
            or markers["Hit"] != delay or markers["End"] != GUIDE[-1][0] or markers["End"] > duration):
        raise ValueError("Review the changed production axe timing before baking")
    return markers, duration


def sample(time):
    """Piecewise shape-preserving cubic interpolation, with a stable direction at extrema."""
    i = next(i for i, end in enumerate(GUIDE[1:]) if time <= end[0])
    a, b = GUIDE[i:i+2]
    t = (time - a[0]) / (b[0] - a[0])

    def tangent(index, j):
        if not 0 < index < len(GUIDE) - 1:
            return 0
        left, mid, right = GUIDE[index-1:index+2]
        da = (mid[j] - left[j]) / (mid[0] - left[0])
        db = (right[j] - mid[j]) / (right[0] - mid[0])
        return 2 * da * db / (da + db) if da * db > 0 else 0

    return tuple((2*t**3 - 3*t**2 + 1)*a[j] + (t**3 - 2*t**2 + t)*(b[0] - a[0])*tangent(i, j)
                 + (-2*t**3 + 3*t**2)*b[j] + (t**3 - t**2)*(b[0] - a[0])*tangent(i+1, j)
                 for j in range(1, len(a)))


def fit_frame(time, rig, parents, grips, weapon, feet_lift, armor_fit=None):
    x, y, z, pitch, yaw, roll, chest_pitch, chest_yaw = sample(time)
    if armor_fit:
        (dx, dy, dz), (dp, dw, dr), chest, follow_palm = armor_fit
        follow = sin(pi * min(1, max(0, (time - .135) / .315))) ** 2
        x, y, z = x + dx, y + dy + follow * follow_palm, z + dz
        pitch, yaw, roll = pitch + dp + follow * 8 * chest, yaw + dw, roll + dr
        chest_pitch -= follow * 7 * chest
    frame = {part: NEUTRAL for part in parents}
    frame["LowerTorso"] = (0, 0, 0, 0, feet_lift, 0)
    frame["UpperTorso"] = (chest_pitch, chest_yaw, 0, 0, 0, 0)
    frame["Head"] = (-0.50 * chest_pitch, -0.7 * chest_yaw, 0, 0, 0, 0)
    posed = am.r15_forward(rig, parents, frame)
    shoulders = {s: review.joint_point(posed, rig, "UpperTorso", s + "UpperArm") for s in grips}
    centre = (shoulders["Left"] + shoulders["Right"]) / 2
    torso = Matrix(posed["UpperTorso"][0])
    handle = Matrix(am.rot_y(yaw)) @ Matrix(am.rot_x(pitch)) @ Matrix(am.rot_z(roll))
    right_hand = handle @ Matrix(am.rot_x(90 + weapon["pitch"]))
    # Opposing palm wrap, around the same haft axis. It follows the axe during recovery.
    left_hand = handle @ Matrix(am.rot_z(125)) @ Matrix(am.rot_x(90 + weapon["pitch"]))
    offset = handle @ Vector((0, 0, -review.AXE_SPACING))
    desired = centre + Vector((x, y, -z))
    arms = {}
    for side, hand in (("Right", right_hand), ("Left", left_hand)):
        upper, lower, wrist = (side + part for part in ("UpperArm", "LowerArm", "Hand"))
        shoulder = shoulders[side]
        start_elbow = review.joint_point(posed, rig, upper, lower)
        start_wrist = review.joint_point(posed, rig, lower, wrist)
        reach = (start_elbow - shoulder).length, (start_wrist - start_elbow).length
        palm_offset = hand @ (grips[side] - Vector(rig[wrist]["c1"]))
        arms[side] = (upper, lower, wrist, shoulder, start_elbow, start_wrist, reach, hand, palm_offset)
    right, left = arms["Right"], arms["Left"]
    primary = geometry.project(desired, (right[3] + right[8], left[3] + left[8] - offset),
                               (sum(right[6]) - 0.05, sum(left[6]) - 0.05))
    for side, arm in arms.items():
        upper, lower, wrist, shoulder, start_elbow, start_wrist, reach, hand, palm_offset = arm
        palm = primary if side == "Right" else primary + offset
        sign = 1 if side == "Right" else -1
        pole = shoulder + Vector((sign, 0, 0)) - 2 * palm_offset
        elbow, wrist_point = review.elbow_solution(shoulder, pole, start_wrist, palm - palm_offset, *reach)
        upper_world = (start_elbow - shoulder).rotation_difference(elbow - shoulder).to_matrix() @ torso
        lower_world = (start_wrist - start_elbow).rotation_difference(wrist_point - elbow).to_matrix() @ torso
        for part, turn in zip((upper, lower, wrist), (torso.transposed() @ upper_world,
                upper_world.transposed() @ lower_world, lower_world.transposed() @ hand)):
            frame[part] = (*am.to_euler_yxz(turn), 0, 0, 0)
    return frame


def bake(rig, parents, grips, weapon, floor_offset, markers, armor_fit=None):
    rest = am.r15_forward(rig, parents, {})
    base = min(am.foot_sole_height(rig, rest, name)[0] for name in ("LeftFoot", "RightFoot"))
    feet_lift = 0.008 - base - floor_offset
    times = sorted(set(am.sample_times(markers["End"], FPS)) | set(markers.values()))
    previous = {}
    keys = []
    for time in times:
        poses = {}
        for part, values in fit_frame(time, rig, parents, grips, weapon, feet_lift, armor_fit).items():
            angle = am.unwrap_euler(previous[part], values[:3]) if part in previous else values[:3]
            previous[part] = angle
            poses[part] = dict(zip(review.FIELDS, (round(v, 2 if i < 3 else 3)
                             for i, v in enumerate((*angle, *values[3:])))))
        keys.append({"time": round(time, 4), "poses": poses})
    return keys


def cadence(frames, times, rig, parents, right_grip, weapon, head):
    points = []
    for frame in frames:
        posed = am.r15_forward(rig, parents, frame)
        handle, origin = review.handle_frame(posed, right_grip, weapon)
        points.append(origin + handle @ head)
    speeds = [(b - a).length / (tb - ta) for a, b, ta, tb in zip(points, points[1:], times, times[1:])]
    return {
        "tipPeakStudsPerSecond": round(max(speeds), 2),
        "tipPeakTime": round(times[speeds.index(max(speeds)) + 1], 4),
        "tipStartToApexYStuds": round(max(p.y for p in points) - points[0].y, 4),
        "tipApexToLowYStuds": round(max(p.y for p in points) - min(p.y for p in points), 4),
        "tipRecoveryXZStuds": round(hypot(points[-1].x - points[0].x, points[-1].z - points[0].z), 4),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    out = parser.parse_args(sys.argv[sys.argv.index("--") + 1:]).out.resolve()
    if not out.is_relative_to(review.ROOT / "builds"):
        parser.error("output must be under builds")
    markers, server_duration = timings()
    weapon = review.weapon_fields("AxeOrcWar", 2)
    jobs = cv.load_json(review.ROOT / "assets/animations/jobs.json")
    source = next(job for job in jobs["clips"] if job["id"] == "combat.chop")
    profile = cv.load_json(HERE / "profiles" / source["profile"])
    parents = {p: part["parent"] for p, part in profile["parts"].items()}
    spec = cv.load_json(review.ROOT / "assets/specs/eldoria-weapon-orc-war-axe-v3.json")
    shape = geometry.model(spec, weapon, review.AXE_SPACING)
    head = min(shape[1], key=lambda point: point.z)
    out.mkdir(parents=True, exist_ok=True)
    times = am.sample_times(markers["End"], 2 * FPS)
    report = {"weapon": weapon, "markers": markers, "serverDuration": server_duration,
              "offhandSpacingStuds": review.AXE_SPACING, "sampleCount": len(times),
              "nativeStudio": "not run", "races": {}}
    exports = {}
    for name, rig, floor, right, left in review.race_rigs(parents):
        keys = bake(rig, parents, {"Right": right, "Left": left}, weapon, floor, markers, ARMOR_FIT.get(name))
        frames = cv.reconstruct(keys, parents, times)
        metrics = review.axe_metrics(frames, rig, parents, weapon, floor, right, left, shape)
        metrics.update(cadence(frames, times, rig, parents, right, weapon, head))
        report["races"][name] = metrics
        clip = {"id": "proof.axeOverhead." + name, "moduleName": "OverheadAxeReview" + name,
                "description": "Original two-handed overhead chop, local review only",
                "source": "Original Eldoria overhead guide", "frameRate": FPS, "duration": markers["End"],
                "loop": False, "rootMotion": "none", "priority": "Action", "markers": markers, "keyframes": keys}
        (out / f'{clip["moduleName"]}.luau').write_text(emit_luau.emit(clip), encoding="utf-8")
        exports[name] = clip
    (out / "overhead-axe-poses.json").write_text(json.dumps(exports) + "\n", encoding="utf-8")
    (out / "overhead-axe-review.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
