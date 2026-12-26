#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Settlement 2D plans: castle with village, church village, elf village, orc camp-village (planning only).

Own design and own names; mood is medieval high fantasy.  Standard library plus Blender's bundled Python (bpy)
for the render.  Run it inside headless Blender:

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/design/settlement_plans.py -- [outdir] [name ...] [--check-only]

Outside Blender (no bpy) it only builds the plans and runs the checks.  Output: assets/previews/settlements/*.png
(gitignored).  Frame of every plan: x east, y north, road entry on the south edge, centre (0,0), unit = stud.

Export for tools/studio/vr_villages.luau (writes tools/studio/vr_settlement_data.luau, no Blender needed):

  py -I tools/design/settlement_plans.py --export-luau

Attribution: the geometry helpers, the OBB class, the measured kit footprints (bounds from assets/specs/<id>.json),
the German labels, the door/spur rule (door approach 5 studs beyond the front edge, footpath from every door to the
nearest lane), check_plan and the frontage/street idea were copied and adapted from scripts/design/gen_four_layouts.py
(untracked file of the main checkout, read only).  The hardcoded numbers of its street_village/round_village helpers
(entry y=-196, wall radius 186/187, clip_paths rmax=170) are replaced here by values derived from the plan radius R.
"""
import sys
import math
import random
import zlib
import os

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass
try:
    import bpy  # noqa
    HAVE_BPY = True
except ImportError:
    HAVE_BPY = False

APPROACH = 5.0  # door approach distance beyond the front edge (spec doorRule)


# ----------------------------------------------------------------------------- geometry (copied/adapted)
def rot(p, deg):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    return (p[0] * c - p[1] * s, p[0] * s + p[1] * c)


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def seg_nearest(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    l2 = dx * dx + dy * dy
    t = 0.0 if l2 == 0 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / l2))
    q = (a[0] + dx * t, a[1] + dy * t)
    return q, dist(p, q)


def poly_nearest(p, pts):
    best = (None, 1e18)
    for i in range(len(pts) - 1):
        q, d = seg_nearest(p, pts[i], pts[i + 1])
        if d < best[1]:
            best = (q, d)
    return best


def poly_len(pts):
    return sum(dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def poly_at(pts, s):
    acc = 0.0
    for i in range(len(pts) - 1):
        l = dist(pts[i], pts[i + 1])
        if acc + l >= s or i == len(pts) - 2:
            t = 0 if l == 0 else max(0.0, min(1.0, (s - acc) / l))
            q = (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * t, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * t)
            tg = ((pts[i + 1][0] - pts[i][0]) / l, (pts[i + 1][1] - pts[i][1]) / l) if l else (1, 0)
            return q, tg
        acc += l
    return pts[-1], (1, 0)


def poly_samples(pts, step=2.0):
    out = [tuple(pts[0])]
    for i in range(len(pts) - 1):
        l = dist(pts[i], pts[i + 1])
        n = max(1, int(l / step))
        for k in range(1, n + 1):
            t = k / n
            out.append((pts[i][0] + (pts[i + 1][0] - pts[i][0]) * t, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * t))
    return out


def seg_seg_dist(a, b, c, d):
    def ccw(p, q, r):
        return (r[1] - p[1]) * (q[0] - p[0]) > (q[1] - p[1]) * (r[0] - p[0])
    if ccw(a, c, d) != ccw(b, c, d) and ccw(a, b, c) != ccw(a, b, d):
        return 0.0
    return min(seg_nearest(a, c, d)[1], seg_nearest(b, c, d)[1], seg_nearest(c, a, b)[1], seg_nearest(d, a, b)[1])


def poly_poly_dist(p, q):
    best = 1e18
    for i in range(len(p) - 1):
        for j in range(len(q) - 1):
            best = min(best, seg_seg_dist(p[i], p[i + 1], q[j], q[j + 1]))
            if best == 0:
                return 0.0
    return best


class OBB:
    __slots__ = ("cx", "cy", "w", "d", "th", "br")

    def __init__(self, cx, cy, w, d, th):
        self.cx, self.cy, self.w, self.d, self.th = cx, cy, w, d, th
        self.br = math.hypot(w, d) / 2

    def corners(self):
        return [(self.cx + rot((sx * self.w / 2, sy * self.d / 2), self.th)[0],
                 self.cy + rot((sx * self.w / 2, sy * self.d / 2), self.th)[1])
                for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]

    def contains(self, p, m=0.0):
        l = rot((p[0] - self.cx, p[1] - self.cy), -self.th)
        return abs(l[0]) <= self.w / 2 + m and abs(l[1]) <= self.d / 2 + m

    def overlaps(self, o, m=0.0):
        if dist((self.cx, self.cy), (o.cx, o.cy)) > self.br + o.br + m:
            return False
        axes = []
        for ob in (self, o):
            axes.append(rot((1, 0), ob.th))
            axes.append(rot((0, 1), ob.th))
        dc = (o.cx - self.cx, o.cy - self.cy)
        for u in axes:
            def ext(ob):
                ax, ay = rot((1, 0), ob.th), rot((0, 1), ob.th)
                return ob.w / 2 * abs(u[0] * ax[0] + u[1] * ax[1]) + ob.d / 2 * abs(u[0] * ay[0] + u[1] * ay[1])
            if abs(dc[0] * u[0] + dc[1] * u[1]) >= ext(self) + ext(o) + m:
                return False
        return True


def seg_obb(a, b, th):
    l = dist(a, b)
    return OBB((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, l + 0.0, th, math.degrees(math.atan2(b[1] - a[1], b[0] - a[0])))


def pt_in_poly(p, poly):
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        if (poly[i][1] > p[1]) != (poly[j][1] > p[1]) and \
                p[0] < (poly[j][0] - poly[i][0]) * (p[1] - poly[i][1]) / (poly[j][1] - poly[i][1]) + poly[i][0]:
            inside = not inside
        j = i
    return inside


def facing_deg(f):
    return {"S": -90.0, "N": 90.0, "E": 0.0, "W": 180.0}[f] if isinstance(f, str) else float(f)


def smooth(pts, sub=6):
    """Catmull-Rom smoothing so streets wind instead of running in straight lines."""
    pts = [tuple(map(float, p)) for p in pts]
    if len(pts) < 3:
        return pts
    P = [pts[0]] + pts + [pts[-1]]
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        for k in range(sub):
            t = k / sub
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t2
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t3) for j in (0, 1)))
    out.append(pts[-1])
    return out


def polar(cx, cy, r, ang):
    return (cx + r * math.cos(math.radians(ang)), cy + r * math.sin(math.radians(ang)))


# ----------------------------------------------------------------------------- kits (measured footprints, copied)
K = {}


def kit(key, kid, w, d, label, house=True, ph=False, role="house"):
    K[key] = dict(key=key, id=kid, w=float(w), d=float(d), label=label, house=house, ph=ph, role=role)


kit("h_cottage", "env-hum-village-cottage", 29.5, 24, "Bauernkate")
kit("h_log", "env-hum-log-house", 29.5, 25, "Blockhaus")
kit("h_stone", "env-hum-stone-cottage", 22.3, 21, "Steinhaus")
kit("h_long", "env-hum-long-house", 41.5, 19, "Langhaus")
kit("h_farm", "env-hum-village-farmhouse", 45.5, 32, "Bauernhof", role="farm")
kit("h_inn", "env-greenvale-house-walkable", 50, 38, "Gasthaus", role="inn")
kit("h_store", "env-hum-village-storehouse", 35.6, 31, "Speicher", role="store")
kit("h_stable", "env-hum-village-stable", 54.8, 36, "Stall", role="stable")
kit("h_mill", "env-greenvale-willowmill", 82.2, 52.2, "Wassermuehle", role="mill")
kit("h_chapel", "placeholder-hum-chapel", 26, 34, "Kapelle", True, True, "shrine")
kit("h_smith", "placeholder-hum-smithy", 28, 24, "Schmiede", True, True, "forge")
kit("h_hut", "placeholder-hum-fisher-hut", 18, 14, "Fischerhuette", True, True, "hut")
kit("h_keep", "env-greenvale-crownkeep-keep", 47.2, 49.1, "Bergfried", role="hall")
kit("h_gate", "env-greenvale-crownkeep-gatehouse", 49.9, 29.3, "Torhaus", role="gate")
kit("h_tower", "env-greenvale-crownkeep-corner-tower", 31.7, 31.9, "Eckturm", False, role="tower")
kit("h_towerb", "env-greenvale-crownkeep-corner-tower-b", 33.6, 33.7, "Mauerturm", False, role="tower")
kit("h_barracks", "env-hum-long-house", 41.5, 19, "Kaserne")
kit("k_church", "placeholder-hum-village-church", 46, 80, "Dorfkirche", True, True, "church")  # own placeholder: west tower, nave, transept, choir with apse; footprint = bounding box incl. transept
kit("k_tithe", "placeholder-hum-tithe-barn", 48, 26, "Zehntscheune", True, True, "store")
kit("k_pfarr", "placeholder-hum-parsonage", 30, 24, "Pfarrhaus", True, True, "house")
kit("e_house", "env-elf-house-walkable", 50, 38, "Elfenhaus", role="elf")
kit("e_tree", "env-elf-tree-house", 41.4, 20.4, "Baumhaus", role="elf")
kit("e_talan", "env-elf-tree-platform-small", 26, 24, "Talan (klein)", role="elf")
kit("e_plat", "env-elf-tree-platform", 55.4, 51.7, "Talan (gross)", role="elfhall")
kit("e_store", "placeholder-elf-herb-store", 28, 22, "Kraeuterhaus", True, True, "elf")
kit("e_lib", "placeholder-elf-star-library", 36, 28, "Sternenbibliothek", True, True, "elfhall")
kit("e_tower", "placeholder-elf-watch-talan", 22, 22, "Wachtalan", False, True, "tower")
kit("o_house", "env-orc-house-walkable", 50, 38, "Orkhaus", role="orchouse")
kit("o_hall", "env-orc-camp-hall", 55.9, 47.5, "Haeuptlingshalle", role="orchall")
kit("o_forge", "env-orc-camp-forge", 25, 21, "Schmiedefeuer", role="forge")
kit("o_tent", "env-orc-camp-tent", 18.85, 23, "Zelt", role="tent")
kit("o_hide", "env-ashlands-hide-tent", 14.3, 14.3, "Fellzelt", role="tent")
kit("o_rtent", "env-surprise-orc-raider-tent", 26.2, 24.2, "Orkraeuberzelt", role="tent")
kit("o_lookout", "env-mod-orc-tower-wood-lookout", 30.4, 30.4, "Holzwachturm", False, role="orctower")
kit("o_gatepal", "env-mod-orc-gate-palisade-large", 33.9, 9.9, "Palisadentor", False, role="gate")
kit("o_vault", "placeholder-orc-loot-pit-hut", 22, 18, "Beutehuette", True, True, "orchouse")
kit("o_chief", "placeholder-orc-chief-tent", 30, 26, "Haeuptlingszelt", True, True, "tent")
kit("o_long", "placeholder-orc-long-hut", 44, 22, "Langhuette", True, True, "orchouse")

# props: key -> (w, d, label); sizes from the measured prop kits where there is one
PK = {
    "well": (8.6, 7), "stall": (16, 12), "cart": (9.1, 5.9), "woodpile": (8.8, 4.2), "barrel": (3.5, 3.5),
    "trough": (8, 3.3), "haystack": (11.4, 11.4), "haybale": (6.7, 4.2), "block": (5.3, 4), "sacks": (4.8, 4.1),
    "crate": (6, 6), "pen": (33.6, 16.8), "stump": (6.3, 6), "logs": (14.4, 5.2), "rock": (14.2, 10),
    "torch": (1.8, 1.6), "cross": (6, 6), "statue": (6, 6), "bench": (8, 3), "fire": (7, 7), "drum": (7.6, 7.5),
    "banner": (6, 6), "hides": (8, 4), "cage": (8, 8), "pit": (22, 22), "ashrock": (19, 16), "stakes": (10, 3),
    "scaffold": (14, 14), "signpost": (4, 4), "lantern": (3, 3), "anvil": (4, 3), "bonepile": (7, 6),
    "bonfire": (11, 11), "ladder": (4, 12),
}
PLABEL = {"well": "Brunnen", "stall": "Marktstand", "cart": "Karren", "woodpile": "Holzstapel", "barrel": "Fass"}

# colours (sRGB hex)
C = dict(
    parch="#efe6cf", ink="#3b2f1e", panel="#e8dcc0", frame="#4a3b25",
    grass="#8fb55d", grass_d="#7ea54f", grass_l="#a0c46d", dirt="#b99e72", dirt_d="#9d8460", cobble="#b0a68e",
    cobble_d="#938a74", water="#5e9bc6", water_l="#8cc1de", bank="#a8996f", stone="#9c9ca1", stone_d="#505057",
    stone_l="#c0c0c4", wood="#8a6a42", wood_d="#5f4528", wood_l="#a98557", field1="#a98254", field2="#8f6c40",
    crop="#b9c254", wheat="#d6b14e", bed="#7c5b3a", bedg="#6f9a3e", fence="#5e4529", tree_d="#37632b", tree="#4e8a3a",
    tree_l="#6dab52", fruit="#c2402e", leaf="#78b468", shadow="#566b43", grave="#8d8d90", yard="#8aa860",
    thatch="#cfae5f", thatch_d="#b08f45", shingle="#8d5c3b", shingle_d="#6d4529", slate="#74869a", slate_d="#58687b",
    tile="#bd5a3d", tile_d="#923f2d", plank="#7b5f43", plank_d="#5b432c", door="#5a3a1f", white="#f7f2e6",
    red="#a9302a", blue="#3d5a8a", gold="#d8b04a", bone="#e4dcc4", ash="#6e675d", mud="#6f624f", mud_d="#5c5143",
    elfroof1="#5ea67d", elfroof2="#7cc095", elfroof3="#9ab9b4", elfdeck="#c0a574", moon="#bfe3f0", hide1="#7c5a3f",
    hide2="#5d4632", hide3="#8c6a49", black="#1f1b17",
)


def hexrgb(h):
    h = h.lstrip("#")
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def mix(a, b, t):
    ra, rb = hexrgb(a), hexrgb(b)
    return "#%02x%02x%02x" % tuple(int(round((ra[i] + (rb[i] - ra[i]) * t) * 255)) for i in range(3))


THEME_HUM = dict(grass=C["grass"], dirt=C["dirt"], patch=[C["grass_d"], C["grass_l"], "#97bd63"], edge="#a9a566")
THEME_ELF = dict(core="#a9c57d", dot="#8fae66", grass="#86b56d", dirt="#cdbf93", patch=["#78a862", "#95c47c", "#7fb27c"], edge="#a7b57a")
THEME_ORC = dict(core="#8c7d66", dot="#6f624f", grass="#7b7260", dirt="#a08865", patch=["#6c6453", "#877d68", "#716a5b"], edge="#8e7d5f")


# ----------------------------------------------------------------------------- plan engine
class Plan:
    def __init__(s, pid, title, subtitle, R, theme, seed, kind="village", ground_name="Gras"):
        s.id, s.title, s.subtitle, s.R, s.theme, s.kind = pid, title, subtitle, float(R), theme, kind
        s.rng = random.Random(zlib.crc32(pid.encode()) + seed)
        s.b, s.walls, s.paths, s.water, s.plazas, s.areas, s.props = [], [], [], [], [], [], []
        s.marks, s.warn, s.notes = [], [], []
        s.entry = (0.0, -s.R + 6.0)
        s._ps = []  # path samples (x, y, halfwidth, pid, kind)
        s.legend_extra = []
        s.crowns = []  # decorative crown rings (elf trees)

    # ---- structures
    def path(s, pid, pts, width, kind="gasse", sm=True):
        pts = smooth(pts) if sm else [tuple(map(float, p)) for p in pts]
        s.paths.append(dict(id=pid, pts=pts, width=float(width), kind=kind))
        for q in poly_samples(pts, 2.0):
            s._ps.append((q[0], q[1], width / 2.0, pid, kind))
        return pid

    def river(s, rid, pts, width, kind="bach", closed=False, sm=True):
        pts = smooth(pts) if sm else [tuple(map(float, p)) for p in pts]
        if closed:
            pts = pts + [pts[0]]
        s.water.append(dict(id=rid, pts=pts, width=float(width), kind=kind, poly=False))

    def pond(s, rid, poly):
        s.water.append(dict(id=rid, pts=[tuple(map(float, p)) for p in poly] + [tuple(map(float, poly[0]))], width=2.0, kind="teich", poly=True))

    def wall(s, wid, pts, th, kind="stein", blocks=True):
        s.walls.append(dict(id=wid, pts=[tuple(map(float, p)) for p in pts], th=float(th), kind=kind, blocks=blocks))

    def plaza(s, pid, cx, cy, rx, ry, rough=0.10, n=22, rotd=0.0):
        rng = s.rng
        pts = []
        for i in range(n):
            a = 2 * math.pi * i / n
            f = 1 + rng.uniform(-rough, rough)
            p = rot((rx * f * math.cos(a), ry * f * math.sin(a)), rotd)
            pts.append((cx + p[0], cy + p[1]))
        s.plazas.append(dict(id=pid, pts=pts, c=(cx, cy)))

    def in_water(s, p, m=0.0):
        for w in s.water:
            if w["poly"]:
                if pt_in_poly(p, w["pts"]) or poly_nearest(p, w["pts"])[1] < m:
                    return True
            elif poly_nearest(p, w["pts"])[1] < w["width"] / 2 + m:
                return True
        return False

    def wall_obbs(s):
        out = []
        for w in s.walls:
            if not w.get("blocks", True):
                continue
            for i in range(len(w["pts"]) - 1):
                out.append(seg_obb(w["pts"][i], w["pts"][i + 1], w["th"]))
        return out

    def route(s, pid, ctrl, width, kind="gasse"):
        """Smooth path; where it would run into water it is split and a straight bridge is inserted."""
        pts = smooth(ctrl)
        wet = [s.in_water(p, 2.5) for p in pts]
        ids, cur, n, i = [], [pts[0]], 0, 1
        while i < len(pts):
            if wet[i] and not wet[i - 1]:
                a = cur[-1]
                j = i
                while j < len(pts) and wet[j]:
                    j += 1
                if j >= len(pts):
                    break
                b = pts[j]
                if len(cur) >= 2:
                    n += 1
                    ids.append(s.path(pid if n == 1 else "%s_%d" % (pid, n), cur, width, kind, sm=False))
                n += 1
                s.path("%s_br%d" % (pid, n), [a, b], min(width, 9.0), "bridge", sm=False)
                cur = [b]
                i = j + 1
                if i - 1 < len(pts):
                    cur = [pts[j]]
                continue
            cur.append(pts[i])
            i += 1
        if len(cur) >= 2:
            n += 1
            ids.append(s.path(pid if n == 1 else "%s_%d" % (pid, n), cur, width, kind, sm=False))
        return ids

    # ---- conflicts
    def obb_b(s, b):
        return OBB(b["x"], b["y"], b["w"], b["d"], b["rot"])

    def conflict(s, o, bm=2.0, wm=0.8, plaza=True, area=True, prop=True, water=True, path=True, ignore=None,
                 skip_wall=False, am=1.0, pm=0.5, rmargin=3.0, pathm=0.2, ignore_area=None):
        for c in o.corners():
            if dist(c, (0, 0)) > s.R - rmargin:
                return "radius"
        for b in s.b:
            if b is ignore:
                continue
            if o.overlaps(s.obb_b(b), bm):
                return "building " + b["id"]
        if not skip_wall:
            for w in s.wall_obbs():
                if o.overlaps(w, wm):
                    return "wall"
        if plaza:
            probe = o.corners() + [(o.cx, o.cy)]
            for z in s.plazas:
                if any(pt_in_poly(p, z["pts"]) for p in probe) or any(o.contains(p, 0.5) for p in z["pts"]):
                    return "plaza"
        if area:
            for a in s.areas:
                if a is ignore_area:
                    continue
                if o.overlaps(a["o"], am):
                    return "area " + a["kind"]
        if prop:
            for p in s.props:
                if o.overlaps(p["o"], pm):
                    return "prop " + p["key"]
        if water:
            probe = o.corners() + [(o.cx, o.cy)]
            for i in range(4):
                probe.append(((probe[i][0] + probe[(i + 1) % 4][0]) / 2, (probe[i][1] + probe[(i + 1) % 4][1]) / 2))
            if any(s.in_water(p, 1.0 if skip_wall else 5.0) for p in probe):
                return "water"
        if path:
            for (x, y, hw, pid, kind) in s._ps:
                if kind == "bridge":
                    continue
                if dist((x, y), (o.cx, o.cy)) > o.br + (hw + pathm) * 1.5 + 1:
                    continue
                if o.contains((x, y), hw + pathm):
                    return "path " + pid
        return None

    # ---- buildings
    def make_b(s, key, ax, ay, f, label=None, bid=None):
        k = K[key]
        th = f + 90.0
        a = math.radians(th)
        cx = ax - math.sin(a) * k["d"] / 2
        cy = ay + math.cos(a) * k["d"] / 2
        fr = (math.cos(math.radians(f)), math.sin(math.radians(f)))
        return dict(id=bid or "", key=key, kit=k["id"], label=label or k["label"], role=k["role"], x=cx, y=cy, w=k["w"], d=k["d"],
                    rot=th, facing=f, door=dict(x=ax, y=ay, approach=(ax + fr[0] * APPROACH, ay + fr[1] * APPROACH)),
                    placeholder=k["ph"], enterable=k["house"], onWall=False, passage=False, noDoor=False,
                    style=s.rng.randrange(4), spur=None)

    def lanes(s):
        return [p for p in s.paths if p["kind"] not in ("fuss", "bridge")]

    def _spur(s, b):
        ap = tuple(b["door"]["approach"])
        fr = (math.cos(math.radians(b["facing"])), math.sin(math.radians(b["facing"])))
        best = (None, 1e18, None)
        for p in s.paths:
            if p["kind"] in ("bridge", "fuss"):
                continue
            q, d = poly_nearest(ap, p["pts"])
            if d - p["width"] / 2 < best[1]:
                best = (q, d - p["width"] / 2, p)
        if best[0] is None:
            return None
        q, edge, pth = best
        if edge <= 0.8:
            return []
        d = dist(ap, q)
        v = ((q[0] - ap[0]) / d, (q[1] - ap[1]) / d)
        if v[0] * fr[0] + v[1] * fr[1] < 0.5:
            return None
        if d > 70:
            return None
        sp = dict(id="spur_" + b["id"], pts=[ap, q], width=3.2, kind="fuss")
        o = seg_obb(ap, q, 3.2)
        for q2 in poly_samples(sp["pts"], 1.5):
            for ob in s.b:
                if ob is not b and s.obb_b(ob).contains(q2, 2.0):
                    return None
            if s.in_water(q2, 0.5):
                return None
            for w in s.wall_obbs():
                if w.contains(q2, 0.5):
                    return None
            for a in s.areas:
                if a["o"].contains(q2, 0.6) and not a.get("pathok"):
                    return None
            for p in s.props:
                if p["o"].contains(q2, 0.6):
                    return None
            for z in s.plazas:
                pass
        return [sp]

    def bld(s, key, ax, ay, f, label=None, onWall=False, passage=False, noDoor=False, area=True, plaza=True, bm=2.0,
            marker=None, style=None):
        f = facing_deg(f)
        b = s.make_b(key, ax, ay, f, label, "b%03d" % (len(s.b) + 1))
        b.update(onWall=onWall, passage=passage, noDoor=noDoor)
        if style is not None:
            b["style"] = style
        o = s.obb_b(b)
        why = s.conflict(o, bm=bm, skip_wall=onWall, path=not passage, area=area, plaza=plaza, rmargin=2.0)
        if why:
            s.last = why
            if (marker or onWall) and not getattr(s, "_quiet", False):
                s.warn.append("%s at (%.0f,%.0f): %s" % (key, ax, ay, why))
            return None
        if not noDoor:
            ap = b["door"]["approach"]
            if dist(ap, (0, 0)) > s.R - 2.0 or s.in_water(ap, 0.5) or any(s.obb_b(q).contains(ap, 1.0) for q in s.b):
                s.last = "approach"
                if marker and not getattr(s, "_quiet", False):
                    s.warn.append("%s approach" % key)
                return None
            sp = s._spur(b)
            if sp is None:
                s.last = "spur"
                if marker and not getattr(s, "_quiet", False):
                    s.warn.append("%s at (%.0f,%.0f) spur" % (key, ax, ay))
                return None
        else:
            sp = []
        s.b.append(b)
        for p in sp:
            s.paths.append(p)
            for q in poly_samples(p["pts"], 2.0):
                s._ps.append((q[0], q[1], p["width"] / 2, p["id"], "fuss"))
            b["spur"] = p["id"]
        if marker:
            s.marks.append((marker, b["id"]))
        return b["id"]

    def bget(s, bid):
        for b in s.b:
            if b["id"] == bid:
                return b

    def bld_c(s, key, cx, cy, f, **kw):
        k = K[key]
        th = math.radians(facing_deg(f) + 90.0)
        return s.bld(key, cx + math.sin(th) * k["d"] / 2, cy - math.cos(th) * k["d"] / 2, f, **kw)

    def frontage(s, pid, side, keys, s0, s1, setback, gap, max_n=99, jitter=4.0, yaw=10.0, sparse=0.0, bm=2.0):
        path = next((p for p in s.paths if p["id"] == pid), None)
        if path is None or path["kind"] == "bridge":
            return []
        rng = s.rng
        pts, pw = path["pts"], path["width"]
        L = poly_len(pts)
        s1 = min(s1, L)
        cur, i, n, placed = s0, 0, 0, []
        while cur < s1 and n < max_n:
            key = keys[i % len(keys)] if not isinstance(keys, str) else keys
            i += 1
            k = K[key]
            if sparse and rng.random() < sparse:
                cur += rng.uniform(10, 30)
                continue
            mid = cur + k["w"] / 2
            if mid > s1:
                break
            q, tg = poly_at(pts, mid)
            nrm = (-tg[1], tg[0]) if side > 0 else (tg[1], -tg[0])
            sb = setback + rng.uniform(0, jitter)
            ax, ay = q[0] + nrm[0] * (pw / 2 + sb), q[1] + nrm[1] * (pw / 2 + sb)
            f = math.degrees(math.atan2(-nrm[1], -nrm[0])) + rng.uniform(-yaw, yaw)
            bid = s.bld(key, ax, ay, f, bm=bm)
            if bid:
                placed.append(bid)
                cur += k["w"] + gap + rng.uniform(0, 5)
                n += 1
            else:
                cur += 6
        return placed

    def infill(s, keys, n, rmin, rmax, dmin=8, dmax=34, yaw=22, tries=40, cx=0.0, cy=0.0, angle=None):
        rng = s.rng
        lanes = [p for p in s.lanes()]
        placed = 0
        for _ in range(n * tries):
            if placed >= n:
                break
            ang = rng.uniform(0, 360) if angle is None else rng.uniform(angle[0], angle[1])
            p = polar(cx, cy, rng.uniform(rmin, rmax), ang)
            best = (None, 1e18, None)
            for pa in lanes:
                q, d = poly_nearest(p, pa["pts"])
                if d - pa["width"] / 2 < best[1]:
                    best = (q, d - pa["width"] / 2, pa)
            if best[0] is None or not (dmin <= best[1] <= dmax):
                continue
            q = best[0]
            f = math.degrees(math.atan2(q[1] - p[1], q[0] - p[0])) + rng.uniform(-yaw, yaw)
            key = rng.choice(keys)
            if s.bld(key, p[0], p[1], f):
                placed += 1
        return placed

    # ---- props / areas
    def prop(s, key, x, y, rot_deg=0.0, plaza_ok=False, force=False, label=None, r=None):
        w, d = PK[key][0], PK[key][1]
        if key in ("tree", "bush", "fruit", "willow", "deadtree", "lumen", "yew", "lime"):
            w = d = 2 * r
        o = OBB(x, y, w, d, rot_deg)
        if not force:
            why = s.conflict(o, plaza=not plaza_ok, bm=1.0, pm=0.4, am=0.5)
            if why:
                return False
        s.props.append(dict(key=key, o=o, x=x, y=y, rot=rot_deg, r=r, w=w, d=d, forced=force))
        return True

    def tree(s, kind, x, y, r, rot_deg=0.0):
        key = kind
        o = OBB(x, y, 2 * r, 2 * r, 0)
        why = s.conflict(o, bm=1.0, pm=0.3, am=0.5, pathm=0.8)
        if why:
            return False
        s.props.append(dict(key=key, o=o, x=x, y=y, rot=rot_deg, r=r, w=2 * r, d=2 * r, forced=False))
        return True

    def area(s, kind, cx, cy, w, d, th, fence=False, force=False, pathok=False, holds=(), **kw):
        o = OBB(cx, cy, w, d, th)
        if not force:
            if s.conflict(o, bm=1.0, am=1.0, pm=0.5):
                return None
        a = dict(kind=kind, o=o, fence=fence, holds=list(holds), pathok=pathok, seed=s.rng.randrange(10 ** 6), **kw)
        s.areas.append(a)
        return a

    def garden(s, bid, depth=None, kind="garten"):
        b = s.bget(bid)
        if b is None or b["role"] in ("tower", "gate", "church"):
            return None
        rng = s.rng
        depth = depth or rng.uniform(13, 20)
        back = rot((0, 1), b["rot"])
        w = min(b["w"] * rng.uniform(0.8, 1.15), 40)
        cx = b["x"] + back[0] * (b["d"] / 2 + depth / 2 + 1.5)
        cy = b["y"] + back[1] * (b["d"] / 2 + depth / 2 + 1.5)
        return s.area(kind, cx, cy, w, depth, b["rot"], fence=True)

    def near(s, key, tx, ty, label=None, marker=None, maxr=70.0, step=6.0, **kw):
        """Place as close as possible to (tx, ty); the door faces the nearest lane."""
        cand = []
        n = int(maxr / step)
        for i in range(-n, n + 1):
            for j in range(-n, n + 1):
                d = math.hypot(i, j) * step
                if d <= maxr:
                    cand.append((d, tx + i * step, ty + j * step))
        cand.sort()
        lanes = s.lanes()
        s._quiet = True
        for d, x, y in cand:
            best = min((poly_nearest((x, y), pa["pts"]) for pa in lanes), key=lambda t: t[1])
            q = best[0]
            f0 = math.degrees(math.atan2(q[1] - y, q[0] - x))
            for df in (0, 12, -12, 25, -25):
                bid = s.bld(key, x, y, f0 + df, label=label, marker=marker, **kw)
                if bid:
                    s._quiet = False
                    return bid
        s._quiet = False
        s.warn.append("could not place %s near (%.0f,%.0f)" % (key, tx, ty))
        return None

    def mark(s, bid, label):
        s.marks.append((label, bid))

    def scatter_props(s, keys, n, rmin, rmax, cx=0.0, cy=0.0, tries=30, **kw):
        placed = 0
        for _ in range(n):
            for _t in range(tries):
                p = polar(cx, cy, rng_r(s.rng, rmin, rmax), s.rng.uniform(0, 360))
                if s.prop(s.rng.choice(keys), p[0], p[1], s.rng.uniform(0, 360), **kw):
                    placed += 1
                    break
        return placed

    def near_houses(s, keys, prob=0.6, rmin=3.0, rmax=8.0):
        rng = s.rng
        for b in list(s.b):
            if b["role"] in ("tower", "gate", "church") or rng.random() > prob:
                continue
            for _ in range(8):
                side = rng.choice((-1, 1, 1, -1, 0))
                if side == 0:
                    u = (rng.uniform(-b["w"] / 2, b["w"] / 2), b["d"] / 2 + rng.uniform(rmin, rmax))
                else:
                    u = (side * (b["w"] / 2 + rng.uniform(rmin, rmax)), rng.uniform(-b["d"] / 2, b["d"] / 2))
                p = rot(u, b["rot"])
                if s.prop(rng.choice(keys), b["x"] + p[0], b["y"] + p[1], b["rot"] + rng.uniform(-25, 25)):
                    break


def rng_r(rng, rmin, rmax):
    return math.sqrt(rng.uniform(rmin * rmin, rmax * rmax))


def trees_scatter(s, kinds, n, rmin, rmax, rr=(5, 9), cx=0.0, cy=0.0, tries=30):
    placed = 0
    for _ in range(n):
        for _t in range(tries):
            p = polar(cx, cy, rng_r(s.rng, rmin, rmax), s.rng.uniform(0, 360))
            if s.tree(s.rng.choice(kinds), p[0], p[1], s.rng.uniform(*rr), s.rng.uniform(0, 360)):
                placed += 1
                break
    return placed


def field_ring(s, n, rmin, rmax, kinds, cx=0.0, cy=0.0, size=((46, 90), (34, 56)), tries=60):
    """Fields, pastures and meadows beyond the houses; aligned to the nearest lane so they follow the roads."""
    rng = s.rng
    lanes = s.lanes()
    placed = 0
    for _ in range(n * tries):
        if placed >= n:
            break
        p = polar(cx, cy, rng_r(rng, rmin, rmax), rng.uniform(0, 360))
        q, d = min((poly_nearest(p, pa["pts"]) for pa in lanes), key=lambda t: t[1])
        pa = min(lanes, key=lambda pa: poly_nearest(p, pa["pts"])[1])
        # lane tangent at q
        best = None
        for i in range(len(pa["pts"]) - 1):
            qq, dd = seg_nearest(p, pa["pts"][i], pa["pts"][i + 1])
            if best is None or dd < best[0]:
                best = (dd, math.degrees(math.atan2(pa["pts"][i + 1][1] - pa["pts"][i][1], pa["pts"][i + 1][0] - pa["pts"][i][0])))
        th = best[1] + rng.choice((0, 0, 90)) + rng.uniform(-12, 12)
        kind = rng.choice(kinds)
        w, dd = rng.uniform(*size[0]), rng.uniform(*size[1])
        if kind == "obst":
            w, dd = rng.uniform(50, 70), rng.uniform(40, 55)
        if s.area(kind, p[0], p[1], w, dd, th, fence=(kind in ("weide", "obst"))):
            placed += 1
    return placed


# ----------------------------------------------------------------------------- checks (independent of placement)
def check_plan(t):
    P = []

    def bad(m):
        P.append("%s: %s" % (t.id, m))

    obbs = {b["id"]: t.obb_b(b) for b in t.b}
    wo = t.wall_obbs()
    for b in t.b:
        for c in obbs[b["id"]].corners():
            if dist(c, (0, 0)) > t.R - 0.5:
                bad("building %s outside radius" % b["id"])
                break
    for i in range(len(t.b)):
        for j in range(i + 1, len(t.b)):
            if obbs[t.b[i]["id"]].overlaps(obbs[t.b[j]["id"]], 0.0):
                bad("footprints overlap %s / %s" % (t.b[i]["id"], t.b[j]["id"]))
    for b in t.b:
        if b["onWall"]:
            continue
        if any(obbs[b["id"]].overlaps(w, 0.0) for w in wo):
            bad("building %s overlaps a wall" % b["id"])
    # props and areas against buildings, walls, water, paths, each other
    items = [(p["o"], "prop " + p["key"]) for p in t.props] + [(a["o"], "area " + a["kind"]) for a in t.areas]
    for o, name in items:
        for b in t.b:
            if o.overlaps(obbs[b["id"]], 0.0) and not any(a["o"] is o and b["id"] in a["holds"] for a in t.areas):
                bad("%s at (%.0f,%.0f) overlaps building %s" % (name, o.cx, o.cy, b["id"]))
        if any(o.overlaps(w, 0.0) for w in wo):
            bad("%s at (%.0f,%.0f) overlaps a wall" % (name, o.cx, o.cy))
        probe = o.corners() + [(o.cx, o.cy)]
        if any(t.in_water(p, 0.2) for p in probe):
            bad("%s at (%.0f,%.0f) in water" % (name, o.cx, o.cy))
        for z in t.plazas:
            if name.startswith("area") and any(pt_in_poly(p, z["pts"]) for p in probe):
                bad("%s at (%.0f,%.0f) inside plaza" % (name, o.cx, o.cy))
    pr = [p for p in t.props if not p["forced"]]
    for p in pr:
        o = p["o"]
        for (x, y, hw, pid, kind) in t._ps:
            if kind == "bridge" or dist((x, y), (o.cx, o.cy)) > o.br + hw * 1.5 + 1:
                continue
            if o.contains((x, y), hw - 0.1):
                bad("prop %s at (%.0f,%.0f) sits on path %s" % (p["key"], o.cx, o.cy, pid))
                break
    for a in t.areas:
        if a.get("pathok"):
            continue
        o = a["o"]
        for (x, y, hw, pid, kind) in t._ps:
            if kind == "bridge" or dist((x, y), (o.cx, o.cy)) > o.br + hw * 1.5 + 1:
                continue
            if o.contains((x, y), hw - 0.1):
                bad("area %s at (%.0f,%.0f) overlaps path %s" % (a["kind"], o.cx, o.cy, pid))
                break
    for i in range(len(t.areas)):
        for j in range(i + 1, len(t.areas)):
            if t.areas[i]["o"].overlaps(t.areas[j]["o"], 0.0):
                bad("areas overlap %s / %s" % (t.areas[i]["kind"], t.areas[j]["kind"]))
    for z in t.plazas:
        for b in t.b:
            if any(pt_in_poly(c, z["pts"]) for c in obbs[b["id"]].corners()) and not b["passage"]:
                bad("building %s stands in plaza %s" % (b["id"], z["id"]))
    # paths through buildings / walls / water
    for p in t.paths:
        for q in poly_samples(p["pts"], 2.0):
            for b in t.b:
                if not b["passage"] and obbs[b["id"]].contains(q, p["width"] / 2 - 0.1):
                    bad("path %s cuts building %s" % (p["id"], b["id"]))
                    break
            if p["kind"] != "bridge" and t.in_water(q, p["width"] / 2 - 0.5 - 1.0 + 1.0) and t.in_water(q, 0.0):
                bad("path %s in water" % p["id"])
                break
            if any(w.contains(q, 0.0) for w in wo):
                bad("path %s crosses a wall" % p["id"])
                break
    # every door reaches a path; whole path network reaches the entry
    lanes = [p for p in t.paths if p["kind"] != "fuss"]
    for b in t.b:
        if b["noDoor"]:
            continue
        ap = tuple(b["door"]["approach"])
        q, edge, pth = min(((poly_nearest(ap, p["pts"])[0], poly_nearest(ap, p["pts"])[1] - p["width"] / 2, p) for p in lanes), key=lambda x: x[1])
        if edge > 0.8:
            sp = next((p for p in t.paths if p["id"] == b.get("spur")), None)
            if sp is None or dist(sp["pts"][0], ap) > 0.5:
                bad("door of %s not connected (gap %.1f)" % (b["id"], edge))
            else:
                e = sp["pts"][-1]
                if min(poly_nearest(e, p["pts"])[1] - p["width"] / 2 for p in lanes) > 0.8:
                    bad("spur of %s does not reach a lane" % b["id"])
                fr = (math.cos(math.radians(b["facing"])), math.sin(math.radians(b["facing"])))
                dd = dist(ap, e)
                if dd > 0.01 and ((e[0] - ap[0]) * fr[0] + (e[1] - ap[1]) * fr[1]) / dd < 0.5:
                    bad("door of %s does not face its spur" % b["id"])
    gate = [i for i, p in enumerate(t.paths) if poly_nearest(t.entry, p["pts"])[1] <= 4.0]
    if not gate:
        bad("no path reaches the entry")
    else:
        seen, fr_ = set(gate), list(gate)
        while fr_:
            i = fr_.pop()
            for j, q in enumerate(t.paths):
                if j not in seen and poly_poly_dist(t.paths[i]["pts"], q["pts"]) <= (t.paths[i]["width"] + q["width"]) / 2 + 0.6:
                    seen.add(j)
                    fr_.append(j)
        for j, q in enumerate(t.paths):
            if j not in seen:
                bad("path %s not connected to the entry" % q["id"])
    # winding streets: no street sweeping most of a circle, limited union of arc coverage, dead ends exist
    if getattr(t, "center", None):
        cx0, cy0 = t.center
        cov = [False] * 360
        for p in t.paths:
            if p["kind"] not in ("strasse", "gasse"):
                continue
            sm_ = poly_samples(p["pts"], 3.0)
            if min(dist(q, t.center) for q in sm_) < 45.0:
                continue  # streets through the middle are straight cuts, not circles
            ang_ = []
            for q in sm_:
                a_ = math.degrees(math.atan2(q[1] - cy0, q[0] - cx0))
                if ang_:
                    while a_ - ang_[-1] > 180:
                        a_ -= 360
                    while a_ - ang_[-1] < -180:
                        a_ += 360
                ang_.append(a_)
            sw = max(ang_) - min(ang_)
            if sw > t.sweep_max:
                bad("street %s sweeps %.0f degrees around the centre (max %.0f)" % (p["id"], sw, t.sweep_max))
            if sw >= 50:
                for k in range(int(min(ang_)), int(max(ang_)) + 1):
                    cov[k % 360] = True
        covd = sum(cov)
        if covd > t.cover_max:
            bad("arc streets cover %d degrees around the centre (max %d)" % (covd, t.cover_max))
        dead = []
        for p in t.paths:
            if p["kind"] not in ("strasse", "gasse"):
                continue
            for e in (p["pts"][0], p["pts"][-1]):
                if dist(e, t.entry) <= 6.0:
                    continue
                if all(poly_nearest(e, q["pts"])[1] - (q["width"] + p["width"]) / 2 > 0.6 for q in t.paths if q is not p):
                    dead.append((p["id"], e))
        t.dead_ends = dead
        if len(dead) < t.dead_min:
            bad("only %d dead ends (min %d)" % (len(dead), t.dead_min))
    # yaw variety: facings of free-standing buildings fall into at least 7 of 8 octants, no octant above 30 percent
    fs = [b["facing"] % 360 for b in t.b if not b["onWall"] and b["role"] not in ("tower",)]
    hist = [0] * 8
    for f in fs:
        hist[int(((f + 22.5) % 360) // 45)] += 1
    t.yaw_hist = hist
    n = max(1, len(fs))
    if sum(1 for h in hist if h >= 0.04 * n) < 7:
        bad("yaw variety too low %s" % hist)
    if max(hist) > 0.30 * n:
        bad("one facing dominates %s" % hist)
    return P


# ----------------------------------------------------------------------------- the four plans
HOUSE_MIX = ["h_cottage", "h_log", "h_stone", "h_long", "h_cottage", "h_stone", "h_log", "h_farm"]


def ring_ctrl(cx, cy, r, a0, a1, n, rng, jit=4.0, jr=0.0):
    pts = []
    for i in range(n + 1):
        a = a0 + (a1 - a0) * i / n
        pts.append(polar(cx, cy, r + rng.uniform(-jit, jit) + math.sin(a * 0.05) * jr, a))
    return pts


def radial_ctrl(cx, cy, ang, r0, r1, rng, wig=5.0, step=28.0):
    n = max(2, int((r1 - r0) / step))
    pts = []
    for i in range(n + 1):
        r = r0 + (r1 - r0) * i / n
        pts.append(polar(cx, cy, r, ang + rng.uniform(-wig, wig) * (0 if i == 0 else 1)))
    return pts


def wind_ctrl(cx, cy, a0, a1, r0, n, rng, wob=14.0, jit=3.0, phase=0.0, drift=0.0):
    """Winding street piece: uneven angle steps, radius that wanders (wob), drifts (drift) and is jittered."""
    w = [rng.uniform(0.7, 1.3) for _ in range(n)]
    tot = sum(w)
    pts, a, acc = [], a0, 0.0
    for i in range(n + 1):
        r = r0 + drift * i / n + wob * math.sin(phase + i * 1.15) + rng.uniform(-jit, jit)
        pts.append(polar(cx, cy, r, a))
        if i < n:
            a += (a1 - a0) * w[i] / tot
    return pts


def branch(s, pid, host_ids, cx, cy, a, rin, rout, width, kind="gasse", wig=6.0, step=26.0, near=None):
    """Lane that leaves the nearest host street (so it is connected) and runs outward at about angle a."""
    p0 = polar(cx, cy, rin, a)
    best = None
    for pa in s.paths:
        if pa["id"] in host_ids or any(pa["id"].startswith(h) for h in host_ids):
            q, d = poly_nearest(p0, pa["pts"])
            if best is None or d < best[1]:
                best = (q, d)
    q = best[0]
    rq = dist(q, (cx, cy))
    aq = math.degrees(math.atan2(q[1] - cy, q[0] - cx))
    ctrl = radial_ctrl(cx, cy, a, rq, rout, s.rng, wig=wig, step=step)
    ctrl[0] = q
    return s.route(pid, ctrl, width, kind)


def crooked(s, pid, host, frac, side, length, width, rng, kind="gasse", turn=35.0):
    """Short crooked lane (dead end) leaving a street at fraction frac of its length."""
    path = next(p for p in s.paths if p["id"] == host)
    q, tg = poly_at(path["pts"], frac * poly_len(path["pts"]))
    ang = math.degrees(math.atan2(tg[1], tg[0])) + side * rng.uniform(65, 100)
    pts, cur = [q], q
    n = max(3, int(length / 22))
    for i in range(n):
        ang += rng.uniform(-turn, turn)
        cur = (cur[0] + math.cos(math.radians(ang)) * length / n, cur[1] + math.sin(math.radians(ang)) * length / n)
        pts.append(cur)
    return s.route(pid, pts, width, kind)


def plaza_stalls(s, cx, cy, rx, ry, n):
    rng = s.rng
    placed = 0
    for _ in range(n * 60):
        if placed >= n:
            break
        a = rng.uniform(0, 360)
        f = rng.uniform(0.35, 0.8)
        p = polar(0, 0, 1.0, a)
        if s.prop("stall", cx + p[0] * rx * f, cy + p[1] * ry * f, a + 90 + rng.uniform(-20, 20), plaza_ok=True):
            placed += 1
    return placed


def plan_castle():
    s = Plan("burg_dorf", "Burg Eichenstein mit Burgweiler Eichenau", "Menschen: Ringmauer, Torhaus, Bergfried und ein Dorf, das sich um den Wassergraben legt",
             360, THEME_HUM, 3)
    rng, R = s.rng, s.R
    Cx, Cy = 0.0, 50.0
    WR, MR, RR, AR = 112.0, 150.0, 204.0, 282.0   # curtain wall, moat, ring road, outer lane radius
    PY = Cy - RR                                   # market square centre y
    s.river("bach", [(-365, -292), (-270, -306), (-190, -280), (-100, -296), (-10, -282), (70, -300), (150, -278), (240, -298), (365, -282)], 13)
    s.river("graben", ring_ctrl(Cx, Cy, MR, 0, 360, 36, rng, jit=0.0)[:-1], 14, "graben", closed=True)
    verts = []
    for k in range(12):
        verts.append(polar(Cx, Cy, WR + (0 if k in (0, 11) else rng.uniform(-3, 4)), -75 + 30 * k))
    s.wall("ringmauer", verts, 9.0, "stein")
    gate_y = verts[0][1]
    s.route("hauptstr", [(0, -354), (-16, -326), (-4, -296), (12, -262), (16, -232), (2, -196), (0, -166)], 14, "strasse")
    main = [p["id"] for p in s.paths if p["id"].startswith("hauptstr") and p["kind"] != "bridge"]
    s.plaza("markt", 4, PY, 64, 36, rough=0.20, n=13, rotd=-9)
    s.path("pl_mitte", [(0, PY - 14), (0, PY + 12), (0, PY + 34)], 12, "strasse")
    ro = wind_ctrl(Cx, Cy, -66, 38, RR + 4, 9, rng, wob=16, jit=4, phase=0.6, drift=-8)
    rw = wind_ctrl(Cx, Cy, 238, 136, RR - 6, 8, rng, wob=18, jit=4, phase=2.1, drift=10)
    s.path("pl_ost", [(0, PY), (30, PY - 2), (58, PY - 6), (ro[0][0], ro[0][1])], 9, "strasse")
    s.path("pl_west", [(0, PY), (-32, PY + 4), (-62, PY + 2), (rw[0][0], rw[0][1])], 9, "strasse")
    s.path("ring_o", ro, 10, "strasse")
    s.path("ring_w", rw, 9, "gasse")
    gate_ids = s.route("torweg", [(0, PY + 30), (0, Cy - MR - 14), (0, Cy - MR + 30), (0, gate_y + 6), (0, Cy - 20), (0, Cy + 4)], 11, "strasse")
    ang = [0, 38, 142, 180, -38, -142]
    for i, a in enumerate(ang):
        branch(s, "rad%d" % i, ["ring_o", "ring_w"], Cx, Cy, a, RR, R - 14 - (70 if i == 3 else 0), 8, wig=9, near=None)
    s.path("aussen_o", wind_ctrl(Cx, Cy, -30, 62, AR - 8, 8, rng, wob=16, jit=5, phase=1.0, drift=12), 7, "gasse")
    s.path("aussen_w", wind_ctrl(Cx, Cy, 214, 150, AR + 4, 7, rng, wob=16, jit=5, phase=3.0, drift=-10), 7, "gasse")
    crooked(s, "gassl_a", "ring_o", 0.80, 1, 80, 6, rng)
    crooked(s, "gassl_b", "ring_w", 0.70, -1, 70, 6, rng)
    crooked(s, "gassl_c", "ring_o", 0.35, -1, 55, 5.5, rng)
    s.dead_min, s.center, s.sweep_max, s.cover_max = 4, (Cx, Cy), 140.0, 262.0
    # castle interior
    s.bld_c("h_keep", 0, Cy + 54, "S", marker="Bergfried")
    s.plaza("hof", 0, Cy - 18, 40, 28, rough=0.08)
    s.path("hof_nord", [(0, gate_y + 10), (0, Cy - 18), (0, Cy + 24)], 7, "weg")
    s.path("hof_west", [(-2, Cy - 14), (-30, Cy - 2), (-44, Cy + 2)], 5, "weg")
    s.path("hof_ost", [(2, Cy - 14), (30, Cy - 8), (46, Cy - 6)], 5, "weg")
    s.path("hof_kap", [(0, Cy + 20), (-26, Cy + 22), (-33, Cy + 34), (-31, Cy + 44)], 5, "weg")
    s.path("hof_vor", [(0, Cy + 20), (26, Cy + 22), (34, Cy + 32), (37, Cy + 42)], 5, "weg")
    s.bld_c("h_gate", 0, gate_y + 2, "S", onWall=True, passage=True, noDoor=True, marker="Torhaus")
    for k in range(1, 11):
        s.bld_c("h_tower" if k % 2 else "h_towerb", verts[k][0], verts[k][1], 0, onWall=True, noDoor=True, bm=0.0)
    s.bld("h_barracks", -50, Cy + 4, "E", label="Kaserne", marker="Kaserne")
    s.bld("h_smith", 52, Cy - 4, "W", marker="Schmiede")
    s.bld("h_chapel", -36, Cy + 44, "E", label="Burgkapelle", marker="Burgkapelle")
    s.bld("h_store", 42, Cy + 42, "W", label="Vorratsspeicher", marker="Vorratshaus")
    s.bld("h_hut", 56, Cy - 40, "W", label="Backhaus")
    s.prop("well", 0, Cy - 18, 0, plaza_ok=True, force=True)
    s.area("garten", -66, Cy - 40, 24, 18, 0, fence=True)
    for p in ((-70, Cy + 62), (70, Cy + 64), (-84, Cy + 20), (84, Cy + 30), (-30, Cy + 90), (34, Cy + 92)):
        s.tree("lime", p[0], p[1], rng.uniform(6, 8))
    s.prop("barrel", 12, Cy - 30, 20, plaza_ok=True)
    s.prop("barrel", 15, Cy - 28, 0, plaza_ok=True)
    s.prop("cart", -22, Cy - 24, 40, plaza_ok=True)
    s.prop("haybale", -28, Cy - 8, 20, plaza_ok=True)
    # market square
    s.prop("well", 0, PY, 0, plaza_ok=True, force=True)
    plaza_stalls(s, 0, PY, 70, 38, 8)
    s.prop("cart", -20, PY - 8, 15, plaza_ok=True)
    s.prop("cart", 22, PY + 12, 100, plaza_ok=True)
    s.prop("barrel", -8, PY + 12, 0, plaza_ok=True)
    s.prop("crate", 6, PY - 12, 0, plaza_ok=True)
    s.near("h_inn", -112, PY, "Gasthaus zum Eisenkessel", "Gasthaus")
    s.near("h_chapel", 112, PY, "Dorfkapelle", "Dorfkapelle")
    s.near("h_store", 0, PY - 52, "Kaufmannshaus", "Kaufmannshaus")
    s.near("h_mill", 80, -262, "Eichenmuehle", "Wassermuehle", maxr=60)
    s.near("h_stable", 175, PY + 10, "Marstall des Burgherrn", "Marstall")
    keys = HOUSE_MIX
    for rid in ("ring_o", "ring_w", "aussen_o", "aussen_w"):
        for side in (1, -1):
            s.frontage(rid, side, keys, 8, 2000, 4, 4, yaw=12, bm=2.5, sparse=0.0 if rid.startswith("ring") else 0.2)
    for pid in [p["id"] for p in s.paths if p["id"].startswith("rad") or p["id"].startswith("gassl")]:
        for side in (1, -1):
            s.frontage(pid, side, keys, 14, 2000, 5, 5, yaw=14, sparse=0.12)
    for pid in main:
        for side in (1, -1):
            s.frontage(pid, side, keys, 20, 2000, 5, 6, yaw=10, sparse=0.15)
    s.infill(HOUSE_MIX + ["h_hut", "h_farm"], 36, 170, R - 24, cx=Cx, cy=Cy, dmin=10, dmax=38)
    for b in list(s.b):
        if b["role"] in ("house", "farm") and rng.random() < 0.8:
            s.garden(b["id"])
    field_ring(s, 16, 300, R - 18, ["acker", "acker", "acker", "weide", "obst", "wiese", "acker"], cx=Cx, cy=Cy)
    s.near_houses(["woodpile", "barrel", "haybale", "cart", "block", "sacks", "trough"], 0.7)
    s.scatter_props(["haystack", "woodpile", "cart", "haybale", "rock"], 30, 230, R - 12, cx=Cx, cy=Cy)
    trees_scatter(s, ["tree", "tree", "bush", "tree"], 160, 40, R - 8, rr=(5.5, 9.5))
    trees_scatter(s, ["tree", "bush"], 60, 140, R - 8, rr=(4, 6.5), cx=Cx, cy=Cy)
    s.entry = (0.0, -354.0)
    return s


def plan_church():
    s = Plan("kirchdorf", "Kirchdorf Birkenhain", "Menschen: Haufendorf um Kirchturm und Friedhof, Dorfplatz im Sueden, Bach mit Bruecke",
             270, THEME_HUM, 5)
    rng, R = s.rng, s.R
    CX, CY = 10.0, 20.0
    s.river("bach", [(-280, -225), (-200, -242), (-120, -212), (-40, -224), (20, -206), (95, -220), (170, -198), (235, -222), (280, -205)], 12)
    # churchyard (rectangle) with low wall and two lych gates
    gw, gd = 120.0, 84.0
    x0, x1, y0, y1 = CX - gw / 2, CX + gw / 2, CY - gd / 2, CY + gd / 2
    s.wall("friedhofsmauer_a", [(x0, CY + 6), (x0, y1), (x1, y1), (x1, y0), (CX + 5, y0)], 2.6, "stein")
    s.wall("friedhofsmauer_b", [(CX - 5, y0), (x0, y0), (x0, CY - 6)], 2.6, "stein")
    # winding streets instead of a ring: east arc from the green, west arc from the green, open to the north
    ab = wind_ctrl(CX, CY, -52, 70, 136, 8, rng, wob=15, jit=3, phase=0.4, drift=8)
    aw = wind_ctrl(CX, CY, 228, 112, 134, 8, rng, wob=14, jit=3, phase=2.3, drift=14)
    main = s.route("hauptstr", [(0, -264), (14, -240), (-6, -214), (-4, -186), (8, -150), (6, -112), (10, -86)], 13, "strasse")
    s.plaza("dorfplatz", 12, -92, 50, 28, rough=0.22, n=11, rotd=14)
    door_ap = (CX - K["k_church"]["d"] / 2 - APPROACH, CY)
    kw0 = poly_nearest((CX - 118, CY + 2), aw)[0]
    s.path("kirchweg", [kw0, (CX - 100, CY + 3), (CX - 80, CY - 3), (x0, CY), (door_ap[0], door_ap[1])], 5.5, "weg")
    s.path("kirchsteig", [(10, -88), (9, -60), (11, -36), (10, -22), (14, -14), (CX + 9, CY - 23 - 7)], 4.5, "weg")
    s.path("pl_ost", [(10, -90), (34, -96), (60, -90), (ab[0][0], ab[0][1])], 9, "strasse")
    s.path("pl_west", [(10, -90), (-14, -94), (-44, -88), (aw[0][0], aw[0][1])], 9, "strasse")
    s.path("arc_ost", ab, 9, "strasse")
    s.path("arc_west", aw, 8, "gasse")
    ch = s.bld_c("k_church", CX, CY, "W", area=False, marker="Dorfkirche mit Turm")
    if not ch:
        raise RuntimeError("church failed: " + s.last)
    s.areas.append(dict(kind="friedhof", o=OBB(CX, CY, gw - 3, gd - 3, 0), fence=False, holds=[ch], pathok=True, seed=7))
    s.prop("cross", CX + 52, CY - 33, 0, force=True)
    # radial lanes
    ang = [-24, 22, 60, 124, 160, 196]
    for i, a in enumerate(ang):
        branch(s, "gasse%d" % i, ["arc_ost", "arc_west"], CX, CY, a, 140, R - 12 - (60 if i in (2, 3) else 0), 7, wig=9)
    s.path("aussen_o", wind_ctrl(CX, CY, -36, 64, 196, 7, rng, wob=14, jit=4, phase=1.2, drift=10), 6.5, "gasse")
    s.path("aussen_w", wind_ctrl(CX, CY, 214, 140, 200, 6, rng, wob=14, jit=4, phase=2.9, drift=-8), 6.5, "gasse")
    crooked(s, "gassl_a", "arc_ost", 0.72, 1, 70, 5.5, rng)
    crooked(s, "gassl_b", "arc_west", 0.55, -1, 65, 5.5, rng)
    crooked(s, "gassl_c", "arc_ost", 0.30, -1, 50, 5.5, rng)
    s.dead_min, s.center, s.sweep_max, s.cover_max = 4, (CX, CY), 140.0, 262.0
    # village green + inn, smithy, tithe barn, parsonage
    s.prop("well", 12, -92, 0, plaza_ok=True, force=True)
    plaza_stalls(s, 12, -92, 56, 30, 6)
    s.prop("cart", -14, -96, 30, plaza_ok=True)
    s.prop("barrel", 36, -88, 0, plaza_ok=True)
    s.prop("barrel", 39, -86, 0, plaza_ok=True)
    s.prop("crate", -2, -100, 0, plaza_ok=True)
    s.prop("bench", 24, -78, 10, plaza_ok=True)
    s.near("h_inn", -80, -92, "Gasthaus zur Linde", "Gasthaus")
    s.near("h_smith", 88, -98, None, "Schmiede")
    s.near("k_tithe", 12, -146, "Zehntscheune", "Zehntscheune")
    s.near("k_pfarr", -86, CY + 12, "Pfarrhaus", "Pfarrhaus")
    mill = None
    mill = s.near("h_mill", -45, -185, "Birkenmuehle", "Wassermuehle", maxr=60)
    keys = HOUSE_MIX
    for rid in ("arc_ost", "arc_west"):
        for side in (1, -1):
            s.frontage(rid, side, keys, 8, 2000, 4, 4, yaw=14, bm=2.5)
    for pid in [p["id"] for p in s.paths if p["id"].startswith("gasse") or p["id"].startswith("gassl")]:
        for side in (1, -1):
            s.frontage(pid, side, keys, 12, 2000, 5, 5, yaw=14, sparse=0.12)
    for rid in ("aussen_o", "aussen_w"):
        for side in (1, -1):
            s.frontage(rid, side, keys, 6, 2000, 5, 6, yaw=12, sparse=0.18)
    for pid in main:
        for side in (1, -1):
            s.frontage(pid, side, keys, 14, 2000, 5, 6, yaw=10, sparse=0.15)
    s.infill(HOUSE_MIX + ["h_hut", "h_farm"], 26, 110, R - 22, cx=CX, cy=CY, dmin=10, dmax=36)
    for b in list(s.b):
        if b["role"] in ("house", "farm") and rng.random() < 0.8:
            s.garden(b["id"])
    # inner orchard / meadow between churchyard and ring is created by gardens; add pasture and fields outside
    field_ring(s, 12, 200, R - 14, ["acker", "acker", "weide", "obst", "wiese", "acker"], cx=CX, cy=CY)
    s.near_houses(["woodpile", "barrel", "haybale", "cart", "block", "sacks", "trough"], 0.7)
    s.scatter_props(["haystack", "woodpile", "cart", "haybale", "rock"], 24, 160, R - 12, cx=CX, cy=CY)
    trees_scatter(s, ["tree", "tree", "bush"], 140, 30, R - 8, rr=(5.5, 9.5))
    field_ring(s, 5, 70, 108, ["obst", "wiese", "obst"], cx=CX, cy=CY, size=((40, 55), (30, 44)))
    s.entry = (0.0, -264.0)
    return s


def plan_elf():
    s = Plan("elbendorf", "Elbendorf Silberlaub", "Elben: Baumhaeuser und Talane um eine Mondlichtung, Pfade statt Strassen, Bach mit Bogenbruecken",
             280, THEME_ELF, 7, ground_name="Moos")
    rng, R = s.rng, s.R
    s.river("bach", [(-120, 285), (-150, 200), (-110, 120), (-150, 40), (-170, -50), (-140, -130), (-190, -210), (-215, -290)], 12)
    s.pond("mondteich", [polar(0, 0, 21 + rng.uniform(-2, 2), a) for a in range(0, 360, 30)])
    s.plaza("lichtung", 0, 0, 70, 58, rough=0.09)
    main = s.route("hauptpfad", [(0, -274), (-22, -240), (14, -205), (-6, -170), (20, -128), (-4, -92), (0, -60)], 9, "strasse")
    s.path("mondring", ring_ctrl(0, 0, 66, 0, 360, 22, rng, jit=2)[:-1] + [polar(0, 0, 66, 0)], 6, "weg")
    ang = [-60, -15, 30, 75, 120, 165, 210]
    for i, a in enumerate(ang):
        s.route("pfad%d" % i, radial_ctrl(0, 0, a, 66, R - 14, rng, wig=7, step=30), 5.5 if i % 2 else 6.5, "gasse")
    s.route("aussenpfad", ring_ctrl(0, 0, 175, -60, 240, 22, rng, jit=8), 5, "gasse")
    for p in ((30, 20), (-30, -22), (22, -34)):
        pass
    s.prop("statue", 0, 36, 0, force=True, plaza_ok=True)
    s.prop("lantern", 14, 40, 0, force=True, plaza_ok=True)
    s.prop("lantern", -14, 40, 0, force=True, plaza_ok=True)
    s.prop("bench", 34, -22, 70, plaza_ok=True)
    s.prop("bench", -34, -20, 110, plaza_ok=True)
    s.prop("bench", 8, -40, 0, plaza_ok=True)
    # great trees first, so the houses are placed around them
    for (x, y, rr) in ((60, 92, 16), (-72, 92, 14), (122, -30, 15), (-104, -100, 14), (70, -120, 15), (-30, 150, 14), (150, 60, 13), (0, 215, 14)):
        s.tree("lumen", x, y, rr)
    s.near("e_lib", -110, 36, "Sternenbibliothek", "Sternenbibliothek")
    s.near("e_plat", 100, 16, "Grosser Talan (Halle)", "Grosser Talan")
    s.near("e_store", 56, -58, "Kraeuterhaus", "Kraeuterhaus")
    s.near("e_plat", 28, 100, "Gaestetalan", "Gaestetalan")
    keys = ["e_tree", "e_house", "e_talan", "e_tree", "e_talan", "e_house", "e_store"]
    for pid in [p["id"] for p in s.paths if p["id"].startswith("pfad")]:
        for side in (1, -1):
            s.frontage(pid, side, keys, 6, 2000, 7, 12, jitter=10, yaw=16, sparse=0.25)
    for side in (1, -1):
        s.frontage("mondring", side, keys, 4, 2000, 6, 10, jitter=8, yaw=14, sparse=0.15)
        for pid in [p["id"] for p in s.paths if p["id"].startswith("aussenpfad")]:
            s.frontage(pid, side, keys, 4, 2000, 6, 10, jitter=10, yaw=14, sparse=0.2)
    for pid in main:
        for side in (1, -1):
            s.frontage(pid, side, keys, 12, 2000, 6, 10, jitter=8, yaw=14, sparse=0.3)
    s.infill(keys, 20, 90, R - 30, dmin=8, dmax=40, yaw=26)
    for b in list(s.b):
        if b["role"] in ("elf",) and rng.random() < 0.55:
            s.garden(b["id"], depth=rng.uniform(12, 18), kind="beet")
    field_ring(s, 10, 120, R - 20, ["beet", "obst", "wiese", "beet", "obst"], size=((40, 60), (30, 46)))
    trees_scatter(s, ["willow", "tree", "bush", "willow"], 150, 30, R - 8, rr=(6, 11))
    s.scatter_props(["lantern", "bench", "rock", "statue"], 30, 40, R - 12)
    s.entry = (0.0, -274.0)
    return s


def plan_orc():
    s = Plan("orklager", "Orklager Schlackenhort", "Orks: Palisadenring mit Graben und Torbruecke, Kriegsplatz, Zeltgassen, Gruben und Schmieden",
             270, THEME_ORC, 9, ground_name="Aschelehm")
    rng, R = s.rng, s.R
    Cx = Cy = 0.0
    pr = 205.0
    verts = []
    for k in range(40):
        a = -90 + 360.0 * k / 40
        verts.append(polar(0, 0, pr + rng.uniform(-6, 7), a))
    # open the south: skip the vertices closest to the gate
    gate_half = 22
    s.entry = (0.0, -264.0)
    pts = [v for v in verts if not (v[1] < 0 and abs(v[0]) < gate_half)]
    # order vertices counter clockwise starting after the gate
    pts.sort(key=lambda v: (math.degrees(math.atan2(v[1], v[0])) + 90 + 360 - 0.001) % 360)
    left, right = (-gate_half, -pr * 0.99), (gate_half, -pr * 0.99)
    s.wall("palisade", [right] + pts + [left], 4.0, "palisade")
    s.river("graben", ring_ctrl(0, 0, 240, 0, 360, 44, rng, jit=1)[:-1], 9, "graben", closed=True)
    s.plaza("kriegsplatz", 0, -10, 62, 52, rough=0.12)
    s.pond("grube_sumpf", [polar(150, 120, 10, a) for a in range(0, 360, 45)]) if False else None
    main = s.route("tormarsch", [(0, -264), (14, -236), (-10, -196), (12, -150), (-8, -110), (0, -64)], 14, "strasse")
    ang = [-60, -12, 40, 95, 140, 190, 235]
    for i, a in enumerate(ang):
        s.route("gasse%d" % i, radial_ctrl(0, 0, a, 58, pr - 14, rng, wig=6, step=26), 8, "gasse")
    s.path("innenring", ring_ctrl(0, 0, 128, -62, 242, 20, rng, jit=6), 7, "gasse")
    s.path("pl_mitte", [(0, -64), (0, -34), (0, -10)], 12, "strasse")
    for i, a in enumerate(ang):
        s.path("sp%d" % i, [(0, -10), polar(0, -10, 30, a), polar(0, 0, 60, a)], 8, "gasse")
    s.prop("drum", 0, -10, 0, force=True, plaza_ok=True)
    s.prop("bonfire", 26, -26, 0, force=True, plaza_ok=True)
    s.prop("bonfire", -28, 8, 0, force=True, plaza_ok=True)
    s.prop("banner", -6, -34, 0, force=True, plaza_ok=True)
    s.prop("banner", 8, 20, 0, force=True, plaza_ok=True)
    s.prop("pit", 30, 10, 0, force=True, plaza_ok=True)
    s.prop("cage", -34, -30, 0, plaza_ok=True)
    s.prop("hides", -20, 32, 10, plaza_ok=True)
    s.prop("anvil", 38, -36, 0, plaza_ok=True)
    s.prop("bonepile", -12, -44, 0, plaza_ok=True)
    s.near("o_hall", 0, 112, "Haeuptlingshalle Schlackenthron", "Haeuptlingshalle")
    s.near("o_forge", 72, 38, "Schmiedefeuer", "Schmiedefeuer")
    s.near("o_vault", -76, 40, "Beutehuette", "Beutehuette")
    s.near("o_house", 112, -30, "Kaserne der Kriegsrotte", "Kaserne")
    s.near("o_house", -118, -22, "Kaserne der Schlitzer", "Kaserne")
    # gate towers and perimeter towers on the palisade
    gp = s.bld_c("o_gatepal", 0, -pr * 0.99, "S", onWall=True, passage=True, noDoor=True, marker="Palisadentor")
    s.bld_c("o_lookout", -38, -pr * 0.98 + 4, 0, onWall=True, noDoor=True)
    s.bld_c("o_lookout", 38, -pr * 0.98 + 4, 0, onWall=True, noDoor=True)
    for a in (-30, 20, 70, 110, 160, 200, 250):
        p = polar(0, 0, pr, a)
        s.bld_c("o_lookout", p[0], p[1], 0, onWall=True, noDoor=True, bm=0.0)
    # area tents: fighting pit, slave pen, ore heap
    for kind, n in (("sklavenpferch", 3), ("fuetterung", 2)):
        for _ in range(n * 300):
            p = polar(0, 0, rng_r(rng, 50, pr - 20), rng.uniform(0, 360))
            if s.area(kind, p[0], p[1], rng.uniform(26, 34), rng.uniform(22, 28), rng.uniform(0, 360), fence=True):
                break
    keys = ["o_tent", "o_hide", "o_house", "o_rtent", "o_hide", "o_long", "o_tent"]
    for i in range(len(ang)):
        for pid in [p["id"] for p in s.paths if p["id"].startswith("gasse%d" % i)]:
            for side in (1, -1):
                s.frontage(pid, side, keys, 8, 2000, 4, 5, yaw=18, jitter=5, sparse=0.15)
    for side in (1, -1):
        s.frontage("innenring", side, keys, 4, 2000, 4, 5, yaw=18, jitter=5, sparse=0.15)
    for pid in main:
        for side in (1, -1):
            s.frontage(pid, side, keys, 12, 2000, 4, 5, yaw=16, sparse=0.2)
    s.infill(keys, 18, 40, pr - 14, dmin=8, dmax=34, yaw=30)
    s.near_houses(["hides", "stakes", "bonepile", "barrel", "crate", "woodpile"], 0.55)
    s.scatter_props(["fire", "hides", "cage", "scaffold", "stakes", "bonepile", "ashrock"], 40, 40, pr - 10)
    trees_scatter(s, ["deadtree", "deadtree", "ashrock"], 40, 40, pr - 12, rr=(5, 9))
    trees_scatter(s, ["deadtree", "ashrock", "deadtree"], 70, pr + 22, R - 6, rr=(5, 10))
    s.scatter_props(["stakes", "bonepile", "ashrock"], 30, pr + 20, R - 8)
    return s


PLANS = {"burg_dorf": plan_castle, "kirchdorf": plan_church, "elbendorf": plan_elf, "orklager": plan_orc}


# ----------------------------------------------------------------------------- 2D drawing model
class Canvas:
    def __init__(s):
        s.batches = []  # [color, [polys]]
        s.texts = []

    def poly(s, color, pts):
        if len(pts) < 3:
            return
        if s.batches and s.batches[-1][0] == color:
            s.batches[-1][1].append(pts)
        else:
            s.batches.append([color, [pts]])

    def circle(s, color, c, r, n=18):
        s.poly(color, [(c[0] + r * math.cos(2 * math.pi * i / n), c[1] + r * math.sin(2 * math.pi * i / n)) for i in range(n)])

    def quad(s, color, a, b, w):
        dx, dy = b[0] - a[0], b[1] - a[1]
        l = math.hypot(dx, dy)
        if l < 1e-6:
            return
        nx, ny = -dy / l * w / 2, dx / l * w / 2
        s.poly(color, [(a[0] + nx, a[1] + ny), (b[0] + nx, b[1] + ny), (b[0] - nx, b[1] - ny), (a[0] - nx, a[1] - ny)])

    def line(s, color, pts, w, joints=True):
        for i in range(len(pts) - 1):
            s.quad(color, pts[i], pts[i + 1], w)
        if joints:
            for p in pts:
                s.circle(color, p, w / 2, 10)

    def rect(s, color, cx, cy, w, d, th=0.0):
        s.poly(color, [(cx + rot((sx * w / 2, sy * d / 2), th)[0], cy + rot((sx * w / 2, sy * d / 2), th)[1]) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))])

    def text(s, txt, x, y, size, color, align="CENTER"):
        s.texts.append((txt, x, y, size, color, align))

    def badge(s, x, y, txt, size, fg=None, bg=None, pad=2.5):
        w = 0.56 * size * len(txt) + 2 * pad
        s.rect(C["frame"], x, y, w + 1.6, size * 1.25 + 2 * pad + 1.6)
        s.rect(bg or "#f6efd9", x, y, w, size * 1.25 + 2 * pad)
        s.text(txt, x, y, size, fg or C["ink"])


def lw(b, lx, ly):
    th = math.radians(b["rot"])
    c, sn = math.cos(th), math.sin(th)
    return (b["x"] + c * lx - sn * ly, b["y"] + sn * lx + c * ly)


def lrect(cv, color, b, x0, y0, x1, y1):
    cv.poly(color, [lw(b, x0, y0), lw(b, x1, y0), lw(b, x1, y1), lw(b, x0, y1)])


def lpoly(cv, color, b, pts):
    cv.poly(color, [lw(b, p[0], p[1]) for p in pts])


def lline(cv, color, b, pts, w):
    cv.line(color, [lw(b, p[0], p[1]) for p in pts], w, joints=False)


def blob(rng, c, r, n=10, rough=0.25):
    return [(c[0] + r * (1 + rng.uniform(-rough, rough)) * math.cos(2 * math.pi * i / n),
             c[1] + r * (1 + rng.uniform(-rough, rough)) * math.sin(2 * math.pi * i / n)) for i in range(n)]


def scale_poly(pts, c, f):
    return [(c[0] + (p[0] - c[0]) * f, c[1] + (p[1] - c[1]) * f) for p in pts]


ROOFS = [("thatch", "thatch_d"), ("shingle", "shingle_d"), ("slate", "slate_d"), ("tile", "tile_d")]


def draw_building(cv, b, plan):
    hw, hd = b["w"] / 2, b["d"] / 2
    key, role = b["key"], b["role"]
    rng = random.Random(zlib.crc32(b["id"].encode()))
    ro, rd = ROOFS[b["style"] % 4]
    if plan.theme is THEME_ELF and role in ("elf", "elfhall"):
        pass
    if key in ("h_tower", "h_towerb"):
        r = hw
        cv.circle(C["stone_d"], (b["x"], b["y"]), r, 24)
        cv.circle(C["stone"], (b["x"], b["y"]), r - 1.8, 24)
        for i in range(10):
            a0, a1 = 2 * math.pi * i / 10, 2 * math.pi * (i + 1) / 10
            cv.poly(C["slate"] if i % 2 else C["slate_d"], [(b["x"], b["y"]), (b["x"] + (r - 3) * math.cos(a0), b["y"] + (r - 3) * math.sin(a0)),
                                                              (b["x"] + (r - 3) * math.cos(a1), b["y"] + (r - 3) * math.sin(a1))])
        cv.circle(C["stone_l"], (b["x"], b["y"]), 2.0, 10)
        return
    if key == "o_lookout":
        lrect(cv, C["black"], b, -hw, -hd, hw, hd)
        lrect(cv, C["plank"], b, -hw + 1.2, -hd + 1.2, hw - 1.2, hd - 1.2)
        lrect(cv, C["plank_d"], b, -hw + 6, -hd + 6, hw - 6, hd - 6)
        for k in (-1, 1):
            for m in (-1, 1):
                cv.circle(C["black"], lw(b, k * (hw - 2), m * (hd - 2)), 1.6, 8)
        lrect(cv, C["bone"], b, -2, -2, 2, 2)
        return
    if key == "h_keep":
        lrect(cv, C["stone_d"], b, -hw, -hd, hw, hd)
        lrect(cv, C["stone"], b, -hw + 1.8, -hd + 1.8, hw - 1.8, hd - 1.8)
        lrect(cv, C["slate_d"], b, -hw + 8, -hd + 8, hw - 8, hd - 8)
        for (x0, y0, x1, y1) in ((-hw + 8, -hd + 8, 0, 0), (0, 0, hw - 8, hd - 8)):
            lpoly(cv, C["slate"], b, [(x0, y0), (x1, y0), (x1, y1)])
        lpoly(cv, C["slate"], b, [(-hw + 8, hd - 8), (0, hd - 8), (0, 0)])
        for sx in (-1, 1):
            for sy in (-1, 1):
                cv.circle(C["stone_d"], lw(b, sx * (hw - 3.5), sy * (hd - 3.5)), 4.6, 14)
                cv.circle(C["stone_l"], lw(b, sx * (hw - 3.5), sy * (hd - 3.5)), 3.0, 14)
        lrect(cv, C["door"], b, -3, -hd - 0.4, 3, -hd + 2.5)
        cv.poly(C["red"], [lw(b, -1, 0), lw(b, 5, 3), lw(b, -1, 6)])
        return
    if key == "h_gate":
        lrect(cv, C["stone_d"], b, -hw, -hd, hw, hd)
        lrect(cv, C["stone"], b, -hw + 1.6, -hd + 1.6, hw - 1.6, hd - 1.6)
        lrect(cv, C["dirt_d"], b, -7, -hd, 7, hd)
        lrect(cv, C["stone_d"], b, -7.4, -hd, -6.6, hd)
        lrect(cv, C["stone_d"], b, 6.6, -hd, 7.4, hd)
        for sx in (-1, 1):
            lrect(cv, C["slate_d"], b, sx * 8.5 - 5.5 if sx < 0 else 9.0, -hd + 3, (-9.0 if sx < 0 else hw - 3), hd - 3)
        lrect(cv, C["wood_d"], b, -7, -hd + 5, 7, -hd + 7.5)
        for sx in (-1, 1):
            cv.circle(C["stone_l"], lw(b, sx * (hw - 4), -hd + 4), 3.0, 12)
            cv.circle(C["stone_l"], lw(b, sx * (hw - 4), hd - 4), 3.0, 12)
        return
    if key == "o_gatepal":
        lrect(cv, C["black"], b, -hw, -hd, hw, hd)
        lrect(cv, C["plank"], b, -hw + 1, -hd + 1, -8, hd - 1)
        lrect(cv, C["plank"], b, 8, -hd + 1, hw - 1, hd - 1)
        for sx in (-1, 1):
            for k in range(3):
                lpoly(cv, C["bone"], b, [(sx * (hw - 3 - k * 3), -hd - 2.2), (sx * (hw - 4.3 - k * 3), -hd + 0.4), (sx * (hw - 1.7 - k * 3), -hd + 0.4)])
        return
    if key == "k_church":
        # local: front (-y) end = west tower (door); nave; transept (full width, 46) at y 0..18; choir y 18..32; apse to +y end (80 deep)
        def wall(x0, y0, x1, y1):
            lrect(cv, C["stone_d"], b, x0 - 0.8, y0 - 0.8, x1 + 0.8, y1 + 0.8)
            lrect(cv, C["stone"], b, x0, y0, x1, y1)
        ap = [(math.cos(math.radians(a)) * 8.0, 32.0 + math.sin(math.radians(a)) * 8.0) for a in range(0, 181, 15)]
        lpoly(cv, C["stone_d"], b, [(x * 1.1, y + 0.3) for x, y in ap])
        lpoly(cv, C["stone"], b, ap)
        wall(-8.8, 18, 8.8, 32)
        wall(-23, 0, 23, 18)
        wall(-12.8, -24, 12.8, 16)
        wall(-8.5, -hd, 8.5, -24)
        wall(9.0, 19.5, 19.0, 31.0)  # sacristy
        # buttresses along the nave
        for sy in (-18, -10, -2):
            for sx in (-1, 1):
                lrect(cv, C["stone_d"], b, sx * 12.8 - (0 if sx > 0 else 1.6), sy, sx * 12.8 + (1.6 if sx > 0 else 0), sy + 1.4)
        # roofs: nave gable (ridge along the length), transept gable (ridge across), choir gable, apse fan, sacristy lean-to
        lrect(cv, C["slate"], b, -11.4, -23, 0, 1)
        lrect(cv, C["slate_d"], b, 0, -23, 11.4, 1)
        lline(cv, C["stone_d"], b, [(0, -23), (0, 1)], 0.8)
        lrect(cv, C["slate"], b, -22.2, 1, 22.2, 9.5)
        lrect(cv, C["slate_d"], b, -22.2, 9.5, 22.2, 17.2)
        lline(cv, C["stone_d"], b, [(-22.2, 9.5), (22.2, 9.5)], 0.8)
        lrect(cv, C["slate"], b, -7.6, 18, 0, 32)
        lrect(cv, C["slate_d"], b, 0, 18, 7.6, 32)
        lline(cv, C["stone_d"], b, [(0, 18), (0, 32)], 0.8)
        for i in range(len(ap) - 1):
            lpoly(cv, C["slate"] if i % 2 else C["slate_d"], b, [(0, 32), (ap[i][0] * 0.93, 32 + (ap[i][1] - 32) * 0.93), (ap[i + 1][0] * 0.93, 32 + (ap[i + 1][1] - 32) * 0.93)])
        lrect(cv, C["shingle_d"], b, 9.9, 20.4, 18.1, 30.1)
        lline(cv, C["shingle"], b, [(14, 20.4), (14, 30.1)], 0.7)
        # tower roof pyramid with cross
        xs = [(-7.2, -hd + 1.3), (7.2, -hd + 1.3), (7.2, -24 - 1.3), (-7.2, -24 - 1.3)]
        for i in range(4):
            lpoly(cv, C["slate"] if i % 2 else C["slate_d"], b, [(0, -hd + 8)] + [xs[i], xs[(i + 1) % 4]])
        cv.circle(C["gold"], lw(b, 0, -hd + 8), 1.3, 8)
        lline(cv, C["gold"], b, [(0, -hd + 8), (0, -hd + 5.6)], 0.7)
        # windows (light slits) along nave and transept, rose window above the door
        for sy in (-20, -12, -4):
            for sx in (-1, 1):
                lrect(cv, "#9fc3d8", b, sx * 12.8 - 0.5, sy + 0.2, sx * 12.8 + 0.5, sy + 1.2)
        for sx in (-1, 1):
            lrect(cv, "#9fc3d8", b, sx * 23 - 0.5, 7.5, sx * 23 + 0.5, 10.5)
        lrect(cv, "#9fc3d8", b, -0.6, 17.6, 0.6, 18.4)
        # doors: west portal in the tower, south and north transept doors
        lrect(cv, C["door"], b, -2.4, -hd - 0.5, 2.4, -hd + 1.8)
        lrect(cv, C["dirt_d"], b, -3.4, -hd - 2.6, 3.4, -hd - 0.5)
        for sx in (-1, 1):
            lrect(cv, C["door"], b, sx * 23 - 0.6, 12.0, sx * 23 + 0.6, 14.4)
        return
    if role in ("elf", "elfhall"):
        deck = C["elfdeck"]
        lrect(cv, C["wood_d"], b, -hw - 2.8, -hd - 2.8, hw + 2.8, hd + 2.8)
        lrect(cv, deck, b, -hw - 2.0, -hd - 2.0, hw + 2.0, hd + 2.0)
        col = [C["elfroof1"], C["elfroof2"], C["elfroof3"]][b["style"] % 3]
        cold = mix(col, "#1f3b2c", 0.35)
        el = [(hw * 0.98 * math.cos(math.radians(a)), hd * 0.96 * math.sin(math.radians(a))) for a in range(0, 360, 20)]
        lpoly(cv, cold, b, [(x * 1.04, y * 1.06) for x, y in el])
        lpoly(cv, col, b, [(x * 0.97, y * 0.97) for x, y in el])
        lpoly(cv, mix(col, "#ffffff", 0.18), b, [(x * 0.97, y * 0.5 + hd * 0.1) for x, y in el][:19])
        for t in range(-2, 3):
            lline(cv, cold, b, [(t * hw * 0.35, -hd * 0.8), (t * hw * 0.35 + (t * 0.5), hd * 0.8)], 0.7)
        lline(cv, cold, b, [(-hw * 0.95, 0), (hw * 0.95, 0)], 1.2)
        lrect(cv, C["gold"], b, -2.2, -hd - 2.4, 2.2, -hd + 0.6)
        return
    if role in ("orchouse", "orchall", "tent", "forge"):
        base = [C["hide1"], C["hide2"], C["hide3"]][b["style"] % 3]
        dark = mix(base, "#000000", 0.45)
        if key in ("o_tent", "o_hide", "o_rtent", "o_chief"):
            lrect(cv, C["black"], b, -hw - 0.7, -hd - 0.7, hw + 0.7, hd + 0.7)
            lrect(cv, base, b, -hw, -hd, 0, hd)
            lrect(cv, dark, b, 0, -hd, hw, hd)
            lline(cv, C["bone"], b, [(0, -hd - 1.5), (0, hd + 1.5)], 0.9)
            lpoly(cv, C["black"], b, [(-2.6, -hd - 0.3), (2.6, -hd - 0.3), (0, -hd + 5)])
            if key in ("o_rtent", "o_chief"):
                cv.circle(C["bone"], lw(b, 0, 0), 1.7, 10)
        elif key == "o_forge":
            lrect(cv, C["black"], b, -hw, -hd, hw, hd)
            lrect(cv, C["ash"], b, -hw + 1, -hd + 1, hw - 1, hd - 1)
            lrect(cv, C["black"], b, -hw + 4, -hd + 4, hw - 4, hd - 4)
            cv.circle("#d9622b", lw(b, 0, 2), 4.0, 12)
            cv.circle("#f3b04a", lw(b, 0, 2), 2.0, 10)
            lrect(cv, C["stone_d"], b, hw - 7, -4, hw - 3, 2)
        else:
            lrect(cv, C["black"], b, -hw - 0.8, -hd - 0.8, hw + 0.8, hd + 0.8)
            lrect(cv, C["plank_d"], b, -hw, -hd, 0, hd)
            lrect(cv, C["plank"], b, 0, -hd, hw, hd)
            for k in range(1, 6):
                lline(cv, dark, b, [(-hw + k * hw / 3, -hd), (-hw + k * hw / 3, hd)], 0.5)
            lline(cv, C["black"], b, [(-hw, 0), (hw, 0)], 1.4)
            for sx in (-1, 1):
                lpoly(cv, C["bone"], b, [(sx * hw - 2.2 * sx, 0.0), (sx * hw + 2.2 * sx, -1.1), (sx * hw + 6.0 * sx, 0.0), (sx * hw + 2.2 * sx, 1.1)])
            if role == "orchall":
                for sx in (-1, 1):
                    lpoly(cv, C["bone"], b, [(sx * (hw - 4), -hd), (sx * (hw - 1), -hd - 6), (sx * (hw - 7), -hd - 1)])
            lrect(cv, C["door"], b, -2.6, -hd - 0.5, 2.6, -hd + 1.8)
        return
    if role == "tower":
        lrect(cv, C["stone_d"], b, -hw, -hd, hw, hd)
        lrect(cv, C["stone"], b, -hw + 1.4, -hd + 1.4, hw - 1.4, hd - 1.4)
        return
    # generic human house: gabled roof, ridge along the width, door on the front edge
    lrect(cv, C["black"], b, -hw - 0.7, -hd - 0.7, hw + 0.7, hd + 0.7)
    c1, c2 = C[ro], C[rd]
    if role == "mill":
        c1, c2 = C["shingle"], C["shingle_d"]
    if role in ("shrine",):
        c1, c2 = C["slate"], C["slate_d"]
    lrect(cv, c1, b, -hw, -hd, hw, 0)
    lrect(cv, c2, b, -hw, 0, hw, hd)
    lline(cv, mix(c2, "#000000", 0.35), b, [(-hw, 0), (hw, 0)], 0.9)
    for k in range(1, int(b["w"] / 4)):
        x = -hw + k * 4
        lline(cv, mix(c1, "#000000", 0.18), b, [(x, -hd), (x, 0)], 0.35)
    if rng.random() < 0.8 and role not in ("hut",):
        cx = rng.uniform(-hw * 0.6, hw * 0.6)
        lrect(cv, C["stone_d"], b, cx - 1.6, hd * 0.25, cx + 1.6, hd * 0.25 + 3.2)
        lrect(cv, C["stone_l"], b, cx - 0.9, hd * 0.25 + 0.7, cx + 0.9, hd * 0.25 + 2.5)
    lrect(cv, C["door"], b, -2.0, -hd - 0.5, 2.0, -hd + 1.6)
    lrect(cv, C["dirt_d"], b, -3.0, -hd - 2.6, 3.0, -hd - 0.5)
    if role == "mill":
        lrect(cv, C["wood_d"], b, hw, -hd * 0.5, hw + 3.5, hd * 0.5)
        for k in range(5):
            lline(cv, C["wood_l"], b, [(hw + 0.4, -hd * 0.5 + k * hd * 0.25), (hw + 3.2, -hd * 0.5 + k * hd * 0.25)], 0.5)
    if role == "inn":
        lrect(cv, C["red"], b, -8, -hd - 2.6, 8, -hd - 0.8)
        cv.circle(C["gold"], lw(b, hw - 4, -hd - 3.5), 1.6, 8)


def draw_prop(cv, p, plan):
    k, x, y, r = p["key"], p["x"], p["y"], p["rot"]
    rng = random.Random(int(abs(x * 31 + y * 17)) + 3)
    R_ = lambda lx, ly: (x + rot((lx, ly), r)[0], y + rot((lx, ly), r)[1])

    def rc(color, w, d, ox=0, oy=0):
        c = R_(ox, oy)
        cv.rect(color, c[0], c[1], w, d, r)
    if k in ("tree", "lime"):
        cv.circle(C["tree_d"], (x, y), p["r"], 20)
        cv.circle(C["tree"], (x, y), p["r"] - 0.9, 20)
        cv.circle(C["tree_l"], (x - p["r"] * 0.22, y + p["r"] * 0.22), p["r"] * 0.58, 16)
        for i in range(5):
            a = rng.uniform(0, 6.28)
            cv.circle(C["tree_d"], (x + p["r"] * 0.55 * math.cos(a), y + p["r"] * 0.55 * math.sin(a)), p["r"] * 0.14, 8)
        if k == "lime":
            cv.circle("#c9d96a", (x + 1, y + 1), p["r"] * 0.18, 8)
    elif k == "bush":
        cv.circle(C["tree_d"], (x, y), p["r"], 14)
        cv.circle(mix(C["tree"], C["tree_l"], 0.4), (x - 0.4, y + 0.4), p["r"] - 0.8, 14)
        cv.circle(C["tree_l"], (x - p["r"] * 0.25, y + p["r"] * 0.25), p["r"] * 0.4, 10)
    elif k == "willow":
        cv.circle("#3f7a63", (x, y), p["r"], 20)
        cv.circle("#5ea68a", (x, y), p["r"] - 1.0, 20)
        for i in range(10):
            a = 2 * math.pi * i / 10
            cv.quad("#3f7a63", (x, y), (x + (p["r"] - 1) * math.cos(a), y + (p["r"] - 1) * math.sin(a)), 0.7)
        cv.circle("#8fd0b4", (x - p["r"] * 0.2, y + p["r"] * 0.2), p["r"] * 0.35, 12)
    elif k == "lumen":
        rr = p["r"] * 2.3
        plan_crowns = rr
        cv.circle("#3c7d4e", (x, y), p["r"], 16)
        cv.circle("#7cbf86", (x, y), p["r"] - 2.0, 16)
        cv.circle("#c8e9d2", (x, y), p["r"] * 0.45, 12)
        for i in range(8):
            a = 2 * math.pi * i / 8 + 0.2
            cv.circle("#f2e9a0", (x + p["r"] * 0.7 * math.cos(a), y + p["r"] * 0.7 * math.sin(a)), 1.0, 6)
    elif k == "deadtree":
        cv.circle(C["black"], (x, y), 1.8, 8)
        for i in range(6):
            a = rng.uniform(0, 6.28)
            l = p["r"] * rng.uniform(0.7, 1.2)
            e = (x + l * math.cos(a), y + l * math.sin(a))
            cv.line(C["black"], [(x, y), e], 1.1, joints=False)
            m = (x + l * 0.6 * math.cos(a), y + l * 0.6 * math.sin(a))
            cv.line(C["black"], [m, (m[0] + 4 * math.cos(a + 0.8), m[1] + 4 * math.sin(a + 0.8))], 0.7, joints=False)
    elif k in ("ashrock", "rock"):
        pts = blob(rng, (x, y), p["w"] / 2.2, 9, 0.22)
        cv.poly(C["black"] if k == "ashrock" else C["stone_d"], scale_poly(pts, (x, y), 1.1))
        cv.poly(C["ash"] if k == "ashrock" else C["stone"], pts)
        cv.poly(mix(C["ash"], "#ffffff", 0.2) if k == "ashrock" else C["stone_l"], scale_poly(pts, (x - 0.8, y + 0.8), 0.55))
    elif k == "well":
        cv.circle(C["stone_d"], (x, y), 4.6, 16)
        cv.circle(C["stone"], (x, y), 3.9, 16)
        cv.circle(C["water"], (x, y), 2.4, 12)
        cv.circle(C["water_l"], (x - 0.5, y + 0.5), 1.0, 8)
        cv.line(C["wood_d"], [R_(-4.2, 0), R_(4.2, 0)], 0.9, joints=False)
        rc(C["wood"], 8.4, 1.0)
    elif k == "stall":
        rc(C["black"], 16.8, 12.8)
        rc(C["wood"], 16, 12)
        col = [C["red"], C["blue"], "#c9a13f", "#3f7a4a"][int(abs(x + y)) % 4]
        for i in range(8):
            rc(col if i % 2 == 0 else C["white"], 2.0, 8.0, -7 + 2 * i, 1.5)
        rc(C["wood_d"], 14, 1.5, 0, -4.2)
        for ox in (-2, 3):
            cv.circle(C["fruit"] if int(abs(x)) % 2 else C["wheat"], R_(ox, -4.2), 0.9, 6)
    elif k == "cart":
        rc(C["black"], 10, 7)
        rc(C["wood"], 9.1, 5.9)
        rc(C["wood_l"], 8, 4.6)
        for ox in (-3.2, 3.2):
            rc(C["black"], 1.2, 2.2, ox, 3.4)
            rc(C["black"], 1.2, 2.2, ox, -3.4)
        rc(C["wood_d"], 5.0, 0.7, -7.0, 0)
        rc(C["wheat"], 5, 2.6, 0.5, 0)
    elif k == "woodpile":
        rc(C["black"], 9.4, 4.8)
        for i in range(8):
            cv.circle(C["wood_l"] if i % 2 else C["wood"], R_(-3.8 + i * 1.1, 0), 1.0, 7)
        rc(C["wood"], 8.8, 1.6, 0, 0.8)
        rc(C["wood_d"], 8.8, 0.5, 0, 0)
    elif k == "barrel":
        cv.circle(C["black"], (x, y), 2.1, 10)
        cv.circle(C["wood"], (x, y), 1.8, 10)
        cv.circle(C["wood_l"], (x, y), 1.0, 8)
    elif k == "haystack":
        cv.circle(C["thatch_d"], (x, y), 5.8, 14)
        cv.circle(C["wheat"], (x, y), 4.9, 14)
        cv.circle("#e8cf78", (x - 1, y + 1), 2.2, 10)
    elif k == "haybale":
        rc(C["thatch_d"], 7, 4.6)
        rc(C["wheat"], 6.5, 4.0)
        rc(C["thatch_d"], 0.5, 4.0, 0, 0)
    elif k == "trough":
        rc(C["black"], 8.4, 3.6)
        rc(C["wood"], 8, 3.2)
        rc(C["water"], 6.8, 1.8)
    elif k == "block":
        cv.circle(C["black"], (x, y), 2.2, 8)
        cv.circle(C["wood_l"], (x, y), 1.8, 8)
        rc(C["black"], 3.6, 0.5, 0, 0)
    elif k == "sacks":
        for ox, oy in ((-1.2, -0.8), (1.2, -0.6), (0, 1.0)):
            cv.circle(C["black"], R_(ox, oy), 1.5, 8)
            cv.circle("#c9bb92", R_(ox, oy), 1.2, 8)
    elif k == "crate":
        rc(C["black"], 6.4, 6.4)
        rc(C["wood"], 6, 6)
        rc(C["wood_l"], 4, 4)
        cv.line(C["wood_d"], [R_(-3, -3), R_(3, 3)], 0.4, joints=False)
    elif k == "cross":
        rc(C["stone_d"], 6, 6)
        rc(C["stone"], 5, 5)
        rc(C["stone_d"], 1.0, 4.6)
        rc(C["stone_d"], 3.4, 1.0, 0, 0.8)
    elif k == "torch":
        cv.circle(C["black"], (x, y), 1.0, 6)
        cv.circle("#f3b04a", (x, y), 0.6, 6)
    elif k == "lantern":
        cv.circle(C["wood_d"], (x, y), 1.0, 6)
        cv.circle("#fff1a0", (x, y), 0.6, 6)
    elif k == "statue":
        cv.circle(C["stone_d"], (x, y), 3.4, 12)
        cv.circle(C["stone_l"], (x, y), 2.6, 12)
        cv.circle(C["moon"], (x, y), 1.1, 8)
    elif k == "bench":
        rc(C["black"], 8.4, 3.4)
        rc(C["wood"], 8, 3)
        rc(C["wood_d"], 8, 0.8, 0, -1.0)
    elif k in ("fire", "bonfire"):
        rr = 3.4 if k == "fire" else 5.2
        for i in range(8):
            a = 2 * math.pi * i / 8
            cv.circle(C["stone_d"], (x + rr * math.cos(a), y + rr * math.sin(a)), 1.0, 6)
        cv.circle(C["black"], (x, y), rr - 0.6, 12)
        cv.circle("#d9622b", (x, y), rr * 0.7, 10)
        cv.circle("#f3b04a", (x, y), rr * 0.4, 8)
        cv.circle("#fbe8a0", (x, y), rr * 0.18, 6)
    elif k == "drum":
        cv.circle(C["black"], (x, y), 4.0, 14)
        cv.circle(C["hide3"], (x, y), 3.5, 14)
        cv.circle(C["bone"], (x, y), 1.6, 8)
    elif k == "banner":
        cv.circle(C["black"], (x, y), 0.9, 6)
        cv.poly(C["red"], [(x, y + 1), (x + 5.5, y + 0.3), (x + 3.0, y - 1.2), (x + 5.5, y - 2.5), (x, y - 2.2)])
        cv.circle(C["bone"], (x + 2.4, y - 0.7), 0.7, 6)
    elif k == "hides":
        rc(C["black"], 8.4, 4.4)
        rc(C["hide1"], 8, 4)
        rc(C["hide3"], 2.5, 3, -2, 0)
        rc(C["hide2"], 2.5, 3, 2, 0)
    elif k == "cage":
        rc(C["black"], 8.4, 8.4)
        rc(C["ash"], 8, 8)
        for i in (-2, 0, 2):
            rc(C["black"], 0.5, 8, i, 0)
            rc(C["black"], 8, 0.5, 0, i)
    elif k == "pit":
        cv.circle(C["black"], (x, y), 11.5, 22)
        cv.circle("#3a2f26", (x, y), 10.4, 22)
        cv.circle("#5b4533", (x, y), 8.2, 22)
        cv.circle("#3a2f26", (x, y), 4.5, 16)
        for i in range(12):
            a = 2 * math.pi * i / 12
            cv.circle(C["bone"], (x + 11.8 * math.cos(a), y + 11.8 * math.sin(a)), 0.9, 5)
    elif k == "stakes":
        for i in range(5):
            q = R_(-4 + i * 2, 0)
            cv.circle(C["black"], q, 0.9, 6)
            cv.poly(C["bone"], [(q[0] - 0.5, q[1]), (q[0] + 0.5, q[1]), (q[0], q[1] + 2.2)])
    elif k == "scaffold":
        rc(C["black"], 14.4, 14.4)
        rc(C["plank"], 13.6, 13.6)
        for i in (-4, 0, 4):
            rc(C["plank_d"], 0.8, 13.6, i, 0)
            rc(C["plank_d"], 13.6, 0.8, 0, i)
    elif k == "bonepile":
        for i in range(10):
            a = rng.uniform(0, 6.28)
            q = (x + rng.uniform(-2.8, 2.8), y + rng.uniform(-2.2, 2.2))
            cv.line(C["bone"], [q, (q[0] + 2.2 * math.cos(a), q[1] + 2.2 * math.sin(a))], 0.7, joints=False)
        cv.circle(C["bone"], (x, y), 1.2, 8)
    elif k == "anvil":
        rc(C["black"], 4.4, 3.4)
        rc(C["stone_d"], 4, 3)
    elif k == "pen":
        pass


def draw_area(cv, a, plan):
    o = a["o"]
    rng = random.Random(a["seed"])
    kind = a["kind"]
    th = o.th
    cx, cy, w, d = o.cx, o.cy, o.w, o.d

    def L(lx, ly):
        p = rot((lx, ly), th)
        return (cx + p[0], cy + p[1])

    def lrr(color, x0, y0, x1, y1):
        cv.poly(color, [L(x0, y0), L(x1, y0), L(x1, y1), L(x0, y1)])
    hw, hd = w / 2, d / 2
    if kind == "acker":
        base = rng.choice(("field1", "crop", "wheat", "field1"))
        lrr(C["fence"] if False else mix(C["field2"], "#000", 0.2), -hw - 0.6, -hd - 0.6, hw + 0.6, hd + 0.6)
        lrr(C["field1"], -hw, -hd, hw, hd)
        n = int(d / 3.0)
        for i in range(n):
            y = -hd + 1.5 + i * 3.0
            col = C["crop"] if base == "crop" else (C["wheat"] if base == "wheat" else C["field2"])
            lrr(col, -hw + 0.8, y, hw - 0.8, y + 1.6)
        for i in range(n):
            y = -hd + 3.0 + i * 3.0
            lrr(C["field2"], -hw + 0.8, y - 0.5, hw - 0.8, y + 0.2)
    elif kind in ("weide", "wiese"):
        lrr(mix(C["grass"], "#000", 0.2), -hw - 0.6, -hd - 0.6, hw + 0.6, hd + 0.6)
        lrr(C["grass_l"] if kind == "wiese" else C["yard"], -hw, -hd, hw, hd)
        for i in range(int(w * d / 60)):
            q = L(rng.uniform(-hw + 2, hw - 2), rng.uniform(-hd + 2, hd - 2))
            cv.circle(mix(C["grass_l"], C["wheat"], 0.4) if kind == "wiese" else C["grass_d"], q, rng.uniform(0.8, 1.6), 6)
            if kind == "wiese" and rng.random() < 0.35:
                cv.circle(rng.choice(("#f0e27a", "#e9a1c0", "#f7f2e6")), q, 0.55, 5)
        if kind == "weide":
            for i in range(rng.randrange(3, 7)):
                q = L(rng.uniform(-hw + 5, hw - 5), rng.uniform(-hd + 5, hd - 5))
                cv.circle(C["black"], q, 1.6, 8)
                cv.circle(C["white"], q, 1.3, 8)
    elif kind == "obst":
        lrr(mix(C["grass"], "#000", 0.2), -hw - 0.6, -hd - 0.6, hw + 0.6, hd + 0.6)
        lrr(C["yard"], -hw, -hd, hw, hd)
        sp = 11.0
        nx, ny = int((w - 8) / sp) + 1, int((d - 8) / sp) + 1
        for i in range(nx):
            for j in range(ny):
                q = L(-((nx - 1) * sp) / 2 + i * sp, -((ny - 1) * sp) / 2 + j * sp)
                cv.circle(C["tree_d"], q, 4.4, 12)
                cv.circle(mix(C["tree"], C["tree_l"], 0.4), q, 3.7, 12)
                for m in range(3):
                    cv.circle(C["fruit"] if (i + j) % 2 else "#e2c24a", (q[0] + rng.uniform(-2, 2), q[1] + rng.uniform(-2, 2)), 0.55, 5)
    elif kind in ("garten", "beet"):
        lrr(C["fence"], -hw - 0.5, -hd - 0.5, hw + 0.5, hd + 0.5)
        lrr(C["yard"] if kind == "garten" else "#8cc079", -hw + 0.4, -hd + 0.4, hw - 0.4, hd - 0.4)
        n = max(2, int(hd * 2 / 4.2))
        for i in range(n):
            y0 = -hd + 2 + i * (d - 4) / n
            lrr(C["bed"], -hw + 2, y0, hw - 2, y0 + (d - 4) / n * 0.62)
            for jx in range(int((w - 4) / 3.0)):
                col = C["bedg"] if kind == "garten" else rng.choice(("#c76a98", "#8fd0b4", "#e3c85a", "#b99ae0"))
                cv.circle(col, L(-hw + 3.0 + jx * 3.0, y0 + (d - 4) / n * 0.31), 0.95, 6)
    elif kind == "friedhof":
        lrr(mix(C["grass"], "#000", 0.18), -hw - 0.5, -hd - 0.5, hw + 0.5, hd + 0.5)
        lrr(C["yard"], -hw, -hd, hw, hd)
        pstep = 5.8
        paths = [p for p in plan.paths]
        for ix in range(int(w / pstep) - 1):
            for iy in range(int(d / 6.4) - 1):
                lx, ly = -hw + 5 + ix * pstep, -hd + 5 + iy * 6.4
                q = L(lx, ly)
                if rng.random() < 0.28:
                    continue
                if any(b_.get("id") and plan.obb_b(b_).contains(q, 3.5) for b_ in plan.b):
                    continue
                if any(poly_nearest(q, pa["pts"])[1] < pa["width"] / 2 + 2.0 for pa in paths if pa["kind"] != "bridge"):
                    continue
                if any(pt_in_poly(q, z["pts"]) for z in plan.plazas):
                    continue
                if any(p["o"].contains(q, 2.5) for p in plan.props):
                    continue
                rr = rng.random()
                c0 = C["grave"] if rr < 0.7 else C["stone_l"]
                cv.rect(C["black"], q[0], q[1], 2.9, 1.7, th + rng.uniform(-6, 6))
                cv.rect(c0, q[0], q[1], 2.4, 1.3, th + rng.uniform(-3, 3))
                cv.rect("#6f8f55", q[0] + 0.1, q[1] - 2.4, 2.0, 3.4, th)
                if rr > 0.86:
                    cv.rect(C["stone_d"], q[0], q[1], 0.7, 3.0, th)
                    cv.rect(C["stone_d"], q[0], q[1] + 0.4, 2.2, 0.7, th)
        for (lx, ly) in ((-hw + 6, hd - 6), (hw - 8, -hd + 7), (hw - 9, hd - 8)):
            q = L(lx, ly)
            if not any(plan.obb_b(b_).contains(q, 6) for b_ in plan.b):
                cv.circle("#2c4f27", q, 5.6, 14)
                cv.circle("#3d6a35", q, 4.6, 14)
                cv.circle("#55864a", (q[0] - 1, q[1] + 1), 2.2, 10)
    elif kind in ("sklavenpferch", "fuetterung"):
        lrr(C["black"], -hw - 0.6, -hd - 0.6, hw + 0.6, hd + 0.6)
        lrr(C["mud"], -hw, -hd, hw, hd)
        for i in range(int(w * d / 40)):
            cv.circle(C["mud_d"], L(rng.uniform(-hw + 2, hw - 2), rng.uniform(-hd + 2, hd - 2)), rng.uniform(0.8, 2.0), 7)
        for i in range(rng.randrange(3, 6)):
            q = L(rng.uniform(-hw + 4, hw - 4), rng.uniform(-hd + 4, hd - 4))
            cv.circle(C["black"], q, 1.5, 8)
            cv.circle(C["hide3"] if kind == "sklavenpferch" else C["bone"], q, 1.2, 8)
    if a.get("fence") or kind in ("sklavenpferch", "fuetterung"):
        bone = plan.theme is THEME_ORC
        col = C["bone"] if bone else C["fence"]
        ring = [L(-hw, -hd), L(hw, -hd), L(hw, hd), L(-hw, hd), L(-hw, -hd)]
        cv.line(C["black"] if bone else C["fence"], ring, 1.0, joints=False)
        for (p0, p1) in zip(ring[:-1], ring[1:]):
            l = dist(p0, p1)
            n = max(2, int(l / 5.0))
            for i in range(n + 1):
                q = (p0[0] + (p1[0] - p0[0]) * i / n, p0[1] + (p1[1] - p0[1]) * i / n)
                cv.circle(col if bone else C["wood_d"], q, 0.9, 6)


def draw_wall(cv, w, plan):
    pts, th, kind = w["pts"], w["th"], w["kind"]
    if kind == "stein":
        if th > 4:
            cv.line(C["stone_d"], pts, th + 1.6, joints=True)
            cv.line(C["stone"], pts, th - 0.4, joints=True)
            cv.line(C["stone_l"], pts, th * 0.35, joints=False)
            for i in range(len(pts) - 1):
                a, b = pts[i], pts[i + 1]
                l = dist(a, b)
                n = int(l / 3.4)
                dx, dy = (b[0] - a[0]) / l, (b[1] - a[1]) / l
                for k in range(n):
                    for sgn in (-1, 1):
                        q = (a[0] + dx * (k + 0.5) * l / n - dy * sgn * th * 0.5, a[1] + dy * (k + 0.5) * l / n + dx * sgn * th * 0.5)
                        cv.rect(C["stone_d"], q[0], q[1], 1.1, 1.1, math.degrees(math.atan2(dy, dx)))
        else:
            cv.line(C["stone_d"], pts, th + 1.0, joints=True)
            cv.line(C["stone"], pts, th - 0.4, joints=True)
    elif kind == "palisade":
        cv.line(C["black"], pts, th + 1.6, joints=True)
        cv.line(C["plank_d"], pts, th - 0.2, joints=True)
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            l = dist(a, b)
            n = max(1, int(l / 2.6))
            for k in range(n + 1):
                q = (a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n)
                cv.circle(C["black"], q, 1.45, 7)
                cv.circle(C["plank"] if k % 2 else C["wood_l"], q, 1.1, 7)
                cv.circle(C["bone"], q, 0.35, 5)


def draw_plan(plan, cv, S):
    rng = random.Random(zlib.crc32(plan.id.encode()))
    th_ = plan.theme
    grass, dirt = th_["grass"], th_["dirt"]
    h = S / 2
    cv.rect(grass, 0, 0, S, S)
    # ground variation: large soft patches
    for i in range(int(S * S / 1800)):
        c = (rng.uniform(-h, h), rng.uniform(-h, h))
        cv.poly(rng.choice(th_["patch"]), blob(rng, c, rng.uniform(10, 34), 11, 0.3))
    for i in range(int(S * S / 700)):
        c = (rng.uniform(-h, h), rng.uniform(-h, h))
        cv.circle(mix(rng.choice(th_["patch"]), "#ffffff", 0.07), c, rng.uniform(1.2, 3.4), 7)
    # dotted planning border
    for i in range(120):
        a = 2 * math.pi * i / 120
        if i % 2 == 0:
            cv.circle(C["frame"], (plan.R * math.cos(a), plan.R * math.sin(a)), 1.0, 6)
    # water
    for w in plan.water:
        if w["poly"]:
            cv.poly(C["bank"], scale_poly(w["pts"][:-1], (0, 0), 1.0) if False else blob(rng, (0, 0), 0.01, 3))
            cx = sum(p[0] for p in w["pts"][:-1]) / len(w["pts"][:-1])
            cy = sum(p[1] for p in w["pts"][:-1]) / len(w["pts"][:-1])
            cv.poly(C["bank"], scale_poly(w["pts"][:-1], (cx, cy), 1.28))
            cv.poly(C["stone"], scale_poly(w["pts"][:-1], (cx, cy), 1.14))
            cv.poly(C["water"], w["pts"][:-1])
            cv.poly(C["moon"] if plan.theme is THEME_ELF else C["water_l"], scale_poly(w["pts"][:-1], (cx, cy), 0.62))
    for w in plan.water:
        if not w["poly"]:
            col_b = mix(C["bank"], grass, 0.3)
            cv.line(mix(grass, C["bank"], 0.4), w["pts"], w["width"] + 10, joints=True)
            cv.line(C["bank"] if w["kind"] != "graben" else C["mud"], w["pts"], w["width"] + 4.0, joints=True)
            cv.line(C["water"] if w["kind"] != "graben" or plan.theme is not THEME_ORC else "#52483a", w["pts"], w["width"], joints=True)
            cv.line((C["water_l"] if plan.theme is not THEME_ORC else "#6b5e4b"), w["pts"], w["width"] * 0.35, joints=True)
    # areas base (fields etc.) before paths so paths remain on top
    for a in plan.areas:
        draw_area(cv, a, plan)
    # worn transition around paths and plazas: soft gradient, no hard edge
    steps = [(18, 0.16), (12, 0.32), (7, 0.52), (3.5, 0.74)]
    for z in plan.plazas:
        for f, t in ((1.30, 0.18), (1.20, 0.34), (1.11, 0.55), (1.04, 0.78)):
            cv.poly(mix(grass, dirt, t), scale_poly(z["pts"], z["c"], f))
    for ex, t in steps:
        for p in plan.paths:
            if p["kind"] in ("bridge",):
                continue
            ex_ = ex * (0.55 if p["kind"] == "fuss" else 1.0) * (0.8 if p["width"] < 8 else 1.0)
            cv.line(mix(grass, dirt, t), p["pts"], p["width"] + ex_, joints=True)
    for z in plan.plazas:
        cv.poly(dirt, z["pts"])
    for p in plan.paths:
        if p["kind"] == "bridge":
            continue
        cv.line(dirt, p["pts"], p["width"] + 1.2, joints=True)
    # ragged edge: pebbles, dirt flecks and grass tufts around lanes and plazas
    for p in plan.paths:
        if p["kind"] in ("bridge",):
            continue
        L = poly_len(p["pts"])
        n = int(L / (2.2 if p["kind"] != "fuss" else 5))
        for i in range(n):
            q, tg = poly_at(p["pts"], rng.uniform(0, L))
            off = (p["width"] / 2 + rng.uniform(-1.5, 7.0)) * rng.choice((-1, 1))
            c = (q[0] - tg[1] * off, q[1] + tg[0] * off)
            if plan.in_water(c, 1.0):
                continue
            col = rng.choice((dirt, mix(dirt, "#ffffff", 0.15), mix(grass, dirt, 0.6), C["dirt_d"], mix(grass, "#000", 0.2)))
            cv.circle(col, c, rng.uniform(0.5, 1.5), 6)
    for z in plan.plazas:
        for i in range(160):
            a = rng.uniform(0, 6.28)
            rr = rng.uniform(0.95, 1.28)
            c = (z["c"][0] + (max(p[0] for p in z["pts"]) - z["c"][0]) * rr * math.cos(a), z["c"][1] + (max(p[1] for p in z["pts"]) - z["c"][1]) * rr * math.sin(a))
            cv.circle(rng.choice((dirt, mix(grass, dirt, 0.6), C["dirt_d"])), c, rng.uniform(0.6, 1.8), 6)
    # wheel ruts on streets and cobbles on plazas
    for p in plan.paths:
        if p["kind"] == "strasse" and p["width"] >= 9:
            for off in (-p["width"] * 0.22, p["width"] * 0.22):
                pts = []
                for q in p["pts"]:
                    pass
                P = p["pts"]
                line = []
                for i in range(len(P)):
                    a, b = P[max(0, i - 1)], P[min(len(P) - 1, i + 1)]
                    dx, dy = b[0] - a[0], b[1] - a[1]
                    l = math.hypot(dx, dy) or 1
                    line.append((P[i][0] - dy / l * off, P[i][1] + dx / l * off))
                cv.line(mix(dirt, "#000", 0.14), line, 0.8, joints=False)
    for z in plan.plazas:
        c0 = z["c"]
        inner = scale_poly(z["pts"], c0, 0.66)
        cv.poly(mix(dirt, th_["grass"], 0.0), z["pts"])
        cv.poly(mix(dirt, C["cobble"], 0.5), scale_poly(z["pts"], c0, 0.84))
        cv.poly(th_.get("core", C["cobble"]), inner)
        for i in range(260):
            a, rr = rng.uniform(0, 6.28), math.sqrt(rng.random()) * 0.62
            q = (c0[0] + (max(p[0] for p in z["pts"]) - c0[0]) * rr * math.cos(a), c0[1] + (max(p[1] for p in z["pts"]) - c0[1]) * rr * math.sin(a))
            if pt_in_poly(q, inner):
                cv.circle(th_.get("dot", C["cobble_d"]), q, rng.uniform(0.7, 1.4), 6)
    for w in plan.water:
        if w["poly"]:
            cx = sum(p[0] for p in w["pts"][:-1]) / len(w["pts"][:-1])
            cy = sum(p[1] for p in w["pts"][:-1]) / len(w["pts"][:-1])
            cv.poly(C["bank"], scale_poly(w["pts"][:-1], (cx, cy), 1.28))
            cv.poly(C["stone"], scale_poly(w["pts"][:-1], (cx, cy), 1.14))
            cv.poly(C["water"], w["pts"][:-1])
            cv.poly(C["moon"], scale_poly(w["pts"][:-1], (cx, cy), 0.62))
            cv.circle("#ffffff", (cx - 4, cy + 4), 2.0, 8)
    # bridges
    for p in plan.paths:
        if p["kind"] != "bridge":
            continue
        a, b = p["pts"][0], p["pts"][-1]
        l = dist(a, b)
        dx, dy = (b[0] - a[0]) / l, (b[1] - a[1]) / l
        cv.quad(C["black"], a, b, p["width"] + 3)
        cv.quad(C["wood"], a, b, p["width"] + 1.2)
        n = int(l / 1.6)
        for i in range(n):
            q = (a[0] + dx * (i + 0.5) * l / n, a[1] + dy * (i + 0.5) * l / n)
            cv.quad(C["wood_d"], (q[0] - dy * p["width"] / 2, q[1] + dx * p["width"] / 2), (q[0] + dy * p["width"] / 2, q[1] - dx * p["width"] / 2), 0.25)
        for sg in (-1, 1):
            o1 = (a[0] - dy * sg * (p["width"] / 2 + 0.7), a[1] + dx * sg * (p["width"] / 2 + 0.7))
            o2 = (b[0] - dy * sg * (p["width"] / 2 + 0.7), b[1] + dx * sg * (p["width"] / 2 + 0.7))
            cv.quad(C["wood_d"], o1, o2, 1.0)
    # walls
    for w in plan.walls:
        draw_wall(cv, w, plan)
    # shadows, then buildings
    for b in plan.b:
        if b["key"] in ("h_tower", "h_towerb"):
            cv.circle(C["shadow"], (b["x"] + 1.6, b["y"] - 1.6), b["w"] / 2 + 0.5, 20)
        elif b["key"] not in ("o_gatepal",):
            cv.rect(C["shadow"] if plan.theme is not THEME_ORC else "#3f392f", b["x"] + 1.6, b["y"] - 1.6, b["w"] + 0.6, b["d"] + 0.6, b["rot"])
    for p in plan.props:
        if p["key"] in ("tree", "lime", "willow", "lumen", "bush"):
            cv.circle(C["shadow"] if plan.theme is not THEME_ORC else "#3f392f", (p["x"] + 1.4, p["y"] - 1.4), p["r"] * 0.95, 14)
    for b in plan.b:
        draw_building(cv, b, plan)
    for p in plan.props:
        draw_prop(cv, p, plan)
    # crown ring of the great elven trees (outline only, so streets stay visible)
    for p in plan.props:
        if p["key"] == "lumen":
            for i in range(48):
                a0, a1 = 2 * math.pi * i / 48, 2 * math.pi * (i + 0.6) / 48
                rr = p["r"] * 2.3
                cv.line("#2f6a45", [(p["x"] + rr * math.cos(a0), p["y"] + rr * math.sin(a0)), (p["x"] + rr * math.cos(a1), p["y"] + rr * math.sin(a1))], 0.8, joints=False)
    # markers: numbered discs
    num = 0
    out = []
    for label, bid in plan.marks:
        b = plan.bget(bid)
        if not b:
            continue
        num += 1
        out.append((num, label, b))
        bx, by = b["x"], b["y"]
        cv.circle(C["white"], (bx, by), 8.4, 20)
        cv.circle("#8b1e1e", (bx, by), 7.4, 20)
        cv.text(str(num), bx, by, 8.6 if num < 10 else 7.6, C["white"])
    return out


# ----------------------------------------------------------------------------- sheet (legend, scale bar, title)
def sheet(plan, cv, S, markers, counts):
    h = S / 2
    pw = 0.84 * S
    x0 = h + 14
    # mask outside the map square, then parchment panel
    big = 3 * S
    cv.rect(C["parch"], -h - big / 2, 0, big, big)
    cv.rect(C["parch"], h + big / 2, 0, big, big)
    cv.rect(C["parch"], 0, h + big / 2, big, big)
    cv.rect(C["parch"], 0, -h - big / 2, big, big)
    cv.rect(C["frame"], 0, 0, S + 3.0, S + 3.0) if False else None
    for (cx, cy, w, d) in ((0, h + 1.2, S + 4.8, 2.4), (0, -h - 1.2, S + 4.8, 2.4), (h + 1.2, 0, 2.4, S + 4.8), (-h - 1.2, 0, 2.4, S + 4.8)):
        cv.rect(C["frame"], cx, cy, w, d)
    px = x0 + pw / 2
    cv.rect(C["panel"], px, 0, pw, S + 2)
    cv.rect(C["frame"], x0, 0, 1.6, S + 2)
    # title band
    ty = h + 34
    cv.text(plan.title, -h, ty + 10, 26, C["ink"], "LEFT")
    cv.text(plan.subtitle, -h, ty - 12, 11.5, "#5b4a30", "LEFT")
    cv.text("Groesse %d x %d Studs (Radius %d)  -  Norden oben  -  Strasse zum Ort im Sueden" % (S - 24, S - 24, plan.R), x0, ty - 12, 11.5, "#5b4a30", "LEFT")
    # legend column 1: swatches
    sz = 12.5
    y = h - 14
    cv.text("Legende", x0 + 10, y, 17, C["ink"], "LEFT")
    y -= 22
    sw = []
    th_ = plan.theme
    grass, dirt = th_["grass"], th_["dirt"]
    elf, orc = plan.theme is THEME_ELF, plan.theme is THEME_ORC
    sw.append(("Hauptpfad (Moos und Erde)" if elf else ("Heerstrasse (Karrenspuren)" if orc else "Hauptstrasse (Karrenspuren)"), ("path", 13)))
    sw.append(("Seitenpfad" if elf else "Gasse / Nebenweg", ("path", 7)))
    sw.append(("Fussweg zur Haustuer", ("path", 3)))
    sw.append(("Lichtung (Moos, weicher Uebergang)" if elf else ("Kriegsplatz (festgetreten)" if orc else "Platz (Pflaster, Uebergang zu Erde)"), ("plaza", 0)))
    if any(w["kind"] in ("bach",) for w in plan.water):
        sw.append(("Bach", ("water", 0)))
    if any(w["kind"] == "graben" for w in plan.water):
        sw.append(("Wassergraben" if plan.theme is THEME_HUM else "Graben", ("water", 1)))
    sw.append(("Bruecke", ("bridge", 0)))
    kinds = {a["kind"] for a in plan.areas}
    for k, lab in (("acker", "Acker (Furchen)"), ("garten", "Gemuesegarten mit Zaun"), ("beet", "Kraeuterbeete"), ("obst", "Obstwiese"), ("weide", "Weide mit Tieren"),
                   ("wiese", "Blumenwiese"), ("friedhof", "Friedhof mit Mauer"), ("sklavenpferch", "Pferch"), ("fuetterung", "Schlachthof")):
        if k in kinds:
            sw.append((lab, ("area", k)))
    if plan.walls:
        sw.append(("Steinmauer" if any(w["kind"] == "stein" for w in plan.walls) else "Palisade", ("wall", 0)))
    sw.append(("Wohn- und Wirtschaftshaus", ("house", 0)))
    sw.append(("Toter Baum / Fels" if plan.theme is THEME_ORC else "Baum / Busch", ("tree", 0)))
    sw.append(("Markierte Gebaeude (Nummern)", ("mark", 0)))
    for lab, (kind, v) in sw:
        sx = x0 + 22
        if kind == "path":
            cv.rect(mix(grass, dirt, 0.4), sx, y, 40, 12 if v > 5 else 8)
            cv.rect(dirt, sx, y, 40, v if v < 13 else 10)
        elif kind == "plaza":
            cv.rect(mix(grass, dirt, 0.35), sx, y, 40, 13)
            cv.rect(dirt, sx, y, 36, 9)
            cv.rect(C["cobble"], sx, y, 24, 6)
        elif kind == "water":
            cv.rect(C["bank"] if v == 0 else C["mud"], sx, y, 40, 10)
            cv.rect(C["water"] if v == 0 or plan.theme is not THEME_ORC else "#52483a", sx, y, 40, 6.4)
        elif kind == "bridge":
            cv.rect(C["black"], sx, y, 40, 8.6)
            cv.rect(C["wood"], sx, y, 40, 7)
            for i in range(10):
                cv.rect(C["wood_d"], sx - 18 + i * 4, y, 0.5, 7)
        elif kind == "area":
            fake = dict(kind=v, o=OBB(sx, y, 40, 10, 0), fence=False, holds=[], pathok=True, seed=3)
            if v in ("acker", "weide", "wiese", "obst", "garten", "beet", "sklavenpferch", "fuetterung"):
                cv.rect(C["fence"], sx, y, 41, 11)
                col = {"acker": C["field1"], "garten": C["yard"], "beet": "#8cc079", "obst": C["yard"], "weide": C["yard"], "wiese": C["grass_l"],
                       "sklavenpferch": C["mud"], "fuetterung": C["mud"]}[v]
                cv.rect(col, sx, y, 40, 10)
                if v == "acker":
                    for i in range(3):
                        cv.rect(C["crop"], sx, y - 3 + i * 3, 38, 1.5)
                if v == "obst":
                    for i in range(3):
                        cv.circle(C["tree"], (sx - 12 + i * 12, y), 3.6, 10)
                if v in ("garten", "beet"):
                    for i in range(2):
                        cv.rect(C["bed"], sx, y - 2.5 + i * 5, 36, 2.6)
            else:
                cv.rect(C["frame"], sx, y, 41, 11)
                cv.rect(C["yard"], sx, y, 40, 10)
                for i in range(5):
                    cv.rect(C["grave"], sx - 14 + i * 7, y, 2.6, 3.2)
        elif kind == "wall":
            if any(w["kind"] == "stein" for w in plan.walls):
                cv.rect(C["stone_d"], sx, y, 42, 9)
                cv.rect(C["stone"], sx, y, 41, 7)
            else:
                cv.rect(C["black"], sx, y, 42, 6)
                for i in range(12):
                    cv.circle(C["plank"], (sx - 19 + i * 3.4, y), 1.4, 6)
        elif kind == "house":
            cv.rect(C["black"], sx, y, 22, 11)
            cv.rect(C["thatch"] if plan.theme is THEME_HUM else (C["elfroof1"] if plan.theme is THEME_ELF else C["hide1"]), sx - 5.5, y, 11, 10)
            cv.rect(C["thatch_d"] if plan.theme is THEME_HUM else (C["elfroof2"] if plan.theme is THEME_ELF else C["hide2"]), sx + 5.5, y, 11, 10)
            cv.rect(C["door"], sx, y - 5.8, 3, 1.6)
        elif kind == "tree" and plan.theme is THEME_ORC:
            cv.line(C["black"], [(sx - 12, y - 3), (sx - 6, y + 3), (sx - 1, y - 2)], 1.2, joints=False)
            cv.circle(C["black"], (sx + 8, y), 5.0, 9)
            cv.circle(C["ash"], (sx + 8, y), 4.0, 9)
        elif kind == "tree":
            cv.circle(C["tree_d"], (sx - 8, y), 5, 14)
            cv.circle(C["tree"], (sx - 8, y), 4.2, 14)
            cv.circle(C["tree_l"], (sx - 9, y + 1), 2.5, 10)
            cv.circle(C["tree_d"], (sx + 6, y), 3.2, 12)
            cv.circle(C["tree_l"], (sx + 6, y), 2.4, 12)
        elif kind == "mark":
            cv.circle(C["white"], (sx, y), 6.0, 16)
            cv.circle("#8b1e1e", (sx, y), 5.2, 16)
            cv.text("1", sx, y, 7, C["white"])
        cv.text(lab, sx + 28, y, sz, C["ink"], "LEFT")
        y -= 17
    # column 2: numbered list
    cx2 = x0 + 0.52 * pw
    yy = h - 14
    cv.text("Gebaeude", cx2, yy, 17, C["ink"], "LEFT")
    yy -= 22
    for num, label, b in markers:
        cv.circle("#8b1e1e", (cx2 + 6, yy), 5.6, 14)
        cv.text(str(num), cx2 + 6, yy, 7 if num < 10 else 6.2, C["white"])
        extra = ""
        cv.text("%s (%d x %d)" % (label, round(b["w"]), round(b["d"])) if True else label, cx2 + 16, yy, sz - 1.0, C["ink"], "LEFT")
        yy -= 16
        if yy < -h + 150:
            break
    # info block
    iy = -h + 196
    cv.text("Zahlen", x0 + 10, iy, 15, C["ink"], "LEFT")
    iy -= 18
    for line in counts:
        cv.text(line, x0 + 10, iy, sz - 1.0, C["ink"], "LEFT")
        iy -= 15
    # scale bar and north arrow
    by = -h + 24
    bx = x0 + 10
    for i in range(4):
        cv.rect(C["ink"] if i % 2 == 0 else C["white"], bx + 12.5 + i * 25, by, 25, 5)
    cv.rect(C["ink"], bx, by, 0.01, 0.01)
    for i, lab in enumerate(("0", "25", "50", "75", "100 Studs")):
        cv.text(lab, bx + i * 25, by + 11, 9.5, C["ink"], "CENTER" if i < 4 else "LEFT")
    cv.text("Massstab", bx, by + 24, 11, C["ink"], "LEFT")
    nx, ny = x0 + pw - 40, -h + 40
    cv.circle(C["ink"], (nx, ny), 17, 24)
    cv.circle(C["parch"], (nx, ny), 15.5, 24)
    cv.poly(C["red"], [(nx, ny + 15), (nx - 5, ny - 2), (nx + 5, ny - 2)])
    cv.poly(C["ink"], [(nx, ny - 15), (nx - 5, ny + 2), (nx + 5, ny + 2)])
    cv.text("N", nx, ny + 25, 12, C["ink"])
    # entry label on the map
    cv.badge(plan.entry[0] + 62, plan.entry[1] + 22, "Zufahrt (Strasse)", 8, bg="#f6efd9")


# ----------------------------------------------------------------------------- Blender rendering
def lin(h):
    r, g, b = hexrgb(h)

    def f(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (f(r), f(g), f(b), 1.0)


def render(cv, bounds, out_png, width_px):
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    x0, y0, x1, y1 = bounds
    Wc, Hc = x1 - x0, y1 - y0
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "FLAT"
    sc.display.shading.color_type = "MATERIAL"
    sc.display.shading.show_object_outline = False
    sc.display.shading.show_specular_highlight = False
    sc.display.render_aa = "16"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.render.resolution_x = int(width_px)
    sc.render.resolution_y = int(round(width_px * Hc / Wc))
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGB"
    sc.render.film_transparent = False
    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    cam.ortho_scale = Wc
    cam.sensor_fit = "HORIZONTAL"
    cam.clip_start, cam.clip_end = 1.0, 400.0
    co = bpy.data.objects.new("cam", cam)
    co.location = ((x0 + x1) / 2, (y0 + y1) / 2, 200.0)
    sc.collection.objects.link(co)
    sc.camera = co
    mats = {}

    def mat(col):
        if col not in mats:
            m = bpy.data.materials.new("m" + col)
            m.diffuse_color = lin(col)
            mats[col] = m
        return mats[col]
    z = 0.0
    dz = 0.02
    for color, polys in cv.batches:
        z += dz
        verts, faces = [], []
        for pts in polys:
            i0 = len(verts)
            for p in pts:
                verts.append((p[0], p[1], 0.0))
            faces.append(tuple(range(i0, i0 + len(pts))))
        me = bpy.data.meshes.new("mesh")
        me.from_pydata(verts, [], faces)
        me.update()
        ob = bpy.data.objects.new("o", me)
        ob.location = (0, 0, z)
        me.materials.append(mat(color))
        sc.collection.objects.link(ob)
    ztxt = z + 0.5
    for (txt, x, y, size, color, align) in cv.texts:
        cu = bpy.data.curves.new("t", "FONT")
        cu.body = txt
        cu.size = size
        cu.align_x = align
        cu.align_y = "CENTER"
        ob = bpy.data.objects.new("t", cu)
        ob.location = (x, y, ztxt)
        cu.materials.append(mat(color))
        sc.collection.objects.link(ob)
    sc.render.filepath = out_png
    bpy.ops.render.render(write_still=True)


def build_sheet(plan, out_dir, width_px=4200):
    S = 2 * plan.R + 24
    cv = Canvas()
    markers = draw_plan(plan, cv, S)
    nb = [b for b in plan.b if b["role"] not in ("tower",) and not b["onWall"]]
    houses = [b for b in nb if b["role"] in ("house", "farm", "hut", "elf", "orchouse", "tent", "forge", "store", "stable", "inn", "mill", "shrine", "church", "hall", "elfhall", "orchall")]
    counts = ["Gebaeude gesamt: %d (Tuerme/Tore/Mauer: %d)" % (len(plan.b), len(plan.b) - len(nb)),
              "Wohn-/Wirtschaftshaeuser mit Tuer: %d" % len(houses),
              "Wege: %d Strecken, davon %d Fusswege" % (len(plan.paths), sum(1 for p in plan.paths if p["kind"] == "fuss")),
              "Felder/Gaerten/Obst/Weiden: %d" % len(plan.areas),
              "Baeume und Buesche: %d" % sum(1 for p in plan.props if p["key"] in ("tree", "lime", "bush", "willow", "lumen", "deadtree")),
              "Ausrichtung (8 Himmelsrichtungen): " + "/".join(str(h) for h in plan.yaw_hist)]
    sheet(plan, cv, S, markers, counts)
    h = S / 2
    bounds = (-h - 6, -h - 6, h + 0.84 * S + 24, h + 70)
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, plan.id + ".png")
    render(cv, bounds, out, width_px)
    return out, houses


# ----------------------------------------------------------------------------- export for Studio
EXPORTS = {"kirchdorf": "village_aehrenfeld"}  # plan -> place in workspace.VierReiche
EXPORT_SKIP = ("tree", "bush", "fruit", "willow", "deadtree", "lumen", "yew", "lime")  # plants stay with the vegetation tools


def simplify(pts, tol=0.25):
    """Douglas-Peucker."""
    if len(pts) < 3:
        return list(pts)
    k, far = max(((i, seg_nearest(pts[i], pts[0], pts[-1])[1]) for i in range(1, len(pts) - 1)), key=lambda t: t[1])
    if far <= tol:
        return [pts[0], pts[-1]]
    return simplify(pts[:k + 1], tol)[:-1] + simplify(pts[k:], tol)


def export_luau(path):
    """Writes tools/studio/vr_settlement_data.luau, read by tools/studio/vr_villages.luau."""
    def num(v):
        return "%g" % (round(v, 2) + 0.0)

    def flat(pts):
        return ",".join(num(c) for p in pts for c in p)

    out = ["-- GENERATED by tools/design/settlement_plans.py --export-luau; do not edit by hand.",
           "-- Plan frame: x east, y north, entry in the south, centre 0,0, studs, angles counter-clockwise in degrees.",
           "-- buildings: id|key|kit|role|w|d|x|y|rot|doorX|doorY (front = local -y)   lanes: id|kind|width|x,y,...",
           "-- plazas: id|x,y,...   walls: id|thickness|x,y,...   areas: kind|fence|x|y|w|d|rot   props: key|x|y|w|d|rot",
           "return {"]
    for pid, place in EXPORTS.items():
        t = PLANS[pid]()
        problems = check_plan(t)
        if problems:
            raise RuntimeError("%s has %d problems, nothing exported" % (pid, len(problems)))
        rows = dict(
            buildings=["|".join([b["id"], b["key"], b["kit"], b["role"]] + [num(v) for v in (
                b["w"], b["d"], b["x"], b["y"], b["rot"] % 360, b["door"]["x"], b["door"]["y"])]) for b in t.b],
            lanes=["|".join([p["id"], p["kind"], num(p["width"]), flat(simplify(p["pts"]))]) for p in t.paths],
            plazas=["|".join([z["id"], flat(z["pts"])]) for z in t.plazas],
            walls=["|".join([w["id"], num(w["th"]), flat(w["pts"])]) for w in t.walls],
            areas=["|".join([a["kind"], "1" if a["fence"] else "0"] + [num(v) for v in (
                a["o"].cx, a["o"].cy, a["o"].w, a["o"].d, a["o"].th % 360)]) for a in t.areas],
            props=["|".join([p["key"]] + [num(v) for v in (p["x"], p["y"], p["w"], p["d"], p["rot"] % 360)])
                   for p in t.props if p["key"] not in EXPORT_SKIP])
        out += ["\t%s = {" % place, '\t\tplan = "%s",' % pid, "\t\tradius = %s," % num(t.R),
                "\t\tentry = { %s, %s }," % (num(t.entry[0]), num(t.entry[1]))]
        for key, lines in rows.items():
            out += ["\t\t%s = {" % key] + ['\t\t\t"%s",' % line for line in lines] + ["\t\t},"]
        out += ["\t},"]
        print("%s -> %s: %s" % (pid, place, ", ".join("%d %s" % (len(v), k) for k, v in rows.items())))
    out += ["}", ""]
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    print("wrote", path)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ([] if HAVE_BPY else sys.argv[1:])
    if "--export-luau" in argv:
        root = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
        export_luau(os.path.join(root, "tools", "studio", "vr_settlement_data.luau"))
        return
    check_only = "--check-only" in argv
    args = [a for a in argv if not a.startswith("--")]
    root = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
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
        plan = PLANS[n]()
        probs = check_plan(plan)
        nb = [b for b in plan.b if not b["onWall"]]
        for w_ in plan.warn:
            print("   WARN", w_)
        print("%s: buildings=%d paths=%d areas=%d props=%d yaw=%s checks=%s" % (n, len(plan.b), len(plan.paths), len(plan.areas), len(plan.props), plan.yaw_hist, "OK" if not probs else "%d problems" % len(probs)))
        for p in probs[:25]:
            print("   -", p)
        bad += len(probs)
        if not check_only and HAVE_BPY:
            out, houses = build_sheet(plan, out_dir)
            print("   wrote", out, "houses", len(houses))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
