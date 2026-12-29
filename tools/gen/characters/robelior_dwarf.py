"""Robelior dwarf man (design sheet 17): VISUAL DRAFT of the modular kit, built on the pieces of the finished human (robelior_human.py).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/robelior_dwarf.py -- --render DIR [--sheet SHEET17.webp] [--res N] [--samples N] [--views a,b]

Only renders and prints a report: it writes NO manifest, GLB or .blend (export_robelior_kit.main/save_blend/write_spec are never called).
Mesh names follow <slot>__<option>__<Part>__<skin|hair|fixed> like the human, one mesh group per slot, so an exporter can pick them up.
Part scales: the dwarf fit in assets/characters/robelior-fit.json is only PROVISIONAL; this draft overrides it in-process with the one table
DWARF_MULT below (multiples of the human scales, printed at every run). The json is never edited; the table is a proposed fit change.
In-process settings (nothing on disk changes): R.SKIN is the dwarf skin, EK.NEUTRAL the dwarf skin tint (skin is stored as a ratio to it),
R.HAIRS gets the dwarf hair palettes, and EK.tint_of is replaced so BEARDS are stored as ratios to their own palette tint (the human code stores
beards as plain colour and multiplies them by the hair tint again, which would render dark beards). Own procedural work, deterministic.
"""
import argparse
import math
import sys
from contextlib import contextmanager
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_robelior_kit as EK  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_head as HD  # noqa: E402
import robelior_human as R  # noqa: E402
import toy_lib as T  # noqa: E402
from toy_lib import A, Block, ball, box, grid, mix, plate, sheet, step, sweep  # noqa: E402

STUD = EK.STUD
SKIN = "#c87d4c"
LEATHER, LEATHER2, LEATHER3 = "#2c2b2f", "#1e1d21", "#3d3b41"   # charcoal-black leather
GOLD, GOLD2 = "#c98a1e", "#8a5a12"
PLATE1, PLATE2, PLATE3 = "#7b8089", "#535861", "#a4a9b2"      # grey steel plate (pauldrons, bracers, shins)
STEELB, STEELB2 = "#6d727b", "#4a4e57"
SILVER = "#c9ccd2"
GLOVE_BLACK = "#242327"
# ONE named override of the dwarf part scales: multiples of the human scales (replaces "multiplesOfHuman" of the json for this draft only).
# Heights are fitted to the front view of sheet 17 in head-block widths above the soles, see SHEET_FRONT / ratio_table().
DWARF_MULT = {"Head": (1.10, 1.175, 1.027), "UpperTorso": (1.0, .87, 1.017), "LowerTorso": (1.16, 1.0, 1.017), "UpperArm": (1.10, 1.13, 1.22),
              "LowerArm": (1.30, 1.12, 1.30), "Hand": (1.45, 1.0, 1.45), "UpperLeg": (1.20, .92, 1.18), "LowerLeg": (1.20, .92, 1.18), "Foot": (1.15, .90, 1.10)}
# front view of sheet 17 in pixels of a 4x enlargement of its crop x 40..285, y 105..395: y of the landmarks, the sole line and the head block width
# (the block itself is covered by cheek plates and hair: 290 px of face are visible, the back view shows 340 px with hair; the chin is hidden by the beard and
# follows from the bare head of the exploded view: chin = .55 widths under the eyes)
SHEET_FRONT = {"sole": 1128, "head width": 300, "belt centre": 625, "chin": 360, "eyes": 195, "head top": 82, "fist bottom": 850, "pauldron top": 225, "front panel": 885}
# standing pose of the draft: arms hang close to the body (the human BASE_POSE holds them 8 degrees out)
POSE = {"LeftUpperArm": (3, -6, 0), "RightUpperArm": (3, -6, 0), "LeftLowerArm": (-14, 0, 0), "RightLowerArm": (-14, 0, 0),
        "LeftUpperLeg": (0, -4.5, 3), "RightUpperLeg": (0, -4.5, 3), "LeftFoot": (0, 4.5, 0), "RightFoot": (0, 4.5, 0)}
HEAD_DROP = .30     # studs the head (centre AND neck pivot) sits lower than the R15 neck joint puts it: a proposed fit-json field "neckDrop"
BEARD_RIG = {"Head": (1.25 * 1.07, 1.16 * 1.24, 1.2 * 1.0), "UpperTorso": (1.14 * 1.0, 1.0 * 1.30, 1.16 * 1.1), "LowerTorso": (1.12 * 1.0, 1.0 * .88, 1.16 * 1.1),
             "UpperArm": (.94 * 1.3, 1.0 * 1.15, .94 * 1.3), "LowerArm": (.94 * 1.35, .95 * 1.12, .94 * 1.35), "Hand": (.74 * 1.5, 1.7 * 1.0, .72 * 1.5),
             "UpperLeg": (1.0 * 1.20, .8 * .74, 1.02 * 1.20), "LowerLeg": (1.0 * 1.20, .74 * .74, 1.02 * 1.20), "Foot": (1.05 * 1.15, 1.5 * .90, 1.45 * 1.15)}
# ^ the rig the approved beards were designed on: human scales before a1a954d1 times the dwarf multiples of that time
BEARD_RIG_DROP = .55
JAW, CROWN_W = 1.04, .97     # width factors of the shared head (robelior_head.Form): the lower half is very mildly wider than the crown
MOUTH, EYES = {}, {}  # face option -> its mouth / eye components, filled by face()
CTX = {}   # base rig and dwarf rig, set in build(): builders that work in world studs map back to the head's base coordinates with it


def dwarf_scales():
    h = R.fit_scales("human")
    return {k: tuple(a * b for a, b in zip(h[k], DWARF_MULT[k])) for k in h}
GEM = "#3fd0d8"

FACES = ["dwarf_m_stern", "dwarf_m_grin", "dwarf_m_smirk_scar"]
PAL = {  # id -> (gaps, clumps, tips); tips are the tint of the style
    "dwarf_m_swept_chestnut": ("#2a1409", "#4f2c16", "#7a4a2a"),
    "dwarf_m_swept_red": ("#6b2410", "#9a3f1c", "#c8602a"),
    "dwarf_m_back_braid_red": ("#6a280c", "#9a431a", "#cc7230"),
    "dwarf_m_topknot": ("#2e170b", "#5c3318", "#85542e"),
    "dwarf_m_full_red": ("#6a280c", "#9a431a", "#cc7230"),
    "dwarf_m_three_braids_red": ("#6a280c", "#9a431a", "#cc7230"),
    "dwarf_m_long_grey": ("#868686", "#b5b5b5", "#d6d6d6"),
}
HAIRS = ["dwarf_m_back_braid_red", "dwarf_m_swept_chestnut", "dwarf_m_swept_red", "dwarf_m_topknot"]
BEARDS = ["dwarf_m_three_braids_red", "dwarf_m_full_red", "dwarf_m_long_grey"]
HELM = "band_helm_steel"
HELM_LIFT = .07
OUTFIT, LEGS, BELT, SHOULDERS, BRACERS, GLOVES, SHINS, FOOT = "leather_rune", "trousers_charcoal", "leather_rune", "plate_steel_gold", "steel_gold", "leather_black", "steel_gold", "boots_heavy"
MAX_TRIANGLES, HAIR_LIMIT = 19000, 12000
BEARD_HASH_HEAD = "f021c14eb35c065d"   # sha1 over vertices, colours and triangles of all beard meshes; they must not change
# Reset on purpose on 2026-12-29: the owner wants to see the mouth of a speaking dwarf (open_mouth(), mouth_beard(); before: f4179d269fc554e2).
# Reset on purpose with the shared head (before: dae19f56aaa8f25e, longer legs alone gave 156cafa9c5ee0bd7). At that time the builders were unchanged: on BEARD_RIG, without beard_fit()
# and carry(), the beards still hash to 5676839bd712f55e. beard_fit() scales them uniformly to the head width, robelior_head.carry() moves them onto the new head.


@contextmanager
def palette(**kw):
    old = {k: getattr(R, k) for k in kw}
    for k, v in kw.items():
        setattr(R, k, v)
    try:
        yield
    finally:
        for k, v in old.items():
            setattr(R, k, v)


def reuse(kit, f, fn, old, new, **pal):
    """Run a human builder with another palette and file its rows under another option id."""
    tmp = R.Kit()
    with palette(**pal):
        fn(tmp, f)
    for (slot, opt, part, kind), comps in tmp.rows.items():
        assert opt == old, (slot, opt)
        kit.put(slot, new, part, kind, comps)


# ---------------------------------------------------------------- head
def head_form(f):
    """The ONE shared head. It is built in the base frame; place() puts it on the rig, whose head is already lowered by HEAD_DROP."""
    return HD.Form(f.z0, HD.proportion(CTX["base"], CTX["rig"]), lower=JAW, upper=CROWN_W)


def head_scale():
    """World studs per form unit of the head."""
    return CTX["rig"].s["Head"][1] / CTX["base"].s["Head"][1]


# the dwarf face names on the shared features: preset names or dicts with the same keys (robelior_head.EXPRESSIONS)
EXPRESSION = {"dwarf_m_stern": "stern", "dwarf_m_grin": dict(brows=(.60, .045), open=(.225, .140)), "dwarf_m_smirk_scar": "scar"}
BROW_COL = "#5a2a14"
BEARD_RIM = -.490     # upper rim of the beard under the middle of the mouth, below the eye line (form units); the widest mouth ends at -.485
MOUTH_DROP = .03      # the mouths sit a little lower than on the other races: room for the moustache under the eyes


def talk_mouths(hd):
    """The mouths of a speaking dwarf; the low shapes sit lower still, so the moustache does not hide them."""
    return {name: drop_mouth(hd, comps, .015, {"small": .095, "round": .055, "mid": .055}.get(name, MOUTH_DROP)) for name, comps in HD.talk(hd).items()}


def drop_mouth(hd, comps, out=0.0, drop=MOUTH_DROP):
    """Lower a mouth that lies on the front and keep it on the surface; out: extra studs forward."""
    for c in comps:
        q = c.v * hd.scale
        c.v[:, 1] += (hd.y(q[:, 0], q[:, 2] - drop) - hd.y(q[:, 0], q[:, 2])) / hd.scale[1] - out
        c.v[:, 2] -= drop
    return comps


def face(kit, f, option):
    hd = head_form(f)
    hd.solid = lambda col, **k: HD.Form.solid(hd, col, **{**k, "m": min(k.get("m", 16), 36)})      # scarred skull and neck together stay under MAX_TRIANGLES
    skull, feat = HD.face(hd, SKIN, EXPRESSION[option], BROW_COL, "#b9604a")
    MOUTH[option] = HD.split_mouth(feat)[1]             # the same objects the kit bakes, for the visibility proof
    EYES[option] = feat[:4]
    drop_mouth(hd, MOUTH[option], .015 if option == "dwarf_m_grin" else 0)
    kit.put("face", option, "Head", "skin", [skull, HD.neck(hd, SKIN)])
    kit.put("face", option, "Head", "fixed", feat)


def ears(kit, f):
    kit.put("ears", "standard", "Head", "skin", HD.carry(head_form(f), [ball((s * .70, .13, f.z0 + .64), (.080, .13, .17), SKIN, 16, 12, 2.3) for s in (-1, 1)], "B"))


def hairline(az):
    """Elevation (degrees about the middle of the skull) below which the scalp stays bare: forehead, temples above the ear, down to the nape."""
    a = abs((az + 180) % 360 - 180)
    return float(np.interp(a, [0, 40, 50, 55, 60, 100, 108, 125, 150, 180], [38, 37, 34, 6, -6, -6, -12, -24, -30, -31]))


def _smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


class Scalp:
    """The OLD head block as a ray-cast surface (hair() carries the result onto the shared head): hair is laid on it by azimuth (0 front, 90 his left) and elevation, with a lift along the surface normal."""

    def __init__(self, f):
        sk = R.Skull(f, "B")
        s = sk.solid(SKIN, m=26, arc=8, flat=16, seg=7)
        self.bv = BVHTree.FromPolygons(s.v.tolist(), s.f)
        self.c = Vector((0, 0, f.z0 + .76))

    def at(self, az, el, lift=0.0):
        a, e = math.radians(az), math.radians(el)
        d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        loc, nrm, _i, _t = self.bv.ray_cast(self.c, d)
        n = A(nrm)
        if n @ A(d) < 0:
            n = -n
        return A(loc) + n * lift, n

    def shell(self, pal, lift=.035, cols=32, rows=11):
        """Closed dome from the hairline of every azimuth up to the pole, just above the skin."""
        P = np.zeros((rows, cols, 3))
        for j in range(cols):
            az = 360.0 * j / cols
            h0 = hairline(az) - 1.0
            for i in range(rows):
                P[i, j] = self.at(az, h0 + (89.5 - h0) * i / (rows - 1), lift)[0]
        return grid(P, mix(pal[0], pal[1], .25))

    def ray(self, d):
        """(surface point, normal) in direction d; the normal is blended with d, so locks bend softly round the block edges."""
        loc, nrm, _i, _t = self.bv.ray_cast(self.c, Vector(d))
        n = A(nrm)
        n = n if n @ A(d) > 0 else -n
        return A(loc), _unit(n + .8 * A(d))

    def flow(self, p0, p1, bow, w, h, col, raise_=0.0, tip=.03, tuck=False, n=9, m=12, ns=8, root=.55):
        """One rounded lock lying on the skull from p0 to p1 (azimuth, elevation), bowed sideways by bow (share of the arc) on the way.
        raise_: extra height of the middle over the crown, tip: extra height of the free end; tuck: blunt end that is pulled in and sunk to the skin instead of a tapered free tip.
        In the zone of the helm band (BAND) every lock stays low, so a band closes over it."""
        a, b = dirv(*p0), dirv(*p1)
        om = math.acos(float(np.clip(a @ b, -1, 1)))
        side = _unit(np.cross(a, b))
        pts, nn, hs = [], [], []
        for t in np.linspace(0, 1, n):
            d = (math.sin((1 - t) * om) * a + math.sin(t * om) * b) / math.sin(om)
            d = _unit(d + side * bow * om * math.sin(math.pi * t) ** 1.0)
            p, nr = self.ray(d)
            e = math.degrees(math.asin(d[2]))
            fr_ = _smooth((e - 46) / 16) + _smooth((16 - e) / 14)       # 0 in the band zone, 1 well over and under it
            hs.append(min(h, .062) + (max(h, .062) - .062) * fr_)
            pts.append(p + nr * (.050 - (.045 * t ** 6 if tuck else 0) + fr_ * (raise_ * math.sin(math.pi * t) ** .8 + tip * t ** 3)))
            nn.append(nr)
        ks = np.linspace(0, 1, n)
        hk = lambda k: np.interp(k, ks, hs)  # noqa: E731
        if tuck:
            rd = lambda k: np.sqrt(np.clip(1 - np.clip((k - .76) / .24, 0, 1) ** 2, 0, 1)) + .03  # noqa: E731  the free end is a round cap
            ww = lambda k: w * (root + (1 - root) * step(0, .45, k)) * rd(k)  # noqa: E731
            return sweep(A(pts), ww, lambda k: hk(k) * (.15 + .85 * rd(k)), A(nn), col, ns, m + 1, 2.1)
        ww = lambda k: w * (root + (1 - root) * step(0, .35, k)) * (1 - k ** 3.2) ** .8 + .012  # noqa: E731
        return sweep(A(pts), ww, lambda k: hk(k) * (.70 + .30 * step(0, .3, k)) * (1 - .75 * k ** 4), A(nn), col, ns, m, 2.1)


def dirv(az, el):
    a, e = math.radians(az), math.radians(el)
    return A([math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)])


def shade(pal, i, bright=0.0):
    """Colour along a lock: dark root, the clump colour, lighter end; neighbours differ, so the single locks read."""
    base = (pal[1], mix(pal[1], pal[2], .30), mix(pal[0], pal[1], .65), mix(pal[1], pal[2], .15))[i % 4]
    return lambda k: mix(mix(mix(pal[0], base, .45), base, step(0, .30, k)), pal[2], step(.35, 1.05, k) * (.45 + bright))


def rim(n, ph=0.0):
    """n azimuths evenly spaced along the outline of the head block (not in angle: the corners would get fewer locks)."""
    a = np.linspace(0, 360, 721)
    r = (np.abs(np.sin(np.radians(a)) / .715) ** 5 + np.abs(np.cos(np.radians(a)) / .65) ** 5) ** (-1 / 5)
    x, y = r * np.sin(np.radians(a)), -r * np.cos(np.radians(a))
    s = np.r_[0, np.cumsum(np.hypot(np.diff(x), np.diff(y)))]
    return np.interp(((np.arange(n) + ph) / n) % 1 * s[-1], s, a)


def patch(sc, out, pal, az, el, along=.16, up=.13):
    """Small flat pillow under the locks where two of them part right at the hairline."""
    p, nr = sc.ray(dirv(az, el))
    t1 = _unit(np.cross((0, 0, 1), nr))
    out.append(ball(p + nr * .035, (along, up, .05), mix(pal[0], pal[1], .5), 8, 6, 2.6, [t1, np.cross(nr, t1), nr]))


def swept(sc, out, pal, vol, seed):
    """Short hair swept from a parting over his left brow: two layers of tapered locks fan out of the parting to the whole hairline, a third short layer gives the volume."""
    out.append(sc.shell(pal))
    rng = np.random.default_rng(seed)
    for layer, n in ((0, 21), (1, 20)):
        for i, az in enumerate(rim(n, .5 * layer)):
            sg = (az + 180) % 360 - 180
            r1, r2 = rng.random(2)
            org = (24 + .18 * (sg - 24) if abs(sg - 24) < 120 else (sg + 360) % 360, 74 if abs(sg - 24) < 120 else 80)
            drop = (13 if abs(sg) < 52 else 12) - 4 * layer + 5 * r1
            bow = (.16 if sg < 24 else -.16 + .30 * float(step(70, 175, sg))) * (.8 + .5 * r2)         # the back locks all lean the same way: a whorl
            shift = (-9 if sg < 24 else 7) * (1 - step(110, 170, abs(sg)))                           # tips sweep away from the parting
            out.append(sc.flow(org, (az + shift, hairline(az) - drop), bow, .185 - .015 * layer + .035 * step(110, 150, abs(sg)), .075 + .012 * layer + .012 * r1, shade(pal, i * 3 + layer),
                               raise_=vol * (.05 + .05 * layer), tip=.030 + .012 * layer))
    for i, (sg, el, up) in enumerate(((-6, 47, 1.0), (-34, 40, 1.0), (-62, 44, .9), (-94, 40, .8), (48, 46, .8), (76, 40, .8), (-128, 42, .7), (112, 40, .7))):
        out.append(sc.flow((26 + .3 * (sg - 26) if abs(sg) < 100 else sg * .75, 71 if abs(sg) < 100 else 82), (sg, el), .22 if sg < 26 else -.22, .16, .095, shade(pal, i, .25), raise_=vol * (.12 + .07 * up), tip=.0, root=.45))
    for i, (o, e) in enumerate((((64, 72), (112, -16)), ((95, 74), (131, -36)), ((120, 78), (146, -36)), ((0, 66), (-46, 24)), ((-10, 74), (-74, -14)), ((44, 70), (60, -15)), ((-14, 78), (-92, -16)), ((90, 86), (180, -37)))):      # fillers where the fan opens (behind the ears, temples)
        out.append(sc.flow(o, e, 0.0, .29, .070, shade(pal, i + 1), raise_=.03, root=.8))
    patch(sc, out, pal, 74, 1, .30)
    patch(sc, out, pal, -157, -23, .24, .15)
    p, nr = sc.ray(dirv(24, 76))
    out.append(ball(p + nr * .05, (.24, .20, .075), pal[1], 14, 8, 2.2))


def pulled(sc, out, pal, knot, vol, n=(19, 18), skip=None, fan=.10):
    """Hair combed from the hairline to one point (the knot): blunt rounded ends at the hairline, all locks run together under the tie."""
    out.append(sc.shell(pal))
    for layer, m_ in enumerate(n):
        for i, az in enumerate(rim(m_, .5 * layer)):
            sg = (az + 180) % 360 - 180
            if skip and skip(abs(sg), layer):
                continue
            el = hairline(az) - (5.5 + 4 * step(95, 115, abs(sg))) + 2.0 * layer - (6 if 52 < abs(sg) < 80 else 0)
            org = (knot[0] + fan * (sg - 180 if sg > 0 else sg + 180), knot[1])
            out.append(sc.flow(org, (az, el), (.05 if sg > 0 else -.05) * math.sin(math.radians(abs(sg))), (.178 + .030 * step(90, 115, abs(sg))) - .012 * layer, .072 + .012 * layer, shade(pal, i * 3 + layer),
                               raise_=vol * (.03 + .035 * layer), tip=.0, tuck=True))
    for sg in (-1, 1):                                                        # temples: the hairline steps down there
        out.append(sc.flow((180 - sg * 9, knot[1]), (sg * 52, 6), 0.0, .33, .070, shade(pal, 1), raise_=.02, tuck=True))


def plait(sc, out, fixed, pal, z0):
    """A real three-strand plait on the back of the head: three bundles (two rounded locks each) follow the braid curve x = a sin(p), depth = b sin(2p), a third of a turn apart,
    over and under each other from under the helm band to the nape; a leather tie and a loose tuft close it."""
    def back(z):
        hit = sc.bv.ray_cast(Vector((0, 0, z)), Vector((0, 1, 0)))[0]
        return hit.y if hit else .30
    zt, zb, turns = z0 + 1.05, z0 + .19, 1.20
    for s in range(3):
        for q in (-1, 1):
            pts, nrm = [], []
            for t in np.linspace(0, 1, 30):
                ph = 2 * math.pi * (turns * t + s / 3)
                k = 1 - .30 * t ** 1.5
                a, b = .335 * k, .075
                x, dx = a * math.sin(ph), a * math.cos(ph) * 2 * math.pi * turns / (zt - zb)
                z = zt - (zt - zb) * t
                across = _unit((1, 0, dx))                                       # perpendicular to the strand in the plane of the plait
                p = A([x, back(z) + .150 + b * math.sin(2 * ph + .0), z]) + across * q * .078 * k
                pts.append(p)
                nrm.append(_unit((x * 1.1 + across[0] * q * .35, 1, across[2] * q * .35)))
            c0 = mix(pal[1], pal[2], (.25, .50, .05)[s] + .10 * q)
            out.append(sweep(A(pts), lambda k: .128 * (1 - .28 * k ** 1.5) * (.6 + .4 * step(0, .12, k)), lambda k: .108 * (1 - .25 * k), A(nrm), c0, 8, 33, 2.1, ends=.02))
    yb = back(zb) + .13
    out.append(ball((0, back(z0 + .8) + .05, z0 + .62), (.44, .10, .42), pal[0], 10, 8, 2.4))       # dark core behind the strands
    p, nr = sc.ray(dirv(180, 30))
    out.append(ball(p + nr * .03, (.40, .08, .16), pal[1], 10, 7, 2.4))
    a_ = np.radians(np.linspace(0, 360, 20, endpoint=False))
    fixed.append(sweep(np.stack([.185 * np.cos(a_), yb + .02 + .135 * np.sin(a_), 0 * a_ + zb + .01], 1), .055, .040, np.stack([np.cos(a_), np.sin(a_), 0 * a_], 1), "#4a2e20", 8, 20, 3.0, True))
    for i, (x, dx, ln) in enumerate(((0, 0, .34), (-.07, -.07, .29), (.07, .07, .29))):
        out.append(sweep([(x, yb + .02, zb + .06), (x + dx * .9, yb + .05 + .02 * (i == 0), zb - ln * .45), (x + dx * .3, yb + .03, zb - ln)], lambda k: .115 * (.75 + .5 * np.sin(np.pi * k) ** 1.0) * (1 - k ** 3) + .01,
                         lambda k: .10 * (1 - k ** 3) + .01, (0, 1, 0), _col((pal[1], pal[1 + (i == 0)], pal[2])), 9, 12, 2.1))


def bun(sc, out, fixed, pal, z0):
    """Topknot: a tie on the back of the crown, over it a round bun of overlapping curved locks."""
    c = A([0, .30, z0 + 1.37])
    ax = _unit((0, .30, 1))
    e1, e2 = A([1.0, 0, 0]), _unit(np.cross(ax, (1, 0, 0)))
    out.append(ball(c + ax * .30, (.27, .27, .25), pal[1], 16, 10, 2.1))
    out.append(ball(c + ax * .02, (.24, .22, .16), pal[0], 14, 8, 2.1))
    for i in range(11):
        a = 2 * math.pi * i / 11
        ds, tw = math.cos(a) * e1 + math.sin(a) * e2, math.cos(a + .55) * e1 + math.sin(a + .55) * e2
        far = math.cos(a + .55 + .35) * e1 + math.sin(a + .55 + .35) * e2
        pts = [c + ax * .05 + ds * .17, c + ax * .20 + ds * .30, c + ax * .38 + tw * .29, c + ax * .54 + far * .15, c + ax * .57 - far * .04]
        out.append(sweep(pts, lambda k: .115 * np.sin(np.pi * np.clip(.18 + .72 * k, 0, 1)) ** .7 + .01, .070, [ds, ds, _unit(tw + .5 * ax), _unit(far + 2 * ax), ax], shade(pal, i, .20), 8, 12, 2.1))
    t = np.radians(np.linspace(0, 360, 22, endpoint=False))
    ring = c + ax * .075 + .235 * (np.cos(t)[:, None] * e1 + np.sin(t)[:, None] * e2)
    fixed.append(sweep(ring, .055, .045, ring - (c + ax * .075), SILVER, 8, 22, 3.0, True))


def hair(kit, f, style):
    out, fixed = [], []                                    # out[0] is the shell; every later component is a lock or an extra
    sc, pal, z0 = Scalp(f), PAL[style], f.z0
    if style == "dwarf_m_swept_chestnut":
        swept(sc, out, pal, .75, 5)
    elif style == "dwarf_m_swept_red":
        swept(sc, out, pal, 1.15, 3)
    elif style == "dwarf_m_back_braid_red":              # combed back from the brow, all of it gathered into one thick plait (sheet back view)
        pulled(sc, out, pal, (180, 38), .55, (18, 16), lambda s, layer: layer == 1 and s > 150, .03)
        plait(sc, out, fixed, pal, z0)
        for az in (-120, 120):
            patch(sc, out, pal, az, -11, .17, .15)
    else:
        pulled(sc, out, pal, (180, 66), .9)
        bun(sc, out, fixed, pal, z0)
        for az in (-106, 106):
            patch(sc, out, pal, az, -9)
    for c in out[1:]:
        c.sharp = 75                                       # eight-sided locks shade round instead of faceted
    HD.carry(head_form(f), out + fixed, "B")
    kit.put("hairstyle", style, "Head", "hair", out)
    if fixed:
        kit.put("hairstyle", style, "Head", "fixed", fixed)


# ---------------------------------------------------------------- beard (own builder, designed in WORLD studs and mapped back to the head's base coordinates)
def _map(part, rig=None):
    base, rig = CTX["base"], rig or CTX["rig"]
    return A(base.centre[part][:]), A(rig.centre[part][:]), A([rig.s[part][0] / base.s[part][0], rig.s[part][2] / base.s[part][2], rig.s[part][1] / base.s[part][1]])


def _head_map():
    return _map("Head")


def to_base(comps, part="Head"):
    """Components made in world (rest pose) studs -> the base frame of a part, so that place() puts them back exactly where they were designed."""
    a, b, s = _map(part)
    for c in comps:
        c.v = a + (c.v - b) / s
    return comps


def drop_head(rig, by):
    """The head sits lower than the R15 neck joint: the head centre and the neck pivot move together, so head turns stay about the same point of the head."""
    for d in (rig.centre, rig.pivot):
        d["Head"] = d["Head"].copy()
        d["Head"].z -= by
    return rig


def beard_fit(comps):
    """The beards are designed on BEARD_RIG and carried to the present rig by ONE uniform scale about the chin (the look does not change), kept in front of the chest."""
    base, rig, old = CTX["base"], CTX["rig"], CTX["beard_rig"]
    zc = base.pivot["Head"].z + .07
    chin = lambda r: float(r.centre["Head"].z + (zc - base.centre["Head"].z) * r.s["Head"][1] / base.s["Head"][1])  # noqa: E731
    k = rig.s["Head"][0] / old.s["Head"][0]
    for c in comps:
        c.v = (c.v - [0, 0, chin(old)]) * k + [0, 0, chin(rig)]
    return comps


class Marks:
    """World-stud landmarks of the scaled head and torso that the beard is fitted to."""

    def __init__(self, f):
        base, rig = CTX["base"], CTX["rig"]
        self.a, self.b, self.s = _head_map()
        self.at = A(base.centre["UpperTorso"][:])
        self.bt = A(rig.centre["UpperTorso"][:])
        self.st = A([rig.s["UpperTorso"][0] / base.s["UpperTorso"][0], rig.s["UpperTorso"][2] / base.s["UpperTorso"][2], rig.s["UpperTorso"][1] / base.s["UpperTorso"][1]])
        self.f, self.sk = f, R.Skull(f, "B")
        z0 = f.z0
        W = lambda z: float(self.b[2] + (z - self.a[2]) * self.s[2])  # noqa: E731
        self.hw = .715 * float(self.s[0])
        self.zc, self.zm, self.zl, self.ze = W(z0 + .07), W(z0 + .24), W(z0 + .38), W(z0 + .70)
        self.zw = float(rig.pivot["UpperTorso"].z)         # waist joint (world)

    def yh(self, x, z):
        """World y of the head's front surface at world x, z."""
        zb = float(np.clip(self.a[2] + (z - self.b[2]) / self.s[2], self.f.z0 + .08, self.f.z0 + 1.39))
        xb = float(self.a[0] + (x - self.b[0]) / self.s[0])
        return float(self.b[1] + (float(self.sk.y(xb, zb)) - self.a[1]) * self.s[1])

    def yt(self, z, x=0.0):
        """World y of the front of the chest at world x, z (clamped to the torso block)."""
        zb = float(np.clip(self.at[2] + (z - self.bt[2]) / self.st[2], self.f.w - .10, self.f.w + 1.66))
        xb = float(self.at[0] + (x - self.bt[0]) / self.st[0])
        return float(self.bt[1] + (float(self.f.torso.y(xb, zb)) - self.at[1]) * self.st[1])


def _unit(v):
    v = np.asarray(v, float)
    return v / max(np.linalg.norm(v), 1e-9)


def _col(pal):
    return lambda k: mix(mix(pal[0], pal[1], step(-.2, .35, k)), pal[2], step(.45, 1, k))


def lock(pts, w, th, pal, nrm, n=6, m=10, tip=2.4):
    """One tapered lock of hair along pts (world studs); nrm: direction its flat side faces at the start and at the end."""
    pts = A(pts, float)
    nn = np.stack([_unit(np.asarray(nrm[0]) * (1 - u) + np.asarray(nrm[1]) * u) for u in np.linspace(0, 1, len(pts))])
    return sweep(pts, lambda k: w * (1 - k ** tip) + .012, lambda k: th * (1 - k ** 1.8) + .02, nn, _col(pal), n, m, 2.3, ends=.03)


def braid(M, pal, x, length, rb, t_ring, phase):
    """A three-strand plait down the chest: interleaved helical strands round a dark core, a silver band that wraps it and a pointed tip of loose hair below the band.
    Returns (hair components, fixed components)."""
    zs = M.zc + .12
    tt = np.linspace(0, 1, 40)
    zz = zs - tt * length

    def centre(t, z):
        yh_ = min(M.yh(x, M.zc + .30) - rb * .15, M.yt(zs, x) - rb * 1.05 - .06)
        yc_ = M.yt(z, x) - rb * 1.05 - .06
        u = step(0, .45, t)
        return np.array([x * (1 - .10 * t), yh_ + (yc_ - yh_) * u, z])
    P = np.array([centre(t, z) for t, z in zip(tt, zz)])
    rad = lambda t: rb * (1 - .22 * t)  # noqa: E731
    out, fixed = [], []
    kr = t_ring
    ia = int(kr * 39) + 2
    out.append(sweep(P[:ia + 1], lambda k: .52 * rad(k * kr) + .005, lambda k: .52 * rad(k * kr) + .005, (0, -1, 0), pal[0], 6, 12, 2.2, ends=.02))
    turns = length * kr / .92
    for s in range(3):
        pts, nrm = [], []
        for i in range(ia + 1):
            t = tt[i]
            ph = phase + 2 * math.pi * (s / 3 + turns * (i / ia))
            off = np.array([math.cos(ph), .85 * math.sin(ph), 0])
            pts.append(P[i] + off * .56 * rad(t))
            nrm.append(_unit(off))
        col = (pal[1], pal[2], "#b25a22")[s]
        out.append(sweep(np.array(pts), lambda k: .55 * rad(k * kr), lambda k: .50 * rad(k * kr), np.array(nrm), col, 6, 26, 2.3, ends=.015))
    iR = int(kr * 39)
    cR = P[iR]
    rr = rad(kr) * 1.0 + .012
    a_ = np.radians(np.linspace(0, 360, 24, endpoint=False))
    ring = np.stack([cR[0] + rr * np.cos(a_), cR[1] + rr * .88 * np.sin(a_), 0 * a_ + cR[2]], 1)
    fixed.append(sweep(ring, .070, .165, np.stack([0 * a_, 0 * a_, 0 * a_ + 1], 1), "#aeb2ba", 8, 24, 3.2, True))
    fixed.append(sweep(ring + [0, 0, .150], .050, .022, np.stack([0 * a_, 0 * a_, 0 * a_ + 1], 1), "#e6e8ec", 6, 24, 2.4, True))
    tp = [cR + [0, 0, -.05], P[min(iR + 6, 39)] + [0, 0, -.10], P[-1] + [0, .02, -.12]]
    tpath = A([cR + [0, 0, -.02], cR * .55 + P[-1] * .45 + [0, .0, -.05], P[-1] + [0, .02, .0]])
    out.append(sweep(tpath, lambda k: rr * 1.04 * (1 - k ** 2.3) + .015, lambda k: rr * .92 * (1 - k ** 2.3) + .015, (0, -1, 0), _col((pal[1], pal[2], pal[2])), 8, 14, 2.2, ends=.01))
    return out, fixed


def beard_rim(x):
    """Height of the upper beard rim against the eye line (form units): under the lower lip in the middle, climbing to the cheeks."""
    return np.minimum(BEARD_RIM + .33 * (np.abs(x) / .36) ** 3, -.10)


def open_mouth(hd, comps):
    """Press the beard down round the mouth, so every mouth of robelior_head.TALK lies free."""
    soft = .03
    for c in comps:
        q = c.v * hd.scale
        rim = hd.eye + beard_rim(q[:, 0]) - .06
        c.v[:, 2] = np.where(q[:, 2] > rim - 8 * soft, rim - soft * np.log1p(np.exp(np.clip((rim - q[:, 2]) / soft, -40, 40))), q[:, 2]) / hd.scale[2]
    return comps


def mouth_beard(hd, pal, pressed):
    """The hair round the free mouth: a roll along the rim that covers the pressed edge and the collar, locks hanging from it and the moustache above the mouth."""
    surface = tri_bvh(pressed)

    def at(x, z, ahead):
        """Point in front of the pressed beard, or of the face where there is none (form units in, base frame out)."""
        y, h = float(hd.y(x, hd.eye + max(z, -.60))), hd.eye + z
        hit = surface.ray_cast(Vector((x / hd.scale[0], -5, h / hd.scale[2])), Vector((0, 1, 0)))[0]
        return min(y, hit.y * hd.scale[1] if hit else y) - ahead, h

    def hair(pts, w, th, side, n, m, tip=2.8):
        c = lock([(x, *at(x, z, d)) for x, z, d in pts], w, th, pal, ((side * .4, -1, 0), (0, -1, 0)), n, m, tip)
        c.v = c.v / hd.scale
        return c
    out = []
    for x in np.linspace(-.25, .25, 5):
        z, ln = float(beard_rim(x)) - .08, .36 - .40 * abs(x)
        out.append(hair([(x * (1 - .25 * t), z - ln * t, .02) for t in (0, .35, .7, 1)], .085, .075, x, 6, 8))
    xs = np.linspace(-.47, .47, 15)
    face_y = [float(hd.y(x, hd.eye + max(float(beard_rim(x)), -.60))) for x in xs]
    roll = A([(x, y - .13 + .05 * (abs(x) / .47) ** 2, hd.eye + float(beard_rim(x)) - .033) for x, y in zip(xs, face_y)])
    c = sweep(roll, lambda k: .075 * np.sin(np.pi * np.clip(k, .04, .96)) ** .35, .12, (0, -1, 0), pal[1], 10, 22, 2.3, ends=.04)
    c.v = c.v / hd.scale
    out.append(c)
    for sg in (-1, 1):
        pts = A([(sg * x, float(hd.y(x, hd.eye + z)) - d, hd.eye + z) for x, z, d in ((.010, -.222, .07), (.130, -.202, .09), (.270, -.225, .09), (.370, -.310, .09), (.420, -.430, .11))])
        c = lock(pts, .066, .085, (pal[1], pal[1], pal[2]), ((0, -1, 0), (sg * .4, -1, 0)), 8, 16, 3.2)
        c.v = c.v / hd.scale
        out.append(c)
    return out


def beard(kit, f, style):
    now, CTX["rig"] = CTX["rig"], CTX["beard_rig"]          # designed on the rig the owner approved it on
    M = Marks(f)
    pal = PAL[style]
    hw = M.hw
    out, fixed = [], []
    braided = style == "dwarf_m_three_braids_red"
    grey = style == "dwarf_m_long_grey"
    lmul = 1.45 if grey else 1.0
    # volume round cheeks and jaw: overlapping pillows under the locks, so no skin or gap shows
    for sg in (-1, 1):
        x = sg * hw * .70
        out.append(ball((sg * hw * .66, M.yh(sg * hw * .66, M.zl) + .04, M.zl + .0), (hw * .38, .40, .34), pal[1], 16, 10, 2.2))
        x = sg * hw * .40
        out.append(ball((x, M.yh(x, M.zm) + .02, M.zm - .02), (hw * .36, .36, .36), pal[1], 16, 10, 2.2))
    out.append(ball((0, M.yh(0, M.zc + .30) + .08, M.zc + .02), (hw * .74, .40, .46), pal[1], 18, 10, 2.2))
    out.append(ball((0, min(M.yh(0, M.zc) + .02, M.yt(M.zc - .30) - .22), M.zc - .30), (hw * .86, .15, .70), pal[0], 18, 10, 2.2))
    # layered locks (three rows, each lower and narrower than the last), flowing down from the cheek line and curling in
    for j in range(3):
        for a_ in np.linspace(-80, 80, 10 + (j % 2)):
            if braided and j and abs(a_) < 45:              # behind mouth_beard(), saves triangles
                continue
            r_ = math.radians(a_)
            sd, cs = abs(math.sin(r_)), math.cos(r_)
            zs = M.zl - .02 + (M.ze - M.zl - .18) * sd - .16 * j * (1 - sd)
            x0 = hw * math.sin(r_) * 1.00
            y0 = M.yh(x0, zs) - .04 - .07 * j
            L = ((.50 + .60 * cs ** 1.6) * (1 - .10 * j)) * lmul * (1.0 if not braided else .55)
            ze_ = zs - L
            xe = x0 * .55
            ye = min(M.yt(ze_, xe), M.yh(xe, ze_)) - .20 - .07 * j
            pts = []
            for t in (0, .34, .68, 1):
                y = y0 + (ye - y0) * step(0, 1, t ** .9) - (.09 + .05 * j) * math.sin(math.pi * t)
                zq_ = zs - L * t
                pts.append((x0 * (1 - .45 * t ** 1.3), min(y, M.yt(zq_, x0 * (1 - .45 * t ** 1.3)) - .10) if zq_ < M.zc + .1 else y, zq_))
            n0 = _unit((x0, y0 - float(M.b[1]), 0))
            out.append(lock(pts, .25 - .02 * j, .12, (pal[0], pal[1], pal[1]), (n0, (0, -1, 0)), 6, 10))
    if braided:
        rb = hw * .34
        L0 = M.zc + .12 - (M.zw + .10)
        for x, ln, tr, ph in ((-hw * .70, L0, .70, 0.0), (0, L0, .70, 1.0), (hw * .70, L0, .70, 2.0)):
            o, fx = braid(M, pal, x, ln, rb, tr, ph)
            out += o
            fixed += fx
    CTX["rig"] = now
    beard_fit(out + fixed)
    hd = head_form(f)
    HD.carry(hd, to_base(out + fixed), "B")
    out = open_mouth(hd, out)
    out += mouth_beard(hd, pal, out)
    kit.put("beard", style, "Head", "hair", out)
    if fixed:
        kit.put("beard", style, "Head", "fixed", fixed)


def band_helm(kit, f):
    z0 = f.z0
    zc = z0 + 1.22
    blk = Block([(zc - .15, 0, .03, .86, .81, .22), (zc + .15, 0, .03, .86, .81, .22)])

    def ring(z, off, w, h, col):
        p = blk.section(z, off, 5, 3)
        c = p[:, :2].mean(0)
        nn = np.concatenate([p[:, :2] - c, np.zeros((len(p), 1))], 1)
        nn /= np.linalg.norm(nn, axis=1)[:, None]
        return sweep(p, w, h, nn, col, 8, len(p), 2.6, True)
    out = [ring(zc, 0, .15, .06, STEELB), ring(zc + .15, .02, .035, .06, GOLD), ring(zc - .15, .02, .035, .06, GOLD), ring(zc, .05, .05, .03, STEELB2)]
    out.append(ring(zc, -.11, .19, .14, "#33200f"))     # padded liner inside the band: closes the gap between the head and the wider band (seen from above, at the corners)
    yfront = float(blk.y(0, zc)) - .03
    d = lambda r: [(-r * .92, zc), (0, zc - r * 1.05), (r * .92, zc), (0, zc + r * 1.05)]  # noqa: E731
    base = plate([d(.29), d(.18)], .05, .018, GOLD, 1).move(_mv(0, yfront - .02, 0))
    boss = T.gem([(-.155, 0), (0, -.18), (.155, 0), (0, .18)], .11, GEM, .03)
    boss.v = boss.v + A([0, yfront - .06, zc])
    out += [base, boss]
    p = blk.section(zc, .06, 8, 12)                     # rivets all round the band, evenly spaced along it
    c = p[:, :2].mean(0)
    q_ = np.vstack([p, p[:1]])
    s_ = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q_[:, :2], axis=0), axis=1))]
    for i in range(18):
        x, y = (np.interp((i + .5) / 18 * s_[-1], s_, q_[:, a]) for a in (0, 1))
        if abs(x) < .26:
            continue                                    # the gem plate and the back boss sit there
        d_ = A([x, y]) - c
        d_ /= np.linalg.norm(d_)
        out.append(ball((x + d_[0] * .02, y + d_[1] * .02, zc), (.050, .050, .050), "#d39a2e", 8, 6, 2.0))
    yb = float(blk.y(0, zc, 1)) + .05                   # square gold boss at the back
    sq = lambda r: [(-r, zc - r), (r, zc - r), (r, zc + r), (-r, zc + r)]  # noqa: E731
    out += [plate([sq(.19)], .05, .02, GOLD, 1).move(_mv(0, yb, 0)), ball((0, yb + .05, zc), (.10, .05, .10), "#d39a2e", 12, 8, 2.2)]
    for sg in (-1, 1):                                  # cheek plates hang from the band in front of the ears
        out.append(box((sg * .835, -.33, zc - .37), (.050, .165, .30), .035, STEELB2))
        out.append(box((sg * .855, -.33, zc - .60), (.045, .175, .055), .025, STEELB))
        out.append(ball((sg * .885, -.33, zc - .30), (.035, .045, .045), "#d39a2e", 8, 6, 2.0))
    hd, level = head_form(f), [c.v[:, 2].copy() for c in out]
    HD.carry(hd, out, "B")
    for c, z in zip(out, level):                        # a band is rigid: it takes width and depth from the new head but stays level, a little higher so the brows show
        c.v[:, 2] = z + hd.mid - (HD.OLD_CHIN + HD.OLD_CROWN) / 2 + HELM_LIFT
    kit.put("headgear", HELM, "Head", "fixed", out)


def _mv(x, y, z):
    from mathutils import Matrix
    return Matrix.Translation((x, y, z))


# ---------------------------------------------------------------- outfit
def rune(cx, cz, k):
    """Two crossed hammers with an arrow head over and a drop under them, in the XZ plane (flat plates), gold."""
    def turned(ang, pts):
        c, s = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        return [(cx + k * (x * c - z * s), cz + k * (x * s + z * c)) for x, z in pts]
    out = []
    for q in (-1, 1):
        head = [(-.27, .40), (.27, .40), (.27, .50), (.16, .66), (-.16, .66), (-.27, .58)]
        out += [plate([turned(q * 45, [(-.075, -.62), (.075, -.62), (.075, .45), (-.075, .45)])], .032, .008, GOLD, 1), plate([turned(q * 45, [(x * q, z) for x, z in head][::q])], .038, .010, GOLD, 1),
                plate([turned(q * 45, [(-.12, -.66), (.12, -.66), (.12, -.50), (-.12, -.50)])], .036, .008, GOLD, 1)]
    out.append(plate([turned(0, [(0, .86), (.20, .60), (.07, .62), (.07, .36), (-.07, .36), (-.07, .62), (-.20, .60)])], .034, .008, GOLD, 1))
    out.append(plate([turned(0, [(0, -.84), (.13, -.62), (0, -.42), (-.13, -.62)])], .034, .008, GOLD, 1))
    return out


def frame(cx, cz, hw, hh):
    """Gold frame with a dark panel inside (flat plates in the XZ plane); the inner plate stands slightly proud of the frame ring."""
    r = lambda a, b: [(cx - a, cz - b), (cx + a, cz - b), (cx + a, cz + b), (cx - a, cz + b)]  # noqa: E731
    return [plate([r(hw, hh)], .03, .008, GOLD, 1), plate([r(hw - .06, hh - .06)], .036, .008, "#35343a", 1)]


def outfit(kit, f):
    w, hp = f.w, f.hp
    b = f.torso
    out = [b.solid(LEATHER, bevel=.05, top=.16, m=7, flat=4), b.solid(LEATHER3, w + .30, w + 1.50, .035, .035, m=6, flat=4),
           b.solid(GOLD, w + .295, w + .36, .052, .02, m=2, seg=2), b.solid(GOLD, w + 1.40, w + 1.47, .052, .02, m=2, seg=2),
           b.solid(GOLD2, w + .80, w + .84, .050, .02, m=2, seg=2)]
    for sg in (-1, 1):                                                       # vertical gold trim down the front
        out.append(box((sg * .50, float(b.y(sg * .50, w + .9)) - .06, w + .90), (.035, .03, .60), .012, GOLD))
    out += R.on(frame(0, w + .62, .42, .40), lambda x, z: b.y(x, z) - .064)             # gold framed front panel
    out += R.on(rune(0, w + 1.12, .52), lambda x, z: b.y(x, z) - .065)
    out += R.on(rune(0, w + .62, .30), lambda x, z: b.y(x, z) - .075)
    kit.put("outfit", OUTFIT, "UpperTorso", "fixed", out + to_base(back_plate(), "UpperTorso"))
    kit.lr("outfit", OUTFIT, "UpperArm", "fixed", [f.uarm.solid(LEATHER, bevel=.24, top=.12, m=5, seg=5)])
    kit.lr("outfit", OUTFIT, "LowerArm", "fixed", [f.larm.solid(LEATHER, bevel=.05, top=.24, m=4, seg=5)])
    k = Block([(hp - .56, f.xl + .045, 0, .475, .530, .18), (hp + .24, f.xl - .005, 0, .425, .480, .18)])
    kit.lr("outfit", OUTFIT, "UpperLeg", "fixed", [k.solid(LEATHER3, bevel=.03, top=.10, m=4), k.solid(GOLD, hp - .57, hp - .45, .025, .025, m=2)] + to_base(front_panels(), "LeftUpperLeg"))


def panel(xl, xr, z0, z1, y0, y1, side, t=.035, col="#35302f"):
    """Padded cloth panel between the edge lines xl(v), xr(v) (v = 0 bottom, 1 top) in world studs; side -1 front, 1 back."""
    fn = lambda u, v: np.stack([xl(v) + (xr(v) - xl(v)) * u, side * (y0 + (y1 - y0) * v) + 0 * u, z0 + (z1 - z0) * v], -1)  # noqa: E731
    return fn, sheet(fn, t, col, (0, side, 0), .03, 6, 8, -.035)


def back_plate():
    """Long leather back plate over belt and skirt: gold frame round its lower half, the crossed-hammers crest, a leather trim and a gold collar bar (sheet 17, back view). World studs."""
    zw = CTX["rig"].pivot["UpperTorso"].z
    z0, z1 = zw - .72, zw + 1.16
    hw = lambda v: .88 - .16 * v  # noqa: E731
    o, LE = (0, 1, 0), "#33292a"
    y = lambda z: .80 + .16 * np.clip((zw + .25 - z) / 1.0, 0, 1)  # noqa: E731

    def fn(u, v):
        x = (2 * u - 1) * hw(v)
        z = z0 + (z1 - z0) * v - .13 * v ** 6 * (1 - (2 * u - 1) ** 2)
        return np.stack([x, y(z) - .06 * np.abs(2 * u - 1) ** 3, z], -1)
    out = [sheet(fn, .045, LE, o, .03, 10, 12, -.08)]
    for u0, u1 in ((0, .10), (.90, 1)):
        out.append(sheet(lambda u, v, a=u0, b=u1: fn(a + (b - a) * u, .28 * v), .085, GOLD, o, .025, 2, 4, -.03))      # gold corners
        out.append(sheet(lambda u, v, a=u0, b=u1: fn(a + (b - a) * u, .27 + .73 * v), .065, "#4a3428", o, .02, 2, 8, -.03))   # leather side trim
    out.append(sheet(lambda u, v: fn(u, .075 * v), .087, GOLD, o, .025, 10, 2, -.03))
    out.append(sheet(lambda u, v: fn(u, .945 + .055 * v), .065, "#4a3428", o, .02, 10, 2, -.03))
    surf = lambda x, z: y(np.asarray(z)) + .075  # noqa: E731
    zc = zw + .38
    out += R.on(rune(0, zc, .52), surf)
    d = lambda x, z, a, b: plate([[(x, z - b), (x + a, z), (x, z + b), (x - a, z)]], .035, .01, GOLD, 1)  # noqa: E731
    out += R.on([d(0, z0 + .20, .11, .13)], surf)
    for x in (-.66, .66):
        for z in (z0 + .26, z1 - .20):
            out.append(ball((x * (1 if z < zw else .93), float(y(z)) + .035, z), (.040, .03, .040), "#d39a2e", 8, 6, 2.0))
    xs = np.linspace(-.92, .92, 9)
    out.append(sweep([(x, .70 - .10 * (abs(x) / .92) ** 4, zw + 1.33) for x in xs], .085, .075, (0, 1, .1), GOLD, 8, 18, 5, ends=.03))      # collar bar
    out.append(sweep([(x, .70 - .10 * (abs(x) / .92) ** 4, zw + 1.33) for x in xs], .022, .092, (0, 1, .1), GOLD2, 8, 18, 4, ends=.03))
    return out


def front_panels():
    """Left half of the tabard skirt: half of the gold framed middle panel (it meets its mirror image in the middle) and a side panel; both turn with the thigh."""
    zt = CTX["rig"].pivot["UpperTorso"].z - .12
    o, out = (0, -1, 0), []
    zb = zt - 1.00
    fn, g = panel(lambda v: 0 * v - .09, lambda v: .47 - .05 * v, zb, zt, .93, .80, -1)
    out.append(g)
    out.append(sheet(lambda u, v: fn(.84 + .16 * u, v), .070, GOLD, o, .022, 2, 8, -.03))
    out.append(sheet(lambda u, v: fn(u, .10 * v), .072, GOLD, o, .022, 5, 2, -.03))
    out.append(sheet(lambda u, v: fn(u, .93 + .07 * v), .070, GOLD, o, .022, 5, 2, -.03))
    yy = lambda x, z: -(.93 - .13 * (np.asarray(z) - zb) / (zt - zb)) - .045  # noqa: E731
    bars = [((-.01, .30), (.30, .62)), ((.30, .62), (.24, .70)), ((-.01, .16), (.17, .36)), ((-.01, .30), (.03, .10)), ((-.01, .80), (.15, .90)), ((.20, .18), (.30, .24)), ((.30, .24), (.31, .16))]
    for (x0, v0), (x1, v1) in bars:                                         # half of a branching rune, symmetric about the seam
        a, b = A([x0, zb + v0 * (zt - zb)]), A([x1, zb + v1 * (zt - zb)])
        n = A([-(b - a)[1], (b - a)[0]]) / np.linalg.norm(b - a) * .028
        out += R.on([plate([[tuple(a + n), tuple(b + n), tuple(b - n), tuple(a - n)]], .02, .006, GOLD, 1)], yy)
    zs = zt - .82
    fn2, g = panel(lambda v: .64 - .04 * v, lambda v: 1.20 - .14 * v, zs, zt, .86, .78, -1)
    out.append(g)
    out.append(sheet(lambda u, v: fn2(.16 * u, v), .062, GOLD, o, .022, 2, 7, -.03))
    out.append(sheet(lambda u, v: fn2(u, .15 * v), .064, GOLD, o, .022, 5, 2, -.03))
    out.append(ball((1.04, -.88, zs + .22), (.035, .03, .035), "#d39a2e", 8, 6, 2.0))
    return out


# ---------------------------------------------------------------- own armour pieces
def _inset(o, dx, dy):
    """Outline pulled in by dx, dy (absolute studs) about the middle of its bounding box."""
    xs, ys = [p[0] for p in o], [p[1] for p in o]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    hx, hy = (max(xs) - min(xs)) / 2, (max(ys) - min(ys)) / 2
    return [(cx + (p[0] - cx) * max(hx - dx, .02) / hx, cy + (p[1] - cy) * max(hy - dy, .02) / hy) for p in o]


def slab(fn, s, phi, thick, col):
    """Closed curved plate: fn(s, phi) -> outer point; it is thick studs deep along the surface normal."""
    P = A([[fn(a, b) for b in phi] for a in s], float)
    n = np.cross(np.gradient(P, axis=0), np.gradient(P, axis=1))
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-9)
    if (n[len(s) // 2, len(phi) // 2] @ A([.4, 0, 1])) < 0:
        n = -n
    m, k = P.shape[:2]
    v = np.vstack([P.reshape(-1, 3), (P - n * thick).reshape(-1, 3)])
    q = m * k
    f = [[i * k + j, i * k + j + 1, (i + 1) * k + j + 1, (i + 1) * k + j] for i in range(m - 1) for j in range(k - 1)]
    f += [[q + a for a in reversed(x)] for x in f]
    edge = [*range(k), *(i * k + k - 1 for i in range(1, m)), *((m - 1) * k + j for j in range(k - 2, -1, -1)), *(i * k for i in range(m - 2, 0, -1))]
    f += [[edge[(i + 1) % len(edge)], edge[i], q + edge[i], q + edge[(i + 1) % len(edge)]] for i in range(len(edge))]
    return T.Comp(v, f, col).outward(), n


def pauldrons(kit, f):
    """Two overlapping lames per shoulder that slope from the neck down over the arm and wrap it front and back; dark steel in broad gold frames (sheet 17). World studs."""
    z = CTX["rig"].pivot["LeftUpperArm"].z
    P0, P1 = A([1.13, 0, z + .325]), A([2.31, 0, z - .21])
    ln = np.linalg.norm(P1 - P0)
    nn = _unit((P0[2] - P1[2], 0, P1[0] - P0[0]))
    out = []
    for s0, s1, lift, col in ((.34, 1.0, 0.0, PLATE2), (0.0, .47, .05, PLATE1)):
        def fn(s, p, dl=0.0, lift=lift, s0=s0):
            c = P0 + (P1 - P0) * s + nn * ((.13 if s0 == 0 else .19) * math.sin(math.pi * min(s, 1)) + lift + dl)
            down = A([-.06, 0, -.62]) * (1 - s) + A([-.58, 0, -.50]) * s
            dep = .495 + .50 * s + .5 * lift
            sn, cs = math.sin(p), math.cos(p)
            return c + down * (1 - abs(cs) ** .85) + A([0, 1, 0]) * dep * math.copysign(abs(sn) ** .85, sn)
        ph = np.radians(np.linspace(-84, 84, 19))
        ss = np.linspace(s0, s1, 7)
        steel, _n = slab(fn, ss, ph, .07, col)
        out.append(steel)

        def path(pairs):
            p = A([fn(a, b) for a, b in pairs])
            e = 1e-3
            nr = [_unit(np.cross(fn(a + e, b) - fn(a - e, b), fn(a, b + e) - fn(a, b - e))) for a, b in pairs]
            return p, A([q if q @ _unit(x - (P0 + P1) / 2 + A([0, 0, .6])) > 0 else -q for q, x in zip(nr, p)])
        w = .085
        ds = w / ln
        for s in (s0 + ds, s1 - ds):
            p, nr = path([(s, b) for b in ph])
            out.append(sweep(p, w, .055, nr, GOLD, 8, 22, 5, ends=.02))
        for b in (ph[0] + .06, ph[-1] - .06):
            p, nr = path([(s, b) for s in np.linspace(s0, s1, 6)])
            out.append(sweep(p, w, .055, nr, GOLD, 8, 14, 5, ends=.03))
        if s0 > 0:                                                          # short gold ribs with a stud on the front and the back of the lower lame
            for b in (-.80, .80, 0.0):
                p, nr = path([(s, b) for s in np.linspace(.62, .86, 4)])
                out.append(sweep(p, .035, .055, nr, GOLD, 8, 14, 4, ends=.08))
                out.append(ball(p[0] + nr[0] * .03, (.060, .060, .060), "#d39a2e", 10, 7, 2.2))
        for s in (s0 + ds, s1 - ds):                                        # rivets on the broad frames
            for b in (-1.05, -.35, .35, 1.05):
                p, nr = path([(s, b)])
                out.append(ball(p[0] + nr[0] * .05, (.032, .032, .032), GOLD2, 8, 6, 2.0))
    kit.lr("shoulders", SHOULDERS, "UpperArm", "fixed", to_base(out, "LeftUpperArm"))


def glyphs(cx, cz, k, seed):
    """A few thin gold rune strokes (flat plates in the XZ plane) centred on cx, cz."""
    def bar(x0, z0, x1, z1, w=.028):
        d = np.array([x1 - x0, z1 - z0])
        n = np.array([-d[1], d[0]]) / max(np.linalg.norm(d), 1e-9) * w
        return [(cx + k * (x0 + n[0]), cz + k * (z0 + n[1])), (cx + k * (x1 + n[0]), cz + k * (z1 + n[1])), (cx + k * (x1 - n[0]), cz + k * (z1 - n[1])), (cx + k * (x0 - n[0]), cz + k * (z0 - n[1]))]
    sets = [[(0, -.30, 0, .30), (0, .05, .17, .24), (0, -.08, .17, -.01)], [(-.14, -.28, .14, .28), (.14, -.28, -.14, .28), (0, -.30, 0, .30)],
            [(-.15, -.30, -.15, .30), (-.15, .30, .13, .10), (.13, .10, -.15, -.08), (-.15, -.08, .13, -.28)]][seed % 3]
    return [plate([bar(*s)], .016, .006, GOLD, 1) for s in sets]


def bracer_runes(kit, f):
    x, el, wr = f.xa, f.el, f.wr
    z0, z1 = wr + .13, el - .165
    zc = (z0 + z1) / 2
    out = []
    for y in (-.235, .235):                                            # gold posts that frame the outer rune plate
        out.append(box((x + .362, y, zc), (.045, .045, (z1 - z0) / 2 + .05), .018, GOLD))
    for q in (-1, 1):
        out.append(box((x + q * .190, -.392, zc), (.040, .040, (z1 - z0) / 2 + .05), .016, GOLD))
    for g in glyphs(0, 0, .60, 0):                                     # front face
        g.move(Matrix.Translation((x, -.405, zc)))
        out.append(g)
    for i, dz in enumerate((-.22, .22)):                                # outer face (plane YZ)
        for g in glyphs(0, 0, .46, i + 1):
            g.move(Matrix.Translation((x + .372, 0, zc + dz)) @ Matrix.Rotation(math.radians(90), 4, "Z"))
            out.append(g)
    kit.lr("bracers", BRACERS, "LowerArm", "fixed", out)


def knee_plates(kit, f):
    """Broad leather strap in two rows round each leg over the boot, with a dark steel rune plate on its front (sheet 17)."""
    x, kn, an = f.xl, f.kn, f.an
    zt = an + .46 * (kn - an)
    z0, z1 = zt + .02, zt + .40
    B1, B2 = "#4a2e20", "#38221a"
    sh = Block([(z0 - .10, x, 0, .42, .435, .15), (z1 + .05, x, 0, .435, .45, .15)])
    out = [sh.solid(B1, z0, z1, .02, .03, m=2), sh.solid(B2, z0 - .06, z0 + .06, .035, .02, m=2), sh.solid(B2, z1 - .05, z1 + .01, .032, .015, m=2)]
    yf = -.48
    zc, hz = (z0 + z1) / 2 + .02, (z1 - z0) / 2 + .02
    for w, h, t, col, dy in ((.27, hz, .035, STEELB2, 0.0), (.23, hz - .035, .045, "#3a3b42", -.005)):
        g = plate([[(x + .06 - w, zc - h), (x + .06 + w, zc - h), (x + .06 + w, zc + h), (x + .06 - w, zc + h)]], t, .012, col, 1)
        out.append(g.move(Matrix.Translation((0, yf + dy, 0))))
    for i, dx in enumerate((-.07, .17)):
        for g in glyphs(x + dx, zc, .36, i + 1):
            out.append(g.move(Matrix.Translation((0, yf - .052, 0))))
    kit.lr("shins", SHINS, "LowerLeg", "fixed", out)


def boots(kit, f):
    """Tall heavy boots: a thick shaft up to about the middle of the shin with leather straps and a gold buckle, thick dark sole, gold toe cap."""
    x, kn, an, fx = f.xl, f.kn, f.an, f.fx
    zt = an + .46 * (kn - an)
    BOOT, BOOT2, SOLE = "#3a2418", "#2f1d12", "#1b110b"
    b = Block([(an - .10, x, .01, .42, .445, .16), (an + .55, x, .01, .465, .49, .17), (zt, x, .01, .49, .515, .17)])
    out = [b.solid(BOOT, bevel=.05, m=4)]
    for z0, z1 in ((zt - .22, zt - .08), (an + .30, an + .44)):
        out.append(b.solid(BOOT2, z0, z1, .035, .035, m=2))
    out.append(b.solid(GOLD, zt - .075, zt - .03, .045, .02, m=2, seg=2))
    out.append(b.solid(BOOT2, zt - .05, zt, .05, .03, m=2))
    bz = (zt - .22 + zt - .08) / 2
    buckle = plate([[(-.10, -.085), (.10, -.085), (.10, .085), (-.10, .085)], [(-.06, -.045), (.06, -.045), (.06, .045), (-.06, .045)]], .03, .012, GOLD, 1)
    out.append(buckle.move(Matrix.Translation((x, -.50, bz))))
    kit.lr("footwear", FOOT, "LowerLeg", "fixed", out)
    out = [f.sole.solid(SOLE, bevel=.03, m=2, flat=4),
           f.upper.solid(BOOT, bevel=.02, top=.15, m=4, arc=6, flat=4, seg=5),
           f.ankle.solid(BOOT, bevel=.03, m=3)]
    out += [Block([(.13, fx, -.635, .500, .275, .22), (.44, fx, -.600, .465, .24, .20)]).solid(BOOT2, bevel=.02, top=.17, m=3, arc=6, seg=5),
            Block([(.13, fx, -.635, .515, .290, .22), (.44, fx, -.600, .480, .255, .20)]).solid(GOLD2, .37, .445, .0, .02, top=.17, m=3, arc=6, seg=5),
            Block([(.13, fx, -.385, .510, .060, .04), (.46, fx, -.385, .470, .060, .04)]).solid(GOLD2, bevel=.018, top=.025, m=2, arc=2, flat=1, seg=2),
            Block([(.13, fx, -.12, .490, .090, .04), (.54, fx, -.12, .445, .090, .04)]).solid(BOOT2, bevel=.02, top=.05, m=2, arc=2, seg=2),
            Block([(.13, fx, .40, .485, .125, .10), (.36, fx, .36, .44, .11, .10)]).solid(BOOT2, bevel=.03, m=2)]
    kit.lr("footwear", FOOT, "Foot", "fixed", out)


def clothes(kit, f):
    outfit(kit, f)
    kit.put("legs", LEGS, "LowerTorso", "fixed", [f.pelvis.solid(LEATHER, bevel=.10, top=.03, m=3)])
    kit.lr("legs", LEGS, "UpperLeg", "fixed", [f.uleg.solid(LEATHER, bevel=.22, top=.10, m=5, seg=5)])
    kit.lr("legs", LEGS, "LowerLeg", "fixed", [f.lleg.solid(LEATHER, bevel=.05, top=.22, m=4, seg=5)])
    reuse(kit, f, R.belt, "leather_star", BELT, LEATHER="#3b2a1e", LEATHER2="#2a1c13", GOLD=GOLD, GOLD2=GOLD2)
    pauldrons(kit, f)
    reuse(kit, f, R.bracers, "steel_gold", BRACERS, STEEL="#45464e", STEEL2=STEELB2, STEEL3=STEELB2, GOLD=GOLD, GOLD2=GOLD2)
    for sd in ("Left", "Right"):                                                          # the sheet shows black sleeve between pauldron and bracer: no upper-arm band
        kit.rows.pop(("bracers", BRACERS, sd + "UpperArm", "fixed"))
    bracer_runes(kit, f)
    reuse(kit, f, R.gloves, "leather_dark", GLOVES, GLOVE=GLOVE_BLACK)
    knee_plates(kit, f)
    boots(kit, f)


# ---------------------------------------------------------------- assembly
def setup():
    R.SKIN = SKIN
    for k, v in PAL.items():
        R.HAIRS[k] = v
    EK.NEUTRAL = np.array(T.rgb(SKIN), float)

    def tint_of(key):
        slot, option, _p, kind = key
        if kind == "skin":
            return EK.NEUTRAL
        if kind == "hair":
            return np.array(T.rgb(PAL[option][2]))
        return None
    EK.tint_of = tint_of


def build():
    setup()
    base, rig = R.base_rig(), R.Rig(dwarf_scales())
    drop_head(rig, HEAD_DROP)                  # head sits down between the shoulders (in-process override of the rig's head offset)
    CTX["base"], CTX["rig"], CTX["beard_rig"] = base, rig, drop_head(R.Rig(BEARD_RIG), BEARD_RIG_DROP)
    f = R.Frame(base)
    kit = R.Kit()
    R.body(kit, f)
    for o in FACES:
        face(kit, f, o)
    ears(kit, f)
    for s in HAIRS:
        hair(kit, f, s)
    for s in BEARDS:
        beard(kit, f, s)
    band_helm(kit, f)
    clothes(kit, f)
    snap = {st: [type("Snap", (), dict(v=c.v.copy(), f=c.f))() for c in kit.rows[("hairstyle", st, "Head", "hair")]] for st in HAIRS}
    meshes = EK.bake_kit(kit, base, rig)
    for n, m in meshes.items():
        assert len(m["f"]) < MAX_TRIANGLES and (m["key"][0] not in ("hairstyle", "beard") or len(m["f"]) < HAIR_LIMIT), (n, len(m["f"]))
        assert len(n) <= 63, n
    return rig, meshes, kit, snap, f


# ---------------------------------------------------------------- pictures
SKINRGB = tuple(round(x * 255) for x in T.rgb(SKIN))
VIEWS = {"front": (0, 5), "side": (90, 5), "back": (180, 5), "three-quarter": (-36, 8)}


def tintrgb(opt):
    return EK.hex_rgb(T.rgb(PAL[opt][2]))


def shot_full(F, cam, tt, path, az, el, res, rig):
    height = (rig.centre["Head"].z + rig.size("Head")[1] / 2 + .6) * STUD
    lb.shot(cam, tt, path, (0, 0, height * .5), height * 3.3, az, el, 85, (res, res))


def dress(rig, meshes, names, mat):
    F = {"rig": rig, "objs": {}, "attach": {}}
    for n in names:
        m = meshes[n]
        F["objs"][n] = EK.worn_object(n, m, SKINRGB, tintrgb(m["key"][1]) if m["key"][3] == "hair" else (255, 255, 255), mat)
        F["attach"][n] = m["key"][2]
    return F


def render(rig, meshes, out, views, res, samples):
    out.mkdir(parents=True, exist_ok=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    mk = lambda *keys: [n for n, m in meshes.items() if (m["key"][0], m["key"][1]) in keys]  # noqa: E731
    body = sorted(n for n, m in meshes.items() if m["key"][0] == "body")
    worn = mk(("outfit", OUTFIT), ("legs", LEGS), ("belt", BELT), ("shoulders", SHOULDERS), ("bracers", BRACERS), ("gloves", GLOVES), ("shins", SHINS), ("footwear", FOOT))
    ears = mk(("ears", "standard"))
    want = set(views)
    hz = rig.centre["Head"].z * STUD

    def go(label, names, az, el=5, mode="full", pose=None):
        if "all" not in want and label not in want:
            return
        F = dress(rig, meshes, names, mat)
        lb.pose_worn(F, pose or dict(POSE))
        if mode == "full":
            shot_full(F, cam, tt, out / f"{label}.png", az, el, res, rig)
            if label.startswith("dwarf-") and "braids" not in label:        # silhouette pass: backdrop hidden, transparent film, alpha is the mask
                sc, bd = bpy.context.scene, bpy.data.objects["Backdrop"]
                old = (sc.cycles.samples, sc.cycles.use_denoising)
                sc.render.film_transparent, bd.hide_render, sc.cycles.samples, sc.cycles.use_denoising = True, True, 4, False
                sc.render.image_settings.color_mode = "RGBA"
                shot_full(F, cam, tt, out / f"mask-{label[6:]}.png", az, el, res, rig)
                sc.render.film_transparent, bd.hide_render, (sc.cycles.samples, sc.cycles.use_denoising) = False, False, old
        elif mode == "head":
            EK.shot_figure(F, cam, tt, out / f"{label}.png", az, el, res, rig, True)
        else:
            lb.shot(cam, tt, out / f"{label}.png", (0, 0, hz - .22), 2.75, az, 3, 85, (res, res))
        EK.clear(F)
    main = body + worn + ears + mk(("face", "dwarf_m_stern")) + mk(("hairstyle", "dwarf_m_back_braid_red")) + mk(("beard", "dwarf_m_three_braids_red")) + mk(("headgear", HELM))
    for v, (az, el) in VIEWS.items():
        go(f"dwarf-{v}", main, az, el)
    for v, (az, el) in VIEWS.items():
        go(f"dwarf-braids-grey-{v}", body + worn + ears + mk(("face", "dwarf_m_grin")) + mk(("hairstyle", "dwarf_m_topknot")) + mk(("beard", "dwarf_m_long_grey")), az, el)
    for fc in FACES:
        go(f"face-{fc}", body + mk(("face", fc)) + ears, 0, mode="head")
        go(f"face-{fc}-34", body + mk(("face", fc)) + ears, -32, mode="head")
    for hs in HAIRS:
        for az, tag in ((0, "front"), (-30, "34"), (180, "back")):
            go(f"hair-{hs}-{tag}", body + mk(("face", "dwarf_m_stern")) + ears + mk(("hairstyle", hs)), az, mode="head")
    for bd in BEARDS:
        for az, tag in ((0, "front"), (-28, "34"), (90, "side")):
            go(f"beard-{bd}-{tag}", body + mk(("face", "dwarf_m_grin")) + ears + mk(("beard", bd)) + mk(("hairstyle", "dwarf_m_swept_chestnut")), az, mode="bust")
    go("helm-front", body + mk(("face", "dwarf_m_stern")) + ears + mk(("headgear", HELM)) + mk(("hairstyle", "dwarf_m_swept_chestnut")), 0, mode="head")
    go("helm-34", body + mk(("face", "dwarf_m_stern")) + ears + mk(("headgear", HELM)) + mk(("hairstyle", "dwarf_m_swept_chestnut")), -32, mode="head")


def report(rig, meshes):
    """Proportions of the dwarf in world studs at rest, printed beside the sheet numbers (see the compare script)."""
    def ext(pred, axis):
        v = [m["v"][:, axis] for m in meshes.values() if pred(m["key"])]
        return float(min(x.min() for x in v)), float(max(x.max() for x in v))
    zmin, _ = ext(lambda k: k[0] == "footwear", 2)
    _, ztop = ext(lambda k: k[0] == "headgear", 2)
    H_ = ztop - zmin
    hd, k = head_form(R.Frame(CTX["base"])), head_scale()
    head_h, head_w, head_d = 2 * hd.half * k, 2 * hd.w * k, 2 * hd.d * k
    sx = ext(lambda k: k[0] == "shoulders", 0)
    fist = ext(lambda k: k[0] == "gloves", 2)
    fw = ext(lambda k: k[0] == "gloves" and k[2] == "RightHand", 0)
    boot = ext(lambda k: k[0] == "footwear" and k[2].endswith("LowerLeg"), 2)
    bz = ext(lambda k: k[0] == "belt", 2)
    paz = ext(lambda k: k[0] == "shoulders", 2)
    print(f"PROPORTIONS (studs, total height incl. helm band {H_:.2f}):")
    print(f"  head skull H {head_h:.2f} W {head_w:.2f} D {head_d:.2f}  W/H {head_w / head_h:.2f}  head share of height {head_h / H_:.3f}")
    print(f"  shoulder (pauldron tip to tip) {sx[1] - sx[0]:.2f} = {(sx[1] - sx[0]) / H_:.3f} of height; pauldron top at {(paz[1] - zmin) / H_:.3f}")
    print(f"  fist height {fist[1] - fist[0]:.2f} = {(fist[1] - fist[0]) / H_:.3f}; fist width {fw[1] - fw[0]:.2f}; belt z {(bz[0] - zmin) / H_:.3f}-{(bz[1] - zmin) / H_:.3f}; boot top {(boot[1] - zmin) / H_:.3f}")


def ratio_table(rig, meshes, tol=.07):
    """Heights over the soles in head-block widths, sheet 17 (front view, SHEET_FRONT pixels) against the figure at rest; belt and chin must agree within tol."""
    z = lambda slot, i, part="": [m["v"][:, 2].min() if i == 0 else m["v"][:, 2].max() for m in meshes.values() if m["key"][0] == slot and part in m["key"][2]]  # noqa: E731
    f, base = R.Frame(CTX["base"]), CTX["base"]
    zh = lambda b: float(rig.centre["Head"].z + (b - base.centre["Head"].z) * rig.s["Head"][1] / base.s["Head"][1])  # noqa: E731
    sole, width = min(z("footwear", 0)), 2 * HD.FORM["halfWidth"] * head_scale()
    own = {"belt centre": (min(z("belt", 0)) + max(z("belt", 1))) / 2, "chin": zh(f.z0 + HD.CHIN), "eyes": zh(f.z0 + HD.EYE), "head top": zh(f.z0 + HD.CROWN), "fist bottom": min(z("gloves", 0)),
           "pauldron top": max(z("shoulders", 1)), "front panel": min(m["v"][:, 2].min() for m in meshes.values() if m["key"][0] == "outfit" and "UpperLeg" in m["key"][2])}
    print(f"RATIOS in head-block widths over the soles (sheet: {SHEET_FRONT['head width']} px, figure: {width:.3f} studs):")
    off = {}
    for k, h in own.items():
        px = SHEET_FRONT["sole"] - SHEET_FRONT[k]
        a, b = px / SHEET_FRONT["head width"], (h - sole) / width
        off[k] = b / a - 1
        print(f"  {k:13s} sheet {px:4d} px = {a:.2f}   figure {h - sole:.3f} studs = {b:.2f}   {off[k]:+.1%}")
    assert max(abs(off[k]) for k in ("belt centre", "chin")) <= tol, off


def pose_check(rig, meshes, hs="dwarf_m_back_braid_red", limit=.08):
    """Clashes per pose with the export_robelior_kit POSES: pauldron vs head parts, pauldron vs beard, beard vs torso/arm armour; depth_inside in studs."""
    mat = lb.material()
    key = lambda n: meshes[n]["key"]  # noqa: E731
    sel = lambda *slots: [n for n in meshes if key(n)[0] in slots and (key(n)[1] in (OUTFIT, LEGS, BELT, SHOULDERS, BRACERS, GLOVES, SHINS, FOOT, "base", "standard", "dwarf_m_stern", hs, "dwarf_m_three_braids_red", HELM))]  # noqa: E731
    names = sel("body", "outfit", "legs", "belt", "shoulders", "bracers", "gloves", "shins", "footwear", "ears", "face", "hairstyle", "beard", "headgear")
    F = dress(rig, meshes, names, mat)
    head = [n for n in names if key(n)[2] == "Head" and key(n)[0] != "beard"]
    beard = [n for n in names if key(n)[0] == "beard"]
    paul = [n for n in names if key(n)[0] == "shoulders"]
    torso = [n for n in names if key(n)[0] in ("outfit", "belt", "bracers", "gloves", "body") and key(n)[2] in ("UpperTorso", "LowerTorso", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand")]
    sets = {"pauldron~head/hair/helm": (paul, head), "pauldron~beard": (paul, beard), "beard~torso/arms": (beard, torso)}
    bad, head_worst = [], 0.0
    for pose, pd in EK.POSES.items():
        lb.pose_worn(F, {**POSE, **pd})
        row = []
        for label, (A_, B_) in sets.items():
            bv = [EK.bvh_of(F["objs"][b]) for b in B_]
            deepest = 0.0
            for a in A_:
                for p in EK.world_points(F["objs"][a])[::2]:
                    deepest = max(deepest, max((EK.depth_inside(b, p) for b in bv), default=-1))
            row.append(f"{label} {deepest:.3f}")
            if label.startswith("pauldron~head"):
                head_worst = max(head_worst, deepest)
            if deepest > limit and label != "beard~torso/arms":
                bad.append((pose, label, deepest))
            if deepest > limit and label == "beard~torso/arms":
                bad.append((pose, label, deepest))
        print(f"POSE [{hs}] {pose}: " + "; ".join(row), "(limit 0.08 studs)")
    lb.pose_worn(F, dict(POSE))
    for n in beard:
        o = F["objs"][n]
        pts = EK.world_points(o)
        sk = [EK.bvh_of(F["objs"][h]) for h in head if key(h)[0] == "face" and key(h)[3] == "skin"]
        dd = np.array([max(EK.depth_inside(s_, p) for s_ in sk) for p in pts[::3]])
        print(f"BEARD attach {n}: {int((dd > 0).sum())} of {len(dd)} sampled vertices inside the skull, deepest {dd.max():.3f}, nearest outside {dd[dd <= 0].max() if (dd <= 0).any() else 0:.3f}; lowest z {pts[:, 2].min() / STUD:.3f}")
    bz = np.concatenate([EK.world_points(F["objs"][n])[:, 2] for n in names if key(n)[0] == "belt"]) / STUD
    print(f"BELT (same frame as the beard, studs above the sole): z {bz.min():.3f} .. {bz.max():.3f}")
    EK.clear(F)
    print(f"POSE FAILURES over limit [{hs}] (pauldron~beard and beard~torso are the old beard/cape overruns, not asserted):", bad or "none")
    return head_worst


# ---------------------------------------------------------------- proofs (hair gap + coverage, enclosed background, mouth visibility, beard hash)
def beard_hash(meshes):
    """One hash over vertices, colours and triangles of ALL beard meshes (hair and fixed rows): it must not change when face or hair change."""
    import hashlib
    h = hashlib.sha1()
    for n in sorted(n for n, m in meshes.items() if m["key"][0] == "beard"):
        m = meshes[n]
        h.update(n.encode())
        h.update(np.ascontiguousarray(m["v"], np.float64).tobytes())
        h.update(np.ascontiguousarray(m["c"], np.float64).tobytes())
        h.update(np.ascontiguousarray(m["f"], np.int64).tobytes())
    return h.hexdigest()[:16]


def tri_bvh(comps):
    V, F, off = [], [], 0
    for c in comps:
        V += [tuple(p) for p in c.v]
        F += [(off + q[0], off + q[i], off + q[i + 1]) for q in c.f for i in range(1, len(q) - 1)]
        off += len(c.v)
    return BVHTree.FromPolygons(V, F)


def _inside(bv, p):
    """Crossing parity of a skew ray: True when p lies inside a closed component."""
    d, o, n = Vector((.3217, .1789, .9296)).normalized(), Vector(p), 0
    while n < 60:
        loc = bv.ray_cast(o, d)[0]
        if loc is None:
            break
        n += 1
        o = loc + d * 1e-5
    return n % 2 == 1


def gap_proof(comps, tol=.02):
    """Graph over the components (edge: surfaces overlap, one lies inside the other, or the gap is <= tol studs); breadth first search from comps[0] (the shell).
    Returns (indices not reached, worst bridge gap along the cheapest tree, number of components)."""
    n = len(comps)
    bv = [tri_bvh([c]) for c in comps]
    lo = np.array([c.v.min(0) for c in comps]) - tol
    hi = np.array([c.v.max(0) for c in comps]) + tol
    D = np.full((n, n), np.inf)
    for i in range(n):
        for j in range(i + 1, n):
            if (lo[i] > hi[j]).any() or (lo[j] > hi[i]).any():
                continue
            if bv[i].overlap(bv[j]):
                d = 0.0
            else:
                d = min(min(bv[i].find_nearest(Vector(p))[3] for p in comps[j].v), min(bv[j].find_nearest(Vector(p))[3] for p in comps[i].v))
                if d > tol and (_inside(bv[i], comps[j].v[0]) or _inside(bv[j], comps[i].v[0])):
                    d = 0.0
            D[i, j] = D[j, i] = d
    seen, todo = {0}, [0]
    while todo:
        a = todo.pop()
        for b in range(n):
            if b not in seen and D[a, b] <= tol:
                seen.add(b)
                todo.append(b)
    lost = [i for i in range(n) if i not in seen]
    near = max((float(np.min(D[i][list(seen)])) for i in lost), default=0.0)
    return lost, near, n


def skull_samples(f, stp=.03):
    sc = head_form(f).solid(SKIN)
    V, cen = sc.v, sc.v.mean(0)
    P, N = [], []
    for q in sc.f:
        for i in range(1, len(q) - 1):
            p0, p1, p2 = V[q[0]], V[q[i]], V[q[i + 1]]
            nn = np.cross(p1 - p0, p2 - p0)
            ar = np.linalg.norm(nn)
            if ar < 1e-12:
                continue
            nn = nn / ar
            if nn.dot((p0 + p1 + p2) / 3 - cen) < 0:
                nn = -nn
            k = max(1, math.ceil(max(np.linalg.norm(p1 - p0), np.linalg.norm(p2 - p1), np.linalg.norm(p0 - p2)) / stp))
            ii, jj = np.meshgrid(np.arange(k + 1), np.arange(k + 1))
            s = (ii + jj) <= k
            u, v = ii[s] / k, jj[s] / k
            P.append(p0 + np.outer(u, p1 - p0) + np.outer(v, p2 - p0))
            N.append(np.tile(nn, (len(u), 1)))
    return np.vstack(P), np.vstack(N)


def coverage_proof(f, base_comps):
    """Skull samples above the hairline (+4 degrees): the outward ray must hit a lock (not only the shell). Base head frame, before placing.
    The hairline is defined on the old block, so every sample is taken back along its ray (the inverse of robelior_head.carry) before it is classified."""
    P, N = skull_samples(f)
    hd, c = head_form(f), HD.HEAD["corner"]["B"]
    old_mid, old_half = (HD.OLD_CHIN + HD.OLD_CROWN) / 2, (HD.OLD_CROWN - HD.OLD_CHIN) / 2
    ray = (P - [0, 0, f.z0 + hd.mid]) / [1, 1, hd.half / old_half]
    ray[:, 0] /= hd.widen(P[:, 2] - f.z0)
    Q = ray * HD._reach(ray, w=HD.HEAD["halfWidth"], d=HD.OLD_HALF_DEPTH, half=old_half, radius=c["radius"], edge=c["bevel"])[:, None]
    az = np.degrees(np.arctan2(Q[:, 0], -Q[:, 1]))
    el = np.degrees(np.arctan2(Q[:, 2] + old_mid - .76, np.hypot(Q[:, 0], Q[:, 1])))
    keep = el >= np.array([hairline(a) for a in az]) + 4.0
    locks = tri_bvh(base_comps[1:])
    miss = [i for i in np.where(keep)[0] if locks.ray_cast(Vector(P[i] + N[i] * 1e-3), Vector(N[i]), 1.0)[0] is None]
    return len(P), int(keep.sum()), P[miss], az[miss], el[miss]


def mouth_proof(kit):
    """Front and +-30 degree rays from outside onto every mouth vertex: visible when no other face geometry stands in front of it (tolerance .05). Returns {option: [fractions]}."""
    out = {}
    for opt in FACES:
        rows = kit.rows[("face", opt, "Head", "skin")] + kit.rows[("face", opt, "Head", "fixed")]
        ids = {id(c) for c in MOUTH[opt]}
        bo = tri_bvh([c for c in rows if id(c) not in ids])
        pts = np.vstack([c.v for c in MOUTH[opt]])
        fr = []
        for az in (0, -30, 30):
            a = math.radians(az)
            toward = Vector((math.sin(a), -math.cos(a), 0))
            vis = 0
            for p in pts:
                hit = bo.ray_cast(Vector(p) + toward * 5, -toward)
                vis += hit[0] is None or hit[3] >= 5 - .05
            fr.append(vis / len(pts))
        out[opt] = fr
    return out


def eye_beard_proof(kit):
    """Share of the eye vertices (glints included) that a front ray reaches past each beard: the eyes must stay clear above the beard."""
    res = {}
    for st in BEARDS:
        bv = tri_bvh(kit.rows[("beard", st, "Head", "hair")])
        pts = np.vstack([c.v for o in FACES for c in EYES[o]])
        hits = [bv.ray_cast(Vector(p) + Vector((0, -5, 0)), Vector((0, 1, 0))) for p in pts]
        res[st] = sum(h[0] is None or h[3] >= 5 - .001 for h in hits) / len(pts)
    return res


def mouth_beard_proof(f, kit):
    """Per beard the share of the front area of every talk mouth (robelior_head.TALK) that a front ray reaches past the beard: a speaking dwarf must
    show his mouth. The kit rows are already placed on the rig by the bake, so the mouths are placed as well."""
    res, spots = {}, {}
    grid = [((a + 1 / 3) / 6, (b + 1 / 3) / 6) for a in range(6) for b in range(6 - a)]
    for name, comps in talk_mouths(head_form(f)).items():
        spots[name] = []
        for c in R.place(comps, "Head", CTX["base"], CTX["rig"]):
            for q in c.f:
                for k in range(1, len(q) - 1):
                    a, b, d = c.v[q[0]], c.v[q[k]], c.v[q[k + 1]]
                    n = np.cross(b - a, d - a)
                    if n[1] < -.5 * np.linalg.norm(n):                       # looks to the front
                        spots[name] += [(a + (b - a) * u + (d - a) * v, -n[1]) for u, v in grid]
    for st in BEARDS:
        bv = tri_bvh(kit.rows[("beard", st, "Head", "hair")])
        res[st] = {}
        for name, pts in spots.items():
            free = 0.0
            for p, area in pts:
                hit = bv.ray_cast(Vector(p) + Vector((0, -5, 0)), Vector((0, 1, 0)))
                free += area * (hit[0] is None or hit[3] >= 5 - .001)
            res[st][name] = float(free / sum(area for _, area in pts))
    return res


def load_rgba(path):
    im = bpy.data.images.load(str(path))
    return np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)[::-1].copy()


def save_rgb(arr, path):
    a = np.clip(arr, 0, 1)[::-1]
    im = bpy.data.images.new(Path(path).stem, a.shape[1], a.shape[0])
    rgba = np.ones((a.shape[0], a.shape[1], 4), np.float32)
    rgba[..., :3] = a[..., :3]
    im.pixels.foreach_set(rgba.reshape(-1))
    im.filepath_raw, im.file_format = str(path), "PNG"
    im.save()


def fit_sq(img, S, fill=.15):
    h, w = img.shape[:2]
    k = S / max(h, w)
    nh, nw = max(1, round(h * k)), max(1, round(w * k))
    r = img[np.linspace(0, h - 1, nh).astype(int)][:, np.linspace(0, w - 1, nw).astype(int)][..., :3]
    o = np.zeros((S, S, 3), np.float32) + fill
    o[(S - nh) // 2:(S - nh) // 2 + nh, (S - nw) // 2:(S - nw) // 2 + nw] = r
    return o


def enclosed_pixels(bg):
    ys, xs = np.where(~bg)
    if not len(ys):
        return 0, None
    y0, y1, x0, x1 = max(ys.min() - 2, 0), min(ys.max() + 3, bg.shape[0]), max(xs.min() - 2, 0), min(xs.max() + 3, bg.shape[1])
    b = bg[y0:y1, x0:x1]
    reach = np.zeros_like(b)
    reach[0, :], reach[-1, :], reach[:, 0], reach[:, -1] = b[0, :], b[-1, :], b[:, 0], b[:, -1]
    while True:
        n = reach.copy()
        n[1:] |= reach[:-1]
        n[:-1] |= reach[1:]
        n[:, 1:] |= reach[:, :-1]
        n[:, :-1] |= reach[:, 1:]
        n &= b
        if (n == reach).all():
            break
        reach = n
    enc = b & ~reach
    if not enc.any():
        return 0, None
    ey, ex = np.where(enc)
    return int(enc.sum()), (int(ex.min() + x0), int(ex.max() + x0), int(ey.min() + y0), int(ey.max() + y0))


PROOF_VIEWS = {"front": (0, 5), "left": (90, 5), "right": (-90, 5), "back": (180, 5), "top": (0, 80), "q34": (-25, 5)}


def render_proof(rig, meshes, out, res, samples):
    """PROOF-A: enclosed background pixels in the alpha mask of 6 views, bare and under the band helm, for every hairstyle; contact.png; faces.png."""
    out.mkdir(parents=True, exist_ok=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    sc, backdrop = bpy.context.scene, bpy.data.objects["Backdrop"]
    mk = lambda *keys: [n for n, m in meshes.items() if (m["key"][0], m["key"][1]) in keys]  # noqa: E731
    body = sorted(n for n, m in meshes.items() if m["key"][0] == "body")
    ears = mk(("ears", "standard"))
    rows, total = [], 0
    for helm in (False, True):
        for hs in HAIRS:
            F = dress(rig, meshes, body + mk(("face", "dwarf_m_stern")) + ears + mk(("hairstyle", hs)) + (mk(("headgear", HELM)) if helm else []), mat)
            lb.pose_worn(F, dict(POSE))
            cells, bad = [], []
            for v, (az, el) in PROOF_VIEWS.items():
                p = out / f"hp-{hs}-{'helm' if helm else 'bare'}-{v}.png"
                shoot = (lambda pth: lb.shot(cam, tt, pth, (0, 0, rig.centre["Head"].z * STUD + .02), 1.55, az, el, 85, (res, res))) if el > 40 else (lambda pth: EK.shot_figure(F, cam, tt, pth, az, el, res, rig, True))  # noqa: E731
                shoot(p)
                old = (sc.cycles.samples, sc.cycles.use_denoising)
                backdrop.hide_render, sc.render.film_transparent, sc.cycles.samples, sc.cycles.use_denoising = True, True, 8, False
                sc.render.image_settings.color_mode = "RGBA"
                shoot(out / "hp-mask.png")
                backdrop.hide_render, sc.render.film_transparent, (sc.cycles.samples, sc.cycles.use_denoising) = False, False, old
                bgm = load_rgba(out / "hp-mask.png")[..., 3] < .5
                bgm[int(res * .625):] = True          # only the head zone counts; under the chin the body is in the picture
                n, bb = enclosed_pixels(bgm)
                total += n
                if n:
                    bad.append(f"{v}: {n} px bbox {bb}")
                cells.append(fit_sq(load_rgba(p), 300))
            print(f"PROOF-A {hs} {'with band helm' if helm else 'no headgear'}: enclosed background pixels " + ("0 in 6 views" if not bad else "; ".join(bad)))
            rows.append(np.concatenate(cells, 1))
            EK.clear(F)
    save_rgb(np.concatenate(rows, 0), out / "contact.png")
    print(f"PROOF-A total enclosed background pixels {total}")
    if "MOUTH" in globals():
        rows = []
        for fc in FACES:
            cells = []
            for beard in (None, "dwarf_m_full_red"):
                for az in (0, -32):
                    F = dress(rig, meshes, body + mk(("face", fc)) + ears + (mk(("beard", beard)) if beard else []), mat)
                    lb.pose_worn(F, dict(POSE))
                    p = out / "face-tmp.png"
                    EK.shot_figure(F, cam, tt, p, az, 3, res, rig, True)
                    cells.append(fit_sq(load_rgba(p), 400))
                    EK.clear(F)
            rows.append(np.concatenate(cells, 1))
        save_rgb(np.concatenate(rows, 0), out / "faces.png")
    return total


def run_proofs(f, kit, snap, meshes, strict=True, label=""):
    """Prints and (strict) asserts: beard hash is printed by the caller; here gap, coverage, mouth, eyes~beard."""
    bad = 0
    for st in HAIRS:
        lost, near, n = gap_proof(kit.rows[("hairstyle", st, "Head", "hair")])
        tot, kept, miss, maz, mel = coverage_proof(f, snap[st])
        print(f"PROOF-GAP {label}{st}: components {n}, not connected to the shell within .02: {len(lost)} {lost[:12]} (nearest gap of those {near:.3f}); "
              f"PROOF-B skull samples {tot}, above hairline {kept}, uncovered {len(miss)}"
              + (f" az {maz.min():.0f}..{maz.max():.0f} el {mel.min():.0f}..{mel.max():.0f}" if len(miss) else "")
              + f"; hair triangles {sum(len(m['f']) for m in meshes.values() if m['key'][:2] == ('hairstyle', st) and m['key'][3] == 'hair')}")
        bad += len(lost) + len(miss)
    if "MOUTH" in globals():
        for opt, fr in mouth_proof(kit).items():
            print(f"PROOF-MOUTH {opt}: visible mouth vertices front {fr[0]:.2f}, 3/4 left {fr[1]:.2f}, 3/4 right {fr[2]:.2f}")
            if strict:
                assert fr[0] >= .95 and min(fr) >= .90, (opt, fr)
        eb = eye_beard_proof(kit)
        print("PROOF-EYES~BEARD share of eye vertices visible from the front above a beard:", {k: round(v, 3) for k, v in eb.items()})
        if strict:
            assert min(eb.values()) >= .98, eb
        mb = mouth_beard_proof(f, kit)
        print("PROOF-MOUTH~BEARD share of the talk mouths visible from the front past a beard:", {k: {n: round(x, 2) for n, x in v.items()} for k, v in mb.items()})
        if strict:
            assert min(min(v.values()) for v in mb.values()) >= .60, mb
    if strict:
        assert bad == 0, bad
    return bad


def compose(out, sheet, res):
    """Sheet crop (front, side, back) on top, own front, side, back below -> zwerg-vergleich.png."""
    img = bpy.data.images.load(str(sheet))
    w, h = img.size
    px = np.array(img.pixels[:], np.float32).reshape(h, w, 4)[::-1]
    s = w / 1536
    box_ = lambda x0, x1, y0, y1: px[int(y0 * s):int(y1 * s), int(x0 * s):int(x1 * s), :3]  # noqa: E731
    crops = [box_(5, 285, 105, 395), box_(495, 645, 105, 395), box_(650, 880, 105, 395)]
    mine = []
    for v in ("front", "side", "back"):
        im = bpy.data.images.load(str(out / f"dwarf-{v}.png"))
        mk_ = bpy.data.images.load(str(out / f"mask-{v}.png"))
        al = np.array(mk_.pixels[:], np.float32).reshape(mk_.size[1], mk_.size[0], 4)[::-1, :, 3] > .5
        ys, xs = np.where(al)
        pad = 14
        sl = (slice(max(ys.min() - pad, 0), ys.max() + pad), slice(max(xs.min() - pad, 0), xs.max() + pad))
        mine.append(np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)[::-1, :, :3][sl])
    rows, th = [], 700
    for group in (crops, mine):
        parts = []
        for a in group:
            ww = int(a.shape[1] * th / a.shape[0])
            parts.append(a[np.linspace(0, a.shape[0] - 1, th).astype(int)][:, np.linspace(0, a.shape[1] - 1, ww).astype(int)])
        rows.append(np.concatenate(parts, 1))
    wmax = max(r.shape[1] for r in rows)
    rows = [np.pad(r, ((0, 0), (0, wmax - r.shape[1]), (0, 0)), constant_values=.18) for r in rows]
    full = np.concatenate(rows, 0)[::-1]
    im = bpy.data.images.new("cmp", full.shape[1], full.shape[0])
    rgba = np.ones((full.shape[0], full.shape[1], 4), np.float32)
    rgba[..., :3] = full
    im.pixels.foreach_set(rgba.reshape(-1))
    im.filepath_raw = str(out / "zwerg-vergleich.png")
    im.file_format = "PNG"
    im.save()


def main():
    ap = argparse.ArgumentParser(prog="robelior_dwarf.py")
    ap.add_argument("--render")
    ap.add_argument("--views", default="all")
    ap.add_argument("--sheet")
    ap.add_argument("--posecheck", action="store_true")
    ap.add_argument("--proof", help="render the enclosed-background proof (6 views, bare and helm, all hairstyles), contact.png and faces.png into DIR")
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rig, meshes, kit, snap, f = build()
    bh = beard_hash(meshes)
    print("BEARD HASH (all beard meshes, hair and fixed):", bh, "baseline", BEARD_HASH_HEAD)
    assert bh == BEARD_HASH_HEAD, "the beard meshes changed"
    run_proofs(f, kit, snap, meshes)
    print("DWARF_MULT (multiples of the human scales, proposed fit change):", DWARF_MULT)
    print("DWARF scales (absolute, w/h/d):", {k: tuple(round(x, 3) for x in v) for k, v in dwarf_scales().items()})
    tri = sum(len(m["f"]) for m in meshes.values())
    worst = max(meshes, key=lambda n: len(meshes[n]["f"]))
    print(f"DWARF: {len(meshes)} meshes, {tri} triangles, max {len(meshes[worst]['f'])} ({worst}); height {rig.centre['Head'].z + rig.size('Head')[1] / 2:.3f} studs")
    for slot in ("hairstyle", "beard", "headgear", "face"):
        print(slot, {f"{m['key'][1]}/{m['key'][3]}": len(m["f"]) for m in meshes.values() if m["key"][0] == slot})
    report(rig, meshes)
    ratio_table(rig, meshes)
    print(f"HEAD: centre z {rig.centre['Head'].z:.3f}, neck pivot z {rig.pivot['Head'].z:.3f}, both {HEAD_DROP} studs under the R15 neck joint (proposed fit-json field neckDrop)")
    if a.posecheck:
        worst = {hs: pose_check(rig, meshes, hs) for hs in HAIRS}
        print("POSE hair/face/helm worst per hairstyle:", {k: round(v, 3) for k, v in worst.items()})
        assert max(worst.values()) <= .08, worst
    if a.proof:
        out = Path(a.proof).resolve()
        assert render_proof(rig, meshes, out, a.res, a.samples) == 0, "enclosed background pixels"
    if a.render:
        out = Path(a.render).resolve()
        render(rig, meshes, out, a.views.split(","), a.res, a.samples)
        if a.sheet:
            compose(out, a.sheet, a.res)


if __name__ == "__main__":
    main()
