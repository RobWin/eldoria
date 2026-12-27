"""Enemy "Orc warrior" (base rarity, R15, rigid per-part meshes) in the toy / low-poly style of the Robelior orc.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_orc_warrior.py -- [--deps DIR] [--stats] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save]
  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_orc_warrior.py -- --compare SHEET.webp --render DIR [--hero]     (separate process: sheet next to renders)

Scale: the owner asked for enemies that are R15 bodies at another size. The part proportions are the shared player-orc scales; afterwards the WHOLE finished figure
(body and gear alike) is scaled uniformly (feet stay at z = 0) so that the top of the Head part is HEAD_TARGET (1.25) x the human 5.327 studs. The factor is recorded in the spec.

Reuses, unmodified, the player-orc generator of another session (body, head and face, ears, fur, spike, pauldron and ring helpers). That code lives
only at commit aceea9a9 (branch feat/robelior-characters): the modules are taken from tools/gen/characters when robelior_orc.py is there, else
from builds/robelior-deps/aceea9a9 (git archive of that commit, see DEPS_HOWTO), or from --deps. EXPECTED_BLOBS pins every imported module and
data file by git blob hash (CRLF normalised to LF); a mismatch stops the run. Their files are never edited, their builders never replaced in place:
everything that differs from the design sheet (face, hair, chest straps, fur mantle, pauldrons, skull belt, loincloth, trousers, bracers, boots, war paint)
is built here as enemy_orc_* slot options from their helpers. Without --save nothing is written into the repository.

Units: kit coordinates are studs (Blender axes, front -Y, left +X, feet z = 0); the .blend holds metres (1 stud = 0.28 m) with every mesh origin at
its R15 part centre. Mesh names: <slot>__<option>__<Part>__<skin|hair|fixed>. Skin is modelled in the neutral tint and rendered with the orc green.
The design sheet itself is never copied into the repository: --compare reads it from a path given on the command line and writes next to the renders.
Own procedural work, deterministic.
"""
import argparse
import hashlib
import importlib.util
import json
import math
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
DEPS_COMMIT = "aceea9a9"
DEPS_DEFAULT = REPO / "builds" / "robelior-deps" / DEPS_COMMIT
DEPS_HOWTO = (f"git archive {DEPS_COMMIT} -- tools/gen/characters assets/characters/robelior-fit.json assets/specs/r15-reference-rig.json"
              f" | tar -x -C builds/robelior-deps/{DEPS_COMMIT}")
CHAR_DIR = "tools/gen/characters"
# git blob sha1 (CRLF -> LF) of every module and data file the reused generator imports or reads, at commit aceea9a9.
EXPECTED_BLOBS = {
    "tools/gen/characters/chars_common.py": "2e4b42f052f8a2c793ed81cccc037b97d68dd3ce",
    "tools/gen/characters/export_bandit_kit.py": "1a970c82a982c62d6d3573947785f931968883ce",
    "tools/gen/characters/export_hero.py": "d8024434e3ef7d631cceda15d8181fcca4e52164",
    "tools/gen/characters/export_lowpoly_kit.py": "f133351b68cf64038bed9d579854e16cbfb4e278",
    "tools/gen/characters/export_robelior_kit.py": "f4d7736c32c51eb4ec85b58f99a0789c0fa9aa0c",
    "tools/gen/characters/human_bandit.py": "f3c05a268b639ae28525566ccf1f30f37ede56ba",
    "tools/gen/characters/human_body.py": "651f4349d268c38608bb1e71b7c953c40a564e05",
    "tools/gen/characters/kit_split.py": "8a795abf2e36cdd49f086be914fc8ef21b0914a6",
    "tools/gen/characters/lowpoly_body.py": "c2a948801c377039bfff60b13269d8db54194f42",
    "tools/gen/characters/lowpoly_build.py": "557462c9d78391cd01d28da074e9e4bc4ae6b091",
    "tools/gen/characters/lowpoly_human.py": "23f876f6ed57598b98f4467e7e21fad58db91520",
    "tools/gen/characters/lowpoly_human_kit.py": "bcc927b807f8f7d544d15d97dd4faec140b3ed9d",
    "tools/gen/characters/lowpoly_lib.py": "d8332fe767c9be41f80ff1cd811b4aa73e24a544",
    "tools/gen/characters/orc_body.py": "bef01b3d8257284f4a9d6486981b95d2bd8b6ef7",
    "tools/gen/characters/robelior_human.py": "9638f384076a2acb828c45cf3cb0f9ecfefcdedc",
    "tools/gen/characters/robelior_orc.py": "e2fdd5134e64f27fcf4368d656bcb40817f1e59b",
    "tools/gen/characters/toy_human.py": "9d5f2a12f4829776cdc0588da780c28cc5b1638f",
    "tools/gen/characters/toy_lib.py": "dab68920f726ef8a436c694071ae9e24525c8685",
    "assets/characters/robelior-fit.json": "d9ea801e1130543b16df051ff9950a9d92886767",
    "assets/specs/r15-reference-rig.json": "255f4c5ee792027b253f97521b37269660c7eb5b",
}
ID = "enemy-orc-warrior-v1"
SPEC_REL, BLEND_REL = f"assets/specs/{ID}.json", f"assets/source/{ID}.blend"
HUMAN_HEIGHT = 5.327                  # studs, human of assets/characters/robelior-fit.json (top of the Head part)
HEIGHT_RATIO = (1.15, 1.35)           # design sheet: scale ~1.15 - 1.35 x R15 character
HEAD_TARGET = 1.25                    # owner: R15 body at another size; top of the Head part = 1.25 x the human 5.327 studs, whole figure scaled uniformly
MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = 19000, 45000   # total raised from 40000: denser hair, fur and layered gear on a reused 16336-triangle body; LOD is a later slice
BODY_TRIANGLES = 16336
SHEET_TARGET = ("design sheet target 3.5k - 7k triangles in 6 - 12 meshes (and docs/CHARACTER-VARIANTS.md lines ~445-447) is exceeded on purpose: the reused player-orc body alone is "
                f"{BODY_TRIANGLES} triangles; the total cap was raised explicitly from 40000 to {MAX_TOTAL_TRIANGLES} for denser hair, fur and layered gear; an LOD is a later slice")


def blob_sha1(path):
    data = Path(path).read_bytes().replace(b"\r\n", b"\n")
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def deps_root(argv):
    if "--deps" in argv:
        return Path(argv[argv.index("--deps") + 1]).resolve()
    if (REPO / CHAR_DIR / "robelior_orc.py").exists():
        return REPO
    return DEPS_DEFAULT


def verify_deps(root):
    bad = []
    for rel, want in EXPECTED_BLOBS.items():
        p = root / rel
        if not p.exists():
            bad.append(f"{rel}: missing")
        elif blob_sha1(p) != want:
            bad.append(f"{rel}: blob {blob_sha1(p)} != expected {want}")
    if bad:
        raise SystemExit("reused generator does not match the pinned commit " + DEPS_COMMIT + ":\n  " + "\n  ".join(bad) + f"\n  get it with: {DEPS_HOWTO}")


ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
DEPS = deps_root(ARGV)
verify_deps(DEPS)
sys.dont_write_bytecode = True
sys.path.insert(0, str(DEPS / CHAR_DIR))

import bpy  # noqa: E402
import numpy as np  # noqa: E402

import export_hero as eh  # noqa: E402
import export_robelior_kit as X  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_human as R  # noqa: E402
import robelior_orc as O  # noqa: E402
import toy_human as H  # noqa: E402
import toy_lib as T  # noqa: E402
from lowpoly_body import PARTS  # noqa: E402
from toy_lib import A, Block, ball, mirror, mix, plate, sheet, sweep, unit  # noqa: E402

# ---------------------------------------------------------------- decisions
APPLY_SCALE_OVERRIDES = True          # same body part proportions as the player orc (their SCALE_OVERRIDES table, read only); then ONE uniform scale of the whole figure (HEAD_TARGET)
SKIN_N, INK_N = O.SKIN, "#1a1210"     # neutral skin tint the skin meshes are modelled in
HAIR_OPTION, HAIR_TINT = "enemy_orc_topknot_braids", "#3a363c"
FACE_OPTION = "enemy_orc_angry"
OPT = {k: f"enemy_orc_{k}" for k in ("harness", "fur", "belt", "loincloth", "trousers", "bracers", "boots", "shoulders", "paint")}
# Tier palette: the base tier only. A rarity variant is a new row here (same builders, other colours), not new geometry.
TIERS = {
    "base": {
        "cloth": "#862222", "cloth_dark": "#52120f", "trim": "#8f8b84", "metal": "#5a4538", "metal_dark": "#37383c", "steel": "#6a6a72",
        "skin": "#7A8634", "sclera": "#ECE6CF", "tie": "#7a3a24", "metal2": "#6b5646",
        "leather": "#6E4A2C", "leather_dark": "#4a3220", "strap": "#3a2616", "trousers": "#251e18", "boot": "#4a2e1c", "sole": "#2a1b14",
        "fur_root": "#241912", "fur_tip": "#6c5738", "bone": "#EDE3CC", "paint": "#EAE4D2", "stud": "#c9ccd2",
    },
}
TIER = "base"
P = TIERS[TIER]
ORC_SKIN = tuple(int(P["skin"][i:i + 2], 16) for i in (1, 3, 5))   # darker, warmer olive than the player orc (139, 163, 62)
STAND_POSE = dict(O.STAND_POSE)
VIEWS = {"front": (0, 5), "left": (90, 5), "right": (-90, 5), "back": (180, 5), "three-quarter": (-36, 8)}


# ---------------------------------------------------------------- helpers on top of theirs
def recolour(comps, table, tol=.035):
    """Replace flat colours: table {old hex: new hex}; returns the comps."""
    for c in comps:
        for old, new in table.items():
            m = np.abs(c.c - T.rgb(old)).max(1) < tol
            c.c[m] = T.rgb(new)
    return comps


def regradient(comps, old_root, old_tip, new_root, new_tip):
    """Fur: map the root-to-tip gradient of the reused strands onto this tier's fur colours."""
    a, b, na, nb = (np.array(T.rgb(x)) for x in (old_root, old_tip, new_root, new_tip))
    d = b - a
    for c in comps:
        t = np.clip(((c.c - a) @ d) / (d @ d), 0, 1)[:, None]
        c.c = na + (nb - na) * t
    return comps


def octagon(cx, cz, r, rot=22.5):
    return [(cx + r * math.cos(math.radians(rot + 45 * i)), cz + r * math.sin(math.radians(rot + 45 * i))) for i in range(8)]


def ring_xz(c, r, w, col, m=18, n=6):
    """Torus standing in the XZ plane (their torus_ring lies flat)."""
    t = np.radians(np.linspace(0, 360, m, endpoint=False))
    pts = np.stack([c[0] + r * np.cos(t), 0 * t + c[1], c[2] + r * np.sin(t)], 1)
    return sweep(pts, w, w, (0, -1, 0), col, n, m, 2.2, True)


def rot2(pts, cx, cz, ang):
    a = math.radians(ang)
    return [(cx + (x - cx) * math.cos(a) - (z - cz) * math.sin(a), cz + (x - cx) * math.sin(a) + (z - cz) * math.cos(a)) for x, z in pts]


def reuse(kit, fn, f, rename):
    """Run one of their option builders into a scratch kit and move its rows into this kit under new option names."""
    tmp = R.Kit()
    fn(tmp, f)
    for (slot, option, part, kind), comps in tmp.rows.items():
        kit.put(slot, rename.get(option, option), part, kind, comps)


# ---------------------------------------------------------------- head
def face(kit, f):
    """Own face on the shared head: heavy brow ridge of the same skin, big angry eyes under it, wide nose, wide protruding lower jaw, two big tusks."""
    sk = R.Skull(f, "B")
    z0, eye = sk.z0, sk.z0 + .70
    skull = sk.solid(SKIN_N, m=8, arc=6, flat=5, seg=5)
    neck = Block([(z0 - .22, 0, .02, .50, .46, .14), (z0 + .16, 0, .02, .50, .46, .14)]).solid(SKIN_N, bevel=.02, m=2)
    skin_extra, feat = [], []
    for s in (-1, 1):                                                        # brow ridge: one skin tube per side, inner end low, outer end high, standing proud
        pts = [(s * .02, -.03, eye + .13), (s * .26, -.06, eye + .24), (s * .50, -.03, eye + .32), (s * .66, .03, eye + .30)]
        skin_extra.append(sweep(pts, lambda k: .105 * (1 - .25 * k) + .01, lambda k: .115 * (1 - .35 * k) + .01, (0, -1, 0), SKIN_N, 6, 9, 2.3))
        feat.append(ball((s * .285, -.03, eye - .045), (.125, .05, .085), P["sclera"], 12, 8, 2.2))     # eye white under the brow
        feat.append(ball((s * .265, -.068, eye - .05), (.058, .03, .066), "#16100d", 8, 6, 2.2))         # pupil
        feat.append(ball((s * .272, -.082, eye - .02), (.016, .012, .016), "#f4efe0", 5, 4, 2.0))        # glint
        skin_extra.append(ball((s * .285, -.02, eye + .06), (.14, .045, .045), SKIN_N, 8, 5, 2.2))      # upper lid, same skin, makes the glare
    skin_extra.append(ball((0, -.065, eye - .21), (.15, .10, .095), SKIN_N, 12, 8, 2.4))                # wide nose
    skin_extra.append(ball((0, -.10, eye - .46), (.43, .19, .17), SKIN_N, 16, 10, 2.4))                 # wide protruding lower jaw
    skin_extra.append(ball((0, -.19, eye - .56), (.26, .10, .12), SKIN_N, 10, 6, 2.4))                  # chin
    feat += [ball((s * .085, -.15, eye - .27), (.04, .025, .03), "#241510", 6, 5) for s in (-1, 1)]    # nostrils
    mouth = [(-.32, -.43), (-.16, -.375), (0, -.365), (.16, -.375), (.32, -.43)]
    feat.append(sweep([(x, -.255, eye + z) for x, z in mouth], .022, .02, (0, -1, 0), INK_N, 6, 10, 2.4))
    for s in (-1, 1):                                                        # two big cream tusks rising out of the jaw
        pts = [(s * .27, -.16, eye - .47), (s * .31, -.33, eye - .40), (s * .30, -.44, eye - .20)]
        feat.append(sweep(pts, lambda k: .125 * (1 - k) ** .7 + .015, lambda k: .11 * (1 - k) ** .7 + .015, (0, 0, 1), P["bone"], 8, 9, 2.2))
    kit.put("face", FACE_OPTION, "Head", "skin", [skull, neck] + R.on(skin_extra, sk.y))
    kit.put("face", FACE_OPTION, "Head", "fixed", R.on(feat, sk.y))


def braid(kit_rows, s, z0, col_a, col_b):
    """Plaited braid as a tapering chain of beads with leather bands, resting on the chest; returns (hair comps, fixed comps)."""
    pts = np.array([(s * .74, -.10, z0 + .55), (s * .76, -.48, z0 - .25), (s * .66, -.72, z0 - 1.0), (s * .58, -.76, z0 - 1.72)])
    hairs, bands = [], []
    n = 11
    for i in range(n):
        t = i / (n - 1)
        pos = [float(np.interp(t, np.linspace(0, 1, 4), pts[:, j])) for j in range(3)]
        r = .165 * (1 - .50 * t) + .03
        pos[0] += (.035 if i % 2 else -.035) * (1 - .5 * t)
        hairs.append(ball(pos, (r, r * .85, r * 1.12), mix(col_a, col_b, (i % 3) / 2), 8, 6, 2.4))
        if i % 3 == 2 and i < n - 1:
            bands.append(ball((pos[0], pos[1], pos[2] - r * .95), (r * 1.18, r * 1.05, .035), P["leather"], 8, 4, 2.2))
    hairs.append(ball((pts[3][0], pts[3][1] - .02, pts[3][2] - .26), (.07, .06, .22), col_b, 6, 5, 2.2))     # loose tip
    bands.append(ball((pts[3][0], pts[3][1] - .02, pts[3][2] - .08), (.10, .09, .045), P["tie"], 8, 4, 2.2))
    return hairs, bands


def hair(kit, f):
    """Long black hair combed back in layered strands to the upper back, a high tied topknot / ponytail, two plaited braids on the chest."""
    z0 = f.z0
    rng = np.random.default_rng(31)
    out, ties = [], []
    nrm = [(0, -.5, .9), (0, 0, 1), (0, .25, 1), (0, 1, .35), (0, 1, 0), (0, 1, 0), (0, 1, 0)]
    for off, n, wid in ((0.0, 13, .15), (.05, 12, .13), (.10, 10, .12)):
        for xs in np.linspace(-.60, .60, n):
            ax = abs(xs) / .60
            j = rng.uniform(-.04, .04)
            pth = [(xs * .88, -.62 - off * .3, z0 + 1.24 + .10 * ax + rng.uniform(-.07, .09)), (xs * .97, -.32, z0 + 1.58 + off * .7 - .14 * ax ** 2), (xs * 1.00, .26, z0 + 1.62 + off * .8 - .24 * ax),
                   (xs * 1.00 + j, .78 + off * .5, z0 + 1.08 - .10 * ax), (xs * .98 + j, .90 + off * .8, z0 + .25 - .20 * ax),
                   (xs * .88, .98 + off, z0 - .55 - .30 * rng.uniform(0, 1)), (xs * .72, .96 + off, z0 - 1.25 - .40 * rng.uniform(0, 1))]
            out.append(sweep(pth, lambda k, w=wid: w * (1 - .55 * k ** 2) + .02, .045, nrm, mix("#1b1a22", "#4a4856", rng.uniform()), 4, 9, 2.2))
    out.append(ball((0, .32, z0 + 1.72), (.30, .28, .26), "#1a1920", 10, 7, 2.4))             # topknot
    for x in np.linspace(-.20, .20, 6):                                                         # ponytail: six broad strands rising, arching back and falling
        pth = [(x * .5, .32, z0 + 1.74), (x * 1.0, .74, z0 + 2.16), (x * 1.5, 1.26, z0 + 1.98), (x * 2.0, 1.60, z0 + 1.30), (x * 2.3, 1.70, z0 + .45), (x * 2.0, 1.62, z0 - .35)]
        out.append(sweep(pth, lambda k: .12 * (1 - .65 * k) + .02, .06, [(0, 0, 1), (0, -.2, 1), (0, .6, .8), (0, 1, .2), (0, 1, 0), (0, 1, 0)], mix("#1b1a22", "#4a4856", rng.uniform()), 4, 14, 2.2))
    for s in (-1, 1):
        h, b = braid(None, s, z0, "#17161b", "#34323d")
        out += h
        ties += b
    ties.append(ball((0, .46, z0 + 1.90), (.22, .22, .10), P["tie"], 8, 5, 2.4))              # red-brown ties around the ponytail root and below it
    ties.append(ball((0, 1.05, z0 + 2.10), (.22, .20, .10), P["tie"], 8, 5, 2.4))
    kit.put("hairstyle", HAIR_OPTION, "Head", "hair", out)
    kit.put("hairstyle", HAIR_OPTION, "Head", "fixed", ties)
    R.HAIRS[HAIR_OPTION] = ("#0d0c11", "#1d1c25", HAIR_TINT)                # tint_of reads it; in-process only


# ---------------------------------------------------------------- outfit
THIN = dict(arc=2, flat=1, seg=1)        # strap rows: fewest rings
MID = dict(arc=3, flat=1, seg=2)         # gear bodies


def stud(p, n, r, col):
    """Cheap hex stud (their rivet has 56 triangles, this one 24)."""
    up = (0, 0, 1) if abs(unit(A(n, float))[2]) < .9 else (0, 1, 0)
    return ball(p, (r, r, r * .55), col, 6, 4, 2.0, T.frame(n, up))


def harness(kit, f):
    """Leather X chest straps with a steel ring and plate at the crossing and a buckle."""
    w, b = f.w, f.torso
    out = []
    pos = lambda sg, v: (sg * (.62 - 1.20 * v), w + 1.38 - 1.00 * v)  # noqa: E731
    for sg in (-1, 1):
        fn = lambda u, v, sg=sg: np.stack([pos(sg, v)[0] + (2 * u - 1) * .075, b.y(pos(sg, v)[0], pos(sg, v)[1]) - .045, pos(sg, v)[1] + (2 * u - 1) * .075], -1)  # noqa: E731
        out.append(sheet(fn, .05, P["leather"], (0, -1, 0), .03, 2, 7, -.06))
        for v in (.10, .88):                                                # studs near both ends
            out.append(stud(fn(.5, v) + [0, -.05, 0], (0, -1, 0), .034, P["stud"]))
    cz = w + 1.38 - .50
    y = float(b.y(0, cz))
    out.append(ball((0, y - .10, cz), (.17, .045, .17), P["metal_dark"], 10, 6, 2.4))              # plate over the crossing
    out.append(ring_xz((0, y - .14, cz), .15, .035, P["trim"], 14, 5))                               # steel ring on it
    out.append(ball((0, y - .17, cz), (.05, .03, .05), P["stud"], 6, 5, 2.2))
    sg, v = 1, .30                                                          # buckle on one strap
    bx, bz = pos(sg, v)
    ang = math.degrees(math.atan2(1.0, -sg * 1.2))
    q = rot2([(bx - .13, bz - .10), (bx + .13, bz - .10), (bx + .13, bz + .10), (bx - .13, bz + .10)], bx, bz, ang + 90)
    q2 = rot2([(bx - .07, bz - .05), (bx + .07, bz - .05), (bx + .07, bz + .05), (bx - .07, bz + .05)], bx, bz, ang + 90)
    out += H.on([plate([q, q2], .045, .015, P["trim"], 1)], lambda x, z: b.y(x, z) - .105)
    kit.put("outfit", OPT["harness"], "UpperTorso", "fixed", out)


def fur(kit, f):
    """Large shaggy layered mantle: a collar framing the neck, rows rising over the shoulders and covering the upper back; darker weathered brown with light tips."""
    w = f.w
    rng = np.random.default_rng(1601)
    collar = lambda a, r: math.sin(a) < -.50 and abs(math.cos(a)) < .55  # noqa: E731
    comps = [ball((0, .20, w + 1.42), (1.12, .60, .36), P["fur_root"], 12, 8, 2.4)]                          # dark base under the strands, hides gaps
    comps += O.fur_rows((0, .08, w + 1.78), .94, .62, 3, 16, .18, .46, .34, rng, out=.70, down=1.0, skip=collar, dec=.04)
    back = lambda a, r: math.sin(a) < -.10  # noqa: E731
    comps += O.fur_rows((0, .14, w + 1.62), 1.26, .66, 4, 18, .24, .62, .38, rng, out=.75, down=1.0, skip=back, dec=.05)
    kit.put("outfit", OPT["fur"], "UpperTorso", "fixed", regradient(comps, "#a5865a", "#f1e7ca", P["fur_root"], P["fur_tip"]))


def dome(c, rad, col, flat=.09, n=14, m=8):
    """Ellipsoid dome whose underside is flattened to a rim plane."""
    g = ball(c, rad, col, n, m, 2.3)
    g.v[:, 2] = np.maximum(g.v[:, 2], c[2] - flat)
    return g


def rim(c, rx, ry, z, w, h, col, m=18):
    t = np.radians(np.linspace(0, 360, m, endpoint=False))
    pts = np.stack([c[0] + rx * np.cos(t), c[1] + ry * np.sin(t), 0 * t + z], 1)
    return sweep(pts, w, h, (0, 0, 1), col, 4, m, 2.2, True)


def droop(comps, xa, k=.9):
    """Bend the plates down towards both edges so they hug the shoulder and the arm instead of standing out as flat shelves."""
    for c in comps:
        d = c.v[:, 0] - (xa + .02)
        c.v[:, 2] -= k * np.maximum(np.abs(d) - .16, 0) ** 2 * np.where(d > 0, 1.0, .6)
    return comps


def big_pauldron(f):
    """Right pauldron (left-arm coordinates, the caller mirrors it): three overlapping brown-steel dome plates with rim and rivets, three chunky spikes on top."""
    xa, sh = f.xa, f.sh
    out = []
    plates = ((.03, .06, .50, .50, .36, "metal"), (.07, -.12, .53, .53, .30, "metal2"), (.11, -.28, .51, .51, .25, "metal"))
    for i, (dx, dz, rx, ry, rz, ck) in enumerate(plates):
        c = (xa + dx, 0, sh + dz)
        out.append(dome(c, (rx, ry, rz), P[ck]))
        zr = c[2] - .075
        out.append(rim(c, rx * .985, ry * .985, zr, .05, .04, P["trim"]))
        for a in np.radians(np.linspace(-150, -30, 5)):
            out.append(stud((c[0] + rx * .93 * math.cos(a), ry * .93 * math.sin(a), zr + .05), (math.cos(a), math.sin(a), .25), .036, P["stud"]))
    c0 = (xa + plates[0][0], 0, sh + plates[0][1])
    for x, y, ln, rr in ((-.12, -.30, .50, .14), (.10, -.02, .72, .16), (-.02, .28, .50, .14)):
        zz = c0[2] + .36 * math.sqrt(max(0, 1 - (x / .50) ** 2 - (y / .50) ** 2)) - .04
        out.append(O.spike((c0[0] + x, y, zz), (.40, 0, 1), ln, rr, P["bone"]))
    return droop(out, xa)


def small_pauldron(f):
    """Left pauldron: one smaller smooth rounded dome with a thin rim."""
    xa, sh = f.xa, f.sh
    c = (xa + .03, 0, sh - .04)
    out = [dome(c, (.46, .44, .32), P["metal2"], flat=.08), rim(c, .45, .43, c[2] - .07, .04, .035, P["leather_dark"])]
    for a in np.radians((-130, -90, -50)):
        out.append(stud((c[0] + .42 * math.cos(a), .40 * math.sin(a), c[2] - .02), (math.cos(a), math.sin(a), .25), .032, P["stud"]))
    return droop(out, xa)


def shoulders(kit, f):
    """Asymmetric: the big layered spiked pauldron on the orc's right (viewer's left in front view), a smaller smooth one on the left."""
    kit.put("shoulders", OPT["shoulders"], "LeftUpperArm", "fixed", small_pauldron(f))
    kit.put("shoulders", OPT["shoulders"], "RightUpperArm", "fixed", mirror(big_pauldron(f)))


def belt(kit, f):
    """Chunky double leather belt with a big octagonal steel plate and a large bone skull."""
    w = f.w
    bz = w - .02
    bl = Block([(bz - .24, 0, 0, 1.03, .70, .22), (bz + .24, 0, 0, 1.03, .70, .22)])
    out = [bl.solid(P["strap"], bevel=.04, m=2, **MID)]
    for z in (-.17, .17):
        out.append(bl.solid(P["leather_dark"], bz + z - .02, bz + z + .02, .014, .010, m=2, **THIN))
    for x in (-.78, -.60, .60, .78):
        for s in (-1, 1):
            out.append(stud((x, s * .715, bz), (0, s, 0), .04, P["stud"]))
    y = -.715
    plate_c = [plate([octagon(0, bz, .50)], .07, .026, P["trim"], 1), plate([octagon(0, bz, .40)], .085, .018, P["metal_dark"], 1)]
    for c in plate_c:
        c.v[:, 1] += y - .02
    sk = [ball((0, y - .15, bz + .05), (.24, .06, .21), P["bone"], 10, 6, 2.4), ball((0, y - .14, bz - .20), (.14, .06, .10), P["bone"], 8, 5, 2.4)]
    for s in (-1, 1):
        sk.append(ball((s * .10, y - .21, bz + .07), (.06, .025, .07), "#1d1512", 6, 5))
    sk.append(ball((0, y - .22, bz - .02), (.032, .025, .05), "#3a2e24", 6, 4))
    kit.put("belt", OPT["belt"], "LowerTorso", "fixed", out + plate_c + sk)


def loincloth(kit, f):
    """Long ragged torn loincloth, front and back, dark red with a darker stained patch."""
    w, kn = f.w, f.kn
    saw = lambda u, n: np.abs(((u * n) % 1.0) - .5) * 2  # noqa: E731
    zt, zb, hw = w - .12, kn - .28, .40
    yf = lambda z: -(.72 + .14 * np.clip((zt - z) / (zt - zb), 0, 1))  # noqa: E731
    L = zt - zb

    def fn(u, v):
        x = (2 * u - 1) * (hw - .07 * v)
        z = zt - (L - .12 * np.abs(2 * u - 1) - .70 * saw(u, 5) * (.5 + .5 * np.sin(u * 13 + 1))) * v
        return np.stack([x, yf(z), z], -1)
    out = [sheet(fn, .04, P["cloth"], (0, -1, 0), .03, 9, 3, -.06)]
    out += H.on([ball((.08, 0, zt - .85), (.14, .03, .26), P["cloth_dark"], 8, 5, 2.4), ball((-.17, 0, zt - 1.05), (.07, .03, .16), P["cloth_dark"], 8, 5, 2.4)], lambda x, z: yf(z) - .035)
    zt2, zb2 = w - .12, kn - .12
    yb = lambda z: .72 + .18 * np.clip((zt2 - z) / (zt2 - zb2), 0, 1)  # noqa: E731
    L2 = zt2 - zb2

    def fb(u, v):
        x = (2 * u - 1) * (.64 - .12 * v)
        z = zt2 - (L2 - .45 * np.abs(2 * u - 1) - .60 * saw(u, 7) * (.5 + .5 * np.sin(u * 17))) * v
        return np.stack([x, yb(z), z], -1)
    out.append(sheet(fb, .04, P["cloth"], (0, 1, 0), .03, 9, 3, -.06))
    kit.put("outfit", OPT["loincloth"], "LowerTorso", "fixed", out)


def trousers(kit, f):
    """Dark leather trousers with two straps and a big steel thigh plate with a bone spike on each outer leg (the shin is covered by the boot shaft)."""
    kit.put("legs", OPT["trousers"], "LowerTorso", "fixed", [f.pelvis.solid(P["trousers"], bevel=.10, top=.03, m=2, **THIN)])
    up = [f.uleg.solid(P["trousers"], bevel=.22, top=.10, m=3, **MID),
          f.uleg.solid(P["strap"], f.kn + .30, f.kn + .46, off=.07, bevel=.03, top=.03, m=2, **THIN),
          f.uleg.solid(P["strap"], f.hp - .50, f.hp - .34, off=.07, bevel=.03, top=.03, m=2, **THIN)]
    x = f.xl
    zc = f.kn + .52
    hx, hz = .29, .27
    pl = plate([[(x + .02 - hx, zc - hz), (x + .02 + hx, zc - hz), (x + .02 + hx, zc + hz), (x + .02 - hx, zc + hz)]], .06, .025, P["metal"], 1)
    pl.v[:, 1] += -.50
    inner = plate([[(x + .02 - hx + .07, zc - hz + .07), (x + .02 + hx - .07, zc - hz + .07), (x + .02 + hx - .07, zc + hz - .07), (x + .02 - hx + .07, zc + hz - .07)]], .075, .02, P["metal_dark"], 1)
    inner.v[:, 1] += -.50
    up += [pl, inner]
    for dx in (-.21, .21):
        for dz in (-.19, .19):
            up.append(stud((x + .02 + dx, -.575, zc + dz), (0, -1, 0), .034, P["stud"]))
    up.append(O.spike((x + .02, -.60, zc), (.0, -1, .1), .26, .11, P["bone"]))
    kit.lr("legs", OPT["trousers"], "UpperLeg", "fixed", up)


def bracers(kit, f):
    """Chunky bracers of stacked leather straps with metal studs on both forearms, two small bone spikes on the outer side."""
    x, el, wr = f.xa, f.el, f.wr
    v = Block([(wr + .02, x, 0, .42, .44, .12), (el - .10, x, 0, .375, .39, .12)])
    z0, z1 = wr + .26, el - .04
    out = [v.solid(P["leather"], z0, z1, 0, .03, m=2, **MID)]
    bands = np.linspace(z0 + .02, z1 - .16, 4)
    for i, zb in enumerate(bands):
        out.append(v.solid(P["strap"] if i % 2 == 0 else P["leather_dark"], zb, zb + .13, .05, .04, m=2, **THIN))
    for zb in (bands[1], bands[3]):
        zz = zb + .065
        hx, hy = v.at(zz)[2] + .05, v.at(zz)[3] + .05
        for k in range(7):
            a = math.radians(-120 + k * 30)
            out.append(stud((x + hx * math.cos(a), hy * math.sin(a), zz), (math.cos(a), math.sin(a), 0), .034, P["stud"]))
    hx = v.at(z1 - .3)[2]
    for dz, ln in ((-.04, .26), (.12, .20)):
        out.append(O.spike((x + hx - .03, 0, z1 - .30 + dz), (1, 0, .35), ln, .075, P["bone"]))
    kit.lr("bracers", OPT["bracers"], "LowerArm", "fixed", out)


def boots(kit, f):
    """Heavy dark boots: wide shaft with straps, steel bands at the top and the base, big steel toe cap; no spikes."""
    x, an, fx = f.xl, f.an, f.fx
    b = Block([(an - .10, x, .01, .44, .465, .15), (an + .40, x, .01, .49, .51, .16), (an + .95, x, .01, .51, .53, .17)])
    lower = [b.solid(P["boot"], bevel=.04, m=2, **MID), b.solid(P["strap"], an + .30, an + .44, .04, .04, m=2, **THIN),
             b.solid(P["metal_dark"], an + .76, an + .94, .06, .06, m=2, **THIN)]
    for dx in (-.30, 0, .30):
        lower.append(stud((x + dx, -.56, an + .85), (0, -1, 0), .035, P["stud"]))
    foot = [f.sole.solid(P["sole"], bevel=.03, m=2, **THIN), f.upper.solid(P["boot"], bevel=.02, top=.15, m=2, arc=4, flat=1, seg=2),
            Block([(.12, fx, -.66, .50, .26, .22), (.34, fx, -.63, .46, .22, .20)]).solid(P["steel"], bevel=.02, top=.17, m=2, arc=3, seg=2, flat=1)]
    kit.lr("footwear", OPT["boots"], "LowerLeg", "fixed", lower)
    kit.lr("footwear", OPT["boots"], "Foot", "fixed", foot)


def paint(kit, f):
    """White war-paint stripes: three slanted bands on the outer front of each upper arm, standing .05 stud proud of the skin and below the pauldron."""
    x, el = f.xa, f.el
    out = []
    p = 3.5
    for k in range(3):
        zc = el + .04 + .13 * k
        pts, nrm = [], []
        for i, a in enumerate(np.radians(np.linspace(-10, -95, 6))):
            c, s = math.cos(a), math.sin(a)
            r = (abs(c) ** p + abs(s) ** p) ** (-1 / p)
            hx, hy = .30 + .03, .32 + .03
            pts.append((x + hx * r * c, hy * r * s, zc + .20 * (1 - i / 5)))
            nrm.append((c, s, 0))
        out.append(sweep(pts, .042, .024, nrm, P["paint"], 4, 8, 2.2))
    kit.lr("outfit", OPT["paint"], "UpperArm", "fixed", out)


# ---------------------------------------------------------------- assembly
def build_kit(f):
    kit = R.Kit()
    R.body(kit, f)
    kit.rows.pop(("body", "base", "LowerTorso", "fixed"))             # their dark shorts: hidden under the trousers, dropped for the triangle budget
    kit.rows.pop(("body", "base", "LeftUpperLeg", "fixed"))
    kit.rows.pop(("body", "base", "RightUpperLeg", "fixed"))
    face(kit, f)
    reuse(kit, O.orc_ears, f, {"orc_pointed": "enemy_orc_pointed"})
    hair(kit, f)
    for fn in (harness, fur, shoulders, belt, loincloth, trousers, bracers, boots, paint):
        fn(kit, f)
    return kit


def orc_scales():
    sc = R.fit_scales("orc")
    if APPLY_SCALE_OVERRIDES:
        for k, mult in O.SCALE_OVERRIDES.items():
            sc[k] = tuple(a * b for a, b in zip(sc[k], mult))
    return sc


def build_meshes():
    base, rig = R.base_rig(), R.Rig(orc_scales())
    kit = build_kit(R.Frame(base))
    meshes = X.bake_kit(kit, base, rig)
    rig.before = figure_extent(meshes)[1][2], rig.centre["Head"].z + rig.size("Head")[1] / 2
    rig.k = scale_figure(rig, meshes)
    return rig, meshes


def scale_figure(rig, meshes):
    """Scale the WHOLE finished figure (body and gear) uniformly about the origin (feet stay at z = 0) so that the top of the Head part is HEAD_TARGET x HUMAN_HEIGHT."""
    k = round(HEAD_TARGET * HUMAN_HEIGHT / float(rig.centre["Head"].z + rig.size("Head")[1] / 2), 4)
    for m in meshes.values():
        m["v"] = m["v"] * k
    for d in (rig.centre, rig.pivot):
        for key in d:
            d[key] = d[key] * k
    rig.s = {p: tuple(a * k for a in v) for p, v in rig.s.items()}
    return k


def figure_extent(meshes):
    allv = np.vstack([m["v"] for m in meshes.values()])
    return allv.min(0), allv.max(0)


def check(rig, meshes):
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    over = {n: t for n, t in tri.items() if t > MAX_MESH_TRIANGLES}
    assert not over, f"meshes over {MAX_MESH_TRIANGLES} triangles: {over}"
    assert sum(tri.values()) <= MAX_TOTAL_TRIANGLES, f"{sum(tri.values())} triangles over {MAX_TOTAL_TRIANGLES}"
    assert max(map(len, meshes)) <= 63, "mesh name too long"
    covered = {m["key"][2] for m in meshes.values()}
    assert covered == set(PARTS) and len(PARTS) == 15, f"R15 parts missing: {sorted(set(PARTS) - covered)}"
    lo, hi = figure_extent(meshes)
    feet = min(m["v"][:, 2].min() for m in meshes.values() if m["key"][2].endswith("Foot"))
    assert abs(float(lo[2])) < 1e-3 and abs(float(feet)) < 1e-3, f"feet are not at z = 0 (lowest {lo[2]:.4f}, feet {feet:.4f})"


def check_height(rig, meshes):
    ratio = height_info(rig, meshes)["ratioHeadTop"]
    assert HEIGHT_RATIO[0] <= ratio <= HEIGHT_RATIO[1], f"head top / {HUMAN_HEIGHT} = {ratio:.3f} outside {HEIGHT_RATIO}"


def height_info(rig, meshes):
    head_top = float(rig.centre["Head"].z + rig.size("Head")[1] / 2)
    top = float(figure_extent(meshes)[1][2])
    return {"headTopStuds": round(head_top, 3), "figureTopStuds": round(top, 3), "ratioHeadTop": round(head_top / HUMAN_HEIGHT, 3), "ratioFigure": round(top / HUMAN_HEIGHT, 3),
            "scaleFactor": rig.k, "figureTopBeforeScale": round(float(rig.before[0]), 3), "headTopBeforeScale": round(float(rig.before[1]), 3)}


# ---------------------------------------------------------------- pictures
def mk(meshes, *keys):
    return sorted(n for n, m in meshes.items() if (m["key"][0], m["key"][1]) in keys)


def figure_names(meshes):
    body = sorted(n for n, m in meshes.items() if m["key"][0] == "body")
    return body + sorted(n for n, m in meshes.items() if m["key"][0] not in ("body", "face", "hairstyle", "ears")) + \
        mk(meshes, ("ears", "enemy_orc_pointed"), ("face", FACE_OPTION), ("hairstyle", HAIR_OPTION))


def render(rig, meshes, out, views, res, samples):
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    hair_rgb = X.hex_rgb(T.rgb(HAIR_TINT))
    names = figure_names(meshes)
    for label, (az, el) in VIEWS.items():
        if "all" not in views and label not in views:
            continue
        F = X.dress(rig, meshes, names, ORC_SKIN, hair_rgb, mat)
        lb.pose_worn(F, STAND_POSE)
        X.shot_figure(F, cam, tt, out / f"{label}.png", az, el, res, rig, False)
        X.clear(F)
    for label, az in (("face-front", 0), ("face-34", -32)):
        if "all" not in views and label not in views:
            continue
        sel = sorted(n for n, m in meshes.items() if m["key"][0] == "body") + mk(meshes, ("ears", "enemy_orc_pointed"), ("face", FACE_OPTION), ("hairstyle", HAIR_OPTION))
        F = X.dress(rig, meshes, sel, ORC_SKIN, hair_rgb, mat)
        lb.pose_worn(F, STAND_POSE)
        X.shot_figure(F, cam, tt, out / f"{label}.png", az, 5, res, rig, True)
        X.clear(F)


def compare(sheet_path, out, hero):
    """Separate process: sheet views (top) next to the renders of this model (bottom) -> out/vergleich.png. Numpy only."""
    img = bpy.data.images.load(str(sheet_path))
    w, h = img.size
    px = np.array(img.pixels[:], np.float32).reshape(h, w, 4)[::-1]
    s = w / 1536
    box = lambda x0, x1, y0, y1: px[int(y0 * s):int(y1 * s), int(x0 * s):int(x1 * s), :3]  # noqa: E731
    top = [box(0, 425, 70, 690)] if hero else []
    top += [box(445, 628, 105, 315), box(650, 775, 105, 315), box(808, 910, 105, 315), box(935, 1115, 105, 315)]
    names = (["three-quarter"] if hero else []) + ["front", "left", "right", "back"]
    mine = []
    for v in names:
        im = bpy.data.images.load(str(out / f"{v}.png"))
        mine.append(np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)[::-1, :, :3])
    rows, th = [], 640
    for group in (top, mine):
        parts = []
        for a in group:
            ww = int(a.shape[1] * th / a.shape[0])
            parts.append(a[np.linspace(0, a.shape[0] - 1, th).astype(int)][:, np.linspace(0, a.shape[1] - 1, ww).astype(int)])
        rows.append(np.concatenate(parts, 1))
    wmax = max(r.shape[1] for r in rows)
    rows = [np.pad(r, ((0, 0), (0, wmax - r.shape[1]), (0, 0)), constant_values=.18) for r in rows]
    full = np.concatenate(rows, 0)[::-1]
    res_img = bpy.data.images.new("cmp", full.shape[1], full.shape[0])
    rgba = np.ones((full.shape[0], full.shape[1], 4), np.float32)
    rgba[..., :3] = full
    res_img.pixels.foreach_set(rgba.reshape(-1))
    res_img.filepath_raw = str(out / "vergleich.png")
    res_img.file_format = "PNG"
    res_img.save()


# ---------------------------------------------------------------- blend and spec
def load_common():
    spec = importlib.util.spec_from_file_location("eldoria_gen_common", REPO / "tools/gen/common.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def save_blend(rig, meshes, path):
    """Fresh scene: material, ROOT empty, one object per mesh with its origin at the R15 part centre; written with tools/gen/common.py save_blend."""
    C = load_common()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = lb.material()
    root = bpy.data.objects.new(f"ROOT | {ID}", None)
    bpy.context.scene.collection.objects.link(root)
    skin, hair = np.array(ORC_SKIN, float) / 255, np.array(X.hex_rgb(T.rgb(HAIR_TINT)), float) / 255
    for n, m in sorted(meshes.items()):
        c = np.array(rig.centre[m["key"][2]][:])
        me = bpy.data.meshes.new(n)
        me.from_pydata(((m["v"] - c) * X.STUD).tolist(), [], m["f"].tolist())
        me.polygons.foreach_set("use_smooth", np.ones(len(m["f"]), bool))
        me.normals_split_custom_set(m["loops"].tolist())
        kind = m["key"][3]
        mult = skin if kind == "skin" else hair if kind == "hair" else np.ones(3)
        for name, arr in (("Color", np.vectorize(X.linear)(X.stored_colour(m) * mult)), (eh.ATTR, X.stored_colour(m))):
            col = np.ones((m["f"].size, 4), np.float32)
            col[:, :3] = arr[m["f"].reshape(-1)]
            me.color_attributes.new(name, "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
        me.color_attributes.active_color_index = me.color_attributes.render_color_index = 0
        me.materials.append(mat)
        o = bpy.data.objects.new(n, me)
        bpy.context.scene.collection.objects.link(o)
        o.parent, o.location = root, tuple(c * X.STUD)
    bpy.context.preferences.filepaths.save_version = 0
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    C.save_blend(path)
    hits = C.scan_blend_for_absolute_paths(path)
    assert not hits, f"absolute paths in the .blend: {hits}"


def non_manifold_edges(m):
    """Edges (by vertex index, as written to the .blend) that do not have exactly two triangles."""
    f = m["f"]
    e = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), 1)
    _, cnt = np.unique(e, axis=0, return_counts=True)
    return int((cnt != 2).sum())


def write_spec(rig, meshes, path):
    rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]  # noqa: E731
    skel = [m for m in meshes.values() if m["key"][0] == "body"]
    allv = np.vstack([m["v"] for m in skel])
    ext = [round(float(q), 3) for q in (allv.max(0) - allv.min(0))[[0, 2, 1]]]
    hi = height_info(rig, meshes)
    lo_, hi_ = figure_extent(meshes)
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    spec = {
        "id": ID, "category": "character-body", "race": "Orc",
        "description": "Enemy Orc warrior, base rarity, after the owner's design sheet 'Ork-Krieger (R15)' variant a: R15 body at 1.25 x human size (whole figure scaled uniformly), darker warm olive skin, own angry face "
                       "(brow ridge, big eyes, wide nose and jaw, two big tusks), pointed ears, long black layered hair with a high topknot/ponytail and two plaited braids, asymmetric pauldrons (big layered spiked on the right, small smooth on the left), "
                       "large shaggy fur mantle, leather X chest straps with a steel ring, chunky belt with a big skull plate, long torn red loincloth, studded stacked-strap bracers, heavy boots, white war-paint stripes. "
                       "15 rigid R15 body parts (16336 triangles, the player-orc body) plus separate gear meshes per part; hands empty. Toy / low-poly style of the Robelior orc.",
        "status": "built in Blender, rendered and compared with the design sheet; not exported, not uploaded, not imported into Studio, not walk-tested, no animation test",
        "source": BLEND_REL,
        "generator": "tools/gen/characters/enemy_orc_warrior.py (reuses the player-orc generator of commit " + DEPS_COMMIT + ")",
        "provenance": "procedural, own work: generated by the script above on top of the pinned player-orc generator; the owner's design sheet was looked at for proportions, colours and gear only. "
                      "Nothing was traced, projected or copied from it, and the sheet is not part of the repository.",
        "license": "project licence (see LICENSE); no third-party content",
        "base": {
            "status": "PROVISIONAL",
            "sourceCommit": DEPS_COMMIT, "sourceBranch": "feat/robelior-characters",
            "reused": ["body (robelior_human.body, 16336 triangles) with their part scale overrides", "ears (robelior_orc.orc_ears)", "fur strand, spike helpers (robelior_orc.fur_rows, spike)",
                       "Skull, Frame, Kit, place (robelior_human)", "bake_kit, dress, shot_figure (export_robelior_kit)"],
            "newlyBuilt": ["face option enemy_orc_angry (own brow ridge, eyes, nose, jaw, tusks; their dot-eye face is not used)", "hair with layered strands, topknot/ponytail and two bead braids", "chest harness", "fur mantle and collar",
                           "asymmetric pauldrons", "belt with skull plate", "loincloth", "trousers with thigh plates", "bracers", "boots", "war paint", "uniform figure scale"],
            "scaleOverrides": {"applied": APPLY_SCALE_OVERRIDES, "table": {k: list(v) for k, v in O.SCALE_OVERRIDES.items()}, "note": "same part proportions as the player orc; then one uniform scale of the whole figure (see heightRatio.scaleFactor)"},
            "fitFile": "assets/characters/robelior-fit.json (orc multiplesOfHuman, PROVISIONAL there)",
            "blobHashes": dict(sorted(EXPECTED_BLOBS.items())),
        },
        "tierPalette": {"tier": TIER, "tiers": {k: v for k, v in TIERS.items()}},
        "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
        "units": {"blender": "metre", "studM": X.STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y",
        "meshOrigin": "R15 part centre (rest pose) of the part the mesh belongs to; the objects sit under ROOT at the part centres",
        "colouring": "per-corner vertex colours (sRGB numbers, attribute EldoriaBake; 'Color' holds the linear render colour); skin meshes store ratios to the neutral tint and are rendered with the orc green "
                     f"{list(ORC_SKIN)}, hair meshes ratios to {HAIR_TINT}, fixed meshes keep their colour; soft occlusion baked in",
        "heightStuds": hi["headTopStuds"], "figureHeightStuds": hi["figureTopStuds"], "humanHeightStuds": HUMAN_HEIGHT,
        "heightRatio": {"headTop": hi["ratioHeadTop"], "figure": hi["ratioFigure"], "required": list(HEIGHT_RATIO), "scaleFactor": hi["scaleFactor"], "headTopBeforeScale": hi["headTopBeforeScale"], "figureTopBeforeScale": hi["figureTopBeforeScale"],
                        "note": "owner: enemies are R15 bodies at another size. The whole finished figure (body and gear) is scaled uniformly by scaleFactor, feet at z = 0, so that headTop = 1.25 x 5.327 (asserted within required); figure = highest vertex of any mesh incl. hair, ponytail and spikes at rest (informational)"},
        "restExtentStuds": ext, "figureExtentStuds": [round(float(q), 3) for q in (hi_ - lo_)[[0, 2, 1]]],
        "triangleBudget": {"maxPerMesh": MAX_MESH_TRIANGLES, "maxTotal": MAX_TOTAL_TRIANGLES, "raisedFrom": 40000, "reason": "denser hair, fur and layered gear on the reused 16336-triangle body; LOD is a later slice", "sheetTarget": SHEET_TARGET},
        "maxTrianglesPerMesh": MAX_MESH_TRIANGLES, "maxTriangles": MAX_TOTAL_TRIANGLES, "triangles": sum(tri.values()), "meshCount": len(meshes),
        "partScales": {p: [round(x, 6) for x in rig.s[p]] for p in PARTS}, "partScalesNote": "player-orc part scales multiplied by the uniform figure scaleFactor",
        "jointPivotsStuds": {p: rob(v) for p, v in rig.pivot.items()}, "partCentresStuds": {p: rob(v) for p, v in rig.centre.items()},
        "r15Parts": list(PARTS),
        "weapons": [],
        "weaponNote": "hands stay empty: no new-style orc axe exists yet",
        "validation": "assets prepare was NOT run; replaced by the generator asserts (R15 parts, feet at z = 0, head-top ratio, triangle caps, mesh name length, no absolute paths in the .blend) and tests/enemy-orc-warrior.test.mjs; nonManifoldEdges are measured per mesh (open sweeps and sheets have boundary edges)",
        "collision": "none defined (visual parts only); for gameplay use the standard R15 hit boxes, the pauldron spikes and the ponytail are not collision",
        "meshes": [{"name": n, "r15Part": m["key"][2], "slot": m["key"][0], "option": m["key"][1], "kind": m["key"][3], "triangles": tri[n],
                    "sizeStuds": X.part_info(rig, m, n)["size"], "nonManifoldEdges": non_manifold_edges(m)} for n, m in sorted(meshes.items())],
    }
    Path(path).write_text(json.dumps(spec, indent=2) + "\n", encoding="utf-8", newline="\n")


def main():
    ap = argparse.ArgumentParser(prog="enemy_orc_warrior.py")
    ap.add_argument("--deps")
    ap.add_argument("--render")
    ap.add_argument("--views", default="all")
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    ap.add_argument("--stats", action="store_true")
    ap.add_argument("--save", action="store_true")
    ap.add_argument("--compare")
    ap.add_argument("--hero", action="store_true")
    a = ap.parse_args(ARGV)
    if a.compare:
        compare(a.compare, Path(a.render).resolve(), a.hero)
        return
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rig, meshes = build_meshes()
    tri = sum(len(m["f"]) for m in meshes.values())
    worst = max(meshes, key=lambda n: len(meshes[n]["f"]))
    hi = height_info(rig, meshes)
    print(f"ENEMY ORC: {len(meshes)} meshes, {tri} triangles, max {len(meshes[worst]['f'])} ({worst}); height {hi}")
    if a.stats:
        for n in sorted(meshes):
            print(f"  {n}: {len(meshes[n]['f'])}")
    check(rig, meshes)
    check_height(rig, meshes)
    if a.save:
        save_blend(rig, meshes, REPO / BLEND_REL)
        write_spec(rig, meshes, REPO / SPEC_REL)
        print(f"SAVED {BLEND_REL} and {SPEC_REL}")
    if a.render:
        render(rig, meshes, Path(a.render).resolve(), a.views.split(","), a.res, a.samples)


if __name__ == "__main__":
    main()
