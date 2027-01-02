"""Verify deterministic review outputs from two independent Blender runs."""
import argparse
import json
from math import isfinite
from pathlib import Path
import subprocess

CASES = {
    "battle-axe": ("KayKitBattleAxeReview", "Melee_2H_Attack_Chop", "rbxassetid://121498115759447", -70, 99),
    "dagger": ("KayKitDaggerReview", "Melee_1H_Attack_Stab", "rbxassetid://89061487158987", -70, 97),
    "spear": ("KayKitSpearReview", "Melee_1H_Attack_Stab", "rbxassetid://84420358714065", -20, 97),
}
RACES = {"Human", "Elf", "Dwarf", "Orc"}


def check(first, second, compiler):
    for case, (module, action, mesh, pitch, samples) in CASES.items():
        files = [module + ".luau", *(module + r + ".luau" for r in sorted(RACES)), case + "-review.json"]
        for name in files:
            left, right = first / name, second / name
            assert left.read_bytes() == right.read_bytes(), f"Unstable export: {name}"
            if name.endswith(".luau"):
                text = left.read_text(encoding="utf-8")
                assert "markers = {\n\t\tEnd = " in text, f"Missing End marker: {name}"
                subprocess.run([compiler, str(left)], check=True, stdout=subprocess.DEVNULL)
        report = json.loads((first / files[-1]).read_text(encoding="utf-8"))
        assert report["sampleCount"] == samples and report["source"] == action
        assert report["nativeStudio"] == "not run"
        assert report["weapon"]["meshId"] == mesh and report["weapon"]["pitch"] == pitch
        assert set(report["races"]) == RACES
        for race, measured in report["races"].items():
            shared, fitted = measured["shared"], measured["raceFit"]
            assert all(isfinite(value) for value in (*shared.values(), *fitted.values()))
            assert shared["minFootBoxY"] < 0 < fitted["minFootBoxY"], f"Floor fit regression: {case} {race}"
            assert fitted["minWorkingTipY"] > 0, f"Tip floor regression: {case} {race}"
            if case == "battle-axe":
                assert fitted["offhandMaxStuds"] < shared["offhandMaxStuds"]
                assert fitted["offhandOver0_12Studs"] < shared["offhandOver0_12Studs"]
                assert report["axeGripComparisonSpacingStuds"] == 0.8
                assert report["axeGripComparisonSampleCount"] == 197
                comparison = measured["axeGripComparison"]
                baseline = comparison["leftArmOnly"]
                assert baseline["offhandOver0_12Studs"] > 0
                outward = comparison["outwardElbows"]
                assert outward["offhandMaxStuds"] < 0.05 and outward["offhandOver0_12Studs"] == 0
                assert outward["bladeOverlapSamples"] == 0
                assert outward["haftOverlapSamples"] > baseline["haftOverlapSamples"]
                assert set(measured["axeGripRejections"]["outwardElbows"]) == {
                    "joint continuity", "weapon clearance",
                }
                for label in ("chestLeft", "chestRight"):
                    trial = comparison[label]
                    assert trial["bladeOverlapSamples"] == 0
                    assert trial["haftOverlapSamples"] > baseline["haftOverlapSamples"]
                    assert "weapon clearance" in measured["axeGripRejections"][label]
                    assert "joint continuity" in measured["axeGripRejections"][label]
                assert comparison["chestRight"]["offhandOver0_12Studs"] == 0
                for label in ("bothArms", "outwardElbows", "chestLeft", "chestRight"):
                    trial = comparison[label]
                    assert all(isfinite(value) for value in trial.values())
                    assert trial["minFootBoxY"] == baseline["minFootBoxY"]
                    assert trial["plantedFootMaxStepStuds"] == baseline["plantedFootMaxStepStuds"]
                    assert trial["plantedFootSamplePairs"] == baseline["plantedFootSamplePairs"]
                    assert measured["axeGripRejections"][label], "Recheck gate before exporting a replacement"
                    assert not (first / f"{module}{race}-{label}.luau").exists()
        print(f"PASS: {case}, deterministic shared/four-race Luau and real-rig fit report")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("repeat", type=Path)
    parser.add_argument("--compiler", default="luau-compile")
    args = parser.parse_args()
    check(args.reference, args.repeat, args.compiler)
