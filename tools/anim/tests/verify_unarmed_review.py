"""Verify repeatability, original unarmed marker timing and four-rig clearance."""
import argparse
import json
from pathlib import Path
import subprocess

RACES = ("Human", "Elf", "Dwarf", "Orc")
MARKERS = {"Jab": (.2, .8667), "Cross": (.2667, 1), "Hook": (.2667, .4667)}


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("first", type=Path)
    parser.add_argument("repeat", type=Path)
    parser.add_argument("--mesh-report", type=Path, required=True)
    parser.add_argument("--lune", required=True)
    args = parser.parse_args()
    files = ["unarmed-metrics.json", "unarmed-poses.json",
             *(f"Unarmed{move}Review{race}.luau" for move in MARKERS for race in RACES)]
    for name in files:
        assert (args.first/name).read_bytes() == (args.repeat/name).read_bytes(), name
    metrics = load(args.first/"unarmed-metrics.json")
    poses = load(args.first/"unarmed-poses.json")
    probes = load(args.mesh_report)
    assert tuple(probes) == RACES
    for move, (impact, end) in MARKERS.items():
        expected = {"Impact": impact, "End": end}
        assert metrics[move]["markers"] == expected
        for race in RACES:
            label = f"{move}/{race}"
            move_data = poses[move]["after"][race]
            times = [key["time"] for key in move_data["keyframes"]]
            assert times == sorted(set(times)) and all(t in times for t in (0, impact, end)), label
            calc = metrics[move]["races"][race]["after"]
            assert .0 < calc["minFootY"] < .02 and calc["maxPlantedDrift"] == 0, label
            assert calc["fistRecoveryError"] <= .005 and calc["maxFistSpeed"] >= 9, label
            assert calc["impactForwardFromTorso"] >= 1.15, label
            bounds = probes[race][move]
            assert bounds["before"]["sampleCount"] == bounds["after"]["sampleCount"], label
            assert not bounds["after"]["contacts"], (label, bounds["after"]["contacts"])
            dump = subprocess.check_output([args.lune, "run", "tools/anim/dump_clip.luau",
                                            str(args.first/f"Unarmed{move}Review{race}.luau")])
            assert json.loads(dump)["markers"] == expected, label
    print("PASS: twelve byte-identical unarmed bakes, exact marker timing, clearance, planted feet and recovery")


if __name__ == "__main__":
    main()
