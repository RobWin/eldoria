"""H02 Arming sword: plain narrow blade (flat hexagonal section), simple iron crossguard, dark leather wrap,
small iron disc pommel. Param file for tools/gen/build_sword_set.py (one file per sword; hashed into the spec)."""

ASSET_ID = "eldoria-weapon-arming-sword-v3"
RECIPE_K = 0.85  # sword (1.04 m) vs cleaver (1.25 m) feature scale


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        "Sword | steel": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            steel, base="#767A81", shade="#50545C", edgeColour="#B9B7B0", keyColour="#E6D8C2", key=0.08,
            rough=0.42, roughVar=0.10, scratches=0.18, scratchColour="#C8CCD0")),
        "Sword | iron": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            iron, rust=False, pits=False, rough=0.46, roughVar=0.14, scratches=0.0)),
        "Sword | leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#3A2618", shade="#1C1109", edgeColour="#6A4A30", cavityColour="#0E0804", keyColour="#8A6240",
            coolColour="#241E2C", wrapPitch=0.011, wrapDark=0.85, rough=0.78)),
    }


PARAM = dict(
    id=ASSET_ID, name="Arming sword", arsenalId="H02", total=1.036, recipeScaleK=RECIPE_K,
    mats=("Sword | steel", "Sword | iron", "Sword | leather"),
    roles=dict(blade="Sword | steel", guard="Sword | iron", grip="Sword | leather", pommel="Sword | iron"),
    pommel=dict(kind="disc", y0=0.0, y1=0.018, radius=0.021, sides=12),
    grip=dict(y0=0.018, y1=0.138, sides=8, xscale=0.82,
              profile=((0.0, 0.0112), (0.020, 0.0128), (0.060, 0.0138), (0.100, 0.0128), (0.120, 0.0116))),
    guard=dict(y0=0.138, y1=0.156, chamfer=0.0015,
               profile=((-0.090, 0.0050, 0.0070), (-0.084, 0.0062, 0.0085), (-0.040, 0.0070, 0.0090),
                        (0.0, 0.0075, 0.0090), (0.040, 0.0070, 0.0090), (0.084, 0.0062, 0.0085),
                        (0.090, 0.0050, 0.0070))),
    blade=dict(section="hex", y0=0.146, tip=1.036, bevelFrac=0.30,
               half=((0.0, 0.0180), (0.45, 0.0165), (0.70, 0.0140), (0.80, 0.0105), (0.85, 0.0060)),
               thick=((0.0, 0.0038), (0.50, 0.0034), (0.85, 0.0024))),
    icon=dict(spin=90.0, tilt=38.0),
)
