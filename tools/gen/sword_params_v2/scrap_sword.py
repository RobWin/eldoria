"""G01 Goblin scrap sword (batch S4): crude short scrap-iron blade (flat hexagonal section) whose width wobbles in
the lower half and is widest in the upper part (a taper-heavy, uneven look), rusty brown iron with heavy rust and pits
as colour/roughness noise only, a symmetric bar guard cut from a different piece of scrap, a rag-wrapped grip in dull
green and a small disc pommel; one-handed. Param file for tools/gen/build_sword_set_v2.py. Blade-local length
L = tip - y0 = 0.610 m. Shape rules (AMENDMENTS 31/35): the widest half-width (0.0340 at 0.40 = 65.6 % of L) is a unique
maximum, the root half-width is 70.6 % of it, last half y (0.585) >= last thick y (0.585), thick is linear, and the
narrowing rates over the union stations (= the half stations) from the widest station to the apex are non-decreasing:
0.015, 0.109, 0.383, apex 0.600."""

ASSET_ID = "eldoria-weapon-goblin-scrap-sword-v3"
RECIPE_K = 0.85


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        # blade: rusty brown scrap iron. The lib rust defaults (#5A2A14/#8A4A22) would push the median under 58, so the
        # rust colours, shade and base are lighter. Rust/pits change only colour and roughness (lib:250-280).
        "Sword | scrap iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            iron, base="#7A5A44", shade="#6A4C38", edgeColour="#A88E78", cavityColour="#3C2A1E", keyColour="#A8896E",
            coolColour="#4A4038", hammer=False, gradient=False, rust=True, pits=True, rustColour="#8E5A34",
            rustColour2="#A8744A", rustLo=0.40, rustHi=0.54, rustStrength=0.85, rough=0.52, roughVar=0.18,
            scratches=0.06, scratchColour="#B0A090")),
        # guard: a different, greyer piece of scrap, also rusty
        "Sword | scrap guard": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            iron, base="#6C6054", shade="#4A4036", edgeColour="#9A8C7E", cavityColour="#2E241C", keyColour="#8E8070",
            coolColour="#3A3C40", hammer=False, gradient=False, rust=True, pits=True, rustColour="#7C4E2C",
            rustColour2="#9A6A40", rustLo=0.44, rustHi=0.58, rustStrength=0.80, rough=0.56, roughVar=0.14,
            scratches=0.0)),
        # rag wrap: dull green cloth, all six hide colours overridden (the default key #C9925A browns the green)
        "Sword | scrap rag": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#5A6A3A", shade="#2E381C", edgeColour="#7E8C58", cavityColour="#10160A", keyColour="#8C9A62",
            coolColour="#1E2E26", wrapPitch=0.016, wrapDark=0.85, rough=0.88)),
        # small pommel: dull yellowish scrap metal (not named steel: no median gate)
        "Sword | scrap pommel": dict(metalness=1.0, bevel=0.0020, flat=False, recipe=dv(
            iron, base="#8A7648", shade="#5E4E2C", edgeColour="#B8A472", cavityColour="#3A2E18", keyColour="#B09C68",
            coolColour="#443C30", hammer=False, gradient=False, rust=True, pits=True, rustColour="#7A5A30",
            rustColour2="#98743C", rustLo=0.50, rustHi=0.62, rustStrength=0.6, rough=0.50, roughVar=0.14,
            scratches=0.0)),
    }


PARAM = dict(
    id=ASSET_ID, name="Goblin scrap sword", arsenalId="G01", total=0.728, lengthTargetStuds=2.60, recipeScaleK=RECIPE_K,
    itemId="goblin_scrap_sword", weaponType="sword", hands="one", edge="-Y",
    wearOverlay="the rusty brown blade, guard and pommel already carry heavy baked rust and pits (colour/roughness noise "
                "only, metalness stays binary; NOT baked clean); a heavier rust/wear tint overlay would use the "
                "single-layer UV, the green rag wrap would take dirt. UNVERIFIED, spec field only, no overlay implemented",
    testStatus="batch S4 pre-run checks (commands actually run in this run, results): stylua --check src tests scripts = exit 0; "
               "lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run "
               "tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. mise run "
               "test:assets was NOT run (not runnable: mise too old). Not run: luau-lsp analyze, selene, rojo build, "
               "native Studio tests (no src/ change).",
    droppedOrNotModelled=["bend (the core blade is straight)", "nails and wire (no geometry for them)",
                          "chips and notches in the edge", "asymmetry of blade and guard (the core is mirror-symmetric; the "
                          "guard asymmetry option was not used because it contradicts the spec's edge note)",
                          "rust is colour/roughness noise only (no rust material, no geometry pitting, normals flat)",
                          "emission / glow", "individual rag or stitch geometry"],
    mats=("Sword | scrap iron", "Sword | scrap guard", "Sword | scrap rag", "Sword | scrap pommel"),
    roles=dict(blade="Sword | scrap iron", guard="Sword | scrap guard", grip="Sword | scrap rag",
               pommel="Sword | scrap pommel"),
    originY=0.070,
    pommel=dict(kind="disc", y0=0.0, y1=0.018, radius=0.022, sides=10),
    grip=dict(y0=0.018, y1=0.118, sides=8, xscale=0.90,
              profile=((0.0, 0.0120), (0.012, 0.0135), (0.050, 0.0143), (0.088, 0.0136), (0.100, 0.0125))),
    guard=dict(y0=0.118, y1=0.134, chamfer=0.0015,
               profile=((-0.060, 0.0070, 0.0075), (-0.054, 0.0085, 0.0085), (0.0, 0.0095, 0.0090),
                        (0.054, 0.0085, 0.0085), (0.060, 0.0070, 0.0075))),
    blade=dict(section="hex", y0=0.118, tip=0.728, bevelFrac=0.30,
               half=((0.0, 0.0240), (0.10, 0.0285), (0.21, 0.0265), (0.30, 0.0310), (0.40, 0.0340), (0.50, 0.0325),
                     (0.555, 0.0265), (0.585, 0.0150)),
               thick=((0.0, 0.0055), (0.585, 0.0040))),
    icon=dict(spin=90.0, tilt=38.0),
)
