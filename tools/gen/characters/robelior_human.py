"""Modular Robelior human man (sheet-19): body, head options and the blue lion knight as separate slot meshes.

Built from the pieces of toy_human.py / toy_lib.py, split by slot and option and parameterised by a race spec read from
assets/characters/robelior-fit.json. Everything is modelled ONCE at the base proportions of the fit spec ("modelling.baseScales") and
every part is then scaled about its part centre to the race (place()), so garment and body get the same transform.

Rows: kit.rows[(slot, option, part, kind)] -> components (kind skin | hair | fixed). Studs, Blender axes, feet z = 0, front -Y, left +X.
Body skin is the clothing block shrunk by SKIN_OFF, so the clothes enclose the body at rest. Own procedural work, deterministic.
"""
import json
import math

import numpy as np
from mathutils import Matrix

import robelior_head as HD
import toy_human as H
import toy_lib as T
from lowpoly_body import PARTS, REPO, Rig, part_key
from toy_lib import A, Block, ball, box, frame, mirror, mix, plate, sheet, step, sweep, unit

FIT = json.loads((REPO / "assets/characters/robelior-fit.json").read_text(encoding="utf-8"))
SKIN_OFF = -.05
SKIN, UNDER = H.SKIN, "#2b2a36"
INK, BROW, WHITE = H.INK, H.BROW, "#f2ece0"
BLUE, BLUE2, GOLD, GOLD2 = H.BLUE, H.BLUE2, H.GOLD, H.GOLD2
STEEL, STEEL2, STEEL3 = H.STEEL, H.STEEL2, H.STEEL3
DARK, DARK2, COAT, LEATHER, LEATHER2, GLOVE, BOOT, SOLE = H.DARK, H.DARK2, H.COAT, H.LEATHER, H.LEATHER2, H.GLOVE, H.BOOT, H.SOLE
CAPE_LINING = "#102b6e"
SHOULDER_INNER = .32                 # inner edge of the pauldron, studs inside the arm centre (animation test: raised arms drive a closer edge into the head)
SKIRT, FLAP = .33, .44              # coat skirt and lower tabard below the hip joint, base studs: short, so the legs show
CAPE_HEM = .80                       # cape hem above the floor on the worn figure, studs (sheet 19: just above the boots)

FACES = ["human_m_smirk", "human_m_smile", "human_m_neutral", "human_m_scar", "human_m_laugh"]     # human_m_<expression of robelior_head>
HAIRS = {  # id -> palette (gaps, clumps, tips); the tips colour is the style's own tint
    "human_m_tousled": ("#381b0e", "#5e3219", "#7a4623"), "human_m_blond_messy": ("#9a7132", "#cfa04c", "#f3d684"),
    "human_m_red_swept": ("#6e200f", "#a83c1a", "#d86a2c"), "human_m_black_tied": ("#0d0c11", "#1d1c25", "#363440")}
BEARDS = ["human_m_stubble", "human_m_short_boxed", "human_m_full"]
KNIGHT = "knight_lion"


# ---------------------------------------------------------------- race spec
def fit_scales(race="human"):
    """{part kind: (w, h, d)} of a race: human absolute, the others as multiples of it."""
    h = FIT["races"]["human"]["scales"]
    if race == "human":
        return {k: tuple(v) for k, v in h.items()}
    m = FIT["races"][race]["multiplesOfHuman"]
    return {k: tuple(a * b for a, b in zip(h[k], m[k])) for k in h}


def base_rig():
    return Rig({k: tuple(v) for k, v in FIT["modelling"]["baseScales"].items()})


def place(comps, part, base, rig):
    """Scale the components of one part about its centre from the base rig to the race rig (heights stay, the rest follows)."""
    k = part_key(part)
    new, old = rig.s[part], base.s[part]
    s = A([new[0] / old[0], new[2] / old[2], new[1] / old[1]])      # Roblox (w, h, d) -> Blender (x, y, z)
    a, b = A(base.centre[part][:]), A(rig.centre[part][:])
    for c in comps:
        c.v = b + (c.v - a) * s
    return comps


class Kit:
    def __init__(self):
        self.rows = {}

    def put(self, slot, option, part, kind, comps):
        self.rows.setdefault((slot, option, part, kind), []).extend(comps)

    def lr(self, slot, option, key, kind, comps):
        self.put(slot, option, "Left" + key, kind, comps)
        self.put(slot, option, "Right" + key, kind, mirror(comps))


def on(comps, y):
    return H.on(comps, y)


# ---------------------------------------------------------------- shared blocks
class Frame:
    """The joint heights and blocks of the base figure that body and garments share."""

    def __init__(self, rig, worn=None):
        """rig: the base rig everything is modelled on; worn: the race rig it is placed on, for garments that hang past their own part (cape hem)."""
        p, c = rig.pivot, rig.centre
        self.rig, self.worn = rig, worn or rig
        self.w, self.hp, self.kn, self.an = p["UpperTorso"].z, p["LeftUpperLeg"].z, p["LeftLowerLeg"].z, p["LeftFoot"].z
        self.sh, self.el, self.wr = p["LeftUpperArm"].z, p["LeftLowerArm"].z, p["LeftHand"].z
        self.xa, self.xl, self.z0 = c["LeftUpperArm"].x, p["LeftUpperLeg"].x, p["Head"].z
        # base height of the cape hem (a LowerTorso mesh): place() then puts it CAPE_HEM studs above the floor whatever the leg length is
        self.hem = self.kn - .08 if worn is None else c["LowerTorso"].z + (CAPE_HEM - worn.centre["LowerTorso"].z) * rig.s["LowerTorso"][1] / worn.s["LowerTorso"][1]
        w, hp, kn, an, el, sh, wr, xa, xl = self.w, self.hp, self.kn, self.an, self.el, self.sh, self.wr, self.xa, self.xl
        self.torso = Block([(w - .10, 0, 0, .86, .50, .17), (w + .30, 0, 0, .90, .52, .18), (w + 1.00, 0, 0, 1.00, .56, .20), (w + 1.42, 0, 0, .98, .54, .20), (w + 1.66, 0, 0, .84, .46, .20)])
        self.pelvis = Block([(hp - .16, 0, 0, .86, .50, .18), (w + .04, 0, 0, .87, .50, .17)])
        self.uarm = Block([(el - .26, xa, 0, .335, .345, .15), (sh + .02, xa, 0, .345, .365, .15)])
        self.larm = Block([(wr - .08, xa, 0, .27, .29, .13), (el + .24, xa, 0, .325, .335, .15)])
        self.uleg = Block([(kn - .24, xl, 0, .375, .385, .15), (kn + .30, xl, 0, .410, .430, .16), (hp + .16, xl, 0, .400, .430, .16)])
        self.lleg = Block([(an - .05, xl, 0, .34, .36, .14), (kn + .22, xl, 0, .365, .375, .15)])
        self.fx = xl + .02
        self.sole = Block([(0, self.fx, -.19, .480, .690, .24), (.15, self.fx, -.19, .490, .700, .25)])
        self.upper = Block([(.12, self.fx, -.19, .455, .665, .23), (.34, self.fx, -.17, .440, .630, .23), (.46, self.fx, -.13, .420, .575, .22)])
        self.ankle = Block([(.30, xl, .06, .385, .410, .17), (an + .20, xl, .03, .375, .395, .16)])


def fist(f, col, grow=0.0, cuff=0.0):
    """Closed smooth fist, blocky thumb and a wrist stub of the left hand; grow thickens the fist, cuff the wrist stub."""
    x, wr = f.xa, f.wr
    P = lambda a, b, c: (x + a, b, wr + c)  # noqa: E731
    taper = lambda v: v * (1 - .10 * np.clip(-v[:, 2:] / .27, -1, 1)) ** [1, 1, 0]  # noqa: E731
    g, c = grow, cuff
    return [box(P(0, 0, -.06), (.225 + c, .235 + c, .13 + c * .6), .06, col[0], seg=4),
            box(P(0, .035, -.385), (.270 + g, .255 + g, .275 + g), .075, col[1], seg=6, shape=taper),
            box(P(-.225, -.120, -.315), (.100 + g, .105 + g, .185 + g), .060, col[1], frame((.06, -.22, 1), (0, 1, 0)), 5)]


# ---------------------------------------------------------------- body
def body(kit, f):
    w, hp, kn, an = f.w, f.hp, f.kn, f.an
    sk = lambda b, **k: b.solid(SKIN, off=SKIN_OFF, **k)  # noqa: E731
    kit.put("body", "base", "UpperTorso", "skin", [sk(f.torso, bevel=.05, top=.16, m=7, flat=4)])
    kit.put("body", "base", "LowerTorso", "skin", [sk(f.pelvis, bevel=.10, top=.03, m=3)])
    kit.lr("body", "base", "UpperArm", "skin", [sk(f.uarm, bevel=.24, top=.12, m=5, seg=5)])
    kit.lr("body", "base", "LowerArm", "skin", [sk(f.larm, bevel=.05, top=.24, m=4, seg=5)])
    kit.lr("body", "base", "Hand", "skin", fist(f, (SKIN, SKIN), 0, -.0))
    kit.lr("body", "base", "UpperLeg", "skin", [sk(f.uleg, bevel=.22, top=.10, m=5, seg=5)])
    kit.lr("body", "base", "LowerLeg", "skin", [sk(f.lleg, bevel=.05, top=.22, m=4, seg=5)])
    kit.lr("body", "base", "Foot", "skin", [f.sole.solid(SKIN, off=-.07, bevel=.03, m=2, flat=4),
                                            f.upper.solid(SKIN, off=-.06, bevel=.02, top=.15, m=4, arc=6, flat=4, seg=5),
                                            f.ankle.solid(SKIN, off=-.06, bevel=.03, m=3)])
    # dark shorts: waist to mid thigh
    kit.put("body", "base", "LowerTorso", "fixed", [f.pelvis.solid(UNDER, off=-.02, bevel=.10, top=.03, m=3)])
    kit.lr("body", "base", "UpperLeg", "fixed", [f.uleg.solid(UNDER, hp - .36, hp + .16, off=-.02, bevel=.04, top=.10, m=3)])


# ---------------------------------------------------------------- head
class Skull:
    """The OLD head block (fit spec head.corner). Hair and beards are still modelled on it and then carried onto the shared head
    (robelior_head.carry); the elf, dwarf and orc drafts build their faces on it until they move to robelior_head."""

    def __init__(self, f, corner="B"):
        c = FIT["head"]["corner"][corner]
        self.z0, self.bev, self.r = f.z0, c["bevel"], c["radius"]
        self.b = Block([(self.z0 + .07, 0, 0, FIT["head"]["halfWidth"], .650, self.r), (self.z0 + 1.40, 0, 0, FIT["head"]["halfWidth"], .650, self.r)])

    def solid(self, col, **k):
        return self.b.solid(col, bevel=self.bev, top=self.bev, **k)

    def y(self, x, z):
        """Front surface depth including the rounded rim."""
        d = np.minimum(np.asarray(z) - (self.z0 + .07), (self.z0 + 1.40) - np.asarray(z))
        t = np.clip(1 - d / self.bev, 0, 1)
        return self.b.y(x, z) + self.bev * (1 - np.sqrt(np.clip(1 - t * t, 0, 1)))


carve, mouth_open = HD.carve, HD.mouth_open


def brow(sk, s, eye, tilt=1.0, lift=0.0, col=BROW):
    """Signature of the race drafts; the shape is the one of robelior_head."""
    return HD.brow(s, eye, tilt, lift, col)


def eyes(eye):
    return HD.eyes(eye, glint=False)


def head_form(f):
    return HD.Form(f.z0, HD.proportion(f.rig, f.worn))


def face(kit, f, option):
    hd = head_form(f)
    skull, feat = HD.face(hd, SKIN, option.removeprefix("human_m_"), BROW)
    kit.put("face", option, "Head", "skin", [skull, HD.neck(hd, SKIN)])
    kit.put("face", option, "Head", "fixed", feat)


def ears(kit, f):
    z0 = f.z0
    kit.put("ears", "standard", "Head", "skin", [ball((s * .715, .08, z0 + .56), (.065, .095, .14), SKIN, 14, 10, 2.4) for s in (-1, 1)])


# ---------------------------------------------------------------- hair
def _lerp_az(a, b, t):
    return a + (b - a) * t


def hair(kit, f, style):
    pal = HAIRS[style]
    out, lock = H.wig(f.rig, pal, ns=8, mscale={"human_m_blond_messy": .78, "human_m_tousled": .92}.get(style, 1.0))     # 8-sided leaves: every hair mesh stays under HAIR_TRIANGLE_LIMIT
    if style == "human_m_tousled":
        H.tousled(lock)
        # extra thin flicks over the fringe and at the crown, so the strands read as single locks
        lock([(14, 50, .06), (2, 62, .24), (-12, 62, .32), (-22, 52, .40), (-26, 44, .50)], .09, .08, 16, .5, start=.5, sharp=1.6)
        lock([(36, 52, .06), (30, 68, .26), (8, 78, .36), (-18, 78, .46), (-38, 70, .58)], .09, .08, 16, .5, start=.5, sharp=1.6)
        lock([(150, 52, .08), (162, 66, .22), (200, 72, .34), (232, 60, .44)], .10, .09, 16, .5, start=.5, sharp=1.6)
        lock([(60, 40, .06), (78, 52, .22), (100, 52, .34), (118, 40, .46)], .09, .08, 14, .5, start=.5, sharp=1.6)
    elif style == "human_m_blond_messy":
        mirrored = lambda path, w, h, *a, **k: lock([(-az, el, o) for az, el, o in path], w * .92, h * 1.15, *a, **k)  # noqa: E731
        H.tousled(mirrored)
        for i, az in enumerate((-70, -40, -10, 20, 50, 80, 130, 175, 220, 260)):
            up = 1 if i % 2 else -1
            lock([(az, 40, .06), (az + 8 * up, 62, .24), (az + 22 * up, 76, .40), (az + 38 * up, 70, .58), (az + 50 * up, 60, .74)], .20, .12, 18, .5, start=.5)
    elif style == "human_m_red_swept":
        def over(lat, stops, *a, **k):
            """Strand brushed from front to back beside the middle: lat = degrees to his left, stops = (degrees from front over the crown, height).
            It keeps its own lane over the whole crown, so no strand bridges the head and the lanes stay closed."""
            la, path = math.radians(lat), []
            for deg, off in stops:
                t = math.radians(deg)
                x, y, z = math.sin(la), math.cos(la) * math.cos(t), math.cos(la) * math.sin(t)
                path.append((math.degrees(math.atan2(x, y)), math.degrees(math.asin(z)), off))
            lock(path, *a, **k)
        # nape tier, then the middle tier: overlapping leaves around the back, tips flick out
        for az, el in ((180, -42), (157, -40), (203, -40), (134, -36), (226, -36), (113, -28), (247, -28)):
            f_ = 0 if az == 180 else 4 if az < 180 else -4
            lock([(az - f_, 16, .05), (az, -10, .09), (az, el + 12, .11), (az - f_, el, .17)], .21, .13, 11)
        for az, el in ((169, -14), (192, -17), (146, -12), (214, -10), (122, -8), (238, -11)):
            f_ = 3 if az < 180 else -3
            lock([(az, 46, .06), (az, 26, .12), (az - f_, 6, .16), (az - 2 * f_, el, .30)], .25, .15, 12)
        # crown: a closed lower layer of lanes from the hairline to the back of the head, a lifted upper layer covers the seams
        for i, lat in enumerate((-50, -34, -17, 0, 17, 34, 50)):
            e = .03 * (i % 2)
            over(lat, [(42, .04), (62, .13 + e), (90, .14 + e), (120, .15 + e), (146, .19 + e), (166 + 5 * (i % 2), .30)], .25, .16, 16, .5, start=.75)
        for i, lat in enumerate((-42, -25, -8, 9, 26, 43)):
            e = .05 * (i % 2)
            over(lat, [(44, .08), (60, .24 + e), (84, .27 + e), (112, .24 + e), (136, .26), (152 + 6 * (i % 2), .42)], .22, .17, 16, .45, start=.65)
        # fringe: leaves from the parting over his left eye, swept across the forehead to his right
        lock([(24, 48, .08), (8, 54, .22), (-10, 44, .22), (-22, 31, .19), (-25, 21, .21)], .18, .15, 14, start=.6)
        lock([(24, 52, .08), (-2, 58, .25), (-28, 46, .25), (-46, 29, .21), (-54, 15, .25)], .21, .16, 15, start=.6)
        lock([(22, 48, .08), (34, 50, .20), (48, 38, .21), (59, 22, .19), (64, 11, .24)], .18, .15, 14, start=.6)
        # sides: brushed back over the temples and ears
        for s_ in (-1, 1):
            lock([(s_ * 62, 42, .05), (s_ * 78, 30, .16), (s_ * 95, 14, .19), (s_ * 111, 0, .26), (s_ * 121, -7, .40)], .24, .15, 14, start=.6)
            lock([(s_ * 66, 30, .03), (s_ * 78, 14, .11), (s_ * 92, -4, .14), (s_ * 106, -20, .22)], .20, .13, 12, start=.55)
            lock([(s_ * 70, 26, .02), (s_ * 75, 8, .07), (s_ * 80, -8, .10), (s_ * 85, -22, .16)], .14, .11, 10)
            lock([(s_ * 82, 50, .06), (s_ * 97, 39, .20), (s_ * 112, 27, .23), (s_ * 128, 13, .24), (s_ * 139, 1, .36)], .25, .16, 14, start=.7)
    elif style == "human_m_black_tied":
        z0 = f.z0
        # hair pulled up tight: every strand runs from the hairline straight up to the knot at the crown
        for k, a in enumerate(range(-80, 281, 20)):
            d = (180 - a + 180) % 360 - 180
            lock([(a, 34, .05), (a + d * .30, 54, .08), (a + d * .68, 68, .10), (180, 74, .13)], .13, .08, 12, .5, start=.7, sharp=1.5)
        for a in (-96, -126, 96, 126):                        # short sideburns in front of the ears
            lock([(a, 30, .05), (a + (6 if a > 0 else -6), 4, .08), (a + (10 if a > 0 else -10), -18, .12)], .10, .07, 10, .5, start=.7)
        out.append(ball((0, .30, z0 + 1.74), (.34, .32, .30), "#232029", 18, 12, 2.4))
        out.append(sweep([(0, .30, z0 + 1.86), (0, .36, z0 + 2.08), (0, .50, z0 + 2.22), (0, .68, z0 + 2.14)], lambda q: .15 * (1 - q) ** .7 + .02, .09, (1, 0, 0), "#363440", 10, 18, 2.2, ends=.04))
        for k in (-1, 1):
            out.append(sweep([(0, .30, z0 + 1.80), (k * .16, .34, z0 + 2.00), (k * .26, .44, z0 + 2.10)], lambda q: .09 * (1 - q) + .015, .06, (0, 1, 0), "#2a2832", 8, 12, 2.2))
        t = np.radians(np.linspace(0, 360, 20, endpoint=False))
        out.append(sweep(np.stack([.36 * np.cos(t), .30 + .34 * np.sin(t), 0 * t + z0 + 1.60], 1), .05, .05, np.stack([0 * t, 0 * t, 0 * t + 1], 1), "#9c2a2a", 8, 20, 2.2, True))
    else:
        raise KeyError(style)
    kit.put("hairstyle", style, "Head", "hair", out)


# ---------------------------------------------------------------- beards
def beard(kit, f, style, corner="B", joined=False):
    """A shell around the lower head: thick over chin and jaw, thin sideburns, sunk into the skull at the back. joined: one closed band from ear to
    ear, the full beard ends inside the scarf (human); without it chin and sideburns are separate pieces (still used by the orc draft)."""
    sk = Skull(f, corner)
    z0 = sk.z0
    cfg = {"human_m_stubble": dict(T=.028, lo=z0 + .07, chin=z0 + .36, side=z0 + .60, col="#4a3524", drop=.0, saw=.0, lobe=.0),
           "human_m_short_boxed": dict(T=.085, lo=z0 - .08, chin=z0 + .33, side=z0 + .64, col="#4b2d19", drop=.05, saw=.0, lobe=.30),
           "human_m_full": dict(T=.16, lo=z0 - .38, chin=z0 + .34, side=z0 + .66, col="#16120f", drop=.30, saw=.16, lobe=.50)}[style]
    if joined and style == "human_m_full":
        cfg.update(T=.18, lo=z0 - .16, drop=.14, saw=.08)              # short enough to end inside the scarf instead of cutting through its folds
    n_v = 9
    ring = sk.b.section(z0 + .7, 0, 5, 3)[:, :2]
    nj = len(ring)
    t = np.roll(ring, -1, 0) - np.roll(ring, 1, 0)
    nrm = np.stack([t[:, 1], -t[:, 0]], 1)
    nrm /= np.linalg.norm(nrm, axis=1)[:, None]
    ang = np.degrees(np.arctan2(ring[:, 0], -ring[:, 1]))          # 0 = front, 90 = his left
    front = np.clip(1 - (np.abs(ang) - 30) / 25, 0, 1)
    side = np.clip(1 - (np.abs(ang) - 85) / 25, 0, 1)
    zhi = cfg["chin"] + (cfg["side"] - cfg["chin"]) * step(30, 80, np.abs(ang))
    zlo = np.where(np.abs(ang) < 60, cfg["lo"], cfg["lo"] + (cfg["chin"] - cfg["lo"]) * .55 * step(60, 90, np.abs(ang)))
    wgt = side if joined else np.maximum(front, side * (np.abs(ang) > 60))
    cheek = np.clip(1 - (np.abs(ang) / 80) ** 2, 0, 1)                    # 1 at the chin, 0 at the ears: the lower edge dips into a chin and the thickness swells there
    tuft = np.abs((ang / 17) % 1 - .5) * 2                                 # triangle wave: hairy points along the lower edge
    zlo = zlo - cfg["drop"] * cheek - cfg["saw"] * cheek * tuft
    rows = []
    for i in range(n_v):
        v = i / (n_v - 1)
        z = zlo + (zhi - zlo) * v
        edge = np.sqrt(np.clip(np.sin(np.pi * v), 0, 1)) * .92 + .08
        th = cfg["T"] * wgt * edge * (1 + cfg["lobe"] * cheek ** 2 * (1 - v) + .10 * np.sin(np.radians(ang) * 4 + v * 3)) - .035 * (1 - wgt)
        inset = np.clip(1 - (z - (z0 + .07)) / sk.bev, 0, 1)
        off = th - sk.bev * (1 - np.sqrt(np.clip(1 - inset ** 2, 0, 1)))
        p = np.stack([ring[:, 0] + nrm[:, 0] * off, ring[:, 1] + nrm[:, 1] * off, z], 1)
        rows.append(p)
    pal = cfg["col"]
    g = T.grid(A(rows), pal)
    kit.put("beard", style, "Head", "hair", [g])


# ---------------------------------------------------------------- outfit
def tabard_upper(f, out):
    w, b = f.w, f.torso
    for s in (-1, 1):
        fn = lambda x, z, off=.055, s=s: np.stack([x, b.y(x, z, s) + s * off, z], -1)  # noqa: E731
        hw = lambda z: .56 + .06 * (z - w) / 1.5  # noqa: E731
        o = (0, s, 0)
        z0, z1 = w - .06, w + 1.38
        out.append(sheet(lambda u, v: fn((2 * u - 1) * hw(z0 + (z1 - z0) * v), z0 + (z1 - z0) * v), .045, BLUE, o, .03, 8, 9, -.09))
        for q in (-1, 1):
            out.append(sheet(lambda u, v: fn(q * (hw(z0 + (z1 - z0) * v) - .015 + .095 * u), z0 + (z1 - z0) * v), .080, GOLD, o, .022, 2, 8, -.09))
    out += on(H.lion(0, w + .80, .72), lambda x, z: b.y(x, z) - .098)


def scarf(f, out):
    w = f.w
    for k, (rx, ry, y, z, sag, r, h, c) in enumerate(((.74, .58, -.02, 1.43, .13, .16, .130, BLUE2), (.70, .58, -.02, 1.62, .05, .170, .130, BLUE))):
        t = np.radians(np.linspace(0, 360, 24, endpoint=False))
        sq = (np.abs(np.sin(t)) ** 3 + np.abs(np.cos(t)) ** 3) ** (-1 / 3)
        fr = np.clip(np.cos(t), 0, 1)
        pts = np.stack([rx * np.sin(t) * sq, y - (ry + .07 * fr) * np.cos(t) * sq, w + z - sag * fr + .02 * np.sin(3 * t + k)], 1)
        nn = np.stack([.6 * np.sin(t), -.6 * np.cos(t), 0 * t + .8], 1)
        out.append(sweep(pts, lambda q, r=r, k=k: r * (1 + .10 * np.sin(q * 31 + 2 * k)), lambda q, h=h, k=k: h * (1 + .08 * np.cos(q * 25 + k)), nn, c, 12, 38, 2.6, True, ridge=.18))
    fold = [(-.72, -.34, 1.60), (-.40, -.66, 1.50), (.05, -.77, 1.38), (.44, -.72, 1.32), (.80, -.42, 1.42)]
    out.append(sweep([(x, y, w + z) for x, y, z in fold], lambda q: .13 * np.sin(np.pi * np.clip(q, .02, .98)) ** .5, lambda q: .09 * np.sin(np.pi * np.clip(q, .02, .98)) ** .5,
                     [(-.6, -.7, .5), (-.3, -.9, .4), (0, -1, .35), (.3, -.9, .4), (.6, -.7, .5)], BLUE, 12, 26, 2.4))


def flaps(f, s):
    """The lower tabard of one side, front (s = -1) and back, as two halves that hang from the thighs (left half; the right is mirrored)."""
    z1, z0 = f.w - .02 - .10, f.hp - FLAP
    out = []
    for sg in (-1, 1):
        fn = lambda x, z, sg=sg: np.stack([x, sg * (.56 + .16 * (z1 - z) / (z1 - z0)) + 0 * x, z], -1)  # noqa: E731
        hw = lambda z: .50 + .05 * (z1 - z) / (z1 - z0)  # noqa: E731
        o = (0, sg, 0)
        zz = lambda v: z0 + (z1 - z0) * v  # noqa: E731
        out.append(sheet(lambda u, v: fn(.02 + (hw(zz(v)) - .02) * u, zz(v)), .035, BLUE, o, .03, 6, 6, -.035))
        out.append(sheet(lambda u, v: fn(hw(zz(v)) - .05 + .095 * u, zz(v)), .065, GOLD, o, .022, 2, 6, -.055))
        out.append(sheet(lambda u, v: fn(.02 + .095 * u, zz(v)), .065, GOLD, o, .022, 2, 6, -.055))
        out.append(sheet(lambda u, v: fn(.02 + (.595 - .02) * u, z0 - .03 + .10 * v), .072, GOLD, o, .022, 6, 2, -.060))
    return out


def outfit(kit, f):
    w, hp = f.w, f.hp
    out = [f.torso.solid(DARK, bevel=.05, top=.16, m=7, flat=4), f.torso.solid(COAT, w + .30, w + 1.50, .035, .035, m=6, flat=4),
           f.torso.solid(GOLD2, w + .295, w + .355, .050, .02, m=2, seg=2)]
    tabard_upper(f, out)
    scarf(f, out)
    kit.put("outfit", KNIGHT, "UpperTorso", "fixed", out)
    kit.lr("outfit", KNIGHT, "UpperArm", "fixed", [f.uarm.solid(DARK, bevel=.24, top=.12, m=5, seg=5)])
    kit.lr("outfit", KNIGHT, "LowerArm", "fixed", [f.larm.solid(DARK, bevel=.05, top=.24, m=4, seg=5)])
    k = Block([(hp - SKIRT, f.xl + .045, 0, .475, .530, .18), (hp + .24, f.xl - .005, 0, .425, .480, .18)])
    kit.lr("outfit", KNIGHT, "UpperLeg", "fixed", [k.solid(COAT, bevel=.03, top=.10, m=4), k.solid(GOLD, hp - SKIRT - .01, hp - SKIRT + .08, .025, .025, m=2)] + flaps(f, 1))


def legs(kit, f):
    kit.put("legs", "trousers_dark", "LowerTorso", "fixed", [f.pelvis.solid(DARK2, bevel=.10, top=.03, m=3)])
    kit.lr("legs", "trousers_dark", "UpperLeg", "fixed", [f.uleg.solid(DARK2, bevel=.22, top=.10, m=5, seg=5)] + thigh_plates(f))
    kit.lr("legs", "trousers_dark", "LowerLeg", "fixed", [f.lleg.solid(DARK2, bevel=.05, top=.22, m=4, seg=5)])


def thigh_plates(f):
    """Steel thigh plates with gold frames on the outer side of the left thigh: a lower and an upper lame; the upper one stands off further so it clears the tabard coat."""
    x, kn, hp = f.xl, f.kn, f.hp
    off = lambda z: np.interp(z, [hp - .66, hp - .46, hp + .20], [.55, .66, .56])  # noqa: E731
    out = []
    for z0, z1, hw, col in ((kn + .16, hp - .40, .31, STEEL2), (hp - .50, hp - .02, .33, STEEL)):
        fn = lambda u, v, z0=z0, z1=z1, hw=hw: np.stack([x + off(z0 + (z1 - z0) * v) - .10 * np.abs(2 * u - 1) ** 2, (2 * u - 1) * hw, z0 + (z1 - z0) * v], -1)  # noqa: E731
        out.append(sheet(fn, .05, col, (1, 0, 0), .03, 6, 7, -.02))
        e = np.linspace(0, 1, 7)
        for q in ((fn(0 * e + .04, e), .040), (fn(0 * e + .96, e), .040), (fn(e, 0 * e + .03), .045), (fn(e, 0 * e + .97), .045)):
            out.append(sweep(q[0] + [.04, 0, 0], q[1], .036, (1, 0, 0), GOLD, 10, 16, 5, ends=.06))
        for fy in (.22, .78):
            out.append(H.rivet(fn(fy, .5) + [.05, 0, 0], (1, 0, 0), .042, "#ffc850"))
    return out


def belt(kit, f):
    w = f.w
    bz = w - .02
    bl = Block([(bz - .17, 0, 0, .97, .635, .20), (bz + .17, 0, 0, .97, .635, .20)])
    out = [bl.solid(LEATHER, bevel=.035, m=3, flat=4)]
    for z in (-.115, .115):
        out.append(bl.solid(LEATHER2, bz + z - .014, bz + z + .014, .010, .008, m=2, seg=2))
    for x in (-.62, .62):
        for s in (-1, 1):
            out.append(box((x, s * .645, bz), (.085, .035, .195), .025, LEATHER2))
            out.append(H.rivet((x, s * .680, bz), (0, s, 0), .036))
    y = -.655
    sq = lambda r: [(-r, bz - r), (r, bz - r), (r, bz + r), (-r, bz + r)]  # noqa: E731
    q = [plate([sq(.235), sq(.165)], .055, .020, GOLD, 2), plate([sq(.19)], .022, .006, GOLD2, 1), T.gem(H.star(0, bz, .160, .42), .060, "#ffc850", .02)]
    q[0].v[:, 1] += y - .02
    q[1].v[:, 1] += y
    q[2].v[:, 1] += y - .018
    kit.put("belt", "leather_star", "LowerTorso", "fixed", out + q)


def shoulders(kit, f):
    """Steel pauldron with gold rims. Compared with toy v3: inner edge outside the hair block, lower dome, shorter reach, so the
    dome clears the head and the arms do not look stuck out (animation test findings 1 and 4)."""
    sh, xo = f.sh, f.xa - SHOULDER_INNER
    m = Matrix.Translation((xo, 0, sh - .10)) @ Matrix.Rotation(math.radians(13), 4, "Y")
    out = []
    for L, D, Hh, z, x0, col, rim, rw, rh in ((.76, .52, .20, -.58, .09, STEEL2, GOLD2, .030, .040), (.84, .62, .30, -.32, .04, STEEL2, GOLD2, .035, .045), (.90, .66, .42, -.02, .0, STEEL, GOLD, .060, .090)):
        p = 2.7
        a = np.linspace(0, 1, 15) * math.pi / 2
        q = np.stack([L * np.sin(a) ** (2 / p), -D * np.cos(a) ** (2 / p), 0 * a], 1)
        low = np.vstack([q, q[-2::-1] * [1, -1, 1]])
        e = np.linspace(0, math.pi, 21)
        arch = np.stack([0 * e, -D * np.sign(np.cos(e)) * np.abs(np.cos(e)) ** (2 / p), Hh * np.sin(e) ** (2 / p)], 1)
        nl = unit(low * [1 / L ** 2, 1 / D ** 2, 0] + [1e-6, 0, 0])
        na = unit(arch * [0, 1 / D ** 2, 1 / Hh ** 2] + [0, 0, 1e-6])
        g = [H.pauldron(L, D, Hh, col), sweep(low + [0, 0, rh * .6], rh, rw, nl, rim, 12, 40, 5, ends=.02)]
        if rim == GOLD:
            g.append(sweep(arch + [rh * .55, 0, 0], rh, rw, na, rim, 12, 34, 5, ends=.02))
            k = (1 - .62 ** p) ** (1 / p)
            g.append(sweep(low * [k, k, 1] + [0, 0, .62 * Hh], .040, .036, unit(nl + [0, 0, .9]), STEEL3, 10, 36, 4, ends=.02))
            g.append(sweep(low * [.985, .985, 1] + [0, 0, rh * 1.75], .028, .030, nl, STEEL3, 8, 36, 2.6, ends=.02))
            for i in range(7):
                d = math.radians(12 + 26 * i)
                kk = (abs(math.sin(d) / L) ** p + abs(math.cos(d) / D) ** p) ** (-1 / p)
                c = A([kk * math.sin(d), -kk * math.cos(d), rh * .6])
                n = unit(A([c[0] / L ** 2, c[1] / D ** 2, 0]))
                g.append(H.rivet(c + n * rw, n, .036, "#ffc850"))
            for i in (4, 7, 10, 13, 16):
                g.append(H.rivet(arch[i] + na[i] * rw + [rh * .55, 0, 0], na[i], .034, "#ffc850"))
        for d in ((40, 140) if rim == GOLD else (62, 118)):            # corner studs: a gold bracket with a rivet on top
            r_ = math.radians(d)
            kk = (abs(math.sin(r_) / L) ** p + abs(math.cos(r_) / D) ** p) ** (-1 / p)
            c = A([kk * math.sin(r_), -kk * math.cos(r_), rh * .6])
            n = unit(A([c[0] / L ** 2, c[1] / D ** 2, 0]))
            big = rim == GOLD
            g.append(box(c + n * rw * .5 + [0, 0, .02], (.075 if big else .05,) * 2 + (.055 if big else .04,), .03, GOLD2))
            g.append(H.rivet(c + n * rw * .5 + [0, 0, .075 if big else .055], (0, 0, 1), .052 if big else .035, "#ffc850"))
        for c in g:
            c.bend(H.dip(D, L, .20)).bend(lambda v, x0=x0, z=z: v + A([x0, 0, z])).move(m)
        out += g
    kit.lr("shoulders", "steel_lion", "UpperArm", "fixed", out)


def bracers(kit, f):
    x, el, wr = f.xa, f.el, f.wr
    kit.lr("bracers", "steel_gold", "UpperArm", "fixed", [f.uarm.solid(STEEL2, el + .13, el + .36, .040, .03, m=2), f.uarm.solid(GOLD2, el + .115, el + .165, .055, .018, m=2, seg=2)])
    v = Block([(wr + .02, x, 0, .390, .410, .12), (el - .10, x, 0, .345, .360, .12)])
    out = [v.solid(STEEL, wr + .06, el - .10, 0, .03, m=4, arc=3), v.solid(GOLD, wr + .02, wr + .15, .050, .035, m=2, arc=3), v.solid(GOLD, el - .185, el - .07, .045, .032, m=2, arc=3)]
    z0, z1 = wr + .13, el - .165
    zc, hz = (z0 + z1) / 2, (z1 - z0) / 2
    out.append(box((x + .350, 0, zc), (.035, .20, hz), .02, STEEL3))
    out.append(box((x, -.380, zc), (.16, .030, hz), .02, STEEL3))
    for y in (-.14, .14):
        for z in (-hz + .07, hz - .07):
            out.append(H.rivet((x + .385, y, zc + z), (1, 0, 0), .022, STEEL2))
    kit.lr("bracers", "steel_gold", "LowerArm", "fixed", out)


def gloves(kit, f):
    kit.lr("gloves", "leather_dark", "Hand", "fixed", fist(f, ("#3c2d26", GLOVE), .04, .045))


def shins(kit, f):
    x, kn, an = f.xl, f.kn, f.an
    fr = lambda z: -.42 - .10 * step(kn + .20, kn - .02, z) - .03 * step(kn - .10, kn - .42, z)  # noqa: E731
    z0, z1 = an + .10, kn + .09        # ends just over the knee, so a deep knee bend does not drive the plate into the thigh
    fn = lambda u, v: np.stack([x + (2 * u - 1) * (.25 + .075 * v), fr(z0 + (z1 - z0) * v) + .09 * np.abs(2 * u - 1) ** 2, z0 + (z1 - z0) * v], -1)  # noqa: E731
    out = [sheet(fn, .055, STEEL, (0, -1, 0), .03, 6, 8, -.10)]
    e = np.linspace(0, 1, 7)
    for q in ((fn(0 * e + .04, e), .044), (fn(0 * e + .96, e), .044), (fn(e, 0 * e + .04), .050), (fn(e, 0 * e + .96), .050)):
        out.append(sweep(q[0] + [0, -.045, 0], q[1], .040, (0, -1, 0), GOLD, 10, 16, 5, ends=.06))
    g = T.gem([(0, -.15), (.095, 0), (0, .15), (-.095, 0)], .060, "#f4b840", .03)
    out.append(g.bend(lambda v: v + A([x, float(fr(kn - .02)) - .055, kn - .03])))
    kit.lr("shins", "steel_gold", "LowerLeg", "fixed", out)


def footwear(kit, f):
    x, kn, an, fx = f.xl, f.kn, f.an, f.fx
    b = Block([(an - .10, x, .01, .395, .420, .15), (an + .38, x, .01, .440, .460, .16)])
    kit.lr("footwear", "boots_leather", "LowerLeg", "fixed", [b.solid(BOOT, bevel=.04, m=4), b.solid(LEATHER2, an + .27, an + .40, .035, .035, m=2)])
    out = [f.sole.solid(SOLE, bevel=.03, m=2, flat=4),
           f.upper.solid(BOOT, bevel=.02, top=.15, m=4, arc=6, flat=4, seg=5),
           f.ankle.solid(BOOT, bevel=.03, m=3)]
    out += [Block([(.13, fx, -.635, .485, .260, .22), (.42, fx, -.600, .450, .225, .20)]).solid(LEATHER2, bevel=.02, top=.17, m=3, arc=6, seg=5),
            Block([(.13, fx, -.385, .496, .055, .04), (.455, fx, -.385, .456, .055, .04)]).solid(GOLD, bevel=.018, top=.025, m=2, arc=2, flat=1, seg=2),
            Block([(.13, fx, -.12, .478, .085, .04), (.52, fx, -.12, .435, .085, .04)]).solid(LEATHER2, bevel=.02, top=.05, m=2, arc=2, seg=2),
            Block([(.13, fx, .40, .475, .125, .10), (.36, fx, .36, .43, .11, .10)]).solid(LEATHER2, bevel=.03, m=2)]
    g = plate([[(-.085, -.085), (.085, -.085), (.085, .085), (-.085, .085)], [(-.045, -.045), (.045, -.045), (.045, .045), (-.045, .045)]], .03, .012, GOLD, 1)
    m = Matrix.Translation((fx + .465, -.12, .30)) @ Matrix.Rotation(math.radians(90), 4, "Z")
    kit.lr("footwear", "boots_leather", "Foot", "fixed", out + [g.move(m)])


LION_CAPE = dict(option="lion_blue", cloth=BLUE, border=GOLD, lining=CAPE_LINING, emblem=True, back=0.0)


def cape(kit, f, look=LION_CAPE):
    """Rigid cape, cut at the waist: the upper piece belongs to UpperTorso, the lower to LowerTorso. look: option id, colours, emblem (the gold lion and
    the hem ornaments; without it the cape is plain) and back (studs the whole cape stands further off the body)."""
    option, cloth, border, off = look["option"], look["cloth"], look["border"], look["back"]
    w, b = f.w, f.torso
    zt, zh = w + 1.50, f.hem
    zz = lambda v: zt + (zh - zt) * v  # noqa: E731
    vw = (zt - w) / (zt - zh)

    def lean(z):
        return np.where(z >= w, b.y(0, np.maximum(z, w), 1) + .12 + .10 * np.clip(1 - (z - w) / .5, 0, 1), .72 + .18 * np.clip((w - z) / 1.03, 0, 1)) + off      # clears belt studs and thigh flaps, then hangs straight

    def fn(u, v):
        z = zz(v)
        x = (2 * u - 1) * (.74 + .38 * v)
        return np.stack([x, lean(z) + .025 * np.sin(u * math.pi * 6) * np.sqrt(v), z + .05 * v * np.sin(u * math.pi * 6 + 1)], -1)
    o = (0, 1, 0)

    def piece(va, vb, hem):
        g = lambda a, b_: (lambda u, v: fn(a + (b_ - a) * u, va + (vb - va) * v))  # noqa: E731
        k = .012 if hem else 0            # the lower piece laps over the upper one at the waist
        res = [sheet(g(0, 1), .04 + k, cloth, o, .03, 14, 10 if hem else 6, -.07)]
        res.append(sheet(g(0, .045), .062 + k, border, o, .022, 2, 10 if hem else 6, -.07))
        res.append(sheet(g(.955, 1), .062 + k, border, o, .022, 2, 10 if hem else 6, -.07))
        if hem:
            res.append(sheet(lambda u, v: fn(u, vb - .055 + .055 * v), .062 + k, border, o, .022, 14, 2, -.07))
        return res
    upper = piece(0, vw + .04, False)
    lower = piece(vw, 1, True)
    rot = Matrix.Rotation(math.pi, 4, "Z")
    if look["emblem"]:
        em = H.lion(0, w - .54, .78)      # middle of the cape: as high as it fits wholly on the lower piece, never across the cut at the waist
        em = [q.move(rot) for q in em]
        lower += on(em, lambda x, z: lean(z) + .04 + .012 + .025 + .015)      # lap of the lower piece and its ripples
    # collar: a thick rolled hood behind the neck with a darker lining roll, standing on the top edge of the cape
    xs = np.linspace(-.82, .82, 9)
    yb = float(lean(zt - .05)) + .10
    roll = lambda dy, dz: [(x, yb + dy - .52 * (x / .82) ** 4, zt + dz + .05 * (1 - (x / .82) ** 2)) for x in xs]  # noqa: E731
    taper = lambda q: .20 * np.sin(np.pi * np.clip(q, .03, .97)) ** .45 + .01  # noqa: E731
    upper.append(sweep(roll(.06, -.02), taper, .15, (0, 0, 1), cloth, 12, 30, 2.4, ridge=.15, ends=.03))
    upper.append(sweep(roll(-.10, -.05), lambda q: taper(q) * .82, .11, (0, 0, 1), look["lining"], 10, 24, 2.4, ends=.03))
    # gold hem ornaments: a larger leaf-and-scroll piece in the middle and four smaller ones, laid on the wavy cape surface
    half = [(0, .34), (.07, .21), (.09, .07), (.17, .15), (.29, .18), (.35, .10), (.31, .00), (.21, -.06), (.11, -.07), (.08, -.16), (0, -.23)]
    shape = half + [(-x, z) for x, z in half[-2:0:-1]]
    for xc, k in ((0, .62), (-.40, .46), (.40, .46), (-.80, .40), (.80, .40)) if look["emblem"] else ():
        g = plate([[(x * k, z * k) for x, z in shape]], .03, .008, GOLD, 1).move(rot)
        g.v[:, 0] += xc
        g.v[:, 2] += zh + .21
        surf = lambda x, z: lean(z) + .025 * np.sin((x / (.74 + .38 * np.clip((z - zt) / (zh - zt), 0, 1)) + 1) / 2 * math.pi * 6) * np.sqrt(np.clip((z - zt) / (zh - zt), 0, 1)) + .052 + .025  # noqa: E731
        lower += on([g], surf)
    kit.put("cape", option, "UpperTorso", "fixed", upper)
    kit.put("cape", option, "LowerTorso", "fixed", lower)


# ---------------------------------------------------------------- assembly
def build_base(f):
    kit = Kit()
    body(kit, f)
    for o in FACES:
        face(kit, f, o)
    ears(kit, f)
    for s in HAIRS:
        hair(kit, f, s)
    for s in BEARDS:
        beard(kit, f, s, joined=True)
    hd = head_form(f)
    for (slot, *_), comps in kit.rows.items():
        if slot in ("ears", "hairstyle", "beard"):
            HD.carry(hd, comps)
    return kit


def build_knight(f):
    kit = Kit()
    for fn in (outfit, legs, belt, shoulders, bracers, gloves, shins, footwear, cape):
        fn(kit, f)
    return kit
