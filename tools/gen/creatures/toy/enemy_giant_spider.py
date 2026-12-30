"""Giant spider enemy, static toy style (see enemy_beast_common.py for usage and conventions)."""
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_beast_common as B  # noqa: E402

ID, SLUG, TITLE = "enemy-giant-spider-v1", "giant_spider", "Giant Spider"
HEIGHT, MAX_TRIS, DEFAULT = 3.6, 6000, "giant_spider_uncommon"
DESCRIPTION = ("Giant spider enemy in the chunky toy style of the owner's overview sheet: dark grey block head with angry brows, glowing orange eyes and cream "
               "fangs, purple faceted abdomen with a raised gold line pattern, eight thick legs with gold bands. Static meshes, 3.6 studs high.")
DEVIATIONS = ["the gold pattern on the abdomen is mirrored left/right; the sheet draws it uneven", "sheet shading and surface grain are not reproduced (flat vertex colours)"]


def tier(name, look, options=(), **pal):
    base = dict(dark="#4b474c", dark2="#3a363b", purple="#67397f", purple2="#4d2b63", gold="#e0a02c", bone="#f0dfc0", ink="#17141a",
                eye="#ffa012", pupil="#cc3408", gem="#6fe0ff")
    base.update(pal)
    return {"tier": name, "look": look, "palette": base, "options": list(options)}


PRESETS = {
    "giant_spider_common": tier("Common", "dull brown-grey, bronze leg bands, abdomen without gold pattern", ["plain"], dark="#564d47", dark2="#443c37",
                                purple="#6a5570", purple2="#524258", gold="#9a7444", bone="#d9c8a8", eye="#f09a2a", pupil="#a8380c"),
    "giant_spider_uncommon": tier("Uncommon", "colours of the sheet"),
    "giant_spider_rare": tier("Rare", "blue-black with teal abdomen, cyan eyes, gem on the abdomen", ["gem"], dark="#3b4454", dark2="#2c3442", purple="#22688a",
                              purple2="#194d6b", gold="#e6b23c", eye="#5fe8ff", pupil="#0c5c9c", gem="#8af4ff"),
    "giant_spider_legendary": tier("Legendary", "black with crimson abdomen, red eyes, gem, gold spikes on back and knees", ["gem", "spikes"], dark="#2c2a30",
                                   dark2="#201e24", purple="#a32230", purple2="#741824", gold="#f2b636", eye="#ff5a2a", pupil="#7a0808", gem="#ff8a3c"),
}
LEGS = [((.62, 1.45, -.85), (1.22, 1.78, -1.55), (1.45, 0, -2.2), .86), ((.72, 1.6, -.4), (1.68, 2.15, -.85), (2.3, 0, -1.2), 1.0),
        ((.72, 1.65, .05), (1.8, 2.38, .45), (2.5, 0, .75), 1.03), ((.6, 1.6, .4), (1.5, 2.3, 1.45), (2.05, 0, 2.25), 1.0)]
AB = Vector((0, 2.45, 1.3))  # abdomen centre


def leg(up, low, a, k, f, s, spikes):
    a, k, f = (Vector(p) for p in (a, k, f))
    out = Vector((f.x - a.x, 0, f.z - a.z)).normalized()
    sec = B.ngon(6)
    ref = lambda t: out + Vector((0, .5, 0))
    paint = lambda seg, i: "dark:1.12" if i in (0, 1, 2) and i % 2 else "dark"
    mid = a.lerp(k, .5) + Vector((0, .14, 0))
    B.tube(up, [a, mid, k + Vector((0, .02, 0))], [(.26 * s, .26 * s), (.3 * s, .3 * s), (.3 * s, .3 * s)], sec, paint, lambda t: (0, 1, 0))
    # the shin starts as a rounded knee cap that covers the end of the upper leg
    into = (k - mid).normalized()
    p = [k - into * .2 + Vector((0, .26 * s, 0)), k + into * .05 + Vector((0, .2 * s, 0)), k.lerp(f, .1) + out * .2, k.lerp(f, .34) + out * .24, k.lerp(f, .64) + out * .2, f]
    r = [.1 * s, .25 * s, .325 * s, .315 * s, .245 * s, .1 * s]
    B.tube(low, p, [(x, x) for x in r], sec, paint, ref)

    def band(g, at, axis, rad):
        axis = axis.normalized()
        u = (out - axis * out.dot(axis)).normalized()
        w = axis.cross(u)
        pts = [at + (w * x + u * y) * rad for x, y in B.ngon(6)]
        B.strap(g, pts, [p_ - at for p_ in pts], .085, .075, "gold", True, .06)
    band(low, p[2].lerp(p[3], .12), p[3] - p[1], .34 * s)
    band(low, p[4].lerp(p[3], .12), p[4] - p[3], .262 * s)
    if spikes:
        B.horn(low, [k + Vector((0, .2, 0)), k + out * .14 + Vector((0, .5, 0)), k + out * .34 + Vector((0, .74, 0))], [.13, .09, .02], "gold", 5)


def build(preset):
    o, P = set(preset["options"]), B.Parts()
    # abdomen: faceted egg, higher and wider in front, tip down at the back
    g = P["abdomen"]
    axis = Vector((0, -.32, 1)).normalized()
    upv = Vector((0, 1, .32)).normalized()
    rings = []
    for t, r, h in ((-1.18, .55, .5), (-.72, 1.0, .95), (.05, 1.24, 1.16), (.75, .98, .92), (1.28, .42, .38)):
        rings += [AB + axis * t + Vector((1, 0, 0)) * (x * r) + upv * (y * h) for x, y in B.ngon(8, .5)]
    B.hull(g, rings, "purple", .045, lambda n, c: "dark2" if n.y < -.45 else ("purple:1.12" if n.y > .7 else ("purple" if n.y > -.05 else "purple2")), 1.14)
    surf = B.Surface(g)
    wrap = lambda pts, closed=False, w=.075: surf.wrap(g, pts, AB, w, .085, "gold", closed)
    if "plain" not in o:
        half = [(0, 1, .62), (.62, .86, .5), (.5, .5, .74), (.82, .34, .74), (.66, -.12, 1), (0, .28, 1.15)]
        wrap(half + [(-x, y, z) for x, y, z in half[-2:0:-1]], True)
        wrap([(.62, .86, .5), (.74, .8, .05), (.4, .95, -.28), (0, 1, -.12), (-.4, .95, -.28), (-.74, .8, .05), (-.62, .86, .5)])
        for s in (1, -1):
            wrap([(s * .4, .95, -.28), (s * .3, .62, -.8)])
    if "gem" in o:
        p, n = surf.hit(AB + Vector((0, 6, 1.6)), AB)
        B.gem(g, p + n * .02, n, .3, .42, "gold", "gem", (0, 0, -1))
    if "spikes" in o:
        for x, y, z in ((.42, 1, -.05), (.5, 1, .55), (0, 1, .1), (.3, .45, 1)):
            for s in ((1, -1) if x else (1,)):
                d = Vector((s * x, y, z)).normalized()
                p, n = surf.hit(AB + d * 6, AB)
                B.horn(g, [p - d * .08, p + d * .25, p + d * .5 + Vector((0, .0, .16))], [.15, .1, .02], "gold", 5)
    # thorax: three arched plates (front one purple), dark core that carries the legs
    g = P["body"]
    B.block(g, (0, 1.62, -.2), (1.45, .9, 1.9), "dark", (.9, .9), cut=.28, bevel=.08)
    B.block(g, (0, 1.2, -.2), (1.05, .5, 1.5), "dark2", (1.25, 1.2), cut=.28, bevel=.06)
    for z, r, m in ((.16, .84, "dark"), (-.24, .92, "dark"), (-.72, .88, "purple")):
        pts = [Vector((x * r * 1.08, 1.8 + max(y, -.3) * r * (1.12 if abs(dz) < .2 else .98), z + dz)) for x, y in B.ngon(8, .5) for dz in (-.27, -.14, .14, .27)]
        B.hull(g, pts, m, .07, (lambda n, c: "purple" if n.y > .3 or abs(n.x) > .6 else "purple2") if m == "purple" else None)
    # head
    g = P["head"]
    c = Vector((0, 1.62, -1.5))
    pts = [c + Vector(p) for y, hx, zf, zb in ((-.72, .5, -.42, .3), (-.42, .78, -.62, .45), (.35, .8, -.62, .5), (.74, .5, -.3, .4))
           for sx in (1, -1) for p in ((sx * hx, y, zb), (sx * hx, y, zf + .24), (sx * (hx - .22), y, zf))]
    B.hull(g, pts, "dark", .06, lambda n, q: "dark:1.12" if n.y > .5 else ("dark2" if n.y < -.4 else "dark"))
    front = B.Surface(g)

    def face(k):
        z = lambda x, y: front.hit((x, y, -9), (x, y, 0))[0].z
        a, b = Vector((.66, 1.92, z(.56, 1.9) - .0)), Vector((.12, 1.66, z(.12, 1.66)))
        a.x = .6
        B.brow(k, a, b, (0, 0, -1), .16, "ink", .1)
    P.both("head", face)
    for s in (1, -1):
        B.horn(g, [(s * .33, 1.28, -2.0), (s * .36, 1.05, -2.2), (s * .33, .82, -2.24), (s * .27, .58, -2.12)], [.13, .155, .11, .02], "bone", 7)

    def eye(k):
        out = [(-.23, -.24), (.17, -.24), (.25, -.16), (.25, .2), (.17, .24), (-.23, .08)]
        z = front.hit((.33, 1.52, -9), (.33, 1.52, 0))[0].z
        B.tc.plate(k, (.33, 1.52, z - .015), (0, 0, -1), out, "eye", .05, .03)
        B.tc.plate(k, (.21, 1.49, z - .04), (0, 0, -1), [(-.05, -.2), (.05, -.2), (.05, .14), (-.05, .14)], "pupil", .03, .02)
    P.both("eyes_glow", eye)
    for i, (a, k, f, s) in enumerate(LEGS, 1):
        up, low = B.Geo(), B.Geo()
        leg(up, low, a, k, f, s, "spikes" in o)
        P.pair(f"leg{i}_upper", lambda q, src=up: copy(src, q))
        P.pair(f"leg{i}_lower", lambda q, src=low: copy(src, q))
    return P


def copy(src, dst):
    tmp = B.Geo()
    B.mirror(src, tmp)
    B.mirror(tmp, dst)


def joints():
    out = [("body", None, (0, 1.5, -.2)), ("abdomen", "body", (0, 2.0, .35)), ("head", "body", (0, 1.65, -1.0)), ("eyes_glow", "head", (0, 1.52, -2.1))]
    for i, (a, k, f, s) in enumerate(LEGS, 1):
        for n, sx in (("l", -1), ("r", 1)):
            out += [(f"leg{i}_upper_{n}", "body", (sx * a[0], a[1], a[2])), (f"leg{i}_lower_{n}", f"leg{i}_upper_{n}", (sx * k[0], k[1], k[2]))]
    return out


if __name__ == "__main__":
    B.main(sys.modules[__name__])
