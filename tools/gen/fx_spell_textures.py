"""Procedural spell FX textures for the ember_lance spell (own work, Python standard library only).

Writes into assets/textures/fx/ (default):
  ember_flame_flipbook.png     1024x1024, 4x4 frames of 256 px: licking flame tongue, breaking up (base at the frame bottom)
  ember_fireball_flipbook.png  1024x1024, 4x4 frames: explosion fireball expanding, tearing into dark red remnants
  ember_smoke_flipbook.png     1024x1024, 4x4 frames: billowing dark smoke with soft shading, dissipating
  ember_glow.png              256: soft radial glow with a hot core
  ember_spark.png             256: thin tapered spark streak, vertical (head up, tail down)
  ember_ring.png              512: turbulent fiery shockwave ring
  ember_rune.png              512: original magic circle, rings, ticks and invented angular glyphs

Run:  py -I tools/gen/fx_spell_textures.py [--out DIR] [--seed 7] [--only NAME] [--jobs N]

Frames are read left to right, top to bottom (frame 0 = top left). Every flipbook frame keeps at least 10 px of fully
transparent padding. The colour channels of transparent pixels carry the edge colour (not black), so filtering does
not create dark halos. All noise is a hash-based value noise with domain warping; same seed, same files. Nothing is
uploaded; this script only writes local files.
"""

import argparse
import math
import multiprocessing
import os
import random
import struct
import zlib

FRAME = 256
GRID = 4

# ---------------------------------------------------------------------------------------------------------------
# PNG output


def png_bytes(width, height, rows):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


# ---------------------------------------------------------------------------------------------------------------
# Noise (hash-based value noise, quintic fade, rotated octaves)

_TABLES = {}


def _tables(seed):
    if seed not in _TABLES:
        rng = random.Random(seed * 7919 + 13)
        perm = list(range(256))
        rng.shuffle(perm)
        _TABLES[seed] = (perm + perm, [rng.random() for _ in range(256)])
    return _TABLES[seed]


class Noise:
    def __init__(self, seed):
        self.perm, self.val = _tables(seed)

    def noise(self, x, y):
        perm, val = self.perm, self.val
        xf = math.floor(x)
        yf = math.floor(y)
        fx = x - xf
        fy = y - yf
        xi = int(xf) & 255
        yi = int(yf) & 255
        u = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
        v = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
        a = perm[xi] + yi
        b = perm[xi + 1] + yi
        v00 = val[perm[a]]
        v10 = val[perm[b]]
        v01 = val[perm[a + 1]]
        v11 = val[perm[b + 1]]
        top = v00 + (v10 - v00) * u
        bot = v01 + (v11 - v01) * u
        return top + (bot - top) * v

    def fbm(self, x, y, octaves=4, gain=0.5):
        total = 0.0
        amp = 1.0
        norm = 0.0
        noise = self.noise
        for i in range(octaves):
            total += noise(x, y) * amp
            norm += amp
            # rotate and scale: hides the lattice axes
            x, y = (x * 1.6 - y * 1.2 + 17.3), (x * 1.2 + y * 1.6 - 9.1)
            amp *= gain
        return total / norm


def clamp01(x):
    return 0.0 if x < 0.0 else 1.0 if x > 1.0 else x


def smooth(t):
    t = clamp01(t)
    return t * t * (3.0 - 2.0 * t)


def build_lut(stops, size=256):
    lut = []
    for i in range(size):
        t = i / (size - 1)
        for k in range(len(stops) - 1):
            t0, c0 = stops[k]
            t1, c1 = stops[k + 1]
            if t <= t1 or k == len(stops) - 2:
                f = clamp01((t - t0) / (t1 - t0))
                lut.append(tuple(c0[m] + (c1[m] - c0[m]) * f for m in range(3)))
                break
    return [tuple(int(round(c)) for c in col) for col in lut]


FIRE = build_lut(
    [
        (0.00, (70, 8, 6)),
        (0.12, (140, 16, 8)),
        (0.30, (225, 52, 10)),
        (0.50, (255, 112, 18)),
        (0.68, (255, 170, 48)),
        (0.84, (255, 224, 128)),
        (1.00, (255, 250, 228)),
    ]
)

EDGE_RGB = FIRE[8]


def fire(t):
    return FIRE[int(clamp01(t) * 255)]


def edge_mask(px, py, size=FRAME):
    d = min(px, py, size - 1 - px, size - 1 - py)
    return smooth((d - 10.0) / 26.0)


TRANSPARENT = bytes(EDGE_RGB + (0,))

# ---------------------------------------------------------------------------------------------------------------
# Flipbooks: each worker renders one 256x256 frame and returns FRAME rows of bytes


def flame_frame(seed, k):
    nz = Noise(seed + 1)
    fbm = nz.fbm
    t = k / 15.0
    ty = t * 1.7
    grow = smooth(t * 3.2)
    shrink = 1.0 - 0.45 * smooth((t - 0.55) / 0.45)
    hh = (0.34 + 0.54 * grow) * shrink
    y0 = 0.10 + 0.34 * (t**1.4)
    thr = 0.10 + 0.48 * smooth((t - 0.30) / 0.70)
    breakup = 1.0 + 1.3 * t
    life = 1.0 - 0.9 * smooth((t - 0.80) / 0.20)
    lean_amp = 0.22 * math.sin(t * 5.3 + 0.8)
    rows = []
    for py in range(FRAME):
        y = 1.0 - (py + 0.5) / FRAME
        row = bytearray()
        for px in range(FRAME):
            x = ((px + 0.5) / FRAME) * 2.0 - 1.0
            h = (y - y0) / hh
            if h < -0.13 or h > 1.35 or x > 0.85 or x < -0.85:
                row += TRANSPARENT
                continue
            hc = h if h > 0.0 else 0.0
            wx = fbm(x * 0.9 + 7.0, y * 1.7 - ty * 1.1, 3) - 0.5
            q = x - wx * 1.25 * hc**1.1 - lean_amp * hc * hc
            hs = clamp01((h + 0.14) / 0.42)
            base_w = math.sqrt(1.0 - (1.0 - hs) ** 2)
            w = 0.42 * (1.0 - min(hc, 1.0)) ** 0.8 * base_w
            if w < 0.012:
                w = 0.012
            d = abs(q) / w
            dens = 1.0 - d * d
            turb = fbm(q * 3.6 + 3.0, h * 3.2 - ty * 2.1, 5, 0.58)
            lick = fbm(q * 1.2 - 5.0, h * 1.0 - ty * 0.9, 3)
            v = (
                dens * 0.95
                + (turb - 0.5) * (0.50 + 0.95 * hc) * breakup
                + (lick - 0.5) * 0.35 * hc
                - hc * 0.40
            )
            a = smooth((v - thr) / 0.22)
            if a <= 0.0:
                row += TRANSPARENT
                continue
            temp = clamp01((v - thr) * 1.25 + (1.0 - hc) * 0.10 - 0.12 - (-h * 1.5 if h < 0 else 0.0)) * (0.6 + 0.4 * life)
            r, g, b = fire(temp)
            m = a * life * edge_mask(px, py)
            row += bytes((r, g, b, int(255 * m + 0.5)))
        rows.append(bytes(row))
    return rows


def fireball_frame(seed, k):
    nz = Noise(seed + 2)
    fbm = nz.fbm
    t = k / 15.0
    tt = min(1.0, t * 1.25)
    radius = 0.14 + 0.58 * (1.0 - (1.0 - tt) ** 2.3)
    cy = 0.26 * t**1.2
    thr = 0.03 + 0.74 * smooth((t - 0.22) / 0.78)
    life = 1.0 - 0.55 * smooth((t - 0.50) / 0.50)
    cool = 1.0 - 0.72 * smooth((t - 0.12) / 0.88)
    tear = 0.55 + 0.75 * t
    rows = []
    for py in range(FRAME):
        y = 1.0 - ((py + 0.5) / FRAME) * 2.0 - cy
        row = bytearray()
        for px in range(FRAME):
            x = ((px + 0.5) / FRAME) * 2.0 - 1.0
            r0 = math.hypot(x, y)
            if r0 > radius * 1.7 + 0.05:
                row += TRANSPARENT
                continue
            wx = fbm(x * 1.7 + 5.0, y * 1.7 + t * 0.7, 3) - 0.5
            wy = fbm(x * 1.7 + 19.0, y * 1.7 - t * 0.5, 3) - 0.5
            qx = x + wx * 0.30
            qy = y + wy * 0.30 + t * 0.10
            n = fbm(qx * 4.2, qy * 4.2 - t * 1.4, 5, 0.58)
            m2 = fbm(qx * 7.5 + 40.0, qy * 7.5 + t * 2.0, 3)
            r = math.hypot(qx, qy) / radius
            rr = r + (n - 0.5) * tear + (m2 - 0.5) * 0.18
            v = 1.0 - (rr if rr > 0.0 else 0.0) ** 1.6
            v += (m2 - 0.5) * 0.45 * t
            a = smooth((v - thr) / 0.13)
            if a <= 0.0:
                row += TRANSPARENT
                continue
            ridge = 1.0 - abs(2.0 * fbm(qx * 6.0 + 70.0, qy * 6.0 - t * 1.8, 4) - 1.0)
            heat = (v - thr) * 1.15 + (n - 0.5) * 0.55 + (1.0 - r) * 0.10
            heat *= 0.55 + 0.75 * ridge**1.5
            temp = clamp01(heat * cool - 0.05 + 0.1 * cool) * (0.40 + 0.60 * cool)
            rch, g, b = fire(temp)
            m = a * life * edge_mask(px, py)
            row += bytes((rch, g, b, int(255 * m + 0.5)))
        rows.append(bytes(row))
    return rows


def smoke_frame(seed, k):
    nz = Noise(seed + 3)
    fbm = nz.fbm
    t = k / 15.0
    grow = 0.45 + 0.95 * t**0.55
    cy = -0.10 + 0.24 * t
    thr = 0.08 + 0.40 * smooth((t - 0.25) / 0.75)
    wamp = 0.26 + 0.34 * t
    life = 0.95 * (1.0 - 0.93 * smooth((t - 0.45) / 0.55))
    prng = random.Random(seed * 5 + 1)
    puffs = []
    for _ in range(6):
        ang = prng.random() * math.tau
        dist = 0.12 + 0.30 * prng.random()
        puffs.append((math.cos(ang) * dist * grow, math.sin(ang) * dist * grow * 0.8, (0.30 + 0.18 * prng.random()) * grow))
    reach = 0.0
    for cx, cyy, pr in puffs:
        reach = max(reach, math.hypot(cx, cyy) + pr)
    reach = reach * 1.3 + 0.05
    rows = []
    for py in range(FRAME):
        y = 1.0 - ((py + 0.5) / FRAME) * 2.0 - cy
        row = bytearray()
        for px in range(FRAME):
            x = ((px + 0.5) / FRAME) * 2.0 - 1.0
            if math.hypot(x, y) > reach:
                row += TRANSPARENT
                continue
            wx = fbm(x * 1.4 + 2.0, y * 1.4 + t * 0.5, 3) - 0.5
            wy = fbm(x * 1.4 + 11.0, y * 1.4 - t * 0.4, 3) - 0.5
            qx = x + wx * wamp
            qy = y + wy * wamp

            def density(ax, ay):
                n = fbm(ax * 2.6 + 4.0, ay * 2.6 - t * 1.9, 6, 0.55)
                env = 0.0
                for cx, cyy, pr in puffs:
                    d = math.hypot(ax - cx, ay - cyy) / pr
                    e = 1.0 - d * d
                    if e > 0.0:
                        env += e * e
                return (env if env < 1.0 else 1.0 + (env - 1.0) * 0.2) * 0.9 + (n - 0.5) * 0.85

            dn = density(qx, qy)
            a = smooth((dn - thr) / 0.40)
            if a <= 0.0:
                row += TRANSPARENT
                continue
            lit = density(qx - 0.08, qy + 0.08)
            shade = clamp01(0.58 + (lit - dn) * 1.9)
            thick = clamp01((dn - thr) * 1.4)
            base = (36.0 + 60.0 * shade) * (1.0 - 0.18 * thick) + 8.0
            heat = clamp01(0.8 - t * 1.5) * clamp01(0.5 - qy) * 16.0 * clamp01(thick * 1.5) * shade
            rch = min(255, int(base * 1.02 + heat))
            g = min(255, int(base * 0.95 + heat * 0.30))
            b = min(255, int(base * 0.92 + heat * 0.05))
            m = a * life * edge_mask(px, py)
            row += bytes((rch, g, b, int(255 * m + 0.5)))
        rows.append(bytes(row))
    return rows


# ---------------------------------------------------------------------------------------------------------------
# Single textures


def glow_texture(seed):
    size = 256
    rows = []
    for py in range(size):
        y = ((py + 0.5) / size) * 2.0 - 1.0
        row = bytearray()
        for px in range(size):
            x = ((px + 0.5) / size) * 2.0 - 1.0
            r = math.hypot(x, y)
            falloff = (1.0 - smooth(r)) ** 1.6
            core = math.exp(-(r * r) * 38.0)
            halo = math.exp(-(r * r) * 7.0) * 0.55
            intensity = clamp01(core * 1.15 + halo * falloff)
            temp = clamp01(core * 1.05 + halo * 0.7)
            rch, g, b = fire(temp * 0.95 + 0.04)
            alpha = clamp01(falloff * (0.12 + 0.88 * clamp01(intensity * 1.25 + halo)))
            row += bytes((rch, g, b, int(255 * alpha + 0.5)))
        rows.append(bytes(row))
    return rows, size


def spark_texture(seed):
    nz = Noise(seed + 4)
    size = 256
    head = 0.30
    rows = []
    for py in range(size):
        y = (py + 0.5) / size
        row = bytearray()
        for px in range(size):
            x = ((px + 0.5) / size) * 2.0 - 1.0
            if y < head:
                s = (y / head) ** 0.8
                length = s
            else:
                s = 1.0 - (y - head) / (1.0 - head)
                length = s**1.05
            width = 0.012 + 0.065 * smooth(length) ** 1.1
            wob = (nz.noise(y * 9.0, 3.0) - 0.5) * 0.03 * (1.0 - length)
            d = abs(x - wob) / width
            body = math.exp(-d * d * 1.7) * length
            glow = math.exp(-(x * x) / 0.012) * length * 0.35
            hot = clamp01(body * 1.25 + glow)
            rch, g, b = fire(clamp01(body * 1.1 + 0.08 + (1.0 - (y - head) * 1.8 if y > head else 1.0) * 0.0))
            a = clamp01(body + glow) * (1.0 - smooth((abs(x) - 0.8) / 0.2))
            a *= smooth((y - 0.01) / 0.05) * smooth((0.995 - y) / 0.06)
            row += bytes((rch, g, b, int(255 * a + 0.5)))
        rows.append(bytes(row))
    return rows, size


def ring_texture(seed):
    nz = Noise(seed + 5)
    fbm = nz.fbm
    size = 512
    rows = []
    for py in range(size):
        y = ((py + 0.5) / size) * 2.0 - 1.0
        row = bytearray()
        for px in range(size):
            x = ((px + 0.5) / size) * 2.0 - 1.0
            r = math.hypot(x, y)
            if r > 0.985 or r < 0.25:
                row += TRANSPARENT
                continue
            ca, sa = x / r, y / r
            # angle-periodic noise: sample on a circle, radius shifts the pattern outward
            n1 = fbm(ca * 2.6 + 4.0, sa * 2.6 + r * 4.0, 4)
            n2 = fbm(ca * 6.5 + 20.0, sa * 6.5 - r * 7.0, 4)
            r0 = 0.66 + (n1 - 0.5) * 0.08
            width = 0.085 + 0.09 * n2
            dist = (r - r0) / width
            core = 1.0 - abs(dist) if abs(dist) < 1.0 else 0.0
            core = core**0.9
            # flame wisps thrown outwards
            out = clamp01((r - r0) / 0.26)
            wisp = clamp01((n2 - 0.30) * 2.4) * (1.0 - out) ** 1.3 * (0.7 if r > r0 else 0.0)
            inner = clamp01((r0 - r) / 0.25)
            haze = (1.0 - inner) ** 2.0 * 0.28 * (n1 + 0.2) * (1.0 if r < r0 else 0.0)
            v = clamp01(core + wisp * (1.0 - core) + haze)
            if v <= 0.002:
                row += TRANSPARENT
                continue
            temp = clamp01(core * 0.95 + wisp * 0.35 + haze * 0.3)
            rch, g, b = fire(temp)
            a = clamp01(v * 1.15) * (1.0 - smooth((r - 0.90) / 0.08)) * smooth((r - 0.25) / 0.10)
            row += bytes((rch, g, b, int(255 * a + 0.5)))
        rows.append(bytes(row))
    return rows, size


# ---- rune: stamped line segments and per-pixel rings

RUNE = 512


def _stamp_segment(core, glow, x0, y0, x1, y1, half):
    """Stamp an anti-aliased segment (pixel units) into the float buffers (max blend)."""
    pad = half * 5.0 + 2.0
    xa = max(0, int(min(x0, x1) - pad))
    xb = min(RUNE - 1, int(max(x0, x1) + pad))
    ya = max(0, int(min(y0, y1) - pad))
    yb = min(RUNE - 1, int(max(y0, y1) + pad))
    dx, dy = x1 - x0, y1 - y0
    ll = dx * dx + dy * dy
    for py in range(ya, yb + 1):
        base = py * RUNE
        for px in range(xa, xb + 1):
            cx, cy = px + 0.5 - x0, py + 0.5 - y0
            u = (cx * dx + cy * dy) / ll if ll > 0 else 0.0
            u = 0.0 if u < 0 else 1.0 if u > 1 else u
            ex, ey = cx - u * dx, cy - u * dy
            d = math.sqrt(ex * ex + ey * ey)
            c = clamp01(half + 0.7 - d)
            g = math.exp(-(d * d) / (half * half * 14.0 + 1.0)) * 0.55
            i = base + px
            if c > core[i]:
                core[i] = c
            if g > glow[i]:
                glow[i] = g


def _stamp_ring(core, glow, radius, half):
    cx = cy = RUNE / 2.0
    rpx = radius * RUNE / 2.0
    pad = half * 5.0 + 2.0
    lo = int(cx - rpx - pad)
    hi = int(cx + rpx + pad)
    for py in range(max(0, lo), min(RUNE - 1, hi) + 1):
        for px in range(max(0, lo), min(RUNE - 1, hi) + 1):
            d = abs(math.hypot(px + 0.5 - cx, py + 0.5 - cy) - rpx)
            if d > pad:
                continue
            c = clamp01(half + 0.7 - d)
            g = math.exp(-(d * d) / (half * half * 14.0 + 1.0)) * 0.55
            i = py * RUNE + px
            if c > core[i]:
                core[i] = c
            if g > glow[i]:
                glow[i] = g


def rune_texture(seed):
    rng = random.Random(seed * 31 + 99)
    core = [0.0] * (RUNE * RUNE)
    glow = [0.0] * (RUNE * RUNE)
    half_px = RUNE / 2.0

    def pt(radius, ang):
        return (half_px + math.cos(ang) * radius * half_px, half_px + math.sin(ang) * radius * half_px)

    def seg(a, b, w):
        _stamp_segment(core, glow, a[0], a[1], b[0], b[1], w)

    # rings
    for radius, w in ((0.955, 3.2), (0.915, 1.3), (0.835, 2.6), (0.585, 2.6), (0.545, 1.2), (0.30, 2.2), (0.265, 1.1), (0.075, 3.0)):
        _stamp_ring(core, glow, radius, w)

    # ticks between the outer rings: 96 ticks, every 4th longer, every 12th a triangle-ish wedge
    for i in range(96):
        ang = i / 96.0 * math.tau
        if i % 12 == 0:
            seg(pt(0.84, ang), pt(0.915, ang), 3.4)
        elif i % 4 == 0:
            seg(pt(0.86, ang), pt(0.905, ang), 2.0)
        else:
            seg(pt(0.88, ang), pt(0.905, ang), 1.1)

    # glyph band: 16 invented angular glyphs between r 0.60 and 0.82
    glyphs = 16
    pts = [(gx, gy) for gx in (-1, 0, 1) for gy in (-2, -1, 0, 1, 2)]
    for gi in range(glyphs):
        ang = (gi + 0.5) / glyphs * math.tau
        stem = rng.random() < 0.7
        strokes = []
        if stem:
            strokes.append(((0, -2), (0, 2)))
        count = rng.randint(2, 4)
        attempts = 0
        while len(strokes) < count + (1 if stem else 0) and attempts < 60:
            attempts += 1
            a = rng.choice(pts)
            b = rng.choice(pts)
            if a == b or (stem and a[0] == 0 and b[0] == 0):
                continue
            if (a, b) in strokes or (b, a) in strokes:
                continue
            if abs(a[0] - b[0]) + abs(a[1] - b[1]) < 2:
                continue
            strokes.append((a, b))
        cr = 0.71
        c = (math.cos(ang), math.sin(ang))
        tangent = (-c[1], c[0])
        sx = 0.033  # half-grid step across (tangent), in radius units
        sy = 0.050  # step along the radius
        for a, b in strokes:
            ends = []
            for g in (a, b):
                rr = cr + g[1] * sy * 0.98
                tt = g[0] * sx
                ends.append(
                    (
                        half_px + (c[0] * rr + tangent[0] * tt) * half_px,
                        half_px + (c[1] * rr + tangent[1] * tt) * half_px,
                    )
                )
            seg(ends[0], ends[1], 2.0)
        # small dot above some glyphs
        if rng.random() < 0.5:
            dpos = pt(cr + 0.1 * 0.0 + 2.55 * sy * 0.98, ang)
            seg(dpos, (dpos[0] + 0.01, dpos[1]), 2.0)

    # separators between glyphs
    for gi in range(glyphs):
        ang = gi / glyphs * math.tau
        seg(pt(0.605, ang), pt(0.83, ang), 1.2)

    # inner hexagram (two triangles) and a small triangle ring
    for rot in (math.pi / 2, math.pi / 2 + math.pi / 3):
        corners = [pt(0.52, rot + j * math.tau / 3) for j in range(3)]
        for j in range(3):
            seg(corners[j], corners[(j + 1) % 3], 2.4)
    for j in range(6):
        ang = math.pi / 2 + j * math.tau / 6
        seg(pt(0.30, ang), pt(0.40, ang), 1.6)
    for j in range(3):
        ang = math.pi / 2 + math.pi + j * math.tau / 3
        a = pt(0.255, ang)
        b = pt(0.255, ang + math.tau / 3)
        seg(a, b, 1.6)
    # inner angular marks
    for j in range(8):
        ang = j / 8.0 * math.tau + math.pi / 8
        seg(pt(0.10, ang), pt(0.19, ang), 1.4)
        seg(pt(0.19, ang), pt(0.19 + 0.0, ang + 0.0), 1.4)

    rows = []
    for py in range(RUNE):
        row = bytearray()
        yy = ((py + 0.5) / RUNE) * 2.0 - 1.0
        for px in range(RUNE):
            i = py * RUNE + px
            c = core[i]
            g = glow[i]
            v = clamp01(c + g * 0.8)
            if v <= 0.002:
                row += TRANSPARENT
                continue
            xx = ((px + 0.5) / RUNE) * 2.0 - 1.0
            fade = 1.0 - smooth((math.hypot(xx, yy) - 0.975) / 0.02)
            temp = clamp01(0.30 + c * 0.62 + g * 0.35)
            rch, gch, b = fire(temp)
            row += bytes((rch, gch, b, int(255 * clamp01(v * 1.05) * fade + 0.5)))
        rows.append(bytes(row))
    return rows, RUNE


# ---------------------------------------------------------------------------------------------------------------


def _frame_job(args):
    kind, seed, k = args
    maker = {"flame": flame_frame, "fireball": fireball_frame, "smoke": smoke_frame}[kind]
    return maker(seed, k)


def _single_job(args):
    kind, seed = args
    maker = {"glow": glow_texture, "spark": spark_texture, "ring": ring_texture, "rune": rune_texture}[kind]
    return maker(seed)


FLIPBOOKS = {
    "ember_flame_flipbook": "flame",
    "ember_fireball_flipbook": "fireball",
    "ember_smoke_flipbook": "smoke",
}
SINGLES = {"ember_glow": "glow", "ember_spark": "spark", "ember_ring": "ring", "ember_rune": "rune"}


def assemble(frames):
    rows = []
    for gy in range(GRID):
        for line in range(FRAME):
            rows.append(b"".join(frames[gy * GRID + gx][line] for gx in range(GRID)))
    return rows


def padding_check(name, rows):
    worst = FRAME
    for k in range(GRID * GRID):
        ox, oy = (k % GRID) * FRAME, (k // GRID) * FRAME
        minimum = FRAME
        for line in range(FRAME):
            row = rows[oy + line]
            for px in range(FRAME):
                if row[(ox + px) * 4 + 3] > 0:
                    d = min(px, line, FRAME - 1 - px, FRAME - 1 - line)
                    if d < minimum:
                        minimum = d
        worst = min(worst, minimum)
    print("%s: smallest distance of any non-transparent pixel to a frame edge: %d px" % (name, worst))
    return worst


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", default=os.path.join("assets", "textures", "fx"))
    parser.add_argument("--seed", type=int, default=7)
    parser.add_argument("--only", default=None, help="write only this file stem, e.g. ember_rune")
    parser.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) - 1))
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    with multiprocessing.Pool(args.jobs) as pool:
        for name, kind in FLIPBOOKS.items():
            if args.only and args.only != name:
                continue
            frames = pool.map(_frame_job, [(kind, args.seed, k) for k in range(GRID * GRID)], chunksize=1)
            rows = assemble(frames)
            path = os.path.join(args.out, name + ".png")
            with open(path, "wb") as handle:
                handle.write(png_bytes(FRAME * GRID, FRAME * GRID, rows))
            print("wrote", path, os.path.getsize(path), "bytes")
            padding_check(name, rows)
        singles = [(n, k) for n, k in SINGLES.items() if not args.only or args.only == n]
        results = pool.map(_single_job, [(k, args.seed) for _, k in singles], chunksize=1)
        for (name, _), (rows, size) in zip(singles, results):
            path = os.path.join(args.out, name + ".png")
            with open(path, "wb") as handle:
                handle.write(png_bytes(size, size, rows))
            print("wrote", path, os.path.getsize(path), "bytes")


if __name__ == "__main__":
    main()
