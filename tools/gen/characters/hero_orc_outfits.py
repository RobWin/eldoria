"""Orc hero torso outfits 2-4 (outfit 1, the cuirass, is built from the shared styles in heroes.py).

Loaded by hero_orc_kit.py. One outfit is one coupled set (hero_orc_kit.TORSO_SLOT): chest, mantle, shoulder pieces, forearms, belt
and waist flaps. Original designs for this project:
  chains   bare chest, neck and sash chains with trophy skulls, one big spiked shoulder, hide loin flaps
  ring     bare chest with a strap harness on a big iron ring, hide girdle, fur shoulders, cuffs and skirt
  warlord  closed plate with gorget, two layered spiked pauldrons, faulds, tabard and a ragged cloak
Coordinates are part-local studs (front = -Z, +X = character right); torso and limb parts are scaled in Y afterwards, so round
pieces (skulls, rings, chain links) are built round at final size and stretched by 1 / scale (iso, chain).
"""
import math

from mathutils import Vector

import fur
import hero_body as hbd
import orc_variants as ov
import variant_common as vc
from variant_common import ellipsoid, spike

M = ov.M
BODY_ROW = "orc"  # hero_body row whose Y scale round pieces undo; hero_dwarf_kit.py sets its own (one race per process)
H = None  # heroes.py helpers (hero_pauldron, hero_bracer, tapered_plate), handed over by register()


def y_scale(c):
    return hbd.PROPORTIONS[BODY_ROW]["bodyScale"][c.gen][1]


def radial(a):
    return Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))


def iso(c, g, p):
    """Merge a piece built round about the origin at part-local point p, undoing the part's Y scale."""
    k = 1.0 / y_scale(c)
    c.geo.merge(g.mapped(lambda v: Vector((p[0] + v.x, p[1] + v.y * k, p[2] + v.z))))


def trophy_skull(c, p, a, s=1.0):
    """Tusked trophy skull at p, facing the azimuth a: cranium, muzzle, sunken dark sockets, two tusks."""
    B, D = M("Bone"), M("Paint_Black")
    g = vc.Geo()
    ellipsoid(g, (0, 0.03 * s, 0.01 * s), (0.135 * s, 0.125 * s, 0.13 * s), B, u=8, v=5)
    vc.box(g, (0, -0.105 * s, -0.035 * s), (0.15 * s, 0.10 * s, 0.13 * s), B, taper=(1.25, 1.1))
    for sx in (1, -1):
        ellipsoid(g, (0.055 * s * sx, 0.015 * s, -0.105 * s), (0.036 * s, 0.040 * s, 0.026 * s), D, u=6, v=4)
        spike(g, (0.058 * s * sx, -0.13 * s, -0.085 * s), (0.085 * s * sx, -0.035 * s, -0.150 * s), 0.022 * s, B, segs=5)
    spike(g, (0, -0.075 * s, -0.095 * s), (0, -0.015 * s, -0.112 * s), 0.020 * s, D, segs=4)
    ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
    iso(c, g.mapped(lambda v: Vector((v.x * ca - v.z * sa, v.y, v.x * sa + v.z * ca))), p)


def surface_path(c, ctrl, n=70, lift=0.0, smooth=0):
    """[(point, outward normal)] on the outermost layer along a (y, azimuth) polyline; smooth > 0 bridges dents."""
    rows = []
    for y, a in vc.interp_path(ctrl, n):
        r = max((q for q in (c.surf.radius(y, a + da) for da in ((-4, 0, 4) if smooth else (0,))) if q), default=None)
        if r:
            rows.append([y, a, r])
    for _ in range(smooth):
        rows = [[y, a, max(r, (rows[max(k - 1, 0)][2] + rows[min(k + 1, len(rows) - 1)][2]) / 2)]
                for k, (y, a, r) in enumerate(rows)]
    return [(vc.pol(y, a, r + lift), radial(a)) for y, a, r in rows]


def chain(c, path, mat, pitch=0.138, length=0.098, width=0.060, wire=0.024, lift=0.024):
    """Chain of interlocking oval links along a path of (point, normal); links lie flat and upright in turn. 48 triangles each."""
    k = y_scale(c)
    pts = [(Vector((p.x, p.y * k, p.z)), n) for p, n in path]
    out, need = [], 0.0
    for (p, n), (q, m) in zip(pts, pts[1:]):
        d = (q - p).length
        while need <= d and d > 1e-9:
            f = need / d
            out.append((p + (q - p) * f, (n + (m - n) * f).normalized(), (q - p).normalized()))
            need += pitch
        need -= d
    for i, (p, n, t) in enumerate(out):
        n = (n - t * n.dot(t)).normalized()
        b = t.cross(n)
        o = p + n * lift
        side, up = (b, n) if i % 2 == 0 else (n, b)
        verts, faces = [], []
        for j in range(6):
            th = 2 * math.pi * j / 6
            rad = (t * math.cos(th) * width + side * math.sin(th) * length).normalized()
            mid = o + t * math.cos(th) * length + side * math.sin(th) * width * (1.0 if i % 2 == 0 else 0.8)
            verts += [mid + (rad * math.cos(ph) + up * math.sin(ph)) * wire for ph in (0, math.pi / 2, math.pi, 1.5 * math.pi)]
        for j in range(6):
            for q in range(4):
                e, f = (j + 1) % 6, (q + 1) % 4
                faces.append([j * 4 + q, j * 4 + f, e * 4 + f, e * 4 + q])
        c.geo.add([Vector((v.x, v.y / k, v.z)) for v in verts], faces, mat)
    return len(out)


def tufts(c, mat, y, angles, length, r=0.085, out=0.10, up=0.0, surf=None, cz=0.0):
    """Row of drooping fur tufts rooted in the surface at height y."""
    surf = surf or vc.Surface(c.geo)
    for i, a in enumerate(angles):
        ln = length * (1.0, 0.72, 0.9, 0.62)[i % 4]
        q = surf.radius(y, a, 0.0, cz)
        if q:
            p, d = vc.pol(y, a, q, 0.0, cz), radial(a)
            spike(c.geo, p - d * 0.05, p + d * out + Vector((0, up - ln, 0)), r, mat, segs=5)


def back_rays(ctrl, n):
    return [(Vector((x, y, 4.0)), Vector((0, 0, -1))) for x, y in vc.interp_path(ctrl, n)]


def torn(a0, a1, cols, amp):
    """Hem with one tear per second column, aligned with the columns (no needle faces)."""
    return lambda a: -amp * (0.35 + 0.65 * (round((a - a0) / (a1 - a0) * cols) % 2)) * (1.0 if abs(a - (a0 + a1) / 2) < 14 else 0.7)


def crown(c, mat, y, r, h):
    """Rounded top over the flat cap of a shoulder shell."""
    ellipsoid(c.geo, (-0.09 * c.outx, y, 0.0), (r, h, r), mat, u=14, v=6)


def around(n, a0=0.0, a1=360.0):
    return [a0 + (a1 - a0) * (k + 0.5) / n for k in range(n)]


def skirt_shape(y, a, r):
    """Clear of the thighs below the hips (same ellipse as the kilt of outfit 1)."""
    ra = math.radians(a)
    ell = 1.0 / math.sqrt((math.sin(ra) / 0.90) ** 2 + (math.cos(ra) / 0.60) ** 2)
    f = vc.smoothstep(-0.2, -0.45, y)
    return r * (1 - f) + (ell + 0.05 * vc.smoothstep(-0.2, -0.72, y)) * f


def sin2(a):
    return math.sin(math.radians(a)) ** 2


# --------------------------------------------------------------------------- outfit 2: bare chest, chains, skulls
def skull_chains(c):
    """Two neck chains on the bare chest with three trophy skulls, and a baldric that carries the shoulder armour (left)."""
    I, D = M("Iron"), M("IronDark")
    chain(c, surface_path(c, [(0.80, -178), (0.80, -85), (0.62, -52), (0.36, -24), (0.28, 0), (0.36, 24), (0.62, 52), (0.80, 85),
                              (0.80, 178)], 120), D)
    chain(c, surface_path(c, [(0.74, -62), (0.40, -44), (0.08, -20), (0.0, 0), (0.08, 20), (0.40, 44), (0.74, 62)], 90), I)
    for a, y, s in ((0, -0.17, 1.55), (-31, 0.10, 1.05), (31, 0.10, 1.05)):
        r = c.surf.radius(y, a)
        trophy_skull(c, vc.pol(y, a, r + 0.075 * s), a, s)
    c.strip(M("LeatherDark"), vc.front_rays([(-0.60, 0.02), (-0.56, 0.35), (-0.50, 0.66)], 6)
            + vc.down_rays([(-0.52, -0.24), (-0.54, 0.0), (-0.52, 0.26)], 4)
            + back_rays([(-0.50, 0.62), (-0.10, 0.12), (0.30, -0.40), (0.52, -0.78)], 11), width=0.20, height=0.055, emb=0.05)


def spiked_pauldron(c):
    """Oversized one-sided shoulder: a broad leather-lined iron dome with a heavy rim and three rising bone spikes."""
    I, D, B, L = M("Iron"), M("IronDark"), M("Bone"), M("Leather")
    ox = c.outx

    def flare(r0, r1, yb, yt, ex):
        def shape(y, a, r):
            f = vc.smoothstep(yt, yb, y)
            return r + r0 + (r1 - r0) * f + ex * f * max(0.0, math.sin(math.radians(a)) * ox)
        return shape
    low, top = flare(0.06, 0.16, -0.22, 0.20, 0.08), flare(0.09, 0.27, 0.10, 0.62, 0.12)
    c.wrap(L, -0.22, 0.24, rows=4, cols=16, t=0.06, emb=0.06, shape=low)
    c.wrap(I, 0.10, 0.74, rows=6, cols=18, t=0.08, emb=0.05, cap_top=True, shape=top)
    c.wrap(D, 0.05, 0.17, rows=2, cols=18, t=0.13, emb=0.07, shape=top, check=False)
    for reg in c.regions:
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
    crown(c, I, 0.72, 0.42, 0.14)
    surf = vc.Surface(c.geo)
    for da, y, ln, r in ((-48, 0.42, 0.52, 0.105), (0, 0.46, 0.72, 0.125), (48, 0.42, 0.52, 0.105)):
        d = radial(90 * ox + da)
        h = surf.ray(vc.pol(y, 90 * ox + da, 3.0), -d)
        if h:
            p, tip = h[0], (d * 0.62 + Vector((0, 0.80, 0))).normalized()
            vc.torus(c.geo, p + h[1] * 0.015, tip, r * 0.98, 0.030, D, major=8, minor=4)
            pts = [p - tip * 0.07, p + tip * ln * 0.5, p + tip * ln + Vector((0, 0.10, 0))]
            vc.tube(c.geo, pts, [r, r * 0.62, 0.0], B, segs=7)
    for da in (-66, -33, 0, 33, 66):
        d = radial(90 * ox + da)
        h = surf.ray(vc.pol(-0.12, 90 * ox + da, 3.0), -d)
        if h:
            ellipsoid(c.geo, tuple(h[0]), (0.045, 0.045, 0.045), D, u=6, v=4)


def hide_loin(c):
    """Hip wrap with long ragged hide flaps in front and back and short torn strips over the hips."""
    H1, H2, D = M("Cloth_Red"), M("Leather"), M("LeatherDark")
    c.wrap(D, -0.24, 0.20, rows=3, cols=24, t=0.05, emb=0.045)
    for a0, a1, y0, mat, amp in ((-66, -28, -0.66, H2, 0.20), (28, 66, -0.54, H2, 0.20), (112, 152, -0.62, H2, 0.20),
                                 (208, 248, -0.52, H2, 0.20), (-30, 30, -1.16, H1, 0.24), (150, 210, -1.12, H1, 0.24)):
        long = y0 < -1
        cols = 6 if long else 4
        c.wrap(mat, y0, 0.10, rows=7 if long else 5, arc=(a0, a1), cols=cols, t=0.10 if long else 0.06, emb=0.04,
               shape=skirt_shape, hem=torn(a0, a1, cols, amp))


def skull_belt(c):
    """Broad belt with one large skull in front, and two chain swags."""
    L, I = M("Leather"), M("Iron")
    c.wrap(L, -0.17, 0.17, rows=3, cols=26, t=0.09, emb=0.05, t_fn=lambda y, a: 0.10 - 0.065 * sin2(a))
    for s in (-1, 1):
        chain(c, surface_path(c, [(0.02, 14 * s), (-0.22, 24 * s), (-0.33, 37 * s), (-0.24, 51 * s), (0.02, 60 * s)], 60, lift=0.10, smooth=6), I)
    trophy_skull(c, vc.pol(0.0, 0, c.surf.radius(0.0, 0) + 0.06), 0, 1.7)


def wrapped_bracer(c):
    """Leather forearm wrap with two dark straps and iron studs."""
    L, D, I = M("Leather"), M("LeatherDark"), M("IronDark")
    inward = -90.0 * c.outx
    arc = (inward + 40.0, inward + 320.0)
    c.wrap(L, -0.47, 0.04, rows=5, cols=14, arc=arc, t=0.045, emb=0.045)
    for y in (-0.46, -0.05):
        c.wrap(D, y, y + 0.075, rows=2, cols=14, arc=arc, t=0.075, emb=0.05, check=False)
    surf = vc.Surface(c.geo)
    for y in (-0.22,):
        for da in (-40, 0, 40):
            a = 90 * c.outx + da
            h = surf.ray(vc.pol(y, a, 3.0), -radial(a))
            if h:
                ellipsoid(c.geo, tuple(h[0]), (0.035, 0.035, 0.035), I, u=6, v=4)


# --------------------------------------------------------------------------- outfit 3: ring harness, hide, fur
def hide_girdle(c):
    """Boiled-hide girdle around the waist with dark rims and a laced front; chest and shoulders stay bare."""
    L, D, CD = M("Leather"), M("LeatherDark"), M("Cord")
    top = lambda a: 0.10 * math.cos(math.radians(2 * a))  # noqa: E731
    H.curved_wrap(c, L, -0.86, -0.34, rows=5, cols=24, t=0.06, emb=0.05, top=top)
    c.wrap(D, -0.88, -0.80, rows=2, cols=24, t=0.085, emb=0.05, check=False)
    c.wrap(D, -0.41, -0.33, rows=2, cols=24, t=0.085, emb=0.05, check=False, hem=top, top=top)
    surf = vc.Surface(c.geo)
    for y0, y1 in ((-0.74, -0.62), (-0.60, -0.48), (-0.46, -0.34)):
        for s in (-1, 1):
            vc.strip(c.geo, surf, CD, vc.front_rays([(-0.11 * s, y0), (0.11 * s, y1)], 4), width=0.045, height=0.03, emb=0.03)


def ring_harness(c):
    """Four broad straps meet in a big iron ring on the chest, run over the shoulders and cross in a small ring on the back."""
    D, I, K = M("LeatherDark"), M("Iron"), M("IronDark")
    ky, kr = 0.16, 0.225
    for s in (-1, 1):
        over = (vc.front_rays([(0.14 * s, ky + 0.17), (0.40 * s, 0.52), (0.50 * s, 0.66)], 7)
                + vc.down_rays([(0.52 * s, -0.24), (0.54 * s, 0.0), (0.52 * s, 0.26)], 5)
                + back_rays([(0.50 * s, 0.62), (0.30 * s, 0.38), (0.0, 0.05), (-0.42 * s, -0.42)], 11))
        c.strip(D, over, width=0.19, height=0.060, emb=0.05)
        c.strip(D, vc.front_rays([(0.14 * s, ky - 0.17), (0.36 * s, -0.16), (0.50 * s, -0.46)], 8), width=0.17, height=0.055,
                emb=0.05)
        for x, y in ((0.36, 0.47), (0.33, -0.12)):  # buckle plates on the straps
            h = c.surf.ray((x * s, y, -4.0), (0, 0, 1))
            ov.pad(c.geo, h[0], h[1], 0.07, 0.06, 0.09, 0.03, I, segs=8)
    for z, y, big, small in ((-4.0, ky, kr, 0.046), (4.0, 0.06, 0.13, 0.034)):
        zs = [h[0].z for h in (c.surf.ray((dx * big, y + dy * big, z), (0, 0, 1 if z < 0 else -1))
                               for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))) if h]
        g = vc.Geo()
        vc.torus(g, (0, 0, 0), (0, 0, 1), big, small, K, major=20, minor=6)
        iso(c, g, (0.0, y, min(zs) - 0.05 if z < 0 else max(zs) + 0.05))


def fur_shoulders(c):
    """Shaggy pelt over the shoulder: an uneven fur dome under six rows of overlapping locks."""
    ox = c.outx
    c.wrap(fur.UNDER, -0.34, 0.66, rows=5, cols=16, t=0.09, emb=0.06, cap_top=True,
           shape=fur.uneven("fur_shoulders", 0.05, lambda y, a, r: r + 0.05 * vc.smoothstep(0.62, 0.2, y)))
    c.regions[-1]["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
    ellipsoid(c.geo, (-0.09 * ox, 0.62, 0.0), (0.42, 0.19, 0.42), fur.MID, u=10, v=4)
    fur.two_tone(c, 0, -0.08)
    arc = (90 * ox - 138, 90 * ox + 138)
    fur.pelt(c, "fur_shoulders", [
        (fur.ring(-0.20, *arc), 1.15, 0.24, 0.17, 0.06), (fur.ring(-0.07, *arc), 1.0, 0.34, 0.17, 0.09), (fur.ring(0.10, *arc), 1.0, 0.40, 0.17, 0.10),
        (fur.ring(0.30, *arc), 1.0, 0.42, 0.18, 0.10), (fur.ring(0.46, *arc), 1.0, 0.42, 0.18, 0.10), (fur.ring(0.62, *arc), 1.1, 0.42, 0.18, 0.10),
        (fur.dome(44), 1.0, 0.42, 0.19, 0.10), (fur.dome(62), 0.55, 0.38, 0.18, 0.08), (fur.dome(80), 0.25, 0.30, 0.18, 0.08)], 1500, floor=-0.42)


def fur_cuffs(c):
    """Hide forearm wrap that ends in a thick fur cuff below the elbow."""
    L, D = M("Leather"), M("LeatherDark")
    inward = -90.0 * c.outx
    arc = (inward + 40.0, inward + 320.0)
    c.wrap(L, -0.47, 0.02, rows=4, cols=14, arc=arc, t=0.045, emb=0.045)
    c.wrap(D, -0.48, -0.39, rows=2, cols=14, arc=arc, t=0.075, emb=0.05, check=False)
    c.wrap(fur.UNDER, -0.13, 0.06, rows=2, cols=9, arc=arc, emb=0.05, check=False, shape=fur.uneven("fur_cuffs", 0.03),
           t_fn=lambda y, a: 0.08 if y < 0 else 0.03)
    fur.two_tone(c, 0, -0.05)
    fur.pelt(c, "fur_cuffs", [(fur.ring(-0.09, *arc), 1.0, 0.27, 0.18, 0.09), (fur.ring(-0.02, *arc), 1.0, 0.26, 0.19, 0.12),
                              (fur.ring(0.05, *arc), 1.15, 0.24, 0.20, 0.15)], 698)


def fur_skirt(c):
    """Pelt skirt with side slits, rows of long locks and a hide flap in front."""
    L = M("Leather")
    c.wrap(M("LeatherDark"), -0.24, 0.20, rows=3, cols=24, t=0.05, emb=0.045)
    for arc in ((-72, 72), (108, 252)):
        c.wrap(fur.UNDER, -0.62, 0.13, rows=5, arc=arc, cols=10, t=0.07, emb=0.04, shape=skirt_shape)
    c.wrap(L, -1.12, 0.12, rows=7, arc=(-24, 24), cols=6, t=0.13, emb=0.0, shape=skirt_shape,
           hem=lambda a: 0.16 * (abs(a) / 24.0) ** 1.5)
    rows = []
    for y, w, ln, lift in ((-0.56, 1.1, 0.36, 0.05), (-0.47, 1.0, 0.38, 0.08), (-0.38, 1.0, 0.38, 0.09), (-0.27, 0.9, 0.37, 0.09)):
        for a0, a1, share in ((24, 74, 0.25), (-74, -24, 0.25), (106, 254, 0.72)):
            rows.append((fur.ring(y, a0, a1), w * share, ln, 0.23, lift))
    fur.two_tone(c, 0, -0.45)
    fur.pelt(c, "fur_skirt", rows, 1498)


def ring_belt(c):
    """Dark belt with a smaller iron ring as buckle, two pouches and a strap end."""
    L, D, I, G = M("LeatherDark"), M("Leather"), M("Iron"), M("Gold")
    c.wrap(L, -0.16, 0.16, rows=3, cols=28, t=0.09, emb=0.05, t_fn=lambda y, a: 0.10 - 0.065 * sin2(a))
    h = ov.front_hit(c, 0.0, 0.0)
    g = vc.Geo()
    vc.torus(g, (0, 0, 0), (0, 0, 1), 0.15, 0.036, I, major=16, minor=6)
    iso(c, g, (0, 0, h[0].z - 0.125))
    vc.box(c.geo, (0, 0, h[0].z - 0.115), (0.07, 0.34, 0.07), G)
    for a in (-37, 36):
        r = c.surf.radius(-0.10, a)
        g = vc.Geo()
        ellipsoid(g, (0, 0, 0), (0.13, 0.15, 0.10), D, u=10, v=6, e=2.8)
        vc.box(g, (0, 0.05, -0.02), (0.27, 0.09, 0.20), L)
        iso(c, g, vc.pol(-0.22, a, r + 0.17))


# --------------------------------------------------------------------------- outfit 4: warlord plate
def warlord_cuirass(c):
    """Closed breast and back plate with a central keel over two waist lames."""
    I, D = M("Iron"), M("IronDark")
    keel = lambda a: 0.07 * max(0.0, 1.0 - abs(ov.adiff(a, 0)) / 26.0)  # noqa: E731
    c.wrap(I, -0.87, -0.52, rows=3, cols=26, t=0.055, emb=0.05)
    c.wrap(D, -0.60, -0.26, rows=3, cols=26, t=0.085, emb=0.05)
    H.curved_wrap(c, I, -0.34, 0.60, rows=8, cols=26, t=0.10, emb=0.05, top=lambda a: -0.26 * sin2(a) ** 2,
                  hem=lambda a: -0.13 * max(0.0, math.cos(math.radians(a))) ** 3, shape=lambda y, a, r: r + keel(a))


YOKE_WIDE = [(0.38, 1.16), (0.62, 1.15), (0.70, 1.11), (0.74, 1.00), (0.78, 0.80), (0.82, 0.60)]  # just outside the bare shoulders


def warlord_gorget(c):
    """High collar plate that flares away from the neck, over a wide shoulder yoke with rivets."""
    I, D, G = M("Iron"), M("IronDark"), M("Gold")

    def yoke(y, a, r):
        si, co = abs(math.sin(math.radians(a))), math.cos(math.radians(a))
        deep = H._lerp_table(H.MANTLE_FRONT if co >= 0 else H.MANTLE_BACK, y) - 0.02
        return ((si / H._lerp_table(YOKE_WIDE, y)) ** 2.2 + (abs(co) / deep) ** 2.2) ** (-1 / 2.2)
    reg = c.wrap(D, 0.38, 0.82, rows=8, cols=24, t=0.05, emb=0.08, shape=yoke)
    reg["mask"] = lambda y, a: abs(math.cos(math.radians(a))) > 0.55
    c.wrap(I, 0.74, 0.98, rows=3, cols=20, t=0.05, emb=0.03, check=False,
           shape=lambda y, a, r: 0.49 + 0.12 * vc.smoothstep(0.76, 0.98, y))
    surf = vc.Surface(c.geo)
    for a in (-42, -14, 14, 42):
        h = surf.ray(vc.pol(0.50, a, 3.0), -radial(a))
        if h:
            ellipsoid(c.geo, tuple(h[0]), (0.045, 0.05, 0.045), G, u=6, v=4)


def warlord_pauldron(c):
    """Three wide lames with gilded rims under a domed crown and three stout rising spikes."""
    I, D, G, B = M("Iron"), M("IronDark"), M("Gold"), M("Bone")
    ox = c.outx
    H.hero_pauldron(c, horn=False, rivets=(), flare=1.0, cols=16, specs=((0.22, 0.64, 0.10, 0.24, 0.10), (0.02, 0.34, 0.09, 0.29, 0.12),
                                                                      (-0.20, 0.14, 0.15, 0.29, 0.12)))
    c.geo.mats = [G if m == D else m for m in c.geo.mats]
    crown(c, I, 0.72, 0.40, 0.13)
    surf = vc.Surface(c.geo)
    for da, y, ln in ((-46, 0.44, 0.44), (0, 0.50, 0.60), (46, 0.44, 0.44)):
        d = radial(90 * ox + da)
        h = surf.ray(vc.pol(y, 90 * ox + da, 3.0), -d)
        if h:
            tip = (d + Vector((0, 0.75, 0))).normalized()
            spike(c.geo, h[0] - tip * 0.07, h[0] + tip * ln, 0.115, B, segs=7)


def warlord_vambrace(c):
    """Iron vambrace with gilded rims and a row of three spikes on the outside."""
    H.hero_bracer(c, y1=0.03)
    G, D, B = M("Gold"), M("IronDark"), M("Bone")
    c.geo.mats = [G if m == D else m for m in c.geo.mats]
    surf = vc.Surface(c.geo)
    for y in (-0.34, -0.21, -0.08):
        a = 90 * c.outx
        h = surf.ray(vc.pol(y, a, 3.0), -radial(a))
        if h:
            spike(c.geo, h[0] - radial(a) * 0.03, h[0] + radial(a) * 0.20 + Vector((0, 0.05, 0)), 0.06, B, segs=6)


def warlord_tabard(c):
    """Cloth under the plates: a hip band and a long pointed panel in front (the cloak hangs behind)."""
    R, G = M("Cloth_Red"), M("Gold")
    c.wrap(M("Cloth_Dark"), -0.24, 0.20, rows=3, cols=24, t=0.05, emb=0.045)
    point = lambda a: -0.30 * (1.0 - abs(a) / 27.0)  # noqa: E731
    c.wrap(R, -1.08, 0.10, rows=7, arc=(-27, 27), cols=6, t=0.06, emb=0.04, shape=skirt_shape, hem=point)
    c.wrap(G, -1.12, -1.00, rows=2, arc=(-27, 27), cols=6, t=0.085, emb=0.05, shape=skirt_shape, hem=point, top=point, check=False)


def warlord_faulds(c):
    """Two flaring hip lames, open at the sides, and four heavy tassets with gilded edges."""
    I, D, G = M("Iron"), M("IronDark"), M("Gold")
    for arc in ((-70, 70), (110, 250)):
        c.wrap(D, -0.42, -0.08, rows=3, arc=arc, cols=12, t=0.07, emb=0.04, shape=skirt_shape)
    for cen in (-46, 46, 134, 226):
        H.tapered_plate(c, I, -0.86, -0.26, lambda v: 21 * (0.72 + 0.28 * v), centre=cen, rows=5, cols=4, t=0.05, emb=0.04,
                        shape=lambda y, a, r: 0.12 + 0.03 * vc.smoothstep(-0.3, -0.8, y), bot=lambda u: -0.08 * (1 - u * u), lining=G)


def warlord_belt(c):
    """Iron-plated war belt with a large round spiked buckle."""
    L, I, G, D = M("LeatherDark"), M("Iron"), M("Gold"), M("IronDark")
    c.wrap(L, -0.19, 0.18, rows=3, cols=28, t=0.10, emb=0.05, t_fn=lambda y, a: 0.11 - 0.07 * sin2(a))
    h = ov.front_hit(c, 0.0, 0.0)
    p, n = h[0], Vector((0, 0, -1))
    ov.pad(c.geo, p, n, 0.27, 0.23, 0.23, 0.05, G, segs=12)
    ov.pad(c.geo, p + n * 0.06, n, 0.18, 0.15, 0.23, 0.03, D, segs=12)
    spike(c.geo, p + n * 0.26, p + n * 0.40, 0.08, I, segs=6)


def warlord_cloak(c):
    """Ragged cloak on the back, hung under the yoke; stands clear of the legs (rigid, no cloth simulation)."""
    R, F = M("Cloth_Red"), M("Fur_Dark")
    rows, cols, y1 = 9, 12, 0.60
    O, I = [], []
    for i in range(rows):
        v = i / (rows - 1)  # 0 = hem
        o, n = [], []
        for j in range(cols + 1):
            u = -1 + 2 * j / cols
            jag = (0.16 if j % 2 else 0.0) + 0.10 * math.sin(2.3 * j)
            y = y1 + (-2.35 - jag - y1) * (1 - v)
            half = 0.62 + 0.28 * vc.smoothstep(1.0, 0.25, v)
            z = 0.80 - 0.10 * u * u + 0.26 * (1 - v) + 0.055 * (1 - v) * math.cos(3 * math.pi * u)
            p = Vector((half * u, y, z))
            o.append(p + Vector((0, 0, 0.03)))
            n.append(p - Vector((0, 0, 0.03)))
        O.append(o)
        I.append(n)
    vc.grid_solid(c.geo, R, O, I)
    for k in range(7):  # fur edge along the top
        x = -0.60 + 0.20 * k
        z = 0.80 - 0.10 * (x / 0.62) ** 2
        ellipsoid(c.geo, (x, y1 + 0.01, z - 0.02), (0.14, 0.11, 0.11), F, u=6, v=4)
        spike(c.geo, (x, y1 - 0.02, z + 0.03), (x * 1.05, y1 - 0.30, z + 0.13), 0.12, F, segs=5)


# --------------------------------------------------------------------------- tables
SETS = {
    "bare_chains": ["skull_chains", "spiked_pauldron:L", "wrapped_bracers", "hide_loin", "skull_belt"],
    "ring_fur": ["hide_girdle", "ring_harness", "fur_shoulders", "fur_cuffs", "fur_skirt", "ring_belt"],
    "warlord": ["warlord_cuirass", "warlord_gorget", "warlord_cloak", "warlord_pauldrons", "warlord_vambraces", "warlord_tabard",
                "warlord_faulds", "warlord_belt"],
}
DESCRIPTIONS = {
    "bare_chains": "bare chest with chains and trophy skulls, one spiked shoulder, hide loin flaps",
    "ring_fur": "bare chest with a ring harness, hide girdle, fur shoulders, cuffs and skirt",
    "warlord": "closed plate with gorget, spiked pauldrons, faulds, tabard and ragged cloak",
}
SHOULDERS = ["spiked_pauldron", "fur_shoulders", "warlord_pauldrons"]
BARE_TORSO = {"skull_chains": "outfit 2: the chest is bare by design, chains only", "ring_harness": "outfit 3: straps on bare skin"}


def register(helpers):
    global H
    H = helpers

    def S(name, cat, kind, desc, gen, slot, fn, attach=None):
        ov.part(ov.style(name, cat, kind, desc), gen, slot, fn, attach)

    S("skull_chains", "trophy", "accessory", "neck chains with three trophy skulls", "UpperTorso", "neck", skull_chains, "NeckAttachment")
    S("spiked_pauldron", "armour", "shell", "broad iron dome with three tall bone spikes", "UpperArm", "armour", spiked_pauldron)
    S("wrapped_bracers", "clothes", "shell", "leather forearm wraps with studs", "LowerArm", "armour", wrapped_bracer)
    S("hide_loin", "clothes", "shell", "hip wrap with long ragged hide flaps", "LowerTorso", "cloth", hide_loin)
    S("skull_belt", "trophy", "shell", "broad belt with a large skull and chain swags", "LowerTorso", "belt", skull_belt)
    S("hide_girdle", "armour", "shell", "laced hide girdle", "UpperTorso", "armour", hide_girdle)
    S("ring_harness", "armour", "accessory", "strap harness on a big iron ring", "UpperTorso", "sash", ring_harness)
    S("fur_shoulders", "clothes", "shell", "shaggy pelts over both shoulders", "UpperArm", "armour", fur_shoulders)
    S("fur_cuffs", "clothes", "shell", "hide forearm wraps with fur cuffs", "LowerArm", "armour", fur_cuffs)
    S("fur_skirt", "clothes", "shell", "pelt skirt with a hide flap", "LowerTorso", "cloth", fur_skirt)
    S("ring_belt", "clothes", "shell", "dark belt with ring buckle and pouches", "LowerTorso", "belt", ring_belt)
    S("warlord_cuirass", "armour", "shell", "closed keeled plate with waist lames", "UpperTorso", "armour", warlord_cuirass)
    S("warlord_gorget", "armour", "shell", "yoke and high collar plate", "UpperTorso", "cape", warlord_gorget, "NeckAttachment")
    S("warlord_cloak", "clothes", "accessory", "ragged cloak with a fur edge", "UpperTorso", "back", warlord_cloak, "BodyBackAttachment")
    S("warlord_pauldrons", "armour", "shell", "layered spiked pauldrons with gilded rims", "UpperArm", "armour", warlord_pauldron)
    S("warlord_vambraces", "armour", "shell", "spiked vambraces", "LowerArm", "armour", warlord_vambrace)
    S("warlord_tabard", "clothes", "shell", "hip band and long pointed front panel", "LowerTorso", "cloth", warlord_tabard)
    S("warlord_faulds", "armour", "shell", "hip lames and four tassets", "LowerTorso", "armour", warlord_faulds)
    S("warlord_belt", "armour", "shell", "plated war belt with a round buckle", "LowerTorso", "belt", warlord_belt)
