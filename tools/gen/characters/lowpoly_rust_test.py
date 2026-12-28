"""Visual test: the low-poly plate armour in three states (fine, normal, rusty) with facet vertex colours only, no texture.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/lowpoly_rust_test.py -- --out DIR [--states fine,normal,rusty] [--res 1200] [--samples 48]

Writes rost-figuren.png (three figures) and rost-nah.png (three breastplates). Pieces: lowpoly_human_kit.py; light, material
and camera: lowpoly_build.py. Per R15 part: notches are carved into the welded solids, the steel facets are split only where
wear shows, then every small facet gets a colour from distances (rims, trims, rivets) and noise. Clean metal keeps the shade
of the facet it was split from. Deterministic. Pictures only: nothing is exported, and this is not verified in Studio.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector, noise
from mathutils.kdtree import KDTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import lowpoly_build as lb  # noqa: E402
import lowpoly_human_kit as hk  # noqa: E402
import lowpoly_lib as L  # noqa: E402
from lowpoly_body import PARTS  # noqa: E402

V, STUD = Vector, lb.STUD
WORN = [("face", "human_m_plain"), ("beard", "human_m_beard_boxed"), ("headgear", "human_m_kettle"), ("outfit", "plate"),
        ("legs", "plate"), ("shins", "human_m_greaves"), ("footwear", "hero_boots")]
POSE = {"LeftUpperArm": (4, -8, 0), "RightUpperArm": (4, -8, 0), "LeftLowerArm": (-14, 0, 0), "RightLowerArm": (-14, 0, 0),
        "LeftUpperLeg": (0, -4, 4), "RightUpperLeg": (0, -4, 4)}
HAIR_RGB = (112, 74, 45)
NOTCH = (.0123, .0456, .0789)       # marks carved faces until they are painted
LABEL = {"fine": "FEIN / FINE", "normal": "NORMAL", "rusty": "ROSTIG / RUSTY"}
STATE = {   # steel, gold and iron of the state, contrast of the baked sheen
    "fine": dict(steel="#bfcad4", gold="#deab45", iron="#6a747e", sheen=.52),
    "normal": dict(steel="#8f959a", gold="#b98c40", iron="#555b61", sheen=.10),
    "rusty": dict(steel="#6a6b6a", gold="#86683a", iron="#463d38", sheen=.05),
}
COARSE, SMALL = .15, .052           # edge length (studs) of split facets: anywhere on worn steel, and where wear shows
# Wear per part (left names; "R:" = right side only): notches (path of (angle, height), width, depth) and dents (angle, height,
# radius, depth). Heights are fractions of the part's own steel, from its lowest to its highest point.
SCRATCHES = {
    "UpperTorso": [([(-30, .70), (-20, .64), (-12, .59)], .018, .010), ([(-22, .60), (-14, .55)], .013, .007), ([(8, .42), (18, .48)], .016, .009), ([(-20, .30), (-13, .36)], .018, .010)],
    "Head": [([(12, .52), (24, .62), (32, .74)], .020, .012)],
    "LeftUpperArm": [([(48, .70), (72, .60)], .022, .012)], "RightUpperArm": [([(-20, .62), (-42, .72)], .022, .012)],
    "LeftLowerArm": [([(0, .62), (22, .50)], .020, .010)], "RightLowerArm": [([(-15, .45), (8, .56)], .020, .010)],
    "LeftUpperLeg": [([(-20, .70), (12, .56)], .022, .012)], "RightUpperLeg": [([(0, .42), (24, .52)], .022, .012)],
    "LeftLowerLeg": [([(-10, .34), (18, .44)], .020, .010)], "RightLowerLeg": [([(-22, .50), (6, .40)], .020, .010)],
}
NOTCHES = {
    "UpperTorso": [([(-36, .74), (-20, .63), (-2, .52)], .055, .034), ([(6, .36), (18, .44), (30, .50)], .046, .030), ([(-24, .25), (-15, .33)], .040, .026),
                   ([(28, .72), (36, .78)], .045, .030)],
    "Head": [([(10, .50), (22, .62), (30, .76)], .045, .026)],
    "LeftUpperArm": [([(44, .72), (74, .58)], .050, .026), ([(20, .36), (34, .44)], .040, .020)], "RightUpperArm": [([(-14, .60), (-42, .74)], .050, .026)],
    "LeftLowerArm": [([(-4, .64), (24, .48)], .042, .020)], "RightLowerArm": [([(-18, .42), (10, .56)], .042, .020)],
    "LeftUpperLeg": [([(-24, .72), (14, .54)], .046, .024)], "RightUpperLeg": [([(-4, .40), (26, .52)], .046, .024)],
    "LeftLowerLeg": [([(-14, .32), (20, .44)], .042, .022)], "RightLowerLeg": [([(-24, .52), (8, .38)], .042, .022)],
}
DENTS = {
    "UpperTorso": [(14, .62, .17, .060), (-28, .42, .14, .050)], "Head": [(-26, .62, .15, .050)], "LeftUpperArm": [(70, .82, .13, .045)],
    "RightUpperArm": [(-62, .48, .11, .035)], "LeftUpperLeg": [(6, .34, .12, .035)], "RightUpperLeg": [(-10, .72, .12, .035)],
    "RightLowerLeg": [(4, .62, .09, .025)], "LeftLowerArm": [(40, .55, .08, .020)],
}


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def turbulence(p, freq, seed, octaves=3):
    """Perlin noise with octaves, about -1..1."""
    q, s, k = p * freq + V((seed * 7.31, seed * 3.17, seed * 5.77)), 0.0, 1.0
    for _ in range(octaves):
        s, q, k = s + k * noise.noise(q), q * 2.03, k * .5
    return s


def weld(rows):
    """Kit rows (loose polygons) as triangles on shared vertices, so that every solid is closed again."""
    g, seen = L.Geo(), {}
    for pts, c in rows:
        ids = []
        for p in pts:
            k = tuple(round(x, 5) for x in p)
            if k not in seen:
                seen[k] = len(g.v)
                g.v.append(V(p))
            ids.append(seen[k])
        for k in range(1, len(ids) - 1):
            f = [ids[0], ids[k], ids[k + 1]]
            if len(set(f)) == 3 and (g.v[f[1]] - g.v[f[0]]).cross(g.v[f[2]] - g.v[f[0]]).length > 1e-8:
                g.f.append(f)
                g.c.append(tuple(c))
    return g


def normal(v, f):
    return (v[f[1]] - v[f[0]]).cross(v[f[2]] - v[f[0]]).normalized()


def split(v, tris, long_edge):
    """One conforming round: the longest edge of a triangle is halved, in all triangles that share it, if long_edge(tri, a, b)."""
    mid = {}
    for i, (f, _) in enumerate(tris):       # only the longest edge of a triangle: halving all of them keeps slivers slivers
        a, b = max(zip(f, f[1:] + f[:1]), key=lambda e: (round((v[e[0]] - v[e[1]]).length, 6), min(e), max(e)))
        k = (min(a, b), max(a, b))
        if k not in mid and long_edge(i, a, b):
            mid[k] = len(v)
            v.append((v[a] + v[b]) / 2)
    out = []
    for f, parent in tris:
        m = [mid.get((min(a, b), max(a, b))) for a, b in zip(f, f[1:] + f[:1])]
        n = sum(x is not None for x in m)
        if n == 0:
            new = [f]
        elif n == 3:
            new = [[f[0], m[0], m[2]], [m[0], f[1], m[1]], [m[2], m[1], f[2]], [m[0], m[1], m[2]]]
        else:
            while m[0] is None or n == 2 and m[1] is None:      # turn: the split edges come first
                f, m = f[1:] + f[:1], m[1:] + m[:1]
            if n == 1:
                new = [[f[0], m[0], f[2]], [m[0], f[1], f[2]]]
            elif (v[f[0]] - v[m[1]]).length < (v[m[0]] - v[f[2]]).length:
                new = [[m[0], f[1], m[1]], [f[0], m[0], m[1]], [f[0], m[1], f[2]]]
            else:
                new = [[m[0], f[1], m[1]], [f[0], m[0], f[2]], [m[0], m[1], f[2]]]
        out += [(t, parent) for t in new]
    return out, bool(mid)


def cloud(points):
    kd = KDTree(max(1, len(points)))
    for i, p in enumerate(points):
        kd.insert(p, i)
    if not points:
        kd.insert(V((0, 0, 99)), 0)
    kd.balance()
    return kd


def along(a, b, step=.02):
    n = max(1, math.ceil((b - a).length / step))
    return [a.lerp(b, i / n) for i in range(n + 1)]


class Metal:
    """Where the wear of one part sits: distances to rims, trims, rivets and notches, plus noise."""

    def __init__(self, g, kinds, seed):
        self.seed = seed
        norms, edges = [normal(g.v, f) for f in g.f], {}
        for i, f in enumerate(g.f):
            for a, b in zip(f, f[1:] + f[:1]):
                edges.setdefault((min(a, b), max(a, b)), []).append(i)
        rim, trim, notch = [], [], []
        link = list(range(len(g.f)))        # union-find over the gold faces: small islands are rivets

        def top(i):
            while link[i] != i:
                i = link[i]
            return i
        for (a, b), fs in edges.items():
            ks = {kinds[i] for i in fs}
            if "steel" in ks and ks <= {"steel", "back"} and len(fs) == 2 and norms[fs[0]].dot(norms[fs[1]]) < .80 or ks == {"steel", "back"}:
                rim += along(g.v[a], g.v[b])
            if ks == {"gold"}:
                for i in fs[1:]:
                    link[top(i)] = top(fs[0])
            if ks & {"gold", "iron"}:
                trim += along(g.v[a], g.v[b], .03)
            if "notch" in ks:
                notch += along(g.v[a], g.v[b], .015)
        isles = {}
        for i, k in enumerate(kinds):
            if k == "gold":
                isles.setdefault(top(i), set()).update(g.f[i])
        self.rivets = []
        for ids in isles.values():
            ps = [g.v[i] for i in sorted(ids)]
            c = sum(ps, V()) / len(ps)
            if max((p - c).length for p in ps) < .06:
                self.rivets.append(c)
        self.rim, self.trim, self.notch = cloud(rim), cloud(trim), cloud(notch)

    def streak(self, p):
        """Runs of rusty water: below every rivet, and here and there below a trim."""
        s = 0.0
        for c in self.rivets:
            d, side = c.z - p.z, math.hypot(c.x - p.x, c.y - p.y)
            if -.03 < d < .34:
                s = max(s, (1 - smooth(.10, .34, d)) * (1 - smooth(.022, .055, side)))
        lane = noise.noise(V((p.x * 9, p.y * 9, p.z * .8 + self.seed * 3.3)))
        if lane > .08:
            for up in (.05, .10, .16, .22, .28):
                if self.trim.find(p + V((0, 0, up)))[2] < .035:
                    s = max(s, (1 - up / .34) * smooth(.08, .30, lane))
                    break
        return s

    def rust(self, p):
        """Rust strength; bare metal below .5."""
        near = lambda kd, r: math.exp(-(kd.find(p)[2] / r) ** 2)  # noqa: E731
        patch = turbulence(p, 1.9, self.seed)                 # where the armour got wet at all
        grain = turbulence(p, 7.5, self.seed + 4, 2)
        r = .10 + .58 * max(0, patch) + .22 * grain
        r += (.38 + .45 * patch) * max(near(self.rim, .050), near(self.trim, .060)) + .50 * near(self.notch, .030)
        return r + .55 * self.streak(p)

    def wear(self, p):
        """(scuffed bright rims, dull dirt beside the trims), each 0..1, for the normal state."""
        n = turbulence(p, 5.5, self.seed, 2)
        rim = math.exp(-(self.rim.find(p)[2] / .022) ** 2)
        dirt = math.exp(-(self.trim.find(p)[2] / .045) ** 2)
        return rim * smooth(.05, .40, n), dirt * smooth(.0, .40, -n)


RUSTS = ("#35231b", "#4a2c1c", "#663a20", "#854a22", "#a9622b")


def paint_rust(r, p, seed, steel):
    """Bare steel, a brown stain at the border, then rust from dark crust to fresh orange."""
    if r < .36:
        return steel
    if r < .50:
        return L.mix(steel, RUSTS[2], .30 if r < .43 else .62)
    tone = turbulence(p, 10, seed + 9, 2) * 2.6 + 1.9 + (.6 if r < .64 else -.35 if r > 1.0 else 0)
    return L.hexc(RUSTS[min(4, max(0, int(tone + .5)))])


def sheen(n, k):
    """Baked reflection of a bright sky and a dark ground: the only gloss that vertex colours can give."""
    return 1 + k * (.75 * smooth(-.35, .55, n.z + .35 * n.x - .15 * n.y) + .5 * smooth(.90, 1.0, n.dot(V((.42, -.80, .43)))) - .55)


def kind_of(c):
    if max(abs(a - b) for a, b in zip(c, NOTCH)) < 1e-6:
        return "notch", 1.0
    for name, base in (("steel", hk.STEEL), ("gold", hk.GOLD), ("iron", hk.IRON)):
        k = hk.factor(c, base)
        if k is not None:
            return ("back" if name == "steel" and k < .57 else name), k
    return None, 1.0


def wear_spots(g, part, x):
    """Point and normal on the outside of the part at (angle, height fraction of its steel)."""
    zs = [g.v[j].z for f, c in zip(g.f, g.c) if kind_of(c)[0] == "steel" for j in f]
    s = L.Surf(g, x, 0)
    return lambda a, h: s.at(a, min(zs) + h * (max(zs) - min(zs)))


def metal_part(rows, part, state, x):
    """[(points, linear colour)] of one part's metal in one state."""
    seed, cfg = PARTS.index(part) + 1, STATE[state]
    g = weld(rows)
    spot = wear_spots(g, part, x)
    cuts = {"normal": SCRATCHES, "rusty": NOTCHES}.get(state, {}).get(part, [])
    if cuts:
        paths = []
        for path, w, d in cuts:
            hits = [spot(a, z) for a, z in L.resample(path, False, 9.0, 1.0)]
            paths.append(([p for p, _ in hits], [n for _, n in hits], w, d))
        L.carve(g, paths, NOTCH)
    kinds, ks = map(list, zip(*(kind_of(c) for c in g.c)))
    m = Metal(g, kinds, seed)
    dents = [(*spot(a, z), r, d) for a, z, r, d in DENTS.get(part, [])] if state == "rusty" else []
    # shade of the whole facet, before anything is split
    norms = [normal(g.v, f) for f in g.f]
    shade = [L.facet_shade([g.v[j] for j in f], n) for f, n in zip(g.f, norms)]
    v, tris, first = [p.copy() for p in g.v], [(list(f), i) for i, f in enumerate(g.f)], len(g.v)
    if state != "fine":
        worn = lambda i: kinds[tris[i][1]] in ("steel", "notch")  # noqa: E731
        more = True
        while more:
            tris, more = split(v, tris, lambda i, a, b: worn(i) and (v[a] - v[b]).length > COARSE)
        memo = {}

        def shows(p):
            k = tuple(round(q, 4) for q in p)
            if k not in memo:
                memo[k] = (m.rust(p) > .33 or any((p - q).length < r * 1.05 for q, _, r, _ in dents)) if state == "rusty" else max(m.wear(p)) > .22
            return memo[k]
        small, more = SMALL if state == "rusty" else SMALL * 1.1, True
        while more:
            want = [worn(i) and any(shows(p) for p in (*(v[j] for j in f), sum((v[j] for j in f), V()) / 3)) for i, (f, _) in enumerate(tris)]
            tris, more = split(v, tris, lambda i, a, b: want[i] and (v[a] - v[b]).length > small)  # noqa: B023
        # shift new points inside their facet, so that the borders of the spots are ragged instead of a regular grid
        at = {}
        for i, (f, _) in enumerate(tris):
            for j in f:
                at.setdefault(j, []).append(i)
        for j in range(first, len(v)):
            around = at.get(j, [])
            if not around or len({tris[i][1] for i in around}) > 1:
                continue
            n, old = norms[tris[around[0]][1]], v[j]
            size = min((v[q] - old).length for i in around for q in tris[i][0] if q != j)
            u = n.orthogonal().normalized()
            a, k = L.rnd(old.x, old.y, old.z) * 2 * math.pi, .38 * size
            v[j] = old + (u * math.cos(a) + n.cross(u) * math.sin(a)) * k
            if any(normal(v, tris[i][0]).dot(n) < .9 for i in around):
                v[j] = old
    # colours are taken before the dents, so that spots do not depend on them
    out = []
    steel0, back = L.hexc(cfg["steel"]), .45
    colours = []
    for f, parent in tris:
        kind, k, n = kinds[parent], ks[parent], norms[parent]
        p = (v[f[0]] + v[f[1]] + v[f[2]]) / 3
        gloss = shade[parent] * sheen(n, cfg["sheen"])
        if kind in ("gold", "iron"):
            c = L.mul(cfg[kind], k * gloss)
        elif kind == "back":
            c = L.mul(steel0, back * shade[parent])
        else:
            base = L.mul(steel0, k)
            if state == "fine":
                c = base
            elif state == "normal":
                bright, dirt = m.wear(p)
                c = L.mul(steel0, .66) if kind == "notch" else L.mul(base, 1.20 if bright > .45 else .80 if dirt > .45 else 1)
            else:
                r = m.rust(p) + (.3 if kind == "notch" else 0)
                c = paint_rust(r, p, seed, base)
                if kind == "notch":
                    c = L.mul(c, .72)
            c = L.mul(c, gloss)
        colours.append(c)
    for q, n, r, d in dents:
        for j, p in enumerate(v):
            t = (p - q).length / r
            if t < 1:
                v[j] = p - n * d * (1 - t * t) ** 1.5
    for (f, _), c in zip(tris, colours):
        out.append(([v[j] for j in f], c))
    return out


def figure(rig, K, state, mat):
    """The worn figure as posable meshes for lowpoly_build.pose_worn; the metal sits on its own mesh per part."""
    lin = lambda q: q / 12.92 if q <= .04045 else ((q + .055) / 1.055) ** 2.4  # noqa: E731
    enc = lambda q: q * 12.92 if q <= .0031308 else 1.055 * q ** (1 / 2.4) - .055  # noqa: E731
    tone = [lin(q / 255) for q in hk.TONES["human_medium"][0]]
    have = {(k[1], k[2]) for k in K.rows if k[0] == "body"}
    body = {p: next(o for o in ("shirt", "trousers", "base") if (o, p) in have) for p in PARTS if p != "Head"}
    F, count = {"rig": rig, "objs": {}, "attach": {}}, {}
    for part in PARTS:
        plain, metal = [], []
        for (slot, option, p, _kind, ch), rows in K.rows.items():
            if p != part or not ((slot, option) in WORN or slot == "body" and body.get(p) == option):
                continue
            for pts, c in rows:
                if ch is None and slot != "body" and kind_of(c)[0]:
                    metal.append((pts, c))
                    continue
                n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
                if len(pts) > 3:
                    n += (pts[2] - pts[0]).cross(pts[3] - pts[0])
                if n.length < 1e-9:
                    continue
                k = L.facet_shade(pts, n.normalized())
                if ch and ch.startswith("skin"):
                    c = [a * b * k for a, b in zip(c, tone)]
                elif ch:
                    c = [lin(enc(a * k) * h / 255) for a, h in zip(c, HAIR_RGB)]
                else:
                    c = [a * k for a in c]
                plain.append((pts, c))
        steel = any(kind_of(c)[0] == "steel" for _, c in metal)
        if steel:
            metal = metal_part(metal, part, state, rig.centre[part].x if part.startswith(("Left", "Right")) else 0.0)
            count[part] = len(metal)
        for name, rows in ((part, plain), (part + " metal", metal)):
            if not rows:
                continue
            me = bpy.data.meshes.new(name)
            vs, fs, cs = [], [], []
            for pts, c in rows:
                fs.append(list(range(len(vs), len(vs) + len(pts))))
                vs += [p * STUD for p in pts]
                cs += [min(1.0, max(0.0, q)) for _ in pts for q in (*c, 1.0)]
            me.from_pydata(vs, [], fs)
            me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER").data.foreach_set("color", cs)
            me.materials.append(mat)
            o = bpy.data.objects.new(f"{state} | {name}", me)
            bpy.context.scene.collection.objects.link(o)
            F["objs"][name], F["attach"][name] = o, part
    print(f"{state}: metal {sum(count.values())} triangles, largest {max(count.values())};", count)
    lb.pose_worn(F, POSE)
    return F


def caption(cam):
    """White lettering that stays at the lower edge of the picture."""
    c = bpy.data.curves.new("Caption", "FONT")
    c.align_x, c.size = "CENTER", .026
    m = bpy.data.materials.new("Caption")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0, 0, 0, 1)
    b.inputs["Emission Color"].default_value = (1, 1, 1, 1)
    b.inputs["Emission Strength"].default_value = 1
    c.materials.append(m)
    o = bpy.data.objects.new("Caption", c)
    bpy.context.scene.collection.objects.link(o)
    o.parent, o.location = cam, (0, -.198, -1)
    o.visible_shadow = o.visible_diffuse = o.visible_glossy = False
    return c


def side_by_side(files, target):
    images = [bpy.data.images.load(str(f)) for f in files]
    w, h = images[0].size
    rows = [list(i.pixels) for i in images]
    out = bpy.data.images.new(target.stem, w * len(files), h)
    out.pixels = [q for y in range(h) for px in rows for q in px[y * w * 4:(y + 1) * w * 4]]
    out.filepath_raw, out.file_format = str(target), "PNG"
    out.save()


def main():
    ap = argparse.ArgumentParser(prog="lowpoly_rust_test.py")
    ap.add_argument("--out", required=True)
    ap.add_argument("--states", default="fine,normal,rusty")
    ap.add_argument("--res", type=int, default=1200)
    ap.add_argument("--samples", type=int, default=48)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    rig, K = hk.build()
    mat = lb.material()
    cam, turn = lb.stage(1, a.samples)
    text = caption(cam)
    height = (rig.centre["Head"].z + rig.size("Head")[1] / 2) * STUD
    chest = rig.centre["UpperTorso"].z * STUD
    full, near = [], []
    for state in a.states.split(","):
        F = figure(rig, K, state, mat)
        text.body = LABEL[state]
        full.append(out / f"_full-{state}.png")
        lb.shot(cam, turn, full[-1], (0, 0, height * .49), height * 2.75, 28, 6, 85, (int(a.res * .62), a.res))
        near.append(out / f"_near-{state}.png")
        lb.shot(cam, turn, near[-1], (0, 0, chest + .02), 1.35, 20, 4, 85, (int(a.res * .80), a.res))
        for o in F["objs"].values():
            bpy.data.meshes.remove(o.data)
    side_by_side(full, out / "rost-figuren.png")
    side_by_side(near, out / "rost-nah.png")
    for f in full + near:
        f.unlink()


if __name__ == "__main__":
    main()
