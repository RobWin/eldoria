"""Low-poly Human: weathered ranger-warrior (original design)."""
import math

from mathutils import Vector

import lowpoly_lib as L
from lowpoly_body import GRIP, Head, Rig, boot_foot, half, hand, limb, row
from lowpoly_lib import Geo, Surf, ball, band, box, diamonds, fur, loft, mix, mul, prism, ring, shell, stud, torus, tube

V = Vector
DESC = "Faceted low-poly human ranger-warrior on the 15-part R15 rig: slate tunic with gold trim, laced leather jerkin, wolf-fur mantle, steel left pauldron, fur-cuffed bracers and wrapped boots, swept hair and short beard, longsword. Concept draft."
SCALES = {"Head": (.62, .78, .72), "UpperTorso": (.58, .90, .75), "LowerTorso": (.70, 1.0, .75), "UpperArm": (.35, 1.08, .45),
          "LowerArm": (.36, 1.08, .40), "Hand": (.36, 1.3, .42), "UpperLeg": (.55, 1.15, .60), "LowerLeg": (.50, 1.15, .55), "Foot": (.48, 1.0, 1.0)}
SKIN, HAIR, HAIR2 = "#d79a72", "#5a3a22", "#7a5433"
TUNIC, TUNIC2, LINEN = "#3f5a63", "#2f454e", "#cdbf9f"
JERKIN, LEATHER, DARK = "#7b4a27", "#5b3519", "#33231a"
GOLD, STEEL, IRON = "#c99a45", "#aeb6bd", "#5d646b"
FUR = ["#b9b0a0", "#988d7e", "#d3cbbb", "#7d7367"]
TROUS = "#4a4038"


def skull(rig):
    """Bare skull with its ray-cast helpers (lowpoly_body.Head); features, neck and hair are added by the callers."""
    n = rig.pivot["Head"]
    skin = SKIN

    def tint(i, c):
        if i in (6, 7) and c in (2, 3):
            return mix(skin, "#c9704f", .10)
        if i == 7 and c == 1 or i == 8 and c in (1, 2):
            return mul(skin, .88)
        if i <= 1:
            return mul(skin, .84)
        return None

    def warp(p):
        if p.z < .30:   # square jaw
            p.x *= 1.04
        return p
    return Head(n + V((0, 0, .075)), .93, skin, .98, .98, warp, tint, fwd=.03)


def scar(h):
    g = h.g
    # scar over the left brow and cheek, cut into the face
    pts = [h.face(x, z)[0] for x, z in ((.215, .70), (.222, .655), (.225, .61))] , [h.face(x, z)[0] for x, z in ((.225, .445), (.215, .40), (.195, .345), (.18, .30))]
    L.carve(g, [(p, [V((.35, -1, 0))] * len(p), .030, .030) for p in pts], "#9a4a3c")


def neck(g, n, skin=SKIN):
    loft(g, [ring(n + V((0, .06, -.22)), .22, .20, 8), ring(n + V((0, .045, .0)), .195, .185, 8), ring(n + V((0, .02, .16)), .185, .19, 8),
             ring(n + V((0, .0, .30)), .16, .17, 8)], mul(skin, .90))
    tube(g, [n + V((.10, -.10, .19)), n + V((.055, -.15, .02)), n + V((.03, -.07, -.09))], [.05, .045, .04], mul(skin, .96), 5)
    tube(g, [n + V((-.10, -.10, .19)), n + V((-.055, -.15, .02)), n + V((-.03, -.07, -.09))], [.05, .045, .04], mul(skin, .96), 5)


def head(rig):
    h = skull(rig)
    scar(h)
    neck(h.g, rig.pivot["Head"])
    h.eye("#5f93a8", top=.42, h=.032, w=.064, z=.515)
    h.brows(HAIR, z0=.585, z1=.640, z2=.612, t=.022)
    h.nose(w=.060, tip=(-.530, .358), hump=.012)
    h.mouth(z=.205, w=.085)
    h.ear()
    hair_swept(h)
    beard_short(h)
    return h.g


def hair_swept(h):
    g = h.g
    # hair: base plus big swept-back locks and a short tail
    h.cap(mul(HAIR, .85), rows=((0, 33, 0), (30, 31, 0), (52, 17, 0), (75, 3, 0), (110, -18, 0), (150, -34, 0), (180, -38, 0)), off=.085)
    for a, w, c, lift in ((14, .145, HAIR2, .125), (-14, .145, HAIR, .14), (40, .13, HAIR, .12), (-40, .13, HAIR2, .12), (59, .10, HAIR2, .09), (-59, .10, HAIR, .09)):
        s = 1 if a >= 0 else -1
        e0 = 33 - max(0, abs(a) - 30) * .5
        b = 180 - abs(a) * .45
        h.strand([(a, e0 - 3, .0), (a * 1.0, e0 + 5, lift * .42), (a * 1.0, e0 + 15, lift * .80), (a * 1.05, e0 + 30, lift), (a * 1.25, 80 - abs(a) * .5, .085), (s * b, 66 - abs(a) * .3, .08), (s * b, 34, .08), (s * (b + 4), 6, .06)],
                 w, .055, c, .30, .55, .15 * s)
    for s in (1, -1):
        h.strand([(s * 58, 13, .0), (s * 74, 18, .055), (s * 102, 16, .07), (s * 138, 8, .07), (s * 170, 0, .06)], .085, .05, HAIR, .2, .2)
        h.strand([(s * 68, 2, .0), (s * 88, 6, .05), (s * 116, 0, .055), (s * 150, -8, .06), (s * 172, -8, .06)], .075, .045, HAIR2, .2, .2)
        h.strand([(s * 104, -14, .01), (s * 124, -14, .045), (s * 150, -24, .05), (s * 172, -30, .05)], .07, .045, HAIR, .2)
    h.strand([(24, 36, .03), (40, 27, .10), (54, 12, .09), (60, -4, .05), (59, -14, .03)], .032, .03, HAIR2, 0, .2)
    b = h.sk(180, 4, .09)[0]
    torus(g, b, V((0, 1, -.35)), .075, .028, LEATHER, 8)
    for x, l in ((-.05, .30), (.05, .33), (0, .40)):
        L.lock(g, [b, b + V((x, .10, -.03)), b + V((x * 1.5, .13, -.2)), b + V((x * 1.2, .08, -l))], V((x * 4, 1, 0)), .065, .055, HAIR if x else HAIR2, 0)


def beard_short(h):
    g = h.g
    # short full beard: jagged volumes along the jaw, chin tuft and moustache
    for s in (1, -1):
        P = lambda x, y, z: h.P(s * x, y, z)
        rs = [[P(.325, -.04, .47), P(.35, -.05, .46), P(.345, .05, .46), P(.31, .05, .45)],
              [P(.29, -.13, .32), P(.345, -.13, .30), P(.345, .03, .25), P(.29, .04, .24)],
              [P(.235, -.235, .225), P(.285, -.225, .15), P(.255, -.06, .055), P(.20, -.05, .10)],
              [P(.13, -.355, .165), P(.175, -.345, .06), P(.165, -.21, -.045), P(.12, -.18, .02)],
              [P(-.01, -.37, .150), P(-.01, -.435, .05), P(-.01, -.335, -.085), P(-.01, -.24, .0)]]
        loft(g, rs, lambda i, j: mul((HAIR, HAIR2, HAIR, HAIR2)[i], (1.12, .9, .7, .8)[j]))
        for q, (x, y, z, d) in enumerate(((.03, -.40, .03, .10), (.10, -.375, .02, .085), (.165, -.29, .02, .075), (.225, -.19, .08, .07), (.28, -.09, .17, .06))):
            L.lock(g, [P(x, y, z + .08), P(x * 1.02, y - .035, z), P(x * .9, y + .01, z - d)], V((s * x * 3, -1, -.2)), .055, .04, HAIR2 if q % 2 else HAIR, 0)
        L.lock(g, [h.face(.0, .285, .02)[0], h.face(s * .055, .268, .045)[0], h.face(s * .115, .225, .035)[0], h.face(s * .145, .155, .02)[0]], V((0, -1, 0)), .032, .035, HAIR2, .1, .8)
    L.lock(g, [h.face(0, .165, .0)[0], h.face(0, .12, .035)[0], h.P(0, -.43, .02)], V((0, -1, 0)), .045, .03, HAIR2, .4)


def torso(rig, jerkin=True, baldric=True, mantle=True):
    w, n, sh = rig.pivot["UpperTorso"].z, rig.pivot["Head"].z, rig.pivot["LeftUpperArm"].z
    g = Geo()
    base = Geo()
    loft(base, [row(w - .10, .385, .27, .25), row(w + .20, .395, .28, .255), row(w + .60, .50, .345, .31, cf=.96),
                row(w + .92, .60, .40, .36, cf=.90, mf=1.0, sf=.70), row(sh - .06, .615, .355, .37, cf=.90, mf=1.0, sf=.72), row(sh + .10, .54, .25, .32),
                row(n - .05, .31, .185, .25, y=.03), row(n + .035, .235, .16, .20, y=.045)], TUNIC)
    s = Surf(base)
    g.merge(base)
    # skin V and embroidered collar
    shell(g, s, [w + .98, sh - .02, sh + .12, n], [-2, -13, -19, -26], [2, 13, 19, 26], [.022, .022, .020, .018], mul(SKIN, .97), 14, .03)
    col_path = [(-160, n - .035), (-100, n - .035), (-48, n - .03), (-27, sh + .13), (0, w + .93), (27, sh + .13), (48, n - .03), (100, n - .035), (160, n - .035)]
    band(g, s, col_path[1:5], .085, .022, TUNIC2, edge=GOLD, step=9)
    band(g, s, col_path[4:8], .085, .022, TUNIC2, edge=GOLD, step=9)
    band(g, s, [(100, n - .035), (180, n - .035), (260, n - .035)], .085, .022, TUNIC2, edge=GOLD)
    for p in (col_path[2:5], col_path[4:7]):
        diamonds(g, s, p, .042, .062, GOLD, .026)
    if jerkin:
        # leather jerkin, open at the front, with lacing
        jz = [w - .02, w + .28, w + .62, w + .95, lambda a: sh + .02 - .10 * max(0, math.cos(math.radians(a))) , lambda a: sh + .13]
        f0 = [10, 11, 13, 20, 33, 44]

        def jc(i, j, n_):
            k = min(j, n_ - 1 - j)
            return mul(JERKIN, .92 + .16 * L.rnd(k, i, 5))
        shell(g, s, jz, f0, [360 - a for a in f0], [.05, .05, .055, .055, .05, .045], jc, 14, .05)
        js = Surf(g)
        for sg in (1, -1):
            band(g, js, [(sg * 12, w + .02), (sg * 13, w + .30), (sg * 15, w + .62), (sg * 22, w + .95), (sg * 35, sh - .06)], .05, .012, LEATHER)
            for z in (.20, .36, .52, .68):
                stud(g, *s.at(sg * 13.5, w + z, .055), .018, GOLD)
        for i, z in enumerate((.20, .36, .52)):
            for sg in (1, -1):
                a, b = s.at(sg * 13, w + z, .05)[0], s.at(-sg * 13, w + z + .16, .05)[0]
                tube(g, [a, (a + b) / 2 + V((0, -.012 - .006 * sg, 0)), b], [.012] * 3, LINEN, 4)
        band(g, js, [(a, w + .10) for a in range(14, 347, 12)], .05, .014, LEATHER, edge=GOLD)
        for sg in (1, -1):
            band(g, js, [(sg * 58, w + .12), (sg * 52, w + .55), (sg * 50, w + .95), (sg * 58, sh - .02)], .03, .012, LEATHER)
    if baldric:
        # baldric over the right shoulder to the left hip
        js = Surf(g)
        front = [(-58, sh + .12), (-40, sh - .02), (-18, w + .85), (8, w + .55), (34, w + .28), (62, w + .06)]
        band(g, js, front, .11, .026, LEATHER)
        band(g, js, [(62, w + .06), (100, w + .16), (150, w + .55), (190, w + .92), (222, sh), (250, sh + .12)], .11, .026, LEATHER)
        band(g, js, [(-22, w + .90), (-14, w + .80)], .15, .045, STEEL, edge=mul(STEEL, .6))
    if mantle:
        # fur mantle over the shoulders and back
        ss = Surf(g)
        for lvl, (zz, dn, nn) in enumerate(((sh + .06, .34, 15), (n - .03, .26, 13))):
            fur(g, ss, zz, FUR, nn, dn, .06, .08, .06, 44, 316, seed=lvl + 3, off=.01, tilt=lambda a, l=lvl: -.05 * abs(math.cos(math.radians(a))) * (1 - l))
        # clasp chain across the chest
        for sg in (1, -1):
            p, d = ss.at(sg * 41, sh + .02, .05)
            L.loft(g, [ring(p - V((0, .0, 0)), .07, .07, 6, 0, (1, 0, 0), (0, 0, 1)), ring(p + V((0, -.05, 0)), .05, .05, 6, 0, (1, 0, 0), (0, 0, 1))], GOLD)
    return g


def pelvis(rig, hem=True, pouches=True):
    c = rig.centre["LowerTorso"]
    w = rig.pivot["UpperTorso"].z
    hz = rig.pivot["LeftUpperLeg"].z
    g = Geo()
    loft(g, [row(hz - .22, .20, .16, .17), row(hz - .12, .36, .24, .25), row(hz + .02, .425, .285, .29), row(w - .05, .41, .285, .27), row(w + .05, .37, .25, .235)], TROUS)
    if hem:
        # tunic hem: flared short skirt, longer panels at front and back
        P = [(w + .02, .43, .30), (w - .16, .46, .325), (w - .36, .495, .365), (w - .60, .53, .40)]
        for a0, a1 in ((-40, 40), (140, 220)):
            L.arc_shell(g, (0, 0), P + [(w - .92, .56, .43)], a0, a1, 5, .035, lambda i, j: mul(TUNIC, (1.05, .93, 1.0, .93, 1.05)[j % 5]))
            L.arc_shell(g, (0, 0), [(w - .80, .565, .435), (w - .925, .578, .447)], a0, a1, 10, .04, lambda i, j: (GOLD, TUNIC2)[j % 2])
        L.arc_shell(g, (0, 0), P[:3], 25, 155, 6, .035, lambda i, j: mul(TUNIC, .9 + .12 * (j % 2)))
        L.arc_shell(g, (0, 0), P[:3], 205, 335, 6, .035, lambda i, j: mul(TUNIC, .9 + .12 * (j % 2)))
    # belt, buckle, hanging end, pouches
    s = Surf(g)
    band(g, s, [(a, w - .04) for a in range(0, 360, 20)], .15, .04, LEATHER, True, edge=DARK, step=20)
    p, _ = s.at(0, w - .04, .052)
    X, Z = V((1, 0, 0)), V((0, 0, 1))
    for q, sz in (((-.105, 0), (.035, .05, .22)), ((.105, 0), (.035, .05, .22)), ((0, .095), (.21, .05, .035)), ((0, -.095), (.21, .05, .035)), ((.03, 0), (.14, .035, .024))):
        box(g, p + X * q[0] + Z * q[1] + V((0, -.012, 0)), sz, STEEL if sz[0] != .14 else GOLD)
    L.band(g, s, [(16, w - .06), (22, w - .22), (21, w - .50)], .085, .03, LEATHER, edge=DARK)
    ss = Surf(g)
    for a, z, sx, sz in ((-46, w - .20, .20, .22), (-78, w - .19, .17, .19), (118, w - .20, .22, .24)) if pouches else ():
        q, _ = ss.at(a, z, .05)
        m = __import__("mathutils").Matrix.Rotation(math.radians(a), 3, "Z")
        box(g, q, (sx, .11, sz), JERKIN, m, .92)
        box(g, q + m @ V((0, -.018, sz * .24)), (sx * 1.06, .115, sz * .55), LEATHER, m, .96)
        stud(g, q + m @ V((0, -.075, sz * .02)), m @ V((0, -1, 0)), .022, GOLD)
    return g


def arm_upper(rig, left=True):
    sh, el, x = rig.pivot["LeftUpperArm"], rig.pivot["LeftLowerArm"], rig.centre["LeftUpperArm"].x
    g = Geo()
    limb(g, x, 0, [(sh.z + .125, .10, .13, -.12, .02), (sh.z + .085, .20, .22, -.055, .01), (sh.z - .06, .245, .255), (sh.z - .28, .23, .235), (sh.z - .53, .275, .275), (sh.z - .55, .20, .20)], TUNIC)
    s = Surf(g, x, 0)
    band(g, s, [(a, sh.z - .465) for a in range(0, 360, 30)], .10, .016, TUNIC2, True, edge=GOLD, step=30)
    diamonds(g, s, [(a, sh.z - .465) for a in range(0, 360, 30)], .05, .085, GOLD, .018, True)
    # rolled linen sleeve and elbow
    limb(g, x, 0, [(sh.z - .45, .17, .17), (sh.z - .60, .20, .20), (el.z + .12, .185, .185), (el.z + .08, .15, .15)], LINEN)
    limb(g, x, 0, [(sh.z - .5, .14, .15), (el.z + .10, .14, .145), (el.z, .135, .14)], SKIN)
    ball(g, (x, 0, el.z), (.138, .143, .135), SKIN, 7)
    return g


def pauldron(rig, STEEL=STEEL, GOLD=GOLD):
    """Pauldron for the left shoulder: three overlapping lames with a raised ridge."""
    sh, x = rig.pivot["LeftUpperArm"], rig.centre["LeftUpperArm"].x
    g = Geo()
    c = V((x - .07, 0, sh.z - .13))
    R = (.325, .305, .285)
    L.lame(g, c, R, -52, -22, mul(STEEL, .72), trim=GOLD)
    L.lame(g, c, tuple(q * 1.10 for q in R), -24, 8, mul(STEEL, .85), trim=GOLD)
    L.lame(g, c, tuple(q * 1.20 for q in R), 4, 84, mul(STEEL, .95), trim=GOLD)
    for a in (10, 50, 130, 170):
        an = math.radians(a)
        d = V((math.sin(an), -math.cos(an), .18)).normalized()
        stud(g, c + V((d.x * R[0], d.y * R[1], d.z * R[2])) * 1.27, d, .024, GOLD)
    return g


def arm_lower(rig, cuff=True):
    el, wr, x = rig.pivot["LeftLowerArm"], rig.pivot["LeftHand"], rig.centre["LeftUpperArm"].x
    g = Geo()
    ln = el.z - wr.z
    z = lambda t: el.z - ln * t
    ball(g, (x, 0, el.z), (.134, .139, .13), SKIN, 7)
    limb(g, x, 0, [(z(-.02), .125, .13), (z(.16), .15, .16), (z(.34), .15, .155), (z(.62), .125, .13), (z(.86), .092, .108), (z(1.0), .078, .10), (z(1.05), .06, .08)], SKIN)
    ball(g, (x, 0, wr.z), (.076, .098, .07), SKIN, 8)
    # leather bracer: flared shell, wraps, fur cuff
    limb(g, x, 0, [(z(.22), .19, .195), (z(.30), .185, .19), (z(.62), .155, .162), (z(.88), .118, .135), (z(.93), .125, .142), (z(.955), .10, .115)], lambda i, j: mul(JERKIN, (.9, 1.05, .95)[j % 3]), 7)
    s = Surf(g, x, 0)
    for t0, t1 in ((.46, .58), (.62, .74)):
        band(g, s, [(a, z(t0 if (a // 45) % 2 else t1)) for a in range(0, 360, 45)], .04, .018, LEATHER, True, edge=DARK, step=45)
    band(g, s, [(a, z(.89)) for a in range(0, 360, 45)], .055, .016, GOLD, True, step=45)
    if cuff:
        fur(g, s, z(.27), FUR, 11, .19, .10, .05, .075, seed=8)
    return g


def leg_upper(rig, patch=True, skirt=True):
    hp, kn, x = rig.pivot["LeftUpperLeg"], rig.pivot["LeftLowerLeg"], rig.pivot["LeftUpperLeg"].x
    g = Geo()
    ln = hp.z - kn.z
    z = lambda t: hp.z - ln * t
    limb(g, x, 0, [(z(-.12), .12, .14, -.02, 0), (z(-.03), .22, .25, -.01, 0), (z(.18), .275, .295), (z(.45), .26, .285, .0, -.01), (z(.75), .205, .225), (z(.95), .175, .19), (z(1.02), .165, .18)], TROUS, 7)
    ball(g, (x, 0, kn.z), (.17, .185, .17), TROUS, 7)
    if patch:
        # knee patch
        s = Surf(g, x, 0)
        shell(g, s, [z(1.04), z(.92), z(.78)], -52, 52, [.02, .045, .02], JERKIN, 26, .03)
    if skirt:
        # side skirt panel moves with the thigh
        P = [(hp.z + .05, .285, .335), (hp.z - .20, .32, .375), (hp.z - .46, .345, .40)]
        L.arc_shell(g, (x - .02, 0), P, 2, 178, 7, .035, lambda i, j: mul(TUNIC, (1.06, .92)[j % 2]))
        L.arc_shell(g, (x - .02, 0), [(hp.z - .37, .35, .405), (hp.z - .475, .36, .415)], 2, 178, 14, .045, lambda i, j: (GOLD, TUNIC2)[j % 2])
    return g


def leg_lower(rig, laces=True, cuff=True):
    kn, an, x = rig.pivot["LeftLowerLeg"], rig.pivot["LeftFoot"], rig.pivot["LeftUpperLeg"].x
    g = Geo()
    ln = kn.z - an.z
    z = lambda t: kn.z - ln * t
    ball(g, (x, 0, kn.z), (.164, .18, .165), TROUS, 7)
    limb(g, x, 0, [(z(0), .16, .175), (z(.2), .17, .19, 0, .02), (z(.3), .16, .18, 0, .02)], TROUS)
    limb(g, x, 0, [(z(.22), .215, .235, 0, .02), (z(.30), .215, .235, 0, .025), (z(.48), .205, .23, 0, .035), (z(.75), .155, .175, 0, .015), (z(.95), .142, .165), (z(1.03), .13, .15)], lambda i, j: mul(LEATHER, (1.05, .92, 1.15)[j % 3]), 7)
    s = Surf(g, x, .015)
    for k in (0, 1) if laces else ():
        band(g, s, [(a * 45 + k * 180, z(.40 + .06 * a)) for a in range(0, 9)], .042, .02, LINEN, step=22, edge=mul(LINEN, .7))
        band(g, s, [(-a * 45 + k * 180, z(.40 + .06 * a)) for a in range(0, 9)], .042, .024, LINEN, step=22, edge=mul(LINEN, .7))
    if cuff:
        fur(g, s, z(.27), FUR, 13, .25, .11, .06, .09, seed=4)
    return g


def sword():
    """Longsword, grip centre at the origin, blade along +Z, edges along X."""
    g = Geo()
    B = [(.20, .088), (.55, .082), (1.55, .070), (2.05, .052)]

    def sec(z, w, t):
        return [V((-w, 0, z)), V((-w * .42, -t, z)), V((0, -t * .55, z)), V((w * .42, -t, z)), V((w, 0, z)), V((w * .42, t, z)), V((0, t * .55, z)), V((-w * .42, t, z))]
    pal = (.78, 1.12, .92, 1.2, .8, 1.05, .9, 1.15)
    loft(g, [sec(z, w, .022) for z, w in B] + [[V((0, 0, 2.30))]], lambda i, j: mul("#b9c2ca", pal[j]))
    # guard with flared ends, wrapped grip, faceted pommel
    loft(g, [[V((x, -t, z0)), V((x, t, z0)), V((x, t, z1)), V((x, -t, z1))] for x, t, z0, z1 in
             ((-.36, .05, .165, .275), (-.29, .034, .165, .235), (-.07, .05, .135, .225), (.07, .05, .135, .225), (.29, .034, .165, .235), (.36, .05, .165, .275))], lambda i, j: mul(GOLD, .8 + .1 * (i % 3)))
    for i in range(7):
        z = -.20 + i * .05
        loft(g, [ring((0, 0, z), .036, .045, 6), ring((0, 0, z + .025), .044, .053, 6), ring((0, 0, z + .05), .036, .045, 6)], LEATHER if i % 2 else JERKIN)
    loft(g, [ring((0, 0, -.19), .04, .04, 6), ring((0, 0, -.25), .085, .07, 6), ring((0, 0, -.32), .085, .07, 6), ring((0, 0, -.37), .035, .03, 6)], GOLD)
    return g


def build():
    rig = Rig(SCALES)
    P = {"Head": head(rig), "UpperTorso": torso(rig), "LowerTorso": pelvis(rig)}
    M = {"UpperArm": arm_upper(rig), "LowerArm": arm_lower(rig), "UpperLeg": leg_upper(rig), "LowerLeg": leg_lower(rig),
         "Foot": boot_foot(rig.pivot["LeftFoot"], rig.pivot["LeftFoot"].x, .54, .20, .165, LEATHER, DARK, mul(LEATHER, .8), .40)}
    for k, g in M.items():
        P["Left" + k], P["Right" + k] = g, g.mirrored()
    P["LeftUpperArm"].merge(pauldron(rig))
    K = .92
    wr = V((rig.centre["LeftUpperArm"].x, 0, rig.pivot["LeftHand"].z))
    nail = mul(SKIN, 1.18)
    P["LeftHand"] = hand(wr, K, SKIN, "relaxed", nail)
    P["RightHand"] = hand(wr, K, SKIN, "grip", nail).mirrored()
    return dict(rig=rig, parts=P, k=K, wrist=wr,
                weapons=[dict(name="Weapon_RangerLongsword", geo=sword(), hand="RightHand", tilt=8)],
                stance={"LeftUpperArm": (6, -13, 0), "LeftLowerArm": (-20, 0, 0), "LeftHand": (0, 6, 0),
                        "RightUpperArm": (4, -17, 0), "RightLowerArm": (-14, 0, 38), "RightHand": (58, 0, 0),
                        "LeftUpperLeg": (-3, -6, 4), "RightUpperLeg": (2, -6, 8), "LeftFoot": (2, 6, 0), "RightFoot": (-2, 6, 0), "Head": (0, 0, 6)})
