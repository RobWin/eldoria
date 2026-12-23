"""H03 Bastard sword: tapered blade with a central ridge (octagonal section), brass crossguard, long two-handed
leather grip, welded-torus ring pommel. Param file for tools/gen/build_sword_set.py (origin at the lead hand)."""

ASSET_ID = "eldoria-weapon-bastard-sword-v3"
RECIPE_K = 0.9


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        "Sword | steel": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            steel, base="#767A81", shade="#50545C", edgeColour="#B9B7B0", keyColour="#E6D8C2", key=0.08,
            rough=0.42, roughVar=0.10, scratches=0.18, scratchColour="#C8CCD0")),
        "Sword | brass": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            steel, base="#8C6C2C", shade="#5A3F16", edgeColour="#C9A55A", cavityColour="#2A1C08", keyColour="#E8CE92",
            coolColour="#3A3020", key=0.10, rough=0.42, roughVar=0.12, scratches=0.18, scratchColour="#D8BC7A",
            scratchRough=0.12)),
        "Sword | leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#3A2618", shade="#1C1109", edgeColour="#6A4A30", cavityColour="#0E0804", keyColour="#8A6240",
            coolColour="#241E2C", wrapPitch=0.011, wrapDark=0.85, rough=0.78)),
    }


PARAM = dict(
    id=ASSET_ID, name="Bastard sword", arsenalId="H03", total=1.204, recipeScaleK=RECIPE_K,
    mats=("Sword | steel", "Sword | brass", "Sword | leather"),
    roles=dict(blade="Sword | steel", guard="Sword | brass", grip="Sword | leather", pommel="Sword | brass"),
    originY=0.215,  # lead hand: just below the guard, measured from the pommel end
    pommel=dict(kind="ring", y0=0.0, big=0.0195, small=0.0055, nu=16, nv=8,
                neck=((0.047, 0.0075), (0.057, 0.0095), (0.068, 0.0110))),
    grip=dict(y0=0.062, y1=0.246, sides=8, xscale=0.84,
              profile=((0.0, 0.0108), (0.025, 0.0122), (0.070, 0.0132), (0.130, 0.0126), (0.184, 0.0118))),
    guard=dict(y0=0.246, y1=0.264, chamfer=0.0016,
               profile=((-0.115, 0.0052, 0.0072), (-0.108, 0.0066, 0.0088), (-0.050, 0.0076, 0.0092),
                        (0.0, 0.0080, 0.0092), (0.050, 0.0076, 0.0092), (0.108, 0.0066, 0.0088),
                        (0.115, 0.0052, 0.0072))),
    blade=dict(section="ridge", y0=0.254, tip=1.204, bevelFrac=0.0, ridgeFrac=0.70, shoulderFrac=0.62,
               half=((0.0, 0.0310), (0.40, 0.0260), (0.70, 0.0185), (0.85, 0.0115), (0.91, 0.0050)),
               thick=((0.0, 0.0054), (0.60, 0.0044), (0.91, 0.0030))),
    icon=dict(spin=90.0, tilt=38.0),
)
