"""Vegetation kit, realm sets: orc (ash sheet: charred trees, thorn scrub, ember flowers, fire caps), dwarf (frost sheet:
mountain pines, alpine shrubs and flowers, snow grass) and elf (lumen sheet: silverleaf and moon trees, glow flowers,
spore caps, starlight vines). Renderers are the existing ones with new parameters; the look comes from the realm sheet
(same cell names as the base sheet, see veg_trim_realm.py)."""
from __future__ import annotations

import math
import random

from mathutils import Vector as V

import veg_lib as VL
import veg_plants as P
import veg_trees as TR
import veg_shrubs as SH
import veg_ground as G
from veg_lib import UP, WHITE, hexlin, jit, ico
from veg_plants import bell, petal_ring, stem, rot_z
import veg_trim as T

W = WHITE


def _spec(id_, name, realm, sheet, make, max_tris, seed, xy=1.2, embed=0.08, scale=1.0, collide=None):
    d = dict(id=id_, name=name, realm=realm, sheet=sheet, make=make, max_tris=max_tris, collide=collide, xy_tol=xy * scale, embed=embed * scale, seed=seed)
    if scale != 1.0:
        d["scale"] = scale
    return d


# ------------------------------------------------------------------ flowers
def bloom_patch(vm, lod, seed, count, R, hmin, hmax, petals, L_, Wd, tilt, swatches, centre, shape="ovate", cup=0.12, leaf_cell="leaf long",
                leaf_tint=W, bell_style=False, leaves=3):
    rnd = random.Random(seed)
    pts = G.disc_pts(rnd, count, R, 0.2)
    for i, p in enumerate(pts):
        if i % (1, 2, 3)[lod]:
            continue
        r2 = random.Random(rnd.randrange(999))
        h = r2.uniform(hmin, hmax)
        a = r2.uniform(0, 6.28)
        d = V((math.cos(a), math.sin(a), 0))
        sw = swatches[i % len(swatches)]
        if bell_style:
            top = p + d * 0.12 + V((0, 0, h * 0.92))
            spts = stem(vm, p, top, 0.006, 0.004, bend=d * 0.07, sides=3, segs=4, col=W)
            nb = 5 if lod == 0 else 3
            for k in range(nb):
                t = 0.5 + 0.46 * k / max(1, nb - 1)
                ii = min(3, int(t * 4))
                sp = spts[ii].lerp(spts[ii + 1], t * 4 - ii)
                side = rot_z(d, 1.2 * (1 if k % 2 else -1)) * 0.035
                bell(vm, sp, (side + V((0, 0, -0.55))).normalized(), L_, 0.007, Wd, sw, jit(rnd, W, 0.08))
        else:
            lean = V((r2.uniform(-1, 1), r2.uniform(-1, 1), 0)) * h * 0.1
            top = p + lean + V((0, 0, h))
            stem(vm, p, top, 0.007, 0.004, bend=V((lean.y, -lean.x, 0)) * 0.3, sides=3, segs=2, col=jit(rnd, W, 0.08))
            petal_ring(vm, top, petals if lod == 0 else max(4, petals // 2), L_, Wd, UP, tilt, sw, jit(rnd, W, 0.06), r2, cup, spin=r2.uniform(0, 6), shape=shape)
            if centre is not None:
                P.dome(vm, top + V((0, 0, 0.004)), 0.02, 0.02, 6, centre)
        G.basal_leaves(vm, p, leaves if lod == 0 else 2, 0.15 + 0.1 * h, r2, leaf_cell, 0.3, leaf_tint, 0.3)


def alpine_cushion(vm, lod):
    rnd = random.Random(1601)
    for i, (x, y, Rr, h) in enumerate(((0.0, 0.0, 0.7, 0.18), (0.6, 0.3, 0.4, 0.13), (-0.45, 0.4, 0.38, 0.12))):
        P.mound(vm, V((x, y, -0.02)), Rr, h, rnd, "moss clover", (0, 0, 1, 1), W, 1 if lod < 2 else 0, 0.14)
        if lod == 2:
            continue
        n = 11 if lod == 0 else 4
        for k in range(n):
            a, r = rnd.uniform(0, 6.28), Rr * math.sqrt(rnd.uniform(0.0, 0.8))
            c = V((x + math.cos(a) * r, y + math.sin(a) * r, h * (1 - (r / Rr) ** 2 * 0.7) - 0.01))
            petal_ring(vm, c + V((0, 0, 0.01)), 5, 0.045, 0.035, UP, 0.5, (5, 4, 3)[k % 3], jit(rnd, W, 0.06), rnd, 0.1, spin=rnd.uniform(0, 6), shape="ovate")
            P.dome(vm, c + V((0, 0, 0.014)), 0.012, 0.012, 5, 8)


def crystals(vm, lod, seed, sw, n, R, hmin, hmax, radk=1.0):
    """Cluster of upright pointed hexagonal crystals (flat palette colours) on a small rock mound."""
    rnd = random.Random(seed)
    P.mound(vm, V((0, 0, -0.02)), R * 1.15, 0.12, rnd, "bark dead", (0, 0, 1, 1), W, 0, 0.2)
    for i in range(n if lod == 0 else max(3, n // 2)):
        a, r = rnd.uniform(0, 6.28), R * math.sqrt(rnd.uniform(0.0, 1.0)) * 0.9
        h = rnd.uniform(hmin, hmax) * (1.0 - 0.35 * r / R)
        rad = h * rnd.uniform(0.13, 0.2) * radk
        prof = [(0.0, -0.06), (rad, 0.0), (rad * 1.05, h * 0.62), (0.0, h)]
        VL.lathe(vm, prof, 6 if lod < 2 else 4, V((math.cos(a) * r, math.sin(a) * r, 0)), "palette", T.swatch(4, sw[i % len(sw)]), "cyl", jit(rnd, W, 0.1),
                 rot=rnd.uniform(0, 6))


def snow_pile(vm, lod, seed):
    rnd = random.Random(seed)
    for x, y, Rr, h in ((0.0, 0.0, 1.1, 0.45), (0.9, 0.3, 0.65, 0.3), (-0.7, 0.5, 0.6, 0.28)):
        P.mound(vm, V((x, y, -0.03)), Rr, h, rnd, "palette", T.swatch(4, 11), W, 1 if lod < 2 else 0, 0.12)


def snow_base(vm, lod, seed, R, h):
    """Clean white drift around the foot of a tree or shrub (flat snow swatch of the frost palette)."""
    rnd = random.Random(seed)
    P.mound(vm, V((0, 0, -0.02)), R, h, rnd, "palette", T.swatch(4, 11), W, 1 if lod < 2 else 0, 0.14)
    for i in range(2 if lod < 2 else 1):
        a = rnd.uniform(0, 6.28)
        P.mound(vm, V((math.cos(a) * R * 0.7, math.sin(a) * R * 0.7, -0.02)), R * 0.45, h * 0.6, rnd, "palette", T.swatch(4, 11), W, 0, 0.14)


# ------------------------------------------------------------------ registry
def registry():
    R = {}
    add = lambda s: R.__setitem__(s["id"], s)
    E = "env-veg-"

    # ====================================================== ORC / ash
    for k, p in {"a": dict(seed=421, h=7.8, tr0=0.55, tint="#FFFFFF", blen=3.4, nbranch=7, depth=2, roots=8, lean=0.5, twist=1.0, bark="bark oak"),
                 "b": dict(seed=427, h=4.4, tr0=0.85, tint="#FFFFFF", blen=3.0, nbranch=4, depth=2, roots=9, lean=-0.7, twist=1.6, bark="bark conifer")}.items():
        add(_spec(f"{E}charred-tree-{k}", f"Charred Tree {k.upper()}", "orc", "ash", lambda vm, lod, p=p: TR.render_dead(vm, p, lod), 3300, p["seed"],
                  4.5, 0.25, collide=TR.dead_collide(p)))
    sc = TR.oak_params(seed=311, h=5.6, tr0=0.6, tr1=0.2, nlimbs=6, fork=0.4, limb_len=3.4, crown_R=2.2, rise=44, subs=1, nleaves=30, leaf_len=0.7,
                       squash=0.66, cells=["leaf light", "leaf oak"], tints=[W, W], bark="bark oak", lean=(0.8, 0.3, 0))
    add(_spec(f"{E}scorched-oak", "Scorched Oak", "orc", "ash", lambda vm, lod: TR.render_broadleaf(vm, sc, lod), 3800, sc["seed"], 4.5, 0.2, collide=TR.trunk_hull(sc)))
    tt = TR.oak_params(seed=317, h=4.4, tr0=0.42, tr1=0.12, nlimbs=7, fork=0.3, limb_len=3.8, crown_R=1.5, rise=36, subs=1, nleaves=12, leaf_len=0.85,
                       squash=0.7, cells=["leaf maple"], tints=[W], kind="star", bark="bark conifer", wobble=0.3, lean=(1.5, 0.5, 0))
    add(_spec(f"{E}thorn-tree", "Thorn Tree", "orc", "ash", lambda vm, lod: TR.render_broadleaf(vm, tt, lod), 3800, tt["seed"], 4.5, 0.2, collide=TR.trunk_hull(tt)))
    for k, (h, spread, seed, canes) in {"a": (0.9, 1.1, 1301, 5), "b": (1.3, 1.5, 1303, 6), "c": (1.7, 1.9, 1307, 7)}.items():
        p = dict(seed=seed, canes=canes, spread=spread, h=h, R=0.36, cells=["leaf oak", "leaf light"], tints=[W, W], nleaves=8, leaf_len=0.3, fruit_color=0, berry_share=0.6)
        add(_spec(f"{E}ember-thorn-{k}", f"Ember Thorn {k.upper()}", "orc", "ash", lambda vm, lod, p=p: SH.render_bramble(vm, p, lod), 3000, seed, max(2.0, spread * 0.8), 0.12))
    for k, (h, spread, seed) in {"a": (1.0, 1.0, 1311), "b": (1.6, 1.4, 1313)}.items():
        p = dict(seed=seed, stems=6, spread=spread, h=h, R=h * 0.5, stem_r=0.04, cells=["leaf light", "leaf oak"], tints=[W, W], nleaves=22, leaf_len=0.36,
                 squash=0.85, bark="bark dead")
        add(_spec(f"{E}ash-scrub-{k}", f"Ash Scrub {k.upper()}", "orc", "ash", lambda vm, lod, p=p: SH.render_bush(vm, p, lod), 2600, seed, max(2.0, spread * 0.8), 0.12))
    add(_spec(f"{E}ember-bloom", "Ember Bloom Patch", "orc", "ash",
              lambda vm, lod: bloom_patch(vm, lod, 1401, 7, 0.55, 0.22, 0.42, 6, 0.08, 0.05, 0.5, [0, 1, 3], 1, "ovate", 0.2), 2600, 1401, 1.2, 0.1, 1.6))
    add(_spec(f"{E}fire-poppy", "Fire Poppy Patch", "orc", "ash",
              lambda vm, lod: bloom_patch(vm, lod, 1403, 6, 0.55, 0.24, 0.42, 4, 0.085, 0.1, 0.75, [2, 4], 9, "ovate", 0.16), 2600, 1403, 1.2, 0.1, 1.6))
    for k, (n, hmin, hmax, curl, w, sh, R_) in {"a": (26, 0.3, 0.5, 0.45, 0.038, 0, 0.24), "b": (30, 0.18, 0.3, 0.3, 0.045, 4, 0.26), "c": (20, 0.42, 0.65, 0.8, 0.04, 0, 0.3)}.items():
        add(_spec(f"{E}ash-grass-{k}", f"Ash Grass {k.upper()}", "orc", "ash",
                  lambda vm, lod, k=k, n=n, hmin=hmin, hmax=hmax, curl=curl, w=w, sh=sh, R_=R_: G.grass_tuft(vm, lod, 1410 + ord(k), n, hmin, hmax, curl, w, sh, R_),
                  900, 1410 + ord(k), 0.6, 0.05, 1.5))
    add(_spec(f"{E}ash-fern", "Withered Fern", "orc", "ash", lambda vm, lod: G.fern(vm, lod, 1421, 8, 0.8, 0.5, 0.4, 10, 1.0, W), 2200, 1421, 1.0, 0.06, 1.4))
    items = [(0, 0, 0.17, 0.3, 0.5), (0.3, 0.12, 0.12, 0.22, 2.4), (-0.25, 0.22, 0.11, 0.2, 4.0), (0.1, -0.3, 0.08, 0.15, 5.0)]
    add(_spec(f"{E}fire-cap-a", "Fire Cap Mushrooms (glowing)", "orc", "ash", lambda vm, lod: G.render_mushrooms(vm, lod, 1431, items, "mushrooms", [G.MG["glow"]], G.MG["stem"]),
              1600, 1431, 0.9, 0.08, 1.8))
    add(_spec(f"{E}fire-cap-b", "Fire Cap Mushrooms (red)", "orc", "ash",
              lambda vm, lod: G.render_mushrooms(vm, lod, 1433, items, "mushroom red", [G.MR["red"], G.MR["brown"], G.MR["red"], G.MR["tan"]], G.MR["stem"]),
              1600, 1433, 0.9, 0.08, 1.8))
    add(_spec(f"{E}ember-crust", "Ember Crust Patch", "orc", "ash", G.render_moss, 1000, 1441, 1.4, 0.05, 1.3))
    add(_spec(f"{E}cinder-litter", "Cinder Litter", "orc", "ash", lambda vm, lod: G.render_litter(vm, lod, 1451, "oak"), 1200, 1451, 1.4, 0.05, 1.2))
    add(_spec(f"{E}charred-roots", "Charred Root Patch", "orc", "ash", G.render_roots, 1500, 1461, 1.6, 0.25))

    # ====================================================== DWARF / frost
    for k, p in {"a": dict(seed=231, h=7.5, rb=3.4, tiers=5, spikes=10, zb=1.75, tr0=0.3), "b": dict(seed=233, h=11.0, rb=2.9, tiers=7, spikes=9, zb=1.55, tr0=0.34)}.items():
        for snow in (False, True):
            q = dict(p, snow=snow, tint="#FFFFFF")
            add(_spec(f"{E}mountain-pine-{k}" + ("-snow" if snow else ""), f"Mountain Pine {k.upper()}" + (" (snow)" if snow else ""), "dwarf", "frost",
                      lambda vm, lod, q=q: TR.render_conifer(vm, q, lod), 3600, q["seed"], 1.5, 0.2, collide=TR.conifer_collide(q)))
    fb = TR.oak_params(seed=241, h=5.4, tr0=0.16, tr1=0.06, flare=0.3, taper=0.8, nlimbs=6, fork=0.34, rise=48, limb_len=2.0, crown_R=1.1, cells=["leaf light"],
                       tints=[W], nleaves=44, leaf_len=0.55, core=0.62, squash=0.85, bark="bark birch", subs=0, roots=4, wobble=0.3, hang=0.2, lean=(1.0, 0.4, 0),
                       mid_clusters=False)
    add(_spec(f"{E}frost-birch", "Frost Birch", "dwarf", "frost", lambda vm, lod: TR.render_broadleaf(vm, fb, lod), 3600, fb["seed"], 4.5, 0.2, collide=TR.trunk_hull(fb)))
    fbs = dict(fb, tints=[(0.88, 0.94, 1.12)], nleaves=26, seed=fb["seed"] + 1, snow=True)
    add(_spec(f"{E}frost-birch-snow", "Frost Birch (snow)", "dwarf", "frost", lambda vm, lod: TR.render_broadleaf(vm, fbs, lod), 3800, fbs["seed"], 4.5, 0.2,
              collide=TR.trunk_hull(fbs)))
    for k, (R_, h, spread, seed, colr, mounds, spikes) in {"a": (0.8, 0.34, 0.9, 1501, 4, 2, 36), "b": (0.95, 0.4, 1.0, 1503, 5, 3, 28)}.items():
        p = dict(seed=seed, R=R_, h=h, spread=spread, color=colr, mounds=mounds, spikes=spikes)
        add(_spec(f"{E}frost-heather-{k}", f"Frost Heather {k.upper()}", "dwarf", "frost", lambda vm, lod, p=p: SH.render_heather(vm, p, lod), 2200, seed, max(2.0, spread * 0.8), 0.12))
    for k, (h, spread, seed) in {"a": (0.7, 0.8, 1511), "b": (1.1, 1.1, 1513)}.items():
        p = dict(seed=seed, stems=7, spread=spread, h=h, R=h * 0.55, stem_r=0.03, cells=["leaf oak", "leaf light"], tints=[W, W], nleaves=30, leaf_len=0.3, squash=0.8,
                 round=True, leaf_w=0.8, bark="bark dead")
        add(_spec(f"{E}alpine-willow-{k}", f"Alpine Willow Shrub {k.upper()}", "dwarf", "frost", lambda vm, lod, p=p: SH.render_bush(vm, p, lod), 2600, seed, max(2.0, spread * 0.8), 0.12))
    for k, (h, spread, seed) in {"a": (0.7, 0.8, 1511), "b": (1.1, 1.1, 1513)}.items():
        p = dict(seed=seed + 7, stems=7, spread=spread, h=h, R=h * 0.55, stem_r=0.03, cells=["leaf oak", "leaf light"], tints=[(0.9, 0.95, 1.1), (0.95, 0.98, 1.1)], nleaves=22,
                 leaf_len=0.3, squash=0.8, round=True, leaf_w=0.8, bark="bark dead")
        add(_spec(f"{E}alpine-willow-{k}-snow", f"Alpine Willow Shrub {k.upper()} (snow)", "dwarf", "frost",
                  lambda vm, lod, p=p, k=k, spread=spread: (SH.render_bush(vm, p, lod), snow_base(vm, lod, 2421 + ord(k), spread * 0.9, 0.16))[0], 2800, seed + 7, max(2.0, spread * 0.8), 0.12))
    add(_spec(f"{E}edelweiss", "Edelweiss Patch", "dwarf", "frost",
              lambda vm, lod: bloom_patch(vm, lod, 1521, 8, 0.5, 0.16, 0.3, 9, 0.065, 0.02, 0.15, [0], 8, "diamond", 0.05, "leaf long", W, leaves=3), 2800, 1521, 1.2, 0.1, 1.6))
    add(_spec(f"{E}gentian", "Gentian Patch", "dwarf", "frost",
              lambda vm, lod: bloom_patch(vm, lod, 1523, 7, 0.55, 0.14, 0.26, 5, 0.06, 0.05, 0.85, [2, 3], 13, "ovate", 0.35), 2600, 1523, 1.2, 0.1, 1.6))
    add(_spec(f"{E}alpine-cushion", "Alpine Cushion Plants", "dwarf", "frost", alpine_cushion, 2800, 1601, 1.6, 0.06, 1.3))
    for k, (n, hmin, hmax, curl, w, sh, R_) in {"a": (28, 0.25, 0.42, 0.3, 0.04, 3, 0.24), "b": (22, 0.36, 0.56, 0.6, 0.038, 0, 0.28)}.items():
        add(_spec(f"{E}snow-grass-{k}", f"Snow Grass {k.upper()}", "dwarf", "frost",
                  lambda vm, lod, k=k, n=n, hmin=hmin, hmax=hmax, curl=curl, w=w, sh=sh, R_=R_: G.grass_tuft(vm, lod, 1530 + ord(k), n, hmin, hmax, curl, w, sh, R_),
                  900, 1530 + ord(k), 0.6, 0.05, 1.5))
    add(_spec(f"{E}frost-fern", "Frost Fern", "dwarf", "frost", lambda vm, lod: G.fern(vm, lod, 1541, 8, 0.8, 0.45, 0.5, 11, 1.0, W), 2200, 1541, 1.0, 0.06, 1.4))
    add(_spec(f"{E}stone-cap", "Stone Cap Mushrooms", "dwarf", "frost",
              lambda vm, lod: G.render_mushrooms(vm, lod, 1551, items, "mushroom red", [G.MR["brown"], G.MR["tan"], G.MR["red"]], G.MR["stem"]), 1600, 1551, 0.9, 0.08, 1.8))
    add(_spec(f"{E}lichen-patch", "Lichen Patch", "dwarf", "frost", G.render_moss, 1000, 1561, 1.4, 0.05, 1.3))
    add(_spec(f"{E}pine-litter", "Pine Litter", "dwarf", "frost", lambda vm, lod: G.render_litter(vm, lod, 1571, "oak"), 1200, 1571, 1.4, 0.05, 1.2))

    # ====================================================== ELF / lumen
    for k, p in {"a": dict(seed=331, h=7.5, tr0=0.5, tr1=0.13, nlimbs=7, fork=0.42, rise=52, limb_len=3.0, crown_R=2.2, nleaves=74, leaf_len=0.72, squash=0.7, lean=(0.9, 0.3, 0)),
                 "b": dict(seed=337, h=10.0, tr0=0.42, tr1=0.12, nlimbs=8, fork=0.46, rise=58, limb_len=2.6, crown_R=1.9, nleaves=66, leaf_len=0.68, squash=0.74, lean=(-0.9, 0.6, 0))}.items():
        q = TR.oak_params(cells=["leaf oak", "leaf light"], tints=[W, W], bark="bark oak", **p)
        q["foot_n"] = 0 if k == "b" else 3
        add(_spec(f"{E}silverleaf-tree-{k}", f"Silverleaf Tree {k.upper()}", "elf", "lumen", lambda vm, lod, q=q: TR.render_broadleaf(vm, q, lod), 3800, q["seed"], 4.5, 0.2,
                  collide=TR.trunk_hull(q)))
    mw = dict(TR.WILLOW, seed=341, tints=[W])
    add(_spec(f"{E}moon-willow", "Moon Willow", "elf", "lumen", lambda vm, lod: TR.render_willow(vm, mw, lod), 3800, 341, 4.5, 0.2, collide=TR.trunk_hull(mw)))
    lb = TR.oak_params(seed=347, h=3.2, tr0=0.3, tr1=0.12, flare=0.4, nlimbs=7, fork=0.38, rise=45, limb_len=2.5, crown_R=1.45, leaf_len=0.55, nleaves=38,
                       cells=["petals", "petals", "leaf light"], tints=[W, W, W], regions=[T.swatch(4, 2), T.swatch(4, 0), (0, 0, 1, 1)], roots=5, bark="bark conifer",
                       wobble=0.24, widths=0.8, double=True, diamond=True)
    add(_spec(f"{E}lumen-blossom-tree", "Lumen Blossom Tree", "elf", "lumen", lambda vm, lod: TR.render_broadleaf(vm, lb, lod), 3800, 347, 4.5, 0.2, collide=TR.trunk_hull(lb)))
    ht = TR.oak_params(seed=353, h=5.2, tr0=0.4, tr1=0.15, nlimbs=6, fork=0.48, rise=42, limb_len=3.2, crown_R=1.7, cells=["leaf maple"], tints=[W, W], kind="star",
                       leaf_len=0.9, nleaves=17, bark="bark birch")
    add(_spec(f"{E}heart-tree", "Heart Tree (rose-gold)", "elf", "lumen", lambda vm, lod: TR.render_broadleaf(vm, ht, lod), 3800, 353, 4.5, 0.2, collide=TR.trunk_hull(ht)))
    ss = TR.sapling(["leaf oak"], [W], 359, 2.6, "bark oak")
    add(_spec(f"{E}sapling-silver", "Silverleaf Sapling", "elf", "lumen", lambda vm, lod: TR.render_broadleaf(vm, ss, lod), 1200, 359, 1.2, 0.08))
    for k, (h, spread, seed, fc) in {"a": (1.0, 0.9, 1601 + 100, 0), "b": (1.4, 1.2, 1703, 1)}.items():
        p = dict(seed=seed, stems=5, spread=spread, h=h, R=h * 0.6, stem_r=0.035, cells=["leaf light", "leaf oak"], tints=[W, W], nleaves=34, leaf_len=0.36, squash=0.85,
                 fruit=3, fruit_group=3, fruit_r=0.05, fruit_color=fc, bark="bark conifer")
        add(_spec(f"{E}starberry-bush-{k}", f"Starberry Bush {k.upper()} ({'cyan' if fc == 0 else 'violet'} glow berries)", "elf", "lumen",
                  lambda vm, lod, p=p: SH.render_bush(vm, p, lod), 3000, seed, max(2.0, spread * 0.8), 0.12))
    ph = dict(seed=1711, stems=7, spread=1.6, h=2.6, R=0.95, stem_r=0.055, cells=["leaf light", "leaf oak"], tints=[W, W], nleaves=34, leaf_len=0.55, leaf_w=0.85, squash=0.8,
              catkins=8, core=0.8, round=True, bark="bark oak")
    add(_spec(f"{E}lumen-hazel", "Lumen Hazel", "elf", "lumen", lambda vm, lod: SH.render_hazel(vm, ph, lod), 3000, 1711, 2.0, 0.12))
    add(_spec(f"{E}moonbell", "Moonbell Patch", "elf", "lumen",
              lambda vm, lod: bloom_patch(vm, lod, 1721, 6, 0.6, 0.28, 0.42, 5, 0.055, 0.022, 0.5, [0, 4], None, bell_style=True), 2600, 1721, 1.2, 0.1, 1.6))
    add(_spec(f"{E}starflower", "Starflower Patch", "elf", "lumen",
              lambda vm, lod: bloom_patch(vm, lod, 1723, 7, 0.55, 0.2, 0.4, 11, 0.075, 0.024, 0.08, [3, 2, 1], 3, "diamond", 0.06), 2800, 1723, 1.2, 0.1, 1.6))
    add(_spec(f"{E}spirit-lily", "Spirit Lily", "elf", "lumen",
              lambda vm, lod: bloom_patch(vm, lod, 1725, 3, 0.5, 0.7, 1.0, 6, 0.16, 0.07, 0.55, [1, 2, 7], 3, "ovate", 0.3, "leaf long", W, leaves=4), 2400, 1725, 1.2, 0.1, 1.3))
    for k, (n, hmin, hmax, curl, w, sh, R_) in {"a": (26, 0.3, 0.5, 0.45, 0.038, 0, 0.24), "b": (22, 0.4, 0.62, 0.7, 0.036, 2, 0.28)}.items():
        add(_spec(f"{E}silver-grass-{k}", f"Silver Grass {k.upper()}", "elf", "lumen",
                  lambda vm, lod, k=k, n=n, hmin=hmin, hmax=hmax, curl=curl, w=w, sh=sh, R_=R_: G.grass_tuft(vm, lod, 1730 + ord(k), n, hmin, hmax, curl, w, sh, R_),
                  900, 1730 + ord(k), 0.6, 0.05, 1.5))
    add(_spec(f"{E}glow-fern", "Glow Fern", "elf", "lumen", lambda vm, lod: G.fern(vm, lod, 1741, 9, 0.9, 0.55, 0.55, 12, 1.0, W), 2200, 1741, 1.0, 0.06, 1.4))
    add(_spec(f"{E}spore-cap-a", "Spore Cap Mushrooms (cyan)", "elf", "lumen",
              lambda vm, lod: G.render_mushrooms(vm, lod, 1751, items, "mushrooms", [G.MG["glow"], G.MG["purple"], G.MG["glow"]], G.MG["stem"]), 1600, 1751, 0.9, 0.08, 1.8))
    add(_spec(f"{E}spore-cap-b", "Spore Cap Mushrooms (magenta and gold)", "elf", "lumen",
              lambda vm, lod: G.render_mushrooms(vm, lod, 1753, items, "mushroom red", [G.MR["red"], G.MR["brown"], G.MR["tan"]], G.MR["stem"]), 1600, 1753, 0.9, 0.08, 1.8))
    add(_spec(f"{E}glow-moss", "Glow Moss Patch", "elf", "lumen", G.render_moss, 1000, 1761, 1.4, 0.05, 1.3))
    add(_spec(f"{E}petal-litter", "Petal Litter", "elf", "lumen", lambda vm, lod: G.render_litter(vm, lod, 1771, "oak"), 1200, 1771, 1.4, 0.05, 1.2))
    add(_spec(f"{E}silver-roots", "Silver Root Patch", "elf", "lumen", G.render_roots, 1500, 1781, 1.6, 0.25))
    add(_spec(f"{E}starlight-vine-a", "Starlight Vine Wall Panel", "elf", "lumen", lambda vm, lod: G.render_ivy(vm, lod, 1791, "wall"), 1600, 1791, 2.0, 0.15))
    add(_spec(f"{E}starlight-vine-b", "Starlight Vine Hanging", "elf", "lumen", lambda vm, lod: G.render_ivy(vm, lod, 1793, "hang"), 1600, 1793, 2.0, 0.15))
    # ---- natural props and giants (second pass)
    for k, (sw, seed, n) in {"a": ([0, 10], 1801, 7), "b": ([10, 1, 0], 1803, 9)}.items():
        add(_spec(f"{E}ice-crystal-{k}", f"Ice Crystal Cluster {k.upper()}", "dwarf", "frost", lambda vm, lod, sw=sw, seed=seed, n=n: crystals(vm, lod, seed, sw, n, 0.5, 0.35, 0.9),
                  900, seed, 1.5, 0.1, 1.8))
    add(_spec(f"{E}ember-crystal", "Ember Crystal Cluster", "orc", "ash", lambda vm, lod: crystals(vm, lod, 1811, [0, 1, 10], 8, 0.5, 0.3, 0.8), 900, 1811, 1.5, 0.1, 1.8))
    add(_spec(f"{E}moonstone-crystal", "Moonstone Crystal Cluster", "elf", "lumen", lambda vm, lod: crystals(vm, lod, 1821, [0, 1, 2], 8, 0.5, 0.35, 0.9), 900, 1821, 1.5, 0.1, 1.8))
    for k in ("a", "b"):
        add(_spec(f"{E}snow-pile-{k}", f"Snow Pile {k.upper()}", "dwarf", "frost", lambda vm, lod, k=k: snow_pile(vm, lod, 1831 + ord(k)), 700, 1831 + ord(k), 2.0, 0.08, 2.0))
    gl = TR.oak_params(seed=367, h=12.0, tr0=1.7, tr1=0.5, flare=0.9, taper=0.5, nlimbs=8, fork=0.42, rise=42, limb_len=5.2, crown_R=3.6, nleaves=40, leaf_len=1.1,
                       roots=9, wobble=0.35, lean=(0.5, 0.3, 0), leaders=[(0.6, 0.6, 52, 6.0)], cells=["leaf light", "leaf oak"], tints=[W, W], bark="bark oak",
                       core=0.72, shell=0.72)
    gs = _spec(f"{E}giant-lumen-tree", "Giant Lumen Tree", "elf", "lumen", lambda vm, lod: TR.render_broadleaf(vm, gl, lod), 3800, 367, 8.0, 0.4, 1.25, collide=TR.trunk_hull(gl))
    gs["allow_wide"] = True
    add(gs)
    # ---- third pass: giant mushrooms, water plants, spikes, sapling
    gm = [(0, 0, 0.55, 1.3, 0.5), (0.9, 0.3, 0.35, 0.85, 2.4), (-0.7, 0.6, 0.4, 0.95, 4.0)]
    add(_spec(f"{E}giant-mushroom-a", "Giant Spore Mushrooms (cyan)", "elf", "lumen",
              lambda vm, lod: G.render_mushrooms(vm, lod, 1901, gm, "mushrooms", [G.MG["glow"]], G.MG["stem"], ground=False), 1600, 1901, 2.0, 0.1, 2.4))
    add(_spec(f"{E}giant-mushroom-b", "Giant Spore Mushrooms (violet)", "elf", "lumen",
              lambda vm, lod: G.render_mushrooms(vm, lod, 1903, gm, "mushrooms", [G.MG["purple"]], G.MG["pale"], ground=False), 1600, 1903, 2.0, 0.1, 2.4))
    add(_spec(f"{E}giant-mushroom-stone", "Giant Stone Cap Mushrooms", "dwarf", "frost",
              lambda vm, lod: G.render_mushrooms(vm, lod, 1905, gm, "mushroom red", [G.MR["brown"], G.MR["tan"]], G.MR["stem"], ground=False), 1600, 1905, 2.0, 0.1, 2.4))
    add(_spec(f"{E}silver-reeds", "Silver Reeds", "elf", "lumen", lambda vm, lod: G.render_reeds(vm, lod, 713, 1.25, 12), 1800, 713, 1.2, 0.05))
    add(_spec(f"{E}ember-reeds", "Ember Reeds (lava pools)", "orc", "ash", lambda vm, lod: G.render_reeds(vm, lod, 712, 0.7, 19), 1800, 712, 1.2, 0.05))
    add(_spec(f"{E}moon-lily-pads", "Moon Lily Pads", "elf", "lumen", lambda vm, lod: G.render_lilypads(vm, lod, 733), 1200, 733, 2.0, 0.05, 1.3))
    add(_spec(f"{E}bone-thorns", "Bone Thorn Spikes", "orc", "ash", lambda vm, lod: crystals(vm, lod, 1911, [7, 11, 7], 11, 0.6, 0.6, 1.5, 0.45), 900, 1911, 1.5, 0.1, 1.8))
    q = dict(TR.SAPLING_SPRUCE, snow=False, tint="#FFFFFF", seed=209, h=3.4, rb=0.7, tiers=5, spikes=6, zb=1.1)
    add(_spec(f"{E}sapling-pine", "Mountain Pine Sapling", "dwarf", "frost", lambda vm, lod: TR.render_conifer(vm, q, lod), 1200, q["seed"], 1.0, 0.08))
    return R
