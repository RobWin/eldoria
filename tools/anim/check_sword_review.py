"""Check the offline Sword A review outputs, never a gameplay approval."""
import json
import math
import sys
from pathlib import Path


def check(report, clip):
    rows = report["frames"]
    if len(rows) != 85 or clip["frameRate"] != 60 or len(clip["keyframes"]) != len(rows):
        raise ValueError("Incomplete attack/recovery")
    for i, (row, key) in enumerate(zip(rows, clip["keyframes"])):
        if not abs(row["time"] - i / 60) < 0.0001 or key["time"] != round(row["time"], 4):
            raise ValueError(f"Unmatched sample {i}")
        if row["overlaps"]:
            raise ValueError(f"Weapon intersects {row['overlaps']} at {i}")
        if len(row["tip"]) != 3 or not all(map(math.isfinite, row["tip"])) or row["tip"][1] < -2:
            raise ValueError(f"Invalid blade tip at {i}")
        for foot in ("LeftFoot", "RightFoot"):
            y, (x, z) = row["feet"][foot]
            if not all(map(math.isfinite, (x, y, z))) or y < -2.05:
                raise ValueError(f"Invalid {foot} at {i}")
    planted = [row["feet"]["RightFoot"] for row in rows[13:42]]
    drift = max(math.dist(point, planted[0][1]) for _, point in planted)
    if drift > 0.01 or max(abs(y + 2) for y, _ in planted) > 0.005:
        raise ValueError("Right support moved")
    if math.dist(rows[0]["tip"], rows[-1]["tip"]) > 0.1:
        raise ValueError("Recovery missed the initial guard")
    if max(math.dist(rows[0]["tip"], row["tip"]) for row in rows) < 3:
        raise ValueError("Insufficient swing")
    for field in ("bladeMaxErrorDeg", "edgeMaxErrorDeg"):
        if not 0 <= report["grip"][field] <= 0.5:
            raise ValueError(field)
    marks = clip["markers"]
    if not 0 < marks["TrailOn"] < marks["Hit"] < marks["TrailOff"] < marks["End"] == clip["duration"]:
        raise ValueError("Event order")
    return drift


if __name__ == "__main__":
    root = Path(sys.argv[1])
    data = [json.loads((root / f"ual2-sword-a-{name}.json").read_text()) for name in ("validation", "pose")]
    print(f"Offline checks passed. Maximum right support deviation {check(*data):.5f} studs")
