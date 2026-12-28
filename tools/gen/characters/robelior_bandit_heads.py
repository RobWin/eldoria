"""Head variants for the modular Robelior human bandit: faces, rough hair, beards and small head accessories. No clothes, hoods or masks.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/robelior_bandit_heads.py -- [--stats] [--render DIR] [--sheets varianten,einzeln] [--samples N]

--stats builds everything and checks triangles, closed meshes, option ids and that no scalp shows inside the hairline (exit code 1 on a failure).
--render writes varianten.png (combined heads) and einzeln.png (every part; hair also from behind and from above) to DIR.

build_heads(f) returns a robelior_human.Kit with rows (slot, option, "Head", skin | hair | fixed) like build_base(f). Everything here is modelled
directly on the surface of the shared head (robelior_head.Form), so it follows the head form by itself: do NOT run robelior_head.carry() over it.
HAIRS[option][2] is the reference tint of a hair mesh, as in robelior_human; any colour of HAIR_COLOURS can be multiplied onto it. Beard meshes are
authored as ratios to the hair colour (the exporter stores beards unchanged and the runtime multiplies the hair colour), so a beard matches the hair.
Own procedural work, deterministic.
"""
import argparse
import math
import re
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import robelior_head as HD  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_lib as T  # noqa: E402
from toy_lib import A, ball, mix, plate, step, sweep, unit  # noqa: E402

MAX_TRIANGLES, HAIR_TRIANGLE_LIMIT = 19000, 12000
GOLD, IRON, BONE = "#e0a72e", "#8b8f98", "#e8dcc0"

HAIRS = {  # id -> palette (gaps, clumps, tips); tips = reference tint
    "bandit_shaved_sides": ("#2c1a10", "#573420", "#7d5030"), "bandit_mohawk": ("#4c140c", "#94291a", "#cf4a26"),
    "bandit_long_greasy": ("#17120f", "#2f2620", "#4d4036"), "bandit_topknot": ("#0f0e13", "#23222b", "#3e3c48"),
    "bandit_stubble_bald": ("#4a372b", "#5c463a", "#6e574a"), "bandit_messy_crop": ("#6d4a1e", "#a87a35", "#d6aa58"),
    "bandit_dreads": ("#2a1d15", "#4e3727", "#765640")}
HAIR_COLOURS = {"black": "#3e3c48", "dark_brown": "#5a3a24", "brown": "#7d5030", "rust": "#b5532a", "red": "#cf4a26", "dirty_blond": "#c79a50", "ash": "#8d8378", "grey": "#b4b2ae"}
BEARD_RATIO = ("#8c8885", "#c4c0bd", "#ffffff")           # ratios to the hair colour, not colours

EXPRESSIONS = {  # keys of robelior_head.EXPRESSIONS (brows: his right, his left)
    "bandit_grim": dict(brows=((1.0, -.03), (1.0, -.03)), mouth=[(-.20, -.345), (-.09, -.300), (.09, -.300), (.20, -.345)]),
    "bandit_scarred": dict(brows=((1.0, .0), (1.0, .02)), mouth=[(-.21, -.315), (-.10, -.305), (.06, -.31), (.21, -.275)],
                           scar=[([(.33, -.08), (.40, -.20), (.45, -.32), (.48, -.43)], .046, .050), ([(.31, -.27), (.53, -.17)], .036, .042),
                                 ([(-.55, .10), (-.42, -.09), (-.30, -.20)], .042, .046), ([(-.19, .47), (-.07, .36), (.03, .26)], .044, .052)]),
    "bandit_patched": dict(brows=((1.0, .0), (.8, .05)), mouth=[(-.215, -.275), (-.12, -.305), (.02, -.312), (.18, -.300)],
                           scar=[([(.30, -.17), (.36, -.30), (.40, -.42)], .044, .048), ([(.25, .47), (.21, .34), (.22, .20)], .044, .052)]),
    "bandit_broken_grin": dict(brows=((1.0, .02), (.75, .07)), open=(.275, .20)),
    "bandit_sneer": dict(brows=((1.0, -.04), (.6, .10)), mouth=[(-.225, -.330), (-.10, -.322), (.05, -.305), (.16, -.255), (.255, -.205)]),
    "bandit_stubble": dict(brows=((.85, -.01), (.85, -.01)), mouth=[(-.19, -.300), (-.06, -.312), (.08, -.308), (.19, -.285)]),
    "bandit_weathered": dict(brows=((.55, .0), (.55, .0)), mouth=[(-.19, -.325), (-.07, -.304), (.07, -.304), (.19, -.325)],
                             scar=[([(-.24, .385), (0, .365), (.24, .385)], .034, .050), ([(-.22, .490), (0, .470), (.22, .490)], .034, .050),
                                   *[([(s * .27, -.165), (s * .335, -.25), (s * .34, -.36)], .034, .044) for s in (-1, 1)],
                                   *[([(s * .40, z0), (s * .53, z1)], .026, .034) for s in (-1, 1) for z0, z1 in ((.02, .07), (-.05, -.08))]])}
BROWS = {"bandit_weathered": "#8f8a84", "bandit_broken_grin": "#5a2a14", "bandit_scarred": "#2a1a14"}
STUBBLED = {"bandit_stubble": 1.0, "bandit_grim": .45, "bandit_weathered": .40}      # strength of the shadow in the skin colour itself
FACES = list(EXPRESSIONS)
BEARDS = ["bandit_goatee", "bandit_handlebar", "bandit_bushy", "bandit_braid", "bandit_chops"]
HEADBANDS = {"bandit_red_cloth": ("#a02a22", "#6f1a17"), "bandit_dark_studded": ("#33271f", "#1f1713")}
EYEPATCHES = {"bandit_left": 1, "bandit_right": -1}
EARRINGS = ["bandit_gold_hoop", "bandit_iron_pair", "bandit_fang"]
DESC = {
    "face": {"bandit_grim": "grim, lowered brows and a hard mouth", "bandit_scarred": "four scars cut into cheeks and forehead",
             "bandit_patched": "leather patch over his left eye with a scar running under it", "bandit_broken_grin": "grin with missing and broken teeth",
             "bandit_sneer": "sneer, one brow raised, a tooth showing", "bandit_stubble": "flat look with a stubble shadow", "bandit_weathered": "old, wrinkled, grey brows"},
    "hairstyle": {"bandit_shaved_sides": "shaved sides, long top brushed back", "bandit_mohawk": "red mohawk on a shaved head", "bandit_long_greasy": "long greasy strands with a middle parting",
                  "bandit_topknot": "hair pulled up into a knot", "bandit_stubble_bald": "shaved to stubble", "bandit_messy_crop": "short messy crop", "bandit_dreads": "thick matted dreadlocks"},
    "beard": {"bandit_goatee": "pointed goatee with a thin moustache", "bandit_handlebar": "handlebar moustache", "bandit_bushy": "wild full beard",
              "bandit_braid": "chin beard braided with a bone bead", "bandit_chops": "side whiskers joined to a moustache", "none": "nothing"},
    "headband": {"bandit_red_cloth": "red cloth band knotted at the back", "bandit_dark_studded": "dark leather band with iron studs", "none": "nothing"},
    "eyepatch": {"bandit_left": "leather patch over his left eye", "bandit_right": "leather patch over his right eye", "none": "nothing"},
    "earring": {"bandit_gold_hoop": "one gold hoop in his left ear", "bandit_iron_pair": "iron hoops in both ears", "bandit_fang": "fang on a gold ring in his right ear", "none": "nothing"},
}
# label, face, hair, beard, headband, eyepatch, earring, hair colour, skin tone
PRESETS = [
    ("Cutthroat", "bandit_scarred", "bandit_mohawk", "none", "none", "none", "bandit_iron_pair", "red", "human_light"),
    ("Old wolf", "bandit_weathered", "bandit_long_greasy", "bandit_bushy", "none", "none", "none", "grey", "human_light"),
    ("One-Eye", "bandit_patched", "bandit_topknot", "bandit_goatee", "none", "none", "bandit_gold_hoop", "black", "human_tan"),
    ("Grinner", "bandit_broken_grin", "bandit_messy_crop", "none", "bandit_red_cloth", "none", "none", "dirty_blond", "human_fair"),
    ("Enforcer", "bandit_grim", "bandit_stubble_bald", "bandit_handlebar", "none", "none", "bandit_gold_hoop", "dark_brown", "human_light"),
    ("Smuggler", "bandit_sneer", "bandit_shaved_sides", "bandit_chops", "none", "none", "none", "rust", "human_light"),
    ("Raider", "bandit_stubble", "bandit_dreads", "none", "bandit_dark_studded", "none", "bandit_fang", "brown", "human_brown"),
    ("Poacher", "bandit_grim", "bandit_long_greasy", "none", "bandit_dark_studded", "none", "none", "black", "human_fair"),
    ("Brawler", "bandit_broken_grin", "bandit_stubble_bald", "bandit_braid", "none", "bandit_right", "none", "red", "human_light"),
    ("Lookout", "bandit_stubble", "bandit_messy_crop", "none", "none", "none", "none", "dark_brown", "human_tan"),
    ("Highwayman", "bandit_scarred", "bandit_topknot", "bandit_handlebar", "bandit_red_cloth", "none", "bandit_gold_hoop", "brown", "human_dark"),
    ("Deserter", "bandit_weathered", "bandit_shaved_sides", "bandit_goatee", "none", "bandit_left", "none", "ash", "human_fair"),
    ("Marauder", "bandit_sneer", "bandit_mohawk", "bandit_bushy", "none", "none", "bandit_fang", "black", "human_tan"),
    ("Thief", "bandit_sneer", "bandit_messy_crop", "none", "bandit_dark_studded", "none", "bandit_gold_hoop", "red", "human_fair"),
    ("Butcher", "bandit_scarred", "bandit_stubble_bald", "bandit_bushy", "bandit_red_cloth", "none", "none", "black", "human_light"),
    ("Drifter", "bandit_patched", "bandit_dreads", "bandit_braid", "none", "none", "bandit_iron_pair", "dirty_blond", "human_light"),
    ("Ringleader", "bandit_grim", "bandit_shaved_sides", "bandit_braid", "none", "none", "bandit_gold_hoop", "black", "human_light"),
    ("Veteran", "bandit_weathered", "bandit_stubble_bald", "bandit_chops", "none", "bandit_right", "bandit_iron_pair", "grey", "human_tan"),
]


# ---------------------------------------------------------------- points on the shared head (form units)
class Surface:
    """Azimuth 0 = front, 90 = his left; elevation from the middle of the head; off = distance over the skin."""

    def __init__(self, hd):
        self.hd, self.c = hd, A([0, 0, hd.z0 + hd.mid])
        self.k = dict(w=hd.w, d=hd.d, half=hd.half, radius=hd.r, edge=hd.edge, pillow=hd.pillow)

    def normal(self, q):
        h = A([self.hd.w, self.hd.d, self.hd.half])
        return unit(np.sign(q) * np.abs(q / h) ** 3 / h)

    def widen(self, q):
        q = q.copy()
        q[:, 0] *= self.hd.widen(q[:, 2] + self.hd.mid)
        return q

    def at(self, az, el, off=0.0):
        """(points, normals) for arrays of azimuth, elevation, height."""
        az, el, off = np.broadcast_arrays(np.asarray(az, float), np.asarray(el, float), np.asarray(off, float))
        a, e = np.radians(az.ravel()), np.radians(el.ravel())
        d = np.stack([np.sin(a) * np.cos(e), -np.cos(a) * np.cos(e), np.sin(e)], 1)
        q = d * HD._reach(d, **self.k)[:, None]
        n = self.normal(q)
        return self.widen(q) + self.c + n * off.ravel()[:, None], n

    def wall(self, az, h, off=0.0):
        """Points at height h over the neck joint; below the jaw the wall simply continues straight down."""
        az, h, off = np.broadcast_arrays(np.asarray(az, float), np.asarray(h, float), np.asarray(off, float))
        a, u = np.radians(az.ravel()), np.maximum(h.ravel() - self.hd.mid, -.30)
        d = np.stack([np.sin(a), -np.cos(a), 0 * a], 1)
        lo, hi = np.zeros(len(a)), np.full(len(a), 2.0)
        for _ in range(40):
            m = (lo + hi) / 2
            inside = HD._outside(d * m[:, None] + np.stack([0 * u, 0 * u, u], 1), **self.k) < 0
            lo, hi = np.where(inside, m, lo), np.where(inside, hi, m)
        q = d * lo[:, None] + np.stack([0 * u, 0 * u, u], 1)
        n = unit(self.normal(q) * [1, 1, 0] + d * .05)
        p = self.widen(q) + n * off.ravel()[:, None]
        p[:, 2] = self.hd.z0 + h.ravel()
        return p, n

    def front(self, x, h, off=0.0):
        """Point on the face at x and height h below / above the eye line."""
        z = self.hd.eye + h
        return A([x, float(self.hd.y(x, z)) - off, z])


def strand(pts, nn, w, h, pal, m=10, peak=.45, start=.5, sharp=2.0, ns=8):
    """Creased pointed leaf along pts, the clump shape of the toy wig (toy_human.wig)."""
    prof = lambda k: np.where(k < peak, start + (1 - start) * np.sin(np.pi / 2 * k / peak), np.clip(1 - (np.maximum(k - peak, 0) / (1 - peak)) ** sharp, 0, 1))  # noqa: E731
    g = sweep(pts, lambda k: w * prof(k) + .003, lambda k: h * prof(k) + .003, nn,
              lambda k: mix(mix(pal[0], pal[1], step(-.35, .25, k)), pal[2], step(.35, 1, k)), ns, m, 2.3, flat=.30, ridge=.36)
    g.sharp = 60
    return g


def lock(s, path, w, h, pal, m=10, **k):
    """path: (azimuth, elevation, off) on the head, or ("wall", azimuth, height, off) for hanging hair."""
    q = [s.wall(*p[1:]) if p[0] == "wall" else s.at(*p) for p in path]
    return strand(np.vstack([p for p, _ in q]), np.vstack([n for _, n in q]), w, h, pal, m, **k)


HAIRLINE = [(0, 40), (38, 37), (54, 29), (64, 14), (70, -2), (79, -6), (85, 13), (96, 18), (108, 15), (118, -8), (138, -31), (160, -37), (180, -38)]


def hairline(az):
    a = np.abs((np.asarray(az, float) + 180) % 360 - 180)
    return np.interp(a, *zip(*HAIRLINE))


def cap(s, line, t, col, n=72, m=12, crown=0.0):
    """Closed shell from the line (elevation per azimuth) to the crown; the rim is sunk into the skin, so no gap can open. crown: extra height on top."""
    az = np.linspace(0, 360, n, endpoint=False)
    lo = line(az)
    rows = [s.at(az, lo, -.05)[0]]
    for v in np.r_[0, .012, .04, np.linspace(.10, .97, m)]:
        rise = math.sqrt(1 - (1 - min(1, v / .10)) ** 2)
        rows.append(s.at(az, lo + (89 - lo) * v, -.012 + (t + .012 + crown * v) * rise)[0])
    return T.grid(A(rows), col)


def patch(s, az, lo, hi, t, col, m=8):
    """Closed pad over an open range of azimuths between two elevations (arrays); t: thickness per azimuth."""
    rows = []
    for a, l0, h0, q in zip(az, lo, hi, np.broadcast_to(t, np.shape(az))):
        v = np.linspace(0, 1, m)
        outer = s.at(a, l0 + (h0 - l0) * v, -.02 + (q + .02) * np.sqrt(np.clip(np.sin(np.pi * v), 0, 1)))[0]
        rows.append(np.vstack([outer, s.at(a, l0 + (h0 - l0) * v[::-1][1:-1], -.06)[0]]))
    return T.grid(A(rows), col)


def curtain(s, a0, a1, top, bottom, t, col, n=26, m=7):
    """Hanging sheet of hair behind the head from height top to bottom(azimuth)."""
    rows = []
    for a in np.linspace(a0, a1, n):
        v = np.linspace(0, 1, m)
        z = top + (bottom(a) - top) * v
        rows.append(np.vstack([s.wall(a, z, t * (1 - .35 * v))[0], s.wall(a, z[::-1], -.03)[0]]))
    return T.grid(A(rows), col)


# ---------------------------------------------------------------- faces
def eyepatch(s, side, col="#2b211c"):
    """Leather patch and its strap (over the forehead on the other side, over the ear on this side)."""
    eye = s.hd.eye
    o = A([(-.195, .135), (-.10, .185), (.06, .195), (.185, .150), (.200, .02), (.130, -.130), (.0, -.205), (-.125, -.140), (-.200, .0)])
    ring = T.curve(o, 36, True) + [.245, eye]
    ring[:, 0] *= side
    ring = ring if side > 0 else ring[::-1]
    c = ring.mean(0)
    q = s.hd.on([plate([ring], .052, .018, col), plate([c + (ring - c) * .74], .062, .008, "#43342b", 1)])
    az = A([24, 0, -28, -62, -95, -130, 180, 135, 102, 66, 42], float)
    el = A([12, 27, 38, 41, 38, 28, 14, 14, 20, 15, 10], float)
    p, n = s.at(az * side, el, .038)
    return [*q, sweep(p, .036, .016, n, col, 8, 64, 3.0, True)]


def speckle(v):
    """Repeatable 0..1 noise per point."""
    return np.abs(np.sin(np.round(v, 4) @ A([127.1, 311.7, 74.7])) * 43758.5453) % 1


def jaw_shadow(s, comp, strength):
    """Stubble as a cooler, darker skin colour over jaw, chin and upper lip: part of the skin ratios, so it works on every skin tone."""
    v = comp.v * s.hd.scale - s.c
    az = np.abs(np.degrees(np.arctan2(v[:, 0], -v[:, 1])))
    top = np.interp(az, [0, 16, 30, 48, 70, 84, 100], [-.130, -.130, -.200, -.200, .03, .10, .10])
    k = step(.045, -.045, v[:, 2] - top) * step(104, 84, az) * strength
    grain = .88 + .12 * speckle(v)
    comp.c = comp.c * (1 - (k * grain)[:, None] * (1 - A([.60, .66, .76])))


def teeth(s, w, depth):
    """Upper teeth with a gap, a snapped one and a gold one, two crooked ones below."""
    top, out = s.hd.eye - .245, []
    slots = [(-.92, -.60, 1.0, 0), (-.56, -.24, .55, .45), (.12, .44, 1.05, 0), (.48, .74, .9, 0), (.77, .95, .6, 0)]
    for i, (a, b, long, slant) in enumerate(slots):
        z = top - depth * .36 * long
        out.append(plate([[(w * b, top - .004), (w * a, top - .004), (w * a + .006, z), (w * b - .006, z - depth * slant * .5)]], .046, .010, GOLD if i == 3 else "#e9dcb4", 1))
    for a, b, tall in ((-.44, -.18, .30), (.20, .46, .38)):
        z = top - depth * .84
        out.append(plate([[(w * a, z), (w * b, z), (w * b - .010, z + depth * tall), (w * a + .006, z + depth * (tall - .06))]], .044, .010, "#d8c794", 1))
    return out


def face(kit, s, option):
    e, hd = EXPRESSIONS[option], s.hd
    eye, dense = hd.eye, option in STUBBLED or e.get("scar")
    skull = hd.solid(R.SKIN, m=26, arc=30, flat=8, seg=14) if dense else hd.solid(R.SKIN)
    if option in STUBBLED:
        jaw_shadow(s, skull, STUBBLED[option])
    for pts, depth, hw in e.get("scar", ()):
        HD.carve(skull, [(x / hd.scale[0], eye + z) for x, z in pts], depth, hw, "#d9a48c" if option == "bandit_weathered" else "#c06a52")
    feat = HD.eyes(eye)
    if option == "bandit_patched":
        feat = [feat[0], feat[2]]                          # his right eye only, the other one is under the patch
    feat += [HD.brow(k, eye, *e["brows"][i], BROWS.get(option, HD.BROW)) for i, k in enumerate((-1, 1))]
    if "open" in e:
        feat += HD.mouth_open(eye, *e["open"], teeth=False) + teeth(s, *e["open"])
    else:
        feat.append(HD.mouth(eye, e["mouth"]))
    if option == "bandit_sneer":
        feat.append(plate([[(.200, eye - .235), (.130, eye - .268), (.158, eye - .335)]], .024, .006, "#efe3c0", 1))
    hd.on(feat)
    if option == "bandit_patched":
        feat += [finish(s, c) for c in eyepatch(s, 1)[2:]] + eyepatch(s, 1)[:2]
    kit.put("face", option, "Head", "skin", [skull, HD.neck(hd, R.SKIN)])
    kit.put("face", option, "Head", "fixed", feat)


def finish(s, c):
    """Form units -> base studs (what robelior_head.Form.on does for flat features)."""
    c.v = c.v / s.hd.scale
    return c


# ---------------------------------------------------------------- hair
def over(s, lat, stops, *a, **k):
    """Strand from front to back over the crown in its own lane: lat = degrees to his left, stops = (degrees from the front over the crown, off)."""
    la, path = math.radians(lat), []
    for deg, off in stops:
        t = math.radians(deg)
        x, y, z = math.sin(la), math.cos(la) * math.cos(t), math.cos(la) * math.sin(t)
        path.append((math.degrees(math.atan2(x, y)), math.degrees(math.asin(z)), off))
    return lock(s, path, *a, **k)


def shaved(s, pal):
    return cap(s, hairline, .020, mix(pal[0], pal[1], .5), m=9)


def hair(kit, s, style):
    pal, hd = HAIRS[style], s.hd
    out, fixed = [], []
    if style == "bandit_stubble_bald":
        g = cap(s, hairline, .022, pal[1], n=88, m=16)
        g.c = np.clip(g.c * (.90 + .18 * speckle(g.v)[:, None]), 0, 1)
        out.append(g)
    elif style == "bandit_shaved_sides":
        top = lambda az: np.interp(np.abs((az + 180) % 360 - 180), [0, 34, 60, 90, 130, 180], [41, 42, 50, 52, 44, 22])  # noqa: E731
        out += [shaved(s, pal), cap(s, top, .085, mix(pal[0], pal[1], .4), m=10)]
        for i, lat in enumerate((-33, -20, -7, 7, 20, 33)):
            e = .03 * (i % 2)
            out.append(over(s, lat, [(42, .05), (58, .15 + e), (88, .16 + e), (118, .16 + e), (144, .15 + e), (164 + 6 * (i % 2), .20)], .17, .12, pal, 14, start=.75))
        for i, lat in enumerate((-26, -13, 0, 13, 26)):
            e = .05 * (i % 2)
            out.append(over(s, lat, [(44, .10), (60, .25 + e), (86, .27 + e), (114, .23 + e), (138, .22), (156 + 7 * (i % 2), .36)], .15, .13, pal, 14, start=.65))
    elif style == "bandit_mohawk":
        out.append(shaved(s, pal))
        strip = lambda az: np.interp(np.abs((az + 180) % 360 - 180), [0, 12, 28, 90, 152, 168, 180], [40, 44, 66, 79, 40, -20, -32])  # noqa: E731
        out.append(cap(s, strip, .06, mix(pal[0], pal[1], .4), m=12))
        for i, deg in enumerate(range(42, 211, 12)):
            t = math.radians(deg)
            az, el = (0, deg) if deg <= 90 else (180, 180 - deg)
            p, n = s.at(az, el, -.03)
            p, n = p[0], n[0]
            back = A([0, math.sin(t), -math.cos(t)])          # along the head towards the nape
            tall = (.56 if i % 2 else .47) * (1 - .45 * step(120, 215, deg)) * (.80 + .20 * step(40, 70, deg))
            pts = [p, p + n * tall * .45 + back * .03, p + n * tall * .8 + back * .10, p + n * tall + back * .22]
            out.append(strand(pts, [(1, 0, 0)] * 4, .150, .105 if i % 2 else .090, pal, 9, peak=.35, start=.85, sharp=1.7))
    elif style == "bandit_messy_crop":
        out.append(cap(s, hairline, .085, mix(pal[0], pal[1], .35), m=12, crown=.02))
        tiers = [(82, 5, 34), (66, 9, 32), (48, 12, 28)]
        k = 0
        for el, count, run in tiers:
            for i in range(count):
                az = 360 * (i + .5 * (k % 2)) / count + 9 * math.sin(k * 2.4)
                low = max(el - run - 7 * math.sin(k * 1.7), float(hairline(az)) + 1)
                tw = 16 * math.sin(k * 3.1) + 12
                out.append(lock(s, [(az, el, .06), (az + tw * .3, el + (low - el) * .45, .17), (az + tw, low, .24 + .07 * math.sin(k * 5.3))], .17, .12, pal, 9, start=.6))
                k += 1
        for i, az in enumerate((112, 130, 148, 166, 184, 202, 220, 238, 252)):   # back: two short tiers down to the nape
            f = 5 if i % 2 else -5
            out.append(lock(s, [(az, 34, .06), (az + f, 14, .15), (az + 2 * f, -6 - 5 * (i % 2), .22)], .17, .11, pal, 8, start=.6))
            if 118 < az < 242:
                out.append(lock(s, [(az + 8, 6, .05), (az + 8 - f, -14, .12), (az + 8 - 2 * f, -34, .15)], .15, .09, pal, 8, start=.6))
        for az, to, el in ((-30, -40, 25), (-10, -20, 29), (10, -2, 27), (28, 17, 30), (44, 50, 20)):       # torn fringe
            out.append(lock(s, [(az, 58, .08), ((az + to) / 2, 45, .18), (to, el, .13)], .12, .10, pal, 9, start=.6))
        for k_ in (-1, 1):
            out.append(lock(s, [(k_ * 66, 38, .05), (k_ * 73, 18, .11), (k_ * 76, -6, .09)], .13, .08, pal, 8))
    elif style == "bandit_long_greasy":
        out.append(cap(s, hairline, .075, mix(pal[0], pal[1], .35), m=12))
        out.append(curtain(s, 84, 276, .95, lambda a: -.16 - .10 * step(80, 20, abs(a - 180)), .085, mix(pal[0], pal[1], .25)))
        for k_ in (-1, 1):
            for i, a in enumerate((58, 74, 90, 106, 122, 138, 154, 170)):
                t = (a - 58) / 112
                deg = 50 + 75 * t                          # where it leaves the parting
                saz, sel = (k_ * 5, deg) if deg <= 88 else (180 - k_ * 5, 180 - deg)
                end = -.20 - .17 * step(80, 130, a) - .07 * (i % 2)
                e = .025 * (i % 2)
                path = [(saz, sel, .07), (k_ * (18 + (a - 18) * .72) if deg < 88 else k_ * (a + 6), 58, .13 + e), (k_ * a, 34, .12 + e),
                        ("wall", k_ * (a + 2), .60, .12 + e), ("wall", k_ * (a + 3), .15, .10 + e), ("wall", k_ * (a + 1), end, .05 + e)]
                out.append(lock(s, path, .150, .085, pal, 17, start=.75, peak=.4, sharp=2.6))
        out.append(lock(s, [(10, 50, .10), (-6, 43, .17), (-20, 26, .10), (-27, 8, .07), (-30, -6, .08)], .055, .04, pal, 13, start=.6))     # wet strand in the face
    elif style == "bandit_topknot":
        out.append(cap(s, hairline, .055, mix(pal[0], pal[1], .35), m=12))
        for i, a in enumerate(range(0, 360, 18)):
            d = (180 - a + 180) % 360 - 180
            lo = float(hairline(a)) + 2
            if abs(d) < 90:
                path = [(a, lo, .03), (a + d * .15, lo + (58 - lo) * .5, .085), (a + d * .45, 58, .11), (180, 68, .13)]
            else:
                path = [(a, lo, .03), (a, lo + (74 - lo) * .5, .085), (a + d * .22, 76, .11), (180, 72, .13)]
            out.append(lock(s, path, .135, .060, pal, 11, start=.75, peak=.35, sharp=2.6))
        p, n = s.at(180, 69, .13)
        p, n = p[0], unit(n[0] + [0, .25, 0])
        fr = T.frame(n, (0, 1, 0))
        ang = np.linspace(0, 2 * math.pi, 16, endpoint=False)
        ring = lambda r, up: p + n * up + (np.cos(ang)[:, None] * fr[0] + np.sin(ang)[:, None] * fr[1]) * r  # noqa: E731
        out.append(sweep([p - n * .10, p + n * .05, p + n * .20], .17, .17, fr[0], pal[0], 12, 8))
        fixed += [sweep(ring(.185, u), .036, .036, n, c, 8, 22, 2.2, True) for u, c in ((.03, "#7a2a20"), (.085, "#93372a"))]
        out.append(ball(p + n * .27, (.27, .25, .19), mix(pal[0], pal[1], .7), 18, 12, 2.3, fr))
        for i in range(5):                                    # coils and loose ends of the knot
            t = 2 * math.pi * i / 5 + .3
            u, v = fr[0] * math.cos(t) + fr[1] * math.sin(t), -fr[0] * math.sin(t) + fr[1] * math.cos(t)
            c = p + n * .27
            out.append(strand([c + u * .25 - n * .10, c + u * .27 + v * .10, c + u * .20 + v * .22 + n * .14, c + u * .16 + v * .34 + n * .25], [u, u, u + n, u + n], .11, .07, pal, 9, start=.6))
    elif style == "bandit_dreads":
        out.append(cap(s, hairline, .070, mix(pal[0], pal[1], .3), m=12))

        def dread(path, r):
            q = [s.wall(*p[1:]) if p[0] == "wall" else s.at(*p) for p in path]
            wob = lambda k: r * (1 + .13 * np.sin(k * 34)) * np.clip(1.10 - .35 * k, 0, 1)  # noqa: E731
            out.append(sweep(np.vstack([p for p, _ in q]), wob, wob, np.vstack([n for _, n in q]),
                             lambda k: mix(mix(pal[0], pal[1], step(0, .3, k)), pal[2], .5 + .5 * np.sin(k * 34)) * (.80 + .20 * k[:, None]), 6, 20, ends=.05))
        for i in range(19):                                   # outer ring from temple to temple around the back
            a = 58 + (302 - 58) * i / 18
            back = step(110, 40, abs(a - 180))
            end = .02 - .32 * back - .09 * (i % 2)
            x = min(a, 360 - a)
            dread([(a, 62, .05), (a, 40, .13), ("wall", a, .62, .13), ("wall", a + 2 * math.sin(i * 2.1), .25, .12), ("wall", a + 3 * math.sin(i * 1.3), end if x > 64 else .20, .10)], .092)
        for i in range(11):                                   # upper ring lies over it, brushed off the forehead
            a = 38 + (322 - 38) * i / 10
            dread([(a, 84, .07), (a, 64, .17), (a + 5 * math.sin(i * 1.9), 42, .24), ("wall", a + 6 * math.sin(i * 1.9), .52 - .10 * (i % 2) + .25 * (min(a, 360 - a) < 50), .25)], .095)
        for a, e in ((0, 60), (-22, 52), (22, 52), (180, 66), (-60, 66), (60, 66)):
            b = 180 + (a if a < 0 else a - 360) * .5 if a not in (0, 180) else 180
            dread([(a, e, .07), (a, min(e + 16, 84), .17), (b, 82, .20), (b, 58, .27), (b, 38, .28)] if a != 180 else [(0, 78, .12), (180, 80, .21), (180, 56, .28), (180, 30, .27)], .095)
    else:
        raise KeyError(style)
    kit.put("hairstyle", style, "Head", "hair", [finish(s, c) for c in out])
    if fixed:
        kit.put("hairstyle", style, "Head", "fixed", [finish(s, c) for c in fixed])


# ---------------------------------------------------------------- beards
def moustache(s, path, w, h, pal, m=14, **k):
    out = []
    for q in (-1, 1):
        pts = [s.front(q * x, z, off) for x, z, off in path]
        out.append(strand(pts, [(0, -1, 0)] * len(pts), w, h, pal, m, **{"start": .7, "peak": .35, "sharp": 2.2, **k}))
    return out


def beard(kit, s, style):
    pal, out, fixed = BEARD_RATIO, [], []
    base = mix(pal[0], pal[1], .5)
    hang = lambda x, z, off: s.front(x, max(z, -.62), off) + [0, 0, min(0, z + .62)]  # noqa: E731
    if style == "bandit_goatee":
        az = np.linspace(-25, 25, 17)
        out.append(patch(s, az, -52 + 0 * az, -29 - 5 * (np.abs(az) / 25) ** 2, .075 * np.sqrt(np.clip(1 - (az / 27) ** 2, 0, 1)), base))
        for x, end in ((-.17, -.86), (.17, -.86), (-.085, -.98), (.085, -.98), (0, -1.06)):
            out.append(strand([hang(x, -.42, .03), hang(x * .95, -.58, .09), hang(x * .7, -.76, .10), hang(x * .35, end, .07)], [(0, -1, 0)] * 4, .085, .075, pal, 11, start=.7))
        out += moustache(s, [(.01, -.215, .03), (.12, -.222, .05), (.24, -.275, .045), (.30, -.37, .03)], .032, .032, pal)
    elif style == "bandit_handlebar":
        out += moustache(s, [(.00, -.205, .04), (.12, -.225, .08), (.27, -.285, .08), (.40, -.265, .08), (.47, -.175, .09), (.44, -.105, .10)], .062, .055, pal, 18, sharp=1.6)
        az = np.linspace(-8, 8, 9)
        out.append(patch(s, az, -41 + 0 * az, -28 - 3 * (az / 8) ** 2, .05 * np.sqrt(np.clip(1 - (az / 9) ** 2, 0, 1)), base))
    elif style == "bandit_bushy":
        az = np.linspace(-92, 92, 47)
        hi = np.interp(np.abs(az), [0, 20, 32, 55, 72, 92], [-29, -28, -17, -10, 4, 6])
        out.append(patch(s, az, np.interp(np.abs(az), [0, 50, 75, 92], [-62, -58, -30, -8]), hi, np.interp(np.abs(az), [0, 60, 80, 92], [.13, .11, .06, .02]), base, 9))
        for i, a in enumerate(np.linspace(-74, 74, 13)):
            c = 1 - (abs(a) / 74) ** 1.6
            end = -.02 - .36 * c - .07 * (i % 2)
            top = -30 + 24 * (abs(a) / 74) ** 1.5
            out.append(lock(s, [(a, top, .05), (a, top - 14, .13), ("wall", a * .96, .02 + .10 * (1 - c), .13), ("wall", a * .80, end, .04)], .13, .095, pal, 11, start=.65))
        for i, a in enumerate(np.linspace(-52, 52, 8)):
            out.append(lock(s, [(a, -27 + 8 * (abs(a) / 52), .09), (a, -39, .19), ("wall", a * .9, -.10 - .06 * (i % 2), .19)], .12, .085, pal, 9, start=.6))
        out += moustache(s, [(.00, -.205, .05), (.14, -.225, .10), (.28, -.31, .10), (.36, -.45, .12)], .070, .065, pal)
    elif style == "bandit_braid":
        az = np.linspace(-34, 34, 21)
        out.append(patch(s, az, -56 + 0 * az, -29 - 9 * (np.abs(az) / 34) ** 2, .085 * np.sqrt(np.clip(1 - (az / 36) ** 2, 0, 1)), base))
        for q in (-1, 1):
            out.append(strand([hang(q * .30, -.44, .03), hang(q * .20, -.57, .09), hang(q * .05, -.72, .12)], [(0, -1, 0)] * 3, .10, .075, pal, 9, start=.6))
            out.append(strand([hang(q * .12, -.40, .04), hang(q * .10, -.55, .11), hang(q * .02, -.72, .13)], [(0, -1, 0)] * 3, .09, .075, pal, 9, start=.7))
        p = hang(0, -.70, .10)
        for i in range(6):                                    # plait: leaning pads left and right, getting smaller
            q, r = (1 if i % 2 else -1), 1 - .09 * i
            out.append(ball(p + [q * .035 * r, 0, -.072 * i], (.080 * r, .068 * r, .068 * r), pal[1] if i % 2 else pal[2], 12, 8, 2.2, T.frame((q * .55, 0, 1), (0, 1, 0))))
        e = p + [0, 0, -.072 * 6 - .01]
        fixed.append(ball(e, (.062, .062, .050), BONE, 14, 8, 2.8))
        fixed.append(ball(e + [0, 0, .002], (.066, .066, .013), "#7a2a20", 14, 6, 3))
        out.append(strand([e + [0, 0, -.03], e + [0, -.01, -.10], e + [.01, 0, -.17]], [(0, -1, 0)] * 3, .055, .045, pal, 8, start=.7))
    elif style == "bandit_chops":
        for q in (-1, 1):
            az = np.linspace(26, 88, 21)
            hi = np.interp(az, [26, 38, 55, 72, 88], [-20, -12, -5, 10, 8])
            lo = np.interp(az, [26, 38, 55, 72, 88], [-27, -40, -46, -30, -6])
            out.append(patch(s, q * az, lo, hi, .10 * np.sqrt(np.clip(np.sin(np.pi * (az - 24) / 66), 0, 1)) + .01, base, 8))
            for i, a in enumerate((36, 47, 58, 69, 79)):
                t = float(np.interp(a, az, hi)) - 4
                out.append(lock(s, [(q * a, t, .05), (q * (a + 2), t - 15, .13), (q * (a + 7), t - 34 + 6 * (i > 3), .15 + .03 * (i % 2))], .105, .08, pal, 9, start=.6))
        out += moustache(s, [(.00, -.205, .05), (.13, -.218, .08), (.27, -.255, .09), (.42, -.33, .11)], .055, .055, pal)
    else:
        raise KeyError(style)
    kit.put("beard", style, "Head", "hair", [finish(s, c) for c in out])
    if fixed:
        kit.put("beard", style, "Head", "fixed", [finish(s, c) for c in fixed])


# ---------------------------------------------------------------- accessories
def headband(kit, s, option):
    c0, c1 = HEADBANDS[option]
    az = np.linspace(0, 360, 28, endpoint=False)
    h = s.hd.mid + .425 - .10 * step(50, 180, np.abs((az + 180) % 360 - 180))
    p, _ = s.wall(az, h, .046)
    n = unit(np.stack([np.sin(np.radians(az)), -np.cos(np.radians(az)), .45 + 0 * az], 1))
    out = [sweep(p, .078, .034, n, c0, 10, 72, 3.6, True)]
    if option == "bandit_red_cloth":
        k = s.wall(180, s.hd.mid + .325, .09)[0][0]
        out.append(ball(k, (.095, .070, .085), c1, 14, 10, 2.6))
        for q, l0 in ((-1, .48), (1, .40)):
            out.append(sweep([k, k + [q * .10, .09, -.10], k + [q * .17, .10, -.10 - l0 * .5], k + [q * .22, .15, -.10 - l0]], lambda t: .045 + .035 * t, .016, (0, 1, 0), c0, 8, 16, 3.4, ends=.04))
    else:
        for a in range(-75, 76, 25):
            i = s.wall(a, s.hd.mid + .425 - .10 * step(50, 180, abs(a)), .078)[0][0]
            out.append(ball(i, .034, IRON, 10, 7))
    kit.put("headband", option, "Head", "fixed", [finish(s, c) for c in out])


def lobes(f, hd):
    """Lowest point of the carried standard ears: (his left, his right)."""
    k = R.Kit()
    R.ears(k, f)
    ear = HD.carry(hd, k.rows[("ears", "standard", "Head", "skin")])
    res = {}
    for c in ear:
        side = 1 if c.v[:, 0].mean() > 0 else -1
        res[side] = A([side * np.abs(c.v[:, 0]).max() - side * .035, c.v[:, 1].mean(), c.v[:, 2].min() + .035])
    return res


def earring(kit, f, hd, option):
    lobe, out = lobes(f, hd), []
    t = np.linspace(0, 2 * math.pi, 14, endpoint=False)

    def hoop(side, r, thick, col):
        c = lobe[side] + [side * .012, 0, -r * .86]
        out.append(sweep(np.stack([0 * t + c[0], c[1] + r * np.sin(t), c[2] + r * np.cos(t)], 1), thick, thick, (1, 0, 0), col, 8, 26, 2.0, True))
        return c - [0, 0, r]
    if option == "bandit_gold_hoop":
        hoop(1, .100, .022, GOLD)
    elif option == "bandit_iron_pair":
        for side in (-1, 1):
            hoop(side, .072, .021, IRON)
    else:
        e = hoop(-1, .052, .016, GOLD)
        out.append(sweep([e + [0, 0, .015], e + [0, .005, -.09], e + [0, -.035, -.20]], lambda k: .040 * (1 - k) ** .7 + .003, lambda k: .036 * (1 - k) ** .7 + .003, (1, 0, 0), BONE, 10, 12))
    kit.put("earring", option, "Head", "fixed", out)


def build_heads(f):
    """Kit with all bandit rows in base studs; f: robelior_human.Frame. Place it with robelior_human.place / bake_kit, do not carry() it."""
    kit, hd = R.Kit(), R.head_form(f)
    s = Surface(hd)
    for o in FACES:
        face(kit, s, o)
    for o in HAIRS:
        hair(kit, s, o)
    for o in BEARDS:
        beard(kit, s, o)
    for o in HEADBANDS:
        headband(kit, s, o)
    for o, side in EYEPATCHES.items():
        q = eyepatch(s, side)
        kit.put("eyepatch", o, "Head", "fixed", [*q[:2], *(finish(s, c) for c in q[2:])])
    for o in EARRINGS:
        earring(kit, f, hd, o)
    return kit


# ---------------------------------------------------------------- checks
def open_edges(comps):
    v, _c, t, _l = T.triangles(comps)
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in v]
    bad = 0
    for q in t:
        try:
            bm.faces.new([vs[i] for i in q])
        except ValueError:
            bad += 1
    bad += sum(1 for e in bm.edges if not e.is_manifold)
    bm.free()
    return bad


def scalp(hd, comps):
    """Share of scalp directions (3 degrees inside the hairline) that are covered by hair standing out of the skin."""
    s = Surface(hd)
    v, _c, t, _l = T.triangles(comps)
    bv = BVHTree.FromPolygons((v * hd.scale).tolist(), t.tolist())
    az, el = (q.ravel() for q in np.meshgrid(np.arange(0, 360, 4), np.arange(-36, 90, 3)))
    ok = el > hairline(az) + 3
    p, n = s.at(az[ok], el[ok], .001)
    hit = [bv.ray_cast(Vector(a), Vector(b))[0] is not None for a, b in zip(p, n)]
    return sum(hit) / len(hit)


def stats(kit, hd):
    bad, total = [], 0
    for key, comps in kit.rows.items():
        slot, option, _part, kind = key
        n, e = len(T.triangles(comps)[2]), open_edges(comps)
        total += n
        extra = ""
        if slot == "hairstyle" and kind == "hair":
            c = scalp(hd, comps)
            extra = f"  scalp covered {c:.1%}"
            if c < 1:
                bad.append(f"{key}: scalp covered only {c:.1%}")
        print(f"{'__'.join(key):60s} {n:6d} triangles  {e} open edges{extra}")
        if n >= (HAIR_TRIANGLE_LIMIT if kind == "hair" else MAX_TRIANGLES):
            bad.append(f"{key}: {n} triangles")
        if e:
            bad.append(f"{key}: {e} open or doubled edges")
        if not re.fullmatch(r"[a-z_0-9]+", option) or option not in DESC[slot]:
            bad.append(f"{key}: option id or description missing")
        if not np.isfinite(np.vstack([c.v for c in comps])).all():
            bad.append(f"{key}: broken points")
    for slot, rows in DESC.items():
        for o in rows:
            if o != "none" and not any(k[:2] == (slot, o) for k in kit.rows):
                bad.append(f"{slot}/{o}: described but not built")
    print(f"TOTAL {len(kit.rows)} meshes, {total} triangles; problems: {bad or 'none'}")
    return bad


# ---------------------------------------------------------------- pictures
def linear(c):
    c = np.asarray(c, float)
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def material():
    """Stored vertex colour times the object colour (the tint), like MeshPart.Color."""
    m = bpy.data.materials.new("BanditHead")
    m.use_nodes = True
    nt = m.node_tree
    a, o, x = (nt.nodes.new(k) for k in ("ShaderNodeVertexColor", "ShaderNodeObjectInfo", "ShaderNodeVectorMath"))
    a.layer_name, x.operation = "Color", "MULTIPLY"
    nt.links.new(a.outputs["Color"], x.inputs[0])
    nt.links.new(o.outputs["Color"], x.inputs[1])
    b = nt.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value, b.inputs["Specular IOR Level"].default_value = .62, .3
    nt.links.new(x.outputs["Vector"], b.inputs["Base Color"])
    return m


class Sheet:
    def __init__(self, kit, f, base, rig):
        self.mat, self.base, self.rig, self.mesh, self.objs = material(), base, rig, {}, []
        body = R.Kit()
        R.body(body, f)
        R.ears(body, f)
        HD.carry(R.head_form(f), body.rows[("ears", "standard", "Head", "skin")])
        self.rows = {**{k: v for k, v in body.rows.items() if k[2] in ("Head", "UpperTorso")}, **kit.rows}
        self.z = rig.centre["Head"].z

    def data(self, key):
        if key not in self.mesh:
            slot, option, part, kind = key
            v, c, t, loops = T.bake(R.place(self.rows[key], part, self.base, self.rig), .45, .22)
            ref = A(R.FIT["skin"]["neutralTint"]) / 255 if kind == "skin" else T.rgb(HAIRS[option][2]) if slot == "hairstyle" and kind == "hair" else A([1.0, 1, 1])
            me = bpy.data.meshes.new("__".join(key))
            me.from_pydata((v - [0, 0, self.z]).tolist(), [], t.tolist())
            me.polygons.foreach_set("use_smooth", np.ones(len(t), bool))
            me.normals_split_custom_set(loops.tolist())
            col = np.ones((t.size, 4), np.float32)
            col[:, :3] = linear(np.minimum(c / ref, 1))[t.reshape(-1)]
            me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
            me.materials.append(self.mat)
            self.mesh[key] = me
        return self.mesh[key]

    def bust(self, x, z, picks, hair="#7d5030", tone="human_light", yaw=0, pitch=0, scale=1.0, torso=True):
        """picks: {slot: option}; yaw 25 = his left cheek towards the camera, pitch 80 = seen from above."""
        want = {("ears", "standard"), *([("body", "base")] if torso else []), *((k, v) for k, v in picks.items() if v != "none")}
        m = Matrix.Translation((x, 0, z)) @ Matrix.Rotation(math.radians(pitch), 4, "X") @ Matrix.Rotation(math.radians(-yaw), 4, "Z") @ Matrix.Scale(scale, 4)
        for key in self.rows:
            if key[:2] in want and not (key[2] == "UpperTorso" and key[3] != "skin"):
                o = bpy.data.objects.new("bust", self.data(key))
                tint = A(R.FIT["skin"]["tones"][tone]["skin"]) / 255 if key[3] == "skin" else T.rgb(hair) if key[3] == "hair" else A([1.0, 1, 1])
                o.color, o.matrix_world = (*linear(tint), 1), m
                self.add(o)

    def add(self, o):
        bpy.context.scene.collection.objects.link(o)
        self.objs.append(o)

    def text(self, x, z, body, size=.17, align="CENTER"):
        c = bpy.data.curves.new("label", "FONT")
        c.body, c.align_x, c.size = body, align, size
        m = bpy.data.materials.get("label") or bpy.data.materials.new("label")
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value, b.inputs["Emission Color"].default_value, b.inputs["Emission Strength"].default_value = (0, 0, 0, 1), (1, 1, 1, 1), 1
        c.materials.append(m)
        o = bpy.data.objects.new("label", c)
        o.location, o.rotation_euler = (x, -3, z), (math.pi / 2, 0, 0)
        o.visible_shadow = o.visible_diffuse = False
        self.add(o)

    def shot(self, path, x0, x1, z0, z1, px, samples):
        """Orthographic picture of the area, px pixels per stud."""
        sc = bpy.context.scene
        sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.device = "CYCLES", samples, True, "CPU"
        sc.view_settings.view_transform = "Standard"
        w = sc.world = bpy.data.worlds.new("W")
        w.use_nodes = True
        w.node_tree.nodes["Background"].inputs[0].default_value = (.55, .62, .75, 1)
        w.node_tree.nodes["Background"].inputs[1].default_value = .55
        for energy, d, col in ((2.9, (-.55, .75, -.62), (1, .95, .87)), (.8, (.8, .6, -.1), (.8, .88, 1))):
            li = bpy.data.lights.new("sun", "SUN")
            li.energy, li.angle, li.color = energy, .25, col
            o = bpy.data.objects.new("sun", li)
            o.rotation_euler = Vector(d).to_track_quat("-Z", "Y").to_euler()
            self.add(o)
        me = bpy.data.meshes.new("wall")
        me.from_pydata([(x0 - 9, 4, z0 - 9), (x1 + 9, 4, z0 - 9), (x1 + 9, 4, z1 + 9), (x0 - 9, 4, z1 + 9)], [], [(0, 1, 2, 3)])
        mat = bpy.data.materials.new("wall")
        mat.use_nodes = True
        mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.075, .085, .11, 1)
        me.materials.append(mat)
        self.add(bpy.data.objects.new("wall", me))
        cam = bpy.data.cameras.new("cam")
        cam.type, cam.ortho_scale = "ORTHO", max(x1 - x0, z1 - z0)
        o = bpy.data.objects.new("cam", cam)
        o.location, o.rotation_euler = ((x0 + x1) / 2, -20, (z0 + z1) / 2), (math.pi / 2, 0, 0)
        self.add(o)
        sc.camera = o
        sc.render.resolution_x, sc.render.resolution_y = int((x1 - x0) * px), int((z1 - z0) * px)
        sc.render.filepath, sc.render.image_settings.file_format = str(path), "PNG"
        bpy.ops.render.render(write_still=True)
        for o in self.objs:
            bpy.data.objects.remove(o)
        self.objs = []


def short(option):
    return option.removeprefix("bandit_").replace("_", " ")


def render(sheet, out, which, samples):
    out.mkdir(parents=True, exist_ok=True)
    if "varianten" in which:
        cols, dx, dz = 6, 2.7, 3.95
        for i, (name, fc, hs, bd, hb, ep, er, col, tone) in enumerate(PRESETS):
            x, z = (i % cols) * dx, -(i // cols) * dz
            sheet.bust(x, z, dict(face=fc, hairstyle=hs, beard=bd, headband=hb, eyepatch=ep, earring=er), HAIR_COLOURS[col], tone, yaw=(-24, 24, 12)[i % 3])
            sheet.text(x, z - 2.00, name, .19)
            sheet.text(x, z - 2.18, " + ".join(short(q) for q in (fc, hs, bd) if q != "none"), .105)
            sheet.text(x, z - 2.32, " + ".join([*(f"{t} {short(q)}" for t, q in (("band", hb), ("patch", ep), ("ring", er)) if q != "none"), col.replace("_", " ")]), .105)
        rows = math.ceil(len(PRESETS) / cols)
        sheet.shot(out / "varianten.png", -dx / 2, (cols - .5) * dx, -(rows - 1) * dz - 2.5, 1.45, 150, samples)
    if "einzeln" in which:
        dx, dz, z = 2.35, 2.85, 0.0
        plain = "bandit_sneer"

        def row(title, items):
            nonlocal z
            sheet.text(-1.1, z + 1.38, title, .17, "LEFT")
            for i, (lab, picks, kw) in enumerate(items):
                sheet.bust(i * dx, z, picks, torso=False, scale=.92, **kw)
                sheet.text(i * dx, z - 1.12, lab, .13)
            z -= dz
        tint = {h: p[2] for h, p in HAIRS.items()}
        row("FACES", [(short(o), dict(face=o), dict(yaw=(-14 if i % 2 else 14))) for i, o in enumerate(FACES)])
        for title, yaw, pitch in (("HAIR, front", 28, 0), ("HAIR, side", 90, 0), ("HAIR, back", 180, 0), ("HAIR, from above (face down)", 0, 82)):
            row(title, [(short(o), dict(face=plain, hairstyle=o), dict(yaw=yaw, pitch=pitch, hair=tint[o])) for o in HAIRS])
        row("BEARDS, front", [(short(o), dict(face="bandit_grim", beard=o), dict(yaw=12)) for o in BEARDS])
        row("BEARDS, side", [(short(o), dict(face="bandit_grim", beard=o), dict(yaw=72)) for o in BEARDS])
        acc = [(slot, o) for slot, rows in (("headband", HEADBANDS), ("eyepatch", EYEPATCHES), ("earring", EARRINGS)) for o in rows]
        side = {"bandit_fang": -58, "bandit_right": -24}
        row("ACCESSORIES", [(f"{slot} {short(o)}", {"face": "bandit_stubble", slot: o}, dict(yaw=side.get(o, 58 if slot == "earring" else 24))) for slot, o in acc])
        row("ACCESSORIES, back", [(f"{slot} {short(o)}", {"face": "bandit_stubble", "hairstyle": "bandit_stubble_bald", slot: o}, dict(yaw=150)) for slot, o in acc])
        sheet.shot(out / "einzeln.png", -dx / 2, 6.5 * dx, z + dz - 1.3, 1.65, 130, samples)


def main():
    ap = argparse.ArgumentParser(prog="robelior_bandit_heads.py")
    ap.add_argument("--stats", action="store_true")
    ap.add_argument("--render", metavar="DIR")
    ap.add_argument("--sheets", default="varianten,einzeln")
    ap.add_argument("--samples", type=int, default=32)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    base, rig = R.base_rig(), R.Rig(R.fit_scales("human"))
    f = R.Frame(base, rig)
    kit = build_heads(f)
    bad = stats(kit, R.head_form(f)) if a.stats else []
    if a.render:
        render(Sheet(kit, f, base, rig), Path(a.render).resolve(), a.sheets.split(","), a.samples)
    if bad:
        raise SystemExit("QA failed: " + "; ".join(bad))


if __name__ == "__main__":
    main()
