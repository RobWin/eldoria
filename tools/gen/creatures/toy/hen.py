"""Hen in the faceted low-poly toy style: 10 rigid parts on the current hen rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/hen.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and rootBox equal assets/specs/creatures-hen-v1.json (checked on every run), so the
existing bird clips drive it. White hen with a red comb after the design sheet; base animal only, no accessory. The part
builders take a palette, so rooster.py reuses them. Procedural, own work.
"""
import sys
from pathlib import Path
from types import SimpleNamespace

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_bird as tb  # noqa: E402

tc, bc, wc, cr, cc, V = tb.tc, tb.bc, tb.wc, tb.cr, tb.cc, tb.V

cc.PALETTE.update({
    "ToyHen_White": ((250, 246, 236), 0.0, 0.85),
    "ToyHen_Cream": ((238, 226, 202), 0.0, 0.85),
    "ToyHen_Shade": ((216, 202, 176), 0.0, 0.85),  # belly, under the wing, feather tips
    "ToyHen_Red": ((208, 46, 46), 0.0, 0.7),
    "ToyHen_RedDark": ((164, 30, 36), 0.0, 0.7),
    "ToyHen_Beak": ((242, 170, 52), 0.0, 0.7),
    "ToyHen_BeakDark": ((214, 138, 40), 0.0, 0.7),
    "ToyHen_Leg": ((236, 156, 48), 0.0, 0.7),
    "ToyHen_Black": ((18, 14, 16), 0.0, 0.45),
    "ToyHen_Glint": ((255, 255, 255), 0.0, 0.4),
})
HEN = SimpleNamespace(body="ToyHen_White", flank="ToyHen_Cream", belly="ToyHen_Shade", neck="ToyHen_White",
                      throat="ToyHen_Cream", head="ToyHen_White", wing="ToyHen_White", wing2="ToyHen_Cream",
                      tip="ToyHen_Shade", tail="ToyHen_White", tail2="ToyHen_Cream", tail3="ToyHen_Shade",
                      red="ToyHen_Red", redd="ToyHen_RedDark", beak="ToyHen_Beak", beakd="ToyHen_BeakDark",
                      leg="ToyHen_Leg", black="ToyHen_Black", glint="ToyHen_Glint", ring="ToyHen_Cream", breast=None)

# Pivots of assets/specs/creatures-hen-v1.json, right side (x >= 0).
ROOT_POS, NECK, HEAD_J, TAIL = (0.0, 0.66, 0.0), (0.0, 0.86, -0.3), (0.0, 1.14, -0.45), (0.0, 0.88, 0.36)
WING, HIP, ANKLE = (0.26, 0.82, -0.16), (0.14, 0.55, 0.04), (0.15, 0.25, 0.1)


# --------------------------------------------------------------------------- body
BODY_RINGS = [(-0.50, 0.60, 0.92, 0.15), (-0.40, 0.46, 1.02, 0.30), (-0.20, 0.38, 1.06, 0.37), (0.05, 0.37, 1.02, 0.37),
              (0.28, 0.41, 0.98, 0.31), (0.44, 0.54, 0.95, 0.20), (0.52, 0.64, 0.92, 0.09)]
BODY_PTS = [(0, 0), (0.06, 0.52), (0.22, 0.9), (0.5, 1.0), (0.78, 0.88), (0.94, 0.5), (1, 0)]


def build_body(P=HEN):
    g = cr.Geo()
    rings = [tc.prof((z, yb), (z, yt), [(f, w * k) for f, k in BODY_PTS]) for z, yb, yt, w in BODY_RINGS]

    def colour(p, s, t):
        if P.breast and p <= 1 and s <= 3:
            return P.breast
        if s <= 1:
            return P.belly
        return P.flank if s == 2 else P.body
    tc.half_loft(g, rings, colour, cap0=0.05, cap1=0.05)
    # Breast fluff: one thick clump on each side of the front, pointing down.
    for s in (1, -1):
        tc.clump(g, [(.1, .96, -.48), (.2, .82, -.5), (.25, .68, -.47), (.24, .55, -.42)], (.07, .1, .09), .05, (.6, 0, -.8),
                 P.flank, s)
    return g


# --------------------------------------------------------------------------- neck and head
def build_neck(P=HEN):
    g = cr.Geo()

    def ring(y, zf, zb, w):
        return tc.prof((zf, y), (zb, y), [(0, 0), (.08, .55 * w), (.3, .92 * w), (.55, w), (.85, .7 * w), (1, 0)])
    rings = [ring(.74, -.52, -.08, .26), ring(.9, -.54, -.16, .21), ring(1.04, -.52, -.25, .16), ring(1.16, -.5, -.36, .125),
             ring(1.22, -.48, -.38, .1)]
    tc.half_loft(g, rings, lambda p, s, t: P.throat if s <= 1 else P.neck, cap0=0.1, cap1=0.03)
    return g


def comb(g, P, k=1.0):
    """Serrated comb: tall and short stations alternate along z."""
    zs = (-.6, -.55, -.5, -.45, -.4, -.35)
    hs = (.03, .09, .05, .12, .06, .08)
    rings = []
    for z, h in zip(zs, hs):
        h *= k
        y0 = 1.27 + .12 * (1 - abs(z + .47) / .15) * .1
        hw = .028
        rings.append([Vector((-hw, y0, z)), Vector((hw, y0, z)), Vector((hw * .6, y0 + h + .04, z)),
                      Vector((-hw * .6, y0 + h + .04, z))])
    tc.loft(g, rings, lambda p, i, t: P.red if i != 3 else P.redd, 1, cap0=.02, cap1=.02)


def build_head(P=HEN, comb_k=1.3, wattle_k=1.0, wattle_len=1.0):
    g = cr.Geo()
    pts = [(0, 0), (.08, .5), (.3, .9), (.55, 1.0), (.82, .8), (1, 0)]
    rows = [(-.34, 1.08, 1.28, .13), (-.43, 1.04, 1.32, .17), (-.53, 1.05, 1.32, .175), (-.6, 1.07, 1.28, .15),
            (-.65, 1.1, 1.23, .09)]
    rings = [tc.prof((z, yb), (z, yt), [(f, w * k) for f, k in pts]) for z, yb, yt, w in rows]

    def colour(p, s, t):
        return P.head if s >= 2 else P.head
    tc.half_loft(g, rings, colour, cap0=.03, cap1=.02)
    # Beak: upper and lower half, two flat wedges.
    up = [tc.prof((z, yb), (z, yt), [(0, 0), (.3, w), (.7, w * .8), (1, 0)])
          for z, yb, yt, w in ((-.62, 1.125, 1.215, .068), (-.7, 1.135, 1.19, .048), (-.78, 1.14, 1.165, .012))]
    tc.half_loft(g, up, lambda p, s, t: P.beak, cap0=.0, cap1=.01)
    lo = [tc.prof((z, yb), (z, yt), [(0, 0), (.4, w), (1, 0)])
          for z, yb, yt, w in ((-.62, 1.1, 1.135, .05), (-.69, 1.11, 1.135, .034), (-.74, 1.118, 1.134, .01))]
    tc.half_loft(g, lo, lambda p, s, t: P.beakd, cap0=.0, cap1=.01)
    comb(g, P, comb_k)
    # Wattle: two small red wedges below the beak.
    for s in (1, -1):
        tb.column(g, [(1.115, .028 * wattle_k, -.6, .018, .03), (1.115 - .065 * wattle_len, .03 * wattle_k, -.58, .022, .035),
                      (1.115 - .135 * wattle_len, .025 * wattle_k, -.57, .012, .02)], P.red, s, cap0=.0, cap1=.01)
    for s in (1, -1):
        tb.eye(g, (.165, 1.2, -.52), (1, .05, -.3), .042, s, P.ring, P.black, P.glint)
    return g


# --------------------------------------------------------------------------- wing, tail
def build_wing(s, P=HEN):
    g = cr.Geo()
    # Wing base: a rounded shoulder block lying on the flank, the pivot sits inside.
    st = [(-.30, .98, .72, .2, .33), (-.15, 1.0, .62, .2, .385), (.05, .94, .55, .22, .39), (.25, .86, .56, .24, .35),
          (.38, .8, .62, .25, .31)]
    rings = []
    for z, yt, yb, xi, xo in st:
        h = yt - yb
        rings.append([Vector((xi, yb, z)), Vector((xo - .03, yb + .2 * h, z)), Vector((xo, yb + .65 * h, z)),
                      Vector((xo - .05, yt, z)), Vector((xi + .02, yt, z)), Vector((xi, yb + .6 * h, z))])
    tc.loft(g, rings, lambda p, i, t: P.wing if i in (2, 3, 4) else P.wing2, s, cap0=.02, cap1=.02)
    # Layered feather clumps, thick and pointed, from the shoulder to the tip.
    rows = [([(.33, .93, -.2), (.4, .88, -.05), (.42, .8, .12), (.39, .72, .3)], (.1, .13, .11), P.wing),
            ([(.33, .83, -.12), (.4, .76, .05), (.42, .67, .22), (.38, .6, .4)], (.1, .13, .1), P.wing2),
            ([(.31, .75, .0), (.38, .68, .16), (.4, .6, .32), (.36, .53, .5)], (.09, .11, .09), P.tip)]
    for pts, widths, mat in rows:
        tc.clump(g, pts, widths, .04, (1, .15, 0), mat, s)
    return g


def build_tail(P=HEN, fan=None):
    g = cr.Geo()
    tc.half_loft(g, [tc.prof((.28, .78), (.28, .98), [(0, 0), (.4, .1), (.8, .09), (1, 0)]),
                     tc.prof((.46, .8), (.46, 1.04), [(0, 0), (.4, .13), (.8, .11), (1, 0)]),
                     tc.prof((.58, .86), (.6, 1.06), [(0, 0), (.4, .1), (.8, .08), (1, 0)])],
                 lambda p, s, t: P.tail, cap0=.04, cap1=.03)
    # Upright fan: the middle clump is the tallest, the outer ones lower and wider apart; each side mirrored.
    fan = fan or [((0, 1.0, .44), (0, 1.4, .68), (.09, .11, .1), P.tail2, 0), ((.05, .98, .44), (.12, 1.34, .72), (.09, .1, .08), P.tail, 1),
                  ((.08, .94, .44), (.22, 1.22, .76), (.08, .09, .08), P.tail2, 1), ((.1, .9, .42), (.3, 1.08, .74), (.07, .08, .07), P.tail3, 1)]
    for a, b, widths, mat, mirrored in fan:
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2 + .03, (a[2] + b[2]) / 2 + .02)
        for s in ((1, -1) if mirrored else (1,)):
            tc.clump(g, [a, mid, b], widths[:2], .04, (b[0] - a[0] + .2, 0, -1), mat, s)
    return g


# --------------------------------------------------------------------------- legs
def build_upper_leg(s, P=HEN):
    """Thigh with a fluffy drumstick and the shank down to just below the ankle."""
    g = cr.Geo()
    thigh = [(.68, .05, .27, -.12, .21), (.55, .08, .29, -.1, .21), (.44, .1, .26, -.06, .19), (.36, .115, .21, -.01, .165)]
    tb.column(g, [(y, (x0 + x1) / 2, (z0 + z1) / 2, (x1 - x0) / 2, (z1 - z0) / 2) for y, x0, x1, z0, z1 in thigh], P.body, s,
              cap1=0, colour=lambda p, i, t: P.flank if i in (5, 6, 7) else P.body)
    tb.column(g, [(.4, .15, .08, .04, .04), (.3, .15, .1, .036, .036), (.2, .15, .1, .034, .034), (.15, .15, .1, .034, .034)], P.leg,
              s, cap1=.0)
    return g


def build_foot(s, P=HEN):
    g = cr.Geo()
    tb.column(g, [(.32, .15, .1, .034, .034), (.2, .15, .1, .034, .034), (.08, .15, .1, .04, .04)], P.leg, s, cap1=.0)
    x = .15
    base = (x, 0, .1)
    for dx, dz in ((-.07, -.15), (0, -.18), (.07, -.15)):
        tb.toe(g, base, (x + dx, 0, .1 + dz), .026, .045, P.leg, s)
    tb.toe(g, base, (x, 0, .1 + .09), .022, .04, P.leg, s)
    tc.loft(g, [tb.hexring(.07, x, .1, .04, .04), tb.hexring(.0, x, .1, .07, .07)], lambda p, i, t: P.leg, s, cap0=0, cap1=0)
    return g


def build_all():
    return {"Body": build_body(), "Neck": build_neck(), "Head": build_head(), "Tail": build_tail(),
            "Wing_L": build_wing(-1), "Wing_R": build_wing(1), "UpperLeg_L": build_upper_leg(-1),
            "UpperLeg_R": build_upper_leg(1), "Foot_L": build_foot(-1), "Foot_R": build_foot(1)}


SPECIES = bc.Bird(
    name="Hen", asset_id="eldoria-creatures-hen-toy-v1",
    description="Hen in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/hen.py",
    joints=bc.joints(ROOT_POS, NECK, HEAD_J, TAIL, WING, HIP, ANKLE), build_all=build_all,
    root_box={"sizeStuds": [0.7, 0.66, 1.0], "centreStuds": [0, 0.66, 0]}, hip_height=0.33, ball_radius=0.02,
    height_range=(1.3, 1.65), max_tris=3000, max_total=3000, min_tris=60, max_materials=12,
    colour_zones={"body": "ToyHen_White, ToyHen_Cream flank and wing layers, ToyHen_Shade belly and feather tips",
                  "head": "ToyHen_Red comb and wattle, ToyHen_Beak beak, ToyHen_Leg legs, ToyHen_Black eyes"},
)

if __name__ == "__main__":
    tb.check_pivots("hen", SPECIES)
    tb.run(SPECIES, "toy/hen.py")
