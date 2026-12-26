"""CONCEPT RENDER (design study, not a game asset): dwarf dwellings cut into the cavern wall of the great hall "GrosseHalle".

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/dwarf_rockhouse_concept.py [-- overview nave court plan] [--draft]

Scope: the +x side wall of the great hall, d 178..250 (lava walkway x 65..77 at d 244..250, side door at d 205..215 to the Gruft),
strip x 57..75, hall height 80, the real pillars (x 26 / 50). Numbers come from tools/studio/vr_dwarfhalls.luau (HOUSE, HOUSES, ROOMS,
PILLARS) and tools/studio/vr_strongholds.luau; the clearance zones are those of tests/studio-tools/dwarfhalls.test.luau.
Local frame as in the Studio tools: x to the right, d into the mountain, y up. Blender here: X = x, Y = d, Z = y (1 unit = 1 stud).

Nothing is saved except PNGs in assets/previews/dwarf-rockhouse/ (gitignored): no .blend, no spec, no kit, no export, no upload.
All geometry is simple boxes/prisms with procedural materials; the dwelling is the south corner plot (d 178..202, x 57..75).
The renders use extra "concept" fill light that the game does not have; the plan view is a section at y 8 (labelled CUTAWAY).
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402  (only IM.cycles / IM.REPO: no IM.finish, no L.finalize, no dwarf_kit.build)

OUT = IM.REPO / "assets/previews/dwarf-rockhouse"
DRAFT = "--draft" in sys.argv
ARGV = [a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")] if "--" in sys.argv else []

# ------------------------------------------------------------------------------------------------ numbers from the Studio tools
HALL_D0, HALL_D1, HALL_H, HALL_X = 178.0, 328.0, 80.0, 75.0
PILLAR_X, PILLAR_D = (26.0, 50.0), (184.0, 199.0, 221.0, 236.0)   # the pillars of d 178..250
PLOT = dict(x0=57.0, x1=75.0, d0=178.0, d1=202.0)                 # HOUSE near 57, width 18, depth 24, door at d 202, into -1
ROOM = dict(x0=58.4, x1=74.4, d0=178.6, d1=200.0, y1=16.5)        # clear interior 16.0 x 21.4 x 16.5
ROOF_TOP = 17.5
DOOR = dict(x0=61.7, x1=70.3, y1=12.0, lining=0.25, wedge=0.55)   # 8.6 wide opening (8.1 clear inside the 0.25 linings), 12 high
SIDE_DOOR = dict(d0=205.0, d1=215.0, y1=14.0)
LAVA_Y = -24.0
GALLERY = dict(x0=67.0, d0=202.0, d1=219.0, under=15.5, top=ROOF_TOP)
STAIR = dict(x0=68.8, d_low=239.0, d_top=219.0)                   # 6.2 wide, rail cap inner edge x 69.0 = 6.0 clear, rail outer edge x 68.0
PORTAL = dict(d0=202.8, d1=209.2, y1=31.0, depth=3.0)             # craft-hall portal: shallow blind relief, nothing past x 78
HEAD = 6.0                                                        # head height above a walking surface
ZONES = []                                                        # as in the test: (name, x0, x1, d0, d1)
for sg in (-1, 1):
    for d in (184, 199, 221, 236, 270, 285, 307, 322):
        ZONES.append(("pillar", min(sg * 44, sg * 56), max(sg * 44, sg * 56), d - 6, d + 6))
    ZONES.append(("side door", min(sg * 54, sg * 90), max(sg * 54, sg * 90), 205, 215))
    ZONES.append(("side door", min(sg * 54, sg * 90), max(sg * 54, sg * 90), 291, 301))
    ZONES.append(("spawn point", min(sg * 56, sg * 68), max(sg * 56, sg * 68), 220, 232))
    ZONES.append(("spawn point", min(sg * 56, sg * 68), max(sg * 56, sg * 68), 274, 286))
ZONES.append(("lava walkway", 65, 77, 240, 264))

SOLIDS = []      # collision-relevant parts the concept would add: dict(name, group, x0..y1)
FLOORS = []      # floor slabs: (x0, x1, d0, d1)
PORTAL_PARTS = []  # bounds of the craft-hall portal relief
NEAR_NAVE = []   # everything of the plot that sticks out towards the pillars
CUT = None       # plan mode: section height
TRACK = None     # when a list: every box/prism/frustum bound is appended (portal relief assertion)

# ------------------------------------------------------------------------------------------------ materials
_MATS = {}


def _principled(name, colour, rough=0.8, metal=0.0, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (*colour, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    if emit:
        p.inputs["Emission Color"].default_value = (*emit, 1)
        p.inputs["Emission Strength"].default_value = strength
    return m, p


def _noise_stone(name, c1, c2, rough, scale, bump, cracks=True, bump_scale=2.4, stretch=(1, 1, 1)):
    m, p = _principled(name, c1, rough)
    nt = m.node_tree
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = stretch
    nt.links.new(geo.outputs["Position"], mp.inputs["Vector"])
    n1 = nt.nodes.new("ShaderNodeTexNoise")
    n1.inputs["Scale"].default_value, n1.inputs["Detail"].default_value, n1.inputs["Roughness"].default_value = scale, 8, 0.62
    nt.links.new(mp.outputs[0], n1.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[0].color = 0.3, (*c1, 1)
    ramp.color_ramp.elements[1].position, ramp.color_ramp.elements[1].color = 0.7, (*c2, 1)
    nt.links.new(n1.outputs["Fac"], ramp.inputs[0])
    col = ramp.outputs[0]
    n2 = nt.nodes.new("ShaderNodeTexNoise")
    n2.inputs["Scale"].default_value, n2.inputs["Detail"].default_value = bump_scale, 12
    nt.links.new(mp.outputs[0], n2.inputs["Vector"])
    if cracks:
        vor = nt.nodes.new("ShaderNodeTexVoronoi")
        vor.feature = "DISTANCE_TO_EDGE"
        vor.inputs["Scale"].default_value = scale * 1.5
        nt.links.new(mp.outputs[0], vor.inputs["Vector"])
        cr = nt.nodes.new("ShaderNodeValToRGB")
        cr.color_ramp.elements[0].position, cr.color_ramp.elements[0].color = 0.0, (0.80, 0.80, 0.80, 1)
        cr.color_ramp.elements[1].position, cr.color_ramp.elements[1].color = 0.05, (1, 1, 1, 1)
        nt.links.new(vor.outputs["Distance"], cr.inputs[0])
        mix = nt.nodes.new("ShaderNodeMixRGB")
        mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1.0
        nt.links.new(col, mix.inputs[1])
        nt.links.new(cr.outputs[0], mix.inputs[2])
        col = mix.outputs[0]
    nt.links.new(col, p.inputs["Base Color"])
    b = nt.nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value, b.inputs["Distance"].default_value = bump, 0.3
    nt.links.new(n2.outputs["Fac"], b.inputs["Height"])
    nt.links.new(b.outputs[0], p.inputs["Normal"])
    return m


def _glow(name, colour, strength):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out, em = nt.nodes.new("ShaderNodeOutputMaterial"), nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*colour, 1)
    em.inputs["Strength"].default_value = strength
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    return m


def _floor():
    m, p = _principled("floor", (0.1, 0.095, 0.09), 0.38)
    nt = m.node_tree
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (0.16, 0.16, 0.16)
    nt.links.new(geo.outputs["Position"], mp.inputs["Vector"])
    br = nt.nodes.new("ShaderNodeTexBrick")
    br.inputs["Color1"].default_value = (0.115, 0.108, 0.1, 1)
    br.inputs["Color2"].default_value = (0.075, 0.072, 0.07, 1)
    br.inputs["Mortar"].default_value = (0.02, 0.02, 0.02, 1)
    br.inputs["Mortar Size"].default_value = 0.012
    br.inputs["Brick Width"].default_value, br.inputs["Row Height"].default_value = 1.0, 1.0
    br.offset = 0.0
    nt.links.new(mp.outputs[0], br.inputs["Vector"])
    nt.links.new(br.outputs["Color"], p.inputs["Base Color"])
    return m


def mat(key):
    if key in _MATS:
        return _MATS[key]
    if key == "floor" and CUT is not None:
        m, _ = _principled("plan floor", (0.62, 0.6, 0.57), 0.9)
        _MATS[key] = m
        return m
    if key == "rock":
        m = _noise_stone("rock", (0.045, 0.043, 0.041), (0.092, 0.087, 0.080), 0.93, 0.34, 1.0, True, 1.9, (1, 1, 2.0))
    elif key == "rock2":
        m = _noise_stone("rock lighter", (0.07, 0.066, 0.062), (0.125, 0.117, 0.108), 0.9, 0.5, 0.8, True, 2.6)
    elif key == "trim":
        m = _noise_stone("polished trim", (0.17, 0.155, 0.14), (0.24, 0.22, 0.2), 0.34, 0.9, 0.12, False, 5.0)
    elif key == "slab":
        m = _noise_stone("door slab", (0.17, 0.155, 0.14), (0.24, 0.22, 0.2), 0.45, 1.4, 0.25, False, 4.0)
    elif key == "floor":
        m = _floor()
    elif key == "cut":
        m, _ = _principled("section", (0.5, 0.4, 0.24), 0.9)
    elif key == "bronze":
        m, _ = _principled("bronze", (0.62, 0.36, 0.13), 0.33, 1.0)
    elif key == "gold":
        m, _ = _principled("gold", (0.95, 0.68, 0.2), 0.25, 1.0)
    elif key == "iron":
        m, _ = _principled("dark iron", (0.09, 0.095, 0.105), 0.5, 0.9)
    elif key == "wood":
        m, _ = _principled("wood", (0.30, 0.19, 0.10), 0.7)
    elif key == "wooddark":
        m, _ = _principled("wood dark", (0.15, 0.095, 0.06), 0.7)
    elif key == "linen":
        m, _ = _principled("linen", (0.5, 0.43, 0.32), 0.95)
    elif key == "blanket":
        m, _ = _principled("blanket", (0.26, 0.05, 0.04), 0.95)
    elif key == "rug":
        m, _ = _principled("rug", (0.2, 0.06, 0.05), 0.95)
    elif key == "skin":
        m, _ = _principled("skin", (0.55, 0.36, 0.27), 0.7)
    elif key == "hair":
        m, _ = _principled("beard", (0.5, 0.2, 0.07), 0.9)
    elif key == "cloth":
        m, _ = _principled("figure cloth", (0.06, 0.2, 0.42), 0.9)
    elif key == "warm":
        m = _glow("warm light", (1.0, 0.5, 0.16), 3)
    elif key == "ember":
        m = _glow("ember", (1.0, 0.33, 0.06), 3.5)
    elif key == "blue":
        m, p = _principled("crystal", (0.04, 0.16, 0.7), 0.12, 0.0, (0.06, 0.28, 1.0), 1.6)
        p.inputs["Transmission Weight"].default_value = 0.5
    elif key == "forge":
        m = _glow("forge glow", (1.0, 0.36, 0.08), 1.1)
    elif key == "lava":
        m = _glow("lava", (1.0, 0.3, 0.05), 9)
    elif key == "void":
        m = _glow("void glow", (0.05, 0.1, 0.18), 1.0)
    elif key == "labeldark":
        m = _glow("label dark", (0.02, 0.02, 0.03), 1.0)
    elif key == "label":
        m = _glow("label", (1.0, 0.95, 0.5), 3.0)
    elif key == "swing":
        m = _glow("swing", (1.0, 0.55, 0.15), 4.0)
    elif key == "dark":
        m, _ = _principled("dark", (0.01, 0.01, 0.012), 1.0)
    else:
        raise KeyError(key)
    _MATS[key] = m
    return m


# ------------------------------------------------------------------------------------------------ geometry store
_BM = {}


def bmf(group, key):
    k = (group, key)
    if k not in _BM:
        _BM[k] = bmesh.new()
    return _BM[k]


def _quad(bm, vs, ids):
    try:
        bm.faces.new([vs[i] for i in ids])
    except ValueError:
        pass


def _note(solid, x0, x1, d0, d1, y0, y1):
    """Opt-in collision registration (real bounds) and optional bound tracking."""
    if solid:
        SOLIDS.append(dict(name=solid, x0=x0, x1=x1, d0=d0, d1=d1, y0=y0, y1=y1))
    if TRACK is not None:
        TRACK.append((x0, x1, d0, d1, y0, y1))


def box(x0, x1, d0, d1, y0, y1, key, solid=None, group="main", nave=False):
    """Axis box in the local frame; plan mode cuts everything at CUT and paints the cut face as section."""
    x0, x1 = sorted((x0, x1))
    d0, d1 = sorted((d0, d1))
    y0, y1 = sorted((y0, y1))
    _note(solid, x0, x1, d0, d1, y0, y1)
    if nave:
        NEAR_NAVE.append((solid or key, x0, d0, d1, y0, y1))
    if CUT is not None:
        if y0 >= CUT - 1e-6:
            return
        if y1 > CUT:
            y1 = CUT
            if solid and solid.startswith("plot"):
                key = "cut"
    bm = bmf(group, key)
    vs = [bm.verts.new(p) for p in ((x0, d0, y0), (x1, d0, y0), (x1, d1, y0), (x0, d1, y0),
                                    (x0, d0, y1), (x1, d0, y1), (x1, d1, y1), (x0, d1, y1))]
    for ids in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (3, 0, 4, 7), (1, 2, 6, 5)):
        _quad(bm, vs, ids)


def prism(axis, pts, c0, c1, key, group="main", solid=None):
    """Convex polygon pts [(a, y)] extruded between c0 and c1 along the normal axis ('x' or 'd')."""
    a_lo, a_hi = min(p[0] for p in pts), max(p[0] for p in pts)
    c_lo, c_hi = min(c0, c1), max(c0, c1)
    y_lo, y_hi = min(p[1] for p in pts), max(p[1] for p in pts)
    if axis == "x":
        _note(solid, c_lo, c_hi, a_lo, a_hi, y_lo, y_hi)
    else:
        _note(solid, a_lo, a_hi, c_lo, c_hi, y_lo, y_hi)
    if CUT is not None and min(p[1] for p in pts) >= CUT:
        return
    t = bmesh.new()

    def p3(c, a, y):
        return (c, a, y) if axis == "x" else (a, c, y)
    v0 = [t.verts.new(p3(c0, a, y)) for a, y in pts]
    v1 = [t.verts.new(p3(c1, a, y)) for a, y in pts]
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        _quad(t, v0 + v1, (i, j, n + j, n + i))
    _quad(t, v0, list(range(n)))
    _quad(t, v1, list(range(n)))
    bmesh.ops.recalc_face_normals(t, faces=t.faces)
    _merge(t, group, key)


def _merge(t, group, key):
    bm = bmf(group, key)
    vm = {v: bm.verts.new(v.co) for v in t.verts}
    for f in t.faces:
        try:
            bm.faces.new([vm[v] for v in f.verts])
        except ValueError:
            pass
    t.free()


def frustum(cx, cd, levels, n, key, start=22.5, group="main", rot_sq=False, solid=None):
    """Vertical regular n-gon loft; levels [(y, across-flats width)]. solid = opt-in registration with the real vertex bounds."""
    k = 1 / math.cos(math.pi / n)
    vx, vd = [], []
    for y, w in levels:
        r = w / 2 * k
        for i in range(n):
            vx.append(cx + r * math.cos(math.radians(start) + 2 * math.pi * i / n))
            vd.append(cd + r * math.sin(math.radians(start) + 2 * math.pi * i / n))
    _note(solid, min(vx), max(vx), min(vd), max(vd), min(l[0] for l in levels), max(l[0] for l in levels))
    if CUT is not None:
        return
    t = bmesh.new()
    rings = []
    for y, w in levels:
        r = w / 2 * k
        rings.append([t.verts.new((cx + r * math.cos(math.radians(start) + 2 * math.pi * i / n),
                                   cd + r * math.sin(math.radians(start) + 2 * math.pi * i / n), y)) for i in range(n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            _quad(t, a + b, (i, j, n + j, n + i))
    _quad(t, rings[0], list(range(n)))
    _quad(t, rings[-1], list(range(n)))
    bmesh.ops.recalc_face_normals(t, faces=t.faces)
    _merge(t, group, key)


def blob(cx, cd, cy, rx, rd, ry, seed, key="rock", group="main", rough=0.35, rings=14, segs=22):
    """Noisy rock lump, used to break the straight edges where the carved mass meets the cavern."""
    if CUT is not None:
        return
    t = bmesh.new()
    grid = []
    for i in range(rings + 1):
        th = math.pi * i / rings
        row = []
        for j in range(segs):
            ph = 2 * math.pi * j / segs
            u = Vector((math.sin(th) * math.cos(ph), math.sin(th) * math.sin(ph), math.cos(th)))
            k = 1 + rough * (noise.fractal(u * 1.7 + Vector((seed, seed * 0.7, 0)), 0.5, 2.0, 4) - 0.1)
            row.append(t.verts.new((cx + u.x * rx * k, cd + u.y * rd * k, cy + u.z * ry * k)))
        grid.append(row)
    for i in range(rings):
        for j in range(segs):
            _quad(t, grid[i] + grid[i + 1], (j, (j + 1) % segs, segs + (j + 1) % segs, segs + j))
    bmesh.ops.recalc_face_normals(t, faces=t.faces)
    _merge(t, group, key)


def rock_grid(name, pts_fn, nu, nv, key="rock", group="main"):
    if CUT is not None:
        return
    bm = bmf(group, key)
    vs = [[bm.verts.new(pts_fn(i / (nu - 1), j / (nv - 1))) for j in range(nv)] for i in range(nu)]
    for i in range(nu - 1):
        for j in range(nv - 1):
            _quad(bm, vs[i] + vs[i + 1], (j, nv + j, nv + j + 1, j + 1))


def light(x, d, y, power, colour=(1.0, 0.55, 0.22), radius=0.8, kind="POINT", **kw):
    if CUT is not None and kind == "POINT":
        return None, None
    ld = bpy.data.lights.new("l", kind)
    ld.energy, ld.color = power, colour
    if kind == "POINT":
        ld.shadow_soft_size = radius
    elif kind == "AREA":
        ld.size = radius
    o = bpy.data.objects.new("l", ld)
    o.location = (x, d, y)
    for k, v in kw.items():
        setattr(o, k, v)
    bpy.context.scene.collection.objects.link(o)
    return ld, o


def aim(o, target):
    o.rotation_euler = (Vector(target) - o.location).to_track_quat("-Z", "Y").to_euler()


# ------------------------------------------------------------------------------------------------ wall with openings
def _axis_box(axis, c0, c1, a0, a1, y0, y1, key, **kw):
    if axis == "x":
        box(min(c0, c1), max(c0, c1), a0, a1, y0, y1, key, **kw)
    else:
        box(a0, a1, min(c0, c1), max(c0, c1), y0, y1, key, **kw)


def wall(axis, face, back, a0, a1, y0, y1, holes=(), key="rock", solid=None, group="main", nave=False):
    """A wall slab from `face` (the visible plane) to `back`, with rectangular openings (a0, a1, y0, y1, depth); depth None = through."""
    sgn = 1 if back > face else -1
    holes = [h for h in holes if h[1] > a0 and h[0] < a1 and h[3] > y0 and h[2] < y1]
    acuts = sorted({a0, a1, *[min(max(v, a0), a1) for h in holes for v in h[:2]]})
    ycuts = sorted({y0, y1, *[min(max(v, y0), y1) for h in holes for v in h[2:4]]})
    for aa, ab in zip(acuts, acuts[1:]):
        for ya, yb in zip(ycuts, ycuts[1:]):
            ca, cy = (aa + ab) / 2, (ya + yb) / 2
            hole = next((h for h in holes if h[0] <= ca <= h[1] and h[2] <= cy <= h[3]), None)
            if hole is None:
                _axis_box(axis, face, back, aa, ab, ya, yb, key, solid=solid, group=group, nave=nave)
            elif hole[4] is not None and hole[4] < abs(back - face) - 1e-6:
                _axis_box(axis, face + sgn * hole[4], back, aa, ab, ya, yb, key, solid=solid, group=group, nave=nave and False)


def slab(axis, face, out, proud, a0, a1, y0, y1, key, solid=None, group="main", nave=False):
    """Relief proud of a face (out = +1/-1: the direction that leaves the wall towards the viewer)."""
    _axis_box(axis, face, face + out * proud, a0, a1, y0, y1, key, solid=solid, group=group, nave=nave)


def ring(axis, face, out, proud, a0, a1, y0, y1, w, key, group="main", nave=False):
    """Carved frame around an opening (a0..a1, y0..y1), w wide."""
    slab(axis, face, out, proud, a0 - w, a0, y0, y1 + w, key, group=group, nave=nave)
    slab(axis, face, out, proud, a1, a1 + w, y0, y1 + w, key, group=group, nave=nave)
    slab(axis, face, out, proud, a0, a1, y1, y1 + w, key, group=group, nave=nave)


def runes(axis, face, out, a0, a1, y0, y1, key="gold", step=0.95, group="main"):
    """Little gold rune ticks along a band (recessed band content, 0.15 proud)."""
    a = a0 + 0.5
    i = 0
    while a < a1 - 0.5:
        h = (y1 - y0) * (0.45 + 0.4 * ((i * 7) % 5) / 4)
        slab(axis, face, out, 0.15, a, a + 0.22, y0 + (y1 - y0 - h) / 2, y0 + (y1 - y0 + h) / 2, key, group=group)
        if i % 3 == 1:
            slab(axis, face, out, 0.15, a - 0.1, a + 0.5, (y0 + y1) / 2 - 0.1, (y0 + y1) / 2 + 0.1, key, group=group)
        a += step
        i += 1


def hexwin(axis, face, out, a, y, r, proud=0.3, glow="warm", group="main", nave=False):
    """Carved hexagonal window: trim ring with a lit pane."""
    def hexpts(rad):
        return [(a + rad * math.cos(math.radians(60 * i + 90)), y + rad * math.sin(math.radians(60 * i + 90))) for i in range(6)]
    c0, c1 = face, face + out * proud
    prism(axis, hexpts(r), min(c0, c1), max(c0, c1), "trim", group)
    prism(axis, hexpts(r * 0.62), min(c0, c1 + out * 0.05), max(c0, c1 + out * 0.05), glow, group)
    if nave:
        NEAR_NAVE.append(("hex window", min(c0, c1), a - r, a + r, y - r, y + r))


def lantern(x, d, y, out_dir, power=120, group="main", s=1.0):
    """Bronze lantern with a lit core, hanging in a niche (out_dir is the viewer direction (dx, dd))."""
    box(x - 0.35 * s, x + 0.35 * s, d - 0.35 * s, d + 0.35 * s, y, y + 0.9 * s, "warm", group=group)
    box(x - 0.5 * s, x + 0.5 * s, d - 0.5 * s, d + 0.5 * s, y - 0.12 * s, y, "bronze", group=group)
    box(x - 0.5 * s, x + 0.5 * s, d - 0.5 * s, d + 0.5 * s, y + 0.9 * s, y + 1.05 * s, "bronze", group=group)
    light(x + out_dir[0] * 0.7, d + out_dir[1] * 0.7, y + 0.5, power, radius=0.3)


def brazier(x, d, y0, power=700, group="main", solid=None, tall=4.4):
    """Bronze brazier on a trim pedestal, fire in the bowl (pedestal and bowl are registered when `solid` is given)."""
    box(x - 1.1, x + 1.1, d - 1.1, d + 1.1, y0, y0 + 0.5, "trim", solid=solid, group=group)
    frustum(x, d, [(y0 + 0.5, 1.5), (y0 + tall * 0.55, 0.8), (y0 + tall * 0.7, 1.0), (y0 + tall * 0.78, 2.3), (y0 + tall * 0.9, 2.5)], 8, "bronze",
            group=group, solid=solid)
    frustum(x, d, [(y0 + tall * 0.86, 1.9), (y0 + tall * 1.15, 1.3), (y0 + tall * 1.4, 0.2)], 6, "ember", group=group)
    light(x, d, y0 + tall * 1.2, power, radius=0.7)


def crystal_cluster(x, d, y, normal, seed, power=260, n=5, size=1.0, group="main"):
    """Blue crystals growing out of rock; normal = (nx, nd, ny) direction away from the rock."""
    if CUT is not None:
        return
    rng = np.random.RandomState(seed)
    nvec = Vector(normal).normalized()
    for i in range(n):
        t = bmesh.new()
        k = 6
        L = size * rng.uniform(1.4, 3.2)
        r = size * rng.uniform(0.28, 0.5)
        base = [t.verts.new((r * math.cos(2 * math.pi * j / k), r * math.sin(2 * math.pi * j / k), 0)) for j in range(k)]
        mid = [t.verts.new((r * 0.9 * math.cos(2 * math.pi * j / k), r * 0.9 * math.sin(2 * math.pi * j / k), L * 0.75)) for j in range(k)]
        tip = t.verts.new((0, 0, L))
        for j in range(k):
            jj = (j + 1) % k
            _quad(t, base + mid, (j, jj, k + jj, k + j))
            _quad(t, mid + [tip], (j, jj, k))
        _quad(t, base, list(range(k)))
        bmesh.ops.recalc_face_normals(t, faces=t.faces)
        dirv = (nvec + Vector((rng.uniform(-.5, .5), rng.uniform(-.5, .5), rng.uniform(-.3, .3)))).normalized()
        m = Matrix.Translation((x + rng.uniform(-.6, .6) * size, d + rng.uniform(-.6, .6) * size, y + rng.uniform(-.4, .4) * size)) @ \
            dirv.to_track_quat("Z", "Y").to_matrix().to_4x4()
        bmesh.ops.transform(t, matrix=m, verts=t.verts)
        _merge(t, group, "blue")
    light(x + nvec.x * 1.5, d + nvec.y * 1.5, y + nvec.z * 1.5, power, (0.3, 0.55, 1.0), 0.8)


# ------------------------------------------------------------------------------------------------ the design
def pillars(skip=()):
    for x in PILLAR_X:
        for d in PILLAR_D:
            if (x, d) in skip:
                continue
            box(x - 6, x + 6, d - 6, d + 6, 0, 3.2, "trim")
            box(x - 5.2, x + 5.2, d - 5.2, d + 5.2, 3.2, 4.6, "trim")
            frustum(x, d, [(4.6, 7.4), (5.4, 7.0), (19.5, 7.0), (20.5, 7.5), (21.5, 7.0), (47.0, 7.0), (48.0, 7.5), (49.0, 7.0), (70.0, 7.0), (72.0, 8.0)], 8, "rock2")
            frustum(x, d, [(72.0, 8.0), (75.0, 11.0), (77.0, 11.5)], 8, "trim")
            box(x - 6, x + 6, d - 6, d + 6, 77, 80, "trim")
    for x in PILLAR_X:      # the beams of vr_strongholds: 4 wide, y 73..77, along d
        box(x - 2, x + 2, HALL_D0, 252, 73, 77, "trim")


def hall_shell():
    # floor (visual stand-in for the game floor slabs): one slab, the lava cleft d 244..260 x < 65 is left open
    for rect in ((-35, 75, 170, 244), (65, 75, 244, 260), (-35, 75, 260, 300)):
        x0, x1, d0, d1 = rect
        box(x0, x1, d0, d1, -3, 0, "floor", group="floor")
        FLOORS.append(rect)
    # the lava cleft
    box(-35, 65, 244, 260, LAVA_Y - 2, LAVA_Y, "dark")
    box(-35, 65, 244, 260, LAVA_Y, LAVA_Y + 0.05, "lava")
    for x in (-10, 20, 45):
        light(x, 252, LAVA_Y + 3, 4000, (1.0, 0.33, 0.07), 3)
    box(-35, 65, 243, 244, LAVA_Y, 0, "rock2")
    box(-35, 65, 260, 261, LAVA_Y, 0, "rock2")
    box(64.0, 65.0, 244, 260, LAVA_Y, 0, "rock2")
    # end wall d 178 and the rock behind the side wall
    wall("d", HALL_D0, HALL_D0 - 12, -35, 75, 0, 46, key="rock")
    for i in range(7):
        box(-33 + i * 14, -33 + i * 14 + 2.2, 177.0, HALL_D0, 0, 6, "trim")      # end wall pilasters, low
    box(-35, 76.0, 150, 178.0, 46, 80, "rock")
    # rough upper cavern: displaced grids (wall above 46, ceiling)
    def upper(u, v):
        d = 175 + 130 * u
        y = 46 + 34 * v
        return (HALL_X + 0.8 + 1.8 * (noise.fractal(Vector((d * 0.05, y * 0.06, 3)), 0.5, 2.0, 5) + 0.3) + 2.2 * max(0, v - 0.7), d, y)
    rock_grid("upper wall", upper, 90, 30)

    def ceiling(u, v):
        x = -35 + 125 * u
        d = 170 + 130 * v
        return (x, d, HALL_H - 1.5 - 2.2 * (noise.fractal(Vector((x * 0.06, d * 0.06, 9)), 0.5, 2.0, 5) + 0.3))
    rock_grid("ceiling", ceiling, 70, 70)
    # wall: x 75..95, the side door to the Gruft (d 205..215, 14 high), shallow niches and the craft-hall portal
    holes = [(SIDE_DOOR["d0"], SIDE_DOOR["d1"], 0, SIDE_DOOR["y1"], None),
             (SIDE_DOOR["d0"] - 4.2, SIDE_DOOR["d0"] - 3.0, 7, 9.4, 0.7), (SIDE_DOOR["d1"] + 3.0, SIDE_DOOR["d1"] + 4.2, 7, 9.4, 0.7),
             (STAIR["d_low"] - 2.8, STAIR["d_low"] - 1.2, 5.6, 8.0, 0.7)]       # recessed lamp niche beside the stair
    wall("x", HALL_X, HALL_X + 20, 176, 300, 0, 46, holes=holes + craft_portal_holes(), key="rock")
    box(HALL_X + 8, HALL_X + 9, SIDE_DOOR["d0"], SIDE_DOOR["d1"], 0, SIDE_DOOR["y1"], "void")


def craft_portal_holes():
    return [(PORTAL["d0"], PORTAL["d1"], ROOF_TOP, PORTAL["y1"], PORTAL["depth"])]


def side_door():
    o = -1   # towards the nave
    d0, d1, h = SIDE_DOOR["d0"], SIDE_DOOR["d1"], SIDE_DOOR["y1"]
    # polished jambs and a stepped trapezoid crown below the gallery (crown top 15.2 < gallery underside 15.5)
    slab("x", HALL_X, o, 0.35, d0 - 0.9, d0, 0, h + 0.4, "trim", nave=False)
    slab("x", HALL_X, o, 0.35, d1, d1 + 0.9, 0, h + 0.4, "trim")
    prism("x", [(d0 - 0.9, h), (d1 + 0.9, h), (d1 - 0.5, h + 1.2), (d0 + 0.5, h + 1.2)], HALL_X - 0.6, HALL_X, "trim")
    slab("x", HALL_X, o, 0.9, d0 + 0.5, d1 - 0.5, h + 1.2, h + 1.25, "trim")
    # rune band on the lintel stone (below the gallery)
    box(HALL_X - 0.2, HALL_X, d0 - 0.9, d1 + 0.9, h + 0.4, h + 1.2, "dark")
    runes("x", HALL_X, o, d0 + 0.5, d1 - 0.5, h + 0.4, h + 1.2)
    # threshold step, in the reveal
    box(HALL_X, HALL_X + 1.4, d0, d1, 0, 0.5, "trim")
    # wall lamps in niches left and right (no brazier on the floor: that zone must stay free)
    for dc in (d0 - 3.6, d1 + 3.6):
        ring("x", HALL_X, o, 0.3, dc - 0.6, dc + 0.6, 7, 9.4, 0.3, "trim")
        lantern(HALL_X + 0.3, dc, 7.6, (-1, 0), 160)
    light(HALL_X + 3, (d0 + d1) / 2, 6, 700, (1.0, 0.45, 0.16), 1.5)   # glow from the Gruft stair
    crystal_cluster(HALL_X + 6.8, d0 + 1.5, 0.9, (0, 0.3, 1), 5, 160, 3, 0.7)
    crystal_cluster(HALL_X + 6.8, d1 - 1.5, 0.9, (0, -0.3, 1), 6, 160, 3, 0.7)


def dwelling():
    """The south corner plot: a dwelling cut into the mountain. Plot x 57..75, d 178..202."""
    x0, x1 = PLOT["x0"], PLOT["x1"]
    d0, d1 = PLOT["d0"], PLOT["d1"]
    rx0, rx1, rd0, rd1, ry1 = ROOM["x0"], ROOM["x1"], ROOM["d0"], ROOM["d1"], ROOM["y1"]
    H = ROOF_TOP
    # ----- nave facade (x = 57, faces -x): flush rock, three depth planes
    slits = [(181.3, 182.7, 6.5, 13.6, None), (197.3, 198.7, 6.5, 13.6, None)]
    niches = [(184.2, 185.8, 3.0, 7.6, 0.7), (194.2, 195.8, 3.0, 7.6, 0.7)]
    portal = [(187.2, 192.8, 0.0, 12.6, 0.9)]
    rune_band = [(181.0, 199.0, 14.6, 15.8, 0.3)]
    wall("x", x0, rx0, d0, rd1, 0, H, holes=slits + niches + portal + rune_band, key="rock", solid="plot nave wall")
    # polished frames, slit reveals, blind portal: stepped lintel + slab door
    for a, b, ya, yb, dp in slits:
        ring("x", x0, -1, 0.45, a, b, ya, yb, 0.5, "trim", nave=True)
        slab("x", x0, -1, 0.45, a - 0.5, b + 0.5, ya - 0.5, ya, "trim", nave=True)
    for a, b, ya, yb, dp in niches:
        ring("x", x0, -1, 0.35, a, b, ya, yb, 0.35, "trim", nave=True)
        box(x0 + 0.1, x0 + 0.7, a + 0.3, b - 0.3, ya, ya + 0.15, "trim")
        lantern(x0 + 0.35, (a + b) / 2, ya + 0.15, (-1, 0), 90, s=0.85)
    ring("x", x0, -1, 0.5, 187.2, 192.8, 0.0, 12.6, 0.7, "trim", nave=True)
    slab("x", x0, -1, 0.25, 186.5, 193.5, 0, 1.3, "trim", nave=True)                    # plinth
    prism("x", [(186.5, 12.6), (193.5, 12.6), (192.3, 14.0), (187.7, 14.0)], x0 - 0.5, x0, "trim")  # trapezoid lintel
    box(x0 + 0.5, x0 + 0.9, 187.6, 192.4, 0.1, 12.2, "slab")                           # blind stone slab door, set back
    for k in range(3):                                                                  # carved slab panels
        box(x0 + 0.4, x0 + 0.5, 188.0, 192.0, 1.0 + k * 3.7, 3.6 + k * 3.7, "trim")
    box(x0 + 0.3, x0 + 0.5, 189.7, 190.3, 5.2, 7.2, "gold")                            # bronze handle plate
    runes("x", x0 - 0.3, -1, 181.0, 199.0, 14.9, 15.5, "gold", 0.9)
    ring("x", x0, -1, 0.3, 181.0, 199.0, 14.6, 15.8, 0.3, "trim", nave=True)
    hexwin("x", x0, -1, 185.0, 11.4, 1.35, 0.3, nave=True)
    hexwin("x", x0, -1, 195.0, 11.4, 1.35, 0.3, nave=True)
    # relief bands and corner pilasters
    slab("x", x0, -1, 0.5, d0 + 0.2, d1, 0, 1.2, "trim", nave=True)                     # plinth band
    slab("x", x0, -1, 0.4, d0 + 0.6, d0 + 1.8, 1.2, 16.0, "trim", nave=True)           # pilasters
    slab("x", x0, -1, 0.4, d1 - 1.8, d1, 1.2, 16.0, "trim", nave=True)
    slab("x", x0, -1, 0.65, d0 + 0.2, d1, 16.1, H, "trim", nave=True)                   # cornice
    slab("x", x0, -1, 0.45, d0 + 1.8, d1 - 1.8, 16.1, 16.45, "gold", nave=True)         # thin bronze inlay under the cornice
    # ----- court return (d = 202, faces +d): the dwelling door, deep reveal
    door_hole = (DOOR["x0"], DOOR["x1"], 0.0, DOOR["y1"], None)
    frame_hole = (DOOR["x0"] - 0.8, DOOR["x1"] + 0.8, 0.0, DOOR["y1"] + 1.0, 0.7)
    lamp_niche = (65.2, 66.8, 13.9, 15.5, 0.6)
    band = (59.0, 73.0, 15.6, 16.5, 0.3)
    wall("d", d1, rd1, x0, x1, 0, H, holes=[door_hole, frame_hole, lamp_niche, band], key="rock", solid="plot court wall")
    # polished lining of the reveal, threshold step, stepped trapezoid crown
    lin = DOOR["lining"]
    box(DOOR["x0"], DOOR["x0"] + lin, rd1, d1 - 0.7, 0, DOOR["y1"], "trim", solid="plot door lining")
    box(DOOR["x1"] - lin, DOOR["x1"], rd1, d1 - 0.7, 0, DOOR["y1"], "trim", solid="plot door lining")
    box(DOOR["x0"], DOOR["x1"], rd1, d1 - 0.7, 0, 0.45, "trim")                        # threshold step in the reveal
    box(DOOR["x0"] - 0.8, DOOR["x1"] + 0.8, d1 - 0.7, d1, 0, 0.45, "trim")
    wd = DOOR["wedge"]
    prism("d", [(DOOR["x0"], 10.6), (DOOR["x0"], 12.0), (DOOR["x0"] + wd, 12.0)], rd1, d1 - 0.7, "trim")            # corbel wedges: door top
    prism("d", [(DOOR["x1"], 10.6), (DOOR["x1"] - wd, 12.0), (DOOR["x1"], 12.0)], rd1, d1 - 0.7, "trim")
    box(DOOR["x0"], DOOR["x1"], rd1, d1 - 0.7, DOOR["y1"] - 0.05, DOOR["y1"] + 0.3, "trim")
    ring("d", d1, 1, 0.45, DOOR["x0"] - 0.8, DOOR["x1"] + 0.8, 0.0, DOOR["y1"] + 1.0, 0.9, "trim")
    prism("d", [(DOOR["x0"] - 1.7, DOOR["y1"] + 1.9), (DOOR["x1"] + 1.7, DOOR["y1"] + 1.9), (DOOR["x1"] + 0.9, DOOR["y1"] + 2.7),
                (DOOR["x0"] - 0.9, DOOR["y1"] + 2.7)], d1, d1 + 0.7, "trim")      # stepped crown
    slab("d", d1, 1, 0.5, DOOR["x0"] - 2.4, DOOR["x0"] - 1.6, 0.0, 13.0, "trim")     # outer pilasters
    slab("d", d1, 1, 0.5, DOOR["x1"] + 1.6, DOOR["x1"] + 2.4, 0.0, 13.0, "trim")
    slab("d", d1, 1, 0.55, x0, x1, 0, 1.2, "trim")                                      # plinth band
    slab("d", d1, 1, 0.7, x0, x1, 16.9, H, "trim")                                      # cornice
    ring("d", d1, 1, 0.3, 59.0, 73.0, 15.6, 16.5, 0.25, "trim")
    runes("d", d1 - 0.3, 1, 59.0, 73.0, 15.8, 16.3, "gold", 0.85)
    ring("d", d1 - 0.6, 1, 0.3, 65.2, 66.8, 13.9, 15.5, 0.3, "trim")
    lantern(66.0, d1 - 0.35, 14.0, (0, 1), 260)
    # stone slab door leaf, ajar (concept views) or open 90 degrees against the nave-side wall (plan)
    leaf(open_deg=90.0 if CUT is not None else 38.0)
    # braziers flanking the door: pedestal only is collision, both outside the side door zone (d >= 205)
    for bx in (59.6, 72.4):
        brazier(bx, d1 + 1.7, 0, 900, solid="door brazier", tall=5.0)
    # ----- side wall and back wall of the room, floor, roof
    box(rx1, x1, d0, rd1, 0, H, "rock", solid="plot east wall")
    box(x0, x1, d0, rd0, 0, H, "rock", solid="plot back wall")
    box(rx0, rx1, rd0, rd1, -0.3, 0, "floor", group="floor")
    box(x0, x1, d0, d1, ry1, H, "rock", solid="plot roof")
    # ----- interior (furniture): bed, hearth + chimney, table + stool, shelf, chest, rug
    furniture(rx0, rx1, rd0, rd1, ry1)
    # ----- upper tier: set-back faces, terrace on the roof (y 17.5), windows, vent, relief
    upper_tier()
    # lights inside
    light(66.0, 188.0, 12.0, 1400, (1.0, 0.58, 0.28), 1.2)


def leaf(open_deg):
    """Stone slab leaf, hinge at x 61.3 (inside the reveal pocket), 9.0 wide, 0.8 thick, 11.6 high."""
    w, t, h = 9.0, 0.8, 11.6
    px, pd = 61.3, 200.4
    ang = math.radians(open_deg)
    for key, scale, dz0, dz1 in (("slab", 1.0, 0.0, h),):
        pts = []
        # leaf rectangle in its own frame: u along the leaf (0..w), v across (-t/2..t/2); closed: u = +x, v = d
        corners = [(0, -t / 2), (w, -t / 2), (w, t / 2), (0, t / 2)]
        for u, v in corners:
            # rotate into the room (towards -d): closed leaf lies along +x; opening turns it towards -d
            rx = px + u * math.cos(ang) - v * math.sin(ang) * -1
            rd = pd - u * math.sin(ang) + v * math.cos(ang)
            pts.append((rx, rd))
        xs, ds = [p[0] for p in pts], [p[1] for p in pts]
        if CUT is None:
            t_bm = bmesh.new()
            v0 = [t_bm.verts.new((p[0], p[1], 0.05)) for p in pts]
            v1 = [t_bm.verts.new((p[0], p[1], h)) for p in pts]
            for i in range(4):
                j = (i + 1) % 4
                _quad(t_bm, v0 + v1, (i, j, 4 + j, 4 + i))
            _quad(t_bm, v0, [0, 1, 2, 3])
            _quad(t_bm, v1, [0, 1, 2, 3])
            bmesh.ops.recalc_face_normals(t_bm, faces=t_bm.faces)
            _merge(t_bm, "main", "slab")
            # bronze studs on the leaf
            for k in range(3):
                for m in range(2):
                    u = w * (0.3 + 0.4 * m)
                    c = (px + u * math.cos(ang) - (t / 2 + 0.08) * math.sin(ang) * -1, pd - u * math.sin(ang) + (t / 2 + 0.08) * math.cos(ang))
                    box(c[0] - 0.25, c[0] + 0.25, c[1] - 0.25, c[1] + 0.25, 2.5 + k * 3.2, 3.0 + k * 3.2, "bronze")
        else:
            t_bm = bmesh.new()
            v0 = [t_bm.verts.new((p[0], p[1], 0.05)) for p in pts]
            v1 = [t_bm.verts.new((p[0], p[1], CUT)) for p in pts]
            for i in range(4):
                j = (i + 1) % 4
                _quad(t_bm, v0 + v1, (i, j, 4 + j, 4 + i))
            _quad(t_bm, v0, [0, 1, 2, 3])
            _quad(t_bm, v1, [0, 1, 2, 3])
            bmesh.ops.recalc_face_normals(t_bm, faces=t_bm.faces)
            _merge(t_bm, "main", "swing")
        # the clearance test uses the leaf as the game builds it: open 90 degrees against the nave-side jamb
        SOLIDS.append(dict(name="plot door leaf", x0=px - t / 2, x1=px + t / 2, d0=pd - w, d1=pd + t / 2, y0=0, y1=h, open_deg=90.0))


def furniture(rx0, rx1, rd0, rd1, ry1):
    """Floor plan inside the room 16.0 x 21.4: bed on the nave wall, hearth in the back wall, table, shelf on the east wall, chest."""
    g = "interior"
    # bed (nave wall, back)
    box(rx0, rx0 + 4.6, rd0, rd0 + 8.2, 0, 1.4, "wood", solid="plot bed", group=g)
    box(rx0 + 0.2, rx0 + 4.4, rd0 + 0.3, rd0 + 8.0, 1.4, 2.1, "linen", group=g)
    box(rx0 + 0.2, rx0 + 4.4, rd0 + 3.8, rd0 + 8.0, 2.1, 2.4, "blanket", group=g)
    box(rx0 + 0.4, rx0 + 4.2, rd0 + 0.4, rd0 + 2.0, 2.1, 2.7, "linen", group=g)
    box(rx0, rx0 + 4.6, rd0, rd0 + 0.4, 1.4, 4.2, "wooddark", group=g)
    # hearth with chimney (back wall, east of the centre line so the room keeps its clear middle)
    hx0, hx1 = 67.4, 72.6
    box(hx0, hx0 + 1.3, rd0, rd0 + 2.2, 0, 4.4, "trim", solid="plot hearth", group=g)
    box(hx1 - 1.3, hx1, rd0, rd0 + 2.2, 0, 4.4, "trim", solid="plot hearth", group=g)
    box(hx0 - 0.2, hx1 + 0.2, rd0, rd0 + 2.4, 4.4, 5.3, "trim", solid="plot hearth", group=g)
    box(hx0 + 0.6, hx1 - 0.6, rd0, rd0 + 1.4, 5.3, ry1, "rock", solid="plot hearth", group=g)
    box(hx0 + 1.3, hx1 - 1.3, rd0, rd0 + 0.5, 0, 3.6, "ember", group=g)
    light((hx0 + hx1) / 2, rd0 + 1.4, 1.8, 500, (1.0, 0.45, 0.14), 0.6)
    # table, stool, cups
    box(66.8, 71.2, 187.4, 190.8, 2.5, 2.9, "wood", solid="plot table", group=g)
    for tx in (67.1, 70.6):
        for td in (187.7, 190.4):
            box(tx - 0.2, tx + 0.2, td - 0.2, td + 0.2, 0, 2.5, "wooddark", group=g)
    box(68.3, 69.7, 185.4, 186.8, 0, 1.7, "wood", solid="plot stool", group=g)
    box(67.5, 68.0, 188.7, 189.2, 2.9, 3.5, "gold", group=g)
    box(69.8, 70.3, 189.5, 190.0, 2.9, 3.5, "gold", group=g)
    # shelf on the east wall
    box(rx1 - 1.2, rx1, 183.0, 196.0, 0, 7.2, "wooddark", solid="plot shelf", group=g)
    for yy in (0.4, 2.6, 4.8):
        box(rx1 - 1.2, rx1, 183.0, 196.0, yy, yy + 0.3, "wood", group=g)
        for k in range(4):
            box(rx1 - 1.0, rx1 - 0.3, 183.6 + k * 3.2, 185.2 + k * 3.2, yy + 0.3, yy + 1.5, "iron" if k % 2 else "linen", group=g)
    # chest by the door (east side of the door, outside the leaf swing)
    box(71.2, 74.0, 196.8, 199.4, 0, 1.6, "wood", solid="plot chest", group=g)
    box(71.1, 74.1, 196.7, 199.5, 1.6, 2.3, "wooddark", group=g)
    box(72.3, 72.9, 196.6, 196.8, 1.2, 2.0, "gold", group=g)
    # rug
    box(63.2, 70.0, 191.6 - 7.0, 191.6 - 3.0, 0.02, 0.1, "rug", group=g) if False else box(62.6, 66.0, 181.5, 188.0, 0.02, 0.1, "rug", group=g)
    # lamp on a wall bracket
    lantern(rx0 + 0.5, 193.0, 8.0, (1, 0), 80, group=g)


def upper_tier():
    """Above y 17.5: roof terrace with parapet, set-back faces with windows, blind portal and the hearth vent; relief only."""
    g = "upper"
    H = ROOF_TOP
    # terrace parapet along the nave edge and the court edge (not over the gallery: that is its own slab)
    for a0, a1 in ((178.0, 202.0),):
        box(56.7, 57.5, a0, a1, H, H + 1.9, "trim", group=g, nave=True, solid="terrace parapet")
        for dd in np.arange(a0 + 1.0, a1, 3.0):
            box(56.55, 57.65, dd, dd + 0.8, H, H + 2.5, "trim", group=g, nave=True, solid="terrace parapet")
    box(57.0, 67.0, 201.2, 202.0, H, H + 1.9, "trim", group=g, solid="terrace parapet")
    # tier 2: x 63..75, d 178..198, y 17.5..33; faces at x = 63 (towards the nave) and d = 198 (towards the court/gallery)
    t2 = [(181.0, 182.4, 21.5, 30.0, None), (186.6, 188.0, 21.5, 30.0, None), (196.0, 197.4, 21.5, 30.0, None)]
    n2 = [(190.0, 194.0, H, 27.0, 1.0)]
    wall("x", 63.0, 75.0, 178.0, 198.0, H, 33.0, holes=[h for h in t2[:2]] + n2 + [(179.0, 180.4, 26.6, 28.4, 0.5)], key="rock", group=g)
    for a, b, ya, yb, dp in t2[:2]:
        ring("x", 63.0, -1, 0.35, a, b, ya, yb, 0.4, "trim", group=g)
    ring("x", 63.0, -1, 0.4, 190.0, 194.0, H, 27.0, 0.6, "trim", group=g)
    prism("x", [(189.4, 27.0), (194.6, 27.0), (193.6, 28.2), (190.4, 28.2)], 62.5, 63.0, "trim", g)
    box(63.4, 63.8, 190.4, 193.6, H, 26.6, "slab", group=g)
    runes("x", 62.7, -1, 189.6, 194.4, 28.6, 29.4, "gold", 0.8, g)
    hexwin("x", 63.0, -1, 196.7, 25.0, 1.3, 0.3, group=g)
    # hearth vent: bronze hood where the flue leaves the rock, a little ember glow
    box(62.4, 63.0, 179.0, 180.4, 25.8, 29.2, "bronze", group=g)
    box(62.3, 62.5, 179.15, 180.25, 26.2, 27.2, "ember", group=g)
    box(62.3, 62.5, 179.15, 180.25, 27.8, 28.6, "ember", group=g)
    light(61.0, 179.7, 27.0, 120, (1.0, 0.4, 0.12), 0.4)
    slab("x", 63.0, -1, 0.7, 178.0, 198.0, 32.0, 33.0, "trim", group=g)                 # cornice
    slab("x", 63.0, -1, 0.4, 178.0, 198.0, 17.5, 18.4, "trim", group=g)                 # skirting
    # court-facing face of tier 2 at d = 198: blind portal, hex window, lamp
    wall("d", 198.0, 178.0, 63.0, 75.0, H, 33.0, holes=[(66.0, 72.0, H, 28.0, 1.0), (68.7, 69.3, 29.4, 31.4, 0.4)], key="rock", group=g)
    ring("d", 198.0, 1, 0.4, 66.0, 72.0, H, 28.0, 0.6, "trim", group=g)
    prism("d", [(65.4, 28.0), (72.6, 28.0), (71.4, 29.4), (66.6, 29.4)], 198.0, 198.5, "trim", g)
    box(66.5, 71.5, 197.0, 197.4, H, 27.5, "slab", group=g)
    hexwin("d", 198.0, 1, 69.0, 31.0, 1.0, 0.3, group=g)
    slab("d", 198.0, 1, 0.7, 63.0, 75.0, 32.0, 33.0, "trim", group=g)
    lantern(66.4, 198.4, 18.3, (0, 1), 120, group=g, s=0.9)
    lantern(71.6, 198.4, 18.3, (0, 1), 120, group=g, s=0.9)
    # tier 3: x 69..75, d 178..194, y 33..45, and the rock above it; two slits, a niche, rune band
    wall("x", 69.0, 75.0, 178.0, 194.0, 33.0, 45.0, holes=[(183.0, 184.4, 36.0, 42.0, None), (188.0, 189.4, 36.0, 42.0, None)], key="rock", group=g)
    ring("x", 69.0, -1, 0.3, 183.0, 184.4, 36.0, 42.0, 0.4, "trim", group=g)
    ring("x", 69.0, -1, 0.3, 188.0, 189.4, 36.0, 42.0, 0.4, "trim", group=g)
    slab("x", 69.0, -1, 0.6, 178.0, 194.0, 44.0, 45.0, "trim", group=g)
    runes("x", 68.8, -1, 179.0, 193.0, 34.0, 35.0, "gold", 0.9, g)
    # raw rock climbs from tier 3 into the cavern wall
    for i, (cx, cd, cy, rx, rd, ry) in enumerate(((69, 186, 47, 9, 14, 6), (68, 178, 40, 7, 6, 9), (72, 202, 40, 8, 8, 10), (66, 199, 30, 5, 4, 5),
                                                    (60, 176.5, 34, 6, 3, 17), (72, 190, 51, 9, 14, 7), (62, 174, 60, 14, 6, 14))):
        blob(cx, cd, cy, rx, rd, ry, 11 + i, "rock", g)
    for i, (cx, cd, cy, rx, rd, ry) in enumerate(((59.5, 179.5, 19.2, 3.0, 2.6, 2.4), (60.5, 195.5, 18.6, 2.4, 2.0, 1.6), (61.0, 188.0, 18.2, 1.6, 1.8, 1.0))):
        blob(cx, cd, cy, rx, rd, ry, 70 + i, "rock", g)
    # crystals in the cracks
    crystal_cluster(62.2, 183.0, 39.0, (-1, 0.1, 0.4), 21, 420, 5, 1.0, g)
    crystal_cluster(70.0, 200.4, 44.0, (-0.4, 1, 0.3), 22, 300, 4, 0.9, g)


def gallery_and_stair():
    """Rock-cut gallery ledge over the side door (underside y 15.5), parapet, corbels, stair on the wall, craft-hall portal."""
    global TRACK
    g = "upper"
    gx0, d0, d1, under, top = GALLERY["x0"], GALLERY["d0"], GALLERY["d1"], GALLERY["under"], GALLERY["top"]
    box(gx0, HALL_X, d0, d1, under, top, "rock2", group=g)
    # trim edge, parapet with posts, bronze rail
    box(gx0 - 0.5, gx0 + 0.1, d0, d1, under - 0.2, top, "trim", group=g)
    box(gx0 - 0.1, gx0 + 0.5, d0, d1, top, top + 1.5, "rock2", group=g, solid="gallery parapet")
    box(gx0 - 0.2, gx0 + 0.7, d0, d1, top + 1.5, top + 1.8, "trim", group=g, solid="gallery parapet")
    for dd in np.arange(d0 + 0.5, d1, 2.9):
        box(gx0 - 0.4, gx0 + 0.9, dd, dd + 0.8, top, top + 2.7, "trim", group=g, solid="gallery parapet")
        box(gx0 - 0.3, gx0 + 0.8, dd + 0.1, dd + 0.7, top + 2.7, top + 3.0, "bronze", group=g)
    # corbels under the ledge (stepped), clear of the side door crown
    for dc in (203.8, 216.2):
        for k in range(3):
            box(HALL_X - 2.4 - k * 1.5, HALL_X, dc - 0.7, dc + 0.7, under - 1.2 - (2 - k) * 0.9, under - 0.2 - k * 0.0, "trim", group=g)
    # craft-hall portal in the wall above the ledge: shallow blind relief (recess to x 78), two flat engaged columns (<= 1.0 proud),
    # stepped trapezoid lintel, wall cressets (<= 1.0 proud), chimney vent. d 213..219 (the landing) stays free of relief.
    pd0, pd1, py1 = PORTAL["d0"], PORTAL["d1"], PORTAL["y1"]
    pc = (pd0 + pd1) / 2
    TRACK = []
    box(HALL_X + 2.4, HALL_X + 2.7, pd0, pd1, ROOF_TOP + 0.7, py1 - 2.0, "forge", group=g)     # forge glow on the back of the recess
    for dd in (pd0 + 1.4, pc, pd1 - 1.4):
        frustum(HALL_X + 1.6, dd, [(ROOF_TOP, 1.1), (ROOF_TOP + 1.0, 0.9), (py1 - 2.4, 0.9), (py1 - 1.6, 1.2)], 6, "iron", 0, g)
    box(HALL_X + 1.5, HALL_X + 2.6, pd0 + 0.8, pd1 - 0.8, py1 - 1.6, py1 - 0.4, "bronze", group=g)
    box(HALL_X + 1.8, HALL_X + 2.6, pd0 + 1.2, pd1 - 1.2, ROOF_TOP, ROOF_TOP + 0.7, "ember", group=g)
    light(HALL_X + 1.0, pc, 23.0, 900, (1.0, 0.42, 0.12), 2.0)
    for dc in (pd0 - 1.3, pd1 + 1.3):          # flat engaged columns: hexagon centred on the wall plane, 1.0 proud
        frustum(HALL_X, dc, [(ROOF_TOP, 2.0), (ROOF_TOP + 0.8, 1.6), (py1 - 1.2, 1.6), (py1 - 0.5, 2.0), (py1, 2.0)], 6, "trim", 30, g, solid="portal column")
    slab("x", HALL_X, -1, 0.8, pd0 - 3.2, pd1 + 3.2, py1, py1 + 1.2, "trim", group=g)
    prism("x", [(pd0 - 2.5, py1 + 1.2), (pd1 + 2.5, py1 + 1.2), (pd1 + 1.0, py1 + 2.6), (pd0 - 1.0, py1 + 2.6)], HALL_X - 1.0, HALL_X, "trim", g)
    runes("x", HALL_X - 0.8, -1, pd0 - 2.0, pd1 + 2.0, py1 + 0.1, py1 + 1.1, "gold", 0.9, g)
    ring("x", HALL_X, -1, 0.5, pd0, pd1, ROOF_TOP, py1, 0.5, "trim", group=g)
    # forge furniture hint: anvil silhouette
    box(HALL_X + 1.0, HALL_X + 2.4, pc - 2.0, pc + 2.0, ROOF_TOP, ROOF_TOP + 1.6, "iron", group=g)
    box(HALL_X + 1.4, HALL_X + 2.2, pc - 1.4, pc + 1.4, ROOF_TOP + 1.6, ROOF_TOP + 2.1, "iron", group=g)
    # wall cressets flanking the portal (no floor braziers on the ledge): bracket + bowl + fire, 1.0 proud, above head height
    for dd in (pd0 - 3.4, pd1 + 3.2):
        box(HALL_X - 1.0, HALL_X, dd - 0.15, dd + 0.15, ROOF_TOP + 3.3, ROOF_TOP + 3.6, "iron", group=g, solid="cresset")
        box(HALL_X - 1.0, HALL_X - 0.1, dd - 0.45, dd + 0.45, ROOF_TOP + 3.6, ROOF_TOP + 4.2, "bronze", group=g, solid="cresset")
        box(HALL_X - 0.85, HALL_X - 0.25, dd - 0.3, dd + 0.3, ROOF_TOP + 4.2, ROOF_TOP + 4.7, "ember", group=g)
        light(HALL_X - 1.2, dd, ROOF_TOP + 4.9, 500, radius=0.5)
    # chimney vent above the portal: a slot with bronze louvres and a glow, soot above it
    box(HALL_X - 0.4, HALL_X + 3.0, pc - 2.0, pc + 2.0, 34.5, 47.0, "dark", group=g)
    for k in range(6):
        box(HALL_X - 0.6, HALL_X - 0.2, pc - 1.8, pc + 1.8, 35.0 + k * 1.1, 35.5 + k * 1.1, "bronze", group=g)
    slab("x", HALL_X, -1, 0.7, pc - 2.7, pc + 2.7, 33.8, 34.5, "trim", group=g)
    slab("x", HALL_X, -1, 0.5, pc - 2.7, pc - 2.2, 34.5, 47.0, "trim", group=g)
    slab("x", HALL_X, -1, 0.5, pc + 2.2, pc + 2.7, 34.5, 47.0, "trim", group=g)
    light(HALL_X - 1.0, pc, 39.0, 400, (1.0, 0.38, 0.1), 0.5)
    PORTAL_PARTS[:] = TRACK
    TRACK = None
    # the stair: rock-cut flight on the wall, x 68.8..75, rising towards -d to meet the ledge at d 219 (solid under the treads)
    sx0, dl, dt = STAIR["x0"], STAIR["d_low"], STAIR["d_top"]
    n = 35
    rise, run = top / n, (dl - dt) / n
    for i in range(n):
        da, db = dl - (i + 1) * run, dl - i * run
        box(sx0, HALL_X, da, db, 0, (i + 1) * rise, "rock2", solid="stair block" if i % 7 == 0 else None, group="main")
        box(sx0, HALL_X, da, db, (i + 1) * rise - 0.12, (i + 1) * rise, "trim", group="main")
    # one solid per whole stair block for the clearance test (the per-step boxes above are visual)
    SOLIDS.append(dict(name="stair block", x0=sx0, x1=HALL_X, d0=dt, d1=dl, y0=0, y1=top))
    prism("x", [(dt, top), (dl, 0.0), (dl, 1.7), (dt, top + 1.7)], sx0 - 0.6, sx0, "rock2", "main", solid="stair rail")     # stair parapet on the nave side
    prism("x", [(dt, top + 1.7), (dl, 1.7), (dl, 2.0), (dt, top + 2.0)], sx0 - 0.8, sx0 + 0.2, "trim", "main", solid="stair rail")
    for dd in (dt + 3.0, dt + 8.5, dt + 14.0, dl - 0.6):
        yy = top * (dl - dd) / (dl - dt)
        box(sx0 - 0.8, sx0 + 0.2, dd - 0.4, dd + 0.4, yy, yy + 2.8, "trim", group="main", solid="stair rail")
    # stair lamp recessed in the wall niche (x >= 75.0), nothing of it inside the 6.0 clear width
    lantern(HALL_X + 0.4, dl - 2.0, 6.0, (-1, 0), 160, s=0.8)
    ring("x", HALL_X, -1, 0.3, dt + 6.0, dt + 7.4, 6.2, 8.8, 0.3, "trim", group="main")


def figure(x, d, yaw_deg=0.0, scale=1.0):
    """Dwarf-height reference block: 4.5 studs tall (helmet included)."""
    g = "figure"
    m = Matrix.Translation((x, d, 0)) @ Matrix.Rotation(math.radians(yaw_deg), 4, "Z")

    def b(a0, a1, b0, b1, c0, c1, key):
        t = bmesh.new()
        vs = [t.verts.new(m @ Vector(p)) for p in ((a0, b0, c0), (a1, b0, c0), (a1, b1, c0), (a0, b1, c0),
                                                      (a0, b0, c1), (a1, b0, c1), (a1, b1, c1), (a0, b1, c1))]
        for ids in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (3, 0, 4, 7), (1, 2, 6, 5)):
            _quad(t, vs, ids)
        _merge(t, g, key)
    b(-0.7, -0.1, -0.35, 0.35, 0, 1.6, "iron")
    b(0.1, 0.7, -0.35, 0.35, 0, 1.6, "iron")
    b(-0.95, 0.95, -0.5, 0.5, 1.6, 3.2, "cloth")
    b(-1.5, -0.95, -0.35, 0.35, 1.8, 3.2, "cloth")
    b(0.95, 1.5, -0.35, 0.35, 1.8, 3.2, "cloth")
    b(-0.55, 0.55, -0.45, 0.45, 3.2, 4.0, "skin")
    b(-0.62, 0.62, -0.58, -0.1, 2.5, 3.6, "hair")           # beard on the front (-y of the figure)
    b(-0.62, 0.62, -0.5, 0.5, 4.0, 4.5, "bronze")           # helmet


# ------------------------------------------------------------------------------------------------ assertions
def overlap(a, z):
    e = 0.02
    return a["x0"] < z[2] - e and a["x1"] > z[1] + e and a["d0"] < z[4] - e and a["d1"] > z[3] + e


def assertions():
    # 1. no solid part below y 8 touches a zone of the test (pillar bases, side doors, spawn points, lava walkway)
    for s in SOLIDS:
        if s["y0"] < 8:
            for z in ZONES:
                assert not overlap(s, (None, z[1], z[2], z[3], z[4])), f"{s['name']} clashes with zone {z[0]}: {s} {z}"
            assert s["d1"] <= 205.0 + 1e-6 or s["name"] in ("stair block", "stair rail"), f"{s['name']} reaches past d 205"
    # 2. every plot part stays inside the plot and the hall, the plot is the corner plot (dwellings: nothing past d 205)
    for s in SOLIDS:
        if s["name"].startswith("plot "):
            assert s["x0"] >= PLOT["x0"] - 1e-6 and s["x1"] <= PLOT["x1"] + 1e-6 and s["d0"] >= PLOT["d0"] - 1e-6 and s["d1"] <= PLOT["d1"] + 1e-6, s
    # 3. relief towards the pillars: nothing of the plot left of x 56.3, i.e. 0.3 studs clear of the pillar base zone (bases reach x 56)
    for name, xa, da, db, ya, yb in NEAR_NAVE:
        assert xa >= 56.3 - 1e-6, f"{name} sticks out to x {xa}"
    # 4. room and door sizes exactly as the test measures them (rays from the plot centre along the axes, solids of the plot)
    plot_solids = [s for s in SOLIDS if s["name"].startswith("plot ") and s["name"] != "plot door leaf"]
    mx, md = (PLOT["x0"] + PLOT["x1"]) / 2, (PLOT["d0"] + PLOT["d1"]) / 2

    def free(dx, dd, dy, d, y):
        t = 0.0
        while t <= 40.0:
            x, dh, yh = mx + dx * t, d + dd * t, y + dy * t
            for s in plot_solids:
                if s["x0"] < x < s["x1"] and s["d0"] < dh < s["d1"] and s["y0"] < yh < s["y1"]:
                    return t
            t += 0.1
        return 40.0
    ym = 14.5     # the test measures at y 12 under its 11.5 high door; this door is 12 high, so measure above the lintel
    width = min(free(1, 0, 0, md, y) + free(-1, 0, 0, md, y) for y in (ym, 3.0))
    depth = min(free(0, 1, 0, md, y) + free(0, -1, 0, md, y) for y in (ym, 3.0))
    height = ym + free(0, 0, 1, md, ym)
    assert width >= 15.4 and depth >= 20 and height >= 15.9, (width, depth, height)
    door_w, door_h = DOOR["x1"] - DOOR["x0"], DOOR["y1"]
    linings = [s for s in SOLIDS if s["name"] == "plot door lining"]
    assert len(linings) == 2 and all(s["x1"] - s["x0"] <= 0.25 + 1e-6 for s in linings), linings
    lin_l = max(s["x1"] - s["x0"] for s in linings if s["x0"] < mx)
    lin_r = max(s["x1"] - s["x0"] for s in linings if s["x0"] > mx)

    def door_clear(y):      # per side the larger of lining and corbel wedge, not the sum
        wedge = DOOR["wedge"] * min(max((y - 10.6) / (12.0 - 10.6), 0.0), 1.0)
        return door_w - max(lin_l, wedge) - max(lin_r, wedge)
    clear_low, at11 = door_clear(5.0), door_clear(11.0)
    assert door_h >= 11 and clear_low >= 8 and at11 >= 8, (door_w, door_h, clear_low, at11)
    # 5. the walk line of the test (8 wide, 11 high, from the court to 4 studs behind the leaves) stays free
    lane = dict(x0=mx - 4, x1=mx + 4, d0=PLOT["d1"] - 6, d1=PLOT["d1"] + 4)
    for s in SOLIDS:
        if s["y0"] < 11:
            assert not (s["x0"] < lane["x1"] - .02 and s["x1"] > lane["x0"] + .02 and s["d0"] < lane["d1"] - .02 and s["d1"] > lane["d0"] + .02
                        and s["name"] != "plot roof"), f"{s['name']} blocks the door lane"
    court = [s for s in SOLIDS if s["name"] == "plot court wall" and s["x0"] < lane["x1"] and s["x1"] > lane["x0"] and s["y0"] < 11]
    assert not court, "court wall pieces inside the door opening"
    # 6. the dwelling spawns nothing past d 205 and the door brazier pedestals stay below it
    assert all(s["d1"] <= 205.0 for s in SOLIDS if s["name"] in ("door brazier",))
    # 7. gallery underside >= 15 at the side door; the stepped crown of the side door sits below it
    assert GALLERY["under"] >= 15.0 and SIDE_DOOR["y1"] + 1.25 < GALLERY["under"], "gallery too low over the side door"
    rails = [s for s in SOLIDS if s["name"] == "stair rail"]
    assert rails and min(s["x0"] for s in rails) >= 68.0 - 1e-6, "stair rail outer edge left of x 68 (spawn zone)"
    assert GALLERY["d1"] <= 240.0 and STAIR["d_low"] < 240.0, "gallery/stair reach the lava walkway or the spawn zone"
    rail_in = max(s["x1"] for s in rails)
    assert HALL_X - rail_in >= 6.0 - 1e-6, ("stair clear width", HALL_X - rail_in)
    gx = GALLERY["x0"]

    def clear_run(xa, xb, d, ya, yb):      # longest free x interval in [xa, xb] at depth d, for solids intersecting the head band ya..yb
        iv = sorted((max(s["x0"], xa), min(s["x1"], xb)) for s in SOLIDS if s["name"] != "stair block" and s["d0"] < d < s["d1"]
                    and s["y0"] < yb and s["y1"] > ya and s["x0"] < xb and s["x1"] > xa)
        best, cur = 0.0, xa
        for a, b in iv:
            best, cur = max(best, a - cur), max(cur, b)
        return max(best, xb - cur)
    top = GALLERY["top"]
    walk = min(clear_run(gx, HALL_X, d, top + 0.05, top + HEAD) for d in np.arange(GALLERY["d0"] + 0.3, GALLERY["d1"], 0.25))
    landing = min(clear_run(STAIR["x0"], HALL_X, d, top + 0.05, top + HEAD) for d in np.arange(213.0, 219.0 + 1e-6, 0.25))
    sw = min(clear_run(STAIR["x0"], HALL_X, d, top * (STAIR["d_low"] - d) / (STAIR["d_low"] - STAIR["d_top"]) + 0.6,
                       top * (STAIR["d_low"] - d) / (STAIR["d_low"] - STAIR["d_top"]) + HEAD)
             for d in np.arange(STAIR["d_top"] + 0.2, STAIR["d_low"], 0.25))
    assert walk >= 6.0 - 1e-6 and landing >= 6.0 - 1e-6 and sw >= 6.0 - 1e-6, ("gallery walk / landing / stair clear", walk, landing, sw)
    assert not [s for s in SOLIDS if s["name"] in ("door brazier", "cresset", "portal column") and s["d0"] < 219 and s["d1"] > 213 and s["y1"] > top], "column/pedestal on the landing"
    # craft-hall portal: shallow blind relief, nothing past x 78, relief <= 1.1 proud, nothing in d 213..219 up to head height
    assert PORTAL_PARTS, "portal parts not tracked"
    assert max(p[1] for p in PORTAL_PARTS) <= 78.0 + 1e-6, "portal reaches past x 78"
    assert min(p[0] for p in PORTAL_PARTS) >= HALL_X - 1.1 - 1e-6, "portal relief proud by more than 1.1"
    assert max(p[3] for p in PORTAL_PARTS if p[4] < top + HEAD) <= 213.0 + 1e-6, "portal relief reaches the landing d 213..219"
    portal_x = max(p[1] for p in PORTAL_PARTS)
    proud = HALL_X - min(p[0] for p in PORTAL_PARTS)
    # 8. no solid floor over lava at d 244..250 (x < 65)
    for x0, x1, d0, d1 in FLOORS:
        assert not (x0 < 65 and d0 < 250 and d1 > 244), (x0, x1, d0, d1)
    print("ASSERTIONS OK: room %.1f x %.1f x %.1f, door %.1f x %.1f (clear %.2f, %.2f at y 11), plot min x %.2f, gallery underside %.1f; "
          "stair rail x %.2f..%.2f clear %.2f, gallery walk %.2f, landing %.2f, stair walk %.2f; portal max x %.2f, relief proud %.2f"
          % (width, depth, height, door_w, door_h, clear_low, at11, min(n[1] for n in NEAR_NAVE), GALLERY["under"],
             min(s["x0"] for s in rails), rail_in, HALL_X - rail_in, walk, landing, sw, portal_x, proud))


# ------------------------------------------------------------------------------------------------ scene build and renders
def build(skip_pillars=()):
    global SOLIDS, FLOORS, NEAR_NAVE
    SOLIDS.clear()
    FLOORS.clear()
    NEAR_NAVE.clear()
    hall_shell()
    pillars(skip_pillars)
    side_door()
    dwelling()
    gallery_and_stair()
    # braziers of the hall (BRAZIERS GrosseHalle x 38, d 230) and the pale shaft light (SHAFTS x 13, d 223)
    brazier(38.0, 230.0, 0, 2400, tall=7.0)
    # crystals on the wall behind the stair, blue accent
    crystal_cluster(HALL_X - 0.4, 232.0, 22.0, (-1, 0, 0.2), 31, 380, 6, 1.2, "upper")
    crystal_cluster(HALL_X - 0.4, 224.0, 35.0, (-1, 0, 0.3), 32, 300, 4, 1.1, "upper")
    for x, d, y in ((74.0, 242.0, 10.0), ):
        pass
    # a few tall rock fins on the wall above the gallery for depth
    for i, (cd, cy, rd, ry) in enumerate(((226, 52, 12, 8), (243, 48, 9, 10), (211, 60, 14, 9))):
        blob(HALL_X + 1.0, cd, cy, 5.0, rd, ry, 40 + i, "rock", "upper")


def flush():
    """Turn the bmeshes into objects (one per group and material)."""
    scene = bpy.context.scene
    objs = []
    for (group, key), bm in _BM.items():
        bm.normal_update()
        me = bpy.data.meshes.new(f"{group}-{key}")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(mat(key))
        o = bpy.data.objects.new(f"{group}-{key}", me)
        scene.collection.objects.link(o)
        objs.append(o)
    _BM.clear()
    return objs


def setup_world(strength, colour):
    s = bpy.context.scene
    w = bpy.data.worlds.new("cave")
    s.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (*colour, 1)
    bg.inputs[1].default_value = strength
    s.view_settings.view_transform = "AgX"
    return s


def concept_fill(power=30000):
    """Cool soft fill from the cavern roof (the game has cool spot lights in the shafts, this is stronger on purpose)."""
    for (x, d) in ((20, 214), (45, 262)):
        ld, o = light(x, d, 76, power, (0.55, 0.65, 0.9), 40, "AREA")
        o.rotation_euler = (0, 0, 0)
    for d in (223, 281):
        a = bpy.data.lights.new("shaft", "SPOT")
        a.energy, a.color, a.spot_size, a.shadow_soft_size = 600000, (0.62, 0.76, 1.0), 0.6, 3
        o = bpy.data.objects.new("shaft", a)
        o.location = (13, d, 79)
        bpy.context.scene.collection.objects.link(o)


def camera(path, eye, target, lens, ortho=None, w=1600, h=1000, clip=3000, caption=None):
    s = bpy.context.scene
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens, cam.data.clip_start, cam.data.clip_end = lens, 0.3, clip
    if ortho:
        cam.data.type, cam.data.ortho_scale = "ORTHO", ortho
    cam.location = eye
    cam.rotation_euler = (Vector(target) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    s.collection.objects.link(cam)
    s.camera = cam
    bpy.context.view_layer.update()
    if caption:
        for i, line in enumerate(caption):
            c = bpy.data.curves.new("cap", "FONT")
            c.body, c.size = line, 0.021 * 2.5 * (0.85 if i else 1.0)
            o = bpy.data.objects.new("cap", c)
            o.matrix_world = cam.matrix_world @ Matrix.Translation((-0.5 * 2.5 * 36 / lens * 0.97, (0.5 * 2.5 * 36 / lens * h / w - 0.104 * (1 + i)) * 0.97, -2.5))
            o.data.materials.append(mat("label"))
            s.collection.objects.link(o)
    s.render.resolution_x, s.render.resolution_y = w, h
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    s.render.filepath = str(path)
    bpy.ops.render.render(write_still=True, scene=s.name)
    bpy.data.objects.remove(cam)
    print("RENDER", path)


def label(text, x, d, y, size=1.1, colour="label", rot=0.0):
    c = bpy.data.curves.new("txt", "FONT")
    c.body, c.size, c.align_x = text, size, "LEFT"
    o = bpy.data.objects.new("txt", c)
    o.location = (x, d, y)
    o.rotation_euler = (0, 0, rot)
    o.data.materials.append(mat(colour))
    bpy.context.scene.collection.objects.link(o)


def arc(cx, cd, r, a0, a1, y, w=0.18, dashes=24):
    """Dashed swing arc of the door leaf (plan only)."""
    for i in range(dashes):
        if i % 2:
            continue
        t0, t1 = a0 + (a1 - a0) * i / dashes, a0 + (a1 - a0) * (i + 1) / dashes
        p0 = (cx + r * math.cos(t0), cd - r * math.sin(t0))
        p1 = (cx + r * math.cos(t1), cd - r * math.sin(t1))
        t = bmesh.new()
        n = Vector((p1[1] - p0[1], -(p1[0] - p0[0]))).normalized() * w
        vs = [t.verts.new((p0[0] + n.x, p0[1] + n.y, y)), t.verts.new((p1[0] + n.x, p1[1] + n.y, y)),
              t.verts.new((p1[0] - n.x, p1[1] - n.y, y)), t.verts.new((p0[0] - n.x, p0[1] - n.y, y))]
        _quad(t, vs, (0, 1, 2, 3))
        bmesh.ops.recalc_face_normals(t, faces=t.faces)
        _merge(t, "plan", "swing")


def render_all(shots):
    global CUT
    for shot in shots:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        _MATS.clear()
        _BM.clear()
        s = bpy.context.scene
        quick = DRAFT
        IM.cycles(s, 1600, 1000, 24 if quick else 160)
        s.cycles.max_bounces = 6
        s.cycles.use_adaptive_sampling = True
        s.cycles.adaptive_threshold = 0.02
        if shot == "plan":
            CUT = 8.0
            setup_world(0.0, (0.0, 0.0, 0.0))
        else:
            CUT = None
            setup_world(0.012, (0.03, 0.04, 0.07))
            s.view_settings.exposure = 0.9
        build(((50.0, 221.0), (50.0, 236.0)) if shot == "overview" else ())
        assertions()
        if CUT is None:
            concept_fill()
            figure(63.5, 207.2, 180)       # in front of the court door, looking at it
            figure(54.8, 209.0, 270)
            figure(60.5, 193.0, 90) if False else None
        objs = flush()
        if shot == "overview":
            camera(OUT / "1-overview-three-quarter.png", (36.0, 250.0, 30.0), (66.0, 196.0, 14.0), 20,
               caption=("1  THREE-QUARTER OVERVIEW, +x wall d 178..250 (concept)", "CUTAWAY: the x 50 pillars at d 221 and d 236 are left out here to see the wall; they stand in views 2 and 3"))
        elif shot == "nave":
            s.view_settings.exposure = 1.1
            light(42.0, 188.0, 14.0, 2500, (1.0, 0.62, 0.35), 3.0)      # concept stand-in for the hall braziers (x 38)
            light(30.0, 198.0, 30.0, 4000, (0.55, 0.65, 0.95), 4.0)
            camera(OUT / "2-nave-eye-level.png", (31.0, 190.0, 5.0), (57.0, 191.5, 11.0), 19,
                   caption=("2  NAVE, EYE LEVEL: pillars x 26 / 50 at d 184 and 199 (all pillars stay)", "dwelling facade x 57: blind portal, slit + hex windows, niches, bands"))
        elif shot == "court":
            s.view_settings.exposure = 1.5
            camera(OUT / "3-court-door.png", (62.5, 231.0, 6.0), (66.0, 203.0, 10.5), 23,
                   caption=("3  COURT DOOR of the dwelling (d 202): door 8.6 x 12 (8.1 clear), deep reveal, rune band, lamp niche, slab leaf ajar", "braziers at d 203.7, side door (left, d 205..215) and gallery above it stay clear"))
        elif shot == "plan":
            s.view_settings.view_transform = "Standard"
            s.render.film_transparent = False
            for o in objs:
                if o.name.startswith("floor"):
                    pass
            sun = bpy.data.lights.new("sun", "SUN")
            sun.energy, sun.angle = 1.0, 0.15
            so = bpy.data.objects.new("sun", sun)
            so.rotation_euler = (math.radians(8), math.radians(5), 0)
            s.collection.objects.link(so)
            w = s.world
            w.node_tree.nodes["Background"].inputs[0].default_value = (0.9, 0.9, 0.92, 1)
            w.node_tree.nodes["Background"].inputs[1].default_value = 2.4
            # swing sector and ghost of the closed leaf, labels
            arc(61.3, 200.4, 9.0, 0.0, math.pi / 2, 0.25)
            leaf_ghost()
            plan_labels()
            camera(OUT / "4-plan-corner-plot.png", (66.0, 192.0, 120.0), (66.0, 192.0, 0.0), 0, ortho=44.0, w=1400, h=1400)


def leaf_ghost():
    t = bmesh.new()
    vs = [t.verts.new(p) for p in ((61.3, 200.0, 0.3), (70.3, 200.0, 0.3), (70.3, 200.8, 0.3), (61.3, 200.8, 0.3))]
    _quad(t, vs, (0, 1, 2, 3))
    bmesh.ops.recalc_face_normals(t, faces=t.faces)
    _merge(t, "plan", "swing")
    flush()


def flat_box(x0, x1, d0, d1, y0, y1, key, group="plan"):
    """Plan-view marker box that ignores CUT (box() would drop it)."""
    bm = bmf(group, key)
    vs = [bm.verts.new(p) for p in ((x0, d0, y0), (x1, d0, y0), (x1, d1, y0), (x0, d1, y0), (x0, d0, y1), (x1, d0, y1), (x1, d1, y1), (x0, d1, y1))]
    for ids in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (3, 0, 4, 7), (1, 2, 6, 5)):
        _quad(bm, vs, ids)


def plan_labels():
    z = 12.0
    L = lambda text, x, d, size=1.0, rot=0.0: label(text, x, d, z, size, "labeldark", rot)
    L("CUTAWAY: section at y 8, roof and upper tiers removed", 47.0, 211.0, 0.95)
    L("DWARF ROCK-HOUSE, south corner plot d 178..202 (concept)", 47.0, 212.4, 1.1)
    L("BED", 58.9, 184.2, 0.9)
    L("HEARTH", 68.4, 182.4, 0.8)
    L("TABLE", 67.9, 191.3, 0.8)
    L("STOOL", 68.0, 184.2, 0.7)
    L("SHELF", 73.0, 187.0, 0.8, math.pi / 2)
    L("CHEST ->", 66.4, 197.9, 0.8)
    L("RUG", 62.8, 186.6, 0.7)
    L("DOOR 8.6 x 12 (8.1 clear)", 62.0, 204.2, 0.95)
    L("leaf swings 90 deg", 62.0, 195.6, 0.7)
    L("NAVE side: pillar bases x 44..56", 47.0, 193.0, 0.7)
    L("room 16.0 x 21.4 clear, 16.5 high", 58.0, 176.6, 0.85)
    # scale bar 10 studs
    for i in range(10):      # drawn above the cut (y 8.1..8.5) directly: box() drops everything at y >= CUT
        flat_box(50.0 + i, 51.0 + i, 174.9, 175.7, 8.1, 8.5, "label" if i % 2 else "trim")
    label("10 studs", 50.0, 173.4, z, 0.9, "label")
    flush()


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    render_all(ARGV or ["overview", "nave", "court", "plan"])
