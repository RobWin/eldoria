"""Modular HUMAN body for Eldoria character variants: 15 R15-named meshes plus variant parts.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_body.py -- \
    [--out assets/source/eldoria-characters-human-body-v1.blend] [--specs assets/specs] \
    [--render assets/previews/characters-human-body-v1] [--report FILE] [--threads N]

Contents:
- base body: every part has human proportions and declares its OWN sizeStuds and centre (no part is
  stretched to the reference box of assets/specs/r15-reference-rig.json). Joint names, order and the
  unrotated joint frames are R15; the shoulder, elbow and hip pivots are moved by PIVOT_OFFSETS (read every
  pivot through att(), never through orc.att()). The shoulder is a ball joint in the middle of the deltoid.
  Arms, legs and feet keep centre.y = 0; hands grow downward with wrist and grip attachments fixed;
- heads: plain, broken nose, scar, missing tooth, missing ear, stubble, beard. All heads share one
  box, defined by skull, brow and neck (ears and nose stay inside it). weather() adds the folds of an aged
  face as the last step of a build, after everything worn was fitted to the smooth head;
- injuries: peg leg (RightLowerLeg + RightFoot variants), left wrist stump (LeftHand) + hook piece;
- body types: per-part scale factors applied at assembly to mesh and rig attachments; "fat" adds a
  belly shell. All are NPC/preview drafts; that the runtime sets Size and re-expresses the attachments is
  unverified;
- skin tones: material swaps on the skin slot.
Geometry is in Roblox part-local studs (front = -Z, the character's left = -X). Deterministic.
Draft art; nothing here has been verified in Studio.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import orc_body as orc  # noqa: E402

KIT_ID = "characters-human-body-v1"
REPO = HERE.parents[2]
SOURCE_REL = "assets/source/eldoria-characters-human-body-v1.blend"
LIBRARY = "Eldoria | Menschen Body"
PREFIX = "Human_"
MAX_PART_TRIS = 2000
MAX_HEAD_TRIS = 3000  # meshes hosted by the Head part
MAX_WEATHERED_HEAD_TRIS = 3300  # only the head meshes themselves, never hair, beards or headgear
MAX_CREASE = 0.010  # studs a skin fold may stand out: the closest wear is the eyepatch at 0.012
MAX_BODY_TRIS = 14000
TOL = 0.01
RIG = orc.RIG
PARTS = orc.PARTS
JOINT_BALLS = [
    (part, name, {"Elbow": 0.15, "Knee": 0.18}.get(joint, radius), 1.0 if joint else stretch,
     "full" if "Shoulder" in name and part.endswith("Arm") else mode)
    for part, name, radius, stretch, mode in orc.JOINT_BALLS
    for joint in [next((j for j in ("Elbow", "Knee") if j in name), "")]
]

# Human-only pivot offsets (studs) on top of the shared reference rig. The reference puts a 1 stud wide arm
# beside a 2 stud wide torso; human arms are half as thick, so their axis has to move in to the torso.
_LEFT_OFFSETS = {
    "UpperTorso": {"LeftShoulderRigAttachment": (0.092, -0.178, 0.0)},
    "LeftUpperArm": {"LeftShoulderRigAttachment": (-0.451, -0.029, 0.0),
                     "LeftElbowRigAttachment": (-0.100, -0.045, 0.0)},
    "LowerTorso": {"LeftHipRigAttachment": (0.078, 0.0, 0.0)},
}
PIVOT_OFFSETS = {}
for _part, _atts in _LEFT_OFFSETS.items():
    for _name, _o in _atts.items():
        PIVOT_OFFSETS[_part, _name] = _o
        PIVOT_OFFSETS[_part.replace("Left", "Right"), _name.replace("Left", "Right")] = (-_o[0], _o[1], _o[2])


def att(part, name):
    """Human rig attachment in the reference part frame: the only accessor for human joint positions."""
    return orc.att(part, name) + Vector(PIVOT_OFFSETS.get((part, name), (0.0, 0.0, 0.0)))


cc.PALETTE.update({
    "Human_Skin": ((206, 152, 118), 0.0, 0.62),
    "Human_Hair": ((66, 42, 26), 0.0, 0.8),
    "Human_EyeWhite": ((224, 216, 204), 0.0, 0.35),
    "Human_Lip": ((162, 90, 80), 0.0, 0.55),
    "Human_Mouth": ((58, 24, 22), 0.0, 0.6),
    "Human_Tooth": ((224, 208, 170), 0.0, 0.45),
    "Human_Nail": ((190, 128, 108), 0.0, 0.45),
    "Human_Linen": ((132, 116, 90), 0.0, 0.9),
    "Human_Wood": ((112, 76, 42), 0.0, 0.75),
    "Human_Leather": ((78, 50, 30), 0.0, 0.7),
    "Human_Iron": ((104, 108, 114), 0.6, 0.4),
})
SKIN_TONES = {
    "fair": (228, 180, 150), "medium": (206, 152, 118), "tan": (178, 122, 84),
    "brown": (134, 86, 58), "dark": (90, 58, 42),
}
for _tone, _rgb in SKIN_TONES.items():
    cc.PALETTE[f"Human_Skin_{_tone.title()}"] = (_rgb, 0.0, 0.62)


def _stubble(skin):
    """Stubble is the skin shaded towards hair colour, so it never reads as a pale or dark band."""
    return tuple(round(0.8 * c + 0.2 * h) for c, h in zip(skin, (56, 46, 44)))


STUBBLE_TONES = {tone: _stubble(rgb) for tone, rgb in SKIN_TONES.items()}
cc.PALETTE["Human_Stubble"] = (STUBBLE_TONES["medium"], 0.0, 0.8)
for _tone, _rgb in STUBBLE_TONES.items():
    cc.PALETTE[f"Human_Stubble_{_tone.title()}"] = (_rgb, 0.0, 0.8)
SKIN, HAIR, WHITE, LIP, MOUTH, TOOTH = ("Human_Skin", "Human_Hair", "Human_EyeWhite", "Human_Lip",
                                        "Human_Mouth", "Human_Tooth")
STUBBLE, NAIL, LINEN, WOOD, LEATHER, IRON = ("Human_Stubble", "Human_Nail", "Human_Linen", "Human_Wood",
                                             "Human_Leather", "Human_Iron")


# --------------------------------------------------------------------------- generic geometry
def g2(d, s):
    return math.exp(-(d / s) ** 2)


def bump(p, x, y, sx, sy):
    return g2(p.x - x, sx) * g2(p.y - y, sy)


def _catmull(keys, sub):
    """Interpolate key tuples (y, ...) with Catmull-Rom; sub[k] rows are inserted in segment k."""
    out = []
    n = len(keys)
    for k in range(n - 1):
        p0, p1, p2, p3 = keys[max(k - 1, 0)], keys[k], keys[k + 1], keys[min(k + 2, n - 1)]
        steps = (sub[k] if isinstance(sub, (list, tuple)) else sub) + 1
        for i in range(steps):
            t = i / steps
            out.append(tuple(
                0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3)
                for a, b, c, d in zip(p0, p1, p2, p3)))
    out.append(keys[-1])
    return out


def tube(geo, keys, mat, segs=20, sub=1, e=2.1, bottom=None, top=None, deform=None, mat_fn=None, dense=0.0,
         cz=0.0):
    """One closed loft along Y. keys = (y, half width, front depth, back depth[, cx]); dense > 0 puts more
    ring points at the front (-Z)."""
    keys = [tuple(k) + (0.0,) * (5 - len(k)) for k in keys]
    rows = _catmull(keys, sub)
    angles = []
    for i in range(segs):
        u = 2 * math.pi * i / segs
        angles.append(u - dense * math.sin(u) - math.pi / 2)
    verts, loops = [], []
    for y, rx, zf, zb, cx in rows:
        base = len(verts)
        for a in angles:
            c, s = math.cos(a), math.sin(a)
            verts.append(Vector((cx + rx * orc._se(c, e), y, cz + (zb if s >= 0 else zf) * orc._se(s, e))))
        loops.append(list(range(base, base + segs)))
    faces = []
    for a, b in zip(loops, loops[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([a[i], a[j], b[j], b[i]])
    first, last = rows[0], rows[-1]
    for pole, loop, rev, row, dy in ((bottom, loops[0], True, first, -0.02), (top, loops[-1], False, last, 0.02)):
        p = len(verts)
        verts.append(Vector((row[4], pole if pole is not None else row[0] + dy, cz)))
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([loop[j], loop[i], p] if rev else [loop[i], loop[j], p])
    if deform:
        verts = [deform(v) for v in verts]
    mats = mat
    if mat_fn:
        mats = [mat_fn(sum((verts[i] for i in f), Vector()) / len(f)) or mat for f in faces]
    geo.add(verts, faces, mats)


def sweep(geo, pts, radii, mat, segs=6, closed=False, flat=1.0, flat_axis=(0, 0, 1)):
    """Closed tube along a polyline; flat < 1 squashes the cross-section along flat_axis."""
    pts = [Vector(p) for p in pts]
    n = len(pts)
    if not isinstance(radii, (list, tuple)):
        radii = [radii] * n
    fa = Vector(flat_axis).normalized()
    verts, loops = [], []
    side = None
    for i, p in enumerate(pts):
        t = (pts[(i + 1) % n] if closed or i + 1 < n else p) - (pts[i - 1] if closed or i else p)
        t.normalize()
        ref = side if side is not None else (fa if abs(t.dot(fa)) < 0.9 else Vector((1, 0, 0)))
        side = (ref - t * ref.dot(t)).normalized()
        up = t.cross(side)
        base = len(verts)
        for k in range(segs):
            a = 2 * math.pi * k / segs
            o = (side * math.cos(a) + up * math.sin(a)) * radii[i]
            o -= fa * o.dot(fa) * (1 - flat)
            verts.append(p + o)
        loops.append(list(range(base, base + segs)))
    faces = []
    for a, b in zip(loops, loops[1:] + ([loops[0]] if closed else [])):
        for k in range(segs):
            j = (k + 1) % segs
            faces.append([a[k], a[j], b[j], b[k]])
    if not closed:
        for loop, p, rev in ((loops[0], pts[0], True), (loops[-1], pts[-1], False)):
            v = len(verts)
            verts.append(p)
            for k in range(segs):
                j = (k + 1) % segs
                faces.append([loop[j], loop[k], v] if rev else [loop[k], loop[j], v])
    geo.add(verts, faces, mat)


def front_z(solid, x, y):
    """Front (-Z) surface of an already built island."""
    hit = solid.trees[0].ray_cast(Vector((x, y, -3.0)), Vector((0, 0, 1)))[0]
    return hit.z if hit else -0.3


# --------------------------------------------------------------------------- heads
def skull_deform(p):
    if p.z >= 0:
        return p
    ax = Vector((abs(p.x), p.y, p.z))
    dz = (0.048 * bump(ax, 0.17, 0.105, 0.095, 0.072)      # eye sockets
          - 0.022 * bump(ax, 0.17, 0.210, 0.150, 0.045)    # brow ridge
          - 0.012 * bump(ax, 0.29, -0.010, 0.130, 0.110)   # cheekbones
          + 0.008 * bump(ax, 0.29, -0.180, 0.130, 0.120)   # cheek hollow
          - 0.014 * bump(p, 0.0, -0.165, 0.130, 0.075)     # mouth barrel
          - 0.022 * bump(p, 0.0, -0.335, 0.140, 0.050))    # chin
    return Vector((p.x, p.y, p.z + dz * min(1.0, -p.z / 0.2)))


def build_head(kind="plain"):
    g = orc.Geo()
    stub = None
    if kind == "stubble":
        def stub(c):
            # Chin and a jaw line rising to sideburns; the soft tone keeps the edge quiet.
            jaw = c.z < 0.10 and (c.y < -0.17 or (c.y < -0.11 and abs(c.x) > 0.30))  # rises toward the ears
            return STUBBLE if jaw else None
    tube(g, [(-0.405, 0.135, 0.390, -0.16), (-0.375, 0.235, 0.455, 0.00), (-0.285, 0.345, 0.455, 0.17),
             (-0.170, 0.405, 0.455, 0.31), (-0.040, 0.440, 0.460, 0.45), (0.100, 0.452, 0.468, 0.52),
             (0.215, 0.498, 0.522, 0.545), (0.340, 0.476, 0.488, 0.532), (0.455, 0.378, 0.380, 0.450),
             (0.535, 0.260, 0.255, 0.330), (0.578, 0.130, 0.125, 0.180)],
         SKIN, segs=30, sub=[1, 1, 1, 2, 3, 2, 1, 1, 1, 0], e=2.15, bottom=-0.41, top=0.591,
         deform=skull_deform, mat_fn=stub, dense=0.42)
    face = orc.Solid(g)
    tube(g, [(-0.66, 0.262, 0.236, 0.250), (-0.47, 0.258, 0.232, 0.246), (-0.20, 0.27, 0.22, 0.26)],
         SKIN, segs=18, sub=0, cz=0.02)

    def on(x, y, out=0.0):
        return Vector((x, y, front_z(face, x, y) - out))

    for s in (1, -1):
        eye = on(0.17 * s, 0.105, -0.010)
        orc.ellipsoid(g, eye, (0.072, 0.037, 0.038), WHITE, u=10, v=6)
        orc.ellipsoid(g, eye + Vector((0.005 * s, -0.001, -0.037)), (0.028, 0.029, 0.008), HAIR, u=8, v=3)
        # Upper lid and brow.
        sweep(g, [eye + Vector((dx * s, dy, dz)) for dx, dy, dz in
                  ((-0.085, 0.012, -0.012), (-0.035, 0.038, -0.038), (0.03, 0.040, -0.040), (0.088, 0.012, -0.006))],
              [0.008, 0.017, 0.017, 0.008], SKIN, segs=5)
        brow = [on(x * s, y, 0.004) for x, y in ((0.055, 0.188), (0.135, 0.210), (0.225, 0.217), (0.305, 0.190))]
        sweep(g, brow, [0.018, 0.024, 0.020, 0.008], HAIR, segs=5, flat=0.6)

    # Nose: bridge flush under the brow, tip and wings; the broken one is bent and humped.
    broken = kind == "broken-nose"
    rows = [(0.170, 0.030, 0.012, 0.0), (0.095, 0.034, 0.045, 0.0), (0.020, 0.045, 0.058, 0.0),
            (-0.035, 0.064, 0.074, 0.0), (-0.072, 0.052, 0.040, 0.0)]
    if broken:
        rows = [(0.170, 0.034, 0.014, 0.0), (0.095, 0.052, 0.058, 0.038), (0.020, 0.050, 0.048, -0.016),
                (-0.035, 0.078, 0.062, -0.048), (-0.072, 0.064, 0.034, -0.046)]
    if not broken:
        rows = [r for a, b in zip(rows, rows[1:]) for r in (a, tuple((x + y) / 2 for x, y in zip(a, b)))] + rows[-1:]
    fz = [front_z(face, 0.0, r[0]) for r in rows]
    verts, faces, segs = [], [], 12
    for (y, w, h, cx), base in zip(rows, fz):
        for dx, out in ((-1.35, -0.12), (-1.05, 0.08), (-0.85, 0.40), (-0.55, 0.78), (-0.28, 0.95), (0.0, 1.0),
                        (0.28, 0.95), (0.55, 0.78), (0.85, 0.40), (1.05, 0.08), (1.35, -0.12), (0.0, -0.6)):
            verts.append(Vector((cx + dx * w, y, base - out * h if out > 0 else base + 0.03)))
    for r in range(len(rows) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            a, b = r * segs, (r + 1) * segs
            faces.append([a + i, a + j, b + j, b + i])
    for r, rev in ((0, False), (len(rows) - 1, True)):
        y, _w, _h, cx = rows[r]
        c = len(verts)
        verts.append(Vector((cx, y + (0.012 if r == 0 else -0.012), fz[r] + 0.005)))
        for i in range(segs):
            a, b = r * segs + i, r * segs + (i + 1) % segs
            faces.append([b, a, c] if rev else [a, b, c])
    g.add(verts, faces, SKIN)
    nx = -0.035 if broken else 0.0
    for s in (1, -1):
        orc.ellipsoid(g, (nx + 0.043 * s, -0.078, fz[-1] - 0.026), (0.019, 0.009, 0.018), MOUTH, u=6, v=4)
    if broken:
        sweep(g, [(0.000, 0.110, fz[1] - 0.034), (0.040, 0.092, fz[1] - 0.055), (0.072, 0.074, fz[1] - 0.034)],
              [0.006, 0.010, 0.005], LIP, segs=4)

    # Mouth.
    def arc(y, mid, w, out):
        return [on(x * w, y + mid * (1 - x * x), out * (1 - 0.6 * x * x)) for x in (-1, -0.6, -0.2, 0.2, 0.6, 1)]

    if kind == "missing-tooth":
        orc.ellipsoid(g, on(0, -0.185, -0.016), (0.135, 0.052, 0.035), MOUTH, u=10, v=4)
        base = front_z(face, 0.0, -0.165) - 0.022
        for i, x in enumerate((-0.085, -0.051, -0.017, 0.017, 0.051, 0.085)):
            if i != 3:
                orc.ellipsoid(g, (x, -0.158, base + 1.2 * x * x), (0.016, 0.023, 0.014), TOOTH, u=5, v=3, e=3.5)
        sweep(g, arc(-0.140, 0.014, 0.145, 0.016), [0.006, 0.014, 0.016, 0.016, 0.014, 0.006], LIP, segs=5)
        sweep(g, arc(-0.207, -0.030, 0.140, 0.014), [0.006, 0.016, 0.022, 0.022, 0.016, 0.006], LIP, segs=5)
    else:
        sweep(g, arc(-0.160, 0.008, 0.130, 0.012), [0.005, 0.015, 0.017, 0.017, 0.015, 0.005], LIP, segs=5)
        sweep(g, arc(-0.180, 0.000, 0.132, 0.006), [0.004, 0.006, 0.006, 0.006, 0.006, 0.004], MOUTH, segs=4)
        sweep(g, arc(-0.198, -0.010, 0.112, 0.010), [0.005, 0.017, 0.021, 0.021, 0.017, 0.005], LIP, segs=5)

    # Ears (inside the skull width). The character's left ear is at -X.
    for s in (1, -1):
        x = 0.448 * s
        if kind == "missing-ear" and s == -1:
            sweep(g, [(x, 0.12, 0.04), (x + 0.018 * s, 0.05, 0.10), (x, -0.03, 0.07)],
                  [0.018, 0.028, 0.018], LIP, segs=5)
            orc.ellipsoid(g, (x + 0.004 * s, 0.045, 0.06), (0.022, 0.040, 0.036), MOUTH, u=6, v=4)
            continue
        rim = [(x, -0.045, 0.035), (x + 0.012 * s, 0.02, 0.005), (x + 0.016 * s, 0.11, 0.03),
               (x + 0.018 * s, 0.155, 0.09), (x + 0.012 * s, 0.10, 0.145), (x + 0.004 * s, 0.01, 0.115),
               (x, -0.06, 0.080)]
        sweep(g, rim, [0.020, 0.024, 0.026, 0.026, 0.026, 0.024, 0.022], SKIN, segs=5, closed=True)
        orc.ellipsoid(g, (x - 0.004 * s, 0.05, 0.075), (0.024, 0.095, 0.065), SKIN, u=8, v=5)

    if kind == "scar":
        # Cut from the forehead through the left brow (at -X) down across the cheek.
        for path in (((-0.115, 0.335), (-0.165, 0.258), (-0.180, 0.212)),
                     ((-0.205, 0.045), (-0.265, -0.040), (-0.285, -0.150), (-0.235, -0.235))):
            fine = [Vector((a[0], a[1], 0)).lerp(Vector((b[0], b[1], 0)), t / 3)
                    for a, b in zip(path, path[1:]) for t in range(3)] + [Vector((*path[-1], 0))]
            pts = [on(v.x, v.y, 0.001) for v in fine]
            sweep(g, pts, [0.005] + [0.012] * (len(pts) - 2) + [0.005], LIP, segs=4)
        for x, y in ((-0.262, -0.050), (-0.284, -0.145)):
            sweep(g, [on(x - 0.045, y - 0.012, 0.0), on(x, y, 0.010), on(x + 0.045, y + 0.012, 0.0)],
                  [0.004, 0.007, 0.004], LIP, segs=4)

    if kind == "beard":
        def around(y, w, out, drop):
            pts = []
            for x in (-0.93, -0.78, -0.5, 0.0, 0.5, 0.78, 0.93):
                px, py = x * w, y - drop * (1 - x * x)
                pts.append(on(px, max(py, -0.39), out) + Vector((0, min(py + 0.39, 0.0), 0)))
            return pts

        sweep(g, around(-0.140, 0.385, -0.008, 0.200), [0.008, 0.050, 0.080, 0.070, 0.080, 0.050, 0.008], HAIR,
              segs=6, flat=0.75)
        sweep(g, around(-0.085, 0.405, -0.020, 0.170), [0.006, 0.032, 0.045, 0.030, 0.045, 0.032, 0.006], HAIR,
              segs=5, flat=0.7)
        orc.ellipsoid(g, (0.0, -0.375, -0.355), (0.20, 0.110, 0.125), HAIR, u=8, v=4)
        sweep(g, [on(x, y, 0.016) for x, y in ((-0.20, -0.215), (-0.11, -0.140), (0.0, -0.125), (0.11, -0.140),
                                                (0.20, -0.215))], [0.008, 0.030, 0.022, 0.030, 0.008], HAIR, segs=6)
    return g


# --------------------------------------------------------------------------- weathering (final pass)
# Skin folds of an aged face: (points (x, y) on the unshaped skull, rings, height, gentle and steep half width,
# direction of the gentle side, mirrored). The steep side throws the shadow line.
FOLDS = {
    "strong": [
        ([(-0.240, 0.272), (-0.120, 0.290), (0.0, 0.283), (0.120, 0.290), (0.240, 0.272)], 7, 0.0095, 0.024, 0.006,
         (0, 1), False),  # forehead
        ([(-0.205, 0.322), (-0.100, 0.338), (0.0, 0.331), (0.100, 0.338), (0.205, 0.322)], 7, 0.0095, 0.024, 0.006,
         (0, 1), False),
        ([(0.026, 0.198), (0.034, 0.226), (0.028, 0.258)], 5, 0.0095, 0.010, 0.005, (1, 0), True),  # frown lines
        ([(0.276, 0.122), (0.318, 0.142), (0.362, 0.172)], 4, 0.0095, 0.009, 0.004, (0, 1), True),  # crow's feet
        ([(0.284, 0.094), (0.330, 0.093), (0.378, 0.098)], 4, 0.0095, 0.009, 0.004, (0, 1), True),
        ([(0.276, 0.066), (0.318, 0.045), (0.360, 0.024)], 4, 0.0095, 0.009, 0.004, (0, 1), True),
        ([(0.092, 0.052), (0.130, 0.030), (0.185, 0.022), (0.245, 0.042)], 6, 0.0095, 0.026, 0.006, (0, 1), True),  # eye bag
        ([(0.088, -0.030), (0.138, -0.076), (0.170, -0.130), (0.178, -0.180)], 6, 0.0095, 0.020, 0.006, (1, 0.6), True),
        ([(0.262, -0.005), (0.290, -0.060), (0.284, -0.122)], 5, 0.0095, 0.013, 0.005, (1, 0.3), True),  # cheek
    ],
    "mild": [
        ([(-0.190, 0.320), (-0.090, 0.336), (0.0, 0.330), (0.090, 0.336), (0.190, 0.320)], 7, 0.0065, 0.018, 0.005,
         (0, 1), False),
        ([(0.292, 0.112), (0.326, 0.124), (0.360, 0.142)], 4, 0.0065, 0.008, 0.003, (0, 1), True),
        ([(0.290, 0.080), (0.326, 0.066), (0.360, 0.052)], 4, 0.0065, 0.008, 0.003, (0, 1), True),
        ([(0.098, 0.044), (0.135, 0.026), (0.185, 0.019), (0.240, 0.036)], 6, 0.0065, 0.020, 0.005, (0, 1), True),
        ([(0.090, -0.050), (0.132, -0.092), (0.160, -0.140), (0.168, -0.190)], 6, 0.0065, 0.020, 0.005, (1, 0.6), True),
    ],
}


def _along(pts, n):
    """n evenly spaced points on a polyline (rounded by its own Catmull-Rom curve)."""
    fine = [Vector((x, y, 0)) for x, y in _catmull(pts, 5)]
    at = [0.0]
    for a, b in zip(fine, fine[1:]):
        at.append(at[-1] + (b - a).length)
    out, k = [], 0
    for i in range(n):
        d = at[-1] * i / (n - 1)
        while k < len(fine) - 2 and at[k + 1] < d:
            k += 1
        out.append(fine[k].lerp(fine[k + 1], (d - at[k]) / (at[k + 1] - at[k])))
    return out


def weather(item, strength="strong", warp=None):
    """Aged copy of a finished head item: shallow three-sided folds, half buried in the skin.

    Runs after every fit: clothes, hair and helmets must be sampled round the smooth head, or their meshes would
    follow the folds. Only the head's own islands are extended; size, centre and materials stay. warp(x, y)
    moves the lines to a reshaped skull. A fold over a hollow is lowered until it keeps MAX_CREASE."""
    src, c = item["geo"], item["centre"]
    g = orc.Geo()
    g.verts, g.faces, g.mats, g.islands = [Vector(v) for v in src.verts], list(src.faces), list(src.mats), list(src.islands)
    start, stop = src.islands[0]  # the skull
    faces = src.faces[start:stop]
    tree = orc.BVHTree.FromPolygons([v + c for v in src.verts], faces)

    front = c.z - item["size"].z / 2
    # raw tubes may be wound inwards (make_mesh turns the normals later): the forehead tells which way is out
    out_sign = -1 if tree.ray_cast(Vector((0, 0.3, -3.0)), Vector((0, 0, 1)))[1].z > 0 else 1

    def above(q):
        """Signed height of q over the skull, the nearest skull point and its outward normal."""
        near, normal, _i, d = tree.find_nearest(q)
        normal = normal * out_sign
        return d if (q - near).dot(normal) > 0 else -d, near, normal

    def hit(x, y):
        p, n, face, _d = tree.ray_cast(Vector((x, y, -3.0)), Vector((0, 0, 1)))
        return p, n * out_sign, src.mats[start + face]

    def skin(x, y):
        """Surface point with a normal averaged over the facets round it."""
        p, _n, mat = hit(x, y)
        return p, sum((hit(x + dx, y + dy)[1] for dx in (-0.02, 0, 0.02) for dy in (-0.02, 0, 0.02)),
                      Vector()).normalized(), mat

    def fold(line, height, gentle, steep, side):
        rings = [skin(p.x, p.y) for p in line]
        side, buried, last = Vector((*side, 0)), 0.010, len(rings) - 1
        verts, mats = [rings[0][0] - rings[0][1] * 0.004], []
        for k in range(1, last):
            p, n, _m = rings[k]
            t = rings[k + 1][0] - rings[k - 1][0]
            b = (t - n * t.dot(n)).normalized().cross(n)
            b *= 1 if b.dot(side) > 0 else -1
            taper = 0.75 + 0.25 * math.sin(math.pi * k / last)
            h, wide = height * taper, (height + buried) / height * taper
            verts.append(p + n * h)
            for q in (p - n * buried + b * gentle * wide, p - n * buried - b * steep * wide):
                height_q, near, normal = above(q)  # where the face curves away the base must follow
                verts.append(q if height_q < -0.005 else near - normal * 0.005)
        verts.append(rings[-1][0] - rings[-1][1] * 0.004)
        verts = [Vector((v.x, v.y, max(v.z, front))) for v in verts]  # the frown lines sit at the front of the box
        end, out = len(verts) - 1, []
        for i in range(3):
            j = (i + 1) % 3
            out.append([0, 1 + j, 1 + i])
            mats.append(rings[0][2])
            for k in range(last - 2):
                a, b = 1 + 3 * k, 4 + 3 * k
                out.append([a + i, a + j, b + j, b + i])
                mats.append(rings[k + 1][2])
            out.append([end - 3 + i, end - 3 + j, end])
            mats.append(rings[-1][2])
        volume = sum(verts[f[0]].dot(verts[f[m]].cross(verts[f[m + 1]])) for f in out for m in range(1, len(f) - 1))
        if volume < 0:
            out = [list(reversed(f)) for f in out]
        for a, b in {tuple(sorted(e)) for f in out for e in zip(f, f[1:] + f[:1])}:
            for t in (0.0, 0.25, 0.5, 0.75, 1.0):
                if above(verts[a].lerp(verts[b], t))[0] > MAX_CREASE:
                    return False
        g.add([v - c for v in verts], out, mats)  # the stubble line runs on over a fold
        return True

    for pts, rings, height, gentle, steep, side, mirrored in FOLDS[strength]:
        for s in (1, -1) if mirrored else (1,):
            line = [Vector((p.x * s, p.y, 0)) for p in _along(pts, rings)]
            if warp:
                line = [warp(p) for p in line]
            if not any(fold(line, height * k / 20, gentle, steep, (side[0] * s, side[1])) for k in range(20, 9, -1)):
                raise ValueError(f"skin fold at {pts[0]} stands out more than {MAX_CREASE}")
    lo, hi = bbox(g.verts)
    if (hi - lo - item["size"]).length > 1e-5 or (hi + lo).length > 1e-5:
        raise ValueError(f"a skin fold leaves the head's box: {tuple(lo)} to {tuple(hi)}, size {tuple(item['size'])}")
    return {**item, "geo": g, "smooth": src, "weathered": True}


def weather_heads(items):
    """The last step of a build, once everything was fitted: replaces the head variants by their aged copies."""
    for kind in HEADS:
        items[head_name(kind)] = weather(items[head_name(kind)])


def head_budget(item):
    return MAX_WEATHERED_HEAD_TRIS if item.get("weathered") else MAX_HEAD_TRIS


# --------------------------------------------------------------------------- body (left side / centre)
def build_upper_torso():
    """Rib cage tapering to the waist; the top slopes from the neck over the trapezius down to the shoulder
    ends, which stay inside the ball of the deltoid. The lower edge tucks into the pelvis."""
    def deform(p):
        ax = Vector((abs(p.x), p.y, p.z))
        if p.z < 0:
            dz = (-0.060 * bump(ax, 0.34, 0.24, 0.24, 0.17)          # pectorals
                  + 0.034 * bump(p, 0.0, 0.26, 0.055, 0.20)          # sternum line
                  + 0.030 * bump(ax, 0.32, 0.020, 0.24, 0.050)       # under the chest
                  + 0.018 * bump(p, 0.0, -0.32, 0.035, 0.32)         # linea alba
                  - 0.014 * bump(ax, 0.14, -0.18, 0.09, 0.07) - 0.014 * bump(ax, 0.14, -0.38, 0.09, 0.07)
                  + 0.035 * bump(p, 0.0, -0.58, 0.035, 0.030)        # navel
                  - 0.026 * bump(ax, 0.34, 0.585, 0.24, 0.035)       # collar bones
                  + 0.030 * bump(p, 0.0, 0.70, 0.070, 0.050))        # throat pit
            return Vector((p.x, p.y, p.z + dz))
        dz = (-0.030 * bump(ax, 0.40, 0.26, 0.22, 0.24)              # hollow beside the shoulder blade
              + 0.030 * bump(ax, 0.34, 0.34, 0.18, 0.18)             # shoulder blades
              - 0.045 * bump(ax, 0.0, 0.05, 0.050, 0.55))            # spine groove
        return Vector((p.x, p.y, p.z + dz))

    g = orc.Geo()
    rows = [(h - 0.8, *_waist_ring(h, -h)) for h in WAIST_OVERLAP]
    rows += [(-0.58, 0.635, 0.382, 0.352), (-0.36, 0.650, 0.385, 0.360), (-0.12, 0.712, 0.415, 0.405),
             (0.12, 0.785, 0.440, 0.440), (0.30, 0.825, 0.428, 0.438), (0.43, 0.825, 0.390, 0.412),
             (0.53, 0.775, 0.338, 0.376), (0.59, 0.695, 0.304, 0.348), (0.645, 0.585, 0.285, 0.328),
             (0.70, 0.460, 0.270, 0.306), (0.76, 0.345, 0.254, 0.286), (0.849, 0.262, 0.232, 0.255),
             (0.90, 0.215, 0.190, 0.210)]
    n = len(WAIST_OVERLAP)
    tube(g, rows, SKIN, segs=26, sub=[0] * (n - 1) + [0, 1, 1, 1, 1] + [0] * 9, e=2.25, bottom=-0.955, top=0.915,
         deform=deform, dense=0.15)
    return g


# Waist overlap shared by both torso parts: H = height above the waist joint, (half width, front, back).
WAIST = [(-0.18, 0.772, 0.425, 0.450), (-0.14, 0.733, 0.412, 0.424), (-0.07, 0.698, 0.400, 0.402),
         (0.0, 0.668, 0.392, 0.386), (0.07, 0.650, 0.386, 0.374), (0.14, 0.640, 0.383, 0.364)]
WAIST_OVERLAP = [-0.14, -0.105, -0.07, -0.035, 0.0, 0.035, 0.07, 0.105]


def _waist_ring(h, depth):
    """Ring of the shared waist profile, drawn in by at most 0.012 where the OTHER part is the outer one."""
    k = max(0.0, min(1.0, depth / 0.14))
    inset = 0.012 * k * k * (3 - 2 * k)
    for a, b in zip(WAIST, WAIST[1:]):
        if h <= b[0]:
            t = (h - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * t - inset for i in (1, 2, 3))
    return tuple(v - inset for v in WAIST[-1][1:])


def build_lower_torso():
    g = orc.Geo()
    rows = [(-0.265, 0.690, 0.340, 0.370), (-0.20, 0.800, 0.420, 0.470), (-0.10, 0.828, 0.440, 0.490),
            (0.02, 0.772, 0.425, 0.450)]
    rows += [(h + 0.2, *_waist_ring(h, h + 0.07)) for h in WAIST_OVERLAP[:-1]]
    rows.append((0.315, 0.540, 0.300, 0.300))
    tube(g, rows, SKIN, segs=26, sub=[0, 1] + [0] * (len(rows) - 3), e=2.25, bottom=-0.28, top=0.33,
         dense=0.15,  # as the chest
         mat_fn=lambda c: LINEN if c.y < 0.07 else None,
         deform=lambda p: Vector((p.x, p.y, p.z - 0.04 * bump(Vector((abs(p.x), p.y, p.z)), 0.36, -0.08, 0.22, 0.2)
                                  * (p.z > 0))))
    return g


def build_upper_arm():
    """LeftUpperArm: torso side is +X; shoulder pivot (0.05, 0.39, 0) in the middle of the round deltoid, elbow
    (-0.10, -0.40, 0): the arm hangs slightly outward, clear of the hip."""
    def deform(p):
        if p.z < 0:
            return Vector((p.x, p.y, p.z - 0.028 * bump(p, -0.03, -0.06, 0.18, 0.15)))  # biceps
        return Vector((p.x, p.y, p.z + 0.022 * bump(p, -0.02, 0.02, 0.18, 0.18)))  # triceps

    g = orc.Geo()
    tube(g, [(-0.592, 0.050, 0.050, 0.050, -0.10), (-0.560, 0.115, 0.115, 0.115, -0.10),
             (-0.500, 0.170, 0.170, 0.170, -0.10), (-0.450, 0.191, 0.191, 0.191, -0.10),
             (-0.400, 0.197, 0.197, 0.197, -0.10), (-0.330, 0.199, 0.199, 0.200, -0.096),
             (-0.17, 0.207, 0.214, 0.217, -0.070), (0.02, 0.222, 0.230, 0.232, -0.034),
             (0.18, 0.236, 0.244, 0.244, 0.002), (0.31, 0.230, 0.240, 0.240, 0.028),
             (0.41, 0.206, 0.216, 0.216, 0.050), (0.49, 0.165, 0.176, 0.176, 0.072),
             (0.55, 0.112, 0.122, 0.122, 0.090), (0.588, 0.060, 0.066, 0.066, 0.102)],
         SKIN, segs=18, sub=[0, 0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0], e=2.05, bottom=-0.60, top=0.60,
         deform=deform)
    return g


def build_lower_arm():
    """LeftLowerArm: elbow pivot (0, 0.275, 0), wrist (0, -0.532, 0). Same section and ring layout as the upper
    arm at the elbow (a straight crease, no zigzag) and same section as the hand at the wrist."""
    g = orc.Geo()
    tube(g, [(-0.552, 0.078, 0.092, 0.092), (-0.532, 0.101, 0.118, 0.118), (-0.47, 0.106, 0.124, 0.124),
             (-0.36, 0.128, 0.143, 0.143), (-0.14, 0.180, 0.186, 0.186), (0.07, 0.207, 0.210, 0.207),
             (0.215, 0.199, 0.199, 0.200), (0.275, 0.197, 0.197, 0.197), (0.330, 0.188, 0.188, 0.188),
             (0.385, 0.162, 0.162, 0.162), (0.44, 0.112, 0.112, 0.112), (0.52, 0.060, 0.060, 0.062)],
         SKIN, segs=18, sub=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0], e=2.05, bottom=-0.56, top=0.56)
    return g


def build_hand():
    """LeftHand: a relaxed fist hanging from the wrist (0, 0.132, 0); palm to the body (+X), thumb to the
    front, fingers curled round the grip attachment (0, -0.158, 0)."""
    g = orc.Geo()
    tube(g, [(0.168, 0.078, 0.092, 0.092), (0.132, 0.101, 0.118, 0.118), (0.09, 0.106, 0.142, 0.138, -0.008), (0.01, 0.105, 0.185, 0.165, -0.025),
             (-0.09, 0.095, 0.205, 0.180, -0.040), (-0.15, 0.070, 0.190, 0.170, -0.045)],
         SKIN, segs=20, sub=1, e=2.6, bottom=-0.175, top=0.190)
    for z, r, drop in ((-0.138, 0.054, 0.000), (-0.040, 0.057, -0.012), (0.058, 0.055, 0.000),
                       (0.148, 0.047, 0.022)):
        sweep(g, [(-0.075, -0.09, z), (-0.090, -0.21 + drop, z), (-0.025, -0.295 + drop, z),
                  (0.065, -0.270 + drop, z), (0.082, -0.185 + drop, z)],
              [r, r, r * 0.95, r * 0.88, r * 0.70], SKIN, segs=8)
    sweep(g, [(0.000, 0.030, -0.115), (0.055, -0.050, -0.192), (0.085, -0.135, -0.200), (0.080, -0.215, -0.160)],
          [0.070, 0.064, 0.055, 0.040], SKIN, segs=9)
    orc.ellipsoid(g, (0.122, -0.185, -0.182), (0.016, 0.042, 0.028), NAIL, rot=(30, 0, 0), u=8, v=4)
    return g


def build_upper_leg():
    """LeftUpperLeg: hip pivot (0, 0.471, 0), knee (0, -0.449, 0); inner side +X."""
    def deform(p):
        if p.z < 0:
            dz = -0.020 * bump(p, -0.04, 0.05, 0.2, 0.3) - 0.006 * bump(p, 0.0, -0.45, 0.09, 0.07)
        else:
            dz = 0.018 * bump(p, 0.0, 0.1, 0.22, 0.3)
        return Vector((p.x, p.y, p.z + dz))

    g = orc.Geo()
    tube(g, [(-0.655, 0.075, 0.075, 0.075), (-0.620, 0.160, 0.160, 0.160), (-0.56, 0.208, 0.208, 0.208),
             (-0.50, 0.229, 0.229, 0.229), (-0.449, 0.235, 0.236, 0.236), (-0.38, 0.239, 0.242, 0.241),
             (-0.28, 0.252, 0.258, 0.256), (0.00, 0.322, 0.325, 0.328), (0.28, 0.385, 0.375, 0.390),
             (0.47, 0.385, 0.370, 0.405), (0.59, 0.322, 0.310, 0.340), (0.648, 0.225, 0.215, 0.235)],
         SKIN, segs=20, sub=[0, 0, 0, 0, 0, 0, 2, 2, 0, 0, 0], e=2.05, bottom=-0.67, top=0.67, deform=deform,
         mat_fn=lambda c: LINEN if c.y > 0.20 else None)
    return g


def build_lower_leg():
    """LeftLowerLeg: knee pivot (0, 0.413, 0), ankle (0, -0.596, 0)."""
    def deform(p):
        if p.z > 0:
            return Vector((p.x, p.y, p.z + 0.020 * bump(Vector((abs(p.x), p.y, p.z)), 0.10, 0.08, 0.10, 0.14)))
        return Vector((p.x, p.y, p.z - 0.010 * bump(p, 0.0, -0.1, 0.06, 0.45)))  # shin bone

    g = orc.Geo()
    tube(g, [(-0.630, 0.100, 0.108, 0.108), (-0.596, 0.128, 0.135, 0.136), (-0.54, 0.130, 0.138, 0.142),
             (-0.44, 0.139, 0.145, 0.160), (-0.24, 0.185, 0.180, 0.218), (-0.02, 0.252, 0.220, 0.292),
             (0.14, 0.261, 0.232, 0.296), (0.33, 0.236, 0.240, 0.243), (0.413, 0.235, 0.236, 0.236),
             (0.48, 0.225, 0.226, 0.226), (0.54, 0.197, 0.198, 0.198), (0.59, 0.150, 0.150, 0.150),
             (0.625, 0.090, 0.090, 0.090)],
         SKIN, segs=20, sub=[0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0], e=2.05, bottom=-0.64, top=0.64, deform=deform)
    return g


def build_foot():
    """LeftFoot: ankle pivot (0, 0.106, 0); big toe on the inner side (+X)."""
    def deform(p):
        t_ = max(0.0, min(1.0, (0.20 - p.z) / 0.5))  # narrow heel, broad ball
        return Vector((p.x * (0.74 + 0.26 * t_), p.y, p.z))

    g = orc.Geo()
    tube(g, [(-0.150, 0.225, 0.420, 0.235), (-0.11, 0.255, 0.455, 0.260), (-0.04, 0.240, 0.400, 0.245),
             (0.03, 0.184, 0.240, 0.188), (0.106, 0.152, 0.136, 0.136), (0.142, 0.115, 0.100, 0.102)],
         SKIN, segs=24, sub=1, e=2.3, bottom=-0.156, top=0.156, deform=deform)
    for x, rx, z, ry in ((0.160, 0.078, -0.470, 0.056), (0.043, 0.052, -0.470, 0.044),
                         (-0.050, 0.049, -0.450, 0.041), (-0.133, 0.046, -0.420, 0.038),
                         (-0.205, 0.042, -0.385, 0.035)):
        orc.ellipsoid(g, (x, -0.156 + ry, z), (rx, ry, 0.095), SKIN, u=7, v=4)
        orc.ellipsoid(g, (x, -0.156 + ry * 1.82, z - 0.05), (rx * 0.55, 0.011, 0.030), NAIL, rot=(14, 0, 0),
                      u=6, v=3)
    return g


# --------------------------------------------------------------------------- injuries
def build_peg_lower_leg():
    """RightLowerLeg variant: knee end, leather socket, wooden peg down to the ankle."""
    g = orc.Geo()
    tube(g, [(0.12, 0.175, 0.175, 0.175), (0.27, 0.222, 0.222, 0.226), (0.413, 0.230, 0.232, 0.230),
             (0.54, 0.205, 0.205, 0.205), (0.615, 0.135, 0.135, 0.135)],
         SKIN, segs=20, sub=1, top=0.64)
    tube(g, [(-0.16, 0.085, 0.085, 0.085), (-0.04, 0.140, 0.140, 0.140), (0.10, 0.215, 0.212, 0.222),
             (0.25, 0.250, 0.248, 0.256), (0.29, 0.255, 0.252, 0.260)],
         LEATHER, segs=18, sub=1, e=2.0, bottom=-0.17, top=0.27)
    for y, r in ((0.25, 0.260), (0.05, 0.200)):
        sweep(g, [(r * math.cos(a), y, r * math.sin(a)) for a in (i * math.pi / 10 for i in range(20))],
              0.020, IRON if y < 0.2 else LEATHER, segs=5, closed=True, flat=0.6, flat_axis=(1, 0, 1))
    for s in (1, -1):  # side straps up to the knee
        sweep(g, [(0.215 * s, 0.10, 0.0), (0.262 * s, 0.28, 0.0), (0.212 * s, 0.53, 0.0)], 0.024, LEATHER,
              segs=6, flat=0.45, flat_axis=(1, 0, 0))
    sweep(g, [(0, -0.10, 0), (0, -0.34, 0), (0, -0.54, 0), (0, -0.645, 0)], [0.092, 0.076, 0.064, 0.060], WOOD,
          segs=12)
    return g


def build_peg_foot():
    """RightFoot variant: the lower end of the peg with an iron ferrule; same sole height as a foot."""
    g = orc.Geo()
    sweep(g, [(0, 0.150, 0), (0, 0.02, 0), (0, -0.10, 0)], [0.062, 0.058, 0.055], WOOD, segs=12)
    sweep(g, [(0, -0.040, 0), (0, -0.048, 0), (0, -0.146, 0), (0, -0.156, 0)], [0.058, 0.074, 0.080, 0.064], IRON,
          segs=12)
    return g


def build_stump_hand():
    """LeftHand variant: healed wrist stump in a leather cuff with an iron cap."""
    g = orc.Geo()
    tube(g, [(-0.05, 0.100, 0.118, 0.118), (0.05, 0.097, 0.115, 0.115), (0.14, 0.090, 0.105, 0.105)],
         SKIN, segs=18, sub=0, bottom=-0.07, top=0.19)
    tube(g, [(-0.105, 0.102, 0.115, 0.115), (-0.07, 0.128, 0.146, 0.146), (0.075, 0.130, 0.150, 0.150),
             (0.09, 0.120, 0.138, 0.138)], LEATHER, segs=18, sub=0, e=2.0, bottom=-0.112, top=0.096)
    tube(g, [(-0.160, 0.050, 0.050, 0.050), (-0.140, 0.082, 0.085, 0.085), (-0.105, 0.085, 0.090, 0.090)],
         IRON, segs=14, sub=0, bottom=-0.165, top=-0.095)
    return g


def hook_point(deg):
    """Point on the hook's bend; 0 is the end of the shank."""
    a = math.radians(deg)
    return Vector((0, -0.35 - 0.140 * math.sin(a), -0.120 + 0.130 * math.cos(a)))


def build_hook():
    """Iron hook, LeftHand space (welded to the stump hand); the point curves up to the front."""
    g = orc.Geo()
    sweep(g, [(0, -0.14, 0), (0, -0.24, 0), (0, -0.35, 0.01)], [0.052, 0.036, 0.036], IRON, segs=10)
    pts = [hook_point(i * 19.0) for i in range(13)]
    radii = [0.036 if i < 8 else 0.036 * (13 - i) / 5.5 for i in range(13)]
    sweep(g, pts, radii, IRON, segs=10)
    return g


def build_belly():
    """Belly shell for the fat body type, UpperTorso space (welded to UpperTorso)."""
    g = orc.Geo()
    tube(g, [(-1.04, 0.500, 0.330, 0.200), (-0.92, 0.660, 0.560, 0.330), (-0.66, 0.710, 0.690, 0.380),
             (-0.40, 0.695, 0.635, 0.380), (-0.14, 0.650, 0.490, 0.360), (0.06, 0.500, 0.370, 0.270)],
         SKIN, segs=22, sub=1, e=2.1, bottom=-1.07, top=0.11,
         deform=lambda p: Vector((p.x, p.y, p.z + (0.06 * bump(p, 0.0, -0.66, 0.05, 0.05) if p.z < 0 else 0))))
    return g


# --------------------------------------------------------------------------- body definition
BASE_BUILDERS = {
    "UpperTorso": (build_upper_torso, False), "LowerTorso": (build_lower_torso, False),
    "LeftUpperArm": (build_upper_arm, False), "LeftLowerArm": (build_lower_arm, False),
    "LeftHand": (build_hand, False),
    "RightUpperArm": (build_upper_arm, True), "RightLowerArm": (build_lower_arm, True),
    "RightHand": (build_hand, True),
    "LeftUpperLeg": (build_upper_leg, False), "LeftLowerLeg": (build_lower_leg, False),
    "LeftFoot": (build_foot, False),
    "RightUpperLeg": (build_upper_leg, True), "RightLowerLeg": (build_lower_leg, True),
    "RightFoot": (build_foot, True),
}
HEADS = ["plain", "broken-nose", "scar", "missing-tooth", "missing-ear", "stubble", "beard"]


def head_name(kind):
    return PREFIX + "Head" + ("" if kind == "plain" else "_" + "".join(w.title() for w in kind.split("-")))


# name -> (builder, R15 host part)
VARIANTS = {**{head_name(k): ((lambda k=k: build_head(k)), "Head") for k in HEADS},
            PREFIX + "RightLowerLeg_Peg": (build_peg_lower_leg, "RightLowerLeg"),
            PREFIX + "RightFoot_Peg": (build_peg_foot, "RightFoot"),
            PREFIX + "LeftHand_Stump": (build_stump_hand, "LeftHand")}
ADDONS = {PREFIX + "Hook_Left": (build_hook, "LeftHand"), PREFIX + "Belly_Shell": (build_belly, "UpperTorso")}


def groups(torso, arms, hands, legs, feet, head):
    """Hands take the arm's X/Z and feet the leg's, so no section step appears at wrist or ankle."""
    hands = (arms[0], hands[1], arms[2])
    feet = (legs[0], feet[1], legs[2])
    out = {}
    for p in PARTS:
        for key, val in (("Torso", torso), ("Arm", arms), ("Hand", hands), ("Leg", legs), ("Foot", feet),
                         ("Head", head)):
            if p.endswith(key):
                out[p] = val
    return out


HEAD = 0.90  # all heads, with hair and hats, are worn 10 % smaller than modelled (less doll-like)


def heads(x, y, z):
    return tuple(round(HEAD * v, 4) for v in (x, y, z))


BODY_TYPES = {
    "reference": groups((1, 1, 1), (1, 1, 1), (1, 1, 1), (1, 1, 1), (1, 1, 1), heads(1, 1, 1)),
    "thin": groups((0.83, 1.0, 0.76), (0.80, 1.0, 0.80), (0.88, 0.95, 0.88), (0.82, 1.0, 0.80),
                   (0.88, 0.95, 0.92), heads(0.94, 0.98, 0.95)),
    "lean": groups((0.92, 1.0, 0.88), (0.90, 1.0, 0.90), (0.95, 1.0, 0.95), (0.91, 1.0, 0.90),
                   (0.94, 1.0, 0.96), heads(0.97, 1.0, 0.98)),
    "strong": groups((1.12, 1.02, 1.14), (1.24, 1.0, 1.24), (1.14, 1.08, 1.14), (1.12, 1.0, 1.15),
                     (1.08, 1.0, 1.04), heads(1.03, 1.0, 1.03)),
    "fat": groups((1.12, 1.0, 1.18), (1.20, 0.98, 1.20), (1.12, 1.0, 1.12), (1.15, 0.96, 1.18),
                  (1.10, 1.0, 1.02), heads(1.07, 0.99, 1.05)),
    "short": groups((0.95, 0.85, 0.94), (0.95, 0.85, 0.95), (0.92, 0.92, 0.92), (0.95, 0.80, 0.95),
                    (0.92, 0.90, 0.90), heads(1.0, 0.98, 1.0)),
    "tall": groups((0.95, 1.10, 0.92), (0.94, 1.13, 0.94), (0.98, 1.08, 0.98), (0.95, 1.17, 0.94),
                   (0.96, 1.05, 1.03), heads(0.98, 1.0, 0.99)),
}
# Second test pose: both arms raised sideways above the shoulders.
RAISED_POSE = {"LeftShoulder": (0, 0, -125), "RightShoulder": (0, 0, 125), "LeftElbow": (15, 0, 0),
               "RightElbow": (15, 0, 0)}
UNSCALED = {p: (1.0, 1.0, 1.0) for p in PARTS}


def bbox(verts):
    lo = Vector(tuple(min(v[i] for v in verts) for i in range(3)))
    hi = Vector(tuple(max(v[i] for v in verts) for i in range(3)))
    return lo, hi


def recentre(geo):
    """Move the mesh origin to the bounding-box centre without any scaling; returns (size, centre)."""
    lo, hi = bbox(geo.verts)
    c = (lo + hi) / 2
    geo.verts = [v - c for v in geo.verts]
    return hi - lo, c


# Bare limbs whose outline ends on a joint: (attachments where the two parts share one section)
JOINT_SHADING = {"UpperArm": ("Elbow",), "LowerArm": ("Elbow", "Wrist"), "Hand": ("Wrist",),
                 "UpperLeg": ("Knee",), "LowerLeg": ("Knee", "Ankle"), "Foot": ("Ankle",),
                 "UpperTorso": ("Waist",), "LowerTorso": ("Waist",)}


def make_mesh(name, item):
    """orc.make_mesh, then level the normals of bare limbs at their joints so both parts shade alike there."""
    me = orc.make_mesh(name, item["geo"])
    if not item.get("limb"):
        return me
    part = item["host"]
    side = "Left" if part.startswith("Left") else "Right" if part.startswith("Right") else ""
    heights = [att(part, f"{side}{j}RigAttachment").y - item["centre"].y
               for j in JOINT_SHADING[part.removeprefix(side)]]
    normals = []
    for v, n in zip(me.vertices, me.vertex_normals):
        d = min(abs(v.co.z / cc.STUD_M - h) for h in heights)  # Blender Z (metres) is the part's Y
        full, gone = (0.16, 0.24) if JOINT_SHADING[part.removeprefix(side)] == ("Waist",) else (0.03, 0.16)
        k = max(0.0, min(1.0, (gone - d) / (gone - full)))
        normals.append(Vector((n.vector.x, n.vector.y, n.vector.z * (1 - k * k * (3 - 2 * k)))).normalized())
    me.normals_split_custom_set_from_vertices(normals)
    return me


def make_geos():
    """name -> {geo (own-centre studs), size, centre (offset from the reference part centre), host, fit}."""
    items = {}
    for part, (fn, mirror) in BASE_BUILDERS.items():
        g = fn()
        if mirror:
            g = g.mirrored_x()
        size, centre = recentre(g)
        items[PREFIX + part] = {"geo": g, "size": size, "centre": centre, "host": part,
                               "limb": True}
    for name, (fn, host) in {**VARIANTS, **ADDONS}.items():
        g = fn()
        size, centre = recentre(g)
        items[name] = {"geo": g, "size": size, "centre": centre, "host": host}
    return items


# --------------------------------------------------------------------------- assembly
def pivot_of(items, name, attachment, scale):
    """Attachment of mesh `name`, relative to its centre, under the scale table: the pivot assemble() uses."""
    part = items[name]["host"]
    rel = att(part, attachment) - items[name]["centre"]
    return Vector(tuple(rel[i] * scale[part][i] for i in range(3)))


def assemble(items, body="reference", swaps=(), addons=(), pose=None):
    """Pose one character. swaps: variant names replacing their host part; returns (name, world CFrame,
    stud verts, scale) per piece and the part CFrames. body None = the unscaled library meshes."""
    scale = BODY_TYPES[body] if body else UNSCALED
    names = {p: PREFIX + p for p in PARTS}
    names["Head"] = head_name("plain")
    for n in swaps:
        names[items[n]["host"]] = n

    def pivot(part, a):
        return pivot_of(items, names[part], a, scale)

    cf = {"LowerTorso": Matrix.Identity(4)}
    for joint, p0, p1, a in orc.JOINTS:
        t = orc.rot4((pose or {}).get(joint, (0, 0, 0)))
        cf[p1] = cf[p0] @ orc.translation(pivot(p0, a)) @ t @ orc.translation(pivot(p1, a)).inverted()
    pieces = []
    for part in PARTS:
        s = scale[part]
        verts = [Vector((v.x * s[0], v.y * s[1], v.z * s[2])) for v in items[names[part]]["geo"].verts]
        pieces.append((names[part], cf[part], verts, s))
    for n in addons:
        item = items[n]
        host = item["host"]
        s = scale[host]
        rel = item["centre"] - items[names[host]]["centre"]
        m = cf[host] @ orc.translation(tuple(rel[i] * s[i] for i in range(3)))
        pieces.append((n, m, [Vector((v.x * s[0], v.y * s[1], v.z * s[2])) for v in item["geo"].verts], s))
    low = min((m @ v).y for _n, m, verts, _s in pieces for v in verts)
    lift = orc.translation((0, -low, 0))
    return [(n, lift @ m, verts, s) for n, m, verts, s in pieces], {p: lift @ m for p, m in cf.items()}


def add_character(objs, pieces, label, x=0.0, tone=None):
    """Linked copies of the library meshes in a new preview collection (x in Blender metres)."""
    col = bpy.data.collections.new(f"PREVIEW | {label}")
    bpy.context.scene.collection.children.link(col)
    for name, m, _verts, s in pieces:
        o = bpy.data.objects.new(f"{label} | {name}", objs[name].data)
        col.objects.link(o)
        o.matrix_world = (Matrix.Translation((x, 0, 0)) @ orc.blender_matrix(m)
                          @ Matrix.Diagonal((s[0], s[2], s[1], 1.0)))  # Blender axes: (X, Z, Y)
        if tone:
            for slot in o.material_slots:
                if slot.material and slot.material.name in (SKIN, STUBBLE):
                    swapped = f"{slot.material.name}_{tone.title()}"
                    slot.link = "OBJECT"
                    slot.material = cc.material(swapped)
    return col


# --------------------------------------------------------------------------- build, QA, specs
def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    items = make_geos()
    weather_heads(items)
    library = bpy.data.collections.new(LIBRARY)
    scene.collection.children.link(library)
    _pieces, cf = assemble(items, None)
    objs = {}
    extra = 0
    for name, item in items.items():
        col = bpy.data.collections.new(f"BODY | {name}")
        library.children.link(col)
        root = bpy.data.objects.new(f"ROOT | {name}", None)
        root.empty_display_type = "ARROWS"
        root.empty_display_size = 0.08
        # cf is the frame of the base mesh centre
        m = cf[item["host"]] @ orc.translation(item["centre"] - items[PREFIX + item["host"]]["centre"])
        if name != PREFIX + item["host"] and name != head_name("plain"):
            extra += 1  # variants stand in a row beside the base body
            m = orc.translation((4.0 + 1.6 * extra, 0, 0)) @ m
        root.matrix_world = orc.blender_matrix(m)
        col.objects.link(root)
        obj = bpy.data.objects.new(name, make_mesh(name, item))
        col.objects.link(obj)
        obj.parent = root
        obj.matrix_parent_inverse = Matrix.Identity(4)
        root["eldoria_r15_part"] = item["host"]
        root["eldoria_size_studs"] = [round(v, 4) for v in item["size"]]
        root["eldoria_centre_studs"] = [round(v, 4) for v in item["centre"]]
        objs[name] = obj
    return items, objs


def seam_probe(items, body):
    """orc.seam_probe for a scaled human body: shortest covered depth (studs) from the pivot outward round the
    bend, per joint and pose. {joint: {standing, bent[, raised]}}"""
    scale = BODY_TYPES[body]
    solids = {}
    for part in PARTS:
        src = items[PREFIX + part]["geo"]
        g = orc.Geo()
        g.verts = [Vector(tuple(v[i] * scale[part][i] for i in range(3))) for v in src.verts]
        g.faces, g.islands = src.faces, src.islands
        solids[part] = orc.Solid(g)
    out = {}
    for label, pose, bends in (("standing", None, orc.BENT_POSE), ("bent", orc.BENT_POSE, orc.BENT_POSE),
                               ("raised", RAISED_POSE, RAISED_POSE)):
        cf = assemble(items, body, pose=pose)[1]
        for joint, p0, p1, a in orc.JOINTS:
            rot = bends.get(joint)
            if not rot:
                continue
            axis = Vector((1, 0, 0)) if rot[0] else Vector((0, 0, 1))
            m0, m1 = cf[p0], cf[p1]
            rel = att(p1, a) - items[PREFIX + p1]["centre"]
            pivot = m1 @ Vector(tuple(rel[i] * scale[p1][i] for i in range(3)))
            up = (m0.to_3x3() @ Vector((0, 1, 0))).normalized()
            down = (m1.to_3x3() @ Vector((0, -1, 0))).normalized()
            ax = (m0.to_3x3() @ axis).normalized()
            outer = -(up + down)
            if outer.length < 1e-6:
                outer = ax.cross(up) * (-1 if rot[0] < 0 or rot[2] < 0 else 1)
            outer = (outer - ax * outer.dot(ax)).normalized()
            depths = []
            for ang in range(-50, 51, 10):
                d = Matrix.Rotation(math.radians(ang), 3, ax) @ outer
                depth = 0.0
                while depth < 1.2 and orc.union_inside(pivot + d * (depth + 0.01), cf, solids):
                    depth += 0.01
                depths.append(round(depth, 2))
            out.setdefault(joint, {})[label] = {"minDepth": min(depths), "depths": depths}
    return out


# joint -> (parent part, child part, attachment, lowest, highest height about the pivot that is checked)
SECTION_JOINTS = [(f"{side}{joint}", side + a, side + b, f"{side}{joint}RigAttachment", lo, hi)
                  for side in ("Left", "Right")
                  for joint, a, b, lo, hi in (("Elbow", "UpperArm", "LowerArm", -0.10, 0.10),
                                              ("Wrist", "LowerArm", "Hand", -0.01, 0.08),
                                              ("Knee", "UpperLeg", "LowerLeg", -0.10, 0.10),
                                              ("Ankle", "LowerLeg", "Foot", -0.01, 0.09))]
MAX_SECTION_STEP = 0.022  # studs of outline radius change between samples 0.02 apart


def section_steps(worlds, cf, pivots):
    """Ring check on the standing pose. worlds: part -> (world verts, faces); pivots: joint -> world point.
    Outline radius of parent and child together round the joint, sampled every 0.02 studs of height; returns the
    largest jump per joint (a ledge or ring), in studs."""
    out = {}
    for joint, a, b, _att, lo, hi in SECTION_JOINTS:
        trees = [orc.BVHTree.FromPolygons(*worlds[p]) for p in (a, b)]
        worst = 0.0
        for k in range(16):
            d = Vector((math.cos(k * math.pi / 8), 0.0, math.sin(k * math.pi / 8)))
            last = None
            for i in range(round((hi - lo) / 0.02) + 1):
                origin = pivots[joint] + Vector((0.0, lo + 0.02 * i, 0.0)) + d * 0.7
                hits = [h[3] for h in (t.ray_cast(origin, -d, 0.7) for t in trees) if h[0] is not None]
                r = 0.7 - min(hits) if hits else 0.0
                if last is not None:
                    worst = max(worst, abs(r - last))
                last = r
        out[joint] = round(worst, 3)
    return out


def section_probe(items, body, names=None, swaps=()):
    """section_steps of one assembled body type."""
    pieces, cf = assemble(items, body, swaps=swaps)
    names = names or {items[n]["host"]: n for n, *_ in pieces}
    scale = BODY_TYPES[body]
    worlds = {items[n]["host"]: ([m @ v for v in verts], items[n]["geo"].faces) for n, m, verts, _s in pieces
              if names.get(items[n]["host"]) == n}
    pivots = {}
    for joint, _a, child, attachment, _lo, _hi in SECTION_JOINTS:
        rel = att(child, attachment) - items[names[child]]["centre"]
        pivots[joint] = cf[child] @ Vector(tuple(rel[i] * scale[child][i] for i in range(3)))
    return section_steps(worlds, cf, pivots)


def qa(items, objs):
    report = {"meshes": {}, "errors": [], "warnings": []}
    bpy.context.view_layer.update()
    for name, item in items.items():
        r = cc.qa_mesh(objs[name], max_tris=head_budget(item) if item["host"] == "Head" else MAX_PART_TRIS)
        lo, hi = bbox([orc.to_roblox(v.co) for v in objs[name].data.vertices])
        for i, axis in enumerate("XYZ"):
            if abs(hi[i] - lo[i] - item["size"][i]) > TOL or abs(hi[i] + lo[i]) > TOL:
                report["errors"].append(f"{name}: bbox {axis} does not match size / origin")
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
        for mname in r["material_names"]:
            if not mname.startswith(PREFIX):
                report["errors"].append(f"{name}: foreign material {mname}")
        report["meshes"][name] = r
    for part in PARTS:
        if part.endswith(("Arm", "Leg", "Foot")) and abs(items[PREFIX + part]["centre"].y) > 0.001:
            report["errors"].append(f"{part}: centre.y {items[PREFIX + part]['centre'].y:.4f} is not 0")
    base = items[head_name("plain")]
    for kind in HEADS[1:]:
        h = items[head_name(kind)]
        if (h["size"] - base["size"]).length > 0.0005 or (h["centre"] - base["centre"]).length > 0.0005:
            report["errors"].append(f"head {kind}: box differs from the plain head "
                                    f"(size {tuple(round(v, 3) for v in h['size'])}, "
                                    f"centre {tuple(round(v, 3) for v in h['centre'])})")
    combos = {"reference": [head_name("plain") if p == "Head" else PREFIX + p for p in PARTS]}
    biggest_head = max((head_name(k) for k in HEADS), key=lambda n: report["meshes"][n]["triangles"])
    combos["largestHead"] = [biggest_head if p == "Head" else PREFIX + p for p in PARTS]
    report["bodyTriangles"] = {k: sum(report["meshes"][n]["triangles"] for n in v) for k, v in combos.items()}
    fat = report["bodyTriangles"]["largestHead"] + report["meshes"][PREFIX + "Belly_Shell"]["triangles"]
    report["bodyTriangles"]["largestHeadWithBelly"] = fat
    for k, v in report["bodyTriangles"].items():
        if v > MAX_BODY_TRIS:
            report["errors"].append(f"{k}: {v} tris > {MAX_BODY_TRIS}")
    # Joint balls and seam probe on the reference body.
    solids = {p: orc.Solid(items[head_name("plain") if p == "Head" else PREFIX + p]["geo"]) for p in PARTS}
    balls = []
    for part, attachment, radius, xs, mode in JOINT_BALLS:
        centre = items[head_name("plain") if part == "Head" else PREFIX + part]["centre"]
        c = att(part, attachment) - centre
        outside = total = 0
        for d in orc.sphere_points():
            if mode.startswith("half") and d["XYZ".index(mode[5])] * (1 if mode[4] == "+" else -1) < 0.05:
                continue
            total += 1
            outside += not solids[part].inside(c + Vector((d.x * radius * xs, d.y * radius, d.z * radius)))
        balls.append({"part": part, "attachment": attachment, "radius": radius, "mode": mode, "samples": total,
                      "outside": outside})
        if outside:
            (report["errors"] if mode == "full" else report["warnings"]).append(
                f"{part}: joint ball at {attachment} uncovered {outside}/{total}")
    report["jointBalls"] = balls
    report["sectionSteps"] = {body: section_probe(items, body) for body in BODY_TYPES}
    for body, row in report["sectionSteps"].items():
        report["errors"] += [f"{body}: section step at {j} {v} > {MAX_SECTION_STEP}" for j, v in row.items()
                             if v > MAX_SECTION_STEP]
    report["seamProbe"] = {body: seam_probe(items, body) for body in BODY_TYPES}
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        report["errors"].append("absolute paths stored")
    return report


def specs(items, report, specs_dir):
    def rnd(v):
        return [round(x + 0.0, 4) for x in v]

    meshes = []
    for name, item in items.items():
        host = item["host"]
        r = report["meshes"][name]
        entry = {"name": name, "r15Part": host,
                 "kind": "addon" if name in ADDONS else
                 "base" if name in (PREFIX + host, head_name("plain")) else "variant",
                 "sizeStuds": rnd(item["size"]), "centreInReferencePartStuds": rnd(item["centre"]),
                 "triangles": r["triangles"], "materials": r["material_names"]}
        if name not in ADDONS:
            entry["rigAttachments"] = {k: rnd(att(host, k)) for k in RIG["parts"][host]["attachments"] if "Rig" in k}
        meshes.append(entry)
    hook = items[PREFIX + "Hook_Left"]
    tip = hook_point(12 * 19.0)
    cc.write_json(Path(specs_dir) / f"{KIT_ID}.json", {
        "id": KIT_ID, "category": "character-body", "race": "Human",
        "description": "Modular human body: 15 R15-named meshes, head/injury variants, body-type scale table. "
                       "DRAFT generator output, unverified in Studio; adoption gated by CHARACTER-PIPELINE "
                       "decision 2.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/human_body.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "referenceRig": orc.RIG_REL,
        "units": {"studM": cc.STUD_M, "specs": "studs, Roblox axes (X wide, Y up, Z depth, front -Z, left -X)"},
        "rigPivotOffsets": {"note": "human-only, added to the reference rig attachments; rigAttachments below "
                                    "already include them; joint names, order and unrotated frames stay R15",
                            "offsets": {f"{p}.{k}": rnd(o) for (p, k), o in PIVOT_OFFSETS.items()}},
        "meshOrigin": "bounding-box centre; every mesh declares its own sizeStuds and centre (never stretched "
                      "to the reference box)",
        "frame": "reference part frame (origin = centre of the reference part box): centreInReferencePartStuds, "
                 "rigAttachments and points are all given in it",
        "colouring": "by material only",
        "skinTonesSrgb": {k: list(v) for k, v in SKIN_TONES.items()},
        "stubbleTonesSrgb": {k: list(v) for k, v in STUBBLE_TONES.items()},  # Human_Stubble follows the skin tone
        "bodyTypes": {
            name: {"usage": "NPC/preview draft",
                   "addons": [PREFIX + "Belly_Shell"] if name == "fat" else [],
                   "scaleXYZ": {p: list(table[p]) for p in PARTS}}
            for name, table in BODY_TYPES.items()},
        "scaleRule": "runtime sets Size and re-expresses attachments: unverified. Intended: MeshPart Size = "
                     "sizeStuds * scaleXYZ; attachment in the part = (rigAttachment - centre) * scaleXYZ; "
                     "addon offset = (addon centre - host centre) * scaleXYZ",
        "points": {
            "leftGrip": {"part": "LeftHand", "position": RIG["parts"]["LeftHand"]["attachments"]
                         ["LeftGripAttachment"]},
            "rightGrip": {"part": "RightHand", "position": RIG["parts"]["RightHand"]["attachments"]
                          ["RightGripAttachment"]},
            "leftFistCentre": {"part": "LeftHand", "position": rnd(items[PREFIX + "LeftHand"]["centre"])},
            "rightFistCentre": {"part": "RightHand", "position": rnd(items[PREFIX + "RightHand"]["centre"])},
            "leftHookCentre": {"part": "LeftHand", "position": rnd(hook["centre"])},
            "leftHookTip": {"part": "LeftHand", "position": rnd(tip)},
        },
        "budgets": {"maxTrianglesPerPart": MAX_PART_TRIS, "maxTrianglesPerHeadPart": MAX_HEAD_TRIS,
                    "maxTrianglesWeatheredHead": MAX_WEATHERED_HEAD_TRIS, "maxTrianglesBody": MAX_BODY_TRIS,
                    "note": "project targets, not verified Roblox limits"},
        "bodyTriangles": report["bodyTriangles"], "bentTestPoseDegrees": orc.BENT_POSE,
        "raisedTestPoseDegrees": RAISED_POSE,
        "jointBalls": report["jointBalls"], "sectionSteps": report["sectionSteps"], "seamProbe": report["seamProbe"], "meshes": meshes,
        "unverified": ["Studio import / ApplyMesh", "seams in real animations", "body-type scaling in Studio",
                       "runtime sets Size and re-expresses attachments",
                       "welding of hook and belly", "accessory fit", "hitbox", "Roblox limits and moderation"],
    })


# --------------------------------------------------------------------------- renders
def render(items, objs, out_dir, threads):
    out = Path(out_dir)
    files = []

    def shot(cols, prefix, views, res, margin=1.08, lo=None, hi=None):
        orc.set_visible({c.name for c in cols})
        bpy.context.view_layer.update()
        if lo is None:
            boxes = [orc.world_bounds(c) for c in cols]
            lo = Vector(tuple(min(b[0][i] for b in boxes) for i in range(3)))
            hi = Vector(tuple(max(b[1][i] for b in boxes) for i in range(3)))
        files.extend(cc.render_views(out, prefix, lo, hi, views=views, resolution=res, threads=threads,
                                     samples=24, margin=margin))

    base = add_character(objs, assemble(items)[0], "base")
    shot([base], "base-", ("front", "side", "back", "three-quarter"), (640, 800))
    bent = add_character(objs, assemble(items, pose=orc.BENT_POSE)[0], "bent")
    shot([bent], "bent-", ("front", "side", "three-quarter", "back"), (700, 700))

    raised = add_character(objs, assemble(items, pose=RAISED_POSE)[0], "raised")
    shot([raised], "raised-", ("front", "three-quarter", "back"), (700, 700))

    line = []
    tones = ["medium", "fair", "tan", "brown", "dark", "medium", "fair"]
    heads = ["plain", "stubble", "scar", "beard", "broken-nose", "missing-tooth", "missing-ear"]
    for i, body in enumerate(BODY_TYPES):
        pieces = assemble(items, body, swaps=[head_name(heads[i])],
                          addons=[PREFIX + "Belly_Shell"] if body == "fat" else [])[0]
        line.append(add_character(objs, pieces, f"type-{body}", x=(i - 3) * 1.35, tone=tones[i]))
    shot(line, "lineup-", ("front",), (1800, 620), margin=1.03)
    shot(line, "lineup-", ("three-quarter",), (1800, 800), margin=1.03)

    # Head grid: 4 + 3.
    faces = []
    for i, kind in enumerate(HEADS):
        col = bpy.data.collections.new(f"PREVIEW | face-{kind}")
        bpy.context.scene.collection.children.link(col)
        o = bpy.data.objects.new(f"face-{kind}", objs[head_name(kind)].data)
        col.objects.link(o)
        o.location = ((i % 4) * 0.40, 0, -(i // 4) * 0.40)
        faces.append(col)
    shot(faces, "heads-", ("front", "three-quarter", "left-three-quarter"), (1600, 800), margin=1.04)
    shot([faces[0]], "head-plain-", ("side",), (500, 500), margin=1.1)

    hurt = add_character(objs, assemble(items, "lean", swaps=[
        head_name("scar"), PREFIX + "RightLowerLeg_Peg", PREFIX + "RightFoot_Peg", PREFIX + "LeftHand_Stump"],
        addons=[PREFIX + "Hook_Left"])[0], "injured", tone="tan")
    shot([hurt], "injured-", ("front", "three-quarter"), (640, 800))
    s = cc.STUD_M
    shot([hurt], "closeup-peg-", ("front", "three-quarter"), (600, 600), margin=1.0,
         lo=Vector((-1.0 * s, -0.5 * s, 0.0)), hi=Vector((0.1 * s, 0.5 * s, 1.9 * s)))
    shot([hurt], "closeup-hook-", ("front", "left-three-quarter", "three-quarter"), (600, 600), margin=1.0,
         lo=Vector((0.55 * s, -0.5 * s, 1.3 * s)), hi=Vector((1.65 * s, 0.5 * s, 2.7 * s)))
    return files


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="human_body.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--report", default=None, help="QA report JSON path")
    p.add_argument("--threads", type=int, default=8)
    args = p.parse_args(argv)
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    items, objs = build()
    report = qa(items, objs)
    for name, item in items.items():
        r = report["meshes"][name]
        print(f"QA {name:32s} tris={r['triangles']:5d} size={[round(v, 3) for v in item['size']]} "
              f"centre={[round(v, 3) for v in item['centre']]}")
    print("BODY", report["bodyTriangles"])
    for body, row in report["sectionSteps"].items():
        print("STEP", body, row)
    for body, joints in report["seamProbe"].items():
        for j, row in joints.items():
            print(f"SEAM {body:10s} {j:14s} " + " ".join(f"{k}={v['minDepth']}" for k, v in row.items()))
    for w in report["warnings"]:
        print("WARN", w)
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        print("ERRORS", "; ".join(report["errors"]))
        if not args.render or out == (REPO / SOURCE_REL).resolve():
            raise SystemExit("QA failed")
    else:
        bpy.context.scene.render.filepath = "//"
        out.parent.mkdir(parents=True, exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
        print(f"SAVED {out}")
        specs(items, report, args.specs)
    if args.render:
        for f in render(items, objs, str(Path(args.render).resolve()), args.threads):
            print("RENDER", f)


if __name__ == "__main__":
    main()
