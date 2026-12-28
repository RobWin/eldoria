"""Plan constants and clearance checks of the Crown townhouse (env-crown-townhouse-*). Pure Python, no bpy.

  py -I tools/gen/crown_kit_layout.py --check      door swing, passage, headroom, furniture bounds, collider and dressing volumes (exit 1 on error)
  py -I tools/gen/crown_kit_layout.py --selftest   the same check with the old (broken) porch and wing roof hull must FAIL (exit 1 if it passes)

Units: studs; x east, y north, z up; origin = middle of the main body, ground z = 0; the door gable faces -Y. Yaw in degrees about z
(a module's front is -Y: yaw 0 looks south, 90 east, -90 west). The generator (crown_kit.py) imports these numbers, so the plan
in docs/CROWN-KIT.md, the meshes, the collision boxes and this check cannot drift apart.
"""
from __future__ import annotations

import math
import sys

# ------------------------------------------------------------------ main body (centre 0, 0)
W, D = 32.0, 34.0            # footprint of the main body
TW = 1.0                     # wall thickness
FLOOR = 0.5                  # walking surface
PLINTH = 2.2                 # low stone base
H1 = 16.0                    # top of the ground storey
UP1 = 25.5                   # top of the upper storey (eave line)
JET = 2.0                    # front overhang of the upper floor
CEIL = 15.0                  # underside of the ceiling planks, main room (beams hang 0.8 below)
BEAM = 0.8
PITCH_MAIN = 46.0

# ------------------------------------------------------------------ left wing (lower, enclosed)
WING = dict(cx=-28.0, cy=-7.0, W=24.0, D=20.0, top=14.4, ceil=13.0, pitch=46.0)   # x -40..-16, y -17..3 (flush with the door gable)
# ------------------------------------------------------------------ arched door in the front wall
DOOR = dict(x=0.0, w=10.0, side=10.5, rise=2.5, leaf_w=9.6, leaf_t=0.9, hinge_x=-5.0)   # arch top = side + rise = 13.0; leaf mount y = -D/2 + TW/2
# ------------------------------------------------------------------ passage main -> wing in the main left wall (x = -12)
PASS = dict(y0=-9.0, y1=0.0, h=12.0)
# ------------------------------------------------------------------ open lean-to porch on the right (+X) wall
# x0 is the OUTER face of the main right wall (W / 2): nothing of the porch may reach into the main room (x <= W / 2 - TW)
PORCH = dict(x0=W / 2, x1=W / 2 + 10.5, y0=4.0, y1=17.0, post_x=W / 2 + 9.9, high=15.4, low=12.6, beam_z=11.6)

MAIN_IN = (-W / 2 + TW, -D / 2 + TW, W / 2 - TW, D / 2 - TW)                       # x0, y0, x1, y1 of the main room
WING_IN = (WING["cx"] - WING["W"] / 2 + TW, WING["cy"] - WING["D"] / 2 + TW, -W / 2, WING["cy"] + WING["D"] / 2 - TW)

# footprint (x, y) at yaw 0 and height, from assets/specs/env-surprise-hum-*.json (existing modules, reused unchanged)
FOOT = {"cottage-bed": (4.64, 9.46, 4.11), "cottage-hearth": (11.45, 6.25, 15.82), "cottage-shelf": (5.0, 1.43, 7.26),
        "cottage-table": (6.07, 6.21, 3.79), "crate-stack": (7.21, 4.02, 4.70)}
# (module, x, y, yaw, scale, role)
MAIN_ITEMS = [("cottage-hearth", 3.5, 13.5, 0, 0.8, "hearth"), ("cottage-table", 4.5, 2.0, 0, 0.9, "table"),
              ("cottage-shelf", 14.28, 7.0, -90, 1.0, "loot"), ("crate-stack", 11.5, -14.4, 0, 0.7, "loot")]
WING_ITEMS = [("cottage-bed", -34.0, -9.0, 0, 1.0, "bed"), ("cottage-shelf", -29.5, 1.28, 0, 1.0, "loot"),
              ("crate-stack", -23.0, -13.9, 0, 0.8, "loot"), ("cottage-table", -29.0, -13.0, 0, 0.8, "table")]
LANDING = 6.0                # clear depth on both sides of the passage

DOOR_ZTOP = DOOR["side"] + DOOR["rise"]
UP_Y0, UP_Y1 = -D / 2 - JET, D / 2           # upper storey y range (jettied front)
TAN = math.tan(math.radians(PITCH_MAIN))

# ------------------------------------------------------------------ roofs
ROOF = dict(eave=1.7, front_ext=1.6, back_ext=1.0, wing_overhang=2.2, wing_ext=1.3)
# dormer on the front slope of the wing roof: width, distance of its front wall from the wing ridge line, wall height, roof rise / half width
DORMER = dict(w=9.4, wall=8.6, h=5.6, rise=0.6, de=0.9)
# chunky stone pillar at the front-right corner of the main body (outside the wall: its back face is the wall plane y = -D / 2 + 0.5)
PILLAR = dict(x1=W / 2 + 1.2, y0=-D / 2 - 2.0, y1=-D / 2 + 0.5, z0=PLINTH + 0.4, courses=((5.6, 2.4), (5.2, 2.3), (4.7, 2.2)))
# planters (name: x0, x1, y0, y1, z0, z1); the wing planter stands on legs from the ground (z0 = legs top)
PLANTERS = {
    "wing front": (WING["cx"] + 0.6 - 5.4, WING["cx"] + 0.6 + 5.4, -D / 2 - 3.2, -D / 2 - 0.1, 1.5, 3.9),
    "right wall": (W / 2 + 1.0, W / 2 + 4.2, -11.6, -4.0, 0.0, 2.9),
    "upper window": (-4.9, 4.9, UP_Y0 - 3.2, UP_Y0 - 0.1, 16.4, 18.6),
    "porch tub": (PORCH["post_x"] - 0.6, PORCH["post_x"] + 0.6, PORCH["y1"] - 3.4, PORCH["y1"] - 1.2, 4.5, 5.3),
}
BARREL = dict(x=WING["cx"] - WING["W"] / 2 - 3.0, y=-D / 2 - 2.2, r=1.85 * 1.7, h=4.75 * 1.7)


def main_roof():
    hh = W / 2 + 0.3
    xe = hh + ROOF["eave"]
    return dict(hh=hh, xe=xe, ze=UP1 - ROOF["eave"] * TAN, zr=UP1 + hh * TAN, y0=UP_Y0 - ROOF["front_ext"], y1=UP_Y1 + ROOF["back_ext"])


def wing_roof():
    wt = math.tan(math.radians(WING["pitch"]))
    hy = WING["D"] / 2 + ROOF["wing_overhang"]
    return dict(wt=wt, hy=hy, ze=WING["top"] - ROOF["wing_overhang"] * wt, zr=WING["top"] + WING["D"] / 2 * wt,
                x0=WING["cx"] - WING["W"] / 2 - ROOF["wing_ext"], x1=-W / 2 + 0.1)


def dormer():
    wr, wt = wing_roof(), wing_roof()["wt"]
    g = dict(DORMER)
    g["hw"] = g["w"] / 2
    g["xc"] = WING["cx"]
    g["yw"] = WING["cy"] - g["wall"]
    g["z_slope"] = wr["zr"] - g["wall"] * wt
    g["ztop"] = g["z_slope"] + g["h"]
    g["dzr"] = g["ztop"] + g["hw"] * g["rise"]
    hit = (wr["zr"] - g["dzr"]) / wt                  # distance from the wing ridge line where the dormer ridge runs into the slope
    g["hit"] = hit
    g["dy0"], g["dy1"] = g["yw"] - 1.0, WING["cy"] - max(0.0, hit - 0.4)
    return g


# ------------------------------------------------------------------ collision (single source: the generator builds exactly these)
def hulls(wing_hull=None):
    """Convex hulls of the roofs. The wing hull starts at the wing wall top (above the wing ceiling) and stops at the main wall plane."""
    m, w = main_roof(), wing_roof()
    main = [(-m["xe"], m["y0"], m["ze"]), (m["xe"], m["y0"], m["ze"]), (0, m["y0"], m["zr"] + 0.6),
            (-m["xe"], m["y1"], m["ze"]), (m["xe"], m["y1"], m["ze"]), (0, m["y1"], m["zr"] + 0.6)]
    cy, hy = WING["cy"], WING["D"] / 2
    x0, x1, zt = w["x0"], -W / 2, WING["top"]
    wing = [(x0, cy - hy, zt), (x1, cy - hy, zt), (x0, cy + hy, zt), (x1, cy + hy, zt), (x0, cy, w["zr"] + 0.5), (x1, cy, w["zr"] + 0.5)]
    return [("roof main", main), ("roof wing", wing_hull if wing_hull is not None else wing)]


def shell_boxes():
    """(name, size, centre) of the shell collision boxes: one per wall and floor, none in the doorway or the passage."""
    c = []
    box = lambda n, size, loc: c.append((n, size, loc))     # noqa: E731
    dw = DOOR["w"]
    xl, xr = -W / 2, W / 2
    box("floor main", (W, D, FLOOR), (0, 0, FLOOR / 2))
    box("floor wing", (WING["W"], WING["D"], FLOOR), (WING["cx"], WING["cy"], FLOOR / 2))
    box("wall front left", (-dw / 2 - xl, TW, H1), ((xl - dw / 2) / 2, -D / 2 + TW / 2, H1 / 2))
    box("wall front right", (xr - dw / 2, TW, H1), ((xr + dw / 2) / 2, -D / 2 + TW / 2, H1 / 2))
    box("lintel front", (dw, TW, H1 - DOOR_ZTOP - 0.6), (0, -D / 2 + TW / 2, (H1 + DOOR_ZTOP + 0.6) / 2))
    box("wall back", (W, TW, H1), (0, D / 2 - TW / 2, H1 / 2))
    box("wall right", (TW, D, H1), (W / 2 - TW / 2, 0, H1 / 2))
    y0, y1 = PASS["y0"], PASS["y1"]
    box("wall left front", (TW, y0 + D / 2, H1), (-W / 2 + TW / 2, (-D / 2 + y0) / 2, H1 / 2))
    box("wall left back", (TW, D / 2 - y1, H1), (-W / 2 + TW / 2, (D / 2 + y1) / 2, H1 / 2))
    box("lintel passage", (TW, y1 - y0, H1 - PASS["h"] - FLOOR), (-W / 2 + TW / 2, (y0 + y1) / 2, (H1 + PASS["h"] + FLOOR) / 2))
    box("ceiling main", (W, D, 1.0), (0, 0, CEIL + 0.5))
    box("upper storey", (W, UP_Y1 - UP_Y0, UP1 - H1 - 1.0), (0, (UP_Y0 + UP_Y1) / 2, (UP1 + H1 + 1.0) / 2))
    cx, cy, Ww, Dw, t = WING["cx"], WING["cy"], WING["W"], WING["D"], WING["top"]
    box("wing wall front", (Ww, TW, t), (cx, cy - Dw / 2 + TW / 2, t / 2))
    box("wing wall back", (Ww, TW, t), (cx, cy + Dw / 2 - TW / 2, t / 2))
    box("wing wall left", (TW, Dw - 2 * TW, t), (cx - Ww / 2 + TW / 2, cy, t / 2))
    box("wing ceiling", (Ww, Dw, t - WING["ceil"]), (cx, cy, (t + WING["ceil"]) / 2))
    return c


def porch_boxes(porch=None):
    po = porch or PORCH
    c = []
    ym = (po["y0"] + po["y1"]) / 2
    for i, yy in enumerate((po["y0"] + 0.9, ym, po["y1"] - 0.9)):
        c.append((f"porch post {i}", (1.6, 1.6, po["beam_z"] + 1.2), (po["post_x"], yy, (po["beam_z"] + 1.2) / 2)))
    c.append(("porch counter", (1.6, po["y1"] - 0.5 - ym - 0.9, 4.5), (po["post_x"], (ym + 0.9 + po["y1"] - 0.5) / 2, 2.25)))
    return c


def porch_roof_box(porch=None):
    po = porch or PORCH
    return ("porch roof", (po["x1"] + 0.8 - po["x0"], po["y1"] - po["y0"] + 1.8, 3.9),
            ((po["x0"] + po["x1"] + 0.8) / 2, (po["y0"] + po["y1"]) / 2, po["beam_z"] + 3.0 + 0.1))


def bench_rect(porch=None):
    po = porch or PORCH
    return (po["x0"] + 0.3, po["y0"] + 1.2, po["x0"] + 2.4, po["y1"] - 2.2)


def dressing(porch=None):
    """(name, (x0, y0, z0, x1, y1, z1)) of every visible dressing that is built outside the wall shell: porch, pillar, dormer, planters, barrel."""
    po = porch or PORCH
    d = []
    bx = bench_rect(po)
    d.append(("porch bench", (bx[0], bx[1], 0.0, bx[2], bx[3], 3.2)))
    d.append(("porch wall plate", (po["x0"], po["y0"] - 0.8, po["high"] - 1.4, po["x0"] + 1.2, po["y1"] + 0.8, po["high"] - 0.1)))
    d.append(("porch footing", (po["x0"], po["y0"] - 0.2, 0.0, po["x1"] + 0.6, po["y1"] + 0.2, 0.4)))
    d.append(("porch roof (visual)", (po["x0"], po["y0"] - 0.9, po["low"] - 0.9, po["x1"] + 1.0, po["y1"] + 0.9, po["high"] + 0.6)))
    ym = (po["y0"] + po["y1"]) / 2
    d.append(("porch counter", (po["post_x"] - 0.8, ym + 0.9, 0.4, po["post_x"] + 0.8, po["y1"] - 0.5, 4.5)))
    wd = max(w for w, _ in PILLAR["courses"])
    d.append(("stone pillar", (PILLAR["x1"] - wd, PILLAR["y0"], PILLAR["z0"], PILLAR["x1"], PILLAR["y1"], PILLAR["z0"] + sum(h for _, h in PILLAR["courses"]))))
    g = dormer()
    d.append(("dormer", (g["xc"] - g["hw"] - g["de"], g["dy0"] - 0.5, g["z_slope"] - 0.2, g["xc"] + g["hw"] + g["de"], g["dy1"], g["dzr"] + 0.5)))
    for n, (a, b, c_, e, f, h) in PLANTERS.items():
        d.append((f"planter {n}", (a - 0.15, c_ - 0.15, 0.0 if "wing" in n else f, b + 0.15, e + 0.15, h + 1.4)))
    d.append(("barrel", (BARREL["x"] - BARREL["r"], BARREL["y"] - BARREL["r"], 0.0, BARREL["x"] + BARREL["r"], BARREL["y"] + BARREL["r"], BARREL["h"])))
    return d


def colliders(porch=None, wing_hull=None):
    """(name, (x0, y0, z0, x1, y1, z1)) of every collision volume (boxes and hull AABBs)."""
    out = []
    for n, size, loc in shell_boxes() + porch_boxes(porch) + [porch_roof_box(porch)]:
        out.append((n, (loc[0] - size[0] / 2, loc[1] - size[1] / 2, loc[2] - size[2] / 2, loc[0] + size[0] / 2, loc[1] + size[1] / 2, loc[2] + size[2] / 2)))
    for n, pts in hulls(wing_hull):
        xs, ys, zs = zip(*pts)
        out.append((n, (min(xs), min(ys), min(zs), max(xs), max(ys), max(zs))))
    return out


def box_overlap(a, b, eps=1e-6):
    return all(a[i] < b[i + 3] - eps and b[i] < a[i + 3] - eps for i in range(3))


def free_volumes():
    """Volumes that must stay free of every collider and dressing: both rooms up to their ceilings, the passage and the doorway."""
    mi, wi = MAIN_IN, WING_IN
    dw = DOOR["w"]
    return [("main room", (mi[0], mi[1], FLOOR, mi[2], mi[3], CEIL)),
            ("wing room", (wi[0], wi[1], FLOOR, wi[2], wi[3], WING["ceil"])),
            ("passage", (-W / 2, PASS["y0"], FLOOR, -W / 2 + TW, PASS["y1"], FLOOR + PASS["h"])),
            ("doorway", (DOOR["x"] - dw / 2, -D / 2, FLOOR, DOOR["x"] + dw / 2, -D / 2 + TW, DOOR_ZTOP))]


def rect(item):
    name, x, y, yaw, k, _ = item
    w, d, _h = FOOT[name]
    w, d = w * k, d * k
    if abs(yaw) % 180 == 90:
        w, d = d, w
    return (x - w / 2, y - d / 2, x + w / 2, y + d / 2)


def overlap(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def arch_half_width(z, door=None):
    """Half width of the segmental arch opening at height z (straight sides below DOOR.side). door: other door dict (crown_tower_layout.py)."""
    d = door or DOOR
    w2, side, rise = d["w"] / 2, d["side"], d["rise"]
    if z <= side:
        return w2
    R = (w2 * w2 + rise * rise) / (2 * rise)
    zc = side + rise - R
    v = R * R - (z - zc) ** 2
    return math.sqrt(v) if v > 0 else 0.0


def disc_hits_rect(cx, cy, r, rc, quadrant=(1, 1)):
    """Quarter disc around (cx, cy) in quadrant (sx, sy) against a rectangle."""
    x0, y0, x1, y1 = rc
    sx, sy = quadrant
    xs = (max(x0, cx), x1) if sx > 0 else (x0, min(x1, cx))
    ys = (max(y0, cy), y1) if sy > 0 else (y0, min(y1, cy))
    if xs[0] >= xs[1] or ys[0] >= ys[1]:
        return False
    nx = min(max(cx, xs[0]), xs[1])
    ny = min(max(cy, ys[0]), ys[1])
    return math.hypot(nx - cx, ny - cy) < r


def zones():
    """Clear zones: (name, rect). The door leaf opens inward 90 deg about its hinge: a quarter disc, plus the apron."""
    dx, dw = DOOR["x"], DOOR["w"]
    y_in = -D / 2 + TW
    z = {
        "door apron": (dx - dw / 2 - 0.5, y_in, dx + dw / 2 + 0.5, y_in + 8.0),
        "passage, main side": (-W / 2 + TW, PASS["y0"] - 1, -W / 2 + TW + LANDING, PASS["y1"] + 1),
        "passage, wing side": (-W / 2 - LANDING, PASS["y0"] - 1, -W / 2, PASS["y1"] + 1),
    }
    return z


def check(porch=None, wing_hull=None):
    """Plan check. porch / wing_hull override the real definitions (used by --selftest and tests/crown-kit.test.mjs to prove the check bites)."""
    errs = []
    zs = zones()
    hx, y_in = DOOR["hinge_x"], -D / 2 + TW
    # --- door: opening, R15 box and swing
    for z in (11.0,):
        if arch_half_width(z) * 2 < 8.0:
            errs.append(f"door: opening at z = {z} is {arch_half_width(z) * 2:.2f} wide (needs 8)")
    top = DOOR["side"] + DOOR["rise"]
    if top - FLOOR < 11.0:
        errs.append(f"door: clear height {top - FLOOR:.2f} < 11")
    if DOOR["leaf_w"] > DOOR["w"]:
        errs.append("door: leaf wider than the opening")
    # --- passage
    if PASS["y1"] - PASS["y0"] < 8.0:
        errs.append("passage: narrower than 8")
    if FLOOR + PASS["h"] - FLOOR < 11.0:
        errs.append("passage: lower than 11")
    # --- headroom
    wing_beam_bottom = WING["ceil"] - BEAM
    main_beam_bottom = CEIL - BEAM
    if wing_beam_bottom - FLOOR < 11.0:
        errs.append(f"wing: headroom {wing_beam_bottom - FLOOR:.2f} < 11 under the beams")
    if main_beam_bottom - FLOOR < 11.0:
        errs.append(f"main room: headroom {main_beam_bottom - FLOOR:.2f} < 11 under the beams")
    if FLOOR + PASS["h"] > WING["top"]:
        errs.append("passage: lintel above the wing wall top")
    if (porch or PORCH)["beam_z"] - 0.3 < 11.0:
        errs.append("porch: clearance under the low beam < 11")
    # --- furniture
    rooms = {"main": (MAIN_IN, MAIN_ITEMS, main_beam_bottom), "wing": (WING_IN, WING_ITEMS, wing_beam_bottom)}
    for rn, (room, items, beam_bottom) in rooms.items():
        rs = [(it[0], rect(it), FOOT[it[0]][2] * it[4]) for it in items]
        for n, r, h in rs:
            if r[0] < room[0] or r[1] < room[1] or r[2] > room[2] or r[3] > room[3]:
                errs.append(f"{rn}: {n} {tuple(round(v, 2) for v in r)} leaves the room {tuple(round(v, 2) for v in room)}")
            if FLOOR + h > beam_bottom:
                errs.append(f"{rn}: {n} ({FLOOR + h:.1f} high) touches the beams ({beam_bottom:.1f})")
            for zn, zr in zs.items():
                if overlap(r, zr):
                    errs.append(f"{rn}: {n} blocks the {zn}")
            if rn == "main" and disc_hits_rect(hx, y_in, DOOR["leaf_w"], r):
                errs.append(f"main: {n} is hit by the door swing")
        for i in range(len(rs)):
            for j in range(i + 1, len(rs)):
                if overlap(rs[i][1], rs[j][1]):
                    errs.append(f"{rn}: {rs[i][0]} overlaps {rs[j][0]}")
    # --- collision and dressing volumes keep rooms, passage and doorway free (hull AABBs are conservative)
    for fn, fv in free_volumes():
        for cn, cv in colliders(porch, wing_hull):
            if box_overlap(fv, cv):
                errs.append(f"collider '{cn}' {tuple(round(v, 2) for v in cv)} intrudes into the {fn}")
        for dn, dv in dressing(porch):
            if box_overlap(fv, dv):
                errs.append(f"dressing '{dn}' {tuple(round(v, 2) for v in dv)} intrudes into the {fn}")
    # wing roof collider underside must give the R15 headroom (11) wherever it exists
    for cn, cv in colliders(porch, wing_hull):
        if cn == "roof wing" and cv[2] < 11.0:
            errs.append(f"wing roof collider underside {cv[2]:.2f} < 11 (R15 headroom)")
    return errs


def old_porch():
    return dict(PORCH, x0=13.5)


def old_wing_hull():
    """The wing hull of the first version (fixed numbers, wing top 13.6 / pitch 50): eave overhang at z 10.98, reaching x = -15.9 into the passage."""
    cy, hy, ze, zr, x0, x1 = -7.0, 12.2, 10.98, 25.52, -41.3, -15.9
    return [(x0, cy - hy, ze), (x1, cy - hy, ze), (x0, cy + hy, ze), (x1, cy + hy, ze), (x0, cy, zr + 0.5), (x1, cy, zr + 0.5)]


if __name__ == "__main__":
    if "--selftest" in sys.argv:
        bad = 0
        ok = check()
        print(f"positive check: {len(ok)} errors")
        bad += 1 if ok else 0
        for label, kw in (("old porch x0 = 13.5", dict(porch=old_porch())), ("old wing roof hull", dict(wing_hull=old_wing_hull()))):
            e = check(**kw)
            print(f"negative check ({label}): {len(e)} errors")
            for line in e[:3]:
                print("   ", line)
            bad += 0 if e else 1
        print("selftest FAILED" if bad else "selftest OK")
        raise SystemExit(1 if bad else 0)
    if "--check" in sys.argv:
        e = check()
        print("\n".join(e) if e else f"crown townhouse plan OK: door {DOOR['w']} x {DOOR['side'] + DOOR['rise'] - FLOOR:.1f} "
              f"(opening {arch_half_width(11.0) * 2:.2f} wide at z 11), passage {PASS['y1'] - PASS['y0']} x {PASS['h']}, "
              f"wing headroom {WING['ceil'] - BEAM - FLOOR:.1f}, main headroom {CEIL - BEAM - FLOOR:.1f}, "
              f"{len(colliders())} colliders and {len(dressing())} dressing volumes clear of rooms, passage and doorway")
        raise SystemExit(1 if e else 0)
