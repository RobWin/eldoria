# -*- coding: utf-8 -*-
"""Drawing helpers of masterplan.py: an RGB canvas, a 5x7 bitmap font with German umlauts, lines, shapes, hillshade.
Standard library only (no PIL, no numpy). Text is scaled in whole pixels and gets a halo so that it stays legible on the relief."""
import math

# ----------------------------------------------------------------------------- font: 5 x 7 cells, 11 rows high (caps rows 2..8)
# glyph = (first row, [row bits, bit 4 = left column]); caps and digits start at row 2, small letters at row 4 (x height 5),
# letters with an ascender at row 2, a descender goes down to row 10.
_G = {}


def _def(chars, top, rows):
    _G[chars] = (top, rows)


for ch, rows in {
    "A": (0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11), "B": (0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E),
    "C": (0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E), "D": (0x1E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x1E),
    "E": (0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F), "F": (0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10),
    "G": (0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F), "H": (0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11),
    "I": (0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E), "J": (0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C),
    "K": (0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11), "L": (0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F),
    "M": (0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11), "N": (0x11, 0x11, 0x19, 0x15, 0x13, 0x11, 0x11),
    "O": (0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E), "P": (0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10),
    "Q": (0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D), "R": (0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11),
    "S": (0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E), "T": (0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04),
    "U": (0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E), "V": (0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04),
    "W": (0x11, 0x11, 0x11, 0x15, 0x15, 0x15, 0x0A), "X": (0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11),
    "Y": (0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04), "Z": (0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F),
    "0": (0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E), "1": (0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E),
    "2": (0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F), "3": (0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E),
    "4": (0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02), "5": (0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E),
    "6": (0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E), "7": (0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08),
    "8": (0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E), "9": (0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C),
    "/": (0x01, 0x01, 0x02, 0x04, 0x08, 0x10, 0x10), "(": (0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02),
    ")": (0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08), "%": (0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03),
    "+": (0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00), "=": (0x00, 0x00, 0x1F, 0x00, 0x1F, 0x00, 0x00),
    ">": (0x08, 0x04, 0x02, 0x01, 0x02, 0x04, 0x08), "<": (0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02),
    "?": (0x0E, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04), "!": (0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04),
    ":": (0x00, 0x04, 0x00, 0x00, 0x00, 0x04, 0x00), "*": (0x00, 0x15, 0x0E, 0x1F, 0x0E, 0x15, 0x00),
    "&": (0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D), "#": (0x0A, 0x0A, 0x1F, 0x0A, 0x1F, 0x0A, 0x0A),
    "ß": (0x0C, 0x12, 0x12, 0x1C, 0x12, 0x12, 0x1C), "|": (0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04),
}.items():
    _def(ch, 2, rows)
_def(" ", 2, ())
_def(".", 8, (0x04,))
_def(",", 8, (0x04, 0x08))
_def("-", 5, (0x0E,))
_def("_", 9, (0x1F,))
_def("'", 2, (0x04, 0x04, 0x08))
_def('"', 2, (0x0A, 0x0A))
_def("°", 2, (0x06, 0x09, 0x09, 0x06))
_def("–", 5, (0x0E,))
_def("…", 8, (0x15,))
for ch, (top, rows) in {
    "a": (4, (0x0E, 0x01, 0x0F, 0x11, 0x0F)), "b": (2, (0x10, 0x10, 0x16, 0x19, 0x11, 0x11, 0x1E)),
    "c": (4, (0x0E, 0x11, 0x10, 0x11, 0x0E)), "d": (2, (0x01, 0x01, 0x0D, 0x13, 0x11, 0x11, 0x0F)),
    "e": (4, (0x0E, 0x11, 0x1F, 0x10, 0x0E)), "f": (2, (0x06, 0x09, 0x08, 0x1C, 0x08, 0x08, 0x08)),
    "g": (4, (0x0F, 0x11, 0x11, 0x11, 0x0F, 0x01, 0x0E)), "h": (2, (0x10, 0x10, 0x16, 0x19, 0x11, 0x11, 0x11)),
    "i": (2, (0x04, 0x00, 0x0C, 0x04, 0x04, 0x04, 0x0E)), "j": (2, (0x02, 0x00, 0x06, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C)),
    "k": (2, (0x10, 0x10, 0x12, 0x14, 0x18, 0x14, 0x12)), "l": (2, (0x0C, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E)),
    "m": (4, (0x1A, 0x15, 0x15, 0x15, 0x15)), "n": (4, (0x16, 0x19, 0x11, 0x11, 0x11)),
    "o": (4, (0x0E, 0x11, 0x11, 0x11, 0x0E)), "p": (4, (0x1E, 0x11, 0x11, 0x11, 0x1E, 0x10, 0x10)),
    "q": (4, (0x0F, 0x11, 0x11, 0x11, 0x0F, 0x01, 0x01)), "r": (4, (0x16, 0x19, 0x10, 0x10, 0x10)),
    "s": (4, (0x0F, 0x10, 0x0E, 0x01, 0x1E)), "t": (2, (0x08, 0x08, 0x1C, 0x08, 0x08, 0x09, 0x06)),
    "u": (4, (0x11, 0x11, 0x11, 0x13, 0x0D)), "v": (4, (0x11, 0x11, 0x11, 0x0A, 0x04)),
    "w": (4, (0x11, 0x11, 0x15, 0x15, 0x0A)), "x": (4, (0x11, 0x0A, 0x04, 0x0A, 0x11)),
    "y": (4, (0x11, 0x11, 0x11, 0x11, 0x0F, 0x01, 0x0E)), "z": (4, (0x1F, 0x02, 0x04, 0x08, 0x1F)),
}.items():
    _def(ch, top, rows)
# umlauts: the base letter plus two dots on row 2 (small letters) or row 0 (capitals)
for up, base in (("ä", "a"), ("ö", "o"), ("ü", "u")):
    top, rows = _G[base]
    _G[up] = (2, (0x0A, 0x00) + tuple(rows))
for up, base in (("Ä", "A"), ("Ö", "O"), ("Ü", "U")):
    top, rows = _G[base]
    _G[up] = (0, (0x0A, 0x00) + tuple(rows))
FONT_H = 11
ADV = 6


def text_size(s, scale=2):
    return len(s) * ADV * scale, FONT_H * scale


class Canvas:
    def __init__(self, w, h, bg=(235, 235, 228)):
        self.w, self.h = w, h
        self.px = bytearray(bytes(bg) * (w * h))

    def set(self, x, y, c, a=1.0):
        if 0 <= x < self.w and 0 <= y < self.h:
            i = (y * self.w + x) * 3
            if a >= 1.0:
                self.px[i:i + 3] = bytes(c)
            else:
                p = self.px
                p[i] = int(p[i] + (c[0] - p[i]) * a)
                p[i + 1] = int(p[i + 1] + (c[1] - p[i + 1]) * a)
                p[i + 2] = int(p[i + 2] + (c[2] - p[i + 2]) * a)

    def rect(self, x0, y0, x1, y1, c, a=1.0):
        x0, x1 = max(0, int(x0)), min(self.w, int(x1))
        for y in range(max(0, int(y0)), min(self.h, int(y1))):
            if a >= 1.0:
                i = (y * self.w + x0) * 3
                self.px[i:i + (x1 - x0) * 3] = bytes(c) * (x1 - x0)
            else:
                for x in range(x0, x1):
                    self.set(x, y, c, a)

    def frame(self, x0, y0, x1, y1, c, t=1):
        self.rect(x0, y0, x1, y0 + t, c)
        self.rect(x0, y1 - t, x1, y1, c)
        self.rect(x0, y0, x0 + t, y1, c)
        self.rect(x1 - t, y0, x1, y1, c)

    def disc(self, cx, cy, r, c, a=1.0):
        for y in range(int(cy - r), int(cy + r) + 1):
            w = math.sqrt(max(0.0, r * r - (y - cy) ** 2))
            for x in range(int(round(cx - w)), int(round(cx + w)) + 1):
                self.set(x, y, c, a)

    def ring(self, cx, cy, r, c, t=2, a=1.0):
        n = max(24, int(r * 3))
        for k in range(n):
            ang = 2 * math.pi * k / n
            self.disc(cx + r * math.cos(ang), cy + r * math.sin(ang), t / 2, c, a)

    def line(self, x0, y0, x1, y1, c, t=1.0, a=1.0):
        n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
        r = t / 2
        for k in range(n + 1):
            x, y = x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n
            if r <= 0.6:
                self.set(int(round(x)), int(round(y)), c, a)
            else:
                self.disc(x, y, r, c, a)

    def dashed(self, pts, c, t=2.0, dash=14, gap=9):
        run, on = 0.0, True
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            L = math.hypot(x1 - x0, y1 - y0)
            pos = 0.0
            while pos < L:
                seg = min(L - pos, (dash if on else gap) - run)
                if on:
                    self.line(x0 + (x1 - x0) * pos / L, y0 + (y1 - y0) * pos / L, x0 + (x1 - x0) * (pos + seg) / L, y0 + (y1 - y0) * (pos + seg) / L, c, t)
                pos += seg
                run += seg
                if run >= (dash if on else gap) - 1e-9:
                    on, run = not on, 0.0

    def poly(self, pts, c, t=1.0, a=1.0, closed=False):
        for p, q in zip(pts, pts[1:] + (pts[:1] if closed else [])):
            self.line(p[0], p[1], q[0], q[1], c, t, a)

    def fill_poly(self, pts, c, a=1.0):
        ys = [p[1] for p in pts]
        for y in range(max(0, int(min(ys))), min(self.h, int(max(ys)) + 1)):
            xs = []
            for i in range(len(pts)):
                (xa, ya), (xb, yb) = pts[i], pts[(i + 1) % len(pts)]
                if (ya <= y < yb) or (yb <= y < ya):
                    xs.append(xa + (y - ya) * (xb - xa) / (yb - ya))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                self.rect(xs[i], y, xs[i + 1] + 1, y + 1, c, a)

    def text(self, x, y, s, c=(20, 20, 20), scale=2, halo=(255, 255, 255), anchor="l"):
        """Draw s with its top-left at (x, y); anchor 'c' centres on x, 'r' ends at x. Returns the box (x0, y0, x1, y1)."""
        w, h = text_size(s, scale)
        if anchor == "c":
            x -= w // 2
        elif anchor == "r":
            x -= w
        x, y = int(x), int(y)
        if halo is not None:
            for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1), (-2, 0), (2, 0), (0, -2), (0, 2)):
                self._glyphs(x + dx, y + dy, s, halo, scale)
        self._glyphs(x, y, s, c, scale)
        return (x, y, x + w, y + h)

    def _glyphs(self, x, y, s, c, scale):
        col = bytes(c)
        for ch in s:
            g = _G.get(ch) or _G.get(ch.upper()) or _G["?"]
            top, rows = g
            for ri, bits in enumerate(rows):
                if not bits:
                    continue
                yy = y + (top + ri) * scale
                for bi in range(5):
                    if bits & (0x10 >> bi):
                        xx = x + bi * scale
                        for dy in range(scale):
                            py = yy + dy
                            if 0 <= py < self.h:
                                for dx in range(scale):
                                    px = xx + dx
                                    if 0 <= px < self.w:
                                        i = (py * self.w + px) * 3
                                        self.px[i:i + 3] = col
            x += ADV * scale

    def label_box(self, x, y, s, fg=(15, 15, 15), bg=(255, 255, 240), scale=2, pad=3, border=(60, 60, 60), anchor="l"):
        w, h = text_size(s, scale)
        h = 9 * scale + 2  # trimmed: caps and digits only need rows 2..8 plus the dots above
        x0 = x - w // 2 if anchor == "c" else (x - w if anchor == "r" else x)
        self.rect(x0 - pad, y - pad, x0 + w + pad, y + h + pad, bg)
        self.frame(x0 - pad, y - pad, x0 + w + pad, y + h + pad, border, 1)
        self.text(x0, y - scale, s, fg, scale, halo=None)
        return (x0 - pad, y - pad, x0 + w + pad, y + h + pad)

    def save(self, path):
        import zlib
        import struct

        def chunk(tag, data):
            return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        stride = self.w * 3
        raw = b"".join(b"\x00" + bytes(self.px[y * stride:(y + 1) * stride]) for y in range(self.h))
        with open(path, "wb") as fh:
            fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


class Placer:
    """Keeps text boxes apart: a label is put at the first free offset around its anchor, or skipped."""

    def __init__(self):
        self.boxes = []

    def free(self, box, pad=2):
        x0, y0, x1, y1 = box
        return not any(x0 < bx1 + pad and x1 > bx0 - pad and y0 < by1 + pad and y1 > by0 - pad for bx0, by0, bx1, by1 in self.boxes)

    def add(self, box):
        self.boxes.append(box)

    def place(self, w, h, ax, ay, offsets):
        for dx, dy in offsets:
            box = (ax + dx, ay + dy, ax + dx + w, ay + dy + h)
            if self.free(box):
                self.boxes.append(box)
                return box
        return None


# ----------------------------------------------------------------------------- terrain pictures


class View:
    """World (x, z) -> pixel. spp = studs per pixel."""

    def __init__(self, x0, z0, x1, z1, spp):
        self.x0, self.z0, self.x1, self.z1, self.spp = x0, z0, x1, z1, spp
        self.w, self.h = int(round((x1 - x0) / spp)), int(round((z1 - z0) / spp))

    def to(self, x, z):
        return (x - self.x0) / self.spp, (z - self.z0) / self.spp

    def pts(self, pts):
        return [self.to(p[0], p[1]) for p in pts]

    def inside(self, x, z, pad=0):
        return self.x0 - pad <= x <= self.x1 + pad and self.z0 - pad <= z <= self.z1 + pad


HYPSO = [(-30, (40, 70, 140)), (0, (70, 110, 170)), (1, (92, 135, 84)), (60, (125, 160, 90)), (180, (190, 190, 110)),
         (320, (205, 170, 105)), (520, (160, 118, 80)), (760, (125, 118, 112)), (950, (200, 200, 205)), (1100, (255, 255, 255))]


def hypso(h):
    if h <= HYPSO[0][0]:
        return HYPSO[0][1]
    for (h0, c0), (h1, c1) in zip(HYPSO, HYPSO[1:]):
        if h <= h1:
            t = (h - h0) / (h1 - h0)
            return tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3))
    return HYPSO[-1][1]


def shade_grid(H, n, step, color_rows, lava, block, mode="relief", exag=2.2):
    """Per grid cell colour with hillshade. color_rows: n rows of RGB bytes (colormap) or None for the height tint."""
    lx, ly, lz = -0.55, 0.62, -0.55  # light from the north west, above
    ln = math.sqrt(lx * lx + ly * ly + lz * lz)
    lx, ly, lz = lx / ln, ly / ln, lz / ln
    flat = ly
    rows = []
    tint = [hypso(h) for h in range(-30, 1120)] if mode == "height" else None
    for r in range(n):
        up, row, dn = H[max(0, r - 1)], H[r], H[min(n - 1, r + 1)]
        out = bytearray(n * 3)
        cr = color_rows[r] if color_rows else None
        for c in range(n):
            h = row[c]
            cl, cr_ = row[c - 1 if c else 0], row[c + 1 if c < n - 1 else c]
            dzdx = (cr_ - cl) / (2 * step)
            dzdz = (dn[c] - up[c]) / (2 * step)
            nx, ny, nz = -dzdx * exag, 1.0, -dzdz * exag
            s = (nx * lx + ny * ly + nz * lz) / math.sqrt(nx * nx + 1.0 + nz * nz)
            f = 0.78 + (s - flat) * 1.5
            f = 0.35 if f < 0.35 else (1.25 if f > 1.25 else f)
            if h < 0.3:
                d = min(1.0, -h / 20.0) if h < 0 else 0.0
                base = (int(86 - 30 * d), int(132 - 40 * d), int(190 - 40 * d))
                f = 1.0
            elif lava[r * n + c]:
                base = (232, 110, 40)
                f = 1.0
            elif mode == "height":
                base = tint[min(len(tint) - 1, max(0, int(h) + 30))]
            else:
                base = (cr[c * 3], cr[c * 3 + 1], cr[c * 3 + 2]) if cr else hypso(h)
                base = tuple(int(v * 0.55 + t * 0.45) for v, t in zip(base, hypso(h)))
            if block[r * n + c]:
                base = (int(base[0] * 0.55 + 70), int(base[1] * 0.5 + 60), int(base[2] * 0.5 + 60))
            out[c * 3] = min(255, int(base[0] * f))
            out[c * 3 + 1] = min(255, int(base[1] * f))
            out[c * 3 + 2] = min(255, int(base[2] * f))
        rows.append(bytes(out))
    return rows


def paint_terrain(cv, view, rows, n, ext, step):
    """Fill the canvas with the shaded grid (nearest cell)."""
    cols = [min(n - 1, max(0, int(round((view.x0 + (i + 0.5) * view.spp + ext) / step)))) for i in range(view.w)]
    for j in range(view.h):
        r = min(n - 1, max(0, int(round((view.z0 + (j + 0.5) * view.spp + ext) / step))))
        src = rows[r]
        cv.px[j * cv.w * 3:(j + 1) * cv.w * 3] = b"".join([src[c * 3:c * 3 + 3] for c in cols])


def contour_segments(H, n, step, ext, levels_every, skip=2):
    """{level: [((x0, z0), (x1, z1)), ...]} by marching squares on every `skip`th grid line (world studs)."""
    idx = list(range(0, n, skip))
    if idx[-1] != n - 1:
        idx.append(n - 1)
    out = {}
    for a in range(len(idx) - 1):
        r0, r1 = idx[a], idx[a + 1]
        ra, rb = H[r0], H[r1]
        for b in range(len(idx) - 1):
            c0, c1 = idx[b], idx[b + 1]
            v = (ra[c0], ra[c1], rb[c1], rb[c0])  # nw, ne, se, sw
            lo, hi = min(v), max(v)
            k0, k1 = math.floor(lo / levels_every) + 1, math.floor(hi / levels_every)
            if k1 < k0:
                continue
            xs = (c0 * step - ext, c1 * step - ext)
            zs = (r0 * step - ext, r1 * step - ext)
            corners = ((xs[0], zs[0]), (xs[1], zs[0]), (xs[1], zs[1]), (xs[0], zs[1]))
            for k in range(k0, k1 + 1):
                lv = k * levels_every
                pts = []
                for i in range(4):
                    j = (i + 1) % 4
                    if (v[i] < lv) != (v[j] < lv):
                        t = (lv - v[i]) / (v[j] - v[i])
                        pts.append((corners[i][0] + (corners[j][0] - corners[i][0]) * t, corners[i][1] + (corners[j][1] - corners[i][1]) * t))
                if len(pts) == 2:
                    out.setdefault(lv, []).append((pts[0], pts[1]))
                elif len(pts) == 4:
                    out.setdefault(lv, []).append((pts[0], pts[1]))
                    out.setdefault(lv, []).append((pts[2], pts[3]))
    return out


def draw_contours(cv, view, segs, index_every, label_every, placer, scale=2, thin=(130, 95, 60), bold=(60, 32, 8), label_gap=700.0):
    """Thin lines at every level of segs, darker and thicker index lines every index_every; labels (never for y <= 0) every label_every."""
    labelled = {}
    for lv in sorted(segs):
        if lv <= 0:
            continue
        is_index = lv % index_every == 0
        for (p, q) in segs[lv]:
            if not (view.inside(p[0], p[1], 20) or view.inside(q[0], q[1], 20)):
                continue
            a, b = view.to(*p), view.to(*q)
            cv.line(a[0], a[1], b[0], b[1], bold if is_index else thin, 1.8 if is_index else 1.0, 0.95 if is_index else 0.5)
    for lv in sorted(segs):
        if lv <= 0 or lv % label_every:
            continue
        for (p, q) in segs[lv]:
            mx, mz = (p[0] + q[0]) / 2, (p[1] + q[1]) / 2
            if not view.inside(mx, mz, -60):
                continue
            if any(math.hypot(mx - ox, mz - oz) < label_gap for ox, oz in labelled.get(lv, ())):
                continue
            s = str(int(lv))
            x, y = view.to(mx, mz)
            w, h = text_size(s, scale)
            box = (x - w / 2 - 2, y - h / 2, x + w / 2 + 2, y + h / 2)
            if placer.free(box, 4):
                cv.text(x, y - h / 2, s, (60, 32, 8), scale, halo=(255, 250, 235), anchor="c")
                placer.add(box)
                labelled.setdefault(lv, []).append((mx, mz))


def framed(cv, top, right, bg=(255, 255, 250)):
    """A new canvas with a margin on top and on the right (the map is copied below the top margin); nothing of the map gets covered."""
    out = Canvas(cv.w + right, cv.h + top, bg)
    for y in range(cv.h):
        i = ((y + top) * out.w) * 3
        out.px[i:i + cv.w * 3] = cv.px[y * cv.w * 3:(y + 1) * cv.w * 3]
    out.frame(0, top, cv.w, cv.h + top, (40, 40, 40), 2)
    return out
