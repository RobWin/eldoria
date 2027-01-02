"""Author offline R15 fist motion against Eldoria's registered body definitions."""
import argparse
import json
from pathlib import Path
import sys

from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import animmath as am
import convert as cv
import emit_luau
import kaykit_weapon_review as bodies
from overhead_axe_review import NEUTRAL

FPS = 60
# Time normalized to Impact, inward distance, height, forward distance,
# chest yaw, chest pitch. Distances are fractions of this rig's arm length.
GUARD = (-.54, -.29, .66, 0, 0)
GUIDES = {
    "Jab": ("Left", (
        (0, *GUARD), (.43, -.57, -.30, .57, 5, -2), (.67, -.49, -.27, .65, 2, 0),
        (1, -.26, -.12, .94, -20, 5), (1.24, -.46, -.20, .80, -15, 4),
        (1.72, *GUARD),
    )),
    "Cross": ("Right", (
        (0, *GUARD), (.37, -.62, -.35, .55, -14, -2), (.64, -.51, -.30, .64, -8, 0),
        (1, -.27, -.12, .94, 32, 7), (1.25, -.44, -.22, .82, 25, 6),
        (1.78, *GUARD),
    )),
    "Hook": ("Right", (
        (0, *GUARD), (.35, -.67, -.34, .58, -21, -2), (.61, -.66, -.25, .66, -15, 1),
        (1, -.28, -.11, .91, 45, 5), (1.17, -.37, -.21, .84, 48, 6),
        (1.75, *GUARD),
    )),
}


def profile_parents():
    jobs = cv.load_json(bodies.ROOT / "assets/animations/jobs.json")
    job = next(job for job in jobs["clips"] if job["id"] == "combat.chop")
    profile = cv.load_json(HERE / "profiles" / job["profile"])
    return {part: row["parent"] for part, row in profile["parts"].items()}


def sample(guide, time):
    for a, b in zip(guide, guide[1:]):
        if time <= b[0]:
            t = (time - a[0]) / (b[0] - a[0])
            s = t * t * (3 - 2 * t)
            return tuple(x + (y - x) * s for x, y in zip(a[1:], b[1:]))
    return guide[-1][1:]


def pose_at(rig, parents, time, data, lift):
    strike, guide = data
    inward, height, forward, yaw, pitch = sample(guide, time)
    frame = dict.fromkeys(parents, NEUTRAL)
    frame["LowerTorso"] = (0, 0, 0, 0, lift, 0)
    frame["UpperTorso"] = (pitch, yaw, 0, 0, 0, 0)
    frame["Head"] = (-pitch * .65, -yaw * .78, 0, 0, 0, 0)
    rest = am.r15_forward(rig, parents, frame)
    torso = Matrix(rest["UpperTorso"][0])
    for side in ("Left", "Right"):
        sign = 1 if side == "Right" else -1
        upper, lower, hand = (side + bone for bone in ("UpperArm", "LowerArm", "Hand"))
        shoulder = bodies.joint_point(rest, rig, "UpperTorso", upper)
        elbow = bodies.joint_point(rest, rig, upper, lower)
        wrist = bodies.joint_point(rest, rig, lower, hand)
        a, b = (elbow - shoulder).length, (wrist - elbow).length
        if side == strike:
            target = Vector((-sign * inward, height, -forward))
            # The lead passes the torso while the other hand stays near its own shoulder.
            pole = Vector((sign, -.28, -1.15))
        else:
            target = Vector((-sign * GUARD[0], GUARD[1], -GUARD[2]))
            pole = Vector((sign, -.23, -1.15))
        new_elbow, new_wrist = bodies.elbow_solution(
            shoulder, shoulder + torso @ pole, wrist, shoulder + (a+b) * (torso @ target), a, b
        )
        upper_world = (elbow - shoulder).rotation_difference(new_elbow - shoulder).to_matrix() @ torso
        lower_world = (wrist - elbow).rotation_difference(new_wrist - new_elbow).to_matrix() @ torso
        for part, turn in ((upper, torso.transposed() @ upper_world), (lower, upper_world.transposed() @ lower_world)):
            frame[part] = (*am.to_euler_yxz(turn), 0, 0, 0)
        frame[hand] = (0, 0, 0, 0, 0, 0)
    return frame


def bake(rig, parents, floor, data, markers):
    rest = am.r15_forward(rig, parents, {})
    low = min(am.foot_sole_height(rig, rest, side + "Foot")[0] for side in ("Left", "Right"))
    lift = .008 - low - floor
    times = sorted({round(t, 4) for t in am.sample_times(markers["End"], FPS)} | set(markers.values()))
    keys, previous = [], {}
    for time in times:
        poses = {}
        for part, values in pose_at(rig, parents, time / markers["Impact"], data, lift).items():
            angles = am.unwrap_euler(previous[part], values[:3]) if part in previous else values[:3]
            previous[part] = angles
            poses[part] = {field: round(value, 2 if i < 3 else 3)
                           for i, (field, value) in enumerate(zip(emit_luau.FIELDS, (*angles, *values[3:])))}
        keys.append({"time": round(time, 4), "poses": poses})
    return keys


def baseline_keys(base):
    return [{"time": min(i / base["frameRate"], base["duration"]),
             "poses": {p: dict(zip(emit_luau.FIELDS, v)) for p, v in frame.items()}}
            for i, frame in enumerate(base["frames"])]


def measure(rig, parents, floor, keys, markers, side):
    times = am.sample_times(markers["End"], FPS * 2)
    fk = [am.r15_forward(rig, parents, f) for f in cv.reconstruct(keys, parents, times)]
    fists = [Vector(frame[side + "Hand"][1]) for frame in fk]
    at_contact = am.r15_forward(rig, parents, cv.reconstruct(keys, parents, [markers["Impact"]])[0])
    impact = Vector(at_contact[side + "Hand"][1])
    speed = [(b-a).length/(s-t) for a,b,t,s in zip(fists,fists[1:],times,times[1:]) if s-t > .004]
    foot = [am.foot_sole_height(rig, frame, side + "Foot") for frame in fk for side in ("Left","Right")]
    return {
        "sampleCount": len(fk),
        "minFootY": round(min(y + floor for y, _ in foot), 4),
        "maxPlantedDrift": round(max((Vector(point)-Vector(foot[i%2][1])).length
                                     for i,(y,point) in enumerate(foot)),4),
        "impactForwardFromStart": round(fists[0].z - impact.z,4),
        "impactForwardFromTorso": round(at_contact["UpperTorso"][1][2] - impact.z,4),
        "impactAcrossFromWindup": round(abs(impact.x - fists[round(markers["Impact"] * .6 * FPS * 2)].x),4),
        "maxFistSpeed": round(max(speed),3),
        "fistRecoveryError": round((fists[-1]-fists[0]).length,4),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = args.output.resolve()
    if not out.is_relative_to(bodies.ROOT / "builds"):
        parser.error("output must be under builds")
    out.mkdir(parents=True, exist_ok=True)
    parents = profile_parents()
    report, exports = {}, {}
    for action, data in GUIDES.items():
        base = cv.load_json(args.baseline / f"{action}.json")
        markers = base["markers"]
        if set(markers) != {"Impact","End"} or not 0 < markers["Impact"] < markers["End"]:
            raise ValueError(f"{action} has unexpected production markers")
        before = {"keyframes": baseline_keys(base), "duration": base["duration"], "markers": markers}
        report[action] = {"markers": markers, "races": {}}
        exports[action] = {"before": before, "after": {}}
        for name,rig,floor,_,_ in bodies.race_rigs(parents):
            keys = bake(rig, parents, floor, data, markers)
            module = f"Unarmed{action}Review{name}"
            clip = {"id": f"proof.unarmed.{action.lower()}.{name}", "moduleName": module,
                    "description": "Original offline Robelior R15 candidate", "source": "First-party Eldoria",
                    "frameRate": FPS, "duration": markers["End"], "loop": False, "priority": "Action",
                    "rootMotion": "none", "markers": markers, "keyframes": keys}
            exports[action]["after"][name] = clip
            report[action]["races"][name] = {
                "before": measure(rig, parents, floor, before["keyframes"], markers, data[0]),
                "after": measure(rig, parents, floor, keys, markers, data[0]),
            }
            (out / (module+".luau")).write_text(emit_luau.emit(clip),encoding="utf-8")
    for name,value in (("unarmed-poses",exports),("unarmed-metrics",report)):
        (out / (name+".json")).write_text(json.dumps(value,indent=2)+"\n",encoding="utf-8")


if __name__ == "__main__":
    main()
