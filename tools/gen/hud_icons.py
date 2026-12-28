"""Original phone-HUD icons, button rings, atlas and preview (own work, Python standard library only).

Run:  py -I tools/gen/hud_icons.py [--out DIR]
Default DIR: ~/Documents/EldoriaUpload/ui-hud-icons-v1 (new folder; nothing existing is touched, nothing is uploaded).
Race sets: --race human (default, unchanged output) | elf | dwarf | orc; default DIR for a race other than human is
~/Documents/EldoriaUpload/ui-hud-icons-<race>-v1. An existing non-empty DIR is refused unless --force is given.
--compare FILE writes one comparison image (rows human, elf, dwarf, orc) and nothing else.
Race palettes (own choice, UiTheme.luau has no per-race values): elf forest green / silver / leaves,
dwarf stone grey / bronze-copper / angular runes, orc rusty iron / blood red / bone / spikes.
Writes icon-<name>.png and icon-<name>-dark.png (256 px, dark = navy glyph for the gold active button),
ring-normal / ring-active / ring-attack .png (256 px), atlas.png (960x960, 160 px tiles), atlas.json, preview.png.
Vector shapes in a 0..100 unit box are scan-converted at 3x supersampling and box-filtered; fully deterministic.
Palette follows src/shared/Eldoria/UiTheme.luau kitPalette (navy 38,46,84 / gold 240,200,110 / text 251,240,212).
"""
import argparse, json, math, os, struct, zlib

SS = 3
OUT_DARK = (14, 18, 36)
CREAM = ((255, 250, 232), (251, 240, 212), (226, 196, 128))
GOLD = ((255, 226, 140), (240, 200, 110), (186, 134, 52))
NAVY = ((70, 84, 140), (46, 56, 100), (26, 32, 62))
STEEL = ((255, 255, 255), (232, 238, 246), (170, 182, 204))
WOOD = ((214, 160, 96), (170, 112, 58), (110, 68, 34))
RED = ((255, 120, 110), (222, 52, 56), (150, 18, 40))
YEL = ((255, 250, 170), (255, 220, 70), (232, 150, 20))
DARKG = ((70, 54, 40), (44, 34, 30), (24, 20, 28))


RACE = "human"
TH = dict(
    out=(14, 18, 36), cream=CREAM, gold=GOLD, navy=NAVY, steel=STEEL, wood=WOOD,
    fuller=((190, 204, 226), (160, 176, 204)), wood2=((226, 190, 130), (180, 130, 70), (120, 80, 40)),
    face2=((50, 62, 110), (30, 38, 74)),
    dglyph=((52, 60, 100), (28, 34, 64), (14, 18, 38)), dacc=((90, 72, 30), (60, 46, 20)), dfuller=((90, 100, 140),),
    dface=((150, 130, 70), (110, 90, 40)), dface2=((120, 100, 50), (90, 70, 30)),
    band=((255, 226, 140), (240, 200, 110), (170, 116, 44)),
    act=(((255, 232, 150), (240, 196, 98), (176, 118, 40)), ((176, 118, 40), (255, 226, 140)),
         ((255, 232, 150), (244, 200, 100), (196, 140, 54))),
    nface=((60, 72, 122), (36, 44, 84), (20, 25, 50)), aface=((78, 70, 76), (44, 36, 40), (24, 20, 26)),
    glow=(255, 170, 50), panel=((46, 56, 100), (22, 28, 58)), pborder=((255, 226, 140), (150, 104, 40)),
    text=(251, 240, 212), textdim=(192, 190, 204),
)
HUMAN_TH = dict(TH)
RACE_THEMES = {
    "elf": dict(
        out=(6, 24, 16), cream=((246, 252, 244), (222, 238, 228), (156, 184, 172)),
        gold=((244, 250, 240), (196, 216, 204), (104, 140, 120)),
        navy=((52, 112, 76), (30, 78, 52), (14, 44, 30)), steel=((255, 255, 250), (226, 240, 232), (160, 190, 178)),
        wood=((222, 192, 134), (176, 140, 84), (116, 84, 46)), fuller=((176, 214, 196), (140, 188, 168)),
        wood2=((232, 208, 154), (186, 152, 96), (124, 92, 52)), face2=((40, 94, 62), (22, 62, 42)),
        dglyph=((40, 90, 62), (20, 58, 40), (8, 30, 20)), dacc=((74, 124, 84), (46, 92, 58)), dfuller=((70, 120, 90),),
        dface=((196, 224, 204), (150, 190, 164)), dface2=((170, 206, 184), (124, 168, 142)),
        band=((246, 252, 244), (200, 220, 208), (96, 134, 112)),
        act=(((250, 255, 248), (214, 232, 220), (118, 156, 134)), ((118, 156, 134), (246, 252, 244)),
             ((250, 255, 248), (208, 228, 214), (132, 170, 148))),
        nface=((48, 100, 70), (26, 66, 46), (12, 36, 26)), aface=((40, 78, 56), (22, 50, 36), (10, 28, 20)),
        glow=(150, 255, 175), panel=((34, 76, 54), (14, 40, 28)), pborder=((246, 252, 244), (110, 148, 126)),
        text=(240, 250, 240), textdim=(176, 204, 190)),
    "dwarf": dict(
        out=(20, 16, 14), cream=((250, 242, 226), (236, 224, 202), (176, 160, 136)),
        gold=((248, 190, 128), (206, 128, 70), (122, 70, 34)),
        navy=((100, 104, 112), (66, 70, 78), (38, 40, 48)), steel=((236, 238, 240), (190, 196, 202), (128, 134, 144)),
        wood=((196, 140, 84), (146, 94, 52), (92, 56, 30)), fuller=((150, 156, 166), (118, 124, 134)),
        wood2=((210, 158, 100), (160, 108, 62), (104, 66, 36)), face2=((78, 82, 90), (50, 52, 60)),
        dglyph=((70, 52, 40), (44, 32, 26), (22, 16, 14)), dacc=((120, 62, 28), (88, 42, 18)), dfuller=((110, 90, 76),),
        dface=((232, 170, 108), (188, 120, 64)), dface2=((206, 140, 82), (160, 98, 50)),
        band=((250, 196, 134), (210, 134, 76), (118, 66, 30)),
        act=(((252, 206, 148), (226, 150, 88), (136, 76, 34)), ((136, 76, 34), (250, 196, 134)),
             ((252, 206, 148), (220, 146, 84), (150, 88, 40))),
        nface=((92, 96, 104), (60, 64, 72), (34, 36, 44)), aface=((84, 76, 70), (52, 46, 44), (30, 26, 28)),
        glow=(255, 150, 60), panel=((64, 68, 76), (32, 34, 42)), pborder=((250, 196, 134), (130, 76, 36)),
        text=(250, 240, 222), textdim=(196, 190, 178)),
    "orc": dict(
        out=(18, 8, 8), cream=((250, 242, 214), (230, 214, 178), (164, 142, 104)),
        gold=((214, 140, 92), (160, 88, 50), (88, 40, 26)),
        navy=((156, 46, 42), (108, 28, 28), (62, 14, 18)), steel=((206, 196, 188), (150, 142, 140), (96, 88, 90)),
        wood=((168, 120, 84), (118, 78, 50), (72, 44, 28)), fuller=((120, 112, 112), (92, 86, 88)),
        wood2=((176, 128, 90), (126, 86, 56), (80, 50, 32)), face2=((124, 34, 34), (82, 20, 22)),
        dglyph=((74, 22, 22), (44, 12, 14), (22, 6, 8)), dacc=((150, 40, 34), (112, 26, 24)), dfuller=((100, 70, 60),),
        dface=((240, 224, 188), (200, 180, 140)), dface2=((214, 194, 156), (170, 148, 110)),
        band=((206, 134, 90), (156, 86, 48), (84, 38, 24)),
        act=(((246, 232, 198), (224, 204, 164), (150, 124, 90)), ((150, 124, 90), (246, 232, 198)),
             ((248, 236, 204), (228, 208, 168), (160, 134, 96))),
        nface=((104, 28, 30), (66, 16, 20), (36, 8, 12)), aface=((92, 22, 22), (58, 12, 14), (30, 6, 8)),
        glow=(255, 70, 40), panel=((54, 40, 42), (26, 18, 20)), pborder=((206, 134, 90), (96, 48, 28)),
        text=(250, 240, 214), textdim=(204, 190, 170)),
}


def apply_race(name):
    global RACE, OUT_DARK, CREAM, GOLD, NAVY, STEEL, WOOD
    RACE = name
    TH.clear()
    TH.update(HUMAN_TH)
    if name != "human":
        TH.update(RACE_THEMES[name])
    OUT_DARK, CREAM, GOLD, NAVY, STEEL, WOOD = TH["out"], TH["cream"], TH["gold"], TH["navy"], TH["steel"], TH["wood"]


def png(path, w, h, rows):
    def ch(k, d):
        b = k + d
        return struct.pack(">I", len(d)) + b + struct.pack(">I", zlib.crc32(b) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                + ch(b"IDAT", zlib.compress(raw, 9)) + ch(b"IEND", b""))


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def ramp(stops, t):
    t = min(1.0, max(0.0, t))
    if len(stops) == 1:
        return stops[0]
    x = t * (len(stops) - 1)
    i = min(int(x), len(stops) - 2)
    return lerp(stops[i], stops[i + 1], x - i)


class Canvas:
    def __init__(self, size, ss=SS):
        self.size, self.ss = size, ss
        self.W = size * ss
        self.rows = [bytearray(self.W * 4) for _ in range(self.W)]
        self.g0, self.g1 = 0.0, float(self.W)
        self.k = self.W * 0.88 / 100.0
        self.m = self.W * 0.06

    def P(self, x, y):
        return (self.m + x * self.k, self.m + y * self.k)

    def grad(self, y0, y1):  # unit coords
        self.g0, self.g1 = self.P(0, y0)[1], self.P(0, y1)[1]

    def fill(self, contours, col, alpha=255, unit=True):
        edges = []
        for c in contours:
            pts = [self.P(*p) for p in c] if unit else c
            n = len(pts)
            for i in range(n):
                x0, y0 = pts[i]
                x1, y1 = pts[(i + 1) % n]
                if y0 != y1:
                    edges.append((min(y0, y1), max(y0, y1), x0, y0, x1, y1))
        if not edges:
            return
        ya = max(0, int(min(e[0] for e in edges)))
        yb = min(self.W - 1, int(max(e[1] for e in edges)) + 1)
        stops = col if isinstance(col[0], tuple) else (col,)
        for y in range(ya, yb + 1):
            yc = y + 0.5
            xs = sorted(e[2] + (yc - e[3]) * (e[4] - e[2]) / (e[5] - e[3]) for e in edges if e[0] <= yc < e[1])
            if not xs:
                continue
            rgb = tuple(int(v + 0.5) for v in ramp(stops, (yc - self.g0) / (self.g1 - self.g0)))
            row = self.rows[y]
            for i in range(0, len(xs) - 1, 2):
                a = max(0, math.ceil(xs[i] - 0.5))
                b = min(self.W, math.ceil(xs[i + 1] - 0.5))
                if b <= a:
                    continue
                if alpha == 255:
                    row[a * 4:b * 4] = bytes(rgb + (255,)) * (b - a)
                else:
                    fa = alpha / 255.0
                    for x in range(a, b):
                        o = x * 4
                        da = row[o + 3] / 255.0
                        oa = fa + da * (1 - fa)
                        for j in range(3):
                            row[o + j] = int((rgb[j] * fa + row[o + j] * da * (1 - fa)) / oa + 0.5)
                        row[o + 3] = int(oa * 255 + 0.5)

    def outline(self, contours, w, col):
        for c in contours:
            n = len(c)
            for i in range(n):
                self.capsule(c[i], c[(i + 1) % n], w, col)

    def capsule(self, p, q, w, col):
        p, q = self.P(*p), self.P(*q)
        dx, dy = q[0] - p[0], q[1] - p[1]
        L = math.hypot(dx, dy) or 1e-9
        nx, ny = -dy / L * w / 2, dx / L * w / 2
        polys = [[(p[0] + nx, p[1] + ny), (q[0] + nx, q[1] + ny), (q[0] - nx, q[1] - ny), (p[0] - nx, p[1] - ny)]]
        polys += [circle(p[0], p[1], w / 2, 10), circle(q[0], q[1], w / 2, 10)]
        for pl in polys:
            self.fill([pl], col, unit=False)

    def image(self):
        s, out = self.ss, []
        for oy in range(self.size):
            acc = [[0] * self.size for _ in range(4)]
            for dy in range(s):
                row = self.rows[oy * s + dy]
                a = row[3::4]
                for j in range(3):
                    ch = row[j::4]
                    for dx in range(s):
                        cc, aa = ch[dx::s], a[dx::s]
                        acc[j] = [u + c * al for u, c, al in zip(acc[j], cc, aa)]
                for dx in range(s):
                    acc[3] = [u + al for u, al in zip(acc[3], a[dx::s])]
            r = bytearray()
            for i in range(self.size):
                A = acc[3][i]
                if A == 0:
                    r += b"\0\0\0\0"
                else:
                    r += bytes((int(acc[0][i] / A + .5), int(acc[1][i] / A + .5), int(acc[2][i] / A + .5), int(A / (s * s) + .5)))
            out.append(r)
        return Img(self.size, self.size, out)


class Img:
    def __init__(self, w, h, rows=None):
        self.w, self.h = w, h
        self.rows = rows or [bytearray(w * 4) for _ in range(h)]

    def over(self, src, x0, y0, tint=None):
        for sy in range(src.h):
            y = y0 + sy
            if not 0 <= y < self.h:
                continue
            d, s = self.rows[y], src.rows[sy]
            for sx in range(src.w):
                x = x0 + sx
                if not 0 <= x < self.w:
                    continue
                a = s[sx * 4 + 3]
                if a == 0:
                    continue
                fa = a / 255.0
                o = x * 4
                da = d[o + 3] / 255.0
                oa = fa + da * (1 - fa)
                for j in range(3):
                    d[o + j] = int((s[sx * 4 + j] * fa + d[o + j] * da * (1 - fa)) / oa + .5)
                d[o + 3] = int(oa * 255 + .5)

    def save(self, path):
        png(path, self.w, self.h, self.rows)


def circle(cx, cy, r, n=48):
    return [(cx + r * math.cos(2 * math.pi * i / n), cy + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def rot(pts, deg, cx=50, cy=50):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    return [(cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c) for x, y in pts]


def rrect(x0, y0, x1, y1, r, n=6):
    pts = []
    for cx, cy, a0 in ((x1 - r, y0 + r, -90), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180)):
        for i in range(n + 1):
            a = math.radians(a0 + 90 * i / n)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def arc_strip(cx, cy, r, w, a0, a1, n=40):
    o, i = [], []
    for k in range(n + 1):
        a = math.radians(a0 + (a1 - a0) * k / n)
        o.append((cx + (r + w / 2) * math.cos(a), cy + (r + w / 2) * math.sin(a)))
        i.append((cx + (r - w / 2) * math.cos(a), cy + (r - w / 2) * math.sin(a)))
    return o + i[::-1]


def arrowhead(cx, cy, r, a, size):  # head at angle a, moving in increasing angle
    ar = math.radians(a)
    px, py = cx + r * math.cos(ar), cy + r * math.sin(ar)
    tx, ty = -math.sin(ar), math.cos(ar)
    nx, ny = math.cos(ar), math.sin(ar)
    return [(px + tx * size, py + ty * size), (px + nx * size * .85, py + ny * size * .85), (px - nx * size * .85, py - ny * size * .85)]


def star4(cx, cy, r, k=.22):
    pts = []
    for i in range(8):
        a = math.radians(-90 + 45 * i)
        rr = r if i % 2 == 0 else r * k
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    return pts


def sh(c, contours, pal, ow=2.4, hi=None):
    c.outline(contours, ow * c.k * 2, OUT_DARK + ())
    c.fill(contours, pal)


def limb(c, a, b, w, pal, ow=2.2):
    c.capsule(a, b, (w + ow * 2) * c.k, OUT_DARK)


def limbs(c, segs, w, pal, ow=2.0):
    for a, b in segs:
        c.capsule(a, b, (w + ow * 2) * c.k, OUT_DARK)
    for a, b in segs:
        c.capsule(a, b, w * c.k, pal)


def gradcap(c, a, b, w, pal):
    pass


# ---------------------------------------------------------------- icons
def blade_up(c, P, G, W):
    sh(c, [[(50, 2), (59, 16), (59, 60), (41, 60), (41, 16)]], P)
    c.fill([[(50, 8), (54, 18), (54, 58), (50, 58)]], ((200, 212, 232), (170, 184, 210)))  # fuller shade
    sh(c, [rrect(26, 60, 74, 68, 3)], G)
    sh(c, [rrect(45, 68, 55, 86, 3)], W)
    sh(c, [circle(50, 91, 6)], G)


def i_attack(c, p):
    c.grad(6, 94)
    blade_up(c, p["metal"], p["gold"], p["wood"]) if False else None
    pts = lambda l: [rot(q, 45) for q in l]
    sh(c, pts([[(50, 0), (60, 15), (60, 60), (40, 60), (40, 15)]]), p["metal"])
    c.fill(pts([[(50, 8), (55, 18), (55, 58), (50, 58)]]), p["fuller"])
    sh(c, pts([rrect(24, 60, 76, 69, 3.5)]), p["gold"])
    sh(c, pts([rrect(45, 69, 55, 87, 3)]), p["wood"])
    sh(c, pts([circle(50, 92, 6.5)]), p["gold"])


def shield_pts(s, dy=0):
    def Q(p0, p1, p2, n=10):
        return [((1 - t) ** 2 * p0[0] + 2 * t * (1 - t) * p1[0] + t * t * p2[0], (1 - t) ** 2 * p0[1] + 2 * t * (1 - t) * p1[1] + t * t * p2[1]) for t in [k / n for k in range(1, n + 1)]]
    pts = [(14, 16)] + Q((14, 16), (32, 16), (50, 6)) + Q((50, 6), (68, 16), (86, 16))
    pts += [(86, 50)] + Q((86, 50), (84, 78), (50, 95), 14)[:-1] + [(50, 95)]
    left = Q((50, 95), (16, 78), (14, 50), 14)
    pts += left + [(14, 50)]
    return [(50 + (x - 50) * s, 50 + (y - 50) * s + dy) for x, y in pts]


def i_block(c, p):
    c.grad(6, 94)
    sh(c, [shield_pts(1.0)], p["gold"], ow=2.6)
    inner = shield_pts(0.78, 1)
    sh(c, [inner], p["face"], ow=1.4)
    half = [(x, y) for x, y in inner if x >= 50]
    c.fill([[(50, 12)] + half + [(50, 91)]], p["face2"])
    c.fill([[(47, 26), (47, 44), (31, 44), (31, 50), (47, 50), (47, 72), (53, 72), (53, 50), (69, 50), (69, 44), (53, 44), (53, 26)]], p["gold"])


def i_sprint(c, p):
    c.grad(6, 94)
    pal = p["glyph"]
    segs = [((52, 33), (44, 57)), ((52, 36), (68, 44)), ((68, 44), (79, 36)), ((52, 36), (38, 44)), ((38, 44), (30, 56)),
            ((44, 57), (62, 66)), ((62, 66), (58, 87)), ((44, 57), (30, 72)), ((30, 72), (14, 76))]
    limbs(c, segs, 9, pal)
    sh(c, [circle(61, 18, 9)], pal)
    for (a, b) in (((8, 30), (24, 30)), ((2, 46), (18, 46)), ((10, 62), (24, 62))):
        c.capsule(a, b, 4 * c.k, pal if False else p["accent"])


def i_dodge(c, p):
    c.grad(6, 94)
    sh(c, [arc_strip(48, 50, 29, 10, 130, 390, 50)], p["glyph"], ow=2.2)
    sh(c, [arrowhead(48, 50, 29, 392, 21)], p["glyph"], ow=2.2)
    c.fill([arc_strip(48, 50, 29, 10, 130, 380, 50)], p["glyph"])


def i_jump(c, p):
    c.grad(6, 94)
    sh(c, [[(50, 4), (90, 46), (64, 46), (64, 92), (36, 92), (36, 46), (10, 46)]], p["glyph"], ow=2.6)
    c.fill([[(50, 14), (50, 46), (36, 46)]] if False else [[(50, 12), (80, 42), (64, 42), (50, 42)]], p["accent"])


def i_sneak(c, p):
    c.grad(6, 94)
    pal = p["glyph"]
    segs = [((58, 40), (42, 60)), ((58, 42), (70, 56)), ((70, 56), (84, 52)), ((58, 42), (48, 54)),
            ((42, 60), (60, 70)), ((60, 70), (54, 88)), ((42, 60), (28, 76)), ((28, 76), (30, 90))]
    limbs(c, segs, 9, pal)
    sh(c, [circle(66, 26, 9)], pal)
    c.fill([[(x, y) for x, y in rot(circle(50, 94, 1), 0)]] if False else [[(20, 94), (92, 94), (92, 97), (20, 97)]], p["accent"])


def i_heal(c, p):
    c.grad(6, 94)
    cx, cy, r, hw = 50, 64, 29, 9
    y0 = cy - math.sqrt(r * r - hw * hw)
    a0 = math.degrees(math.atan2(y0 - cy, hw))
    glass = [(50 - hw, 16), (50 + hw, 16), (50 + hw, y0)]
    for k in range(0, 61):
        a = a0 + (360 - 2 * (-a0 - 90) * 0 - (2 * (a0 + 90)) * 0) * 0
    sweep = 360 - 2 * (90 + a0) - 0
    sweep = (180 - 2 * (-a0)) if False else 360 - 2 * (90 - (-a0))
    a_start = math.radians(a0)
    span = 2 * math.pi - 2 * (math.atan2(hw, -(y0 - cy)))
    glass = [(50 - hw, 16), (50 + hw, 16), (50 + hw, y0)]
    for k in range(1, 61):
        a = a_start + span * k / 60
        glass.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    glass.append((50 - hw, y0))
    sh(c, [glass], p["glass"], ow=2.6)
    sh(c, [rrect(38, 7, 62, 20, 3)], p["wood"], ow=2.0)
    liq = []
    rr = r - 5
    for k in range(0, 61):
        a = math.radians(200 + 140 * k / 60 - 0)
        liq.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    liq = [(cx + rr * math.cos(math.radians(a)), cy + rr * math.sin(math.radians(a))) for a in [x * 360 / 80 for x in range(80)]]
    liq = [(x, max(y, 56)) for x, y in liq]
    c.grad(52, 92)
    c.fill([liq], p["liquid"])
    c.grad(6, 94)
    c.fill([[(46, 62), (54, 62), (54, 70), (62, 70), (62, 78), (54, 78), (54, 86), (46, 86), (46, 78), (38, 78), (38, 70), (46, 70)]], (255, 245, 240))
    c.fill([rot(circle(36, 62, 1), 0)] if False else [[(35, 52), (39, 50), (38, 60), (34, 64)]], (255, 255, 255), 170, True)


def i_cast(c, p):
    c.grad(6, 94)
    sh(c, [star4(48, 52, 44, .24)], p["glyph"], ow=2.6)
    c.fill([star4(48, 52, 18, .3)], p["accent"])
    sh(c, [star4(82, 20, 16, .28)], p["glyph"], ow=1.8)
    sh(c, [star4(18, 82, 11, .3)], p["glyph"], ow=1.6)
    sh(c, [circle(84, 76, 4.5)], p["glyph"], ow=1.4)


def i_next(c, p):
    c.grad(6, 94)
    for a0, a1 in ((200, 310), (20, 130)):
        sh(c, [arc_strip(50, 50, 31, 10, a0, a1)], p["glyph"], ow=2.0)
        sh(c, [arrowhead(50, 50, 31, a1 + 2, 17)], p["glyph"], ow=2.0)
        c.fill([arc_strip(50, 50, 31, 10, a0, a1 - 4)], p["glyph"])
    sh(c, [star4(50, 50, 13, .3)], p["accent"], ow=1.4)


def i_throw(c, p):
    c.grad(6, 94)
    R = lambda l: [rot(q, 45) for q in l]
    sh(c, R([rrect(46.5, 24, 53.5, 98, 3)]), p["wood"])
    sh(c, R([[(50, 0), (62, 22), (50, 32), (38, 22)]]), p["metal"])
    c.fill(R([[(50, 6), (55, 22), (50, 28)]]), p["fuller"])
    sh(c, R([rrect(43, 32, 57, 38, 2)]), p["gold"], ow=1.6)
    for a, b in (((6, 40), (22, 40)), ((2, 54), (16, 54)), ((10, 68), (22, 68))):
        c.capsule(a, b, 3.6 * c.k, p["accent"])


def i_draw(c, p):
    c.grad(6, 94)
    n = 40
    o, i = [], []
    for k in range(n + 1):
        t = k / n
        a = math.radians(180 - 42 + 84 * t)
        w = 2.0 + 4.2 * math.sin(math.pi * t) ** 0.7
        o.append((92 + (62 + w) * math.cos(a) - 0, 50 + (62 + w) * math.sin(a)))
        i.append((92 + (62 - w) * math.cos(a), 50 + (62 - w) * math.sin(a)))
    bow = o + i[::-1]
    p0, p1 = o[0], o[-1]
    e0 = ((o[0][0] + i[0][0]) / 2, (o[0][1] + i[0][1]) / 2)
    e1 = ((o[-1][0] + i[-1][0]) / 2, (o[-1][1] + i[-1][1]) / 2)
    c.capsule(e0, (58, 50), 2.6 * c.k + 2.6 * c.k * 0 + 2 * c.k, OUT_DARK)
    c.capsule(e1, (58, 50), 2.6 * c.k + 2 * c.k, OUT_DARK)
    sh(c, [bow], p["wood"], ow=2.2)
    c.capsule(e0, (58, 50), 1.6 * c.k, p["glyph"][1] if False else CREAM[1])
    c.capsule(e1, (58, 50), 1.6 * c.k, CREAM[1])
    sh(c, [rrect(58, 47.5, 90, 52.5, 2)], p["wood2"], ow=1.6)
    sh(c, [[(98, 50), (86, 42), (86, 58)]], p["metal"], ow=1.8)
    sh(c, [[(58, 47), (64, 47), (58, 41)], [(58, 53), (64, 53), (58, 59)]], p["gold"], ow=1.2)


def i_shoot(c, p):
    c.grad(6, 94)
    R = lambda l: [rot(q, 45) for q in l]
    sh(c, R([rrect(47, 20, 53, 82, 2.5)]), p["wood2"])
    sh(c, R([[(50, -2), (61, 24), (50, 19), (39, 24)]]), p["metal"])
    sh(c, R([[(50, 64), (62, 74), (62, 98), (50, 90)], [(50, 64), (38, 74), (38, 98), (50, 90)]]), p["gold"], ow=1.8)
    for a, b in (((6, 40), (20, 40)), ((2, 54), (14, 54))):
        c.capsule(a, b, 3.4 * c.k, p["accent"])


def i_menu(c, p):
    c.grad(6, 94)
    for y in (24, 44, 64):
        sh(c, [rrect(14, y, 86, y + 13, 6.5)], p["glyph"], ow=2.0)


def i_heart(c, p):
    c.grad(6, 94)
    pts = []
    for k in range(72):
        t = 2 * math.pi * k / 72
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((50 + x * 2.65, 46 - y * 2.65))
    sh(c, [pts], RED, ow=2.8)
    c.fill([[(24, 30), (32, 22), (42, 24), (36, 30), (30, 38), (26, 42)]], (255, 200, 190), 190)


def i_stamina(c, p):
    c.grad(6, 94)
    sh(c, [[(64, 2), (22, 56), (46, 56), (34, 98), (80, 40), (55, 40), (74, 2)]], YEL, ow=2.8)
    c.fill([[(62, 10), (34, 48), (50, 48), (56, 30)]] if False else [[(64, 8), (38, 44), (48, 44), (60, 24)]], (255, 255, 235), 150)


def i_quest(c, p):
    c.grad(6, 94)
    sh(c, [[(50, 2), (98, 50), (50, 98), (2, 50)]], GOLD, ow=2.8)
    c.fill([[(50, 18), (82, 50), (50, 82), (18, 50)]], NAVY)
    sh(c, [[(50, 30), (70, 50), (50, 70), (30, 50)]], GOLD, ow=1.6)


def pal_light():
    return dict(glyph=CREAM, accent=GOLD, gold=GOLD, metal=STEEL, fuller=TH["fuller"], wood=WOOD,
                wood2=TH["wood2"], face=NAVY, face2=TH["face2"],
                glass=((246, 252, 255), (210, 226, 240), (160, 186, 214)), liquid=RED)


def pal_dark():
    d = pal_light()
    D = TH["dglyph"]
    d.update(glyph=D, accent=TH["dacc"], gold=D, metal=D, fuller=TH["dfuller"], wood=D, wood2=D,
             face=TH["dface"], face2=TH["dface2"], glass=D, liquid=((200, 60, 60), (130, 20, 40)))
    return d


ICONS = [("attack", i_attack), ("block", i_block), ("sprint", i_sprint), ("dodge", i_dodge), ("jump", i_jump),
         ("sneak", i_sneak), ("heal", i_heal), ("cast", i_cast), ("next-spell", i_next), ("throw", i_throw),
         ("draw", i_draw), ("shoot", i_shoot), ("menu", i_menu), ("heart", i_heart), ("stamina", i_stamina), ("quest", i_quest)]
FIXED_COLOUR = ("heart", "stamina", "quest", "heal")


# ---------------------------------------------------------------- race shapes (elf, dwarf, orc)
def tf(pts, deg=0, s=1.0, dx=0.0, dy=0.0):
    q = rot(pts, deg) if deg else list(pts)
    return [(50 + (x - 50) * s + dx, 50 + (y - 50) * s + dy) for x, y in q]


def leaf_poly(cx, y0, y1, hw, p=0.8, n=18, base=0.0):
    """Leaf along y from y0 (sharp tip) to y1, half width hw; base = extra half width at the stalk end."""
    L, R = [], []
    for k in range(n + 1):
        t = k / n
        w = hw * math.sin(math.pi * t ** p) + base * t
        y = y0 + (y1 - y0) * t
        L.append((cx - w, y))
        R.append((cx + w, y))
    return L + R[::-1][1:]


def blade_poly(cx, y0, y1, hw, peak=0.58, n=24, base=3.0):
    """Leaf blade: straight-ish edges to a sharp tip at y0, belly at `peak`, narrowing to the guard at y1."""
    L, R = [], []
    for k in range(n + 1):
        t = k / n
        if t <= peak:
            w = hw * math.sin(0.5 * math.pi * (t / peak)) ** 1.15
        else:
            w = base + (hw - base) * math.cos(0.5 * math.pi * (t - peak) / (1 - peak)) ** 0.8
        y = y0 + (y1 - y0) * t
        L.append((cx - w, y))
        R.append((cx + w, y))
    return L + R[::-1]


def e_attack(c, p):  # broad leaf blade with a sharp tip, silver, leaf guard
    c.grad(6, 94)
    T = lambda l: tf(l, 45, 1.0, 0, 0)
    sh(c, [T(blade_poly(50, -2, 62, 17))], p["metal"])
    c.fill([T([(50, 8), (52.2, 30), (51.5, 56), (48.5, 56), (47.8, 30)])], p["fuller"])
    for yy, dd in ((22, 8), (34, 9), (46, 7)):
        c.fill([T([(50, yy + 2), (50 + dd, yy - 6), (50 + dd + 1.4, yy - 5), (51, yy + 4)])], p["fuller"])
        c.fill([T([(50, yy + 2), (50 - dd, yy - 6), (50 - dd - 1.4, yy - 5), (49, yy + 4)])], p["fuller"])
    sh(c, [T([(22, 60), (36, 57), (50, 62), (64, 57), (78, 60), (66, 70), (50, 66), (34, 70)])], p["gold"])
    sh(c, [T(rrect(45, 68, 55, 88, 3))], p["wood"])
    sh(c, [T([(50, 87), (57, 93), (50, 101), (43, 93)])], p["gold"])


def e_block(c, p):  # leaf shield, silver rim, green face, veins
    c.grad(6, 94)
    sh(c, [leaf_poly(50, 3, 97, 35, 0.78, 28)], p["gold"], ow=2.6)
    inner = tf(leaf_poly(50, 3, 97, 35, 0.78, 28), 0, 0.78, 0, 0.5)
    sh(c, [inner], p["face"], ow=1.4)
    c.fill([[(50, 11)] + [q for q in inner if q[0] >= 50] + [(50, 89)]], p["face2"])
    c.capsule((50, 14), (50, 86), 3.4 * c.k, p["gold"][0] if False else CREAM[1])
    for yy in (30, 46, 62):
        c.capsule((50, yy + 10), (50 + 15 - (yy - 30) * .18, yy - 2), 2.4 * c.k, CREAM[1])
        c.capsule((50, yy + 10), (50 - 15 + (yy - 30) * .18, yy - 2), 2.4 * c.k, CREAM[1])


def d_attack(c, p):  # bearded dwarf axe, bronze head, long haft
    c.grad(6, 94)
    T = lambda l: tf(l, 40, 0.86, -2, 3)
    sh(c, [T(rrect(46, 8, 54, 98, 3))], p["wood"])
    sh(c, [T([(54, 14), (66, 8), (84, 2), (92, 10), (86, 24), (92, 40), (84, 56), (66, 48), (54, 44)])], p["metal"])
    c.fill([T([(86, 8), (91, 11), (86, 24), (91, 40), (84, 54), (82, 40), (84, 24)])], p["fuller"])
    sh(c, [T([(44, 40), (56, 40), (56, 50), (44, 50)])], p["gold"], ow=1.6)  # bronze socket
    sh(c, [T([(44, 12), (56, 12), (56, 20), (44, 20)])], p["gold"], ow=1.6)
    for a, b in (((62, 20), (62, 34)), ((62, 27), (72, 21)), ((62, 27), (72, 33))):  # rune mark
        c.capsule((a[0] + (50 - 50), a[1]) if False else tf([a], 40, 0.86, -2, 3)[0], tf([b], 40, 0.86, -2, 3)[0], 2.6 * c.k, OUT_DARK)
    sh(c, [T([(44, 90), (56, 90), (58, 99), (42, 99)])], p["gold"], ow=1.6)


def d_block(c, p):  # broad angular heater shield, stone face, bronze rim and cross, rivets
    c.grad(6, 94)
    outer = [(10, 10), (90, 10), (94, 44), (80, 74), (50, 96), (20, 74), (6, 44)]
    sh(c, [outer], p["gold"], ow=2.6)
    inner = tf(outer, 0, 0.8, 0, 0.5)
    sh(c, [inner], p["face"], ow=1.4)
    c.fill([[(50, 18.5)] + [q for q in inner if q[0] >= 50] + [(50, 87.3)]], p["face2"])
    c.fill([[(46, 20), (54, 20), (54, 46), (74, 46), (74, 54), (54, 54), (54, 82), (46, 82), (46, 54), (26, 54), (26, 46), (46, 46)]], p["gold"])
    sh(c, [[(50, 38), (62, 50), (50, 62), (38, 50)]], p["gold"], ow=1.4)
    for x, y in ((20, 22), (80, 22), (50, 22), (16, 44), (84, 44)):
        c.fill([circle(x, y, 2.6, 10)], CREAM)


def o_attack(c, p):  # chopper: broad serrated cleaver, bone-wrapped haft, spiked pommel
    c.grad(6, 94)
    T = lambda l: tf(l, 45, 0.92, 0, 2)
    top = [(30, 8)] + [pt for k in range(6) for pt in ((34 + k * 8, 1), (38 + k * 8, 8))]
    sh(c, [T(top + [(82, 12), (82, 60), (26, 60)])], p["metal"])
    c.fill([T([(30, 52), (80, 52), (80, 59), (28, 59)])], p["fuller"])  # edge shade
    c.fill([circle(*tf([(40, 30)], 45, .92, 0, 2)[0], 4.4, 12)], OUT_DARK)  # hang hole
    sh(c, [T(rrect(44, 60, 56, 90, 3))], p["wood"])
    for yy in (65, 73, 81):
        c.capsule(tf([(44, yy)], 45, .92, 0, 2)[0], tf([(56, yy + 4)], 45, .92, 0, 2)[0], 3.0 * c.k, RED[1])
    sh(c, [T([(42, 88), (58, 88), (50, 102)])], p["gold"], ow=1.8)


def o_block(c, p):  # round spiked shield: iron rim, blood-red face, planks, central spike
    c.grad(6, 94)
    spikes = []
    for k in range(8):
        a0 = math.radians(22.5 + 45 * k)
        for da, rr in ((-9, 36), (0, 49.5), (9, 36)):
            a = a0 + math.radians(da)
            spikes.append((50 + rr * math.cos(a), 50 + rr * math.sin(a)))
    sh(c, [spikes], p["gold"], ow=2.2)
    sh(c, [circle(50, 50, 37, 40)], p["gold"], ow=2.4)
    sh(c, [circle(50, 50, 30, 40)], p["face"], ow=1.4)
    c.fill([[(50 + 29 * math.cos(math.radians(a)), 50 + 29 * math.sin(math.radians(a))) for a in range(-90, 91, 8)]], p["face2"])
    for x in (36, 64):
        c.capsule((x, 24 + abs(x - 50) * .3), (x, 76 - abs(x - 50) * .3), 2.0 * c.k, OUT_DARK)
    c.capsule((20, 50), (80, 50), 6 * c.k, p["gold"][1])
    sh(c, [[(50, 28), (60, 50), (50, 72), (40, 50)]], p["metal"], ow=1.6)
    sh(c, [[(50, 34), (55, 50), (50, 66), (45, 50)]], p["glyph"], ow=1.0)


def e_menu(c, p):  # three leaf-shaped bars
    c.grad(6, 94)
    for y in (24, 44, 64):
        pts = [(x, y + 6.5 + s) for x, s in ((13 + 74 * k / 14, 0) for k in range(15))]
        L = [(13 + 74 * k / 14, y + 6.5 - 7 * math.sin(math.pi * (k / 14) ** 0.9)) for k in range(15)]
        Rr = [(13 + 74 * k / 14, y + 6.5 + 7 * math.sin(math.pi * (k / 14) ** 0.9)) for k in range(14, -1, -1)]
        sh(c, [L + Rr], p["glyph"], ow=2.0)


def d_menu(c, p):  # chamfered stone bars with rune dot
    c.grad(6, 94)
    for y in (24, 44, 64):
        sh(c, [[(12, y + 4), (16, y), (84, y), (88, y + 4), (88, y + 9), (84, y + 13), (16, y + 13), (12, y + 9)]], p["glyph"], ow=2.0)
        c.fill([[(46, y + 6.5), (50, y + 3), (54, y + 6.5), (50, y + 10)]], p["accent"])


def o_menu(c, p):  # bars ending in spikes
    c.grad(6, 94)
    for y in (24, 44, 64):
        sh(c, [[(10, y), (74, y), (92, y + 6.5), (74, y + 13), (10, y + 13), (17, y + 6.5)]], p["glyph"], ow=2.0)


def e_quest(c, p):  # leaf-lens marker
    c.grad(6, 94)
    sh(c, [leaf_poly(50, 2, 98, 33, 0.85, 24)], GOLD, ow=2.8)
    c.fill([tf(leaf_poly(50, 2, 98, 33, 0.85, 24), 0, 0.68)], NAVY)
    sh(c, [leaf_poly(50, 28, 72, 14, 0.85, 16)], GOLD, ow=1.6)


def d_quest(c, p):  # hexagonal bronze plate with a rune
    c.grad(6, 94)
    hexa = [(50, 2), (92, 26), (92, 74), (50, 98), (8, 74), (8, 26)]
    sh(c, [hexa], GOLD, ow=2.8)
    c.fill([tf(hexa, 0, 0.74)], NAVY)
    for a, b in (((50, 28), (50, 72)), ((34, 42), (50, 28)), ((50, 28), (66, 42)), ((36, 60), (50, 50)), ((50, 50), (64, 60))):
        c.capsule(a, b, 5 * c.k, OUT_DARK)
        c.capsule(a, b, 3 * c.k, GOLD[1])


def o_quest(c, p):  # spiked marker, blood-red core
    c.grad(6, 94)
    sp = star4(50, 50, 49, .36)
    sh(c, [sp], GOLD, ow=2.8)
    c.fill([tf(sp, 0, 0.62)], NAVY)
    sh(c, [[(50, 32), (68, 50), (50, 68), (32, 50)]], CREAM, ow=1.6)


RACE_ICONS = {
    "elf": dict(attack=e_attack, block=e_block, menu=e_menu, quest=e_quest),
    "dwarf": dict(attack=d_attack, block=d_block, menu=d_menu, quest=d_quest),
    "orc": dict(attack=o_attack, block=o_block, menu=o_menu, quest=o_quest),
}
RACES = ("human", "elf", "dwarf", "orc")


def render_icon(name, size, dark=False):
    fn = dict(ICONS)[name]
    if RACE != "human" and name in RACE_ICONS[RACE]:
        fn = RACE_ICONS[RACE][name]
    c = Canvas(size)
    fn(c, pal_dark() if dark else pal_light())
    return c.image()


# ---------------------------------------------------------------- rings
def disc(c, r, pal, cx=50, cy=50, n=96):
    c.fill([circle(cx, cy, r, n)], pal)


def blur_alpha_glow(img, radius, colour, strength):
    w, h = img.w, img.h
    a = [[img.rows[y][x * 4 + 3] / 255.0 for x in range(w)] for y in range(h)]
    for _ in range(3):
        for tgt in (0, 1):
            if tgt == 1:
                a = [list(r) for r in zip(*a)]
            n = len(a[0])
            out = []
            for r in a:
                pre = [0.0]
                for v in r:
                    pre.append(pre[-1] + v)
                out.append([(pre[min(n, i + radius + 1)] - pre[max(0, i - radius)]) / (min(n, i + radius + 1) - max(0, i - radius)) for i in range(n)])
            a = out
            if tgt == 1:
                a = [list(r) for r in zip(*a)]
    g = Img(w, h)
    for y in range(h):
        for x in range(w):
            v = min(1.0, a[y][x] * strength)
            if v > 0.004:
                g.rows[y][x * 4:x * 4 + 4] = bytes(colour + (int(v * 255),))
    return g


def ring_trim(c, R, big):
    """Race ornament on the ring band (human: none). Drawn on the band, before the inner discs."""
    if RACE == "human":
        return
    ext = 6.5 if big else 3.0
    if RACE == "elf":
        for a in (45, 135, 225, 315):
            ar = math.radians(a)
            pts = leaf_poly(0, 0, ext + 6, 3.4, 0.9)  # along +y from 0
            ct, st = math.cos(ar), math.sin(ar)
            # pointing outward: local y -> radial
            q = [(50 + (R - 3 + y) * ct - x * st, 50 + (R - 3 + y) * st + x * ct) for x, y in pts]
            sh(c, [q], NAVY, ow=0.9)
    elif RACE == "dwarf":
        for k in range(8):
            ar = math.radians(22.5 + 45 * k)
            if k % 2 == 0:
                x, y = 50 + (R - 2.6) * math.cos(ar), 50 + (R - 2.6) * math.sin(ar)
                sh(c, [circle(x, y, 1.9, 12)], TH["wood2"], ow=0.7)
            else:
                ct, st = math.cos(ar), math.sin(ar)
                q = [(50 + (R - 4 + u) * ct - v * st, 50 + (R - 4 + u) * st + v * ct)
                     for u, v in ((0, -3.2), (ext + 3.4, -2.2), (ext + 3.4, 2.2), (0, 3.2))]
                sh(c, [q], NAVY, ow=0.8)
    else:
        for k in range(8):
            ar = math.radians(22.5 + 45 * k)
            ct, st = math.cos(ar), math.sin(ar)
            q = [(50 + (R - 3 + u) * ct - v * st, 50 + (R - 3 + u) * st + v * ct)
                 for u, v in ((0, -3.6), (ext + 3.2, 0), (0, 3.6))]
            sh(c, [q], TH["cream"], ow=0.9)


def render_ring(kind, size):
    c = Canvas(size)
    c.m, c.k = 0, c.W / 100.0
    big = kind == "attack"
    R = 38.5 if big else 46.5
    c.grad(0, 100)
    if kind == "active":
        disc(c, R + 1.4, OUT_DARK)
        disc(c, R, TH["act"][0])
        ring_trim(c, R, big)
        disc(c, R - 5.5, TH["act"][1])
        disc(c, R - 7, TH["act"][2])
        c.fill([[(50 + 33 * math.cos(math.radians(a)), 38 + 17 * math.sin(math.radians(a))) for a in range(0, 360, 5)]], (255, 255, 235), 70)
    else:
        face = TH["aface"] if big else TH["nface"]
        disc(c, R + (2.2 if big else 1.4), OUT_DARK)
        disc(c, R, TH["band"])
        ring_trim(c, R, big)
        disc(c, R - (5.2 if big else 3.6), OUT_DARK)
        disc(c, R - (6.2 if big else 4.4), face)
        c.fill([[(50 + (R - 10) * math.cos(math.radians(a)), 36 + (R * .45) * math.sin(math.radians(a))) for a in range(0, 360, 5)]], (255, 255, 255), 28)
        if big:
            disc(c, R + 2.2 - 7, ((255, 226, 140),)) if False else None
    img = c.image()
    if big:
        g = blur_alpha_glow(img, max(3, size // 20), TH["glow"], 1.5)
        g.over(img, 0, 0)
        return g
    return img


def render_composed(kind, icon, size, ss_ok=True):
    ring = render_ring(kind, size)
    act = kind == "active"
    scale = 0.52 if kind != "attack" else 0.46
    isz = int(size * (scale + 0.2))
    ic = render_icon(icon, isz, dark=act and icon not in FIXED_COLOUR)
    ring.over(ic, (size - isz) // 2, (size - isz) // 2)
    return ring


def panel(w, h, ss=3):
    c = Canvas(max(w, h), ss)
    return c


def build_preview(path):
    W, H = 1280, 640
    bg = Img(W, H)
    for y in range(H):
        t = y / H
        col = lerp((120, 168, 142), (84, 124, 78), t)
        for x in range(W):
            n = (math.sin(x * .021 + y * .013) + math.sin(x * .007 - y * .03) + math.sin(x * .05 + 2)) * 5
            bg.rows[y][x * 4:x * 4 + 4] = bytes((int(col[0] + n), int(col[1] + n), int(col[2] + n), 255))
    # large buttons
    names = ["block", "sprint", "dodge", "jump", "sneak", "heal", "cast", "next-spell", "throw", "draw", "shoot", "menu"]
    bg.over(render_composed("attack", "attack", 220), 20, 20)
    x = 260
    for i, n in enumerate(names):
        row, col = divmod(i, 6)
        kind = "active" if n in ("sprint", "heal") else "normal"
        bg.over(render_composed(kind, n, 120), 260 + col * 130, 20 + row * 130)
    # vitals and quest panels: icons at large size
    for i, n in enumerate(["heart", "stamina", "quest"]):
        bg.over(render_icon(n, 96), 20 + i * 110, 270)
    # 48 px row: all composed
    allnames = ["attack"] + names
    for i, n in enumerate(allnames):
        kind = "attack" if n == "attack" else ("active" if n in ("sprint", "heal") else "normal")
        bg.over(render_composed(kind, n, 48), 20 + i * 58, 400)
    for i, n in enumerate(["heart", "stamina", "quest"]):
        bg.over(render_icon(n, 48), 20 + i * 58, 460)
        bg.over(render_icon(n, 24), 20 + i * 58 + 14, 520)
    # vitals bars mock
    c = Canvas(300)
    bar = Img(560, 120)
    c = Canvas(560)
    c.m, c.k = 0, c.W / 560.0
    c.grad(0, 560)
    c.fill([rrect(0, 0, 560, 120, 10)], OUT_DARK, unit=False) if False else None
    mock = Canvas(560, 2)
    mock.fill([rrect(0, 0, 560, 120, 18, 8)], ((46, 56, 100), (22, 28, 58)), unit=False)
    mock_img = None
    # panels drawn directly on the preview canvas
    def rect(x0, y0, x1, y1, r, col, border=None):
        cv = Canvas(1, 1)
    # composite bars with simple fills
    px, py = 700, 400
    pc = Canvas(256, 3)
    pc.m, pc.k = 0, pc.W / 100.0
    pc.g0, pc.g1 = 0, pc.W
    pc.fill([rrect(0, 20, 100, 80, 14, 8)], TH["pborder"])
    pc.fill([rrect(2.5, 23, 97.5, 77, 11.5, 8)], TH["panel"])
    pc.fill([rrect(26, 32, 94, 45, 6, 6)], ((255, 110, 100), (180, 30, 44)))
    pc.fill([rrect(26, 55, 74, 68, 6, 6)], ((120, 190, 255), (40, 100, 220)))
    pimg = pc.image()
    big = Img(512, 150)
    PX, PY = 900, 230
    bg.over(pimg, PX, PY)
    bg.over(render_icon("heart", 44), PX + 14, PY + 76)
    bg.over(render_icon("stamina", 44), PX + 14, PY + 135)
    qc = Canvas(256, 3)
    qc.m, qc.k = 0, qc.W / 100.0
    qc.g0, qc.g1 = 0, qc.W
    qc.fill([rrect(0, 25, 100, 75, 12, 8)], TH["pborder"])
    qc.fill([rrect(2.5, 28, 97.5, 72, 9.5, 8)], TH["panel"])
    qc.fill([rrect(40, 42, 90, 48, 3, 4)], TH["text"])
    qc.fill([rrect(40, 55, 80, 59, 2, 4)], TH["textdim"])
    bg.over(qc.image(), 690, 140 + 300 if False else 560 - 30) if False else None
    bg.over(qc.image(), PX, PY + 170)
    bg.over(render_icon("quest", 44), PX + 16, PY + 170 + 106)
    bg.save(path)


def build_compare(path):
    names = ["attack", "block", "sprint", "jump", "heal", "menu", "quest"]
    cell, pad = 150, 14
    W, H = 20 + len(names) * (cell + pad) + 300, 90 + 4 * (cell + pad)
    img = Img(W, H)
    for y in range(H):
        col = lerp((120, 168, 142), (84, 124, 78), y / H)
        for x in range(W):
            n = (math.sin(x * .021 + y * .013) + math.sin(x * .007 - y * .03) + math.sin(x * .05 + 2)) * 5
            img.rows[y][x * 4:x * 4 + 4] = bytes((int(col[0] + n), int(col[1] + n), int(col[2] + n), 255))
    for r, race in enumerate(RACES):
        apply_race(race)
        y0 = 20 + r * (cell + pad)
        for i, n in enumerate(names):
            kind = "attack" if n == "attack" else ("active" if n in ("sprint", "heal") else "normal")
            if n == "quest":
                img.over(render_icon("quest", cell), 20 + i * (cell + pad), y0)
            else:
                img.over(render_composed(kind, n, cell), 20 + i * (cell + pad), y0)
        x0 = 20 + len(names) * (cell + pad)
        pc = Canvas(256, 3)
        pc.m, pc.k = 0, pc.W / 100.0
        pc.g0, pc.g1 = 0, pc.W
        pc.fill([rrect(0, 20, 100, 80, 14, 8)], TH["pborder"])
        pc.fill([rrect(2.5, 23, 97.5, 77, 11.5, 8)], TH["panel"])
        pc.fill([rrect(26, 32, 94, 45, 6, 6)], ((255, 110, 100), (180, 30, 44)))
        pc.fill([rrect(26, 55, 74, 68, 6, 6)], ((120, 190, 255), (40, 100, 220)))
        img.over(pc.image(), x0, y0 + 10)
        img.over(render_icon("heart", 56), x0 + 18, y0 + 60)
        img.over(render_icon("stamina", 56), x0 + 18, y0 + 100)
    apply_race("human")
    img.save(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None)
    ap.add_argument("--race", default="human", choices=RACES)
    ap.add_argument("--force", action="store_true", help="allow writing into a non-empty folder")
    ap.add_argument("--compare", default=None, help="write only a four-race comparison image to FILE")
    args = ap.parse_args()
    if args.compare:
        os.makedirs(os.path.dirname(os.path.abspath(args.compare)), exist_ok=True)
        if os.path.exists(args.compare) and not args.force:
            raise SystemExit("refusing to overwrite " + args.compare)
        build_compare(args.compare)
        print("done compare")
        return
    apply_race(args.race)
    up = os.path.join(os.path.expanduser("~"), "Documents", "EldoriaUpload")
    out = args.out or os.path.join(up, "ui-hud-icons-v1" if args.race == "human" else f"ui-hud-icons-{args.race}-v1")
    if os.path.isdir(out) and os.listdir(out) and not args.force:
        raise SystemExit("refusing to write into non-empty folder " + out)
    os.makedirs(out, exist_ok=True)
    tiles = []
    for name, _ in ICONS:
        render_icon(name, 256).save(os.path.join(out, f"icon-{name}.png"))
        tiles.append((f"icon-{name}", render_icon(name, 160)))
        if name not in FIXED_COLOUR:
            render_icon(name, 256, True).save(os.path.join(out, f"icon-{name}-dark.png"))
            tiles.append((f"icon-{name}-dark", render_icon(name, 160, True)))
    for kind in ("normal", "active", "attack"):
        render_ring(kind, 256).save(os.path.join(out, f"ring-{kind}.png"))
        tiles.insert(0, (f"ring-{kind}", render_ring(kind, 160)))
    T, cols = 160, 6
    rows = (len(tiles) + cols - 1) // cols
    atlas = Img(T * cols, T * rows)
    rects = {}
    for i, (n, im) in enumerate(tiles):
        x, y = (i % cols) * T, (i // cols) * T
        atlas.over(im, x, y)
        rects[n] = {"x": x, "y": y, "w": T, "h": T}
    atlas.save(os.path.join(out, "atlas.png"))
    with open(os.path.join(out, "atlas.json"), "w") as f:
        json.dump({"image": "atlas.png", "width": atlas.w, "height": atlas.h, "tile": T, "rects": rects}, f, indent=1)
    build_preview(os.path.join(out, "preview.png"))
    print("done", len(tiles), "tiles, atlas", atlas.w, "x", atlas.h)


if __name__ == "__main__":
    main()
