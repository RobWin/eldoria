"""Enemy "Shadow cultist" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_shadow_cultist.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Black head with a black face plate and two glowing purple eyes (no glint) under a purple hood with gold trim, pointed collar capelet with a gem, layered shoulder pads,
wide sleeves, long purple robe with a tabard and a flame emblem front and back, gold belt, dark gloved block fists, dark boots. Hands stay empty (no flame).
Head part top 5.3 studs; the hood reaches higher. Shared body and gear: enemy_toy_common.py and enemy_toy_robe.py. Own procedural work, deterministic.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402
import enemy_toy_robe as RB  # noqa: E402

np = D.np
from toy_lib import plate  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-shadow-cultist-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-shadow-cultist.parts.json", "assets/characters/robelior-shadow-cultist.presets.json"
DEFAULT_PRESET = "shadow_cultist_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.3
SCALES = TC.fit_scales(TARGET_TOP)

BASE = dict(void="#130E18", glow="#C873FF", hood="#6D2C8E", hood_in="#2A1138", seam="#57226F", robe="#6D2C8E", robe_dk="#4A1D63", panel="#7E339F", gem="#C96BFF", flame="#D0619F",
            gold="#E3AB3F", leather="#4A2F35", leather_dk="#33202A", glove="#3A2A33", under="#2C1C38", boot="#4E343A", cuff="#35232A", sole="#2A1C20")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, hood="#564261", hood_in="#211828", seam="#46354F", robe="#564261", robe_dk="#3B2D43", panel="#614A6D", gem="#9B78B5", flame="#A87890", gold="#96805A", glow="#A766CC")
TIERS["Rare"] = dict(BASE, hood="#2C3F8C", hood_in="#121A3E", seam="#22316F", robe="#2C3F8C", robe_dk="#1E2B62", panel="#374EA8", gem="#6FD4FF", flame="#7FC8FF", glow="#79D7FF")
TIERS["Legendary"] = dict(BASE, hood="#2E2233", hood_in="#110B14", seam="#8A2636", robe="#2E2233", robe_dk="#1F1724", panel="#7E2233", gem="#FF5A6A", flame="#F2C34C", gold="#F4C54E", glow="#FF6B7A")
P = {}


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["under"], pelvis=P["under"], upper_arm=P["robe_dk"], lower_arm=P["robe_dk"], hand=P["glove"], leg=P["under"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["void"])


def face(kit, g, slot, opt):
    """Flat black face plate on the front of the head."""
    eye = g.hd.eye
    w, h, r = .50, .46, .14
    pts = []
    for cx, cz, a0 in ((w - r, h - r, 0), (-w + r, h - r, 90), (-w + r, -h + r, 180), (w - r, -h + r, 270)):
        pts += [(cx + r * math.cos(math.radians(a0 + a)), eye - .08 + cz + r * math.sin(math.radians(a0 + a))) for a in (0, 30, 60, 90)]
    kit.put(slot, opt, "Head", "fixed", g.on_head(g.hd.on([plate([pts], .012, .006, P["void"], 1)])))


def eyes(kit, g, slot, opt):
    """Two upright glowing ovals without glint (mesh name ends in _glow: Neon in the game)."""
    eye = g.hd.eye
    t = np.linspace(0, 2 * math.pi, 16, endpoint=False)
    out = [plate([np.stack([s * .235 + .075 * np.cos(t), eye + .135 * np.sin(t)], 1)], .045, .012, P["glow"], 1) for s in (-1, 1)]
    kit.put(slot, opt, "Head", "fixed", g.on_head(g.hd.on(out)))


def hood(kit, g, slot, opt):
    TC.hood(kit, g, slot, opt, P["hood"], P["hood_in"], P["gold"], seam_col=P["seam"])


def robe(kit, g, slot, opt):
    out = [RB.top(g, P["robe"])] + RB.stripes(g, P["gold"])
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def mantle(kit, g, slot, opt):
    out = RB.capelet(g, P["robe_dk"], P["gold"], -1, .66) + RB.capelet(g, P["robe_dk"], P["gold"], 1, .88)
    out += RB.gem(g, g.z0 - .58, P["gem"], P["gold"], size=.19)
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def pads(kit, g, slot, opt):
    RB.pads(kit, g, slot, opt, P["robe"], P["gold"])


def sleeves(kit, g, slot, opt):
    RB.sleeves(kit, g, slot, opt, P["robe"], P["gold"])


def belt(kit, g, slot, opt):
    z = g.w - .08
    gem = [TC.diamond((0, -.62, z), .20, .21, P["gold"], depth=.05), TC.diamond((0, -.67, z), .10, .12, P["gem"], depth=.05)]
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["leather"], pouches=(), extra=gem)


def skirt(kit, g, slot, opt):
    RB.skirt(kit, g, slot, opt, P["robe"], P["panel"], P["gold"])
    z = RB.emblem_z(g)
    kit.put(slot, opt, "LowerTorso", "fixed", RB.flaps(g, P["robe"], P["panel"], P["gold"]) + RB.on_flap(g, RB.flame(-.625, z, P["flame"], s=1.2)) + RB.on_flap(g, RB.flame(.625, RB.rear_z(g), P["flame"], 1, 1.1), 1))


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.cultist_body": (body, "cultist_body"), "head.cultist_head": (head, "cultist_head"), "eyes.cultist_glow": (eyes, "cultist_glow"), "face.cultist_void": (face, "cultist_void"),
    "hood.cultist_hood": (hood, "cultist_hood"), "torso.cultist_robe": (robe, "cultist_robe"), "mantle.cultist_capelet": (mantle, "cultist_capelet"),
    "shoulders.cultist_pads": (pads, "cultist_pads"), "bracers.cultist_sleeves": (sleeves, "cultist_sleeves"), "belt.cultist_gem": (belt, "cultist_gem"),
    "tasset.cultist_skirt": (skirt, "cultist_skirt"), "boots.cultist_boots": (boots, "cultist_boots"),
}
NOTES = {
    "body.cultist_body": "Blocky R15 body: dark purple arms and legs, dark gloved block fists.", "head.cultist_head": "Black head in the shape of the player head (shared Robelior form).",
    "eyes.cultist_glow": "Glowing purple upright eyes without glint (Neon in the game by the mesh name).", "face.cultist_void": "Flat black face plate.",
    "hood.cultist_hood": "Purple hood with gold face trim, back seam and collar.", "torso.cultist_robe": "Purple robe top with two gold stripes.",
    "mantle.cultist_capelet": "Pointed collar capelet front and back with gold edge and a gem on the chest.", "shoulders.cultist_pads": "Layered shoulder pads with gold rims.",
    "bracers.cultist_sleeves": "Wide sleeves with gold cuffs.", "belt.cultist_gem": "Broad belt with a gold buckle and a gem.",
    "tasset.cultist_skirt": "Long flared robe: a hip piece and one shell per leg part, so it moves with the legs, tabard with gold edge and flame emblem front and back.", "boots.cultist_boots": "Dark boots with cuffs.",
}
_all = ["body.cultist_body", "head.cultist_head", "eyes.cultist_glow", "face.cultist_void", "hood.cultist_hood", "torso.cultist_robe", "mantle.cultist_capelet",
        "shoulders.cultist_pads", "bracers.cultist_sleeves", "belt.cultist_gem", "tasset.cultist_skirt", "boots.cultist_boots"]
PRESETS = {"shadow_cultist_common": ("Common", [p for p in _all if not p.startswith("shoulders.")]), "shadow_cultist_uncommon": ("Uncommon", _all),
           "shadow_cultist_rare": ("Rare", _all), "shadow_cultist_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="SHADOW CULTIST", id=ID, script="enemy_shadow_cultist.py", race="shadow_cultist", role="caster", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS,
    notes=NOTES, presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=21000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("hood",),
    current_ids=True, helpers="enemy_toy_robe.py, enemy_common.py",
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without shoulder pads.",
    description="Enemy Shadow cultist in the blocky toy style of the owner's enemy overview sheet: black face with glowing purple eyes under a purple hood with gold trim, pointed collar capelet with a gem, layered shoulder pads, wide sleeves, long purple robe with tabard and flame emblem, gold belt, dark gloved fists and dark boots. 15 rigid R15 parts plus separate gear meshes; head part top 5.3 studs, the hood reaches higher; hands empty.",
    weapon_note="hands stay empty, the flame of the sheet is not baked; the game attaches a dagger at runtime (src/server/EnemyWeapons.luau, template ShadowCultist); enemies have no spells, so it fights in melee. This model is wired behind the switch EldoriaEnemyRigs (default off), melee only; not playtested.", wired=True,
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
