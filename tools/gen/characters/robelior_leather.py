"""Leather armour of the modular Robelior human man, without shoulder pieces, with a plain brown cape in the shape of the knight's.

Built like the knight in robelior_human.py: base studs, front -Y, left +X, one R.Kit of rows (slot, option, part, kind); place() puts it on the race
rig (export_robelior_kit.bake_kit does that once). Taken over from the clothing session's set (branch feat/clothing-kits, commit aa8dced9:
clothing_leather.py with the helpers it uses from clothing_lib, clothing_bandit, clothing_bandit_parts, clothing_peasant): same geometry and colours,
without its pauldrons, without the raised yoke on the back, which would stand in the cape, and with a closed sleeve inside the elbow. Traced by eye by that session, colour and scuffs are painted
into vertex colours. Own procedural work, deterministic.

Options: outfit/leather (undershirt, cuirass with chest straps, skirt, thigh flaps), belt/leather_belt, bracers/leather_bracers, legs/leather_trousers,
footwear/leather_boots, cape/leather_brown. The torso is still two rigid pieces that meet at the waist.
"""
import math

import numpy as np

import robelior_human as R
import toy_lib as T
from toy_lib import A, Block, Comp, mix, step

OUTFIT, BELT, BRACERS, LEGS, BOOTS = "leather", "leather_belt", "leather_bracers", "leather_trousers", "leather_boots"
CAPE = dict(option="leather_brown", cloth="#6e4a2e", border="#513521", lining="#38261a", emblem=False, back=.14)     # back: clears the cuirass and the skirt
OPTIONS = {OUTFIT, BELT, BRACERS, LEGS, BOOTS, CAPE["option"]}

# matte muted palette (sRGB hex)
LEA, LEA_D, LEA_L = "#4a362a", "#33261e", "#6e4f3a"            # cuirass: dark brown, darker, lighter side panels
UNDER, UNDER_D = "#5a4233", "#3a2a20"                          # undershirt and sleeves, dark neck opening
TAN, TAN_D, LTAN, TRIM = "#c18c55", "#98693a", "#dcb279", "#d2a24c"
METAL, METAL_D = "#e0ad45", "#a97a22"
STRAP = "#8a5f38"
PANT, PANT_D = "#392d28", "#2f2521"
BOOT, BOOT_L, SOLE, TOE = "#4a3426", "#5e4230", "#241a14", "#86613f"

SHIRT_OFF = .05                      # undershirt outside the torso block, under the cuirass
VEST_IN, VEST_OUT = .072, .14        # cuirass: inner and outer face outside the torso block
VEST_HEM = .24                       # cuirass hem above the waist joint, clear of the belt
BELT_IN, BELT_OUT, BELT_HALF = .06, .13, .17
BOOT_TOP = .50                       # top of the boot shaft above the ankle joint


# ---------------------------------------------------------------- helpers
def noise(v, seed, f=1.0):
    """Smooth deterministic noise 0..1 over vertices, for painted stains and colour variation."""
    x, y, z = v[:, 0] * f, v[:, 1] * f, v[:, 2] * f
    n = .5 + .22 * np.sin(5.1 * x + 2.3 * z + seed + 1.3 * y) + .16 * np.sin(11 * x - 4 * z + 2 * seed + 3 * y) + .12 * np.sin(17 * z + 3 * x - seed + 5 * y)
    return np.clip(n, 0, 1)


def jag(x, amp, seed, n=7):
    """Deterministic ragged hem offset (0..amp) over x in -1..1."""
    rng = np.random.default_rng(seed)
    out = np.zeros_like(np.asarray(x, float))
    for _ in range(n):
        f, ph, a = rng.uniform(3, 14), rng.uniform(0, 1), rng.uniform(.3, 1)
        out += a * (((np.asarray(x) * f / 2 + ph) % 1) ** 1.6)
    return amp * out / n * 1.9


def smooth(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def sol(b, col, *a, **k):
    """Block.solid with a triangle budget."""
    k["arc"], k["flat"], k["seg"] = min(k.get("arc", 3), 3), min(k.get("flat", 1), 1), min(k.get("seg", 2), 2)
    return b.solid(col, *a, **k)


def scuff(v, c, seed, lo, hi, grime, amount, tan, stain=0.0):
    """Leather and cloth: darker towards the lower end, painterly variation, pale scuffs and (stain > 0) dark damp stains."""
    n, n2 = noise(v, seed, 1.7), noise(v, seed + 5, 3.1)
    k = np.clip((v[:, 2] - lo) / (hi - lo), 0, 1)
    c = c * (.90 + .18 * n2[:, None]) * (1 - grime * (1 - k))[:, None]
    c = mix(c, tan, step(.64, .84, n) * amount)
    if stain:
        c = mix(c, "#1b1410", step(.70, .90, noise(v, seed + 9, 2.2)) * stain * (1 - .5 * k))
    return c


def worn(comp, seed, lo, hi, grime, amount, tan, stain=0.0):
    return comp.tint(lambda v, c: scuff(v, c, seed, lo, hi, grime, amount, tan, stain))


def slab(outer, inner, col):
    """Closed thick ribbon between two grids of points (rows x columns x 3)."""
    m, n = outer.shape[:2]
    size = m * n
    f = []
    for i in range(m - 1):
        for j in range(n - 1):
            a = i * n + j
            f += [[a, a + 1, a + n + 1, a + n], [size + a + n, size + a + n + 1, size + a + 1, size + a]]
    for j in range(n - 1):
        f += [[j + 1, j, size + j, size + j + 1], [(m - 1) * n + j, (m - 1) * n + j + 1, size + (m - 1) * n + j + 1, size + (m - 1) * n + j]]
    for i in range(m - 1):
        f += [[i * n, (i + 1) * n, size + (i + 1) * n, size + i * n], [(i + 1) * n + n - 1, i * n + n - 1, size + i * n + n - 1, size + (i + 1) * n + n - 1]]
    g = Comp(np.vstack([outer.reshape(-1, 3), inner.reshape(-1, 3)]), f, col).outward()
    g.sharp = 60
    return g


def ray_to_block(a, w, d, r):
    """Distance from the axis along (sin a, -cos a) to the rounded rectangle half width w, half depth d, corner radius r (bisection)."""
    a = np.asarray(a, float)
    dx, dy = np.sin(a), -np.cos(a)
    lo, hi = np.zeros_like(a), np.full_like(a, 3.0)
    for _ in range(40):
        m = (lo + hi) / 2
        x, y = np.abs(dx * m) - (w - r), np.abs(dy * m) - (d - r)
        sd = np.hypot(np.maximum(x, 0), np.maximum(y, 0)) + np.minimum(np.maximum(x, y), 0) - r
        lo, hi = np.where(sd < 0, m, lo), np.where(sd < 0, hi, m)
    return lo


def around(b, th, z, off):
    """Point `off` outside a block at angle th (0 = front centre, pi = back centre) and height z."""
    z = z + 0 * th
    cx, cy, hx, hy, r = b.at(z)
    hx, hy = hx + off, hy + off
    rho = ray_to_block(th, hx, hy, np.minimum(np.maximum(r + off, .02), np.minimum(hx, hy)))
    return np.stack([cx + rho * np.sin(th), cy - rho * np.cos(th), z], -1)


def front_angle(b, v):
    """0 at the front centre .. pi at the back centre."""
    th = np.arctan2(v[:, 0] - b.at(v[:, 2])[0], -(v[:, 1] - b.at(v[:, 2])[1])) % (2 * math.pi)
    return np.minimum(th, 2 * math.pi - th)


def ellipse(cx, cz, a, c, n=20):
    t = np.linspace(0, 2 * math.pi, n, endpoint=False)
    return [(cx + a * math.cos(q), cz + c * math.sin(q)) for q in t]


# ---------------------------------------------------------------- outfit
def cuirass(b, w):
    """Leather layer over the undershirt: one wrap closed at the front seam, V neck, armhole dips, tan trim."""
    th = np.radians(1.5 + 357 * np.linspace(0, 1, 56))
    thf = np.minimum(th, 2 * math.pi - th)
    dip = lambda t: .30 * np.exp(-((t - math.radians(90)) / math.radians(30)) ** 2)  # noqa: E731
    top = w + 1.38 - dip(thf) - .24 * (1 - smooth(thf / math.radians(45)))
    hem = w + VEST_HEM - jag(th / math.pi - 1, .02, 11, 9)
    z = hem[None] + (top - hem)[None] * np.linspace(0, 1, 6)[:, None]
    th2 = np.broadcast_to(th, z.shape)
    g = slab(around(b, th2, z, VEST_OUT), around(b, th2, z, VEST_IN), LEA)

    def paint(v, c):
        c = scuff(v, c, 221, w, w + 1.4, .22, .26, LEA_L, .20)
        c = mix(c, LEA_D, ((v[:, 1] < -.2) & (np.abs(v[:, 0]) < .035)) * .6)                     # front seam
        t = front_angle(b, v)
        edge = w + 1.38 - dip(t) - .34 * (1 - smooth(t / math.radians(45)))
        c = mix(c, LEA_L, step(math.radians(50), math.radians(70), t) * (1 - step(math.radians(125), math.radians(145), t)) * .55)
        c = mix(c, TAN, (1 - step(.0, .09, np.abs(v[:, 2] - (w + VEST_HEM + .07)))) * .95)
        c = mix(c, LTAN, (1 - step(.0, .10, np.abs(v[:, 2] - (edge - .06)))) * .97)
        c = mix(c, LEA_L, step(.62, .80, noise(v, 321, 2.6)) * .6)
        return mix(c, "#8a6648", step(.78, .90, noise(v, 323, 5.0)) * .45)
    return g.tint(paint)


def chest_straps(b, w):
    """Two straps from the shoulders to the opposite hips with a gold ring at the crossing."""
    out, u, s = [], np.linspace(-1, 1, 5) * .09, np.linspace(0, 1, 12)
    for sg in (-1, 1):
        x0, z0 = sg * (.56 - 1.18 * s), w + 1.24 - .97 * s
        d = np.array([-1.18 * sg, -.97]) / math.hypot(1.18, .97)
        x, z = x0[:, None] - d[1] * u[None], z0[:, None] + d[0] * u[None]
        y = b.y(x, z, -1)
        g = slab(np.stack([x, y - (VEST_OUT + .045), z], -1), np.stack([x, y - (VEST_OUT - .03), z], -1), STRAP)
        p0 = np.array([sg * .56, w + 1.24])
        g.tint(lambda v, c, d=d, p0=p0: mix(scuff(v, c, 341, w + .2, w + 1.2, .1, .25, "#b08050"), TRIM,
                                            step(.06, .08, np.abs(d[0] * (v[:, 2] - p0[1]) - d[1] * (v[:, 0] - p0[0]))) * .95))
        out.append(g)
    zc = w + 1.24 - .97 * .5
    ring = T.plate([ellipse(0, zc, .15, .15), ellipse(0, zc, .09, .09)], .022, .009, METAL, 1)
    ring.v[:, 1] += float(b.y(0, zc, -1)) - VEST_OUT - .07
    return out + [ring]


def skirt(f):
    """Leather skirt below the belt: a ring round the pelvis (8 degrees open at the back), a front tongue and a broad back panel, one hem."""
    zt, zb, pb = f.w - .19, f.hp - .28, f.pelvis
    th = math.pi + .07 + (2 * math.pi - .14) * np.linspace(0, 1, 48)
    k = np.linspace(0, 1, 5)[:, None] + 0 * th[None]
    z = zt + (zb - zt) * k - jag(th[None] / math.pi - 1, .02, 17, 9) * k
    th2 = np.broadcast_to(th, z.shape)
    ring = slab(around(pb, th2, z, .10 + .08 * k), around(pb, th2, z, .045 + .03 * k), LEA_D)
    ring.tint(lambda v, c: mix(scuff(v, c, 131, zb, zt, .20, .22, "#7a5a3c", .15), TAN, (1 - step(zb + .05, zb + .10, v[:, 2])) * .9))
    out = [ring]
    for th0, wd, seed in ((0.0, .27, 133), (math.pi, .36, 137)):
        tt = th0 + wd * np.linspace(-1, 1, 13)
        k = np.linspace(0, 1, 6)[:, None] + 0 * tt[None]
        z = zt + (zb - zt) * k
        t2 = np.broadcast_to(tt, z.shape)
        g = slab(around(pb, t2, z, .16 + .08 * k), around(pb, t2, z, .095 + .07 * k), LEA)

        def paint(v, c, th0=th0, wd=wd, seed=seed):
            cx, cy = pb.at(v[:, 2])[:2]
            a = np.abs(((np.arctan2(v[:, 0] - cx, -(v[:, 1] - cy)) - th0 + math.pi) % (2 * math.pi)) - math.pi)
            c = mix(scuff(v, c, seed, zb, zt, .18, .2, "#7a5a3c", .12), LEA_L, step(.62, .80, noise(v, seed + 2, 2.4)) * .5)
            border = np.maximum(step(wd - .05, wd - .03, a), 1 - step(zb + .02, zb + .06, v[:, 2]))
            stitch = (1 - step(.0, .02, np.abs(a - (wd - .075)))) * (1 - border) * (v[:, 2] > zb + .1)
            return mix(mix(c, TRIM, border * .97), LEA_D, stitch * .6)
        out.append(g.tint(paint))
    return out


def thigh_flap(f):
    """Front thigh panel with a gold-tan border, tucked under the skirt hem; it hangs on the thigh."""
    ul = f.uleg
    zt, zb = f.hp - .16, max(f.kn + .12, f.hp - 1.20)
    th = math.radians(78) * np.linspace(-1, 1, 15)
    z = zt + (zb - zt) * (np.linspace(0, 1, 6)[:, None] + 0 * th[None])
    th2 = np.broadcast_to(th, z.shape)
    g = slab(around(ul, th2, z, .15), around(ul, th2, z, .085), LEA_D)
    cx, ext = float(ul.at(zt)[0]), (float(ul.at(zt)[2]) + .12) * .97

    def paint(v, c):
        c = mix(scuff(v, c, 351, zb, zt, .22, .22, "#7a5a3c", .12), LEA, step(.62, .80, noise(v, 353, 2.4)) * .5)
        dx = np.abs(np.abs(v[:, 0]) - abs(cx))
        hem = 1 - step(zb + .03, zb + .07, v[:, 2])
        stitch = (1 - step(.0, .02, np.abs(dx - (ext - .11)))) * (1 - hem) * (v[:, 2] > zb + .12)
        return mix(mix(c, TRIM, np.maximum(step(ext - .06, ext - .03, dx), hem) * .97), LEA_D, stitch * .6)
    return g.tint(paint)


def outfit(kit, f):
    w, nk, b = f.w, f.w + 1.66, f.torso
    shirt = worn(sol(b, UNDER, w + .10, nk, off=SHIRT_OFF, bevel=.05, top=.16, m=7, flat=2), 311, w - .1, nk, .22, .12, "#5a4636", .2)
    collar = sol(b, LEA, nk - .34, nk + .05, SHIRT_OFF + .05, .04, m=3, flat=2)

    def collar_paint(v, c):
        """Stand collar with a painted V opening at the front and a light edge."""
        c = mix(scuff(v, c, 317, nk - .34, nk + .05, .1, .15, "#7a5a3c", .1), LTAN, step(nk - .03, nk + .0, v[:, 2]) * .95)
        t, low = front_angle(b, v), w + 1.24
        edge = math.radians(40) * np.clip((v[:, 2] - low) / .50, 0, 1.2)                          # half opening angle grows with height
        c = mix(c, UNDER_D, (1 - step(0, .05, t - edge)) * (v[:, 2] > low) * .95)
        return mix(c, LTAN, (1 - step(.0, .075, np.abs(t - edge))) * (v[:, 2] > low) * .95)
    collar.tint(collar_paint)
    kit.put("outfit", OUTFIT, "UpperTorso", "fixed", [shirt, collar, cuirass(b, w)] + chest_straps(b, w))
    el, sh, wr = f.el, f.sh, f.wr
    z0, z1 = el + .20, el + .72                                                                 # one trimmed plate per upper arm
    kit.lr("outfit", OUTFIT, "UpperArm", "fixed", [
        sol(f.uarm, UNDER, None, el + .30, bevel=.24, top=.03, m=3, seg=2),                       # inner sleeve: no bare skin at a bent elbow
        worn(sol(f.uarm, UNDER, el + .12, sh + .12, off=.05, bevel=.24, top=.12, m=4, seg=2), 313, el, sh, .20, .12, "#5a4636", .2),
        worn(sol(f.uarm, LEA_L, z0, z1, off=.10, bevel=.05, top=.05, m=3, seg=2), 315, z0, z1, .15, .22, "#9a7452", .1),
        sol(f.uarm, TRIM, z0, z0 + .04, off=.115, bevel=.02, top=.02, m=1, seg=1), sol(f.uarm, TRIM, z1 - .04, z1, off=.115, bevel=.02, top=.02, m=1, seg=1)])
    kit.lr("outfit", OUTFIT, "LowerArm", "fixed", [
        worn(sol(f.larm, UNDER, wr + .08, el + .26, off=.02, bevel=.05, top=.14, m=3, seg=2), 319, wr, el, .2, .12, "#5a4636", .2)])
    kit.put("outfit", OUTFIT, "LowerTorso", "fixed", skirt(f))
    kit.lr("outfit", OUTFIT, "UpperLeg", "fixed", [thigh_flap(f)])


# ---------------------------------------------------------------- the other pieces
def belt(kit, f):
    """Wide belt ring (8 degrees open at the back, under the cape) with an oval gold buckle."""
    bz, b = f.w, f.torso
    th = math.pi + .07 + (2 * math.pi - .14) * np.linspace(0, 1, 48)
    z = bz + BELT_HALF * np.linspace(-1, 1, 3)[:, None] + 0 * th[None]
    th2 = np.broadcast_to(th, z.shape)
    g = slab(around(b, th2, z, BELT_OUT), around(b, th2, z, BELT_IN), STRAP)
    g.tint(lambda v, c: mix(scuff(v, c, 331, bz - .17, bz + .17, .1, .25, "#b08050"), TAN, step(.125, .16, np.abs(v[:, 2] - bz)) * .8))
    q = [T.plate([ellipse(0, bz, .31, .165), ellipse(0, bz, .205, .085)], .026, .010, METAL, 1),
         T.plate([[(-.05, bz - .10), (.05, bz - .10), (.05, bz + .10), (-.05, bz + .10)]], .018, .007, METAL_D, 1)]
    for c in q:
        c.v[:, 1] += float(b.y(0, bz, -1)) - BELT_OUT
    kit.put("belt", BELT, "LowerTorso", "fixed", [g] + q)


def bracers(kit, f):
    """Chunky forearm bracers with two tan edge bands and a strap."""
    z0, z1 = f.wr + .12, f.el + .11
    b = Block([(z, f.xa, 0, f.larm.at(z)[2] + .05, f.larm.at(z)[3] + .05, .12) for z in (z0, z1)])
    main = sol(b, LEA, bevel=.02, top=.02, m=5, arc=3, flat=1)
    main.tint(lambda v, c: mix(scuff(v, c, 371, z0, z1, .2, .22, "#7a5a3c", .1), LEA_L, step(.62, .8, noise(v, 373, 2.5)) * .55))
    band = lambda col, lo, hi: sol(b, col, lo, hi, .02, .05, m=2, flat=1, seg=1)  # noqa: E731
    mid = (z0 + z1) / 2
    kit.lr("bracers", BRACERS, "LowerArm", "fixed", [main, band(TAN, z0, z0 + .17), band(TAN, z1 - .17, z1), band(TAN_D, mid - .05, mid + .05)])


def trousers(kit, f):
    hp, kn = f.hp, f.kn
    kit.put("legs", LEGS, "LowerTorso", "fixed", [worn(sol(f.pelvis, PANT, bevel=.10, top=.03, m=2), 241, hp, f.w, .2, .12, "#86683f")])
    kit.lr("legs", LEGS, "UpperLeg", "fixed", [worn(sol(f.uleg, PANT, bevel=.22, top=.10, m=3, seg=2), 242, kn, hp, .26, .20, "#8e7656", .2)])
    z0 = f.an + BOOT_TOP + .015                                                                  # just above the boot shaft
    kit.lr("legs", LEGS, "LowerLeg", "fixed", [worn(sol(f.lleg, PANT_D, z0, None, bevel=.02, top=.12, m=3, seg=2), 243, z0, kn, .20, .10, "#6e6a6c", .1)])


def boots(kit, f):
    """Brown boots with a trimmed shin guard and a rounded, lighter toe cap."""
    x, an, fx, top = f.xl, f.an, f.fx, f.an + BOOT_TOP
    b = Block([(an - .10, x, .01, .395, .420, .26), (top, x, .0, .430, .450, .27)])
    guard = sol(b, BOOT_L, an + .12, top - .06, .035, .05, m=2, flat=1, seg=1)
    guard.tint(lambda v, c: mix(scuff(v, c, 255, an, an + .6, .15, .25, "#8e7656"), TAN, step(.45, .6, noise(v, 257, 4.0)) * .25))
    kit.lr("footwear", BOOTS, "LowerLeg", "fixed", [
        worn(sol(b, BOOT, bevel=.09, top=.12, m=4), 251, an, an + .6, .30, .22, "#8e7656"), guard,
        sol(b, TAN, top - .13, top - .06, .05, .04, m=1, flat=1, seg=1), sol(b, TAN, an + .12, an + .18, .05, .04, m=1, flat=1, seg=1),
        sol(b, BOOT_L, top - .06, top, .03, .03, m=1, flat=1, seg=1)])
    kit.lr("footwear", BOOTS, "Foot", "fixed", [
        sol(f.sole, SOLE, bevel=.06, m=2, flat=2),
        worn(sol(f.upper, BOOT, bevel=.05, top=.18, m=3, arc=4, flat=2, seg=2), 252, 0, .5, .30, .2, "#8e7656"),
        sol(f.ankle, BOOT, bevel=.05, m=2),
        sol(Block([(.10, fx, -.66, .50, .285, .24), (.43, fx, -.62, .47, .245, .22)]), TOE, bevel=.14, top=.20, m=4, arc=6, seg=2),
        sol(Block([(.13, fx, .40, .475, .125, .10), (.36, fx, .36, .43, .11, .10)]), BOOT_L, bevel=.03, m=1)])


def build(f):
    kit = R.Kit()
    for fn in (outfit, belt, bracers, trousers, boots):
        fn(kit, f)
    R.cape(kit, f, CAPE)
    return kit
