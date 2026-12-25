"""Hub hideout models: campfire, tent, house and its half-size variant cottage (docs/HIDEOUT-MODELS.md: floor plan, runtime contract, module list).

Run (Blender's bundled Python only):
  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/hideout.py -- [--only id,id] [--replace]
  blender --background --factory-startup --disable-autoexec assets/source/hideout-house.blend --python tools/gen/hideout.py -- --beauty
--beauty renders perspective views (and the interiors) of the opened .blend to assets/previews/<id>/ and saves nothing.
Coordinates in studs, Blender axes: x = game x, y = -game z, z = height. Door side = -Y.
"""
import math
import sys
from pathlib import Path
from types import SimpleNamespace

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gv_lib import REPO, Build  # noqa: E402
from hideout_lib import EXT, FLAT, INT, S, Kit, finalize, glass, glow  # noqa: E402
from surprises_hum3 import run  # noqa: E402

GEN = "tools/gen/hideout.py (helpers tools/gen/hideout_lib.py)"
PIVOT = "plot centre at ground level (0,0,0); door/entrance side -Y (game +z)"


def start(aid, title, props=None):
    b = Build(aid, title, max_tris=90000, xy_tol=100.0, props={"eldoria_world": "hub", "eldoria_ground_embed": 0.12, **(props or {})})
    return b, Kit(b, aid)


# ------------------------------------------------------------------ shared pieces
def chest(k, x, y, z, rot=0.0):
    """Stash chest, 4 x 2.5 x 2.5 studs, front -Y before rot. Separate module, pivot at its bottom centre."""
    m = k.b.new_parts()
    for i in range(3):                                         # front and back boards
        for sy in (-1, 1):
            k.box((3.6, 0.22, 0.46), "beam light", (0, sy * 1.0, 0.42 + i * 0.47), bev=0.05, jit=0.02)
    k.box((3.5, 1.9, 1.35), "beam dark", (0, 0, 0.9), bev=0)
    for sx in (-1, 1):
        k.box((0.24, 2.1, 1.42), "beam light", (sx * 1.78, 0, 0.88), bev=0.05)
        for sy in (-1, 1):
            k.box((0.34, 0.34, 1.7), "beam dark", (sx * 1.8, sy * 1.03, 0.85), bev=0.06)

    def lid(r, w, x0, cell, z0=1.62):
        n = 8
        out = [(r * math.cos(math.pi * i / n) * 1.0, r * 0.74 * math.sin(math.pi * i / n)) for i in range(n + 1)]
        return k.slab(out, w, cell, (x0, 0, z0), axis="X", bev=0.04)
    for i in range(3):
        lid(1.12, 1.24, -1.25 + i * 1.25, "beam light")
    for bx in (-1.35, 0, 1.35):
        lid(1.2, 0.3, bx, "soot iron", 1.6)
        k.box((0.3, 0.1, 1.45), "soot iron", (bx, -1.15, 0.85), bev=0.03)
        for zz in (0.35, 0.85, 1.3):
            k.rock((0.14, 0.14, 0.14), "metal ware", (bx, -1.21, zz), jag=0.0)
    k.box((0.75, 0.16, 0.75), "metal ware", (0, -1.2, 1.55), bev=0.05)
    k.box((0.16, 0.1, 0.3), "soot iron", (0, -1.28, 1.48), bev=0.02)
    for sx in (-1, 1):                                         # ring handles and a carved leaf pair (elf)
        k.tube([(sx * 1.98, 0.35 * math.cos(t), 1.0 + 0.3 * math.sin(t)) for t in [i * math.pi / 4 for i in range(8)]], 0.06, "soot iron", 4, True)
        k.leaf(0.8, 0.42, "metal ware", (sx * 0.68, -1.12, 0.45), (0, sx * 18, 0), 0.12)
    k.move(k.since(m), rot=(0, 0, rot), loc=(x, y, z))
    k.module("chest", INT, (x, y, z), "stash", "stash chest; own mesh so the runtime can tag and prompt it")
    sx, sy = (4.0, 2.5) if rot % 180 == 0 else (2.5, 4.0)
    k.col("chest", (sx, sy, 2.5), (x, y, z + 1.25), "chest")


def lantern(k, x, y, z, iron="iron"):
    """Lantern frame around (x, y, z), 0.9 x 0.9 x 1.2; the glow core is made later as its own module."""
    k.cyl(0.46, 0.12, iron, (x, y, z - 0.55), sides=8)
    k.cyl(0.4, 0.1, iron, (x, y, z + 0.36), sides=8)
    k.cyl(0.52, 0.34, iron, (x, y, z + 0.55), sides=8, top=0.1)
    for i in range(4):
        t = math.pi / 4 + i * math.pi / 2
        k.beam((x + 0.36 * math.cos(t), y + 0.36 * math.sin(t), z - 0.55), (x + 0.36 * math.cos(t), y + 0.36 * math.sin(t), z + 0.4), 0.07, 0.07, iron, (1, 0, 0), 0)
    k.tube([(x + 0.14 * math.cos(t), y, z + 0.82 + 0.14 * math.sin(t)) for t in [i * math.pi / 3 for i in range(6)]], 0.035, iron, 4, True)


def lantern_glow(k, x, y, z):
    k.lathe([(0.0, -0.45), (0.2, -0.42), (0.27, -0.1), (0.2, 0.18), (0.0, 0.32)], glow("lantern light", "#FFC46E", 5), (x, y, z), sides=8)


def flame(k, x, y, z, h, r, mat, n, seed=0):
    """Twisted pointed tongues round a centre."""
    for i in range(n):
        t = 2 * math.pi * i / n + seed
        d = 0.0 if i == 0 else r * (0.5 if i % 2 else 0.78)
        hh = h * (1.0 if i == 0 else (0.72 if i % 2 else 0.42) + 0.16 * (i * 5 % 3) / 2)
        pts = [(x + math.cos(t) * d * (1 - 0.5 * s) + 0.16 * r * math.sin(5 * s + i), y + math.sin(t) * d * (1 - 0.5 * s) + 0.16 * r * math.cos(4 * s + i), z + hh * s)
               for s in (0, 0.12, 0.3, 0.55, 0.8, 1.0)]
        rr = r * (0.36 if i == 0 else 0.25)
        k.tube(pts, [rr * 0.45, rr * 0.9, rr, rr * 0.62, rr * 0.28, 0.0], mat, 6)


def horned_skull(k, x, y, z, s, bone, dark):
    """Orc trophy: horned beast skull on a wall, facing -Y."""
    k.slab([(-.55 * s, .5 * s), (-.62 * s, 0), (-.3 * s, -.45 * s), (-.24 * s, -1.0 * s), (.24 * s, -1.0 * s), (.3 * s, -.45 * s), (.62 * s, 0), (.55 * s, .5 * s)],
           0.5 * s, bone, (x, y, z), bev=0.12 * s)
    for sx in (-1, 1):
        k.rock((0.32 * s, 0.2 * s, 0.3 * s), dark, (x + sx * 0.32 * s, y - 0.24 * s, z), jag=0.05, rot=(0, 0, 0))
        k.tube([(x + sx * a * s, y + yy * s, z + zz * s) for a, yy, zz in ((.45, 0, .35), (.95, -.08, .45), (1.35, -.2, .8), (1.45, -.3, 1.3))],
               [.2 * s, .17 * s, .11 * s, 0], bone, 6)
    k.box((0.16 * s, 0.12 * s, 0.4 * s), dark, (x, y - 0.24 * s, z - 0.6 * s), bev=0.02)


PELT = [.05, .09, .12, .3, .8, .72, .46, .42, .44, .5, .82, .74, .34, .24, .26, .12]      # half width, tail to nose


def pelt(k, x, y, z, w, length, cell, rot=0.0):
    """Animal hide lying on the floor, a little wavy."""
    m = k.b.new_parts()
    n = len(PELT) - 1
    k.shell(lambda u, v: ((2 * u - 1) * PELT[round(v * n)] * w, (2 * v - 1) * length, .02 + .05 * math.sin(v * 17 + u * 6) ** 2), 6, n, lambda u, v: (0, 0, .1), cell)
    k.move(k.since(m), rot=(0, 0, rot), loc=(x, y, z))


def stone_run(k, a0, a1, place, h, d, cell="rock", step=2.6, z=0.0, courses=1):
    """Dry-laid stones between a0 and a1; place(a, z) -> (loc, yaw)."""
    for c in range(courses):
        a = a0 - (step * 0.4 if c % 2 else 0)
        while a < a1 - 0.3:
            w = step * k.rng.uniform(0.75, 1.3)
            lo, hi = max(a, a0), min(a + w, a1)
            if hi - lo > 0.5:
                loc, yaw = place((lo + hi) / 2, z + (c + 0.5) * h / courses)
                k.box((hi - lo - 0.05, d * k.rng.uniform(0.9, 1.12), h / courses * k.rng.uniform(0.94, 1.02)), cell, loc, (0, 0, yaw), 0.16, 0.07)
            a += w


# ------------------------------------------------------------------ campfire
def campfire():
    b, k = start("hideout-campfire", "Hideout campfire")
    r = k.rng
    # ring: dressed dwarf stones, one carved with a rune, on an ash bed
    k.lathe([(0.0, 0.0), (3.1, 0.0), (2.9, 0.22), (1.6, 0.34), (0.0, 0.42)], "stone dark", (0, 0, 0), sides=14)
    for i in range(11):
        t = 2 * math.pi * i / 11
        h = r.uniform(1.0, 1.55)
        k.box((1.75, 1.35, h), "rock", (3.35 * math.cos(t), 3.35 * math.sin(t), h / 2 - 0.05), (r.uniform(-5, 5), r.uniform(-4, 4), math.degrees(t) + 90), 0.26, 0.14)
        if i % 2:
            k.rock((0.7, 0.6, 0.5), "stone dark", (4.35 * math.cos(t + .25), 4.35 * math.sin(t + .25), 0.12), detail=1)
    for i, (dx, dz) in enumerate(((-.18, .0), (.18, .0), (0, .3), (0, -.3))):
        k.box((0.09, 0.12, 0.5), "iron", (dx, -4.06, 0.68 + dz * 0.6), (0, 45 if i in (1, 3) else -45, 0), 0.0)
    for i in range(9):
        t = r.uniform(0, 6.28)
        k.rock((0.55, 0.45, 0.35), "stone dark", (1.7 * math.cos(t), 1.7 * math.sin(t), 0.42))
    k.module("fire-ring", EXT, role="structure", note="ring stones, ash bed; one stone carved with a dwarf rune")
    for i in range(7):                                          # log tipi
        t = 2 * math.pi * i / 7 + 0.2
        k.log((2.0 * math.cos(t), 2.0 * math.sin(t), 0.35), (-0.3 * math.cos(t), -0.3 * math.sin(t), 1.9 + 0.12 * (i % 3)), 0.28, "oak dark", 7)
    for i, (x, y, a) in enumerate(((4.9, 4.7, 25), (5.2, 5.4, 18), (5.0, 5.05, 22))):   # firewood stack
        d = Vector((math.cos(math.radians(a)), math.sin(math.radians(a)), 0)) * 1.4
        c = Vector((x, y, 0.36 if i < 2 else 0.95))
        k.log(c - d, c + d, 0.36, "oak dark", 8)
    k.module("logs", EXT, role="structure")
    # seats: half-split logs on cradles, one under an orc hide
    for n, (cx, cy, a, cell) in enumerate(((5.7, -2.6, 68, "oak dark"), (-3.6, -5.45, 17, "oak dark"))):
        d = Vector((math.cos(math.radians(a)), math.sin(math.radians(a)), 0))
        c = Vector((cx, cy, 0.86))
        k.log(c - d * 2.0, c + d * 2.0, 0.66, cell, 10, wob=0.03)
        for s in (-1, 1):
            q = c + d * 1.2 * s
            k.log((q.x - d.y * .8, q.y + d.x * .8, .22), (q.x + d.y * .8, q.y - d.x * .8, .22), 0.24, "oak dark", 6)
        k.log(c + d * 1.4 + Vector((0, 0, .5)), c + d * 1.55 + Vector((-d.y * .5, d.x * .5, 1.05)), 0.16, "oak dark", 6)
    k.module("seats", EXT, role="structure")
    # hide over the second seat, tripod with cauldron, trophy stake
    d = Vector((math.cos(math.radians(17)), math.sin(math.radians(17)), 0))
    n = Vector((-d.y, d.x, 0))
    c = Vector((-3.75, -5.5, 0.86))

    def hide(u, v):
        t = (v - 0.5) * 3.7
        w = 0.95 + 0.12 * math.sin(v * 9 + 1) - 0.25 * abs(2 * u - 1) ** 3
        return c + d * ((u - 0.5) * 2 * w) + n * (0.73 * math.sin(t)) + Vector((0, 0, 0.73 * math.cos(t) if abs(t) < 1.57 else -0.42 * (abs(t) - 1.57)))
    k.shell(hide, 6, 14, lambda u, v: n * (0.1 * math.sin((v - 0.5) * 3.7)) + Vector((0, 0, 0.1)), "leather")
    top = Vector((0, 0, 7.0))
    for i in range(3):
        t = 2 * math.pi * i / 3 + 0.55
        foot = Vector((4.55 * math.cos(t), 4.55 * math.sin(t), -0.05))
        k.tube([foot, foot.lerp(top, 0.5) + Vector((0.08, -0.06, 0)), foot.lerp(top, 1.13)], [0.2, 0.17, 0.12], "beam dark", 7)
    for i in range(3):
        k.tube([(0.3 * math.cos(t), 0.3 * math.sin(t), 6.86 + i * 0.13) for t in [j * math.pi / 4 for j in range(8)]], 0.075, "fabric c", 4, True)
    for i in range(8):                                          # chain and hook
        k.box((0.16, 0.07, 0.3) if i % 2 else (0.07, 0.16, 0.3), "soot iron", (0, 0, 6.7 - i * 0.24), bev=0.03)
    k.lathe([(0.0, 3.42), (0.55, 3.45), (0.98, 3.85), (1.06, 4.3), (0.9, 4.62), (1.02, 4.74), (0.9, 4.76), (0.78, 4.6), (0.0, 4.52)], "soot iron", (0, 0, 0), sides=14)
    k.tube([(0.96 * math.cos(t), 0, 4.62 + 0.62 * math.sin(t)) for t in [math.pi * i / 8 for i in range(9)]], 0.055, "soot iron", 5)
    for sx in (-1, 1):
        k.leaf(0.55, 0.34, "metal ware", (sx * 0.34, -1.03, 3.95), (-6, sx * 20, sx * 18), 0.08)
    k.tube([(6.2, 0.9, -0.05), (6.15, 0.9, 2.0), (6.25, 0.95, 4.1)], [0.2, 0.17, 0.14], "beam dark", 7)
    horned_skull(k, 6.2, 0.62, 4.0, 0.95, "plaster wall", "soot iron")
    for i in range(3):
        k.tube([(6.2, 0.9, 3.0 - i * .05), (6.2 + (i - 1) * 0.3, 0.68, 2.4), (6.2 + (i - 1) * 0.36, 0.7, 1.9 - 0.2 * (i % 2))], [0.05, 0.05, 0.03], "leather", 4)
        k.rock((0.22, 0.16, 0.3), "plaster wall", (6.2 + (i - 1) * 0.36, 0.7, 1.8 - 0.2 * (i % 2)))
    k.module("camp-gear", INT, role="prop", note="tripod and cauldron, hide-covered seat, orc skull stake; elf leaves on the cauldron")
    chest(k, -5.6, 4.4, 0.0)
    flame(k, 0, 0, 0.45, 2.9, 1.9, glow("flame", "#FF6410", 1.0), 11)
    k.module("flame", FLAT, (0, 0, 0.45), "flame", "outer flame; Neon; may be scaled or replaced by particles")
    flame(k, 0, -0.05, 0.4, 2.1, 1.3, glow("flame core", "#FFC23C", 1.2), 8, 0.4)
    k.module("flame-core", FLAT, (0, 0, 0.45), "flame")
    k.col("ring", (7.6, 7.6, 1.3), (0, 0, 0.65), "fire-ring")
    k.col("seat 1", (4.0, 1.4, 1.5), (5.7, -2.6, 0.75), "seats", (0, 0, 68))
    k.col("seat 2", (4.0, 1.4, 1.6), (-3.6, -5.45, 0.8), "seats", (0, 0, 17))
    k.col("firewood", (3.0, 1.6, 1.3), (5.05, 5.05, 0.65), "logs", (0, 0, 22))
    contract = {"stage": "campfire", "stash": {"module": "chest", "bottomCentre": [-5.6, 0, -4.4], "size": [4, 2.5, 2.5]},
                "lights": [{"module": "flame", "position": [0, 1.3, 0], "color": [255, 170, 80], "brightness": 2, "range": 28}]}
    return b, k, contract, (9, 8), {"description": "Hideout stage 1: campfire in a dressed stone ring with log tipi, tripod and cauldron, two log seats, firewood, skull stake and stash chest.",
                                    "nocol": ["flame", "tripod, cauldron and stake", "small stones"]}


# ------------------------------------------------------------------ tent
def tent():
    b, k = start("hideout-tent", "Hideout tent")
    r = k.rng
    HW, RISE, HL = 5.5, 6.7, 7.0

    def canvas(u, v):
        y = -HL + 2 * HL * u
        s = 2 * v - 1
        a = abs(s)
        ridge = RISE - 0.35 * (1 - (y / HL) ** 2)
        x = HW * a * (1 + 0.05 * a) - 0.28 * math.sin(math.pi * a)
        z = ridge * (1 - a) - 0.42 * math.sin(math.pi * a) + 0.05 * a * abs(math.sin(u * math.pi * 4))
        x += 0.16 * a * math.sin(u * math.pi * 8)
        return (math.copysign(x, s), y, max(z, 0.0))

    def off(u, v):
        s = 2 * v - 1
        w = max(-1.0, min(1.0, s * 5))
        return (0.13 * w * 0.76, 0, 0.13)
    k.shell(canvas, 24, 18, off, "fabric c", ("fabric b", lambda u, v: abs(2 * v - 1) > 0.86 or u < 0.045 or u > 0.955))
    # ridge band: laced leather cap, hides sewn on as patches (orc)
    k.shell(lambda u, v: Vector(canvas(0.01 + 0.98 * u, 0.5 + (v - 0.5) * 0.12)) + Vector((0, 0, 0.12)), 16, 4, lambda u, v: (0, 0, 0.1), "leather")
    for u0, u1, v0, v1 in ((0.52, 0.72, 0.62, 0.80), (0.18, 0.34, 0.20, 0.36), (0.66, 0.80, 0.24, 0.37)):
        k.shell(lambda u, v, a=(u0, u1, v0, v1): Vector(canvas(a[0] + (a[1] - a[0]) * u + 0.012 * math.sin(v * 7), a[2] + (a[3] - a[2]) * v + 0.008 * math.sin(u * 9))) + Vector(off(0, a[2])) * 0.6,
                4, 4, lambda u, v, a=v0: Vector(off(0, a)) * 0.75, "leather")

    def back(u, v):
        s = 1.0 - 0.95 * v
        x, _y, z = canvas(1.0, 0.5 + s / 2)
        return ((2 * u - 1) * (x + 0.06), HL - 0.25 + 0.3 * math.sin(math.pi * v) * (1 - (2 * u - 1) ** 2), max(z + 0.04, 0.0))
    k.shell(back, 8, 8, lambda u, v: (0, 0.12, 0), "fabric c", ("fabric b", lambda u, v: v < 0.13))
    k.module("canvas", INT, role="structure", note="sagging cream canvas, red hem, leather ridge cap, sewn hide patches (orc)")
    for sx in (-1, 1):                                          # flaps gathered to the sides
        def flap(u, v, sx=sx):
            s = 1.0 - 0.94 * v
            x, _y, z = canvas(0.0, 0.5 + s / 2)
            tie = 0.62 if abs(v - 0.42) < 0.07 else 1.0
            w = min(x * 0.45, (1.9 * tie) * (0.45 + 0.75 * abs(v - 0.42) ** 0.7))
            return (sx * (x - 0.06 - u * w), -HL + 0.18 + 0.2 * math.sin(u * 13 + v * 2) * (0.3 + 0.7 * (1 - v)) - 0.1 * u, max(z - 0.05, 0.06))
        k.shell(flap, 8, 10, lambda u, v: (0, 0.1, 0), "fabric b")
        x, _y, z = canvas(0.0, 0.5 + (1 - 0.94 * 0.42) / 2)
        k.tube([(sx * (x - 0.5) + 0.62 * math.cos(t), -HL + 0.15 + 0.42 * math.sin(t), z) for t in [i * math.pi / 4 for i in range(8)]], 0.09, "leather", 4, True)
    k.module("flaps", INT, role="door", note="entrance flaps, tied open")
    # frame, ropes, pegs
    for y in (-HL + 0.45, HL - 0.6):
        for sx in (-1, 1):
            k.tube([(sx * 5.05, y, 0.0), (sx * 2.4, y, 3.4), (-sx * 0.75, y + 0.16 * sx, 7.75)], [0.22, 0.2, 0.14], "beam dark", 7)
        for i in range(3):
            k.tube([(0.36 * math.cos(t), y + 0.42 * math.sin(t), 6.75 + i * 0.14) for t in [j * math.pi / 3 for j in range(6)]], 0.08, "fabric c", 4, True)
    k.tube([(0, -HL - 0.7, 6.55), (0, 0, 6.12), (0, HL + 0.7, 6.55)], [0.2, 0.22, 0.2], "beam dark", 7)
    for sx in (-1, 1):                                          # carved leaf finials on the front poles (elf)
        k.leaf(1.05, 0.55, "beam light", (sx * 0.72, -HL + 0.42, 7.55), (0, sx * 20, 0), 0.26)
    for sx in (-1, 1):
        for y in (-6.2, -2.1, 2.1, 6.2):
            u = (y + HL) / (2 * HL)
            p = canvas(u, 0.5 + sx * 0.36)
            q = (sx * 6.7, y * 1.05, 0.35)
            k.tube([(p[0] + sx * 0.12, p[1], p[2] + 0.12), ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2, (p[2] + q[2]) / 2 - 0.1), q], 0.05, "fabric c", 4)
            k.beam((sx * 6.5, y * 1.05, -0.05), (sx * 6.95, y * 1.05, 0.95), 0.26, 0.26, "beam dark", (0, 1, 0), 0.05)
    k.module("frame", INT, role="structure", note="crossed poles with leaf finials (elf), ridge pole, ropes, pegs")
    # dressed stones weighing down the hem (dwarf) and a small stone lamp step
    for sx in (-1, 1):
        for y in (-5.4, -3.5, -0.4, 0.9, 3.8, 5.3):
            h = r.uniform(0.5, 0.8)
            k.box((0.9, r.uniform(1.0, 1.5), h), "floor stone", (sx * 5.95, y + r.uniform(-.2, .2), h / 2 - 0.04), (0, 0, r.uniform(-15, 15)), 0.16, 0.09)
    for i in range(4):
        k.box((1.5, 1.1, 0.24), "floor stone", (-2.4 + 1.6 * i, -7.9 + 0.16 * (i % 2), 0.08), (0, 0, r.uniform(-8, 8)), 0.07, 0.07)
    k.module("stones", INT, role="structure", note="dressed dwarf stones on the hem and a stone threshold")
    # inside: rug, bedroll, pelt, stool, pack, pot
    k.box((9.8, 11.8, .12), "rug", (0, .1, .06), bev=0)
    k.shell(lambda u, v: (-3.6 + 2.6 * u, -0.6 + 5.6 * v, 0.1 + min(1, 6 * v, 6 * (1 - v)) * 0.5 * math.sin(math.pi * min(1, max(0, u))) ** 0.5 + 0.06 * math.sin(v * 16 + u * 3)), 8, 10, lambda u, v: (0, 0, 0.16), "fabric a")
    k.shell(lambda u, v: (-3.75 + 2.9 * u, -0.9 + 2.9 * v, 0.14 + min(1, .1 + 5 * v) * 0.62 * math.sin(math.pi * min(1, u)) ** 0.5 + 0.05 * math.sin(v * 9 + u * 6)), 8, 6, lambda u, v: (0, 0, 0.14), "leather")
    k.lathe([(0, -1.0), (0.3, -0.95), (0.45, -0.5), (0.48, 0.5), (0.3, 0.95), (0, 1.0)], "fabric c", (-2.3, 4.7, 0.95), (0, 90, 0), 8)
    k.cyl(0.8, 0.22, "tabletop", (2.5, 1.6, 1.3), sides=10, bev=0.05)
    for i in range(3):
        t = 2 * math.pi * i / 3
        k.beam((2.5 + .7 * math.cos(t), 1.6 + .7 * math.sin(t), 0.05), (2.5 + .35 * math.cos(t), 1.6 + .35 * math.sin(t), 1.25), 0.2, 0.2, "beam dark", (1, 0, 0), 0.04)
    k.lathe([(0, 0), (.26, 0), (.36, .25), (.24, .5), (.3, .6), (.2, .58), (0, .5)], "metal ware", (2.5, 1.5, 1.41), sides=9)
    k.lathe([(0, 0), (.8, .05), (.95, .7), (.8, 1.35), (.35, 1.6), (.42, 1.8), (0, 1.75)], "leather", (2.9, 4.6, 0.1), sides=9)
    k.module("interior", INT, role="prop", note="rug, bedroll with pelt, pillow, stool with cup, pack")
    # lantern post with trophy
    k.tube([(-3.6, -10, -0.05), (-3.62, -10.02, 2.4), (-3.6, -10, 4.55)], [0.26, 0.21, 0.18], "beam dark", 8)
    k.beam((-3.6, -10.45, 4.55), (-3.6, -9.55, 4.55), 0.9, 0.12, "beam dark", (0, 0, 1), 0.03)
    for i in range(5):
        t = 2 * math.pi * i / 5
        k.rock((0.75, 0.6, 0.6), "floor stone", (-3.6 + 0.5 * math.cos(t), -10 + 0.5 * math.sin(t), 0.16))
    lantern(k, -3.6, -10, 5.2, "soot iron")
    horned_skull(k, -3.6, -10.36, 3.2, 0.55, "plaster wall", "soot iron")
    k.module("lantern-post", INT, role="structure", note="post with lantern frame and a small skull (orc)")
    chest(k, 3.4, -10, 0.0, -90)
    lantern_glow(k, -3.6, -10, 5.2)
    k.module("lantern-glow", FLAT, (-3.6, -10, 5.2), "flame")
    slope = math.degrees(math.atan2(6.6, 5.5))
    for sx in (-1, 1):
        k.col(f"canvas {sx}", (8.4, 14, 0.4), (sx * 2.75, 0, 3.2), "canvas", (0, sx * slope, 0))
    for i in range(4):
        k.col(f"back {i}", (11 * (1 - (i + .5) / 4), 0.4, 1.65), (0, 6.85, 0.83 + 1.65 * i), "canvas")
    k.col("lantern post", (0.6, 0.6, 5.8), (-3.6, -10, 2.9), "lantern-post")
    k.free += [("tent entrance body (x +-1.2, y 0.4..3.2)", (-1.2, -7.6, 0.4), (1.2, -5.0, 3.2), ()),
               ("tent entrance head (x +-0.6, y 3.2..5.0)", (-0.6, -7.6, 3.2), (0.6, -5.0, 5.0), ("flaps",))]
    contract = {"stage": "tent", "stash": {"module": "chest", "bottomCentre": [3.4, 0, 10], "size": [2.5, 2.5, 4], "rotY": "quarter turn"},
                "lights": [{"module": "lantern-glow", "position": [-3.6, 5.15, 10], "color": [255, 190, 110], "brightness": 1.6, "range": 24}]}
    return b, k, contract, (8, 13), {"description": "Hideout stage 2: ridge tent of sagging canvas with tied-back flaps, crossed carved poles, ropes, furnished inside, lantern post and stash chest.",
                                     "nocol": ["flaps, ropes, pegs, hem stones", "rug, bedroll, stool, pack", "lantern frame and glow"]}


# ------------------------------------------------------------------ house
PL, FT = 1.2, 1.4                       # plinth top, floor top
WALL_TOP = 15.2
FOOT = 4.2                              # top of the stone wall foot
SILL, HEAD = 5.2, 11.2                  # windows (HideoutBuild: 4..10 above the plinth)
DOOR_POSTS = (-4.55, 4.55)
# hx, hy = half outer walls; wins = window centres; posts = extra wall posts; ww, boards = window width, shutter boards;
# sag, sag_len = ridge sag; thatch = panel columns, courses; moss = cushions, shift off the porch, size;
# roof_col = centre y, slope length; spars = crossed hazel spars; gable_col = width, step height;
# ridge = height of the straw saddle above the underside of the roof;
# jamb = where the sill rail ends at the door (3.96 = proud of the plaster, no coplanar faces)
HOUSE = SimpleNamespace(hx=24, hy=20, wins={"front": (-14, 14), "back": (10,), "east": (-8, 8), "west": (-8, 8)},
                        posts={"front": DOOR_POSTS, "back": (-19.0, -8.5, -1.0), "east": (0.0,), "west": (0.0,)}, ww=6, boards=3,
                        sag=0.75, sag_len=26.5, thatch=(46, 5), moss=(6, .3, 1.0), roof_col=(11.6, 29.0), spars=17, gable_col=(38, 3.6), ridge=1.35, jamb=4.0)
COTTAGE = SimpleNamespace(hx=17, hy=14, wins={"front": (-10.1, 10.1), "back": (8,), "east": (-5,), "west": (-3,)},
                          posts={"front": DOOR_POSTS, "back": (-12.5, -1.5), "east": (4.5,), "west": (5.5,)}, ww=4.4, boards=2,
                          sag=0.55, sag_len=19.5, thatch=(34, 4), moss=(4, .25, .75), roof_col=(8.6, 21.5), spars=12, gable_col=(26, 2.6), ridge=1.5, jamb=3.96)


def side_map(side, H):
    """(a along, d outwards from the wall axis, z) -> point; plus the outward and along vectors."""
    if side == "front":
        return lambda a, d, z: Vector((a, -(H.hy - .8) - d, z)), Vector((0, -1, 0)), Vector((1, 0, 0))
    if side == "back":
        return lambda a, d, z: Vector((a, H.hy - .8 + d, z)), Vector((0, 1, 0)), Vector((1, 0, 0))
    sx = 1 if side == "east" else -1
    return lambda a, d, z: Vector((sx * (H.hx - .8 + d), a, z)), Vector((sx, 0, 0)), Vector((0, 1, 0))


def wall(k, side, H):
    P, out, _along = side_map(side, H)
    q0 = H.ww / 2                                               # half window width
    r = k.rng
    front = side == "front"
    half = H.hx if side in ("front", "back") else H.hy - 1.6
    axis, fixed = ("x", P(0, 0, 0).y) if side in ("front", "back") else ("y", P(0, 0, 0).x)
    door = [(0.0, 8.0, PL, HEAD)] if front else []
    wins = [(c, H.ww, SILL, HEAD) for c in H.wins[side]]
    yaw = 0 if axis == "x" else 90
    # stone foot, then plaster with openings
    for size, loc in run(axis, fixed, -half, half, PL, FOOT, 1.7, door):
        k.box(size, "stone", loc, bev=0.12)
    for size, loc in run(axis, fixed, -half + 0.2, half - 0.2, FOOT, WALL_TOP, 1.1, door + wins):
        k.box(size, "plaster", loc, bev=0)

    def t(a0, z0, a1, z1, w=1.0, dd=1.75, cell="oak dark", bend=0.0):
        p, q = P(a0, 0, z0), P(a1, 0, z1)
        j = r.uniform(-0.03, 0.03)
        if not bend:
            return k.sweep([p, q], [w * r.uniform(.95, 1.08), w * r.uniform(.92, 1.03)], dd + j, out, cell, 0.12)
        side_v = (q - p).cross(out).normalized()
        pts = [p.lerp(q, i / 5) + side_v * bend * math.sin(math.pi * i / 5) for i in range(6)]
        return k.sweep(pts, [w * (1.12 - .2 * math.sin(math.pi * i / 5)) for i in range(6)], dd + j - 0.12, out, cell)
    spans = [(-half + 0.9, -H.jamb), (H.jamb, half - 0.9)] if front else [(-half + 0.9, half - 0.9)]
    for a0, a1 in spans:
        t(a0, FOOT + 0.45, a1, FOOT + 0.45, 0.95, 1.9)
    t(-half + 0.9, WALL_TOP - 0.5, half - 0.9, WALL_TOP - 0.5, 1.05, 1.9)
    posts = sorted({x for c in H.wins[side] for x in (c - q0 - .45, c + q0 + .45)} | set(H.posts[side]))
    for a in posts:
        t(a, PL if front and abs(a) < 5 else FOOT + 0.9, a, WALL_TOP - 1.0, 0.95 if front and abs(a) < 5 else 0.8)
    for c in H.wins[side]:
        t(c - q0 - .1, HEAD + 0.35, c + q0 + .1, HEAD + 0.35, 0.7)
        t(c - q0 - .1, SILL - 0.12, c + q0 + .1, SILL - 0.12, 0.35, 2.3, "oak")
        t(c - q0 + .4, HEAD + 0.8, c, WALL_TOP - 1.0, 0.45, bend=0.25)
        t(c + q0 - .4, HEAD + 0.8, c, WALL_TOP - 1.0, 0.45, bend=-0.25)
    if front:
        t(-4.1, HEAD + 0.45, 4.1, HEAD + 0.45, 0.95, 2.1)
        for a in (-6.6, 6.6):
            t(a, HEAD + 0.3, a, WALL_TOP - 1.0, 0.45)
    edges = [-half + 0.9] + posts + [half - 0.9]
    for a0, a1 in zip(edges, edges[1:]):                        # curved braces in the closed panels
        if a1 - a0 < 1.9 or any(a0 - .1 < c < a1 + .1 for c in H.wins[side]) or (front and a0 < 0 < a1):
            continue
        w = a1 - a0
        if w > 6:
            t(a0 + 0.5, 9.8, a1 - 0.5, 9.8, 0.7)
            for m in (0.33, 0.66):
                t(a0 + w * m, FOOT + 0.9, a0 + w * m, 9.5, 0.6)
            t(a0 + 0.4, 10.1, a0 + w * .45, WALL_TOP - 1, 0.6, bend=.5)
            t(a1 - 0.4, 10.1, a0 + w * .55, WALL_TOP - 1, 0.6, bend=-.5)
        else:
            up = (a0 + a1) / 2 < 0
            t(a0 + 0.3 if up else a1 - 0.3, FOOT + 0.9, a1 - 0.3 if up else a0 + 0.3, WALL_TOP - 1.0, 0.6, bend=0.5 if up else -0.5)
    k.module(f"wall-{side}", EXT, role="structure", note="stone foot, plaster, curved timber framing on both sides")
    # windows: frame, leading, shutters, sill board
    for c in H.wins[side]:
        for da in (.2 - q0, q0 - .2):
            t(c + da, SILL, c + da, HEAD, 0.4, 0.9, "oak")
        for z in (SILL + 0.2, HEAD - 0.2, 9.2):
            t(c - q0 + .4, z, c + q0 - .4, z, 0.4 if z != 9.2 else 0.3, 0.8, "oak")
        t(c, SILL + 0.4, c, HEAD - 0.4, 0.35, 0.8, "oak")
        for i in range(-3, 4):                                  # diamond leading
            for s in (-1, 1):
                a0, z0, a1, z1 = c + i * 1.3 - s * 1.75, 5.6, c + i * 1.3 + s * 1.75, 9.05
                lo, hi = c - q0 + .4, c + q0 - .4
                f0 = 0.0
                f1 = 1.0
                for lim in (lo, hi):
                    if (a0 - lim) * (a1 - lim) < 0:
                        f = (lim - a0) / (a1 - a0)
                        if (a0 < lo or a0 > hi):
                            f0 = max(f0, f)
                        else:
                            f1 = min(f1, f)
                if f1 - f0 > 0.12 and not (min(a0, a1) >= hi or max(a0, a1) <= lo):
                    pa, pb = P(a0 + (a1 - a0) * f0, 0.12, z0 + (z1 - z0) * f0), P(a0 + (a1 - a0) * f1, 0.12, z0 + (z1 - z0) * f1)
                    k.sweep([pa, pb], 0.07, 0.07, out, "iron")
        for s in (-1, 1):
            m = k.b.new_parts()
            for i in range(H.boards):
                k.sweep([P(c + s * (q0 + 0.77 + i * 0.82), 1.12, SILL + 0.05), P(c + s * (q0 + 0.77 + i * 0.82), 1.12, SILL + 5.9)], 0.78, 0.2, out, "oak", 0.04)
            for z in (SILL + 1.0, HEAD - 1.0):
                k.sweep([P(c + s * (q0 + .4), 1.27, z), P(c + s * (q0 + .34 + .82 * H.boards), 1.27, z)], 0.42, 0.16, out, "oak dark", 0.04)
                k.sweep([P(c + s * (q0 + .2), 1.38, z), P(c + s * (q0 + 1.7), 1.38, z)], 0.16, 0.08, out, "iron")
            ang = {"front": 0, "back": 180, "east": 90, "west": -90}[side]
            k.leaf(1.7, 0.9, "oak dark", P(c + s * (q0 + .37 + .41 * H.boards), 1.27, 7.3), (0, 0, ang), 0.16)
    k.module(f"windows-{side}", EXT, role="structure", note="frames, diamond leading, leaf-carved shutters (elf)")
    for n, (size, loc) in enumerate(run(axis, fixed, -half, half, PL, WALL_TOP, 2.0, door + wins)):
        k.col(f"wall {side} {n}", size, loc, f"wall-{side}")
    for c in H.wins[side]:
        size = (H.ww, 0.4, 6) if axis == "x" else (0.4, H.ww, 6)
        k.col(f"window {side} {c}", size, P(c, 0, 8.2), "glass")
    return yaw


def under(y, H=HOUSE):
    """Underside of the main roof (straw lies on this)."""
    return 15.4 + 0.75 * (H.hy - abs(y))


def sag(x, H=HOUSE):
    return H.sag * (1 - (x / H.sag_len) ** 2)


def base(k, H):
    """Rubble plinth, steps and floor. D (here and below) = how far the front moves in against the 40 stud deep house."""
    r, D = k.rng, HOUSE.hy - H.hy
    X, Y = H.hx, H.hy
    k.box((2 * X + .4, 2 * Y + .4, 1.1), "stone dark", (0, 0, 0.55), bev=0)
    for sy in (-1, 1):
        if sy < 0:
            stone_run(k, -X - 1, -4.6, lambda a, z: ((a, -Y - .4, z), 0), 1.2, 1.2, step=2.9)
            stone_run(k, 4.6, X + 1, lambda a, z: ((a, -Y - .4, z), 0), 1.2, 1.2, step=2.9)
        else:
            stone_run(k, -X - 1, X + 1, lambda a, z: ((a, Y + .4, z), 0), 1.2, 1.2, step=2.9)
    for sx in (-1, 1):
        stone_run(k, -Y + .2, Y - .2, lambda a, z, sx=sx: ((sx * (X + .4), a, z), 90), 1.2, 1.2, step=2.9)
    k.module("foundation", EXT, role="structure", note="rubble plinth")
    for i, (y, h) in enumerate(((D - 21.1, 1.2), (D - 22.2, 0.8), (D - 23.2, 0.4))):
        x = -4.7
        while x < 4.6:
            w = min(r.uniform(2.2, 3.6), 4.7 - x)
            if 4.7 - x - w < 1.2:
                w = 4.7 - x
            k.box((w - 0.06, 1.35, h), "rock", (x + w / 2, y, h / 2), bev=0.12, jit=0.04)
            x += w
    for sx in (-1, 1):
        k.box((1.9, 1.5, 0.9), "stone", (sx * 5.9, D - 23.0, 0.45), bev=0.15, jit=0.05)
    k.module("steps", EXT, role="structure", note="three stone steps, porch pads")
    # ---- floor
    y = -Y + 1.7
    row = 0
    while y < Y - 1.8:
        x = -X + 1.7
        w = 1.74
        while x < X - 1.8:
            ln = min(r.uniform(9, 15) if x > 2 - X else 5 + 4 * (row % 3), X - 1.7 - x)
            if X - 1.7 - x - ln < 3:
                ln = X - 1.7 - x
            k.box((ln - 0.05, w - 0.05, 0.3), "beam light" if r.random() < .7 else "beam dark", (x + ln / 2, y + w / 2, FT - 0.15 - r.uniform(0, 0.03)), bev=0)
            x += ln
        y += w
        row += 1
    k.box((8.0, 2.2, 0.3), "beam dark", (0, D - 19.3, FT - 0.14), bev=0.05)
    k.module("floor", INT, role="structure", note="loose oak boards, threshold beam")
    k.col("plinth", (2 * X + 2, 2 * Y + 2, 1.2), (0, 0, 0.6), "foundation")
    k.col("floor", (2 * X - 4, 2 * Y - 4, 0.2), (0, 0, 1.3), "floor")
    k.col("step 1", (9.4, 1.2, 0.8), (0, D - 21.9, 0.4), "steps")
    k.col("step 2", (9.4, 1.2, 0.4), (0, D - 23.1, 0.2), "steps")


def walls(k, H):
    for side in ("front", "back", "east", "west"):
        wall(k, side, H)
    for sx in (-1, 1):
        for sy in (-1, 1):
            c = (sx * (H.hx - .85), sy * (H.hy - .85))
            for i in range(3):                                  # quoins
                k.box((2.6 if i % 2 else 2.1, 2.1 if i % 2 else 2.6, 1.0), "rock", (c[0], c[1], PL + 0.5 + i), bev=0.16, jit=0.05)
            k.sweep([(*c, FOOT), (*c, WALL_TOP + 0.1)], [2.0, 1.75], 1.9, (1, 0, 0), "oak dark", 0.18)
            for i, d in enumerate(((-sx, 0), (0, -sy))):
                p = Vector((c[0], c[1], 11.0))
                q = p + Vector((d[0] * 3.4, d[1] * 3.4, 3.4))
                m = (p + q) / 2 + Vector((d[0] * .5, d[1] * .5, -.5))
                k.sweep([p, p.lerp(m, .55), m, m.lerp(q, .5), q], 0.7, 2.0, (0, 1, 0) if i == 0 else (1, 0, 0), "oak dark")
    k.module("corner-posts", EXT, role="structure", note="quoins, posts and curved braces")


def house_timbers(g):
    g(-19.6, WALL_TOP + 0.5, 19.6, WALL_TOP + 0.5, 1.0)
    g(-10.6, 21.4, 10.6, 21.4, 0.85)
    g(-4.6, 26.0, 4.6, 26.0, 0.7)
    for s in (-1, 1):
        g(s * 19.5, WALL_TOP + .6, s * 0.2, 29.7, 0.95)
        g(s * 2.6, 16.2, s * 2.6, 25.7, 0.8)
        g(s * 8.0, 16.2, s * 8.0, 21.0, 0.75)
        g(s * 13.2, 16.2, s * 8.3, 21.0, 0.6, .5 * s)
        g(s * 3.0, 16.4, s * 7.7, 21.0, 0.6, .6 * s)
        g(s * 6.6, 21.8, s * 3.0, 25.6, 0.55, .4 * s)
    g(0, 26.3, 0, 29.2, 0.7)
    g(-2.3, 21.4, 2.3, 21.4, 0.5)


def cottage_timbers(g):
    g(-13.6, WALL_TOP + 0.5, 13.6, WALL_TOP + 0.5, 1.0)
    g(-6.6, 20.5, 6.6, 20.5, 0.8)
    for s in (-1, 1):
        g(s * 13.5, WALL_TOP + .6, s * 0.2, 25.2, 0.9)
        g(s * 2.6, 16.2, s * 2.6, 23.0, 0.7)
        g(s * 8.6, 16.2, s * 3.0, 20.1, 0.55, .5 * s)
        g(s * 4.9, 20.9, s * 2.9, 22.6, 0.45, .2 * s)
    g(0, 20.9, 0, 24.7, 0.6)


def gables(k, H, timbers, hatch_z, apex):
    """Timbered gables; `timbers(g)` draws the framing, hatch_z = middle of the 4 studs high loft hatch."""
    for sx, nm in ((1, "east"), (-1, "west")):
        x = sx * (H.hx - .8)
        k.slab([(.1 - H.hy, WALL_TOP - .02), (H.hy - .1, WALL_TOP - .02), (0, apex)], 1.0, "plaster", (x, 0, 0), axis="X")
        ax = (1, 0, 0)

        def g(y0, z0, y1, z1, w=0.85, bend=0.0, cell="oak dark"):
            p, q = Vector((x, y0, z0)), Vector((x, y1, z1))
            if not bend:
                return k.sweep([p, q], w, 1.7, ax, cell, 0.1)
            n = (q - p).cross(Vector(ax)).normalized()
            return k.sweep([p.lerp(q, i / 5) + n * bend * math.sin(math.pi * i / 5) for i in range(6)], w, 1.6, ax, cell)
        timbers(g)
        for i in range(4):                                      # boarded loft hatch, leaf carving, hoist beam
            k.box((1.35, 1.05, 4.0), "oak", (x + sx * 0.02, -1.62 + i * 1.08, hatch_z), bev=0.05)
        for z in (hatch_z - 1.4, hatch_z + 1.3):
            k.box((1.6, 4.2, 0.42), "oak dark", (x, 0, z), bev=0.05)
        k.beam((x - sx * 1, 0, apex - 5.7), (x + sx * 2.7, 0, apex - 5.7), 0.6, 0.6, "oak dark", bev=0.08)
        for a in (-28, 0, 28):
            k.leaf(1.9 if a else 2.3, 0.9, "oak", (x + sx * 0.78, a * 0.022, hatch_z + 3.2), (a, 0, 90 * sx), 0.18)
        k.module(f"gable-{nm}", EXT, role="structure", note="timbered gable with loft hatch and carved leaf spray (elf)")
        for i in range(4):
            k.col(f"gable {nm} {i}", (1.6, H.gable_col[0] * (1 - (i + .6) / 4), H.gable_col[1]), (x, 0, WALL_TOP + H.gable_col[1] * (.5 + i)), f"gable-{nm}")


def house_frame(k):
    for x in (-24.6, -20, -8.6, -3.0, 3.0, 8.6, 14.4, 20, 24.6):
        for s in (-1, 1):
            k.sweep([(x, s * 22.6, under(22.6) - 0.35), (x, s * 11, under(11) - 0.42 - sag(x) * .5), (x, s * 0.1, under(0) - 0.45 - sag(x))], 0.55, 0.7, (0, .6 * s, .8), "oak dark")
        if abs(x) < 21:
            k.beam((x, -7.6, 24.2 - sag(x)), (x, 7.6, 24.2 - sag(x)), 0.5, 0.7, "oak dark", bev=0.06)
    for x in (-20, -8.6, 8.6, 20):
        k.beam((x, -19.6, WALL_TOP - 0.3), (x, 19.6, WALL_TOP - 0.3), 0.95, 1.1, "oak dark", bev=0.13)
        k.beam((x, 0, WALL_TOP + 0.2), (x, 0, 24.0 - sag(x)), 0.8, 0.8, "oak dark", (1, 0, 0), 0.1)
        for s in (-1, 1):
            k.sweep([(x, s * 18.4, 10.4), (x, s * 17.2, 12.6), (x, s * 14.6, 14.6)], [.7, .6, .6], 0.7, (1, 0, 0), "oak dark")
            k.sweep([(x, s * 0.3, 18.0), (x, s * 1.6, 20.8), (x, s * 4.6, 23.4)], 0.5, 0.55, (1, 0, 0), "oak dark")
    for s in (-1, 1):
        k.beam((-26, s * 11, under(11) - 1.0), (26, s * 11, under(11) - 1.0), 0.6, 0.6, "oak dark", bev=0.06)
    k.module("roof-frame", EXT, role="structure", note="rafters, tie beams, king posts, curved braces; seen from inside")


def roof(k, H):
    """Thatch, ridge saddle and barge boards."""
    r, X, Y, top = k.rng, H.hx, H.hy, under(0, H) + H.ridge
    for s, nm in ((-1, "front"), (1, "back")):
        def base(u, t, s=s):
            x = (X + 2.4) * (2 * u - 1)
            eave = Y + (1.4 if s < 0 and abs(x) < 6.4 else 3.4)     # the front eave stops behind the porch gable
            y = eave * (1 - t)
            wave = 0.16 * math.sin(x * 0.9 + s) + 0.1 * math.sin(x * 2.3)
            return (x, s * (y + wave * (1 - t)), under(y, H) - sag(x, H) * t + wave * 0.5 * (1 - t))
        k.thatch(base, *H.thatch, 1.0, 0.62)
        for i in range(H.moss[0]):                              # moss cushions
            u, t = r.uniform(.05, .95), r.uniform(.08, .5)
            if s < 0 and abs(u - .5) < .2:
                u += H.moss[1] if u > .5 or H is HOUSE else -H.moss[1]
            p = Vector(base(min(u, .95), t))
            k.rock((r.uniform(2.6, 5.5) * H.moss[2], r.uniform(1.8, 3.2) * H.moss[2], 1.0), "moss", p + Vector((0, 0, 1.0)), detail=1, jag=.35, rot=(-s * 37, 0, 0))
        k.module(f"roof-{nm}", EXT, role="structure", note=f"{'five' if H.thatch[1] == 5 else 'four'} layered straw courses, ragged eave, moss")
        k.col(f"roof {nm}", (2 * X + 4.8, H.roof_col[1], 1.6), (0, s * H.roof_col[0], under(H.roof_col[0], H) + 0.3), f"roof-{nm}", (-s * 36.87, 0, 0))
    # ridge saddle with scalloped skirt and hazel spars
    import bmesh
    import common as C
    from hideout_lib import M
    bm = bmesh.new()
    rings = []
    n = round(2 * X) + (4 if H is HOUSE else 2)
    for i in range(n + 1):
        x = (X + 2.7) * (2 * i / n - 1)
        leg = 3.4 + (0.55 if i % 4 in (1, 2) else 0.0) + r.uniform(-.08, .08)
        z = top - sag(x, H) + (0.5 * max(0, abs(x) - X + 1) / 3.7)
        prof = [(-leg, -0.75 * leg - .15), (-leg * .97, -0.75 * leg + .5), (-1.2, -.25), (0, .45), (1.2, -.25), (leg * .97, -0.75 * leg + .5), (leg, -0.75 * leg - .15), (0, -.55)]
        rings.append([bm.verts.new(Vector((x, a, z + h)) * S) for a, h in prof])
    C._bridge(bm, rings)
    C.emit(k.a, "ridge", bm, M("thatch"), None, True, angle=35)
    for s in (-1, 1):
        def on(x, d):
            return Vector((x, s * d, top - sag(x, H) - .25 - (d - 1.2) * 0.72 + .12 + (0.5 * max(0, abs(x) - X + 1) / 3.7)))
        for d in (1.3, 3.0):
            k.tube([on((X + 2.2) * (2 * i / 13 - 1), d) for i in range(14)], 0.1, "oak", 4)
        for i in range(H.spars):
            x = 1.525 * (2 * i - H.spars) + (.925 if H is HOUSE else .75)
            k.tube([on(x, 1.3), on(x + 1.5, 3.0)], 0.08, "oak", 4)
            k.tube([on(x + 1.5, 1.3), on(x, 3.0)], 0.08, "oak", 4)
    k.module("roof-ridge", EXT, role="structure", note="scalloped straw saddle with crossed hazel spars")
    # ---- barge boards with crossed carved ends
    for sx in (-1, 1):
        x = sx * (X + 2.1)
        for s in (-1, 1):
            k.sweep([(x, s * (Y + 3.7), under(Y + 3.7, H) - .3), (x, s * .6 * Y, under(.6 * Y, H) - .1), (x, s * 0.2, under(0, H) - .1), (x, -s * 1.6, under(0, H) + 2.5)], [1.15, 1.0, .9, .55], 0.35, (1, 0, 0), "oak", 0.05)
            k.leaf(1.6, 0.8, "oak", (x + sx * .05, -s * 1.5, under(0, H) + 2.2), (s * 38, 0, 90 * sx), 0.36)


def porch(k, H):
    D = HOUSE.hy - H.hy

    def pz(x):
        return 13.2 + (7.4 - abs(x)) * 0.95
    for s in (-1, 1):
        def pbase(u, t, s=s):
            x = 7.4 * (1 - t)
            z = pz(x)
            yb = min(D - 13.0, -(H.hy - (z - 16.4) / 0.75))
            yb = max(yb, D - 23.2)
            return (s * x, D - 23.75 + (yb + 23.75 - D) * u, z)
        k.thatch(pbase, 9, 3, 0.75, 0.45, up=(0, 0, 1))
        k.sweep([(s * 7.5, D - 23.8, pz(7.5) - .15), (s * 3.8, D - 23.8, pz(3.8) - .05), (0, D - 23.8, pz(0) - .05), (-s * 1.1, D - 23.8, pz(0) + 1.9)], [.85, .75, .7, .45], 0.35, (0, 1, 0), "oak", 0.05)
        k.leaf(1.4, 0.75, "oak", (-s * 1.0, D - 23.8, pz(0) + 1.7), (0, -s * 42, 0), 0.34)
        k.sweep([(s * 5.9, D - 22.9, 0.8), (s * 5.85, D - 22.92, 6.5), (s * 5.9, D - 22.9, 12.3)], [1.15, .95, 1.05], 1.0, (0, 1, 0), "oak dark")
        k.box((1.45, 1.4, .5), "oak dark", (s * 5.9, D - 22.9, 1.15), bev=.12)
        k.sweep([(s * 5.8, D - 22.9, 8.4), (s * 5.2, D - 22.9, 10.6), (s * 3.2, D - 22.9, 12.1)], [.75, .6, .6], .7, (0, 1, 0), "oak dark")
        k.beam((s * 5.9, D - 23.4, 12.55), (s * 5.9, D - 19.9, 12.55), .8, .8, "oak dark", bev=.1)
        k.sweep([(s * 4.4, D - 22.9, 13.3), (s * 3.0, D - 22.9, 14.9), (s * .5, D - 22.9, 16.6)], .5, .7, (0, 1, 0), "oak dark")
    k.beam((-7.2, D - 22.9, 12.6), (7.2, D - 22.9, 12.6), .95, 1.0, "oak dark", bev=.14)
    k.slab([(-6.6, 13.0), (6.6, 13.0), (0, 19.6)], .5, "plaster", (0, D - 22.85, 0))
    k.beam((0, D - 22.9, 13.0), (0, D - 22.9, 19.4), .75, .8, "oak dark", (0, 1, 0), .1)
    for a, ln in ((-62, 1.9), (-32, 2.2), (32, 2.2), (62, 1.9)):
        k.leaf(ln, .85, "oak", (0, D - 23.4, 13.7), (0, a, 0), .2)
    k.leaf(2.6, 1.0, "oak", (0, D - 23.42, 13.8), (0, 0, 0), .24)
    k.module("porch", EXT, role="structure", note="thatched porch gable, curved braces, carved leaf spray (elf), barge boards")
    for s in (-1, 1):
        k.col(f"porch post {s}", (1.2, 1.2, 12.2), (s * 5.9, D - 22.9, 6.1), "porch")


def doors(k, H):
    """Two leaves opening inwards, own modules with the pivot on the hinge."""
    D = HOUSE.hy - H.hy
    for s, nm in ((-1, "left"), (1, "right")):
        m = k.b.new_parts()
        X = s * 4.0
        for i in range(4):
            k.box((.95, .3, 9.7), "beam light", (X - s * (.5 + i * .975), D - 18.2, FT + .05 + 4.85), bev=.05, jit=.015)
        for z in (2.6, 6.2, 9.8):
            k.box((3.7, .26, .6), "beam dark", (X - s * 1.95, D - 17.95, z), bev=.06)
        k.beam((X - s * .4, D - 17.95, 3.0), (X - s * 3.5, D - 17.95, 5.9), .5, .22, "beam dark", (0, 1, 0), .05)
        k.beam((X - s * .4, D - 17.95, 6.6), (X - s * 3.5, D - 17.95, 9.5), .5, .22, "beam dark", (0, 1, 0), .05)
        for z in (2.6, 9.8):
            k.sweep([(X, D - 18.4, z), (X - s * 2.4, D - 18.4, z), (X - s * 3.3, D - 18.4, z)], [.42, .34, .05], .1, (0, 1, 0), "soot iron")
            for i in range(3):
                k.rock((.2, .16, .2), "soot iron", (X - s * (.5 + i * .8), D - 18.46, z), jag=0, rot=(0, 0, 0))
        k.tube([(X - s * 3.4 + .3 * math.cos(t), D - 18.5, 5.8 + .36 * math.sin(t)) for t in [i * math.pi / 4 for i in range(8)]], .07, "soot iron", 5, True)
        k.leaf(3.0, 1.3, "beam dark", (X - s * 2.0, D - 18.38, 4.6), (0, 0, 0), .16)
        for a in (-36, 36):
            k.leaf(1.7, .75, "beam dark", (X - s * 2.0, D - 18.38, 4.5), (0, a, 0), .13)
        k.move(k.since(m), rot=(0, 0, -s * 102), about=(X, D - 18.0, 0))
        k.module(f"door-{nm}", INT, (X, D - 18.0, FT), "door", f"plank leaf, leaf carving; baked open; turn {s * 102:+d} deg about Blender z at its pivot to close")
        k.col(f"door {nm}", (.6, 3.9, 9.7), (X + s * .35, D - 16.0, FT + 4.9), f"door-{nm}")


def panes(k, H):
    import common as C
    gm = glass()
    for side in H.wins:
        P, _o, _a = side_map(side, H)
        for c in H.wins[side]:
            size = (H.ww - .6, .1, 5.8) if side in ("front", "back") else (.1, H.ww - .6, 5.8)
            C.box(k.a, "pane", tuple(v * S for v in size), gm, tuple(v * S for v in P(c, 0, 8.2)), bevel=0)
    k.module("glass", FLAT, role="glass", note="window panes; Roblox Glass material at runtime")


def fire(k, X, D=0.0):
    r = k.rng
    gl = glow("ember", "#FF6410", 1.2)
    for i in range(10):
        k.rock((r.uniform(.5, .9), r.uniform(.4, .7), .45), gl, (X + r.uniform(-1.5, 1.5), 14.6 - D + r.uniform(-.5, .6), 2.15 + r.uniform(0, .2)))
    flame(k, X, 14.7 - D, 2.1, 2.5, .85, gl, 6)
    k.module("ember", FLAT, (X, 14.5 - D, FT + .6), "flame", "hearth fire; Neon")


def candles(k, x, y, z, rad, n, table):
    """Flames of the wheel chandelier (centre x, y, candle foot z) and of the table candle."""
    cg = glow("candle", "#FFD27A", 5)
    for i in range(n):
        t = 2 * math.pi * i / n
        k.lathe([(0, 0), (.09, .1), (.06, .28), (0, .45)], cg, (x + rad * math.cos(t), y + rad * math.sin(t), z), sides=5)
    k.lathe([(0, 0), (.09, .1), (.06, .28), (0, .45)], cg, table, sides=5)
    k.module("candles", FLAT, role="flame", note="chandelier and table candle; no light needed")


def house():
    b, k = start("hideout-house", "Hideout house")
    base(k, HOUSE)
    walls(k, HOUSE)
    gables(k, HOUSE, house_timbers, 19.0, 30.1)
    house_frame(k)
    roof(k, HOUSE)
    porch(k, HOUSE)
    doors(k, HOUSE)
    panes(k, HOUSE)
    hearth(k)
    furniture(k)
    yard(k)
    chest(k, 15, 15.5, FT)
    fire(k, -14)
    lantern_glow(k, 7, -21.1, 9.0)
    k.module("lantern-glow", FLAT, (7, -21.1, 9.0), "flame")
    candles(k, 0, 4, 12.27, 2.3, 8, (11.6, -.9, 5.3))
    k.free += [("door corridor (x +-3, game z -8..34)", (-3, -34, 2.2), (3, 8, 7.5), ()),
               ("door opening", (-3.9, -21, 2.2), (3.9, -18.2, 10.4), ())]
    contract = {"stage": "house", "wallsOuter": [48, 40], "door": {"width": 8, "height": 10, "leaves": ["door-left", "door-right"]},
                "stash": {"module": "chest", "bottomCentre": [15, 1.4, -15.5], "size": [4, 2.5, 2.5]},
                "lights": [{"module": "ember", "position": [-14, 2.45, -14.5], "color": [255, 160, 80], "brightness": 2, "range": 30},
                           {"module": "lantern-glow", "position": [7, 9, 21.1], "color": [255, 190, 110], "brightness": 1.4, "range": 22}]}
    return b, k, contract, (28, 25), {"description": "Hideout stage 3: 48 x 40 stud timber-framed house with thatched roof and porch, double door, leaded windows, open roof frame, stone hearth, table, bed, shelf and stash chest.",
                                      "nocol": ["glow and glass meshes (window proxies are separate boxes)", "rug, dishes, chandelier, herbs", "shutters, flower boxes, barge boards, ridge"]}


def hearth(k, X=-14, D=0.0, rows=12, cheeks=False):
    """Hearth centred on X at the back wall; rows = quoin courses of the chimney stack;
    cheeks = close the side gaps between piers and hood (the house keeps its uploaded shape)."""
    low = (12 - rows) * 1.12 if rows != 12 else 0             # whole numbers keep the spec of the house byte-identical
    fs = "floor stone"
    k.box((10.4, 6.6, .45), fs, (X, 14.7 - D, FT + .18), bev=.12)
    k.box((8.6, .8, 6.6), "soot iron", (X, 18.0 - D, 5.0), bev=0)
    for s in (-1, 1):                                           # piers of dressed blocks
        for i in range(4):
            w = 1.95 if i % 2 else 2.25
            k.box((w, 4.4, 1.18), fs, (X + s * (4.6 - w / 2), 16.1 - D, 2.35 + i * 1.17), bev=.16, jit=.05)
    for i in range(9):                                          # arch
        t = math.pi * (i + .5) / 9
        c = Vector((X + 2.95 * math.cos(t), 14.6 - D, 5.0 + 1.95 * math.sin(t)))
        k.box((1.15, 1.7, 1.15 if i != 4 else 1.7), fs, c, (0, 90 - math.degrees(t), 0), .12, .03)
    for s in (-1, 1):
        k.box((1.9, 1.5, 1.7), fs, (X + s * 3.7, 14.9 - D, 7.0), bev=.12, jit=.04)
    k.box((9.0, 4.0, 1.3), fs, (X, 16.3 - D, 7.9), bev=.12)
    if cheeks:
        for s in (-1, 1):
            k.box((2.0, 3.4, 1.1), fs, (X + s * 3.5, 16.5 - D, 6.85), bev=.1, jit=.04)
    k.box((10.6, 5.2, .75), "beam dark", (X, 15.7 - D, 8.85), bev=.15, jit=.05)     # mantel
    for s in (-1, 1):
        k.box((.7, 1.2, .9), "beam dark", (X + s * 4.3, 13.7 - D, 8.1), bev=.12)
    # dwarf work: rune frieze and knot keystone
    for i in range(7):
        x = X - 3.3 + i * 1.1
        if i == 3:
            continue
        k.box((.1, .16, .8), "metal ware", (x, 14.24 - D, 7.85), bev=0)
        k.box((.1, .16, .5), "metal ware", (x + .16, 14.24 - D, 8.02 - .2 * (i % 2)), (0, 45 if i % 2 else -45, 0), 0)
    k.box((.75, .2, .75), "metal ware", (X, 13.72 - D, 7.0), (0, 45, 0), .06)
    k.box((.4, .28, .4), "soot iron", (X, 13.72 - D, 7.0), (0, 45, 0), .04)
    import common as C
    from hideout_lib import M
    secs = []
    for z, w, d in ((9.2, 8.8, 4.2), (11.5, 7.2, 3.9), (13.6, 5.7, 3.7), (15.4, 5.0, 3.6)):
        y1 = 18.3 - D
        secs.append((z * S, [(( X - w / 2) * S, (y1 - d) * S), ((X + w / 2) * S, (y1 - d) * S), ((X + w / 2) * S, y1 * S), ((X - w / 2) * S, y1 * S)]))
    C.loft(k.a, "hood", secs, M(fs))
    horned_skull(k, X, 14.35 - D, 11.3, 1.5, "plaster wall", "soot iron")          # orc trophy
    for i in range(3):                                          # logs and irons
        k.log((X - 1.7, 14.3 - D + i * .5, 2.15 + .1 * i), (X + 1.7, 14.8 - D + i * .3, 2.2 + .22 * i), .28, "beam dark", 7, "beam light")
    for s in (-1, 1):
        k.tube([(X + s * 1.9, 13.6 - D, 1.9), (X + s * 1.9, 13.6 - D, 3.0), (X + s * 1.9, 13.35 - D, 3.3)], .1, "soot iron", 5)
    k.tube([(X - 3, 14.8 - D, 5.6), (X - 1.6, 14.4 - D, 5.75), (X - 0.6, 14.2 - D, 5.6)], .09, "soot iron", 5)
    k.tube([(X - 0.7, 14.2 - D, 5.6), (X - 0.7, 14.2 - D, 5.0)], .05, "soot iron", 4)
    k.lathe([(0, 3.9), (.4, 3.92), (.68, 4.3), (.6, 4.75), (.7, 4.85), (.55, 4.8), (0, 4.7)], "soot iron", (X - 0.7, 14.2 - D, 0), sides=12)
    k.lathe([(0, 0), (.35, 0), (.5, .5), (.3, 1.0), (.38, 1.2), (0, 1.1)], "leather", (X - 3.6, 14.3 - D, 9.2), sides=10)
    k.lathe([(0, 0), (.3, 0), (.34, .75), (0, .75)], "metal ware", (X + 3.4, 14.0 - D, 9.2), sides=10)
    k.lathe([(0, 0), (.16, 0), (.16, .8), (0, .85)], "fabric c", (X + 2.4, 14.0 - D, 9.2), sides=7)
    k.module("hearth", INT, role="structure", note="dressed stone hearth, rune frieze (dwarf), horned trophy (orc), crane and pot")
    k.col("hearth left", (2.4, 4.6, 6.6), (X - 3.4, 16.1 - D, 4.7), "hearth")
    k.col("hearth right", (2.4, 4.6, 6.6), (X + 3.4, 16.1 - D, 4.7), "hearth")
    k.col("hearth back", (5, 1.4, 6.0), (X, 17.7 - D, 4.4), "hearth")
    k.col("hearth hood", (8, 4.2, 8), (X, 16.3 - D, 12), "hearth")
    # stack
    k.box((4.8, 3.6, 16.4 - low), "stone", (X, 16.5 - D, 23.2 - low / 2), bev=.1)
    for i in range(rows):
        for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
            a = (i + (sx * sy > 0)) % 2
            k.box((1.35 if a else .85, .85 if a else 1.35, 1.1), "rock", (X + sx * 2.12, 16.5 - D + sy * 1.55, 18.4 + i * 1.12), bev=.13, jit=.04)
    k.box((6.2, 5.0, .7), "rock", (X, 16.5 - D, 31.6 - low), bev=.18, jit=.05)
    k.box((5.3, 4.2, .5), "stone dark", (X, 16.5 - D, 32.1 - low), bev=.1)
    for s in (-1, 1):
        k.lathe([(0, 0), (.75, 0), (.6, .3), (.55, 1.4), (.72, 1.55), (.72, 1.8), (.45, 1.8), (.42, 1.2), (0, 1.2)], "roof red", (X + s * 1.2, 16.5 - D, 32.3 - low), sides=10)
    k.module("chimney", EXT, role="structure", note="stone stack with quoins, cap and clay pots")
    k.col("chimney", (5, 4, 17 - low), (X, 16.5 - D, 24 - (low and low / 2)), "chimney")


def table(k, X, Y):
    """Table 6 x 3.4, two benches, food."""
    z = FT
    for i in range(3):
        k.box((6.2, 1.16, .32), "beam light", (X, Y - 1.17 + i * 1.17, z + 2.92), bev=.07, jit=.03)
    for s in (-1, 1):
        k.box((.55, 2.6, .4), "beam dark", (X + s * 2.2, Y, z + 2.6), bev=.08)
        k.sweep([(X + s * 2.2, Y, z + .3), (X + s * 2.2, Y, z + 1.4), (X + s * 2.2, Y, z + 2.5)], [1.0, .6, .9], .5, (1, 0, 0), "beam dark")
        k.box((.6, 2.8, .36), "beam dark", (X + s * 2.2, Y, z + .18), bev=.1)
        k.box((5.6, 1.15, .26), "beam light", (X, Y + s * 2.75, z + 1.6), bev=.07, jit=.03)
        for t in (-1, 1):
            k.box((.35, .95, 1.5), "beam dark", (X + t * 2.1, Y + s * 2.75, z + .75), bev=.06)
    k.beam((X - 2.1, Y, z + 1.0), (X + 2.1, Y, z + 1.0), .35, .35, "beam dark", bev=.05)
    tz = z + 3.08
    for x, y in ((X - 1.6, Y - .7), (X + 1.7, Y + .8)):
        k.lathe([(0, 0), (.3, 0), (.55, .28), (.5, .3), (.26, .08), (0, .08)], "leather", (x, y, tz), sides=10)
        k.lathe([(0, 0), (.22, 0), (.24, .5), (.18, .5), (.18, .1), (0, .1)], "metal ware", (x + .8, y - .3, tz), sides=8)
    k.lathe([(0, -.65), (.25, -.55), (.36, 0), (.25, .55), (0, .65)], "beam light", (X - .2, Y + .4, tz + .22), (0, 90, 25), 8)
    k.lathe([(0, 0), (.34, 0), (.36, .08), (.1, .14), (.1, .8), (0, .82)], "fabric c", (X + .6, Y + .1, tz), sides=8)
    k.module("table", INT, role="furniture", note="trestle table, two benches, bowls, bread, candle")
    k.col("table", (6.2, 3.5, 3.1), (X, Y, z + 1.55), "table")
    for s in (-1, 1):
        k.col(f"bench {s}", (5.6, 1.15, 1.75), (X, Y + s * 2.75, z + .87), "table")


def bed(k, X, Y):
    """Bed 6 x 10, head towards the door wall."""
    z = FT
    for sx in (-1, 1):
        k.box((.4, 9.4, .9), "beam dark", (X + sx * 2.8, Y, z + 1.1), bev=.08)
        for y, h in ((Y - 4.8, 4.6), (Y + 4.8, 2.7)):
            k.box((.6, .6, h), "beam dark", (X + sx * 2.7, y, z + h / 2), bev=.1)
            k.lathe([(0, 0), (.32, .1), (.36, .3), (.2, .55), (0, .7)], "beam light", (X + sx * 2.7, y, z + h), sides=8)
    for i in range(3):
        k.box((5.0, .3, .95), "beam light", (X, Y - 4.8, z + 1.6 + i * .97), bev=.06, jit=.02)
    k.box((5.0, .3, 1.3), "beam light", (X, Y + 4.8, z + 1.5), bev=.06)
    for a in (-34, 0, 34):
        k.leaf(1.5, .65, "beam dark", (X, Y - 4.62, z + 2.5), (0, a, 180), .16)
    k.box((5.4, 9.3, .8), "fabric c", (X, Y, z + 1.35), bev=.22)
    k.shell(lambda u, v: (X - 3.05 + 6.1 * u, Y - 1.8 + 6.5 * v, z + 1.95 + .06 * math.sin(v * 13 + u * 5) - 1.1 * max(0, abs(2 * u - 1) - .82) / .18), 14, 9, lambda u, v: (0, 0, .16), "fabric a",
            ("fabric b", lambda u, v: v < .14))
    k.shell(lambda u, v: (X - 2.2 + 4.3 * u, Y + 1.6 + 2.6 * v + .2 * math.sin(u * 8), z + 2.12 + .07 * math.sin(u * 11 + v * 3)), 10, 5, lambda u, v: (0, 0, .15), "leather")
    for sx in (-1, 1):
        k.lathe([(0, -1.15), (.35, -1.05), (.52, -.5), (.52, .5), (.35, 1.05), (0, 1.15)], "fabric c", (X + sx * 1.25, Y - 3.7, z + 2.12), (0, 90, 0), 9)
    k.module("bed", INT, role="furniture", note="post bed, carved headboard (elf), wool blanket, fur throw (orc)")
    k.col("bed", (6, 10, 2.1), (X, Y, z + 1.05), "bed")


def shelf(k, X, Y):
    """Wall shelf on the east wall; its collision box is added by the caller."""
    r = k.rng
    for i in range(3):
        k.box((1.3, 6.4, .22), "beam light", (X, Y, 5.4 + i * 1.9), bev=.05)
        for sy in (-1, 1):
            k.sweep([(X + .6, Y + sy * 2.6, 4.6 + i * 1.9), (X + .1, Y + sy * 2.6, 4.9 + i * 1.9), (X - .4, Y + sy * 2.6, 5.3 + i * 1.9)], .22, .3, (0, 1, 0), "beam dark")
        y = Y - 2.8
        while y < Y + 2.7:
            c = r.choice(["pot", "book", "book", "jar"])
            zz = 5.51 + i * 1.9
            if c == "book":
                h = r.uniform(.8, 1.15)
                k.box((.8, .24, h), r.choice(["fabric b", "fabric a", "leather"]), (X, y, zz + h / 2), (r.uniform(-6, 6), 0, 0), .03)
                y += .3
            else:
                k.lathe([(0, 0), (.3, 0), (.42, .4), (.24, .8), (.3, .95), (0, .9)], "leather" if c == "pot" else "metal ware", (X, y + .25, zz), sides=9)
                y += 1.0
    k.module("shelf", INT, role="furniture", note="wall shelf with books, pots and jars")


def furniture(k):
    z = FT
    table(k, 11, -1)
    bed(k, -17.5, -9.0)
    shelf(k, 21.6, 0)
    k.box((8.8, 6.8, .1), "rug", (8, 7.4, z + .05), bev=0)
    pelt(k, -14, 8.4, z + .03, 3.0, 3.0, "leather", 90)
    k.tube([(2.3 * math.cos(t), 4 + 2.3 * math.sin(t), 11.7) for t in [i * math.pi / 8 for i in range(16)]], .2, "beam dark", 6, True)
    k.cyl(.5, .5, "beam dark", (0, 4, 11.7), sides=8, bev=.08)
    for i in range(4):
        t = math.pi * i / 4
        k.beam((2.2 * math.cos(t), 4 + 2.2 * math.sin(t), 11.7), (-2.2 * math.cos(t), 4 - 2.2 * math.sin(t), 11.7), .2, .2, "beam light", bev=.03)
    for i in range(8):
        t = 2 * math.pi * i / 8
        k.lathe([(0, 0), (.24, 0), (.13, .08), (.13, .4), (0, .42)], "fabric c", (2.3 * math.cos(t), 4 + 2.3 * math.sin(t), 11.87), sides=6)
    k.tube([(0, 4, 11.8), (0, 4, 23.4)], .07, "soot iron", 4)
    k.beam((-3.2, 4, 23.5), (3.2, 4, 23.5), .4, .4, "beam dark", bev=.05)
    for i in range(6):                                          # herb bundles on the tie beam
        y = -8 + i * 2.1
        k.lathe([(0, 0), (.34, -.2), (.3, -1.0), (.06, -1.35), (.06, -1.6), (0, -1.6)], "fabric c" if i % 2 else "leather", (8.6, y, 14.1), (0, 0, 0), 7)
        k.tube([(8.6, y, 14.0), (8.6, y, 14.6)], .04, "fabric c", 4)
    for x, y, h in ((-20.4, 1.2, 3.4), (-20.6, 4.4, 3.0)):
        k.lathe([(0, 0), (.95, 0), (1.25, h * .5), (.95, h), (.82, h - .08), (0, h - .1)], "beam light", (x, y, z), sides=12)
        for f in (.14, .4, .68, .88):
            rr = .95 + .3 * math.sin(math.pi * f) + .03
            k.tube([(x + rr * math.cos(t), y + rr * math.sin(t), z + h * f) for t in [i * math.pi / 6 for i in range(12)]], .06, "soot iron", 4, True)
    k.module("fittings", INT, role="furniture", note="rug, hearth pelt (orc), wheel chandelier, herbs, barrels")
    k.col("barrels", (2.6, 5.8, 3.4), (-20.5, 2.8, z + 1.7), "fittings")
    k.col("shelf", (1.4, 6.4, 5), (21.6, 0, 7.4), "shelf")


def flower_boxes(k, H):
    r, D, n = k.rng, HOUSE.hy - H.hy, int(H.ww)
    for c in H.wins["front"]:
        k.box((H.ww + .2, 1.0, .9), "oak", (c, D - 20.9, 4.45), bev=.08, jit=.03)
        for s in (-1, 1):
            a = c + s * (H.ww / 2 - .6)
            k.sweep([(a, D - 20.2, 3.2), (a, D - 20.6, 3.7), (a, D - 21.2, 4.0)], .3, .3, (1, 0, 0), "oak dark")
        for i in range(n):
            x = c - (n - 1) / 2 + i
            k.clump(.62, ["leaf", "leaf light"][i % 2], (x, D - 20.95 + r.uniform(-.1, .1), 5.1), 3)
            for _ in range(3):
                k.rock((.3, .3, .24), r.choice(["roof red", "plaster", "thatch"]), (x + r.uniform(-.5, .5), D - 21.2 + r.uniform(-.3, .2), 5.35 + r.uniform(-.1, .35)), jag=.1)


def creeper(k, x, y):
    """Climbing leaves on the back wall, centred on x."""
    r = k.rng
    for i in range(26):
        t = i / 25
        k.clump(r.uniform(.6, 1.15), ["leaf", "leaf shade", "leaf light"][i % 3], (x + r.uniform(-2.6, 2.6) * (1 - .4 * t), y, 1.6 + 11.5 * t), 3)
    for x0 in (x - 1.3, x + 1.1):
        k.tube([(x0 + .5 * math.sin(i), y - .1, i * 2.2) for i in range(7)], [.22, .2, .18, .15, .12, .1, .05], "oak dark", 5)
    k.module("creeper", EXT, role="prop", note="climbing leaves on the back wall")


def rain_barrel(k, x, y):
    k.lathe([(0, 0), (.95, 0), (1.22, 1.6), (.95, 3.2), (.82, 3.1), (.8, 2.6), (0, 2.6)], "oak", (x, y, 0), sides=12)
    for f in (.12, .36, .66, .88):
        rr = .95 + .27 * math.sin(math.pi * f) + .03
        k.tube([(x + rr * math.cos(t), y + rr * math.sin(t), 3.2 * f) for t in [i * math.pi / 6 for i in range(12)]], .07, "iron", 4, True)


def hay_bale(k, x, y, zz, a):
    r = k.rng
    m = k.b.new_parts()
    k.box((3.7, 2.0, 1.8), "thatch", (0, 0, 0), bev=.28, jit=.1)
    for s in (-1, 1):
        k.box((.12, 2.1, 1.88), "oak dark", (s * .95, 0, 0), bev=.03)
    for i in range(8):
        t = r.uniform(-1.6, 1.6)
        k.tube([(t, -.9, r.uniform(-.7, .7)), (t + r.uniform(-.4, .4), -1.35, r.uniform(-.8, .6))], [.05, .02], "thatch", 4)
    k.move(k.since(m), rot=(0, 0, a), loc=(x, y, zz))


def yard(k):
    r = k.rng
    k.beam((7, -19.8, 10.6), (7, -21.6, 10.6), .4, .4, "oak dark", bev=.05)
    k.sweep([(7, -20.0, 9.4), (7, -20.4, 10.1), (7, -21.2, 10.5)], .28, .3, (1, 0, 0), "oak dark")
    k.tube([(7, -21.1, 10.5), (7, -21.1, 9.9)], .05, "iron", 4)
    lantern(k, 7, -21.1, 9.0)
    flower_boxes(k, HOUSE)
    # split-log bench, hay bales, barrel, woodpile, creeper
    k.log((-17.6, -22.4, 1.55), (-11.0, -22.4, 1.55), .62, "oak dark", 9)
    for x in (-16.4, -12.2):
        k.log((x, -23.0, .45), (x, -21.7, .45), .5, "oak dark", 8)
    k.module("yard-front", EXT, role="prop", note="lantern bracket, flower boxes, log bench")
    for x, y, zz, a in ((14.6, -22.4, .9, 4), (18.6, -22.45, .9, -3), (16.7, -22.35, 2.65, 2)):
        hay_bale(k, x, y, zz, a)
    rain_barrel(k, 22.2, -22.3)
    k.module("yard-store", EXT, role="prop", note="hay bales, rain barrel")
    for row in range(5):                                        # woodpile on the west side
        for i in range(8 - row % 2):
            y = -3.6 + i * 1.02 + (row % 2) * .5
            k.log((-26.6 + r.uniform(-.1, .1), y, .5 + row * .86), (-25.1, y, .5 + row * .86), .48 * r.uniform(.88, 1.04), "oak dark", 7)
    for y in (-4.5, 4.6):
        k.box((1.5, .3, 5.2), "oak dark", (-25.85, y, 2.6), bev=.06)
    k.module("woodpile", EXT, role="prop")
    creeper(k, 19.5, 20.35)
    k.col("bench", (6.6, 1.3, 2.2), (-14.3, -22.4, 1.1), "yard-front")
    k.col("hay", (8.0, 2.2, 1.8), (16.6, -22.4, .9), "yard-store")
    k.col("hay top", (3.8, 2.1, 1.8), (16.7, -22.35, 2.65), "yard-store")
    k.col("rain barrel", (2.3, 2.3, 3.2), (22.2, -22.3, 1.6), "yard-store")
    k.col("woodpile", (1.8, 9.4, 4.8), (-25.8, 0, 2.4), "woodpile")


# ------------------------------------------------------------------ cottage
def cottage_frame(k):
    H = COTTAGE

    def u(y):
        return under(y, H)
    for x in (-17.6, -12, -3.6, 0, 4, 8, 12, 17.6):
        for s in (-1, 1):
            k.sweep([(x, s * 16.6, u(16.6) - 0.35), (x, s * 7.7, u(7.7) - 0.42 - sag(x, H) * .5), (x, s * 0.1, u(0) - 0.45 - sag(x, H))], 0.5, 0.65, (0, .6 * s, .8), "oak dark")
        if abs(x) < 15:
            k.beam((x, -5.4, 21.0 - sag(x, H)), (x, 5.4, 21.0 - sag(x, H)), 0.45, 0.65, "oak dark", bev=0.06)
    for x in (-12, 0, 12):
        k.beam((x, -13.6, WALL_TOP - 0.3), (x, 13.6, WALL_TOP - 0.3), 0.9, 1.05, "oak dark", bev=0.13)
        k.beam((x, 0, WALL_TOP + 0.2), (x, 0, 20.8 - sag(x, H)), 0.75, 0.75, "oak dark", (1, 0, 0), 0.1)
        for s in (-1, 1):
            if x or s > 0:                                      # no knee brace above the door
                k.sweep([(x, s * 12.4, 10.4), (x, s * 11.2, 12.6), (x, s * 8.6, 14.6)], [.7, .6, .6], 0.7, (1, 0, 0), "oak dark")
            k.sweep([(x, s * 0.3, 16.9), (x, s * 1.3, 18.8), (x, s * 3.4, 20.4)], 0.45, 0.5, (1, 0, 0), "oak dark")
    for s in (-1, 1):
        k.beam((-18.8, s * 7.7, u(7.7) - 1.0), (18.8, s * 7.7, u(7.7) - 1.0), 0.55, 0.55, "oak dark", bev=0.06)
    k.module("roof-frame", EXT, role="structure", note="rafters, three tie beams, king posts, curved braces; seen from inside")


def cottage_furniture(k):
    z = FT
    table(k, 10.5, -4)
    bed(k, -12, -6.8)
    shelf(k, 14.6, 4.6)
    k.box((7.4, 5.0, .1), "rug", (8, 4.6, z + .05), bev=0)
    pelt(k, -7, 2.6, z + .03, 2.6, 2.6, "leather", 90)
    k.tube([(1.8 * math.cos(t), 1 + 1.8 * math.sin(t), 11.4) for t in [i * math.pi / 8 for i in range(16)]], .18, "beam dark", 6, True)
    k.cyl(.42, .45, "beam dark", (0, 1, 11.4), sides=8, bev=.08)
    for i in range(3):
        t = math.pi * i / 3
        k.beam((1.7 * math.cos(t), 1 + 1.7 * math.sin(t), 11.4), (-1.7 * math.cos(t), 1 - 1.7 * math.sin(t), 11.4), .18, .18, "beam light", bev=.03)
    for i in range(6):
        t = 2 * math.pi * i / 6
        k.lathe([(0, 0), (.24, 0), (.13, .08), (.13, .4), (0, .42)], "fabric c", (1.8 * math.cos(t), 1 + 1.8 * math.sin(t), 11.55), sides=6)
    k.tube([(0, 1, 11.5), (0, 1, 14.5)], .07, "soot iron", 4)
    for i in range(4):                                          # herb bundles on the east tie beam
        y = -5 + i * 2.1
        k.lathe([(0, 0), (.34, -.2), (.3, -1.0), (.06, -1.35), (.06, -1.6), (0, -1.6)], "fabric c" if i % 2 else "leather", (12, y, 14.1), sides=7)
        k.tube([(12, y, 14.0), (12, y, 14.6)], .04, "fabric c", 4)
    x, y, h = -13.7, 1.3, 3.2
    k.lathe([(0, 0), (.95, 0), (1.25, h * .5), (.95, h), (.82, h - .08), (0, h - .1)], "beam light", (x, y, z), sides=12)
    for f in (.14, .4, .68, .88):
        rr = .95 + .3 * math.sin(math.pi * f) + .03
        k.tube([(x + rr * math.cos(t), y + rr * math.sin(t), z + h * f) for t in [i * math.pi / 6 for i in range(12)]], .06, "soot iron", 4, True)
    k.module("fittings", INT, role="furniture", note="rug, hearth pelt (orc), wheel chandelier, herbs, barrel")
    k.col("barrel", (2.5, 2.5, 3.2), (x, y, z + 1.6), "fittings")
    k.col("shelf", (1.4, 6.4, 5), (14.6, 4.6, 7.4), "shelf")


def cottage_yard(k):
    r = k.rng
    k.tube([(0, -16.9, 12.2), (0, -16.9, 11.7)], .05, "iron", 4)
    lantern(k, 0, -16.9, 10.8)
    flower_boxes(k, COTTAGE)
    k.log((-13.4, -16.4, 1.55), (-8.2, -16.4, 1.55), .62, "oak dark", 9)
    for x in (-12.4, -9.2):
        k.log((x, -17.0, .45), (x, -15.7, .45), .5, "oak dark", 8)
    k.module("yard-front", EXT, role="prop", note="porch lantern, flower boxes, log bench")
    hay_bale(k, 10.4, -16.4, .9, 4)
    rain_barrel(k, 15.0, -16.3)
    k.module("yard-store", EXT, role="prop", note="hay bale, rain barrel")
    for row in range(4):                                        # woodpile on the west side, behind the window
        for i in range(5 - row % 2):
            y = 4.4 + i * 1.02 + (row % 2) * .5
            k.log((-19.4 + r.uniform(-.1, .1), y, .5 + row * .86), (-18.0, y, .5 + row * .86), .48 * r.uniform(.88, 1.04), "oak dark", 7)
    for y in (3.6, 9.3):
        k.box((1.4, .3, 4.4), "oak dark", (-18.7, y, 2.2), bev=.06)
    k.module("woodpile", EXT, role="prop")
    creeper(k, 14.2, 14.35)
    k.col("bench", (5.2, 1.3, 2.2), (-10.8, -16.4, 1.1), "yard-front")
    k.col("hay", (3.8, 2.2, 1.8), (10.4, -16.4, .9), "yard-store")
    k.col("rain barrel", (2.3, 2.3, 3.2), (15.0, -16.3, 1.6), "yard-store")
    k.col("woodpile", (1.8, 6.0, 4.0), (-18.7, 6.45, 2.0), "woodpile")


def cottage():
    """Half the floor area of the house, same door, wall and window heights: an own layout, not a scaled copy."""
    b, k = start("hideout-cottage", "Hideout cottage")
    H = COTTAGE
    base(k, H)
    walls(k, H)
    gables(k, H, cottage_timbers, 18.2, 25.6)
    cottage_frame(k)
    roof(k, H)
    porch(k, H)
    doors(k, H)
    panes(k, H)
    hearth(k, -7, 6.0, 9, True)
    cottage_furniture(k)
    cottage_yard(k)
    chest(k, 10.5, 9.5, FT)
    fire(k, -7, 6.0)
    lantern_glow(k, 0, -16.9, 10.8)
    k.module("lantern-glow", FLAT, (0, -16.9, 10.8), "flame")
    candles(k, 0, 1, 11.95, 1.8, 6, (11.1, -3.9, 5.3))
    k.free += [("door corridor (x +-3, game z -5..28)", (-3, -28, 2.2), (3, 5, 7.5), ()),
               ("door opening", (-3.9, -15, 2.2), (3.9, -12.2, 10.4), ()),
               ("way to the chest", (3, 0.2, 2.2), (13, 8, 7.0), ()),
               ("way to the hearth", (-11, -1, 2.2), (-3, 5.2, 7.0), ())]
    contract = {"stage": "cottage", "wallsOuter": [34, 28], "door": {"width": 8, "height": 10, "leaves": ["door-left", "door-right"]},
                "stash": {"module": "chest", "bottomCentre": [10.5, 1.4, -9.5], "size": [4, 2.5, 2.5]},
                "lights": [{"module": "ember", "position": [-7, 2.45, -8.5], "color": [255, 160, 80], "brightness": 2, "range": 26},
                           {"module": "lantern-glow", "position": [0, 10.8, 16.9], "color": [255, 190, 110], "brightness": 1.4, "range": 20}]}
    return b, k, contract, (21, 19), {"description": "Half-size variant of the hideout house: 34 x 28 stud timber-framed cottage with thatched roof and porch, the same double door and wall height, five leaded windows, open roof frame, stone hearth, table, bed, shelf and stash chest.",
                                      "notes": "Variant of hideout-house with its own floor plan; not a runtime stage, not wired into the game.",
                                      "nocol": ["glow and glass meshes (window proxies are separate boxes)", "rug, dishes, chandelier, herbs", "shutters, flower boxes, barge boards, ridge, porch lantern"]}


# ------------------------------------------------------------------ beauty renders (never saved)
def beauty():
    aid = Path(bpy.data.filepath).stem
    out = REPO / "assets/previews" / aid
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device, sc.cycles.samples, sc.cycles.use_denoising = "CPU", 40, True
    sc.render.resolution_x, sc.render.resolution_y = 1280, 800
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("beauty")
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value, bg.inputs[1].default_value = (.5, .66, .9, 1), .8
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle, sun.data.color = 3.0, .03, (1, .9, .74)
    sun.rotation_euler = (math.radians(48), 0, math.radians(38))
    sc.collection.objects.link(sun)
    me = bpy.data.meshes.new("ground")
    me.from_pydata([(-400, -400, -.02), (400, -400, -.02), (400, 400, -.02), (-400, 400, -.02)], [], [(0, 1, 2, 3)])
    gm = bpy.data.materials.new("ground")
    gm.use_nodes = True
    gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.12, .2, .05, 1)
    me.materials.append(gm)
    sc.collection.objects.link(bpy.data.objects.new("ground", me))
    lights = {"hideout-house": [(-14, 11.6, 4.0, 3500), (0, 4, 10.6, 7000), (7, -21.6, 9, 700)], "hideout-cottage": [(-7, 5.6, 4.0, 2400), (0, 1, 10.4, 4000), (0, -17.5, 10.6, 450)],
              "hideout-tent": [(-3.6, -10.6, 5.2, 900), (0, 0, 4.5, 700)],
              "hideout-campfire": [(0, 0, 3.6, 2500)]}[aid]
    for x, y, z, e in lights:
        d = bpy.data.lights.new("point", "POINT")
        d.energy, d.color, d.shadow_soft_size = e, (1, .66, .34), .6
        o = bpy.data.objects.new("point", d)
        o.location = (x, y, z)
        sc.collection.objects.link(o)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.clip_end = 2000
    sc.collection.objects.link(cam)
    sc.camera = cam
    shots = {
        "hideout-house": [("beauty-front-left", (-38, -58, 17), (0, -4, 12), 32), ("beauty-rear-right", (46, 54, 24), (0, 0, 13), 32), ("beauty-door", (5, -48, 7), (0, -18, 10), 34),
                          ("interior-from-door", (1.5, -16.5, 8), (-3, 12, 6.5), 17), ("interior-to-door", (19, 16.5, 9), (-6, -12, 5), 17)],
        "hideout-cottage": [("beauty-front-left", (-29, -45, 14), (0, -3, 10), 32), ("beauty-rear-right", (35, 42, 19), (0, 0, 10.5), 32), ("beauty-door", (4, -38, 7), (0, -12, 9.5), 34),
                            ("interior-from-door", (1.5, -11, 7.6), (-1.5, 8, 6), 16), ("interior-to-door", (13, 11.2, 8.4), (-5, -8, 4.5), 16)],
        "hideout-tent": [("beauty-front", (-13, -27, 7), (0, -2, 3.2), 34), ("beauty-rear", (18, 20, 9), (0, 0, 3), 34), ("interior-from-door", (.6, -8.6, 3.8), (-.6, 5, 1.4), 20)],
        "hideout-campfire": [("beauty-front", (-9, -17, 8), (0, 0, 2.2), 36), ("beauty-rear", (13, 14, 7), (0, 0, 2.2), 36)]}[aid]
    for name, pos, look, lens in shots:
        cam.location = pos
        cam.data.lens = lens
        cam.rotation_euler = (Vector(look) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = str(out / f"{name}.png")
        bpy.ops.render.render(write_still=True)


BUILDERS = {"hideout-campfire": campfire, "hideout-tent": tent, "hideout-house": house, "hideout-cottage": cottage}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--beauty" in argv:
        return beauty()
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(BUILDERS)
    for aid in only:
        b, k, contract, foot, extra = BUILDERS[aid]()
        extra = {"notes": "Replaces the plain-Part recipe of src/shared/Eldoria/HideoutBuild.luau later; runtime unchanged in this slice.", **extra, "generator": GEN, "pivot": PIVOT, "max_triangles": 90000}
        finalize(b, k, extra, contract, foot, "--replace" in argv)


if __name__ == "__main__":
    main()
