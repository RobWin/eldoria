"""Compares the collider boxes of the toy orc landscape kit with its exported meshes (offline, pure Python, no bpy). Used by toy_orc_landscape_layout.py --check-mesh.

Frame: the GLB is y up with x right and front = +Z, the layout is z up with front = -Y, so a GLB point (x, y, z) is the layout point (x, -z, y). This is the inverse of g3() of the
layout, i.e. the GLB frame is the frame of tools/studio/toy_orc_landscape_data.luau. (The Studio import turns the visual by 180 degrees; that belongs to the importer, not to the data.)

Only body height counts: BODY = 1.5 to 6 above the ground plane of the module AND above every surface of SURFACES (ramps, decks, walkways, tower tops), up to REACH beside it. Checks:
  walk-through     a mesh point farther than OUT_TOL outside every solid box
  invisible        a point on an exposed upright box face farther than AIR_TOL from every mesh point
  passage          a mesh point farther than OUT_TOL outside every box inside a `clear` volume of the layout, unless CLEAR_OK names id and volume with a reason
  surface          a module with a walkway edge or a box named like a surface that is missing in SURFACES
Every id of the kit is enforced and gets one line. Stones below 1.5 and mesh above 6 over the ground and over every surface are not looked at.
"""
from __future__ import annotations

import json
import math
import struct
import tempfile
from pathlib import Path

BODY = (1.5, 6.0)
OUT_TOL, AIR_TOL = 1.25, 2.0
STEP = 0.4                       # spacing of the sample points
LOW = 3.8                        # barrier rule of the layout: nothing between 3.8 and 15, so taller stubs of a barrier are measured at this height
REACH = 2.0                      # mesh this far beside a raised surface counts as standing on its edge (kerbs, parapets, posts)
# raised surfaces: id -> first words of the collider names whose upper face is walked on or can be stood on
SURFACES = {
    "ground-mound": ("mound",), "rampart-straight": ("body",), "rampart-broken": ("body",), "rampart-tower": ("body",), "rampart-gatehouse": ("gate block", "gate deck"), "rampart-stairs": ("ramp",),
    "platform": ("deck",), "rope-bridge": ("deck",), "drawbridge": ("ramp", "abutment"), "drawbridge-deck": ("deck",), "fire-altar": ("dais",), "bone-pit": ("pit bed", "plank ramp"),
    "watchtower": ("lookout",), "watchtower-stone": ("lookout",), "watchtower-burnt": ("ruin top",), "scaffold-lift": ("lift deck",),
}
SURFACE_WORDS = ("ramp", "deck", "dais", "mound", "plank", "bed", "lookout", "ruin", "lift", "abutment")      # a box whose name has one of these words needs an entry above ...
NO_SURFACE = {                   # ... or a reason here
    "lava-tee": "bed lies under the lava", "lava-crust-end": "bed lies under the lava",
}
# mesh without collision on purpose: id -> reason
NOT_SOLID = {k: "flat grass, walked over" for k in ("grass-scorched", "grass-dry-a", "grass-dry-b")}
# mesh that may be walked through: id -> [(reason, (x0, x1, y0, y1, z0, z1))]
SOFT = {
    "tent-large": [("cloth flaps tied back in the entrance, 0.2 thick; solid ones would narrow the way in", (-4.4, 4.4, -10.7, -9.0, 0, 8.4))],
    "watchtower": [("lower end of the clan banner, cloth above the head", (-3.0, 3.0, -9.7, -8.2, 5.0, 16))],
}
# mesh points inside a free volume: id -> {number of the volume, from 1: (reason, largest distance to a box)}
CLEAR_OK = {}


def _mat(n):
    """Local matrix of a glTF node, rows of a 3 x 4 matrix."""
    if "matrix" in n:
        m = n["matrix"]
        return [[m[c * 4 + r] for c in range(4)] for r in range(3)]
    x, y, z, w = n.get("rotation", (0, 0, 0, 1))
    s, t = n.get("scale", (1, 1, 1)), n.get("translation", (0, 0, 0))
    r = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
    return [[r[i][j] * s[j] for j in range(3)] + [t[i]] for i in range(3)]


def _mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) + (a[i][3] if j == 3 else 0) for j in range(4)] for i in range(3)]


def parse_glb(data):
    """Triangles in the layout frame: list of (mesh node name, three points)."""
    if data[:4] != b"glTF":
        raise ValueError("not a GLB")
    n = struct.unpack_from("<I", data, 12)[0]
    g, blob = json.loads(data[20:20 + n]), 20 + n + 8

    def read(i, fmt, width):
        a = g["accessors"][i]
        v = g["bufferViews"][a["bufferView"]]
        size = struct.calcsize("<" + fmt * width)
        off, stride = blob + v.get("byteOffset", 0) + a.get("byteOffset", 0), v.get("byteStride", size)
        return [struct.unpack_from("<" + fmt * width, data, off + k * stride) for k in range(a["count"])]
    out = []

    def visit(i, m):
        nd = g["nodes"][i]
        m = _mul(m, _mat(nd))
        if "mesh" in nd:
            for p in g["meshes"][nd["mesh"]]["primitives"]:
                pts = []
                for v in read(p["attributes"]["POSITION"], "f", 3):
                    x, y, z = (m[r][0] * v[0] + m[r][1] * v[1] + m[r][2] * v[2] + m[r][3] for r in range(3))
                    pts.append((x, -z, y))
                idx = [k[0] for k in read(p["indices"], {5121: "B", 5123: "H", 5125: "I"}[g["accessors"][p["indices"]]["componentType"]], 1)] if "indices" in p else range(len(pts))
                idx = list(idx)
                out.extend((nd.get("name", ""), (pts[idx[k]], pts[idx[k + 1]], pts[idx[k + 2]])) for k in range(0, len(idx), 3))
        for c in nd.get("children", ()):
            visit(c, m)
    for r in g["scenes"][g.get("scene", 0)]["nodes"]:
        visit(r, [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]])
    return out


def _clip(poly, z, sign):
    out = []
    for i, p in enumerate(poly):
        q = poly[(i + 1) % len(poly)]
        a, b = sign * (p[2] - z), sign * (q[2] - z)
        if a >= 0:
            out.append(p)
        if (a > 0 > b) or (a < 0 < b):
            t = a / (a - b)
            out.append(tuple(p[k] + t * (q[k] - p[k]) for k in range(3)))
    return out


def samples(tris, z0, z1, step=STEP):
    """Points on the triangles between two heights, at most about `step` apart, thinned to one point per step / 2 cell: list of (x, y, z, glow)."""
    seen = {}
    for name, tri in tris:
        glow = name.rsplit("MOD ", 1)[-1].startswith(("fire", "lava"))
        poly = _clip(_clip(list(tri), z0, 1), z1, -1) if min(p[2] for p in tri) < z0 or max(p[2] for p in tri) > z1 else list(tri)
        for i in range(1, len(poly) - 1):
            a, b, c = poly[0], poly[i], poly[i + 1]
            n = max(1, math.ceil(max(math.dist(a, b), math.dist(b, c), math.dist(a, c)) / step))
            for u in range(n + 1):
                for v in range(n + 1 - u):
                    s, t = u / n, v / n
                    p = tuple(a[k] + s * (b[k] - a[k]) + t * (c[k] - a[k]) for k in range(3))
                    seen.setdefault((round(p[0] * 2 / step), round(p[1] * 2 / step), round(p[2] * 2 / step), glow), (*p, glow))
    return list(seen.values())


def box_frames(boxes):
    return [(b.c, b.axes(), tuple(s / 2 for s in b.size)) for b in boxes]


def box_dist(p, f):
    c, (a, b, e), h = f
    x, y, z = p[0] - c[0], p[1] - c[1], p[2] - c[2]
    u, v, w = abs(x * a[0] + y * a[1] + z * a[2]) - h[0], abs(x * b[0] + y * b[1] + z * b[2]) - h[1], abs(x * e[0] + y * e[1] + z * e[2]) - h[2]
    return math.sqrt((u * u if u > 0 else 0.0) + (v * v if v > 0 else 0.0) + (w * w if w > 0 else 0.0))


def in_volume(p, v, grow=0.0):
    return v[0] - grow <= p[0] <= v[1] + grow and v[2] - grow <= p[1] <= v[3] + grow and v[4] <= p[2] <= v[5]


def surface_boxes(key, boxes):
    return [b for b in boxes if not b.hazard and b.name.startswith(SURFACES.get(key, ()) or ("\0",))]


def surface_frames(boxes):
    """Upper faces: centre, x and y axis, determinant of their plan, half sizes."""
    out = []
    for b in boxes:
        ex, ey, ez = b.axes()
        out.append(([b.c[i] + ez[i] * b.size[2] / 2 for i in range(3)], ex, ey, ex[0] * ey[1] - ex[1] * ey[0], b.size[0] / 2, b.size[1] / 2))
    return out


def surface_z(f, x, y):
    """Height of an upper face at its plan point nearest to (x, y), None when that is more than REACH away."""
    o, ex, ey, det, hx, hy = f
    dx, dy = x - o[0], y - o[1]
    u, v = (dx * ey[1] - dy * ey[0]) / det, (ex[0] * dy - ex[1] * dx) / det
    u, v = max(-hx, min(hx, u)), max(-hy, min(hy, v))
    if math.hypot(o[0] + ex[0] * u + ey[0] * v - x, o[1] + ex[1] * u + ey[1] * v - y) > REACH:
        return None
    return o[2] + ex[2] * u + ey[2] * v


def at_body(p, surfaces):
    """True when a point is at body height above the ground or above a raised surface."""
    if BODY[0] <= p[2] <= BODY[1]:
        return True
    for f in surfaces:
        z = surface_z(f, p[0], p[1])
        if z is not None and BODY[0] <= p[2] - z <= BODY[1]:
            return True
    return False


def heights(surfaces):
    """Merged height ranges that hold every sample needed, AIR_TOL wider than the bands."""
    r = [(BODY[0] - AIR_TOL, BODY[1] + AIR_TOL)] + [(b.zspan()[0] + BODY[0] - AIR_TOL, b.zspan()[1] + BODY[1] + AIR_TOL) for b in surfaces]
    out = []
    for a, b in sorted(r):
        if out and a <= out[-1][1]:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return out


def surface_errors(key, m):
    """Every walkway edge lies on a listed surface; no box named like a surface is left out."""
    on, e = surface_boxes(key, m["boxes"]), []
    if key in NO_SURFACE:
        return e
    for w in SURFACES.get(key, ()):
        if not any(b.name.startswith(w) for b in m["boxes"]):
            e.append(f"{key}: surface {w!r} has no collider")
    for b in m["boxes"]:
        if b not in on and not b.hazard and any(w in SURFACE_WORDS for w in b.name.split()):
            if not (key in SURFACES and b.name in ("bed", "deck rest")):          # the channel below the drawbridge
                e.append(f"{key}: raised surface {b.name!r} is not measured (SURFACES)")
    for s in m["sockets"]:
        if s[0] == "walk" and not any(z is not None and abs(z - s[3]) < 0.3 for z in (surface_z(f, s[1], s[2]) for f in surface_frames(on))):
            e.append(f"{key}: walkway edge at ({s[1]:g}, {s[2]:g}) is on no measured surface (SURFACES)")
    return e


def base_z(p, surfaces):
    """Height of the raised surface a point stands above (0 on the ground): a barrier is measured LOW above it, not LOW above the ground."""
    best = 0.0
    for f in surfaces:
        z = surface_z(f, p[0], p[1])
        if z is not None and p[2] - z >= BODY[0]:
            best = max(best, z)
    return best


def measure(tris, boxes, clear=(), soft=(), barrier=False, surfaces=()):
    """dict(out=[(distance, point)], air=[(distance, point, box name)], clear={volume number: [(distance, point)]}), sorted, worst first. Points in a free volume are in `clear` only."""
    solids = [b for b in boxes if not b.hazard]
    frames, tops = box_frames(solids), surface_frames(surfaces)
    pts = [p for z0, z1 in heights(surfaces) for p in samples(tris, z0, z1)]
    out, free = [], {}
    for p in pts:
        if p[3] or not at_body(p, tops) or any(in_volume(p, v) for _why, v in soft):
            continue
        q = (p[0], p[1], min(p[2], LOW + base_z(p, tops))) if barrier else p
        d = min((box_dist(q, f) for f in frames), default=99.0)
        n = next((i for i, v in enumerate(clear, 1) if in_volume(p, v)), None)
        (out if n is None else free.setdefault(n, [])).append((d, p[:3]))
    cells = {}
    for p in pts:
        cells.setdefault((math.floor(p[0]), math.floor(p[1]), math.floor(p[2])), []).append(p)

    def near(p, limit=12):
        best, k = 1e9, tuple(math.floor(v) for v in p)
        for r in range(limit):
            if best <= r - 1:
                break
            for i in range(-r, r + 1):
                for j in range(-r, r + 1):
                    for l_ in range(-r, r + 1) if max(abs(i), abs(j)) == r else (-r, r):
                        for q in cells.get((k[0] + i, k[1] + j, k[2] + l_), ()):
                            best = min(best, math.dist(p, q[:3]))
        return min(best, float(limit))
    air = []
    for bi, (c, ax, h) in enumerate(frames):
        for fa in range(3):
            if abs(ax[fa][2]) > 0.6 or solids[bi].name.startswith("support"):      # the supports of the stairs are sealed under the ramp
                continue
            u, v = [i for i in range(3) if i != fa]
            nu, nv = (max(1, math.ceil(2 * h[i] / 0.8)) for i in (u, v))
            for sg in (-1, 1):
                for i in range(nu):
                    for j in range(nv):
                        a, b = h[u] * ((2 * i + 1) / nu - 1), h[v] * ((2 * j + 1) / nv - 1)
                        p = tuple(c[k] + ax[fa][k] * sg * h[fa] + ax[u][k] * a + ax[v][k] * b for k in range(3))
                        if not at_body(p, tops):
                            continue
                        o = tuple(p[k] + ax[fa][k] * sg * 0.3 for k in range(3))
                        if any(box_dist(o, f) < 1e-6 for n, f in enumerate(frames) if n != bi):
                            continue                            # covered by a neighbour box
                        air.append((near(p), p, solids[bi].name))
    return dict(out=sorted(out, reverse=True), air=sorted(air, reverse=True), clear={n: sorted(v, reverse=True) for n, v in sorted(free.items())})


def errors(key, r, allowed=None):
    """allowed: entry of CLEAR_OK for this id."""
    e, allowed = [], allowed or {}
    if r["out"] and r["out"][0][0] > OUT_TOL:
        d, p = r["out"][0]
        e.append(f"{key}: mesh {d:.1f} outside every box at ({p[0]:.1f}, {p[1]:.1f}, {p[2]:.1f}), at most {OUT_TOL} ({sum(1 for q in r['out'] if q[0] > OUT_TOL)} points)")
    if r["air"] and r["air"][0][0] > AIR_TOL:
        d, p, n = r["air"][0]
        e.append(f"{key}: face of {n!r} {d:.1f} from any mesh at ({p[0]:.1f}, {p[1]:.1f}, {p[2]:.1f}), at most {AIR_TOL} ({sum(1 for q in r['air'] if q[0] > AIR_TOL)} points)")
    for n, v in r["clear"].items():
        d, p = v[0]
        if d > (allowed[n][1] if n in allowed else OUT_TOL):
            e.append(f"{key}: free volume {n} holds mesh {d:.1f} outside every box at ({p[0]:.1f}, {p[1]:.1f}, {p[2]:.1f}), " + (f"exempt only up to {allowed[n][1]}" if n in allowed else "no exemption (CLEAR_OK)"))
    for n, (why, _d) in allowed.items():
        if not why:
            e.append(f"{key}: exemption of free volume {n} has no reason")
        if not r["clear"].get(n) or r["clear"][n][0][0] <= OUT_TOL:
            e.append(f"{key}: exemption of free volume {n} is not needed any more")
    return e


def clear_lines(key, r, allowed=None):
    """One line per free volume with mesh points in it."""
    o, allowed = [], allowed or {}
    for n, v in r["clear"].items():
        far = sum(1 for q in v if q[0] > OUT_TOL)
        why = f"{far} beyond the tolerance, exempt: {allowed[n][0]}" if n in allowed else f"{far} beyond the tolerance, NOT exempt" if far else "trim beside a collider, within the tolerance"
        o.append(f"     {key}: free volume {n}: {len(v)} mesh points, worst {v[0][0]:.1f} from a box; {why}")
    return o


def load(path: Path):
    return parse_glb(path.read_bytes())


def check(mods, folder: Path, prefix, only=(), require=False):
    """(errors, report lines): one line for every id. A missing GLB is a SKIP line, with require an error."""
    e, o, done, missing, bare = [], [], 0, 0, 0
    e += [f"{k}: unknown id" for k in only if k not in mods]
    e += [f"{k}: exception for an unknown id" for d in (SURFACES, NO_SURFACE, NOT_SOLID, SOFT, CLEAR_OK) for k in d if k not in mods]
    want = [k for k in mods if not only or k in only]
    for k in want:
        m, f = mods[k], folder / f"{prefix}{k}.glb"
        err = surface_errors(k, m)
        if not f.exists():
            missing += 1
            if require:
                err.append(f"{k}: {f.name} is not on disk")
            o.append(f"SKIP {k}: {f.name} is not on disk (exports are git-ignored)")
            e += err
            continue
        done += 1
        tris, solid = load(f), any(not b.hazard for b in m["boxes"])
        if k in NOT_SOLID:
            bare += 1
            if solid:
                err.append(f"{k}: listed as not solid but has colliders")
            top = max(p[2] for _n, t in tris for p in t)
            o.append(f"{'FAIL' if err else 'ok  '} {k}: no colliders, mesh up to {top:.1f}: {NOT_SOLID[k]}")
        else:
            soft = SOFT.get(k, ())
            r = measure(tris, m["boxes"], m["clear"], soft, m["barrier"], surface_boxes(k, m["boxes"]))
            err += errors(k, r, CLEAR_OK.get(k))
            out, air = (r[n][0][0] if r[n] else 0.0 for n in ("out", "air"))
            o.append(f"{'FAIL' if err else 'ok  '} {k}: mesh outside boxes {f'{out:.1f}' if solid else 'everywhere (no collider)' if r['out'] else '0.0'}, box without mesh {air:.1f}" + (f"; surfaces: {', '.join(SURFACES[k])}" if k in SURFACES else ""))
            o += clear_lines(k, r, CLEAR_OK.get(k)) + [f"     {k}: walk-through: {why}" for why, _v in soft]
        e += err
    if done + missing != len(want):
        e.append(f"{len(want) - done - missing} ids without a line")
    o.append(f"mesh check: {done} of {len(want)} ids checked, {bare} of them not solid on purpose, {missing} skipped without GLB; body height {BODY[0]} to {BODY[1]} above the ground and above every raised surface, "
             f"tolerances {OUT_TOL} outside and {AIR_TOL} without mesh")
    return e, o


# ------------------------------------------------------------------ negative tests: a small GLB built in memory, so they run without exports
def _glb(blocks, node=None):
    """GLB of axis-aligned blocks (x0, x1, y0, y1, z0, z1 in the layout frame), one node, optional extra node fields."""
    pos, idx = b"", b""
    n = 0
    for x0, x1, y0, y1, z0, z1 in blocks:
        for c in range(8):
            x, y, z = (x1 if c & 1 else x0), (y1 if c & 2 else y0), (z1 if c & 4 else z0)
            pos += struct.pack("<3f", x, z, -y)
        for q in ((0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)):
            for t in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
                idx += struct.pack("<3H", *(n + v for v in t))
        n += 8
    idx += b"\0" * (-len(idx) % 4)
    g = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": "X | MOD body-1", "mesh": 0, **(node or {})}],
         "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1}]}],
         "accessors": [{"bufferView": 0, "componentType": 5126, "count": n, "type": "VEC3"}, {"bufferView": 1, "componentType": 5123, "count": 36 * len(blocks), "type": "SCALAR"}],
         "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": len(pos)}, {"buffer": 0, "byteOffset": len(pos), "byteLength": len(idx)}], "buffers": [{"byteLength": len(pos) + len(idx)}]}
    js = json.dumps(g).encode()
    js += b" " * (-len(js) % 4)
    body = struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(pos) + len(idx), 0x004E4942) + pos + idx
    return b"glTF" + struct.pack("<II", 2, 12 + len(body)) + body


def selftest_cases(box):
    """box: function A of the layout. Yields (label, errors); labels starting with OK must have no error, every other one at least one."""
    ell = [(-6, 6, -2, 2, 0, 8), (2, 6, 2, 9, 0, 8)]                  # an L: a mirrored or turned mapping cannot fit
    fit = [box("a", -6, 6, -2, 2, 0, 8), box("b", 2, 6, 2, 9, 0, 8)]

    def run(blocks, boxes, node=None, allowed=None, **kw):
        return errors("sample", measure(parse_glb(_glb(blocks, node)), boxes, **kw), allowed)

    def folder(mods, files, **kw):
        """check() on a folder with small GLBs; error when an id has no line in the report."""
        with tempfile.TemporaryDirectory() as t:
            for k, blocks in files.items():
                (Path(t) / f"x-{k}.glb").write_bytes(_glb(blocks))
            e, o = check(mods, Path(t), "x-", **kw)
        return [x for x in e if "exception for an unknown id" not in x] + [f"{k}: no line in the report" for k in mods if not any(f" {k}: " in x for x in o)]

    def mod(boxes, clear=(), sockets=()):
        return dict(boxes=boxes, clear=list(clear), sockets=list(sockets), barrier=False)
    yield "OK mesh and boxes agree", run(ell, fit)
    yield "OK node transform is applied", run([(-3, 3, -1, 1, 0, 4), (1, 3, 1, 4.5, 0, 4)], [box("a", 4, 16, -2, 2, 0, 8), box("b", 12, 16, 2, 9, 0, 8)], dict(translation=[10, 0, 0], scale=[2, 2, 2]))
    yield "OK quarter turn of the node", run(ell, [box("a", -2, 2, -6, 6, 0, 8), box("b", -9, -2, 2, 6, 0, 8)], dict(rotation=[0, math.sqrt(0.5), 0, math.sqrt(0.5)]))
    yield "OK stone below 1.5", run([*ell, (-14, -10, -2, 2, 0, 1.3)], fit)
    yield "OK rail 3.7 high under a barrier stake", run([(-6, 6, -1, 1, 0, 6)], [box("a", -6, 6, -1, 1, 0, 3.7)], barrier=True)
    yield "mesh footing outside the boxes", run([*ell, (-14, -10, -2, 2, 0, 3)], fit)
    yield "mesh without the second box", run(ell, fit[:1])
    yield "box without mesh", run(ell, [*fit, box("c", -12, -6, -2, 2, 0, 8)])
    yield "box base wider than the mesh", run(ell[:1], [box("a", -6, 6, -5, 5, 0, 8)])
    yield "front and back swapped", run(ell, [fit[0], box("b", 2, 6, -9, -2, 0, 8)])
    yield "left and right swapped", run(ell, [fit[0], box("b", -6, -2, 2, 9, 0, 8)])
    yield "turned node against unturned boxes", run(ell, fit, dict(rotation=[0, math.sqrt(0.5), 0, math.sqrt(0.5)]))
    yield "only a hazard volume under the mesh", run(ell, [fit[0], box("lava", 2, 6, 2, 9, 0, 8, hazard=True)])
    # raised surfaces: a deck with its top at 10, a kerb 4 above it beside it
    deck, kerb = box("deck", -6, 6, -6, 6, 0, 10), box("kerb", 6, 7.6, -6, 6, 0, 14)
    high = [(-6, 6, -6, 6, 0, 10), (6, 7.6, -6, 6, 0, 14)]
    yield "OK kerb with a collider beside a raised deck", run(high, [deck, kerb], surfaces=[deck])
    yield "kerb beside a raised deck without a collider", run(high, [deck], surfaces=[deck])
    yield "kerb collider too low for the deck", run(high, [deck, box("kerb", 6, 7.6, -6, 6, 0, 11.2)], surfaces=[deck])
    yield "invisible box on a raised deck", run(high, [deck, kerb, box("post", -4, -1, -4, -1, 10, 16)], surfaces=[deck])
    yield "deck left out of SURFACES", surface_errors("sample", mod([deck]))
    yield "walkway edge on no measured surface", surface_errors("sample", mod([box("body", -6, 6, -6, 6, 0, 10)], sockets=[("walk", 6, 0, 10, 0, 8)]))
    # every id has a line, also without a collider
    yield "OK module without colliders and only low mesh", folder({"sample": mod([])}, {"sample": [(-1, 1, -1, 1, 0, 1.2)]})
    yield "module without colliders but with mesh at body height", folder({"sample": mod([])}, {"sample": [(-1, 1, -1, 1, 0, 5)]})
    yield "OK missing GLB is only listed", folder({"sample": mod(fit)}, {})
    yield "missing GLB with --require-glb", folder({"sample": mod(fit)}, {}, require=True)
    yield "unknown id asked for", folder({"sample": mod(fit)}, {"sample": ell}, only=("nothing", "sample"))
    # free volumes
    way, post = [(-5, 5, -20, -6, 0.5, 8)], (-1, 1, -12, -10, 0, 7)
    yield "OK free volume without mesh", run(ell, fit, clear=way)
    yield "OK mesh in a free volume with an exemption", run([*ell, post], fit, clear=way, allowed={1: ("cloth", 11.0)})
    yield "mesh in a free volume without an exemption", run([*ell, post], fit, clear=way)
    yield "mesh in a free volume beyond its exemption", run([*ell, post], fit, clear=way, allowed={1: ("cloth", 2.0)})
    yield "exemption for another volume", run([*ell, post], fit, clear=[(20, 21, 0, 1, 0, 8), *way], allowed={1: ("cloth", 11.0)})
    yield "exemption without a reason", run([*ell, post], fit, clear=way, allowed={1: ("", 11.0)})
    yield "exemption that is not needed", run(ell, fit, clear=way, allowed={1: ("cloth", 11.0)})
