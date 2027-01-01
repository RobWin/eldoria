"""Make local KayKit R15 candidates for registered Eldoria weapons."""
import argparse
import json
from math import pi, sin
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import animmath as am
import convert as cv
import emit_luau
import kaykit_axe_fit as axe_fit
from mathutils import Matrix, Vector
from ual2_robelior_preview import rig_spec, triple

ROOT = HERE.parents[1]
FPS = 60
FIELDS = ("rx", "ry", "rz", "x", "y", "z")
CASES = {
    "battle-axe": ("AxeOrcWar", "Melee_2H_Attack_Chop", "KayKitBattleAxeReview"),
    "dagger": ("DaggerHumanHunting", "Melee_1H_Attack_Stab", "KayKitDaggerReview"),
    "spear": ("SpearHuman", "Melee_1H_Attack_Stab", "KayKitSpearReview"),
}
RACES = {"Human": "", "Elf": "robelior_elf_m", "Dwarf": "robelior_dwarf", "Orc": "robelior_orc"}
LEGACY_OFFHAND_SPACING = 0.65
AXE_SPACING = 0.8  # MeleePoseData's axe2h convention, checked against the registered mesh below.


def weapon_fields(item, expected_hands):
    defs = (ROOT / "src/shared/Eldoria/WeaponDefs.luau").read_text(encoding="utf-8")
    rows = re.findall(r"\n\t\{\n(.*?)\n\t\},", defs, re.S)
    text = next(row for row in rows if f'id = "{item}"' in row)

    def field(name, pattern):
        found = re.search(rf"\b{name}\s*=\s*({pattern})", text)
        if not found:
            raise ValueError(f"{item}: missing {name}")
        return found[1]

    kind = field("weaponType", r'"\w+"').strip('"')
    hands = int(field("hands", r"\d+"))
    if hands != expected_hands:
        raise ValueError(f"{item}: the source and weapon disagree on hand count")
    asset_id = field("meshId", r'"rbxassetid://\d+"').strip('"')
    asset_key = field("assetKey", r'"[^"]+"').strip('"')
    size = tuple(float(field("meshSizeStuds", r"\{[^}]+\}").split(axis + " = ")[1].split(",")[0].strip(" }"))
                 for axis in "xyz")
    grip_y = float(field("gripPosY", r"-?[\d.]+")) if "gripPosY" in text else 0.0
    grip_pos = (0.0, grip_y, float(field("gripOffsetStuds", r"[\d.]+")))
    catalog = cv.load_json(ROOT / f"assets/catalog/models/{asset_key}.json")
    current = {row["type"]: row["id"] for row in catalog["ids"] if row["state"] == "current"}
    if asset_id != "rbxassetid://" + current["Mesh"]:
        raise ValueError("The registered and catalogued meshes disagree")
    grips = (ROOT / "src/shared/Eldoria/WeaponGrips.luau").read_text(encoding="utf-8")
    if re.search(rf"\b{item}\s*=\s*\{{", grips):
        raise ValueError("Resolve the new item-specific grip before regenerating")
    pitch = float(re.search(rf"\b{kind} = \{{ gripPitchDeg = (-?[\d.]+),", grips)[1])
    return {
        "itemId": item, "hands": hands, "type": kind, "meshId": asset_id, "modelId": current["Model"],
        "size": size, "gripPosition": grip_pos, "pitch": pitch,
    }


def race_rigs(parents):
    server = ROOT / "src/server"
    human = (server / "KitManifestRobeliorHumanM.luau").read_text(encoding="utf-8")
    races = (server / "RobeliorRaceFigureManifest.luau").read_text(encoding="utf-8")
    for name, race in RACES.items():
        if race:
            block = races.split(f'id = "{race}"', 1)[1].split("\n\t\t},", 1)[0]
            body = re.sub(r"(?m)^\t\t", "", block)
            hip = float(re.search(r"hipHeight = ([\d.]+)", block)[1])
        else:
            body = human
            knight = (server / "KitManifestRobeliorHumanMKnight.luau").read_text(encoding="utf-8")
            hip = float(re.search(r"hipHeight = ([\d.]+)", knight)[1])
        rig = rig_spec(body, parents)
        rig["LowerTorso"]["c0"] = (0, -1, 0)  # FigureLibrary.buildRig's 2-stud root.
        yield name, rig, hip + 1, Vector(triple(body, "RightGripAttachment")), Vector(triple(body, "LeftGripAttachment"))


def vec(point):
    return Vector(point)


def handle_frame(fk, right_grip, weapon):
    rotation, position = fk["RightHand"]
    hand = Matrix(rotation)
    handle = hand @ Matrix(am.rot_x(-90 - weapon["pitch"]))
    origin = vec(position) + hand @ right_grip - handle @ vec(weapon["gripPosition"])
    return handle, origin


def offhand_target(fk, right_grip, weapon, spacing):
    handle, origin = handle_frame(fk, right_grip, weapon)
    return origin + handle @ (vec(weapon["gripPosition"]) + Vector((0, 0, -spacing)))


def joint_point(fk, rig, parent, child):
    rotation, centre = fk[parent]
    return vec(centre) + Matrix(rotation) @ vec(rig[child]["c0"])


def elbow_solution(shoulder, elbow, wrist, target, upper_length, lower_length):
    direction = target - shoulder
    if direction.length < 1e-6:
        direction = wrist - shoulder
    direction.normalize()
    radius = max(abs(upper_length - lower_length) + 0.002,
                 min((target - shoulder).length, upper_length + lower_length - 0.002))
    pole = elbow - shoulder
    pole -= direction * pole.dot(direction)
    if pole.length < 0.001:
        pole = direction.cross(Vector((0, 1, 0)))
    if pole.length < 0.001:
        pole = direction.cross(Vector((1, 0, 0)))
    pole.normalize()
    along = (upper_length**2 + radius**2 - lower_length**2) / (2 * radius)
    height = max(0.0, upper_length**2 - along**2) ** 0.5
    return shoulder + direction * along + pole * height, shoulder + direction * radius


def solve_offhand(rig, fk, target, left_grip):
    shoulder = joint_point(fk, rig, "UpperTorso", "LeftUpperArm")
    elbow = joint_point(fk, rig, "LeftUpperArm", "LeftLowerArm")
    wrist = joint_point(fk, rig, "LeftLowerArm", "LeftHand")
    old_upper, old_lower, hand = [Matrix(fk[part][0]) for part in ("LeftUpperArm", "LeftLowerArm", "LeftHand")]
    grip_from_wrist = hand @ (left_grip - vec(rig["LeftHand"]["c1"]))
    new_elbow, new_wrist = elbow_solution(shoulder, elbow, wrist, target - grip_from_wrist,
                                         (elbow - shoulder).length, (wrist - elbow).length)
    upper = (elbow - shoulder).rotation_difference(new_elbow - shoulder).to_matrix() @ old_upper
    lower = (wrist - elbow).rotation_difference(new_wrist - new_elbow).to_matrix() @ old_lower
    parent = Matrix(fk["UpperTorso"][0])
    return [parent.transposed() @ upper, upper.transposed() @ lower, lower.transposed() @ hand]


def fit_rig(clip, frames, times, rig, parents, weapon, floor_offset, right_grip, left_grip,
            axe_fit_mode=None, chest_yaw=0):
    """Preserve source poses and lift only around measured foot-box penetration."""
    floor_needs = []
    for frame in frames:
        fk = am.r15_forward(rig, parents, frame)
        floor_y = min(am.foot_sole_height(rig, fk, foot)[0] for foot in ("LeftFoot", "RightFoot")) + floor_offset
        floor_needs.append(max(0.0, 0.008 - floor_y))
    keys, previous = [], {}
    for time, source_frame in zip(times, frames):
        frame = dict(source_frame)
        if weapon["hands"] == 2:
            fk = am.r15_forward(rig, parents, frame)
            if axe_fit_mode:
                handle, _ = handle_frame(fk, right_grip, weapon)
                offset = handle @ Vector((0, 0, -AXE_SPACING))
                source_fk = fk
                if chest_yaw:
                    # Move the shoulders with the chest before solving either wrist.
                    # Keep feet and the blade's source orientation as comparison controls.
                    chest = frame["UpperTorso"]
                    yaw = chest_yaw * sin(pi * time / times[-1]) ** 2
                    turned = Matrix(am.rot_y(yaw)) @ Matrix(am.from_euler_yxz(*chest[:3]))
                    frame["UpperTorso"] = (*am.to_euler_yxz(turned), *chest[3:])
                    fk = am.r15_forward(rig, parents, frame)
                rotations = axe_fit.solve(fk, rig, {"Left": left_grip, "Right": right_grip},
                                          offset, joint_point, elbow_solution,
                                          outward=axe_fit_mode == "outward", source_fk=source_fk)
            else:
                target = offhand_target(fk, right_grip, weapon, LEGACY_OFFHAND_SPACING)
                angles = solve_offhand(rig, fk, target, left_grip)
                rotations = dict(zip(("LeftUpperArm", "LeftLowerArm", "LeftHand"), angles))
            for part, local in rotations.items():
                angle = am.to_euler_yxz(local)
                if part in previous:
                    angle = am.unwrap_euler(previous[part], angle)
                previous[part] = angle
                frame[part] = (*angle, *frame[part][3:])
        lift = max(need * max(0.0, min(1.0, (0.095 - abs(other - time)) / 0.065))
                   for other, need in zip(times, floor_needs))
        rx, ry, rz, x, y, z = frame["LowerTorso"]
        frame["LowerTorso"] = (rx, ry, rz, x, y + lift, z)
        keys.append({
            "time": round(time, 4),
            "poses": {p: dict(zip(FIELDS, (round(v, 2 if i < 3 else 3) for i, v in enumerate(values))))
                      for p, values in frame.items()},
        })
    return dict(clip, keyframes=keys)


def metrics(frames, rig, parents, weapon, floor_offset, right_grip, left_grip):
    errors, foot_y, tip_y = [], [], []
    for frame in frames:
        fk = am.r15_forward(rig, parents, frame)
        handle, origin = handle_frame(fk, right_grip, weapon)
        tip_y.append((origin + handle @ Vector((0, 0, -weapon["size"][2] / 2))).y + floor_offset)
        foot_y.append(min(am.foot_sole_height(rig, fk, foot)[0] for foot in ("LeftFoot", "RightFoot")) + floor_offset)
        if weapon["hands"] == 2:
            turn, centre = fk["LeftHand"]
            palm = vec(centre) + Matrix(turn) @ left_grip
            errors.append((palm - offhand_target(fk, right_grip, weapon, LEGACY_OFFHAND_SPACING)).length)
    report = {"minFootBoxY": round(min(foot_y), 4), "minWorkingTipY": round(min(tip_y), 4)}
    if errors:
        report["offhandMaxStuds"] = round(max(errors), 4)
        report["offhandOver0_12Studs"] = sum(value > 0.12 for value in errors)
    return report


def axe_metrics(frames, rig, parents, weapon, floor_offset, right_grip, left_grip, geometry):
    """Common sampled measurements for all exports, including the unmodified baseline."""
    target, blade, haft = geometry
    errors, steps, elbow_steps = [], [], []
    blade_clearance, haft_clearance, heights = [], [], []
    feet = {name: [] for name in ("LeftFoot", "RightFoot")}
    previous = None
    for frame in frames:
        fk = am.r15_forward(rig, parents, frame)
        handle, origin = handle_frame(fk, right_grip, weapon)
        turn, centre = fk["LeftHand"]
        palm = vec(centre) + Matrix(turn) @ left_grip
        errors.append((palm - (origin + handle @ target)).length)
        blade_clearance.append(axe_fit.clearance(fk, rig, handle, origin, blade, ()))
        haft_clearance.append(axe_fit.clearance(fk, rig, handle, origin, haft, ("LeftHand", "RightHand")))
        heights.append(min((origin + handle @ point).y for point in (*blade, *haft)) + floor_offset)
        for name in feet:
            y, xz = am.foot_sole_height(rig, fk, name)
            feet[name].append((y + floor_offset, Vector(xz)))
        if previous:
            steps.append(max(axe_fit.step_angle(am_rotation(previous[p]), am_rotation(frame[p]))
                             for p in ("LeftHand", "RightHand")))
            elbow_steps.append(max(axe_fit.step_angle(am_rotation(previous[p]), am_rotation(frame[p]))
                                   for p in ("LeftLowerArm", "RightLowerArm")))
        previous = frame
    planted_steps = [(b - a).length for values in feet.values()
                      for (ya, a), (yb, b) in zip(values, values[1:]) if max(ya, yb) <= 0.05 ]
    return {
        "offhandMaxStuds": round(max(errors), 4),
        "offhandOver0_12Studs": sum(value > 0.12 for value in errors),
        "wristMaxStepDeg": round(max(steps), 3),
        "elbowMaxStepDeg": round(max(elbow_steps), 3),
        "bladeMinClearanceStuds": round(min(blade_clearance), 4),
        "bladeOverlapSamples": sum(value < 0 for value in blade_clearance),
        "haftMinClearanceStuds": round(min(haft_clearance), 4),
        "haftOverlapSamples": sum(value < 0 for value in haft_clearance),
        "minFootBoxY": round(min(y for values in feet.values() for y, _ in values), 4),
        "plantedFootMaxStepStuds": round(max(planted_steps, default=0), 4),
        "plantedFootSamplePairs": len(planted_steps),
        "minWeaponY": round(min(heights), 4),
    }


def axe_rejections(baseline, candidate):
    """Review gates relative to the existing floor-fitted candidate at 120 Hz."""
    failures = []
    if candidate["offhandOver0_12Studs"]:
        failures.append("offhand error")
    if any(candidate[key] > baseline[key] + 1
           for key in ("wristMaxStepDeg", "elbowMaxStepDeg")):
        failures.append("joint continuity")
    if any(candidate[key] < baseline[key] - 0.002
           for key in ("bladeMinClearanceStuds", "haftMinClearanceStuds", "minWeaponY")) or any(
               candidate[key] > baseline[key] for key in ("bladeOverlapSamples", "haftOverlapSamples")):
        failures.append("weapon clearance")
    if (candidate["minFootBoxY"] < baseline["minFootBoxY"] - 0.002
            or candidate["plantedFootMaxStepStuds"] > baseline["plantedFootMaxStepStuds"] + 0.002
            or candidate["plantedFootSamplePairs"] != baseline["plantedFootSamplePairs"]):
        failures.append("foot motion")
    return failures


def am_rotation(pose):
    return Matrix(am.from_euler_yxz(*pose[:3]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=CASES)
    parser.add_argument("out", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    out = args.out.resolve()
    if not out.is_relative_to(ROOT / "builds"):
        parser.error("output must be under builds")
    item, action, module = CASES[args.case]
    weapon = weapon_fields(item, 2 if args.case == "battle-axe" else 1)
    jobs = cv.load_json(ROOT / "assets/animations/jobs.json")
    source_job = next(job for job in jobs["clips"] if job["id"] == "combat.chop")
    source = cv.check_sources(jobs, [source_job])["kaykit"]
    profile = cv.load_json(HERE / "profiles" / source_job["profile"])
    parents = {p: part["parent"] for p, part in profile["parts"].items()}
    grip = dict(profile["grips"]["sword"], gripPitchDeg=weapon["pitch"],
                correctionDeg=[90 + weapon["pitch"], 0, 0],
                bladeReachStuds=weapon["size"][2] / 2 + weapon["gripPosition"][2])
    bpy, arm = cv.blender_import(cv.source_path(source, source_job))
    bones = sorted({v["bone"] for v in profile["parts"].values()} | {profile["rootBone"], grip["bone"]})
    # Blender 4.3 appends the imported GLB node name to these action names.
    imported_action = action if action in bpy.data.actions else action + "_Rig_Medium"
    duration, times, samples, rest, _, source_range = cv.sample_source(bpy, arm, imported_action, FPS, bones)
    if not 0.1 < duration < 6:
        raise ValueError(f"Unexpected {action} duration: {duration}")
    markers = {"End": round(duration, 4)}
    series, _ = cv.retarget(profile, times, samples, rest, jobs["tolerance"], grip)
    keys, _ = cv.build_keys(times, series, jobs["tolerance"], markers, FPS)
    raised = cv.clamp_root_height(profile, keys, times)
    clip = {
        "id": "proof." + args.case, "moduleName": module,
        "description": f"Local {item} fit review", "source": f"KayKit 1.1 CC0 / {action}",
        "frameRate": FPS, "duration": round(duration, 4), "loop": False, "priority": "Action",
        "rootMotion": "stripped" if cv.root_travel(profile, samples) >= 0.02 else "none",
        "markers": markers, "keyframes": keys,
    }
    out.mkdir(parents=True, exist_ok=True)
    (out / f"{module}.luau").write_text(emit_luau.emit(clip), encoding="utf-8")
    # Read back the same precision the Studio animation loader receives.
    for key in keys:
        for pose in key["poses"].values():
            for i, field in enumerate(FIELDS):
                pose[field] = round(pose[field], 2 if i < 3 else 3)
    if args.case == "battle-axe":
        (out / "battle-axe-poses.json").write_text(json.dumps(clip) + "\n", encoding="utf-8")
    frames = cv.reconstruct(keys, parents, times)
    report = {
        "weapon": weapon, "source": action, "archiveSha256": source["sha256"], "sourceRange": list(source_range),
        "sampleCount": len(times), "duration": duration, "pelvisRaiseStuds": raised, "nativeStudio": "not run",
        "gripDirection": cv.grip_report(profile, grip, keys, times, samples, rest), "races": {},
    }
    if weapon["hands"] == 2:
        report["offhandSpacingStuds"] = LEGACY_OFFHAND_SPACING
        spec = cv.load_json(ROOT / "assets/specs/eldoria-weapon-orc-war-axe-v3.json")
        geometry = axe_fit.model(spec, weapon, AXE_SPACING)
        report["axeGripComparisonSpacingStuds"] = AXE_SPACING
        measurement_times = am.sample_times(duration, FPS * 2)
        report["axeGripComparisonSampleCount"] = len(measurement_times)
    for name, rig, floor_offset, right_grip, left_grip in race_rigs(parents):
        data = {"shared": metrics(frames, rig, parents, weapon, floor_offset, right_grip, left_grip)}
        variant = fit_rig(clip, frames, times, rig, parents, weapon, floor_offset, right_grip, left_grip)
        corrected = cv.reconstruct(variant["keyframes"], parents, times)
        data["raceFit"] = metrics(corrected, rig, parents, weapon, floor_offset, right_grip, left_grip)
        (out / f"{module}{name}.luau").write_text(
            emit_luau.emit(dict(variant, moduleName=module + name)), encoding="utf-8"
        )
        if weapon["hands"] == 2:
            trials = {label: fit_rig(clip, frames, times, rig, parents, weapon, floor_offset,
                                     right_grip, left_grip, axe_fit_mode=mode, chest_yaw=yaw)
                      for label, mode, yaw in (("bothArms", "source", 0), ("outwardElbows", "outward", 0),
                                               ("chestLeft", "outward", 20), ("chestRight", "outward", -20))}
            data["axeGripComparison"] = {
                label: axe_metrics(cv.reconstruct(source["keyframes"], parents, measurement_times), rig, parents,
                                   weapon, floor_offset, right_grip, left_grip, geometry)
                for label, source in {"shared": clip, "leftArmOnly": variant, **trials}.items()
            }
            comparison = data["axeGripComparison"]
            data["axeGripRejections"] = {
                label: axe_rejections(comparison["leftArmOnly"], comparison[label]) for label in trials
            }
        report["races"][name] = data
    (out / f"{args.case}-review.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
