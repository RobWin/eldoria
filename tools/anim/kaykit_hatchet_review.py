"""Retarget the verified KayKit one-handed chop for an Eldoria hatchet review.

Run inside Blender from the repository root. Outputs are local candidates.
"""
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import convert as cv
import emit_luau

ROOT = HERE.parents[1]
MODEL = "eldoria-weapon-hatchet-v3"
CLIP = "Melee_1H_Attack_Chop"
FPS = 60


def target_grip(profile, specification):
    orientation = specification["orientation"]
    if orientation["headAxisPredictedRendered"] != "-Z" or orientation["edgeAxisPredictedRendered"] != "-Y":
        raise ValueError("Hatchet axes have changed")
    source = (ROOT / "src/shared/Eldoria/WeaponGrips.luau").read_text(encoding="utf-8")
    match = re.search(r"\baxe = \{ gripPitchDeg = (-?[\d.]+),", source)
    if not match:
        raise ValueError("No current axe grip in WeaponGrips")
    pitch = float(match[1])
    grip = dict(profile["grips"]["sword"])
    if grip["correctionDeg"][1:] != [0, 0]:
        raise ValueError("KayKit grip alignment changed")
    grip["gripPitchDeg"] = pitch
    grip["correctionDeg"] = [90 + pitch, 0, 0]
    grip["bladeReachStuds"] = specification["predictedRenderedCoordinates"]["points"]["haftTop"]["studs"][2] * -1
    return grip


def main():
    out = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
    if not out.is_relative_to(ROOT / "builds"):
        raise ValueError("Output must be inside builds")
    jobs = cv.load_json(ROOT / "assets/animations/jobs.json")
    job = next(item for item in jobs["clips"] if item["id"] == "combat.chop")
    if job["source"] != "kaykit" or job["clip"] != CLIP:
        raise ValueError("The reviewed KayKit chop job changed")
    source = cv.check_sources(jobs, [job])[job["source"]]
    profile = cv.load_json(HERE / "profiles" / job["profile"])
    spec = cv.load_json(ROOT / f"assets/specs/{MODEL}.json")
    model = cv.load_json(ROOT / f"assets/catalog/models/{MODEL}.json")
    grip = target_grip(profile, spec)
    bpy, arm = cv.blender_import(cv.source_path(source, job))
    bones = sorted({v["bone"] for v in profile["parts"].values()} | {profile["rootBone"], grip["bone"]})
    duration, times, samples, rest, _, frame_range = cv.sample_source(bpy, arm, CLIP, FPS, bones)
    if not 0.1 < duration < 6:
        raise ValueError(f"Unexpected KayKit chop duration: {duration}")
    # The original chop job's markers are for a sword. Retain End only until
    # a native hatchet trajectory establishes presentation timings.
    markers = {"End": round(duration, 4)}
    tolerance = jobs["tolerance"]
    series, _ = cv.retarget(profile, times, samples, rest, tolerance, grip)
    keys, _ = cv.build_keys(times, series, tolerance, markers, FPS)
    raised = cv.clamp_root_height(profile, keys, times)
    clip = {
        "id": "proof.kaykitHatchetChop", "moduleName": "KayKitHatchetChopReview",
        "description": "KayKit one-handed chop with Eldoria axe grip orientation.",
        "source": f"KayKit Character Animations 1.1 CC0 / {CLIP}",
        "frameRate": FPS, "duration": round(duration, 4), "loop": False, "priority": "Action",
        "rootMotion": "stripped" if cv.root_travel(profile, samples) >= 0.02 else "none",
        "markers": markers, "keyframes": keys,
    }
    report = {
        "sourceSha256": source["sha256"],
        "sourceClip": CLIP,
        "duration": duration,
        "sourceRange": list(frame_range),
        "sampleCount": len(times),
        "pelvisRaiseStuds": raised,
        "grip": cv.grip_report(profile, grip, keys, times, samples, rest),
        "weaponMeshAssetId": next(row["id"] for row in model["ids"] if row["type"] == "Mesh" and row["state"] == "current"),
        "weaponSizeStuds": spec["predictedRenderedCoordinates"]["sizeStuds"],
        "predictedGripPositionStuds": spec["orientation"]["gripOffsetPredictedRenderedStuds"],
        "gripPitchDegrees": grip["gripPitchDeg"],
        "nativeStudio": "not run",
    }
    out.mkdir(parents=True, exist_ok=True)
    (out / "KayKitHatchetChopReview.luau").write_text(emit_luau.emit(clip), encoding="utf-8")
    (out / "kaykit-hatchet-review.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
