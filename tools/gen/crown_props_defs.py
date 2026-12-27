"""Item table and plan fit of the Crown props (env-crown-prop-*). Pure Python, no bpy.

  py -I tools/gen/crown_props_defs.py --check     fireplace fits the Crown townhouse main room (exit 1 on error)

Units: studs; x east, y north, z up. Every prop has its pivot at the middle of its footprint on the floor and its front at -Y.
The generator (crown_props.py), the tests (tests/crown-props.test.mjs) and this check share these numbers.
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_layout as LY  # noqa: E402  (bpy-free, read-only)

PREFIX = "env-crown-prop-"
PIVOT = "middle of the footprint on the floor (x = y = 0, z = 0 is the lowest point); front = -Y in Blender (glTF +Z)"
FRONT = "-Y in Blender (+Z in glTF): bed foot, chair seat front, fireplace opening, market stall counter, well gable side faces +/-X"

# name: (title, target size w x d x h in studs, sheet label, tags, goesWith)
ITEMS = {
    "bed": ("Bed", (4.6, 8.0, 3.0), "Bett (einfach)", ("furniture", "bed", "interior", "bedroom"), ("env-crown-prop-chair", "env-crown-prop-table")),
    "table": ("Table", (6.0, 4.0, 2.8), "Tisch", ("furniture", "table", "interior"), ("env-crown-prop-chair",)),
    "chair": ("Chair", (2.4, 2.4, 4.1), "Stuhl", ("furniture", "chair", "interior"), ("env-crown-prop-table",)),
    "fireplace": ("Fireplace", (8.4, 4.0, 7.2), "Kamin", ("furniture", "fireplace", "hearth", "interior", "stone"), ("env-crown-prop-table", "env-crown-prop-bed")),
    "barrel": ("Barrel", (2.8, 2.8, 3.1), "Fass", ("barrel", "storage", "market", "outdoor"), ("env-crown-prop-market-stall",)),
    "market-stall": ("Market stall", (10.0, 6.0, 7.8), "Marktstand", ("market", "stall", "trade", "outdoor"), ("env-crown-prop-barrel",)),
    "well": ("Well", (8.0, 8.0, 8.7), "Brunnen", ("well", "village", "water", "outdoor"), ("env-crown-prop-barrel", "env-crown-prop-market-stall")),
}


def asset_id(name):
    return PREFIX + name


# fireplace placement in the townhouse main room: back wall, where the existing hearth stands (crown_kit_layout.MAIN_ITEMS)
def fireplace_rect():
    w, d, h = ITEMS["fireplace"][1]
    cx = 3.5
    cy = LY.MAIN_IN[3] - d / 2          # back against the inner face of the back wall
    return (cx - w / 2, cy - d / 2, cx + w / 2, cy + d / 2, LY.FLOOR, LY.FLOOR + h)


def check():
    errs = []
    x0, y0, x1, y1, z0, z1 = fireplace_rect()
    mi = LY.MAIN_IN
    if not (mi[0] <= x0 and x1 <= mi[2] and mi[1] <= y0 and y1 <= mi[3]):
        errs.append(f"fireplace footprint {(x0, y0, x1, y1)} leaves the main room {mi}")
    if z1 > LY.CEIL - LY.BEAM:
        errs.append(f"fireplace top {z1} reaches the ceiling beams ({LY.CEIL - LY.BEAM})")
    for name, x, y, yaw, k, role in LY.MAIN_ITEMS:
        if name == "cottage-hearth":
            continue                       # the fireplace replaces it
        fx, fy, _fh = LY.FOOT[name]
        fx, fy = fx * k, fy * k
        if yaw % 180:
            fx, fy = fy, fx
        if x0 < x + fx / 2 and x1 > x - fx / 2 and y0 < y + fy / 2 and y1 > y - fy / 2:
            errs.append(f"fireplace overlaps {name} at ({x}, {y})")
    return errs, (x0, y0, x1, y1, z0, z1)


if __name__ == "__main__":
    if "--check" in sys.argv:
        e, r = check()
        for m in e:
            print("ERROR", m)
        if e:
            sys.exit(1)
        print("crown props fit OK: fireplace %.1f..%.1f x %.1f..%.1f, top z %.1f, room x %.1f..%.1f y %.1f..%.1f, beams from z %.1f" % (
            r[0], r[2], r[1], r[3], r[5], LY.MAIN_IN[0], LY.MAIN_IN[2], LY.MAIN_IN[1], LY.MAIN_IN[3], LY.CEIL - LY.BEAM))
    else:
        for n, v in ITEMS.items():
            print(asset_id(n), v[1])
