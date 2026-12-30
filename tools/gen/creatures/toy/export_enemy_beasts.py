"""Static multi-mesh GLB per preset of the creature enemies (giant spider, basilisk, dragon), built through the generators' own build().

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python export_enemy_beasts.py -- --out DIR
      [--creature giant_spider|basilisk|dragon] [--preset ID] [--version N]

Output: DIR/enemy-<preset id>-v<N>.glb; an existing file is never overwritten and no .blend is saved. --out has no default on purpose.
Same file conventions as tools/gen/characters/export_enemy_glb.py (R15 enemies): 1 unit = 1 stud, +Y up, ground at y = 0, the creature
faces +Z, COLOR_0 holds the on-screen colour as sRGB numbers, no materials, textures or rig. Meshes named *_glow are meant for Neon.
Every file is written to a temporary folder, read back and compared with the build before it is copied to DIR.
"""
import argparse
import hashlib
import importlib
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_beast_common as B  # noqa: E402  (also puts tools/gen/characters on the path)
import export_enemy_glb as eg  # noqa: E402
import export_hero as eh  # noqa: E402

CREATURES = {"giant_spider": "enemy_giant_spider", "basilisk": "enemy_basilisk", "dragon": "enemy_dragon"}
TOL = 1.5 / 255


def corners(m):
    v = np.array([tuple(p) for p in m["verts"]])[np.array(m["faces"]).reshape(-1)]
    return v * (-1, 1, -1), np.array(m["colours"])  # Roblox axes -> glTF axes (creature faces +Z)


def verify(meshes, path):
    eh.check_glb(path, {n: len(m["faces"]) for n, m in meshes.items()})
    raw = eg.read_glb(np, path)
    pos_err = col_err = 0.0
    low, high = 1e9, -1e9
    for name, m in meshes.items():
        pos, col = corners(m)
        pos_err = max(pos_err, float(np.abs(raw[name][0] - pos).max()))
        col_err = max(col_err, float(np.abs(raw[name][1] - col).max()))
        low, high = min(low, raw[name][0][:, 1].min()), max(high, raw[name][0][:, 1].max())
    assert pos_err < 1e-3 and col_err < TOL, f"file differs from the build: position {pos_err}, colour {col_err}"
    assert abs(low) < 2e-3, f"lowest point at {low}"
    return high - low, pos_err, col_err


def check_blend(gen, meshes):
    """The committed .blend of the default preset has the same meshes, positions and colours as the build."""
    with bpy.data.libraries.load(str(B.REPO / "assets/source" / f"{gen.ID}.blend")) as (src, dst):
        dst.meshes = list(src.meshes)
    got = {me.name.split(".")[0]: me for me in dst.meshes}
    assert set(got) == set(meshes), "meshes of the .blend differ from the build"
    for name, me in got.items():
        m = meshes[name]
        co = np.zeros(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("co", co)
        want = np.array([tuple(B.STUD_M * (B.cr.P @ v)) for v in m["verts"]])
        assert np.abs(co.reshape(-1, 3) - want).max() < 1e-4, (name, "positions differ")
        col = np.zeros(len(me.loops) * 4, np.float32)
        me.color_attributes[B.ATTR].data.foreach_get("color", col)
        lin = np.array([[B.linear(x) for x in c] for c in m["colours"]])
        assert np.abs(col.reshape(-1, 4)[:, :3] - lin).max() < TOL, (name, "colours differ")


def main():
    ap = argparse.ArgumentParser(prog="export_enemy_beasts.py")
    ap.add_argument("--out", required=True)
    ap.add_argument("--creature", choices=CREATURES)
    ap.add_argument("--preset")
    ap.add_argument("--version", type=int, default=1)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    gens = [importlib.import_module(f) for c, f in CREATURES.items() if a.creature in (None, c)]
    out = Path(a.out).resolve()
    jobs = [(g, pid, out / f"enemy-{pid}-v{a.version}.glb") for g in gens for pid in g.PRESETS if a.preset in (None, pid)]
    if not jobs:
        raise SystemExit(f"unknown preset {a.preset}")
    taken = [t.name for _, _, t in jobs if t.exists()]
    if taken:
        raise SystemExit(f"already there, nothing written (use --version): {taken}")
    out.mkdir(parents=True, exist_ok=True)
    for gen, pid, target in jobs:
        meshes, _ = B.build(gen, pid)
        objects = B.scene(gen, meshes, 1.0, False, False)
        with tempfile.TemporaryDirectory() as tmp:
            draft = Path(tmp) / target.name
            eh.write_glb(draft, objects)
            height, pos_err, col_err = verify(meshes, draft)
            data = draft.read_bytes()
        if pid == gen.DEFAULT:
            check_blend(gen, meshes)
        with open(target, "xb") as f:
            f.write(data)
        print(f"GLB {target.name}: sha256 {hashlib.sha256(data).hexdigest()}, {len(data)} bytes, {len(meshes)} meshes, {sum(len(m['faces']) for m in meshes.values())} triangles, "
              f"height {height:.3f} studs, glow {[n for n in meshes if n.endswith('_glow')]}, position error {pos_err:.6f}, colour error {col_err * 255:.3f}/255")


if __name__ == "__main__":
    main()
