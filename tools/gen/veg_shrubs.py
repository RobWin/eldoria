"""Vegetation kit, shrubs: berry bush, hazel, bramble, heather, holly, each in three sizes/variants.
Same leaf-polygon-on-core-blob technique as the trees; LOD1 = core blobs, LOD2 = icosahedra. No collision."""
from __future__ import annotations

import math
import random

from mathutils import Vector as V

import veg_lib as VL
import veg_plants as P
import veg_trim as T
from veg_lib import UP, WHITE, hexlin, jit, ico, leaf, ribbon, tube
from veg_trees import leaf_cluster, blob_cluster, unit_in_cone, rot_z


def bush_skeleton(p):
    rnd = random.Random(p["seed"])
    stems, clusters = [], []
    n = p["stems"]
    for i in range(n):
        a = i * 2.39996 + rnd.uniform(-0.3, 0.3)
        d = V((math.cos(a), math.sin(a), 0))
        r0 = rnd.uniform(0, p["spread"] * 0.18)
        base = d * r0
        reach = p["spread"] * rnd.uniform(0.45, 1.0)
        top = d * reach + V((0, 0, p["h"] * rnd.uniform(0.62, 1.0)))
        pts = [base, base + d * (reach * 0.25) + V((0, 0, top.z * 0.5)), base.lerp(top, 0.75) + V((0, 0, top.z * 0.12)), top]
        stems.append((pts, [p["stem_r"], p["stem_r"] * 0.8, p["stem_r"] * 0.55, 0.02]))
        clusters.append((top + V((0, 0, p["R"] * 0.1)), p["R"] * rnd.uniform(0.85, 1.1)))
    clusters.append((V((0, 0, p["h"] * 0.55)), p["R"] * 1.15))
    return stems, clusters, rnd


def render_bush(vm, p, lod):
    stems, clusters, rnd = bush_skeleton(p)
    rnd2 = random.Random(p["seed"] * 3 + 5)
    cc = V((0, 0, p["h"] * 0.45))
    if lod < 2:
        for pts, rad in stems:
            tube(vm, pts, rad, (6, 4)[lod], p.get("bark", "bark oak"), 1e9, WHITE, None, tip=True)
    for pos, R in clusters:
        if lod == 0:
            leaf_cluster(vm, pos, R, rnd2, p["cells"], p["tints"], max(6, int(p["nleaves"] * (R / p["R"]) ** 2)), p["leaf_len"], p.get("squash", 0.85), cc,
                         "ovate" if p.get("round") else "diamond", 0.1, widths=p.get("leaf_w", 0.62), core=p.get("core", 0.8), diamond=not p.get("round"))
            for _ in range(p.get("fruit", 0)):
                d = unit_in_cone(rnd2, 0.2, -0.7)
                c = V(pos) + V((d.x * R * 0.95, d.y * R * 0.95, d.z * R * 0.8))
                for j in range(p.get("fruit_group", 1)):
                    cj = c + V((rnd2.uniform(-1, 1), rnd2.uniform(-1, 1), rnd2.uniform(-1, 1))) * (0.07 if p.get("fruit_group", 1) > 1 else 0.0)
                    P.berry(vm, cj, p.get("fruit_r", 0.07), p["fruit_color"], rnd2)
        else:
            blob_cluster(vm, pos, R, rnd2, p["cells"][0], tuple(x * 0.85 for x in p["tints"][0]), 1 if lod == 1 else 0, p.get("squash", 0.85), 0.2, cc)


def render_hazel(vm, p, lod):
    """Hazel: an upright fountain of arching stems with big round leaves and a few yellow catkins."""
    render_bush(vm, p, lod)
    if lod == 0:
        rnd = random.Random(p["seed"] + 9)
        for _ in range(p.get("catkins", 8)):
            a = rnd.uniform(0, 6.28)
            x, y = math.cos(a) * p["spread"] * rnd.uniform(0.4, 1.0), math.sin(a) * p["spread"] * rnd.uniform(0.4, 1.0)
            z = p["h"] * rnd.uniform(0.55, 0.95)
            ribbon(vm, [V((x, y, z)), V((x, y, z - 0.07)), V((x, y, z - 0.15)), V((x, y, z - 0.21))], [0.04, 0.045, 0.04, 0.0], "palette",
                   T.swatch(4, 8), hexlin("#E6D77A"), face=V((math.cos(a), math.sin(a), 0)), double=True)


def render_bramble(vm, p, lod):
    """Bramble: arching thorny canes bearing leaf clusters, white flowers and blackberries."""
    rnd = random.Random(p["seed"])
    rnd2 = random.Random(p["seed"] * 5 + 1)
    n = p["canes"]
    cc = V((0, 0, p["h"] * 0.4))
    for i in range(n):
        a = i * 2.39996 + rnd.uniform(-0.3, 0.3)
        d = V((math.cos(a), math.sin(a), 0))
        reach = p["spread"] * rnd.uniform(0.6, 1.0)
        h = p["h"] * rnd.uniform(0.7, 1.15)
        pts = []
        for k in range(6):
            t = k / 5
            pts.append(d * (reach * t) + V((0, 0, h * math.sin(math.pi * (0.1 + 0.9 * t) * 0.75) * (1.0 - 0.55 * t * t))))
        pts[0] = V((d.x * 0.05, d.y * 0.05, 0.0))
        rad = [0.05 * (1 - k / 7) + 0.012 for k in range(6)]
        if lod < 2:
            tube(vm, pts, rad, (5, 4)[lod], "bark dead", 1e9, hexlin("#C09A7A"), None, tip=True)
        for k in (2, 3, 4, 5):
            pos = pts[k]
            if lod == 0:
                leaf_cluster(vm, pos + V((0, 0, 0.08)), p["R"] * (0.95 - 0.1 * (k - 2)), rnd2, p["cells"], p["tints"], p["nleaves"], p["leaf_len"], 0.7, cc, "diamond",
                             0.15, widths=0.7, core=0.62)
            elif k % 2 == 1:
                blob_cluster(vm, pos, p["R"] * 0.9, rnd2, p["cells"][0], tuple(x * 0.85 for x in p["tints"][0]), 1 if lod == 1 else 0, 0.7, 0.2, cc)
        if lod == 0:
            for k in (3, 4, 5):
                if rnd2.random() < 0.8:
                    c = pts[k] + V((rnd2.uniform(-1, 1), rnd2.uniform(-1, 1), -0.05)) * 0.14
                    if rnd2.random() < p.get("berry_share", 0.7):
                        for j in range(3):
                            P.berry(vm, c + V((rnd2.uniform(-1, 1), rnd2.uniform(-1, 1), rnd2.uniform(-1, 1))) * 0.045, 0.055, p["fruit_color"], rnd2)
                    else:
                        P.petal_ring(vm, c, 5, 0.07, 0.06, UP, 0.55, 0, WHITE, rnd2, 0.1, double=True)
                        P.berry(vm, c + V((0, 0, 0.012)), 0.02, 8, rnd2)


def render_heather(vm, p, lod):
    """Heather: a low mat of green wiry stems topped by many small spikes of purple/pink bells."""
    rnd = random.Random(p["seed"])
    n = p["mounds"]
    for m in range(n):
        a = m * 2.39996
        c = V((math.cos(a), math.sin(a), 0)) * (p["spread"] * 0.45 if m else 0.0)
        R = p["R"] * (1.0 if m == 0 else rnd.uniform(0.55, 0.8))
        P.mound(vm, c + V((0, 0, 0.0)), R, p["h"] * 0.85, rnd, "moss clover", (0, 0, 1, 1), hexlin("#A9BE86"), 1 if lod < 2 else 0, 0.16)
        if lod == 2:
            continue
        for k in range(p["spikes"] if lod == 0 else p["spikes"] // 3):
            ang = rnd.uniform(0, 6.28)
            rr = R * math.sqrt(rnd.uniform(0.02, 0.9))
            base = c + V((math.cos(ang) * rr, math.sin(ang) * rr, p["h"] * 0.55 * (1 - (rr / R) ** 2 * 0.6)))
            hh = p["h"] * rnd.uniform(0.3, 0.55)
            tilt = V((rnd.uniform(-0.2, 0.2), rnd.uniform(-0.2, 0.2), 0))
            top = base + V((0, 0, hh)) + tilt * hh
            tint = jit(rnd, WHITE, 0.1, rnd.uniform(0.85, 1.05))
            P.stem(vm, base, top, 0.008, 0.006, sides=3, segs=1, col=hexlin("#9AAE70"))
            # spike = elongated closed cone of bells
            prof = [(0.0, 0.0), (0.03, 0.3 * hh * 0.5), (0.02, 0.8 * hh * 0.5), (0.0, 1.0 * hh * 0.5)]
            VL.lathe(vm, [(r, z * 1.0) for r, z in prof], 4, top - V((0, 0, hh * 0.35)) , "palette", T.swatch(4, p["color"]), "cyl", tint)


def render_holly(vm, p, lod):
    render_bush(vm, p, lod)


def shrub_set():
    green = [hexlin("#F2F6E4"), hexlin("#E4F0D0")]
    R = {}
    # berry bush: red / blue-black / orange berries, three sizes
    for k, (h, spread, seed, fc, nm) in {"a": (0.95, 0.8, 501, 0, "red"), "b": (1.25, 1.0, 503, 1, "blue-black"), "c": (1.6, 1.3, 507, 2, "orange")}.items():
        R[f"env-veg-berry-bush-{k}"] = dict(kind="bush", name=f"Berry Bush {k.upper()} ({nm} berries)", realm="human", max=3000,
                                            p=dict(seed=seed, stems=5 + (k == "c") * 2, spread=spread, h=h, R=h * 0.62, stem_r=0.035, cells=["leaf light", "leaf oak"],
                                                   tints=[hexlin("#F6FFD6"), hexlin("#EEF8D0")], nleaves=34, leaf_len=0.36, squash=0.85, fruit=3, fruit_group=3, fruit_r=0.05, fruit_color=fc))
    for k, (h, spread, seed) in {"a": (2.2, 1.4, 521), "b": (2.9, 1.8, 523), "c": (3.6, 2.2, 527)}.items():
        R[f"env-veg-hazel-{k}"] = dict(kind="hazel", name=f"Hazel {k.upper()}", realm="human", max=3000,
                                       p=dict(seed=seed, stems=6 + (k != "a"), spread=spread, h=h, R=h * 0.36, stem_r=0.06, cells=["leaf light", "leaf oak"], round=True,
                                              tints=[hexlin("#F2FFDA"), hexlin("#E4F4C8")], nleaves=34, leaf_len=0.55, leaf_w=0.85, squash=0.8, catkins=8, core=0.8))
    for k, (h, spread, seed, canes) in {"a": (0.9, 1.1, 541, 5), "b": (1.3, 1.5, 543, 6), "c": (1.7, 1.9, 547, 7)}.items():
        R[f"env-veg-bramble-{k}"] = dict(kind="bramble", name=f"Bramble {k.upper()}", realm="human", max=3000,
                                         p=dict(seed=seed, canes=canes, spread=spread, h=h, R=0.38 + 0.08 * (k == "c"), cells=["leaf oak", "leaf light"],
                                                tints=[hexlin("#E8F2D2"), hexlin("#DFEFC0")], nleaves=14, leaf_len=0.3, fruit_color=1, berry_share=0.7))
    for k, (R_, h, spread, seed, col, mounds, spikes) in {"a": (0.8, 0.36, 0.9, 561, 4, 2, 40), "b": (1.0, 0.42, 1.1, 563, 5, 3, 30), "c": (0.65, 0.3, 0.7, 567, 11, 2, 34)}.items():
        R[f"env-veg-heather-{k}"] = dict(kind="heather", name=f"Heather {k.upper()}", realm="dwarf", max=2200,
                                         p=dict(seed=seed, R=R_, h=h, spread=spread, color=col, mounds=mounds, spikes=spikes))
    for k, (h, spread, seed) in {"a": (1.6, 0.9, 581), "b": (2.3, 1.2, 583), "c": (3.2, 1.6, 587)}.items():
        R[f"env-veg-holly-{k}"] = dict(kind="holly", name=f"Holly {k.upper()}", realm="human", max=3400,
                                       p=dict(seed=seed, stems=5 + (k != "a"), spread=spread, h=h, R=h * 0.42, stem_r=0.05, cells=["leaf oak"],
                                              tints=[hexlin("#9FB98A"), hexlin("#8DAA7C")], nleaves=44, leaf_len=0.36, leaf_w=0.7, squash=0.95, fruit=6,
                                              fruit_group=2, fruit_r=0.05, fruit_color=3, core=0.82))
    return R


MAKERS = {"bush": render_bush, "hazel": render_hazel, "bramble": render_bramble, "heather": render_heather, "holly": render_holly}


def registry():
    out = {}
    for id_, d in shrub_set().items():
        fn = MAKERS[d["kind"]]
        p = d["p"]
        out[id_] = dict(id=id_, name=d["name"], realm=d["realm"], make=(lambda vm, lod, fn=fn, p=p: fn(vm, p, lod)), max_tris=d["max"], collide=None,
                        xy_tol=max(2.0, p.get("spread", 1.0) * 0.8), embed=0.12, seed=p["seed"])
    return out
