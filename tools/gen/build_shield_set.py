"""Shield set: one original shield per playable people (human heater, elf leaf, dwarf ironbound, orc scrapwood).

Local build only: no upload, no Studio, no src/ edits, not wired into the game. Runs inside Blender's bundled Python:

  mise run assets run tools/gen/build_shield_set.py --shield human [--mesh-only] [--force] [--single-bake]
  mise run assets run tools/gen/build_shield_set.py --shield human --post

  --mesh-only    build and measure in memory, write nothing
  --force        delete earlier outputs of THIS shield first (refused otherwise)
  --single-bake  tuning only: skip the second bake of the determinism check
  --post         only re-render the textured previews (assets/previews/<id>/textured; `assets prepare` writes its own four
                 untextured views one folder up)

Reuses weapon_bake_lib (materials, bake, map checks), bake_weapon_textures (UV, previews), export_vertex_colors and
render_weapon_icon. The blade asserts of weapon_bake_lib.fbx_asserts (tip, edge) do not fit a shield; check_fbx below
replaces them.

Frames (accessory convention of tools/gen/characters, NOT the blade grip convention)
  design    studs. Blender axes: face -Y, up +Z, wearer's left +X. Origin = centre of the wearer's LeftLowerArm.
  .blend    metres (x 0.28), same axes.
  FBX       axis conversion baked into the vertices: file (x, z, -y) in cm, no Lcl transform.
  Roblox    (-x, z, y): face -Z, up +Y. PREDICTED like the other accessories, not measured in Studio.
Mount: the model is UPRIGHT. In the block pose the forearm is rolled about the look axis, so the weld needs the inverse
roll: C0 = CFrame.Angles(0, 0, math.rad(mountRollDeg)) * (offset of the box centre). ROLL below is computed from
RaceGuard.blocks; the rear straps lie along the forearm as it runs behind the upright model.
Envelope: the poses are solved for the WoodenShield disc (radius 1.0 in the solver, back 0.63 in front of the arm centre).
Every silhouette stays inside radius 1.0 and every board at least 0.6 in front (asserted).
"""

import argparse
import json
import math
import runpy
import shutil
import sys
import tempfile
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402
import export_weapon as EW  # noqa: E402
import export_vertex_colors as VC  # noqa: E402
import bake_weapon_textures as BW  # noqa: E402
import weapon_bake_lib as WL  # noqa: E402

STUD = C.STUD
MAX_TRIS = 3000
MAX_RADIUS = 1.0  # studs, around the arm axis
MIN_FRONT = 0.6  # studs, board back to arm centre
ARM = (1.001, 1.002, 1.118)  # LeftLowerArm width, depth, length (assets/specs/r15-reference-rig.json)
HAND_CENTRE = 0.664  # studs from the arm centre toward the hand (wrist 0.532 + 0.132)
WL.LIGHT = tuple(Vector((0.30, -0.55, 0.78)).normalized())  # painted key light on the FACE (-Y); in memory only

# Forearm roll in the block pose (degrees), from RaceGuard.blocks: limb(LeftUpperArm) * limb(LeftLowerArm), angle of
# the limb's up axis against world up about the look axis. guard = the same for the sword guard (torso key included).
ROLL = {"human": dict(block=148.7, guard=61.5), "elf": dict(block=121.5, guard=-6.7),
        "dwarf": dict(block=62.3, guard=56.2), "orc": dict(block=127.7, guard=-177.5)}


# ---------------------------------------------------------------- materials (derived from the shared recipes)
def recipe(src, **over):
    rc = dict(WL.MATERIALS[src]["recipe"])
    for k in ("gradient", "rust", "pits", "wrap"):
        rc[k] = False
    rc.update(over)
    return rc


def wood(base, shade, edge, streak_colour, **over):
    rc = dict(base=base, shade=shade, edgeColour=edge, cavityColour="#1A1008", keyColour="#D0A870", coolColour="#2E2A34",
              streakColour=streak_colour, streak=0.85, streakScale=(75.0, 75.0, 5.0), noiseScale=26.0, grainScale=42.0,
              key=0.03, cool=0.18, rough=0.76, roughVar=0.12, edgeWear=0.4, bumpStrength=0.35, bumpDistance=0.0010,
              aoDistance=0.03, aoWide=0.08)
    rc.update(over)
    return dict(metalness=0.0, bevel=0.0024, flat=False, recipe=recipe("Ashlands | bone", **rc))


def paint(base, shade, edge, **over):
    rc = dict(streak=0.22, keyColour="#FFF0D0", key=0.012, cool=0.14, rough=0.58, edgeWear=0.5, bumpStrength=0.18,
              mottle=0.4, broad=0.35)
    rc.update(over)
    return wood(base, shade, edge, shade, **rc)


def metal(base, shade, edge, flat=True, **over):
    rc = dict(base=base, shade=shade, edgeColour=edge, cavityColour="#1E1D1E", keyColour="#D8C8B0", coolColour="#343A46",
              key=0.10, cool=0.18, rough=0.42, scratches=0.0, noiseScale=30.0, aoDistance=0.02, aoWide=0.06)
    rc.update(over)
    return dict(metalness=1.0, bevel=0.0024, flat=flat, recipe=recipe("Neutral | steel", **rc))


def leather(base, shade, edge, **over):
    rc = dict(base=base, shade=shade, edgeColour=edge, grain=True, grainScale=70.0, noiseScale=40.0, key=0.14, cool=0.2,
              rough=0.80, bumpStrength=0.4, bumpDistance=0.0009)
    rc.update(over)
    return dict(metalness=0.0, bevel=0.0022, flat=False, recipe=recipe("Ashlands | hide", **rc))


MATERIALS = {
    "Shield | human field blue": paint("#2F548C", "#1D3560", "#8FA6C4"),
    "Shield | human cream": paint("#D9CBA4", "#A89468", "#F0E6CC"),
    "Shield | human steel": metal("#7C8187", "#565B62", "#B6B6B2"),
    "Shield | human brass": metal("#A67C38", "#6E4C1E", "#D8B670", keyColour="#F0D8A0"),
    "Shield | human wood": wood("#7A5632", "#4C331C", "#A88458", "#523820"),
    "Shield | leather": leather("#5E3C26", "#341F12", "#96704A", key=0.05),
    "Shield | elf field green": paint("#234A33", "#142E20", "#7A9A76"),
    "Shield | elf leaf light": paint("#5F8850", "#3E6238", "#A8C290"),
    "Shield | elf silver": metal("#94A09F", "#66716F", "#CAD0CA", rough=0.32),
    "Shield | elf moonstone": paint("#CFE0E2", "#96B4BC", "#F4FAFA", rough=0.22, streak=0.05, bumpStrength=0.05),
    "Shield | elf wood": wood("#8C7250", "#5C4830", "#B8A07A", "#66502F"),
    "Shield | dwarf oak": wood("#7E4C28", "#4A2A15", "#A87848", "#50301A"),
    "Shield | dwarf oak dark": wood("#603A20", "#382010", "#8A6038", "#3C2412"),
    "Shield | dwarf iron": metal("#5C5F64", "#3E4146", "#94948F", flat=False, rough=0.46, hammer=True,
                                   hammerScale=38.0, bumpStrength=0.45, bumpDistance=0.0016),
    "Shield | dwarf copper": metal("#A0623C", "#643720", "#D09A70", rough=0.40, keyColour="#F0C8A0"),
    "Shield | orc plank": wood("#6A5036", "#3E2E1E", "#94795A", "#34261A", rough=0.86, edgeWear=0.5),
    "Shield | orc plank dark": wood("#44342A", "#281D16", "#6E5848", "#241A12", rough=0.88),
    "Shield | orc iron": metal("#54514E", "#383534", "#8A857E", flat=False, rough=0.55, hammer=True, hammerScale=30.0,
                                 bumpStrength=0.6, bumpDistance=0.0022, rust=True, rustScale=9.0, rustLo=0.54, rustHi=0.66,
                                 rustStrength=0.7, rustCavity=0.5, rustColour="#5A2A14", rustColour2="#8A4A22",
                                 rustRough=0.3),
    "Shield | orc rust": dict(metalness=0.0, bevel=0.0024, flat=False, recipe=recipe(
        "Ashlands | rust", base="#6E3A22", shade="#38190C", mottle=0.9, broad=0.7, hammerScale=60.0, noiseScale=22.0, key=0.03)),
    "Shield | orc hide": leather("#48302A", "#241612", "#7C5C4C", key=0.02),
    "Shield | orc bone": dict(metalness=0.0, bevel=0.0022, flat=False, recipe=recipe(
        "Ashlands | bone", base="#CDBF9C", key=0.04, cool=0.15)),
}


# ---------------------------------------------------------------- mesh builder (studs)
class Mesh:
    def __init__(self, mats):
        self.bm = bmesh.new()
        self.mats = list(mats)
        self.strap_from = None

    def mi(self, name):
        return self.mats.index("Shield | " + name)

    def loft(self, rings, mat, smooth=False, caps=(True, True)):
        """mat and smooth: one value, or one per step from ring to ring (WL.loft takes materials round the ring)."""
        steps = len(rings) - 1
        mats = [self.mi(n) for n in (mat if isinstance(mat, (list, tuple)) else [mat] * steps)]
        smooths = smooth if isinstance(smooth, (list, tuple)) else [smooth] * steps
        faces = WL.loft(self.bm, [[Vector(p) for p in r] for r in rings], mats[0], caps=caps)
        i = 0
        for s in range(steps):
            for _ in range(max(len(rings[s]), len(rings[s + 1]))):
                faces[i].material_index, faces[i].smooth = mats[s], smooths[s]
                i += 1
        for f in faces[i:]:  # end caps
            f.smooth = False
        return faces

    def slab(self, poly, yb, yf, cham, mat, y=None):
        """Plate from a 2D outline (x, z): back at yb, front at yf (more negative), chamfered front edge."""
        y = y or (lambda x, z: 0.0)
        inner = inset(poly, cham)
        self.loft([[(x, y(x, z) + yb, z) for x, z in poly], [(x, y(x, z) + yf + cham * 0.8, z) for x, z in poly],
                   [(x, y(x, z) + yf, z) for x, z in inner]], mat)

    def strip(self, sections, base, h, cham, mat, embed=0.012):
        """Raised band on a curved face. sections: ((xl, zl), (xr, zr)); base(x, z) = y of the face."""
        rings = []
        for a, b in sections:
            a, b = Vector(a), Vector(b)
            d = b - a
            k = min(0.35, cham / max(d.length, 1e-6))
            pts = ((a, embed), (b, embed), (b, -h + cham), (b - d * k, -h), (a + d * k, -h), (a, -h + cham))
            rings.append([(p.x, base(p.x, p.y) + dy, p.y) for p, dy in pts])
        self.loft(rings, mat)

    def rim(self, outline, profile, mat, smooth=True):
        """Closed sweep. profile: (inset, y function) pairs running round the section."""
        rows = []
        for d, y in profile:
            pts = inset(outline, d) if d else outline
            rows.append([self.bm.verts.new((x, y(x, z), z)) for x, z in pts])
        faces, n, m = [], len(outline), len(profile)
        for j in range(m):
            a, b = rows[j], rows[(j + 1) % m]
            for i in range(n):
                f = self.bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
                f.material_index = self.mi(mat)
                f.smooth = smooth
                faces.append(f)
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)

    def lathe(self, x, z, profile, mat, sides=8, smooth=True, start=0.0):
        """Turned part on the look axis. profile: (radius, y); radius 0 = apex."""
        rings = []
        for r, y in profile:
            rings.append([(x, y, z)] if r == 0 else [
                (x + r * math.cos(start + 2 * math.pi * k / sides), y, z + r * math.sin(start + 2 * math.pi * k / sides))
                for k in range(sides)])
        self.loft(rings, mat, smooth=smooth)

    def rivet(self, x, z, y, r, mat, h=None, sides=6):
        h = h or r * 0.7
        self.lathe(x, z, ((r, y + 0.01), (r * 0.8, y - h * 0.65), (0, y - h)), mat, sides)


def inset(poly, d):
    """Offset a closed outline (x, z) inward by d (mitre, limited at sharp tips)."""
    pts = [Vector(p) for p in poly]
    n = len(pts)
    area = sum(pts[i].x * pts[(i + 1) % n].y - pts[(i + 1) % n].x * pts[i].y for i in range(n))
    sgn = 1.0 if area > 0 else -1.0
    out = []
    for i in range(n):
        e1, e2 = (pts[i] - pts[i - 1]).normalized(), (pts[(i + 1) % n] - pts[i]).normalized()
        n1, n2 = Vector((-e1.y, e1.x)) * sgn, Vector((-e2.y, e2.x)) * sgn
        m = (n1 + n2).normalized()
        out.append(tuple(pts[i] + m * d / max(0.34, m.dot(n1))))
    return out


def disc(r, n, start=0.0):
    return [(r * math.cos(start + 2 * math.pi * i / n), r * math.sin(start + 2 * math.pi * i / n)) for i in range(n)]


def rect(x0, z0, x1, z1, w):
    """Straight bar between two points, width w, as an outline."""
    a, b = Vector((x0, z0)), Vector((x1, z1))
    s = (b - a).normalized()
    p = Vector((-s.y, s.x)) * (w / 2)
    return [tuple(a - p), tuple(b - p), tuple(b + p), tuple(a + p)]


def shell(mesh, outline, centre, front, back, mat_front, mat_back, ks=(0.36, 0.7)):
    """Closed curved board: front fan and rings, edge, back rings and fan."""
    cx, cz = centre

    def ring(k, y):
        pts = [(cx + (x - cx) * k, cz + (z - cz) * k) for x, z in outline]
        return [(x, y(x, z), z) for x, z in pts]

    ks = tuple(ks)
    rings = [[(cx, front(cx, cz), cz)]] + [ring(k, front) for k in ks] + [ring(1.0, front), ring(1.0, back)]
    rings += [ring(k, back) for k in reversed(ks)] + [[(cx, back(cx, cz), cz)]]
    nf = len(ks) + 1
    mesh.loft(rings, [mat_front] * nf + [mat_back] * (nf + 1), smooth=[True] * nf + [False] + [True] * nf)


# ---------------------------------------------------------------- straps (in the forearm frame)
def arm_axes(people):
    """(toward the hand, across) as Blender (x, z) of the upright model."""
    a = math.radians(ROLL[people]["block"])
    along = Vector((-math.sin(a), -math.cos(a)))  # Roblox (sin, -cos); Blender x = -Roblox x
    return along, Vector((-along.y, along.x))


def band(mesh, people, path, s, width, mat, thick=0.034):
    """Ribbon of the given width across the forearm at distance s. path: (across, y) centre line."""
    along, across = arm_axes(people)
    n = len(path)
    rings = []
    for i in range(n):
        p = Vector(path[i])
        t = (Vector(path[min(i + 1, n - 1)]) - Vector(path[max(i - 1, 0)])).normalized()
        q = Vector((-t.y, t.x)) * (thick / 2)
        ring = []
        for ds, side in ((-0.5, -1), (0.5, -1), (0.5, 1), (-0.5, 1)):
            b, y = p + q * side
            xz = along * (s + ds * width) + across * b
            ring.append((xz.x, y, xz.y))
        rings.append(ring)
    mesh.loft(rings, mat)


def straps(mesh, people, back, leather_mat, metal_mat, loops, grip=None, pad=None):
    """Loops round the forearm, a hand grip and a pad. back(x, z) = y of the board's rear face."""
    along, across = arm_axes(people)
    mesh.strap_from = len(mesh.bm.verts)

    def at(b, s):
        p = along * s + across * b
        return p.x, p.y

    for s, width in loops:
        half = [(0.30, 0.0), (0.44, -0.585), (0.535, -0.51), (0.560, -0.36), (0.560, 0.30), (0.525, 0.47), (0.38, 0.545)]
        path = half + [(-b, y) for b, y in reversed(half)]
        path[0], path[-1] = (0.30, back(*at(0.30, s)) + 0.012), (-0.30, back(*at(-0.30, s)) + 0.012)
        band(mesh, people, path, s, width, leather_mat)
        # buckle plate on the outside of the loop, where the rear view shows it
        for ds in (-0.5, 0.5):
            band(mesh, people, [(0.16, 0.572), (-0.04, 0.572)], s + ds * (width - 0.03), 0.03, metal_mat, 0.03)
        for b in (0.16, 0.06, -0.04):
            band(mesh, people, [(b + 0.014, 0.574), (b - 0.014, 0.574)], s, width, metal_mat, 0.026)
        for b in (0.30, -0.30):
            x, z = at(b, s)
            y = back(x, z)
            mesh.lathe(x, z, ((0.045, y - 0.01), (0.035, y + 0.045), (0, y + 0.055)), metal_mat, 6)
    if grip:
        s, width, b0 = grip
        path = [(b0, 0.0), (b0 * 0.98, -0.55), (b0 * 0.80, -0.44), (b0 * 0.35, -0.41)]
        path += [(-b, y) for b, y in reversed(path)]
        path[0], path[-1] = (b0, back(*at(b0, s)) + 0.004), (-b0, back(*at(-b0, s)) + 0.004)
        band(mesh, people, path, s, width, leather_mat, 0.055)
    if pad:
        s0, s1, b0 = pad
        poly = [at(-b0, s0), at(b0, s0), at(b0, s1), at(-b0, s1)]
        y = max(back(x, z) for x, z in poly)
        inner = inset(poly, 0.035)
        mesh.loft([[(x, y - 0.015, z) for x, z in poly], [(x, y + 0.02, z) for x, z in poly],
                   [(x, y + 0.045, z) for x, z in inner]], leather_mat)


# ---------------------------------------------------------------- the four shields
def human(m):
    """Curved heater: blue field, one cream chevron edged in brass, steel rim with rivets."""
    def front(x, z):
        return -0.795 + 0.20 * x * x

    def back(x, z):
        return front(x, z) + 0.062

    side = [(0.755, 0.630), (0.755, 0.40), (0.750, 0.17)]
    for i in range(1, 10):
        u = i / 10
        side.append((0.750 * (1 - u ** 1.95), 0.17 - 1.168 * u))
    top = [(-0.755 + 1.51 * i / 8, 0.630 + 0.055 * (1 - (-1 + i / 4) ** 2)) for i in range(1, 8)]
    right = side + [(0.0, -0.998)] + [(-x, z) for x, z in reversed(side)]
    outline = right + top
    shell(m, inset(outline, 0.012), (0.0, 0.05), front, back, "human field blue", "human wood")

    def width_at(z):
        if z > 0.17:
            return 0.75
        return 0.750 * (1 - ((0.17 - z) / 1.168) ** 1.95)

    def reach(z0, slope):
        """x at which the line z = z0 - slope * x meets the inside of the rim."""
        x = 0.72
        while x > width_at(z0 - slope * x) - 0.052:
            x -= 0.005
        return x

    def chevron(z0, slope, h, wid, mat):
        a, b = reach(z0, slope), reach(z0 - wid, slope)
        ts = [-1 + i / 5 for i in range(11)]
        m.strip([((t * a, z0 - slope * abs(t * a)), (t * b, z0 - wid - slope * abs(t * b))) for t in ts], front, h, 0.010,
                mat)

    chevron(0.225, 0.62, 0.016, 0.300, "human cream")
    chevron(0.262, 0.62, 0.030, 0.040, "human brass")
    chevron(-0.112, 0.62, 0.030, 0.040, "human brass")
    m.rim(outline, ((0.0, lambda x, z: back(x, z) + 0.012), (0.0, lambda x, z: front(x, z) - 0.018),
                    (0.022, lambda x, z: front(x, z) - 0.040), (0.070, lambda x, z: front(x, z) - 0.036),
                    (0.088, lambda x, z: front(x, z) + 0.010), (0.060, lambda x, z: back(x, z) + 0.020)), "human steel")
    mid = inset(outline, 0.046)
    for i in range(0, len(mid), 3):
        x, z = mid[i]
        if z < -0.93:
            continue
        m.rivet(x, z, front(x, z) - 0.036, 0.026, "human brass")
    for x in (-0.36, 0.0, 0.36):  # three brass studs above the chevron
        m.rivet(x, 0.43, front(x, 0.43), 0.062, "human brass", h=0.045, sides=8)
    straps(m, "human", back, "leather", "human brass", loops=((-0.12, 0.17),), grip=(0.56, 0.13, 0.20),
           pad=(-0.34, 0.30, 0.26))


def elf(m):
    """Slender pointed leaf: keeled green face, silver midrib and veins, moonstone at the heart."""
    zc, top, low, wide = 0.10, 0.90, 1.10, 0.540

    def half(z):
        u = (z - zc) / (top if z > zc else low)
        return wide * max(0.0, math.cos(math.pi / 2 * min(1.0, abs(u)))) ** (1.45 if z > zc else 1.22)

    def front(x, z):
        return -0.850 + 0.30 * abs(x) ** 1.15 + 0.030 * z * z

    def back(x, z):
        return front(x, z) + 0.055

    zs = [zc + top * k for k in (0.92, 0.82, 0.70, 0.57, 0.44, 0.31, 0.19, 0.08, 0.0)]
    zs += [zc - low * k for k in (0.08, 0.18, 0.29, 0.40, 0.52, 0.64, 0.76, 0.87, 0.95)]
    outline = [(0.0, zc + top - 0.002)] + [(half(z), z) for z in zs] + [(0.0, zc - low + 0.002)]
    outline += [(-half(z), z) for z in reversed(zs)]
    shell(m, inset(outline, 0.012), (0.0, zc), front, back, "elf field green", "elf wood")
    m.rim(outline, ((0.0, lambda x, z: back(x, z) + 0.010), (0.0, lambda x, z: front(x, z) - 0.014),
                    (0.020, lambda x, z: front(x, z) - 0.032), (0.046, lambda x, z: front(x, z) - 0.026),
                    (0.056, lambda x, z: front(x, z) + 0.010), (0.040, lambda x, z: back(x, z) + 0.016)), "elf silver")
    # light side leaflets between the veins, then the veins, then the midrib over both
    for sx in (1, -1):
        for z0, reach, rise in ((0.40, 0.72, 0.24), (0.10, 0.80, 0.30), (-0.22, 0.80, 0.30), (-0.53, 0.76, 0.27)):
            def vein(t, off):
                z = z0 + rise * (t ** 0.75) + off
                return (sx * half(z0 + rise * t ** 0.75) * reach * t, z)

            ts = (0.03, 0.28, 0.52, 0.76, 1.0)
            leaf_w = (0.050, 0.130, 0.140, 0.095, 0.012)
            m.strip([(vein(t, -w), vein(t, 0.0)) for t, w in zip(ts, leaf_w)], front, 0.012, 0.008, "elf leaf light")
            m.strip([(vein(t, -w / 2), vein(t, w / 2)) for t, w in zip(ts, (0.046, 0.040, 0.034, 0.026, 0.010))],
                    front, 0.026, 0.010, "elf silver")
    rib = ((0.93, 0.010), (0.70, 0.022), (0.45, 0.034), (0.22, 0.046), (0.0, 0.052), (-0.30, 0.046), (-0.60, 0.034),
           (-0.82, 0.022), (-0.94, 0.010))
    m.loft([[(-w, front(w, z) + 0.02, z), (w, front(w, z) + 0.02, z), (w * 0.8, front(w, z) - 0.025, z),
             (0.0, front(0.0, z) - 0.048, z), (-w * 0.8, front(w, z) - 0.025, z)] for z, w in rib], "elf silver")
    bezel = [(0.112 * math.cos(a), 0.10 + 0.180 * math.sin(a)) for a in [2 * math.pi * i / 16 for i in range(16)]]
    m.slab(bezel, -0.82, -0.915, 0.018, "elf silver")
    stone = [(1.0, -0.905), (0.86, -0.945), (0.5, -0.972)]
    m.loft([[(0.078 * k * math.cos(a), y, 0.10 + 0.138 * k * math.sin(a)) for a in
             [2 * math.pi * i / 12 for i in range(12)]] for k, y in stone] + [[(0.0, -0.980, 0.10)]], "elf moonstone",
           smooth=True)
    straps(m, "elf", back, "leather", "elf silver", loops=((-0.14, 0.15),), grip=(0.42, 0.11, 0.15),
           pad=(-0.26, 0.22, 0.20))


def dwarf(m):
    """Thick oak roundel: seven planks, heavy riveted iron rim, three iron bars, octagonal boss plate."""
    r = 0.955
    planks = 7
    w = 2 * 0.90 / planks
    for i in range(planks):
        x0, x1 = -0.90 + i * w + 0.007, -0.90 + (i + 1) * w - 0.007
        zs = [math.sqrt(max(0.0, 0.90 ** 2 - x * x)) for x in (x0, (x0 + x1) / 2, x1)]
        zs = [max(z, 0.03) for z in zs]
        xs = (x0, (x0 + x1) / 2, x1)
        poly = [(xs[0], -zs[0]), (xs[1], -zs[1]), (xs[2], -zs[2]), (xs[2], zs[2]), (xs[1], zs[1]), (xs[0], zs[0])]
        m.slab(poly, -0.665, -0.765 - (0.006 if i % 2 else 0.0), 0.016, "dwarf oak dark" if i % 2 else "dwarf oak")

    m.slab(disc(0.89, 24), -0.675, -0.700, 0.004, "dwarf oak dark")  # core board: closes the grooves between the planks

    def const(y):
        return lambda x, z: y

    m.rim(disc(r, 40), ((0.0, const(-0.635)), (0.0, const(-0.800)), (0.026, const(-0.832)), (0.118, const(-0.828)),
                        (0.142, const(-0.750)), (0.110, const(-0.630)), (0.024, const(-0.612))), "dwarf iron")
    m.rim(disc(r - 0.150, 40), ((0.0, const(-0.755)), (0.004, const(-0.792)), (0.036, const(-0.792)),
                                (0.040, const(-0.755))), "dwarf copper")
    for z in (0.40, -0.40):  # two bars, chamfered plates that run under the rim
        e = math.sqrt(0.84 ** 2 - 0.47 ** 2)
        m.slab([(-e, z - 0.065), (e, z - 0.065), (e, z + 0.065), (-e, z + 0.065)], -0.74, -0.805, 0.018, "dwarf iron")
        for x in (-0.50, -0.25, 0.0, 0.25, 0.50):
            m.rivet(x, z, -0.805, 0.034, "dwarf copper")
    m.slab([(-0.83, -0.075), (0.83, -0.075), (0.83, 0.075), (-0.83, 0.075)], -0.74, -0.812, 0.018, "dwarf iron")
    for x in (-0.66, -0.47, 0.47, 0.66):
        m.rivet(x, 0.0, -0.812, 0.036, "dwarf copper")
    m.slab(disc(0.355, 8, math.pi / 8), -0.74, -0.838, 0.024, "dwarf iron")
    m.lathe(0.0, 0.0, ((0.262, -0.82), (0.262, -0.868), (0.232, -0.884)), "dwarf copper", 16, smooth=False)
    m.lathe(0.0, 0.0, ((0.225, -0.86), (0.212, -0.915), (0.165, -0.968), (0.088, -1.000), (0, -1.012)), "dwarf iron", 16)
    for k in range(8):
        a = k * math.pi / 4
        m.rivet(0.300 * math.cos(a), 0.300 * math.sin(a), -0.838, 0.026, "dwarf copper")
    for k in range(16):
        a = (k + 0.5) * math.pi / 8
        m.rivet((r - 0.070) * math.cos(a), (r - 0.070) * math.sin(a), -0.830, 0.040, "dwarf iron", h=0.034)
    for z in (0.52, -0.52):  # rear battens across the planks, vertical position clear of the arm pad
        e = math.sqrt(0.83 ** 2 - 0.60 ** 2)
        m.slab_back(rect(-e, z, e, z, 0.15), -0.672, -0.612, "dwarf oak dark")
    straps(m, "dwarf", const(-0.665), "leather", "dwarf iron", loops=((-0.12, 0.19),), grip=(0.58, 0.14, 0.22),
           pad=(-0.34, 0.30, 0.27))


def orc(m):
    """Five uneven planks held by scrap iron, a piece of old hoop, hide lashing and three bone spikes."""
    planks = (  # outline (x, z), depth shift, dark
        ([(-0.770, -0.470), (-0.505, -0.640), (-0.470, 0.560), (-0.560, 0.665), (-0.640, 0.590), (-0.745, 0.600)], 0.012, 1),
        ([(-0.485, -0.800), (-0.330, -0.870), (-0.170, -0.820), (-0.130, 0.800), (-0.240, 0.930), (-0.330, 0.850),
          (-0.450, 0.870)], -0.006, 0),
        ([(-0.145, -0.910), (0.020, -0.965), (0.160, -0.880), (0.195, 0.660), (0.090, 0.760), (-0.020, 0.690),
          (-0.110, 0.750)], 0.010, 1),
        ([(0.180, -0.790), (0.330, -0.720), (0.480, -0.790), (0.500, 0.800), (0.400, 0.880), (0.300, 0.800),
          (0.215, 0.910)], -0.010, 0),
        ([(0.510, -0.560), (0.690, -0.500), (0.790, -0.380), (0.770, 0.500), (0.660, 0.610), (0.525, 0.560)], 0.008, 1),
    )
    for i, (poly, dy, dark) in enumerate(planks):
        tilt = (0.05, -0.04, 0.03, 0.05, -0.05)[i]
        cx = sum(p[0] for p in poly) / len(poly)
        m.slab(poly, -0.672, -0.775, 0.020, "orc plank dark" if dark else "orc plank",
               y=lambda x, z, d=dy, t=tilt, c=cx: d + t * (x - c))
    face = -0.782
    # scrap: a bent cross bar, a torn patch, a piece of cart hoop, an offcut
    m.slab([(-0.800, 0.180), (-0.400, 0.245), (0.080, 0.300), (0.520, 0.385), (0.790, 0.400), (0.810, 0.540),
            (0.500, 0.545), (0.060, 0.455), (-0.420, 0.400), (-0.775, 0.330)], face + 0.03, face - 0.040, 0.014, "orc iron")
    m.slab([(-0.660, -0.520), (-0.330, -0.660), (0.060, -0.560), (0.140, -0.300), (-0.030, -0.080), (-0.340, -0.130),
            (-0.610, -0.200)], face + 0.03, face - 0.034, 0.014, "orc rust")
    hoop = [(0.62 * math.cos(a), 0.05 + 0.86 * math.sin(a)) for a in [math.radians(-78 + 15 * i) for i in range(9)]]
    hoop_in = [((0.62 - 0.115) * math.cos(a), 0.05 + (0.86 - 0.125) * math.sin(a))
               for a in [math.radians(-78 + 15 * i) for i in range(9)]]
    m.strip(list(zip(hoop_in, hoop)), lambda x, z: face - 0.004, 0.030, 0.012, "orc iron", embed=0.03)
    m.slab([(-0.560, 0.480), (-0.280, 0.450), (-0.180, 0.640), (-0.300, 0.760), (-0.500, 0.700)], face + 0.03,
           face - 0.028, 0.012, "orc rust")
    nails = ((-0.690, 0.262, 1), (-0.300, 0.325, 1), (0.020, 0.375, 1), (0.350, 0.440, 1), (0.690, 0.470, 1),
             (-0.560, -0.440, 0), (-0.330, -0.560, 0), (0.030, -0.460, 0), (-0.050, -0.190, 0), (-0.500, -0.270, 0),
             (0.215, -0.700, 1), (0.470, -0.360, 1), (0.560, -0.010, 1), (-0.450, 0.560, 0), (-0.280, 0.660, 0))
    for x, z, iron in nails:
        m.rivet(x, z, face - 0.036, 0.040, "orc iron" if not iron else "orc rust", h=0.030)
    for x, z, dx, dz in ((-0.255, -0.350, -0.05, -0.05), (0.330, -0.130, 0.05, -0.02), (-0.060, 0.130, -0.02, 0.05)):
        m.lathe(x, z, ((0.105, face + 0.02), (0.110, face - 0.050), (0.080, face - 0.058)), "orc iron", 8, smooth=False)
        rings = [[(x + dx * t + r * math.cos(a), face - 0.05 - 0.20 * t, z + dz * t + r * math.sin(a))
                  for a in [2 * math.pi * k / 7 for k in range(7)]] for t, r in ((0.0, 0.074), (0.45, 0.054), (0.80, 0.026))]
        m.loft(rings + [[(x + dx * 1.1, face - 0.255, z + dz * 1.1)]], "orc bone", smooth=True)
    # hide lashing over the planks: two windings at the foot, two on the right, front and rear
    for (xa, za), (xb, zb), n in (((-0.440, -0.690), (0.440, -0.640), 0), ((-0.430, -0.730), (0.455, -0.735), 1),
                                  ((0.520, -0.245), (0.775, -0.190), 2), ((0.525, -0.160), (0.780, -0.250), 3)):
        for y0, y1 in ((face + 0.02, face - 0.032 - 0.004 * n), (-0.680, -0.640)):
            poly = rect(xa, za, xb, zb, 0.070)
            if y1 < y0:
                m.slab(poly, y0, y1, 0.012, "orc hide")
            else:
                m.slab_back(poly, y0, y1, "orc hide")
    for z, sl in ((0.500, 0.04), (-0.470, -0.05)):
        m.slab_back(rect(-0.700, z - sl, 0.700, z + sl, 0.16), -0.690, -0.615, "orc plank dark")
    straps(m, "orc", lambda x, z: -0.665, "orc hide", "orc iron", loops=((-0.12, 0.20),), grip=(0.58, 0.15, 0.22))


def _slab_back(self, poly, yb, yf, mat, cham=0.016):
    """Batten on the rear: from yb (in the board) to yf (toward the wearer), chamfered there."""
    self.loft([[(x, yb, z) for x, z in poly], [(x, yf - cham * 0.8, z) for x, z in poly],
               [(x, yf, z) for x, z in inset(poly, cham)]], mat)


Mesh.slab_back = _slab_back


def names(*short):
    return tuple("Shield | " + s for s in short)


SHIELDS = {
    "human": dict(
        id="eldoria-weapon-shield-human-heater-v1", name="Human heater shield v1", build=human,
        mats=names("human field blue", "human cream", "human steel", "human brass", "human wood", "leather"),
        text="Curved heater shield of the Humans: blue painted board with one cream chevron edged in brass, riveted steel rim."),
    "elf": dict(
        id="eldoria-weapon-shield-elf-leaf-v1", name="Elf leaf shield v1", build=elf,
        mats=names("elf field green", "elf leaf light", "elf silver", "elf moonstone", "elf wood", "leather"),
        text="Slender keeled leaf shield of the Elves: green board with silver midrib, veins and rim, a moonstone at the heart."),
    "dwarf": dict(
        id="eldoria-weapon-shield-dwarf-ironbound-v1", name="Dwarf ironbound round shield v1", build=dwarf,
        mats=names("dwarf oak", "dwarf oak dark", "dwarf iron", "dwarf copper", "leather"),
        text="Thick round oak shield of the Dwarves: heavy riveted iron rim, three iron bars and an octagonal boss plate."),
    "orc": dict(
        id="eldoria-weapon-shield-orc-scrapwood-v1", name="Orc scrapwood shield v1", build=orc,
        mats=names("orc plank", "orc plank dark", "orc iron", "orc rust", "orc hide", "orc bone"),
        text="Crude shield of the Orcs: five uneven planks nailed together with scrap iron, a cart hoop, hide and bone spikes."),
}


# ---------------------------------------------------------------- build and measure
def build_mesh(people, name="Handle"):
    S = SHIELDS[people]
    m = Mesh(S["mats"])
    S["build"](m)
    strap_from = m.strap_from
    m.bm.verts.index_update()
    m.bm.transform(Matrix.Scale(STUD, 4))
    me = bpy.data.meshes.new(name)
    m.bm.to_mesh(me)
    m.bm.free()
    for n in S["mats"]:
        me.materials.append(bpy.data.materials.get(n) or bpy.data.materials.new(n))
    BW.triangulate(me)
    return me, strap_from


def box(points):
    return [min(p[i] for p in points) for i in range(3)], [max(p[i] for p in points) for i in range(3)]


def measure(me, strap_from):
    pts = [v.co / STUD for v in me.vertices]
    board, rear = pts[:strap_from], pts[strap_from:]
    lo, hi = box(pts)
    blo, bhi = box(board)
    centre = [(a + b) / 2 for a, b in zip(lo, hi)]
    per = {}
    for p in me.polygons:
        n = me.materials[p.material_index].name
        per[n] = per.get(n, 0) + 1
    # the pad and the strap roots sit on the board and may start behind it; only the board has to keep the distance
    return {"triangles": len(me.polygons), "vertices": len(me.vertices), "trianglesPerMaterial": per,
            "bboxMin": EW.vec([c * STUD for c in lo]), "bboxMax": EW.vec([c * STUD for c in hi]),
            "minStuds": EW.vec(lo, 4), "maxStuds": EW.vec(hi, 4), "centreStuds": EW.vec(centre, 4),
            "sizeStuds": EW.vec([b - a for a, b in zip(lo, hi)], 3),
            "boardSizeStuds": EW.vec([b - a for a, b in zip(blo, bhi)], 3),
            "boardBackDistanceStuds": EW.r(-bhi[1], 4), "faceDistanceStuds": EW.r(-blo[1], 4),
            "boardRadiusStuds": EW.r(max(math.hypot(p.x, p.z) for p in board), 4),
            "strapRadiusStuds": EW.r(max(math.hypot(p.x, p.z) for p in rear), 4),
            "strapRearmostStuds": EW.r(max(p.y for p in rear), 4)}


def check_measure(ms):
    errs = []
    if ms["triangles"] > MAX_TRIS:
        errs.append(f"triangles {ms['triangles']} > {MAX_TRIS}")
    if ms["boardBackDistanceStuds"] < MIN_FRONT:
        errs.append(f"board back {ms['boardBackDistanceStuds']} < {MIN_FRONT}")
    if ms["boardRadiusStuds"] > MAX_RADIUS:
        errs.append(f"silhouette radius {ms['boardRadiusStuds']} > {MAX_RADIUS}")
    return errs


def paths(aid):
    return {k: EW.inside_repo(v) for k, v in dict(
        blend=f"assets/source/{aid}.blend", spec=f"assets/specs/{aid}.json", tex=f"assets/export/textures/{aid}",
        prev=f"assets/previews/{aid}/textured", handoff=f"assets/export/handoff/{aid}",
        icons=f"assets/previews/icons/{aid}").items()}


def build_blend(people, out_blend):
    S = SHIELDS[people]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    WL.validate_table(S["mats"])
    for n in S["mats"]:
        mat = bpy.data.materials.new(n)
        if mat.node_tree is None:
            mat.use_nodes = True
    me, strap_from = build_mesh(people)
    twin, _ = build_mesh(people, "Handle twin")
    digest, digest_b = EW.mesh_hash(me), EW.mesh_hash(twin)
    bpy.data.meshes.remove(twin)
    if digest != digest_b:
        raise SystemExit("geometry not deterministic")
    ms = measure(me, strap_from)
    errs = check_measure(ms)
    if errs:
        raise SystemExit(f"MEASURE FAILED: {errs}")
    coll = bpy.data.collections.new(f"WEAPON | {S['name']}")
    scene.collection.children.link(coll)
    root = bpy.data.objects.new(f"ROOT | {S['name']}", None)
    coll.objects.link(root)
    for k, v in (("asset_id", S["id"]), ("eldoria_asset_id", S["id"]), ("eldoria_origin", "grip"),
                 ("eldoria_max_tris", MAX_TRIS), ("eldoria_min_tris", 0), ("eldoria_solid", False),
                 ("eldoria_pivot", "centre of LeftLowerArm"), ("unit_scale", "1 Blender unit = 1 meter")):
        root[k] = v
    obj = bpy.data.objects.new("Handle", me)
    coll.objects.link(obj)
    obj.parent = root
    BW.smart_uv(obj)
    uv = BW.uv_report(me)
    uv.pop("_triIsland", None)
    for m in me.materials:
        e = WL.MATERIALS[m.name]
        WL.build_material(m, e["recipe"], e["metalness"], e["bevel"])
        # viewport / GLB colour: the exporters read the unlinked base colour of the principled node
        m.diffuse_color = (*C.rgb(e["recipe"]["base"]), 1.0)
    BW.setup_cycles(scene)
    qa = C.check_asset(coll, origin="grip", max_tris=MAX_TRIS, min_tris=0, solid=False)
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(out_blend)
    hits = C.scan_blend_for_absolute_paths(out_blend)
    if hits:
        out_blend.unlink()
        raise SystemExit(f"absolute paths in the new .blend (deleted): {hits}")
    return {"measure": ms, "meshSha256": digest, "uv": uv, "qa": {"ok": qa.get("ok"), "issues": qa.get("issues")}}


# ---------------------------------------------------------------- FBX
def check_fbx(path, me, textured, n_mats):
    """Read back: one mesh, no transform, vertices = (x, z, -y) cm, face (Blender -Y) toward file +Z."""
    info = WL.fbx_walk(path)
    raw = [info["raw"][i:i + 3] for i in range(0, len(info["raw"]), 3)]
    want = [(v.co.x * 100, v.co.z * 100, -v.co.y * 100) for v in me.vertices]
    errs = []
    if len(raw) != len(want):
        errs.append(f"vertices {len(raw)} != {len(want)}")
        worst = None
    else:
        worst = max(abs(a - b) for p, q in zip(raw, want) for a, b in zip(p, q))
        if worst > 0.01:
            errs.append(f"vertex deviation {worst} cm")
    lo, hi = box(raw)
    if not hi[2] > -lo[2]:
        errs.append("face is not on file +Z")
    if info["models"] != ["Handle"] or info["lclProps"] or info["unitScaleFactor"] != 1.0:
        errs.append(f"model {info['models']} lcl {info['lclProps']} unit {info['unitScaleFactor']}")
    if info["layerElementUV"] != 1:
        errs.append(f"UV layers {info['layerElementUV']}")
    slots, colours = (1, 0) if textured else (n_mats, 1)
    if len(info["materials"]) != slots or info["layerElementColor"] != colours:
        errs.append(f"materials {info['materials']} colour layers {info['layerElementColor']}")
    if not textured and info["distinctColours"] < n_mats:
        errs.append(f"distinct colours {info['distinctColours']} < {n_mats}")
    return {"rawBboxMinCm": EW.vec(lo, 3), "rawBboxMaxCm": EW.vec(hi, 3),
            "worstVertexDeviationCm": None if worst is None else EW.r(worst, 5), "materials": info["materials"],
            "layerElementUV": info["layerElementUV"], "layerElementColor": info["layerElementColor"],
            "distinctColours": info["distinctColours"], "errors": errs, "pass": not errs}


def one_slot(me):
    for p in me.polygons:
        p.material_index = 0
    while len(me.materials) > 1:
        me.materials.pop(index=-1)


def write_textured(obj, path):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.fbx(
        filepath=str(path), use_selection=True, apply_unit_scale=True, global_scale=1.0, axis_forward="-Z", axis_up="Y",
        add_leaf_bones=False, object_types={"MESH"}, path_mode="STRIP", embed_textures=False, use_mesh_modifiers=True,
        colors_type="NONE", bake_space_transform=True)


def export_fbx(people, out_blend, handoff):
    S = SHIELDS[people]
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    me = obj.data
    for mat in me.materials:
        node = mat.node_tree.nodes["EB principled"].inputs["Base Color"]
        node.default_value = (*C.rgb(WL.MATERIALS[mat.name]["recipe"]["base"]), 1.0)
    handoff.mkdir(parents=True, exist_ok=True)
    vc, tex = handoff / f"{S['id']}.fbx", handoff / f"{S['id']}-textured.fbx"
    VC.export([obj], vc, bake_space_transform=True)
    out = {"vertexColour": {"path": WL.rel(vc), "sha256": WL.sha256(vc), "check": check_fbx(vc, me, False, len(S["mats"]))}}
    one_slot(me)
    write_textured(obj, tex)
    out["textured"] = {"path": WL.rel(tex), "sha256": WL.sha256(tex), "check": check_fbx(tex, me, True, len(S["mats"]))}
    return out


# ---------------------------------------------------------------- previews and icon
def arm_ghost(people):
    """Forearm and hand boxes of the reference rig behind the upright model (render only)."""
    along, across = arm_axes(people)
    rot = Matrix(((across.x, 0, along.x), (0, 1, 0), (across.y, 0, along.y))).to_4x4()
    if rot.determinant() < 0:
        rot = rot @ Matrix.Scale(-1, 4, (1, 0, 0))
    mat = bpy.data.materials.new("PREVIEW | arm")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.42, 0.30, 0.22, 1)
    out = []
    for size, s in ((ARM, 0.0), ((0.984, 1.028, 0.316), HAND_CENTRE)):
        bpy.ops.mesh.primitive_cube_add(size=1)
        o = bpy.context.active_object
        o.data.transform(Matrix.Diagonal((*[c * STUD * 0.985 for c in size], 1)))
        o.data.materials.append(mat)
        o.matrix_world = Matrix.Translation(Vector((along.x, 0, along.y)) * (s * STUD)) @ rot
        out.append(o)
    return out


def previews(people, tex_dir, out_blend, preview_dir):
    S = SHIELDS[people]
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    maps = {role: Path(tex_dir) / f"{S['id']}_{suffix}.png" for role, suffix, *_ in BW.MAPS}
    done = [p for p in BW.render_previews(maps, preview_dir) if not p.stem.startswith("icon-")]
    for p in Path(preview_dir).glob("icon-*.png"):  # posed for blades; the shield icon comes from make_icon
        p.unlink()
    done += WL.render_extra_views(preview_dir, (("rear-three-quarter", (-1.0, 1.0, 0.6)),))
    arm_ghost(people)
    done += WL.render_extra_views(preview_dir, (("worn-rear", (0.0, 1.0, 0.0)), ("worn-three-quarter", (-1.0, 1.0, 0.6))))
    return done


def make_icon(people, tex_dir, out_blend):
    """render_weapon_icon.py unchanged. It zeroes the import rotation, so it gets a posed temporary FBX."""
    S = SHIELDS[people]
    bpy.ops.wm.open_mainfile(filepath=str(out_blend), load_ui=False)
    obj = bpy.data.objects["Handle"]
    pose = Matrix.Rotation(math.radians(8), 4, "Y") @ Matrix.Rotation(math.radians(8), 4, "X") @ \
        Matrix.Rotation(math.radians(-24), 4, "Z")
    obj.data.transform(Matrix.Rotation(math.radians(90), 4, "X") @ pose)
    obj.data.update()
    one_slot(obj.data)
    argv = sys.argv
    with tempfile.TemporaryDirectory(prefix="eldoria-shield-icon-") as tmp:
        fbx = Path(tmp) / "posed.fbx"
        write_textured(obj, fbx)
        try:
            sys.argv = ["render_weapon_icon.py", "--", "--fbx", str(fbx), "--textures", str(tex_dir), "--asset-id", S["id"],
                        "--spin", "0", "--tilt", "0"]
            runpy.run_path(str(HERE / "render_weapon_icon.py"), run_name="icon")
        finally:
            sys.argv = argv


# ---------------------------------------------------------------- spec
def write_spec(people, path, rep):
    S = SHIELDS[people]
    b, ms, roll = rep["build"], rep["build"]["measure"], ROLL[people]
    cx, cy, cz = ms["centreStuds"]
    along, _ = arm_axes(people)
    offset = [EW.r(-cx + 0.0, 4), EW.r(cz, 4), EW.r(cy, 4)]
    w, d, h = ms["sizeStuds"]
    textures = []
    for role, _suffix, cs, channels, slot in BW.MAPS:
        t = rep["textures"][role]
        textures.append({"role": role, "robloxSlot": f"SurfaceAppearance.{slot}", "path": t["path"],
                         "size": [BW.SIZE, BW.SIZE], "bitDepth": 8, "channels": channels, "colourSpace": cs,
                         "sha256": t["sha256"], "tracked": False})
    spec = {
        "id": S["id"], "kind": "WEAPON", "name": S["name"], "category": "weapon", "weaponType": "shield",
        "description": S["text"], "race": people, "status": "wip - model built locally, not uploaded, not imported in Studio",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + local bake + local FBX exports; no Studio import, no upload, no src/ edits, no item row",
        "source": rep["blend"], "sourceSha256": rep["blendSha256"], "generator": "tools/gen/build_shield_set.py",
        "generatorSha256": rep["generatorSha256"], "weaponBakeLibSha256": rep["libSha256"], "license": EW.LICENSE,
        "provenance": "procedural, own design; no concept, game or film reference used, no existing emblem; plain geometric motifs",
        "blenderVersion": bpy.app.version_string, "triangles": ms["triangles"], "vertexCount": ms["vertices"],
        "maxTriangles": MAX_TRIS, "meshCount": 1, "meshName": "Handle", "meshSha256": b["meshSha256"],
        "geometryDeterministic": True, "dimensionsStuds": ms["sizeStuds"],
        "dimensionsNote": "Blender axes (width, depth, height); depth includes the strap loop round the arm",
        "boardSizeStuds": ms["boardSizeStuds"], "measure": ms,
        "expectedMeshSizeStuds": {"robloxAxes": [w, h, d], "axisOrder": "X = width, Y = up, Z = depth"},
        "origin": "centre of the wearer's LeftLowerArm (accessory convention, no blade grip)",
        "forwardAxisBlender": "-Y",
        "frames": {
            "build": "metres, face -Y, up +Z, wearer's left +X, origin = centre of LeftLowerArm",
            "file": "vertices (x, z, -y) in cm, no Lcl transform; face on file +Z (asserted on the file)",
            "predictedRoblox": "(-x, z, y): face -Z, up +Y. PREDICTED, not measured in Studio; if the import is turned by "
                               "180 degrees about Y, negate x and z of the offset"},
        "orientation": {"status": "PREDICTED: face -Z, up +Y in Roblox axes (face -Y, up +Z in Blender)"},
        "mount": {
            "part": "LeftLowerArm",
            "bboxCentreOffsetStuds": {"blender": ms["centreStuds"], "robloxPredicted": offset,
                                      "note": "a MeshPart pivots on its box centre; this is that centre relative to the arm centre, "
                                              "in the UPRIGHT model frame, before the mount roll"},
            "forearmRollBlockDeg": roll["block"], "mountRollDeg": -roll["block"],
            "weldC0": f"CFrame.Angles(0, 0, math.rad({-roll['block']})) * CFrame.new({offset[0]}, {offset[1]}, {offset[2]})",
            "weldNote": "Part0 = LeftLowerArm, Part1 = the MeshPart; PREDICTED, not run in Studio",
            "rollSource": "src/shared/Eldoria/RaceGuard.luau blocks, limb(LeftUpperArm) * limb(LeftLowerArm)",
            "forearmToHandBlenderXZ": EW.vec(along, 4),
            "guard": {"forearmRollSwordGuardDeg": roll["guard"],
                      "tiltOfShieldDeg": EW.r((roll["guard"] - roll["block"] + 180) % 360 - 180, 1),
                      "note": "with the block mount the shield is upright only in the block; in the sword guard it is turned by "
                              "this angle about the look axis (0 = upright). Needs a decision when it is wired up"},
            "scale": "arm box 1.001 x 1.118 x 1.002 studs (r15-reference-rig); scale the mesh with the limb where a race scales it"},
        "envelope": {"boardRadiusStuds": ms["boardRadiusStuds"], "maxRadiusStuds": MAX_RADIUS,
                     "boardBackDistanceStuds": ms["boardBackDistanceStuds"], "minBackDistanceStuds": MIN_FRONT,
                     "faceDistanceStuds": ms["faceDistanceStuds"], "woodenShieldFaceDistanceStuds": 0.777,
                     "note": "the guard and block poses are solved for a disc of radius 1.0 and thickness 0.15; parts of the face lie "
                             "further forward than that disc, weapon clearance there was not re-checked"},
        "materialNames": list(S["mats"]), "metalness": WL.metalness_table(S["mats"]),
        "baseColoursSrgb": {n: WL.MATERIALS[n]["recipe"]["base"] for n in S["mats"]}, "uv": b["uv"], "qa": b["qa"],
        "normalMapConvention": "OpenGL", "mapChecks": rep["checks"], "determinism": rep["determinism"], "textures": textures,
        "exports": {"vertexColourFbx": rep["fbx"]["vertexColour"], "texturedFbx": rep["fbx"]["textured"], "tracked": False},
        "previews": {"textured": rep["previews"], "prepare": f"assets/previews/{S['id']}",
                     "icon": f"assets/previews/icons/{S['id']}", "tracked": False,
                     "renderer": "Eevee (textured views), Cycles (icon); not Roblox rendering"},
        "collision": {"export": False, "note": "worn part: CanCollide, CanTouch and CanQuery off, Massless"},
        "notVerified": ["Studio import (scale, axes, pivot)", "SurfaceAppearance look in Roblox",
                        "weld on real avatars and at race body scales", "weapon clearance of the real silhouette in Lune"],
    }
    path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8")


# ---------------------------------------------------------------- main
def run(people, args):
    S = SHIELDS[people]
    pp = paths(S["id"])
    if args.force:
        for k in ("blend", "spec"):
            pp[k].unlink(missing_ok=True)
        for k in ("tex", "prev", "handoff", "icons"):
            shutil.rmtree(pp[k], ignore_errors=True)
    for k in ("blend", "spec"):
        if pp[k].exists():
            raise SystemExit(f"refusing to overwrite {pp[k]} (use --force)")
    gen_sha = WL.sha256(__file__)
    build = build_blend(people, pp["blend"])
    blend_sha = WL.sha256(pp["blend"])
    final, _headers, checks, determinism = WL.bake_pipeline(pp["blend"], pp["tex"], S["id"], S["mats"], args.single_bake)
    fbx = export_fbx(people, pp["blend"], pp["handoff"])
    shots = previews(people, pp["tex"], pp["blend"], pp["prev"])
    make_icon(people, pp["tex"], pp["blend"])
    if WL.sha256(pp["blend"]) != blend_sha:
        raise SystemExit(".blend changed after save")
    rep = {"build": build, "blend": WL.rel(pp["blend"]), "blendSha256": blend_sha, "checks": checks,
           "determinism": determinism, "fbx": fbx, "previews": [WL.rel(p) for p in shots], "generatorSha256": gen_sha,
           "libSha256": WL.sha256(WL.__file__),
           "textures": {r: {"path": WL.rel(p), "sha256": WL.sha256(p)} for r, p in final.items()}}
    flat = checks["flatNormalTexels"]
    # Only flat-shaded faces must bake to (128, 128, 255). A smooth-shaded one (rounded rim) has interpolated normals, so its
    # deviation is recorded, not judged. No flat-shaded sample at all: not applicable (None).
    dev = {s: [max(abs(a - b) for a, b in zip(d["texel"], (128, 128, 255))) for d in flat["samples"] if d["smooth"] is s]
           for s in (False, True)}
    flat.update({"pass": max(dev[False]) <= 2 if dev[False] else None, "worstFlatShaded": max(dev[False], default=None),
                 "worstSmoothShadedNotJudged": max(dev[True], default=None)})
    failed = [k for k, v in checks.items() if v["pass"] is False]
    write_spec(people, pp["spec"], rep)
    uv = build["uv"]
    if uv["loopsOutside0to1"] or uv["overlappingTrianglePairs"] or uv["degenerateUvTriangles"]:
        failed.append(f"uv {uv}")
    failed += [f"fbx {k}: {v['check']['errors']}" for k, v in fbx.items() if not v["check"]["pass"]]
    if not build["qa"]["ok"]:
        failed.append(f"qa {build['qa']['issues']}")
    print("SHIELD_REPORT " + json.dumps({"id": S["id"], "measure": build["measure"], "checks": checks, "uv": uv}))
    if failed:
        raise SystemExit(f"ASSERTIONS FAILED (outputs kept for review): {failed}")
    print("SHIELD_OK " + S["id"])


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="mise run assets run tools/gen/build_shield_set.py")
    ap.add_argument("--shield", required=True, choices=sorted(SHIELDS))
    for flag in ("--mesh-only", "--force", "--single-bake", "--post"):
        ap.add_argument(flag, action="store_true")
    args = ap.parse_args(argv)
    WL.MATERIALS.update(MATERIALS)
    if args.mesh_only:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        me, strap_from = build_mesh(args.shield)
        ms = measure(me, strap_from)
        print("MESH_ONLY " + json.dumps(ms))
        errs = check_measure(ms)
        if errs:
            raise SystemExit(f"MEASURE FAILED: {errs}")
    elif args.post:
        pp = paths(SHIELDS[args.shield]["id"])
        previews(args.shield, pp["tex"], pp["blend"], pp["prev"])
    else:
        run(args.shield, args)


if __name__ == "__main__":
    main()
