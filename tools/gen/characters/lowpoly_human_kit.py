"""Pieces of the modular low-poly man: every slot option as Geo per R15 part and tint channel (export: export_lowpoly_kit.py).

Reuses the concept figure (lowpoly_human.py); its complete look is the outfit "trapper" with trousers and boots. Option ids are
those of src/server/KitManifestHumanM.luau, because LookData and the equipment name them.
Skin and hair are authored in the concept colours and sorted into tinted meshes by colour (channel_of).
"""
import math

from mathutils import Vector

import lowpoly_human as H
import lowpoly_lib as L
from lowpoly_body import GRIP, Rig, hand, limb, row
from lowpoly_lib import Geo, Surf, ball, band, hexc, loft, mul, shell, stud, tube

V = Vector
SKIN, HAIR, HAIR2, LINEN, TROUS = H.SKIN, H.HAIR, H.HAIR2, H.LINEN, H.TROUS
LEATHER, JERKIN, DARK, STEEL, IRON, GOLD = H.LEATHER, H.JERKIN, H.DARK, H.STEEL, H.IRON, H.GOLD
WOOL, BRAIES = "#4d5540", "#b7a888"
HAND_K = .92
TONES = {"human_fair": ((228, 180, 150), (182, 144, 120)), "human_medium": ((206, 152, 118), (165, 122, 94)),
         "human_tan": ((178, 122, 84), (142, 98, 67)), "human_brown": ((134, 86, 58), (107, 69, 46)),
         "human_dark": ((90, 58, 42), (72, 46, 34))}


# ---------------------------------------------------------------- colours
def factor(c, base):
    """k when c = k * base (linear), else None."""
    q = [a / b for a, b in zip(c, hexc(base))]
    return q[0] if max(q) - min(q) <= 1e-5 * max(1e-3, max(q)) else None


def recoloured(g, table):
    """Copy of g with the shades of every colour in table ({old: new}) moved to the new colour."""
    o = Geo().merge(g)
    for i, c in enumerate(o.c):
        for old, new in table.items():
            k = factor(c, old)
            if k is not None:
                o.c[i] = mul(new, k)
                break
    return o


def without(g, *bases):
    """Copy of g without the faces in a shade of one of the colours: the body below brings those."""
    o = Geo()
    o.v = g.v
    keep = [i for i, c in enumerate(g.c) if all(factor(c, b) is None for b in bases)]
    o.f, o.c = [g.f[i] for i in keep], [g.c[i] for i in keep]
    return o


class Kit:
    def __init__(self):
        self.rows = {}      # (slot, option, part, kind, channel) -> [(face points, linear colour or factor)]

    def put(self, slot, option, part, g, channel=None):
        """channel None sorts by colour: shades of the skin are skin, shades of the hair colours hair, the rest is fixed.
        Tinted faces get a factor per colour channel (1 = the tint itself)."""
        for f, c in zip(g.f, g.c):
            ch, k = channel, None
            if ch is None:
                k = factor(c, SKIN)
                if k is not None:
                    ch = "skin"
                elif factor(c, HAIR) is not None or factor(c, HAIR2) is not None:
                    ch = "hair"
            if ch in ("skin", "skinShade"):
                c = tuple(a / b * .95 for a, b in zip(c, hexc(SKIN)))   # .95: room for highlights below the tint
            elif ch in ("hair", "hairSide"):
                k = factor(c, HAIR2)
                k = k * .80 if k is not None else factor(c, HAIR) * (.62 if ch == "hair" else .85)
                c = (k, k, k)
            kind = "fixed" if ch is None else "skin" if ch.startswith("skin") else "hair"
            self.rows.setdefault((slot, option, part, kind, ch), []).append(([g.v[j] for j in f], c))

    def pair(self, slot, option, part, g, channel=None):
        """The same piece on both sides; g is the left one."""
        self.put(slot, option, "Left" + part, g, channel)
        self.put(slot, option, "Right" + part, g.mirrored(), channel)


# ---------------------------------------------------------------- body
def body_torso(rig, shirt=False):
    """Bare chest or, with the same shape, a linen shirt with an open neck."""
    w, n, sh = rig.pivot["UpperTorso"].z, rig.pivot["Head"].z, rig.pivot["LeftUpperArm"].z
    rows = [row(w - .10, .365, .25, .235), row(w + .06, .362, .255, .238), row(w + .22, .375, .262, .243, cf=.97), row(w + .42, .42, .285, .262, cf=.95),
            row(w + .60, .475, .312, .293, cf=.94), row(w + .70, .515, .325, .312, cf=.92), row(w + .79, .54, .36, .325, cf=.89, mf=1.0, sf=.70),
            row(w + .97, .572, .375, .345, cf=.89, mf=1.0, sf=.70), row(sh - .06, .585, .335, .352, cf=.90, mf=1.0, sf=.72), row(sh + .10, .515, .238, .305),
            row(n - .05, .295, .176, .24, y=.03), row(n + .035, .222, .15, .19, y=.045)]

    def col(i, j):
        k = j if j < 6 else 11 - j
        if shirt and not (i >= 8 and k == 0 or i >= 10):
            return mul(LINEN, .97 if j % 2 else 1.0)
        if shirt:
            return mul(SKIN, .97)
        s = .84 if i == 5 and k < 2 else 1.0        # below the chest
        if k == 0 and i in (2, 3):
            s *= .95
        return mul(SKIN, s)
    return loft(Geo(), rows, col)


def body_hips(rig, col):
    w, hz = rig.pivot["UpperTorso"].z, rig.pivot["LeftUpperLeg"].z
    g = loft(Geo(), [row(hz - .22, .20, .16, .17), row(hz - .12, .36, .24, .25), row(hz + .02, .425, .285, .29), row(w - .05, .41, .285, .27), row(w + .05, .37, .25, .235)], col)
    if col == BRAIES:       # waistband with a tied cord
        s = Surf(g)
        band(g, s, [(a, w - .03) for a in range(0, 360, 24)], .085, .022, mul(BRAIES, .8), True, step=24)
        p, _ = s.at(0, w - .03, .03)
        for x in (-.05, .05):
            tube(g, [p, p + V((x, -.03, -.03)), p + V((x * 1.3, -.02, -.17))], [.016, .016, .013], LEATHER, 4)
    return g


def body_arm_upper(rig, shirt=False):
    sh, el, x = rig.pivot["LeftUpperArm"], rig.pivot["LeftLowerArm"], rig.centre["LeftUpperArm"].x
    g = Geo()
    limb(g, x, 0, [(sh.z + .125, .07, .10, -.15, .02), (sh.z + .10, .135, .155, -.095, .015), (sh.z + .03, .188, .20, -.028, .005), (sh.z - .08, .205, .215), (sh.z - .20, .197, .21), (sh.z - .36, .182, .197),
                   (sh.z - .50, .152, .162), (el.z + .10, .14, .145), (el.z, .135, .14)], lambda i, j: mul(LINEN, .97 if j % 2 else 1.0) if shirt and i < 6 else SKIN)
    ball(g, (x, 0, el.z), (.138, .143, .135), SKIN, 7)
    if shirt:
        limb(g, x, 0, [(sh.z - .44, .165, .175), (sh.z - .47, .185, .195), (sh.z - .53, .182, .192), (sh.z - .55, .14, .15)], mul(LINEN, .88))
    return g


def body_arm_lower(rig):
    """Forearm of the concept; its elbow ball is smaller than that of the upper arm, so that no facets of it stick out bent."""
    el, wr, x = rig.pivot["LeftLowerArm"], rig.pivot["LeftHand"], rig.centre["LeftUpperArm"].x
    z = lambda t: el.z - (el.z - wr.z) * t
    g = ball(Geo(), (x, 0, el.z), (.120, .125, .118), SKIN, 7)
    limb(g, x, 0, [(z(.02), .118, .123), (z(.16), .15, .16), (z(.34), .15, .155), (z(.62), .125, .13), (z(.86), .092, .108), (z(1.0), .078, .10), (z(1.05), .06, .08)], SKIN)
    return ball(g, (x, 0, wr.z), (.076, .098, .07), SKIN, 8)


def body_leg_upper(rig):
    hp, kn, x = rig.pivot["LeftUpperLeg"], rig.pivot["LeftLowerLeg"], rig.pivot["LeftUpperLeg"].x
    ln = hp.z - kn.z
    z = lambda t: hp.z - ln * t
    g = limb(Geo(), x, 0, [(z(-.10), .11, .13, -.02, 0), (z(-.02), .205, .235, -.01, 0), (z(.18), .255, .275), (z(.45), .238, .263, .0, -.01), (z(.75), .187, .207), (z(.95), .165, .18), (z(1.02), .155, .17)], SKIN, 7)
    ball(g, (x, 0, kn.z), (.16, .175, .16), SKIN, 7)
    limb(g, x, 0, [(z(-.12), .12, .14, -.02, 0), (z(-.03), .22, .25, -.01, 0), (z(.18), .275, .295), (z(.36), .272, .30), (z(.385), .268, .295), (z(.39), .20, .22)],
         lambda i, j: mul(BRAIES, .8) if i >= 3 else mul(BRAIES, .97 if j % 2 else 1.0), 7)
    return g


def body_leg_lower(rig, trousers=False):
    kn, an, x = rig.pivot["LeftLowerLeg"], rig.pivot["LeftFoot"], rig.pivot["LeftUpperLeg"].x
    ln = kn.z - an.z
    z = lambda t: kn.z - ln * t
    g = Geo()
    if trousers:
        ball(g, (x, 0, kn.z), (.148, .163, .148), TROUS, 7)
        limb(g, x, 0, [(z(.03), .148, .163), (z(.2), .17, .19, 0, .02), (z(.45), .157, .177, 0, .022), (z(.75), .13, .15, 0, .012), (z(.92), .122, .142), (z(.94), .09, .11)], TROUS)
        limb(g, x, 0, [(z(.85), .097, .122), (z(.95), .098, .122), (z(1.03), .10, .125)], SKIN)
    else:
        ball(g, (x, 0, kn.z), (.140, .155, .140), SKIN, 7)
        limb(g, x, 0, [(z(.03), .140, .155), (z(.12), .148, .165, 0, .008), (z(.3), .163, .183, 0, .025), (z(.48), .152, .172, 0, .026), (z(.72), .115, .135, 0, .01), (z(.90), .097, .122), (z(1.03), .10, .125)], SKIN)
    ball(g, (x, 0, an.z), (.105, .13, .09), SKIN, 7)
    return g


def foot_loft(g, an, x, fl, hl, w, h, z0, col, out=5.0):
    """Foot-shaped shell round the ankle: fl forward, hl back, w half width, h instep height, z0 sole."""
    ca, sa = math.cos(math.radians(out)), math.sin(math.radians(out))
    rs = []
    for q, a, b in ((0, .55, .55), (.10, .78, .92), (.30, .84, 1.0), (.45, .84, .80), (.62, .96, .56), (.80, 1.0, .40), (.94, .92, .30), (1.0, .72, .22)):
        y = hl - (hl + fl) * q
        rs.append([V((x + a * w * u * ca - y * sa, an.y + a * w * u * sa + y * ca, z0 + (h - z0) * b * v)) for u, v in
                   ((-.80, 0), (.80, 0), (1.0, .30), (.80, .74), (.30, 1.0), (-.36, 1.0), (-.84, .74), (-1.0, .30))])
    return loft(g, rs, col)


def body_foot(rig):
    an, x = rig.pivot["LeftFoot"], rig.pivot["LeftFoot"].x
    g = foot_loft(Geo(), an, x, .37, .165, .132, .31, .035, SKIN)
    ca, sa = math.cos(math.radians(5)), math.sin(math.radians(5))
    # the big toe is the inner one: -X on the left foot
    for u, r, l in ((-.088, .040, .125), (-.030, .030, .125), (.018, .028, .108), (.062, .026, .085), (.102, .024, .060)):
        P = lambda q, zz: V((x + u * ca + q * sa, an.y + u * sa - q * ca, .035 + zz))  # noqa: B023,E731
        tube(g, [P(.33, r * 1.15), P(.37 + l * .55, r * 1.1), P(.37 + l, r * .8)], [(r, r * 1.1), (r * 1.05, r), (r * .6, r * .55)], mul(SKIN, 1.02), 6)
    return g


def body(K, rig):
    p = lambda *a: K.put("body", *a)
    p("base", "UpperTorso", body_torso(rig))
    p("shirt", "UpperTorso", body_torso(rig, True))
    p("base", "LowerTorso", body_hips(rig, BRAIES))
    p("trousers", "LowerTorso", body_hips(rig, TROUS))
    K.pair("body", "base", "UpperArm", body_arm_upper(rig))
    K.pair("body", "shirt", "UpperArm", body_arm_upper(rig, True))
    K.pair("body", "base", "LowerArm", body_arm_lower(rig))
    wr, nail = V((rig.centre["LeftUpperArm"].x, 0, rig.pivot["LeftHand"].z)), mul(SKIN, 1.18)
    p("base", "LeftHand", hand(wr, HAND_K, SKIN, "relaxed", nail))
    p("base", "RightHand", hand(wr, HAND_K, SKIN, "grip", nail).mirrored())
    K.pair("body", "base", "UpperLeg", body_leg_upper(rig))
    K.pair("body", "trousers", "UpperLeg", H.leg_upper(rig, patch=False, skirt=False))
    K.pair("body", "base", "LowerLeg", body_leg_lower(rig))
    K.pair("body", "trousers", "LowerLeg", body_leg_lower(rig, True))
    K.pair("body", "base", "Foot", body_foot(rig))


# option of every part (without Head) in the four body variants; shirt and trousers fall back to base
VARIANTS = {"base": (), "shirt": ("shirt",), "trousers": ("trousers",), "shirt_trousers": ("shirt", "trousers")}


# ---------------------------------------------------------------- head
def face(K, rig, option, cuts, **nose):
    h = H.skull(rig)
    skull = h.g
    if cuts:
        for col in dict.fromkeys(c for _p, _w, c in cuts):
            L.carve(skull, [(pts, [V((0, -1, 0))] * len(pts), w, w) for pts, w, c in ((
                [h.face(x, z)[0] for x, z in p], w, c) for p, w, c in cuts) if c == col], col)
    H.neck(skull, rig.pivot["Head"])
    K.put("face", option, "Head", skull, "skin")
    h.g = Geo()
    h.nose(**dict(dict(w=.060, tip=(-.530, .358), hump=.012), **nose))
    h.ear()
    K.put("face", option, "Head", h.g, "skin")
    h.g = Geo()
    h.mouth(z=.205, w=.085)
    K.put("face", option, "Head", h.g, "skinShade")
    h.g = Geo()
    h.brows(HAIR, z0=.585, z1=.640, z2=.612, t=.022)
    K.put("face", option, "Head", h.g, "hairSide")
    h.g = Geo()
    h.eye("#5f93a8", top=.42, h=.032, w=.064, z=.515)
    K.put("face", option, "Head", h.g)


def faces(K, rig):
    fold, wound = mul(SKIN, .50), hexc("#9a4a3c")
    both = lambda p: [[(s * x, z) for x, z in p] for s in (1, -1)]  # noqa: E731
    folds = [([(-.15, .712), (-.05, .700), (.05, .700), (.15, .712)], .016, fold), ([(-.11, .745), (0, .735), (.11, .745)], .014, fold)]
    folds += [(p, .018, fold) for p in both([(.098, .330), (.130, .280), (.135, .225)]) + both([(.245, .500), (.285, .485), (.31, .455)])]
    scar = [([(.215, .70), (.222, .655), (.225, .61)], .030, wound), ([(.225, .445), (.215, .40), (.195, .345), (.18, .30)], .030, wound)]
    cheek = [([(-.17 - d, .455 - d * .5), (-.195 - d * .8, .39 - d * .5), (-.205 - d * .6, .325 - d * .5)], .024, wound) for d in (0, .045, .09)]
    face(K, rig, "human_m_plain", [])
    face(K, rig, "human_m_weathered", folds)
    face(K, rig, "human_m_scarred", scar)
    face(K, rig, "human_m_veteran", folds + cheek, w=.070, hump=.034, tip=(-.520, .350))


def on_head(K, rig, slot, option, make, channel=None):
    h = H.skull(rig)
    h.g = Geo()
    make(h)
    K.put(slot, option, "Head", h.g, channel)


SIDE_ROWS = ((0, 33, 0), (30, 31, 0), (52, 17, 0), (75, 3, 0), (110, -18, 0), (150, -34, 0), (180, -38, 0))


def sideburns(h, off=.0):
    for s in (1, -1):
        h.strand([(s * 60, 12, .0), (s * 74, 14, .04 + off), (s * 102, 10, .05 + off), (s * 138, 0, .05 + off), (s * 170, -8, .04)], .075, .04, HAIR, .2, .2)
        h.strand([(s * 104, -12, .01), (s * 124, -14, .04), (s * 150, -24, .045), (s * 172, -30, .045)], .07, .04, HAIR2, .2)


def hair_crop(h):
    h.cap(HAIR2, rows=((0, 34, 0), (30, 33, 0), (50, 20, 0), (72, 4, 0), (110, -14, 0), (150, -26, 0), (180, -29, 0)), off=.050, vary=.10)
    for a in (-48, -34, -20, -7, 7, 20, 34, 48):
        e = 34 - max(0, abs(a) - 25) * .6
        h.strand([(a, e - 3, .02), (a * 1.02, e + 8, .062), (a * 1.05, e + 26, .064), (a * 1.1, e + 42, .045)], .072, .032, HAIR2 if abs(a) in (7, 34) else HAIR, .3, .5)
    for s in (1, -1):
        h.strand([(s * 62, 14, .0), (s * 74, 2, .035), (s * 78, -12, .02)], .045, .025, HAIR, .1)


def hair_side_part(h):
    h.cap(mul(HAIR, .9), rows=SIDE_ROWS, off=.070, vary=.10)
    # parted above the left eye: long locks to the right, short ones to the left
    for i, (a, e, w, l) in enumerate(((24, 36, .12, .088), (22, 52, .13, .098), (24, 68, .13, .095))):
        h.strand([(a, e, .04), (a - 22, e + 5, l), (a - 58, e + 2, l), (a - 92, e * .5, .072), (a - 116, e * .1 - 4, .03)], w, .05, HAIR2 if i % 2 == 0 else HAIR, .25, .5, .12)
    for i, (a, e) in enumerate(((32, 34), (34, 50), (40, 66))):
        h.strand([(a, e, .04), (a + 16, e, .080), (a + 40, e * .62, .075), (a + 62, e * .2, .03)], .11, .045, HAIR if i % 2 == 0 else HAIR2, .25, .5, -.12)
    for a, c in ((150, HAIR), (180, HAIR2), (-150, HAIR), (115, HAIR2), (-118, HAIR2)):
        h.strand([(a, 72, .05), (a, 45, .10), (a, 12, .09), (a, -18, .06)], .14, .05, c, .3)
    sideburns(h)


def hair_shoulder(h):
    h.cap(mul(HAIR, .9), rows=SIDE_ROWS, off=.075, vary=.10)
    for s in (1, -1):
        for i, (a, az, y, l, w) in enumerate(((14, 62, -.10, .00, .10), (26, 88, .03, -.13, .12), (52, 116, .17, -.20, .13), (100, 142, .28, -.23, .13), (150, 168, .35, -.24, .13))):
            top = [h.sk(s * az, 84, .055), h.sk(s * (a + 2 * az) / 3, 56, .085), h.sk(s * az, 24, .085), h.sk(s * az, -4, .085)]
            p = [q for q, _ in top]
            r = (.385, .40, .37, .255, .095)[i]
            p += [h.P(s * r, y, .22), h.P(s * r * .98, y + .02, l + .06), h.P(s * r * .86, y - .01, l - .04)]
            nr = [d for _, d in top] + [V((s * math.sin(math.radians(az)), -math.cos(math.radians(az)), 0))] * 3
            L.lock(h.g, p, nr, w, .055, HAIR if i % 2 else HAIR2, .25, .5)


def beard(h, long=0.0, full=0.0):
    """The concept beard, with full > 0 thicker and with long > 0 hanging over the chest."""
    H.beard_short(h)
    if not full and not long:
        return
    for s in (1, -1):
        P = lambda x, y, z: h.P(s * x, y, z)  # noqa: B023,E731
        for q, (x, y, z, d) in enumerate(((.05, -.42, .05, .17), (.135, -.385, .05, .16), (.205, -.30, .06, .14), (.265, -.20, .11, .12), (.315, -.09, .20, .10))):
            e = 1 + full + long * (1.9 if q < 2 else 1.1 if q == 2 else .3)
            L.lock(h.g, [P(x, y, z + .13), P(x * 1.06, y - .055, z), P(x * (1.0 - .3 * long), y - .035, z - d * e * .55), P(x * (.85 - .45 * long), y - .01, z - d * e)],
                   V((s * x * 3, -1, -.1)), .080, .055, HAIR2 if q % 2 else HAIR, .05)


def goatee(h):
    g = h.g
    for s in (1, -1):
        L.lock(g, [h.face(.0, .285, .02)[0], h.face(s * .055, .268, .045)[0], h.face(s * .115, .225, .035)[0], h.face(s * .135, .150, .02)[0]], V((0, -1, 0)), .032, .035, HAIR2, .2, .8)
        L.lock(g, [h.face(s * .125, .20, .0)[0], h.face(s * .115, .13, .03)[0], h.P(s * .07, -.40, .02)], V((0, -1, 0)), .035, .03, HAIR, .3)
        L.lock(g, [h.face(s * .05, .13, .0)[0], h.P(s * .055, -.425, .06), h.P(s * .04, -.42, -.03), h.P(s * .015, -.40, -.11)], V((s * .3, -1, 0)), .050, .045, HAIR, .1)
    L.lock(g, [h.face(0, .165, .0)[0], h.face(0, .12, .035)[0], h.P(0, -.45, .02), h.P(0, -.42, -.12)], V((0, -1, 0)), .050, .045, HAIR2, .1)


def hoop(g, secs, col):
    """Closed band: rings of the same number of points, the last one joined to the first."""
    n, m = len(secs), len(secs[0])
    fs, cs = [], []
    for i in range(n):
        for j in range(m):
            a, b, c, d = i * m + j, i * m + (j + 1) % m, (i + 1) % n * m + (j + 1) % m, (i + 1) % n * m + j
            fs += [[a, b, c], [a, c, d]]
            cs += [col(j) if callable(col) else col] * 2
    return g.add([p for s in secs for p in s], fs, lambda i: cs[i])


def line(rows, a):
    a = abs((a + 180) % 360 - 180)
    for (a0, e0, _), (a1, e1, _) in zip(rows, rows[1:]):
        if a <= a1:
            return e0 + (e1 - e0) * (a - a0) / (a1 - a0)
    return rows[-1][1]


def brim(h, rows, o0, o1, drop, t, col, n=20):
    """Rim along a line round the head: from offset o0 to o1 (function of the azimuth), its outer edge lower by drop."""
    secs = []
    for i in range(n):
        a = 360 * i / n
        p, d = h.sk(a, line(rows, a), o0)
        d = V((d.x, d.y, 0)).normalized()
        q = p + d * (o1(a) if callable(o1) else o1) * h.H - V((0, 0, drop * h.H))
        u = V((0, 0, t * h.H))
        secs.append([p, q, q + u, p + u * 1.6])
    return hoop(h.g, secs, lambda j: (mul(col, .55), mul(col, .85), col, col)[j])


def under_cap(h):
    h.cap(HAIR, rows=SIDE_ROWS, off=.045, vary=.10)
    sideburns(h)


CAP_ROWS = ((0, 27, 0), (40, 25, 0), (80, 14, 0), (120, 4, 0), (180, -2, 0))


def cap(h):
    h.cap(JERKIN, rows=CAP_ROWS, off=.115, vary=.08)
    brim(h, CAP_ROWS, .07, lambda a: .055 + .085 * max(0, math.cos(math.radians(a))) ** 2, .02, .024, LEATHER)
    for a in (0, 90, 180, 270):         # seams up to the button
        h.strand([(a, line(CAP_ROWS, a) + 6, .118), (a, 45, .124), (a, 68, .126), (a, 86, .124)], .016, .012, LEATHER, .8, 1)
    stud(h.g, h.sk(0, 89, .140)[0], (0, 0, 1), .055, LEATHER, .035, 6)


def kettle(h):
    h.cap(STEEL, rows=CAP_ROWS, off=.125, vary=.05)
    brim(h, CAP_ROWS, .08, .20, .085, .022, mul(STEEL, .9))
    band_rows = tuple((a, e + 5, 0) for a, e, _ in CAP_ROWS)
    brim(h, band_rows, .10, .045, .0, .045, IRON)
    for i in range(10):
        a = 36 * i + 18
        p, d = h.sk(a, line(band_rows, a) + 3, .15)
        stud(h.g, p, d, .020, GOLD)
    h.strand([(0, 34, .125), (0, 55, .14), (0, 75, .145), (180, 80, .145), (180, 50, .14), (180, 12, .125)], .030, .03, IRON, .9, 1)


HOOD_ROWS = ((0, 40, 0), (30, 36, 0), (52, 20, 0), (64, -8, 0), (76, -38, 0), (110, -52, 0), (180, -54, 0))


def hood(h):
    h.cap(WOOL, rows=HOOD_ROWS, off=.135, vary=.06)
    brim(h, HOOD_ROWS, .02, .115, .0, .045, LEATHER, 30)
    b, d = h.sk(180, 40, .12)
    L.lock(h.g, [b - d * .05, b + V((0, .10, -.04)), b + V((0, .17, -.16)), b + V((0, .16, -.30))], V((0, 1, .3)), .15, .10, WOOL, .1, .9)
    n = h.base + V((0, -h.base.y, -.075))
    L.arc_shell(h.g, (0, .01), [(n.z + .13, .265, .275), (n.z + .02, .35, .335), (n.z - .13, .50, .42), (n.z - .155, .50, .42)], -180, 180, 14, .04,
                lambda i, j: LEATHER if i == 2 else mul(WOOL, .92 if j % 2 else 1.0))


def heads(K, rig):
    for o, f in (("crop", hair_crop), ("side-part", hair_side_part), ("swept", H.hair_swept), ("shoulder", hair_shoulder)):
        on_head(K, rig, "hairstyle", "human_m_" + o, f, "hair" if o != "swept" else None)
    for o, f in (("boxed", beard), ("full", lambda h: beard(h, 0, .35)), ("long", lambda h: beard(h, 1.0, .2)), ("goatee", goatee)):
        on_head(K, rig, "beard", "human_m_beard_" + o, f, "hair")
    for o, f in (("hood", hood), ("cap", cap), ("kettle", kettle)):
        on_head(K, rig, "headgear", "human_m_" + o, f)
    for o in ("hood", "cap", "kettle"):
        on_head(K, rig, "headgear", "human_m_" + o, under_cap, "hair")


# ---------------------------------------------------------------- outfits (shoulders, bracers and belts included)
def bracer(rig, kind):
    """Left forearm pieces without the forearm itself."""
    el, wr, x = rig.pivot["LeftLowerArm"], rig.pivot["LeftHand"], rig.centre["LeftUpperArm"].x
    z = lambda t: el.z - (el.z - wr.z) * t
    g = Geo()
    if kind == "wraps":
        secs = [(z(.40), .13, .135)]
        for i in range(6):
            t = .42 + i * .085
            r = .160 - .045 * i / 5
            secs += [(z(t), r, r + .008), (z(t + .07), r - .012, r - .002)]
        return limb(g, x, 0, secs + [(z(.93), .08, .10)], lambda i, j: mul(LINEN, .78 if i % 2 == 0 else 1.0), 7)
    base = STEEL if kind == "steel" else LEATHER
    limb(g, x, 0, [(z(.22), .19, .195), (z(.30), .185, .19), (z(.62), .155, .162), (z(.88), .118, .135), (z(.93), .125, .142), (z(.955), .10, .115)], lambda i, j: mul(base, .95 if j % 2 else 1.0), 7)
    s = Surf(g, x, 0)
    for t in (.30, .88):
        band(g, s, [(a, z(t)) for a in range(0, 360, 45)], .05, .016, GOLD if kind == "steel" else DARK, True, step=45)
    if kind == "splints":
        for a in (30, 75, 120, 165, 210, 255, 300, 345):
            band(g, s, [(a, z(.36)), (a, z(.82))], .045, .018, IRON)
    return g


def dressed(K, rig, option, dye, bracers, torso=None, jerkin=False, baldric=False, mantle=False, pouches=True):
    """A tunic outfit from the concept pieces in other dyes."""
    t = H.torso(rig, jerkin, baldric, mantle)
    if torso:
        torso(t)
    K.put("outfit", option, "UpperTorso", recoloured(t, dye))
    K.put("outfit", option, "LowerTorso", recoloured(without(H.pelvis(rig, True, pouches), TROUS), dye))
    K.pair("outfit", option, "UpperArm", recoloured(without(H.arm_upper(rig), SKIN), dye))
    K.pair("outfit", option, "UpperLeg", recoloured(without(H.leg_upper(rig, patch=False), TROUS), dye))
    K.pair("outfit", option, "LowerArm", bracers)


def outfits(K, rig):
    w, n, sh = rig.pivot["UpperTorso"].z, rig.pivot["Head"].z, rig.pivot["LeftUpperArm"].z
    x = rig.centre["LeftUpperArm"].x
    bare_arm = without(H.arm_lower(rig), SKIN)
    # the concept figure
    dressed(K, rig, "trapper", {}, bare_arm, None, True, True, True)
    K.put("outfit", "trapper", "LeftUpperArm", H.pauldron(rig))
    dressed(K, rig, "wayfarer", {H.TUNIC: "#6d6a3e", H.TUNIC2: "#4b4a2a", GOLD: "#b08a4c"}, bracer(rig, "wraps"))

    def quilt(t):
        t.f, t.c = zip(*[(f, c) for f, c in zip(t.f, t.c) if factor(c, SKIN) is None])
        t.f, t.c = list(t.f), list(t.c)
        s = Surf(t)
        for a in range(12, 360, 24):
            band(t, s, [(a, w + .02), (a, w + .5), (a, sh - .06)], .022, .010, mul(H.TUNIC2, 1.0))
        L.arc_shell(t, (0, .035), [(n - .08, .30, .255), (n + .02, .265, .235), (n + .10, .255, .235)], -180, 180, 12, .035, lambda i, j: mul(H.TUNIC, .92 if j % 2 else 1.0))
    dye = {H.TUNIC: "#8c5a3c", H.TUNIC2: "#5e3a26", GOLD: "#8f8a80"}
    dressed(K, rig, "militia", dye, bracer(rig, "splints"), quilt, baldric=True, pouches=False)
    K.pair("outfit", "militia", "UpperArm", recoloured(H.pauldron(rig), {STEEL: LEATHER, GOLD: IRON}))

    # craftsman: apron over the shirt of the body
    s, g = Surf(body_torso(rig, True)), Geo()
    shell(g, s, [w - .04, w + .30, w + .66, w + .98], [-68, -60, -50, -34], [68, 60, 50, 34], [.045, .045, .045, .040], lambda i, j, k: mul(JERKIN, .94 if j % 2 else 1.0), 17, .035)
    band(g, Surf(g), [(a, w + .95) for a in range(-32, 33, 8)], .06, .012, LEATHER)
    for q in (1, -1):
        band(g, s, [(q * 30, w + .94), (q * 42, sh - .02), (q * 56, sh + .10), (q * 90, sh + .14), (q * 130, sh + .02), (q * 160, w + .80), (q * 186, w + .52), (q * 205, w + .20), (q * 215, w - .02)], .07, .022, LEATHER)
        stud(g, *s.at(q * 31, w + .93, .05), .026, GOLD)
    K.put("outfit", "craftsman", "UpperTorso", g)
    hips = H.pelvis(rig, hem=False)
    ap = L.arc_shell(Geo(), (0, 0), [(w + .02, .425, .305), (w - .20, .47, .345), (w - .50, .52, .40), (w - .82, .55, .44)], -62, 62, 7, .035, lambda i, j: mul(JERKIN, .94 if j % 2 else 1.0))
    ap.merge(without(hips, TROUS))
    h0 = V((.44, -.10, w - .12))        # hammer in the belt
    tube(ap, [h0 + V((0, 0, .16)), h0 + V((.03, 0, -.40))], [.022, .026], "#8a6238", 6)
    L.box(ap, h0 + V((0, 0, .17)), (.09, .24, .10), IRON, None, .92)
    K.put("outfit", "craftsman", "LowerTorso", ap)
    shz = rig.pivot["LeftUpperArm"].z
    K.pair("outfit", "craftsman", "UpperArm", limb(Geo(), x, 0, [(shz - .36, .18, .19), (shz - .39, .222, .234), (shz - .46, .228, .24), (shz - .50, .205, .217), (shz - .53, .222, .234), (shz - .575, .21, .22), (shz - .59, .15, .16)],
                                                        lambda i, j: mul(LINEN, .80 if i in (3, 5) else .96)))

    # plate: cuirass, fauld, both pauldrons and bracers
    g = loft(Geo(), [row(w - .06, .425, .315, .285, cf=1.05), row(w + .10, .405, .305, .28, cf=1.05), row(w + .45, .475, .35, .31, cf=1.06), row(w + .80, .60, .425, .37, cf=1.05, mf=.96, sf=.68),
                     row(sh - .04, .625, .385, .385, cf=1.0, sf=.70), row(sh + .11, .53, .27, .325)], lambda i, j: mul(STEEL, (.90, 1.0, .94)[j % 3] * (.92 if i == 0 else 1)))
    s = Surf(g)
    band(g, s, [(a, w + .03) for a in range(0, 360, 20)], .08, .018, IRON, True, edge=GOLD, step=20)
    band(g, s, [(a, sh + .03 - .10 * max(0, math.cos(math.radians(a)))) for a in range(-70, 71, 14)], .06, .018, GOLD)
    for q in (1, -1):
        band(g, s, [(q * 12, w + .12), (q * 26, w + .50), (q * 40, w + .86), (q * 52, sh - .02)], .030, .012, mul(STEEL, .62))
        for z in (.18, .42, .66):
            stud(g, *s.at(q * 78, w + z, .008), .024, GOLD)
    L.arc_shell(g, (0, .035), [(n - .09, .33, .27), (n - .01, .285, .245), (n + .05, .275, .245)], -180, 180, 12, .035, lambda i, j: GOLD if i else mul(STEEL, .9))
    K.put("outfit", "plate", "UpperTorso", g)
    g = Geo()
    for i in range(3):
        z = w + .03 - i * .13
        L.arc_shell(g, (0, 0), [(z, .425 + i * .022, .305 + i * .024), (z - .13, .455 + i * .024, .33 + i * .028), (z - .16, .46 + i * .024, .335 + i * .028)], -180, 180, 16, .035,
                    lambda i, j: GOLD if i else mul(STEEL, .93 if j % 2 else 1.0))
    K.put("outfit", "plate", "LowerTorso", g)
    K.pair("outfit", "plate", "UpperArm", H.pauldron(rig))
    K.pair("outfit", "plate", "LowerArm", bracer(rig, "steel"))


# ---------------------------------------------------------------- legs, shins, feet
def legwear(K, rig):
    hp, kn, an, x = rig.pivot["LeftUpperLeg"], rig.pivot["LeftLowerLeg"], rig.pivot["LeftFoot"], rig.pivot["LeftUpperLeg"].x
    u, z = (lambda t: hp.z - (hp.z - kn.z) * t), (lambda t: kn.z - (kn.z - an.z) * t)
    K.pair("legs", "trousers", "UpperLeg", without(H.leg_upper(rig, skirt=False), TROUS))
    s, g = Surf(H.leg_upper(rig, patch=False, skirt=False), x, 0), Geo()
    shell(g, s, [u(.86), u(.62), u(.34), u(.12)], [-62, -78, -84, -70], [62, 78, 84, 70], [.035, .040, .045, .035], lambda i, j, k: mul(STEEL, .92 if j % 2 else 1.0), 24, .04)
    shell(g, s, [u(1.06), u(.97), u(.86)], -58, 58, [.030, .075, .045], lambda i, j, k: mul(STEEL, .85), 24, .04)
    p = Surf(g, x, 0)
    for t in (.84, .15):
        band(g, p, [(a, u(t)) for a in range(-56, 57, 16)], .045, .012, GOLD)
    band(g, s, [(a, u(.55)) for a in range(70, 291, 20)], .06, .018, LEATHER)
    K.pair("legs", "plate", "UpperLeg", g)

    secs = [(z(.10), .15, .17, 0, .02)]
    for i in range(9):
        t = .12 + i * .093
        r = .188 if t < .5 else .188 - .045 * (t - .5) / .4
        secs += [(z(t), r, r + .02, 0, .02 if t < .6 else .01), (z(t + .08), r - .012, r + .008, 0, .02 if t < .6 else .01)]
    g = limb(Geo(), x, 0, secs + [(z(.95), .11, .13)], lambda i, j: mul(LINEN, .66 if i % 2 == 0 else .86), 7)
    s = Surf(g, x, .015)
    for k in (0, 180):
        band(g, s, [(a * 45 + k, z(.18 + .085 * a)) for a in range(0, 9)], .03, .014, LEATHER, step=22)
    K.pair("shins", "human_m_wraps", "LowerLeg", g)
    half_boot = limb(Geo(), x, 0, [(z(.55), .15, .17, 0, .02), (z(.54), .205, .225, 0, .02), (z(.60), .21, .23, 0, .02), (z(.68), .195, .215, 0, .018), (z(.69), .165, .187, 0, .016), (z(.80), .152, .172, 0, .01), (z(.95), .145, .167), (z(1.03), .13, .15)],
                     lambda i, j: mul(LEATHER, 1.35 if i < 3 else .95 if j % 2 else 1.05), 7)
    under = body_leg_lower(rig, True).merge(half_boot)      # shin plates lie on trousers and half boots
    for option, col in (("human_m_guards", LEATHER), ("human_m_greaves", STEEL)):
        s, g = Surf(under, x, .015), Geo()
        shell(g, s, [z(.90), z(.62), z(.36), z(.14)], [-52, -66, -74, -58], [52, 66, 74, 58], [.050, .050, .060, .070], lambda i, j, k: mul(col, .92 if j % 2 else 1.0), 24, .04)  # noqa: B023
        p = Surf(g, x, .015)
        if col == LEATHER:
            band(g, p, [(0, z(.86)), (0, z(.5)), (0, z(.18))], .075, .020, IRON)
            for t in (.26, .78):
                band(g, s, [(a, z(t)) for a in range(0, 360, 24)], .05, .024, DARK, True, step=24)
        else:
            shell(g, s, [z(.20), z(.04), z(-.10)], [-44, -54, -40], [44, 54, 40], [.095, .125, .080], lambda i, j, k: mul(STEEL, .86), 24, .04)
            for t in (.86, .22):
                band(g, p, [(a, z(t)) for a in range(-48, 49, 16)], .045, .012, GOLD)
            band(g, s, [(a, z(.55)) for a in range(60, 301, 20)], .06, .018, LEATHER)
        K.pair("shins", option, "LowerLeg", g)

    sole = H.boot_foot(an, x, .54, .20, .165, LEATHER, DARK, mul(LEATHER, .8), .40)
    K.pair("footwear", "boots", "LowerLeg", without(H.leg_lower(rig), TROUS))
    K.pair("footwear", "boots", "Foot", sole)
    g = Geo().merge(half_boot)
    band(g, Surf(g, x, 0), [(a, z(.86)) for a in range(0, 360, 45)], .05, .018, DARK, True, step=45)
    K.pair("footwear", "hero_boots", "LowerLeg", g)
    K.pair("footwear", "hero_boots", "Foot", H.boot_foot(an, x, .54, .20, .165, mul(LEATHER, 1.05), DARK, mul(LEATHER, .9), .40))
    g = foot_loft(Geo(), an, x, .40, .185, .152, .36, .015, lambda i, j: mul(LINEN, .62 if i % 2 else .86))
    limb(g, x, 0, [(an.z - .02, .125, .15), (an.z + .05, .14, .165), (an.z + .11, .13, .155), (an.z + .13, .10, .12)], mul(LINEN, .78))
    K.pair("footwear", "foot_wraps", "Foot", g)


OPTIONS = {     # slot -> (default, {option: description}); the ids and defaults of KitManifestHumanM
    "face": ("human_m_plain", {"human_m_plain": "clear skin", "human_m_weathered": "folds on the forehead, at the eyes and beside the nose",
                               "human_m_scarred": "a cut through the left brow and one on the cheek", "human_m_veteran": "broken nose, three cuts on the right cheek, folds"}),
    "hairstyle": ("human_m_crop", {"human_m_crop": "short cropped hair", "human_m_side-part": "side parting", "human_m_swept": "swept back with a short tail",
                                   "human_m_shoulder": "shoulder-length hair"}),
    "beard": ("human_m_beard_boxed", {"human_m_beard_boxed": "short boxed beard", "human_m_beard_full": "full beard", "human_m_beard_long": "long beard",
                                      "human_m_beard_goatee": "goatee and moustache", "none": "nothing"}),
    "headgear": ("none", {"none": "nothing", "human_m_hood": "wool hood with a leather edge", "human_m_cap": "leather cap with a narrow brim",
                          "human_m_kettle": "steel kettle helmet with a wide brim"}),
    "outfit": ("none", {"none": "nothing: the bare chest of the base body", "wayfarer": "wool tunic, belt and pouches, wrist wraps",
                        "militia": "quilted gambeson with standing collar, leather shoulders, splinted bracers",
                        "trapper": "leather jerkin over a slate tunic, fur mantle, steel left pauldron, fur-cuffed bracers",
                        "craftsman": "leather apron over the shirt, rolled sleeves, tool belt with hammer",
                        "plate": "steel cuirass with fauld, pauldrons and bracers, over a shirt"}),
    "legs": ("none", {"none": "nothing: the braies of the base body", "trousers": "wool trousers with knee patches", "plate": "trousers and steel thigh plates"}),
    "shins": ("none", {"none": "nothing", "human_m_wraps": "linen leg wraps with cords", "human_m_guards": "leather shin guards with an iron spine",
                       "human_m_greaves": "steel greaves with a knee plate"}),
    "footwear": ("none", {"none": "nothing", "hero_boots": "half-high leather boots with a rolled cuff", "boots": "laced leather boots with fur cuff", "foot_wraps": "linen foot wraps"}),
}
PRESETS = [
    ("lowpoly_human_m_ranger", "Ranger", "human_m_scarred", "human_m_swept", "human_m_beard_boxed", "none", "trapper", "trousers", "none", "boots", "human_medium", (112, 74, 45)),
    ("lowpoly_human_m_soldier", "Soldier", "human_m_veteran", "human_m_crop", "human_m_beard_goatee", "human_m_kettle", "militia", "trousers", "human_m_guards", "hero_boots", "human_fair", (172, 136, 80)),
    ("lowpoly_human_m_underwear", "Bather", "human_m_plain", "human_m_crop", "human_m_beard_boxed", "none", "none", "none", "none", "none", "human_medium", (112, 74, 45)),
]


def build():
    rig, K = Rig(H.SCALES), Kit()
    body(K, rig)
    faces(K, rig)
    heads(K, rig)
    outfits(K, rig)
    legwear(K, rig)
    return rig, K


def grip(rig, side):
    """Grip attachment in the hand part (studs, Roblox axes): the handle centre inside the curled fingers."""
    wrist = rig.att("LeftHand", "LeftWristRigAttachment") + GRIP * HAND_K
    return [-wrist.x * (1 if side == "Left" else -1), wrist.z, wrist.y]
