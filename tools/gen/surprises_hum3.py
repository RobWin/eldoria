"""Humans batch 5: enterable buildings (cottage, smithy, inn) and village path pieces (Greenvale palette).

Metres, Z up, front -Y (the door is in the front wall), ground z = 0, one mesh per id. Every house is a real shell: floor, four walls
with a door opening and window openings, gable roof, chimney. The collision proxies are the wall segments themselves (computed
from the same geometry as the visible walls), so the doorway and the room are free; the interior and the door lane are declared as
passable volumes and checked against the proxies by the collision-spec step. Roofs and chimneys are not declared walkable.
Interior dressing (table, bed, hearth, shelf, loot containers) is placed by the placer on the snap points.
"""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk

S = lambda *p: list(p)  # noqa: E731
T = 0.25  # wall thickness
FLOOR = 0.15


def run(axis, fixed, lo, hi, z0, z1, thick, openings):
    """Wall segments (size, loc) along `axis` ('x' or 'y') at the other coordinate `fixed`, with (centre, width, sill, top) openings."""
    segs = []

    def add(a0, a1, za, zb):
        if a1 - a0 > 0.02 and zb - za > 0.02:
            length, c = a1 - a0, (a0 + a1) / 2
            size = (length, thick, zb - za) if axis == "x" else (thick, length, zb - za)
            loc = (c, fixed, (za + zb) / 2) if axis == "x" else (fixed, c, (za + zb) / 2)
            segs.append((size, loc))
    cur = lo
    for c, w, sill, top in sorted(openings):
        add(cur, c - w / 2, z0, z1)
        add(c - w / 2, c + w / 2, z0, sill)
        add(c - w / 2, c + w / 2, top, z1)
        cur = c + w / 2
    add(cur, hi, z0, z1)
    return segs


def walls(P):
    W, D, E = P["W"], P["D"], P["eave"]
    door = (P["door_x"], P["door_w"], FLOOR, P["door_h"])
    fy, by = -D / 2 + T / 2, D / 2 - T / 2
    sx = W / 2 - T / 2
    out = []
    out += [("front " + str(i), s) for i, s in enumerate(run("x", fy, -W / 2, W / 2, FLOOR, E, T, [door] + [(c, w, 1.0, 1.9) for c, w in P["front_win"]]))]
    out += [("back " + str(i), s) for i, s in enumerate(run("x", by, -W / 2, W / 2, FLOOR, E, T, [(c, w, 1.0, 1.9) for c, w in P["back_win"]]))]
    out += [("side L " + str(i), s) for i, s in enumerate(run("y", -sx, -D / 2 + T, D / 2 - T, FLOOR, E, T, [(c, w, 1.0, 1.9) for c, w in P["side_win"]]))]
    out += [("side R " + str(i), s) for i, s in enumerate(run("y", sx, -D / 2 + T, D / 2 - T, FLOOR, E, T, [(c, w, 1.0, 1.9) for c, w in P["side_win"]]))]
    return out


def collision(P):
    """Proxy list (name, size, loc): floor plus every wall segment; the ground-floor lintels are included (they are walls)."""
    W, D = P["W"], P["D"]
    col = [("floor", (W + 0.2, D + 0.2, FLOOR), (0, 0, FLOOR / 2)), ("stoop", (P["door_w"] + 0.8, 0.8, FLOOR), (P["door_x"], -D / 2 - 0.4, FLOOR / 2))]
    col += [(n, s[0], s[1]) for n, s in walls(P)]
    return col


def passable(P):
    W, D = P["W"], P["D"]
    return [("room", (W - 2 * T - 0.2, D - 2 * T - 0.2, 2.2), (0, 0, FLOOR + 0.1 + 1.1)),
            ("door lane", (P["door_w"] - 0.2, 1.4, P["door_h"] - FLOOR - 0.2), (P["door_x"], -D / 2 + T / 2, FLOOR + 0.1 + (P["door_h"] - FLOOR - 0.2) / 2))]


def house(a, w, P):
    W, D, E, rh = P["W"], P["D"], P["eave"], P["rh"]
    wall_m, trim_m, roof_m, base_m = pm(w, P["wall"]), pm(w, "oak_dark"), pm(w, P["roof"]), pm(w, P["base"])
    bx(a, "floor", (W + 0.2, D + 0.2, FLOOR), pm(w, "oak"), loc=(0, 0, FLOOR / 2), bevel=0.02)
    bx(a, "stoop", (P["door_w"] + 0.8, 0.8, FLOOR), pm(w, "stone"), loc=(P["door_x"], -D / 2 - 0.4, FLOOR / 2), bevel=0.02)
    for n, (size, loc) in walls(P):
        low = loc[2] < 1.0 and size[2] < 1.2          # plinth-height pieces under windows use the base material
        bx(a, n, size, base_m if (P["stone_base"] and low) else wall_m, loc=loc, bevel=0.01)
    # frames: door posts and lintel, window sills
    dx, dw, dh = P["door_x"], P["door_w"], P["door_h"]
    for sx in (-1, 1):
        bx(a, f"door post {sx}", (0.12, T + 0.06, dh - FLOOR), trim_m, loc=(dx + sx * (dw / 2 + 0.04), -D / 2 + T / 2, FLOOR + (dh - FLOOR) / 2), bevel=0)
    bx(a, "door lintel", (dw + 0.3, T + 0.06, 0.14), trim_m, loc=(dx, -D / 2 + T / 2, dh + 0.07), bevel=0)
    for i, (c, ww) in enumerate(P["front_win"]):
        bx(a, f"front sill {i}", (ww + 0.2, T + 0.12, 0.07), trim_m, loc=(c, -D / 2 + T / 2 - 0.03, 1.0 - 0.03), bevel=0)
        for sx in (-1, 1):
            bx(a, f"front jamb {i}{sx}", (0.07, T + 0.04, 0.9), trim_m, loc=(c + sx * (ww / 2 + 0.03), -D / 2 + T / 2, 1.45), bevel=0)
        bx(a, f"front head {i}", (ww + 0.2, T + 0.04, 0.07), trim_m, loc=(c, -D / 2 + T / 2, 1.93), bevel=0)
    # gable ends (wall material) and roof panels
    for sy in (-1, 1):
        C.slab(a, f"gable {sy}", [(-W / 2, 0), (W / 2, 0), (0, rh)], T, wall_m, loc=(0, sy * (D / 2 - T / 2), E), axis="Y")
    ov = 0.35
    half = W / 2 + ov
    ez = E - ov * rh / (W / 2)
    ang = math.degrees(math.atan2(E + rh - ez, half))
    ln = math.hypot(half, E + rh - ez)
    for sx in (-1, 1):
        bx(a, f"roof {sx}", (ln, D + 0.6, 0.14), roof_m, loc=(sx * half / 2, 0, (E + rh + ez) / 2), rot=(0, sx * ang, 0), bevel=0)
    bx(a, "ridge cap", (0.2, D + 0.7, 0.12), trim_m, loc=(0, 0, E + rh + 0.05), bevel=0)
    # chimney against the back wall (outside), through the roof line
    cx = P["chim_x"]
    bx(a, "chimney", (P["chim_w"], 0.8, E + rh + 0.7), pm(w, "stone"), loc=(cx, D / 2 + 0.25, (E + rh + 0.7) / 2), bevel=0.02)
    bx(a, "chimney cap", (P["chim_w"] + 0.15, 0.95, 0.12), pm(w, "stone_dark"), loc=(cx, D / 2 + 0.25, E + rh + 0.76), bevel=0)
    # corner posts (half-timber look) on the front corners
    for sx in (-1, 1):
        bx(a, f"corner post {sx}", (0.16, 0.16, E - FLOOR), trim_m, loc=(sx * (W / 2 - 0.02), -D / 2 + 0.02, FLOOR + (E - FLOOR) / 2), bevel=0)
    P.get("extras", lambda a, w, P: None)(a, w, P)


def inn_extras(a, w, P):
    D = P["D"]
    iron, brass, glow = pm(w, "iron"), pm(w, "brass"), pm(w, "lamp_glow")
    bx(a, "sign arm", (0.08, 1.1, 0.08), iron, loc=(P["W"] / 2 - 0.35, -D / 2 - 0.55 + 0.02, 3.0), bevel=0)
    bx(a, "sign board", (0.05, 0.8, 0.55), pm(w, "barn_red"), loc=(P["W"] / 2 - 0.35, -D / 2 - 0.75, 2.62), bevel=0)
    for dy in (-0.3, 0.3):
        bx(a, f"sign chain {dy}", (0.03, 0.03, 0.18), iron, loc=(P["W"] / 2 - 0.35, -D / 2 - 0.75 + dy, 2.89), bevel=0)
    C.cylinder(a, "lantern", 0.08, 0.2, brass, loc=(-P["W"] / 2 + 0.45, -D / 2 - 0.12, 2.1), sides=6, bevel=0)
    bx(a, "lantern bracket", (0.06, 0.2, 0.06), iron, loc=(-P["W"] / 2 + 0.45, -D / 2 - 0.05, 2.25), bevel=0)
    C.gem(a, "lantern glow", 0.06, 0.12, 0.0, glow, loc=(-P["W"] / 2 + 0.45, -D / 2 - 0.12, 2.1), sides=5)


def smithy_extras(a, w, P):
    D = P["D"]
    bx(a, "awning post L", (0.14, 0.14, 2.4), pm(w, "oak_dark"), loc=(-P["W"] / 2 + 0.3, -D / 2 - 1.5, 1.2), bevel=0)
    bx(a, "awning post R", (0.14, 0.14, 2.4), pm(w, "oak_dark"), loc=(P["W"] / 2 - 0.3, -D / 2 - 1.5, 1.2), bevel=0)
    bx(a, "awning beam", (P["W"] - 0.3, 0.14, 0.14), pm(w, "oak_dark"), loc=(0, -D / 2 - 1.5, 2.4), bevel=0)
    bx(a, "awning roof", (P["W"], 1.9, 0.08), pm(w, "thatch"), loc=(0, -D / 2 - 0.6, 2.56), rot=(-7, 0, 0), bevel=0)
    bx(a, "awning rafter", (0.1, 1.7, 0.1), pm(w, "oak_dark"), loc=(0, -D / 2 - 0.6, 2.46), rot=(-7, 0, 0), bevel=0)


def hut_extras(a, w, P):
    oak, oakd, thatch = pm(w, "oak"), pm(w, "oak_dark"), pm(w, "thatch")
    for i in range(3):
        C.cylinder(a, f"log {i}", 0.14, 1.2, oak, loc=(P["W"] / 2 + 0.4, -0.5 + i * 0.3, 0.18 + (i % 2) * 0.22), rot=(90, 0, 0), sides=6, bevel=0)
    for sx in (-1, 1):
        C.cylinder(a, f"rack post {sx}", 0.05, 1.6, oakd, loc=(-P["W"] / 2 - 0.5 + sx * 0.5, -P["D"] / 2 - 0.5, 0.8), sides=5, bevel=0)
    bx(a, "rack bar", (1.1, 0.06, 0.06), oakd, loc=(-P["W"] / 2 - 0.5, -P["D"] / 2 - 0.5, 1.55), bevel=0)
    for i in range(4):
        C.cylinder(a, f"herb {i}", 0.05, 0.4, thatch, loc=(-P["W"] / 2 - 0.9 + i * 0.25, -P["D"] / 2 - 0.5, 1.3), sides=5, radius_top=0.1, bevel=0)


COTTAGE = dict(W=5.0, D=4.4, eave=2.6, rh=1.7, door_x=-0.9, door_w=1.0, door_h=2.1, front_win=[(1.3, 0.9)], back_win=[(0.0, 0.8)], side_win=[(0.0, 0.9)],
               wall="plaster", base="stone", stone_base=False, roof="thatch", chim_x=1.4, chim_w=0.9)
SMITHY = dict(W=6.0, D=5.0, eave=2.9, rh=1.5, door_x=0.0, door_w=1.7, door_h=2.2, front_win=[(-2.0, 0.9), (2.0, 0.9)], back_win=[(-1.2, 0.8)], side_win=[(0.5, 1.0)],
              wall="stone", base="stone_dark", stone_base=True, roof="roof_red", chim_x=-1.8, chim_w=1.2, extras=smithy_extras)
INN = dict(W=8.0, D=6.0, eave=3.3, rh=2.1, door_x=0.0, door_w=1.5, door_h=2.2, front_win=[(-2.6, 1.0), (-1.4, 0.9), (1.8, 1.0), (3.0, 0.9)], back_win=[(-2.0, 0.9), (2.0, 0.9)],
           side_win=[(-1.5, 0.9), (1.5, 0.9)], wall="plaster", base="stone", stone_base=False, roof="roof_red", chim_x=2.6, chim_w=1.0, extras=inn_extras)


HUT = dict(W=4.2, D=3.8, eave=2.4, rh=1.8, door_x=0.0, door_w=0.95, door_h=2.0, front_win=[(1.25, 0.7)], back_win=[], side_win=[(0.0, 0.8)],
           wall="plaster", base="stone", stone_base=False, roof="thatch", chim_x=-1.2, chim_w=0.7, extras=hut_extras)


def smithy_house(a, rng, w):
    house(a, w, SMITHY)


def inn_house(a, rng, w):
    house(a, w, INN)


def interior_snaps(P):
    W, D = P["W"], P["D"]
    return S(("door", "entrance", P["door_x"], -D / 2 - 0.5, 0.0, 0), ("inside", "interior-link", 0, 0, FLOOR, 0),
             ("loot A", "loot-spawn", -(W / 2 - 0.8), D / 2 - 0.8, FLOOR, 0), ("loot B", "loot-spawn", W / 2 - 0.8, D / 2 - 0.8, FLOOR, 0),
             ("hearth wall", "wall", P["chim_x"], D / 2 - T, FLOOR, 0), ("light", "light", 0, 0, 2.3, 0), ("furniture", "prop-slot", 0, 0.3, FLOOR, 0))


PIECES = [
    make_piece("smithy-house", "Humans enterable smithy", "Stone smithy with wide double door, windows, big chimney and a front awning: room for the anvil/forge prop and loot.", "hum", smithy_house,
               snaps=interior_snaps(SMITHY), col=collision(SMITHY), passable=passable(SMITHY), nocol=["roof panels and ridge cap (above 2.9 m)", "chimney", "front awning (above 2.2 m)"], max_tris=1800),
    make_piece("inn-house", "Humans enterable inn", "Plaster inn with double door, eight windows, sign and lantern; large room for bar, tables and loot.", "hum", inn_house,
               snaps=interior_snaps(INN), col=collision(INN), passable=passable(INN), nocol=["roof panels and ridge cap (above 3.3 m)", "chimney", "sign board, arm and lantern"], max_tris=2200),
]
