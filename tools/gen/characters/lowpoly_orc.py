"""Low-poly Orc: broad clan warrior (original design)."""
import math

from mathutils import Matrix, Vector

import lowpoly_lib as L
from lowpoly_body import Head, Rig, boot_foot, hand, limb, row
from lowpoly_lib import Geo, Surf, ball, band, box, fur, loft, mix, mul, prism, ring, shell, spike, stud, torus, tube

V = Vector
DESC = "Faceted low-poly orc warrior on the 15-part R15 rig: broad green body with tusks, carved scars, topknot, beast-skull belt, spiked iron pauldron, fur and bone shoulder, chain, hide strips, spiked bracers and iron-capped boots, toothed great axe. Concept draft."
SCALES = {"Head": (.80, .80, .85), "UpperTorso": (.84, .98, 1.0), "LowerTorso": (.88, 1.05, .95), "UpperArm": (.52, 1.12, .60),
          "LowerArm": (.50, 1.15, .55), "Hand": (.50, 1.7, .60), "UpperLeg": (.75, 1.10, .80), "LowerLeg": (.70, 1.12, .75), "Foot": (.72, 1.2, 1.15)}
SKIN, SCAR, HAIR = "#5a733a", "#6e3026", "#1f1c1e"
IRON, IRON2, RUST = "#6f7276", "#4b4e53", "#7a4a2c"
LEATHER, DARK, HIDE, RED = "#5a3620", "#2c1d14", "#76512f", "#7c2f22"
BONE, CLOTH = "#d8cba6", "#3d332b"
FUR = ["#4a3a2c", "#5c4835", "#382b21", "#6d573f"]
CLAW = "#3a3128"


def head(rig):
    n = rig.pivot["Head"]

    def warp(p):
        k = max(0, min(1, (.36 - p.z) / .36))
        p.x *= 1 + .22 * k
        if p.y < 0:
            p.y -= .055 * k
            if p.z > .65:
                p.y += .30 * (p.z - .65)
            elif p.z > .575:
                p.y -= .03
        if p.z > .65:
            p.z = .65 + (p.z - .65) * .72
        return p

    def tint(i, c):
        if i in (7, 8) and c in (1, 2, 3):
            return mul(SKIN, .62)
        if i <= 1:
            return mul(SKIN, .78)
        if i in (5, 6) and c in (2, 3):
            return mul(SKIN, 1.10)
        return None
    h = Head(n + V((0, 0, .03)), 1.10, SKIN, 1.04, 1.0, warp, tint, fwd=.13)
    g = h.g
    F = lambda pts: [h.face(x, z)[0] for x, z in pts]
    nn = lambda p: [V((.35, -1, 0))] * len(p)
    cuts = [F(((.10, .74), (.125, .69), (.135, .64))), F(((.215, .43), (.235, .375), (.235, .32), (.225, .26))), F(((.27, .41), (.283, .365), (.28, .31)))]
    cuts2 = [F(((-.13, .37), (-.20, .335), (-.26, .29)))]
    L.carve(g, [(p, nn(p), .036, .036) for p in cuts] + [(p, [V((-.35, -1, 0))] * 3, .03, .03) for p in cuts2], SCAR)
    # bull neck
    loft(g, [ring(n + V((0, .07, -.30)), .46, .34, 9), ring(n + V((0, .05, -.10)), .37, .31, 9), ring(n + V((0, .0, .12)), .30, .29, 9), ring(n + V((0, -.04, .34)), .25, .25, 9)], mul(SKIN, .88))
    for s in (1, -1):
        tube(g, [h.P(s * .25, .02, .16), n + V((s * .15, -.20, .03)), n + V((s * .06, -.235, -.16))], [.07, .075, .06], mul(SKIN, .97), 5)
    h.eye("#e0a52c", x=.165, z=.515, w=.060, h=.028, lid="#26190f", white="#e9dfb8", tilt=13, irisr=.027, top=.45, lidh=.022)
    h.brows(mul(SKIN, .82), x0=.012, x1=.31, z0=.565, z1=.640, z2=.625, t=.040, out=.055)
    h.brows(HAIR, x0=.07, x1=.27, z0=.592, z1=.655, z2=.650, t=.024, out=.060)
    h.nose(w=.092, tip=(-.535, .385), bridge=.040, top=.575, base=.312, hump=.022, nost="#20180f")
    # nose bridge wrinkles are grooves between flat planes; broad mouth with underbite
    h.mouth(z=.205, w=.150, col=mix(SKIN, "#5b2f2a", .45), line="#1d110d", drop=.016, full=1.3)
    for s in (1, -1):
        p, _ = h.face(s * .112, .185, .0)
        spike(g, p + V((0, -.005, 0)), V((s * .035, -.055, .10)), .038, BONE, 6, tip=mul(BONE, 1.12), bend=V((s * .02, .035, .085)))
        p, _ = h.face(s * .052, .19, .012)
        spike(g, p, V((0, -.01, .045)), .015, BONE, 4)
    h.ear("point", L_=.13, z=.47)
    for z in (.40, .455):
        torus(g, h.P(.425, .085, z), V((.2, 1, 0)), .030, .009, "#b98a3a", 8, 4)
    # topknot from a shaved head, bone ring, braided tail
    top = h.sk(180, 72, .0)[0]
    for a in range(0, 360, 45):
        h.strand([(a, 44 if 90 < a < 270 else 52, .0), (a, 60, .035), (a + 4, 76, .05), (180, 80, .09)], .10, .045, HAIR if a % 90 else "#2d282b", .5, .25)
    loft(g, [ring(top + V((0, 0, .02)), .095, .095, 7), ring(top + V((0, .02, .13)), .075, .075, 7)], BONE)
    loft(g, [ring(top + V((0, .01, .05)), .105, .105, 7), ring(top + V((0, .015, .09)), .10, .10, 7)], RUST)
    b = top + V((0, .025, .13))
    for x, y, l in ((-.12, .05, .30), (.12, .05, .28), (0, .10, .42), (-.06, .0, .22), (.07, .0, .24)):
        L.lock(g, [b - V((0, 0, .03)), b + V((x * .45, y * .5, .09)), b + V((x * .9, y + .07, .155)), b + V((x * 1.4, y + .19, .12)), b + V((x * 1.8, y + .29, -.03)), b + V((x * 2.0, y + .33, -l))], [V((x, -1, .3)), V((x, -.6, 1)), V((x, .2, 1)), V((x, .8, .8)), V((x, 1, .2)), V((x, 1, 0))], .075, .06, HAIR if x else "#332d31", 0)
    return g


def torso(rig):
    w, n, sh = rig.pivot["UpperTorso"].z, rig.pivot["Head"].z, rig.pivot["LeftUpperArm"].z
    g = Geo()
    lift = lambda q: (0, 0, 0, 0, 0, 0, 0) if not q else q
    loft(g, [row(w - .12, .53, .38, .36), row(w + .16, .555, .40, .38, cf=.96), row(w + .46, .65, .425, .43, cf=.93), row(w + .72, .77, .455, .50, cf=.92, dz=(.03, -.02, .03, 0, 0, 0, 0)),
             row(w + .80, .82, .575, .53, cf=.80, mf=1.0, sf=.74, dz=(.05, -.03, .05, 0, 0, 0, 0)), row(w + 1.06, .89, .585, .57, cf=.82, mf=1.0, sf=.74), row(sh - .02, .89, .46, .56, cf=.86, mf=1.0, sf=.74),
             row(sh + .16, .74, .30, .47), row(n - .02, .48, .25, .39, y=.05), row(n + .06, .34, .20, .28, y=.07)],
         lambda i, j: mul(SKIN, (.95, .98, .96, .80, 1.05, 1.08, 1.05, 1.0, .95)[i % 9]))
    s = Surf(g)
    # abdominal plates grow out of the body
    for r, z in enumerate((.10, .29, .48)):
        for sg in (1, -1):
            p, _ = s.at(sg * (15.5 - r), w + z, -.038)
            ball(g, p, (.150 + .006 * r, .062, .118), mul(SKIN, 1.02), 7)
    # scars cut INTO the chest and belly
    def path(*q):
        pts = [s.at(a, z)[0] for a, z in q]
        return pts, [V((math.sin(math.radians(q[len(q) // 2][0])), -math.cos(math.radians(q[len(q) // 2][0])), 0))] * len(pts)
    cuts = [path((17 + d, w + 1.17), (24 + d, w + 1.06), (31 + d, w + .97), (37 + d, w + .90)) for d in (0, 9, 18)]
    cuts += [path((-62, w + .56), (-50, w + .47), (-39, w + .40), (-30, w + .29)), path((160, w + 1.05), (172, w + .90), (185, w + .72), (196, w + .55)), path((174, w + 1.12), (187, w + .95), (200, w + .78))]
    L.carve(g, [(p, q, .055, .055) for p, q in cuts], SCAR)
    # broad strap from the left shoulder to the right hip, spiked studs
    js = Surf(g)
    front = [(62, sh + .14), (44, sh - .02), (22, w + .98), (-2, w + .74), (-28, w + .42), (-58, w + .08)]
    back = [(-58, w + .08), (-105, w + .20), (-150, w + .55), (-190, w + .95), (-226, sh - .02), (-252, sh + .14)]
    for q in (front, back):
        band(g, js, q, .17, .035, LEATHER, edge=DARK)
    ss = Surf(g)
    for q in (front, back):
        P = L.resample(q, False, 13, .2)
        for a, z in P[1:-1:2]:
            p, _ = ss.at(a, z, -.01)
            d = V((p.x, p.y, 0)).normalized()
            loft(g, [ring(p, .045, .045, 6, 0, V((0, 0, 1)), V((0, 0, 1)).cross(d)), ring(p + d * .02, .04, .04, 6, 0, V((0, 0, 1)), V((0, 0, 1)).cross(d))], RUST)
            spike(g, p, d * .085, .027, IRON, 5)
    # fur and bone mantle on the left shoulder and nape
    fs = Surf(g)
    fur(g, fs, sh + .12, FUR, 12, .36, .10, .10, .09, 62, 250, seed=2, off=.02)
    fur(g, fs, n - .01, FUR, 11, .28, .10, .09, .07, 60, 300, seed=5, off=.02)
    # tooth necklace
    neck = [(a, n - .02 - .24 * math.cos(math.radians(a)) ** 2) for a in range(-66, 67, 12)]
    band(g, js, neck, .03, .03, DARK)
    for i, (a, z) in enumerate(neck[1:-1]):
        p, _ = js.at(a, z, .035)
        k = 1.5 if i == 4 else 1.0 if i % 2 else .75
        spike(g, p, V((0, -.02, -.10 * k)), .024 * k ** .5, BONE, 5, bend=V((0, .02, -.03 * k)))
    return g


def pelvis(rig):
    hz, w = rig.pivot["LeftUpperLeg"].z, rig.pivot["UpperTorso"].z
    g = Geo()
    loft(g, [row(hz - .24, .26, .20, .22), row(hz - .12, .50, .32, .34), row(hz + .04, .58, .39, .40), row(w - .04, .57, .40, .39), row(w + .06, .53, .37, .355)], CLOTH)
    s = Surf(g)
    # wide war belt with iron edge plates
    band(g, s, [(a, w - .06) for a in range(0, 360, 20)], .27, .05, LEATHER, True, edge=RUST, step=20)
    s2 = Surf(g)
    for a in (-62, -38, 38, 62, 90, 118, 145, 180, 215, 242, 270):
        p, _ = s2.at(a, w - .06, -.01)
        d = V((p.x, p.y, 0)).normalized()
        t = V((0, 0, 1)).cross(d)
        prism(g, [p + t * x + V((0, 0, z)) for x, z in ((-.07, -.09), (.07, -.09), (.085, 0), (.07, .09), (-.07, .09), (-.085, 0))], d * .035, IRON, .18, IRON2)
        stud(g, p + d * .035, d, .025, RUST)
    p, _ = s2.at(0, w - .10, .0)
    loft(g, [ring(p + V((0, .03, 0)), .235, .235, 9, .25, (1, 0, 0), (0, 0, 1)), ring(p + V((0, -.03, 0)), .245, .245, 9, .25, (1, 0, 0), (0, 0, 1)), ring(p + V((0, -.055, 0)), .20, .20, 9, .25, (1, 0, 0), (0, 0, 1)), ring(p + V((0, -.035, 0)), .185, .185, 9, .25, (1, 0, 0), (0, 0, 1))], lambda i, j: (IRON2, IRON, IRON2)[i % 3])
    L.skull(g, p + V((0, -.035, .01)), V((0, -1, 0)), .37, BONE)
    # hide loincloth front and back with ragged hem and fur
    hem = lambda k, m: (.0, .13, .03, .16, .05, .10, .0)[k % 7]
    P = [(w - .14, .60, .42), (w - .45, .62, .455), (w - .80, .64, .49), (w - 1.10, .65, .51)]
    L.arc_shell(g, (0, 0), P, -28, 28, 6, .045, lambda i, j: mul(RED, (.9, 1.08, .95, 1.05, .9, 1.0)[j % 6]), hem)
    L.arc_shell(g, (0, 0), P, 146, 214, 7, .045, lambda i, j: mul(HIDE, (.9, 1.08, .95)[j % 3]), hem)
    ss = Surf(g)
    for a, l in ((-16, .85), (15, .70)):
        band(g, ss, [(a, w - .20), (a, w - .20 - l)], .10, .03, LEATHER, edge=DARK)
        s3 = Surf(g)
        for i in range(4):
            q, _ = s3.at(a, w - .32 - l * .22 * i, -.005)
            stud(g, q, V((0, -1, 0)), .026, IRON)
        q, _ = s3.at(a, w - .20 - l, .02)
        torus(g, q + V((0, 0, -.045)), V((0, 1, 0)), .05, .014, IRON, 8)
    fur(g, s2, w - .22, FUR, 14, .26, .05, .06, .10, 24, 336, seed=12, off=.03)
    # hanging chain on his right side
    pt = lambda a, z: ss.at(a, z, .10)[0]
    L.chain(g, [pt(-34, w - .12), pt(-55, w - .32), pt(-78, w - .36), pt(-102, w - .14)], .052, .016, IRON)
    return g


def arm_upper(rig):
    sh, el, x = rig.pivot["LeftUpperArm"], rig.pivot["LeftLowerArm"], rig.centre["LeftUpperArm"].x
    g = Geo()
    ln = sh.z - el.z
    z = lambda t: sh.z - ln * t
    limb(g, x, 0, [(z(-.24), .13, .16, -.14, 0), (z(-.17), .27, .29, -.07, 0), (z(.02), .355, .355), (z(.20), .355, .35, .005, 0), (z(.36), .285, .30, .0, 0), (z(.44), .285, .315, 0, -.02),
                   (z(.64), .285, .325, 0, -.035), (z(.86), .215, .235), (z(1.0), .205, .22)], lambda i, j: mul(SKIN, (1.0, 1.05, 1.05, .92, .84, 1.06, 1.0, .9)[i % 8]), 8)
    ball(g, (x, 0, el.z), (.205, .22, .20), SKIN, 8)
    return g


def shoulder_left(rig, g):
    sh, x = rig.pivot["LeftUpperArm"], rig.centre["LeftUpperArm"].x
    s = Surf(g, x, 0)
    cut = [([s.at(a + d, zz)[0] for a, zz in ((62, sh.z - .34), (74, sh.z - .42), (84, sh.z - .52), (92, sh.z - .60))], [V((1, -.2, 0))] * 4, .045, .045) for d in (0, 22)]
    L.carve(g, cut, SCAR)
    s = Surf(g, x, 0)
    fur(g, s, sh.z + .10, FUR, 12, .30, .12, .09, .06, 0, 360, seed=19)
    fur(g, s, sh.z - .06, FUR, 15, .34, .16, .09, .08, 0, 360, seed=9)
    # bone ribs strapped over the fur
    for a in (45, 90, 135):
        r = math.radians(a)
        d = V((math.sin(r), -math.cos(r), 0))
        c = V((x, 0, sh.z + .06))
        spike(g, c + d * .28, d * .30 + V((0, 0, .02)), .062, BONE, 6, tip=mul(BONE, 1.1), bend=V((0, 0, .22)))
    band(g, s, [(a, sh.z - .06) for a in range(0, 360, 30)], .07, .10, LEATHER, True, step=30)
    return g


def shoulder_right(rig, g):
    """Spiked iron pauldron (authored on the left, mirrored afterwards)."""
    sh, x = rig.pivot["LeftUpperArm"], rig.centre["LeftUpperArm"].x
    c, R = V((x - .10, 0, sh.z - .12)), (.49, .47, .44)
    L.lame(g, c, tuple(q * .97 for q in R), -44, -12, IRON2, trim=RUST)
    L.lame(g, c, tuple(q * 1.02 for q in R), -20, 16, mul(IRON, .9), trim=RUST)
    L.lame(g, c, tuple(q * 1.07 for q in R), 6, 85, IRON, trim=RUST)
    for a, e, l in ((90, 48, .46), (38, 40, .30), (142, 40, .30), (90, 6, .26), (45, 0, .18), (135, 0, .18)):
        ra, re = math.radians(a), math.radians(e)
        d = V((math.sin(ra) * math.cos(re), -math.cos(ra) * math.cos(re), math.sin(re)))
        p = c + V((d.x * R[0], d.y * R[1], d.z * R[2])) * 1.10
        loft(g, [ring(p - d * .02, .105 if l > .2 else .07, .105 if l > .2 else .07, 6, 0, d.orthogonal().normalized(), d.cross(d.orthogonal().normalized())),
                 ring(p + d * .035, .085 if l > .2 else .055, .085 if l > .2 else .055, 6, 0, d.orthogonal().normalized(), d.cross(d.orthogonal().normalized()))], RUST)
        spike(g, p, d * l, .07 if l > .2 else .045, "#8d9196", 6, tip="#a9adb2", bend=V((0, 0, l * .45)))
    return g


def arm_lower(rig):
    el, wr, x = rig.pivot["LeftLowerArm"], rig.pivot["LeftHand"], rig.centre["LeftUpperArm"].x
    g = Geo()
    ln = el.z - wr.z
    z = lambda t: el.z - ln * t
    ball(g, (x, 0, el.z), (.20, .215, .195), SKIN, 8)
    limb(g, x, 0, [(z(-.02), .19, .205), (z(.14), .235, .26), (z(.30), .245, .265), (z(.60), .20, .22), (z(.88), .145, .175), (z(1.0), .125, .16), (z(1.05), .10, .13)], SKIN, 8)
    ball(g, (x, 0, wr.z), (.122, .158, .11), SKIN, 8)
    # cloth wraps then an iron bracer with spikes
    for i, t in enumerate((.20, .27, .34)):
        limb(g, x, 0, [(z(t - .035), .24, .26), (z(t), .268, .288), (z(t + .05), .245, .265)], mul(RED, (.95, 1.1, .85)[i]), 8, .25 + .2 * i)
    limb(g, x, 0, [(z(.40), .235, .255), (z(.43), .265, .285), (z(.66), .235, .255), (z(.86), .195, .225), (z(.90), .165, .195)], lambda i, j: (RUST, IRON, mul(IRON, .88), RUST)[i % 4], 8)
    s = Surf(g, x, 0)
    for t in (.45, .82):
        band(g, s, [(a, z(t)) for a in range(0, 360, 45)], .055, .016, RUST, True, step=22.5)
    for t, l in ((.52, .15), (.68, .13)):
        for a in (22, 67, 112, 157):
            p, _ = s.at(a, z(t), .0)
            d = V((p.x - x, p.y, 0)).normalized()
            spike(g, p, d * l + V((0, 0, .02)), .042, "#8d9196", 5)
    return g


def leg_upper(rig):
    hp, kn = rig.pivot["LeftUpperLeg"], rig.pivot["LeftLowerLeg"]
    x, ln = hp.x, hp.z - kn.z
    g = Geo()
    z = lambda t: hp.z - ln * t
    limb(g, x, 0, [(z(-.10), .16, .20, -.02, 0), (z(-.02), .29, .33, -.02, 0), (z(.20), .345, .385), (z(.50), .345, .375, .01, -.02), (z(.78), .30, .315), (z(.96), .265, .28), (z(1.03), .24, .26)], lambda i, j: mul(CLOTH, .92 + .2 * L.rnd(i, j)), 8)
    ball(g, (x, 0, kn.z), (.25, .27, .24), CLOTH, 8)
    # overlapping hide strips on the outside of the thigh
    hem = lambda k, m: (0, .14, .02, .17, .05, .12, 0)[k % 7]
    L.arc_shell(g, (x, 0), [(hp.z + .06, .33, .37), (hp.z - .25, .385, .43), (hp.z - .56, .42, .47)], 38, 142, 6, .045, lambda i, j: mul(HIDE, (1.08, .9)[j % 2]), hem)
    L.arc_shell(g, (x, 0), [(hp.z + .08, .37, .41), (hp.z - .26, .425, .47)], 52, 128, 4, .045, lambda i, j: mul(LEATHER, (1.1, .92)[j % 2]), lambda k, m: (.0, .10, .0, .10, 0)[k])
    s = Surf(g, x, 0)
    for a in (62, 82, 100, 118):
        p, _ = s.at(a, hp.z - .14)
        stud(g, p, V((p.x - x, p.y, 0)), .028, IRON)
    # patch and stitches
    shell(g, s, [z(.88), z(.72), z(.58)], -38, 24, .02, HIDE, 20, .03)
    return g


def leg_lower(rig):
    kn, an = rig.pivot["LeftLowerLeg"], rig.pivot["LeftFoot"]
    x, ln = kn.x, kn.z - an.z
    g = Geo()
    z = lambda t: kn.z - ln * t
    ball(g, (x, 0, kn.z), (.244, .264, .235), CLOTH, 8)
    limb(g, x, 0, [(z(0), .235, .255), (z(.15), .265, .29, 0, .01), (z(.27), .27, .29, 0, .01), (z(.31), .22, .24)], lambda i, j: mul(CLOTH, .92 + .2 * L.rnd(i, j)), 8)
    limb(g, x, 0, [(z(.26), .245, .27, 0, .02), (z(.45), .25, .28, 0, .03), (z(.75), .205, .235, 0, .015), (z(.95), .195, .225), (z(1.05), .18, .20)], lambda i, j: mul(LEATHER, (.95, 1.08)[j % 2]), 8)
    s = Surf(g, x, .01)
    fur(g, s, z(.33), FUR, 14, .24, .12, .08, .08, seed=6)
    # iron shin plate with ridge and spikes, held by straps
    for t in (.52, .80):
        band(g, s, [(a, z(t)) for a in range(0, 360, 30)], .075, .03, DARK, True, step=30)
    shell(g, s, [z(.98), z(.90), z(.62), z(.36), z(.28)], [-28, -46, -54, -50, -24], [28, 46, 54, 50, 24], [.05, .075, .085, .095, .08], lambda i, j, m: mul(IRON, (.85, 1.0, 1.15, 1.0, .85, .9)[j % 6]) if i in (1, 2) else RUST, 18, .05)
    s = Surf(g, x, .01)
    for t in (.46, .70):
        p, _ = s.at(0, z(t))
        spike(g, p, V((0, -.13, .03)), .05, "#8d9196", 5)
    return g


def foot(rig):
    an = rig.pivot["LeftFoot"]
    g = boot_foot(an, an.x, .72, .27, .235, LEATHER, DARK, IRON, .46)
    s = Surf(g, an.x, an.y)
    for i, a in enumerate((-22, 0, 22)):
        c, _ = Surf(g, an.x + .06, an.y - .50).at(a * 1.6 + 5, .20)
        spike(g, c, V((math.sin(math.radians(a * 1.6 + 5)), -math.cos(math.radians(a * 1.6 + 5)), .15)) * .10, .036, "#8d9196", 5)
    return g


def axe():
    """Toothed great axe: grip at the origin, haft along +Z, cutting edge towards +X."""
    g = Geo()
    W = "#6a4a2e"
    tube(g, [(0, 0, z) for z in (-1.15, -.6, -.2, .4, 1.0, 1.75)], [.046, .052, .048, .050, .054, .060], lambda i, j: mul(W, (.9, 1.1)[(i + j) % 2]), 6)
    for i in range(6):
        z = -.27 + i * .09
        loft(g, [ring((0, 0, z), .054, .054, 6), ring((0, 0, z + .045), .064, .064, 6), ring((0, 0, z + .09), .054, .054, 6)], LEATHER if i % 2 else HIDE)
    loft(g, [ring((0, 0, -1.16), .07, .07, 6), ring((0, 0, -1.24), .085, .085, 6), [(0, 0, -1.42)]], IRON)
    out = [(.05, 1.06), (.30, .92), (.52, .58), (.70, .52), (.83, .78), (.79, .90), (.90, 1.02), (.83, 1.14), (.92, 1.27), (.83, 1.40), (.86, 1.62), (.66, 1.90), (.46, 1.80), (.28, 1.52), (.05, 1.46)]

    def side(t, k):
        return [V((.05 + (a - .05) * (1 - (1 - k) * .30) if a > .5 else a, t, 1.25 + (z - 1.25) * (1 - (1 - k) * .22))) for a, z in out]
    n = len(out)
    edge = [V((a, 0, z)) for a, z in out]
    loft(g, [side(-.055, .0), edge, side(.055, .0)], lambda i, j: "#aeb2b6" if 3 <= j <= 11 else IRON2)
    # hammered plate, holes and binding
    for s in (1, -1):
        prism(g, [V((a, s * .05, z)) for a, z in ((.08, 1.10), (.34, 1.02), (.50, 1.26), (.34, 1.50), (.08, 1.42))], V((0, s * .028, 0)), IRON, .12, RUST)
        for a, z in ((.18, 1.16), (.18, 1.36), (.38, 1.26)):
            stud(g, (a, s * .078, z), (0, s, 0), .03, RUST)
    loft(g, [ring((0, 0, .98), .085, .085, 7), ring((0, 0, 1.02), .10, .10, 7), ring((0, 0, 1.50), .10, .10, 7), ring((0, 0, 1.55), .08, .08, 7)], IRON2)
    spike(g, V((-.06, 0, 1.26)), V((-.42, 0, .02)), .10, IRON, 5, tip="#a9adb2", bend=V((-.02, 0, -.20)))
    spike(g, V((0, 0, 1.70)), V((0, 0, .32)), .06, IRON, 5, tip="#a9adb2")
    for i in range(3):
        z = .72 + i * .07
        torus(g, (0, 0, z), (.12 * (-1) ** i, 0, 1), .062, .018, DARK, 7)
    # bone charm on a cord
    tube(g, [(-.05, 0, .78), (-.10, -.05, .62), (-.10, -.05, .50)], [.010] * 3, DARK, 4)
    spike(g, V((-.10, -.05, .52)), V((0, 0, -.16)), .03, BONE, 5, bend=V((-.04, 0, 0)))
    return g


def build():
    rig = Rig(SCALES)
    P = {"Head": head(rig), "UpperTorso": torso(rig), "LowerTorso": pelvis(rig)}
    M = {"LowerArm": arm_lower(rig), "UpperLeg": leg_upper(rig), "LowerLeg": leg_lower(rig), "Foot": foot(rig)}
    for k, g in M.items():
        P["Left" + k], P["Right" + k] = g, g.mirrored()
    P["LeftUpperArm"] = shoulder_left(rig, arm_upper(rig))
    P["RightUpperArm"] = shoulder_right(rig, arm_upper(rig)).mirrored()
    K = 1.36
    wr = V((rig.centre["LeftUpperArm"].x, 0, rig.pivot["LeftHand"].z))
    P["LeftHand"] = hand(wr, K, SKIN, "relaxed", None, 1.06, 1.18, DARK, CLAW)
    P["RightHand"] = hand(wr, K, SKIN, "grip", None, 1.06, 1.18, DARK, CLAW).mirrored()
    return dict(rig=rig, parts=P, k=K, wrist=wr,
                weapons=[dict(name="Weapon_ToothedGreatAxe", geo=axe(), hand="RightHand", tilt=0, roll=165)],
                stance={"LeftUpperArm": (4, -17, 0), "LeftLowerArm": (-28, 4, 0), "LeftHand": (0, 8, 0),
                        "RightUpperArm": (14, -20, 0), "RightLowerArm": (-84, 0, 28), "RightHand": (6, 0, 0),
                        "LeftUpperLeg": (-5, -9, 8), "LeftLowerLeg": (5, 2, 0), "RightUpperLeg": (3, -9, 10), "RightLowerLeg": (4, 2, 0), "LeftFoot": (0, 7, 0), "RightFoot": (-7, 7, 0), "Head": (0, 0, -8)})
