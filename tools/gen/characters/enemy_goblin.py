"""Enemy "Goblin" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_goblin.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Green head (the shared player head) with long side ears, angry brows and a smirk, brown leather jerkin with one diagonal front strap (crossed straps on the back) over a dark shirt, belt with a square buckle and
pouches, split leather skirt, bracers, green block fists, dark trousers and big brown boots. Hands stay empty (no dagger). Head part top 5.0 studs.
Shared body and gear: enemy_toy_common.py. Own procedural work, deterministic.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-goblin-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-goblin.parts.json", "assets/characters/robelior-goblin.presets.json"
DEFAULT_PRESET = "goblin_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.0
SCALES = TC.fit_scales(TARGET_TOP)

PLAYED = "Studio playtest in a throwaway place 2026-12-29 with the previous v2 meshes: 4 goblins and 2 kobolds spawned rigged with weapons, walked and attacked (not all presets, not the Warlord); the current uploaded meshes were not playtested"

BASE = dict(skin="#8FC326", skin_dk="#5F8C1C", ink="#22180f", shirt="#3B2C28", leather="#6E4530", leather_dk="#4A2D20", strap="#553423", trousers="#43342F",
            boot="#7A5138", cuff="#5C3B29", sole="#392821", gold="#E2A93C")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, skin="#7FA836", skin_dk="#567423", leather="#5E4535", leather_dk="#3F2E23", strap="#4A362A", gold="#A88A52", boot="#66503F", cuff="#4D3A2C")
TIERS["Rare"] = dict(BASE, leather="#7C3B2C", leather_dk="#52251B", strap="#3C2A24", shirt="#2F2A33")
TIERS["Legendary"] = dict(BASE, skin="#9AD12A", leather="#3A2E33", leather_dk="#241C21", strap="#2E2026", shirt="#59222A", gold="#F0C04A", boot="#43343A", cuff="#2C2227")
P = {}


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["shirt"], pelvis=P["trousers"], upper_arm=P["skin"], lower_arm=P["skin"], hand=P["skin"], leg=P["trousers"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["skin"])


def ears(kit, g, slot, opt):
    TC.ears(kit, g, slot, opt, P["skin"], P["skin_dk"], 1.66, 1.04, root_h=.62, width=.33)


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"])


def face(kit, g, slot, opt):
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"]))


def jerkin(kit, g, slot, opt):
    w, z0 = g.w, g.z0
    out = [TC.jacket(g, P["leather"])] + TC.neckline(g, P["shirt"]) + [TC.collar_edge(g, P["leather_dk"], r=.05)]
    left, right = (.68, z0 - .18), (-.60, w + .12)
    cross = lambda x: left[1] + (right[1] - left[1]) * (left[0] - x) / (left[0] - right[0])  # noqa: E731

    def buckle(x, z, side):
        return [TC.diamond((x, g.fy(x, z, .11, side), z), .19, .19, P["gold"], (0, side, 0)), TC.diamond((x, g.fy(x, z, .155, side), z), .085, .085, P["leather_dk"], (0, side, 0), .025)]

    # front: one strap from his left shoulder to his right hip, running over the shoulder to the rear cross
    out.append(TC.strap(g, left, right, P["strap"], -1, off=.082, over=True, back_z=z0 - .24))
    out += buckle(.12, cross(.12), -1)
    # back: crossed straps
    out.append(TC.strap(g, (-.68, z0 - .18), (.60, w + .12), P["strap"], 1))
    out.append(TC.strap(g, left, right, P["strap"], 1, off=.082))
    out += buckle(0, w + .62, 1)
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def bracers(kit, g, slot, opt):
    TC.bracers(kit, g, slot, opt, P["leather"], P["leather_dk"])


def belt_pouches(kit, g, slot, opt):
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["strap"], pouches=((-.56, -1), (-.46, 1)))


def belt_plain(kit, g, slot, opt):
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["strap"], pouches=())


def tasset(kit, g, slot, opt):
    TC.tasset(kit, g, slot, opt, P["leather"], P["leather_dk"])


def pads(kit, g, slot, opt):
    TC.shoulders(kit, g, slot, opt, P["leather_dk"], P["gold"])


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.goblin_body": (body, "goblin_body"), "head.goblin_head": (head, "goblin_head"), "ears.goblin_long": (ears, "goblin_long"), "eyes.goblin_ink": (eyes, "goblin_ink"),
    "face.goblin_smirk": (face, "goblin_smirk"), "torso.goblin_jerkin": (jerkin, "goblin_jerkin"), "bracers.goblin_leather": (bracers, "goblin_leather"),
    "belt.goblin_pouches": (belt_pouches, "goblin_pouches"), "belt.goblin_plain": (belt_plain, "goblin_plain"), "tasset.goblin_leather": (tasset, "goblin_leather"),
    "shoulders.goblin_pads": (pads, "goblin_pads"), "boots.goblin_boots": (boots, "goblin_boots"),
}
NOTES = {
    "body.goblin_body": "Blocky R15 body: dark shirt, green arms and block fists, dark trousers.", "head.goblin_head": "Green head in the shape of the player head (shared Robelior form).",
    "ears.goblin_long": "Long pointed side ears with a darker inner leaf.", "eyes.goblin_ink": "Black oval eyes.", "face.goblin_smirk": "Angry slanted brows and a smirk.",
    "torso.goblin_jerkin": "Brown leather jerkin with a V neckline, one front strap from the left shoulder over to the right hip and crossed straps on the back, square gold buckles.",
    "bracers.goblin_leather": "Leather bracers with two dark bands.", "belt.goblin_pouches": "Broad belt with square gold buckle, front and back pouch.",
    "belt.goblin_plain": "Broad belt with square gold buckle, no pouches (Common).", "tasset.goblin_leather": "Split leather skirt with a dark hem over the thighs.",
    "shoulders.goblin_pads": "Leather shoulder pads with a gold rim (Rare, Legendary).", "boots.goblin_boots": "Big brown boots with cuffs and dark soles.",
}
_common = ["body.goblin_body", "head.goblin_head", "ears.goblin_long", "eyes.goblin_ink", "face.goblin_smirk", "torso.goblin_jerkin", "bracers.goblin_leather",
           "tasset.goblin_leather", "boots.goblin_boots"]
PRESETS = {
    "goblin_common": ("Common", _common + ["belt.goblin_plain"]), "goblin_uncommon": ("Uncommon", _common + ["belt.goblin_pouches"]),
    "goblin_rare": ("Rare", _common + ["belt.goblin_pouches", "shoulders.goblin_pads"]), "goblin_legendary": ("Legendary", _common + ["belt.goblin_pouches", "shoulders.goblin_pads"]),
}

MODEL = TC.Model(D, dict(
    name="GOBLIN", id=ID, script="enemy_goblin.py", race="goblin", role="raider", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("ears",),
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without pouches; Rare and Legendary add shoulder pads.",
    description="Enemy Goblin in the blocky toy style of the owner's enemy overview sheet: green head shaped like the player head with long side ears, angry brows and smirk, brown leather jerkin with a diagonal front strap and crossed straps on the back, belt with square gold buckle and pouches, split leather skirt, bracers, green block fists, dark trousers, big brown boots. 15 rigid R15 parts plus separate gear meshes; head part top 5.0 studs; hands empty.",
    weapon_note="hands stay empty, no dagger is baked; the game attaches weapons at runtime (src/server/EnemyWeapons.luau, template Goblin). This model is wired behind the switch EldoriaEnemyRigs (default off). Studio playtest in a throwaway place 2026-12-29 with the previous v2 meshes: 4 goblins and 2 kobolds spawned rigged with weapons, walked and attacked (not all presets, not the Warlord); the current uploaded meshes were not playtested.", wired=True, played=PLAYED, current_ids=True, upload_date="2026-12-30",
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
