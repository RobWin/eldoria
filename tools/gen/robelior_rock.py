"""RobelioR stylized low-poly rock kit for mountains and volcanoes, ENV-601..ENV-691 (Blender headless).

  mise exec -- blender --background --factory-startup --disable-autoexec \
    --python tools/gen/robelior_rock.py -- [--replace] [--previews] [--no-glb]

Writes assets/source/eldoria-robelior-rock-kit.blend, assets/specs/robelior-rock-kit.json, one catalog
sidecar per module (empty ids = built, not uploaded) and, git-ignored, GLB exports at stud scale
(assets/export/robelior-rock-kit/), collision/LOD proxies and a build report (assets/reports/).

Pattern after tools/gen/gv_lib.py: geometry is authored in studs here (one number = 1 stud = 0.28 m) and
converted to metres when the mesh object is created. The saved .blend is therefore in METRES like the other
kit files (tools/gen/validate_kit.py, tools/model-catalog.mjs kit adapter need 1 unit = 1 m); the GLB exports
are scaled by 1/0.28 so that 1 GLB unit = 1 stud. This differs from gv_lib (which saves the .blend at stud
scale) on purpose and is recorded in the spec.

Scale decision (docs/maps/ROBELIOR-MOUNTAINS-PLAN.md): 1 unit on the concept sheets = 4 studs, grid 16 studs.
Look: chunky faceted rounded-edge rock chunks (convex hull of jittered box points, chamfer cuts, bevel,
flat shading, per-face vertex colours from the facet normal), grass caps with overhang, heavy timber,
basalt with glowing seams, crystals. Colour travels as vertex colours (one material per mesh); glowing parts
are separate meshes with the _Neon suffix. The sheets themselves are private style references only,
nothing is traced, copied or embedded.
"""
from __future__ import annotations

import hashlib
import json
import math
import random
import struct
import sys
import zlib
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
KIT = "robelior-rock-kit"
BLEND_NAME = "eldoria-robelior-rock-kit.blend"
S = C.STUD                  # 0.28 m per stud
K = 1.0 / S
STREAM_LIMIT = 64.0
TRI_LIMIT_MESH = 3000
LIGHT = Vector((-0.45, -0.55, 0.70)).normalized()   # direction towards the sun, matches the preview sun

# ------------------------------------------------------------------ palettes (sRGB hex)
ROCK = {"dark": "#363D4B", "mid": "#656F7E", "light": "#A0A9B6"}   # darker neutral blue-grey (hard masonry look)
BASALT = {"dark": "#15161A", "mid": "#2C2E35", "light": "#565965"}   # charcoal, no purple/maroon tint
SNOW = {"dark": "#AEBFD6", "mid": "#E2EBF5", "light": "#FFFFFF"}
WOOD = {"dark": "#3E2413", "mid": "#7B4A25", "light": "#AC6B3A"}
GRASS_TOP = ["#5FAE27", "#79C436", "#8FD644"]
GRASS_SIDE = {"dark": "#3E8520", "mid": "#58A82A", "light": "#78C23A"}
SOIL = {"dark": "#3B2916", "mid": "#5E4128", "light": "#7A5836"}
WATER = {"dark": "#1F78C8", "mid": "#3FA6EA", "light": "#9BDBFA"}
FOAM = {"dark": "#B9DCF0", "mid": "#E3F4FC", "light": "#FFFFFF"}
LAVA = {"dark": "#D9380B", "mid": "#FF7A14", "light": "#FFD23A"}
CRYSTAL = {"dark": "#6A0B1E", "mid": "#C4162F", "light": "#FF4458"}
LANTERN = {"dark": "#E58A2A", "mid": "#FFB349", "light": "#FFE29A"}
PINE = {"dark": "#1F4A2A", "mid": "#2F6B33", "light": "#4C9040"}


def _lin(hexs):
    return C.rgb(hexs)


def _srgb(hexs):
    h = hexs.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def ramp(pal, lum):
    d, m, l = _srgb(pal["dark"]), _srgb(pal["mid"]), _srgb(pal["light"])
    lum = max(0.0, min(1.0, lum))
    return mix(d, m, lum * 2) if lum < 0.5 else mix(m, l, (lum - 0.5) * 2)


def facet_colfn(pal, rng, contrast=1.45, top_boost=0.10, noise=0.07, dark_if=None, dark_k=0.5, cut_normals=(), warm_cut=False):
    """Per-face sRGB colour from the facet normal (baked sun light) + per-face noise."""
    def f(n, c):
        for cn in cut_normals:
            if abs(n.dot(cn)) > 0.97:
                dk = ramp(pal, 0.05)
                if warm_cut:
                    return tuple(v * 0.7 for v in dk)
                return tuple(v * 0.35 for v in dk)
        lum = 0.5 + 0.5 * n.dot(LIGHT)
        lum = (lum - 0.5) * contrast + 0.5
        if n.z > 0.6:
            lum += top_boost
        lum += rng.uniform(-noise, noise)
        col = ramp(pal, lum)
        if dark_if is not None and dark_if(c):
            col = mix(tuple(v * dark_k for v in col), (0.5, 0.28, 0.1), 0.2)
        return col
    return f


def grass_colfn(rng):
    tops = [_srgb(h) for h in GRASS_TOP]

    def f(n, c):
        if n.z > 0.45:
            col = rng.choice(tops)
            return mix(col, (1, 1, 0.7), 0.04 * rng.random())
        if n.z < -0.3:
            return _srgb(SOIL["dark"])
        lum = 0.4 + 0.45 * (0.5 + 0.5 * n.dot(LIGHT)) + rng.uniform(-0.06, 0.06)
        return ramp(GRASS_SIDE, lum)
    return f


# ------------------------------------------------------------------ mesh accumulation
def _canon(v):
    """Rounded coordinates as a sort key (stable between runs)."""
    return (round(v[0], 3) + 0.0, round(v[1], 3) + 0.0, round(v[2], 3) + 0.0)


class Part:
    """Triangles with shared vertices inside each chunk and one sRGB colour per triangle."""

    def __init__(self):
        self.V, self.T, self.col = [], [], []
        self.chunks = []        # (tri start, tri end, vert start, vert end): closed shells, split points

    def add_bm(self, bm, colfn):
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.04)
        bmesh.ops.dissolve_degenerate(bm, dist=0.03, edges=bm.edges)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if not bm.faces or any(len(e.link_faces) != 2 for e in bm.edges) or bm.calc_volume(signed=True) < 0.2:   # degenerate chunk: skip, never emit open shells
            bm.free()
            self.skipped = getattr(self, "skipped", 0) + 1
            return
        bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
        # canonical order: bmesh hull/dissolve ordering is not stable between runs, and colfn draws random values per face
        verts = sorted(bm.verts, key=lambda v: _canon(v.co))
        for i, v in enumerate(verts):
            v.index = i
        faces = sorted(bm.faces, key=lambda f: _canon(f.calc_center_median()) + _canon(f.normal))
        base, t0 = len(self.V), len(self.T)
        self.V += [v.co.copy() for v in verts]
        for f in faces:
            idx = [v.index for v in f.verts]
            k = idx.index(min(idx))
            idx = idx[k:] + idx[:k]          # rotate so the lowest vertex leads (winding kept)
            self.T.append(tuple(base + i for i in idx))
            self.col.append(colfn(f.normal.copy(), f.calc_center_median()))
        self.chunks.append((t0, len(self.T), base, len(self.V)))
        bm.free()

    def split(self, maxt):
        """Split at shell boundaries so that every piece has at most maxt triangles."""
        if len(self.T) <= maxt:
            return [self]
        out, cur = [], Part()
        for t0, t1, v0, v1 in self.chunks:
            if cur.T and len(cur.T) + (t1 - t0) > maxt:
                out.append(cur)
                cur = Part()
            base = len(cur.V)
            ct0 = len(cur.T)
            cur.V += self.V[v0:v1]
            cur.T += [tuple(i - v0 + base for i in t) for t in self.T[t0:t1]]
            cur.col += self.col[t0:t1]
            cur.chunks.append((ct0, len(cur.T), base, len(cur.V)))
        out.append(cur)
        return out

    def count(self):
        return len(self.T)

    def shift(self, d):
        self.V = [v + d for v in self.V]

    def bbox(self):
        if not self.V:
            return None
        return (Vector([min(v[i] for v in self.V) for i in range(3)]),
                Vector([max(v[i] for v in self.V) for i in range(3)]))


def hull_bm(points):
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in points]
    bmesh.ops.convex_hull(bm, input=vs)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(4.0), use_dissolve_boundaries=False,
                             verts=list(bm.verts), edges=list(bm.edges))
    return bm


def bevel_bm(bm, width, segments=1):
    if width <= 0:
        return
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_length() > 2.6 * width
             and e.calc_face_angle(0.0) > math.radians(18)]
    if edges:
        try:
            bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type="OFFSET", segments=segments,
                            profile=0.5, affect="EDGES", clamp_overlap=True)
        except Exception:  # keep the unbevelled hull
            pass


def poke_big(bm, rng, size, amount=0.05, min_area=0.035):
    """Raise a shallow pyramid on every large face: more facets, more light/dark variety (hand-faceted look)."""
    ref = (size[0] * size[1] * size[2]) ** (2.0 / 3.0)
    big = [f for f in bm.faces if f.calc_area() > min_area * ref and len(f.verts) >= 3]
    if not big:
        return
    res = bmesh.ops.poke(bm, faces=big, offset=0.0, center_mode="MEAN", use_relative_offset=False)
    for v in sorted(res["verts"], key=lambda v: _canon(v.co)):
        n = Vector()
        for f in v.link_faces:
            n += f.normal
        if n.length > 1e-6:
            a = max(f.calc_area() for f in v.link_faces)
            v.co += n.normalized() * rng.uniform(-0.6, 1.0) * amount * math.sqrt(a * len(v.link_faces) / 1.0)


def add_veins(bm, rng, glow, prob, minlen, w=0.22, h=0.07):
    """Glowing lava seams along a share of the long edges of a rock chunk (separate _Neon mesh)."""
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_length() >= minlen]
    edges.sort(key=lambda e: _canon(e.verts[0].co + e.verts[1].co))
    rng.shuffle(edges)
    for e in edges[:max(1, int(len(edges) * prob))][:4]:
        p0, p1 = e.verts[0].co.copy(), e.verts[1].co.copy()
        n = (e.link_faces[0].normal + e.link_faces[1].normal).normalized()
        d = (p1 - p0).normalized()
        a, b = p0 + d * 0.5, p1 - d * 0.5
        sd = d.cross(n).normalized() * w
        pts = [a - n * 0.5 + sd, a - n * 0.5 - sd, b - n * 0.5 + sd, b - n * 0.5 - sd,
               a + n * h + sd * 0.4, a + n * h - sd * 0.4, b + n * h + sd * 0.4, b + n * h - sd * 0.4]
        glow.add_bm(hull_bm(pts), lava_colfn(rng))


def chunk_points(rng, size, jag=0.12, cuts=3, bulge=0.07, taper=0.0, flat_bottom=True):
    """Jittered box corners, edge midpoints and face centres pushed out, then planar chamfer cuts.
    Local frame: centred on x/y, bottom at z=0."""
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    half = (hx, hy, hz)
    J = rng.uniform
    pts = []
    for ix in (-1, 1):
        for iy in (-1, 1):
            for iz in (-1, 1):
                p = Vector((ix * hx, iy * hy, iz * hz))
                if iz > 0 and taper:
                    p.x *= 1 - taper
                    p.y *= 1 - taper
                p += Vector((J(-jag, jag) * size[0], J(-jag, jag) * size[1], J(-jag, jag) * size[2]))
                pts.append(p)
    for a in range(3):
        b, c = [i for i in range(3) if i != a]
        for sb in (-1, 1):
            for sc in (-1, 1):
                p = Vector((0, 0, 0))
                p[b], p[c] = sb * half[b] * (1 + bulge * J(0.2, 1.0)), sc * half[c] * (1 + bulge * J(0.2, 1.0))
                p[a] = J(-0.3, 0.3) * size[a]
                pts.append(p)
    for a in range(3):
        for s in (-1, 1):
            p = Vector((J(-0.2, 0.2) * size[0], J(-0.2, 0.2) * size[1], J(-0.2, 0.2) * size[2]))
            p[a] = s * half[a] * (1 + bulge * J(0.3, 1.3))
            pts.append(p)
    for _ in range(cuts):
        corner = Vector((rng.choice((-1, 1)), rng.choice((-1, 1)), rng.choice((-1, 1))))
        n = (corner + Vector((J(-0.35, 0.35), J(-0.35, 0.35), J(-0.35, 0.35)))).normalized()
        dmax = max(n.dot(p) for p in pts)
        d = dmax * J(0.70, 0.88)
        for p in pts:
            ex = n.dot(p) - d
            if ex > 0:
                p -= n * ex
    if flat_bottom:
        for p in pts:
            p.z = max(p.z, -hz)
    return [p + Vector((0, 0, hz)) for p in pts]


def place_points(pts, loc, rot):
    m = Matrix.Translation(Vector(loc)) @ Euler([math.radians(r) for r in rot], "XYZ").to_matrix().to_4x4()
    return [m @ p for p in pts]


def auto_bevel(size):
    return max(0.3, min(1.3, 0.075 * min(size)))


def R(P, rng, size, loc, rot=(0, 0, 0), pal=ROCK, jag=0.12, cuts=3, bevel=None, taper=0.0, clamp=None,
      colfn=None, bulge=0.07, segments=1, dark_if=None, poke=True, glow=None, vein_p=0.0):
    """Rock chunk. loc = bottom centre. clamp(p) projects world points into an allowed region."""
    hard = pal is ROCK
    if hard:                       # stacked-masonry look: nearly cubic blocks, few chamfers, no poke
        jag, cuts, poke, bulge = jag * 0.45, min(cuts, 1), False, bulge * 0.4
    pts = place_points(chunk_points(rng, size, jag, cuts, bulge, taper), loc, rot)
    if clamp:
        pts = [clamp(p) for p in pts]
    bm = hull_bm(pts)
    bevel_bm(bm, auto_bevel(size) if bevel is None else bevel, segments)
    if glow is not None and vein_p > 0:
        add_veins(bm, rng, glow, vein_p, 0.28 * min(size))
    if poke:
        poke_big(bm, rng, size)
    P.add_bm(bm, colfn or facet_colfn(pal, rng, dark_if=dark_if, noise=0.13 if hard else 0.07))


def split_pts(pts, n, g):
    """Cut a point cloud by the plane n.p = 0 with a gap g: returns (side A, side B, core)."""
    def clampc(p, lo, hi):
        t = n.dot(p)
        return p + n * (max(lo, min(hi, t)) - t)
    a = [p if n.dot(p) <= -g / 2 else clampc(p, -1e9, -g / 2) for p in pts]
    b = [p if n.dot(p) >= g / 2 else clampc(p, g / 2, 1e9) for p in pts]
    core = [clampc(p, -g / 2 + 0.05, g / 2 - 0.05) for p in pts]
    return a, b, core


def RS(P, rng, size, loc, rot=(0, 0, 0), pal=BASALT, splits=2, gap=1.0, glow=None, jag=0.1, cuts=3,
       clamp=None, bevel=None, taper=0.0, dark_if=None, vein_p=0.0):
    """Rock chunk split by `splits` near-vertical planes. Gaps show dark cut faces, or, with glow=Part, a
    glowing core (lava seam) of the same outline."""
    hard = pal is ROCK
    if hard:
        jag, cuts = jag * 0.45, min(cuts, 1)
    base = place_points(chunk_points(rng, size, jag, cuts, 0.07, taper), loc, rot)
    centre = sum(base, Vector()) / len(base)
    pieces, cores, normals = [base], [], []
    for _ in range(splits):
        ang = rng.uniform(0, math.pi)
        n = Vector((math.cos(ang), math.sin(ang), rng.uniform(-0.25, 0.25))).normalized()
        d = n.dot(centre) + rng.uniform(-0.12, 0.12) * size[0]
        normals.append(n)
        nxt = []
        for pc in pieces:
            sh = [p - n * d for p in pc]          # plane through the origin after the shift
            a, b, core = split_pts(sh, n, gap)
            nxt += [[p + n * d for p in a], [p + n * d for p in b]]
            if glow is not None:
                cores.append([p + n * d for p in core])
        pieces = nxt
    cf = lambda: facet_colfn(pal, rng, dark_if=dark_if, cut_normals=normals, warm_cut=glow is not None)  # noqa: E731
    for pc in pieces:
        pc = [clamp(p) for p in pc] if clamp else pc
        try:
            bm = hull_bm(pc)
        except Exception:
            continue
        bevel_bm(bm, auto_bevel(size) if bevel is None else bevel)
        if glow is not None and vein_p > 0:
            add_veins(bm, rng, glow, vein_p, 0.28 * min(size))
        if not hard:
            poke_big(bm, rng, size)
        P.add_bm(bm, cf())
    if glow is not None:
        for cp in cores:
            ctr = sum(cp, Vector()) / len(cp)
            cp = [ctr + (p - ctr) * 0.97 for p in cp]
            bm = hull_bm(cp)
            glow.add_bm(bm, lava_colfn(rng))


def lava_colfn(rng):
    def f(n, c):
        t = rng.random()
        if n.z > 0.5:
            return mix(_srgb(LAVA["mid"]), _srgb(LAVA["light"]), 0.55 * t * t)
        return mix(_srgb(LAVA["dark"]), _srgb(LAVA["mid"]), t)
    return f


def crystal_colfn(rng):
    def f(n, c):
        lum = 0.5 + 0.5 * n.dot(LIGHT)
        lum = (lum - 0.5) * 1.6 + 0.42 + rng.uniform(-0.08, 0.08)
        return ramp(CRYSTAL, lum)
    return f


def cap(P, rng, w, d, loc, th=2.2, over=0.9, soil=1.2, rot=0.0, bevel=0.4, jag=0.025, tufts=0, pebbles=0,
        tuft_scale=1.0, clamp=None):
    """Grass cap with overhang over a thin soil layer. loc = bottom centre of the soil layer."""
    x, y, z = loc
    R(P, rng, (w - 2 * over, d - 2 * over, soil + 0.8), (x, y, z), (0, 0, rot), pal=SOIL, jag=0.02, cuts=0,
      bevel=0.25, colfn=facet_colfn(SOIL, rng, contrast=1.1, noise=0.05), bulge=0.02, clamp=clamp)
    R(P, rng, (w, d, th), (x, y, z + soil), (0, 0, rot), jag=jag, cuts=1, bevel=bevel, colfn=grass_colfn(rng),
      bulge=0.02, clamp=clamp)
    top = z + soil + th
    for _ in range(tufts):
        tx = x + rng.uniform(-0.45, 0.45) * w
        ty = y + rng.uniform(-0.45, 0.45) * d
        tuft(P, rng, tx, ty, top - 0.2, rng.uniform(0.8, 1.3) * tuft_scale)
    for _ in range(pebbles):
        s = rng.uniform(1.2, 2.4)
        R(P, rng, (s * 1.2, s, s * 0.8), (x + rng.uniform(-0.4, 0.4) * w, y + rng.uniform(-0.4, 0.4) * d, top - 0.3),
          (0, 0, rng.uniform(0, 360)), jag=0.15, cuts=2, bevel=0.2)
    return top


def tuft(P, rng, x, y, z, s=1.0):
    cols = [_srgb("#4E9E24"), _srgb("#74C233"), _srgb("#9BDD4A")]
    for _ in range(rng.randint(3, 5)):
        ox, oy = rng.uniform(-0.7, 0.7) * s, rng.uniform(-0.7, 0.7) * s
        h = rng.uniform(1.5, 2.8) * s
        lean = Vector((rng.uniform(-0.8, 0.8), rng.uniform(-0.8, 0.8), 0)) * s
        r = 0.34 * s
        a = rng.uniform(0, math.tau)
        base = [Vector((x + ox + r * math.cos(a + k * 2.094), y + oy + r * math.sin(a + k * 2.094), z)) for k in range(3)]
        apex = Vector((x + ox, y + oy, z + h)) + lean
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in base] + [bm.verts.new(apex)]
        for tri in ((0, 2, 1), (0, 1, 3), (1, 2, 3), (2, 0, 3)):
            bm.faces.new([vs[i] for i in tri])
        P.add_bm(bm, lambda n, c: mix(cols[0], cols[2], max(0.0, min(1.0, (c.z - z) / (2.4 * s)))) if n.z > -0.9 else cols[0])


def pebbles(P, rng, n, area, z, pal=ROCK, smin=1.2, smax=2.6):
    for _ in range(n):
        s = rng.uniform(smin, smax)
        R(P, rng, (s * 1.2, s, s * 0.75), (rng.uniform(area[0], area[1]), rng.uniform(area[2], area[3]), z - 0.2),
          (0, 0, rng.uniform(0, 360)), pal=pal, jag=0.16, cuts=2, bevel=0.2)


def timber(P, rng, p0, p1, w, h, jit=0.05, bevel=0.2, pal=WOOD):
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    L = d.length
    up = "Z" if abs(d.normalized().z) < 0.9 else "Y"
    m = Matrix.Translation((p0 + p1) / 2) @ d.to_track_quat("X", up).to_matrix().to_4x4()
    pts = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                pts.append(m @ Vector((sx * L / 2, sy * w / 2 + rng.uniform(-jit, jit), sz * h / 2 + rng.uniform(-jit, jit))))
    bm = hull_bm(pts)
    bevel_bm(bm, min(bevel, 0.3 * min(w, h)))
    P.add_bm(bm, facet_colfn(pal, rng, contrast=1.1, noise=0.09, top_boost=0.08))


def crystal(P, rng, base, h, r, tilt=(0, 0), sides=6):
    ring0 = [Vector((r * math.cos(k * math.tau / sides + 0.3) * rng.uniform(0.9, 1.1),
                     r * math.sin(k * math.tau / sides + 0.3) * rng.uniform(0.9, 1.1), 0)) for k in range(sides)]
    ring1 = [Vector((0.9 * r * math.cos(k * math.tau / sides + 0.3), 0.9 * r * math.sin(k * math.tau / sides + 0.3), h * 0.72))
             for k in range(sides)]
    apex = Vector((rng.uniform(-0.15, 0.15) * r, rng.uniform(-0.15, 0.15) * r, h))
    m = Matrix.Translation(base) @ Euler([math.radians(tilt[0]), math.radians(tilt[1]), 0], "XYZ").to_matrix().to_4x4()
    bm = hull_bm([m @ p for p in ring0 + ring1 + [apex]])
    P.add_bm(bm, crystal_colfn(rng))


def lantern(P, rng, c, s=1.0):
    pts = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                k = 0.8 if sz > 0 else 1.0
                pts.append(Vector(c) + Vector((sx * 0.95 * s * k, sy * 0.95 * s * k, sz * 1.25 * s)))
    pts.append(Vector(c) + Vector((0, 0, 1.9 * s)))
    bm = hull_bm(pts)
    P.add_bm(bm, lambda n, cc: ramp(LANTERN, 0.35 + 0.5 * (0.5 + 0.5 * n.dot(LIGHT)) + rng.uniform(-0.05, 0.05)))


def lantern_frame(P, rng, c, s=1.0):
    """Dark timber cap and base plate of a lantern (rock/timber mesh)."""
    c = Vector(c)
    timber(P, rng, c + Vector((0, 0, 1.45 * s)), c + Vector((0, 0, 1.75 * s)), 2.3 * s, 2.3 * s, jit=0.02, bevel=0.1)
    timber(P, rng, c + Vector((0, 0, -1.45 * s)), c + Vector((0, 0, -1.25 * s)), 2.3 * s, 2.3 * s, jit=0.02, bevel=0.1)


# ------------------------------------------------------------------ pine (reuse of ironpeak.pine_tier)
def pine(P, rng, loc, scale=1.0, tiers=5):
    """Stand-in pine: reuses tools/gen/ironpeak.py pine_tier() (metres -> studs) with own vertex colours."""
    import ironpeak
    x, y, z = loc
    trunk_h = 6.5 * scale * K * 0.5
    pts = [Vector((x + 0.9 * scale * math.cos(k * math.tau / 7), y + 0.9 * scale * math.sin(k * math.tau / 7), z))
           for k in range(7)]
    pts += [Vector((x + 0.45 * scale * math.cos(k * math.tau / 7), y + 0.45 * scale * math.sin(k * math.tau / 7), z + trunk_h * 1.1))
            for k in range(7)]
    P.add_bm(hull_bm(pts), facet_colfn(WOOD, rng, contrast=1.2))
    tdef = [(1.05, 2.05, 1.9, 9), (2.25, 1.72, 1.7, 9), (3.35, 1.38, 1.5, 8), (4.35, 1.04, 1.35, 7), (5.25, 0.68, 1.7, 6)][:tiers]
    for z0, r, h, n in tdef:
        bm = ironpeak.pine_tier(r, h, n, rng)
        bmesh.ops.scale(bm, vec=(K * scale, K * scale, K * scale), verts=bm.verts)
        bmesh.ops.translate(bm, vec=(x, y, z + z0 * K * scale), verts=bm.verts)
        P.add_bm(bm, facet_colfn(PINE, rng, contrast=1.5, noise=0.09))


# ------------------------------------------------------------------ module container
# ------------------------------------------------------------------ lava: real flow geometry
LAVA_EDGE = {"dark": "#A8200A", "mid": "#D93C0E", "light": "#F25A14"}      # deep orange-red rim
LAVA_BODY = {"dark": "#F2651A", "mid": "#FF8618", "light": "#FFA826"}      # orange body
LAVA_CORE = {"dark": "#FFBE2C", "mid": "#FFE156", "light": "#FFF8C8"}      # hot yellow-white core
CRUST = {"dark": "#0E0F12", "mid": "#23252B", "light": "#3D4048"}          # dark crust plates


def _cr(p0, p1, p2, p3, t):
    return 0.5 * ((p1 * 2) + (p2 - p0) * t + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * (t * t) + (p1 * 3 - p0 - p2 * 3 + p3) * (t * t * t))


class Lava:
    """Meandering lava flows built as three nested closed ribbons (edge, body, core) in separate _Neon meshes,
    plus pools, splashes, drips and floating dark crust plates (non-neon, in the Rock mesh)."""
    PALS = (LAVA_EDGE, LAVA_BODY, LAVA_CORE)
    TS = (-1.0, -0.8, -0.45, 0.0, 0.45, 0.8, 1.0)

    def __init__(self, m):
        self.m, self.rng = m, m.rng
        self.edge, self.body, self.core = m.part("LavaEdge_Neon"), m.part("Lava_Neon"), m.part("LavaCore_Neon")
        self.rock = m.part()

    def cf(self, pal):
        rng = self.rng

        def f(n, c):
            return ramp(pal, rng.random() * 0.85 + (0.15 if n.z > 0.6 else 0.0))
        return f

    @staticmethod
    def _sample(ctrl, ups, spacing):
        P = [Vector(c[:3]) for c in ctrl]
        Wd = [c[3] for c in ctrl]
        Uu = [Vector(u).normalized() for u in ups]
        P2 = [P[0] * 2 - P[1]] + P + [P[-1] * 2 - P[-2]]
        S, W, U = [], [], []
        for i in range(len(P) - 1):
            p0, p1, p2, p3 = P2[i], P2[i + 1], P2[i + 2], P2[i + 3]
            n = max(1, round((p2 - p1).length / spacing))
            for j in range(n):
                t = j / n
                S.append(_cr(p0, p1, p2, p3, t))
                w = t * t * (3 - 2 * t)
                W.append(Wd[i] + (Wd[i + 1] - Wd[i]) * w)
                U.append((Uu[i] * (1 - t) + Uu[i + 1] * t).normalized())
        S.append(P[-1])
        W.append(Wd[-1])
        U.append(Uu[-1])
        return S, W, U

    def _layer(self, part, pal, S, W, U, ph, wf, hh, wob, embed, tmod=None, fade=0.0, tend=1.0):
        """fade > 0: wobble, width modulation and noise fade to nothing over `fade` studs at both ends, so that flows of
        neighbouring modules that end at the same port (position, width, normal) meet without a step."""
        rng, N = self.rng, len(S)
        bm = bmesh.new()
        top, bl, br = [], [], []
        s = 0.0
        ltot = sum((S[i] - S[i - 1]).length for i in range(1, N))
        for i in range(N):
            if i:
                s += (S[i] - S[i - 1]).length
            T = (S[min(N - 1, i + 1)] - S[max(0, i - 1)]).normalized()
            u = (U[i] - T * U[i].dot(T)).normalized()
            r = T.cross(u).normalized()
            bw = W[i]
            e = 1.0
            if fade:
                e = max(0.0, min(1.0, s / fade, (ltot - s) / fade))
                e = e * e * (3 - 2 * e)
                wl = bw * (1 + e * (0.15 * math.sin(0.72 * s + ph) + 0.07 * math.sin(1.9 * s + ph * 2.1)))
                wr = bw * (1 + e * (0.15 * math.sin(0.66 * s + ph + 2.0) + 0.07 * math.sin(1.7 * s + ph * 1.3 + 1.0)))
                mod = 1.0 if tmod is None else tend + (tmod(s) - tend) * e
            else:
                wl = bw * (1 + 0.15 * math.sin(0.72 * s + ph) + 0.07 * math.sin(1.9 * s + ph * 2.1))
                wr = bw * (1 + 0.15 * math.sin(0.66 * s + ph + 2.0) + 0.07 * math.sin(1.7 * s + ph * 1.3 + 1.0))
                mod = 1.0 if tmod is None else tmod(s)
            off = wob * bw * math.sin(0.43 * s + ph * 0.7) * e
            row = []
            for t in self.TS:
                w_ = (wl if t < 0 else wr) * wf * mod
                prof = hh * (0.34 + 0.66 * (1 - abs(t) ** 2.4))
                wv = (0.22 * hh * math.sin(0.85 * s + ph + 2.6 * t) + rng.uniform(-0.1, 0.1) * hh) * e
                if abs(t) == 1.0:
                    wv *= 0.3
                row.append(bm.verts.new(S[i] + r * (off + t * w_) + u * (prof + wv)))
            top.append(row)
            bl.append(bm.verts.new(S[i] + r * (off - wl * wf * mod) - u * embed))
            br.append(bm.verts.new(S[i] + r * (off + wr * wf * mod) - u * embed))
        K = len(self.TS)
        for i in range(N - 1):
            for k in range(K - 1):
                bm.faces.new((top[i][k], top[i][k + 1], top[i + 1][k + 1], top[i + 1][k]))
            bm.faces.new((top[i][0], top[i + 1][0], bl[i + 1], bl[i]))
            bm.faces.new((top[i][K - 1], br[i], br[i + 1], top[i + 1][K - 1]))
            bm.faces.new((bl[i], br[i], br[i + 1], bl[i + 1]))
        bm.faces.new(top[0] + [br[0], bl[0]])
        bm.faces.new(top[N - 1] + [br[N - 1], bl[N - 1]])
        part.add_bm(bm, self.cf(pal))

    def flow(self, ctrl, ups=None, h=(1.1, 1.45, 1.8), spacing=2.4, embed=0.45, core=True, fade=0.0):
        """ctrl: (x, y, z, half width) points on the surface; ups: surface normal per point (default +Z)."""
        ups = ups or [(0, 0, 1)] * len(ctrl)
        S, W, U = self._sample(ctrl, ups, spacing)
        ph, pc = self.rng.uniform(0, 6.28), self.rng.uniform(0, 6.28)
        self._layer(self.edge, self.PALS[0], S, W, U, ph, 1.0, h[0], 0.0, embed, fade=fade)
        self._layer(self.body, self.PALS[1], S, W, U, ph, 0.70, h[1], 0.05, embed, lambda s: 0.9 + 0.1 * math.sin(0.5 * s + pc), fade=fade, tend=0.9)
        if core:
            self._layer(self.core, self.PALS[2], S, W, U, ph, 0.38, h[2], 0.12, embed, lambda s: 0.62 + 0.38 * math.sin(0.33 * s + pc) ** 2, fade=fade, tend=0.8)

    def pool(self, c, rx, ry, h=(0.9, 1.3, 1.7), n=14, imp=(0.0, 0.0)):
        c, rng = Vector(c), self.rng
        jit = [rng.uniform(0.88, 1.1) for _ in range(n)]
        for part, pal, f, hh, sh in ((self.edge, self.PALS[0], 1.0, h[0], 0.0), (self.body, self.PALS[1], 0.78, h[1], 0.0), (self.core, self.PALS[2], 0.42, h[2], 1.0)):
            pts = []
            for k in range(n):
                a = math.tau * k / n
                j = jit[k] * (1 if sh == 0 else rng.uniform(0.85, 1.15))
                pts.append(c + Vector((rx * f * j * math.cos(a), ry * f * j * math.sin(a), -0.35)))
                pts.append(c + Vector((rx * f * 0.8 * j * math.cos(a) + imp[0] * sh, ry * f * 0.8 * j * math.sin(a) + imp[1] * sh, hh * 0.62)))
            pts.append(c + Vector((imp[0] * sh, imp[1] * sh, hh)))
            part.add_bm(hull_bm(pts), self.cf(pal))

    def drop(self, c, r, length, up=True, part=None, pal=None):
        """Teardrop: spike up (splash) or hanging down (drip)."""
        c, rng = Vector(c), self.rng
        sg = 1.0 if up else -1.0
        pts = [c + Vector((r * math.cos(k * math.tau / 5), r * math.sin(k * math.tau / 5), 0)) for k in range(5)]
        pts += [c + Vector((0.45 * r * math.cos(k * math.tau / 5 + 0.5), 0.45 * r * math.sin(k * math.tau / 5 + 0.5), sg * length * 0.6)) for k in range(5)]
        pts.append(c + Vector((rng.uniform(-0.15, 0.15), rng.uniform(-0.15, 0.15), sg * length)))
        (part or self.core).add_bm(hull_bm(pts), self.cf(pal or self.PALS[2]))

    def splash(self, c, w, n, hmax=2.6):
        c, rng = Vector(c), self.rng
        for _ in range(n):
            self.drop(c + Vector((rng.uniform(-w, w), rng.uniform(-0.8, 0.8), 0.2)), rng.uniform(0.35, 0.6), rng.uniform(0.45 * hmax, hmax))

    def plate(self, x, y, z, sx, sy, rot=None):
        rng = self.rng
        R(self.rock, rng, (sx, sy, 0.8), (x, y, z), (0, 0, rng.uniform(0, 360) if rot is None else rot), pal=BASALT, jag=0.12, cuts=2,
          bevel=0.15, colfn=facet_colfn(CRUST, rng, contrast=1.5, noise=0.1), poke=False)



class Module:
    def __init__(self, mid, key, name, nominal, summary, category, tags, budget=3000):
        self.id, self.key, self.name = mid, key, name
        self.nominal = nominal          # studs, from the sheet (4 studs per sheet unit)
        self.summary, self.category, self.tags = summary, category, tags
        self.budget = budget
        self.parts = {}                 # role -> Part
        self.proxies = []               # (name, [points], kind)
        self.passages = []              # dict(name, lo, hi)
        self.notes = []
        self.rng = random.Random(zlib.crc32(f"{KIT}:{key}".encode()))
        self.shift = Vector()

    def part(self, role="Rock"):
        return self.parts.setdefault(role, Part())

    def box(self, name, lo, hi):
        pts = [Vector((x, y, z)) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]
        self.proxies.append((name, pts, "Box"))

    def hull(self, name, pts):
        self.proxies.append((name, [Vector(p) for p in pts], "Hull"))

    def finish(self):
        """Centre x/y on the bbox centre, rest min z on 0 (bottom-centre snap pivot)."""
        if self.key in FIXED_XY:                 # keep the nominal pivot: balance the footprint with a low basalt slab on the short side
            for ax in (0, 1):
                lo = Vector([min(p.bbox()[0][i] for p in self.parts.values() if p.V) for i in range(3)])
                hi = Vector([max(p.bbox()[1][i] for p in self.parts.values() if p.V) for i in range(3)])
                dd = lo[ax] + hi[ax]
                if abs(dd) > 0.4:
                    L = 3.0
                    end = (-lo[ax]) if dd < 0 else (-hi[ax])
                    mid = end - L / 2 if dd < 0 else end + L / 2
                    size = [12.0, 12.0, 0.8]
                    size[ax] = L
                    loc = [0.0, 0.0, lo.z]
                    loc[ax] = mid
                    R(self.part(), self.rng, tuple(size), tuple(loc), pal=BASALT, jag=0.01, cuts=0, bevel=0.2, bulge=0.0)
        lo = Vector([min(p.bbox()[0][i] for p in self.parts.values() if p.V) for i in range(3)])
        hi = Vector([max(p.bbox()[1][i] for p in self.parts.values() if p.V) for i in range(3)])
        if self.key not in NO_FIT and not getattr(self, "nofit", False):
            f = [max(0.75, min(1.25, self.nominal[i] / (hi[i] - lo[i]))) for i in range(3)]
            c = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
            sc = lambda v: Vector(((v.x - c.x) * f[0] + c.x, (v.y - c.y) * f[1] + c.y, (v.z - c.z) * f[2] + c.z))  # noqa: E731
            for p in self.parts.values():
                p.V = [sc(v) for v in p.V]
            self.proxies = [(n, [sc(q) for q in pts], k) for n, pts, k in self.proxies]
            for ps in self.passages:
                ps["lo"], ps["hi"] = sc(ps["lo"]), sc(ps["hi"])
            lo, hi = sc(lo), sc(hi)
            self.fit_factors = [round(x, 3) for x in f]
        d = Vector((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))
        if self.key in FIXED_XY:                 # stackable modules keep their nominal x/y pivot
            d = Vector((0.0, 0.0, -lo.z))
        self.shift = d
        for p in self.parts.values():
            p.shift(d)
        self.proxies = [(n, [q + d for q in pts], k) for n, pts, k in self.proxies]
        for ps in self.passages:
            ps["lo"] = ps["lo"] + d
            ps["hi"] = ps["hi"] + d
        self.size = hi - lo
        parts = {}
        for role, p in self.parts.items():
            for i, q in enumerate(p.split(2800)):
                parts[role if i == 0 else f"{role} {i + 1}"] = q
        self.parts = parts
        self.tris = {r: p.count() for r, p in self.parts.items()}
        h = hashlib.sha1()
        for r in sorted(self.parts):
            p = self.parts[r]
            h.update(r.encode())
            for t in sorted(tuple(_canon(p.V[i]) for i in tri) for tri in p.T):
                h.update(repr(t).encode())
        self.geom_hash = h.hexdigest()[:12]


FIXED_XY = {"terrace_tier", "basalt_tier", "lava_tier", "cone_section", "crater_top"}
NO_FIT = {"cave_entrance", "rock_arch", "rock_stairs", "wooden_bridge", "waterfall", "terrace_tier", "basalt_tier", "lava_tier",
          "rock_massif", "rock_peak", "peak_top", "cone_section", "crater_top", "lavafall", "lava_channel", "stream_pool"}


def _symm(v):
    return Vector((-v[0], v[1], v[2]))


# ------------------------------------------------------------------ the modules
def m_rock_block(m):
    rng, P = m.rng, m.part()
    RS(P, rng, (14, 13.5, 11.5), (0, 0, 0), pal=ROCK, splits=1, gap=0.5, jag=0.04, cuts=2, bevel=1.0)
    R(P, rng, (11, 10.5, 6.5), (0.6, 0.4, 10.2), (0, 0, 12), jag=0.05, cuts=2, bevel=1.0, taper=0.06)
    R(P, rng, (8.6, 8, 7.4), (-5.4, -5.6, 0), (0, 0, 18), jag=0.05, cuts=2, bevel=0.9)
    R(P, rng, (7, 7, 5.4), (5.8, -5.8, 0), (0, 0, -12), jag=0.06, cuts=2, bevel=0.8)
    R(P, rng, (5, 4.6, 4), (-6.8, 5.2, 0), (0, 0, 10), jag=0.08, cuts=2)
    pebbles(P, rng, 5, (-8, 8, -8.4, 7), 0, smin=0.9, smax=1.8)
    tuft(P, rng, -2.2, -8.2, 0.4, 0.9)
    tuft(P, rng, 6.8, -1.0, 4.4, 0.8)
    tuft(P, rng, -7.4, 0.6, 3.2, 0.7)
    m.hull("block", [(-7.4, -7.2, 0), (7.4, -7.2, 0), (7.4, 7.2, 0), (-7.4, 7.2, 0), (-6.4, -6.4, 15.5), (6.4, -6.4, 15.5),
                     (6.4, 6.4, 15.5), (-6.4, 6.4, 15.5)])
    m.box("flank-front", (-8, -8, 0), (8, -4, 4.5))


def m_cliff_wall(m):
    rng, P = m.rng, m.part()
    # three strata of stacked blocks, each row set back, with grass ledges; joints stay visible as dark gaps
    rows = [(0.0, 12.0, 13.0, 0.0, 30.0, 4), (10.8, 10.0, 11.5, 2.6, 26.0, 3), (19.6, 9.5, 9.5, 4.0, 20.0, 2)]
    for ri, (z0, h, dp, yo, W, n) in enumerate(rows):
        for i in range(n):
            wi = W / n
            size = (wi * rng.uniform(1.0, 1.1), dp * rng.uniform(0.92, 1.04), h * rng.uniform(0.92, 1.08))
            loc = (-W / 2 + (i + 0.5) * wi + rng.uniform(-0.5, 0.5), yo + rng.uniform(-0.6, 0.6), z0 + rng.uniform(-0.3, 0.3))
            rot = (0, 0, rng.uniform(-6, 6))
            if (i + ri) % 2 == 0:
                RS(P, rng, size, loc, rot, pal=ROCK, splits=1, gap=0.6, jag=0.05, cuts=2, bevel=0.9)
            else:
                R(P, rng, size, loc, rot, jag=0.05, cuts=2, bevel=0.9)
    cap(P, rng, 23, 10.4, (0.0, 4.2, 27.4), th=2.2, tufts=10, pebbles=2)
    cap(P, rng, 22, 4.2, (-1.5, -4.6, 11.0), th=1.8, soil=1.0, tufts=7, pebbles=2)
    R(P, rng, (6.5, 5.5, 4.6), (-12.8, -7.2, 0), (0, 0, 30), jag=0.1, cuts=2)
    R(P, rng, (5.6, 5.0, 3.8), (13.2, -7.4, 0), (0, 0, -20), jag=0.1, cuts=2)
    R(P, rng, (4.6, 4.2, 3.4), (-8.0, -3.6, 28.4), (0, 0, 20), jag=0.1, cuts=2)
    pebbles(P, rng, 6, (-13, 13, -9, -6.6), 0)
    m.box("base", (-15.5, -7.0, 0), (15.5, 7.0, 12))
    m.box("mid", (-13.5, -3.5, 12), (13.5, 8.2, 21))
    m.box("top", (-10.5, -0.5, 20.5), (10.5, 9.0, 29.5))
    m.box("ledge", (-12.5, -6.6, 10.6), (9.5, -3.0, 12.8))


def m_grass_terrace(m):
    rng, P = m.rng, m.part()
    n = 10
    for i in range(n):
        a = i * 360.0 / n + rng.uniform(-8, 8)
        px, py = 13.3 * math.cos(math.radians(a)), 13.3 * math.sin(math.radians(a))
        R(P, rng, (rng.uniform(8, 10.5), rng.uniform(5, 6.5), rng.uniform(4.6, 6.2)), (px, py, 0),
          (0, 0, a + 90 + rng.uniform(-8, 8)), jag=0.08, cuts=3)
    R(P, rng, (26, 26, 4.2), (0, 0, 0), (0, 0, 0), jag=0.03, cuts=0, pal=ROCK)
    cap(P, rng, 32, 32, (0, 0, 3.4), th=1.9, soil=1.0, over=1.0, tufts=18, pebbles=6)
    R(P, rng, (5.5, 5, 4.2), (10, 5, 6.2), (0, 0, 33), jag=0.1, cuts=3)
    R(P, rng, (3.4, 3.1, 2.4), (-9, -8, 6.3), (0, 0, 12), jag=0.12, cuts=2)
    m.box("plate", (-16, -16, 0), (16, 16, 8))


def m_rock_stairs(m, pal=ROCK):
    rng, P = m.rng, m.part()
    nst, rise, run = 10, 1.6, 3.2
    for k in range(nst):
        y0 = -16 + k * run
        top = rise * (k + 1)
        # steps are slightly irregular slabs; tread tops stay near the line so a character can climb
        R(P, rng, (13.2 + rng.uniform(-0.3, 0.3), run + 1.4, top), (rng.uniform(-0.25, 0.25), y0 + run / 2 + 0.2, 0),
          (0, 0, rng.uniform(-1.5, 1.5)), jag=0.03, cuts=0, bevel=0.35,
          colfn=facet_colfn(pal, rng, contrast=0.9, top_boost=0.18, noise=0.09), bulge=0.015)
    for sgn in (-1, 1):
        for k in range(0, nst, 2):
            y0 = -16 + k * run
            hh = rise * (k + 2) + 1.0
            R(P, rng, (rng.uniform(3.4, 4.2), 7.4, hh), (sgn * rng.uniform(8.5, 9.0), y0 + 3.2, 0),
              (0, 0, rng.uniform(-8, 8)), pal=pal, jag=0.08, cuts=3, bevel=0.5)
        if pal is ROCK:
            cap(P, rng, 3.6, 8, (sgn * 8.7, 9, 13.4), th=1.4, soil=0.8, over=0.5, tufts=3, tuft_scale=0.8)
    R(P, rng, (5, 4.4, 3.6), (-9.2, -15.2, 0), (0, 0, 30), pal=pal, jag=0.12, cuts=3)
    R(P, rng, (4.4, 4, 3.0), (9.2, -14.8, 0), (0, 0, -20), pal=pal, jag=0.12, cuts=3)
    pebbles(P, rng, 4, (-5.5, 5.5, -16, -13), 0, pal=pal)
    m.hull("ramp", [(-6.5, -16, 0), (6.5, -16, 0), (-6.5, 16, 0), (6.5, 16, 0), (-6.5, 16, 16), (6.5, 16, 16),
                    (-6.5, -16, 0.3), (6.5, -16, 0.3)])
    m.box("flank-l", (-10.4, -12, 0), (-6.7, 16, 17))
    m.box("flank-r", (6.7, -12, 0), (10.4, 16, 17))
    m.ramp = {"rise": rise, "run": run, "steps": nst, "walk_width": 13.0}


def _cave_rock(m, pal, name):
    rng, P = m.rng, m.part()
    inside = lambda c: abs(c.x) < 10 and -12.5 < c.y < 10.5 and c.z < 16.5  # noqa: E731
    cl = lambda p: Vector((max(p.x, 8.8) if p.x > 0 else min(p.x, -8.8), p.y, p.z))  # noqa: E731
    dark = dict(dark_if=inside, dark_k=0.55)
    for sgn in (-1, 1):
        for k, y in enumerate((-6.6, 0.2, 6.8)):
            h = rng.uniform(18, 21.5)
            xc = sgn * rng.uniform(12.4, 12.9)
            pts_clamp = (lambda s: (lambda p: Vector((max(p.x, 8.8) if s > 0 else min(p.x, -8.8), p.y, p.z))))(sgn)
            R(P, rng, (rng.uniform(8.0, 8.8), 8.2, h), (xc, y, 0), (0, 0, rng.uniform(-6, 6)), pal=pal, jag=0.07,
              cuts=3, clamp=pts_clamp, colfn=facet_colfn(pal, rng, dark_if=inside, dark_k=0.55))
        R(P, rng, (6.2, 5.4, 6.4), (sgn * 13.8, -10.6, 0), (0, 0, sgn * 25), pal=pal, jag=0.1, cuts=3,
          clamp=(lambda s: (lambda p: Vector((max(p.x, 9.2) if s > 0 else min(p.x, -9.2), p.y, p.z))))(sgn))
    for x in (-8.6, 0.2, 8.6):
        R(P, rng, (rng.uniform(11.0, 12.4), 9.6, rng.uniform(7.4, 8.8)), (x, -6.0 + rng.uniform(-0.5, 0.5), 14.7),
          (0, 0, rng.uniform(-6, 6)), pal=pal, jag=0.05, cuts=2,
          clamp=lambda p: Vector((p.x, p.y, max(p.z, 14.7))), colfn=facet_colfn(pal, rng, dark_if=inside, dark_k=0.55))
        R(P, rng, (rng.uniform(11.0, 12.4), 9.6, rng.uniform(7.0, 8.2)), (x + 0.6, 3.6 + rng.uniform(-0.5, 0.5), 14.7),
          (0, 0, rng.uniform(-6, 6)), pal=pal, jag=0.05, cuts=2,
          clamp=lambda p: Vector((p.x, p.y, max(p.z, 14.7))), colfn=facet_colfn(pal, rng, dark_if=inside, dark_k=0.55))
    R(P, rng, (21, 3.6, 17), (0, 10.1, 0), pal=pal, jag=0.03, cuts=1, bevel=0.3,
      colfn=facet_colfn(pal, rng, dark_if=lambda c: True, dark_k=0.32))
    return rng, P, inside


def m_cave_entrance(m, pal=ROCK):
    rng, P, inside = _cave_rock(m, pal, "cave")
    if pal is ROCK:
        cap(P, rng, 31, 17, (0, -1.5, 20.8), th=2.2, soil=1.0, tufts=10, pebbles=2)
    else:                                   # basalt cave: bare dark slab, no grass
        R(P, rng, (31, 17, 3.2), (0, -1.5, 20.8), pal=pal, jag=0.02, cuts=1, bevel=0.5)
    # timber frames: posts at |x| 7.3..8.9 so the clear width stays 14.6
    for fy in (-10.2, -2.0, 6.2):
        for sgn in (-1, 1):
            timber(P, rng, (sgn * 8.1, fy, 0), (sgn * 8.1, fy, 14.7), 1.7, 1.7)
            timber(P, rng, (sgn * 8.1, fy, 11.4), (sgn * 6.4, fy, 14.7), 1.0, 1.4, bevel=0.15)   # corner bracket
        timber(P, rng, (-10.2, fy, 15.5), (10.2, fy, 15.5), 1.8, 1.7)
    for x in (-4.5, 0.0, 4.5):
        timber(P, rng, (x, -10.2, 14.9), (x, 6.2, 14.9), 1.1, 0.9, bevel=0.12)
    timber(P, rng, (-9.6, -11.9, 17.6), (9.6, -11.9, 17.6), 1.2, 1.6, bevel=0.2)
    for sgn in (-1, 1):
        timber(P, rng, (sgn * 9.6, -11.9, 14.5), (sgn * 9.6, -11.9, 18.4), 1.2, 1.2)
        # lantern bracket on the front face
        timber(P, rng, (sgn * 9.9, -12.0, 8.6), (sgn * 9.9, -13.0, 8.6), 0.7, 0.7, bevel=0.1)
        timber(P, rng, (sgn * 9.9, -13.0, 8.6), (sgn * 9.9, -13.0, 7.9), 0.4, 0.4, bevel=0.05)
    L = m.part("Lantern_Neon")
    for pos in ((-9.9, -13.0, 6.4), (9.9, -13.0, 6.4), (-3.0, -2.0, 13.5), (3.2, 6.2, 13.5)):
        lantern(L, rng, pos, 1.0)
        lantern_frame(P, rng, pos, 1.0)
    for pos in ((-3.0, -2.0), (3.2, 6.2)):
        timber(P, rng, (pos[0], pos[1], 14.9), (pos[0], pos[1], 15.5), 0.3, 0.3, bevel=0.04)
    # collision: openings stay open, passage 14.6 wide x 14.7 high
    m.box("mass-left", (-16.5, -13, 0), (-8.8, 11.9, 21.5))
    m.box("mass-right", (8.8, -13, 0), (16.5, 11.9, 21.5))
    m.box("roof", (-16.5, -12.5, 14.7), (16.5, 11.9, 23.6))
    m.box("back", (-8.8, 8.4, 0), (8.8, 11.9, 16))
    m.box("floor", (-8.8, -12.5, -1.0), (8.8, 8.4, 0.0))
    m.passages.append({"name": "cave passage 12x12", "lo": Vector((-6.0, -12.0, 0.3)), "hi": Vector((6.0, 8.0, 12.0)),
                       "axis": "y", "rays_to": 8.0})


def m_rock_arch(m):
    rng, P = m.rng, m.part()
    cx, cz, r_in, thick = 0.0, 8.0, 7.6, 5.8
    seg = 8
    for i in range(seg):
        th = 180.0 * (i + 0.5) / seg         # angle from +x axis over the top to -x
        rad = math.radians(th)
        rc = r_in + thick / 2
        pos = Vector((cx + rc * math.cos(rad), 0, cz + rc * math.sin(rad)))
        tang = math.pi * rc / seg * 1.35
        pts = chunk_points(rng, (tang, rng.uniform(11, 12.6), thick + 0.8), 0.06, 2, 0.05)
        m_rot = Matrix.Translation(pos) @ Matrix.Rotation(math.radians(90 - th), 4, "Y") @ Matrix.Translation((0, 0, -(thick + 0.8) / 2))
        pts = [m_rot @ p for p in pts]

        def clampc(p, r=r_in + 0.15):
            v = Vector((p.x - cx, p.y, p.z - cz))
            rr = math.hypot(v.x, v.z)
            if rr < r and p.z > cz - 0.5:
                k = r / max(rr, 1e-6)
                return Vector((cx + v.x * k, p.y, cz + v.z * k))
            return p
        bm = hull_bm([clampc(p) for p in pts])
        bevel_bm(bm, 0.7)
        poke_big(bm, rng, (tang, 11, thick))
        P.add_bm(bm, facet_colfn(ROCK, rng))
    for sgn in (-1, 1):
        cl = (lambda s: (lambda p: Vector((max(p.x, 8.0) if s > 0 else min(p.x, -8.0), p.y, p.z))))(sgn)
        R(P, rng, (7.0, 11.4, 9.0), (sgn * 11.4, 0, 0), (0, 0, rng.uniform(-5, 5)), jag=0.06, cuts=3, clamp=cl)
        R(P, rng, (5.6, 6.4, 5.8), (sgn * 12.8, -5.8, 0), (0, 0, sgn * 25), jag=0.1, cuts=3, clamp=cl)
        R(P, rng, (4.2, 4.4, 3.4), (sgn * 11.0, 6.6, 0), (0, 0, 20), jag=0.12, cuts=2, clamp=cl)
    top = cz + r_in + thick
    cap(P, rng, 12, 9.4, (0, 0.2, top - 1.4), th=2.2, soil=0.9, over=0.8, tufts=7, pebbles=1)
    for sgn in (-1, 1):
        cap(P, rng, 5.8, 7.6, (sgn * 11.6, 0.4, 9.0), th=1.6, soil=0.8, over=0.6, tufts=4, tuft_scale=0.9)
    for sgn in (-1, 1):
        pebbles(P, rng, 3, (sgn * 9.2, sgn * 14, -8, 8), 0)
    m.box("pier-left", (-15.2, -6.5, 0), (-8.0, 6.5, 9))
    m.box("pier-right", (8.0, -6.5, 0), (15.2, 6.5, 9))
    m.hull("shoulder-left", [(-15, -6, 8), (-15, 6, 8), (-7.4, -6, 15.4), (-7.4, 6, 15.4), (-10, -6, 20), (-10, 6, 20),
                             (-8.0, -6, 8), (-8.0, 6, 8)])
    m.hull("shoulder-right", [(15, -6, 8), (15, 6, 8), (7.4, -6, 15.4), (7.4, 6, 15.4), (10, -6, 20), (10, 6, 20),
                              (8.0, -6, 8), (8.0, 6, 8)])
    m.box("crown", (-10.5, -6, 15.4), (10.5, 6, 21.4))
    m.passages.append({"name": "arch passage 12x12", "lo": Vector((-6.0, -7.0, 0.3)), "hi": Vector((6.0, 7.0, 12.0)),
                       "axis": "y", "rays_to": 7.0})


def m_wooden_bridge(m):
    rng, P = m.rng, m.part()
    zd = 14.7                # deck top = 16.0: joins the terrace tops (tier modules are 16 high)
    L = 32.0
    nb = 17
    pw = L / nb
    for i in range(nb):
        x = -L / 2 + pw * (i + 0.5)
        timber(P, rng, (x - pw / 2 + 0.07, 0, zd + 0.7), (x + pw / 2 - 0.07, 0, zd + 0.7), 12.4 + rng.uniform(-0.15, 0.15),
               1.2, jit=0.07, bevel=0.14)
    for y in (-5.2, 5.2):
        timber(P, rng, (-16, y, zd - 0.6), (16, y, zd - 0.6), 1.7, 1.8, bevel=0.22)
    timber(P, rng, (-16, 0, zd - 0.7), (16, 0, zd - 0.7), 1.4, 1.4, bevel=0.2)
    for bx in (-13.0, 0.0, 13.0):
        for y in (-6.3, 6.3):
            timber(P, rng, (bx, y, 0), (bx, y, zd - 1.4), 1.9, 1.9, bevel=0.25)
        timber(P, rng, (bx, -6.3, zd - 3.0), (bx, 6.3, zd - 3.0), 1.5, 1.5)
        for y in (-6.3, 6.3):
            timber(P, rng, (bx, y, 1.0), (bx, -y * 0.2, zd - 3.0), 1.0, 1.1, bevel=0.15)
    for x in (-15.2, -10.2, -5.1, 0, 5.1, 10.2, 15.2):
        for y in (-6.6, 6.6):
            timber(P, rng, (x, y, zd + 1.0), (x, y, zd + 4.8), 1.0, 1.0, bevel=0.15)
    for y in (-6.6, 6.6):
        timber(P, rng, (-16, y, zd + 4.4), (16, y, zd + 4.4), 0.9, 0.9, bevel=0.14)
        timber(P, rng, (-16, y, zd + 2.7), (16, y, zd + 2.7), 0.8, 0.8, bevel=0.12)
    for sgn in (-1, 1):
        R(P, rng, (4.6, 13.4, 12.6), (sgn * 14.2, 0, 0), (0, 0, sgn * 4), jag=0.08, cuts=3)
    pebbles(P, rng, 4, (-14, 14, -8, 8), 0)
    m.box("deck", (-16.2, -6.3, zd - 1.5), (16.2, 6.3, zd + 1.4))
    for bx in (-13.0, 0.0, 13.0):
        for y in (-6.3, 6.3):
            m.box(f"post {bx:g} {y:g}", (bx - 0.95, y - 0.95, 0), (bx + 0.95, y + 0.95, zd - 1.4))
    m.box("foot-l", (-17.9, -7.5, 0), (-12.5, 7.5, 12.6))
    m.box("foot-r", (12.5, -7.5, 0), (17.9, 7.5, 12.6))
    m.deck = {"width": 12.4, "z": zd + 1.3}


def water_colfn(rng, ztop, zbot, foam=0.0):
    wd, wm, wl, fd = _srgb(WATER["dark"]), _srgb(WATER["mid"]), _srgb(WATER["light"]), _srgb(FOAM["mid"])

    def f(n, c):
        t = (c.z - zbot) / max(ztop - zbot, 1e-6)
        r = rng.random()
        if t > 0.9 or t < 0.08 or r < foam:
            return mix(fd, (1, 1, 1), r)
        base = rng.choice((wd, wm, wm, wl))
        lum = 0.55 + 0.45 * (0.5 + 0.5 * n.dot(LIGHT))
        return tuple(min(1.0, v * lum + 0.12) for v in base)
    return f


def m_waterfall(m):
    rng, P = m.rng, m.part()
    W = m.part("Water")
    ztop = 29.1                      # flank cap bottoms: cap top = 32.0, level with a stacked tier-2 top (2 x 16)
    cl = lambda s: (lambda p: Vector((max(p.x, 7.4) if s > 0 else min(p.x, -7.4), p.y, p.z)))  # noqa: E731
    for sgn in (-1, 1):
        for k, y in enumerate((-3.5, 4.0)):
            R(P, rng, (rng.uniform(9, 10.5), 9, ztop + 0.6 - 0.4 * k), (sgn * rng.uniform(10.4, 11.4), y, 0),
              (0, 0, rng.uniform(-4, 4)), jag=0.07, cuts=3, clamp=cl(sgn))
        R(P, rng, (7.2, 6.4, 9.5), (sgn * 14.4, -8.8, 0), (0, 0, sgn * 20), jag=0.1, cuts=3)
        cap(P, rng, 11, 11, (sgn * 11.2, 0.5, ztop), th=2.0, soil=0.9, over=0.7, tufts=6, pebbles=1,
            clamp=(lambda s: (lambda p: Vector((max(p.x, 7.1) if s > 0 else min(p.x, -7.1), p.y, p.z))))(sgn))
    # back wall with a stepped cleft
    R(P, rng, (15, 6, 29.6), (0, 9.8, 0), jag=0.05, cuts=2)
    R(P, rng, (10, 6.4, 6), (0, 6.2, 0), jag=0.05, cuts=2)
    R(P, rng, (11, 5.5, 9), (0, 5.4, 10.5), (0, 0, 6), jag=0.05, cuts=2)
    R(P, rng, (12, 7, 3.6), (0, 2.2, 0.0), jag=0.1, cuts=2, bevel=0.4)
    pebbles(P, rng, 4, (-15, 15, -13, -7.5), 0.1, smin=1.5, smax=2.8)
    # water: broad upper fall, ledge splash, broad lower fall, pool (streaky columns, foam at top and bottom)
    for (z0, z1, w, y) in ((16.0, 30.0, 12.6, 1.6), (3.6, 15.8, 14.0, 0.3)):
        steps = 4
        for i in range(steps):
            za = z1 - (z1 - z0) * (i + 1) / steps
            zb = z1 - (z1 - z0) * i / steps
            for cidx, (cxo, cw_, foam) in enumerate(((-w / 3, w / 3 + 0.7, 0.18), (0, w / 3 + 0.7, 0.5), (w / 3, w / 3 + 0.7, 0.18))):
                R(W, rng, (cw_, 2.8 + 0.3 * (cidx == 1), zb - za + 0.5), (cxo + rng.uniform(-0.15, 0.15), y - 0.3 * i - (0.3 if cidx == 1 else 0), za),
                  jag=0.03, cuts=0, bevel=0.0, colfn=water_colfn(rng, z1, z0, foam), bulge=0.03, poke=False)
    R(W, rng, (14, 8, 1.2), (0, 5.8, 29.3), jag=0.04, cuts=0, bevel=0.4, colfn=water_colfn(rng, 30.5, 29.3, 0.3), bulge=0.03)
    R(W, rng, (14, 8.2, 1.4), (0, 3.6, 14.4), jag=0.05, cuts=0, bevel=0.4, colfn=water_colfn(rng, 15.8, 14.4, 0.3), bulge=0.03)
    R(W, rng, (26, 14, 1.7), (0, -4.6, 0.1), jag=0.07, cuts=2, bevel=0.5, colfn=water_colfn(rng, 6, 0, 0.15), bulge=0.03)
    for _ in range(8):
        s_ = rng.uniform(2.6, 4.4)
        R(W, rng, (s_, s_, s_ * 0.8), (rng.uniform(-7, 7), rng.uniform(-1.6, 2.4), 1.4), jag=0.2, cuts=3, bevel=0.3,
          colfn=lambda n, c: mix(_srgb(FOAM["mid"]), (1, 1, 1), rng.random()))
    m.box("flank-left", (-16, -9, 0), (-7.0, 8.5, 31.6))
    m.box("flank-right", (7.0, -9, 0), (16, 8.5, 31.6))
    m.box("back", (-7, 6.5, 0), (7, 13, 30))
    m.box("ledge", (-7, 1, 0), (7, 6.5, 4.2))


def m_basalt_rock(m):
    rng, P = m.rng, m.part()
    G = m.part("Lava_Neon")
    RS(P, rng, (13, 12, 14), (0, 0, 0), pal=BASALT, splits=2, gap=1.7, glow=G, jag=0.06, cuts=4, vein_p=0.2)
    RS(P, rng, (9, 8.5, 9.5), (-8.8, -4.5, 0), (0, 0, 25), pal=BASALT, splits=1, gap=1.4, glow=G, jag=0.08, cuts=3, vein_p=0.2)
    R(P, rng, (7.5, 7, 7), (7.8, -5.2, 0), (0, 0, -30), pal=BASALT, jag=0.1, cuts=3, glow=G, vein_p=0.25)
    R(P, rng, (6, 5.6, 8), (6.6, 6.0, 0), (0, 0, 15), pal=BASALT, jag=0.1, cuts=3, taper=0.15, glow=G, vein_p=0.25)
    R(P, rng, (4.6, 4.2, 4.0), (-4.2, -8.4, 0), (0, 0, 40), pal=BASALT, jag=0.12, cuts=3)
    pebbles(P, rng, 6, (-11, 11, -9, 8), 0, pal=BASALT)
    m.hull("main", [(-7, -6.5, 0), (7, -6.5, 0), (7, 6.5, 0), (-7, 6.5, 0), (-5.6, -5, 14), (5.6, -5, 14), (5.6, 5, 14), (-5.6, 5, 14)])
    m.hull("left", [(-13.5, -9, 0), (-4, -9, 0), (-4, 0, 0), (-13.5, 0, 0), (-12, -8, 9), (-5.5, -8, 9), (-5.5, -1, 9), (-12, -1, 9)])
    m.box("right", (4.2, -8.4, 0), (11.5, 9, 8))


def _lava_banks(m, P, G, rng, length, cw):
    for sgn in (-1, 1):
        y = -length / 2 + 4
        while y < length / 2 - 2:
            h = rng.uniform(5, 8.6)
            RS(P, rng, (rng.uniform(5.8, 7.2), rng.uniform(7.6, 9.0), h), (sgn * (cw / 2 + 3.8 + rng.uniform(-0.3, 0.9)), y, 0),
               (0, 0, rng.uniform(-14, 14)), pal=BASALT, splits=0, gap=0.7,
               glow=None, jag=0.08, cuts=3, vein_p=0.0,
               clamp=(lambda s: (lambda p: Vector((max(p.x, cw / 2 + 0.6) if s > 0 else min(p.x, -cw / 2 - 0.6), p.y, p.z))))(sgn))
            y += rng.uniform(6.8, 8.0)


def m_lava_channel(m):
    rng, P = m.rng, m.part()
    G = m.part("Lava_Neon")
    LV = Lava(m)
    length, cw = 32.0, 14.0
    _lava_banks(m, P, G, rng, length, cw)
    zb = 0.6
    # braided flow: one stream splits around a basalt island, rejoins, plus a side tongue; ends match at x = 0, half width 6.2
    LV.flow([(0, 16.4, zb, 6.2), (-0.8, 12.5, zb, 6.6), (0, 9.2, zb, 4.6)])
    LV.flow([(0, 10.0, zb, 3.0), (-2.4, 7.5, zb, 3.2), (-3.9, 2.5, zb, 3.0), (-3.4, -3.0, zb, 3.1), (-0.8, -7.5, zb, 3.4)], spacing=2.2)
    LV.flow([(0, 10.0, zb, 2.6), (2.6, 7.5, zb, 2.5), (4.2, 2.5, zb, 2.4), (3.7, -3.0, zb, 2.6), (0.9, -7.5, zb, 3.2)], spacing=2.2, core=False)
    LV.flow([(0, -7.0, zb, 4.2), (0.7, -11.0, zb, 6.0), (-0.6, -14.0, zb, 6.6), (0, -16.4, zb, 6.2)])
    LV.flow([(2.0, -10.8, zb, 1.5), (4.6, -12.6, zb, 1.5), (6.3, -13.2, zb, 1.2)], spacing=1.8, core=False)
    R(P, rng, (2.4, 8.0, 2.0), (0.2, 0.2, zb - 0.3), (0, 0, 4), pal=BASALT, jag=0.1, cuts=2, bevel=0.3)
    for x, y, sx, sy in ((-0.8, 13.0, 3.2, 2.6), (1.2, 10.8, 2.6, 2.2), (-1.0, -11.5, 3.6, 3.0), (1.4, -14.2, 2.4, 2.0), (-2.0, 15.0, 2.4, 2.0)):
        LV.plate(x, y, zb + 1.05, sx, sy)
    LV.drop((6.3, -13.9, zb + 0.4), 0.5, 1.0, up=False, part=LV.body, pal=LAVA_BODY)
    R(P, rng, (cw + 14.5, length + 1, 0.6), (0, 0, 0), pal=BASALT, jag=0.01, cuts=0, bevel=0.2)
    for _ in range(4):
        s = rng.uniform(1.4, 2.6)
        R(P, rng, (s * 1.3, s, s * 0.5), (rng.choice((-1, 1)) * rng.uniform(7.0, 9.0), rng.uniform(-14, 14), 0.5), (0, 0, rng.uniform(0, 360)),
          pal=BASALT, jag=0.12, cuts=2, bevel=0.2)
    pebbles(P, rng, 5, (-13, 13, -14, 14), 0.5, pal=BASALT)
    m.box("bank-left", (-cw / 2 - 7.2, -16.4, 0), (-cw / 2 - 0.2, 16.4, 7.5))
    m.box("bank-right", (cw / 2 + 0.2, -16.4, 0), (cw / 2 + 7.2, 16.4, 7.5))
    m.box("channel-floor", (-cw / 2 - 0.2, -16.4, 0), (cw / 2 + 0.2, 16.4, 0.6))
    m.hull("lava-hazard", [(-7.0, -16.4, 0.6), (7.0, -16.4, 0.6), (7.0, 16.4, 0.6), (-7.0, 16.4, 0.6),
                           (-7.0, -16.4, 2.4), (7.0, -16.4, 2.4), (7.0, 16.4, 2.4), (-7.0, 16.4, 2.4)])


def m_lavafall(m):
    rng, P = m.rng, m.part()
    LV = Lava(m)
    cl = lambda s: (lambda p: Vector((max(p.x, 8.4) if s > 0 else min(p.x, -8.4), p.y, p.z)))  # noqa: E731
    for sgn in (-1, 1):
        for k, y in enumerate((-2.0, 5.0)):
            RS(P, rng, (rng.uniform(7, 8.4), 8.0, rng.uniform(19, 25) - 3 * k), (sgn * rng.uniform(11.4, 12.2), y, 0),
               (0, 0, rng.uniform(-8, 8)), pal=BASALT, splits=1, gap=0.8, glow=None, jag=0.07, cuts=3, clamp=cl(sgn))
    R(P, rng, (17, 8.0, 24), (0, 8.0, 0), pal=BASALT, jag=0.01, cuts=0, bevel=0.5, bulge=0.0)           # ledge A, top z 24, face y 4
    R(P, rng, (15, 5.2, 13), (0, 1.6, 0), pal=BASALT, jag=0.01, cuts=0, bevel=0.5, bulge=0.0)           # ledge B, top z 13, face y -1
    R(P, rng, (26, 14, 0.6), (0, -6.0, 0), pal=BASALT, jag=0.01, cuts=0, bevel=0.3, bulge=0.0)          # lake floor
    zA, zB, yA, yB = 24.0, 13.0, 4.0, -1.0
    ups_flat, ups_face = (0, 0, 1), (0, -1, 0)
    LV.flow([(0, 11.6, zA, 5.4), (0.9, 8.0, zA, 6.4), (-0.4, 5.4, zA, 5.8), (0, yA + 0.9, zA, 5.6), (0, yA + 0.2, zA - 0.4, 5.4),
             (0.1, yA - 0.02, zA - 1.8, 5.0), (0.9, yA - 0.02, 20.0, 5.0), (-0.5, yA - 0.02, 16.8, 5.5), (0.2, yA - 0.02, zB + 1.4, 6.0)],
            ups=[ups_flat] * 4 + [(0, -0.6, 0.8), ups_face, ups_face, ups_face, ups_face], h=(1.0, 1.35, 1.7))
    LV.pool((0, 1.4, zB), 7.2, 2.4, h=(0.8, 1.15, 1.5), imp=(0, 1.0))
    LV.flow([(0, 1.8, zB, 5.2), (0.2, yB + 0.9, zB, 5.6), (0, yB + 0.2, zB - 0.4, 5.4), (0, yB - 0.02, zB - 1.8, 5.0),
             (0.8, yB - 0.02, 9.0, 4.8), (-0.4, yB - 0.02, 5.2, 5.4), (0.2, yB - 0.02, 2.0, 6.2)],
            ups=[ups_flat, ups_flat, (0, -0.6, 0.8), ups_face, ups_face, ups_face, ups_face], h=(1.0, 1.35, 1.7))
    LV.pool((0, -6.2, 0.6), 11.5, 4.4, h=(0.9, 1.3, 1.7), imp=(0, 2.4))
    LV.pool((-9.5, -9.0, 0.6), 3.8, 2.2, h=(0.8, 1.1, 1.4))
    LV.pool((9.0, -8.6, 0.6), 3.4, 2.0, h=(0.8, 1.1, 1.4))
    LV.splash((0, -2.4, 1.0), 4.4, 7)
    LV.splash((0, yB - 0.2, zB + 0.6), 3.8, 5, hmax=1.9)
    for x in (-3.0, 3.6):
        LV.drop((x, yA - 0.5, zA - 0.2), 0.45, 1.3, up=False, part=LV.body, pal=LAVA_BODY)
    LV.plate(-4.0, 1.6, zB + 1.05, 2.6, 2.0)
    LV.plate(3.4, -7.2, 1.55, 3.6, 2.8)
    LV.plate(-3.8, -6.0, 1.55, 3.0, 2.4)
    LV.plate(1.2, 7.8, zA + 1.05, 3.4, 2.6)
    for _ in range(4):
        s = rng.uniform(2.0, 3.4)
        R(P, rng, (s * 1.3, s, s * 0.6), (rng.choice((-1, 1)) * rng.uniform(5, 11), rng.uniform(-12, -8.6), 0.4), (0, 0, rng.uniform(0, 360)),
          pal=BASALT, jag=0.14, cuts=3, bevel=0.25)
    pebbles(P, rng, 5, (-13, 13, -12, -8), 0.3, pal=BASALT)
    m.box("flank-left", (-16.5, -6.6, 0), (-8.2, 9.0, 22))
    m.box("flank-right", (8.2, -6.6, 0), (16.5, 9.0, 20))
    m.box("ledge-A", (-8.5, yA, 0), (8.5, 12.0, zA))
    m.box("ledge-B", (-7.5, yB, 0), (7.5, yA + 0.3, zB))
    m.box("lake-floor", (-13, -13, 0), (13, yB, 0.6))
    m.hull("lava-lake", [(-12.5, -10.5, 0.6), (12.5, -10.5, 0.6), (12.5, -1.0, 0.6), (-12.5, -1.0, 0.6),
                         (-11.0, -9.5, 2.2), (11.0, -9.5, 2.2), (11.0, -1.5, 2.2), (-11.0, -1.5, 2.2)])


def m_crystal_cluster(m):
    rng, P = m.rng, m.part()
    Cr = m.part("Crystal_Neon")
    RS(P, rng, (15, 14, 5.6), (0, 0, 0), pal=BASALT, splits=1, gap=0.8, jag=0.08, cuts=4)
    R(P, rng, (7, 6.4, 6), (-5.6, 3.8, 0), (0, 0, 20), pal=BASALT, jag=0.1, cuts=3)
    R(P, rng, (6, 5.5, 5), (5.4, -3.6, 0), (0, 0, -20), pal=BASALT, jag=0.1, cuts=3)
    for base, h, r, tilt in (((0, 0, 4.2), 19.0, 2.5, (4, 6)), ((-2.4, 1.2, 4.0), 13.5, 2.0, (-12, -16)),
                             ((2.8, 0.8, 4.0), 15.0, 2.1, (10, 14)), ((1.0, -3.0, 3.6), 10.0, 1.8, (-14, 10)),
                             ((-3.6, -2.0, 3.4), 9.0, 1.7, (12, -20)), ((4.6, 3.6, 3.4), 8.0, 1.5, (-8, 22)),
                             ((-1.0, 4.2, 3.6), 8.8, 1.6, (-22, -4)), ((6.2, -1.4, 3.0), 6.0, 1.3, (20, 24)),
                             ((-6.4, 0.6, 3.0), 6.4, 1.4, (-4, -26))):
        crystal(Cr, rng, Vector(base), h, r, tilt)
    pebbles(P, rng, 5, (-7, 7, -7, 7), 0, pal=BASALT, smin=1.0, smax=2.0)
    m.hull("base", [(-7.2, -6.5, 0), (7.2, -6.5, 0), (7.2, 6.5, 0), (-7.2, 6.5, 0), (-6, -5, 6), (6, -5, 6), (6, 5, 6), (-6, 5, 6)])
    m.hull("crystals", [(-3.5, -3.5, 4), (3.5, -3.5, 4), (3.5, 3.5, 4), (-3.5, 3.5, 4), (0, 0, 22)])


def m_boulder_cluster(m):
    rng, P = m.rng, m.part()
    R(P, rng, (11, 9.6, 8.4), (0, 0, 0), (0, 0, 15), jag=0.09, cuts=4)
    R(P, rng, (8.4, 7.6, 6.2), (-8.2, -2.6, 0), (0, 0, -25), jag=0.1, cuts=3)
    R(P, rng, (6.6, 6.0, 5.0), (7.6, -3.6, 0), (0, 0, 35), jag=0.1, cuts=3)
    R(P, rng, (5.2, 4.8, 3.8), (3.0, 6.4, 0), (0, 0, 10), jag=0.12, cuts=3)
    R(P, rng, (4.2, 3.8, 3.0), (-3.2, -7.2, 0), (0, 0, 50), jag=0.12, cuts=2)
    cap(P, rng, 8, 7, (0.4, 0.2, 7.3), th=1.6, soil=0.7, over=0.6, tufts=4, tuft_scale=0.9)
    for t in ((-9, 1.5, 6), (8, 0.5, 4.8), (2.4, -8.6, 0.2)):
        tuft(P, rng, t[0], t[1], t[2], 0.9)
    pebbles(P, rng, 6, (-12, 12, -9, 8), 0, smin=0.8, smax=1.6)
    m.hull("main", [(-5.5, -5, 0), (5.5, -5, 0), (5.5, 5, 0), (-5.5, 5, 0), (-4, -3.8, 8), (4, -3.8, 8), (4, 3.8, 8), (-4, 3.8, 8)])
    m.box("left", (-12, -6, 0), (-4.4, 1.5, 6))
    m.box("right", (4.4, -7, 0), (11, 0, 5))


def m_pine_stand(m):
    rng, P = m.rng, m.part()
    for x, y, s in ((0, 0, 1.0), (-8.5, 5.5, 0.78), (8, 4, 0.9), (-6, -7.5, 0.68), (5.5, -8, 0.82)):
        pine(P, rng, (x, y, 0), s)
    R(P, rng, (4.6, 4.2, 2.6), (2.4, 2.2, 0), jag=0.12, cuts=3)
    pebbles(P, rng, 3, (-10, 10, -10, 10), 0, smin=0.8, smax=1.4)
    tuft(P, rng, -3, 3, 0, 0.9)
    tuft(P, rng, 4.5, -2, 0, 0.9)
    for x, y in ((0, 0), (-8.5, 5.5), (8, 4), (-6, -7.5), (5.5, -8)):
        m.box(f"trunk {x:g} {y:g}", (x - 0.8, y - 0.8, 0), (x + 0.8, y + 0.8, 8))


# ------------------------------------------------------------------ stackable terrace / peak / cone modules
def _tier_body(m, pal, grass, lava, front_gap=None):
    """32 x 48 x 16 terrace tier: three stacked masonry courses on three faces, walkable top at z = 16."""
    rng, P = m.rng, m.part()
    G = m.part("Lava_Neon") if lava else None
    w, d, h = 32.0, 48.0, 16.0
    th = 3.4 if grass else 2.0
    bh = h - th + 0.4
    R(P, rng, (w - 0.6, d - 0.6, bh), (0, 0, 0), pal=pal, jag=0.01, cuts=0, bevel=0.3, bulge=0.0)
    ch = (h - th) / 2.0
    pr = lambda: rng.uniform(0.0, 0.5)    # noqa: E731
    for course in range(2):
        z0 = course * ch
        off = 0.5 * (course % 2)
        # front face: wide blocks, staggered; the lava tier leaves its middle open for the lava sheet
        xs = [-w / 2]
        for wd in ((10.0, 12.0, 10.0) if lava else (9.0, 12.0, 11.0) if course == 0 else (11.0, 10.0, 11.0)):
            xs.append(xs[-1] + wd)
        for a, b in zip(xs, xs[1:]):
            if front_gap and abs((a + b) / 2) < front_gap:
                continue
            R(P, rng, (b - a - 0.25, 2.6 + pr(), ch), ((a + b) / 2, -d / 2 + 0.1 - pr(), z0), (0, 0, 0), pal=pal, jag=0.03, cuts=0, bevel=0.5, bulge=0.0)
        for sgn in (-1, 1):
            ys = [-d / 2]
            for wd in ((14.0, 12.0, 11.0, 11.0) if course == 0 else (11.0, 13.0, 12.0, 12.0)):
                ys.append(ys[-1] + wd)
            for a, b in zip(ys, ys[1:]):
                R(P, rng, (2.6 + pr(), b - a - 0.25, ch), (sgn * (w / 2 - 0.1 + pr()), (a + b) / 2, z0), (0, 0, 0), pal=pal, jag=0.03, cuts=0, bevel=0.5, bulge=0.0)
    if grass:
        cap(P, rng, w, d, (0, 0, h - 3.4), th=2.2, soil=1.2, over=0.9, tufts=16, pebbles=3, bevel=0.4)
    elif not lava:   # the lava tier builds its own split top (two flank slabs, open channel)
        R(P, rng, (w, d, th), (0, 0, h - th), pal=pal, jag=0.01, cuts=0, bevel=0.4, bulge=0.0)
    m.box("body", (-w / 2, -d / 2, 0), (w / 2, d / 2, h))
    return rng, P, G, (w, d, h)


def m_terrace_tier(m):
    _tier_body(m, ROCK, True, False)


def m_basalt_tier(m):
    rng, P, G, (w, d, h) = _tier_body(m, BASALT, False, False)
    pebbles(P, rng, 6, (-13, 13, -20, 20), h - 0.4, pal=BASALT, smin=1.0, smax=2.0)


def m_lava_tier(m):
    """Basalt tier with a broad meandering lava stream across the top that rounds the lip, falls in three streams and
    gathers in a lava lake at the foot."""
    rng, P, G, (w, d, h) = _tier_body(m, BASALT, False, True, front_gap=5.0)
    LV = Lava(m)
    for sgn in (-1, 1):
        R(P, rng, (6.8, d, 2.0), (sgn * 12.6, 0, h - 2.0), pal=BASALT, jag=0.01, cuts=0, bevel=0.3, bulge=0.0)
    zf, fy = h - 1.6, -d / 2 + 0.3
    flat, face, lip = (0, 0, 1), (0, -1, 0), (0, -0.6, 0.8)
    ctrl = [(0, 24.5, zf, 6.0), (-1.6, 17.0, zf, 7.6), (1.8, 9.5, zf, 8.4), (-1.2, 2.0, zf, 7.2), (1.5, -6.0, zf, 8.3), (-1.0, -14.0, zf, 7.6),
            (0.2, -20.6, zf, 6.4), (0, -22.9, zf, 6.0),
            (0, fy + 0.15, zf - 0.3, 5.8), (0.2, fy, 12.9, 5.4), (0.9, fy, 9.5, 4.7), (-0.5, fy, 5.5, 5.2), (0.2, fy, 2.2, 5.9), (0, fy, 0.9, 6.3)]
    ups = [flat] * 8 + [lip, (0, -0.97, 0.25)] + [face] * 4
    m.proxies = [q for q in m.proxies if q[0] != "body"]      # the full-height body box would bury the lava under a floor at z = 16
    m.box("body-low", (-w / 2, -d / 2, 0), (w / 2, d / 2, 14.4))
    LV.flow(ctrl, ups=ups)
    for sg in (-1, 1):       # rivulets off the stream down the block faces beside the main fall
        LV.flow([(sg * 3.5, -14.0, zf, 2.2), (sg * 6.0, -19.0, zf, 2.0), (sg * 7.6, -23.0, zf, 1.4), (sg * 7.8, -25.4, 14.2, 1.3),
                 (sg * 7.8, -25.6, 11.5, 1.2), (sg * 7.9, -25.6, 7.0, 1.1), (sg * 7.7, -25.6, 3.2, 0.95)],
                ups=[flat, flat, flat, lip, face, face, face], h=(0.8, 1.05, 1.3), spacing=2.0, core=False)
        LV.drop((sg * 7.7, -26.0, 2.8), 0.45, 1.3, up=False, part=LV.body, pal=LAVA_BODY)
    LV.pool((0, -27.2, 0.6), 11.5, 3.6, imp=(0, 2.0))
    LV.pool((-8.6, -29.0, 0.6), 4.2, 2.0, h=(0.8, 1.1, 1.4))
    LV.pool((8.0, -28.6, 0.6), 3.6, 1.9, h=(0.8, 1.1, 1.4))
    LV.splash((0, -25.6, 1.0), 5.0, 8)
    for x, y, sx, sy in ((-1.5, 15.0, 3.6, 2.8), (1.6, 8.5, 3.0, 2.6), (-2.2, 1.0, 3.8, 3.0), (2.4, -6.2, 3.4, 2.8), (-1.0, -12.5, 3.0, 2.4), (1.0, -17.5, 2.4, 2.0)):
        LV.plate(x, y, zf + 0.95, sx, sy)
    LV.plate(-3.0, -27.5, 1.4, 3.2, 2.2)
    R(P, rng, (26, 7.0, 1.0), (0, -27.2, 0.0), pal=BASALT, jag=0.01, cuts=0, bevel=0.3, bulge=0.0)
    R(P, rng, (26, 7.0, 1.0), (0, 27.2, 0.0), pal=BASALT, jag=0.01, cuts=0, bevel=0.3, bulge=0.0)   # back apron balances the footprint
    m.box("apron-back", (-13, 23.7, 0), (13, 30.7, 1.0))
    m.box("slab-left", (-16, -24, 14), (-9.2, 24, 16))
    m.box("slab-right", (9.2, -24, 14), (16, 24, 16))
    m.hull("lava-stream", [(-8.8, -23.7, 14.4), (8.8, -23.7, 14.4), (8.8, 24, 14.4), (-8.8, 24, 14.4),
                           (-8.8, -23.7, 17.6), (8.8, -23.7, 17.6), (8.8, 24, 17.6), (-8.8, 24, 17.6)])      # rises 3.2 above the bed, 1.6 above the slabs
    m.hull("lava-lake", [(-13, -30.5, 0.6), (13, -30.5, 0.6), (13, -23.7, 0.6), (-13, -23.7, 0.6),
                         (-11, -30.0, 2.2), (11, -30.0, 2.2), (11, -24.5, 2.2), (-11, -24.5, 2.2)])
    m.hull("lava-fall", [(-6.2, -25.8, 1.0), (6.2, -25.8, 1.0), (6.2, -23.7, 1.0), (-6.2, -23.7, 1.0),
                         (-5.4, -25.4, 14.0), (5.4, -25.4, 14.0), (5.4, -23.7, 14.0), (-5.4, -23.7, 14.0)])


def _snow_colfn(rng, zsnow, snow_dz=0.0):
    rock = facet_colfn(ROCK, rng, contrast=1.7, noise=0.1)
    sn = [ramp(SNOW, v) for v in (0.2, 0.5, 0.8)]

    def f(n, c):
        if c.z > zsnow and n.z > 0.25 - 0.0 * snow_dz:
            lum = 0.35 + 0.5 * (0.5 + 0.5 * n.dot(LIGHT)) + rng.uniform(-0.06, 0.06)
            return ramp(SNOW, lum)
        return rock(n, c)
    return f


def _peak_hull(P, rng, rb, rm, hm, ht, zsnow, jit=0.18, n=8, ridge=0.0, ox=0.0, oy=0.0, z0=0.0, rot=0.0):
    """Faceted pyramid-like peak as one convex hull: base ring rb at z0, mid ring rm at height hm, apex at ht."""
    pts = []
    for ring, r, z in ((0, rb, 0.0), (1, rm, hm)):
        for i in range(n):
            a = math.radians(rot + 360.0 * i / n + rng.uniform(-9, 9))
            rr = r * (1 + rng.uniform(-jit, jit))
            pts.append(Vector((ox + rr * math.cos(a), oy + rr * math.sin(a) * 0.9, z0 + z + rng.uniform(-0.04, 0.04) * ht)))
    pts.append(Vector((ox + rng.uniform(-1, 1) + ridge, oy + rng.uniform(-1, 1), z0 + ht)))
    pts.append(Vector((ox - ridge, oy + rng.uniform(-1, 1), z0 + ht * 0.96)))
    bm = hull_bm(pts)
    bevel_bm(bm, 0.5)
    poke_big(bm, rng, (rb * 2, rb * 2, ht), amount=0.03, min_area=0.02)
    P.add_bm(bm, _snow_colfn(rng, z0 + zsnow))


def m_rock_peak(m):
    rng, P = m.rng, m.part()
    _peak_hull(P, rng, 26.0, 17.0, 15.0, 38.0, 22.0, ridge=3.0, n=9, rot=10, jit=0.12)
    _peak_hull(P, rng, 14.0, 10.0, 9.0, 21.0, 13.0, ox=-16.0, oy=-3.0, rot=30, jit=0.12)
    _peak_hull(P, rng, 13.0, 9.5, 8.0, 19.0, 12.0, ox=17.0, oy=-4.0, rot=-20, jit=0.12)
    m.hull("peak", [(-24, -20, 0), (24, -20, 0), (24, 20, 0), (-24, 20, 0), (-12, -9, 16), (12, -9, 16), (12, 9, 16), (-12, 9, 16)])
    m.hull("peak-upper", [(-13, -10, 14), (13, -10, 14), (13, 10, 14), (-13, 10, 14), (-2, -2, 36), (2, -2, 36), (2, 2, 36), (-2, 2, 36)])


def m_peak_top(m):
    rng, P = m.rng, m.part()
    _peak_hull(P, rng, 12.0, 8.5, 12.0, 28.0, 8.0, ridge=1.5, n=8, rot=5, jit=0.12)
    _peak_hull(P, rng, 8.0, 5.5, 7.0, 17.0, 6.0, ox=-6.5, oy=1.0, n=6, rot=40, jit=0.12)
    m.hull("top", [(-11, -9, 0), (11, -9, 0), (11, 9, 0), (-11, 9, 0), (-3, -3, 26), (3, -3, 26), (3, 3, 26), (-3, 3, 26)])


def _ring_block(P, rng, ang, rad, tang, depth, z0, hgt, pal):
    a = math.radians(ang)
    R(P, rng, (tang, depth, hgt), (rad * math.cos(a), rad * math.sin(a), z0), (0, 0, ang + 90), pal=pal, jag=0.03, cuts=0, bevel=0.5, bulge=0.0)


def _polar_glow(G, rng, ang, r0, r1, wid, z0, z1):
    a = math.radians(ang)
    u, v = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
    pts = [u * r + v * s + Vector((0, 0, z)) for r in (r0, r1) for s in (-wid / 2, wid / 2) for z in (z0, z1)]
    G.add_bm(hull_bm(pts), lava_colfn(rng))


def _cone_r(z):
    return 29.0 - 12.0 * z / 30.0


def m_cone_section(m):
    """True truncated cone (r 29 at the foot to 17 at z 30) of rough basalt rings with lava rivers that meander, split and
    end in lava lakes at the foot."""
    rng, P = m.rng, m.part()
    LV = Lava(m)
    zs = [0.0, 6.5, 13.0, 19.5, 26.0, 30.0]
    n = 14
    for k in range(len(zs) - 1):
        z0, z1 = zs[k], zs[k + 1]
        r0, r1 = _cone_r(z0) + 1.0, _cone_r(z1) + 1.0
        rot = rng.uniform(0, 360)
        for sh in (0,):                 # one hull per ring (rings overlap): ridges and hollows instead of one smooth shell
            pts = []
            for i in range(n):
                a = math.radians(rot + sh * 360.0 / n / 2 + 360.0 * i / n + rng.uniform(-6, 6))
                j0, j1 = 1 + rng.uniform(-0.07, 0.05), 1 + rng.uniform(-0.09, 0.04)
                pts.append(Vector((r0 * j0 * math.cos(a), r0 * j0 * math.sin(a), z0 - 0.2)))
                pts.append(Vector((r1 * j1 * math.cos(a), r1 * j1 * math.sin(a), z1 + rng.uniform(-0.3, 0.5))))
            bm = hull_bm(pts)
            bevel_bm(bm, 0.5)
            P.add_bm(bm, facet_colfn(BASALT, rng, contrast=1.7, top_boost=0.12, noise=0.1))
    for ang in range(0, 360, 36):      # boulders and ribs on the flank (not in the river corridors)
        if 225 < ang < 315:
            continue
        a = math.radians(ang + rng.uniform(-8, 8))
        z = rng.uniform(2.0, 20.0)
        r = _cone_r(z) + 0.5
        s = rng.uniform(3.2, 5.0)
        R(P, rng, (s * 1.3, s, s * 0.9), (r * math.cos(a), r * math.sin(a), z), (0, 0, ang), pal=BASALT, jag=0.12, cuts=3, bevel=0.3)

    def river(a0, zs_, hws, amp, ph, h=(1.1, 1.45, 1.8), core=True):
        ctrl, ups = [], []
        for k, (z, hw) in enumerate(zip(zs_, hws)):
            a = math.radians(a0 + amp * math.sin(ph + k * 0.6))
            r = _cone_r(z) + 0.35
            ctrl.append((r * math.cos(a), r * math.sin(a), z, hw))
            ups.append((math.cos(a), math.sin(a), 0.4))
        LV.flow(ctrl, ups=ups, h=h, core=core, spacing=2.6)
    zl = [29.6, 26.0, 22.0, 18.0, 14.0, 10.0, 6.0, 2.4, 0.9]
    river(270, zl, [5.6, 4.6, 5.0, 4.4, 4.8, 4.2, 4.6, 5.2, 5.8], 7, 0.3)
    river(246, [26.0, 22.0, 18.0, 14.0, 10.0, 6.0, 2.4, 0.9], [2.4, 2.6, 2.4, 2.8, 2.6, 2.8, 3.2, 3.6], 6, 1.4, h=(0.9, 1.2, 1.5), core=False)
    river(296, [24.0, 20.0, 16.0, 12.0, 8.0, 4.0, 1.4], [2.6, 2.4, 2.6, 2.4, 2.8, 3.0, 3.6], 6, 4.0, h=(0.9, 1.2, 1.5), core=False)
    river(270, [18.0, 15.0, 12.0, 9.0, 6.0, 3.0, 1.0], [2.2, 2.0, 2.2, 2.0, 2.4, 2.8, 3.4], 5, 2.5, h=(0.9, 1.2, 1.5), core=False)  # branch
    for a, rx, ry in ((270, 7.0, 2.4), (248, 4.6, 2.0), (293, 4.4, 2.0)):
        r = _cone_r(0) - 0.4
        c = Vector((r * math.cos(math.radians(a)), r * math.sin(math.radians(a)), 0.5))
        LV.pool(c, rx, ry, h=(0.8, 1.2, 1.5), imp=(0, 1.2))
        LV.splash(c + Vector((0, 1.6, 0.4)), rx * 0.5, 4, hmax=1.8)
    LV.plate(2.0, -22.0, 1.4, 3.0, 2.2)
    for k in range(3):
        a = math.radians(268 + rng.uniform(-8, 8))
        z = 20.0 - k * 6.5
        r = _cone_r(z) + 1.25
        LV.plate(r * math.cos(a), r * math.sin(a), z + 0.3, 2.4, 2.0, rot=math.degrees(a) + 90)
    ring = lambda r, z: [(r * math.cos(k * math.tau / 12), r * math.sin(k * math.tau / 12), z) for k in range(12)]  # noqa: E731
    m.hull("cone", ring(28.2, 0.0) + ring(17.0, 30.0))
    for a, rx, ry in ((270, 7.0, 2.4), (248, 4.6, 2.0), (293, 4.4, 2.0)):
        r = _cone_r(0) - 0.4
        cx, cy = r * math.cos(math.radians(a)), r * math.sin(math.radians(a))
        m.hull(f"lava-lake {a}", [(cx + sx * rx, cy + sy * ry, z) for z in (0.5, 2.0) for sx in (-1, 1) for sy in (-1, 1)])


def m_crater_top(m):
    """Crater rim with a lava lake that overflows through the front gap, an eruption fountain of nested flames."""
    rng, P = m.rng, m.part()
    LV = Lava(m)
    R(P, rng, (36, 36, 6), (0, 0, 0), pal=BASALT, jag=0.01, cuts=0, bevel=0.4, bulge=0.0, taper=0.2)
    n = 14
    for i in range(n):
        if i in (10, 11):               # front gap for the overflow
            continue
        ang = 360.0 * i / n
        _ring_block(P, rng, ang, 12.6, 2 * math.pi * 12.6 / n * 1.15, 5.0, 5.0, rng.uniform(4.0, 7.0), BASALT)
    flat, lip, slope = (0, 0, 1), (0, -0.6, 0.8), (0, -0.85, 0.5)
    LV.pool((0, 0, 5.4), 11.6, 11.0, h=(1.4, 1.8, 2.2), n=18, imp=(1.5, -1.0))
    LV.flow([(0, -6.0, 6.0, 6.2), (0.4, -11.5, 6.0, 5.6), (0, -14.2, 5.9, 5.4), (0, -15.6, 4.2, 5.2), (0.3, -17.0, 2.2, 5.4), (0, -17.9, 0.7, 5.8)],
            ups=[flat, flat, lip, slope, slope, slope], h=(1.1, 1.45, 1.8), spacing=2.2)
    LV.pool((0, -19.0, 0.4), 6.5, 2.4, h=(0.7, 1.0, 1.3), imp=(0, 0.8))
    for x, y, hgt, r in ((0, 0, 26, 4.4), (-5.0, 2.2, 16, 3.4), (4.8, -2.0, 19, 3.6), (1.6, 5.4, 13, 2.8), (-2.2, -5.0, 12, 2.8), (7.0, 4.0, 9, 2.2), (-7.4, -2.0, 10, 2.4)):
        for part, pal, f, hf in ((LV.edge, LAVA_EDGE, 1.0, 1.0), (LV.body, LAVA_BODY, 0.72, 0.9), (LV.core, LAVA_CORE, 0.42, 0.78)):
            rr = r * f
            pts = [Vector((x + rr * math.cos(k * math.tau / 5), y + rr * math.sin(k * math.tau / 5), 7.0)) for k in range(5)]
            pts += [Vector((x + 0.5 * rr * math.cos(k * math.tau / 5 + 0.5), y + 0.5 * rr * math.sin(k * math.tau / 5 + 0.5), 7.0 + hgt * hf * 0.65)) for k in range(5)]
            pts.append(Vector((x + rng.uniform(-0.6, 0.6), y + rng.uniform(-0.6, 0.6), 7.0 + hgt * hf)))
            part.add_bm(hull_bm(pts), LV.cf(pal))
    for x, y in ((-3.5, 4.0), (4.0, 2.5), (-1.0, -5.5), (5.5, -4.0)):
        LV.plate(x, y, 6.2, 2.6, 2.2)
    m.hull("base", [(-17, -17, 0), (17, -17, 0), (17, 17, 0), (-17, 17, 0), (-14, -14, 5.2), (14, -14, 5.2), (14, 14, 5.2), (-14, 14, 5.2)])
    for i in range(n):      # rim blocks one by one, so the lake basin and the front gap stay open
        if i in (10, 11):
            continue
        a = math.radians(360.0 * i / n)
        u, v = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        tw = 2 * math.pi * 12.6 / n * 0.6
        m.hull(f"rim-{i}", [u * (12.6 + du) + v * dv + Vector((0, 0, z)) for du in (-2.5, 2.5) for dv in (-tw, tw) for z in (5.0, 11.0)])
    m.hull("lava-lake", [(-10.5, -10.5, 5.2), (10.5, -10.5, 5.2), (10.5, 10.5, 5.2), (-10.5, 10.5, 5.2),
                         (-10.5, -10.5, 7.8), (10.5, -10.5, 7.8), (10.5, 10.5, 7.8), (-10.5, 10.5, 7.8)])
    m.hull("lava-overflow", [(-5.2, -6.0, 5.2), (5.2, -6.0, 5.2), (-5.4, -17.9, 0.6), (5.4, -17.9, 0.6),
                             (-5.2, -6.0, 7.8), (5.2, -6.0, 7.8), (-5.4, -17.9, 3.0), (5.4, -17.9, 3.0)])


class Stream(Lava):
    """Water built like the lava flows: blue edge, water body, white foam core (non-neon, Water material)."""
    PALS = ({"dark": "#16609F", "mid": "#1F78C8", "light": "#3FA6EA"}, WATER, FOAM)

    def __init__(self, m):
        self.m, self.rng = m, m.rng
        self.edge, self.body, self.core = m.part("Water Edge"), m.part("Water"), m.part("Water Foam")
        self.rock = m.part()


ROCK_ORG = dict(ROCK)      # same colours as ROCK, but not the 'hard masonry' branch (rounded, irregular, faceted)


def m_rock_massif(m):
    """One massive rocky peak with snow on its ridges instead of separate spikes (not walkable)."""
    rng, P = m.rng, m.part()
    _peak_hull(P, rng, 25.0, 18.0, 20.0, 58.0, 33.0, ridge=4.0, n=11, rot=10, jit=0.14)
    _peak_hull(P, rng, 15.0, 10.5, 11.0, 34.0, 19.0, ox=-14.0, oy=-5.0, n=9, rot=35, jit=0.14)
    _peak_hull(P, rng, 14.0, 10.0, 10.0, 30.0, 17.0, ox=15.0, oy=-6.0, n=9, rot=-20, jit=0.14)
    _peak_hull(P, rng, 13.0, 9.0, 10.0, 42.0, 24.0, ox=4.0, oy=11.0, n=8, rot=50, jit=0.14)
    _peak_hull(P, rng, 11.0, 7.5, 8.0, 24.0, 14.0, ox=-6.0, oy=-14.0, n=8, rot=15, jit=0.14)
    ring = lambda r, z, k=10, ph=0.0: [(r * math.cos(ph + i * math.tau / k), 0.9 * r * math.sin(ph + i * math.tau / k), z) for i in range(k)]  # noqa: E731
    m.hull("massif-base", ring(26.0, 0.0) + ring(17.0, 18.0))
    m.hull("massif-upper", ring(17.0, 16.0, 8, 0.3) + ring(6.0, 40.0, 6) + [(0, 0, 58.0)])


def m_organic_cliff(m):
    """Irregular, tilted cliff chunks with overhangs, moss on the ledges; the proxy is a sloped hull (ramp-like face)."""
    rng, P = m.rng, m.part()
    for row, z in enumerate((0.0, 7.5, 14.5, 21.0)):
        x = -17.0 + rng.uniform(0, 2)
        while x < 15.0 - row * 1.5:
            sx, sy, sz = rng.uniform(8.5, 12.5) - row, rng.uniform(8.0, 11.0) - row * 0.5, rng.uniform(8.0, 10.5)
            cx, cy = x + sx / 2 + row * 0.8, 2.5 + row * 0.9 + rng.uniform(-1.8, 1.0)
            R(P, rng, (sx, sy, sz), (cx, cy, z), (rng.uniform(-6, 6), rng.uniform(-6, 6), rng.uniform(-25, 25)), pal=ROCK_ORG, jag=0.1, cuts=4, bevel=0.5)
            if rng.random() < 0.85:
                R(P, rng, (sx * 0.8, sy * 0.7, 1.2), (cx, cy - 0.4, z + sz - 0.5), (0, 0, rng.uniform(0, 360)), jag=0.12, cuts=1, bevel=0.35,
                  colfn=grass_colfn(rng), bulge=0.03, poke=False)
            x += sx * 0.82
    R(P, rng, (29.2, 8.4, 28.4), (0.3, 4.6, 0.37), (0, 0, 2.0), pal=ROCK_ORG, jag=0.03, cuts=2, bevel=0.5)           # core so that no gaps show
    R(P, rng, (31, 10, 2.4), (0.2, 0.7, 29.13), (0, 0, 3.0), jag=0.05, cuts=1, bevel=0.5, colfn=grass_colfn(rng), bulge=0.02, poke=False)
    m.hull("cliff", [(-16, -6.5, 0), (16, -6.5, 0), (16, 8, 0), (-16, 8, 0), (-14.5, -2.0, 15.0), (14.5, -2.0, 15.0), (-14, -0.5, 31), (14, -0.5, 31),
                     (-14, 8, 31), (14, 8, 31)])


def m_uneven_ground(m):
    """Walkable uneven grass ground plate with low mounds and rocks (not flat): 32 x 32, mounds up to ~4 studs."""
    rng, P = m.rng, m.part()
    R(P, rng, (31, 31, 2.6), (0, 0, 0), pal=SOIL, jag=0.03, cuts=1, bevel=0.5, colfn=facet_colfn(SOIL, rng, contrast=1.1, noise=0.05), poke=False)
    for x, y, w, d, h in ((-6, -6, 17, 15, 2.6), (7, 6, 16, 15, 3.2), (-8, 9, 13, 12, 2.0), (8, -9, 12, 12, 2.2), (0, 0, 14, 12, 3.6)):
        R(P, rng, (w, d, h), (x, y, 1.6), (rng.uniform(-3, 3), rng.uniform(-3, 3), rng.uniform(0, 360)), jag=0.05, cuts=2, bevel=0.8,
          colfn=grass_colfn(rng), bulge=0.04, poke=False)
    for _ in range(5):
        tuft(P, rng, rng.uniform(-13, 13), rng.uniform(-13, 13), 4.2, 1.0)
    pebbles(P, rng, 5, (-13, 13, -13, 13), 4.0, pal=ROCK_ORG)
    m.hull("ground", [(-15.5, -15.5, 0), (15.5, -15.5, 0), (15.5, 15.5, 0), (-15.5, 15.5, 0), (-14.5, -14.5, 3.2), (14.5, -14.5, 3.2), (14.5, 14.5, 3.2), (-14.5, 14.5, 3.2)])
    m.hull("mound", [(-7, -6, 3.0), (7, -6, 3.0), (7, 6, 3.0), (-7, 6, 3.0), (-5, -4, 5.0), (5, -4, 5.0), (5, 4, 5.0), (-5, 4, 5.0)])


def m_stream_pool(m):
    """Stream with foam edges that widens into a pool, between mossy bank rocks (for the waterfall, under the bridge)."""
    rng, P = m.rng, m.part()
    W = Stream(m)

    def inside(p):                               # bank rocks stay in the 28 x 40 x 8 footprint, so the ground slab is not scaled down
        return Vector((max(-14.0, min(14.0, p.x)), max(-20.0, min(20.0, p.y)), min(8.0, p.z)))
    R(P, rng, (28, 40, 2.0), (0, 0, 0), pal=SOIL, jag=0.02, cuts=0, bevel=0.5, colfn=facet_colfn(SOIL, rng, contrast=1.1, noise=0.05), poke=False, bulge=0.0, clamp=inside)
    zb = 1.7
    W.flow([(0, 18.7, zb, 5.0), (-1.2, 12.0, zb, 5.8), (1.2, 4.0, zb, 5.2), (0, -3.0, zb, 6.5), (0, -9.0, zb, 8.5)], h=(0.55, 0.8, 1.0), spacing=3.0, embed=0.3)
    W.pool((0, -11.5, zb), 8.8, 7.0, h=(0.6, 0.9, 1.1), imp=(0, 2.0))
    W.flow([(0, -14.5, zb, 7.0), (0.8, -17.0, zb, 6.0), (0, -18.7, zb, 5.0)], h=(0.55, 0.8, 1.0), spacing=3.0, embed=0.3)
    W.splash((0, 14.0, zb), 3.0, 4, hmax=1.2)
    for sgn in (-1, 1):
        y = -18.0
        while y < 18.0:
            sx, sy, sz = rng.uniform(5.0, 7.0), rng.uniform(6.0, 8.5), rng.uniform(3.5, 6.0)
            R(P, rng, (sx, sy, sz), (sgn * (10.4 + rng.uniform(0, 1.5)), y + sy / 2, 1.6), (0, 0, rng.uniform(-20, 20)), pal=ROCK_ORG, jag=0.1, cuts=3, bevel=0.5, clamp=inside)
            R(P, rng, (sx * 0.8, sy * 0.7, 1.0), (sgn * (10.4 + rng.uniform(0, 1.5)), y + sy / 2, 1.6 + sz - 0.4), jag=0.1, cuts=1, bevel=0.3,
              colfn=grass_colfn(rng), bulge=0.03, poke=False, clamp=inside)
            y += sy * 0.9
    pebbles(P, rng, 5, (-9, 9, -18, 18), 1.6, pal=ROCK_ORG)
    m.box("floor", (-14, -20, 0), (14, 20, 2.0))
    m.hull("bank-left", [(-14, -20, 0), (-9.2, -20, 0), (-9.2, 20, 0), (-14, 20, 0), (-13.5, -19, 6.5), (-10.0, -19, 6.5), (-10.0, 19, 6.5), (-13.5, 19, 6.5)])
    m.hull("bank-right", [(9.2, -20, 0), (14, -20, 0), (14, 20, 0), (9.2, 20, 0), (10.0, -19, 6.5), (13.5, -19, 6.5), (13.5, 19, 6.5), (10.0, 19, 6.5)])


MODULES = [
    ("ENV-601", "rock_block", "Robelior rock block", (16, 16, 16), "Chunky faceted grey-blue rock block (sheet: Felsblock 4x4x4)", "rock", ["mountain", "block"], m_rock_block),
    ("ENV-602", "cliff_wall", "Robelior cliff wall", (32, 16, 32), "Stepped cliff wall with grass terraces (sheet: Felswand 8x4x8)", "rock", ["mountain", "cliff"], m_cliff_wall),
    ("ENV-603", "grass_terrace", "Robelior grass terrace plate", (32, 32, 8), "Walkable grass terrace plate with rock rim and overhang (sheet: Terrain-Plate 8x8x2)", "terrain", ["mountain", "terrace"], m_grass_terrace),
    ("ENV-604", "rock_stairs", "Robelior rock stairs", (16, 32, 16), "Rock stairs, 13 studs walkable (13.0 clear), 26.6 degrees (sheet: Treppe 4x8x4)", "terrain", ["mountain", "stairs", "path"], m_rock_stairs),
    ("ENV-605", "cave_entrance", "Robelior cave entrance", (32, 24, 24), "Cave entrance with timber supports and warm lanterns, 14.6x14.7 studs clear (sheet: Hoehlen-Eingang 8x6x6)", "structure", ["mountain", "cave", "timber"], m_cave_entrance),
    ("ENV-606", "rock_arch", "Robelior rock arch", (32, 16, 24), "Natural rock arch of overlapping rock chunks with grass crown, 17 studs wide opening (sheet: Fels-Bogen 8x4x6)", "rock", ["mountain", "arch"], m_rock_arch),
    ("ENV-607", "wooden_bridge", "Robelior wooden bridge", (32, 16, 16), "Heavy timber trestle bridge with 12 stud deck and rails (sheet: Bruecke 8x4x4)", "structure", ["mountain", "bridge", "timber"], m_wooden_bridge),
    ("ENV-608", "waterfall", "Robelior waterfall piece", (32, 24, 32), "Rock cleft with a two-stage blue-white waterfall and splash pool (sheet: Wasserfall-Modul 8x8x8)", "terrain", ["mountain", "water", "waterfall"], m_waterfall),
    ("ENV-609", "basalt_rock", "Robelior basalt rock", (24, 20, 18), "Dark basalt rock cluster with glowing lava seams (sheet: Vulkan basalt rock)", "rock", ["volcano", "basalt", "lava"], m_basalt_rock),
    ("ENV-610", "lava_channel", "Robelior lava channel", (24, 32, 8), "Basalt-banked braided lava channel with island, side tongue and crust plates (sheet: Lava-Kanal 4x2x1)", "terrain", ["volcano", "lava"], m_lava_channel),
    ("ENV-611", "lavafall", "Robelior lavafall", (24, 24, 28), "Basalt cliff with a two-stage lava fall, splash pools and a lava lake (sheet: Lavafall)", "terrain", ["volcano", "lava", "lavafall"], m_lavafall),
    ("ENV-612", "crystal_cluster", "Robelior crystal cluster", (16, 16, 24), "Red glowing crystal cluster on basalt (sheet: Kristall-Fels 2x2x4)", "rock", ["volcano", "crystal"], m_crystal_cluster),
    ("ENV-613", "boulder_cluster", "Robelior boulder cluster", (24, 20, 10), "Grey-blue boulder cluster with a grass-capped top (extra)", "rock", ["mountain", "boulder"], m_boulder_cluster),
    ("ENV-614", "pine_stand", "Robelior pine stand", (24, 24, 26), "Five stand-in pines (reuse of ironpeak pine_tier) on a small rock, for scale and renders (extra)", "vegetation", ["mountain", "pine", "stand-in"], m_pine_stand),
    ("ENV-615", "terrace_tier", "Robelior terrace tier", (32, 48, 16), "Stackable grass-capped masonry terrace tier, 32x48 studs, walkable top at 16 studs (stack for a mountain)", "terrain", ["mountain", "terrace", "tier"], m_terrace_tier),
    ("ENV-616", "basalt_tier", "Robelior basalt tier", (32, 48, 16), "Stackable bare basalt terrace tier, 32x48 studs, walkable top at 16 studs, no grass", "terrain", ["volcano", "terrace", "tier", "basalt"], m_basalt_tier),
    ("ENV-617", "lava_tier", "Robelior lava tier", (32, 48, 16), "Basalt tier with a meandering ~14-17 stud wide lava stream (edge/body/core, crust plates) over the top, rounded lip, three falls, lava lake at the foot (stack for terrace falls); lava hazard hull proxies", "terrain", ["volcano", "terrace", "tier", "lava"], m_lava_tier),
    ("ENV-618", "rock_peak", "Robelior rock peak", (54, 40, 38), "Rocky mountain peak with snow-dusted top, about 58x46x39 studs; not walkable, stack with the peak top", "rock", ["mountain", "peak", "snow"], m_rock_peak),
    ("ENV-619", "peak_top", "Robelior peak top", (28, 24, 28), "Snow-capped summit piece to stack on the rock peak", "rock", ["mountain", "peak", "snow"], m_peak_top),
    ("ENV-620", "cone_section", "Robelior cone section", (58, 58, 30), "True truncated basalt cone (foot radius 29, top 17) of overlapping rough rings with meandering, branching lava rivers that end in lava lakes at the foot", "rock", ["volcano", "cone", "lava"], m_cone_section),
    ("ENV-621", "crater_top", "Robelior crater top", (36, 36, 33), "Crater rim with a lava lake that overflows through a front gap, nested eruption flames, sits on the cone section", "rock", ["volcano", "crater", "lava"], m_crater_top),
    ("ENV-622", "rock_massif", "Robelior rock massif", (56, 50, 58), "One massive rocky peak with snow on its ridges (replaces the separate spikes); not walkable", "rock", ["mountain", "peak", "snow", "massif"], m_rock_massif),
    ("ENV-623", "organic_cliff", "Robelior organic cliff", (32, 16, 32), "Irregular tilted cliff chunks with overhangs and moss on the ledges, sloped hull proxy", "rock", ["mountain", "cliff", "moss"], m_organic_cliff),
    ("ENV-624", "uneven_ground", "Robelior uneven ground", (32, 32, 8), "Walkable uneven grass ground plate with low mounds, hull proxies", "terrain", ["mountain", "terrain", "uneven"], m_uneven_ground),
    ("ENV-625", "stream_pool", "Robelior stream and pool", (28, 40, 8), "Foam-edged stream widening into a pool between mossy banks, to run from the waterfall under the bridge", "terrain", ["mountain", "water", "stream", "pool"], m_stream_pool),
]


import robelior_cone  # noqa: E402  (sibling file; the cone sectors are generated, ids from ENV-626)
MODULES += robelior_cone.entries(sys.modules[__name__])
import robelior_volcano_kit  # noqa: E402  (sibling file; volcano adventure modules, ids from ENV-664)
MODULES += robelior_volcano_kit.entries(sys.modules[__name__])
import robelior_ridge_kit  # noqa: E402  (sibling file; mountain chain modules, ids from ENV-684)
MODULES += robelior_ridge_kit.entries(sys.modules[__name__])
import robelior_cliff_kit  # noqa: E402  (sibling file; gate cliff modules, ids from ENV-710)
MODULES += robelior_cliff_kit.entries(sys.modules[__name__])


def build_module(entry, **kw):
    mid, key, name, nominal, summary, cat, tags, fn = entry
    m = Module(mid, key, name, nominal, summary, cat, tags)
    fn(m, **kw) if kw else fn(m)
    m.finish()
    return m


# ------------------------------------------------------------------ blender objects
_MATS = {}


def vc_material(name, neon=None, rough=0.9, emit_color="#FF7A14"):
    if name in _MATS:
        return _MATS[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bs = nt.nodes.new("ShaderNodeBsdfPrincipled")
    at = nt.nodes.new("ShaderNodeAttribute")
    at.attribute_name = "Col"
    at.attribute_type = "GEOMETRY"
    nt.links.new(at.outputs["Color"], bs.inputs["Base Color"])
    nt.links.new(bs.outputs["BSDF"], out.inputs["Surface"])
    bs.inputs["Roughness"].default_value = rough
    bs.inputs["Metallic"].default_value = 0.0
    if neon:
        bs.inputs["Emission Color"].default_value = (*_lin(emit_color), 1.0)
        bs.inputs["Emission Strength"].default_value = neon
        nt.links.new(at.outputs["Color"], bs.inputs["Emission Color"])
    mat.diffuse_color = (0.6, 0.6, 0.6, 1.0)
    mat["eldoria_neon"] = bool(neon)
    _MATS[name] = mat
    return mat


def role_material(role):
    role = role.split(" ")[0]
    if role == "Rock":
        return vc_material("Robelior | stylized")
    if role == "Water":
        return vc_material("Robelior | water", rough=0.3)
    if role == "Lava_Neon":
        return vc_material("Robelior | lava glow_Neon", neon=3.0, emit_color="#FF7A14")
    if role == "LavaCore_Neon":
        return vc_material("Robelior | lava core glow_Neon", neon=4.5, emit_color="#FFE156")
    if role == "LavaEdge_Neon":
        return vc_material("Robelior | lava edge glow_Neon", neon=2.2, emit_color="#D93C0E")
    if role == "Crystal_Neon":
        return vc_material("Robelior | crystal glow_Neon", neon=1.1, rough=0.35, emit_color="#C4162F")
    if role == "Lantern_Neon":
        return vc_material("Robelior | lantern glow_Neon", neon=5.0, emit_color="#FFB349")
    raise KeyError(role)


def make_mesh(name, part, scale=S, mat=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v * scale) for v in part.V], [], part.T)
    me.update()
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    data = []
    for col in part.col:
        lin = C.rgb(col)
        for _ in range(3):
            data.extend((lin[0], lin[1], lin[2], 1.0))
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0
    if mat:
        me.materials.append(mat)
    me.shade_flat()
    return me


def make_objects(m, collection, parent=None, scale=S):
    out = []
    for role, part in m.parts.items():
        if not part.V:
            continue
        me = make_mesh(f"{m.name} | {role}", part, scale, role_material(role))
        ob = bpy.data.objects.new(me.name, me)
        collection.objects.link(ob)
        if parent is not None:
            ob.parent = parent
            ob.matrix_parent_inverse = Matrix.Identity(4)
        out.append(ob)
    return out


def hull_mesh_from_points(name, pts, scale=S):
    bm = bmesh.new()
    vs = [bm.verts.new(p * scale) for p in pts]
    bmesh.ops.convex_hull(bm, input=vs)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return me


# ------------------------------------------------------------------ checks
def hull_planes(me):
    pl = []
    for p in me.polygons:
        c = Vector(p.center)
        pl.append((Vector(p.normal), c))
    return pl


def inside_hull(planes, pt, eps=1e-4):
    return all(n.dot(pt - c) < -eps for n, c in planes)


def bvh_of(objs):
    deps = bpy.context.evaluated_depsgraph_get()
    verts, polys = [], []
    for o in objs:
        eo = o.evaluated_get(deps)
        me = eo.to_mesh()
        base = len(verts)
        mw = o.matrix_world
        verts += [mw @ v.co for v in me.vertices]
        polys += [tuple(base + i for i in p.vertices) for p in me.polygons]
        eo.to_mesh_clear()
    return BVHTree.FromPolygons(verts, polys)


PROBLEMS = []


def req(cond, msg):
    if not cond:
        PROBLEMS.append(msg)


def check_module(m, root_obj, visual_objs, col_objs, report):
    """Generator assertions: stream size, triangle limits, open passages."""
    r = {"id": m.id, "key": m.key, "name": m.name, "extent_studs": [round(v, 2) for v in m.size],
         "nominal_studs": list(m.nominal), "meshes": {}, "proxies": []}
    ok = True
    total = 0
    for ob in visual_objs:
        me = ob.data
        me.calc_loop_triangles()
        n = len(me.loop_triangles)
        total += n
        ext = [max(v.co[i] for v in me.vertices) - min(v.co[i] for v in me.vertices) for i in range(3)]
        r["meshes"][ob.name.split(" | ")[-1]] = {"triangles": n, "extent_studs": [round(e * K, 2) for e in ext]}
        req(n <= TRI_LIMIT_MESH, f"{m.id} {ob.name}: {n} tris > {TRI_LIMIT_MESH}")
        req(max(ext) * K < STREAM_LIMIT, f"{m.id} {ob.name}: extent {max(ext) * K:.1f} studs >= {STREAM_LIMIT}")
    req(max(m.size) < STREAM_LIMIT, f"{m.id} extent {max(m.size):.1f} >= {STREAM_LIMIT}")
    r["triangles"] = total
    lim = getattr(m, "tri_limit", None)
    req(lim is None or total <= lim, f"{m.id}: {total} tris in the module > {lim}")
    for c in col_objs:
        c.data.calc_loop_triangles()
        r["proxies"].append({"name": c.name, "triangles": len(c.data.loop_triangles)})
    # passages: no proxy blocks a 12 x 12 stud passage; no visual triangle inside the passage volume
    r["passages"] = []
    for ps in m.passages:
        lo, hi = ps["lo"], ps["hi"]
        planes = [hull_planes(c.data) for c in col_objs]
        planes = [[(n, (c - root_obj.location)) for n, c in pl] for pl in planes]
        blocked = 0
        samples = 0
        x = lo.x
        while x <= hi.x + 1e-6:
            y = lo.y
            while y <= hi.y + 1e-6:
                z = lo.z
                while z <= hi.z + 1e-6:
                    pt = Vector((x, y, z)) * S
                    samples += 1
                    if any(inside_hull(pl, pt) for pl in planes):
                        blocked += 1
                    z += 1.5
                y += 2.0
            x += 1.5
        ray_hits = 0
        bv = bvh_of(visual_objs)
        ymax = ps.get("rays_to", hi.y)
        xz = []
        x = lo.x
        while x <= hi.x + 1e-6:
            z = lo.z
            while z <= hi.z + 1e-6:
                xz.append((x, z))
                z += 1.5
            x += 1.5
        for x, z in xz:
            o = root_obj.location + Vector((x, lo.y, z)) * S
            h = bv.ray_cast(o, Vector((0, 1, 0)), (ymax - lo.y) * S)
            if h[0] is not None:
                ray_hits += 1
        r["passages"].append({"name": ps["name"], "samples": samples, "blocked_by_proxy": blocked, "visual_ray_hits": ray_hits,
                              "box_studs": [[round(v, 2) for v in lo], [round(v, 2) for v in hi]]})
        req(blocked == 0, f"{m.id}: {blocked} of {samples} passage samples inside a collision proxy")
        req(ray_hits == 0, f"{m.id}: {ray_hits} visual rays blocked in the passage")
    if hasattr(m, "ramp"):
        rp = m.ramp
        slope = math.degrees(math.atan2(rp["rise"], rp["run"]))
        r["ramp"] = {"slope_deg": round(slope, 1), "riser_studs": rp["rise"], "tread_studs": rp["run"], "steps": rp["steps"],
                     "walk_width_studs": rp["walk_width"]}
        req(slope <= 45.0 and rp["rise"] <= 2.0 and rp["walk_width"] >= 12.0, f"{m.id}: ramp limits")
    if hasattr(m, "deck"):
        r["deck"] = m.deck
        req(m.deck["width"] >= 12.0, f"{m.id}: deck width")
    report.append(r)
    return r


# ------------------------------------------------------------------ GLB export at stud scale
def _linear_to_srgb(v):
    return 12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055


def _colour_to_srgb(me):
    """Export copies only: the scene stores linear vertex colours (for Blender shading), but Roblox reads COLOR_0 as sRGB, so the
    copy gets the sRGB values (as the other generators write them). A FLOAT_COLOR attribute is written as it is, no second conversion.
    Meshes without 'Col' (collision) are left alone; the scene meshes are never touched."""
    ca = me.color_attributes.get("Col")
    if ca is None:
        return
    assert ca.data_type == "FLOAT_COLOR" and ca.domain == "CORNER", f"{me.name}: Col is {ca.data_type}/{ca.domain}"
    n = len(ca.data)
    buf = [0.0] * (4 * n)
    ca.data.foreach_get("color", buf)
    for i in range(0, 4 * n, 4):
        for k in range(3):
            buf[i + k] = _linear_to_srgb(buf[i + k])
    ca.data.foreach_set("color", buf)


def _export_copies(objs, xform, path):
    """Export transformed copies of objs as one GLB with exact node names (the originals are renamed during the export
    and restored afterwards, so Blender does not add .001 to the copies)."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    coll = bpy.data.collections.new(f"glb | {path.stem}")
    bpy.context.scene.collection.children.link(coll)
    tmp = []
    orig_names = [(ob, ob.name) for ob in objs]
    try:
        for i, (ob, _nm) in enumerate(orig_names):
            ob.name = f"~orig{i}~{_nm}"
        for ob, nm in orig_names:
            me = ob.data.copy()
            me.transform(xform)
            _colour_to_srgb(me)
            n = bpy.data.objects.new(nm, me)
            assert n.name == nm, f"node name not exact: {n.name} != {nm}"
            coll.objects.link(n)
            tmp.append(n)
        bpy.ops.object.select_all(action="DESELECT")
        for n in tmp:
            n.select_set(True)
        bpy.context.view_layer.objects.active = tmp[0]
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_apply=False,
                                  export_materials="EXPORT", export_yup=True, export_vertex_color="MATERIAL",
                                  export_active_vertex_color_when_no_material=True, export_attributes=True)
    finally:
        for n in tmp:
            me = n.data
            bpy.data.objects.remove(n)
            bpy.data.meshes.remove(me)
        bpy.data.collections.remove(coll)
        for ob, nm in orig_names:
            ob.name = nm
    return [nm for _ob, nm in orig_names]


def _expected_bounds_yup(meshes_world_pts):
    """glTF Y-up bounds (x, z, -y) of an iterable of studs-space points given in Blender axes."""
    pts = list(meshes_world_pts)
    lo = [min(p[0] for p in pts), min(p[2] for p in pts), min(-p[1] for p in pts)]
    hi = [max(p[0] for p in pts), max(p[2] for p in pts), max(-p[1] for p in pts)]
    return lo, hi


def glb_bounds_and_nodes(path):
    data = Path(path).read_bytes()
    jlen, _t = struct.unpack_from("<II", data, 12)
    js = json.loads(data[20:20 + jlen].decode("utf-8"))
    lo, hi = [1e9] * 3, [-1e9] * 3
    for me in js["meshes"]:
        for p in me["primitives"]:
            acc = js["accessors"][p["attributes"]["POSITION"]]
            for i in range(3):
                lo[i] = min(lo[i], acc["min"][i])
                hi[i] = max(hi[i], acc["max"][i])
    # node transforms must be identity (bounds above are mesh space)
    for nd in js["nodes"]:
        assert "rotation" not in nd and "matrix" not in nd, f"node rotation/matrix {nd}"
        assert nd.get("translation", [0, 0, 0]) == [0, 0, 0] and nd.get("scale", [1, 1, 1]) == [1, 1, 1], f"node transform {nd}"
    return lo, hi, [nd.get("name") for nd in js["nodes"] if "mesh" in nd]


def export_glb(m, root_obj, visual_objs, path):
    """Visual GLB at stud scale. Visual meshes are already local to the module pivot (parented to the root with an
    identity inverse), so only the scale is applied; the library grid position must NOT be subtracted."""
    for ob in visual_objs:
        assert ob.matrix_basis.is_identity, f"{m.id}: {ob.name} matrix_basis is not identity"
        assert ob.matrix_parent_inverse.is_identity, f"{m.id}: {ob.name} matrix_parent_inverse is not identity"
    names = _export_copies(visual_objs, Matrix.Scale(K, 4), path)
    exp = _expected_bounds_yup(v.co * K for ob in visual_objs for v in ob.data.vertices)
    lo, hi, nodes = glb_bounds_and_nodes(path)
    for i in range(3):
        assert abs(lo[i] - exp[0][i]) < 0.02 and abs(hi[i] - exp[1][i]) < 0.02, f"{m.id}: GLB bounds {lo} {hi} != local bounds {exp}"
    assert sorted(nodes) == sorted(names), f"{m.id}: node names {nodes} != {names}"
    return glb_report(path)


def export_collision_glb(m, root_obj, col_objs, path, visual_bounds=None):
    """Collision GLB at stud scale, pivot-relative. Collision meshes carry the library grid location in their vertices,
    so the root location is subtracted (in metres) before scaling."""
    xf = Matrix.Scale(K, 4) @ Matrix.Translation(-root_obj.location)
    names = _export_copies(col_objs, xf, path)
    exp = _expected_bounds_yup((c.data.vertices[i].co - root_obj.location) * K for c in col_objs for i in range(len(c.data.vertices)))
    lo, hi, nodes = glb_bounds_and_nodes(path)
    for i in range(3):
        assert abs(lo[i] - exp[0][i]) < 0.02 and abs(hi[i] - exp[1][i]) < 0.02, f"{m.id}: collision bounds {lo} {hi} != {exp}"
    assert sorted(nodes) == sorted(names), f"{m.id}: collision node names differ"
    if visual_bounds is not None:
        vlo, vhi = visual_bounds
        for i in range(3):
            assert lo[i] <= vhi[i] + 1.0 and hi[i] >= vlo[i] - 1.0, f"{m.id}: collision does not overlap visual on axis {i}: {lo} {hi} vs {vlo} {vhi}"
    return {"bounds_lo": lo, "bounds_hi": hi, "nodes": nodes}


def glb_report(path):
    data = Path(path).read_bytes()
    jlen, _t = struct.unpack_from("<II", data, 12)
    js = json.loads(data[20:20 + jlen].decode("utf-8"))
    prims = [p for me in js["meshes"] for p in me["primitives"]]
    cols = sum(1 for p in prims if "COLOR_0" in p["attributes"])
    lo = [1e9] * 3
    hi = [-1e9] * 3
    for p in prims:
        acc = js["accessors"][p["attributes"]["POSITION"]]
        for i in range(3):
            lo[i] = min(lo[i], acc["min"][i])
            hi[i] = max(hi[i], acc["max"][i])
    try:
        shown = str(Path(path).resolve().relative_to(REPO)).replace("\\", "/")
    except ValueError:
        shown = str(Path(path).resolve()).replace("\\", "/")
    return {"file": shown, "primitives": len(prims), "with_COLOR_0": cols,
            "extent_glb_units_yup": [round(hi[i] - lo[i], 2) for i in range(3)], "materials": [mt["name"] for mt in js.get("materials", [])]}


# ------------------------------------------------------------------ main
def lod1_stats(visual_objs):
    """Decimated copies (ratio 0.5) for the LOD1 collection; returns (objects, triangles)."""
    out, tris = [], 0
    for ob in visual_objs:
        tmp = ob.copy()
        tmp.data = ob.data.copy()
        bpy.context.scene.collection.objects.link(tmp)
        md = tmp.modifiers.new("dec", "DECIMATE")
        md.ratio = 0.5
        deps = bpy.context.evaluated_depsgraph_get()
        eo = tmp.evaluated_get(deps)
        me = bpy.data.meshes.new_from_object(eo)
        me.name = ob.name + " LOD1"
        bpy.data.objects.remove(tmp)
        o2 = bpy.data.objects.new(me.name, me)
        o2.location = ob.matrix_world.translation
        me.calc_loop_triangles()
        tris += len(me.loop_triangles)
        out.append(o2)
    return out, tris


def run(args):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = C.new_library()
    col_coll = bpy.data.collections.new(f"{KIT} | collision")
    bpy.context.scene.collection.children.link(col_coll)
    lod_coll = bpy.data.collections.new(f"{KIT} | LOD1")
    bpy.context.scene.collection.children.link(lod_coll)
    report, specs = [], []
    cols = 5
    spacing = 15.0
    for i, entry in enumerate(MODULES):
        m = build_module(entry)
        loc = Vector(((i % cols) * spacing, (i // cols) * spacing, 0.0))
        tot_budget = TRI_LIMIT_MESH
        a = C.begin_asset(lib, m.id, m.name, kind="ENV", location=loc, origin="ground", max_tris=tot_budget * 2,
                          solid=True, props={
                              "eldoria_world": "robelior", "provenance": "procedural",
                              "unit_scale": "authored in studs, stored in metres (1 unit = 1 m); GLB export scaled by 1/0.28 (1 unit = 1 stud)",
                              "roblox_import": "GLB at stud scale, vertex colours (COLOR_0), static, anchored; _Neon meshes: set Material Neon; use the collision proxies",
                              "eldoria_seed": f"random.Random(crc32('{KIT}:{m.key}'))"})
        visual = make_objects(m, a.collection, a.root)
        a.objects += visual
        # collision proxies in world space (module location applied)
        cobjs = []
        for k, (nm, pts, kind) in enumerate(m.proxies):
            me = hull_mesh_from_points(f"COL {m.name} {nm}", pts)
            me.transform(Matrix.Translation(loc))
            co = bpy.data.objects.new(me.name, me)
            col_coll.objects.link(co)
            co.hide_render = True
            co.display_type = "WIRE"
            co["eldoria_collision_for"] = m.id
            co["eldoria_collision_fidelity"] = kind
            cobjs.append(co)
        bpy.context.view_layer.update()
        res = check_module(m, a.root, visual, cobjs, report)
        lo_objs, lt = lod1_stats(visual)
        for o in lo_objs:
            lod_coll.objects.link(o)
            o.hide_render = True
        res["lod1_triangles"] = lt
        specs.append((m, res))
        m._root = a.root
        m._visual = visual
        m._col = cobjs
    for c in (col_coll, lod_coll):
        c.hide_render = True
    bpy.context.view_layer.update()
    qa = []
    for coll in lib.children:
        q = C.check_asset(coll)
        qa.append(q)
    return lib, specs, report, qa


def _proxy_summary(m):
    """proxy names grouped by prefix: 'flank x48 (Hull)' instead of 48 numbered names"""
    groups = {}
    for n, _p, k in m.proxies:
        base = n.rsplit("-", 1)[0] if n.rsplit("-", 1)[-1].isdigit() else n
        groups.setdefault((base, k), 0)
        groups[(base, k)] += 1
    return ", ".join(f"{b} ({k})" if c == 1 else f"{b} x{c} ({k})" for (b, k), c in groups.items())


def write_outputs(lib, specs, report, qa, args):
    blend = REPO / "assets/source" / BLEND_NAME
    if blend.exists() and not args["replace"]:
        raise SystemExit(f"refusing to overwrite {blend} (use --replace)")
    # spec
    assets = []
    qmap = {q["root"].split(" | ", 1)[1]: q for q in qa}
    for m, res in specs:
        q = qmap[m.name]
        assert q["ok"], (m.id, q["issues"])
        dims_m = [round(v * S, 3) for v in m.size]
        assets.append({
            "id": m.id, "kind": "ENV", "name": m.name, "category": "environment", "status": "new-v1",
            "owner": "robelior (tools/gen/robelior_rock.py)", "provenance": "procedural",
            "budget": "hero (up to 3000 triangles for the whole module)" if hasattr(m, "tri_limit") else "hero (module with up to 3000 triangles per mesh)", "origin": "ground",
            "grid": (f"no nominal size (volcano cone sector, ring {m.placement_info['ring']}); measured {', '.join(str(round(v, 1)) for v in m.size)} studs"
                     if getattr(m, "nofit", False) else
                     f"nominal {m.nominal[0]}x{m.nominal[1]}x{m.nominal[2]} studs ({m.grid_note if hasattr(m, 'grid_note') else '16 stud raster' if hasattr(m, 'tri_limit') else 'concept-sheet size x 4 studs'}); measured {', '.join(str(round(v, 1)) for v in m.size)} studs"),
            "maxTriangles": getattr(m, "tri_limit", 6000), "triangles": q["tris"], "materials": len(q["materials"]),
            "meshes": {k: v["triangles"] for k, v in res["meshes"].items()},
            "collisionProxies": len(res["proxies"]), "lod1Triangles": res["lod1_triangles"],
            "dimensions": dims_m, "dimensionsStuds": [round(v, 2) for v in m.size],
            "xyTol": round(0.02 * S * max(m.size[0], m.size[1]), 3),
            "notes": m.summary,
            "collision": {"export": "proxy hulls/boxes in the .blend collection 'robelior-rock-kit | collision' (not in the GLB)",
                          "note": "proxies: " + _proxy_summary(m) + "; proxies named lava-* are hazard volumes (damage is server-side, not decided here); water has no proxy"},
        })
    spec = {
        "kit": KIT, "version": 1, "source": f"assets/source/{BLEND_NAME}", "generator": "tools/gen/robelior_rock.py",
        "validator": "tools/gen/validate_kit.py",
        "previews": f"assets/previews/{KIT}/<ID>/{{front,side,rear,three-quarter}}.png (ignored by Git, regenerate with tools/gen/robelior_rock_preview.py)",
        "libraryCollection": C.LIBRARY_COLLECTION, "rootPrefix": C.ROOT_PREFIX,
        "units": "1 Blender unit = 1 m, Z up, front -Y; module 16 studs = 4.48 m; the saved .blend is in metres, GLB exports are scaled by 1/0.28 (1 GLB unit = 1 stud) and carry per-corner vertex colours (COLOR_0)",
        "scale": {"sheetUnitStuds": 4, "gridStuds": 16, "studMetres": S, "r15HeightStuds": 5.5,
                  "decision": "docs/maps/ROBELIOR-MOUNTAINS-PLAN.md: 1 sheet unit = 4 studs; the mountain sheet (1 m = 1 stud) and the volcano sheet (1.6 studs per m) contradict each other"},
        "provenance": "procedural",
        "styleReference": "owner concept sheets (landscape-mountain, landscape-volcano, landscape-overview) in .local/concept/robelior, gitignored; viewed as private style reference only, not traced, copied or embedded",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "reuseDecision": "built on tools/gen/common.py (colour, begin_asset, check_asset) and the ironpeak pine_tier for the stand-in pines; no external asset or dependency",
        "approval": "ENV-601..ENV-683: candidate - sample for owner review by renders; uploaded 2026-12-28 and moderation-approved (ids in assets/catalog/roblox-volcano-asset-ids.md); import checked in Studio only for ENV-664 and ENV-607, not placed, not walk-tested. "
                    "ENV-684..ENV-691 (mountain chain): candidate, built 2026-12-28, renders reviewed by agent only; c2 visual models (colour fix, rim1 visuals superseded) and collision models uploaded 2026-12-29 and moderation-approved (ids in assets/catalog/roblox-ridge-asset-ids.md); in Roblox only the vertex colours of ENV-684 c2 were checked, no c2 model visually; not placed in a live place, not walk-tested. ENV-706..ENV-709 (snow-ledge variants of ENV-684..687): candidate, built 2026-12-29, renders reviewed by agent only, c2 visuals uploaded 2026-12-29 (collision reuses ENV-684..687); visuals placed only in a local test scene, collision not placed, not walk-tested",
        "meshRoles": {"Rock": "material 'Robelior | stylized' (vertex colours: rock, grass, timber, basalt)", "Water": "material 'Robelior | water'",
                      "Lava_Neon": "material 'Robelior | lava glow_Neon' (orange body)", "LavaCore_Neon": "material 'Robelior | lava core glow_Neon' (yellow-white core)", "LavaEdge_Neon": "material 'Robelior | lava edge glow_Neon' (red-orange rim)", "Crystal_Neon": "material 'Robelior | crystal glow_Neon'",
                      "Lantern_Neon": "material 'Robelior | lantern glow_Neon'"},
        "idRanges": {"ENV-600..": "robelior mountains and volcano (moved from ENV-500.., which stays reserved for Shadowmarsh)"},
        "budgets": {"module": [100, 1500], "hero": [100, 3000], "perMeshMax": TRI_LIMIT_MESH},
        "assets": assets,
    }
    sp = REPO / "assets/specs" / f"{KIT}.json"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    # sidecars (never overwrite)
    side = REPO / "assets/catalog/models"
    NEIGH = {"A": ("B", "foot"), "B": ("A", "C"), "C": ("B", "D"), "D": ("C", "crater"), "crater": ("D",), "foot": ("A",)}
    by_ring = {}
    for m, _res in specs:
        if getattr(m, "nofit", False):
            by_ring.setdefault(m.placement_info["ring"], []).append(m.id)
    for m, _res in specs:
        f = side / f"{m.id}.json"
        if not f.exists():
            sc = {"id": m.id, "summary": m.summary, "category": m.category, "realms": [],
                  "tags": ["robelior"] + m.tags, "ids": []}
            if getattr(m, "nofit", False):
                pi, d = m.placement_info, m.shift
                sc["placement"] = {
                    "ground": (f"flat ground, one 288 stud wide volcano cone around a single axis point; sector centred {pi['centreDeg'] % 360:.0f} degrees "
                               f"(r {pi['radiusStuds'][0]:.0f}..{pi['radiusStuds'][1]:.0f}); place with Z rotation = centre angle at axis - Rz(centre) * ({d.x:.2f}, {d.y:.2f}) studs, "
                               f"origin height = cone foot z + {-d.z:.2f} studs; identical copies are rotated by multiples of 120 degrees"),
                    "maxSlopeDeg": 5, "clearanceStuds": 0,
                    "goesWith": [i for rg in NEIGH[pi["ring"]] for i in by_ring.get(rg, [])][:12]}
                sc["notes"] = ("Built 2026-12-27 by the robelior-mountains session (Claude). Procedural height-field sector of the volcano sample cone; "
                               "renders reviewed by agent only, no owner sign-off. Collision: " + _proxy_summary(m) + "; lava-* are hazard volumes, in the .blend. "
                               "Not imported into Studio, not uploaded, not walk-tested in Roblox.")
            if hasattr(m, "placement"):          # volcano adventure modules (robelior_volcano_kit.py)
                sc["placement"] = m.placement
                sc["notes"] = ("Built 2026-12-27 by the robelior-mountains session (Claude). Front, side, rear and three-quarter renders reviewed 2026-12-27 "
                               "by agent only, no owner sign-off. Front = -Y, pivot = middle of the footprint on the underside. Collision: " + _proxy_summary(m)
                               + "; lava-* are hazard volumes, in the .blend. Not imported into Studio, not uploaded, not walk-tested in Roblox.")
            if hasattr(m, "built_note"):         # later batches bring their own date and review text (robelior_ridge_kit.py)
                sc["notes"] = (m.built_note + " Collision: " + _proxy_summary(m) + "; lava-* are hazard volumes, in the .blend. "
                               "Not imported into Studio, not uploaded, not walk-tested in Roblox.")
            f.write_text(json.dumps(sc, indent=2) + "\n", encoding="utf-8")
    # blend
    blend.parent.mkdir(parents=True, exist_ok=True)
    if blend.exists():
        blend.unlink()
    for ob in bpy.data.objects:
        if ob.name.startswith("glb |"):
            bpy.data.objects.remove(ob)
    C.save_blend(blend)
    glbs = []
    if not args["no_glb"]:
        for m, res in specs:
            glbs.append(export_glb(m, m._root, m._visual, REPO / "assets/export" / KIT / f"{m.id}-{m.key}.glb"))
            res["glb"] = glbs[-1]
            assert glbs[-1]["with_COLOR_0"] == glbs[-1]["primitives"], f"vertex colours lost in {m.id}: {glbs[-1]}"
    rp = REPO / "assets/reports" / f"{KIT}.build.json"
    rp.parent.mkdir(parents=True, exist_ok=True)
    rp.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return glbs


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = {"replace": "--replace" in argv, "no_glb": "--no-glb" in argv, "dry": "--dry" in argv}
    lib, specs, report, qa = run(args)
    robelior_ridge_kit.check_snow(specs)
    C.print_qa_table(qa)
    print("QA failed:", [q["collection"] for q in qa if not q["ok"]])
    for m, _res in specs:
        print("GEOMHASH", m.id, m.key, m.geom_hash)
    for r in report:
        print(f"{r['id']} {r['key']:16s} extent {r['extent_studs']} tris {r['triangles']} lod1 {specs[[s[0].id for s in specs].index(r['id'])][1]['lod1_triangles']} "
              f"meshes { {k: v['triangles'] for k, v in r['meshes'].items()} } proxies {len(r['proxies'])}")
    if PROBLEMS:
        print("PROBLEMS:", *PROBLEMS, sep="\n  ")
        sys.exit(1)
    if args["dry"]:
        print("DRY RUN: nothing written")
        return
    write_outputs(lib, specs, report, qa, args)
    for r in report:
        if "glb" in r:
            print("GLB", r["id"], r["glb"]["primitives"], "prims,", r["glb"]["with_COLOR_0"], "with COLOR_0,", r["glb"]["extent_glb_units_yup"])
    print("OK robelior rock kit written")


if __name__ == "__main__":
    main()
