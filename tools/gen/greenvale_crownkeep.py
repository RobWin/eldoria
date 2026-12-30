"""Greenvale Crownkeep castle kit (builders + driver).

  blender --background --factory-startup --disable-autoexec --python tools/gen/greenvale_crownkeep.py -- \
      [--only env-greenvale-crownkeep-keep,...] [--replace] [--no-previews]

Own ids only (prefix env-greenvale-crownkeep-); any other id in --only is refused, and an existing .blend
is only rebuilt with --replace (gv_lib.finalize). Builds on gv_lib/common read-only. All dimensions are
authored in metres on the 16-stud (4.48 m) grid, front = -Y, ROOT = grid-cell corner; gv_lib scales to studs.

Assembled castle (cells of 16 studs, 7 x 7, see docs/GREENVALE-CROWNKEEP-KIT.md):
  corner towers 2x2 at the four corners (stubs run along the walls), gatehouse 3x2 at x[2,5) y[0,2),
  straight walls 3x1 between the towers (west, east, back), keep 3x3 at x[2,5) y[3,6), courtyard row y[2,3).
"""
import json
import math
import random
import sys

sys.dont_write_bytecode = True
from pathlib import Path  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import common as C  # noqa: E402
import gv_lib  # noqa: E402
from gv_lib import Build, G, MOD, REPO, bx  # noqa: E402

PREFIX = "env-greenvale-crownkeep-"
WALK = 7.0            # wall-walk height (m); deliberately NOT ENV-009's 4.48 m, see the kit doc
DISTANT_MAX_TRIS = 1700   # raised from 1200 after measuring: trim-sheet face cutting added ~680 tris (first distant version: 924 flat -> 1604 trimmed; later variant with tower b and breach: 1630 trimmed, flat not re-measured)


# ---------------------------------------------------------------- helpers
def mats_for(*keys):
    """Palette materials. `barn_red` (banner cloth) uses the `roof red` trim cell (no dedicated red-cloth cell exists
    and the sheet is shared); the tile relief is ~0.9 m of cloth, so it reads as a red banner."""
    return [G("roof_red") if k == "barn_red" else G(k) for k in keys]


def place(parts, rot_deg=0.0, pivot=(0, 0, 0), target=(0, 0, 0)):
    """Rotate parts about Z around `pivot`, then move the pivot to `target` (baked into the meshes)."""
    m = Matrix.Translation(target) @ Matrix.Rotation(math.radians(rot_deg), 4, "Z") @ Matrix.Translation(-Vector(pivot))
    for o in parts:
        o.data.transform(m)
        o.data.update()


def crenels(a, p0, p1, z, st, rng, thick=0.5, pitch=2.0, h=0.95, low=0.8, damage=0.3, tag="c"):
    """Parapet bar plus merlons along p0->p1 (points are the centre line, z = walk height)."""
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    L = d.length
    ang = math.degrees(math.atan2(d.y, d.x))
    mid = (p0 + p1) / 2
    bx(a, f"{tag} parapet", (L, thick, low), st, loc=(mid.x, mid.y, z + low / 2), rot=(0, 0, ang))
    n = max(1, int(L / pitch))
    step = L / n
    u = d.normalized()
    for i in range(n):
        c = p0 + u * (step * (i + 0.5))
        r = rng.random()
        if r < damage * 0.4:
            continue
        hh = h if r > damage else rng.uniform(0.2, 0.55)
        w = step * rng.uniform(0.42, 0.55)
        bx(a, f"{tag} merlon {i}", (w, thick, hh), st, loc=(c.x, c.y, z + low + hh / 2), rot=(0, 0, ang + rng.uniform(-1.5, 1.5)))


def hoarding(a, x0, x1, y_out, z, oak, oakd, tag="h"):
    """Timber gallery (hoarding) hung over the outer face (-Y side) of a wall between x0 and x1."""
    L, xc = x1 - x0, (x0 + x1) / 2
    bx(a, f"{tag} floor", (L, 1.0, 0.16), oakd, loc=(xc, y_out - 0.5, z))
    bx(a, f"{tag} boards", (L, 0.12, 1.35), oak, loc=(xc, y_out - 1.0, z + 0.75))
    n = max(2, int(L / 1.5))
    for i in range(n + 1):
        x = x0 + L * i / n
        bx(a, f"{tag} post {i}", (0.14, 0.14, 1.45), oakd, loc=(x, y_out - 1.0, z + 0.78))
        C.beam(a, f"{tag} brace {i}", (x, y_out - 0.05, z - 0.9), (x, y_out - 0.95, z - 0.08), 0.13, 0.13, oakd, bevel=0)
    C.slab(a, f"{tag} roof", [(y_out + 0.15, z + 1.95), (y_out - 1.2, z + 1.4), (y_out - 1.2, z + 1.25), (y_out + 0.15, z + 1.8)], L + 0.3, oakd, loc=(xc, 0, 0), axis="X")


def wall_run(a, xa, xb, yc, rng, m, tag="w", damage=0.3):
    """Wall along +X from xa to xb, centre line y=yc, outer face -Y, walk at WALK."""
    st, dk, moss, leaf = m
    L, xc = xb - xa, (xa + xb) / 2
    prof = [(yc - 1.55, 0), (yc + 1.55, 0), (yc + 1.0, 1.4), (yc + 1.0, WALK), (yc - 1.0, WALK), (yc - 1.0, 1.4)]
    C.slab(a, f"{tag} body", prof, L, st, loc=(xc, 0, 0), axis="X", bevel=0.03)
    bx(a, f"{tag} plinth course", (L, 0.2, 0.2), dk, loc=(xc, yc - 1.05, 1.4))
    bx(a, f"{tag} coping", (L, 0.7, 0.2), dk, loc=(xc, yc - 0.65, WALK))
    crenels(a, (xa, yc - 0.75, WALK), (xb, yc - 0.75, WALK), WALK, st, rng, damage=damage, tag=tag)
    bx(a, f"{tag} inner curb", (L, 0.3, 0.45), st, loc=(xc, yc + 0.85, WALK + 0.22))
    for k, xs in enumerate([xa + 1.5 + i * 3.1 for i in range(int((L - 2.0) / 3.1) + 1)]):
        if xs > xb - 0.5:
            break
        bx(a, f"{tag} slit frame {k}", (0.36, 0.1, 1.15), dk, loc=(xs, yc - 1.02, 4.3))
        bx(a, f"{tag} slit {k}", (0.14, 0.12, 0.85), dk, loc=(xs, yc - 1.06, 4.3))
    for k in range(int(L * 1.2)):
        u = rng.uniform(xa + 0.4, xb - 0.4)
        bx(a, f"{tag} mottle {k}", (rng.uniform(0.45, 0.9), 0.07, rng.uniform(0.25, 0.4)), dk,
           loc=(u, yc - 1.03, rng.uniform(1.8, 6.4)))
    for k in range(int(L / 3) + 1):
        C.foliage(a, f"{tag} moss {k}", rng.uniform(0.35, 0.55), moss, loc=(rng.uniform(xa + 0.5, xb - 0.5), yc - 1.5, 0.22),
                  seed=rng.randrange(10000), lobes=2, detail=0, squash=0.45, jag=0.2)
    for k in range(2):
        C.foliage(a, f"{tag} ivy {k}", 0.5, leaf, loc=(rng.uniform(xa + 1, xb - 1), yc - 1.1, rng.uniform(2.2, 4.8)),
                  seed=rng.randrange(10000), lobes=2, detail=0, squash=0.55, jag=0.18)


def banner_pole(a, x, y, z0, height, cloth, iron, side=1.0):
    C.cylinder(a, "pole", 0.06, height, iron, loc=(x, y, z0 + height / 2), sides=6, bevel=0)
    bx(a, "crossbar", (1.1, 0.07, 0.07), iron, loc=(x + 0.4 * side, y, z0 + height - 0.35))
    C.banner(a, "banner", 0.9, 1.7, cloth, loc=(x + 0.4 * side, y - 0.04, z0 + height - 0.4), tail="swallow", columns=4)
    C.cylinder(a, "finial", 0.1, 0.22, iron, loc=(x, y, z0 + height + 0.1), sides=6, bevel=0, radius_top=0.0)


def finish(b, name, parts, cells, note):
    b.module(name, parts, (0, 0, 0), cells, "structure", note)


def extra(desc, cap, pivot, notes, gen):
    return {"description": desc, "max_triangles": cap, "pivot": pivot, "notes": notes,
            "generator": f"tools/gen/greenvale_crownkeep.py ({gen})"}


def new(asset_id, name, cap, poi):
    return Build(asset_id, name, max_tris=cap, xy_tol=100.0,
                 props={"eldoria_poi": "Crownkeep", "eldoria_part": poi, "eldoria_ground_embed": 0.15,
                        "eldoria_origin_note": "ROOT = forward-most lower corner of the module grid footprint (not bbox centre); "
                                               "eldoria_xy_tol waives the centre rule for modular landmark pieces"})


# ================================================================== wall-straight (3 x 1 cells, 13.44 m)
def build_wall():
    b = new(PREFIX + "wall-straight", "Greenvale Crownkeep Wall", 3000, "wall-straight")
    a = b.a
    L = 3 * MOD
    rng = random.Random(7101)
    m = mats_for("stone", "stone_dark", "moss", "leaf")
    mk = b.new_parts()
    oak, oakd = mats_for("oak", "oak_dark")
    wall_run(a, 0.0, L, MOD / 2, rng, m, damage=0.35)
    hoarding(a, 4.6, 9.4, MOD / 2 - 1.0, WALK - 0.1, oak, oakd, tag="hoarding")
    # a slumped, mossy breach shoulder: rubble at the foot of the outer face
    for i in range(4):
        s = rng.uniform(0.4, 0.8)
        C.rock(a, f"rubble {i}", (s * 1.3, s, s * 0.7), m[i % 2], loc=(rng.uniform(7.5, 10.5), 0.35 + rng.uniform(0, 0.3), s * 0.25),
               rot=(0, 0, rng.uniform(0, 360)), seed=7110 + i, detail=0, jag=0.25)
    finish(b, "wall-straight", b.parts_since(mk), (3, 1, 2), "curtain wall, walk at 7.0 m, outer face -Y, merlons with gaps and stumps, timber hoarding over the outer face, arrow slits, moss/ivy; ends are plain cuts for chaining")
    y = MOD / 2
    b.col_box("wall body", (L, 2.0, WALK), (L / 2, y, WALK / 2), "wall-straight")
    b.col_box("outer parapet", (L, 0.5, 1.0), (L / 2, y - 0.75, WALK + 0.5), "wall-straight")
    b.col_hull("batter", [(x, y + dy, z) for x in (0, L) for dy, z in ((-1.55, 0), (1.55, 0), (1.0, 1.4), (-1.0, 1.4))], "wall-straight")
    return b, extra("Crownkeep straight curtain wall, 3 grid cells long, walk at 7.0 m with crenellations, weathered.", 3000,
                    "ROOT = grid-cell corner; MOD pivot = cell min corner; wall runs +X, outer face -Y; rotate 90/180/270 deg about Z in Studio (never mirror)",
                    "Chain along +X (13.44 m = 48 studs per piece). Walk height is NOT compatible with ENV-009 (4.48 m).", "build_wall")


# ================================================================== corner tower (2 x 2 cells)
def ring(cx, cy, r, n, rot, jit):
    return [(cx + r * jit[i] * math.cos(math.radians(rot) + 2 * math.pi * i / n),
             cy + r * jit[i] * math.sin(math.radians(rot) + 2 * math.pi * i / n)) for i in range(n)]


def build_tower(variant="a"):
    sfx = "" if variant == "a" else "-" + variant
    b = new(PREFIX + "corner-tower" + sfx, "Greenvale Crownkeep Corner Tower" + sfx.replace("-", " "), 3000, "corner-tower" + sfx)
    a = b.a
    rng = random.Random(7201 if variant == "a" else 7251)
    st, dk, moss, leaf, roof, cloth, iron = mats_for("stone", "stone_dark", "moss", "leaf", "roof_red", "barn_red", "iron")
    oak, oakd = mats_for("oak", "oak_dark")
    cx = cy = MOD
    n = 11
    jit = [1 + rng.uniform(-0.035, 0.035) for _ in range(n)]
    mk = b.new_parts()
    drum = [(0.0, 4.15), (2.0, 3.55), (2.4, 3.5), (8.0, 3.4), (8.55, 3.95), (9.4, 3.95)]
    C.loft(a, "drum", [(z, ring(cx, cy, r, n, 8, jit)) for z, r in drum], st, bevel=0)
    for z, r in ((2.2, 3.56), (8.4, 3.62)):
        C.loft(a, f"band {z}", [(z - 0.1, ring(cx, cy, r + 0.07, n, 8, jit)), (z + 0.1, ring(cx, cy, r + 0.07, n, 8, jit))], dk, bevel=0)
    for i in range(n):
        t = 8 + 360 * i / n
        bx(a, f"corbel {i}", (0.5, 0.55, 0.7), dk, loc=(cx + 3.7 * math.cos(math.radians(t)), cy + 3.7 * math.sin(math.radians(t)), 8.15), rot=(0, 0, t))
    for k, (t, z) in enumerate(((20, 4.4), (110, 6.4), (200, 4.6), (290, 6.6), (160, 7.4), (250, 2.9))):
        r = 3.5 - 0.1 * (z / 9)
        bx(a, f"slit {k}", (0.14, 0.2, 0.95), dk, loc=(cx + r * math.cos(math.radians(t)), cy + r * math.sin(math.radians(t)), z), rot=(0, 0, t))
    bx(a, "door", (0.2, 1.1, 1.9), dk, loc=(cx + 3.38 * math.cos(math.radians(45)), cy + 3.38 * math.sin(math.radians(45)), 1.15), rot=(0, 0, 45))
    if variant == "a":
        # roof: slightly leaning, flared eaves, stepped courses
        zs = [(9.3, 4.4), (9.9, 4.1), (11.2, 3.3), (12.6, 2.35), (13.9, 1.4), (14.9, 0.65), (15.4, 0.25)]
        secs = []
        for z, r in zs:
            t = (z - 9.3) / 6.0
            secs.append((z, ring(cx + 0.22 * t, cy + 0.1 * t, r, n, 8, [1 + (j - 1) * 0.5 for j in jit])))
        secs.append((15.7, [(cx + 0.26, cy + 0.12)]))
        C.loft(a, "roof", secs, roof, bevel=0)
        banner_pole(a, cx + 0.26, cy + 0.12, 15.6, 1.8, cloth, iron)
    else:
        # variant b: roofless, partly collapsed crenellated top with timber hoardings and an oak flag pole
        for i in range(14):
            t = 360 * i / 14 + 5
            if i in (3, 4, 5):
                continue
            hh = 0.9 if i not in (6, 2) else rng.uniform(0.25, 0.5)
            bx(a, f"merlon {i}", (0.85, 0.5, hh), st, loc=(cx + 3.78 * math.cos(math.radians(t)), cy + 3.78 * math.sin(math.radians(t)), 9.4 + hh / 2), rot=(0, 0, t + 90))
        for k, t in enumerate((200, 280)):
            px, py = cx + 4.35 * math.cos(math.radians(t)), cy + 4.35 * math.sin(math.radians(t))
            bx(a, f"gallery floor {k}", (2.2, 0.9, 0.16), oakd, loc=(px, py, 9.25), rot=(0, 0, t + 90))
            tx_, ty_ = -math.sin(math.radians(t)), math.cos(math.radians(t))
            for sgn in (-0.8, 0.8):
                C.beam(a, f"gallery brace {k}{sgn}", (cx + 3.9 * math.cos(math.radians(t)) + sgn * tx_, cy + 3.9 * math.sin(math.radians(t)) + sgn * ty_, 8.5),
                       (cx + 4.7 * math.cos(math.radians(t)) + sgn * tx_, cy + 4.7 * math.sin(math.radians(t)) + sgn * ty_, 9.2), 0.13, 0.13, oakd, bevel=0)
            bx(a, f"gallery boards {k}", (2.2, 0.1, 1.3), oak, loc=(cx + 4.8 * math.cos(math.radians(t)), cy + 4.8 * math.sin(math.radians(t)), 10.0), rot=(0, 0, t + 90))
        for k in range(5):
            C.rock(a, f"fallen stone {k}", (0.5, 0.45, 0.35), st if k % 2 else dk, loc=(cx + 4.3 * math.cos(math.radians(130 + k * 14)), cy + 4.3 * math.sin(math.radians(130 + k * 14)), 0.2),
                   rot=(0, 0, rng.uniform(0, 360)), seed=7260 + k, detail=0, jag=0.25)
        banner_pole(a, cx - 1.0, cy + 0.6, 9.4, 3.6, cloth, oakd)
    # wall stubs (+X: front wall, outer -Y; +Y: west wall, outer -X)
    wm = (st, dk, moss, moss)
    wall_run(a, cx, 2 * MOD, MOD / 2, rng, wm, tag="stubx", damage=0.25)
    sm = b.new_parts()
    wall_run(a, 0.0, cx, MOD / 2, rng, wm, tag="stuby", damage=0.25)
    sp = [o for o in b.parts_since(sm) if o.name.startswith(a.name) and "stuby" in o.name]
    place(sp, -90.0, (0, 0, 0), (0, 2 * MOD, 0))
    for k in range(4):
        C.foliage(a, f"moss base {k}", 0.5, moss, loc=(cx + 3.9 * math.cos(math.radians(60 + k * 80)), cy + 3.9 * math.sin(math.radians(60 + k * 80)), 0.22),
                  seed=7210 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    finish(b, "corner-tower" + sfx, b.parts_since(mk), (2, 2, 3),
           ("round (11-sided, uneven) corner tower with machicolation corbels, leaning conical roof, banner pole; wall stubs toward +X and +Y" if variant == "a" else
            "round corner tower, roofless with a partly collapsed parapet, timber galleries, fallen stones and an oak flag pole; wall stubs toward +X and +Y"))
    b.col_hull("drum", [(cx + r * math.cos(2 * math.pi * i / 12), cy + r * math.sin(2 * math.pi * i / 12), z) for r, z in ((4.0, 0), (3.5, 2.0), (3.5, 9.4)) for i in range(12)], "corner-tower" + sfx)
    b.col_box("stub x", (MOD, 2.0, WALK), (cx + MOD / 2, MOD / 2, WALK / 2), "corner-tower" + sfx)
    b.col_box("stub y", (2.0, MOD, WALK), (MOD / 2, cy + MOD / 2, WALK / 2), "corner-tower" + sfx)
    desc = "Crownkeep corner tower with two wall stubs and a leaning conical roof." if variant == "a" else \
        "Crownkeep corner tower variant b: roofless, partly collapsed crenellated top with timber hoardings, for asymmetric corners."
    return b, extra(desc, 3000,
                    "ROOT = 2x2 block corner (SW corner of the castle); tower centre at (4.48, 4.48) m; stubs toward +X and +Y; rotate 90 deg steps about Z for the other corners (never mirror)",
                    "Roof is leaning/uneven on purpose (variant a); variant b has a broken parapet and timber galleries; no interior; door faces the courtyard diagonal.", f"build_tower({variant!r})")


# ================================================================== wall with a breach (3 x 1 cells)
def build_wall_breach():
    b = new(PREFIX + "wall-breach", "Greenvale Crownkeep Wall Breach", 3000, "wall-breach")
    a = b.a
    L, yc = 3 * MOD, MOD / 2
    rng = random.Random(7151)
    m = mats_for("stone", "stone_dark", "moss", "leaf")
    st, dk, moss, leaf = m
    oak, = mats_for("oak")
    mk = b.new_parts()
    wall_run(a, 0.0, 4.0, yc, rng, m, tag="left", damage=0.3)
    wall_run(a, 9.4, L, yc, rng, m, tag="right", damage=0.3)
    heights = []
    x = 4.0
    k = 0
    while x < 9.4 - 0.3:
        w = min(rng.uniform(0.7, 1.2), 9.4 - x)
        t = abs((x + w / 2) - 6.7) / 2.7
        h = max(1.0, min(WALK - 0.4, 1.1 + 4.9 * t * t + rng.uniform(-0.3, 0.4)))
        z1 = min(1.4, h * 0.7)     # batter break stays below the broken top (h can be < 1.4 m)
        prof = [(yc - 1.55, 0), (yc + 1.55, 0), (yc + 1.0, z1), (yc + 1.0, h), (yc - 1.0, h), (yc - 1.0, z1)]
        C.slab(a, f"breach course {k}", prof, w, st if k % 2 else dk, loc=(x + w / 2, 0, 0), axis="X", bevel=0.03)
        C.foliage(a, f"breach moss {k}", rng.uniform(0.3, 0.5), moss, loc=(x + w / 2, yc + rng.uniform(-0.5, 0.5), h + 0.05), seed=7160 + k, lobes=2, detail=0, squash=0.4, jag=0.2)
        heights.append((x, w, h))
        x += w
        k += 1
    for i in range(11):
        s_ = rng.uniform(0.45, 1.0)
        side = -1 if i % 3 else 1
        C.rock(a, f"rubble {i}", (s_ * 1.4, s_, s_ * 0.75), st if i % 2 else dk, loc=(rng.uniform(4.6, 9.0), yc + side * rng.uniform(1.6, 2.2), s_ * 0.28),
               rot=(0, 0, rng.uniform(0, 360)), seed=7170 + i, detail=0, jag=0.25)
    C.beam(a, "shore a", (6.2, yc - 2.3, 0.2), (6.0, yc - 1.0, 3.4), 0.2, 0.2, oak, bevel=0)
    C.beam(a, "shore b", (8.3, yc - 2.2, 0.2), (8.5, yc - 1.0, 2.9), 0.2, 0.2, oak, bevel=0)
    finish(b, "wall-breach", b.parts_since(mk), (3, 1, 2), "curtain wall with a collapsed central section (stepped broken courses, rubble both sides, timber shores); ends match wall-straight")
    b.col_box("left wall", (4.0, 2.0, WALK), (2.0, yc, WALK / 2), "wall-breach")
    b.col_box("right wall", (L - 9.4, 2.0, WALK), ((9.4 + L) / 2, yc, WALK / 2), "wall-breach")
    for x0, w, h in heights:
        b.col_box(f"breach {x0:.1f}", (w, 2.0, h), (x0 + w / 2, yc, h / 2), "wall-breach")
    return b, extra("Crownkeep wall with a collapsed section, 3 grid cells long, ends compatible with wall-straight.", 3000,
                    "ROOT = grid-cell corner; MOD pivot = cell min corner; wall runs +X, outer face -Y; rotate in 90-degree steps, never mirror",
                    "Collision follows the stepped broken courses (lowest about 1.0-1.5 m, 3.6-5.4 studs, so a climbable gap is intended); rubble has no separate proxy; passability is untested in Studio.", "build_wall_breach")


# ================================================================== keep (3 x 3 cells)
def build_keep():
    b = new(PREFIX + "keep", "Greenvale Crownkeep Keep", 3000, "keep")
    a = b.a
    rng = random.Random(7301)
    st, dk, moss, roof, cloth, iron = mats_for("stone", "stone_dark", "moss", "roof_red", "barn_red", "iron")
    pl, = mats_for("plaster")      # whitewashed forebuilding and stair-head (colour accent)
    c = 1.5 * MOD
    mk = b.new_parts()

    def sq(h, ox=0.0, oy=0.0):
        js = [(rng.uniform(-0.06, 0.06), rng.uniform(-0.06, 0.06)) for _ in range(4)]
        return [(c + ox + sx * h + jx, c + oy + sy * h + jy) for (sx, sy), (jx, jy) in zip(((-1, -1), (1, -1), (1, 1), (-1, 1)), js)]
    secs = [(0.0, sq(6.6)), (2.0, sq(5.5)), (11.0, sq(5.2)), (11.5, sq(5.65)), (12.2, sq(5.65))]
    C.loft(a, "shaft", secs, st, bevel=0.03)
    # deck parapet ring
    h = 5.4
    pts = [(c - h, c - h), (c + h, c - h), (c + h, c + h), (c - h, c + h)]
    for i in range(4):
        crenels(a, (*pts[i], 12.2), (*pts[(i + 1) % 4], 12.2), 12.2, st, rng, thick=0.55, pitch=2.1, h=1.0, low=0.8, damage=0.3, tag=f"deck{i}")
    # corner turrets of unequal height, NE with hip roof
    tops = {(-1, -1): 14.0, (1, -1): 13.6, (-1, 1): 14.1, (1, 1): 14.7}
    for (sx, sy), top in tops.items():
        x, y = c + sx * 4.4, c + sy * 4.4
        bx(a, f"turret {sx}{sy}", (2.7, 2.7, top - 11.6), st, loc=(x, y, 11.6 + (top - 11.6) / 2), bevel=0.03)
        bx(a, f"turret collar {sx}{sy}", (3.0, 3.0, 0.3), dk, loc=(x, y, top - 0.15))
        if (sx, sy) == (1, 1):
            C.roof(a, "turret roof", 3.0, 3.0, 2.4, roof, loc=(x, y, top), kind="hip", overhang=0.25)
            C.cylinder(a, "turret finial", 0.07, 0.6, iron, loc=(x, y, top + 2.6), sides=6, bevel=0)
        else:
            for k in range(8):
                if rng.random() < 0.2:
                    continue
                t = k * 45 + 22
                bx(a, f"tmerlon {sx}{sy}{k}", (0.55, 0.45, 0.7), st, loc=(x + 1.2 * math.cos(math.radians(t)) * 1.05, y + 1.2 * math.sin(math.radians(t)) * 1.05, top + 0.35), rot=(0, 0, t))
    banner_pole(a, c - 4.4, c - 4.4, 14.0, 2.8, cloth, iron)
    # stair-head gabled roof, off-centre
    bx(a, "stairhead", (4.6, 3.6, 2.0), pl, loc=(c - 1.2, c + 1.8, 13.2), bevel=0.03)
    C.roof(a, "stairhead roof", 4.6, 3.6, 1.7, roof, loc=(c - 1.2, c + 1.8, 14.2), overhang=0.3, courses=3)
    bx(a, "chimney", (0.8, 0.8, 2.2), st, loc=(c + 1.6, c + 2.6, 14.0))
    # forebuilding on the front (-Y), off-centre, lean-to roof
    fx, fw, fd, fh = c - 1.3, 4.2, 1.6, 5.2
    ya = c - 5.2 - fd / 2 + 0.3
    bx(a, "forebuilding", (fw, fd, fh), pl, loc=(fx, ya, fh / 2), bevel=0.03)
    C.slab(a, "forebuilding roof", [(ya - fd / 2 - 0.15, fh - 0.1), (ya + fd / 2 + 0.2, fh + 0.9), (ya + fd / 2 + 0.2, fh + 0.7), (ya - fd / 2 - 0.15, fh - 0.3)], fw + 0.5, roof, loc=(fx, 0, 0), axis="X")
    C.arch(a, "door arch", 1.3, 2.3, 0.25, 0.3, dk, loc=(fx, ya - fd / 2 - 0.02, 0.0))
    for s in (-1, 1):
        bx(a, f"fore step {s}", (1.6, 0.6, 0.25), dk, loc=(fx + s * 0.1, ya - fd / 2 - 0.4, 0.12))
    # windows and slits on all faces; one large arched window east
    for k in range(10):
        t = rng.choice((0, 1, 2, 3))
        z = rng.choice((5.0, 8.2, 9.8))
        u = rng.uniform(-3.6, 3.6)
        if t == 0 and abs(u - (fx - c)) < 2.8 and z < 6:
            continue
        loc = {0: (c + u, c - 5.2 - 0.05, z), 1: (c + 5.2 + 0.05, c + u, z), 2: (c + u, c + 5.2 + 0.05, z), 3: (c - 5.2 - 0.05, c + u, z)}[t]
        size = (0.4, 0.14, 1.2) if t in (0, 2) else (0.14, 0.4, 1.2)
        bx(a, f"slit {k}", size, dk, loc=loc)
    C.arch(a, "great window", 1.4, 2.6, 0.2, 0.35, dk, loc=(c + 5.25, c - 1.0, 7.0), rot=(0, 0, 90), segments=8)
    for k in range(22):
        t = rng.choice((0, 1, 2, 3))
        u = rng.uniform(-4.5, 4.5)
        z = rng.uniform(2.6, 10.6)
        sz = (rng.uniform(0.5, 1.0), 0.07, rng.uniform(0.25, 0.45))
        loc = {0: (c + u, c - 5.25, z), 2: (c + u, c + 5.25, z), 1: (c + 5.25, c + u, z), 3: (c - 5.25, c + u, z)}[t]
        bx(a, f"mottle {k}", sz if t in (0, 2) else (sz[1], sz[0], sz[2]), dk, loc=loc)
    for k in range(7):
        C.foliage(a, f"moss {k}", rng.uniform(0.45, 0.8), moss, loc=(c + rng.uniform(-6, 6), c + rng.choice((-5.9, 5.9)) if k % 2 else c + rng.choice((-1, 1)) * 5.9, 0.28),
                  seed=7330 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    finish(b, "keep", b.parts_since(mk), (3, 3, 4),
           "square keep, battered plinth, uneven corbelled deck, four turrets of unequal height (one hip-roofed), off-centre stair-head, forebuilding")
    b.col_hull("plinth+shaft", [(c + sx * r, c + sy * r, z) for r, z in ((6.6, 0), (5.5, 2.0), (5.2, 11.0), (5.65, 12.2)) for sx in (-1, 1) for sy in (-1, 1)], "keep")
    b.col_box("fore", (fw, fd, fh), (fx, ya, fh / 2), "keep")
    for (sx, sy), top in tops.items():
        b.col_box(f"turret {sx}{sy}", (2.7, 2.7, top - 12.2), (c + sx * 4.4, c + sy * 4.4, 12.2 + (top - 12.2) / 2), "keep")
    return b, extra("Crownkeep keep: battered square tower keep with turrets, forebuilding and stair-head roof.", 3000,
                    "ROOT = 3x3 cell block corner; MOD pivot = cell min corner; front (door) faces -Y",
                    "Tallest point (turret finial / banner) stays below 64 studs; no interior.", "build_keep")


# ================================================================== gatehouse (3 x 2 cells)
def build_gate():
    b = new(PREFIX + "gatehouse", "Greenvale Crownkeep Gatehouse", 3000, "gatehouse")
    a = b.a
    rng = random.Random(7401)
    st, dk, moss, roof, cloth, iron = mats_for("stone", "stone_dark", "moss", "roof_red", "barn_red", "iron")
    pl, = mats_for("plaster")
    W, y0, y1, H = 3 * MOD, MOD / 2 - 1.0, 7.9, 12.0
    D = y1 - y0
    xm, pw = W / 2, 1.5      # passage centre and half width
    mk = b.new_parts()
    for side, (xa, xb) in (("L", (0.2, xm - pw)), ("R", (xm + pw, W - 0.2))):
        w = xb - xa
        xc = (xa + xb) / 2
        C.slab(a, f"tower {side}", [(y0 - 0.5, 0), (y1 + 0.3, 0), (y1, 1.6), (y1, H), (y0, H), (y0, 1.6)], w, st, loc=(xc, 0, 0), axis="X", bevel=0.03)
        bx(a, f"tower collar {side}", (w + 0.5, D + 0.5, 0.35), dk, loc=(xc, (y0 + y1) / 2, H - 0.1))
        x0, x1 = xa - 0.2, xb + 0.2
        for i, (p, q) in enumerate((((x0, y0 - 0.2), (x1, y0 - 0.2)), ((x1, y0 - 0.2), (x1, y1 + 0.2)), ((x1, y1 + 0.2), (x0, y1 + 0.2)), ((x0, y1 + 0.2), (x0, y0 - 0.2)))):
            crenels(a, (*p, H), (*q, H), H, st, rng, thick=0.5, pitch=2.0, h=0.95, low=0.7, damage=0.3, tag=f"{side}{i}")
        # outer-front pavilion turret with hip roof
        tx = xa + 1.4 if side == "L" else xb - 1.4
        top = 14.0 if side == "L" else 13.4
        bx(a, f"turret {side}", (2.6, 2.6, top - H), pl if side == "L" else st, loc=(tx, y0 + 1.4, H + (top - H) / 2), bevel=0.03)
        if side == "L":
            C.roof(a, "turret roof", 3.0, 3.0, 2.3, roof, loc=(tx, y0 + 1.4, top), kind="hip", overhang=0.25)
        else:
            for k in range(8):
                if rng.random() > 0.25:
                    t = k * 45 + 22
                    bx(a, f"tmerlon {k}", (0.55, 0.45, 0.7), st, loc=(tx + 1.3 * math.cos(math.radians(t)), y0 + 1.4 + 1.3 * math.sin(math.radians(t)), top + 0.35), rot=(0, 0, t))
        for k in range(4):
            zz = rng.uniform(3.2, 9.8)
            bx(a, f"slit {side}{k}", (0.14, 0.12, 1.0), dk, loc=(xa + rng.uniform(0.9, w - 0.9), y0 - 0.02, zz))
    # span over the passage + arch frame
    bx(a, "span", (2 * pw + 0.2, D, 8.6 - 4.5), st, loc=(xm, (y0 + y1) / 2, 4.5 + (8.6 - 4.5) / 2), bevel=0.03)
    C.arch(a, "gate arch", 2 * pw, 3.9, D - 0.1, 0.6, dk, loc=(xm, (y0 + y1) / 2, 0.0), segments=12)
    for i, (p, q) in enumerate((((xm - pw - 0.2, y0 - 0.1), (xm + pw + 0.2, y0 - 0.1)), ((xm + pw + 0.2, y1 + 0.1), (xm - pw - 0.2, y1 + 0.1)))):
        crenels(a, (*p, 8.6), (*q, 8.6), 8.6, st, rng, thick=0.5, pitch=1.9, h=0.9, low=0.6, damage=0.2, tag=f"span{i}")
    bx(a, "machicolation slot", (1.6, 0.2, 0.4), dk, loc=(xm, y0 - 0.02, 7.2))
    for k in range(4):
        bx(a, f"mach corbel {k}", (0.4, 0.5, 0.6), dk, loc=(xm - 1.5 + k * 1.0, y0 - 0.3, 6.5))
    # half-raised portcullis
    for k in range(8):
        bx(a, f"portcullis bar {k}", (0.1, 0.1, 2.3), iron, loc=(xm - 1.3 + k * 0.37, y0 + 1.2, 3.55))
    for z in (2.7, 3.6):
        bx(a, f"portcullis rail {z}", (2.9, 0.1, 0.1), iron, loc=(xm, y0 + 1.2, z))
    banner_pole(a, W - 2.0, y1 - 1.4, H, 3.0, cloth, iron)
    for k in range(5):
        C.foliage(a, f"moss {k}", rng.uniform(0.4, 0.7), moss, loc=(rng.uniform(0.6, W - 0.6), y0 - 0.5, 0.25), seed=7420 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    finish(b, "gatehouse", b.parts_since(mk), (3, 2, 4),
           "two flanking towers with a crenellated span, round-arched passage along Y (3.0 m clear), half-raised portcullis, uneven turret pair")
    b.col_box("tower L", (xm - pw - 0.2, D, H), ((xm - pw + 0.2) / 2, (y0 + y1) / 2, H / 2), "gatehouse")
    b.col_box("tower R", (xm - pw - 0.2, D, H), ((xm + pw + W - 0.2) / 2, (y0 + y1) / 2, H / 2), "gatehouse")
    b.col_box("span", (2 * pw, D, 8.6 - 4.5), (xm, (y0 + y1) / 2, 4.5 + (8.6 - 4.5) / 2), "gatehouse")
    return b, extra("Crownkeep gatehouse: flanking towers, arched passage along Y, portcullis.", 3000,
                    "ROOT = 3x2 cell block corner; passage centred on x=6.72 m, runs along Y; front face at y=1.24 m (flush with wall outer face)",
                    "Passage is open (3.0 m wide, 3.9 m to the arch spring crown); the portcullis hangs over it and has no collision proxy.", "build_gate")


# ================================================================== rampart stair (3 x 1 cells)
def build_stair():
    b = new(PREFIX + "rampart-stair", "Greenvale Crownkeep Rampart Stair", 3000, "rampart-stair")
    a = b.a
    rng = random.Random(7501)
    st, dk, moss = mats_for("stone", "stone_dark", "moss")
    L, yc = 3 * MOD, MOD / 2
    N, x0, x1 = 20, 0.6, 10.9
    rise, run = WALK / N, (x1 - x0) / N
    outline = [(x0, 0), (L, 0), (L, WALK), (x1, WALK)] + [p for i in range(1, N) for p in ((x1 - (i - 1) * run, WALK - i * rise), (x1 - i * run, WALK - i * rise))]
    mk = b.new_parts()
    # slab axis Y extrudes along Y centred on loc.y; outline is (x, z)
    C.slab(a, "stair mass", outline, 2.4, st, loc=(0, yc, 0), axis="Y")
    C.slab(a, "outer slope wall", [(0.2, 0), (x1 + 0.3, WALK), (x1 + 0.3, WALK + 0.9), (0.2, 0.9)], 0.55, st, loc=(0, yc - 1.0, 0), axis="Y")
    bx(a, "landing coping", (L - x1 + 0.2, 0.7, 0.2), dk, loc=((x1 + L) / 2, yc - 0.75, WALK))
    crenels(a, (x1 + 0.4, yc - 0.95, WALK), (L, yc - 0.95, WALK), WALK, st, rng, thick=0.5, pitch=1.6, h=0.9, low=0.8, damage=0.2, tag="landing")
    C.slab(a, "inner curb", [(0.2, 0), (x1 + 0.3, WALK), (x1 + 0.3, WALK + 0.45), (0.2, 0.45)], 0.3, st, loc=(0, yc + 1.0, 0), axis="Y")
    bx(a, "under-stair recess", (0.2, 1.3, 1.5), dk, loc=(0.52, yc, 0.75))
    for k in range(4):
        C.foliage(a, f"moss {k}", rng.uniform(0.4, 0.6), moss, loc=(rng.uniform(0.6, 7), yc - 1.35, 0.25), seed=7510 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    for k in range(5):
        bx(a, f"mottle {k}", (rng.uniform(0.5, 0.9), 0.07, 0.3), dk, loc=(rng.uniform(1.5, 12.5), yc - 1.22, 0.5))
    finish(b, "rampart-stair", b.parts_since(mk), (3, 1, 2), "20-step straight stair (0.35 m rise) from the ground to the 7.0 m wall walk, with slope parapet, landing merlons")
    b.col_hull("ramp", [(x, y, z) for x, z in ((0.6, 0), (x1, WALK), (L, WALK), (L, 0)) for y in (yc - 1.2, yc + 1.2)], "rampart-stair")
    return b, extra("Crownkeep rampart stair: one straight flight up to the wall walk.", 3000,
                    "ROOT = 3x1 cell corner; climbs toward +X; top landing meets wall-straight x=0 end (walk at 7.0 m)",
                    "Collision is a ramp hull (steps are visual); real step climbing is untested in Studio.", "build_stair")


# ================================================================== distant (9 low-poly parts, one material)
def build_distant():
    b = new(PREFIX + "distant", "Greenvale Crownkeep Distant", DISTANT_MAX_TRIS, "distant")
    a = b.a
    st, rf = G("stone"), G("roof_red")
    rng = random.Random(7601)

    def lp_tower(flat=False):
        pr = [(0, 0), (4.1, 0), (3.4, 8.0), (3.95, 8.7), (4.3, 9.3), (0.0, 9.3)]
        C.lathe(a, "tower", pr, st, loc=(MOD, MOD, 0), sides=6, smooth=False)
        if not flat:
            C.lathe(a, "tower roof", [(4.3, 9.3), (0.0, 15.7)], rf, loc=(MOD, MOD, 0), sides=6, smooth=False)
            C.lathe(a, "pole", [(0.0, 15.5), (0.09, 15.5), (0.09, 17.2), (0.0, 17.2)], st, loc=(MOD + 0.25, MOD + 0.1, 0), sides=3, smooth=False)
        else:   # variant b: roofless, a few stub merlons, short pole
            for k, t in enumerate((10, 60, 150, 200, 250, 310)):
                bx(a, f"stump {k}", (0.9, 0.5, 0.9 if k % 2 else 0.4), st, loc=(MOD + 3.8 * math.cos(math.radians(t)), MOD + 3.8 * math.sin(math.radians(t)), 9.75), rot=(0, 0, t + 90))
            C.lathe(a, "pole", [(0.0, 9.3), (0.09, 9.3), (0.09, 12.9), (0.0, 12.9)], st, loc=(MOD - 1.0, MOD + 0.6, 0), sides=3, smooth=False)
        bx(a, "stub x", (MOD, 2.0, WALK + 0.9), st, loc=(1.5 * MOD, MOD / 2, (WALK + 0.9) / 2))
        bx(a, "stub y", (2.0, MOD, WALK + 0.9), st, loc=(MOD / 2, MOD + MOD / 2, (WALK + 0.9) / 2))

    def notched(length, z, h, depth, yc, merlons, x0=0.0):
        """Crenellated wall silhouette as one extruded outline (x, z), centred on yc, starting at x0."""
        w = length / (merlons * 2)
        pts = [(x0, 0), (x0 + length, 0)]
        xcur = x0 + length
        for i in range(merlons):
            pts += [(xcur, z), (xcur, z + h), (xcur - w, z + h), (xcur - w, z)]
            xcur -= 2 * w
        pts += [(x0, z)]
        C.slab(a, "wall", pts, depth, st, loc=(0, yc, 0), axis="Y")

    def lp_wall():
        notched(3 * MOD, WALK, 0.9, 2.4, MOD / 2, 6)

    def lp_wall_breach():
        notched(4.0, WALK, 0.9, 2.4, MOD / 2, 2)
        notched(3 * MOD - 9.4, WALK, 0.9, 2.4, MOD / 2, 2, x0=9.4)
        bx(a, "breach low", (5.4, 2.4, 1.4), st, loc=(6.7, MOD / 2, 0.7))
        bx(a, "breach step", (1.8, 2.4, 3.0), st, loc=(4.9, MOD / 2, 1.5))

    def lp_tower_b():
        lp_tower(flat=True)

    def lp_gate():
        for xa, xb in ((0.2, 6.72 - 1.5), (6.72 + 1.5, 3 * MOD - 0.2)):
            bx(a, "tower", (xb - xa, 6.9, 12.0), st, loc=((xa + xb) / 2, 4.6, 6.0))
        C.roof(a, "roof", 3.0, 3.0, 2.3, rf, loc=(1.6, 2.6, 14.0), kind="hip", overhang=0.25)
        bx(a, "turret", (2.6, 2.6, 2.0), st, loc=(1.6, 2.6, 13.0))
        bx(a, "span", (3.4, 6.9, 4.1), st, loc=(6.72, 4.6, 6.55))
        bx(a, "span top", (3.4, 6.9, 0.6), st, loc=(6.72, 4.6, 9.0))

    def lp_keep():
        c = 1.5 * MOD
        bx(a, "plinth", (13.2, 13.2, 2.0), st, loc=(c, c, 1.0))
        bx(a, "shaft", (10.4, 10.4, 10.2), st, loc=(c, c, 7.1))
        bx(a, "deck", (11.3, 11.3, 0.8), st, loc=(c, c, 11.8))
        for sx in (-1, 1):
            for sy in (-1, 1):
                top = 14.7 if (sx, sy) == (1, 1) else 14.0
                bx(a, "turret", (2.7, 2.7, top - 11.6), st, loc=(c + sx * 4.4, c + sy * 4.4, 11.6 + (top - 11.6) / 2))
        C.roof(a, "turret roof", 3.0, 3.0, 2.4, rf, loc=(c + 4.4, c + 4.4, 14.7), kind="hip", overhang=0.25)
        bx(a, "stairhead", (4.6, 3.6, 2.0), st, loc=(c - 1.2, c + 1.8, 13.2))

    parts_all = []
    # (name, builder, cell origin (cells), cell size, rot deg about block centre, canonical block size (m))
    specs = [("tower-sw", lp_tower, (0, 0), (2, 2), 0, (2 * MOD, 2 * MOD)),
             ("tower-se", lp_tower, (5, 0), (2, 2), 90, (2 * MOD, 2 * MOD)),
             ("tower-ne", lp_tower_b, (5, 5), (2, 2), 180, (2 * MOD, 2 * MOD)),
             ("tower-nw", lp_tower, (0, 5), (2, 2), 270, (2 * MOD, 2 * MOD)),
             ("gatehouse", lp_gate, (2, 0), (3, 2), 0, (3 * MOD, 2 * MOD)),
             ("wall-west", lp_wall_breach, (0, 2), (1, 3), -90, (3 * MOD, MOD)),
             ("wall-east", lp_wall, (6, 2), (1, 3), 90, (3 * MOD, MOD)),
             ("wall-back", lp_wall, (2, 6), (3, 1), 180, (3 * MOD, MOD)),
             ("keep", lp_keep, (2, 3), (3, 3), 0, (3 * MOD, 3 * MOD))]
    for name, fn, (cxl, cyl), (nx, ny), rot, (bw, bd) in specs:
        mk = b.new_parts()
        fn()
        parts = b.parts_since(mk)
        ctr = (bw / 2, bd / 2, 0)
        sw, sd = (bd, bw) if rot in (90, -90, 270) else (bw, bd)
        place(parts, rot, ctr, (cxl * MOD + sw / 2, cyl * MOD + sd / 2, 0))
        b.module(name, parts, (cxl * MOD, cyl * MOD, 0), (nx, ny, 3), "distant-piece", "single-material low-poly silhouette piece of the assembled castle")
    total = sum(m["triangles"] for m in b.module_stats())
    if total > DISTANT_MAX_TRIS:
        raise SystemExit(f"distant triangles {total} > cap {DISTANT_MAX_TRIS}")
    return b, extra("Crownkeep distant vista version: whole 7x7-cell castle as 9 low-poly single-material parts (possible later SLIM candidate; nothing depends on SLIM).", DISTANT_MAX_TRIS,
                    "ROOT = castle SW corner; each MOD pivots on its grid-cell min corner in the assembled castle layout (place all 9 at ROOT)",
                    "One trim-sheet material (stone and roof-tile cells) by decision; no collision proxies (set CanCollide off on import); roofs use the roof-tile cell, banners are not separate in the distant version. 9 parts because 112 studs exceeds the 64-stud streaming rule.", "build_distant")


BUILDERS = {PREFIX + "wall-straight": build_wall, PREFIX + "corner-tower": build_tower, PREFIX + "corner-tower-b": lambda: build_tower("b"), PREFIX + "wall-breach": build_wall_breach, PREFIX + "keep": build_keep,
            PREFIX + "gatehouse": build_gate, PREFIX + "rampart-stair": build_stair, PREFIX + "distant": build_distant}

PROVENANCE = ("procedural (generated from code in tools/gen/greenvale_crownkeep.py on tools/gen/common.py and gv_lib.py); "
              "no external assets, images or dependencies (textures only from the generated Greenvale trim sheet, tools/gen/gv_trim.py); nothing derived from .local/concept boards or the Eldoria Design Pack")


def patch_spec(cid, cap):
    sp = REPO / "assets/specs" / f"{cid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["provenance"] = PROVENANCE
    spec["maxTriangles"] = cap
    spec["budgetBasis"] = (f"per-asset cap {cap}; for the distant id raised from 1200 to 1700 after measuring (first distant version 924 flat -> 1604 trimmed; current variant with tower b and breach 1630 trimmed, flat not re-measured), "
                           "other ids use the 3000 hero cap declared before measuring (per-module cap 3000 enforced at generation)") if cid.endswith("distant") else \
        f"per-asset cap {cap} declared in tools/gen/greenvale_crownkeep.py before measuring (per-module hero cap 3000 still enforced at generation)"
    spec["units"] = ("studs (1 Blender unit = 1 stud = 0.28 m; GLB numbers are studs). 1 unit = 1 stud confirmed once for default GLB import "
                     "(one test, one asset family; see docs/GREENVALE-STUDIO-IMPORT-TEST.md); not tested for this kit's own GLBs.")
    spec["approval"] = "candidate - textured with the Greenvale trim sheet; not uploaded, not checked in Roblox Studio as a kit"
    spec.pop("texturePolicy", None)
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = None
    if "--only" in argv:
        only = set(argv[argv.index("--only") + 1].split(","))
        bad = sorted(only - set(BUILDERS))
        if bad:
            raise SystemExit(f"refusing foreign/unknown ids: {bad} (this driver owns {sorted(BUILDERS)})")
    replace = "--replace" in argv
    previews = "--no-previews" not in argv
    for cid, fn in BUILDERS.items():
        if only and cid not in only:
            continue
        blend = REPO / "assets/source" / f"{cid}.blend"
        if blend.exists() and not replace:
            raise SystemExit(f"refusing to overwrite {blend} (use --replace)")
        b, ex = fn()
        gv_lib.finalize(b, ex, previews=previews, replace=replace, trim=True)
        patch_spec(cid, ex["max_triangles"])


if __name__ == "__main__":
    main()
