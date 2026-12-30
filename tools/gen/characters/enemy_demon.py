"""Enemy "Demon" (Daemon, R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet of the big enemies (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_demon.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Red head (the shared player head) with angry brows and smirk, two big dark horns, swept dark hair, near-black armour with ember red trim, gold rimmed pauldrons with red
spikes, high gold edged collar, fire gem on the chest, diamond buckle, notched tabard, banded bracers and boots, long flared cape with a spear emblem.
Hands stay empty (no burning sword). Head part top 9.5 studs, horn tips about 10.9.
Bulky shared body: enemy_brute_common.py; shared gear helpers: enemy_toy_common.py and enemy_toy_robe.py. Own procedural work, deterministic.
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
import enemy_toy_robe as RB  # noqa: E402

np = D.np
from toy_lib import Block, mix, plate, sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-demon-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-demon.parts.json", "assets/characters/robelior-demon.presets.json"
DEFAULT_PRESET = "demon_uncommon"           # the colours of the owner's sheet
TARGET_TOP = 9.5
BASE = BC.base_scales()
SCALES = BC.grown(BASE, TARGET_TOP)

COLOURS = dict(skin="#AE2A25", ink="#1A0F10", hair="#552329", hair_hi="#6E3036", horn="#4B2C35", horn_dk="#33202A", horn_tip="#6E3136", armour="#43313A", armour_dk="#2A1F25", under="#2C2228",
               trim="#A63C28", gold="#E0A036", gold_dk="#A86B2A", spike="#93302B", cape="#541F2A", cape_dk="#3D1621", leather="#5E3B2C", leather_dk="#432A22", gem="#F0581E", gem_dk="#7E2418",
               flame="#FFC928", glove="#2E242B", boot="#40303A", sole="#291E25")
TIERS = {"Uncommon": dict(COLOURS)}
TIERS["Common"] = dict(COLOURS, skin="#A24A40", armour="#443A3C", armour_dk="#322B2E", trim="#87503F", spike="#75433A", gold="#97794C", gold_dk="#6F5839", cape="#4C3034", cape_dk="#382428", gem="#B5603A", flame="#D9A64A")
TIERS["Rare"] = dict(COLOURS, skin="#B02A4E", trim="#8B45C4", spike="#6C2F9C", cape="#33204F", cape_dk="#241638", gem="#C457F0", gem_dk="#4A1F70", flame="#F2B8FF", hair="#3A2350", hair_hi="#503170",
                     horn="#38294A", horn_dk="#271D36", horn_tip="#6C4392")
TIERS["Legendary"] = dict(COLOURS, skin="#D3271C", armour="#241A1F", armour_dk="#181216", trim="#FF6A1E", gold="#FFC63E", gold_dk="#C98526", spike="#E2461C", cape="#7A1420", cape_dk="#560E19", horn="#2B1C22",
                          horn_dk="#1D1318", horn_tip="#FF7A24", gem="#FF8A1E", flame="#FFF08A")
P = {}


def body(kit, g, slot, opt):
    BC.body(kit, g, slot, opt, dict(torso=P["armour_dk"], pelvis=P["under"], upper_arm=P["under"], lower_arm=P["under"], hand=P["glove"], leg=P["under"], foot=P["boot"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["skin"])


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"])


def face(kit, g, slot, opt):
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"]))


# ---------------------------------------------------------------- hair and horns
def over_head(g, x, s, off):
    """Point over the head from the brow (s = 0) across the crown to the nape (s = 1), off studs outside it."""
    top = g.top + off
    front, back = g.hy(x, g.hz(1.02)), g.hy(x, g.hz(.85), 0, 1)
    keys = np.array([(0.0, front - off, g.hz(1.08)), (.10, front * .88 - off, g.hz(1.235)), (.24, front * .52, top + .005), (.5, 0, top + .02), (.72, back * .74, top - .01), (.84, back + off - .02, g.hz(1.22)),
                     (1.0, back + off, g.hz(.66))])
    return np.array((x, np.interp(s, keys[:, 0], keys[:, 1]), np.interp(s, keys[:, 0], keys[:, 2])))


def hair(kit, g, slot, opt):
    """Dark hair swept back between the horns: overlapping locks from a point on the forehead over the crown to three locks at the back."""
    out = []
    for x0, x1, s0, s1, w, lift, c in ((-.30, -.26, .30, .90, .21, .015, "hair"), (.30, .26, .30, .90, .21, .015, "hair"), (-.17, -.17, .19, .99, .23, .05, "hair_hi"), (.17, .17, .19, .99, .23, .05, "hair"),
                                       (.03, .0, .015, 1.10, .20, .085, "hair_hi")):
        path = [over_head(g, x0 + (x1 - x0) * k, s0 + (s1 - s0) * k, lift) for k in np.linspace(0, 1, 9)]
        n = [(0, -1, .2)] + [(0, -.5, 1)] + [(0, 0, 1)] * 5 + [(0, 1, .4), (0, 1, 0)]
        out.append(sweep(path, lambda t, w=w: w * np.clip(np.sin(np.pi * np.clip(t, 0, 1) ** 1.3), .02, 1) ** .6, lambda t: .075 * np.clip(np.sin(np.pi * t), .1, 1) ** .5, n, P[c], 7, 14, 2.0, ridge=.35))
    kit.put(slot, opt, "Head", "fixed", out)


def horns(kit, g, slot, opt):
    """Two thick faceted horns: out of the sides of the head, up and back in towards each other."""
    z = g.top
    root = g.hx(0, z - .33)
    col = lambda t: mix(mix(P["horn_dk"], P["horn"], D.T.step(.0, .35, t)), P["horn_tip"], D.T.step(.55, 1.0, t))  # noqa: E731
    out = []
    for s in (1, -1):
        path = [(s * (root - .16), .04, z - .36), (s * (root + .30), .02, z - .38), (s * (root + .66), .0, z - .13), (s * (root + .74), -.02, z + .24), (s * (root + .52), -.05, z + .56), (s * (root + .02), -.09, z + .77)]
        r = lambda t: .30 * (1 - t ** 1.5) ** .85 + .015  # noqa: E731
        horn = sweep(path, r, r, (0, 1, 0), col, 8, 15, 2.0)
        horn.sharp = 28
        out.append(horn)
        for q in (.10, .22):                                    # two dark growth rings near the root
            p = D.T.curve(np.array(path), 40)
            i = int(q * 39)
            d = p[i + 1] - p[i]
            out.append(sweep([p[i] - d * .8, p[i], p[i] + d * .8], lambda t, q=q: r(q) + .022, lambda t, q=q: r(q) + .022, (0, 1, 0), P["horn_dk"], 8, 3, 2.0))
    kit.put(slot, opt, "Head", "fixed", out)


# ---------------------------------------------------------------- armour
def cuirass(kit, g, slot, opt):
    """Breast armour with two chest plates, crossing collar straps, a jagged ember trim over the belly and the fire gem."""
    w, z0 = g.w, g.z0
    out = []
    for s in (-1, 1):                                           # chest plates, their lower edge falling to the outside
        xs = [s * q for q in (.02, .22, .45, .68, .84)]
        hem = lambda x: w + .92 - .22 * D.T.step(.1, .8, abs(x)) + .07 * (abs(abs(x) - .45) < .05)  # noqa: E731
        y = lambda x, z: abs(g.surf(x, z)) + .035 + .05 * float(np.clip((z0 - .3 - z) / .5, 0, 1))  # noqa: E731
        out.append(BC.hang(xs, lambda x: z0 - .14, hem, y, .10, -1, P["armour"], 5))
        edge = [(s * .05, w + 1.30), (s * .30, w + 1.40), (s * .58, z0 - .22), (s * .70, z0 - .12)]
        out.append(BC.trim(edge, y, -1, P["trim"], .055, .035))
        # jagged trim under the plates: up beside the middle, out and down to the flank
        zig = [(s * .02, w + .74), (s * .17, w + .90), (s * .30, w + .74), (s * .52, w + .62), (s * .62, w + .52), (s * .86, w + .64)]
        out.append(BC.trim(zig, lambda x, z: abs(g.surf(x, z)), -1, P["trim"], .048, .035))
        low = [(s * .05, w + .55), (s * .30, w + .48), (s * .60, w + .30)]
        out.append(BC.trim(low, lambda x, z: abs(g.surf(x, z)), -1, P["armour"], .05, .02))
    back = [(-.80, z0 - .16), (-.45, z0 - .30), (0, z0 - .40), (.45, z0 - .30), (.80, z0 - .16)]
    out.append(BC.trim(back, lambda x, z: abs(g.surf(x, z)), 1, P["trim"], .05, .03))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def flame(z, y, col, s=1.0):
    pts = [(0, -.23), (.10, -.15), (.13, -.02), (.09, .10), (.075, .02), (.03, .08), (.02, .24), (-.05, .13), (-.075, .03), (-.10, .09), (-.13, -.04), (-.10, -.15)]
    f = plate([[(x * s, z + q * s) for x, q in pts]], .02, .008, col, 1)
    f.v[:, 1] += y
    return f


def fire_gem(kit, g, slot, opt):
    """Fire gem in a pointed ember red setting on the chest."""
    z = g.w + 1.10
    y = abs(g.surf(0, z)) + .07
    k = [(0, -.50), (.36, 0), (0, .46), (-.36, 0)]
    pts = lambda q: [(x * q, z + h * q) for x, h in k]  # noqa: E731
    out = [BC.polygon(pts(1.0), y, -1, P["trim"], .10, .86), BC.polygon(pts(.76), y + .08, -1, P["gold_dk"], .04, .94), BC.polygon(pts(.66), y + .10, -1, P["gem_dk"], .04, .85), flame(z - .02, -(y + .16), P["gem"], 1.12),
           flame(z - .06, -(y + .185), P["flame"], .74)]
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def collar(kit, g, slot, opt):
    """High stand-up collar behind the head with a gold rim, open at the front."""
    z0 = g.z0
    a = np.radians(np.linspace(-128, 128, 21))                  # 0 = the back
    up = lambda t: np.cos(np.clip(t / 1.35, -np.pi / 2, np.pi / 2)) ** .7  # noqa: E731
    ring = lambda hx, hy, z: np.stack([hx * np.sign(np.sin(a)) * np.abs(np.sin(a)) ** .8, hy * np.sign(np.cos(a)) * np.abs(np.cos(a)) ** .8, z], 1)  # noqa: E731
    zt = z0 + .07 + .47 * up(a)
    outer = [ring(.80, .58, 0 * a + z0 - .20), ring(.84, .70, 0 * a + z0 + .03), ring(.87, .82, zt)]
    inner = [ring(.70, .48, 0 * a + z0 - .20), ring(.74, .60, 0 * a + z0 + .03), ring(.79, .74, zt)]
    rim = (outer[-1] + inner[-1]) / 2 + [0, 0, .01]
    out = [RB.slab(outer, inner, P["armour_dk"]), sweep(rim, .065, .05, (0, 0, 1), P["gold"], 4, 26, 4.0)]
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def pauldrons(kit, g, slot, opt):
    """Big plate falling from the collar over the shoulder: pointed lower edge, broad gold border, two red spikes."""
    xa, sh = g.xa, g.sh
    us = np.linspace(0, 1, 9)
    x_in, x_out = xa - .60, xa + .62
    xs = x_in + (x_out - x_in) * us
    crest = np.interp(us, [0, .25, .5, .75, 1], [.78, .72, .60, .40, .12]) + sh
    low = np.interp(us, [0, .38, .70, 1], [.02, -.42, -.26, -.36]) + sh
    ry = np.interp(us, [0, .4, 1], [.66, .72, .62])
    phi = np.radians(np.linspace(-90, 90, 13))

    def point(i, f, off):
        z = low[i] + (crest[i] + off - low[i]) * math.cos(f) ** .75
        return (xs[i] + off * .3 * (us[i] - .3), (ry[i] + off) * math.copysign(abs(math.sin(f)) ** .8, f), z)
    grid = lambda off: np.array([[point(i, f, off) for f in phi] for i in range(len(us))])  # noqa: E731
    o = grid(0.0)
    shell = RB.slab(o, grid(-.08), P["armour"])
    shell.sharp = 28
    out = [shell]
    up = lambda c: np.array([(0, math.sin(f), math.cos(f)) for f in c])  # noqa: E731
    out.append(sweep(o[0] + [.03, 0, 0], .10, .06, up(phi), P["gold"], 4, 22, 4.0))                              # inner border
    out.append(sweep(o[-1] + [-.04, 0, .02], .055, .05, (1, 0, .3), P["gold"], 4, 18, 4.0))                      # outer border
    for col in (0, -1):                                                                                         # pointed lower border, front and back
        n = (0, -1 if col == 0 else 1, .15)
        line = o[:, col] + [0, 0, .055]
        dense = np.array([np.interp(np.linspace(0, 1, 25), us, line[:, k]) for k in range(3)]).T
        out.append(sweep(dense, .09, .06, n, P["gold"], 4, 27, 4.0))
    ridge = np.array([point(i, 0.0, .015) for i in range(1, 8)])                                                 # a raised middle plate edge
    out.append(sweep(ridge, .05, .03, (0, 0, 1), P["armour_dk"], 4, 10, 3.0))
    for y in (-.32, .32):
        b = np.array((xa + .22, y, sh + .34))
        spike = sweep([b, b + (.30, y * .25, .06), b + (.64, y * .5, .24)], lambda t: .25 * (1 - t) + .008, lambda t: .21 * (1 - t) + .008, (0, 1, 0), lambda t: mix(P["spike"], P["trim"], t), 4, 5, 2.0)
        spike.sharp = 20
        out.append(spike)
    kit.lr(slot, opt, "UpperArm", "fixed", out)


def bracers(kit, g, slot, opt):
    """Dark forearm guards with a gold band at the wrist, an ember band at the elbow rising to a point, and a red elbow spike."""
    b = Block(BC.rows_of(g)["LowerArm"])
    lo, hi = g.wr + .06, g.el + .12
    guard = b.solid(P["armour"], lo, hi, off=.05, bevel=.05, m=3, arc=3, flat=1, seg=1)
    peak = lambda p: .13 * max(0.0, 1 - abs(p[0]) / .30) * (p[1] < 0)  # noqa: E731
    out = [guard, BC.band(b, lo + .06, .07, .06, .05, P["gold"], lambda p: -.6 * peak(p)), BC.band(b, hi - .10, .07, .055, .05, P["trim"], peak)]
    x, z = g.xa + .12, (lo + hi) / 2 + .16
    out.append(plate_spike((x + .34, 0, z - .06), (x + .82, .04, z + .30), .42, P["armour"], P["trim"]))
    kit.lr(slot, opt, "LowerArm", "fixed", out)


def plate_spike(a, b, width, col, tip):
    """Flat broad four-sided spike from a to b."""
    a, b = np.array(a, float), np.array(b, float)
    c = sweep([a, (a + b) / 2, b], lambda t: width * (1 - t) + .01, lambda t: .15 * (1 - t) + .01, (0, 1, 0), lambda t: mix(col, tip, t), 4, 4, 2.0)
    c.sharp = 20
    return c


def buckle(z, y, side, s=1.0):
    k = [(0, -.42), (.31, 0), (0, .42), (-.31, 0)]
    pts = lambda q: [(x * q * s, z + h * q * s) for x, h in k]  # noqa: E731
    return [BC.polygon(pts(1), y, side, P["gold"], .09, .82), BC.polygon(pts(.64), y + .07, side, P["gem_dk"], .035, .92), BC.polygon(pts(.54), y + .08, side, P["gem"], .09, .12)]


def belt(kit, g, slot, opt):
    """Broad leather belt with loops and gold studs, a gold diamond buckle with a red gem."""
    z = g.w + .02
    b = Block([(z - .17, 0, 0, .98, .64, .20), (z + .17, 0, 0, .98, .64, .20)])
    out = [b.solid(P["leather"], bevel=.04, m=2, arc=3, flat=0, seg=1), BC.band(b, z + .135, .012, .025, .03, P["leather_dk"]), BC.band(b, z - .135, .012, .025, .03, P["leather_dk"])]
    for s in (-1, 1):
        out.append(TC.prism(z - .20, z + .20, s * .52, -.64, .075, .06, .02, P["leather_dk"], bevel=.02, m=1, seg=1))
        out += [D.T.ball((s * x, sd * .655, z), (.045, .03, .045), P["gold"], 6, 4) for x, sd in ((.70, -1), (.30, 1), (.62, 1))]
    out += buckle(z, .66, -1) + buckle(z, .66, 1, .6)
    kit.put(slot, opt, "LowerTorso", "fixed", out)


def tabard(kit, g, slot, opt):
    """Notched front tabard with a pointed hem, and on each side a narrower hanging plate; ember red borders. The cape covers the back."""
    top, y = g.w - .10, lambda x, z: .60 + .13 * float(np.clip((g.w - z) / 1.2, 0, 1))
    hem = lambda x: g.kn - .16 + .34 * abs(x) / .36  # noqa: E731
    out = [BC.hang(np.linspace(-.36, .36, 5), lambda x: top, hem, y, .07, -1, P["armour"])]
    lift = lambda x, z: y(x, z)  # noqa: E731
    for s in (-1, 1):
        out.append(BC.trim([(s * .33, top - .05), (s * .33, g.kn + .26)], lift, -1, P["trim"], .05, .035))
        out.append(BC.trim([(s * .20, g.kn + .40), (s * .33, g.kn + .22), (s * .17, g.kn + .06), (0, g.kn - .10)], lift, -1, P["trim"], .05, .035))      # barb and point
        side_hem = lambda x: g.kn + .22 + .10 * abs(abs(x) - .66) / .16  # noqa: E731
        ys = lambda x, z: .55 + .10 * float(np.clip((g.w - z) / 1.2, 0, 1)) - .25 * max(0.0, abs(x) - .62)  # noqa: E731
        out.append(BC.hang([s * q for q in (.44, .58, .72, .86)], lambda x: top, side_hem, ys, .06, -1, P["armour_dk"]))
        out.append(BC.trim([(s * .47, top - .05), (s * .47, g.kn + .32), (s * .64, g.kn + .27), (s * .84, g.kn + .37)], ys, -1, P["trim"], .042, .032))
    kit.put(slot, opt, "LowerTorso", "fixed", out)


# ---------------------------------------------------------------- cape
def cape_point(g, u, t):
    """Point of the outer cape face: u -1..1 across, t 0..1 down to a scalloped hem with points at both ends and in the middle."""
    top = g.z0 - .02 - .10 * u * u
    hem = .20 + .34 * abs(math.sin(math.pi * u)) ** .8
    z = top + (hem - top) * t
    hw = float(np.interp(t, [0, .2, .5, 1], [.84, .98, 1.30, 1.84]))
    y = float(np.interp(t, [0, .12, .45, 1], [.68, .74, .84, 1.12]))
    fold = .045 * math.cos(u * math.pi * 6) * min(1.0, t * 2.5)
    return np.array((u * hw, y + fold - .30 * u * u * t, z))


def cape(kit, g, slot, opt):
    us, ts = np.linspace(-1, 1, 25), np.linspace(0, 1, 9)
    outer = np.array([[cape_point(g, u, t) for u in us] for t in ts])
    cloth = RB.slab(outer, outer - [0, .06, 0], P["cape"])
    n = len(us) * len(ts)
    valley = np.array([.5 - .5 * math.cos(u * math.pi * 6) for t in ts for u in us]) * np.repeat(np.clip(ts * 3, 0, 1), len(us))
    cloth.c[:n] = mix(P["cape"], P["cape_dk"], valley)
    cloth.c[n:] = D.T.rgb(P["cape_dk"])
    out = [cloth]

    def on(path, half, m, lift=.012):
        """Border along (u, t) points of the cape face."""
        dense = [np.array(a) + (np.array(b) - np.array(a)) * k for a, b in zip(path, path[1:]) for k in np.linspace(0, 1, m)[:-1]] + [np.array(path[-1])]
        pts = [cape_point(g, *q) + [0, lift, 0] for q in dense]
        return sweep(pts, half, .03, (0, 1, 0), P["trim"], 4, len(pts) + 2, 4.0)

    out.append(on([(-1, .975), (1, .975)], .055, 33))                              # hem
    for s in (-1, 1):
        out.append(on([(s * .97, .52), (s * .975, .98)], lambda t: .015 + .045 * t, 7))
        out.append(on([(s * .84, .74), (s * .80, .97)], lambda t: .008 + .06 * t, 5))              # flame tongue at the corner
        out.append(on([(s * .30, .10), (s * .34, .45), (s * .42, .72)], .04, 7))                    # panel lines
        out.append(on([(s * .42, .72), (s * .27, .665), (s * .19, .71)], .04, 6))                  # bat wing edge
        out.append(on([(s * .19, .71), (s * .06, .76), (0, .90)], .04, 6))
    out.append(on([(0, .34), (0, .90)], lambda t: .02 + .022 * t, 9, .02))
    tipz = [cape_point(g, u, t) + [0, .035, 0] for u, t in ((0, .33), (.085, .455), (0, .425), (-.085, .455))]
    v = np.array(tipz + [p - np.array((0, .05, 0)) for p in tipz])
    arrow = D.T.Comp(v, [[0, 1, 2], [0, 2, 3], [4, 6, 5], [4, 7, 6], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]], P["trim"]).outward()
    arrow.sharp = 20
    out.append(arrow)
    z = g.z0 - .30                                                                  # clasp
    y = cape_point(g, 0, .08)[1]
    k = [(0, -.26), (.20, 0), (0, .26), (-.20, 0)]
    pts = lambda q: [(a * q, z + b * q) for a, b in k]  # noqa: E731
    out += [BC.polygon(pts(1), y + .03, 1, P["gold"], .07, .8), BC.polygon(pts(.55), y + .09, 1, P["gem"], .06, .15)]
    for s in (-1, 1):
        chain = [cape_point(g, s * u, t) + [0, .02, 0] for u, t in ((.12, .075), (.45, .045), (.85, .02))]
        out.append(sweep(chain, .05, .035, (0, 1, 0), P["trim"], 4, 10, 4.0))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def boots(kit, g, slot, opt):
    """Armoured shins with an ember upper edge, a gold band over the instep that dips at the sides, dark toe caps."""
    leg = Block(BC.rows_of(g)["LowerLeg"])
    lo, hi = g.an + .06, g.kn + .02
    guard = leg.solid(P["armour"], lo, hi, off=.05, bevel=.05, m=3, arc=3, flat=1, seg=1)
    arch = lambda p: .16 * max(0.0, 1 - abs(p[0]) / .55) * (1 if p[1] < 0 else .5) - .06  # noqa: E731
    shin = [guard, BC.band(leg, hi - .05, .055, .05, .035, P["spike"], lambda p: .6 * arch(p)), BC.band(leg, g.an + .26, .08, .065, .06, P["gold"], arch)]
    kit.lr(slot, opt, "LowerLeg", "fixed", shin)
    x = g.footx
    foot = [TC.prism(0.0, .15, x, -.20, .68, .86, .22, P["sole"], bevel=.04, m=1),
            TC.blk([(.12, x, -.20, .665, .845, .22), (.36, x, -.18, .655, .81, .22), (g.an + .20, x, -.08, .60, .68, .22)], P["boot"], bevel=.03, top=.14, m=4, flat_=1, seg=2)]
    kit.lr(slot, opt, "Foot", "fixed", foot)


BUILDERS = {
    "body.demon_body": (body, "demon_body"), "head.demon_head": (head, "demon_head"), "hair.demon_swept": (hair, "demon_swept"), "eyes.demon_ink": (eyes, "demon_ink"), "face.demon_smirk": (face, "demon_smirk"),
    "horns.demon_curved": (horns, "demon_curved"), "torso.demon_cuirass": (cuirass, "demon_cuirass"), "mantle.demon_collar": (collar, "demon_collar"), "accessory.demon_fire_gem": (fire_gem, "demon_fire_gem"),
    "cape.demon_cape": (cape, "demon_cape"), "shoulders.demon_pauldrons": (pauldrons, "demon_pauldrons"), "bracers.demon_bracers": (bracers, "demon_bracers"), "belt.demon_diamond": (belt, "demon_diamond"),
    "tasset.demon_tabard": (tabard, "demon_tabard"), "boots.demon_boots": (boots, "demon_boots"),
}
NOTES = {
    "body.demon_body": "Bulky blocky R15 body (broad torso, thick arms, short heavy legs) in near-black cloth with big dark block fists.", "head.demon_head": "Red head in the shape of the player head (shared Robelior form).",
    "hair.demon_swept": "Dark hair swept back between the horns, point on the forehead, three locks at the back.", "eyes.demon_ink": "Black oval eyes.", "face.demon_smirk": "Angry brows and smirk.",
    "horns.demon_curved": "Two big faceted dark horns curving out, up and back in.", "torso.demon_cuirass": "Dark breast armour with ember red trim.", "mantle.demon_collar": "High stand-up collar with a gold rim.",
    "accessory.demon_fire_gem": "Fire gem in a pointed setting on the chest.", "cape.demon_cape": "Long flared cape with folds, scalloped hem, ember red borders, spear emblem and gold clasp (rigid on the upper torso).",
    "shoulders.demon_pauldrons": "Big pauldrons with a broad gold border and two red spikes each.", "bracers.demon_bracers": "Dark forearm guards with a gold and an ember band and an elbow spike.",
    "belt.demon_diamond": "Leather belt with a gold diamond buckle and red gem.", "tasset.demon_tabard": "Notched front tabard and two side plates with ember borders.", "boots.demon_boots": "Dark boots with armoured shins and a gold band.",
}
_all = list(BUILDERS)
PRESETS = {"demon_common": ("Common", [p for p in _all if not p.startswith(("shoulders.", "accessory.", "hair."))]), "demon_uncommon": ("Uncommon", _all), "demon_rare": ("Rare", _all), "demon_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="DEMON", id=ID, script="enemy_demon.py", race="demon", role="brute", target=TARGET_TOP, scales=SCALES, base_scales=BASE, figure=BC.Brute, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=28000, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("horns", "hair"), stand_arms=(3, -7, 0),
    uploaded=True, current_ids=True, upload_date="2026-12-30", review_date="2026-12-30", sheet="enemy-large-20261229", test="tests/enemy-big-toy.test.mjs", helpers="enemy_brute_common.py, enemy_toy_robe.py, enemy_common.py",
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without pauldrons, fire gem and hair; Rare is violet, Legendary black and gold with glowing ember colours.",
    description="Enemy Demon in the blocky toy style of the owner's overview sheet of the big enemies: red head shaped like the player head with brows and smirk, two big dark curved horns, swept hair, near-black armour with ember red trim, gold rimmed pauldrons with red spikes, high gold edged collar, fire gem on the chest, diamond buckle, notched tabard, long flared cape with a spear emblem. 15 rigid R15 parts plus separate gear meshes; head part top 9.5 studs, the horns reach higher; hands empty.",
    weapon_note="hands stay empty, the glowing orange sword of the sheet is a weapon and is not built or baked here. Not in the game yet: no enemy template, no entry in src/server/EnemyWeapons.luau.",
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
