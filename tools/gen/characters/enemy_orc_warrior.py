"""Enemy "Orc warrior" (base rarity, R15, rigid per-part meshes) in the toy / low-poly style of the Robelior orc.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_orc_warrior.py -- [--deps DIR] [--stats] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save]
  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_orc_warrior.py -- --compare SHEET.webp --render DIR [--hero]     (separate process: sheet next to renders)

Scale: the owner asked for enemies that are R15 bodies at another size, and (2026-12-27) for an enemy orc broader and bigger than the player orc with visible muscles. The part proportions are the shared player-orc scales times the enemy-only ENEMY_SCALES table; afterwards the WHOLE finished figure
(body and gear alike) is scaled uniformly (feet stay at z = 0) so that the top of the Head part is HEAD_TARGET (1.33) x the human 5.327 studs. The factor is recorded in the spec.

Reuses, unmodified, the player-orc generator of another session (body, head and face, ears, fur, spike, pauldron and ring helpers). That code lives
at commit aceea9a9 (branch feat/robelior-characters): the modules are taken from the working tree only when ALL EXPECTED_BLOBS match there, else
from builds/robelior-deps/aceea9a9 (git archive of that commit, see DEPS_HOWTO), or from --deps. EXPECTED_BLOBS pins every imported module and
data file by git blob hash (CRLF normalised to LF); a mismatch stops the run. Their files are never edited, their builders never replaced in place:
everything that differs from the design sheet (face, hair, chest straps, fur mantle, pauldrons, skull belt, loincloth, trousers, bracers, boots, war paint)
is built here as enemy_orc_* slot options from their helpers. Without --save nothing is written into the repository.

Head: the owner-approved common head of all four races (commit f27af97b of the races session, tools/gen/characters/robelior_head.py: rounder, NO nose, flat features, black oval
eyes with glint) is used by the shared part set face/hair/ears.enemy_orc_*_shared, from the SECOND pinned root builds/robelior-deps/f27af97b-head (only that module and its fit file, own
HEAD_BLOBS table, own spec field sharedHead). The body stays on the aceea9a9 root and is unchanged. The orc adds heavier brows and big triangular tusks to it. PROVISIONAL: brows and tusks may
change upstream (upstream uses the shared head only for the human so far). The old face / hair / ears parts stay selectable (state in-progress, not in the .blend).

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
# Second pinned root: the common head of the races session (local commit f27af97b). toy_lib and lowpoly_body are byte-identical in both commits, so only these two files are taken.
HEAD_COMMIT = "f27af97b"
HEAD_DEFAULT = REPO / "builds" / "robelior-deps" / (HEAD_COMMIT + "-head")
HEAD_HOWTO = (f"git archive {HEAD_COMMIT} -- tools/gen/characters/robelior_head.py assets/characters/robelior-fit.json"
              f" | tar -x -C builds/robelior-deps/{HEAD_COMMIT}-head")
HEAD_BLOBS = {
    "tools/gen/characters/robelior_head.py": "70230c478613080a56de514e848886a0f65c57ab",
    "assets/characters/robelior-fit.json": "d1d98821b98e0b912869b9314e6b5d77c86024a9",
}
ID = "enemy-orc-warrior-v1"
SPEC_REL, BLEND_REL = f"assets/specs/{ID}.json", f"assets/source/{ID}.blend"
HUMAN_HEIGHT = 5.327                  # studs, human of assets/characters/robelior-fit.json (top of the Head part)
HEIGHT_RATIO = (1.15, 1.35)           # design sheet: scale ~1.15 - 1.35 x R15 character
HEAD_TARGET = 1.33                    # owner 2026-12-27: enemy orc broader and bigger than the players; top of the Head part = 1.33 x the human 5.327 studs, whole figure scaled uniformly
MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = 19000, 45000   # total raised from 40000: denser hair, fur and layered gear on a 16336-triangle player-orc body base (before the own muscle meshes); LOD is a later slice
BODY_TRIANGLES = 16336                # reused player-orc body incl. hands, feet and head; torso and arm skin are replaced by own muscle meshes
SHEET_TARGET = ("design sheet target 3.5k - 7k triangles in 6 - 12 meshes (and docs/CHARACTER-VARIANTS.md lines ~445-447) is exceeded on purpose: the player-orc body it started from "
                f"had {BODY_TRIANGLES} triangles; the total cap was raised explicitly from 40000 to {MAX_TOTAL_TRIANGLES} for denser hair, fur and layered gear; an LOD is a later slice")


def blob_sha1(path):
    data = Path(path).read_bytes().replace(b"\r\n", b"\n")
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def deps_root(argv):
    """--deps wins; else REPO only if ALL pinned blobs of EXPECTED_BLOBS match there, else the pinned DEPS_DEFAULT root."""
    if "--deps" in argv:
        return Path(argv[argv.index("--deps") + 1]).resolve()
    if all((REPO / rel).exists() and blob_sha1(REPO / rel) == want for rel, want in EXPECTED_BLOBS.items()):
        return REPO
    return DEPS_DEFAULT


def verify_deps(root, table=None, commit=DEPS_COMMIT, howto=DEPS_HOWTO):
    bad = []
    for rel, want in (EXPECTED_BLOBS if table is None else table).items():
        p = root / rel
        if not p.exists():
            bad.append(f"{rel}: missing")
        elif blob_sha1(p) != want:
            bad.append(f"{rel}: blob {blob_sha1(p)} != expected {want}")
    if bad:
        raise SystemExit("reused generator does not match the pinned commit " + commit + ":\n  " + "\n  ".join(bad) + f"\n  get it with: {howto}")


ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
DEPS = deps_root(ARGV)
verify_deps(DEPS)
HEAD_DEPS = Path(ARGV[ARGV.index("--head-deps") + 1]).resolve() if "--head-deps" in ARGV else HEAD_DEFAULT
verify_deps(HEAD_DEPS, HEAD_BLOBS, HEAD_COMMIT, HEAD_HOWTO)
sys.dont_write_bytecode = True
sys.path.insert(0, str(DEPS / CHAR_DIR))

import bpy  # noqa: E402
import numpy as np  # noqa: E402

import copy  # noqa: E402

import export_hero as eh  # noqa: E402
import export_robelior_kit as X  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_human as R  # noqa: E402
import robelior_orc as O  # noqa: E402
import toy_human as H  # noqa: E402
import toy_lib as T  # noqa: E402
from lowpoly_body import PARTS  # noqa: E402
from toy_lib import A, Block, ball, mirror, mix, plate, sheet, sweep, unit  # noqa: E402
from mathutils import Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402
import lowpoly_body as LB  # noqa: E402


def import_shared_head(root):
    """Import robelior_head from the second pinned root. It reads head.form from lowpoly_body.REPO / assets/characters/robelior-fit.json AT IMPORT, so lowpoly_body.REPO is redirected for
    that one import only and restored; the body (R.FIT, the fit scales, R.SKIN_OFF) must stay exactly as it was."""
    fit0, scales0, repo0 = copy.deepcopy(R.FIT), {r: R.fit_scales(r) for r in ("human", "orc")}, LB.REPO
    LB.REPO = root
    try:
        sp = importlib.util.spec_from_file_location("robelior_head", root / CHAR_DIR / "robelior_head.py")
        mod = importlib.util.module_from_spec(sp)
        sys.modules["robelior_head"] = mod
        sp.loader.exec_module(mod)
    finally:
        LB.REPO = repo0
    assert LB.REPO == repo0 and R.FIT == fit0, "importing the shared head changed the body fit data"
    assert {r: R.fit_scales(r) for r in ("human", "orc")} == scales0, "importing the shared head changed the fit scales"
    assert "form" in mod.HEAD, "shared head fit file has no head.form"
    return mod


HD = import_shared_head(HEAD_DEPS)

# ---------------------------------------------------------------- decisions
APPLY_SCALE_OVERRIDES = True          # shared player-orc part proportions (their SCALE_OVERRIDES table, read only) ...
# ... times this enemy-only table (owner decision 2026-12-27: the enemy orc is broader and bigger than the players, muscles visible); then ONE uniform scale of the whole figure (HEAD_TARGET).
ENEMY_SCALES = {"Head": (1.08, 1.03, 1.04), "UpperTorso": (1.07, 1.0, 1.0), "LowerTorso": (.92, 1.0, 1.0),
                "UpperArm": (1.10, 1.45, 1.02), "LowerArm": (1.10, 1.36, 1.0), "Hand": (.96, .85, 1.04),
                "UpperLeg": (1.02, 1.22, 1.0), "LowerLeg": (.96, 1.24, .92), "Foot": (.82, 1.0, 1.0)}
# Final x of the part centres (studs, after the uniform scale), measured on the design sheet (estimates, ground-to-shoulder = 5.33 studs): the sheet arms hang close to the body, the
# legs stand about one stud off the centre line. The whole chain (centre and joint pivot) of an arm / leg is shifted sideways by the same amount.
ARM_X, LEG_X = 1.95, 1.0
# Pauldron ellipsoid radii (x, y, z) and cut depth in base units of the upper arm part (the part scale applies on top): wide and shallow, width about 1.2 x the upper arm.
PAULD = {"cap": (.41, .46, .24), "cut": .08, "l1": (.45, .50), "l2": (.44, .47), "small": (.38, .40, .19), "small_l": (.44, .47)}
SKIN_OFF = R.SKIN_OFF
SKIN_N, INK_N = O.SKIN, "#1a1210"     # neutral skin tint the skin meshes are modelled in
HAIR_TINT = "#3a363c"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-enemies.parts.json", "assets/characters/robelior-enemies.presets.json"
DEFAULT_PRESET = "orc_warrior_common"
# Tier palettes (names follow the item rarities of src/shared/Eldoria/UiTheme.luau). A tier is a row here (same builders, other colours), not new geometry.
# The builders read the module-level dict P; use_tier() refills it IN PLACE before a build (one preset per process step).
TIERS = {
    "Common": {
        "cloth": "#862222", "cloth_dark": "#52120f", "trim": "#8f8b84", "metal": "#5a4538", "metal_dark": "#37383c", "steel": "#6a6a72",
        "skin": "#7A8634", "sclera": "#ECE6CF", "tie": "#7a3a24", "metal2": "#6b5646",
        "leather": "#6E4A2C", "leather_dark": "#4a3220", "strap": "#3a2616", "trousers": "#251e18", "boot": "#4a2e1c", "sole": "#2a1b14",
        "pauld": "#5f564c", "pauld2": "#72685b", "pauld_rim": "#a89f8e", "fur_root": "#241912", "fur_tip": "#6c5738", "bone": "#EDE3CC", "paint": "#EAE4D2", "stud": "#c9ccd2",
    },
}
TIERS["Rare"] = dict(TIERS["Common"], cloth="#2a4f9a", cloth_dark="#16305f", trim="#d3d8e0", metal="#8f959f", metal_dark="#4d5663", steel="#b3b9c4",
                     pauld="#8d939e", pauld2="#a8aeb9", pauld_rim="#dde1e8", stud="#f0f2f5")
P = {}


ORC_SKIN = (0, 0, 0)


def use_tier(name):
    global ORC_SKIN
    P.clear()
    P.update(TIERS[name])
    ORC_SKIN = tuple(int(P["skin"][i:i + 2], 16) for i in (1, 3, 5))   # skin tint of the tier (darker, warmer olive than the player orc (139, 163, 62); the same value in Common and Rare)


use_tier("Common")
STAND_POSE = dict(O.STAND_POSE)
VIEWS = {"front": (0, 5), "left": (90, 5), "right": (-90, 5), "back": (180, 5), "three-quarter": (-36, 8), "top": (0, 89)}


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


# ---------------------------------------------------------------- muscles (own skin meshes for torso and arms, rigid per R15 part)
MUSCLE_GAIN = 1.9                    # strength of every muscle lobe
SKIN_DIM = .90                        # all body skin is modelled 10 percent darker than the neutral tint; muscle highs reach 1.0, grooves go darker (stored ratios are capped at 1)


def torso_lobes(f):
    """(cx, cy, cz, rx, ry, rz, amplitude, mode) in studs, base-figure coordinates, front -Y. mode r: along the section normal, z: upwards."""
    w, L = f.w, []
    for s in (-1, 1):
        L += [(s * .40, -.56, w + 1.04, .40, .30, .27, .15, "r"),            # pectoral
              (s * .40, -.56, w + .72, .36, .22, .07, -.05, "r"),             # groove under the pectoral
              (s * .80, -.22, w + .30, .22, .45, .30, .05, "r"),              # oblique
              (s * .50, .08, w + 1.58, .50, .55, .24, .15, "z"),              # trapezius, raising the shoulder line to the neck
              (s * .50, .52, w + 1.25, .42, .30, .40, .10, "r"),              # upper back / trapezius
              (s * .62, .52, w + .62, .40, .30, .50, .09, "r"),               # latissimus
              (s * .40, .52, w + 1.18, .30, .30, .25, .08, "r"),              # shoulder blade
              (s * .17, .52, w + .20, .12, .30, .32, .05, "r"),               # lower back
              (s * .75, -.15, w + 1.36, .30, .40, .22, .07, "r")]             # front deltoid root
        L += [(s * .19, -.56, w + zz, .17, .25, .085, .075, "r") for zz in (.33, .51, .69)]   # abdominal blocks, two columns by three rows
    L += [(0, -.56, w + .95, .06, .30, .55, -.07, "r"), (0, -.56, w + .52, .035, .30, .30, -.06, "r"), (0, .52, w + .85, .07, .30, .90, -.07, "r")]   # sternum, linea alba, spine
    return L


def arm_lobes(f):
    """Left upper arm (outer side +X): deltoid cap, biceps, triceps, creases between them (negative lobes)."""
    xa, sh, el = f.xa, f.sh, f.el
    zm = (sh + el) / 2
    return [(xa + .10, 0, sh - .26, .42, .34, .30, .040, "r"), (xa, -.24, zm - .02, .28, .22, .40, .050, "r"), (xa, .24, zm - .06, .30, .22, .44, .042, "r"),
            (xa, -.02, el + .02, .30, .30, .10, -.030, "r")]


def forearm_lobes(f):
    xa, el = f.xa, f.el
    return [(xa + .04, -.20, el - .22, .34, .24, .34, .06, "r"), (xa + .04, .28, el - .26, .30, .22, .34, .05, "r")]


def lobe_bump(p, lobes):
    d = np.zeros(len(p))
    dz = np.zeros(len(p))
    for cx, cy, cz, rx, ry, rz, a, mode in lobes:
        q = ((p[:, 0] - cx) / rx) ** 2 + ((p[:, 1] - cy) / ry) ** 2 + ((p[:, 2] - cz) / rz) ** 2
        b = a * MUSCLE_GAIN * np.clip(1 - q, 0, 1) ** 1.3
        if mode == "z":
            dz += b
        else:
            d += b
    return d, dz


def muscle_solid(block, lobes, off, **kw):
    """Block skin with the muscle lobes pushed into its surface (one closed mesh, no stacked geometry); colour: darker in the grooves, lighter on the highs."""
    g = block.solid(SKIN_N, off=off, **kw)
    v = g.v
    cx, cy, hx, hy, _ = np.array([block.at(z) for z in v[:, 2]]).T
    n = np.stack([(v[:, 0] - cx) / hx, (v[:, 1] - cy) / hy, 0 * cx], 1)
    n /= np.maximum(np.linalg.norm(n, axis=1), 1e-6)[:, None]
    d, dz = lobe_bump(v, lobes)
    g.v = v + n * d[:, None] + np.array([0, 0, 1.0]) * dz[:, None]
    g.c = np.array(T.rgb(SKIN_N)) * np.clip(SKIN_DIM + 1.9 * (d + dz) * np.where(d + dz > 0, .7, 1.6), .62, 1.0)[:, None]
    return g


def front_bump(f, x, z):
    """Height of the chest muscles over the plain torso block at the front (straps and plates ride on it); x, z scalars or arrays."""
    x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float))
    p = np.stack([x.ravel(), np.asarray(f.torso.y(x, z), float).ravel(), z.ravel()], 1)
    d, _ = lobe_bump(p, torso_lobes(f))
    return np.maximum(d, 0.0).reshape(x.shape) if x.ndim else float(max(d[0], 0.0))


def muscles(kit, f):
    for k in [k for k in kit.rows if k[0] == "body" and k[3] == "skin"]:
        for c in kit.rows[k]:
            c.c = c.c * SKIN_DIM
    for part in ("UpperTorso", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm"):
        kit.rows.pop(("body", "base", part, "skin"))
    kit.put("body", "base", "UpperTorso", "skin", [muscle_solid(f.torso, torso_lobes(f), SKIN_OFF, bevel=.05, top=.16, m=20, arc=5, flat=7)])
    kit.lr("body", "base", "UpperArm", "skin", [muscle_solid(f.uarm, arm_lobes(f), SKIN_OFF, bevel=.24, top=.12, m=8, arc=4, flat=2, seg=3)])
    kit.lr("body", "base", "LowerArm", "skin", [muscle_solid(f.larm, forearm_lobes(f), SKIN_OFF, bevel=.05, top=.24, m=8, arc=4, flat=2, seg=3)])


# ---------------------------------------------------------------- head
def face(kit, f, opt):
    """Own face on the shared head: heavy brow ridge of the same skin, big angry eyes under it, wide nose, wide protruding lower jaw, two big tusks."""
    sk = R.Skull(f, "B")
    z0, eye = sk.z0, sk.z0 + .70
    skull = sk.solid(SKIN_N, m=8, arc=6, flat=5, seg=5)
    neck = Block([(z0 - .34, 0, .03, .66, .58, .18), (z0 + .16, 0, .02, .56, .50, .16)]).solid(SKIN_N, bevel=.02, m=2)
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
    kit.put("face", opt, "Head", "skin", [skull, neck] + R.on(skin_extra, sk.y))
    kit.put("face", opt, "Head", "fixed", R.on(feat, sk.y))


CTX = {}                              # base rig and enemy rig (set by build_meshes): hair and braids are modelled on the finished enemy rig and mapped back


def part_k(part):
    n, o = CTX["rig"].s[part], CTX["base"].s[part]
    return A([n[0] / o[0], n[2] / o[2], n[1] / o[1]])


def to_rig(part, p):
    """Point in base-figure coordinates of a part -> enemy rig coordinates (forward of R.place)."""
    base, rig = CTX["base"], CTX["rig"]
    return A(rig.centre[part][:]) + (A(p, float) - A(base.centre[part][:])) * part_k(part)


def from_rig(part, comps):
    """Components modelled in enemy rig coordinates -> base coordinates of the part (inverse of R.place), so bake_kit puts them exactly there."""
    base, rig = CTX["base"], CTX["rig"]
    k, a, b = part_k(part), A(base.centre[part][:]), A(rig.centre[part][:])
    for c in comps:
        c.v = a + (c.v - b) / k
    return comps


def spline(pts, n):
    """Catmull-Rom through the waypoints, n samples."""
    P = np.array(pts, float)
    P = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out = []
    for i in range(1, len(P) - 2):
        for t in np.linspace(0, 1, max(2, n // (len(pts) - 1)), endpoint=False):
            out.append(.5 * ((2 * P[i]) + (-P[i - 1] + P[i + 1]) * t + (2 * P[i - 1] - 5 * P[i] + 4 * P[i + 1] - P[i + 2]) * t * t + (-P[i - 1] + 3 * P[i] - 3 * P[i + 1] + P[i + 2]) * t ** 3))
    out.append(P[-2])
    return np.array(out)


def braid(f, s, col_a, col_b, anchor=None):
    """Plaited braid: one continuous core tube from the temple in front of the ear, down over the jaw line and the shoulder, lying on the chest above the pectoral
    surface, with overlapping alternating plait lobes along it, leather bands and a loose tip. Modelled on the enemy rig; returns (hair comps, fixed comps) in Head base coordinates."""
    if anchor is not None:
        return braid_shared(f, s, col_a, col_b, anchor)
    z0, w, tor = f.z0, f.w, f.torso
    an = lambda p: p  # noqa: E731
    wp = [to_rig("Head", an((s * .64, -.22, z0 + .78))), to_rig("Head", an((s * .72, -.20, z0 + .20)))]
    r_end = .105
    for zc, xc in ((w + 1.60, .66), (w + 1.30, .64), (w + .98, .62), (w + .66, .60)):        # chest points: front surface incl. the pectoral lobe, centre lying just above it
        y = float(tor.y(xc, zc)) - float(front_bump(f, xc, zc)) - .10
        wp.append(to_rig("UpperTorso", (s * xc, y, zc)))
    path = spline(wp, 60)
    seg = np.linalg.norm(np.diff(path, axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    rad = lambda t: .150 * (1 - .40 * t) + .02   # noqa: E731
    core = sweep(path, lambda k: rad(k) * .80, lambda k: rad(k) * .80, (0, -1, 0), col_a, 6, len(path), 2.2)
    hairs, bands = [core], []
    nb = 15
    for i in range(nb):
        t = (i + .5) / nb
        idx = int(np.searchsorted(cum, t * cum[-1]))
        idx = min(max(idx, 1), len(path) - 2)
        pos, tan = path[idx], unit(path[idx + 1] - path[idx - 1])
        side = np.cross(tan, (0, -1, 0))
        side = unit(side) if np.linalg.norm(side) > 1e-6 else A([1, 0, 0], float)
        sgn = 1 if i % 2 else -1
        ctr = pos + side * sgn * rad(t) * .35
        fr = T.frame(tuple(unit(tan + side * sgn * .55)), (0, -1, 0))
        r = rad(t)
        hairs.append(ball(tuple(ctr), (r * .95, r * .80, r * 1.55), mix(col_a, col_b, (i % 3) / 2), 8, 6, 2.4, fr))
        if i % 4 == 3 and i < nb - 1:
            bands.append(ball(tuple(pos), (r * 1.05, r * 1.0, .05), P["leather"], 8, 4, 2.2, T.frame(tuple(tan), (0, -1, 0))))
    end, tan = path[-1], unit(path[-1] - path[-4])
    hairs.append(ball(tuple(end + tan * .15), (.075, .065, .22), col_b, 6, 5, 2.2, T.frame(tuple(tan), (0, -1, 0))))
    bands.append(ball(tuple(end - tan * .02), (.115, .105, .05), P["tie"], 8, 4, 2.2, T.frame(tuple(tan), (0, -1, 0))))
    return from_rig("Head", hairs), from_rig("Head", bands)


def braid_obstacles(f):
    """What a braid hanging from the head must stay in front of, as finished geometry on the enemy rig (before the uniform figure scale): chest muscle skin and chest straps, which every preset wears.
    Gear that only some presets wear is left out on purpose: all presets share one hair mesh, so a braid draped over it would float where the gear is missing."""
    tmp = R.Kit()
    tmp.put("body", "base", "UpperTorso", "skin", [muscle_solid(f.torso, torso_lobes(f), SKIN_OFF, bevel=.05, top=.16, m=20, arc=5, flat=7)])
    harness(tmp, f, "harness")
    verts, polys = [], []
    for key, comps in tmp.rows.items():
        for c in comps:
            polys += [[len(verts) + i for i in q] for q in c.f]
            verts += [tuple(to_rig(key[2], q)) for q in c.v]
    return BVHTree.FromPolygons(verts, polys)


def drape(path, radius, bvh, z_free):
    """Push the path forward (-Y) until a strand of the given radius (one per sample) lies in front of the obstacles; samples above z_free (beside the face) stay.
    Running minimum, then mean over the same window: smooth, and never behind the required depth."""
    need = path[:, 1].copy()
    for i, (p, r) in enumerate(zip(path, radius)):
        if p[2] > z_free:
            continue
        for dx in (-.9, -.45, 0, .45, .9):
            for dz in (-.6, 0, .6):
                loc = bvh.ray_cast(Vector((float(p[0] + dx * r), -6.0, float(p[2] + dz * r))), Vector((0, 1, 0)))[0]
                if loc is not None:
                    depth = r * .85 * math.sqrt(1 - .65 * dx * dx - .35 * dz * dz)                       # round section: less depth needed off the middle
                    need[i] = min(need[i], loc.y - depth)
    n, k = len(path), 2
    low = np.array([need[max(i - k, 0):i + k + 1].min() for i in range(n)])
    out = path.copy()
    out[:, 1] = [low[max(i - k, 0):i + k + 1].mean() for i in range(n)]
    return out


def braid_shared(f, s, col_a, col_b, anchor):
    """Braid of the shared-head hair, after the design sheet: plaited from the temple over jaw line and fur collar down to a red tie at collar height, below it one long smooth strand
    that tapers to a point on the lower chest, above the belt. Draped close over chest skin and straps (drape), inside the front opening of the fur collar; returns (hair comps, fixed comps) in Head base coordinates."""
    z0, w = f.z0, f.w
    head = [to_rig("Head", anchor((s * .64, -.22, z0 + .78))), to_rig("Head", anchor((s * .72, -.20, z0 + .20)))]
    chest = lambda x, z: to_rig("UpperTorso", (s * x, float(f.torso.y(x, z)) - .06, z))  # noqa: E731
    wp = head + [chest(.46, w + 1.60), chest(.51, w + 1.32), chest(.53, w + 1.00), chest(.48, w + .70), chest(.52, w + .40)]     # inside the front opening of the fur collar, a slight wave at the end
    path = spline(wp, 96)
    tie = int(np.argmin(np.abs(path[:, 2] - chest(.53, w + 1.32)[2])))
    cum = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    t_tie = cum[tie] / cum[-1]
    u = cum / cum[-1]
    plait_r = lambda t: .160 - .035 * np.clip(t / t_tie, 0, 1)  # noqa: E731
    tail_q = lambda t: np.clip((t - t_tie) / (1 - t_tie), 0, 1)  # noqa: E731
    rad = np.where(u <= t_tie, plait_r(u), .115 * (1 - .9 * tail_q(u) ** 1.3))
    path = drape(path, rad, braid_obstacles(f), head[1][2])
    cum = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    fr = lambda i: T.frame(tuple(unit(path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)])), (0, -1, 0))  # noqa: E731
    upper = path[:tie + 1:2] if tie % 2 == 0 else np.vstack([path[:tie:2], path[tie]])
    hairs = [sweep(upper, lambda k: .135 - .035 * k, lambda k: .125 - .030 * k, (0, -1, 0), col_a, 6, len(upper), 2.2)]
    bands = []
    nb = 12
    for i in range(nb):
        t = (i + .5) / nb
        idx = min(max(int(np.searchsorted(cum, t * cum[tie])), 1), tie - 1)
        pos, tan = path[idx], unit(path[idx + 1] - path[idx - 1])
        side = np.cross(tan, (0, -1, 0))
        side = unit(side) if np.linalg.norm(side) > 1e-6 else A([1, 0, 0], float)
        sgn = 1 if i % 2 else -1
        r = .160 - .035 * t
        hairs.append(ball(tuple(pos + side * sgn * r * .35), (r * .95, r * .80, r * 1.35), mix(col_a, col_b, (i % 3) / 2), 8, 6, 2.4, T.frame(tuple(unit(tan + side * sgn * .55)), (0, -1, 0))))
        if i % 4 == 3 and i < nb - 1:
            bands.append(ball(tuple(pos), (r * 1.05, r * 1.0, .05), P["leather"], 8, 4, 2.2, T.frame(tuple(tan), (0, -1, 0))))
    tail = path[tie::2] if (len(path) - 1 - tie) % 2 == 0 else np.vstack([path[tie::2], path[-1]])
    belly = lambda k: (1 + .10 * np.sin(np.pi * np.clip(k / .45, 0, 1))) * (1 - np.clip(k, 0, 1) ** 1.5)  # noqa: E731
    hairs.append(sweep(tail, lambda k: .115 * belly(k) + .004, lambda k: .085 * belly(k) + .004, (0, -1, 0), mix(col_a, col_b, .5), 6, len(tail), 2.2))
    bands.append(ball(tuple(path[tie]), (.138, .128, .062), P["tie"], 8, 5, 2.2, fr(tie)))
    return from_rig("Head", hairs), from_rig("Head", bands)


# Hairline of the shared head: height over the neck joint (form units) by azimuth (0 = front, 180 = back): widow's peak, temples, sideburn, over the ear, down to the nape.
HAIRLINE_AZ = (0, 14, 34, 52, 66, 74, 80, 88, 100, 112, 126, 146, 180)
HAIRLINE_H = (.98, 1.14, 1.18, 1.08, .92, .56, .56, .94, .96, .62, .32, .18, .14)


class Scalp:
    """Points on the skin of the shared head (rays from its middle), used to seat the hair cap and the combed-back locks on it."""

    def __init__(self, hd):
        skull = hd.solid(SKIN_N, m=12, arc=5, flat=5, seg=5)          # the very mesh of face_shared
        self.bvh = BVHTree.FromPolygons([tuple(v) for v in skull.v], [list(q) for q in skull.f])
        self.z0, self.c = hd.z0, A([0, 0, hd.z0 + .565], float)

    def hit(self, d, off):
        d = unit(A(d, float))
        loc, n, _, _ = self.bvh.ray_cast(Vector(tuple(self.c)), Vector(tuple(d)))
        n = A(n[:], float)
        n = unit(n if n @ d > 0 else -n)
        n = unit(n + d)                                               # smoothed over the low-poly facets
        return A(loc[:], float) + n * off, n

    def at(self, az, h, off):
        """Point at azimuth az (degrees) and height h over the neck joint, off stud outside the skin."""
        a = math.radians(az)
        flat_ = A([math.sin(a), -math.cos(a), 0], float)
        lo, hi = -1.2, math.pi / 2
        for _ in range(24):
            m = (lo + hi) / 2
            z = self.hit(flat_ * math.cos(m) + (0, 0, math.sin(m)), 0)[0][2]
            lo, hi = (m, hi) if z - self.z0 < h else (lo, m)
        return self.hit(flat_ * math.cos(lo) + (0, 0, math.sin(lo)), off), lo

    def cap(self, col):
        """Closed hair cap from the hairline over the crown to the nape; its border lies on the skin."""
        half = [0, 7, 14, 24, 34, 43, 52, 59, 66, 70, 74, 80, 84, 88, 94, 100, 112, 126, 146, 163]
        azs = half + [180] + [-a for a in half[:0:-1]]
        rows = ((0.0, .015), (.06, .12), (.24, .17), (.50, .17), (.78, .15))        # full over the forehead: the hair has volume, not a thin rim
        v = []
        for az in azs:
            el0 = self.at(az, float(np.interp(abs(az), HAIRLINE_AZ, HAIRLINE_H)), 0)[1]
            a = math.radians(az)
            for t, off in rows:
                el = el0 + (math.pi / 2 - el0) * t
                v.append(self.hit((math.sin(a) * math.cos(el), -math.cos(a) * math.cos(el), math.sin(el)), off)[0])
        v.append(self.hit((0, 0, 1), .15)[0])
        n, m, top = len(azs), len(rows), len(v) - 1
        faces = []
        for j in range(n):
            k = (j + 1) % n
            faces += [[j * m + i, k * m + i, k * m + i + 1, j * m + i + 1] for i in range(m - 1)]
            faces.append([j * m + m - 1, k * m + m - 1, top])
        return T.Comp(np.array(v), faces, col).outward()

    def comb(self, beta, phi, off):
        """Point and normal on the comb line at lateral angle beta: phi runs from the forehead (0) over the crown (90) to the back of the head (180)."""
        b, p = math.radians(beta), math.radians(phi)
        return self.hit((math.sin(b), -math.cos(b) * math.cos(p), math.cos(b) * math.sin(p)), off)

    def hairline_phi(self, beta):
        for phi in range(0, 91, 2):
            q = self.comb(beta, phi, 0)[0] - self.c
            az = abs(math.degrees(math.atan2(q[0], -q[1])))
            if q[2] + self.c[2] - self.z0 >= np.interp(az, HAIRLINE_AZ, HAIRLINE_H):
                return phi
        return 90


def combed_hair(hd, an, rng):
    """Shared head: the cap, long locks combed back from the hairline over the crown into the mane, and locks sweeping over the ears down behind them."""
    sc = Scalp(hd)
    out = [sc.cap("#1b1a22")]
    for i, beta in enumerate(np.linspace(-52, 52, 7)):                  # broad flat ridges combed back; their roots are sunk in the cap, so no tips stand along the hairline
        xs = .62 * beta / 52
        ax = abs(xs) / .62
        j = rng.uniform(-.04, .04)
        p0 = sc.hairline_phi(beta)
        d = .012 * (i % 2)
        pts = [sc.comb(beta * .50, p0 + 7, .05), sc.comb(beta * .80, p0 + (100 - p0) * .28, .18 + .04 * (1 - ax) + d), sc.comb(beta * .84, 92, .18 + .03 * (1 - ax) + d), sc.comb(beta * .86, 132, .17 + d)]
        tail = [(xs * .99 + j, .92, hd.z0 + .10 - .20 * ax), (xs * .96, 1.00, hd.z0 - .62 - .25 * rng.uniform(0, 1)), (xs * .90, .98, hd.z0 - 1.16 - .30 * rng.uniform(0, 1))]
        tail = [an((x, y, z - HD.OLD_CHIN + HD.CHIN)) for x, y, z in tail]
        path = [p for p, _ in pts] + tail
        nrm = [n for _, n in pts] + [(0, 1, 0)] * len(tail)
        out.append(sweep(path, lambda k: .03 + .21 * np.minimum(1.0, k * 3.0) * (1 - .88 * np.clip((k - .55) / .45, 0, 1) ** 1.4), lambda k: .012 + .055 * np.minimum(1.0, k * 4), nrm,
                         mix("#1b1a22", "#55525f", (.08, .42, .22)[i % 3]), 4, 11, 2.2))
    for s in (-1, 1):
        for az0, h0, h1, h2, end, w in ((46, 1.14, 1.13, .80, (.74, .50, -.30), .19), (60, 1.04, 1.04, .46, (.80, .34, -.48), .18)):
            pts = [sc.at(s * az0, h0, .03)[0], sc.at(s * 84, h1, .17)[0], sc.at(s * 116, h2, .17)[0]]
            path = [p for p, _ in pts] + [(s * end[0], end[1], hd.z0 + end[2])]
            nrm = [n for _, n in pts] + [(s, .5, 0)]
            out.append(sweep(path, lambda k, w=w: .03 + w * np.minimum(1.0, k * 5) * (1 - .75 * k ** 3), lambda k: .02 + .04 * np.minimum(1.0, k * 4) * (1 - .5 * k), nrm,
                             mix("#1b1a22", "#4a4856", rng.uniform()), 4, 9, 2.2))
    return out


def hair(kit, f, opt, anchor=None, scalp=None):
    """Long black hair combed back as a broad mane to the upper back, a thick high ponytail falling close to the back of the head, two plaited braids on the chest.
    anchor (shared head only): maps every point modelled on the old head block (waypoints, ball centres) onto the shared head; the sizes and thicknesses stay.
    scalp (shared head only, its Form): replaces the two layers of old-block locks (which stood off like a hat brim and left the sides bare) by combed_hair."""
    z0 = f.z0
    an = anchor or (lambda p: p)
    ap = lambda pts: [tuple(an(q)) for q in pts]  # noqa: E731
    rng = np.random.default_rng(31)
    out, ties = [], []
    nrm = [(0, -.5, .9), (0, 0, 1), (0, .25, 1), (0, 1, .35), (0, 1, 0), (0, 1, 0), (0, 1, 0)]
    if scalp is not None:
        out += combed_hair(scalp, an, rng)
    layers = () if scalp is not None else ((0.0, 9, .24), (.07, 8, .22))
    for off, n, wid in layers:                                                                  # broad overlapping locks (the tips stay wide: a mane, not rods)
        for xs in np.linspace(-.62, .62, n):
            ax = abs(xs) / .62
            j = rng.uniform(-.04, .04)
            pth = [(xs * .88, -.62 - off * .3, z0 + 1.24 + .10 * ax + rng.uniform(-.07, .09)), (xs * .97, -.32, z0 + 1.58 + off * .7 - .14 * ax ** 2), (xs * 1.00, .26, z0 + 1.62 + off * .8 - .24 * ax),
                   (xs * 1.00 + j, .78 + off * .5, z0 + 1.08 - .10 * ax), (xs * .99 + j, .92 + off * .8, z0 + .25 - .20 * ax),
                   (xs * .96, 1.00 + off, z0 - .55 - .25 * rng.uniform(0, 1)), (xs * .90, .98 + off, z0 - 1.10 - .30 * rng.uniform(0, 1))]
            out.append(sweep(ap(pth), lambda k, w=wid: w * (1 - .30 * k ** 2) + .03, .06, nrm, mix("#1b1a22", "#4a4856", rng.uniform()), 4, 9, 2.2))
    out.append(ball(an((0, .32, z0 + 1.72)), (.34, .30, .28), "#1a1920", 10, 7, 2.4))             # topknot, the root of the ponytail
    for x in np.linspace(-.24, .24, 4):                                                         # ponytail: four thick overlapping strands, short rise, then falling close along the back of the head
        pth = [(x * .5, .34, z0 + 1.72), (x * .8, .56, z0 + 1.88), (x * 1.0, .90, z0 + 1.66), (x * 1.1, 1.14, z0 + 1.10), (x * 1.2, 1.24, z0 + .40 - (0 if scalp is None else .12 * abs(x) / .24)), (x * 1.1, 1.22, z0 - .30 - (0 if scalp is None else .5 * (abs(x) < .1) - .1 * (x > 0)))]
        out.append(sweep(ap(pth), lambda k: (.21 * (1 - .40 * k) + .03) * (1 if scalp is None else 1 - .88 * np.clip((k - .6) / .4, 0, 1)), lambda k: (.26 * (1 - .30 * k) + .04) * (1 if scalp is None else 1 - .80 * np.clip((k - .6) / .4, 0, 1)), [(0, 0, 1), (0, -.2, 1), (0, .8, .6), (0, 1, .1), (0, 1, 0), (0, 1, 0)], mix("#1b1a22", "#4a4856", rng.uniform()), 5, 14, 2.2))
    for s in (-1, 1):
        h, b = braid(f, s, "#17161b", "#34323d", anchor)
        CTX.setdefault("braids", []).extend((to_rig("Head", c.v), c.f) for c in h + b)     # the fur mantle keeps clear of them (open_fur)
        out += h
        ties += b
    ties.append(ball(an((0, .50, z0 + 1.88)), (.26, .24, .11), P["tie"], 8, 5, 2.4))              # red-brown ties around the ponytail root and below it
    ties.append(ball(an((0, 1.00, z0 + 1.58)), (.30, .28, .11), P["tie"], 8, 5, 2.4))
    kit.put("hairstyle", opt, "Head", "hair", out)
    kit.put("hairstyle", opt, "Head", "fixed", ties)
    R.HAIRS[opt] = ("#0d0c11", "#1d1c25", HAIR_TINT)                # tint_of reads it; in-process only


# ---------------------------------------------------------------- shared head (owner-approved common head, see the module docstring)
SHARED_LOWER, SHARED_UPPER = 1.07, .96   # our choice for the orc (recorded in the spec): wider jaw below the cheeks, slightly narrower crown; the human script uses the same mild pair
OLD_HALF_D = HD.OLD_HALF_DEPTH           # the squarer block the hair was modelled on (half width: R.FIT head.halfWidth)


def shared_form():
    """The shared head Form for the enemy rig, with the part proportion divided out (so the head keeps its shape on any rig)."""
    return HD.Form(R.Frame(CTX["base"]).z0, HD.proportion(CTX["base"], CTX["rig"]), lower=SHARED_LOWER, upper=SHARED_UPPER)


HAIR_HUG, HAIR_BACK = .12, .07            # see head_anchor
HAIR_LIFT = .45                          # standoff of hair above the crown, kept: this share of the old one (the shared crown is rounder, the old lift looked like a hat brim)


def head_anchor(hd):
    """Point of the old head block (hair waypoints, base coordinates) -> same place on the shared head: heights between old chin / crown and new chin / crown are mapped linearly, below the chin
    and above the crown shifted by the offset of that end; width and depth inside the old block follow the new block, outside it moves by the constant difference (stand-off stays)."""
    old_hw = R.FIT["head"]["halfWidth"]
    o_c, o_t, n_c, n_t = HD.OLD_CHIN, HD.OLD_CROWN, HD.CHIN, HD.CROWN
    new_d = hd.d / hd.scale[1]

    def one(v, old, new):
        a = abs(v)
        return float(np.sign(v) * (a * new / old if a <= old else a - (old - new)))

    def fn(p):
        x, y, z = (float(q) for q in p)
        h = z - hd.z0
        h2 = h + (n_c - o_c) if h <= o_c else n_c + (h - o_c) * (n_t - n_c) / (o_t - o_c) if h <= o_t else n_t + (h - o_t) * HAIR_LIFT
        new_w = hd.w * float(hd.widen(h2)) / hd.scale[0]
        t = min(max((h2 - .6) / .4, 0.0), 1.0)                     # above the ears the locks are drawn in a little (the ribbons are wide) and the hairline steps back: no hat brim
        y2 = one(y, OLD_HALF_D, new_d)
        return (one(x, old_hw, new_w) * (1 - HAIR_HUG * t), y2 + (HAIR_BACK * t if y2 < 0 else 0.0), hd.z0 + h2)
    return fn


def face_shared(kit, f, opt):
    """Shared head (rounder, no nose, flat features) with the orc's own: heavy frowning brows, black oval eyes with glint (robelior_head.eyes), a flat mouth line and two big triangular tusks.
    Skull = HD.Form(lower 1.07, upper .96); the colours of brows, tusks come from the tier palette."""
    hd = shared_form()
    eye = hd.eye
    skull = hd.solid(SKIN_N, m=12, arc=5, flat=5, seg=5)   # coarser than the human default (triangle budget)
    feat = HD.eyes(eye)
    for s in (-1, 1):
        q = A([(.060, .150), (.082, .262), (.250, .400), (.470, .470), (.505, .330), (.280, .215)])   # heavy brow: about twice as tall as the human one, inner end low (angry), outer end up
        q[:, 0] *= s
        feat.append(plate([[(x, eye + z) for x, z in (q if s > 0 else q[::-1])]], .062, .022, "#2a170f", 1))
    feat.append(HD.mouth(eye, [(-.255, -.405), (-.14, -.432), (0, -.440), (.14, -.432), (.255, -.405)]))
    for s in (-1, 1):                                                       # triangular tusks standing on the jaw at the mouth corners, tips up, a little outward
        tri = [(s * .115, eye - .455), (s * .330, eye - .455), (s * .305, eye - .175)]
        feat.append(plate([tri if s > 0 else tri[::-1]], .060, .020, P["bone"], 1))
    kit.put("face", opt, "Head", "skin", [skull, HD.neck(hd, SKIN_N)])
    kit.put("face", opt, "Head", "fixed", hd.on(feat))


def ears_shared(kit, f, opt):
    """Pointed orc ears on the shared head: the root sits inside the cheek at the ear height of that head (its own width at that height), the tip rises past the eye line."""
    hd = shared_form()
    out = []
    zr = hd.z0 + .50
    for s in (-1, 1):
        w = hd.w * float(hd.widen(zr - hd.z0))
        pts = [(s * (w - .10), .08, zr - .06), (s * (w + .12), .09, zr + .12), (s * (w + .34), .10, zr + .40)]
        g = sweep(pts, lambda k: .125 * (1 - k) ** .85 + .006, lambda k: .045 * (1 - k) ** .8 + .006, (0, 1, 0), SKIN_N, 8, 10, 2.2)
        g.v = g.v / hd.scale
        out.append(g)
    kit.put("ears", opt, "Head", "skin", out)


def hair_shared(kit, f, opt):
    hd = shared_form()
    hair(kit, f, opt, head_anchor(hd), hd)


# ---------------------------------------------------------------- outfit
THIN = dict(arc=2, flat=1, seg=1)        # strap rows: fewest rings
MID = dict(arc=3, flat=1, seg=2)         # gear bodies


def stud(p, n, r, col):
    """Cheap hex stud (their rivet has 56 triangles, this one 24)."""
    up = (0, 0, 1) if abs(unit(A(n, float))[2]) < .9 else (0, 1, 0)
    return ball(p, (r, r, r * .55), col, 6, 4, 2.0, T.frame(n, up))


def harness(kit, f, opt):
    """Leather X chest straps with a steel ring and plate at the crossing and a buckle."""
    w, b = f.w, f.torso
    out = []
    pos = lambda sg, v: (sg * (.62 - 1.20 * v), w + 1.38 - 1.00 * v)  # noqa: E731
    fb = lambda x, z: front_bump(f, x, z)  # noqa: E731
    for sg in (-1, 1):
        fn = lambda u, v, sg=sg: np.stack([pos(sg, v)[0] + (2 * u - 1) * .06, b.y(pos(sg, v)[0], pos(sg, v)[1]) - .045 - fb(pos(sg, v)[0], pos(sg, v)[1]), pos(sg, v)[1] + (2 * u - 1) * .06], -1)  # noqa: E731
        out.append(sheet(fn, .045, P["leather"], (0, -1, 0), .03, 2, 9, -.06))
        for v in (.10, .88):                                                # studs near both ends
            out.append(stud(fn(.5, v) + [0, -.05, 0], (0, -1, 0), .034, P["stud"]))
    cz = w + 1.38 - .50
    y = float(b.y(0, cz)) - front_bump(f, 0, cz)
    out.append(ball((0, y - .10, cz), (.17, .045, .17), P["metal_dark"], 10, 6, 2.4))              # plate over the crossing
    out.append(ring_xz((0, y - .14, cz), .15, .035, P["trim"], 14, 5))                               # steel ring on it
    out.append(ball((0, y - .17, cz), (.05, .03, .05), P["stud"], 6, 5, 2.2))
    sg, v = 1, .30                                                          # buckle on one strap
    bx, bz = pos(sg, v)
    ang = math.degrees(math.atan2(1.0, -sg * 1.2))
    q = rot2([(bx - .13, bz - .10), (bx + .13, bz - .10), (bx + .13, bz + .10), (bx - .13, bz + .10)], bx, bz, ang + 90)
    q2 = rot2([(bx - .07, bz - .05), (bx + .07, bz - .05), (bx + .07, bz + .05), (bx - .07, bz + .05)], bx, bz, ang + 90)
    out += H.on([plate([q, q2], .045, .015, P["trim"], 1)], lambda x, z: b.y(x, z) - .105 - front_bump(f, x, z))
    kit.put("outfit", opt, "UpperTorso", "fixed", out)


# The mantle opens where the braids run: a piece that hides them in one of these views (azimuth, elevation as in VIEWS; 36 is the left braid's three-quarter) is narrowed, shortened or moved.
FUR_VIEWS = ((0, 5), (-36, 8), (36, 8), (90, 5), (-90, 5))
FUR_HIDDEN_OK = 12                                      # braid points (of all views together) one strand may still hide
# (cost, back, outward, width, length); studs on the enemy rig. Narrowing is cheapest and moving back dearest (a strand pushed back leaves the shoulder bare).
FUR_FITS = sorted((2 * dy + dx + .6 * (1 - w) + .8 * (1 - ln), dy, dx, w, ln) for dy in (0, .1, .2, .3, .4, .5) for dx in (0, .1, .2, .3, .4) for w in (1, .75, .55) for ln in (1, .8, .6))


def open_fur(f, strands, base_ball):
    """Keep the built braids visible: a strand hiding them takes the cheapest FUR_FITS entry that frees them, the dark base ball is drawn back behind the braids. Only braid points count that
    chest, straps, braid and pauldrons do not hide anyway. Components that hide nothing keep their vertices; no random numbers are drawn and nothing is added."""
    braids = CTX["braids"]
    pts = np.vstack([v for v, _ in braids])

    def tree(parts):
        verts, polys = [], []
        for v, faces in parts:
            polys += [[len(verts) + i for i in q] for q in faces]
            verts += [tuple(q) for q in v]
        return BVHTree.FromPolygons(verts, polys)

    gear = [(to_rig("RightUpperArm", c.v), c.f) for c in mirror(big_pauldron(f))] + [(to_rig("LeftUpperArm", c.v), c.f) for c in small_pauldron(f)]
    blockers = (braid_obstacles(f), tree(braids), tree(gear))
    views = [Vector((math.sin(math.radians(az)) * math.cos(math.radians(el)), -math.cos(math.radians(az)) * math.cos(math.radians(el)), math.sin(math.radians(el)))) for az, el in FUR_VIEWS]
    rays = [(o, d) for d in views for o in (Vector(tuple(p)) + d * .02 for p in pts) if all(b.ray_cast(o, d)[0] is None for b in blockers)]
    k = part_k("UpperTorso")

    def hidden(v, faces):
        bvh = tree([(v, faces)])
        return sum(bvh.ray_cast(o, d)[0] is not None for o, d in rays)

    for c in strands:
        v = to_rig("UpperTorso", c.v)
        if hidden(v, c.f) <= FUR_HIDDEN_OK:
            continue
        rings = v[:20].reshape(5, 4, 3)                              # the strand sweep: five rings of four points from root to tip, then the two end points
        mid = rings.mean(1)
        centre = np.vstack([np.repeat(mid, 4, 0), mid[[0, -1]]])
        root, out = mid[0], 1.0 if v[:, 0].mean() > 0 else -1.0
        best = None
        for _, dy, dx, w, ln in FUR_FITS:
            new = root + (centre - root) * ln + (v - centre) * w + [out * dx, dy, 0]
            n = hidden(new, c.f)
            if best is None or n < best[0]:
                best = n, new
            if n <= FUR_HIDDEN_OK:
                break
        c.v = c.v + (best[1] - v) / k
    v = to_rig("UpperTorso", base_ball.v)
    side = np.abs(v[:, 0]) > np.abs(pts[:, 0]).min() - .15           # beside the neck, where the braids come down
    pull = side & (v[:, 1] < pts[:, 1].max() + .14)
    base_ball.v[pull, 1] += (pts[:, 1].max() + .14 - v[pull, 1]) / k[1]


def fur(kit, f, opt):
    """Large shaggy layered mantle: a collar framing the neck, rows rising over the shoulders and covering the upper back; darker weathered brown with light tips."""
    w = f.w
    rng = np.random.default_rng(1601)
    collar = lambda a, r: math.sin(a) < -.50 and abs(math.cos(a)) < .55  # noqa: E731
    comps = [ball((0, .20, w + 1.42), (1.12, .60, .36), P["fur_root"], 12, 8, 2.4)]                          # dark base under the strands, hides gaps
    comps += O.fur_rows((0, .08, w + 1.86), .94, .62, 2, 16, .18, .40, .30, rng, out=.70, down=1.0, skip=collar, dec=.04)
    back = lambda a, r: math.sin(a) < -.10  # noqa: E731
    comps += O.fur_rows((0, .16, w + 1.78), 1.20, .66, 3, 18, .22, .50, .34, rng, out=.75, down=1.0, skip=back, dec=.05)
    open_fur(f, comps[1:], comps[0])
    kit.put("outfit", opt, "UpperTorso", "fixed", regradient(comps, "#a5865a", "#f1e7ca", P["fur_root"], P["fur_tip"]))


def dome(c, rad, col, flat=.09, n=14, m=8):
    """Ellipsoid dome whose underside is flattened to a rim plane."""
    g = ball(c, rad, col, n, m, 2.3)
    g.v[:, 2] = np.maximum(g.v[:, 2], c[2] - flat)
    return g


def rim(c, rx, ry, z, w, h, col, m=18):
    t = np.radians(np.linspace(0, 360, m, endpoint=False))
    pts = np.stack([c[0] + rx * np.cos(t), c[1] + ry * np.sin(t), 0 * t + z], 1)
    return sweep(pts, w, h, (0, 0, 1), col, 4, m, 2.2, True)


def tilt(comps, px, pz, ang):
    """Rotate the plates about the y axis through (px, pz): the outer edge (+x, left-arm coordinates) turns down, so the plate follows the curve of the deltoid."""
    a = math.radians(ang)
    ca, sa = math.cos(a), math.sin(a)
    for c in comps:
        dx, dz = c.v[:, 0] - px, c.v[:, 2] - pz
        c.v[:, 0], c.v[:, 2] = px + dx * ca + dz * sa, pz - dx * sa + dz * ca
    return comps


def flat(comps):
    """Flat shading: every edge stays hard (faceted plates)."""
    for c in comps:
        c.sharp = 1
    return comps


def plate_cap(c, rad, cut, col, rim_col, studs=4, rim_w=.05, n=10, m=5):
    """Faceted shallow steel cap (flat shaded low-poly ellipsoid, underside cut off at c.z - cut) with a raised lighter rim on the cut and rivets on the rim."""
    q = math.sqrt(max(0.0, 1 - (cut / rad[2]) ** 2))
    zr = c[2] - cut
    out = [dome(c, rad, col, flat=cut, n=n, m=m), rim(c, rad[0] * q * 1.0, rad[1] * q * 1.0, zr + .03, rim_w, .045, rim_col, 12)]
    for a in np.radians(np.linspace(-150, -30, studs)):
        out.append(stud((c[0] + rad[0] * q * .98 * math.cos(a), rad[1] * q * .98 * math.sin(a), zr + .09), (math.cos(a), math.sin(a), .35), .03, P["stud"]))
    return flat(out)


def lame(xa, z, r, hh, col, span=100):
    """One steel lame: an open boxy band curved around the outer side of the upper arm (from front-inner round the outside to back-inner), lighter trim along the lower edge, three rivets."""
    ang = np.radians(np.linspace(-span, span, 9))
    pts = np.stack([xa + r[0] * np.cos(ang), r[1] * np.sin(ang), 0 * ang + z], 1)
    out = [sweep(pts, .055, hh, (0, 0, 1), col, 4, 9, 4.0), sweep(pts - [0, 0, hh * .92], .065, .022, (0, 0, 1), P["pauld_rim"], 4, 9, 3.0)]
    for a in np.radians((-55, 0, 55)):
        out.append(stud((xa + (r[0] + .05) * math.cos(a), (r[1] + .05) * math.sin(a), z + .02), (math.cos(a), math.sin(a), 0), .03, P["stud"]))
    return flat(out)


def big_pauldron(f):
    """Right pauldron (left-arm coordinates, the caller mirrors it): a wide shallow cap over the top of the shoulder and two lames stepping down the outer upper arm, each tilted a little more; three big spikes on the cap."""
    xa, sh = f.xa, f.sh
    top = (xa + .02, 0, sh - .02)
    out = plate_cap(top, PAULD["cap"], PAULD["cut"], P["pauld"], P["pauld_rim"], 5, .055)
    out += lame(xa, sh - .30, PAULD["l1"], .11, P["pauld2"]) + lame(xa, sh - .50, PAULD["l2"], .10, P["pauld"])
    for x, y, ln, rr in ((-.12, -.24, .46, .12), (.06, -.02, .66, .14), (-.04, .22, .46, .12)):
        zz = top[2] + PAULD["cap"][2] * math.sqrt(max(0, 1 - (x / PAULD["cap"][0]) ** 2 - (y / PAULD["cap"][1]) ** 2)) - .06
        out.append(O.spike((top[0] + x, y, zz), (.20, 0, 1), ln, rr, P["bone"]))
    return tilt(out, xa, sh - .12, 8)


def small_pauldron(f):
    """Left pauldron: one smaller smooth cap (no spikes) and a single short lame, near the width of the arm."""
    xa, sh = f.xa, f.sh
    out = plate_cap((xa + .02, 0, sh - .04), PAULD["small"], .08, P["pauld2"], P["pauld_rim"], 4, .045)
    out += lame(xa, sh - .32, PAULD["small_l"], .10, P["pauld"])
    return tilt(out, xa, sh - .12, 8)


def shoulders(kit, f, opt):
    """Asymmetric: the big layered spiked pauldron on the orc's right (viewer's left in front view), a smaller smooth one on the left."""
    kit.put("shoulders", opt, "LeftUpperArm", "fixed", small_pauldron(f))
    kit.put("shoulders", opt, "RightUpperArm", "fixed", mirror(big_pauldron(f)))


def shoulders_small(kit, f, opt):
    """Light raider: the one smaller smooth cap with its single lame on BOTH shoulders (no spikes, no big layered pauldron)."""
    kit.put("shoulders", opt, "LeftUpperArm", "fixed", small_pauldron(f))
    kit.put("shoulders", opt, "RightUpperArm", "fixed", mirror(small_pauldron(f)))


def belt(kit, f, opt):
    """Chunky double leather belt with a big octagonal steel plate and a large bone skull."""
    w = f.w
    bz = w - .12
    bl = Block([(bz - .22, 0, 0, .93, .70, .22), (bz + .22, 0, 0, .93, .70, .22)])
    out = [bl.solid(P["strap"], bevel=.04, m=2, **MID)]
    for z in (-.17, .17):
        out.append(bl.solid(P["leather_dark"], bz + z - .02, bz + z + .02, .014, .010, m=2, **THIN))
    for x in (-.70, -.54, .54, .70):
        for s in (-1, 1):
            out.append(stud((x, s * .715, bz), (0, s, 0), .04, P["stud"]))
    y = -.715
    plate_c = [plate([octagon(0, bz, .40)], .07, .026, P["trim"], 1), plate([octagon(0, bz, .32)], .085, .018, P["metal_dark"], 1)]
    for c in plate_c:
        c.v[:, 1] += y - .02
    sk = [ball((0, y - .15, bz + .04), (.19, .06, .17), P["bone"], 10, 6, 2.4), ball((0, y - .14, bz - .16), (.11, .06, .08), P["bone"], 8, 5, 2.4)]
    for s in (-1, 1):
        sk.append(ball((s * .08, y - .21, bz + .06), (.05, .025, .055), "#1d1512", 6, 5))
    sk.append(ball((0, y - .22, bz - .02), (.032, .025, .05), "#3a2e24", 6, 4))
    kit.put("belt", opt, "LowerTorso", "fixed", out + plate_c + sk)


def loincloth(kit, f, opt):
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
    kit.put("outfit", opt, "LowerTorso", "fixed", out)


def trousers(kit, f, opt):
    """Dark leather trousers with two straps and a big steel thigh plate with a bone spike on each outer leg (the shin is covered by the boot shaft)."""
    kit.put("legs", opt, "LowerTorso", "fixed", [f.pelvis.solid(P["trousers"], bevel=.10, top=.03, m=2, **THIN)])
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
    kit.lr("legs", opt, "UpperLeg", "fixed", up)
    kit.lr("legs", opt, "LowerLeg", "fixed", [f.lleg.solid(P["trousers"], f.an + .40, f.kn + .28, off=.03, bevel=.04, top=.10, m=2, **THIN)])


def bracers(kit, f, opt):
    """Chunky bracers of stacked leather straps with metal studs on both forearms, two small bone spikes on the outer side."""
    x, el, wr = f.xa, f.el, f.wr
    v = Block([(wr + .06, x, 0, .26, .27, .11), (wr + .50, x, 0, .29, .30, .11)])
    z0, z1 = wr + .06, wr + .46
    out = [v.solid(P["leather"], z0, z1, 0, .03, m=2, **MID)]
    bands = np.linspace(z0 + .02, z1 - .15, 3)
    for i, zb in enumerate(bands):
        out.append(v.solid(P["strap"] if i % 2 == 0 else P["leather_dark"], zb, zb + .13, .05, .04, m=2, **THIN))
    for zb in (bands[0], bands[2]):
        zz = zb + .065
        hx, hy = v.at(zz)[2] + .05, v.at(zz)[3] + .05
        for k in range(7):
            a = math.radians(-120 + k * 30)
            out.append(stud((x + hx * math.cos(a), hy * math.sin(a), zz), (math.cos(a), math.sin(a), 0), .034, P["stud"]))
    hx = v.at(z1 - .3)[2]
    for dz, ln in ((.0, .20),):
        out.append(O.spike((x + hx - .03, 0, z1 - .22 + dz), (1, 0, .35), ln, .06, P["bone"]))
    kit.lr("bracers", opt, "LowerArm", "fixed", out)


def boots(kit, f, opt):
    """Heavy dark boots: wide shaft with straps, steel bands at the top and the base, big steel toe cap; no spikes."""
    x, an, fx = f.xl, f.an, f.fx
    b = Block([(an - .10, x, .01, .32, .35, .14), (an + .22, x, .01, .34, .37, .15), (an + .50, x, .01, .36, .39, .16)])
    lower = [b.solid(P["boot"], bevel=.04, m=2, **MID), b.solid(P["strap"], an + .12, an + .24, .04, .04, m=2, **THIN),
             b.solid(P["metal_dark"], an + .36, an + .50, .05, .05, m=2, **THIN)]
    for dx in (-.30, 0, .30):
        lower.append(stud((x + dx, -.56, an + .30), (0, -1, 0), .035, P["stud"]))
    foot = [f.sole.solid(P["sole"], bevel=.03, m=2, **THIN), f.upper.solid(P["boot"], bevel=.02, top=.15, m=2, arc=4, flat=1, seg=2),
            Block([(.12, fx, -.66, .50, .26, .22), (.34, fx, -.63, .46, .22, .20)]).solid(P["steel"], bevel=.02, top=.17, m=2, arc=3, seg=2, flat=1)]
    kit.lr("footwear", opt, "LowerLeg", "fixed", lower)
    kit.lr("footwear", opt, "Foot", "fixed", foot)


def paint(kit, f, opt):
    """White war-paint slashes: three slanted strokes on the outer front of each upper arm, lying .02 stud on the muscle surface (thin flat decals, no tubes), below the pauldron."""
    x, el, sh = f.xa, f.el, f.sh
    lobes = arm_lobes(f)
    out = []
    zc0 = el + .28
    for k in range(3):
        zc = zc0 + .22 * k
        def fn(u, v, zc=zc, k=k):
            a = np.radians(-100 + 70 * v)
            z = zc + .16 * (1 - 2 * v) + (2 * u - 1) * .045
            c, s_ = np.cos(a), np.sin(a)
            r = (np.abs(c) ** 3.0 + np.abs(s_) ** 3.0) ** (-1 / 3.0)
            hx, hy = f.uarm.at(z)[2] + SKIN_OFF, f.uarm.at(z)[3] + SKIN_OFF
            p = np.stack([x + hx * r * c, hy * r * s_, z], -1)
            d, _ = lobe_bump(p.reshape(-1, 3), lobes)
            return p + np.stack([c, s_, 0 * c], -1) * (np.maximum(d.reshape(np.shape(z)), 0) * 1.0 + .012)[..., None]
        out.append(sheet(fn, .014, P["paint"], (.5, -.85, 0), .02, 3, 7, -.012))
    kit.lr("outfit", opt, "UpperArm", "fixed", out)


# ---------------------------------------------------------------- assembly
def shape_frame(f):
    """Own muscle silhouette rows (z, cx, cy, half width, half depth, radius) in base units; the part scales then turn the steps into real width differences.
    Upper arm: round deltoid cap, biceps/triceps belly, pinched elbow. Forearm: thick below the elbow, tapering to the wrist. Torso: broad chest slabs, narrow waist."""
    xa, sh, el, wr, w, kn, hp, xl = f.xa, f.sh, f.el, f.wr, f.w, f.kn, f.hp, f.xl
    L = sh - el
    f.uarm = Block([(el - .26, xa, 0, .24, .27, .14), (el + .05 * L, xa, 0, .26, .29, .14), (el + .40 * L, xa, 0, .36, .35, .15), (sh - .30, xa + .03, 0, .40, .39, .16),
                    (sh - .08, xa + .02, 0, .36, .35, .15), (sh + .04, xa, 0, .28, .28, .13)])
    f.larm = Block([(wr - .08, xa, 0, .20, .22, .11), (wr + .60, xa, 0, .25, .26, .12), (el - .30, xa, 0, .31, .31, .13), (el - .04, xa, 0, .34, .33, .14), (el + .24, xa, 0, .30, .30, .14)])
    f.torso = Block([(w - .10, 0, 0, .74, .48, .17), (w + .30, 0, 0, .80, .50, .18), (w + 1.00, 0, 0, 1.00, .56, .20), (w + 1.42, 0, 0, .96, .53, .20), (w + 1.66, 0, 0, .78, .45, .20)])
    f.uleg = Block([(kn - .24, xl, 0, .33, .36, .15), (kn + .30, xl, 0, .37, .40, .16), (hp + .16, xl, 0, .41, .43, .16)])
    f.lleg = Block([(f.an - .05, xl, 0, .30, .33, .14), (kn + .22, xl, 0, .33, .35, .15)])
    return f


def body_base(kit, f, opt):
    """Reused player-orc body (head skull comes with the face part) with own muscle meshes for torso and arms."""
    R.body(kit, f)
    kit.rows.pop(("body", "base", "LowerTorso", "fixed"))             # their dark shorts: hidden under the trousers, dropped for the triangle budget
    kit.rows.pop(("body", "base", "LeftUpperLeg", "fixed"))
    kit.rows.pop(("body", "base", "RightUpperLeg", "fixed"))
    muscles(kit, f)


def ears_orc(kit, f, opt):
    reuse(kit, O.orc_ears, f, {"orc_pointed": opt})


# Part id -> (builder, mesh option name). The ids are the ones of assets/characters/robelior-enemies.parts.json; the mesh option is the 2nd field of the mesh names.
BUILDERS = {
    "body.enemy_orc_base": (body_base, "base"),
    "face.enemy_orc_shared": (face_shared, "enemy_orc_shared"),
    "ears.enemy_orc_shared": (ears_shared, "enemy_orc_shared"),
    "hair.enemy_orc_topknot_braids_shared": (hair_shared, "enemy_orc_topknot_braids_shared"),
    "face.enemy_orc_angry": (face, "enemy_orc_angry"),
    "ears.enemy_orc_pointed": (ears_orc, "enemy_orc_pointed"),
    "hair.enemy_orc_topknot_braids": (hair, "enemy_orc_topknot_braids"),
    "torso.enemy_orc_harness": (harness, "enemy_orc_harness"),
    "cape.enemy_orc_fur": (fur, "enemy_orc_fur"),
    "shoulders.enemy_orc_pauldrons_asym": (shoulders, "enemy_orc_shoulders"),
    "shoulders.enemy_orc_caps_small": (shoulders_small, "enemy_orc_caps_small"),
    "belt.enemy_orc_skull": (belt, "enemy_orc_belt"),
    "accessory.enemy_orc_loincloth": (loincloth, "enemy_orc_loincloth"),
    "legs.enemy_orc_trousers": (trousers, "enemy_orc_trousers"),
    "bracers.enemy_orc_studded": (bracers, "enemy_orc_bracers"),
    "boots.enemy_orc_heavy": (boots, "enemy_orc_boots"),
    "skin.enemy_orc_warpaint": (paint, "enemy_orc_paint"),
}
SLOT_ORDER = ["body", "face", "ears", "hair", "torso", "cape", "shoulders", "belt", "accessory", "legs", "bracers", "boots", "skin"]   # build order = order of the original single build
MESH_SLOT = {"hair": "hairstyle", "torso": "outfit", "cape": "outfit", "accessory": "outfit", "skin": "outfit", "boots": "footwear"}   # part slot -> slot in the mesh names (existing wear slots)
HEAD_SLOTS = ("ears", "face", "hairstyle")


def load_json(rel):
    return json.loads((REPO / rel).read_text(encoding="utf-8"))


def load_kit_data():
    parts = {p["id"]: p for p in load_json(PARTS_REL)["parts"]}
    presets = {p["id"]: p for p in load_json(PRESETS_REL)["presets"]}
    return parts, presets


def resolve_preset(preset, parts):
    """Validate a preset against the parts file and return the ordered list of picked part ids. Fails (ValueError) on an unknown id, a slot mismatch, an excludes conflict,
    a part that does not fit the race, a part without builder, or a body that does not fill the mandatory slots."""
    picked = []
    for slot, v in preset["picks"].items():
        for pid in ([v] if isinstance(v, str) else v):
            if pid not in parts:
                raise ValueError(f"preset {preset['id']}: unknown part id {pid}")
            if parts[pid]["slot"] != slot:
                raise ValueError(f"preset {preset['id']}: {pid} is a {parts[pid]['slot']} part, not {slot}")
            if preset["race"] not in parts[pid]["fits"]:
                raise ValueError(f"preset {preset['id']}: {pid} does not fit {preset['race']}")
            if pid not in BUILDERS:
                raise ValueError(f"preset {preset['id']}: {pid} has no builder")
            if pid in picked:
                raise ValueError(f"preset {preset['id']}: {pid} picked twice")
            picked.append(pid)
    for pid in picked:
        for ex in parts[pid].get("excludes", []):
            if ex in picked:
                raise ValueError(f"preset {preset['id']}: {pid} excludes {ex}")
    for slot in ("body", "face", "ears", "hair"):
        if not any(parts[p]["slot"] == slot for p in picked):
            raise ValueError(f"preset {preset['id']}: no {slot} part")
    if preset["tier"] not in TIERS:
        raise ValueError(f"preset {preset['id']}: no palette for tier {preset['tier']}")
    return sorted(picked, key=lambda p: SLOT_ORDER.index(parts[p]["slot"]))


def build_kit(f, picked):
    shape_frame(f)
    kit = R.Kit()
    for pid in picked:
        fn, opt = BUILDERS[pid]
        fn(kit, f, opt)
    return kit


def player_orc_scales():
    sc = R.fit_scales("orc")
    for k, mult in O.SCALE_OVERRIDES.items():
        sc[k] = tuple(a * b for a, b in zip(sc[k], mult))
    return sc


def orc_scales():
    sc = player_orc_scales() if APPLY_SCALE_OVERRIDES else R.fit_scales("orc")
    for k, mult in ENEMY_SCALES.items():
        sc[k] = tuple(a * b for a, b in zip(sc[k], mult))
    return sc


def place_chains(rig):
    """Shift every arm chain and leg chain (part centres and joint pivots by the same amount) sideways so the centres stand at ARM_X / LEG_X studs after the uniform figure scale."""
    k0 = HEAD_TARGET * HUMAN_HEIGHT / float(rig.centre["Head"].z + rig.size("Head")[1] / 2)
    for side, sg in (("Left", 1), ("Right", -1)):
        for chain, x in ((("UpperArm", "LowerArm", "Hand"), ARM_X), (("UpperLeg", "LowerLeg", "Foot"), LEG_X)):
            dx = sg * x / k0 - float(rig.centre[side + chain[0]].x)
            for part in chain:
                for d in (rig.centre, rig.pivot):
                    d[side + part] = d[side + part] + type(d[side + part])((dx, 0, 0))


def build_meshes(preset_id=DEFAULT_PRESET):
    """Build one preset: returns (rig, meshes, preset). Palette = the preset's tier; fails before building on an invalid preset."""
    parts, presets = load_kit_data()
    if preset_id not in presets:
        raise SystemExit(f"unknown preset {preset_id}; known: {sorted(presets)}")
    preset = presets[preset_id]
    picked = resolve_preset(preset, parts)
    use_tier(preset["tier"])
    base, rig = R.base_rig(), R.Rig(orc_scales())
    place_chains(rig)
    CTX.update(base=base, rig=rig, braids=[])
    kit = build_kit(R.Frame(base), picked)
    meshes = X.bake_kit(kit, base, rig)
    rig.before = figure_extent(meshes)[1][2], rig.centre["Head"].z + rig.size("Head")[1] / 2
    rig.k = scale_figure(rig, meshes)
    rig.picked = picked
    check_part_meshes(preset, parts, picked, meshes)
    return rig, meshes, preset


def scale_figure(rig, meshes):
    """Scale the WHOLE finished figure (body and gear) uniformly about the origin (feet stay at z = 0) so that the top of the Head part is HEAD_TARGET x HUMAN_HEIGHT."""
    k = HEAD_TARGET * HUMAN_HEIGHT / float(rig.centre["Head"].z + rig.size("Head")[1] / 2)      # unrounded: the head-top ratio is exactly HEAD_TARGET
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


def check_part_meshes(preset, parts, picked, meshes):
    """The meshes built must be exactly the meshes the picked parts declare in the parts file."""
    want = {n for pid in picked for n in parts[pid]["meshes"]}
    if want != set(meshes):
        raise AssertionError(f"preset {preset['id']}: meshes differ from the parts file: missing {sorted(want - set(meshes))}, extra {sorted(set(meshes) - want)}")


def check(rig, meshes, preset):
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    cap = min(preset.get("maxTriangles", MAX_TOTAL_TRIANGLES), MAX_TOTAL_TRIANGLES)
    over = {n: t for n, t in tri.items() if t > MAX_MESH_TRIANGLES}
    assert not over, f"meshes over {MAX_MESH_TRIANGLES} triangles: {over}"
    assert sum(tri.values()) <= cap, f"preset {preset['id']}: {sum(tri.values())} triangles over {cap}"
    assert max(map(len, meshes)) <= 63, "mesh name too long"
    covered = {m["key"][2] for m in meshes.values()}
    assert covered == set(PARTS) and len(PARTS) == 15, f"R15 parts missing: {sorted(set(PARTS) - covered)}"
    lo, hi = figure_extent(meshes)
    feet = min(m["v"][:, 2].min() for m in meshes.values() if m["key"][2].endswith("Foot"))
    assert abs(float(lo[2])) < 1e-3 and abs(float(feet)) < 1e-3, f"feet are not at z = 0 (lowest {lo[2]:.4f}, feet {feet:.4f})"


def check_height(rig, meshes):
    ratio = height_info(rig, meshes)["ratioHeadTop"]
    assert HEIGHT_RATIO[0] <= ratio <= HEIGHT_RATIO[1], f"head top / {HUMAN_HEIGHT} = {ratio:.3f} outside {HEIGHT_RATIO}"


def width_comparison(rig):
    """Enemy part scales (after the uniform figure scale, absolute studs) against the unscaled player-orc scales: ratio > 1 = enemy is broader/thicker."""
    pl = player_orc_scales()
    out = {}
    for name, part, axis in (("shoulderWidth", "UpperTorso", 0), ("chestDepth", "UpperTorso", 2), ("upperArmThickness", "UpperArm", 0), ("upperArmDepth", "UpperArm", 2),
                             ("forearmThickness", "LowerArm", 0), ("fistWidth", "Hand", 0), ("thighWidth", "UpperLeg", 0), ("shinWidth", "LowerLeg", 0), ("bootWidth", "Foot", 0), ("headWidth", "Head", 0)):
        e, p = float(rig.s[part if part in PARTS else "Left" + part][axis]), float(pl[part][axis])
        out[name] = {"part": part, "enemyStuds": round(e, 4), "playerOrcStuds": round(p, 4), "ratio": round(e / p, 4)}
    return out


# The NEW player-orc draft of another session (commit 46988e52, tools/gen/characters/robelior_orc.py, read only, NOT our pin): its ORC_SCALES is an ABSOLUTE table fed to R.Rig, HEAD_DROP shifts the head joint.
NEW_PLAYER_DRAFT = {"commit": "46988e52",
                    "ORC_SCALES": {"Head": (1.21, 1.18, 1.20), "UpperTorso": (1.30, 1.06, 1.50), "LowerTorso": (1.50, 1.50, 1.50), "UpperArm": (1.39, 1.10, 1.39), "LowerArm": (1.45, 1.05, 1.45),
                                   "Hand": (1.25, 2.40, 1.22), "UpperLeg": (1.42, 1.20, 1.50), "LowerLeg": (1.42, 1.10, 1.50), "Foot": (1.50, 1.90, 2.10)},
                    "HEAD_DROP": 0.0}


# ESTIMATES read off the design sheet (hero view and front turnaround, enlarged crops, measured in pixels): every value divided by H = ground to shoulder line (top of the deltoid), H = 565 px in the front view.
# Pixel measuring of a painted picture is good to about +-10 percent; the numbers are estimates, not measurements of a drawing with dimensions.
SHEET_RATIOS = {"upperArmWidth": .248, "forearmBracerWidth": .265, "fistWidth": .239, "thighWidth": .204, "bootWidth": .212, "chestWidth": .54, "waistWidth": .46,
                "shoulderSpanBody": 1.03, "armLength": .646, "headWidth": .265}


def sheet_ratios(rig, meshes):
    """Model measures in the same units as SHEET_RATIOS (final geometry / H, H = top of the left upper arm skin above the feet)."""
    def ext(slot, part, kind, axis):
        v = np.vstack([m["v"] for m in meshes.values() if m["key"][0] == slot and m["key"][2] == part and m["key"][3] == kind])
        return float(v[:, axis].min()), float(v[:, axis].max())
    w = lambda *a: ext(*a, 0)[1] - ext(*a, 0)[0]  # noqa: E731
    H = ext("body", "LeftUpperArm", "skin", 2)[1]
    lo = min(ext("body", "RightUpperArm", "skin", 0)[0], ext("body", "LeftUpperArm", "skin", 0)[0])
    hi = max(ext("body", "RightUpperArm", "skin", 0)[1], ext("body", "LeftUpperArm", "skin", 0)[1])
    bracer = next(m for m in meshes.values() if m["key"][0] == "bracers" and m["key"][2] == "LeftLowerArm")["v"]
    belt = next(m for m in meshes.values() if m["key"][0] == "legs" and m["key"][2] == "LowerTorso")["v"]
    out = {"upperArmWidth": w("body", "LeftUpperArm", "skin"), "forearmBracerWidth": float(bracer[:, 0].max() - bracer[:, 0].min()) - .12, "fistWidth": w("body", "LeftHand", "skin"),
           "thighWidth": w("body", "LeftUpperLeg", "skin"), "bootWidth": w("footwear", "LeftLowerLeg", "fixed"), "chestWidth": w("body", "UpperTorso", "skin"),
           "waistWidth": float(belt[:, 0].max() - belt[:, 0].min()), "shoulderSpanBody": hi - lo, "armLength": H - ext("body", "LeftHand", "skin", 2)[0],
           "headWidth": w("face", "Head", "skin")}
    return {"unit": "ratio to H", "HStuds": round(H, 3), "estimateSource": "design sheet, hero + front turnaround crops, pixel measurement (estimates, about +-10 percent)",
            "sheet": SHEET_RATIOS, "model": {k: round(v / H, 3) for k, v in out.items()}}




def extra_ratios(rig, meshes):
    """Further measures (ratio to H = top of the left upper arm skin, gear included for the pauldrons): bare forearm skin, pauldron widths, hip height share, fist bottom against the hip."""
    def verts(slot, part, kind):
        return np.vstack([m["v"] for m in meshes.values() if m["key"][0] == slot and m["key"][2] == part and m["key"][3] == kind])
    H = float(verts("body", "LeftUpperArm", "skin")[:, 2].max())
    wd = lambda v: float(v[:, 0].max() - v[:, 0].min())  # noqa: E731
    hd = float(rig.centre["Head"].z + rig.size("Head")[1] / 2)
    hip = float(rig.centre["LowerTorso"].z - rig.size("LowerTorso")[1] / 2)   # crotch = bottom of the LowerTorso part
    ua, pl, pr = wd(verts("body", "LeftUpperArm", "skin")), wd(verts("shoulders", "LeftUpperArm", "fixed")), wd(verts("shoulders", "RightUpperArm", "fixed"))
    return {"forearmSkinWidth": round(wd(verts("body", "LeftLowerArm", "skin")) / H, 3), "pauldronLeftWidth": round(pl / H, 3), "pauldronRightWidth": round(pr / H, 3),
            "pauldronLeftOverUpperArm": round(pl / ua, 3), "pauldronRightOverUpperArm": round(pr / ua, 3), "legsShareOfHeadTop": round(hip / hd, 3), "legsShareOfFigure": round(hip / float(max(m["v"][:, 2].max() for m in meshes.values())), 3),
            "fistBottomOverHip": round(float(verts("body", "LeftHand", "skin")[:, 2].min()) / hip, 3)}


def draft_comparison(rig):
    """Enemy (after the uniform figure scale, absolute studs) against the new player-orc draft built on the same pinned rig code (R.Rig(ORC_SCALES), no further scaling): ratio > 1 = enemy is bigger."""
    d = R.Rig(dict(NEW_PLAYER_DRAFT["ORC_SCALES"]))
    drop = NEW_PLAYER_DRAFT["HEAD_DROP"]
    top = lambda r, dr: float(r.centre["Head"].z + r.size("Head")[1] / 2) - dr  # noqa: E731
    out = {"source": f"git show {NEW_PLAYER_DRAFT['commit']}:tools/gen/characters/robelior_orc.py (read only); ORC_SCALES copied here as a constant, HEAD_DROP {drop}", "rows": {}}
    for name, part, axis in (("shoulderWidth", "UpperTorso", 0), ("chestDepth", "UpperTorso", 2), ("upperArmThickness", "UpperArm", 0), ("upperArmDepth", "UpperArm", 2),
                             ("forearmThickness", "LowerArm", 0), ("fistWidth", "Hand", 0), ("thighWidth", "UpperLeg", 0), ("bootWidth", "Foot", 0), ("headWidth", "Head", 0)):
        key = part if part in PARTS else "Left" + part
        e, p = float(rig.s[key][axis]), float(d.s[key][axis])
        out["rows"][name] = {"enemyStuds": round(e, 4), "newPlayerOrcStuds": round(p, 4), "ratio": round(e / p, 4)}
    et, pt = top(rig, 0.0), top(d, drop)
    out["rows"]["headTop"] = {"enemyStuds": round(et, 4), "newPlayerOrcStuds": round(pt, 4), "ratio": round(et / pt, 4)}
    r = [v["ratio"] for v in out["rows"].values()]
    out["note"] = (f"like for like: both rigs are R.Rig(absolute part scales) of the pinned code, values are part scales (studs of the unit part); the enemy is compared with the new player-orc draft: min ratio {min(r):.2f} "
                   f"(shoulders {out['rows']['shoulderWidth']['ratio']}, upper arm {out['rows']['upperArmThickness']['ratio']}, head top {out['rows']['headTop']['ratio']}); head width ratio {out['rows']['headWidth']['ratio']}. Arms and legs are deliberately NOT broader than the draft: the design sheet wins (see sheetRatios), only the shoulder/chest and the head top must stay larger.")
    return out


def height_info(rig, meshes):
    head_top = float(rig.centre["Head"].z + rig.size("Head")[1] / 2)
    top = float(figure_extent(meshes)[1][2])
    return {"headTopStuds": round(head_top, 3), "figureTopStuds": round(top, 3), "ratioHeadTop": round(head_top / HUMAN_HEIGHT, 3), "ratioFigure": round(top / HUMAN_HEIGHT, 3),
            "exactHeadTop": head_top, "exactRatio": head_top / HUMAN_HEIGHT, "scaleFactor": rig.k, "figureTopBeforeScale": round(float(rig.before[0]), 3), "headTopBeforeScale": round(float(rig.before[1]), 3)}


# ---------------------------------------------------------------- pictures
def figure_names(meshes):
    head = sorted(n for n, m in meshes.items() if m["key"][0] in HEAD_SLOTS)
    body = sorted(n for n, m in meshes.items() if m["key"][0] == "body")
    return body + sorted(n for n, m in meshes.items() if m["key"][0] not in ("body",) + HEAD_SLOTS) + head


def shot_wide(F, cam, tt, path, az, el, res, rig):
    """Same camera distance, target and lens in every view (same scale); the frame is wider than the shared helper's .84 so the broad arms are never cropped."""
    height = (rig.centre["Head"].z + rig.size("Head")[1] / 2 + .6) * X.STUD
    lb.shot(cam, tt, path, (0, 0, height * .50), height * 3.05, az, el, 85, (int(res * 1.12), res))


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
        shot_wide(F, cam, tt, out / f"{label}.png", az, el, res, rig)
        X.clear(F)
    for label, az in (("face-front", 0), ("face-34", -32)):
        if "all" not in views and label not in views:
            continue
        sel = sorted(n for n, m in meshes.items() if m["key"][0] == "body" or m["key"][0] in HEAD_SLOTS)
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

    def fit(a):
        """Crop to the figure (pixels clearly unlike the border colour) so sheet and render are compared at EQUAL figure height (ground to hair tip)."""
        bg = np.median(np.concatenate([a[:6].reshape(-1, 3), a[-6:].reshape(-1, 3), a[:, :6].reshape(-1, 3), a[:, -6:].reshape(-1, 3)]), 0)
        m = np.abs(a - bg).max(2) > .16
        ys, xs = np.where(m)
        pad = 6
        return a[max(ys.min() - pad, 0):ys.max() + pad, max(xs.min() - pad, 0):xs.max() + pad]
    for group in (top, mine):
        parts = []
        for a in map(fit, group):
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


def write_spec(rig, meshes, preset, summaries, path):
    rob = lambda p: [round(-p.x, 4), round(p.z, 4), round(p.y, 4)]  # noqa: E731
    skel = [m for m in meshes.values() if m["key"][0] == "body"]
    allv = np.vstack([m["v"] for m in skel])
    ext = [round(float(q), 3) for q in (allv.max(0) - allv.min(0))[[0, 2, 1]]]
    hi = height_info(rig, meshes)
    lo_, hi_ = figure_extent(meshes)
    tri = {n: len(m["f"]) for n, m in meshes.items()}
    spec = {
        "id": ID, "category": "character-body", "race": "Orc",
        "description": "Enemy Orc warrior, base rarity, after the owner's design sheet 'Ork-Krieger (R15)' variant a: R15 body at 1.33 x human size (whole figure scaled uniformly), broader and heavier than the player orc, darker warm olive skin, the owner-approved shared head of all races "
                       "(rounder, no nose, flat features, black oval eyes with glint) with heavy brows and two big triangular tusks, pointed ears, black hair combed back from a widow's peak over a closed cap (crown, temples and nape covered) with locks swept over the ears, a long mane, a high topknot/ponytail and two braids in front (plaited to a red tie at collar height, below it a long smooth strand tapering to a point on the lower chest), asymmetric pauldrons (flat-shaded faceted steel plates with a lighter rim and rivets: on the right a wide shallow cap with three big cream spikes and two lames stepping down the outer upper arm, on the left a smaller smooth cap with one lame; widths about 1.2 x the upper arm), "
                       "large shaggy fur mantle, leather X chest straps with a steel ring, chunky belt with a big skull plate, long torn red loincloth, studded stacked-strap bracers at the wrists, heavy boots, white war-paint slashes flat on the skin. Chest open between the X straps, bare upper arms. "
                       "15 rigid R15 body parts (torso and arm skin are own muscle meshes with deltoid caps, biceps/triceps bellies, pinched elbows, tapering forearms, pectorals, abdominal blocks and trapezius, narrow waist; hands, legs, feet and head from the player-orc body; the pauldrons wrap over the deltoids) plus separate gear meshes per part; hands empty. Toy / low-poly style of the Robelior orc.",
        "status": "built in Blender, rendered and compared with the design sheet; uploaded 2026-12-29, not inserted or tested in Studio; not walk-tested, no animation test",
        "source": BLEND_REL,
        "generator": "tools/gen/characters/enemy_orc_warrior.py (reuses the player-orc generator of commit " + DEPS_COMMIT + ")",
        "provenance": "procedural, own work: generated by the script above on top of the pinned player-orc generator; the owner's design sheet was looked at for proportions, colours and gear only. "
                      "Nothing was traced, projected or copied from it, and the sheet is not part of the repository.",
        "license": "project licence (see LICENSE); no third-party content",
        "base": {
            "status": "PROVISIONAL",
            "sourceCommit": DEPS_COMMIT, "sourceBranch": "feat/robelior-characters",
            "reused": ["body head, hands, legs, feet and LowerTorso skin (robelior_human.body) with their part scale overrides; its UpperTorso and arm skin is replaced by own muscle meshes", "(ears: own ears fitted to the shared head; the old reuse of robelior_orc.orc_ears is kept only for the old ears part)", "fur strand, spike helpers (robelior_orc.fur_rows, spike)",
                       "Skull, Frame, Kit, place (robelior_human)", "bake_kit, dress, shot_figure (export_robelior_kit)"],
            "newlyBuilt": ["muscle skin meshes for UpperTorso, UpperArm, LowerArm (lobe displacement on the rounded block, vertex-colour grooves/highs)", "face option enemy_orc_shared (shared head Form + eyes from robelior_head, own heavy brows, mouth and triangular tusks); the old face enemy_orc_angry stays selectable but is not in the .blend", "hair cap seated on the shared head with combed-back locks, side locks, mane, topknot/ponytail and two front braids (plait lobes and leather bands above a red tie, one smooth pointed strand below)", "chest harness", "fur mantle and collar",
                           "asymmetric domed pauldrons", "belt with skull plate", "loincloth", "trousers with thigh plates", "bracers", "boots", "war paint", "uniform figure scale"],
            "scaleOverrides": {"applied": APPLY_SCALE_OVERRIDES, "table": {k: list(v) for k, v in O.SCALE_OVERRIDES.items()}, "note": "shared player-orc overrides; the enemy table below is applied on top, then one uniform scale of the whole figure (see heightRatio.scaleFactor)"},
            "enemyScales": {"table": {k: list(v) for k, v in ENEMY_SCALES.items()}, "note": "enemy-only multipliers (w, h, d) on top of the shared orc scales, fitted to the design sheet ratios (sheetRatios), no blanket width factor: chest and shoulders broad, arms and legs clearly narrower than the first version and longer, fists big, head relatively larger; ARM_X / LEG_X place the limb chains (owner feedback 2026-12-27)"},
            "fitFile": "assets/characters/robelior-fit.json (orc multiplesOfHuman, PROVISIONAL there)",
            "blobHashes": dict(sorted(EXPECTED_BLOBS.items())),
        },
        "sharedHead": {
            "status": "PROVISIONAL",
            "note": "Head provisional: brows and tusks may change upstream; the races session uses the shared head only for the human so far. The orc settings lower 1.07 / upper .96 are our own choice (jaw 7 percent wider than the cheeks, crown 4 percent narrower).",
            "sourceCommit": HEAD_COMMIT, "root": f"builds/robelior-deps/{HEAD_COMMIT}-head (only robelior_head.py and robelior-fit.json; toy_lib and lowpoly_body are identical in both commits)",
            "howto": HEAD_HOWTO, "blobHashes": dict(sorted(HEAD_BLOBS.items())),
            "import": "robelior_head reads head.form from lowpoly_body.REPO / assets/characters/robelior-fit.json at import: REPO is redirected for that one import and restored; R.FIT and the fit scales are asserted unchanged, so the body is identical to the aceea9a9 build",
            "form": {"lower": SHARED_LOWER, "upper": SHARED_UPPER, "fromFit": HD.FORM},
            "headSize": {"widthStuds": head_size(rig, meshes)["width"], "heightStuds": head_size(rig, meshes)["height"], "oldBlockWidthStuds": OLD_HEAD_WIDTH, "oldBlockHeightStuds": head_size(rig, meshes)["oldHeight"],
                         "note": "Form divides the Head part's width and depth out, so ENEMY_SCALES Head x/z no longer widen the head: its width follows the height scale. Measured on the skull skin without neck: not smaller than the old block (see numbers)."},
            "hair": "cap and combed-back locks are seated on the shared skull by rays (Scalp); mane tails, ponytail and braid head waypoints are re-anchored on the new crown, chin and width by head_anchor (no carry()); the front braids lie close on the finished chest skin and straps, inside the front opening of the fur collar (braid_shared, drape); the old hair part is unchanged",
            "parts": ["face.enemy_orc_shared", "hair.enemy_orc_topknot_braids_shared", "ears.enemy_orc_shared"],
        },
        "tierPalette": {"tier": preset["tier"], "tiers": {k: v for k, v in TIERS.items()}},
        "partsFile": PARTS_REL, "presetsFile": PRESETS_REL, "preset": preset["id"],
        "presets": summaries,
        "referenceRig": "assets/specs/r15-reference-rig.json (joint pivots = its *RigAttachment positions multiplied by partScales)",
        "units": {"blender": "metre", "studM": X.STUD, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z)"},
        "forwardAxisBlender": "-Y",
        "meshOrigin": "R15 part centre (rest pose) of the part the mesh belongs to; the objects sit under ROOT at the part centres",
        "colouring": "per-corner vertex colours (sRGB numbers, attribute EldoriaBake; 'Color' holds the linear render colour); skin meshes store ratios to the neutral tint and are rendered with the orc green "
                     f"{list(ORC_SKIN)}, hair meshes ratios to {HAIR_TINT}, fixed meshes keep their colour; soft occlusion baked in",
        "heightStuds": hi["headTopStuds"], "figureHeightStuds": hi["figureTopStuds"], "humanHeightStuds": HUMAN_HEIGHT,
        "heightRatio": {"headTop": hi["ratioHeadTop"], "figure": hi["ratioFigure"], "required": list(HEIGHT_RATIO), "scaleFactor": hi["scaleFactor"], "headTopBeforeScale": hi["headTopBeforeScale"], "figureTopBeforeScale": hi["figureTopBeforeScale"],
                        "headTopExact": hi["exactHeadTop"], "ratioHeadTopExact": hi["exactRatio"],
                        "note": "owner: enemies are R15 bodies at another size, bigger than the players. The whole finished figure (body and gear) is scaled uniformly by scaleFactor, feet at z = 0, so that headTop = 1.33 x 5.327 (asserted within required); figure = highest vertex of any mesh incl. hair, ponytail and spikes at rest (informational)"},
        "restExtentStuds": ext, "figureExtentStuds": [round(float(q), 3) for q in (hi_ - lo_)[[0, 2, 1]]],
        "triangleBudget": {"maxPerMesh": MAX_MESH_TRIANGLES, "maxTotal": MAX_TOTAL_TRIANGLES, "raisedFrom": 40000, "reason": "denser hair, fur and layered gear on a 16336-triangle player-orc body base (before the own muscle meshes); LOD is a later slice", "sheetTarget": SHEET_TARGET},
        "maxTrianglesPerMesh": MAX_MESH_TRIANGLES, "maxTriangles": MAX_TOTAL_TRIANGLES, "triangles": sum(tri.values()), "meshCount": len(meshes),
        "partScales": {p: [round(x, 6) for x in rig.s[p]] for p in PARTS}, "partScalesNote": "enemy has its own proportions by owner decision 2026-12-27 (shared orc scales x enemyScales, x the uniform scaleFactor); the player orc is untouched",
        "widthVsPlayerOrc": width_comparison(rig),
        "sheetRatios": sheet_ratios(rig, meshes),
        "gearRatios": extra_ratios(rig, meshes),
        "widthVsNewPlayerOrcDraft": draft_comparison(rig),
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


OLD_HEAD_WIDTH = 1.554   # skull of the old face (enemy_orc_angry) in final studs, measured once with the same part scales before the shared head (vertex extent of its skin mesh)


def head_size(rig, meshes):
    """Final studs: width = vertex extent of the shared skull skin, height = (crown - chin) of the form times the Head height scale; the old block is HD.OLD_CROWN - HD.OLD_CHIN tall."""
    v = meshes["face__enemy_orc_shared__Head__skin"]["v"]
    k = rig.s["Head"][1] / CTX["base"].s["Head"][1]
    return {"width": round(float(v[:, 0].max() - v[:, 0].min()), 3), "height": round((HD.CROWN - HD.CHIN) * k, 3), "oldHeight": round((HD.OLD_CROWN - HD.OLD_CHIN) * k, 3)}


def summarise(preset_id):
    """Build one preset (no files written) and return its summary row for the spec."""
    rig, meshes, preset = build_meshes(preset_id)
    check(rig, meshes, preset)
    check_height(rig, meshes)
    tri = sum(len(m["f"]) for m in meshes.values())
    return {"id": preset["id"], "role": preset["role"], "tier": preset["tier"], "triangles": tri, "meshCount": len(meshes), "maxTriangles": preset.get("maxTriangles", MAX_TOTAL_TRIANGLES), "parts": rig.picked}


def main():
    ap = argparse.ArgumentParser(prog="enemy_orc_warrior.py")
    ap.add_argument("--deps")
    ap.add_argument("--render")
    ap.add_argument("--views", default="all")
    ap.add_argument("--res", type=int, default=800)
    ap.add_argument("--samples", type=int, default=40)
    ap.add_argument("--stats", action="store_true")
    ap.add_argument("--save", action="store_true", help="write the .blend and the spec of the default preset (orc_warrior_common only)")
    ap.add_argument("--save-spec", action="store_true", help="write only the spec of the default preset, incl. the triangle table of all presets (the .blend is not touched)")
    ap.add_argument("--list", action="store_true", help="validate and build every preset, print triangles")
    ap.add_argument("--preset", default=DEFAULT_PRESET)
    ap.add_argument("--compare")
    ap.add_argument("--hero", action="store_true")
    a = ap.parse_args(ARGV)
    if a.compare:
        compare(a.compare, Path(a.render).resolve(), a.hero)
        return
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if a.list:
        for pid in load_kit_data()[1]:
            row = summarise(pid)
            print(f"PRESET {row['id']}: {row['triangles']} triangles in {row['meshCount']} meshes (cap {row['maxTriangles']}), tier {row['tier']}")
        return
    summaries = [summarise(pid) for pid in load_kit_data()[1]] if (a.save or a.save_spec) else []
    rig, meshes, preset = build_meshes(a.preset)
    tri = sum(len(m["f"]) for m in meshes.values())
    worst = max(meshes, key=lambda n: len(meshes[n]["f"]))
    hi = height_info(rig, meshes)
    print(f"ENEMY ORC {preset['id']}: {len(meshes)} meshes, {tri} triangles, max {len(meshes[worst]['f'])} ({worst}); height {hi}")
    print("RATIOS", json.dumps(sheet_ratios(rig, meshes)["model"]), json.dumps(extra_ratios(rig, meshes)))
    if a.stats:
        for n in sorted(meshes):
            print(f"  {n}: {len(meshes[n]['f'])}")
    check(rig, meshes, preset)
    check_height(rig, meshes)
    if a.save or a.save_spec:
        assert preset["id"] == DEFAULT_PRESET, "the .blend and the spec describe the default preset only"
        if a.save:
            save_blend(rig, meshes, REPO / BLEND_REL)
        write_spec(rig, meshes, preset, summaries, REPO / SPEC_REL)
        print(f"SAVED {BLEND_REL if a.save else '(blend untouched)'} and {SPEC_REL}")
    if a.render:
        render(rig, meshes, Path(a.render).resolve(), a.views.split(","), a.res, a.samples)


if __name__ == "__main__":
    main()
