"""E02 Elven shortsword (DRAFT, mesh-only in stage 3d'-1, never baked): short slim leaf-shaped blade, simple silver guard
with short swept quillons, green leather wrap, round (leaf-style lathe) pommel. Param file for
tools/gen/build_sword_set_v2.py (one-handed)."""

ASSET_ID = "eldoria-weapon-elven-shortsword-v3"
RECIPE_K = 0.8


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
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
    id=ASSET_ID, name="Elven shortsword", arsenalId="E02", total=0.868, lengthTargetStuds=3.10, recipeScaleK=RECIPE_K,
    itemId="elven_shortsword", weaponType="sword", hands="one", edge="-Y",
    wearOverlay="DRAFT: silver guard/pommel and pale steel blade tarnish/edge wear, green wrap wear. UNVERIFIED, spec field only",
    testStatus="stage 3d'-2 pre-run checks (commands actually run, results): stylua --check src tests scripts = exit 0; lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. Not run: luau-lsp analyze, selene, rojo build, native Studio tests (no src/ change).",
    droppedOrNotModelled=["DRAFT: mesh-only in stage 3d'-1, never baked", "emission / glow", "engraving"],
    mats=("Sword | steel", "Sword | silver", "Sword | leather"),
    roles=dict(blade="Sword | steel", guard="Sword | silver", grip="Sword | leather", pommel="Sword | silver"),
    originY=0.115,
    pommel=dict(kind="leaf", sides=12, xscale=0.90,
                profile=((0.0, 0.0), (0.004, 0.0090), (0.012, 0.0145), (0.022, 0.0150), (0.030, 0.0100), (0.034, 0.0085))),
    grip=dict(y0=0.030, y1=0.1275, sides=8, xscale=0.84,
              profile=((0.0, 0.0090), (0.015, 0.0108), (0.050, 0.0118), (0.080, 0.0112), (0.0975, 0.0105))),
    guard=dict(style="curled", y0=0.1275, y1=0.1445, chamfer=0.0013, step=0.0045,
               segs=((0.022, 0.0), (0.030, 0.25), (0.024, 0.70)),
               profile=((0.0, 0.0085, 0.0085), (0.025, 0.0075, 0.0076), (0.055, 0.0058, 0.0060), (0.076, 0.0042, 0.0046))),
    blade=dict(section="hex", y0=0.136, tip=0.868, bevelFrac=0.30,
               half=((0.0, 0.0100), (0.08, 0.0104), (0.18, 0.0134), (0.30, 0.0164), (0.44, 0.0182), (0.50, 0.0184),
                     (0.56, 0.0178), (0.63, 0.0152), (0.69, 0.0108), (0.715, 0.0056)),
               thick=((0.0, 0.0036), (0.40, 0.0033), (0.72, 0.0022))),
    icon=dict(spin=90.0, tilt=38.0),
)
