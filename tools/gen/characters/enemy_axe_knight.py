"""Enemy "Axe knight" (R15, rigid per-part meshes) in the blocky toy style, after the owner's hand-made cardboard figure (four photos, 2026-12-30).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_axe_knight.py -- [--stats] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]

Taken from the cardboard: flat-topped barrel helm with the angry V-shaped eye slit that runs into a nose slit, two breathing slits per cheek and a mark on each
side; V-shaped cuirass and legs of curved overlapping plates; boxy shoulder caps with a chevron; bare hairy forearms and fists; a long axe with one big horned
crescent blade, held in the right hand. Adapted to the game: steel with dark seams and brass trims, red cloth, leather belt, steel shoes, wood and steel axe.
Head part top 5.3 studs, the helm reaches higher. The axe is its own mesh on the RightHand part (slot weapon), so it can be left out or replaced.
Shared body and gear: enemy_toy_common.py. Own procedural work, deterministic.
"""
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402

np = D.np
EC.VIEWS = {**EC.VIEWS, "three-quarter-left": (36, 8)}        # the side on which the axe does not hide the helm
from toy_lib import Block, ball, grid, mirror, plate, sweep  # noqa: E402

X, REPO, A = D.X, EC.REPO, np.array
ID = "enemy-axe-knight-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-axe-knight.parts.json", "assets/characters/robelior-axe-knight.presets.json"
DEFAULT_PRESET = "axe_knight_uncommon"
TARGET_TOP = 5.3


def knight_scales():
    """The toy proportions with a broader chest (the cardboard torso is a wide V), heights fitted to the head-top target."""
    base = {**TC.BASE_SCALES, "UpperTorso": (.98, .95, .95)}
    k = TARGET_TOP / EC.head_top(D.R.Rig(base))
    return {p: (w, round(h * k, 6), d) for p, (w, h, d) in base.items()}


SCALES = knight_scales()
BASE = dict(skin="#E2A276", hair="#94603F", steel="#8D97A8", steel_hi="#B4BECC", steel_dk="#596273", seam="#20232B", ink="#121318", brass="#D9A23C", cloth="#A5262B", cloth_dk="#741A20",
            leather="#6E4530", leather_dk="#432A1E", pad="#5B4334", wood="#8A5A34", wood_dk="#5C3A22", edge="#DDE3EA", sole="#2C2F38")
TIERS = {"Uncommon": dict(BASE)}
P = {}


# ---------------------------------------------------------------- helpers
def lame(block, zb, zt, off, col, rise=0.0, lip=.045, flat=5, arc=3, rows_=None, mid=False):
    """Armour plate wrapped round a block, its lower edge a smile curve: zb in the middle of the front and back, rise higher at the sides."""
    zm = (zb + zt) / 2
    base = block.section(zm, off, arc, flat)
    cx, hx = block.at(zm)[0], np.abs(base[:, 0] - block.at(zm)[0]).max()
    low = zb + rise * np.clip(np.abs(base[:, 0] - cx) / hx, 0, 1) ** 2
    rows = []
    for t, dz, o in rows_ or ((0, 0, -lip), (0, .012, 0), *(((.8, 0, 0),) if mid else ()), (1, -.03, 0), (1, 0, -lip)):
        z = low + (zt - low) * t + dz
        rows.append([block.section(q, off + o, arc, flat)[i] for i, q in enumerate(z)])
    g = grid(A(rows), col)
    g.sharp = 50
    return g


def plates(block, rows, cols, seam, flat=5, arc=3, mid=False):
    """Overlapping plates from bottom to top, rows (zb, zt, rise); every plate stands .04 further out and has the dark drawn line under its edge."""
    out = []
    for k, (zb, zt, rise) in enumerate(rows):
        out.append(lame(block, zb, zt, .04 * k, cols[k % len(cols)], rise, flat=flat, arc=arc, mid=mid))
        if k:
            out.append(lame(block, zb - .055, zb + .05, .04 * k - .012, seam, rise, flat=flat, arc=arc, rows_=((0, 0, -.05), (0, 0, 0), (1, 0, 0))))
    return out


def grow(outline, d):
    """Closed outline moved out by d (mitred, mitres limited)."""
    o = A(outline, float)
    if np.sum(o[:, 0] * np.roll(o[:, 1], -1) - np.roll(o[:, 0], -1) * o[:, 1]) < 0:
        o = o[::-1]
    e = np.roll(o, -1, 0) - o
    n = np.stack([e[:, 1], -e[:, 0]], 1) / np.linalg.norm(e, axis=1)[:, None]
    m = n + np.roll(n, 1, 0)
    m /= np.maximum((m * m).sum(1), .9)[:, None]
    return o + 2 * d * m


def lay(comps, block, off, side=-1):
    """Ornaments modelled in the XZ plane (front -Y) onto the front (or back) of a block."""
    for c in comps:
        if side > 0:
            c.v[:, :2] *= -1
        c.v[:, 1] += [float(block.y(x, z, side)) + side * off for x, z in c.v[:, [0, 2]]]
    return comps


def sym(half):
    """Right half of an outline (from the top middle to the bottom middle) mirrored to a closed one."""
    return [*half, *[(-x, z) for x, z in half[::-1] if x > 0]]


# ---------------------------------------------------------------- blocks the armour follows
def chest_block(g):
    w, z0 = g.w, g.z0
    return Block([(w - .06, 0, 0, .76, .46, .18), (w + .55, 0, 0, .84, .52, .21), (z0 - .50, 0, 0, .94, .55, .22), (z0 - .14, 0, 0, .95, .52, .22), (z0 + .03, 0, 0, .82, .44, .20)])


def helm_block(g):
    z = g.z0
    return Block([(z - .04, 0, 0, .80, .76, .40), (z + .75, 0, 0, .845, .80, .41), (g.top + .13, 0, 0, .80, .76, .39)])


# ---------------------------------------------------------------- slots
def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["pad"], pelvis=P["leather_dk"], upper_arm=P["pad"], lower_arm=P["skin"], hand=P["skin"], leg=P["leather_dk"]))


def head(kit, g, slot, opt):
    """The shared head form in a coarse mesh (it is hidden in the helm) and the neck stub."""
    hd = g.hd
    neck = Block([(hd.z0 - .22, 0, .02, .40, .38, .14), (hd.chin + .24, 0, .02, .40, .38, .14)]).solid(P["skin"], bevel=.02, m=2, arc=3, flat=0, seg=1)
    kit.put(slot, opt, "Head", "fixed", g.on_head([hd.solid(P["skin"], m=4, arc=4, flat=2, seg=4), neck]))


def helm(kit, g, slot, opt):
    """Barrel helm: closed steel barrel, dark band and brass line below and a flat top with a dark rim."""
    b, z, top = helm_block(g), g.z0, g.top + .13
    out = [b.solid(P["steel"], bevel=.03, top=.09, m=3, arc=5, flat=4, seg=2),
           b.solid(P["steel_dk"], z - .05, z + .13, off=.035, bevel=.025, m=2, arc=5, flat=2, seg=1), b.solid(P["brass"], z + .12, z + .17, off=.028, bevel=.015, m=2, arc=5, flat=2, seg=1),
           b.solid(P["steel_dk"], top - .20, top - .05, off=.03, bevel=.025, m=2, arc=5, flat=2, seg=1)]
    kit.put(slot, opt, "Head", "fixed", out)


def visor(kit, g, slot, opt):
    """The drawn face: angry V-shaped eye slit joined to the nose slit, in a raised bright frame, two breathing slits per cheek and a small brass wing on each side of the helm."""
    b, z, e = helm_block(g), g.z0, g.z0 + .86
    slit = sym([(0, .015), (.10, .03), (.24, .10), (.45, .20), (.47, .13), (.40, -.02), (.24, -.10), (.075, -.12), (.055, -.60), (0, -.62)])
    slit = [(x, q + e) for x, q in slit]
    out = [plate([grow(slit, .06), slit], .034, .018, P["steel_hi"], 1), plate([grow(slit, .02)], .016, .006, P["ink"], 0)]
    for s in (-1, 1):
        for x, h in ((.22, -.36), (.36, -.27)):
            q = [(s * x + dx, e + h + dz) for dx, dz in ((-.028, -.085), (.028, -.085), (.028, .085), (-.028, .085))]
            out.append(plate([q], .016, .006, P["ink"], 0))
    out = lay(out, b, .008)
    wing = [(-.30, -.10), (-.16, .03), (.02, .10), (.37, .34), (.30, .17), (.41, .17), (.29, .03), (.36, .00), (.18, -.10), (.02, -.17), (-.18, -.18)]
    for s in (-1, 1):
        for c, x in ((plate([grow(wing, .035)], .03, .012, P["seam"], 1), .0), (plate([wing], .035, .015, P["brass"], 1), .03)):
            u, y, h = c.v.T.copy()
            zz = z + .92 + h
            half = np.interp(zz, b.r[:, 0], b.r[:, 3])
            c.v = np.stack([s * (half + x - y), u + .06, zz], 1)
            out.append(c.outward())
        for y in (-.25, .25):
            out.append(ball((s * (.80 + .035), y, z + .04), (.03, .035, .035), P["brass"], 8, 5))
    kit.put(slot, opt, "Head", "fixed", out)


def cuirass(kit, g, slot, opt):
    b, w, z0 = chest_block(g), g.w, g.z0
    out = plates(b, [(w - .04, w + .75, 0.0), (w + .33, z0 - .45, .17), (z0 - .72, z0 + .01, .17)], (P["steel"], P["steel"], P["steel_hi"]), P["seam"], mid=True)
    for side in (-1, 1):                                          # round neck plate, front and back
        t = np.linspace(math.pi, 2 * math.pi, 15)
        disc = [(.47 * math.cos(a), z0 - .06 + .36 * math.sin(a)) for a in t]
        edge = [(1.05 * x, z) for x, z in disc]
        y = lambda x, z: float(b.y(x, z, side)) + side * .115  # noqa: E731
        out += lay([plate([disc], .05, .02, P["steel_dk"], 1)], b, .09, side)
        out.append(sweep([(x, y(x, z), z) for x, z in edge], .034, .034, (0, side, 0), P["brass"], 6, 22, 2.4))
        for s in (-1, 1):
            for x, z, o in ((.74, z0 - .40, .085), (.66, w + .66, .045)):
                out.append(ball((s * x, float(b.y(s * x, z, side)) + side * o, z), (.036, .03, .036), P["brass"], 8, 5))
    out.append(TC.prism(z0 - .10, z0 + .10, 0, 0, .60, .50, .30, P["leather_dk"], bevel=.05, arc=4))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def pauldrons(kit, g, slot, opt):
    """Boxy shoulder caps like the cardboard sleeves, in two plates, with a brass chevron on the front and back."""
    xa, sh = g.xa + .05, g.sh
    b = Block([(sh - .52, xa + .02, 0, .43, .45, .16), (sh + .05, xa, 0, .45, .47, .18), (sh + .36, xa - .02, 0, .39, .40, .20)])
    out = [lame(b, sh - .52, sh + .05, 0, P["steel"], 0, flat=4), lame(b, sh - .255, sh - .14, .03, P["seam"], .10, flat=4, rows_=((0, 0, -.05), (0, 0, 0), (1, 0, 0))),
           b.solid(P["steel_hi"], sh - .05, sh + .36, off=.04, bevel=.03, top=.16, m=2, arc=4, flat=4, seg=2), lame(b, sh - .20, sh + .02, .04, P["steel_hi"], .10, flat=4)]
    for side in (-1, 1):
        chev = [(xa - .17, sh + .16), (xa, sh + .02), (xa + .17, sh + .16)]
        out.append(sweep([(x, side * (.47 + .05), z) for x, z in chev], .034, .024, (0, side, 0), P["brass"], 6, 9, 3.0))
    kit.lr(slot, opt, "UpperArm", "fixed", out)


def forearms(kit, g, slot, opt):
    """Bare forearms with the drawn curly hairs, and a narrow leather strap at the wrist."""
    xa, wr, el = g.xa, g.wr, g.el
    arm = Block([(wr - .06, xa, 0, .31, .31, .14), (el + .08, xa, 0, .34, .34, .15)])
    out = [arm.solid(P["leather"], wr - .02, wr + .10, off=.035, bevel=.025, m=2, arc=3, flat=0, seg=1)]
    # x, height over the wrist, turn, size, share of a full circle: short bent hairs between a few real curls
    curls = ((-.17, .24, .4, .07, .35), (.02, .27, 2.6, .045, .80), (.17, .33, 4.0, .08, .30), (-.08, .40, 5.2, .08, .33), (.09, .47, .9, .05, .85), (-.19, .52, 3.4, .045, .75), (.19, .56, 1.7, .07, .32))
    for face in range(3):                                         # front, outside, back
        for k, (x, h, turn, size, share) in enumerate(curls):
            t = np.linspace(0, 2 * math.pi * share, 5 if share < .5 else 7) + turn + face * (1.1 + .5 * k)
            u, q = x + size * np.cos(t), wr + h + .03 * math.sin(3 * face + k) + size * .85 * np.sin(t)
            r = .31 + .03 * (h + .06) / .87 + .003
            pts = {0: [(xa + a, -r, c) for a, c in zip(u, q)], 1: [(xa + r, a, c) for a, c in zip(u, q)], 2: [(xa - a, r, c) for a, c in zip(u, q)]}[face]
            out.append(sweep(pts, .009, .009, ((0, -1, 0), (1, 0, 0), (0, 1, 0))[face], P["hair"], 3, len(pts), 2.0))
    kit.lr(slot, opt, "LowerArm", "fixed", out)


def belt(kit, g, slot, opt):
    TC.belt(kit, g, slot, opt, P["leather"], P["brass"], P["leather_dk"], pouches=())


def tabard(kit, g, slot, opt):
    """Narrow red cloth between the legs, front and back, with a darker border and a point."""
    top, bot = g.w - .16, g.kn + .02
    out = []
    for side in (-1, 1):
        shape = [(-.24, top), (.24, top), (.27, bot + .16), (0, bot), (-.27, bot + .16)]
        inner = [(-.17, top), (.17, top), (.19, bot + .215), (0, bot + .10), (-.19, bot + .215)]
        for o, d, y, c in ((shape, .035, .54, P["cloth_dk"]), (inner, .03, .565, P["cloth"])):
            p = plate([o], d, .015, c, 1)
            p.v[:, 1] += -y
            if side > 0:
                p.v[:, :2] *= -1
            out.append(p)
    kit.put(slot, opt, "LowerTorso", "fixed", out)


def legs(kit, g, slot, opt):
    xl, kn, hp, an = g.xl, g.kn, g.hp, g.an
    up = Block([(kn - .03, xl, 0, .39, .43, .15), (hp + .12, xl, 0, .40, .45, .16)])
    low = Block([(an - .02, xl, 0, .385, .43, .15), (kn + .02, xl, 0, .375, .42, .15)])
    kit.lr(slot, opt, "UpperLeg", "fixed", plates(up, [(kn - .02, kn + .45, 0), (kn + .24, hp + .12, .10)], (P["steel"], P["steel_hi"]), P["seam"], 4, 2))
    kit.lr(slot, opt, "LowerLeg", "fixed", plates(low, [(an - .01, an + .5, 0), (an + .30, kn - .03, .10)], (P["steel"], P["steel_hi"]), P["seam"], 4, 2))


def shoes(kit, g, slot, opt):
    fx, an = g.fx, g.an
    kit.lr(slot, opt, "Foot", "fixed", [TC.prism(0, .13, fx, -.14, .42, .60, .19, P["sole"], bevel=.035, m=1),
                                        TC.blk([(.11, fx, -.14, .40, .58, .19), (an + .06, fx, -.08, .39, .50, .19)], P["steel_dk"], bevel=.03, top=.13, m=2, seg=2)])


def axe(kit, g, slot, opt):
    """Long axe in the right fist, across the forearm: in the rest pose the haft points forward (-Y) and the blade hangs down (-Z). One horned crescent as cut from cardboard."""
    x0, z0 = -g.xa, g.wr - .40
    at = lambda s, e=0.0, t=0.0: (x0 + t, -s, z0 - e)  # s: along the haft from the fist to the head, e: towards the edge, t: across  # noqa: E731
    haft = [at(-1.30, .05), at(-.60, .01), at(.4), at(1.6, .0), at(3.02)]
    out = [sweep(haft, .085, .105, (0, 0, 1), P["wood"], 8, 14, 2.6)]
    out += [sweep([at(a), at((a + b) / 2), at(b)], .108, .128, (0, 0, 1), c, 8, 5, 2.6, ends=.12) for a, b, c in
            ((-.62, .62, P["leather_dk"]), (1.62, 1.80, P["brass"]), (2.08, 2.80, P["steel_dk"]), (2.86, 3.06, P["brass"]))]
    out += [sweep([at(a, .01), at(a + .04, .01), at(a + .08, .01)], .122, .142, (0, 0, 1), P["leather"], 8, 4, 2.6) for a in (-.60, -.42, .38, .52)]
    out.append(sweep([at(-1.42, .055), at(-1.33, .052), at(-1.20, .045)], .115, .135, (0, 0, 1), P["steel_dk"], 8, 6, 2.6, ends=.2))
    # blade outline (e, s) round the middle of the head at s = 2.44: neck, notch, upper horn, crescent, long lower horn that hooks back to the haft
    outer = [(.56, 1.00), (.84, .74), (1.05, .38), (1.13, .02), (1.09, -.34), (.93, -.68), (.67, -.96), (.34, -1.12)]
    inner = [(.50, -.84), (.56, -.62), (.48, -.38), (.30, -.25), (.05, -.25), (.05, .22), (.27, .22), (.41, .32), (.50, .52), (.50, .76)]
    fine = [tuple(q) for q in D.T.curve(outer, 21)]
    push = lambda q, k: [(e + k * math.sin(math.pi * i / (len(q) - 1)) ** .7, s) for i, (e, s) in enumerate(q)]  # noqa: E731
    back = [(e - .13 * math.sin(math.pi * i / 20) ** .7, s) for i, (e, s) in enumerate(fine)]
    shapes = [([[*fine, *inner]], .075, .028, P["steel"]), ([[*push(fine, .11), *back[::-1]]], .042, .036, P["edge"])]
    for o, d, bev, c in shapes:
        p = plate(o, d, bev, c, 1)
        e, t, s = p.v.T.copy()
        p.v = np.stack([x0 + t, -(2.44 + s), z0 - e], 1)
        out.append(p.outward())
    for t in (-1, 1):
        out += [ball(at(2.44 + s, .30, t * .075), (.03, .05, .05), P["brass"], 8, 5) for s in (-.13, .13)]
    kit.put(slot, opt, "RightHand", "fixed", out)


BUILDERS = {
    "body.axe_knight_body": (body, "axe_knight_body"), "head.axe_knight_head": (head, "axe_knight_head"), "helmet.axe_knight_barrel": (helm, "axe_knight_barrel"),
    "face.axe_knight_visor": (visor, "axe_knight_visor"), "torso.axe_knight_cuirass": (cuirass, "axe_knight_cuirass"), "shoulders.axe_knight_caps": (pauldrons, "axe_knight_caps"),
    "bracers.axe_knight_bare": (forearms, "axe_knight_bare"), "belt.axe_knight_belt": (belt, "axe_knight_belt"), "tasset.axe_knight_cloth": (tabard, "axe_knight_cloth"),
    "legs.axe_knight_plates": (legs, "axe_knight_plates"), "boots.axe_knight_shoes": (shoes, "axe_knight_shoes"), "weapon.axe_knight_axe": (axe, "axe_knight_axe"),
}
NOTES = {
    "body.axe_knight_body": "Blocky R15 body: padded sleeves, bare forearms and block fists.", "head.axe_knight_head": "Plain player-shaped head without a face, fully inside the helm.",
    "helmet.axe_knight_barrel": "Flat-topped barrel helm with dark bands and a brass line.",
    "face.axe_knight_visor": "Angry V-shaped eye slit joined to a nose slit in a raised frame, two breathing slits per cheek, a small brass wing on each side of the helm.",
    "torso.axe_knight_cuirass": "V-shaped cuirass of three overlapping curved plates with a round neck plate, front and back.",
    "shoulders.axe_knight_caps": "Boxy two-plate shoulder caps with a brass chevron.", "bracers.axe_knight_bare": "Curly hairs on the bare forearms and a leather wrist strap.",
    "belt.axe_knight_belt": "Leather belt with a square brass buckle.", "tasset.axe_knight_cloth": "Narrow pointed red cloth, front and back.",
    "legs.axe_knight_plates": "Curved overlapping plates on thighs and shins.", "boots.axe_knight_shoes": "Steel shoes with dark soles.",
    "weapon.axe_knight_axe": "Long one-sided axe with a horned crescent blade; own mesh on the RightHand part.",
}
PRESETS = {DEFAULT_PRESET: ("Uncommon", list(BUILDERS))}
REVIEW = "Built in Blender and reviewed on front, side, rear and three-quarter renders against the photos of the owner's cardboard figure by the Claude worker on 2026-12-30 (not by the owner)."
STATUS = "built in Blender, rendered and compared with the photos of the owner's cardboard figure; not uploaded, not imported or tested in Studio; not wired into the game, no animation"


class Knight(TC.Model):
    """The shared model with the texts of this figure (cardboard photos instead of the enemy sheet) and the axe recorded in the spec."""

    def status(self):
        return STATUS

    def write_data(self):
        super().write_data()
        data = EC.load_json(PARTS_REL)
        for p in data["parts"]:
            p["sheet"] = "owner-cardboard-axe-knight-20261230"
            p["states"]["blender"]["evidence"] = REVIEW
        self._dump(PARTS_REL, data)

    def write_spec(self, rig, meshes, preset, summaries):
        super().write_spec(rig, meshes, preset, summaries)
        path = REPO / f"assets/specs/{ID}.json"
        spec = json.loads(path.read_text(encoding="utf-8"))
        spec["provenance"] = (f"procedural, own work: generated by the script above on top of the pinned generator of commit {EC.DEPS_COMMIT}; the design is the owner's own hand-made cardboard "
                              "figure, looked at on four photos. Nothing was traced or projected, and the photos are not part of the repository.")
        spec["weapons"] = [n for n in meshes if n.startswith("weapon__")]
        spec["validation"] = spec["validation"].replace("tests/enemy-toy.test.mjs", "tests/enemy-axe-knight.test.mjs")
        path.write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")


MODEL = Knight(D, dict(
    name="AXE KNIGHT", id=ID, script="enemy_axe_knight.py", race="axe_knight", role="knight", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=19000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("helmet",), uploaded=False,
    stand={"RightUpperArm": (-14, -5, 0), "RightLowerArm": (-42, 0, 0), "LeftUpperArm": (4, -9, 0), "LeftLowerArm": (-24, 0, 0)},
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); only the default Uncommon preset is built.",
    description="Enemy knight with an axe in the blocky toy style, after the owner's hand-made cardboard figure: flat-topped barrel helm with an angry V-shaped eye and nose slit, V-shaped cuirass "
                "and legs of curved overlapping plates, boxy shoulder caps, bare hairy forearms, red cloth and a long axe with one horned crescent blade in the right hand. 15 rigid R15 parts plus "
                "separate gear meshes; head part top 5.3 studs, the helm reaches higher.",
    weapon_note="the axe is a separate mesh on the RightHand part (slot weapon) and can be left out or replaced; it is not an item of the weapon catalogue and is not wired into the game.",
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
