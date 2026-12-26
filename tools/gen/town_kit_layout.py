"""Town-square layout and house-interior furniture plan of the town kit. Reference for the later Studio builder (docs/TOWN-KIT.md).

  py -I tools/gen/town_kit_layout.py --check        furniture inside the shell, no overlaps, door apron clear (pure Python)
  blender ... --python tools/gen/town_kit_preview.py -- --square   (calls square() below; needs bpy)

Units: studs; x east, y north, z up; yaw in degrees about z; a module's front is -Y, so yaw 0 looks south (-Y),
yaw 90 looks east (+X), yaw 180 north, yaw -90 west. `c` marks modules whose pivot is a corner (crownkeep): the preview centres them on
their bounding box. Furniture is reused as built (env-surprise-hum-*), only placed.
"""
from __future__ import annotations

import sys
from pathlib import Path

S = 1.0                # the .blend modules are authored in studs (1 unit = 1 stud = 0.28 m), so the preview scene is in studs too
TK = "env-townkit-"
HUM = "env-surprise-hum-"
CK = "env-greenvale-crownkeep-"

# ------------------------------------------------------------------ furniture inside the ground storeys
# footprint in studs after scale (x, y) at yaw 0, from assets/specs/env-surprise-hum-*.json
FOOTPRINT = {
    "cottage-bed": (4.64, 9.46), "cottage-hearth": (11.45, 6.25), "cottage-shelf": (5.0, 1.43), "cottage-table": (6.07, 6.21),
    "crate-stack": (7.21, 4.02), "inn-bar": (13.57, 10.2), "tavern-table": (8.27, 8.97),
}
# interior x/y half extents (wall thickness 1), door centre x on the front wall (y = -D/2), door width 9
HOUSE = {"s": dict(W=16.0, D=18.0, door=0.0), "m": dict(W=22.0, D=20.0, door=-4.0), "l": dict(W=28.0, D=22.0, door=-7.5)}
APRON_DEPTH = 7.5        # clear strip inside the door, 7.5 deep, door width + 1 stud each side
# (module, x, y, yaw, scale) in the house frame (centre of the footprint, door wall at -Y)
FURNITURE = {
    "s": [("cottage-bed", -2.2, 5.6, 90, 1.0), ("cottage-shelf", -6.25, 0.5, 90, 1.0), ("crate-stack", 5.3, 3.0, 90, 0.8)],
    "m": [("cottage-hearth", 5.2, 6.5, 0, 0.8), ("cottage-bed", -7.6, 4.2, 0, 1.0), ("cottage-table", -2.3, 1.7, 0, 0.9),
          ("cottage-shelf", 9.25, -0.5, -90, 1.0), ("crate-stack", 5.6, -6.8, 0, 1.0)],
    "l": [("inn-bar", 6.0, 4.9, 0, 1.0), ("cottage-hearth", -10.5, 4.0, 90, 0.8), ("tavern-table", -4.5, 2.6, 0, 0.8),
          ("tavern-table", 6.0, -5.4, 0, 0.8), ("crate-stack", 11.0, -6.8, 90, 0.7)],
}
FURNITURE_NOTE = {
    "cottage-hearth": "scale 0.8: the full hearth is 15.8 tall and would break the 13.25 ceiling; at 0.8 it is 12.7",
    "inn-bar": "back wall; the counter faces the room",
}


def rect(item):
    name, x, y, yaw, k = item
    w, d = FOOTPRINT[name]
    w, d = w * k, d * k
    if abs(yaw) % 180 == 90:
        w, d = d, w
    return (x - w / 2, y - d / 2, x + w / 2, y + d / 2)


def apron(key):
    h = HOUSE[key]
    return (h["door"] - 4.5 - 1.0, -h["D"] / 2 + 1.0, h["door"] + 4.5 + 1.0, -h["D"] / 2 + 1.0 + APRON_DEPTH)


def overlap(a, b, gap=0.0):
    return a[0] < b[2] + gap and b[0] < a[2] + gap and a[1] < b[3] + gap and b[1] < a[3] + gap


def check():
    errs = []
    for key, items in FURNITURE.items():
        h = HOUSE[key]
        ix, iy = h["W"] / 2 - 1.0, h["D"] / 2 - 1.0
        rs = [(it[0], rect(it)) for it in items]
        for n, r in rs:
            if r[0] < -ix or r[2] > ix or r[1] < -iy or r[3] > iy:
                errs.append(f"{key}: {n} {tuple(round(v, 2) for v in r)} leaves the room")
            if overlap(r, apron(key)):
                errs.append(f"{key}: {n} blocks the door apron")
        for i in range(len(rs)):
            for j in range(i + 1, len(rs)):
                if overlap(rs[i][1], rs[j][1]):
                    errs.append(f"{key}: {rs[i][0]} overlaps {rs[j][0]}")
    return errs


# ------------------------------------------------------------------ the square
def layout():
    """[(module id, x, y, z, yaw, centred)] of the assembled town square."""
    L = []

    def add(i, x, y, z=0.0, yaw=0.0, c=False):
        L.append((i, x, y, z, yaw, c))
    for gx in range(-64, 65, 16):                                   # paving 144 x 96
        for gy in range(-40, 41, 16):
            add(TK + "paving-tile", gx, gy)
    add(TK + "fountain", 0, 0)
    for sx in (-1, 1):                                              # lamps, banners
        for y in (-30, 14, 34):
            add(TK + "lamp-post", sx * 30, y, yaw=0)
        add(TK + "banner-pole-red" if sx < 0 else TK + "banner-pole-blue", sx * 16, 40)
    add(TK + "stall-produce", -40, -26)
    add(TK + "stall-cloth", 40, -26)
    add(TK + "handcart", -22, -34, yaw=20)
    # north: gate tower (4 stages), crownkeep wall and corner towers
    add(TK + "clock-tower-base", 0, 58)
    add(TK + "clock-tower-shaft", 0, 58, 26)
    add(TK + "clock-tower-clock", 0, 58, 60)
    add(TK + "clock-tower-spire", 0, 58, 82)
    for sx in (-1, 1):
        add(CK + "wall-straight", sx * 35.4, 62, yaw=180, c=True)
        add(CK + "corner-tower", sx * 71.3, 62, yaw=180 if sx > 0 else -90, c=True)
    # west and east rows of houses facing the square
    for yaw, side, rows in ((90, -1, (("l", -28), ("m", 2), ("s", 26))), (-90, 1, (("m", -26), ("l", 2), ("s", 28)))):
        for key, y in rows:
            x = side * (72 + HOUSE[key]["D"] / 2)
            add(TK + f"house-ground-{key}", x, y, yaw=yaw)
            add(TK + f"house-upper-{key}", x, y, yaw=yaw)
            add(TK + f"house-roof-{key}", x, y, yaw=yaw)
    # south: quay wall, steps gap, pier and stilt platform; water level is z = WATER
    for sx in (-1, 1):
        for k in range(3):
            add(TK + "low-wall", sx * (24 + 16 * k + 8), -52)
    for k in range(3):
        add(TK + "pier-deck", 0, -54 - 12 * k, WATER)
    for sx in (-1, 1):
        add(TK + "bollard", sx * 9, -50)
        add(TK + "pile", sx * 12, -88, WATER + 4.0)
    add(TK + "stilt-platform", -44, -78, WATER)
    add(TK + "ladder", -44, -78 - 8.2, WATER + 7.0)
    add(TK + "pile", -22, -66, WATER + 4.0)
    return L


WATER = -3.2             # water level in studs: pier decks sit 4 above it, flush with the paving top (0.8)


def square(argv, opt):
    from mathutils import Vector
    import town_kit_preview as P
    sc = P.setup()
    L = layout()
    cols = P.load([i for i, *_ in L])
    for i, x, y, z, yaw, c in L:
        m = P.Tr(x * S, y * S, z * S) @ P.Rz(yaw)
        if c:
            lo, hi = P.bbox_of(cols, i)
            m = m @ P.Tr(-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, 0)
        P.instance(cols, i, m)
    ground = P.flat("ground", (0.2, 0.22, 0.14, 1), 1.0)
    P.plane(400, -0.02, ground, (0, 200 - 52))
    water = P.flat("water", (0.1, 0.28, 0.36, 1), 0.08)
    P.plane(1200, WATER * S - 0.02, water)
    for sx in (-1, 1):
        P.figure((sx * 20 * S, -14 * S, 0.8 * S), 0, S)
    P.figure((-4 * S, -20 * S, 0.8 * S), 180, S)
    P.sky(sc, az=-40)
    views = {
        "overview": ((150, -190, 150), (0, 5, 8), 32),
        "street": ((0, -150, 9), (0, 10, 30), 28),
        "tower": ((-60, -10, 14), (0, 58, 40), 30),
        "west": ((-150, -20, 30), (20, 0, 10), 30),
        "water": ((60, -150, 12), (0, -20, 8), 28),
    }
    out = Path(opt("--out", str(P.OUT)))
    out.mkdir(parents=True, exist_ok=True)
    for name in opt("--views", ",".join(views)).split(","):
        a, b, lens = views[name]
        P.shoot(sc, name, Vector(a) * S, Vector(b) * S, lens, (1600, 900), out / f"square-{name}.png", int(opt("--samples", "48")))


if __name__ == "__main__":
    if "--check" in sys.argv:
        e = check()
        print("\n".join(e) if e else "furniture plan OK")
        raise SystemExit(1 if e else 0)
