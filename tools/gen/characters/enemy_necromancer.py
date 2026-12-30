"""Enemy "Necromancer" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_necromancer.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Pale head (the shared player head) with angry brows and smirk under a dark purple hood with gold trim, pointed collar capelet with a gem front and back, flared cape wings,
layered shoulder pads, wide sleeves, long robe with a tabard and a skull emblem front and back, gold belt, dark gloved block fists, dark boots. Hands stay empty (no crystal staff).
Head part top 5.3 studs; the hood reaches higher. Shared body and gear: enemy_toy_common.py and enemy_toy_robe.py. Own procedural work, deterministic.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402
import enemy_toy_robe as RB  # noqa: E402

np = D.np
from toy_lib import sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-necromancer-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-necromancer.parts.json", "assets/characters/robelior-necromancer.presets.json"
DEFAULT_PRESET = "necromancer_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.3
SCALES = TC.fit_scales(TARGET_TOP)

BASE = dict(skin="#EAD2AE", ink="#1F1418", hood="#5A2A6B", hood_in="#24102D", seam="#47205A", robe="#5A2A6B", robe_dk="#3F1C4C", panel="#6B317C", gem="#D86CF0", emblem="#E8C36A",
            emblem_dk="#3A1C40", gold="#D9A441", leather="#4A2F35", leather_dk="#33202A", glove="#33242C", under="#2A1A31", boot="#463036", cuff="#322028", sole="#261A1E")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, skin="#D9C6A6", hood="#4C3F52", hood_in="#1E1822", seam="#3D3243", robe="#4C3F52", robe_dk="#342B39", panel="#58495E", gem="#9C7FA8", emblem="#BFAE8A", gold="#8F7A55")
TIERS["Rare"] = dict(BASE, hood="#1F5048", hood_in="#0C2320", seam="#183F39", robe="#1F5048", robe_dk="#153731", panel="#2A655A", gem="#6CF0C0", emblem_dk="#0F2A26")
TIERS["Legendary"] = dict(BASE, skin="#E4E0D2", hood="#26212C", hood_in="#0F0C13", seam="#6E1F2C", robe="#26212C", robe_dk="#19151E", panel="#6B1E2B", gem="#FF4F62", gold="#F4C54E", emblem="#F2E6C8", emblem_dk="#2A0D12")
P = {}


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["under"], pelvis=P["under"], upper_arm=P["robe_dk"], lower_arm=P["robe_dk"], hand=P["glove"], leg=P["under"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["skin"])


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"])


def face(kit, g, slot, opt):
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"]))


def hood(kit, g, slot, opt):
    TC.hood(kit, g, slot, opt, P["hood"], P["hood_in"], P["gold"], seam_col=P["seam"])


def robe(kit, g, slot, opt):
    out = [RB.top(g, P["robe"])] + RB.stripes(g, P["gold"], .46)
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def mantle(kit, g, slot, opt):
    out = RB.capelet(g, P["robe_dk"], P["gold"], -1, .58) + RB.capelet(g, P["robe_dk"], P["gold"], 1, .70)
    out += RB.gem(g, g.z0 - .52, P["gem"], P["gold"], size=.19) + RB.gem(g, g.z0 - .60, P["gem"], P["gold"], 1, size=.17)
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def cape(kit, g, slot, opt):
    """Two flared cape wings from under the rear collar, visible past the robe from the front as on the front sheet; the middle stays open for the tabard and skull of the back sheet."""
    top, low = g.z0 - .20, g.an + .50
    out = []
    for s in (-1, 1):
        rows = []                                               # (height per column, inner x, outer x, depth)
        for t in np.linspace(0, 1, 7):
            a, b = .66 + .34 * t, .94 + .42 * t ** 1.6
            y = .50 + .30 * min(t * 2.2, 1.0)
            rows.append([(s * (a + (b - a) * u), y - .06 * u, top + (low + .34 * (1 - u) - top) * t) for u in np.linspace(0, 1, 4)])
        outer = np.array(rows)
        out.append(RB.slab(outer, outer - [0, .06, 0], P["robe_dk"]))
        rim = [tuple(r[-1]) for r in rows] + [tuple(p) for p in rows[-1][::-1][1:]]
        out.append(sweep(np.array(rim) + (0, .012, 0), .04, .025, (0, 1, 0), P["panel"], 4, len(rim), 4.0))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def pads(kit, g, slot, opt):
    RB.pads(kit, g, slot, opt, P["robe"], P["gold"])


def sleeves(kit, g, slot, opt):
    RB.sleeves(kit, g, slot, opt, P["robe"], P["gold"])


def belt(kit, g, slot, opt):
    z = g.w - .08
    gem = [TC.diamond((0, -.62, z), .20, .21, P["gold"], depth=.05), TC.diamond((0, -.67, z), .10, .12, P["gem"], depth=.05)]
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["leather"], pouches=((-.60, -1),), extra=gem)


def skirt(kit, g, slot, opt):
    RB.skirt(kit, g, slot, opt, P["robe"], P["panel"], P["gold"])
    z = RB.emblem_z(g)
    kit.put(slot, opt, "LowerTorso", "fixed", RB.flaps(g, P["robe"], P["panel"], P["gold"]) + RB.on_flap(g, RB.skull(-.625, z, P["emblem"], P["emblem_dk"], s=1.25)) + RB.on_flap(g, RB.skull(.625, RB.rear_z(g), P["emblem"], P["emblem_dk"], 1, 1.15), 1))


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.necro_body": (body, "necro_body"), "head.necro_head": (head, "necro_head"), "eyes.necro_ink": (eyes, "necro_ink"), "face.necro_smirk": (face, "necro_smirk"),
    "hood.necro_hood": (hood, "necro_hood"), "torso.necro_robe": (robe, "necro_robe"), "mantle.necro_capelet": (mantle, "necro_capelet"),
    "cape.necro_cape": (cape, "necro_cape"),
    "shoulders.necro_pads": (pads, "necro_pads"), "bracers.necro_sleeves": (sleeves, "necro_sleeves"), "belt.necro_gem": (belt, "necro_gem"),
    "tasset.necro_skirt": (skirt, "necro_skirt"), "boots.necro_boots": (boots, "necro_boots"),
}
NOTES = {
    "body.necro_body": "Blocky R15 body: dark purple arms and legs, dark gloved block fists.", "head.necro_head": "Pale head in the shape of the player head (shared Robelior form).",
    "eyes.necro_ink": "Black oval eyes.", "face.necro_smirk": "Angry slanted brows and a smirk.", "hood.necro_hood": "Dark purple hood with gold face trim, back seam and collar.",
    "torso.necro_robe": "Robe top with two gold stripes.", "mantle.necro_capelet": "Pointed collar capelet front and back with a gem on chest and back.", "cape.necro_cape": "Two flared cape wings behind the arms, open in the middle.",
    "shoulders.necro_pads": "Layered shoulder pads with gold rims.", "bracers.necro_sleeves": "Wide sleeves with gold cuffs.", "belt.necro_gem": "Broad belt with a gold buckle, a gem and a pouch.",
    "tasset.necro_skirt": "Long flared robe: a hip piece and one shell per leg part, so it moves with the legs, tabard with gold edge and skull emblem front and back.", "boots.necro_boots": "Dark boots with cuffs.",
}
_all = ["body.necro_body", "head.necro_head", "eyes.necro_ink", "face.necro_smirk", "hood.necro_hood", "torso.necro_robe", "mantle.necro_capelet", "cape.necro_cape",
        "shoulders.necro_pads", "bracers.necro_sleeves", "belt.necro_gem", "tasset.necro_skirt", "boots.necro_boots"]
PRESETS = {"necromancer_common": ("Common", [p for p in _all if not p.startswith("shoulders.")]), "necromancer_uncommon": ("Uncommon", _all),
           "necromancer_rare": ("Rare", _all), "necromancer_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="NECROMANCER", id=ID, script="enemy_necromancer.py", race="necromancer", role="summoner", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS,
    notes=NOTES, presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=22000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("hood",),
    current_ids=True, helpers="enemy_toy_robe.py, enemy_common.py",
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without shoulder pads.",
    description="Enemy Necromancer in the blocky toy style of the owner's enemy overview sheet: pale face with brows and smirk under a dark purple hood with gold trim, pointed collar capelet with gems, flared cape wings, layered shoulder pads, wide sleeves, long robe with tabard and skull emblem, gold belt, dark gloved fists and dark boots. 15 rigid R15 parts plus separate gear meshes; head part top 5.3 studs, the hood reaches higher; hands empty.",
    weapon_note="hands stay empty, the crystal staff of the sheet is not baked; the game attaches a dagger at runtime (src/server/EnemyWeapons.luau, template Necromancer); enemies have no spells and no staff, so it fights in melee. This model is wired behind the switch EldoriaEnemyRigs (default off), melee only; not playtested.", wired=True,
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
