"""Shared preview helpers of the orc druid pair (character + staff). Blender-only, no side effects on import.

Vertex-colour preview materials (the amber slot also glows) and Cycles studio renders built on the orc variant kit's
render_ortho (neutral grey backdrop, key sun + fill + rim lights).
"""
from __future__ import annotations

import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "characters"))
sys.dont_write_bytecode = True
import variant_common as vc  # noqa: E402


def preview_mesh(handle, attr, name="PV | staff"):
    """Object with a copy of the Handle mesh whose slots read the baked vertex colours (amber glows)."""
    me = handle.data.copy()
    for i, m in enumerate(list(me.materials)):
        pm = bpy.data.materials.new(f"PV | {m.name}")
        pm.use_nodes = True
        nt = pm.node_tree
        bsdf = nt.nodes["Principled BSDF"]
        att = nt.nodes.new("ShaderNodeAttribute")
        att.attribute_name = attr
        nt.links.new(att.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.72
        if "amber" in m.name:
            bsdf.inputs["Roughness"].default_value = 0.2
            nt.links.new(att.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = 3.5
        me.materials[i] = pm
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def bounds_of(handle):
    cs = [v.co for v in handle.data.vertices]
    lo = Vector([min(c[i] for c in cs) for i in range(3)])
    hi = Vector([max(c[i] for c in cs) for i in range(3)])
    return lo, hi


def tall_render(path, lo, hi, d, res, samples, threads, margin):
    """vc.render_ortho scales a tall frame by the wider of (box width, height x aspect), but Blender scales a tall image
    by its HEIGHT, so a tall box is cropped. Pad the box sideways until the projected width equals the height."""
    dd = Vector(d).normalized()
    right = (-dd).cross(Vector((0, 0, 1))).normalized()
    size = hi - lo
    h = size.z
    w0 = abs(right.x) * size.x + abs(right.y) * size.y
    pad = max(0.0, (h - w0) / (2 * (abs(right.x) + abs(right.y))))
    pv = Vector((pad, pad, 0.0))
    return vc.render_ortho(path, lo - pv, hi + pv, d, resolution=res, samples=samples, threads=threads, margin=margin)


def render_staff_views(handle, outdir, pts, attr, threads=4, quick=False):
    """Staff alone: front, side, rear, three-quarter plus head and skull close-ups. Returns repo-relative paths.
    quick=True renders a small, low-sample set (scratch iteration only)."""
    outdir = Path(outdir)
    outdir.mkdir(parents=True, exist_ok=True)
    obj = preview_mesh(handle, attr)
    vc.set_render_visible([obj])
    lo, hi = bounds_of(handle)
    written = []
    k = 0.4 if quick else 1.0
    spp = 12 if quick else 40
    views = [("front", (0, -1, 0.04)), ("side", (1, 0, 0.04)), ("rear", (0, 1, 0.04)),
             ("three-quarter", (0.8, -1, 0.3))]
    if quick:
        views = [views[0], views[3]]
    for name, d in views:
        tall_render(outdir / f"{name}.png", lo, hi, d, (int(700 * k), int(1200 * k)), spp, threads, 1.04)
        written.append(name)
    so = pts["SpellOrigin"]
    hlo, hhi = Vector((-0.13, -0.13, so.z - 0.30)), Vector((0.13, 0.13, so.z + 0.12))
    for name, d in (("detail-head", (0.8, -1, 0.25)), ("detail-head-front", (0, -1, 0.05)), ("detail-head-rear", (-0.5, 1, 0.25))):
        if quick and name == "detail-head-rear":
            continue
        kk = 0.7 if quick else 1.0
        vc.render_ortho(outdir / f"{name}.png", hlo, hhi, d, resolution=(int(1000 * kk), int(1000 * kk)), samples=spp * 6 // 5,
                        threads=threads, margin=1.04)
        written.append(name)
    sk = pts["skull"]
    kk = 0.6 if quick else 1.0
    vc.render_ortho(outdir / "detail-skull.png", Vector((-0.10, -0.10, sk.z - 0.12)), Vector((0.10, 0.10, sk.z + 0.12)),
                    (0.35, -1, 0.15), resolution=(int(1000 * kk), int(1000 * kk)), samples=spp * 6 // 5, threads=threads,
                    margin=1.04)
    written.append("detail-skull")
    return [f"assets/previews/{outdir.name}/{n}.png" for n in written]
