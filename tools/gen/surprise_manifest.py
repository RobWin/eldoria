"""Builds docs/maps/SURPRISES-MANIFEST-<realm>.json from docs/maps/<realm>.json.

Run with the pinned Python (no third-party packages):
    py -I tools/gen/surprise_manifest.py [--maps-dir DIR]

Deterministic: fixed seeds, no clock, no randomness beyond hashlib. The 90 `discovery` POIs of each
realm are kept exactly where they are; each gets an archetype (from its existing base kind), a
variant, a difficulty tier and a kit-piece list. Archetype definitions live here and are echoed in
every manifest so realm sessions need only the manifest.
"""
import hashlib
import json
import math
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MAPS = REPO / "docs" / "maps"
PIECE = "env-surprise-"

# archetype: id -> (name, baseKinds, tiers allowed, weight, snap hint, kit pieces, variants, mechanics)
# mechanics tags drive the server-side handler (see docs/maps/SURPRISES-CONCEPT.md section 2).
A = {}


def arch(realm, aid, name, kinds, tiers, weight, snap, pieces, variants, mech, reward, risk):
    A.setdefault(realm, {})[aid] = dict(
        id=aid, name=name, baseKinds=kinds, tiers=tiers, weight=weight, snap=snap, pieces=pieces,
        variants=variants, mechanics=mech, reward=reward, risk=risk)


# ------------------------------------------------------------------ humans
R = "humans"
arch(R, "HUM-01", "Offering Chapel", ["Shrine"], [1, 2, 3], 3, "flat", ["hum-ruin-chapel", "hum-wayshrine", "hum-reliquary"],
     ["A bell gable", "B roofless nave", "C crypt below altar"], ["Choice", "LootContainer", "Curse"], "T1 coin/charm; T3 relic", 1)
arch(R, "HUM-02", "Coin Wayshrine", ["Shrine"], [1, 2], 2, "road", ["hum-wayshrine"],
     ["A roadside", "B hilltop", "C by water"], ["Choice", "Ambush"], "blessing buff or cursed loot", 1)
arch(R, "HUM-03", "Barrow Crypt", ["Burial mound"], [1, 2, 3], 3, "hill", ["hum-crypt-entrance"],
     ["A open dig", "B sealed door (KeyRequired)", "C wight lair (MiniBossSpawn)"], ["LootContainer", "KeyRequired", "MiniBossSpawn"], "T2 grave goods; T3 wight hoard", 2)
arch(R, "HUM-04", "Giant's Bones", ["Burial mound"], [1, 2], 1, "open", ["hum-giant-ribcage"],
     ["A ribcage", "B skull hollow"], ["LootContainer", "Hiding"], "T1-2 stash under skull", 1)
arch(R, "HUM-05", "Wreck", ["Shipwreck"], [1, 2, 3], 3, "coast", ["hum-shipwreck"],
     ["A beached hulk", "B reef wreck (tide window)", "C smuggler hold (KeyRequired)"], ["LootContainer", "TimedWindow", "KeyRequired"], "T1-3 cargo, key to smuggler hold", 1)
arch(R, "HUM-06", "Moonstone Circle", ["Standing stones"], [1, 2, 3], 3, "flat", ["hum-standing-stones", "hum-rune-dais"],
     ["A 5-stone", "B 7-stone with lintel", "C dais only"], ["Puzzle", "LootContainer"], "T2 stash when 3 stones lit in order", 0)
arch(R, "HUM-07", "Hermit's Hut", ["Hermit hut"], [1, 2, 3], 2, "forest", ["hum-hermit-hut"],
     ["A herbalist (trade)", "B riddle keeper", "C poisoner (Trap)"], ["Npc", "Choice", "Trap"], "recipes, key, potion; poisoner T3 loot", 1)
arch(R, "HUM-08", "Hidden Cellar", ["Hidden cellar"], [1, 2, 3], 3, "flat", ["hum-cellar-hatch", "hum-ornate-chest"],
     ["A illusion wall", "B trapdoor under hay", "C key vault"], ["IllusionWall", "LootContainer", "KeyRequired"], "T1-3 stash room", 1)
arch(R, "HUM-09", "Well Descent", ["Old well"], [1, 2, 3], 3, "flat", ["hum-old-well"],
     ["A dry well with side tunnel", "B flooded cistern (lever drains)", "C collapsed shaft"], ["Descent", "Lever", "LootContainer"], "T1 coins; T2 cistern chest", 1)
arch(R, "HUM-10", "Bandit Camp", ["Bandit camp"], [1, 2, 3], 3, "forest", ["hum-bandit-watch"],
     ["A lookout camp", "B prisoner cage (Key)", "C boss camp (MiniBossSpawn)"], ["Ambush", "MiniBossSpawn", "LootContainer"], "T1-3 camp chest, key", 2)

arch(R, "HUM-11", "Waterfall Grotto", [], [1, 2, 3], 0, "waterfall", ["hum-crypt-entrance", "hum-wayshrine"],
     ["A behind the falls"], ["Hidden", "LootContainer"], "T2 secret grotto", 0)

# ------------------------------------------------------------------ elves
R = "elves"
arch(R, "ELF-01", "Hollow Tree Hideout", ["Hollow tree"], [1, 2, 3], 3, "forest", ["elf-hollow-tree-door"],
     ["A trunk door", "B spiral stair to crown", "C sap trap (Trap)"], ["LootContainer", "Trap"], "T1-2 hoard", 1)
arch(R, "ELF-02", "Canopy Platform Cache", ["Hollow tree", "Hunter blind"], [1, 2, 3], 3, "forest", ["elf-canopy-platform", "elf-rope-bridge"],
     ["A single deck", "B two decks + rope bridge", "C sniper nest"], ["SkyPlatform", "LootContainer", "Ambush"], "T2 cache, vantage", 2)
arch(R, "ELF-03", "Glowing Grotto", ["Glowing cave"], [1, 2, 3], 4, "cliff", ["elf-glow-cave-mouth"],
     ["A crystal hollow", "B resonance puzzle", "C spore vent (Trap)"], ["Puzzle", "LootContainer", "Trap"], "T1 crystals; T2 relic", 1)
arch(R, "ELF-04", "Crystal Vault", ["Glowing cave"], [2, 3], 1, "cliff", ["elf-crystal-vault-door"],
     ["A three-crystal door", "B silverleaf key door"], ["KeyRequired", "Puzzle", "LootContainer"], "T3 vault chest", 2)
arch(R, "ELF-05", "Moon Shrine", ["Moon shrine"], [1, 2, 3], 3, "flat", ["elf-moon-shrine"],
     ["A night-only reveal", "B moon-pool offering", "C ruined"], ["TimedWindow", "Choice", "LootContainer"], "T2 blessing; night bonus", 1)
arch(R, "ELF-06", "Fairy Ring", ["Fairy ring"], [1, 2], 3, "flat", ["elf-fairy-ring"],
     ["A mushroom ring", "B stone ring", "C bloom ring"], ["Choice", "Ambush", "Teleport"], "gamble: stash or sprite ambush", 1)
arch(R, "ELF-07", "Spirit Grove Warden", ["Spirit grove"], [1, 2, 3], 3, "forest", ["elf-spirit-totem", "elf-root-portal"],
     ["A blessing stag", "B root portal link", "C grove warden (MiniBossSpawn)"], ["Choice", "MiniBossSpawn", "Teleport"], "T1 blessing; T3 warden hoard", 2)
arch(R, "ELF-08", "Moon Arch Ruin", ["Ruined arch"], [1, 2, 3], 3, "flat", ["elf-ruined-moon-arch"],
     ["A light beam puzzle", "B hidden niche", "C broken arch"], ["Puzzle", "LootContainer"], "T2 niche cache", 0)
arch(R, "ELF-09", "Waterfall Grotto", [], [1, 2, 3], 0, "waterfall", ["elf-glow-cave-mouth", "elf-moon-shrine"],
     ["A behind the falls"], ["Hidden", "LootContainer"], "T2 secret grotto", 0)

# ------------------------------------------------------------------ dwarves
R = "dwarves"
arch(R, "DWA-01", "Collapsed Mine", ["Collapsed shaft"], [1, 2, 3], 4, "cliff", ["dwa-mine-shaft-entrance", "dwa-collapsed-rubble"],
     ["A clear the rubble", "B side tunnel", "C cave-in trap"], ["Interact", "Trap", "LootContainer"], "T1-2 ore + chest", 2)
arch(R, "DWA-02", "Frozen Wreck", ["Frozen wreck"], [1, 2, 3], 4, "snow", ["dwa-frozen-wreck"],
     ["A frozen longship", "B ice-locked hull", "C blizzard exposure"], ["LootContainer", "EventZone"], "T2 cargo, risk: cold", 1)
arch(R, "DWA-03", "Rune Stone Gate", ["Rune stone"], [1, 2, 3], 4, "flat", ["dwa-rune-stone", "dwa-vault-door", "dwa-rune-chest", "dwa-vault-hoard"],
     ["A three-rune sequence", "B hidden vault", "C echo (timed)"], ["Puzzle", "KeyRequired", "LootContainer"], "T2-3 vault", 0)
arch(R, "DWA-04", "Cliff Hut", ["Cliff hut"], [1, 2], 3, "cliff", ["dwa-cliff-hut"],
     ["A prospector", "B ledge route", "C abandoned"], ["Npc", "LootContainer"], "T1 tools, map note", 1)
arch(R, "DWA-05", "Abandoned Forge", ["Abandoned forge"], [1, 2, 3], 3, "cliff", ["dwa-forge-ruin", "dwa-vent-face"],
     ["A relight the forge", "B embers", "C ember golem (MiniBossSpawn)"], ["Interact", "MiniBossSpawn", "LootContainer"], "T2 smithing items; T3 golem core", 2)
arch(R, "DWA-06", "Ore Outcrop", ["Ore vein"], [1, 2, 3], 5, "cliff", ["dwa-ore-outcrop", "dwa-mine-cart", "dwa-ore-crates"],
     ["A surface vein", "B cart on rails", "C guarded vein"], ["Harvest", "Lever", "Ambush"], "T1-2 ore (rare gem T3)", 1)
arch(R, "DWA-07", "Ice Cave", ["Ice cave"], [1, 2, 3], 3, "snow", ["dwa-ice-cave-mouth"],
     ["A frozen hollow", "B slick gallery", "C frost beast (MiniBossSpawn)"], ["Trap", "MiniBossSpawn", "LootContainer"], "T2 frozen chest", 2)
arch(R, "DWA-08", "Waterfall Grotto", [], [1, 2, 3], 0, "waterfall", ["dwa-ice-cave-mouth", "dwa-vault-door", "dwa-rune-chest"],
     ["A behind the falls"], ["Hidden", "LootContainer"], "T2 secret grotto", 0)

# ------------------------------------------------------------------ orcs
R = "orcs"
arch(R, "ORC-01", "Fire Altar", ["Fire altar"], [1, 2, 3], 3, "flat", ["orc-fire-altar", "orc-war-brazier"],
     ["A blood offering", "B brazier trial", "C war altar"], ["Choice", "Curse", "LootContainer"], "T1-3 relic vs curse", 1)
arch(R, "ORC-02", "Skull Totem", ["Skull totem"], [1, 2, 3], 5, "open", ["orc-skull-totem"],
     ["A warding totem", "B ambush totem", "C skull gate"], ["Ambush", "LootContainer", "Curse"], "T1 trophies; ambush if disturbed", 1)
arch(R, "ORC-03", "Obsidian Spire Cache", ["Obsidian spire"], [1, 2, 3], 4, "lava", ["orc-obsidian-ring"],
     ["A shard ring", "B lava-surge climb", "C core crystal"], ["Puzzle", "EventZone", "LootContainer"], "T2 crystal cache", 2)
arch(R, "ORC-04", "Bone Pit", ["Bone pit"], [1, 2, 3], 3, "open", ["orc-bone-pit"],
     ["A rib ring", "B descent pit", "C pit lord (MiniBossSpawn)"], ["Descent", "MiniBossSpawn", "LootContainer"], "T2 bone relic; T3 hoard", 2)
arch(R, "ORC-05", "Raider Stash", ["Raider stash"], [1, 2, 3], 3, "open", ["orc-raider-tent", "orc-forge-pit", "orc-prison-cage"],
     ["A tent stash", "B trapped cache", "C patrol returns (timed)"], ["Trap", "TimedWindow", "LootContainer"], "T1-2 stash", 1)
arch(R, "ORC-06", "Burnt Wagon Ambush", ["Burnt wagon"], [1, 2], 4, "road", ["orc-burnt-wagon", "orc-gibbet-cage", "orc-catapult", "orc-siege-ram"],
     ["A burnt caravan", "B ambush", "C salvage"], ["Ambush", "LootContainer"], "T1 salvage; ambush risk", 1)
arch(R, "ORC-07", "Ash Cave Lair", ["Ash cave"], [1, 2, 3], 3, "cliff", ["orc-ash-cave-mouth"],
     ["A geyser tunnel", "B hidden vault", "C lair (MiniBossSpawn)"], ["Trap", "MiniBossSpawn", "LootContainer"], "T2-3 lair hoard", 2)
arch(R, "ORC-08", "Lavafall Grotto", [], [1, 2, 3], 0, "waterfall", ["orc-ash-cave-mouth", "orc-fire-altar"],
     ["A behind the lavafall"], ["Hidden", "LootContainer"], "T2 secret grotto", 0)

# Roaming events (not placed sites): consumed by the server's event scheduler.
EVENTS = {
    "humans": [("EVT-HUM-CARAVAN", "Merchant caravan", "rare trader walks a road loop for 8 min; guards hostile if attacked"),
               ("EVT-HUM-GHOST", "Ghost patrol", "spectral soldiers along an old road at night; drops grave coins"),
               ("EVT-HUM-FOG", "Marsh fog bank", "low visibility lane; wolves hunt in it")],
    "elves": [("EVT-ELF-WISPS", "Will-o'-wisp trail", "follow the lights to a temporary cache; wrong turn = ambush"),
              ("EVT-ELF-STAG", "White stag", "rare passive animal; fleeing it reveals a grove; killing it curses the player"),
              ("EVT-ELF-MIST", "Mist tide", "ground mist, sound cues only")],
    "dwarves": [("EVT-DWA-AVALANCHE", "Avalanche", "closes a pass segment 90 s, exposes ore"),
                ("EVT-DWA-CARTS", "Runaway ore cart", "cart rolls down rails, damage and loot spill"),
                ("EVT-DWA-BLIZZARD", "Blizzard", "visibility and cold damage outside shelter")],
    "orcs": [("EVT-ORC-ASHSTORM", "Ash storm", "closes the outer ring, visibility short"),
             ("EVT-ORC-WARBAND", "Roaming warband", "patrol with a banner carrier; drops banner token"),
             ("EVT-ORC-ERUPTION", "Lava surge", "lava river overflows 60 s, crust paths open")],
}

CORE_PER_REALM = {}  # filled from JSON (T3 core poi)


def h(*parts):
    return int(hashlib.sha256("|".join(map(str, parts)).encode()).hexdigest(), 16)


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def interior_props(realm):
    """Interior props and loot containers (not tied to a site): id, snap point names and loot container, read from the asset specs."""
    root = Path(__file__).resolve().parents[2] / "assets/specs"
    out = []
    for p in sorted(root.glob(f"env-surprise-{ {"humans": "hum", "elves": "elf", "dwarves": "dwa", "orcs": "orc"}[realm] }-*.json")):
        sp = json.loads(p.read_text(encoding="utf-8"))
        if sp.get("snapPoints"):
            out.append(dict(id=sp["id"], lootContainer=sp.get("lootContainer"),
                            snapPoints=[dict(name=x["name"], kind=x["kind"]) for x in sp["snapPoints"]]))
    return out


def build(realm, maps):
    d = json.loads((maps / f"{realm}.json").read_text(encoding="utf-8"))
    sites = [p for p in d["pois"] if p["kind"] == "discovery"]
    core = next(p for p in d["pois"] if p.get("tier") == 3 and p["kind"] in ("fortress", "special"))
    spawns = [(s["x"], s["z"]) for s in d["spawns"]]
    falls = d.get("waterfalls", [])
    n = len(sites)
    rec = []
    for i, s in enumerate(sites):
        p = (s["x"], s["z"])
        rec.append(dict(index=i + 1, baseName=s["name"], x=round(s["x"], 1), z=round(s["z"], 1),
                        dCore=round(dist(p, (core["x"], core["z"]))),
                        dSpawn=round(min(dist(p, q) for q in spawns))))
    # nearest neighbour spacing
    for r in rec:
        r["nearestSite"] = round(min(dist((r["x"], r["z"]), (o["x"], o["z"])) for o in rec if o is not r))
    # risk score: close to core is hot, very close to a spawn is cooler
    maxc = max(r["dCore"] for r in rec)
    for r in rec:
        hot = 1 - r["dCore"] / maxc
        calm = 1 - min(r["dSpawn"], 3000) / 3000
        r["score"] = 0.75 * hot - 0.35 * calm + (h(realm, "tier", r["index"]) % 1000) / 1000 * 0.08
    order = sorted(rec, key=lambda r: -r["score"])
    for rank, r in enumerate(order):
        r["tier"] = 3 if rank < round(n * 0.17) else 2 if rank < round(n * 0.17) + round(n * 0.33) else 1
    # waterfall conversions: nearest unassigned site per fall
    conv = {}
    grot = next((a for a in A[realm].values() if a["snap"] == "waterfall"), None)
    for f in falls:
        free = [r for r in rec if r["index"] not in conv]
        r = min(free, key=lambda q: dist((q["x"], q["z"]), (f["x"], f["z"])))
        conv[r["index"]] = (f, round(dist((r["x"], r["z"]), (f["x"], f["z"]))))
    quota = {a["id"]: 0 for a in A[realm].values()}
    # assign, hardest sites first so tier-bound archetypes get first pick
    by_kind_total = {}
    for r in rec:
        by_kind_total[r["baseName"]] = by_kind_total.get(r["baseName"], 0) + 1
    for r in sorted(rec, key=lambda r: (-r["tier"], h(realm, "ord", r["index"]))):
        if r["index"] in conv:
            f, dd = conv[r["index"]]
            a = grot
            r["conversion"] = dict(fall=f["name"], fallX=f["x"], fallZ=f["z"], distToFall=dd,
                                   note="move site to the waterfall base (realm session) or keep and add a path")
        else:
            cands = [a for a in A[realm].values() if r["baseName"] in a["baseKinds"] and r["tier"] in a["tiers"]]
            if not cands:
                cands = [a for a in A[realm].values() if r["baseName"] in a["baseKinds"]]
            # least filled relative to weight; hash for tie-break
            a = min(cands, key=lambda c: (quota[c["id"]] / max(c["weight"], 0.5), h(realm, c["id"], r["index"])))
        quota[a["id"]] += 1
        r["archetype"] = a["id"]
        r["variantCount"] = len(a["variants"])
        r["variant"] = "ABCDEFG"[h(realm, "var", r["index"]) % len(a["variants"])]
        r["pieces"] = [PIECE + x for x in a["pieces"]]
        r["yawDeg"] = h(realm, "yaw", r["index"]) % 360
        r["snap"] = a["snap"]
        r["risk"] = min(3, a["risk"] + (1 if r["tier"] == 3 else 0))
        r["tags"] = ["DiscoverySite"] + [m for m in a["mechanics"]]
        r["siteId"] = f"{realm[:3].upper()}-DS{r['index']:02d}"
        r["spacingWarning"] = r["nearestSite"] < 400
    for r in rec:
        r.pop("score")
    summary = {}
    for r in rec:
        summary.setdefault(r["archetype"], dict(count=0, tiers={1: 0, 2: 0, 3: 0}))
        summary[r["archetype"]]["count"] += 1
        summary[r["archetype"]]["tiers"][r["tier"]] += 1
    tiers = {t: sum(1 for r in rec if r["tier"] == t) for t in (1, 2, 3)}
    out = dict(
        realm=realm, schema=1,
        generator="tools/gen/surprise_manifest.py (deterministic; do not hand-edit, regenerate)",
        source=f"docs/maps/{realm}.json (discovery POIs, positions unchanged)",
        coordinates="studs, same frame as docs/maps/<realm>.json; yawDeg is a suggestion (0-359), snap = terrain hint, see SURPRISES-CONCEPT.md section 4",
        core=dict(name=core["name"], x=core["x"], z=core["z"]),
        tierCounts=tiers,
        archetypes=[dict(a, sites=summary.get(a["id"], dict(count=0))) for a in A[realm].values()],
        events=[dict(id=e[0], name=e[1], note=e[2]) for e in EVENTS[realm]],
        interiorProps=interior_props(realm),
        sites=sorted(rec, key=lambda r: r["index"]),
    )
    return out


def main():
    maps = MAPS
    if "--maps-dir" in sys.argv:
        maps = Path(sys.argv[sys.argv.index("--maps-dir") + 1])
    src_dir = maps
    for realm in ("humans", "elves", "dwarves", "orcs"):
        out = build(realm, src_dir)
        path = MAPS / f"SURPRISES-MANIFEST-{realm}.json"
        path.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
        print(realm, out["tierCounts"], {k: v["count"] for k, v in
              ((a["id"], a["sites"]) for a in out["archetypes"])},
              "spacing<400:", sum(1 for s in out["sites"] if s["spacingWarning"]))


if __name__ == "__main__":
    main()
