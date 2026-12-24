"""Plain steel knight armour of the modular human kit. Original design, no emblems, draft art.

Imported by human_people.py. Every mesh is People_Armour_*, rigid on ONE R15 part, one material (Armour_Metal);
right pieces are the mirrored left ones. Each plate is sampled round what is really worn under it (body plus shirt,
trousers and sleeves), so it follows the body. Torso plates are fitted per body family, the helmet per head kind,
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
METAL = "Armour_Metal"
cc.PALETTE[METAL] = ((158, 165, 176), 0.55, 0.36)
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
# fit piece -> triangle budget of its mesh
BUDGET = {"Helm": 1800, "Chest": 1800, "Fauld": 1200, "Pauldron": 800, "Bracer": 600, "Gauntlet": 700,
          "Cuisse": 900, "Greave": 800, "Sabaton": 500}
SET_BUDGET = 10000
HOSTS = {"Chest": "UpperTorso", "Fauld": "LowerTorso", "Pauldron": "UpperArm", "Bracer": "LowerArm",
         "Gauntlet": "Hand", "Cuisse": "UpperLeg", "Greave": "LowerLeg", "Sabaton": "Foot"}


def kind_of(name):
    return name.removeprefix("Armour_").removeprefix(PREFIX).split("_")[0]


def mesh_name(kind, side=None, family=None):
    name = PREFIX + kind + (f"_{side}" if side else "")
    if kind == "Helm":
        return f"{name}_head-{family}"
    if kind in ("Chest", "Fauld"):
        return f"{name}_{family}"
    return name if kind in ("Gauntlet", "Sabaton") else f"{name}_{LIMB_FAMILY[family]}"


def body_fit(family):
    """fit piece name -> mesh of one body family."""
    out = {f"Armour_{k}": mesh_name(k, family=family) for k in ("Chest", "Fauld")}
    for side in SIDES:
        for k in ("Pauldron", "Bracer", "Gauntlet", "Cuisse", "Greave", "Sabaton"):
            out[f"Armour_{k}_{side}"] = mesh_name(k, side, family)
    return out


def head_fit(kind):
    return {"Armour_Helm": mesh_name("Helm", family=kind)}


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


def plate(g, env, y0, y1, gap=0.014, th=0.028, segs=30, rows=6, arc=None, flare=None, ts=None, passes=2,
          rim=(), rim_r=0.016, floor=0.0, close=None, sloped=False, dome=None, crown=None, shape=None):
    """One forged plate round an envelope. rim: "lo", "hi", "ends"; close: radius of the closed top ring."""
    w = hbn.Wrap(env, y0, y1, gap=gap, th=th, segs=segs, rows=rows, arc=arc, flare=flare, ts=ts, floor=floor,
                 sloped=sloped)
    smooth(w, passes)
    if shape:  # forged form on top of the sampled body, by height, so overlapping plates share it
        for i, a in enumerate(w.angles):
            w.rad[i] = [r + shape(a, y) for r, y in zip(w.rad[i], w.ys[i])]
    if dome:  # (spring line, top, radius): above the spring line the plate curves over as one dome
        spring, peak, radius = dome
        for i in range(len(w.angles)):
            for j, y in enumerate(w.ys[i]):
                if y > spring:
                    k = min(1.0, (y - spring) / (peak - spring))
                    w.rad[i][j] = max(radius * max(0.0, 1 - k ** 1.8) ** 0.55, 0.012)
    if close is not None:
        for i in range(len(w.angles)):
            w.rad[i][-1] = close - gap
            if crown:
                w.ys[i][-1] = crown
    w.add(g, METAL)
    lines = []
    if "lo" in rim:
        lines.append(([w.point(i, 0, gap + th) for i in range(len(w.angles))], w.closed))
    if "hi" in rim:
        lines.append(([w.point(i, w.nv, gap + th) for i in range(len(w.angles))], w.closed))
    if "ends" in rim and not w.closed:
        lines += [([w.point(i, j, gap + th) for j in range(w.nv + 1)], False) for i in (0, len(w.angles) - 1)]
    for pts, closed in lines:
        hbn.cord(g, pts, rim_r, METAL, segs=3, closed=closed)
    return w


def ridge(a, half):
    """Tent profile round the front: a forged crease, not a soft bulge."""
    return max(0.0, 1 - abs(turn(a, FRONT)) / half)


def slab(g, pts, normal, th):
    """A thick flat plate from its outline (a fan), used for the knee wings."""
    n = len(pts)
    normal = Vector(normal).normalized() * th / 2
    mid = sum(pts, Vector()) / n
    verts = [p + normal for p in pts] + [p - normal for p in pts] + [mid + normal * 2.4, mid - normal]
    faces = []
    for i in range(n):
        k = (i + 1) % n
        faces += [[i, k, 2 * n], [n + k, n + i, 2 * n + 1], [k, i, n + i, n + k]]
    g.add(verts, faces, METAL)


def rivet(g, p, r=0.028):
    orc.ellipsoid(g, p, (r, r, r), METAL, u=5, v=3)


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

    ts = [0, 0.16, 0.34, 0.54, 0.72, 0.87, 0.96, 1.0]
    w = plate(g, env, low, 0.585, gap=0.018, th=0.032, segs=30, ts=ts, passes=1, close=0.006, crown=0.655,
              flare=lambda a, t: 0.022 * max(0.0, math.sin(a)) * (1 - min(t * 5, 1.0)), rim=("lo",), rim_r=0.018)
    brow = [env.point(0.285, a, env.radius(0.285, a, 0.03, 0.2) + 0.058)
            for a in (FRONT + 1.25 * k / 6 for k in range(-6, 7))]
    hbn.cord(g, brow, [0.012] + [0.026] * 11 + [0.012], METAL, segs=4, flat=0.6, flat_axis=(0, 1, 0))
    nasal = [(y, env.radius(y, FRONT, 0.02, 0.1) + z) for y, z in ((0.30, 0.062), (0.17, 0.040), (0.04, 0.030))]
    hbn.cord(g, [env.point(y, FRONT, r) for y, r in nasal], [0.030, 0.026, 0.018], METAL, segs=4, flat=0.5,
             flat_axis=(0, 0, 1))
    front, back = w.col(FRONT), w.col(BACK)
    comb = [w.point(front, j, w.gap + w.th + 0.004) for j in range(2, w.nv)]
    comb += [Vector((0.0, 0.705, 0.03))]
    comb += [w.point(back, j, w.gap + w.th + 0.004) for j in range(w.nv - 1, 1, -1)]
    hbn.cord(g, comb, [0.012] + [0.030] * (len(comb) - 2) + [0.012], METAL, segs=4, flat=0.5, flat_axis=(1, 0, 0))
    for s in (-1, 1):
        a = FRONT + s * 1.25
        rivet(g, env.point(0.02, a, env.radius(0.02, a, 0.05, 0.2) + 0.052), 0.036)
    return g


def fauld(env):
    """Waist plates: three overlapping lames, arched over the thighs, flaring from the narrow waist."""
    g = orc.Geo()

    def low(a):
        return -0.19 + 0.10 * gauss(turn(a, FRONT), 0.55) + 0.06 * math.cos(a) ** 4  # short over the thighs

    for k, (gap, rim) in enumerate(((0.034, ("lo",)), (0.022, ("lo",)), (0.008, ("hi",)))):
        y0 = (lambda a, k=k: low(a) + (0.27 - low(a)) * (k / 3))
        y1 = (lambda a, k=k: low(a) + (0.27 - low(a)) * min(1.0, (k + 1.25) / 3))
        plate(g, env, y0, y1, gap=gap, th=0.022, segs=24, ts=[0, 1], passes=1, rim=rim, rim_r=0.012 if k < 2 else 0.003,  # the top one lies under the cuirass
              flare=lambda a, t, k=k: (0.018 - 0.006 * k) * (1 - t),
              shape=lambda a, y: 0.010 * ridge(a, 0.5))
    for s in (-1, 1):
        a = FRONT + s * 1.2
        rivet(g, env.point(0.12, a, env.radius(0.12, a, 0.04, 0.2) + 0.065))
    return g


def gorget(g, env, neck):
    """Neck plate, part of the cuirass mesh: from the neckline of breast and back up round the neck."""
    n = 16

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
    for j, r in ((0, 0.016), (2, 0.018)):
        hbn.cord(g, [point(0.028)(i, j) for i in range(n)], r, METAL, segs=3, closed=True, flat_axis=(0, 1, 0))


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
    for j, r in ((0, 0.012), (w.nv, 0.022)):
        hbn.cord(g, [w.point(i, j, w.gap + w.th) for i in range(len(w.angles))], r, METAL, segs=3, closed=True)
    front = w.col(FRONT)
    hbn.cord(g, [w.point(front, j, w.gap + w.th - 0.006) for j in range(w.nv + 1)],
             [0.012, 0.016, 0.018, 0.018, 0.016, 0.014, 0.008], METAL, segs=3)

    def plack(a):
        point_, reach = (0.50, 0.75) if female else (0.26, 0.9)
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
    hbn.cord(g, [low.point(i, low.nv, low.gap + low.th) for i in range(len(low.angles))], 0.014, METAL, segs=3)
    gorget(g, env, neck)
    for s in (-1, 1):
        for y in (-0.45, -0.05):
            a = FRONT + s * 1.62
            rivet(g, env.point(y, a, env.radius(y, a, 0.04, 0.2) + 0.05))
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
    w = plate(g, env, edge(0.29, 0.10), 0.69, gap=0.058 * k, th=0.026, segs=15, ts=[0, 0.34, 0.64, 0.86, 1.0],
              arc=arc, passes=2, rim=("lo",), dome=(0.36, 0.69, wide))
    mid = w.col(OUT)
    hbn.cord(g, [w.point(mid, j, w.gap + w.th) for j in range(w.nv + 1)], [0.022, 0.024, 0.020, 0.016, 0.010],
             METAL, segs=3)
    for base, top, dip, gap, out_ in ((0.11, 0.36, 0.11, 0.042, 0.030), (-0.09, 0.19, 0.11, 0.028, 0.028),
                                      (-0.34, -0.01, 0.15, 0.014, 0.024)):
        plate(g, env, edge(base, dip), edge(top, dip * 0.6), gap=gap * k, th=0.022, segs=15, ts=[0, 1], arc=arc,
              rim=("lo",), flare=lambda a, t, out_=out_: out_ * k * (1 - t))
    return g


def bracer(env):
    """Closed forearm plate, longer on the outside towards the elbow, with a ridge along the outer side."""
    g = orc.Geo()
    w = plate(g, env, -0.43, lambda a: 0.05 + 0.13 * gauss(turn(a, OUT), 0.8), gap=0.012, th=0.026, segs=18,
              ts=[0, 0.5, 1], rim=("lo", "hi"), flare=lambda a, t: 0.014 * gauss(turn(a, OUT), 0.3) + 0.012 * t * t)
    for y in (-0.30, -0.04):
        rivet(g, w.surface(y, OUT + 0.55, 0.0), 0.024)
    return g


def cuisse(env, knee_env, dip, back, inner, rear):
    """Thigh plate with hanging tasset lame, knee lames and a pointed knee cop with side wings. See CUISSE."""
    g = orc.Geo()

    def top(a):  # low in front, or a raised thigh drives it into the waist plates
        return (0.33 + 0.08 * gauss(turn(a, OUT), 1.1) - dip * gauss(turn(a, FRONT + 0.25), 1.0)
                - rear * gauss(turn(a, BACK), 0.9))

    main = (OUT - back, FRONT + inner)
    plate(g, env, lambda a: -0.27 - 0.03 * gauss(turn(a, FRONT), 0.4), top, gap=0.012, th=0.026, segs=16,
          ts=[0, 0.5, 1], arc=main, rim=("hi", "ends"), flare=lambda a, t: 0.022 * ridge(a, 0.7))
    plate(g, env, lambda a: top(a) - 0.20 - 0.06 * gauss(turn(a, OUT), 0.6), lambda a: top(a) - 0.03,
          gap=0.040, th=0.022, segs=12, ts=[0, 1], arc=(OUT - back + 0.05, FRONT + inner - 0.25), rim=("lo",))
    knee = (FRONT - 1.30, FRONT + 1.10)
    plate(g, knee_env, -0.34, -0.22, gap=0.024, th=0.020, segs=14, ts=[0, 1], arc=knee, rim=("lo",))
    w = plate(g, knee_env, lambda a: -0.53 - 0.05 * ridge(a, 0.8), lambda a: -0.33 + 0.05 * ridge(a, 0.8), gap=0.040,
              th=0.024, segs=15, ts=[0, 0.5, 1], arc=knee, rim=("lo", "hi"),
              flare=lambda a, t: 0.115 * math.sin(math.pi * t) ** 0.8 * ridge(a, 1.25))
    for side, big in ((OUT, 1.2), (0.0, 0.5)):  # fan wings beside the joint, the outer one large
        r = knee_env.radius(-0.43, side, 0.05, 0.2) + 0.070
        x = math.cos(side)
        outline = [(0.02, 0.11), (0.14, 0.15), (0.20, 0.07), (0.17, 0.0), (0.20, -0.07), (0.14, -0.15), (0.02, -0.11),
                   (-0.07, -0.05), (-0.07, 0.05)]
        slab(g, [Vector((knee_env.cx + x * (r + 0.02 * big - 0.3 * max(0.0, -dz)), -0.43 + dy * big,
                         knee_env.cz + dz * big)) for dz, dy in outline], (x, 0, 0), 0.030)
    return g


def greave(env):
    """Closed shin plate: sharp shin ridge, calf swelling behind, narrowing to the ankle."""
    g = orc.Geo()

    def calf(a, t):
        return 0.014 * math.sin(math.pi * min(1.0, max(0.0, (t - 0.3) / 0.7))) * (1 - 0.6 * ridge(a, 1.4))

    w = plate(g, env, -0.55, lambda a: 0.16 + 0.19 * max(0.0, -math.sin(a)) ** 2, gap=0.010, th=0.024, segs=21,
              ts=[0, 0.16, 0.40, 0.64, 0.84, 1.0], rim=("lo", "hi"), passes=1,
              shape=lambda a, y: 0.045 * max(0.0, (-0.36 - y) / 0.19),  # a straight taper, not a jug with a pinched neck
              flare=lambda a, t: calf(a, t) + (0.006 + 0.040 * min(1.0, t * 1.6)) * ridge(a, 0.65))
    front = w.col(FRONT)
    hbn.cord(g, [w.point(front, j, w.gap + w.th - 0.004) for j in range(w.nv + 1)],
             [0.008, 0.012, 0.015, 0.016, 0.014, 0.010], METAL, segs=3)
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
    rows = [ring(back, -0.005, 0.85, 0.9), ring(back - 0.06, 0.052)]
    for k in range(4):  # lames: each rear edge stands proud of the one behind it
        z0 = back - 0.06 - (back - 0.06 - front) * (k + 1) / 4
        z1 = back - 0.06 - (back - 0.06 - front) * k / 4
        if k:
            rows.append(ring(z1 - 0.004, 0.056))
        rows.append(ring(z0, 0.038))
    rows.append(ring(front - 0.06, 0.036, 0.82, 0.85))
    n = len(rows[0])
    verts = [p for row in rows for p in row]
    faces = []
    for j in range(len(rows) - 1):
        for i in range(n):
            k = (i + 1) % n
            faces.append([j * n + i, (j + 1) * n + i, (j + 1) * n + k, j * n + k])
    tip = Vector((cx, sole + 0.035, front - 0.13 - length * 0.04))
    for j, p, rev in ((0, Vector((cx, lo.y + 0.05, back + 0.005)), False), (len(rows) - 1, tip, True)):
        v = len(verts)
        verts.append(p)
        for i in range(n):
            a, b = j * n + i, j * n + (i + 1) % n
            faces.append([b, a, v] if rev else [a, b, v])
    g.add(verts, faces, METAL)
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
             [0.070 + e, 0.064 + e, 0.055 + e, 0.040 + e], METAL, segs=6)
    hbn.cord(g, [(-0.112, -0.105, -0.185), (-0.135, -0.115, -0.06), (-0.138, -0.115, 0.05), (-0.112, -0.10, 0.19)],
             [0.026, 0.036, 0.036, 0.024], METAL, segs=4)
    plate(g, env, 0.07, 0.25, gap=0.004, th=0.020, segs=14, ts=[0, 1], rim=("hi",),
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
        pair("Cuisse", family, cuisse(hbn.Envelope(thigh_geos), knee_env, *CUISSE[family]))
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
# Share of a plate's outer area lying inside body or clothes of ANOTHER R15 part (rigid parts turning into each other).
# Rigid R15 parts overlap by construction (arms rest against the torso, a raised thigh turns into the belly), so
# these are ceilings chosen a little above what was measured on the 13 body types; standing, then the three poses.
BURIED = {"Helm": (0.02, 0.02), "Chest": (0.20, 0.20), "Fauld": (0.10, 0.05), "Pauldron": (0.05, 0.22),
          "Bracer": (0.30, 0.25), "Gauntlet": (0.18, 0.10), "Cuisse": (0.08, 0.25), "Greave": (0.02, 0.12),
          "Sabaton": (0.10, 0.10)}
BURIED_LIMIT = {(k, label): v[label != "standing"] for k, v in BURIED.items()
                for label in ("standing", "bent", "raised", "stride")}
SHRINK_POKE = 0.65
# Armour against armour: each plate of a pair against the other, same side. (name, piece, partner, per side of each)
PAIRS = (("cuisse/fauld", "Cuisse", "Fauld"), ("gauntlet/bracer", "Gauntlet", "Bracer"),
         ("pauldron/cuirass", "Pauldron", "Chest"), ("knee/greave", "Cuisse", "Greave"))
PIECE_FIRST = ("cuisse/fauld", "pauldron/cuirass", "knee/greave")  # first-named plate is the smaller one
PAIR_LIMIT = {"standing": 0.12, "bent": 0.18, "raised": 0.18, "stride": 0.18}
BEARD_LIMIT = 0.12  # share of a beard style's area hidden in cuirass and gorget, standing
BEARD_CHECK = ("reference", "heavy-man")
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


def outer_faces(g, cz):
    """(centroid, area) of the faces looking away from the part axis: what is seen of a plate. The outward
    direction comes from the plate's own solid, not from the winding."""
    own, out = orc.Solid(g), []
    for f in g.faces:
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
            out.append((c, area))
    return out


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
    """side ("", "Left", "Right") -> (name, part, world box, faces, cover test) of the worn plates of one kind."""
    out = {}
    for name, m, verts, _s in placed:
        if not name.startswith(PREFIX) or kind_of(name) != kind:
            continue
        part = items[name]["host"]
        cz, inv = _axis_z(part), cf[part].inverted()
        local = _local(items, name, inv @ m, verts)
        lo, hi = hb.bbox([m @ v for v in verts])
        side = next((s for s in SIDES if part.startswith(s)), "")
        out[side] = (name, part, (lo, hi, covers(local, inv, cz)), outer_faces(local, cz))
    return out


def qa_pairs(items, body, label, placed, cf, errors, report):
    """Plate inside plate, both ways; standing, each direction has a counter-check that moves the partner in."""
    limit = PAIR_LIMIT[label]
    for pair, a, b in PAIRS:
        first, second = _plates(items, placed, cf, a), _plates(items, placed, cf, b)
        for side in SIDES:
            one, two = first[side], second.get(side, second.get(""))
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


def qa_beards(items, ctx, body, errors, report):
    """Every beard style of the body's head against the cuirass and gorget (one mesh), standing. Styles the manifest
    rejects with the cuirass are only measured and reported."""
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
        chest_ = _plates(items, placed, cf, "Chest")[""]
        share = buried(faces, cf["Head"], [chest_[2]])
        rejected = suffix in ctx["rejectedBeards"]
        report["beardsRejected" if rejected else "beards"].setdefault(body, {})[suffix] = round(share, 3)
        if rejected:
            continue
        if share > BEARD_LIMIT:
            errors.append(f"{body}/beard {suffix}: {share:.0%} inside the cuirass (limit {BEARD_LIMIT:.0%})")
        if body in BEARD_CHECK:
            inside = moved_in(faces, cf["Head"], [chest_[2]])
            report["nonVacuity"][f"{body}/beard {suffix}"] = round(inside, 3)
            if inside <= BEARD_LIMIT:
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
    fauld_ = hbn.shifted(items[mesh_name("Fauld", family=family)], offset("LowerTorso", "UpperTorso", "Waist"))
    low, top = min(v.y for v in chest_.verts), max(v.y for v in fauld_.verts)
    rim = depth_span(chest_, low + 0.01, low + 0.12)
    full = depth_span(chest_, -0.15, 0.45, 24)
    lame = depth_span(fauld_, top - 0.09, top - 0.01)
    return {"ratio": round((rim[1] - rim[0]) / (full[1] - full[0]), 3),
            "overhang": round(max(lame[0] - rim[0], rim[1] - lame[1]), 3)}


def qa(items, objs, ctx):
    errors, report = [], {"meshes": {}, "set": {}, "poke": {}, "buried": {}, "pairs": {}, "beards": {},
                  "beardsRejected": {}, "nonVacuity": {},
                  "profile": {f: breast_profile(items, f) for f in TORSO_FAMILIES}}
    mine = [n for n in items if n.startswith(PREFIX)]
    for name in mine:
        budget = BUDGET[kind_of(name)]
        r = cc.qa_mesh(objs[name], max_tris=budget)
        errors += [f"{name}: {e}" for e in r["errors"]]
        report["meshes"][name] = r["triangles"]
        if set(items[name]["geo"].mats) != {METAL}:
            errors.append(f"{name}: not exactly one material")
    probe = mine[0]
    if not cc.qa_mesh(objs[probe], max_tris=report["meshes"][probe] - 1)["errors"]:
        errors.append("armour budget check vacuous")
    for body in ctx["bodies"]:
        swaps, under, armour = ctx["loadout"](body)
        total = sum(report["meshes"][n] for n in armour)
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
                faces = outer_faces(local, cz)
                others = [s[4] for s in solids if s[0] != part]  # the gate's filter, counter-check included
                share = buried(faces, cf[part], others)
                report["buried"][body].setdefault(name, {})[label] = round(share, 3)
                limit = BURIED_LIMIT.get((kind_of(name), label))
                if limit is not None and share > limit:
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
                    worst = max((v for (k, _p), v in BURIED_LIMIT.items() if k == kind_of(name)), default=0.0)
                    if inside <= worst:
                        errors.append(f"{body}/{name}: burial check vacuous ({inside:.0%})")
            qa_pairs(items, body, label, placed, cf, errors, report)
        qa_beards(items, ctx, body, errors, report)
    report["errors"] = errors
    return report
