"""Basilisk enemy, static toy style (see enemy_beast_common.py for usage and conventions)."""
import math
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_beast_common as B  # noqa: E402

ID, SLUG, TITLE = "enemy-basilisk-v1", "basilisk", "Basilisk"
HEIGHT, MAX_TRIS, DEFAULT = 6.9, 10000, "basilisk_uncommon"
DESCRIPTION = ("Basilisk enemy in the chunky toy style of the owner's overview sheet: green segmented serpent coiled on the ground, raised neck with cream belly "
               "plates, block head with angry brows, webbed fins and crest with gold spines, gold band with diamond emblems. Static meshes, 6.9 studs high.")
DEVIATIONS = ["the coil is one closed ring; neck and tail grow out of it (the sheet hides that transition too)", "the band has one zigzag beside the front emblem; its exact place is read from the two sheet views",
              "sheet shading and surface grain are not reproduced (flat vertex colours)"]


def tier(name, look, options=(), **pal):
    base = dict(green="#4a7260", light="#64917a", dark="#38594b", web="#456f60", cream="#ecc993", cream2="#d9b37c", gold="#e6a530", ink="#17141a", gem="#c98a22",
                eye="#ffd24a")
    base.update(pal)
    return {"tier": name, "look": look, "palette": base, "options": list(options)}


PRESETS = {
    "basilisk_common": tier("Common", "dull olive, bone-coloured spines, no band and no emblems", ["plain"], green="#6b7148", light="#858a5c", dark="#535838",
                            web="#5d6140", cream="#d8c49a", cream2="#c0aa7e", gold="#b99a62"),
    "basilisk_uncommon": tier("Uncommon", "colours of the sheet"),
    "basilisk_rare": tier("Rare", "deep blue, blue gems, collar plates on the neck, glowing eyes", ["collar", "glow"], green="#2f5a86", light="#4a7fae", dark="#22446a",
                          web="#2c6f96", cream="#e6dcc4", cream2="#cdbf9f", gold="#eab13a", gem="#59d8ff", eye="#8af0ff"),
    "basilisk_legendary": tier("Legendary", "violet-black, ruby gems, collar plates, spikes along the coil, glowing eyes", ["collar", "glow", "spikes"], green="#4a3563",
                               light="#6a4e89", dark="#33244a", web="#7a2f66", cream="#ecd0a0", cream2="#cfae78", gold="#f4b838", gem="#ff4a3c", eye="#ff6a30"),
}
RC, HW, SEG = 1.7, .82, 18  # coil: middle radius, half width, segments
# coil cross-section (outwards, up); the first seven points are the cream foot
COIL = [(-.72, .0), (.6, .0), (.95, .22), (1.08, .6), (1.1, .64), (1.14, 1.12), (.99, 1.62), (.6, 1.98), (-.2, 2.12), (-.52, 1.99), (-.86, 1.72), (-.9, .5)]
COIL_COLOUR = ["cream2", "cream2", "cream", "cream2:0.8", "green", "green", "green", "light", "cream", "cream", "cream2", "dark"]
NECK = [(-1.45, 1.35, .8), (-.75, 1.5, 1.0), (-.12, 1.6, .5), (.0, 2.0, -.02), (.0, 2.7, -.02), (0, 3.4, .28), (0, 4.1, .5), (0, 4.75, .42), (0, 5.25, .05)]
TAIL = [(1.4, 1.75, 1.05), (.55, 2.08, 1.65), (-.5, 2.27, 1.78), (-1.45, 2.36, 1.55), (-2.15, 2.6, 1.28), (-2.5, 3.0, 1.12), (-2.42, 3.6, 1.05)]


NAPE, HEAD = Vector((0, 5.0, .15)), 1.16


def polar(a, r, y):
    return Vector((math.sin(a) * r, y, -math.cos(a) * r))  # angle 0 = front


def coil(P, o):
    g = P["coil"]
    rings, tags = [], []
    step = 2 * math.pi / SEG
    for s in range(SEG):
        for da, k, kind in ((-.016, 1, "d"), (0, .955, "d"), (.016, 1, "s")):
            a = (s + .5) * step + da
            rings.append([polar(a, RC + (x - .1) * k * HW + .1 * HW, y if y == 0 else 1.05 + (y - 1.05) * k) for x, y in COIL])
            tags.append(kind)
    B.ring_loft(g, rings, lambda p, i, t: B.shade(COIL_COLOUR[i], .72) if tags[p] == "d" else COIL_COLOUR[i], True)
    surf = B.Surface(g)

    def at(a, y):
        p, _ = surf.hit(polar(a, 6, y), polar(a, 0, y))
        q, _ = surf.hit(polar(a, 6, y + .12), polar(a, 0, y + .12))
        up = (q - p).normalized()
        n = up.cross(polar(a + math.pi / 2, 1, 0)).normalized()
        return p, n if n.dot(polar(a, 1, 0)) > 0 else -n
    if "plain" not in o:
        # band round the coil at two thirds of its height, with the zigzag of the sheet beside the front emblem
        pts, nor = [], []
        for k in range(54):
            a = 2 * math.pi * k / 54
            d = math.degrees(a)
            y = 1.4
            if 42 < d < 68:
                y = 1.4 + (.28 if d < 54 else -.2)
            p, n = at(a, y)
            pts.append(p)
            nor.append(n)
        B.strap(g, pts, nor, .1, .1, "gold", True)
        for deg, y, k in ((0, 1.34, 1.0), (98, 1.38, .66), (208, 1.38, .66), (142, .85, .66)):
            p, n = at(math.radians(deg), y)
            B.gem(g, p + n * .06, n, .46 * k, .52 * k, "gold", "gem", thick=.16)
    if "spikes" in o:
        for k in range(SEG):
            a = k * step
            if k == 0:
                continue
            p = polar(a, RC + .74 * HW, 1.82)
            out = polar(a, 1, 0)
            B.horn(g, [p, p + out * .16 + Vector((0, .26, 0)), p + out * .4 + Vector((0, .42, 0))], [.15, .1, .02], "gold", 5)


def fin(web, spines, ribs, gold_r, depth, tip_web=.9):
    """Gold spines (root, bend, tip) with scalloped skins between neighbours."""
    for r in ribs:
        n = len(r)
        length = sum((Vector(b) - Vector(a)).length for a, b in zip(r, r[1:]))
        k = min(1, .55 + length * .3)
        B.horn(spines, r, [gold_r * k * f for f in (.95, 1.05, .8, .06)], "gold", 6, step=max(.16, length / 5))
        assert n >= 3
    for a, b in zip(ribs, ribs[1:]):
        cut = [[B.lerp_list([Vector(p) for p in r], tip_web * i / 4) for i in range(5)] for r in (a, b)]
        B.panel(web, *cut, depth, .035, "web", 6, 4)


def build(preset):
    o, P = set(preset["options"]), B.Parts()
    coil(P, o)

    # neck: green back, cream plates in front; lower half and upper half are separate meshes
    path = B.spline(NECK, .44)
    n = len(path) - 1
    sec = B.ngon(12, .5)  # b > 0 is the belly side
    belly = lambda seg, i: "cream" if 1 <= i <= 3 else ("cream2" if i in (0, 4) else ("dark" if i in (8, 9) else ("light" if i in (6, 11) else "green")))
    sizes = [(.62, .62), (.72, .72), (.86, .84), (.88, .84), (.8, .76), (.68, .66), (.6, .6), (.54, .56), (.5, .5)]
    ref = lambda t: Vector((0, -max(0, 1 - 2.6 * t), -min(1, 2.2 * t) - .001))
    cut = round(n * .6)
    size = lambda a, b: [B.lerp_list(sizes, (a + (b - a) * i / 8) / n) for i in range(9)]
    for name, a, b in (("neck_lower", 0, cut), ("neck_upper", cut, n)):
        lo = max(0, a - 1) if a else 0
        B.tube(P[name], path[lo:b + 1], size(lo, b), sec, belly, lambda t, lo=lo, b=b: ref((lo + (b - lo) * t) / n), .045, .035, .68)
    if "collar" in o:
        for c, y in ((3.0, 1.0), (3.75, .92)):
            i = min(range(n), key=lambda k: abs(path[k].y - c) + (path[k].z > .9) * 9)
            t = (path[i + 1] - path[i - 1]).normalized()
            fwd = (Vector((0, 0, -1)) - t * -t.z).normalized()
            sx = t.cross(fwd)
            r = B.lerp_list(sizes, i / n)[0]
            mesh = P["neck_lower" if i < cut else "neck_upper"]
            B.strap(mesh, [path[i] + (sx * x + fwd * z) * r * 1.0 for x, z in B.ngon(12, 0)], [sx * x + fwd * z for x, z in B.ngon(12, 0)], .13, .13, "gold", True)
            B.gem(mesh, path[i] + fwd * (r + .1), fwd - t * .0, .24 * y, .3 * y, "gold", "gem", thick=.14)

    # tail: lies on the coil at the back and curls up beside the neck
    tp = B.spline(TAIL, .4)
    ts = [(.52, .4), (.52, .42), (.48, .4), (.44, .38), (.36, .34), (.26, .26), (.05, .06)]
    tcol = lambda seg, i: "cream2" if i in (1, 2, 3) else ("gold" if i in (0, 4) else ("light" if i in (7, 8) else "green"))
    tref = lambda t: Vector((-max(0, t - .45) * 2.2, -1 + max(0, t - .45) * 1.6, 0))
    B.tube(P["tail"], tp, ts, B.ngon(10, .5), tcol, tref, .045, .035, .68)
    ribs = [[(-2.42, 2.75, 1.14), (-2.78, 3.2, 1.2), (-2.78, 3.62, 1.2), (-2.62, 3.98, 1.18)],
            [(-2.44, 2.7, 1.1), (-2.62, 3.35, 1.06), (-2.44, 4.05, 1.0), (-1.95, 4.7, .95)],
            [(-2.42, 2.62, 1.05), (-2.2, 3.05, .98), (-1.85, 3.32, .92), (-1.35, 3.42, .86)]]
    fin(P["tail_fin"], P["tail_fin"], ribs, .13, .3)

    for name in ("tail", "tail_fin"):  # authored on the other side; the sheet has the tail at the creature's right
        P[name].verts = [Vector((-v.x, v.y, v.z)) for v in P[name].verts]

    # head
    g = P["head"]
    c = Vector((0, 5.55, -.55))
    skull = [c + Vector(p) for sx in (1, -1) for p in ((sx * .72, .62, -.62), (sx * .82, .3, -.62), (sx * .8, -.45, -.62), (sx * .66, -.72, -.3), (sx * .6, .84, -.1), (sx * .84, .35, .1),
                                                     (sx * .74, -.6, .3), (sx * .5, .62, .7), (sx * .6, -.2, .75), (sx * .2, .92, .1))] + [c + Vector((0, .62, -.72))]
    B.hull(g, skull, "green", .05, lambda m, q: "light" if m.z < -.7 or m.y > .6 else ("dark" if m.z > .5 or m.y < -.6 else "green"), 1.12)
    zf = c.z - .64
    # lower jaw wraps the front, snout sits on it
    jaw = [Vector((sx * x, y, z)) for sx in (1, -1) for x, y, z in ((.85, 5.3, zf + .16), (.84, 4.84, zf + .2), (.8, 5.3, zf - .04), (.6, 5.02, zf - .76), (.58, 4.7, zf - .68), (.7, 4.68, zf + .1))]
    B.hull(g, jaw, "cream", .05, lambda m, q: "cream2" if m.y < -.5 else "cream")
    snout = [Vector((sx * x, y, z)) for sx in (1, -1) for x, y, z in ((.5, 5.4, zf + .1), (.62, 5.05, zf + .1), (.36, 5.36, zf - .55), (.4, 5.3, zf - .82), (.42, 5.02, zf - .84), (.36, 4.96, zf - .74))]
    B.hull(g, snout, "light", .05, lambda m, q: "light" if m.y > .3 else "green")
    B.hull(g, [Vector((sx * x, y, z)) for sx in (1, -1) for x, y, z in ((.34, 5.36, zf - .3), (.35, 5.28, zf - .8), (.34, 5.46, zf - .3), (.32, 5.39, zf - .79))], "gold", .02)
    eyes = P["eyes_glow" if "glow" in o else "eyes"]

    def face(k):
        B.brow(k, (.71, 6.09, zf + .0), (.12, 5.83, zf - .05), (0, 0, -1), .17, "ink", .1)
        B.tc.plate(k, (.2, 5.18, zf - .84), (0, 0, -1), B.oval(.03, .045, 6), "ink", .03, .01)
    P.both("head", face)
    e = B.Geo()
    B.tc.plate(e, (.32, 5.72, zf - .03), (0, 0, -1), B.oval(.12, .2, 12), "eye" if "glow" in o else "ink", .04, .02)
    B.mirror(e, eyes)
    base = B.Geo()
    B.mirror(e, base)
    B.mirror(base, eyes)

    # frills: four gold spines per side, webbed
    def frill(k):
        fin(k, k, [[(.5, 6.1, -.3), (.98, 6.62, .2), (1.32, 6.88, .62), (1.68, 6.92, 1.1)], [(.62, 5.7, -.15), (1.28, 5.88, .32), (1.68, 5.88, .68), (2.02, 5.74, 1.08)],
                   [(.62, 5.3, -.1), (1.14, 5.08, .3), (1.42, 4.84, .55), (1.62, 4.5, .8)], [(.48, 5.05, .05), (.85, 4.6, .3), (1.0, 4.15, .42), (1.05, 3.68, .5)]], .125, .3)
    P.pair("frill", frill)
    # crest: spines on the middle line, front to back
    ribs = [[(0, 6.1, -1.02), (0, 6.45, -1.04), (0, 6.68, -.98), (0, 6.95, -.82)], [(0, 6.3, -.7), (0, 6.85, -.62), (0, 7.3, -.36), (0, 7.62, .08)],
            [(0, 6.4, -.2), (0, 6.95, .12), (0, 7.3, .58), (0, 7.42, 1.18)], [(0, 6.1, .15), (0, 6.35, .62), (0, 6.42, 1.1), (0, 6.3, 1.62)],
            [(0, 5.5, .35), (0, 5.55, .8), (0, 5.4, 1.18), (0, 5.1, 1.5)]]
    fin(P["crest"], P["crest"], ribs, .13, .3)
    for name in ("head", "crest", "eyes", "eyes_glow", "frill_l", "frill_r"):  # chunky toy head
        if name in P:
            P[name].verts = [NAPE + (v - NAPE) * HEAD for v in P[name].verts]
    return P


def joints():
    out = [("coil", None, (0, 0, 0)), ("neck_lower", "coil", (-1.0, 1.1, .9)), ("neck_upper", "neck_lower", (0, 3.6, .35)), ("head", "neck_upper", (0, 5.1, .1)),
           ("crest", "head", (0, 6.1, 0)), ("tail", "coil", (-.5, 2.05, 1.65)), ("tail_fin", "tail", (2.42, 2.7, 1.1))]
    out += [(f"frill_{n}", "head", (s * .7, 5.6, -.1)) for n, s in (("l", -1), ("r", 1))]
    return out + [(e, "head", (0, 5.68, -1.2)) for e in ("eyes", "eyes_glow")]


if __name__ == "__main__":
    B.main(sys.modules[__name__])
