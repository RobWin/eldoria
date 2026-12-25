"""Roe deer doe (German "Reh", Eldoria Greenvale wildlife): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/roedeer.py -- \
    [--out assets/source/creatures-roedeer-v1.blend] [--spec assets/specs/creatures-roedeer-v1.json] \
    [--render assets/previews/creatures-roedeer-v1] [--report FILE] [--threads N]

GLB: `node tools/assets.mjs prepare creatures-roedeer-v1`. FBX with vertex colours for the Studio import
(git-ignored, root name `RoeDeer`): blender --background --factory-startup --disable-autoexec
assets/source/creatures-roedeer-v1.blend --python tools/gen/export_vertex_colors.py -- \
assets/export/handoff/roedeer-color RoeDeer. Roblox reading of FBX vertex colours is unverified.

Same conventions as deer.py (same 12 parts, same joint layout, same QA pipeline). The doe has no antlers. Torso,
tail and legs are the stag's parts uniformly scaled by 0.62 (withers about 2.7 studs) with the warm orange-brown
roe palette; the head is its own build: slimmer neck, short dark muzzle with a black nose pad and a pale chin,
bigger eyes and big ears with dark rims. A buck with small antlers is not built yet. The generator refuses to
overwrite an existing .blend or spec. Deterministic, no randomness.
"""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import deer as D  # noqa: E402
import wildlife_common as wc  # noqa: E402
from mathutils import Vector  # noqa: E402

cr, cc, V = wc.cr, wc.cc, wc.V
K = 0.62  # uniform scale from the stag

cc.PALETTE.update({
    "Roe_Coat": ((180, 106, 58), 0.0, 0.9),
    "Roe_CoatDark": ((126, 76, 46), 0.0, 0.9),  # back line, nape, muzzle
    "Roe_Belly": ((234, 216, 188), 0.0, 0.9),  # belly, chin, inner ear, pasterns
    "Roe_White": ((246, 242, 232), 0.0, 0.9),  # rump patch and tail
    "Roe_Black": ((32, 26, 24), 0.0, 0.5),  # hooves, nose pad, eyes
})
COAT, DARK, BELLY, WHITE, BLACK = "Roe_Coat", "Roe_CoatDark", "Roe_Belly", "Roe_White", "Roe_Black"
REMAP = {"Deer_Coat": COAT, "Deer_CoatDark": DARK, "Deer_Belly": BELLY, "Deer_White": WHITE, "Deer_Black": BLACK,
         "Deer_Antler": BELLY, "Deer_AntlerBrown": DARK}


def sc(p):
    return tuple(c * K for c in p)


ROOT_POS, NECK, TAIL1, TAIL2, TAIL_TIP = (sc(p) for p in (D.ROOT_POS, D.NECK, D.TAIL1, D.TAIL2, D.TAIL_TIP))
SHOULDER, CARPUS = sc(D.SHOULDER), sc(D.CARPUS)

_pts = [sc(p) for p in zip(*D.HEAD.cols)]
_rad = [(rx * K * (0.85 if i < 4 else 1.12), rz * K * (0.85 if i < 4 else 1.12))
        for i, (rx, rz) in enumerate(zip(*D.HEAD.rcols))]
HEAD = wc.Limb(_pts, _rad)


def scaled(g):
    g.verts = [v * K for v in g.verts]
    g.mats = [REMAP.get(m, m) for m in g.mats]
    return g


def build_head():
    g = cr.Geo()
    segs = 16
    ss = wc.sweep(g, HEAD, 0, 8, 22, COAT, segs=segs, cap0=0.06, pole1=sc((0, 5.12, -4.14)))
    mids = wc.ring_mid(ss)

    def zones(p, a):
        s = mids[p]
        if s >= 7.3:
            return BLACK  # nose pad
        if 5.6 <= s < 7.3 and wc.near(a, 90, 70):
            return BELLY  # white chin
        if 6.0 <= s < 7.3:
            return DARK  # short dark muzzle
        if 3.0 <= s <= 4.2 and wc.near(a, 270, 60):
            return DARK  # nape
        return None
    wc.recolour_rings(g, 0, segs, zones)
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.185, 3.5, -2.03)), (0.05, 0.07, 0.075), BLACK, u=10, v=6)  # big eye
        a, b = V(s, (0.12, 3.6, -1.8)), V(s, (0.66, 4.08, -1.7))
        isl, sg, nr = wc.leaf(g, a, b, 0.17, 0.03, COAT, segs=12)
        wc.recolour_rings(g, isl, sg, lambda p, ang: DARK if p >= nr - 3 else None)  # dark rim
        wc.ear_inner(g, a, b, 0.105, 0.02, BELLY, 0.03)
    return g


def build_all():
    parts = {n: scaled(g) for n, g in D.build_all().items()}
    parts["Head"] = build_head()
    return parts


JOINTS = [(n, p, c, sc(pos)) for n, p, c, pos in D.JOINTS]

SPECIES = wc.Species(
    name="RoeDeer", asset_id="creatures-roedeer-v1",
    description="Roe deer doe for the Greenvale meadows and woods: small, slim, warm orange-brown, big dark-rimmed "
                "ears and eyes, short dark muzzle with a black nose pad and white chin, pale rump; no antlers; "
                "peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/roedeer.py",
    min_tris=100, max_tris=3000, max_total=9000, max_materials=6,
    withers_range=tuple(round(x * K, 3) for x in D.SPECIES.withers_range), max_torso_top=round(4.75 * K, 3),
    ball_radius=0.043, root_pos=ROOT_POS,
    root_box={"sizeStuds": [round(x * K, 4) for x in (1.3, 2.0, 4.4)], "centreStuds": [0, ROOT_POS[1], 0]},
    hip_height=ROOT_POS[1] - 2.0 * K / 2, knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=45.0,
    shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", sc((0, 5.14, -4.06)), 0.2 * K, BLACK)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"back": "Roe_CoatDark along the back line, the nape and the short muzzle",
                  "belly": "Roe_Belly under the chest and belly, the white chin, inner ears and the pasterns",
                  "rump": "Roe_White rump patch and tail (tail top Roe_CoatDark)",
                  "face": "Roe_Black nose pad, eyes and hooves; ear rims Roe_CoatDark"},
    anatomy={"note": "doe without antlers; torso, tail and legs are the stag parts scaled by 0.62"},
)
if __name__ == "__main__":
    wc.run(SPECIES, "roedeer.py")
