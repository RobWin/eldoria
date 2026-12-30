"""Dwarf toy halberd (eldoria-weapon-toy-dwarf-halberd-v2): ORIGINAL design, replaces row SpearHalberd (hands = 2). A long
four-sided steel spike on top, a broad crescent axe blade on build +Z and a downswept back hook (pick) on build -Z, iron
socket with brass bands and long langets, a dark haft, a leather-wrapped grip and a heavy brass butt cap. CUTTING EDGE of the axe
blade on build +Z (left in the front view) exactly like the old halberd model (generator build_halberd: blade +Z, hook -Z) and
like the cleaver v3: WeaponGrips SpearHalberd gripRollDeg = 180 relies on it. Two-handed: the second hand sits 0.308 m AHEAD of
the grip (+Y, docs/MELEE-ANIMATION.md spear2h); between y = 0.231 and 0.385 there is plain haft only (asserted in build).
Parts: blade = spike + axe blade + hook, guard = socket + langets, grip = haft, pommel = butt cap. Millimetres about the grip origin.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import _spear as S  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-halberd-v2"
HAFT_R = 16.5
HAND_LO, HAND_HI = S.SECOND_HAND_Y - 77.0, S.SECOND_HAND_Y + 77.0  # second-hand box (same half height as the fist box)
CONFIG = S.config(
    ASSET_ID, "Dwarf toy halberd v2 (traced style, original design)", "dwarf", "SpearHalberd", "toy dwarf-halberd v2",
    "haft along Blender +Y (point up), width along Z, thickness along X; Y extents from the WeaponDefs row; CUTTING EDGE of the axe blade on build +Z (left in the front view; WeaponGrips SpearHalberd gripRollDeg 180 depends on it), back hook on build -Z; two-handed, second hand 0.308 m ahead of the grip on plain haft",
    centre_z=False, edge_build_axis="+Z", extra={
        "hands": 2, "edgeBuildAxis": "+Z",
        "edgeNote": "axe blade cutting edge on build +Z, back hook on build -Z: same sides as the old halberd model (generator build_halberd: blade +Z, hook -Z; spec of claude/model-spear-68757f) and as the cleaver v3 for which WeaponGrips byItem has gripRollDeg 180; SpearHalberd gripRollDeg 180 relies on it. Predicted from the model specs, not seen in Studio",
        "twoHandedNote": "hands = 2 is carried here by extra_spec, not by Config.two_handed: that flag demands a grip behind the second-hand centre of a sword (y -0.14), a spear's second hand is AHEAD",
        "secondHand": {"centreYM": 0.308, "halfYM": 0.077, "studs": 1.1, "source": "docs/MELEE-ANIMATION.md spear2h",
                       "content": "plain haft only (grip part, radius <= haft radius), asserted at build time"},
        "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring; WeaponGrips byItem SpearHalberd gripRollDeg 180 stays valid"})

IRON = [(0.0, "#161A1E"), (0.25, "#3A444C"), (0.5, "#66737C"), (0.75, "#9AA8B0"), (1.0, "#E4EBEE")]
DARK_WOOD = [(0.0, "#140A04"), (0.3, "#2E1A0C"), (0.6, "#4A2E18"), (0.85, "#66452A"), (1.0, "#7E5A38")]
SPIKE = [(905, -22, 22, 13), (960, -19, 19, 12), (1060, -13, 13, 9), (1160, -7, 7, 6)]
SPIKE_COLS = [(0.0, .25), (0.5, 1.0), (1.0, .25)]
# axe blade: columns from the socket (u -22) out to the edge (u -176); (v bottom, v top) and half thickness
AXE_COLS = [(-22, 690, 850, 11), (-62, 668, 868, 10), (-104, 648, 892, 8), (-142, 630, 912, 5), (-178, 648, 892, 1.2)]
HOOK_COLS = [(22, 760, 850, 8), (56, 742, 826, 6), (92, 716, 786, 4), (124, 688, 744, 1.5)]


def plate(p, cols, metal_edge_last, name):
    stations = [[(u, vb), (u, (vb + vt) / 2), (u, vt)] for u, vb, vt, _ in cols]
    xs = [[t * .4, t, t * .4] for *_, t in cols]
    n = len(cols)
    K.slab(p, stations, xs, lambda i, k: ramp(IRON, B.clamp(.40 + .08 * k + .5 * (i / (n - 1)) ** 2 if metal_edge_last else .35 + .1 * k + .2 * i / (n - 1))), name)


def build(p):
    with p.part("blade"):
        S.head(p, SPIKE, SPIKE_COLS, [0.85, 0.5, 0.3], IRON, 905, 1160, seed=2.0, grad=0.08, noise=0.04, name="spike")
        plate(p, AXE_COLS, True, "axe")
        plate(p, HOOK_COLS, False, "hook")
    with p.part("guard"):
        S.metal_lathe(p, "socket", [(21, 806, .4), (32, 814, .6), (33, 846, .8), (27, 876, .7), (19, 898, .5)], B.DULL, sides=10)
        for v0, name in ((824, "bandA"), (838, "bandB")):
            S.metal_lathe(p, name, [(33.5, v0, .5), (34.5, v0 + 3, 1.0), (33.5, v0 + 6, .6)], B.BRASS, sides=10)
        for sx, name in ((1, "langetR"), (-1, "langetL")):
            lo, hi = sorted((sx * 14, sx * 21))
            B.box(p, lo, hi, 480, 806, 5, lambda u, v, side: ramp(B.DULL, B.clamp(.55 + .1 * side - .1 * (806 - v) / 330)), name, bevel=2)
    with p.part("grip"):
        S.shaft(p, DARK_WOOD, r=HAFT_R, top=820, grip_hi=200, leather=B.LEATHER)
    with p.part("pommel"):
        S.ferrule(p, B.BRASS, [(17.5, -82, .5), (24, -88, .9), (25, -96, .7), (20, -103, .5), (10, -108, .4)])
    # second-hand zone (0.308 m ahead of the grip, +/- 77 mm): plain haft only
    for v in p.bm.verts:
        if HAND_LO < v.co.y < HAND_HI:
            r = max(abs(v.co.x), abs(v.co.z))
            if p.tags[v] != "grip" or r > HAFT_R + 1e-6:
                raise SystemExit(f"second-hand zone is not plain haft: tag {p.tags[v]} y {v.co.y:.1f} r {r:.1f}")
