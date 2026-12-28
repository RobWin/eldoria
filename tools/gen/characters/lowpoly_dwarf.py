"""Low-poly Dwarf: short, wide hold-guard with a braided beard (original design)."""
import math

from mathutils import Vector

import lowpoly_lib as L
from lowpoly_body import Head, Rig, boot_foot, hand, limb, row
from lowpoly_lib import Geo, Surf, ball, band, box, diamonds, fur, loft, mix, mul, prism, ring, shell, stud, torus, tube

V = Vector
DESC = "Faceted low-poly dwarf hold-guard on the 15-part R15 rig: short and wide, big nose, braided copper beard with brass rings, lamellar steel over a wine-red gambeson, stepped brass-trimmed pauldrons, broad geometric belt, plated bracers and boots, rune hammer. Concept draft."
SCALES = {"Head": (.85, .80, .85), "UpperTorso": (.82, .80, .95), "LowerTorso": (.92, .90, 1.0), "UpperArm": (.50, .88, .60),
          "LowerArm": (.48, .86, .55), "Hand": (.48, 1.5, .60), "UpperLeg": (.72, .62, .80), "LowerLeg": (.70, .68, .75), "Foot": (.78, 1.15, 1.10)}
SKIN, BEARD, BEARD2 = "#cf8d66", "#9c4a1e", "#b8612a"
STEEL, STEEL2, BRASS = "#868d94", "#5a6067", "#c08f3e"
WINE, WINE2, LEATHER, DARK = "#6d2a2c", "#511f22", "#5b3a22", "#2b1e16"
RUNE = "#6fc3d8"
FUR = ["#6b5641", "#7f6a52", "#574533", "#94805f"]


def rune(g, p, d, k, kind, col=RUNE):
    """Small angular rune of raised strokes on a plate facing d."""
    p, d = V(p), V(d).normalized()
    u = V((0, 0, 1)).cross(d).normalized()
    w = d.cross(u)
    S = {0: (((0, -1), (0, 1)), ((0, .9), (.6, .3)), ((0, .2), (.6, -.4))), 1: (((-.45, -1), (0, 1)), ((.45, -1), (0, 1)), ((-.3, -.2), (.3, -.2))),
         2: (((-.4, -1), (-.4, 1)), ((.4, -1), (.4, 1)), ((-.4, .5), (.4, -.3))), 3: (((0, -1), (0, 1)), ((-.5, .3), (0, 1)), ((.5, .3), (0, 1)))}[kind % 4]
    for (a, b), (c, e) in S:
        q, r = p + (u * a + w * b) * k, p + (u * c + w * e) * k
        t = (r - q).normalized()
        s = t.cross(d) * k * .15
        prism(g, [q - s - d * .01, r - s - d * .01, r + s - d * .01, q + s - d * .01], d * .024, col)


def head(rig):
    n = rig.pivot["Head"]

    def warp(p):
        if p.z < .5:
            p.x *= 1.05
        if .60 < p.z < .70 and p.y < 0:
            p.y -= .025
        if .38 < p.z < .46 and .15 < p.x < .3:   # full cheeks
            p.y -= .035
        if p.z > .7:
            p.z = .7 + (p.z - .7) * .88
        return p

    def tint(i, c):
        if i in (5, 6) and c in (1, 2, 3):
            return mix(SKIN, "#b8482f", .30)
        if i in (7, 8) and c in (1, 2):
            return mul(SKIN, .76)
        return None
    h = Head(n + V((0, 0, .06)), 1.04, SKIN, 1.13, 1.0, warp, tint, fwd=.10)
    g = h.g
    loft(g, [ring(n + V((0, .05, -.22)), .36, .30, 8), ring(n + V((0, .03, .02)), .30, .28, 8), ring(n + V((0, .0, .30)), .26, .25, 8)], mul(SKIN, .85))
    h.eye("#6b8c9a", x=.170, z=.522, w=.056, h=.028, tilt=2, irisr=.028, top=.45, lidh=.022, lid="#3a2015")
    # big nose: broad bridge, bulbous faceted tip and wings
    red = mix(SKIN, "#b5452e", .32)
    h.nose(w=.088, tip=(-.60, .375), bridge=.045, top=.575, base=.300, hump=.015, col=mix(SKIN, "#b5452e", .15))
    ball(g, h.P(0, -.565, .372), (.108, .115, .098), red, 7)
    for s in (1, -1):
        ball(g, h.P(s * .088, -.465, .350), (.062, .085, .062), mul(red, .94), 6)
    # bushy brows: three locks each
    for s in (1, -1):
        for x0, x1, z0, z1, w, c in ((.03, .19, .600, .655, .034, BEARD), (.11, .27, .640, .665, .036, BEARD2), (.20, .345, .650, .610, .032, BEARD)):
            pts = [h.face(s * (x0 + (x1 - x0) * q), z0 + (z1 - z0) * q, o)[0] for q, o in ((0, .02), (.35, .065), (.7, .065), (1, .045))]
            L.lock(g, pts, V((s * .25, -1, .25)), w, .05, c, .1, .5)
    h.ear()
    torus(g, h.P(.40, .02, .355), V((1, 0, .2)), .038, .012, BRASS, 8)
    torus(g, h.P(-.40, .02, .355), V((1, 0, .2)), .038, .012, BRASS, 8)
    # hair: swept straight back into a thick plait, shaved-free temples with side plaits
    h.cap(mul(BEARD, .8), rows=((0, 37, 0), (30, 34, 0), (55, 18, 0), (75, 2, 0), (110, -20, 0), (150, -38, 0), (180, -42, 0)), off=.075)
    for i, (a, w, c) in enumerate(((0, .13, BEARD2), (27, .13, BEARD), (-27, .13, BEARD), (52, .12, BEARD2), (-52, .12, BEARD2))):
        s = 1 if a >= 0 else -1
        e0 = 37 - max(0, abs(a) - 25) * .7
        b = 180 - abs(a) * .5
        h.strand([(a, e0 - 3, .0), (a, e0 + 5, .045), (a, e0 + 15, .095), (a * 1.05, e0 + 29, .125), (s * max(abs(a) * 1.3, 2 if a else 0), 78 - abs(a) * .5, .10), (s * b, 64 - abs(a) * .4, .10), (s * b, 32, .09), (s * (b + 5), 2, .07)],
                 w, .055, c, .35, .65, .12 * s)
    for s in (1, -1):
        h.strand([(s * 64, 8, .0), (s * 84, 12, .07), (s * 112, 6, .08), (s * 145, -4, .08), (s * 172, -10, .07)], .10, .055, BEARD, .3, .3)
    b = h.sk(180, -12, .10)[0]
    torus(g, b, V((0, .5, -1)), .11, .035, BRASS, 8)
    L.braid(g, [b, b + V((0, .08, -.14)), b + V((0, .08, -.36)), b + V((0, .04, -.60))], V((0, 1, 0)), .13, BEARD, BEARD2, BRASS)
    # beard: solid faceted mass, then heavy locks fanned over it
    P = h.P
    secs = []
    for z, x, yf, yb in ((.40, .355, -.10, .02), (.30, .385, -.22, .02), (.17, .395, -.34, .0), (.02, .37, -.42, -.05), (-.16, .32, -.45, -.12), (-.36, .24, -.44, -.20), (-.54, .14, -.41, -.27)):
        k = max(0, (z - .06) / .34)   # upper sections leave the mouth and nose free
        fy = yf - .05
        secs.append([P(-x, yb, z), P(-x * 1.0, (yf + yb) / 2 - .05, z), P(-x * .66, fy + .05 * k, z - .10 * k), P(-x * .26, fy - .06 + .13 * k, z - .235 * k), P(x * .26, fy - .06 + .13 * k, z - .235 * k),
                     P(x * .66, fy + .05 * k, z - .10 * k), P(x, (yf + yb) / 2 - .05, z), P(x, yb, z)])
    loft(g, secs, lambda i, j: mul(BEARD, (.8, .9, 1.0, .85, 1.0, .9, .8, .55)[j % 8]))
    for s in (1, -1):
        for i, (x0, y0, z0, x1, y1, z1, w, c) in enumerate(((.375, -.10, .37, .30, -.34, -.30, .10, BEARD2), (.375, -.20, .27, .245, -.42, -.42, .105, BEARD), (.33, -.325, .17, .185, -.49, -.52, .10, BEARD2), (.225, -.40, .09, .105, -.51, -.50, .095, BEARD))):
            a, bb = P(s * x0, y0, z0), P(s * x1, y1, z1)
            m1 = a.lerp(bb, .3) + V((s * .05, -.09, 0))
            m2 = a.lerp(bb, .68) + V((s * .02, -.06, 0))
            L.lock(g, [a, m1, m2, bb], V((s * x0 * 2.4, -1, .1)), w, .085, c, 0, .4, .1 * s)
    # lower lip and mouth between the moustache
    loft(g, [[h.face(x, .225, .0)[0] + V((0, .04, 0)), h.face(x, .225, .022 - abs(x) * .1)[0], h.face(x, .178, .03 - abs(x) * .1)[0], h.face(x, .155, .0)[0] + V((0, .04, 0))] for x in (-.10, -.05, 0, .05, .10)], mix(SKIN, "#8a3b30", .55))
    # moustache: two sweeping horns of hair ending in rings
    for s in (1, -1):
        for x, dz, w, c in ((.0, 0, .070, BEARD2), (.0, .035, .055, BEARD)):
            pts = [P(s * .012, -.47, .275 + dz), P(s * .10, -.52, .245 + dz), P(s * .22, -.50, .165 + dz), P(s * .315, -.44, .06 + dz * .6), P(s * .36, -.41, -.08), P(s * .35, -.42, -.20)]
            L.lock(g, pts, [V((0, -1, .3)), V((s * .2, -1, .4)), V((s * .5, -1, .4)), V((s * .8, -1, .2)), V((s, -1, 0)), V((s, -1, 0))], w, .075, c, .22, .7, .1 * s)
        c = P(s * .352, -.42, -.16)
        loft(g, [ring(c + V((0, 0, z)), r, r, 6) for z, r in ((.04, .045), (.02, .055), (-.03, .055), (-.05, .045))], BRASS)
        L.lock(g, [c - V((0, 0, .03)), c + V((s * .01, -.01, -.10)), c + V((0, 0, -.21))], V((0, -1, 0)), .05, .05, BEARD2, 0, .8)
    # three beard plaits with brass rings
    a = P(0, -.565, .02)
    L.braid(g, [a, a + V((0, -.03, -.25)), a + V((0, .0, -.52)), a + V((0, .02, -.80))], V((0, -1, 0)), .165, BEARD, BEARD2, BRASS)
    for s in (1, -1):
        a = P(s * .20, -.53, -.18)
        L.braid(g, [a, a + V((s * .035, -.04, -.22)), a + V((s * .045, .02, -.50))], V((s * .3, -1, 0)), .105, BEARD2, BEARD, BRASS)
    return g


def torso(rig):
    w, n, sh = rig.pivot["UpperTorso"].z, rig.pivot["Head"].z, rig.pivot["LeftUpperArm"].z
    g, base = Geo(), Geo()
    loft(base, [row(w - .12, .66, .52, .42), row(w + .12, .70, .58, .46), row(w + .45, .76, .60, .50), row(w + .80, .83, .57, .52, cf=.96), row(sh - .04, .84, .48, .50),
                row(sh + .13, .70, .34, .43), row(n - .03, .43, .27, .35, y=.03), row(n + .05, .33, .22, .27, y=.04)], WINE)
    g.merge(base)
    s = Surf(base)
    # quilting seams of the gambeson at the sides
    for sg in (1, -1):
        for a in (66, 84, 100, 118):
            band(g, s, [(sg * a, w + .02), (sg * a, w + .80)], .025, .010, WINE2)
    # lamellar steel: overlapping rows of plates front and back
    tilt = lambda a: 0
    for r, z in enumerate((w + .02, w + .22, w + .42, w + .62, w + .82)):
        for cen in (0, 180):
            cnt = 9 if r % 2 else 8
            for i in range(cnt):
                a = cen + (i - (cnt - 1) / 2) * 13.5
                o = .030 + .016 * (r % 2) + .006 * r
                q = [s.at(a + da, z + dz, o + oo)[0] for da, dz, oo in ((-6.6, .24, 0), (6.6, .24, 0), (7.0, .05, .025), (4.0, -.02, .035), (-4.0, -.02, .035), (-7.0, .05, .025))]
                d = (s.at(a, z + .1)[0] - V((0, 0, z + .1))).normalized()
                prism(g, q, d * .028, mul(STEEL, .86 + .26 * L.rnd(min(i, cnt - 1 - i), r)), .10, STEEL2)
                stud(g, s.at(a, z + .06, o + .05)[0], d, .018, BRASS)
    js = Surf(g)
    # stepped gorget with brass border
    shell(g, js, [n - .22, sh + .10, n - .02, n + .04], 0, 360, [.05, .05, .055, .045], lambda i, j, m: (BRASS, STEEL2, mul(STEEL, .95))[min(i, 2)], 24, .05)
    # crossed shoulder straps to the plates
    for sg in (1, -1):
        band(g, js, [(sg * 50, sh + .14), (sg * 40, sh - .04), (sg * 34, w + .86)], .13, .03, LEATHER, edge=DARK)
        band(g, js, [(sg * 130, sh + .14), (sg * 142, sh - .04), (sg * 150, w + .90)], .13, .03, LEATHER, edge=DARK)
        p, _ = Surf(g).at(sg * 37, w + .93, .0)
        d = V((p.x, p.y, 0)).normalized()
        u = V((0, 0, 1)).cross(d)
        prism(g, [p + u * a * .085 + V((0, 0, b * .085)) for a, b in ((-1, -.5), (-.5, -1), (.5, -1), (1, -.5), (1, .5), (.5, 1), (-.5, 1), (-1, .5))], d * .04, BRASS, .2)
    # fur collar at the nape
    fs = Surf(g)
    fur(g, fs, sh + .16, FUR, 14, .34, .10, .10, .08, 58, 302, seed=3, off=.01)
    # rune plate on the back
    p, _ = fs.at(180, w + .52, .0)
    prism(g, [p + V((a * .24, 0, b * .24)) for a, b in ((-1, -.45), (-.45, -1), (.45, -1), (1, -.45), (1, .45), (.45, 1), (-.45, 1), (-1, .45))], V((0, .05, 0)), BRASS, .10)
    prism(g, [p + V((a * .17, .05, b * .17)) for a, b in ((-1, -.45), (-.45, -1), (.45, -1), (1, -.45), (1, .45), (.45, 1), (-.45, 1), (-1, .45))], V((0, .02, 0)), STEEL2, .08)
    rune(g, p + V((0, .075, 0)), V((0, 1, 0)), .115, 3)
    return g


def pelvis(rig):
    hz, w = rig.pivot["LeftUpperLeg"].z, rig.pivot["UpperTorso"].z
    g = Geo()
    loft(g, [row(hz - .16, .30, .26, .26), row(hz - .08, .56, .42, .40), row(hz + .06, .66, .52, .46), row(w - .05, .68, .55, .46), row(w + .05, .62, .50, .42)], WINE2)
    s = Surf(g)
    band(g, s, [(a, w - .06) for a in range(0, 360, 20)], .25, .05, LEATHER, True, edge=BRASS, step=20)
    s2 = Surf(g)
    # square belt plates with runes and the big stepped buckle
    for i, a in enumerate((-66, -42, 42, 66, 100, 140, 180, 220, 260)):
        p, _ = s2.at(a, w - .06, -.005)
        d = V((p.x, p.y, 0)).normalized()
        u = V((0, 0, 1)).cross(d)
        prism(g, [p + u * x * .085 + V((0, 0, z * .085)) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))], d * .035, STEEL, .2, STEEL2)
        rune(g, p + d * .035, d, .048, i, BRASS)
    p, _ = s2.at(0, w - .08, -.01)
    oc = ((-1, -.5), (-.5, -1), (.5, -1), (1, -.5), (1, .5), (.5, 1), (-.5, 1), (-1, .5))
    for k, dy, c in ((.225, .05, BRASS), (.180, .085, STEEL2), (.125, .115, BRASS)):
        prism(g, [p + V((a * k * 1.12, .02, b * k)) for a, b in oc], V((0, -dy - .02, 0)), c, .10, mul(c, .75))
    prism(g, [p + V((a * .06, -.11, b * .08)) for a, b in ((0, -1), (1, 0), (0, 1), (-1, 0))], V((0, -.03, 0)), RUNE, .4)
    # tabard panels, brass-edged with a zigzag
    P = [(w - .16, .69, .565), (w - .44, .715, .60), (w - .74, .73, .625)]
    for a0, a1 in ((-24, 24), (150, 210)):
        L.arc_shell(g, (0, 0), P, a0, a1, 4, .045, lambda i, j: mul(WINE, (1.0, 1.14, 1.05, .92)[j % 4]), lambda k, m: (0, .06, .13, .06, 0)[k])
        L.arc_shell(g, (0, 0), [(w - .60, .74, .635), (w - .755, .745, .64)], a0, a1, 8, .055, lambda i, j: (BRASS, WINE2)[j % 2], lambda k, m: (0, .03, .06, .095, .13, .095, .06, .03, 0)[k])
    fur(g, s2, w - .20, FUR, 14, .18, .04, .06, .08, 28, 146, seed=11, off=.03)
    fur(g, s2, w - .20, FUR, 14, .18, .04, .06, .08, 214, 332, seed=11, off=.03)
    # hip pouch
    p, _ = Surf(g).at(-62, w - .32, .06)
    ball(g, p, (.13, .11, .14), LEATHER, 7)
    ball(g, p + V((0, 0, .06)), (.137, .117, .09), mul(LEATHER, .75), 7)
    return g


def arm_upper(rig):
    sh, el, x = rig.pivot["LeftUpperArm"], rig.pivot["LeftLowerArm"], rig.centre["LeftUpperArm"].x
    ln = sh.z - el.z
    g = Geo()
    z = lambda t: sh.z - ln * t
    limb(g, x, 0, [(z(-.24), .12, .16, -.15, 0), (z(-.16), .25, .28, -.08, 0), (z(.05), .315, .33), (z(.40), .295, .305), (z(.80), .275, .285), (z(.86), .22, .23)], lambda i, j: mul(WINE, (1.05, .9)[j % 2]), 8)
    limb(g, x, 0, [(z(.7), .20, .21), (z(.92), .20, .215), (z(1.0), .19, .205)], SKIN, 8)
    ball(g, (x, 0, el.z), (.192, .207, .188), SKIN, 8)
    s = Surf(g, x, 0)
    band(g, s, [(a, z(.76)) for a in range(0, 360, 45)], .08, .02, BRASS, True, step=22.5)
    # stepped angular pauldron: three plates, brass rims, rune boss
    c, R = V((x - .10, 0, sh.z - .10)), (.44, .44, .36)
    L.lame(g, c, tuple(q * .98 for q in R), -58, -26, mul(STEEL, .72), n=6, trim=BRASS)
    L.lame(g, c, tuple(q * 1.08 for q in R), -28, 8, mul(STEEL, .85), n=6, trim=BRASS)
    L.lame(g, c, tuple(q * 1.18 for q in R), 2, 84, STEEL, n=6, trim=BRASS)
    d = V((.86, 0, .5)).normalized()
    p = c + V((d.x * R[0], 0, d.z * R[2])) * 1.27
    u, q = V((0, 1, 0)), d.cross(V((0, 1, 0)))
    loft(g, [ring(p - d * .04, .15, .15, 8, .5, u, q), ring(p + d * .02, .15, .15, 8, .5, u, q), ring(p + d * .04, .115, .115, 8, .5, u, q), ring(p + d * .02, .10, .10, 8, .5, u, q)], (lambda i, j: (BRASS, BRASS, STEEL2)[min(i, 2)]))
    rune(g, p + d * .03, d, .065, 1)
    for a in (15, 165):
        for e, k in ((-6, 1.16), (24, 1.27)):
            ra, re = math.radians(a), math.radians(e)
            dd = V((math.sin(ra) * math.cos(re), -math.cos(ra) * math.cos(re), math.sin(re)))
            stud(g, c + V((dd.x * R[0], dd.y * R[1], dd.z * R[2])) * k, dd, .03, BRASS)
    return g


def arm_lower(rig):
    el, wr, x = rig.pivot["LeftLowerArm"], rig.pivot["LeftHand"], rig.centre["LeftUpperArm"].x
    ln = el.z - wr.z
    g = Geo()
    z = lambda t: el.z - ln * t
    ball(g, (x, 0, el.z), (.188, .203, .184), SKIN, 8)
    limb(g, x, 0, [(z(-.02), .18, .195), (z(.18), .215, .235), (z(.42), .21, .23), (z(.85), .145, .17), (z(1.0), .125, .155), (z(1.05), .10, .13)], SKIN, 8)
    ball(g, (x, 0, wr.z), (.122, .152, .11), SKIN, 8)
    limb(g, x, 0, [(z(.24), .20, .22), (z(.28), .245, .265), (z(.40), .25, .27), (z(.42), .23, .25), (z(.80), .19, .215), (z(.82), .21, .235), (z(.92), .20, .225), (z(.95), .15, .18)], lambda i, j: mul((BRASS, BRASS, BRASS, STEEL, BRASS, BRASS, BRASS)[i % 7] if i != 3 else STEEL, (1, .88)[j % 2]), 8)
    s = Surf(g, x, 0)
    for i, a in enumerate((90, 30, 150)):
        p, _ = s.at(a, z(.61), .0)
        rune(g, p, V((p.x - x, p.y, .08)), .072, i)
    fur(g, s, z(.25), FUR, 11, .13, .09, .05, .05, seed=2)
    return g


def leg_upper(rig):
    hp, kn = rig.pivot["LeftUpperLeg"], rig.pivot["LeftLowerLeg"]
    x, ln = hp.x, hp.z - kn.z
    g = Geo()
    z = lambda t: hp.z - ln * t
    limb(g, x, 0, [(z(-.14), .16, .20, -.02, 0), (z(-.02), .32, .36, -.02, 0), (z(.3), .345, .38), (z(.7), .32, .34), (z(.95), .28, .29), (z(1.05), .25, .26)], lambda i, j: mul(DARK, 1.6 + .5 * L.rnd(i, j)), 8)
    ball(g, (x, 0, kn.z), (.262, .275, .25), mul(DARK, 1.7), 8)
    # plated tassets: three lames that ride with the thigh
    for r, (z0, z1, k) in enumerate(((hp.z + .04, hp.z - .16, 1.0), (hp.z - .10, hp.z - .30, 1.07), (hp.z - .24, hp.z - .44, 1.13))):
        L.arc_shell(g, (x - .02, 0), [(z0, .40 * k, .435 * k), (z1 + .04, .43 * k, .465 * k), (z1, .435 * k, .47 * k)], 12, 168, 7, .045, lambda i, j, r=r: BRASS if i == 1 else mul(STEEL, (.95, .82)[j % 2] - .05 * r))
    s = Surf(g, x, 0)
    for a in (40, 90, 140):
        p, _ = s.at(a, hp.z - .33)
        stud(g, p, V((p.x - x, p.y, 0)), .03, BRASS)
    return g


def leg_lower(rig):
    kn, an = rig.pivot["LeftLowerLeg"], rig.pivot["LeftFoot"]
    x, ln = kn.x, kn.z - an.z
    g = Geo()
    z = lambda t: kn.z - ln * t
    ball(g, (x, 0, kn.z), (.256, .269, .245), mul(DARK, 1.7), 8)
    limb(g, x, 0, [(z(0), .25, .26), (z(.25), .26, .275), (z(.35), .23, .25)], mul(DARK, 1.7), 8)
    limb(g, x, 0, [(z(.20), .275, .29, 0, .01), (z(.45), .285, .31, 0, .02), (z(.80), .25, .275, 0, .01), (z(1.08), .235, .255)], lambda i, j: mul(LEATHER, (.92, 1.1)[j % 2]), 8)
    s = Surf(g, x, .01)
    fur(g, s, z(.30), FUR, 14, .20, .14, .08, .09, seed=6)
    shell(g, s, [z(1.02), z(.92), z(.62), z(.42), z(.34)], [-30, -46, -52, -46, -20], [30, 46, 52, 46, 20], [.05, .07, .08, .09, .07], lambda i, j, m: BRASS if i in (0, 3) else mul(STEEL, (.85, 1.0, 1.14, 1.0, .85)[j % 5]), 18, .05)
    s2 = Surf(g, x, .01)
    p, _ = s2.at(0, z(.70), .0)
    rune(g, p, V((0, -1, .1)), .075, 0)
    band(g, s, [(a, z(.72)) for a in range(60, 301, 24)], .07, .025, DARK, edge=BRASS)
    return g


def hammer():
    """Rune hammer: grip at the origin, haft along +Z, striking faces along X."""
    g = Geo()
    tube(g, [(0, 0, z) for z in (-.80, -.3, .3, 1.2)], [.050, .054, .054, .058], lambda i, j: mul("#5e4027", (.9, 1.12)[(i + j) % 2]), 6)
    for i in range(6):
        z = -.27 + i * .09
        loft(g, [ring((0, 0, z), .058, .058, 6), ring((0, 0, z + .045), .068, .068, 6), ring((0, 0, z + .09), .058, .058, 6)], WINE if i % 2 else LEATHER)
    loft(g, [ring((0, 0, -.78), .07, .07, 6), ring((0, 0, -.84), .10, .10, 6), ring((0, 0, -.93), .10, .10, 6), ring((0, 0, -1.0), .05, .05, 6)], BRASS)
    for z in (.42, .84):
        loft(g, [ring((0, 0, z + d), r, r, 6) for d, r in ((-.04, .065), (-.02, .078), (.02, .078), (.04, .065))], BRASS)

    def sec(x, a, b):
        return [V((x, y * a, 1.18 + z * b)) for y, z in ((-1, -.55), (-.55, -1), (.55, -1), (1, -.55), (1, .55), (.55, 1), (-.55, 1), (-1, .55))]
    loft(g, [sec(-.50, .20, .22), sec(-.46, .245, .265), sec(-.36, .245, .265), sec(-.33, .20, .22), sec(-.20, .17, .19), sec(.20, .17, .19), sec(.33, .20, .22), sec(.36, .245, .265), sec(.46, .245, .265), sec(.50, .20, .22)],
         lambda i, j: mul((STEEL, STEEL, BRASS, STEEL2, STEEL2, STEEL2, BRASS, STEEL, STEEL)[i % 9], (1.1, .9, .85, .95)[j % 4]))
    loft(g, [[V((x, y, z)) for x, y in ((-.15, -.20), (.15, -.20), (.15, .20), (-.15, .20))] for z in (.95, 1.41)], BRASS)
    loft(g, [[V((x * k, y * k, z)) for x, y in ((-.11, -.13), (.11, -.13), (.11, .13), (-.11, .13))] for z, k in ((1.38, 1), (1.47, 1), (1.56, .5))], STEEL2)
    for s in (1, -1):
        rune(g, V((0, s * .20, 1.18)), V((0, s, 0)), .15, 0)
        for x in (-.41, .41):
            rune(g, V((x, s * .245, 1.18)), V((0, s, 0)), .07, 2, BRASS)
    return g


def build():
    rig = Rig(SCALES)
    P = {"Head": head(rig), "UpperTorso": torso(rig), "LowerTorso": pelvis(rig)}
    an = rig.pivot["LeftFoot"]
    M = {"UpperArm": arm_upper(rig), "LowerArm": arm_lower(rig), "UpperLeg": leg_upper(rig), "LowerLeg": leg_lower(rig),
         "Foot": boot_foot(an, an.x, .62, .27, .245, LEATHER, DARK, STEEL, .42, .0, 7, 1.06)}
    for k, g in M.items():
        P["Left" + k], P["Right" + k] = g, g.mirrored()
    K = 1.22
    wr = V((rig.centre["LeftUpperArm"].x, 0, rig.pivot["LeftHand"].z))
    nail = mul(SKIN, 1.15)
    P["LeftHand"] = hand(wr, K, SKIN, "fist", nail, 1.12, 1.20)
    P["RightHand"] = hand(wr, K, SKIN, "grip", nail, 1.12, 1.20).mirrored()
    return dict(rig=rig, parts=P, k=K, wrist=wr,
                weapons=[dict(name="Weapon_RuneHammer", geo=hammer(), hand="RightHand", tilt=0, roll=0)],
                stance={"LeftUpperArm": (6, -20, 0), "LeftLowerArm": (-26, 6, 0), "LeftHand": (0, 6, 0),
                        "RightUpperArm": (12, -24, 0), "RightLowerArm": (-86, 0, 26), "RightHand": (4, 0, 0),
                        "LeftUpperLeg": (-3, -8, 6), "RightUpperLeg": (2, -8, 8), "LeftFoot": (3, 8, 0), "RightFoot": (-2, 8, 0), "Head": (0, 0, -6)})
