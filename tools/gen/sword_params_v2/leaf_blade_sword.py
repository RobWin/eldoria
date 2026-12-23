"""E01 Leaf-blade sword (Silverwood elf): slender leaf-shaped blade (widest in the upper third) with a shallow fuller,
silver guard with curled/swept quillons, green leather grip, leaf-shaped silver pommel. Param file for
tools/gen/build_sword_set_v2.py (origin at the lead hand, hands one-and-a-half)."""

ASSET_ID = "eldoria-weapon-leaf-blade-sword-v3"
RECIPE_K = 0.9


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        # pale steel: lower roughness + cool, light edge/key colours; the albedo base itself stays <= 140 (gate)
        "Sword | steel": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            steel, base="#80868E", shade="#5A5F67", edgeColour="#C7CBCF", keyColour="#E4E6E4", key=0.08,
            coolColour="#4A5568", rough=0.36, roughVar=0.08, scratches=0.14, scratchColour="#D4D8DC")),
        "Sword | silver": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            steel, base="#8C9096", shade="#62666E", edgeColour="#D2D5D8", cavityColour="#3A3D44", keyColour="#ECEDEA",
            coolColour="#505A6C", key=0.10, rough=0.34, roughVar=0.08, scratches=0.10, scratchColour="#DDE0E3")),
        "Sword | leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#33502C", shade="#162610", edgeColour="#5C7A4A", cavityColour="#0A1406", keyColour="#7E9B62",
            coolColour="#1C2A24", wrapPitch=0.011, wrapDark=0.85, rough=0.78)),
    }


PARAM = dict(
    id=ASSET_ID, name="Leaf-blade sword", arsenalId="E01", total=1.204, lengthTargetStuds=4.30, recipeScaleK=RECIPE_K,
    itemId="leaf_blade_sword", weaponType="sword", hands="oneAndHalf", edge="-Y",
    wearOverlay="silver guard/pommel and pale steel blade would carry tarnish/edge wear, the green leather grip wear. "
                "UNVERIFIED, spec field only, no overlay implemented (single-layer UV, base maps baked clean)",
    testStatus="stage 3d'-2 pre-run checks (commands actually run, results): stylua --check src tests scripts = exit 0; lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. Not run: luau-lsp analyze, selene, rojo build, native Studio tests (no src/ change).",
    droppedOrNotModelled=["emission / glow", "engraving / leaf etching on the blade", "individual wire wrap or stitch geometry",
                          "quillon finials beyond the curl", "fuller ends are plain linear ramps (no rounded run-out)"],
    mats=("Sword | steel", "Sword | silver", "Sword | leather"),
    roles=dict(blade="Sword | steel", guard="Sword | silver", grip="Sword | leather", pommel="Sword | silver"),
    originY=0.205,  # lead hand: just below the guard (measured from the pommel end)
    pommel=dict(kind="leaf", sides=12, xscale=0.55,
                profile=((0.0, 0.0), (0.006, 0.0092), (0.016, 0.0175), (0.027, 0.0215), (0.037, 0.0182), (0.046, 0.0125),
                         (0.052, 0.0100))),
    grip=dict(y0=0.046, y1=0.2035, sides=8, xscale=0.84,
              profile=((0.0, 0.0090), (0.020, 0.0112), (0.070, 0.0124), (0.120, 0.0122), (0.158, 0.0112))),
    guard=dict(style="curled", y0=0.2035, y1=0.2215, chamfer=0.0014, step=0.0045,
               # quillon path from the centre: (arc length m, heading change rad); heading 0 = outward, + = toward the tip
               segs=((0.026, 0.0), (0.040, 0.32), (0.030, 0.95), (0.026, 1.65)),
               # (arc length from the centre, half width X, half height along the path normal)
               profile=((0.0, 0.0092, 0.0090), (0.030, 0.0082, 0.0082), (0.070, 0.0064, 0.0066), (0.110, 0.0044, 0.0052),
                        (0.122, 0.0036, 0.0040))),
    blade=dict(section="hex", y0=0.2125, tip=1.204, bevelFrac=0.30,
               # blade-local stations (y from the guard centre); the leaf swell peaks at 0.66 of a 0.99 m blade (stronger swell in iteration 2)
               half=((0.0, 0.0086), (0.10, 0.0092), (0.22, 0.0125), (0.40, 0.0185), (0.58, 0.0226), (0.66, 0.0238),
                     (0.74, 0.0226), (0.83, 0.0192), (0.90, 0.0142), (0.945, 0.0088), (0.978, 0.0040)),
               thick=((0.0, 0.0040), (0.50, 0.0037), (0.95, 0.0024)),
               fuller=dict(y0=0.034, y1=0.480, ramp=0.006, depth=0.0008, halfFrac=0.20, floorFrac=0.45)),
    icon=dict(spin=90.0, tilt=38.0),
)
