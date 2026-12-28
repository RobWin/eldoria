"""Fills summary, tags and placement of the env-surprise-* sidecars in assets/catalog/models (pure Python).

  py -I tools/gen/fill_surprise_catalog.py     then: node --test tests/model-catalog.test.mjs
Humans pieces carry hand-written placement; the other realms get a size-based default marked as unreviewed in `notes`.
"""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
SPECS, MODELS = root / "assets/specs", root / "assets/catalog/models"
# id suffix -> (archetype, kind, ground, maxSlopeDeg, clearanceStuds, goesWith, avoidWith, density)
HUM = {
    "ruin-chapel": ("HUM-01", "site", "flat or gentle slope, dry", 10, 14, ["wayshrine", "reliquary"], ["shipwreck"], "1 per site"),
    "wayshrine": ("HUM-02", "site", "roadside or hilltop, flat", 8, 6, ["ruin-chapel"], [], "1 per site"),
    "crypt-entrance": ("HUM-03", "site", "foot of a hill or barrow mound, front on flat ground", 25, 14, ["sarcophagus", "standing-stones"], ["ruin-chapel"], "1 per site"),
    "giant-ribcage": ("HUM-04", "site", "open grass, flat", 10, 12, [], ["bandit-tent"], "1 per site"),
    "shipwreck": ("HUM-05", "site", "beach or shore, keel on sand", 8, 16, ["captain-desk", "crate-stack"], ["old-well"], "1 per site"),
    "standing-stones": ("HUM-06", "site", "flat clearing", 6, 20, ["rune-dais"], ["bandit-watch"], "1 per site"),
    "rune-dais": ("HUM-06", "site", "flat, centre of the stone ring", 3, 8, ["standing-stones"], [], "1 per site"),
    "hermit-hut": ("HUM-07", "enterable", "flat clearing at a wood edge", 8, 10, ["hermit-cauldron", "cottage-shelf", "cottage-bed"], ["bandit-tent"], "1 per site"),
    "cellar-hatch": ("HUM-08", "site", "flat farm yard, beside barrels", 5, 8, ["barrel", "crate-stack", "ornate-chest"], [], "1 per site"),
    "old-well": ("HUM-09", "site", "flat ground", 5, 8, ["wayshrine"], ["shipwreck"], "1 per site"),
    "bandit-watch": ("HUM-10", "site", "flat or gentle slope", 8, 10, ["bandit-tent", "prisoner-cage"], ["standing-stones"], "1-2 per camp"),
    "bandit-tent": ("HUM-10", "enterable", "flat ground", 6, 6, ["bandit-watch", "prisoner-cage", "crate-stack"], ["ruin-chapel"], "1-3 per camp"),
    "prisoner-cage": ("HUM-10", "prop", "flat, camp ring", 4, 4, ["bandit-tent", "bandit-watch"], [], "0-1 per camp"),
    "inn-house": ("HUM-interior", "enterable", "flat, door facing a road", 4, 12, ["inn-bar", "tavern-table", "barrel", "cottage-shelf"], [], "1 per village"),
    "smithy-house": ("HUM-interior", "enterable", "flat, door facing a road", 4, 12, ["smithy-anvil", "barrel", "ornate-chest"], [], "1 per village"),
    "far-village": ("far-LOD", "far", "beyond 400 studs on the horizon, CanCollide=false", 10, 0, [], ["inn-house", "smithy-house"], "1 per horizon view"),
    "far-chapel-hill": ("far-LOD", "far", "beyond 400 studs on the horizon, CanCollide=false", 10, 0, [], ["ruin-chapel"], "1 per horizon view"),
}
INTERIOR_HUM = {"barrel", "crate-stack", "ornate-chest", "wardrobe", "reliquary", "cottage-bed", "cottage-hearth", "inn-bar", "smithy-anvil", "cottage-table",
                "cottage-shelf", "tavern-table", "hermit-cauldron", "sarcophagus", "captain-desk"}
WALL = {"cottage-hearth", "inn-bar", "cottage-shelf", "captain-desk", "wardrobe", "reliquary", "smithy-anvil"}


def first_sentence(t):
    t = re.sub(r"\s+", " ", t).strip()
    m = re.match(r"(.+?[.!?])(\s|$)", t)
    return (m.group(1) if m else t)[:200]


for f in sorted(SPECS.glob("env-surprise-*.json")):
    spec = json.loads(f.read_text(encoding="utf-8"))
    if spec.get("generator") == "tools/gen/toy_peak_replacements.py":
        continue  # own sidecar; not on a trim sheet, not uploaded (docs/maps/TOY-REPLACEMENTS.md)
    sc = MODELS / f.name
    if not sc.exists():
        continue
    s = json.loads(sc.read_text(encoding="utf-8"))
    real, name = f.stem.split("-")[2], f.stem.split("-", 3)[3]
    desc = (spec.get("notes") and spec.get("description")) or spec.get("description") or ""
    s["summary"] = first_sentence(desc) or s.get("summary")
    dims = spec.get("dimensions") or [0, 0, 0]
    big = max(dims) >= 14
    if real == "hum" and name in HUM:
        arch, kind, ground, slope, clear, goes, avoid, dens = HUM[name]
        tags = ["surprise", arch.lower(), kind]
    elif real == "hum" and name in INTERIOR_HUM:
        wall = name in WALL
        arch, kind = "interior", "interior-prop"
        ground, slope, clear = ("interior floor, back against a wall" if wall else "interior floor"), 3, 2
        goes = {"barrel": ["crate-stack", "cottage-shelf"], "crate-stack": ["barrel"], "ornate-chest": ["wardrobe", "reliquary"], "sarcophagus": ["crypt-entrance"],
                "captain-desk": ["shipwreck"], "hermit-cauldron": ["hermit-hut"], "tavern-table": ["inn-bar", "inn-house"], "smithy-anvil": ["smithy-house"],
                "inn-bar": ["tavern-table", "inn-house"]}.get(name, [])
        avoid, dens = [], "1-4 per room"
        tags = ["surprise", "interior", "prop"] + (["loot-container"] if (spec.get("lootContainer") or "lootContainer" in spec) else [])
    else:
        arch, kind = "surprise", "site" if big else "interior-prop"
        ground, slope, clear = ("flat or gentle slope" if big else "interior floor"), (10 if big else 3), (round(max(dims) / 2) if big else 2)
        goes, avoid, dens = [], [], "1 per site" if big else "1-4 per room"
        tags = ["surprise", kind]
        s["notes"] = "placement is an unreviewed size-based default (not hand-checked in Studio)"
    s["tags"] = sorted(set(s.get("tags", []) + tags))
    pl = {"ground": ground, "maxSlopeDeg": slope, "clearanceStuds": clear, "density": dens}
    if goes:
        pl["goesWith"] = [f"env-surprise-{real}-{g}" for g in goes]
    if avoid:
        pl["avoidWith"] = [f"env-surprise-{real}-{a}" for a in avoid]
    s["placement"] = pl
    sc.write_text(json.dumps(s, indent=2) + "\n", encoding="utf-8")
print("filled")
