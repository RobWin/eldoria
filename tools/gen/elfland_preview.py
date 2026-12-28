"""Coloured preview renders of the elf realm landscape kit (vertex colours shown). Output is NOT committed.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/elfland_preview.py -- [--only id,id] [--out DIR] [--samples N] [--parts] [--overview] [--contact] [--tree]

Reads assets/source/<id>.blend (or the exported GLB with ELFLAND_GLB=1, which proves COLOR_0 survives the export). Per
asset: front/side/rear/three-quarter PNGs, then one `uebersicht.png` sheet with all modules labelled. --tree renders one
stacked giant tree. Default folder: %USERPROFILE%/Documents/EldoriaBackup/toy-elf-preview.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import elfland_render as R  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = Path(argv[argv.index("--out") + 1]) if "--out" in argv else R.OUT_DEFAULT
SAMPLES = int(argv[argv.index("--samples") + 1]) if "--samples" in argv else 24
ids = sorted(p.stem for p in (R.REPO / "assets" / "specs").glob("env-elfland-*.json"))
only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else ids
only = [i if i.startswith("env-elfland-") else "env-elfland-" + i for i in only]
OUT.mkdir(parents=True, exist_ok=True)


def render_parts():
    for aid in only:
        sc = R.reset(SAMPLES)
        sc.view_settings.view_transform = R.TONE
        R.world(sc, (0.62, 0.74, 0.92), 0.75)
        R.sun(sc, 2.6, (math.radians(50), 0, math.radians(35)))
        for o in R.instance(sc, aid):
            pass
        objs = [o for o in sc.objects if o.type == "MESH"]
        pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
        lo = Vector(tuple(min(p[i] for p in pts) for i in range(3)))
        hi = Vector(tuple(max(p[i] for p in pts) for i in range(3)))
        ctr = (lo + hi) / 2
        size = (hi - lo).length
        R.floor(sc, size * 6, (0.12, 0.25, 0.07), lo.z - 0.02)
        for name, vec in (("front", (0, -1, 0.15)), ("side", (1, 0, 0.15)), ("rear", (0, 1, 0.15)), ("three-quarter", (1, -1, 0.65))):
            R.camera(sc, ctr + Vector(vec).normalized() * size * 2.2, ctr, ortho=size * 1.12)
            R.render(sc, OUT / f"{aid}-{name}.png", 512, 512)
        print("part", aid)


def render_sheets():
    for aid in only:
        R.board([(OUT / f"{aid}-{v}.png", v) for v in ("front", "side", "rear", "three-quarter")], 2, 512, OUT / f"{aid}-sheet.png")


def render_contact():
    """Review pages: five modules per page, one row each, all four views."""
    for n in range(0, len(only), 5):
        R.board([(OUT / f"{a}-{v}.png", f"{a.replace('env-elfland-', '')} {v}") for a in only[n:n + 5] for v in ("front", "side", "rear", "three-quarter")], 4, 400, OUT / f"kontaktbogen-{n // 5 + 1}.png", label_size=18)


def render_overview():
    files = [(OUT / f"{a}-three-quarter.png", a.replace("env-elfland-", "")) for a in ids]
    R.board(files, 7, 360, OUT / "uebersicht.png", label_size=15)
    print("overview done")


def render_tree():
    """One giant tree from the modules (limbs and crowns included), to check stacking, height and crown width."""
    import elfland_kit as K
    from mathutils import Matrix
    sc = R.reset(SAMPLES)
    R.world(sc, (0.30, 0.55, 1.0), 1.6)
    R.sun(sc, 4.2, (math.radians(55), 0, math.radians(-30)))
    R.floor(sc, 1600, (0.07, 0.22, 0.035))
    items, joints = K.giant_tree_items("T", 0, 0, 0.0, 4, 0.0)
    byname = {i["name"]: i for i in items}
    for it in items:
        if it["pos"] is None:
            ln = byname[it["onLimb"]]
            m = Matrix.Translation(ln["pos"]) @ Matrix.Rotation(math.radians(ln["yaw"]), 4, "Z")
            tip = m @ Vector((K.LIMB_B_LEN, 0, K.LIMB_B_RISE + 0.8))
            it["pos"] = list(tip)
        R.instance(sc, it["id"], it["pos"], it["yaw"])
    print("items", len(items))
    R.camera(sc, (330, -420, 150), (0, 0, 95), lens=34)
    R.render(sc, OUT / "tree-stack.png", 1000, 1200)


flags = [a for a in argv if a.startswith("--")]
everything = not any(f in flags for f in ("--parts", "--overview", "--tree", "--sheets", "--contact"))
if everything or "--parts" in flags:
    render_parts()
if "--sheets" in flags:
    render_sheets()
if everything or "--overview" in flags:
    render_overview()
if "--contact" in flags:
    render_contact()
if "--tree" in flags:
    render_tree()
