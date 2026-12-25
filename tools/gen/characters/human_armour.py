"""Trimmed steel knight armour of the modular human kit. Original design with its own emblem (a lantern above a river
wave), draft art.

Imported by human_people.py. Every mesh is People_Armour_*, rigid on ONE R15 part, in the flat materials of
its armour style's materials with the primary one dominant; right pieces are the mirrored left ones. Each plate is sampled
round what is really worn under it (body plus shirt, trousers and sleeves), so it follows the body. Torso plates are fitted per body family, the helmet per head kind,
limb plates per limb family (male and fat share their limbs); hands and feet are shared by all. Wear and rarity are
never part of a mesh (docs/CHARACTER-VARIANTS.md, "Knight armour").
"""
import math

from mathutils import Matrix, Vector

import chars_common as cc
import human_bandit as hbn
import human_body as hb
import orc_body as orc

PREFIX = "People_Armour_"
METAL, DARK, BRASS, LEATHER = "Armour_Metal", "Armour_Dark", "Armour_Brass", "Armour_Leather"
ACCENT, BONE = "Armour_Accent", "Armour_Bone"  # plume, cloth, gem; horn
cc.PALETTE.update({METAL: ((166, 173, 184), 0.55, 0.36), DARK: ((62, 67, 78), 0.50, 0.50),
                   BRASS: ((196, 146, 66), 0.55, 0.36), LEATHER: ((96, 60, 38), 0.0, 0.75),
                   ACCENT: ((158, 26, 28), 0.0, 0.80), BONE: ((206, 190, 156), 0.0, 0.55)})
TAU = math.tau
# Cuisse outline per limb family: how far the top edge dips in front, how far the plate reaches round the back and the
# inside of the thigh (radians from the outer side and from the front), and how far the top edge drops at the back.
CUISSE = {"male": (0.23, 1.9, 1.15, 0.13), "female": (0.23, 1.9, 1.15, 0.13), "heavy-man": (0.30, 1.9, 1.1, 0.13),
          "heavy-woman": (0.29, 1.9, 1.15, 0.15)}
FRONT, BACK = hbn.FRONT, hbn.BACK
OUT = math.pi  # outer side of a LEFT limb (-X); its torso / other-leg side is angle 0
SIDES = ("Left", "Right")
TORSO_FAMILIES = ("male", "fat", "female", "heavy-man", "heavy-woman")
LIMB_FAMILY = {f: "male" if f == "fat" else f for f in TORSO_FAMILIES}
HEAD_KINDS = ("man", "woman", "heavy-man", "heavy-woman")
# built by human_helmets.py, beside the steel helm
HELM_STYLES = ("Winged", "Hoplite", "Great", "Kettle", "Officer", "Sallet", "Bascinet", "Barbute", "Dread", "Warlord")
# fit piece -> triangle budget of its mesh
BUDGET = {"Helm": 3000, "Chest": 3000, "Fauld": 1200, "Pauldron": 1300, "Bracer": 700, "Gauntlet": 700,
          "Cuisse": 1500, "Greave": 950, "Sabaton": 500, "LeatherChest": 3500,
          "PteruBelt": 3000}
# LeatherChest, measured: 3086 tris (budget 3500); buried standing max 0.14, other poses 0.12 (limits 0.20, 0.15),
# counter-check 0.31-0.34; leather share 0.74-0.78 (least 0.6); worst beard kept (long) 0.09 (limit 0.12), very-long 0.25;
# shoulder strap ends off the plates at most 0.004 (limit 0.02; former fixed ends 0.09-0.13)
SET_BUDGET = 16500  # body pieces and the most expensive helmet
HOSTS = {"Chest": "UpperTorso", "Fauld": "LowerTorso", "Pauldron": "UpperArm", "Bracer": "LowerArm",
         "Gauntlet": "Hand", "Cuisse": "UpperLeg", "Greave": "LowerLeg", "Sabaton": "Foot",
         "LeatherChest": "UpperTorso",
         "PteruBelt": "LowerTorso"}
# the body families the banded leather cuirass is fitted to
LEATHER_FAMILIES = ("male", "female", "heavy-man")


def kind_of(name):
    return name.removeprefix("Armour_").removeprefix(PREFIX).split("_")[0]


def mesh_name(kind, side=None, family=None):
    name = PREFIX + kind + (f"_{side}" if side else "")
    if kind == "Helm":
        return f"{name}_head-{family}"
    if kind in ("Chest", "Fauld", "LeatherChest", "PteruBelt"):
        return f"{name}_{family}"
    return name if kind in ("Gauntlet", "Sabaton") else f"{name}_{LIMB_FAMILY[family]}"


def body_fit(family):
    """fit piece name -> mesh of one body family."""
    out = {f"Armour_{k}": mesh_name(k, family=family) for k in ("Chest", "Fauld")}
    if family in LEATHER_FAMILIES:
        out["Armour_LeatherChest"] = mesh_name("LeatherChest", family=family)
        out["Armour_PteruBelt"] = mesh_name("PteruBelt", family=family)
    for side in SIDES:
        for k in ("Pauldron", "Bracer", "Gauntlet", "Cuisse", "Greave", "Sabaton"):
            out[f"Armour_{k}_{side}"] = mesh_name(k, side, family)
    return out


def head_fit(kind):
    return {"Armour_Helm": mesh_name("Helm", family=kind),
            **{f"Armour_Helm_{s}": mesh_name("Helm", s, kind) for s in HELM_STYLES}}


# --------------------------------------------------------------------------- helpers
def offset(src, dst, joint):
    """Shift that puts part-local geometry of `src` into the frame of `dst`, both joined at `joint`."""
    return hb.att(dst, joint + "RigAttachment") - hb.att(src, joint + "RigAttachment")


def shifted(items, name, by=(0, 0, 0)):
    return hbn.shifted(items[name], by)


def mirrored(g):
    return g.mirrored_x()


def gauss(x, s):
    return math.exp(-(x / s) ** 2)


def turn(a, b):
    return math.remainder(a - b, TAU)


def smooth(w, passes=2):
    """Forged, not sampled: raise hollows towards their neighbours. Never below the sampled surface."""
    n = len(w.rad)
    for _ in range(passes):
        old = [list(r) for r in w.rad]
        for i in range(n):
            left = old[(i - 1) % n] if w.closed else old[max(i - 1, 0)]
            right = old[(i + 1) % n] if w.closed else old[min(i + 1, n - 1)]
            for j in range(w.nv + 1):
                near = (left[j] + right[j] + old[i][max(j - 1, 0)] + old[i][min(j + 1, w.nv)]) / 4
                w.rad[i][j] = max(old[i][j], near)


def walk(w, i, d, extra, top=False):
    """Point on column i of a plate, d studs along its surface from the lower (or upper) edge; d < 0 lies beyond it."""
    pts = [w.point(i, j, extra) for j in (range(w.nv, -1, -1) if top else range(w.nv + 1))]
    if d < 0:
        return pts[0] + (pts[0] - pts[1]).normalized() * -d
    for a, b in zip(pts, pts[1:]):
        step = (b - a).length
        if d <= step:
            return a.lerp(b, d / step)
        d -= step
    return pts[-1]


def band(g, at, n, closed, profile, mats):
    """A solid strip along n stations: at(i, x, y) places the profile point (x, y) of station i. mats: one material per
    profile side."""
    m = len(profile)
    verts = [at(i, *p) for i in range(n) for p in profile]
    faces, out = [], []
    for i in range(n if closed else n - 1):
        k = (i + 1) % n
        for a in range(m):
            b = (a + 1) % m
            faces.append([i * m + a, i * m + b, k * m + b, k * m + a])
            out.append(mats[a])
    if not closed:
        for i, rev in ((0, True), (n - 1, False)):
            for a in range(1, m - 1):
                f = [i * m, i * m + a, i * m + a + 1]
                faces.append(f[::-1] if rev else f)
                out.append(mats[0])
    g.add(verts, faces, out)


def trim(g, w, edge, width=0.036, lift=0.010, dark=0.0, mat=BRASS):
    """Raised rim along the lower or upper edge of a plate; dark: width of the dark recess line drawn beside it."""
    n, base, top = len(w.angles), w.gap + w.th, edge == "hi"
    ends = [w.point(i, w.nv if top else 0, base) for i in range(n)]
    wide = []
    for i in range(n):  # equally wide where the edge climbs across the columns
        d = ends[(i + 1) % n if w.closed else min(i + 1, n - 1)] - ends[i - 1 if w.closed else max(i - 1, 0)]
        wide.append(min(3.0, d.length / max(math.hypot(d.x, d.z), 1e-6)))

    def at(i, d, e):
        return walk(w, i, d * wide[i] if d > 0 else d, base + e, top)

    if dark:
        band(g, at, n, w.closed, [(-0.004, -0.012), (-0.004, lift), (width, lift), (width, 0.003),
                                  (width + dark, 0.003), (width + dark, -0.012)], [mat, mat, mat, DARK, DARK, DARK])
    else:
        band(g, at, n, w.closed, [(-0.004, -0.012), (-0.004, lift), (width, lift), (width, -0.012)], [mat] * 4)


def hoop(g, over, y0, y1, lift=0.012, n=16, arc=None, mat=LEATHER, sample=None):
    """A strap round everything in the envelope `over`, between two heights (numbers or functions of the angle).
    sample: the two heights its radius is taken over instead of its own, so that a trim lies on the strap below it."""
    a0, a1 = arc or (0.0, TAU)
    angles = [a0 + (a1 - a0) * i / (n - 1 if arc else n) for i in range(n)]
    lo, hi = ([y(a) if callable(y) else y for a in angles] for y in (y0, y1))
    s_lo, s_hi = ([y(a) if callable(y) else y for a in angles] for y in sample) if sample else (lo, hi)
    rad = [over.radius((p + q) / 2, a, q - p, (a1 - a0) / n) for a, p, q in zip(angles, s_lo, s_hi)]
    band(g, lambda i, t, e: over.point(lo[i] + (hi[i] - lo[i]) * t, angles[i], rad[i] + e), n, arc is None,
         [(0, -0.014), (0, lift), (1, lift), (1, -0.014)], [mat] * 4)


def strap(g, w, y0, y1, lift=0.014, cols=None):
    """A leather strap drawn tight over one plate, on the plate's own columns so that it cannot sink into them."""
    cols = cols or range(len(w.angles))
    closed = len(cols) == len(w.angles) and w.closed

    def at(k, y, e):
        i = cols[k]
        ys = w.ys[i]
        j = next((j for j in range(w.nv) if y <= ys[j + 1]), w.nv - 1)
        u = (y - ys[j]) / (ys[j + 1] - ys[j])
        return w.point(i, j, w.gap + w.th + e).lerp(w.point(i, j + 1, w.gap + w.th + e), u)

    band(g, at, len(cols), closed, [(y0, -0.012), (y0, lift), (y1, lift), (y1, -0.012)], [LEATHER] * 4)


def face_of(g, reach=0.0):
    """Front surface (smallest z) of what is built so far, over a small neighbourhood."""
    tree = orc.BVHTree.FromPolygons(g.verts, g.faces)

    def z(x, y):
        hits = [tree.ray_cast(Vector((x + dx * reach, y + dy * reach, -4.0)), Vector((0, 0, 1)))[0]
                for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))]
        return min((h.z for h in hits if h is not None), default=0.0)

    return z


def ribbon(g, z, pts, width, lo, hi, mat, closed=False):
    """A raised line on the front: pts are (x, y), lo and hi its depth and height over the surface z."""
    n = len(pts)
    pts = [Vector(p) for p in pts]
    widths = width if isinstance(width, list) else [width] * n

    def at(i, side, e):
        t = pts[(i + 1) % n if closed else min(i + 1, n - 1)] - pts[i - 1 if closed else max(i - 1, 0)]
        p = pts[i] + Vector((-t.y, t.x)).normalized() * side * widths[i] / 2
        return Vector((p.x, p.y, z(p.x, p.y) - e))

    band(g, at, n, closed, [(-1, lo), (-1, hi), (1, hi), (1, lo)], [mat] * 4)


def relief(g, z, pts, lo, hi, mat, dome=0.0):
    """A raised flat shape on the front, from its outline (x, y), convex enough for a fan round its middle."""
    n = len(pts)
    mid = (sum(p[0] for p in pts) / n, sum(p[1] for p in pts) / n)
    half = [((p[0] + mid[0]) / 2, (p[1] + mid[1]) / 2) for p in pts] if n > 8 else []
    verts = [Vector((x, y, z(x, y) - e)) for e, ring in ((lo, pts), (hi, pts), (hi, half)) for x, y in ring]
    verts += [Vector((*mid, z(*mid) - lo)), Vector((*mid, z(*mid) - hi - dome))]
    back, front = len(verts) - 2, len(verts) - 1
    faces = []
    for i in range(n):
        k = (i + 1) % n
        faces += [[k, i, back], [i, k, n + k, n + i]]
        if half:
            faces += [[n + i, n + k, 2 * n + k, 2 * n + i], [2 * n + i, 2 * n + k, front]]
        else:
            faces.append([n + i, n + k, front])
    g.add(verts, faces, mat)


def emblem(g, cy, r):
    """The set's own badge, raised on the breastplate: a brass lantern over two river waves on a dark roundel."""
    face = face_of(g, 0.05)

    def z(x, y):  # clear of the plate's own curve between two points of the badge
        return face(x, y) - 0.014

    def at(*pts):
        return [(x * r, cy + y * r) for x, y in pts]

    circle = at(*((math.cos(TAU * i / 20), math.sin(TAU * i / 20)) for i in range(20)))
    relief(g, z, circle, -0.045, 0.012, DARK)
    ribbon(g, z, circle, 0.13 * r, -0.045, 0.032, BRASS, closed=True)
    for y, half, lift in ((-0.42, 0.80, 0.026), (-0.64, 0.66, 0.026)):  # the river
        xs = [half * (i / 5 - 1) for i in range(11)]
        ribbon(g, z, at(*((x, y + 0.075 * math.sin(x * 10.5)) for x in xs)),
               [0.03 * r] + [0.115 * r] * 9 + [0.03 * r], 0.0, lift, METAL)
    relief(g, z, at((-0.36, -0.26), (0.36, -0.26), (0.30, -0.13), (-0.30, -0.13)), 0.0, 0.034, BRASS)
    relief(g, z, at((-0.40, 0.33), (0.40, 0.33), (0.15, 0.56), (-0.15, 0.56)), 0.0, 0.034, BRASS)
    for s in (-1, 1):
        ribbon(g, z, at((s * 0.25, -0.15), (s * 0.29, 0.35)), 0.085 * r, 0.0, 0.030, BRASS)
    relief(g, z, at((0, -0.08), (0.12, 0.03), (0.09, 0.14), (0, 0.29), (-0.09, 0.14), (-0.12, 0.03)), 0.0, 0.028, METAL,
           dome=0.010)
    ribbon(g, z, at(*((0.13 * math.cos(TAU * i / 8), 0.68 + 0.13 * math.sin(TAU * i / 8)) for i in range(8))),
           0.06 * r, 0.0, 0.030, BRASS, closed=True)


def buckle(g, z, x, y, w, h):
    ribbon(g, z, [(x - w, y - h), (x + w, y - h), (x + w, y + h), (x - w, y + h)], 0.026, -0.02, 0.022, BRASS,
           closed=True)
    ribbon(g, z, [(x - w, y), (x + w * 0.8, y)], 0.016, -0.02, 0.018, BRASS)


def plate(g, env, y0, y1, gap=0.014, th=0.028, segs=30, rows=6, arc=None, flare=None, ts=None, passes=2,
          rim=(), width=0.036, dark=0.0, rim_mat=BRASS, floor=0.0, close=None, sloped=False, dome=None, crown=None,
          shape=None):
    """One forged plate round an envelope. rim: "lo", "hi", "ends"; close: radius of the closed top ring."""
    w = hbn.Wrap(env, y0, y1, gap=gap, th=th, segs=segs, rows=rows, arc=arc, flare=flare, ts=ts, floor=floor,
                 sloped=sloped)
    smooth(w, passes)
    if shape:  # forged form on top of the sampled body, by height, so overlapping plates share it
        for i, a in enumerate(w.angles):
            w.rad[i] = [r + shape(a, y) for r, y in zip(w.rad[i], w.ys[i])]
    if dome:  # (spring line, top, radius or None): above the spring line the plate curves over as one dome
        spring, peak, radius = dome
        for i in range(len(w.angles)):
            own = radius or max(r for r, y in zip(w.rad[i], w.ys[i]) if y <= spring + 0.06)
            for j, y in enumerate(w.ys[i]):
                if y <= spring:
                    w.rad[i][j] = max(w.rad[i][j], radius or 0.0)
                else:
                    k = min(1.0, (y - spring) / (peak - spring))
                    r = max(own * math.sqrt(max(0.0, 1 - k * k)), 0.012)
                    w.rad[i][j] = r if radius else max(r, w.rad[i][j] if j < w.nv else 0.0)
    if close is not None:
        for i in range(len(w.angles)):
            w.rad[i][-1] = close - gap
            if crown:
                w.ys[i][-1] = crown
    w.add(g, METAL)
    for edge in ("lo", "hi"):
        if edge in rim:
            trim(g, w, edge, width, dark=dark, mat=rim_mat)
    if "ends" in rim and not w.closed:
        for i in (0, len(w.angles) - 1):
            hbn.cord(g, [w.point(i, j, gap + th) for j in range(w.nv + 1)], 0.014, rim_mat, segs=3)
    return w


def ridge(a, half):
    """Tent profile round the front: a forged crease, not a soft bulge."""
    return max(0.0, 1 - abs(turn(a, FRONT)) / half)


def slab(g, pts, normal, th, mat=METAL):
    """A thick flat plate from its outline (a fan), used for the knee wings."""
    n = len(pts)
    normal = Vector(normal).normalized() * th / 2
    mid = sum(pts, Vector()) / n
    verts = [p + normal for p in pts] + [p - normal for p in pts] + [mid + normal * 2.4, mid - normal]
    faces = []
    for i in range(n):
        k = (i + 1) % n
        faces += [[i, k, 2 * n], [n + k, n + i, 2 * n + 1], [k, i, n + i, n + k]]
    g.add(verts, faces, mat)


def rivet(g, p, r=0.028):
    orc.ellipsoid(g, p, (r, r, r), BRASS, u=6, v=3)


# --------------------------------------------------------------------------- pieces (left side / centre)
def helm(env):
    """Open-faced helm: round skull, brow reinforcement, cheek plates, short neck guard, one low comb."""
    g = orc.Geo()

    def low(a):
        d = abs(turn(a, FRONT))
        keys = [(0.0, 0.255), (0.55, 0.245), (0.80, 0.05), (1.00, -0.27), (1.35, -0.31), (1.90, -0.17), (math.pi, -0.22)]
        for (da, ya), (db, yb) in zip(keys, keys[1:]):
            if d <= db:
                return ya + (yb - ya) * (d - da) / (db - da)
        return keys[-1][1]

    ts = [0, 0.18, 0.38, 0.56, 0.72, 0.85, 0.94, 0.985, 1.0]
    w = plate(g, env, low, 0.695, gap=0.018, th=0.032, segs=39, ts=ts, passes=2, close=0.006, crown=0.708,
              flare=lambda a, t: 0.022 * max(0.0, math.sin(a)) * (1 - min(t * 5, 1.0)), rim=("lo",), width=0.034,
              dark=0.014, dome=(0.28, 0.704, None))
    brow = [env.point(0.300, a, env.radius(0.300, a, 0.03, 0.2) + 0.056)
            for a in (FRONT + 1.25 * k / 6 for k in range(-6, 7))]
    hbn.cord(g, brow, [0.012] + [0.030] * 11 + [0.012], BRASS, segs=4, flat=0.6, flat_axis=(0, 1, 0))
    nasal = [(y, env.radius(y, FRONT, 0.02, 0.1) + z) for y, z in ((0.32, 0.066), (0.17, 0.040), (0.04, 0.030))]
    hbn.cord(g, [env.point(y, FRONT, r) for y, r in nasal], [0.034, 0.028, 0.020], METAL, segs=4, flat=0.5,
             flat_axis=(0, 0, 1))
    # the crest: a low fin over the midline with a brass edge, highest behind the crown
    front, back = w.col(FRONT), w.col(BACK)
    line = [w.point(front, j, w.gap + w.th) for j in range(3, w.nv)]
    line.append(Vector((0.0, w.ys[0][-1], 0.03)))
    line += [w.point(back, j, w.gap + w.th) for j in range(w.nv - 1, 1, -1)]
    n = len(line)

    def fin(i, x, h):
        t = line[min(i + 1, n - 1)] - line[max(i - 1, 0)]
        up = Vector((0.0, t.z, -t.y)).normalized()
        k = i / (n - 1)
        rise = 0.030 + 0.070 * math.sin(math.pi * min(1.0, k * 0.95 + 0.02)) ** 0.8
        return Vector((x, line[i].y, line[i].z)) + up * (h * rise if h > 0 else h)

    band(g, fin, n, False, [(-0.026, -0.02), (-0.018, 0.62), (-0.014, 1.0), (0.014, 1.0), (0.018, 0.62),
                            (0.026, -0.02)], [METAL, BRASS, BRASS, BRASS, METAL, METAL])
    return g


FAULD_HEM = -0.09  # height of the lower edge over the thighs, LowerTorso frame


def fauld(env):
    """Waist plates: three overlapping lames, arched over the thighs, flaring from the narrow waist."""
    g = orc.Geo()

    def low(a):
        return FAULD_HEM - 0.10 + 0.10 * gauss(turn(a, FRONT), 0.55) + 0.06 * math.cos(a) ** 4  # short over the thighs

    for k, (gap, rim) in enumerate(((0.034, ("lo",)), (0.022, ()), (0.008, ()))):  # each lies over the one above it
        y0 = (lambda a, k=k: low(a) + (0.27 - low(a)) * (k / 3))
        y1 = (lambda a, k=k: low(a) + (0.27 - low(a)) * min(1.0, (k + 1.25) / 3))
        w = plate(g, env, y0, y1, gap=gap, th=0.022, segs=30, ts=[0, 1], passes=1, rim=rim, width=0.034, dark=0.014,
                  flare=lambda a, t, k=k: (0.018 - 0.006 * k) * (1 - t),
                  shape=lambda a, y: 0.010 * ridge(a, 0.5))
        if k < 2:
            trim(g, w, "hi", 0.022, lift=0.012)
    for s in (-1, 1):
        a = FRONT + s * 1.2
        rivet(g, env.point(0.12, a, env.radius(0.12, a, 0.04, 0.2) + 0.065))
    return g


def gorget(g, env, neck):
    """Neck plate, part of the cuirass mesh: from the neckline of breast and back up round the neck."""
    n = 20

    def top(a):
        return 0.965 - 0.11 * gauss(turn(a, FRONT), 0.8)

    def base(a):
        return neck + 0.120 - 0.055 * gauss(turn(a, FRONT), 0.9)
    lows = []
    for i in range(n):
        a = TAU * i / n
        y = top(a) - 0.12
        while y > 0.46 and env.ray(y, a) < base(a) - 0.03:
            y -= 0.01
        lows.append(y)
    lows = [(lows[i - 1] + 2 * lows[i] + lows[(i + 1) % n]) / 4 for i in range(n)]

    def point(extra):
        def at(i, j):
            a = TAU * i / n
            lo = lows[i]
            hi = top(a)
            y, least = ((lo, base(a)), (lo + (hi - lo) * 0.55, neck + 0.045), (hi, neck + 0.040))[j]
            r = max(least, env.radius(y, a, 0.04, 0.3) + 0.015)  # outside the shirt collar
            return env.point(y, a, r + extra)
        return at

    hbn.grid_shell(g, n, 2, True, point(0.026), point(0.0), None, METAL)
    for j, other, wide in ((0, 1, 0.034), (2, 1, 0.034)):

        def at(i, d, e, j=j, other=other):
            p = point(0.026 + e)(i, j)
            return p + (point(0.026 + e)(i, other) - p).normalized() * d

        band(g, at, n, True, [(-0.005, -0.012), (-0.005, 0.012), (wide, 0.010), (wide, -0.012)], [BRASS] * 4)


FLAP_DEPTH = 0.28  # half the run of a shoulder flap from front to back
SHOULDER = (0.50, 0.44)  # middle of the shoulder strap, men and women
STRAP_GAP = 0.02  # most a leather shoulder strap's end may stand off the breast or back plate
OLD_STRAP_ZS = (-0.30, -0.20, -0.10, 0.0, 0.10, 0.20, 0.30)  # the former fixed ends: the strap gate's counter-case


def chest(env, under_env, fauld_env, neck, female, heavy):
    """Breast and back plate with gorget: medial ridge, narrow waist, plackart; a rounder, higher-waisted form for
    women, a barrel instead of a bell for the heavy bodies."""
    g = orc.Geo()
    half = 0.75 if female else 0.62

    def high(a):
        s = abs(math.sin(a))
        y = 0.42 + 0.38 * min(1.0, s * 1.35) ** 1.5
        return y - 0.09 * gauss(turn(a, FRONT), 0.42)

    def shape(a, y):
        front = max(0.0, -math.sin(a))
        u = min(1.0, max(0.0, (y + 0.72) / 1.30))
        crease = (0.048 if female else 0.070) * ridge(a, half) * math.sin(math.pi * u)
        swell = (0.055 if female else 0.070) * front * gauss(y - 0.15, 0.30)
        return crease + swell

    ts = [0, 0.11, 0.30, 0.52, 0.72, 0.89, 1.0]
    w = hbn.Wrap(env, -0.79, high, gap=0.024 if female else 0.016, th=0.030, segs=36, ts=ts, sloped=True)
    smooth(w, 2 if female else 3)
    for i, a in enumerate(w.angles):
        if heavy:  # carry the belly's fullness up into the chest, front and back only
            peak = max(w.rad[i])
            keep = 0.80 * math.sin(a) ** 2
            w.rad[i] = [max(r, peak * keep * min(1.0, max(0.0, (0.72 - y) / 0.35))) for r, y in zip(w.rad[i], w.ys[i])]
        w.rad[i] = [r + shape(a, y) for r, y in zip(w.rad[i], w.ys[i])]
        # drawn in towards the waist (women pinched at the sides too), never into what is worn under it
        side = math.cos(a) ** 2
        w.rad[i] = [max(r - (0.15 if female else 0.11) * min(1.0, max(0.0, (-0.10 - y) / 0.45))
                        - (0.09 * side * gauss(y + 0.36, 0.22) if female else 0.0),
                        min(r, under_env.radius(y, a, 0.08, 0.2) - w.gap + 0.006)) for r, y in zip(w.rad[i], w.ys[i])]
        # the rim closes over the fauld's top lame, or the gap between the two shows as a dark slit
        w.rad[i][0] = max(w.rad[i][0], fauld_env.radius(-0.775, a, 0.01, 0.2) + 0.012 - w.gap - w.th)
    w.add(g, METAL)
    trim(g, w, "lo", 0.040, lift=0.008)
    hbn.cord(g, [w.point(i, w.nv, w.gap + w.th) for i in range(len(w.angles))], 0.022, BRASS, segs=3, closed=True)
    front = w.col(FRONT)
    hbn.cord(g, [w.point(front, j, w.gap + w.th - 0.006) for j in range(w.nv + 1)],
             [0.012, 0.016, 0.018, 0.018, 0.016, 0.014, 0.008], METAL, segs=3)

    def plack(a):
        point_, reach = (0.32, 0.75) if female else (0.26, 0.9)
        return -0.50 + point_ * max(0.0, 1 - abs(turn(a, FRONT)) / reach) + (0.04 if female else 0.0)

    def chest_radius(i, y):
        ys, rad = w.ys[i], w.rad[i]
        for k in range(w.nv):
            if y <= ys[k + 1]:
                u = max(0.0, (y - ys[k]) / (ys[k + 1] - ys[k]))
                return rad[k] + (rad[k + 1] - rad[k]) * u
        return rad[-1]

    def under(a, y):  # the chest plate's own radius: sampled off the envelope again, it reached the fauld twice
        return max(chest_radius(i, y) for i in range(len(w.angles)) if abs(turn(w.angles[i], a)) < TAU / len(w.angles))

    low = hbn.Wrap(env, -0.72, plack, gap=w.gap + w.th + (0.008 if female else 0.0), th=0.016, segs=24, ts=[0, 0.5, 1],
                   arc=(FRONT - 1.55, FRONT + 1.55))
    for i, a in enumerate(low.angles):
        y0, y1, y2 = low.ys[i]
        r0, r1, r2 = (under(a, y) for y in (y0, y1, y2))
        # the middle row is pushed out where the chord to its neighbours would cut into the chest plate
        r1 = max(r1, 2 * under(a, (y0 + y1) / 2) - r0, 2 * under(a, (y1 + y2) / 2) - r2)
        low.rad[i] = [r0, r1, r2]
    low.add(g, METAL)
    trim(g, low, "hi", 0.034, lift=0.010, dark=0.014)
    hoop(g, hbn.Envelope([g]), -0.63, -0.53, lift=0.016, n=22)  # the belt, above the rim the profile gate measures
    z = face_of(g, 0.01)
    buckle(g, z, 0.0, -0.58, 0.085, 0.062)
    back = w.col(BACK)
    hbn.cord(g, [w.point(back, j, w.gap + w.th - 0.004) for j in range(1, w.nv + 1)], 0.016, METAL, segs=3)
    worn = [*env.trees, orc.BVHTree.FromPolygons(g.verts, g.faces)]

    def over(x, z_):  # what lies on the shoulder, from above
        hits = [t.ray_cast(Vector((x, 3.0, z_)), Vector((0, -1, 0)))[0] for t in worn]
        return max(h.y for h in hits if h is not None)

    for s in (-1, 1):  # leather over the shoulders joins breast and back plate
        x = SHOULDER[1 if female else 0]
        zs = [-0.30, -0.20, -0.10, 0.0, 0.10, 0.20, 0.30]
        ys = [max(over(s * (x + d), q) for d in (-0.07, 0.0, 0.07)) for q in zs]
        band(g, lambda k, t, e: Vector((s * (x + t), over(s * (x + t), zs[k]) * 0.5 + ys[k] * 0.5 + e, zs[k])), len(zs),
             False, [(-0.075, -0.02), (-0.075, 0.016), (0.075, 0.016), (0.075, -0.02)], [LEATHER] * 4)
    gorget(g, env, neck)
    start = len(g.faces)
    emblem(g, 0.045 if female else 0.02, 0.225 if female else 0.285 if heavy else 0.265)
    g.emblem = (start, len(g.faces))  # left out of the side-profile measurement
    return g


def end_gaps(verts, plate_faces, strap_faces):
    """(front, back) distance of one strap's end rings from the plate faces, the nearest of each ring's corners and
    edge middles."""
    tree = orc.BVHTree.FromPolygons(verts, plate_faces)
    used = sorted({i for f in strap_faces for i in f})
    out = []
    for z in (min(verts[i].z for i in used), max(verts[i].z for i in used)):
        ring = [verts[i] for i in used if abs(verts[i].z - z) < 1e-5]
        pts = ring + [(a + b) / 2 for a in ring for b in ring]
        out.append(min(tree.find_nearest(p)[3] for p in pts))
    return out


def leather_chest(env, female):
    """Banded leather cuirass of the poorer warrior: horizontal hoops, each lying over the one below, two breast rows up
    to the armholes and neck, a laced front with brass rivets, narrow straps over the shoulders and three overlapping
    bands on each shoulder outside the strap."""
    g = orc.Geo()

    def high(a):
        s = abs(math.sin(a))
        return 0.42 + 0.38 * min(1.0, s * 1.35) ** 1.5 - 0.09 * gauss(turn(a, FRONT), 0.42)

    w = hbn.Wrap(env, -0.74, high, gap=0.024 if female else 0.018, th=0.030, segs=36, rows=22, sloped=True)
    smooth(w, 2 if female else 3)
    n = len(w.angles)

    def surface(i, y, e):
        ys = w.ys[i]
        j = next((j for j in range(w.nv) if y <= ys[j + 1]), w.nv - 1)
        u = (y - ys[j]) / (ys[j + 1] - ys[j])
        return w.point(i, j, w.gap + e).lerp(w.point(i, j + 1, w.gap + e), u)

    def hoop_(lo, hi):
        band(g, lambda i, t, e: surface(i, lo(i) + (hi(i) - lo(i)) * t, e), n, True,
             [(0, -0.012), (0, 0.052), (0.09, 0.051), (0.55, 0.032), (1, 0.014), (1, -0.012)],
             [DARK, DARK, LEATHER, LEATHER, LEATHER, LEATHER])

    waist = 0.26  # above it the rows follow the armholes and the neck line
    for k in range(5):  # bottom up, so every row's lower edge lies over the top of the row under it
        lo, hi = -0.74 + 0.20 * k, -0.54 + 0.20 * k
        hoop_(lambda i, y=lo: y, lambda i, y=hi: y)
    for k in range(2):
        hoop_(lambda i, k=k: waist - 0.035 + (w.ys[i][-1] - waist + 0.035) * k / 2,
              lambda i, k=k: waist - 0.035 + (w.ys[i][-1] - waist + 0.035) * (k + 1) / 2 + (0.035 if not k else 0.0))
    rim = [w.point(i, w.nv, w.gap + 0.010) for i in range(n)]
    hbn.cord(g, rim, 0.022, DARK, segs=3, closed=True)
    plate_faces = len(g.faces)  # hoops and top rim: what a strap's end must reach
    front = w.col(FRONT)
    top = w.ys[front][-1]
    hbn.cord(g, [surface(front, -0.72 + (top + 0.70) * k / 12, 0.052) for k in range(13)], 0.014, DARK, segs=3)
    z = face_of(g, 0.01)
    g.rivets, g.old_rivets = [], {}  # (first face, end face, outward); former offset of the shoulder rivets
    for y in (-0.66, -0.46, -0.26, -0.06, 0.14):  # one pair per row, holding the lacing
        for x in (-0.085, 0.085):
            start = len(g.faces)
            rivet(g, Vector((x, y, z(x, y) - 0.004)), 0.026)
            g.rivets.append((start, len(g.faces), Vector((0.0, 0.0, -1.0))))
    worn = [*env.trees, orc.BVHTree.FromPolygons(g.verts, g.faces)]

    def over(x, z_):
        hits = [t.ray_cast(Vector((x, 3.0, z_)), Vector((0, -1, 0)))[0] for t in worn]
        return max((h.y for h in hits if h is not None), default=None)

    x = SHOULDER[1 if female else 0]

    def rim_z(at_x):  # where the top rim passes over the shoulder, on the breast and on the back
        zs = [a.z + (b.z - a.z) * (at_x - a.x) / (b.x - a.x)
              for a, b in zip(rim, rim[1:] + rim[:1]) if a.x != b.x and (a.x - at_x) * (b.x - at_x) <= 0]
        return min(zs), max(zs)

    def shoulder(to, s, zs):
        ys = [max(over(s * (x + d), q) for d in (-0.05, 0.0, 0.05)) for q in zs]
        band(to, lambda k, t, e: Vector((s * (x + t), ys[k] + e, zs[k])), len(zs), False,
             [(-0.055, -0.03), (-0.055, 0.008), (0.055, 0.008), (0.055, -0.03)], [LEATHER] * 4)
        return ys

    g.straps, g.old_gaps = [], []
    for s in (-1, 1):
        lo, hi = rim_z(s * x)
        zs = [lo + (hi - lo) * k / 6 for k in range(7)]
        old = orc.Geo()
        shoulder(old, s, OLD_STRAP_ZS)
        g.old_gaps += end_gaps(g.verts + old.verts, g.faces[:plate_faces],
                               [[len(g.verts) + i for i in f] for f in old.faces])
        start = len(g.faces)
        ys = shoulder(g, s, zs)
        g.straps.append((start, len(g.faces)))
        for q in (lo + 0.025, hi - 0.025):  # just in from the ends, on the strap's own top face
            k = next(k for k in range(6) if q <= zs[k + 1])
            y = ys[k] + (ys[k + 1] - ys[k]) * (q - zs[k]) / (zs[k + 1] - zs[k]) + 0.008
            g.old_rivets[len(g.rivets)] = Vector((0.0, over(s * x, q) + 0.012 - y, 0.0))
            start = len(g.faces)
            rivet(g, Vector((s * x, y, q)), 0.024)
            g.rivets.append((start, len(g.faces), Vector((0.0, 1.0, 0.0))))
    g.plate_faces = plate_faces

    # shoulder flaps: each band arches from front to back and lies over the inner edge of the next one out
    first, g.flap_outer = len(g.faces), []
    x0, wide, zs = x + 0.066, 0.16, [-FLAP_DEPTH + FLAP_DEPTH * k / 4 for k in range(9)]
    for s in (-1, 1):
        inner = [over(s * x0, q) + 0.042 for q in zs]
        for j in range(3):
            xa = x0 + j * (wide - 0.04)
            outer = [y - 0.022 for y in inner]
            start = len(g.faces)
            band(g, lambda k, t, e: Vector((s * (xa + wide * t), inner[k] + (outer[k] - inner[k]) * t + e, zs[k])),
                 len(zs), False, [(0, -0.028), (0, 0.008), (1, 0.008), (1, -0.028)], [DARK, LEATHER, DARK, DARK])
            # all but the underside and the two end caps: what is meant to be seen
            g.flap_outer += [start + f for f in range((len(zs) - 1) * 4) if f % 4 != 3]
            inner = [y - 0.026 for y in outer]
    g.flaps = (first, len(g.faces))
    return g


PTERU_FLAPS = 16  # short leather flaps round the hips; no split strips down the legs (they miss the burial limits)
PTERU_DROP = 0.18  # the belt's lower edge below the cuirass's lowest vertex
PTERU_RISE = 0.035  # its upper edge above that vertex
PTERU_LENGTH = 0.36  # a flap below the belt
PTERU_HIDDEN = 0.04  # run of a flap's upper end behind the belt
PTERU_LIFT = -0.004  # flaps and belt lie tight: the hanging forearms are just outside
PTERU_OVERLAP = 0.02  # least height the belt covers of the cuirass's lower edge
PTERU_RED_SHIFT = 0.10  # the overlap counter-case: the skirt slid down by this much


def pteru_flaps(env, hem):
    """Hanging leather flaps of the leather skirt, LowerTorso frame: each follows the hips outwards and never tucks
    back in, a brass stud near its lower end."""
    g = orc.Geo()
    lo, top = hem - PTERU_DROP - PTERU_LENGTH, hem - PTERU_DROP + PTERU_HIDDEN
    step = TAU / PTERU_FLAPS
    for k in range(PTERU_FLAPS):
        a, half = FRONT + step * (k + 0.5), step * 0.44
        cols = [a - half, a, a + half]
        ys = [lo + (top - lo) * j / 3 for j in range(4)]  # upwards
        rad = []
        for b in cols:
            r, column = 0.0, []
            for y in reversed(ys):
                r = max(r, env.radius(y, b, (top - lo) / 3, half / 2))
                column.append(r)
            rad.append(column[::-1])

        def at(i, j, e, rad=rad, cols=cols, ys=ys):
            return env.point(ys[j], cols[i], rad[i][j] + e)

        hbn.grid_shell(g, 2, 3, False, lambda i, j: at(i, j, PTERU_LIFT + 0.020), lambda i, j: at(i, j, PTERU_LIFT), None, LEATHER)
        rivet(g, at(1, 0, PTERU_LIFT + 0.018).lerp(at(1, 1, PTERU_LIFT + 0.018), 0.6), 0.022)
    return g


def pteru_skirt(flaps, env, hem):
    """The leather skirt as one mesh: the flaps and the waist belt they hang from, over the lower edge of the cuirass.
    env: body, clothes, cuirass and flaps."""
    g = flaps
    g.flap_faces = len(g.faces)
    lo, hi = hem - PTERU_DROP, hem + PTERU_RISE
    hoop(g, env, lo, hi, lift=PTERU_LIFT + 0.010, n=36)
    g.edges, g.old_edges = [], {}  # face ranges; per vertex, the way back to edges sampled over their own height
    for y in (lo, hi - 0.022):  # dark stitched edges, on the belt's own radius
        first, base, old = len(g.faces), len(g.verts), orc.Geo()
        hoop(g, env, y, y + 0.022, lift=PTERU_LIFT + 0.016, n=36, mat=DARK, sample=(lo, hi))
        hoop(old, env, y, y + 0.022, lift=PTERU_LIFT + 0.016, n=36, mat=DARK)
        g.edges.append((first, len(g.faces)))
        g.old_edges.update({base + i: v - g.verts[base + i] for i, v in enumerate(old.verts)})
    z = face_of(g, 0.01)
    mid = (lo + hi) / 2
    buckle(g, z, 0.0, mid, 0.085, 0.062)
    for k in range(10):
        a = TAU * (k + 0.5) / 10
        if abs(turn(a, FRONT)) > 0.4:
            rivet(g, env.point(mid, a, env.radius(mid, a, hi - lo, 0.17) + PTERU_LIFT + 0.014), 0.022)
    return g


def pauldron(env, slim=False):
    """Four overlapping lames set at a slant: a ridged cap and three that run down the upper arm, the lowest one
    long and pointed on the outside. Open towards the body. slim: the female limb family, closer to the arm."""
    g = orc.Geo()
    arc = (OUT - 1.80, OUT + 1.80)

    def edge(base, dip, tilt=0.07):
        return lambda a: base - dip * max(0.0, 1 - abs(turn(a, OUT)) / 1.5) - tilt * math.sin(a)

    wide = max(env.radius(y, a, 0.05, 0.3) for y in (0.25, 0.40) for a in (OUT - 1.3, OUT, OUT + 1.3)) + (0.058 if slim else 0.080)
    k = 0.8 if slim else 1.0  # how far the plates stand off the arm
    w = plate(g, env, edge(0.27, 0.10), 0.714, gap=0.058 * k, th=0.026, segs=24, ts=[0, 0.26, 0.52, 0.74, 0.92, 1.0],
              arc=arc, passes=2, rim=("lo",), width=0.044, dark=0.014, dome=(0.27, 0.715, wide))
    mid = w.col(OUT)
    hbn.cord(g, [w.point(mid, j, w.gap + w.th) for j in range(w.nv + 1)], [0.024, 0.026, 0.024, 0.020, 0.016, 0.010],
             METAL, segs=3)
    for base, top, dip, gap, out_ in ((0.10, 0.34, 0.11, 0.042, 0.030), (-0.09, 0.18, 0.11, 0.028, 0.028),
                                      (-0.34, -0.01, 0.15, 0.014, 0.024)):
        plate(g, env, edge(base, dip), edge(top, dip * 0.6), gap=gap * k, th=0.022, segs=16, ts=[0, 1], arc=arc,
              rim=("lo",), width=0.026, flare=lambda a, t, out_=out_: out_ * k * (1 - t))
    return g


def bracer(env):
    """Closed forearm plate, longer on the outside towards the elbow, with a ridge along the outer side."""
    g = orc.Geo()
    w = plate(g, env, -0.43, lambda a: 0.05 + 0.13 * gauss(turn(a, OUT), 0.8), gap=0.012, th=0.026, segs=24,
              ts=[0, 0.5, 1], rim=("lo", "hi"), width=0.032,
              flare=lambda a, t: 0.014 * gauss(turn(a, OUT), 0.3) + 0.012 * t * t)
    strap(g, w, -0.17, -0.09)
    i = w.col(OUT + 0.4)
    rivet(g, w.point(i, 1, w.gap + w.th + 0.012), 0.034)
    return g


# Tasset: its top above the fauld's hem and its stand-off from what lies under it. Size per limb family: length in the
# middle and half arc; a larger one, or a cuisse reaching up under it, is swallowed by the fauld on a raised thigh (pair
# gate cuisse/fauld, bent), so a narrow band of trousers stays between the two.
TASSET = {"over": -0.08, "off": 0.030}
TASSET_SIZE = {"male": (0.30, 0.64), "female": (0.33, 0.67), "heavy-man": (0.27, 0.62), "heavy-woman": (0.32, 0.66)}
TASSET_MID = FRONT - 0.12


def tasset(g, env, hem, size):
    """A pointed plate hung over the front of the thigh, outside the cuisse, over the gap below the fauld."""
    over = hbn.Envelope([g], env.cx, env.cz)
    middle, high, half = TASSET_MID, hem + TASSET["over"], size[1]

    def low(a):
        return high - size[0] * (1 - 0.28 * (abs(turn(a, middle)) / half) ** 1.6)

    w = hbn.Wrap(env, low, lambda a: high - 0.05 * (abs(turn(a, middle)) / half) ** 2, gap=0.0, th=0.024, segs=14,
                 ts=[0, 0.5, 1], arc=(middle - half, middle + half))
    for i, a in enumerate(w.angles):  # straight from the thickest place under it, with a crease down the middle
        far = max(max(over.ray(y, a) for y in w.ys[i]), max(w.rad[i])) + TASSET["off"]
        w.rad[i] = [far + 0.022 * max(0.0, 1 - abs(turn(a, middle)) / 0.5) - 0.012 * t for t in w.ts]
    w.add(g, METAL)
    trim(g, w, "lo", 0.034, dark=0.014)
    for i in (0, len(w.angles) - 1):
        hbn.cord(g, [w.point(i, j, w.th) for j in range(w.nv + 1)], 0.014, BRASS, segs=3)


def cuisse(env, knee_env, hem, size, dip, back, inner, rear):
    """Thigh plate with a hanging tasset, knee lames and a pointed knee cop with side wings. See CUISSE."""
    g = orc.Geo()

    def top(a):  # low in front, or a raised thigh drives it into the waist plates
        return (0.25 + 0.08 * gauss(turn(a, OUT), 1.1) - dip * gauss(turn(a, FRONT + 0.25), 1.0)
                - rear * gauss(turn(a, BACK), 0.9))

    main = (OUT - back, FRONT + inner)
    plate(g, env, lambda a: -0.27 - 0.03 * gauss(turn(a, FRONT), 0.4), top, gap=0.012, th=0.026, segs=20,
          ts=[0, 0.5, 1], arc=main, rim=("hi", "ends"), width=0.020, flare=lambda a, t: 0.022 * ridge(a, 0.7))
    hoop(g, hbn.Envelope([*env.geos, g], env.cx, env.cz), -0.12, -0.04, lift=0.010, n=7,  # closes the plate at the back
         arc=(FRONT + inner - 0.06, OUT - back + TAU + 0.06))
    tasset(g, env, hem, size)
    knee = (FRONT - 1.30, FRONT + 1.10)
    plate(g, knee_env, -0.34, -0.22, gap=0.024, th=0.020, segs=18, ts=[0, 1], arc=knee)
    plate(g, knee_env, lambda a: -0.53 - 0.05 * ridge(a, 0.8), lambda a: -0.33 + 0.05 * ridge(a, 0.8), gap=0.040,
          th=0.024, segs=18, ts=[0, 0.3, 0.7, 1], arc=knee, rim=("lo", "hi"), width=0.026,
          flare=lambda a, t: 0.115 * math.sin(math.pi * t) ** 0.8 * ridge(a, 1.25))
    for side, big in ((OUT, 1.2), (0.0, 0.5)):  # fan wings beside the joint, the outer one large
        r = knee_env.radius(-0.43, side, 0.05, 0.2) + 0.070
        x = math.cos(side)
        n = 12 if big > 1 else 8
        outline = []
        for i in range(n):  # a round shell, lobed towards the back
            a = TAU * i / n
            q = 0.150 * (1 + 0.10 * math.cos(2 * a))
            outline.append((0.055 + q * math.cos(a) * 0.95, q * math.sin(a)))
        pts = [Vector((knee_env.cx + x * (r + 0.02 * big - 0.3 * max(0.0, -dz)), -0.43 + dy * big,
                       knee_env.cz + dz * big)) for dz, dy in outline]
        slab(g, pts, (x, 0, 0), 0.030)
        if big > 1:
            hbn.cord(g, pts, 0.018, BRASS, segs=3, closed=True)
            rivet(g, sum(pts, Vector()) / n + Vector((x * 0.036, 0, 0)), 0.034)
    return g


def greave(env):
    """Closed shin plate: sharp shin ridge, calf swelling behind, narrowing to the ankle."""
    g = orc.Geo()

    def calf(a, t):
        return 0.014 * math.sin(math.pi * min(1.0, max(0.0, (t - 0.3) / 0.7))) * (1 - 0.6 * ridge(a, 1.4))

    w = plate(g, env, -0.55, lambda a: 0.16 + 0.19 * max(0.0, -math.sin(a)) ** 2, gap=0.010, th=0.024, segs=26,
              ts=[0, 0.20, 0.45, 0.72, 1.0], rim=("lo", "hi"), width=0.034, passes=1,
              shape=lambda a, y: 0.045 * max(0.0, (-0.36 - y) / 0.19),  # a straight taper, not a jug with a pinched neck
              flare=lambda a, t: calf(a, t) + (0.006 + 0.040 * min(1.0, t * 1.6)) * ridge(a, 0.65))
    front = w.col(FRONT)
    hbn.cord(g, [w.point(front, j, w.gap + w.th - 0.004) for j in range(w.nv + 1)],
             [0.008, 0.014, 0.017, 0.016, 0.010], METAL, segs=3)
    behind = [i for i, a in enumerate(w.angles) if math.sin(a) > -0.35]  # strap over the calf
    behind.sort(key=lambda i: turn(w.angles[i], BACK))
    strap(g, w, -0.08, 0.0, cols=behind)
    return g


def sabaton(env):
    """Armoured shoe: overlapping lames down the instep to a pointed toe, flat sole."""
    g = orc.Geo()
    lo, hi = env.lo, env.hi
    sole = lo.y - 0.012
    cx = (lo.x + hi.x) / 2
    around = [0.0, 0.35, 0.70, 1.10, math.pi / 2, math.pi - 1.10, math.pi - 0.70, math.pi - 0.35, math.pi]

    def extent(z):
        """Half width and height of the foot at one station along it."""
        r = []
        for q in around:
            d = Vector((math.cos(q), math.sin(q), 0.0))
            best = 0.06
            for dz in (-0.07, -0.035, 0.0, 0.035, 0.07):
                centre = Vector((cx, lo.y + 0.025, min(max(z + dz, lo.z + 0.03), hi.z - 0.02)))
                hit = env.tree.ray_cast(centre + d * 3.0, -d, 3.0)[0]
                if hit is not None:
                    best = max(best, (hit - centre).dot(d))
            r.append(best)
        return r

    def ring(z, extra, narrow=1.0, flat=1.0):
        r = extent(z)
        wide = max(r[0], r[1] * math.cos(around[1]))
        pts = [Vector((cx + math.cos(q) * (max(v, wide * 0.5) + extra) * narrow,
                       sole + (lo.y + 0.025 - sole) + math.sin(q) * (v + extra) * flat, z))
               for q, v in zip(around, r)]
        return pts + [Vector((pts[-1].x, sole, z)), Vector((pts[0].x, sole, z))]

    back, front, length = hi.z + 0.035, lo.z + 0.02, hi.z - lo.z
    rows, rims = [ring(back, -0.005, 0.85, 0.9), ring(back - 0.06, 0.052)], []
    for k in range(4):  # lames: each rear edge stands proud of the one behind it
        z0 = back - 0.06 - (back - 0.06 - front) * (k + 1) / 4
        z1 = back - 0.06 - (back - 0.06 - front) * k / 4
        if k:
            rims.append(len(rows))
            rows += [ring(z1 - 0.004, 0.058), ring(z1 - 0.036, 0.055)]
        rows.append(ring(z0, 0.038))
    rows.append(ring(front - 0.06, 0.036, 0.82, 0.85))
    n = len(rows[0])
    verts = [p for row in rows for p in row]
    faces, mats = [], []
    for j in range(len(rows) - 1):
        for i in range(n):
            k = (i + 1) % n
            mats.append(BRASS if j in rims else DARK if j + 1 in rims else METAL)
            faces.append([j * n + i, (j + 1) * n + i, (j + 1) * n + k, j * n + k])
    tip = Vector((cx, sole + 0.035, front - 0.13 - length * 0.04))
    for j, p, rev in ((0, Vector((cx, lo.y + 0.05, back + 0.005)), False), (len(rows) - 1, tip, True)):
        v = len(verts)
        verts.append(p)
        for i in range(n):
            a, b = j * n + i, j * n + (i + 1) % n
            faces.append([b, a, v] if rev else [a, b, v])
            mats.append(METAL)
    g.add(verts, faces, mats)
    return g


def gauntlet(env):
    """Armoured glove with plated fingers, a knuckle ridge and a flared cuff over the bracer."""
    g = orc.Geo()
    e = 0.022  # hb.build_hand's own outline, a little larger and with fewer sides
    hb.tube(g, [(y, x + e, zf + e, zb + e, *cx) for y, x, zf, zb, *cx in (
        (0.168, 0.078, 0.092, 0.092), (0.132, 0.101, 0.118, 0.118), (0.09, 0.106, 0.142, 0.138, -0.008), (0.01, 0.105, 0.185, 0.165, -0.025),
        (-0.09, 0.095, 0.205, 0.180, -0.040), (-0.15, 0.070, 0.190, 0.170, -0.045))],
        METAL, segs=12, sub=0, e=2.6, bottom=0.20, top=-0.195)  # keys run downwards: poles swapped
    for z, r, drop in ((-0.138, 0.054, 0.000), (-0.040, 0.057, -0.012), (0.058, 0.055, 0.000), (0.148, 0.047, 0.022)):
        hb.sweep(g, [(-0.075, -0.09, z), (-0.090, -0.21 + drop, z), (-0.025, -0.295 + drop, z),
                     (0.065, -0.270 + drop, z), (0.082, -0.185 + drop, z)],
                 [r + e * 0.9, r + e * 1.0, r * 0.95 + e * 1.0, r * 0.88 + e * 1.0, r * 0.70 + e * 1.0], METAL, segs=4)
    hb.sweep(g, [(0.000, 0.030, -0.115), (0.055, -0.050, -0.192), (0.085, -0.135, -0.200), (0.080, -0.215, -0.160)],
             [0.070 + e, 0.064 + e, 0.055 + e, 0.040 + e], LEATHER, segs=6)
    hbn.cord(g, [(-0.112, -0.105, -0.185), (-0.135, -0.115, -0.06), (-0.138, -0.115, 0.05), (-0.112, -0.10, 0.19)],
             [0.026, 0.036, 0.036, 0.024], BRASS, segs=4)
    plate(g, env, 0.07, 0.25, gap=0.004, th=0.020, segs=21, ts=[0, 1], rim=("hi",), width=0.030,
          flare=lambda a, t: 0.008 * t ** 1.5)
    return g


# --------------------------------------------------------------------------- build
class Foot:
    """The foot as the sabaton samples it: its box and one surface tree."""

    def __init__(self, geo):
        self.lo, self.hi = hb.bbox(geo.verts)
        self.tree = orc.BVHTree.FromPolygons(geo.verts, geo.faces)


def make_items(items, ctx):
    """All armour meshes, sampled round the meshes really worn under them. ctx: see human_people.armour_ctx."""
    out = {}

    def add(name, g, host):
        size, centre = hb.recentre(g)
        out[name] = {"geo": g, "size": size, "centre": centre, "host": host}

    def pair(kind, family, g):
        for side, geo in zip(SIDES, (g, mirrored(g))):
            add(mesh_name(kind, side, family), geo, side + HOSTS[kind])

    def own(name, by=(0, 0, 0)):
        return hbn.shifted(out[name], by)

    def both(left, right):
        """Left geometry and the right one mirrored onto it, so one plate fits both sides."""
        return [left, mirrored(right)]

    for family in ("male", "female", "heavy-man", "heavy-woman"):
        fit, part = ctx["fits"][family], ctx["names"](family)
        arm = hbn.Envelope([*both(shifted(items, part["LeftUpperArm"]), shifted(items, part["RightUpperArm"])),
                            *both(shifted(items, fit["Sleeve_Upper_Left"]), shifted(items, fit["Sleeve_Upper_Right"]))],
                           cx=0.04)
        pair("Pauldron", family, pauldron(arm, family == "female"))
        fore = hbn.Envelope([shifted(items, part["LeftLowerArm"]), shifted(items, fit["Sleeve_Lower_Left"])])
        pair("Bracer", family, bracer(fore))
    # hands and feet are one mesh each for everybody; the cuff lies over the reference bracer
    fit = ctx["fits"]["male"]
    wrist = offset("LeftLowerArm", "LeftHand", "LeftWrist")
    pair("Gauntlet", "male", gauntlet(hbn.Envelope([
        shifted(items, "Human_LeftHand"), shifted(items, "Human_LeftLowerArm", wrist),
        shifted(items, fit["Sleeve_Lower_Left"], wrist), own(mesh_name("Bracer", "Left", "male"), wrist)])))
    pair("Sabaton", "male", sabaton(Foot(shifted(items, "Human_LeftFoot"))))
    for family in ("male", "female", "heavy-man", "heavy-woman"):
        fit, part = ctx["fits"][family], ctx["names"](family)
        shin = hbn.Envelope([*both(shifted(items, part["LeftLowerLeg"]), shifted(items, part["RightLowerLeg"])),
                             *both(shifted(items, fit["Trousers_Shin_Left"]),
                                   shifted(items, fit["Trousers_Shin_Right"]))])
        pair("Greave", family, greave(shin))
        thigh_geos = [*both(shifted(items, part["LeftUpperLeg"]), shifted(items, part["RightUpperLeg"])),
                      *both(shifted(items, fit["Trousers_Upper_Left"]), shifted(items, fit["Trousers_Upper_Right"]))]
        knee = offset("LeftLowerLeg", "LeftUpperLeg", "LeftKnee")
        knee_env = hbn.Envelope([*thigh_geos, own(mesh_name("Greave", "Left", family), knee),
                                 shifted(items, part["LeftLowerLeg"], knee),
                                 shifted(items, fit["Trousers_Shin_Left"], knee)])
        thigh = hbn.Envelope(thigh_geos)
        thigh.geos = thigh_geos
        hem = FAULD_HEM + offset("LowerTorso", "LeftUpperLeg", "LeftHip").y  # the fauld's front edge, thigh frame
        pair("Cuisse", family, cuisse(thigh, knee_env, hem, TASSET_SIZE[family],
                                      *CUISSE[family]))
    for family in TORSO_FAMILIES:
        fit, part = ctx["fits"][family], ctx["names"](family)
        lift = offset("LowerTorso", "UpperTorso", "Waist")
        belly = [shifted(items, "Human_Belly_Shell")] if family == "fat" else []  # UpperTorso frame
        pelvis = [shifted(items, part["LowerTorso"]), shifted(items, fit["Trousers_Hips"]),
                  shifted(items, fit["Shirt_Torn"], -lift), *[shifted(items, "Human_Belly_Shell", -lift)
                                                              for _ in belly]]
        for side in SIDES:
            hip = offset(side + "UpperLeg", "LowerTorso", side + "Hip")
            pelvis += [shifted(items, part[side + "UpperLeg"], hip), shifted(items, fit[f"Trousers_Upper_{side}"], hip),
                       ]
        add(mesh_name("Fauld", family=family), fauld(hbn.Envelope(pelvis)), "LowerTorso")
        tucked = own(mesh_name("Fauld", family=family), lift)
        torso = [shifted(items, part["UpperTorso"]), shifted(items, part["LowerTorso"], lift),
                 shifted(items, fit["Shirt_Torn"]), shifted(items, fit["Trousers_Hips"], lift),
                 tucked, *belly]
        female = family.endswith(("female", "woman"))
        head = items[ctx["head_item"]({"female": "woman", "male": "man", "fat": "man"}.get(family, family))]
        start, stop = head["geo"].islands[1]  # the neck
        neck = max(math.hypot(v.x, v.z - 0.02) for f in head["geo"].faces[start:stop] for v in
                   (head["geo"].verts[i] + head["centre"] for i in f))
        add(mesh_name("Chest", family=family),
            chest(hbn.Envelope(torso), hbn.Envelope([g for g in torso if g is not tucked]),
                  hbn.Envelope([tucked]), neck, female, family.startswith("heavy") or family == "fat"), "UpperTorso")
    for family in LEATHER_FAMILIES:  # body, shirt and trousers only: no steel fauld is worn under leather
        fit, part = ctx["fits"][family], ctx["names"](family)
        lift = offset("LowerTorso", "UpperTorso", "Waist")
        torso = [shifted(items, part["UpperTorso"]), shifted(items, part["LowerTorso"], lift),
                 shifted(items, fit["Shirt_Torn"]), shifted(items, fit["Trousers_Hips"], lift)]
        add(mesh_name("LeatherChest", family=family), leather_chest(hbn.Envelope(torso), family == "female"),
            "UpperTorso")
        cuirass = hbn.shifted(out[mesh_name("LeatherChest", family=family)], -lift)  # LowerTorso frame
        hips = [shifted(items, part["LowerTorso"]), shifted(items, fit["Trousers_Hips"]),
                shifted(items, fit["Shirt_Torn"], -lift)]
        for side in SIDES:
            hip = offset(side + "UpperLeg", "LowerTorso", side + "Hip")
            hips += [shifted(items, part[side + "UpperLeg"], hip), shifted(items, fit[f"Trousers_Upper_{side}"], hip)]
        hem = min(v.y for v in cuirass.verts)
        flaps = pteru_flaps(hbn.Envelope(hips), hem)
        add(mesh_name("PteruBelt", family=family),
            pteru_skirt(flaps, hbn.Envelope([*hips, cuirass, flaps]), hem), "LowerTorso")
    for kind in HEAD_KINDS:
        heads = [hb.head_name(k) for k in hb.HEADS] if kind == "man" else [ctx["head_item"](kind)]
        worn = [shifted(items, n) for n in heads]
        if not kind.endswith("woman"):  # the cheek plates lie over the beard's sideburns
            suffix = "_heavy" if kind.startswith("heavy") else ""
            worn += [shifted(items, f"People_Beard_{s}{suffix}") for s in ("boxed", "full", "long", "very-long")]
        add(mesh_name("Helm", family=kind), helm(hbn.Envelope(worn, cz=0.03)), "Head")
    return out


# --------------------------------------------------------------------------- gates (all on the assembled bodies)
POKE_LIMIT = 12  # rays per plate and body: body or clothes first, the plate at most 0.12 studs behind
# Burial limits, material rule, declared pairs, beard rule, families and looks are per armour style: the manifest's
# armourStyles (docs/CHARACTER-VARIANTS.md, "Armour styles").
POSES = ("standing", "bent", "raised", "stride")
SHRINK_POKE = 0.65
# Armour against armour: each plate of a pair against the other, same side. (name, piece, partner, per side of each)
PAIRS = (("cuisse/fauld", "Cuisse", "Fauld"), ("gauntlet/bracer", "Gauntlet", "Bracer"),
         ("pauldron/cuirass", "Pauldron", "Chest"), ("knee/greave", "Cuisse", "Greave"),
         ("helm/gorget", "Helm", "Chest"), ("waist/cuirass", "PteruBelt", "Chest"))
PIECE_FIRST = ("cuisse/fauld", "pauldron/cuirass", "knee/greave", "helm/gorget", "waist/cuirass")  # first-named plate is the smaller one
PAIR_LIMIT = {"standing": 0.12, "bent": 0.18, "raised": 0.18, "stride": 0.18}
# closed from above, so rays from above count too; the others are open tubes a ray may legitimately look into
DOMED = ("Helm", "Pauldron", "Sabaton")


def _axis_z(part):
    return 0.03 if part == "Head" else 0.0


def _local(items, name, matrix, verts, k=1.0, cz=0.0):
    g = orc.Geo()
    src = items[name]["geo"]
    g.verts = [matrix @ v for v in verts]
    if k != 1.0:
        g.verts = [Vector((v.x * k, v.y, cz + (v.z - cz) * k)) for v in g.verts]
    g.faces, g.mats, g.islands = src.faces, src.mats, src.islands
    return g


def _tree(geos):
    verts, faces = [], []
    for g in geos:
        base = len(verts)
        verts += g.verts
        faces += [[base + i for i in f] for f in g.faces]
    return orc.BVHTree.FromPolygons(verts, faces)


def poke_count(under, plate_geo, cz, domed):
    """Rays towards the part axis, level and from above, on which the under layer lies just outside the plate."""
    below, over = _tree(under), _tree([plate_geo])
    lo, hi = (f(v.y for v in plate_geo.verts) for f in (min, max))
    n = 0
    for elevation in (0.0, 40.0, 75.0) if domed else (0.0,):
        e = math.radians(elevation)
        for k in range(int((hi - lo) / 0.035) + 1):
            target = Vector((0.0, lo + 0.035 * k, cz))
            for i in range(60):
                a = TAU * (i + 0.5) / 60
                d = Vector((math.cos(a) * math.cos(e), math.sin(e), math.sin(a) * math.cos(e)))
                o = target + d * 3.0
                c = over.ray_cast(o, -d, 6.0)[3]
                if c is None:
                    continue
                h = below.ray_cast(o, -d, 6.0)[3]
                n += h is not None and h < c - 0.002 and c - h < 0.12
    return n


def outer_faces(g, cz, index=False):
    """(centroid, area) - or with index (face number, area) - of the faces looking away from the part axis: what is
    seen of a plate. The outward
    direction comes from the plate's own solid, not from the winding."""
    own, out = orc.Solid(g), []
    for k, f in enumerate(g.faces):
        pts = [g.verts[i] for i in f]
        c = sum(pts, Vector()) / len(pts)
        normal = Vector()
        for i, p in enumerate(pts):
            normal += p.cross(pts[(i + 1) % len(pts)])
        if normal.length <= 1e-8:
            continue
        area = normal.length / 2
        normal.normalize()
        if own.inside(c + normal * 0.003):
            normal.negate()
        if normal.dot(c - Vector((0.0, c.y, cz))) > 0:
            out.append((k if index else c, area))
    return out


def material_errors(name, mats, share, rule):
    """The material rule of one style: only its allowed materials, and its primary one over at least its share of the
    outward area (the ignored ones left out)."""
    errors = [f"{name}: material {m} not allowed" for m in sorted(set(mats) - set(rule["allowed"]))]
    if share < rule["share"]:
        errors.append(f"{name}: {rule['primary']} on {share:.0%} of the outer area (least {rule['share']:.0%})")
    return errors


def primary_share(g, cz, rule):
    faces = [(g.mats[k], a) for k, a in outer_faces(g, cz, index=True) if g.mats[k] not in rule["ignore"]]
    return sum(a for m, a in faces if m == rule["primary"]) / max(sum(a for _m, a in faces), 1e-9)


def burial_limit(buried_rule, kind, label):
    """(limit, None), or (None, error) for a piece kind the style gives no burial limit: never skipped silently."""
    if kind not in buried_rule or kind not in BUDGET:
        return None, f"unknown piece kind {kind}"
    return buried_rule[kind][label != "standing"], None


def pairs_for(chest):
    """PAIRS with the style's chest kind in place of the steel "Chest"."""
    return tuple((name, *(chest if k == "Chest" else k for k in (a, b))) for name, a, b in PAIRS)


def chest_kind(items, mine, style):
    """(chest kind, None) - None, None for a style without UpperTorso meshes - or (None, error) when the manifest's
    "chest" does not name exactly the kind of the style's UpperTorso meshes."""
    worn = sorted({kind_of(n) for n in mine if items[n]["host"] == "UpperTorso"})
    declared = style.get("chest")
    if declared is None:
        return None, f"no chest kind declared for UpperTorso meshes of kind {', '.join(worn)}" if worn else None
    if worn != [declared]:
        return None, f"declared chest kind {declared}, but the UpperTorso meshes are of kind {', '.join(worn) or 'none'}"
    return declared, None


def pair_errors(declared, kinds, chest="Chest"):
    """A style's declared pairs against PAIRS and the kinds it has."""
    table = {name: {a, b} for name, a, b in pairs_for(chest)}
    return ([f"pair {n} is not defined" for n in declared if n not in table]
            + [f"pair {n}: the style lacks a kind of it" for n in declared if n in table and not table[n] <= kinds]
            + [f"pair {n} undeclared" for n, k in table.items() if k <= kinds and n not in declared])


def set_triangles(tris, armour):
    """Body pieces and the most expensive helmet, if the style has any."""
    helms = [n for n in armour if kind_of(n) == "Helm"]
    # a piece QA rejected (unknown kind) has no count: its own error must be reported, not a KeyError here
    return sum(tris.get(n, 0) for n in armour if n not in helms) + max((tris.get(n, 0) for n in helms), default=0)


def buried(faces, matrix, movers, shift=Vector()):
    """Share of the area of `faces` (part frame, placed by `matrix`) hidden by any mover (lo, hi, test) in world space.
    `shift` moves the movers (the counter-checks): a point is tested against them where they would then be."""
    total = sum(a for _c, a in faces)
    hidden = 0.0
    for c, a in faces:
        p = matrix @ c - shift
        for lo, hi, test in movers:
            if all(lo[i] <= p[i] <= hi[i] for i in range(3)) and test(p):
                hidden += a
                break
    return hidden / total if total else 0.0


def covers(geo, inverse, cz):
    """Test for one armour plate as a partner: a point counts as buried when it lies in the metal or behind it, seen
    from the plate's part axis. A plate is a thin shell, so the metal alone would hide almost nothing."""
    solid, tree = orc.Solid(geo), orc.BVHTree.FromPolygons(geo.verts, geo.faces)

    def test(p):
        q = inverse @ p
        out = Vector((q.x, 0.0, q.z - cz))
        if out.length > 1e-6 and tree.ray_cast(q, out.normalized(), 6.0)[0] is not None:
            return True
        return solid.inside(q)

    return test


def moved_in(faces, matrix, movers, samples=32):
    """Counter-check: the worst share when the movers are only translated, together, so that the box centre of one of
    them lands on a point of the plate."""
    step = max(1, len(faces) // samples)
    return max(buried(faces, matrix, movers, matrix @ c - (lo + hi) / 2)
               for c, _a in faces[::step] for lo, hi, _t in movers)


def _plates(items, placed, cf, kind):
    """side ("", "Left", "Right"; a helmet, of which all are placed at once, by its name) -> (name, part, world box, faces, cover test) of the worn plates of one kind."""
    out = {}
    for name, m, verts, _s in placed:
        if not name.startswith(PREFIX) or kind_of(name) != kind:
            continue
        part = items[name]["host"]
        cz, inv = _axis_z(part), cf[part].inverted()
        local = _local(items, name, inv @ m, verts)
        lo, hi = hb.bbox([m @ v for v in verts])
        side = next((s for s in SIDES if part.startswith(s)), name if kind == "Helm" else "")
        out[side] = (name, part, (lo, hi, covers(local, inv, cz)), outer_faces(local, cz))
    return out


def pair_sides(a, b, first, second, helms):
    """([(side, plate, partner)], [what is missing]) of one pair. Helmets go by mesh name instead of a side; cuirass,
    fauld and helmet have no sides, so every plate of the other kind meets the one there is."""
    def key(kind, side):
        return side if kind == "Helm" or HOSTS[kind] not in ("UpperTorso", "LowerTorso") else ""

    out, missing = [], []
    for side in helms if a == "Helm" else SIDES:
        one, two = first.get(key(a, side)), second.get(key(b, side))
        missing += [f"{kind} {side}" for kind, plate_ in ((a, one), (b, two)) if plate_ is None]
        if one and two:
            out.append((side, one, two))
    return out, missing if helms or a != "Helm" else ["Helm"]


def qa_pairs(items, body, label, placed, cf, helms, declared, chest, errors, report):
    """Plate inside plate, both ways; standing, each direction has a counter-check that moves the partner in."""
    limit = PAIR_LIMIT[label]
    for pair, a, b in pairs_for(chest):
        if pair not in declared:
            continue
        first, second = _plates(items, placed, cf, a), _plates(items, placed, cf, b)
        sides, missing = pair_sides(a, b, first, second, helms)
        errors += [f"{body}/{pair}: {m} missing ({label})" for m in missing]
        if label == "standing" and body == "reference":  # counter-check: any one plate taken away must be noticed
            dropped = [pair_sides(a, b, {k: v for k, v in first.items() if (0, k) != gone},
                                  {k: v for k, v in second.items() if (1, k) != gone}, helms)[1]
                       for gone in [*((0, k) for k in first), *((1, k) for k in second)]]
            report["nonVacuity"][f"{pair}: plates whose absence is noticed"] = sum(map(bool, dropped))
            if not dropped or not all(dropped):
                errors.append(f"{pair}: missing-side check vacuous")
        for side, one, two in sides:
            for plate_, partner in ((one, two), (two, one)):
                key = f"{pair} {side}: {kind_of(plate_[0])} in {kind_of(partner[0])}"
                share = buried(plate_[3], cf[plate_[1]], [partner[2]])
                report["pairs"].setdefault(body, {}).setdefault(key, {})[label] = round(share, 3)
                if share > limit:
                    errors.append(f"{body}/{key}: {share:.0%} buried ({label}, limit {limit:.0%})")
                if label == "standing" and body in ("reference", "female", "heavy-man"):
                    inside = moved_in(plate_[3], cf[plate_[1]], [partner[2]])
                    report["nonVacuity"][f"{body}/{key}"] = round(inside, 3)
                    # the larger plate of a pair cannot be hidden by its smaller partner alone, so the pair's
                    # counter-check is that of the direction which can (checked below)
                    if inside <= max(PAIR_LIMIT.values()) and plate_ is (one if pair in PIECE_FIRST else two):
                        errors.append(f"{body}/{key}: pair check vacuous ({inside:.0%})")
                    # fauld in cuisse reaches the standing limit only
                    if pair == "cuisse/fauld" and plate_ is two and inside <= PAIR_LIMIT["standing"]:
                        errors.append(f"{body}/{key}: standing pair check vacuous ({inside:.0%})")


def qa_beards(items, ctx, body, chest, errors, report):
    """Every beard style of the body's head against the cuirass and gorget (one mesh, of the style's chest kind), standing. Styles the manifest
    rejects with the cuirass are only measured and reported."""
    rule = ctx["style"]["beards"]
    for name, suffix in ctx["beards"](body):
        swaps, under, armour = ctx["loadout"](body)
        placed, cf = hb.assemble(items, ctx["table"](body), swaps=swaps, addons=[*under, *armour, name])
        _n, m, verts, _s = placed[-1]
        local = _local(items, name, cf["Head"].inverted() @ m, verts)
        faces = []
        for f in local.faces:
            pts = [local.verts[i] for i in f]
            normal = sum((p.cross(pts[(i + 1) % len(pts)]) for i, p in enumerate(pts)), Vector())
            faces.append((sum(pts, Vector()) / len(pts), normal.length / 2))
        chest_ = _plates(items, placed, cf, chest)[""]
        share = buried(faces, cf["Head"], [chest_[2]])
        rejected = suffix in ctx["rejectedBeards"]
        report["beardsRejected" if rejected else "beards"].setdefault(body, {})[suffix] = round(share, 3)
        if rejected:
            continue
        if share > rule["limit"]:
            errors.append(f"{body}/beard {suffix}: {share:.0%} inside the cuirass (limit {rule['limit']:.0%})")
        if body in rule["check"]:
            inside = moved_in(faces, cf["Head"], [chest_[2]])
            report["nonVacuity"][f"{body}/beard {suffix}"] = round(inside, 3)
            if inside <= rule["limit"]:
                errors.append(f"{body}/beard {suffix}: beard check vacuous ({inside:.0%})")


def depth_span(g, lo, hi, steps=8):
    """(front z, back z) of the silhouette of `g` seen from the side, over the band of heights lo..hi."""
    front, back = [], []
    for k in range(steps + 1):
        y = lo + (hi - lo) * k / steps
        for f in g.faces:
            for i, j in zip(f, f[1:] + f[:1]):
                p, q = g.verts[i], g.verts[j]
                if p.y != q.y and (p.y - y) * (q.y - y) <= 0:
                    z = p.z + (q.z - p.z) * (y - p.y) / (q.y - p.y)
                    front.append(z)
                    back.append(z)
    return min(front), max(back)


def breast_profile(items, family):
    """Side view of one body family's cuirass: depth at its lower rim over its greatest depth at chest level, and how
    far that rim stands out beyond the fauld's top lame (front or back, the larger)."""
    chest_ = hbn.shifted(items[mesh_name("Chest", family=family)])
    start, stop = items[mesh_name("Chest", family=family)]["geo"].emblem  # the badge must not flatter the ratio
    chest_.faces = [f for k, f in enumerate(chest_.faces) if not start <= k < stop]
    fauld_ = hbn.shifted(items[mesh_name("Fauld", family=family)], offset("LowerTorso", "UpperTorso", "Waist"))
    low, top = min(v.y for v in chest_.verts), max(v.y for v in fauld_.verts)
    rim = depth_span(chest_, low + 0.01, low + 0.12)
    full = depth_span(chest_, -0.15, 0.45, 24)
    lame = depth_span(fauld_, top - 0.09, top - 0.01)
    return {"ratio": round((rim[1] - rim[0]) / (full[1] - full[0]), 3),
            "overhang": round(max(lame[0] - rim[0], rim[1] - lame[1]), 3)}


# Leather shoulder flaps: rays come from these directions only, level and from above (rivets: see qa_flaps)
VIEWS = [Vector((math.cos(TAU * i / 8) * math.cos(e), math.sin(e), math.sin(TAU * i / 8) * math.cos(e)))
         for e in (0.0, math.radians(45)) for i in range(8)] + [Vector((0.0, 1.0, 0.0))]
FLAP_BURIED = {"standing": 0.25, "bent": 0.50, "stride": 0.50}  # raised: reported only
FLAP_VISIBLE = {"standing": 0.60, "raised": 0.30}
RIVET_VISIBLE = 0.50  # of the outward half, standing, seen along the rivet's own outward vector only
EDGE_VISIBLE = 0.95  # of each dark belt edge's outer face
FLAP_RED_SHIFT = Vector((0.0, -0.15, 0.0))  # the visibility counter-case: flaps sunk into the shoulder


def _samples(verts, geo, faces):
    """(centroid, outward normal, area) of the fan triangles of `faces`; outward by the island's signed volume."""
    sign = {}
    for a, b in geo.islands:
        volume = sum(verts[f[0]].dot(verts[f[i]].cross(verts[f[i + 1]]))
                     for f in geo.faces[a:b] for i in range(1, len(f) - 1))
        sign.update({k: 1.0 if volume >= 0 else -1.0 for k in range(a, b)})
    out = []
    for k in faces:
        f = geo.faces[k]
        for i in range(1, len(f) - 1):
            p, q, r = verts[f[0]], verts[f[i]], verts[f[i + 1]]
            n = (q - p).cross(r - p)
            if n.length > 1e-9:
                out.append(((p + q + r) / 3, n.normalized() * sign[k], n.length / 2))
    return out


def _visible(tree, samples, views=VIEWS):
    """Area share of the samples that a ray from outside, along one of `views`, reaches first."""
    def seen(p, n):
        for d in views:
            if n.dot(d) > 0.1:
                hit = tree.ray_cast(p + d * 6.0, -d, 7.0)[3]
                if hit is None or hit > 6.0 - 0.004:
                    return True
        return False

    return sum(a for p, n, a in samples if seen(p, n)) / max(sum(a for _p, _n, a in samples), 1e-9)


def edge_shares(geo, verts):
    """Per dark belt edge, the area share of its outer faces from which a ray outwards leaves the whole skirt."""
    tree = _tree([_local({"skirt": {"geo": geo}}, "skirt", Matrix.Identity(4), verts)])
    out = []
    for first, end in geo.edges:
        samples = _samples(verts, geo, range(first + 1, end, 4))  # profile side 1 of the hoop: its outer face
        clear = sum(a for p, n, a in samples if tree.ray_cast(p + n * 0.001, n, 2.0)[0] is None)
        out.append(round(clear / max(sum(a for _p, _n, a in samples), 1e-9), 3))
    return out


def qa_edges(items, name, body, errors, report):
    geo = items[name]["geo"]
    shares = edge_shares(geo, geo.verts)
    red = edge_shares(geo, [v + geo.old_edges.get(i, Vector()) for i, v in enumerate(geo.verts)])
    report.setdefault("beltEdges", {})[f"{body}/{name}"] = shares
    report["nonVacuity"][f"{body}/belt edges on their own sample"] = red
    if len(shares) != 2 or min(shares) < EDGE_VISIBLE:
        errors.append(f"{body}/{name}: belt edges {shares} visible (least {EDGE_VISIBLE:.0%})")
    if not red or min(red) >= EDGE_VISIBLE:
        errors.append(f"{body}/{name}: belt edge check vacuous {red}")


def waist_overlap(skirt, cuirass):
    """Least height by which the skirt's top reaches above the cuirass's lowest edge, per eighth of the way round
    (both in the LowerTorso frame)."""
    low, top = {}, {}
    for out, verts, pick in ((low, cuirass, min), (top, skirt, max)):
        for v in verts:
            k = int((math.atan2(v.z, v.x) % TAU) / (TAU / 8)) % 8
            out[k] = pick(out.get(k, v.y), v.y)
    return min(top.get(k, -math.inf) - y for k, y in low.items())


def qa_waist_overlap(body, label, placed, cf, errors, report):
    inv = cf["LowerTorso"].inverted()
    skirt, cuirass = ([inv @ m @ v for n, m, verts, _s in placed
                       if n.startswith(PREFIX) and kind_of(n) == kind for v in verts]
                      for kind in ("PteruBelt", "LeatherChest"))
    share = waist_overlap(skirt, cuirass)
    red = waist_overlap([v - Vector((0.0, PTERU_RED_SHIFT, 0.0)) for v in skirt], cuirass)
    report.setdefault("waistOverlap", {}).setdefault(body, {})[label] = round(share, 3)
    report["nonVacuity"][f"{body}/waist overlap slid down, {label}"] = round(red, 3)
    if share < PTERU_OVERLAP:
        errors.append(f"{body}: belt covers {share:.3f} of the cuirass hem ({label}, least {PTERU_OVERLAP})")
    if red >= PTERU_OVERLAP:
        errors.append(f"{body}: waist overlap check vacuous ({label}, {red:.3f})")


def qa_flaps(items, name, body, label, placed, errors, report):
    """Shoulder flaps (burial and visibility) and, standing, the rivets, against everything worn, the mesh itself too."""
    raw = items[name]["geo"]
    world = [(n, [m @ v for v in verts]) for n, m, verts, _s in placed]
    matrix = next(m for n, m, _v, _s in placed if n == name)
    turn_ = matrix.to_3x3().normalized()
    own = next(v for n, v in world if n == name)
    geos = {n: _local(items, n, Matrix.Identity(4), v) for n, v in world}

    def tree_with(moved):
        geo = _local(items, name, Matrix.Identity(4), moved)
        return _tree([geo if n == name else g for n, g in geos.items()])

    def shifted_verts(ranges):
        out = list(own)
        for faces, delta in ranges:
            for i in {i for f in faces for i in raw.faces[f]}:
                out[i] = own[i] + turn_ @ delta
        return out

    movers = {}
    for n, v in world:
        lo, hi = hb.bbox(v)
        movers[n] = (lo, hi, orc.Solid(geos[n]).inside)
    samples = _samples(own, raw, raw.flap_outer)
    points = [(p + n * 0.003, a) for p, n, a in samples]
    tree = tree_with(own)
    row = {"buried": round(buried(points, Matrix.Identity(4), movers.values()), 3),
           "visible": round(_visible(tree, samples), 3)}
    report.setdefault("flaps", {}).setdefault(body, {})[label] = row
    where = f"{body}/{name}"
    if label in FLAP_BURIED:
        if row["buried"] > FLAP_BURIED[label]:
            errors.append(f"{where}: flaps {row['buried']:.0%} buried ({label}, limit {FLAP_BURIED[label]:.0%})")
        inside = moved_in(points, Matrix.Identity(4), [v for n, v in movers.items() if n != name])
        report["nonVacuity"][f"{where}: flaps buried, {label}"] = round(inside, 3)
        if inside <= FLAP_BURIED[label]:
            errors.append(f"{where}: flap burial check vacuous ({label}, {inside:.0%})")
    if label in FLAP_VISIBLE:
        least = FLAP_VISIBLE[label]
        if row["visible"] < least:
            errors.append(f"{where}: flaps {row['visible']:.0%} visible ({label}, least {least:.0%})")
        faces = range(*raw.flaps)
        sunk = shifted_verts([(faces, FLAP_RED_SHIFT)])
        red = _visible(tree_with(sunk), _samples(sunk, raw, raw.flap_outer))
        report["nonVacuity"][f"{where}: flaps sunk, {label} visible"] = round(red, 3)
        if red >= least:
            errors.append(f"{where}: flap visibility check vacuous ({label}, {red:.0%})")
    if label != "standing":
        return

    def rivet_shares(verts, tree_, which):
        out = []
        for k in which:
            a, b, outward = raw.rivets[k]
            d = turn_ @ outward
            out.append(_visible(tree_, [s for s in _samples(verts, raw, range(a, b)) if s[1].dot(d) > 0], [d]))
        return [round(v, 3) for v in out]

    shares = rivet_shares(own, tree, range(len(raw.rivets)))
    report.setdefault("rivets", {})[where] = shares
    if min(shares) < RIVET_VISIBLE:
        errors.append(f"{where}: rivets {shares} visible (least {RIVET_VISIBLE:.0%})")
    old = shifted_verts([(range(*raw.rivets[k][:2]), delta) for k, delta in raw.old_rivets.items()])
    red = rivet_shares(old, tree_with(old), raw.old_rivets)
    report["nonVacuity"][f"{where}: old shoulder rivets"] = red
    if len(red) != 4 or max(red) >= RIVET_VISIBLE:
        errors.append(f"{where}: rivet check vacuous {red}")


def qa(items, objs, ctx):
    style = ctx["style"]
    rule, burial, declared = style["materials"], style["buried"], style["pairs"]
    mine = [n for n in items if n in ctx["styleMeshes"]]
    kinds = {kind_of(n) for n in mine}
    errors, report = [], {"meshes": {}, "metalShare": {}, "set": {}, "poke": {}, "buried": {}, "pairs": {}, "beards": {},
                  "beardsRejected": {}, "nonVacuity": {},
                  "profile": {f: breast_profile(items, f) for f in style["families"]}
                  # measures the meshes of these names only, so only a style that has them
                  if {mesh_name(k, family=f) for k in ("Chest", "Fauld") for f in style["families"]} <= set(mine)
                  else {}}
    errors += [f"{n}: armour mesh of no style" for n in items
               if n.startswith(PREFIX) and n not in ctx["allStyleMeshes"]]
    chest, error = chest_kind(items, mine, style)
    if error:
        errors.append(error)
    paired = chest or "Chest"
    errors += pair_errors(declared, kinds, paired)
    for name in mine:
        error = burial_limit(burial, kind_of(name), "standing")[1]
        if error:
            errors.append(f"{name}: {error}")
            continue
        r = cc.qa_mesh(objs[name], max_tris=BUDGET[kind_of(name)])
        errors += [f"{name}: {e}" for e in r["errors"]]
        report["meshes"][name] = r["triangles"]
        geo = hbn.shifted(items[name])
        share = primary_share(geo, _axis_z(items[name]["host"]), rule)
        report["metalShare"][name] = round(share, 3)
        errors += material_errors(name, geo.mats, share, rule)
        if kind_of(name) == "LeatherChest":
            raw = items[name]["geo"]
            gaps = [d for a, b in raw.straps
                    for d in end_gaps(raw.verts, raw.faces[:raw.plate_faces], raw.faces[a:b])]
            report.setdefault("strapGaps", {})[name] = [round(d, 3) for d in gaps]
            report["nonVacuity"][f"{name}: old strap ends"] = [round(d, 3) for d in raw.old_gaps]
            if len(gaps) != 4 or max(gaps) > STRAP_GAP:
                errors.append(f"{name}: shoulder strap ends {report['strapGaps'][name]} off the plates (limit {STRAP_GAP})")
            if len(raw.old_gaps) != 4 or min(raw.old_gaps) <= STRAP_GAP:
                errors.append(f"{name}: strap gap check vacuous")
    probe = next((n for n in mine if n in report["meshes"]), None)  # a rejected mesh has no triangle count
    if probe is None:
        errors.append("no armour mesh with a triangle count")
        report["errors"] = errors
        return report
    if not cc.qa_mesh(objs[probe], max_tris=report["meshes"][probe] - 1)["errors"]:
        errors.append("armour budget check vacuous")
    # counter-checks of the material rule: a foreign material, and brass or accent where the steel should be (accent is
    # left out of the area, so a plate of cloth must not pass as steel)
    found = report["nonVacuity"]["materials"] = {
        "foreign": len(material_errors(probe, [rule["primary"], "Steel"], 1.0, rule)),
        "foreignStyle": len(material_errors(probe, [rule["primary"], "Armour_OtherStyle"], 1.0, rule))}
    for label, other in (("brassForMetal", BRASS), ("accentForMetal", ACCENT)):
        geo = hbn.shifted(items[probe])
        geo.mats = [other if m == rule["primary"] else m for m in geo.mats]
        share = primary_share(geo, _axis_z(items[probe]["host"]), rule)
        found[label] = len(material_errors(probe, geo.mats, share, rule))
    if not all(report["nonVacuity"]["materials"].values()):
        errors.append("armour material check vacuous")
    # counter-checks of the style rules: a kind without a limit, a loadout without a helmet, a pair left out
    unknown = report["nonVacuity"]["unknown piece kind"] = int(burial_limit(burial, "Tabard", "standing")[1] is not None)
    bodies = [b for b, f in ctx["bodies"].items() if f in style["families"]]
    bare = ctx["loadout"](bodies[0], ())[2]
    helmetless = report["nonVacuity"]["helmetless loadout"] = {
        "triangles": set_triangles(report["meshes"], bare),
        "errorsWithHelmPair": len(pair_errors(declared, {kind_of(n) for n in bare}, paired))}
    left_out = report["nonVacuity"]["undeclared pair"] = len(pair_errors(declared[1:], kinds, paired))
    if not unknown or (declared and not left_out) or not helmetless["triangles"] or any(kind_of(n) == "Helm" for n in bare) \
            or bool(helmetless["errorsWithHelmPair"]) != ("helm/gorget" in declared):
        errors.append("armour style check vacuous")
    for body in bodies:
        swaps, under, armour = ctx["loadout"](body)
        helms = [n for n in armour if kind_of(n) == "Helm"]  # every helmet option, each checked on its own
        total = set_triangles(report["meshes"], armour)
        report["set"][body] = total
        if total > SET_BUDGET:
            errors.append(f"{body}: armour set {total} > {SET_BUDGET} tris")
        report["poke"][body], report["buried"][body] = {}, {}
        for label, pose in ctx["poses"].items():
            placed, cf = hb.assemble(items, ctx["table"](body), swaps=swaps, addons=[*under, *armour], pose=pose)
            solids = []
            for name, m, verts, _s in placed:
                if name.startswith(PREFIX):
                    continue
                world = [m @ v for v in verts]
                lo, hi = hb.bbox(world)
                test = orc.Solid(_local(items, name, m, verts)).inside
                solids.append((items[name]["host"], name, m, verts, (lo, hi, test)))
            for name, m, verts, _s in placed:
                if not name.startswith(PREFIX):
                    continue
                part = items[name]["host"]
                cz, inv = _axis_z(part), cf[part].inverted()
                local = _local(items, name, inv @ m, verts)
                if kind_of(name) == "LeatherChest":  # its flaps have their own gates
                    qa_flaps(items, name, body, label, placed, errors, report)
                    end = items[name]["geo"].flaps[0]
                    plates = _local(items, name, inv @ m, verts)
                    plates.faces, plates.mats = plates.faces[:end], plates.mats[:end]
                    plates.islands = [i for i in plates.islands if i[1] <= end]
                    faces = outer_faces(plates, cz)
                else:
                    faces = outer_faces(local, cz)
                others = [s[4] for s in solids if s[0] != part]  # the gate's filter, counter-check included
                if kind_of(name) == "PteruBelt":  # the flaps alone, reported: the limit holds for the whole mesh
                    end = items[name]["geo"].flap_faces
                    flaps = _local(items, name, inv @ m, verts)
                    flaps.faces, flaps.mats = flaps.faces[:end], flaps.mats[:end]
                    flaps.islands = [i for i in flaps.islands if i[1] <= end]
                    report.setdefault("flapBuried", {}).setdefault(body, {})[label] = round(
                        buried(outer_faces(flaps, cz), cf[part], others), 3)
                    if label == "standing":
                        qa_edges(items, name, body, errors, report)
                    if label in ("standing", "bent"):
                        qa_waist_overlap(body, label, placed, cf, errors, report)
                share = buried(faces, cf[part], others)
                report["buried"][body].setdefault(name, {})[label] = round(share, 3)
                limit, error = burial_limit(burial, kind_of(name), label)
                if error:
                    errors.append(f"{body}/{name}: {error}")
                    continue
                if share > limit:
                    errors.append(f"{body}/{name}: {share:.0%} of the plate buried ({label}, limit {limit:.0%})")
                if label != "standing":
                    continue
                beneath = [_local(items, n, inv @ mm, vv) for host, n, mm, vv, _ in solids if host == part]
                domed = kind_of(name) in DOMED
                n = poke_count(beneath, local, cz, domed)
                report["poke"][body][name] = n
                if n > POKE_LIMIT:
                    errors.append(f"{body}/{name}: body or clothes poke through ({n} rays)")
                # counter-checks: a plate shrunk into the body must be caught by both measures
                if body in ("reference", "female", "heavy-man"):
                    shrunk = poke_count(beneath, _local(items, name, inv @ m, verts, SHRINK_POKE, cz), cz, domed)
                    inside = moved_in(faces, cf[part], others)
                    report["nonVacuity"][f"{body}/{name}"] = {"poke": shrunk, "buried": round(inside, 3)}
                    if shrunk <= POKE_LIMIT:
                        errors.append(f"{body}/{name}: poke check vacuous ({shrunk} rays)")
                    worst = max(burial_limit(burial, kind_of(name), p)[0] for p in POSES)
                    if inside <= worst:
                        errors.append(f"{body}/{name}: burial check vacuous ({inside:.0%})")
            qa_pairs(items, body, label, placed, cf, helms, declared, paired, errors, report)
        if chest:
            qa_beards(items, ctx, body, chest, errors, report)
    report["errors"] = errors
    return report
