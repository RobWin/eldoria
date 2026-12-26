"""Paving and waterside modules of the town kit: paving tile, low wall, pier deck, pile, stilt platform, ladder, bollard.
Registered by tools/gen/town_kit.py (MODULES). Studs, z up, front -Y. Ground modules: z = 0 is the ground, pivot at the middle of the
footprint. Water modules: z = 0 is the water surface, so piles reach below it; deck tops are 4 (pier) and 9 (stilt platform) above it."""
from __future__ import annotations

import random

from town_kit_geo import TP, Tr, V

WHITE = (1.0, 1.0, 1.0)
PAVE = 16.0          # paving tile edge
DECK_Z = 4.0         # top of the pier deck above the water
STILT_Z = 9.0        # top of the stilt platform above the water


def tintr(rng, lo=0.86, hi=1.0):
    t = rng.uniform(lo, hi)
    return (t, t, t)


def make_paving():
    p, b = TP("paving", seed=301), TP("base", seed=303)
    rng = random.Random(7)
    b.box(-PAVE / 2, PAVE / 2, -PAVE / 2, PAVE / 2, -0.6, 0.35, "stone dark", skip=("-z",))
    n, g = 4, 0.28                                          # 4 x 4 cobbles, 0.28 mortar gap
    c = PAVE / n
    for i in range(n):
        for j in range(n):
            x0, y0 = -PAVE / 2 + i * c + g / 2, -PAVE / 2 + j * c + g / 2
            h = rng.uniform(0.62, 0.8)
            c_ = "stone" if (i + j) % 3 else "stone dark"
            # cobbles with a slightly domed top: a low box and a smaller cap
            p.box(x0, x0 + c - g, y0, y0 + c - g, 0.3, h - 0.12, c_, tintr(rng), skip=("-z",))
            p.box(x0 + 0.25, x0 + c - g - 0.25, y0 + 0.25, y0 + c - g - 0.25, h - 0.12, h, c_, tintr(rng, 0.9, 1.0), skip=("-z",))
    return [b, p], dict(col=[("slab", (PAVE, PAVE, 0.8), (0, 0, 0.2))], col_note="one flat slab box, walk-over surface 0.8 above the pivot")


def make_low_wall():
    p, c = TP("wall", seed=311), TP("coping", seed=313)
    rng = random.Random(11)
    L_, T, H = 16.0, 1.8, 4.6
    z = 0.0
    for k, h in enumerate((1.1, 1.0, 0.95, 0.9)):           # courses of ashlar, staggered joints
        x = -L_ / 2
        off = 0.0 if k % 2 == 0 else 1.7
        while x < L_ / 2 - 0.05:
            w = min(rng.uniform(2.6, 3.8) if x > -L_ / 2 or off == 0 else off, L_ / 2 - x)
            if x == -L_ / 2 and off:
                w = off
            c_ = "stone" if rng.random() > 0.3 else "stone dark"
            p.box(x + 0.04, x + w - 0.04, -T / 2, T / 2, z, z + h - 0.04, c_, tintr(rng), skip=("-z",))
            x += w
        z += h
    c.box(-L_ / 2 - 0.15, L_ / 2 + 0.15, -T / 2 - 0.3, T / 2 + 0.3, H - 0.55, H, "stone dark", skip=("-z",))
    for sx in (-1, 1):                                       # end pillar caps so two walls meet cleanly
        c.box(sx * (L_ / 2 - 0.9) - 0.9, sx * (L_ / 2 - 0.9) + 0.9, -T / 2 - 0.1, T / 2 + 0.1, H, H + 0.5, "stone", skip=("-z",))
    return [p, c], dict(col=[("wall", (L_, T, H), (0, 0, H / 2))], col_note="one box; 4.6 high, so not jumpable")


def planks(p, x0, x1, y0, y1, z0, z1, rng, along="x", gap=0.12, w=1.5):
    n = max(1, int(round((y1 - y0) / w)))
    pw = (y1 - y0) / n
    for i in range(n):
        ya = y0 + i * pw
        t = tintr(rng, 0.84, 1.0)
        cut = rng.uniform(0.35, 0.65) * (x1 - x0) + x0 if rng.random() < 0.6 else None
        for a, b in ([(x0, cut), (cut, x1)] if cut else [(x0, x1)]):
            p.box(a + (0.06 if cut and a == cut else 0.0), b - (0.06 if cut and b == cut else 0.0), ya + gap / 2, ya + pw - gap / 2, z0, z1,
                  "oak" if rng.random() > 0.25 else "oak dark", t, vdir=V((1, 0, 0)))


def pile_geo(p, x, y, z0, z1, r=0.75, rope=True):
    """Round-ish (octagonal) pile from z0 to z1 with a chamfered top, band and rope."""
    p.lathe([(0, z0), (r, z0), (r * 1.05, (z0 + z1) / 2), (r, z1 - 0.7), (r * 0.8, z1 - 0.25), (r * 0.55, z1), (0, z1)], 8, "oak dark", WHITE, Tr(x, y, 0), 11.0)
    if rope:
        zr = z1 - 2.1
        p.lathe([(r * 0.98, zr), (r * 1.2, zr + 0.18), (r * 1.2, zr + 0.62), (r * 0.98, zr + 0.8)], 8, "thatch", (0.62, 0.55, 0.42), Tr(x, y, 0), 11.0)
        p.lathe([(r * 0.98, zr + 0.8), (r * 1.2, zr + 0.98), (r * 1.2, zr + 1.4), (r * 0.98, zr + 1.6)], 8, "thatch", (0.55, 0.48, 0.37), Tr(x, y, 0), 11.0)


def make_pier_deck():
    p, s, g = TP("deck", seed=321), TP("frame", seed=323), TP("rail", seed=325)
    rng = random.Random(21)
    W, D = 16.0, 12.0
    planks(p, -W / 2, W / 2, -D / 2 + 0.9, D / 2 - 0.9, DECK_Z - 0.55, DECK_Z, rng)
    for sy in (-1, 1):                                       # edge beams, proud of the planks
        s.box(-W / 2, W / 2, sy * (D / 2 - 0.45) - 0.45, sy * (D / 2 - 0.45) + 0.45, DECK_Z - 1.5, DECK_Z + 0.1, "oak dark", tintr(rng, 0.9, 1.0))
    for i in range(5):                                       # cross joists under the planks, ends visible
        x = -W / 2 + 1.0 + i * (W - 2.0) / 4
        s.box(x - 0.55, x + 0.55, -D / 2 - 0.3, D / 2 + 0.3, DECK_Z - 1.95, DECK_Z - 0.55, "oak", tintr(rng, 0.85, 1.0))
    for sx in (-1, 1):                                       # corner piles with rope
        for sy in (-1, 1):
            pile_geo(s, sx * (W / 2 - 0.9), sy * (D / 2 - 0.9), -6.0, DECK_Z + 2.0)
    for sy in (-1, 1):                                       # mooring cleats on the edge beams
        s.box(-1.2, 1.2, sy * (D / 2 - 0.45) - 0.3, sy * (D / 2 - 0.45) + 0.3, DECK_Z + 0.1, DECK_Z + 0.6, "iron")
    yb = D / 2 - 0.9                                         # back rail on posts
    g.beam(V((-W / 2 + 0.9, yb, DECK_Z + 3.0)), V((W / 2 - 0.9, yb, DECK_Z + 3.0)), 0.5, 0.5, "oak")
    g.beam(V((-W / 2 + 0.9, yb, DECK_Z + 1.4)), V((W / 2 - 0.9, yb, DECK_Z + 1.4)), 0.4, 0.4, "oak dark")
    for k in range(5):
        x = -W / 2 + 0.9 + k * (W - 1.8) / 4
        g.box(x - 0.3, x + 0.3, yb - 0.3, yb + 0.3, DECK_Z, DECK_Z + 3.25, "oak dark")
    return [p, s, g], dict(col=[("deck", (W, D, 1.9), (0, 0, DECK_Z - 0.95)), ("rail", (W, 0.8, 3.0), (0, D / 2 - 0.9, DECK_Z + 1.5))],
                           col_note="deck as one box; the rail is a thin box; piles are visual only and sit inside the deck column")


def make_pile():
    p = TP("pile", seed=331)
    pile_geo(p, 0, 0, -8.0, 8.0, r=0.9)
    p.box(-0.5, 0.5, 0.88, 1.25, 0.0, 6.0, "iron", skip=("-z",))      # iron strap band to the quay face
    return [p], dict(col=[("pile", (1.8, 1.8, 16.0), (0, 0, 0))], col_note="one box; 16 tall, foot 8 below the water, top 8 above")


def make_stilt_platform():
    p, s, g = TP("deck", seed=341), TP("legs", seed=343), TP("rail", seed=345)
    rng = random.Random(31)
    W, D = 16.0, 16.0
    planks(p, -W / 2, W / 2, -D / 2 + 0.8, D / 2 - 0.8, STILT_Z - 0.55, STILT_Z, rng, gap=0.14)
    for sy in (-1, 1):
        s.box(-W / 2, W / 2, sy * (D / 2 - 0.4) - 0.4, sy * (D / 2 - 0.4) + 0.4, STILT_Z - 1.6, STILT_Z + 0.1, "oak dark")
    for i in range(5):
        x = -W / 2 + 1.0 + i * (W - 2.0) / 4
        s.box(x - 0.5, x + 0.5, -D / 2 - 0.2, D / 2 + 0.2, STILT_Z - 2.0, STILT_Z - 0.55, "oak", tintr(rng, 0.85, 1.0))
    for sx in (-1, 1):
        for sy in (-1, 1):
            pile_geo(s, sx * (W / 2 - 1.1), sy * (D / 2 - 1.1), -7.0, STILT_Z + 5.6, r=0.85, rope=False)
    for sx in (-1, 1):                                       # X braces between the legs, front and back
        for sy in (-1, 1):
            a = V((sx * (W / 2 - 1.1), sy * (D / 2 - 1.1), -1.0))
            b = V((-sx * (W / 2 - 1.1), sy * (D / 2 - 1.1), STILT_Z - 2.4))
            if sx > 0:
                s.beam(a, b, 0.55, 0.55, "oak")
    for sy in (-1, 1):                                       # side braces
        for sx in (-1, 1):
            a = V((sx * (W / 2 - 1.1), -sy * (D / 2 - 1.1), -1.0))
            b = V((sx * (W / 2 - 1.1), sy * (D / 2 - 1.1), STILT_Z - 2.4))
            if sy > 0:
                s.beam(a, b, 0.55, 0.55, "oak")
    # railing on back and both sides; the front (-Y) stays open for the ladder
    zr = STILT_Z + 3.2
    for a, b in (((-1, 1), (1, 1)), ((-1, -1), (-1, 1)), ((1, -1), (1, 1))):
        pa, pb = V((a[0] * (W / 2 - 1.1), a[1] * (D / 2 - 1.1), zr)), V((b[0] * (W / 2 - 1.1), b[1] * (D / 2 - 1.1), zr))
        g.beam(pa, pb, 0.5, 0.5, "oak")
        g.beam(pa - V((0, 0, 1.7)), pb - V((0, 0, 1.7)), 0.4, 0.4, "oak dark")
        for k in range(1, 6):
            q = pa + (pb - pa) * k / 6
            g.box(q.x - 0.22, q.x + 0.22, q.y - 0.22, q.y + 0.22, STILT_Z, zr, "oak dark")
    g.box(-W / 2 + 4.0, W / 2 - 4.0, -D / 2 - 0.15, -D / 2 + 0.55, STILT_Z + 0.0, STILT_Z + 0.5, "oak", skip=("-z",))     # threshold plank at the ladder gap
    return [p, s, g], dict(col=[("deck", (W, D, 2.0), (0, 0, STILT_Z - 1.0)), ("rail back", (W, 0.8, 3.2), (0, D / 2 - 1.1, STILT_Z + 1.6)),
                                ("rail left", (0.8, D, 3.2), (-W / 2 + 1.1, 0, STILT_Z + 1.6)), ("rail right", (0.8, D, 3.2), (W / 2 - 1.1, 0, STILT_Z + 1.6))],
                           col_note="deck and three rails as boxes; the front is open, the legs reach 7 below the water")


def make_ladder():
    p = TP("ladder", seed=351)
    H, W = 12.0, 3.0
    for sx in (-1, 1):
        p.box(sx * W / 2 - 0.3, sx * W / 2 + 0.3, 0.0, 0.7, -0.5, H, "oak dark")
    n = 11
    for i in range(n):
        z = 0.9 + i * (H - 1.8) / (n - 1)
        p.box(-W / 2, W / 2, 0.05, 0.6, z - 0.22, z + 0.22, "oak")
        p.box(-W / 2 - 0.45, -W / 2 - 0.3, 0.0, 0.75, z - 0.2, z + 0.2, "iron")
    return [p], dict(col=[("ladder", (W + 0.6, 1.2, H), (0, 0.3, H / 2 - 0.25))], col_note="one thin box; the climb itself is a gameplay volume, not authored here")


def make_bollard():
    p, r = TP("bollard", seed=361), TP("rope", seed=363)
    p.lathe([(0, 0), (1.5, 0), (1.5, 0.5), (1.15, 0.7), (1.0, 1.3), (1.05, 3.0), (1.45, 3.35), (1.5, 3.8), (1.2, 4.2), (0.6, 4.4), (0, 4.4)], 8, "stone", WHITE, None, 11.0)
    p.lathe([(1.0, 2.0), (1.1, 2.05), (1.1, 2.25), (1.0, 2.3)], 8, "iron")
    for k in range(6):                                       # coiled rope turns on the neck
        z = 1.15 + k * 0.28
        r.lathe([(0.95, z), (1.25, z + 0.08), (1.25, z + 0.24), (0.95, z + 0.32)], 8, "thatch", (0.6, 0.52, 0.4), None, 11.0 + k * 3)
    return [p, r], dict(col=[("post", (3.0, 3.0, 4.4), (0, 0, 2.2))], col_note="one box")


MODULES = []


def reg(asset_id, desc, pivot, group, fn, tags=()):
    MODULES.append((asset_id, desc, pivot, group, fn, tuple(tags)))


GROUND = "middle of the footprint, ground z = 0 (walking surface of the finished square), front at -Y (glTF +Z)"
WATER = "middle of the footprint, z = 0 is the water surface (piles reach below it), front at -Y (glTF +Z)"
reg("env-townkit-paving-tile", "Cobble paving tile 16 x 16 studs, 4 x 4 stone cobbles on a mortar bed, tiles in any grid", GROUND + "; top 0.8", "paving", make_paving, ("paving", "tile"))
reg("env-townkit-low-wall", "Low ashlar wall 16 long, 1.8 thick, 4.6 high with a stone coping and end pillar caps, for quays, gardens and square edges", GROUND, "wall", make_low_wall, ("wall", "quay"))
reg("env-townkit-pier-deck", "Pier deck module 16 x 12 studs: oak planks in a random bond on edge beams and joists, four rope-wrapped corner piles, mooring cleats and a back rail; deck top 4 above the water", WATER, "pier", make_pier_deck, ("pier", "deck", "water"))
reg("env-townkit-pile", "Single mooring pile 16 studs tall (foot 8 below the water, top 8 above) with a chamfered head, rope bands and an iron strap", WATER, "pier", make_pile, ("pier", "pile", "water"))
reg("env-townkit-stilt-platform", "Stilt platform 16 x 16 studs for a stilt house: plank deck 9 above the water on four legs with cross braces, rails on three sides, open front for a ladder", WATER, "pier", make_stilt_platform, ("pier", "stilt", "water"))
reg("env-townkit-ladder", "Wooden ladder 12 studs tall, 3 wide, with 11 rungs and iron brackets, leaning on the wall plane at y = 0", "foot of the ladder, wall plane at y = 0, rungs towards -Y", "pier", make_ladder, ("pier", "ladder"))
reg("env-townkit-bollard", "Quay bollard: stone mooring post 4.4 tall with an iron ring and rope turns", "foot of the post, ground z = 0", "pier", make_bollard, ("pier", "bollard", "quay"))
