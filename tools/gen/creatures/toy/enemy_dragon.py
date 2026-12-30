"""Dragon enemy, static toy style (see enemy_beast_common.py for usage and conventions)."""
import math
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_beast_common as B  # noqa: E402

ID, SLUG, TITLE = "enemy-dragon-v1", "dragon", "Dragon"
HEIGHT, MAX_TRIS, DEFAULT = 10.6, 12000, "dragon_uncommon"
DESCRIPTION = ("Dragon enemy in the chunky toy style of the owner's overview sheet: red, four thick clawed legs, big wings with gold bones, dark horns, block head with "
               "angry brows and gold jaw, cream-gold belly plates, scale mane, scaled back and tail. Static meshes, 10.6 studs high.")
DEVIATIONS = ["both wings and all legs stand symmetrically; the sheet shows a light turn of the body", "sheet shading and surface grain are not reproduced (flat vertex colours)"]


def tier(name, look, options=(), **pal):
    base = dict(red="#923032", light="#b4443a", dark="#6c2227", brown="#66332c", wing="#8a2e2c", plate="#e2a94c", plate2="#c98f38", gold="#e6a22c", horn="#453f44",
                claw="#56525a", ink="#17141a", gem="#c98a22", eye="#ffd24a")
    base.update(pal)
    return {"tier": name, "look": look, "palette": base, "options": list(options)}


PRESETS = {
    "dragon_common": tier("Common", "dull rust brown, bone-coloured bones, no gold straps", ["plain"], red="#83503c", light="#9b6549", dark="#63392c", brown="#553428",
                          wing="#7a4a3a", plate="#cbb084", plate2="#b0956a", gold="#b4935e", horn="#5a4f48"),
    "dragon_uncommon": tier("Uncommon", "colours of the sheet"),
    "dragon_rare": tier("Rare", "steel blue, chest gem, brow gem, glowing eyes", ["glow", "armour"], red="#2f5688", light="#4777ac", dark="#20406a", brown="#253a58",
                        wing="#2b6a94", plate="#dfcf9e", plate2="#c2ae78", gold="#ecb23a", gem="#5fdcff", eye="#8af0ff"),
    "dragon_legendary": tier("Legendary", "black with ember wings, chest gem, brow gem, gold horn rings and tail blades, glowing eyes", ["glow", "armour", "royal"],
                             red="#352f38", light="#4b4450", dark="#242027", brown="#1d1a20", wing="#a5331f", plate="#e8a23a", plate2="#c67a26", gold="#f6ba3a", horn="#8f1f1c",
                             claw="#c9b48a", gem="#ff5a2a", eye="#ff6a30"),
}
TAIL = [(0, 3.7, 2.7), (0, 3.55, 3.9), (-.1, 2.85, 5.1), (-.35, 2.0, 6.2), (-.8, 1.3, 7.2), (-1.45, .85, 8.1), (-2.2, .72, 8.8)]
FRONT = [(0, 7.25, -2.55), (0, 6.5, -2.72), (0, 5.7, -2.9), (0, 4.85, -2.98), (0, 4.0, -2.8), (0, 3.25, -2.3), (0, 2.75, -1.5), (0, 2.6, -.5)]  # belly plate line
HIND = Vector((1.62, 0, 2.15))
FORE = Vector((1.78, 0, -1.55))
DROP = .55  # the body rides this much lower than authored: short, heavy legs
NAPE, HEAD = Vector((0, 7.4, -2.1)), 1.14


def rings_hull(g, rings, mat, bevel, paint):
    B.hull(g, [Vector((sx * x, y, z)) for r in rings for x, y, z in r for sx in (1, -1)], mat, bevel, paint)


def copy(src, dst):
    tmp = B.Geo()
    B.mirror(src, tmp)
    B.mirror(tmp, dst)


def body_paint(n, c):
    return "light" if n.y > .75 else ("dark" if n.y < -.5 else "red")


def foot(g, c, w, d, h, toes=3):
    c = Vector(c)
    pts = [c + Vector((sx * w * a, y, z)) for sx in (.5, -.5) for a, y, z in ((1, 0, d * .5), (1, 0, -d * .38), (.82, 0, -d * .5), (.98, h * .55, -d * .34), (.8, h * .5, -d * .48),
                                                                      (.82, h, -d * .1), (.8, h * 1.05, d * .42), (1, h * .6, d * .48))]
    B.hull(g, pts, "light", .07, lambda n, q: "red" if n.y < .35 and n.z > -.5 else "light")
    for k in range(toes):
        x = (k - (toes - 1) / 2) * w * .32
        z = c.z - d * .5 + abs(k - 1) * .08
        claw = [Vector((c.x + x + sx * a, y, z + dz)) for sx in (1, -1) for a, y, dz in ((.24, 0, .3), (.24, 0, -.24), (.15, 0, -.46), (.24, h * .56, .3), (.22, h * .68, 0), (.16, h * .5, -.3))]
        B.hull(g, claw, "claw", .05)


def scale_row(g, c, back, up, w, count, length, mat, spread=.85, thick=.1, lift=.12):
    """Row of overlapping scales across the ridge at c, pointing back; the middle one is the longest."""
    c, back, up = Vector(c), Vector(back).normalized(), Vector(up).normalized()
    side = up.cross(back).normalized()
    order = sorted(range(count), key=lambda k: -abs(k - (count - 1) / 2))
    for k in order:
        t = (k - (count - 1) / 2) / max(1, (count - 1) / 2)
        n = (up + side * t * spread).normalized()
        a = c + side * (w * t * .78) - up * (w * t * t * .42)
        d = (back + side * t * .3).normalized()
        B.leaf(g, a, a + d * length * (1 - .16 * abs(t)), n, w * (.42 if count > 1 else .5), mat if k % 2 == (count // 2) % 2 else B.shade(mat, .9), thick, lift)


def leg_front(o):
    def make(g):
        x, z = FORE.x, FORE.z
        upper = B.Geo()
        B.hull(upper, [Vector((x + dx, y, z + dz)) for y, x0, x1, z0, z1 in ((5.25, -.65, .35, -.45, .7), (4.7, -.8, .78, -.85, 1.0), (3.5, -.75, .9, -1.0, 1.0), (2.3, -.66, .72, -.75, .8))
                   for dx, dz in ((x0, z0 + .2), (x0 + .2, z0), (x1 - .3, z0), (x1, z0 + .3), (x1, z1 - .3), (x1 - .3, z1), (x0, z1))], "red", .09, body_paint)
        copy(upper, g)
        B.hull(g, [Vector((x + dx, y, z + dz)) for y, x0, x1, z0, z1 in ((2.65, -.74, .8, -.84, .84), (.5, -.84, .92, -.86, .88))
                   for dx, dz in ((x0, z0 + .2), (x0 + .2, z0), (x1 - .2, z0), (x1, z0 + .2), (x1, z1 - .2), (x1 - .2, z1), (x0, z1))], "red", .09, None)
        foot(g, (x + .03, 0, z - .3), 2.05, 2.35, 1.3)
        surf = B.Surface(upper)
        # shoulder: scales under a gold strap
        for y, zz, l, w in ((4.55, .55, 1.45, .46), (4.5, -.2, 1.75, .52), (4.5, -.9, 1.4, .44)):
            B.leaf(g, (x + .55, y + .3, z + zz * .8), (x + 1.02, y + .45 - l, z + zz), (1, .25, zz * .3), w, "red:1.06" if zz != -.2 else "light", .13, .06)
        if "plain" not in o:
            surf.wrap(g, [(.15, 1, .75), (.5, .95, .2), (.95, .75, -.45), (1, .2, -.95), (.75, -.35, -1)], (x, 4.2, z), .2, .3, "gold")
    return make


def leg_hind(g):
    x, z = HIND.x, HIND.z
    B.hull(g, [Vector((x + dx, y, z + dz)) for y, x0, x1, z0, z1 in ((4.15, -.7, .2, -.7, .8), (3.5, -.8, .72, -1.15, 1.2), (2.4, -.8, .92, -1.35, 1.25), (1.4, -.7, .7, -1.0, .8))
               for dx, dz in ((x0, z0 + .3), (x0 + .2, z0), (x1 - .35, z0), (x1, z0 + .45), (x1, z1 - .45), (x1 - .35, z1), (x0, z1))], "red", .09, body_paint)
    B.hull(g, [Vector((x + dx, y, z + dz)) for y, x0, x1, z0, z1 in ((1.9, -.64, .68, -.6, .95), (.5, -.76, .82, -.7, 1.02))
               for dx, dz in ((x0, z0 + .2), (x0 + .2, z0), (x1 - .2, z0), (x1, z0 + .2), (x1, z1 - .2), (x1 - .2, z1), (x0, z1))], "red", .08, None)
    foot(g, (x + .03, 0, z - .2), 1.9, 2.3, 1.1)


def wing(o):
    def make(g):
        shoulder, elbow, wrist = Vector((.95, 5.75, .1)), Vector((2.05, 6.65, .75)), Vector((2.75, 9.2, .7))
        # outer edge, two gold fingers, inner rib along the body
        f0 = [wrist, (4.4, 8.45, 1.05), (5.35, 6.9, 1.45), (5.75, 5.2, 1.8)]
        f1 = [wrist, (3.95, 8.1, 1.15), (4.7, 6.55, 1.65), (4.95, 4.55, 2.05)]
        f2 = [wrist, (3.0, 7.6, 1.2), (3.12, 5.9, 1.6), (3.05, 4.15, 1.85)]
        f3 = [wrist, (2.3, 7.2, .95), (1.75, 5.9, 1.0), (1.15, 4.5, 1.05)]
        for a, b, d, f in ((f0, f1, .1, .98), (f1, f2, .2, .96), (f2, f3, .2, .96)):
            cut = [[B.lerp_list([Vector(p) for p in r], .05 + (f - .05) * i / 6) for i in range(7)] for r in (a, b)]
            B.panel(g, *cut, d, .045, "wing", 6, 6, .1)
        B.tube(g, [shoulder - Vector((.4, .25, 0)), shoulder, elbow, elbow.lerp(wrist, .5) + Vector((-.04, 0, 0)), wrist], [(.4, .42), (.4, .42), (.32, .36), (.26, .3), (.24, .28)],
               B.ngon(6, .5), lambda s, i: "light" if i in (0, 5) else "red", lambda t: (0, 0, -1))
        for f, r in ((f1, .23), (f2, .19)):
            path = [Vector(p) for p in f]
            B.tube(g, B.spline(path, .9), [(r * 1.1, r * 1.1), (r, r), (r * .9, r * .9), (r * .35, r * .35)], B.ngon(6, .5), lambda s, i: "gold" if i % 2 else "gold:1.1", lambda t: (0, 0, -1))
        B.tube(g, B.spline([Vector(p) for p in f0], 1.0), [(.17, .17), (.15, .15), (.12, .12), (.03, .03)], B.ngon(5, .5), lambda s, i: "light", lambda t: (0, 0, -1))
        # gold cap with its claw on the wrist
        B.hull(g, [wrist + Vector(p) for p in ((-.36, -.42, -.34), (.34, -.42, -.34), (-.36, -.42, .34), (.42, -.42, .34), (-.4, .12, -.36), (.46, .06, -.36), (-.4, .12, .36), (.5, .06, .36),
                                              (-.2, .4, -.26), (.3, .34, -.26), (-.2, .4, .26), (.3, .34, .26), (-.42, .72, -.1), (-.42, .72, .1))], "gold", .06)
        if "plain" not in o:
            B.strap(g, [(-.03, 6.33, .6), (.5, 6.36, .6), (1.0, 6.28, .6), (1.5, 6.55, 1.02), (2.02, 6.95, 1.14), (2.34, 7.7, 1.1)], [(0, .8, .6), (0, .8, .6), (0, .8, .6), (-.2, .6, .7), (-.2, .3, 1), (-.2, .1, 1)], .15, .13, "gold", False, .2)
    return make


def head(P, o):
    g = P["head"]
    zf = -3.75
    skull = [(1.1, 8.75, zf + .05), (1.28, 8.2, zf), (1.25, 7.3, zf), (1.05, 6.95, zf + .5), (.95, 9.25, -3.0), (1.3, 8.5, -2.7), (1.25, 7.4, -2.4), (.85, 9.2, -2.1), (1.0, 8.2, -1.7), (.8, 7.2, -1.8)]
    rings_hull(g, [skull], "red", .07, lambda n, q: "light" if n.z < -.75 or n.y > .55 else ("dark" if n.z > .4 or n.y < -.5 else "red"))
    # jaw wraps the front; the snout sits on it
    rings_hull(g, [[(1.31, 7.62, zf + .5), (1.31, 7.0, zf + .55), (1.31, 7.56, zf - .1), (1.26, 6.95, zf - .08), (.9, 7.16, zf - 1.2), (.88, 6.62, zf - 1.1), (1.0, 6.62, zf + .3)]], "plate", .06,
               lambda n, q: "plate2" if n.y < -.5 else "plate")
    rings_hull(g, [[(.95, 7.8, zf + .1), (1.1, 7.3, zf + .1), (.7, 7.78, zf - .5), (.74, 7.7, zf - 1.2), (.8, 7.12, zf - 1.28), (.96, 7.2, zf - .4), (.68, 7.75, zf - 1.14)]], "red", .07,
               lambda n, q: "light" if n.y > .4 or n.z < -.7 else "red")

    def half(k):
        B.brow(k, (1.12, 8.74, zf + .04), (.16, 8.38, zf - .05), (0, 0, -1), .25, "ink", .15)
        B.tc.plate(k, (.42, 7.48, zf - 1.26), (0, -.05, -1), B.oval(.055, .075, 6), "ink", .04, .015)
        # cheek fin, mane beside the head
        B.leaf(k, (1.22, 7.55, -3.2), (1.75, 8.15, -2.3), (1, -.1, -.5), .26, "gold", .12)
        for a, b, w, m in (((1.05, 8.55, -2.5), (1.95, 8.6, -1.35), .4, "light"), ((1.12, 7.95, -2.35), (2.0, 7.7, -1.25), .4, "red"), ((1.1, 7.35, -2.4), (1.75, 6.6, -1.6), .38, "light"),
                           ((.95, 6.95, -2.5), (1.45, 5.95, -2.0), .36, "red"), ((.8, 9.0, -2.1), (1.45, 9.05, -.85), .36, "brown")):
            B.leaf(k, a, b, (1, .25, -.45), w, m, .15)
        # forehead scales
        B.leaf(k, (.42, 8.85, zf - .02), (.95, 9.72, -2.55), (.25, .8, -.7), .36, "light", .12)
        horn = [(.72, 9.1, -2.6), (.98, 9.75, -2.05), (1.12, 10.1, -1.25), (1.18, 10.3, -.55), (1.22, 10.75, .05)]
        B.horn(k, horn, [.58, .58, .47, .32, .05], "horn", 7, 1.0, .85, .09)
        if "royal" in o:
            p, q = Vector(horn[1]), Vector(horn[2])
            c, ax = p.lerp(q, .1), (q - p).normalized()
            u = ax.cross(Vector((1, 0, 0))).normalized()
            w = ax.cross(u)
            B.strap(k, [c + (u * x + w * y) * .57 for x, y in B.ngon(8)], [u * x + w * y for x, y in B.ngon(8)], .12, .12, "gold", True)
    P.both("head", half)
    B.leaf(g, (0, 8.5, zf - .1), (0, 9.75, -2.7), (0, .75, -.75), .4, "light:1.05", .16)
    if "armour" in o:
        B.gem(g, (0, 8.93, zf + .12), (0, .62, -.8), .3, .42, "gold", "gem", thick=.2)
    e = B.Geo()
    B.tc.plate(e, (.5, 8.12, zf - .03), (0, 0, -1), B.oval(.18, .31, 12), "eye" if "glow" in o else "ink", .06, .03)
    name = "eyes_glow" if "glow" in o else "eyes"
    back = B.Geo()
    B.mirror(e, back)
    B.mirror(back, P[name])
    B.mirror(e, P[name])


def build(preset):
    o, P = set(preset["options"]), B.Parts()
    # torso: chest block, sloping hips
    g = P["torso"]
    rings_hull(g, [[(.95, 6.15, -1.3), (1.0, 6.2, .3), (1.45, 5.5, -2.0), (1.6, 5.4, .8), (1.5, 4.2, -2.35), (1.65, 4.0, .9), (1.2, 3.1, -1.9), (1.25, 2.7, .8), (.7, 2.75, -1.4), (.95, 5.8, -2.1)]],
               "red", .1, body_paint)
    rings_hull(g, [[(1.0, 5.75, .2), (1.4, 5.0, .2), (1.4, 2.9, .2), (.9, 2.55, .4), (.9, 5.0, 2.2), (1.35, 4.2, 2.6), (1.2, 2.9, 2.8), (.75, 4.35, 3.1), (.8, 3.0, 3.2)]], "red", .1, body_paint)
    # neck
    n = P["neck"]
    rings_hull(n, [[(1.0, 5.3, -2.35), (1.3, 5.4, -1.5), (1.0, 5.6, -.4), (.95, 6.6, -2.55), (1.12, 6.6, -1.9), (.85, 6.9, -.95), (.8, 7.8, -2.6), (.95, 7.9, -2.2), (.75, 7.9, -1.5)]], "red", .09,
               lambda m, c: "dark" if m.z > .5 else "red")
    # belly plates: chevrons, each overlapping the next one from above
    line = B.spline(FRONT, .72)
    widths = [.74, .8, .92, 1.02, 1.08, 1.05, .95, .8]
    k = len(line) - 1
    for i in range(k):
        a, b = line[i], line[i + 1]
        t = (b - a).normalized()
        out = Vector((0, t.z, -t.y)).normalized()
        out = out if out.dot(Vector((0, -.3, -1))) > 0 else -out
        w0, w1 = B.lerp_list(widths, i / k), B.lerp_list(widths, (i + 1) / k)
        rings = []
        for c, w, drop, up in ((a - t * .05, w0, .16, .06), (b, w1, .34, .15), (b + t * .05, w1 * .97, .34, .02)):
            f, bk = c + out * up, c - out * .6
            rings.append([f + Vector((-w, 0, 0)) - out * .28, f + Vector((-w * .5, 0, 0)) + t * drop * .5 + out * .1, f + t * drop + out * .2, f + Vector((w * .5, 0, 0)) + t * drop * .5 + out * .1,
                          f + Vector((w, 0, 0)) - out * .28, bk + Vector((w * .9, 0, 0)), bk + Vector((-w * .9, 0, 0))])
        B.ring_loft(n if (a.y + b.y) / 2 > 5.6 else g, rings, lambda p, s, tt: "plate:0.7" if p == 1 else ("plate" if s in (1, 2) else "plate2:1.08"))
    if "armour" in o:
        B.gem(g, (0, 5.0, -3.34), (0, .08, -1), .55, .72, "gold", "gem", thick=.26)
    # mane down the neck
    for y, z, w, count, l, m in ((9.05, -1.95, .8, 3, 1.2, "brown"), (8.4, -1.62, 1.1, 5, 1.35, "red:1.1"), (7.8, -1.5, 1.15, 5, 1.35, "red"), (7.1, -1.05, 1.2, 5, 1.35, "brown"), (6.5, -.55, 1.15, 3, 1.2, "red")):
        scale_row(P["neck"] if y < 8.2 else P["head"], (0, y, z), (0, -.75, .8), (0, .45, 1), w, count, l, m, .9, .15, .12)
    for s in (1, -1):
        for y, z, l in ((6.75, -1.9, 1.25), (6.1, -1.5, 1.2)):
            B.leaf(P["neck"], (s * 1.02, y, z), (s * 1.42, y - l, z + .35), (s, .2, -.2), .4, "light" if l > 1.2 else "red", .13)
    # scales along the back
    for y, z, w, count, m in ((6.18, .35, .95, 3, "light"), (5.72, 1.05, 1.1, 3, "red:1.1"), (5.2, 1.8, 1.05, 3, "light"), (4.62, 2.5, .95, 3, "red:1.1")):
        scale_row(g, (0, y, z), (0, -.45, 1), (0, 1, .5), w, count, 1.2, m, .7, .13, .16)
    # tail in two parts, gold plates below
    path = B.spline(TAIL, .62)
    m = len(path) - 1
    sizes = [(1.1, 1.05), (1.0, .98), (.82, .8), (.64, .62), (.46, .46), (.3, .3), (.1, .1)]
    half = m // 2
    size = lambda a, b: [B.lerp_list(sizes, (a + (b - a) * i / 6) / m) for i in range(7)]
    for name, a, b in (("tail_base", 0, half), ("tail_tip", half, m)):
        lo = max(0, a - 1) if a else 0
        B.tube(P[name], path[lo:b + 1], size(lo, b), B.ngon(10, .5), lambda s, i: "plate" if i in (1, 2, 3) else ("plate2:1.1" if i in (0, 4) else ("light" if i in (6, 8) else "red")),
               lambda t: (0, -1, -.05), .035, .035, .72)
    for i in range(1, m):
        t = (path[i + 1] - path[i - 1]).normalized()
        up = (Vector((0, 1, 0)) - t * t.y).normalized()
        w, h = B.lerp_list(sizes, i / m)
        mesh = P["tail_base" if i <= half else "tail_tip"]
        scale_row(mesh, path[i] + up * h * .95 - t * .2, t, up, w * .85 + .08, 3 if w > .3 else 1, .55 + w * .75, "light" if i % 2 else "red:1.1", .75, .06 + w * .08, .1 + w * .12)
        if "royal" in o and i % 2 == 0:
            r = path[i] + up * h
            B.horn(mesh, [r, r + up * .35 + t * .12, r + up * .62 + t * .42], [.17 * w + .08, .12, .02], "gold", 5)
    if "royal" in o:
        for s in (1, -1):
            e, t = path[-1], (path[-1] - path[-2]).normalized()
            side = t.cross(Vector((0, 1, 0))).normalized() * s
            B.leaf(P["tail_tip"], e - t * .4, e + t * .75 + side * .7, (0, 1, 0), .3, "gold", .12)
    P.pair("wing", wing(o))
    head(P, o)
    for n in ("head", "eyes", "eyes_glow"):  # chunky toy head
        if n in P:
            P[n].verts = [NAPE + (v - NAPE) * HEAD for v in P[n].verts]
    for n in P:
        P[n].verts = [v - Vector((0, DROP, 0)) for v in P[n].verts]
    P.pair("leg_front", leg_front(o))
    P.pair("leg_hind", leg_hind)
    return P


def joints():
    mid = B.spline(TAIL, .62)
    out = [("torso", None, (0, 4.2, .2)), ("neck", "torso", (0, 5.6, -1.4)), ("head", "neck", (0, 7.7, -2.1)), ("tail_base", "torso", (0, 3.7, 2.7)),
           ("tail_tip", "tail_base", tuple(mid[(len(mid) - 1) // 2]))]
    for n, s in (("l", -1), ("r", 1)):
        out += [(f"leg_front_{n}", "torso", (s * 1.6, 4.7, -1.5)), (f"leg_hind_{n}", "torso", (s * 1.5, 3.7, 2.15)), (f"wing_{n}", "torso", (s * .95, 5.75, .1))]
    out += [(e, "head", (0, 8.12, -3.77)) for e in ("eyes", "eyes_glow")]
    return [(n, q, at if n.startswith("leg") else (at[0], at[1] - DROP, at[2])) for n, q, at in out]


if __name__ == "__main__":
    B.main(sys.modules[__name__])
