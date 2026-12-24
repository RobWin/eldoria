"""D02 Dwarf short sword (batch S2): stubby, nearly parallel-sided blade with a short convex triangular tip (flat
hexagonal section), flat bronze bar guard, round bronze disc pommel, leather grip. Param file for
tools/gen/build_sword_set_v2.py (one-handed). The rune inlay of the dwarf look is NOT expressible by the core (recipe
features: wrap/hammer/grain/rust/pits/streak/gradient/scratches; one material per role): listed in droppedOrNotModelled.
Tip rule (AMENDMENTS 31): last half y >= last thick y; the union stations are the half stations; narrowing rate from the
widest station to the apex is non-decreasing."""

ASSET_ID = "eldoria-weapon-dwarf-shortsword-v3"
RECIPE_K = 0.85


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    steel = sr(T["Neutral | steel"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        # blade: dark iron, flat normal texels (no hammer/pits/rust); flat=True needed for the flat-texel check
        "Sword | stub iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            iron, base="#4E4B49", shade="#343230", rust=False, pits=False, hammer=False, gradient=False,
            rough=0.42, roughVar=0.10, scratches=0.10, scratchColour="#A8A39C")),
        # flat bar guard and round pommel: bronze
        "Sword | stub bronze": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            steel, base="#8A6A3A", shade="#5A4122", edgeColour="#D2AE6A", cavityColour="#2E2010", keyColour="#F0D8A0",
            coolColour="#4A3A28", key=0.08, rough=0.40, roughVar=0.12, scratches=0.10, scratchColour="#E6C888")),
        "Sword | stub leather": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#4A2E1C", shade="#22140B", edgeColour="#7A5638", cavityColour="#120A05", keyColour="#946844",
            coolColour="#241E2C", wrapPitch=0.013, wrapDark=0.85, rough=0.78)),
    }


PARAM = dict(
    id=ASSET_ID, name="Dwarf short sword", arsenalId="D02", total=0.812, lengthTargetStuds=2.90, recipeScaleK=RECIPE_K,
    itemId="dwarf_shortsword", weaponType="sword", hands="one", edge="-Y",
    wearOverlay="dark iron blade would carry rust/edge wear, bronze guard and pommel tarnish, leather grip wear. "
                "UNVERIFIED, spec field only, no overlay implemented (single-layer UV; the base maps are baked "
                "without rust, wear is only the light edge/scratch wear of the recipes)",
    testStatus="batch S2 pre-run checks (commands actually run, results): stylua --check src tests scripts = exit 0; "
               "lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run "
               "tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. mise run "
               "test:assets was NOT run (not runnable: mise too old). Not run: luau-lsp analyze, selene, rojo build, "
               "native Studio tests (no src/ change).",
    droppedOrNotModelled=["rune inlay (not expressible: the core has one material per role and no inlay feature; "
                          "dropped, not a stop)", "emission / glow", "engraving", "individual wrap or stitch geometry",
                          "the pommel is a flat round disc, not a sphere"],
    mats=("Sword | stub iron", "Sword | stub bronze", "Sword | stub leather"),
    roles=dict(blade="Sword | stub iron", guard="Sword | stub bronze", grip="Sword | stub leather",
               pommel="Sword | stub bronze"),
    originY=0.065,
    pommel=dict(kind="disc", y0=0.0, y1=0.024, radius=0.030, sides=16),
    grip=dict(y0=0.024, y1=0.108, sides=8, xscale=0.90,
              profile=((0.0, 0.0120), (0.014, 0.0135), (0.043, 0.0142), (0.072, 0.0135), (0.084, 0.0125))),
    guard=dict(y0=0.108, y1=0.124, chamfer=0.0015,
               profile=((-0.074, 0.0070, 0.0075), (-0.068, 0.0090, 0.0090), (-0.038, 0.0100, 0.0095),
                        (0.0, 0.0105, 0.0095), (0.038, 0.0100, 0.0095), (0.068, 0.0090, 0.0090),
                        (0.074, 0.0070, 0.0075))),
    # blade local length tip - y0 = 0.700; narrowing rates over the union stations (widest 0.30): 0.0023, 0.0438,
    # 0.2444, 0.400, apex 0.520 (non-decreasing, convex tip)
    blade=dict(section="hex", y0=0.112, tip=0.812, bevelFrac=0.30,
               half=((0.0, 0.0380), (0.30, 0.0400), (0.52, 0.0395), (0.60, 0.0360), (0.645, 0.0250), (0.675, 0.0130)),
               thick=((0.0, 0.0055), (0.52, 0.0050), (0.675, 0.0032))),
    icon=dict(spin=90.0, tilt=38.0),
)
