"""Weapon item icons from the textured FBXs and their four PBR maps (see run_weapons.py).

The inputs are git-ignored exports of the modelling branches; nothing here modifies them. For the
icon the mesh is deliberately distorted so it reads at 48 px: wider and thicker, long shafts
shortened and thickened. It is rendered through the shared item rig on a diagonal.
"""
import hashlib
import json
import math
import os
import re

import bpy
import numpy as np
from mathutils import Matrix

import icon_studio as s

MAPS = ("color", "normal", "roughness", "metalness")
SPIN = 90.0  # degrees about world Z: turns the flat side of the blade to the camera
TILT = 40.0  # degrees about world Y: the diagonal (icon_studio's `roll`)
VIEW = {"yaw": 14, "elevation": 8, "roll": TILT}
ROOTS = {"export": "weapon-export", "dagger": "model-dagger-8f252a", "hammer": "model-hammer-a63811",
         "spear": "model-spear-68757f"}
# bladed: wanted half width of the blade and widest half width (both per length), factor limit
BLADES = {"sword": (0.052, 0.14, 2.8), "dagger": (0.085, 0.17, 2.6)}
# hafted: length kept of the shaft, shaft girth, head size, head width cap (per length), head flare
HAFTED = {"axe": (0.72, 1.8, 1.4, 0.3, 1.1), "hammer": (0.72, 1.5, 1.35, 0.3, 1.1),
          "spear": (0.4, 1.3, 1.75, 0.14, 2.2)}
BINS = 80


def weapons():
    """[(assetKey, weaponType)] in WeaponDefs order."""
    with open(os.path.join(s.REPO, "src", "shared", "Eldoria", "WeaponDefs.luau"), encoding="utf-8") as f:
        text = f.read()
    return re.findall(r'\bassetKey = "([a-z0-9-]+)",.*?\bweaponType = "([a-z]+)"', text, re.S)


def inputs(roots, key):
    """(source name, root, fbx, {map: path}) of the first root that has all five files, else None."""
    for name, root in roots.items():
        fbx = os.path.join(root, "assets", "export", "handoff", key, f"{key}-textured.fbx")
        maps = {m: os.path.join(root, "assets", "export", "textures", key, f"{key}_{m}.png") for m in MAPS}
        if all(os.path.isfile(p) for p in (fbx, *maps.values())):
            return name, root, fbx, maps
    return None


def _read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return None


def git_head(root):
    """(branch, commit) read from the git files of a checkout; parts that cannot be read are None."""
    git = os.path.join(root, ".git")
    pointer = _read(git) if os.path.isfile(git) else None
    if pointer and pointer.startswith("gitdir:"):
        git = os.path.join(root, pointer[7:].strip())
    head = _read(os.path.join(git, "HEAD"))
    if not head:
        return None, None
    if not head.startswith("ref:"):
        return None, head
    ref = head[4:].strip()
    common = os.path.join(git, _read(os.path.join(git, "commondir")) or ".")
    commit = _read(os.path.join(common, ref))
    if not commit:
        found = re.search(rf"^([0-9a-f]{{40}}) {re.escape(ref)}$", _read(os.path.join(common, "packed-refs")) or "",
                          re.M)
        commit = found.group(1) if found else None
    return ref.removeprefix("refs/heads/"), commit


def _sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def provenance(root, fbx, maps):
    branch, commit = git_head(root)
    out = {"sourceBranch": branch, "sourceCommit": commit, "fbxSha256": _sha256(fbx),
           "mapSha256": {m: _sha256(p) for m, p in maps.items()}, "spin": SPIN, "tilt": TILT,
           "blenderVersion": bpy.app.version_string}
    return {k: v for k, v in out.items() if v is not None}


def _reach(co, edges):
    """Half width per length bin, sampled along the edges (a plain shaft has no vertices between its ends)."""
    lo, hi = co[:, 2].min(), co[:, 2].max()
    f = np.linspace(0, 1, 24)[:, None, None]
    pts = (co[edges[:, 0]][None] * (1 - f) + co[edges[:, 1]][None] * f).reshape(-1, 3)
    idx = np.clip(((pts[:, 2] - lo) / (hi - lo) * BINS).astype(int), 0, BINS - 1)
    reach = np.zeros(BINS)
    np.maximum.at(reach, idx, np.abs(pts[:, 0]))
    return reach, np.linspace(lo, hi, BINS + 1)


def _exaggerate(co, edges, shape):
    """co: (n, 3) with X = width, Y = thickness, Z = length, centred. Returns the distorted copy."""
    co = co.astype(np.float64)
    reach, z = _reach(co, edges)
    length = z[-1] - z[0]
    mids = (z[:-1] + z[1:]) / 2
    mid_reach = np.median(reach)
    if shape in BLADES:
        target, cap, limit = BLADES[shape]
        blade = min(limit, max(1.3, target * length / mid_reach))
        per_bin = np.clip(cap * length / np.maximum(reach, 1e-6), 1.15, blade)
        per_bin = np.convolve(np.pad(per_bin, 2, mode="edge"), np.ones(5) / 5, mode="valid")
        fx = np.interp(co[:, 2], mids, per_bin)
        co[:, 0] *= fx
        co[:, 1] *= np.minimum(3.0, fx * 1.3)
        return co.astype(np.float32)
    keep, girth, head, cap, flare = HAFTED[shape]
    # the head starts at the first clearly wider bin of the upper half, at the latest at 3/4
    wide = [i for i in range(BINS // 2, BINS) if reach[i] > 1.3 * mid_reach]
    first = min(wide[0] if wide else BINS, BINS * 3 // 4)
    z0 = z[first]
    top = co[:, 2] >= z0
    ramp = np.clip((co[:, 2] - z0) / (0.04 * length) + 1, 0, 1)  # soft step from shaft to head
    co[:, 2] = np.where(top, (z0 - z[0]) * keep + (co[:, 2] - z0) * head, (co[:, 2] - z[0]) * keep)
    new_length = float(np.ptp(co[:, 2]))
    head_x = min(head * flare, max(girth, cap * new_length / reach[first:].max()))
    co[:, 0] *= girth + (head_x - girth) * ramp
    co[:, 1] *= girth + (max(girth, head * 1.2) - girth) * ramp
    co[:, 2] -= (co[:, 2].min() + co[:, 2].max()) / 2
    return co.astype(np.float32)


def _material(maps):
    g = s._Graph("weapon")
    tex = {}
    for m, path in maps.items():
        n = g.node("ShaderNodeTexImage")
        n.image = bpy.data.images.load(path)
        n.image.colorspace_settings.name = "sRGB" if m == "color" else "Non-Color"
        tex[m] = n.outputs[0]
    hsv = g.node("ShaderNodeHueSaturation")
    hsv.inputs["Saturation"].default_value = 1.22
    hsv.inputs["Value"].default_value = 1.45
    g.link(tex["color"], hsv.inputs["Color"])
    # lift near-black leather and iron so they separate from a dark slot
    col = g.mix(1.0, hsv.outputs[0], (0.018, 0.015, 0.013, 1.0), blend="ADD")
    bsdf = g.node("ShaderNodeBsdfPrincipled")
    g.link(col, bsdf.inputs["Base Color"])
    g.link(g.math("ADD", g.math("MULTIPLY", tex["roughness"], 0.75), 0.1, clamp=True), bsdf.inputs["Roughness"])
    g.link(g.math("MULTIPLY", tex["metalness"], 0.85), bsdf.inputs["Metallic"])
    nm = g.node("ShaderNodeNormalMap")
    g.link(tex["normal"], nm.inputs["Color"])
    g.link(nm.outputs[0], bsdf.inputs["Normal"])
    # warm light catching the silhouette
    lw = g.node("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = 0.3
    bsdf.inputs["Emission Color"].default_value = s.lin("#ffc27a")
    g.link(g.math("MULTIPLY", g.math("POWER", lw.outputs["Facing"], 3.0), 0.4), bsdf.inputs["Emission Strength"])
    out = g.node("ShaderNodeOutputMaterial")
    g.link(bsdf.outputs[0], out.inputs[0])
    return g.mat


def build(fbx, maps, shape):
    bpy.ops.import_scene.fbx(filepath=fbx)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if len(meshes) != 1:
        raise SystemExit(f"expected exactly one mesh in {fbx}, found {len(meshes)}")
    ob = meshes[0]
    me = ob.data
    # as render_weapon_icon.py: drop the import rotation, then spin about Z
    me.transform(Matrix.Rotation(math.radians(SPIN), 4, "Z") @ Matrix.Diagonal((*ob.scale, 1.0)))
    ob.parent = None
    ob.matrix_world = Matrix.Identity(4)
    for other in [o for o in bpy.context.scene.objects if o is not ob]:
        bpy.data.objects.remove(other)
    co = np.empty(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    co -= (co.min(0) + co.max(0)) / 2
    size = np.ptp(co, axis=0)
    if size.argmax() != 2:
        raise SystemExit(f"{fbx}: length is not along Z, size {size}")
    edges = np.empty(len(me.edges) * 2, dtype=np.int32)
    me.edges.foreach_get("vertices", edges)
    me.vertices.foreach_set("co", _exaggerate(co, edges.reshape(-1, 2), shape).ravel())
    me.update()
    me.materials.clear()
    me.materials.append(_material(maps))


def render(roots, key, shape):
    """Render one weapon; returns False (and renders nothing) when its inputs are missing."""
    found = inputs(roots, key)
    if not found:
        return False
    _, root, fbx, maps = found
    record = provenance(root, fbx, maps)
    s.render_icon(key, lambda: build(fbx, maps, shape), VIEW)
    folder = s.icon_dir(key)
    with open(os.path.join(folder, "provenance.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(record, f, indent=1)
    # superseded renders of the earlier weapon renderer, only now that the replacement exists
    if os.path.isfile(s.icon_path(key, s.RENDER_SIZE)):
        for old in (f"icon-{key}-1024.png", "preview-dark-1024.png"):
            path = os.path.join(folder, old)
            if os.path.isfile(path):
                os.remove(path)
    return True
