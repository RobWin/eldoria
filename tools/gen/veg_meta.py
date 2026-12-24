"""Pure-python metadata for the vegetation kit (no bpy): descriptions, realm/biome and the scatter recommendations
that become assets/specs/env-veg-scatter-guide.json (see `python tools/gen/veg_meta.py` -> guide writer in veg_guide.py)."""
from __future__ import annotations

GROUPS = {"trees": ("oak", "birch", "maple", "blossom", "fruit", "spruce", "willow", "dead-tree", "sapling"),
          "shrubs": ("berry-bush", "hazel", "bramble", "heather", "holly"),
          "flowers": ("daisy", "poppy", "bluebell", "lavender", "sunflower", "buttercup", "foxglove", "wildmix")}


GROUP_OVERRIDE = {}


def group_of(id_):
    if id_ in GROUP_OVERRIDE:
        return GROUP_OVERRIDE[id_]
    name = id_[len("env-veg-"):]
    for g, keys in GROUPS.items():
        if any(name == k or name.startswith(k + "-") for k in keys):
            return g
    return "ground"


META = {}
SCATTER = {}


def add(id_, realm, biome, desc, density, scale, slope, ground, cluster, role, spacing, notes="", pivot=None, cells=(), extra=None):
    full = f"env-veg-{id_}"
    realms = realm if isinstance(realm, list) else [realm]
    realm = realms[0]
    META[full] = {"description": desc, "realm": realm, "pivot": pivot or "ground at the plant/trunk centre (roots embedded up to 0.2 m)",
                  "notes": notes, "cells": list(cells)}
    SCATTER[full] = {"realm": realms, "biome": biome, "role": role, "densityPer100x100": list(density), "scale": list(scale),
                     "maxSlopeDeg": slope, "ground": ground, "clusterWith": cluster, "minSpacingStuds": spacing}
    if extra:
        SCATTER[full].update(extra)


BARK = ["bark oak"]
# ---------------------------------------------------------------- trees
for k, (d, spacing) in {"a": ("broad spreading crown, about 10 m tall", 28), "b": ("tall narrow crown on a leaning trunk, about 12 m tall", 22),
                        "c": ("twin-leader wind-bent crown, about 10 m tall", 26)}.items():
    add(f"oak-{k}", "human", "greenvale forest, meadow edge, road verge", f"Broadleaf oak {k.upper()}: {d}; layered leaf-polygon crown on dark core blobs, trunk flare and roots; LOD0/1/2 and trunk-only collision.",
        (1, 6), (0.8, 1.25), 25, "grass, forest floor, loam; not on rock, sand or water", ["oak-a", "oak-b", "oak-c", "birch-a", "hazel-a", "fern-a", "bluebell", "moss-patch", "leaf-litter-a", "mushroom-brown"],
        "canopy", spacing, "Mix the three oaks 40/35/25 %; random yaw; scale jitter 0.8-1.25.", cells=["bark oak", "leaf oak", "leaf light"])
add("oak-ancient", "human", "greenvale landmark groves, abbey grounds, hill crown", "Ancient oak landmark, about 60 studs tall: massive fluted trunk, buttress roots, huge limbs, dense crown.",
    (0, 1), (0.9, 1.1), 15, "grass or loam on flat ground", ["moss-patch", "root-patch", "mushroom-cluster", "fern-a", "bluebell", "leaf-litter-a"],
    "landmark", 90, "Place by hand or at most one per 150 studs radius; keep other canopy trees 40+ studs away.", cells=["bark oak", "leaf oak", "leaf light"])
for k in ("a", "b"):
    add(f"birch-{k}", "human", "greenvale forest edge, clearings, light woods", f"Birch {k.upper()}: slender white trunk, hanging light-green foliage tufts.",
        (2, 9), (0.8, 1.2), 30, "grass, loam, sandy soil", ["birch-a", "birch-b", "fern-b", "bluebell", "grass-tuft-a", "mushroom-brown"], "canopy", 14,
        "Plant in loose groups of 3-6.", cells=["bark birch", "leaf light"])
for k in ("a", "b"):
    add(f"maple-autumn-{k}", "human", "greenvale autumn glades, road avenues", f"Autumn maple {'orange' if k == 'a' else 'red'}: palmate leaf polygons in autumn colours.",
        (1, 5), (0.85, 1.2), 25, "grass, forest floor", ["maple-autumn-a", "maple-autumn-b", "leaf-litter-b", "mushroom-brown", "fern-c"], "canopy", 24,
        "Use as a small themed grove; pair with leaf-litter-b underneath.", cells=["bark conifer", "leaf maple"])
add("blossom-tree", "elf", "silverwood glades, greenvale orchards, river banks", "Blossom tree: pink and white petal polygons over a few green leaves.",
    (1, 4), (0.85, 1.2), 22, "grass, moss", ["blossom-tree", "daisy", "wildmix-a", "grass-tuft-b", "mushroom-glow"], "accent", 20,
    "Accent tree; falls well with petal-coloured ground flowers.", cells=["bark dead", "petals", "leaf light"])
add("fruit-tree", "human", "greenvale farmland, orchard rows, village edges", "Apple tree with red apples (20 triangles each).",
    (1, 5), (0.85, 1.15), 15, "grass, meadow; flat ground", ["fruit-tree", "grass-tuft-a", "clover-patch", "buttercup", "fence-wood"], "orchard", 16,
    "Rows 18-22 studs apart for orchards.", cells=["bark oak", "leaf light", "palette"])
for k, sz in (("small", "about 8.5 m"), ("large", "about 15.5 m")):
    for snow in (False, True):
        add(f"spruce-{k}" + ("-snow" if snow else ""), "dwarf", "ironpeak slopes, snow line, mountain passes" if snow else "ironpeak foothills, highland forest, cold greenvale hills",
            f"Spruce, {sz}, {'snow-dusted needles' if snow else 'green needles'}: drooping spiky boughs in closed layers, visible bark trunk.",
            (4, 18) if k == "small" else (3, 12), (0.8, 1.25), 40, "rock soil, gravel, snow, forest floor", [f"spruce-{'large' if k == 'small' else 'small'}" + ("-snow" if snow else ""), "sapling-spruce" if not snow else "spruce-small-snow", "fern-c", "moss-patch", "mushroom-brown"],
            "canopy", 12 if k == "small" else 18, "Combine large spruces on top with small ones and saplings below for stepped forests.", cells=["bark conifer", "needles"])
add("willow", "human", "river banks, ponds, marsh edges", "Weeping willow: leaning trunk, dome crown and hanging leaf curtains.",
    (0, 2), (0.85, 1.2), 12, "wet grass, mud within 40 studs of water", ["reeds", "cattails", "lily-pads", "grass-tuft-c", "root-patch"], "shoreline", 40,
    "Place at the waterline with the curtain reaching the water; keep 12+ studs of clearance.", cells=["bark oak", "leaf long"])
for k in ("a", "b"):
    add(f"dead-tree-{k}", "orc", "ashlands, burnt ground, blighted marsh, graveyards", f"Gnarled dead tree {k.upper()}: bleached bark, twisting trunk and broken branches.",
        (1, 6), (0.8, 1.3), 35, "ash, dirt, cracked earth, dry grass", ["dead-tree-a", "dead-tree-b", "root-patch", "leaf-litter-a"], "accent", 20,
        "Sparse and uneven; ideal near ashlands rocks; no flowers.", cells=["bark dead"])
for k, nm in (("oak", "oak"), ("birch", "birch"), ("spruce", "spruce")):
    add(f"sapling-{k}", "dwarf" if k == "spruce" else "human", "forest understory, clearings, regrowth", f"{nm.title()} sapling for understory, roughly 2.5 m tall.",
        (3, 14), (0.7, 1.4), 35, "grass, forest floor", [f"{nm}-a" if k != "spruce" else "spruce-small", "fern-a", "grass-tuft-a"], "understory", 8,
        "Scatter near adult trees of the same species.", cells=["bark " + ("conifer" if k == "spruce" else "oak" if k == "oak" else "birch"), "leaf light"])


def vegetation_block(id_):
    s = SCATTER[id_]
    return {"group": group_of(id_), "role": s["role"], "biome": s["biome"], "scatterGuide": "assets/specs/env-veg-scatter-guide.json",
            "lods": "LOD0 visible mesh; LOD1/LOD2 as separate GLBs (use RenderFidelity/StreamingMesh or swap by distance); foliage never collides"}


# ---------------------------------------------------------------- shrubs
H, E, D, O = "human", "elf", "dwarf", "orc"
for k, (sz, col) in {"a": ("about 1 m", "red"), "b": ("about 1.3 m", "blue-black"), "c": ("about 1.6 m", "orange")}.items():
    add(f"berry-bush-{k}", H, "greenvale hedgerows, forest edge, gardens", f"Berry bush {k.upper()} ({sz}, {col} berries in triplets).",
        (3, 14), (0.8, 1.3), 30, "grass, loam, forest floor", ["berry-bush-a", "berry-bush-b", "berry-bush-c", "bramble-a", "grass-tuft-a", "fence-wood", "daisy"], "shrub", 6,
        "Hedge rows: line 3-5 mixed variants 5-6 studs apart.", cells=["leaf light", "leaf oak", "palette"])
for k, sz in {"a": "about 2.2 m", "b": "about 2.9 m", "c": "about 3.6 m"}.items():
    add(f"hazel-{k}", [H, E], "greenvale woodland edge, hedgerows, silverwood understory", f"Hazel {k.upper()} ({sz}): arching stems, large round leaves, yellow catkins.",
        (2, 10), (0.8, 1.3), 30, "grass, forest floor, loam", ["oak-a", "oak-b", "birch-a", "fern-a", "bluebell", "moss-patch"], "understory", 9,
        "Group 2-3 at tree edges.", cells=["leaf light", "leaf oak", "palette"])
for k, sz in {"a": "0.9 m", "b": "1.3 m", "c": "1.7 m"}.items():
    add(f"bramble-{k}", [H, O], "greenvale ditches, ruins, forest edge, ashlands margins", f"Bramble {k.upper()} (arching canes to {sz}): leaf clusters, white flowers and blackberries.",
        (2, 9), (0.8, 1.3), 35, "grass, loam, rubble, ruins", ["bramble-a", "bramble-b", "bramble-c", "fence-broken", "wall-ruin", "rock-a", "grass-tuft-c"], "barrier", 8,
        "Dense patches block sight lines; use as natural barriers; dead-tree companion in orc lands.", cells=["leaf oak", "leaf light", "palette", "bark dead"])
for k, col in {"a": "purple", "b": "pink", "c": "lavender"}.items():
    add(f"heather-{k}", [D, H], "ironpeak moors and foothills, highland heath, ashlands margins", f"Heather {k.upper()} ({col}): low mat of wiry stems with spikes of tiny bells.",
        (6, 24), (0.8, 1.4), 40, "peat, gravel, thin soil, grass", ["heather-a", "heather-b", "heather-c", "rock-b", "rock-d", "grass-tuft-b", "moss-patch"], "groundcover", 6,
        "Cover wide moorland areas in drifts; mix colours 50/30/20.", cells=["moss clover", "palette"])
for k, sz in {"a": "about 1.6 m", "b": "about 2.3 m", "c": "about 3.2 m"}.items():
    add(f"holly-{k}", [H, D], "greenvale evergreen hedges, dwarf foothills, winter woods", f"Holly {k.upper()} ({sz}): dense dark glossy leaves and red berries.",
        (2, 8), (0.8, 1.25), 30, "grass, forest floor, rocky soil", ["spruce-small", "spruce-large", "sapling-spruce", "moss-patch", "fern-c"], "shrub", 8,
        "Good evergreen understory under spruce.", cells=["leaf oak", "palette"])

# ---------------------------------------------------------------- flowers
add("daisy", [H, E], "greenvale meadows, lawns, road verges", "Daisy patch: seven plants with white-petalled yellow-eyed heads and leaf rosettes.",
    (8, 30), (0.8, 1.4), 25, "grass, meadow", ["grass-tuft-a", "clover-patch", "buttercup", "wildmix-a"], "meadow", 4, "Scatter loosely in grass; 3-8 per drift.", cells=["petals", "palette", "leaf long"])
add("poppy", H, "greenvale fields, field edges, ruins", "Poppy patch: six red cupped flowers on thin stems, some buds.",
    (4, 18), (0.8, 1.4), 20, "grass, tilled soil, rubble", ["grass-tuft-b", "wildmix-b", "daisy", "buttercup"], "meadow", 5, "Use in loose clusters near fields or ruins.", cells=["petals", "palette", "leaf long"])
add("bluebell", [H, E], "greenvale and silverwood forest floor, shade", "Bluebell patch: arching stems with five blue bells each and strap leaves.",
    (6, 22), (0.8, 1.4), 25, "forest floor, moss, shady grass", ["oak-a", "oak-b", "birch-a", "fern-a", "moss-patch", "hazel-a"], "forest-floor", 5, "Carpet under trees in drifts.", cells=["petals", "leaf long"])
add("lavender", [H, E], "greenvale gardens, hill meadows, village edges", "Lavender clump: two mounds of grey-green leaves and purple flower spikes.",
    (3, 14), (0.8, 1.3), 25, "dry grass, gravel, garden beds", ["wildmix-a", "grass-tuft-b", "fence-wood", "berry-bush-a"], "garden", 5, "Rows along paths or garden borders.", cells=["palette", "leaf long"])
add("sunflower", H, "greenvale farmland, village gardens", "Sunflower trio about 1.7 m tall with tilted heads.",
    (1, 6), (0.8, 1.25), 15, "flat grass, tilled soil", ["fruit-tree", "grass-tuft-c", "clover-patch", "fence-wood"], "accent", 12, "Use sparsely as a field accent; facing varies with random yaw.", cells=["petals", "palette", "leaf oak"])
add("buttercup", H, "greenvale damp meadows, pasture, stream banks", "Buttercup patch: nine small yellow cups on short stems.",
    (8, 30), (0.8, 1.4), 20, "wet grass, meadow", ["daisy", "clover-patch", "grass-tuft-a", "reeds"], "meadow", 4, "Dense near streams, thin out away from water.", cells=["petals", "leaf long"])
add("foxglove", [H, E], "greenvale and silverwood woodland edges, clearings, ruins", "Foxglove spikes about 1.2 m tall with magenta bells and leaf rosettes.",
    (2, 8), (0.8, 1.3), 25, "forest floor, clearings, rubble", ["fern-a", "oak-b", "bramble-a", "wall-ruin", "sapling-oak"], "accent", 8, "Singly or in threes.", cells=["petals", "palette", "leaf oak"])
add("wildmix-a", [H, E], "greenvale meadows, silverwood glades", "Wildflower meadow patch A: daisy, buttercup, bluebell and poppy plus blades.",
    (4, 14), (0.8, 1.3), 25, "grass, meadow", ["grass-tuft-a", "grass-tuft-b", "clover-patch", "daisy", "blossom-tree"], "meadow", 8, "Base layer for flowering meadows.", cells=["petals", "palette", "leaf long", "blade stem"])
add("wildmix-b", H, "greenvale fields, road verges, ruins", "Wildflower meadow patch B: buttercup, daisy and poppy plus blades.",
    (4, 14), (0.8, 1.3), 25, "grass, meadow", ["grass-tuft-a", "grass-tuft-c", "poppy", "tall-grass"], "meadow", 8, "Alternate with wildmix-a for variety.", cells=["petals", "palette", "leaf long", "blade stem"])

# ---------------------------------------------------------------- ground cover
for k, desc in {"a": "medium blades, slight curl", "b": "short dense tuft with seed heads", "c": "long lazy blades"}.items():
    add(f"grass-tuft-{k}", [H, E, D], "all temperate grass: greenvale, silverwood, lowland dwarf valleys", f"Grass tuft {k.upper()}: {desc}.",
        (40, 220), (0.7, 1.5), 40, "grass, loam, meadow edge", ["grass-tuft-a", "grass-tuft-b", "grass-tuft-c", "clover-patch", "daisy", "tall-grass"], "groundcover", 2.5,
        "Vary yaw and scale; thin out on slopes > 30 degrees and near paths.", cells=["blade stem"])
add("tall-grass", [H, E], "meadow margins, field edges, shore banks, forest clearings", "Tall grass clump with seed heads, about 1.2 m.",
    (8, 40), (0.8, 1.4), 35, "grass, meadow, bank", ["wildmix-b", "reeds", "buttercup", "willow"], "groundcover", 4, "Use at edges between mown and wild areas.", cells=["blade stem"])
add("clover-patch", [H, E], "greenvale lawns, meadows, orchard floors", "Clover patch: low moss mat with trifoliate leaves and small white heads.",
    (8, 30), (0.8, 1.4), 20, "short grass, lawn", ["daisy", "grass-tuft-b", "fruit-tree"], "groundcover", 5, "Ground base layer under flowers.", cells=["moss clover", "palette"])
add("reeds", [H, E], "river banks, pond and marsh edges", "Reeds up to 2.7 m with strap leaves.",
    (3, 12), (0.8, 1.3), 10, "wet mud, shallow water edge, shoreline", ["cattails", "lily-pads", "willow", "tall-grass"], "shoreline", 4, "Hug the waterline; place within 8 studs of the water.", cells=["blade stem"])
add("cattails", [H, E], "ponds, marsh, slow water", "Cattails: stems with brown heads and long leaves.",
    (2, 8), (0.8, 1.3), 10, "wet mud, shallow water", ["reeds", "lily-pads", "willow"], "shoreline", 5, "Mix with reeds.", cells=["blade stem", "palette"])
add("lily-pads", [H, E], "ponds, calm river backwaters", "Lily pads (6) with two white blossoms; sits at water level (z = 0).",
    (1, 4), (0.8, 1.5), 0, "water surface (flat, still)", ["reeds", "cattails"], "water-surface", 8, "Place on a water plane; pivot is at the water line; never on terrain.", cells=["leaf oak", "petals", "palette"])
add("mushroom-red", [H, E], "greenvale forest floor, shaded glades", "Red spotted mushrooms: three caps of different sizes.",
    (1, 6), (0.8, 1.5), 30, "forest floor, moss, leaf litter", ["oak-a", "birch-a", "moss-patch", "leaf-litter-a", "fern-a"], "accent", 8, "Near trees; sparse.", cells=["mushroom red"])
add("mushroom-brown", [H, E, D], "greenvale and ironpeak forest floors, rotting logs", "Brown mushrooms: three caps.",
    (1, 7), (0.8, 1.5), 30, "forest floor, moss, wood", ["oak-a", "spruce-small", "root-patch", "moss-patch", "leaf-litter-a"], "accent", 7, "Near trunks and logs.", cells=["mushroom red"])
add("mushroom-cluster", [H, E, D], "forest floors, caves, damp ruins", "Mushroom cluster: nine small tan and brown caps on a moss tuft.",
    (1, 5), (0.8, 1.5), 30, "forest floor, moss", ["moss-patch", "root-patch", "oak-ancient"], "accent", 10, "Group near ancient trees and roots.", cells=["mushroom red", "moss clover"])
add("mushroom-glow", E, "silverwood glades, elven groves, shrines", "Glowing elven mushrooms: pale cyan caps with bright spots (emissive mask provided, not wired).",
    (1, 6), (0.8, 1.5), 30, "moss, forest floor, roots", ["blossom-tree", "moss-patch", "fern-b", "root-patch"], "accent", 9,
    "Emissive: set SurfaceAppearance.EmissiveMask from assets/textures/envveg/env-veg-trim-emissive.png or add a faint PointLight; unverified in Studio.", cells=["mushrooms"])
for k, desc in {"a": "broad spreading lady fern", "b": "upright sword fern", "c": "low bracken-like fern with large leaflets"}.items():
    add(f"fern-{k}", [H, E, D] if k != "a" else [H, E], "forest understory, shaded banks, ruins", f"Fern {k.upper()}: {desc}.",
        (4, 20), (0.8, 1.4), 35, "forest floor, shaded loam, moss", ["oak-a", "oak-b", "bluebell", "moss-patch", "mushroom-red", "foxglove"], "understory", 5,
        "Drifts of 3-6 under trees; fern-c also works on rocky ground.", cells=["leaf long", "blade stem"])
add("ivy-a", [H, E], "walls, ruins, tree trunks", "Ivy wall panel: four climbing vines with leaves, 2.5 m high, facing -Y.",
    (0, 4), (0.8, 1.4), 90, "vertical surfaces (walls, ruins, cliffs); orient by yaw", ["wall-ruin", "oak-ancient"], "wall-dressing", 6, "Place against a wall, front (-Y) toward the viewer side; not freestanding.", cells=["leaf oak", "bark dead"])
add("ivy-b", [H, E], "wall tops, bridges, ledges, ruins", "Ivy hanging vines: five draping strands from a ledge at 2 m, facing -Y.",
    (0, 4), (0.8, 1.4), 90, "ledges, wall tops, arches", ["wall-ruin", "willow"], "wall-dressing", 6, "Pivot is at the ground; raise to the ledge height.", cells=["leaf oak", "bark dead"])
add("moss-patch", [H, E, D], "shaded rocks, tree bases, ruins, damp forest floor", "Moss patch: four overlapping low mounds with a moss/clover texture.",
    (3, 14), (0.7, 1.6), 40, "forest floor, rock, soil", ["oak-a", "rock-a", "root-patch", "mushroom-cluster", "fern-a"], "groundcover", 4, "Around trunks, boulders and ruin bases.", cells=["moss clover"])
add("root-patch", [H, E, O], "tree bases, forest floor, ashlands dead trees", "Root patch: six sinuous exposed roots with a moss mound.",
    (1, 5), (0.8, 1.5), 35, "forest floor, soil", ["oak-ancient", "dead-tree-a", "dead-tree-b", "moss-patch", "mushroom-brown"], "accent", 8, "At the foot of big or dead trees.", cells=["bark oak", "moss clover"])
add("leaf-litter-a", [H, E], "greenvale forest floor under oaks and birches", "Leaf litter patch (oak): soil disc with 46 brown and ochre leaves.",
    (4, 18), (0.8, 1.5), 35, "forest floor, grass margins", ["oak-a", "oak-b", "birch-a", "mushroom-brown", "fern-a"], "groundcover", 4, "Under broadleaf crowns.", cells=["litter"])
add("leaf-litter-b", H, "greenvale autumn glades, under maples", "Leaf litter patch (maple): soil disc with orange and red maple leaves.",
    (4, 18), (0.8, 1.5), 35, "forest floor, grass margins", ["maple-autumn-a", "maple-autumn-b", "mushroom-brown"], "groundcover", 4, "Under autumn maples.", cells=["litter", "leaf maple"])

import veg_realm_meta  # noqa: E402,F401  (realm sets register themselves)
import veg_war_meta  # noqa: E402,F401
import veg_bldg_meta  # noqa: E402,F401
