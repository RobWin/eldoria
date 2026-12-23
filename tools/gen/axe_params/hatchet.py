"""H08 Hatchet: small steel head (planar cheeks, arc bit, small beard) on a short ash haft with a leather grip band.
Param file for tools/gen/build_axe_set.py (one file per axe; hashed into the spec). Lengths in metres, measured from
the butt end (y) or along the bit axis (d, + toward the bit)."""

ASSET_ID = "eldoria-weapon-hatchet-v3"
RECIPE_K = 0.6  # hatchet (0.78 m, 0.15 m head) vs cleaver (1.25 m) feature scale


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    bone = sr(T["Ashlands | bone"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        "Axe | steel": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            steel, base="#767A81", shade="#50545C", edgeColour="#B9B7B0", keyColour="#E6D8C2", key=0.08,
            rough=0.42, roughVar=0.10, scratches=0.18, scratchColour="#C8CCD0")),
        "Axe | wood": dict(metalness=0.0, bevel=0.0018, flat=False, recipe=dv(
            bone, base="#8C6A43", shade="#5E4228", edgeColour="#B79568", cavityColour="#2A1A0C", keyColour="#D9B88A",
            coolColour="#3A3440", streakColour="#4E3720", streak=0.5, key=0.12, rough=0.72, roughVar=0.10)),
        "Axe | leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#3A2618", shade="#1C1109", edgeColour="#6A4A30", cavityColour="#0E0804", keyColour="#8A6240",
            coolColour="#241E2C", wrapPitch=0.011, wrapDark=0.85, rough=0.78)),
    }


PARAM = dict(
    id=ASSET_ID, name="Hatchet", arsenalId="H08", lengthTargetStuds=2.80, recipeScaleK=RECIPE_K,
    hands=1, edgeSign=-1,
    wearOverlay="steel head (cheeks, bit, beard) would carry rust/edge wear; wood haft grime/wear; leather grip band "
                "wear. UNVERIFIED, spec field only, no overlay implemented",
    mats=("Axe | steel", "Axe | wood", "Axe | leather"),
    roles=dict(head="Axe | steel", haft="Axe | wood", grip="Axe | leather"),
    originY=0.112,  # 0.40 studs from the butt end (2.80 - 0.40 = 2.40 prototype reach)
    gripBand=(0.040, 0.190),
    bands=(("grip", 0.040, 0.190, 0.0012),),
    haft=dict(sides=10, xscale=0.80,
              profile=((0.0, 0.0150), (0.004, 0.0170), (0.020, 0.0185), (0.045, 0.0165), (0.120, 0.0140),
                       (0.400, 0.0136), (0.600, 0.0148), (0.660, 0.0163), (0.710, 0.0165), (0.781, 0.0160),
                       (0.784, 0.0135))),
    # stations (d, ytop, ybot, halfThickness); y relative to the eye centre yc. t is linear in d from d=0.020 to 0.112
    # (planar cheeks); the last three stations are the honed bevel and the edge.
    head=dict(yc=0.720, stations=(
        (-0.026, 0.020, -0.020, 0.01700), (-0.005, 0.021, -0.021, 0.01700), (0.020, 0.023, -0.026, 0.01700),
        (0.060, 0.032, -0.042, 0.01092), (0.100, 0.046, -0.062, 0.00484), (0.112, 0.050, -0.070, 0.00302),
        (0.1185, 0.040, -0.052, 0.00120), (0.1235, 0.016, -0.022, 0.00050))),
    icon=dict(spin=90.0, tilt=38.0),
)
