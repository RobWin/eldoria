"""Distant mountain silhouettes env-peak-a..d (docs/DWARF-KIT.md): eroded ranges for the rim of the 16000 x 16000 map.

Each variant is a height field shaped by an uplift map with several off-centre summits and then cut by an implicit stream-power
erosion with a critical slope, so ridges, spurs and gullies come from drainage and not from cones. The field is simplified to
<= 3000 triangles per mesh; snow, rock, scree and foot colours are vertex colours by height, slope and aspect.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/backdrop_peaks.py -- [--only a,b] [--views]
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402

L = IM.L
LIMIT = 2048.0

# ridges: polylines of (x, y, uplift) in studs, x along the range, y = depth (front, the side facing the map, is -y)
PEAKS = {
    "a": dict(name="Peak Range A", size=(1500, 1000), height=620, seed=11, crit=(1.05, 2.1), snow=0.47,
              ridges=[[(-650, 230, .12), (-510, 260, .50), (-400, 220, .30), (-270, 250, .62), (-170, 220, .55), (-60, 200, 1.35), (60, 240, .62), (150, 230, .50), (270, 190, .98), (390, 230, .42), (490, 210, .56), (650, 240, .12)],
                      [(-60, 200, 1.1), (-140, 40, .62), (-90, -130, .42), (-190, -330, .12)], [(270, 190, .8), (330, 20, .48), (270, -140, .34), (360, -320, .10)],
                      [(-510, 260, .4), (-470, 80, .30), (-540, -90, .10)]],
              text="Broad main range: one dominant off-centre summit, a lower eastern shoulder summit and long front spurs."),
    "b": dict(name="Peak Range B", size=(1340, 860), height=490, seed=29, crit=(1.0, 2.0), snow=0.50,
              ridges=[[(-590, 170, .12), (-460, 210, .45), (-340, 160, 1.0), (-230, 200, .55), (-110, 220, .28), (20, 190, .30), (130, 220, .60), (260, 170, 1.22), (370, 210, .75), (450, 190, .40), (590, 180, .12)],
                      [(-340, 160, .8), (-390, 0, .42), (-300, -130, .30), (-370, -290, .10)], [(260, 170, 1.0), (190, 20, .52), (260, -140, .32), (170, -300, .10)],
                      [(370, 210, .6), (450, 40, .34), (430, -110, .12)]],
              text="Twin massifs of unequal height joined by a low saddle."),
    "c": dict(name="Peak Range C", size=(1240, 860), height=690, seed=47, crit=(1.35, 2.7), snow=0.44,
              ridges=[[(-540, 210, .12), (-420, 180, .42), (-320, 220, .66), (-220, 200, .34), (-110, 170, 1.30), (-20, 210, .60), (70, 220, .42), (190, 170, 1.0), (290, 210, .50), (390, 180, .58), (540, 210, .12)],
                      [(-110, 170, 1.1), (-50, 20, .55), (-110, -140, .36), (-30, -310, .10)], [(190, 170, .85), (260, 10, .42), (210, -150, .14)], [(-320, 220, .5), (-370, 50, .3), (-320, -100, .10)]],
              text="Jagged horn group: two sharp unequal horns, a low gap between them and stepped side teeth."),
    "d": dict(name="Peak Range D", size=(1400, 700), height=290, seed=83, crit=(0.65, 1.35), snow=0.78,
              ridges=[[(-630, 120, .12), (-460, 170, .70), (-350, 140, .45), (-250, 110, .95), (-90, 160, .42), (110, 120, 1.10), (230, 150, .60), (350, 160, .40), (480, 120, .80), (630, 140, .12)],
                      [(110, 120, .9), (60, -30, .5), (120, -220, .15)], [(-250, 110, .7), (-330, -50, .4), (-270, -230, .12)], [(480, 120, .6), (520, -60, .35), (450, -220, .12)]],
              text="Low foothill range for gaps and for the row in front of the high peaks."),
}
CELL = 5.0
COARSE = 13.0     # erosion grid: sets the spacing of the gullies
MESHES = 4
TRIS = 2950


def noise(shape, seed, beta, lo=0):
    """Spectral noise, zero mean, unit variance."""
    rng = np.random.RandomState(seed)
    f = np.fft.rfft2(rng.standard_normal(shape))
    k = np.hypot(np.fft.fftfreq(shape[0])[:, None] * shape[0], np.fft.rfftfreq(shape[1])[None, :] * shape[1])
    k[0, 0] = 1
    f *= k ** (-beta)
    if lo:
        f[k < lo] = 0
    f[0, 0] = 0
    a = np.fft.irfft2(f, shape)
    return (a - a.mean()) / a.std()


def smooth(a, n):
    for _ in range(n):
        q = np.pad(a, 1, mode="edge")
        a = (4 * a + q[:-2, 1:-1] + q[2:, 1:-1] + q[1:-1, :-2] + q[1:-1, 2:]) / 8
    return a


def grid(w, d, cell):
    nx, ny = int(w / cell) + 1, int(d / cell) + 1
    return np.meshgrid((np.arange(nx) - (nx - 1) / 2) * cell, (np.arange(ny) - (ny - 1) / 2) * cell, indexing="ij")


def erode(p):
    """Coarse height field (COARSE studs per cell) in studs."""
    w, d = p["size"]
    X, Y = grid(w, d, COARSE)
    nx, ny = X.shape
    s = p["seed"]
    wx, wy = X + 34 * noise(X.shape, s, 1.9), Y + 34 * noise(X.shape, s + 1, 1.9)
    U, inside = np.zeros_like(X), np.full(X.shape, -1e9)
    for line in p["ridges"]:
        for (x0, y0, u0), (x1, y1, u1) in zip(line, line[1:]):
            dx, dy = x1 - x0, y1 - y0
            t = np.clip(((wx - x0) * dx + (wy - y0) * dy) / (dx * dx + dy * dy), 0, 1)
            dist = np.hypot(wx - x0 - t * dx, wy - y0 - t * dy)
            u = u0 + (u1 - u0) * t
            U = np.maximum(U, u * np.exp(-(dist / (60 + 90 * u)) ** 1.4))
            inside = np.maximum(inside, 70 + p["size"][1] * 0.36 * u - dist)     # valleys between the spurs reach the foot level
    U *= np.clip(1 + 0.22 * noise(X.shape, s + 2, 1.3), 0.4, 1.7)
    edge = 1 - np.maximum(np.abs(wx / (w * 0.475)) ** 4, np.abs(wy / (d * 0.47)) ** 4)
    land = (edge > 0) & (inside > 0) & (np.abs(X) < w / 2 - COARSE) & (np.abs(Y) < d / 2 - COARSE)
    U = np.clip(U, 0.02, None) * np.clip(edge * 3, 0, 1)
    crit = p["crit"][0] + (p["crit"][1] - p["crit"][0]) * np.clip(0.5 + 0.3 * noise(X.shape, s + 3, 1.2), 0, 1)
    n = nx * ny
    rng = np.random.RandomState(s + 5)
    ii = np.arange(n)
    I, J = np.divmod(ii, ny)
    landf, cf = land.ravel(), crit.ravel()
    Uf = U.ravel() * p["height"] / 16
    h = np.where(landf, U.ravel() * p["height"] * 0.35 + 6 * rng.uniform(0, 1, n), 0.0)
    for it in range(110):
        best, rec, rd = np.zeros(n), ii.copy(), np.ones(n) * COARSE
        jit = h + rng.uniform(0, 5.0, n)
        for a, b in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]:
            q = np.clip(I + a, 0, nx - 1) * ny + np.clip(J + b, 0, ny - 1)
            dd = COARSE * math.hypot(a, b)
            sl = np.where(h[q] < h, (h - jit[q]) / dd, 0)
            m = sl > best
            best[m], rec[m], rd[m] = sl[m], q[m], dd
        rec[~landf] = ii[~landf]
        order = np.argsort(h, kind="stable").tolist()
        rl, area = rec.tolist(), [1.0] * n
        for i in reversed(order):
            if rl[i] != i:
                area[rl[i]] += area[i]
        k = (0.085 * np.array(area) ** 0.5 * COARSE / rd).tolist()
        out = np.where(landf, h + Uf, 0.0).tolist()
        mx = (cf * rd).tolist()
        for i in order:
            r = rl[i]
            if r != i:
                v = (out[i] + k[i] * out[r]) / (1 + k[i])
                out[i] = min(v, out[r] + mx[i])
        h = np.array(out)
        if it % 4 == 3:      # a little creep rounds single-cell needles
            h = np.where(landf, 0.82 * h + 0.18 * smooth(h.reshape(nx, ny), 1).ravel(), 0)
    print("raw height", round(h.max()), "target", p["height"])
    return h.reshape(nx, ny)


def field(p):
    w, d = p["size"]
    c = erode(p)
    X, Y = grid(w, d, CELL)
    s = p["seed"]
    # bicubic-like lift to the fine grid
    fx = np.clip(X / COARSE + (c.shape[0] - 1) / 2, 0, c.shape[0] - 1.001)
    fy = np.clip(Y / COARSE + (c.shape[1] - 1) / 2, 0, c.shape[1] - 1.001)
    i, j = fx.astype(int), fy.astype(int)
    u, v = fx - i, fy - j
    H = (c[i, j] * (1 - u) + c[i + 1, j] * u) * (1 - v) + (c[i, j + 1] * (1 - u) + c[i + 1, j + 1] * u) * v
    H = H * p["height"] / H.max()
    # debris and foot-hill apron: a wide low skirt that fills the valley mouths
    base = np.clip(H, 0, p["height"] * 0.30)
    apron = smooth(base, 420)
    rim = np.clip(np.minimum((w / 2 - np.abs(X)) / 90, (d / 2 - np.abs(Y)) / 90), 0, 1)
    H = np.maximum(H, (apron * 1.05 + 5 * noise(X.shape, s + 8, 1.4)) * rim)
    rel = np.clip(H / p["height"], 0, 1)
    strat = H + 0.16 * X + 0.08 * Y + 16 * noise(X.shape, s + 6, 1.3)
    H = H + p["height"] * 0.009 * np.sin(2 * np.pi * strat / 58.0) * np.clip(rel * 3 - 0.35, 0, 1)
    H += p["height"] * 0.005 * noise(X.shape, s + 7, 0.8, lo=10) * np.clip(rel * 2.5 - 0.2, 0, 1)
    land = H > 0.8
    H = np.where(land, H, 0)
    H *= p["height"] / H.max()
    return X, Y, H, land


def colours(p, X, Y, H):
    """(rgb per vertex cell, linear) by height, slope, aspect and curvature."""
    s = p["seed"]
    gx, gy = np.gradient(H, CELL)
    slope = np.hypot(gx, gy)
    rel = H / p["height"]
    blur = H.copy()
    for _ in range(26):
        q = np.pad(blur, 1, mode="edge")
        blur = (q[:-2, 1:-1] + q[2:, 1:-1] + q[1:-1, :-2] + q[1:-1, 2:]) / 4
    cav = np.clip((H - blur) / 16.0, -1, 1)
    n1, n2 = noise(H.shape, s + 20, 1.1), noise(H.shape, s + 21, 0.7)
    dark, light, warm = np.array([.060, .066, .078]), np.array([.170, .174, .184]), np.array([.150, .132, .112])
    scree, foot = np.array([.165, .157, .145]), np.array([.040, .056, .036])
    t = np.clip(0.45 + 0.22 * n1 + 0.45 * cav, 0, 1)[..., None]
    rock = dark + (light - dark) * t
    band = np.clip(np.sin(2 * np.pi * (H + 0.16 * X + 0.08 * Y + 16 * noise(H.shape, s + 6, 1.3)) / 92.0) * 1.4, 0, 1)[..., None]
    rock = rock + (warm - rock) * band * 0.45
    k = np.clip((0.95 - slope) * 2.2, 0, 1) * np.clip((0.52 - rel) * 4, 0, 1)
    col = rock + (scree - rock) * k[..., None]
    k = np.clip((0.24 + 0.05 * n1 - rel) * 9, 0, 1) * np.clip((1.05 - slope) * 3, 0, 1)
    col = col + (foot * (1 + 0.16 * n2[..., None]) - col) * k[..., None]
    snow_line = p["snow"] + 0.055 * n1 + 0.03 * n2 - 0.05 * np.clip(gy, -1, 1)
    g0, g1 = np.gradient(smooth(H, 10), CELL)
    broad = np.hypot(g0, g1)              # slope of the face, not of its bumps: snow lies in connected fields
    hold = np.clip((p["crit"][1] * 0.98 - 0.65 * broad - 0.35 * slope + np.clip(rel - p["snow"], 0, 1) * 0.9 - 0.45 * cav) * 2.4, 0, 1)
    snow = np.clip((rel - snow_line) * 11, 0, 1) * hold
    # couloirs keep snow far below the line
    gully = np.clip((-cav - 0.30) * 4, 0, 1) * np.clip((rel - snow_line + 0.20) * 8, 0, 1) * 0.9
    snow = np.maximum(snow, gully)
    return col, snow, np.clip(0.86 + 0.34 * np.minimum(cav, 0.25), 0.5, 1)


def material():
    m = bpy.data.materials.get("Eldoria | peak vertex colour")
    if m:
        return m
    m = bpy.data.materials.new("Eldoria | peak vertex colour")
    m.use_nodes = True
    nt = m.node_tree
    p = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    c = nt.nodes.new("ShaderNodeVertexColor")
    c.layer_name = "Col"
    nt.links.new(c.outputs["Color"], p.inputs["Base Color"])
    p.inputs["Roughness"].default_value = 0.92
    m.diffuse_color = (0.3, 0.3, 0.32, 1)
    return m


def build(key):
    p = PEAKS[key]
    X, Y, H, land = field(p)
    col, snow, shade = colours(p, X, Y, H)
    nx, ny = H.shape
    b = L.Build(f"env-peak-{key}", p["name"], MESHES * 3000, xy_tol=p["size"][0] * IM.STUD,
                props={"eldoria_world": "ironpeak", "eldoria_solid": False})
    # keep the land plus one ring of ground-level cells
    keep = land & (H > 0.8)
    q = np.pad(keep, 1)
    ring = keep | q[:-2, 1:-1] | q[2:, 1:-1] | q[1:-1, :-2] | q[1:-1, 2:]
    idx = -np.ones(H.shape, int)
    idx[ring] = np.arange(ring.sum())
    Z = np.where(keep, H, 0.0)
    rng = np.random.RandomState(p["seed"] + 9)
    jx, jy = rng.uniform(-1.4, 1.4, H.shape), rng.uniform(-1.4, 1.4, H.shape)
    verts = np.stack([(X + jx)[ring], (Y + jy)[ring], Z[ring]], 1)
    faces = []
    for i in range(nx - 1):
        for j in range(ny - 1):
            a, c, d, e = idx[i, j], idx[i + 1, j], idx[i + 1, j + 1], idx[i, j + 1]
            if min(a, c, d, e) < 0:
                continue
            if abs(Z[i, j] - Z[i + 1, j + 1]) < abs(Z[i + 1, j] - Z[i, j + 1]):
                faces += [(a, c, d), (a, d, e)]
            else:
                faces += [(a, c, e), (c, d, e)]
    me = bpy.data.meshes.new("field")
    me.from_pydata(verts.tolist(), [], faces)
    o = bpy.data.objects.new("field", me)
    bpy.context.scene.collection.objects.link(o)
    # weight: spend triangles on the front and the crest, not on the far side
    vg = o.vertex_groups.new(name="w")
    fy, fz = verts[:, 1], verts[:, 2] / p["height"]
    wgt = np.clip(0.35 + 0.55 * fz + 0.35 * (fy < 60), 0.05, 1)
    for i, v in enumerate(wgt.tolist()):
        vg.add([i], v, "REPLACE")
    mod = o.modifiers.new("d", "DECIMATE")
    mod.ratio = MESHES * TRIS / len(faces)
    mod.vertex_group, mod.vertex_group_factor = "w", 0.6
    dg = bpy.context.evaluated_depsgraph_get()
    low = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)
    bm = bmesh.new()
    bm.from_mesh(low)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    for v in bm.verts:
        v.co.z = max(v.co.z, 0.0)
    bmesh.ops.dissolve_degenerate(bm, dist=0.05, edges=bm.edges)
    for _ in range(4):                       # simplification can leave folded slivers: drop the smallest face of such an edge
        bad = {min(e.link_faces, key=lambda f: f.calc_area()) for e in bm.edges if len(e.link_faces) > 2}
        bad |= {f for f in bm.faces if f.calc_area() < 1e-4}
        if bad:
            bmesh.ops.delete(bm, geom=list(bad), context="FACES")
    isl = sorted(L.C._islands(bm), key=len)  # apron crumbs beside the massif
    if len(isl) > 1:
        bmesh.ops.delete(bm, geom=[f for i in isl[:-1] for f in i], context="FACES")
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context="EDGES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()
    if sum(f.normal.z for f in bm.faces) < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.normal_update()

    def at(A, x, y):
        i = min(nx - 1, max(0, round(x / CELL + (nx - 1) / 2)))
        j = min(ny - 1, max(0, round(y / CELL + (ny - 1) / 2)))
        return A[i, j]
    lay = bm.loops.layers.float_color.new("Col")
    white = Vector((0.80, 0.85, 0.92))
    for f in bm.faces:
        c = f.calc_center_median()
        pts = [c] + [c.lerp(v.co, 0.6) for v in f.verts]
        sn = sum(at(snow, q.x, q.y) for q in pts) / len(pts)
        sn = 1.0 if sn > 0.52 else 0.45 * sn      # crisp edge, never a white-grey smear over a whole face
        for l in f.loops:
            q = l.vert.co.lerp(c, 0.15)
            base = Vector(at(col, q.x, q.y)) * float(at(shade, q.x, q.y))
            v = base.lerp(white * (0.90 + 0.10 * float(at(shade, q.x, q.y))), sn)
            l[lay] = (v.x, v.y, v.z, 1)
    order = sorted(bm.faces, key=lambda f: f.calc_center_median().x)
    chunk = math.ceil(len(order) / MESHES)
    mat = material()
    for m in range(MESHES):
        part = set(f.index for f in order[m * chunk:(m + 1) * chunk])
        bm.faces.ensure_lookup_table()
        nb = bm.copy()
        nb.faces.ensure_lookup_table()
        bmesh.ops.delete(nb, geom=[f for f in nb.faces if f.index not in part], context="FACES")
        nb.transform(Matrix.Scale(IM.STUD, 4))
        me = bpy.data.meshes.new(f"part {m + 1}")
        nb.to_mesh(me)
        nb.free()
        me.materials.append(mat)
        me.shade_flat()
        ob = bpy.data.objects.new(f"part {m + 1}", me)
        b.a.collection.objects.link(ob)
        ob.parent = b.a.root
        ob.matrix_parent_inverse = Matrix.Identity(4)
        b.a.objects.append(ob)
        b.module(f"part {m + 1}", [ob], (0, 0, 0), (0, 0, 0), "backdrop", "slice along x; all slices share the asset pivot")
    bm.free()
    L.STREAM_LIMIT_STUDS = LIMIT
    L.finalize(b, {
        "generator": "tools/gen/backdrop_peaks.py", "max_triangles": MESHES * 3000,
        "description": f"Distant mountain silhouette, not walkable. {p['text']}",
        "pivot": "ground centre of the footprint; ground plane at z = 0, sink about 15 studs into the terrain",
        "notes": "Backdrop only: Anchored, CanCollide, CanQuery and CanTouch off. Front (-Y) carries the spurs and faces the map.",
    }, previews=False, replace=True, trim=False)
    import json
    sp = IM.REPO / "assets/specs" / f"env-peak-{key}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    for m in spec["modules"]:
        m.pop("cell_origin_m"), m.pop("cell_modules")
    spec["budgetBasis"] = f"3000 per mesh x {MESHES} meshes"
    spec["streaming"] = f"backdrop: extents checked against the Roblox mesh limit of {int(LIMIT)} studs; set the model to Persistent, otherwise it streams out"
    spec["textures"] = {"sheet": None, "vertexColour": "Col (corner domain, linear) carries rock, scree, snow and occlusion; "
                        "no SurfaceAppearance: MeshPart.Color must be white (255, 255, 255)", "studioStatus": "GLB not imported or uploaded"}
    spec["collisionSpec"] = {"farLod": True, "proxies": [], "nonCollidable": ["WHOLE MODEL: CanCollide = false, CanQuery = false, CanTouch = false"]}
    spec["collision"]["note"] = "none by design: distant silhouette outside the playable area"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def views(key):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    IM.cycles(s, 1200, 600, 48)
    IM.sky(s, sun_dir=(-0.75, -0.55, 0.6))
    IM.instance(f"env-peak-{key}", [Matrix.Identity(4)])
    w, h = PEAKS[key]["size"][0], PEAKS[key]["height"]
    c, w = Vector((0, 0, h * 0.42)), max(w, h * 2.1)
    for name, d in (("front", (0, -1, 0.05)), ("side", (1, 0, 0.05)), ("back", (0, 1, 0.05)), ("three-quarter", (0.8, -1, 0.35))):
        IM.shoot(s, IM.REPO / "assets/previews" / f"env-peak-{key}" / f"{name}.png", c + Vector(d).normalized() * w * 1.75, c, 50)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    keys = argv[argv.index("--only") + 1].split(",") if "--only" in argv else sorted(PEAKS)
    for k in keys:
        build(k)
        if "--views" in argv:
            views(k)
