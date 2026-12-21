"""Greenvale trim sheet: procedural texture set, face cutting, UV layout, vertex-colour AO/wear.

Executed by Blender's bundled Python (numpy is bundled). Convention: docs/TRIM-SHEET-CONVENTION.md.
Everything here is generated from code and fixed seeds; no external image, generative service,
concept board or Design Pack content is read or derived.

Sheet: 1024 x 1024, 4 x 4 cells of 256 px. Each cell holds one tileable material: a 240 px periodic
core plus an 8 px wrapped gutter on every side (so bilinear filtering and the first mip levels never
read the neighbouring cell). One cell period covers PERIOD_STUDS (16, the module grid) studs = 15 px per stud.
Maps: albedo (sRGB), normal (OpenGL tangent space, flat = 127,127,255), roughness (grey).
"""
from __future__ import annotations

import math
import struct
import sys
import zlib
from pathlib import Path

import numpy as np

SHEET = 1024
CELL = 256
GUTTER = 8
CORE = CELL - 2 * GUTTER          # 240 px periodic core
PERIOD_STUDS = float(__import__('os').environ.get('GV_PERIOD', '16'))
STUD_M = 0.28
PERIOD_M = PERIOD_STUDS * STUD_M  # 4.48 m at the default 16 studs = one module grid cell
TEX_DIR = Path(__file__).resolve().parents[2] / "assets" / "textures" / "greenvale"
SHEET_NAME = "greenvale-trim"

# Palette-material name -> cell index. Names are those produced by common.pmat / gv_lib.X.
CELLS = ["oak", "oak dark", "plaster", "stone", "stone dark", "roof red", "moss", "iron",
         "thatch", "leaf", "leaf light", "leaf shade", "road", "water", "shutter blue", "rock"]
CELL_OF = {f"Greenvale | {n}": i for i, n in enumerate(CELLS)}
HEX = {"oak": "#8A5A34", "oak dark": "#5A3A24", "plaster": "#E6D6B0", "stone": "#9A958A",
       "stone dark": "#6B675F", "roof red": "#A8462F", "moss": "#6F8F3A", "iron": "#3A3B3F",
       "thatch": "#C9A45A", "leaf": "#4E7D2E", "leaf light": "#79A345", "leaf shade": "#36592A",
       "road": "#B89A62", "water": "#3C6E85", "shutter blue": "#2C4F8C", "rock": "#8D8A82"}
ROUGH = {"oak": 0.82, "oak dark": 0.85, "plaster": 0.92, "stone": 0.88, "stone dark": 0.9, "roof red": 0.78,
         "moss": 0.95, "iron": 0.5, "thatch": 0.95, "leaf": 0.8, "leaf light": 0.8, "leaf shade": 0.85,
         "road": 0.95, "water": 0.25, "shutter blue": 0.7, "rock": 0.9}
MATERIAL_NAME = "Greenvale | trim sheet"


def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


# ------------------------------------------------------------------ periodic noise
def pnoise(seed, beta=1.5, ax=1.0, ay=1.0, n=CORE):
    """Periodic (tileable) noise via FFT filtering of white noise; zero mean, unit variance.
    ax/ay scale the frequency response per axis (small ay = features stretched along y)."""
    rng = np.random.RandomState(seed)
    f = np.fft.fft2(rng.standard_normal((n, n)))
    fx = np.fft.fftfreq(n)[None, :] * ax
    fy = np.fft.fftfreq(n)[:, None] * ay
    r = np.sqrt(fx * fx + fy * fy)
    r[0, 0] = 1.0
    amp = 1.0 / (r * n) ** beta
    amp[0, 0] = 0.0
    out = np.fft.ifft2(f * amp).real
    out -= out.mean()
    return out / (out.std() + 1e-9)


def voronoi(seed, count, n=CORE):
    """Periodic Voronoi: returns (cell id, distance to nearest, distance to second nearest)."""
    rng = np.random.RandomState(seed)
    pts = rng.uniform(0, n, size=(count, 2))
    y, x = np.mgrid[0:n, 0:n].astype(np.float64)
    d = np.empty((count, n, n))
    for i, (px, py) in enumerate(pts):
        dx = np.abs(x - px)
        dy = np.abs(y - py)
        dx = np.minimum(dx, n - dx)
        dy = np.minimum(dy, n - dy)
        d[i] = np.sqrt(dx * dx + dy * dy)
    order = np.argsort(d, axis=0)
    d1 = np.take_along_axis(d, order[:1], 0)[0]
    d2 = np.take_along_axis(d, order[1:2], 0)[0]
    return order[0], d1, d2


def _clip(a):
    return np.clip(a, 0.0, 1.0)


# ------------------------------------------------------------------ material cells
# each returns (albedo HxWx3 in 0..1 sRGB, height HxW in 0..1)
def cell_timber(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    x = np.arange(n)[None, :].repeat(n, 0)
    npl = 8
    pw = n // npl
    plank = x // pw
    tone = np.random.RandomState(seed).uniform(-0.09, 0.09, npl)[plank]
    grain = pnoise(seed + 1, 1.7, 0.07, 1.0)          # streaks run along v (up)
    fine = pnoise(seed + 2, 0.8)
    seam = (x % pw < 3) | (x % pw > pw - 2)
    knot = np.zeros((n, n))
    rng = np.random.RandomState(seed + 3)
    yy, xx = np.mgrid[0:n, 0:n]
    for _ in range(3):
        kx, ky = rng.randint(0, n), rng.randint(0, n)
        dx = np.minimum(np.abs(xx - kx), n - np.abs(xx - kx))
        dy = np.minimum(np.abs(yy - ky), n - np.abs(yy - ky))
        knot += np.exp(-((dx / 5.0) ** 2 + (dy / 12.0) ** 2))
    k = 1 + tone + 0.16 * grain + 0.04 * fine - 0.25 * knot
    k = np.where(seam, k * 0.55, k)
    alb = _clip(base[None, None, :] * k[..., None])
    h = _clip(0.55 + 0.08 * grain + 0.03 * fine - 0.35 * seam - 0.15 * knot)
    return alb, h


def cell_plaster(name, seed):
    base = hex_rgb(HEX[name])
    coarse = pnoise(seed, 1.2)
    fine = pnoise(seed + 1, 0.6)
    ridge = np.abs(pnoise(seed + 2, 1.9))
    crack = np.exp(-(ridge / 0.06) ** 2)
    k = 1 + 0.06 * coarse + 0.03 * fine - 0.22 * crack
    stain = _clip(0.5 + 0.35 * pnoise(seed + 4, 2.0, 0.6, 1.0))   # vertical-ish damp streaks
    k *= 1 - 0.10 * stain
    alb = _clip(base[None, None, :] * k[..., None])
    h = _clip(0.6 + 0.05 * coarse + 0.03 * fine - 0.35 * crack)
    return alb, h


def cell_stone(name, seed, dark=False):
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    rows = 8
    rh = n // rows
    alb = np.zeros((n, n, 3))
    h = np.zeros((n, n))
    spec = pnoise(seed + 1, 0.9)
    coarse = pnoise(seed + 2, 1.3)
    for r in range(rows):
        widths, pos = [], 0
        while pos < n:
            w = int(rng.choice([30, 40, 50, 60]))
            if n - pos - w < 20:
                w = n - pos
            widths.append(w)
            pos += w
        row_a = np.zeros((rh, n, 3))
        row_h = np.zeros((rh, n))
        x0 = 0
        for w in widths:
            tone = rng.uniform(-0.12, 0.12)
            xs = np.arange(w)[None, :]
            ys = np.arange(rh)[:, None]
            edge = np.minimum(np.minimum(xs, w - 1 - xs), np.minimum(ys, rh - 1 - ys)).astype(float)
            mortar = edge < 2.0
            bev = _clip(edge / 5.0)
            shade = 1 + tone + 0.07 * (ys / rh - 0.5) * -1.0
            col = base[None, None, :] * shade[..., None] * (0.82 + 0.18 * bev)[..., None]
            col = np.where(mortar[..., None], base[None, None, :] * 0.5, col)
            row_a[:, x0:x0 + w] = col
            row_h[:, x0:x0 + w] = np.where(mortar, 0.0, bev ** 0.6)
            x0 += w
        sh = int(rng.randint(0, n))
        alb[r * rh:(r + 1) * rh] = np.roll(row_a, sh, axis=1)
        h[r * rh:(r + 1) * rh] = np.roll(row_h, sh, axis=1)
    alb = _clip(alb * (1 + 0.07 * coarse + 0.05 * spec)[..., None])
    h = _clip(h * 0.8 + 0.03 * spec + 0.2)
    return alb, h


def cell_tiles(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    rng = np.random.RandomState(seed)
    rows, per = 12, 8
    rh, tw = n // rows, n // per
    yy, xx = np.mgrid[0:n, 0:n]
    row = yy // rh
    ly = (yy % rh).astype(float)
    off = (row % 2) * (tw // 2)
    xs = (xx + off) % n
    col_i = xs // tw
    lx = (xs % tw).astype(float)
    tone = rng.uniform(-0.1, 0.1, (rows, per))[row, col_i]
    # scalloped lower edge: tile body ends at edge_y, below it the next course's shadow
    edge_y = rh * 0.78 + 3.0 * (1 - ((lx - tw / 2) / (tw / 2)) ** 2)
    body = ly < edge_y
    shade = 0.78 + 0.28 * _clip(1.0 - ly / (edge_y + 1e-6)) ** 0.7
    side = _clip(np.minimum(lx, tw - 1 - lx) / 3.0)
    wear = pnoise(seed + 1, 1.1)
    k = np.where(body, (shade + tone) * (0.85 + 0.15 * side) + 0.05 * wear, 0.42)
    alb = _clip(base[None, None, :] * k[..., None])
    h = _clip(np.where(body, 0.45 + 0.45 * _clip(1.0 - ly / (edge_y + 1e-6)), 0.0) * (0.7 + 0.3 * side))
    return alb, h


def cell_moss(name, seed):
    base = hex_rgb(HEX[name])
    coarse = pnoise(seed, 1.1)
    fine = pnoise(seed + 1, 0.5)
    id_, d1, d2 = voronoi(seed + 2, 120)
    clump = _clip((d2 - d1) / 5.0)
    k = 0.85 + 0.12 * coarse + 0.07 * fine + 0.1 * (clump - 0.5)
    yel = _clip(0.5 + 0.3 * pnoise(seed + 3, 1.5))
    col = base[None, None, :] * k[..., None] + (hex_rgb("#93A64A") - base)[None, None, :] * (0.25 * yel)[..., None]
    return _clip(col), _clip(0.5 + 0.2 * fine + 0.3 * clump)


def cell_iron(name, seed):
    base = hex_rgb(HEX[name])
    fine = pnoise(seed, 0.7)
    scratch = np.abs(pnoise(seed + 1, 1.2, 0.04, 1.0))
    sc = np.exp(-(scratch / 0.05) ** 2)
    rust_n = pnoise(seed + 2, 1.6)
    rust = _clip((rust_n - 0.9) / 0.6)
    col = base[None, None, :] * (0.9 + 0.12 * fine + 0.35 * sc)[..., None]
    col = col * (1 - rust[..., None]) + hex_rgb("#6A3A22")[None, None, :] * rust[..., None]
    return _clip(col), _clip(0.55 + 0.05 * fine - 0.1 * sc + 0.1 * rust)


def cell_thatch(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    twist = np.sin(2 * math.pi * (xx + yy * 0.5) * 40 / n)       # 6 px diagonal rope twist
    stripe = np.sin(2 * math.pi * xx * 20 / n)
    fine = pnoise(seed, 0.8)
    k = 0.88 + 0.07 * twist + 0.03 * stripe + 0.05 * fine
    return _clip(base[None, None, :] * k[..., None]), _clip(0.5 + 0.25 * twist + 0.05 * fine)


def cell_leaf(name, seed):
    base = hex_rgb(HEX[name])
    id_, d1, d2 = voronoi(seed, 70)
    tone = np.random.RandomState(seed + 1).uniform(-0.14, 0.14, 70)[id_]
    edge = _clip((d2 - d1) / 6.0)
    fine = pnoise(seed + 2, 0.7)
    k = 1 + tone + 0.05 * fine - 0.11 * (1 - edge)
    return _clip(base[None, None, :] * k[..., None]), _clip(0.4 + 0.5 * edge)


def cell_ground(name, seed):
    base = hex_rgb(HEX[name])
    id_, d1, d2 = voronoi(seed, 260)
    tone = np.random.RandomState(seed + 1).uniform(-0.12, 0.12, 260)[id_]
    coarse = pnoise(seed + 2, 1.2)
    k = 1 + tone + 0.05 * coarse - 0.18 * (1 - _clip((d2 - d1) / 2.5))
    return _clip(base[None, None, :] * k[..., None]), _clip(0.4 + 0.4 * _clip((d2 - d1) / 3.0))


def cell_water(name, seed):
    base = hex_rgb(HEX[name])
    n = CORE
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    rip = np.sin(2 * math.pi * (xx * 6 + yy * 2) / n + 2.0 * pnoise(seed, 1.4))
    k = 0.95 + 0.07 * rip + 0.04 * pnoise(seed + 1, 1.0)
    return _clip(base[None, None, :] * k[..., None]), _clip(0.5 + 0.15 * rip)


def cell_rock(name, seed):
    """Natural (non-masonry) stone for boulders and outcrops: strata, cracks, lichen speckle."""
    base = hex_rgb(HEX[name])
    coarse = pnoise(seed, 1.3)
    strata = pnoise(seed + 1, 1.6, 6.0, 1.0)     # horizontal bands
    fine = pnoise(seed + 2, 0.7)
    ridge = np.abs(pnoise(seed + 3, 1.8))
    crack = np.exp(-(ridge / 0.05) ** 2)
    k = 1 + 0.09 * coarse + 0.06 * strata + 0.05 * fine - 0.35 * crack
    lich = _clip((pnoise(seed + 4, 1.0) - 1.3) / 0.5)
    col = base[None, None, :] * k[..., None]
    col = col * (1 - 0.35 * lich[..., None]) + hex_rgb("#A7B070")[None, None, :] * (0.35 * lich[..., None])
    return _clip(col), _clip(0.6 + 0.12 * coarse + 0.05 * fine - 0.5 * crack)


def cell_paint(name, seed):
    base = hex_rgb(HEX[name])
    brush = pnoise(seed, 1.5, 1.0, 0.1)
    fine = pnoise(seed + 1, 0.6)
    k = 1 + 0.05 * brush + 0.025 * fine
    return _clip(base[None, None, :] * k[..., None]), _clip(0.55 + 0.05 * brush)


BUILDERS = {
    "oak": lambda s: cell_timber("oak", s), "oak dark": lambda s: cell_timber("oak dark", s),
    "plaster": lambda s: cell_plaster("plaster", s), "stone": lambda s: cell_stone("stone", s),
    "stone dark": lambda s: cell_stone("stone dark", s), "roof red": lambda s: cell_tiles("roof red", s),
    "moss": lambda s: cell_moss("moss", s), "iron": lambda s: cell_iron("iron", s),
    "thatch": lambda s: cell_thatch("thatch", s), "leaf": lambda s: cell_leaf("leaf", s),
    "leaf light": lambda s: cell_leaf("leaf light", s), "leaf shade": lambda s: cell_leaf("leaf shade", s),
    "road": lambda s: cell_ground("road", s), "water": lambda s: cell_water("water", s),
    "shutter blue": lambda s: cell_paint("shutter blue", s), "rock": lambda s: cell_rock("rock", s),
}


def _pad(a):
    pw = [(GUTTER, GUTTER), (GUTTER, GUTTER)] + [(0, 0)] * (a.ndim - 2)
    return np.pad(a, pw, mode="wrap")


def build_sheet():
    """Returns dict of uint8 arrays: albedo (H,W,3), normal (H,W,3), roughness (H,W)."""
    alb = np.zeros((SHEET, SHEET, 3))
    hgt = np.zeros((SHEET, SHEET))
    rough = np.zeros((SHEET, SHEET))
    strength = {"stone": 3.0, "stone dark": 3.0, "roof red": 3.0, "oak": 2.0, "oak dark": 2.0,
                "plaster": 1.0, "moss": 2.5, "iron": 1.0, "thatch": 2.0, "leaf": 2.0, "leaf light": 2.0,
                "leaf shade": 2.0, "road": 2.0, "water": 0.5, "shutter blue": 0.4, "rock": 3.0}
    nrm = np.zeros((SHEET, SHEET, 3))
    for i, name in enumerate(CELLS):
        a, h = BUILDERS[name](1000 + 37 * i)
        a, h = _pad(a), _pad(h)
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5     # d/d(row); v points up = -row
        s = strength[name] * 10.0
        nv = np.stack([-gx * s, gy * s, np.ones_like(h)], -1)
        nv /= np.linalg.norm(nv, axis=-1, keepdims=True)
        r = ROUGH[name] + 0.12 * (0.5 - h)
        c, ro = i % 4, i // 4
        sl = (slice(ro * CELL, (ro + 1) * CELL), slice(c * CELL, (c + 1) * CELL))
        alb[sl] = a
        hgt[sl] = h
        nrm[sl] = nv
        rough[sl] = _clip(r)
    out = {
        "albedo": (alb * 255 + 0.5).astype(np.uint8),
        "normal": ((nrm * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8),
        "roughness": (rough * 255 + 0.5).astype(np.uint8),
    }
    return out


def write_png(path, arr):
    """Minimal deterministic PNG writer (8-bit grey or RGB), no external dependency."""
    arr = np.ascontiguousarray(arr)
    h, w = arr.shape[:2]
    ctype = 0 if arr.ndim == 2 else 2
    raw = b"".join(b"\x00" + arr[y].tobytes() for y in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(png)


def sheet_paths():
    return {k: TEX_DIR / f"{SHEET_NAME}-{k}.png" for k in ("albedo", "normal", "roughness")}


def write_sheet():
    maps = build_sheet()
    for k, p in sheet_paths().items():
        write_png(p, maps[k])
    return sheet_paths()


# ------------------------------------------------------------------ Blender side
def _bpy():
    import bpy
    return bpy


def trim_material():
    """One shared material: albedo x vertex-colour AO -> Base Color, roughness map, normal map."""
    bpy = _bpy()
    m = bpy.data.materials.get(MATERIAL_NAME)
    if m is not None:
        return m
    paths = sheet_paths()
    for p in paths.values():
        if not p.exists():
            raise SystemExit(f"missing {p}; run: blender --background --python tools/gen/gv_trim.py -- --sheet")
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
        im.filepath = "//../textures/greenvale/" + paths[kind].name   # relative to assets/source/<id>.blend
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


def _fib_dirs(n):
    out = []
    for i in range(n):
        z = 1 - (i + 0.5) / n                     # cosine-ish weighting: more samples near the normal
        r = math.sqrt(max(0.0, 1 - z * z))
        a = i * 2.399963229728653
        out.append((r * math.cos(a), r * math.sin(a), z))
    return out


def process_objects(objs, asset_id, report):
    """Map every face of objs onto the sheet. objs share one world (AO occluders are all of them)."""
    import bmesh
    import bpy
    from mathutils import Matrix, Vector
    from mathutils.bvhtree import BVHTree

    K = 1.0 / STUD_M
    mat = trim_material()
    # 1. world-space bmeshes, cut, classify
    bms = []
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        names = [s.material.name if s.material else "" for s in o.material_slots]
        cl0 = bm.faces.layers.int.new("cell")
        for f in bm.faces:
            nm = names[f.material_index] if f.material_index < len(names) else ""
            if nm not in CELL_OF:
                raise SystemExit(f"{asset_id}: material {nm!r} has no trim-sheet cell (add it to gv_trim.CELLS)")
            f[cl0] = CELL_OF[nm]
        bm.transform(o.matrix_world)
        _cut(bm)
        bms.append((o, bm))
    # 2. occluder BVH from all objects (world space, final geometry)
    tris, verts, idx = [], [], 0
    for _o, bm in bms:
        base = len(verts)
        verts += [v.co.copy() for v in bm.verts]
        bm.verts.index_update()
        for f in bm.faces:
            vs = [v.index + base for v in f.verts]
            for j in range(1, len(vs) - 1):
                tris.append((vs[0], vs[j], vs[j + 1]))
    bvh = BVHTree.FromPolygons(verts, tris, epsilon=1e-5)
    dirs = _fib_dirs(14)
    stats = {"faces": 0, "moss_switched": 0}
    for o, bm in bms:
        bm.normal_update()
        bm.faces.ensure_lookup_table()
        cl = bm.faces.layers.int["cell"]
        uv = bm.loops.layers.uv.verify()
        for f in bm.faces:
            cell = f[cl]
            n = f.normal
            c = f.calc_center_median()
            if "-rock-" in asset_id and CELLS[cell] in ("stone", "stone dark"):
                cell = CELLS.index("rock")          # boulders use natural rock, not ashlar masonry
            nm_cell = CELLS[cell]
            if nm_cell.startswith("stone") or nm_cell == "rock":
                # moss on upward faces and damp bases (seeded by face position, not face order)
                top = n.z > 0.72 and _hash(asset_id, c) % 100 < 45
                damp = abs(n.z) < 0.5 and c.z < 0.9 and _hash(asset_id, c, 7) % 100 < 22
                if top or damp:
                    cell = CELLS.index("moss")
                    stats["moss_switched"] += 1
            f[cl] = cell
            _assign_uv(f, uv, cell, n)
            stats["faces"] += 1
        _vertex_colors(o, bm, bvh, dirs)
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


def _hash(asset_id, c, salt=0):
    return zlib.crc32(f"{asset_id}:{salt}:{c.x:.2f},{c.y:.2f},{c.z:.2f}".encode())


import os
CUT_FACTOR = float(os.environ.get('GV_CUTF', '1.5'))
DEBUG = bool(os.environ.get("GV_TRIM_DEBUG"))
MIN_CUT_WIDTH_M = 1.0     # faces thinner than this (beams, coping, rails) are stretched along their length, not cut


def _width(f):
    """Second largest bounding-box extent of a face: thin strips have a small value."""
    ext = sorted(max(v.co[a] for v in f.verts) - min(v.co[a] for v in f.verts) for a in range(3))
    return ext[1]


def _cut(bm):
    """Bisect faces that are longer than CUT_FACTOR periods (1.5) along an axis at the period planes."""
    import bmesh
    from mathutils import Vector
    half = CUT_FACTOR * PERIOD_M
    for axis in range(3):
        lo = min(v.co[axis] for v in bm.verts)
        hi = max(v.co[axis] for v in bm.verts)
        for k in range(math.floor(lo / PERIOD_M) + 1, math.ceil(hi / PERIOD_M)):
            pl = k * PERIOD_M
            sel = []
            for f in bm.faces:
                cs = [v.co[axis] for v in f.verts]
                mn, mx = min(cs), max(cs)
                if mn < pl - 1e-4 and mx > pl + 1e-4 and (mx - mn) > half and _width(f) > MIN_CUT_WIDTH_M:
                    sel.append(f)
            if not sel:
                continue
            if DEBUG:
                print('CUT axis', axis, 'plane', k, 'faces', len(sel), 'avg width', round(sum(_width(f) for f in sel)/len(sel),2))
            geom = []
            for f in sel:
                geom += [f] + list(f.edges) + list(f.verts)
            geom = list({id(g): g for g in geom}.values())
            no = Vector((0, 0, 0))
            no[axis] = 1
            bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=no * pl, plane_no=no)
    big = [f for f in bm.faces if len(f.verts) > 4]
    if big:
        bmesh.ops.triangulate(bm, faces=big)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)


def _assign_uv(f, uv, cell, n):
    from mathutils import Vector
    up = Vector((0, 0, 1))
    if abs(n.z) > 0.9:
        t = Vector((1, 0, 0))
    else:
        t = up.cross(n).normalized()
    bt = n.cross(t).normalized()
    K = 1.0 / PERIOD_M
    us = [(l.vert.co.dot(t)) * K for l in f.loops]
    vs = [(l.vert.co.dot(bt)) * K for l in f.loops]

    def fit(a):
        mn, mx = min(a), max(a)
        span = mx - mn
        if span > 1.0:
            s = 1.0 / span
            return [(x - mn) * s for x in a]
        d = -math.floor(mn + 1e-4)
        if mx + d > 1.0:
            d = 1.0 - mx
        return [x + d for x in a]
    us, vs = fit(us), fit(vs)
    col, row = cell % 4, cell // 4
    x0 = col * CELL + GUTTER
    y0 = row * CELL + GUTTER
    for l, u, v in zip(f.loops, us, vs):
        px = x0 + u * CORE
        py = y0 + (1.0 - v) * CORE
        l[uv].uv = (px / SHEET, 1.0 - py / SHEET)


def _vertex_colors(obj, bm, bvh, dirs):
    """Point-domain float colour 'Col': ambient occlusion x edge-wear/grime (multiplies the albedo)."""
    import math as m
    from mathutils import Vector
    maxd = 3.0
    layer = bm.verts.layers.float_color.get("Col") or bm.verts.layers.float_color.new("Col")
    for v in bm.verts:
        n = v.normal
        if n.length < 1e-6:
            n = Vector((0, 0, 1))
        org = v.co + n * 0.03
        # frame around n
        a = Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((1, 0, 0))
        t = n.cross(a).normalized()
        b = n.cross(t)
        occ = 0.0
        for dx, dy, dz in dirs:
            d = (t * dx + b * dy + n * dz).normalized()
            hit = bvh.ray_cast(org, d, maxd)
            if hit[0] is not None:
                occ += 1.0 - hit[3] / maxd
        ao = 1.0 - 0.8 * (occ / len(dirs))
        convex = False
        for e in v.link_edges:
            if len(e.link_faces) == 2 and e.calc_face_angle_signed(0.0) > 0.35:
                convex = True
                break
        low = min(1.0, max(0.0, v.co.z / 2.5))
        grime = 0.80 + 0.20 * low
        wear = 1.0 if convex else 0.0
        val = ao * (grime + (1.0 - grime) * wear * 0.85)
        val = max(0.25, min(1.0, val))
        v[layer] = (val, val * 0.99, val * 0.96, 1.0)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--sheet" in argv:
        for k, p in write_sheet().items():
            print("wrote", p, p.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
