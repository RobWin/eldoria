"""Race-agnostic parametric hand generator (Eldoria), first parameter set: ORC (big, chunky).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/hands.py -- \
    [--out assets/source/eldoria-orc-hands-v2.blend] [--render assets/previews/orc-hands-v2] \
    [--race orc|elf|dwarf] [--sheets] [--report FILE] [--threads N] [--no-render]

  --race   which preset to build and save (default orc; elf/dwarf default to assets/source/eldoria-<race>-hands-v1.blend,
           an existing output file is never overwritten). Only orc renders the old-vs-new sheets.
  --sheets render the ORK/ELF/ZWERG comparison sheets (fist, grip with handle, open) at one shared scale into
           --render (default assets/previews/race-hands-v1); saves no .blend; exits non-zero if any race has QA errors
           (the sheets are written first so the failure can be inspected). QA gates all races on proportions, finger wrap,
           handle contact, palm contact and thumb posture.

What it makes: one RIGHT hand per pose (fist, grip, open) plus its mirrored LEFT hand. Each hand is ONE
closed skin island (palm + wrist collar + fingers + thumb: overlapping solids fused by voxel remesh, then
decimated to about 1650 tris; no booleans) plus separate closed claw islands. The palm is the fused
envelope of one metacarpal ray per finger; the knuckle row is straight and slanted so the handle crosses
the palm diagonally; the thumb has its own root next to the wrist (see GRIP below).

Geometry is built in the "grip frame" G (studs): origin = Grip attachment, z' = the handle axis,
x = hand X, y' = z' x x. It is then rotated into the R15 hand-part frame H (X wide, Y up the forearm,
Z depth, front = -Z), which orc_body.py also uses; Blender (x, y, z) = 0.28 * (-X, Z, Y).

GRIP axis (src/shared/Eldoria/WeaponGrips.luau): Tool.Grip = Rx(pitch), Handle = Hand * Rx(-90) * Grip^-1
=> Handle rotation Rx(-90 - pitch) = Rx(-20) for sword/axe/hammer/dagger (pitch -70); the weapon's long
axis is the Handle Z axis = hand-local (0, sin20, cos20) = (0, 0.342, 0.940), through the Grip attachment
(0, -0.158, 0) (gripPosZ only slides the weapon along that line). So the axis is about +-Z, 20 deg
out of the hand's XZ plane. Index finger and thumb sit at -Z, the palm faces inward (right hand: -X).

Hands do NOT fit the R15 hand box (0.984 x 0.316 x 1.028): curled fingers hang below it. The mesh bbox
is centred on the origin (the orc_body convention); the offset to the rig frame is recorded so the
Wrist/Grip attachments can be compensated: attachment_in_mesh_frame = rig_attachment - bbox_centre.
Deterministic, no randomness. DRAFT trial art, not Studio-verified.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import mathutils.geometry
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import orc_body as ob  # noqa: E402  (read-only reuse: skin/nail materials, axes, old hand, joint-ball QA)

REPO = HERE.parents[2]
SOURCE_REL = "assets/source/eldoria-orc-hands-v2.blend"
PREVIEW_REL = "assets/previews/orc-hands-v2"
MAX_HAND_TRIS = 2000
PREFIX = "Orc_Hand_"
SHEETS_REL = "assets/previews/race-hands-v1"
MIN_GRIP_WRAP_DEG = 150.0   # grip enclosure: every finger must wrap at least this far around the handle axis

cc.PALETTE.update({"Hands_Handle": ((150, 104, 58), 0.0, 0.7), "Hands_Label": ((255, 255, 255), 0.0, 1.0),
                   # elf skin = Elf_Skin of elf.py (copied, elf.py runs main() on import); dwarf: ruddy, own choice
                   "Elf_Hand_Skin": ((234, 202, 172), 0.0, 0.7),
                   "Dwarf_Hand_Skin": ((200, 132, 106), 0.0, 0.7)})
HANDLE_MAT = "Hands_Handle"

# --------------------------------------------------------------------------- rig numbers (read, not typed)
WRIST = ob.att("RightHand", "RightWristRigAttachment")      # (0, 0.132, 0)
GRIP = ob.att("RightHand", "RightGripAttachment")           # (0, -0.158, 0)
HAND_BOX = ob.part_size("RightHand")                        # 0.984 x 0.316 x 1.028
PITCH_DEG = -70.0                                           # WeaponGrips sword/axe/hammer/dagger
TILT = math.radians(-90.0 - PITCH_DEG) * -1.0               # 20 deg: Handle rot = Rx(-90 - pitch) = Rx(-20)
E_Y = Vector((0.0, math.cos(TILT), -math.sin(TILT)))        # grip frame y' in hand coords
E_Z = Vector((0.0, math.sin(TILT), math.cos(TILT)))         # grip frame z' = handle axis in hand coords
ARM_END_RADII = (0.36, 0.32)                                # lower arm ring just above the wrist (orc_body R(-0.50, ..))
# Lowest point of the hero forearm (bottom pole 0.053 below the wrist pivot before the length scale): hand y 0.084 (orc)
# to 0.11. At and above it a hand with "wrist_end" stays inside wrist_end.
ARM_END_Y = WRIST[1] - 0.048

CLAMP_FADE = 0.06                                           # y span below ARM_END_Y over which clamp_to_wrist fades in

# Human forearm end ring (human_body.py build_lower_arm, last tube ring: half axes X 0.098, Z 0.115). Elf and dwarf
# bodies do not exist: ASSUMPTION = their forearm end is the human ring scaled per race (elf 0.95 slender,
# dwarf 1.12 stocky), and their hands live at human scale (human fist fingers r about 0.055).
HUMAN_ARM_END = (0.098, 0.115)

# --------------------------------------------------------------------------- parameter sets
ORC = {
    "race": "orc",
    "collar": (0.22, 0.27),                          # wrist collar half radii X, Z (tucked into the forearm end)
    "palm_root": 0.115,                              # thickness radius of the palm at the wrist
    "knuckle_y": -0.27, "knuckle_slope": 0.22,       # knuckle row in H: y = knuckle_y + slope * z
    "finger_radii": [0.066, 0.070, 0.066, 0.057],    # index .. little; count = number of fingers
    "finger_gap": 0.030,
    "finger_length": 0.53,                           # base length (index) along the centreline
    "finger_length_mult": [0.94, 1.0, 0.95, 0.84],
    "segment_split": (0.42, 0.31, 0.27),             # proximal, middle, distal share of the length
    "joint_bulge": (0.10, 0.09, 0.07),               # knuckle swelling at MCP, PIP, DIP
    "taper": 0.90,
    "thumb_radius": 0.074, "thumb_segments": (0.22, 0.17, 0.14),
    "claw_length": 0.09, "claw_radius": 0.60,
    "sides": 12, "palm_sides": 20, "voxel": 0.012, "skin_tris": 1650,
    "label": "ORK", "prefix": "Orc_Hand_", "source": SOURCE_REL, "collection": "Eldoria | Orc Hands v2",
    "skin_mat": ob.SKIN, "nail_mat": ob.NAIL,        # claws are made when claw_length is not None
    "gates": {"lengthOverWidth": (0.60, 1.00), "indexOverPalm": (0.90, 1.35)},
    "wrist_ball_r": 0.12, "min_gap_voxels": 2.0,
    # half X, half Z of the carpal block at the arm end, about 0.008 inside the hero forearm end ring (hero_body.py
    # "lowerArm", last row). A preset without it keeps the old collar and wrist ball.
    "wrist_end": (0.248, 0.294),
    # grip underside of the carpal block: gap above the handle channel, depth along the handle (share of the knuckle row),
    # tilt against the handle (deg); values that keep one handle tunnel and the thumb joint seated
    "heel_gap": 0.045,
    # solid under the rear half of the wrist, hanging down both flanks of the handle channel (heel_saddle): depth below
    # the arm end, clearance to the curled fingers in voxels; keeps one handle tunnel
    "saddle": 0.135, "saddle_gap": 3.3,
    # thumb CMC joint per pose in the hand frame H: (x, y, factor of the index slot z); must lie inside the palm solids
    "cmc": {"grip": (0.06, -0.02, 1.0), "fist": (-0.02, -0.02, 0.75), "open": (0.0, -0.06, 0.9)},
}
ELF = dict(
    ORC, race="elf", label="ELF", prefix="Elf_Hand_", source="assets/source/eldoria-elf-hands-v1.blend",
    collection="Eldoria | Elf Hands v1", skin_mat="Elf_Hand_Skin", nail_mat=None, claw_length=None,
    collar=(round(HUMAN_ARM_END[0] * 0.95, 4), round(HUMAN_ARM_END[1] * 0.95, 4)), palm_root=0.058,
    knuckle_y=-0.25, knuckle_slope=0.22,
    finger_radii=[0.037, 0.039, 0.037, 0.032], finger_gap=0.016, finger_length=0.43,
    finger_length_mult=[0.95, 1.0, 0.96, 0.86], segment_split=(0.42, 0.31, 0.27),
    joint_bulge=(0.08, 0.07, 0.05), taper=0.82, thumb_radius=0.042, thumb_segments=(0.17, 0.13, 0.11),
    voxel=0.007, skin_tris=1700, wrist_ball_r=0.075, wrist_end=(0.133, 0.149), tris_scale=1.3, heel_gap=0.015, heel_round=0.045, heel_depth=0.6, heel_tau=20.0, saddle=0.0, flare=1.15, heel_end=0.75, heel_x=0.0, clamp_fade=0.1,
    clamp_c=0.5,
    # thumb root a little further inside the hand: deep enough in the narrower block without a flap beyond the wrist
    cmc=dict(ORC["cmc"], grip=(0.045, -0.02, 0.8)),
    gates={"lengthOverWidth": (1.00, 1.45), "indexOverPalm": (0.90, 1.30)},
)
DWARF = dict(
    ORC, race="dwarf", label="ZWERG", prefix="Dwarf_Hand_", source="assets/source/eldoria-dwarf-hands-v1.blend",
    collection="Eldoria | Dwarf Hands v1", skin_mat="Dwarf_Hand_Skin", nail_mat=None, claw_length=None,
    collar=(round(HUMAN_ARM_END[0] * 1.12, 4), round(HUMAN_ARM_END[1] * 1.12, 4)), palm_root=0.082,
    knuckle_y=-0.25, knuckle_slope=0.22,
    finger_radii=[0.052, 0.055, 0.052, 0.046], finger_gap=0.024, finger_length=0.47,
    finger_length_mult=[0.95, 1.0, 0.96, 0.86], segment_split=(0.40, 0.32, 0.28),
    joint_bulge=(0.12, 0.10, 0.08), taper=0.92, thumb_radius=0.060, thumb_segments=(0.17, 0.13, 0.11),
    voxel=0.009, skin_tris=1700, wrist_ball_r=0.09, wrist_end=(0.223, 0.251), heel_gap=0.022, heel_tau=10.0, saddle=0.16, saddle_gap=2.5,
    cmc={"grip": (0.05, -0.02, 1.0), "fist": (-0.02, -0.02, 0.75), "open": (0.0, -0.06, 0.9)},
    gates={"lengthOverWidth": (0.70, 1.10), "indexOverPalm": (0.90, 1.30)},
)
RACES = {"orc": ORC, "elf": ELF, "dwarf": DWARF}
POSES = {
    # rc = clear radius around the handle axis (studs): palm and fingers lie on it.
    "grip": {"mode": "wrap", "rc": 0.108, "root_x": 0.065, "ring_y": 0.065, "thumb_root_x": 0.08},
    "fist": {"mode": "fist", "root_x": 0.0, "ring_y": 0.02, "knuckle_x": 0.01, "turns_deg": (80, 95, 54),
             "splay_deg": (0.0, 0.0, 0.0, 0.0)},
    "open": {"mode": "open", "root_x": 0.0, "ring_y": 0.02, "knuckle_x": 0.0, "turns_deg": (12, 22, 16),
             # relaxed: gently curled, more towards the little finger
             "turns_by_finger": ((12, 18, 10), (18, 24, 14), (26, 30, 18), (34, 36, 22)),
             "splay_deg": (-6.0, -1.5, 3.0, 8.0)},
}
EXPECT_GENUS = {"grip": 1, "fist": 0, "open": 0}   # grip: the handle passes through the closed hand; others: no tunnel
HANDLES = {"axe (r 0.06)": 0.06, "longsword (r 0.09)": 0.09}   # handle radii to check against the channel


# --------------------------------------------------------------------------- small geometry helpers
def se(c, e):
    return math.copysign(abs(c) ** (2.0 / e), c)


def h2g(p):
    d = Vector(p) - Vector(GRIP)
    return Vector((d.x, d.dot(E_Y), d.dot(E_Z)))


def g2h(p):
    return Vector(GRIP) + Vector((p.x, 0, 0)) + E_Y * p.y + E_Z * p.z


def loft_rings(rings, sides, top_pole, bottom_pole):
    """Closed loft through ring dicts (c, tau, a, b, e); rings ordered top to bottom (grip frame)."""
    verts, faces, loops = [], [], []
    for r in rings:
        tau = math.radians(r["tau"])
        ex, ez = Vector((1, 0, 0)), Vector((0, -math.sin(tau), math.cos(tau)))
        base = len(verts)
        for i in range(sides):
            a = 2 * math.pi * i / sides
            verts.append(Vector(r["c"]) + ex * (r["a"] * se(math.cos(a), r["e"])) +
                         ez * (r["b"] * se(math.sin(a), r["e"])))
        loops.append(list(range(base, base + sides)))
    for a, b in zip(loops, loops[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append([a[i], a[j], b[j], b[i]])
    for pole, loop in ((top_pole, loops[0]), (bottom_pole, loops[-1])):
        p = len(verts)
        verts.append(Vector(pole))
        for i in range(sides):
            faces.append([loop[i], loop[(i + 1) % sides], p])
    return verts, faces


def sweep(pts, radii, sides, end="round", up=Vector((0, 0, 1)), start="round"):
    """Closed tube along pts with per-point radii. Returns (verts, faces); normals fixed later.
    start/end: "round" caps (two shrinking rings and a pole); "point"/"cone" ends are for buried claw tips and bases."""
    n = len(pts)
    tans = [(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized() for i in range(n)]
    u = (up - tans[0] * up.dot(tans[0]))
    if u.length < 1e-4:
        u = Vector((1, 0, 0)) - tans[0] * tans[0].x
    u.normalize()
    verts, faces, loops, frames = [], [], [], []
    prev = tans[0]
    for p, r, t in zip(pts, radii, tans):
        u = prev.rotation_difference(t) @ u
        u = (u - t * u.dot(t)).normalized()
        v = t.cross(u)
        frames.append((u, v))
        base = len(verts)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(p + (u * math.cos(a) + v * math.sin(a)) * r)
        loops.append(list(range(base, base + sides)))
        prev = t
    # rounded start: two shrinking rings behind the first ring and a pole (mirror of the round end)
    u0, v0 = frames[0]
    start = []
    for off, m in ((0.30, 0.82), (0.52, 0.5)) if start == "round" else ():
        base = len(verts)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(pts[0] - tans[0] * radii[0] * off + (u0 * math.cos(a) + v0 * math.sin(a)) * radii[0] * m)
        start.append(list(range(base, base + sides)))
    loops = start[::-1] + loops
    # rounded (or pointed) end: two shrinking rings and a pole; start: a pole just behind the first ring
    t_end, r_end, p_end = tans[-1], radii[-1], pts[-1]
    if end == "round":
        extra = [(p_end + t_end * r_end * 0.30, r_end * 0.82), (p_end + t_end * r_end * 0.52, r_end * 0.5)]
        pole = p_end + t_end * r_end * 0.62
    else:
        extra = []
        pole = p_end + t_end * r_end * 3.0
    u, v = frames[-1]
    for p, r in extra:
        base = len(verts)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(p + (u * math.cos(a) + v * math.sin(a)) * r)
        loops.append(list(range(base, base + sides)))
    for a, b in zip(loops, loops[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append([a[i], a[j], b[j], b[i]])
    for pole_p, loop, rev in ((pts[0] - tans[0] * radii[0] * (0.62 if start == "round" else 0.6), loops[0], True), (pole, loops[-1], False)):
        p = len(verts)
        verts.append(pole_p)
        for i in range(sides):
            j = (i + 1) % sides
            faces.append([loop[j], loop[i], p] if rev else [loop[i], loop[j], p])
    return verts, faces


# --------------------------------------------------------------------------- hand assembly (grip frame)
# Skeleton model: a straight, slanted knuckle row in the rig hand frame H; one metacarpal ray per finger from the
# wrist (their fused envelope IS the palm: thick at the root, thin at the knuckles); fingers from the knuckles;
# a thumb with its own root next to the wrist. In the grip pose the slanted row makes the handle cross the palm
# diagonally, as in a human power grip.
TAN = math.tan(TILT)
THUMB_OPEN_DIRS = ((-0.28, -0.58, -0.76), (-0.20, -0.83, -0.52), (-0.30, -0.92, -0.25))


def knuckle_y(P, z):
    return P["knuckle_y"] + P["knuckle_slope"] * z


def polar(radius, deg, z):
    a = math.radians(deg)
    return Vector((radius * math.cos(a), radius * math.sin(a), z))


def catmull(pts, radii, n=4):
    """Smooth a joint chain (Catmull-Rom), radii linear."""
    out, rr = [], []
    for i in range(len(pts) - 1):
        p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
        for k in range(n):
            t = k / n
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
            rr.append(radii[i] + (radii[i + 1] - radii[i]) * t)
    out.append(pts[-1])
    rr.append(radii[-1])
    return out, rr


def claw_on(P, tip, direction, tip_r):
    if P["claw_length"] is None:
        return None
    cl = P["claw_length"]
    base = tip - direction * 0.02
    cp = [base, base + direction * 0.04, base + direction * (0.04 + cl * 0.45), base + direction * (0.04 + cl * 0.85)]
    cr = [P["claw_radius"] * tip_r * m for m in (1.0, 0.88, 0.60, 0.30)]
    return sweep(cp, cr, 6, end="point", start="cone")


def finger_slot(P, i):
    radii = P["finger_radii"]
    total = sum(2 * r for r in radii) + P["finger_gap"] * (len(radii) - 1)
    return -total / 2 + sum(2 * r + P["finger_gap"] for r in radii[:i]) + radii[i], total


def finger_geometry(P, pose, i):
    """Returns (skin tube, claw or None, info). info holds the knuckle (grip frame) for the metacarpal ray."""
    r0 = P["finger_radii"][i]
    z, _ = finger_slot(P, i)
    length = P["finger_length"] * P["finger_length_mult"][i]
    l1, l2, l3 = [length * f for f in P["segment_split"]]
    bulge = P["joint_bulge"]
    prof = [(-0.04, 1.0), (0.0, 1 + bulge[0]), (l1 * 0.5, 0.88), (l1, 1 + bulge[1]), (l1 + l2 * 0.5, 0.86),
            (l1 + l2, 1 + bulge[2]), (l1 + l2 + l3 * 0.5, 0.88), (length, 0.84)]

    def radius(s):
        m = prof[-1][1]
        for (a, ma), (b, mb) in zip(prof, prof[1:]):
            if s <= b:
                m = ma + (mb - ma) * max(0.0, (s - a) / (b - a))
                break
        return r0 * m * (1.0 - (1.0 - P["taper"]) * max(0.0, min(1.0, s / length)))

    samples = sorted({round(v, 5) for v in [a for a, _ in prof] + [length * k / 12 for k in range(13)]})
    yk = knuckle_y(P, z)
    zg = h2g((0, yk, z)).z
    info = {"z": z, "zg": zg, "radius": r0, "length": length}
    if pose["mode"] == "wrap":
        rc = pose["rc"]
        rf = rc + r0
        yp = (yk - (GRIP[1] + TAN * z)) * math.cos(TILT)
        th0 = math.degrees(math.asin(max(-0.94, min(-0.05, yp / rf))))

        def at(s):          # inner surface stays on the channel, joints swell outwards
            return polar(rc + radius(s), th0 - math.degrees(s / rf), zg)

        knuckle = polar(rc + r0, th0, zg)
        info["th0"] = th0
    else:
        splay = math.radians(pose["splay_deg"][i])
        turns = [math.radians(t) for t in (pose["turns_by_finger"][i] if "turns_by_finger" in pose else pose["turns_deg"])]
        joints = (0.0, l1, l1 + l2)
        width = 0.22 * l1
        k0 = Vector((pose["knuckle_x"], yk, z))
        steps = 80
        path = [k0]
        ds = length / steps
        for n in range(steps):
            s = (n + 0.5) * ds
            phi = -math.pi / 2
            for j, turn in zip(joints, turns):
                a = 0.0 if j == 0.0 else j - width
                phi -= turn * max(0.0, min(1.0, (s - a) / (2 * width)))
            path.append(path[-1] + Vector((math.cos(phi), math.sin(phi), math.tan(splay))) * ds)

        def at(s):
            if s < 0:
                return h2g(k0 + Vector((0, -s, 0)))
            f = min(s / length, 1.0) * steps
            a = int(min(f, steps - 1))
            return h2g(path[a].lerp(path[a + 1], f - a))

        knuckle = h2g(k0)
    pts = [at(s) for s in samples]
    radii = [radius(s) for s in samples]
    skin = sweep(pts, radii, P["sides"])
    direction = (pts[-1] - pts[-2]).normalized()
    nail = None if pose["mode"] == "fist" else claw_on(P, pts[-1], direction, radii[-1])
    wrap = 0.0
    if pose["mode"] == "wrap":
        wrap = (info["th0"] - math.degrees(math.atan2(pts[-1].y, pts[-1].x))) % 360
    info.update({"tip": tuple(round(c, 3) for c in pts[-1]), "measuredWrapDeg": round(wrap, 1),
                 "_tipRadius": radii[-1], "_tip": pts[-1], "_knuckle": knuckle,
                 "_mids": [at(length * f) for f in (0.2, 0.56, 0.86)],
                 "_line": [at(length * k / 10) for k in range(11)],
                 "_path": [at(length * k / 24) for k in range(25)]})
    return skin, nail, info


def _polar_path(a, b, rc, steps, radius_at):
    """Path from a to b bent in polar coordinates about the handle axis (angle, distance, z interpolated), kept at
    axis distance >= rc + radius_at(t) + margin so a web tube can never reach into the handle channel."""
    ta, tb = math.atan2(a.y, a.x), math.atan2(b.y, b.x)
    dt = (tb - ta + math.pi) % (2 * math.pi) - math.pi
    ra, rb = math.hypot(a.x, a.y), math.hypot(b.x, b.y)
    out = []
    for k in range(steps + 1):
        t = k / steps
        rho = max(ra + (rb - ra) * t, rc + radius_at(t) + 0.004)
        out.append(Vector((rho * math.cos(ta + dt * t), rho * math.sin(ta + dt * t), a.z + (b.z - a.z) * t)))
    return out


def _web_fan(P, pose, index, cmc, mcp, rt):
    """Thick rounded web between thumb and index: a fan of tapered tubes from the thumb metacarpal to the WHOLE
    index metacarpal ray (root, vias, knuckle). Adjacent tubes are spaced <= their radius, so no gap or hard edge
    survives the voxel remesh. Grip: each tube is bent round the handle (polar) and stays outside rc + its radius;
    fist/open: straight tubes."""
    rc = pose.get("rc")
    ray, _ = metacarpal_ray(P, pose, index, 0, len(P["finger_radii"]))
    arc = [0.0]
    for q0, q1 in zip(ray, ray[1:]):
        arc.append(arc[-1] + (q1 - q0).length)
    r_thumb, r_ray = 0.62 * rt, 0.50 * rt
    n = max(int(math.ceil(arc[-1] / (0.9 * r_ray))), 3) + 1
    tubes = []
    for k in range(n):
        u = k / (n - 1)
        d = u * arc[-1]
        j = max(i for i in range(len(arc) - 1) if arc[i] <= d)
        b = ray[j].lerp(ray[j + 1], (d - arc[j]) / max(arc[j + 1] - arc[j], 1e-9))
        a = cmc.lerp(mcp, 0.30 + 0.65 * u)
        radius_at = lambda t: r_thumb + (r_ray - r_thumb) * t
        if pose["mode"] == "wrap":
            path = _polar_path(a, b, rc, 6, radius_at)
        else:
            path = [a.lerp(b, i / 6) for i in range(7)]
        tubes.append(sweep(path, [radius_at(i / 6) for i in range(7)], P["sides"]))
    return tubes


def _thumb_seat(cp, cr, fingers):
    """Fist: one short tube from every thumb centreline point to the nearest point of the index centreline, so the
    thumb rests on the finger without a see-through cleft (tunnel) between them."""
    out = []
    for q, rq in zip(cp, cr):
        f, near = min(((f, w) for f in fingers for w in f["_path"]), key=lambda fw: (fw[1] - q).length - fw[0]["radius"])
        out.append(sweep([q, q.lerp(near, 0.5), near], [0.8 * rq, 0.55 * f["radius"], 0.45 * f["radius"]], 8))
    return out


def thumb_geometry(P, pose, index, fingers=()):
    rt = P["thumb_radius"]
    r, z, zg = index["radius"], index["z"], index["zg"]
    lm, lp, ld = P["thumb_segments"]
    s = r + rt
    if pose["mode"] == "wrap":
        rc = pose["rc"]
        # one wide C seen down the staff: CMC low at the heel, MCP and IP both turn the same way, the tip pad
        # presses on the outer side of the curled index finger
        cx, cy, cf = P["cmc"]["grip"]
        pts = [h2g((cx, cy, cf * z)),
               polar(rc + 1.80 * rt, 112.0, zg - 0.70 * s),
               polar(rc + 1.60 * rt, 152.0, zg - 0.70 * s),
               polar(rc + 0.45 * r + 1.28 * rt, 188.0, zg - 0.60 * s)]
    elif pose["mode"] == "fist":
        # lie on the outer face of the curled index finger, measured on its real centreline
        out = min((g2h(q) for q in index["_line"]), key=lambda q: q.x)
        cx, cy, cf = P["cmc"]["fist"]
        cmc = Vector((cx, cy, cf * z))
        mcp = Vector((0.78 * out.x, 0.56 * out.y, z - 0.75 * r - 0.75 * rt))
        ip = Vector((out.x - 0.75 * r - 0.6 * rt, out.y + 0.25 * rt, z - 0.45 * r))
        # the tip follows the finger round its lower curl and stays inside the index slot in z: a tip that reaches
        # over to the middle finger would bridge the slit between them (a see-through window)
        aim = min(index["_path"][4:9], key=lambda w: (g2h(w) - ip).length)
        d = (ip - mcp).normalized() * 0.6 + (g2h(aim) - ip).normalized() * 0.4
        d.z = min(d.z, 0.30 * d.length)
        tip = ip + d.normalized() * ld
        pts = [h2g(q) for q in (cmc, mcp, ip, tip)]
    else:
        # relaxed: starts low at the heel of the palm, hangs forward (palm side) in a soft curve, clear gap to the index
        cx, cy, cf = P["cmc"]["open"]
        joints = [Vector((cx, cy, cf * z))]
        for length, d in zip((lm, lp, ld), THUMB_OPEN_DIRS):
            joints.append(joints[-1] + Vector(d).normalized() * length)
        pts = [h2g(p) for p in joints]
    cmc, mcp, ip, end = pts
    belly = cmc.lerp(mcp, 0.5)
    thenar = sweep([cmc, belly, mcp], [rt * 1.25, rt * 1.15, rt * 1.02], P["sides"])
    web = _web_fan(P, pose, index, cmc, mcp, rt)
    n = 6
    cp_full, _ = catmull([cmc, mcp, ip, end], [1.0] * 4, n=n)
    cp = cp_full[n:]
    jr = [rt * 1.08, rt * 1.08, rt * 0.84]
    cr = []
    for k in range(len(cp)):
        j, t = divmod(k, n)
        t /= n
        if j >= 2:
            j, t = 1, 1.0
        cr.append((jr[j] + (jr[j + 1] - jr[j]) * t) * (1.0 - 0.10 * math.sin(math.pi * t)))
    phalanges = sweep(cp, cr, P["sides"])
    skin = [thenar, phalanges] + web
    if pose["mode"] == "fist":      # the thumb lies on the curled index finger: close the cleft between them
        skin += _thumb_seat(cp, cr, fingers or [index])
    direction = (cp[-1] - cp[-2]).normalized()
    mcp_h, tip_h = g2h(pts[1]), g2h(pts[-1])
    ip_bend = math.degrees((pts[2] - pts[1]).angle(pts[3] - pts[2]))
    seg = [(b_ - a_) for a_, b_ in zip(pts, pts[1:])]
    info = {"tip": tuple(round(c, 3) for c in cp[-1]), "_tipRadius": cr[-1], "_tip": cp[-1],
            "_line": cp, "_cmc": cmc, "_cmcLine": cp_full, "ipBendDeg": round(ip_bend, 1), "tipHandY": round(tip_h.y, 3), "mcpHandY": round(mcp_h.y, 3),
            "segLengths": [round(v.length, 3) for v in seg],
            "_segAnglesDeg": [math.degrees(math.atan2(v.y, v.x)) % 360 for v in seg]}
    if pose["mode"] == "open":      # opening against the index finger (straight down), seen in the Z-Y plane
        d = tip_h - g2h(pts[0])
        info["abductionDeg"] = round(math.degrees(math.atan2(-d.z, -d.y)), 1)
    if pose["mode"] == "wrap":
        info["tipDeg"] = round(math.degrees(math.atan2(pts[-1].y, pts[-1].x)) % 360.0, 1)
    return skin, claw_on(P, cp[-1], direction, cr[-1]), info


def metacarpal_ray(P, pose, f, i, count):
    """Centreline points and radii (grip frame) of the metacarpal ray of finger i: root, vias, knuckle."""
    r = f["radius"]
    rm = r + P["finger_gap"] / 2 + 0.004
    fat = 1.22 if i in (0, count - 1) else 1.05          # thenar / hypothenar edge of the palm
    u = i / max(count - 1, 1) if pose["mode"] == "wrap" else 0.0
    root = h2g((pose["root_x"] + 0.10 * u, 0.07 + 0.05 * u, f["z"] * 0.45))
    if pose["mode"] == "wrap":
        rc = pose["rc"]
        th0 = f["th0"]
        knuckle = polar(rc + r * 1.12, th0, f["zg"])
        a0 = max(th0 + 35.0, 40.0)
        vias = [polar(rc + rm * fat + 0.004, a0 + (th0 - a0) * k / 3, f["zg"]) for k in range(3)]
    else:
        knuckle = f["_knuckle"]
        vias = [root.lerp(knuckle, 0.55)]
    pts, radii = catmull([root] + vias + [knuckle],
                         [P["palm_root"] * (1.0 - 0.35 * u)] + [rm * fat] * len(vias) + [rm], n=5)
    if "wrist_end" in P:
        for k in range(len(pts)):
            pts[k], radii[k] = clamp_to_wrist(P, pose, pts[k], radii[k])
    return pts, radii


def clear_of_handle(pose, p, radius=0.0):
    """Grip pose: move the point (grip frame) radially away from the handle axis until its distance is >= rc + radius."""
    if pose["mode"] != "wrap":
        return p
    rho, lim = math.hypot(p.x, p.y), pose["rc"] + radius + 0.004
    if rho >= lim:
        return p
    ux, uy = (p.x / rho, p.y / rho) if rho > 1e-6 else (0.0, 1.0)
    return Vector((ux * lim, uy * lim, p.z))


def clamp_to_wrist(P, pose, p, r):
    """Metacarpal root point: where the tube reaches the arm end, centre + radius stays inside the wrist_end ellipse."""
    a, b = P["wrist_end"]
    h = g2h(p)
    fade = P.get("clamp_fade", CLAMP_FADE) if pose["mode"] == "wrap" else 1e-9
    w = min(1.0, max(0.0, (h.y + r - ARM_END_Y) / fade + P.get("clamp_c", 1.0)))     # grip: faded in below the arm end, no step
    if w <= 0.0:
        return p, r
    w = w * w * (3.0 - 2.0 * w)
    r += (min(r, 0.85 * min(a, b)) - r) * w
    k = math.hypot(h.x / (a - r), h.z / (b - r))
    if k <= 1.0:
        return p, r
    q = h2g((h.x / k, h.y, h.z / k))
    return clear_of_handle(pose, p.lerp(q, w), r), r


def carpal_block(P, pose):
    # heel_round (narrow wrists): depth of a quarter-round underside, instead of the flat stump with a hard rim
    """Rounded carpal block centred on the wrist pivot: domed top inside the forearm, full wrist_end width at the arm end,
    smooth taper into the palm heel. Grip pose: the underside turns parallel to the handle and stops just above the
    channel, so the palm heel stays nearly as wide as the wrist down to the curled fingers (no neck, ledge or knob)."""
    a, b = P["wrist_end"]
    _, total = finger_slot(P, 0)
    tilt = math.degrees(TILT)
    wrap = pose["mode"] == "wrap"
    dome = a      # near spherical: bent up to 76 deg the rounded top still closes the outer side of the joint

    def ring(centre, ra, rb, tau=tilt, e=2.0):
        return {"c": centre, "tau": tau, "a": ra, "b": rb, "e": e}

    rings = []
    for t in (0.96, 0.82, 0.6, 0.3):
        k = math.cos(math.asin(t))
        rings.append(ring(h2g((0.0, WRIST[1] + dome * t, 0.0)), a * k, b * k))
    rings += [ring(h2g((0.0, y, 0.0)), a * k, b * k) for y, k in ((WRIST[1], 1.0), (ARM_END_Y + 0.025, 1.0),
                                                                 (ARM_END_Y, 0.995))]
    start = h2g((0.0, ARM_END_Y, 0.0))
    if wrap:
        y1 = pose["rc"] + P.get("heel_gap", 0.022)      # just above the channel; z so that the underside stays centred in the hand (H z = 0)
        end, end_a, end_tau = Vector((a * P.get("heel_x", 0.0), y1, y1 * math.tan(TILT))), a * P.get("heel_end", 0.93), P.get("heel_tau", 0.0)
    else:
        opened = pose["mode"] == "open"
        end = h2g((pose["root_x"], -0.15 if opened else -0.028, 0.0))
        end_a, end_tau = P["palm_root"] * (1.20 if opened else 1.05), tilt
    end_b = min(total * P.get("heel_depth", 0.46), b * P.get("flare", 1.0))      # never deeper than the wrist: no flare below it
    steps = 16
    for k in range(1, steps + 1):
        t = k / steps
        f = t * t * (3.0 - 2.0 * t)
        rings.append(ring(start.lerp(end, t), a + (end_a - a) * f, b + (end_b - b) * f, tilt + (end_tau - tilt) * f))
    down = Vector((0.0, -1.0, 0.0))
    cap = (0.006, 0.012, 0.016) if wrap else (0.012, 0.022, 0.028)    # closely spaced: no chord cuts into the channel
    shrink = (0.85, 0.6, 0.3)
    if wrap and P.get("heel_round"):   # quarter-round underside of depth heel_round instead of a flat, hard-edged stump
        turns = [math.radians(a) for a in (18, 36, 52, 66, 78)]
        cap = tuple(P["heel_round"] * math.sin(t) for t in turns)
        shrink = tuple(math.cos(t) for t in turns)
    rings += [ring(end + down * d, end_a * k, end_b * k, end_tau) for d, k in zip(cap, shrink)]
    top = h2g((0.0, WRIST[1] + dome, 0.0))
    verts, faces = loft_rings(rings, 64, top, end + down * (cap[-1] + 0.002))
    return [clear_of_handle(pose, v) for v in verts], faces


def heel_saddle(P, pose):
    """Grip pose: the underside of the carpal block follows the tilted handle, which rises toward the rear (+Z), so on the
    handle axis there is no room below the arm end there. A second solid under the rear half of the wrist hangs down both
    flanks to the curled little finger; its middle is pressed up onto the top of the handle channel (no hollow or ledge
    under the forearm seen from behind)."""
    if pose["mode"] != "wrap" or not P.get("saddle"):
        return []
    a, b = P["wrist_end"]
    z, lim, drop = b * P.get("saddle_z", 0.52), pose["rc"] + 0.004, P["saddle"]
    rings = [{"c": h2g((0.0, ARM_END_Y + up - drop * t, z)), "tau": math.degrees(TILT), "a": a * P.get("saddle_x", 0.86) * k,
              "b": b * 0.46 * k, "e": 2.4}
             for up, t, k in ((0.03, 0.0, 0.96), (0.0, 0.0, 1.0), (0.0, 0.25, 1.0), (0.0, 0.5, 0.98), (0.0, 0.7, 0.93),
                              (0.0, 0.85, 0.82), (0.0, 0.95, 0.66))]
    top, bottom = h2g((0.0, ARM_END_Y + 0.05, z)), h2g((0.0, ARM_END_Y - drop, z))
    verts, faces = loft_rings(rings, 64, top, bottom)

    def inside(v):     # at and above the arm end the solid stays inside the wrist_end ellipse, as the block does
        h = g2h(v)
        k = math.hypot(h.x / (a - 0.006), h.z / (b - 0.006))
        return h2g((h.x / k, h.y, h.z / k)) if k > 1.0 and h.y > ARM_END_Y - 0.02 else v
    verts = [inside(v) for v in verts]
    over = lambda v: math.sqrt(max(0.0, lim * lim - v.x * v.x))
    verts = [Vector((v.x, max(v.y, over(v)), v.z)) if abs(v.x) < lim else v for v in verts]
    # palm-side flank (-X): stay clear of the curled fingers, a tip fused to it would close a second handle tunnel
    tubes = [finger_geometry(P, pose, i)[0] for i in range(len(P["finger_radii"]))]
    trees = [BVHTree.FromPolygons(v, f) for v, f in tubes]
    gap = P.get("saddle_gap", 2.5) * P["voxel"]

    def near(v):
        return any(point_in_tree(t, v) or t.find_nearest(v)[3] < gap for t in trees)
    for i, v in enumerate(verts):
        if v.x < 0.0:
            for _ in range(40):
                if not near(v):
                    break
                v = v + Vector((0.0, 0.008, 0.0))
            verts[i] = v
    return [(verts, faces)]


def palm_geometry(P, pose, fingers):
    """Carpal block (or, without "wrist_end", the old wrist collar and ball) plus one metacarpal ray per finger; their
    fused envelope is the palm."""
    if "wrist_end" in P:
        solids = [carpal_block(P, pose)] + heel_saddle(P, pose)
        for i, f in enumerate(fingers):
            pts, radii = metacarpal_ray(P, pose, f, i, len(fingers))
            solids.append(sweep(pts, radii, P["sides"]))
        return solids
    ca, cb = P["collar"]
    tilt = math.degrees(TILT)
    _, total = finger_slot(P, 0)
    rings = [
        {"c": h2g((0, 0.172, 0)), "tau": tilt, "a": ca, "b": cb, "e": 2.0},        # hidden inside the arm
        {"c": h2g((0, 0.110, 0)), "tau": tilt, "a": ca * 0.92, "b": cb, "e": 2.0},
        {"c": h2g((pose["root_x"], pose["ring_y"], 0)), "tau": tilt, "a": P["palm_root"], "b": total * 0.42, "e": 2.2},
    ]
    top = rings[0]["c"] + Vector((0, math.cos(TILT), math.sin(TILT))) * 0.02
    bottom = h2g((pose["root_x"], pose["ring_y"] - 0.04, 0))
    solids = [loft_rings(rings, P["palm_sides"], top, bottom)]
    br = P["wrist_ball_r"] * 1.06
    solids.append(sweep([Vector(h2g((0, WRIST[1] - br * 0.40, 0))), Vector(h2g((0, WRIST[1] - br * 0.55, 0)))], [br, br], 16))
    for i, f in enumerate(fingers):
        pts, radii = metacarpal_ray(P, pose, f, i, len(fingers))
        solids.append(sweep(pts, radii, P["sides"]))
    return solids


def build_hand_g(P, pose):
    """All parts in the grip frame: overlapping skin solids + claw islands."""
    tubes, claws, info = [], [], {"fingers": []}
    for i in range(len(P["finger_radii"])):
        skin, nail, fi = finger_geometry(P, pose, i)
        tubes.append(skin)
        if nail is not None:
            claws.append(nail)
        info["fingers"].append(fi)
    skin, nail, ti = thumb_geometry(P, pose, info["fingers"][0], info["fingers"])
    tubes.extend(skin)
    if nail is not None:
        claws.append(nail)
    info["thumb"] = ti
    index = info["fingers"][0]
    _, total = finger_slot(P, 0)
    palm_length = WRIST[1] - knuckle_y(P, 0.0)
    info["proportions"] = {"palmLength": round(palm_length, 3), "palmWidth": round(total, 3),
                           "lengthOverWidth": round(palm_length / total, 2),
                           "indexOverPalm": round(index["length"] / palm_length, 2)}
    solids = palm_geometry(P, pose, info["fingers"]) + tubes
    if pose["mode"] == "fist":
        solids += fist_fill(info["fingers"])
    return solids, claws, info


def fist_fill(fingers):
    """Every curled finger closes a tunnel with the palm. Fill each curl: a domed prism over the polygon (centreline
    from knuckle to tip, closed by the chord), +-0.8 r thick, so it stays below the finger centrelines and the slits
    between neighbouring fingers stay open. Layers shrink towards the centroid at both faces (no flat plate)."""
    layers = ((0.80, 0.55), (0.62, 0.85), (0.40, 1.0), (-0.40, 1.0), (-0.62, 0.85), (-0.80, 0.55))
    solids = []
    for f in fingers:
        path = [g2h(q) for q in f["_path"]]
        poly = [Vector((q.x, q.y, 0.0)) for q in path]
        cen = sum(poly, Vector()) / len(poly)
        tris = mathutils.geometry.tessellate_polygon([poly])
        n = len(poly)
        verts, faces = [], []
        for dz, k in layers:
            verts += [h2g((cen.x + (q.x - cen.x) * k, cen.y + (q.y - cen.y) * k, f["z"] + dz * f["radius"])) for q in poly]
        for li in range(len(layers) - 1):
            for i in range(n):
                j = (i + 1) % n
                faces.append([li * n + i, li * n + j, (li + 1) * n + j, (li + 1) * n + i])
        last = (len(layers) - 1) * n
        faces += [[a, b, c] for a, b, c in tris] + [[last + c, last + b, last + a] for a, b, c in tris]
        solids.append((verts, faces))
    return solids


def shape_report(P, pose_name, geo, info):
    """Gates for proportions, grip contact and thumb posture, measured on the final mesh where it matters."""
    errors, out = [], {}
    for key, (lo, hi) in P["gates"].items():
        v = info["proportions"][key]
        if not lo <= v <= hi:
            errors.append(f"{key} {v} outside {lo}..{hi}")
    tree = skin_bvh(geo, P["skin_mat"])
    thumb, index = info["thumb"], info["fingers"][0]
    if pose_name == "grip":
        contact, palm = [], []
        for f in info["fingers"]:
            p = g2h(Vector((0, 0, f["zg"])))
            contact.append(round(tree.find_nearest(p)[3], 4))
            hit = tree.ray_cast(p, Vector((1, 0, 0)))
            palm.append(None if hit[3] is None else round(hit[3], 4))
        out.update({"contactClearance": contact, "palmRay": palm})
        if any(not 0.088 <= c <= 0.110 for c in contact):
            errors.append(f"finger contact clearance {contact} outside 0.088..0.110")
        if any(c is None or not 0.088 <= c <= 0.125 for c in palm):
            errors.append(f"palm does not lie on the handle: {palm}")
        gap = min((thumb["_tip"] - q).length for q in index["_line"]) - thumb["_tipRadius"] - index["radius"]
        out.update({"thumbTipDeg": thumb["tipDeg"], "thumbIndexGap": round(gap, 4)})
        if gap > -P["voxel"]:      # a real overlap of about a voxel or more: the loop must not hang on a tangent touch
            errors.append(f"thumb and index finger do not overlap by a voxel (gap {gap:.4f}, voxel {P['voxel']})")
        if thumb["tipDeg"] < 120.0:
            errors.append(f"thumb does not oppose the fingers (tip at {thumb['tipDeg']} deg)")
    out["thumbSegLengths"] = thumb["segLengths"]
    for L, ref in zip(thumb["segLengths"], P["thumb_segments"]):
        if abs(L - ref) > 0.30 * ref:
            errors.append(f"thumb segment lengths {thumb['segLengths']} not within 30% of {P['thumb_segments']}")
            break
    if pose_name == "grip":
        ang = thumb["_segAnglesDeg"]
        steps = [(b_ - a_) % 360.0 for a_, b_ in zip(ang, ang[1:])]
        out["thumbSegAnglesDeg"] = [round(v, 1) for v in ang]
        if any(not 0.0 < v < 180.0 for v in steps):
            errors.append(f"thumb segments zigzag seen down the staff (angles {out['thumbSegAnglesDeg']})")
        if not 175.0 <= thumb["tipDeg"] <= 200.0:
            errors.append(f"thumb tip at {thumb['tipDeg']} deg, outside 175..200")
    out["thumbIpBendDeg"] = thumb["ipBendDeg"]
    if not 5.0 <= thumb["ipBendDeg"] <= 65.0:
        errors.append(f"thumb end joint bent {thumb['ipBendDeg']} deg, outside 5..65")
    if pose_name == "grip" and out["thumbIndexGap"] < -0.8 * index["radius"]:
        errors.append(f"thumb sinks into the index finger ({out['thumbIndexGap']})")
    if pose_name == "open":
        out["thumbAbductionDeg"] = thumb["abductionDeg"]
        if not 30.0 <= thumb["abductionDeg"] <= 60.0:
            errors.append(f"thumb abduction {thumb['abductionDeg']} outside 30..60 deg")
    if pose_name == "fist":
        gap = min((a - b).length - f["radius"] for f in info["fingers"] for a in [thumb["_tip"]] for b in f["_line"])
        out["thumbTipFingerGap"] = round(gap - thumb["_tipRadius"], 4)
        if gap - thumb["_tipRadius"] > 0.05:
            errors.append(f"thumb hovers {gap - thumb['_tipRadius']:.3f} off the fingers")
    return out, errors


def _mesh_from(name, verts, faces):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    return me


def remesh_fuse(solids, voxel, target_tris):
    """Join overlapping closed solids, voxel remesh (one organic surface), keep the largest island,
    smooth lightly, decimate to ~target_tris. Returns (verts, triangle faces) in the grip frame."""
    verts, faces = [], []
    for v, f in solids:
        base = len(verts)
        verts += list(v)
        faces += [[base + i for i in fc] for fc in f]
    me = _mesh_from("rm", verts, faces)
    o = bpy.data.objects.new("rm", me)
    bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    me.remesh_voxel_size = voxel
    me.remesh_voxel_adaptivity = 0.0
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o], selected_editable_objects=[o]):
        bpy.ops.object.voxel_remesh()
    bm = bmesh.new()
    bm.from_mesh(o.data)
    # keep the largest connected island
    seen, comps = set(), []
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, comp = [f], []
        seen.add(f.index)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.edges:
                for nf in e.link_faces:
                    if nf.index not in seen:
                        seen.add(nf.index)
                        stack.append(nf)
        comps.append(comp)
    comps.sort(key=len, reverse=True)
    # dropped components: inner voids (inside the kept shell, even-odd by containment) or outer shells (an error)
    bm.verts.ensure_lookup_table()
    keep_tree = BVHTree.FromPolygons([v.co.copy() for v in bm.verts],
                                     [[v.index for v in f.verts] for f in comps[0]])
    outer = voids = 0
    for c in comps[1:]:
        if point_in_tree(keep_tree, c[0].verts[0].co):
            voids += 1
        else:
            outer += 1
    drop = [f for c in comps[1:] for f in c]
    if drop:
        bmesh.ops.delete(bm, geom=drop, context="FACES")
    for _ in range(3):
        bmesh.ops.smooth_vert(bm, verts=bm.verts[:], factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="SHORT_EDGE", ngon_method="BEAUTY")
    n0 = len(bm.faces)
    bm.to_mesh(o.data)
    bm.free()
    mod = o.modifiers.new("D", "DECIMATE")
    mod.ratio = min(1.0, target_tris / n0)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    me2 = bpy.data.meshes.new_from_object(o.evaluated_get(dg), depsgraph=dg)
    bm = bmesh.new()
    bm.from_mesh(me2)
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="SHORT_EDGE", ngon_method="BEAUTY")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    out_v = [v.co.copy() for v in bm.verts]
    out_f = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    data = o.data
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(data)
    bpy.data.meshes.remove(me2)
    return out_v, out_f, {"voxelTris": n0, "droppedIslands": len(comps) - 1, "droppedVoids": voids,
                           "droppedOuterShells": outer}


def hand_geo(P, pose_name):
    """Returns (ob.Geo in the rig hand frame H, info). Skin is ONE island, claws are separate islands."""
    pose = POSES[pose_name]
    solids, claws, info = build_hand_g(P, pose)
    # tris_scale (elf, grip): the carpal block adds skin area; a larger budget keeps the thin fingers out of the channel
    sv, sf, rinfo = remesh_fuse(solids, P["voxel"], min(int(P["skin_tris"] * (P.get("tris_scale", 1.0) if pose["mode"] == "wrap" else 1.0)),
                                     MAX_HAND_TRIS - 100))
    info["remesh"] = rinfo
    g = ob.Geo()
    g.add([g2h(v) for v in sv], sf, P["skin_mat"])
    for c in claws:
        v, f = c
        nm = _mesh_from("c", v, f)
        g.add([g2h(x.co) for x in nm.vertices], [list(p.vertices) for p in nm.polygons], P["nail_mat"])
        bpy.data.meshes.remove(nm)
    return g, info


# --------------------------------------------------------------------------- QA
def point_in_tree(tree, p):
    """Ray parity against ONE closed shell (BVHTree)."""
    d = Vector((0.5773, 0.5831, 0.5714)).normalized()
    hits, origin = 0, Vector(p)
    for _ in range(64):
        loc = tree.ray_cast(origin, d)[0]
        if loc is None:
            break
        hits += 1
        origin = loc + d * 1e-5
    return hits % 2 == 1


def skin_topology(geo, skin=ob.SKIN):
    """Shells of the skin faces (claws excluded): per shell V - E + F and genus (2 - chi) / 2 when closed 2-manifold.
    A shell lying inside an odd number of other shells is an inner void, otherwise an outer shell; the skin genus is
    the sum over the OUTER shells only."""
    faces = [f for f, m in zip(geo.faces, geo.mats) if m == skin]
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for f in faces:
        for a, b in zip(f, f[1:] + f[:1]):
            parent[find(a)] = find(b)
    comps = {}
    for f in faces:
        comps.setdefault(find(f[0]), []).append(f)
    shells = []
    for fs in comps.values():
        verts = {v for f in fs for v in f}
        edges = {}
        for f in fs:
            for a, b in zip(f, f[1:] + f[:1]):
                k = (min(a, b), max(a, b))
                edges[k] = edges.get(k, 0) + 1
        closed = all(c == 2 for c in edges.values())
        chi = len(verts) - len(edges) + len(fs)
        idx = sorted(verts)
        remap = {i: k for k, i in enumerate(idx)}
        tree = BVHTree.FromPolygons([Vector(geo.verts[i]) for i in idx], [[remap[i] for i in f] for f in fs])
        shells.append({"faces": len(fs), "closed": closed, "chi": chi, "genus": (2 - chi) // 2 if closed else None,
                       "tree": tree, "probe": Vector(geo.verts[idx[0]])})
    for a in shells:
        depth = sum(1 for b in shells if b is not a and point_in_tree(b["tree"], a["probe"]))
        a["void"] = depth % 2 == 1
    outer = [s for s in shells if not s["void"]]
    return {"shells": len(shells), "outerShells": len(outer), "voids": len(shells) - len(outer),
            "allClosed": all(s["closed"] for s in shells),
            "genus": sum(s["genus"] or 0 for s in outer), "shellGenus": [s["genus"] for s in outer]}


def palm_only_geo(P, pose_name, info):
    """The palm solids (collar, wrist ball, one metacarpal ray per finger) WITHOUT the thumb, as islands in H."""
    g = ob.Geo()
    for v, f in palm_geometry(P, POSES[pose_name], info["fingers"]):
        g.add([g2h(x) for x in v], f, "palm")
    return g


def cmc_report(P, pose_name, info):
    """The thumb CMC joint must lie inside the palm solids (union of the islands); depth = distance to their surface."""
    g = palm_only_geo(P, pose_name, info)
    q = g2h(info["thumb"]["_cmc"])
    tree = BVHTree.FromPolygons([Vector(v) for v in g.verts], g.faces)
    inside = ob.Solid(g).inside(q)
    near = tree.find_nearest(q)[3]
    return {"cmcInsidePalm": inside, "cmcSurfaceDistance": round(near, 4), "cmcHand": rnd(q, 4)}


def skin_islands(geo, skin=ob.SKIN):
    """Connected components of the skin faces by shared vertices (claws excluded)."""
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for f, m in zip(geo.faces, geo.mats):
        if m != skin:
            continue
        for a, b in zip(f, f[1:] + f[:1]):
            parent[find(a)] = find(b)
    return len({find(v) for v in list(parent)})


def bbox(verts):
    lo = Vector(tuple(min(v[i] for v in verts) for i in range(3)))
    hi = Vector(tuple(max(v[i] for v in verts) for i in range(3)))
    return lo, hi


def skin_bvh(geo, skin=ob.SKIN):
    faces = [f for f, m in zip(geo.faces, geo.mats) if m == skin]
    return BVHTree.FromPolygons([Vector(v) for v in geo.verts], faces)


def channel_report(geo, skin=ob.SKIN):
    """Clearance of the handle axis: nearest skin distance along the axis (the hollow channel), plus
    per-handle pierce counts (handle surface samples inside the skin solid)."""
    tree = skin_bvh(geo, skin)
    axis, origin = Vector(E_Z), Vector(GRIP)
    dmin = min(tree.find_nearest(origin + axis * s)[3] for s in [i * 0.02 for i in range(-30, 31)])
    out = {"minClearanceRadius": round(dmin, 4), "handles": {}}
    solid = ob.Solid(geo)
    ref = Vector((1, 0, 0))
    side = axis.cross(ref).normalized()
    for name, r in list(HANDLES.items()) + [("prototype 0.35 square handle", 0.175)]:
        bad = tot = 0
        for si in range(-24, 25):
            for k in range(16):
                a = 2 * math.pi * k / 16
                if name.startswith("prototype"):   # square cross section, half width 0.175
                    c, s = math.cos(a), math.sin(a)
                    m = max(abs(c), abs(s))
                    off = ref * (0.175 * c / m) + side * (0.175 * s / m)
                else:
                    off = (ref * math.cos(a) + side * math.sin(a)) * r
                p = origin + axis * (si * 0.025) + off
                tot += 1
                bad += solid.inside(p)
        out["handles"][name] = {"radius": r, "samplesInsideSkin": bad, "samples": tot, "fits": bad == 0}
    return out


def tip_and_gap_report(P, geo, info, buried_ok=False):
    """remesh_fuse drops smaller islands silently: every fingertip and the thumb tip must still be inside skin.
    Fused neighbouring fingers: the midpoint between adjacent finger centrelines (3 stations) must be outside."""
    solid, tree = ob.Solid(geo), skin_bvh(geo, P["skin_mat"])
    tips = [("finger%d" % i, f) for i, f in enumerate(info["fingers"])] + [("thumb", info["thumb"])]
    missing = []
    for name, f in tips:
        q = g2h(f["_tip"])
        near = tree.find_nearest(q)[3]
        if not solid.inside(q) or (not buried_ok and near > f["_tipRadius"] * 1.3):     # a fist buries its tips
            missing.append(name)
    for name, f in tips:
        line = f["_line"][1:-1]
        if name not in missing and any(not solid.inside(g2h(q)) for q in line):
            missing.append(name)
    fused = []
    fs = info["fingers"]
    for a, b in zip(fs, fs[1:]):
        for k, (pa, pb_) in enumerate(zip(a["_mids"], b["_mids"])):
            if solid.inside(g2h((pa + pb_) / 2)):
                fused.append("finger%d/%d station %d" % (fs.index(a), fs.index(b), k))
    return {"tipsMissing": missing, "fusedGaps": fused}


def thumb_profile_report(P, geo, info):
    """Measured skin radius along the thumb centreline (24 perpendicular rays per station, clamped to 1.3 rt,
    median). A neck (station clearly thinner than both neighbouring sides) or a skinny station is an error."""
    rt = P["thumb_radius"]
    cap = 1.3 * rt
    tree = skin_bvh(geo, P["skin_mat"])
    line = [g2h(q) for q in info["thumb"]["_cmcLine"]]
    m, misses = [], 0
    for k in range(len(line)):
        c = line[k]
        t = (line[min(k + 1, len(line) - 1)] - line[max(k - 1, 0)]).normalized()
        ref = Vector((1, 0, 0)) if abs(t.x) < 0.9 else Vector((0, 1, 0))
        u = t.cross(ref).normalized()
        v = t.cross(u).normalized()
        hits = []
        for i in range(24):
            a = 2 * math.pi * i / 24
            d = u * math.cos(a) + v * math.sin(a)
            loc = tree.ray_cast(c, d, cap)[0]
            if loc is None:
                misses += 1
                hits.append(cap)
            else:
                hits.append(min((loc - c).length, cap))
        hits.sort()
        m.append((hits[11] + hits[12]) / 2)
    bad = []
    for k in range(1, len(m) - 1):     # first and last station are not judged
        lim = 0.8 * min(max(m[:k]), max(m[k + 1:]))
        if m[k] < lim or m[k] < 0.6 * rt:
            bad.append("station %d radius %.4f < %.4f" % (k, m[k], max(lim, 0.6 * rt)))
    return {"radii": rnd(m, 4), "misses": misses, "neck": bad}


def wrist_profile(geo, end, a, skin=ob.SKIN):
    """Outline of the hand (frame H) in 0.02 slices from the arm end y = end down 0.10: flank = lowest rear depth beside
    the handle channel (both sides) as a share of the depth there at the arm end; lip = largest drop of the rear-most
    point between two slices; step = largest outward growth of the +X outline between two slices."""
    faces = [f for f, m in zip(geo.faces, geo.mats) if m == skin]
    x_f = max(0.55 * a, 0.118)
    rows = []
    for k in range(6):
        y = end - 0.02 * k + 0.0007
        segs = []
        for f in faces:
            vs = [geo.verts[i] for i in f]
            pts = [p.lerp(q, (y - p.y) / (q.y - p.y)) for p, q in zip(vs, vs[1:] + vs[:1]) if (p.y - y) * (q.y - y) < 0]
            if len(pts) == 2:
                segs.append(pts)
        if not segs:
            break

        def rear(x):
            return max((p.z + (q.z - p.z) * (x - p.x) / (q.x - p.x) for p, q in segs if (p.x - x) * (q.x - x) < 0),
                       default=-1.0)
        verts = [v for sg in segs for v in sg]
        rows.append((max(v.x for v in verts), max(v.z for v in verts), rear(x_f), rear(-x_f)))
    flank = min(r[i] / rows[0][i] for r in rows for i in (2, 3))
    lip = max(p[1] - q[1] for p, q in zip(rows, rows[1:]))
    step = max(q[0] - p[0] for p, q in zip(rows, rows[1:]))
    return {"flank": flank, "lip": lip, "step": step}


def wrist_ball(geo, radius=0.12):
    saved = ob.JOINT_BALLS
    ob.JOINT_BALLS = [("RightHand", "RightWristRigAttachment", radius, 1.0, "half-Y")]
    try:
        return ob.check_joint_balls({"RightHand": ob.Solid(geo)})[0]
    finally:
        ob.JOINT_BALLS = saved


def centred(geo):
    lo, hi = bbox(geo.verts)
    c = (lo + hi) / 2
    g = ob.Geo()
    g.verts = [v - c for v in geo.verts]
    g.faces, g.mats, g.islands = [list(f) for f in geo.faces], list(geo.mats), list(geo.islands)
    return g, c, hi - lo


# --------------------------------------------------------------------------- comparison renders
VIEWS = {
    "BACK OF HAND": ((1, 0, 0), (0, 1, 0)),
    "PALM": ((-1, 0, 0), (0, 1, 0)),
    "FRONT (thumb side)": ((0, 0, -1), (0, 1, 0)),
    "SIDE (little finger)": ((0, 0, 1), (0, 1, 0)),
    "3/4": ((0.75, 0.45, -0.75), (0, 1, 0)),
    "DOWN THE STAFF": (tuple(-E_Z), tuple(E_Y)),
    "PALM 3/4": ((-0.75, -0.25, -0.6), (0, 1, 0)),
    "PHOTO": ((-0.15, 0.20, -1.0), tuple(E_Y)),
}


# The OLD orc_body fist is palm-down: back of hand = +Y (faces the forearm), palm = -Y, knuckle row across
# the front (-Z) running along X, index/thumb end at -X (inner side, right hand), little finger end at +X.
# Same anatomical views as VIEWS, with the old hand's own cameras.
VIEWS_OLD = {
    "BACK OF HAND": ((0, 1, 0), (0, 0, -1)),
    "PALM": ((0, -1, 0), (0, 0, -1)),
    "FRONT (thumb side)": ((-1, 0, 0), (0, 1, 0)),
    "SIDE (little finger)": ((1, 0, 0), (0, 1, 0)),
    "3/4": ((-0.6, 0.8, -0.6), (0, 1, 0)),
}
# On the forearm the old back of hand is hidden by the arm: oblique view from above/front instead.
VIEWS_OLD_MOUNTED = dict(VIEWS_OLD, **{"BACK OF HAND": ((0, 0.7, -0.71), (0, 1, 0))})


class Stage:
    """Render-only scene: every object is built once (Roblox studs -> metres) and shown per panel."""

    def __init__(self, threads, res, samples):
        self.scene = cc.setup_render(threads=threads, resolution=res, samples=samples)
        self.res = res
        self.col = bpy.data.collections.new("RENDER")
        self.scene.collection.children.link(self.col)
        self.objs = {}
        self.cam = bpy.data.objects.new("QA camera", bpy.data.cameras.new("QA camera"))
        self.scene.collection.objects.link(self.cam)
        self.scene.camera = self.cam
        self.cam.data.type = "ORTHO"
        self.cam.data.clip_end = 100.0
        mat = bpy.data.materials.new("Label")
        mat.use_nodes = True
        b = mat.node_tree.nodes.get("Principled BSDF")
        b.inputs["Base Color"].default_value = (0, 0, 0, 1)
        b.inputs["Emission Color"].default_value = (1, 1, 1, 1)
        b.inputs["Emission Strength"].default_value = 2.0
        self.label_mat = mat

    def add(self, key, geo, shift=(0, 0, 0)):
        g = ob.Geo()
        g.verts = [Vector(v) + Vector(shift) for v in geo.verts]
        g.faces, g.mats, g.islands = [list(f) for f in geo.faces], list(geo.mats), list(geo.islands)
        me = ob.make_mesh(f"R_{key}", g)
        o = bpy.data.objects.new(f"R_{key}", me)
        self.col.objects.link(o)
        o.hide_render = True
        self.objs[key] = o
        return o

    def text(self, body, loc, size):
        cu = bpy.data.curves.new("lbl", "FONT")
        cu.body = body
        cu.size = size
        cu.materials.append(self.label_mat)
        o = bpy.data.objects.new("lbl", cu)
        self.scene.collection.objects.link(o)
        o.parent = self.cam
        o.location = loc
        return o

    def panel(self, path, keys, view, centre, span, title, sub, vm=None):
        for k, o in self.objs.items():
            o.hide_render = k not in keys
        d_r, up_r = (vm or VIEWS)[view]
        d = (ob.P @ Vector(d_r)).normalized()
        up = ob.P @ Vector(up_r)
        zc = d
        yc = (up - zc * up.dot(zc)).normalized()
        xc = yc.cross(zc)
        rot = Matrix((xc, yc, zc)).transposed().to_4x4()
        target = ob.to_blender(Vector(centre))
        self.cam.matrix_world = Matrix.Translation(target + d * 6.0) @ rot
        self.cam.data.ortho_scale = span * cc.STUD_M
        s = span * cc.STUD_M
        t1 = self.text(title, Vector((-s * 0.46, s * 0.38, -2.0)), s * 0.11)
        t2 = self.text(sub, Vector((-s * 0.46, s * 0.30, -2.0)), s * 0.055)
        for name, kind, e, off, size in (("Key", "SUN", 3.2, (-2.0, 3.0, 4.0), 1.0),
                                          ("Fill", "AREA", 120.0, (3.0, -1.0, 2.5), 2.0),
                                          ("Rim", "AREA", 160.0, (1.5, 2.5, -3.5), 2.0)):
            cc._light(name, kind, e, target + xc * off[0] + yc * off[1] + zc * off[2], target, size=size)
        self.scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        for o in (t1, t2):
            cu = o.data
            bpy.data.objects.remove(o)
            bpy.data.curves.remove(cu)
        self.scene.render.filepath = "//"


def sheet(out_path, panels, cols, pad=6):
    """Paste panel PNGs (row-major) into one PNG (numpy, raw bytes: Non-Color)."""
    import numpy as np
    imgs = []
    for p in panels:
        im = bpy.data.images.load(str(p), check_existing=False)
        im.colorspace_settings.name = "Non-Color"
        w, h = im.size
        imgs.append(np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4))
        bpy.data.images.remove(im)
    h, w = imgs[0].shape[:2]
    rows = (len(imgs) + cols - 1) // cols
    canvas = np.zeros((rows * (h + pad) + pad, cols * (w + pad) + pad, 4), dtype=np.float32)
    canvas[..., 3] = 1.0
    canvas[..., :3] = 0.2
    for k, a in enumerate(imgs):
        r, c = divmod(k, cols)
        y0 = canvas.shape[0] - pad - (r + 1) * (h + pad) + pad   # Blender images are bottom-up
        canvas[y0:y0 + h, pad + c * (w + pad):pad + c * (w + pad) + w] = a
    im = bpy.data.images.new("sheet", canvas.shape[1], canvas.shape[0], alpha=True)
    im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(canvas.ravel())
    im.filepath_raw = str(out_path)
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


def handle_geo(radius):
    pts = [Vector(GRIP) + E_Z * s for s in (-0.8, 0.0, 0.8)]
    v, f = sweep(pts, [radius] * 3, 20)
    g = ob.Geo()
    g.add(v, f, HANDLE_MAT)
    return g


def render_all(rig, report, out_dir, threads):
    out_dir.mkdir(parents=True, exist_ok=True)
    for o in bpy.data.objects:            # nothing from the saved scene may bleed into the panels
        o.hide_render = True
    for c in bpy.data.collections:
        c.hide_render = True
    st = Stage(threads, 460, 24)
    st.col.hide_render = False
    old = ob.build_hand().mirrored_x()
    ob.fit_to_box(old, HAND_BOX)
    arm = ob.build_lower_arm().mirrored_x()
    ob.fit_to_box(arm, ob.part_size("RightLowerArm"))
    st.add("old", old)
    st.add("arm", arm, shift=(0, WRIST.y - ob.att("RightLowerArm", "RightWristRigAttachment").y, 0))
    for pose, g in rig.items():
        st.add("new_" + pose, g)
    for name, r in HANDLES.items():
        st.add("handle_%.2f" % r, handle_geo(r))
    geos = {"old": old, **{"new_" + p: g for p, g in rig.items()}}
    centre = {k: sum(bbox(g.verts), Vector()) / 2 for k, g in geos.items()}
    dims = lambda g: max(bbox(g.verts)[1] - bbox(g.verts)[0])
    span = 1.12 * max(dims(geos[k]) for k in ("old", "new_fist", "new_grip"))
    files = []

    def run(sheet_name, rows, views, sp, old_map=None):
        panels = []
        for ri, (title, sub, keys, cen) in enumerate(rows):
            for vi, view in enumerate(views):
                p = out_dir / f"_{sheet_name}-{ri}-{vi}.png"
                st.panel(p, keys, view, cen, sp, title, f"{sub} | {view}", vm=(old_map or VIEWS_OLD) if "old" in keys else None)
                panels.append(p)
        dst = out_dir / f"{sheet_name}.png"
        sheet(dst, panels, len(views))
        for p in panels:
            p.unlink()
        files.append(dst)

    v5 = [v for v in VIEWS if v in VIEWS_OLD]      # the old fist has no staff/photo cameras
    run("summary-old-vs-new", [
        ("ALT", "old fist", ["old"], centre["old"]),
        ("NEU", "fist", ["new_fist"], centre["new_fist"]),
        ("NEU", "weapon grip", ["new_grip"], centre["new_grip"]),
    ], v5, span)
    cen_ctx = lambda k: centre[k] + Vector((0, 0.42, 0))
    run("mounted-on-lower-arm", [
        ("ALT", "old fist on forearm", ["arm", "old"], cen_ctx("old")),
        ("NEU", "fist on forearm", ["arm", "new_fist"], cen_ctx("new_fist")),
        ("NEU", "grip on forearm", ["arm", "new_grip"], cen_ctx("new_grip")),
    ], ["BACK OF HAND", "PALM", "FRONT (thumb side)", "3/4"], 2.0, old_map=VIEWS_OLD_MOUNTED)
    rows = []
    for name, r in HANDLES.items():
        h = "handle_%.2f" % r
        rows.append(("ALT", f"old fist + handle r{r}", ["old", h], centre["old"]))
        rows.append(("NEU", f"grip + handle r{r}", ["new_grip", h], centre["new_grip"]))
    run("grip-with-handle", rows, ["FRONT (thumb side)", "3/4", "BACK OF HAND", "SIDE (little finger)"], span * 1.15)
    run("open-hand", [("NEU", "relaxed open", ["new_open"], centre["new_open"])],
        ["BACK OF HAND", "PALM", "FRONT (thumb side)", "3/4"], 1.12 * dims(geos["new_open"]))
    for f in files:
        print("RENDER", f)
    return files


def render_sheets(rigs, out_dir, threads):
    """Race comparison sheets at ONE shared scale: rows ORK / ELF / ZWERG (right hands, rig frame)."""
    out_dir.mkdir(parents=True, exist_ok=True)
    for o in bpy.data.objects:
        o.hide_render = True
    for c in bpy.data.collections:
        c.hide_render = True
    st = Stage(threads, 520, 24)
    st.col.hide_render = False
    centre, dim = {}, {}
    for race, poses in rigs.items():
        for pose, g in poses.items():
            st.add(f"{race}_{pose}", g)
            lo, hi = bbox(g.verts)
            centre[f"{race}_{pose}"] = (lo + hi) / 2
            dim[f"{race}_{pose}"] = max(hi - lo)
    for name, r in HANDLES.items():
        st.add("handle_%.2f" % r, handle_geo(r))
    span = 1.12 * max(dim.values())            # one scale for every panel of every sheet
    races = list(rigs)
    files = []

    def run(sheet_name, rows, views):
        panels = []
        for ri, (title, sub, keys, cen) in enumerate(rows):
            for vi, view in enumerate(views):
                p = out_dir / f"_{sheet_name}-{ri}-{vi}.png"
                st.panel(p, keys, view, cen, span, title, f"{sub} | {view}")
                panels.append(p)
        dst = out_dir / f"{sheet_name}.png"
        sheet(dst, panels, len(views))
        for p in panels:
            p.unlink()
        files.append(dst)

    four = ["BACK OF HAND", "PALM", "FRONT (thumb side)", "3/4"]
    run("fist-orc-elf-dwarf", [(RACES[r]["label"], "fist", [f"{r}_fist"], centre[f"{r}_fist"]) for r in races], four)
    rows = []
    for name, r in HANDLES.items():
        h = "handle_%.2f" % r
        for race in races:
            rows.append((RACES[race]["label"], f"grip + handle r{r}", [f"{race}_grip", h], centre[f"{race}_grip"]))
    run("grip-with-handle", rows, ["FRONT (thumb side)", "3/4", "BACK OF HAND", "SIDE (little finger)"])
    run("open-hand", [(RACES[r]["label"], "relaxed open", [f"{r}_open"], centre[f"{r}_open"]) for r in races],
        ["PALM", "PALM 3/4", "FRONT (thumb side)", "SIDE (little finger)", "BACK OF HAND"])
    panels = []
    for race in races:
        k = f"{race}_grip"
        for keys, sub in (([k], "grip, no handle"), ([k, "handle_0.09"], "grip + handle r0.09")):
            p = out_dir / f"_photo-{race}-{len(panels)}.png"
            st.panel(p, keys, "PHOTO", centre[k], 1.35 * dim[k], RACES[race]["label"], f"{sub} | PHOTO")
            panels.append(p)
    dst = out_dir / "photo-view.png"
    sheet(dst, panels, 2)
    for p in panels:
        p.unlink()
    files.append(dst)
    arm = ob.build_lower_arm().mirrored_x()
    ob.fit_to_box(arm, ob.part_size("RightLowerArm"))
    st.add("arm_orc", arm, shift=(0, WRIST[1] - ob.att("RightLowerArm", "RightWristRigAttachment")[1], 0))
    for race in races:
        if race != "orc":
            a, b = RACES[race]["collar"]
            v, f = sweep([Vector(WRIST), Vector(WRIST) + Vector((0, 0.45, 0))], [b, b * 1.25], 16)
            g = ob.Geo()
            g.add(v, f, RACES[race]["skin_mat"])
            st.add("arm_" + race, g)
    panels = []
    views = ["FRONT (thumb side)", "DOWN THE STAFF", "PALM 3/4", "3/4"]
    for race in races:
        key = f"{race}_grip"
        for vi, view in enumerate(views):
            p = out_dir / f"_zoom-{race}-{vi}.png"
            arm_key = ["arm_" + race] if view == "3/4" else []
            note = " + forearm" + ("" if race == "orc" else " (proxy)") if arm_key else ""
            st.panel(p, [key, "handle_0.09"] + arm_key, view, centre[key], 1.35 * dim[key],
                     RACES[race]["label"], f"grip{note} | {view}")
            panels.append(p)
    dst = out_dir / "grip-zoom.png"
    sheet(dst, panels, len(views))
    for p in panels:
        p.unlink()
    files.append(dst)
    for f in files:
        print("RENDER", f)
    return files


def main_argparse():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="hands.py")
    p.add_argument("--race", choices=sorted(RACES), default="orc")
    p.add_argument("--out", default=None, help="default: the race's assets/source file")
    p.add_argument("--render", default=None, help="orc: old-vs-new sheets; --sheets: race sheets")
    p.add_argument("--sheets", action="store_true", help="only render the orc/elf/dwarf comparison sheets (no save)")
    p.add_argument("--report", default=None)
    p.add_argument("--threads", type=int, default=4)
    p.add_argument("--no-render", action="store_true")
    return p.parse_args(argv)


def rnd(v, n=4):
    return [round(float(x) + 0.0, n) for x in v]


def build_race(P):
    """Builds the three poses of one race and the QA report. Returns (rig, report)."""
    rig = {}
    report = {"race": P["race"], "poses": {}, "errors": [], "warnings": [],
              "gripAxisHand": rnd(E_Z, 4), "gripPoint": rnd(GRIP), "handBoxStuds": list(HAND_BOX)}
    if P["finger_gap"] < P["min_gap_voxels"] * P["voxel"] - 1e-9:
        report["errors"].append(f"finger_gap {P['finger_gap']} < {P['min_gap_voxels']} x voxel {P['voxel']}")
    for pose in POSES:
        g, info = hand_geo(P, pose)
        g_again, _ = hand_geo(P, pose)
        hh = geo_hash(g)
        info["hash"] = hh
        info["deterministicRepeat"] = hh == geo_hash(g_again)
        if not info["deterministicRepeat"]:
            report["errors"].append(f"{pose}: geometry not deterministic")
        rig[pose] = g
        cg, c, size = centred(g)
        r = {"info": info, "bboxStuds": rnd(size), "bboxCentreRigFrame": rnd(c),
             "wristAttachmentCompensated": rnd(Vector(WRIST) - c), "gripAttachmentCompensated": rnd(Vector(GRIP) - c),
             "skinIslands": skin_islands(g, P["skin_mat"])}
        r["clawIslands"] = len(g.islands) - 1
        r["wristBall"] = wrist_ball(g, P["wrist_ball_r"])
        r["channel"] = channel_report(g, P["skin_mat"])
        r["tipsAndGaps"] = tip_and_gap_report(P, g, info, buried_ok=pose == "fist")
        if r["tipsAndGaps"]["tipsMissing"]:
            report["errors"].append(f"{pose}: no skin at tips {r['tipsAndGaps']['tipsMissing']} (island dropped?)")
        if r["tipsAndGaps"]["fusedGaps"]:
            report["errors"].append(f"{pose}: fused fingers {r['tipsAndGaps']['fusedGaps']}")
        if info["remesh"]["droppedOuterShells"]:
            report["errors"].append(f"{pose}: remesh dropped {info['remesh']['droppedOuterShells']} OUTER shell(s)")
        if info["remesh"]["droppedVoids"]:
            report["warnings"].append(f"{pose}: remesh dropped {info['remesh']['droppedVoids']} inner void(s)")
        r["topology"] = skin_topology(g, P["skin_mat"])
        want = EXPECT_GENUS[pose]
        if r["topology"]["genus"] != want or r["topology"]["outerShells"] != 1 or not r["topology"]["allClosed"]:
            report["errors"].append(f"{pose}: skin genus {r['topology']['genus']} (need {want}), shells "
                                    f"{r['topology']['outerShells']}, voids {r['topology']['voids']}, "
                                    f"closed {r['topology']['allClosed']}")
        r["cmc"] = cmc_report(P, pose, info)
        if not r["cmc"]["cmcInsidePalm"] or r["cmc"]["cmcSurfaceDistance"] < 0.25 * P["thumb_radius"]:
            report["errors"].append(f"{pose}: thumb CMC {r['cmc']['cmcHand']} outside the palm solids or less than "
                                    f"0.25 rt deep (surface distance {r['cmc']['cmcSurfaceDistance']})")
        r["thumbProfile"] = thumb_profile_report(P, g, info)
        if r["thumbProfile"]["neck"]:
            report["errors"].append(f"{pose}: thumb neck {r['thumbProfile']['neck']}")
        r["shape"], bad = shape_report(P, pose, g, info)
        report["errors"] += [f"{pose}: {e}" for e in bad]
        if pose == "grip":
            for hn, hv in r["channel"]["handles"].items():
                if hv["radius"] in (0.06, 0.09) and not hv["fits"]:
                    report["errors"].append(f"grip: handle {hn} does not fit "
                                            f"({hv['samplesInsideSkin']} samples inside)")
            wraps = [f["measuredWrapDeg"] for f in info["fingers"]]
            r["gripEnclosure"] = {"fingerWrapDeg": wraps, "thresholdDeg": MIN_GRIP_WRAP_DEG}
            if min(wraps) < MIN_GRIP_WRAP_DEG:
                report["errors"].append(f"grip: finger wrap {wraps} below {MIN_GRIP_WRAP_DEG} deg")
        report["poses"][pose] = r
    return rig, report


def geo_hash(g):
    import hashlib
    m = hashlib.sha256()
    for v in g.verts:
        m.update(("%.6f,%.6f,%.6f;" % tuple(round(float(c) + 0.0, 6) for c in v)).encode())
    for f in g.faces:
        m.update((",".join(map(str, f)) + ";").encode())
    return m.hexdigest()[:16]


def strip_private(o):
    if isinstance(o, dict):
        return {k: strip_private(v) for k, v in o.items() if not k.startswith("_")}
    if isinstance(o, (list, tuple)):
        return [strip_private(v) for v in o]
    return o


def main():
    args = main_argparse()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.filepath = "//"
    if args.sheets:
        rigs, errors = {}, []
        for race, P in RACES.items():
            rigs[race], rep = build_race(P)
            print("RACE", race, "errors", rep["errors"], "warnings", rep["warnings"])
            errors += [f"{race}: {e}" for e in rep["errors"]]
        render_sheets(rigs, Path(args.render or REPO / SHEETS_REL).resolve(), args.threads)
        if errors:     # sheets are still written for inspection, but the run fails
            raise SystemExit("QA failed: " + "; ".join(errors))
        return
    P = RACES[args.race]
    out = Path(args.out or REPO / P["source"]).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite")
    rig, report = build_race(P)
    PREFIX = P["prefix"]
    # meshes (right + mirrored left) for QA and the .blend
    library = bpy.data.collections.new(P["collection"])
    bpy.context.scene.collection.children.link(library)
    x = 0.0
    for pose, g in rig.items():
        cg, c, size = centred(g)
        for side, geo in (("R", cg), ("L", cg.mirrored_x())):
            name = f"{PREFIX}{side}_{pose}"
            me = ob.make_mesh(name, geo)
            obj = bpy.data.objects.new(name, me)
            root = bpy.data.objects.new(f"ROOT | {name}", None)
            root.empty_display_type = "ARROWS"
            root.empty_display_size = 0.05
            root.location = (x, 0, 0)
            x += 0.3
            col = bpy.data.collections.new(f"HAND | {name}")
            library.children.link(col)
            col.objects.link(root)
            col.objects.link(obj)
            obj.parent = root
            obj.matrix_parent_inverse = Matrix.Identity(4)
            root["eldoria_r15_part"] = ("Right" if side == "R" else "Left") + "Hand"
            root["eldoria_pose"] = pose
            root["eldoria_bbox_studs"] = rnd(size)
            root["eldoria_bbox_centre_rig_frame"] = rnd(c)
            root["eldoria_note"] = "mesh bbox centred; attachment_in_mesh = rig attachment - bbox centre (left: X negated)"
            q = cc.qa_mesh(obj, max_tris=MAX_HAND_TRIS)
            report["poses"][pose].setdefault("qa", {})[side] = {k: q[k] for k in (
                "triangles", "ngons", "non_manifold_edges", "flipped_islands", "degenerate_faces", "errors")}
            report["errors"] += [f"{name}: {e}" for e in q["errors"]]
    for pose, r in report["poses"].items():
        if r["skinIslands"] != 1:
            report["errors"].append(f"{pose}: skin has {r['skinIslands']} islands (need 1)")
        if r["wristBall"]["outside"]:
            report["warnings"].append(f"{pose}: wrist half ball r={r['wristBall']['radius']} "
                                      f"{r['wristBall']['outside']}/{r['wristBall']['samples']} outside")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        report["errors"].append("absolute paths stored")
    report = strip_private(report)
    print(json.dumps(report, indent=1))
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print("SAVED", out)
    if not args.no_render and P["race"] == "orc":
        render_all(rig, report, Path(args.render or REPO / PREVIEW_REL).resolve(), args.threads)


if __name__ == "__main__":
    main()
