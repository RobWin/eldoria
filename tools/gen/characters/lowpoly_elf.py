"""Low-poly Elf: woodland warden in leaves, hood and cloak (original design)."""
import math

from mathutils import Matrix, Vector

import lowpoly_lib as L
from lowpoly_body import Head, Rig, boot_foot, hand, limb, row
from lowpoly_lib import Geo, Surf, ball, band, fur, leaf, loft, mix, mul, prism, ring, shell, stud, torus, tube

V = Vector
DESC = "Faceted low-poly elf woodland warden on the 15-part R15 rig: slim build, long pointed ears, pale braided hair with a leaf circlet, tunic and skirt of overlapping leaves, lowered hood and leaf-hemmed cloak, vine straps, quiver, soft boots, carved recurve bow. Concept draft."
SCALES = {"Head": (.55, .75, .66), "UpperTorso": (.50, .90, .62), "LowerTorso": (.60, 1.0, .62), "UpperArm": (.30, 1.08, .36),
          "LowerArm": (.30, 1.14, .34), "Hand": (.30, 1.3, .38), "UpperLeg": (.46, 1.26, .50), "LowerLeg": (.42, 1.28, .46), "Foot": (.42, 1.0, 1.0)}
SKIN, HAIR, HAIR2 = "#e3b795", "#d9c489", "#c2a866"
MOSS, FERN, PINE, OLIVE = "#526339", "#728247", "#34493a", "#7f7c40"
AUTUMN = "#a8763a"
BARK, BARK2, CREAM = "#5a4430", "#3e2f22", "#cdbd92"
GOLD, WOOD = "#c8a552", "#7a5531"
LEAVES = [MOSS, FERN, "#5f7340", OLIVE, "#475a36"]


def lc(i, k=0):
    return LEAVES[int(L.rnd(i, k, 3) * 97) % 5]


def head(rig):
    n = rig.pivot["Head"]

    def warp(p):
        if p.z < .34:
            p.x *= 1 - .30 * (.34 - p.z) / .34
        if .38 < p.z < .50 and p.x > .2:
            p.x *= 1.02
        return p

    def tint(i, c):
        if i in (7, 8) and c in (1, 2):
            return mul(SKIN, .84)
        if i == 6 and c in (2, 3):
            return mix(SKIN, "#d58a68", .20)
        if i <= 1:
            return mul(SKIN, .86)
        return None
    h = Head(n + V((0, 0, .085)), .90, SKIN, .92, .95, warp, tint, fwd=.025)
    g = h.g
    loft(g, [ring(n + V((0, .05, -.20)), .17, .16, 8), ring(n + V((0, .04, .0)), .145, .145, 8), ring(n + V((0, .02, .17)), .14, .15, 8), ring(n + V((0, .0, .30)), .13, .14, 8)], mul(SKIN, .90))
    h.eye("#5f9a4a", x=.160, z=.515, w=.066, h=.033, tilt=13, irisr=.034, lid="#4a3420", top=.48, lidh=.017)
    h.brows("#a98a4c", x0=.050, x1=.300, z0=.604, z1=.640, z2=.636, t=.013, out=.022)
    h.nose(w=.046, tip=(-.535, .365), bridge=.024, hump=0)
    h.mouth(z=.210, w=.072, col=mix(SKIN, "#a04f45", .42), drop=-.003, full=1.05)
    h.ear("point", L_=.40, z=.47)
    # long smooth hair, parted in the middle, drawn behind the ears
    rows = ((0, 40, 0), (28, 36, 0), (52, 20, 0), (75, 4, 0), (110, -20, 0), (150, -40, 0), (180, -44, 0))
    h.cap(mul(HAIR, .85), rows=rows, off=.06)
    for s in (1, -1):
        for a, e, w, c in ((8, 40, .11, HAIR), (32, 32, .11, HAIR2), (54, 16, .10, HAIR)):
            h.strand([(s * a, e - 3, .0), (s * (a + 8), e + 8, .065), (s * (a + 26), e + 12, .085), (s * (a + 58), e + 4, .085), (s * (178 - a * .7), e - 14, .08), (s * (178 - a * .55), -26, .075)],
                     w, .042, c, .35, .75, .12 * s, None)
        h.strand([(s * 80, 12, .02), (s * 98, 12, .065), (s * 124, 2, .075), (s * 150, -14, .075), (s * 160, -34, .07)], .085, .045, HAIR2, .6, .3)
    for s in (1, -1):   # locks falling from the middle parting over the temples
        h.strand([(s * 3, 56, .05), (s * 14, 47, .10), (s * 34, 32, .10), (s * 54, 14, .075), (s * 66, -4, .06), (s * 72, -20, .05)], .075, .035, HAIR, .15, .45, .1 * s, HAIR2)
    b = h.sk(180, -20, .06)[0]
    for i, x in enumerate((-.22, -.13, -.045, .045, .13, .22)):
        l = (.62, .84, .98, .95, .86, .60)[i]
        y = -.03 if abs(x) > .2 else 0
        L.lock(g, [b + V((x * .8, y - .08, .20)), b + V((x, y + .0, .0)), b + V((x * 1.15, y + .08, -l * .35)), b + V((x * 1.2, y + .10, -l * .7)), b + V((x * .95, y + .06, -l))],
               V((x * 2.2, 1, 0)), .092, .06, (HAIR, HAIR2)[i % 2], 0, .8, .1)
    # braids in front of the ears
    for s in (1, -1):
        p = h.sk(s * 58, 12, .055)[0]
        q = h.P(s * .345, -.15, .30)
        L.braid(g, [p, h.sk(s * 64, -4, .06)[0], q + V((s * .02, 0, 0)), n + V((s * .285, -.20, -.05)), n + V((s * .275, -.30, -.36))], V((s * .6, -1, 0)), .058, HAIR, HAIR2, GOLD)
    # leaf circlet
    pts = [(a, 27 + 5 * math.cos(math.radians(a * 2))) for a in range(-100, 101, 14)]
    tube(g, [h.sk(a, e, .085 if abs(a) > 30 else .055)[0] for a, e in pts], [.012] * len(pts), GOLD, 5)
    for a, s, d in ((0, .15, (0, 0, 1)), (0, .10, (0, 0, -1)), (15, .12, (.55, 0, .8)), (-15, .12, (-.55, 0, .8)), (34, .11, (.8, .3, .5)), (-34, .11, (-.8, .3, .5)), (56, .10, (.5, .8, .35)), (-56, .10, (-.5, .8, .35))):
        p, nr = h.sk(a, 31, .075)
        leaf(g, p, d, nr, s, s * .5, FERN if a else GOLD, None, .01, .012)
    p, nr = h.sk(0, 30, .075)
    stud(g, p, nr, .026, "#7fc4a0", .03, 6)
    return g


def torso(rig):
    w, n, sh = rig.pivot["UpperTorso"].z, rig.pivot["Head"].z, rig.pivot["LeftUpperArm"].z
    g, base = Geo(), Geo()
    loft(base, [row(w - .10, .325, .215, .20), row(w + .20, .33, .225, .205), row(w + .60, .41, .28, .25), row(w + .95, .475, .315, .285, cf=.94), row(sh - .05, .485, .285, .295, cf=.94),
                row(sh + .10, .42, .20, .25), row(n - .04, .23, .145, .19, y=.025), row(n + .03, .185, .13, .155, y=.035)], PINE)
    g.merge(base)
    s = Surf(base)
    # layered leaves: rows from the waist to the breast
    for r, (z, a_n, ln, wd) in enumerate(((w + .30, 13, .40, .235), (w + .56, 13, .40, .25), (w + .82, 13, .40, .26), (w + 1.06, 12, .38, .26))):
        for i in range(a_n):
            a = 360 * (i + .5 * (r % 2)) / a_n
            aa = (a + 180) % 360 - 180
            if r == 3 and abs(aa) < 26:
                continue
            p, _ = s.at(a, z, .018 + .006 * r)
            q, _ = s.at(a, z - ln * .75, .040)
            d = V((p.x, p.y * 1.5, 0)).normalized()
            leaf(g, p, q - p, d, ln * (.92 + .16 * L.rnd(i, r)), wd, lc(i, r), mul(lc(i, r), 1.35) if abs(aa) < 100 else None, .02)
    ss = Surf(g)
    # collar of upright and falling leaves
    for i, a in enumerate((-52, -30, 30, 52)):
        p, _ = s.at(a, sh + .10, .03)
        leaf(g, p, V((-a * .002, -.25, -1)), V((math.sin(math.radians(a)), -math.cos(math.radians(a)), .5)), .34, .22, lc(i, 7), GOLD, .03)
    # vine strap across the chest, with a carved leaf clasp
    js = Surf(g)
    front = [(-52, sh + .10), (-32, sh - .06), (-8, w + .84), (18, w + .52), (46, w + .20), (62, w + .06)]
    back = [(62, w + .06), (105, w + .22), (150, w + .60), (190, w + .94), (222, sh), (308 - 360 + 360, sh + .10)]
    band(g, js, front, .075, .026, BARK, edge=BARK2)
    band(g, js, back, .075, .026, BARK, edge=BARK2)
    # lowered hood: thick folded cowl round the neck, pouch at the back
    c = V((0, .035, 0))

    def cowl(z0, r0, rh, dip, col, drop):
        rs = []
        N = 14
        for i in range(N + 1):
            a = math.radians(-168 + 336 * i / N + 180)
            f = -math.cos(a)            # 1 at the front... the opening faces the front
            k = .5 - .5 * math.cos(a)   # 0 front, 1 back
            R = r0 * (1 + .10 * k)
            zz = z0 + dip * k - drop * (1 - k) ** 2
            d = V((math.sin(a), -math.cos(a) * .95, 0))
            t = rh * (.55 + .75 * k)
            p = c + d * R + V((0, 0, zz))
            rs.append([p - d * t * .5 + V((0, 0, -t * .3)), p - d * t * .55 + V((0, 0, t * .8)), p + d * t * .15 + V((0, 0, t * 1.15)), p + d * t * .85 + V((0, 0, t * .35)), p + d * t * .75 + V((0, 0, -t * .7))])
        return loft(g, rs, lambda i, j: mul(col, (.62, 1.1, 1.0, .85, .7)[j % 5] * (1 + .10 * ((i % 2) - .5))))
    cowl(n - .09, .33, .13, .03, "#7a8a50", .11)
    cowl(n - .18, .40, .13, .0, "#66763f", .15)
    # hood pouch
    loft(g, [ring((0, .30, n + .03), .19, .10, 8), ring((0, .37, n - .10), .27, .13, 8), ring((0, .385, n - .30), .22, .12, 8), ring((0, .36, n - .46), .11, .08, 8), [V((0, .34, n - .60))]], lambda i, j: mul(MOSS, .8 + .3 * L.rnd(i, j)))
    # cloak: facets fan out, hem ends in leaf points
    rows = [(n - .20, .40, .27, .03), (sh - .12, .57, .33, .03), (w + .60, .60, .38, .04), (w + .05, .63, .44, .06), (w - .60, .68, .50, .08), (w - 1.25, .74, .57, .10)]
    hem = lambda k, m: (0, .16, .02, .20)[k % 4]
    L.arc_shell(g, (0, 0), rows, 98, 262, 12, .03, lambda i, j: mul(mix(MOSS, PINE, .25 + .12 * i), (1.12, .84, 1.0, .9)[j % 4] * (1 + .05 * (i % 2))), hem)
    L.arc_shell(g, (0, 0), [(sh + .13, .40, .28, .03), (sh - .10, .62, .36, .03), (sh - .42, .66, .40, .03)], 84, 276, 12, .03, lambda i, j: mul(FERN, (1.0, .82, .92)[j % 3]), lambda k, m: (0, .13)[k % 2])
    for i, a in enumerate(range(108, 253, 18)):
        r = math.radians(a)
        d = V((math.sin(r), -math.cos(r), 0))
        p = V((d.x * .745, d.y * .575 + .10, w - 1.05))
        leaf(g, p, V((d.x * .12, d.y * .12, -1)), d, .42, .24, (AUTUMN, OLIVE, FERN)[i % 3], GOLD, .03)
    # brooches
    for sg in (1, -1):
        p, _ = js.at(sg * 50, sh + .02, .06)
        leaf(g, p + V((0, -.02, .07)), V((sg * .35, -.1, -1)), V((sg * .5, -1, .2)), .20, .13, GOLD, None, .01)
        stud(g, p + V((0, -.03, .05)), V((sg * .4, -1, .1)), .028, "#7fc4a0", .03, 6)
    # quiver on the back over the cloak, slanted to the right shoulder
    m = Matrix.Translation(V((-.02, .56, w + .72))) @ Matrix.Rotation(math.radians(-24), 4, "Y") @ Matrix.Rotation(math.radians(4), 4, "X")
    q = Geo()
    loft(q, [ring((0, 0, z), r, r * .8, 7) for z, r in ((-.62, .07), (-.58, .10), (-.1, .125), (.42, .145), (.46, .155), (.52, .155), (.53, .12))], lambda i, j: (BARK2, BARK, BARK, GOLD, GOLD, BARK2)[i % 6] if j % 2 else mul((BARK2, BARK, BARK, GOLD, GOLD, BARK2)[i % 6], .85))
    for i, a in enumerate((90, 60, 120)):
        r = math.radians(a)
        leaf(q, V((math.cos(r) * .12, .11, .40)), V((math.cos(r) * .4, .05, -1)), V((math.cos(r) * .3, 1, 0)), .42, .17, lc(i, 9), GOLD, .02)
    for i, (x, y) in enumerate(((-.06, -.03), (.05, -.04), (.0, .04), (.07, .03), (-.07, .04))):
        t = .24 + .05 * (i % 3)
        tube(q, [(x, y, .40), (x * 1.3, y * 1.3, .52 + t)], [.012, .012], CREAM, 4)
        for k in range(3):
            an = 2 * math.pi * k / 3 + i
            d = V((math.cos(an), math.sin(an), 0))
            o = V((x * 1.3, y * 1.3, 0))
            sd = V((-d.y, d.x, 0)) * .004
            z0, z1 = .52 + t - .20, .52 + t
            prism(q, [o + V((0, 0, z0)) - sd, o + d * .045 + V((0, 0, z0 + .05)) - sd, o + d * .05 + V((0, 0, z1)) - sd, o + V((0, 0, z1 - .02)) - sd], sd * 2, (AUTUMN, CREAM)[i % 2])
    g.merge(q, m)
    return g


def pelvis(rig):
    hz, w = rig.pivot["LeftUpperLeg"].z, rig.pivot["UpperTorso"].z
    g = Geo()
    loft(g, [row(hz - .20, .17, .13, .15), row(hz - .10, .32, .20, .215), row(hz + .04, .365, .235, .245), row(w - .05, .345, .23, .22), row(w + .05, .31, .20, .19)], BARK2)
    s = Surf(g)
    # long leaf panels front and back over a short leaf row
    P = [(w, .36, .245), (w - .30, .385, .275), (w - .52, .40, .295)]
    L.arc_shell(g, (0, 0), P, 0, 359.5, 16, .02, mul(PINE, .95))
    for r, (z, cnt, ln, wd, o) in enumerate(((w - .06, 12, .50, .25, .05), (w - .0, 12, .36, .22, .075))):
        for i in range(cnt):
            a = 360 * (i + .5 * r) / cnt
            aa = (a + 180) % 360 - 180
            k = 1.45 if r == 0 and (abs(aa) < 32 or abs(aa) > 148) else 1
            t = math.radians(a)
            d = V((math.sin(t), -math.cos(t) * .72, 0))
            p = d * (.36 + o - .02) + V((0, 0, z))
            leaf(g, p, V((d.x * .22, d.y * .28, -1)), d, ln * k, wd * (1.12 if k > 1 else 1), lc(i, r + 4) if not (r == 0 and i % 4 == 1) else AUTUMN, mul(FERN, 1.35) if abs(aa) < 100 else None, .02)
    s2 = Surf(g)
    band(g, s2, [(a, w - .05) for a in range(0, 360, 20)], .115, .035, BARK, True, edge=GOLD, step=20)
    p, _ = s2.at(0, w - .05, .045)
    for a in (-50, 0, 50):
        r = math.radians(a)
        leaf(g, p + V((0, -.01, .055)), V((math.sin(r), 0, -math.cos(r))), V((0, -1, 0)), .20 if a else .25, .11, GOLD, None, .0, .02)
    stud(g, p + V((0, -.025, .045)), V((0, -1, 0)), .035, "#7fc4a0", .035, 6)
    # knotted vine ends and a pouch
    band(g, Surf(g), [(-24, w - .08), (-30, w - .34), (-26, w - .62)], .035, .016, BARK)
    q, _ = Surf(g).at(58, w - .18, .02)
    loft(g, [ring(q + V((0, 0, .10)), .05, .045, 7), ring(q + V((.01, 0, .05)), .04, .04, 7), ring(q + V((.02, 0, -.05)), .095, .08, 7), ring(q + V((.02, 0, -.13)), .06, .05, 7)], BARK)
    return g


def arm_upper(rig):
    sh, el, x = rig.pivot["LeftUpperArm"], rig.pivot["LeftLowerArm"], rig.centre["LeftUpperArm"].x
    ln = sh.z - el.z
    g = Geo()
    z = lambda t: sh.z - ln * t
    limb(g, x, 0, [(z(-.15), .08, .10, -.10, .01), (z(-.10), .155, .17, -.05, 0), (z(.08), .18, .19), (z(.35), .155, .17), (z(.62), .155, .17, 0, -.01), (z(.92), .118, .13), (z(1.0), .112, .125)], lambda i, j: mul(PINE, 1.25 if j % 2 else 1.1), 7)
    ball(g, (x, 0, el.z), (.114, .126, .112), mul(PINE, 1.15), 7)
    s = Surf(g, x, 0)
    # shoulder of three leaf layers
    for r, (zz, cnt, l, wd, o) in enumerate(((sh.z - .12, 7, .40, .22, .015), (sh.z + .0, 6, .36, .23, .04), (sh.z + .09, 5, .32, .24, .07))):
        for i in range(cnt):
            a = -18 + 216 * (i + .5) / cnt
            t = math.radians(a)
            d = V((math.sin(t), -math.cos(t), 0))
            p, _ = s.at(a, zz, o) if r < 2 else (V((x, 0, zz)) + d * .10 + V((0, 0, .06)), None)
            leaf(g, p, d * (.35 + .35 * r) - V((0, 0, 1)), d + V((0, 0, .35 + .5 * r)), l, wd, lc(i, r + 11) if (i + r) % 5 else AUTUMN, GOLD if r == 2 else mul(FERN, 1.3), -.03)
    for t0, c in ((.70, BARK), (.80, GOLD)):
        band(g, s, [(a, z(t0)) for a in range(0, 360, 45)], .05, .014, c, True, step=22.5)
    return g


def arm_lower(rig):
    el, wr, x = rig.pivot["LeftLowerArm"], rig.pivot["LeftHand"], rig.centre["LeftUpperArm"].x
    ln = el.z - wr.z
    g = Geo()
    z = lambda t: el.z - ln * t
    ball(g, (x, 0, el.z), (.111, .123, .109), mul(PINE, 1.15), 7)
    limb(g, x, 0, [(z(-.02), .105, .115), (z(.16), .125, .14), (z(.34), .122, .135), (z(.64), .10, .11), (z(.72), .095, .105)], mul(PINE, 1.2), 7)
    limb(g, x, 0, [(z(.60), .07, .08), (z(.88), .068, .088), (z(1.0), .062, .085), (z(1.05), .05, .07)], SKIN, 7)
    ball(g, (x, 0, wr.z), (.061, .083, .058), SKIN, 8)
    limb(g, x, 0, [(z(.26), .12, .13), (z(.30), .145, .158), (z(.62), .122, .133), (z(.86), .096, .112), (z(.90), .082, .10)], lambda i, j: mul(BARK, (1.12, .9)[j % 2]), 7)
    s = Surf(g, x, 0)
    for i, a in enumerate((90, 20, 160)):
        p, _ = s.at(a, z(.82), .012)
        d = V((p.x - x, p.y, 0)).normalized()
        leaf(g, p, V((d.x * .22, d.y * .22, 1)), d, .52 if i == 0 else .42, .17, (FERN, MOSS, OLIVE)[i], GOLD, .05)
    for t in (.40, .78):
        band(g, s, [(a, z(t)) for a in range(0, 360, 45)], .035, .02, GOLD if t > .5 else BARK2, True, step=22.5)
    return g


def leg_upper(rig):
    hp, kn = rig.pivot["LeftUpperLeg"], rig.pivot["LeftLowerLeg"]
    x, ln = hp.x, hp.z - kn.z
    g = Geo()
    z = lambda t: hp.z - ln * t
    limb(g, x, 0, [(z(-.10), .10, .12, -.02, 0), (z(-.02), .19, .205, -.01, 0), (z(.18), .215, .235), (z(.45), .20, .22, 0, -.01), (z(.78), .155, .17), (z(.95), .14, .155), (z(1.02), .13, .145)], lambda i, j: mul(BARK, (.92, 1.08, .98)[j % 3]), 7)
    ball(g, (x, 0, kn.z), (.136, .152, .134), BARK, 7)
    s = Surf(g, x, 0)
    # leaf cuisse travels with the thigh
    for i, (a, zz, l) in enumerate(((60, hp.z - .10, .56), (120, hp.z - .10, .56), (90, hp.z - .04, .66), (25, hp.z - .12, .46))):
        p, _ = s.at(a, zz, .03)
        d = V((p.x - x, p.y, 0)).normalized()
        leaf(g, p, V((d.x * .10, d.y * .10, -1)), d, l, .24, (MOSS, OLIVE, FERN, PINE)[i], GOLD if i == 2 else mul(FERN, 1.3), .02)
    band(g, s, [(a, z(.62)) for a in range(0, 360, 45)], .04, .016, BARK2, True, step=22.5)
    return g


def leg_lower(rig):
    kn, an = rig.pivot["LeftLowerLeg"], rig.pivot["LeftFoot"]
    x, ln = kn.x, kn.z - an.z
    g = Geo()
    z = lambda t: kn.z - ln * t
    ball(g, (x, 0, kn.z), (.133, .149, .131), BARK, 7)
    limb(g, x, 0, [(z(0), .13, .145), (z(.20), .14, .16, 0, .02), (z(.32), .13, .15, 0, .02)], BARK, 7)
    limb(g, x, 0, [(z(.12), .15, .165, 0, .01), (z(.16), .175, .19, 0, .015), (z(.36), .168, .195, 0, .03), (z(.70), .125, .145, 0, .012), (z(.93), .112, .135), (z(1.04), .10, .12)], lambda i, j: mul("#6b5236", (.9, 1.1, 1.0)[j % 3]), 7)
    s = Surf(g, x, .015)
    # turned-down leaf cuff and vine winding
    for i in range(9):
        a = 40 * i
        p, _ = s.at(a, z(.13), .01)
        d = V((p.x - x, p.y - .015, 0)).normalized()
        leaf(g, p, d * .35 - V((0, 0, 1)), d, .30 + .06 * (i % 2), .16, lc(i, 21), mul(FERN, 1.3) if i % 2 else None, -.02)
    band(g, s, [(a, z(.40 + .50 * a / 720)) for a in range(0, 721, 30)], .03, .018, FERN, step=30)
    band(g, s, [(-a + 40, z(.40 + .50 * a / 720)) for a in range(0, 721, 30)], .025, .014, BARK2, step=30)
    for i, (a, t) in enumerate(((15, .52), (-25, .68), (30, .80), (100, .60))):
        p, _ = s.at(a, z(t), .02)
        leaf(g, p, V((.4 * (-1) ** i, -.2, .8)), V((math.sin(math.radians(a)), -math.cos(math.radians(a)), 0)), .15, .08, FERN, None, .02, .01)
    return g


def bow():
    """Recurve bow of grown wood: grip at the origin, limbs along Z, back of the bow towards +X, string at -X."""
    g = Geo()
    up = [(0, 0), (.02, .16), (.10, .42), (.10, .85), (-.06, 1.30), (-.27, 1.66), (-.30, 1.86), (-.18, 2.04)]
    for s in (1, -1):
        pts = [V((x, 0, s * z)) for x, z in up]
        tube(g, pts, [(.045, .05), (.04, .055), (.034, .06), (.030, .062), (.026, .052), (.020, .04), (.018, .032), (.006, .01)], lambda i, j: mul(WOOD, (1.15, .85, 1.0)[j % 3]), 6, (0, 1, 0))
        # leaf blades growing from the limbs
        for x, z, l, w, c in ((.12, .50, .46, .17, FERN), (.08, .98, .36, .13, MOSS), (-.22, 1.55, .26, .10, GOLD)):
            for sd in (1, -1):
                leaf(g, V((x, sd * .02, s * z)), V((.30, sd * .18, s * .9)), V((.35, sd, 0)), l, w, c, GOLD if c != GOLD else None, .03, .014)
        tube(g, [(-.27, 0, s * 1.84), (-.27, 0, 0)], [.007, .007], CREAM, 4)
        band_z = s * .20
        loft(g, [ring((.02, 0, band_z - .03), .055, .062, 6), ring((.02, 0, band_z), .068, .075, 6), ring((.02, 0, band_z + .03), .055, .062, 6)], GOLD)
    for i in range(6):
        z = -.165 + i * .055
        loft(g, [ring((0, 0, z), .045, .05, 6), ring((0, 0, z + .027), .052, .058, 6), ring((0, 0, z + .055), .045, .05, 6)], BARK if i % 2 else BARK2)
    return g


def build():
    rig = Rig(SCALES)
    P = {"Head": head(rig), "UpperTorso": torso(rig), "LowerTorso": pelvis(rig)}
    an = rig.pivot["LeftFoot"]
    M = {"UpperArm": arm_upper(rig), "LowerArm": arm_lower(rig), "UpperLeg": leg_upper(rig), "LowerLeg": leg_lower(rig),
         "Foot": boot_foot(an, an.x, .56, .17, .125, "#6b5236", BARK2, BARK, .36, .03)}
    for k, g in M.items():
        P["Left" + k], P["Right" + k] = g, g.mirrored()
    K = .82
    wr = V((rig.centre["LeftUpperArm"].x, 0, rig.pivot["LeftHand"].z))
    nail = mul(SKIN, 1.12)
    P["LeftHand"] = hand(wr, K, SKIN, "grip", nail, .92, .90)
    P["RightHand"] = hand(wr, K, SKIN, "relaxed", nail, .92, .90).mirrored()
    return dict(rig=rig, parts=P, k=K, wrist=wr,
                weapons=[dict(name="Weapon_GrownRecurveBow", geo=bow(), hand="LeftHand", tilt=0, roll=30)],
                stance={"LeftUpperArm": (-8, -20, 0), "LeftLowerArm": (-74, 0, -20), "LeftHand": (-8, 0, 0),
                        "RightUpperArm": (4, -13, 0), "RightLowerArm": (-18, 0, 0), "RightHand": (0, 6, 0),
                        "LeftUpperLeg": (-4, -5, 6), "RightUpperLeg": (3, -5, 10), "LeftFoot": (4, 5, 0), "RightFoot": (-3, 5, 0), "Head": (0, 0, 7)})
