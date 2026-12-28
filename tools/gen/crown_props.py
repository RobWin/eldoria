"""Crown props (env-crown-prop-*): thirty-two toy-style village and interior props for the Vier Reiche human settlements, built from the owner's
private design sheet (rows "Markt & Handel", "Dekoration & Innenausstattung", "Stadt-Dekoration & Kleinteile") as style reference only:
bed, table, chair, fireplace, barrel, market stall, well, handcart, street lantern, crate stack, goods crate, grain sack, plus the built-only shelf, bookcase, barrel rack, bench, oven, workbench, tool set and bucket, the four village props signpost, shop sign, notice board and hay bales, market table, rope, wall lantern and banner, and the pennant, bunting, stall cover and stall sides. Notes, commands and the review record: docs/CROWN-PROPS.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_props.py -- [--only name,name] [--replace] [--list]
  node tools/assets.mjs prepare env-crown-prop-<name>

Flat-colour toy style like the Crown townhouse kit: no texture, the colour is the vertex attribute Col (sRGB, face cell colour x AO x tint),
material "Crown | flat colour" (white). Authored in studs, z up, floor z = 0. Pivot = middle of the footprint on the floor, front = -Y;
wall props (DEF.PIVOTS): pivot on the back face, the builder returns info["waive"] for the ground centre check.
Geometry only from code; nothing is traced or textured from the sheet. crown_kit*.py is imported read-only.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import bpy  # noqa: F401
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402
from elf_kit_geo import occluder_of  # noqa: E402

import crown_props_defs as DEF  # noqa: E402
from crown_kit_geo import S  # noqa: E402

GEN = "tools/gen/crown_props.py"
NO_OCCLUDER = {"fire", "fire-glow"}
from crown_props_items import BUILDERS  # noqa: E402

# ================================================================ registry
DESC = {
    "bed": "Crown bed: round-edged warm orange-wood single bed with square flat-capped posts, an arched head board panel with a rail, a plank foot board, lower side rails, a high white mattress, a blue blanket hanging over both sides clear of the rails, a white sheet fold and a plump pillow",
    "table": "Crown table: round-edged warm orange-wood table with a flat top (about half as thick as before, small chamfer), four short thick square legs and aprons reaching up to the top",
    "chair": "Crown chair: chunky but slimmer warm orange-wood chair with a seat 0.5 thick, slim legs, two back posts, side stretchers and one broad top board with an open gap below",
    "fireplace": "Crown fireplace: wide and low (8.4 x 4 x 7.2 studs) light grey stone fireplace of small blocks including the sides, one row of flat wide base slabs and one row of flat wide mantel slabs, a tall arched opening framed by a flush arch of separate voussoirs with joints, warm orange lining, large layered flames (separate fire meshes) over coal and logs, short two-tier chimney of small blocks",
    "barrel": "Crown barrel: stubby bright warm-wood stave barrel with a fat bulge, dark stave seams, two narrow blue-grey hoops set towards the ends and a shallow lid in a contrasting lighter wood tone with plank seams inside a rim",
    "market-stall": "Crown market stall: warm-wood posts with a crossbeam, rafters and corner braces under a low shallow pitched blue and white striped canopy (long shallow front slope, short back slope, straight flat stripes, short scalloped valance), over a framed counter with a thick front rail",
    "well": "Crown well: low wide light grey stone ring (diameter about 0.9 of the total height) of three tight block courses with a rim course and dark water, two wooden posts with a gable truss, a blue tiled roof, windlass, rope and a crown-shaped bright golden bucket",
    "handcart": "Crown handcart: warm orange-wood two-wheeled cart with one short thick drawbar, a long framed bed with recessed side boards and corner posts, open towards the drawbar, and two big eight-spoke wheels with a dark tyre and a light metal hub cap",
    "street-lantern": "Crown street lantern: square warm grey-brown metal street lamp with a stepped foot, a chamfered post with a collar, a wide flared glowing orange-yellow glass (separate Neon mesh) between four corner bars, a hipped roof and a ball on top",
    "crate-stack": "Crown crate stack: four closed warm-wood crates with light frames, darker recessed panels and diagonal braces: a big one, a somewhat smaller one in front, a small one on top and a narrow one behind",
    "goods-crate": "Crown goods crate: open warm-wood crate with a thick light rim, corner posts, dark recessed panels and one broad diagonal brace per side, heaped with eleven red, orange and yellow fruits",
    "grain-sack": "Crown grain sack: squat plump light tan cloth sack, widest near the foot, with a pinched folded neck, a thick rolled rim, golden grain inside and two pinched corners at the foot",
    "shelf": "Crown shelf: low open warm-wood shelf with a thick top board, two shelf boards, dark back, full-height side panels between square posts, and three coloured bottles, a flask and a bowl as goods",
    "bookcase": "Crown bookcase: tall open warm-wood bookcase with a thick top board, light front posts, darker side panels, a front base plank, three rows divided by shelf boards with short dividers, a dark back and rows of coloured books",
    "barrel-rack": "Crown barrel rack: two-tier warm-wood rack with four tall corner posts, side beams and front and back rails at two levels, holding two bigger barrels on the top tier and two smaller ones below, lying with their lighter lids to the front",
    "oven": "Crown oven: light grey stone baking oven on two block pillars with a lower alcove holding a heap of dark red to orange embers in front of a dark back, a thick slab, a barrel-vault dome with a rounded back and a ring of separate voussoirs around the arched opening, warm lining, flames over coal and logs (separate fire meshes) and a square chimney at the back",
    "workbench": "Crown workbench: smith's workbench with a thick warm-wood top, four thick legs, side rails and a low shelf with a front rail, an iron anvil with a tapered round horn, a wedge heel, a waisted body and a dark splayed foot on the left of the top, a pair of tongs at the back right and a small wooden toolbox on the floor in front",
    "tool-set": "Crown tool set: two upright garden tools side by side, a spade with a rounded D-grip and a square shovel with a rounded U-grip, round warm orange-wood handles and pink-grey steel blades with tapering sockets",
    "bucket": "Crown bucket: stubby warm-wood stave bucket slightly wider at the top, with dark stave seams, two blue-grey hoops, two raised ear staves at the sides and an open top showing the dark inside",
    "signpost": "Crown signpost: thick square post with a rounded top, an upper arrow board pointing sideways and a shorter lower board with rounded ends, both in light warm wood with iron nail heads",
    "shop-sign": "Crown shop sign: free-standing frame of two warm-wood posts with a top crossbar and foot cross pieces, a dark sign board hanging from two iron straps and a relief beer mug with cream foam and a handle on it",
    "notice-board": "Crown notice board: two thick posts carrying a brown board with a gable top under a log-like roof with rounded ends, a bottom ledge, inner rails and eight cream notes pinned at slight angles (decoration, no quest function)",
    "hay-bales": "Crown hay bales: four squarish bright yellow straw bales in two layers (two large ones below, two smaller ones on top) with soft corners and the bindings as shallow grooves in the same hue",
    "market-table": "Crown market table: low warm-wood table with a thick light top on four square corner legs and dark rails, a cream cloth runner laid across it whose folded ends hang over the front and the back in a point",
    "rope": "Crown rope coil: three loose loops of thick golden-tan twisted rope on top of each other around an open middle, the inner end turned inwards and the outer end coming out on the right and lying across the front",
    "wall-lantern": "Crown wall lantern: wooden wall post with a rounded head on two pegs, a round metal arm with a ball end and a curved brace, and a square flared lantern with a hipped roof hanging from it; its panes have orange rims around a glowing core (separate Neon mesh)",
    "banner": "Crown banner: Crownguard wall banner with a round wooden rod on a wall batten, a rigid royal-blue pointed cloth with a gold border, a light blue-grey sleeve with gold loops around the rod and a golden lion head with a ragged mane",
    "pennant": "Crown pennant: warm-wood pole with a flared foot, collars and a ball finial carrying a blue pointed pennant with a gold rim and a small golden lion head, pointing to the right",
    "bunting": "Crown bunting: light string sagging between two gold end hooks with five hanging triangular pennants in blue, yellow, blue, yellow, blue",
    "stall-cover": "Crown stall cover: red and white striped two-slope market cloth (five stripes) with a scalloped front edge, fitted to the market stall posts and rafters and replacing its blue awning, plus two front posts with a brace each in the separate mesh posts (omitted when used on the stall)",
    "stall-sides": "Crown stall sides: freestanding A-frame wooden rack (two frames of splayed legs, a round top rail with rounded ends, a low back bar) with a cream cloth draped over the rail and a small dark item on top",
    "bench": "Crown bench: long warm-wood bench with a thick light top slab, four stubby square legs set in from the ends, a cross brace at each end and a dark stretcher between the ends",
}


def build(name, replace):
    parts, info = BUILDERS[name]()
    asset_id = DEF.asset_id(name)
    title, size, _sheet, tags, _gw = DEF.ITEMS[name]
    parts = [q for q in parts if q.faces]
    for q in parts:
        if q.tris() > 3000:
            raise SystemExit(f"{asset_id}: mesh {q.name} has {q.tris()} triangles (> 3000), split it")
    total = sum(q.tris() for q in parts)
    if total > 6000 or len(parts) > 4:
        raise SystemExit(f"{asset_id}: {total} triangles in {len(parts)} meshes (limit 6000 in 4 meshes)")
    b = L.Build(asset_id, "Crown Prop " + title, max_tris=3000 * len(parts), xy_tol=0.25,
                props={"eldoria_world": "crown", "eldoria_solid": False, "eldoria_ground_embed": 0.01, "eldoria_kit": "crown props",
                       "eldoria_waive": info.get("waive", "")})
    occ = occluder_of([q for q in parts if q.name not in NO_OCCLUDER])                                                # flames never cast baked AO
    for q in parts:
        o = q.emit(b.a, occ)
        b.module(q.name, [o], (0, 0, 0), (1, 1, 1), "glow" if q.glow else "prop")
    first = parts[0].name
    for nm, sz, loc in info.get("col", []):
        b.col_box(nm, [v * S for v in sz], [v * S for v in loc], first)
    for nm, pts in info.get("hull", []):
        b.col_hull(nm, [Vector(v) * S for v in pts], first)
    extra = dict(description=DESC[name] + ".", generator=GEN, pivot=DEF.pivot(name), max_triangles=3000,
                 notes="Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Notes and review record: docs/CROWN-PROPS.md.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{asset_id}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["maxTriangles"] = 6000                                                                                      # documented per-prop budget (gv_lib.finalize sets a hero budget)
    spec["budgetBasis"] = "at most 3000 triangles per mesh, 6000 per prop, 4 meshes (docs/CROWN-PROPS.md)"
    spec["textures"] = None
    spec["subcategory"] = "prop"
    spec["realm"] = "human"
    spec["targetSizeStuds"] = list(size)
    spec["collision"]["note"] = info.get("note", "")
    spec["front"] = DEF.front(name) + DEF.FRONT_SUFFIX
    spec["colour"] = {
        "method": "flat palette colour per face cell name (tools/gen/crown_props_pal.py registers the `cp ` keys in crown_kit_geo.LIN); vertex colour attribute Col = "
                  "sRGB(colour x simple AO x tint), exported as COLOR_0 (Roblox reads COLOR_0 as sRGB)",
        "material": "Crown | flat colour (white, no texture)", "glowMeshes": [q.name for q in parts if q.glow],
        "palette": sorted({f[1] for q in parts for f in q.faces if f[1]}),
        "studioStatus": DEF.studio_status(name),
    }
    spec["exportVertexColor"] = True
    spec["provenance"] = ("procedural (generated from code; no third-party meshes or textures; the owner's design sheet was used as private style reference only, "
                          "nothing copied, traced or embedded)")
    spec["group"] = "props"
    # NOTE: all thirty-two props in DEF.MODEL_IDS are uploaded and placed in the draft (2026-12-27: seven in v137, five in v141; 2026-12-28: twenty in v161); a rebuild with changed geometry needs a new upload and new ids.
    spec["reviewStatus"] = DEF.review_status(name)
    spec["approval"] = DEF.approval(name)                                                                                  # overrides the gv_lib default
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], total, [(q.name, q.tris()) for q in parts]


def sidecar(name):
    """Create the catalog sidecar once; an existing one carries hand-written review notes and is never touched."""
    asset_id = DEF.asset_id(name)
    title, size, sheet, tags, goes = DEF.ITEMS[name]
    path = L.REPO / "assets/catalog/models" / f"{asset_id}.json"
    if path.exists():
        return
    data = {"id": asset_id, "summary": DESC[name] + ".", "category": "prop", "realms": ["human"],
            "tags": sorted({"crown", "toy", "prop", "village", *tags}), "ids": [],
            "placement": PLACEMENT[name],
            "notes": (f"Pivot, front and collision: assets/specs/{asset_id}.json. Notes: docs/CROWN-PROPS.md (intended replacement for older furniture and town kit items once the "
                      f"owner approves; nothing removed). Built only: not uploaded, not placed. No approval of the design is recorded.")}         # the review record is added by hand, after the review
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


PLACEMENT = {
    "bed": {"ground": "flat floor indoors", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-crown-prop-chair", "env-crown-prop-table"], "avoidWith": ["env-crown-prop-fireplace"]},
    "table": {"ground": "flat floor indoors", "maxSlopeDeg": 3, "clearanceStuds": 3, "goesWith": ["env-crown-prop-chair"]},
    "chair": {"ground": "flat floor indoors", "maxSlopeDeg": 3, "clearanceStuds": 1, "goesWith": ["env-crown-prop-table"]},
    "fireplace": {"ground": "flat floor against a back wall", "maxSlopeDeg": 3, "clearanceStuds": 4, "goesWith": ["env-crown-prop-table", "env-crown-prop-chair"], "avoidWith": ["env-crown-prop-bed"]},
    "barrel": {"ground": "flat ground or floor", "maxSlopeDeg": 15, "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-market-stall", "env-crown-prop-well"]},
    "market-stall": {"ground": "flat paved ground in a village square", "maxSlopeDeg": 5, "clearanceStuds": 4, "goesWith": ["env-crown-prop-barrel"], "density": {"per100x100": 2}},
    "well": {"ground": "flat ground in a village square", "maxSlopeDeg": 5, "clearanceStuds": 4, "goesWith": ["env-crown-prop-barrel", "env-crown-prop-market-stall"], "density": {"per100x100": 1}},
    "handcart": {"ground": "flat ground at a village street or market", "maxSlopeDeg": 5, "clearanceStuds": 3, "goesWith": ["env-crown-prop-crate-stack", "env-crown-prop-grain-sack", "env-crown-prop-market-stall"], "density": {"per100x100": 1}},
    "street-lantern": {"ground": "flat ground beside a street or square", "maxSlopeDeg": 5, "clearanceStuds": 2, "goesWith": ["env-crown-prop-well", "env-crown-prop-market-stall"], "density": {"per100x100": 4}},
    "crate-stack": {"ground": "flat ground or floor", "maxSlopeDeg": 5, "clearanceStuds": 1, "goesWith": ["env-crown-prop-barrel", "env-crown-prop-market-stall", "env-crown-prop-handcart"], "density": {"per100x100": 2}},
    "goods-crate": {"ground": "flat ground or floor", "maxSlopeDeg": 5, "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-market-stall", "env-crown-prop-crate-stack"]},
    "grain-sack": {"ground": "flat ground or floor", "maxSlopeDeg": 10, "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-market-stall", "env-crown-prop-handcart", "env-crown-prop-crate-stack"]},
    "shelf": {"ground": "flat floor indoors against a wall", "maxSlopeDeg": 3, "clearanceStuds": 1.5, "goesWith": ["env-crown-prop-table", "env-crown-prop-bookcase"]},
    "barrel-rack": {"ground": "flat floor indoors against a wall (cellar, inn, store room)", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-crown-prop-barrel", "env-crown-prop-shelf"]},
    "oven": {"ground": "flat floor indoors (kitchen, inn, bakery), back to a wall", "maxSlopeDeg": 3, "clearanceStuds": 3, "goesWith": ["env-crown-prop-table", "env-crown-prop-fireplace"], "avoidWith": ["env-crown-prop-bed"]},
    "workbench": {"ground": "flat floor indoors (smithy, workshop), long side to the room", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-crown-prop-oven", "env-crown-prop-tool-set"]},
    "tool-set": {"ground": "flat floor or soft ground, leaning area near a wall", "maxSlopeDeg": 5, "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-workbench", "env-crown-prop-bucket"]},
    "bucket": {"ground": "flat ground or floor, also beside a well", "maxSlopeDeg": 10, "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-well", "env-crown-prop-tool-set"]},
    "bench": {"ground": "flat floor or ground, indoors or under a roof", "maxSlopeDeg": 5, "clearanceStuds": 1.5, "goesWith": ["env-crown-prop-table"]},
    "signpost": {"ground": "flat or soft ground at a crossroads, village entrance or square", "maxSlopeDeg": 10, "clearanceStuds": 1, "goesWith": ["env-crown-prop-street-lantern", "env-crown-prop-notice-board"], "density": {"per100x100": 1}},
    "shop-sign": {"ground": "flat ground in front of an inn or shop, street side", "maxSlopeDeg": 5, "clearanceStuds": 1, "goesWith": ["env-crown-prop-market-stall", "env-crown-prop-street-lantern"], "density": {"per100x100": 1}},
    "notice-board": {"ground": "flat ground in a village square or at a gate", "maxSlopeDeg": 5, "clearanceStuds": 2, "goesWith": ["env-crown-prop-signpost", "env-crown-prop-well"], "density": {"per100x100": 1}},
    "hay-bales": {"ground": "flat or soft ground near a farm, stable or market", "maxSlopeDeg": 8, "clearanceStuds": 1, "goesWith": ["env-crown-prop-handcart", "env-crown-prop-grain-sack"], "density": {"per100x100": 2}},
    "market-table": {"ground": "flat paved ground at a market or a flat floor", "maxSlopeDeg": 5, "clearanceStuds": 2, "goesWith": ["env-crown-prop-market-stall", "env-crown-prop-goods-crate"], "density": {"per100x100": 2}},
    "rope": {"ground": "flat ground or floor, also beside a well or a cart", "maxSlopeDeg": 10, "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-bucket", "env-crown-prop-barrel"]},
    "wall-lantern": {"ground": "vertical wall, back face on the wall, lowest point at least 8 studs above the walkway", "clearanceStuds": 1, "goesWith": ["env-crown-prop-street-lantern", "env-crown-prop-banner"]},
    "banner": {"ground": "vertical wall, back face on the wall, clear of doors and windows", "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-wall-lantern", "env-crown-prop-notice-board"]},
    "pennant": {"ground": "flat ground at a gate, market or house entrance, pole foot on the ground", "maxSlopeDeg": 8, "clearanceStuds": 1, "goesWith": ["env-crown-prop-banner", "env-crown-prop-bunting"]},
    "bunting": {"ground": "hung between two posts, roofs or houses about 8 studs above the walkway, end hooks 11 studs apart", "clearanceStuds": 1, "goesWith": ["env-crown-prop-pennant", "env-crown-prop-market-stall"]},
    "stall-cover": {"ground": "cloth on the market stall: same pivot as env-crown-prop-market-stall, replaces its awning mesh (hide or omit that mesh); omit the mesh posts when used on the stall, use it with the posts alone on the floor at the stall front post places", "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-market-stall"]},
    "stall-sides": {"ground": "freestanding on flat ground next to a market stall or shop (floor pivot, not stall-fitted)", "maxSlopeDeg": 5, "clearanceStuds": 0.5, "goesWith": ["env-crown-prop-market-stall", "env-crown-prop-market-table"]},
    "bookcase": {"ground": "flat floor indoors against a wall", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-crown-prop-table", "env-crown-prop-chair"]},
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(DEF.asset_id(n) for n in BUILDERS))
        return
    names = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(BUILDERS)
    failed = []
    for n in names:
        n = n.replace(DEF.PREFIX, "")
        try:
            dims, tris, per = build(n, "--replace" in argv)
        except SystemExit as e:
            failed.append(f"{n}: {e}")
            continue
        sidecar(n)
        print("PROP", DEF.asset_id(n), tris, dims, per)
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
