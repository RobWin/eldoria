"""H10 Battle axe - DRAFT, --mesh-only only (never baked in stage 3c): broad crescent head, banded haft, two hands.
Exercises a larger head on tools/gen/build_axe_set.py. Lengths in metres from the butt end (y) or along the bit axis."""

ASSET_ID = "eldoria-weapon-battle-axe-v3"
RECIPE_K = 0.9


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    bone = sr(T["Ashlands | bone"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        "Axe | steel": dict(metalness=1.0, bevel=0.0026, flat=True, recipe=dv(
            steel, base="#767A81", shade="#50545C", edgeColour="#B9B7B0", keyColour="#E6D8C2", key=0.08,
            rough=0.42, roughVar=0.10, scratches=0.18, scratchColour="#C8CCD0")),
        "Axe | iron": dict(metalness=1.0, bevel=0.0024, flat=False, recipe=dv(
            iron, rust=False, pits=False, rough=0.46, roughVar=0.14, scratches=0.0)),
        "Axe | wood": dict(metalness=0.0, bevel=0.0020, flat=False, recipe=dv(
            bone, base="#7A5A38", shade="#52391F", edgeColour="#A88660", cavityColour="#24160A", keyColour="#C9A878",
            coolColour="#3A3440", streakColour="#4E3720", streak=0.5, key=0.12, rough=0.72, roughVar=0.10)),
        "Axe | leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#3A2618", shade="#1C1109", edgeColour="#6A4A30", cavityColour="#0E0804", keyColour="#8A6240",
            coolColour="#241E2C", wrapPitch=0.011, wrapDark=0.85, rough=0.78)),
    }


PARAM = dict(
    id=ASSET_ID, name="Battle axe", arsenalId="H10", lengthTargetStuds=3.80, recipeScaleK=RECIPE_K,
    hands=2, edgeSign=-1,
    wearOverlay="DRAFT: steel head would carry rust/edge wear, iron bands rust, wood haft and leather grip wear. UNVERIFIED",
    mats=("Axe | steel", "Axe | wood", "Axe | iron", "Axe | leather"),
    roles=dict(head="Axe | steel", haft="Axe | wood", grip="Axe | leather", band="Axe | iron"),
    originY=0.250, gripBand=(0.120, 0.400),
    bands=(("grip", 0.120, 0.400, 0.0012), ("band", 0.430, 0.455, 0.0016), ("band", 0.560, 0.585, 0.0016),
           ("band", 0.700, 0.725, 0.0016), ("band", 0.850, 0.885, 0.0018)),
    haft=dict(sides=10, xscale=0.82,
              profile=((0.0, 0.0160), (0.005, 0.0180), (0.025, 0.0195), (0.060, 0.0170), (0.150, 0.0150),
                       (0.600, 0.0145), (0.850, 0.0160), (0.900, 0.0190), (0.960, 0.0195), (1.061, 0.0185),
                       (1.064, 0.0150))),
    head=dict(yc=0.915, stations=(
        (-0.035, 0.030, -0.030, 0.02000), (-0.010, 0.032, -0.032, 0.02000), (0.030, 0.040, -0.040, 0.02000),
        (0.070, 0.070, -0.075, 0.01473), (0.115, 0.110, -0.115, 0.00880), (0.150, 0.135, -0.140, 0.00420),
        (0.162, 0.125, -0.130, 0.00200), (0.170, 0.070, -0.075, 0.00060))),
    icon=dict(spin=90.0, tilt=38.0),
)
