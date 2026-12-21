"""Shared small-plant helpers (stems, blades, petal rings, bells, domes, caps) used by the shrub, flower and ground
generators. All coordinates are metres (the build scales to studs on save). Every helper is deterministic given
the caller's random.Random and writes UVs / vertex colour / normals through veg_lib.VM."""
from __future__ import annotations

import math

from mathutils import Vector as V

import veg_lib as VL
import veg_trim as T
from veg_lib import UP, WHITE, hexlin, jit, ico, leaf, lathe, ribbon, tube

STEM_R = (0.5, 0.0, 1.0, 1.0)      # right half of the 'blade stem' cell = stem / reed texture
BLADE_R = (0.0, 0.0, 0.5, 1.0)     # left half = grass blade


def rot_z(v, a):
    c, s = math.cos(a), math.sin(a)
    return V((v.x * c - v.y * s, v.x * s + v.y * c, v.z))


def steps_for(lod, n=(1, 2, 4)):
    return n[lod]


def stem(vm, p0, p1, r0, r1, bend=V((0, 0, 0)), sides=4, segs=3, col=WHITE, cell="blade stem", region=STEM_R, tip=False):
    p0, p1 = V(p0), V(p1)
    pts = [p0.lerp(p1, i / segs) + bend * math.sin(math.pi * i / segs) for i in range(segs + 1)]
    rad = [r0 + (r1 - r0) * i / segs for i in range(segs + 1)]
    tube(vm, pts, rad, sides, cell, 1e9, col, None, tip=tip, region=region)
    return pts


def blade(vm, base, d, h, w, curl, tint, cell="blade stem", region=BLADE_R, segs=3, double=True, ncen=None):
    """Curved grass blade: lean direction d (horizontal unit), height h, base width w, curl (0 straight .. 1 droops)."""
    d = V((d.x, d.y, 0)).normalized()
    pts = []
    for i in range(segs + 1):
        t = i / segs
        lean = curl * h * (t ** 2) * 0.9
        pts.append(V(base) + d * lean + V((0, 0, h * t * (1 - 0.35 * curl * t))))
    ws = [w * (1 - 0.15 * i / segs) for i in range(segs)] + [0.0]
    ribbon(vm, pts, ws, cell, region, tint, face=d, double=double, ncen=ncen, mixr=0.0)


def petal_ring(vm, c, n, L_, W, normal, tilt, swatch, tint, rnd, cup=0.12, spin=0.0, double=True, shape="diamond", cell="petals"):
    """n petals around centre c, axis rotated `tilt` radians out of the normal plane (0 = flat disc, 1.2 = bowl)."""
    nrm = V(normal).normalized()
    ref = nrm.orthogonal().normalized()
    for i in range(n):
        a = spin + 2 * math.pi * i / n + rnd.uniform(-0.08, 0.08)
        rad = (ref * math.cos(a) + nrm.cross(ref) * math.sin(a)).normalized()
        axis = (rad * math.cos(tilt) + nrm * math.sin(tilt)).normalized()
        face = (nrm * math.cos(tilt) - rad * math.sin(tilt)).normalized()
        leaf(vm, V(c) + rad * 0.008, axis, face, L_ * rnd.uniform(0.92, 1.08), W, cell, jit(rnd, tint, 0.05), None, 0.0, double,
             curl=cup, region=T.swatch(4, swatch), shape=shape)


def dome(vm, c, r, h, sides, palette_k, col=WHITE, flat=0.0, rot=0.0):
    """Small closed disc/dome (flower centre, berry, seed head) from the palette cell."""
    prof = [(0.0, 0.0), (r * 0.96, h * 0.1), (r, h * 0.4), (r * 0.78, h * 0.85), (r * 0.35, h), (0.0, h * 1.02)]
    uvf = VL.palette_uv(palette_k)
    rings = lathe(vm, prof, sides, c, "palette", T.swatch(4, palette_k), "cyl", col, rot=rot)
    # constant palette colour: collapse UVs to the swatch centre
    return rings


def berry(vm, c, r, palette_k, rnd, sub=0):
    ico(vm, V(c), r, sub, (1, 1, 0.94), 0.0, rnd.randrange(99), lambda u: VL.palette_uv(palette_k, (0.5, 0.5)), WHITE, ncen=V(c))


def bell(vm, base, axis, length, r_top, r_mouth, palette_swatch, tint, sides=6, cell="petals"):
    """Hanging bell/tube flower: narrow neck at `base`, flaring mouth at the open end (axis = direction from neck to mouth)."""
    a = V(axis).normalized()
    ref = a.orthogonal().normalized()
    ref2 = a.cross(ref)
    prof = [(0.0, 0.0), (r_top, 0.05 * length), (r_top * 1.15, 0.45 * length), (r_mouth, 0.95 * length), (r_mouth * 0.7, length)]
    rings = []
    for i, (r, z) in enumerate(prof):
        if r <= 1e-5:
            rings.append([vm.vert(V(base) + a * z, T.uv(cell, 0.5, 0.5, T.swatch(4, palette_swatch)), tint, -a)])
            continue
        ring = []
        for k in range(sides + 1):
            th = 2 * math.pi * (k % sides) / sides
            d = ref * math.cos(th) + ref2 * math.sin(th)
            ring.append(vm.vert(V(base) + a * z + d * r, T.uv(cell, k / sides, i / (len(prof) - 1), T.swatch(4, palette_swatch)), tint, d))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        if len(r0) == 1:
            for k in range(sides):
                vm.face(r0[0], r1[k + 1], r1[k])
        else:
            for k in range(sides):
                vm.face(r0[k], r0[k + 1], r1[k + 1], r1[k])


def mushroom(vm, c, R, H, lean, cell, cap_region, stem_region, rnd, tint=WHITE, stem_tint=WHITE, sides=9):
    """One mushroom: closed cap (top view planar UV in cap_region, underside from the stem patch) and a stem with a
    slight lean. R cap radius, H total height."""
    c = V(c)
    lean = V(lean)
    sh = H * 0.68
    # stem
    pts = [c + lean * (i / 3) ** 2 * H + V((0, 0, sh * i / 3 * 1.02)) for i in range(4)]
    rr = [R * 0.3, R * 0.26, R * 0.22, R * 0.21]
    tube(vm, pts, rr, 7, cell, 1e9, stem_tint, None, tip=False, region=stem_region)
    top = pts[-1]
    zb = top.z - 0.02
    prof = [(0.0, 0.0), (0.5 * R, -0.015 * R), (0.97 * R, 0.1 * R), (R, 0.2 * R), (0.85 * R, 0.46 * R), (0.5 * R, 0.66 * R), (0.0, 0.74 * R)]
    prof = [(r, z * (H * 0.32 / (0.74 * R))) for r, z in prof]
    centre = V((top.x, top.y, zb))
    rmax = R

    def region_for(i):
        return stem_region if i <= 1 else cap_region
    vm_rings = []
    for i, (r, z) in enumerate(prof):
        reg = region_for(i)
        i0, i1 = max(i - 1, 0), min(i + 1, len(prof) - 1)
        dr, dz = prof[i1][0] - prof[i0][0], prof[i1][1] - prof[i0][1]
        nl = math.hypot(dr, dz) or 1.0
        nr, nz = dz / nl, -dr / nl
        if r <= 1e-5:
            vm_rings.append([vm.vert(centre + V((0, 0, z)), T.uv(cell, 0.5, 0.5, reg), tint if i else tuple(x * 0.8 for x in stem_tint), V((0, 0, 1 if nz > 0 else -1)))])
            continue
        ring = []
        for k in range(sides + 1):
            th = 2 * math.pi * (k % sides) / sides
            x, y = r * math.cos(th), r * math.sin(th)
            col = tint if i > 1 else tuple(x2 * 0.85 for x2 in stem_tint)
            ring.append(vm.vert(centre + V((x, y, z)), T.uv(cell, 0.5 + 0.5 * x / rmax, 0.5 + 0.5 * y / rmax, reg), col,
                                V((nr * math.cos(th), nr * math.sin(th), nz))))
        vm_rings.append(ring)
    for r0, r1 in zip(vm_rings, vm_rings[1:]):
        if len(r0) == 1:
            for k in range(sides):
                vm.face(r0[0], r1[k + 1], r1[k])
        elif len(r1) == 1:
            for k in range(sides):
                vm.face(r0[k], r0[k + 1], r1[0])
        else:
            for k in range(sides):
                vm.face(r0[k], r0[k + 1], r1[k + 1], r1[k])


def mound(vm, c, R, h, rnd, cell="moss clover", region=(0, 0, 1, 1), tint=WHITE, sub=1, jag=0.12, uvscale=1.0):
    """Low dome of footprint radius R and height h above c.z, lying in the ground (moss patch, clover base, soil under litter).
    The ellipsoid is centred below c.z and cut flat at c.z so no sheer sides show."""
    c = V(c)
    ico(vm, c + V((0, 0, -0.35 * h)), R, sub, (1, 1, 1.35 * h / R), jag, rnd.randrange(999), VL.planar_uv(cell, region, uvscale), tint,
        flat_bottom=-0.35 * h / R, ncen=c + V((0, 0, -R * 1.2)))


def clearance_ok(p, others, d):
    return all((p - q).length >= d for q in others)
