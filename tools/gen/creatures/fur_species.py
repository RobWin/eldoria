"""Fur maps for the roe deer, rabbit, wolf and (fur_farm.py) pig, sheep, goat, cow, horse (creatures-roedeer-v1, creatures-rabbit-v1, creatures-wolf-v1).

Blender's bundled Python, own-work procedural maps, DRAFT. Shares the unwrap, rasteriser, noise, PNG writer and
material builder of fur_texture.py (the accepted stag pilot, untouched); every species has its own surface module
(fur_roedeer.py, fur_rabbit.py, fur_wolf.py) with its palette, colour fields and feature masks. Nothing here imports
rabbit.py or wolf.py (they run on import): constants are derived from the source mesh.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/fur_species.py -- --species roedeer|rabbit|wolf|pig|sheep|goat|cow|horse [--render DIR] [--force]

Differences to the stag: the geometry is NOT changed (no thickening; only triangulation, same vertices and
positions), colour is a smooth field of world position (fur zones of the flat materials are spatially smoothed across
parts and components, so no part or component edge shows), and small own-material features (nose, eyes, claws, teeth,
hooves) stay crisp. Writes colour (sRGB), normal (OpenGL tangent) and roughness maps (<= 1024 px), the fur blend and a
provenance/QA JSON next to the maps. Deterministic (hash noise). Not verified in Roblox.
"""
import argparse
import hashlib
import importlib
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import fur_texture as FT  # noqa: E402  (unwrap, noise, rasteriser, PNG; deer import is guarded)

REPO = HERE.parents[2]
UV_LAYER = FT.UV_LAYER
PARTS = ["Torso", "Head", "Tail1", "Tail2", "UpperLeg_FL", "UpperLeg_FR", "UpperLeg_BL", "UpperLeg_BR",
         "LowerLeg_FL", "LowerLeg_FR", "LowerLeg_BL", "LowerLeg_BR"]
iso, aniso, frame, sstep = FT.iso, FT.aniso, FT.frame, FT.sstep
DOWN = np.array([0, 0, -1.0], np.float32)
BACK = np.array([0, 1.0, 0], np.float32)  # every animal faces Blender -Y


# --------------------------------------------------------------------------- mesh tables
def gauss_smooth(pos, w, sigma):
    """Gaussian average of per-vertex values w (N, K) over all vertices by world position (chunked, deterministic)."""
    out = np.zeros_like(w)
    inv = -0.5 / (sigma * sigma)
    for lo in range(0, len(pos), 400):
        d2 = ((pos[lo:lo + 400, None, :] - pos[None]) ** 2).sum(2)
        k = np.exp(d2 * inv).astype(np.float32)
        out[lo:lo + 400] = (k @ w) / np.maximum(k.sum(1, keepdims=True), 1e-9)
    return out


class Tables:
    """Triangulated rest-pose mesh of all parts: positions, normals, per-vertex channel weights, UVs, components."""

    def __init__(self, objs, mod):
        self.part_names = list(objs)
        pos, nrm, part, comp, tri, tri_uv, tri_part, raw, tri_mat = [], [], [], [], [], [], [], [], []
        off = 0
        for pi, (pname, o) in enumerate(objs.items()):
            me = o.data
            nv = len(me.vertices)
            p = np.zeros(nv * 3, np.float32)
            me.vertices.foreach_get("co", p)
            p = p.reshape(-1, 3)
            n = np.zeros(nv * 3, np.float32)
            me.vertices.foreach_get("normal", n)
            polys = np.zeros((len(me.polygons), 3), np.int64)
            me.polygons.foreach_get("vertices", polys.ravel())
            mi = np.zeros(len(me.polygons), np.int64)
            me.polygons.foreach_get("material_index", mi)
            names = [m.name for m in me.materials]
            tri_mat += [names[i] for i in mi]
            cid = FT.components(nv, polys)
            ext = {}
            for c in np.unique(cid):  # extents (sorted, descending) and centroid of each connected component
                m = cid == c
                ext[c] = (np.sort(np.ptp(p[m], axis=0))[::-1], p[m].mean(0))
            ch = np.array([mod.CHANNELS.index(mod.classify(pname, names[mi[f]], *ext[cid[polys[f, 0]]]))
                           for f in range(len(polys))])
            w = np.zeros((nv, len(mod.CHANNELS)), np.float32)
            for k in range(3):
                np.add.at(w, (polys[:, k], ch), 1.0)
            w /= np.maximum(w.sum(1, keepdims=True), 1e-9)
            uv = np.zeros(len(me.loops) * 2, np.float32)
            me.uv_layers[UV_LAYER].uv.foreach_get("vector", uv)
            pos.append(p)
            nrm.append(n.reshape(-1, 3))
            part += [pi] * nv
            comp.append(cid + off)
            raw.append(w)
            tri.append(polys + off)
            tri_uv.append(uv.reshape(-1, 3, 2))
            tri_part += [pi] * len(polys)
            off += nv
        self.pos, self.nrm, self.raw = np.concatenate(pos), np.concatenate(nrm), np.concatenate(raw)
        self.part, self.comp = np.array(part), np.concatenate(comp)
        self.tri, self.tri_uv, self.tri_part = np.concatenate(tri), np.concatenate(tri_uv), np.array(tri_part)
        self.tri_mat = np.array(tri_mat)  # source material name per triangle (optional hook, see fur_wolf.py)
        self.axis = FT.comp_axes(self.pos, self.comp)
        # soft channels are smoothed over world position across parts and components, crisp ones barely
        self.w = np.zeros_like(self.raw)
        for sig in sorted(set(mod.SIGMA.values())):
            cols = [i for i, c in enumerate(mod.CHANNELS) if mod.SIGMA[c] == sig]
            self.w[:, cols] = gauss_smooth(self.pos, self.raw[:, cols], sig) if sig > 0 else self.raw[:, cols]
        self.layout()

    def layout(self):
        lo, hi = self.pos.min(0), self.pos.max(0)
        L = {"lo": lo, "hi": hi}
        for i, n in enumerate(self.part_names):
            m = self.part == i
            L[n] = (self.pos[m].min(0), self.pos[m].max(0))
        self.L = L


def surface(tb, mod, tri_id, bary, valid):
    """Per-texel attributes: position, normal, channel weights, growth direction, tags."""
    t = tri_id[valid]
    b = bary[valid]
    vi = tb.tri[t]
    P = np.einsum("nk,nkc->nc", b, tb.pos[vi])
    N = np.einsum("nk,nkc->nc", b, tb.nrm[vi])
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
    W = np.einsum("nk,nkc->nc", b, tb.w[vi])
    pn = np.array(tb.part_names)[tb.tri_part[t]]
    comp = tb.comp[vi[:, 0]]
    ax, cen = tb.axis[vi[:, 0], :3], tb.axis[vi[:, 0], 3:]
    g = np.zeros_like(P)
    g[pn == "Torso"] = BACK + DOWN * 0.2
    g[np.char.startswith(pn, "UpperLeg") | np.char.startswith(pn, "LowerLeg")] = DOWN
    g[np.char.startswith(pn, "Tail")] = BACK * 0.35 + DOWN
    head = pn == "Head"
    g[head] = BACK + 0.12 * DOWN
    # small components (ears, eyes, ear tips): along their own axis, pointing away from the part centre
    other = np.zeros(len(P), bool)
    for pi, name in enumerate(tb.part_names):
        m = tb.part == pi
        sizes = dict(zip(*np.unique(tb.comp[m], return_counts=True)))
        main = max(sizes, key=sizes.get)
        other |= (pn == name) & (comp != main)
    centre = np.array([(tb.L["Head"][0][i] + tb.L["Head"][1][i]) / 2 for i in range(3)], np.float32)
    sel = other & head
    away = np.sign(((cen[sel] - centre) * ax[sel]).sum(1) + 1e-6)[:, None]
    g[sel] = ax[sel] * away
    if hasattr(mod, "growth"):  # species override (e.g. hanging locks, mane): may return a new (n, 3) growth array
        g = mod.growth(dict(P=P, N=N, W=W, g=g, pn=pn, other=other, L=tb.L, ch=mod.CHANNELS, DOWN=DOWN, BACK=BACK))
    g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-9
    capw = sstep(np.abs((N * g).sum(1)), 0.35, 0.8) * ((pn == "Torso") | np.char.startswith(pn, "Tail"))
    g = g * (1 - capw)[:, None] + DOWN * capw[:, None]
    g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-9
    return dict(P=P, N=N, W=W, g=g, pn=pn, comp=comp, other=other, t=t, L=tb.L, ch=mod.CHANNELS,
                cen=cen, ext=None, mat=tb.tri_mat[t])


# --------------------------------------------------------------------------- fur structure shared by the species
def strands(S, st, tm, lg_mul=1.0, wid_mul=1.0):
    """Multi-scale strand noise (texel units tm in metres): returns clump, strand, fine, fine2, big, mott in 0..1."""
    P = S["P"]
    g = S["g"]
    o = np.zeros_like(P)
    fr_ = (g,) + frame(g) + (o, np.zeros(len(P), np.float32))
    out = {}
    for i, k in enumerate(("clump", "strand", "fine", "fine2")):
        ln, wd = st[k]
        out[k] = aniso(P, fr_, ln * tm * lg_mul, wd * tm * wid_mul, 21 + i)
    out["big"] = iso(P, st["big"], 11)
    out["mott"] = iso(P, st["mott"], 12)
    return out


def modulate(col, nz, st, calm, soft=None):
    """Strand modulation, pale guard tips and dark undercoat (the stag recipe, species gains from st)."""
    c = lambda x, k: 0.5 + (x - 0.5) * k  # noqa: E731
    mod = ((nz["clump"] - 0.5) * 0.28 + (c(nz["strand"], 1.5) - 0.5) * 0.62 + (c(nz["fine"], 1.4) - 0.5) * 0.45
           + (nz["fine2"] - 0.5) * 0.22 + (nz["big"] - 0.5) * 0.30 + (nz["mott"] - 0.5) * 0.18) * st["gain"] * calm
    lum = col.mean(1, keepdims=True)
    col = lum + (col - lum) * (1 - mod[:, None] * 0.3)
    col = col * (1 + mod[:, None])
    tips = sstep(nz["fine"], 0.72, 0.95) * (0.35 + 0.65 * sstep(nz["strand"], 0.4, 0.8)) * calm
    col = col + st["tip"] * tips[:, None] * np.array([0.20, 0.17, 0.12], np.float32)
    under = sstep(1 - nz["strand"], 0.78, 0.97) * st["under"] * calm
    col = col * (1 - under[:, None]) + col * np.array([0.58, 0.54, 0.52], np.float32) * under[:, None]
    if soft is not None:  # pale / soft belly fur: lower contrast
        col = col * (1 - soft[:, None] * 0.18) + lum * soft[:, None] * 0.18
    return col, tips


# --------------------------------------------------------------------------- maps
def build_maps(tb, mod, size):
    tri_id, bary, strict = FT.rasterise(tb, size)
    valid = tri_id >= 0
    overlap = int((strict > 1).sum())
    S = surface(tb, mod, tri_id, bary, valid)
    a3 = 0.5 * np.linalg.norm(np.cross(tb.pos[tb.tri[:, 1]] - tb.pos[tb.tri[:, 0]],
                                       tb.pos[tb.tri[:, 2]] - tb.pos[tb.tri[:, 0]]), axis=1).sum()
    tm = float(math.sqrt(a3 / max(valid.sum(), 1)))  # metres per texel
    S["tm"] = tm
    col, h, rough = mod.fur_maps(S, tm)
    cmap = np.zeros((size, size, 3), np.float32)
    hmap = np.zeros((size, size), np.float32)
    rmap = np.zeros((size, size), np.float32)
    cmap[valid], hmap[valid], rmap[valid] = col, h, rough
    pad = getattr(mod, "PAD", FT.PAD)  # a species with its own PAD asks for a completely filled atlas
    if hasattr(mod, "PAD"):
        empty = int((~FT.dilate(valid, valid, pad)).sum())
        if empty:
            raise SystemExit(f"PAD {pad} leaves {empty} texels unfilled")
    cmap, hmap, rmap = FT.dilate(cmap, valid, pad), FT.dilate(hmap, valid, pad + 1), FT.dilate(rmap, valid, pad)
    dhdu = (np.roll(hmap, -1, 1) - np.roll(hmap, 1, 1)) * 0.5
    dhdv = (np.roll(hmap, -1, 0) - np.roll(hmap, 1, 0)) * 0.5
    nx, ny = -mod.NORMAL_STRENGTH * dhdu, -mod.NORMAL_STRENGTH * dhdv
    nz = np.ones_like(nx)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    nmap = np.stack([nx / ln, ny / ln, nz / ln], -1) * 0.5 + 0.5
    return dict(color=cmap, normal=nmap, roughness=rmap, valid=valid, overlap=overlap, tm=tm, S=S, tri_id=tri_id)


def overlap_tris(tb, size):
    """Triangles whose interior shares a texel centre with another triangle (strict test as in FT.rasterise)."""
    ys, xs = np.mgrid[0:size, 0:size]
    seen, bad = {}, set()
    for t in range(len(tb.tri)):
        uv = tb.tri_uv[t] * size
        x0, x1 = int(max(np.floor(uv[:, 0].min()), 0)), int(min(np.ceil(uv[:, 0].max()), size - 1))
        y0, y1 = int(max(np.floor(uv[:, 1].min()), 0)), int(min(np.ceil(uv[:, 1].max()), size - 1))
        px, py = xs[y0:y1 + 1, x0:x1 + 1] + 0.5, ys[y0:y1 + 1, x0:x1 + 1] + 0.5
        (ax, ay), (bx, by), (cx, cy) = uv
        den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(den) < 1e-12:
            bad.add(t)
            continue
        l0 = ((by - cy) * (px - cx) + (cx - bx) * (py - cy)) / den
        l1 = ((cy - ay) * (px - cx) + (ax - cx) * (py - cy)) / den
        m = (l0 > 1e-4) & (l1 > 1e-4) & (1 - l0 - l1 > 1e-4)
        for yy, xx in zip(*np.nonzero(m)):
            k = (y0 + int(yy), x0 + int(xx))
            if k in seen:
                bad.add(t)
                bad.update(seen[k])
            seen.setdefault(k, []).append(t)
    return bad


def repair_unwrap(objs, tb, size):
    """Thin components (lips, tiny tubes) can collapse into slivers that overlap themselves in the angle-based unwrap:
    re-project just those components (smart project), restore the part's texel density, then pack everything again."""
    import bmesh
    bad = overlap_tris(tb, size)
    if not bad:
        return 0
    comps = {int(tb.comp[tb.tri[t][0]]) for t in bad}
    offs, off = {}, 0
    for pname, o in objs.items():
        offs[pname] = off
        off += len(o.data.polygons)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs.values():
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[FT.ROOT_PART]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    for pname, o in objs.items():
        bm = bmesh.from_edit_mesh(o.data)
        bm.faces.ensure_lookup_table()
        for f in bm.faces:
            if int(tb.comp[tb.tri[offs[pname] + f.index][0]]) in comps:
                f.select_set(True)
        bmesh.update_edit_mesh(o.data)
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    for pname, o in objs.items():
        me = o.data
        uv = np.zeros(len(me.loops) * 2, np.float32)
        me.uv_layers[UV_LAYER].uv.foreach_get("vector", uv)
        uv = uv.reshape(-1, 3, 2)
        base = offs[pname]
        idx = np.arange(len(me.polygons))
        isbad = np.array([int(tb.comp[tb.tri[base + i][0]]) in comps for i in idx])
        a3 = 0.5 * np.linalg.norm(np.cross(tb.pos[tb.tri[base + idx][:, 1]] - tb.pos[tb.tri[base + idx][:, 0]],
                                           tb.pos[tb.tri[base + idx][:, 2]] - tb.pos[tb.tri[base + idx][:, 0]]), axis=1)
        a2 = 0.5 * np.abs((uv[:, 1, 0] - uv[:, 0, 0]) * (uv[:, 2, 1] - uv[:, 0, 1])
                          - (uv[:, 2, 0] - uv[:, 0, 0]) * (uv[:, 1, 1] - uv[:, 0, 1]))
        good = ~isbad & (a3 > 1e-12)
        target = float(np.median(a2[good] / a3[good])) if good.any() else 1.0
        polys = np.zeros((len(me.polygons), 3), np.int64)
        me.polygons.foreach_get("vertices", polys.ravel())
        flat = uv.reshape(-1, 2)
        for isl in FT.uv_islands(me, polys, flat):
            if not isbad[isl[0]]:
                continue
            cur = float(a2[isl].sum() / max(a3[isl].sum(), 1e-12))
            ix = np.concatenate([[3 * f, 3 * f + 1, 3 * f + 2] for f in isl])
            c = (flat[ix].min(0) + flat[ix].max(0)) / 2
            flat[ix] = c + (flat[ix] - c) * float(np.sqrt(target / max(cur, 1e-12)))
        me.uv_layers[UV_LAYER].uv.foreach_set("vector", flat.ravel())
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin_method="SCALED", margin=0.006, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    return len(comps)


def probe(tb, colour_map, size, point, radius):
    """Mean sRGB colour of the colour map at the UV centroids of triangles whose centroid is within radius of point."""
    cen = tb.pos[tb.tri].mean(1)
    near = np.where(np.linalg.norm(cen - np.array(point, np.float32), axis=1) <= radius)[0]
    if not len(near):
        return None, 0
    cols = []
    for t in near:
        u, v = tb.tri_uv[t].mean(0) * size
        cols.append(colour_map[int(np.clip(v, 0, size - 1)), int(np.clip(u, 0, size - 1))])
    return np.mean(cols, 0), len(near)


def triangulate_all(objs):
    for o in objs.values():
        FT.triangulate(o.data)


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="fur_species.py")
    ap.add_argument("--species", required=True, choices=("roedeer", "rabbit", "wolf", "pig", "sheep", "goat", "cow", "horse", "hen", "rooster", "goose"))
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--render", default=None, help="folder for the four-view preview renders")
    ap.add_argument("--src", default=None)
    ap.add_argument("--out-blend", default=None)
    ap.add_argument("--tex", default=None)
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args(argv)
    if args.size > 1024:
        raise SystemExit("maps are limited to 1024 px")
    mod = importlib.import_module("fur_" + args.species)
    rp = lambda x: Path(x) if Path(x).is_absolute() else REPO / x  # noqa: E731
    src = rp(args.src or mod.SRC)
    out_blend = rp(args.out_blend or f"assets/source/{mod.ASSET_ID}-fur.blend")
    tex = rp(args.tex or f"assets/textures/creatures/{mod.ASSET_ID}")
    if out_blend.exists() and not args.force:
        raise SystemExit(f"{out_blend} exists; use --force")
    for what, pth in (("--out-blend", out_blend), ("--tex", tex)):
        if not pth.resolve().is_relative_to(REPO.resolve()):
            raise SystemExit(f"{what} must be inside the repository")
    if "assets" not in tex.resolve().relative_to(REPO.resolve()).parts:
        raise SystemExit("--tex must contain assets/")
    FT.ASSET_ID, FT.MATERIAL = mod.ASSET_ID, mod.MATERIAL
    FT.ROOT_PART = getattr(mod, "ROOT_PART", "Torso")
    FT.PART_DENSITY, FT.LEG_DENSITY = mod.PART_DENSITY, mod.LEG_DENSITY
    bpy.ops.wm.open_mainfile(filepath=str(src))
    objs = {p: bpy.data.objects[mod.PREFIX + p] for p in getattr(mod, "PARTS", PARTS)}
    before = {p: [tuple(v.co) for v in o.data.vertices] for p, o in objs.items()}
    triangulate_all(objs)
    FT.unwrap(objs)
    tb = Tables(objs, mod)
    repaired = repair_unwrap(objs, tb, args.size)
    if repaired:
        tb = Tables(objs, mod)
    m = build_maps(tb, mod, args.size)
    errors = []
    if m["overlap"]:
        errors.append(f"{m['overlap']} texels covered by overlapping UV triangles")
    if (tb.tri_uv < -1e-6).any() or (tb.tri_uv > 1 + 1e-6).any():
        errors.append("UVs outside 0..1")
    for p, o in objs.items():
        if [tuple(v.co) for v in o.data.vertices] != before[p]:
            errors.append(f"{p}: vertex positions changed")
    probes = {}
    for name, (pt, rad) in mod.probes(tb.L, tb).items():
        mean, n = probe(tb, m["color"], args.size, pt, rad)
        probes[name] = {"point": [round(float(x), 4) for x in pt], "faces": int(n),
                        "meanSrgb": None if mean is None else [round(float(x), 3) for x in mean]}
    if hasattr(mod, "material_probes"):  # optional per-material colour check
        probes.update(mod.material_probes(tb, m["color"], args.size))
    errors += mod.expect(probes)
    FT.ASSET_ID = mod.ASSET_ID
    paths = FT.save_maps(m, tex, None)
    rel_tex = str(tex.relative_to(REPO)).replace("\\", "/")
    mat = FT.make_material("../" + rel_tex.split("assets/", 1)[1])
    src_tris = 0
    for part, o in objs.items():
        me = o.data
        me.materials.clear()
        me.materials.append(mat)
        me.polygons.foreach_set("material_index", np.zeros(len(me.polygons), np.int32))
        me.uv_layers.active = me.uv_layers[UV_LAYER]
        src_tris += len(me.polygons)
    FT.scrub()
    bpy.context.scene.render.filepath = "//"
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out_blend), relative_remap=True, compress=True)
    cols = m["color"][m["valid"]]
    report = {
        "assetId": mod.ASSET_ID, "generator": "tools/gen/creatures/fur_species.py + " + f"tools/gen/creatures/fur_{args.species}.py",
        "provenance": getattr(mod, "PROVENANCE", "procedural fur maps, own work (hash noise, no randomness); owner reference "
                      "photos were looked at for colour only, nothing sampled, copied or stored. Project licence "
                      "applies; no third-party rights"),
        "licence": "project licence; no third-party assets, textures or photographs",
        "sizePx": args.size, "uvLayer": UV_LAYER, "material": mod.MATERIAL,
        "sourceBlend": {"path": str(src.relative_to(REPO)).replace("\\", "/"), "sha256": sha(src)},
        "furBlend": {"path": str(out_blend.relative_to(REPO)).replace("\\", "/"), "sha256": sha(out_blend)},
        "maps": {k: {"file": p.name, "sha256": sha(p), "bytes": p.stat().st_size} for k, p in paths.items()},
        "measurements": {"uvOverlapTexels": m["overlap"], "coverage": round(float(m["valid"].mean()), 4),
                         "metresPerTexel": round(m["tm"], 5), "triangles": src_tris,
                         "meanSrgb": [round(float(x), 3) for x in cols.mean(0)],
                         "geometryChanged": False, "unwrapRepairedComponents": repaired, "probes": probes},
        "consumption": mod.CONSUME, "errors": errors}
    out_json = tex / f"{mod.ASSET_ID}_fur-report.json"
    out_json.write_text(json.dumps(report, indent=1), encoding="utf-8")
    print(json.dumps(report["measurements"], indent=1))
    if args.render:
        import fur_render as fr
        fr.render_four_views(bpy.context.scene, list(objs.values()), Path(args.render), mod.ASSET_ID)
    if errors:
        raise SystemExit("fur QA failed: " + "; ".join(errors))
    print("SAVED", out_blend)


if __name__ == "__main__":
    main()
