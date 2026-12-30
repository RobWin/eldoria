"""Rarity x wear variants of the traced toy swords (Blender's bundled Python only; driver: build_traced_variants.py).

A variant is the base module's build(p) followed by a deterministic transform of the Painter BEFORE triangulation, so
traced_lib.py is used unchanged and the base meshes stay byte-identical. Rarity is the look of the fittings, gem, blade
and grip (Common ... Legendary, names as in src/server/ItemRules.luau); wear is independent (good, used, broken). In the
game rarity and durability are item state; these are only the visual variants. Variants are built with
max_tris = 3999 (under the 4000 accessory limit, written into the manifest); the base builds keep their own cap.

What a variant changes: painted vertex colours and displacement of existing vertices (notches, dents, jagged blade
contour, bigger gem, chipped tip flank), finer blade rows via a per-sword table override, and ADDED geometry: closed
rune prisms standing proud of the blade flats (Rare, Epic, Legendary; corners sample the local blade surface X), and
winged guards (Epic smaller, Legendary full) grown out of the crossguard and overlapping the blade base. Tip and pommel Y
are never moved; the width cap holds. Glowing parts (rune prisms, polished blade edges) carry the stop-name prefix
"glow." so they can later become a separate Neon part; the manifest records them.

Per-sword knobs live in PROFILES. Wear patterns are seeded from (asset id, wear) only, rune patterns from the asset id
only, so a wear row shows the same scratches in every rarity column and the glyphs are the same in every wear row.
"""

import colorsys
import hashlib
import importlib.util
import math
import random
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import traced_lib as T  # noqa: E402
sys.path.insert(0, str(HERE / "traced"))
import _dwarf_blade as D  # noqa: E402  (GLYPHS only)
from traced_lib import mix, poly, ramp, rgb  # noqa: E402

RARITIES = ("Common", "Uncommon", "Rare", "Epic", "Legendary")
WEARS = ("good", "used", "broken")

MAX_TRIS = 3999  # variants may use more triangles than the base (accessory limit is 4000)
ELF_ROWS_EXTRA = [200, 262, 338, 408, 460]
PROFILES = {
    "eldoria-weapon-toy-longsword-v2": dict(
        module="longsword_v2", gem_hue=(0.45, 0.78), collar_v=-75.0, flange=None,
        tables={"BLADE_ROWS": "ls", "COLS": "ls", "PAINT": "ls"},
        channel=("RL", "RR", "CL", "CR"), flank=("FL", "FR"),
        wing=dict(feathers=[(46, 10, 68, 228, 36), (68, 10, 100, 204, 36), (88, 8, 122, 170, 34), (106, 6, 136, 130, 30),
                            (120, 4, 138, 84, 26)], base=(44, 6), x=(7, 4)),
        rune=dict(y0=140, y1=475, pitch=56, height=40, stroke=6.5, seg=11.0, lift=3.5, sink=2.5,
                  place=lambda mod, v: (0.0, 19.0)),
        jag=dict(period=60.0, f=(0.42, 0.5, 0.8, 0.88), amp=0.2), chip=0.17),
    "eldoria-weapon-toy-elf-leafblade-v2": dict(
        module="elf_leafblade_v2", gem_hue=(0.2, 0.5), collar_v=-91.0, flange="horns",
        tables={"BLADE_ROWS": "elf"},
        channel=("F1", "F2"), flank=("L1", "RL"),
        wing=dict(feathers=[(62, 8, 90, 300, 44), (86, 10, 118, 262, 42), (110, 14, 146, 220, 40), (134, 18, 168, 170, 38),
                            (156, 26, 184, 112, 34)], base=(62, 8), x=(7, 4)),
        rune=dict(y0=185, y1=470, pitch=50, height=34, stroke=3.0, seg=60.0, lift=3.0, sink=2.0,
                  place=lambda mod, v: ((mod.column_u("F1", v) + mod.column_u("F2", v)) / 2,
                                        0.36 * (mod.column_u("F2", v) - mod.column_u("F1", v)))),
        jag=dict(period=70.0, f=(0.47, 0.53, 0.7, 0.78), amp=0.2), chip=0.17),
}

# ================================================================ rarity tables (sRGB hex)
METAL = {
    "Common": [(0, "#26282E"), (0.35, "#6A6E78"), (0.7, "#A4A8B2"), (1, "#E4E6EC")],  # plain steel
    "Uncommon": [(0, "#3A2410"), (0.35, "#8A5A28"), (0.7, "#C98C48"), (1, "#F4D6A0")],  # bronze
    "Rare": [(0, "#1C2A4A"), (0.35, "#5C7CB4"), (0.7, "#A8C4F0"), (1, "#F2F8FF")],  # blue silver
    "Epic": [(0, "#1E1236"), (0.35, "#5A3C94"), (0.7, "#A688DC"), (1, "#F0E6FF")],  # violet silver
    "Legendary": [(0, "#5A2200"), (0.3, "#B8560A"), (0.6, "#F59A1C"), (0.85, "#FFD24A"), (1, "#FFF6C8")],  # orange gold
}
GEM = {
    "Uncommon": [(0, "#0A3A22"), (0.3, "#1F7A4A"), (0.5, "#3FB070"), (0.7, "#7ADBA0"), (0.86, "#C6F6DC"), (1, "#F2FFF8")],
    "Rare": [(0, "#0A2E7A"), (0.3, "#1E62C8"), (0.5, "#3C8EEA"), (0.7, "#66B4FA"), (0.86, "#A4DAFF"), (1, "#E8F8FF")],
    "Epic": [(0, "#2A0A5A"), (0.3, "#6A2CC0"), (0.5, "#9A5CEE"), (0.7, "#BC8CFA"), (0.86, "#DCC4FF"), (1, "#F6EEFF")],
    "Legendary": [(0, "#5A0A00"), (0.3, "#B02010"), (0.5, "#FF5A20"), (0.7, "#FFA040"), (0.86, "#FFD890"), (1, "#FFF6E0")],
}
RUNE = {"Rare": "#38A8FF", "Epic": "#C77CFF", "Legendary": "#FFB02A"}
RUNE_HOT = 0.82  # Epic/Legendary rune tops: this much towards white (near-white-hot), the sunk base keeps the glow colour
EDGE_GLOW = {"Epic": "#F0DCFF", "Legendary": "#FFF0B0"}
# Epic/Legendary blade: the base blade's light (luminance) is mapped through a bright saturated ramp, no shading, no tint
BLADE_HOT = {
    "Epic": [(0, "#4B14B8"), (0.35, "#8A3CFF"), (0.65, "#A866FF"), (0.88, "#D2A0FF"), (1, "#F2E6FF")],
    "Legendary": [(0, "#C03A08"), (0.35, "#FF7A12"), (0.65, "#FFB327"), (0.88, "#FFE27A"), (1, "#FFFBE0")],
}
CHANNEL = {"Epic": "#2B0B66", "Legendary": "#4A1204"}  # colour-only dark rune channel
FLANK_WHITE = 0.5  # core flanks beside the channel: this much towards white
WING = {  # per-feather gradient root to tip
    "Epic": [(0, "#34107C"), (0.3, "#7A33F0"), (0.65, "#B070FF"), (0.9, "#DDBBFF"), (1, "#F2E4FF")],
    "Legendary": [(0, "#8A1A06"), (0.28, "#F05A10"), (0.6, "#FF9A18"), (0.85, "#FFD055"), (1, "#FFEFA8")],
}
DIM = {"good": 1.0, "used": 0.9, "broken": 0.7}
GLOW_RARITIES = ("Epic", "Legendary")
BLADE_TINT = {"Uncommon": ("#3FB59A", 0.0, 0.28), "Rare": ("#5C9CFF", 0.14, 0.34), "Epic": ("#9A5CFF", 0.30, 0.46),
              "Legendary": ("#F2B43A", 0.42, 0.55)}  # colour, whole blade, centre line
GRIP_TINT = {"Uncommon": ("#4A2C12", 0.30), "Rare": ("#2E4A82", 0.42), "Epic": ("#5B2E8C", 0.46),
             "Legendary": ("#8A1E10", 0.46)}
RUST = [(0, "#3A1A0A"), (0.4, "#7A3412"), (0.75, "#B5561C"), (1, "#D9822E")]
CLOTH = ("#DCD2B4", "#A99D7C")
DULL = {"good": 0.0, "used": 0.08, "broken": 0.2}


# ================================================================ small helpers
def lum(c):
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x


def smooth(a, b, x):
    t = clamp((x - a) / (b - a))
    return t * t * (3 - 2 * t)


def tint(c, col, k):
    """Move c towards colour `col`, keeping c's own light and shade."""
    t = rgb(col)
    ratio = (lum(c) + 0.02) / (lum(t) + 0.02)
    target = tuple(clamp(x * ratio ** 0.9) for x in t)
    return mix(c, target, k)


def grey(c, k):
    return mix(c, (lum(c),) * 3, k)


def shade(c, f):
    return tuple(clamp(x * f) for x in c)


def _h(*ints):
    n = 2166136261
    for i in ints:
        n = ((n ^ (i & 0xFFFFFFFF)) * 16777619) & 0xFFFFFFFF
        n ^= n >> 13
    return n / 0xFFFFFFFF


def vnoise(x, y, z, seed):
    ix, iy, iz = math.floor(x), math.floor(y), math.floor(z)
    fx, fy, fz = (smooth(0, 1, q - math.floor(q)) for q in (x, y, z))
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (fx if dx else 1 - fx) * (fy if dy else 1 - fy) * (fz if dz else 1 - fz)
                out += w * _h(ix + dx, iy + dy, iz + dz, seed)
    return out


def fbm(x, y, z, seed):
    return 0.65 * vnoise(x, y, z, seed) + 0.35 * vnoise(2.1 * x, 2.1 * y, 2.1 * z, seed + 7)


def seed_of(*parts):
    return int(hashlib.sha256("|".join(parts).encode()).hexdigest()[:8], 16)


# ================================================================ module loading
def _hex(c):
    return "#%02X%02X%02X" % tuple(round(clamp(x) * 255) for x in c)


def longsword_tables(mod):
    """Variant-only blade tables of the human longsword: six base columns plus the channel columns CL/CR (+-0.26, with the
    ridge RL/RR the dark rune channel) and the flank columns FL/FR (+-0.44, the light core flanks); coarser rows between the
    runes. Colours of the new columns are blends of the base columns, so Common..Rare look as before."""
    base = {n: dict(PAINT=mod.PAINT[n], h=h, f=f) for n, f, h in mod.COLS}

    def blend(a, b, w):
        vs = sorted({v for v, _ in mod.PAINT[a]} | {v for v, _ in mod.PAINT[b]})
        return [(v, _hex(mix(ramp(mod.PAINT[a], v), ramp(mod.PAINT[b], v), w))) for v in vs]

    paint = dict(mod.PAINT)
    for s, (outer, ridge) in ((-1, ("BL", "RL")), (1, ("BR", "RR"))):
        tag = "L" if s < 0 else "R"
        paint["F" + tag] = blend(outer, ridge, (abs(base[outer]["f"]) - 0.44) / (abs(base[outer]["f"]) - 0.04))
        paint["C" + tag] = blend(outer, ridge, (abs(base[outer]["f"]) - 0.26) / (abs(base[outer]["f"]) - 0.04))
    cols = [("OL", -1.0, 8), ("BL", -0.675, 13), ("FL", -0.44, 16), ("CL", -0.26, 17), ("RL", -0.04, 18), ("RR", 0.04, 18),
            ("CR", 0.26, 17), ("FR", 0.44, 16), ("BR", 0.675, 13), ("OR", 1.0, 8)]
    rows = [0, 36, 62, 100, 118] + list(range(138, 451, 24)) + [485, 520, 560]
    return {"BLADE_ROWS": rows, "COLS": cols, "PAINT": paint}


def load_base(asset_id):
    prof = PROFILES.get(asset_id)
    if prof is None:
        raise SystemExit(f"no variant profile for {asset_id!r}; known: {', '.join(PROFILES)}")
    path = HERE / "traced" / f"{prof['module']}.py"
    spec = importlib.util.spec_from_file_location(f"traced_{path.stem}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.BASE_TABLES = {k: getattr(mod, k) for k in prof["tables"]}  # the untouched base tables, for the base hash
    if prof["tables"].get("COLS") == "ls":  # longsword: columns for the rune channel and its light flanks, coarser rows
        prof = dict(prof, tables=longsword_tables(mod))
    if prof["tables"].get("BLADE_ROWS") == "elf":  # extra rows between the drawn ones (tuples (v, overrides))
        rows = list(mod.BLADE_ROWS) + [(v, {}) for v in ELF_ROWS_EXTRA]
        prof = dict(prof, tables={"BLADE_ROWS": sorted(rows, key=lambda r: r[0])})
    if mod.CONFIG.asset_id != asset_id:
        raise SystemExit(f"{path.name}: CONFIG.asset_id {mod.CONFIG.asset_id!r} != {asset_id!r}")
    return mod, prof


# ================================================================ the transform
class Ctx:
    def __init__(self, cfg, prof, ymin, ytip, rarity, wear):
        self.cfg, self.prof, self.rarity, self.wear = cfg, prof, rarity, wear
        self.glow = {"stopPrefix": "glow."}
        self.s = (ytip - ymin) / (cfg.v_tip - cfg.v_end)  # metres per trace unit
        self.seed = seed_of(cfg.asset_id, wear)  # wear pattern: same in every rarity column
        self.rng = random.Random(self.seed)
        self.span = cfg.v_tip - cfg.v_end
        self.wing = {}  # vertex -> (t along the feather, feather index)
        self.chan, self.flank = {}, {}  # blade vertex -> weight of the rune channel / its light flank
        self.rune_tops = []
        self.metrics = None

    def frac(self, v):
        return (v - self.cfg.v_end) / self.span


def classify(p, ctx):
    """role per vertex: blade, metal, gem, leather"""
    lo, hi = ctx.prof["gem_hue"]
    role, gems = {}, []
    for v, col in p.colour.items():
        tag = p.tags[v]
        name = p.stops.get(v, "")
        if tag == "blade":
            role[v] = "blade"
            continue
        if v in ctx.wing:
            role[v] = "wing"
            continue
        h, sat, _ = colorsys.rgb_to_hsv(*col)
        if name.startswith(("gem.", "pgem.", "plate.gem")) or (tag in ("guard", "pommel") and lo <= h <= hi and sat > 0.3):
            role[v] = "gem"
            gems.append(v)
        elif tag == "grip" and v.co.y <= ctx.prof["collar_v"]:
            role[v] = "leather"
        else:
            role[v] = "metal"
    ls = [lum(p.colour[v]) for v in gems] or [0, 1]
    ctx.gem_lo, ctx.gem_span = min(ls), max(max(ls) - min(ls), 1e-3)
    return role


def edge_info(p, ctx, blade):
    """per blade vertex: (sign, is_edge, half width) from per-side row maxima (trace units)."""
    bins = {}
    for v in blade:
        z = v.co.z
        key = (z >= 0, round(v.co.y / 10))
        bins[key] = max(bins.get(key, 0.0), abs(z))
    info = {}
    for v in blade:
        z = v.co.z
        b = round(v.co.y / 10)
        hw = max(bins.get((z >= 0, b + d), 0.0) for d in (-1, 0, 1))
        info[v] = (1 if z >= 0 else -1, hw > 1 and abs(z) >= 0.9 * hw, max(hw, 1.0))
    return info


def apply_rarity(p, ctx, role, info):
    r = ctx.rarity
    cfg = ctx.cfg
    cu = 0.03 / ctx.s  # centre line half width in trace units
    for v, kind in role.items():
        c = p.colour[v]
        if kind == "metal":
            t = clamp((lum(c) - 0.12) / 0.85)
            c = mix(c, ramp(METAL[r], t), 0.85)
        elif kind == "wing":
            t, k = ctx.wing[v]
            c = ramp(WING[r], clamp(0.9 * t + 0.1 * (k % 2) + 0.04 * k / 4))
        elif kind == "gem":
            t = (lum(c) - ctx.gem_lo) / ctx.gem_span
            c = ramp(METAL["Common"], 0.15 + 0.5 * t) if r == "Common" else ramp(GEM[r], clamp(t))
        elif kind == "leather" and r in GRIP_TINT:
            c = tint(c, *GRIP_TINT[r])
        elif kind == "blade":
            if r in GLOW_RARITIES:
                c = ramp(BLADE_HOT[r], clamp((lum(c) - 0.28) / 0.88))
                if info[v][1]:  # polished edge: lighter
                    c = mix(c, (1, 1, 1), 0.35)
                w = ctx.chan.get(v, 0.0)
                if w > 0:  # colour-only dark rune channel
                    c = mix(c, rgb(CHANNEL[r]), w)
                w = ctx.flank.get(v, 0.0)
                if w > 0:  # light core flanks beside the channel
                    c = mix(c, (1, 1, 1), FLANK_WHITE * w)
            elif r in BLADE_TINT:
                col, whole, centre = BLADE_TINT[r]
                sign, edge, hw = info[v]
                k = whole + (centre - whole) * (1 - smooth(0, cu, abs(v.co.z)))
                if edge:  # polished edge: brighter, less tint
                    c = mix(c, (1, 1, 1), 0.10 if r != "Common" else 0.0)
                    k *= 0.5
                c = tint(c, col, k)
        p.colour[v] = c


def pick_edge_verts(ctx, info, side, lo_f, hi_f, ymin_gap, chosen):
    cands = sorted((v for v, (sg, edge, hw) in info.items() if edge and sg == side
                    and lo_f < ctx.frac(v.co.y) < hi_f and all(abs(v.co.y - c) > ymin_gap for c in chosen)),
                   key=lambda v: v.index)
    return ctx.rng.choice(cands) if cands else None


def scratches(p, ctx, role, n, side_sign):
    """Light and dark longitudinal streaks on one broad face, along existing vertex columns (vertex-colour resolution)."""
    blade = sorted((v for v, k in role.items() if k == "blade" and v.co.x * side_sign > 0), key=lambda v: v.index)
    if not blade:
        return
    tol = 0.012 / ctx.s
    for i in range(n):
        z0 = ctx.rng.choice(blade).co.z
        y0 = ctx.cfg.v_end + ctx.rng.uniform(0.22, 0.75) * ctx.span
        y1 = y0 + ctx.rng.uniform(0.10, 0.30) / ctx.s
        light = i % 3 != 2
        for v in blade:
            d = abs(v.co.z - z0)
            if d < tol and y0 <= v.co.y <= y1:
                w = 1 - d / tol
                p.colour[v] = mix(p.colour[v], (1.0, 1.0, 1.0) if light else (0.10, 0.10, 0.13), 0.75 * w)


def notches(p, ctx, role, info, count, depth_m, long_m):
    chosen = []
    depth, ln = depth_m / ctx.s, long_m / ctx.s
    for i in range(count):
        side = 1 if i % 2 == 0 else -1
        v0 = pick_edge_verts(ctx, info, side, 0.2, 0.85, 0.12 / ctx.s, chosen)
        if v0 is None:
            continue
        chosen.append(v0.co.y)
        for v, (sg, edge, hw) in info.items():
            if sg != side or not edge:
                continue
            d = abs(v.co.y - v0.co.y)
            if d < ln:
                f = 1 - d / ln
                z = v.co.z
                v.co.z = math.copysign(max(abs(z) - depth * f, 0.3 * abs(z)), z)
                p.colour[v] = mix(p.colour[v], (0.97, 0.97, 0.99) if d < ln * 0.4 else (0.2, 0.17, 0.15), 0.55 * f)


def dents(p, ctx, role, info, count, depth_f, radius_m):
    rad = radius_m / ctx.s
    for i in range(count):
        side = 1 if ctx.rng.random() < 0.5 else -1
        cands = sorted((v for v, k in role.items() if k == "blade" and v.co.x * side > 0 and not info[v][1]
                        and 0.3 < ctx.frac(v.co.y) < 0.8 and abs(v.co.z) < 0.7 * info[v][2]), key=lambda v: v.index)
        if not cands:
            continue
        c = ctx.rng.choice(cands)
        for v, k in role.items():
            if k != "blade" or v.co.x * side <= 0:
                continue
            d = math.hypot(v.co.y - c.co.y, v.co.z - c.co.z)
            if d < rad:
                f = 0.5 + 0.5 * math.cos(math.pi * d / rad)
                v.co.x *= 1 - depth_f * f
                ring = smooth(0.0, 0.5, f) * (1 - smooth(0.5, 1.0, f))
                p.colour[v] = mix(shade(p.colour[v], 1 - 0.3 * f), (1, 1, 1), 0.2 * ring)


def rust_and_dull(p, ctx, role, info):
    w = ctx.wear
    dull = DULL[w]
    thr_blade = {"good": 9.0, "used": 0.68, "broken": 0.50}[w]
    thr_metal = {"good": 9.0, "used": 9.0, "broken": 0.60}[w]
    for v, kind in role.items():
        if kind == "gem":
            if w != "good":
                p.colour[v] = shade(p.colour[v], 1 - 0.4 * dull)
            continue
        c = p.colour[v]
        thr = thr_blade if kind == "blade" else thr_metal
        c = shade(grey(c, 2.0 * dull), 1 - 0.8 * dull) if kind in ("blade", "metal", "wing") else shade(grey(c, dull), 1 - 1.2 * dull)
        if thr < 5:
            x, y, z = v.co.x * ctx.s * 38, v.co.y * ctx.s * 16, v.co.z * ctx.s * 38
            n = fbm(x, y, z, ctx.seed)
            bias = 0.22 * (1 - ctx.frac(v.co.y)) ** 2 + (0.14 if kind == "blade" and info[v][1] else 0.0)
            m = smooth(thr, thr + 0.16, n + bias)
            c = mix(c, ramp(RUST, fbm(x * 2.3, y * 2.3, z * 2.3, ctx.seed + 3)), 0.9 * m)
        p.colour[v] = c


def grip_wear(p, ctx, role):
    leather = [v for v, k in role.items() if k == "leather"]
    if not leather or ctx.wear == "good":
        return
    ys = sorted({round(v.co.y, 3) for v in leather})
    top, bot = ys[-1], ys[0]
    for v in leather:
        c = p.colour[v]
        n = fbm(v.co.x * ctx.s * 40, v.co.y * ctx.s * 25, v.co.z * ctx.s * 40, ctx.seed + 5)
        c = shade(c, 1 - 0.12 * (DULL[ctx.wear] / 0.2) * 0.8 - 0.1 * n)
        if ctx.wear == "broken":  # bandage over the worn middle of the grip, bulging a little
            f = (top - v.co.y) / max(top - bot, 1e-6)
            if 0.12 < f < 0.82:
                idx = ys.index(round(v.co.y, 3))
                cloth = mix(rgb(CLOTH[0]), rgb(CLOTH[1]), (idx % 2) * 0.8 + 0.2 * n)
                c = mix(shade(cloth, 0.8 + 0.3 * lum(c)), c, 0.1)
                win = smooth(0.12, 0.22, f) * (1 - smooth(0.72, 0.82, f))
                g = 1 + 0.06 * win
                v.co.x *= g
                v.co.z *= g
        p.colour[v] = c


def horns(p, ctx):
    """Legendary elf guard: lift the outer top of the guard (displacement only)."""
    guard = [v for v, t in p.tags.items() if t == "guard"]
    umax = max(abs(v.co.z) for v in guard)
    for v in guard:
        u = abs(v.co.z)
        if u > 0.72 * umax and v.co.y > -5:
            v.co.y += 55 * smooth(0.72 * umax, umax, u) * (1.0 if v.co.y > 20 else 0.35)


def wings(p, ctx, scale):
    """Epic/Legendary: a feathered wing on each side growing upward out of the crossguard (its base lies inside the arm)
    with the inner edge overlapping the blade edge. Part tag guard, so wear and rarity colours apply."""
    w = ctx.prof["wing"]
    bu, bv = w["base"]
    xo, xa = w["x"]
    sc = lambda u, v: (bu + (u - bu) * scale[0], bv + (v - bv) * scale[1])  # noqa: E731
    with p.part("guard"):
        faces = []
        for sign in (1, -1):
            for k, (ru, rv, tu, tv, wd) in enumerate(w["feathers"]):
                (ru, rv), (tu, tv) = sc(ru, rv), sc(tu, tv)
                wd *= 0.5 * (scale[0] + scale[1])
                ln = math.hypot(tu - ru, tv - rv)
                du, dv = (tu - ru) / ln, (tv - rv) / ln
                nu, nv = -dv, du  # perpendicular, nu < 0 is the inner side
                pt = lambda a, b: (ru + du * ln * a + nu * wd * b, rv + dv * ln * a + nv * wd * b)  # noqa: E731
                # pointed feather: root edge, widest at 38 % of the length, tip; per-vertex t = position along the feather
                ring = [(pt(0.0, -0.42), 0.0, None), (pt(0.38, -0.5), 0.5, "l"), (pt(1.0, 0.0), 1.0, "tip"),
                        (pt(0.38, 0.5), 0.5, "r"), (pt(0.0, 0.42), 0.0, None)]
                xk = xo + 3 * (k % 2)  # alternate thickness so overlapping feathers layer
                rings = {}
                for side in (1, -1):
                    vs = []
                    for (u, v), t, name in ring:
                        vert = p.v(sign * u, v, side * xk, (0.5, 0.5, 0.5), "glow.wing" if name else None)
                        ctx.wing[vert] = (t, k)
                        vs.append(vert)
                    cu, cv = pt(0.5, 0.0)
                    apex = p.v(sign * cu, cv, side * (xk + xa), (0.5, 0.5, 0.5), "glow.wing")
                    ctx.wing[apex] = (0.75, k)
                    rings[side] = vs
                    faces += p.fan(vs, apex)
                faces += p.grid([rings[1], rings[-1]], closed=True)
        p.finish(faces)
    ctx.glow["wingVertices"] = sum(1 for v in ctx.wing if p.stops.get(v))


class Surf:
    """Blade flat height lookup: x of the blade surface at trace (u, v) on one side, from the blade faces as they are."""

    def __init__(self, p, role):
        self.tris = {1: [], -1: []}
        for f in p.bm.faces:
            vs = list(f.verts)
            if not all(role.get(v) == "blade" for v in vs):
                continue
            if all(v.co.x > 0 for v in vs):
                side = 1
            elif all(v.co.x < 0 for v in vs):
                side = -1
            else:
                continue
            q = [(-v.co.z, v.co.y, v.co.x) for v in vs]
            for i in range(1, len(q) - 1):
                self.tris[side].append((q[0], q[i], q[i + 1]))

    def x(self, side, u, v):
        best, bx = -1e9, None
        for (a, b, c) in self.tris[side]:
            d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
            if abs(d) < 1e-12:
                continue
            l1 = ((b[1] - c[1]) * (u - c[0]) + (c[0] - b[0]) * (v - c[1])) / d
            l2 = ((c[1] - a[1]) * (u - c[0]) + (a[0] - c[0]) * (v - c[1])) / d
            l3 = 1 - l1 - l2
            m = min(l1, l2, l3)
            if m > best:
                best, bx = m, l1 * a[2] + l2 * b[2] + l3 * c[2]
                if m >= -1e-9:
                    break
        return bx


def runes(p, ctx, role):
    """Rare/Epic/Legendary: angular glyphs as closed prisms slightly proud of both blade flats. Every prism corner samples
    the local blade surface X (ridge, fullers), so it neither floats nor sinks. Pattern depends on the asset only."""
    r = ctx.rarity
    cfgr = ctx.prof["rune"]
    surf = Surf(p, role)
    glow = rgb(RUNE[r])
    dim = DIM[ctx.wear]
    if r in GLOW_RARITIES:  # near-white-hot top inside the dark channel, saturated glow colour at the sunk base
        top = shade(mix(glow, (1, 1, 1), RUNE_HOT), dim)
        bot = shade(glow, dim)
    else:
        top = shade(mix(glow, (1, 1, 1), 0.15), dim)
        bot = shade(glow, 0.6 * dim)
    stroke_h = cfgr["stroke"] / 2
    asset_seed = seed_of(ctx.cfg.asset_id)
    y, n, tris, nverts = cfgr["y0"], 0, 0, 0
    height = cfgr["height"]
    while y + height <= cfgr["y1"]:
        vc = y + height / 2
        uc, g = cfgr["place"](ctx.mod, vc)
        gl = D.GLYPHS[int(_h(n, 11, asset_seed) * len(D.GLYPHS)) % len(D.GLYPHS)]
        for si, (ua, va, ub, vb) in enumerate(gl):
            a = (uc + g * ua, vc - height / 2 + height * va)
            b = (uc + g * ub, vc - height / 2 + height * vb)
            ln = math.hypot(b[0] - a[0], b[1] - a[1])
            dx, dy = (b[0] - a[0]) / ln, (b[1] - a[1]) / ln
            e = 0.7 * stroke_h
            a, b = (a[0] - dx * e, a[1] - dy * e), (b[0] + dx * e, b[1] + dy * e)
            ln += 2 * e
            segs = max(1, math.ceil(ln / cfgr["seg"]))
            for side in (1, -1):
                rings = []
                with p.part("blade"):
                    for i in range(segs + 1):
                        t = i / segs
                        cu, cv = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
                        pl, pr = (cu - dy * stroke_h, cv + dx * stroke_h), (cu + dy * stroke_h, cv - dx * stroke_h)
                        xl, xr = surf.x(side, *pl), surf.x(side, *pr)
                        nm = f"glow.rune.{n}.{si}.{side}.{i}"
                        rings.append([p.v(pl[0], pl[1], xl - side * cfgr["sink"], bot, nm + ".bl"),
                                      p.v(pl[0], pl[1], xl + side * cfgr["lift"], top, nm + ".tl"),
                                      p.v(pr[0], pr[1], xr + side * cfgr["lift"], top, nm + ".tr"),
                                      p.v(pr[0], pr[1], xr - side * cfgr["sink"], bot, nm + ".br")])
                    faces = p.grid(rings, closed=True) + [p.f(*rings[0][::-1]), p.f(*rings[-1])]
                    p.finish(faces)
                tris += 8 * segs + 4
                nverts += 4 * (segs + 1)
        y += cfgr["pitch"]
        n += 1
    ctx.rune_tops = [top]
    ctx.glow["runeTriangles"] = tris
    ctx.glow["runeVertices"] = nverts
    ctx.glow["runeGlyphs"] = n


def edge_glow(p, ctx, role, info):
    col = rgb(EDGE_GLOW[ctx.rarity])
    dim = DIM[ctx.wear]
    n = 0
    for v, kind in role.items():
        if kind == "blade" and info[v][1] and 0.12 < ctx.frac(v.co.y) < 0.97:
            p.colour[v] = shade(mix(p.colour[v], col, 0.8), dim)
            p.stops[v] = "glow.edge"
            n += 1
    ctx.glow["edgeVertices"] = n


def jagged(p, ctx, role, info):
    """Epic/Legendary: flame-like serrated blade contour. Edge columns grow outward along a saw tooth leaning to the tip;
    the inner columns follow less. Only |z| changes, the tip Y and the tip vertex stay."""
    j = ctx.prof["jag"]
    f0, f1, f2, f3 = j["f"]
    amp = j["amp"] * (1.0 if ctx.rarity == "Legendary" else 0.75)
    for v, kind in role.items():
        if kind != "blade":
            continue
        sign, edge, hw = info[v]
        f = ctx.frac(v.co.y)
        win = smooth(f0, f1, f) * (1 - smooth(f2, f3, f))
        if win <= 0:
            continue
        ph = 0.0 if sign > 0 else 0.5
        t = (((v.co.y - ctx.cfg.v_end) / j["period"]) + ph) % 1.0
        w = clamp((abs(v.co.z) / hw - 0.5) / 0.5)
        v.co.z *= 1 + amp * win * w * (t * 1.3 - 0.25)


def big_gems(p, ctx, role):
    """Epic/Legendary: enlarge every gem cluster about its centre and brighten it."""
    gems = sorted((v for v, k in role.items() if k == "gem"), key=lambda v: v.co.y)
    s_yz, s_x = (1.28, 1.35) if ctx.rarity == "Legendary" else (1.18, 1.2)
    clusters, cur = [], []
    for v in gems:
        if cur and v.co.y - cur[-1].co.y > 45:
            clusters.append(cur)
            cur = []
        cur.append(v)
    if cur:
        clusters.append(cur)
    for cl in clusters:
        cy = sum(v.co.y for v in cl) / len(cl)
        cz = sum(v.co.z for v in cl) / len(cl)
        for v in cl:
            v.co.y = cy + (v.co.y - cy) * s_yz
            v.co.z = cz + (v.co.z - cz) * s_yz
            v.co.x *= s_x
            p.colour[v] = mix(p.colour[v], (1, 1, 1), 0.12)


def chip_tip(p, ctx, role):
    """Broken: a bite out of one tip flank (|z| shrinks, tip vertex and tip Y untouched)."""
    side = 1 if seed_of(ctx.cfg.asset_id, "chip") % 2 else -1
    yc, half = ctx.cfg.v_tip - 0.09 * ctx.span, 0.07 * ctx.span
    for v, kind in role.items():
        if kind != "blade" or v.co.z * side <= 0 or v.co.y >= ctx.cfg.v_tip:
            continue
        w = smooth(0, 1, 1 - abs(v.co.y - yc) / half) if abs(v.co.y - yc) < half else 0.0
        if w > 0:
            v.co.z *= 1 - 0.55 * w
            p.colour[v] = mix(p.colour[v], (0.12, 0.1, 0.1), 0.5 * w)


def set_channel(p, ctx, blade):
    """Blade vertices in the columns of the rune channel and of its light flanks (by the base column names), faded in and out
    along the runes' Y range. The channel only changes colours."""
    c = ctx.prof["rune"]
    for v in blade:
        name = p.stops.get(v, "")
        col = name.split(".", 1)[1].split("@")[0] if name.startswith("blade.") else ""
        w = smooth(c["y0"] - 34, c["y0"] - 6, v.co.y) * (1 - smooth(c["y1"] - 40, c["y1"] - 3, v.co.y))
        if w > 0 and col in ctx.prof["channel"]:
            ctx.chan[v] = w
        elif w > 0 and col in ctx.prof["flank"]:
            ctx.flank[v] = w


def pct(xs, q):
    xs = sorted(xs)
    i = q * (len(xs) - 1)
    lo = int(math.floor(i))
    hi = min(lo + 1, len(xs) - 1)
    return xs[lo] + (xs[hi] - xs[lo]) * (i - lo)


def measure(p, ctx, role, info):
    """HSV of the blade body (blade vertices without polished edge and without rune channel); rune tops vs channel."""
    body = [colorsys.rgb_to_hsv(*p.colour[v]) for v, k in role.items() if k == "blade" and not info[v][1] and v not in ctx.chan]
    m = {"bodyVertices": len(body)}
    for name, i in (("sat", 1), ("val", 2)):
        xs = [h[i] for h in body]
        for q in (10, 50, 90):
            m[f"{name}P{q}"] = round(pct(xs, q / 100), 4)
    if ctx.rune_tops:
        top = colorsys.rgb_to_hsv(*ctx.rune_tops[0])
        chan = [colorsys.rgb_to_hsv(*p.colour[v])[2] for v, w in ctx.chan.items() if w >= 0.9]
        m["runeTopSat"], m["runeTopVal"] = round(top[1], 4), round(top[2], 4)
        if chan:
            m["channelValP50"] = round(pct(chan, 0.5), 4)
            m["runeChannelContrast"] = round(top[2] - m["channelValP50"], 4)
    ctx.metrics = m


def transform(p, ctx):
    r, w = ctx.rarity, ctx.wear
    if r == "Legendary" and ctx.prof.get("flange") == "horns":
        horns(p, ctx)
    if r in GLOW_RARITIES:
        wings(p, ctx, (1.0, 1.0) if r == "Legendary" else (0.8, 0.62))
    role = classify(p, ctx)
    blade = [v for v, k in role.items() if k == "blade"]
    info = edge_info(p, ctx, blade)
    if r in GLOW_RARITIES:
        set_channel(p, ctx, blade)
    apply_rarity(p, ctx, role, info)
    if r in GLOW_RARITIES:
        jagged(p, ctx, role, info)
        big_gems(p, ctx, role)
    if w != "good":
        rust_and_dull(p, ctx, role, info)
        scratches(p, ctx, role, 6 if w == "used" else 12, 1)
        scratches(p, ctx, role, 4 if w == "used" else 8, -1)
        grip_wear(p, ctx, role)
        notches(p, ctx, role, info, 2 if w == "used" else 4, 0.011 if w == "used" else 0.02,
                0.06 if w == "used" else 0.07)
        dents(p, ctx, role, info, 1 if w == "used" else 2, 0.25 if w == "used" else 0.45, 0.14)
    if w == "broken":
        chip_tip(p, ctx, role)
    if r in RUNE:  # after classify and wear: the prisms sample the final blade surface
        runes(p, ctx, role)
    if r in GLOW_RARITIES:
        edge_glow(p, ctx, role, info)
    measure(p, ctx, role, info)


def variant_build(mod, prof, cfg, ymin, ytip, rarity, wear):
    ctx = Ctx(cfg, prof, ymin, ytip, rarity, wear)
    ctx.mod = mod

    def build(p):
        mod.build(p)
        transform(p, ctx)
    build.ctx = ctx
    return build
