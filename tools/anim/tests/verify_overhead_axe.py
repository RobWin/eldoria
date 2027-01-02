"""Verify reproducible original overhead exports and explicit offline review gates."""
import argparse
import json
from pathlib import Path
import subprocess

RACES = ("Human", "Elf", "Dwarf", "Orc")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("first", type=Path)
    parser.add_argument("repeat", type=Path)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("--compiler", required=True)
    parser.add_argument("--mesh-reports", nargs=2, type=Path, metavar=("BEFORE", "AFTER"))
    args = parser.parse_args()
    files = ("overhead-axe-review.json", "overhead-axe-poses.json",
             *(f"OverheadAxeReview{name}.luau" for name in RACES))
    for file in files:
        assert (args.first / file).read_bytes() == (args.repeat / file).read_bytes(), file
    data = json.loads((args.first / files[0]).read_text())
    baseline = json.loads(args.baseline.read_text())
    assert data["weapon"] == baseline["weapon"] and data["weapon"]["itemId"] == "AxeOrcWar"
    assert data["markers"] == {"TrailOn": .09, "Hit": .15, "TrailOff": .30, "End": .52}
    assert data["serverDuration"] == .55 and data["offhandSpacingStuds"] == .8
    assert tuple(data["races"]) == RACES and data["sampleCount"] == 64
    mesh_reports = [json.loads(path.read_text()) for path in (args.mesh_reports or ())]
    for name, result in data["races"].items():
        before = baseline["races"][name]["axeGripComparison"]["shared"]
        assert result["offhandMaxStuds"] <= .06 < before["offhandMaxStuds"], name
        assert result["offhandOver0_12Studs"] == 0, name
        assert result["bladeOverlapSamples"] == result["haftOverlapSamples"] == 0, name
        assert result["haftMinClearanceStuds"] >= .02 and result["minWeaponY"] > 0, name
        assert .0 < result["minFootBoxY"] <= .02 and result["plantedFootMaxStepStuds"] <= .005, name
        assert result["plantedFootSamplePairs"] == 2 * (data["sampleCount"] - 1), name
        assert result["wristMaxStepDeg"] < 24 and result["elbowMaxStepDeg"] < 24, name
        assert .09 < result["tipPeakTime"] <= data["markers"]["Hit"], name
        assert result["tipApexToLowYStuds"] > 3 and result["tipRecoveryXZStuds"] < .005, name
        if mesh_reports:
            old_mesh, new_mesh = (report[name] for report in mesh_reports)
            assert old_mesh["sampleCount"] == baseline["axeGripComparisonSampleCount"], name
            assert old_mesh["contacts"], name
            assert new_mesh["sampleCount"] == data["sampleCount"] and not new_mesh["contacts"], name
        subprocess.run([args.compiler, str(args.first / f"OverheadAxeReview{name}.luau")],
                       stdout=subprocess.DEVNULL, check=True)
    print("PASS: four deterministic R15 overhead exports, original markers, grip, clearance, footing and timing")


if __name__ == "__main__":
    main()
