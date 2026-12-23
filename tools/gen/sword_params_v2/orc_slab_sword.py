"""O01 Orc slab sword (batch S3): long straight broad slab blade (flat hexagonal section, thick, parallel sides, short
convex chisel tip), blackened iron with rust and pits as colour/roughness noise only, NO real guard: the core has no
"none" guard (v2 bar | curled), so a minimal bar collar is used whose Z half-span (0.040 m) is <= the blade root half
width (0.044 m); small bone disc pommel (the core has no "none" pommel); bone/hide wrap grip, two-handed. Param file for
tools/gen/build_sword_set_v2.py. Tip rule (AMENDMENTS 31): last half y >= last thick y; the union stations are the half
stations; narrowing rate from the widest station to the apex is non-decreasing."""

ASSET_ID = "eldoria-weapon-orc-slab-sword-v3"
RECIPE_K = 0.85


def materials(h):
    sr, dv, T = h["scale_recipe"], h["derive"], h["TABLE"]
    iron = sr(T["Ashlands | iron"]["recipe"], RECIPE_K)
    hide = sr(T["Ashlands | hide"]["recipe"], RECIPE_K)
    bone = sr(T["Ashlands | bone"]["recipe"], RECIPE_K)
    return {
        # blade: blackened iron; rust/pits only change colour and roughness (lib:250-280), flat normal texels
        "Sword | slab iron": dict(metalness=1.0, bevel=0.0024, flat=True, recipe=dv(
            iron, base="#454342", shade="#2B2927", hammer=False, gradient=False, rust=True, pits=True,
            rustLo=0.48, rustHi=0.60, rustStrength=0.85, rough=0.50, roughVar=0.16, scratches=0.08,
            scratchColour="#8E8983")),
        # minimal collar: heavily rusted iron, browner than the blade
        "Sword | slab collar": dict(metalness=1.0, bevel=0.0022, flat=False, recipe=dv(
            iron, base="#4C3E32", shade="#2C211A", hammer=False, gradient=False, rust=True, pits=True,
            rustLo=0.42, rustHi=0.55, rustStrength=0.95, rough=0.56, roughVar=0.14, scratches=0.0)),
        "Sword | slab hide": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            hide, base="#5A3C26", shade="#2A180C", edgeColour="#8A6444", cavityColour="#140A05", keyColour="#A47850",
            coolColour="#2A2230", wrapPitch=0.017, wrapDark=0.85, rough=0.82)),
        "Sword | slab bone": dict(metalness=0.0, bevel=0.0016, flat=False, recipe=dv(
            bone, base="#CBBE98", shade="#8C7C56", rough=0.62)),
    }


PARAM = dict(
    id=ASSET_ID, name="Orc slab sword", arsenalId="O01", total=1.12, lengthTargetStuds=4.00, recipeScaleK=RECIPE_K,
    itemId="orc_slab_sword", weaponType="sword", hands="two", edge="-Y",
    wearOverlay="the blackened iron blade and collar already carry baked rust patches and pits (colour/roughness noise "
                "only, metalness stays binary; NOT baked clean); a heavier rust/wear tint overlay would use the "
                "single-layer UV, bone and hide would take dirt. UNVERIFIED, spec field only, no overlay implemented",
    testStatus="batch S3 pre-run checks (commands actually run in this run, results): stylua --check src tests scripts = exit 0; "
               "lune run scripts/validate-source-inventory.luau = Source inventory OK (93 Luau files); lune run "
               "tests/run.luau = 869 passed, 0 failed; node --test tests/glb.test.mjs = 5 pass, 0 fail. mise run "
               "test:assets was NOT run (not runnable: mise too old). Not run: luau-lsp analyze, selene, rojo build, "
               "native Studio tests (no src/ change).",
    droppedOrNotModelled=["real guard: the core has no 'none' guard, a minimal bar collar (Z half-span 0.040 m <= blade "
                          "root half width 0.044 m) stands in for the hide tang with no guard",
                          "no 'none' pommel in the core: a small bone disc pommel was added",
                          "rust is colour/roughness noise only (no rust material, no geometry pitting, normals flat)",
                          "emission / glow", "engraving", "individual wrap or stitch geometry", "hide tang itself",
                          "asymmetry, notches, chips and hanging corners (the core blade is mirror-symmetric)"],
    mats=("Sword | slab iron", "Sword | slab collar", "Sword | slab hide", "Sword | slab bone"),
    roles=dict(blade="Sword | slab iron", guard="Sword | slab collar", grip="Sword | slab hide",
               pommel="Sword | slab bone"),
    originY=0.225,
    pommel=dict(kind="disc", y0=0.0, y1=0.018, radius=0.026, sides=12),
    grip=dict(y0=0.018, y1=0.302, sides=8, xscale=0.84,
              profile=((0.0, 0.0125), (0.030, 0.0140), (0.140, 0.0148), (0.250, 0.0142), (0.284, 0.0128))),
    guard=dict(y0=0.302, y1=0.320, chamfer=0.0015,
               profile=((-0.040, 0.0090, 0.0075), (-0.034, 0.0105, 0.0085), (0.0, 0.0115, 0.0090),
                        (0.034, 0.0105, 0.0085), (0.040, 0.0090, 0.0075))),
    # blade local length tip - y0 = 0.812; narrowing rates over the union stations (widest 0.15): 0.0 (to 0.55),
    # 0.030, 0.1286, 0.250, 0.420, apex 0.647 (non-decreasing, convex tip)
    blade=dict(section="hex", y0=0.308, tip=1.120, bevelFrac=0.25,
               half=((0.0, 0.0440), (0.15, 0.0460), (0.55, 0.0460), (0.65, 0.0430), (0.72, 0.0340), (0.77, 0.0215),
                     (0.795, 0.0110)),
               thick=((0.0, 0.0085), (0.55, 0.0080), (0.795, 0.0050))),
    icon=dict(spin=90.0, tilt=38.0),
)
