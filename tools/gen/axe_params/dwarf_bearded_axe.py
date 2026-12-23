"""D08 Dwarf bearded axe: classic bearded head (blunt poll, no back spike, a long beard hanging far below the bit) of dark
iron on a dark wood haft with a hide grip wrap and iron bands. Param file for tools/gen/build_axe_set.py (one file per
axe; hashed into the spec). Lengths in metres, measured from the butt end (y) or along the bit axis (d, + toward the
bit; d < 0 is the poll). The poll (negative d) is kept short, so the bit is the longest end as the core's edge assert
requires; the beard is built as steeply negative lower y at positive d stations (no undercut is possible in the loft)."""

ASSET_ID = "eldoria-weapon-dwarf-bearded-axe-v3"
RECIPE_K = 0.9  # axe-sized (1.04 m, 0.29 m head) vs the cleaver-sized lib recipes


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)  # head and bands derive from the steel recipe only
    bone = sr(T["Ashlands | bone"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        "Axe | iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            steel, base="#4C4A48", shade="#313030", edgeColour="#8F8B85", cavityColour="#1C1B1B", keyColour="#B8AA98",
            coolColour="#2C303A", key=0.05, rough=0.44, roughVar=0.12, scratches=0.10, scratchColour="#8C8F94")),
        "Axe | wood": dict(metalness=0.0, bevel=0.0018, flat=False, recipe=dv(
            bone, base="#4A3322", shade="#2E2016", edgeColour="#7A5E40", cavityColour="#150D07", keyColour="#A07C50",
            coolColour="#2E2A34", streakColour="#34240F", streak=0.5, key=0.10, rough=0.74, roughVar=0.10)),
        "Axe | hide": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#43291A", shade="#1E1109", edgeColour="#725238", cavityColour="#0E0804", keyColour="#8A6240",
            coolColour="#241E2C", wrapPitch=0.012, wrapDark=0.85, rough=0.78)),
        "Axe | band": dict(metalness=1.0, bevel=0.0020, flat=False, recipe=dv(
            steel, base="#5E5C5B", shade="#3C3B3C", edgeColour="#A6A29A", cavityColour="#1F1E1F", keyColour="#B8AA98",
            coolColour="#2C303A", key=0.05, rough=0.40, roughVar=0.12, scratches=0.08, scratchColour="#8C8F94")),
    }


PARAM = dict(
    id=ASSET_ID, name="Dwarf bearded axe", arsenalId="D08", lengthTargetStuds=3.70, recipeScaleK=RECIPE_K,
    hands=2, edgeSign=-1,  # hands=2 is a PREDICTION; WeaponGrips.luau:26-27 records the owner decision "axe is one-handed"
    wearOverlay="iron head (cheeks, bit, beard, poll) and the iron bands would carry rust, pitting and edge wear; dark "
                "wood haft grime/wear; hide grip wrap wear. UNVERIFIED, spec field only, no overlay implemented",
    mats=("Axe | iron", "Axe | wood", "Axe | hide", "Axe | band"),
    roles=dict(head="Axe | iron", haft="Axe | wood", grip="Axe | hide", band="Axe | band"),
    originY=0.112,  # 0.40 studs from the butt end, inside the grip band as the hatchet
    gripBand=(0.040, 0.340),
    bands=(("grip", 0.040, 0.340, 0.0014), ("band", 0.400, 0.428, 0.0018), ("band", 0.520, 0.548, 0.0018),
           ("band", 0.640, 0.668, 0.0018), ("band", 0.725, 0.753, 0.0018)),
    haft=dict(sides=10, xscale=0.82,
              profile=((0.0, 0.0165), (0.005, 0.0195), (0.025, 0.0215), (0.060, 0.0185), (0.150, 0.0156),
                       (0.600, 0.0148), (0.760, 0.0158), (0.830, 0.0182), (0.900, 0.0194), (0.990, 0.0190),
                       (1.033, 0.0185), (1.036, 0.0150))),
    # stations (d, ytop, ybot, halfThickness); y relative to the eye centre yc. t is linear in d from d=0.030 to 0.190
    # (planar cheeks). d < 0 is the short poll (<= 0.04). The beard drops from d=0.030 on, clear of the band shells
    # (radius about 0.022), the last two stations are the honed bevel and the edge.
    head=dict(yc=0.900, stations=(
        (-0.040, 0.070, -0.080, 0.01950), (-0.020, 0.085, -0.095, 0.02050), (0.030, 0.085, -0.095, 0.02050),
        (0.055, 0.090, -0.170, 0.01800), (0.095, 0.100, -0.235, 0.01400), (0.140, 0.110, -0.270, 0.00950),
        (0.190, 0.115, -0.290, 0.00450), (0.206, 0.108, -0.275, 0.00200), (0.2185, 0.065, -0.195, 0.00060))),
    icon=dict(spin=90.0, tilt=38.0),
)
