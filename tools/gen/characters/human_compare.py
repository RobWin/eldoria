"""Fixed-camera comparison renders: human body types and bandits next to the orc body (before/after reviews).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_compare.py -- --render assets/previews/human-body-compare/after \
    [--only bodies-front,...] [--threads N]

Reads the generators only (no .blend is opened or saved). The camera bounds are constants, so two runs with
different geometry stay comparable pixel by pixel. Row 1: the bare body types; row 2: bandit samples; the orc
body stands at the right end of both rows.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import orc_body as orc  # noqa: E402
import human_body as hb  # noqa: E402
import human_bandit as bandit  # noqa: E402

BODIES = list(hb.BODY_TYPES)
BANDITS = ["crow-pell", "nib", "gallows-finn", "bull-garr", "fat-odo", "big-bram", "long-silas"]
CLOSE = [("body", "reference"), ("body", "strong"), ("bandit", "bull-garr"), ("bandit", "big-bram"), ("orc", "")]
CLOTHED = [("bandit", n) for n in ("crow-pell", "gallows-finn", "fat-odo", "greasy-hamm", "long-silas")]
RAISED_POSE = {"LeftShoulder": (0, 0, -125), "RightShoulder": (0, 0, 125), "LeftElbow": (15, 0, 0),
               "RightElbow": (15, 0, 0)}
PITCH_X, PITCH_Z = 1.15, 2.1  # metres
ANGLES = {"front": 0, "side": 90, "three-quarter": 38, "rear": 180}


def orc_geos():
    out = {}
    for part, (fn, mirror) in orc.BUILDERS.items():
        g = fn()
        g = g.mirrored_x() if mirror else g
        orc.fit_to_box(g, orc.part_size(part))
        out[part] = g
    return out


def main():
    p = argparse.ArgumentParser(prog="human_compare.py")
    p.add_argument("--render", required=True)
    p.add_argument("--only", default="", help="comma-separated sheet names")
    p.add_argument("--threads", type=int, default=12)
    args = p.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    items, _pieces, objs = bandit.build()
    for name, item in items.items():  # body parts no bandit wears
        if name not in objs:
            objs[name] = bpy.data.objects.new(name, orc.make_mesh(name, item["geo"]))
    orcs = orc_geos()
    orc_meshes = {part: orc.make_mesh(orc.PREFIX + part, g) for part, g in orcs.items()}
    serial = [0]

    def figure(kind, name, pose):
        serial[0] += 1
        label = f"{serial[0]} {kind} {name}"
        if kind == "orc":
            col = bpy.data.collections.new(f"PREVIEW | {label}")
            bpy.context.scene.collection.children.link(col)
            for part, m in orc.ground(orc.pose_cframes(pose or {}), orcs).items():
                o = bpy.data.objects.new(f"{label} | {part}", orc_meshes[part])
                o.matrix_world = orc.blender_matrix(m)
                col.objects.link(o)
            return col
        if kind == "body":
            addons = [hb.PREFIX + "Belly_Shell"] if name == "fat" else []
            return hb.add_character(objs, hb.assemble(items, name, addons=addons, pose=pose)[0], label)
        body, swaps, addons, tone = bandit.sample_parts(name)
        col = hb.add_character(objs, hb.assemble(items, body, swaps=swaps, addons=addons, pose=pose)[0], label,
                               tone=tone)
        bandit.dye_character(col, bandit.SAMPLES[name]["remap"])
        return col

    def sheet(name, rows, angle, pose=None, lo=None, hi=None, res=(2000, 1160), pitch=PITCH_X):
        if args.only and name not in args.only.split(","):
            return
        shown = set()
        for r, row in enumerate(rows):
            for i, (kind, who) in enumerate(row):
                col = figure(kind, who, pose)
                shown.add(col.name)
                put = Matrix.Translation(((i - (len(row) - 1) / 2) * pitch, 0, (len(rows) - 1 - r) * PITCH_Z))
                for o in col.objects:
                    o.matrix_world = put @ Matrix.Rotation(math.radians(angle), 4, "Z") @ o.matrix_world
        orc.set_visible(shown)
        half = (len(rows[0]) - 1) / 2 * pitch + 0.55
        lo = lo or Vector((-half, -0.6, -0.05))
        hi = hi or Vector((half, 0.6, (len(rows) - 1) * PITCH_Z + 1.95))
        path, = cc.render_views(Path(args.render).resolve(), name + "-", lo, hi, views=("front",), resolution=res,
                                threads=args.threads, samples=24, margin=1.0)
        final = path.with_name(name + ".png")
        path.replace(final)
        print("RENDER", final)

    rows = [[("body", b) for b in BODIES] + [("orc", "")], [("bandit", b) for b in BANDITS] + [("orc", "")]]
    for view, angle in ANGLES.items():
        sheet(f"lineup-{view}", rows, angle)
    for view in ("front", "three-quarter"):  # shoulders close up
        for name, who in (("shoulders", CLOSE), ("clothed", CLOTHED)):
            sheet(f"{name}-{view}", [who], ANGLES[view], lo=Vector((-2.6, -0.6, 0.72)),
                  hi=Vector((2.6, 0.6, 1.72)), res=(2000, 400), pitch=1.04)
        sheet(f"raised-{view}", rows, ANGLES[view], pose=RAISED_POSE, pitch=1.6, res=(2000, 860),
              hi=Vector((6.2, 0.6, PITCH_Z + 2.35)), lo=Vector((-6.2, -0.6, -0.05)))


if __name__ == "__main__":
    main()
