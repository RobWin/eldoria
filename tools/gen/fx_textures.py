"""Procedural, seamlessly tiling FX textures (own work, Python standard library only).

Writes three PNG files into assets/textures/fx/ (default):
  water_streaks.png  white streaks with alpha, long along the image height (Beams run the image's vertical axis along the flow), tinted by the Beam colour
  foam.png           soft white foam blotches with alpha
  lava_flow.png      opaque black-red-orange-yellow veins (ridged noise)

Run:  py -I tools/gen/fx_textures.py [--out DIR] [--size 256] [--seed 1]

Every layer is periodic noise: the lattice wraps, so opposite edges match exactly. The script prints an edge
check (mean difference across the wrap seam compared with the mean difference between neighbouring columns/rows).
The script uploads nothing; uploaded ids are in assets/catalog/roblox-asset-ids.md (docs/FX-KIT.md).
"""

import argparse
import math
import os
import random
import struct
import zlib


def png_bytes(width, height, rows, channels):
    """rows: list of bytes objects (channels bytes per pixel). channels 1, 3 or 4 (grey, RGB, RGBA)."""
    colour_type = {1: 0, 3: 2, 4: 6}[channels]

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + row for row in rows)
    header = struct.pack(">IIBBBBB", width, height, 8, colour_type, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def smooth(t):
    return t * t * (3 - 2 * t)


class Lattice:
    """Periodic value noise on a cells_x by cells_y lattice; sample(u, v) takes u, v in [0, 1)."""

    def __init__(self, rng, cells_x, cells_y):
        self.cx, self.cy = cells_x, cells_y
        self.grid = [[rng.random() for _ in range(cells_x)] for _ in range(cells_y)]

    def sample(self, u, v):
        x, y = u * self.cx, v * self.cy
        x0, y0 = int(math.floor(x)), int(math.floor(y))
        fx, fy = smooth(x - x0), smooth(y - y0)
        x0, y0 = x0 % self.cx, y0 % self.cy
        x1, y1 = (x0 + 1) % self.cx, (y0 + 1) % self.cy
        g = self.grid
        top = g[y0][x0] + (g[y0][x1] - g[y0][x0]) * fx
        bottom = g[y1][x0] + (g[y1][x1] - g[y1][x0]) * fx
        return top + (bottom - top) * fy


def fbm(layers, u, v):
    total, weight, norm = 0.0, 1.0, 0.0
    for lattice in layers:
        total += lattice.sample(u, v) * weight
        norm += weight
        weight *= 0.5
    return total / norm


def make_layers(rng, base_x, base_y, octaves):
    return [Lattice(rng, base_x * (2**i), base_y * (2**i)) for i in range(octaves)]


def clamp01(x):
    return 0.0 if x < 0 else 1.0 if x > 1 else x


def water_streaks(size, rng):
    # A Beam maps the image's horizontal axis across its width (seen in Studio), so streaks run vertically:
    # many cells across, few along the height.
    layers = make_layers(rng, 10, 2, 3)
    rows = []
    for j in range(size):
        row = bytearray()
        for i in range(size):
            n = fbm(layers, i / size, j / size)
            streak = clamp01((n - 0.42) * 3.2)
            alpha = int(255 * (streak**1.4) * 0.9)
            row += bytes((255, 255, 255, alpha))
        rows.append(bytes(row))
    return rows, 4


def foam(size, rng):
    layers = make_layers(rng, 6, 6, 3)
    rows = []
    for j in range(size):
        row = bytearray()
        for i in range(size):
            n = fbm(layers, i / size, j / size)
            blob = smooth(clamp01((n - 0.5) * 3.0))
            row += bytes((255, 255, 255, int(255 * blob)))
        rows.append(bytes(row))
    return rows, 4


def lava_colour(t):
    # black -> deep red -> orange -> yellow
    stops = [(0.0, (12, 4, 2)), (0.35, (120, 18, 4)), (0.7, (255, 110, 12)), (1.0, (255, 220, 90))]
    for k in range(len(stops) - 1):
        t0, c0 = stops[k]
        t1, c1 = stops[k + 1]
        if t <= t1:
            f = (t - t0) / (t1 - t0)
            return tuple(int(c0[m] + (c1[m] - c0[m]) * f) for m in range(3))
    return stops[-1][1]


def lava_flow(size, rng):
    layers = make_layers(rng, 3, 5, 4)
    rows = []
    for j in range(size):
        row = bytearray()
        for i in range(size):
            n = fbm(layers, i / size, j / size)
            ridge = 1.0 - abs(2.0 * n - 1.0)  # bright veins where the noise crosses its middle
            heat = clamp01((ridge - 0.8) * 4.5)
            row += bytes(lava_colour(heat))
        rows.append(bytes(row))
    return rows, 3


def seam_report(name, rows, channels, size):
    def px(i, j, c):
        return rows[j][i * channels + c]

    def diff(i0, j0, i1, j1):
        return sum(abs(px(i0, j0, c) - px(i1, j1, c)) for c in range(channels)) / channels

    seam = sum(diff(size - 1, j, 0, j) for j in range(size)) / size
    inner = sum(diff(size // 2, j, size // 2 + 1, j) for j in range(size)) / size
    seam_v = sum(diff(i, size - 1, i, 0) for i in range(size)) / size
    inner_v = sum(diff(i, size // 2, i, size // 2 + 1) for i in range(size)) / size
    print(
        "%s: seam U %.2f (neighbour %.2f), seam V %.2f (neighbour %.2f)" % (name, seam, inner, seam_v, inner_v)
    )
    return seam, inner, seam_v, inner_v


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", default=os.path.join("assets", "textures", "fx"))
    parser.add_argument("--size", type=int, default=256)
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for index, (name, maker) in enumerate(
        (("water_streaks", water_streaks), ("foam", foam), ("lava_flow", lava_flow))
    ):
        rng = random.Random(args.seed * 1000 + index)
        rows, channels = maker(args.size, rng)
        path = os.path.join(args.out, name + ".png")
        with open(path, "wb") as handle:
            handle.write(png_bytes(args.size, args.size, rows, channels))
        print("wrote", path, os.path.getsize(path), "bytes")
        seam_report(name, rows, channels, args.size)


if __name__ == "__main__":
    main()
