"""All parts. Frames are flat: emissive bands between chamfered outlines, lit from above by colour
(no render shading, no grain), so nine-slicing cannot distort them. Icons and crest are lit geometry."""
import math

import numpy as np

import rig

_cache = {}


def flat(hexcol):
    m = _cache.get(hexcol)
    try:
        if m is not None and m.name:
            return m
    except ReferenceError:
        pass
    _cache[hexcol] = rig.emit("f" + hexcol, hexcol)
    return _cache[hexcol]


def box(x0, y0, x1, y1, c):
    """Chamfered rectangle, counter-clockwise. c is clamped so that the outline cannot cross itself."""
    c = min(c, (x1 - x0) / 2 - 0.5, (y1 - y0) / 2 - 0.5)
    return [(x1, y1 - c), (x1 - c, y1), (x0 + c, y1), (x0, y1 - c),
            (x0, y0 + c), (x0 + c, y0), (x1 - c, y0), (x1, y0 + c)]


def inset(w, h, c, d, pad=0):
    return box(pad + d, pad + d, w - pad - d, h - pad - d, max(0.5, c - d * 0.59))


def face(pts, z, col):
    rig.obj("f", [(x, y, z) for x, y in pts], [tuple(range(len(pts)))], flat(col))


def band(a, b, z, cols):
    """Band between two outlines; each segment takes the colour of the side it faces."""
    if isinstance(cols, str):
        cols = (cols,) * 3
    n = len(a)
    for i in range(n):
        j = (i + 1) % n
        dx, dy = a[j][0] - a[i][0], a[j][1] - a[i][1]
        ny = -dx / math.hypot(dx, dy)
        col = cols[0] if ny > 0.3 else cols[2] if ny < -0.3 else cols[1]
        face([a[i], a[j], b[j], b[i]], z, col)


def gradient(pts, z, top, bottom, h):
    """Vertical two-colour fill in thin horizontal strips."""
    ys = [p[1] for p in pts]
    lo, hi = min(ys), max(ys)
    face(pts, z, bottom)
    a, b = (np.array([int(c[i:i + 2], 16) for i in (1, 3, 5)]) for c in (bottom, top))
    xs = [p[0] for p in pts]
    cut = pts[0][1]
    cut = hi - cut  # chamfer height
    steps = 24
    for s in range(steps):
        y0, y1 = lo + (hi - lo) * s / steps, lo + (hi - lo) * (s + 1) / steps
        col = "#%02x%02x%02x" % tuple(int(v) for v in a + (b - a) * (s + 0.5) / steps)

        def edge(y):
            return max(0, cut - min(y - lo, hi - y))

        face([(min(xs) + edge(y0), y0), (max(xs) - edge(y0), y0), (max(xs) - edge(y1), y1),
              (min(xs) + edge(y1), y1)], z + 0.1, col)


def plate(w, h, c, rim, width, fill, ui, pad=0, inner=None):
    """Dark outline, bevelled rim, dark groove, flat or gradient fill."""
    o = ui["outline"]
    a, b, d, e = (inset(w, h, c, v, pad) for v in (0, 3, 3 + width, 3 + width + 3))
    band(a, b, 1, o)
    mid = inset(w, h, c, 3 + width * 0.55, pad)
    cols = ui[rim]
    band(b, mid, 2, cols)
    band(mid, d, 2, (cols[1], cols[1], cols[0]))
    band(d, e, 3, inner or o)
    if isinstance(fill, tuple):
        gradient(e, 0, fill[0], fill[1], h)
    else:
        face(e, 0, fill)


def corner(x, y, sx, sy, s, ui, z=5):
    """Gold corner bracket with its elbow at (x, y), arms pointing in direction sx, sy."""
    def p(pts):
        return [(x + sx * u * s, y + sy * v * s) for u, v in pts]

    def poly(pts, zz, col):
        q = p(pts)
        face(q if sx * sy > 0 else q[::-1], zz, col)

    poly([(0, 0.35), (0.35, 0), (1, 0), (0.86, 0.22), (0.45, 0.22), (0.22, 0.45), (0.22, 0.86), (0, 1)], z,
         ui["gold"][1])
    poly([(0.06, 0.37), (0.37, 0.06), (0.88, 0.06), (0.82, 0.12), (0.4, 0.12), (0.12, 0.4), (0.12, 0.82),
          (0.06, 0.88)], z + 0.5, ui["gold"][0])


# ---------------------------------------------------------------- frames

def window(t, w, h):
    u = t["ui"]
    plate(w, h, 22, "bronze", 9, u["window"], u)
    for x, sx in ((6, 1), (w - 6, -1)):
        for y, sy in ((6, 1), (h - 6, -1)):
            corner(x, y, sx, sy, 42, u)


def simple(c, rim, width, fill):
    def build(t, w, h):
        u = t["ui"]
        plate(w, h, c, rim, width, u[fill], u)
    return build


def header(t, w, h):
    u = t["ui"]
    plate(w, h, 30, "gold", 10, u["active"], u)


def card(active):
    def build(t, w, h):
        u = t["ui"]
        if active:
            plate(w, h, 18, "gold", 7, u["highlight"][1], u)
        else:
            plate(w, h, 18, "steel", 5, u["panel"], u)
        face(box(w - 200, 12, w - 12, h - 12, 8), 4, "#33405e" if active else "#272e47")
        face(box(20, 26, 30, h - 26, 3), 5, u["gold"][0] if active else u["steel"][0])
    return build


def slot(t, w, h):
    u = t["ui"]
    plate(w, h, 16, "steel", 6, u["slot"], u)


def selected(t, w, h):
    u = t["ui"]
    plate(w, h, 18, "gold", 10, "#4a3b2a", u, pad=10)


def focus(t, w, h):
    """Gamepad focus: a bright double frame, transparent centre."""
    a, b, c, d = (inset(w, h, 22, v) for v in (0, 3, 11, 14))
    band(a, b, 1, t["ui"]["outline"])
    band(b, c, 1, "#fff2c4")
    band(c, d, 1, t["ui"]["outline"])


def divider(t, w, h):
    gold = t["ui"]["bronze"]
    face([(4, h / 2), (16, h / 2 - 2.5), (w - 16, h / 2 - 2.5), (w - 4, h / 2), (w - 16, h / 2 + 2.5),
          (16, h / 2 + 2.5)], 0, gold[1])


def bracket(t, w, h):
    corner(2, h - 2, 1, -1, w - 4, t["ui"])


def close(t, w, h):
    u = t["ui"]
    plate(w, h, 34, "bronze", 10, u["tab"], u)
    for s in (-1, 1):
        ca, sa = math.cos(math.pi / 4), s * math.sin(math.pi / 4)
        pts = [(w / 2 + x * ca - y * sa, h / 2 + x * sa + y * ca) for x, y in box(-32, -8, 32, 8, 3)]
        face(pts, 6 + s * 0.1, "#fbefd2")


def ring(rgb, pips):
    """Rarity ring: chamfered band in the exact rarity colour; one corner wedge per pip."""
    col = "#%02x%02x%02x" % rgb
    dark = "#%02x%02x%02x" % tuple(int(v * 0.62) for v in rgb)

    def build(t, w, h):
        a, b, c, d = (inset(w, h, 16, v) for v in (1, 4, 10, 12))
        band(a, b, 1, t["ui"]["outline"])
        band(b, c, 1, (col, col, dark))
        band(c, d, 1, t["ui"]["outline"])
        spots = [(w - 8, h - 8, -1, -1), (8, h - 8, 1, -1), (w - 8, 8, -1, 1), (8, 8, 1, 1)]
        for x, y, sx, sy in spots[:pips]:
            pts = [(x, y), (x + sx * 24, y), (x, y + sy * 24)]
            face(pts if sx * sy > 0 else pts[::-1], 2, col)
    return build


# ---------------------------------------------------------------- crest, icons, figure (lit)

def toy(t, key, metal=0.0, rough=0.3):
    return rig.mat(key, (t["toy"][key],) * 3, rough=rough, metal=metal, bump=0.0, coat=0.4, emission=0.18)


def pennant(t, w, h):
    u = t["ui"]

    def shape(d):
        return [(d, h - d), (d, 44 + d * 0.5), (w / 2, d * 1.5), (w - d, 44 + d * 0.5), (w - d, h - d)]

    a, b, c = shape(0), shape(4), shape(13)
    face(a, 0, u["outline"])
    face(b, 1, u["gold"][1])
    face(c, 2, u["cloth"])
    rig.lion(w / 2, h * 0.6, 4, w * 0.8, toy(t, "crest_gold", 0.25), toy(t, "crest_dark"))


def slab(x0, y0, x1, y1, c, z0, z1, m, bev=7):
    rig.poly(box(x0, y0, x1, y1, c), z0, z1, m, bev=bev)


def backpack(t, w, h):
    brown, dark, gold = toy(t, "leather"), toy(t, "leather_dark"), toy(t, "bright_gold", 0.4)
    rig.tube([(88, 196, 0), (92, 232, 10), (164, 232, 10), (168, 196, 0)], 13, dark)
    slab(38, 26, 218, 206, 52, 0, 40, brown, 18)
    slab(24, 44, 62, 132, 16, 10, 46, dark, 10)
    slab(194, 44, 232, 132, 16, 10, 46, dark, 10)
    slab(58, 128, 198, 204, 24, 30, 62, dark, 14)
    slab(68, 38, 188, 112, 20, 30, 62, brown, 14)
    slab(110, 112, 146, 166, 8, 62, 74, gold)
    slab(120, 126, 136, 152, 4, 70, 78, dark, 3)


def chest(t, w, h):
    wood, dark, gold = toy(t, "wood"), toy(t, "wood_dark"), toy(t, "bright_gold", 0.4)
    slab(28, 34, 228, 136, 14, 0, 46, wood, 12)
    slab(28, 138, 228, 216, 21, 0, 50, wood, 18)
    slab(24, 126, 232, 146, 4, 20, 62, gold)
    for x in (48, 188):
        slab(x, 34, x + 20, 214, 6, 30, 58, gold)
    slab(106, 104, 150, 160, 12, 40, 70, gold)
    slab(121, 116, 135, 142, 6, 70, 74, dark, 2)


def lock(t, w, h):
    gold, steel, dark = toy(t, "gold", 0.45), toy(t, "steel", 0.5), toy(t, "lock_dark")
    rig.tube([(80, 130, 20), (80, 178, 20), (96, 210, 20), (128, 222, 20), (160, 210, 20), (176, 178, 20),
              (176, 130, 20)], 17, steel)
    slab(48, 30, 208, 156, 28, 0, 54, gold, 18)
    rig.ball(128, 108, 56, 19, 19, 10, dark)
    slab(119, 56, 137, 104, 4, 40, 58, dark, 3)


def scroll(t, w, h):
    paper, edge, seal = toy(t, "paper", 0, 0.6), toy(t, "paper_edge", 0, 0.6), toy(t, "seal")
    slab(62, 54, 194, 204, 6, 0, 18, paper, 5)
    for y, m in ((206, paper), (52, paper)):
        rig.tube([(46, y, 24), (208, y, 24)], 25, m)
        for x in (46, 208):
            rig.ball(x, y, 24, 13, 25, 25, edge)
    rig.lion(128, 130, 20, 88, seal, toy(t, "seal_dark"))


def gear(t, w, h):
    gold = toy(t, "gold", 0.45)
    n = 8
    outer = []
    for i in range(n):
        for f, r in ((-0.32, 82), (-0.2, 108), (0.2, 108), (0.32, 82)):
            a = 2 * math.pi * (i + f) / n
            outer.append((128 + r * math.cos(a), 128 + r * math.sin(a)))
    top = [(128 + (x - 128) * 0.9, 128 + (y - 128) * 0.9) for x, y in outer]
    hole = [(128 + 38 * math.cos(math.atan2(y - 128, x - 128)), 128 + 38 * math.sin(math.atan2(y - 128, x - 128)))
            for x, y in outer]
    rig.sweep([(outer, 0), (outer, 32), (top, 46), (hole, 46), (hole, 0)], gold)


def play(t, w, h):
    rig.poly([(70, 36), (220, 128), (70, 220)], 0, 40, toy(t, "cream"), bev=14)


def figure(t, w, h):
    """Placeholder character for the mock-ups only (not exported)."""
    skin, hair, steel = toy(t, "skin"), toy(t, "hair"), toy(t, "armour", 0.5)
    gold, blue = toy(t, "gold", 0.4), toy(t, "tunic")
    boot, dark = toy(t, "boot"), toy(t, "figure_dark")
    for x in (100, 204):
        slab(x, 8, x + 96, 80, 18, 0, 70, boot, 14)
        slab(x + 8, 76, x + 88, 190, 8, 0, 50, steel, 10)
        slab(x + 8, 150, x + 88, 166, 3, 20, 56, gold, 3)
    slab(104, 184, 296, 370, 22, 0, 58, dark, 12)
    slab(148, 130, 252, 366, 10, 40, 72, blue, 6)
    slab(104, 196, 296, 224, 4, 50, 78, boot, 5)
    slab(182, 194, 218, 228, 4, 70, 84, gold, 4)
    rig.lion(200, 296, 76, 82, gold, dark)
    for x, sx in ((40, 1), (296, -1)):
        slab(x + 8, 188, x + 56, 340, 10, 0, 48, steel, 10)
        slab(x + 6, 170, x + 58, 218, 16, 10, 58, boot, 12)
        slab(x - 6, 318, x + 70, 382, 24, 20, 76, steel, 16)
        slab(x - 6, 318, x + 70, 332, 3, 60, 80, gold, 3)
    slab(130, 362, 270, 494, 34, 10, 80, skin, 20)
    slab(120, 458, 284, 524, 30, 0, 90, hair, 22)
    slab(120, 420, 144, 480, 8, 20, 86, hair, 9)
    for x in (170, 230):
        rig.ball(x, 428, 82, 8, 13, 6, dark)
        rig.tube([(x - 16, 450, 82), (x + 16, 450 + (6 if x > 200 else -6), 82)], 4, dark)
    rig.tube([(180, 396, 82), (200, 388, 82), (222, 398, 82)], 4, dark)


# name: (build, width, height, margins (l, t, r, b) or None, horizontalOnly, uniform y)
KIT = {
    "window": (window, 256, 256, (60, 60, 60, 60), False, True),
    "panel": (simple(18, "steel", 5, "panel"), 192, 192, (32, 32, 32, 32), False, True),
    "header": (header, 384, 112, (48, 40, 48, 40), False, True),
    "pennant": (pennant, 128, 192, None, False, False),
    "tab": (simple(26, "bronze", 10, "tab"), 320, 96, (40, 36, 40, 36), False, True),
    "tab-active": (lambda t, w, h: plate(w, h, 26, "gold", 14, t["ui"]["active"], t["ui"]),
                   320, 96, (40, 36, 40, 36), False, False),
    "button": (simple(30, "bronze", 9, "button"), 384, 128, (48, 44, 48, 44), False, True),
    "button-primary": (lambda t, w, h: plate(w, h, 30, "gold", 14, t["ui"]["primary"], t["ui"], inner="#ffc95a"),
                       384, 128, (48, 44, 48, 44), False, False),
    "button-menu-highlighted": (lambda t, w, h: plate(w, h, 30, "gold", 13, t["ui"]["highlight"], t["ui"]),
                                384, 128, (48, 44, 48, 44), False, False),
    "quest-card": (card(False), 512, 128, (40, 34, 208, 34), False, True),
    "quest-card-active": (card(True), 512, 128, (40, 34, 208, 34), False, True),
    "slot": (slot, 128, 128, (30, 30, 30, 30), False, True),
    "slot-selected": (selected, 148, 148, (40, 40, 40, 40), False, True),
    "focus": (focus, 128, 128, (34, 34, 34, 34), False, True),
    "close": (close, 128, 128, None, False, False),
    "divider": (divider, 256, 16, (24, 0, 24, 0), True, False),
    "bracket": (bracket, 64, 64, None, False, False),
}
RING_SLICE = (38, 38, 38, 38)
GLOW_PAD = 10

ICONS = {"backpack": backpack, "chest": chest, "lock": lock, "scroll": scroll, "gear": gear, "play": play}
