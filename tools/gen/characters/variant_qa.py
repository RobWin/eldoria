"""Assembled-space layering QA and fitting for character variants (race-agnostic, Blender Python).

Why this exists: clothing wraps are hollow shells, so a signed distance test misreads covered skin and a
same-part sideways ray test misses cross-part and top-down pokes. Here every check works in ASSEMBLED
space (per-part body-type scale and joint chain already applied) with first-hit visibility:

  lower-layer vertex v, outward probe directions d (vertex normal, horizontal normal, tilted up/down, +-Y):
    ray from v + 0.3 d towards -d against the layers below the garment G:
      * first hit is v's own surface (v is exposed from d), AND
      * the first hit of G on the same ray is a FRONT face of G BEHIND v  =>  v pokes through G
        (depth = how far G's outer surface lies behind v);
      * G hit in front of v  =>  v is covered (counted as "verified").
  Openings need no declaration: a column that is open in G has no G surface behind v.

The same function drives fit_shell(), which pushes G's vertices out along d (smooth falloff) until no poke
is left, so QA and repair share one definition. Everything is deterministic.
"""
import math

from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

import variant_common as vc

START = 0.3  # studs: probe origin offset along d
OWN_TOL = 0.07  # first hit counts as "v's own surface" when |dist - START| < OWN_TOL
WINDOW = 0.12  # studs behind v in which a front face of G counts as the garment v should be under
MIN_DEPTH = 0.004  # studs: poke depth reported by QA
UP = Vector((0.0, 1.0, 0.0))


class Item:
    """One module placed in assembled space (world verts in studs)."""

    def __init__(self, mod, cf, scale, rank):
        self.mod = mod
        self.key = mod.id
        self.rank = rank
        self.cf = cf
        self.scale = Vector(scale)
        self.verts = [cf @ vc.vmul(self.scale, v) for v in mod.geo.verts]
        self.faces = mod.geo.faces
        self._n = None

    def normals(self):
        if self._n is None:
            acc = [Vector((0, 0, 0)) for _ in self.verts]
            for f in self.faces:
                a, b, c = self.verts[f[0]], self.verts[f[1]], self.verts[f[2]]
                n = (b - a).cross(c - a)
                for i in f:
                    acc[i] += n
            self._n = [(n.normalized() if n.length > 1e-12 else Vector((0, 1, 0))) for n in acc]
        return self._n

    def bounds(self):
        xs = [v for v in self.verts]
        lo = Vector(tuple(min(v[i] for v in xs) for i in range(3)))
        hi = Vector(tuple(max(v[i] for v in xs) for i in range(3)))
        return lo, hi


class Soup:
    """BVH over several items; owner[i] is the item index of polygon i."""

    def __init__(self, items):
        self.items = items
        verts, faces, self.owner = [], [], []
        for k, it in enumerate(items):
            base = len(verts)
            verts += [tuple(v) for v in it.verts]
            for f in it.faces:
                faces.append(tuple(base + i for i in f))
                self.owner.append(k)
        self.tree = BVHTree.FromPolygons(verts, faces) if faces else None

    def ray(self, origin, direction, dist=1.0e4):
        if self.tree is None:
            return None
        loc, nrm, idx, d = self.tree.ray_cast(origin, direction, dist)
        if loc is None:
            return None
        return loc, nrm, self.owner[idx], d


def probe_dirs(n):
    out = [n]
    h = Vector((n.x, 0.0, n.z))
    if h.length > 0.25:
        out.append(h.normalized())
    for s in (0.6, -0.6):
        out.append((n + UP * s).normalized())
    if n.y > 0.3:
        out.append(UP)
    if n.y < -0.3:
        out.append(-UP)
    return out


def find_pokes(g_item, lowers, cand_filter=None, margin=0.4, blockers=None, visible_only=False, region_ok=None, floor=0.0):
    """Pokes of lower-layer vertices through garment g_item, plus how many lower vertices it verifiably covers.

    lowers: list of Item (layers below g_item; they also block the probe rays, so a vertex hidden under another
    lower layer is not exposed). cand_filter(item, vertex_index) -> False exempts a vertex.
    Returns (pokes, covered, tested) with pokes = [(lower_key, vidx, d, depth, hit_location_on_G)].
    """
    if not lowers:
        return [], 0, 0
    blk = list(blockers) if blockers is not None else list(lowers)
    low = Soup(blk)
    pos_of = {id(it): i for i, it in enumerate(blk)}
    g_tree = BVHTree.FromPolygons([tuple(v) for v in g_item.verts], [tuple(f) for f in g_item.faces])
    glo, ghi = g_item.bounds()
    glo, ghi = glo - Vector((margin,) * 3), ghi + Vector((margin,) * 3)
    pokes, covered, tested = [], 0, 0
    for it in lowers:
        k = pos_of[id(it)]
        nrm = it.normals()
        for vi, v in enumerate(it.verts):
            if not (glo.x <= v.x <= ghi.x and glo.y <= v.y <= ghi.y and glo.z <= v.z <= ghi.z):
                continue
            if cand_filter and not cand_filter(it, vi):
                continue
            if region_ok is not None and not region_ok(v):
                continue
            tested += 1
            was_cov = False
            worst = None
            for d in probe_dirs(nrm[vi]):
                start = v + d * START
                hit = low.ray(start, -d, START + OWN_TOL * 2)
                if hit is None or hit[2] != k or abs(hit[3] - START) > OWN_TOL:
                    continue  # blocked by another lower layer, or by itself: not exposed along d
                dist = hit[3]
                gl, gn, _gi, gd = g_tree.ray_cast(start, -d, 1.0e4)
                if gl is None:
                    continue
                if gd < dist - MIN_DEPTH:
                    was_cov = True
                elif gn.dot(d) > 0.5 and gd - dist < WINDOW:
                    depth = gd - dist
                    if _grounded(v, d, floor) or (visible_only and not _escapes(low, v, d, k)):
                        continue
                    if worst is None or depth > worst[3]:
                        worst = (it.key, vi, d, depth, gl)
            if worst is not None:
                pokes.append(worst)
            elif was_cov:
                covered += 1
    return pokes, covered, tested


def fit_shell(g_local_verts, mod_faces, cf, scale, lowers, cand_filter=None, iterations=16, clearance=0.012,
              radius=0.22, blockers=None, region_ok=None):
    """Push the garment's (part-local) vertices out until nothing of `lowers` pokes through. Returns
    (verts, stats) with stats = {"iterations", "initialPokes", "remaining"}."""
    inv = Vector((1.0 / scale[0], 1.0 / scale[1], 1.0 / scale[2]))
    cf3 = cf.to_3x3()
    cf3i = cf3.inverted()
    verts = [Vector(v) for v in g_local_verts]
    stats = {"iterations": 0, "initialPokes": 0, "remaining": 0, "maxPush": 0.0}
    floor = min((v.y for it in lowers for v in it.verts), default=0.0)

    for it_no in range(iterations + 1):
        probe = _Probe(verts, mod_faces, cf, scale)
        pokes, _cov, _tested = find_pokes(probe, lowers, cand_filter, blockers=blockers, region_ok=region_ok, floor=floor)
        pokes = [p for p in pokes if p[3] > MIN_DEPTH]
        if it_no == 0:
            stats["initialPokes"] = len(pokes)
        stats["remaining"] = len(pokes)
        if not pokes or it_no == iterations:
            break
        kd = KDTree(len(probe.verts))
        for i, w in enumerate(probe.verts):
            kd.insert(w, i)
        kd.balance()
        disp = {}
        for _key, _vi, d, depth, gl in pokes:
            for co, idx, dist in kd.find_range(gl, radius):
                w = min(1.0, 1.5 * (1.0 - dist / radius))
                m = (depth + clearance) * w
                cur = disp.get(idx)
                if cur is None or m > cur.length:
                    disp[idx] = d * m
        for idx, dw in disp.items():
            dl = vc.vmul(inv, cf3i @ dw)
            verts[idx] = verts[idx] + dl
            stats["maxPush"] = max(stats["maxPush"], dw.length)
        stats["iterations"] = it_no + 1
    return verts, stats


class _Probe:
    """Minimal Item-like holder for a garment under fitting (world verts from local verts)."""

    def __init__(self, local_verts, faces, cf, scale):
        self.verts = [cf @ vc.vmul(scale, v) for v in local_verts]
        self.faces = faces

    def bounds(self):
        lo = Vector(tuple(min(v[i] for v in self.verts) for i in range(3)))
        hi = Vector(tuple(max(v[i] for v in self.verts) for i in range(3)))
        return lo, hi


# --------------------------------------------------------------------------- visibility
def _face_data(it):
    out = []
    for f in it.faces:
        vs = [it.verts[i] for i in f]
        c = sum(vs, Vector((0, 0, 0))) / len(vs)
        n = Vector((0, 0, 0))
        area = 0.0
        for k in range(1, len(vs) - 1):
            cr = (vs[k] - vs[0]).cross(vs[k + 1] - vs[0])
            n += cr
            area += cr.length / 2
        if n.length < 1e-12:
            continue
        out.append((c, n.normalized(), area))
    return out


def visible_fraction(item_idx, soup, lower_soup=None, reach=14.0):
    """Area-weighted fraction of the item's OUTER faces that some probe ray reaches without a foreign hit.

    Inner faces (the ray along the normal meets a lower layer within 0.12 studs) are not counted. Own-module
    hits are ignored so self-occlusion of rings and tubes is not punished.
    """
    it = soup.items[item_idx]
    seen = total = 0.0
    for c, n, area in _face_data(it):
        if lower_soup is not None:
            h = lower_soup.ray(c + n * 0.003, n, 0.12)
            if h is not None:
                continue
        total += area
        vis = False
        for d in (n, (n + UP * 0.5).normalized(), (n - UP * 0.5).normalized()):
            pos = c + d * 0.01
            for _ in range(5):
                h = soup.ray(pos, d, reach)
                if h is None:
                    vis = True
                    break
                if h[2] != item_idx:
                    break
                pos = h[0] + d * 0.004
            if vis:
                break
        if vis:
            seen += area
    return (seen / total if total > 0 else 0.0), total


def face_visible(soup, c, dirs, ignore=(), reach=14.0):
    """True when a ray from c along any dir leaves the soup without hitting an item outside `ignore`."""
    for d in dirs:
        pos = c + d * 0.004
        ok = True
        for _ in range(6):
            h = soup.ray(pos, d, reach)
            if h is None:
                break
            if h[2] not in ignore:
                ok = False
                break
            pos = h[0] + d * 0.004
        if ok:
            return True
    return False


# --------------------------------------------------------------------------- islands
def island_stats(geo):
    """[(face_range, volume, area)] per closed island; thickness estimate 3V/A (sphere r/1, slab t/6)."""
    out = []
    for f0, f1 in geo.islands:
        fs = geo.faces[f0:f1]
        vol = vc.signed_volume(geo.verts, fs)
        area = 0.0
        for f in fs:
            a = geo.verts[f[0]]
            for k in range(1, len(f) - 1):
                area += (geo.verts[f[k]] - a).cross(geo.verts[f[k + 1]] - a).length / 2
        out.append(((f0, f1), vol, area))
    return out


def island_components(geo, tol=0.03):
    """Connected components of islands: two islands join when a vertex of one lies within tol of the other."""
    n = len(geo.islands)
    parent = list(range(n))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    trees, verts_of = [], []
    for f0, f1 in geo.islands:
        used = sorted({i for f in geo.faces[f0:f1] for i in f})
        idx = {g: k for k, g in enumerate(used)}
        vs = [tuple(geo.verts[g]) for g in used]
        fs = [tuple(idx[i] for i in f) for f in geo.faces[f0:f1]]
        trees.append(BVHTree.FromPolygons(vs, fs))
        verts_of.append([geo.verts[g] for g in used])
    for a in range(n):
        for b in range(a + 1, n):
            if find(a) == find(b):
                continue
            joined = False
            for v in verts_of[a]:
                loc, _nrm, _i, dist = trees[b].find_nearest(v, tol)
                if loc is not None:
                    joined = True
                    break
            if not joined:
                for v in verts_of[b]:
                    loc, _nrm, _i, dist = trees[a].find_nearest(v, tol)
                    if loc is not None:
                        joined = True
                        break
            if joined:
                parent[find(a)] = find(b)
    comps = {}
    for i in range(n):
        comps.setdefault(find(i), []).append(i)
    return list(comps.values())


# --------------------------------------------------------------------------- per-instance QA
def build_items(inst, rank_of):
    """Items for every module of an assembled instance (world = lifted chain cframe @ scale)."""
    return [Item(m, inst.cf[m.part], inst.scales[m.part], rank_of(m)) for m in inst.mods]


def lowers_for(g, items, lower_ok):
    return [it for it in items if it.rank < g.rank and lower_ok(it.mod, g.mod)]


def assembled_qa(inst, rank_of, is_fitted, lower_ok, ear_exempt, vis_min, eye_check=None):
    """Layering QA of one assembled variant. Returns (report dict, error strings)."""
    errors = []
    items = build_items(inst, rank_of)
    rep = {"pokes": [], "verified": {}, "visible": {}}
    for g in items:
        if not is_fitted(g.mod):
            continue
        lows = lowers_for(g, items, lower_ok)

        def flt(it, vi, g=g):
            return not (ear_exempt and ear_exempt(it.mod, vi, g.mod))

        pokes, covered, tested = find_pokes(g, lows, flt, region_ok=make_region_ok(g.mod.regions, g.cf, g.scale))
        pokes = [p for p in pokes if p[3] > MIN_DEPTH]
        by = {}
        for key, vi, d, depth, gl in pokes:
            e = by.setdefault(key, [0, 0.0])
            e[0] += 1
            e[1] = max(e[1], depth)
        for key, (n, worst) in sorted(by.items()):
            rep["pokes"].append({"garment": g.key, "lower": key, "vertices": n, "worstStuds": round(worst, 4)})
            errors.append(f"{inst.id}: {n} vertices of {key} poke through {g.key} (worst {worst:.3f} studs)")
        verified = covered + len(pokes)
        rep["verified"][g.key] = {"verified": verified, "tested": tested}
        if verified == 0:
            errors.append(f"{inst.id}: check of {g.key} verified zero vertices (tested {tested})")
    soup = Soup(items)
    for k, g in enumerate(items):
        if g.mod.kind == "body":
            continue
        lows = [it for it in items if it.rank < g.rank]
        low_soup = Soup(lows) if lows else None
        frac, area = visible_fraction(k, soup, low_soup)
        need = vis_min(g.mod)
        rep["visible"][g.key] = {"fraction": round(frac, 3), "area": round(area, 3), "required": need}
        if frac < need:
            errors.append(f"{inst.id}: {g.key} only {frac * 100:.0f}% visible (needs {need * 100:.0f}%)")
    if eye_check:
        errors += eye_check(inst, items, soup, rep)
    return rep, errors


def _grounded(v, d, floor=0.0):
    """Downward probes under the soles do not count: the character stands on the ground."""
    return d.y < -0.6 and v.y < floor + 0.12


def _escapes(soup, v, d, own, reach=20.0):
    """True when the ray from v along d leaves the soup (hits of the vertex's own module are ignored)."""
    pos = v + d * 0.012
    for _ in range(6):
        h = soup.ray(pos, d, reach)
        if h is None:
            return True
        if h[2] != own:
            return False
        pos = h[0] + d * 0.004
    return False



def needle_faces(geo, min_edge=0.3, max_aspect=0.06):
    """Triangles that are long and thin (area / longest edge^2 below max_aspect, longest edge above min_edge).

    A cap fan pulled to the wrong pole or a zero-width strip shows up here; closed islands do not."""
    out = []
    for fi, f in enumerate(geo.faces):
        vs = [geo.verts[i] for i in f]
        for k in range(1, len(vs) - 1):
            a, b, c = vs[0], vs[k], vs[k + 1]
            area = (b - a).cross(c - a).length / 2
            longest = max((b - a).length, (c - b).length, (a - c).length)
            if longest > min_edge and area / (longest * longest) < max_aspect:
                out.append((fi, round(longest, 3), round(area / (longest * longest), 4)))
    return out


def make_region_ok(regions, cf, scale):
    """Coverage declaration test: world point -> True when it lies inside a declared covered region of the garment.

    A region is {y0, y1, arc, cx, cz, mask, capTop, capBottom} in the garment part's local space. Openings are the
    mask holes (plus a one-cell border) and the open rims (0.04 studs inside). Points off the part axis by less than
    0.1 studs are ignored. Returns None when the garment declares no region (nothing is then checked)."""
    regs = [r for r in regions]
    if not regs:
        return None
    inv = Vector((1.0 / scale[0], 1.0 / scale[1], 1.0 / scale[2]))
    cfi = cf.inverted()

    def ok(w):
        p = vc.vmul(inv, cfi @ w)
        for reg in regs:
            dx, dz = p.x - reg["cx"], p.z - reg["cz"]
            if math.hypot(dx, dz) < 0.1:
                continue
            lo = reg["y0"] + (-1.0 if reg["capBottom"] else 0.04)
            hi = reg["y1"] + (1.0 if reg["capTop"] else -0.04)
            if p.y < lo or p.y > hi:
                continue
            a = math.degrees(math.atan2(dx, -dz))
            a0, a1 = reg["arc"]
            if a1 - a0 < 360:
                aa = a
                while aa < a0 - 4:
                    aa += 360
                while aa > a0 + 360 - 4:
                    aa -= 360
                if aa < a0 + 4 or aa > a1 - 4:
                    continue
            if reg["mask"] is not None and not all(
                    reg["mask"](p.y + dy, a + da) for dy in (-0.06, 0.0, 0.06) for da in (-8, 0, 8)):
                continue
            return True
        return False

    return ok
