"""Export the complete UAL2 heavy sword combo for local Studio review."""
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import convert as cv
import emit_luau

ROOT = Path(__file__).resolve().parents[2]


def main():
    out = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
    if not out.is_relative_to(ROOT / "builds"):
        raise ValueError("Output must be inside builds")
    jobs = cv.load_json(ROOT / "assets/animations/jobs.json")
    job = next(item for item in jobs["clips"] if item["id"] == "combat.swordOverhead")
    profile = cv.load_json(ROOT / "tools/anim/profiles" / job["profile"])
    source = cv.check_sources(jobs, [job])[job["source"]]
    bpy, arm = cv.blender_import(cv.source_path(source, job))
    bones = sorted({v["bone"] for v in profile["parts"].values()} | {profile["rootBone"]})
    fps = 60
    # Deliberately omit the retail job's frameRange so this captures the whole combo.
    duration, times, samples, rest, _, frame_range = cv.sample_source(bpy, arm, job["clip"], fps, bones)
    if duration < 2:
        raise ValueError(f"Unexpected heavy combo duration: {duration}")
    grip = cv.job_grip(profile, job)
    series, _ = cv.retarget(profile, times, samples, rest, jobs["tolerance"], grip)
    # End verifies playback. The full combo has no reviewed hit windows.
    markers = {"End": round(duration, 4)}
    keys, _ = cv.build_keys(times, series, jobs["tolerance"], markers, fps)
    raised = cv.clamp_root_height(profile, keys, times)
    clip = {
        "id": "proof.ual2HeavyCombo", "moduleName": "UAL2HeavyComboReview",
        "description": "Complete UAL2 heavy combo for isolated playback.",
        "source": "Quaternius UAL2 Standard CC0 / Sword_Heavy_Combo",
        "frameRate": fps, "duration": round(duration, 4), "loop": False, "priority": "Action",
        "rootMotion": "stripped" if cv.root_travel(profile, samples) >= 0.02 else "none",
        "markers": markers, "keyframes": keys,
    }
    out.mkdir(parents=True, exist_ok=True)
    (out / "UAL2HeavyComboReview.luau").write_text(emit_luau.emit(clip), encoding="utf-8")
    print(json.dumps({"duration": duration, "frames": list(frame_range), "samples": len(times),
                      "pelvisRaise": raised, "sourceSha256": source["sha256"]}))


if __name__ == "__main__":
    main()
