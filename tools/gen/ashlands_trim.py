"""Ashlands trim sheet: procedural texture set for the Ashlands realm style (convention: docs/TRIM-SHEET-CONVENTION.md).

Executed by Blender's bundled Python (numpy is bundled). Reuses tools/gen/gv_trim.py READ-ONLY (noise, Voronoi,
face cutting, UV layout, vertex-colour AO/wear, PNG writer); only the cells, material, palette-to-cell mapping and the
dust switching are Ashlands-specific and live here. Same layout as Greenvale: 1024 x 1024, 4 x 4 cells of 256 px,
240 px periodic core + 8 px wrapped gutter, one cell period = 16 studs = 15 px per stud.

Everything is generated from code and fixed seeds. No photo, scan, external image, generative service, concept
board or Eldoria Design Pack content is read or derived.

  blender --background --factory-startup --disable-autoexec --python tools/gen/ashlands_trim.py -- --sheet
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_trim as T  # noqa: E402  (read-only reuse)
from gv_trim import CELL, CORE, GUTTER, SHEET, _clip, hex_rgb, pnoise, voronoi  # noqa: E402

TEX_DIR = Path(__file__).resolve().parents[2] / "assets" / "textures" / "ashlands"
SHEET_NAME = "ashlands-trim"
MATERIAL_NAME = "Ashlands | trim sheet"

# Palette-material key (Ashlands | <key>) -> cell. 12 of 16 cells used; 4 free for the next Ashlands pieces.
CELLS = ["basalt", "basalt dark", "basalt blocks", "ash grey", "ash light", "lava crust", "ember orange", "iron",
         "bone", "obsidian", "char wood", "red cloth"]
CELL_OF = {f"Ashlands | {n}": i for i, n in enumerate(CELLS)}
HEX = {"basalt": "#3A3536", "basalt dark": "#25211F", "basalt blocks": "#3B3637", "ash grey": "#7A746E",
       "ash light": "#A8A19A", "lava crust": "#2E2A2B", "ember orange": "#E2561B", "iron": "#403B39",
       "bone": "#CFC1A0", "obsidian": "#17131C", "char wood": "#2E221B", "red cloth": "#8A2A22"}
ROUGH = {"basalt": 0.92, "basalt dark": 0.95, "basalt blocks": 0.93, "ash grey": 0.97, "ash light": 1.0,
         "lava crust": 0.9, "ember orange": 0.55, "iron": 0.5, "bone": 0.8, "obsidian": 0.22, "char wood": 0.96,
         "red cloth": 0.92}
NORMAL_STRENGTH = {"basalt": 3.0, "basalt dark": 3.0, "basalt blocks": 3.0, "ash grey": 1.0, "ash light": 0.8,
                   "lava crust": 3.0, "ember orange": 1.5, "iron": 1.0, "bone": 1.5, "obsidian": 0.6,
                   "char wood": 3.0, "red cloth": 1.5}


def _col(base, k):
    return _clip(base[None, None, :] * k[..., None])


# ------------------------------------------------------------------ cells: each returns (albedo HxWx3, height HxW)
def cell_basalt(name, seed):
    base = hex_rgb(HEX[name])
    coarse, fine = pnoise(seed, 1.3), pnoise(seed + 1, 0.8)
    ridge = np.abs(pnoise(seed + 3, 1.8))
    crack = np.exp(-(ridge / 0.05) ** 2)
    ids, d1, _d2 = voronoi(seed + 2, 240)
    pit = np.where(ids % 4 == 0, np.exp(-(d1 / 2.4) ** 2), 0.0)
    k = 1 + 0.14 * coarse + 0.08 * fine - 0.45 * crack - 0.35 * pit
    ash = _clip((pnoise(seed + 4, 1.1) - 1.1) / 0.6)          # ash dust settled in places
    col = _col(base, k) * (1 - 0.35 * ash[..., None]) + hex_rgb("#7A746E")[None, None, :] * 0.35 * ash[..., None] * k[..., None]
    return _clip(col), _clip(0.6 + 0.1 * coarse + 0.04 * fine - 0.5 * crack - 0.3 * pit)


def cell_blocks(name, seed):
    """Rough dark ashlar: coursed blocks, ash-grey mortar, chipped edges."""
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    rows = 6
    rh = n // rows
    alb = np.zeros((n, n, 3))
    h = np.zeros((n, n))
    spec, coarse = pnoise(seed + 1, 0.9), pnoise(seed + 2, 1.3)
    mortar_c = hex_rgb("#6A645F")
    for r in range(rows):
        widths, pos = [], 0
        while pos < n:
            w = int(rng.choice([40, 48, 60, 80]))
            if n - pos - w < 24:
                w = n - pos
            widths.append(w)
            pos += w
        row_a, row_h = np.zeros((rh, n, 3)), np.zeros((rh, n))
        x0 = 0
        for w in widths:
            tone = rng.uniform(-0.18, 0.18)
            xs, ys = np.arange(w)[None, :], np.arange(rh)[:, None]
            edge = np.minimum(np.minimum(xs, w - 1 - xs), np.minimum(ys, rh - 1 - ys)).astype(float)
            mortar = edge < 2.5
            chip = _clip(edge / 7.0)
            col = base[None, None, :] * (1 + tone + 0.08 * (ys / rh - 0.5) * -1.0)[..., None] * (0.7 + 0.3 * chip)[..., None]
            col = np.where(mortar[..., None], mortar_c[None, None, :] * 0.6, col)
            row_a[:, x0:x0 + w] = col
            row_h[:, x0:x0 + w] = np.where(mortar, 0.0, chip ** 0.5)
            x0 += w
        sh = int(rng.randint(0, n))
        alb[r * rh:(r + 1) * rh] = np.roll(row_a, sh, axis=1)
        h[r * rh:(r + 1) * rh] = np.roll(row_h, sh, axis=1)
    alb = _clip(alb * (1 + 0.1 * coarse + 0.07 * spec)[..., None])
    return alb, _clip(h * 0.8 + 0.04 * spec + 0.2)


def cell_ash(name, seed):
    base = hex_rgb(HEX[name])
    wind = pnoise(seed, 1.5, 3.0, 0.35)                       # long streaks (wind-blown drifts)
    fine = pnoise(seed + 1, 0.5)
    ids, d1, _d2 = voronoi(seed + 2, 100)
    peb = np.where(ids % 5 == 0, np.exp(-(d1 / 3.0) ** 2), 0.0)
    k = 1 + 0.07 * wind + 0.05 * fine - 0.18 * peb
    return _col(base, k), _clip(0.55 + 0.12 * wind + 0.05 * fine - 0.3 * peb)


def cell_lava_crust(name, seed):
    """Dark crust plates; the gaps between them glow ember orange (baked colour, not emissive)."""
    base = hex_rgb(HEX[name])
    ids, d1, d2 = voronoi(seed, 55)
    edge = _clip((d2 - d1) / 8.0)
    tone = np.random.RandomState(seed + 1).uniform(-0.12, 0.12, 55)[ids]
    fine = pnoise(seed + 2, 0.8)
    plate = base[None, None, :] * (1 + tone + 0.1 * fine)[..., None]
    g = _clip(1.0 - edge / 0.32)                               # 1 in the middle of a crack
    hot = _clip(g * 1.4 - 0.3)
    glow = hex_rgb("#E2561B")[None, None, :] * (1 - hot[..., None]) + hex_rgb("#FFB347")[None, None, :] * hot[..., None]
    col = plate * (1 - g[..., None]) + glow * g[..., None]
    return _clip(col), _clip(0.25 + 0.65 * edge + 0.04 * fine)


def cell_ember(name, seed):
    base = hex_rgb(HEX[name])
    flow = pnoise(seed, 1.4, 1.0, 3.0)
    hot = _clip(0.5 + 0.35 * flow)
    ids, d1, _d2 = voronoi(seed + 1, 80)
    fleck = np.where(ids % 3 == 0, np.exp(-(d1 / 4.0) ** 2), 0.0)
    col = base[None, None, :] * (0.78 + 0.3 * hot)[..., None]
    col = col * (1 - 0.35 * hot[..., None] ** 2) + hex_rgb("#FFC060")[None, None, :] * (0.35 * hot ** 2)[..., None]
    col = col * (1 - 0.65 * fleck[..., None])
    return _clip(col), _clip(0.5 + 0.2 * flow - 0.3 * fleck)


def cell_iron(name, seed):
    base = hex_rgb(HEX[name])
    fine = pnoise(seed, 0.7)
    scratch = np.exp(-(np.abs(pnoise(seed + 1, 1.2, 0.04, 1.0)) / 0.05) ** 2)
    rust = _clip((pnoise(seed + 2, 1.6) - 0.8) / 0.6)
    col = base[None, None, :] * (0.9 + 0.12 * fine + 0.4 * scratch)[..., None]
    col = col * (1 - rust[..., None]) + hex_rgb("#6A3A22")[None, None, :] * rust[..., None]
    return _clip(col), _clip(0.55 + 0.05 * fine - 0.1 * scratch + 0.1 * rust)


def cell_bone(name, seed):
    base = hex_rgb(HEX[name])
    fiber = pnoise(seed, 1.6, 0.08, 1.0)
    stain = _clip(0.5 + 0.35 * pnoise(seed + 1, 1.5))
    crack = np.exp(-(np.abs(pnoise(seed + 2, 1.9, 0.3, 1.0)) / 0.04) ** 2)
    k = 1 + 0.07 * fiber - 0.18 * stain - 0.4 * crack
    col = _col(base, k) * (1 - 0.15 * stain[..., None]) + hex_rgb("#8A6A3E")[None, None, :] * 0.15 * stain[..., None]
    return _clip(col), _clip(0.6 + 0.08 * fiber - 0.5 * crack)


def cell_obsidian(name, seed):
    """Near-black glass: faint flow bands and conchoidal ripples."""
    base = hex_rgb(HEX[name])
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    bands = np.sin(2 * math.pi * (xx * 3 + yy * 1) / n + 3.0 * pnoise(seed, 1.5))
    _ids, d1, _d2 = voronoi(seed + 1, 40)
    ring = np.sin(d1 * 0.55) * np.exp(-d1 / 22.0)
    fine = pnoise(seed + 2, 0.6)
    lift = (0.05 * _clip(bands) + 0.05 * _clip(ring) + 0.01 * fine)
    col = base[None, None, :] + lift[..., None] * np.array([0.55, 0.55, 0.9])[None, None, :]
    return _clip(col), _clip(0.55 + 0.1 * bands + 0.15 * ring)


def cell_char(name, seed):
    """Charred wood: vertical planks, 'alligator' crack pattern, white ash patches, a few ember specks in cracks."""
    base = hex_rgb(HEX[name])
    n = CORE
    x = np.arange(n)[None, :].repeat(n, 0)
    pw = n // 6
    plank = x // pw
    tone = np.random.RandomState(seed).uniform(-0.1, 0.1, 6)[plank]
    seam = (x % pw < 3)
    grain = pnoise(seed + 1, 1.7, 0.07, 1.0)
    _ids, d1, d2 = voronoi(seed + 2, 150)
    crack = _clip(1.0 - (d2 - d1) / 2.6)
    ash = _clip((pnoise(seed + 3, 1.2) - 1.0) / 0.6)
    k = 1 + tone + 0.12 * grain - 0.5 * crack
    k = np.where(seam, k * 0.5, k)
    col = _col(base, k) * (1 - 0.4 * ash[..., None]) + hex_rgb("#6A625C")[None, None, :] * 0.4 * ash[..., None] * (1 - 0.5 * crack[..., None])
    glow = crack * _clip((pnoise(seed + 5, 1.2) - 1.5) / 0.4)
    col = col * (1 - glow[..., None]) + hex_rgb("#E2561B")[None, None, :] * glow[..., None]
    return _clip(col), _clip(0.6 + 0.06 * grain - 0.5 * crack - 0.3 * seam)


def cell_cloth(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    weave = np.sin(2 * math.pi * xx / 6.0) * np.sin(2 * math.pi * yy / 6.0)
    fade = _clip(0.5 + 0.4 * pnoise(seed, 1.5, 0.15, 1.0))     # vertical sun/soot streaks
    stain = _clip((pnoise(seed + 1, 1.4) - 0.7) / 0.7)
    k = 0.92 + 0.06 * weave - 0.25 * stain + 0.1 * (fade - 0.5)
    return _col(base, k), _clip(0.5 + 0.2 * weave)


BUILDERS = {
    "basalt": lambda s: cell_basalt("basalt", s), "basalt dark": lambda s: cell_basalt("basalt dark", s),
    "basalt blocks": lambda s: cell_blocks("basalt blocks", s), "ash grey": lambda s: cell_ash("ash grey", s),
    "ash light": lambda s: cell_ash("ash light", s), "lava crust": lambda s: cell_lava_crust("lava crust", s),
    "ember orange": lambda s: cell_ember("ember orange", s), "iron": lambda s: cell_iron("iron", s),
    "bone": lambda s: cell_bone("bone", s), "obsidian": lambda s: cell_obsidian("obsidian", s),
    "char wood": lambda s: cell_char("char wood", s), "red cloth": lambda s: cell_cloth("red cloth", s),
}


def build_sheet():
    alb = np.zeros((SHEET, SHEET, 3))
    rough = np.zeros((SHEET, SHEET))
    nrm = np.zeros((SHEET, SHEET, 3))
    nrm[..., 2] = 1.0
    rough[:] = 0.9
    alb[:] = 0.2
    for i, name in enumerate(CELLS):
        a, h = BUILDERS[name](2000 + 37 * i)
        a, h = T._pad(a), T._pad(h)
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
        s = NORMAL_STRENGTH[name] * 10.0
        nv = np.stack([-gx * s, gy * s, np.ones_like(h)], -1)
        nv /= np.linalg.norm(nv, axis=-1, keepdims=True)
        r = ROUGH[name] + 0.12 * (0.5 - h)
        c, ro = i % 4, i // 4
        sl = (slice(ro * CELL, (ro + 1) * CELL), slice(c * CELL, (c + 1) * CELL))
        alb[sl], nrm[sl], rough[sl] = a, nv, _clip(r)
    return {"albedo": (alb * 255 + 0.5).astype(np.uint8),
            "normal": ((nrm * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8),
            "roughness": (rough * 255 + 0.5).astype(np.uint8)}


def sheet_paths():
    return {k: TEX_DIR / f"{SHEET_NAME}-{k}.png" for k in ("albedo", "normal", "roughness")}


def write_sheet():
    maps = build_sheet()
    for k, p in sheet_paths().items():
        T.write_png(p, maps[k])
    return sheet_paths()


# ------------------------------------------------------------------ Blender side
def trim_material():
    import bpy
    m = bpy.data.materials.get(MATERIAL_NAME)
    if m is not None:
        return m
    paths = sheet_paths()
    for p in paths.values():
        if not p.exists():
            raise SystemExit(f"missing {p}; run: blender --background --python tools/gen/ashlands_trim.py -- --sheet")
    m = bpy.data.materials.new(MATERIAL_NAME)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    def img(kind, colorspace):
        node = nt.nodes.new("ShaderNodeTexImage")
        im = bpy.data.images.load(str(paths[kind]), check_existing=True)
        im.colorspace_settings.name = colorspace
        im.filepath = "//../textures/ashlands/" + paths[kind].name     # relative to assets/source/<id>.blend
        node.image = im
        node.interpolation = "Linear"
        node.extension = "CLIP"
        return node
    ta, tn, tr = img("albedo", "sRGB"), img("normal", "Non-Color"), img("roughness", "Non-Color")
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    nt.links.new(ta.outputs["Color"], mix.inputs["A"])
    nt.links.new(col.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    m["eldoria_trim_sheet"] = SHEET_NAME
    return m


DUST_CELLS = ("basalt", "basalt dark", "basalt blocks")


def process_objects(objs, asset_id, report):
    """Map every face of objs onto the Ashlands sheet (cut, UV, ash-dust switching, vertex-colour AO/wear).
    Mirrors gv_trim.process_objects; the Greenvale cell names and moss rules are replaced by Ashlands ones."""
    import bmesh
    from mathutils.bvhtree import BVHTree

    mat = trim_material()
    bms = []
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        names = [s.material.name if s.material else "" for s in o.material_slots]
        cl0 = bm.faces.layers.int.new("cell")
        for f in bm.faces:
            nm = names[f.material_index] if f.material_index < len(names) else ""
            if nm not in CELL_OF:
                raise SystemExit(f"{asset_id}: material {nm!r} has no Ashlands trim-sheet cell (add it to ashlands_trim.CELLS)")
            f[cl0] = CELL_OF[nm]
        bm.transform(o.matrix_world)
        T._cut(bm)
        bms.append((o, bm))
    tris, verts = [], []
    for _o, bm in bms:
        base = len(verts)
        verts += [v.co.copy() for v in bm.verts]
        bm.verts.index_update()
        for f in bm.faces:
            vs = [v.index + base for v in f.verts]
            for j in range(1, len(vs) - 1):
                tris.append((vs[0], vs[j], vs[j + 1]))
    bvh = BVHTree.FromPolygons(verts, tris, epsilon=1e-5)
    dirs = T._fib_dirs(14)
    stats = {"faces": 0, "dust_switched": 0}
    ash_cell = CELLS.index("ash grey")
    for o, bm in bms:
        bm.normal_update()
        bm.faces.ensure_lookup_table()
        cl = bm.faces.layers.int["cell"]
        uv = bm.loops.layers.uv.verify()
        for f in bm.faces:
            cell = f[cl]
            n = f.normal
            c = f.calc_center_median()
            if CELLS[cell] in DUST_CELLS and n.z > 0.72 and T._hash(asset_id, c) % 100 < 35:
                cell = ash_cell                     # ash dust settles on upward faces (35 %, seeded by face position)
                stats["dust_switched"] += 1
            f[cl] = cell
            T._assign_uv(f, uv, cell, n)
            stats["faces"] += 1
        T._vertex_colors(o, bm, bvh, dirs)
        bm.transform(o.matrix_world.inverted())
        bm.to_mesh(o.data)
        bm.free()
        o.data.materials.clear()
        o.data.materials.append(mat)
        for p in o.data.polygons:
            p.material_index = 0
        o.data.update()
    report.update(stats)
    return stats


def apply_trim_sheet(b):
    """Replace the flat palette materials of the visual meshes (LOD0 and every LOD collection) by the sheet."""
    rep = {}
    groups = {"lod0": [o for o in b.a.collection.objects if o.type == "MESH"]}
    for n, (coll, _la) in sorted(b.lods.items()):
        groups[f"lod{n}"] = [o for o in coll.all_objects if o.type == "MESH"]
    for name, objs in groups.items():
        rep[name] = {}
        process_objects(objs, b.id, rep[name])
    return rep


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--sheet" in argv:
        for k, p in write_sheet().items():
            print("wrote", p, p.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
