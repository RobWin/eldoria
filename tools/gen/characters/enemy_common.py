"""Shared helpers of the enemy generators (skeleton warrior first; the orc script enemy_orc_warrior.py keeps its own copy and is untouched).

Everything here is parameterised, nothing runs at import time except reading constants: a generator calls load_deps(argv) once, which verifies the
pinned player-orc / human generator of commit aceea9a9 by git blob hash (CRLF normalised to LF), puts it on sys.path and returns the imported modules.
The root is --deps; else the working tree only if ALL pinned blobs match there; else builds/robelior-deps/aceea9a9.
The blob table below is a copy of EXPECTED_BLOBS in enemy_orc_warrior.py (tests/enemy-skeleton-warrior.test.mjs compares both tables).

Contents: pinned loader, preset resolution against a parts file, bake helpers and asserts (15 R15 parts, feet z = 0, triangle caps, mesh name length),
save_blend (tools/gen/common.py, keeps the absolute-path scan), render of the standard views and the comparison with a design sheet (run in a separate process:
the sheet is only read from a path given on the command line and the comparison image is written next to the renders, never into a tracked path).
Own procedural work, deterministic.
"""
import hashlib
import importlib.util
import json
import sys
from pathlib import Path
from types import SimpleNamespace

REPO = Path(__file__).resolve().parents[3]
CHAR_DIR = "tools/gen/characters"
DEPS_COMMIT = "aceea9a9"
DEPS_DEFAULT = REPO / "builds" / "robelior-deps" / DEPS_COMMIT
DEPS_HOWTO = (f"git archive {DEPS_COMMIT} -- tools/gen/characters assets/characters/robelior-fit.json assets/specs/r15-reference-rig.json"
              f" | tar -x -C builds/robelior-deps/{DEPS_COMMIT}")
# git blob sha1 (CRLF -> LF) of every module and data file of the pinned generator, at commit aceea9a9.
EXPECTED_BLOBS = {
    "tools/gen/characters/chars_common.py": "2e4b42f052f8a2c793ed81cccc037b97d68dd3ce",
    "tools/gen/characters/export_bandit_kit.py": "1a970c82a982c62d6d3573947785f931968883ce",
    "tools/gen/characters/export_hero.py": "d8024434e3ef7d631cceda15d8181fcca4e52164",
    "tools/gen/characters/export_lowpoly_kit.py": "f133351b68cf64038bed9d579854e16cbfb4e278",
    "tools/gen/characters/export_robelior_kit.py": "f4d7736c32c51eb4ec85b58f99a0789c0fa9aa0c",
    "tools/gen/characters/human_bandit.py": "f3c05a268b639ae28525566ccf1f30f37ede56ba",
    "tools/gen/characters/human_body.py": "651f4349d268c38608bb1e71b7c953c40a564e05",
    "tools/gen/characters/kit_split.py": "8a795abf2e36cdd49f086be914fc8ef21b0914a6",
    "tools/gen/characters/lowpoly_body.py": "c2a948801c377039bfff60b13269d8db54194f42",
    "tools/gen/characters/lowpoly_build.py": "557462c9d78391cd01d28da074e9e4bc4ae6b091",
    "tools/gen/characters/lowpoly_human.py": "23f876f6ed57598b98f4467e7e21fad58db91520",
    "tools/gen/characters/lowpoly_human_kit.py": "bcc927b807f8f7d544d15d97dd4faec140b3ed9d",
    "tools/gen/characters/lowpoly_lib.py": "d8332fe767c9be41f80ff1cd811b4aa73e24a544",
    "tools/gen/characters/orc_body.py": "bef01b3d8257284f4a9d6486981b95d2bd8b6ef7",
    "tools/gen/characters/robelior_human.py": "9638f384076a2acb828c45cf3cb0f9ecfefcdedc",
    "tools/gen/characters/robelior_orc.py": "e2fdd5134e64f27fcf4368d656bcb40817f1e59b",
    "tools/gen/characters/toy_human.py": "9d5f2a12f4829776cdc0588da780c28cc5b1638f",
    "tools/gen/characters/toy_lib.py": "dab68920f726ef8a436c694071ae9e24525c8685",
    "assets/characters/robelior-fit.json": "d9ea801e1130543b16df051ff9950a9d92886767",
    "assets/specs/r15-reference-rig.json": "255f4c5ee792027b253f97521b37269660c7eb5b",
}
HUMAN_HEIGHT = 5.327   # studs, top of the Head part of the human of assets/characters/robelior-fit.json


def blob_sha1(path):
    data = Path(path).read_bytes().replace(b"\r\n", b"\n")
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def deps_root(argv):
    """--deps wins; else REPO only if ALL pinned blobs of EXPECTED_BLOBS match there, else the pinned DEPS_DEFAULT root."""
    if "--deps" in argv:
        return Path(argv[argv.index("--deps") + 1]).resolve()
    if all((REPO / rel).exists() and blob_sha1(REPO / rel) == want for rel, want in EXPECTED_BLOBS.items()):
        return REPO
    return DEPS_DEFAULT


def verify_deps(root, table=None, commit=DEPS_COMMIT, howto=DEPS_HOWTO):
    bad = []
    for rel, want in (EXPECTED_BLOBS if table is None else table).items():
        p = Path(root) / rel
        if not p.exists():
            bad.append(f"{rel}: missing")
        elif blob_sha1(p) != want:
            bad.append(f"{rel}: blob {blob_sha1(p)} != expected {want}")
    if bad:
        raise SystemExit("reused generator does not match the pinned commit " + commit + ":\n  " + "\n  ".join(bad) + f"\n  get it with: {howto}")


def load_deps(argv):
    """Verify and import the pinned modules; returns a namespace (root, bpy, np, R, X, lb, T, H, eh, PARTS, ks)."""
    root = deps_root(argv)
    verify_deps(root)
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(root / CHAR_DIR))
    import bpy
    import numpy as np
    import export_hero as eh
    import export_robelior_kit as X
    import kit_split as ks
    import lowpoly_build as lb
    import robelior_human as R
    import toy_human as H
    import toy_lib as T
    from lowpoly_body import PARTS
    return SimpleNamespace(root=root, bpy=bpy, np=np, R=R, X=X, lb=lb, T=T, H=H, eh=eh, PARTS=PARTS, ks=ks)


def load_json(rel):
    return json.loads((REPO / rel).read_text(encoding="utf-8"))


def load_kit_data(parts_rel, presets_rel):
    return {p["id"]: p for p in load_json(parts_rel)["parts"]}, {p["id"]: p for p in load_json(presets_rel)["presets"]}


def resolve_preset(preset, parts, builders, slot_order, tiers, mandatory):
    """Validate a preset against the parts file and return the ordered picked part ids. ValueError on an unknown id, slot mismatch, excludes conflict,
    a part that does not fit the preset race, a part without builder, a missing mandatory slot or a tier without palette."""
    picked = []
    for slot, v in preset["picks"].items():
        for pid in ([v] if isinstance(v, str) else v):
            if pid not in parts:
                raise ValueError(f"preset {preset['id']}: unknown part id {pid}")
            if parts[pid]["slot"] != slot:
                raise ValueError(f"preset {preset['id']}: {pid} is a {parts[pid]['slot']} part, not {slot}")
            if preset["race"] not in parts[pid]["fits"]:
                raise ValueError(f"preset {preset['id']}: {pid} does not fit {preset['race']}")
            if pid not in builders:
                raise ValueError(f"preset {preset['id']}: {pid} has no builder")
            if pid in picked:
                raise ValueError(f"preset {preset['id']}: {pid} picked twice")
            picked.append(pid)
    for pid in picked:
        for ex in parts[pid].get("excludes", []):
            if ex in picked:
                raise ValueError(f"preset {preset['id']}: {pid} excludes {ex}")
    for slot in mandatory:
        if not any(parts[p]["slot"] == slot for p in picked):
            raise ValueError(f"preset {preset['id']}: no {slot} part")
    if preset["tier"] not in tiers:
        raise ValueError(f"preset {preset['id']}: no palette for tier {preset['tier']}")
    return sorted(picked, key=lambda p: slot_order.index(parts[p]["slot"]))


def check_part_meshes(preset, parts, picked, meshes):
    """The meshes built must be exactly the meshes the picked parts declare in the parts file."""
    want = {n for pid in picked for n in parts[pid]["meshes"]}
    if want != set(meshes):
        raise AssertionError(f"preset {preset['id']}: meshes differ from the parts file: missing {sorted(want - set(meshes))}, extra {sorted(set(meshes) - want)}")


def figure_extent(d, meshes):
    allv = d.np.vstack([m["v"] for m in meshes.values()])
    return allv.min(0), allv.max(0)


def head_top(rig):
    return float(rig.centre["Head"].z + rig.size("Head")[1] / 2)


def check(d, meshes, preset, max_mesh, max_total):
    """Asserts: triangle caps, mesh name length, all 15 R15 parts, feet (and the whole figure) at z = 0."""
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    cap = min(preset.get("maxTriangles", max_total), max_total)
    over = {n: t for n, t in tri.items() if t > max_mesh}
    assert not over, f"meshes over {max_mesh} triangles: {over}"
    assert sum(tri.values()) <= cap, f"preset {preset['id']}: {sum(tri.values())} triangles over {cap}"
    assert max(map(len, meshes)) <= 63, "mesh name too long"
    covered = {m["key"][2] for m in meshes.values()}
    assert covered == set(d.PARTS) and len(d.PARTS) == 15, f"R15 parts missing: {sorted(set(d.PARTS) - covered)}"
    lo, _hi = figure_extent(d, meshes)
    feet = min(m["v"][:, 2].min() for m in meshes.values() if m["key"][2].endswith("Foot"))
    assert abs(float(lo[2])) < 1e-3 and abs(float(feet)) < 1e-3, f"feet are not at z = 0 (lowest {lo[2]:.4f}, feet {feet:.4f})"


def non_manifold_edges(d, m):
    """Edges that do not have exactly two triangles (open sweeps and sheets have boundary edges)."""
    np = d.np
    f = m["f"]
    e = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), 1)
    _, cnt = np.unique(e, axis=0, return_counts=True)
    return int((cnt != 2).sum())


# ---------------------------------------------------------------- blend
def load_common():
    spec = importlib.util.spec_from_file_location("eldoria_gen_common", REPO / "tools/gen/common.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def save_blend(d, root_name, rig, meshes, path, skin_rgb=(255, 255, 255), hair_hex="#3a363c"):
    """Fresh scene: material, ROOT empty, one object per mesh with its origin at the R15 part centre; written with tools/gen/common.py save_blend, then scanned for absolute paths."""
    bpy, np, X, T, eh, lb = d.bpy, d.np, d.X, d.T, d.eh, d.lb
    C = load_common()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = lb.material()
    root = bpy.data.objects.new(f"ROOT | {root_name}", None)
    bpy.context.scene.collection.objects.link(root)
    skin, hair = np.array(skin_rgb, float) / 255, np.array(X.hex_rgb(T.rgb(hair_hex)), float) / 255
    for n, m in sorted(meshes.items()):
        c = np.array(rig.centre[m["key"][2]][:])
        me = bpy.data.meshes.new(n)
        me.from_pydata(((m["v"] - c) * X.STUD).tolist(), [], m["f"].tolist())
        me.polygons.foreach_set("use_smooth", np.ones(len(m["f"]), bool))
        me.normals_split_custom_set(m["loops"].tolist())
        kind = m["key"][3]
        mult = skin if kind == "skin" else hair if kind == "hair" else np.ones(3)
        for name, arr in (("Color", np.vectorize(X.linear)(X.stored_colour(m) * mult)), (eh.ATTR, X.stored_colour(m))):
            col = np.ones((m["f"].size, 4), np.float32)
            col[:, :3] = arr[m["f"].reshape(-1)]
            me.color_attributes.new(name, "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
        me.color_attributes.active_color_index = me.color_attributes.render_color_index = 0
        me.materials.append(mat)
        o = bpy.data.objects.new(n, me)
        bpy.context.scene.collection.objects.link(o)
        o.parent, o.location = root, tuple(c * X.STUD)
    bpy.context.preferences.filepaths.save_version = 0
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(path)
    hits = C.scan_blend_for_absolute_paths(path)
    assert not hits, f"absolute paths in the .blend: {hits}"


# ---------------------------------------------------------------- pictures
VIEWS = {"front": (0, 5), "left": (90, 5), "right": (-90, 5), "back": (180, 5), "three-quarter": (-36, 8), "top": (0, 89)}


def render(d, rig, meshes, names, out, views, res, samples, stand_pose, skin_rgb=(255, 255, 255), hair_hex="#3a363c", top_pad=.6):
    """Render the standard views of the whole figure (same camera distance in every view) and two face close-ups of the Head meshes."""
    bpy, X, lb, T = d.bpy, d.X, d.lb, d.T
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    hair_rgb = X.hex_rgb(T.rgb(hair_hex))
    height = (head_top(rig) + top_pad) * X.STUD
    for label, (az, el) in VIEWS.items():
        if "all" not in views and label not in views:
            continue
        F = X.dress(rig, meshes, names, skin_rgb, hair_rgb, mat)
        lb.pose_worn(F, stand_pose)
        lb.shot(cam, tt, out / f"{label}.png", (0, 0, height * .50), height * 3.05, az, el, 85, (int(res * 1.12), res))
        X.clear(F)
    for label, az in (("face-front", 0), ("face-34", -32)):
        if "all" not in views and label not in views:
            continue
        sel = sorted(n for n, m in meshes.items() if m["key"][2] == "Head")
        F = X.dress(rig, meshes, sel, skin_rgb, hair_rgb, mat)
        lb.pose_worn(F, stand_pose)
        X.shot_figure(F, cam, tt, out / f"{label}.png", az, 5, res, rig, True)
        X.clear(F)


def compare(d, sheet_path, sheet_boxes, mine_paths, out_file, th=640):
    """Separate process: crops of the design sheet (top; boxes in a 1536 px wide sheet: x0, x1, y0, y1) above the renders of this model (bottom), every picture cropped to the figure
    and scaled to the same height. out_file must lie under builds/ or an untracked backup folder, never in a tracked path."""
    bpy, np = d.bpy, d.np
    img = bpy.data.images.load(str(sheet_path))
    w, h = img.size
    px = np.array(img.pixels[:], np.float32).reshape(h, w, 4)[::-1]
    s = w / 1536
    top = [px[int(y0 * s):int(y1 * s), int(x0 * s):int(x1 * s), :3] for x0, x1, y0, y1 in sheet_boxes]
    mine = []
    for p in mine_paths:
        im = bpy.data.images.load(str(p))
        mine.append(np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)[::-1, :, :3])

    def fit(a):
        bg = np.median(np.concatenate([a[:6].reshape(-1, 3), a[-6:].reshape(-1, 3), a[:, :6].reshape(-1, 3), a[:, -6:].reshape(-1, 3)]), 0)
        m = np.abs(a - bg).max(2) > .16
        ys, xs = np.where(m)
        pad = 6
        return a[max(ys.min() - pad, 0):ys.max() + pad, max(xs.min() - pad, 0):xs.max() + pad]
    rows = []
    for group in (top, mine):
        parts = []
        for a in map(fit, group):
            ww = int(a.shape[1] * th / a.shape[0])
            parts.append(a[np.linspace(0, a.shape[0] - 1, th).astype(int)][:, np.linspace(0, a.shape[1] - 1, ww).astype(int)])
        rows.append(np.concatenate(parts, 1))
    wmax = max(r.shape[1] for r in rows)
    rows = [np.pad(r, ((0, 0), (0, wmax - r.shape[1]), (0, 0)), constant_values=.18) for r in rows]
    full = np.concatenate(rows, 0)[::-1]
    res_img = bpy.data.images.new("cmp", full.shape[1], full.shape[0])
    rgba = np.ones((full.shape[0], full.shape[1], 4), np.float32)
    rgba[..., :3] = full
    res_img.pixels.foreach_set(rgba.reshape(-1))
    Path(out_file).parent.mkdir(parents=True, exist_ok=True)
    res_img.filepath_raw = str(out_file)
    res_img.file_format = "PNG"
    res_img.save()
