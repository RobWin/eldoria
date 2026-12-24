"""O09 Orc war axe: heavy single-bit head (broad bearded bit, short back spike) of blackened iron on a thick dark haft
with a hide grip wrap and a bone lashing. Param file for tools/gen/build_axe_set.py (one file per axe; hashed into the
spec). Lengths in metres, measured from the butt end (y) or along the bit axis (d, + toward the bit). The back spike
(negative d) is shorter than the bit (edge extreme), as the core's edge assert requires."""

ASSET_ID = "eldoria-weapon-orc-war-axe-v3"
RECIPE_K = 0.9  # war axe (1.09 m, 0.37 m head) vs the cleaver-sized lib recipes


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)  # blackened iron head derives from the steel recipe only
    bone = sr(T["Ashlands | bone"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        "Axe | iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            steel, base="#4A4846", shade="#2F2E2E", edgeColour="#8A8782", cavityColour="#1C1B1B", keyColour="#B8AA98",
            coolColour="#2C303A", key=0.05, rough=0.46, roughVar=0.12, scratches=0.12, scratchColour="#8C8F94")),
        "Axe | wood": dict(metalness=0.0, bevel=0.0018, flat=False, recipe=dv(
            bone, base="#5A4028", shade="#38261A", edgeColour="#8A6C48", cavityColour="#1A1008", keyColour="#B08C5C",
            coolColour="#2E2A34", streakColour="#3A2814", streak=0.5, key=0.10, rough=0.74, roughVar=0.10)),
        "Axe | hide": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#43291A", shade="#1E1109", edgeColour="#725238", cavityColour="#0E0804", keyColour="#8A6240",
            coolColour="#241E2C", wrapPitch=0.012, wrapDark=0.85, rough=0.78)),
        "Axe | bone": dict(metalness=0.0, bevel=0.0014, flat=False, recipe=dv(
            bone, base="#CDBF9C", shade="#8E7E58", rough=0.62)),
    }


PARAM = dict(
    id=ASSET_ID, name="Orc war axe", arsenalId="O09", lengthTargetStuds=3.90, recipeScaleK=RECIPE_K,
    hands=2, edgeSign=-1,
    wearOverlay="iron head (cheeks, bit, beard, back spike) would carry rust, pitting and edge wear; dark wood haft "
                "grime/wear; hide grip wrap and bone lashing wear. UNVERIFIED, spec field only, no overlay implemented",
    mats=("Axe | iron", "Axe | wood", "Axe | hide", "Axe | bone"),
    roles=dict(head="Axe | iron", haft="Axe | wood", grip="Axe | hide", wrap="Axe | bone"),
    originY=0.112,  # 0.40 studs from the butt end, inside the grip band as the hatchet
    gripBand=(0.040, 0.340),
    bands=(("grip", 0.040, 0.340, 0.0014), ("wrap", 0.700, 0.800, 0.0014)),
    haft=dict(sides=10, xscale=0.80,
              profile=((0.0, 0.0165), (0.005, 0.0195), (0.025, 0.0215), (0.060, 0.0185), (0.150, 0.0158),
                       (0.600, 0.0152), (0.800, 0.0160), (0.880, 0.0185), (0.940, 0.0195), (1.040, 0.0190),
                       (1.089, 0.0185), (1.092, 0.0150))),
    # stations (d, ytop, ybot, halfThickness); y relative to the eye centre yc. t is linear in d from d=0.030 to 0.190
    # (planar cheeks); the last two stations are the honed bevel and the edge. d < 0 builds the back spike.
    head=dict(yc=0.945, stations=(
        (-0.155, 0.004, -0.008, 0.00400), (-0.115, 0.016, -0.026, 0.00850), (-0.075, 0.034, -0.050, 0.01500),
        (-0.040, 0.075, -0.080, 0.02150), (-0.020, 0.095, -0.100, 0.02150), (0.030, 0.095, -0.100, 0.02150),
        (0.075, 0.106, -0.130, 0.01672), (0.120, 0.120, -0.175, 0.01194), (0.160, 0.133, -0.215, 0.00769),
        (0.190, 0.137, -0.235, 0.00450), (0.206, 0.128, -0.220, 0.00200), (0.2185, 0.080, -0.145, 0.00060))),
    icon=dict(spin=90.0, tilt=38.0),
)
