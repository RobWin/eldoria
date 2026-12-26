"""Market-square modules of the town kit: clock tower (4 stackable stages), fountain, stalls, banners, lamp post, sign.
Registered by tools/gen/town_kit.py (MODULES). Studs, z up, front -Y, pivot at the middle of the footprint."""
from __future__ import annotations

import math
import random

from mathutils import Matrix

from town_kit_geo import (TP, Rz, Tr, V, X, Y, Z, arch_pts, cloth, rad, shade, tile_face)

WHITE = (1.0, 1.0, 1.0)
RED = (1.0, 0.36, 0.30)           # tint of the sandy `thatch` cell for red cloth
GOLDT = (1.0, 0.86, 0.45)


def rx(deg):
    return Matrix.Rotation(rad(deg), 4, "X")


# ================================================================ clock tower
TB_H, TB_A0, TB_A1 = 26.0, 11.0, 10.0       # base: height, half width at the foot and at the top (batter)
PASS_W, PASS_SPRING = 9.0, 12.0             # passage 9 wide, straight to 12, then a round arch
TS_H, TS_A = 34.0, 8.0                      # shaft
TC_H, TC_A = 22.0, 9.0                      # clock stage, half width of the jettied frame
BASE_A_TOP = TB_A1


def quoins(p, a, z0, z1, n, cell="stone dark", out=0.35, step=None, a_of=None):
    """Alternating long / short corner blocks on a square tower of half width a (a_of(z) for a batter)."""
    h = (z1 - z0) / n
    for i in range(n):
        za, zb = z0 + i * h + 0.06, z0 + (i + 1) * h - 0.06
        zm = (za + zb) / 2
        ah = a_of(zm) if a_of else a
        for sx in (-1, 1):
            for sy in (-1, 1):
                long_x = (i + (sx > 0) + (sy > 0)) % 2 == 0
                lx, ly = (2.6, 1.3) if long_x else (1.3, 2.6)
                x0, x1 = (sx * ah - (lx if sx > 0 else -out), sx * ah + (out if sx > 0 else lx))
                y0, y1 = (sy * ah - (ly if sy > 0 else -out), sy * ah + (out if sy > 0 else ly))
                p.box(min(x0, x1), max(x0, x1), min(y0, y1), max(y0, y1), za, zb, cell, skip=("-z", "+z"))


def slit(p, face, cx, z0, z1, a, w=1.0, cell_frame="stone dark"):
    """Arrow slit on a face (0 = -Y front, 1 = +X, 2 = +Y, 3 = -X): stone frame and a dark recess."""
    with p.at(Rz(180 * (face == 2) + 90 * (face == 1) - 90 * (face == 3)) @ Tr(0, -a, 0)):
        p.box(cx - w / 2 - 0.45, cx + w / 2 + 0.45, -0.45, 0.05, z0 - 0.5, z1 + 0.75, cell_frame, skip=("+y",))
        p.quad(V((cx - w / 2, -0.42, z0)), V((cx + w / 2, -0.42, z0)), V((cx + w / 2, -0.42, z1)), V((cx - w / 2, -0.42, z1)), "iron", -Y, tint=(0.3, 0.3, 0.34))
        p.box(cx - w / 2 - 0.5, cx + w / 2 + 0.5, -0.6, -0.3, z1 + 0.0, z1 + 0.75, cell_frame)


def make_tower_base():
    st, tm = TP("stone", seed=101), TP("trim", seed=103)
    H, a0, a1 = TB_H, TB_A0, TB_A1

    def a(z):
        return a0 + (a1 - a0) * z / H
    pw, spr = PASS_W / 2, PASS_SPRING
    arch = arch_pts(0, spr, pw, 10)
    ro = pw + 1.25
    outer = arch_pts(0, spr, ro, 10)
    PR = 0.55                                                    # the moulding stands this far proud of the face
    ZT = 22.8                                                    # top of the plain wall field, a dark course above
    for sgn in (-1, 1):                                          # front (-Y) and back (+Y) faces with the passage
        out = Y * sgn

        def P3(x, z, off=0.0):
            return V((x, sgn * (a(z) + off), z))
        for sx in (-1, 1):
            for za, zb, cell in ((0.0, 2.4, "stone dark"), (2.4, spr, "stone")):
                st.poly([P3(sx * a(za), za), P3(sx * pw, za), P3(sx * pw, zb), P3(sx * a(zb), zb)], cell, out)
            st.poly([P3(sx * a(spr), spr), P3(sx * pw, spr), P3(sx * pw, ZT), P3(sx * a(ZT), ZT)], "stone", out)
        for i in range(len(arch) - 1):
            (x0, z0), (x1, z1) = arch[i], arch[i + 1]
            st.poly([P3(x0, z0), P3(x1, z1), P3(x1, ZT), P3(x0, ZT)], "stone", out)
        st.poly([P3(-a(ZT), ZT), P3(a(ZT), ZT), P3(a(H), H), P3(-a(H), H)], "stone dark", out)
        for i in range(len(arch) - 1):                           # voussoirs: alternating light and dark blocks round the arch
            q = [P3(arch[i][0], arch[i][1], PR), P3(arch[i + 1][0], arch[i + 1][1], PR), P3(outer[i + 1][0], outer[i + 1][1], PR), P3(outer[i][0], outer[i][1], PR)]
            st.poly(q, "stone dark" if i % 2 else "stone", out)
            mid = V((-(arch[i][0] + arch[i + 1][0]) / 2, 0, spr - (arch[i][1] + arch[i + 1][1]) / 2))
            st.poly([P3(arch[i][0], arch[i][1], PR), P3(arch[i + 1][0], arch[i + 1][1], PR), P3(arch[i + 1][0], arch[i + 1][1]), P3(arch[i][0], arch[i][1])], "stone dark", mid)
            o_mid = V(((outer[i][0] + outer[i + 1][0]) / 2, 0, (outer[i][1] + outer[i + 1][1]) / 2 - spr))
            st.poly([P3(outer[i][0], outer[i][1], PR), P3(outer[i + 1][0], outer[i + 1][1], PR), P3(outer[i + 1][0], outer[i + 1][1]), P3(outer[i][0], outer[i][1])], "stone dark", o_mid)
        for sx in (-1, 1):                                       # jamb blocks of the moulding
            for zz in range(0, int(spr), 3):
                z0_, z1_ = zz + 0.05, zz + 3 - 0.05
                st.poly([P3(sx * pw, z0_, PR), P3(sx * ro, z0_, PR), P3(sx * ro, z1_, PR), P3(sx * pw, z1_, PR)], "stone dark" if (zz // 3) % 2 else "stone", out)
            st.poly([P3(sx * pw, 0.0, PR), P3(sx * pw, 0.0), P3(sx * pw, spr), P3(sx * pw, spr, PR)], "stone dark", -X * sx)
            st.poly([P3(sx * ro, 0.0, PR), P3(sx * ro, 0.0), P3(sx * ro, spr), P3(sx * ro, spr, PR)], "stone dark", X * sx)
    for sx in (-1, 1):                                           # side faces (+X, -X)
        out = X * sx
        for za, zb, cell in ((0.0, 2.4, "stone dark"), (2.4, ZT, "stone"), (ZT, H, "stone dark")):
            st.poly([V((sx * a(za), -a(za), za)), V((sx * a(za), a(za), za)), V((sx * a(zb), a(zb), zb)), V((sx * a(zb), -a(zb), zb))], cell, out)
    for sx in (-1, 1):                                           # passage inside: walls, vault, floor
        st.poly([V((sx * pw, -a(0), 0.0)), V((sx * pw, a(0), 0.0)), V((sx * pw, a(spr), spr)), V((sx * pw, -a(spr), spr))], "stone", -X * sx)
    for i in range(len(arch) - 1):
        (x0, z0), (x1, z1) = arch[i], arch[i + 1]
        st.poly([V((x0, -a(spr), z0)), V((x0, a(spr), z0)), V((x1, a(spr), z1)), V((x1, -a(spr), z1))], "stone dark", V((-(x0 + x1) / 2, 0, spr - (z0 + z1) / 2)), vdir=Y)
    st.quad(V((-pw, -a0, 0.35)), V((pw, -a0, 0.35)), V((pw, a0, 0.35)), V((-pw, a0, 0.35)), "road", Z, vdir=Y)
    st.box(-a(H) - 0.7, a(H) + 0.7, -a(H) - 0.7, a(H) + 0.7, H, H + 1.1, "stone dark", skip=("-z",))
    quoins(tm, a1, 2.4, ZT, 8, a_of=a)
    tm.box(-a(2.4) - 0.5, a(2.4) + 0.5, -a(2.4) - 0.5, a(2.4) + 0.5, 1.9, 2.6, "stone dark", skip=("-z", "+z"))
    for sgn in (-1, 1):                                          # corbels under the top slab
        for i in range(-5, 6):
            x = i * (2 * a1 / 10.0)
            yy = sgn * (a(H - 1.4) + 0.05)
            tm.box(x - 0.55, x + 0.55, min(yy, yy + sgn * 0.8), max(yy, yy + sgn * 0.8), H - 2.0, H, "stone", skip=("+z",))
            tm.box(min(yy, yy + sgn * 0.8), max(yy, yy + sgn * 0.8), x - 0.55, x + 0.55, H - 2.0, H, "stone", skip=("+z",))
    for face, cx in ((1, -4.5), (3, 4.5), (1, 4.5), (3, -4.5)):
        slit(tm, face, cx, 12.5, 18.0, a(15.0), 1.0)
    for cx in (-7.4, 7.4):
        slit(tm, 0, cx, 14.0, 19.0, a(16.0), 1.0)
        slit(tm, 2, cx, 14.0, 19.0, a(16.0), 1.0)
    for sgn in (-1, 1):                                          # iron lantern brackets at the passage
        for sx in (-1, 1):
            tm.box(sx * (ro + 0.8) - 0.3, sx * (ro + 0.8) + 0.3, sgn * a(8.0), sgn * a(8.0) + sgn * 1.4, 8.2, 8.8, "iron")
    col = [("passage left", (a0 - pw, 2 * a0, spr), (-(a0 + pw) / 2, 0, spr / 2)), ("passage right", (a0 - pw, 2 * a0, spr), ((a0 + pw) / 2, 0, spr / 2)),
           ("arch and upper", (2 * a0, 2 * a0, H - spr), (0, 0, (H + spr) / 2)), ("floor", (2 * pw, 2 * a0, 0.4), (0, 0, 0.2))]
    return [st, tm], dict(col=col, door=(0.0, PASS_W, PASS_SPRING), col_note="walls either side of the passage and one block above it; the passage is open, 9 wide and 12 high")


def make_tower_shaft():
    st, tm = TP("stone", seed=111), TP("trim", seed=113)
    H, a = TS_H, TS_A
    for sgn in (-1, 1):
        for za, zb, cell in ((0.0, 11.0, "stone"), (11.0, 22.0, "stone"), (22.0, 30.0, "stone"), (30.0, H, "stone dark")):
            st.poly([V((-a, sgn * a, za)), V((a, sgn * a, za)), V((a, sgn * a, zb)), V((-a, sgn * a, zb))], cell, Y * sgn)
            st.poly([V((sgn * a, -a, za)), V((sgn * a, a, za)), V((sgn * a, a, zb)), V((sgn * a, -a, zb))], cell, X * sgn)
    st.quad(V((-a - 0.6, -a - 0.6, H)), V((a + 0.6, -a - 0.6, H)), V((a + 0.6, a + 0.6, H)), V((-a - 0.6, a + 0.6, H)), "stone dark", Z)
    st.quad(V((-a, -a, 0.0)), V((a, -a, 0.0)), V((a, a, 0.0)), V((-a, a, 0.0)), "stone dark", -Z)
    quoins(tm, a, 0.0, 30.0, 11)
    for z in (11.0, 22.0):                                           # string courses
        tm.box(-a - 0.5, a + 0.5, -a - 0.5, a + 0.5, z - 0.4, z + 0.4, "stone dark", skip=("-z", "+z"))
        tm.box(-a - 0.3, a + 0.3, -a - 0.3, a + 0.3, z + 0.4, z + 0.7, "stone", skip=("-z", "+z"))
    for face in range(4):
        slit(tm, face, 0.0, 5.0, 9.5, a)
        slit(tm, face, -2.6, 14.0, 19.0, a)
        slit(tm, face, 2.6, 14.0, 19.0, a)
        # round-headed belfry-style window with shutters in the top stage
        with tm.at(Rz(180 * (face == 2) + 90 * (face == 1) - 90 * (face == 3)) @ Tr(0, -a, 0)):
            tm.box(-1.6, 1.6, -0.5, 0.05, 25.0, 29.0, "stone dark", skip=("+y",))
            tm.quad(V((-1.1, -0.44, 25.4)), V((1.1, -0.44, 25.4)), V((1.1, -0.44, 28.4)), V((-1.1, -0.44, 28.4)), "iron", -Y, tint=(0.3, 0.3, 0.34))
            tm.box(-2.5, -1.35, -0.8, -0.45, 25.2, 28.8, "shutter blue")
            tm.box(1.35, 2.5, -0.8, -0.45, 25.2, 28.8, "shutter blue")
    # corbel table under the jettied clock stage
    h0 = H - 4.0
    for k in range(3):
        o = 0.4 + 0.4 * k
        tm.box(-a - o, a + o, -a - o, a + o, h0 + 1.3 * k, h0 + 1.3 * (k + 1), "stone dark" if k % 2 == 0 else "stone", skip=("-z", "+z") if k < 2 else ("-z",))
    for i in range(-3, 4):
        x = i * a * 0.5
        for sgn in (-1, 1):
            tm.box(x - 0.5, x + 0.5, sgn * (a + 0.2) - (0.8 if sgn < 0 else 0.0), sgn * (a + 0.2) + (0.8 if sgn > 0 else 0.0), h0 - 1.8, h0 + 0.2, "stone", skip=("+z",))
            tm.box(sgn * (a + 0.2) - (0.8 if sgn < 0 else 0.0), sgn * (a + 0.2) + (0.8 if sgn > 0 else 0.0), x - 0.5, x + 0.5, h0 - 1.8, h0 + 0.2, "stone", skip=("+z",))
    col = [("shaft", (2 * a, 2 * a, H), (0, 0, H / 2))]
    return [st, tm], dict(col=col, col_note="one solid box; the shaft is not enterable")


def clock_face(p, r=5.4):
    """Clock dial on the -Y face of the current frame (dial plane y = 0, standing out towards -Y)."""
    rot = rx(90)                                                      # lathe axis z -> -Y
    p.lathe([(r * 0.97, 0.0), (r * 1.16, 0.0), (r * 1.16, 0.7), (r * 1.04, 0.85), (r * 0.97, 0.7)], 20, "stone dark", WHITE, rot)
    p.lathe([(0.0, 0.0), (r * 0.98, 0.0), (r * 0.98, 0.32), (0.0, 0.32)], 24, "plaster", WHITE, rot)
    for i in range(12):
        a = rad(30 * i)
        big = i % 3 == 0
        rr = r * 0.80
        with p.at(Tr(rr * math.sin(a), -0.55, rr * math.cos(a)) @ Matrix.Rotation(-a, 4, "Y")):
            p.box(-0.34 if big else -0.26, 0.34 if big else 0.26, -0.2, 0.2, -0.7 if big else -0.42, 0.7 if big else 0.42, "iron")
    for ang, ln, w, y in ((-60.0, r * 0.55, 0.56, -0.85), (60.0, r * 0.84, 0.4, -1.1)):
        a = rad(ang)
        d = V((math.sin(a), 0, math.cos(a)))
        p.beam(V((-d.x * 0.8, y, -d.z * 0.8)), V((d.x * ln, y, d.z * ln)), w, 0.22, "iron", up=Y)
    p.lathe([(0, 0.0), (0.7, 0.0), (0.7, 0.3), (0.35, 0.5), (0, 0.5)], 10, "iron", WHITE, Tr(0, -1.1, 0) @ rot)


def make_tower_clock():
    fr, st = TP("frame", seed=121), TP("dials", seed=123)
    a, H = TC_A, TC_H
    for sgn in (-1, 1):
        for face in (0, 1):
            rot = Rz(0 if sgn < 0 else 180) if face == 0 else Rz(90 if sgn > 0 else -90)
            with fr.at(rot @ Tr(0, -a, 0)):
                # plaster field and frame on this face (frame coordinates: x along the face, y outward is -Y, z up)
                fr.quad(V((-a, 0.0, 1.0)), V((a, 0.0, 1.0)), V((a, 0.0, H - 2.0)), V((-a, 0.0, H - 2.0)), "plaster", -Y)
                fr.box(-a, a, -0.4, 0.3, 0.0, 1.0, "oak dark", skip=("+y",))
                fr.box(-a, a, -0.45, 0.3, H - 2.0, H, "oak dark", skip=("+y",))
                for x in (-a + 0.8, a - 0.8):
                    fr.box(x - 0.8, x + 0.8, -0.55, 0.3, 0.0, H, "oak dark", skip=("+y",))
                for x in (-7.0, 7.0):
                    fr.box(x - 0.4, x + 0.4, -0.35, 0.3, 1.0, H - 2.0, "oak", skip=("+y",))
                fr.box(-a, a, -0.35, 0.3, 4.2, 4.9, "oak", skip=("+y",))
                for s in (-1, 1):
                    fr.beam(V((s * 7.4, -0.1, 4.9)), V((s * 5.3, -0.1, 9.0)), 0.6, 0.7, "oak", up=Y)
                    fr.beam(V((s * 7.4, -0.1, H - 2.0)), V((s * 5.3, -0.1, 15.0)), 0.6, 0.7, "oak", up=Y)
                with st.at(Tr(0, -0.45, 11.0)):
                    clock_face(st, 5.4)
    fr.box(-a - 0.9, a + 0.9, -a - 0.9, a + 0.9, H - 0.1, H + 0.9, "oak dark")
    fr.quad(V((-a + 1.0, -a + 1.0, 0.15)), V((a - 1.0, -a + 1.0, 0.15)), V((a - 1.0, a - 1.0, 0.15)), V((-a + 1.0, a - 1.0, 0.15)), "oak dark", -Z)
    col = [("clock stage", (2 * a, 2 * a, H), (0, 0, H / 2))]
    return [fr, st], dict(col=col, col_note="one solid box; dials and frame do not collide separately")


def make_tower_spire():
    fr, rf = TP("belfry", seed=131), TP("roof", seed=133)
    a, ZB = 8.4, 11.0
    fr.box(-a - 1.0, a + 1.0, -a - 1.0, a + 1.0, 0.0, 1.1, "oak dark")
    for sx in (-1, 1):
        for sy in (-1, 1):
            fr.box(sx * a - 0.85, sx * a + 0.85, sy * a - 0.85, sy * a + 0.85, 1.1, ZB, "oak dark")
    for sgn in (-1, 1):
        for xs in (-2.8, 2.8):
            fr.box(xs - 0.5, xs + 0.5, sgn * a - 0.5, sgn * a + 0.5, 1.1, ZB, "oak")
            fr.box(sgn * a - 0.5, sgn * a + 0.5, xs - 0.5, xs + 0.5, 1.1, ZB, "oak")
        for k, z in enumerate((1.1, 3.4)):                               # parapet rails
            fr.box(-a, a, sgn * a - 0.4, sgn * a + 0.4, z, z + 0.7, "oak", skip=())
            fr.box(sgn * a - 0.4, sgn * a + 0.4, -a, a, z, z + 0.7, "oak")
        fr.box(-a - 0.9, a + 0.9, sgn * a - 0.7, sgn * a + 0.7, ZB - 0.2, ZB + 0.9, "oak dark")
        fr.box(sgn * a - 0.7, sgn * a + 0.7, -a - 0.9, a + 0.9, ZB - 0.2, ZB + 0.9, "oak dark")
        for xs in (-5.6, 0.0, 5.6):                                       # louvre slats in the middle opening of each face
            if xs == 0.0:
                for k in range(7):
                    z = 4.6 + k * 0.9
                    fr.box(-2.3, 2.3, sgn * a - 0.3, sgn * a + 0.3, z, z + 0.45, "oak", skip=())
                    fr.box(sgn * a - 0.3, sgn * a + 0.3, -2.3, 2.3, z, z + 0.45, "oak")
        for s in (-1, 1):                                                 # knee braces under the rail
            for xs in (-5.6, 5.6):
                fr.beam(V((xs + s * 0.0, sgn * a, ZB - 0.2)), V((xs + (-s if xs > 0 else s) * 0.0 + (1.8 if xs < 0 else -1.8), sgn * a, ZB - 2.6)), 0.55, 0.7, "oak", up=Y) if s == 1 else None
    # bell on a beam
    fr.box(-a, a, -0.4, 0.4, ZB - 2.0, ZB - 1.2, "oak dark")
    fr.lathe([(0, ZB - 2.0), (1.0, ZB - 2.2), (1.6, ZB - 4.4), (2.4, ZB - 6.2), (2.6, ZB - 6.6), (2.2, ZB - 6.8), (2.0, ZB - 6.5), (1.4, ZB - 4.6), (0.0, ZB - 2.8)], 14, "iron", (0.8, 0.62, 0.35))
    fr.lathe([(0, ZB - 6.6), (0.3, ZB - 6.6), (0.3, ZB - 7.2), (0.5, ZB - 7.8), (0, ZB - 7.9)], 6, "iron")
    # pyramid roof
    ov, ZT = a + 2.0, ZB + 24.0
    z0 = ZB + 0.9
    apex = V((0, 0, ZT))
    for k in range(4):
        m = Rz(90 * k)
        with rf.at(m):
            A, B = V((-ov, -ov, z0 - 0.3)), V((ov, -ov, z0 - 0.3))
            nrm = V((0, -(ZT - z0), ov)).normalized() * 1.0
            nrm = V((0, -(ZT - z0 + 0.3), -(-ov)))
            nrm = V((0, -(ZT - z0), ov)).normalized()
            rows = 18
            tile_face(rf, A, B, apex.copy(), apex.copy(), rows, 9, nrm, rng=rf.rng)
            rf.poly([A - nrm * 0.5, B - nrm * 0.5, apex - nrm * 0.5], "oak dark", -nrm)
    for k in range(4):                                                    # hip beams
        with fr.at(Rz(90 * k + 45)):
            fr.beam(V((ov * 1.414 + 0.1, 0, z0 - 0.5)), V((0.2, 0, ZT + 0.4)), 0.9, 0.8, "oak dark", up=Y)
    fr.lathe([(0, ZT - 1.0), (0.8, ZT - 1.0), (0.8, ZT - 0.3), (0.35, ZT), (0.35, ZT + 2.2), (1.0, ZT + 2.8), (1.1, ZT + 3.7), (0.5, ZT + 4.5), (0.15, ZT + 5.2), (0, ZT + 6.6)], 10, "iron", (0.85, 0.7, 0.4))
    fr.box(0.0, 3.0, -0.1, 0.1, ZT + 5.4, ZT + 6.9, "iron")
    col = [("belfry deck", (2 * a + 2, 2 * a + 2, 1.1), (0, 0, 0.55)), ("roof", (2 * ov, 2 * ov, 10.0), (0, 0, z0 + 5.0))]
    return [fr, rf], dict(col=col, col_note="deck slab and a block under the roof; the belfry is open but not walkable")


# ================================================================ fountain
def make_fountain():
    st, wt = TP("stone", seed=141), TP("water", seed=143)
    R = 11.5
    prof = [(0, 0.0), (R + 0.6, 0.0), (R + 0.6, 0.8), (R + 0.15, 1.0), (R, 3.0), (R + 0.5, 3.2), (R + 0.5, 3.8), (R - 1.6, 3.8), (R - 1.7, 3.0), (R - 1.8, 0.8), (0, 0.8)]
    st.lathe(prof, 8, "stone", WHITE, None, 22.5)
    st.lathe([(R - 1.6, 3.82), (R + 0.52, 3.82), (R + 0.52, 3.9), (R - 1.6, 3.9)], 8, "stone dark", WHITE, None, 22.5)
    # pedestal, three bowls, finial
    st.lathe([(0, 0.7), (3.8, 0.7), (3.8, 1.5), (2.6, 2.4), (2.2, 3.4), (1.6, 4.4), (1.5, 8.0), (2.0, 8.6), (1.6, 9.2), (1.4, 13.0), (1.9, 13.6), (1.5, 14.2),
              (1.1, 14.4), (1.1, 19.0), (0, 19.0)], 12, "stone", WHITE)
    st.lathe([(1.6, 7.4), (6.4, 8.6), (6.8, 9.6), (6.4, 9.7), (6.0, 9.0), (1.8, 8.3)], 16, "stone dark", WHITE)
    st.lathe([(1.2, 13.5), (4.0, 14.5), (4.3, 15.3), (4.0, 15.4), (3.7, 14.8), (1.3, 14.3)], 14, "stone dark", WHITE)
    st.lathe([(0, 18.4), (1.0, 18.4), (1.5, 19.2), (1.5, 20.0), (1.0, 20.7), (0.5, 21.0), (0.5, 22.4), (0.3, 23.4), (0, 24.0)], 10, "stone", WHITE)
    for i in range(8):                                                    # carved lions heads (blocks with a muzzle) round the lower bowl
        with st.at(Rz(45 * i)):
            st.box(6.0, 7.2, -0.55, 0.55, 8.2, 9.4, "stone", skip=())
            st.box(7.2, 7.7, -0.35, 0.35, 8.5, 9.1, "stone dark")
    # water: basin surface, bowl films and falls
    wt.prism([(math.cos(rad(22.5 + 45 * i)) * (R - 1.75), math.sin(rad(22.5 + 45 * i)) * (R - 1.75)) for i in range(8)], 2.7, 2.7, "water", skip=("-z",))
    wt.lathe([(0, 9.35), (5.9, 9.35), (5.9, 9.4), (0, 9.4)], 16, "water")
    wt.lathe([(0, 15.1), (3.6, 15.1), (3.6, 15.15), (0, 15.15)], 14, "water")
    for i in range(8):                                                    # falls from the lion heads into the basin
        with wt.at(Rz(45 * i)):
            pts = [(7.7, 8.8), (8.3, 8.6), (9.0, 7.4), (9.6, 5.0), (9.9, 2.7)]
            for (r0, z0), (r1, z1) in zip(pts, pts[1:]):
                wt.quad(V((r0, -0.16, z0)), V((r0, 0.16, z0)), V((r1, 0.16, z1)), V((r1, -0.16, z1)), "water", V((0.5, 0, 0.5)))
                wt.quad(V((r0, 0.16, z0)), V((r0, -0.16, z0)), V((r1, -0.16, z1)), V((r1, 0.16, z1)), "water", V((-0.5, 0, -0.5)))
        with wt.at(Rz(45 * i + 22.5)):                                    # upper bowl spouts
            wt.quad(V((3.9, -0.14, 14.9)), V((3.9, 0.14, 14.9)), V((5.4, 0.14, 9.5)), V((5.4, -0.14, 9.5)), "water", V((1, 0, 0.3)))
    import math as _m
    hull = [(R * _m.cos(rad(22.5 + 45 * i)), R * _m.sin(rad(22.5 + 45 * i)), z) for i in range(8) for z in (0.0, 3.8)]
    return [st, wt], dict(hull=("basin", hull), col=[("pedestal", (4.0, 4.0, 22.0), (0, 0, 11.0))], col_note="basin rim as one hull (3.8 high, not walk-in) and the pedestal as one box")


# ================================================================ banners, lamp, sign
def make_banner_pole(cell, tint):
    p, c = TP("pole", seed=151), TP("cloth", seed=153)
    p.box(-1.5, 1.5, -1.5, 1.5, 0.0, 1.0, "stone dark")
    p.box(-1.1, 1.1, -1.1, 1.1, 1.0, 2.2, "stone")
    p.lathe([(0, 1.5), (0.8, 1.5), (0.55, 2.4), (0.5, 22.0), (0.7, 22.3), (0.55, 22.6), (0.0, 22.6)], 8, "oak dark")
    p.lathe([(0, 22.5), (0.7, 22.5), (0.9, 23.2), (0.4, 24.0), (0, 24.9)], 8, "iron", (0.9, 0.78, 0.45))
    p.beam(V((-3.4, 0.0, 20.8)), V((3.4, 0.0, 20.8)), 0.55, 0.55, "oak dark")
    for s in (-1, 1):
        p.lathe([(0, 0), (0.45, 0), (0.45, 0.3), (0, 0.5)], 6, "iron", WHITE, Tr(s * 3.55, 0, 20.8))
        p.beam(V((s * 0.5, 0, 19.6)), V((s * 2.0, 0, 20.8)), 0.4, 0.4, "oak dark")
    cloth(c, 5.0, 14.0, cell, V((0, -0.35, 20.5)), nx=4, ny=9, wave=0.45, tint=tint, swallow=0.12)
    col = [("pole base", (3.0, 3.0, 2.2), (0, 0, 1.1)), ("pole", (1.0, 1.0, 22.0), (0, 0, 12.0))]
    return [p, c], dict(col=col, col_note="base block and pole only; cloth never collides")


def make_banner_wall(cell, tint):
    p, c = TP("bracket", seed=161), TP("cloth", seed=163)
    p.box(-0.6, 0.6, 0.0, 0.5, 0.0, 11.0, "oak dark")
    p.beam(V((0, 0.0, 10.4)), V((0, -4.6, 10.4)), 0.5, 0.5, "iron")
    p.beam(V((0, 0.0, 6.6)), V((0, -3.6, 10.4)), 0.4, 0.4, "iron")
    p.beam(V((-2.2, -4.4, 10.5)), V((2.2, -4.4, 10.5)), 0.4, 0.4, "iron")
    p.lathe([(0, 0), (0.5, 0), (0.5, 0.4), (0.3, 0.7), (0, 0.8)], 6, "iron", WHITE, Tr(2.35, -4.4, 10.4))
    p.lathe([(0, 0), (0.5, 0), (0.5, 0.4), (0.3, 0.7), (0, 0.8)], 6, "iron", WHITE, Tr(-2.35, -4.4, 10.4))
    cloth(c, 4.0, 10.0, cell, V((0, -4.5, 10.2)), nx=4, ny=8, wave=0.35, tint=tint, swallow=0.12)
    return [p, c], dict(col=[], col_note="no collision; wall furniture")


def make_bunting():
    p, c = TP("rope", seed=171), TP("pennants", seed=173)
    n = 7
    pts = []
    for i in range(n * 2 + 1):
        u = i / (n * 2)
        pts.append(V((-8 + 16 * u, 0, -1.9 * 4 * u * (1 - u))))
    p.tube(pts, 0.1, 4, "oak dark", dens=2.0)
    cells = [("shutter blue", WHITE), ("plaster", WHITE), ("thatch", RED)]
    for i in range(n * 2):
        a, b = pts[i], pts[i + 1]
        if i % 2:
            continue
        mid = (a + b) / 2
        cell, tint = cells[(i // 2) % 3]
        tip = mid + V((0, 0, -2.0))
        c.poly([a, b, tip], cell, -Y, tint, vdir=Z)
        c.poly([a + V((0, 0.07, 0)), tip + V((0, 0.07, 0)), b + V((0, 0.07, 0))], cell, Y, shade(tint, 0.85), vdir=Z)
    return [p, c], dict(col=[], col_note="no collision; hangs between two houses, ends at x = -8 and +8, z = 0")


def make_lamp():
    p, g = TP("post", seed=181), TP("glass", glow="amber", seed=183)
    p.lathe([(0, 0), (1.6, 0), (1.6, 0.5), (1.1, 0.9), (1.0, 2.2), (1.3, 2.5), (1.3, 3.0), (0.55, 3.4), (0.45, 13.0), (0.7, 13.3), (0.55, 13.7), (0.0, 13.7)], 8, "iron", WHITE, None, 22.5)
    p.beam(V((0.4, 0, 12.4)), V((3.0, 0, 12.4)), 0.4, 0.4, "iron")
    p.beam(V((0.4, 0, 10.2)), V((3.0, 0, 12.0)), 0.3, 0.3, "iron")
    with p.at(Tr(3.0, 0, 0)):
        p.lathe([(0, 9.7), (1.15, 9.7), (1.15, 9.9), (0.9, 10.1), (0.0, 10.1)], 8, "iron")
        p.lathe([(0, 12.2), (1.25, 12.2), (1.0, 12.9), (0.3, 13.5), (0, 13.7)], 8, "iron")
        for k in range(4):
            a = rad(90 * k + 45)
            p.beam(V((math.cos(a) * 0.95, math.sin(a) * 0.95, 10.1)), V((math.cos(a) * 1.05, math.sin(a) * 1.05, 12.3)), 0.2, 0.2, "iron")
        g.lathe([(0, 10.1), (0.85, 10.2), (0.95, 11.2), (0.85, 12.2), (0, 12.2)], 8, "plaster")
    return [p, g], dict(col=[("post", (1.4, 1.4, 13.0), (0, 0, 6.5))], col_note="post only")


def make_sign():
    p = TP("sign", seed=191)
    p.box(-0.6, 0.6, 0.0, 0.5, -0.2, 9.0, "oak dark")
    p.beam(V((0, 0.2, 8.2)), V((0, -5.4, 8.2)), 0.55, 0.55, "oak dark")
    p.beam(V((0, 0.2, 4.4)), V((0, -3.4, 8.0)), 0.4, 0.4, "oak dark")
    for yy in (-1.0, -4.7):
        p.box(-0.12, 0.12, yy - 0.12, yy + 0.12, 6.0, 8.1, "iron")
    p.box(-0.35, 0.35, -5.4, -0.6, 5.0, 6.2, "oak")
    for y0, y1 in ((-5.55, -5.4), (-0.6, -0.45)):
        p.box(-0.45, 0.45, y0, y1, 4.9, 6.3, "oak dark")
    p.box(-0.45, 0.45, -5.55, -0.45, 6.2, 6.3, "oak dark")
    p.box(-0.45, 0.45, -5.55, -0.45, 4.9, 5.0, "oak dark")
    for sx in (-1, 1):                                             # tankard in relief on both faces
        x0, x1 = sorted((sx * 0.35, sx * 0.62))
        p.box(x0, x1, -3.8, -2.4, 5.1, 5.95, "plaster", (0.9, 0.85, 0.75))
        p.box(x0, x1, -3.9, -2.3, 5.95, 6.15, "plaster")
        p.box(x0, x1, -2.4, -1.95, 5.3, 5.8, "iron")
    return [p], dict(col=[], col_note="no collision; wall furniture")


# ================================================================ stalls
def awning(p, w, d, z_back, z_front, stripes, cells, y_front, y_back, x0=None):
    """Sloping cloth over the stall with stripes along the slope and a scalloped valance at the front."""
    x0 = -w / 2 if x0 is None else x0
    sw = w / stripes
    for i in range(stripes):
        cell, tint = cells[i % len(cells)]
        xa, xb = x0 + sw * i, x0 + sw * (i + 1)
        n = 3
        pts = []
        for j in range(n + 1):
            t = j / n
            y = y_back + (y_front - y_back) * t
            z = z_back + (z_front - z_back) * t - 0.45 * math.sin(math.pi * t) * 0.0 - 0.28 * math.sin(math.pi * t)
            pts.append((y, z))
        for j in range(n):
            (ya, za), (yb, zb) = pts[j], pts[j + 1]
            q = [V((xa, ya, za)), V((xb, ya, za)), V((xb, yb, zb)), V((xa, yb, zb))]
            p.poly(q, cell, V((0, -0.2, 1)), tint, vdir=V((0, 1, 0)))
            p.poly([c - V((0, 0, 0.1)) for c in q], cell, V((0, 0.2, -1)), shade(tint, 0.85), vdir=V((0, 1, 0)))
        yf, zf = pts[-1]
        tip = V(((xa + xb) / 2, yf - 0.1, zf - 1.5))
        p.poly([V((xa, yf, zf)), V((xb, yf, zf)), tip], cell, -Y, shade(tint, 0.95), vdir=Z)
        p.poly([V((xb, yf + 0.08, zf)), V((xa, yf + 0.08, zf)), tip + V((0, 0.08, 0))], cell, Y, shade(tint, 0.8), vdir=Z)


def stall_frame(p, w=12.0, d=8.0, zb=14.0, zf=11.0):
    hw, hd = w / 2, d / 2
    for sx in (-1, 1):
        p.box(sx * (hw - 0.4) - 0.4, sx * (hw - 0.4) + 0.4, hd - 0.8, hd, 0.0, zb, "oak dark")
        p.box(sx * (hw - 0.4) - 0.4, sx * (hw - 0.4) + 0.4, -hd, -hd + 0.8, 0.0, zf, "oak dark")
        p.beam(V((sx * (hw - 0.4), hd - 0.4, zb - 0.4)), V((sx * (hw - 0.4), -hd + 0.4, zf - 0.4)), 0.7, 0.7, "oak dark")
    p.beam(V((-hw, -hd + 0.4, zf - 0.4)), V((hw, -hd + 0.4, zf - 0.4)), 0.7, 0.7, "oak dark")
    p.beam(V((-hw, hd - 0.4, zb - 0.4)), V((hw, hd - 0.4, zb - 0.4)), 0.7, 0.7, "oak dark")
    for sx in (-1, 1):
        p.beam(V((sx * (hw - 0.4), -hd + 0.4, zf - 3.0)), V((sx * (hw - 2.4), -hd + 0.4, zf - 0.4)), 0.5, 0.5, "oak dark")


def counter(p, w=12.0, y=-2.9, ztop=3.6):
    hw = w / 2
    p.box(-hw + 0.4, hw - 0.4, y - 1.4, y + 1.4, 0.0, ztop - 0.35, "oak")
    p.box(-hw + 0.1, hw - 0.1, y - 1.7, y + 1.7, ztop - 0.35, ztop, "oak dark")
    for i in range(-4, 5):
        p.box(i * 1.3 - 0.07, i * 1.3 + 0.07, y - 1.45, y - 1.4, 0.4, ztop - 0.5, "oak dark")


def make_stall(kind):
    p, c, g = TP("frame", seed=201 + len(kind)), TP("cloth", seed=211 + len(kind)), TP("goods", seed=221 + len(kind))
    rng = random.Random(9 + len(kind))
    w, d = 12.0, 8.0
    stall_frame(p, w, d, 14.0, 11.0)
    counter(p, w)
    if kind == "produce":
        cells = [("thatch", RED), ("plaster", WHITE)]
    else:
        cells = [("shutter blue", WHITE), ("plaster", WHITE)]
    awning(c, w + 1.2, d + 1.0, 14.35, 11.2, 8, cells, -d / 2 - 0.6, d / 2 + 0.4)
    # back shelf
    p.box(-w / 2 + 0.8, w / 2 - 0.8, d / 2 - 1.3, d / 2 - 0.3, 5.2, 5.6, "oak")
    p.box(-w / 2 + 0.8, w / 2 - 0.8, d / 2 - 1.3, d / 2 - 0.3, 8.4, 8.8, "oak")
    if kind == "produce":
        for i, xx in enumerate((-4.2, -1.4, 1.4, 4.2)):                     # crates with fruit, vegetables
            g.box(xx - 1.2, xx + 1.2, -3.9, -1.9, 3.6, 4.5, "oak")
            for j in range(7):
                ax, ay = xx + rng.uniform(-0.8, 0.8), -2.9 + rng.uniform(-0.6, 0.6)
                cell, tint = (("roof red", (1.0, 0.75, 0.7)), ("leaf", WHITE), ("thatch", (1.0, 0.9, 0.5)), ("leaf light", WHITE))[i]
                g.lathe([(0, 0), (0.5, 0.1), (0.58, 0.5), (0.4, 0.95), (0, 1.0)], 7, cell, tint, Tr(ax, ay, 4.5))
        for xx in (-5.2, 5.2):
            g.lathe([(0, 0), (0.9, 0), (1.1, 1.2), (0.8, 2.2), (0.35, 2.7), (0, 2.8)], 8, "thatch", (0.85, 0.8, 0.7), Tr(xx, 2.4, 0.0))
        for xx, cell in ((-3.0, "oak"), (0.0, "oak"), (3.0, "oak")):
            g.lathe([(0, 0), (1.2, 0), (1.3, 1.0), (1.2, 2.2), (0, 2.2)], 10, cell, (0.85, 0.7, 0.55), Tr(xx, 2.2, 0.0))
            g.lathe([(0, 2.15), (1.15, 2.15), (0.9, 2.7), (0.5, 2.95), (0, 3.0)], 8, "leaf" if xx else "roof red", (1.0, 0.8, 0.8) if xx == 0 else WHITE, Tr(xx, 2.2, 0.0))
        for xx in (-4.5, 0.0, 4.5):
            g.box(xx - 0.9, xx + 0.9, d / 2 - 1.2, d / 2 - 0.4, 5.6, 6.4, "oak dark")
            g.lathe([(0, 0), (0.4, 0.0), (0.5, 0.6), (0.3, 1.0), (0, 1.05)], 6, "roof red", (1.0, 0.7, 0.6), Tr(xx, d / 2 - 0.8, 6.4))
    else:
        for i, xx in enumerate((-4.4, -1.8, 0.8, 3.4)):                     # bolts of cloth lying on the counter and on the shelf
            cell, tint = (("shutter blue", WHITE), ("plaster", WHITE), ("thatch", RED), ("leaf", (0.85, 1.0, 0.85)))[i]
            g.lathe([(0, 0), (0.75, 0), (0.75, 3.2), (0, 3.2)], 9, cell, tint, Tr(xx, -2.9, 4.4) @ Matrix.Rotation(rad(90), 4, "Y") @ Matrix.Translation((0, 0, -1.6)))
            g.lathe([(0, 0), (0.75, 0), (0.75, 3.2), (0, 3.2)], 9, cell, shade(tint, 0.9), Tr(xx + 0.4, d / 2 - 0.8, 6.3) @ Matrix.Rotation(rad(90), 4, "Y") @ Matrix.Translation((0, 0, -1.6)))
        cloth(c, 3.2, 5.0, "plaster", V((3.8, d / 2 - 1.2, 10.8)), nx=3, ny=5, wave=0.2, tint=(1, 0.95, 0.88))
        cloth(c, 3.2, 4.0, "thatch", V((-3.6, d / 2 - 1.2, 10.8)), nx=3, ny=5, wave=0.2, tint=RED)
        p.beam(V((-5.5, d / 2 - 1.2, 10.9)), V((5.5, d / 2 - 1.2, 10.9)), 0.35, 0.35, "oak dark")
        for xx in (-3.0, 3.0):
            g.box(xx - 1.5, xx + 1.5, 1.2, 3.4, 0.0, 1.6, "oak")
            g.box(xx - 1.3, xx + 1.3, 1.4, 3.2, 1.6, 2.8, "thatch", (0.9, 0.85, 0.7))
    col = [("counter", (w - 0.2, 3.4, 3.6), (0, -2.9, 1.8)), ("post left back", (0.8, 0.8, 14.0), (-w / 2 + 0.8, d / 2 - 0.4, 7.0)), ("post right back", (0.8, 0.8, 14.0), (w / 2 - 0.8, d / 2 - 0.4, 7.0)),
           ("back table", (w - 1.6, 1.6, 3.0), (0, d / 2 - 0.8, 1.5))]
    return [p, c, g], dict(col=col, col_note="counter and posts; the awning is above 11 studs and the goods never collide; the stall is walk-behind through the open sides")


def make_cart():
    p, g = TP("cart", seed=231), TP("goods", seed=233)
    p.box(-4.0, 4.0, -2.2, 2.2, 3.0, 3.5, "oak")
    for sx in (-1, 1):
        p.box(min(sx * 4.0, sx * 3.6), max(sx * 4.0, sx * 3.6), -2.2, 2.2, 3.5, 4.6, "oak dark")
        p.box(-3.6, 3.6, sx * 2.0 - 0.2, sx * 2.0 + 0.2, 3.5, 4.6, "oak dark")
        for wy in (sx * 2.6,):
            with p.at(Tr(0, wy, 2.2) @ Matrix.Rotation(rad(90), 4, "X")):
                p.lathe([(0, -0.3), (2.2, -0.3), (2.2, 0.3), (1.8, 0.3), (1.8, -0.1), (0.6, -0.1), (0.6, 0.35), (0, 0.35)], 12, "oak dark")
                for k in range(8):
                    a = rad(45 * k)
                    p.beam(V((0, 0, 0)), V((math.cos(a) * 2.0, math.sin(a) * 2.0, 0)), 0.34, 0.34, "oak dark", up=Z)
                p.lathe([(2.2, -0.35), (2.35, -0.3), (2.35, 0.3), (2.2, 0.35)], 12, "iron")
        p.beam(V((-4.0, sx * 1.6, 3.2)), V((-9.0, sx * 1.0, 3.0)), 0.5, 0.5, "oak dark")
    p.box(-9.6, -8.6, -1.6, 1.6, 2.8, 3.3, "oak dark")
    p.box(-4.0, 4.0, -0.2, 0.2, 2.6, 3.0, "oak dark")
    for xx in (-2.2, 0.0, 2.2):
        g.lathe([(0, 0), (1.0, 0), (1.2, 1.4), (0.9, 2.6), (0.4, 3.1), (0, 3.2)], 8, "thatch", (0.85, 0.78, 0.62), Tr(xx, 0, 4.6) @ Matrix.Diagonal((1, 1, 1.0, 1)))
    g.lathe([(0, 0), (1.3, 0), (1.4, 1.2), (1.3, 2.4), (0, 2.4)], 10, "oak", (0.8, 0.7, 0.55), Tr(-2.8, -1.0, 3.5) @ Matrix.Diagonal((0.8, 0.8, 0.8, 1)))
    col = [("bed", (8.0, 4.4, 1.6), (0, 0, 3.3)), ("wheel left", (1.0, 4.4, 4.4), (0, 2.6, 2.2)), ("wheel right", (1.0, 4.4, 4.4), (0, -2.6, 2.2))]
    return [p, g], dict(col=col, col_note="bed and wheels as boxes; the handles overhang 5 studs")


MODULES = []


def reg(asset_id, desc, pivot, group, fn, tags=()):
    MODULES.append((asset_id, desc, pivot, group, fn, tuple(tags)))


FOOT = "middle of the footprint, ground z = 0, front (street side) at -Y (glTF +Z)"
STACK = "middle of the footprint; the module's own z = 0 is its bottom: stack by adding the heights of the stages below"
reg("env-townkit-clock-tower-base", "Clock tower stage 1: 22 x 22 stone base with batter, 9 x 12 arched passage through (front to back), quoins, plinth, arrow slits, corbel table", FOOT + "; stack stage 2 at z = 26", "tower",
    make_tower_base, ("tower", "gate"))
reg("env-townkit-clock-tower-shaft", "Clock tower stage 2: 16 x 16 ashlar shaft with string courses, slits, shuttered windows and a corbel table", STACK + " (place at z = 26)", "tower", make_tower_shaft, ("tower",))
reg("env-townkit-clock-tower-clock", "Clock tower stage 3: jettied 18 x 18 half-timbered clock stage with a dial on each face", STACK + " (place at z = 60)", "tower", make_tower_clock, ("tower", "clock"))
reg("env-townkit-clock-tower-spire", "Clock tower stage 4: open belfry with louvres and a bell, steep tiled pyramid roof, finial and weather vane", STACK + " (place at z = 82)", "tower", make_tower_spire, ("tower", "roof"))
reg("env-townkit-fountain", "Market fountain: octagonal basin, three-tier carved column, eight lion-head spouts and falling water (flat water mesh)", "middle of the basin, ground z = 0", "square", make_fountain, ("fountain", "water"))
reg("env-townkit-banner-pole-red", "Banner pole 25 studs with stone base, cross arm and hanging red swallow-tail banner", "foot of the pole, banner faces -Y", "banner", lambda: make_banner_pole("thatch", RED), ("banner",))
reg("env-townkit-banner-pole-blue", "Banner pole 25 studs with stone base, cross arm and hanging blue swallow-tail banner", "foot of the pole, banner faces -Y", "banner", lambda: make_banner_pole("shutter blue", WHITE), ("banner",))
reg("env-townkit-banner-wall-red", "Wall banner on an iron arm, red, 10 studs long", "wall plane at y = 0, arm towards -Y, bottom of the batten at z = 0", "banner", lambda: make_banner_wall("thatch", RED), ("banner",))
reg("env-townkit-banner-wall-blue", "Wall banner on an iron arm, blue, 10 studs long", "wall plane at y = 0, arm towards -Y, bottom of the batten at z = 0", "banner", lambda: make_banner_wall("shutter blue", WHITE), ("banner",))
reg("env-townkit-bunting", "Rope of 7 pennants for 16 studs between two houses", "middle of the rope; the ends (x = -8 and +8) sit at z = 0, the sag is 1.9", "banner", make_bunting, ("banner",))
reg("env-townkit-lamp-post", "Iron street lamp 14 studs with bracket arm and an amber lit lantern (flat Neon mesh)", "foot of the post, lantern towards +X", "lamp", make_lamp, ("lamp",))
reg("env-townkit-sign-hanging", "Hanging tavern sign on an oak bracket with a tankard on both sides", "wall plane at y = 0, arm towards -Y", "lamp", make_sign, ("sign",))
reg("env-townkit-stall-produce", "Market stall 12 x 8 with red and cream striped awning, counter, crates of fruit, baskets and sacks", FOOT, "stall", lambda: make_stall("produce"), ("stall",))
reg("env-townkit-stall-cloth", "Market stall 12 x 8 with blue and cream striped awning, cloth bolts, hanging cloth and storage", FOOT, "stall", lambda: make_stall("cloth"), ("stall",))
reg("env-townkit-handcart", "Hand cart with two spoked wheels, hay sacks and a barrel", "middle of the bed, wheels on the ground, handles towards -X", "stall", make_cart, ("stall", "prop"))
