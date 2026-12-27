"""Driver for the rarity x wear variants of the traced toy swords (see tools/gen/traced_variants.py).

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_traced_variants.py -- --only <base asset id> [--variant Rare-used] [--grid]

Without --variant all 15 combinations (Common..Legendary x good/used/broken) are built, gated and written to
assets/variants/<asset id>.json (tracked manifest: base and variant mesh hashes, triangles, gate result). .blend and FBX
of the variants go to assets/export/variants/<asset id>/ (gitignored). --grid renders the broad face of every built
variant (columns rarity, rows wear) to assets/previews/<asset id>/varianten.png and four selected variants in three views to varianten-ansichten.png (both gitignored). The base build must still
hash to the base spec's meshSha256, otherwise the run stops.
"""

import argparse
import dataclasses
import json
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import traced_lib as T  # noqa: E402
import traced_variants as V  # noqa: E402

CELL_W, CELL_H = 300, 720


def y_extent(cfg):
    if cfg.y_extent:
        return cfg.y_extent
    m = json.loads((T.REPO / f"assets/specs/{cfg.v3_spec}.json").read_text(encoding="utf-8"))["measure"]
    return float(m["bboxMin"][1]), float(m["bboxMax"][1])


def base_hash(mod, ymin, ytip):
    bpy.ops.wm.read_factory_settings(use_empty=True)  # called before the table overrides are applied
    me, _, _, _ = T.build_mesh(mod.CONFIG, mod.build, ymin, ytip)
    return T.mesh_hash(me), len(me.polygons)


def render_cell(path, ymin, ytip, direction=(1.0, 0.0, 0.0), bg=(0.30, 0.32, 0.38), flat=False):
    """Orthographic Workbench render of the current scene's Handle seen from `direction` (default: broad face from +X)."""
    scene = bpy.context.scene
    world = bpy.data.worlds.new("variant | world")
    world.color = bg
    scene.world = world
    cam_data = bpy.data.cameras.new("variant | cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = (ytip - ymin) * 1.06
    cam_data.clip_start, cam_data.clip_end = 0.01, 20
    cam = bpy.data.objects.new("variant | cam", cam_data)
    scene.collection.objects.link(cam)
    centre = Vector((0.0, (ymin + ytip) / 2, 0.0))
    d = Vector(direction).normalized()
    cam.location = centre + d * 3.0
    zc = d  # camera +Z points back at the viewer
    xc = Vector((0.0, 1.0, 0.0)).cross(zc).normalized()
    yc = zc.cross(xc)
    cam.rotation_euler = Matrix((xc, yc, zc)).transposed().to_euler()
    scene.camera = cam
    r = scene.render
    r.engine = "BLENDER_WORKBENCH"
    r.resolution_x, r.resolution_y, r.resolution_percentage = CELL_W, CELL_H, 100
    r.image_settings.file_format, r.image_settings.color_mode = "PNG", "RGB"
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type = ("FLAT" if flat else "STUDIO"), "VERTEX"
    try:
        sh.studio_light = "paint.sl"
    except TypeError:
        pass
    sh.show_specular_highlight = False
    sh.show_cavity = False
    sh.show_shadows = False
    sh.show_object_outline = False
    scene.display.render_aa = "8"
    r.filepath = str(path)
    bpy.ops.render.render(write_still=True)


GLOW_NAMES = ("glow.", "gem.", "pgem.", "plate.gem")
DARK_BG = (0.04, 0.045, 0.06)


def render_glow_mask(path, ymin, ytip, stops):
    """Simulation of the planned Neon part: keep the vertex colours of faces whose three vertices are all glow.* or gem
    vertices, everything else black; flat shading, black background. Mutates the in-memory mesh only."""
    me = bpy.data.objects["Handle"].data
    glow = {i for i, n in stops.items() if n.startswith(GLOW_NAMES)}
    layer = me.color_attributes[0]
    for poly in me.polygons:
        if not all(me.loops[li].vertex_index in glow for li in poly.loop_indices):
            for li in poly.loop_indices:
                layer.data[li].color = (0.0, 0.0, 0.0, 1.0)
    render_cell(path, ymin, ytip, bg=(0.0, 0.0, 0.0), flat=True)


def blur(a, r):
    import numpy as np
    k = np.exp(-0.5 * (np.arange(-3 * r, 3 * r + 1) / r) ** 2)
    k /= k.sum()
    for ax in (0, 1):
        pad = [(0, 0)] * a.ndim
        pad[ax] = (3 * r, 3 * r)
        q = np.pad(a, pad)
        out = np.zeros_like(a)
        for i, w in enumerate(k):
            out += w * np.take(q, np.arange(a.shape[ax]) + i, axis=ax)
        a = out
    return a


def compose_neon(dark, mask, out):
    """Per variant: dark-background render + glow-mask render blurred at three radii, added (a bloom stand-in)."""
    import numpy as np
    rows = []
    for wear in V.WEARS:
        imgs = []
        for rar in V.RARITIES:
            ims = []
            for path in (dark[(rar, wear)], mask[(rar, wear)]):
                im = bpy.data.images.load(str(path))
                ims.append(np.array(im.pixels[:], dtype=np.float32).reshape(CELL_H, CELL_W, 4)[:, :, :3])
                bpy.data.images.remove(im)
            base, m = ims
            lit = base + m * 1.0 + 1.6 * blur(m, 4) + 1.2 * blur(m, 12) + 0.8 * blur(m, 30)
            imgs.append(np.concatenate([np.clip(lit, 0, 1), np.ones((CELL_H, CELL_W, 1), np.float32)], axis=2))
        rows.append(np.concatenate(imgs, axis=1))
    grid = np.concatenate(rows[::-1], axis=0)
    img = bpy.data.images.new("neon", grid.shape[1], grid.shape[0])
    img.pixels = grid.ravel().tolist()
    img.filepath_raw = str(out)
    img.file_format = "PNG"
    img.save()


VIEWS = {"dreiviertel": (1.0, 0.0, 0.8), "seite": (0.0, 0.0, 1.0), "hinten": (-1.0, 0.0, 0.0)}
VIEW_SET = (("Common", "good"), ("Rare", "used"), ("Legendary", "good"), ("Legendary", "broken"))


def compose_views(cells, out):
    """Rows: the four selected variants; columns: three-quarter, side, rear."""
    import numpy as np
    rows = []
    for key in VIEW_SET:
        imgs = []
        for vn in VIEWS:
            im = bpy.data.images.load(str(cells[(key, vn)]))
            imgs.append(np.array(im.pixels[:], dtype=np.float32).reshape(CELL_H, CELL_W, 4))
            bpy.data.images.remove(im)
        rows.append(np.concatenate(imgs, axis=1))
    grid = np.concatenate(rows[::-1], axis=0)
    img = bpy.data.images.new("ansichten", grid.shape[1], grid.shape[0])
    img.pixels = grid.ravel().tolist()
    img.filepath_raw = str(out)
    img.file_format = "PNG"
    img.save()


def compose_grid(cells, out):
    import numpy as np
    rows = []
    for wear in V.WEARS:
        imgs = []
        for rar in V.RARITIES:
            im = bpy.data.images.load(str(cells[(rar, wear)]))
            a = np.array(im.pixels[:], dtype=np.float32).reshape(CELL_H, CELL_W, 4)
            imgs.append(a)
            bpy.data.images.remove(im)
        rows.append(np.concatenate(imgs, axis=1))
    grid = np.concatenate(rows[::-1], axis=0)  # Blender images are bottom-up: first wear row on top
    img = bpy.data.images.new("varianten", grid.shape[1], grid.shape[0])
    img.pixels = grid.ravel().tolist()
    img.filepath_raw = str(out)
    img.file_format = "PNG"
    img.save()


def prepare_sword(asset_id):
    """Per-sword setup shared by main() and tools/gen/build_traced_modular.py. The base mesh hash is taken BEFORE the table
    overrides and must equal the base spec's meshSha256. Returns (module, profile, variant cfg, ymin, ytip, base hash, base
    triangles); the module's tables are overridden for the variants afterwards."""
    mod, prof = V.load_base(asset_id)
    cfg = mod.CONFIG
    ymin, ytip = y_extent(cfg)
    spec = json.loads((T.REPO / f"assets/specs/{cfg.asset_id}.json").read_text(encoding="utf-8"))
    bhash, btris = base_hash(mod, ymin, ytip)
    if bhash != spec["meshSha256"]:
        raise SystemExit(f"base mesh hash {bhash} != spec {spec['meshSha256']}: the base build changed, rebuild the spec first")
    cfg = dataclasses.replace(cfg, max_tris=V.MAX_TRIS)  # variants only; the base hash above used the base cap
    for k, v in prof["tables"].items():  # finer tables for the variants only; the base hash above used the originals
        setattr(mod, k, v)
    return mod, prof, cfg, ymin, ytip, bhash, btris


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_traced_variants.py --")
    ap.add_argument("--only", required=True)
    ap.add_argument("--variant")
    ap.add_argument("--grid", action="store_true")
    args = ap.parse_args(argv)
    mod, prof, cfg, ymin, ytip, bhash, btris = prepare_sword(args.only)
    combos = [(r, w) for r in V.RARITIES for w in V.WEARS]
    if args.variant:
        r, w = args.variant.split("-")
        combos = [(r, w)]
        if r not in V.RARITIES or w not in V.WEARS:
            raise SystemExit(f"--variant must be <{'|'.join(V.RARITIES)}>-<{'|'.join(V.WEARS)}>")
    outdir = T.REPO / "assets/export/variants" / cfg.asset_id
    prevdir = T.REPO / "assets/previews" / cfg.asset_id
    outdir.mkdir(parents=True, exist_ok=True)
    prevdir.mkdir(parents=True, exist_ok=True)
    entries, cells, views, failed, darks, masks = [], {}, {}, [], {}, {}
    for rarity, wear in combos:
        name = f"{rarity}-{wear}"
        blend = outdir / f"{name}.blend"
        blend.unlink(missing_ok=True)
        build = V.variant_build(mod, prof, cfg, ymin, ytip, rarity, wear)
        rep, colours, stops = T.build_blend(cfg, build, ymin, ytip, blend)
        if args.grid:
            cell = outdir / f"{name}.cell.png"
            render_cell(cell, ymin, ytip)
            cells[(rarity, wear)] = cell
            if (rarity, wear) in VIEW_SET:
                for vn, dr in VIEWS.items():
                    vc = outdir / f"{name}.{vn}.png"
                    render_cell(vc, ymin, ytip, dr)
                    views[((rarity, wear), vn)] = vc
            darks[(rarity, wear)] = outdir / f"{name}.dark.png"
            render_cell(darks[(rarity, wear)], ymin, ytip, bg=DARK_BG)
            masks[(rarity, wear)] = outdir / f"{name}.mask.png"
            render_glow_mask(masks[(rarity, wear)], ymin, ytip, stops)
        path, fbx = T.export_fbx(rep, blend, outdir, name)
        gate = T.colour_gate(path, colours, stops)
        dims, derrs = T.dimension_gates(cfg, rep, ymin, ytip)
        errs = fbx["errors"] + gate["errors"] + list(rep["qa"]["issues"]) + derrs
        entries.append({"rarity": rarity, "wear": wear, "meshSha256": rep["meshSha256"], "triangles": rep["triangles"],
                        "gate": {"ok": not errs, "errors": errs, "widthM": dims["widthM"], "gripHalfWidth": dims["gripHalfWidth"],
                                 "colourWorstSrgbDeviation": gate.get("worstSrgbDeviation"), "qaOk": rep["qa"]["ok"]},
                        "blade": build.ctx.metrics,
                        "glow": build.ctx.glow if rarity in V.GLOW_RARITIES or rarity in V.RUNE else None})
        print(f"{name:18} tris {rep['triangles']:5} width {dims['widthM']} sha {rep['meshSha256'][:8]} {'OK' if not errs else errs}")
        if errs:
            failed.append(name)
    if args.grid and len(cells) == 15:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        compose_grid(cells, prevdir / "varianten.png")
        compose_views(views, prevdir / "varianten-ansichten.png")
        compose_neon(darks, masks, prevdir / "varianten-neon.png")
        print("GRID", prevdir / "varianten.png")
    if not args.variant:
        manifest = {"asset": cfg.asset_id, "generator": "tools/gen/build_traced_variants.py",
                    "base": {"meshSha256": bhash, "triangles": btris}, "variantMaxTriangles": V.MAX_TRIS,
                    "glowGroup": "vertex-colour stops named glow.* (rune prisms, polished blade edges) plus the gem vertices; later a separate Neon part", "rarities": list(V.RARITIES), "wears": list(V.WEARS),
                    "variants": entries}
        mdir = T.REPO / "assets/variants"
        mdir.mkdir(exist_ok=True)
        (mdir / f"{cfg.asset_id}.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    if failed:
        raise SystemExit(f"GATES FAILED: {failed}")
    print("ALL OK")


if __name__ == "__main__":
    main()
