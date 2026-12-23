"""Culture clothes of the modular humans (horsefolk, stonecity, village, rangers). Original designs, draft art.

Imported by human_people.py. Every mesh is People_Folk_* and fitted per body family / head kind from the same
envelopes as the other clothes. One main material per garment (recoloured by the composer), plus fixed trims.
"""
import math

from mathutils import Matrix, Vector

import chars_common as cc
import human_bandit as hbn
import human_body as hb
import orc_body as orc

TAU = 2 * math.pi
FRONT, BACK = hbn.FRONT, hbn.BACK
MAX_TRIS, MAX_HEAD_TRIS = 2000, 3000
HEM_TS = [0, 0.07, 0.14, 0.21, 0.28, 0.36, 0.46, 0.56, 0.71, 0.82, 0.89, 0.945, 1.0]
COLOURS = {"Straw": (188, 160, 92), "Green": (70, 104, 56), "Rust": (152, 72, 38), "White": (212, 210, 202),
           "Grey": (118, 122, 132), "Blue": (32, 46, 94), "Earth": (102, 74, 48), "Ochre": (178, 128, 46),
           "Dyed": (84, 112, 68), "Linen": (196, 184, 158), "Moss": (70, 84, 48), "Bark": (78, 58, 40),
           "Storm": (86, 96, 108), "Fur": (146, 128, 104)}
for _n, _c in COLOURS.items():
    cc.PALETTE[f"Bandit_Folk{_n}"] = (_c, 0.0, 0.85)


def m(name):
    return f"Bandit_Folk{name}"


def copy(g, verts=None):
    out = orc.Geo()
    out.verts, out.faces, out.mats, out.islands = list(verts or g.verts), g.faces, list(g.mats), g.islands
    return out


def recolour(g, main):
    """A bandit builder's cloth in one culture colour; leather and metal stay."""
    keep = (hbn.LEATHER, hbn.DARK, hbn.BONE, hbn.ROPE)
    out = copy(g)
    out.mats = [x if x in keep else main for x in out.mats]
    return out


def edge(g, w, j, kind, mat, r=0.022, lift=0.012):
    """Trim along row j of a panel: 'braid' loops, 'step' square teeth, 'stitch' small zigzag, 'band' plain."""
    n = 36
    cols = len(w.angles)
    pts = []
    for k in range(n + (0 if w.closed else 1)):
        u = k / n * (cols if w.closed else cols - 1)
        i = int(u)
        a = w.point(i % cols, j, w.gap + w.th + lift)
        b = w.point((i + 1) % cols if w.closed else min(i + 1, cols - 1), j, w.gap + w.th + lift)
        dy = {"braid": 0.035 * math.sin(k * math.pi / 3), "step": 0.03 if k % 6 < 3 else -0.01,
              "stitch": 0.012 * (-1) ** k, "band": 0.0}[kind]
        pts.append(a.lerp(b, u - i) + Vector((0, dy + (0.035 if j == 0 else -0.02), 0)))
    hbn.cord(g, pts, r if kind != "stitch" else 0.008, mat, segs=3, closed=w.closed)


def top(e, main, trim, kind, low, neck_y=0.815, dip=0.2, gap=0.032, segs=30):
    g = orc.Geo()

    def neck(a):
        return neck_y - dip * math.exp(-(math.remainder(a - FRONT, TAU) / 0.36) ** 2)

    w = hbn.Wrap(e, low, neck, gap=gap, th=0.028, segs=segs, ts=HEM_TS, snug=True, sloped=True)
    w.add(g, main)
    edge(g, w, w.nv, "band", trim, r=0.024, lift=0.0)
    edge(g, w, 0, kind, trim)
    return g, w


def skirt(e, main, trim, kind, hem, splits, flare=0.09, gap=0.058):
    """Lower part of a long garment (LowerTorso host); splits: angles of the open slits."""
    g = orc.Geo()
    w = hbn.Wrap(e, hem, 0.215, gap=gap, th=0.028, segs=30, rows=8, hang=True,
                 flare=lambda a, t: flare * hbn.beside_hand(a) * (1 - t) ** 1.5 + 0.02 * (1 - t) * math.sin(9 * a))
    slits = {w.col(a) for a in splits}
    w.add(g, main, cells=lambda i, j: not (i in slits and j < w.nv - 2))
    edge(g, w, 0, kind, trim)
    return g


def sash(e, main, trim, knot):
    g = orc.Geo()
    w = hbn.Wrap(e, -0.10, 0.34, gap=0.155, th=0.03, segs=30, rows=3)
    w.add(g, main)
    edge(g, w, 0, "band", trim, r=0.022, lift=0.0)
    edge(g, w, w.nv, "band", trim, r=0.022, lift=0.0)
    p = w.surface(0.10, FRONT + knot, 0.02)
    orc.ellipsoid(g, p, (0.11, 0.10, 0.07), trim, u=8, v=4)
    for s in (-0.08, 0.10):
        hbn.cord(g, [p, p + Vector((s, -0.20, -0.08)), p + Vector((s * 1.3, -0.42, -0.08))], [0.05, 0.08, 0.06],
                 main, flat=0.3)
    return g


def apron(e, main, trim):
    """Waist part of the apron (LowerTorso); the skirt of it hangs from the thighs (panels)."""
    g = orc.Geo()
    w = hbn.Wrap(e, -0.16, 0.22, gap=0.215, th=0.025, segs=18, rows=3, arc=(FRONT - 0.95, FRONT + 0.95), hang=True)
    w.add(g, main)
    edge(g, w, w.nv, "band", trim, r=0.04, lift=0.0)
    return g


def bib(e, main, trim):
    g = orc.Geo()
    w = hbn.Wrap(e, -0.72, 0.46, gap=0.20, th=0.022, segs=14, rows=10, sloped=True,
                 arc=(FRONT - 0.62, FRONT + 0.62))
    w.add(g, main)
    edge(g, w, w.nv, "stitch", trim)
    for s in (-0.55, 0.55):  # shoulder straps
        hbn.cord(g, [w.surface(y, FRONT + s * k, 0.0) for y, k in ((0.44, 1.0), (0.62, 1.15), (0.76, 1.4))],
                 0.05, main, segs=4, flat=0.4)
    return g


def mantle(e, main, trim, low, gap=0.13, fur=None, opening=0.0, clasp=False):
    """Cape over the shoulders (UpperTorso); its caps over the arms are separate pieces on the UpperArms."""
    g = orc.Geo()
    arc = (FRONT + opening, FRONT + TAU - opening) if opening else None
    w = hbn.Wrap(e, low, 0.86, gap=gap, th=0.04, segs=28, rows=7, sloped=True, arc=arc)
    w.add(g, main)
    edge(g, w, 0, "band", trim, r=0.035, lift=0.0)
    if fur:
        for k in range(14):
            a = TAU * k / 14
            p = e.point(0.80, a, e.radius(0.76, a, 0.04, 0.2) + gap + 0.03)
            orc.ellipsoid(g, p, (0.16, 0.11 + 0.025 * (k % 2), 0.15), fur, u=6, v=3)
    if clasp:
        at = w.surface(0.50, FRONT + 0.12, 0.05)
        orc.ellipsoid(g, at, (0.11, 0.11, 0.05), hbn.BONE, u=12, v=4)
        orc.ellipsoid(g, at + Vector((0, 0, -0.04)), (0.045, 0.045, 0.025), m("Fur"), u=8, v=4)
    return g


def shoulder_cap(env, heavy, main, trim, low, gap):
    return hbn.band(low, 0.64, main, gap=gap, th=0.035, segs=18, rows=4, cap=True, hems=[(0, trim)],
                    flare=0.05)(env, heavy)


def shoulder_puff(g, side, main):
    """Fills the gap between sleeve and torso; rigid on the upper arm, mostly hidden inside the torso."""
    s = 1.0 if side == "Left" else -1.0
    orc.ellipsoid(g, (0.13 * s, 0.33, 0.0), (0.30, 0.27, 0.36), main, u=10, v=5)
    return g


def hip_offset(side):
    """Origin of the UpperLeg frame in the LowerTorso frame."""
    return hb.att("LowerTorso", side + "HipRigAttachment") - hb.att(side + "UpperLeg", side + "HipRigAttachment")


def skirt_env(items, names):
    """LowerTorso and thighs together, standing: the shape a coat skirt hangs round."""
    geos = [hbn.shifted(items[names["LowerTorso"]])]
    geos += [hbn.shifted(items[names[s + "UpperLeg"]], hip_offset(s)) for s in ("Left", "Right")]
    return hbn.Envelope(geos)


def band_skirt(env, main, trim, hem, flare, gap=0.095, pleat=0.0, back=0.22):
    """The hip part of a long garment (LowerTorso host), over the tops of the thigh panels."""
    g = orc.Geo()
    w = hbn.Wrap(env, lambda a: hem - back * max(0.0, math.sin(a)), 0.215, gap=gap, th=0.028, segs=30, rows=4, hang=True,
                 flare=lambda a, t: flare * hbn.beside_hand(a) * (1 - t) + pleat * (1 - t) * math.sin(9 * a))
    w.add(g, main)
    if hem < -0.3 or trim != main:
        edge(g, w, 0, "band", trim, r=0.02, lift=0.0)
    return g


def panel(env, side, main, trim, kind, hem, flare, overlap, gap=0.055, front_only=0.0, seam=True):
    """One half of a coat skirt, rigid on its UpperLeg. The halves overlap front and back: no open slit."""
    g = orc.Geo()
    over = 0.02 if side == "Left" else 0.0  # the left half lies over the right one
    if front_only:
        arc = (FRONT - front_only, FRONT + overlap) if side == "Left" else (FRONT - overlap, FRONT + front_only)
    else:
        arc = (BACK - overlap, FRONT + overlap) if side == "Left" else (FRONT - overlap, BACK + TAU + overlap)
    w = hbn.Wrap(env, hem, 0.19, gap=gap + over, th=0.028, segs=18 if not front_only else 12, rows=8, arc=arc,
                 hang=True, flare=lambda a, t: flare * hbn.beside_hand(a) * (1 - t) ** 1.2)
    w.add(g, main)
    edge(g, w, 0, kind, trim)
    if seam and not front_only:
        i = 0 if side == "Right" else w.nu  # trim down the edge that lies on top at the front
        if side == "Left":
            hbn.cord(g, [w.point(i, j, w.gap + w.th) for j in range(w.nv + 1)], 0.022, trim, segs=3)
    return orc_shift(g, -hip_offset(side))


def orc_shift(g, offset):
    out = copy(g, [v + offset for v in g.verts])
    return out


def cloak(e, main, trim, hem):
    """Rigid on the upper torso, hung from under the mantle: longer on the left, ending above the knee."""
    g = orc.Geo()

    def low(a):
        return hem + 0.75 * max(0.0, min(1.0, 0.5 + math.cos(a) * 1.1))

    w = hbn.Wrap(e, low, 0.30, gap=0.245, th=0.03, segs=30, rows=10, arc=(BACK - 1.05, BACK + 1.05), hang=True,
                 flare=lambda a, t: (0.85 * (1 - t) + 0.035 * math.sin(11 * a) * (1 - t)) * max(0.3, math.sin(a)))
    w.add(g, main)
    edge(g, w, 0, "band", trim)
    return g


def horse_tunic(e):
    g, w = top(e, m("Green"), m("Straw"), "braid", -0.9, dip=0.28)
    for s in (0.22, -0.22):  # braid down both sides of the riding coat's front
        hbn.cord(g, [w.surface(0.45 - 0.22 * k, FRONT + s, 0.01) for k in range(7)], 0.024, m("Straw"), segs=3)
    return g


def stone_coat(e):
    g, w = top(e, m("Blue"), m("Storm"), "step", -0.88, dip=0.0, segs=24)
    # tall standing collar, open at the throat, and a button row
    collar = hbn.Wrap(e, 0.74, 1.08, gap=0.0, th=0.03, segs=24, rows=2, arc=(FRONT + 0.3, FRONT + TAU - 0.3))
    top_r = 0.50
    collar.rad = [[row[0] * 0.95, max(row[0] * 0.80, top_r), top_r * 1.08][:collar.nv + 1] for row in collar.rad]
    collar.add(g, m("Blue"))
    edge(g, collar, collar.nv, "band", m("White"), r=0.022)
    for y in (0.20, -0.04, -0.28, -0.52):
        orc.ellipsoid(g, w.surface(y, FRONT + 0.14, 0.055), (0.05, 0.05, 0.04), hbn.BONE, u=8, v=4)
    hbn.cord(g, [w.surface(y, FRONT, 0.05) for y in (0.45, 0.25, 0.0, -0.25, -0.5, -0.75)], 0.028, m("White"))
    return g


def village_smock(e):
    g, w = top(e, m("Earth"), m("Linen"), "stitch", -0.89, neck_y=0.80, dip=0.1, gap=0.05)
    hbn.cord(g, [w.surface(y, FRONT + s, 0.004) for y, s in ((0.70, -0.14), (0.62, 0.10), (0.54, -0.07))], 0.012,
             m("Linen"), segs=3)
    return g


def ranger_jerkin(e):
    g = top(e, m("Moss"), m("Bark"), "band", -0.88, segs=24)[0]
    over = hbn.Wrap(e, -0.55, 0.70, gap=0.075, th=0.025, segs=20, rows=5, sloped=True,
                    arc=(FRONT + 0.3, FRONT + TAU - 0.3))
    over.add(g, m("Bark"))
    for s in (1, -1):  # cross straps, front and back
        for face in (FRONT, BACK):
            pts = [over.surface(0.40 - 0.9 * k / 6, face + s * (0.85 - 1.7 * k / 6), 0.016) for k in range(7)]
            hbn.cord(g, pts, 0.045, hbn.DARK, segs=3)
    return g


def ranger_belt(e):
    g = orc.Geo()
    w = hbn.Wrap(e, 0.04, 0.16, gap=0.15, th=0.02, segs=30, rows=2)
    w.add(g, hbn.DARK)
    for a, s in ((-0.75, 1.0), (0.9, 0.85), (-2.2, 0.9)):
        p = w.surface(-0.04, FRONT + a, 0.06)
        orc.ellipsoid(g, p, (0.11 * s, 0.14 * s, 0.085 * s), hbn.LEATHER, u=10, v=5, e=2.6)
        orc.ellipsoid(g, p + Vector((0, 0.07, 0)), (0.12 * s, 0.05, 0.095 * s), hbn.DARK, u=10, v=4)
    return g


def horse_belt(e):
    g = orc.Geo()
    w = hbn.Wrap(e, 0.03, 0.17, gap=0.15, th=0.022, segs=30, rows=2)
    w.add(g, hbn.LEATHER)
    at = w.surface(0.10, FRONT, 0.02)
    orc.ellipsoid(g, at, (0.085, 0.085, 0.03), hbn.BONE, u=12, v=4)
    hbn.cord(g, [at, at + Vector((0.08, -0.2, -0.03)), at + Vector((0.09, -0.48, -0.02))], 0.032, hbn.LEATHER)
    return g


def hood(e, main, trim, point):
    g = orc.Geo()
    w = hbn.Wrap(e, -0.56, 0.62, gap=0.07, th=0.032, segs=30, rows=12, floor=0.33,
                 flare=lambda a, t: 0.11 * (1 - t) ** 4)
    for i in range(len(w.angles)):
        w.rad[i][-1] = 0.03
        w.rad[i][-2] = max(w.rad[i][-2], 0.24)

    def face(i, j):
        ys = (w.ys[i][j] + w.ys[(i + 1) % len(w.ys)][j + 1]) / 2
        return abs(math.remainder(w.angles[i] + math.pi / w.nu - FRONT, TAU)) < 0.95 and ys < 0.37

    w.add(g, main, cells=lambda i, j: not face(i, j))
    edge(g, w, 0, "stitch" if point < 0.2 else "band", trim)
    tip = w.surface(0.45, BACK, -0.04)
    hbn.cord(g, [tip, tip + Vector((0, -0.06, point * 0.6)), tip + Vector((0.02, -0.30, point))],
             [0.17, 0.09, 0.008], main, segs=4, flat=0.6, flat_axis=(1, 0, 0))
    return g


SLEEVES = {"Horse": ("Green", "Straw"), "Stone": ("Blue", "White"), "Village": ("Earth", "Linen"),
           "Ranger": ("Moss", "Bark")}
LEGS = {"Horse": "Bark", "Stone": "Grey", "Village": "Bark", "Ranger": "Storm"}


def knee_y(part):
    """Knee height in the frame of LowerTorso or UpperTorso (reference body)."""
    y = (hb.att("LowerTorso", "LeftHipRigAttachment") - hb.att("LeftUpperLeg", "LeftHipRigAttachment")
         + hb.att("LeftUpperLeg", "LeftKneeRigAttachment")).y
    if part == "UpperTorso":
        y += (hb.att("UpperTorso", "WaistRigAttachment") - hb.att("LowerTorso", "WaistRigAttachment")).y
    return y


def cloak_env(items, names):
    """Torso and thighs seen from the upper torso: what a rigid cloak has to stay outside of."""
    lift = hb.att("LowerTorso", "WaistRigAttachment") - hb.att("UpperTorso", "WaistRigAttachment")
    geos = [hbn.shifted(items[names["UpperTorso"]]), hbn.shifted(items[names["LowerTorso"]], -lift)]
    for side in ("Left", "Right"):
        hip = hb.att("LowerTorso", side + "HipRigAttachment") - hb.att(side + "UpperLeg", side + "HipRigAttachment")
        geos.append(hbn.shifted(items[names[side + "UpperLeg"]], hip - lift))
    return hbn.Envelope(geos)


def body_pieces(envs, heavy, cenv, senv, layered):
    """piece -> (geometry, host) for one body family. layered(envelope, under, gap) keeps cloth outside."""
    low, hi = envs["LowerTorso", heavy], envs["UpperTorso", heavy]
    hips = hbn.trousers_hips(envs["LowerTorso", False], heavy, gap=0.016, th=0.016)
    lift = hb.att("LowerTorso", "WaistRigAttachment") - hb.att("UpperTorso", "WaistRigAttachment")
    chest = layered(hi, [copy(hips, [p - lift for p in hips.verts])], 0.032)
    k = knee_y("LowerTorso")
    out = {
        "Horse_Tunic": (horse_tunic(chest), "UpperTorso"),
        "Horse_Coat": (band_skirt(senv, m("Green"), m("Green"), -0.24, 0.16), "LowerTorso"),
        "Horse_Belt": (horse_belt(senv), "LowerTorso"),
        "Horse_Mantle": (mantle(chest, hbn.LEATHER, m("Straw"), 0.30, gap=0.085, fur=m("Fur")), "UpperTorso"),
        "Stone_Coat": (stone_coat(chest), "UpperTorso"),
        "Stone_Skirt": (band_skirt(senv, m("Blue"), m("Blue"), -0.24, 0.06), "LowerTorso"),
        "Stone_Sash": (sash(senv, m("Storm"), m("White"), 0.55), "LowerTorso"),
        "Stone_Mantle": (mantle(chest, m("Blue"), m("White"), 0.27, gap=0.11, opening=0.22), "UpperTorso"),
        "Village_Smock": (village_smock(chest), "UpperTorso"),
        "Village_Skirt": (band_skirt(senv, m("Earth"), m("Earth"), -0.24, 0.04, pleat=0.02), "LowerTorso"),
        "Village_Apron": (apron(senv, m("Linen"), m("Ochre")), "LowerTorso"),
        "Village_Bib": (bib(chest, m("Linen"), m("Ochre")), "UpperTorso"),
        "Ranger_Jerkin": (ranger_jerkin(chest), "UpperTorso"),
        "Ranger_Skirt": (band_skirt(senv, m("Moss"), m("Bark"), -0.36, 0.10, back=0.08), "LowerTorso"),
        "Ranger_Belt": (ranger_belt(senv), "LowerTorso"),
        "Ranger_Mantle": (mantle(chest, m("Storm"), m("Bark"), lambda a: 0.22 - 0.16 * max(0.0, math.sin(a)),
                                 gap=0.14, fur=m("Fur"), clasp=True), "UpperTorso"),
        "Ranger_Cloak": (cloak(cenv, m("Storm"), m("Bark"), knee_y("UpperTorso") + 0.12), "UpperTorso"),
    }
    for side in ("Left", "Right"):
        out[f"Horse_Panel_{side}"] = (panel(senv, side, m("Green"), m("Straw"), "braid", k + 0.18, 0.32, 0.08),
                                      f"{side}UpperLeg")
        out[f"Stone_Panel_{side}"] = (panel(senv, side, m("Blue"), m("White"), "band", -0.76, 0.18, 0.08),
                                      f"{side}UpperLeg")
        out[f"Village_Panel_{side}"] = (panel(senv, side, m("Earth"), m("Linen"), "stitch", -0.68, 0.10, 0.20,
                                              seam=False), f"{side}UpperLeg")
        out[f"Village_Hem_{side}"] = (panel(senv, side, m("Linen"), m("Ochre"), "stitch", k + 0.16, 0.14, 0.08,
                                            gap=0.19, front_only=0.95), f"{side}UpperLeg")
        for c, main, trim, cap_low, gap in (("Horse", hbn.LEATHER, m("Fur"), 0.14, 0.085),
                                            ("Stone", m("Blue"), m("White"), 0.08, 0.075),
                                            ("Ranger", m("Storm"), m("Bark"), -0.04, 0.095)):
            host = f"{side}UpperArm"
            out[f"{c}_Cap_{side}"] = (shoulder_cap(envs[host, heavy], heavy, main, trim, cap_low, gap), host)
    table = hbn.pieces_table()
    for c, (main, trim) in SLEEVES.items():
        for side in ("Left", "Right"):
            for part, y0, y1, rows in (("Upper", -0.50, 0.64, 6), ("Lower", -0.36, 0.33, 5)):
                upper = part == "Upper"
                rolled = c == "Village" and not upper
                if rolled:  # rolled sleeve: a short cuff above the bare forearm
                    fn = hbn.band(0.08, y1, m(main), gap=0.05, th=0.05, segs=18, rows=3, hems=[(0, m(trim))],
                                  flare=0.07)
                else:
                    fn = hbn.band(y0, y1, m(main), gap=0.03, th=0.025, segs=18, rows=rows, cap=upper,
                                  hems=[] if upper else [(0, m(trim))])
                host = f"{side}{part}Arm"
                g = fn(envs[host, heavy], heavy)
                if upper:
                    shoulder_puff(g, side, m(main))
                out[f"{c}_Sleeve_{part}_{side}"] = (g, host)
        legs = m(LEGS[c])
        out[f"{c}_Hips"] = (recolour(hips, legs), "LowerTorso")
        leather = hbn.DARK if c == "Stone" else hbn.LEATHER
        for side in ("Left", "Right"):
            upper, lower, foot = f"{side}UpperLeg", f"{side}LowerLeg", f"{side}Foot"
            fn = table[f"Trousers_Upper_{side}"][0]
            out[f"{c}_Leg_{side}"] = (recolour(fn(envs[upper, heavy], heavy), legs), upper)
            fn = hbn.band(-0.36, 0.67, legs, ts=hbn.SHIN_TS, cap=True)
            out[f"{c}_Shin_{side}"] = (fn(envs[lower, heavy], heavy), lower)
            out[f"{c}_Boot_{side}"] = (hbn.boot_shaft(leather, hbn.DARK, -0.14)(envs[lower, heavy], heavy), lower)
            out[f"{c}_Foot_{side}"] = (hbn.boot_foot(leather, hbn.DARK)(envs[foot, heavy], heavy), foot)
    for side in ("Left", "Right"):
        fn = hbn.wraps(-0.50, 0.14, 6, m("Straw"), m("Rust"), gap=0.075)
        out[f"Horse_Wraps_{side}"] = (fn(envs[f"{side}LowerLeg", heavy], heavy), f"{side}LowerLeg")
    return out


def head_pieces(env):
    return {"Village_Hood": hood(env, m("Ochre"), m("Linen"), 0.1),
            "Ranger_Hood": hood(env, m("Storm"), m("Bark"), 0.34)}


# --------------------------------------------------------------------------- pose checks
STRIDE_POSE = {"LeftHip": (-28, 0, 0), "LeftKnee": (-10, 0, 0), "RightHip": (25, 0, 0), "RightKnee": (-15, 0, 0),
               "LeftShoulder": (20, 0, 0), "RightShoulder": (-20, 0, 0)}
CLOAK_LEG_LIMIT = 6  # leg vertices beyond the cloak allowed in any pose
CLOAK_ARM_LIMIT = 50  # arm vertices, posed: a rigid cloak cannot give way to an arm swung back; 0 standing


def limbs_through(items, placed, cf, cloak_name, limbs, shrink=1.0, turn=0.0, part="UpperTorso", long=1.0):
    """Vertices of the pieces in limbs that lie further from the torso axis than the cloth, along the same ray."""
    host, verts = next((mm, v) for n, mm, v, _s in placed if n == cloak_name)
    frame = cf[part]
    spin = Matrix.Rotation(turn, 3, "Y")
    posed = [frame.inverted() @ (host @ v) for v in verts]
    peak = max(q.y for q in posed)

    def moved(q):  # shrink and turn about the torso axis, not about the mesh centre; long: stretched downwards
        return frame @ (spin @ Vector((q.x * shrink, peak + (q.y - peak) * long, q.z * shrink)))

    tree = orc.BVHTree.FromPolygons([moved(q) for q in posed], items[cloak_name]["geo"].faces)
    n = 0
    for name, mm, pv, _s in placed:
        if name not in limbs:
            continue
        for v in pv:
            p = mm @ v
            axis = frame @ Vector((0.0, (frame.inverted() @ p).y, 0.0))
            d = p - axis
            if d.length > 0.05:
                n += tree.ray_cast(axis, d.normalized(), d.length - 0.01)[0] is not None
    return n


PANEL_LIMIT = 6  # own shin or other leg vertices beyond a thigh panel, any pose
SEAM_LIMIT = 6  # rays at the hips: trousers seen through the coat (standing), skin seen (posed)


def hip_rays(items, placed, cf, cloth, skin, low, high, rows=8):
    """Horizontal rays at the hips from outside; how many meet one of the skin meshes before any cloth."""
    def tree(names):
        pv, faces = [], []
        for name, mm, verts, _s in placed:
            if name in names:
                base = len(pv)
                pv += [mm @ v for v in verts]
                faces += [[i + base for i in f] for f in items[name]["geo"].faces]
        return orc.BVHTree.FromPolygons(pv, faces) if faces else None

    frame, outer, under = cf["LowerTorso"], tree(cloth), tree(skin)
    n = 0
    for j in range(rows):
        y = low + (high - low) * j / (rows - 1)
        for i in range(48):
            a = TAU * (i + 0.5) / 48
            origin = frame @ Vector((4 * math.cos(a), y, 4 * math.sin(a)))
            d = (frame @ Vector((0.0, y, 0.0)) - origin).normalized()
            s = under.ray_cast(origin, d, 4.0)[3]
            c = outer.ray_cast(origin, d, 4.0)[3] if outer else None
            n += s is not None and (c is None or s < c - 0.002)
    return n
