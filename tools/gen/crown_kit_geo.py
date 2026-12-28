"""Mesh helpers of the Crown townhouse kit (tools/gen/crown_kit.py). Blender-embedded Python only.

Flat-colour toy style: no texture, no UVs that matter. `CP` is a TP (tools/gen/town_kit_geo.py) with its OWN `emit`: every face cell
name maps to one flat palette colour (`PAL`), the vertex colour attribute `Col` holds sRGB(colour x simple AO x tint) as
tools/gen/characters/export_hero.py does (Roblox reads COLOR_0 as sRGB), and the material is one white flat material that carries no
texture. Importing town_kit_geo re-fills EG.CELL with the Greenvale cell names and `tile_face` defaults to the cell "roof red", so
the palette covers every Greenvale cell name plus the crown ones; a cell name outside the palette stops the build.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import elf_kit_geo as EG  # noqa: E402
import gv_trim as T  # noqa: E402
import town_kit_geo as TG  # noqa: E402
from town_kit_geo import S, TP, Rz, Tr, V, X, Y, Z, rad, shade  # noqa: E402,F401

WHITE = (1.0, 1.0, 1.0)

# sRGB hex, bright flat toy colours (design sheet: cream plaster, brown timber, grey stone, royal blue roof, gold, warm flowers)
PAL = {
    "plaster": "#F2DEAE", "plaster in": "#DEC79E", "plaster shade": "#D8C49B",
    "stone": "#9C9EA4", "stone dark": "#6C6E75", "stone light": "#B3B5BA",
    "oak": "#AA6A36", "oak dark": "#6E4022", "oak light": "#BC8C54", "plank": "#C27B3A", "floor": "#8F6B45",
    "roof blue": "#1C37A0", "roof blue dark": "#0F1C60", "roof red": "#1C37A0", "door wood": "#69401F", "gold light": "#F7D56A",       # "roof red": tile_face default, kept blue
    "iron": "#2E2F35", "gold": "#E8B232", "gold dark": "#B98A1C", "banner blue": "#22409B",
    "leaf": "#4F9029", "leaf light": "#80B745", "leaf shade": "#2F6B26",
    "flower red": "#D93A28", "flower orange": "#F58A1C", "flower yellow": "#F6C61F", "flower white": "#F4EFE2",
    "soil": "#4B3624", "barrel": "#80512A", "road": "#B3A58B", "moss": "#6F8F3A", "thatch": "#C9A45A",
    "water": "#3C6E85", "shutter blue": "#2C4F8C", "rock": "#8D8A82", "bark": "#5A4030", "sky": "#8FB8E8",
}
GLOW_HEX = {"amber": "#FFCC55", "orange": "#FF5200"}      # orange: castle brazier flames (crown_wall.py)
for _n in PAL:
    EG.CELL.setdefault(_n, len(EG.CELL))      # cell_uv only needs the key; UVs are ignored by CP.emit


def s2l(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def l2s(c):
    c = max(0.0, min(1.0, c))
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def _rgb(h):
    return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))


LIN = {k: tuple(s2l(c) for c in _rgb(h)) for k, h in PAL.items()}
FLAT_MATERIAL = "Crown | flat colour"        # one white material; the colour is the vertex attribute Col. No "trim sheet" in the name.


def flat_material():
    return bpy.data.materials.get(FLAT_MATERIAL) or C.material(FLAT_MATERIAL, "#FFFFFF", 0.85)


def glow_material(key):
    name = f"Crown | glow {key}_Neon"
    return bpy.data.materials.get(name) or C.material(name, GLOW_HEX[key], 0.4, neon=True)


class CP(TP):
    """TP with flat palette colours in the vertex attribute `Col` instead of the trim sheet."""

    def emit(self, a, occluder):
        name = f"{a.name} | {self.name}"
        me = bpy.data.meshes.new(name)
        bm = bmesh.new()
        layer = None if self.glow else bm.verts.layers.float_color.new("Col")
        vs = [bm.verts.new(p * S) for p in self.co]
        vcell = {}
        for idx, cell, _uv in self.faces:
            if cell not in LIN:
                raise SystemExit(f"cell {cell!r} is not in the crown palette (mesh {name})")
            try:
                f = bm.faces.new([vs[i] for i in idx])
            except ValueError:
                continue
            f.smooth = True
            for i in idx:
                vcell[i] = cell
        bm.normal_update()
        if layer is not None:
            dirs = T._fib_dirs(14)
            for i, v in enumerate(vs):
                if i not in vcell:
                    continue
                n = v.normal if v.normal.length > 1e-6 else Vector((0, 0, 1))
                ao = 1.0
                if occluder is not None and self.ao:
                    org = v.co + n * 0.03
                    a_ = Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((1, 0, 0))
                    t = n.cross(a_).normalized()
                    b = n.cross(t)
                    occ = 0.0
                    for dx, dy, dz in dirs:
                        hit = occluder.ray_cast(org, (t * dx + b * dy + n * dz).normalized(), 2.5)
                        if hit[0] is not None:
                            occ += 1.0 - hit[3] / 2.5
                    ao = max(0.8, 1.0 - 0.3 * occ / len(dirs))
                lin = LIN[vcell[i]]
                tn = self.tint[i]
                v[layer] = (l2s(lin[0] * tn[0] * ao), l2s(lin[1] * tn[1] * ao), l2s(lin[2] * tn[2] * ao), 1.0)
        unused = [v for i, v in enumerate(vs) if i not in vcell]
        if unused:
            bmesh.ops.delete(bm, geom=unused, context="VERTS")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(glow_material(self.glow) if self.glow else flat_material())
        if not self.glow:
            me.color_attributes.active_color = me.color_attributes["Col"]
            me.color_attributes.render_color_index = me.color_attributes.find("Col")
        me.shade_smooth()
        me.set_sharp_from_angle(angle=rad(self.angle))
        o = bpy.data.objects.new(name, me)
        a.collection.objects.link(o)
        o.parent = a.root
        o.matrix_parent_inverse = Matrix.Identity(4)
        a.objects.append(o)
        return o


# ================================================================ chamfered solids
def cbeam(p, a, b, w, d, cell, c=0.18, up=Z, tint=WHITE, caps=True):
    """Beam from a to b with an octagonal (chamfered) section: w across, d deep (along `up`)."""
    a, b = V(a), V(b)
    ex = b - a
    ex.normalize()
    ey = up.cross(ex)
    if ey.length < 1e-3:
        ey = X.cross(ex)
    ey.normalize()
    ez = ex.cross(ey).normalized()
    hw, hd = w / 2, d / 2
    c = min(c, hw * 0.9, hd * 0.9)
    # Coplanar faces of overlapping beams (jamb / lintel fronts, studs against plates) put the shadow ray of the visible one inside the other:
    # black notches at window-frame corners and beam joints in Cycles. A tiny deterministic per-beam offset (<= 0.07 stud) breaks every tie.
    k = (round(a.x * 13) + round(a.y * 31) * 7 + round(a.z * 17) * 3 + round(b.x * 5) * 11 + round(b.y * 19) + round(b.z * 23) * 5)
    hw += 0.011 * (k % 7)
    hd += 0.011 * ((k // 7) % 7)
    prof = [(-hw + c, -hd), (hw - c, -hd), (hw, -hd + c), (hw, hd - c), (hw - c, hd), (-hw + c, hd), (-hw, hd - c), (-hw, -hd + c)]
    ra = [a + ey * u + ez * v for u, v in prof]
    rb = [b + ey * u + ez * v for u, v in prof]
    for i in range(8):
        j = (i + 1) % 8
        p.poly([ra[i], ra[j], rb[j], rb[i]], cell, (ra[i] + ra[j]) / 2 - a, tint)
    if caps:
        p.poly(ra, cell, -ex, tint)
        p.poly(rb, cell, ex, tint)


def cbox(p, x0, x1, y0, y1, z0, z1, cell, c=0.2, tint=WHITE, caps=True):
    """Axis-aligned box with the four edges parallel to x chamfered (beam along x)."""
    ym, zm = (y0 + y1) / 2, (z0 + z1) / 2
    cbeam(p, V((x0, ym, zm)), V((x1, ym, zm)), y1 - y0, z1 - z0, cell, c, Z, tint, caps)


def cbox_y(p, x0, x1, y0, y1, z0, z1, cell, c=0.2, tint=WHITE, caps=True):
    """Same with the long axis along y."""
    xm, zm = (x0 + x1) / 2, (z0 + z1) / 2
    cbeam(p, V((xm, y0, zm)), V((xm, y1, zm)), x1 - x0, z1 - z0, cell, c, Z, tint, caps)


def cpost(p, x, y, z0, z1, w, d, cell, c=0.2, tint=WHITE):
    cbeam(p, V((x, y, z0)), V((x, y, z1)), w, d, cell, c, Y, tint)


def prism_pts(p, pts, y0, y1, cell, tint=WHITE, skip=()):
    """Extrude an (x, z) outline from y0 to y1 (faces at y0 look to -Y)."""
    p.extrude(pts, y0, y1, cell, tint, skip)


# ================================================================ wall bodies with openings
class Op:
    """Opening in the wall frame (x along the wall, z up, +y outside). kind: window | arch (door with a segmental arch)."""

    def __init__(self, kind, x0, x1, z0, z1, rcell="plaster", zs=None, R=None, zc=None, sill=True):
        self.kind, self.x0, self.x1, self.z0, self.z1, self.rcell = kind, x0, x1, z0, z1, rcell
        self.zs, self.R, self.zc, self.sill = zs, R, zc, sill

    def inside(self, xc, zc):
        return self.x0 < xc < self.x1 and self.z0 < zc < self.z1

    def arc(self, n=12):
        """(x, z) of the arch from the left springing to the right one."""
        xm = (self.x0 + self.x1) / 2
        a0 = math.atan2(self.zs - self.zc, self.x0 - xm)
        a1 = math.atan2(self.zs - self.zc, self.x1 - xm)
        return [(xm + self.R * math.cos(a0 + (a1 - a0) * i / n), self.zc + self.R * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]


def cuts(lo, hi, extra):
    return sorted({lo, hi, *[e for e in extra if lo < e < hi]})


YO, TWALL, YT = -0.25, 1.0, 0.3     # plaster face, inner face (-TW) and timber face in the wall frame


def wall_faces(p, Lw, ops, z0, z1, zones, inner_cell=None, tint_rng=None, grid_x=(), tw=TWALL):
    """Plaster / stone body of one wall with openings. Wall frame: outer plane y = YO, inner plane y = -tw."""
    xs = cuts(-Lw / 2, Lw / 2, [v for o in ops for v in (o.x0, o.x1)] + list(grid_x))
    zs = cuts(z0, z1, [v for o in ops for v in (o.z0, o.z1)] + [e for z in zones for e in z[:2]])
    rng = tint_rng or p.rng
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1):
            xa, xb, za, zb = xs[i], xs[i + 1], zs[j], zs[j + 1]
            xc, zc = (xa + xb) / 2, (za + zb) / 2
            if any(o.inside(xc, zc) for o in ops):
                continue
            cell = next(z[2] for z in zones if z[0] <= zc <= z[1])
            t = rng.uniform(0.95, 1.0)
            p.quad(V((xa, YO, za)), V((xb, YO, za)), V((xb, YO, zb)), V((xa, YO, zb)), cell, Y, tint=(t, t, t))
            if inner_cell:
                p.quad(V((xa, -tw, za)), V((xb, -tw, za)), V((xb, -tw, zb)), V((xa, -tw, zb)), inner_cell, -Y)
    for o in ops:
        top = o.zs if o.kind == "arch" else o.z1
        for x, out in ((o.x0, X), (o.x1, -X)):
            p.quad(V((x, YO, o.z0)), V((x, -tw, o.z0)), V((x, -tw, top)), V((x, YO, top)), o.rcell, out)
        if o.kind == "window" and o.sill:
            p.quad(V((o.x0, YO, o.z0)), V((o.x1, YO, o.z0)), V((o.x1, -tw, o.z0)), V((o.x0, -tw, o.z0)), o.rcell, Z)
        if o.kind == "window":
            p.quad(V((o.x0, YO, o.z1)), V((o.x1, YO, o.z1)), V((o.x1, -tw, o.z1)), V((o.x0, -tw, o.z1)), o.rcell, -Z)
        else:
            arc = o.arc()
            xm = (o.x0 + o.x1) / 2
            for (xa, za), (xb, zb) in zip(arc, arc[1:]):
                mid = V(((xa + xb) / 2 - xm, 0, (za + zb) / 2 - o.zc))
                p.quad(V((xa, YO, za)), V((xb, YO, zb)), V((xb, -tw, zb)), V((xa, -tw, za)), o.rcell, -mid)
            for plane, out in ((YO, Y), (-tw, -Y)):
                if plane == -tw and not inner_cell:
                    continue
                pts = [V((x, plane, z)) for x, z in arc] + [V((o.x1, plane, o.z1)), V((o.x0, plane, o.z1))]
                p.poly(pts, inner_cell if plane == -tw else _cell_at(zones, o.zs), out)


def _cell_at(zones, z):
    return next(c for lo, hi, c in zones if lo <= z <= hi)


# ================================================================ roofs
def tile_slab(p, A, B, Cc, Dd, rows, cols, nrm, rng, cell="roof blue", lip=0.6, tint=WHITE, under=True):
    """Chunky rounded-edge tiles on a quad face: A bottom left, B bottom right, C top right, D top left (seen from outside, nrm out).
    Rows are staggered; every tile is a bevelled slab that is thickest at its lower edge and tucked under the next row."""
    A, B, Cc, Dd = V(A), V(B), V(Cc), V(Dd)
    nrm = V(nrm).normalized()

    def pt(t, u, off):
        return A.lerp(Dd, t).lerp(B.lerp(Cc, t), u) + nrm * off
    if under:
        p.poly([pt(0, 0, -0.05), pt(0, 1, -0.05), pt(1, 1, -0.05), pt(1, 0, -0.05)], "roof blue dark", nrm)
    tdir = pt(1, 0.5, 0) - pt(0, 0.5, 0)
    udir = pt(0.5, 1, 0) - pt(0.5, 0, 0)
    for r in range(rows):
        t0 = r / rows
        t1 = min(1.0, (r + 1) / rows + 0.22 / rows)
        sh = 0.5 / cols if r % 2 else 0.0
        for c in range(-1, cols + 1):
            u0, u1 = max(0.0, c / cols + sh), min(1.0, (c + 1) / cols + sh)
            if u1 - u0 < 0.35 / cols:
                continue
            gap = 0.035 / cols
            u0 += gap
            u1 -= gap
            du, dt = u1 - u0, t1 - t0
            iu, it = 0.14 * du, 0.20 * dt
            k = rng.uniform(0.82, 1.1)
            tt = (tint[0] * k, tint[1] * k * 0.98, tint[2] * k * 0.96)

            def h(t):
                return lip * (1.0 - (t - t0) / dt) + 0.06
            b00, b10 = pt(t0, u0, 0.0), pt(t0, u1, 0.0)
            s00, s10 = pt(t0 + it, u0 + iu, h(t0 + it)), pt(t0 + it, u1 - iu, h(t0 + it))
            s11, s01 = pt(t1, u1 - iu, h(t1)), pt(t1, u0 + iu, h(t1))
            b11, b01 = pt(t1, u1, 0.0), pt(t1, u0, 0.0)
            p.poly([s00, s10, s11, s01], cell, nrm, tt)
            p.poly([b00, b10, s10, s00], cell, nrm - tdir.normalized() * 0.9, shade(tt, 1.16))
            p.poly([b00, s00, s01, b01], cell, nrm - udir.normalized() * 0.9, shade(tt, 0.84))
            p.poly([b10, b11, s11, s10], cell, nrm + udir.normalized() * 0.9, shade(tt, 0.74))


def planks(p, A, B, Cc, Dd, n, nrm, rng, cell="plank", lip=0.22, gap=0.05):
    """Boards on a quad face (A..D as tile_slab), the boards run from the bottom edge to the top edge."""
    A, B, Cc, Dd = V(A), V(B), V(Cc), V(Dd)
    nrm = V(nrm).normalized()

    def pt(t, u, off):
        return A.lerp(Dd, t).lerp(B.lerp(Cc, t), u) + nrm * off
    for i in range(n):
        u0, u1 = i / n + gap / n, (i + 1) / n - gap / n
        k = rng.uniform(0.86, 1.08)
        tt = (k, k * 0.97, k * 0.93)
        p.poly([pt(0, u0, lip), pt(0, u1, lip), pt(1, u1, lip), pt(1, u0, lip)], cell, nrm, tt)
        p.poly([pt(0, u0, 0), pt(0, u1, 0), pt(0, u1, lip), pt(0, u0, lip)], cell, -(pt(1, .5, 0) - pt(0, .5, 0)) + nrm, shade(tt, 1.1))
        p.poly([pt(0, u0, 0), pt(0, u0, lip), pt(1, u0, lip), pt(1, u0, 0)], cell, -(pt(.5, 1, 0) - pt(.5, 0, 0)), shade(tt, 0.8))
        p.poly([pt(0, u1, 0), pt(1, u1, 0), pt(1, u1, lip), pt(0, u1, lip)], cell, (pt(.5, 1, 0) - pt(.5, 0, 0)), shade(tt, 0.8))


# ================================================================ small dressings
def lit_window(p, g, x0, x1, z0, z1, flower=None, sill=True, cells=("oak dark", "oak"), mull=True, y_pane=-0.55, fw=1.0):
    """Frame, 4-pane lattice and lit pane of a cut window opening in the wall frame. p: timber mesh, g: glow mesh."""
    fcell, scell = cells
    w, h = x1 - x0, z1 - z0
    yb, yt = -0.45, YT + 0.45
    cbox_y(p, x0 - fw, x0, yb, yt, z0 - 0.3, z1 + fw, fcell, 0.18)
    cbox_y(p, x1, x1 + fw, yb, yt, z0 - 0.3, z1 + fw, fcell, 0.18)
    cbox(p, x0 - fw, x1 + fw, yb, yt, z1, z1 + fw, fcell, 0.18)
    if sill:
        cbox(p, x0 - fw - 0.4, x1 + fw + 0.4, yb, yt + 0.5, z0 - 0.75, z0 + 0.05, scell, 0.2)
    if mull:
        cbox_y(p, (x0 + x1) / 2 - 0.2, (x0 + x1) / 2 + 0.2, y_pane - 0.1, YT + 0.15, z0, z1, fcell, 0.08)
        cbox(p, x0, x1, y_pane - 0.1, YT + 0.15, (z0 + z1) / 2 - 0.2, (z0 + z1) / 2 + 0.2, fcell, 0.08)
    pane = [V((x0, y_pane, z0)), V((x1, y_pane, z0)), V((x1, y_pane, z1)), V((x0, y_pane, z1))]
    g.poly(pane, "sky", Y)
    g.poly(pane, "sky", -Y)


def planter(p, x0, x1, y0, y1, z0, z1, cell="oak", n=None, rng=None, flowers=("flower red", "flower orange", "flower yellow"), full=False):
    """Box planter with a leafy bed and flowers (frame of `p`). full: wider bed, bushy foliage clumps and many large blossoms on top,
    leaves spilling over the front (as the flower boxes of the design sheet)."""
    rng = rng or p.rng
    cbox(p, x0, x1, y0, y1, z0, z1, cell, 0.18)
    cbox(p, x0 - 0.15, x1 + 0.15, y0 - 0.15, y1 + 0.15, z1 - 0.35, z1 + 0.05, "oak dark", 0.1)
    w = x1 - x0
    ym = (y0 + y1) / 2
    k = 1.0 if not full else 1.5
    n = n or max(3, round(w / (1.15 if not full else 0.95)))
    for i in range(n):
        x = x0 + w * (i + 0.5) / n
        r = rng.uniform(0.85, 1.1) * (k if full else 1.0)
        p.lathe([(0, 0), (r * 0.8, 0.0), (r, 0.35), (r * 0.7, 0.75), (0, 0.9)], 6, rng.choice(("leaf", "leaf light", "leaf")),
                (0.9 + 0.2 * rng.random(),) * 3, Tr(x, ym + rng.uniform(-0.1, 0.1), z1 - 0.1) @ Matrix.Diagonal((1.4, 1.4 + (0.5 if full else 0), 2.0 if not full else 2.6, 1)))
    m = int(n * (1.5 if not full else 3.0))
    for i in range(m):
        x = x0 + w * (i + 0.4) / m + rng.uniform(-0.15, 0.15)
        y = ym + rng.uniform(-(y1 - y0) / 3, (y1 - y0) / 3)
        z = z1 + rng.uniform(0.55, 0.95) + (0.5 if full else 0.0)
        p.lathe([(0, 0), (0.32, 0.0), (0.4, 0.25), (0.22, 0.5), (0, 0.55)], 6, rng.choice(flowers), WHITE, Tr(x, y, z) @ Matrix.Scale(1.35 if not full else 1.9, 4))
    if full:                                                    # leaves hanging over the front edge
        for i in range(n):
            x = x0 + w * (i + 0.5) / n
            p.lathe([(0, 0), (0.55, 0.0), (0.7, 0.4), (0, 0.9)], 6, "leaf shade", WHITE, Tr(x, y0 - 0.25, z1 - 0.2) @ Matrix.Diagonal((1.0, 0.7, 1.6, 1)))


def wall_lantern(p, g, x, y, z, yaw=0.0):
    """Iron bracket lantern with a glowing amber box; `y` is the wall plane, the lantern sticks out toward -Y at yaw 0."""
    m = Tr(x, y, z) @ Rz(yaw) @ Matrix.Scale(0.78, 4)
    with p.at(m):
        cbeam(p, V((0, 0.05, 0.1)), V((0, -1.5, 0.1)), 0.3, 0.3, "iron", 0.07)
        cbeam(p, V((0, 0.05, 0.1)), V((0, -0.9, 1.0)), 0.22, 0.22, "iron", 0.06)
        cbox(p, -0.5, 0.5, -2.1, -1.0, 0.05, 0.3, "iron", 0.08)
        cbox(p, -0.5, 0.5, -2.1, -1.0, 2.0, 2.25, "iron", 0.1)
        p.box(-0.55, 0.55, -2.15, -0.95, 2.25, 2.5, "iron")
        for sx in (-0.45, 0.45):
            for sy in (-2.05, -1.05):
                p.box(sx - 0.07, sx + 0.07, sy - 0.07, sy + 0.07, 0.3, 2.0, "iron")
    with g.at(m):
        g.box(-0.38, 0.38, -1.98, -1.12, 0.35, 1.95, "sky")


def lion_banner(p, bw, bh, point, zb_top, zc_off=5.4, lion_k=1.5):
    """Banner of the townhouse props (rod with gold caps, gold border, blue field, gold lion head) in the frame of `p`: local +y is outward,
    the cloth hangs from zb_top down by bh. Defaults reproduce the townhouse banner exactly (crown_kit.make_props, crown_tower.py reuse it)."""
    cbox(p, -bw / 2 - 0.9, bw / 2 + 0.9, -0.3, 0.55, zb_top, zb_top + 0.55, "oak dark", 0.15)
    for sx in (-1, 1):
        p.lathe([(0, 0), (0.45, 0), (0.45, 0.4), (0.3, 0.8), (0, 0.9)], 8, "gold", WHITE, Tr(sx * (bw / 2 + 1.05), 0.12, zb_top + 0.27) @ Matrix.Rotation(math.pi / 2, 4, "Y") @ Matrix.Identity(4))
    for sx in (-1, 1):
        cbox_y(p, sx * (bw / 2 - 0.5) - 0.2, sx * (bw / 2 - 0.5) + 0.2, 0.0, 0.5, zb_top - 0.3, zb_top + 0.1, "gold dark", 0.05)
    out = [(-bw / 2, zb_top), (bw / 2, zb_top), (bw / 2, zb_top - bh + point), (0, zb_top - bh), (-bw / 2, zb_top - bh + point)]
    inn_ = [(-bw / 2 + 0.55, zb_top - 0.4), (bw / 2 - 0.55, zb_top - 0.4), (bw / 2 - 0.55, zb_top - bh + point + 0.28), (0, zb_top - bh + 0.8), (-bw / 2 + 0.55, zb_top - bh + point + 0.28)]
    p.extrude(out, 0.12, 0.4, "gold")
    p.extrude(inn_, 0.38, 0.62, "banner blue", skip=("-y",))
    zc = zb_top - zc_off
    lion = p.at(Tr(0, 0, zc) @ Matrix.Scale(lion_k, 4) @ Tr(0, 0, -zc))
    lion.__enter__()
    # lion head in gold: mane, face, ears, cheeks, eyes and nose
    mane = []
    for i in range(16):
        r = 2.25 if i % 2 == 0 else 1.75
        a = 2 * math.pi * i / 16
        mane.append((r * math.cos(a), zc + r * math.sin(a)))
    p.extrude(mane, 0.6, 0.78, "gold dark", skip=("-y",))
    face = [(1.25 * math.cos(2 * math.pi * i / 12), zc - 0.1 + 1.3 * math.sin(2 * math.pi * i / 12)) for i in range(12)]
    p.extrude(face, 0.76, 0.95, "gold", skip=("-y",))
    for sx in (-1, 1):
        ear = [(sx * 0.9 + 0.55 * math.cos(2 * math.pi * i / 8), zc + 1.45 + 0.55 * math.sin(2 * math.pi * i / 8)) for i in range(8)]
        p.extrude(ear, 0.74, 0.92, "gold", skip=("-y",))
        p.extrude([(sx * 0.35, zc + 0.25), (sx * 0.85, zc + 0.35), (sx * 0.85, zc + 0.05), (sx * 0.4, zc + 0.0)], 0.94, 1.02, "banner blue", skip=("-y",))
        p.extrude([(sx * 0.9, zc - 0.55), (sx * 1.35, zc - 0.35), (sx * 1.35, zc - 0.95), (sx * 0.9, zc - 0.95)], 0.93, 1.0, "gold dark", skip=("-y",))
    p.extrude([(-0.4, zc - 0.25), (0.4, zc - 0.25), (0.0, zc - 0.75)], 0.94, 1.03, "banner blue", skip=("-y",))
    p.extrude([(-0.5, zc - 1.05), (0.5, zc - 1.05), (0.4, zc - 1.25), (-0.4, zc - 1.25)], 0.94, 1.0, "banner blue", skip=("-y",))
    lion.__exit__(None, None, None)
