"""Renders of the Crown props (reads assets/source/env-crown-prop-*.blend, writes images only, never into the repo).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_props_preview.py -- \
      [--out DIR] [--only bed,well] [--views front,side,rear,threequarter] [--samples 48] [--sheet-crops DIR] [--no-compare]
      [--overview FILE.png]                    (also write an overview of the --only items under that name in the output folder)
  blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_props_preview.py -- \
      --crop-sheet PATH-TO-SHEET.webp --sheet-crops DIR [--only bed,well]   (crops the item drawings, 8x, from the PRIVATE design sheet)

Default output folder: <home>/Documents/EldoriaBackup/crown-props-review. The design sheet and its crops are private: they are never copied into
the repository. Per item the script writes <name>-front/-side/-rear/-threequarter.png, <name>-compare.png (sheet crop left | render right, camera
angle of the sheet drawing) and finally overview.png with all compare pairs (all items, or --overview). The crown materials are white and carry the colour in the vertex
attribute Col; the Attribute -> Gamma wiring of tools/gen/crown_kit_preview.py (patch_colour_materials) is reused unchanged.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from bpy_extras.object_utils import world_to_camera_view

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_preview as CK  # noqa: E402  (read-only: patch_colour_materials)
import crown_props_defs as DEF  # noqa: E402
import town_kit_preview as P  # noqa: E402

V = Vector
REVIEW = Path.home() / "Documents" / "EldoriaBackup" / "crown-props-review"
SHEET_WEBP = Path.home() / "Documents" / "EldoriaBackup" / "robelior-design" / "buildings-human.webp"
# crop boxes (x0, y0, x1, y1) of the drawings in the 1448 x 1086 px sheet
CROPS = {"market-stall": (20, 745, 115, 820), "bed": (1080, 740, 1190, 812), "fireplace": (640, 745, 730, 820), "table": (1190, 750, 1290, 810),
         "chair": (1280, 740, 1340, 810), "barrel": (490, 745, 555, 810), "well": (775, 850, 875, 945),
         "handcart": (876, 862, 988, 929), "street-lantern": (322, 854, 374, 928), "crate-stack": (355, 742, 427, 812), "goods-crate": (426, 757, 490, 810),
         "grain-sack": (550, 755, 608, 808),
         "shelf": (830, 745, 895, 815), "bookcase": (1000, 742, 1068, 815), "barrel-rack": (915, 742, 988, 815), "bench": (1338, 758, 1428, 802),
         "oven": (735, 745, 835, 832),
         "workbench": (1082, 858, 1190, 940), "tool-set": (1180, 858, 1250, 940), "bucket": (1248, 878, 1300, 945),
         "signpost": (490, 855, 550, 928), "shop-sign": (576, 862, 646, 928), "notice-board": (670, 855, 752, 927), "hay-bales": (1005, 872, 1080, 930),
         "market-table": (280, 768, 354, 812), "rope": (1300, 878, 1348, 920), "wall-lantern": (400, 856, 452, 915), "banner": (50, 872, 102, 932),
         "pennant": (112, 858, 192, 932), "bunting": (190, 868, 290, 930), "stall-cover": (125, 748, 208, 812), "stall-sides": (212, 748, 278, 812)}
# camera of the sheet drawing: azimuth (0 = looking along +Y from the front, negative = from the front left), elevation, lens
SHEET_VIEW = {"bed": (-38, 19, 85), "table": (-20, 17, 85), "chair": (25, 14, 85), "fireplace": (-22, 7, 85),
              "barrel": (-8, 13, 85), "market-stall": (-38, 8, 85), "well": (-24, 9, 85),
              "handcart": (-31, 26, 85), "street-lantern": (-36, 6, 85), "crate-stack": (-32, 15, 85), "goods-crate": (-32, 18, 85), "grain-sack": (0, 20, 85),
              "shelf": (-20, 10, 85), "bookcase": (-20, 10, 85), "barrel-rack": (-20, 12, 85), "bench": (-25, 20, 85), "oven": (-20, 12, 85), "workbench": (-20, 14, 85), "tool-set": (-10, 10, 85), "bucket": (-10, 15, 85),
              "signpost": (0, 6, 85), "shop-sign": (0, 4, 85), "notice-board": (-6, 8, 85), "hay-bales": (-35, 14, 85),
              "market-table": (-33, 20, 85), "rope": (0, 27, 85), "wall-lantern": (-49, 5, 85), "banner": (0, 3, 85),
              "pennant": (-15, 8, 85), "bunting": (0, 4, 85), "stall-cover": (-30, 12, 85), "stall-sides": (-20, 12, 85)}
STD_VIEWS = {"front": (0, 12, 50), "side": (90, 12, 50), "rear": (180, 12, 50), "threequarter": (-38, 24, 50)}


def crop_sheet(webp, outdir, names):
    import numpy as np
    im = bpy.data.images.load(str(webp))
    w, h = im.size
    a = np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4)[::-1]
    Path(outdir).mkdir(parents=True, exist_ok=True)
    for name in names:
        x0, y0, x1, y1 = CROPS[name]
        c = a[y0:y1, x0:x1][::-1].copy()
        hh, ww = c.shape[:2]
        t = bpy.data.images.new(name, ww, hh, alpha=False)
        t.pixels = c.flatten().tolist()
        t.scale(ww * 8, hh * 8)
        t.filepath_raw = str(Path(outdir) / f"{name}.png")
        t.file_format = "PNG"
        t.save()
        print("CROP", name)


def bbox(objs):
    pts = []
    for o in objs:
        if o.type == "MESH":
            pts += [o.matrix_world @ V(c) for c in o.bound_box]
    return (V((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            V((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))


# neutral light rig (same for the standard views and the compare render): Standard view transform, no look, exposure 0. KEY is calibrated so that
# an unoccluded face looking straight into the key light with tint 1 renders its palette value (sRGB); see docs/CROWN-PROPS.md.
KEY_ENERGY, FILL_ENERGY, AMBIENT = 1.7, 0.4, 0.35
KEY_ROT, FILL_ROT = (52, 0, -35), (65, 0, 145)


def neutral_rig(sc, background):
    """White uniform ambient + warm-free key and fill suns; the camera sees `background` (linear RGB) instead of the ambient."""
    w = bpy.data.worlds.new("neutral")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    lp = nt.nodes.new("ShaderNodeLightPath")
    amb = nt.nodes.new("ShaderNodeBackground")
    amb.inputs[0].default_value, amb.inputs[1].default_value = (1, 1, 1, 1), AMBIENT
    bgn = nt.nodes.new("ShaderNodeBackground")
    bgn.inputs[0].default_value, bgn.inputs[1].default_value = (*background, 1), 1.0
    mix = nt.nodes.new("ShaderNodeMixShader")
    out = nt.nodes.new("ShaderNodeOutputWorld")
    nt.links.new(lp.outputs["Is Camera Ray"], mix.inputs[0])
    nt.links.new(amb.outputs[0], mix.inputs[1])
    nt.links.new(bgn.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])
    for rot, e, ang in ((KEY_ROT, KEY_ENERGY, 4), (FILL_ROT, FILL_ENERGY, 25)):
        d = bpy.data.lights.new("sun", "SUN")
        d.energy, d.color, d.angle = e, (1, 1, 1), math.radians(ang)
        o = bpy.data.objects.new("sun", d)
        o.rotation_euler = [math.radians(r) for r in rot]
        sc.collection.objects.link(o)
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = 0.0
    sc.view_settings.gamma = 1.0
    sc.cycles.use_denoising = True


def frame_camera(sc, name, lo, hi, az, el, lens, res, fill=0.8, pts=None):
    """Camera looking at the bbox centre from azimuth/elevation, distance iterated until the box (or the given points) fills `fill` of the frame."""
    cd = bpy.data.cameras.new(name)
    cd.lens, cd.clip_end = lens, 4000
    cam = bpy.data.objects.new(name, cd)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res
    ctr = (lo + hi) / 2
    corners = pts or [V((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]
    a, e = math.radians(az), math.radians(el)
    dirv = V((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    dist = (hi - lo).length * 2.0
    for _ in range(8):
        cam.location = ctr + dirv * dist
        cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
        bpy.context.view_layer.update()
        pr = [world_to_camera_view(sc, cam, c) for c in corners]
        ext = max(max(p.x for p in pr) - min(p.x for p in pr), max(p.y for p in pr) - min(p.y for p in pr))
        cx = (max(p.x for p in pr) + min(p.x for p in pr)) / 2
        cy = (max(p.y for p in pr) + min(p.y for p in pr)) / 2
        dist *= ext / fill
    # centre the box in the frame with the lens shift (shift is relative to the larger image side)
    cd.shift_x = (cx - 0.5) * res[0] / max(res)
    cd.shift_y = (cy - 0.5) * res[1] / max(res)
    return cam


def render(sc, path, samples):
    sc.cycles.samples = samples
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    print("RENDERED", path)


def side_by_side(paths, out, gap=10):
    import numpy as np
    ims = [bpy.data.images.load(str(p)) for p in paths]
    h = min(i.size[1] for i in ims)
    arrs = []
    for im in ims:
        w0, h0 = im.size
        if h0 != h:
            im.scale(int(w0 * h / h0), h)
        w0, h0 = im.size
        arrs.append(np.array(im.pixels[:], dtype=np.float32).reshape(h0, w0, 4))
        arrs.append(np.ones((h, gap, 4), dtype=np.float32))
    img = np.concatenate(arrs[:-1], axis=1)
    save_array(img, out)


def save_array(img, out):
    o = bpy.data.images.new(Path(out).stem, img.shape[1], img.shape[0], alpha=False)
    o.pixels = img.flatten().tolist()
    o.filepath_raw = str(out)
    o.file_format = "PNG"
    o.save()
    print("SAVED", out)


def overview(paths, out, row_h=380, cols=2, gap=12):
    import numpy as np
    cols = max(1, min(cols, len(paths)))
    rows = []
    ims = []
    for p in paths:
        im = bpy.data.images.load(str(p))
        w0, h0 = im.size
        im.scale(int(w0 * row_h / h0), row_h)
        ims.append(np.array(im.pixels[:], dtype=np.float32).reshape(im.size[1], im.size[0], 4))
    ncol_w = [max(a.shape[1] for a in ims[c::cols]) for c in range(cols)]
    for r in range(0, len(ims), cols):
        cells = []
        for c in range(cols):
            if r + c < len(ims):
                a = ims[r + c]
                pad = np.zeros((row_h, ncol_w[c] - a.shape[1], 4), dtype=np.float32)
                pad[..., 3] = 1
                cells.append(np.concatenate([a, pad], axis=1))
            else:
                z = np.zeros((row_h, ncol_w[c], 4), dtype=np.float32)
                z[..., 3] = 1
                cells.append(z)
            cells.append(np.zeros((row_h, gap, 4), dtype=np.float32) + np.array([0, 0, 0, 1], dtype=np.float32))
        rows.append(np.concatenate(cells[:-1], axis=1))
        rows.append(np.zeros((gap, rows[-1].shape[1], 4), dtype=np.float32) + np.array([0, 0, 0, 1], dtype=np.float32))
    save_array(np.concatenate(rows[:-1], axis=0), out)


def world_pts(objs):
    return [o.matrix_world @ v.co for o in objs if o.type == "MESH" for v in o.data.vertices]


STALL = "env-crown-prop-market-stall"


def stall_fit(name, asset, out, samples):
    """stall-cover / stall-sides: numeric fit against the market stall (loaded read-only, never saved) and one render of the stall with the part on it (stall awning hidden for the cover)."""
    sc = P.setup()
    cols = P.load([asset])
    CK.patch_colour_materials(cols)
    scols = P.load([STALL])
    CK.patch_colour_materials(scols)
    objs = [o for o in scols[STALL].objects if o.type == "MESH"]
    awn = [o for o in objs if "awning" in o.name.lower()]
    rest = [o for o in objs if o not in awn]
    pts = world_pts(cols[asset].objects)
    sp = world_pts(rest)
    for sx in (-1, 1):
        for sy in (-1, 1):
            foot = [v for v in sp if abs(v.x - sx * 4.2) < 0.46 and abs(v.y - sy * 2.3) < 0.46]
            top = max(v.z for v in foot)
            if name == "stall-cover":
                row = lambda y: min(v.z for v in pts if abs(v.x - sx * 4.0) < 0.01 and abs(v.y - y) < 0.01)      # underside of the cloth on the grid line x = +-4.0
                ya, yb, yf = (-2.9, -1.6, -2.75) if sy < 0 else (2.0, 2.9, 2.75)
                za, zb = row(ya), row(yb)
                zu = za + (zb - za) * (yf - ya) / (yb - ya)                                                      # cloth is linear in y between grid lines: underside at the post face
                print("FIT %s post (%+d,%+d): post top z %.3f, cloth underside z at its outer face (y %.2f) %.3f, gap %.3f" % (name, sx, sy, top, yf, zu, zu - top))
    if name == "stall-cover":
        a = world_pts(awn)
        print("FIT stall-cover: cover bbox x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f; stall awning x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f" % (
            min(v.x for v in pts), max(v.x for v in pts), min(v.y for v in pts), max(v.y for v in pts), min(v.z for v in pts), max(v.z for v in pts),
            min(v.x for v in a), max(v.x for v in a), min(v.y for v in a), max(v.y for v in a), min(v.z for v in a), max(v.z for v in a)))
        raf = [v.z for v in sp if v.z > 5.0]
        print("FIT stall-cover: highest stall part (rafters) z %.3f, lowest cover z at the posts %.3f" % (max(raf), min(v.z for v in pts if abs(v.y) < 2.4)))
    else:
        px = max(v.x for v in sp if v.x > 0 and v.z > 3 and abs(v.y) < 2.8 and abs(v.x - 4.2) < 0.5)
        
        cloth = world_pts([o for o in cols[asset].objects if "cloth" in o.name.lower()])
        counter = max(v.z for v in sp if abs(v.x) < 4.8 and abs(v.y) < 2.8 and v.z < 3)
        print("FIT stall-sides: post outer face x %.3f, cloth innermost |x| %.3f (gap %.3f); cloth y %.2f..%.2f (posts +-2.75); cloth lowest z %.3f, stall counter top %.3f" % (
            px, min(abs(v.x) for v in cloth), min(abs(v.x) for v in cloth) - px, min(v.y for v in cloth), max(v.y for v in cloth), min(v.z for v in cloth), counter))
    for o in awn if name == "stall-cover" else []:
        o.hide_render = True
        o.hide_viewport = True
    sinst = P.instance(scols, STALL, Matrix.Identity(4))
    P.instance(cols, asset, Matrix.Identity(4))
    P.plane(160, -0.02, CK.cobble_material())
    neutral_rig(sc, (0.16, 0.22, 0.34))
    allp = sp + pts
    lo, hi = V((min(v.x for v in allp), min(v.y for v in allp), 0)), V((max(v.x for v in allp), max(v.y for v in allp), max(v.z for v in allp)))
    for v, (az, el, lens) in (("withstall-threequarter", (-38, 24, 50)), ("withstall-front", (0, 12, 50))):
        for o in [o for o in sc.objects if o.type == "CAMERA"]:
            bpy.data.objects.remove(o, do_unlink=True)
        frame_camera(sc, v, lo, hi, az, el, lens, (1000, 750))
        render(sc, out / f"{name}-{v}.png", samples)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(name, default):
        return argv[argv.index(name) + 1] if name in argv else default
    crops = Path(opt("--sheet-crops", str(REVIEW / "sheet-crops")))
    if "--crop-sheet" in argv:
        crop_sheet(opt("--crop-sheet", str(SHEET_WEBP)), crops, opt("--only", ",".join(CROPS)).split(","))
        return
    out = Path(opt("--out", str(REVIEW)))
    out.mkdir(parents=True, exist_ok=True)
    names = opt("--only", ",".join(DEF.ITEMS)).split(",")
    views = opt("--views", ",".join(STD_VIEWS)).split(",")
    samples = int(opt("--samples", "48"))
    compare_paths = []
    for name in names:
        asset = DEF.asset_id(name)
        sc = P.setup()
        cols = P.load([asset])
        CK.patch_colour_materials(cols)
        for m in bpy.data.materials:                                    # the shared glow strength clips the lantern glass to lemon yellow: show its own colour
            if "glow lantern" in m.name and m.use_nodes:
                for nd in m.node_tree.nodes:
                    if "Emission Strength" in nd.inputs:
                        nd.inputs["Emission Strength"].default_value = 1.0
                        nd.inputs["Base Color"].default_value = (0, 0, 0, 1)
                    elif nd.type == "EMISSION":
                        nd.inputs["Strength"].default_value = 1.0
        inst = P.instance(cols, asset, Matrix.Identity(4))
        lo, hi = bbox(cols[asset].objects)
        # standard views on a cobbled ground with the blue sky of the house previews
        if views != [""] and views:
            P.plane(160, min(-0.02, lo.z - 0.02), CK.cobble_material())      # hanging props (bunting) reach below z = 0
            neutral_rig(sc, (0.16, 0.22, 0.34))
            for v in views:
                az, el, lens = STD_VIEWS[v]
                bpy.data.objects.remove(next(o for o in sc.objects if o.type == "CAMERA"), do_unlink=True) if any(o.type == "CAMERA" for o in sc.objects) else None
                frame_camera(sc, v, lo, hi, az, el, lens, (1000, 750))
                render(sc, out / f"{name}-{v}.png", samples)
        if "--no-compare" in argv:
            continue
        crop = crops / f"{name}.png"
        if not crop.exists():
            print("NO SHEET CROP", crop)
            continue
        # compare: same view as the sheet drawing, dark navy background like the sheet
        for o in [o for o in sc.objects if o.type in ("LIGHT",) or o.name.startswith("Plane")]:
            bpy.data.objects.remove(o, do_unlink=True)
        neutral_rig(sc, (0.012, 0.02, 0.045))
        cim = bpy.data.images.load(str(crop))
        ar = cim.size[0] / cim.size[1]
        res = (int(round(720 * ar)), 720)
        az, el, lens = SHEET_VIEW[name]
        for o in [o for o in sc.objects if o.type == "CAMERA"]:
            bpy.data.objects.remove(o, do_unlink=True)
        frame_camera(sc, "cmp", lo, hi, az, el, lens, res, fill=0.88, pts=[o.matrix_world @ v.co for o in cols[asset].objects if o.type == "MESH" for v in o.data.vertices])
        right = out / f"{name}-render-sheet-angle.png"
        render(sc, right, max(samples, 64))
        cmp_ = out / f"{name}-compare.png"
        side_by_side([crop, right], cmp_)
        compare_paths.append(cmp_)
        if name in ("stall-cover", "stall-sides") and "--with-stall" in argv:
            stall_fit(name, asset, out, samples)
    if compare_paths and ("--overview" in argv or len(names) == len(DEF.ITEMS)):
        overview(compare_paths, out / opt("--overview", "overview.png"))


if __name__ == "__main__":
    main()
