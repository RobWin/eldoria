"""Shop symbols and the empty equipment slot silhouettes."""
import math

from mathutils import Matrix, Vector

import icon_studio as s


def shop_potion():
    """Healer's Draught: tall conical bottle of golden tonic, wax seal and a heart tag."""
    glass = s.glass(tint="#d8ecc4")
    s.lathe([(0, -1.6), (1.02, -1.58), (1.16, -1.42), (1.1, -1.18), (0.42, 0.72), (0.33, 0.95), (0.33, 1.65),
             (0.46, 1.72), (0.46, 1.86), (0.33, 1.9)], 64, glass)
    s.lathe([(0, -1.5), (0.94, -1.49), (1.04, -1.36), (0.98, -1.18), (0.53, 0.12), (0.3, 0.16), (0, 0.17)], 64,
            s.liquid("draught", "#6a3000", "#c87800", "#ffc414", -1.5, 0.2, glow=0.2))
    for x, z, r in ((-0.35, -0.55, 0.09), (0.2, -0.15, 0.06), (0.45, -0.95, 0.075)):
        rr = 1.03 - (z + 1.2) * 0.36
        s.ellipsoid((x, -math.sqrt(max(0.05, rr * rr - x * x)), z), (r, r * 0.5, r),
                    s.flat("bubble", "#fff2a0", rough=0.1, emission=0.6))
    glint = s.flat("glint", "#ffffff", emission=2.0)
    s.tube([(-0.83, -0.72, -1.22), (-0.57, -0.52, -0.3), (-0.3, -0.3, 0.55)], 0.05, glint, seg=8,
           taper=lambda t: 0.3 + 0.7 * math.sin(math.pi * t))
    wax = s.painted("wax", [(0.35, "#6e0c10"), (0.5, "#b01c1c"), (0.68, "#e0453a")], scale=5, rough=0.35, coat=0.4)
    s.lathe([(0, 1.72), (0.5, 1.72), (0.45, 1.84), (0.47, 2.3), (0.4, 2.45), (0, 2.5)], 40, wax,
            warp=lambda p, a: p + Vector((0, 0, 0.09 * math.sin(a * 5) if p.z < 1.75 else 0)))
    cord = s.painted("cord", [(0.35, "#6a4a20"), (0.5, "#a9803c"), (0.7, "#d5ad62")], scale=9, rough=0.75)
    for z in (1.1, 1.24):
        s.tube([(0.38 * math.cos(a), 0.38 * math.sin(a), z) for a in [2 * math.pi * i / 40 for i in range(40)]],
               0.065, cord, closed=True)
    s.tube(s.catmull([(0.05, -0.42, 1.14), (0.5, -0.8, 0.75), (0.6, -1.0, 0.25)], 10), 0.04, cord)
    paper = s.painted("paper", [(0.3, "#cdb482"), (0.5, "#ead6a6"), (0.7, "#f8ebc8")], scale=4, rough=0.85)
    s.prism([(0.26, -0.55), (0.98, -0.55), (0.98, 0.18), (0.8, 0.36), (0.44, 0.36), (0.26, 0.18)], 0.09, paper,
            y=-1.14, bev=0.03)
    heart = []
    for i in range(32):
        t = 2 * math.pi * i / 32
        heart.append((0.62 + 0.017 * 16 * math.sin(t) ** 3,
                      -0.17 + 0.017 * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t)
                                       - math.cos(4 * t))))
    s.prism(heart, 0.07, wax, y=-1.2, bev=0.022)


def shop_gate_key():
    """Ornate brass gate key, trefoil bow with a red stone."""
    brass = s.brass("keybrass", rough=0.27)
    dark = s.painted("keydeep", [(0.3, "#5a3608"), (0.7, "#96661a")], rough=0.4, metal=0.9)
    ruby = s.painted("ruby", [(0.3, "#80081a"), (0.7, "#e02438")], rough=0.07, emission=0.35, coat=1.0, edge=0.0)

    def ring(cx, cz, r, th, mat=brass):
        s.tube([(cx + r * math.cos(a), 0, cz + r * math.sin(a)) for a in
                [2 * math.pi * i / 48 for i in range(48)]], th, mat, seg=14, closed=True)

    for cx, cz in ((0, 2.3), (-0.6, 1.55), (0.6, 1.55)):
        ring(cx, cz, 0.45, 0.17)
    ring(0, 1.7, 0.27, 0.12, dark)
    s.ellipsoid((0, -0.04, 1.7), (0.23, 0.18, 0.23), ruby)
    for x, z in ((0, 2.95), (-1.17, 1.5), (1.17, 1.5)):
        s.ellipsoid((x, 0, z), (0.16, 0.16, 0.16), brass, 20, 10)
    s.lathe([(0, -2.55), (0.12, -2.5), (0.2, -2.3), (0.2, 0.55), (0.24, 0.6), (0.36, 0.66), (0.24, 0.76),
             (0.22, 0.86), (0.4, 0.96), (0.22, 1.08), (0.2, 1.3), (0, 1.32)], 32, brass)
    s.prism([(0.1, -2.3), (1.15, -2.3), (1.15, -1.9), (0.7, -1.9), (0.7, -1.66), (1.15, -1.66), (1.15, -1.3),
             (0.9, -1.3), (0.9, -1.12), (0.55, -1.12), (0.55, -1.3), (0.1, -1.3)], 0.22, brass, y=-0.11, bev=0.05)


# ---------------------------------------------------------------- empty slots

def _pewter():
    return s.painted("pewter", [(0.3, "#5a5650"), (0.5, "#706c65"), (0.7, "#86827a")], scale=1.5, rough=0.62,
                     metal=0.35, edge=0.35, bump=0.15, ao=0.5)


def _plate(outline, mat, depth=0.34, bev=0.11, y=0.0):
    s.prism(outline, depth, mat, y=y, bev=bev)


def _mirror(right):
    return list(right) + [(-x, z) for x, z in right[::-1] if x != 0]


def _ring(cx, cz, rx, rz, th, mat):
    s.tube([(cx + rx * math.cos(a), 0, cz + rz * math.sin(a)) for a in [2 * math.pi * i / 56 for i in range(56)]],
           th, mat, seg=14, closed=True)


def slot_head():
    m = _pewter()
    dome = [(1.45 * math.cos(math.radians(a)), 0.2 + 1.65 * math.sin(math.radians(a))) for a in range(0, 181, 10)]
    face = [(-1.45, -1.5), (-0.65, -1.7), (-0.45, -0.5), (-0.17, -0.42), (-0.14, -1.15), (0.14, -1.15),
            (0.17, -0.42), (0.45, -0.5), (0.65, -1.7), (1.45, -1.5)]
    _plate(dome + face, m)
    _plate([(-1.55, 0.0), (1.55, 0.0), (1.55, 0.36), (-1.55, 0.36)], m, depth=0.2, y=-0.14, bev=0.07)


def slot_neck():
    m = _pewter()
    for side in (-1, 1):
        for i, p in enumerate(s.catmull([(side * 0.12, 0, -0.55), (side * 1.3, 0, 0.35), (side * 1.45, 0, 1.45),
                                         (0, 0, 2.05)], 4)):
            _ring(p.x, p.z, 0.17, 0.17, 0.07, m)
    _ring(0, -0.75, 0.2, 0.2, 0.09, m)
    _plate([(0, -0.9), (0.66, -1.5), (0, -2.45), (-0.66, -1.5)], m)


def slot_hands():
    m = _pewter()
    _plate([(-0.75, -0.75), (-0.8, 0.0), (-1.45, 0.55), (-1.5, 0.95), (-1.18, 1.05), (-0.78, 0.68),
            (-0.74, 1.75), (-0.55, 1.93), (-0.37, 1.75), (-0.34, 1.0), (-0.28, 2.15), (-0.08, 2.33),
            (0.12, 2.15), (0.13, 1.02), (0.2, 2.05), (0.4, 2.2), (0.6, 2.05), (0.57, 0.95), (0.67, 1.6),
            (0.86, 1.72), (1.04, 1.55), (0.95, 0.2), (0.7, -0.75)], m, bev=0.09)
    _plate([(-0.85, -1.95), (0.85, -1.95), (0.72, -0.9), (-0.74, -0.9)], m)


def slot_chest():
    m = _pewter()
    _plate(_mirror([(0.0, 1.0), (0.45, 1.25), (0.6, 1.8), (1.15, 1.85), (2.05, 1.15), (1.75, 0.35), (1.15, 0.65),
                    (0.98, -0.5), (1.2, -1.75), (0.0, -1.95)]), m)


def slot_offhand():
    m = _pewter()
    outline = _mirror([(0.0, 1.8), (1.55, 1.7), (1.5, 0.3), (1.0, -1.1), (0.0, -2.05)])
    _plate(outline, m)
    s.tube([(x * 0.8, -0.03, z * 0.8) for x, z in outline], 0.09, m, closed=True)
    s.ellipsoid((0, -0.05, 0.2), (0.42, 0.24, 0.42), m)


def slot_ring():
    m = _pewter()
    _ring(0, -0.45, 1.35, 1.35, 0.3, m)
    _plate([(-0.42, 0.95), (-0.72, 1.45), (-0.35, 1.95), (0.35, 1.95), (0.72, 1.45), (0.42, 0.95)], m, bev=0.1,
           y=-0.17)


def slot_legs():
    m = _pewter()
    _plate(_mirror([(0.0, 0.25), (0.28, -2.05), (1.18, -2.05), (1.15, 1.35), (1.05, 1.6), (0.0, 1.6)]), m)
    _plate([(-1.12, 1.72), (1.12, 1.72), (1.12, 2.1), (-1.12, 2.1)], m, bev=0.08)


def slot_feet():
    m = _pewter()
    _plate([(-0.95, 1.6), (0.35, 1.6), (0.3, 0.1), (0.55, -0.35), (1.35, -0.65), (1.75, -1.05), (1.75, -1.35),
            (0.35, -1.35), (0.2, -1.2), (-0.2, -1.35), (-1.0, -1.35), (-0.9, -0.3)], m)
    _plate([(-1.08, 1.45), (0.48, 1.45), (0.48, 1.95), (-1.08, 1.95)], m, depth=0.44, y=-0.05)
    _plate([(-1.02, -1.78), (-0.25, -1.78), (-0.25, -1.45), (-1.02, -1.45)], m, bev=0.06)
    _plate([(0.2, -1.7), (1.72, -1.7), (1.8, -1.45), (0.2, -1.45)], m, bev=0.06)


def slot_mainhand():
    m = _pewter()
    _plate([(0.0, 2.7), (0.34, 2.2), (0.3, -0.7), (-0.3, -0.7), (-0.34, 2.2)], m, depth=0.24, bev=0.09)
    s.tube([(0, -0.02, 2.2), (0, -0.02, -0.6)], 0.07, m)
    _plate([(-1.15, -0.62), (-0.95, -0.72), (0.95, -0.72), (1.15, -0.62), (1.05, -1.0), (-1.05, -1.0)], m)
    s.tube([(0, 0.1, -0.9), (0, 0.1, -1.9)], 0.19, m)
    s.ellipsoid((0, 0.1, -2.15), (0.36, 0.3, 0.36), m)


ICONS = {
    "shop-potion": (shop_potion, {"yaw": 0, "elevation": 12, "roll": 8}),
    "shop-gate-key": (shop_gate_key, {"yaw": 18, "elevation": 8, "roll": 40}),
    "slot-empty-head": (slot_head, {"yaw": 16, "elevation": 8}),
    "slot-empty-neck": (slot_neck, {"yaw": 12, "elevation": 8}),
    "slot-empty-hands": (slot_hands, {"yaw": 14, "elevation": 8}),
    "slot-empty-chest": (slot_chest, {"yaw": 14, "elevation": 8}),
    "slot-empty-offhand": (slot_offhand, {"yaw": 16, "elevation": 8}),
    "slot-empty-ring": (slot_ring, {"yaw": 22, "elevation": 10}),
    "slot-empty-legs": (slot_legs, {"yaw": 14, "elevation": 8}),
    "slot-empty-feet": (slot_feet, {"yaw": 14, "elevation": 8}),
    "slot-empty-mainhand": (slot_mainhand, {"yaw": 14, "elevation": 8, "roll": 40}),
}
