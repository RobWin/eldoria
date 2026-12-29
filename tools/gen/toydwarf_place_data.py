"""Freeze the "castle in the mountain" sample layout and the collision of the toy dwarf kit for Roblox (Blender headless).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/toydwarf_place_data.py -- [--rev COMMIT] [--out FILE]

Reads the kit at a fixed commit (default REV) with `git archive`, never the working tree, and writes tools/studio/vr_toydwarf_data.luau.
The layout is recorded by running render_scene() of toy_dwarf_landscape_render.py with a recording put() in place of everything that draws.
Left out: env-toy-* pieces and the stand-ins of the scene (massif, peaks, water, clouds, figures, lamps, dark tunnel planes).
Added here, not in the scene: see fills(). Free pieces that lost the grass tile below them are lowered onto the ground.

Coordinates: Blender (x, y, z), z up -> Roblox (x, z, -y); a turn of d degrees about z is a turn of d degrees about Y.
"""
import argparse
import importlib
import io
import json
import math
import subprocess
import sys
import tarfile
import tempfile
from itertools import combinations
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "tools/studio/vr_toydwarf_data.luau"
REV = "1f0728bd"
P = "env-toydwarf-"
AREA = 600                 # studs, both sides of the square that the layout has to fit
GROUND = -0.5              # scene height of the terrain surface: the lower side of the ground tiles
SKIRT = -3.0               # lower end of the foundations
EPS = 1e-6


class SceneDone(Exception):
    pass


def fail(message):
    raise SystemExit(f"toydwarf_place_data: {message}")


# ---------------------------------------------------------------------------------------------- the frozen commit
def checkout(rev, folder):
    got = subprocess.run(["git", "archive", rev, "tools/gen", "assets/specs"], cwd=ROOT, capture_output=True)
    if got.returncode:
        fail(f"commit {rev} is not in this clone: {got.stderr.decode(errors='replace').strip()}")
    with tarfile.open(fileobj=io.BytesIO(got.stdout)) as tar:
        tar.extractall(folder, filter="data")


def record_scene(folder):
    """(placements of the kit, number of env-toy-* pieces left out)."""
    sys.path.insert(0, str(folder / "tools/gen"))
    sys.argv = sys.argv[:1]
    render = importlib.import_module("toy_dwarf_landscape_render")
    if folder.resolve() not in Path(render.__file__).resolve().parents:
        fail(f"wrong render script {render.__file__}")
    found, foreign = [], []

    def put(aid, x=0.0, y=0.0, z=0.0, deg=0.0, scale=1.0, lights=0.0, doors=0.0):
        aid = aid if aid.startswith("env-") else P + aid
        (found if aid.startswith(P) else foreign).append({"id": aid, "at": (x, y, z), "deg": deg, "scale": scale})

    def stop(*_args, **_kwargs):      # the first figure stands behind the last put()
        raise SceneDone

    def nothing(*_args, **_kwargs):
        return None

    render.put, render.figure = put, stop
    for name in ("sky", "sun", "massif", "lamp", "plane"):
        setattr(render, name, nothing)
    try:
        render.render_scene()
    except SceneDone:
        return found, len(foreign)
    fail("render_scene() ended without the first figure")


# ---------------------------------------------------------------------------------------------- collision
def to_roblox(v):
    return (v[0], v[2], -v[1])


def block(lo, hi):
    return {"shape": "Block", "p": to_roblox([(a + b) / 2 for a, b in zip(lo, hi)]), "s": (hi[0] - lo[0], hi[2] - lo[2], hi[1] - lo[1])}


def outline(points):
    """Convex hull of 2D points, counter-clockwise."""
    pts = sorted(set(points))

    def half(seq):
        out = []
        for q in seq:
            while len(out) > 1 and (out[-1][0] - out[-2][0]) * (q[1] - out[-2][1]) - (out[-1][1] - out[-2][1]) * (q[0] - out[-2][0]) <= EPS:
                out.pop()
            out.append(q)
        return out[:-1]
    return half(pts) + half(pts[::-1])


def exact_wedge(verts):
    """A prism along x or y whose section has one sloping edge = one wedge and at most one box. None for anything else."""
    for a in (0, 1):
        ends = sorted({v[a] for v in verts})
        if len(ends) != 2:
            continue
        h = 1 - a
        section = [{(v[h], v[2]) for v in verts if v[a] == e} for e in ends]
        if section[0] != section[1]:
            continue
        ring = outline(section[0])
        slopes = [(p, q) for p, q in zip(ring, ring[1:] + ring[:1]) if abs(p[0] - q[0]) > EPS and abs(p[1] - q[1]) > EPS]
        if len(slopes) != 1:
            continue
        (p, q), low, high = slopes[0], [min(c) for c in zip(*ring)], [max(c) for c in zip(*ring)]
        e_lo, e_hi = [min(p[i], q[i]) for i in (0, 1)], [max(p[i], q[i]) for i in (0, 1)]
        centre = [sum(c) / len(ring) for c in zip(*ring)]
        normal = (q[1] - p[1], p[0] - q[0])
        inward = 1 if sum(n * (c - e) for n, c, e in zip(normal, centre, p)) > 0 else -1
        side = [1 if n * inward > 0 else -1 for n in normal]                  # where the upright and the flat face lie

        def span(lo2, hi2):
            lo, hi = [0, 0, lo2[1]], [0, 0, hi2[1]]
            lo[a], hi[a], lo[h], hi[h] = ends[0], ends[1], lo2[0], hi2[0]
            return lo, hi
        # Roblox wedge: upright face at +Z, flat face at -Y.
        back = [0, 0, 0]
        back[h] = side[0]
        back, up = to_roblox(back), (0, -side[1], 0)
        right = (up[1] * back[2] - up[2] * back[1], up[2] * back[0] - up[0] * back[2], up[0] * back[1] - up[1] * back[0])
        lo, hi = span(e_lo, e_hi)
        wedge = {"shape": "Wedge", "p": block(lo, hi)["p"], "s": (ends[1] - ends[0], e_hi[1] - e_lo[1], e_hi[0] - e_lo[0]), "x": right, "y": up}
        out = [wedge]
        for i in (0, 1):
            for lo_i, hi_i in ((low[i], e_lo[i]), (e_hi[i], high[i])):
                if hi_i - lo_i > EPS:
                    lo2, hi2 = list(low), list(high)
                    lo2[i], hi2[i] = lo_i, hi_i
                    out.append(block(*span(lo2, hi2)))
        if len(out) > 2:
            continue
        return out
    return None


def slabs(verts):
    """Boxes around the slices of a hull: they always contain it. Flat hulls are cut along y, others by height."""
    low, high = [min(c) for c in zip(*verts)], [max(c) for c in zip(*verts)]
    flat = high[2] - low[2] <= 0.5
    axis = 1 if flat else 2
    count = 4 if flat else min(5, max(3, math.ceil((high[2] - low[2]) / 2)))
    cuts = [low[axis] + (high[axis] - low[axis]) * i / count for i in range(count + 1)]
    out = []
    for a, b in zip(cuts, cuts[1:]):
        pts = [v for v in verts if a - EPS <= v[axis] <= b + EPS]
        for p, q in combinations(verts, 2):
            for c in (a, b):
                if (p[axis] - c) * (q[axis] - c) < 0:
                    t = (c - p[axis]) / (q[axis] - p[axis])
                    pts.append([u + (w - u) * t for u, w in zip(p, q)])
        lo, hi = [min(c) for c in zip(*pts)], [max(c) for c in zip(*pts)]
        lo[axis], hi[axis] = a, b
        out.append(block(lo, hi))
    return out


def module(spec):
    boxes, door = [], None
    for proxy in spec["collision"]["proxies"]:
        centre, size = proxy["centerStuds"], proxy["sizeStuds"]
        if proxy["fidelity"] == "Box":
            parts = [block([c - s / 2 for c, s in zip(centre, size)], [c + s / 2 for c, s in zip(centre, size)])]
        elif proxy["fidelity"] == "Hull":
            parts = exact_wedge(proxy["verticesStuds"]) or slabs(proxy["verticesStuds"])
        else:
            fail(f"{spec['id']}: unknown proxy {proxy['fidelity']}")
        if proxy["name"] == "COL doors":
            door = {"collider": parts[0]}
            continue
        boxes += [{"name": proxy["name"], **part} for part in parts]
    leaves = spec["fit"].get("doors", {}).get("leaves", [])
    if bool(leaves) != (door is not None):
        fail(f"{spec['id']}: door leaves and door proxy do not match")
    if door:
        door["leaves"] = []
        for i, leaf in enumerate(leaves, 1):
            left = leaf["mesh"].endswith("_door-l")
            if leaf["openDeg"] != (90 if left else -90) or leaf["axis"] != "z":
                fail(f"{leaf['mesh']}: unexpected swing")
            door["leaves"].append({"name": f"Leaf{i}", "part": "door_l" if left else "door_r", "hinge": to_roblox(leaf["pivotStuds"]), "sign": 1 if left else -1})
    lo, hi = spec["boundsStuds"]["min"], spec["boundsStuds"]["max"]
    return {"bounds": block(lo, hi), "boxes": boxes, "door": door}


# ---------------------------------------------------------------------------------------------- placement
def turned(p, deg, at=(0, 0, 0), scale=1.0):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return (at[0] + scale * (p[0] * c - p[1] * s), at[1] + scale * (p[0] * s + p[1] * c), at[2] + scale * p[2])


def world_box(lo, hi, item):
    pts = [turned((x, y, z), item["deg"], item["at"], item["scale"]) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]
    return [min(c) for c in zip(*pts)], [max(c) for c in zip(*pts)]


def seat(items):
    """Free pieces at z = 0 that stood on a grass tile of the nature kit go down to the ground. Returns their number."""
    tiles = {(i["at"][0], i["at"][1]) for i in items if i["id"].startswith(P + "tile-") and i["at"][2] == -0.5}
    count = 0
    for item in items:
        x, y, z = item["at"]
        if z == 0 and item["id"].removeprefix(P).startswith(("ore-crystal", "ore-iron", "ore-gold", "rock-", "snow-mound")) \
                and (x // 8 * 8 + 4, y // 8 * 8 + 4) not in tiles:
            item["at"] = (x, y, GROUND)
            count += 1
    return count


def fills(items, specs):
    """Plain parts that the kit has no module for, as (name, kind, low, high) in scene coordinates.
    stone and dark are visible and solid. Every wall is at the edge of a passage or room, never in it."""
    out = []
    for item in items:                                   # foundations: ground tolerance and the 0.5 studs below the tiles
        name = item["id"].removeprefix(P)
        if item["at"][2] == 0 and name.startswith(("cliff-", "viaduct-", "stairs-", "rail-")):
            lo, hi = specs[item["id"]]["boundsStuds"]["min"], specs[item["id"]]["boundsStuds"]["max"]
            inset = 0.6 if name.startswith(("cliff-", "viaduct-")) else 0.3
            lo2 = [lo[0], lo[1] + inset, 0]
            hi2 = [hi[0], hi[1] - (0 if name.startswith("cliff-") else inset), 0]
            a, b = world_box(lo2, hi2, item)
            out.append((f"Foundation {name}", "stone", (a[0], a[1], SKIRT), (b[0], b[1], -0.05)))
    gates = [i for i in items if i["id"] == P + "cliff-hall-gate"]
    if [g["at"][2] for g in gates] != [16, 48, 16]:
        fail("the three hall gates are not where fills() expects them")

    def at_gate(gate, name, lo, hi):
        a, b = world_box(lo, hi, gate)
        out.append((name, "stone", tuple(a), tuple(b)))
    for n in (0, 2):                                     # court gate and far gate: a closed room of 15 studs behind the passage
        gate = gates[n]
        at_gate(gate, "Gate floor", (-9, -8 if n == 0 else 7.9, -2), (9, 24, 0))
        at_gate(gate, "Gate room left", (-9, 8, 0), (-8, 24, 20))
        at_gate(gate, "Gate room right", (8, 8, 0), (9, 24, 20))
        at_gate(gate, "Gate room rear", (-8, 23, 0), (8, 24, 20))
        at_gate(gate, "Gate room roof", (-9, 8, 20), (9, 24, 22))
    upper = gates[1]                                     # upper hall: paving and rear wall are modules, the rest is open
    at_gate(upper, "Hall terrace", (-48, -16, -2), (48, -6, 0))
    at_gate(upper, "Hall terrace left", (-48, -6, -2), (-30, 2, 0))
    at_gate(upper, "Hall terrace right", (30, -6, -2), (48, 2, 0))
    at_gate(gates[0], "Court rim left", (-64, -8, -2), (-9, 2, 0))        # the paving ends 1.4 studs before the castle front
    at_gate(gates[0], "Court rim right", (9, -8, -2), (64, 2, 0))
    at_gate(upper, "Hall side left", (-17, 15, -0.5), (-16, 24.5, 32))
    at_gate(upper, "Hall side right", (16, 15, -0.5), (17, 24.5, 32))
    at_gate(upper, "Hall roof", (-16, 8, 30), (16, 24.5, 31.9))
    for name, lo, hi in (                                # the tunnel behind the mine gate, below the court
        ("Tunnel floor", (-8, 0, -3), (8, 40, -0.05)), ("Tunnel left", (-9, 8, -3), (-8, 41, 15.4)), ("Tunnel right", (8, 8, -3), (9, 41, 15.4)),
        ("Tunnel rear", (-8, 40, -3), (8, 41, 15.4)), ("Tunnel roof", (-8, 8, 13.4), (8, 40, 15.4)),
    ):
        out.append((name, "dark", lo, hi))
    return out


# ---------------------------------------------------------------------------------------------- output
def num(v):
    text = f"{round(float(v), 3) + 0.0:.3f}".rstrip("0").rstrip(".")
    return "0" if text == "-0" else text


def vec(v):
    return "{ " + ", ".join(num(c) for c in v) + " }"


def shape_row(b):
    turn = f", x = {vec(b['x'])}, y = {vec(b['y'])}" if "x" in b else ""
    name = f'name = "{b["name"]}", ' if "name" in b else ""
    return f'{{ {name}shape = "{b["shape"]}", p = {vec(b["p"])}, s = {vec(b["s"])}{turn} }}'


def main():
    parser = argparse.ArgumentParser(prog="toydwarf_place_data.py")
    parser.add_argument("--rev", default=REV)
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        checkout(args.rev, folder)
        specs = {f.stem: json.loads(f.read_text(encoding="utf8")) for f in sorted((folder / "assets/specs").glob(P + "*.json"))}
        items, foreign = record_scene(folder)
    unknown = {i["id"] for i in items} - set(specs)
    if unknown or set(specs) - {i["id"] for i in items}:
        fail(f"layout and specs differ: {sorted(unknown)} {sorted(set(specs) - {i['id'] for i in items})}")
    lowered = seat(items)
    modules = {aid: module(spec) for aid, spec in specs.items()}
    extra = fills(items, specs)

    boxes = [world_box(specs[i["id"]]["boundsStuds"]["min"], specs[i["id"]]["boundsStuds"]["max"], i) for i in items]
    boxes += [(lo, hi) for _, _, lo, hi in extra]
    low, high = [min(b[0][k] for b in boxes) for k in range(3)], [max(b[1][k] for b in boxes) for k in range(3)]
    cx, cy = round((low[0] + high[0]) / 2), round((low[1] + high[1]) / 2)
    if max(high[0] - low[0], high[1] - low[1]) > AREA - 2:
        fail("the layout does not fit the area")

    def move(p):
        return (p[0] - cx, p[1] - cy, p[2])
    whole = block(move(low), move(high))
    lines = [
        "-- Generated by tools/gen/toydwarf_place_data.py. Do not edit by hand.",
        f"-- Toy dwarf kit at commit {args.rev}: collision of the modules and the frozen sample layout of the render script.",
        f"-- Roblox axes (x, y up, z), studs, relative to the middle of the layout = scene point ({cx}, {cy}) in Blender; front = +Z.",
        "-- p = centre, s = size. Wedge: CFrame.fromMatrix(p, x, y); its upright face is at local +Z, its flat face at local -Y.",
        "-- modules: in the frame of the module (pivot = bottom centre). layout: p = pivot, yaw in degrees about +Y, scale 1 if missing.",
        f"-- ground = height of the terrain surface in the layout. Left out: {foreign} pieces of env-toy-*; lowered onto the ground: {lowered}.",
        "-- stylua: ignore",
        "return {",
        "\tversion = 1,",
        f'\trev = "{args.rev}",',
        f"\tarea = {AREA},",
        f"\tcentre = {vec((cx, cy))},",
        f"\tground = {num(GROUND)},",
        f"\tbounds = {shape_row(whole)},",
        "\tmodules = {",
    ]
    for aid, m in modules.items():
        lines += [f'\t\t["{aid}"] = {{', f"\t\t\tbounds = {shape_row(m['bounds'])},", "\t\t\tboxes = {"]
        lines += [f"\t\t\t\t{shape_row(b)}," for b in m["boxes"]] + ["\t\t\t},"]
        if m["door"]:
            lines += ["\t\t\tdoor = {", f"\t\t\t\tcollider = {shape_row(m['door']['collider'])},", "\t\t\t\tleaves = {"]
            lines += [f'\t\t\t\t\t{{ name = "{q["name"]}", part = "{q["part"]}", hinge = {vec(q["hinge"])}, sign = {q["sign"]} }},' for q in m["door"]["leaves"]]
            lines += ["\t\t\t\t},", "\t\t\t},"]
        lines.append("\t\t},")
    lines += ["\t},", "\tlayout = {"]
    for i in items:
        scale = f", scale = {num(i['scale'])}" if i["scale"] != 1 else ""
        lines.append(f'\t\t{{ id = "{i["id"]}", p = {vec(to_roblox(move(i["at"])))}, yaw = {num(i["deg"])}{scale} }},')
    lines += ["\t},", "\tfills = {"]
    for name, kind, lo, hi in extra:
        b = block(move(lo), move(hi))
        lines.append(f'\t\t{{ name = "{name}", kind = "{kind}", p = {vec(b["p"])}, s = {vec(b["s"])} }},')
    lines += ["\t},", "}", ""]
    args.out.write_text("\n".join(lines), encoding="ascii", newline="\n")
    print(f"TOYDWARF {len(modules)} modules, {len(items)} placements, {len(extra)} fills, {foreign} foreign, {lowered} lowered, bounds {low} {high}, centre {cx} {cy}")


if __name__ == "__main__":
    main()
