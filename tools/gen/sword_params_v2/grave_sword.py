"""U01 Undead rusted grave sword (batch S5): long slim straight blade (flat hexagonal section, near-parallel flanks), grey
iron under heavy brown rust and pits as colour/roughness noise only, a WIDE thin symmetric bar crossguard (half-span
0.150 m, H02 0.090, H03 0.115, G01 0.060), a tattered grey-brown cloth wrap grip and a disc pommel; one-and-a-half
handed (grip 0.17 m >= 0.15 m, origin at the lead hand 0.03 m below the grip top). Param file for
tools/gen/build_sword_set_v2.py. Blade-local length L = tip - y0 = 0.923 m. Shape rules (AMENDMENTS 31/36): the widest
half-width (0.0270 at 0.37 = 40.1 % of L) is a unique maximum; half-width at 80 % of L (0.738) is about 87 % of the max
(H02 75.4 %, H03 50.6 %); last half y (0.90) >= last thick y (0.90); thick is linear; the narrowing rates over the union
stations (= the half stations) from the widest station to the apex are non-decreasing: 0.0065, 0.0143, 0.0438, 0.120,
0.233, apex 0.304 (apex at 0.923)."""

ASSET_ID = "eldoria-weapon-undead-grave-sword-v3"
RECIPE_K = 0.9


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    return {
        # blade: grey iron, heavy brown rust and pits. Rust/pits change only colour and roughness (lib:250-280). The lib
        # rust defaults (#5A2A14/#8A4A22) would pull the median under 58, so the rust colours and the base are lighter.
        "Sword | grave iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            iron, base="#64605A", shade="#524E48", edgeColour="#A8A49A", cavityColour="#2E2822", keyColour="#A8A090",
            coolColour="#4A4C50", hammer=False, gradient=False, rust=True, pits=True, rustColour="#8A5E3C",
            rustColour2="#A47850", rustLo=0.40, rustHi=0.55, rustStrength=0.85, rough=0.55, roughVar=0.18,
            scratches=0.05, scratchColour="#B0ACA4")),
        # guard: browner, more heavily rusted iron
        "Sword | grave guard": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            iron, base="#6A5A4E", shade="#4A3E34", edgeColour="#9A8C7C", cavityColour="#281E16", keyColour="#8E8070",
            coolColour="#3E3C3C", hammer=False, gradient=False, rust=True, pits=True, rustColour="#7C5232",
            rustColour2="#98704A", rustLo=0.38, rustHi=0.52, rustStrength=0.90, rough=0.58, roughVar=0.14,
            scratches=0.0)),
        # tattered grave cloth: grey-brown, all six hide colours overridden
        "Sword | grave cloth": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#665E50", shade="#322E26", edgeColour="#847C6A", cavityColour="#12100C", keyColour="#9A917C",
            coolColour="#26262A", wrapPitch=0.014, wrapDark=0.90, rough=0.90)),
        # disc pommel: dull grey rusty iron (not named steel: no median gate)
        "Sword | grave pommel": dict(metalness=1.0, bevel=0.0020, flat=False, recipe=dv(
            iron, base="#58544E", shade="#3E3A34", edgeColour="#8A8678", cavityColour="#241E18", keyColour="#8A8274",
            coolColour="#3A3C40", hammer=False, gradient=False, rust=True, pits=True, rustColour="#7A5434",
            rustColour2="#946C46", rustLo=0.44, rustHi=0.58, rustStrength=0.75, rough=0.56, roughVar=0.14,
            scratches=0.0)),
    }


PARAM = dict(
    id=ASSET_ID, name="Rusted grave sword", arsenalId="U01", total=1.12, lengthTargetStuds=4.00, recipeScaleK=RECIPE_K,
    itemId="undead_grave_sword", weaponType="sword", hands="oneAndHalf", edge="-Y",
    wearOverlay="the grey iron blade, guard and pommel already carry heavy baked rust and pits (colour/roughness noise "
                "only, metalness stays binary; NOT baked clean); a heavier rust/wear tint overlay would use the "
                "single-layer UV, the grey-brown cloth wrap would take dirt. UNVERIFIED, spec field only, no overlay implemented",
    testStatus="batch S5 pre-run checks (commands actually run in this run, results): stylua --check src tests scripts = exit 0; "
               "lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run "
               "tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. mise run "
               "test:assets was NOT run (not runnable: mise too old). Not run: luau-lsp analyze, selene, rojo build, "
               "native Studio tests (no src/ change).",
    droppedOrNotModelled=["broken tip, chips and notches in the edge", "tatters and fraying of the cloth as geometry "
                          "(the wrap is colour/texture only)", "asymmetry of blade and guard (the core is mirror-symmetric)",
                          "rust is colour/roughness noise only (no rust material, no geometry pitting, normals flat)",
                          "emission / glow", "cold tint beyond the baked colours", "individual wrap or stitch geometry"],
    mats=("Sword | grave iron", "Sword | grave guard", "Sword | grave cloth", "Sword | grave pommel"),
    roles=dict(blade="Sword | grave iron", guard="Sword | grave guard", grip="Sword | grave cloth",
               pommel="Sword | grave pommel"),
    originY=0.158,  # lead hand: 0.03 m below the grip top (grip y1 0.188), measured from the pommel end
    pommel=dict(kind="disc", y0=0.0, y1=0.018, radius=0.024, sides=12),
    grip=dict(y0=0.018, y1=0.188, sides=8, xscale=0.84,
              profile=((0.0, 0.0105), (0.025, 0.0122), (0.085, 0.0130), (0.140, 0.0124), (0.170, 0.0114))),
    guard=dict(y0=0.188, y1=0.205, chamfer=0.0015,
               profile=((-0.150, 0.0050, 0.0068), (-0.142, 0.0062, 0.0082), (-0.060, 0.0072, 0.0088),
                        (0.0, 0.0078, 0.0090), (0.060, 0.0072, 0.0088), (0.142, 0.0062, 0.0082),
                        (0.150, 0.0050, 0.0068))),
    blade=dict(section="hex", y0=0.197, tip=1.120, bevelFrac=0.30,
               half=((0.0, 0.0225), (0.18, 0.0250), (0.37, 0.0270), (0.60, 0.0255), (0.74, 0.0235), (0.82, 0.0200),
                     (0.87, 0.0140), (0.90, 0.0070)),
               thick=((0.0, 0.0042), (0.90, 0.0028))),
    icon=dict(spin=90.0, tilt=38.0),
)
