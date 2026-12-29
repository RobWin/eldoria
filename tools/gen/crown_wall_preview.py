"""Composed renders of the Crown castle wall kit: the example compositions of crown_wall_layout.py (reads assets/source/env-crownwall-*.blend, writes only images).

  blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_wall_preview.py -- \
      [--views front,threequarter,rear,ring,inside,parts,round,round-front,round-inside,round-corner,round-room,round-deck,round-top,round-parts,
       castle,castle-front,court,court-side,raised,raised-front,raised-side,raised-rear,raised-stair,raised-eye,raised-top,raised-roof,keep,keep-side,keep-rear,keep-hall,keep-stair,keep-top,keep-parts] [--out DIR] [--samples 32] [--res 1284x764]
  blender ... --python tools/gen/crown_wall_preview.py -- --modules [--samples 24]
      (coloured front, side, back and three-quarter of every module into assets/previews/<id>/; run it after `tools/assets.mjs prepare`, whose renders are white)
  blender ... --python tools/gen/crown_wall_preview.py -- --compare SHEET x0,y0,x1,y1 RENDER OUT      (crop of the private sheet left, render right)
"""
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_preview as KP  # noqa: E402
import crown_wall_layout as LY  # noqa: E402
import town_kit_preview as P  # noqa: E402

FIRST = "tower-mid (first)"
RING = (64, 40)                       # centre of the round ring
VIEWS = {   # composition, azimuth, elevation, distance, target, lens
    "front": ("gate_line", 0, 4, 142, (48, 8, 31), 36), "threequarter": ("gate_line", -36, 14, 158, (48, 8, 27), 36), "rear": ("gate_line", 180, 10, 150, (48, 8, 29), 36),
    "ring": ("ring", -32, 38, 190, (40, 40, 10), 36), "inside": ("ring", 158, 26, 150, (40, 40, 12), 36), "gate": ("gate_line", 14, 2, 52, (48, 2, 12), 34),
    "walk": ("gate_line", -78, 14, 46, (12, 8, 20), 30), "parts": ("parts", -30, 16, 215, (0, 0, 10), 50),
    "round": ("round_ring", -30, 24, 205, (*RING, 14), 36), "round-front": ("round_ring", 0, 5, 175, (64, 8, 27), 34), "round-inside": ("round_ring", 160, 22, 175, (*RING, 18), 36),
    "round-corner": ("round_ring", -38, 14, 92, (12, 6, 27), 34), "round-gate": ("round_ring", -20, 6, 88, (54, 6, 26), 34),
    "round-room": ("round_ring", 172, 10, 11.0, (39.0, 4.5, 5.5), 15), "round-deck": ("round_ring", -86, 6, 17, (36, 9.5, 21), 20), "round-top": ("round_ring", -145, 48, 46, (8, 72, 33), 34),
    "castle": ("castle", -28, 26, 235, (64, 60, 22), 36), "castle-front": ("castle", 0, 9, 215, (64, 40, 32), 36), "castle-rear": ("castle", 155, 24, 235, (64, 64, 22), 36),
    "castle-court": ("castle", -10, 1.5, 58, (64, 64, 21), 26),
    "keep": ("keep", -34, 12, 150, (0, 0, 33), 36), "keep-front": ("keep", 0, 5, 150, (0, 0, 33), 36), "keep-side": ("keep", 90, 6, 150, (0, 0, 33), 36), "keep-rear": ("keep", 180, 6, 150, (0, 0, 33), 36),
    "keep-door": ("keep", -20, 4, 52, (0, -14, 8.5), 34), "keep-hall": ("keep", -12, 6, 22, (1.5, 3, 6.5), 18), "keep-stair": ("keep", -68, 10, 20, (7, 1, 22), 18), "keep-top": ("keep", -40, 42, 62, (0, 0, 49), 34),
    "raised": ("raised", -34, 12, 175, (0, -4, 37), 36), "raised-front": ("raised", 0, 4, 175, (0, 0, 38), 36), "raised-side": ("raised", 90, 5, 175, (0, -6, 38), 36), "raised-rear": ("raised", 180, 6, 175, (0, 0, 38), 36),
    "raised-stair": ("raised", -26, 11, 62, (0, -20, 10), 34), "raised-eye": ("raised", 0, 3, 50, (0, -14, 13), 28), "raised-top": ("raised", -28, 30, 78, (0, -8, 62), 34), "raised-roof": ("raised", 150, 40, 62, (0, -4, 58), 34),
    "court": ("castle", 0, 1, 40, (64, 62, 17), 16), "court-side": ("castle", -38, 3, 44, (64, 58, 24), 18),
    "keep-parts": ("keep_parts", -30, 14, 205, (0, 0, 6), 50),
    "round-parts": ("round_parts", -30, 14, 170, (0, 0, 9), 50),
}


def compare(sheet, box, render, out):
    import numpy as np
    arrs = []
    for path, bx in ((sheet, [int(v) for v in box.split(",")]), (render, None)):
        im = bpy.data.images.load(path)
        w, h = im.size
        a = np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4)[::-1]
        if bx:
            a = a[bx[1]:bx[3], bx[0]:bx[2]]
        h, w = a.shape[:2]
        hh, ww = 640, int(w * 640 / h)
        arrs += [a[(np.arange(hh) * h / hh).astype(int)][:, (np.arange(ww) * w / ww).astype(int)], np.ones((hh, 12, 4), dtype=np.float32)]
    img = np.concatenate(arrs[:-1], axis=1)[::-1]
    o = bpy.data.images.new("cmp", img.shape[1], img.shape[0], alpha=False)
    o.pixels = img.ravel()
    o.filepath_raw, o.file_format = out, "PNG"
    o.save()
    print("COMPARE", out)


def variant(cols, p, first=True):
    """Collection of a round segment as placed: only the plugs and the door that its side flags ask for (rules: tools/studio/crown_wall_data.luau)."""
    aid = LY.PREFIX + p.mod
    if p.mod not in ("round-base", "round-mid"):
        return aid
    drop = []
    for a in LY.ROUND_OPEN:
        open_ = p.use(a) == ("door" if p.mod == "round-base" else "wall") and (first or p.mod == "round-base")
        drop += [f" plug-{a}", f" plug-panes-{a}"] if open_ else [f" door-{a}"]          # object names end in "MOD <part>"
    key = aid + " " + ",".join(drop)
    if key not in cols:
        c = bpy.data.collections.new(key)
        for o in cols[aid].objects:
            if not o.name.endswith(tuple(drop)):
                c.objects.link(o)
        cols[key] = c
    return key


def clear_glass(cols):
    """The look the placing tool gives the panes (Glass, 170/205/225, transparency 0.6), imitated for the renders."""
    m = bpy.data.materials.new("Preview | clear pane")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out, mix, tr, gl = (nt.nodes.new(t) for t in ("ShaderNodeOutputMaterial", "ShaderNodeMixShader", "ShaderNodeBsdfTransparent", "ShaderNodeBsdfGlossy"))
    gl.inputs["Color"].default_value = (0.4, 0.61, 0.75, 1)
    gl.inputs["Roughness"].default_value = 0.15
    tr.inputs["Color"].default_value = (0.8, 0.9, 0.95, 1)
    mix.inputs[0].default_value = 0.25
    nt.links.new(tr.outputs[0], mix.inputs[1])
    nt.links.new(gl.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    for n in LY.GLASS_PARTS:
        for o in cols[LY.PREFIX + n].objects:
            if "panes" in o.name:
                o.data.materials[0] = m


def module_views(sc, cols, mods, samples):
    P.plane(3000, -3.2, P.flat("grass", (0.2, 0.36, 0.08, 1), 1.0))        # below the corbels and hanging banners
    KP.sky_world(sc)
    for name in mods:
        i = LY.PREFIX + name
        key = variant(cols, LY.P(name, (0, 0), 0, 0, {90: "door"}))      # round-base with its door at the back, the other sides walled up
        lo, hi = P.bbox_of(cols, key)
        o = P.instance(cols, key, P.Tr(0, 0, max(0.0, -lo.z - 3.2)))
        c, r = (lo + hi) / 2 + o.matrix_world.translation, (hi - lo).length / 2
        for v, az, el in (("front", 0, 6), ("side", 90, 6), ("back", 180, 6), ("three-quarter", -36, 22)):
            a, b, lens = KP.view_cam(az, el, r * 3.4, c, 50)
            P.shoot(sc, v, a, b, lens, (768, 768), P.REPO / "assets/previews" / i / f"{v}.png", samples)
        bpy.data.objects.remove(o)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    if "--compare" in argv:
        i = argv.index("--compare")
        compare(*argv[i + 1:i + 5])
        return

    def opt(name, default):
        return argv[argv.index(name) + 1] if name in argv else default
    out = Path(opt("--out", str(P.REPO / "assets/previews/crownwall-assembly")))
    out.mkdir(parents=True, exist_ok=True)
    res = tuple(int(v) for v in opt("--res", "1284x764").split("x"))
    sc = P.setup()
    mods = LY.modules()
    cols = P.load([LY.PREFIX + n for n in mods] + [LY.DOOR_ASSET])
    KP.patch_colour_materials(cols)
    clear_glass(cols)
    if "--modules" in argv:
        only = opt("--only", "")
        module_views(sc, cols, [n for n in mods if not only or n in only.split(",")], int(opt("--samples", "24")))
        return
    first = bpy.data.collections.new(FIRST)                            # the first mid without its doorway plugs
    for o in cols[LY.PREFIX + "tower-mid"].objects:
        if "doorway-plug" not in o.name:
            first.objects.link(o)
    cols[FIRST] = first
    P.plane(170, -0.02, KP.cobble_material(), (48, 20))
    P.plane(3000, -0.05, P.flat("grass", (0.2, 0.36, 0.08, 1), 1.0))
    KP.sky_world(sc)
    d = LY.DOOR
    placed = {}
    for name in LY.EXAMPLES:
        objs = []
        for p in LY.EXAMPLES[name][0]():
            m = P.Tr(*LY.pivot(p, mods)) @ P.Rz(p.yaw)
            objs.append(P.instance(cols, FIRST if p.mod == "tower-mid" and p.level == 1 else variant(cols, p, p.level == 1), m))
            if p.mod == "tower-base":
                objs.append(P.instance(cols, LY.DOOR_ASSET, m @ P.Tr(d["hinge_x"], d["mount_y"], LY.FLOOR) @ P.Rz(-d["angle"] if name == "ring" else 0)))
        placed[name] = objs
    for z in (12.5, 28.0):                                             # fill light inside the first straight round tower: a closed stone room is black in Cycles
        li = bpy.data.lights.new("room", "POINT")
        li.energy, li.shadow_soft_size = 2500.0, 1.0
        lo = bpy.data.objects.new("room", li)
        lo.location = (40.0, 9.5, z)
        sc.collection.objects.link(lo)
        placed["round_ring"].append(lo)
    leaves = {}
    for lf in LY.KDOOR_LEAVES:                                         # the portal stands open in the composed views (the module views show it closed)
        leaves[lf["name"]] = lf
    shut = cols[LY.PREFIX + "keep-base"]
    wide = bpy.data.collections.new("keep-base (open)")
    for o in shut.objects:
        lf = next((v for k, v in leaves.items() if o.name.endswith(k)), None)
        if lf:
            o = o.copy()
            o.rotation_mode = "XYZ"
            o.rotation_euler.z += math.radians(lf["sign"] * LY.KDOOR["angle"])
        wide.objects.link(o)
    placed["keep"] = [P.instance(cols, LY.PREFIX + p.mod, P.Tr(*(Vector(LY.pivot(p, mods)) - Vector((16, 16, 0)))) @ P.Rz(p.yaw)) for p in LY.keep((0, 0), 0, 2)]
    placed["raised"] = [P.instance(cols, LY.PREFIX + p.mod, P.Tr(*(Vector(LY.pivot(p, mods)) - Vector((16, 16, 0)))) @ P.Rz(p.yaw)) for p in LY.keep((0, 0), 0, 2, True, True)]
    for o in placed["keep"] + placed["raised"] + placed["castle"]:
        if o.instance_collection == shut:
            o.instance_collection = wide
    for z in (13.5, 29.5, 45.5):                                       # fill light in the closed storeys (render only)
        li = bpy.data.lights.new("hall", "POINT")
        li.energy, li.shadow_soft_size = 9000.0, 2.0
        lo = bpy.data.objects.new("hall", li)
        lo.location = (-3.0, -3.0, z)
        sc.collection.objects.link(lo)
        placed["keep"].append(lo)
        lo = bpy.data.objects.new("hall", li)
        lo.location = (-3.0, -3.0, z + LY.KLIFT)
        sc.collection.objects.link(lo)
        placed["raised"].append(lo)
    placed["keep_parts"] = [P.instance(cols, LY.PREFIX + n, P.Tr(x, 0, z)) for n, x, z in (("keep-base", -68, 0.0), ("keep-mid", -24, 1.8), ("keep-crown", 21, 3.2), ("keep-turret", 58, 4.8))]
    placed["parts"] = [P.instance(cols, LY.PREFIX + n, P.Tr(x, y, 1.2 if n in LY.TOWER else 0.0)) for n, x, y in (
        ("tower-base", -66, 0), ("tower-mid", -42, 0), ("tower-crown", -17, 0), ("tower-roof", 8, 0), ("wall", 30, 0), ("corner", 52, 0), ("gate", -30, -46), ("stair", 12, -46))]
    rp = [LY.P("round-base", (0, 0), 0, 0, {180: "door"}), LY.P("round-mid", (0, 0), 0, 1, {180: "wall"}), LY.P("round-crown", (0, 0)), LY.P("round-roof", (0, 0))]
    placed["round_parts"] = [P.instance(cols, variant(cols, p), P.Tr(x, 0, z)) for p, x, z in zip(rp, (-51, -14, 17, 49), (0.0, 1.2, 3.2, 11.0))]
    rng = random.Random(4)
    trees = [KP.tree(x, y, h, rng) for x, y, h in ((-30, 70, 48), (0, 86, 56), (32, 92, 50), (66, 90, 58), (100, 84, 50), (130, 66, 46), (-62, 50, 50), (160, 44, 52))]
    fig = [(44, -14, 0), (24, 8, LY.WALK)]
    fig2 = [(41, 11, LY.FLOOR), (33, 10, LY.WALK), (54, -12, 0), (24, 8, LY.WALK)]
    before = set(sc.collection.objects)
    for f in fig:
        P.figure(f, 10, 1.0)
    figs = set(sc.collection.objects) - before
    for f in fig2:
        P.figure(f, 5.5, 1.0)
    figs2 = set(sc.collection.objects) - before - figs
    for f in [(-1.5, 5.0, LY.FLOOR), (12.0, 9.0, 16.0), (7.0, -22.0, 0.0), (-6.0, 4.0, 48.0)]:
        P.figure(f, 5.5, 1.0)
    figs3 = set(sc.collection.objects) - before - figs - figs2
    for f in [(3.0, -36.0, 0.0), (-4.5, -27.0, LY.kstair_z(-3.0)), (2.0, -20.5, LY.KLIFT), (-7.0, 6.0, 48.0 + LY.KLIFT)]:
        P.figure(f, 5.5, 1.0)
    figs4 = set(sc.collection.objects) - before - figs - figs2 - figs3
    for v in opt("--views", "front,threequarter,rear,ring,inside").split(","):
        comp, az, el, dist, target, lens = VIEWS[v]
        for n, objs in placed.items():
            for o in objs:
                o.hide_render = n != comp
        for o in figs:
            o.hide_render = comp != "gate_line"
        for o in figs2:
            o.hide_render = comp not in ("round_ring", "castle")
        for o in figs3:
            o.hide_render = comp != "keep"
        for o in figs4:
            o.hide_render = comp != "raised"
        a, b, lens = KP.view_cam(az, el, dist, target, lens)
        front = comp == "gate_line" and a.y < 0                        # trees stand only behind the wall line and only in views from the front: never around a camera
        for t in trees:
            for o in t:
                o.hide_render = not front or (Vector(o.location) - a).length < 60
        P.shoot(sc, v, a, b, lens, res, out / f"castle-{v}.png", int(opt("--samples", "32")))


if __name__ == "__main__":
    main()
