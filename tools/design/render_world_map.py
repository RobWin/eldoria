#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Painted fantasy world map for the 2x2 layout.   py -I -B tools/design/render_world_map.py [--no-png]

Reads docs/maps/layout2x2/world.json (2D data, no heightmap) and writes, next to it:
  world_map.svg        painted map (own artwork: SVG shapes, gradients, filters, reusable glyphs)
  world_map.png        2048x2048, rendered with headless Microsoft Edge (temporary profile, timeout)
  start_points.json    the 16 starts with pixel position, image size, world-to-pixel transform, world.json sha256

Everything that is a site comes from the data. Trees, mountain glyphs, snow, smoke and relief are free decoration
(no heightmap).  Roads are curved for display only and stay pinned at their data points (ends, junctions, bridges).
Deterministic: fixed seeds, no clock, no network.  Standard library only.

POI icon / size mapping (px at 2048 wide, see ICON below):
  castle    -> castle glyph in race colours, 64 px wide, label plate (capitals bigger)
  village   -> house cluster in race style, 36 px (Marktstadt 1.35x), label plate
  burnt     -> charred ruin with embers and smoke, 26 px, small label
  surprise  -> round gold-ringed badge with a type glyph, 22 px (tree_settlement: leaf badge, ancient_tree: giant tree)
  reserve   -> dashed gold foundation ring, 28 px, faint, no label
  camp      -> tiny tent, 8 px, race colour, no label
"""
import hashlib
import json
import math
import os
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from xml.sax.saxutils import escape

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import layout_2x2 as L2  # noqa: E402  (road graph only; nothing is generated)

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(ROOT, "docs", "maps", "layout2x2")
WORLD_JSON = os.path.join(OUT_DIR, "world.json")
EDGE_CANDIDATES = [
    r"C:\Program Files (x86)\Microsoft\EdgeCore\159.0.4402.78\msedge.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]

IMG = 2048
PAD = 36  # sea rim in px around the world extents
EXT = 6656.0  # world extents are +-EXT studs
SCALE = (IMG - 2 * PAD) / (2 * EXT)  # px per stud
GN = IMG // 2  # raster grid, 2 px cells
SEED = 20261229
FONT = "Georgia, 'Palatino Linotype', 'Times New Roman', serif"


def world_to_px(x, z, size=IMG, pad=PAD, ext=EXT):
    """World studs (x east, z south) to image pixels; north is up."""
    s = (size - 2 * pad) / (2 * ext)
    return (pad + (x + ext) * s, pad + (z + ext) * s)


def px_to_world(px, py, size=IMG, pad=PAD, ext=EXT):
    s = (size - 2 * pad) / (2 * ext)
    return ((px - pad) / s - ext, (py - pad) / s - ext)


def fix_text(s):
    """Repair display text: double-encoded UTF-8 and lost characters."""
    if not isinstance(s, str):
        return s
    if "\u00c3" in s or "\u00e2\u20ac" in s:
        try:
            s = s.encode("cp1252").decode("utf-8")
        except (UnicodeEncodeError, UnicodeDecodeError):
            pass
    return s.replace("\ufffd", "")


def world_sha256(path=WORLD_JSON):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read().replace(b"\r\n", b"\n")).hexdigest()  # newline-normalised


def load_world(path=WORLD_JSON):
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def start_points(world):
    out = []
    for s in world["spawns"]:
        x, y = world_to_px(s["x"], s["z"])
        out.append({"id": s["id"], "realm": s["region"], "name": s["name"], "x": s["x"], "z": s["z"],
                    "px": round(x, 1), "py": round(y, 1)})
    return out


def start_points_doc(world, sha):
    return {
        "world_json": "docs/maps/layout2x2/world.json",
        "world_sha256": sha,
        "image": {"width": IMG, "height": IMG, "file": "world_map.png"},
        "transform": {
            "kind": "world (x east, z south, studs) to pixel (north up)",
            "pad_px": PAD, "extent_studs": EXT, "px_per_stud": SCALE,
            "formula": "px = pad_px + (x + extent_studs) * px_per_stud ; py = pad_px + (z + extent_studs) * px_per_stud",
        },
        "starts": start_points(world),
    }


# ----------------------------------------------------------------------------- small helpers
def f1(v):
    return ("%.1f" % v).rstrip("0").rstrip(".") if abs(v) < 1e7 else "0"


def clamp(v, a, b):
    return a if v < a else b if v > b else v


def smoothstep(a, b, v):
    t = clamp((v - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def _h(ix, iy, seed):
    h = (ix * 374761393 + iy * 668265263 + seed * 1442695040888963407) & 0xFFFFFFFFFFFFFFFF
    h = ((h ^ (h >> 31)) * 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
    h ^= h >> 29
    return (h & 0xFFFFFF) / float(0xFFFFFF)


def vnoise(x, y, seed):
    ix, iy = math.floor(x), math.floor(y)
    fx, fy = x - ix, y - iy
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = _h(ix, iy, seed), _h(ix + 1, iy, seed)
    c, d = _h(ix, iy + 1, seed), _h(ix + 1, iy + 1, seed)
    return (a + (b - a) * fx) + ((c + (d - c) * fx) - (a + (b - a) * fx)) * fy


def fbm(x, y, seed, octaves=3):
    v, amp, tot = 0.0, 1.0, 0.0
    for o in range(octaves):
        v += amp * vnoise(x, y, seed + o * 17)
        tot += amp
        x, y, amp = x * 2.0, y * 2.0, amp * 0.5
    return v / tot


def cr_path(pts, closed=False):
    n = len(pts)
    if n < 2:
        return ""
    if n == 2 and not closed:
        return "M%s %sL%s %s" % (f1(pts[0][0]), f1(pts[0][1]), f1(pts[1][0]), f1(pts[1][1]))
    d = ["M%s %s" % (f1(pts[0][0]), f1(pts[0][1]))]
    for i in range(n if closed else n - 1):
        p1, p2 = pts[i], pts[(i + 1) % n]
        p0 = pts[(i - 1) % n] if (closed or i > 0) else p1
        p3 = pts[(i + 2) % n] if (closed or i + 2 < n) else p2
        c1 = (p1[0] + (p2[0] - p0[0]) / 6.0, p1[1] + (p2[1] - p0[1]) / 6.0)
        c2 = (p2[0] - (p3[0] - p1[0]) / 6.0, p2[1] - (p3[1] - p1[1]) / 6.0)
        d.append("C%s %s %s %s %s %s" % (f1(c1[0]), f1(c1[1]), f1(c2[0]), f1(c2[1]), f1(p2[0]), f1(p2[1])))
    if closed:
        d.append("Z")
    return "".join(d)


def text_w(text, fs, bold=True):
    w = 0.0
    for c in text:
        if c in "mwMW":
            w += 0.86
        elif c.isupper():
            w += 0.70
        elif c in "iljtf.,:;'!| ":
            w += 0.34
        elif c in "-–":
            w += 0.42
        else:
            w += 0.55
    return w * fs * (1.0 if bold else 0.93)


# ----------------------------------------------------------------------------- raster grids
def fill_poly(grid, poly, val):
    n = len(poly)
    if n < 3:
        return
    ys = [p[1] for p in poly]
    y0, y1 = max(0, int(min(ys) / 2)), min(GN - 1, int(max(ys) / 2))
    for gy in range(y0, y1 + 1):
        y = (gy + 0.5) * 2
        xs = []
        for i in range(n):
            ax, ay = poly[i]
            bx, by = poly[(i + 1) % n]
            if (ay <= y < by) or (by <= y < ay):
                xs.append(ax + (y - ay) * (bx - ax) / (by - ay))
        xs.sort()
        for k in range(0, len(xs) - 1, 2):
            a = max(0, int(math.ceil(xs[k] / 2 - 0.5)))
            b = min(GN - 1, int(math.floor(xs[k + 1] / 2 - 0.5)))
            if b >= a:
                grid[gy * GN + a:gy * GN + b + 1] = bytes([val]) * (b - a + 1)


def stamp_disk(grid, cx, cy, r, val=1):
    gcx, gcy = cx / 2.0, cy / 2.0
    gr = max(0.5, r / 2.0)
    for gy in range(max(0, int(gcy - gr)), min(GN - 1, int(gcy + gr)) + 1):
        dy = gy + 0.5 - gcy
        t = gr * gr - dy * dy
        if t < 0:
            continue
        dx = math.sqrt(t)
        a, b = max(0, int(gcx - dx)), min(GN - 1, int(gcx + dx))
        if b >= a:
            grid[gy * GN + a:gy * GN + b + 1] = bytes([val]) * (b - a + 1)


def stamp_line(grid, pts, r, step=2.0):
    for i in range(len(pts) - 1):
        (ax, ay), (bx, by) = pts[i], pts[i + 1]
        L = math.hypot(bx - ax, by - ay)
        k = max(1, int(L / step))
        for j in range(k + 1):
            t = j / k
            stamp_disk(grid, ax + (bx - ax) * t, ay + (by - ay) * t, r)


def gget(grid, x, y):
    gx, gy = int(x / 2), int(y / 2)
    if 0 <= gx < GN and 0 <= gy < GN:
        return grid[gy * GN + gx]
    return 0


def dist_pt_seg(px_, py_, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    L2 = dx * dx + dy * dy
    t = 0.0 if L2 == 0 else clamp(((px_ - ax) * dx + (py_ - ay) * dy) / L2, 0.0, 1.0)
    return math.hypot(px_ - (ax + t * dx), py_ - (ay + t * dy))


# ----------------------------------------------------------------------------- glyph library (SVG <defs>)
def mountain_glyph(gid, pal, variant):
    lit, shade, snow_l, snow_s, line = pal
    V = [
        [(-23, 0), (-16, -12), (-11, -17), (-6, -29), (0, -42), (5, -30), (10, -34), (17, -15), (23, 0), 3],
        [(-24, 0), (-17, -15), (-12, -14), (-5, -33), (2, -40), (7, -27), (12, -25), (19, -12), (22, 0), 1],
        [(-21, 0), (-15, -9), (-10, -19), (-3, -26), (-1, -36), (6, -31), (11, -19), (16, -14), (24, 0), 4],
        [(-25, 0), (-19, -10), (-13, -22), (-7, -26), (-2, -43), (4, -33), (9, -35), (15, -18), (21, -9), (25, 0), 2],
        [(-20, 0), (-14, -14), (-8, -21), (-4, -23), (1, -38), (8, -24), (13, -22), (18, -8), (22, 0), 0],
    ][variant % 5]
    ridge_x = V[-1]
    sil = V[:-1]
    ai = min(range(len(sil)), key=lambda i: sil[i][1])
    apex = sil[ai]
    left = sil[:ai + 1] + [(ridge_x, 0)] + [sil[0]]
    right = sil[ai:] + [(ridge_x, 0)]
    lpts = " ".join("%s,%s" % (f1(a), f1(b)) for a, b in sil[:ai + 1] + [(ridge_x, 0), sil[0]])
    rpts = " ".join("%s,%s" % (f1(a), f1(b)) for a, b in sil[ai:] + [(ridge_x, 0)])
    # snow caps: part of silhouette above 55% height with a jagged lower edge
    capy = apex[1] * 0.52
    sl, sr = [], []
    for (x, y) in sil[:ai + 1]:
        if y <= capy:
            sl.append((x, y))
    for (x, y) in sil[ai:]:
        if y <= capy:
            sr.append((x, y))
    cl = " ".join("%s,%s" % (f1(a), f1(b)) for a, b in
                  [(sl[0][0] - 2, capy + 3)] + sl + [(ridge_x + 0.5, apex[1] * 0.74), (sl[0][0] + 3, capy + 8)]) if sl else ""
    cr = " ".join("%s,%s" % (f1(a), f1(b)) for a, b in
                  [(ridge_x + 0.5, apex[1] * 0.74)] + sr + [(sr[-1][0] + 1, capy + 6), (ridge_x + 7, capy + 7)]) if sr else ""
    g = ['<g id="%s">' % gid,
         '<ellipse cx="2" cy="0.5" rx="24" ry="3.2" fill="#000" opacity=".30"/>',
         '<polygon points="%s" fill="%s"/>' % (lpts, lit),
         '<polygon points="%s" fill="%s"/>' % (rpts, shade)]
    if snow_l:
        g.append('<polygon points="%s" fill="%s"/>' % (cl, snow_l))
        g.append('<polygon points="%s" fill="%s"/>' % (cr, snow_s))
    g.append('<path d="M%s %sL%s 0M%s %sL%s %s" stroke="%s" stroke-width=".8" fill="none" opacity=".55"/>' % (
        f1(apex[0]), f1(apex[1]), f1(ridge_x), f1(apex[0] - 7), f1(apex[1] * 0.4), f1(apex[0] - 12), f1(-3), line))
    g.append('<polygon points="%s %s,0 %s,0" fill="none" stroke="%s" stroke-width="1" stroke-linejoin="round"/>' % (
        " ".join("%s,%s" % (f1(a), f1(b)) for a, b in sil), f1(sil[-1][0]), f1(sil[0][0]), line))
    g.append("</g>")
    return "".join(g)


def round_tree(gid, c1, c2, c3, hi, trunk="#5b3a21"):
    return ('<g id="%s"><ellipse cx="0" cy="0" rx="8" ry="2.8" fill="#000" opacity=".28"/>'
            '<rect x="-1.6" y="-7" width="3.2" height="7" fill="%s"/>'
            '<circle cx="-3.6" cy="-11.5" r="6.4" fill="%s"/><circle cx="3.8" cy="-11" r="6" fill="%s"/>'
            '<circle cx="0" cy="-16" r="7" fill="%s"/><circle cx="-2.2" cy="-18" r="3.6" fill="%s" opacity=".85"/>'
            '<circle cx="3.6" cy="-14" r="2" fill="%s" opacity=".55"/></g>') % (gid, trunk, c1, c2, c3, hi, hi)


def pine_tree(gid, dark, mid, light):
    return ('<g id="%s"><ellipse cx="0" cy="0" rx="6" ry="2.2" fill="#000" opacity=".28"/>'
            '<rect x="-1.2" y="-4" width="2.4" height="4" fill="#4a2f1b"/>'
            '<polygon points="0,-12 -8,-4 8,-4" fill="%s"/><polygon points="0,-20 -6.5,-11 6.5,-11" fill="%s"/>'
            '<polygon points="0,-27 -5,-18 5,-18" fill="%s"/>'
            '<polygon points="0,-27 -5,-18 0,-18" fill="%s" opacity=".7"/><polygon points="0,-20 -6.5,-11 0,-11" fill="%s" opacity=".6"/></g>'
            ) % (gid, dark, mid, mid, light, light)


def dead_tree(gid, col):
    return ('<g id="%s"><ellipse cx="0" cy="0" rx="5" ry="1.8" fill="#000" opacity=".3"/>'
            '<path d="M0 0L0 -12M0 -7L-5 -13M0 -9L5 -15M0 -12L-2 -17M-5 -13L-7 -15M5 -15L7 -16" stroke="%s" stroke-width="1.6" fill="none" stroke-linecap="round"/></g>') % (gid, col)


def castle_glyph(gid, wall, wall_dk, roof, roof_dk, glow, flag, spike=False, white=False):
    towers = []

    def tower(x, w, h, rh):
        roofs = ('<polygon points="%s,%s %s,%s %s,%s %s,%s %s,%s" fill="%s"/>' % (
            x - w / 2 - 1, -h, x - w / 4, -h - rh * 0.55, x, -h - rh, x + w / 4, -h - rh * 0.55, x + w / 2 + 1, -h, roof)) if spike else \
            ('<polygon points="%s,%s %s,%s %s,%s" fill="%s"/><polygon points="%s,%s %s,%s %s,%s" fill="%s" opacity=".5"/>' % (
                x - w / 2 - 1.5, -h, x, -h - rh, x + w / 2 + 1.5, -h, roof, x - w / 2 - 1.5, -h, x, -h - rh, x, -h, roof_dk))
        return ('<rect x="%s" y="%s" width="%s" height="%s" fill="%s"/><rect x="%s" y="%s" width="%s" height="%s" fill="%s" opacity=".55"/>%s'
                '<rect x="%s" y="%s" width="2" height="3.4" rx="1" fill="%s"/>') % (
            x - w / 2, -h, w, h, wall, x, -h, w / 2, h, wall_dk, roofs, x - 1, -h * 0.62, glow)

    towers.append(tower(-27, 10, 32, 14))
    towers.append(tower(27, 10, 32, 14))
    towers.append(tower(-15, 9, 26, 12))
    towers.append(tower(15, 9, 26, 12))
    cren = "".join('<rect x="%s" y="-23" width="3" height="3" fill="%s"/>' % (x, wall) for x in range(-20, 19, 6))
    g = ['<g id="%s">' % gid,
         '<ellipse cx="0" cy="1" rx="34" ry="5" fill="#000" opacity=".32"/>',
         '<rect x="-26" y="-20" width="52" height="20" fill="%s"/><rect x="0" y="-20" width="26" height="20" fill="%s" opacity=".5"/>' % (wall, wall_dk),
         cren, "".join(towers),
         '<rect x="-9" y="-46" width="18" height="30" fill="%s"/><rect x="0" y="-46" width="9" height="30" fill="%s" opacity=".5"/>' % (wall, wall_dk),
         ('<polygon points="-11,-46 -6,-52 0,-66 6,-52 11,-46" fill="%s"/>' % roof) if spike else
         ('<polygon points="-12,-46 0,-65 12,-46" fill="%s"/><polygon points="-12,-46 0,-65 0,-46" fill="%s" opacity=".5"/>' % (roof, roof_dk)),
         '<line x1="0" y1="-65" x2="0" y2="-74" stroke="#3a2a1a" stroke-width="1"/>'
         '<path d="M0 -74L9 -71L0 -68Z" fill="%s"/>' % flag,
         '<rect x="-2.2" y="-40" width="4.4" height="6" rx="2.2" fill="%s"/>' % glow,
         '<rect x="-2.2" y="-30" width="4.4" height="5" rx="2.2" fill="%s"/>' % glow,
         '<path d="M-6 0V-9A6 6 0 0 1 6 -9V0Z" fill="#241a12"/><path d="M-6 0V-9A6 6 0 0 1 6 -9V0Z" fill="none" stroke="%s" stroke-width="1"/>' % wall_dk,
         '<polygon points="-30,0 -27,-4 -23,0" fill="#000" opacity="0"/>']
    if white:
        g.append('<circle cx="0" cy="-40" r="15" fill="#fff3b0" opacity=".16"/>')
    g.append("</g>")
    return "".join(g)


def dwarf_hold_glyph(gid):
    """A gate hall cut into a mountain: stepped stone, golden portal, two forge towers."""
    g = ['<g id="%s"><ellipse cx="0" cy="1" rx="40" ry="6" fill="#000" opacity=".35"/>' % gid,
         '<polygon points="-42,0 -30,-30 -18,-44 -8,-62 0,-70 9,-58 20,-48 31,-28 42,0" fill="#59616f" stroke="#1c222c" stroke-width="1.4"/>',
         '<polygon points="-18,-44 -8,-62 0,-70 9,-58 20,-48 8,-52 0,-46 -8,-52" fill="#f2f6fb"/>',
         '<path d="M-30 0V-22H-22V-30H-12V-37H12V-30H22V-22H30V0Z" fill="#a7adb8" stroke="#1c222c" stroke-width="1.4"/>',
         '<path d="M-12 0V-18L-6 -26H6L12 -18V0Z" fill="#ffc34a" stroke="#6a4310" stroke-width="2"/><path d="M0 -26V0M-12 -12H12" stroke="#6a4310" stroke-width="1.4"/>']
    for x in (-33, 33):
        g.append('<rect x="%d" y="-34" width="12" height="34" fill="#8a909c" stroke="#1c222c" stroke-width="1.2"/><rect x="%d" y="-39" width="16" height="6" fill="#3a64a8" stroke="#1c222c" stroke-width="1"/>'
                 '<rect x="%d" y="-26" width="3" height="6" fill="#ffb04a"/><circle cx="%d" cy="-43" r="5" fill="url(#gGlowO)"/>' % (x - 6, x - 8, x - 1.5, x))
    return "".join(g) + "</g>"


def orc_fort_glyph(gid):
    """A spiked palisade with horned gate, skull and red war banners."""
    g = ['<g id="%s"><ellipse cx="0" cy="1" rx="40" ry="6" fill="#000" opacity=".4"/><circle cx="0" cy="-18" r="44" fill="url(#gGlowO)" opacity=".55"/>' % gid]
    for i in range(-6, 7):
        h = 24 + (i % 2) * 7
        g.append('<polygon points="%d,0 %d,-%d %d,-%d %d,-%d %d,0" fill="#6a4630" stroke="#1a0e08" stroke-width="1.2"/>' % (i * 6 - 3, i * 6 - 3, h, i * 6, h + 9, i * 6 + 3, h, i * 6 + 3))
    for x in (-24, 24):
        g.append('<polygon points="%d,0 %d,-46 %d,-46 %d,0" fill="#2c2020" stroke="#0c0606" stroke-width="1.2"/><polygon points="%d,-46 %d,-66 %d,-46" fill="#8e1c14" stroke="#0c0606" stroke-width="1.2"/>'
                 '<path d="M%d -66V-78L%d -74L%d -70" fill="#d8281c" stroke="#1a0606" stroke-width="1"/><rect x="%d" y="-38" width="4" height="7" fill="#ff8a24"/>' % (
                     x - 8, x - 6, x + 6, x + 8, x - 11, x, x + 11, x, x + 13, x, x - 2))
    g.append('<path d="M-10 0V-20Q0 -30 10 -20V0Z" fill="#160c08" stroke="#c9b48a" stroke-width="2"/>'
             '<path d="M-7 -34Q-20 -38 -18 -50Q-13 -41 -5 -41ZM7 -34Q20 -38 18 -50Q13 -41 5 -41Z" fill="#efe2c0" stroke="#2a1a0c" stroke-width="1"/>'
             '<circle cx="0" cy="-35" r="8" fill="#efe2c0" stroke="#2a1a0c" stroke-width="1"/><circle cx="-3" cy="-36" r="2" fill="#2a1008"/><circle cx="3" cy="-36" r="2" fill="#2a1008"/>')
    return "".join(g) + "</g>"


def elf_spire_glyph(gid):
    """Slender white spires with teal onion roofs around a golden crown of leaves."""
    g = ['<g id="%s"><ellipse cx="0" cy="1" rx="34" ry="5" fill="#000" opacity=".3"/><circle cx="0" cy="-36" r="46" fill="url(#gGlowW)"/>' % gid,
         '<path d="M-30 0Q-30 -18 0 -20Q30 -18 30 0Z" fill="#e4e8dc" stroke="#2a5a4c" stroke-width="1.2"/>']
    for x, h, w in ((-24, 34, 7), (24, 34, 7), (-12, 48, 8), (12, 48, 8), (0, 66, 10)):
        g.append('<path d="M%s 0L%s -%d H%sL%s 0Z" fill="#fbf8ea" stroke="#2a5a4c" stroke-width="1.1"/>'
                 '<path d="M%s -%dC%s -%d %s -%d %s -%dC%s -%d %s -%d %s -%dZ" fill="#24a392" stroke="#0f4a40" stroke-width="1"/><circle cx="%s" cy="-%d" r="2.2" fill="#ffd95a"/>' % (
                     x - w / 2, x - w / 2.6, h, x + w / 2.6, x + w / 2,
                     x - w / 2, h, x - w, h + 8, x - 1, h + 10, x, h + 20, x + 1, h + 10, x + w, h + 8, x + w / 2, h, x, h + 20))
    g.append('<path d="M-6 0V-10Q0 -19 6 -10V0Z" fill="#ffd95a" stroke="#2a5a4c" stroke-width="1.2"/>')
    return "".join(g) + "</g>"


def house(x, y, w, h, wall, roof, roof_dk, chim=True):
    s = ('<rect x="%s" y="%s" width="%s" height="%s" fill="%s"/><rect x="%s" y="%s" width="%s" height="%s" fill="#000" opacity=".18"/>'
         '<polygon points="%s,%s %s,%s %s,%s" fill="%s"/><polygon points="%s,%s %s,%s %s,%s" fill="%s" opacity=".55"/>'
         '<rect x="%s" y="%s" width="2.4" height="3.6" fill="#3a2a1a"/>') % (
        x - w / 2, y - h, w, h, wall, x, y - h, w / 2, h,
        x - w / 2 - 1.4, y - h, x, y - h - w * 0.62, x + w / 2 + 1.4, y - h, roof,
        x - w / 2 - 1.4, y - h, x, y - h - w * 0.62, x, y - h, roof_dk,
        x - 1.2, y - 3.6, )
    if chim:
        s += '<rect x="%s" y="%s" width="2.2" height="4" fill="#6e4a38"/>' % (x + w * 0.18, y - h - w * 0.55)
    return s


def village_glyph(gid, race):
    if race == "elf":
        body = ""
        for (x, y, r) in [(-9, -2, 7), (8, -4, 6.5), (0, 3, 7.5)]:
            body += ('<rect x="%s" y="%s" width="2.4" height="%s" fill="#7a5a3a"/>' % (x - 1.2, y - r * 0.5, r + 2)
                     + '<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="#eef6e6"/><path d="M%s %sA%s %s 0 0 1 %s %sZ" fill="#3bb39a"/>' % (
                         x, y - r - 2, r, r * 0.75, x - r, y - r - 2, r, r * 0.9, x + r, y - r - 2)
                     + '<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="#000" opacity=".12"/>' % (x + 2, y - r - 1, r * 0.55, r * 0.5)
                     + '<rect x="%s" y="%s" width="1.8" height="2.8" rx=".9" fill="#ffd66b"/>' % (x - 0.9, y - r))
        return '<g id="%s"><ellipse cx="0" cy="3" rx="19" ry="4.5" fill="#000" opacity=".25"/>%s</g>' % (gid, body)
    if race == "orc":
        body = ""
        for (x, y, r) in [(-9, -1, 7), (8, -3, 6.5), (0, 4, 7.5)]:
            body += ('<rect x="%s" y="%s" width="%s" height="%s" fill="#4a3428"/>' % (x - r, y - r, 2 * r, r)
                     + '<polygon points="%s,%s %s,%s %s,%s" fill="#2c2420"/>' % (x - r - 1.5, y - r, x, y - r * 2.5, x + r + 1.5, y - r)
                     + '<polygon points="%s,%s %s,%s %s,%s" fill="#6a2a20" opacity=".6"/>' % (x - r - 1.5, y - r, x, y - r * 2.5, x, y - r)
                     + '<rect x="%s" y="%s" width="2.4" height="3.2" fill="#ff8a30"/>' % (x - 1.2, y - 3.5)
                     + '<line x1="%s" y1="%s" x2="%s" y2="%s" stroke="#2c2420" stroke-width="1"/>' % (x, y - r * 2.5, x, y - r * 3.0))
        return '<g id="%s"><ellipse cx="0" cy="3" rx="19" ry="4.5" fill="#000" opacity=".3"/>%s</g>' % (gid, body)
    if race == "dwarf":
        wall, rf, rd = "#8c9199", "#3d5f9a", "#27406c"
        hs = [(-10, 0, 12, 8, wall, rf, rd), (8, -3, 12, 9, wall, "#a06a3a", "#6e4423"), (-1, 5, 13, 8, wall, rf, rd)]
    else:
        wall = "#efe0b8"
        hs = [(-10, 0, 12, 8, wall, "#c8452e", "#8e2c1c"), (8, -3, 12, 9, wall, "#3a67b8", "#254588"), (-1, 5, 13, 8, wall, "#c8452e", "#8e2c1c")]
    body = "".join(house(*a) for a in sorted(hs, key=lambda a: a[1]))
    return '<g id="%s"><ellipse cx="0" cy="6" rx="19" ry="4.5" fill="#000" opacity=".25"/>%s</g>' % (gid, body)


def build_defs():
    d = []
    d.append('''<linearGradient id="gSea" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#0c4f92"/><stop offset=".5" stop-color="#0a3f7c"/><stop offset="1" stop-color="#062c5c"/></linearGradient>
<radialGradient id="gSeaGlow" cx=".5" cy=".5" r=".6"><stop offset="0" stop-color="#1b78b8" stop-opacity=".5"/><stop offset="1" stop-color="#0a3f7c" stop-opacity="0"/></radialGradient>
<linearGradient id="gCliff" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7a6a58"/><stop offset="1" stop-color="#2a221e"/></linearGradient>
<linearGradient id="gParch" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f6e7bd"/><stop offset="1" stop-color="#e7cf98"/></linearGradient>
<linearGradient id="gPlate" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f7ebc8"/><stop offset="1" stop-color="#e3c98f"/></linearGradient>
<linearGradient id="gLake" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#58dcd6"/><stop offset=".6" stop-color="#2aa8c8"/><stop offset="1" stop-color="#1c78ae"/></linearGradient>
<radialGradient id="gLakeSh" cx=".5" cy=".5" r=".5"><stop offset=".7" stop-color="#2a9fb8" stop-opacity="0"/><stop offset="1" stop-color="#bff7e8" stop-opacity=".9"/></radialGradient>
<linearGradient id="gExit" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#46d15a"/><stop offset="1" stop-color="#14822d"/></linearGradient>
<linearGradient id="gFlag" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4f8cf5"/><stop offset="1" stop-color="#1f4fc0"/></linearGradient>
<radialGradient id="gGlowO" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#ffb347" stop-opacity=".95"/><stop offset=".4" stop-color="#ff6a1e" stop-opacity=".5"/><stop offset="1" stop-color="#ff3a00" stop-opacity="0"/></radialGradient>
<radialGradient id="gGlowW" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#fff6c0" stop-opacity=".9"/><stop offset="1" stop-color="#ffe680" stop-opacity="0"/></radialGradient>
<radialGradient id="gGlowG" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#9dffb0" stop-opacity=".95"/><stop offset="1" stop-color="#2fe05a" stop-opacity="0"/></radialGradient>
<radialGradient id="gGlowB" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#bcd6ff" stop-opacity=".95"/><stop offset="1" stop-color="#5a8cff" stop-opacity="0"/></radialGradient>
<radialGradient id="gCloud" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#fff" stop-opacity=".95"/><stop offset="1" stop-color="#dfeaf8" stop-opacity="0"/></radialGradient>
<radialGradient id="gVig" cx=".5" cy=".5" r=".75"><stop offset=".6" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity=".42"/></radialGradient>
<linearGradient id="gRibbon" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#26406a"/><stop offset="1" stop-color="#101f3c"/></linearGradient>
<linearGradient id="gFall" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#8fe3ff"/></linearGradient>
<filter id="fB2" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="2"/></filter>
<filter id="fB4" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="4"/></filter>
<filter id="fB7" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="7"/></filter>
<filter id="fB14" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="14"/></filter>
<filter id="fRealm" filterUnits="userSpaceOnUse" x="0" y="0" width="2048" height="2048"><feGaussianBlur stdDeviation="16"/></filter>
<filter id="fRough" filterUnits="userSpaceOnUse" x="0" y="0" width="2048" height="2048"><feTurbulence type="fractalNoise" baseFrequency=".035" numOctaves="3" seed="4" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="14" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="fWobble" x="-5%" y="-5%" width="110%" height="110%"><feTurbulence type="fractalNoise" baseFrequency=".05" numOctaves="2" seed="9" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="5" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="fParchEdge" x="-3%" y="-3%" width="106%" height="106%"><feTurbulence type="fractalNoise" baseFrequency=".03" numOctaves="3" seed="11" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="7" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="fShadow" x="-15%" y="-15%" width="130%" height="140%"><feDropShadow dx="2" dy="3" stdDeviation="2.6" flood-color="#000" flood-opacity=".55"/></filter>
<filter id="fShadowS" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dx="1" dy="1.5" stdDeviation="1.2" flood-color="#000" flood-opacity=".55"/></filter>
<filter id="fGlow" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="5"/></filter>
<filter id="fGrain" filterUnits="userSpaceOnUse" x="0" y="0" width="2048" height="2048"><feTurbulence type="fractalNoise" baseFrequency=".011 .016" numOctaves="5" seed="3" result="n"/><feColorMatrix in="n" type="matrix" values="0 0 0 0 .5  0 0 0 0 .5  0 0 0 0 .5  .9 .9 0 0 -.25"/></filter>
<filter id="fMottle" filterUnits="userSpaceOnUse" x="0" y="0" width="2048" height="2048"><feTurbulence type="fractalNoise" baseFrequency=".022" numOctaves="5" seed="7" result="n"/><feColorMatrix in="n" type="matrix" values="1.5 0 0 0 -.15  1.5 0 0 0 -.15  1.5 0 0 0 -.15  0 0 0 0 1"/></filter>
<filter id="fBump" filterUnits="userSpaceOnUse" x="0" y="0" width="2048" height="2048"><feTurbulence type="fractalNoise" baseFrequency=".03" numOctaves="5" seed="21" result="n"/><feDiffuseLighting in="n" lighting-color="#ffffff" surfaceScale="2.6" diffuseConstant="1.05"><feDistantLight azimuth="235" elevation="52"/></feDiffuseLighting></filter>
<filter id="fSea" filterUnits="userSpaceOnUse" x="0" y="0" width="2048" height="2048"><feTurbulence type="fractalNoise" baseFrequency=".004 .014" numOctaves="4" seed="5" result="n"/><feColorMatrix in="n" type="matrix" values="0 0 0 0 .55  0 0 0 0 .85  0 0 0 0 1  1.4 0 0 0 -.45"/></filter>
<filter id="fLakeRim" x="-10%" y="-10%" width="120%" height="120%"><feTurbulence type="fractalNoise" baseFrequency=".03" numOctaves="2" seed="13" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="12" xChannelSelector="R" yChannelSelector="G"/></filter>''')
    snow = ("#8e9aa8", "#5a6678", "#ffffff", "#c6d4e6", "#2e3846")
    dark = ("#5b4a44", "#2e2522", None, None, "#150f0d")
    dark_ember = ("#6a524a", "#322826", "#d86a3a", "#8a3a26", "#150f0d")
    rock = ("#8a8c78", "#5d604e", "#f0f4f8", "#c4ccd6", "#363a2c")
    hill = ("#79a648", "#4f7e34", None, None, "#2f4f20")
    for v in range(5):
        d.append(mountain_glyph("mS%d" % v, snow, v))
        d.append(mountain_glyph("mD%d" % v, dark_ember if v % 2 else dark, v))
        d.append(mountain_glyph("mR%d" % v, rock, v))
        d.append(mountain_glyph("mH%d" % v, hill, v))
    greens = [("#2f7a2e", "#2a6f2a", "#3d9a3a", "#7ad05a"), ("#27682f", "#245f2b", "#339044", "#6cc470"), ("#4b8a2a", "#3f7a24", "#5fa832", "#a4dc5e")]
    for i, c in enumerate(greens):
        d.append(round_tree("trH%d" % i, *c))
    elf = [("#176a40", "#135c38", "#1e8450", "#5cc888"), ("#1f7a58", "#1a6a4c", "#26946a", "#6cd6a8"), ("#2f7a2e", "#256c2c", "#388c44", "#8ad06a")]
    for i, c in enumerate(elf):
        d.append(round_tree("trE%d" % i, *c))
    d.append(round_tree("trB0", "#e07ab4", "#d46aa8", "#f092c8", "#ffd2ea", "#6a4a3a"))
    d.append(round_tree("trB1", "#c87ad8", "#b868c8", "#dc92ea", "#f6d0ff", "#6a4a3a"))
    d.append(pine_tree("pnH0", "#1f5a2c", "#2a7a38", "#4aa850"))
    d.append(pine_tree("pnH1", "#18482a", "#216a36", "#3c9650"))
    d.append(pine_tree("pnS", "#1d4a3e", "#2a6a58", "#6ab09a"))
    d.append(pine_tree("pnE", "#146a50", "#1d8a68", "#52c8a0"))
    d.append(dead_tree("dtA", "#2a211c"))
    d.append(dead_tree("dtB", "#4a3a30"))
    d.append(castle_glyph("cHuman", "#aab0ba", "#6a7280", "#2f63c8", "#1d3f8c", "#ffd36a", "#d8352a"))
    d.append(dwarf_hold_glyph("cDwarf"))
    d.append(orc_fort_glyph("cOrc"))
    d.append(elf_spire_glyph("cElf"))
    for r in ("human", "elf", "dwarf", "orc"):
        d.append(village_glyph("v_" + r, r))
    d.append('<g id="burnt"><ellipse cx="0" cy="3" rx="14" ry="3.5" fill="#000" opacity=".35"/>'
             '<polygon points="-11,2 -11,-9 -7,-12 -4,-8 0,-14 4,-9 8,-11 11,-7 11,2" fill="#2e2622"/>'
             '<polygon points="-4,2 -4,-6 0,-9 4,-5 4,2" fill="#120d0b"/>'
             '<path d="M-6 -12L-8 -18M5 -10L7 -16M0 -14L1 -19" stroke="#1a1310" stroke-width="1.6"/>'
             '<circle cx="-1" cy="-4" r="7" fill="url(#gGlowO)"/><path d="M-1 -2C-4 -5 -1 -8 -1 -11C2 -8 3 -5 -1 -2Z" fill="#ff9a2a"/>'
             '<path d="M-1 -2C-2.5 -4 -1 -6 -1 -8C1 -6 1.5 -4 -1 -2Z" fill="#ffe27a"/></g>')
    d.append('<g id="flame"><circle cx="0" cy="-5" r="9" fill="url(#gGlowO)"/><path d="M0 0C-5 -3 -3 -8 -1 -11C-1 -8 1 -9 1 -13C5 -9 5 -3 0 0Z" fill="#ff8a1c"/>'
             '<path d="M0 -1C-2.5 -3 -1.5 -6 0 -8C1 -6 2.5 -4 0 -1Z" fill="#ffe27a"/></g>')
    d.append('<g id="reserve"><circle cx="0" cy="-8" r="13" fill="#e9c860" opacity=".12"/><circle cx="0" cy="-8" r="13" fill="none" stroke="#f0d070" stroke-width="1.5" stroke-dasharray="3 2.5"/>'
             '<path d="M-6 -3H6M-6 -12H6M-5 -13V-2M5 -13V-2" stroke="#f0d070" stroke-width="1.1" fill="none"/></g>')
    d.append('<g id="farm"><ellipse cx="0" cy="2" rx="16" ry="4" fill="#000" opacity=".25"/><rect x="-14" y="-9" width="14" height="10" fill="#efe0b8" stroke="#2a1a0c" stroke-width=".8"/><polygon points="-16,-9 -7,-17 2,-9" fill="#b8452e" stroke="#2a1a0c" stroke-width=".8"/>'
             '<rect x="3" y="-7" width="12" height="8" fill="#a8452e" stroke="#2a1a0c" stroke-width=".8"/><polygon points="1,-7 9,-14 17,-7" fill="#6a3a28" stroke="#2a1a0c" stroke-width=".8"/><rect x="6" y="-4" width="6" height="5" fill="#2a1a0c"/></g>')
    d.append('<g id="windmill"><ellipse cx="0" cy="1" rx="8" ry="2.4" fill="#000" opacity=".3"/><polygon points="-5,0 -3.5,-14 3.5,-14 5,0" fill="#e8d6ac"/>'
             '<polygon points="-5,-14 0,-20 5,-14" fill="#b4472e"/>'
             '<g stroke="#f5ecd0" stroke-width="2.2" stroke-linecap="round"><path d="M0 -13L-10 -21M0 -13L10 -5M0 -13L8 -22M0 -13L-9 -4"/></g>'
             '<g stroke="#8c6a40" stroke-width=".6"><path d="M0 -13L-10 -21M0 -13L10 -5M0 -13L8 -22M0 -13L-9 -4"/></g><circle cx="0" cy="-13" r="1.6" fill="#5a3a22"/></g>')
    d.append('<g id="giant"><ellipse cx="0" cy="2" rx="40" ry="8" fill="#000" opacity=".3"/><circle cx="0" cy="-34" r="50" fill="url(#gGlowW)"/>'
             '<path d="M-9 2C-6 -12 -5 -22 -4 -34L4 -34C5 -22 6 -12 9 2Z" fill="#7a5530"/><path d="M-2 -10C0 -18 0 -28 0 -36L3 -36C3 -26 3 -16 5 -10Z" fill="#a37a44" opacity=".8"/>'
             '<circle cx="-18" cy="-44" r="17" fill="#2e8a38"/><circle cx="18" cy="-44" r="17" fill="#2a8034"/><circle cx="0" cy="-58" r="20" fill="#3aa646"/>'
             '<circle cx="-22" cy="-58" r="12" fill="#45b852"/><circle cx="22" cy="-58" r="12" fill="#3fae4c"/><circle cx="-6" cy="-66" r="11" fill="#7ad05a" opacity=".85"/>'
             '<circle cx="8" cy="-50" r="9" fill="#5cc064" opacity=".8"/><circle cx="-2" cy="-34" r="4" fill="#ffe27a" opacity=".95"/></g>')
    d.append('<g id="rock"><ellipse cx="0" cy="0" rx="4" ry="1.6" fill="#000" opacity=".3"/><polygon points="-4,0 -3,-4 0,-5 3,-3.5 4,0" fill="#5a5048"/><polygon points="0,-5 3,-3.5 4,0 0,0" fill="#3a322c"/></g>')
    d.append('<g id="fall"><path d="M-3 0H3L4.5 16H-4.5Z" fill="url(#gFall)" opacity=".95"/><path d="M-1 1V15M1.2 2V14" stroke="#7cc8e8" stroke-width=".7"/><ellipse cx="0" cy="17" rx="7" ry="2.6" fill="#e8fbff" opacity=".85"/></g>')
    return "\n".join(d)


# ----------------------------------------------------------------------------- the renderer
def spring_glyph(x, y):
    """Source spring in the farmland: a stone-rimmed pool with water welling up."""
    stones = "".join('<ellipse cx="%s" cy="%s" rx="4.2" ry="3" fill="%s" stroke="#3c3a36" stroke-width=".9"/>' % (
        f1(math.cos(math.radians(a)) * 14), f1(math.sin(math.radians(a)) * 9), "#b9b4a8" if i % 2 else "#8f8a80")
        for i, a in enumerate(range(150, 400, 25)))
    return ('<g class="spring" transform="translate(%s %s)"><ellipse rx="14" ry="9" fill="#4cc0e6" stroke="#1c5e8a" stroke-width="2"/>'
            '<ellipse rx="8" ry="5" fill="none" stroke="#e4fbff" stroke-width="1.2"/>%s'
            '<path d="M0 0V-11M0 -8Q-5 -13 -7 -6M0 -8Q5 -13 7 -6" stroke="#e4fbff" stroke-width="1.8" fill="none" stroke-linecap="round"/></g>') % (f1(x), f1(y), stones)


def spiral(limit, step=8):
    """(dx, dy) offsets in growing rings around the wished position, for labels that do not fit there."""
    for rad in range(step, limit + 1, step):
        for k in range(16):
            a = math.pi / 2 + k * math.pi / 8
            yield math.cos(a) * rad, math.sin(a) * rad


def overlaps(r, q):
    return r[0] < q[2] and r[2] > q[0] and r[1] < q[3] and r[3] > q[1]


class MapBuilder:
    def __init__(self, world):
        self.w = world
        self.rng = random.Random(SEED)
        self.P = lambda x, z: world_to_px(x, z)
        self.items = []  # decor (y, svg)
        self.obst = []  # label obstacle rects (x0, y0, x1, y1)
        self.labels = []  # (priority, kind, text, ax, ay, halfw, halfh, fs, style)
        self.land = bytearray(GN * GN)
        self.reg = bytearray(GN * GN)
        self.blk = bytearray(GN * GN)
        self.deco = bytearray(GN * GN)
        self.moor = bytearray(GN * GN)
        self.out = []
        self.svg_after = []

    # ---- grids
    def prep_grids(self):
        w = self.w
        coast_px = [self.P(*p) for p in w["coast"]]
        self.coast_px = coast_px
        fill_poly(self.land, coast_px, 1)
        self.islets_px = []
        for i in w["islets"]:
            pp = [self.P(*p) for p in i["polygon"]]
            self.islets_px.append(pp)
            fill_poly(self.land, pp, 1)
        codes = {"dwarf": 1, "orc": 2, "human": 3, "elf": 4}
        self.polys = {}
        for r in w["regions"]:
            if "polygon" in r:
                self.polys[r["id"]] = [self.P(*p) for p in r["polygon"]]
        rg = bytearray(GN * GN)
        for rid in ("dwarf", "orc", "human", "elf"):
            fill_poly(rg, self.polys[rid], codes[rid])
        fill_poly(rg, self.polys["war"], 5)
        fill_poly(self.moor, self.polys["moor"], 1)
        mid = GN // 2
        for gy in range(GN):
            row = gy * GN
            for gx in range(GN):
                if self.land[row + gx]:
                    v = rg[row + gx]
                    if not v:
                        v = (1 if gx < mid else 2) if gy < mid else (3 if gx < mid else 4)
                    self.reg[row + gx] = v
        self.names = {1: "dwarf", 2: "orc", 3: "human", 4: "elf", 5: "war"}

    def region(self, x, y):
        return self.names.get(gget(self.reg, x, y))

    # ---- obstacles
    def build_obstacles(self):
        w = self.w
        for r in w["rivers"]:
            pts = [self.P(*p) for p in r["points"]]
            stamp_line(self.blk, pts, max(13, r["width"] * SCALE * 1.8 + 5))
        for lk in w["lakes"]:
            x, y = self.P(lk["x"], lk["z"])
            rx, rz = lk["rx"] * SCALE, lk["rz"] * SCALE
            for k in range(0, 360, 6):
                for t in (0.0, 0.3, 0.6, 0.85, 1.05):
                    stamp_disk(self.blk, x + math.cos(math.radians(k)) * rx * t, y + math.sin(math.radians(k)) * rz * t, 18)
        for l in w["lava"]:
            if l["kind"] == "stream":
                stamp_line(self.blk, [self.P(*p) for p in l["points"]], 12)
        vx, vy = self.P(w["volcano"]["x"], w["volcano"]["z"])
        self.vol = (vx, vy)
        stamp_disk(self.blk, vx, vy + 40, 165)
        for r in w["rivers"]:
            src = self.river_source(r)
            if src and self.region(*src) == "human":
                stamp_disk(self.blk, src[0], src[1] - 4, 22)
                self.obst.append((src[0] - 18, src[1] - 14, src[0] + 18, src[1] + 12))
        # icon radii by kind (px)
        self.icon_r = {"castle": 40, "village": 24, "burnt": 17, "surprise": 15, "reserve": 18, "camp": 7}
        for p in w["pois"]:
            x, y = self.P(p["x"], p["z"])
            r = self.icon_r[p["kind"]]
            if p["type"] == "market_town":
                r = 30
            stamp_disk(self.blk, x, y - r * 0.4, r)
        for s in w["spawns"]:
            x, y = self.P(s["x"], s["z"])
            stamp_disk(self.blk, x, y - 12, 20)
        for e in w["extractions"]:
            x, y = self.P(e["x"], e["z"])
            stamp_disk(self.blk, x, y - 8, 17)
        for ch in w["chains"]:
            for ps in ch.get("passes", []):
                x, y = self.P(ps["x"], ps["z"])
                stamp_disk(self.blk, x, y, max(34, ps["width"] * SCALE * 1.9))
        self.hard = bytearray(self.blk)  # without roads
        for r in w["roads"]:
            if r["build"]:
                for a, b in zip(r["points"], r["points"][1:]):
                    stamp_line(self.blk, [self.P(*a), self.P(*b)], {"main": 17, "side": 13, "path": 8}[r["kind"]])

    def free(self, x, y):
        return not gget(self.blk, x, y)

    def spaced(self, x, y):
        return not gget(self.deco, x, y)

    def add(self, y, svg):
        self.items.append((y, svg))

    # ---- decor placement
    def use(self, gid, x, y, s=1.0, flip=False):
        sx = -s if flip else s
        return '<use href="#%s" transform="translate(%s %s) scale(%s %s)"/>' % (gid, f1(x), f1(y), f1(sx) if abs(sx - round(sx)) > 0.001 else int(round(sx)), f1(s) if abs(s - round(s)) > 0.001 else int(round(s)))

    def place_mountains(self):
        w, rng = self.w, self.rng
        # ranges along the chains (passes stay open)
        for ch in w["chains"]:
            pts = [self.P(*p) for p in ch["points"]]
            passes = [self.P(p["x"], p["z"]) + (p["width"] * SCALE,) for p in ch.get("passes", [])]
            for i in range(len(pts) - 1):
                (ax, ay), (bx, by) = pts[i], pts[i + 1]
                L = math.hypot(bx - ax, by - ay)
                if L < 1:
                    continue
                nx, ny = -(by - ay) / L, (bx - ax) / L
                k = max(1, int(L / 5))
                for j in range(k):
                    t = (j + rng.random()) / k
                    cx, cy = ax + (bx - ax) * t, ay + (by - ay) * t
                    off = rng.gauss(0, 12)
                    x, y = cx + nx * off, cy + ny * off + rng.uniform(-3, 3)
                    if not gget(self.land, x, y):
                        continue
                    if any(math.hypot(x - px_, y - py_) < max(24, pw * 1.3) for px_, py_, pw in passes):
                        continue
                    self.try_mountain(x, y, 34 + rng.random() * 18, strong=True)
        # massifs: ridge spines with a tall crest and foothills; the valleys between them stay open
        for rid, spines in self.ridges.items():
            big, low = ("mS", "mR") if rid == "dwarf" else ("mD", "mD")
            for spine in spines:
                n = len(spine)
                for i, (x, y) in enumerate(spine):
                    crest = math.sin(math.pi * (i + 0.5) / n)
                    px_, py_ = x + rng.gauss(0, 4), y + rng.gauss(0, 4)
                    size = 22 + 48 * crest * (0.65 + 0.55 * rng.random())
                    if not self.try_mountain(px_, py_, size, strong=True, pre=big):
                        self.try_mountain(px_, py_, size * 0.6, strong=True, pre=big)
                    for _ in range(2):
                        fx, fy = x + rng.uniform(-28, 28), y + rng.uniform(-18, 24)
                        if self.region(fx, fy) == rid:
                            self.try_mountain(fx, fy, 12 + 13 * rng.random(), pre=low)
        self.valley_decor()

    def valley_decor(self):
        """Valley floors: clumped woods, clearings, boulders; fumaroles and dead groves in the orc lands."""
        rng = random.Random(SEED + 41)
        for _ in range(60000):
            x, y = rng.uniform(0, IMG), rng.uniform(0, IMG * 0.55)
            rid = self.region(x, y)
            if rid not in ("dwarf", "orc") or not gget(self.land, x, y):
                continue
            if not (self.free(x, y) and self.free(x, y - 14) and self.spaced(x, y)):
                continue
            clump = fbm(x / 62.0, y / 62.0, 71 if rid == "dwarf" else 73, 3)
            if rid == "dwarf":
                if clump > 0.63:
                    self.deco_stamp(x, y, 5)
                    self.add(y, self.use("pnS", x, y, 0.75 + rng.random() * 0.45, rng.random() < 0.5))
                elif rng.random() < 0.004:
                    self.deco_stamp(x, y, 8)
                    self.add(y, self.use("rock", x, y, 1.2 + rng.random(), rng.random() < 0.5))
            else:
                if clump > 0.61 and rng.random() < 0.6:
                    self.deco_stamp(x, y, 7)
                    self.add(y, self.use(rng.choice(("dtA", "dtB")), x, y, 0.85 + rng.random() * 0.5, rng.random() < 0.5))
                elif rng.random() < 0.006:
                    self.deco_stamp(x, y, 9)
                    self.add(y, self.use("rock", x, y, 1.0 + rng.random() * 1.2, rng.random() < 0.5))

    def plan_ridges(self):
        rng = random.Random(SEED + 40)
        self.ridges = {}
        boxes = {"dwarf": (0, 0, IMG * 0.52, IMG * 0.55), "orc": (IMG * 0.45, 0, IMG, IMG * 0.52)}
        for rid, (x0, y0, x1, y1) in boxes.items():
            gap = 66.0 if rid == "dwarf" else 98.0
            lean = -0.6 if rid == "dwarf" else 0.55
            spines, used = [], []

            def ok(x, y, others):
                return (self.region(x, y) == rid and gget(self.land, x, y) and not gget(self.moor, x, y) and self.free(x, y)
                        and all(math.hypot(x - a, y - b) >= gap for a, b in others))

            for _ in range(5000):
                x, y = rng.uniform(x0, x1), rng.uniform(y0, y1)
                if not ok(x, y, used):
                    continue
                ang = lean + rng.uniform(-0.45, 0.45)
                halves = []
                for sign in (1, -1):
                    cx, cy, a, pts = x, y, ang, []
                    for _ in range(rng.randrange(4, 11)):
                        a += rng.uniform(-0.3, 0.3)
                        cx += sign * math.cos(a) * 13
                        cy += sign * math.sin(a) * 13
                        if not ok(cx, cy, used):
                            break
                        pts.append((cx, cy))
                    halves.append(pts)
                spine = halves[1][::-1] + [(x, y)] + halves[0]
                if len(spine) >= 5:
                    spines.append(spine)
                    used.extend(spine)
            self.ridges[rid] = spines

    def ground_variation(self):
        """Painted relief under the glyphs: ridge shadows, open valley floors, snow saddles and ash plains."""
        o, rng = self.out, random.Random(SEED + 42)
        for rid, spines in self.ridges.items():
            d = "".join(cr_path(sp) for sp in spines)
            col = "#2c3848" if rid == "dwarf" else "#150c0a"
            o.append('<path d="%s" stroke="%s" stroke-width="44" fill="none" stroke-linecap="round" opacity=".5" filter="url(#fB7)"/>' % (d, col))
            pts = [p for sp in spines for p in sp]
            floors = []
            for _ in range(2600):
                x = rng.uniform(0, IMG * 0.52) if rid == "dwarf" else rng.uniform(IMG * 0.45, IMG)
                y = rng.uniform(0, IMG * 0.53)
                if self.region(x, y) != rid or not gget(self.land, x, y) or any(math.hypot(x - a, y - b) < 42 for a, b in pts):
                    continue
                n = fbm(x / 90.0, y / 90.0, 81, 2)
                if rid == "dwarf":
                    fill = "#7f9a6a" if n > 0.55 else "#eef3f8" if n < 0.42 else "#9aa6ae"
                else:
                    fill = "#8a6e58" if n > 0.53 else "#a08c78" if n < 0.42 else "#5c3a2c"
                floors.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="%s"/>' % (f1(x), f1(y), f1(rng.uniform(11, 26)), f1(rng.uniform(7, 15)), fill))
            o.append('<g opacity=".72" filter="url(#fB4)">%s</g>' % "".join(floors))

    def deco_stamp(self, x, y, r):
        stamp_disk(self.deco, x, y, r)

    def try_mountain(self, x, y, size, strong=False, pre=None):
        if not self.free(x, y):
            return False
        k = size * 0.4
        if not (self.free(x - k, y) and self.free(x + k, y) and self.free(x, y - k * 0.6) and self.free(x, y + k * 0.3)):
            return False  # keeps lakes, rivers and roads clear
        if not all(self.free(x + dx * size, y - dy * size) for dx, dy in ((0, 0.45), (0, 0.8), (-0.25, 0.4), (0.25, 0.4))):
            return False  # the glyph rises above its foot: nothing behind it may be hidden
        if gget(self.reg, x, y) == 5:
            return False
        if not strong and not self.spaced(x, y):
            return False
        if strong and gget(self.deco, x, y) and self.rng.random() < 0.75:
            return False
        r = self.region(x, y)
        if r is None:
            return False
        var = self.rng.randrange(5)
        pre = pre or {"dwarf": "mS", "orc": "mD", "war": "mD", "human": "mR", "elf": "mR"}[r]
        # islets and orc/dwarf use their style; mixed zone near the volcano gets ember mountains
        self.deco_stamp(x, y, size * 0.30)
        self.add(y, self.use("%s%d" % (pre, var), x, y, size / 46.0, self.rng.random() < 0.5))
        return True

    def place_trees(self):
        w, rng = self.w, self.rng
        n = 120000
        for _ in range(n):
            x, y = rng.uniform(0, IMG), rng.uniform(IMG * 0.2, IMG)
            if not gget(self.land, x, y):
                continue
            r = self.region(x, y)
            if r not in ("human", "elf", "war"):
                continue
            if not self.free(x, y) or not self.free(x, y - 16) or not self.spaced(x, y):
                continue
            if r == "war":
                if rng.random() < 0.05:
                    self.deco_stamp(x, y, 8)
                    self.add(y, self.use(rng.choice(("dtA", "dtB")), x, y, 0.9 + rng.random() * 0.6, rng.random() < 0.5))
                continue
            nz = fbm(x / 95.0, y / 95.0, 41 if r == "human" else 43, 3)
            if r == "human":
                fn = self.forest_noise(x, y)
                if fn > self.forest_thr:
                    prob = 0.92
                elif fn > self.forest_thr - 0.015:
                    prob = 0.25
                else:
                    prob = 0.012
            else:
                prob = 0.55 + 0.45 * smoothstep(0.30, 0.50, nz)
                if fbm(x / 110.0, y / 110.0, 91, 2) > 0.64:
                    prob = 0.04  # glade
            if rng.random() > prob:
                continue
            s = 0.78 + rng.random() * 0.55
            if r == "human":
                kind = "pnH%d" % rng.randrange(2) if rng.random() < 0.34 else "trH%d" % rng.randrange(3)
            else:
                q = rng.random()
                if q < 0.10:
                    kind = "trB%d" % rng.randrange(2)
                    s *= 1.15
                elif q < 0.34:
                    kind = "pnE"
                else:
                    kind = "trE%d" % rng.randrange(3)
                s *= 1.12
            self.deco_stamp(x, y, 6.2 * s)
            self.add(y, self.use(kind, x, y, s, rng.random() < 0.5))

    # ---- human farmland: patchwork fields, hedges, farms, pastures; forests only in a few delimited blobs
    def forest_noise(self, x, y):
        return fbm(x / 120.0, y / 120.0, 41, 3)

    def human_land(self):
        o, rng = self.out, random.Random(SEED + 21)
        vals = []
        for _ in range(6000):
            x, y = rng.uniform(0, IMG), rng.uniform(IMG * 0.3, IMG)
            if self.region(x, y) == "human" and gget(self.land, x, y):
                vals.append(self.forest_noise(x, y))
        vals.sort()
        self.forest_thr = vals[int(len(vals) * 0.84)] if vals else 1.0  # about a sixth of the realm is forest
        # forest blob centres for the names
        cand = []
        for gy in range(0, IMG, 12):
            for gx in range(0, IMG, 12):
                if self.region(gx, gy) == "human" and gget(self.land, gx, gy):
                    cand.append((self.forest_noise(gx, gy), gx, gy))
        cand.sort(reverse=True)
        self.forest_names = []
        for n, gx, gy in cand:
            if len(self.forest_names) >= 2:
                break
            if all(math.hypot(gx - a, gy - b) > 190 for a, b in [(c[0], c[1]) for c in self.forest_names]):
                self.forest_names.append((gx, gy))
        ang = math.radians(23)
        ca, sa = math.cos(ang), math.sin(ang)
        S = 27.0
        verts = {}

        def vert(i, j):
            if (i, j) not in verts:
                r = random.Random(i * 7919 + j * 104729 + 5)
                u, v = (i + r.uniform(-0.28, 0.28)) * S, (j + r.uniform(-0.28, 0.28)) * S
                verts[(i, j)] = (1024 + u * ca - v * sa, 1024 + u * sa + v * ca)
            return verts[(i, j)]
        parts = []
        deco = []
        cols_w = ("#e6c552", "#d9b640", "#ecd067")
        cols_p = ("#8a6a46", "#7a5a3a", "#94724c")
        cols_g = ("#8fcf4e", "#6fb83e", "#a5d85c")
        n_field = 0
        farm_cells = []
        stamps = []

        def centre(q):
            return sum(p[0] for p in q) / 4, sum(p[1] for p in q) / 4

        def fits(q):
            cx, cy = centre(q)
            return (0 < cx < IMG and 0 < cy < IMG and self.forest_noise(cx, cy) <= self.forest_thr - 0.015
                    and all(gget(self.land, p[0], p[1]) and self.region(p[0], p[1]) == "human" and not gget(self.hard, p[0], p[1])
                            for p in q + [(cx, cy)]))

        def mid(a, b):
            return (a[0] + b[0]) / 2, (a[1] + b[1]) / 2

        def pieces(q, i, j, depth):
            if fits(q):
                yield i, j, q
            elif depth:
                c = centre(q)
                for k in range(4):
                    yield from pieces([q[k], mid(q[k], q[(k + 1) % 4]), c, mid(q[k], q[k - 1])], i * 3 + k, j * 5 + k, depth - 1)

        def cells():
            """Whole field cells; where a cell does not fit (coast, water, a place), the quarters or sixteenths that do."""
            for i in range(-45, 45):
                for j in range(-45, 45):
                    q = [vert(i, j), vert(i + 1, j), vert(i + 1, j + 1), vert(i, j + 1)]
                    if not (-S < centre(q)[0] < IMG + S and -S < centre(q)[1] < IMG + S):
                        continue
                    yield from pieces(q, i, j, 2)

        for i, j, q in cells():
            cx, cy = centre(q)
            small = math.hypot(q[0][0] - q[2][0], q[0][1] - q[2][1]) < S
            r = random.Random(i * 31 + j * 17 + 3)
            t = fbm(cx / 70.0, cy / 70.0, 77, 2)
            kind = "wheat" if t < 0.38 else "plough" if t < 0.50 else "crop" if t < 0.62 else "meadow" if t < 0.80 else "pasture"
            if r.random() < 0.15:
                kind = r.choice(("wheat", "meadow", "plough"))
            if r.random() < 0.09:
                kind = "orchard"
            if kind == "wheat":
                fill = r.choice(cols_w)
            elif kind == "plough":
                fill = r.choice(cols_p)
            elif kind == "crop":
                fill = r.choice(cols_g)
            elif kind == "orchard":
                fill = "#9ccc5c"
            else:
                fill = r.choice(("#86c850", "#7cc04a", "#92d058"))
            d = "M" + "L".join("%s %s" % (f1(p[0]), f1(p[1])) for p in q) + "Z"
            parts.append('<path d="%s" fill="%s"/>' % (d, fill))
            stamps.append(q)
            furrow = {"wheat": "#b8942e", "plough": "#4e3a24", "crop": "#4f9a30"}.get(kind)
            if furrow:
                lines = []
                for k in range(1, 5):
                    a = (q[0][0] + (q[3][0] - q[0][0]) * k / 5, q[0][1] + (q[3][1] - q[0][1]) * k / 5)
                    b = (q[1][0] + (q[2][0] - q[1][0]) * k / 5, q[1][1] + (q[2][1] - q[1][1]) * k / 5)
                    lines.append("M%s %sL%s %s" % (f1(a[0]), f1(a[1]), f1(b[0]), f1(b[1])))
                parts.append('<path d="%s" stroke="%s" stroke-width="0.9" opacity=".75" fill="none"/>' % ("".join(lines), furrow))
            if small and kind == "orchard":
                kind, fill = "meadow", "#8ccc54"
                parts[-1] = '<path d="%s" fill="%s"/>' % (d, fill)
            if kind in ("meadow", "pasture") and r.random() < 0.7 and not small:
                fl = []
                for _ in range(6):
                    fl.append('<circle cx="%s" cy="%s" r="0.9" fill="%s"/>' % (f1(cx + r.uniform(-9, 9)), f1(cy + r.uniform(-9, 9)), r.choice(("#fff6a0", "#ffffff", "#f6a0c8", "#c8a0f0"))))
                parts.append("".join(fl))
            # border: hedge (green) or fence (brown dashes)
            if r.random() < 0.5:
                parts.append('<path d="%s" fill="none" stroke="#2f6a2a" stroke-width="2.2" stroke-linejoin="round" opacity=".9"/>' % d)
                parts.append('<path d="%s" fill="none" stroke="#5fae48" stroke-width="1" stroke-dasharray="2 1.5" opacity=".9"/>' % d)
            else:
                parts.append('<path d="%s" fill="none" stroke="#6a4a2a" stroke-width="1.1" stroke-dasharray="1.8 1.8"/>' % d)
            if kind == "orchard":
                for u in (0.25, 0.5, 0.75):
                    for v in (0.28, 0.72):
                        tx = (q[0][0] * (1 - u) + q[1][0] * u) * (1 - v) + (q[3][0] * (1 - u) + q[2][0] * u) * v
                        ty = (q[0][1] * (1 - u) + q[1][1] * u) * (1 - v) + (q[3][1] * (1 - u) + q[2][1] * u) * v
                        parts.append('<circle cx="%s" cy="%s" r="3" fill="#3f8a2e" stroke="#24561c" stroke-width=".7"/><circle cx="%s" cy="%s" r=".9" fill="%s"/>' % (
                            f1(tx), f1(ty), f1(tx + 0.8), f1(ty - 0.6), "#e8503a" if (i + j) % 2 else "#ffd04a"))
            if kind == "meadow" and r.random() < 0.18 and not small:
                parts.append('<ellipse cx="%s" cy="%s" rx="6.5" ry="4" fill="#4cc0e6" stroke="#2c6f8a" stroke-width="1.2"/>' % (f1(cx), f1(cy)))
            if kind == "pasture" and not small:
                for _ in range(2):
                    ax, ay = cx + r.uniform(-7, 7), cy + r.uniform(-6, 6)
                    if r.random() < 0.5:
                        deco.append('<g transform="translate(%s %s)"><ellipse rx="3.4" ry="2.2" fill="#f4f4ee" stroke="#3a3a3a" stroke-width=".5"/><circle cx="2.8" cy="-.5" r="1.3" fill="#3a3a3a"/></g>' % (f1(ax), f1(ay)))
                    else:
                        deco.append('<g transform="translate(%s %s)"><ellipse rx="3.6" ry="2.3" fill="#7a4a2a" stroke="#2a1a0a" stroke-width=".5"/><ellipse cx="0" cy="-.4" rx="1.8" ry="1.1" fill="#f0e6d0"/><circle cx="3" cy="-.5" r="1.3" fill="#3a2414"/></g>' % (f1(ax), f1(ay)))
            if kind == "wheat" and r.random() < 0.35 and not small:
                deco.append('<g transform="translate(%s %s)"><ellipse rx="3" ry="2" fill="#d8b040" stroke="#7a5a1a" stroke-width=".6"/><path d="M-3 0A3 3 0 0 1 3 0" fill="#e8c860"/></g>' % (f1(cx + r.uniform(-6, 6)), f1(cy + r.uniform(-5, 5))))
            if not small and r.random() < 0.13 and self.free(cx, cy) and self.free(cx - 12, cy) and self.free(cx + 16, cy) \
                    and all(math.hypot(cx - a, cy - b) > 55 for a, b in farm_cells):
                farm_cells.append((cx, cy))
            n_field += 1
        # no bare green between the fields: tufts, flowers, bushes and hay stacks on the leftover land
        claimed = bytearray(GN * GN)
        for q in stamps:
            fill_poly(claimed, q, 1)
        rm = random.Random(SEED + 23)
        for gy in range(0, IMG, 17):
            for gx in range(0, IMG, 17):
                x, y = gx + rm.uniform(-6, 6), gy + rm.uniform(-6, 6)
                if self.region(x, y) != "human" or not gget(self.land, x, y) or gget(claimed, x, y):
                    continue
                if not self.free(x, y) or self.forest_noise(x, y) > self.forest_thr - 0.015:
                    continue
                q_ = rm.random()
                if q_ < 0.45:
                    deco.append('<path d="M%s %sl-2 -5m2 5v-6m0 6l2 -5" stroke="#3f8a2e" stroke-width="1" fill="none"/>' % (f1(x), f1(y)))
                elif q_ < 0.72:
                    deco.append("".join('<circle cx="%s" cy="%s" r="1.2" fill="%s"/>' % (
                        f1(x + rm.uniform(-5, 5)), f1(y + rm.uniform(-4, 4)), rm.choice(("#fff6a0", "#ffffff", "#f6a0c8", "#ff8a5a"))) for _ in range(4)))
                elif q_ < 0.88:
                    deco.append('<circle cx="%s" cy="%s" r="3.2" fill="#4f9a38" stroke="#2c6424" stroke-width=".8"/><circle cx="%s" cy="%s" r="2.2" fill="#6cb848"/>' % (
                        f1(x), f1(y), f1(x + 2.6), f1(y - 1)))
                else:
                    deco.append('<ellipse cx="%s" cy="%s" rx="3.4" ry="2.3" fill="#e2bc4c" stroke="#7a5a1a" stroke-width=".7"/>' % (f1(x), f1(y)))
        o.append('<g filter="url(#fRough)" opacity=".97">%s</g>' % "".join(parts))
        o.append("<g>%s</g>" % "".join(deco))
        # claim the farmland so trees stay away
        for q in stamps:
            fill_poly(self.blk, q, 1)
        for q_ in farm_cells:
            x, y = q_
            r = random.Random(int(x * 13 + y))
            self.add(y + 120, self.use("farm", x, y + 4, 1.0, r.random() < 0.5))
            if r.random() < 0.3:
                self.add(y + 121, self.use("windmill", x + 14, y + 5, 0.9))
        self.farm_cells = farm_cells
        self.n_field = n_field
        self.field_quads = stamps

    def war_plate_rect(self):
        wp = self.polys["war"]
        wx, wy = sum(p[0] for p in wp) / len(wp), sum(p[1] for p in wp) / len(wp)
        tw = text_w("Grenzbrand (Kriegszone)", 26) + 60
        return wx, wy, tw

    def forest_labels(self):
        wx, wy, tw = self.war_plate_rect()
        self.out.append('<g filter="url(#fShadow)"><rect x="%s" y="%s" width="%s" height="44" rx="6" fill="#3a0c0c" stroke="#e8a23a" stroke-width="3"/></g>' % (f1(wx - tw / 2), f1(wy - 30), f1(tw)))
        self.out.append('<text x="%s" y="%s" text-anchor="middle" font-family="%s" font-weight="700" font-size="26" fill="#ffd9a0" stroke="#1a0606" stroke-width="2" paint-order="stroke">Grenzbrand (Kriegszone)</text>' % (f1(wx), f1(wy + 2), FONT))
        for (x, y), nm in zip(self.forest_names, ("Nordwald", "Eichenwald")):
            self.free_text(nm, x, y, 20, "#e8ffd0", "#143a14", True, 3.0)
        for x, y, nm in self.extra_names:
            self.free_text(nm, x, y, 19, "#fff0d0", "#3a1a0c", True, 3.0)

    def water_city(self, x, y, name):
        """Stilt city on the lake: platforms, houses on piles, jetties, boats."""
        s = []
        rr = random.Random(5)
        spokes = [(-70, -10), (70, -14), (-30, 50), (40, 52), (0, -50)]
        for sx, sy in spokes:
            s.append('<path d="M0 0L%s %s" stroke="#5a4028" stroke-width="7" stroke-linecap="round"/><path d="M0 0L%s %s" stroke="#c8a870" stroke-width="4.4" stroke-linecap="round"/>' % (sx, sy, sx, sy))
        s.append('<ellipse rx="38" ry="22" fill="#6a4c30" stroke="#2a1a0c" stroke-width="1.5"/><ellipse rx="34" ry="19" fill="#b8905a"/>')
        spots = [(-70, -10), (70, -14), (-30, 50), (40, 52), (0, -50), (-52, 28), (58, 24), (-48, -42), (46, -44), (0, 76), (-92, 18), (92, 14)]
        for sx, sy in spots:
            s.append('<ellipse cx="%s" cy="%s" rx="16" ry="9" fill="#6a4c30" stroke="#2a1a0c" stroke-width="1"/><ellipse cx="%s" cy="%s" rx="14" ry="7.4" fill="#c4a070"/>' % (sx, sy + 1, sx, sy))
        for sx, sy in spots + [(0, 0), (-16, -6), (16, 4)]:
            col = rr.choice(("#e8d6ac", "#d8c090", "#f0e2bc"))
            roof = rr.choice(("#3a7ab8", "#b84a32", "#2f9a8a"))
            s.append('<g transform="translate(%s %s)"><rect x="-6" y="-8" width="12" height="9" fill="%s" stroke="#2a1a0c" stroke-width=".8"/><polygon points="-8,-8 0,-16 8,-8" fill="%s" stroke="#2a1a0c" stroke-width=".8"/>'
                     '<path d="M-5 1V6M0 1V6M5 1V6" stroke="#4a3220" stroke-width="1.4"/></g>' % (sx, sy, col, roof))
        s.append('<g transform="translate(0 -6)"><rect x="-8" y="-30" width="16" height="30" fill="#e8dcc0" stroke="#2a1a0c" stroke-width="1"/><polygon points="-11,-30 0,-46 11,-30" fill="#3a7ab8" stroke="#2a1a0c" stroke-width="1"/><path d="M0 -46V-54" stroke="#2a1a0c" stroke-width="1.2"/><path d="M0 -54L8 -51L0 -48Z" fill="#d8352a"/></g>')
        for bx, by, rot in ((-110, 40, 10), (112, 36, -8), (-20, 92, 0), (70, 88, 6), (-100, -34, -12)):
            s.append(self.boat(bx, by, rot))
        self.add(y + 300, '<g transform="translate(%s %s) scale(.85)">%s</g>' % (f1(x), f1(y), "".join(s)))
        self.obst.append((x - 90, y - 50, x + 90, y + 60))
        # the name stands on the lake, at the front of its own platforms
        self.own_rect[name] = self.obst[-1]
        self.labels.append((0, "plate", name, x, y + 36, 40, 0, 17, None))

    def legend_city(self):
        return ['<ellipse rx="26" ry="14" fill="#6a4c30" stroke="#2a1a0c"/><rect x="-8" y="-20" width="16" height="16" fill="#e8d6ac" stroke="#2a1a0c"/><polygon points="-11,-20 0,-34 11,-20" fill="#3a7ab8"/>']

    def boat(self, x, y, rot=0, big=False):
        sc = 1.5 if big else 1.0
        return ('<g transform="translate(%s %s) rotate(%s) scale(%s)"><path d="M-9 0Q0 7 9 0L7 -3H-7Z" fill="#7a4a2a" stroke="#2a1a0c" stroke-width=".9"/><path d="M0 -3V-15" stroke="#2a1a0c" stroke-width="1"/>'
                '<path d="M0 -15L7 -5H0Z" fill="#f4ecd4" stroke="#2a1a0c" stroke-width=".6"/><path d="M-11 3q6 3 12 0" stroke="#e9ffff" stroke-width=".9" fill="none" opacity=".8"/></g>' % (f1(x), f1(y), f1(rot), sc))

    def harbour(self, x, y, name):
        s = []
        for k in range(3):
            px = -26 + k * 26
            s.append('<rect x="%s" y="-3" width="9" height="40" fill="#c8a870" stroke="#2a1a0c" stroke-width="1"/><path d="M%s 4h9M%s 14h9M%s 24h9M%s 34h9" stroke="#5a4028" stroke-width=".8"/>' % (px - 4.5, px - 4.5, px - 4.5, px - 4.5, px - 4.5))
        s.append('<rect x="-34" y="-12" width="70" height="12" fill="#a8845a" stroke="#2a1a0c" stroke-width="1"/>')
        s.append('<g transform="translate(-8 -12)"><rect x="-8" y="-12" width="16" height="12" fill="#e8d6ac" stroke="#2a1a0c" stroke-width=".9"/><polygon points="-10,-12 0,-21 10,-12" fill="#b84a32" stroke="#2a1a0c" stroke-width=".9"/></g>')
        s.append('<g transform="translate(18 -12)"><rect x="-6" y="-9" width="12" height="9" fill="#d8c090" stroke="#2a1a0c" stroke-width=".9"/><polygon points="-8,-9 0,-16 8,-9" fill="#3a7ab8" stroke="#2a1a0c" stroke-width=".9"/></g>')
        s.append(self.boat(-42, 34, 80, True))
        s.append(self.boat(48, 26, -70))
        self.add(y + 250, '<g transform="translate(%s %s)">%s</g>' % (f1(x), f1(y), "".join(s)))
        self.obst.append((x - 56, y - 36, x + 56, y + 46))
        # above or right of the harbour, so the name is not taken for the one of a city below it
        self.own_rect[name] = self.obst[-1]
        self.prefer[name] = [(0, -46 - 36 - 21), (text_w(name, 12) / 2 + 58, -46 - 10)]
        self.labels.append((3, "plate", name, x, y + 46, 30, 6, 12, None))

    def sea_ships(self):
        rr = random.Random(SEED + 30)
        n = 0
        tries = 0
        while n < 9 and tries < 2000:
            tries += 1
            x, y = rr.uniform(60, IMG - 60), rr.uniform(160, IMG - 60)
            if any(gget(self.land, x + dx, y + dy) for dx in (-50, 0, 50) for dy in (-30, 0, 30)):
                continue
            if x < 700 and y > 1500 or 900 < x < 1900 and y > 1900 or x < 660 and y < 130:
                continue
            self.add(y, self.boat(x, y, rr.uniform(-15, 15), big=n % 3 == 0))
            n += 1

    # ---- svg writers
    def poly_path(self, pts):
        return cr_path(pts, closed=True)

    def sea_and_land(self):
        o = self.out
        coast_d = self.poly_path(self.coast_px)
        islet_d = [self.poly_path(p) for p in self.islets_px]
        self.land_d = coast_d + "".join(islet_d)
        o.append('<rect width="2048" height="2048" fill="url(#gSea)"/>')
        o.append('<rect width="2048" height="2048" fill="url(#gSeaGlow)"/>')
        o.append('<rect width="2048" height="2048" filter="url(#fSea)" opacity=".32"/>')
        # wave ticks
        rng = random.Random(SEED + 1)
        wv = []
        for _ in range(520):
            x, y = rng.uniform(0, IMG), rng.uniform(0, IMG)
            if gget(self.land, x, y):
                continue
            l = rng.uniform(8, 18)
            wv.append("M%s %sq%s -4 %s 0" % (f1(x), f1(y), f1(l / 2), f1(l)))
        o.append('<path d="%s" stroke="#8fd0ee" stroke-width="1.2" fill="none" opacity=".35" stroke-linecap="round"/>' % "".join(wv))
        # shallows + surf, ragged
        o.append('<g filter="url(#fRough)">')
        o.append('<path d="%s" fill="none" stroke="#35b6d6" stroke-width="70" stroke-linejoin="round" opacity=".16" filter="url(#fB14)"/>' % self.land_d)
        o.append('<path d="%s" fill="none" stroke="#5ed4e8" stroke-width="30" stroke-linejoin="round" opacity=".38" filter="url(#fB7)"/>' % self.land_d)
        o.append('<path d="%s" fill="none" stroke="#cffaff" stroke-width="12" stroke-linejoin="round" opacity=".85" filter="url(#fB2)"/>' % self.land_d)
        o.append('<path d="%s" transform="translate(0 9)" fill="url(#gCliff)" stroke="#1d1714" stroke-width="2" stroke-linejoin="round"/>' % self.land_d)
        o.append('<path d="%s" transform="translate(0 4)" fill="#5a4a3c" stroke="#2a211c" stroke-width="1.5"/>' % self.land_d)
        o.append('</g>')
        o.append('<defs><clipPath id="landclip"><path d="%s"/></clipPath></defs>' % self.land_d)
        # realm fills
        col = {"dwarf": "#7b8892", "orc": "#4b3b35", "human": "#79b852", "elf": "#3f9c5c", "war": "#6a4a34"}
        o.append('<g filter="url(#fRough)"><g clip-path="url(#landclip)">')
        o.append('<path d="%s" fill="#5c7a48"/>' % self.land_d)
        o.append('<g filter="url(#fRealm)">')
        for rid in ("dwarf", "orc", "human", "elf"):
            d = self.poly_path(self.polys[rid])
            o.append('<path d="%s" fill="%s" stroke="%s" stroke-width="44" stroke-linejoin="round"/>' % (d, col[rid], col[rid]))
        # soft overlap: draw each again with narrower stroke so the first drawn region does not win at borders
        for rid in ("dwarf", "orc", "human", "elf"):
            d = self.poly_path(self.polys[rid])
            o.append('<path d="%s" fill="%s"/>' % (d, col[rid]))
        mp = self.poly_path(self.polys["moor"])
        o.append('<path d="%s" fill="#3d4a32" opacity=".85"/>' % mp)
        wp = self.poly_path(self.polys["war"])
        o.append('<path d="%s" fill="%s" stroke="%s" stroke-width="22"/>' % (wp, col["war"], col["war"]))
        o.append('</g>')
        # texture
        o.append('<rect width="2048" height="2048" filter="url(#fMottle)" style="mix-blend-mode:multiply" opacity=".55"/>')
        o.append('<rect width="2048" height="2048" filter="url(#fBump)" style="mix-blend-mode:soft-light" opacity=".95"/>')
        o.append('<rect width="2048" height="2048" filter="url(#fGrain)" style="mix-blend-mode:overlay" opacity=".5"/>')
        # snow drifts in the dwarf realm
        rng = random.Random(SEED + 2)
        sn = []
        for _ in range(900):
            x, y = rng.uniform(0, IMG * 0.52), rng.uniform(0, IMG * 0.52)
            if self.region(x, y) != "dwarf":
                continue
            if fbm(x / 160.0, y / 160.0, 51, 3) < 0.5:
                continue
            sn.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" transform="rotate(%s %s %s)"/>' % (f1(x), f1(y), f1(rng.uniform(10, 30)), f1(rng.uniform(5, 14)), f1(rng.uniform(-40, 40)), f1(x), f1(y)))
        o.append('<g fill="#f2f6fb" opacity=".75" filter="url(#fB4)">%s</g>' % "".join(sn))
        # ash and scorched ground in the war zone
        pts = []
        for _ in range(500):
            x, y = rng.uniform(IMG * 0.35, IMG * 0.65), rng.uniform(IMG * 0.35, IMG * 0.62)
            if gget(self.reg, x, y) != 5:
                continue
            pts.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="%s"/>' % (f1(x), f1(y), f1(rng.uniform(8, 28)), f1(rng.uniform(5, 14)), rng.choice(("#2c2420", "#3a2a1e", "#4c3626", "#201a18"))))
        o.append('<g opacity=".65" filter="url(#fB4)">%s</g>' % "".join(pts))
        # moor pools
        pools = []
        for _ in range(900):
            x, y = rng.uniform(IMG * 0.6, IMG * 0.95), rng.uniform(IMG * 0.12, IMG * 0.45)
            if not gget(self.moor, x, y) or not gget(self.land, x, y):
                continue
            if fbm(x / 60.0, y / 60.0, 61, 2) < 0.5:
                continue
            pools.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s"/>' % (f1(x), f1(y), f1(rng.uniform(4, 11)), f1(rng.uniform(2, 5))))
        o.append('<g fill="#2b4a48" stroke="#5f7a52" stroke-width="1.2" opacity=".85">%s</g>' % "".join(pools))
        # volcano ash apron and lava cracks
        vx, vy = self.vol
        o.append('<ellipse cx="%s" cy="%s" rx="330" ry="250" fill="#2a1c18" opacity=".55" filter="url(#fB14)"/>' % (f1(vx), f1(vy + 40)))
        cr = []
        rng2 = random.Random(SEED + 3)
        for _ in range(26):
            a = rng2.uniform(0, math.tau)
            r0 = rng2.uniform(120, 160)
            x, y = vx + math.cos(a) * r0, vy + 50 + math.sin(a) * r0 * 0.75
            pts2 = [(x, y)]
            for k in range(rng2.randrange(4, 8)):
                a += rng2.uniform(-0.5, 0.5)
                x += math.cos(a) * rng2.uniform(7, 15)
                y += math.sin(a) * rng2.uniform(5, 11)
                pts2.append((x, y))
            if gget(self.land, pts2[0][0], pts2[0][1]):
                cr.append("M" + "L".join("%s %s" % (f1(a_), f1(b_)) for a_, b_ in pts2))
        o.append('<path d="%s" stroke="#ff7a1c" stroke-width="3" fill="none" opacity=".55" filter="url(#fB2)"/>' % "".join(cr))
        o.append('<path d="%s" stroke="#ffd35a" stroke-width="1" fill="none" opacity=".9"/>' % "".join(cr))
        o.append('</g></g>')
        # coast rocks (outside)
        rocks = []
        pts = self.coast_px
        n = len(pts)
        rr = random.Random(SEED + 4)
        for i in range(n):
            if rr.random() > 0.35:
                continue
            ax, ay = pts[i]
            bx, by = pts[(i + 1) % n]
            L = math.hypot(bx - ax, by - ay) or 1
            for sgn in (1, -1):
                tx, ty = ax + (-(by - ay) / L) * 9 * sgn, ay + ((bx - ax) / L) * 9 * sgn
                if not gget(self.land, tx, ty):
                    rocks.append(self.use("rock", tx, ty + 2, 0.9 + rr.random() * 1.0, rr.random() < 0.5))
                    break
        o.append('<g>%s</g>' % "".join(rocks))

    def river_source(self, river):
        """Pixel position of a river's visible source, or None when it flows out of a lake."""
        sx, sy = self.P(*river["points"][0])
        for l in self.w["lakes"]:
            x, y = self.P(l["x"], l["z"])
            if ((sx - x) / (l["rx"] * SCALE * 1.15)) ** 2 + ((sy - y) / (l["rz"] * SCALE * 1.15)) ** 2 < 1:
                return None
        return sx, sy

    def water_features(self):
        o, w = self.out, self.w
        # lakes
        for lk in w["lakes"]:
            x, y = self.P(lk["x"], lk["z"])
            rx, rz = lk["rx"] * SCALE, lk["rz"] * SCALE
            o.append('<g filter="url(#fLakeRim)">')
            o.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="#e9ffe9" opacity=".7" filter="url(#fB4)"/>' % (f1(x), f1(y), f1(rx + 9), f1(rz + 9)))
            o.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="url(#gLake)" stroke="#2c6f8a" stroke-width="2.5"/>' % (f1(x), f1(y), f1(rx), f1(rz)))
            o.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="url(#gLakeSh)"/>' % (f1(x), f1(y), f1(rx), f1(rz)))
            o.append('</g>')
            rr = random.Random(zlib.crc32(lk["id"].encode()))
            rip = []
            for _ in range(14):
                a, b = rr.uniform(-0.6, 0.6), rr.uniform(-0.6, 0.6)
                cx, cy = x + a * rx, y + b * rz
                rip.append("M%s %sq5 -3 10 0" % (f1(cx - 5), f1(cy)))
            o.append('<path d="%s" stroke="#e9ffff" stroke-width="1.1" fill="none" opacity=".7"/>' % "".join(rip))
        # rivers
        for r in w["rivers"]:
            pts = [self.P(*p) for p in r["points"]]
            wd = max(8.5, r["width"] * SCALE * 2.0)  # wider than before; tapers from the spring to the mouth
            n = len(pts)
            nch = 7
            for k in range(nch):
                i0, i1 = (n - 1) * k // nch, min(n - 1, (n - 1) * (k + 1) // nch + 1)
                sub = pts[i0:i1 + 1]
                if len(sub) < 2:
                    continue
                f = (k + 0.5) / nch
                w_ = wd * (0.3 + 0.7 * f) * (1.25 if k == nch - 1 else 1.0)
                d = cr_path(sub)
                o.append('<path d="%s" stroke="#e4f6d8" stroke-width="%s" fill="none" stroke-linecap="round" stroke-linejoin="round" opacity=".55"/>' % (d, f1(w_ + 7)))
                o.append('<path d="%s" stroke="#1c5e8a" stroke-width="%s" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' % (d, f1(w_ + 3)))
                o.append('<path d="%s" stroke="#4cc0e6" stroke-width="%s" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' % (d, f1(w_)))
                o.append('<path d="%s" stroke="#c4f4ff" stroke-width="%s" fill="none" stroke-linecap="round" stroke-dasharray="6 7" opacity=".8"/>' % (d, f1(w_ * 0.3)))
            ex, ey = pts[-1]
            if not any(math.hypot(ex - self.P(l["x"], l["z"])[0], ey - self.P(l["x"], l["z"])[1]) < l["rx"] * SCALE * 1.1 for l in w["lakes"]):
                o.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="#6fd4f0" stroke="#1c5e8a" stroke-width="1.5" opacity=".9"/>' % (f1(ex), f1(ey), f1(wd * 0.95), f1(wd * 0.7)))
            src = self.river_source(r)
            if src:
                sx, sy = src
                if self.region(sx, sy) == "human":
                    self.add(sy + 3, spring_glyph(sx, sy))
                else:
                    self.add(sy + 3, self.use("fall", sx, sy - 6, 1.9))
                self.springs.append(r["id"])
        # lava
        for l in w["lava"]:
            if l["kind"] != "stream":
                continue
            pts = [self.P(*p) for p in l["points"]]
            d = cr_path(pts)
            wd = max(7, l["width"] * SCALE)
            o.append('<path d="%s" stroke="#ff4a00" stroke-width="%s" fill="none" opacity=".75" filter="url(#fGlow)"/>' % (d, f1(wd * 2.4)))
            o.append('<path d="%s" stroke="#2a0e08" stroke-width="%s" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' % (d, f1(wd + 5)))
            o.append('<path d="%s" stroke="#ff5a14" stroke-width="%s" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' % (d, f1(wd)))
            o.append('<path d="%s" stroke="#ffb53a" stroke-width="%s" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' % (d, f1(wd * 0.55)))
            o.append('<path d="%s" stroke="#fff1a0" stroke-width="%s" fill="none" stroke-linecap="round" stroke-dasharray="9 8" opacity=".85"/>' % (d, f1(wd * 0.2)))

    # ---- roads
    def roads(self):
        o, w = self.o_roads, self.w
        bridges = {}
        for b in w["bridges"]:
            bridges.setdefault(b["road"], []).append(self.P(b["x"], b["z"]))
        groups = {"side": [], "path": [], "main": []}
        tun = []
        shown = []  # drawn data segments in px
        for r in w["roads"]:
            pts = [self.P(*p) for p in r["points"]]
            if not r["build"]:
                continue
            self.drawn_roads.append(r["id"])
            rr = random.Random(zlib.crc32(r["id"].encode()))
            bp = bridges.get(r["id"], [])
            run = []
            mine = self.stub_runs if r["id"].startswith("road2_stub_") else None
            done = len(groups[r["kind"]])
            for i in range(len(pts) - 1):
                (ax, ay), (bx, by) = pts[i], pts[i + 1]
                L = math.hypot(bx - ax, by - ay)
                seg = []
                near_bridge = any(dist_pt_seg(px_, py_, ax, ay, bx, by) < 30 for px_, py_ in bp)
                if L > 20 and not near_bridge and not r.get("serpentine"):
                    nx, ny = -(by - ay) / L, (bx - ax) / L
                    k = 3 if L > 70 else 2 if L > 40 else 1
                    sgn = rr.choice((-1, 1))
                    for j in range(1, k + 1):
                        t = j / (k + 1)
                        amp = sgn * min(0.12 * L, 13.0) * rr.uniform(0.6, 1.2)
                        seg.append((ax + (bx - ax) * t + nx * amp, ay + (by - ay) * t + ny * amp))
                        sgn = -sgn
                seg.append((bx, by))
                run = (run or [(ax, ay)]) + seg
                shown.append((pts[i], pts[i + 1]))
            if run:
                groups[r["kind"]].append(cr_path(run))
            if mine is not None:
                mine.extend(groups[r["kind"]][done:])
            for tp in r.get("tunnels", []):
                q = self.P(*tp)
                if any(dist_pt_seg(q[0], q[1], a[0], a[1], b[0], b[1]) < 8 for a, b in shown):
                    tun.append(q)
        o.append('<g fill="none" stroke-linecap="round" stroke-linejoin="round">')
        o.append('<path d="%s" stroke="#2c1d0e" stroke-width="2.4" opacity=".4"/>' % "".join(groups["path"]))
        o.append('<path d="%s" stroke="#f6e7b4" stroke-width="1.3" stroke-dasharray="1.6 3.2"/>' % "".join(groups["path"]))
        o.append('<path d="%s" stroke="#2c1d0e" stroke-width="4.2" opacity=".5"/>' % "".join(groups["side"]))
        o.append('<path d="%s" stroke="#c9a468" stroke-width="2.4"/>' % "".join(groups["side"]))
        o.append('<path d="%s" stroke="#2c1d0e" stroke-width="7.4" opacity=".6"/>' % "".join(groups["main"]))
        o.append('<path d="%s" stroke="#f3e2ae" stroke-width="5"/>' % "".join(groups["main"]))
        o.append('<path d="%s" stroke="#fff8dc" stroke-width="1.2" stroke-dasharray="7 5" opacity=".7"/>' % "".join(groups["main"]))
        o.append('</g>')
        for tx_, ty_ in tun:
            o.append('<g transform="translate(%s %s)"><path d="M-7 3V-1A7 7 0 0 1 7 -1V3Z" fill="#14100c" stroke="#f3e2ae" stroke-width="1.6"/><path d="M-9 3H9" stroke="#2c1d0e" stroke-width="2"/></g>' % (f1(tx_), f1(ty_)))
        br = []
        for b in w["bridges"]:
            if not b["build"]:
                continue
            x, y = self.P(b["x"], b["z"])
            if not any(dist_pt_seg(x, y, p[0], p[1], q[0], q[1]) < 12 for p, q in shown):
                continue
            fx, fy = self.P(*b["from"])
            tx, ty = self.P(*b["to"])
            ang = math.degrees(math.atan2(ty - fy, tx - fx))
            L = max(16.0, math.hypot(tx - fx, ty - fy) + 8)
            br.append('<g transform="translate(%s %s) rotate(%s)"><rect x="%s" y="-4.6" width="%s" height="9.2" rx="1.5" fill="#6f6254" stroke="#2c241c" stroke-width="1"/>'
                      '<rect x="%s" y="-3" width="%s" height="6" fill="#b4a58c"/><path d="M%s -4.6h%s M%s 4.6h%s" stroke="#463a2e" stroke-width="1.4"/>'
                      '<path d="M%s -3V3M%s -3V3M%s -3V3" stroke="#6f6254" stroke-width=".8"/></g>' % (
                          f1(x), f1(y), f1(ang), f1(-L / 2), f1(L), f1(-L / 2 + 1), f1(L - 2), f1(-L / 2), f1(L), f1(-L / 2), f1(L), f1(-L / 6), "0", f1(L / 6)))
        o.append("".join(br))

    # ---- icons
    def race_col(self, race):
        return {"human": "#3a67b8", "elf": "#2fb39a", "dwarf": "#8a96a8", "orc": "#c8321c", "bandit": "#7a3a2e"}.get(race, "#777")

    def pois(self):
        w = self.w
        rng = self.rng
        important = []
        surprise_glyph = self.surprise_glyphs()
        for p in w["pois"]:
            x, y = self.P(p["x"], p["z"])
            k, t, race = p["kind"], p["type"], p["race"]
            name = fix_text(p["name"])
            if k == "camp":
                c = self.race_col(race)
                self.add(y + 40, '<g transform="translate(%s %s)"><path d="M-4.2 0L0 -7.5L4.2 0Z" fill="%s" stroke="#1c1410" stroke-width=".9" stroke-linejoin="round"/><path d="M0 -7.5L4.2 0H0Z" fill="#000" opacity=".25"/></g>' % (f1(x), f1(y), c))
                continue
            if k == "castle":
                g = {"human": "cHuman", "elf": "cElf", "dwarf": "cDwarf", "orc": "cOrc"}[race]
                s = 1.9 if name in ("Crownkeep", "Lumenhold", "Eisenherz-Schmiede", "Schwarzhauer-Feste") else 1.45
                self.add(y + 200, self.use(g, x, y + 12, s))
                important.append((x, y - 20))
                self.obst.append((x - 36 * s, y - 80 * s, x + 36 * s, y + 18))
                cap = s > 1.6
                self.labels.append((0 if cap else 1, "plate", name, x, y + 16, 34 * s, 8, 16 if cap else 13.5, None))
            elif k == "village":
                s = 1.4 if t == "market_town" else 1.0
                self.add(y + 200, self.use("v_" + race, x, y + 4, s))
                if name == "M\u00fchlfurt":
                    self.add(y + 201, self.use("windmill", x + 25, y + 6, 1.15))
                    self.fields(x - 34, y + 12)
                if name == "\u00c4hrenfeld":
                    self.fields(x + 8, y + 10)
                important.append((x, y - 10))
                self.obst.append((x - 20 * s, y - 28 * s, x + 20 * s, y + 10))
                self.labels.append((2, "plate", name, x, y + 8, 20 * s, 6, 13 if t != "market_town" else 14, None))
            elif k == "burnt":
                self.add(y + 150, self.use("burnt", x, y + 2, 1.0))
                self.smoke.append((x, y - 6, 0.8))
                self.obst.append((x - 13, y - 20, x + 13, y + 5))
                self.labels.append((5, "plate", name, x, y + 4, 14, 5, 10.5, "burnt"))
            elif k == "reserve" and t == "water_city":
                self.water_city(x, y, "Seestadt")
                important.append((x, y - 10))
            elif k == "reserve" and t == "harbour":
                self.harbour(x, y, "Hafen " + name.replace("Hafen ", "").replace(" (Reserve)", ""))
                important.append((x, y - 10))
            elif k == "reserve":
                self.add(y + 120, self.use("reserve", x, y + 8, 1.0))
                self.obst.append((x - 14, y - 22, x + 14, y + 8))
            elif k == "surprise":
                if t == "ancient_tree":
                    self.add(y + 300, self.use("giant", x, y + 6, 1.45))
                    important.append((x, y - 30))
                    self.obst.append((x - 70, y - 140, x + 70, y + 10))
                    self.labels.append((3, "plate", name, x, y + 10, 30, 6, 12, None))
                    continue
                badge = surprise_glyph(t)
                self.add(y + 150, '<g transform="translate(%s %s)">%s</g>' % (f1(x), f1(y - 10), badge))
                important.append((x, y - 10))
                self.obst.append((x - 12, y - 22, x + 12, y + 2))
                self.labels.append((4, "plate", name, x, y + 2, 12, 5, 10.5, None))
        self.important = important

    def fields(self, x, y):
        rr = random.Random(int(x * 7 + y * 13))
        cols = ["#e9c85a", "#d8b445", "#c9a23a", "#e2c060"]
        s = []
        for i in range(5):
            s.append('<polygon points="%s,%s %s,%s %s,%s %s,%s" fill="%s" stroke="#8a6a24" stroke-width=".6"/>' % (
                f1(x + i * 6), f1(y), f1(x + i * 6 + 6), f1(y - 2), f1(x + i * 6 + 6), f1(y + 11), f1(x + i * 6), f1(y + 13), cols[i % 4]))
        self.add(y + 100, "<g>%s</g>" % "".join(s))

    def surprise_glyphs(self):
        base = '<circle r="10.5" fill="#2a2038" stroke="#e8be4a" stroke-width="1.8"/>'
        shapes = {
            "cave": '<path d="M-6 4V-1A6 6 0 0 1 6 -1V4Z" fill="#0c0a10" stroke="#f1e3b8" stroke-width="1.2"/>',
            "mine": '<path d="M-6 -3A7 7 0 0 1 6 -3" stroke="#d0d6de" stroke-width="1.8" fill="none"/><path d="M0 -6V6" stroke="#b07a3a" stroke-width="1.8"/>',
            "wreck": '<path d="M-7 1H7L4 5H-4Z" fill="#a27a46"/><path d="M0 1V-7M0 -6L5 -2H0Z" stroke="#f1e3b8" stroke-width="1.1" fill="#e8dcc0"/>',
            "barrow": '<path d="M-7 4A7 6 0 0 1 7 4Z" fill="#6e8a52" stroke="#f1e3b8" stroke-width="1"/><rect x="-1.4" y="0" width="2.8" height="4" fill="#222"/>',
            "chapel_ruin": '<path d="M-6 5V-3M6 5V-1M-6 -3A6 4 0 0 1 0 -6" stroke="#f1e3b8" stroke-width="2" fill="none"/>',
            "siege_field": '<path d="M-6 6L6 -6M6 6L-6 -6" stroke="#f1e3b8" stroke-width="1.8"/><path d="M-6 -6l2 0M6 -6l-2 0" stroke="#e8be4a" stroke-width="1.6"/>',
            "dragon_bones": '<path d="M-6 4C-6 -4 6 -4 6 4M-3 4C-3 -1 3 -1 3 4" stroke="#f1e3b8" stroke-width="1.5" fill="none"/><circle cx="0" cy="-5" r="2" fill="#f1e3b8"/>',
            "moon_shrine": '<path d="M2 -7A7 7 0 1 0 2 7A9 9 0 1 1 2 -7Z" fill="#dfe9ff"/>',
            "beacon": '<use href="#flame" transform="translate(0 6) scale(.75)"/>',
            "ghost_tower": '<rect x="-3" y="-4" width="6" height="10" fill="#c9b8f0"/><polygon points="-4,-4 0,-9 4,-4" fill="#9a7ae0"/><circle cx="0" cy="-8" r="9" fill="#a078ff" opacity=".28"/>',
            "troll_bridge": '<path d="M-7 3A7 7 0 0 1 7 3" stroke="#f1e3b8" stroke-width="2" fill="none"/><path d="M-7 3H7" stroke="#f1e3b8" stroke-width="1.5"/>',
            "tree_settlement": '<circle cx="0" cy="-2" r="6" fill="#4cc27a"/><rect x="-1" y="2" width="2" height="5" fill="#7a5a3a"/><rect x="-2.6" y="-3.6" width="5.2" height="4" fill="#f6efd0"/><polygon points="-3.6,-3.6 0,-7 3.6,-3.6" fill="#2fa89a"/>',
        }

        def mk(t):
            b = base
            if t == "tree_settlement":
                b = '<circle r="10.5" fill="#1d4a34" stroke="#9be0a8" stroke-width="1.8"/>'
            return b + shapes.get(t, '<circle r="3" fill="#f1e3b8"/>')
        return mk

    def smoke_layer(self):
        o = self.out
        s = []
        rng = random.Random(SEED + 6)
        for (x, y, k) in self.smoke:
            for i in range(6):
                cy = y - i * 9 * k
                cx = x + i * 3.5 * k
                r = (5 + i * 2.8) * k
                g = 90 + i * 20
                s.append('<circle cx="%s" cy="%s" r="%s" fill="rgb(%d,%d,%d)" opacity="%s"/>' % (f1(cx), f1(cy), f1(r), g, g - 4, g - 8, f1(0.62 - i * 0.075)))
        o.append('<g filter="url(#fB4)">%s</g>' % "".join(s))

    def war_zone(self):
        o, w = self.out, self.w
        rng = random.Random(SEED + 7)
        poly = self.polys["war"]
        # plumes
        xs = [p[0] for p in poly]
        ys = [p[1] for p in poly]
        n = 0
        tries = 0
        while n < 9 and tries < 400:
            tries += 1
            x, y = rng.uniform(min(xs), max(xs)), rng.uniform(min(ys), max(ys))
            if gget(self.reg, x, y) != 5 or not self.free(x, y):
                continue
            self.smoke.append((x, y, 1.15))
            self.add(y, self.use("flame", x, y, 0.8))
            n += 1
        # embers and craters
        em = []
        for _ in range(220):
            x, y = rng.uniform(min(xs), max(xs)), rng.uniform(min(ys), max(ys))
            if gget(self.reg, x, y) == 5 and self.free(x, y):
                em.append('<circle cx="%s" cy="%s" r="%s"/>' % (f1(x), f1(y), f1(rng.uniform(0.8, 1.8))))
        o.append('<g fill="#ffa23a" opacity=".85">%s</g>' % "".join(em))
        # front ring: line of fires
        front = [r for r in w["regions"] if r["id"] == "front"][0]
        pts = [self.P(*p) for p in front["polyline"]]
        o.append('<path d="%s" stroke="#ff6a1c" stroke-width="9" fill="none" opacity=".28" filter="url(#fB4)" stroke-dasharray="24 16"/>' % cr_path(pts, closed=True))
        k = 0
        for i in range(len(pts)):
            a, b = pts[i], pts[(i + 1) % len(pts)]
            L = math.hypot(b[0] - a[0], b[1] - a[1])
            m = max(1, int(L / 46))
            for j in range(m):
                t = j / m
                x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
                if self.free(x, y):
                    self.add(y, self.use("flame", x, y, 0.55 + 0.25 * rng.random()))

    def volcano(self):
        vx, vy = self.vol
        cx, cy = vx, vy
        s = []
        s.append('<ellipse cx="%s" cy="%s" rx="200" ry="70" fill="#000" opacity=".4" filter="url(#fB7)" transform="translate(0 150)"/>' % (f1(cx), f1(cy)))
        s.append('<polygon points="%s,%s %s,%s %s,%s %s,%s %s,%s %s,%s %s,%s" fill="#4a3a36"/>' % (
            cx - 190, cy + 150, cx - 120, cy + 60, cx - 66, cy - 6, cx - 30, cy - 40, cx + 30, cy - 40, cx + 70, cy + 4, cx + 190, cy + 150))
        s.append('<polygon points="%s,%s %s,%s %s,%s %s,%s %s,%s" fill="#6a5650"/>' % (
            cx - 190, cy + 150, cx - 120, cy + 60, cx - 66, cy - 6, cx - 30, cy - 40, cx - 8, cy + 150))
        s.append('<polygon points="%s,%s %s,%s %s,%s %s,%s %s,%s" fill="#2a201e" opacity=".75"/>' % (
            cx + 30, cy - 40, cx + 70, cy + 4, cx + 190, cy + 150, cx + 40, cy + 150, cx + 10, cy + 30))
        # ridges
        rr = random.Random(SEED + 8)
        rid = []
        for i in range(11):
            x0 = cx + (i - 5) * 9 + rr.uniform(-3, 3)
            rid.append("M%s %sL%s %s" % (f1(cx + (i - 5) * 4.5), f1(cy - 34), f1(x0 * 1.0 + (i - 5) * 12), f1(cy + 148)))
        s.append('<path d="%s" stroke="#1a1210" stroke-width="1.6" fill="none" opacity=".5"/>' % "".join(rid))
        # lava flows down the flanks
        flows = []
        for k, (a, b) in enumerate([(-14, -92), (8, 50), (22, 112), (-4, -40), (18, 150), (-22, -142), (2, 8), (-8, -60), (14, 84)]):
            flows.append("M%s %sC%s %s %s %s %s %s" % (f1(cx + a * 0.6), f1(cy - 34), f1(cx + a * 1.6), f1(cy + 20), f1(cx + b * 0.7), f1(cy + 70), f1(cx + b), f1(cy + 148)))
        for (sx_, sy_, ex_, ey_) in ((-60, 40, -150, 118), (-60, 40, -100, 150), (50, 60, 120, 120), (50, 60, 80, 150), (-30, 20, -8, 150)):
            flows.append("M%s %sC%s %s %s %s %s %s" % (f1(cx + sx_), f1(cy + sy_), f1(cx + sx_ * 1.1), f1(cy + sy_ + 30), f1(cx + ex_ * 0.9), f1(cy + ey_ - 20), f1(cx + ex_), f1(cy + ey_)))
        d = "".join(flows)
        flank = len(s)
        s.append('<path d="%s" stroke="#ff4a00" stroke-width="9" fill="none" opacity=".6" filter="url(#fGlow)"/>' % d)
        s.append('<path d="%s" stroke="#ff7a1c" stroke-width="4" fill="none" stroke-linecap="round"/>' % d)
        s.append('<path d="%s" stroke="#ffd35a" stroke-width="1.5" fill="none" stroke-linecap="round" stroke-dasharray="10 5"/>' % d)
        s.append('<ellipse cx="%s" cy="%s" rx="62" ry="22" fill="url(#gGlowO)"/>' % (f1(cx), f1(cy - 40)))
        s.append('<ellipse cx="%s" cy="%s" rx="38" ry="12" fill="#3a1208" stroke="#1a0a06" stroke-width="2"/>' % (f1(cx), f1(cy - 40)))
        s.append('<ellipse cx="%s" cy="%s" rx="30" ry="8.5" fill="#ff6a14"/><ellipse cx="%s" cy="%s" rx="19" ry="5" fill="#ffd35a"/>' % (f1(cx), f1(cy - 40), f1(cx + 2), f1(cy - 40)))
        fade = ('<linearGradient id="gFoot" gradientUnits="userSpaceOnUse" x1="0" y1="%s" x2="0" y2="%s"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#000"/></linearGradient>'
                '<mask id="mFoot" maskUnits="userSpaceOnUse" x="0" y="0" width="2048" height="2048"><rect width="2048" height="2048" fill="url(#gFoot)"/></mask>') % (f1(cy + 75), f1(cy + 148))
        body = '<defs>%s</defs><g mask="url(#mFoot)">%s%s</g>%s' % (fade, "".join(s[:flank]), "".join(s[flank:flank + 3]), "".join(s[flank + 3:]))
        self.add(cy + 100, '<g transform="translate(%s %s) scale(.95) translate(%s %s)">%s</g>' % (f1(cx), f1(cy), f1(-cx), f1(-cy), body))
        self.smoke.append((cx + 4, cy - 30, 2.2))
        # sparks
        sp = []
        for _ in range(40):
            a = rr.uniform(0, math.tau)
            r = rr.uniform(4, 60)
            sp.append('<circle cx="%s" cy="%s" r="%s"/>' % (f1(cx + math.cos(a) * r * 0.9), f1(cy - 60 - abs(math.sin(a)) * r), f1(rr.uniform(0.8, 1.8))))
        self.sparks = '<g fill="#ffc050">%s</g>' % "".join(sp)

    def starts_exits(self):
        o, w = self.out, self.w
        self.marker_rects = []  # exit signs and start flags; no label may cover one
        for e in w["extractions"]:
            x, y = self.P(e["x"], e["z"])
            self.obst.append((x - 13, y - 26, x + 13, y + 14))
            self.marker_rects.append(self.obst[-1])
            o.append('<g transform="translate(%s %s)"><circle cy="-11" r="21" fill="url(#gGlowG)"/>'
                     '<rect x="-12" y="-23" width="24" height="24" rx="6" fill="url(#gExit)" stroke="#ffffff" stroke-width="2"/>'
                     '<rect x="-12" y="-23" width="24" height="24" rx="6" fill="none" stroke="#0b3d16" stroke-width=".8" transform="scale(1.1) translate(0 .8)" opacity=".6"/>'
                     '<path d="M0 -19L8 -9H3.6V-2H-3.6V-9H-8Z" fill="#fff"/>'
                     '<text y="11" text-anchor="middle" font-family="%s" font-weight="700" font-size="9.5" fill="#fff" stroke="#0b3d16" stroke-width="2.6" paint-order="stroke">%s</text></g>' % (
                         f1(x), f1(y), FONT, escape(e["tag"])))
        for s in w["spawns"]:
            x, y = self.P(s["x"], s["z"])
            n = int(s["id"].split("_")[1])
            self.obst.append((x - 14, y - 40, x + 26, y + 10))
            self.marker_rects.append(self.obst[-1])
            o.append('<g transform="translate(%s %s)"><ellipse rx="12" ry="4.5" fill="#000" opacity=".4"/><circle r="9.5" fill="none" stroke="#7fb0ff" stroke-width="1.6" stroke-dasharray="3 2.5" transform="scale(1 .45)"/>'
                     '<circle cy="-12" r="24" fill="url(#gGlowB)"/>'
                     '<path d="M0 0V-36" stroke="#fff" stroke-width="5" stroke-linecap="round"/><path d="M0 0V-36" stroke="#4a3220" stroke-width="2.4" stroke-linecap="round"/>'
                     '<path d="M1 -35C8 -38 15 -32 25 -35L25 -22C15 -19 8 -25 1 -22Z" fill="url(#gFlag)" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/>'
                     '<path d="M1 -35C8 -38 15 -32 25 -35L25 -22C15 -19 8 -25 1 -22Z" fill="url(#gFlag)" stroke="#142e78" stroke-width=".8"/>'
                     '<text x="13" y="-24.6" text-anchor="middle" font-family="%s" font-weight="700" font-size="11.5" fill="#fff" stroke="#10286a" stroke-width="2.2" paint-order="stroke">%d</text></g>' % (
                         f1(x), f1(y), FONT, n))

    # ---- labels
    def place_labels(self):
        placed = self.placed
        o = self.out

        def hit(r, own):
            return any(overlaps(r, q) for q in placed + self.obst if q != own)

        # plain labels first collect
        for (prio, kind, text, ax, ay, hw, hh, fs, style) in sorted(self.labels, key=lambda t: (t[0], t[3])):
            if kind == "plate":
                tw = text_w(text, fs)
                W, H = tw + 12, fs + 7
                cand = [(0, hh + 1), (0, -hh - 2 - H - 34 if prio < 2 else -hh - 2 - H - 22), (W / 2 + hw + 2, -H / 2 - 8), (-W / 2 - hw - 2, -H / 2 - 8),
                        (0, hh + 1 + H), (W / 2 + hw, H), (-W / 2 - hw, H), (0, -hh - 2 - H - 42),
                        (W / 2 + hw + 2, -H - 30), (-W / 2 - hw - 2, -H - 30), (W / 2 + hw, H + 16), (-W / 2 - hw, H + 16), (0, hh + 2 * H + 6), (0, -hh - 2 - H - 90)]
                if prio < 2:  # castle names: also slide sideways, so an exit sign cannot push the name off the map
                    cand += [(k * W / 8, hh + 1 + m * H / 2) for m in (0, 2, 4) for k in (-2, 2, -3, 3, -5, 5)]
                cand += [(dx, dy - H / 2) for dx, dy in spiral(128)]
                cand = self.prefer.get(text, []) + cand
                for (dx, dy) in cand:
                    x0, y0 = ax + dx - W / 2, ay + dy
                    r = (x0, y0, x0 + W, y0 + H)
                    if r[0] < 6 or r[2] > IMG - 6 or r[1] < 6 or r[3] > IMG - 6:
                        continue
                    if hit(r, self.own_rect.get(text)):
                        continue
                    placed.append(r)
                    self.text_rects[text] = r
                    o.append(self.plate(r, text, fs, style, tw))
                    break
                else:
                    self.dropped.append(text)

    def plate(self, r, text, fs, style, tw):
        x0, y0, x1, y1 = r
        fill = "url(#gPlate)"
        txt = "#2a1a0c"
        stroke = "#5a3b1a"
        if style == "burnt":
            fill, txt, stroke = "#c9b08a", "#3a1a0c", "#4a2a14"
        return ('<g filter="url(#fShadowS)"><rect x="%s" y="%s" width="%s" height="%s" rx="3.5" fill="%s" stroke="%s" stroke-width="1.5"/>'
                '<rect x="%s" y="%s" width="%s" height="%s" rx="2.4" fill="none" stroke="#a8864a" stroke-width=".6"/></g>'
                '<text x="%s" y="%s" text-anchor="middle" font-family="%s" font-weight="700" font-size="%s" fill="%s" textLength="%s" lengthAdjust="spacingAndGlyphs">%s</text>') % (
            f1(x0), f1(y0), f1(x1 - x0), f1(y1 - y0), fill, stroke, f1(x0 + 2), f1(y0 + 2), f1(x1 - x0 - 4), f1(y1 - y0 - 4),
            f1((x0 + x1) / 2), f1(y1 - 4.5 - fs * 0.05), FONT, f1(fs), txt, f1(tw), escape(text))

    def free_text(self, text, cx, cy, fs, fill, stroke, italic=True, ls=0.0, rot=0, reg=True):
        tw = text_w(text, fs, True) + ls * len(text)
        def box(x, y):
            return (x - tw / 2, y - fs, x + tw / 2, y + fs * 0.35)

        if reg:  # free of icons, flags and other labels; otherwise the nearest free place
            for dx, dy in [(0, 0)] + list(spiral(128)):
                r = box(cx + dx, cy + dy)
                if r[0] >= 6 and r[2] <= IMG - 6 and not any(overlaps(r, q) for q in self.obst + self.placed):
                    cx, cy = cx + dx, cy + dy
                    break
            else:
                self.dropped.append(text)
                return False
        self.placed.append(box(cx, cy))
        self.text_rects[text] = box(cx, cy)
        self.out.append('<text x="%s" y="%s" text-anchor="middle" font-family="%s" font-style="%s" font-weight="700" font-size="%s" letter-spacing="%s" fill="%s" stroke="%s" stroke-width="%s" paint-order="stroke" stroke-linejoin="round"%s>%s</text>' % (
            f1(cx), f1(cy), FONT, "italic" if italic else "normal", f1(fs), f1(ls), fill, stroke, f1(max(2.4, fs * 0.22)),
            (' transform="rotate(%s %s %s)"' % (f1(rot), f1(cx), f1(cy))) if rot else "", escape(text)))
        return True

    def banners(self):
        o, w = self.out, self.w
        names = {"dwarf": ("Zwergenreich", "Zwergengebirge", "#1b3358"), "orc": ("Orkreich", "Aschenmark", "#4a1212"),
                 "human": ("Menschenreich", "Menschenland", "#173a66"), "elf": ("Elfenreich", "Elfenwald", "#0f4a34")}
        rng = random.Random(SEED + 9)
        for rid, (title, sub, deep) in names.items():
            fs = 34
            W = text_w(title, fs) + 96
            H = 62
            poly = self.polys[rid]
            cxm = sum(p[0] for p in poly) / len(poly)
            cym = sum(p[1] for p in poly) / len(poly)
            best, bs = None, -1e9
            for _ in range(1400):
                x, y = rng.uniform(cxm - 330, cxm + 330), rng.uniform(cym - 330, cym + 330)
                ok = all(self.region(x + dx, y + dy) == rid for dx in (-W / 2, 0, W / 2) for dy in (-H / 2, H / 2 + 24))
                if not ok:
                    continue
                r = (x - W / 2, y - H / 2, x + W / 2, y + H / 2 + 26)
                if any(r[0] < q[2] and r[2] > q[0] and r[1] < q[3] and r[3] > q[1] for q in self.obst):
                    continue
                md = min([math.hypot(x - a, y - b) for a, b in self.important] + [400])
                sc = min(md, 260) - 0.12 * math.hypot(x - cxm, y - cym)
                if sc > bs:
                    best, bs = (x, y), sc
            if not best:
                best = (cxm, cym)
            x, y = best
            self.obst.append((x - W / 2, y - H / 2, x + W / 2, y + H / 2 + 26))
            emb = self.emblem(rid)
            o.append('<g filter="url(#fShadow)"><path d="M%s %sH%sL%s %sL%s %sH%sL%s %sZ" fill="url(#gRibbon)" stroke="#d8b25a" stroke-width="3" stroke-linejoin="round"/>'
                     '<path d="M%s %sH%s" stroke="#d8b25a" stroke-width="1" opacity=".7"/>'
                     '<path d="M%s %sH%s" stroke="#d8b25a" stroke-width="1" opacity=".7"/></g>' % (
                         f1(x - W / 2 + 12), f1(y - H / 2), f1(x + W / 2 - 12), f1(x + W / 2), f1(y), f1(x + W / 2 - 12), f1(y + H / 2),
                         f1(x - W / 2 + 12), f1(x - W / 2), f1(y), f1(x - W / 2 + 18), f1(y - H / 2 + 6), f1(x + W / 2 - 18),
                         f1(x - W / 2 + 18), f1(y + H / 2 - 6), f1(x + W / 2 - 18)))
            o.append('<g transform="translate(%s %s)">%s</g>' % (f1(x - W / 2 + 36), f1(y), emb))
            o.append('<text x="%s" y="%s" text-anchor="middle" font-family="%s" font-weight="700" font-size="%s" fill="#f5dc9a" stroke="#0a1426" stroke-width="3" paint-order="stroke" textLength="%s" lengthAdjust="spacingAndGlyphs">%s</text>' % (
                f1(x + 26), f1(y + fs * 0.36), FONT, fs, f1(W - 108), title))
            self.free_text(sub, x, y + H / 2 + 20, 13, "#fff4d0", "#2a1a0c", True, 1.5, reg=False)

    def emblem(self, rid):
        ring = '<circle r="26" fill="#0e1a30" stroke="#e8c866" stroke-width="2.6"/>'
        if rid == "dwarf":
            return ring + ('<g stroke="#8a5a2a" stroke-width="3" stroke-linecap="round"><path d="M-12 12L12 -12M12 12L-12 -12"/></g>'
                           '<path d="M-17 -15L-5 -9L-9 -19Z" fill="#cfd6e0"/><path d="M17 -15L5 -9L9 -19Z" fill="#cfd6e0"/><circle cx="0" cy="0" r="3" fill="#e8c866"/>')
        if rid == "orc":
            return '<circle r="26" fill="#3a0c0c" stroke="#e8c866" stroke-width="2.6"/>' + (
                '<path d="M-13 -8L-19 -18L-8 -13ZM13 -8L19 -18L8 -13Z" fill="#e8d6b0"/><ellipse cy="1" rx="13" ry="14" fill="#c0281c"/>'
                '<path d="M-8 -3L-3 0L-8 2ZM8 -3L3 0L8 2Z" fill="#ffe27a"/><path d="M-7 9L-4 5L0 9L4 5L7 9" stroke="#f4ead0" stroke-width="2" fill="none"/>')
        if rid == "human":
            return ring + ('<path d="M-12 -14H12V2C12 10 5 15 0 17C-5 15 -12 10 -12 2Z" fill="#dfe6f2" stroke="#e8c866" stroke-width="1.4"/>'
                           '<path d="M0 -14V17M-12 0H12" stroke="#2f63c8" stroke-width="3"/><path d="M-9 -17L-5 -12L0 -19L5 -12L9 -17V-12H-9Z" fill="#e8c866"/>')
        return ring + ('<path d="M0 -18C14 -10 14 8 0 18C-14 8 -14 -10 0 -18Z" fill="#46c46a" stroke="#d8f6c0" stroke-width="1.4"/>'
                       '<path d="M0 -15V15M0 -4L7 -10M0 3L-7 -3M0 8L6 3" stroke="#0f4a34" stroke-width="1.5" fill="none"/>')

    # ---- panels
    def panels(self):
        o = self.out
        # title
        o.append('<g filter="url(#fShadow)"><g filter="url(#fParchEdge)"><rect x="18" y="16" width="640" height="104" rx="6" fill="url(#gParch)" stroke="#5a3b1a" stroke-width="4"/></g></g>')
        o.append('<rect x="28" y="26" width="620" height="84" rx="4" fill="none" stroke="#a8864a" stroke-width="1.2"/>')
        o.append('<text x="338" y="74" text-anchor="middle" font-family="%s" font-weight="700" font-size="44" fill="#2a1a0c" textLength="560" lengthAdjust="spacingAndGlyphs">RobelioR \u2013 Die Vier Reiche</text>' % FONT)
        o.append('<text x="338" y="102" text-anchor="middle" font-family="%s" font-style="italic" font-size="19" fill="#5a3b1a">Weltkarte im 2\u00d72-Aufbau \u00b7 Entwurf aus world.json</text>' % FONT)
        self.obst.append((14, 12, 664, 126))
        # legend
        rows = [
            ("castle", "Burg / Hauptstadt"), ("village", "Dorf / Stadt"), ("burnt", "Verbranntes Dorf"), ("camp", "Lager (Banditen, Orks \u2026)"),
            ("surprise", "Besonderer Ort"), ("reserve", "Bauplatz (Reserve)"), ("start", "Startpunkt (1\u201316)"), ("exit", "Ausgang (E1\u2013E30)"), ("city", "Seestadt auf Pf\u00e4hlen"), ("harbour", "Hafen mit Schiffen"),
        ]
        lx, ly, lw = 18, 1440, 420
        lh = 590
        o.append('<g filter="url(#fShadow)"><g filter="url(#fParchEdge)"><rect x="%d" y="%d" width="%d" height="%d" rx="6" fill="url(#gParch)" stroke="#5a3b1a" stroke-width="4"/></g></g>' % (lx, ly, lw, lh))
        o.append('<text x="%d" y="%d" font-family="%s" font-weight="700" font-size="22" fill="#2a1a0c">Legende \u2013 Orte &amp; Wege</text>' % (lx + 18, ly + 34, FONT))
        o.append('<path d="M%d %dH%d" stroke="#a8864a" stroke-width="1.2"/>' % (lx + 16, ly + 44, lx + lw - 16))
        for i, (k, label) in enumerate(rows):
            y = ly + 78 + i * 34
            x = lx + 38
            if k == "castle":
                o.append(self.use("cHuman", x, y + 14, 0.36))
            elif k == "village":
                o.append(self.use("v_human", x, y + 8, 0.7))
            elif k == "burnt":
                o.append(self.use("burnt", x, y + 8, 0.8))
            elif k == "camp":
                o.append('<g transform="translate(%d %d) scale(1.6)"><path d="M-4.2 0L0 -7.5L4.2 0Z" fill="#7a3a2e" stroke="#1c1410" stroke-width=".9"/></g>' % (x, y + 10))
            elif k == "surprise":
                o.append('<g transform="translate(%d %d) scale(.9)">%s</g>' % (x, y + 4, self.surprise_glyphs()("cave")))
            elif k == "reserve":
                o.append(self.use("reserve", x, y + 14, 0.85))
            elif k == "start":
                o.append('<g transform="translate(%d %d) scale(.55)"><path d="M0 0V-36" stroke="#4a3220" stroke-width="3"/><path d="M1 -35C8 -38 15 -32 25 -35L25 -22C15 -19 8 -25 1 -22Z" fill="url(#gFlag)" stroke="#fff" stroke-width="2"/></g>' % (x - 6, y + 14))
            elif k == "city":
                o.append('<g transform="translate(%d %d) scale(.5)">%s</g>' % (x, y + 10, ''.join(self.legend_city())))
            elif k == "harbour":
                o.append('<g transform="translate(%d %d) scale(.5)"><rect x="-30" y="-8" width="60" height="9" fill="#a8845a" stroke="#2a1a0c"/><rect x="-20" y="0" width="8" height="26" fill="#c8a870" stroke="#2a1a0c"/>%s</g>' % (x, y + 6, self.boat(14, 20, 80)))
            elif k == "exit":
                o.append('<g transform="translate(%d %d) scale(.8)"><rect x="-12" y="-12" width="24" height="24" rx="6" fill="url(#gExit)" stroke="#fff" stroke-width="2"/><path d="M0 -8L8 2H3.6V9H-3.6V2H-8Z" fill="#fff"/></g>' % (x, y + 4))
            o.append('<text x="%d" y="%d" font-family="%s" font-size="17" fill="#2a1a0c">%s</text>' % (lx + 82, y + 10, FONT, escape(label)))
        # road samples
        y0 = ly + 78 + len(rows) * 34 + 6
        samples = [("main", "Hauptstra\u00dfe"), ("side", "Nebenstra\u00dfe"), ("path", "Pfad"), ("tunnel", "Tunnel / Pass"), ("bridge", "Br\u00fccke")]
        for i, (k, label) in enumerate(samples):
            y = y0 + i * 26
            if k == "main":
                o.append('<path d="M%d %dH%d" stroke="#2c1d0e" stroke-width="6.2" opacity=".55"/><path d="M%d %dH%d" stroke="#f3e2ae" stroke-width="4"/>' % (lx + 20, y, lx + 66, lx + 20, y, lx + 66))
            elif k == "path":
                o.append('<path d="M%d %dH%d" stroke="#2c1d0e" stroke-width="2.4" opacity=".4"/><path d="M%d %dH%d" stroke="#f6e7b4" stroke-width="1.3" stroke-dasharray="1.6 3.2"/>' % (lx + 20, y, lx + 66, lx + 20, y, lx + 66))
            elif k == "side":
                o.append('<path d="M%d %dH%d" stroke="#2c1d0e" stroke-width="4.2" opacity=".5"/><path d="M%d %dH%d" stroke="#c9a468" stroke-width="2.4"/>' % (lx + 20, y, lx + 66, lx + 20, y, lx + 66))
            elif k == "tunnel":
                o.append('<g transform="translate(%d %d)"><path d="M-7 3V-1A7 7 0 0 1 7 -1V3Z" fill="#14100c" stroke="#a8864a" stroke-width="1.6"/></g>' % (lx + 43, y))
            else:
                o.append('<rect x="%d" y="%d" width="40" height="9" rx="1.5" fill="#6f6254" stroke="#2c241c"/><rect x="%d" y="%d" width="38" height="6" fill="#b4a58c"/>' % (lx + 22, y - 4.5, lx + 23, y - 3))
            o.append('<text x="%d" y="%d" font-family="%s" font-size="16" fill="#2a1a0c">%s</text>' % (lx + 82, y + 5, FONT, escape(label)))
        self.obst.append((lx - 4, ly - 4, lx + lw + 4, ly + lh + 4))
        # compass
        cx, cy = 1912, 1886
        o.append('<g transform="translate(%d %d)" filter="url(#fShadow)"><circle r="86" fill="#f3e4b8" stroke="#5a3b1a" stroke-width="4" opacity=".92"/><circle r="70" fill="none" stroke="#a8864a" stroke-width="1.4"/>'
                 '<path d="M0 -76L10 -10L0 0L-10 -10Z" fill="#b33a2a" stroke="#3a1a0c" stroke-width="1.5"/><path d="M0 76L10 10L0 0L-10 10Z" fill="#f6edd0" stroke="#3a1a0c" stroke-width="1.5"/>'
                 '<path d="M-76 0L-10 10L0 0L-10 -10Z" fill="#f6edd0" stroke="#3a1a0c" stroke-width="1.5"/><path d="M76 0L10 10L0 0L10 -10Z" fill="#b33a2a" stroke="#3a1a0c" stroke-width="1.5"/>'
                 '<path d="M-44 -44L0 0L44 44M44 -44L0 0L-44 44" stroke="#5a3b1a" stroke-width="1.6" opacity=".8"/><circle r="6" fill="#d8b25a" stroke="#3a1a0c" stroke-width="1.5"/>'
                 '<g font-family="%s" font-weight="700" font-size="24" fill="#2a1a0c" text-anchor="middle"><text y="-90" stroke="#f3e4b8" stroke-width="4" paint-order="stroke">N</text><text y="108" stroke="#f3e4b8" stroke-width="4" paint-order="stroke">S</text>'
                 '<text x="-104" y="8" stroke="#f3e4b8" stroke-width="4" paint-order="stroke">W</text><text x="104" y="8" stroke="#f3e4b8" stroke-width="4" paint-order="stroke">O</text></g></g>' % (cx, cy, FONT))
        # scale bar
        L = 6000 * SCALE
        bx, by = 840, 1992
        o.append('<g filter="url(#fShadow)"><g filter="url(#fParchEdge)"><rect x="%d" y="%d" width="%d" height="62" rx="5" fill="url(#gParch)" stroke="#5a3b1a" stroke-width="3.5"/></g></g>' % (bx - 40, by - 30, L + 80))
        for i in range(6):
            o.append('<rect x="%s" y="%d" width="%s" height="10" fill="%s" stroke="#2a1a0c" stroke-width="1.2"/>' % (f1(bx + i * L / 6), by - 6, f1(L / 6), "#2a1a0c" if i % 2 == 0 else "#f6edd0"))
        for i, v in enumerate((0, 2000, 4000, 6000)):
            o.append('<text x="%s" y="%d" text-anchor="middle" font-family="%s" font-weight="700" font-size="14" fill="#2a1a0c">%d</text>' % (f1(bx + i * L / 3), by - 12, FONT, v))
        o.append('<text x="%s" y="%d" text-anchor="middle" font-family="%s" font-style="italic" font-size="13" fill="#5a3b1a">Studs (1 Stud = %s px) \u00b7 Entwurfsma\u00dfstab</text>' % (f1(bx + L / 2), by + 26, FONT, ("%.3f" % SCALE)))
        self.scale_rect = (bx - 44, by - 34, bx + L + 44, by + 36)
        self.compass_rect = (cx - 112, cy - 116, cx + 112, cy + 118)
        self.obst += [self.scale_rect, self.compass_rect]

    def clouds(self):
        rr = random.Random(SEED + 12)
        s = []
        for (cx, cy) in [(1980, 70), (1800, 28), (60, 1500), (1990, 1520), (2010, 700), (30, 900)]:
            for _ in range(7):
                s.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="url(#gCloud)" opacity="%s"/>' % (
                    f1(cx + rr.uniform(-60, 60)), f1(cy + rr.uniform(-25, 25)), f1(rr.uniform(35, 80)), f1(rr.uniform(16, 34)), f1(rr.uniform(.55, .9))))
        self.out.append('<g>%s</g>' % "".join(s))

    def chain_labels(self):
        for ch in self.w["chains"]:
            pts = [self.P(*p) for p in ch["points"]]
            m = pts[len(pts) // 2]
            self.free_text(fix_text(ch["name"]), m[0], m[1], 13, "#f4f0e8", "#232a36", True, 2.0)
        for lk in self.w["lakes"]:
            x, y = self.P(lk["x"], lk["z"])
            self.free_text(fix_text(lk["name"]), x, y + 4, 16, "#e8fbff", "#124a68", True, 1.5)
        vx, vy = self.vol
        self.free_text("Aschenkrone", vx, vy - 108, 19, "#ffe6b0", "#3a0e06", True, 2.0)
        mo = self.polys["moor"]
        self.free_text("Totenmoor", sum(p[0] for p in mo) / len(mo), sum(p[1] for p in mo) / len(mo), 15, "#dfe8c8", "#2a3a22", True, 1.5)

    # ---- assemble
    def build(self):
        self.smoke = []
        self.springs = []
        self.placed = []  # rectangles of labels already set, shared by plates and free texts
        self.text_rects = {}  # label text -> its rectangle
        self.dropped = []
        self.extra_names = []
        self.o_roads = []
        self.stub_runs = []
        self.drawn_roads = []
        self.own_rect = {}  # label text -> obstacle of its own icon, which it may stand on
        self.prefer = {}  # label text -> places tried first
        self.prep_grids()
        self.build_obstacles()
        self.sea_and_land()
        self.plan_ridges()
        self.ground_variation()
        self.water_features()
        self.place_mountains()
        self.human_land()
        self.place_trees()
        self.sea_ships()
        self.roads()
        self.pois()
        self.war_zone()
        self.volcano()
        # labels come last, after all icons registered obstacles
        self.starts_exits_buf = self.out
        head = self.out
        self.out = []
        self.panels()
        panels_svg = "".join(self.out)
        self.out = []
        self.starts_exits()
        starts_exits_svg = "".join(self.out)
        self.out = []
        vx, vy = self.vol
        self.obst.append((vx - 150, vy - 85, vx + 150, vy + 140))  # no banner or plate over the volcano
        wx, wy, tw = self.war_plate_rect()
        self.obst.append((wx - tw / 2, wy - 30, wx + tw / 2, wy + 14))
        self.banners()
        banners_svg = "".join(self.out)
        self.out = []
        self.place_labels()
        self.chain_labels()
        self.forest_labels()
        labels_svg = "".join(self.out)
        self.out = []
        self.clouds()
        clouds_svg = "".join(self.out)
        self.out = []
        self.smoke_layer()
        smoke_svg = "".join(self.out)
        decor = "".join(s for (_, s) in sorted(self.items, key=lambda t: t[0]))
        parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (IMG, IMG, IMG, IMG),
                 "<defs>%s</defs>" % build_defs()]
        parts.append("".join(head))
        parts.append("<g>%s</g>" % "".join(self.o_roads))
        parts.append('<g id="decor">%s</g>' % decor)
        # start and exit stubs again, above trees and castles, so no way to a start or exit is hidden
        stubs = "".join(self.stub_runs)
        parts.append('<g id="stubs" fill="none" stroke-linecap="round" stroke-linejoin="round">'
                     '<path d="%s" stroke="#2c1d0e" stroke-width="3.4" opacity=".6"/>'
                     '<path d="%s" stroke="#fff0bc" stroke-width="1.7" stroke-dasharray="3 3.4"/></g>' % (stubs, stubs))
        parts.append(smoke_svg)
        parts.append(self.sparks)
        parts.append(starts_exits_svg)
        parts.append(banners_svg)
        parts.append(labels_svg)
        parts.append(clouds_svg)
        parts.append('<rect width="2048" height="2048" fill="url(#gVig)"/>')
        parts.append(panels_svg)
        parts.append("</svg>")
        return "\n".join(parts)


# ----------------------------------------------------------------------------- png
def png_size(path):
    with open(path, "rb") as fh:
        head = fh.read(24)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG: " + path)
    return struct.unpack(">II", head[16:24])


def find_edge():
    for c in EDGE_CANDIDATES:
        if os.path.isfile(c):
            return c
    return shutil.which("msedge")


def render_png(svg_path, png_path, timeout=240):
    edge = find_edge()
    if not edge:
        raise RuntimeError("msedge.exe not found")
    prof = tempfile.mkdtemp(prefix="edge-map-")
    try:
        url = "file:///" + svg_path.replace("\\", "/")
        cmd = [edge, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
               "--window-size=%d,%d" % (IMG, IMG), "--user-data-dir=" + prof, "--no-first-run", "--no-default-browser-check",
               "--virtual-time-budget=30000", "--screenshot=" + png_path, url]
        if os.path.exists(png_path):
            os.remove(png_path)
        proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            subprocess.call(["taskkill", "/PID", str(proc.pid), "/T", "/F"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            raise RuntimeError("Edge timed out after %ss" % timeout)
        if not os.path.isfile(png_path):
            raise RuntimeError("Edge wrote no PNG")
        size = png_size(png_path)
        if size != (IMG, IMG):
            raise RuntimeError("PNG is %sx%s, expected %dx%d" % (size[0], size[1], IMG, IMG))
        return size
    finally:
        shutil.rmtree(prof, ignore_errors=True)


def main(argv):
    world = load_world()
    sha = world_sha256()
    builder = MapBuilder(world)
    svg = builder.build()
    print("labels without room:", builder.dropped)
    print("ridges:", {k: len(v) for k, v in builder.ridges.items()})
    svg_path = os.path.join(OUT_DIR, "world_map.svg")
    with open(svg_path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(svg)
    with open(os.path.join(OUT_DIR, "start_points.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(start_points_doc(world, sha), fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    print("svg: %s (%d KB)" % (svg_path, len(svg) // 1024))
    if "--no-png" not in argv:
        png_path = os.path.join(OUT_DIR, "world_map.png")
        print("png:", png_path, render_png(svg_path, png_path))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
