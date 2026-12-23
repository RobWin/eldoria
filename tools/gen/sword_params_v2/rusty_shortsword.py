"""G02 Goblin rusty shortsword (batch S6): the shortest goblin straight blade, a narrow near-constant-width stub (flat
hexagonal section, widest half 0.0220 m, root half-width 86.4 % of it) in dark iron-grey corrosion with orange rust spots
and pits as colour/roughness noise only, a small thin symmetric bar guard (half-span 0.055 m), a dull olive-khaki rag
wrap and a small disc pommel; one-handed. Param file for tools/gen/build_sword_set_v2.py. Blade-local length
L = tip - y0 = 0.550 m. Shape rules (AMENDMENTS 31/37): the widest half-width (0.0220 at 0.28 = 50.9 % of L) is a unique
maximum; the root half-width is 86.4 % of it; the half-width at 80 % of L (0.44) is about 91 % of the max; last half y
(0.535) >= last thick y (0.535); thick is linear; the narrowing rates over the union stations (= the half stations) from
the widest station to the apex are non-decreasing: 0.0067, 0.0283, 0.100, 0.233, apex 0.533 (apex at 0.550)."""

ASSET_ID = "eldoria-weapon-goblin-rusty-shortsword-v3"
RECIPE_K = 0.85


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        # blade: dark iron-grey corrosion with orange rust spots. rustLo/rustHi are high (0.50/0.60) so rust stays a spot
        # pattern over grey; the lib rust defaults (#5A2A14/#8A4A22) are overridden by lighter orange. Rust/pits change
        # only colour and roughness (lib:250-280), the normals stay flat.
        "Sword | corroded iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            iron, base="#686664", shade="#545250", edgeColour="#A6A4A0", cavityColour="#2A2622", keyColour="#A09C94",
            coolColour="#4A4C50", hammer=False, gradient=False, rust=True, pits=True, rustColour="#9A5C30",
            rustColour2="#B8743C", rustLo=0.50, rustHi=0.60, rustStrength=0.80, rough=0.52, roughVar=0.18,
            scratches=0.04, scratchColour="#AEAAA4")),
        # guard: a browner, rustier piece of iron
        "Sword | corroded guard": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            iron, base="#5C5450", shade="#403A36", edgeColour="#8E8680", cavityColour="#241C16", keyColour="#80786E",
            coolColour="#3A3C40", hammer=False, gradient=False, rust=True, pits=True, rustColour="#82502C",
            rustColour2="#A06838", rustLo=0.46, rustHi=0.58, rustStrength=0.80, rough=0.56, roughVar=0.14,
            scratches=0.0)),
        # rag wrap: dull olive-khaki cloth, all six hide colours overridden (the default key #C9925A browns it)
        "Sword | khaki rag": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#807A4C", shade="#403C22", edgeColour="#9A925E", cavityColour="#14130A", keyColour="#A8A06A",
            coolColour="#26281E", wrapPitch=0.015, wrapDark=0.85, rough=0.88)),
        # small pommel: dull dark olive-grey metal (not named steel: no median gate)
        "Sword | corroded pommel": dict(metalness=1.0, bevel=0.0020, flat=False, recipe=dv(
            iron, base="#5A5642", shade="#3C3A2C", edgeColour="#8C8868", cavityColour="#221E14", keyColour="#8A8668",
            coolColour="#3A3C40", hammer=False, gradient=False, rust=True, pits=True, rustColour="#7A5230",
            rustColour2="#96683A", rustLo=0.48, rustHi=0.60, rustStrength=0.60, rough=0.50, roughVar=0.14,
            scratches=0.0)),
    }


PARAM = dict(
    id=ASSET_ID, name="Goblin rusty shortsword", arsenalId="G02", total=0.672, lengthTargetStuds=2.40,
    recipeScaleK=RECIPE_K, itemId="goblin_rusty_shortsword", weaponType="sword", hands="one", edge="-Y",
    wearOverlay="the dark iron-grey blade, guard and pommel already carry baked rust spots and pits (colour/roughness "
                "noise only, metalness stays binary; NOT baked clean); a heavier rust/wear tint overlay would use the "
                "single-layer UV, the khaki rag wrap would take dirt. UNVERIFIED, spec field only, no overlay implemented",
    testStatus="batch S6 pre-run checks (commands actually run in this run, results): stylua --check src tests scripts = exit 0; "
               "lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run "
               "tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. mise run "
               "test:assets was NOT run (not runnable: mise too old). Not run: luau-lsp analyze, selene, rojo build, "
               "native Studio tests (no src/ change).",
    droppedOrNotModelled=["bend (the core blade is straight)", "chips and notches in the edge",
                          "corrosion holes as geometry", "asymmetry of blade and guard (the core is mirror-symmetric)",
                          "rust is colour/roughness noise only (no rust material, no geometry pitting, normals flat)",
                          "emission / glow", "individual rag or stitch geometry"],
    mats=("Sword | corroded iron", "Sword | corroded guard", "Sword | khaki rag", "Sword | corroded pommel"),
    roles=dict(blade="Sword | corroded iron", guard="Sword | corroded guard", grip="Sword | khaki rag",
               pommel="Sword | corroded pommel"),
    originY=0.086,  # 0.03 m below the grip top (grip y1 0.116), measured from the pommel end
    pommel=dict(kind="disc", y0=0.0, y1=0.016, radius=0.020, sides=12),
    grip=dict(y0=0.016, y1=0.116, sides=8, xscale=0.90,
              profile=((0.0, 0.0115), (0.012, 0.0128), (0.050, 0.0135), (0.088, 0.0130), (0.100, 0.0118))),
    guard=dict(y0=0.116, y1=0.130, chamfer=0.0015,
               profile=((-0.055, 0.0065, 0.0070), (-0.049, 0.0080, 0.0080), (0.0, 0.0090, 0.0085),
                        (0.049, 0.0080, 0.0080), (0.055, 0.0065, 0.0070))),
    blade=dict(section="hex", y0=0.122, tip=0.672, bevelFrac=0.30,
               half=((0.0, 0.0190), (0.14, 0.0205), (0.28, 0.0220), (0.40, 0.0212), (0.46, 0.0195), (0.505, 0.0150),
                     (0.535, 0.0080)),
               thick=((0.0, 0.0050), (0.535, 0.0042))),
    icon=dict(spin=90.0, tilt=38.0),
)
