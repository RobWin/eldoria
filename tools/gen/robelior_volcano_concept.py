"""RobelioR volcano ADVENTURE concept renders (Blender headless). Concept mockups only, not catalog assets.

  mise exec -- blender --background --factory-startup --disable-autoexec --python tools/gen/robelior_volcano_concept.py -- \
      [lineup] [map] [section] [aerial] [outpost] [bridge] [--draft]

ONE volcano: height(x, y) below is the only height profile. The aerial, player and bridge views and the map render the same
model from it; the cross-section cuts the same function. Axes: +X = east, +Y = NORTH (= world -Z), 1 unit = 1 stud, origin =
centre of the area (proposal: world 6000, 1500). Built from kit modules of tools/gen/robelior_rock.py (basalt_tier, lava_tier,
lava_channel, wooden_bridge, crystals), dark recolours of its stairs/arch/cave/boulders (new, "@dark"), the orc houses, and
new irregular basalt chunks (blockout). Writes small JPGs to docs/maps/robelior-volcano/. Nothing from the private concept
sheets is used or embedded. Documentation: docs/maps/ROBELIOR-VOLCANO-ADVENTURE.md
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import robelior_rock as RR  # noqa: E402
import orc_house_kit as O  # noqa: E402

IM, C = O.IM, RR.C
OUT = IM.REPO / "docs/maps/robelior-volcano"
V = Vector
ENT = {e[1]: e for e in RR.MODULES}
MOD = {}
PAL_PAD = {"dark": "#4A4036", "mid": "#6E6050", "light": "#93826B"}
PAL_RUIN = {"dark": "#55575E", "mid": "#868993", "light": "#B4B7BF"}
PAL_DARK = {"dark": "#050506", "mid": "#0B0B0D", "light": "#131316"}
PAL_ROAD = {"dark": "#6E5A40", "mid": "#8F7A55", "light": "#B09A70"}
PAL_VOLC = {"dark": "#1B1C25", "mid": "#3D3E4C", "light": "#7C7C8E"}     # dark basalt of the massif chunks
PAL_PATH = {"dark": "#54463A", "mid": "#8A7660", "light": "#BCA788"}     # trodden ash: the walkable route must read
PAL_STEP = {"dark": "#3D3530", "mid": "#76685A", "light": "#AD9C86"}
rnd = random.Random(7)


# ------------------------------------------------------------------ scene helpers
def dusk(s, sun_dir, sun, strength, flat=None):
    """Warm dusk: orange horizon to mauve zenith, low warm sun."""
    IM.sky(s, sun_dir=sun_dir, sun=sun, strength=strength, warm=(1.0, 0.74, 0.50), angle=2.5)
    nt = s.world.node_tree
    cr = next(n for n in nt.nodes if n.type == "VALTORGB").color_ramp
    if flat:
        for e in cr.elements:
            e.color = (*flat, 1)
    else:
        cr.elements[0].position, cr.elements[0].color = 0.0, (0.95, 0.42, 0.16, 1)
        cr.elements[1].position, cr.elements[1].color = 0.62, (0.13, 0.12, 0.26, 1)
        e = cr.elements.new(0.13)
        e.color = (0.78, 0.33, 0.24, 1)
        e = cr.elements.new(0.32)
        e.color = (0.36, 0.21, 0.32, 1)
    s.view_settings.view_transform = "Standard"      # AgX washes the lava out to salmon


def new_scene(w, h, samples, ground="#3C342F", sun_dir=(-0.25, -0.85, 0.44), sun=4.6, strength=0.85, flat=None):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    RR._MATS.clear()
    s = bpy.context.scene
    IM.cycles(s, w, h, samples)
    dusk(s, sun_dir, sun, strength, flat)
    s.render.image_settings.file_format = "JPEG"
    s.render.image_settings.quality = 82
    s.render.image_settings.color_mode = "RGB"
    if ground:
        me = bpy.data.meshes.new("ground")
        me.from_pydata([(-9000, -9000, 0), (9000, -9000, 0), (9000, 9000, 0), (-9000, 9000, 0)], [], [(0, 1, 2, 3)])
        me.materials.append(C.material("ash ground", ground, 0.97))
        s.collection.objects.link(bpy.data.objects.new("ground", me))
    return s


def shoot(s, name, eye, tgt, lens=30, ortho=None, up_north=False):
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    if ortho:
        cam.data.type, cam.data.ortho_scale = "ORTHO", ortho
    else:
        cam.data.lens = lens
    cam.data.clip_start, cam.data.clip_end = 0.5, 20000
    cam.location = eye
    cam.rotation_euler = (0, 0, 0) if up_north else (V(tgt) - V(eye)).to_track_quat("-Z", "Y").to_euler()
    s.collection.objects.link(cam)
    s.camera = cam
    OUT.mkdir(parents=True, exist_ok=True)
    s.render.filepath = str(OUT / name)
    bpy.ops.render.render(write_still=True, scene=s.name)
    print("RENDER", OUT / name)


def link(o):
    bpy.context.scene.collection.objects.link(o)
    return o


def part_obj(name, P, role="Rock", at=(0, 0, 0), yaw=0.0, scale=1.0):
    if not P.V:
        return None
    me = RR.make_mesh(name, P, 1.0, RR.role_material(role))
    o = bpy.data.objects.new(name, me)
    o.location, o.rotation_euler = at, (0, 0, math.radians(yaw))
    o.scale = (scale, scale, scale)
    return link(o)


def _swap(dst, src):
    old = dict(dst)
    dst.update(src)
    return old


def dark_module(key):
    """Recoloured kit module (concept only): the shared palettes are swapped in place while the module is built."""
    pal = PAL_STEP if key == "rock_stairs" else PAL_VOLC
    ash = {"dark": "#2A2A33", "mid": "#4A4852", "light": "#77737C"}
    old = [(d, _swap(d, n)) for d, n in ((RR.ROCK, pal), (RR.GRASS_SIDE, ash), (RR.SOIL, ash))]
    top = list(RR.GRASS_TOP)
    RR.GRASS_TOP[:] = ["#4A4852", "#55525C", "#605C66"]
    tuft = RR.tuft
    RR.tuft = lambda *a, **k: None
    try:
        return RR.build_module(ENT[key])
    finally:
        for d, o in old:
            d.update(o)
        RR.GRASS_TOP[:] = top
        RR.tuft = tuft


def inst(key, x, y, z=0.0, yaw=0.0, scale=1.0):
    """Linked copy of a kit module (pivot bottom centre, studs). "<key>@dark" = basalt recolour. scale: number or (x, y, z)."""
    if key not in MOD:
        MOD[key] = dark_module(key[:-5]) if key.endswith("@dark") else RR.build_module(ENT[key])
    for role, p in MOD[key].parts.items():
        if not p.V:
            continue
        nm = f"{key}|{role}"
        me = bpy.data.meshes.get(nm) or RR.make_mesh(nm, p, 1.0, RR.role_material(role))
        o = bpy.data.objects.new(nm, me)
        o.location, o.rotation_euler = (x, y, z), (0, 0, math.radians(yaw))
        o.scale = scale if isinstance(scale, tuple) else (scale,) * 3
        link(o)


def house(key, x, y, z=0.0, yaw=0.0):
    O.W.place(key, Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(yaw), 4, "Z"), bpy.context.scene)


def emit_mat(name, rgb, strength=1.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    e, out = nt.nodes.new("ShaderNodeEmission"), nt.nodes.new("ShaderNodeOutputMaterial")
    e.inputs[0].default_value, e.inputs[1].default_value = (*rgb, 1), strength
    nt.links.new(e.outputs[0], out.inputs[0])
    return m


def label(txt, loc, size=6.0, rot=(0, 0, 0), col=(1, 1, 1), sub=None, plaque=True):
    body = txt if not sub else txt + "\n" + sub
    cu = bpy.data.curves.new("t", "FONT")
    cu.body, cu.size, cu.align_x, cu.align_y = body, size, "CENTER", "CENTER"
    cu.materials.append(emit_mat(f"lbl{col}", col, 1.0))
    o = link(bpy.data.objects.new("t", cu))
    o.location, o.rotation_euler = loc, tuple(math.radians(a) for a in rot)
    o.visible_shadow = False
    if plaque:
        lines = body.split("\n")
        w, h = max(len(l) for l in lines) * size * 0.52 + size, len(lines) * size * 1.25 + size * 0.5
        me = bpy.data.meshes.new("pl")
        me.from_pydata([(-w / 2, -h / 2, 0), (w / 2, -h / 2, 0), (w / 2, h / 2, 0), (-w / 2, h / 2, 0)], [], [(0, 1, 2, 3)])
        me.materials.append(emit_mat("plaque", (0.02, 0.022, 0.035)))
        p = link(bpy.data.objects.new("pl", me))
        p.location, p.rotation_euler = loc, o.rotation_euler
        p.visible_shadow = False
        p.matrix_world = Matrix.Translation(loc) @ o.rotation_euler.to_matrix().to_4x4() @ Matrix.Translation((0, 0, -size * 0.06))
    return o


def figure(at, col=(0.15, 0.4, 0.95), yaw=0.0, k=1.0):
    o = IM.figure(bpy.context.scene, at, col, math.radians(yaw))
    o.scale = (k * 1.1,) * 3
    o.data.materials.clear()
    o.data.materials.append(C.material("fig %.2f %.2f %.2f" % tuple(col), "#%02X%02X%02X" % tuple(int(255 * c) for c in col), 0.6))
    return o


def crate(x, y, z, k=1.0, gold=True):
    me = bpy.data.meshes.new("chest")
    me.from_pydata([(-1.6, -1, 0), (1.6, -1, 0), (1.6, 1, 0), (-1.6, 1, 0), (-1.6, -1, 2), (1.6, -1, 2), (1.6, 1, 2), (-1.6, 1, 2)], [],
                   [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    me.materials.append(C.material("chest gold" if gold else "chest", "#E0A820" if gold else "#7B4A25", 0.45))
    o = link(bpy.data.objects.new("chest", me))
    o.location, o.scale = (x, y, z), (k, k, k)
    return o


def marker(x, y, z, col, r=5.0, h=14.0):
    """Flat-shaded cone marker (camp = red, loot = gold, exit = green)."""
    bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=r, radius2=0.0, depth=h, location=(x, y, z + h / 2))
    o = bpy.context.active_object
    o.data.materials.append(emit_mat(f"mk{col}", col, 1.0))
    o.visible_shadow = False
    return o


def strip(pts, col, z, w=6.0, dashed=False, strength=1.0):
    """Route line on the map: small slabs along a polyline."""
    P = RR.Part()
    r = random.Random(1)
    for a, b in zip(pts, pts[1:]):
        d = V(b) - V(a)
        n = max(1, int(d.length // (14 if dashed else 8)))
        for i in range(n):
            if dashed and i % 2:
                continue
            c = V(a) + d * ((i + 0.5) / n)
            seg = d.length / n * (0.95 if not dashed else 0.8)
            RR.R(P, r, (seg, w, 1.2), (c.x, c.y, 0), (0, 0, math.degrees(math.atan2(d.y, d.x))), pal=RR.BASALT, jag=0.0, cuts=0, bevel=0.2, poke=False,
                 colfn=lambda n_, c_: col)
    me = RR.make_mesh("route", P, 1.0, emit_mat(f"rt{col}", col, strength))
    o = bpy.data.objects.new("route", me)
    o.location = (0, 0, z)
    o.visible_shadow = False
    link(o)


# ------------------------------------------------------------------ blockout mockups (modules that do not exist yet)
def R(P, size, loc, rot=(0, 0, 0), pal=PAL_VOLC, **kw):
    kw.setdefault("jag", 0.04)
    kw.setdefault("cuts", 1)
    RR.R(P, rnd, size, loc, rot, pal=pal, **kw)


def mk_support(P, y=0.0, w=15.0, h=17.0):
    for sx in (-w / 2, w / 2):
        RR.timber(P, rnd, (sx, y, 0), (sx, y, h), 1.9, 1.9)
    RR.timber(P, rnd, (-w / 2 - 1.5, y, h), (w / 2 + 1.5, y, h), 2.0, 2.0)
    RR.timber(P, rnd, (-w / 2, y, h - 4), (-w / 2 + 4, y, h), 1.0, 1.0)
    RR.timber(P, rnd, (w / 2, y, h - 4), (w / 2 - 4, y, h), 1.0, 1.0)


def mk_tunnel():
    P, D = RR.Part(), RR.Part()
    for sx in (-11, 11):
        R(P, (8, 10, 23), (sx, 0, 0), (0, 0, sx * 0.3), bevel=0.8)
    R(P, (31, 10, 7), (0, 0, 22), bevel=0.8)
    R(P, (14, 6, 5), (-3, 0, 29), (0, 0, 8), pal=RR.BASALT)
    R(D, (16, 1.5, 19), (0, 3, 0), pal=PAL_DARK, poke=False, jag=0, cuts=0, bevel=0.2)
    for y in (8, 18, 28):
        mk_support(P, y)
    for sx in (-3, 3):
        RR.timber(P, rnd, (sx, 4, 0.5), (sx, 36, 0.5), 0.8, 0.8, pal=PAL_VOLC)
    for y in range(6, 36, 4):
        RR.timber(P, rnd, (-4.5, y, 0.2), (4.5, y, 0.2), 0.8, 0.8)
    return P, D


def mk_lava_pool():
    P, L = RR.Part(), RR.Part()
    R(L, (26, 26, 1.8), (0, 0, 2), pal=RR.LAVA_BODY, colfn=RR.lava_colfn(rnd), poke=False, jag=0.14, cuts=4, bevel=0.5)
    R(L, (12, 12, 1.2), (1, 1, 3.4), pal=RR.LAVA_CORE, colfn=RR.lava_colfn(rnd), poke=False, jag=0.1, cuts=3, bevel=0.4)
    for k in range(9):
        a = k * 40
        R(P, (9, 9, 7 + rnd.random() * 5), (17 * math.cos(math.radians(a)), 17 * math.sin(math.radians(a)), 0), (0, 0, a), pal=RR.BASALT, bevel=0.9)
    return P, L


def mk_house_pad(w=52, d=30):
    P = RR.Part()
    R(P, (w, d, 2.0), (0, 0, 0), pal=PAL_PAD, poke=False, bevel=0.7, jag=0.02, cuts=0)
    for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
        R(P, (5, 5, 3.4), (sx * w / 2, sy * d / 2, 0), (0, 0, 20), pal=PAL_PAD, bevel=0.6)
    return P


def mock(key, at, yaw=0.0, **kw):
    sc = kw.pop("scale", 1.0)
    if key == "tunnel":
        a, b = mk_tunnel()
        part_obj("tunnel", a, "Rock", at, yaw, sc)
        part_obj("tunnel dark", b, "Rock", at, yaw, sc)
    elif key == "lava_pool":
        a, b = mk_lava_pool()
        part_obj(key, a, "Rock", at, yaw, sc)
        part_obj(key + " lava", b, "Lava_Neon", at, yaw, sc)
    elif key == "pad":
        part_obj("pad", mk_house_pad(*kw.get("size", (52, 30))), "Rock", at, yaw, sc)
    elif key == "support":
        P = RR.Part()
        mk_support(P)
        part_obj("support", P, "Rock", at, yaw, sc)
    else:
        raise KeyError(key)


# ------------------------------------------------------------------ the one height profile
R0, SLOPE = 445.0, 0.70          # foot radius and studs of radius per stud of height: r(h) = 445 - 0.7 h
LAKE, RING, RIM = 60.0, 94.0, 131.0          # crater: lava lake, walkable ring at +448, rim wall up to about +512
H_RING, H_LAKE = 448.0, 437.0
CELL = 24.0
# flat areas: name -> centre x, y, width, depth, height (tiled with basalt_tier 32 x 48)
FLATS = {"outpost": (396, -178, 192, 144, 16), "mine": (-62, -350, 96, 48, 128), "ruins": (-235, 63, 96, 96, 288)}
# cave mouths set INTO the rock: x, y (module centre), floor height, yaw (0 = opening to the south), inward direction
CAVES = [(-62, -314, 128, 0, (0, 1)), (340, -94, 16, 0, (0, 1)), (-175, 63, 288, -90, (1, 0))]
# rivers: polar centre line (radius -> angle in degrees), lip radii of the falls, bridge (radius, path height) or None
RIVERS = {"R1": ([(60, -60), (200, -61), (330, -56), (445, -52)], None),
          "R1b": ([(150, -58), (230, -44), (320, -42), (400, -50)], None),
          "R2": ([(60, 100), (445, 104)], None),
          "R3": ([(60, -140), (200, -146), (299, -143), (445, -138)], (299.4, 208.0))}
R1_BRIDGE = (430.0, -52.0)


def rad(h):
    return R0 - SLOPE * h


def pol(a, r):
    return V((r * math.cos(math.radians(a)), r * math.sin(math.radians(a))))


def lerp_at(tab, x):
    if x <= tab[0][0]:
        return tab[0][1]
    for (x0, y0), (x1, y1) in zip(tab, tab[1:]):
        if x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return tab[-1][1]


def base_height(x, y):
    """Terraced cone with irregular ledges, crater ring and rim, before anything is carved."""
    r, a = math.hypot(x, y), math.atan2(y, x)
    if r < LAKE:
        return H_LAKE - 6
    if r < RING:
        return H_RING - 1.5
    if r < RIM:
        return 480 + 13 * math.sin(3 * a + 0.4) + 9 * math.sin(8 * a + 1) - 18 * max(0.0, math.cos(a + 1.05))      # lower towards R1
    k = min(1.0, (r - RIM) / 90)
    rr = r + k * (15 * math.sin(3 * a + 1.0) + 10 * math.sin(7 * a + 2.2) + 7 * math.sin(13 * a + r / 60))
    if rr >= R0:
        return 0.0
    h = (R0 - rr) / SLOPE + 13 * math.sin(5 * a + 0.7) * k
    return max(10.0, math.floor(h / 34.0) * 34.0 + 17 + 9 * math.sin(11 * a + r / 25))


# ------------------------------------------------------------------ routes: flats and 16-stud flights of rock_stairs
def leg(a0, h0, a1, h1):
    """Ascending path that follows r(h). Returns pieces (kind, p0, p1, h at p0); the flats share the spare length."""
    n = round((h1 - h0) / 16)
    sgn = 1 if a1 > a0 else -1

    def walk(f):
        a, h, out = a0, h0, []
        for i in range(n + 1):
            p = pol(a, rad(h))
            if f > 0.5:
                b = a + sgn * math.degrees(f / rad(h))
                out.append(("flat", p, pol(b, rad(h)), h))
                a, p = b, pol(b, rad(h))
            if i < n:
                r, q = rad(h), rad(h + 16)
                da = math.degrees(math.acos((r * r + q * q - 32.0 ** 2) / (2 * r * q)))
                a += sgn * da
                h += 16
                out.append(("stair", p, pol(a, q), h - 16))
        return a, out
    lo, hi = 0.0, 200.0
    for _ in range(40):
        f = (lo + hi) / 2
        if sgn * (walk(f)[0] - a1) < 0:
            lo = f
        else:
            hi = f
    end, out = walk(lo)
    print(f"LEG {a0:.0f}..{a1:.0f} deg, +{h0:.0f}..+{h1:.0f}: {n} flights, flat {lo:.1f}, end {end:.1f}")
    return out


def flat(pts, h):
    return [("flat", V(a), V(b), h) for a, b in zip(pts, pts[1:])]


def bridge_at(a, r, h, ccw):
    """Bridge piece across a river: chord of 32 studs around angle a, ends on both banks."""
    t = pol(a, 1).orthogonal() * (1 if ccw else -1)        # orthogonal of (x, y) is (-y, x): counter-clockwise
    c = pol(a, r)
    return [("bridge", c - t * 16, c + t * 16, h)]


def join(*parts):
    """Concatenate pieces and close gaps between them with flats."""
    out = []
    for p in parts:
        if out and p:
            e, b = out[-1], p[0]
            if (e[2] - b[1]).length > 1.5:
                out.append(("flat", e[2], b[1], b[3]))
        out += p
    return out


def ring_pieces():
    outlets = sorted(lerp_at(RIVERS[k][0], 78) % 360 for k in ("R1", "R2", "R3"))
    half = math.degrees(16.0 / 78)
    out = []
    for i, a in enumerate(outlets):
        out += bridge_at(a, 78, H_RING, True)
        b = outlets[(i + 1) % 3] + (360 if i == 2 else 0)
        n = max(2, round((b - a - 2 * half) / 18))
        pts = [pol(a + half + (b - a - 2 * half) * k / n, 78) for k in range(n + 1)]
        out += flat(pts, H_RING)
    return out


def routes():
    b1 = bridge_at(R1_BRIDGE[1], R1_BRIDGE[0], 16, False)
    b3 = bridge_at(-143, 299.4, 208, False)
    yellow = join(flat([(424, -112), (424, -90)], 16), leg(-12, 16, 66, 208), leg(66, 208, 0, 336), leg(0, 336, 80, 448), flat([pol(80, 131), pol(80, 78)], 448))
    blue = join(flat([(318, -244), (300, -308)], 16), b1, leg(-58, 16, -93, 128), flat([(-16, -350), (-62, -350)], 128))
    back = join(flat([(-62, -350), (-108, -350)], 128), leg(-108.5, 128, -139.5, 208), b3, leg(-146.6, 208, -183, 288), flat([(-243, 18), (-235, 63)], 288))
    green = join(flat([(-235, 63), (-235, 108)], 288), leg(154, 288, 112, 352), leg(112, 352, 185, 448), flat([pol(185, 131), pol(185, 78)], 448))
    return {"yellow": yellow, "blue": blue, "back": back, "green": green, "ring": ring_pieces()}


ROUTES = routes()


def samples(pieces, step=6.0):
    out = []
    for kind, a, b, h in pieces:
        n = max(1, int((b - a).length / step))
        for i in range(n + 1):
            t = i / n
            out.append((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, h + (16 * t if kind == "stair" else 0)))
    return out


PATH = [q for k in ("yellow", "blue", "back", "green") for q in samples(ROUTES[k])]


def river_treads(name):
    """Steps of a river: (inner lip radius, outer lip radius, top height)."""
    tab, br = RIVERS[name]
    r, end = max(RIM - 3, tab[0][0] + 12), min(tab[-1][0], 412.0)
    lips = [r]
    while lips[-1] < end - 20:
        lips.append(lips[-1] + 33)
    if br:
        lips = [q for q in lips if abs(q - br[0]) > 34] + [br[0] - 21, br[0] + 21]
        lips.sort()
    out, prev = [], lips[0] - 48
    for q in lips:
        top = min(H_LAKE - 1, (R0 - q) / SLOPE - 2)
        if br and prev < br[0] < q:
            top = br[1] - 15.0
        out.append((prev, q, top))
        prev = q
    return out


TREADS = {k: river_treads(k) for k in RIVERS}


def carve(x, y, h, reach=30.0):
    """Cut and fill of the base height by flats, paths and rivers. One function for model, map and section."""
    for cx, cy, w, d, z in FLATS.values():
        if abs(x - cx) < w / 2 + 11 and abs(y - cy) < d / 2 + 11:
            h = z - 2.0
    near = [q[2] for q in PATH if (q[0] - x) ** 2 + (q[1] - y) ** 2 < reach * reach]
    if near:
        h = min(h, min(near) - 1.5)
    r = math.hypot(x, y)
    for k, tr in TREADS.items():
        tab = RIVERS[k][0]
        if r < tab[0][0] - 10 or r > tab[-1][0] + 60 or r < LAKE:
            continue
        if (pol(lerp_at(tab, r), r) - V((x, y))).length > (36 if r < RIM + 20 else 29):
            continue
        top = next((t[2] for t in tr if r + 19 <= t[1]), 0.0)        # chunks reach 19 studs further out
        h = min(h, top - 3)
    return max(h, 0.0)


def height(x, y):
    return carve(x, y, base_height(x, y))


# ------------------------------------------------------------------ the model
def chunk_library(n=12):
    """New irregular basalt chunks: 32 x 32 x 32 studs nominal, a main block with broken corner blocks."""
    lib = []
    r = random.Random(23)
    for i in range(n):
        P = RR.Part()
        RR.R(P, r, (33, 33, 32), (0, 0, 0), (0, 0, r.uniform(-9, 9)), pal=PAL_VOLC, jag=0.09, cuts=3, bevel=1.3)
        for k in range(3):
            a = r.uniform(0, 360)
            RR.R(P, r, (r.uniform(11, 19), r.uniform(11, 17), r.uniform(12, 27)), (15 * math.cos(math.radians(a)), 15 * math.sin(math.radians(a)), r.uniform(0, 5)),
                 (r.uniform(-5, 5), r.uniform(-5, 5), a + r.uniform(-20, 20)), pal=PAL_VOLC if k else RR.BASALT, jag=0.12, cuts=3, bevel=1.0)
        lib.append(RR.make_mesh(f"basalt_chunk {i}", P, 1.0, RR.role_material("Rock")))
    return lib


def put(me, x, y, z, yaw, sc, tilt=(0, 0)):
    o = bpy.data.objects.new(me.name, me)
    o.location, o.scale = (x, y, z), sc
    o.rotation_euler = (math.radians(tilt[0]), math.radians(tilt[1]), math.radians(yaw))
    return link(o)


def massif(only=None):
    r = random.Random(5)
    lib = chunk_library()
    n = int(480 // CELL)
    H = {}
    for i in range(-n, n + 1):
        for j in range(-n, n + 1):
            x, y = i * CELL, j * CELL
            H[i, j] = height(x, y)
    cnt = 0
    for (i, j), h in H.items():
        if h < 4:
            continue
        x, y = i * CELL + r.uniform(-3, 3), j * CELL + r.uniform(-3, 3)
        carved = abs(h - base_height(i * CELL, j * CELL)) > 0.01
        top = h if carved else h + r.uniform(-7, 9)
        low = min(H.get((i + a, j + b), 0.0) for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)))
        z0 = max(-3.0, min(low, h) - 26)
        for cx, cy, cz, yaw, (ix, iy) in CAVES:            # rock above the cave mouth and the tunnel behind it, none inside
            u, v = (x - cx) * ix + (y - cy) * iy, abs((x - cx) * iy) + abs((y - cy) * ix)
            if -16 < u < 44 and v < 26:
                top = max(top, cz + 52 + r.uniform(0, 16))
                z0 = cz + 21.5 if u < 30 else cz - 8
        if top - z0 < 3:
            continue
        m = max(1, round((top - z0) / 34))
        dz = (top - z0) / m
        for k in range(m):
            put(r.choice(lib), x, y, z0 + k * dz, r.choice((0, 90, 180, 270)) + r.uniform(-12, 12), (r.uniform(1.0, 1.12), r.uniform(1.0, 1.12), (dz + (3 if k < m - 1 else 0)) / 32))
            cnt += 1
    clear = [(q[0], q[1]) for q in PATH]
    for cx, cy, w, d, z in FLATS.values():                       # rubble along the foot of the cliffs round the flat areas
        for _ in range(int(w + d) // 2):
            side, t = r.randrange(4), r.uniform(-0.5, 0.5)
            x, y = (cx + t * w, cy + (d / 2 + 1) * (1 if side == 0 else -1)) if side < 2 else (cx + (w / 2 + 1) * (1 if side == 2 else -1), cy + t * d)
            o = V((x - cx, y - cy)).normalized() * 22
            if base_height(x + o.x, y + o.y) < z + 20 or any((x - c[0]) ** 2 + (y - c[1]) ** 2 < 22 ** 2 for c in clear):
                continue
            if any(abs(x - c[0]) < 22 and abs(y - c[1]) < 26 for c in CAVES):
                continue
            k = r.uniform(0.18, 0.5)
            put(r.choice(lib), x, y, z - 1, r.uniform(0, 360), (k, k, k * r.uniform(0.7, 1.5)), (r.uniform(-9, 9), r.uniform(-9, 9)))
            cnt += 1
    for _ in range(420):                                         # big leaning buttresses break the grid
        a, q = r.uniform(0, 360), r.uniform(150, 438)
        p = pol(a, q)
        if any((p.x - c[0]) ** 2 + (p.y - c[1]) ** 2 < 46 ** 2 for c in clear):
            continue
        if any(abs(p.x - f[0]) < f[2] / 2 + 34 and abs(p.y - f[1]) < f[3] / 2 + 34 for f in FLATS.values()):
            continue
        if any(t[0][0] - 20 < q < t[-1][0] + 30 and (pol(lerp_at(t, q), q) - p).length < 47 for t, _b in RIVERS.values()):
            continue
        h = base_height(p.x, p.y)
        low = max(-4.0, h - r.uniform(50, 90))
        w = r.uniform(1.1, 1.75)
        put(r.choice(lib), p.x, p.y, low, r.uniform(0, 360), (w, w * r.uniform(0.7, 1.0), (h + r.uniform(8, 30) - low) / 32), (r.uniform(-6, 6), r.uniform(-6, 6)))
        cnt += 1
    for k in range(26):                                          # crater teeth
        a = k * 360 / 26 + r.uniform(-4, 4)
        if min(abs((a - b + 180) % 360 - 180) for b in (80, 185)) < 13 or min(abs((a - lerp_at(RIVERS[q][0], 115) + 180) % 360 - 180) for q in ("R1", "R2", "R3")) < 17:
            continue
        p = pol(a, 114 + r.uniform(-5, 5))
        put(r.choice(lib), p.x, p.y, 430, a + r.uniform(-15, 15), (1.0, 0.95, r.uniform(44, 84 - 34 * max(0.0, math.cos(math.radians(a + 60)))) / 32), (r.uniform(-4, 4), r.uniform(-4, 4)))
        cnt += 1
    print("MASSIF chunks", cnt)


def lava_slab(name, size, at, yaw=0.0, jag=0.1, cuts=4):
    P = RR.Part()
    RR.R(P, rnd, size, (0, 0, 0), pal=RR.LAVA_BODY, colfn=RR.lava_colfn(rnd), poke=True, jag=jag, cuts=cuts, bevel=0.5)
    part_obj(name, P, "Lava_Neon", at, yaw)


def glow(x, y, z, energy, size=8.0):
    pt = bpy.data.lights.new("glow", "POINT")
    pt.energy, pt.color, pt.shadow_soft_size = energy, (1.0, 0.36, 0.08), size
    link(bpy.data.objects.new("glow", pt)).location = (x, y, z)


def lava(lights=True):
    for k in range(7):                                                   # crater lake of overlapping plates
        p = pol(k * 60, 0 if k == 6 else 30)
        lava_slab("lake", (66, 66, 3), (p.x, p.y, H_LAKE - 3 + 0.15 * k), k * 31)
    for name, (tab, br) in RIVERS.items():
        tr = TREADS[name]
        if name != "R1b":
            for q in (60, 80):
                p = pol(lerp_at(tab, q), q)
                lava_slab("outlet", (30, 22, 3), (p.x, p.y, H_LAKE - 3.2 + q / 400), lerp_at(tab, q), 0.05)
        for i, (r0, r1, top) in enumerate(tr):
            nxt = tr[i + 1][2] if i + 1 < len(tr) else 0.0
            a = lerp_at(tab, r1)
            d = (pol(lerp_at(tab, r1 + 5), r1 + 5) - pol(lerp_at(tab, r1 - 5), r1 - 5)).normalized()
            c = pol(a, r1) - d * 24
            zs = max(0.4, (top - nxt) / 16)
            inst("lava_tier", c.x, c.y, nxt, math.degrees(math.atan2(d.y, d.x)) + 90, (1.3, 1.0, zs))
            if lights and i % 2 == 0:
                q = pol(a, r1 + 18)
                glow(q.x, q.y, (top + nxt) / 2 + 14, 60000)
        r = random.Random(3)
        for i, (r0, r1, top) in enumerate(tr[1:]):                  # basalt banks beside the falls
            for sg in (-1, 1):
                if br and abs((r0 + r1) / 2 - br[0]) < 34:
                    continue
                p = pol(lerp_at(tab, r1 - 8), r1 - 8) + pol(lerp_at(tab, r1), 1).orthogonal() * sg * r.uniform(23, 27)
                if any((p.x - c[0]) ** 2 + (p.y - c[1]) ** 2 < 24 ** 2 and abs(c[2] - top) < 40 for c in PATH):
                    continue
                inst("boulder_cluster@dark", p.x, p.y, top - 3, r.uniform(0, 360), r.uniform(0.7, 1.0))
        if name in ("R1", "R2", "R3"):                                   # channels on the plain
            a = tab[-1][1]
            d = pol(a, 1)
            r = tr[-1][1] + 22
            while r < 520:
                c = pol(a, r)
                inst("lava_channel", c.x, c.y, 0, a + 90)
                r += 31
            c = pol(a, r + 8)
            mock("lava_pool", (c.x, c.y, 0), a, scale=1.5)


def smoke():
    r = random.Random(9)
    for k in range(46):
        t = k / 45
        size = 24 + 78 * t
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=size * r.uniform(0.75, 1.1),
                                              location=(60 * t + 150 * t * t + r.uniform(-1, 1) * (26 + 50 * t), 40 * t + r.uniform(-1, 1) * (26 + 50 * t), 500 + 430 * t))
        o = bpy.context.active_object
        b = int(t * 5)
        m = emit_mat(f"smoke{b}", [(0.60, 0.17, 0.05), (0.30, 0.11, 0.08), (0.16, 0.09, 0.10), (0.11, 0.08, 0.10), (0.09, 0.07, 0.10), (0.09, 0.07, 0.11)][b], 0.75)
        if len(m.node_tree.nodes) == 2:                          # part glow, part lit surface, slightly transparent
            nt = m.node_tree
            e = next(n for n in nt.nodes if n.type == "EMISSION")
            out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
            df, a1, tr, mx = (nt.nodes.new(q) for q in ("ShaderNodeBsdfDiffuse", "ShaderNodeAddShader", "ShaderNodeBsdfTransparent", "ShaderNodeMixShader"))
            df.inputs[0].default_value = (0.16, 0.13, 0.15, 1)
            mx.inputs[0].default_value = 0.72
            nt.links.new(e.outputs[0], a1.inputs[0])
            nt.links.new(df.outputs[0], a1.inputs[1])
            nt.links.new(tr.outputs[0], mx.inputs[1])
            nt.links.new(a1.outputs[0], mx.inputs[2])
            nt.links.new(mx.outputs[0], out.inputs[0])
        o.data.materials.append(m)
        o.visible_shadow = False


def lay_paths():
    r = random.Random(4)
    done = set()
    for key, pieces in ROUTES.items():
        for i, (kind, a, b, h) in enumerate(pieces):
            tag = (round(a.x), round(a.y), round(b.x), round(b.y))
            if tag in done:
                continue
            done.add(tag)
            d = b - a
            yaw, c = math.degrees(math.atan2(d.y, d.x)), (a + b) / 2
            if any(abs(c.x - f[0]) < f[2] / 2 and abs(c.y - f[1]) < f[3] / 2 for f in FLATS.values()):
                continue                                                 # on the tiled plateaus no extra slab
            if kind == "bridge":
                inst("wooden_bridge", c.x, c.y, h - 16, yaw)
                continue
            deep = 14.0 if key == "ring" else 64.0
            deep = min(deep, h + 3)
            P, S, L = RR.Part(), RR.Part(), RR.Part()
            if kind == "stair":
                inst("rock_stairs@dark", c.x, c.y, h, yaw - 90)
                RR.R(P, r, (33, 22, deep), (0, 0, -deep - 0.2), pal=PAL_VOLC, jag=0.04, cuts=2, bevel=0.9)
            else:
                ln = d.length + 7
                RR.R(P, r, (ln, 23, deep), (0, 0, -deep - 1.4), pal=PAL_VOLC, jag=0.05, cuts=2, bevel=0.9)
                RR.R(S, r, (ln, 18.5, 2.0), (0, 0, -2.0 + r.uniform(0, 0.12)), pal=PAL_PATH, jag=0.02, cuts=1, bevel=0.4, poke=False)
                if key != "ring" and d.length > 7:                       # rail on the open (outer) side, lantern on every other flat
                    out = 1 if (V((-d.y, d.x)).dot(c)) > 0 else -1
                    y, n = out * 9.6, max(1, round(d.length / 9))
                    for k in range(n + 1):
                        x = -d.length / 2 + d.length * k / n
                        RR.timber(S, r, (x, y, -1), (x, y, 5.2), 1.1, 1.1)
                    RR.timber(S, r, (-d.length / 2 - 1, y, 4.4), (d.length / 2 + 1, y, 4.4), 0.9, 0.9)
                    if i % 4 == 0:
                        RR.timber(S, r, (0, y, 0), (0, y, 10), 1.2, 1.2)
                        RR.lantern(L, r, (0, y, 10.2), 1.9)
            for nm, q, role in (("path base", P, "Rock"), ("path", S, "Rock"), ("path light", L, "Lantern_Neon")):
                part_obj(nm, q, role, (c.x, c.y, h), yaw)


def pillar(x, y, z, h, w=8.0):
    P = RR.Part()
    R(P, (w + 3, w + 3, 3), (0, 0, 0), pal=PAL_RUIN, jag=0.03, cuts=0, bevel=0.5)
    R(P, (w, w, h), (0, 0, 2.5), (0, 0, 6), pal=PAL_RUIN, jag=0.05, cuts=1)
    if h > 24:
        R(P, (w + 3, w + 3, 3.4), (0, 0, h + 1.5), pal=PAL_RUIN, jag=0.04, cuts=1, bevel=0.5)
    part_obj("pillar", P, "Rock", (x, y, z))


RED, BLUE, VIO = (0.78, 0.1, 0.08), (0.12, 0.4, 0.95), (0.5, 0.12, 0.7)


def furnish(people=True):
    for cx, cy, w, d, z in FLATS.values():
        for i in range(w // 32):
            for j in range(d // 48):
                inst("basalt_tier", cx - w / 2 + 16 + 32 * i, cy - d / 2 + 24 + 48 * j, z - 16)
                if z > 16:
                    inst("basalt_tier", cx - w / 2 + 16 + 32 * i, cy - d / 2 + 24 + 48 * j, z - 32)
    for cx, cy, cz, yaw, (ix, iy) in CAVES:
        inst("cave_entrance@dark", cx, cy, cz, yaw)
        glow(cx - ix * 2, cy - iy * 2, cz + 9, 2500, 1.0)
    # outpost: courtyard in the middle, houses round it, gate and spur stairs in the east
    inst("rock_stairs@dark", 508, -172, 0, 90)
    house("palisade-gate", 484, -172, 16, 90)
    for key, x, y, yaw, size in (("long-hut", 388, -124, 0, (52, 28)), ("loot-hut", 462, -128, 0, (28, 26)), ("hut-ribs", 322, -168, 90, (28, 26)), ("hut-scrap", 402, -232, 180, (28, 26))):
        mock("pad", (x, y, 15.6), yaw, size=size)
        house(key, x, y, 17.4, yaw)
    house("watchtower", 350, -234, 16, 180)
    for x, y, k in ((372, -206, 0.5), (446, -240, 0.4), (424, -186, 0.35), (462, -196, 0.3)):
        inst("boulder_cluster@dark", x, y, 16, x % 90, k)
    inst("rock_arch@dark", 309, -276, 16, 73 + 90)
    P = RR.Part()
    RR.R(P, rnd, (900, 26, 0.8), (0, 0, 0), pal=PAL_ROAD, poke=False, jag=0.004, cuts=0, bevel=0.3)
    part_obj("spur road", P, "Rock", (973, -172, 0))
    # mine: supports, ore, rails; ruins: pillars and arch; crater: ritual platform with a causeway
    for x in (-96, -28):
        mock("support", (x, -334, 128), 0, scale=0.8)
    inst("crystal_cluster", -100, -358, 128, 20, 0.8)
    inst("crystal_cluster", -24, -336, 128, 70, 0.6)
    for x, y, h in ((-274, 98, 30), (-274, 68, 22), (-274, 34, 30), (-208, 98, 30), (-206, 34, 16)):
        pillar(x, y, 288, h)
    inst("rock_arch@dark", -243, 22, 288, 0)
    P = RR.Part()
    R(P, (44, 44, 24), (0, 0, 0), pal=PAL_VOLC, jag=0.06, cuts=3)
    R(P, (36, 36, 2.4), (0, 0, 23.6), pal=PAL_RUIN, jag=0.03, cuts=1, bevel=0.5)
    R(P, (50, 14, 20), (42, 0, 3), pal=PAL_VOLC, jag=0.04, cuts=1)
    part_obj("ritual platform", P, "Rock", (0, 0, H_RING - 26))
    for a in (45, 135, 225, 315):
        p = pol(a, 18)
        pillar(p.x, p.y, H_RING, 15, 4.5)
    if not people:
        return
    for x, y, z, yw in ((400, -176, 16, 200), (384, -190, 16, 160), (350, -186, 16, 90), (428, -160, 16, 250), (262, -341, 16, 120), (246, -352, 16, 120),
                        (-40, -352, 128, 60), (-84, -350, 128, 0), (-250, 50, 288, 0), (-222, 78, 288, 0), pol(20, 78).to_tuple() + (448, 0), pol(150, 78).to_tuple() + (448, 0)):
        figure((x, y, z), RED, yw)
    figure((396, -150, 16), VIO, 200, 1.6)
    figure((0, 0, H_RING), VIO, 0, 2.6)
    for x, y, z in ((-262, 84, 288), (-218, 50, 288), (-100, -340, 128), (12, 10, H_RING), (330, -190, 16), (412, -146, 16)):
        crate(x, y, z)


def surroundings(hide=()):
    r = random.Random(12)
    for _ in range(2300):
        a, q = r.uniform(0, 360), 500 + 3800 * r.random() ** 1.3
        p = pol(a, q)
        if abs(p.y + 172) < 34 and p.x > 0 or any((p - V(h[:2])).length < h[2] for h in hide):
            continue
        if min(abs((a - RIVERS[k][0][-1][1] + 180) % 360 - 180) for k in ("R1", "R2", "R3")) < 6 and q < 620:
            continue
        if q > 560 and r.random() < 0.9:
            inst("pine_stand", p.x, p.y, 0, r.uniform(0, 360), r.uniform(1.3, 2.3))
        else:
            inst("boulder_cluster@dark", p.x, p.y, -1, r.uniform(0, 360), r.uniform(0.8, 1.9))


def volcano(people=True, plume=True, lights=True, hide=(), trees=True):
    rnd.seed(7)
    massif()
    lava(lights)
    lay_paths()
    furnish(people)
    if trees:
        surroundings(hide)
    if plume:
        smoke()
    if lights:
        glow(0, 0, 500, 1.6e6, 40)


# ------------------------------------------------------------------ views
def do_aerial(draft):
    s = new_scene(1500, 1000, 16 if draft else 56)
    volcano(hide=((930, -770, 330),))
    shoot(s, "04-slice-luftbild.jpg", (1040, -850, 560), (80, -60, 200), 31)


def do_outpost(draft):
    s = new_scene(1500, 950, 16 if draft else 64, strength=1.05)
    volcano()
    figure((452, -226, 16), BLUE, 60)
    shoot(s, "05-slice-vorposten.jpg", (486, -244, 25), (403, -188, 64), 17)


def do_bridge(draft):
    s = new_scene(1500, 950, 16 if draft else 64)
    volcano()
    figure((284, -323, 16), BLUE, 120)
    shoot(s, "06-slice-bruecke-mine.jpg", (311, -293, 31), (190, -376, 44), 27)


# ------------------------------------------------------------------ module lineup
def do_lineup(draft):
    s = new_scene(1500, 1500, 16 if draft else 48, ground="#6A6058", sun_dir=(-0.5, -0.6, 0.75), sun=2.6, strength=0.9, flat=(0.62, 0.56, 0.56))
    chunks = chunk_library(3)
    K, D, N = "Kit", "neu: dunkle Variante", "neu"
    cells = [("basalt_tier", "Basaltebene", "Plateau, Kampffläche", K, 0.8), ("lava_tier", "Lavastufe", "Lavafall, Gefahr", K, 0.8), ("lava_channel", "Lavakanal", "Grenze, Hindernis", K, 1.0),
             ("wooden_bridge", "Holzbrücke", "Engpass über Lava", K, 1.1),
             ("rock_stairs@dark", "Treppe", "16 Studs hoch", D, 1.1), ("cave_entrance@dark", "Höhleneingang", "Mine, Lavakammer-Route", D, 1.0), ("rock_arch@dark", "Felsbogen", "Torweg", D, 1.1),
             ("boulder_cluster@dark", "Felsbrocken", "Deckung", D, 1.3),
             ("chunk", "Basaltblöcke", "Massiv, Kraterrand", N, 0.54), ("path", "Gesimsweg", "Weg am Hang", N, 1.1), ("tunnel", "Tunnel-Set", "Mine, Innenraum", N, 0.85), ("support", "Minenstütze", "Deckung im Stollen", N, 1.2),
             ("lava_pool", "Lavabecken", "Ende eines Stroms", N, 0.85), ("pillar", "Tempelsäule", "Deckung, Ruinen", N, 0.85), ("pad", "Hausplatz", "Boden der Hütten", N, 0.8), ("crystal_cluster", "Kristall", "Beute-Hinweis", K, 1.0)]
    for i, (key, nm, role, state, sc) in enumerate(cells):
        x, y = (i % 4 - 1.5) * 72, 168 - (i // 4) * 112
        if key == "chunk":
            for k, me in enumerate(chunks):
                put(me, x - 20 + 20 * k, y + (6 if k == 1 else -4), 0, k * 40, (sc, sc, sc * (1.2 if k == 1 else 0.8)))
        elif key == "path":
            P = RR.Part()
            R(P, (40, 20, 10), (0, 0, 0), pal=PAL_VOLC)
            R(P, (38, 16, 2), (0, 0, 10), pal=PAL_PATH, jag=0.02, cuts=0, bevel=0.4)
            for k in range(5):
                RR.timber(P, rnd, (-18 + 9 * k, -7.6, 11), (-18 + 9 * k, -7.6, 17), 1.1, 1.1)
            RR.timber(P, rnd, (-19, -7.6, 16.2), (19, -7.6, 16.2), 0.9, 0.9)
            part_obj("path", P, "Rock", (x, y, 0), 0, sc)
        elif key == "pillar":
            for k, h in enumerate((30, 18, 26)):
                pillar(x - 17 + 17 * k, y, 0, h * sc, 7)
        elif key in ("tunnel", "support", "lava_pool", "pad"):
            mock(key, (x, y, 0), 0, scale=sc)
        else:
            inst(key, x, y, 0, 0 if key != "rock_stairs@dark" else 25, sc)
        col = {K: (0.95, 0.92, 0.85), D: (1.0, 0.78, 0.35), N: (1.0, 0.5, 0.22)}[state]
        label(nm, (x, y - 57, 14), 5.7, (52, 0, 0), col, sub=f"{role}\n{state}")
        figure((x + 29, y - 14, 0), BLUE)
    shoot(s, "01-modul-uebersicht.jpg", (0, -642, 484), (0, -24, 0), ortho=302)


# ------------------------------------------------------------------ top-down zone map: the same model from above
def do_map(draft):
    s = new_scene(1600, 1600, 14 if draft else 40, ground="#4F5138", sun_dir=(-0.5, 0.55, 0.9), sun=2.9, strength=0.8, flat=(0.6, 0.58, 0.62))
    volcano(people=False, plume=False, lights=False)
    T = 760.0

    def line(pieces, col, w=9.0, dashed=False):
        pts = samples(pieces, 1e9)
        q = [V(p[:2]) for p in pts]
        out = [q[0]]
        for p in q[1:]:
            if (p - out[-1]).length > 2:
                out.append(p)
        strip(out, (0.02, 0.02, 0.03), T - 4, w + 5)
        strip(out, col, T, w, dashed)
    Y, B, G, GB = (1.0, 0.78, 0.05), (0.10, 0.50, 1.0), (0.2, 0.9, 0.2), (0.62, 1.0, 0.55)
    line(ROUTES["yellow"], Y)
    line(ROUTES["blue"], B)
    line(ROUTES["green"], G)
    line(ROUTES["back"], GB)
    line(ROUTES["ring"], (0.9, 0.9, 0.95), 5)
    tunnel = [V((-62, -350)), V((-62, -290)), V((-30, -190)), V((0, -120)), pol(-100, 78)]
    short = [V((-30, -190)), V((120, -150)), V((250, -70)), V((330, -60)), V((340, -110))]
    for t in (tunnel, short):
        strip(t, (0.02, 0.02, 0.03), T - 4, 12)
        strip(t, B if t is tunnel else (0.2, 0.95, 0.95), T, 7, True)
    # bridges, camps, loot
    for key in ROUTES:
        for kind, a, b, h in ROUTES[key]:
            if kind == "bridge":
                d, c = b - a, (a + b) / 2
                P = RR.Part()
                RR.R(P, rnd, (36, 15, 1), (0, 0, 0), pal=RR.WOOD, jag=0, cuts=0, bevel=0.2, poke=False, colfn=lambda n, c_: (0.75, 0.36, 0.12))
                part_obj("bridge mark", P, "Rock", (c.x, c.y, T + 6), math.degrees(math.atan2(d.y, d.x)))
    for x, y in ((398, -182), (282, -322), (-40, -352), (-252, 52), (0, 0), pol(20, 78).to_tuple(), pol(36, 390).to_tuple()):
        marker(x, y, T + 10, (0.9, 0.03, 0.02), 13, 12)
    for x, y in ((392, -124), (462, -128), (322, -168), (402, -232), (-90, -364), (-222, 84), (-262, 90), (16, 14), pol(165, 160).to_tuple()):
        marker(x, y, T + 10, (1.0, 0.62, 0.0), 10, 12)
    W, z = (1.0, 0.97, 0.9), T + 60

    def call(txt, at, to, size=23, col=W):
        strip([V(at), V(to)], (0.95, 0.95, 0.95), T + 30, 2.5)
        label(txt, (*at, z), size, col=col)
    call("1  Krater +448\nBoss, Ritualplattform", (-370, 560), (-10, 20))
    call("2  Lavaströme\nR1 (Südost), R2 (Nord), R3 (West)", (190, 640), (-80, 330), col=(1, 0.6, 0.3))
    call("3  Mine +128\nLavakammer darunter", (-190, -590), (-66, -372), col=(0.55, 0.78, 1))
    call("4  Vorposten +16\n4 Häuser, Hof, Wachturm", (590, -330), (470, -215), col=(1, 0.85, 0.5))
    call("5  Ruinen +288\nTruhen, Elitewache", (-590, 290), (-280, 80))
    call("6  Gipfelpfad\noffen, Patrouille", (590, 270), (330, 215), col=(1, 0.85, 0.2))
    call("Lavakammer-Route (gedeckt, riskant,\nlänger als außen), kommt im Hof heraus", (560, 60), (342, -84), 19, (0.4, 1, 1))
    call("Brücke Vorposten-Mine", (110, -590), (262, -345), 19)
    call("Brücke Rückweg", (-560, -300), (-250, -184), 19)
    strip([V((560, -172)), V((800, -172))], (0.95, 0.8, 0.5), T, 6)
    label("Zufahrt nach Osten:\nStraße x = 7000", (665, -218, z), 17, col=(1, 0.85, 0.5))
    # exits in their true directions (world -Z = north = up): aschentor (+1700, +3700 north), lavafaehre (+500, 6200 south)
    for d, at, txt, lx in ((V((1700, 3700)), V((400, 560)), "Ausgang ext_aschentor\n4072 Studs, NNO", 70), (V((500, -6200)), V((300, -560)), "Ausgang ext_lavafaehre\n6220 Studs, Süden", 180)):
        d = d.normalized()
        strip([at, at + d * 130], (0.4, 1, 0.4), T, 8)
        marker(*(at + d * 145), T, (0.4, 1, 0.4), 18, 10)
        label(txt, (at.x + lx + 110, at.y + d.y * 65, z), 19, col=(0.6, 1, 0.6))
    strip([V((-690, 600)), V((-690, 700))], W, T, 7)
    marker(-690, 712, T, W, 18, 10)
    label("N  (Welt -Z)", (-690, 570, z), 20, col=W)
    label("gelb: Gipfelpfad (offen)\nblau: Minenweg, gestrichelt = im Berg\nhellgrün: Mine - Ruinen\ngrün: Kammweg Ruinen - Krater\ntürkis: Lavakammer-Route (schematisch)\nweiß: Kraterring", (-560, -520, z), 18, col=W)
    label("rot: Gegner   gold: Beute   braun: Brücke", (-545, -640, z), 18, col=W)
    strip([V((-740, -720)), V((-484, -720))], W, T, 7)
    label("256 Studs", (-612, -742, z), 18, col=W)
    s.render.image_settings.quality = 78
    shoot(s, "02-zonenkarte.jpg", (0, 0, 2600), (0, 0, 0), ortho=1560, up_north=True)


# ------------------------------------------------------------------ cross-section of the same profile
def backdrop():
    """Dusk gradient behind the orthographic section (a horizontal ortho camera sees only one sky colour)."""
    me = bpy.data.meshes.new("backdrop")
    me.from_pydata([(-900, 400, -420), (900, 400, -420), (900, 400, 620), (-900, 400, 620)], [], [(0, 1, 2, 3)])
    m = emit_mat("backdrop", (1, 1, 1))
    nt = m.node_tree
    e = next(n for n in nt.nodes if n.type == "EMISSION")
    tc, sep, cr = (nt.nodes.new(q) for q in ("ShaderNodeTexCoord", "ShaderNodeSeparateXYZ", "ShaderNodeValToRGB"))
    el = cr.color_ramp.elements
    el[0].position, el[0].color = 0.36, (0.04, 0.03, 0.04, 1)
    el[1].position, el[1].color = 1.0, (0.09, 0.08, 0.18, 1)
    for p, c in ((0.415, (0.60, 0.22, 0.09, 1)), (0.65, (0.28, 0.14, 0.20, 1))):
        q = el.new(p)
        q.color = c
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs[2], cr.inputs[0])
    nt.links.new(cr.outputs[0], e.inputs[0])
    me.materials.append(m)
    link(bpy.data.objects.new("backdrop", me)).visible_shadow = False


def do_section(draft):
    s = new_scene(1600, 1050, 14 if draft else 48, ground=None, sun_dir=(-0.45, -0.8, 0.6), sun=2.0, strength=0.6)
    backdrop()
    west, east = 165.0, math.degrees(math.atan2(FLATS["outpost"][1], FLATS["outpost"][0]))     # bent cut: ruins - crater - outpost

    def top(q):
        p = pol(west if q < 0 else east, abs(q))
        return height(p.x, p.y)
    # rooms: x0, x1, floor, ceiling, kind
    rooms = [(-190, 210, -224, -128, "lava"), (-14, 14, -128, 437, "shaft"),
             (230, 298, 16, 48, "hall"), (208, 230, -160, 48, "stair"),
             (-300, -30, 128, 160, "mine"), (30, 226, 128, 160, "mine"), (30, 170, 208, 240, "mine"), (-196, -30, 208, 240, "mine"),
             (-212, -194, -160, 288, "stair"), (-190, -110, 288, 336, "temple"), (74, 92, 160, 448, "stair"), (152, 170, 128, 240, "stair")]
    P = RR.Part()
    r = random.Random(8)
    D = 44.0
    solid = {}
    for ix in range(-31, 32):
        x = ix * 16.0
        t = max(top(x) if abs(x) > LAKE else H_LAKE - 3, 0.0)
        for iz in range(-17, 34):
            z = iz * 16.0
            if z < t - 4 and not any(q[0] < x + 7 and x - 7 < q[1] and q[2] < z + 15.5 and z + 0.5 < q[3] for q in rooms):
                solid[ix, iz] = min(16.0, t - z)
    left = set(solid)
    for ix, iz in sorted(solid):                                        # merge the 16 stud raster into irregular big blocks
        if (ix, iz) not in left:
            continue
        for w, h in r.choice((((3, 2), (2, 2), (2, 1), (1, 2), (1, 1)), ((2, 3), (2, 2), (1, 2), (2, 1), (1, 1)), ((2, 1), (1, 2), (1, 1)))):
            block = [(ix + a, iz + b) for a in range(w) for b in range(h)]
            if all(q in left and (solid[q] == 16.0 or q[1] == iz + h - 1) for q in block):
                break
        left -= set(block)
        hh = (h - 1) * 16 + min(solid[ix + a, iz + h - 1] for a in range(w))
        z, x = iz * 16.0, (ix + (w - 1) / 2) * 16.0
        pal = {"dark": "#241E1C", "mid": "#3D332E", "light": "#5B4C43"} if z < -1 and (z < -250 or abs(x) > 300) else PAL_VOLC
        RR.R(P, r, (w * 16 + 1.4, D, hh + 1.2), (x, r.uniform(-1.5, 1.5), z - 0.6), pal=pal, jag=0.035, cuts=2, bevel=1.1)
    part_obj("section rock", P)
    Bk, Fl, W, L, LN = RR.Part(), RR.Part(), RR.Part(), RR.Part(), RR.Part()
    WARM, HOT = {"dark": "#3A2A20", "mid": "#5C4433", "light": "#7A5C44"}, {"dark": "#38180F", "mid": "#5E2816", "light": "#863A1C"}
    for x0, x1, z0, z1, kind in rooms:
        RR.R(Bk, r, (x1 - x0 + 12, 4, z1 - z0 + (0 if kind in ("stair", "shaft") else 6)), ((x0 + x1) / 2, D / 2 - 3, z0 - 3), pal=HOT if kind in ("lava", "shaft") else WARM, jag=0, cuts=0, bevel=0.2, poke=False)
        if kind in ("mine", "temple", "hall"):
            a = x0
            while a < x1 - 1:                                             # floor, leaving the stair wells open
                b = min(a + 8, x1)
                if not any(q[4] == "stair" and q[0] < b - 1 and a + 1 < q[1] and q[2] < z0 - 1 and z0 < q[3] - 1 for q in rooms):
                    RR.R(Fl, r, (b - a + 0.6, 30, 3), ((a + b) / 2, -3, z0 - 3), pal=PAL_PATH, jag=0.01, cuts=0, bevel=0.3, poke=False)
                a = b
            n = max(2, round((x1 - x0) / 34))
            for k in range(n + 1):
                x = x0 + 4 + (x1 - x0 - 8) * k / n
                if kind == "temple":
                    RR.R(Fl, r, (6, 6, z1 - z0), (x, -10, z0), pal=PAL_RUIN, jag=0.03, cuts=0, bevel=0.4, poke=False)
                else:
                    RR.timber(W, r, (x, -14, z0), (x, -14, z1 - 3), 2.4, 2.4)
            if kind != "temple":
                RR.timber(W, r, (x0, -14, z1 - 3), (x1, -14, z1 - 3), 2.8, 2.8)
            for k in range(max(1, round((x1 - x0) / 80))):
                x = x0 + 26 + k * 80
                RR.lantern(LN, r, (x, -13, z1 - 14), 2.6)
                glow(x, -22, z1 - 12, 26000, 3)
        if kind == "stair":                                               # zigzag flights
            z, k, w = z0, 0, x1 - x0
            while z < z1 - 10:
                a, b = (x0 + 2, x1 - 2) if k % 2 == 0 else (x1 - 2, x0 + 2)
                RR.timber(W, r, (a, -8, z), (b, -8, z + min(w - 4, z1 - z)), 9.0, 2.4)
                z += w - 4
                k += 1
    RR.R(L, r, (410, 34, 9), (10, 0, -226), pal=RR.LAVA_BODY, colfn=RR.lava_colfn(r), jag=0.02, cuts=0, bevel=0.5)
    for z in range(-216, 430, 34):
        RR.R(L, r, (r.uniform(17, 22), 12, 38), (r.uniform(-1.5, 1.5), 9, z), pal=RR.LAVA_BODY, colfn=RR.lava_colfn(r), jag=0.07, cuts=2, bevel=0.5)
    RR.R(L, r, (128, 34, 6), (0, 0, H_LAKE - 5), pal=RR.LAVA_BODY, colfn=RR.lava_colfn(r), jag=0.03, cuts=1, bevel=0.5)
    # chamber: basalt causeways at -160; the west one reaches the west stair well (covered loot route, longer than the outside path)
    for x, w in ((-142, 116), (-62, 60), (62, 60), (150, 130)):
        RR.R(Fl, r, (w, 24, 7), (x, -4, -167), pal=PAL_VOLC, jag=0.05, cuts=1)
        RR.R(Fl, r, (16, 16, 60), (x, 2, -224), pal=PAL_VOLC, jag=0.08, cuts=2)
    RR.timber(W, r, (-36, -6, -161), (36, -6, -161), 12, 1.6)              # bridge past the lava fall
    R(Fl, (40, 26, 26), (0, 0, H_RING - 26), pal=PAL_VOLC, jag=0.05, cuts=2)
    for nm, q, role in (("room back", Bk, "Rock"), ("floors", Fl, "Rock"), ("timber", W, "Rock"), ("lava", L, "Lava_Neon"), ("lanterns", LN, "Lantern_Neon")):
        part_obj(nm, q, role)
    for x, z, e in ((-110, -190, 3e5), (110, -190, 3e5), (0, 60, 1.2e5), (0, 260, 1.2e5), (0, 470, 5e5)):
        glow(x, -36, z, e, 12)
    # surface: houses, bridges, people (figures 3x so that they can be seen)
    house("long-hut", 372, -4, 16, 0)
    house("loot-hut", 414, -4, 16, 0)
    house("watchtower", 446, -4, 16, 0)
    for x in (-284, -262, -240, -218):
        pillar(x, 0, 288, 30 if x != -262 else 18, 7)
    inst("crystal_cluster", -262, -8, 128, 0, 0.9)
    inst("crystal_cluster", 124, -8, 208, 0, 0.8)
    for x, z, c, k in ((342, 16, BLUE, 3), (396, 16, RED, 3), (270, 16, RED, 3), (-120, 128, RED, 3), (110, 128, RED, 3), (56, 208, RED, 3), (-110, 208, RED, 3), (-150, 288, RED, 3), (-250, 288, RED, 3),
                       (150, -160, RED, 3), (0, 448, VIO, 5), (-78, 448, RED, 3)):
        figure((x, -17, z), c, 0, k)
    for x, z in ((-128, 288), (-60, 128), (190, 128), (12, 448), (432, 16)):
        crate(x, -19, z, 3.0)
    crate(-160, -11, -160, 3.0)                                           # chamber loot on the west causeway
    PT = RR.Part()                                                        # plate so that the labels stand on calm ground
    T = (1.0, 0.95, 0.85)
    for txt, x, z, col in (("Ebene +3   +448 bis +512\nKrater: Boss, Ritualplattform", -430, 470, T), ("Ebene +2   +288 bis +448\nRuinen, Tempelhalle: Truhen", -515, 330, T),
                           ("Ebene +1   +128 bis +288\nBergwerk: Erz, Kristall, Engpässe", -530, 190, T), ("Ebene 0   Boden und Vorposten +16\nHäuser, Hof, Einstieg", -530, 60, T),
                           ("Ebene -1   -224 bis -128\nLavakammer: Stege, Beute, Treppen", -400, -170, T),
                           ("Vorposten +16", 410, 100, (1, 0.85, 0.5)), ("Treppe aus der Lavakammer\n(im Schnitt gestaucht)", 400, -100, (0.5, 1, 1)),
                           ("Lavaschacht", 235, 380, (1, 0.6, 0.3))):
        label(txt, (x, -70, z), 15, (90, 0, 0), col)
    RR.timber(PT, r, (180, -40, 372), (16, -40, 330), 2, 2)
    part_obj("pointer", PT)
    label("Geknickter Schnitt: links Richtung Ruinen, rechts Richtung Vorposten. Gleiches Höhenprofil wie Karte und Luftbild.\nblau Spieler, rot Gegner, violett Boss (Figuren 3x)", (-30, -70, -304), 13, (90, 0, 0), T)
    shoot(s, "03-querschnitt.jpg", (-30, -2000, 112), (-30, 0, 112), ortho=1350)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    todo = [a for a in argv if not a.startswith("--")] or ["lineup", "map", "section", "aerial", "outpost", "bridge"]
    for t in todo:
        {"bridge": do_bridge, "lineup": do_lineup, "map": do_map, "section": do_section, "aerial": do_aerial, "outpost": do_outpost}[t]("--draft" in argv)
