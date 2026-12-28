"""Toy-brick style human knight after the owner's own title art and design sheets: block head with a simple face, snap-on wig, layered steel
pauldrons with gold rims, blue scarf, lion tabard, square buckle, smooth closed fists, broad sword. Studs, feet z = 0, front -Y,
left +X. The figure is built by hand from the blocks of toy_lib; no mesh, texture or traced picture is used."""
import math

import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import toy_lib as T
from lowpoly_body import Rig
from toy_lib import A, Block, ball, box, frame, gem, mirror, mix, plate, sheet, step, sweep, unit

DESC = "Toy-brick style human knight: block head with evenly rounded edges, plain black oval eyes, angled brows and a smirk, solid brown toy wig of big leaf-shaped clumps, layered steel pauldrons with gold rims, blue scarf, blue tabard with a golden lion head, belt with a square buckle, steel arm and leg plates, smooth closed fists with a blocky thumb, big boots and a broad sword; vertex colours, one material."
SCALES = {"Head": (1.22, 1.16, 1.16), "UpperTorso": (1.0, 1.0, 1.04), "LowerTorso": (.98, 1.0, 1.04), "UpperArm": (.80, 1.0, .80),
          "LowerArm": (.80, .95, .80), "Hand": (.62, 1.7, .60), "UpperLeg": (.88, .80, .90), "LowerLeg": (.88, .74, .90), "Foot": (.95, 1.5, 1.35)}
SKIN, INK, BROW = "#f0ab74", "#17100e", "#3a1e13"
HAIR0, HAIR1, HAIR2 = "#381b0e", "#5e3219", "#7a4623"      # gaps, clumps, tips
BLUE, BLUE2 = "#183f9c", "#12317c"
GOLD, GOLD2 = "#de9626", "#a2661a"
STEEL, STEEL2, STEEL3 = "#82838b", "#5d5e66", "#a8a9b0"
DARK, DARK2, COAT = "#372822", "#2a1f1b", "#4a3c34"
LEATHER, LEATHER2, GLOVE = "#743f20", "#4a2817", "#4b392f"
BOOT, SOLE = "#6a3c20", "#2a1b14"


def rivet(p, n, r, col=GOLD, h=.55):
    return ball(p, (r, r, r * h), col, 8, 6, 2.0, frame(n, (0, 0, 1) if abs(unit(A(n, float))[2]) < .9 else (0, 1, 0)))


def on(comps, y):
    """Ornaments built flat in the XZ plane, laid on a surface y(x, z)."""
    for q in comps:
        q.v[:, 1] += y(q.v[:, 0], q.v[:, 2])
    return comps


# ---------------------------------------------------------------- head
def skull(rig):
    """A plain brick: straight walls, the same small round on every edge."""
    z = rig.pivot["Head"].z
    return Block([(z + .07, 0, 0, .715, .650, .17), (z + 1.40, 0, 0, .715, .650, .17)])


def head(rig):
    z0, b = rig.pivot["Head"].z, skull(rig)
    out = [b.solid(SKIN, bevel=.18, top=.17, m=5, arc=8, flat=4, seg=7), Block([(z0 - .22, 0, .02, .42, .40, .14), (z0 + .16, 0, .02, .42, .40, .14)]).solid(SKIN, bevel=.02, m=2)]
    y = lambda x, z: b.y(x, z)  # noqa: E731
    eye, face = z0 + .70, []
    t = np.linspace(0, 2 * math.pi, 28, endpoint=False)
    oval = lambda x, z, w, h: np.stack([x + w * np.sign(np.cos(t)) * np.abs(np.cos(t)) ** .86, z + h * np.sign(np.sin(t)) * np.abs(np.sin(t)) ** .86], 1)  # noqa: E731
    for s in (-1, 1):
        face.append(plate([oval(s * .238, eye, .078, .132)], .016, .010, INK))
        # thick angled brow: high outside, low inside, blunt ends
        q = A([(.070, .122), (.088, .222), (.250, .300), (.455, .345), (.472, .248), (.262, .192)])
        q[:, 0] *= s
        face.append(plate([[(x, eye + z) for x, z in (q if s > 0 else q[::-1])]], .030, .014, BROW))
    # one smirk line, higher at his left corner
    m = [(-.225, -.252), (-.125, -.283), (.01, -.294), (.140, -.272), (.240, -.222)]
    face.append(sweep([(x, 0, eye + z) for x, z in m], .0155, .013, (0, -1, 0), INK, 8, 22, 2.4, ends=.04))
    out += [ball((q * .715, .08, z0 + .56), (.055, .085, .115), SKIN, 14, 10, 2.4) for q in (-1, 1)]
    return out + on(face, y)


def wig(rig, pal=None, ns=12, mscale=1.0):
    """(components, lock) of a snap-on toy wig; pal = (gaps, clumps, tips) colours. The wig is a solid shell whose edge runs from the temples down to the nape, and big creased leaf clumps in
    three tiers around a whorl at the crown. The parting sits over his left eye; face, jaw and cheeks stay free."""
    z0 = rig.pivot["Head"].z
    h0, h1, h2 = pal or (HAIR0, HAIR1, HAIR2)
    out = [Block([(z0 + 1.27, 0, .095, .765, .630, .20), (z0 + 1.53, 0, .095, .765, .630, .20)]).solid(mix(h0, h1, .35), bevel=.04, top=.17, m=2, arc=6, seg=5),
           Block([(z0 + .26, 0, .57, .765, .165, .12), (z0 + .70, 0, .46, .775, .275, .16), (z0 + 1.30, 0, .24, .775, .490, .18)]).solid(mix(h0, h1, .35), bevel=.06, m=5, arc=5, seg=3)]
    C = A([0, 0, z0 + .76])                                 # the clumps lie on a softer copy of the brick, so they bend evenly
    s = ball(C - [0, 0, .02], (.750, .690, .74), SKIN, 64, 40, 5.0)
    bv = BVHTree.FromPolygons(s.v.tolist(), s.f)

    def at(az, el, off):
        a, e = math.radians(az), math.radians(el)
        d = A([math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)])
        return A(bv.ray_cast(Vector(C), Vector(d))[0]) + d * off, d

    def lock(path, w, h, m=15, peak=.45, start=.45, sharp=2.0):
        """path: (azimuth, elevation, height over the brick), azimuth 0 front, 90 his left. A leaf: broad, creased, pointed."""
        m = max(6, int(round(m * mscale)))
        q = [at(*p) for p in path]
        pts, nn = A([p for p, _ in q]), []
        for d, t in zip([d for _, d in q], unit(np.gradient(pts, axis=0))):
            d = d - t * (d @ t)                             # where a tip runs straight outwards the last side stays up
            nn.append(unit(d + (.5 * (nn[-1] - t * (nn[-1] @ t)) if nn else 0)))
        prof = lambda k: np.where(k < peak, start + (1 - start) * np.sin(np.pi / 2 * k / peak), np.clip(1 - (np.maximum(k - peak, 0) / (1 - peak)) ** sharp, 0, 1))  # noqa: E731
        g = sweep(pts, lambda k: w * prof(k) + .003, lambda k: h * prof(k) + .003, nn,
                  lambda k: mix(mix(h0, h1, step(-.35, .25, k)), h2, step(.35, 1, k)), ns, m, 2.3, flat=.30, ridge=.36)
        rows = g.v[:ns * m].reshape(m, ns, 3)                # a shallow hollow on each side of the middle
        mid = ns // 4
        for j in (mid - 1, mid + 1):
            rows[:, j] += (.5 * (rows[:, 0] + rows[:, ns // 2]) - rows[:, mid]) * .10
        g.sharp = 60
        out.append(g)
    return out, lock


def tousled(lock):
    """The owner's tousled brown flicks: calls lock() for every leaf."""
    # lower tier: straight leaves along the nape, rising towards the ears
    for az, el, f in ((180, -46, 1), (158, -44, 1), (202, -44, -1), (137, -40, 1), (223, -40, -1), (115, -32, 1), (245, -32, -1)):
        lock([(az, 14, .05), (az, -12, .09), (az + f, el + 14, .10), (az + 4 * f, el, .13)], .20, .13, 12)
    # middle tier
    for az, el, f in ((170, -18, 1), (143, -14, 1), (198, -15, -1), (224, -10, -1), (113, -10, 1), (250, -10, -1)):
        lock([(az - 3 * f, 46, .07), (az, 26, .13), (az + 2 * f, 6, .15), (az + 9 * f, el, .36 if abs(az - 180) > 60 else .27)], .25, .15)
    # upper tier from the whorl
    for az, el, f in ((184, 12, 1), (150, 18, 1), (218, 18, -1), (120, 22, 1)):
        lock([(180 + .3 * (az - 180), 78, .10), (az, 60, .19), (az + 2 * f, 38, .22), (az + 9 * f, el, .36)], .29, .16)
    # his right: layers that sweep back over the temple, tips curl out and up
    lock([(-66, 24, .02), (-74, 8, .08), (-80, -10, .12), (-82, -25, .20)], .17, .13)
    lock([(-64, 44, .03), (-82, 26, .13), (-95, 6, .20), (-107, -9, .29), (-117, -18, .44)], .25, .16, 18)
    lock([(-10, 72, .08), (-60, 60, .22), (-94, 40, .28), (-108, 20, .34), (-119, 8, .46), (-126, 1, .62)], .29, .18, 20)
    lock([(20, 72, .08), (-40, 78, .26), (-98, 62, .32), (-114, 42, .41), (-122, 31, .55), (-127, 26, .72)], .29, .18, 20)
    # fringe: four arched leaves from the parting across his right forehead, points hooked
    lock([(26, 46, .06), (12, 53, .18), (-6, 45, .21), (-18, 31, .19), (-21, 18, .17), (-16, 9, .20)], .17, .15, 20, start=.60)
    lock([(26, 50, .07), (4, 58, .22), (-20, 47, .23), (-36, 30, .20), (-42, 12, .17), (-38, 1, .21)], .20, .16, 20, start=.60)
    lock([(26, 55, .07), (-4, 63, .24), (-38, 49, .25), (-58, 29, .23), (-68, 9, .22), (-69, -7, .30)], .24, .17, 22, start=.60)
    lock([(26, 62, .07), (-20, 68, .25), (-64, 48, .28), (-82, 27, .27), (-92, 9, .28), (-102, -4, .42), (-109, -10, .62)], .27, .18, 22, start=.60)
    # his left: leaves from the parting over the temple, stepped tips to the outside
    lock([(20, 47, .06), (32, 49, .19), (46, 37, .20), (57, 19, .18), (62, 4, .19), (59, -5, .23)], .19, .15, 20, start=.60)
    lock([(22, 52, .07), (44, 56, .22), (64, 39, .23), (76, 18, .22), (84, 0, .25), (91, -11, .40), (97, -15, .60)], .24, .17, 22, start=.60)
    lock([(22, 62, .08), (62, 66, .24), (86, 45, .27), (96, 25, .27), (107, 8, .37), (115, 0, .54)], .27, .18, 20, start=.60)
    lock([(24, 72, .08), (78, 78, .25), (102, 58, .30), (114, 38, .38), (122, 27, .52), (127, 22, .68)], .28, .17, 20)
    lock([(66, 34, .05), (78, 14, .12), (88, -8, .15), (98, -22, .24), (105, -28, .36)], .19, .14)
    lock([(66, 22, .02), (74, 6, .08), (79, -12, .11), (81, -27, .18)], .15, .12)
    # crown: one lifts off and curls to his right, a short one stands up beside it
    lock([(22, 54, .08), (4, 68, .26), (-50, 80, .35), (-84, 66, .42), (-94, 52, .56), (-95, 47, .76)], .27, .18, 24, .50, start=.55)
    lock([(24, 60, .08), (30, 78, .28), (-110, 84, .40), (-104, 72, .56), (-100, 68, .76)], .21, .16, 18, .50, start=.55)


def hair(rig):
    out, lock = wig(rig)
    tousled(lock)
    return out


# ---------------------------------------------------------------- lion head emblem
def lion(cx, cz, k):
    """Relief in the XZ plane: a mane of flowing pointed locks behind a raised face with brows, eyes, muzzle and beard."""
    P = lambda x, z: (cx + x * k, 0, cz + z * k)  # noqa: E731
    out, HI, FACE, LINE = [], "#f6bd48", "#ffce62", "#1b2f6e"
    q = lambda pts, d, col, b=.007: out.append(plate([[P(x, z)[::2] for x, z in pts]], d, b, col, 1))  # noqa: E731
    both = lambda pts: [*pts, *[(-x, z) for x, z in pts[::-1] if abs(x) > 1e-6]]  # noqa: E731

    def tuft(pts, w, h, col):
        for s in (-1, 1):
            out.append(sweep([P(s * x, z) for x, z in pts], lambda q: w * k * np.clip(1 - np.maximum(q - .3, 0) ** 2 / .49, 0, 1) + .001,
                             lambda q: h * (1 - .8 * q ** 2), (0, -1, 0), col, 8, 8, 2, ridge=.4))
    q(both([(0, .42), (.26, .40), (.42, .14), (.40, -.16), (.24, -.46), (0, -.66)]), .012, GOLD2)
    # outer locks: rise from the brow, fall down the sides and close to a point under the chin
    for pts in ([(.04, .30), (.10, .52), (.24, .66)], [(.14, .30), (.32, .46), (.50, .50)], [(.22, .22), (.46, .28), (.62, .18)], [(.26, .10), (.50, .08), (.62, -.10)],
                [(.26, -.04), (.46, -.12), (.52, -.34)], [(.22, -.18), (.36, -.32), (.38, -.56)], [(.12, -.28), (.22, -.48), (.20, -.74)]):
        tuft(pts, .125, .034, GOLD)
    for pts in ([(.03, .26), (.13, .42), (.30, .50)], [(.16, .22), (.34, .30), (.46, .24)], [(.21, .08), (.37, .08), (.45, -.06)], [(.20, -.06), (.33, -.14), (.36, -.30)], [(.14, -.18), (.24, -.32), (.24, -.50)]):
        tuft(pts, .105, .052, HI)
    out.append(sweep([P(0, -.26), P(0, -.60), P(0, -.88)], lambda q: .13 * k * (1 - q ** 2) + .001, .050, (0, -1, 0), HI, 8, 8, 2, ridge=.4))
    q(both([(0, .33), (.13, .31), (.245, .19), (.235, .04), (.160, -.10), (.175, -.22), (.100, -.33), (0, -.35)]), .070, FACE)
    q(both([(0, .30), (.060, .24), (.055, .02), (.085, -.08), (0, -.11)]), .088, "#ffdd84")
    for s in (-1, 1):
        o = lambda pts: [(s * x, z) for x, z in (pts if s > 0 else pts[::-1])]  # noqa: E731
        q(o([(.060, .040), (.080, .090), (.205, .135), (.215, .085), (.140, .035)]), .082, LINE, .004)
        q(o([(.050, .105), (.050, .175), (.215, .250), (.250, .175), (.120, .135)]), .094, GOLD2, .008)
        q(o([(.010, -.190), (.020, -.160), (.130, -.215), (.150, -.265), (.110, -.250)]), .082, LINE, .004)
    q([(-.080, -.045), (.080, -.045), (.060, -.105), (.014, -.140), (.012, -.190), (-.012, -.190), (-.014, -.140), (-.060, -.105)][::-1], .100, LINE, .004)
    q(both([(0, -.260), (.075, -.275), (.055, -.370), (0, -.460)]), .086, GOLD, .008)
    return out


# ---------------------------------------------------------------- torso
def torso(rig):
    w = rig.pivot["UpperTorso"].z
    b = Block([(w - .10, 0, 0, .86, .50, .17), (w + .30, 0, 0, .90, .52, .18), (w + 1.00, 0, 0, 1.00, .56, .20), (w + 1.42, 0, 0, .98, .54, .20), (w + 1.66, 0, 0, .84, .46, .20)])
    out = [b.solid(DARK, bevel=.05, top=.16, m=7, flat=4),
           b.solid(COAT, w + .30, w + 1.50, .035, .035, m=6, flat=4),
           b.solid(GOLD2, w + .295, w + .355, .050, .02, m=2, seg=2)]
    # tabard front and back with raised gold borders
    for s in (-1, 1):
        f = lambda x, z, off=.055, s=s: np.stack([x, b.y(x, z, s) + s * off, z], -1)  # noqa: E731
        hw = lambda z: .56 + .06 * (z - w) / 1.5  # noqa: E731
        o = (0, s, 0)
        z0, z1 = w - .06, w + 1.38
        out.append(sheet(lambda u, v: f((2 * u - 1) * hw(z0 + (z1 - z0) * v), z0 + (z1 - z0) * v), .045, BLUE, o, .03, 8, 9, -.09))
        for q in (-1, 1):
            out.append(sheet(lambda u, v: f(q * (hw(z0 + (z1 - z0) * v) - .015 + .095 * u), z0 + (z1 - z0) * v), .080, GOLD, o, .022, 2, 8, -.09))
    out += on(lion(0, w + .80, .72), lambda x, z: b.y(x, z) - .098)
    # scarf: two slim rolls below the jaw, sagging at the front, and one fold laid across
    for k, (rx, ry, y, z, sag, r, h, c) in enumerate(((.74, .58, -.02, 1.43, .13, .16, .130, BLUE2), (.70, .58, -.02, 1.62, .05, .170, .130, BLUE))):
        t = np.radians(np.linspace(0, 360, 24, endpoint=False))
        sq = (np.abs(np.sin(t)) ** 3 + np.abs(np.cos(t)) ** 3) ** (-1 / 3)
        fr = np.clip(np.cos(t), 0, 1)
        pts = np.stack([rx * np.sin(t) * sq, y - (ry + .07 * fr) * np.cos(t) * sq, w + z - sag * fr + .02 * np.sin(3 * t + k)], 1)
        nn = np.stack([.6 * np.sin(t), -.6 * np.cos(t), 0 * t + .8], 1)
        out.append(sweep(pts, lambda q, r=r, k=k: r * (1 + .10 * np.sin(q * 31 + 2 * k)), lambda q, h=h, k=k: h * (1 + .08 * np.cos(q * 25 + k)), nn, c, 12, 38, 2.6, True, ridge=.18))
    fold = [(-.72, -.34, 1.60), (-.40, -.66, 1.50), (.05, -.77, 1.38), (.44, -.72, 1.32), (.80, -.42, 1.42)]
    out.append(sweep([(x, y, w + z) for x, y, z in fold], lambda q: .13 * np.sin(np.pi * np.clip(q, .02, .98)) ** .5, lambda q: .09 * np.sin(np.pi * np.clip(q, .02, .98)) ** .5, [(-.6, -.7, .5), (-.3, -.9, .4), (0, -1, .35), (.3, -.9, .4), (.6, -.7, .5)], BLUE, 12, 26, 2.4))
    # knot and tail on the back
    out.append(box((.30, .66, w + 1.52), (.15, .10, .13), .07, BLUE))
    out.append(sheet(lambda u, v: np.stack([.30 + (2 * u - 1) * (.11 + .07 * (1 - v)) + .10 * (1 - v), .70 + .03 * np.sin(v * 5) + 0 * u, w + .72 + .80 * v], -1), .05, BLUE, (0, 1, 0), .03, 4, 8, -.05))
    return out


def star(cx, cz, r, k=.36):
    a = [math.pi / 2 - i * math.pi / 4 for i in range(8)]
    return [(cx + (r if i % 2 == 0 else r * k) * math.cos(q), cz + (r if i % 2 == 0 else r * k) * math.sin(q)) for i, q in enumerate(a)]


def pelvis(rig):
    w, hp = rig.pivot["UpperTorso"].z, rig.pivot["LeftUpperLeg"].z
    b = Block([(hp - .16, 0, 0, .86, .50, .18), (w + .04, 0, 0, .87, .50, .17)])
    out = [b.solid(DARK2, bevel=.10, top=.03, m=3)]
    bz = w - .02
    belt = Block([(bz - .17, 0, 0, .97, .635, .20), (bz + .17, 0, 0, .97, .635, .20)])
    out.append(belt.solid(LEATHER, bevel=.035, m=3, flat=4))
    for z in (-.115, .115):
        out.append(belt.solid(LEATHER2, bz + z - .014, bz + z + .014, .010, .008, m=2, seg=2))
    for x in (-.62, .62):
        for s in (-1, 1):
            out.append(box((x, s * .645, bz), (.085, .035, .195), .025, LEATHER2))
            out.append(rivet((x, s * .680, bz), (0, s, 0), .036))
    # square gold buckle with a raised diamond
    y = -.655
    sq = lambda r: [(-r, bz - r), (r, bz - r), (r, bz + r), (-r, bz + r)]  # noqa: E731
    q = [plate([sq(.235), sq(.165)], .055, .020, GOLD, 2), plate([sq(.19)], .022, .006, GOLD2, 1), gem(star(0, bz, .160, .42), .060, "#ffc850", .02)]
    q[0].v[:, 1] += y - .02
    q[1].v[:, 1] += y
    q[2].v[:, 1] += y - .018
    out += q
    # lower half of the tabard, front and back, hanging clear of the thighs
    for s in (-1, 1):
        z1, z0 = bz - .10, hp - .60
        f = lambda x, z, off=0.0, s=s: np.stack([x, s * (.56 + .16 * (z1 - z) / (z1 - z0) + off) + 0 * x, z], -1)  # noqa: E731
        hw = lambda z: .50 + .05 * (z1 - z) / (z1 - z0)  # noqa: E731
        o = (0, s, 0)
        out.append(sheet(lambda u, v: f((2 * u - 1) * hw(z0 + (z1 - z0) * v), z0 + (z1 - z0) * v), .035, BLUE, o, .03, 6, 6, -.035))
        for q in (-1, 1):
            out.append(sheet(lambda u, v: f(q * (hw(z0 + (z1 - z0) * v) - .05 + .095 * u), z0 + (z1 - z0) * v), .065, GOLD, o, .022, 2, 6, -.055))
        out.append(sheet(lambda u, v: f((2 * u - 1) * .595, z0 - .03 + .10 * v), .072, GOLD, o, .022, 6, 2, -.060))
    return out


# ---------------------------------------------------------------- limbs (left side)
def pauldron(L, D, H, col, t=0.0, p=2.7, m=11, n=22):
    """A quarter of a rounded block: open side towards the neck at x = 0, dome over the arm up to x = L; closed underneath."""
    rows = []
    for a in np.linspace(0, math.pi / 2, m):
        x, k = L * math.sin(a) ** (2 / p), max(math.cos(a), .02) ** (2 / p)
        e = np.linspace(0, math.pi, n)
        top = np.stack([0 * e + x, -D * k * np.sign(np.cos(e)) * np.abs(np.cos(e)) ** (2 / p), H * k * np.sin(e) ** (2 / p)], 1)
        low = np.stack([0 * e[:5] + x, np.linspace(D * k, -D * k, 7)[1:-1], 0 * e[:5] - t], 1)
        rows.append(np.vstack([top, low]))
    return T.grid(A(rows), col)


def dip(D, L, d):
    """The front and back corners next to the neck hang lower, so the two gold rims meet in a point."""
    def fn(v):
        q = v.copy()
        q[:, 2] -= d * np.clip(np.abs(v[:, 1]) / D, 0, 1.2) ** 2 * np.clip(1 - v[:, 0] / L, 0, 1)
        return q
    return fn


def arm_upper(rig):
    x, sh, el = rig.centre["LeftUpperArm"].x, rig.pivot["LeftUpperArm"].z, rig.pivot["LeftLowerArm"].z
    b = Block([(el - .26, x, 0, .335, .345, .15), (sh + .02, x, 0, .345, .365, .15)])
    out = [b.solid(DARK, bevel=.24, top=.12, m=5, seg=5), b.solid(STEEL2, el + .13, el + .36, .040, .03, m=2), b.solid(GOLD2, el + .115, el + .165, .055, .018, m=2, seg=2)]
    m = Matrix.Translation((.69, 0, sh - .10)) @ Matrix.Rotation(math.radians(13), 4, "Y")
    # two lames below, the big dome on top; every layer has its own rim
    for L, D, H, z, x0, col, rim, rw, rh in ((1.13, .60, .44, -.31, .10, STEEL2, GOLD2, .035, .045), (1.20, .70, .66, -.02, .0, STEEL, GOLD, .060, .090)):
        p = 2.7
        a = np.r_[np.linspace(0, 1, 15) ** 1.0 * math.pi / 2]
        q = np.stack([L * np.sin(a) ** (2 / p), -D * np.cos(a) ** (2 / p), 0 * a], 1)
        low = np.vstack([q, q[-2::-1] * [1, -1, 1]])
        e = np.linspace(0, math.pi, 21)
        arch = np.stack([0 * e, -D * np.sign(np.cos(e)) * np.abs(np.cos(e)) ** (2 / p), H * np.sin(e) ** (2 / p)], 1)
        nl = unit(low * [1 / L ** 2, 1 / D ** 2, 0] + [1e-6, 0, 0])
        na = unit(arch * [0, 1 / D ** 2, 1 / H ** 2] + [0, 0, 1e-6])
        g = [pauldron(L, D, H, col), sweep(low + [0, 0, rh * .6], rh, rw, nl, rim, 12, 40, 5, ends=.02)]
        if rim == GOLD:
            g.append(sweep(arch + [rh * .55, 0, 0], rh, rw, na, rim, 12, 34, 5, ends=.02))
            # raised seam at half height: the dome reads as two layered plates
            k = (1 - .62 ** p) ** (1 / p)
            g.append(sweep(low * [k, k, 1] + [0, 0, .62 * H], .040, .036, unit(nl + [0, 0, .9]), STEEL3, 10, 36, 4, ends=.02))
            # inner step of the dome: a thin raised ridge that follows the lower rim
            g.append(sweep(low * [.985, .985, 1] + [0, 0, rh * 1.75], .028, .030, nl, STEEL3, 8, 36, 2.6, ends=.02))
            for i in range(7):
                d = math.radians(12 + 26 * i)
                k = (abs(math.sin(d) / L) ** p + abs(math.cos(d) / D) ** p) ** (-1 / p)
                c = A([k * math.sin(d), -k * math.cos(d), rh * .6])
                n = unit(A([c[0] / L ** 2, c[1] / D ** 2, 0]))
                g.append(rivet(c + n * rw, n, .036, "#ffc850"))
            for i in (4, 7, 10, 13, 16):
                g.append(rivet(arch[i] + na[i] * rw + [rh * .55, 0, 0], na[i], .034, "#ffc850"))
        for c in g:
            c.bend(dip(D, L, .24)).bend(lambda v, x0=x0, z=z: v + A([x0, 0, z])).move(m)
        out += g
    return out


def arm_lower(rig):
    x, el, wr = rig.centre["LeftUpperArm"].x, rig.pivot["LeftLowerArm"].z, rig.pivot["LeftHand"].z
    out = [Block([(wr - .08, x, 0, .27, .29, .13), (el + .24, x, 0, .325, .335, .15)]).solid(DARK, bevel=.05, top=.24, m=4, seg=5)]
    v = Block([(wr + .02, x, 0, .390, .410, .12), (el - .10, x, 0, .345, .360, .12)])
    out.append(v.solid(STEEL, wr + .06, el - .10, 0, .03, m=4, arc=3))
    out += [v.solid(GOLD, wr + .02, wr + .15, .050, .035, m=2, arc=3), v.solid(GOLD, el - .185, el - .07, .045, .032, m=2, arc=3)]
    # raised outer plate with four rivets
    z0, z1 = wr + .13, el - .165
    zc, hz = (z0 + z1) / 2, (z1 - z0) / 2
    out.append(box((x + .372, 0, zc), (.045, .20, hz), .02, STEEL3))
    out.append(box((x, -.392, zc), (.16, .035, hz), .02, STEEL3))
    for y in (-.14, .14):
        for z in (-hz + .07, hz - .07):
            out.append(rivet((x + .415, y, zc + z), (1, 0, 0), .028, STEEL2))
    return out


def hand(rig):
    """Left hand as a closed toy fist: one smooth rounded block without finger segments, a blocky thumb hooked over its inner
    front edge and a short glove cuff. The weapon grip runs through it along Y at wrist z -.435."""
    x, wr = rig.centre["LeftUpperArm"].x, rig.pivot["LeftHand"].z
    P = lambda a, b, c: (x + a, b, wr + c)  # noqa: E731
    taper = lambda v: v * (1 - .10 * np.clip(-v[:, 2:] / .27, -1, 1)) ** [1, 1, 0]  # noqa: E731
    out = [box(P(0, 0, -.06), (.265, .275, .13), .06, "#3c2d26", seg=4),
           box(P(0, .035, -.385), (.270, .255, .275), .075, GLOVE, seg=6, shape=taper),
           box(P(-.225, -.120, -.315), (.100, .105, .185), .060, GLOVE, frame((.06, -.22, 1), (0, 1, 0)), 5)]
    return out


def leg_upper(rig):
    x, hp, kn = rig.pivot["LeftUpperLeg"].x, rig.pivot["LeftUpperLeg"].z, rig.pivot["LeftLowerLeg"].z
    b = Block([(kn - .24, x, 0, .375, .385, .15), (kn + .30, x, 0, .410, .430, .16), (hp + .16, x, 0, .400, .430, .16)])
    out = [b.solid(DARK2, bevel=.22, top=.10, m=5, seg=5)]
    # coat skirt on the outside of the thigh with a gold border, moves with the leg
    k = Block([(hp - .50, x + .045, 0, .475, .530, .18), (hp + .24, x - .005, 0, .425, .480, .18)])
    out += [k.solid(COAT, bevel=.03, top=.10, m=4), k.solid(GOLD, hp - .51, hp - .41, .025, .025, m=2)]
    return out


def leg_lower(rig):
    x, kn, an = rig.pivot["LeftUpperLeg"].x, rig.pivot["LeftLowerLeg"].z, rig.pivot["LeftFoot"].z
    out = [Block([(an - .05, x, 0, .34, .36, .14), (kn + .22, x, 0, .365, .375, .15)]).solid(DARK2, bevel=.05, top=.22, m=4, seg=5)]
    b = Block([(an - .10, x, .01, .395, .420, .15), (an + .38, x, .01, .440, .460, .16)])
    out += [b.solid(BOOT, bevel=.04, m=4), b.solid(LEATHER2, an + .27, an + .40, .035, .035, m=2)]
    # knee and shin plate: steel shield with a gold frame and a diamond on the knee
    fr = lambda z: -.42 - .10 * step(kn + .20, kn - .02, z) - .03 * step(kn - .10, kn - .42, z)  # noqa: E731
    z0, z1 = an + .10, kn + .20
    f = lambda u, v: np.stack([x + (2 * u - 1) * (.25 + .075 * v), fr(z0 + (z1 - z0) * v) + .09 * np.abs(2 * u - 1) ** 2, z0 + (z1 - z0) * v], -1)  # noqa: E731
    out.append(sheet(f, .055, STEEL, (0, -1, 0), .03, 6, 8, -.10))
    e = np.linspace(0, 1, 7)
    for q in ((f(0 * e + .04, e), .044), (f(0 * e + .96, e), .044), (f(e, 0 * e + .04), .050), (f(e, 0 * e + .96), .050)):
        out.append(sweep(q[0] + [0, -.045, 0], q[1], .040, (0, -1, 0), GOLD, 10, 16, 5, ends=.06))
    g = gem([(0, -.15), (.095, 0), (0, .15), (-.095, 0)], .060, "#f4b840", .03)
    return out + [q.bend(lambda v: v + A([x, float(fr(kn - .02)) - .055, kn - .03])) for q in [g]]


def foot(rig):
    x, an = rig.pivot["LeftUpperLeg"].x, rig.pivot["LeftFoot"].z
    fx = x + .02
    out = [Block([(0, fx, -.19, .480, .690, .24), (.15, fx, -.19, .490, .700, .25)]).solid(SOLE, bevel=.03, m=2, flat=4),
           Block([(.12, fx, -.19, .455, .665, .23), (.34, fx, -.17, .440, .630, .23), (.46, fx, -.13, .420, .575, .22)]).solid(BOOT, bevel=.02, top=.15, m=4, arc=6, flat=4, seg=5),
           Block([(.30, x, .06, .385, .410, .17), (an + .20, x, .03, .375, .395, .16)]).solid(BOOT, bevel=.03, m=3)]
    # steel toe cap with a gold edge, instep strap with a square buckle, heel plate
    out += [Block([(.13, fx, -.635, .485, .260, .22), (.42, fx, -.600, .450, .225, .20)]).solid(LEATHER2, bevel=.02, top=.17, m=3, arc=6, seg=5),
            Block([(.13, fx, -.385, .496, .055, .04), (.455, fx, -.385, .456, .055, .04)]).solid(GOLD, bevel=.018, top=.025, m=2, arc=2, flat=1, seg=2),
            Block([(.13, fx, -.12, .478, .085, .04), (.52, fx, -.12, .435, .085, .04)]).solid(LEATHER2, bevel=.02, top=.05, m=2, arc=2, seg=2),
            Block([(.13, fx, .40, .475, .125, .10), (.36, fx, .36, .43, .11, .10)]).solid(LEATHER2, bevel=.03, m=2)]
    g = [plate([[(-.085, -.085), (.085, -.085), (.085, .085), (-.085, .085)], [(-.045, -.045), (.045, -.045), (.045, .045), (-.045, .045)]], .03, .012, GOLD, 1)]
    m = Matrix.Translation((fx + .465, -.12, .30)) @ Matrix.Rotation(math.radians(90), 4, "Z")
    return out + [q.move(m) for q in g]


# ---------------------------------------------------------------- weapon
def sword():
    """Broad straight sword: grip centre at the origin, blade along +Z, wide side in X, flat side in Y."""
    out = []
    z0, z1, z2 = .40, 2.75, 3.35
    # six-sided blade: a flat middle and two wide bevels
    sec = lambda w, i, t: A([(w, 0), (i, -t), (-i, -t), (-w, 0), (-i, t), (i, t)])  # noqa: E731
    rows = [np.c_[sec(w, i, t), np.full(6, z)] for z, w, i, t in ((z0, .300, .125, .070), (1.2, .290, .120, .066), (2.0, .280, .115, .062), (z1, .270, .105, .058), (3.05, .155, .050, .040), (z2, .006, .002, .003))]
    g = T.grid(A(rows), STEEL3)
    g.sharp = 12
    out.append(g.tint(lambda v, c: mix("#8f949f", "#c6cad2", step(.10, .30, np.abs(v[:, 0])))))
    # guard: one faceted gold bar, thicker and swept to the blade at the ends
    bar = [(-.66, .47), (-.70, .30), (-.60, .16), (-.20, .20), (0, .13), (.20, .20), (.60, .16), (.70, .30), (.66, .47), (.52, .42), (.22, .40), (0, .52), (-.22, .40), (-.52, .42)]
    out.append(plate([bar], .125, .040, GOLD, 1))
    for s in (-1, 1):
        q = gem(star(0, .31, .150, .5), .050, "#ffc850", .02)
        q.v[:, 1] -= .120
        out.append(q if s > 0 else q.move(Matrix.Rotation(math.pi, 4, "Z")))
        # collar: gold tongue on the blade
        c = plate([[(-.21, .38), (.21, .38), (.17, .56), (0, .78), (-.17, .56)]], .020, .008, GOLD2, 1)
        c.v[:, 1] -= s * .072
        out.append(c)
    # grip with leather wraps, gold ring, faceted pommel
    b = Block([(-.34, 0, 0, .070, .070, .06), (.20, 0, 0, .070, .070, .06)])
    out.append(b.solid(LEATHER2, bevel=.01, m=2))
    for i in range(6):
        out.append(b.solid(LEATHER, -.30 + .078 * i, -.232 + .078 * i, .014, .018, m=2, seg=2))
    out.append(b.solid(GOLD, -.375, -.305, .030, .02, m=2))
    out.append(box((0, 0, -.47), (.135, .115, .125), .055, GOLD, seg=2))
    out.append(b.solid("#ffc850", -.62, -.56, .0, .02, m=2))
    return out


def build():
    rig = Rig(SCALES)
    P = {"Head": head(rig) + hair(rig), "UpperTorso": torso(rig), "LowerTorso": pelvis(rig)}
    for k, fn in {"UpperArm": arm_upper, "LowerArm": arm_lower, "Hand": hand, "UpperLeg": leg_upper, "LowerLeg": leg_lower, "Foot": foot}.items():
        g = fn(rig)
        P["Left" + k], P["Right" + k] = g, mirror(g)
    # weapon +Z runs to the front through the fist, the blade edges look up and down
    gp = Vector((-(rig.centre["LeftUpperArm"].x - .025), 0, rig.pivot["LeftHand"].z - .435))
    m = Matrix.Translation(gp) @ Matrix.Rotation(math.radians(90), 4, "X") @ Matrix.Rotation(math.radians(90), 4, "Z")
    return dict(rig=rig, parts=P, weapon=("Weapon_LionSword", [c.move(m) for c in sword()], gp, "RightHand"))
