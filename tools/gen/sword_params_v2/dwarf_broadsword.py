"""D01 Dwarf broad sword (batch S1): wide short tapered blade (flat hexagonal section), heavy flat iron bar guard,
bronze round pommel, leather grip. Param file for tools/gen/build_sword_set_v2.py (one-handed). The rune inlay of the
dwarf look is NOT expressible by the core (recipe features: wrap/hammer/grain/rust/pits/streak/gradient/scratches; one
material per role): listed in droppedOrNotModelled."""

ASSET_ID = "eldoria-weapon-dwarf-broadsword-v3"
RECIPE_K = 0.85


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        # blade: dark iron, flat normal texels (no hammer/pits/rust); flat=True needed for the flat-texel check
        "Sword | dark iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            iron, base="#4A4643", shade="#302E2C", rust=False, pits=False, hammer=False, gradient=False,
            rough=0.42, roughVar=0.10, scratches=0.10, scratchColour="#A8A39C")),
        # heavy guard: blackened iron, a bit lighter and rougher than the blade
        "Sword | guard iron": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            iron, base="#3E3B39", shade="#262423", rust=False, pits=False, hammer=False, gradient=False,
            rough=0.48, roughVar=0.14, scratches=0.0)),
        "Sword | bronze": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            steel, base="#8A6A3A", shade="#5A4122", edgeColour="#D2AE6A", cavityColour="#2E2010", keyColour="#F0D8A0",
            coolColour="#4A3A28", key=0.08, rough=0.40, roughVar=0.12, scratches=0.10, scratchColour="#E6C888")),
        "Sword | leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#3A2618", shade="#1C1109", edgeColour="#6A4A30", cavityColour="#0E0804", keyColour="#8A6240",
            coolColour="#241E2C", wrapPitch=0.011, wrapDark=0.85, rough=0.78)),
    }


PARAM = dict(
    id=ASSET_ID, name="Dwarf broad sword", arsenalId="D01", total=0.924, lengthTargetStuds=3.30, recipeScaleK=RECIPE_K,
    itemId="dwarf_broadsword", weaponType="sword", hands="one", edge="-Y",
    wearOverlay="dark iron blade and guard would carry rust/edge wear, bronze pommel tarnish, leather grip wear. "
                "UNVERIFIED, spec field only, no overlay implemented (single-layer UV, base maps baked clean)",
    testStatus="batch S1 pre-run checks (commands actually run, results): stylua --check src tests scripts = exit 0; lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. mise run test:assets was NOT run (not runnable: mise too old). Not run: luau-lsp analyze, selene, rojo build, native Studio tests (no src/ change).",
    droppedOrNotModelled=["rune inlay (not expressible: the core has one material per role and no inlay feature; "
                          "dropped, not a stop)", "emission / glow", "engraving", "individual wrap or stitch geometry"],
    mats=("Sword | dark iron", "Sword | guard iron", "Sword | bronze", "Sword | leather"),
    roles=dict(blade="Sword | dark iron", guard="Sword | guard iron", grip="Sword | leather", pommel="Sword | bronze"),
    originY=0.100,
    pommel=dict(kind="leaf", sides=12, xscale=1.0,
                profile=((0.0, 0.0), (0.004, 0.0110), (0.012, 0.0175), (0.022, 0.0195), (0.031, 0.0150), (0.036, 0.0105))),
    grip=dict(y0=0.032, y1=0.140, sides=8, xscale=0.90,
              profile=((0.0, 0.0105), (0.015, 0.0125), (0.055, 0.0135), (0.090, 0.0128), (0.108, 0.0120))),
    guard=dict(y0=0.140, y1=0.164, chamfer=0.0015,
               profile=((-0.082, 0.0070, 0.0090), (-0.075, 0.0100, 0.0120), (-0.040, 0.0110, 0.0120),
                        (0.0, 0.0120, 0.0120), (0.040, 0.0110, 0.0120), (0.075, 0.0100, 0.0120),
                        (0.082, 0.0070, 0.0090))),
    blade=dict(section="hex", y0=0.152, tip=0.924, bevelFrac=0.30,
               half=((0.0, 0.0340), (0.30, 0.0400), (0.50, 0.0380), (0.60, 0.0310), (0.66, 0.0180), (0.72, 0.0085)),
               thick=((0.0, 0.0050), (0.50, 0.0046), (0.75, 0.0030))),
    icon=dict(spin=90.0, tilt=38.0),
)
