#!/usr/bin/env python3
"""Build a private annotated contact sheet from an authorized local video."""
import argparse
import bisect
import json
import math
from pathlib import Path
import subprocess
import tempfile

PHASES = ("anticipation", "active", "impact", "follow-through", "recovery")
X, Y = 320, 180


def run(*args):
    return subprocess.check_output(args, stderr=subprocess.PIPE)


def timestamps(video):
    out = run("ffprobe", "-v", "error", "-select_streams", "v:0", "-show_frames",
              "-show_entries", "frame=best_effort_timestamp_time", "-of", "json", str(video))
    values = [float(f["best_effort_timestamp_time"]) for f in json.loads(out)["frames"]]
    if not values or any(not math.isfinite(t) for t in values) or any(
        b < a for a, b in zip(values, values[1:])
    ):
        raise ValueError("Missing or non-monotonic presentation timestamps")
    return [t - values[0] for t in values]


def samples(pts, start, end, count, anchors=()):
    lo, hi = bisect.bisect_left(pts, start), bisect.bisect_right(pts, end)
    if hi - lo < count:
        raise ValueError(f"Only {hi - lo} frames in interval; need at least {count}")
    chosen = sorted({lo, hi - 1, *anchors})
    if any(not lo <= index < hi for index in chosen) or len(chosen) > count:
        raise ValueError("Phase anchors cannot fit in the requested interval and snapshot count")
    # Prefer the largest uncovered time intervals, including for variable frame rates.
    while len(chosen) < count:
        candidates = []
        for left, right in zip(chosen, chosen[1:]):
            middle = (pts[left] + pts[right]) / 2
            if right - left > 1:
                cut = bisect.bisect_left(pts, middle, left + 1, right)
                index = min(range(max(left + 1, cut - 1), min(right - 1, cut) + 1),
                            key=lambda i: abs(pts[i] - middle))
                candidates.append((min(pts[index] - pts[left], pts[right] - pts[index]), index))
        _, index = max(candidates)
        bisect.insort(chosen, index)
    return chosen


def phase_at(t, phases):
    if phases:
        keys = [x[0] for x in phases]
        i = bisect.bisect_right(keys, t) - 1
        if i >= 0:
            return phases[i][1]
    return "unlabeled"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("outdir", type=Path, help="New directory, outside Git")
    args = parser.parse_args()
    import cv2
    import numpy as np

    if not args.video.is_file():
        parser.error("Pass an authorized local video file, not a stream URL")
    spec = json.loads(args.manifest.read_text())
    source, action = spec["source"], spec["action"]
    if not all(isinstance(s, str) and s.strip() for s in (source, action)):
        raise ValueError("Source and action labels are required")
    start, end = float(spec["start"]), float(spec["end"])
    count = spec.get("count", 12)
    if not math.isfinite(start) or not math.isfinite(end) or not 0 <= start < end:
        raise ValueError("Expected finite 0 <= start < end")
    if type(count) is not int or not 8 <= count <= 16:
        raise ValueError("Expected 8–16 snapshots")
    phases = [(float(row["at"]), row["name"]) for row in spec.get("phases", [])]
    if any(not start <= t <= end or name not in PHASES for t, name in phases) or any(
        a[0] >= b[0] or PHASES.index(a[1]) >= PHASES.index(b[1])
        for a, b in zip(phases, phases[1:])
    ):
        raise ValueError("Phases must be known, unique and in increasing time and order; omit unknown phases")
    pts = timestamps(args.video.resolve())
    if end > pts[-1]:
        raise ValueError("End exceeds the last decoded frame")
    event_indices = {name: bisect.bisect_left(pts, t) for t, name in phases}
    chosen = samples(pts, start, end, count, event_indices.values())
    labels = spec.get("blade", {})
    if any(key not in {str(n) for n in chosen} for key in labels):
        raise ValueError("Blade labels must reference sampled source-frame indices")
    rows = math.ceil(count / 4)
    sheet = np.full((rows * (Y + 36) + 52, 4 * (X + 8) + 8, 3), 24, dtype=np.uint8)

    def label(s, x, y, scale=.48):
        cv2.putText(sheet, s, (x, y), cv2.FONT_HERSHEY_SIMPLEX, scale, (235, 235, 235), 1, cv2.LINE_AA)

    label(action[:100], 8, 20, .58)
    label(source[:130], 8, 41)
    report = []
    with tempfile.TemporaryDirectory() as work:
        # Keep plan order and original frame indices; do not assume constant fps.
        filt = "select=" + "+".join(f"eq(n\\,{n})" for n in chosen)
        run("ffmpeg", "-v", "error", "-nostdin", "-i", str(args.video.resolve()),
            "-map", "0:v:0", "-vf", filt, "-fps_mode", "passthrough", "-threads", "1",
            str(Path(work) / "%04d.png"))
        for j, index in enumerate(chosen):
            frame = cv2.imread(str(Path(work) / f"{j + 1:04d}.png"))
            if frame is None:
                raise RuntimeError(f"No decoded frame for source index {index}")
            h, w = frame.shape[:2]
            fit = min(X / w, Y / h)
            dw, dh = max(1, round(w * fit)), max(1, round(h * fit))
            left, top = 8 + j % 4 * (X + 8), 52 + j // 4 * (Y + 36)
            x, y = left + (X - dw) // 2, top + (Y - dh) // 2
            tile = cv2.resize(frame, (dw, dh), interpolation=cv2.INTER_AREA)
            blade = labels.get(str(index))
            if blade:
                def pixel(name):
                    u, v = blade[name]
                    if not (0 <= u <= 1 and 0 <= v <= 1):
                        raise ValueError(f"{name} must be normalized in the displayed frame")
                    return round(u * (dw - 1)), round(v * (dh - 1))
                grip, tip = pixel("hilt"), pixel("tip")
                cv2.line(tile, grip, tip, (40, 220, 245), 2, cv2.LINE_AA)
                cv2.circle(tile, grip, 4, (40, 220, 245), -1)
                cv2.circle(tile, tip, 4, (90, 90, 255), -1)
            sheet[y:y + dh, x:x + dw] = tile
            phase = phase_at(pts[index], phases)
            label(f"{pts[index]:.3f}s | frame {index} | {phase}", left, top + Y + 20)
            report.append({"frame": index, "pts_seconds": pts[index], "phase": phase, "blade": blade})

    args.outdir.mkdir(parents=True, exist_ok=False)
    if not cv2.imwrite(str(args.outdir / "sheet.png"), sheet):
        raise RuntimeError("Could not write sheet.png")
    (args.outdir / "frames.json").write_text(json.dumps({
        "source": source, "action": action, "start": start, "end": end,
        "duration_seconds": round(end - start, 6), "phase_source_frame": event_indices,
        "pts_basis": "video stream time relative to its first presented frame",
        "blade_coordinates": "manual normalized 2D screen space; not 3D",
        "frames": report
    }, indent=2) + "\n")


if __name__ == "__main__":
    main()
