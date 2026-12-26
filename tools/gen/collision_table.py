"""Collision table of the town and ashlands fortress kits: reads every COL node of the collision GLBs and writes a Luau module.

  py -I tools/gen/collision_table.py            write tools/studio/vr_kit_collision.luau
  py -I tools/gen/collision_table.py --check    fail when a module placed by tools/studio/vr_realmplace.luau has no entry,
                                                or (when the GLBs are there; assets/export is not in Git) the table is stale

Space: module pivot = GLB origin, glTF/Studio axes (Y up, module front = +Z), studs. The nodes carry no transform; a node with
one is refused. Shapes: "box" (yaw = degrees about +Y; not 0 for rotated boxes), "wedge" (WedgePart: high side = local +Z
turned by yaw). An octagonal prism becomes four rotated boxes over its bottom ring, a gable roof two wedges, a ramp one wedge.
Anything else is an error, so no shape is silently replaced by its bounding box.
"""
from __future__ import annotations

import json
import math
import re
import struct
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
EXPORT = REPO / "assets/export"
OUT = REPO / "tools/studio/vr_kit_collision.luau"
PLACER = REPO / "tools/studio/vr_realmplace.luau"
FAMILIES = ("env-townkit-", "env-ashlands-fortress-")
SUFFIX = "-collision.glb"
# Built without a collision GLB on purpose: hanging cloth and signs, out of reach.
COSMETIC = {"env-townkit-banner-wall-blue", "env-townkit-banner-wall-red", "env-townkit-bunting", "env-townkit-sign-hanging"}
EPS = 0.06


def read(path):
    """[(node name, unique points)] of one GLB."""
    data = path.read_bytes()
    size = struct.unpack("<I", data[12:16])[0]
    doc, blob = json.loads(data[20:20 + size]), data[28 + size:]
    out = []
    for node in doc["nodes"]:
        if "mesh" not in node:
            continue
        if any(k in node for k in ("matrix", "translation", "rotation", "scale", "children")):
            raise ValueError(f"{path.name}: node {node['name']} has a transform")
        points = []
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            acc = doc["accessors"][prim["attributes"]["POSITION"]]
            view = doc["bufferViews"][acc["bufferView"]]
            start, step = view.get("byteOffset", 0) + acc.get("byteOffset", 0), view.get("byteStride", 12)
            for i in range(acc["count"]):
                p = struct.unpack_from("<3f", blob, start + i * step)
                if not any(math.dist(p, q) < 0.01 for q in points):
                    points.append(p)
        out.append((node["name"], points))
    return out


def ring(points):
    """Corners in x/z sorted by angle."""
    cx, cz = sum(p[0] for p in points) / len(points), sum(p[2] for p in points) / len(points)
    return sorted(((p[0], p[2]) for p in points), key=lambda p: math.atan2(p[1] - cz, p[0] - cx))


def strips(corners, y0, y1):
    """Boxes between opposite sides of an even polygon (4 corners: one box, 8 corners: four)."""
    n, half, out = len(corners), len(corners) // 2, []
    for i in range(half if n > 4 else 1):
        a, b, c, d = corners[i], corners[(i + 1) % n], corners[i + half], corners[(i + half + 1) % n]
        width = (math.dist(a, b) + math.dist(c, d)) / 2
        m0, m1 = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2), ((c[0] + d[0]) / 2, (c[1] + d[1]) / 2)
        depth = math.dist(m0, m1)
        yaw = math.degrees(math.atan2(m1[0] - m0[0], m1[1] - m0[1])) % 180      # local Z along m0 -> m1
        if abs(yaw - 90) < 0.05:
            width, depth, yaw = depth, width, 0.0
        elif yaw < 0.05 or yaw > 179.95:
            yaw = 0.0
        out.append(("box", ((m0[0] + m1[0]) / 2, (y0 + y1) / 2, (m0[1] + m1[1]) / 2), (width, y1 - y0, depth), yaw))
    return out


def shapes(points):
    lo, hi = [min(p[k] for p in points) for k in range(3)], [max(p[k] for p in points) for k in range(3)]
    mid = [(a + b) / 2 for a, b in zip(lo, hi)]
    low = [p for p in points if p[1] < lo[1] + EPS]
    high = [p for p in points if p[1] > hi[1] - EPS]
    if len(points) == 8 and len(low) == len(high) == 4:
        a, b = ring(low), ring(high)
        sides = [math.dist(a[i], a[(i + 1) % 4]) for i in range(4)]
        square = abs(sides[0] - sides[2]) < EPS and abs(sides[1] - sides[3]) < EPS and \
            abs(math.dist(a[0], a[2]) - math.dist(a[1], a[3])) < EPS
        if square and all(min(math.dist(p, q) for q in b) < EPS for p in a):
            return strips(a, lo[1], hi[1])
    if len(points) == 16 and len(low) == len(high) == 8:
        return strips(ring(low), lo[1], hi[1])
    if len(points) == 6 and len(high) == 2 and abs(high[0][0] - mid[0]) < EPS and abs(high[1][0] - mid[0]) < EPS:
        h, w = hi[1] - lo[1], (hi[0] - lo[0]) / 2                               # gable roof, ridge along z
        return [("wedge", (mid[0] + s * w / 2, mid[1], mid[2]), (hi[2] - lo[2], h, w), yaw) for s, yaw in ((-1, 90.0), (1, -90.0))]
    if len(points) == 8 and len(high) == 2 and all(p[0] > hi[0] - EPS for p in high):
        return [("wedge", tuple(mid), (hi[2] - lo[2], hi[1] - lo[1], hi[0] - lo[0]), 90.0)]    # ramp rising towards +x
    raise ValueError(f"unknown collision shape with {len(points)} corners")


def modules():
    """{module id: [(node, kind, centre, size, yaw)]} from the GLBs."""
    out = {}
    for family in FAMILIES:
        for path in sorted(EXPORT.glob(family + "*" + SUFFIX)):
            rows = out.setdefault(path.name[:-len(SUFFIX)], [])
            for name, points in read(path):
                try:
                    found = shapes(points)
                except ValueError as error:
                    raise ValueError(f"{path.name}: {name}: {error}") from None
                rows += [(name.removeprefix("COL "), *shape) for shape in found]
        for path in EXPORT.glob(family + "*.glb"):                              # an unplanned gap is an error
            module = re.sub(r"(-collision|-lod\d)?\.glb$", "", path.name)
            if module not in out and module not in COSMETIC:
                raise ValueError(f"{module} has no collision GLB and is not listed as cosmetic")
    return out


def num(value):
    text = f"{value:.3f}".rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


def render(table):
    lines = [
        "-- Generated by tools/gen/collision_table.py. Do not edit by hand.",
        "-- Collision shapes per kit module, in module-pivot space, glTF/Studio axes (Y up, front = +Z), studs.",
        "-- { name, kind, x, y, z, sizeX, sizeY, sizeZ, yaw }: centre, size, degrees about +Y (not 0 = rotated box).",
        '-- kind "wedge" = WedgePart, its high side is local +Z after the turn. cosmetic = modules without collision on purpose.',
        "-- stylua: ignore",
        "local collision = {",
        "\tversion = 1,",
        "\tcosmetic = { " + ", ".join(f'["{m}"] = true' for m in sorted(COSMETIC)) + " },",
        "\tmodules = {",
    ]
    for module, rows in sorted(table.items()):
        lines.append(f'\t\t["{module}"] = {{')
        for name, kind, centre, size, yaw in rows:
            lines.append(f'\t\t\t{{ "{name}", "{kind}", ' + ", ".join(num(v) for v in (*centre, *size, yaw)) + " },")
        lines.append("\t\t},")
    return "\n".join(lines + ["\t},", "}", "", "return collision", ""])


def placed():
    """Module ids in the placer: "env-..." literals and the prefixes TK .. "x" / AF .. "x"."""
    text = PLACER.read_text(encoding="utf-8")
    out = set(re.findall(r'"(env-(?:townkit|ashlands-fortress)-[a-z0-9-]*[a-z0-9])"', text))
    out |= {FAMILIES[0] + m for m in re.findall(r'\bTK \.\. "([a-z0-9-]+)"', text)}
    out |= {FAMILIES[1] + m for m in re.findall(r'\bAF \.\. "([a-z0-9-]+)"', text)}
    return {m + size for m in out for size in (("s", "m", "l") if m.endswith("-") else ("",))}     # TK .. "house-roof-" .. key


def check():
    if not OUT.exists():
        return [f"{OUT.name} is missing"]
    text = OUT.read_text(encoding="utf-8")
    known = set(re.findall(r'^\t\t\["([^"]+)"\] = \{$', text, re.M)) | COSMETIC
    used = placed()
    errors = [f"{m} is placed but has no collision entry" for m in sorted(used - known)]
    if not used:
        errors.append(f"no module ids found in {PLACER.name}")
    if any(EXPORT.glob("env-townkit-*" + SUFFIX)):
        if render(modules()) != text:
            errors.append(f"{OUT.name} is stale: run the tool without --check")
    else:
        print("note: no GLBs in assets/export, freshness not checked")
    return errors


if __name__ == "__main__":
    if "--check" in sys.argv:
        problems = check()
        print("\n".join(problems) if problems else f"collision table OK ({len(placed())} placed modules)")
        raise SystemExit(1 if problems else 0)
    result = modules()
    OUT.write_text(render(result), encoding="utf-8", newline="\n")
    print(f"{OUT.relative_to(REPO)}: {len(result)} modules, {sum(map(len, result.values()))} shapes")
