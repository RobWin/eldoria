"""Metadata for the realm vegetation sets (pure python; imported at the end of veg_meta.py)."""
from veg_meta import add, GROUP_OVERRIDE

O, D, E = "orc", "dwarf", "elf"


def g(id_, group, _dup, *a, **k):
    add(id_, *a, **k)
    GROUP_OVERRIDE["env-veg-" + id_] = group


ASH = ["ash-boulder", "lava-crust-rock", "obsidian-shards", "basalt-columns"]
# ------------------------------------------------------------ orc / ash
for k, (d, h) in {"a": ("tall burnt trunk with broken limbs, about 8 m, glowing ember cracks", 28), "b": ("short broken trunk with splintered crown, about 4.5 m", 22)}.items():
    g(f"charred-tree-{k}", "trees", f"charred-tree-{k}", O, "ashlands, lava fields, burnt war camps, blighted woods", f"Charred tree {k.upper()}: {d}.",
      (1, 6), (0.8, 1.3), 35, "ash, cinder, cracked earth", ["charred-tree-a", "charred-tree-b", "charred-roots", "cinder-litter", "ash-grass-c"] + ASH[:2], "accent", h,
      "Sparse and uneven; combine with lava rocks; no green plants nearby.", cells=["bark oak" if k == "a" else "bark conifer"], extra={"sheet": "ash"})
g("scorched-oak", "trees", "scorched-oak", O, "ashlands margins, burnt greenvale borders, war-torn forest edge", "Scorched oak: spreading crown with a few dry brown leaves over a blackened trunk.",
  (1, 4), (0.8, 1.2), 25, "ash, dry earth, burnt grass", ["charred-tree-a", "ash-scrub-a", "ash-grass-a", "cinder-litter", "ember-thorn-a"], "canopy", 26,
  "Transitional tree between green and ash lands.", cells=["bark oak", "leaf light", "leaf oak"], extra={"sheet": "ash"})
g("thorn-tree", "trees", "thorn-tree", O, "ashlands, orc camps, bone fields", "Thorn tree: twisted trunk of dark purple bark with a few ember-red star leaves.",
  (1, 5), (0.8, 1.3), 30, "ash, dirt, gravel", ["ember-thorn-a", "ember-thorn-b", "ember-thorn-c", "ash-grass-b", "charred-roots"] + ASH[2:3], "accent", 18,
  "Characteristic orc tree; use near camps and palisades.", cells=["bark conifer", "leaf maple"], extra={"sheet": "ash"})
for k, sz in {"a": "0.9 m", "b": "1.3 m", "c": "1.7 m"}.items():
    g(f"ember-thorn-{k}", "shrubs", f"ember-thorn-{k}", O, "ashlands, orc camps, lava margins", f"Ember thorn {k.upper()} (canes to {sz}): thorny canes, sparse dry leaves, ember pods and orange flowers.",
      (2, 9), (0.8, 1.3), 35, "ash, dirt, rubble", ["ember-thorn-a", "ember-thorn-b", "ember-thorn-c", "ash-grass-a", "thorn-tree", "ash-boulder"], "barrier", 8,
      "Dense patches as natural barriers around orc camps.", cells=["leaf oak", "leaf light", "palette", "bark dead"], extra={"sheet": "ash"})
for k, sz in {"a": "1 m", "b": "1.6 m"}.items():
    g(f"ash-scrub-{k}", "shrubs", f"ash-scrub-{k}", O, "ashlands, scorched plains", f"Ash scrub {k.upper()} (about {sz}): grey stems with dry yellow-brown leaves.",
      (3, 14), (0.8, 1.3), 35, "ash, dry earth", ["ash-scrub-a", "ash-scrub-b", "ash-grass-a", "ash-grass-b", "cinder-litter"], "shrub", 6, "Fill between dead trees.", cells=["leaf light", "leaf oak", "bark dead"], extra={"sheet": "ash"})
g("ember-bloom", "flowers", "ember-bloom", O, "ashlands lava margins, warm vents", "Ember bloom patch: orange and gold six-petal flowers on dark stems.",
  (3, 12), (0.8, 1.4), 25, "ash, warm ground near lava", ["ash-grass-a", "ash-grass-b", "ember-crust", "lava-crust-rock", "fire-poppy"], "accent", 6, "Near lava edges only; sparse accent of colour.", cells=["petals", "palette", "leaf long"], extra={"sheet": "ash"})
g("fire-poppy", "flowers", "fire-poppy", O, "ashlands fields, burnt ruins", "Fire poppy patch: red and dark-red cups over dry leaves.",
  (3, 12), (0.8, 1.4), 25, "ash, rubble", ["ash-grass-b", "ash-grass-c", "ember-bloom", "charred-tree-b"], "accent", 6, "Loose clusters near ruins.", cells=["petals", "palette", "leaf long"], extra={"sheet": "ash"})
for k, desc in {"a": "medium dry blades", "b": "short tuft with seed heads", "c": "long lazy blades"}.items():
    g(f"ash-grass-{k}", "ground", f"ash-grass-{k}", O, "ashlands, scorched plains, burnt farmland", f"Ash grass {k.upper()}: {desc}, grey-brown.",
      (30, 160), (0.7, 1.5), 40, "ash, dry earth, cinder", ["ash-grass-a", "ash-grass-b", "ash-grass-c", "ash-scrub-a", "ember-bloom"], "groundcover", 2.5, "Base layer; thin out near lava.", cells=["blade stem"], extra={"sheet": "ash"})
g("ash-fern", "ground", "ash-fern", O, "ashlands margins, burnt forest floor", "Withered fern: dry grey-brown fronds.", (2, 10), (0.8, 1.4), 35, "ash, burnt forest floor",
  ["charred-tree-a", "scorched-oak", "cinder-litter"], "understory", 6, "Under scorched oaks.", cells=["leaf long", "blade stem"], extra={"sheet": "ash"})
g("fire-cap-a", "ground", "fire-cap-a", O, "ashlands vents, orc camps, lava caves", "Fire cap mushrooms: glowing ember caps with bright spots on charcoal stems.",
  (1, 5), (0.8, 1.5), 30, "ash, warm cracked ground", ["ember-crust", "charred-roots", "lava-crust-rock", "fire-cap-b"], "accent", 9, "Glow cells (emissive mask not wired); pair with ember crust.", cells=["mushrooms", "moss clover"], extra={"sheet": "ash"})
g("fire-cap-b", "ground", "fire-cap-b", O, "ashlands, burnt woods, orc camps", "Fire cap mushrooms: red, brown and grey caps on a crust tuft.", (1, 6), (0.8, 1.5), 30, "ash, dead wood",
  ["charred-tree-a", "charred-roots", "cinder-litter"], "accent", 8, "At the foot of dead trees.", cells=["mushroom red", "moss clover"], extra={"sheet": "ash"})
g("ember-crust", "ground", "ember-crust", O, "ashlands lava margins, cooling flows", "Ember crust patch: low dark mounds with glowing cracks.",
  (2, 8), (0.7, 1.6), 40, "ash, cooled lava", ["lava-crust-rock", "ember-bloom", "fire-cap-a"], "groundcover", 5, "Next to lava; use as transition between rock and ash.", cells=["moss clover"], extra={"sheet": "ash"})
g("cinder-litter", "ground", "cinder-litter", O, "ashlands under dead trees", "Cinder litter: ash disc with scattered cinder leaves.", (3, 14), (0.8, 1.5), 35, "ash, burnt forest floor",
  ["charred-tree-a", "scorched-oak", "ash-fern"], "groundcover", 4, "Under dead and scorched trees.", cells=["litter"], extra={"sheet": "ash"})
g("charred-roots", "ground", "charred-roots", O, "ashlands tree bases", "Charred root patch: six exposed roots with ember cracks.", (1, 4), (0.8, 1.5), 35, "ash, burnt soil",
  ["charred-tree-a", "charred-tree-b", "thorn-tree"], "accent", 8, "At the foot of dead trees.", cells=["bark oak", "moss clover"], extra={"sheet": "ash"})
# ------------------------------------------------------------ dwarf / frost
for k, (sz, sp) in {"a": ("about 7.5 m, wide and low", 14), "b": ("about 11 m, tall and layered", 12)}.items():
    for snow in (False, True):
        g(f"mountain-pine-{k}" + ("-snow" if snow else ""), "trees", f"mountain-pine-{k}" + ("-snow" if snow else ""), D, "ironpeak slopes, passes, snow line" if snow else "ironpeak foothills, highland slopes",
          f"Mountain pine {k.upper()}, {sz}{', snow-laden boughs' if snow else ''}: layered boughs on a red-brown trunk.",
          (3, 12), (0.8, 1.25), 45, "rock soil, gravel, snow" if snow else "rock soil, gravel, thin grass", [f"mountain-pine-a{'-snow' if snow else ''}", f"mountain-pine-b{'-snow' if snow else ''}", "frost-heather-a", "lichen-patch", "stone-cap"],
          "canopy", sp, "Mix a/b 50/50; wind-bent look is baked in, random yaw.", cells=["bark conifer", "needles"], extra={"sheet": "frost"})
g("frost-birch", "trees", "frost-birch", D, "ironpeak valleys, cold river banks", "Frost birch: pale silver trunk with sparse grey-green leaves, about 5.5 m tall.",
  (2, 8), (0.8, 1.2), 30, "gravel, thin soil, grass", ["frost-birch", "frost-heather-a", "snow-grass-a", "frost-fern"], "canopy", 12, "Loose groups at tree line.", cells=["bark birch", "leaf light"], extra={"sheet": "frost"})
for k, c in {"a": "purple", "b": "pink"}.items():
    g(f"frost-heather-{k}", "shrubs", f"frost-heather-{k}", D, "ironpeak moors, snow-line heath", f"Frost heather {k.upper()} ({c}): low rimed mat with spikes of tiny bells.",
      (5, 20), (0.8, 1.4), 40, "peat, gravel, thin soil", ["frost-heather-a", "frost-heather-b", "snow-grass-a", "lichen-patch", "alpine-cushion"], "groundcover", 6, "Drifts on open slopes.", cells=["moss clover", "palette"], extra={"sheet": "frost"})
for k, sz in {"a": "0.7 m", "b": "1.1 m"}.items():
    g(f"alpine-willow-{k}", "shrubs", f"alpine-willow-{k}", D, "ironpeak slopes, stream gullies, tree line", f"Alpine willow shrub {k.upper()} ({sz}): dense low shrub of small round leaves.",
      (3, 12), (0.8, 1.3), 40, "gravel, rock soil, snowmelt banks", ["alpine-willow-a", "alpine-willow-b", "snow-grass-a", "gentian", "lichen-patch"], "shrub", 5, "Hugging rocks and streams.", cells=["leaf oak", "leaf light", "bark dead"], extra={"sheet": "frost"})
g("edelweiss", "flowers", "edelweiss", D, "ironpeak crags, high meadows", "Edelweiss patch: cream star flowers with yellow centres.", (2, 9), (0.8, 1.4), 45, "rock ledges, gravel, thin soil",
  ["alpine-cushion", "snow-grass-b", "lichen-patch", "gentian"], "accent", 6, "High, rocky and sparse.", cells=["petals", "palette", "leaf long"], extra={"sheet": "frost"})
g("gentian", "flowers", "gentian", D, "ironpeak meadows, snowmelt flats", "Gentian patch: deep-blue upright cups on short stems.", (4, 16), (0.8, 1.4), 35, "alpine grass, gravel",
  ["snow-grass-a", "edelweiss", "alpine-cushion", "frost-heather-b"], "meadow", 5, "Loose drifts.", cells=["petals", "palette", "leaf long"], extra={"sheet": "frost"})
g("alpine-cushion", "flowers", "alpine-cushion", D, "ironpeak scree, high ledges", "Alpine cushion plants: three lichen-green mounds with tiny white and yellow flowers.",
  (3, 12), (0.8, 1.5), 45, "scree, rock soil", ["lichen-patch", "edelweiss", "frost-heather-a"], "groundcover", 5, "On rocky ground.", cells=["moss clover", "petals", "palette"], extra={"sheet": "frost"})
for k, desc in {"a": "short dense frost tuft", "b": "taller windswept tuft"}.items():
    g(f"snow-grass-{k}", "ground", f"snow-grass-{k}", D, "ironpeak meadows, snow line", f"Snow grass {k.upper()}: {desc}, pale blue-green with rime.",
      (30, 160), (0.7, 1.5), 40, "alpine grass, gravel, snow patches", ["snow-grass-a", "snow-grass-b", "gentian", "frost-heather-a"], "groundcover", 2.5, "Base layer above the tree line.", cells=["blade stem"], extra={"sheet": "frost"})
g("frost-fern", "ground", "frost-fern", D, "ironpeak forest floor, sheltered gullies", "Frost fern: pale blue-green fronds with rime.", (2, 10), (0.8, 1.4), 35, "forest floor, shaded gravel",
  ["mountain-pine-a", "frost-birch", "lichen-patch"], "understory", 6, "Sheltered spots.", cells=["leaf long", "blade stem"], extra={"sheet": "frost"})
g("stone-cap", "ground", "stone-cap", D, "ironpeak forest floor, cave mouths", "Stone cap mushrooms: pale, brown and red caps.", (1, 5), (0.8, 1.5), 35, "forest floor, moss, gravel",
  ["mountain-pine-a", "lichen-patch", "pine-litter"], "accent", 8, "Under pines.", cells=["mushroom red", "moss clover"], extra={"sheet": "frost"})
g("lichen-patch", "ground", "lichen-patch", D, "ironpeak rocks, scree, tree line", "Lichen patch: low grey-green mounds.", (3, 14), (0.7, 1.6), 45, "rock, scree, gravel",
  ["rock-a", "rock-b", "alpine-cushion", "frost-heather-a"], "groundcover", 4, "Around boulders.", cells=["moss clover"], extra={"sheet": "frost"})
g("pine-litter", "ground", "pine-litter", D, "ironpeak forest floor", "Pine litter: grey-brown disc with fallen leaves.", (3, 14), (0.8, 1.5), 40, "forest floor",
  ["mountain-pine-a", "mountain-pine-b", "stone-cap"], "groundcover", 4, "Under pines and birches.", cells=["litter"], extra={"sheet": "frost"})
# ------------------------------------------------------------ elf / lumen
for k, sz in {"a": "about 8.5 m, round crown", "b": "about 11 m, slender"}.items():
    g(f"silverleaf-tree-{k}", "trees", f"silverleaf-tree-{k}", E, "silverwood groves, elven glades", f"Silverleaf tree {k.upper()} ({sz}): pale silver bark, teal and mint leaves with a soft sparkle.",
      (1, 6), (0.8, 1.25), 25, "grass, moss, forest floor", ["silverleaf-tree-a", "silverleaf-tree-b", "glow-fern", "glow-moss", "starflower", "spore-cap-a"], "canopy", 24,
      "Main Silverwood canopy; 55/45 mix of a/b.", cells=["bark oak", "leaf oak", "leaf light"], extra={"sheet": "lumen"})
g("moon-willow", "trees", "moon-willow", E, "silverwood ponds and streams", "Moon willow: silver trunk with mint glowing curtains.", (0, 2), (0.85, 1.2), 12, "wet grass near water",
  ["moonbell", "glow-moss", "silver-grass-a", "silver-roots"], "shoreline", 40, "At pond edges.", cells=["bark oak", "leaf long"], extra={"sheet": "lumen"})
g("lumen-blossom-tree", "trees", "lumen-blossom-tree", E, "silverwood shrines, glades", "Lumen blossom tree: cyan, pink and white petals over an amethyst trunk.", (1, 4), (0.85, 1.2), 22, "grass, moss",
  ["starflower", "moonbell", "glow-moss", "spore-cap-a"], "accent", 20, "Accent tree near shrines.", cells=["bark conifer", "petals", "leaf light"], extra={"sheet": "lumen"})
g("heart-tree", "trees", "heart-tree", E, "silverwood heartwood, elven halls", "Heart tree: pale bark and rose-gold star leaves.", (0, 3), (0.85, 1.2), 25, "grass, moss",
  ["petal-litter", "spirit-lily", "glow-moss"], "landmark", 32, "Marks sacred places.", cells=["bark birch", "leaf maple"], extra={"sheet": "lumen"})
g("sapling-silver", "trees", "sapling-silver", E, "silverwood understory", "Silverleaf sapling, about 2.6 m.", (3, 12), (0.7, 1.4), 35, "grass, forest floor", ["silverleaf-tree-a", "glow-fern", "silver-grass-a"],
  "understory", 8, "Near adult trees.", cells=["bark oak", "leaf oak"], extra={"sheet": "lumen"})
for k, c in {"a": "cyan", "b": "violet"}.items():
    g(f"starberry-bush-{k}", "shrubs", f"starberry-bush-{k}", E, "silverwood understory, elven gardens", f"Starberry bush {k.upper()}: dark glossy leaves with {c} glowing berries.",
      (3, 12), (0.8, 1.3), 30, "grass, moss", ["silverleaf-tree-a", "glow-fern", "starflower", "glow-moss"], "shrub", 6, "Mixed a/b.", cells=["leaf light", "leaf oak", "palette"], extra={"sheet": "lumen"})
g("lumen-hazel", "shrubs", "lumen-hazel", E, "silverwood edges", "Lumen hazel: arching stems with large mint leaves and gold catkins.", (2, 8), (0.8, 1.3), 30, "grass, moss",
  ["silverleaf-tree-a", "glow-fern", "moonbell"], "understory", 9, "At tree edges.", cells=["leaf light", "leaf oak", "palette"], extra={"sheet": "lumen"})
g("moonbell", "flowers", "moonbell", E, "silverwood forest floor", "Moonbell patch: arching stems with glowing cyan and violet bells.", (4, 16), (0.8, 1.4), 25, "moss, forest floor",
  ["glow-fern", "glow-moss", "silverleaf-tree-a", "spore-cap-a"], "forest-floor", 5, "Carpets under trees.", cells=["petals", "leaf long"], extra={"sheet": "lumen"})
g("starflower", "flowers", "starflower", E, "silverwood glades", "Starflower patch: eleven-petal daisy-like blooms in white, pink and violet.", (5, 20), (0.8, 1.4), 25, "grass, moss",
  ["silver-grass-a", "silver-grass-b", "moonbell", "lumen-blossom-tree"], "meadow", 5, "Meadow base.", cells=["petals", "palette", "leaf long"], extra={"sheet": "lumen"})
g("spirit-lily", "flowers", "spirit-lily", E, "silverwood shrines, pond banks", "Spirit lily: three tall six-petal lilies, about 1.3 m with leaves.", (0, 4), (0.8, 1.25), 20, "moss, grass near water",
  ["heart-tree", "moon-willow", "glow-moss"], "accent", 12, "Sparse accent.", cells=["petals", "palette", "leaf long"], extra={"sheet": "lumen"})
for k, desc in {"a": "medium silver blades", "b": "tall arching blades"}.items():
    g(f"silver-grass-{k}", "ground", f"silver-grass-{k}", E, "silverwood meadows and glades", f"Silver grass {k.upper()}: {desc} with sparkles.",
      (30, 160), (0.7, 1.5), 40, "grass, moss", ["silver-grass-a", "silver-grass-b", "starflower", "moonbell"], "groundcover", 2.5, "Base layer.", cells=["blade stem"], extra={"sheet": "lumen"})
g("glow-fern", "ground", "glow-fern", E, "silverwood understory", "Glow fern: luminous mint fronds.", (3, 14), (0.8, 1.4), 35, "forest floor, moss",
  ["silverleaf-tree-a", "moonbell", "glow-moss", "spore-cap-a"], "understory", 5, "Drifts under trees.", cells=["leaf long", "blade stem"], extra={"sheet": "lumen"})
g("spore-cap-a", "ground", "spore-cap-a", E, "silverwood glades, groves", "Spore cap mushrooms: glowing cyan and violet caps.", (1, 6), (0.8, 1.5), 30, "moss, roots",
  ["glow-moss", "silver-roots", "glow-fern"], "accent", 9, "Glow; emissive mask not wired.", cells=["mushrooms", "moss clover"], extra={"sheet": "lumen"})
g("spore-cap-b", "ground", "spore-cap-b", E, "silverwood glades, shrines", "Spore cap mushrooms: magenta, gold and mint glowing caps.", (1, 6), (0.8, 1.5), 30, "moss, roots",
  ["glow-moss", "silver-roots", "lumen-blossom-tree"], "accent", 9, "Glow; emissive mask not wired.", cells=["mushroom red", "moss clover"], extra={"sheet": "lumen"})
g("glow-moss", "ground", "glow-moss", E, "silverwood trunks, stones, shrines", "Glow moss patch: luminous teal mounds.", (3, 14), (0.7, 1.6), 40, "forest floor, rock, soil",
  ["silverleaf-tree-a", "silver-roots", "spore-cap-a"], "groundcover", 4, "Around trunks and stones.", cells=["moss clover"], extra={"sheet": "lumen"})
g("petal-litter", "ground", "petal-litter", E, "silverwood under blossom trees", "Petal litter: pale pink disc with fallen leaves.", (3, 14), (0.8, 1.5), 40, "grass, forest floor",
  ["lumen-blossom-tree", "heart-tree"], "groundcover", 4, "Under blossom trees.", cells=["litter"], extra={"sheet": "lumen"})
g("silver-roots", "ground", "silver-roots", E, "silverwood tree bases", "Silver root patch: six exposed silver roots with a moss mound.", (1, 4), (0.8, 1.5), 35, "forest floor",
  ["silverleaf-tree-a", "moon-willow", "glow-moss"], "accent", 8, "Tree bases.", cells=["bark oak", "moss clover"], extra={"sheet": "lumen"})
for k, ds in {"a": "wall panel, four vines, 2.5 m", "b": "hanging vines from a ledge at 2 m"}.items():
    g(f"starlight-vine-{k}", "ground", f"starlight-vine-{k}", E, "elven walls, arches, tree trunks", f"Starlight vine ({ds}): mint leaves on silver stems, facing -Y.", (0, 4), (0.8, 1.4), 90,
      "vertical surfaces and ledges; orient by yaw", ["silverleaf-tree-a"], "wall-dressing", 6, "Place against walls or ledges; not freestanding.", cells=["leaf oak", "bark dead"], extra={"sheet": "lumen"})

# ------------------------------------------------------------ second pass: props and giants
for k, (c, seed) in {"a": ("pale ice blue and sky blue", 0), "b": ("sky blue, deep blue and ice white", 1)}.items():
    g(f"ice-crystal-{k}", "props", f"ice-crystal-{k}", D, "ironpeak crags, caves, snow line", f"Ice crystal cluster {k.upper()}: pointed hexagonal crystals ({c}) on a small rock mound, flat colours.",
      (1, 5), (0.8, 1.6), 50, "rock, scree, snow", ["rock-a", "rock-b", "lichen-patch", "snow-pile-a", "mountain-pine-a-snow"], "accent", 10, "Natural prop; no collision.", cells=["palette", "bark dead"], extra={"sheet": "frost"})
g("ember-crystal", "props", "ember-crystal", O, "ashlands lava margins, volcanic rim", "Ember crystal cluster: orange, gold and amber crystals on a dark rock mound.", (1, 5), (0.8, 1.6), 50, "ash, cooled lava, rock",
  ["lava-crust-rock", "obsidian-shards", "ember-crust", "basalt-columns"], "accent", 10, "Natural prop; no collision.", cells=["palette", "bark dead"], extra={"sheet": "ash"})
g("moonstone-crystal", "props", "moonstone-crystal", E, "silverwood shrines, glades, roots", "Moonstone crystal cluster: cyan, violet and pink crystals on a mossy mound.", (0, 3), (0.8, 1.6), 40, "grass, moss, rock",
  ["glow-moss", "spore-cap-a", "silver-roots", "heart-tree"], "accent", 14, "Natural prop; no collision.", cells=["palette", "bark dead"], extra={"sheet": "lumen"})
for k in ("a", "b"):
    g(f"snow-pile-{k}", "props", f"snow-pile-{k}", D, "ironpeak snow fields, passes", f"Snow pile {k.upper()}: three overlapping rounded drifts.", (2, 10), (0.8, 1.8), 40, "snow, gravel, rock",
      ["mountain-pine-a-snow", "ice-crystal-a", "snow-grass-a"], "groundcover", 6, "Drifts around trunks and rocks.", cells=["needles"], extra={"sheet": "frost"})
g("giant-lumen-tree", "trees", "giant-lumen-tree", E, "silverwood heart, elven city grounds", "Giant lumen tree, about 75 studs: huge fluted silver trunk, buttress roots and a vast glowing crown.",
  (0, 1), (0.9, 1.1), 15, "grass or moss on flat ground", ["silver-roots", "glow-moss", "moonbell", "spore-cap-a", "moonstone-crystal"], "landmark", 110,
  "Landmark; hand-place, 150+ studs apart; keep other canopy trees 50+ studs away. Wider than the 64-stud streaming extent (waived).", cells=["bark oak", "leaf light", "leaf oak"], extra={"sheet": "lumen"})

# ------------------------------------------------------------ third pass
for k, (c, cell, sh) in {"a": ("cyan", "mushrooms", "lumen"), "b": ("violet", "mushrooms", "lumen")}.items():
    g(f"giant-mushroom-{k}", "ground", f"giant-mushroom-{k}", E, "silverwood groves, caves, shrines", f"Giant spore mushrooms ({c}): three glowing caps up to about 12 studs tall.",
      (0, 3), (0.8, 1.4), 25, "moss, forest floor", ["glow-moss", "spore-cap-a", "silver-roots", "moonstone-crystal"], "accent", 16, "Landmark-scale accent; glow painted into albedo.", cells=["mushrooms"], extra={"sheet": "lumen"})
g("giant-mushroom-stone", "ground", "giant-mushroom-stone", D, "ironpeak caves, deep forest floor", "Giant stone cap mushrooms: three brown and tan caps up to about 12 studs tall.", (0, 3), (0.8, 1.4), 25, "cave floor, moss, gravel",
  ["stone-cap", "lichen-patch", "ice-crystal-a"], "accent", 16, "Cave and undergrowth accent.", cells=["mushroom red"], extra={"sheet": "frost"})
g("silver-reeds", "ground", "silver-reeds", E, "silverwood ponds and streams", "Silver reeds up to about 3 m with pale strap leaves.", (3, 12), (0.8, 1.3), 10, "wet mud, shallow water edge", ["moon-lily-pads", "moon-willow", "moonbell"], "shoreline", 4, "At the waterline.", cells=["blade stem"], extra={"sheet": "lumen"})
g("ember-reeds", "ground", "ember-reeds", O, "lava pools, ash marsh margins", "Ember reeds: dry dark strap leaves for lava margins and ash marsh.", (2, 8), (0.8, 1.3), 10, "ash mud, cooled crust at lava edges", ["lava-crust-rock", "ember-crust", "ember-bloom"], "shoreline", 5, "Lava edges only.", cells=["blade stem"], extra={"sheet": "ash"})
g("moon-lily-pads", "ground", "moon-lily-pads", E, "silverwood ponds", "Moon lily pads (6) with two glowing blossoms; sits at water level.", (1, 4), (0.8, 1.5), 0, "water surface (flat, still)", ["silver-reeds", "moon-willow"], "water-surface", 8,
  "Place on a water plane; never on terrain.", cells=["leaf oak", "petals", "palette"], extra={"sheet": "lumen"})
g("bone-thorns", "props", "bone-thorns", O, "orc camps, bone fields, ashlands", "Bone thorn spikes: a cluster of pale bone-grey spikes on a dark mound (no collision; decorative).", (1, 6), (0.8, 1.6), 40, "ash, dirt, rubble", ["thorn-tree", "ash-grass-c", "ember-thorn-a", "bone-spike-fence"], "accent", 8,
  "Orc camp dressing; visual only, add a blocker part for barriers.", cells=["palette", "bark dead"], extra={"sheet": "ash"})
g("sapling-pine", "trees", "sapling-pine", D, "ironpeak understory, tree line", "Mountain pine sapling, about 2.8 m.", (3, 14), (0.7, 1.4), 40, "rock soil, gravel, forest floor", ["mountain-pine-a", "frost-fern", "snow-grass-a"], "understory", 8,
  "Near adult pines.", cells=["bark conifer", "needles"], extra={"sheet": "frost"})

# ------------------------------------------------------------ snow variants
g("frost-birch-snow", "trees", "frost-birch-snow", D, "ironpeak valleys above the snow line, cold passes", "Frost birch with frosted pale leaves and a clean snow drift at the foot, about 5.5 m tall.",
  (2, 8), (0.8, 1.2), 30, "snow, gravel", ["frost-birch", "snow-pile-a", "snow-grass-a", "mountain-pine-a-snow"], "canopy", 12, "Swap for frost-birch in snow areas.", cells=["bark birch", "leaf light", "palette"], extra={"sheet": "frost"})
for k in ("a", "b"):
    g(f"alpine-willow-{k}-snow", "shrubs", f"alpine-willow-{k}-snow", D, "ironpeak snow slopes, stream gullies", f"Alpine willow shrub {k.upper()} with frosted leaves and a snow drift at its base.", (3, 12), (0.8, 1.3), 40, "snow, rock, gravel",
      ["snow-pile-a", "edelweiss", "snow-grass-b"], "understory", 6, "Swap for alpine-willow in snow areas.", cells=["leaf oak", "leaf light", "bark dead", "palette"], extra={"sheet": "frost"})
