"""Procedural spell FX textures for the ember_lance spell (own work, Python standard library only).

Writes into assets/textures/fx/ (default):
  ember_flame_flipbook.png     1024x1024, 4x4 frames of 256 px: licking flame tongue, breaking up (base at the frame bottom)
  ember_fireball_flipbook.png  1024x1024, 4x4 frames: explosion fireball expanding, tearing into dark red remnants
  ember_smoke_flipbook.png     1024x1024, 4x4 frames: billowing dark smoke with soft shading, dissipating
  ember_glow.png              256: soft radial glow with a hot core
  ember_spark.png             256: thin tapered spark streak, vertical (head up, tail down)
  ember_ring.png              512: turbulent fiery shockwave ring
  ember_rune.png              512: original magic circle, rings, ticks and invented angular glyphs

Second group (--group spell): tintable white/grey textures with alpha, prefix spell_ (arc/frost/wisp/splash flipbooks,
shard, leaf, petal, droplet, crescent, star, glow, spark, ring, vine, bark, four runes); see the spell section below.

Run:  py -I tools/gen/fx_spell_textures.py [--group ember|spell|all] [--out DIR] [--seed 7] [--only NAME] [--jobs N]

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


def _ember_rune_design(seed, ring, seg):
    """The ember rune drawing. ring(radius, half) and seg(a, b, half) stamp onto whichever canvas the caller owns."""
    rng = random.Random(seed * 31 + 99)
    half_px = RUNE / 2.0

    def pt(radius, ang):
        return (half_px + math.cos(ang) * radius * half_px, half_px + math.sin(ang) * radius * half_px)

    # rings
    for radius, w in ((0.955, 3.2), (0.915, 1.3), (0.835, 2.6), (0.585, 2.6), (0.545, 1.2), (0.30, 2.2), (0.265, 1.1), (0.075, 3.0)):
        ring(radius, w)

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


def rune_texture(seed):
    core = [0.0] * (RUNE * RUNE)
    glow = [0.0] * (RUNE * RUNE)
    _ember_rune_design(
        seed,
        lambda radius, w: _stamp_ring(core, glow, radius, w),
        lambda a, b, w: _stamp_segment(core, glow, a[0], a[1], b[0], b[1], w),
    )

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
# Group "spell": tintable textures (white / light grey with alpha, so a Color3 tint gives the element colour)

WHITE_EDGE = 232
TRANSPARENT_W = bytes((WHITE_EDGE, WHITE_EDGE, WHITE_EDGE, 0))


def grey(v, a):
    g = int(255 * clamp01(v) + 0.5)
    return bytes((g, g, g, int(255 * clamp01(a) + 0.5)))


class Canvas:
    """Max-blended float layers: core (bright lines), fill (translucent body), glow (soft halo)."""

    def __init__(self, n):
        self.n = n
        self.core = [0.0] * (n * n)
        self.fill = [0.0] * (n * n)
        self.glow = [0.0] * (n * n)

    def seg(self, x0, y0, x1, y1, h0, h1=None, glow=0.5, val=1.0, body=0.0):
        if h1 is None:
            h1 = h0
        hm = max(h0, h1)
        gs = hm * 1.6 + 1.4
        pad = hm + gs * 3.0 + 1.0 if glow > 0 else hm + 2.0
        n = self.n
        xa = max(0, int(min(x0, x1) - pad))
        xb = min(n - 1, int(max(x0, x1) + pad))
        ya = max(0, int(min(y0, y1) - pad))
        yb = min(n - 1, int(max(y0, y1) + pad))
        dx, dy = x1 - x0, y1 - y0
        ll = dx * dx + dy * dy
        core, fill, gl = self.core, self.fill, self.glow
        inv = 1.0 / (2.0 * gs * gs)
        for py in range(ya, yb + 1):
            base = py * n
            cy = py + 0.5 - y0
            for px in range(xa, xb + 1):
                cx = px + 0.5 - x0
                u = (cx * dx + cy * dy) / ll if ll > 0 else 0.0
                u = 0.0 if u < 0 else 1.0 if u > 1 else u
                ex = cx - u * dx
                ey = cy - u * dy
                d = math.sqrt(ex * ex + ey * ey)
                h = h0 + (h1 - h0) * u
                i = base + px
                if body > 0:
                    f = body * clamp01(h + 0.7 - d) * val
                    if f > fill[i]:
                        fill[i] = f
                    c = clamp01(1.1 - abs(d - h)) * val * 0.9
                else:
                    c = clamp01(h + 0.7 - d) * val
                if c > core[i]:
                    core[i] = c
                if glow > 0:
                    dd = d - h if d > h else 0.0
                    g = glow * val * math.exp(-dd * dd * inv)
                    if g > gl[i]:
                        gl[i] = g

    def poly(self, pts, h0, h1=None, **kw):
        if h1 is None:
            h1 = h0
        m = len(pts) - 1
        for i in range(m):
            self.seg(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], h0 + (h1 - h0) * i / m, h0 + (h1 - h0) * (i + 1) / m, **kw)

    def disc(self, cx, cy, r, body=0.5, rim=0.95, val=1.0, glow=0.0):
        n = self.n
        pad = r + 3.0 + (r * 2.0 if glow > 0 else 0.0)
        hx, hy = cx - 0.36 * r, cy - 0.40 * r
        hs = 0.30 * r + 0.5
        for py in range(max(0, int(cy - pad)), min(n - 1, int(cy + pad)) + 1):
            for px in range(max(0, int(cx - pad)), min(n - 1, int(cx + pad)) + 1):
                d = math.hypot(px + 0.5 - cx, py + 0.5 - cy)
                inside = clamp01(r + 0.6 - d)
                i = py * n + px
                f = body * inside * val
                if f > self.fill[i]:
                    self.fill[i] = f
                c = clamp01(1.0 - abs(d - (r - 0.6)) / 1.1) * rim * val
                hd = math.hypot(px + 0.5 - hx, py + 0.5 - hy) / hs
                c = max(c, math.exp(-hd * hd * 2.0) * val * inside * 0.95)
                if c > self.core[i]:
                    self.core[i] = c
                if glow > 0 and d > r:
                    g = glow * val * math.exp(-((d - r) / (r * 0.8 + 1)) ** 2)
                    if g > self.glow[i]:
                        self.glow[i] = g

    def ring(self, cx, cy, rad, half, a0=None, a1=None, glow=0.5, val=1.0):
        n = self.n
        gs = half * 1.6 + 1.4
        pad = half + gs * 3.0 + 1.0 if glow > 0 else half + 2.0
        inv = 1.0 / (2.0 * gs * gs)
        span = None if a0 is None else (a1 - a0) % math.tau
        for py in range(max(0, int(cy - rad - pad)), min(n - 1, int(cy + rad + pad)) + 1):
            for px in range(max(0, int(cx - rad - pad)), min(n - 1, int(cx + rad + pad)) + 1):
                dxp, dyp = px + 0.5 - cx, py + 0.5 - cy
                d = abs(math.hypot(dxp, dyp) - rad)
                if d > pad:
                    continue
                if span is not None and (math.atan2(dyp, dxp) - a0) % math.tau > span:
                    continue
                i = py * n + px
                c = clamp01(half + 0.7 - d) * val
                if c > self.core[i]:
                    self.core[i] = c
                if glow > 0:
                    dd = d - half if d > half else 0.0
                    g = glow * val * math.exp(-dd * dd * inv)
                    if g > self.glow[i]:
                        self.glow[i] = g

    def rows(self, edge=False, life=1.0, circ=False):
        n = self.n
        out = []
        core, fill, glow = self.core, self.fill, self.glow
        for py in range(n):
            row = bytearray()
            yy = ((py + 0.5) / n) * 2.0 - 1.0
            for px in range(n):
                i = py * n + px
                c, f, g = core[i], fill[i], glow[i]
                a = 1.0 - (1.0 - c) * (1.0 - f) * (1.0 - g * 0.85)
                if a < 0.004:
                    row += TRANSPARENT_W
                    continue
                v = (c + f * 0.70 + g * 0.88) / (c + f + g)
                if edge:
                    a *= edge_mask(px, py, n)
                if circ:
                    xx = ((px + 0.5) / n) * 2.0 - 1.0
                    a *= 1.0 - smooth((math.hypot(xx, yy) - 0.975) / 0.02)
                row += grey(v, a * life)
            out.append(bytes(row))
        return out


class Layer:
    """Painter-order layer for faceted crystals (premultiplied value + alpha)."""

    def __init__(self, n):
        self.n = n
        self.p = [0.0] * (n * n)
        self.al = [0.0] * (n * n)

    def shard(self, cx, cy, ang, length, width, sym=False, fade=1.0, tipcut=0.3):
        ax, ay = math.sin(ang), -math.cos(ang)
        qx, qy = -ay, ax
        hw = width / 2.0
        n = self.n
        mx = cx if sym else cx + ax * length / 2.0
        my = cy if sym else cy + ay * length / 2.0
        rad = length / 2.0 + hw + 3.0
        off = length / 2.0 if sym else 0.0
        for py in range(max(0, int(my - rad)), min(n - 1, int(my + rad)) + 1):
            for px in range(max(0, int(mx - rad)), min(n - 1, int(mx + rad)) + 1):
                dxp, dyp = px + 0.5 - cx, py + 0.5 - cy
                u = (dxp * ax + dyp * ay + off) / length
                if u < -0.02 or u > 1.02:
                    continue
                uu = 0.0 if u < 0 else 1.0 if u > 1 else u
                if sym:
                    pw = min(1.0, uu / 0.3, (1.0 - uu) / 0.3)
                else:
                    pw = min(1.0, (1.0 - uu) / tipcut) * (0.6 + 0.4 * min(1.0, uu / 0.15))
                if pw <= 0.0:
                    continue
                v = (dxp * qx + dyp * qy) / hw
                e = (pw - abs(v)) * hw
                aa = clamp01(e + 0.5)
                if aa <= 0.0:
                    continue
                av = abs(v) / pw
                if av < 0.34:
                    s = 0.70 + 0.10 * (1.0 - av / 0.34)
                    al = 0.58
                elif v < 0:
                    s = 0.93 - 0.12 * av
                    al = 0.74
                else:
                    s = 0.50 - 0.10 * av
                    al = 0.70
                if abs(av - 0.34) < 0.04:
                    s += 0.28
                    al += 0.15
                tl = (1.0 - uu) - tipcut
                if (not sym and abs(tl) < 0.015) or (sym and (abs(uu - 0.3) < 0.015 or abs((1 - uu) - 0.3) < 0.015)):
                    s += 0.22
                s += 0.07 * math.sin(u * length * 0.09 + av * 3.0)
                if e < 1.5:
                    rim = 1.0 - e / 1.5
                    s += 0.38 * rim
                    al += 0.35 * rim
                a_s = clamp01(al) * aa * fade
                i = py * self.n + px
                self.p[i] = clamp01(s) * a_s + self.p[i] * (1.0 - a_s)
                self.al[i] = a_s + self.al[i] * (1.0 - a_s)

    def rows(self, edge=False, life=1.0):
        n = self.n
        out = []
        for py in range(n):
            row = bytearray()
            for px in range(n):
                i = py * n + px
                a = self.al[i]
                if a < 0.004:
                    row += TRANSPARENT_W
                    continue
                v = self.p[i] / a
                if edge:
                    a *= edge_mask(px, py, n)
                row += grey(v, a * life)
            out.append(bytes(row))
        return out


def analytic(size, fn):
    rows = []
    for py in range(size):
        y = ((py + 0.5) / size) * 2.0 - 1.0
        row = bytearray()
        for px in range(size):
            x = ((px + 0.5) / size) * 2.0 - 1.0
            r = fn(x, y)
            if r is None or r[1] <= 0.002:
                row += TRANSPARENT_W
            else:
                row += grey(r[0], r[1])
        rows.append(bytes(row))
    return rows, size


# ---- flipbooks


def _bolt_points(rng, p0, p1, disp, levels):
    pts = [p0, p1]
    for _ in range(levels):
        new = [pts[0]]
        for a, b in zip(pts, pts[1:]):
            dx, dy = b[0] - a[0], b[1] - a[1]
            ln = math.hypot(dx, dy) or 1.0
            off = (rng.random() * 2.0 - 1.0) * disp
            new.append(((a[0] + b[0]) / 2.0 - dy / ln * off, (a[1] + b[1]) / 2.0 + dx / ln * off))
            new.append(b)
        pts = new
        disp *= 0.55
    return [(min(max(x, 16.0), 240.0), min(max(y, 16.0), 240.0)) for x, y in pts]


def arc_frame(seed, k):
    rng = random.Random(seed * 101 + k * 17 + 5)
    cv = Canvas(FRAME)
    grow = min(1.0, (k + 1) / 4.0)
    life = 1.0 if k < 9 else 1.0 - 0.95 * smooth((k - 8) / 8.0)
    flick = 0.8 + 0.2 * rng.random()
    angle = rng.uniform(-0.5, 0.5)
    p0 = (128 + rng.uniform(-24, 24), 26.0)
    p1 = (p0[0] + math.sin(angle) * 120, 230.0)
    pts = _bolt_points(rng, p0, p1, 36, 5)
    cut = int(len(pts) * grow)
    pts = pts[: max(2, cut)]
    cv.poly(pts, 1.9, 1.1, glow=0.6, val=flick)
    for _ in range(6):
        i = rng.randint(max(1, len(pts) // 12), len(pts) - 2) if len(pts) > 6 else 1
        a, b = pts[i], pts[min(i + 4, len(pts) - 1)]
        base = math.atan2(b[1] - a[1], b[0] - a[0])
        ang = base + rng.choice((-1, 1)) * rng.uniform(0.45, 1.0)
        ln = rng.uniform(34, 80) * (0.5 + 0.5 * grow)
        e = (a[0] + math.cos(ang) * ln, a[1] + math.sin(ang) * ln)
        br = _bolt_points(rng, a, e, 13, 4)
        cv.poly(br, 1.2, 0.45, glow=0.45, val=0.85 * flick)
        if rng.random() < 0.6:
            j = rng.randint(len(br) // 3, len(br) - 2)
            a2 = br[j]
            ang2 = ang + rng.choice((-1, 1)) * rng.uniform(0.5, 0.9)
            ln2 = rng.uniform(16, 32)
            br2 = _bolt_points(rng, a2, (a2[0] + math.cos(ang2) * ln2, a2[1] + math.sin(ang2) * ln2), 6, 3)
            cv.poly(br2, 0.8, 0.3, glow=0.35, val=0.7 * flick)
    cv.disc(pts[0][0], pts[0][1], 4.5, body=0.4, rim=0.6, glow=0.5)
    return cv.rows(edge=True, life=life)


def _frost_setup(seed):
    rng = random.Random(seed * 53 + 11)
    shards = []
    for i in range(9):
        ang = -1.35 + 2.7 * i / 8.0 + rng.uniform(-0.12, 0.12)
        mid = 1.0 - abs(ang) / 1.6
        shards.append((ang, 62 + 95 * mid * rng.uniform(0.75, 1.0), rng.uniform(15, 25), rng.uniform(0.0, 0.35)))
    return rng, shards


def frost_frame(seed, k):
    rng, shards = _frost_setup(seed)
    ly = Layer(FRAME)
    ox, oy = 128.0, 226.0
    if k <= 9:
        tg = (k + 1.6) / 10.6
        order = sorted(range(len(shards)), key=lambda i: -abs(shards[i][0]))
        for i in order:
            ang, ln, wd, ts = shards[i]
            g = smooth((tg - ts) / 0.6)
            if g <= 0.02:
                continue
            ly.shard(ox + (i - 4) * 4.0, oy, ang, ln * g, wd * (0.45 + 0.55 * g), tipcut=0.3)
        for i in range(7):
            gx = ox + (i - 3) * 20.0
            g = smooth((tg - 0.1 * i / 7.0 - 0.1) / 0.5)
            if g > 0.02:
                ly.shard(gx, oy + 4, (i - 3) * 0.55, 26 * g, 8, tipcut=0.4)
    else:
        s = (k - 9) / 6.0
        fade = 1.0 - smooth((s - 0.35) / 0.65)
        for i, (ang, ln, wd, _) in enumerate(shards):
            ax, ay = math.sin(ang), -math.cos(ang)
            for j in range(3):
                cj = (j + 0.5) / 3.0
                bx, by = ox + (i - 4) * 4.0 + ax * ln * cj, oy + ay * ln * cj
                dxo, dyo = bx - ox, by - oy
                dl = math.hypot(dxo, dyo) or 1.0
                sp = (34 + 46 * rng.random()) * s
                px_ = bx + dxo / dl * sp + (rng.random() - 0.5) * 24 * s
                py_ = by + dyo / dl * sp * 0.8 + 52 * s * s
                ly.shard(px_, py_, ang + (rng.random() - 0.5) * 2.6 * s, ln / 3.0 * (1.0 - 0.45 * s), wd * 0.8 * (1.0 - 0.3 * s), sym=True, fade=fade)
        for c in range(16):
            a = rng.uniform(0, math.tau)
            sp = (50 + 70 * rng.random()) * s
            ly.shard(ox + math.cos(a) * sp * 0.8, oy - 70 + math.sin(a) * sp * 0.9 + 40 * s * s, a, rng.uniform(8, 17) * (1 - 0.3 * s), 5, sym=True, fade=fade)
    return ly.rows(edge=True)


def wisp_frame(seed, k):
    nz = Noise(seed + 6)
    fbm = nz.fbm
    t = k / 15.0
    cx, cy = 0.0, -0.18 + 0.30 * t
    rad = 0.38 + 0.38 * smooth(t * 1.6)
    thr = 0.03 + 0.20 * smooth((t - 0.2) / 0.8)
    life = 1.0 - 0.95 * smooth((t - 0.58) / 0.42)
    twist = 2.6 + 2.0 * t
    rows = []
    for py in range(FRAME):
        y = 1.0 - ((py + 0.5) / FRAME) * 2.0
        row = bytearray()
        for px in range(FRAME):
            x = ((px + 0.5) / FRAME) * 2.0 - 1.0
            dx, dy = x - cx, y - cy
            r0 = math.hypot(dx, dy)
            if r0 > rad * 1.5:
                row += TRANSPARENT_W
                continue
            ang = twist * (1.0 - min(1.0, r0 / (rad * 1.4))) ** 1.5 + t * 2.0
            ca, sa = math.cos(ang), math.sin(ang)
            qx, qy = dx * ca - dy * sa, dx * sa + dy * ca
            wx = fbm(qx * 1.6 + 3.0, qy * 1.6 - t * 0.8, 3) - 0.5
            wy = fbm(qx * 1.6 + 13.0, qy * 1.6 + t * 0.6, 3) - 0.5
            qx += wx * 0.55
            qy += wy * 0.55
            env = 1.0 - (math.hypot(qx, qy) / rad) ** 2
            if env <= 0.0:
                row += TRANSPARENT_W
                continue
            n1 = fbm(qx * 2.8 + 5.0, qy * 2.8 - t * 1.2, 5, 0.55)
            n2 = fbm(qx * 6.0 + 21.0, qy * 6.0 + t * 1.6, 4, 0.55)
            f1 = math.exp(-(((n1 - 0.5) / 0.05) ** 2))
            f2 = math.exp(-(((n2 - 0.5) / 0.045) ** 2))
            haze = fbm(qx * 1.8 + 9.0, qy * 1.8, 3)
            dens = (0.22 * haze + 0.95 * f1 + 0.55 * f2) * (env**0.7)
            a = smooth((dens - thr) / 0.45)
            if a <= 0.0:
                row += TRANSPARENT_W
                continue
            v = 0.42 + 0.38 * f1 + 0.25 * f2 + 0.12 * (haze - 0.5)
            row += grey(v, a * life * edge_mask(px, py))
        rows.append(bytes(row))
    return rows


def splash_frame(seed, k):
    rng = random.Random(seed * 211 + 3)
    cv = Canvas(FRAME)
    t = k / 15.0
    cx, by = 128.0, 196.0
    life = 1.0 - smooth((t - 0.72) / 0.28)
    rr = 16 + 92 * (1.0 - (1.0 - min(1.0, t * 1.15)) ** 2)
    for ring_i, (scale, val) in enumerate(((1.0, 0.95), (0.62, 0.7), (0.36, 0.5))):
        if ring_i and t < 0.12 * ring_i:
            continue
        rad = rr * scale
        fv = val * (1.0 - smooth((t - 0.45) / 0.55))
        pts = [(cx + math.cos(a) * rad, by + math.sin(a) * rad * 0.27) for a in [i * math.tau / 56 for i in range(57)]]
        cv.poly(pts, 2.0 - ring_i * 0.4, 1.0, glow=0.35, val=fv)
    if t < 0.5:
        s = t / 0.5
        h = 20 + 150 * (1.0 - (1.0 - min(1.0, s * 1.4)) ** 2)
        wd = 12 + 8 * s
        pts = []
        for i in range(9):
            f = i / 8.0
            pts.append((cx + math.sin(f * 3.0 + s * 4.0) * 5.0 * f, by - h * f))
        for i in range(8):
            f = i / 8.0
            cv.seg(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], wd * (1 - f) ** 0.7 + 1.5, wd * (1 - f - 0.125) ** 0.7 + 1.5 if f < 0.87 else 1.5, glow=0.2, body=0.5, val=1.0 - 0.7 * smooth((s - 0.5) / 0.5))
    jets = 13
    for j in range(jets):
        phi = j * math.tau / jets + rng.uniform(-0.12, 0.12)
        vu = rng.uniform(190, 250)
        vh = rng.uniform(110, 160)
        r0 = 10 + 20 * rng.random()
        back = math.sin(phi) < 0
        bx0 = cx + math.cos(phi) * r0
        by0 = by + math.sin(phi) * r0 * 0.27
        s = max(0.0, (t - 0.04) * 1.55)
        if s <= 0:
            continue

        def pos(tau):
            return (bx0 + math.cos(phi) * vh * tau * 0.48, by0 - (vu * tau - 125 * tau * tau))

        tail = max(0.0, s - 0.30)
        val = (0.55 if back else 1.0) * life
        if tail < 0.62:
            pts = [pos(tail + (s - tail) * i / 7.0) for i in range(8)]
            cv.poly(pts, 0.8, 4.2 * (1.0 - 0.3 * s), glow=0.3, val=val * 0.9, body=0.0)
        hx, hy = pos(s)
        rd = (4.0 + rng.random() * 3.0) * (1.0 - 0.45 * clamp01((s - 0.5) / 0.8))
        cv.disc(hx, hy, rd, body=0.55, rim=0.95, val=val)
        for q in range(2):
            ts = max(0.0, s - 0.14 * (q + 1) - rng.random() * 0.06)
            qx, qy = pos(ts)
            cv.disc(qx + rng.uniform(-5, 5), qy + rng.uniform(-3, 3), 1.8 + rng.random() * 1.3, body=0.5, rim=0.9, val=val * 0.85)
    for _ in range(18):
        a = rng.uniform(0, math.tau)
        sp = rng.uniform(0.3, 1.0)
        s = max(0.0, (t - 0.1 - rng.random() * 0.15) * 1.7)
        if s <= 0:
            continue
        x = cx + math.cos(a) * 90 * sp * s
        y = by - (130 * sp * s - 150 * s * s) * (0.8 + 0.3 * math.sin(a))
        cv.disc(x, y, 1.6 + rng.random() * 1.6, body=0.5, rim=0.9, val=life)
    return cv.rows(edge=True)


# ---- singles


def shard_texture(seed):
    ly = Layer(256)
    ly.shard(150, 116, 0.10, 56, 18, sym=True)
    ly.shard(118, 238, 0.07, 210, 46, tipcut=0.34)
    ly.shard(160, 230, 0.32, 96, 26, tipcut=0.38)
    return ly.rows(edge=False), 256


def leaf_texture(seed):
    def fn(x, y):
        u = (0.94 - y) / 1.88
        if u < -0.02 or u > 1.02:
            return None
        uu = clamp01(u)
        xx = x - 0.13 * math.sin(uu * math.pi) - 0.12 * (uu - 0.4)
        w = 0.50 * math.sin(math.pi * uu**0.75) ** 0.9
        w *= 1.0 + 0.045 * math.sin(uu * 52.0) * (1.0 if uu > 0.12 else 0.0)
        stem = 0.026 * (1.0 - uu / 0.14) if uu < 0.14 else 0.0
        w = max(w, stem)
        e = w - abs(xx)
        aa = clamp01(e * 128.0 + 0.5)
        if aa <= 0:
            return None
        v = 0.56 + 0.12 * uu + (0.07 if xx < 0 else -0.03)
        if abs(xx) < 0.013 * (1.0 - 0.5 * uu) + 0.004:
            v = 1.0
        ph = uu * 9.0 - abs(xx) * 4.4
        dist = min(ph - math.floor(ph), math.floor(ph) + 1 - ph)
        if uu > 0.12 and abs(xx) < w * 0.9:
            v += 0.34 * clamp01(1.0 - dist / 0.08) * (1.0 - abs(xx) / (w + 1e-4) * 0.4)
        if e < 0.03:
            v += 0.22
        return v, aa * 0.96

    return analytic(256, fn)


def petal_texture(seed):
    nz = Noise(seed + 40)

    def fn(x, y):
        u = (0.94 - y) / 1.88
        if u < 0.0 or u > 1.0:
            return None
        xx = x - 0.07 * math.sin(u * math.pi * 1.2)
        w = 0.60 * math.sin(math.pi * u**0.62) ** 0.85
        if u > 0.9:
            w -= 0.0
        e = w - abs(xx)
        if u > 0.9:
            notch = 0.16 * (u - 0.9) / 0.1
            e = min(e, abs(xx) - notch + 0.05) if abs(xx) < notch + 0.05 else e
        aa = clamp01(e * 128.0 + 0.5)
        if aa <= 0:
            return None
        ang = math.atan2(xx, 1.2 - y)
        stri = 0.5 + 0.5 * math.sin(ang * 26.0 + nz.noise(u * 6.0, xx * 4.0) * 3.0)
        v = 0.50 + 0.28 * u + 0.12 * stri - 0.08 * (1.0 if abs(xx) < 0.012 else 0.0)
        if e < 0.03:
            v += 0.28
        return v, aa * (0.80 + 0.14 * u)

    return analytic(256, fn)


def droplet_texture(seed):
    tip, ccy, rr = -0.86, 0.22, 0.52
    dist = ccy - tip
    sa = rr / dist
    ca = math.sqrt(1.0 - sa * sa)
    ta = sa / ca
    yt = ccy - rr * sa

    def fn(x, y):
        if y < tip:
            return None
        if y < yt:
            e = ((y - tip) * ta - abs(x)) * ca
        else:
            e = rr - math.hypot(x, y - ccy)
        aa = clamp01(e * 128.0 + 0.5)
        if aa <= 0:
            return None
        rim = math.exp(-((max(e, 0.0) / 0.035) ** 2))
        cau = math.exp(-(((math.hypot(x - 0.10, y - ccy - 0.30)) - 0.17) / 0.06) ** 2) * (1.0 if y > ccy else 0.0)
        hl = math.exp(-((x + 0.20) ** 2 + (y - ccy + 0.12) ** 2) / 0.0035)
        hl2 = math.exp(-((x + 0.06) ** 2 / 0.0008 + (y - ccy + 0.30) ** 2 / 0.004)) * 0.6
        v = 0.40 + 0.50 * rim + 0.38 * cau + hl + hl2
        a = aa * clamp01(0.42 + 0.58 * rim + 0.4 * cau + hl + hl2)
        return v, a

    return analytic(256, fn)


def crescent_texture(seed):
    c1, r1, c2, r2 = 0.10, 0.80, 0.31, 0.78

    def fn(x, y):
        d1 = math.hypot(x, y - c1)
        d2 = math.hypot(x, y - c2)
        e = min(r1 - d1, d2 - r2)
        aa = clamp01(e * 128.0 + 0.5)
        glow = 0.0
        if e < 0:
            glow = 0.35 * math.exp(-((e / 0.045) ** 2))
        a = max(aa, glow)
        if a <= 0.002:
            return None
        w = (r1 - d1) + (d2 - r2)
        t = clamp01((r1 - d1) / w) if w > 1e-5 else 0.5
        v = 0.55 + 0.30 * math.sin(math.pi * t) + 0.45 * clamp01(1.0 - (r1 - d1) / 0.035)
        v += 0.15 * clamp01(1.0 - (d2 - r2) / 0.03)
        if aa < 0.01:
            v = 0.85
        return v, a

    return analytic(256, fn)


def star_texture(seed):
    def fn(x, y):
        ax, ay = abs(x), abs(y)
        r2 = x * x + y * y
        h = max(0.0, 1.0 - ax) ** 2.6 * math.exp(-((ay / (0.010 + 0.034 * (1 - ax) ** 1.5)) ** 2))
        vt = max(0.0, 1.0 - ay) ** 2.6 * math.exp(-((ax / (0.010 + 0.034 * (1 - ay) ** 1.5)) ** 2))
        ur, vr = (x + y) * 0.7071, (x - y) * 0.7071
        d1 = 0.5 * max(0.0, 1.0 - abs(ur) / 0.62) ** 2.4 * math.exp(-((vr / (0.008 + 0.022 * max(0.0, 1 - abs(ur) / 0.62))) ** 2))
        d2 = 0.5 * max(0.0, 1.0 - abs(vr) / 0.62) ** 2.4 * math.exp(-((ur / (0.008 + 0.022 * max(0.0, 1 - abs(vr) / 0.62))) ** 2))
        core = math.exp(-r2 / 0.0030)
        halo = 0.34 * math.exp(-r2 / 0.028)
        s = h + vt + d1 + d2 + core + halo
        a = clamp01(s * 1.05) * (1.0 - smooth((max(ax, ay) - 0.94) / 0.05))
        return clamp01(0.55 + 0.45 * s), a

    return analytic(256, fn)


def glow_w_texture(seed):
    def fn(x, y):
        r2 = x * x + y * y
        if r2 >= 1.0:
            return None
        g = (math.exp(-r2 * 5.5) - math.exp(-5.5)) / (1.0 - math.exp(-5.5))
        core = math.exp(-r2 * 36.0)
        return 0.62 + 0.38 * clamp01(core * 1.2 + g * 0.3), clamp01(g * (0.75 + 0.25 * core) + core * 0.4)

    return analytic(256, fn)


def spark_w_texture(seed):
    nz = Noise(seed + 41)
    head = 0.30

    def fn(x, y01):
        y = (y01 + 1.0) / 2.0
        if y < head:
            length = (y / head) ** 0.8
        else:
            length = (1.0 - (y - head) / (1.0 - head)) ** 1.05
        width = 0.012 + 0.065 * smooth(length) ** 1.1
        wob = (nz.noise(y * 9.0, 3.0) - 0.5) * 0.03 * (1.0 - length)
        d = abs(x - wob) / width
        body = math.exp(-d * d * 1.7) * length
        glow = math.exp(-(x * x) / 0.012) * length * 0.35
        fl = 0.0
        for fx, fy, fr in ((0.14, 0.52, 0.016), (-0.11, 0.66, 0.012), (0.07, 0.40, 0.010)):
            fl = max(fl, math.exp(-(((x - fx) ** 2) / (fr * 0.5) + ((y - fy) ** 2) / (fr * 6.0))) * 0.9)
        s = body + glow + fl
        a = clamp01(s) * (1.0 - smooth((abs(x) - 0.8) / 0.2)) * smooth((y - 0.01) / 0.05) * smooth((0.995 - y) / 0.06)
        return clamp01(0.5 + 0.55 * (body + fl)), a

    return analytic(256, fn)


def ring_w_texture(seed):
    fbm = Noise(seed + 42).fbm

    def fn(x, y):
        r = math.hypot(x, y)
        if r > 0.985 or r < 0.2:
            return None
        ca, sa = x / r, y / r
        n1 = fbm(ca * 2.4 + 4.0, sa * 2.4 + r * 2.0, 4)
        r0 = 0.70 + (n1 - 0.5) * 0.08
        d = r - r0
        front = math.exp(-((d / (0.030 if d > 0 else 0.050)) ** 2))
        ns = fbm(ca * 9.0 + 30.0, sa * 9.0 + r * 1.2, 4)
        stk = clamp01((ns - 0.38) * 2.6)
        trail = stk * (clamp01(1.0 + d / 0.44) ** 1.7) * 0.85 if d < 0 else 0.0
        lash = stk * math.exp(-d / 0.07) * 0.55 * (1.0 - smooth((r - 0.90) / 0.07)) if d >= 0 else 0.0
        haze = 0.22 * (1.0 - clamp01(-d / 0.5)) * (n1 + 0.2) if d < 0 else 0.0
        v = clamp01(front + trail + lash + haze)
        if v <= 0.002:
            return None
        a = clamp01(v * 1.1) * (1.0 - smooth((r - 0.93) / 0.05)) * smooth((r - 0.2) / 0.08)
        return 0.58 + 0.42 * clamp01(front * 1.1 + trail * 0.5), a

    return analytic(256 * 2, fn)


def vine_texture(seed):
    nz = Noise(seed + 43)
    n = 256
    cv = Canvas(n)
    for m in range(8):
        xt = 16 + 32 * m
        side = 1 if m % 2 == 0 else -1
        yc = 128 + side * 16
        cv.seg(xt - 4, yc - side * 2, xt + 15 + 4 * (m % 3), yc + side * (34 + 6 * (m % 2)), 5.0, 0.3, glow=0.0, val=1.0)
    thorn = cv.core

    def fn(x, y):
        return None

    rows = []
    for py in range(n):
        row = bytearray()
        for px in range(n):
            phi = math.tau * 2.0 * (px + 0.5) / n
            best = []
            for s in (1, -1):
                yc = 128 + 16 * math.sin(phi) * s
                z = math.cos(phi) * s
                hw = 9.0 + 1.8 * z
                dd = (py + 0.5 - yc) / hw
                if abs(dd) < 1.0:
                    aa = clamp01((1.0 - abs(dd)) * hw + 0.5)
                    lit = 0.45 + 0.28 * math.sqrt(1.0 - dd * dd) - 0.16 * dd
                    wx_ = (px + 0.5) / n
                    ux = wx_ * 12.0
                    tex = 0.80 + 0.40 * ((1.0 - wx_) * nz.noise(ux + s * 7.0, py * 0.55) + wx_ * nz.noise(ux - 12.0 + s * 7.0, py * 0.55))
                    knot = 0.08 * math.sin((px / n) * math.tau * 9.0 + s)
                    v = (lit + knot) * tex * (0.78 + 0.22 * smooth((z + 0.3) / 0.6))
                    best.append((z, v, aa))
            best.sort(reverse=True)
            a = 0.0
            pv = 0.0
            for z, v, aa in best:
                pv += v * aa * (1.0 - a)
                a += aa * (1.0 - a)
            tc = thorn[py * n + px]
            if tc > a:
                pv = pv * (a / tc) if tc > 0 else pv
                pv += 0.80 * (tc - a)
                a = tc
            if a < 0.004:
                row += TRANSPARENT_W
            else:
                row += grey(pv / a + 0.1 * clamp01(tc), a)
        rows.append(bytes(row))
    return rows, n


def bark_texture(seed):
    fbm = Noise(seed + 44).fbm
    ca, sa = math.cos(0.14), math.sin(0.14)

    def fn(x, y):
        xr, yr = x * ca - y * sa, x * sa + y * ca
        e = min(0.52 - abs(xr), 0.84 - abs(yr)) + (fbm(x * 2.6 + 2.0, y * 2.6, 3) - 0.5) * 0.30 + (fbm(xr * 5.0, yr * 5.0 + 9.0, 3) - 0.5) * 0.10
        aa = clamp01(e * 128.0 + 0.5)
        if aa <= 0:
            return None
        r = (1.0 - abs(2.0 * fbm(xr * 8.0 + 3.0, yr * 0.9, 4) - 1.0)) ** 1.5
        n = fbm(xr * 6.0, yr * 0.8 + 4.0, 5, 0.55)
        v = 0.46 + 0.36 * r + 0.14 * (n - 0.5)
        c = fbm(xr * 4.0 + 8.0, yr * 0.6, 4)
        crack = math.exp(-(((c - 0.5) / 0.022) ** 2))
        v *= 1.0 - 0.72 * crack
        v += 0.30 * math.exp(-((max(e, 0.0) / 0.035) ** 2))
        return v, aa

    return analytic(256, fn)


# ---- runes (512, stamped lines)


class RuneCanvas(Canvas):
    """Ground-rune canvas: bolder lines, no filled discs, tight glow that is cut to exactly 0 away from the lines."""

    BOLD = 1.3
    CUT = 0.5

    def seg(self, x0, y0, x1, y1, h0, h1=None, **kw):
        if h1 is None:
            h1 = h0
        super().seg(x0, y0, x1, y1, h0 * self.BOLD + 0.35, h1 * self.BOLD + 0.35, **kw)

    def ring(self, cx, cy, rad, half, *a, **kw):
        super().ring(cx, cy, rad, half * self.BOLD + 0.35, *a, **kw)

    def disc(self, cx, cy, r, body=0.5, rim=0.95, val=1.0, glow=0.0):
        super().disc(cx, cy, r, body=0.0, rim=rim, val=val, glow=0.0)

    def rows(self, edge=False, life=1.0, circ=True):
        n = self.n
        out = []
        core, glow = self.core, self.glow
        cut = self.CUT
        for py in range(n):
            row = bytearray()
            yy = ((py + 0.5) / n) * 2.0 - 1.0
            for px in range(n):
                i = py * n + px
                c = core[i]
                g = (glow[i] - cut) / (1.0 - cut)
                if g < 0.0:
                    g = 0.0
                if c < 0.03:
                    c = 0.0
                a = 1.0 - (1.0 - c) * (1.0 - g * 0.8)
                if a < 0.02:
                    row += TRANSPARENT_W
                    continue
                xx = ((px + 0.5) / n) * 2.0 - 1.0
                a *= 1.0 - smooth((math.hypot(xx, yy) - 0.975) / 0.02)
                v = (c + g * 0.85) / (c + g)
                row += grey(v, a * life)
            out.append(bytes(row))
        return out


def _rune_canvas():
    return RuneCanvas(RUNE), RUNE / 2.0


def ember_rune_v2_texture(seed):
    """Candidate: the ember rune drawn on RuneCanvas geometry (alpha exactly 0 between lines), coloured through fire()."""
    cv, c = _rune_canvas()
    _ember_rune_design(
        seed,
        lambda radius, w: cv.ring(c, c, radius * c, w),
        lambda a, b, w: cv.seg(a[0], a[1], b[0], b[1], w),
    )
    n = cv.n
    cut = cv.CUT
    rows = []
    for py in range(n):
        row = bytearray()
        yy = ((py + 0.5) / n) * 2.0 - 1.0
        for px in range(n):
            i = py * n + px
            core = cv.core[i]
            g = max(0.0, (cv.glow[i] - cut) / (1.0 - cut))
            if core < 0.03:
                core = 0.0
            a = 1.0 - (1.0 - core) * (1.0 - g * 0.8)
            if a < 0.02:
                row += TRANSPARENT
                continue
            xx = ((px + 0.5) / n) * 2.0 - 1.0
            a *= 1.0 - smooth((math.hypot(xx, yy) - 0.975) / 0.02)
            rch, gch, b = fire(clamp01(0.30 + core * 0.62 + g * 0.35))
            row += bytes((rch, gch, b, int(255 * clamp01(a) + 0.5)))
        rows.append(bytes(row))
    return rows, n


def _pt(c, radius, ang):
    return (c + math.cos(ang) * radius * c, c + math.sin(ang) * radius * c)


def rune_frost_texture(seed):
    cv, c = _rune_canvas()
    for r, w in ((0.955, 3.0), (0.905, 1.2), (0.61, 2.4), (0.575, 1.1), (0.215, 2.0)):
        cv.ring(c, c, r * c, w)
    for i in range(48):
        a = i / 48.0 * math.tau
        cv.seg(*_pt(c, 0.915, a), *_pt(c, 0.945, a), 1.0 if i % 2 else 1.5, glow=0.3)
    for j in range(6):
        a = j * math.tau / 6.0 - math.pi / 2
        k = [_pt(c, 0.60, a), _pt(c, 0.74, a - 0.14), _pt(c, 0.935, a), _pt(c, 0.74, a + 0.14)]
        for q in range(4):
            cv.seg(*k[q], *k[(q + 1) % 4], 2.2)
        cv.seg(*k[0], *k[2], 1.4)
        cv.seg(*_pt(c, 0.74, a - 0.14), *_pt(c, 0.74, a + 0.14), 1.2)
        b = a + math.pi / 6.0
        cv.seg(*_pt(c, 0.62, b), *_pt(c, 0.86, b), 1.8)
        for off, rr in ((-0.075, 0.76), (0.075, 0.76), (-0.05, 0.82), (0.05, 0.82)):
            cv.seg(*_pt(c, rr - 0.07, b), *_pt(c, rr + 0.05, b + off), 1.3)
        cv.seg(*_pt(c, 0.205, a), *_pt(c, 0.575, a), 2.0)
        for rr, ln in ((0.30, 0.10), (0.40, 0.085), (0.49, 0.06)):
            base = _pt(c, rr, a)
            for sgn in (-1, 1):
                aa = a + sgn * math.radians(60)
                cv.seg(base[0], base[1], base[0] + math.cos(aa) * ln * c, base[1] + math.sin(aa) * ln * c, 1.4, 0.9)
        cv.seg(*_pt(c, 0.215, a + math.pi / 6), *_pt(c, 0.215, a - math.pi / 6), 1.4)
    for j in range(6):
        a = j * math.tau / 6.0 - math.pi / 2
        cv.seg(*_pt(c, 0.12, a), *_pt(c, 0.12, a + math.tau / 6), 1.6)
        cv.seg(*_pt(c, 0.12, a), *_pt(c, 0.215, a), 1.2)
    cv.disc(c, c, 6.0, body=0.6, rim=1.0)
    return cv.rows(circ=True), RUNE


def _leaf_outline(cv, p0, ang, length, width, bend, h=1.3):
    pts_l, pts_r, mid = [], [], []
    m = 14
    ca, sa = math.cos(ang), math.sin(ang)
    for i in range(m + 1):
        s = i / m
        w = width * math.sin(math.pi * s**0.8)
        along = s * length
        side = bend * length * math.sin(s * math.pi) * 0.5
        bx = p0[0] + ca * along - sa * side
        by = p0[1] + sa * along + ca * side
        mid.append((bx, by))
        pts_l.append((bx - sa * w, by + ca * w))
        pts_r.append((bx + sa * w, by - ca * w))
    cv.poly(pts_l, h, glow=0.4)
    cv.poly(pts_r, h, glow=0.4)
    cv.poly(mid, h * 0.8, glow=0.0)


def rune_nature_texture(seed):
    cv, c = _rune_canvas()
    for r, w in ((0.955, 2.8), (0.915, 1.1), (0.60, 2.2), (0.565, 1.0)):
        cv.ring(c, c, r * c, w)
    count = 16
    for i in range(count):
        a = i / count * math.tau
        p0 = _pt(c, 0.62, a)
        _leaf_outline(cv, p0, a + (0.20 if i % 2 else -0.20) * 0.5 + math.pi * 0.0, 0.29 * c, 17.0, 0.35 if i % 2 else -0.35)
        pb = _pt(c, 0.925, a + math.tau / count / 2.0)
        cv.seg(pb[0], pb[1], pb[0], pb[1], 3.0)
    for arm in range(3):
        a0 = arm * math.tau / 3.0 - math.pi / 2
        pts = []
        steps = 70
        for i in range(steps + 1):
            s = i / steps
            r = 0.54 * (1.0 - s) ** 0.85 + 0.075
            pts.append(_pt(c, r, a0 + s * math.tau * 0.95))
        cv.poly(pts, 2.6, 0.9)
        for s in (0.22, 0.42, 0.62, 0.80):
            i = int(s * steps)
            p = pts[i]
            q = pts[i + 1]
            tang = math.atan2(q[1] - p[1], q[0] - p[0])
            _leaf_outline(cv, p, tang - 1.05, 0.12 * c, 8.0, 0.2, h=1.1)
    for j in range(3):
        a = j * math.tau / 3.0 + math.pi / 6
        cv.ring(c + math.cos(a) * 0.075 * c, c + math.sin(a) * 0.075 * c, 0.085 * c, 1.5)
    cv.disc(c, c, 5.0, body=0.6, rim=1.0)
    return cv.rows(circ=True), RUNE


def _moon_phase(cv, cx, cy, r, i):
    lit_right = i <= 4
    phi = (i if i <= 4 else 8 - i) * math.pi / 4.0
    cv.ring(cx, cy, r, 1.2, glow=0.3)
    steps = int(r * 2.6)
    for q in range(steps + 1):
        yy = -r + 2.0 * r * q / steps
        lim = math.sqrt(max(0.0, r * r - yy * yy)) - 1.0
        term = lim * math.cos(phi) if phi < math.pi - 1e-6 else -lim
        a, b = (term, lim) if lit_right else (-lim, -term)
        if b - a > 0.5 and phi > 0.01:
            cv.seg(cx + a, cy + yy, cx + b, cy + yy, 0.75, glow=0.0)


def rune_moon_texture(seed):
    cv, c = _rune_canvas()
    for r, w in ((0.955, 3.0), (0.915, 1.0), (0.715, 2.4), (0.675, 1.1), (0.34, 1.6)):
        cv.ring(c, c, r * c, w)
    for i in range(8):
        a = i / 8.0 * math.tau - math.pi / 2
        px_, py_ = _pt(c, 0.795, a)
        _moon_phase(cv, px_, py_, 0.068 * c, i)
        b = a + math.pi / 8.0
        sx, sy = _pt(c, 0.795, b)
        cv.seg(sx - 7, sy, sx + 7, sy, 1.2)
        cv.seg(sx, sy - 7, sx, sy + 7, 1.2)
    for i in range(32):
        a = i / 32.0 * math.tau
        if i % 4 == 0:
            cv.seg(*_pt(c, 0.35, a), *_pt(c, 0.665, a), 1.8, 0.8)
        elif i % 2 == 0:
            cv.seg(*_pt(c, 0.47, a), *_pt(c, 0.665, a), 1.2)
        else:
            cv.seg(*_pt(c, 0.56, a), *_pt(c, 0.665, a), 1.0)
    for i in range(16):
        a = (i + 0.5) / 16.0 * math.tau
        cv.seg(*_pt(c, 0.92, a), *_pt(c, 0.945, a), 1.2, glow=0.2)
    r1, r2, dx = 0.24 * c, 0.20 * c, 0.075 * c
    steps = int(r1 * 2.8)
    for q in range(steps + 1):
        yy = -r1 + 2 * r1 * q / steps
        xl = -math.sqrt(max(0.0, r1 * r1 - yy * yy)) + 1.0
        xi = dx - math.sqrt(r2 * r2 - yy * yy) if abs(yy) < r2 else 99.0
        xr = min(xi, math.sqrt(max(0.0, r1 * r1 - yy * yy)) - 1.0)
        if xr - xl > 0.5:
            cv.seg(c + xl, c + yy, c + xr, c + yy, 0.8, glow=0.0)
    cv.ring(c, c, r1, 1.8)
    cv.disc(c + 0.13 * c, c, 4.5, body=0.7, rim=1.0, glow=0.3)
    return cv.rows(circ=True), RUNE


def rune_arcane_texture(seed):
    cv, c = _rune_canvas()
    for r, w in ((0.955, 3.2), (0.925, 1.0), (0.80, 2.0), (0.775, 1.0), (0.12, 2.0), (0.085, 1.0)):
        cv.ring(c, c, r * c, w)
    for i in range(56):
        a = i / 56.0 * math.tau
        ln = 0.045 if i % 8 == 0 else 0.022
        cv.seg(*_pt(c, 0.86 - ln / 2, a), *_pt(c, 0.86 + ln / 2, a), 1.8 if i % 8 == 0 else 1.0, glow=0.3)
    for i in range(7):
        a = -math.pi / 2 + i * math.tau / 7.0
        b = -math.pi / 2 + ((i + 3) % 7) * math.tau / 7.0
        cv.seg(*_pt(c, 0.745, a), *_pt(c, 0.745, b), 2.0)
        cv.ring(*_pt(c, 0.745, a), 0.05 * c, 1.6, glow=0.3)
        n1 = -math.pi / 2 + ((i + 1) % 7) * math.tau / 7.0
        cv.seg(*_pt(c, 0.40, a), *_pt(c, 0.40, n1), 1.5)
        cv.seg(*_pt(c, 0.40, a), *_pt(c, 0.12, a), 1.2)
        mid = a + math.pi / 7.0
        cv.seg(*_pt(c, 0.52, mid), *_pt(c, 0.52, mid), 3.2)
        cv.seg(*_pt(c, 0.64, mid), *_pt(c, 0.64, mid), 2.2)
        cv.ring(*_pt(c, 0.865, a), 0.016 * c, 1.0, glow=0.0)
    cv.disc(c, c, 6.0, body=0.6, rim=1.0)
    return cv.rows(circ=True), RUNE


SPELL_FRAMES = {"arc": arc_frame, "frost": frost_frame, "wisp": wisp_frame, "splash": splash_frame}
SPELL_FLIPBOOKS = {
    "spell_arc_flipbook": "arc",
    "spell_frost_flipbook": "frost",
    "spell_wisp_flipbook": "wisp",
    "spell_splash_flipbook": "splash",
}
SPELL_SINGLE_MAKERS = {
    "shard": shard_texture, "leaf": leaf_texture, "petal": petal_texture, "droplet": droplet_texture,
    "crescent": crescent_texture, "star": star_texture, "glow_w": glow_w_texture, "spark_w": spark_w_texture,
    "ring_w": ring_w_texture, "vine": vine_texture, "bark": bark_texture, "rune_frost": rune_frost_texture,
    "rune_nature": rune_nature_texture, "rune_moon": rune_moon_texture, "rune_arcane": rune_arcane_texture,
}
SPELL_SINGLES = {
    "spell_shard": "shard", "spell_leaf": "leaf", "spell_petal": "petal", "spell_droplet": "droplet",
    "spell_crescent": "crescent", "spell_star": "star", "spell_glow": "glow_w", "spell_spark": "spark_w",
    "spell_ring": "ring_w", "spell_vine": "vine", "spell_bark": "bark", "spell_rune_frost": "rune_frost",
    "spell_rune_nature": "rune_nature", "spell_rune_moon": "rune_moon", "spell_rune_arcane": "rune_arcane",
}

# ---------------------------------------------------------------------------------------------------------------


def _frame_job(args):
    kind, seed, k = args
    maker = {"flame": flame_frame, "fireball": fireball_frame, "smoke": smoke_frame}.get(kind) or SPELL_FRAMES[kind]
    return maker(seed, k)


def _single_job(args):
    kind, seed = args
    maker = {"glow": glow_texture, "spark": spark_texture, "ring": ring_texture, "rune": rune_texture, "rune_v2": ember_rune_v2_texture}.get(kind) or SPELL_SINGLE_MAKERS[kind]
    return maker(seed)


FLIPBOOKS = {
    "ember_flame_flipbook": "flame",
    "ember_fireball_flipbook": "fireball",
    "ember_smoke_flipbook": "smoke",
}
# Explicit-only candidates: written only when --only names them, never by default or group runs.
EXPLICIT_SINGLES = {"ember_rune_v2": "rune_v2"}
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
    parser.add_argument("--group", choices=("ember", "spell", "all"), default="all", help="ember = the seven hash-pinned ember_* files, spell = tintable spell_* files")
    parser.add_argument("--only", default=None, help="write only this file stem, e.g. ember_rune")
    parser.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) - 1))
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    books = {}
    singles_all = {}
    if args.group in ("ember", "all"):
        books.update(FLIPBOOKS)
        singles_all.update(SINGLES)
    if args.group in ("spell", "all"):
        books.update(SPELL_FLIPBOOKS)
        singles_all.update(SPELL_SINGLES)
    if args.only in EXPLICIT_SINGLES:
        singles_all[args.only] = EXPLICIT_SINGLES[args.only]
    with multiprocessing.Pool(args.jobs) as pool:
        for name, kind in books.items():
            if args.only and args.only != name:
                continue
            frames = pool.map(_frame_job, [(kind, args.seed, k) for k in range(GRID * GRID)], chunksize=1)
            rows = assemble(frames)
            path = os.path.join(args.out, name + ".png")
            with open(path, "wb") as handle:
                handle.write(png_bytes(FRAME * GRID, FRAME * GRID, rows))
            print("wrote", path, os.path.getsize(path), "bytes")
            padding_check(name, rows)
        singles = [(n, k) for n, k in singles_all.items() if not args.only or args.only == n]
        results = pool.map(_single_job, [(k, args.seed) for _, k in singles], chunksize=1)
        for (name, _), (rows, size) in zip(singles, results):
            path = os.path.join(args.out, name + ".png")
            with open(path, "wb") as handle:
                handle.write(png_bytes(size, size, rows))
            print("wrote", path, os.path.getsize(path), "bytes")


if __name__ == "__main__":
    main()
