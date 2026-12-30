"""Enemy "Treant" (walking tree, R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet of the big enemies (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_treant.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Grooved wooden block body and head (the shared player head) with angry brows and smirk, two small trees growing out of the upper corners of the head, leaf clumps on
shoulders, forearms and shins, belt with a hexagonal leaf emblem, leaf skirt and pointed wooden tabard, gold bands on arms and feet. Hands empty. Head part top 9.5 studs,
crowns up to about 11.2.
Bulky shared body, bark and leaves: enemy_brute_common.py; shared helpers: enemy_toy_common.py. Own procedural work, deterministic.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_brute_common as BC  # noqa: E402
import enemy_toy_common as TC  # noqa: E402

np = D.np
from toy_lib import Block, ball, mix, sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-treant-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-treant.parts.json", "assets/characters/robelior-treant.presets.json"
DEFAULT_PRESET = "treant_uncommon"          # the colours of the owner's sheet
TARGET_TOP = 9.5
BASE = BC.base_scales()
SCALES = BC.grown(BASE, TARGET_TOP)

COLOURS = dict(wood="#80502F", wood_lt="#91603A", wood_dk="#694026", groove="#43281A", ink="#1B110C", leaf="#84A01E", leaf_tip="#A9BE34", leaf_dk="#587A18", core="#44621A",
               gold="#DDA03A", leather="#4E2F20", leather_dk="#3A2218", emblem="#48662A", emblem_leaf="#A6DC38")
TIERS = {"Uncommon": dict(COLOURS)}
TIERS["Common"] = dict(COLOURS, wood="#6E5844", wood_lt="#7D6650", wood_dk="#594636", groove="#3B2E24", leaf="#81883A", leaf_tip="#9C9D4C", leaf_dk="#596026", core="#4A5020", gold="#93794E", emblem="#4F5636", emblem_leaf="#A9AE62")
TIERS["Rare"] = dict(COLOURS, wood="#5C4652", wood_lt="#6E5562", wood_dk="#483641", groove="#2C2028", leaf="#2A9C8C", leaf_tip="#52C9B4", leaf_dk="#1A6C66", core="#175A56", emblem="#1F5660", emblem_leaf="#7CF0DC")
TIERS["Legendary"] = dict(COLOURS, wood="#4C3430", wood_lt="#5E433C", wood_dk="#3A2624", groove="#20120F", leaf="#D06A18", leaf_tip="#F6A52C", leaf_dk="#9A3E12", core="#7E3410", gold="#FFC845", emblem="#7A2C14", emblem_leaf="#FFD24A")
P = {}


def leaves(*a, **k):
    return BC.clump(*a, P["leaf"], P["leaf_tip"], P["leaf_dk"], **k)


# ---------------------------------------------------------------- body
COLUMNS = {"UpperTorso": 24}                                # points per row of the blocks of enemy_brute_common (default 20)


def body(kit, g, slot, opt):
    seeds = {"UpperTorso": 4, "UpperArm": 7, "LowerArm": 9, "UpperLeg": 12, "LowerLeg": 15, "Foot": 18, "Hand": 21}

    def wrap(comp, key):
        if key == "Hand":                                   # a grooved wooden block instead of the plain box
            x, wr = g.fistx, g.wr
            comp = TC.blk([(wr - .77, x, -.01, .37, .37, .14), (wr - .58, x, -.01, .43, .42, .16), (wr - .20, x, -.01, .45, .43, .16), (wr - .07, x, 0, .40, .40, .16)], "#000000", bevel=.08, m=4, flat_=1, seg=1)
        return BC.bark(comp, COLUMNS.get(key, 20), P["wood_dk"] if key == "Hand" else P["wood"], P["groove"], seeds[key], .34 if key == "UpperTorso" else .30, tone=.12)
    w = P["wood"]
    BC.body(kit, g, slot, opt, dict(torso=w, pelvis=P["wood_dk"], upper_arm=w, lower_arm=w, hand=P["wood_dk"], leg=w, foot=w), wrap)


def head(kit, g, slot, opt):
    """The shared head form as a grooved wooden block, and the neck stub."""
    hd, k = g.hd, dict(m=8, arc=6, flat=4, seg=5)
    block = hd.solid(P["wood_lt"], **k)
    neck = Block([(hd.z0 - .22, 0, .02, .50, .46, .14), (hd.chin + .24, 0, .02, .50, .46, .14)]).solid(P["wood_dk"], bevel=.02, m=2, arc=3, flat=0, seg=1)
    kit.put(slot, opt, "Head", "fixed", g.on_head([BC.bark(block, 4 * (k["arc"] + 1 + k["flat"]), P["wood_lt"], P["groove"], 31, .26, .022, .022, .09), neck]))


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"])


def face(kit, g, slot, opt):
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"]))


# ---------------------------------------------------------------- the two trees
def branch(path, r0, r1):
    wood = sweep(path, lambda t: r0 + (r1 - r0) * t ** .7, lambda t: r0 + (r1 - r0) * t ** .7, (0, 1, 0), lambda t: mix(P["wood_lt"], P["wood"], t), 7, 9, 2.0)
    wood.sharp = 30
    return wood


def trees(kit, g, slot, opt):
    """A forked trunk out of each upper corner of the head and a flat crown of overlapping leaves on it."""
    z, out = g.top, []
    for s in (1, -1):
        out.append(branch([(s * .34, .04, z - .34), (s * .58, .04, z - .06), (s * .84, .03, z + .16), (s * 1.06, .02, z + .56)], .27, .11))
        out.append(branch([(s * .50, .06, z - .26), (s * .92, .08, z - .30), (s * 1.34, .08, z - .20), (s * 1.62, .06, z + .28)], .17, .08))
        out.append(branch([(s * .72, .06, z + .04), (s * .74, .16, z + .26), (s * .66, .24, z + .50)], .12, .07))
        cx = s * 1.20
        out.append(ball((cx, .04, z + .40), (.74, .54, .26), P["core"], 10, 6, 2.0))
        tiers = [(64, 118, 9, .25), (36, 88, 8, .25), (8, 58, 6, .24)]
        out += leaves((cx, .04, z + .32), (.86, .66, .42), tiers, seed=3 if s > 0 else 8, droop=.16)
        out += leaves((cx, .04, z + .66), (.34, .30, .16), [(-14, 84, 5, .17)], seed=5, droop=.05)
    kit.put(slot, opt, "Head", "fixed", out)


# ---------------------------------------------------------------- leaf clumps
def shoulder_leaves(kit, g, slot, opt):
    """Leaves fanning out from beside the neck over the shoulder, three tiers deep."""
    c = (g.xa - .06, 0, g.sh - .06)
    core = ball(c, (.52, .56, .50), P["core"], 10, 7, 2.2)
    out = [core] + leaves(c, (.66, .66, .58), [(58, 112, 9, .28), (32, 84, 8, .28), (6, 56, 6, .26)], axis=(-.12, 0, 1), seed=2, droop=.18)
    out += leaves((c[0] - .06, 0, c[2] + .52), (.32, .32, .16), [(-14, 86, 5, .17)], seed=4, droop=.05)
    kit.lr(slot, opt, "UpperArm", "fixed", out)


def bracers(kit, g, slot, opt):
    """Two gold bands on the forearm, the lower one pointed, a darker wood guard between them and a leaf clump on the outer side."""
    b = Block(BC.rows_of(g)["LowerArm"])
    lo, hi = g.wr + .04, g.el + .10
    guard = BC.bark(b.solid(P["wood_dk"], lo, hi, off=.05, bevel=.04, m=3, arc=3, flat=1, seg=1), 20, P["wood_dk"], P["groove"], 25, .32)
    peak = lambda p: .12 * max(0.0, 1 - abs(p[0]) / .32) * (1 if p[1] < 0 else .5)  # noqa: E731
    out = [guard, BC.band(b, lo + .08, .07, .06, .05, P["gold"], lambda p: -peak(p)), BC.band(b, hi - .06, .07, .055, .05, P["gold"], lambda p: .5 * peak(p))]
    fan = [(-6, .74, .21), (-52, .68, .21), (44, .66, .20), (-100, .52, .19), (92, .48, .18), (-24, .46, .18), (170, .32, .16)]
    out += BC.sprig((g.xa + .54, -.14, g.el - .06), (1, -.45, .30), fan, P["leaf"], P["leaf_tip"], P["leaf_dk"])
    kit.lr(slot, opt, "LowerArm", "fixed", out)


def shin_bands(kit, g, slot, opt):
    """A gold band arching over the instep of each foot and a small leaf clump on the outer front of the shin."""
    leg = Block(BC.rows_of(g)["LowerLeg"])
    arch = lambda p: .20 * max(0.0, 1 - (p[0] / .58) ** 2) * (1 if p[1] < 0 else -.4) - .06  # noqa: E731
    out = [BC.band(leg, g.an + .24, .07, .07, .06, P["gold"], arch)]
    fan = [(-78, .36, .12), (74, .36, .12), (-30, .36, .13), (28, .36, .13), (165, .24, .11)]
    for side in (-1, 1):                                    # front and back of the shin, a little to the outside
        out += BC.sprig((g.legx + .24, side * .54, g.an + .58), (.35, side, .12), fan, P["leaf"], P["leaf_tip"], P["leaf_dk"], lean=.08)
    kit.lr(slot, opt, "LowerLeg", "fixed", out)
    f = BC.foot_rows(g)
    x = g.footx
    toes = [sweep([(x + dx, f[0][2] - f[0][4] - .012, .06), (x + dx * 1.02, f[1][2] - f[1][4] - .008, .30), (x + dx * .9, -.80, g.an + .10), (x + dx * .85, -.62, g.an + .17)], .022, .012, (0, -1, .3), P["groove"], 4, 6, 3.0)
            for dx in (-.24, .20)]
    kit.lr(slot, opt, "Foot", "fixed", toes)


# ---------------------------------------------------------------- torso, belt, skirt
def planks(kit, g, slot, opt):
    """Raised slabs of bark on the chest: a tall one on his left and a short broken one under the right shoulder."""
    w, z0, out = g.w, g.z0, []
    y = lambda x, z: abs(g.surf(x, z)) + .045  # noqa: E731
    hem = lambda x: w + .22 - .10 * abs(math.sin(9 * x))  # noqa: E731
    for i, (a, b, top, low) in enumerate(((-.12, .18, z0 - .10, hem), (.20, .52, z0 - .08, hem), (.54, .84, z0 - .10, lambda x: w + .50 + .3 * (x - .54)),
                                          (-.80, -.48, z0 - .10, lambda x: z0 - .42 - .30 * (x + .80)), (-.46, -.14, z0 - .10, lambda x: z0 - .55 - 1.0 * (x + .46)))):
        c = BC.hang(np.linspace(a, b, 4), lambda x, top=top: top, low, y, .09, -1, mix(P["wood"], P["wood_lt"], .25 + .6 * BC.noise(i, 5)), 6)
        out.append(c)
    for i, (a, b) in enumerate(((-.70, -.30), (-.27, .24), (.27, .72))):
        out.append(BC.hang(np.linspace(a, b, 4), lambda x: z0 - .10, lambda x, i=i: w + .24 + .08 * math.sin(11 * x + i), y, .09, 1, mix(P["wood"], P["wood_lt"], .15 + .5 * BC.noise(i, 9)), 6))
    for x, z1, z2, side in ((.03, .30, .95, -1), (.36, .55, 1.35, -1), (.68, .80, 1.25, -1), (-.55, .35, .95, -1), (.0, .5, 1.3, 1), (-.48, .4, 1.1, 1), (.50, .6, 1.2, 1)):      # cracks
        line = [(x, w + z1), (x + .03, w + (z1 + z2) / 2), (x - .01, w + z2)]
        lift = .012 if not (x == -.55 and side == -1) else -.035
        out.append(BC.trim(line, y, side, P["groove"], lambda t: .021 * np.sin(np.pi * np.clip(t, .03, .97)) + .004, .012, lift))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def small_leaf(x, z, dx, dz, wd, y, side):
    """Leaf of the emblem, flat on the plane at distance y."""
    a, b = np.array((x, side * y, z)), np.array((x + dx, side * y, z + dz))
    return BC.leaf([a, (a + b) / 2, b], wd, (0, side, 0), P["emblem_leaf"], P["emblem_leaf"], mix(P["emblem_leaf"], P["emblem"], .45), .03)


def emblem(z, y, side, s=1.0):
    k = [(0, -.46), (.33, -.23), (.33, .23), (0, .46), (-.33, .23), (-.33, -.23)]
    pts = lambda q: [(a * q * s, z + b * q * s) for a, b in k]  # noqa: E731
    out = [BC.polygon(pts(1), y, side, P["gold"], .10, .86), BC.polygon(pts(.76), y + .075, side, P["emblem"], .035, .94)]
    yy = y + .13
    out.append(sweep([(0, side * yy, z - .28 * s), (0, side * yy, z - .05 * s)], .022 * s, .02, (0, side, 0), P["emblem_leaf"], 4, 3, 3.0))
    return out + [small_leaf(0, z - .10 * s, 0, .36 * s, .095 * s, yy, side), small_leaf(-.01, z - .17 * s, -.18 * s, .20 * s, .07 * s, yy - .01, side), small_leaf(.01, z - .17 * s, .18 * s, .20 * s, .07 * s, yy - .01, side)]


def belt(kit, g, slot, opt):
    """Dark belt between two gold edges with the hexagonal leaf emblem, a smaller one at the back."""
    z = g.w + .02
    b = Block([(z - .20, 0, 0, .98, .65, .20), (z + .20, 0, 0, .98, .65, .20)])
    out = [b.solid(P["leather"], bevel=.04, m=2, arc=3, flat=0, seg=1), BC.band(b, z + .15, .02, .05, .04, P["gold"]), BC.band(b, z - .16, .015, .04, .035, P["leather_dk"])]
    out += emblem(z, .67, -1) + emblem(z, .67, 1, .82)
    kit.put(slot, opt, "LowerTorso", "fixed", out)


def skirt(kit, g, slot, opt):
    """Wooden tabard of three pointed planks front and back, between them leaves hanging from the belt over the thighs in two rows."""
    top, out = g.w - .12, []
    y = lambda x, z: .62 + .10 * float(np.clip((g.w - z) / 1.2, 0, 1)) - .06 * abs(x)  # noqa: E731
    for side, low in ((-1, .02), (1, -.10)):
        for a, b, tip, drop, c in ((-.42, -.15, -.18, .22, "wood_dk"), (-.14, .15, .0, -.12 if side > 0 else -.06, "wood"), (.16, .42, .19, .30, "wood_dk")):
            hem = lambda x, tip=tip, drop=drop, low=low: g.kn + low + drop + .9 * abs(x - tip)  # noqa: E731
            xs = sorted({a, b, min(max(tip, a), b), (a + b) / 2})
            out.append(BC.hang(xs, lambda x: top, hem, y, .09, side, P[c]))
        for x in (-.05, .06):
            out.append(BC.trim([(x, top - .30), (x + .015, g.kn + .55), (x, g.kn + .30)], y, side, P["groove"], lambda t: .022 * np.sin(np.pi * np.clip(t, .03, .97)) + .004, .012))
    # leaves: (place 0..1 from beside the front tabard round the hip to the rear one, length, half width, distance); the short upper row lies on the long lower one
    lower, upper = [(t, .80, .20, .0) for t in (.06, .20, .36, .5, .64, .80, .94)], [(t, .50, .19, .07) for t in (.0, .13, .28, .43, .57, .72, .87, 1.0)]
    b = Block([(top - 1.1, 0, 0, 1.12, .74, .34), (top, 0, 0, .95, .61, .30)])
    half = b.section(top, 0, 8, 12)
    run = [i for i in range(len(half)) if half[i][0] > .58]                # his left side, front to back
    low_ring = b.section(top - 1.1, 0, 8, 12)
    for s in (-1, 1):
        for i, (t, ln, wd, lift) in enumerate(lower + upper):
            ln *= .88 + .24 * BC.noise(i, 5 + s)
            at = lambda k, t=t, ln=ln: [np.interp(t * (len(run) - 1), range(len(run)), [half[j][q] + (low_ring[j][q] - half[j][q]) * k * ln / 1.1 for j in run]) for q in (0, 1)]  # noqa: E731
            x, yy = at(0)
            nrm = np.array((max(0.0, x - .62) * 2.6, yy * 1.6, .12))
            nrm /= np.linalg.norm(nrm)
            path = [np.array((*at(k), top + .03 - ln * k)) + nrm * (.03 + lift + bulge) for k, bulge in ((0, 0), (.5, .05), (1, .02))]
            path[2][0] += .07 * (BC.noise(i, 8) - .3)
            flip = np.array((s, 1, 1))
            out.append(BC.leaf([q * flip for q in path], wd, nrm * flip, mix(P["leaf"], P["leaf_dk"], .25 * BC.noise(i, 6)), P["leaf_tip"], P["leaf_dk"]))
    kit.put(slot, opt, "LowerTorso", "fixed", out)


BUILDERS = {
    "body.treant_bark": (body, "treant_bark"), "head.treant_block": (head, "treant_block"), "eyes.treant_ink": (eyes, "treant_ink"), "face.treant_smirk": (face, "treant_smirk"),
    "crown.treant_trees": (trees, "treant_trees"), "torso.treant_planks": (planks, "treant_planks"), "shoulders.treant_leaves": (shoulder_leaves, "treant_leaves"),
    "bracers.treant_leafy": (bracers, "treant_leafy"), "belt.treant_emblem": (belt, "treant_emblem"), "tasset.treant_skirt": (skirt, "treant_skirt"), "boots.treant_bands": (shin_bands, "treant_bands"),
}
NOTES = {
    "body.treant_bark": "Bulky blocky R15 body of grooved wood with big block fists.", "head.treant_block": "Wooden head in the shape of the player head (shared Robelior form) with fine grooves.", "eyes.treant_ink": "Black oval eyes.",
    "face.treant_smirk": "Angry brows and smirk.", "crown.treant_trees": "Two small trees with forked trunks and flat leaf crowns out of the upper corners of the head.", "torso.treant_planks": "Raised bark planks and cracks on chest and back.",
    "shoulders.treant_leaves": "Thick leaf clumps over the shoulders.", "bracers.treant_leafy": "Wooden forearm guards with two gold bands and a leaf clump.", "belt.treant_emblem": "Dark belt with gold edge and a hexagonal leaf emblem, front and back.",
    "tasset.treant_skirt": "Pointed wooden tabard front and back and hanging leaves over the thighs.", "boots.treant_bands": "Gold bands over the insteps, small leaf clumps on the shins, toe grooves.",
}
_all = list(BUILDERS)
PRESETS = {"treant_common": ("Common", [p for p in _all if not p.startswith("bracers.")]), "treant_uncommon": ("Uncommon", _all), "treant_rare": ("Rare", _all), "treant_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="TREANT", id=ID, script="enemy_treant.py", race="treant", role="brute", target=TARGET_TOP, scales=SCALES, base_scales=BASE, figure=BC.Brute, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=34000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("crown",), stand_arms=(3, -7, 0),
    uploaded=True, current_ids=True, upload_date="2026-12-30", review_date="2026-12-30", sheet="enemy-large-20261229", test="tests/enemy-big-toy.test.mjs", helpers="enemy_brute_common.py, enemy_common.py",
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dry grey wood without bracers; Rare has teal leaves on dark wood, Legendary autumn fire colours on near-black wood.",
    description="Enemy Treant in the blocky toy style of the owner's overview sheet of the big enemies: grooved wooden block body, wooden head shaped like the player head with brows and smirk, two small trees on the head, leaf clumps on shoulders, forearms and shins, belt with a hexagonal leaf emblem, leaf skirt with a pointed wooden tabard, gold bands on arms and feet. 15 rigid R15 parts plus separate gear meshes; head part top 9.5 studs, the tree crowns reach higher; hands empty.",
    weapon_note="hands stay empty, the sheet shows no weapon. Not in the game yet: no enemy template, no entry in src/server/EnemyWeapons.luau.",
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
