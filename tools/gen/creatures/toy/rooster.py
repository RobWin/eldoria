"""Rooster in the faceted low-poly toy style: 10 rigid parts on the current rooster rig, SAMPLE, not in the game.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/rooster.py -- --out <file>.blend --spec <scratch>.json [--report FILE]

Pivots, part names, joint order and rootBox equal assets/specs/creatures-rooster-v1.json (checked on every run). The
current rooster is the hen layout scaled by 1.25, so this one is the toy hen (hen.py) scaled the same way, with a big
comb, long wattles, gold neck and saddle hackles, a dark green breast and an arched sickle tail in the colours of the
current rooster. There is no design sheet for it. Base animal only, no accessory. Procedural, own work.
"""
import sys
from pathlib import Path
from types import SimpleNamespace

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import hen as H  # noqa: E402

tb, tc, bc, wc, cr, cc, V = H.tb, H.tc, H.bc, H.wc, H.cr, H.cc, H.V
K = 1.25

cc.PALETTE.update({
    "ToyRooster_Coat": ((146, 52, 30), 0.0, 0.85),  # mahogany back and wings
    "ToyRooster_CoatLight": ((176, 76, 38), 0.0, 0.85),
    "ToyRooster_Gold": ((236, 150, 40), 0.0, 0.8),  # hackles
    "ToyRooster_GoldLight": ((248, 186, 70), 0.0, 0.8),
    "ToyRooster_Dark": ((30, 58, 50), 0.0, 0.6),  # breast, tail
    "ToyRooster_Green": ((46, 100, 82), 0.0, 0.6),  # tail sheen
    "ToyRooster_Red": ((208, 40, 36), 0.0, 0.7),
    "ToyRooster_RedDark": ((160, 28, 32), 0.0, 0.7),
    "ToyRooster_Beak": ((238, 176, 56), 0.0, 0.7),
    "ToyRooster_BeakDark": ((210, 142, 42), 0.0, 0.7),
    "ToyRooster_Leg": ((228, 168, 52), 0.0, 0.7),
    "ToyRooster_Black": ((18, 14, 16), 0.0, 0.45),
    "ToyRooster_Glint": ((255, 255, 255), 0.0, 0.4),
    "ToyRooster_Ring": ((250, 226, 170), 0.0, 0.85),
})
R = SimpleNamespace(body="ToyRooster_Coat", flank="ToyRooster_CoatLight", belly="ToyRooster_Dark", breast="ToyRooster_Dark",
                    neck="ToyRooster_Gold", throat="ToyRooster_GoldLight", head="ToyRooster_Gold", wing="ToyRooster_Coat",
                    wing2="ToyRooster_CoatLight", tip="ToyRooster_Dark", tail="ToyRooster_Dark", tail2="ToyRooster_Green",
                    tail3="ToyRooster_Coat", red="ToyRooster_Red", redd="ToyRooster_RedDark", beak="ToyRooster_Beak",
                    beakd="ToyRooster_BeakDark", leg="ToyRooster_Leg", black="ToyRooster_Black", glint="ToyRooster_Glint",
                    ring="ToyRooster_Ring")
GOLD, GOLDL = "ToyRooster_Gold", "ToyRooster_GoldLight"

# Pivots of assets/specs/creatures-rooster-v1.json = hen pivots x 1.25.
ROOT_POS = tuple(K * x for x in H.ROOT_POS)
NECK, HEAD_J, TAIL = (tuple(K * x for x in p) for p in (H.NECK, H.HEAD_J, H.TAIL))
WING, HIP, ANKLE = (tuple(K * x for x in p) for p in (H.WING, H.HIP, H.ANKLE))


def build_body():
    g = H.build_body(R)
    # Saddle hackles: gold clumps flowing back over the rump, one outer and one inner pair.
    for s in (1, -1):
        tc.clump(g, [(.14, 1.02, .0), (.25, .98, .15), (.33, .88, .3), (.35, .74, .42)], (.08, .11, .1), .045, (1, .3, 0), GOLD, s)
        tc.clump(g, [(.06, 1.04, .12), (.14, 1.02, .28), (.2, .94, .42), (.2, .82, .52)], (.07, .1, .08), .04, (1, .3, 0), GOLDL, s)
    return g


def build_neck():
    g = H.build_neck(R)
    # Hackle mantle: gold clumps over the nape and shoulders, outer pair first, the middle one on top.
    for s in (1, -1):
        tc.clump(g, [(.1, 1.14, -.46), (.2, 1.02, -.38), (.3, .9, -.3), (.34, .76, -.22)], (.08, .11, .1), .05, (1, 0, 0), GOLD, s)
        tc.clump(g, [(.1, 1.1, -.5), (.2, .96, -.48), (.27, .82, -.44), (.28, .68, -.38)], (.07, .1, .09), .05, (1, 0, 0), GOLDL, s)
    tc.clump(g, [(0, 1.18, -.4), (0, 1.04, -.3), (0, .9, -.2), (0, .76, -.1)], (.09, .12, .1), .05, (0, 0, -1), GOLDL)
    return g


def build_tail():
    g = cr.Geo()
    tc.half_loft(g, [tc.prof((.28, .78), (.28, .98), [(0, 0), (.4, .1), (.8, .09), (1, 0)]),
                     tc.prof((.46, .8), (.46, 1.04), [(0, 0), (.4, .13), (.8, .11), (1, 0)]),
                     tc.prof((.58, .86), (.6, 1.06), [(0, 0), (.4, .1), (.8, .08), (1, 0)])],
                 lambda p, s, t: R.tail, cap0=.04, cap1=.03)
    # Short coverts in mahogany, then the arched sickles: the long middle pair on top, shorter ones below.
    for s in (1, -1):
        tc.clump(g, [(.06, .96, .46), (.16, 1.12, .66), (.22, 1.1, .84), (.22, .98, .94)], (.08, .09, .07), .05, (1, 0, 0), R.tail3, s)
        tc.clump(g, [(.04, 1.0, .48), (.1, 1.34, .68), (.16, 1.58, .98), (.17, 1.56, 1.26)], (.1, .12, .09), .05, (1, 0, 0), R.tail2, s)
        tc.clump(g, [(.02, 1.02, .5), (.04, 1.4, .62), (.07, 1.66, .84), (.08, 1.74, 1.14), (.07, 1.62, 1.4)],
                 (.1, .13, .11, .08), .05, (1, 0, 0), R.tail, s)
    return g


def build_all():
    out = {"Body": build_body(), "Neck": build_neck(), "Head": H.build_head(R, 2.0, 1.6, 1.8), "Tail": build_tail(),
           "Wing_L": H.build_wing(-1, R), "Wing_R": H.build_wing(1, R), "UpperLeg_L": H.build_upper_leg(-1, R),
           "UpperLeg_R": H.build_upper_leg(1, R), "Foot_L": H.build_foot(-1, R), "Foot_R": H.build_foot(1, R)}
    return {k: tb.scale_geo(g, K) for k, g in out.items()}


SPECIES = bc.Bird(
    name="Rooster", asset_id="eldoria-creatures-rooster-toy-v1",
    description="Rooster in the faceted low-poly toy style (sample): flat shaded, flat colours, base animal",
    generator_rel="tools/gen/creatures/toy/rooster.py",
    joints=bc.joints(ROOT_POS, NECK, HEAD_J, TAIL, WING, HIP, ANKLE), build_all=build_all,
    root_box={"sizeStuds": [0.875, 0.825, 1.25], "centreStuds": [0, 0.825, 0]}, hip_height=0.4125, ball_radius=0.025,
    height_range=(1.9, 2.5), max_tris=3000, max_total=3000, min_tris=60, max_materials=12,
    colour_zones={"body": "ToyRooster_Coat back and wings, ToyRooster_Dark breast and belly, ToyRooster_Green tail sheen",
                  "hackles": "ToyRooster_Gold and ToyRooster_GoldLight head, neck and saddle feathers",
                  "head": "ToyRooster_Red comb and wattles, ToyRooster_Beak beak, ToyRooster_Leg legs"},
)

if __name__ == "__main__":
    tb.check_pivots("rooster", SPECIES)
    tb.run(SPECIES, "toy/rooster.py")
