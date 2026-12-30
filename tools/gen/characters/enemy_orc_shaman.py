"""Enemy "Orc shaman" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_orc_shaman.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Green head (the shared player head) with angry brows, smirk and two tusks, black hair to the neck with a strap and buckle at the back, brass goggles on the forehead,
purple robe with gold trim and pointed shoulder collar, diagonal strap, layered pads, wide sleeves, belt with a potion pouch, long skirt with tabard, a cape with a gold
emblem on the back, green left and gloved right block fist, dark boots. Hands stay empty (no skull staff). Head part top 5.3 studs.
Shared body and gear: enemy_toy_common.py and enemy_toy_robe.py. Own procedural work, deterministic.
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
from toy_lib import Comp, ball, box, plate, sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-orc-shaman-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-orc-shaman.parts.json", "assets/characters/robelior-orc-shaman.presets.json"
DEFAULT_PRESET = "orc_shaman_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.3
SCALES = TC.fit_scales(TARGET_TOP)
DROP = .07                                  # the face sits a little lower than on the player: the goggles cover the forehead

BASE = dict(skin="#83B52C", ink="#1F1810", tusk="#EFE3C4", hair="#2B2327", hair_hi="#3B3137", robe="#5E2F8C", robe_dk="#42205F", panel="#6C379C", under="#38272B", glove="#392A33",
            gold="#DFA63C", leather="#6B4330", leather_dk="#462C20", strap="#553423", brass="#B5813A", lens="#4E9BE0", lens_hi="#D5F0FF", potion="#62C9B0",
            boot="#4B323F", cuff="#C4913A", sole="#2E2024")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, skin="#739A37", robe="#554462", robe_dk="#3A2F44", panel="#604E6E", gold="#998058", cuff="#85704C", lens="#7E99A8", leather="#5A4435", potion="#8AA89A")
TIERS["Rare"] = dict(BASE, robe="#1F5C6E", robe_dk="#153F4C", panel="#287085", lens="#62D08A", potion="#E58AC0")
TIERS["Legendary"] = dict(BASE, skin="#8FC326", robe="#7A2230", robe_dk="#511620", panel="#8E2A3A", gold="#F2C34C", cuff="#F2C34C", lens="#E0524A", leather="#3A2A2E", leather_dk="#261B1F", potion="#FFB24A")
P = {}


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["under"], pelvis=P["under"], upper_arm=P["robe_dk"], lower_arm=P["skin"], hand=P["skin"], hand_r=P["glove"], leg=P["under"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["skin"])


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"], drop=DROP)


def face(kit, g, slot, opt):
    """Brows, smirk and two tusks standing up at the corners of the mouth."""
    eye = g.hd.eye - DROP
    tusks = []
    for s in (-1, 1):
        tri = [(s * .115, eye - .385), (s * .265, eye - .375), (s * .245, eye - .205)]
        tusks.append(plate([tri if s > 0 else tri[::-1]], .062, .016, P["tusk"], 1))
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"], drop=DROP, lift=-.05) + g.on_head(g.hd.on(tusks)))


# ---------------------------------------------------------------- hair and goggles
def back_part(ring, k):
    """The points of a head ring without the face sector, as one run from one front side round the back to the other."""
    keep = ~((ring[:, 1] < -.10 * k) & (np.abs(ring[:, 0]) < .52 * k))
    start = next(i for i in range(len(ring)) if keep[i] and not keep[i - 1])
    idx = [(start + i) % len(ring) for i in range(len(ring))]
    return [i for i in idx if keep[i]]


def hair(kit, g, slot, opt):
    """Black bob: a cap over the crown, a curtain over back and sides down to the neck and two locks in front of the ears."""
    crown = g.hd.crown - g.hd.z0
    line = crown - .24
    cap_rows = [g.ring(h, o) for h, o in ((line, .06), (crown - .17, .09), (crown - .10, .092), (crown - .045, .088), (crown - .012, .083))]
    last = cap_rows[-1].copy()
    last[:, :2] *= .62
    last[:, 2] = g.top + .10
    cap = D.T.grid(np.array(cap_rows + [last]), P["hair"])
    cap.sharp = 45
    heights = (line + .03, 1.02, .92, .76, .60, .44, .28, .13, -.02)
    idx = back_part(g.ring(.8), g.k)
    outer = [[g.ring(h, o)[i] for i in idx] for h, o in zip(heights, (.07, .11, .13, .145, .15, .152, .15, .138, .12))]
    inner = [[g.ring(h, .005)[i] for i in idx] for h in heights]
    out = [cap, RB.slab(outer, inner, P["hair"])]
    rows = np.array(outer)[::-1]                                # the meshed curtain, hem first: strands and locks lie on it
    zs = rows[:, 0, 2]

    def curtain(u, z, axis, keep):
        """Coordinate 1 - axis of the curtain where coordinate axis is u, at height z; keep picks one side of the ring."""
        vals = []
        for row in rows:
            p = row[keep(row)]
            p = p[np.argsort(p[:, axis])]
            vals.append(np.interp(u, p[:, axis], p[:, 1 - axis]))
        return float(np.interp(z, zs, vals))

    for s in (-1, 1):
        lock = [(curtain(y, g.hz(h), 1, lambda r, s=s: s * r[:, 0] > .3), y, g.hz(h)) for h, y in ((.92, -.34), (.70, -.38), (.48, -.37), (.26, -.33), (.04, -.30))]
        out.append(sweep(lock, lambda t: .11 * (1 - t ** 2) + .025, .032, (s, -.3, 0), P["hair_hi"], 6, 11, 2.6))
    for x in (-.40, -.20, 0, .20, .40):                         # parting strands down the back of the head, sunk halfway into the curtain
        pts = [(x, curtain(x, z, 0, lambda r: r[:, 1] > 0) - .004, z) for z in np.linspace(g.hz(.92), g.hz(.02), 10)]
        out.append(sweep(pts, lambda t: .045 * np.sin(np.pi * np.clip(t, .08, .92)) + .006, .018, (0, 1, 0), P["hair_hi"], 4, 10, 2.0))
    kit.put(slot, opt, "Head", "fixed", out)


def goggles(kit, g, slot, opt):
    """Leather strap round the hair with a gold buckle at the back and two brass rims with blue lenses on the forehead."""
    hc = 1.08
    zc = g.hz(hc)
    band = g.ring(hc, .17)
    band[:, 1] = np.where(band[:, 1] < 0, band[:, 1] + .09, band[:, 1])      # in front it lies on the bare forehead
    out = [sweep(band, .035, .085, (0, 0, 1), P["leather"], 4, len(band), 4.0, True)]
    yb = float(band[:, 1].max())
    out += [TC.prism(zc - .11, zc + .11, 0, yb + .045, .13, .025, .02, P["gold"], bevel=.012, m=1), TC.prism(zc - .05, zc + .05, 0, yb + .075, .06, .012, .008, P["leather_dk"], bevel=.006, m=1, seg=1)]
    for s in (-1, 1):
        x = s * .27
        n = g.normal(x, zc)
        fr = D.T.frame(tuple(n), (0, 0, 1))
        c = np.array((x, g.hy(x, zc), zc)) + n * .085
        t = np.radians(np.linspace(0, 360, 12, endpoint=False))
        rim = c + .19 * (np.cos(t)[:, None] * fr[0] + np.sin(t)[:, None] * fr[1])
        out.append(sweep(rim, .062, .065, tuple(n), P["brass"], 4, 12, 3.0, True))
        out.append(ball(tuple(c), (.17, .17, .065), P["lens"], 10, 6, 2.2, fr))
        out.append(ball(tuple(c - fr[0] * .06 + fr[1] * .06 + n * .065), (.048, .048, .014), P["lens_hi"], 8, 5, 2.0, fr))
    out.append(box((0, g.hy(0, zc, .08), zc), (.085, .04, .045), .02, P["brass"], seg=1))
    kit.put(slot, opt, "Head", "fixed", out)


# ---------------------------------------------------------------- clothes
def robe(kit, g, slot, opt):
    w, z0 = g.w, g.z0
    surf = RB.robe_chest(g)
    top, depth, half = z0 - .10, .66, .30
    v_rows = [(z, half * (z - (top - depth)) / depth) for z in (top, z0 - .19, top - depth * .5, top - depth + .02)]      # the V opening, row by row on the chest
    pts = lambda o: [[(x, surf(x, z, o), z) for x in np.linspace(-hw, hw, 3)] for z, hw in v_rows]  # noqa: E731
    out = [RB.top(g, P["robe"]), RB.slab(pts(.012), pts(-.03), P["under"])]
    edge = TC.lay(surf, ((-half * .87, top - .08), (-half * .5, top - depth * .55), (0, top - depth - .01), (half * .5, top - depth * .55), (half * .87, top - .08)), .024)      # from below the collar ring
    out.append(sweep(edge, .04, .03, (0, -1, 0), P["gold"], 4, len(edge), 3.0))
    out.append(TC.strap(g, (.66, z0 - .20), (-.62, w + .12), P["strap"], -1, off=.028, surf=surf))
    x, z = .06, w + .72
    out += [TC.diamond((x, surf(x, z, .055), z), .18, .18, P["gold"]), TC.diamond((x, surf(x, z, .105), z), .08, .08, P["leather_dk"], depth=.025)]
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def mantle(kit, g, slot, opt):
    """Two pointed lapels of the shoulder collar, gold edged, and the collar ring."""
    z0, surf = g.z0, RB.robe_chest(g)
    out = []
    for s in (-1, 1):
        rows = [(z0 - .02, .22, .82), (z0 - .12, .27, .84), (z0 - .19, .31, .85), (z0 - .24, .34, .86), (z0 - .50, .58, .80), (z0 - .66, .68, .70)]
        pts = lambda o: [[(s * x, surf(s * x, z, o), z) for x in np.linspace(a, b, 6)] for z, a, b in rows]  # noqa: E731
        out.append(RB.slab(pts(.072), pts(-.02), P["robe_dk"]))           # over the strap end
        edge = [(.31, z0 - .20), (.42, z0 - .34), (.58, z0 - .50), (.69, z0 - .66), (.81, z0 - .50), (.87, z0 - .22)]
        line = TC.lay(surf, [(s * x, z) for x, z in edge], .056, step=.07)
        out.append(sweep(line, .05, .03, (0, -1, 0), P["gold"], 4, len(line), 4.0))
    t = np.radians(np.linspace(0, 360, 18, endpoint=False))
    ring = np.stack([.74 * np.sin(t), -.50 * np.cos(t), z0 - .08 - .10 * np.clip(np.cos(t), 0, 1) ** 2], 1)
    out.append(sweep(ring, .11, .10, (0, 0, 1), P["robe_dk"], 8, 18, 2.4, True))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


CAPE = ((0.0, .72, None), (.30, .84, .70), (.55, .92, .74), (.78, .98, .90), (1.0, 1.02, 1.06))      # (share of the drop, half width, depth; None = on the torso)


def cape_point(g, u, t):
    """Point of the outer cape face: u -1..1 across, t 0..1 down; the hem comes to a point in the middle."""
    ts, hws = [c[0] for c in CAPE], [c[1] for c in CAPE]
    hw = float(np.interp(t, ts, hws))
    top, bottom = g.z0 - .04, g.an + .60 + .36 * abs(u)
    z = top + (bottom - top) * t
    x = u * hw
    y_top = g.fy(u * CAPE[0][1], top, .12, 1)
    y = float(np.interp(t, ts, [y_top] + [c[2] for c in CAPE[1:]]))
    return x, y - .05 * u * u, z


def cape(kit, g, slot, opt):
    us, ts = np.linspace(-1, 1, 9), np.linspace(0, 1, 10)
    outer = np.array([[cape_point(g, u, t) for u in us] for t in ts])
    inner = outer - [0, .06, 0]
    out = [RB.slab(outer, inner, P["robe"])]
    lift = np.array((0, .02, 0))
    for u in (-.96, .96):
        out.append(sweep([np.array(cape_point(g, u, t)) + lift for t in ts], .06, .035, (0, 1, 0), P["gold"], 4, 14, 4.0))
    for a, b in ((-.96, 0.0), (0.0, .96)):
        out.append(sweep([np.array(cape_point(g, u, .965)) + lift for u in np.linspace(a, b, 5)], .065, .035, (0, 1, 0), P["gold"], 4, 9, 4.0))
    surface = lambda z: cape_point(g, 0, (g.z0 - .04 - z) / (g.z0 - .04 - (g.an + .60)))[1]  # noqa: E731
    emblem = RB.trident(0.0, g.w - .02, P["gold"], 1, 2.1)
    for c in emblem:                                                  # bent onto the flaring cape
        c.v[:, 1] += np.array([surface(z) for z in c.v[:, 2]]) + .022
    out += emblem
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def pads(kit, g, slot, opt):
    RB.pads(kit, g, slot, opt, P["robe"], P["gold"])


def sleeves(kit, g, slot, opt):
    """Upper sleeves in robe cloth over bare green wrists with gold edged bracers."""
    xa, sh, el = g.xa, g.sh, g.el
    kit.lr(slot, opt, "UpperArm", "fixed", [TC.blk([(el - .13, xa, 0, .375, .375, .15), (sh + .20, xa, 0, .39, .39, .18)], P["robe"], bevel=.06)])
    TC.bracers(kit, g, slot, opt, P["robe_dk"], P["gold"])


def belt(kit, g, slot, opt):
    bz, x = g.w - .08, -.56
    vials = []
    for dx in (-.09, .09):
        vials += [TC.prism(bz - .12, bz + .08, x + dx, -.735, .05, .045, .03, P["potion"], bevel=.015, m=1), TC.prism(bz + .07, bz + .15, x + dx, -.735, .03, .03, .02, P["leather_dk"], bevel=.01, m=1, seg=1)]
    pouch = [TC.prism(bz - .50, bz - .08, x, -.63, .21, .11, .06, P["leather"], bevel=.04, m=1), TC.prism(bz - .24, bz - .08, x, -.645, .23, .12, .06, P["leather_dk"], bevel=.03, m=1),
             box((x, -.77, bz - .26), (.035, .02, .05), .012, P["gold"], seg=1)]
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["strap"], pouches=(), extra=pouch + vials)


def skirt(kit, g, slot, opt):
    RB.skirt(kit, g, slot, opt, P["robe_dk"], P["panel"], P["gold"], back=False)        # the cape covers the back
    z = RB.emblem_z(g)
    kit.put(slot, opt, "LowerTorso", "fixed", RB.flaps(g, P["robe_dk"], P["panel"], P["gold"], back=False) + RB.on_flap(g, RB.trident(-.625, z, P["gold"], s=1.15)))


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.shaman_body": (body, "shaman_body"), "head.shaman_head": (head, "shaman_head"), "hair.shaman_bob": (hair, "shaman_bob"), "eyes.shaman_ink": (eyes, "shaman_ink"),
    "face.shaman_tusks": (face, "shaman_tusks"), "goggles.shaman_goggles": (goggles, "shaman_goggles"), "torso.shaman_robe": (robe, "shaman_robe"),
    "mantle.shaman_collar": (mantle, "shaman_collar"), "cape.shaman_cape": (cape, "shaman_cape"), "shoulders.shaman_pads": (pads, "shaman_pads"),
    "bracers.shaman_sleeves": (sleeves, "shaman_sleeves"), "belt.shaman_potions": (belt, "shaman_potions"), "tasset.shaman_skirt": (skirt, "shaman_skirt"),
    "boots.shaman_boots": (boots, "shaman_boots"),
}
NOTES = {
    "body.shaman_body": "Blocky R15 body: dark tunic, green lower arms and left fist, gloved right fist.", "head.shaman_head": "Green head in the shape of the player head (shared Robelior form).",
    "hair.shaman_bob": "Black hair to the neck with two locks in front.", "eyes.shaman_ink": "Black oval eyes.", "face.shaman_tusks": "Angry brows, smirk and two tusks.",
    "goggles.shaman_goggles": "Brass goggles with blue lenses on the forehead, strap with a gold buckle at the back.", "torso.shaman_robe": "Purple robe top with V opening and a diagonal strap with a buckle.",
    "mantle.shaman_collar": "Pointed gold edged lapels and collar.", "cape.shaman_cape": "Long cape with gold edge and emblem on the back.", "shoulders.shaman_pads": "Layered shoulder pads with gold rims.",
    "bracers.shaman_sleeves": "Upper sleeves and gold banded bracers.", "belt.shaman_potions": "Broad belt with square gold buckle, a pouch and two vials.",
    "tasset.shaman_skirt": "Long flared robe: a hip piece and one shell per leg part, so it moves with the legs, front tabard with gold edge and emblem.", "boots.shaman_boots": "Big dark boots with gold cuffs.",
}
_all = ["body.shaman_body", "head.shaman_head", "hair.shaman_bob", "eyes.shaman_ink", "face.shaman_tusks", "goggles.shaman_goggles", "torso.shaman_robe", "mantle.shaman_collar",
        "cape.shaman_cape", "shoulders.shaman_pads", "bracers.shaman_sleeves", "belt.shaman_potions", "tasset.shaman_skirt", "boots.shaman_boots"]
PRESETS = {"orc_shaman_common": ("Common", [p for p in _all if not p.startswith(("shoulders.", "goggles."))]), "orc_shaman_uncommon": ("Uncommon", _all),
           "orc_shaman_rare": ("Rare", _all), "orc_shaman_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="ORC SHAMAN", id=ID, script="enemy_orc_shaman.py", race="orc_shaman", role="caster", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=24000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("hair", "goggles"),
    current_ids=True, helpers="enemy_toy_robe.py, enemy_common.py",
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without goggles and shoulder pads.",
    description="Enemy Orc shaman in the blocky toy style of the owner's enemy overview sheet: green head shaped like the player head with brows, smirk and tusks, black hair, goggles on the forehead, purple robe with gold trim and pointed collar, layered pads, belt with pouch and vials, long skirt with tabard, cape with emblem, dark boots. 15 rigid R15 parts plus separate gear meshes; head part top 5.3 studs, hair and goggles reach higher; hands empty.",
    weapon_note="hands stay empty, the skull staff of the sheet is not baked; the game attaches a dagger at runtime (src/server/EnemyWeapons.luau, template OrcShaman); enemies have no spells and no staff, so it fights in melee. This model is wired behind the switch EldoriaEnemyRigs (default off), melee only; not playtested.", wired=True,
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
