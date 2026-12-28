"""Orc iron cleaver, toy style (eldoria-weapon-toy-orc-cleaver-v3): third draft for row AxeOrcCleaver, 3.30 studs (Y -0.212 / 0.712 m;
v2 and the arsenal row O08: 4.45-4.47; v2 stays as it is). The blade starts at 150 mm; no clearance span applies, the numbers are
reported in the spec as headFit. The width cap is raised from 0.448 m to 0.9 m on the owner's chat wish "da muss die Schneideklinge deutlich größer werden"; the blade is 446 mm wide, just below the
old cap, so it did not need the raise. A one-handed hacking cleaver. OUTLINE REDRAW 2026-12-28 (the first big head read as a black
drum): a long THIN flat blade of dark iron (12 mm), straight spine band, a barbed hook on the spine, a real hole through the blade,
a long edge with a wide bright ground bevel and four chips, a heel sweeping in to the haft and a clipped slanted point; three
rivets on the spine band, an iron collar and hide lashing at the root, a wrapped wooden haft and a heavy bone-pale butt knob.
CUTTING EDGE ON BUILD -Z (Handle -Y, right in the front view) like every other axe: WeaponGrips AxeOrcCleaver gripRollDeg 180 must be
dropped at wiring (the earlier v3 spec had the edge on +Z). Millimetres about the grip origin, u = -build Z.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-cleaver-v3"
V_END, V_TIP = -212.0, 712.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy iron cleaver v3 (traced style)", weapon_type="axe", race="orc",
    v_end=V_END, v_tip=V_TIP, y_extent=(-0.212, 0.712), v3_spec="eldoria-weapon-cleaver-v3", replaces_row="AxeOrcCleaver",
    provenance=("original design in the owner-accepted traced toy style (chunky, painted vertex-colour gradients) for the "
                "arsenal row AxeOrcCleaver; no drawing of a cleaver on the owner's private design sheets was traced or "
                "followed: the blade outline, the spine hook, the hole, the rivets and the colours are an original construction; "
                "the Y extents are our own, not the arsenal row's"),
    centre_z=False, edge_build_axis="-Z", width_cap=0.9, supersedes="eldoria-weapon-toy-orc-cleaver-v2",
    supersedes_note="v3: 3.3 studs, long thin flat blade from 150 mm with a hole, spine hook and chipped bevelled edge (redrawn 2026-12-28 after the black-drum head), edge on build -Z, haft x1.4",
    frame="haft along Blender +Y (point up), width along Z, thickness along X; CUTTING EDGE on build -Z (right in the front view; no gripRollDeg 180 needed), thick spine band with the hook on build +Z; one-handed",
    label="toy orc-cleaver v3", extra_spec={
        "drawing": {"followed": False, "note": "no sheet drawing of a cleaver followed"}, "edgeBuildAxis": "-Z",
        "hands": 1,
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring",
        "widthCapNote": "width_cap raised from 0.448 m to 0.9 m on the owner's chat wish \"da muss die Schneideklinge deutlich größer werden\"; this blade is 446 mm wide, below the old cap, so the raise was not needed here"})

# OUTLINE REDRAW 2026-12-28 (the first big head read as a black drum): a long THIN flat blade, instantly a cleaver. Spine straight at u -55
# (a thick back band), a barbed hook on the spine (prism, v 510..606), a real hole through the blade (a circle of r 38 at u 90, v 440, built
# as two strips between a lower and an upper piece), a long edge on build -Z (u > 0, up to u 296) with a wide bright ground bevel and a few
# chips, a heel that sweeps down to the haft and a clipped, slanted point at the top. The blade is 12 mm thick over most of the face.
SPINE = -40.0
EDGE = [(150, 70), (176, 126), (212, 182), (260, 222), (330, 246), (420, 256), (500, 256), (570, 248), (625, 226), (668, 150), (700, 70),
        (712, 8)]
CHIPS = [(330, 9), (402, 11), (466, 8), (545, 10)]  # (v, depth in mm) of V notches 20 mm wide in the edge
HOLE = (90.0, 440.0, 38.0)  # u, v, radius
STEP = 18
ORC_IRON = [(0.0, "#12100E"), (0.3, "#37332E"), (0.55, "#5E5850"), (0.8, "#8A8C84"), (1.0, "#DDE1DA")]
H_N = [(0.0, 14.0), (0.04, 17.0), (0.12, 13.0), (0.45, 11.0), (0.80, 10.5), (0.84, 8.5), (0.90, 4.5), (0.97, 1.6), (1.0, 0.5)]
T_N = [(0.0, 0.24), (0.05, 0.30), (0.12, 0.36), (0.4, 0.34), (0.8, 0.46), (0.835, 0.52), (0.855, 0.93), (0.95, 0.97), (1.0, 1.0)]


def edge(v):
    e = T.poly(EDGE, v)
    for cv, d in CHIPS:
        e -= d * max(0.0, 1 - abs(v - cv) / 10.0)
    return e


def norm(u, v):
    return (u - SPINE) / (edge(v) - SPINE)


def paint(u, v):
    n = min(max(norm(u, v), 0.0), 1.0)
    t = T.poly(T_N, n) + 0.07 * (K.hn(round(u / 24), round(v / 24), 5.0) - .5)
    col = ramp(ORC_IRON, K.clamp(t))
    r = K.hn(round(u / 30), round(v / 30), 9.0)
    if 0.12 < n < 0.8 and r > 0.7:
        col = A.mix(col, rgb("#6A3216"), 0.4 * (r - 0.7) / 0.3 + 0.1)  # rust blotches on the face, never on the ground bevel
    if math.hypot(u - HOLE[0], v - HOLE[1]) < HOLE[2] + 12:
        col = A.mix(col, rgb("#0E0C0A"), 0.55)  # dark rim around the hole
    return col


def pillow(p, rows, name):
    """rows = [[u, ...] per v]: explicit u columns for every row v; thickness and colour come from norm(u, v). Closed solid, flat caps."""
    sides = {}
    faces = []
    for side in (1, -1):
        grid = [[p.v(u, v, side * T.poly(H_N, min(max(norm(u, v), 0.0), 1.0)), paint(u, v), f"{name}") for u in us] for v, us in rows]
        sides[side] = grid
        faces += p.grid(grid)
    front, back = sides[1], sides[-1]
    for i in (0, -1):
        faces += p.grid([[r[i] for r in front], [r[i] for r in back]])
    for rr in (0, -1):
        faces.append(p.f(*(front[rr] + back[rr][::-1])))
    p.finish(faces)


def body_cols(v, u0, u1):
    """Absolute columns of the body between u0 and u1 (n positions of the spine band, face and the bevel)."""
    e = edge(v)
    return [u for u in [SPINE + k * (e - SPINE) for k in (0.0, 0.04, 0.12, 0.3, 0.5, 0.7, 0.8, 0.83, 0.855, 0.93, 1.0)] if u0 - 1e-6 <= u <= u1 + 1e-6]


def vrows(lo, hi):
    """Row heights lo..hi: every STEP mm plus three rows (-10, 0, +10 mm) at every chip so that the V notches stay sharp."""
    vs = set(range(int(lo), int(hi) + 1, STEP)) | {int(hi)}
    for cv, _ in CHIPS:
        vs |= {x for x in (cv - 10, cv, cv + 10) if lo <= x <= hi}
    return sorted(vs)


def build_blade(p):
    lo, hi = HOLE[1] - HOLE[2], HOLE[1] + HOLE[2]
    with p.part("blade"):
        vs = vrows(150, lo)
        pillow(p, [(v, body_cols(v, -1e9, 1e9)) for v in vs], "lower")
        ang = [-90, -67.5, -45, -22.5, 0, 22.5, 45, 67.5, 90]
        hrows = [(HOLE[1] + HOLE[2] * math.sin(math.radians(a)), max(HOLE[2] * math.cos(math.radians(a)), 5.0)) for a in ang]
        left, right = [], []
        for v, w in hrows:
            hl, hr = HOLE[0] - w, HOLE[0] + w
            e = edge(v)
            left.append((v, [SPINE, SPINE + 0.04 * (e - SPINE), SPINE + 0.12 * (e - SPINE), (SPINE + 0.12 * (e - SPINE) + hl) / 2, hl]))
            right.append((v, [hr, (hr + SPINE + 0.8 * (e - SPINE)) / 2] + [SPINE + k * (e - SPINE) for k in (0.8, 0.83, 0.855, 0.93, 1.0)]))
        pillow(p, left, "holeL")
        pillow(p, right, "holeR")
        top = vrows(math.ceil(hi), 712)
        pillow(p, [(v, body_cols(v, -1e9, 1e9)) for v in top], "upper")
        # spine barb: convex plate overlapping the spine band
        B.prism(p, [(-30, 500), (-100, 536), (-190, 584), (-110, 606), (-30, 620)][::-1], 0.0, 16,
                lambda s, vv, side: ramp(ORC_IRON, B.clamp(.22 + .22 * (-s - 30) / 160 + (.12 if side > 0 else 0))), "hook")
        for i, (u, v) in enumerate(((-20, 230), (-20, 320), (-20, 400))):
            K.pyramid(p, (u, v), 13, 13, 14, 28, rgb("#3A3026"), rgb("#C8B890"), f"rivet{i}")


def build(p):
    build_blade(p)
    A.collar(p, 126, 36, 30, A.DARK_IRON, name="collar")
    A.collar(p, 96, 36, 28, B.LEATHER, name="lashing", tone=0.5)
    prof = [(19, 156, 0), (19, 140, 0)] + B.banded(21, 130, -30, 15, r_end=19) + \
        [(19, -40, 0), (20, -130, 0), (23, -140, 0)]
    A.haft(p, prof, [(-30, 130)], wrap=B.LEATHER, seed=5, thick=1.4)
    A.butt(p, V_END, 22, B.BONE, [(22, -140, .4), (32, -152, .7), (34, -178, .8), (26, -200, .6)], sides=8, thick=1.3)
    A.head_report(p, ASSET_ID, A.HARD_1H, V_END, V_TIP, CONFIG.extra_spec)
