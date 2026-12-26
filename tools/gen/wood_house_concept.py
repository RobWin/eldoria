"""CONCEPT RENDER (design study, not a game asset): six poor wooden houses with openable doors and shutters.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/wood_house_concept.py [-- lineup close_a close_c close_d close_f] [--draft]

Houses (studs, x right, y depth, z up, front = -y; door openings are 9 x 11.6, the leaves are separate objects whose origin is the hinge):
  A  saddle-notched round-log cabin, grey shingles        B  plank shack with lean-to, patched plank roof
  C  tarred log barn-house, sod roof, barn doors          D  weathered timber frame with wattle and daub, thatch, stable door
  E  woodcutter hut, bark logs, fresh shakes              F  stilted fisher hut over water, dark thatch
Nothing is saved except PNGs in assets/previews/wood-houses/ (no .blend, no spec, no export, no upload).
Doors and shutters are built as their own bpy objects with the hinge as the object origin, so the open angles in this script
(open_deg) are the same pivots a Studio port would use.
"""
import math
import random
import re
import sys
from contextlib import contextmanager
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Euler, Matrix, Vector  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402  (only IM.cycles / IM.sky / IM.REPO)

OUT = IM.REPO / "assets/previews/wood-houses"
DRAFT = "--draft" in sys.argv
ARGV = [a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")] if "--" in sys.argv else []
RNG = random.Random(1)


def seed(n):
    RNG.seed(n)


# ------------------------------------------------------------------------------------------------ geometry store
class Part:
    def __init__(self, name, matrix=None, bevel=True):
        self.name, self.matrix, self.bevel, self.geo = name, matrix or Matrix.Identity(4), bevel, {}

    def add(self, key, verts, faces):
        v, f = self.geo.setdefault(key, ([], []))
        o = len(v)
        v.extend(tuple(p) for p in verts)
        f.extend([[o + i for i in face] for face in faces])


PARTS = []
CUR = None
STACK = [Matrix.Identity(4)]


def newpart(name, matrix=None, bevel=True):
    p = Part(name, matrix, bevel)
    PARTS.append(p)
    return p


@contextmanager
def frame(m):
    STACK.append(STACK[-1] @ m)
    yield
    STACK.pop()


@contextmanager
def using(part):
    global CUR, STACK
    old = (CUR, STACK)
    CUR, STACK = part, [Matrix.Identity(4)]
    yield
    CUR, STACK = old


def T(x=0, y=0, z=0, rz=0.0):
    return Matrix.Translation((x, y, z)) @ Matrix.Rotation(rz, 4, "Z")


def axis_of(v):
    a = [abs(v.x), abs(v.y), abs(v.z)]
    return "xyz"[a.index(max(a))]


def var(pal):
    return f"{pal}{RNG.randrange(3)}"


FACES = ((0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5))


def cuboid(c, size, pal, rot=(0, 0, 0), jit=0.0, axis=None):
    """Hard-edged box; pal e.g. 'oak1' (wood palette + variant) or 'iron'. Grain runs along the longest side unless axis is given."""
    M = STACK[-1]
    Rm = Euler(rot, "XYZ").to_matrix()
    hs = [s / 2 for s in size]
    pts = []
    for ix in (-1, 1):
        for iy in (-1, 1):
            for iz in (-1, 1):
                p = Vector((ix * hs[0], iy * hs[1], iz * hs[2]))
                if jit:
                    p += Vector((RNG.uniform(-jit, jit), RNG.uniform(-jit, jit), RNG.uniform(-jit, jit)))
                pts.append(M @ (Vector(c) + Rm @ p))
    if axis is None:
        i = max(range(3), key=lambda k: size[k])
        u = Vector((i == 0, i == 1, i == 2))
        axis = axis_of(M.to_3x3() @ Rm @ u)
    CUR.add(f"{pal}:{axis}", pts, FACES)


def log(p0, p1, r, pal, r1=None, n=10, bow=0.3, ends=True, endpal=None):
    """Faceted round log with a slight bow, taper and radius noise (no smooth blobs)."""
    M = STACK[-1]
    a, b = M @ Vector(p0), M @ Vector(p1)
    d = b - a
    L = d.length
    z = d / L
    x = z.cross(Vector((0, 0, 1)))
    if x.length < 0.2:
        x = z.cross(Vector((1, 0, 0)))
    x.normalize()
    y = z.cross(x)
    r1 = r if r1 is None else r1
    bx, by = RNG.uniform(-1, 1) * min(bow, L * 0.012), RNG.uniform(-1, 1) * min(bow, L * 0.012)
    ph = RNG.uniform(0, 6.28)
    rings = []
    for t in (0.0, 0.5, 1.0):
        c = a + d * t + (x * bx + y * by) * math.sin(math.pi * t)
        rr = r + (r1 - r) * t
        rings.append([c + (x * math.cos(ph + 6.2832 * j / n) + y * math.sin(ph + 6.2832 * j / n)) * rr * RNG.uniform(0.93, 1.07) for j in range(n)])
    verts = [v for rg in rings for v in rg]
    faces = []
    for i in range(2):
        for j in range(n):
            k = (j + 1) % n
            faces.append((i * n + j, i * n + k, (i + 1) * n + k, (i + 1) * n + j))
    ax = axis_of(z)
    CUR.add(f"{pal}:{ax}", verts, faces)
    if ends:
        ep = endpal or pal.rstrip("0123456789")
        CUR.add(f"{ep}end", verts, [tuple(range(n)), tuple(range(2 * n, 3 * n))])


def lathe(c, prof, pal, n=10, jit=0.04, cap=True, tilt=(0, 0, 0), endpal=None):
    """Vertical faceted body of revolution; prof = [(z, radius)] from bottom to top."""
    M = STACK[-1] @ Euler(tilt, "XYZ").to_matrix().to_4x4()
    ph = RNG.uniform(0, 6.28)
    verts, faces = [], []
    for z, r in prof:
        for j in range(n):
            ang = ph + 6.2832 * j / n
            rr = r * (1 + RNG.uniform(-jit, jit))
            verts.append(M @ (Vector(c) + Vector((math.cos(ang) * rr, math.sin(ang) * rr, z))))
    for i in range(len(prof) - 1):
        for j in range(n):
            k = (j + 1) % n
            faces.append((i * n + j, i * n + k, (i + 1) * n + k, (i + 1) * n + j))
    CUR.add(f"{pal}:z", verts, faces)
    if cap:
        ep = endpal or pal.rstrip("0123456789") + "end"
        CUR.add(ep if ep.endswith("end") else ep, verts, [tuple(range(n)), tuple(range((len(prof) - 1) * n, len(prof) * n))])


# ------------------------------------------------------------------------------------------------ materials
BASE = {  # name: (light, dark, kind, scale, rough)
    "oak": ((0.30, 0.215, 0.13), (0.12, 0.085, 0.055), "wood", 7, 0.85),
    "grey": ((0.33, 0.31, 0.27), (0.13, 0.12, 0.105), "wood", 7, 0.9),
    "pine": ((0.55, 0.37, 0.18), (0.27, 0.16, 0.08), "wood", 7, 0.8),
    "red": ((0.34, 0.15, 0.09), (0.15, 0.06, 0.04), "wood", 7, 0.85),
    "tar": ((0.07, 0.055, 0.045), (0.022, 0.018, 0.015), "wood", 6, 0.55),
    "bark": ((0.19, 0.14, 0.095), (0.06, 0.047, 0.035), "wood", 9, 0.95),
    "clay": ((0.42, 0.37, 0.28), (0.25, 0.21, 0.16), "soft", 5, 0.95),
    "moss": ((0.22, 0.27, 0.13), (0.08, 0.11, 0.05), "soft", 5, 0.95),
    "straw": ((0.58, 0.45, 0.23), (0.27, 0.20, 0.09), "wood", 10, 0.95),
    "oldstraw": ((0.30, 0.26, 0.16), (0.11, 0.09, 0.06), "wood", 10, 0.95),
    "daub": ((0.66, 0.60, 0.47), (0.45, 0.38, 0.29), "soft", 4, 0.95),
    "ochre": ((0.58, 0.42, 0.20), (0.40, 0.27, 0.12), "soft", 4, 0.95),
    "turf": ((0.19, 0.27, 0.08), (0.10, 0.16, 0.045), "soft", 14, 0.95),
    "earth": ((0.16, 0.11, 0.07), (0.07, 0.05, 0.035), "soft", 6, 0.98),
    "stone": ((0.30, 0.29, 0.265), (0.14, 0.135, 0.125), "soft", 3, 0.9),
    "pblue": ((0.17, 0.25, 0.29), (0.07, 0.11, 0.13), "wood", 7, 0.8),
    "pred": ((0.34, 0.11, 0.08), (0.15, 0.05, 0.035), "wood", 7, 0.8),
    "pgreen": ((0.21, 0.29, 0.19), (0.09, 0.14, 0.09), "wood", 7, 0.8),
    "cloth": ((0.36, 0.27, 0.17), (0.2, 0.15, 0.1), "soft", 18, 1.0),
    "fish": ((0.55, 0.57, 0.58), (0.3, 0.32, 0.34), "soft", 20, 0.35),
    "pine2": None,
}
BASE.pop("pine2")
_MATS = {}


def _tint(c, i):
    f = (0.80, 1.0, 1.2)[i]
    s = ((1.06, 1.0, 0.92), (1, 1, 1), (0.95, 1.0, 1.06))[i]
    return tuple(min(1.0, c[k] * f * s[k]) for k in range(3))


def _principled(name, col, rough=0.85, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (*col, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    return m, p


def _grain(name, c1, c2, kind, scale, rough, axis, endgrain=False):
    m, p = _principled(name, c1, rough)
    nt = m.node_tree
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    mp = nt.nodes.new("ShaderNodeMapping")
    st = [1.0, 1.0, 1.0]
    if kind == "wood" and axis in "xyz":
        st["xyz".index(axis)] = 0.05
    if endgrain:
        st = [1.0, 1.0, 1.0]
    mp.inputs["Scale"].default_value = st
    nt.links.new(geo.outputs["Position"], mp.inputs["Vector"])
    n1 = nt.nodes.new("ShaderNodeTexNoise")
    n1.inputs["Scale"].default_value, n1.inputs["Detail"].default_value, n1.inputs["Roughness"].default_value = scale, 9, 0.62
    n1.inputs["Distortion"].default_value = 0.35 if kind == "wood" else 0.1
    nt.links.new(mp.outputs[0], n1.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[0].color = 0.28, (*c2, 1)
    ramp.color_ramp.elements[1].position, ramp.color_ramp.elements[1].color = 0.72, (*c1, 1)
    nt.links.new(n1.outputs["Fac"], ramp.inputs[0])
    col = ramp.outputs[0]
    # large weathering blotches
    n2 = nt.nodes.new("ShaderNodeTexNoise")
    n2.inputs["Scale"].default_value, n2.inputs["Detail"].default_value = 0.4, 4
    nt.links.new(geo.outputs["Position"], n2.inputs["Vector"])
    r2 = nt.nodes.new("ShaderNodeValToRGB")
    r2.color_ramp.elements[0].position, r2.color_ramp.elements[0].color = 0.35, (0.62, 0.6, 0.58, 1)
    r2.color_ramp.elements[1].position, r2.color_ramp.elements[1].color = 0.65, (1.12, 1.1, 1.06, 1)
    nt.links.new(n2.outputs["Fac"], r2.inputs[0])
    mix = nt.nodes.new("ShaderNodeMixRGB")
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    nt.links.new(col, mix.inputs[1])
    nt.links.new(r2.outputs[0], mix.inputs[2])
    col = mix.outputs[0]
    if kind == "wood" and not endgrain:   # fine fibres along the grain
        n3 = nt.nodes.new("ShaderNodeTexNoise")
        n3.inputs["Scale"].default_value, n3.inputs["Detail"].default_value = scale * 3.2, 3
        nt.links.new(mp.outputs[0], n3.inputs["Vector"])
        r3 = nt.nodes.new("ShaderNodeValToRGB")
        r3.color_ramp.elements[0].position, r3.color_ramp.elements[0].color = 0.3, (0.62, 0.62, 0.62, 1)
        r3.color_ramp.elements[1].position, r3.color_ramp.elements[1].color = 0.7, (1.15, 1.15, 1.15, 1)
        nt.links.new(n3.outputs["Fac"], r3.inputs[0])
        mix2 = nt.nodes.new("ShaderNodeMixRGB")
        mix2.blend_type = "MULTIPLY"
        mix2.inputs[0].default_value = 1.0
        nt.links.new(col, mix2.inputs[1])
        nt.links.new(r3.outputs[0], mix2.inputs[2])
        col = mix2.outputs[0]
    nt.links.new(col, p.inputs["Base Color"])
    b = nt.nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value, b.inputs["Distance"].default_value = (0.9 if kind == "soft" else 0.55), 0.2
    nt.links.new(n1.outputs["Fac"], b.inputs["Height"])
    nt.links.new(b.outputs[0], p.inputs["Normal"])
    return m


def mat(key):
    if key in _MATS:
        return _MATS[key]
    base, vr, ax = re.match(r"^([a-z]+?)(\d?)(?::(\w))?$", key).groups() if not key.endswith("end") else (key[:-3].rstrip("0123456789"), "", "iso")
    if key.endswith("end"):
        c = BASE.get(base, BASE["pine"])
        m = _grain(key, _tint(c[0], 2), _tint(c[1], 1), "soft", 11, 0.9, "iso", True)
    elif base == "iron":
        m, _ = _principled("iron", (0.07, 0.072, 0.08), 0.55, 0.9)
    elif base == "rust":
        m, _ = _principled("rust", (0.30, 0.13, 0.06), 0.75, 0.4)
    elif base == "dark":
        m, _ = _principled("dark", (0.006, 0.005, 0.005), 1.0)
    elif base == "water":
        m, p = _principled("water", (0.05, 0.085, 0.085), 0.04)
        nt = m.node_tree
        g = nt.nodes.new("ShaderNodeNewGeometry")
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = 0.9, 5
        nt.links.new(g.outputs["Position"], n.inputs["Vector"])
        b = nt.nodes.new("ShaderNodeBump")
        b.inputs["Strength"].default_value = 0.25
        nt.links.new(n.outputs["Fac"], b.inputs["Height"])
        nt.links.new(b.outputs[0], p.inputs["Normal"])
    elif base == "ground":
        m = _grain("ground", (0.17, 0.2, 0.085), (0.11, 0.075, 0.05), "soft", 0.9, 0.97, "iso")
    else:
        c = BASE[base]
        i = int(vr) if vr else 1
        m = _grain(key, _tint(c[0], i), _tint(c[1], i), c[2], c[3], c[4], ax or "iso")
    _MATS[key] = m
    return m


# ------------------------------------------------------------------------------------------------ small props
def barrel(x, y, z=0.0, h=4.2, r=1.45, pal="oak", lid=True):
    lathe((x, y, z), [(0, r * 0.82), (h * 0.25, r * 0.97), (h * 0.5, r), (h * 0.75, r * 0.97), (h, r * 0.84)], f"{pal}{RNG.randrange(3)}", 10, 0.03, cap=lid)
    for hz in (0.18, 0.78):
        lathe((x, y, z + h * hz), [(-0.12, r * (0.99 if hz > 0.5 else 0.93) * 1.02 + 0.03), (0.12, r * (0.99 if hz > 0.5 else 0.93) * 1.02 + 0.03)], "iron", 10, 0.01, cap=False)


def firewood(x, y, z, cols, rows, ln=3.4, axis="y", r=0.46, pal="bark"):
    for row in range(rows):
        for col in range(cols - (row % 2)):
            off = col * 2 * r * 0.98 + (r if row % 2 else 0)
            zz = z + r + row * r * 1.75
            rr = r * RNG.uniform(0.75, 1.1)
            if axis == "y":
                a, b = (x + off, y - ln / 2 + RNG.uniform(-0.3, 0.3), zz), (x + off, y + ln / 2 + RNG.uniform(-0.3, 0.3), zz)
            else:
                a, b = (x - ln / 2 + RNG.uniform(-0.3, 0.3), y + off, zz), (x + ln / 2 + RNG.uniform(-0.3, 0.3), y + off, zz)
            log(a, b, rr, var(pal) if RNG.random() < 0.7 else var("pine"), n=7, bow=0.04, endpal="pine")


def stump_axe(x, y, h=2.6, r=1.9):
    lathe((x, y, 0), [(0, r * 1.15), (0.4, r), (h, r * 0.95)], "bark1", 9, 0.07, endpal="pineend")
    cuboid((x + 0.3, y - 0.2, h + 0.05), (r * 1.1, r * 0.8, 0.09), "dark", rot=(0, 0, 0.5))      # chop scar
    cuboid((x + 0.3, y - 0.1, h + 1.6), (0.35, 0.35, 3.2), "oak1", rot=(0.4, 0.1, 0.2))           # axe haft
    cuboid((x + 0.3, y - 0.1 - 0.62, h + 0.35), (0.35, 1.0, 0.9), "iron", rot=(0.4, 0.1, 0.2))      # axe head


def crate(x, y, z, s=2.0, rot=0.0):
    for i in range(3):
        cuboid((x, y, z + 0.35 + i * (s / 3)), (s, s, 0.55), var("grey"), rot=(0, 0, rot), jit=0.02)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cuboid((x + sx * s * 0.45, y + sy * s * 0.45, z + s / 2), (0.25, 0.25, s), "oak0", rot=(0, 0, rot))


def ladder(x0, y0, z0, x1, y1, z1, rungs=7, wid=1.5, pal="grey"):
    d = Vector((x1 - x0, y1 - y0, z1 - z0))
    side = Vector((-d.y, d.x, 0)).normalized() * wid / 2 if (d.x or d.y) else Vector((wid / 2, 0, 0))
    for sgn in (-1, 1):
        a, b = Vector((x0, y0, z0)) + side * sgn, Vector((x1, y1, z1)) + side * sgn
        log(a, b, 0.22, var(pal), n=6, bow=0.05, ends=False)
    for i in range(rungs):
        t = (i + 0.7) / (rungs + 0.4)
        c = Vector((x0, y0, z0)) + d * t
        log(c - side * 1.02, c + side * 1.02, 0.15, var("oak"), n=5, bow=0.0, ends=False)


def tufts(cx, cy, w, dd, n):
    pals = ("turf0", "turf1", "turf2", "oldstraw1")
    for _ in range(n):
        x, y = cx + RNG.uniform(-w / 2, w / 2), cy + RNG.uniform(-dd / 2, dd / 2)
        h = RNG.uniform(0.7, 1.9)
        for k in range(RNG.randint(2, 4)):
            cuboid((x + RNG.uniform(-.25, .25), y + RNG.uniform(-.25, .25), h / 2), (0.11, 0.07, h), RNG.choice(pals),
                   rot=(RNG.uniform(-.35, .35), RNG.uniform(-.35, .35), RNG.uniform(0, 3)), axis="z")


def stick_chimney(x, y, z0, z1, w=3.4, lean=(0.04, -0.03)):
    """Cob-and-stick chimney: clay-daubed stack with the lath ends sticking out, tapering to a dark flue."""
    h = z1 - z0
    for i in range(6):
        t0 = i / 6
        ww = w * (1 - 0.22 * t0)
        cuboid((x + lean[0] * h * t0, y + lean[1] * h * t0, z0 + h * (t0 + 1 / 12)), (ww, ww * 0.85, h / 6 + 0.05), var("daub") if i % 2 else var("ochre"),
               rot=(0, 0, RNG.uniform(-0.06, 0.06)), jit=0.1)
    for i in range(14):
        zz = z0 + 0.6 + i * (h - 1) / 14
        t0 = (zz - z0) / h
        ww = w * (1 - 0.22 * t0)
        c = (x + lean[0] * h * t0, y + lean[1] * h * t0, zz)
        if i % 2:
            cuboid(c, (ww + 1.1, 0.24, 0.24), var("oak"), rot=(0, RNG.uniform(-.1, .1), RNG.uniform(-.1, .1)))
        else:
            cuboid(c, (0.24, ww * 0.85 + 1.1, 0.24), var("oak"), rot=(RNG.uniform(-.1, .1), 0, RNG.uniform(-.1, .1)))
    t0 = 1.0
    ww = w * 0.78
    cuboid((x + lean[0] * h, y + lean[1] * h, z1 + 0.12), (ww * 0.62, ww * 0.5, 0.3), "dark")
    cuboid((x + lean[0] * h, y + lean[1] * h, z1 - 0.2), (ww, ww * 0.85, 0.5), "stone0", jit=0.1)


# ------------------------------------------------------------------------------------------------ doors and shutters (separate objects, origin = hinge)
def door(hinge, w, h, pal, side=1, open_deg=0.0, swing=-1, style="ledged", t=0.55, hz=0.0):
    """Door leaf. hinge in the current frame; side +1 = leaf runs +x from the hinge; swing -1 = opens outward (-y)."""
    ang = swing * side * math.radians(open_deg)
    P = newpart(f"door-{style}", STACK[-1] @ Matrix.Translation(hinge) @ Matrix.Rotation(ang, 4, "Z"))
    with using(P):
        n = max(3, round(w / 1.3))
        bw = w / n
        for i in range(n):
            ln = h - (RNG.uniform(0, 0.3) if style != "barn" else 0.0)
            cuboid((side * bw * (i + 0.5), 0, ln / 2 + 0.05), (bw - RNG.uniform(0.1, 0.22), t, ln), var(pal), rot=(0, 0, RNG.uniform(-.012, .012)), jit=0.025)
        yi = t / 2 + 0.17
        for zz in ([1.5, h - 1.5] if h < 8 else [1.7, h / 2, h - 1.7]):
            cuboid((side * w / 2, yi, zz), (w - 0.5, 0.3, 0.85), var("oak"), rot=(0, 0, RNG.uniform(-.01, .01)), jit=0.02)
        dz = h - 3.4
        dx = w - 1.0
        th = math.atan2(-dz, side * dx)
        cuboid((side * w / 2, yi + 0.1, h / 2), (math.hypot(dx, dz), 0.3, 0.8), var("oak"), rot=(0, th, 0))
        if style == "barn":                                                     # outside X brace and frame
            for sg in (-1, 1):
                cuboid((side * w / 2, -yi, h / 2), (math.hypot(dx, dz), 0.3, 0.9), var(pal), rot=(0, sg * th, 0))
            cuboid((side * w / 2, -yi, 0.5), (w - 0.3, 0.3, 0.9), var(pal))
            cuboid((side * w / 2, -yi, h - 0.5), (w - 0.3, 0.3, 0.9), var(pal))
        for zz in ([1.9, h - 1.9] if h < 8 else [1.9, h / 2, h - 1.9]):   # strap hinges
            cuboid((side * 1.4, -t / 2 - 0.12, zz), (2.8, 0.2, 0.6), "iron", rot=(0, 0, RNG.uniform(-.02, .02)))
            cuboid((side * 0.12, -t / 2 - 0.1, zz), (0.5, 0.5, 1.0), "iron")
        cuboid((side * (w - 1.2), -t / 2 - 0.18, h * 0.46), (0.7, 0.14, 1.0), "iron")           # latch plate
        cuboid((side * (w - 1.2), -t / 2 - 0.45, h * 0.46), (0.28, 0.45, 1.5), "iron", rot=(0, 0, 0.0))
    return P


def shutter(hinge, w, h, pal, side=1, open_deg=0.0, swing=-1, top=False, t=0.4):
    """Shutter leaf: vertical planks plus two battens; side-hinged (origin at the jamb) or top-hinged flap (origin at the head)."""
    if top:
        mw = STACK[-1] @ Matrix.Translation(hinge) @ Matrix.Rotation(swing * math.radians(open_deg), 4, "X")
        x0, z0 = -w / 2, -h
    else:
        mw = STACK[-1] @ Matrix.Translation(hinge) @ Matrix.Rotation(swing * side * math.radians(open_deg), 4, "Z")
        x0, z0 = 0.0, 0.0
    P = newpart("shutter", mw)
    with using(P):
        n = max(2, round(w / 1.15))
        bw = w / n
        for i in range(n):
            xc = (x0 + bw * (i + 0.5)) if top else side * bw * (i + 0.5)
            ln = h - RNG.uniform(0, 0.25)
            cuboid((xc, 0, z0 + ln / 2 + 0.02), (bw - 0.1, t, ln), var(pal), rot=(0, 0, RNG.uniform(-.015, .015)), jit=0.02)
        xm = (x0 + w / 2) if top else side * w / 2
        for zz in (z0 + h * 0.2, z0 + h * 0.8):
            cuboid((xm, t / 2 + 0.12, zz), (w - 0.2, 0.25, 0.6), var("oak"), rot=(0, RNG.uniform(-.015, .015), 0))
        dz = h * 0.6
        cuboid((xm, t / 2 + 0.2, z0 + h / 2), (math.hypot(w - 0.5, dz), 0.22, 0.5), var("oak"), rot=(0, math.atan2(-dz, (w - 0.5)) * (1 if top or side > 0 else -1), 0))
        if not top:
            for zz in (z0 + h * 0.2, z0 + h * 0.8):
                cuboid((side * 0.9, -t / 2 - 0.1, zz), (1.8, 0.16, 0.45), "iron")
        else:
            for xx in (-w * 0.3, w * 0.3):
                cuboid((xx, -t / 2 - 0.1, -0.9), (0.45, 0.16, 1.8), "iron")
        cuboid((xm, -t / 2 - 0.1, z0 + h * 0.18), (0.22, 0.2, 0.45), "iron")
    return P


# ------------------------------------------------------------------------------------------------ roofs
def panel(origin, u, v, Wp, L, kind, pals=None, sod_edge=True):
    n = u.cross(v)
    Mp = Matrix(((u.x, v.x, n.x, origin[0]), (u.y, v.y, n.y, origin[1]), (u.z, v.z, n.z, origin[2]), (0, 0, 0, 1)))
    with frame(Mp):
        cuboid((Wp / 2, L / 2, -0.35), (Wp, L, 0.7), "bark0")
        k = max(2, int(Wp / 3.3))
        for i in range(k + 1):                                    # rafters, ends stick out under the eave
            cuboid((i * Wp / k, L / 2 - 0.9, -0.95), (0.55, L + 1.8, 0.6), var("oak"), rot=(RNG.uniform(-.02, .02), 0, RNG.uniform(-.015, .015)), jit=0.03)
        if kind == "shingle":
            ci, vv = 0, 0.2
            while vv < L - 0.6:
                uu = RNG.uniform(0, 0.8)
                while uu < Wp - 0.6:
                    w = RNG.uniform(0.9, 1.5)
                    ln = RNG.uniform(2.0, 2.8) * (0.7 if RNG.random() < 0.06 else 1)
                    if RNG.random() > 0.045:
                        pal = RNG.choice(pals)
                        cuboid((uu + w / 2, vv + ln / 2, 0.14 + (L - vv) * 0.015), (w - 0.07, ln, 0.28), f"{pal}{RNG.randrange(3)}", rot=(RNG.uniform(-.06, .02), RNG.uniform(-.03, .03), RNG.uniform(-.04, .04)), jit=0.05, axis="y")
                    uu += w
                vv += RNG.uniform(1.15, 1.45)
        elif kind == "thatch":
            cuboid((Wp / 2, L / 2, 0.45), (Wp - 0.2, L, 0.9), "oldstraw0")
            vv = -0.6
            while vv < L - 0.5:
                uu = -0.3
                while uu < Wp:
                    w = RNG.uniform(0.55, 1.0)
                    ln = min(RNG.uniform(2.8, 3.8) + (1.4 * RNG.random() if vv < 0.5 else 0), L - vv + 0.15)
                    pal = RNG.choice(pals)
                    cuboid((uu + w / 2, vv + ln / 2 + 0.2, 0.7 + (L - vv) * 0.03 + RNG.uniform(0, 0.12)), (w, ln, 0.7 + RNG.uniform(0, 0.35)), f"{pal}{RNG.randrange(3)}",
                           rot=(RNG.uniform(-.04, .08), RNG.uniform(-.05, .05), RNG.uniform(-.05, .05)), jit=0.1, axis="y")
                    uu += w * 0.88
                vv += 0.75
            for _ in range(3):          # moss patches on the shady side
                cuboid((RNG.uniform(2, Wp - 2), RNG.uniform(1, L * .8), 1.6), (RNG.uniform(1.5, 3), RNG.uniform(1, 2.4), 0.14), "moss0", rot=(0, 0, RNG.uniform(0, 3)), jit=0.1)
        elif kind == "sod":
            cuboid((Wp / 2, L / 2, 0.15), (Wp - 0.1, L, 0.3), var("oak"))
            cuboid((Wp / 2, L / 2 + 0.2, 0.9), (Wp - 0.7, L - 0.5, 1.4), "turf1", jit=0.2)
            for _ in range(8):
                cuboid((RNG.uniform(1.5, Wp - 1.5), RNG.uniform(1, L - 1), 1.62), (RNG.uniform(1.5, 3.5), RNG.uniform(1, 2.2), 0.12), "earth1", rot=(0, 0, RNG.uniform(0, 3)), jit=0.1)
            for _ in range(int(Wp * L * 0.5)):
                x, y = RNG.uniform(0.6, Wp - 0.6), RNG.uniform(0.6, L - 0.6)
                h = RNG.uniform(0.5, 1.5)
                cuboid((x, y, 1.6 + h / 2), (0.12, 0.08, h), RNG.choice(("turf0", "turf1", "turf2", "oldstraw1")), rot=(RNG.uniform(-.4, .4), RNG.uniform(-.4, .4), RNG.uniform(0, 3)), axis="z")
            if sod_edge:
                log((-0.2, 0.1, 0.6), (Wp + 0.2, 0.1, 0.6), 0.75, "oak1", n=7)
                for xx in (-0.1, Wp + 0.1):
                    cuboid((xx, L / 2, 0.8), (0.55, L, 1.7), var("grey"), jit=0.03)
        elif kind == "planks":
            u0 = 0.0
            while u0 < Wp - 0.3:
                bw = RNG.uniform(1.2, 1.9)
                bw = min(bw, Wp - u0)
                pal = RNG.choice(pals)
                split = RNG.random() < 0.55
                if split:
                    a = RNG.uniform(0.4, 0.6) * L
                    cuboid((u0 + bw / 2, a / 2 - 0.5, 0.18), (bw - RNG.uniform(.12, .3), a + 1.0, 0.3), f"{pal}{RNG.randrange(3)}", rot=(0, RNG.uniform(-.02, .02), RNG.uniform(-.02, .02)), jit=0.03, axis="y")
                    cuboid((u0 + bw / 2, (a + L) / 2 - 0.5, 0.2), (bw - RNG.uniform(.12, .3), L - a + 0.3, 0.3), f"{RNG.choice(pals)}{RNG.randrange(3)}", rot=(0, RNG.uniform(-.02, .02), RNG.uniform(-.02, .02)), jit=0.03, axis="y")
                else:
                    cuboid((u0 + bw / 2, L / 2 - 0.4, 0.2), (bw - RNG.uniform(.12, .3), L + 1.0, 0.3), f"{pal}{RNG.randrange(3)}", rot=(0, RNG.uniform(-.02, .02), RNG.uniform(-.02, .02)), jit=0.03, axis="y")
                u0 += bw
            for vv in (L * 0.3, L * 0.68):
                cuboid((Wp / 2, vv, 0.5), (Wp, 0.45, 0.28), "oak0", rot=(0, 0, RNG.uniform(-.01, .01)))
            for _ in range(3):          # tar-paper patches
                cuboid((RNG.uniform(2, Wp - 2), RNG.uniform(2, L - 2), 0.4), (RNG.uniform(2.5, 4.5), RNG.uniform(2, 3.4), 0.12), "tar0", rot=(0, 0, RNG.uniform(-.1, .1)), jit=0.12)
            cuboid((RNG.uniform(3, Wp - 3), RNG.uniform(2.5, L - 2.5), 0.42), (3.0, 2.2, 0.1), "rust1", rot=(0, 0, 0.08), jit=0.08)
            log((0.0, L * 0.5, 1.0), (Wp, L * 0.5, 1.0), 0.55, "oak2", n=6, bow=0.1)


def gable_roof(W, D, He, rise, ov, ovx, kind, pals):
    tn = rise / (D / 2)
    th = math.atan(tn)
    L = (D / 2 + ov) * math.hypot(1, tn)
    z0 = He - rise * ov / (D / 2)
    Wp = W + 2 * ovx
    c, s = math.cos(th), math.sin(th)
    panel((-W / 2 - ovx, -(D / 2 + ov), z0), Vector((1, 0, 0)), Vector((0, c, s)), Wp, L, kind, pals)
    panel((W / 2 + ovx, (D / 2 + ov), z0), Vector((-1, 0, 0)), Vector((0, -c, s)), Wp, L, kind, pals)
    ridge_pal = {"shingle": "grey", "thatch": "straw", "sod": "oak", "planks": "oak"}[kind]
    log((-W / 2 - ovx - 0.4, 0, He + rise + (0.9 if kind in ("thatch", "sod") else 0.3)), (W / 2 + ovx + 0.4, 0, He + rise + (0.9 if kind in ("thatch", "sod") else 0.3)), 0.95 if kind == "thatch" else 0.6, var(ridge_pal), n=7, bow=0.2)


def roof_z(y, D, He, rise):
    return He + rise * (1 - abs(y) / (D / 2))


def gable_fill(xpos, D, He, rise, pal="grey", thick=0.6, step=1.25):
    z = He - 0.1
    while True:
        zc = z + step / 2
        hw = D / 2 * (1 - (zc + step * 0.35 - He) / rise) - 0.15
        if hw < 0.8:
            break
        cuboid((xpos, 0, zc), (thick + RNG.uniform(-.05, .08), 2 * hw, step - RNG.uniform(.08, .2)), var(pal), rot=(0, 0, 0), jit=0.02, axis="y")
        z += step
    cuboid((xpos, 0, He + rise * 0.5), (thick + 0.1, 0.25, rise * 0.85), "oak0")


# ------------------------------------------------------------------------------------------------ wall systems
def log_walls(W, D, K, r, pal, openings, rise, He_ext=0.0, pal2=None, thin=0.0, chink="clay1"):
    s = 1.8 * r
    ext = 1.35 * r
    He = r + (K - 1) * s + r
    opn = openings

    def segs(wall, a0, a1, z, rr):
        iv = [(a0, a1)]
        for (o0, o1, z0, z1) in opn.get(wall, []):
            if z - 0.5 * rr < z1 and z + 0.5 * rr > z0:
                nw = []
                for p, q in iv:
                    if o1 <= p or o0 >= q:
                        nw.append((p, q))
                        continue
                    if o0 > p:
                        nw.append((p, o0))
                    if o1 < q:
                        nw.append((o1, q))
                iv = nw
        return [(p, q) for p, q in iv if q - p > 0.5]

    def rr():
        return r * (RNG.uniform(1 - thin, 1 + thin * 0.4))
    for k in range(K):
        z = r + k * s
        for wall, yy in (("front", -D / 2), ("back", D / 2)):
            for p, q in segs(wall, -W / 2 - ext, W / 2 + ext, z, r):
                log((p, yy, z + RNG.uniform(-0.05, 0.05)), (q, yy, z), rr(), var(pal), n=8)
        zc = r + s / 2 + k * s
        for wall, xx in (("left", -W / 2), ("right", W / 2)):
            for p, q in segs(wall, -D / 2 - ext, D / 2 + ext, zc, r):
                log((xx, p, zc), (xx, q, zc + RNG.uniform(-0.05, 0.05)), rr(), var(pal2 or pal), n=8)
        # chinking between this front course and the next
        zg = z + s / 2 + r * 0.05
        for wall, yy, sg in (("front", -D / 2, -1), ("back", D / 2, 1)):
            for p, q in segs(wall, -W / 2, W / 2, zg, r * 0.4):
                cuboid(((p + q) / 2, yy + sg * r * 0.5, zg), (q - p, 0.5, 0.3), chink, jit=0.04)
    k = K
    while rise > 0:
        zc = r + s / 2 + k * s
        hl = D / 2 * (1 - (zc + r * 0.7 - He) / rise) - r * 0.3
        if hl < 1.0:
            break
        for wall, xx in (("left", -W / 2), ("right", W / 2)):
            for p, q in segs(wall, -hl, hl, zc, r):
                log((xx, p, zc), (xx, q, zc), rr(), var(pal2 or pal), n=8)
        k += 1
    return He


def plank_wall(x0, x1, z0, H, y, thick, pal, holes, bw=(1.2, 1.8), back_y=None, alt=("oak", "pine", "red"), alt_p=0.12):
    """Vertical boards with gaps; boards touching a hole are cut around it. back_y: dark backing so the gaps read black."""
    cuboid(((x0 + x1) / 2, back_y if back_y is not None else y + thick, (z0 + H) / 2), (x1 - x0, 0.3, H - z0), "dark")
    x = x0
    while x < x1 - 0.3:
        w = min(RNG.uniform(*bw), x1 - x)
        segs = [(z0, H - RNG.uniform(0, 0.4))]
        for (h0, h1, hz0, hz1) in holes:
            if h0 < x + w - 0.05 and h1 > x + 0.05:
                nw = []
                for a, b in segs:
                    if hz0 > a:
                        nw.append((a, min(b, hz0)))
                    if hz1 < b:
                        nw.append((max(a, hz1), b))
                segs = nw
        pp = pal if RNG.random() > alt_p else RNG.choice(alt)
        if RNG.random() < 0.04:        # a board has fallen off
            x += w
            continue
        for a, b in segs:
            if b - a > 0.45:
                cuboid((x + w / 2, y + RNG.uniform(-0.05, 0.05), (a + b) / 2), (w - RNG.uniform(0.1, 0.34), thick, b - a), var(pp), rot=(RNG.uniform(-.02, .02), 0, RNG.uniform(-.025, .025)), jit=0.05, axis="z")
        x += w


def frame_opening(x0, x1, z0, z1, y, deep, pal="oak", sill=True, lintel=True, back=True):
    """Boards around an opening in a wall plane at y (deep = wall thickness)."""
    for xx, sg in ((x0, -1), (x1, 1)):
        cuboid((xx + sg * 0.3, y, (z0 + z1) / 2 + 0.15), (0.75, deep, z1 - z0 + 0.5), var(pal), rot=(0, 0, RNG.uniform(-.01, .01)), jit=0.02, axis="z")
    if lintel:
        cuboid(((x0 + x1) / 2, y - 0.1, z1 + 0.45), (x1 - x0 + 1.9, deep + 0.3, 0.95), var(pal), rot=(0, RNG.uniform(-.015, .015), 0), jit=0.03)
    if sill:
        cuboid(((x0 + x1) / 2, y - 0.5, z0 - 0.2), (x1 - x0 + 1.6, deep + 1.0, 0.45), var("grey"), rot=(0.03, 0, 0), jit=0.03)
    if back:
        cuboid(((x0 + x1) / 2, y + deep / 2 - 0.2, (z0 + z1) / 2), (x1 - x0, 0.2, z1 - z0), "dark")


def door_frame(x0, x1, y, deep, h=11.6, pal="oak"):
    for xx, sg in ((x0, -1), (x1, 1)):
        cuboid((xx + sg * 0.35, y, h / 2 + 0.3), (0.85, deep, h + 0.6), var(pal), rot=(0, 0, RNG.uniform(-.012, .012)), jit=0.02, axis="z")
    cuboid(((x0 + x1) / 2, y - 0.1, h + 0.5), (x1 - x0 + 2.2, deep + 0.3, 1.1), var(pal), rot=(0, RNG.uniform(-.02, .02), 0), jit=0.03)
    cuboid(((x0 + x1) / 2, y - 0.2, 0.22), (x1 - x0 + 0.4, deep + 0.6, 0.44), var("grey"), jit=0.03)           # threshold plank
    for i, (dx, w) in enumerate(((-0.2, 4.0), (0.8, 3.3))):                                                      # rubble step stones
        cuboid(((x0 + x1) / 2 + dx, y - deep / 2 - 1.5 - i * 1.4, 0.15 - i * 0.02), (w, 1.8, 0.3), "stone1", rot=(0, 0, RNG.uniform(-.1, .1)), jit=0.12)


def interior_floor(W, D, z=0.4, cx=0.0, cy=0.0):
    cuboid((cx, cy, z / 2), (W - 0.4, D - 0.4, z), "oak0", axis="x")


def candle(x, y, z, power=1800, col=(1.0, 0.56, 0.24)):
    ld = bpy.data.lights.new("warm", "POINT")
    ld.energy, ld.color, ld.shadow_soft_size = power, col, 0.8
    o = bpy.data.objects.new("warm", ld)
    o.location = STACK[-1] @ Vector((x, y, z))
    bpy.context.scene.collection.objects.link(o)


def moss_tuft_foot(W, D, n=14):
    for _ in range(n):
        side = RNG.choice((-1, 1))
        x = RNG.uniform(-W / 2, W / 2)
        cuboid((x, side * (D / 2 + RNG.uniform(1.0, 1.4)), 0.06), (RNG.uniform(1.5, 3.4), RNG.uniform(.8, 1.6), 0.12), RNG.choice(("moss0", "turf1", "earth0", "turf0")), rot=(0, 0, RNG.uniform(0, 3)), jit=0.1)
    tufts(0, -D / 2 - 1.4, W + 4, 1.4, 12)
    tufts(0, D / 2 + 1.4, W + 4, 1.4, 10)
    for sx in (-1, 1):
        tufts(sx * (W / 2 + 1.6), 0, 1.6, D, 8)


# ------------------------------------------------------------------------------------------------ the six houses
def house_A():
    """Saddle-notched round-log cabin, grey shingles, door open outward, one shutter open."""
    seed(11)
    W, D, r, K = 26, 20, 1.0, 8
    DX0, DX1 = -9.5, -0.5
    WX0, WX1, WZ0, WZ1 = 5.0, 9.4, 6.6, 10.9
    op = {"front": [(DX0, DX1, 0, 11.6), (WX0, WX1, WZ0, WZ1)], "back": [(-4, 0.4, WZ0, WZ1)]}
    # low sill logs on a few flat stones
    for x in (-11.5, -4, 4, 11.5):
        for y in (-9.5, 9.5):
            cuboid((x, y, 0.15), (RNG.uniform(2.2, 3.4), RNG.uniform(2, 2.8), 0.5), "stone0", rot=(0, 0, RNG.uniform(0, 3)), jit=0.18)
    He = log_walls(W, D, K, r, "grey", op, 8.5, pal2="oak")
    rise = 8.5
    interior_floor(W - 3, D - 3)
    yw = -D / 2 - r * 0.55
    door_frame(DX0, DX1, yw, 2.5)
    frame_opening(WX0, WX1, WZ0, WZ1, yw, 2.5)
    frame_opening(-4, 0.4, WZ0, WZ1, D / 2 + r * 0.55, 2.5)
    door((DX0, yw - 0.05, 0.4), DX1 - DX0, 11.1, "oak", side=1, open_deg=68, swing=-1, style="ledged")
    shutter((WX0, yw - 0.1, WZ0), (WX1 - WX0) / 2, WZ1 - WZ0, "pgreen", side=1, open_deg=95, swing=-1)
    shutter((WX1, yw - 0.1, WZ0), (WX1 - WX0) / 2, WZ1 - WZ0, "pgreen", side=-1, open_deg=0, swing=-1)
    gable_roof(W, D, He, rise, 3.2, 2.6, "shingle", ("grey", "grey", "oak", "bark"))
    stick_chimney(8.5, 3.5, roof_z(3.5, D, He, rise) - 1.2, roof_z(3.5, D, He, rise) + 7.2, 3.6, (0.03, -0.05))
    # purlin ends through the gable
    for sy in (-1, 1):
        log((-W / 2 - 3.6, sy * D * 0.27, He + rise * 0.4), (-W / 2 - 0.6, sy * D * 0.27, He + rise * 0.4), 0.45, "oak1", n=6, ends=True)
        log((W / 2 + 0.6, sy * D * 0.27, He + rise * 0.4), (W / 2 + 3.6, sy * D * 0.27, He + rise * 0.4), 0.45, "oak2", n=6)
    firewood(-W / 2 - 3.3, -3.2, 0, 4, 5, ln=3.6, axis="y")
    stump_axe(-13.2 + 20, -14.2)
    barrel(W / 2 + 2.8, -D / 2 + 1.2)
    barrel(W / 2 + 3.8, -D / 2 - 1.4, h=3.6, r=1.3)
    crate(-12.5, -D / 2 - 2.2, 0, 2.0, 0.2)
    candle(0, 0, 8)
    moss_tuft_foot(W, D)


def house_B():
    """Plank shack: vertical boards with gaps, lean-to storage on the right, patched plank roof, stovepipe, flap shutter open."""
    seed(22)
    W, D, H, rise = 22, 16, 12.3, 5.2
    DX0, DX1 = -9.2, -0.2
    WX0, WX1, WZ0, WZ1 = 4.4, 8.8, 6.0, 9.8
    yf, yb = -D / 2, D / 2
    interior_floor(W - 1, D - 1, 0.9)
    plank_wall(-W / 2, W / 2, 0, H, yf, 0.42, "grey", [(DX0, DX1, 0, 11.6), (WX0, WX1, WZ0, WZ1)], back_y=yf + 0.85, alt=("pblue", "pblue", "oak", "pine"), alt_p=0.4)
    plank_wall(-W / 2, W / 2, 0, H, yb, 0.42, "grey", [(-3, 1.4, WZ0, WZ1)], back_y=yb - 0.85)
    for xx in (-W / 2, W / 2):
        with frame(T(xx, 0, 0, math.pi / 2)):
            plank_wall(-D / 2, D / 2, 0, H, 0, 0.42, "grey", [], back_y=0.45)
    # corner posts and cross battens (crooked)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cuboid((sx * (W / 2 + 0.15), sy * (D / 2 + 0.1), H / 2), (0.9, 0.9, H + 0.4), var("oak"), rot=(RNG.uniform(-.01, .01), RNG.uniform(-.01, .01), 0), axis="z")
    for zz in (0.5, H - 0.4):
        cuboid((0, yf - 0.3, zz), (W + 0.6, 0.35, 0.8), var("oak"), rot=(0, RNG.uniform(-.012, .012), 0))
    door_frame(DX0, DX1, yf - 0.1, 0.9)
    frame_opening(WX0, WX1, WZ0, WZ1, yf - 0.1, 0.8, "oak")
    door((DX0, yf - 0.15, 0.4), DX1 - DX0, 11.1, "oak", side=1, open_deg=0, swing=-1, style="ledged")
    shutter((WX0 + (WX1 - WX0) / 2, yf - 0.55, WZ1), WX1 - WX0 + 0.5, WZ1 - WZ0, "pine", open_deg=62, swing=-1, top=True)
    v = Matrix.Rotation(-math.radians(62), 3, "X") @ Vector((0, 0, -(WZ1 - WZ0)))       # flap prop stick
    log((WX0 + 2.2, yf - 0.55 + v.y, WZ1 + v.z + 0.4), (WX0 + 2.2, yf - 0.45, WZ0 + 0.2), 0.14, "oak0", n=5, bow=0.02)
    # patched rusted plate on the wall and a crooked ladder
    cuboid((-5.5, yf - 0.32, 3.2), (2.6, 0.12, 2.2), "rust1", rot=(0, 0, 0.05), jit=0.06)
    gable_roof(W, D, H, rise, 2.4, 1.6, "planks", ("grey", "grey", "oak", "pine", "bark"))
    for sx in (-1, 1):
        with frame(Matrix.Translation((sx * (W / 2 + 0.25), 0, 0))):
            gable_fill(0, D, H, rise, "grey", 0.5, 1.2)
    # stovepipe with a tin cap, leaning
    zr = roof_z(-2.0, D, H, rise)
    lathe((6.0, 2.5, zr - 1.0), [(0, 0.55), (6.5, 0.5)], "iron", 8, 0.02, cap=False, tilt=(0.0, 0.07, 0.0))
    lathe((6.5, 2.5, zr + 5.6), [(0, 0.5), (0.5, 1.0), (1.0, 0.0)], "rust1", 8, 0.03, cap=False, tilt=(0.0, 0.07, 0.0))
    # lean-to storage on the +x side: crooked posts, shed roof of patched sheets
    xa, xb = W / 2, W / 2 + 11.5
    for yy in (-7.2, 0.0, 7.2):
        log((xb, yy, 0), (xb + RNG.uniform(-0.3, 0.3), yy, 8.4), 0.55, var("oak"), n=7, bow=0.25)
    log((xb, -7.6, 8.3), (xb, 7.6, 8.5), 0.5, "oak1", n=7)
    log((xa, -7.6, 10.6), (xa, 7.6, 10.6), 0.5, "oak0", n=7)
    ang = math.atan2(10.6 - 8.3, xb - xa)
    panel((xb + 0.8, -8.2, 8.0), Vector((0, 1, 0)), Vector((-math.cos(ang), 0, math.sin(ang))), 16.4, (xb + 0.8 - xa + 0.4) / math.cos(ang), "planks", ("grey", "grey", "oak", "pine"))
    firewood(xa + 1.8, -5.5, 0, 6, 6, ln=3.6, axis="x", r=0.5)
    firewood(xa + 1.8, -2.6, 0, 5, 3, ln=3.6, axis="x", r=0.5)
    barrel(xa + 2.2, 4.0)
    barrel(xa + 4.6, 5.4, h=3.5, r=1.3, pal="grey")
    crate(xa + 7.5, 4.8, 0, 2.3, 0.3)
    crate(xa + 7.5, 4.8, 2.3, 1.7, -0.2)
    ladder(xa + 6.5, -6.9, 0.2, xa + 6.2, -6.9, 8.0 if False else 7.4, rungs=6, wid=1.5)
    barrel(-W / 2 - 2.4, -D / 2 + 2.0, h=4.0, r=1.4)
    crate(-W / 2 + 1.5, -D / 2 - 2.0, 0, 2.0, 0.4)
    candle(0, 0, 7)
    moss_tuft_foot(W, D)


def house_C():
    """Tarred log barn-house: gable end with big barn doors (one wide open, one ajar), hayloft hatch, hoist beam, sod roof. Gable end faces local -x."""
    seed(33)
    W, D, r, K = 32, 22, 1.0, 9
    rise = 10.5
    # opening in the end wall (logs along y at x = -W/2): y range -7..7, 13 high; hayloft hatch above
    op = {"left": [(-7, 7, 0, 13.0), (-2.4, 2.4, 19.2, 23.6)], "front": [(10, 15, 6.6, 10.9)]}
    for x in (-15, -8, 0, 8, 15):
        for y in (-10.5, 10.5):
            cuboid((x, y, 0.2), (RNG.uniform(2.4, 3.6), RNG.uniform(2, 3), 0.55), "stone0", rot=(0, 0, RNG.uniform(0, 3)), jit=0.2)
    He = log_walls(W, D, K, r, "tar", op, rise, pal2="tar", thin=0.1, chink="oldstraw0")
    interior_floor(W - 3, D - 3, 0.6)
    yf = -D / 2 - r * 0.55
    frame_opening(10, 15, 6.6, 10.9, yf, 2.5, "oak")
    shutter((10, yf - 0.1, 6.6), 2.5, 4.3, "pred", side=1, open_deg=0, swing=-1)
    shutter((15, yf - 0.1, 6.6), 2.5, 4.3, "pred", side=-1, open_deg=0, swing=-1)
    # end wall frame: local x runs toward world -y of the barn, local -y points out (-x)
    with frame(T(-W / 2 - r * 0.55, 0, 0, -math.pi / 2)):
        for sx in (-1, 1):
            cuboid((sx * 7.45, 0, 6.8), (0.9, 2.6, 13.8), var("grey"), rot=(0, 0, RNG.uniform(-.01, .01)), axis="z")
        cuboid((0, -0.1, 13.6), (16.3, 2.7, 1.3), var("grey"), rot=(0, RNG.uniform(-.01, .01), 0))
        door((-7, -0.15, 0.3), 7.0, 12.5, "tar", side=1, open_deg=102, swing=-1, style="barn")
        door((7, -0.15, 0.3), 7.0, 12.5, "tar", side=-1, open_deg=24, swing=-1, style="barn")
        # hayloft hatch: shutter flap open + hay + hoist beam
        frame_opening(-2.4, 2.4, 19.2, 23.6, 0.0, 2.4, "grey", back=False)
        shutter((0, -0.55, 23.6), 4.9, 4.4, "pred", open_deg=70, swing=-1, top=True)
        for i in range(5):
            cuboid((RNG.uniform(-1.8, 1.8), 0.55 + RNG.uniform(-.2, .2), 19.8 + RNG.uniform(0, 2.2)), (RNG.uniform(1.2, 2.2), 1.2, 0.5), var("straw"), rot=(0, 0, RNG.uniform(-.5, .5)), jit=0.1)
        cuboid((0, 0.8, 19.2), (4.9, 1.2, 0.4), "straw1")
        log((0, 4.0, He + rise - 1.6), (0, -5.2, He + rise - 1.6), 0.55, "tar1", n=7)
        cuboid((0, -4.7, He + rise - 3.0), (0.2, 0.2, 2.8), "iron")
        cuboid((0, -4.7, He + rise - 4.6), (0.9, 0.35, 0.9), "iron")
        # hay bales in front of the open door, a cart wheel leaning on the wall, pitchfork
        for (bx, by, bz, rz) in ((-9.2, -2.8, 0, 0.1), (-9.2, -2.8, 2.0, -0.05), (-5.4, -3.2, 0, -0.08)):
            cuboid((bx, by, bz + 1.0), (3.6, 2.4, 2.0), var("straw"), rot=(0, 0, rz), jit=0.12, axis="x")
        wx, wz = 11.2, 3.6
        for k in range(8):
            a = k * math.pi / 4 + 0.2
            cuboid((wx + math.cos(a) * 0.5 * 3.4 * 0.5, -1.0, wz + math.sin(a) * 1.7 * 0.5 * 1.0), (0.3, 0.3, 3.4 * 0.5), var("oak"), rot=(0, -a + math.pi / 2, 0))
        for k in range(10):
            a = k * 2 * math.pi / 10
            cuboid((wx + math.cos(a) * 3.2, -1.0, wz + math.sin(a) * 3.2), (1.7, 0.7, 0.7), var("oak"), rot=(0, -a - math.pi / 2, 0))
        log((13.6, -2.0, 0.2), (14.4, -1.0, 9.0), 0.17, "oak1", n=5, bow=0.02)
    gable_roof(W, D, He, rise, 3.0, 3.4, "sod", ("turf",))
    # tar-black gable corner posts, a small barrel group
    barrel(16.5 + 3.0, -D / 2 - 1.5, h=4.0, r=1.4, pal="grey")
    barrel(21.0, -D / 2 + 0.2, h=3.6, r=1.3, pal="tar")
    crate(-17.0, -D / 2 - 2.6, 0, 2.2, 0.15)
    # water trough
    cuboid((3, -D / 2 - 4.2, 1.1), (9, 2.4, 0.4), "grey1")
    for sy in (-1, 1):
        cuboid((3, -D / 2 - 4.2 + sy * 1.15, 1.7), (9, 0.35, 1.5), "oak1", rot=(sy * 0.08, 0, 0))
    for sx in (-1, 1):
        cuboid((3 + sx * 4.4, -D / 2 - 4.2, 1.1), (0.4, 2.4, 1.6), "oak2")
    candle(0, 0, 8, 4000)
    moss_tuft_foot(W, D)


def house_D():
    """Weathered timber frame + wattle and daub, thatch with deep eaves, stable door (upper half open), painted shutters open."""
    seed(44)
    W, D, H, rise = 24, 17, 12.2, 9.8
    yf, yb = -D / 2, D / 2
    posts = [-12, -9.45, 0.45, 5.2, 12]
    DX0, DX1 = -9.0, 0.0
    WX0, WX1, WZ0, WZ1 = 7.2, 11.4, 5.6, 9.4
    interior_floor(W - 1, D - 1, 0.9)
    # foundation: only a few flat stones under the sill
    for x in (-11.5, -6, 0, 6, 11.5):
        cuboid((x, yf, 0.18), (RNG.uniform(2.6, 3.8), 1.8, 0.7), "stone0", rot=(0, 0, RNG.uniform(-.1, .1)), jit=0.15)
    cuboid((0, yf - 0.1, 0.9), (W + 0.4, 1.0, 1.0), var("oak"), rot=(0, RNG.uniform(-.006, .006), 0))
    cuboid(((-W / 2 - 0.15 + WX0 - 0.6) / 2, yf - 0.05, 6.1), (WX0 - 0.6 + W / 2 + 0.15, 0.9, 0.8), var("oak"), rot=(0, RNG.uniform(-.008, .008), 0))
    cuboid(((WX1 + 0.6 + W / 2 + 0.15) / 2, yf - 0.05, 6.1), (W / 2 + 0.15 - WX1 - 0.6, 0.9, 0.8), var("oak"))
    cuboid((0, yf - 0.1, H - 0.2), (W + 0.7, 1.1, 1.0), var("grey"), rot=(0, RNG.uniform(-.01, .01), 0))
    for px in posts:
        cuboid((px, yf - 0.05, H / 2 + 0.2), (0.95, 1.0, H + 0.4), var("oak"), rot=(0, RNG.uniform(-.014, .014), RNG.uniform(-.008, .008)), axis="z")

    def infill(x0, x1, z0, z1, wattle):
        if x1 - x0 < 0.5 or z1 - z0 < 0.5:
            return
        cx, cz, w, h = (x0 + x1) / 2, (z0 + z1) / 2, x1 - x0, z1 - z0
        if not wattle:
            cuboid((cx, yf + 0.12, cz), (w - 0.1, 0.5, h - 0.1), RNG.choice(("daub", "daub", "ochre")) + str(RNG.randrange(3)), jit=0.05, axis="x")
            if z0 < 2:
                cuboid((cx, yf - 0.1, z0 + 0.55), (w - 0.12, 0.2, 1.0), "earth1", jit=0.06)
        else:
            cuboid((cx, yf + 0.5, cz), (w, 0.2, h), "dark")
            for xx in [x0 + 0.45 + i * 0.95 for i in range(int((w - 0.6) / 0.95) + 1)]:
                cuboid((xx, yf + 0.12, cz), (0.27, 0.3, h - 0.1), var("oak"), rot=(0, 0, RNG.uniform(-.015, .015)), axis="z")
            for zz in [z0 + 0.5 + i * 0.75 for i in range(int((h - 0.5) / 0.75) + 1)]:
                cuboid((cx, yf + (-0.05 if int(zz * 3) % 2 else 0.28), zz), (w - 0.1, 0.22, 0.22), var("oak"), rot=(0, RNG.uniform(-.02, .02), 0), axis="x")
            cuboid((x0 + w * 0.3, yf + 0.0, cz + h * 0.22), (w * 0.62, 0.46, h * 0.52), "daub1", jit=0.12)
            for i in range(3):
                cuboid((cx + RNG.uniform(-1, 1), yf - 1.1 - i * 0.2, 0.3), (RNG.uniform(.4, .9), 0.5, 0.5), "daub0", rot=(0, 0, RNG.uniform(0, 3)), jit=0.1)

    # bays
    infill(-12 + 0.45, -9.45 - 0.45, 1.4, 5.7, False)
    infill(-12 + 0.45, -9.45 - 0.45, 6.5, H - 0.7, True)
    infill(0.45 + 0.45, 5.2 - 0.45, 1.4, 5.7, True)
    infill(0.45 + 0.45, 5.2 - 0.45, 6.5, H - 0.7, False)
    infill(5.2 + 0.45, 12 - 0.45, 1.4, WZ0 - 0.2, False)
    infill(5.2 + 0.45, 7.0, WZ0, WZ1, False)
    infill(11.6, 12 - 0.45, WZ0, WZ1, False)
    infill(5.2 + 0.45, 12 - 0.45, WZ1 + 0.6, H - 0.7, False)
    for (x0, x1, z0, z1, sg) in ((0.45, 5.2, 0.9, 6.1, 1), (-12, -9.45, 6.1, H - 0.2, -1)):      # braces
        dx, dz = x1 - x0, z1 - z0
        cuboid(((x0 + x1) / 2, yf - 0.2, (z0 + z1) / 2), (math.hypot(dx, dz), 0.7, 0.75), var("oak"), rot=(0, math.atan2(-dz * sg, dx), 0))
    door_frame(DX0 - 0.1, DX1 + 0.1, yf - 0.1, 1.0, pal="oak")
    frame_opening(WX0, WX1, WZ0, WZ1, yf - 0.1, 0.9, "oak")
    # stable door: lower leaf closed, upper leaf open flat against the wall
    door((DX0, yf - 0.2, 0.4), DX1 - DX0, 5.1, "pred", side=1, open_deg=0, swing=-1, style="ledged")
    door((DX0, yf - 0.2, 5.6), DX1 - DX0, 5.9, "pred", side=1, open_deg=110, swing=-1, style="ledged")
    shutter((WX0, yf - 0.2, WZ0), (WX1 - WX0) / 2, WZ1 - WZ0, "pblue", side=1, open_deg=165, swing=-1)
    shutter((WX1, yf - 0.2, WZ0), (WX1 - WX0) / 2, WZ1 - WZ0, "pblue", side=-1, open_deg=165, swing=-1)
    # flower box
    cuboid(((WX0 + WX1) / 2, yf - 0.8, WZ0 - 0.9), (4.6, 0.9, 0.7), "oak0", jit=0.03)
    for i in range(7):
        cuboid((WX0 + 0.5 + i * 0.55, yf - 0.8, WZ0 - 0.2 + RNG.uniform(0, 0.4)), (0.2, 0.2, RNG.uniform(0.5, 1.1)), RNG.choice(("turf2", "turf0", "moss1")), rot=(RNG.uniform(-.3, .3), 0, RNG.uniform(-.3, .3)), axis="z")
    # back wall boards and gables with exposed frame
    cuboid((0, yb, H / 2), (W, 0.6, H), "daub0")
    for px in posts:
        cuboid((px, yb + 0.1, H / 2), (0.9, 0.9, H), var("oak"), axis="z")
    cuboid((0, yb + 0.1, 6.1), (W, 0.8, 0.8), var("oak"))
    for sx in (-1, 1):
        for sy in (-1, 1):
            pass
        cuboid((sx * (W / 2 + 0.1), 0, H / 2), (0.9, D, H), "daub1")
        for yy in (-D / 2, -4.5, 4.5, D / 2):
            cuboid((sx * (W / 2 + 0.3), yy, H / 2), (0.9, 0.9, H), var("oak"), rot=(RNG.uniform(-.01, .01), 0, 0), axis="z")
        with frame(Matrix.Translation((sx * (W / 2 + 0.2), 0, 0))):
            gable_fill(0, D, H, rise, "daub", 0.5, 1.8)
            for k in range(-3, 4):
                cuboid((0.15, k * 2.2, H + 2.4), (0.5, 0.5, 4.8 if abs(k) < 3 else 2.0), var("oak"), rot=(0, 0, 0), axis="z")
    gable_roof(W, D, H, rise, 2.4, 2.0, "thatch", ("straw", "straw", "oldstraw"))
    stick_chimney(W / 2 + 2.0, 2.0, 0.0, H + 7.5, 4.2, (-0.02, 0.06))
    barrel(-W / 2 - 1.0, -D / 2 - 1.5, h=4.0, r=1.4)
    crate(7.5, -D / 2 - 3.0, 0, 2.0, 0.5)
    firewood(-9.0, -D / 2 - 2.6, 0, 6, 2, ln=3.4, axis="x", r=0.45)
    candle(0, 0, 7, 2200)
    moss_tuft_foot(W, D)


def house_E():
    """Woodcutter hut: small bark logs, huge woodpile, stump and axe, sawhorse, fresh shakes, ledged door closed, flap shutter open."""
    seed(55)
    W, D, r, K = 19, 14, 0.78, 10
    DX0, DX1 = -7.0, 2.0
    op = {"front": [(DX0, DX1, 0, 11.6), (5.6, 8.6, 7.2, 10.8)]}
    He = log_walls(W, D, K, r, "bark", op, 6.0, pal2="bark", thin=0.2, chink="clay1")
    rise = 6.0
    interior_floor(W - 3, D - 3, 0.4)
    yw = -D / 2 - r * 0.55
    door_frame(DX0, DX1, yw, 2.0, pal="grey")
    frame_opening(5.6, 8.6, 7.2, 10.8, yw, 2.0, "grey", back=True)
    door((DX0, yw - 0.05, 0.3), DX1 - DX0, 11.2, "pine", side=1, open_deg=0, swing=-1, style="ledged")
    shutter((7.1, yw - 0.3, 10.8), 3.4, 3.6, "oak", open_deg=58, swing=-1, top=True)
    v = Matrix.Rotation(-math.radians(58), 3, "X") @ Vector((0, 0, -3.6))
    log((5.8, yw - 0.3 + v.y, 10.8 + v.z + 0.4), (5.8, yw - 0.2, 7.5), 0.13, "oak0", n=5, bow=0.02)
    gable_roof(W, D, He, rise, 2.8, 2.2, "shingle", ("pine", "pine", "oak", "grey"))
    stick_chimney(-4.5, 0.0, roof_z(0, D, He, rise) - 0.8, roof_z(0, D, He, rise) + 6.2, 3.0, (0.0, -0.09))
    # huge woodpile along the right wall and split logs scattered
    firewood(W / 2 + 0.2, -D / 2 + 3.0, 0, 7, 9, ln=3.2, axis="x", r=0.5)
    firewood(W / 2 + 0.2, -D / 2 - 0.5, 0, 6, 4, ln=3.2, axis="x", r=0.5)
    for i in range(5):
        log((-W / 2 - 5 + RNG.uniform(-1, 1), -D / 2 - 5 - i * 1.7, 0.55), (-W / 2 + 6.0 + RNG.uniform(-1, 1), -D / 2 - 4.3 - i * 1.7, 0.6), 0.6 + RNG.uniform(0, 0.2), var("bark"), n=7, bow=0.2, endpal="pine") if i < 1 else None
    # sawhorse with a log, big stump with axe, sawdust
    for sx in (-1, 1):
        cuboid((-4.0 + sx * 2.0, -D / 2 - 6.5, 1.8), (0.4, 3.0, 4.0), "oak1", rot=(0, sx * 0.3, 0))
        cuboid((-4.0 + sx * 2.0, -D / 2 - 6.5, 1.8), (0.4, 3.0, 4.0), "oak1", rot=(0, -sx * 0.3, 0))
    log((-7.5, -D / 2 - 6.5, 4.0), (-0.4, -D / 2 - 6.5, 4.0), 0.5, "oak1", n=6)
    log((-6.5, -D / 2 - 6.3, 3.0), (-0.5, -D / 2 - 6.5, 3.0), 0.5, "oak2", n=6)
    log((-8.8, -D / 2 - 6.7, 1.0), (-1.2, -D / 2 - 7.1, 1.5), 0.85, "bark1", n=8, bow=0.2, endpal="pine")
    stump_axe(5.0, -D / 2 - 6.0, 2.8, 2.2)
    cuboid((1.0, -D / 2 - 5.5, 0.05), (9.0, 4.5, 0.1), "oldstraw2", rot=(0, 0, 0.1), jit=0.2)
    for i in range(10):
        cuboid((RNG.uniform(-1.5, 8), -D / 2 - RNG.uniform(3, 8), 0.3), (RNG.uniform(.6, 1.6), 0.4, 0.4), var("pine"), rot=(0, 0, RNG.uniform(0, 3)))
    barrel(-W / 2 - 1.8, -D / 2 + 1.5, h=3.8, r=1.35, pal="grey")
    candle(0, 0, 6, 1500)
    moss_tuft_foot(W, D)


def house_F():
    """Stilted fisher hut over a pond: crooked log stilts, plank porch with stairs, door open, nets, drying rack, skiff."""
    seed(66)
    W, D, H, rise = 17, 13, 12.4, 7.5
    ZD = 7.0                                    # deck height
    DX0, DX1 = -6.2, 2.8
    cuboid((0, 2, 0.12), (46, 36, 0.24), "water0")
    for sx in (-1, 1):
        for sy in (-1, 0, 1):
            log((sx * (W / 2 + 0.3), sy * (D / 2 + 0.2) + RNG.uniform(-.2, .2), -0.7), (sx * (W / 2 + 0.3 + RNG.uniform(-.3, .3)), sy * (D / 2 + 0.2), ZD + 0.3), 0.78, var("oak"), n=8, bow=0.3)
    for sx in (-1, 1):
        for sy in (-1, 0):
            xx = sx * (W / 2 + 0.3)
            y1, y2 = sy * (D / 2 + 0.2), (sy + 1) * (D / 2 + 0.2)
            log((xx + 0.5 * sx, y1, 0.4), (xx + 0.5 * sx, y2, ZD - 1.6), 0.26, "grey1", n=6, bow=0.05, ends=False)
            log((xx + 0.5 * sx, y2, 0.4), (xx + 0.5 * sx, y1, ZD - 1.6), 0.26, "grey2", n=6, bow=0.05, ends=False)
    # deck: joists then planks
    for i in range(9):
        log((-W / 2 - 1.2 + i * 2.5, -D / 2 - 6.2, ZD - 0.2), (-W / 2 - 1.2 + i * 2.5 + RNG.uniform(-.1, .1), D / 2 + 1.2, ZD - 0.2), 0.45, var("oak"), n=6, bow=0.15)
    x = -W / 2 - 1.6
    while x < W / 2 + 1.4:
        w = RNG.uniform(1.2, 1.8)
        cuboid((x + w / 2, (-D / 2 - 6.4 + D / 2 + 1.4) / 2 + RNG.uniform(-.1, .1), ZD + 0.12), (w - 0.14, D + 7.6 + RNG.uniform(-0.3, 0.2), 0.28), var("grey"), rot=(0, 0, RNG.uniform(-.008, .008)), jit=0.02, axis="y")
        x += w
    yf, yb = -D / 2, D / 2
    z0 = ZD + 0.3
    with frame(Matrix.Translation((0, 0, z0))):
        Hh = H - 0.3
        plank_wall(-W / 2, W / 2, 0, Hh, yf, 0.42, "grey", [(DX0, DX1, 0, 11.6), (5.0, 9.4, 5.6, 9.4)], back_y=yf + 0.8, alt=("pgreen", "pgreen", "oak"), alt_p=0.45)
        plank_wall(-W / 2, W / 2, 0, Hh, yb, 0.42, "grey", [(-4.2, 0.2, 5.6, 9.4)], back_y=yb - 0.8)
        for xx in (-W / 2, W / 2):
            with frame(T(xx, 0, 0, math.pi / 2)):
                plank_wall(-D / 2, D / 2, 0, Hh, 0, 0.42, "grey", [], back_y=0.45)
        for sx in (-1, 1):
            for sy in (-1, 1):
                cuboid((sx * (W / 2 + 0.1), sy * (D / 2 + 0.1), Hh / 2), (0.85, 0.85, Hh), var("oak"), axis="z")
        door_frame(DX0, DX1, yf - 0.1, 0.9, pal="oak")
        frame_opening(5.0, 9.4, 5.6, 9.4, yf - 0.1, 0.8, "oak")
        frame_opening(-4.2, 0.2, 5.6, 9.4, yb + 0.1, 0.8, "oak")
        door((DX0, yf - 0.15, 0.4), DX1 - DX0, 11.1, "pred", side=1, open_deg=100, swing=-1, style="ledged")
        shutter((7.2, yf - 0.55, 9.4), 4.8, 3.8, "pgreen", open_deg=64, swing=-1, top=True)
        v = Matrix.Rotation(-math.radians(64), 3, "X") @ Vector((0, 0, -3.8))
        log((5.5, yf - 0.55 + v.y, 9.4 + v.z + 0.4), (5.5, yf - 0.4, 5.9), 0.14, "oak0", n=5, bow=0.02)
        gable_roof(W, D, Hh, rise, 2.8, 2.0, "thatch", ("oldstraw", "oldstraw", "straw"))
        for sx in (-1, 1):
            with frame(Matrix.Translation((sx * (W / 2 + 0.25), 0, 0))):
                gable_fill(0, D, Hh, rise, "grey", 0.5, 1.2)
        # fishing net hung on the wall + drying rack + barrels on the porch
        for i in range(10):
            cuboid((-7.2 + i * 0.45, yf - 0.4, 5.0), (0.07, 0.07, 4.2), "cloth0", axis="z")
        for j in range(8):
            cuboid((-5.0, yf - 0.4, 3.0 + j * 0.55), (5.0, 0.07, 0.07), "cloth0", axis="x")
        cuboid((-5.0, yf - 0.55, 7.2), (5.4, 0.3, 0.3), "oak1")
        for i in range(9):
            cuboid((-9.0 + i * 0.9 + 4.8, yf - 0.4, 6.7), (0.4, 0.1, 0.35), "cloth1")
        barrel(6.8, yf - 3.0, h=3.8, r=1.3)
        barrel(9.0, yf - 2.2, h=3.4, r=1.2, pal="grey")
        crate(-W / 2 + 1.6, yf - 4.2, 0, 2.0, 0.2)
        for sx in (-6, -3.4):                                   # drying rack with fish on the porch
            log((sx, yf - 5.0, 0), (sx + RNG.uniform(-.1, .1), yf - 5.0, 5.0), 0.2, "oak1", n=5, bow=0.03)
        log((-6.4, yf - 5.0, 4.9), (-3.0, yf - 5.0, 4.9), 0.17, "oak2", n=5, bow=0.03)
        for i in range(6):
            cuboid((-6.0 + i * 0.55, yf - 5.0, 3.8), (0.22, 0.12, 1.5), "fish0", rot=(0, 0, RNG.uniform(-.1, .1)), axis="z")
        # porch rail
        for xx in (-9.6, 9.8):
            log((xx, yf - 6.0, 0), (xx, yf - 6.0, 3.2), 0.22, "oak1", n=5, bow=0.05)
        log((-9.6, yf - 6.0, 3.1), (9.8, yf - 6.0, 3.0), 0.18, "oak2", n=5, bow=0.15)
    # stair down to the bank from the porch
    ladder(0.0, yf - 6.8, ZD + 0.1, 0.0, yf - 11.4, 0.0, rungs=6, wid=3.0, pal="oak")
    # skiff beside the stilts
    bx, by = -17.5, -1.0
    cuboid((bx, by, 0.6), (4.2, 12, 0.35), "oak1", jit=0.04, axis="y")
    for sx in (-1, 1):
        cuboid((bx + sx * 2.2, by, 1.55), (0.38, 12.6, 2.1), var("grey"), rot=(0, sx * -0.28, 0), axis="y", jit=0.04)
    for sy in (-1, 1):
        cuboid((bx, by + sy * 6.2, 1.4), (4.6, 0.38, 2.0), "oak2", jit=0.04)
    for yy in (-2, 1.5):
        cuboid((bx, by + yy, 1.7), (4.4, 0.7, 0.3), "oak0")
    log((bx + 3, by - 2, 0.8), (bx + 8.5, by - 0.5, 3.2), 0.2, "oak1", n=5, ends=False)
    cuboid((bx + 9.4, by - 0.3, 3.3), (0.5, 1.9, 0.8), "oak1", rot=(0, 0, 0.3))
    candle(0, 0, ZD + 6, 1600)
    # reeds around the stilts
    for _ in range(60):
        a = RNG.uniform(0, 6.28)
        rx, ry = math.cos(a) * RNG.uniform(11, 21), math.sin(a) * RNG.uniform(9, 16) + 2
        if ry < -8:
            continue
        h = RNG.uniform(2, 4.5)
        cuboid((rx, ry, h / 2), (0.1, 0.1, h), RNG.choice(("turf0", "oldstraw1", "turf1")), rot=(RNG.uniform(-.2, .2), RNG.uniform(-.2, .2), 0), axis="z")


def spruce(x, y, h):
    lathe((x, y, 0), [(0, 0.8), (h * 0.3, 0.55)], "bark0", 6, 0.1, cap=False)
    for i in range(4):
        z = h * (0.18 + i * 0.2)
        rr = h * (0.34 - i * 0.07)
        lathe((x, y, z), [(0, rr), (h * 0.3, rr * 0.08)], f"pgreen{RNG.choice((0, 0, 1))}", 8, 0.15, cap=False)


HOUSES = {"A": (house_A, (-100, 0, 0.0)), "B": (house_B, (-60, 2, 0.0)), "C": (house_C, (-18, 3, math.pi / 2)),
          "D": (house_D, (30, 0, 0.0)), "E": (house_E, (74, 4, 0.0)), "F": (house_F, (113, 12, 0.0))}


def build_scene():
    """Ground, six houses, spruce backdrop."""
    global CUR
    ground = newpart("ground", bevel=False)
    with using(ground):
        cuboid((0, 40, -1.0), (700, 500, 2.0), "ground", axis="x")
        for i in range(14):                                       # worn path along the fronts
            cuboid((-120 + i * 19, -17 + math.sin(i * 0.7) * 3, 0.03), (21, 4.6, 0.06), "earth0", rot=(0, 0, math.sin(i) * 0.1), jit=0.08)
    for name, (fn, (x, y, rz)) in HOUSES.items():
        part = newpart(name)
        with using(part), frame(T(x, y, 0.0, rz)):
            fn()
    sp = newpart("trees", bevel=False)
    seed(9)
    with using(sp):
        for i in range(34):
            spruce(-150 + i * 9.5 + RNG.uniform(-3, 3), 66 + RNG.uniform(-6, 18), RNG.uniform(26, 44))


def flush():
    scene = bpy.context.scene
    for P in PARTS:
        keys = list(P.geo)
        verts, faces, midx = [], [], []
        mats = []
        for mi, k in enumerate(keys):
            v, f = P.geo[k]
            off = len(verts)
            verts.extend(v)
            faces.extend([[i + off for i in face] for face in f])
            midx.extend([mi] * len(f))
            mats.append(mat(k))
        if not faces:
            continue
        me = bpy.data.meshes.new(P.name)
        me.from_pydata(verts, [], faces)
        for m in mats:
            me.materials.append(m)
        me.polygons.foreach_set("material_index", midx)
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new(P.name, me)
        o.matrix_world = P.matrix
        scene.collection.objects.link(o)
        if P.bevel:
            md = o.modifiers.new("bevel", "BEVEL")
            md.width, md.segments, md.limit_method, md.angle_limit = 0.045, 1, "ANGLE", math.radians(40)
    PARTS.clear()


# ------------------------------------------------------------------------------------------------ renders
def camera(path, eye, target, lens, w, h, samples=None):
    s = bpy.context.scene
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens, cam.data.clip_start, cam.data.clip_end = lens, 0.3, 3000
    cam.location = eye
    cam.rotation_euler = (Vector(target) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    s.collection.objects.link(cam)
    s.camera = cam
    s.render.resolution_x, s.render.resolution_y = w, h
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    s.render.filepath = str(path)
    bpy.ops.render.render(write_still=True, scene=s.name)
    bpy.data.objects.remove(cam)
    print("RENDER", path)


def hp(name, dx=0.0, dy=0.0, dz=0.0):
    x, y, _ = HOUSES[name][1]
    return (x + dx, y + dy, dz)


SHOTS = {
    "lineup": ("1-lineup.png", (8, -212, 10), (8, 20, 18), 27, 3000, 700),
    "close_a": ("2-close-A-log-cabin.png", hp("A", 1, -33, 5.4), hp("A", -1, 0, 7.5), 22, 1900, 1100),
    "close_c": ("3-close-C-barn-doors.png", hp("C", 0, -40, 5.6), hp("C", 0, 0, 10), 24, 1900, 1100),
    "close_d": ("4-close-D-timber-daub.png", hp("D", 1, -38, 5.4), hp("D", 1, 0, 7.5), 22, 1900, 1100),
    "close_f": ("5-close-F-stilt-hut.png", hp("F", 3, -40, 6.2), hp("F", 0, 0, 10), 24, 1900, 1100),
    "close_be": ("6-close-B-E.png", hp("B", 8, -34, 5.4), hp("B", 6, 0, 7.5), 26, 1900, 1100),
}


def render_all(shots):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _MATS.clear()
    PARTS.clear()
    s = bpy.context.scene
    IM.cycles(s, 1600, 900, 36 if DRAFT else 140)
    s.cycles.max_bounces = 6
    s.cycles.use_adaptive_sampling = True
    s.cycles.adaptive_threshold = 0.02
    IM.sky(s, sun_dir=(0.45, -0.85, 0.55), sun=3.0, sky_col=(0.5, 0.58, 0.68), strength=0.85, warm=(1.0, 0.88, 0.7), angle=3.0)
    s.view_settings.exposure = 0.0
    build_scene()
    flush()
    for sh in shots:
        fn, eye, tgt, lens, w, h = SHOTS[sh]
        if DRAFT:
            w, h = w // 2, h // 2
        camera(OUT / ("draft-" + fn if DRAFT else fn), eye, tgt, lens, w, h)


if __name__ == "__main__":
    render_all(ARGV or ["lineup", "close_a", "close_c", "close_d", "close_f", "close_be"])
