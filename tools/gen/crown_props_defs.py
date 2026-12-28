"""Item table and plan fit of the Crown props (env-crown-prop-*). Pure Python, no bpy.

  py -I tools/gen/crown_props_defs.py --check     fireplace fits the Crown townhouse main room (exit 1 on error)

Units: studs; x east, y north, z up. Every prop has its front at -Y and its pivot at the middle of its
footprint on the floor, except the wall props in PIVOTS (pivot on the back face).
The generator (crown_props.py), the tests (tests/crown-props.test.mjs) and this check share these numbers.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_layout as LY  # noqa: E402  (bpy-free, read-only)

PREFIX = "env-crown-prop-"
FRONT_SUFFIX = "; static geometry, no animation, anchored"
PIVOT = "middle of the footprint on the floor (x = y = 0, z = 0 is the lowest point); front = -Y in Blender (glTF +Z)"
WALL_PIVOT = "on the back face against the wall (y = 0 in Blender, glTF min z = 0), x = 0 in the middle, z = 0 is the lowest point; front = -Y in Blender (glTF +Z), away from the wall"
# props with another pivot than PIVOT; their builder has to waive the ground centre check (info["waive"], see WALL_WAIVE in crown_props_items.py)
POLE_PIVOT = "foot of the pole on the floor (x = y = 0, z = 0 is the lowest point); the pennant points to +X, so the pivot is off the middle of the bounding box on purpose; front = -Y in Blender (glTF +Z)"
HANG_PIVOT = "middle of the line between the two end hooks (x = y = 0, z = 0 in Blender is the top of the hooks); everything hangs below it, so the lowest point is below 0 on purpose; front = -Y in Blender (glTF +Z)"
STALL_PIVOT = "same as env-crown-prop-market-stall: x = y = 0 in the middle of the stall footprint, z = 0 is the stall floor; the cloth floats above z = 0 on purpose (about 5 studs up) while the separate mesh posts reach z = 0 in that frame; front = -Y in Blender (glTF +Z)"
PIVOTS = {"wall-lantern": WALL_PIVOT, "banner": WALL_PIVOT, "pennant": POLE_PIVOT, "bunting": HANG_PIVOT, "stall-cover": STALL_PIVOT}
FRONT = "-Y in Blender (+Z in glTF): bed foot, chair seat front, fireplace opening, market stall counter, well gable side faces +/-X"

# name: (title, target size w x d x h in studs, sheet label, tags, goesWith)
ITEMS = {
    "bed": ("Bed", (4.6, 8.0, 3.0), "Bett (einfach)", ("furniture", "bed", "interior", "bedroom"), ("env-crown-prop-chair", "env-crown-prop-table")),
    "table": ("Table", (6.0, 4.0, 2.8), "Tisch", ("furniture", "table", "interior"), ("env-crown-prop-chair",)),
    "chair": ("Chair", (2.4, 2.4, 4.1), "Stuhl", ("furniture", "chair", "interior"), ("env-crown-prop-table",)),
    "fireplace": ("Fireplace", (8.4, 4.0, 7.2), "Kamin", ("furniture", "fireplace", "hearth", "interior", "stone"), ("env-crown-prop-table", "env-crown-prop-bed")),
    "barrel": ("Barrel", (2.8, 2.8, 3.1), "Fass", ("barrel", "storage", "market", "outdoor"), ("env-crown-prop-market-stall",)),
    "market-stall": ("Market stall", (10.0, 6.0, 7.8), "Marktstand", ("market", "stall", "trade", "outdoor"), ("env-crown-prop-barrel",)),
    "well": ("Well", (8.0, 8.0, 8.7), "Brunnen", ("well", "village", "water", "outdoor"), ("env-crown-prop-barrel", "env-crown-prop-market-stall")),
    "handcart": ("Handcart", (8.0, 4.0, 3.9), "Wagen (Handkarren)", ("cart", "transport", "market", "outdoor"), ("env-crown-prop-crate-stack", "env-crown-prop-grain-sack")),
    "street-lantern": ("Street lantern", (2.1, 2.1, 10.0), "Laterne (Straße)", ("lantern", "lamp", "light", "street", "outdoor"), ("env-crown-prop-well",)),
    "crate-stack": ("Crate stack", (5.2, 4.2, 5.0), "Kistenstapel", ("crate", "storage", "market", "outdoor"), ("env-crown-prop-barrel", "env-crown-prop-market-stall")),
    "goods-crate": ("Goods crate", (3.0, 3.0, 2.8), "Warenkiste (offen)", ("crate", "fruit", "food", "market", "outdoor"), ("env-crown-prop-market-stall",)),
    "grain-sack": ("Grain sack", (2.6, 2.2, 2.2), "Sack (Getreide)", ("sack", "grain", "storage", "market"), ("env-crown-prop-market-stall", "env-crown-prop-handcart")),
    "shelf": ("Shelf", (3.4, 1.5, 3.8), "Regal", ("furniture", "shelf", "storage", "interior"), ("env-crown-prop-table", "env-crown-prop-bookcase")),
    "barrel-rack": ("Barrel rack", (5.4, 2.8, 5.2), "Lagerregal (Fässer)", ("furniture", "rack", "barrel", "storage", "interior"), ("env-crown-prop-barrel", "env-crown-prop-shelf")),
    "bench": ("Bench", (6.4, 1.9, 2.1), "Bank", ("furniture", "bench", "seat", "interior"), ("env-crown-prop-table",)),
    "oven": ("Oven", (7.0, 5.0, 6.4), "Ofen (Backofen)", ("furniture", "oven", "hearth", "fire", "interior", "stone"), ("env-crown-prop-fireplace", "env-crown-prop-table")),
    "workbench": ("Workbench", (7.0, 3.9, 4.85), "Werkbank (Schmied)", ("furniture", "workbench", "smith", "anvil", "interior"), ("env-crown-prop-oven", "env-crown-prop-tool-set")),
    "tool-set": ("Tool set", (3.2, 0.4, 5.8), "Werkzeug-Set (Variante)", ("tool", "spade", "shovel", "smith", "interior"), ("env-crown-prop-workbench", "env-crown-prop-bucket")),
    "bucket": ("Bucket", (2.4, 2.4, 2.45), "Eimer", ("bucket", "container", "wood", "well", "interior"), ("env-crown-prop-well", "env-crown-prop-tool-set")),
    "signpost": ("Signpost", (3.9, 0.87, 6.4), "Wegweiser (Schild)", ("signpost", "sign", "street", "village", "outdoor"), ("env-crown-prop-street-lantern", "env-crown-prop-notice-board")),
    "shop-sign": ("Shop sign", (5.0, 0.8, 5.3), "Ladenschild (Variante)", ("sign", "shop", "tavern", "street", "village", "outdoor"), ("env-crown-prop-market-stall", "env-crown-prop-street-lantern")),
    "notice-board": ("Notice board", (6.3, 0.9, 5.0), "Anschlagtafel (Quest)", ("notice", "board", "sign", "village", "outdoor"), ("env-crown-prop-well", "env-crown-prop-signpost")),
    "hay-bales": ("Hay bales", (5.7, 3.6, 3.4), "Heuballen", ("hay", "straw", "farm", "market", "village", "outdoor"), ("env-crown-prop-handcart", "env-crown-prop-grain-sack")),
    "market-table": ("Market table", (6.0, 3.7, 2.55), "Tisch (Markt)", ("furniture", "table", "market", "trade", "outdoor"), ("env-crown-prop-market-stall", "env-crown-prop-goods-crate")),
    "rope": ("Rope coil", (2.9, 2.9, 1.2), "Seil", ("rope", "coil", "storage", "well", "outdoor"), ("env-crown-prop-bucket", "env-crown-prop-barrel")),
    "wall-lantern": ("Wall lantern", (1.55, 3.8, 4.4), "Wandlaterne (gebogen)", ("lantern", "lamp", "light", "wall", "street", "outdoor"), ("env-crown-prop-street-lantern", "env-crown-prop-banner")),
    "banner": ("Banner", (5.5, 0.9, 6.5), "Banner (Crownguard)", ("banner", "crownguard", "lion", "wall", "outdoor"), ("env-crown-prop-wall-lantern", "env-crown-prop-notice-board")),
    "pennant": ("Pennant", (6.45, 0.98, 6.98), "Fahne (Variante)", ("banner", "flag", "pennant", "pole", "crownguard", "outdoor"), ("env-crown-prop-banner", "env-crown-prop-bunting")),
    "bunting": ("Bunting", (11.4, 0.38, 4.8), "Wimpelkette (Fest)", ("bunting", "garland", "festival", "decoration", "hanging", "outdoor"), ("env-crown-prop-pennant", "env-crown-prop-market-stall")),
    "stall-cover": ("Stall cover", (10.0, 5.92, 7.77), "Dach (Plane) (Variante)", ("market", "stall", "awning", "cover", "cloth", "red", "posts", "outdoor"), ("env-crown-prop-market-stall",)),
    "stall-sides": ("Stall sides", (7.0, 5.06, 5.29), "Seitenteile (Plane)", ("market", "rack", "cloth", "drying", "frame", "outdoor"), ("env-crown-prop-market-stall", "env-crown-prop-market-table")),
    "bookcase": ("Bookcase", (3.8, 1.6, 4.6), "Bücherregal", ("furniture", "bookcase", "books", "storage", "interior"), ("env-crown-prop-table", "env-crown-prop-chair")),
}

# front of the five props added after the first seven (FRONT above stays the string of the seven and is not changed)
FRONTS = {
    "handcart": "-Y in Blender (+Z in glTF): long side with a wheel; the drawbar and the open bed end point to -X, the closed rear end to +X",
    "street-lantern": "-Y in Blender (+Z in glTF): square lantern, all four sides are identical",
    "crate-stack": "-Y in Blender (+Z in glTF): side with the small crate standing in front at the right (+X)",
    "goods-crate": "-Y in Blender (+Z in glTF): crate side with the brace rising to the right; the rear is identical, no functional front",
    "grain-sack": "-Y in Blender (+Z in glTF): broad side, pinched foot corners at -X and +X; no functional front",
    "shelf": "-Y in Blender (+Z in glTF): open shelf side with the boards and goods; the closed back faces +Y and stands against a wall",
    "barrel-rack": "-Y in Blender (+Z in glTF): open side with the barrel ends; the rails and posts at the back face +Y and the rack stands against a wall",
    "bench": "-Y in Blender (+Z in glTF): long seat side with the leg pairs at -X and +X; sits facing -Y",
    "oven": "-Y in Blender (+Z in glTF): arched oven opening with the voussoir ring above the low lower alcove; the chimney stands at the back",
    "workbench": "-Y in Blender (+Z in glTF): long side with the shelf rail and the toolbox on the floor; the anvil stands at the left (-X), the tongs at the back right",
    "tool-set": "-Y in Blender (+Z in glTF): broad side of the two tools, D-grip spade at -X and U-grip shovel at +X; both stand upright on their blades",
    "bucket": "-Y in Blender (+Z in glTF): round bucket, no functional front; the two raised ear staves stand at -X and +X",
    "signpost": "-Y in Blender (+Z in glTF): board side with the arrow pointing to +X; the post is centred, the back is the plain post side",
    "shop-sign": "-Y in Blender (+Z in glTF): sign side with the relief beer mug; the rear is the plain board",
    "notice-board": "-Y in Blender (+Z in glTF): board side with the notes; the rear is the plain back of the board",
    "hay-bales": "-Y in Blender (+Z in glTF): long side of the two-layer stack, two large bales below and two smaller ones on top; no functional front",
    "market-table": "-Y in Blender (+Z in glTF): long side, the pointed cloth end hangs left of the middle; the rear has the same cloth end",
    "rope": "-Y in Blender (+Z in glTF): side with the cut outer rope end, which comes around from the right; no functional front",
    "wall-lantern": "-Y in Blender (+Z in glTF): the arm with the hanging lantern points away from the wall; the wall pegs are at the back",
    "banner": "-Y in Blender (+Z in glTF): cloth side with the golden lion head, wall batten at the left (-X); the back lies on the wall",
    "pennant": "-Y in Blender (+Z in glTF): cloth side with the golden lion head; the pole stands at the left (-X) and the pennant tip points to +X",
    "bunting": "-Y in Blender (+Z in glTF): the five pennants hang below the string in the order blue, yellow, blue, yellow, blue; the rear is the same",
    "stall-cover": "-Y in Blender (+Z in glTF): scalloped edge at the low front of the long front slope with the two posts and braces under it (mesh posts); the short back slope falls to +Y; the same outline as the market stall counter side",
    "stall-sides": "-Y in Blender (+Z in glTF): the cloth hangs longer on the front side over the round rail between the two A-frames; the back side is shorter; the small dark item sits on top",
    "bookcase": "-Y in Blender (+Z in glTF): open side with the books; the closed back faces +Y and stands against a wall",
}


# Roblox Model ids (assets/catalog/roblox-model-ids-crown.md), uploaded 2026-12-27 (the first twelve) and 2026-12-28 (the other twenty)
MODEL_IDS = {
    "bed": "92474509391989", "table": "137188061709943", "chair": "70954399715413", "fireplace": "117113786569609",
    "barrel": "97523117695885", "market-stall": "73308315382660", "well": "120875780891149",
    "handcart": "91278565464695", "street-lantern": "114990229756773", "crate-stack": "101009175764765",
    "goods-crate": "115955219263191", "grain-sack": "70392320597886",
    "shelf": "91637303201644",
    "bookcase": "93203728274180",
    "barrel-rack": "128970423981262",
    "bench": "140408527497165",
    "oven": "120299067839936",
    "workbench": "127058968216312",
    "tool-set": "81902581686095",
    "bucket": "125709106580775",
    "signpost": "93009385832670",
    "shop-sign": "97631960628216",
    "notice-board": "101742378230898",
    "hay-bales": "108794627691496",
    "market-table": "91302648990062",
    "rope": "104323577613906",
    "wall-lantern": "125392120468955",
    "banner": "130353706558051",
    "pennant": "83181466708703",
    "bunting": "115626928955955",
    "stall-cover": "83831715204342",
    "stall-sides": "97733162388231",
}

# the props without a Roblox id (none at the moment: every prop in ITEMS is in MODEL_IDS); the built-only strings below are kept as the build history of the twenty props uploaded 2026-12-28 and are reused for the review author
APPROVAL_BUILT = "candidate - built, not uploaded, not placed; no approval of the design is recorded"
REVIEW_STATUS_BUILT = "built, not uploaded, not placed; renders reviewed by the building agent 2026-12-27 (docs/CROWN-PROPS.md)"
# per-prop attribution: a later review date, or views that the building agent did not open itself (the orchestrating session opened the named ones, no defect found)
REVIEW_STATUS_BUILT_BY = {
    "bench": "built, not uploaded, not placed; renders reviewed 2026-12-27: the building agent opened the three-quarter render and the compare image, the orchestrating session opened the front, side and rear renders, no defect found (docs/CROWN-PROPS.md)",
    "barrel-rack": "built, not uploaded, not placed; renders reviewed 2026-12-27: the building agent opened the front and three-quarter renders and the compare image, the orchestrating session opened the side and rear renders, no defect found (docs/CROWN-PROPS.md)",
    "oven": "built, not uploaded, not placed; refined and renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found in the changed parts (docs/CROWN-PROPS.md)",
    "workbench": "built, not uploaded, not placed; refined and renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found in the changed parts (docs/CROWN-PROPS.md)",
    "tool-set": "built, not uploaded, not placed; refined and renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found in the changed parts (docs/CROWN-PROPS.md)",
    "signpost": "built, not uploaded, not placed; renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "shop-sign": "built, not uploaded, not placed; renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "notice-board": "built, not uploaded, not placed; renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "hay-bales": "built, not uploaded, not placed; reshaped and renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "market-table": "built, not uploaded, not placed; renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "rope": "built, not uploaded, not placed; renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "wall-lantern": "built, not uploaded, not placed; renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "pennant": "built, not uploaded, not placed; renders reviewed 2026-12-28: the orchestrating session opened the front, side and compare renders of the current model; the stall rework agent (same day) opened the rear and three-quarter renders; no defect found, the rear is the plain gold back of the cloth (docs/CROWN-PROPS.md)",
    "bunting": "built, not uploaded, not placed; renders reviewed 2026-12-28: the orchestrating session opened the front, side and rear renders of the current model; the stall rework agent (same day) opened the three-quarter render and the compare image; no defect found (docs/CROWN-PROPS.md)",
    "stall-cover": "built, not uploaded, not placed; rebuilt to the sheet and renders reviewed 2026-12-28: the stall rework agent opened the new front, side, rear and three-quarter renders, the compare image and the with-stall render, no defect found; the kept two-slope roof deviates from the sheet's single slope (docs/CROWN-PROPS.md)",
    "stall-sides": "built, not uploaded, not placed; rebuilt as a freestanding A-frame rack and renders reviewed 2026-12-28: the stall rework agent opened the new front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
    "banner": "built, not uploaded, not placed; renders reviewed 2026-12-28: the building agent opened the front, side, rear and three-quarter renders and the compare image, no defect found (docs/CROWN-PROPS.md)",
}
STUDIO_STATUS_BUILT = "built, not uploaded, not placed; never opened in Studio (import colour and collision proxies untested)"

# the twenty props uploaded 2026-12-28 and placed in draft v161 (p079..p098); everything else was uploaded 2026-12-27
UPLOADED_1228 = ("shelf", "bookcase", "barrel-rack", "bench", "oven", "workbench", "tool-set", "bucket", "signpost", "shop-sign", "notice-board", "hay-bales",
                 "market-table", "rope", "wall-lantern", "banner", "pennant", "bunting", "stall-cover", "stall-sides")
# placed without any collision (wall-hung or wall-leaning); the stall cover has stand-in collision for its two front posts only
NO_COLLISION = ("tool-set", "wall-lantern", "banner", "bunting")
POSTS_ONLY = ("stall-cover",)

# Vier Reiche draft version in which each prop was placed (the first seven in v137, the next five in v141, the last twenty in v161)
DRAFT = {n: "v137" for n in ("bed", "table", "chair", "fireplace", "barrel", "market-stall", "well")}
DRAFT.update({n: "v141" for n in ("handcart", "street-lantern", "crate-stack", "goods-crate", "grain-sack")})
DRAFT.update({n: "v161" for n in UPLOADED_1228})

# Status strings written into the specs by crown_props.py build() and compared with the committed specs by --check.
# "placed" = in the unpublished Vier Reiche draft; no owner approval of the design is implied anywhere.
# Test scope: all thirty-two were checked on screenshots only (the first twelve in a Studio playtest, the crate stack and the last twenty from the Studio edit view), no walk test.


def uploaded(name):
    return name in MODEL_IDS


def upload_date(name):
    return "2026-12-28" if name in UPLOADED_1228 else "2026-12-27"


def approval(name):
    if not uploaded(name):
        return APPROVAL_BUILT
    return f"candidate - uploaded {upload_date(name)} and placed in the Vier Reiche draft ({DRAFT[name]}, not published); no approval of the design is recorded"


def collision_status(name):
    """How the placed prop collides in the draft (stand-in Parts, never the spec collision proxies)."""
    if name in NO_COLLISION:
        return "placed without collision (wall-hung or wall-leaning prop)"
    if name in POSTS_ONLY:
        return "placed with hand-set invisible stand-in collision Parts for its two front posts only, not the spec collision proxies"
    return "placed with hand-set invisible stand-in collision Parts, not the spec collision proxies"


def review_status(name):
    if not uploaded(name):
        return REVIEW_STATUS_BUILT_BY.get(name, REVIEW_STATUS_BUILT)
    if name in UPLOADED_1228:
        # keep the review author and views of the build record (REVIEW_STATUS_BUILT_BY), only the status part changes
        built = REVIEW_STATUS_BUILT_BY.get(name, REVIEW_STATUS_BUILT)
        rest = built.split("; ", 1)[1]
        return (f"uploaded 2026-12-28, placed in the Vier Reiche draft {DRAFT[name]} (not published), checked on screenshots from the Studio edit view, "
                f"no walk test in Vier Reiche; build review: {rest}")
    shots = "checked on screenshots of a Studio playtest" if name != "crate-stack" else "checked on screenshots from the Studio edit view (moved after the playtest)"
    return (f"uploaded 2026-12-27, placed in the Vier Reiche draft {DRAFT[name]} (not published), {shots}, "
            "no walk test in Vier Reiche; renders reviewed by the building agent (docs/CROWN-PROPS.md)")


def front(name):
    return FRONTS.get(name, FRONT)


def pivot(name):
    return PIVOTS.get(name, PIVOT)


def studio_status(name):
    if not uploaded(name):
        return STUDIO_STATUS_BUILT
    if name in UPLOADED_1228:
        return (f"uploaded 2026-12-28 (Model {MODEL_IDS[name]}); placed in the Vier Reiche draft {DRAFT[name]} (not published); in Studio the vertex colour imports grey: "
                f"set MeshPart.Color to white; no collision in the uploaded asset ({collision_status(name)})")
    return (f"uploaded 2026-12-27 (Model {MODEL_IDS[name]}); placed in the Vier Reiche draft {DRAFT[name]} (not published); in Studio the vertex colour imports grey: "
            "set MeshPart.Color to white; no collision in the uploaded asset (placed with hand-set invisible stand-in collision Parts, not the spec collision proxies)")


def asset_id(name):
    return PREFIX + name


# fireplace placement in the townhouse main room: back wall, where the existing hearth stands (crown_kit_layout.MAIN_ITEMS)
def fireplace_rect():
    w, d, h = ITEMS["fireplace"][1]
    cx = 3.5
    cy = LY.MAIN_IN[3] - d / 2          # back against the inner face of the back wall
    return (cx - w / 2, cy - d / 2, cx + w / 2, cy + d / 2, LY.FLOOR, LY.FLOOR + h)


def check_specs():
    errs = []
    root = Path(__file__).resolve().parents[2]
    for n in ITEMS:
        f = root / "assets/specs" / f"{asset_id(n)}.json"
        sp = json.loads(f.read_text(encoding="utf-8"))
        for label, got, want in (("approval", sp.get("approval"), approval(n)), ("reviewStatus", sp.get("reviewStatus"), review_status(n)),
                                 ("colour.studioStatus", sp.get("colour", {}).get("studioStatus"), studio_status(n)),
                                 ("pivot", sp.get("pivot"), pivot(n)),
                                 ("front", sp.get("front"), front(n) + FRONT_SUFFIX)):
            if got != want:
                errs.append(f"{f.name}: {label} differs from tools/gen/crown_props_defs.py")
    return errs


def check():
    errs = check_specs()
    x0, y0, x1, y1, z0, z1 = fireplace_rect()
    mi = LY.MAIN_IN
    if not (mi[0] <= x0 and x1 <= mi[2] and mi[1] <= y0 and y1 <= mi[3]):
        errs.append(f"fireplace footprint {(x0, y0, x1, y1)} leaves the main room {mi}")
    if z1 > LY.CEIL - LY.BEAM:
        errs.append(f"fireplace top {z1} reaches the ceiling beams ({LY.CEIL - LY.BEAM})")
    for name, x, y, yaw, k, role in LY.MAIN_ITEMS:
        if name == "cottage-hearth":
            continue                       # the fireplace replaces it
        fx, fy, _fh = LY.FOOT[name]
        fx, fy = fx * k, fy * k
        if yaw % 180:
            fx, fy = fy, fx
        if x0 < x + fx / 2 and x1 > x - fx / 2 and y0 < y + fy / 2 and y1 > y - fy / 2:
            errs.append(f"fireplace overlaps {name} at ({x}, {y})")
    return errs, (x0, y0, x1, y1, z0, z1)


if __name__ == "__main__":
    if "--check" in sys.argv:
        e, r = check()
        for m in e:
            print("ERROR", m)
        if e:
            sys.exit(1)
        print("crown props fit OK: fireplace %.1f..%.1f x %.1f..%.1f, top z %.1f, room x %.1f..%.1f y %.1f..%.1f, beams from z %.1f" % (
            r[0], r[2], r[1], r[3], r[5], LY.MAIN_IN[0], LY.MAIN_IN[2], LY.MAIN_IN[1], LY.MAIN_IN[3], LY.CEIL - LY.BEAM))
    else:
        for n, v in ITEMS.items():
            print(asset_id(n), v[1])
