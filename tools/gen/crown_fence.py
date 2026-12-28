"""Crown fence kit (env-crownfence-*): low and high stone wall, L wall corner, low post-and-rail fence, high plank fence (16 and 8 wide), wooden L corner, simple arched gate and large arched
double gate on an 8 stud segment grid (half the castle cell). Same flat-colour toy style as the Crown castle wall. Plan, collision and composition rules:
crown_fence_layout.py (single source) and docs/CROWN-KIT.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_fence.py -- [--only id,id] [--replace] [--list]
  node tools/assets.mjs prepare <id>              (export GLB with COLOR_0, validate, four renders)
  py -I tools/gen/crown_fence_layout.py --write   (tools/studio/crown_fence_data.luau)

Geometry only from code. Studs, z up, front (outside) = -Y, origin = centre of the occupied segments. Gates: the meshes Leaf1 (and Leaf2) are modules whose pivot is
the hinge foot (as the crown watchtower door: the leaf extends along +X or -X from the hinge axis, outer face to -Y).
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bpy  # noqa: F401
from mathutils import Matrix

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402
from elf_kit_geo import occluder_of  # noqa: E402

import crown_fence_layout as LY  # noqa: E402
from crown_kit_geo import CP, WHITE, S, Tr, V, Y, cbeam, cbox, cbox_y, cpost  # noqa: E402

GEN = "tools/gen/crown_fence.py"
H = LY.HALF
RAIL_IN = 0.15                                   # rails of the newer pieces end just inside the post chamfer, so they cannot poke through the post face
STONES = ("stone light",) * 7 + ("stone",) * 3
RO = Matrix.Rotation(math.pi / 2, 4, "X")        # lathe axis (+z) turned to -Y: studs and handle plates dome outwards, away from the leaf


def gray(rng, a=0.9, b=1.08):
    t = rng.uniform(a, b)
    return (t, t, t)


def wood(rng, a=0.88, b=1.06):
    t = rng.uniform(a, b)
    return (t, t * 0.97, t * 0.93)


def courses(p, x0, x1, y0, y1, z0, z1, rows, rng, c=0.22, target=2.6, axis="x"):
    """Staggered courses of chunky blocks between the planes; the long axis of the blocks is `axis` (x or y). Both faces get the pattern."""
    h = (z1 - z0) / rows
    for r in range(rows):
        za, zb = z0 + r * h, z0 + (r + 1) * h
        a0, a1 = (x0, x1) if axis == "x" else (y0, y1)
        n = max(1, round((a1 - a0) / target)) + (r % 2 if a1 - a0 > 3.5 else 0)
        edges = [a0 + (a1 - a0) * i / n + (rng.uniform(-0.22, 0.22) if 0 < i < n else 0.0) for i in range(n + 1)]
        for a, b in zip(edges, edges[1:]):
            cell = rng.choice(STONES)
            if axis == "x":
                cbox(p, a + 0.04, b - 0.04, y0, y1, za + 0.04, zb - 0.04, cell, c, gray(rng))
            else:
                cbox_y(p, x0, x1, a + 0.04, b - 0.04, za + 0.04, zb - 0.04, cell, c, gray(rng))


def raised(p, x0, x1, y0, y1, z0, z1, rng):
    """Raised end block with a lighter cap stone."""
    cbox(p, x0, x1, y0, y1, z0, z1 - 0.3, rng.choice(STONES), 0.25, gray(rng))
    cbox(p, x0 - 0.08, x1 + 0.08, y0 - 0.08, y1 + 0.08, z1 - 0.3, z1, "stone light", 0.16, gray(rng, 1.0, 1.08))


def pyramid(p, xc, yc, w, d, zb, zt, cell):
    cs = [V((xc - w / 2, yc - d / 2, zb)), V((xc + w / 2, yc - d / 2, zb)), V((xc + w / 2, yc + d / 2, zb)), V((xc - w / 2, yc + d / 2, zb))]
    apex = V((xc, yc, zt))
    for i in range(4):
        a, b = cs[i], cs[(i + 1) % 4]
        mid = (a + b) / 2 - V((xc, yc, zb))
        p.poly([a, b, apex], cell, mid.normalized() + V((0, 0, 0.6)))


def pointed_post(p, xc, yc, w, d, z0, zb, zt, rng, cell="oak"):
    cpost(p, xc, yc, z0, zb, w, d, cell, 0.16, wood(rng))
    pyramid(p, xc, yc, w, d, zb, zt, "oak light")


# ================================================================ stone
def make_wall_low():
    rng = random.Random(3)
    st = CP("stones", seed=3)
    w = LY.WALL_LOW
    t2 = w["t"] / 2
    courses(st, -H, H, -t2, t2, 0.0, w["body"], 2, rng, 0.22, 3.0)
    for sx in (-1, 1):
        a, b = sorted((sx * H, sx * (H - w["end_w"])))
        raised(st, a, b, -t2 - 0.05, t2 + 0.05, w["body"] - 0.9, w["end"], rng)
    return [st], "three boxes: body 2.8 high (two courses) and two raised end blocks to 3.6 (jumpable by every race)"


def make_wall_high():
    rng = random.Random(5)
    st = CP("stones", seed=5)
    w = LY.WALL_HIGH
    t2 = w["t"] / 2
    courses(st, -2 * H, 2 * H, -t2, t2, 0.0, w["body"], 5, rng, 0.3, 5.4)
    for sx in (-1, 1):
        a, b = sorted((sx * 2 * H, sx * (2 * H - w["end_w"])))
        raised(st, a, b, -t2 - 0.05, t2 + 0.05, w["body"] - 0.01, w["end"], rng)
    return [st], "one body box 16 x 4 x 15 (five courses); the raised end blocks to 16.5 are visual only"


def make_corner():
    rng = random.Random(7)
    st = CP("stones", seed=7)
    w = LY.CORNER
    t2 = w["t"] / 2
    y0, y1, x1 = -H - t2, -H + t2, H + t2                                                 # arm A: centreline y = -4, from the -X edge to the outer face x = +6
    courses(st, -2 * H, x1, y0, y1, 0.0, w["body"], 5, rng, 0.3, 5.6)
    courses(st, H - t2, H + t2, y1, 2 * H, 0.0, w["body"], 5, rng, 0.3, 5.0, axis="y")      # arm B: centreline x = +4, up to the +Y edge
    ew, top, z0 = w["end_w"], w["end"], w["body"] - 0.01
    raised(st, -2 * H, -2 * H + ew, y0 - 0.05, y1 + 0.05, z0, top, rng)                    # end of arm A
    raised(st, x1 - ew, x1 + 0.05, y0 - 0.05, y0 + ew, z0, top, rng)                       # outer corner
    raised(st, H - t2 + 0.1, H + t2 - 0.1, 2 * H - ew, 2 * H, z0, top, rng)                # end of arm B
    return [st], "two body boxes 15 high forming an L in a 2 x 2 segment footprint (arm A to the -X edge, arm B to the +Y edge, fourth segment empty); the raised blocks are visual only"


# ================================================================ wood
def make_fence():
    rng = random.Random(11)
    posts, rails = CP("posts", seed=11), CP("rails", seed=12)
    f = LY.FENCE_LOW
    for sx in (-1, 1):
        cpost(posts, sx * f["post_c"], 0.0, 0.0, f["top"], f["post_w"], f["post_d"], "oak", 0.18, wood(rng))
    for z0, z1 in f["rails"]:
        cbox(rails, -H, H, -f["rail_t"] / 2, f["rail_t"] / 2, z0, z1, "plank", 0.16, wood(rng))
    return [posts, rails], "one solid box 8 x 1.2 x 3.6 for the whole segment (separate rails would be climbable); the rails reach to the segment ends"


def board_fence(planks, rails, x0, x1, top, board_t, rail_t, rail_y, rails_z, rng, cell="plank", gap=0.05, over=0.8):
    n = max(1, round((x1 - x0) / 1.05))
    for i in range(n):
        a, b = x0 + (x1 - x0) * i / n, x0 + (x1 - x0) * (i + 1) / n
        cpost(planks, (a + b) / 2, 0.0, 0.0, top, b - a - 2 * gap, board_t, cell, 0.09, wood(rng))
    for z0, z1 in rails_z:
        for sy in (-1, 1):
            ya, yb = sorted((sy * rail_y, sy * (rail_y + rail_t)))
            cbox(rails, x0 - over, x1 + over, ya, yb, z0, z1, "oak", 0.12, wood(rng))


def make_fence_high():
    rng = random.Random(13)
    posts, planks, rails = CP("posts", seed=13), CP("planks", seed=14), CP("rails", seed=15)
    f = LY.FENCE_HIGH
    for sx in (-1, 1):
        pointed_post(posts, sx * f["post_c"], 0.0, f["post_w"], f["post_d"], 0.0, f["post_top"], f["tip"], rng)
    inner = f["post_c"] - f["post_w"] / 2
    board_fence(planks, rails, -inner, inner, f["top"], f["board_t"], f["rail_t"], f["board_t"] / 2 - 0.02, f["rails"], rng)
    return [posts, planks, rails], "one solid box 16 x 1.6 x 15 for the whole two segments; the pointed post tips (to 16.6) are visual only"


def make_fence_high_half():
    rng = random.Random(23)
    posts, planks, rails = CP("posts", seed=23), CP("planks", seed=24), CP("rails", seed=25)
    f, pc = LY.FENCE_HIGH, LY.FENCE_HALF_POST_C
    for sx in (-1, 1):
        pointed_post(posts, sx * pc, 0.0, f["post_w"], f["post_d"], 0.0, f["post_top"], f["tip"], rng)
    inner = pc - f["post_w"] / 2
    board_fence(planks, rails, -inner, inner, f["top"], f["board_t"], f["rail_t"], f["board_t"] / 2 - 0.02, f["rails"], rng, over=RAIL_IN)
    return [posts, planks, rails], "one solid box 8 x 1.6 x 15 for the whole segment; the pointed post tips (to 16.6) are visual only"


def make_fence_corner():
    """Wooden L on the centrelines of the stone corner: arm A y = -4 (to the -X edge), arm B x = +4 (to the +Y edge), outside at -Y / +X."""
    rng = random.Random(29)
    posts, planks, rails = CP("posts", seed=29), CP("planks", seed=30), CP("rails", seed=31)
    f = LY.FENCE_HIGH
    pc, hw = f["post_c"], f["post_w"] / 2
    for x, y in ((-pc, -H), (H, -H), (H, pc)):
        pointed_post(posts, x, y, f["post_w"], f["post_d"], 0.0, f["post_top"], f["tip"], rng)
    arms = ((-pc + hw, H - hw, Matrix.Translation((0.0, -H, 0.0))), (-H + hw, pc - hw, Matrix.Translation((H, 0.0, 0.0)) @ Matrix.Rotation(math.pi / 2, 4, "Z")))
    for x0, x1, m in arms:                                                                 # each arm is built along x and then moved to its centreline
        n = len(planks.co), len(rails.co)
        board_fence(planks, rails, x0, x1, f["top"], f["board_t"], f["rail_t"], f["board_t"] / 2 - 0.02, f["rails"], rng, over=RAIL_IN)
        for p, k in zip((planks, rails), n):
            p.co[k:] = [m @ v for v in p.co[k:]]
    return [posts, planks, rails], ("two solid boxes 1.6 thick and 15 high forming an L in a 2 x 2 segment footprint (arm A to the -X edge, arm B to the +Y edge, fourth segment empty); "
                                    "the pointed post tips (to 16.6) are visual only")


# ================================================================ gates
def arch(gt):
    half = gt["clear"] / 2
    rise = gt["peak"] - gt["side"]
    R = (half * half + rise * rise) / (2 * rise)
    zc = gt["peak"] - R

    def zt(x):
        return gt["side"] if abs(x) >= half else zc + math.sqrt(R * R - x * x)
    return zt


def iron_stud(p, x, y, z):
    p.lathe([(0, 0), (0.22, 0), (0.18, 0.18), (0, 0.22)], 6, "gold dark", WHITE, Tr(x, y, z) @ RO)


def ring_handle(iron, x, z, y):
    iron.lathe([(0, 0), (0.7, 0), (0.7, 0.18), (0, 0.22)], 10, "iron", WHITE, Tr(x, y, z) @ RO)
    for k in range(12):
        a0, a1 = 2 * math.pi * k / 12, 2 * math.pi * (k + 1) / 12
        r = 0.95
        cbeam(iron, V((x + r * math.cos(a0), y - 0.45, z - 0.6 + r * math.sin(a0))), V((x + r * math.cos(a1), y - 0.45, z - 0.6 + r * math.sin(a1))), 0.22, 0.22, "iron", 0.05)


def make_leaf(name, gt, lf, rng, simple):
    """One leaf in the GATE frame (the module pivot moves to the hinge foot afterwards). Arched top follows the common arch of the gate."""
    p = CP(name, seed=40 + len(name) + int(lf["hinge_x"]))
    zt = arch(gt)
    t, run, hx = gt["leaf_t"], lf["run"], lf["hinge_x"]
    x_a, x_b = sorted((hx - run * lf["back"], hx + run * lf["len"]))
    n = max(2, round((x_b - x_a) / 1.0))
    for i in range(n):
        a, b = x_a + (x_b - x_a) * i / n + 0.025, x_a + (x_b - x_a) * (i + 1) / n - 0.025
        m = (a + b) / 2
        tint = wood(rng)
        p.extrude([(a, 0.0), (b, 0.0), (b, zt(b) - 0.02), (m, zt(m) - 0.02), (a, zt(a) - 0.02)], -t / 2, t / 2, "plank", tint)
    ry = (t / 2 - 0.02, t / 2 + 0.3)
    if simple:
        for z0, z1 in ((2.4, 3.6), (8.0, 9.2)):
            for sy in (-1, 1):
                ya, yb = sorted((sy * ry[0], sy * ry[1]))
                cbox(p, x_a, x_b, ya, yb, z0, z1, "oak", 0.1, wood(rng))
        lo, hi = (x_a + 0.6, x_b - 0.6)
        xs = (lo, hi) if run > 0 else (hi, lo)
        for sy in (-1, 1):
            cbeam(p, V((xs[0], sy * (ry[0] + 0.12), 3.0)), V((xs[1], sy * (ry[0] + 0.12), 8.6)), 0.95, 0.24, "oak", 0.07, Y)
        for z in (2.7, 8.3):                                                                       # strap hinges and studs on the outer face
            sa, sb = sorted((hx - run * 0.2, hx + run * 3.6))
            cbox(p, sa, sb, -ry[1] - 0.2, -ry[1] + 0.05, z, z + 0.6, "iron", 0.12)
            iron_stud(p, hx + run * 0.9, -ry[1] - 0.2, z + 0.3)
            iron_stud(p, hx + run * 2.4, -ry[1] - 0.2, z + 0.3)
            iron_stud(p, hx + run * 3.3, -ry[1] - 0.2, z + 0.3)
        ring_handle(p, hx + run * (lf["len"] - 1.35), 5.8, -t / 2)
    else:
        for z0, z1 in ((2.9, 3.9), (9.4, 10.4)):                                                  # wide iron bands on both faces
            for sy in (-1, 1):
                ya, yb = sorted((sy * (t / 2 - 0.02), sy * (t / 2 + 0.22)))
                cbox(p, x_a, x_b, ya, yb, z0, z1, "iron", 0.1)
            for k in range(3):
                iron_stud(p, hx + run * (1.0 + 2.0 * k), -(t / 2 + 0.22), (z0 + z1) / 2 + 0.0)
        for xm in (hx + run * 2.0, hx + run * 4.2):                                               # vertical battens on the inner face
            for z0, z1 in ((0.8, 2.9), (3.9, 9.4)):
                cbox_y(p, xm - 0.25, xm + 0.25, t / 2 - 0.02, t / 2 + 0.28, z0, z1, "oak", 0.08)
        ring_handle(p, run * -1.05, 6.6, -(t / 2))
    return p


def make_gate_generic(simple):
    name = "gate" if simple else "gate-arched"
    gt = LY.GATES[name]
    rng = random.Random(17 if simple else 19)
    posts, panels = CP("posts", seed=17), CP("panels", seed=18)
    p0, p1 = gt["post"]
    pw, pd = p1 - p0, gt["post_d"] * 2
    for sx in (-1, 1):
        pointed_post(posts, sx * (p0 + p1) / 2, 0.0, pw, pd, 0.0, gt["post_top"], gt["tip"], rng)
        if simple:
            a, b = sorted((sx * p1, sx * 2 * H))
            f = LY.FENCE_HIGH
            n = max(1, round((b - a) / 1.15))
            for i in range(n):
                xa, xb = a + (b - a) * i / n, a + (b - a) * (i + 1) / n
                cpost(panels, (xa + xb) / 2, 0.0, 0.0, gt["top"], xb - xa - 0.1, f["board_t"], "plank", 0.09, wood(rng))
            for z0, z1 in f["rails"]:
                for sy in (-1, 1):
                    ya, yb = sorted((sy * 0.28, sy * 0.58))
                    cbox(panels, a, b, ya, yb, z0, z1, "oak", 0.12, wood(rng))
    leaves = [make_leaf(lf["name"], gt, lf, rng, simple) for lf in gt["leaves"]]
    return [posts, panels] + leaves, ("two posts (pointed, visual tips) " + ("and two plank panels " if simple else "") + "as fixed colliders; ONE openable record: closed-leaf collider "
                                      f"{gt['clear']:g} wide, 15 high, no lintel; " + ", ".join(lf["name"] for lf in gt["leaves"]) + " are visual meshes with their pivot at the hinge foot")


def make_gate():
    return make_gate_generic(True)


def make_gate_arched():
    return make_gate_generic(False)


# ================================================================ registry
KIT = {
    "wall-low": (make_wall_low, "Crown low stone wall, one 8 stud segment: two courses of chunky pale grey blocks with two raised end blocks, 3.6 high (jumpable)", ("wall", "stone", "low")),
    "wall-high": (make_wall_high, "Crown high stone wall, two 8 stud segments (16 wide): five courses of big pale grey blocks, 15 high, two raised end blocks", ("wall", "stone", "high")),
    "wall-corner": (make_corner, "Crown stone wall corner, an L of three 8 stud segments in a 2 x 2 footprint (fourth segment empty): the high wall turns from -X to +Y, raised blocks at both arm ends and the outer corner", ("wall", "corner", "stone")),
    "fence": (make_fence, "Crown low wooden fence, one 8 stud segment: two posts and two rails in warm orange-brown wood, 3.6 high (jumpable)", ("fence", "wood", "low")),
    "fence-high": (make_fence_high, "Crown high plank fence, two 8 stud segments (16 wide): vertical boards on two rails between two pointed posts, 15 high", ("fence", "wood", "plank", "high")),
    "gate": (make_gate, "Crown simple fence gate, two 8 stud segments (16 wide): arched plank leaf with rails, diagonal brace, iron hinge straps and ring handle between two pointed posts, 8 stud opening, closed 15 high", ("gate", "wood", "openable")),
    "gate-arched": (make_gate_arched, "Crown large arched double gate, two 8 stud segments (16 wide): two plank leaves with iron bands under one common arch between two pointed posts, 12 stud opening, closed 15 high", ("gate", "wood", "openable")),
    "fence-high-half": (make_fence_high_half, "Crown high plank fence, one 8 stud segment (half of the 16 wide piece): vertical boards on two rails between two pointed posts, 15 high", ("fence", "wood", "plank", "high")),
    "fence-corner": (make_fence_corner, "Crown wooden fence corner, an L of three 8 stud segments in a 2 x 2 footprint (fourth segment empty): the high plank fence turns from -X to +Y between three pointed posts, 15 high, interchangeable with the stone corner", ("fence", "corner", "wood", "plank", "high")),
}


def pivot_text(name):
    base = "centre of the bounding rectangle of the occupied 8 stud segments, ground z = 0; outside at -Y (glTF +Z)"
    if name in LY.GATES:
        return base + "; the leaf meshes Leaf1" + (" and Leaf2" if name == "gate-arched" else "") + " are modules with their own pivot at the hinge foot"
    return base


def build(name, replace):
    fn, desc, _tags = KIT[name]
    aid = LY.PREFIX + name
    parts, note = fn()
    parts = [p for p in parts if p.faces]
    for p in parts:
        if p.tris() > 3000:
            raise SystemExit(f"{aid}: mesh {p.name} has {p.tris()} triangles (> 3000), split it")
    b = L.Build(aid, aid.replace("env-", "").replace("-", " ").title(), max_tris=3000 * len(parts), xy_tol=100.0,
                props={"eldoria_world": "crown", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "crown fence", "eldoria_waive": "min Z"})
    occ = occluder_of(parts)
    mod = LY.modules()[name]
    hinge = {lf["name"]: (lf["hinge_x"] * S, 0.0, 0.0) for lf in mod["openable"]["leaves"]} if mod["openable"] else {}
    for p in parts:
        b.module(p.name, [p.emit(b.a, occ)], hinge.get(p.name, (0, 0, 0)), (1, 1, 1), "glow" if p.glow else "wall")
    for bx in mod["boxes"]:
        b.col_box(bx.name, [v * S for v in bx.size], [v * S for v in bx.c], parts[0].name)
    extra = dict(description=desc + ".", generator=GEN, pivot=pivot_text(name), max_triangles=3000,
                 notes="Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Grid, collision and composition rules: docs/CROWN-KIT.md (Fences and walls), tools/studio/crown_fence_data.luau.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{aid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["textures"] = None
    spec["colour"] = {
        "method": "flat palette colour per face cell name in tools/gen/crown_kit_geo.py (PAL); vertex colour attribute Col = sRGB(colour x simple AO x tint), exported as COLOR_0",
        "material": "Crown | flat colour (white, no texture)", "glowMeshes": [], "palette": sorted({f[1] for p in parts for f in p.faces if f[1]}),
        "studioStatus": "not uploaded; vertex colours were confirmed in Studio for the sibling townhouse kit only (MeshPart.Color must be white)",
    }
    spec["exportVertexColor"] = True
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; the design sheet was used as private style reference only, nothing copied, traced or embedded)"
    spec["collision"]["note"] = note
    spec["group"] = "castle"
    spec["collisionData"] = "tools/studio/crown_fence_data.luau (generated by tools/gen/crown_fence_layout.py)"
    spec["grid"] = {"cellStuds": LY.SEG, "cells": [list(c) for c in mod["cells"]], "yaw": "multiples of 90 degrees"}
    if mod["openable"]:
        op = mod["openable"]
        spec["openable"] = {"record": "exactly one", "clearWidthStuds": op["collider"].size[0], "closedTopStuds": op["collider"].aabb()[5],
                            "leaves": [dict(name=lf["name"], hingeX=lf["hinge_x"], runsX=lf["run"], hingeSign=lf["sign"], length=lf["len"], back=lf["back"]) for lf in op["leaves"]],
                            "pivot": "each Leaf module pivots at the hinge foot", "doc": "docs/OPENABLES.md"}
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], [(p.name, p.tris()) for p in parts]


def sidecar(name):
    """Create the catalog sidecar; an existing one only gets the current summary, the rest is edited by hand."""
    aid = LY.PREFIX + name
    path = L.REPO / "assets/catalog/models" / f"{aid}.json"
    if path.exists():
        data = json.loads(path.read_text(encoding="utf-8"))
        data["summary"] = KIT[name][1] + "."
        path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        return
    data = {"id": aid, "summary": KIT[name][1] + ".", "category": "structure", "realms": ["human"], "tags": sorted({"crown", "fence", "kit", "modular", *KIT[name][2]}), "ids": [],
            "notes": f"Pivot: {pivot_text(name)}. Grid, collision data and composition rules: docs/CROWN-KIT.md (Fences and walls), tools/studio/crown_fence_data.luau. "
                     "Not uploaded, not placed, not tested in Studio."}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(LY.PREFIX + n for n in KIT))
        return
    names = [n.replace(LY.PREFIX, "") for n in argv[argv.index("--only") + 1].split(",")] if "--only" in argv else list(KIT)
    failed = []
    for n in names:
        try:
            dims, per = build(n, "--replace" in argv)
        except SystemExit as e:
            failed.append(f"{n}: {e}")
            continue
        sidecar(n)
        print("KIT", n, sum(t for _, t in per), dims, per)
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
