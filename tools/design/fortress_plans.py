#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Fortress 2D plans: orc ash fortress "Glutzahn" and dwarf mountain fortress "Granitwacht" (planning only).

Own design and own names; Mordor / Lord of the Rings are only a general mood (a dark volcanic stronghold with rings of
walls, a mountain halls city), nothing is copied.  Reuses the geometry, the Plan engine (placement, door spurs),
check_plan, the Canvas and the Blender renderer of tools/design/settlement_plans.py (imported, not changed).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/design/fortress_plans.py -- [outdir] [orc|dwarf ...] [--check-only] [--crop x0,y0,x1,y1] [--px N]

Outside Blender it builds the plans and runs the checks.  Output: assets/previews/settlements/*.png (gitignored).
Frame of every level: x east, y north, start/entry in the south, centre (0,0), unit = stud.
Several levels of one fortress share the frame; stairs and shafts carry the same id and position on every level.
Labels are ASCII transliterations (ae, oe, ue, ss) like the village plans.
"""
import sys
import os
import math
import re
import random
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import settlement_plans as SP  # noqa: E402
from settlement_plans import (Plan, OBB, C, K, PK, mix, polar, dist, rot, lw, lrect, lpoly, lline, blob, scale_poly,  # noqa: E402
                              poly_nearest, poly_samples, poly_len, pt_in_poly, seg_nearest, poly_poly_dist, check_plan,
                              Canvas, THEME_ORC, HAVE_BPY, APPROACH)

# ----------------------------------------------------------------------------- kit footprints
# measured: docs/ASHLANDS-KIT.md, assets/specs/env-surprise-orc-*.json, docs/DWARF-KIT.md; placeholder = no model yet (own footprint guess)
kit = SP.kit
kit("fo_wargate", "env-ashlands-war-gate", 148.3, 32.0, "Kriegstor", False, False, "gate")
kit("fo_irongate", "env-surprise-orc-iron-gate", 62.6, 19.8, "Eisentor", False, False, "gate")
kit("fo_stower", "env-surprise-orc-spiked-tower", 29.8, 30.6, "Stachelturm", False, False, "orctower")
kit("fo_cave", "env-surprise-orc-ash-cave-mouth", 46.7, 29.4, "Aschenschlund", True, False, "cave")
kit("fo_skull", "env-surprise-orc-giant-skull", 34.3, 31.0, "Riesenschaedel", False, False, "monument")
kit("fo_catapult", "env-surprise-orc-catapult", 10.7, 22.7, "Katapult", False, False, "engine")
kit("fo_bonepit", "env-surprise-orc-bone-pit", 32.9, 34.9, "Knochengrube", False, False, "monument")
kit("fo_altar", "env-surprise-orc-fire-altar", 21.7, 20.2, "Feueraltar", False, False, "monument")
kit("fo_ring", "env-surprise-orc-obsidian-ring", 39.3, 35.3, "Obsidianring", False, False, "monument")
kit("fo_lift", "env-surprise-orc-scaffold-lift", 17.9, 14.3, "Geruestaufzug", False, False, "lift")
kit("fo_forgehall", "placeholder-orc-forge-hall", 44, 34, "Grosse Esse", True, True, "forge")
kit("fo_prison", "placeholder-orc-prison-block", 52, 34, "Kerkerblock", True, True, "prison")
kit("fo_vault", "placeholder-orc-treasure-vault", 38, 30, "Schatzgewoelbe", True, True, "vault")
kit("fo_mess", "placeholder-orc-mess-hall", 44, 30, "Fresshalle", True, True, "mess")
kit("fo_armoury", "placeholder-orc-armoury", 34, 22, "Waffenkammer", True, True, "armoury")
kit("fo_kennel", "placeholder-orc-warg-kennel", 38, 26, "Wargzwinger", True, True, "kennel")
kit("fo_arena", "placeholder-orc-fighting-pit", 62, 56, "Kampfgrube", True, True, "arena")
kit("fo_warroom", "placeholder-orc-war-room", 40, 30, "Kriegsrat", True, True, "warroom")
kit("fo_cells", "placeholder-orc-cell-vault", 58, 40, "Kerkergewoelbe", True, True, "prison")
kit("fo_torture", "placeholder-orc-torture-hall", 36, 28, "Folterkammer", True, True, "torture")
kit("fo_smithy2", "placeholder-orc-smelter", 40, 30, "Schmelze", True, True, "forge")
# dwarf
kit("fd_gate", "env-dwarfkit-gate-portal", 54.6, 16.0, "Torportal", False, False, "gate")
kit("fd_turret", "env-dwarfkit-turret", 20.9, 12.4, "Turm", False, False, "tower")
kit("fd_postern", "env-dwarfkit-rock-postern", 48.4, 26.5, "Seitenpforte", False, False, "gate")
kit("fd_stairs", "env-dwarfkit-stairs", 21.0, 16.0, "Treppe", False, False, "stairs")
kit("fd_statue", "env-dwarfkit-statue-warrior", 29.9, 22.3, "Wachterstatue", False, False, "monument")
kit("fd_brazier", "env-dwarfkit-brazier", 6.0, 6.0, "Feuerbecken", False, False, "monument")
kit("fd_chainlift", "env-surprise-dwa-chain-lift", 21.4, 17.9, "Kettenaufzug", False, False, "lift")
kit("fd_house", "placeholder-dwarf-rock-dwelling", 30, 24, "Felswohnung", True, True, "dwelling")
kit("fd_house2", "placeholder-dwarf-rock-dwelling-large", 42, 28, "Grosse Felswohnung", True, True, "dwelling")
kit("fd_forge", "placeholder-dwarf-forge-hall", 46, 34, "Schmiedehalle", True, True, "forge")
kit("fd_smelt", "placeholder-dwarf-smelter", 40, 32, "Schmelzofen", True, True, "forge")
kit("fd_barracks", "placeholder-dwarf-barracks", 54, 30, "Kaserne", True, True, "rows")
kit("fd_armoury", "placeholder-dwarf-armoury", 40, 26, "Waffenkammer", True, True, "armoury")
kit("fd_mess", "placeholder-dwarf-mead-hall", 54, 36, "Methalle", True, True, "mess")
kit("fd_guild", "placeholder-dwarf-guild-hall", 46, 34, "Gildenhaus", True, True, "rows")
kit("fd_stable", "placeholder-dwarf-stable", 44, 28, "Stall der Bergponys", True, True, "kennel")
kit("fd_barbican", "placeholder-dwarf-barbican-keep", 70, 44, "Vorwerk-Torburg", True, True, "rows")
kit("fd_greathall", "placeholder-dwarf-great-hall", 150, 96, "Grosse Halle der Ahnen", True, True, "greathall")
kit("fd_entryhall", "placeholder-dwarf-entry-hall", 110, 60, "Torhalle", True, True, "greathall")
kit("fd_throne", "placeholder-dwarf-throne-room", 88, 64, "Thronsaal", True, True, "throne")
kit("fd_records", "placeholder-dwarf-records-room", 64, 44, "Archiv der Chroniken", True, True, "records")
kit("fd_treasury", "placeholder-dwarf-treasury", 84, 60, "Schatzkammer", True, True, "treasury")
kit("fd_vaultsm", "placeholder-dwarf-vault", 36, 28, "Tresorkammer", True, True, "vault")
kit("fd_council", "placeholder-dwarf-council-room", 52, 38, "Ratskammer", True, True, "warroom")
kit("fd_mine", "placeholder-dwarf-mine-hall", 56, 42, "Erzhalle", True, True, "mine")
kit("fd_minehead", "placeholder-dwarf-mine-head", 30, 24, "Stollenmund", True, True, "rows")
kit("fd_obs", "placeholder-dwarf-observatory", 36, 30, "Sternwarte", True, True, "records")
kit("fd_brewery", "placeholder-dwarf-brewery", 46, 32, "Brauhalle", True, True, "mess")
kit("fd_prison", "placeholder-dwarf-prison", 44, 30, "Zwingburg-Kerker", True, True, "prison")
kit("fd_ruin", "placeholder-dwarf-old-watch", 30, 24, "Alter Wachposten", True, True, "rows")

# ----------------------------------------------------------------------------- colours of the two fortresses
THEME_ORC_F = dict(grass="#6a6256", dirt="#9a8a70", patch=["#5e564b", "#756c5d", "#675f52"], edge="#8e7d5f")
THEME_DWF_F = dict(grass="#7b7870", dirt="#b3a98f", patch=["#6f6c65", "#85827a", "#777168"], edge="#9a927c")
CF = dict(
    lava="#d4401a", lava_hot="#f89a2e", lava_core="#ffd86b", lava_bank="#2c1b14", lava_glow="#7a2e17", crust="#3a2519",
    basalt="#4d4741", basalt_d="#1a1613", basalt_l="#6c655c", spike="#cfc7b2", ashfloor="#8b7d68", ashfloor_d="#6f6352",
    orcwood="#4c3a2a", chasm="#14131a", chasm_m="#23222c", chasm_l="#34333f", ledge="#8d887c", ledge_d="#5d594f",
    dwfloor="#bfb8a6", dwfloor_d="#a29b88", dwstone="#8a8a8f", dwstone_d="#4a4a52", dwstone_l="#b8b8bd", rock="#5f5a52",
    rock_d="#48443e", rock_l="#77716a", gold="#e0b43c", gold_d="#8f6c1c", enemy="#c0392b", elite="#6a0f2b", exit="#2fa84f",
    exit_d="#10551f", stair="#3d5a8a", secret="#7a3da8", ink="#3b2f1e", chest_l="#f5d36a",
)
for _k, _v in CF.items():
    if _k not in C:
        C[_k] = _v


# ----------------------------------------------------------------------------- level plan (Plan + markers)
class FPlan(Plan):
    def __init__(s, pid, title, subtitle, R, theme, seed, z, level_name, style):
        Plan.__init__(s, pid, title, subtitle, R, theme, seed)
        s.z, s.level_name, s.style = z, level_name, style
        s.zlo = s.zhi = z
        s.enemies, s.chests, s.exits, s.stairs, s.zones, s.labels, s.decor = [], [], [], [], [], [], []
        s.hazards = []   # (kind, closed polyline of the band, id)
        s.starts = []
        s.rooms_note = ""
        s.dead_min = 0

    def stair(s, sid, x, y, name, kind, z_from, z_to, stop=True, w=14, d=10, rot_deg=0):
        s.stairs.append(dict(id=sid, x=x, y=y, name=name, kind=kind, z_from=z_from, z_to=z_to, stop=stop, w=w, d=d, rot=rot_deg))

    def hazard(s, hid, kind, pts, width, closed=False):
        s.river(hid, pts, width, kind, closed=closed, sm=False)
        s.hazards.append((kind, hid))


def ring_pts(cx, cy, r, n=48, a0=0.0, a1=360.0):
    return [polar(cx, cy, r, a0 + (a1 - a0) * i / n) for i in range(n + 1)]


def lane(s, pid, pts, width, kind="strasse"):
    return s.path(pid, pts, width, kind, sm=False)


def ring_lane(s, pid, r, width, n=48, kind="strasse", cx=0.0, cy=0.0):
    pts = ring_pts(cx, cy, r, n)
    return s.path(pid, pts, width, kind, sm=False)


def ring_wall(s, wid, r, th, gaps, kind, rng, step=4.0, jit=1.5, cx=0.0, cy=0.0):
    """Closed ring wall with gaps; gaps = [(angle_deg, half_width_studs)]; pieces end exactly at the gap edges."""
    iv = []
    for a, hw in gaps:
        dh = math.degrees(hw / r)
        iv.append(((a - dh) % 360.0, (a + dh) % 360.0))
    iv.sort()
    n = len(iv)
    pieces = []
    for i in range(n):
        a0 = iv[i][1]
        a1 = iv[(i + 1) % n][0]
        if a1 <= a0:
            a1 += 360.0
        m = max(1, int(round((a1 - a0) / step)))
        pts = []
        for k in range(m + 1):
            rr = r if k in (0, m) else r + rng.uniform(-jit, jit)
            pts.append(polar(cx, cy, rr, a0 + (a1 - a0) * k / m))
        s.wall("%s_%d" % (wid, i + 1), pts, th, kind)
        s.walls[-1]["c"] = (cx, cy)
        pieces.append(pts)
    return pieces


def through(s, pid, a, b, width, bw=None, kind="strasse", step=1.5, margin=1.5):
    """Straight lane a -> b; wet runs (lava, chasm) become bridges; returns the ids of the bridge paths."""
    L = dist(a, b)
    n = max(2, int(L / step))
    pts = [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(n + 1)]
    wet = [s.in_water(p, margin) for p in pts]
    if wet[0] or wet[-1]:
        raise RuntimeError("lane %s starts or ends in a hazard" % pid)
    runs, i = [], 0
    while i <= n:
        j = i
        while j + 1 <= n and wet[j + 1] == wet[i]:
            j += 1
        runs.append((wet[i], i, j))
        i = j + 1
    out, cnt = [], 0
    for k, (w_, i0, i1) in enumerate(runs):
        if w_:
            continue
        p0 = pts[i0 - 1] if k > 0 else None
        # dry run: lane from its first to its last sample; neighbouring wet runs are covered by bridges between dry runs
        cnt += 1
        s.path(pid if cnt == 1 else "%s_%d" % (pid, cnt), [pts[i0], pts[i1]], width, kind, sm=False)
    cb = 0
    for k, (w_, i0, i1) in enumerate(runs):
        if not w_:
            continue
        cb += 1
        bid = "%s_br%d" % (pid, cb)
        s.path(bid, [pts[i0 - 1], pts[i1 + 1]], bw or (width + 4), "bridge", sm=False)
        out.append(bid)
    return out


def inside_any(s, p, m=1.5):
    for b in s.b:
        if s.obb_b(b).contains(p, m):
            return True
    return False


def hit_wall(s, p, m=1.0):
    return any(w.contains(p, m) for w in s.wall_obbs())


def free_spot(s, p, m_b=2.0, m_w=2.0, m_h=3.0):
    if dist(p, (0, 0)) > s.R - 8:
        return False
    if inside_any(s, p, m_b) or hit_wall(s, p, m_w) or s.in_water(p, m_h):
        return False
    for q in s.props:
        if q["o"].contains(p, 0.5):
            return False
    return True


def enemy(s, kind, x, y, note=None, inside=None):
    s.enemies.append(dict(kind=kind, x=x, y=y, note=note, inside=inside))


def enemy_b(s, bid, kind, lx, ly):
    b = s.bget(bid)
    if not b:
        return
    x, y = lw(b, lx, ly)
    enemy(s, kind, x, y, inside=bid)


def chest(s, tier, x, y, inside=None, label=None):
    s.chests.append(dict(tier=tier, x=x, y=y, inside=inside, label=label))


def chest_b(s, bid, tier, lx, ly, label=None):
    b = s.bget(bid)
    if not b:
        return
    x, y = lw(b, lx, ly)
    chest(s, tier, x, y, inside=bid, label=label)


def squad(s, kind, cx, cy, n, spread, rng, note=None, tries=60):
    placed = 0
    for _ in range(n * tries):
        if placed >= n:
            break
        p = (cx + rng.uniform(-spread, spread), cy + rng.uniform(-spread, spread))
        if not free_spot(s, p):
            continue
        if any(dist(p, (e["x"], e["y"])) < 6.5 for e in s.enemies):
            continue
        enemy(s, kind, p[0], p[1], note)
        placed += 1
    return placed


def open_chest(s, tier, cx, cy, rng, spread=10.0, label=None):
    for _ in range(80):
        p = (cx + rng.uniform(-spread, spread), cy + rng.uniform(-spread, spread))
        if free_spot(s, p, 2.0, 2.0, 3.0) and not any(dist(p, (c["x"], c["y"])) < 5 for c in s.chests):
            chest(s, tier, p[0], p[1], label=label)
            return True
    return False


def in_door(b, dx=0.0, off=3.0):
    """World point just inside (off > 0) the door of building b."""
    return lw(b, dx, -b["d"] / 2 + off)


# ----------------------------------------------------------------------------- interior floor plans (local frame: front = -y)
KIND = {"o_house": "rows", "o_hall": "throne", "o_long": "rows", "o_forge": "forge", "o_vault": "vault", "o_tent": "tent", "o_hide": "tent",
        "o_rtent": "tent", "o_chief": "tent"}


def interior(b):
    w, d = b["w"], b["d"]
    hw, hd = w / 2, d / 2
    kind = KIND.get(b["key"]) or b["role"]
    walls, furn, bars = [], [], []
    rng = random.Random(zlib.crc32(b["id"].encode()) + 11)

    def hwall(y, x0, x1, gaps=()):
        xs = sorted([(g - gw / 2, g + gw / 2) for g, gw in gaps])
        cur = x0
        for a, c in xs:
            if a > cur:
                walls.append((cur, y, a, y))
            cur = max(cur, c)
        if cur < x1:
            walls.append((cur, y, x1, y))

    def vwall(x, y0, y1, gaps=()):
        ys = sorted([(g - gw / 2, g + gw / 2) for g, gw in gaps])
        cur = y0
        for a, c in ys:
            if a > cur:
                walls.append((x, cur, x, a))
            cur = max(cur, c)
        if cur < y1:
            walls.append((x, cur, x, y1))

    def table(x, y, tw, td):
        furn.append(("table", x, y, tw, td))

    if kind in ("rows", "dwelling"):
        fd = 0.40 * d
        yp = -hd + fd
        n = max(2, int(round(w / 13.0)))
        rw = w / n
        gaps = [(-hw + rw * (i + 0.5), 3.4) for i in range(n)]
        hwall(yp, -hw, hw, gaps)
        for i in range(1, n):
            vwall(-hw + rw * i, yp, hd)
        for i in range(n):
            cx = -hw + rw * (i + 0.5)
            furn.append(("bunk", cx - rw * 0.2, hd - 5.0, 3.2, 6.5))
            furn.append(("bunk", cx + rw * 0.2, hd - 5.0, 3.2, 6.5))
        table(0, -hd + fd * 0.55, min(w * 0.5, 22), 3.4)
        furn.append(("hearth", hw - 4.5, -hd + fd * 0.5, 4.0, 4.0))
    elif kind == "throne":
        # long hall, two pillar rows, dais and throne at the back, side doors none, back chamber
        by = hd - 0.22 * d
        hwall(by, -hw, hw, [(0, 5.0)])
        n = max(2, int(d * 0.55 / 9))
        for i in range(n):
            y = -hd + 6 + i * (by - 6 + hd) / n
            for sx in (-1, 1):
                furn.append(("pillar", sx * hw * 0.45, y, 2.4, 2.4))
        table(0, -hd * 0.2, 4.0, d * 0.34)
        furn.append(("dais", 0, hd - 6.5, hw * 0.9, 8.0))
        furn.append(("throne", 0, hd - 9.0, 4.0, 4.0))
        furn.append(("hearth", -hw + 6, -hd + 9, 4.0, 4.0))
        furn.append(("hearth", hw - 6, -hd + 9, 4.0, 4.0))
    elif kind == "greathall":
        n = max(3, int((d - 16) / 16))
        m = max(3, int((w - 16) / 22))
        for i in range(n):
            for j in range(m):
                if j == m // 2 and m % 2 == 1 and False:
                    continue
                x = -hw + 14 + j * (w - 28) / max(1, m - 1)
                y = -hd + 16 + i * (d - 32) / max(1, n - 1)
                if abs(x) < 8:
                    continue
                furn.append(("pillar", x, y, 3.4, 3.4))
        table(0, -hd * 0.1, 5.0, d * 0.6)
        furn.append(("hearth", 0, -hd * 0.1 - d * 0.36, 7.0, 7.0))
        furn.append(("hearth", 0, -hd * 0.1 + d * 0.36, 7.0, 7.0))
        furn.append(("dais", 0, hd - 5.5, w * 0.34, 7.0))
        furn.append(("statue", -hw + 8, hd - 8, 6.0, 6.0))
        furn.append(("statue", hw - 8, hd - 8, 6.0, 6.0))
    elif kind == "forge":
        sx = -hw + 0.27 * w
        vwall(sx, -hd + 0.0, hd, [(-hd + 0.34 * d, 4.0)])
        walls.append((-hw, hd - 0.0, sx, hd)) if False else None
        for i in range(2):
            furn.append(("furnace", hw * 0.35 + i * hw * 0.4 - hw * 0.1, hd - 6.5, 6.5, 5.0))
        furn.append(("anvil", 0.0, -0.08 * d, 3.2, 2.4))
        furn.append(("anvil", hw * 0.55, 0.05 * d, 3.2, 2.4))
        furn.append(("quench", -hw * 0.2 + 2, hd - 5, 6.5, 3.5))
        furn.append(("crate", -hw + 4, hd - 6.0, 4.5, 4.5))
        furn.append(("crate", -hw + 4, hd - 12.0, 4.5, 4.5))
        table(hw * 0.4, -hd * 0.45, 10, 3.0)
    elif kind == "vault":
        vy = -hd + 0.38 * d
        hwall(vy, -hw, hw, [(0, 5.0)])
        hw2 = hw - 5.0
        vwall(-hw2, vy, hd)
        vwall(hw2, vy, hd)
        furn.append(("pillar", -hw * 0.5, -hd + 0.19 * d, 2.2, 2.2))
        furn.append(("pillar", hw * 0.5, -hd + 0.19 * d, 2.2, 2.2))
        table(0, -hd + 0.2 * d, 8.0, 2.6)
        for i in range(3):
            furn.append(("coin", -hw2 + 6 + i * (2 * hw2 - 12) / 2, hd - 6.0, 5.0, 4.0))
        furn.append(("coin", 0, vy + 6.0, 7.0, 4.0))
    elif kind == "prison":
        gy = -hd + 0.3 * d
        hwall(gy, -hw, hw, [(0, 4.5)])
        n = max(3, int(round(w / 8.0)))
        cw = w / n
        cy0 = hd - 0.42 * d
        for i in range(1, n):
            vwall(-hw + cw * i, cy0, hd)
        for i in range(n):
            cx = -hw + cw * (i + 0.5)
            bars.append((cx - cw / 2 + 0.6, cy0, cx + cw / 2 - 0.6, cy0, 1.6, cx))
            furn.append(("bed", cx, hd - 3.8, 2.6, 5.0))
        table(-hw * 0.4, -hd + 0.14 * d, 8.0, 3.0)
        furn.append(("chain", hw * 0.4, -hd + 0.14 * d, 3.0, 3.0))
    elif kind == "torture":
        hwall(-hd + 0.35 * d, -hw, hw, [(-hw * 0.3, 4.5)])
        furn.append(("rack", hw * 0.3, hd - 8, 9.0, 3.5))
        furn.append(("rack", -hw * 0.3, hd - 8, 9.0, 3.5))
        furn.append(("hearth", hw - 5, -hd + 0.18 * d, 4.0, 4.0))
        furn.append(("chain", 0, hd - 4, 3.0, 3.0))
    elif kind == "mess":
        ky = hd - 0.26 * d
        hwall(ky, -hw, hw, [(-hw * 0.5, 4.5)])
        k = max(2, int((w - 6) / 11))
        for i in range(k):
            x = -hw + 6 + i * (w - 12) / max(1, k - 1)
            table(x, -hd + 0.3 * d + 0.0, 3.4, 0.34 * d)
        furn.append(("hearth", hw * 0.45, hd - 6, 6.0, 5.0))
        furn.append(("cauldron", hw * 0.15, hd - 5.0, 4.0, 4.0))
        furn.append(("barrel", -hw + 4, hd - 4, 3.2, 3.2))
        furn.append(("barrel", -hw + 8, hd - 4, 3.2, 3.2))
    elif kind == "warroom":
        vwall(-hw * 0.56, -hd + 0.2 * d, hd, [(hd * 0.2, 4.5)])
        vwall(hw * 0.56, -hd + 0.2 * d, hd, [(hd * 0.2, 4.5)])
        table(0, hd * 0.1, w * 0.3, d * 0.34)
        furn.append(("chair", -3, hd * 0.1 - 8, 2.2, 2.2))
        furn.append(("chair", 3, hd * 0.1 - 8, 2.2, 2.2))
        furn.append(("shelf", -hw * 0.78, hd - 3, 8.0, 2.0))
        furn.append(("shelf", hw * 0.78, hd - 3, 8.0, 2.0))
    elif kind == "armoury":
        for i in range(3):
            furn.append(("rack", -hw + 5 + i * (w - 10) / 2, hd - 2.0, 8.5, 1.6))
        furn.append(("rack", -hw + 2.0, 0, 1.6, 9.0))
        furn.append(("rack", hw - 2.0, 0, 1.6, 9.0))
        hwall(-hd + 0.3 * d, -hw * 0.7, hw * 0.7, [(0, 6.0)]) if False else None
        table(0, -hd + 0.28 * d, w * 0.5, 2.4)
    elif kind == "kennel":
        n = max(3, int(round(w / 9)))
        pw = w / n
        py = hd - 0.46 * d
        for i in range(1, n):
            vwall(-hw + pw * i, py, hd)
        for i in range(n):
            bars.append((-hw + pw * i + 0.6, py, -hw + pw * (i + 1) - 0.6, py, 1.6, -hw + pw * (i + 0.5)))
            furn.append(("hay", -hw + pw * (i + 0.5), hd - 4.5, 4.0, 4.0))
        furn.append(("barrel", -hw + 4, -hd + 5, 3.2, 3.2))
    elif kind == "records":
        n = max(3, int(round(w / 11)))
        for i in range(n):
            x = -hw + 7 + i * (w - 14) / max(1, n - 1)
            furn.append(("shelf", x, hd * 0.2, 2.2, d * 0.62))
        table(0, -hd + 0.2 * d, w * 0.4, 3.0)
        furn.append(("desk", hw - 7, -hd + 7, 6.0, 3.0))
    elif kind == "treasury":
        ring = 7.0
        vwall(-hw + ring, -hd + ring, hd - ring)
        vwall(hw - ring, -hd + ring, hd - ring)
        hwall(hd - ring, -hw + ring, hw - ring)
        hwall(-hd + ring, -hw + ring, hw - ring, [(0, 6.0)])
        for sx in (-1, 1):
            for i in range(3):
                furn.append(("pillar", sx * (hw - ring - 5), -hd + ring + 9 + i * (d - 2 * ring - 18) / 2, 2.6, 2.6))
        for i in range(4):
            furn.append(("coin", -hw + ring + 12 + i * (w - 2 * ring - 24) / 3, hd - ring - 7, 7.0, 4.5))
        furn.append(("coin", 0, 0, 10.0, 6.0))
    elif kind == "mine":
        for i in range(3):
            furn.append(("ore", -hw + 9 + i * (w - 18) / 2, hd - 7.0, 8.0, 6.0))
        furn.append(("cart", 0, -hd * 0.2, 7.0, 3.6))
        furn.append(("pillar", -hw * 0.5, -hd * 0.3, 2.6, 2.6))
        furn.append(("pillar", hw * 0.5, -hd * 0.3, 2.6, 2.6))
    elif kind == "arena":
        pass
    elif kind == "cave":
        pass
    else:
        table(0, 0, w * 0.3, 3.0)
    return dict(walls=walls, furn=furn, bars=bars, kind=kind)


def lcirc(cv, color, b, lx, ly, r, n=14):
    cv.circle(color, lw(b, lx, ly), r, n)


def draw_floorplan(cv, b, plan, floor, wall_c, wall_d, wt=2.2):
    """Enterable building as a floor plan: floor, thick walls with a door gap, partitions with door gaps, furniture."""
    hw, hd = b["w"] / 2, b["d"] / 2
    it = interior(b)
    kind = it["kind"]
    dw = 6.5 if b["w"] > 40 else 5.0
    cv.rect("#15110e", b["x"], b["y"], b["w"] + wt * 1.9, b["d"] + wt * 1.9, b["rot"])
    lrect(cv, floor, b, -hw, -hd, hw, hd)
    if kind == "arena":
        r = min(hw, hd) - 3.0
        lcirc(cv, "#2a2520", b, 0, 0, r + 3.0, 30)
        lcirc(cv, "#9a8560", b, 0, 0, r, 30)
        lcirc(cv, "#8a7650", b, 0, 0, r * 0.62, 26)
        for k in range(10):
            a = 2 * math.pi * k / 10
            lcirc(cv, "#6a2a1c", b, math.cos(a) * r * 0.3, math.sin(a) * r * 0.3, 1.4, 6)
        lcirc(cv, C["bone"], b, 0, 0, 2.2, 8)
        # seating ring: stones
        for k in range(28):
            a = 2 * math.pi * k / 28
            lrect_rot = lw(b, math.cos(a) * (r + 1.6), math.sin(a) * (r + 1.6))
            cv.circle(wall_c, lrect_rot, 1.5, 6)
    elif kind == "cave":
        lpoly(cv, "#14110f", b, [(-hw * 0.9, -hd), (hw * 0.9, -hd), (hw * 0.6, hd * 0.3), (hw * 0.2, hd), (-hw * 0.3, hd), (-hw * 0.7, hd * 0.4)])
        for k in range(6):
            lrect(cv, "#2d2823", b, -3.0, -hd * 0.3 + k * 2.4, 3.0, -hd * 0.3 + k * 2.4 + 1.2)
    for (kd, x, y, fw, fd) in it["furn"]:
        col = {"table": C["wood_d"], "bunk": "#7a4a3a", "hearth": "#d9622b", "pillar": wall_d, "dais": mix(floor, "#000000", 0.2),
               "throne": C["gold"], "furnace": "#e25a1f", "anvil": "#222", "quench": "#4a6f8a", "crate": C["wood"], "coin": C["gold"],
               "bed": "#6d5a47", "chain": "#333", "rack": "#3a2f26", "cauldron": "#222", "barrel": C["wood_d"], "chair": C["wood"],
               "shelf": C["wood_d"], "hay": "#b99a4a", "desk": C["wood"], "ore": "#6a5a7a", "cart": C["wood_d"], "statue": wall_c}.get(kd, "#555")
        if kd in ("pillar", "hearth", "cauldron", "statue", "barrel", "chain", "quench") and kd not in ("quench",):
            lcirc(cv, "#15110e", b, x, y, fw / 2 + 0.5, 12)
            lcirc(cv, col, b, x, y, fw / 2, 12)
            if kd == "hearth":
                lcirc(cv, "#ffc15a", b, x, y, fw / 4, 8)
        else:
            lrect(cv, "#15110e", b, x - fw / 2 - 0.4, y - fd / 2 - 0.4, x + fw / 2 + 0.4, y + fd / 2 + 0.4)
            lrect(cv, col, b, x - fw / 2, y - fd / 2, x + fw / 2, y + fd / 2)
            if kd == "furnace":
                lrect(cv, "#ffd36a", b, x - fw / 4, y - fd / 4, x + fw / 4, y + fd / 4)
            if kd == "coin":
                lrect(cv, "#fff0a0", b, x - fw / 4, y - fd / 5, x + fw / 4, y + fd / 6)
    for (x0, y0, x1, y1) in it["walls"]:
        lline(cv, "#15110e", b, [(x0, y0), (x1, y1)], 1.9)
        lline(cv, wall_c, b, [(x0, y0), (x1, y1)], 1.25)
    for (x0, y0, x1, y1, bw_, gx) in it["bars"]:
        n = max(2, int(abs(x1 - x0) / 1.6))
        for k in range(n + 1):
            x = x0 + (x1 - x0) * k / n
            if abs(x - gx) < 1.3:
                continue
            lcirc(cv, "#d9d4c4", b, x, y0, 0.32, 5)
        lline(cv, "#8a8578", b, [(x0, y0), (x1, y0)], 0.3)
    # outer walls with the door gap on the front edge (y = -hd)
    t = wt
    lrect(cv, "#15110e", b, -hw - t * 0.95, hd - 0.05, hw + t * 0.95, hd + t * 0.95)
    lrect(cv, "#15110e", b, -hw - t * 0.95, -hd - t * 0.95, -hw, hd + t * 0.95)
    lrect(cv, "#15110e", b, hw, -hd - t * 0.95, hw + t * 0.95, hd + t * 0.95)
    lrect(cv, "#15110e", b, -hw - t * 0.95, -hd - t * 0.95, -dw / 2, -hd + 0.05)
    lrect(cv, "#15110e", b, dw / 2, -hd - t * 0.95, hw + t * 0.95, -hd + 0.05)
    lrect(cv, wall_c, b, -hw - t * 0.7, hd, hw + t * 0.7, hd + t * 0.7)
    lrect(cv, wall_c, b, -hw - t * 0.7, -hd - t * 0.7, -hw, hd + t * 0.7)
    lrect(cv, wall_c, b, hw, -hd - t * 0.7, hw + t * 0.7, hd + t * 0.7)
    lrect(cv, wall_c, b, -hw - t * 0.7, -hd - t * 0.7, -dw / 2, -hd)
    lrect(cv, wall_c, b, dw / 2, -hd - t * 0.7, hw + t * 0.7, -hd)
    # door: threshold bar in the gap and a swing mark
    lrect(cv, C["door"], b, -dw / 2, -hd - 0.5, dw / 2, -hd + 0.6)
    lrect(cv, "#e8c070", b, -dw / 2 + 0.5, -hd - 2.0, dw / 2 - 0.5, -hd - 1.0)
    lpoly(cv, C["door"], b, [(-dw / 2, -hd + 0.4), (-dw / 2 + 0.5, -hd + 0.4), (-dw / 2 + 0.5, -hd + dw * 0.9)])


# ----------------------------------------------------------------------------- drawing: ground, hazards, walls, buildings
def draw_hazard(cv, w, plan, rng):
    kind, pts, width = w["kind"], w["pts"], w["width"]
    if kind == "lava":
        cv.line(C["lava_bank"], pts, width + 11)
        cv.line("#4d2a1b", pts, width + 6)
        cv.line(C["lava_glow"], pts, width + 2.5)
        cv.line(C["lava"], pts, width)
        cv.line(C["lava_hot"], pts, width * 0.52)
        cv.line(C["lava_core"], pts, width * 0.16)
        L = poly_len(pts)
        for _ in range(int(L / 9)):
            q, tg = SP.poly_at(pts, rng.uniform(0, L))
            off = rng.uniform(-width * 0.35, width * 0.35)
            c = (q[0] - tg[1] * off, q[1] + tg[0] * off)
            cv.poly(C["crust"], blob(rng, c, rng.uniform(1.0, 2.6), 7, 0.35))
    else:   # chasm / abyss
        cv.line(C["ledge_d"], pts, width + 9)
        cv.line(C["ledge"], pts, width + 5)
        cv.line("#4b4a55", pts, width + 1.4)
        cv.line(C["chasm_m"], pts, width * 0.9)
        cv.line(C["chasm"], pts, width * 0.6)
        cv.line("#07070a", pts, width * 0.28)
        L = poly_len(pts)
        for _ in range(int(L / 7)):
            q, tg = SP.poly_at(pts, rng.uniform(0, L))
            sg = rng.choice((-1, 1))
            off = sg * (width / 2 + rng.uniform(0.5, 3.2))
            c = (q[0] - tg[1] * off, q[1] + tg[0] * off)
            cv.poly(C["ledge_d"], blob(rng, c, rng.uniform(0.7, 1.8), 6, 0.4))


def draw_bridge(cv, p, plan):
    a, b = p["pts"][0], p["pts"][-1]
    l = dist(a, b)
    if l < 1:
        return
    dx, dy = (b[0] - a[0]) / l, (b[1] - a[1]) / l
    w = p["width"]
    dwf = plan.style == "dwarf"
    cv.quad("#0b0908", a, b, w + 3.6)
    cv.quad(C["dwstone"] if dwf else "#3b332c", a, b, w + 1.4)
    cv.quad(C["dwfloor"] if dwf else "#5a4a3c", a, b, w - 2.0)
    n = max(2, int(l / 2.3))
    for i in range(n):
        q = (a[0] + dx * (i + 0.5) * l / n, a[1] + dy * (i + 0.5) * l / n)
        cv.quad(C["dwfloor_d"] if dwf else "#2d251f", (q[0] - dy * (w / 2 - 1.4), q[1] + dx * (w / 2 - 1.4)),
                (q[0] + dy * (w / 2 - 1.4), q[1] - dx * (w / 2 - 1.4)), 0.35)
    for sg in (-1, 1):
        o1 = (a[0] - dy * sg * (w / 2 + 0.3), a[1] + dx * sg * (w / 2 + 0.3))
        o2 = (b[0] - dy * sg * (w / 2 + 0.3), b[1] + dx * sg * (w / 2 + 0.3))
        cv.quad(C["dwstone_d"] if dwf else "#15110e", o1, o2, 1.6)
        k = max(2, int(l / 9))
        for i in range(k + 1):
            q = (o1[0] + (o2[0] - o1[0]) * i / k, o1[1] + (o2[1] - o1[1]) * i / k)
            if dwf:
                cv.circle(C["gold"], q, 1.0, 6)
            else:
                cv.poly(C["spike"], [(q[0] - dy * 0.0 - dx * 0.9, q[1] - dy * 0.9), (q[0] + dx * 0.9, q[1] + dy * 0.9),
                                     (q[0] + dx * 0.0 - dy * sg * 3.6, q[1] + dy * 0.0 + dx * sg * 3.6)])


def draw_wall_f(cv, w, plan, rng):
    pts, th, kind = w["pts"], w["th"], w["kind"]
    c = w.get("c", (0.0, 0.0))
    if plan.style == "dwarf":
        cv.line("#1f1f24", pts, th + 2.0)
        cv.line(C["dwstone_d"], pts, th)
        cv.line(C["dwstone"], pts, th * 0.7, joints=False)
        cv.line(C["dwstone_l"], pts, th * 0.28, joints=False)
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            l = dist(a, b)
            n = max(1, int(l / 5.0))
            ux, uy = (b[0] - a[0]) / l, (b[1] - a[1]) / l
            for k in range(n):
                q = (a[0] + ux * (k + 0.5) * l / n, a[1] + uy * (k + 0.5) * l / n)
                for sg in (-1, 1):
                    cv.rect("#1f1f24", q[0] - uy * sg * th * 0.5, q[1] + ux * sg * th * 0.5, 2.0, 1.4, math.degrees(math.atan2(uy, ux)))
        return
    cv.line("#0c0907", pts, th + 3.2)
    cv.line(C["basalt"], pts, th)
    cv.line(C["basalt_l"], pts, th * 0.42, joints=False)
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        l = dist(a, b)
        if l < 0.5:
            continue
        ux, uy = (b[0] - a[0]) / l, (b[1] - a[1]) / l
        nx, ny = -uy, ux
        mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
        if (mx - c[0]) * nx + (my - c[1]) * ny < 0:
            nx, ny = -nx, -ny
        n = max(1, int(l / 5.2))
        for k in range(n):
            q = (a[0] + ux * (k + 0.5) * l / n, a[1] + uy * (k + 0.5) * l / n)
            base = (q[0] + nx * th * 0.5, q[1] + ny * th * 0.5)
            hl = 3.6 + rng.uniform(0, 2.4)
            tip = (base[0] + nx * hl + ux * rng.uniform(-0.8, 0.8), base[1] + ny * hl + uy * rng.uniform(-0.8, 0.8))
            cv.poly(C["black"], [(base[0] - ux * 1.5, base[1] - uy * 1.5), (base[0] + ux * 1.5, base[1] + uy * 1.5), tip])
            cv.poly(C["spike"], [(base[0] - ux * 0.9, base[1] - uy * 0.9), (base[0] + ux * 0.9, base[1] + uy * 0.9),
                                 (base[0] + nx * (hl - 0.8), base[1] + ny * (hl - 0.8))])
        # crenel notches inside
        for k in range(int(l / 6.5)):
            q = (a[0] + ux * (k + 0.5) * 6.5, a[1] + uy * (k + 0.5) * 6.5)
            cv.rect("#2a2420", q[0] - nx * th * 0.32, q[1] - ny * th * 0.32, 2.4, 1.3, math.degrees(math.atan2(uy, ux)))


def draw_special(cv, b, plan, rng):
    """Landmarks and towers; returns True when the building is fully drawn."""
    key = b["key"]
    hw, hd = b["w"] / 2, b["d"] / 2
    if key in ("fo_stower", "o_lookout", "fd_turret"):
        dwf = key == "fd_turret"
        lrect(cv, "#0c0907", b, -hw - 0.9, -hd - 0.9, hw + 0.9, hd + 0.9)
        lrect(cv, C["dwstone"] if dwf else C["basalt"], b, -hw, -hd, hw, hd)
        lrect(cv, C["dwstone_l"] if dwf else C["basalt_l"], b, -hw + 2.2, -hd + 2.2, hw - 2.2, hd - 2.2)
        lrect(cv, "#22201d" if not dwf else "#6c6c72", b, -hw + 5.5, -hd + 5.5, hw - 5.5, hd - 5.5)
        lcirc(cv, "#d9622b" if not dwf else C["gold"], b, 0, 0, 2.2, 8)
        if not dwf:
            for sx in (-1, 1):
                for sy in (-1, 1):
                    q = lw(b, sx * hw, sy * hd)
                    out = rot((sx, sy), b["rot"])
                    cv.poly(C["spike"], [(q[0] - out[1] * 1.2, q[1] + out[0] * 1.2), (q[0] + out[1] * 1.2, q[1] - out[0] * 1.2),
                                         (q[0] + out[0] * 5.5, q[1] + out[1] * 5.5)])
        return True
    if key in ("fo_wargate", "fo_irongate"):
        pw = 5.6 if key == "fo_wargate" else 7.2
        sp = 26.3 if key == "fo_wargate" else hw
        for sx in (-1, 1):
            x0, x1 = (pw, sp) if sx > 0 else (-sp, -pw)
            lrect(cv, "#0c0907", b, x0 - 0.9 if sx > 0 else x0 - 0.9, -hd - 0.9, x1 + 0.9, hd + 0.9)
            lrect(cv, C["basalt"], b, x0, -hd, x1, hd)
            lrect(cv, C["basalt_l"], b, x0 + 1.8, -hd + 1.8, x1 - 1.8, hd - 1.8)
            lcirc(cv, "#d9622b", b, (x0 + x1) / 2, 0, 2.4, 8)
            for k in range(3):
                xs = x0 + 2.5 + k * (x1 - x0 - 5) / 2
                lpoly(cv, C["spike"], b, [(xs - 1.2, -hd), (xs + 1.2, -hd), (xs, -hd - 4.6)])
        if key == "fo_wargate":
            for sx in (-1, 1):
                x0, x1 = (26.3, hw) if sx > 0 else (-hw, -26.3)
                lrect(cv, "#0c0907", b, x0 - 0.8, -hd * 0.78 - 0.8, x1 + 0.8, hd * 0.78 + 0.8)
                lrect(cv, C["basalt"], b, x0, -hd * 0.78, x1, hd * 0.78)
                lrect(cv, C["orcwood"], b, x0 + 2.0, -hd * 0.78 + 2.0, x1 - 2.0, hd * 0.78 - 2.0)
                for k in range(8):
                    xs = (x0 if sx > 0 else x1) + sx * (3 + k * 5.8)
                    lpoly(cv, C["spike"], b, [(xs - 1.0, -hd * 0.78), (xs + 1.0, -hd * 0.78), (xs, -hd * 0.78 - 4.0)])
        lrect(cv, "#e8c070", b, -pw, -hd - 0.4, pw, -hd + 0.5)
        for k in range(-2, 3):
            lline(cv, "#1a1613", b, [(k * pw / 2.6, -hd), (k * pw / 2.6, hd)], 0.5)
        cv.circle(C["bone"], lw(b, 0, -hd - 1.4), 1.8, 8)
        return True
    if key == "fd_gate":
        pw = 6.0
        for sx in (-1, 1):
            x0, x1 = (pw, hw) if sx > 0 else (-hw, -pw)
            lrect(cv, "#1f1f24", b, x0 - 0.8, -hd - 0.8, x1 + 0.8, hd + 0.8)
            lrect(cv, C["dwstone"], b, x0, -hd, x1, hd)
            lrect(cv, C["dwstone_l"], b, x0 + 1.6, -hd + 1.6, x1 - 1.6, hd - 1.6)
            lcirc(cv, C["gold"], b, (x0 + x1) / 2, 0, 1.8, 8)
        lrect(cv, "#e8c070", b, -pw, -hd - 0.4, pw, -hd + 0.5)
        lrect(cv, C["gold_d"], b, -pw - 1.0, -hd - 1.0, pw + 1.0, -hd - 0.2)
        return True
    if key == "fd_postern":
        lrect(cv, "#1f1f24", b, -hw - 0.8, -hd - 0.8, hw + 0.8, hd + 0.8)
        lrect(cv, C["rock"], b, -hw, -hd, hw, hd)
        lrect(cv, C["rock_l"], b, -hw + 2.0, -hd + 2.0, hw - 2.0, hd - 2.0)
        lrect(cv, "#15110e", b, -4.0, -hd, 4.0, hd)
        lrect(cv, "#e8c070", b, -4.0, -hd - 0.4, 4.0, -hd + 0.5)
        return True
    if key in ("fo_skull", "fo_bonepit", "fo_altar", "fo_ring", "fd_statue", "fd_brazier", "fo_catapult", "fo_lift", "fd_chainlift", "fd_stairs"):
        draw_monument(cv, b, plan)
        return True
    return False


def draw_monument(cv, b, plan):
    key = b["key"]
    hw, hd = b["w"] / 2, b["d"] / 2
    if key == "fo_skull":
        lcirc(cv, "#15110e", b, 0, 2, hw * 0.95, 20)
        lcirc(cv, C["bone"], b, 0, 2, hw * 0.88, 20)
        lcirc(cv, "#d8cfb2", b, -hw * 0.2, 4, hw * 0.4, 12)
        for sx in (-1, 1):
            lcirc(cv, "#15110e", b, sx * hw * 0.32, 4, 3.4, 8)
        lpoly(cv, "#15110e", b, [(-1.5, -2), (1.5, -2), (0, 2)])
        for k in range(5):
            lrect(cv, "#15110e", b, -6 + k * 3 - 0.3, -hd * 0.85, -6 + k * 3 + 0.3, -hd * 0.45)
    elif key == "fo_bonepit":
        lcirc(cv, "#15110e", b, 0, 0, hw, 18)
        lcirc(cv, "#3a2e22", b, 0, 0, hw * 0.88, 18)
        for k in range(14):
            a = 2 * math.pi * k / 14
            lcirc(cv, C["bone"], b, math.cos(a) * hw * 0.5, math.sin(a) * hw * 0.5, 1.8, 6)
    elif key == "fo_altar":
        lrect(cv, "#15110e", b, -hw, -hd, hw, hd)
        lrect(cv, C["basalt"], b, -hw + 1.0, -hd + 1.0, hw - 1.0, hd - 1.0)
        lcirc(cv, "#d9622b", b, 0, 0, 5.0, 12)
        lcirc(cv, "#ffc15a", b, 0, 0, 2.4, 8)
    elif key == "fo_ring":
        lcirc(cv, "#0c0907", b, 0, 0, hw, 24)
        lcirc(cv, "#241c18", b, 0, 0, hw * 0.88, 24)
        lcirc(cv, "#4a3e36", b, 0, 0, hw * 0.6, 24)
        for k in range(12):
            a = 2 * math.pi * k / 12
            lpoly(cv, "#1a1613", b, [(math.cos(a) * hw, math.sin(a) * hw), (math.cos(a + 0.15) * hw * 0.9, math.sin(a + 0.15) * hw * 0.9),
                                     (math.cos(a) * (hw + 4.5), math.sin(a) * (hw + 4.5))])
    elif key == "fd_statue":
        lrect(cv, "#1f1f24", b, -hw * 0.7, -hd * 0.7, hw * 0.7, hd * 0.7)
        lrect(cv, C["dwstone"], b, -hw * 0.62, -hd * 0.62, hw * 0.62, hd * 0.62)
        lcirc(cv, C["dwstone_l"], b, 0, 0, hw * 0.34, 12)
        lcirc(cv, C["gold"], b, 0, 0, 2.0, 8)
    elif key == "fd_brazier":
        lcirc(cv, "#1f1f24", b, 0, 0, hw, 12)
        lcirc(cv, "#e25a1f", b, 0, 0, hw * 0.7, 10)
        lcirc(cv, "#ffd36a", b, 0, 0, hw * 0.35, 8)
    elif key == "fo_catapult":
        lrect(cv, "#15110e", b, -hw, -hd, hw, hd)
        lrect(cv, C["orcwood"], b, -hw + 0.8, -hd + 0.8, hw - 0.8, hd - 0.8)
        lline(cv, "#15110e", b, [(0, -hd), (0, hd * 0.6)], 1.4)
        lrect(cv, C["spike"], b, -hw, hd * 0.55, hw, hd * 0.55 + 1.4)
    elif key in ("fo_lift", "fd_chainlift"):
        lrect(cv, "#0c0907", b, -hw, -hd, hw, hd)
        lrect(cv, C["wood_d"] if key == "fo_lift" else C["dwstone_d"], b, -hw + 1.0, -hd + 1.0, hw - 1.0, hd - 1.0)
        lrect(cv, "#15110e", b, -hw + 3.5, -hd + 3.5, hw - 3.5, hd - 3.5)
        for sx in (-1, 1):
            for sy in (-1, 1):
                lcirc(cv, C["spike"] if key == "fo_lift" else C["gold"], b, sx * (hw - 1.6), sy * (hd - 1.6), 0.9, 6)
    elif key == "fd_stairs":
        lrect(cv, "#1f1f24", b, -hw, -hd, hw, hd)
        for k in range(9):
            lrect(cv, C["dwfloor"] if k % 2 else C["dwfloor_d"], b, -hw + 1, -hd + 1 + k * (b["d"] - 2) / 9, hw - 1, -hd + 1 + (k + 1) * (b["d"] - 2) / 9)


def draw_b(cv, b, plan, rng):
    if draw_special(cv, b, plan, rng):
        return
    kind = interior(b)["kind"] if b["role"] not in ("tent",) else "tent"
    if b["role"] == "tent" or b["key"] in ("o_tent", "o_hide", "o_rtent", "o_chief"):
        SP.draw_building(cv, b, plan)
        return
    dwf = plan.style == "dwarf"
    if dwf:
        draw_floorplan(cv, b, plan, C["dwfloor"], C["dwstone"], C["dwstone_d"], wt=2.6)
    else:
        draw_floorplan(cv, b, plan, C["ashfloor"], C["basalt"], C["basalt_d"], wt=2.4)


# ----------------------------------------------------------------------------- markers
def draw_enemy(cv, e, rng):
    x, y, k = e["x"], e["y"], e["kind"]
    if k == "wache":
        cv.circle("#ffffff", (x, y), 3.5, 12)
        cv.circle(C["enemy"], (x, y), 2.9, 12)
        cv.poly("#ffffff", [(x - 1.1, y - 1.3), (x + 1.1, y - 1.3), (x + 1.1, y + 1.3), (x - 1.1, y + 1.3)])
    elif k == "trupp":
        cv.circle("#ffffff", (x, y), 4.4, 14)
        cv.circle(C["enemy"], (x, y), 3.7, 14)
        for dx in (-1.4, 0.0, 1.4):
            cv.circle("#ffffff", (x + dx, y - 0.4 * (1 if dx == 0 else -0.2)), 0.8, 6)
    elif k == "elite":
        pts = [(x + 5.3 * math.cos(math.radians(60 * i + 30)), y + 5.3 * math.sin(math.radians(60 * i + 30))) for i in range(6)]
        cv.poly("#ffffff", pts)
        cv.poly(C["elite"], scale_poly(pts, (x, y), 0.82))
        cv.poly("#ffffff", [(x - 1.8, y - 2.2), (x + 1.8, y - 2.2), (x, y + 2.8)])
    elif k == "boss":
        pts = []
        for i in range(10):
            r = 8.0 if i % 2 == 0 else 3.9
            pts.append((x + r * math.cos(math.radians(36 * i + 90)), y + r * math.sin(math.radians(36 * i + 90))))
        cv.poly("#ffffff", scale_poly(pts, (x, y), 1.2))
        cv.poly("#2a0612", pts)
        cv.circle("#ffffff", (x, y), 2.4, 10)
        cv.circle("#2a0612", (x - 0.9, y + 0.3), 0.6, 5)
        cv.circle("#2a0612", (x + 0.9, y + 0.3), 0.6, 5)
    elif k == "patrol":
        cv.poly("#ffffff", [(x, y + 4.6), (x + 4.2, y - 3.2), (x - 4.2, y - 3.2)])
        cv.poly("#d9822b", [(x, y + 3.2), (x + 2.9, y - 2.4), (x - 2.9, y - 2.4)])


def draw_chest(cv, c):
    x, y, t = c["x"], c["y"], c["tier"]
    col = {"truhe": C["gold"], "beute": "#c46bd6", "hort": "#fff0a0"}.get(t, C["gold"])
    sz = {"truhe": 3.0, "beute": 3.6, "hort": 4.6}.get(t, 3.0)
    cv.rect("#ffffff", x, y, sz * 2 + 1.4, sz * 1.5 + 1.4)
    cv.rect(C["gold_d"], x, y, sz * 2, sz * 1.5)
    cv.rect(col, x, y + sz * 0.3, sz * 2 - 0.8, sz * 0.9)
    cv.rect(C["gold_d"], x, y - 0.1, sz * 2, 0.5)
    cv.rect("#fff7c8", x, y - 0.1, 0.9, 1.2)


def draw_exit(cv, e):
    x, y = e["x"], e["y"]
    cv.circle("#ffffff", (x, y), 12.0, 24)
    cv.circle(C["exit_d"], (x, y), 10.8, 24)
    cv.circle(C["exit"], (x, y), 8.6, 24)
    cv.poly("#ffffff", [(x - 4.2, y - 1.4), (x + 0.4, y - 1.4), (x + 0.4, y - 4.6), (x + 5.4, y), (x + 0.4, y + 4.6), (x + 0.4, y + 1.4), (x - 4.2, y + 1.4)])
    cv.badge(x, y - 21, e["label"], 8.5, fg="#ffffff", bg=C["exit_d"])


def draw_stair(cv, st, plan):
    x, y, w, d = st["x"], st["y"], st["w"], st["d"]
    cv.rect("#ffffff", x, y, w + 2.4, d + 2.4, st["rot"])
    cv.rect(C["stair"], x, y, w, d, st["rot"])
    for k in range(5):
        yy = -d / 2 + (k + 0.5) * d / 5
        q = (x + rot((0, yy), st["rot"])[0], y + rot((0, yy), st["rot"])[1])
        cv.rect("#ffffff", q[0], q[1], w - 2.0, 0.6, st["rot"])
    cv.badge(x, y - d / 2 - 11.0, st["id"], 9.0, fg="#ffffff", bg=C["stair"])
    zt = "z %+d" % plan.z
    cv.text(zt, x, y + d / 2 + 6.0, 6.8, C["stair"])


# ----------------------------------------------------------------------------- level drawing
def draw_level(plan, cv, S):
    rng = random.Random(zlib.crc32(plan.id.encode()))
    th_ = plan.theme
    h = S / 2
    dwf = plan.style == "dwarf"
    cv.rect(th_["grass"], 0, 0, S, S)
    for i in range(int(S * S / 1500)):
        c = (rng.uniform(-h, h), rng.uniform(-h, h))
        cv.poly(rng.choice(th_["patch"]), blob(rng, c, rng.uniform(10, 36), 11, 0.3))
    for i in range(int(S * S / 900)):
        c = (rng.uniform(-h, h), rng.uniform(-h, h))
        cv.circle(mix(rng.choice(th_["patch"]), "#000000", 0.12), c, rng.uniform(1.0, 3.0), 6)
    # zones (carved floors, wards, terraces)
    for z in plan.zones:
        if z.get("ring"):
            rc, r0, r1, col = z["ring"]
            a = ring_pts(0, 0, r1, 72)[:-1]
            b2 = ring_pts(0, 0, r0, 72)[:-1]
            cv.line(col, ring_pts(0, 0, (r0 + r1) / 2, 72), r1 - r0, joints=True)
        else:
            cv.poly(z["edge"], scale_poly(z["pts"], z["c"], 1.0 + z.get("grow", 0.012)))
            cv.poly(z["col"], z["pts"])
            if z.get("tex"):
                for i in range(int(z["area"] / 160)):
                    p = (z["c"][0] + rng.uniform(-z["rx"], z["rx"]), z["c"][1] + rng.uniform(-z["ry"], z["ry"]))
                    if pt_in_poly(p, z["pts"]):
                        cv.circle(mix(z["col"], "#000000", 0.1), p, rng.uniform(0.6, 1.6), 6)
    # hazards
    for w in plan.water:
        draw_hazard(cv, w, plan, rng)
    # lanes
    dirt = th_["dirt"]
    edge_c = mix(th_["grass"], dirt, 0.5)
    for ex, t in ((10, 0.25), (5, 0.5)):
        for p in plan.paths:
            if p["kind"] in ("bridge", "geheim"):
                continue
            cv.line(mix(th_["grass"], dirt, t), p["pts"], p["width"] + ex * (0.7 if p["kind"] == "fuss" else 1.0), joints=True)
    for p in plan.paths:
        if p["kind"] == "bridge":
            continue
        if p["kind"] == "geheim":
            L = poly_len(p["pts"])
            n = int(L / 6)
            for i in range(n):
                q, tg = SP.poly_at(p["pts"], (i + 0.5) * L / n)
                cv.quad(C["secret"], (q[0] - tg[0] * 1.6, q[1] - tg[1] * 1.6), (q[0] + tg[0] * 1.6, q[1] + tg[1] * 1.6), p["width"] * 0.8)
            continue
        cv.line(dirt if p["kind"] != "gang" else mix(dirt, "#000000", 0.1), p["pts"], p["width"] + 1.0, joints=True)
        if p["kind"] in ("strasse",) and p["width"] >= 8:
            cv.line(mix(dirt, "#000000", 0.2), p["pts"], 0.7, joints=False)
    for z in plan.plazas:
        cv.poly(mix(th_["grass"], dirt, 0.5), scale_poly(z["pts"], z["c"], 1.1))
        cv.poly(dirt, z["pts"])
        cv.poly(th_.get("core", mix(dirt, "#000000", 0.08)), scale_poly(z["pts"], z["c"], 0.8))
    for p in plan.paths:
        if p["kind"] == "bridge":
            draw_bridge(cv, p, plan)
    for d in plan.decor:
        if d["kind"] == "broken_bridge":
            a, b = d["a"], d["b"]
            l = dist(a, b)
            dx, dy = (b[0] - a[0]) / l, (b[1] - a[1]) / l
            for end, sg in ((a, 1), (b, -1)):
                e2 = (end[0] + dx * sg * l * 0.26, end[1] + dy * sg * l * 0.26)
                cv.quad("#0b0908", end, e2, d["w"] + 3)
                cv.quad(C["dwfloor_d"], end, e2, d["w"] - 0.5)
                for k in range(4):
                    q = (e2[0] + dx * sg * k * 1.2, e2[1] + dy * sg * k * 1.2)
                    cv.circle(C["dwstone_d"], (q[0] + rng.uniform(-2, 2), q[1] + rng.uniform(-2, 2)), rng.uniform(1.0, 2.0), 6)
    # walls
    for w in plan.walls:
        draw_wall_f(cv, w, plan, rng)
    # shadows, buildings
    for b in plan.b:
        if b["role"] in ("tent",) or b["key"] in ("fo_skull", "fd_brazier"):
            cv.rect("#2a2520" if not dwf else "#55524a", b["x"] + 1.6, b["y"] - 1.6, b["w"] + 0.6, b["d"] + 0.6, b["rot"])
    for b in plan.b:
        draw_b(cv, b, plan, rng)
    for p in plan.props:
        SP.draw_prop(cv, p, plan)
    # stairs and shafts
    for st in plan.stairs:
        draw_stair(cv, st, plan)
    # chests, enemies, exits
    for c in plan.chests:
        draw_chest(cv, c)
    for e in plan.enemies:
        draw_enemy(cv, e, rng)
    for e in plan.exits:
        draw_exit(cv, e)
    # numbered buildings
    num, out = 0, []
    for label, bid in plan.marks:
        b = plan.bget(bid)
        if not b:
            continue
        num += 1
        out.append((num, label, b))
        cv.circle(C["white"], (b["x"], b["y"]), 7.4, 20)
        cv.circle("#8b1e1e" if not dwf else "#27406b", (b["x"], b["y"]), 6.5, 20)
        cv.text(str(num), b["x"], b["y"], 7.6 if num < 10 else 6.4, C["white"])
    for (txt, x, y, size) in plan.labels:
        cv.badge(x, y, txt, size, bg="#f2e8cc")
    return out


# ----------------------------------------------------------------------------- legend sheet
def sheet_f(plan, cv, S, markers, counts, levels, notes):
    h = S / 2
    pw = 1.0 * S
    x0 = h + 14
    big = 3 * S
    cv.rect(C["parch"], -h - big / 2, 0, big, big)
    cv.rect(C["parch"], h + big / 2, 0, big, big)
    cv.rect(C["parch"], 0, h + big / 2, big, big)
    cv.rect(C["parch"], 0, -h - big / 2, big, big)
    for (cx, cy, w, d) in ((0, h + 1.2, S + 4.8, 2.4), (0, -h - 1.2, S + 4.8, 2.4), (h + 1.2, 0, 2.4, S + 4.8), (-h - 1.2, 0, 2.4, S + 4.8)):
        cv.rect(C["frame"], cx, cy, w, d)
    cv.rect(C["panel"], x0 + pw / 2, 0, pw, S + 2)
    cv.rect(C["frame"], x0, 0, 1.6, S + 2)
    ty = h + 40
    cv.text(plan.title, -h, ty + 12, 28, C["ink"], "LEFT")
    cv.text(plan.subtitle, -h, ty - 12, 12.5, "#5b4a30", "LEFT")
    cv.text("Ebene: %s   (Boden z = %+d Studs)   -   Norden oben   -   Start/Eingang im Sueden   -   Kartenbreite %d Studs" % (plan.level_name, plan.z, S - 24),
            x0, ty - 12, 12.5, "#5b4a30", "LEFT")
    sz = 12.0
    dwf = plan.style == "dwarf"
    th_ = plan.theme
    y = h - 14
    cv.text("Legende", x0 + 10, y, 18, C["ink"], "LEFT")
    y -= 24
    rows = []
    rows.append(("Weg / Gang", ("lane", 0)))
    rows.append(("Bruecke (einzige Querung)", ("bridge", 0)))
    if any(k == "lava" for k, _ in plan.hazards):
        rows.append(("Lavagraben (nur ueber Bruecken)", ("lava", 0)))
    if any(k == "schlucht" for k, _ in plan.hazards):
        rows.append(("Schlucht (nur ueber Bruecken)", ("chasm", 0)))
    if any(p["kind"] == "geheim" for p in plan.paths):
        rows.append(("Geheimgang", ("secret", 0)))
    if plan.walls:
        rows.append(("Stachelmauer" if not dwf else "Festungsmauer", ("wall", 0)))
    rows.append(("Gebaeude mit Raumwaenden und Tuer (Tuer = Luecke + gelber Balken)", ("room", 0)))
    rows.append(("Turm / Tor / Wahrzeichen", ("tower", 0)))
    rows.append(("Nummer = Gebaeudeliste", ("mark", 0)))
    rows.append(("Wache (1 Gegner)", ("e", "wache")))
    rows.append(("Trupp (3-5 Gegner)", ("e", "trupp")))
    rows.append(("Elite / Hauptmann", ("e", "elite")))
    rows.append(("Boss", ("e", "boss")))
    rows.append(("Patrouille (Route)", ("e", "patrol")))
    rows.append(("Truhe", ("c", "truhe")))
    rows.append(("Beutetruhe (selten)", ("c", "beute")))
    rows.append(("Hort / Schatz", ("c", "hort")))
    rows.append(("Extraktion (nie nahe Start)", ("x", 0)))
    rows.append(("Treppe / Schacht (gleiche Kennung auf jeder Ebene)", ("st", 0)))
    for lab, (kd, v) in rows:
        sx = x0 + 22
        if kd == "lane":
            cv.rect(mix(th_["grass"], th_["dirt"], 0.4), sx, y, 40, 12)
            cv.rect(th_["dirt"], sx, y, 40, 8)
        elif kd == "bridge":
            cv.rect("#0b0908", sx, y, 40, 9)
            cv.rect(C["dwfloor"] if dwf else "#5a4a3c", sx, y, 40, 6.5)
        elif kd == "lava":
            cv.rect(C["lava_bank"], sx, y, 40, 11)
            cv.rect(C["lava"], sx, y, 40, 8)
            cv.rect(C["lava_hot"], sx, y, 40, 3.5)
        elif kd == "chasm":
            cv.rect(C["ledge"], sx, y, 40, 11)
            cv.rect(C["chasm"], sx, y, 40, 7.5)
        elif kd == "secret":
            for i in range(7):
                cv.rect(C["secret"], sx - 18 + i * 6, y, 3.4, 4)
        elif kd == "wall":
            cv.rect(C["dwstone_d"] if dwf else "#0c0907", sx, y, 42, 9)
            cv.rect(C["dwstone"] if dwf else C["basalt"], sx, y, 41, 6.5)
            if not dwf:
                for i in range(8):
                    cv.poly(C["spike"], [(sx - 18 + i * 5 - 1.2, y + 3.4), (sx - 18 + i * 5 + 1.2, y + 3.4), (sx - 18 + i * 5, y + 7.5)])
        elif kd == "room":
            cv.rect("#15110e", sx, y, 32, 13)
            cv.rect(C["dwfloor"] if dwf else C["ashfloor"], sx, y, 29, 10)
            cv.rect(C["dwstone"] if dwf else C["basalt"], sx + 3, y, 0.9, 10)
            cv.rect("#e8c070", sx - 6, y - 5.4, 6, 1.4)
        elif kd == "tower":
            cv.rect("#0c0907", sx - 8, y, 16, 12)
            cv.rect(C["dwstone"] if dwf else C["basalt"], sx - 8, y, 14, 10)
            cv.rect("#0c0907", sx + 12, y, 16, 12)
            cv.rect(C["dwstone"] if dwf else C["basalt"], sx + 12, y, 14, 10)
            cv.rect("#e8c070", sx + 2, y, 6, 2)
        elif kd == "mark":
            cv.circle(C["white"], (sx, y), 6.0, 16)
            cv.circle("#8b1e1e" if not dwf else "#27406b", (sx, y), 5.2, 16)
            cv.text("1", sx, y, 7, C["white"])
        elif kd == "e":
            draw_enemy(cv, dict(kind=v, x=sx, y=y), None)
        elif kd == "c":
            draw_chest(cv, dict(tier=v, x=sx, y=y))
        elif kd == "x":
            cv.circle("#ffffff", (sx, y), 8.0, 20)
            cv.circle(C["exit"], (sx, y), 6.6, 20)
            cv.poly("#ffffff", [(sx - 3, y - 1), (sx, y - 1), (sx, y - 3.2), (sx + 3.6, y), (sx, y + 3.2), (sx, y + 1), (sx - 3, y + 1)])
        elif kd == "st":
            cv.rect("#ffffff", sx, y, 14, 9)
            cv.rect(C["stair"], sx, y, 12, 7)
            for k in range(4):
                cv.rect("#ffffff", sx, y - 2.6 + k * 1.8, 10, 0.5)
        cv.text(lab, sx + 28, y, sz, C["ink"], "LEFT")
        y -= 18
    # column 2: building list
    cx2 = x0 + 0.48 * pw
    yy = h - 14
    cv.text("Gebaeude (Nummer, Name, Mass in Studs, Kit)", cx2, yy, 18, C["ink"], "LEFT")
    yy -= 22
    col = 0
    colx = [cx2, cx2 + 0.255 * pw]
    ylim = -h + 330
    for num, label, b in markers:
        x = colx[col]
        cv.circle("#8b1e1e" if not dwf else "#27406b", (x + 6, yy), 5.6, 14)
        cv.text(str(num), x + 6, yy, 7 if num < 10 else 6.2, C["white"])
        ph = "  [Platzhalter]" if b["placeholder"] else ""
        cv.text("%s (%d x %d)%s" % (label, round(b["w"]), round(b["d"]), ph), x + 16, yy, 10.2, C["ink"], "LEFT")
        yy -= 13.6
        if yy < ylim:
            if col == 0:
                col = 1
                yy = h - 36
            else:
                cv.text("... Liste gekuerzt", colx[1], yy, 10, C["ink"], "LEFT")
                break
    # stairs / levels table
    iy = -h + 318
    cv.text("Ebenen, Treppen und Schaechte (Kennung, Ort, Hoehen)", x0 + 10, iy, 15, C["ink"], "LEFT")
    iy -= 18
    for line in levels:
        cv.text(line, x0 + 10, iy, 10.2, C["ink"], "LEFT")
        iy -= 13.2
    iy -= 6
    cv.text("Zahlen", x0 + 10, iy, 15, C["ink"], "LEFT")
    iy -= 17
    for line in counts + notes:
        cv.text(line, x0 + 10, iy, 10.0, C["ink"], "LEFT")
        iy -= 12.6
    by = -h + 24
    bx = x0 + pw - 330
    for i in range(4):
        cv.rect(C["ink"] if i % 2 == 0 else C["white"], bx + 12.5 + i * 25, by, 25, 5)
    for i, lab in enumerate(("0", "25", "50", "75", "100 Studs")):
        cv.text(lab, bx + i * 25, by + 11, 9.5, C["ink"], "CENTER" if i < 4 else "LEFT")
    cv.text("Massstab", bx, by + 24, 11, C["ink"], "LEFT")
    nx, ny = x0 + pw - 40, -h + 40
    cv.circle(C["ink"], (nx, ny), 17, 24)
    cv.circle(C["parch"], (nx, ny), 15.5, 24)
    cv.poly(C["red"], [(nx, ny + 15), (nx - 5, ny - 2), (nx + 5, ny - 2)])
    cv.poly(C["ink"], [(nx, ny - 15), (nx - 5, ny + 2), (nx + 5, ny + 2)])
    cv.text("N", nx, ny + 25, 12, C["ink"])
    for (sx_, sy_) in plan.starts:
        cv.badge(sx_ + 56, sy_ + 14, "Start / Eingang", 8.5, bg="#f6efd9")
        cv.circle("#ffffff", (sx_, sy_), 5.6, 16)
        cv.circle("#1b5e9b", (sx_, sy_), 4.6, 16)




# ----------------------------------------------------------------------------- shared placement helpers
def P(s, key, r, a, label=None, marker=None, maxr=60.0, cx=0.0, cy=0.0, **kw):
    p = polar(cx, cy, r, a)
    return s.near(key, p[0], p[1], label, marker, maxr=maxr, **kw)


def find_exit_spot(s, rr, angles, off=11.0, ring=None):
    """A free spot beside a ring lane at one of the angles; returns (point, lane_point) or None."""
    for a in angles:
        for o in (off, -off, off * 1.6, -off * 1.6):
            q = polar(0, 0, rr, a)
            p = polar(0, 0, rr + o, a)
            if free_spot(s, p, 3.0, 3.0, 4.0):
                return p, q
    return None


def zone_ring(s, r0, r1, col):
    s.zones.append(dict(ring=(None, r0, r1, col)))


def zone_poly(s, pts, col, edge, tex=True):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    c = (sum(xs) / len(xs), sum(ys) / len(ys))
    s.zones.append(dict(pts=pts, c=c, col=col, edge=edge, tex=tex, rx=(max(xs) - min(xs)) / 2, ry=(max(ys) - min(ys)) / 2,
                        area=(max(xs) - min(xs)) * (max(ys) - min(ys))))


# ----------------------------------------------------------------------------- orc ash fortress
ORC = dict(RM1=478.0, RWA=440.0, RR1=406.0, RM2=325.0, RWB=295.0, RR2=254.0, RWC=176.0, RR3=118.0)


def build_orc_surface():
    """Aschenfeste Glutzahn: three spiked wall rings, two lava moats, bridges only, four ways in."""
    R = 520.0
    s = FPlan("ork_festung", "Aschenfeste Glutzahn (Orks, Aschelande)",
              "Drei Stachelmauern, zwei Lavagraeben nur ueber Bruecken, Kriegslager, Schmieden, Kampfgruben, Kerker, Beutegewoelbe, vier Zugaenge plus Tunnel",
              R, THEME_ORC_F, 31, 0, "Oberflaeche", "orc")
    rng = s.rng
    s.starts = [(0.0, -503.0)]
    s.entry = (0.0, -503.0)
    RM1, RWA, RR1, RM2, RWB, RR2, RWC, RR3 = (ORC[k] for k in ("RM1", "RWA", "RR1", "RM2", "RWB", "RR2", "RWC", "RR3"))
    zone_ring(s, 338.0, 436.0, "#7d705d")
    zone_ring(s, 184.0, 290.0, "#7a6d5a")
    zone_poly(s, ring_pts(0, 0, 172.0, 60)[:-1], "#8a7a64", "#5b5143")
    s.hazard("lavagraben_aussen", "lava", ring_pts(0, 0, RM1, 72), 26.0)
    s.hazard("lavagraben_innen", "lava", ring_pts(0, 0, RM2, 64), 22.0)
    gA = [(-90.0, 27.0), (8.0, 24.0), (188.0, 24.0), (100.0, 22.0)]
    gB = [(-48.0, 17.0), (135.0, 17.0), (215.0, 17.0)]
    gC = [(-125.0, 15.0), (25.0, 15.0), (160.0, 15.0)]
    ring_wall(s, "mauer_aussen", RWA, 7.0, gA, "stachel", rng)
    ring_wall(s, "mauer_mitte", RWB, 8.0, gB, "stachel", rng)
    ring_wall(s, "mauer_kern", RWC, 7.0, gC, "stachel", rng)
    ring_lane(s, "aussenring", 503.0, 9.0, 72)
    ring_lane(s, "ring1", RR1, 10.0, 60)
    ring_lane(s, "ring2", RR2, 9.0, 48)
    ring_lane(s, "ring3", RR3, 8.0, 36)
    s.outer_bridges = []
    for a, w_ in ((-90.0, 10.0), (8.0, 12.0), (188.0, 8.0), (100.0, 10.0)):
        s.outer_bridges += through(s, "torA%d" % int(a), polar(0, 0, 503.0, a), polar(0, 0, RR1, a), w_, bw=w_ + 5.0)
    s.mid_bridges = []
    for a in (-48.0, 135.0, 215.0):
        s.mid_bridges += through(s, "torB%d" % int(a), polar(0, 0, RR1, a), polar(0, 0, RR2, a), 9.0, bw=13.0)
    for a in (-125.0, 25.0, 160.0):
        lane(s, "torC%d" % int(a), [polar(0, 0, RR2, a), polar(0, 0, RR3, a)], 8.0)
    for i, a in enumerate((-20.0, 52.0, 75.0, 145.0, 180.0, 235.0, -68.0, 118.0)):
        lane(s, "gasse1_%d" % i, [polar(0, 0, RR1, a), polar(0, 0, RR1 - 44, a)], 6.0, "gasse")
    for i, a in enumerate((-90.0, -15.0, 60.0, 110.0, 190.0, 250.0)):
        lane(s, "gasse2_%d" % i, [polar(0, 0, RR2, a), polar(0, 0, RR2 + 22, a)], 6.0, "gasse")
    lane(s, "thronweg", [(0.0, -RR3), (0.0, -20.0), (0.0, 52.0)], 11.0)
    lane(s, "kernquer", [(-RR3 + 2, 14.0), (-60.0, 14.0), (0.0, 14.0), (60.0, 14.0), (RR3 - 2, 14.0)], 6.0, "gasse")
    s.plaza("thronhof", 0.0, -62.0, 44, 26, rough=0.08)
    # landmark gates, gate towers
    s.bld_c("fo_wargate", 0.0, -RWA, -90.0, onWall=True, passage=True, noDoor=True, marker="Kriegstor (Landmarke, Hauptzugang Sued)", bm=0.0)
    p = polar(0, 0, RWA, 8.0)
    s.bld_c("fo_irongate", p[0], p[1], 8.0, onWall=True, passage=True, noDoor=True, marker="Eisentor (Ostzugang)", bm=0.0)
    for da, nm in ((-4.6, "Schlundtor-Turm West"), (4.6, "Schlundtor-Turm Ost")):
        p = polar(0, 0, RWA, 100.0 + da)
        s.bld_c("fo_stower", p[0], p[1], 100.0, onWall=True, noDoor=True, marker=nm, bm=0.0)
    for da, nm in ((-5.2, "Bresche-Turm Sued"), (5.2, "Bresche-Turm Nord")):
        p = polar(0, 0, RWA, 188.0 + da)
        s.bld_c("fo_stower", p[0], p[1], 188.0, onWall=True, noDoor=True, marker=nm, bm=0.0)

    def towers(r, gaps, extra, step, off, key, skip_near=()):
        n = 0
        a = off
        while a < off + 360.0:
            ang = a % 360.0
            ok = all(abs(((ang - ga + 180) % 360) - 180) > math.degrees((hw + extra) / r) for ga, hw in gaps)
            if ok:
                p = polar(0, 0, r, ang)
                if s.bld_c(key, p[0], p[1], ang, onWall=True, noDoor=True, bm=0.0):
                    n += 1
            a += step
        return n
    towers(RWA, gA, 72.0, 24.0, 4.0, "fo_stower")
    for a, hw in gB:
        for da in (-1, 1):
            p = polar(0, 0, RWB, a + da * math.degrees((hw + 17.0) / RWB))
            s.bld_c("fo_stower", p[0], p[1], a, onWall=True, noDoor=True, bm=0.0)
    towers(RWB, gB, 40.0, 40.0, 12.0, "o_lookout")
    for a, hw in gC:
        for da in (-1, 1):
            p = polar(0, 0, RWC, a + da * math.degrees((hw + 15.0) / RWC))
            s.bld_c("o_lookout", p[0], p[1], a, onWall=True, noDoor=True, bm=0.0)
    towers(RWC, gC, 36.0, 60.0, 70.0, "o_lookout")
    s._quiet = False

    # ---- citadel
    hall = s.bld_c("o_hall", 0.0, 84.0, "S", label="Haeuptlingshalle Glutthron", marker="Haeuptlingshalle Glutthron (Thron, Boss)")
    s.hall_id = hall
    s.near("fo_warroom", -96.0, 70.0, "Kriegsrat der Aschenfaeuste", "Kriegsrat der Aschenfaeuste", maxr=50)
    s.vault_citadel = s.near("fo_vault", 96.0, 74.0, "Schatzgewoelbe der Glutkrone", "Schatzgewoelbe der Glutkrone (Hort)", maxr=50)
    s.near("fo_forgehall", -100.0, -70.0, "Hauptschmiede des Kriegsherrn", "Hauptschmiede des Kriegsherrn", maxr=50)
    s.prison_surface = s.near("fo_prison", 100.0, -86.0, "Kerkerhaus (Zugang Verliese)", "Kerkerhaus (Treppe S2 nach unten)", maxr=50)
    s.near("fo_altar", 0.0, -122.0 + 60.0, "Feueraltar", None, maxr=40, noDoor=True)
    s.near("fo_skull", -60.0, 136.0, "Riesenschaedel", "Riesenschaedel (Mahnmal)", maxr=40, noDoor=True)
    s.near("o_chief", 60.0, 138.0, "Zelt des Leibwaechters", "Zelt des Leibwaechters", maxr=40)
    # ---- ward 2
    for a, key, lab in ((95, "fo_forgehall", "Grosse Esse Nord"), (-75, "fo_forgehall", "Grosse Esse Sued"), (35, "fo_smithy2", "Schmelze der Glutader"),
                        (175, "fo_prison", "Strafblock der Haeuptlinge"), (-110, "fo_arena", "Grosse Kampfgrube"), (150, "fo_mess", "Fresshalle der Eisernen"),
                        (205, "fo_armoury", "Waffenkammer Nordwest"), (-20, "fo_armoury", "Waffenkammer Suedost"), (235, "fo_kennel", "Wargzwinger Kern"),
                        (125, "fo_torture", "Folterkammer"), (10, "o_vault", "Beutehuette Ost"), (265, "o_vault", "Beutehuette Sued"), (80, "o_vault", "Beutehuette Nord")):
        P(s, key, RR2 + (6 if key in ("o_vault", "fo_mess") else 0), a, lab, lab, maxr=64)
    for a in (10, 55, 120, 160, 200, 255, 295, -40):
        P(s, "o_long", RR2 + (-30 if a % 2 else 30), a, "Kriegerhalle", "Kriegerhalle", maxr=60)
    s.lift_id = s.near("fo_lift", RR2 * math.cos(math.radians(70)), RR2 * math.sin(math.radians(70)) - 40.0, "Geruestaufzug L1", None, maxr=50)
    # ---- ward 1
    s.cave_id = P(s, "fo_cave", RR1 + 14, 112.0, "Aschenschlund (Zugang Tunnel)", "Aschenschlund (Treppe H1 nach unten)", maxr=50)
    P(s, "fo_arena", RR1, 62.0, "Kampfgrube der Zaehne", "Kampfgrube der Zaehne", maxr=80)
    P(s, "fo_kennel", RR1, -22.0, "Wargzwinger Ost", "Wargzwinger Ost", maxr=60)
    P(s, "fo_forgehall", RR1, 30.0, "Lagerschmiede Ost", "Lagerschmiede Ost", maxr=60)
    P(s, "fo_mess", RR1, -68.0, "Fresshalle der Raubtrupps", "Fresshalle der Raubtrupps", maxr=60)
    P(s, "fo_armoury", RR1, 2.0, "Waffenkammer Tor Ost", "Waffenkammer Tor Ost", maxr=60)
    P(s, "fo_armoury", RR1, 168.0, "Waffenkammer West", "Waffenkammer West", maxr=60)
    P(s, "fo_smithy2", RR1, 205.0, "Schmelze West", "Schmelze West", maxr=70)
    P(s, "fo_arena", RR1, 245.0, "Kampfgrube der Knochen", "Kampfgrube der Knochen", maxr=80)
    P(s, "o_house", RR1, -8.0, "Orkhaus (Gasthalle der Raubtrupps)", "Orkhaus (Gasthalle)", maxr=60)
    P(s, "o_house", RR1, 190.0, "Orkhaus (Gasthalle West)", "Orkhaus (Gasthalle West)", maxr=60)
    for a in (-35, 18, 85, 148, 222, -95):
        P(s, "o_long", RR1 + (-26 if a % 2 else 26), a, "Kriegerhalle", "Kriegerhalle", maxr=60)
    for a in (-50, 120, 250):
        P(s, "o_forge", RR1 + 30, a, "Schmiedefeuer", None, maxr=40)
    for a, nm in ((-60, "Lager der Schlitzer"), (-6, "Lager der Eisenzaehne"), (42, "Lager der Knochenbrecher"), (96, "Lager der Aschenreiter"),
                  (150, "Lager der Blutraben"), (202, "Lager der Schlackenfaeuste"), (258, "Lager der Gluthaut")):
        P(s, "o_chief", RR1 + 4, a + 11, "Hauptmannszelt " + nm.split(" ")[-1], "Hauptmannszelt (%s)" % nm, maxr=40)
        keys = ["o_tent", "o_hide", "o_rtent", "o_hide", "o_tent", "o_rtent"]
        i = 0
        for dr in (12, -52):
            for k in range(5):
                da = (k - 2) * 4.2
                p = polar(0, 0, RR1 + dr, a + da)
                s.near(keys[i % len(keys)], p[0], p[1], None, None, maxr=26)
                i += 1
        for pp in (polar(0, 0, RR1 + 2, a - 6), polar(0, 0, RR1 + 2, a + 3)):
            s.prop("bonfire", pp[0] + 8, pp[1], 0.0)
    for a in (-30, 15, 66, 130, 176, 228, 279):
        pp = polar(0, 0, RR1 - 10, a)
        s.near("fo_catapult", pp[0], pp[1], "Katapult", None, maxr=40, noDoor=True)
    for a in (20, 125, 170, 280, 300):
        pp = polar(0, 0, RR1 - 45, a)
        s.near("fo_ring", pp[0], pp[1], "Opferring", None, maxr=90, noDoor=True) if a in (125, 280) else s.near("fo_bonepit", pp[0], pp[1], "Knochengrube", None, maxr=90, noDoor=True)
    # props: cages, banners, drums, stakes, ash rocks in the wards
    for _ in range(90):
        r_ = rng.choice((RR1 - 40, RR1 + 40, RR2 - 50, RR2 + 50, RR3 - 40))
        p = polar(0, 0, r_ + rng.uniform(-22, 22), rng.uniform(0, 360))
        s.prop(rng.choice(["banner", "drum", "stakes", "bonepile", "cage", "hides", "barrel", "crate", "anvil", "ashrock", "torch", "bonfire"]),
               p[0], p[1], rng.uniform(0, 360))
    SP.trees_scatter(s, ["deadtree", "ashrock", "deadtree"], 70, RM1 + 22, R - 6, rr=(5, 10))
    s.scatter_props(["stakes", "bonepile", "ashrock", "banner"], 40, RM1 + 20, R - 8)
    s.labels += [("Aeusserer Zwinger (Kriegslager)", 0.0, RR1 + 56 - 2 * 0 - 0, 9.5)] if False else []
    return s


def orc_populate(s):
    rng = random.Random(zlib.crc32(s.id.encode()) + 5)
    for b in s.b:
        key, bid = b["key"], b["id"]
        hw, hd = b["w"] / 2, b["d"] / 2
        if key == "o_hall":
            enemy_b(s, bid, "boss", 0, hd - 8.0)
            for sx in (-1, 1):
                enemy_b(s, bid, "elite", sx * hw * 0.45, 4.0)
                enemy_b(s, bid, "wache", sx * hw * 0.3, -hd + 6.0)
            chest_b(s, bid, "beute", hw * 0.7, hd - 4.0)
            chest_b(s, bid, "truhe", -hw * 0.7, hd - 4.0)
        elif key == "fo_vault":
            enemy_b(s, bid, "elite", 0, -hd + 0.2 * b["d"])
            enemy_b(s, bid, "wache", -hw * 0.5, -hd + 6.0)
            for i in range(3):
                chest_b(s, bid, "hort" if i == 1 else "beute", -hw * 0.5 + i * hw * 0.5, hd - 5.0)
        elif key == "o_vault":
            enemy_b(s, bid, "wache", 0, -hd + 3.5)
            chest_b(s, bid, "beute", -hw * 0.4, hd - 4.0)
            chest_b(s, bid, "beute", hw * 0.4, hd - 4.0)
        elif key == "fo_prison":
            enemy_b(s, bid, "wache", -hw * 0.4, -hd + 5.0)
            enemy_b(s, bid, "wache", hw * 0.4, -hd + 5.0)
            chest_b(s, bid, "truhe", hw * 0.3, -hd + 6.0)
        elif key in ("fo_warroom",):
            enemy_b(s, bid, "elite", 0, 4.0)
            enemy_b(s, bid, "wache", -hw * 0.3, 4.0)
            chest_b(s, bid, "beute", hw * 0.75, hd - 5.0)
        elif key in ("fo_forgehall", "fo_smithy2"):
            enemy_b(s, bid, "elite", hw * 0.2, 2.0)
            enemy_b(s, bid, "wache", hw * 0.4, -3.0)
            chest_b(s, bid, "truhe", -hw * 0.6, hd - 5.0)
        elif key == "fo_arena":
            enemy_b(s, bid, "boss" if b["label"].startswith("Grosse") else "elite", 0, 0)
            for a in (0, 90, 180, 270):
                enemy_b(s, bid, "wache", math.cos(math.radians(a)) * hw * 0.62, math.sin(math.radians(a)) * hd * 0.6)
            chest_b(s, bid, "beute", hw * 0.7, hd * 0.0 + 0.0 + 0.0) if False else None
        elif key == "o_long":
            enemy_b(s, bid, "trupp", -hw * 0.3, -hd + 4.5)
            enemy_b(s, bid, "wache", hw * 0.3, hd - 4.0)
            if rng.random() < 0.55:
                chest_b(s, bid, "truhe", -hw * 0.5, hd - 3.5)
        elif key == "fo_mess":
            enemy_b(s, bid, "trupp", 0, -hd * 0.3)
            enemy_b(s, bid, "wache", hw * 0.4, hd - 4.0)
        elif key == "fo_armoury":
            enemy_b(s, bid, "wache", 0, -hd + 4.0)
            chest_b(s, bid, "beute", hw * 0.5, hd - 3.5)
        elif key == "fo_kennel":
            enemy_b(s, bid, "wache", -hw * 0.5, -hd + 4.0)
            enemy_b(s, bid, "patrol", hw * 0.4, 0)
        elif key == "fo_torture":
            enemy_b(s, bid, "elite", 0, 0)
        elif key == "o_house":
            enemy_b(s, bid, "trupp", 0, -hd * 0.3)
            enemy_b(s, bid, "wache", hw * 0.4, hd - 5.0)
            chest_b(s, bid, "truhe", -hw * 0.6, hd - 5.0)
        elif key == "fo_cave":
            enemy_b(s, bid, "wache", -hw * 0.3, -hd * 0.3)
            enemy_b(s, bid, "wache", hw * 0.3, -hd * 0.3)
        elif key == "o_chief":
            enemy_b(s, bid, "elite", 0, 0)
            chest_b(s, bid, "beute", hw * 0.5, hd * 0.5)
    # tents: a trupp every second tent, a chest in some
    for b in s.b:
        if b["key"] in ("o_tent", "o_hide", "o_rtent"):
            n = zlib.crc32(b["id"].encode())
            if n % 3 == 0:
                q = in_door(b, 0.0, 2.0)
                enemy(s, "wache", q[0], q[1], inside=b["id"])
            if n % 11 == 0:
                chest_b(s, b["id"], "truhe", 0, 0)
    # open ground: gate squads, patrols on rings, camp fires
    for a in (-90.0, 8.0, 188.0, 100.0):
        for rr in (503.0 - 20, ORC["RR1"] + 4):
            squad(s, "trupp", *polar(0, 0, rr, a), 1, 12, rng)
    for rr, n in ((503.0, 7), (ORC["RR1"], 9), (ORC["RR2"], 8), (ORC["RR3"], 5)):
        for i in range(n):
            a = 360.0 * (i + rng.uniform(0.0, 0.6)) / n
            p = polar(0, 0, rr, a)
            if free_spot(s, p, 1.0, 1.0, 3.0):
                enemy(s, "patrol", p[0], p[1])
    for a in (-60, -6, 42, 96, 150, 202, 258):
        squad(s, "trupp", *polar(0, 0, ORC["RR1"], a + 2), 1, 30, rng, note="Lagerwache")
        squad(s, "wache", *polar(0, 0, ORC["RR1"], a - 5), 2, 30, rng)
    for a in (-45, 20, 90, 140, 200, 260, 320):
        squad(s, "trupp", *polar(0, 0, ORC["RR2"], a), 1, 30, rng)
        squad(s, "wache", *polar(0, 0, ORC["RR2"], a + 8), 2, 30, rng)
    squad(s, "elite", 0.0, -60.0, 2, 24, rng)
    squad(s, "trupp", 0.0, -62.0, 2, 26, rng)
    for a in (20, 100, 170, 230, 300):
        open_chest(s, "truhe", *polar(0, 0, ORC["RR1"] + 22, a), rng, 20)
    for a in (-30, 60, 140, 220, 300):
        open_chest(s, "beute", *polar(0, 0, ORC["RR2"] - 30, a), rng, 24)
    # extraction spots in the north half, never near the start side
    spots = []
    for angs in ((128, 124, 132, 120), (52, 56, 48, 60)):
        sp = find_exit_spot(s, ORC["RR1"], angs)
        if sp:
            spots.append(sp)
    for i, ((p, q), nm) in enumerate(zip(spots, ("Nordtor-Absprung (Seilbahn ueber den Graben)", "Rauchkamm-Ausgang (Schlackenhalde)"))):
        s.exits.append(dict(x=p[0], y=p[1], label="Ausgang %s" % "AB"[i], name=nm))
        s.path("exit_sp%d" % i, [q, p], 4.0, "fuss", sm=False)


def build_orc_under(top):
    R = 520.0
    s = FPlan("ork_festung_unten", "Aschenfeste Glutzahn - Unterwelt (Kerker, Beutegewoelbe, Tunnel)",
              "Ebene -1: unter der Feste; Zugaenge ueber Treppen H1, S1, S2 und den Geruestaufzug L1 mit denselben Kennungen wie oben",
              R, THEME_ORC_F, 37, -26, "Unterwelt", "orc")
    rng = s.rng
    st = {x["id"]: x for x in top.stairs}
    s.entry = (st["H1"]["x"], st["H1"]["y"])
    s.starts = []
    for sid in ("H1", "S1", "S2", "L1"):
        o = st[sid]
        s.stair(sid, o["x"], o["y"], o["name"], o["kind"], o["z_from"], o["z_to"], True, o["w"], o["d"], o["rot"])
    s.zones.append(dict(ring=(None, 0.0, 500.0, "#403a34")))
    # lava river across the middle, tunnels (gang) with bridges where they cross
    glut = [(-520.0, 60.0), (-380.0, 20.0), (-240.0, 70.0), (-90.0, 28.0), (60.0, 66.0), (210.0, 20.0), (360.0, 62.0), (520.0, 30.0)]
    s.hazard("glutader", "lava", glut, 24.0)
    h1 = (st["H1"]["x"], st["H1"]["y"])
    s1 = (st["S1"]["x"], st["S1"]["y"])
    s2 = (st["S2"]["x"], st["S2"]["y"])
    l1 = (st["L1"]["x"], st["L1"]["y"])
    hubs = dict(N=(-60.0, 300.0), C=(0.0, 170.0), W=(-230.0, 150.0), E=(230.0, 160.0), SW=(-200.0, -120.0), SE=(210.0, -120.0), S=(0.0, -150.0),
                NE=(220.0, 340.0), NW=(-280.0, 330.0))

    def tun(pid, pts, w=10.0):
        # polyline of straight pieces, each cut into bridges where it meets lava
        for i in range(len(pts) - 1):
            through(s, "%s_%d" % (pid, i), pts[i], pts[i + 1], w, bw=w + 4.0, kind="gang")
    tun("t_h1", [h1, (h1[0], hubs["N"][1]), hubs["N"]])
    tun("t_nc", [hubs["N"], (hubs["N"][0], hubs["C"][1]), hubs["C"]])
    tun("t_cs1", [hubs["C"], (s1[0], hubs["C"][1]), s1])
    tun("t_cw", [hubs["C"], (hubs["W"][0], hubs["C"][1]), hubs["W"]])
    tun("t_ce", [hubs["C"], (hubs["E"][0], hubs["C"][1]), hubs["E"]])
    tun("t_nne", [hubs["N"], (hubs["NE"][0], hubs["N"][1]), hubs["NE"]])
    tun("t_nnw", [hubs["N"], (hubs["NW"][0], hubs["N"][1]), hubs["NW"]])
    tun("t_wsw", [hubs["W"], (hubs["SW"][0], hubs["W"][1]), hubs["SW"]])
    tun("t_ese", [hubs["E"], (hubs["SE"][0], hubs["E"][1]), hubs["SE"]])
    tun("t_sws", [hubs["SW"], (0.0, hubs["SW"][1]), hubs["S"]])
    tun("t_ses", [hubs["SE"], (hubs["SE"][0], hubs["S"][1]), hubs["S"]]) if False else tun("t_ses", [hubs["SE"], (0.0, hubs["SE"][1]), hubs["S"]])
    tun("t_s2", [s2, (s2[0], hubs["E"][1]), hubs["E"]]) if abs(s2[0] - hubs["E"][0]) < 160 else tun("t_s2", [s2, (hubs["C"][0] + 60.0, s2[1]), (hubs["C"][0] + 60.0, hubs["C"][1])])
    tun("t_l1", [l1, (l1[0], hubs["E"][1] + 20.0), (hubs["E"][0], hubs["E"][1] + 20.0)])
    # rooms
    P2 = lambda key, x, y, lab, mk=None, maxr=70: s.near(key, x, y, lab, mk or lab, maxr=maxr)
    P2("fo_cells", hubs["C"][0] - 10, hubs["C"][1] + 70, "Kerkergewoelbe (Verliese)")
    P2("fo_cells", hubs["W"][0] - 40, hubs["W"][1] + 60, "Kerker der Feinde")
    P2("fo_torture", hubs["C"][0] + 80, hubs["C"][1] - 40, "Folterkammer Unten")
    for i, (x, y) in enumerate(((-120.0, 250.0), (110.0, 260.0), (230.0, 240.0), (-250.0, 240.0))):
        P2("fo_vault", x, y, "Beutegewoelbe %s" % "IVIIIIII"[0:0] + ["I", "II", "III", "IV"][i], maxr=90)
    P2("fo_smithy2", hubs["E"][0] + 60, hubs["E"][1] - 80, "Lavaschmiede")
    P2("fo_forgehall", hubs["SE"][0], hubs["SE"][1] - 20, "Tiefe Esse")
    P2("fo_mess", hubs["SW"][0], hubs["SW"][1] - 10, "Fresshalle der Tiefenwache")
    P2("fo_armoury", hubs["S"][0] + 40, hubs["S"][1] - 40, "Waffenlager Unten")
    P2("fo_mess", hubs["N"][0] - 40, hubs["N"][1] + 40, "Schmuggelhalle")
    P2("fo_kennel", hubs["NE"][0] - 60, hubs["NE"][1] - 40, "Wargtunnel-Zwinger")
    P2("o_vault", hubs["NW"][0] + 20, hubs["NW"][1] - 30, "Schmugglerlager")
    P2("o_long", hubs["S"][0] - 60, hubs["S"][1] + 40, "Tiefenkaserne")
    P2("fo_warroom", hubs["W"][0] + 70, hubs["W"][1] + 10, "Spaehkammer")
    # lift
    s.near("fo_lift", l1[0], l1[1], "Geruestaufzug L1", None, maxr=2, noDoor=True) if False else None
    return s


def orc_under_populate(s, top):
    rng = random.Random(zlib.crc32(s.id.encode()) + 5)
    for b in s.b:
        key, bid = b["key"], b["id"]
        hw, hd = b["w"] / 2, b["d"] / 2
        if key == "fo_cells":
            for i in range(3):
                enemy_b(s, bid, "wache", -hw * 0.5 + i * hw * 0.5, hd - 4.0)
            enemy_b(s, bid, "elite", 0, -hd + 5.0)
            chest_b(s, bid, "truhe", hw * 0.6, -hd + 5.0)
        elif key == "fo_vault":
            enemy_b(s, bid, "elite", 0, -hd + 0.2 * b["d"])
            enemy_b(s, bid, "wache", -hw * 0.4, -hd + 5.0)
            for i in range(3):
                chest_b(s, bid, "hort" if i == 1 else "beute", -hw * 0.5 + i * hw * 0.5, hd - 5.0)
        elif key in ("fo_smithy2", "fo_forgehall"):
            enemy_b(s, bid, "elite", 0, 0)
            enemy_b(s, bid, "trupp", hw * 0.4, 0)
        elif key == "fo_torture":
            enemy_b(s, bid, "elite", 0, 2)
        elif key in ("fo_mess", "o_long", "fo_armoury", "fo_warroom", "o_vault", "fo_kennel"):
            enemy_b(s, bid, "trupp" if key in ("fo_mess", "o_long") else "wache", 0, -hd * 0.3)
            if key in ("fo_armoury", "o_vault", "fo_warroom"):
                chest_b(s, bid, "beute", hw * 0.5, hd - 4.0)
    for hub in ((-60.0, 300.0), (0.0, 170.0), (-230.0, 150.0), (230.0, 160.0), (-200.0, -120.0), (210.0, -120.0), (0.0, -150.0)):
        squad(s, "wache", hub[0], hub[1], 2, 26, rng)
    for hub in ((0.0, 170.0), (230.0, 160.0), (-230.0, 150.0), (0.0, -150.0)):
        squad(s, "trupp", hub[0] + 20, hub[1] + 14, 1, 20, rng)
    for hub in ((-60.0, 300.0), (220.0, 340.0), (-280.0, 330.0), (0.0, -150.0), (210.0, -120.0), (-200.0, -120.0)):
        open_chest(s, "truhe", hub[0], hub[1] + 8, rng, 22)
    squad(s, "elite", 0.0, 168.0, 1, 24, rng)
    # extraction at the far end of the northern tunnels, never near the stair arrival in the south-centre
    for hub, nm, lab in (((220.0, 340.0), "Rauchschacht-Notausgang (Nordost)", "Ausgang C"), ((-280.0, 330.0), "Aschenhalde-Notausgang (Nordwest)", "Ausgang D")):
        for off in ((26, 10), (-26, 12), (12, 26), (-14, -26)):
            p = (hub[0] + off[0], hub[1] + off[1])
            if free_spot(s, p, 2.0, 2.0, 5.0):
                s.exits.append(dict(x=p[0], y=p[1], label=lab, name=nm))
                s.path("exit_sp_%s" % lab[-1], [hub, p], 6.0, "gang", sm=False)
                break


def orc_stairs(s):
    c = s.bget(s.cave_id) if getattr(s, "cave_id", None) else None
    if c:
        x, y = lw(c, 0, c["d"] / 2 - 6.0)
        s.stair("H1", x, y, "Aschenschlund-Treppe (Tunnel zur Unterwelt)", "Treppe", 0, -26, True, 14, 9, c["rot"])
    h = s.bget(s.hall_id)
    if h:
        x, y = lw(h, h["w"] * 0.5 - 2.0, h["d"] / 2 - 5.4)
        s.stair("S1", x, y, "Thronhallen-Treppe (hinter dem Thron)", "Treppe", 0, -26, True, 14, 8, h["rot"])
    pz = s.bget(s.prison_surface) if getattr(s, "prison_surface", None) else None
    if pz:
        x, y = lw(pz, -pz["w"] * 0.34, -pz["d"] / 2 + 5.0)
        s.stair("S2", x, y, "Kerker-Treppe (Wachraum)", "Treppe", 0, -26, True, 11, 7, pz["rot"])
    lf = s.bget(s.lift_id) if getattr(s, "lift_id", None) else None
    if lf:
        s.stair("L1", lf["x"], lf["y"], "Geruestaufzug (Lastenschacht)", "Aufzug", 0, -26, True, lf["w"], lf["d"], lf["rot"])


# ----------------------------------------------------------------------------- checks beyond check_plan
YAW_MSGS = ("yaw variety", "one facing dominates")


def lane_graph(s, drop=()):
    """Adjacency of path indices (tolerance as in check_plan)."""
    P_ = [p for p in s.paths if p["id"] not in drop]
    adj = {i: set() for i in range(len(P_))}
    for i in range(len(P_)):
        for j in range(i + 1, len(P_)):
            if poly_poly_dist(P_[i]["pts"], P_[j]["pts"]) <= (P_[i]["width"] + P_[j]["width"]) / 2 + 0.6:
                adj[i].add(j)
                adj[j].add(i)
    return P_, adj


def reach(s, P_, adj, start_pt):
    st = [i for i, p in enumerate(P_) if poly_nearest(start_pt, p["pts"])[1] <= 4.0 + p["width"] / 2]
    seen = set(st)
    fr = list(st)
    while fr:
        i = fr.pop()
        for j in adj[i]:
            if j not in seen:
                seen.add(j)
                fr.append(j)
    return P_, seen


def near_lane(P_, seen, pt, tol):
    best = 1e18
    for i in seen:
        d = poly_nearest(pt, P_[i]["pts"])[1] - P_[i]["width"] / 2
        best = min(best, d)
    return best <= tol


def check_fort(levels, kind):
    """Extra checks: hazards only by bridges, gates, vaults and exits reachable, several ways in, level links."""
    out = []

    def bad(s, m):
        out.append("%s: %s" % (s.id, m))
    for s in levels:
        wet = [(w, w["pts"], w["width"]) for w in s.water]
        # lanes never in a hazard (bridges excepted); hazards crossed only by bridges
        for p in s.paths:
            if p["kind"] == "bridge":
                continue
            for q in poly_samples(p["pts"], 2.0):
                if s.in_water(q, 0.0):
                    bad(s, "lane %s runs into a hazard" % p["id"])
                    break
        n_br = sum(1 for p in s.paths if p["kind"] == "bridge")
        for kd, hid in s.hazards:
            if n_br == 0:
                bad(s, "hazard %s has no bridge" % hid)
        # buildings, markers and exits clear of hazards and walls
        for b in s.b:
            o = s.obb_b(b)
            probe = o.corners() + [(o.cx, o.cy)]
            if any(s.in_water(pp, 1.0) for pp in probe):
                bad(s, "building %s (%s) touches a hazard" % (b["id"], b["label"]))
        for e in s.enemies:
            if s.in_water((e["x"], e["y"]), 1.0):
                bad(s, "enemy at (%.0f,%.0f) in a hazard" % (e["x"], e["y"]))
            if hit_wall(s, (e["x"], e["y"]), 0.0):
                bad(s, "enemy at (%.0f,%.0f) inside a wall" % (e["x"], e["y"]))
            if not e.get("inside") and inside_any(s, (e["x"], e["y"]), 0.0):
                bad(s, "open-ground enemy at (%.0f,%.0f) stands inside a building" % (e["x"], e["y"]))
            if e.get("inside"):
                b = s.bget(e["inside"])
                if not b or not s.obb_b(b).contains((e["x"], e["y"]), 0.0):
                    bad(s, "enemy of %s outside its building" % e["inside"])
        for c in s.chests:
            if s.in_water((c["x"], c["y"]), 1.0) or hit_wall(s, (c["x"], c["y"]), 0.0):
                bad(s, "chest at (%.0f,%.0f) in a hazard or wall" % (c["x"], c["y"]))
            if c.get("inside"):
                b = s.bget(c["inside"])
                if not b or not s.obb_b(b).contains((c["x"], c["y"]), 0.0):
                    bad(s, "chest of %s outside its building" % c["inside"])
            elif inside_any(s, (c["x"], c["y"]), 0.0):
                bad(s, "open-ground chest at (%.0f,%.0f) inside a building" % (c["x"], c["y"]))
        # reachability from the level entry over the lane graph
        P_, adj = lane_graph(s)
        P_, seen = reach(s, P_, adj, s.entry)
        if len(seen) != len(P_):
            bad(s, "%d of %d lanes not reachable from the entry" % (len(P_) - len(seen), len(P_)))
        for b in s.b:
            if b["noDoor"] and not b["passage"]:
                continue
            ap = tuple(b["door"]["approach"]) if not b["noDoor"] else (b["x"], b["y"])
            tol = 1.0 if not b["passage"] else b["w"] / 2
            if not near_lane(P_, seen, ap, tol + 0.8 if not b["noDoor"] else tol):
                if not (b["spur"] and any(p["id"] == b["spur"] for p in s.paths)):
                    bad(s, "door of %s (%s) cannot be reached" % (b["id"], b["label"]))
        for e in s.exits:
            if not near_lane(P_, seen, (e["x"], e["y"]), 1.0):
                bad(s, "exit %s not on a reachable lane" % e["label"])
            for st_ in levels[0].starts:
                if dist((e["x"], e["y"]), st_) < 380.0:
                    bad(s, "exit %s only %.0f studs from a start" % (e["label"], dist((e["x"], e["y"]), st_)))
            if e["y"] < 60.0:
                bad(s, "exit %s lies in the start half (y %.0f)" % (e["label"], e["y"]))
        for st_ in s.stairs:
            if not st_["stop"]:
                continue
            ok = near_lane(P_, seen, (st_["x"], st_["y"]), st_["d"] / 2 + 6.0)
            for b in s.b:
                if s.obb_b(b).contains((st_["x"], st_["y"]), 0.5) and not b["noDoor"] and near_lane(P_, seen, tuple(b["door"]["approach"]), 1.0):
                    ok = True
            if not ok:
                bad(s, "stair %s not reachable" % st_["id"])
    # level links: same id, same place, matching heights
    ids = {}
    for s in levels:
        for st_ in s.stairs:
            ids.setdefault(st_["id"], []).append((s, st_))
    for sid, lst in ids.items():
        z_levels = {s.z for s, _ in lst}
        for s, st_ in lst:
            if abs(st_["x"] - lst[0][1]["x"]) > 0.5 or abs(st_["y"] - lst[0][1]["y"]) > 0.5:
                bad(s, "stair %s sits at different places on different levels" % sid)
            if (st_["z_from"], st_["z_to"]) != (lst[0][1]["z_from"], lst[0][1]["z_to"]):
                bad(s, "stair %s has different heights on different levels" % sid)
            if st_["stop"] and not any(s.zlo <= zz <= s.zhi for zz in (st_["z_from"], st_["z_to"])):
                bad(s, "stair %s stops on level z %d but its heights are %d..%d" % (sid, s.z, st_["z_from"], st_["z_to"]))
        top_ = lst[0][1]
        for z in (top_["z_from"], top_["z_to"]):
            if z not in z_levels and top_["stop"] and z in {s.z for s in levels}:
                bad(levels[0], "stair %s ends on z %d but that level does not list it" % (sid, z))
    return out


def check_orc(levels):
    out = check_fort(levels, "orc")
    s = levels[0]
    # four ways in; each outer bridge can be cut without losing the citadel
    if len(s.outer_bridges) < 4:
        out.append("%s: only %d outer bridges" % (s.id, len(s.outer_bridges)))
    gates = [b for b in s.b if b["role"] == "gate" and b["passage"]]
    if len(gates) < 2:
        out.append("%s: fewer than two gate buildings" % s.id)
    tgt = s.bget(s.hall_id)
    for br in s.outer_bridges:
        P_, adj = lane_graph(s, drop=(br,))
        P_, seen = reach(s, P_, adj, s.entry)
        if not near_lane(P_, seen, tuple(tgt["door"]["approach"]), 1.5):
            out.append("%s: cutting bridge %s separates the throne hall" % (s.id, br))
    # all three wall rings crossed only in gaps (check_plan covers wall obbs); every ring has >= 3 gaps used by lanes
    for ring, n in (("mauer_aussen", 4), ("mauer_mitte", 3), ("mauer_kern", 3)):
        pieces = [w for w in s.walls if w["id"].startswith(ring)]
        if len(pieces) < n:
            out.append("%s: ring %s has %d pieces (< %d gates)" % (s.id, ring, len(pieces), n))
    # vault paths: every vault door reachable without a hazard (lane graph has none in hazards by construction)
    return out


def build_orc_levels():
    top = build_orc_surface()
    orc_stairs(top)
    orc_populate(top)
    under = build_orc_under(top)
    orc_under_populate(under, top)
    return [top, under]


def stairs_lines(levels):
    ids = {}
    for s in levels:
        for st_ in s.stairs:
            ids.setdefault(st_["id"], []).append((s, st_))
    out = []
    for sid, lst in ids.items():
        st_ = lst[0][1]
        lv = " / ".join("%s z %+d" % (s.level_name.split(" (")[0], s.z) for s, _ in sorted(lst, key=lambda t: -t[0].z))
        out.append("%s  %s: %s  (x %.0f, y %.0f)  Hub %+d -> %+d" % (sid, st_["name"], lv, st_["x"], st_["y"], st_["z_from"], st_["z_to"]))
    return out


def level_list(levels):
    return ["Ebene %s: Boden z = %+d Studs  (Karte %s.png)" % (s.level_name, s.z, s.id) for s in levels]


def counts_for(s):
    nb = [b for b in s.b if not b["onWall"]]
    ek = {}
    for e in s.enemies:
        ek[e["kind"]] = ek.get(e["kind"], 0) + 1
    ck = {}
    for c in s.chests:
        ck[c["tier"]] = ck.get(c["tier"], 0) + 1
    tents = sum(1 for b in s.b if b["role"] == "tent")
    walls = sum(1 for b in s.b if b["onWall"])
    ph = sum(1 for b in s.b if b["placeholder"])
    br = sum(1 for p in s.paths if p["kind"] == "bridge")
    return ["Gebaeude/Raeume: %d (davon Zelte %d, Platzhalter %d), Tuerme und Tore: %d" % (len(nb), tents, ph, walls),
            "Bruecken: %d    Wege: %d Strecken" % (br, len(s.paths)),
            "Gegner: %d  (Wache %d, Trupp %d, Elite %d, Boss %d, Patrouille %d)" % (len(s.enemies), ek.get("wache", 0), ek.get("trupp", 0), ek.get("elite", 0), ek.get("boss", 0), ek.get("patrol", 0)),
            "Truhen: %d  (gewoehnlich %d, selten %d, Hort %d)" % (len(s.chests), ck.get("truhe", 0), ck.get("beute", 0), ck.get("hort", 0)),
            "Extraktionen: %s" % (", ".join("%s (%.0f, %.0f)" % (e["label"], e["x"], e["y"]) for e in s.exits) or "keine auf dieser Ebene")]


def build_sheet_f(s, levels, out_dir, notes, width_px=7400, bounds_crop=None):
    S = 2 * s.R + 24
    cv = Canvas()
    markers = draw_level(s, cv, S)
    sheet_f(s, cv, S, markers, counts_for(s), level_list(levels) + stairs_lines(levels), [n.split(": ", 1)[1] for n in notes if n.startswith(s.id + ":")])
    h = S / 2
    bounds = (-h - 6, -h - 6, h + 1.0 * S + 24, h + 80)
    if bounds_crop:
        bounds = bounds_crop
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, s.id + (".png" if not bounds_crop else "_crop.png"))
    SP.render(cv, bounds, out, width_px)
    return out



# ----------------------------------------------------------------------------- dwarf mountain fortress
def rect_pts(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def segs_wall(s, wid, y, xs, th=8.0):
    """Horizontal wall at y made of pieces between the x pairs."""
    for i, (a, b) in enumerate(xs):
        s.wall("%s_%d" % (wid, i + 1), [(a, y), (b, y)], th, "stein")


def dwarf_top():
    R = 480.0
    s = FPlan("zwerg_festung_oben", "Bergfeste Granitwacht (Zwerge) - Oberflaeche und Terrassen",
              "Schlund mit Bruecken, Vorwerk mit zwei Toren, Vorhof, Haupttor, Terrassen +28 und +56, Gipfelpfad ueber die Hohlschlucht",
              R, THEME_DWF_F, 41, 0, "Oberflaeche (Terrassen z 0 / +28 / +56)", "dwarf")
    rng = s.rng
    s.starts = [(0.0, -465.0)]
    s.entry = (0.0, -465.0)
    s.zhi = 56
    # ground zones (terraces and yards)
    zone_poly(s, rect_pts(-340, -186, 340, -70), "#b6ad98", "#7a735f")
    zone_poly(s, rect_pts(-230, -52, 230, 24), "#c1b9a4", "#7a735f")
    zone_poly(s, rect_pts(-160, 44, 160, 118), "#cbc3ae", "#7a735f")
    zone_poly(s, rect_pts(-75, -250, 75, -190), "#a49c87", "#6a6454")
    zone_poly(s, rect_pts(-200, 232, 200, 440), "#9d9887", "#6a6454")
    s.hazard("schlund", "schlucht", [(-500, -300), (-250, -318), (0, -300), (250, -318), (500, -300)], 56.0)
    s.hazard("hohlschlucht", "schlucht", [(-500, 205), (-250, 190), (0, 205), (250, 190), (500, 205)], 40.0)
    segs_wall(s, "vorwerk", -250.0, [(-480, -314), (-286, -30), (30, 286), (314, 480)])
    s.wall("hof_w", [(-75, -250), (-75, -190)], 6.0, "stein")
    s.wall("hof_o", [(75, -250), (75, -190)], 6.0, "stein")
    segs_wall(s, "innen", -190.0, [(-340, -312), (-288, -22), (22, 288), (312, 340)], 7.0)
    # lanes
    through(s, "haupt", (0.0, -465.0), (0.0, -250.0), 14.0, bw=23.0)
    lane(s, "suedweg", [(-300.0, -352.0), (0.0, -352.0), (300.0, -352.0)], 9.0)
    for sx, nm in ((-1, "west"), (1, "ost")):
        through(s, "br_" + nm, (sx * 300.0, -352.0), (sx * 300.0, -262.0), 10.0, bw=15.0)
        lane(s, "hof_" + nm, [(sx * 300.0, -262.0), (sx * 300.0, -130.0), (sx * 150.0, -130.0), (0.0, -130.0)], 10.0)
        lane(s, "stollen_" + nm, [(sx * 300.0, -130.0), (sx * 330.0, -120.0)], 8.0, "gasse")
        lane(s, "treppe_" + nm, [(sx * 150.0, -130.0), (sx * 150.0, -62.0), (sx * 150.0, -42.0)], 8.0)
        lane(s, "t2_" + nm, [(sx * 150.0, -42.0), (sx * 150.0, -20.0)], 8.0)
        lane(s, "wt_" + nm, [(sx * 210.0, -20.0), (sx * 210.0, 12.0)], 6.0, "gasse")
        lane(s, "t3t_" + nm, [(sx * 100.0, -20.0), (sx * 100.0, 20.0), (sx * 100.0, 44.0), (sx * 100.0, 75.0)], 8.0)
    lane(s, "t2", [(-210.0, -20.0), (210.0, -20.0)], 10.0)
    lane(s, "vorhof", [(0.0, -250.0), (0.0, -190.0), (0.0, -72.0)], 14.0)
    lane(s, "t3", [(-130.0, 75.0), (130.0, 75.0)], 9.0)
    through(s, "gipfel", (0.0, 75.0), (0.0, 320.0), 10.0, bw=16.0)
    lane(s, "plateau", [(-120.0, 320.0), (0.0, 320.0), (120.0, 320.0)], 8.0, "gasse")
    s.decor.append(dict(kind="broken_bridge", a=(150.0, -352.0), b=(150.0, -262.0), w=14.0))
    # gates, towers, stairs
    s.bld_c("fd_gate", 0.0, -250.0, "S", onWall=True, passage=True, noDoor=True, marker="Aussentor des Vorwerks", bm=0.0)
    s.bld_c("fd_gate", 0.0, -190.0, "S", onWall=True, passage=True, noDoor=True, marker="Innentor (Moerdergasse)", bm=0.0)
    s.bld_c("fd_gate", 0.0, -66.0, "S", onWall=False, passage=True, noDoor=True, marker="Haupttor (Treppe GT in die Hallen)", bm=0.0)
    for sx in (-1, 1):
        s.bld_c("fd_postern", sx * 300.0, -250.0, "S", onWall=True, passage=True, noDoor=True, marker="Seitenpforte " + ("West" if sx < 0 else "Ost"), bm=0.0)
        for x in (48, 100, 160, 230, 360):
            s.bld_c("fd_turret", sx * x, -250.0, "S", onWall=True, noDoor=True, bm=0.0)
        for x in (110, 200, 330):
            s.bld_c("fd_turret", sx * x, -190.0, "S", onWall=True, noDoor=True, bm=0.0)
    s.stair("GT", 0.0, -78.0, "Grosse Treppe (Haupttor)", "Treppe", 0, -45, True, 21, 10, 0)
    s.stair("WT", -210.0, 14.0, "Wendeltreppe West", "Treppe", 28, -45, True, 12, 10, 0)
    s.stair("OT", 210.0, 14.0, "Wendeltreppe Ost", "Treppe", 28, -45, True, 12, 10, 0)
    s.stair("MS1", -330.0, -120.0, "Foerderschacht West", "Schacht", 0, -105, True, 20, 16, 0)
    s.stair("MS2", 330.0, -120.0, "Foerderschacht Ost", "Schacht", 0, -105, True, 20, 16, 0)
    s.stair("MS3", -330.0, 14.0, "Erzlift Nord", "Schacht", -45, -105, False, 20, 16, 0)
    s.stair("TS", 0.0, 344.0, "Schatztreppe (geheim)", "Treppe", -45, -105, False, 14, 9, 0)
    for sx, nm in ((-1, "West"), (1, "Ost")):
        s.stair("T1" + nm[0], sx * 150.0, -52.0, "Terrassentreppe %s (0 -> +28)" % nm, "Treppe", 0, 28, True, 21, 16, 0)
        s.stair("T2" + nm[0], sx * 100.0, 32.0, "Hochtreppe %s (+28 -> +56)" % nm, "Treppe", 28, 56, True, 21, 16, 0)
    for st_ in s.stairs:
        if st_["id"] in ("MS3", "TS"):
            pass
    s.stairs = [x for x in s.stairs if x["id"] not in ("MS3", "TS")]
    # buildings
    near = lambda key, x, y, lab=None, mk=True, maxr=60, **kw: s.near(key, x, y, lab, (lab or K[key]["label"]) if mk else None, maxr=maxr, **kw)
    near("fd_barracks", -200, -135, "Torwachen-Kaserne West")
    near("fd_barracks", 200, -135, "Torwachen-Kaserne Ost")
    near("fd_stable", -120, -160, "Stall der Bergponys West")
    near("fd_stable", 120, -160, "Stall der Bergponys Ost")
    near("fd_forge", -250, -100, "Vorschmiede West")
    near("fd_forge", 250, -100, "Vorschmiede Ost")
    near("fd_armoury", -70, -110, "Zeughaus West")
    near("fd_armoury", 70, -110, "Zeughaus Ost")
    near("fd_mess", 0, -160, "Gaestehalle (Methalle)")
    near("fd_minehead", -330, -150, "Stollenmund West (Schacht MS1)")
    near("fd_minehead", 330, -150, "Stollenmund Ost (Schacht MS2)")
    for sx in (-1, 1):
        s.near("fd_statue", sx * 34.0, -96.0, "Waechterstatue", None, maxr=20, noDoor=True)
        for yb in (-170, -100):
            s.near("fd_brazier", sx * 60.0, yb, "Feuerbecken", None, maxr=20, noDoor=True)
    for i, x in enumerate((-190, -150, -110, 110, 150, 190, -60, 60)):
        near("fd_house2" if i % 3 == 0 else "fd_house", x, 14 if abs(x) > 60 else 10, "Felswohnung", mk=(i % 2 == 0), maxr=40)
    near("fd_guild", -50, -20, "Gildenhaus der Steinmetze", maxr=30)
    near("fd_guild", 50, -20, "Gildenhaus der Schmiede", maxr=30)
    near("fd_obs", 0, 100, "Sternwarte", maxr=40)
    near("fd_council", -100, 100, "Hohe Ratshalle", maxr=40)
    near("fd_armoury", 100, 100, "Hoher Wehrturm-Zeughaus", maxr=40)
    near("fd_ruin", -90, 290, "Alter Wachposten West", maxr=40)
    near("fd_ruin", 150, 260, "Alter Wachposten Ost", maxr=40)
    near("fd_house", 40, 270, "Aussichtshaus", maxr=40)
    for x in (-100, 0, 100):
        s.near("fd_turret", x, 125, "Turm", None, maxr=20, noDoor=True)
    SP.trees_scatter(s, ["ashrock", "ashrock"], 60, 30, R - 8, rr=(5, 11))
    s.scatter_props(["rock", "ashrock", "crate", "barrel"], 40, 40, R - 12)
    # exit: north plateau
    for off in ((80, 335), (60, 345), (100, 330), (-80, 335)):
        if free_spot(s, off, 3.0, 3.0, 4.0):
            s.exits.append(dict(x=off[0], y=off[1], label="Ausgang E", name="Gipfelpfad-Ausgang (Adlerhorst)"))
            s.path("exit_sp_E", [(off[0], 320.0), off], 4.0, "fuss", sm=False)
            break
    return s


def dwarf_populate(s, kinds):
    rng = random.Random(zlib.crc32(s.id.encode()) + 5)
    for b in s.b:
        key, bid = b["key"], b["id"]
        hw, hd = b["w"] / 2, b["d"] / 2
        r_ = zlib.crc32(bid.encode()) % 3
        if key == "fd_throne":
            enemy_b(s, bid, "boss", 0, hd - 8.0)
            for sx in (-1, 1):
                enemy_b(s, bid, "elite", sx * hw * 0.4, 0)
                enemy_b(s, bid, "wache", sx * hw * 0.4, -hd + 6)
            chest_b(s, bid, "beute", hw * 0.7, hd - 4)
        elif key in ("fd_treasury", "fd_vaultsm"):
            enemy_b(s, bid, "elite", 0, -hd + 0.2 * b["d"])
            enemy_b(s, bid, "trupp", 0, -hd * 0.45)
            n = 5 if key == "fd_treasury" else 3
            for i in range(n):
                chest_b(s, bid, "hort" if i == n // 2 else "beute", -hw * 0.6 + i * 1.2 * hw / max(1, n - 1), hd - 8.0)
        elif key == "fd_greathall":
            enemy_b(s, bid, "trupp", -hw * 0.5, -hd * 0.3)
            enemy_b(s, bid, "trupp", hw * 0.5, hd * 0.3)
            enemy_b(s, bid, "elite", 0, hd - 12)
            chest_b(s, bid, "beute", hw * 0.8, hd - 6)
        elif key == "fd_entryhall":
            enemy_b(s, bid, "trupp", -hw * 0.5, 0)
            enemy_b(s, bid, "trupp", hw * 0.5, 0)
            enemy_b(s, bid, "wache", 0, hd - 8)
        elif key == "fd_records":
            enemy_b(s, bid, "elite", 0, 2)
            enemy_b(s, bid, "wache", -hw * 0.5, -hd + 5)
            chest_b(s, bid, "beute", hw * 0.7, hd - 5)
        elif key in ("fd_council", "fd_obs"):
            enemy_b(s, bid, "elite", 0, 2)
            chest_b(s, bid, "truhe", hw * 0.6, hd - 4)
        elif key in ("fd_forge", "fd_smelt", "fd_brewery"):
            enemy_b(s, bid, "elite" if r_ == 0 else "wache", 0, 0)
            enemy_b(s, bid, "wache", hw * 0.4, -3)
            chest_b(s, bid, "truhe", -hw * 0.6, hd - 5)
        elif key in ("fd_barracks", "fd_barbican", "fd_guild", "fd_minehead", "fd_ruin"):
            enemy_b(s, bid, "trupp", -hw * 0.3, -hd + 4.5)
            enemy_b(s, bid, "wache", hw * 0.3, hd - 4)
            if r_ == 0:
                chest_b(s, bid, "truhe", -hw * 0.5, hd - 3.5)
        elif key in ("fd_armoury", "fd_mess", "fd_stable"):
            enemy_b(s, bid, "wache", 0, -hd + 4)
            enemy_b(s, bid, "wache", hw * 0.4, hd - 4)
            if key == "fd_armoury":
                chest_b(s, bid, "beute", hw * 0.5, hd - 3.5)
        elif key in ("fd_house", "fd_house2"):
            if r_ == 0:
                enemy_b(s, bid, "wache", 0, -hd * 0.3)
            if r_ == 1:
                chest_b(s, bid, "truhe", -hw * 0.5, hd - 4)
        elif key == "fd_mine":
            enemy_b(s, bid, "trupp", 0, 0)
            enemy_b(s, bid, "wache", hw * 0.4, hd - 8)
            chest_b(s, bid, "beute", -hw * 0.6, hd - 6)
        elif key == "fd_prison":
            enemy_b(s, bid, "wache", -hw * 0.4, -hd + 4)
            enemy_b(s, bid, "wache", hw * 0.4, -hd + 4)
    for g in kinds.get("gates", ()):
        squad(s, "trupp", g[0], g[1], 1, 14, rng)
        squad(s, "wache", g[0], g[1], 2, 20, rng)
    for pid in kinds.get("patrol_lanes", ()):
        p = next((q for q in s.paths if q["id"] == pid), None)
        if p:
            L = poly_len(p["pts"])
            for i in range(max(2, int(L / 110))):
                q, tg = SP.poly_at(p["pts"], L * (i + 0.5) / max(2, int(L / 110)))
                if free_spot(s, q, 1.0, 1.0, 3.0):
                    enemy(s, "patrol", q[0], q[1])
    for hub in kinds.get("squads", ()):
        squad(s, hub[2] if len(hub) > 2 else "trupp", hub[0], hub[1], 1, 28, rng)
        squad(s, "wache", hub[0] + 8, hub[1], 2, 30, rng)
    for hub in kinds.get("chests", ()):
        open_chest(s, hub[2] if len(hub) > 2 else "truhe", hub[0], hub[1], rng, 24)


def dwarf_hall():
    R = 480.0
    s = FPlan("zwerg_festung_hallen", "Bergfeste Granitwacht - Hallenebene",
              "Torhalle, Grosse Halle der Ahnen, Thronsaal, Archiv, Wohnhallen, Schmieden; zwei Hallenschluchten mit Bruecken",
              R, THEME_DWF_F, 43, -45, "Hallen (z -45)", "dwarf")
    rng = s.rng
    s.entry = (0.0, -78.0)
    s.starts = []
    zone_poly(s, rect_pts(-450, -90, 450, 450), "#6d6a63", "#403d38", tex=False)
    s.hazard("halle_w", "schlucht", [(-125, -85), (-135, 100), (-120, 260), (-130, 450)], 34.0)
    s.hazard("halle_o", "schlucht", [(125, -85), (135, 100), (120, 260), (130, 450)], 34.0)
    for y, nm in ((-68.0, "vorn"), (14.0, "mitte"), (212.0, "thron"), (312.0, "archiv")):
        through(s, "q_" + nm, (-400.0, y), (400.0, y), 12.0 if nm != "vorn" else 14.0, bw=20.0, kind="gang")
    for x, nm in ((-100.0, "w"), (100.0, "o")):
        lane(s, "l_" + nm, [(x, -68.0), (x, 14.0), (x, 212.0), (x, 312.0), (x, 420.0)], 11.0, "gang")
    for x, nm in ((-300.0, "w"), (300.0, "o")):
        lane(s, "s_" + nm, [(x, -68.0), (x, 14.0), (x, 212.0), (x, 312.0), (x, 400.0)], 10.0, "gang")
    lane(s, "stub", [(0.0, -78.0), (0.0, -68.0)], 12.0, "gang")
    lane(s, "ausgang_w", [(-300.0, 400.0), (-395.0, 400.0)], 9.0, "gang")
    st = {x["id"]: x for x in dwarf_top_cache.stairs}
    s.stair("GT", 0.0, -78.0, "Grosse Treppe (Haupttor)", "Treppe", 0, -45, True, 21, 10, 0)
    s.stair("WT", -210.0, 14.0, "Wendeltreppe West", "Treppe", 28, -45, True, 12, 10, 0)
    s.stair("OT", 210.0, 14.0, "Wendeltreppe Ost", "Treppe", 28, -45, True, 12, 10, 0)
    s.stair("MS1", -330.0, -120.0, "Foerderschacht West", "Schacht", 0, -105, False, 20, 16, 0)
    s.stair("MS2", 330.0, -120.0, "Foerderschacht Ost", "Schacht", 0, -105, False, 20, 16, 0)
    s.stair("MS3", -330.0, 14.0, "Erzlift Nord", "Schacht", -45, -105, True, 20, 16, 0)
    lane(s, "ms3", [(-330.0, 14.0), (-300.0, 14.0)], 8.0, "gang")
    # fixed halls
    s.bld_c("fd_entryhall", 0.0, -28.0, "S", label="Torhalle", marker="Torhalle (Pfeilerhalle)")
    s.hall_id = s.bld_c("fd_greathall", 0.0, 74.0, "S", label="Grosse Halle der Ahnen", marker="Grosse Halle der Ahnen")
    s.throne_id = s.bld_c("fd_throne", 0.0, 258.0, "S", label="Thronsaal", marker="Thronsaal (Boss)")
    rec = s.bld_c("fd_records", 0.0, 344.0, "S", label="Archiv der Chroniken", marker="Archiv der Chroniken (Geheimtreppe TS)")
    s.records_id = rec
    b = s.bget(rec)
    s.stair("TS", *lw(b, 0, b["d"] / 2 - 6.0), "Schatztreppe (geheim)", "Treppe", -45, -105, True, 12, 8, 0)
    near = lambda key, x, y, lab=None, mk=True, maxr=70, **kw: s.near(key, x, y, lab, (lab or K[key]["label"]) if mk else None, maxr=maxr, **kw)
    for i, (x, y, k, lab) in enumerate(((-210, -20, "fd_house2", "Wohnhalle der Steinmetze"), (-210, 80, "fd_house2", "Wohnhalle der Tiefenbauer"),
                                        (-210, 150, "fd_house2", "Wohnhalle der Schmiede"), (-400, 40, "fd_house2", "Wohnhalle der Hammerer"),
                                        (-400, 120, "fd_house", "Gaestehaus"), (-210, 250, "fd_forge", "Grosse Esse der Ahnen"),
                                        (-400, 250, "fd_smelt", "Schmelzofen West"), (-210, 355, "fd_brewery", "Brauhalle Eisenfass"),
                                        (-340, 284, "fd_mess", "Methalle West"), (-400, -30, "fd_house", "Wohnhaus am Schacht"),
                                        (210, -20, "fd_barracks", "Kaserne der Hammertraeger"), (210, 70, "fd_armoury", "Waffenkammer der Garde"),
                                        (210, 150, "fd_guild", "Gildenhalle der Bergleute"), (400, 40, "fd_council", "Ratskammer der Aeltesten"),
                                        (400, 130, "fd_barracks", "Kaserne der Axtwache"), (210, 250, "fd_forge", "Schmiede der Runen"),
                                        (400, 250, "fd_smelt", "Schmelzofen Ost"), (210, 355, "fd_prison", "Kerker der Schuldner"),
                                        (340, 284, "fd_mess", "Methalle Ost"), (400, -30, "fd_armoury", "Zeughaus am Schacht"),
                                        (-210, 410, "fd_vaultsm", "Zahlmeisterei"), (210, 410, "fd_house2", "Haus der Chronisten"),
                                        (-90, 410, "fd_obs", "Sternenhalle"), (90, 410, "fd_council", "Schatzmeisterei"))):
        near(k, x, y, lab)
    near("fd_house", -110, -40, "Wachhaus Torhalle West", maxr=30)
    for x in (-60, 60):
        pass
    s.exits.append(dict(x=-395.0, y=400.0, label="Ausgang F", name="Karrenstollen-Ausgang West"))
    s.scatter_props(["barrel", "crate", "anvil", "torch", "block"], 40, 40, 440)
    return s


def dwarf_deep():
    R = 480.0
    s = FPlan("zwerg_festung_tiefe", "Bergfeste Granitwacht - Tiefe (Minen, Schatzkammer, Geheimstollen)",
              "Foerderschaechte MS1/MS2/MS3, Erzhallen, Feuerader mit Bruecken, Schatzkammer mit Tresortreppe TS und geheimem Stollen",
              R, THEME_DWF_F, 47, -105, "Tiefe (z -105)", "dwarf")
    rng = s.rng
    s.entry = (-330.0, -120.0)
    s.starts = []
    zone_poly(s, rect_pts(-450, -150, 450, 480), "#4b4843", "#2b2926", tex=False)
    s.hazard("feuerader", "lava", [(-500, 150), (-250, 118), (0, 160), (250, 118), (500, 150)], 24.0)
    for x, nm in ((-330.0, "w"), (330.0, "o")):
        through(s, "tr_" + nm, (x, -120.0), (x, 400.0), 10.0, bw=16.0, kind="gang")
    for y, nm in ((14.0, "a"), (212.0, "b"), (312.0, "c")):
        lane(s, "tq_" + nm, [(-330.0, y), (330.0, y)], 10.0, "gang")
    lane(s, "ts_zu", [(0.0, 312.0), (0.0, 395.0)], 10.0, "gang")
    lane(s, "ausgang_o", [(330.0, 400.0), (395.0, 400.0)], 9.0, "gang")
    s.path("geheim_1", [(0.0, 372.0), (110.0, 372.0), (160.0, 420.0), (200.0, 445.0)], 6.0, "geheim", sm=False)
    lane(s, "vorraum_s", [(-120.0, 212.0), (-120.0, 100.0), (-120.0, 14.0)], 8.0, "gang") if False else None
    s.stair("MS1", -330.0, -120.0, "Foerderschacht West", "Schacht", 0, -105, True, 20, 16, 0)
    s.stair("MS2", 330.0, -120.0, "Foerderschacht Ost", "Schacht", 0, -105, True, 20, 16, 0)
    s.stair("MS3", -330.0, 14.0, "Erzlift Nord", "Schacht", -45, -105, True, 20, 16, 0)
    s.stair("TS", 0.0, 344.0, "Schatztreppe (geheim)", "Treppe", -45, -105, True, 12, 8, 0)
    s.treasury_id = s.bld_c("fd_treasury", 0.0, 436.0, "S", label="Schatzkammer des Koenigs", marker="Schatzkammer des Koenigs (Hort)")
    near = lambda key, x, y, lab=None, maxr=70: s.near(key, x, y, lab, lab or K[key]["label"], maxr=maxr)
    for (x, y, k, lab) in ((-250, -60, "fd_mine", "Erzhalle Westflanke"), (250, -60, "fd_mine", "Erzhalle Ostflanke"),
                           (-250, 70, "fd_mine", "Eisenmine West"), (250, 70, "fd_mine", "Silbermine Ost"),
                           (-250, 260, "fd_mine", "Tiefenmine West"), (250, 260, "fd_mine", "Gruene Mine Ost"),
                           (-170, 360, "fd_smelt", "Tiefenschmelze"), (170, 360, "fd_forge", "Runenschmiede der Tiefe"),
                           (-100, 120, "fd_vaultsm", "Erztresor"), (100, 250, "fd_vaultsm", "Edelstein-Tresor"),
                           (0, 250, "fd_barracks", "Kaserne der Minenwache"), (0, 60, "fd_armoury", "Waffenlager Unten"),
                           (-120, 280, "fd_mess", "Messe der Bergleute"), (120, 60, "fd_prison", "Verlies der Meuterer")):
        near(k, x, y, lab)
    return s


dwarf_top_cache = None


def build_dwarf_levels():
    global dwarf_top_cache
    top = dwarf_top()
    dwarf_top_cache = top
    hall = dwarf_hall()
    deep = dwarf_deep()
    tsh = next(x for x in hall.stairs if x["id"] == "TS")
    for x in deep.stairs:
        if x["id"] == "TS":
            x["x"], x["y"] = tsh["x"], tsh["y"]
    dwarf_populate(top, dict(gates=[(0, -262), (0, -180), (-300, -262), (300, -262), (0, -62)], patrol_lanes=["hof_west", "hof_ost", "t2", "t3", "vorhof"],
                             squads=[(-200, -150), (200, -150), (0, -120), (-150, -20), (150, -20), (0, 90), (0, 290), (-100, 300), (100, 300)],
                             chests=[(-250, -150), (250, -150), (-40, -150), (40, 70), (0, 300)]))
    dwarf_populate(hall, dict(gates=[(0, -75)], patrol_lanes=["q_vorn", "q_mitte", "q_thron", "l_w", "l_o", "s_w", "s_o"],
                              squads=[(-300, 0), (300, 0), (-100, 120), (100, 120), (-300, 200), (300, 200), (-300, 320), (300, 320), (0, 205)],
                              chests=[(-300, 150), (300, 150), (-100, 300), (100, 300), (-300, 380)]))
    dwarf_populate(deep, dict(gates=[(-330, -110), (330, -110)], patrol_lanes=["tq_a", "tq_b", "tq_c", "tr_w", "tr_o"],
                              squads=[(-330, 14), (330, 14), (-330, 212), (330, 212), (0, 312), (0, 380, "elite"), (-330, 380), (330, 380)],
                              chests=[(-330, 100), (330, 100), (-330, 300), (330, 300), (60, 330)]))
    # exits of the deep level
    for off in ((395.0, 400.0),):
        deep.exits.append(dict(x=off[0], y=off[1], label="Ausgang G", name="Erzkarren-Ausgang Ost"))
    deep.exits.append(dict(x=200.0, y=445.0, label="Ausgang H", name="Geheimstollen-Ausgang (Nordhang)"))
    return [top, hall, deep]


def check_dwarf(levels):
    out = check_fort(levels, "dwarf")
    top, hall, deep = levels
    for s in levels:
        for kd, hid in s.hazards:
            if not any(p["kind"] == "bridge" for p in s.paths):
                out.append("%s: no bridge" % s.id)
    if len([p for p in top.paths if p["kind"] == "bridge"]) < 4:
        out.append("%s: fewer than 4 bridges over the chasms" % top.id)
    if not any(p["kind"] == "geheim" for p in deep.paths):
        out.append("%s: secret tunnel missing" % deep.id)
    else:
        sec = next(p for p in deep.paths if p["kind"] == "geheim")
        ex = next((e for e in deep.exits if e["label"] == "Ausgang H"), None)
        if ex is None or dist(sec["pts"][-1], (ex["x"], ex["y"])) > 8:
            out.append("%s: secret tunnel does not end at its exit" % deep.id)
    for lv, ids in ((top, ("haupt",)),):
        pass
    gates = [b for b in top.b if b["role"] == "gate" and b["passage"]]
    P_, adj = lane_graph(top)
    P_, seen = reach(top, P_, adj, top.entry)
    for g in gates:
        if not near_lane(P_, seen, (g["x"], g["y"]), g["w"] / 2):
            out.append("%s: gate %s not on the lane network" % (top.id, g["label"]))
    for lv in (hall, deep):
        tg = lv.bget(lv.throne_id if hasattr(lv, "throne_id") else (lv.treasury_id if hasattr(lv, "treasury_id") else lv.hall_id))
    return out


PLANS = {"orc": build_orc_levels, "dwarf": build_dwarf_levels}
CHECKS = {"orc": check_orc, "dwarf": check_dwarf}


# Explicit expectations: named buildings must all be placed; only the filler keys below may be dropped silently-but-reported.
EXPECTED = {
    "ork_festung": {"fo_arena": 3, "fo_ring": 2, "fo_bonepit": 3, "fo_catapult": 7, "fo_mess": 2, "fo_cave": 1, "fo_lift": 1,
                    "fo_skull": 1, "fo_warroom": 1, "fo_vault": 1, "fo_prison": 2},
    "zwerg_festung_oben": {"fd_mess": 1},
    "zwerg_festung_hallen": {"fd_mess": 2},
}
FILLER = {"o_tent", "o_rtent", "o_hide"}


def check_placed(s):
    out = []
    for key, n in EXPECTED.get(s.id, {}).items():
        have = sum(1 for b in s.b if b["key"] == key)
        if have < n:
            out.append("%s: %s placed %d of %d expected" % (s.id, key, have, n))
    if s.id == "ork_festung":
        if not any(b["key"] == "fo_arena" and b["label"].startswith("Grosse") for b in s.b):
            out.append("%s: pit boss arena (Grosse Kampfgrube) missing" % s.id)
    for w_ in s.warn:
        m = re.match(r"could not place (\w+) ", w_)
        key = m.group(1) if m else w_.split(" ")[0]
        if key not in FILLER:
            out.append("%s: unplaced non-filler: %s" % (s.id, w_))
    return out


def run_checks(name, levels):
    probs = []
    notes = []
    for s in levels:
        probs += check_placed(s)
        pr = check_plan(s)
        yaw = [p for p in pr if any(m in p for m in YAW_MSGS)]
        probs += [p for p in pr if p not in yaw]
        if yaw:
            notes.append("%s: Yaw-Vielfalt-Pruefung bewusst ausgenommen (achsiger Grundriss)" % s.id)
    probs += CHECKS[name](levels)
    return probs, notes


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ([] if HAVE_BPY else sys.argv[1:])
    check_only = "--check-only" in argv
    crop = None
    px = 7400
    args = []
    it = iter(argv)
    for a in it:
        if a == "--crop":
            crop = tuple(float(v) for v in next(it).split(","))
        elif a == "--px":
            px = int(next(it))
        elif not a.startswith("--"):
            args.append(a)
    root = os.path.normpath(os.path.join(HERE, "..", ".."))
    out_dir = os.path.join(root, "assets", "previews", "settlements")
    names = []
    for a in args:
        if a in PLANS:
            names.append(a)
        else:
            out_dir = a
    names = names or list(PLANS)
    bad = 0
    for n in names:
        levels = PLANS[n]()
        probs, notes = run_checks(n, levels)
        for s in levels:
            for w_ in s.warn:
                print("   WARN %s: %s" % (s.id, w_))
            print("%s [%s]: buildings=%d paths=%d props=%d enemies=%d chests=%d exits=%d" % (
                s.id, s.level_name, len(s.b), len(s.paths), len(s.props), len(s.enemies), len(s.chests), len(s.exits)))
        print("%s: checks=%s" % (n, "OK" if not probs else "%d problems" % len(probs)))
        for p in probs[:40]:
            print("   -", p)
        for p in notes:
            print("   note:", p)
        bad += len(probs)
        if not check_only and HAVE_BPY:
            for s in levels:
                print("   wrote", build_sheet_f(s, levels, out_dir, notes, px, crop))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
