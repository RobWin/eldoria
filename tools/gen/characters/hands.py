"""Race-agnostic parametric hand generator (Eldoria), first parameter set: ORC (big, chunky).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/hands.py -- \
    [--out assets/source/eldoria-orc-hands-v2.blend] [--render assets/previews/orc-hands-v2] \
    [--report FILE] [--threads N] [--no-render]

What it makes: one RIGHT hand per pose (fist, grip, open) plus its mirrored LEFT hand. Each hand is ONE
closed skin island (palm + wrist collar + fingers + thumb: overlapping solids fused by voxel remesh, then
decimated to about 1640 tris; no booleans) plus separate closed claw islands. Fingers are swept tubes along arcs with knuckle
swellings at the joints; the finger rows stack along the weapon-grip axis so a handle runs through a
channel (see GRIP below).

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

cc.PALETTE.update({"Hands_Handle": ((150, 104, 58), 0.0, 0.7), "Hands_Label": ((255, 255, 255), 0.0, 1.0)})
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

# --------------------------------------------------------------------------- parameter sets
ORC = {
    "race": "orc",
    "collar": ARM_END_RADII,        # wrist collar half radii X, Z: equals the forearm end
    "palm_half_thickness": 0.14,    # half thickness of the palm slab (X)
    "palm_distal": -0.14,           # distal palm edge (grip frame y')
    "knuckle_ridge": 0.09,          # extra thickness of the back of the hand at the knuckle row
    "finger_radii": [0.112, 0.118, 0.110, 0.095],   # index .. little; count = number of fingers
    "finger_gap": 0.045,
    "finger_length": 0.68,          # base length (index) along the centreline
    "finger_length_mult": [1.0, 1.08, 1.0, 0.82],
    "segment_split": (0.40, 0.32, 0.28),            # proximal, middle, distal share of the length
    "joint_bulge": (0.12, 0.10, 0.08),              # knuckle swelling at MCP, PIP, DIP
    "taper": 0.90,
    "thumb_radius": 0.125, "thumb_length": 0.50,
    "claw_length": 0.14, "claw_radius": 0.62,
    "sides": 10, "palm_sides": 20, "voxel": 0.018, "skin_tris": 1640,
}
POSES = {
    # rc = clear channel radius around the handle axis (studs); fingers wrap around it.
    "grip": {"mode": "wrap", "rc": 0.12, "theta0": -24.0},
    "fist": {"mode": "wrap", "rc": 0.06, "theta0": -24.0},
    "open": {"mode": "open", "rc": 0.12, "theta0": -24.0, "turns_deg": (16, 24, 18),
             "splay_deg": (-7.0, -2.0, 3.0, 8.0)},
}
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


def sweep(pts, radii, sides, end="round", up=Vector((0, 0, 1))):
    """Closed tube along pts with per-point radii. Returns (verts, faces); normals fixed later."""
    n = len(pts)
    tans = [(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized() for i in range(n)]
    u = (up - tans[0] * up.dot(tans[0]))
    if u.length < 1e-4:
        u = Vector((1, 0, 0)) - tans[0] * tans[0].x
    u.normalize()
    verts, faces, loops = [], [], []
    prev = tans[0]
    for p, r, t in zip(pts, radii, tans):
        u = prev.rotation_difference(t) @ u
        u = (u - t * u.dot(t)).normalized()
        v = t.cross(u)
        base = len(verts)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(p + (u * math.cos(a) + v * math.sin(a)) * r)
        loops.append(list(range(base, base + sides)))
        prev = t
    # rounded (or pointed) end: two shrinking rings and a pole; start: a pole just behind the first ring
    t_end, r_end, p_end = tans[-1], radii[-1], pts[-1]
    if end == "round":
        extra = [(p_end + t_end * r_end * 0.30, r_end * 0.82), (p_end + t_end * r_end * 0.52, r_end * 0.5)]
        pole = p_end + t_end * r_end * 0.62
    else:
        extra = []
        pole = p_end + t_end * r_end * 3.0
    for p, r in extra:
        v = t_end.cross(u)
        base = len(verts)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(p + (u * math.cos(a) + v * math.sin(a)) * r)
        loops.append(list(range(base, base + sides)))
    for a, b in zip(loops, loops[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append([a[i], a[j], b[j], b[i]])
    for pole_p, loop, rev in ((pts[0] - tans[0] * radii[0] * 0.6, loops[0], True), (pole, loops[-1], False)):
        p = len(verts)
        verts.append(pole_p)
        for i in range(sides):
            j = (i + 1) % sides
            faces.append([loop[j], loop[i], p] if rev else [loop[i], loop[j], p])
    return verts, faces


class Arcs:
    """Planar path in the grip-frame XY' plane: arcs of constant curvature, heading turns clockwise."""

    def __init__(self, p0, phi0, segs):
        self.nodes, s, p, phi = [], 0.0, Vector(p0), phi0
        for length, turn in segs:
            self.nodes.append((s, Vector(p), phi, turn / length))
            d, _ = self._delta(phi, turn / length, length)
            p, phi, s = p + d, phi - turn, s + length
        self.total = s

    @staticmethod
    def _delta(phi, k, s):
        if abs(k) < 1e-9:
            return Vector((math.cos(phi) * s, math.sin(phi) * s)), phi
        return (Vector(((math.sin(phi) - math.sin(phi - k * s)) / k, (math.cos(phi - k * s) - math.cos(phi)) / k)),
                phi - k * s)

    def at(self, s):
        node = self.nodes[0]
        for nd in self.nodes:
            if nd[0] <= s:
                node = nd
        s0, p, phi, k = node
        d, h = self._delta(phi, k, s - s0)
        return p + d, h


# --------------------------------------------------------------------------- hand assembly (grip frame)
def finger_geometry(P, pose, i, z, claw=True):
    """Returns (skin tube (verts, faces), claw (verts, faces) or None, info)."""
    r0 = P["finger_radii"][i]
    length = P["finger_length"] * P["finger_length_mult"][i]
    ls = [length * f for f in P["segment_split"]]
    rf = pose["rc"] + r0
    th0 = math.radians(pose["theta0"])
    p0 = Vector((rf * math.cos(th0), rf * math.sin(th0)))
    if pose["mode"] == "wrap":
        arcs = Arcs(p0, th0 - math.pi / 2, [(l, l / rf) for l in ls])
        slope = 0.0
    else:
        arcs = Arcs(p0, -math.pi / 2, [(l, math.radians(t)) for l, t in zip(ls, pose["turns_deg"])])
        n = len(P["finger_radii"])
        sp = pose["splay_deg"]
        slope = math.tan(math.radians(sp[min(i, len(sp) - 1)] if n == len(sp) else sp[0] + (sp[-1] - sp[0]) * i / max(n - 1, 1)))
    l1, l2, l3 = ls
    bulge = P["joint_bulge"]
    samples = [(-0.07, 1.0), (0.0, 1 + bulge[0]), (l1 * 0.5, 0.86), (l1, 1 + bulge[1]), (l1 + l2 * 0.5, 0.84),
               (l1 + l2, 1 + bulge[2]), (l1 + l2 + l3 * 0.5, 0.86), (length, 0.85)]

    def ring(s, mult):
        pos, _ = arcs.at(s)
        r = r0 * mult * (1.0 - (1.0 - P["taper"]) * max(0.0, min(1.0, s / length)))
        out = pos.normalized() * (r - r0)       # keep the inner surface on the channel, swell outwards
        return Vector((pos.x + out.x, pos.y + out.y, z + slope * s)), r

    pts, radii = zip(*[ring(s, m) for s, m in samples])
    skin = sweep(list(pts), list(radii), P["sides"])
    nail = None
    if claw:
        cl = P["claw_length"]
        tip_r = radii[-1]
        cs = [(length - 0.035, 1.0), (length + 0.015, 0.88), (length + 0.015 + cl * 0.45, 0.60),
              (length + 0.015 + cl * 0.85, 0.30)]
        cp, cr = [], []
        for s, m in cs:
            pos, _ = arcs.at(s)
            out = pos.normalized() * (tip_r - r0)
            cp.append(Vector((pos.x + out.x, pos.y + out.y, z + slope * s)))
            cr.append(P["claw_radius"] * tip_r * m)
        nail = sweep(cp, cr, 6, end="point")
    return skin, nail, {"z": z, "radius": r0, "length": length, "rf": rf, "tip": tuple(round(c, 3) for c in pts[-1])}


def thumb_geometry(P, pose, z_t):
    rt = P["thumb_radius"]
    rc = pose["rc"]
    px = rc + P["palm_half_thickness"]
    L = P["thumb_length"]
    if pose["mode"] == "wrap":
        rf = rc + rt
        th = math.radians(28.0)
        n = 5
        step = L / (n - 1) / rf
        wp = [Vector((px + 0.04, 0.07, z_t + 0.30)), Vector((px + 0.0, 0.10, z_t + 0.08))]
        rr = [rt * 1.0, rt * 1.12]
        mult = [1.0, 0.96, 1.10, 0.90, 0.84]
        for j in range(n):
            a = th + step * j
            out = rt * (mult[j] - 1.0)
            wp.append(Vector(((rf + out) * math.cos(a), (rf + out) * math.sin(a), z_t)))
            rr.append(rt * mult[j] * (1.0 - 0.16 * j / (n - 1)))
        end_angle = th + step * (n - 1)
        tip = wp[-1]
        direction = Vector((math.sin(end_angle) * -1.0, math.cos(end_angle), 0.0))   # ccw tangent
    else:
        wp = [Vector((px + 0.04, 0.07, z_t + 0.30)), Vector((px + 0.0, 0.05, z_t + 0.08)),
              Vector((px - 0.02, -0.06, z_t - 0.04)), Vector((px - 0.08, -0.17, z_t - 0.12)),
              Vector((px - 0.16, -0.27, z_t - 0.17)), Vector((px - 0.25, -0.35, z_t - 0.20))]
        rr = [rt, rt * 1.12, rt * 0.96, rt * 1.08, rt * 0.90, rt * 0.82]
        tip = wp[-1]
        direction = (wp[-1] - wp[-2]).normalized()
    skin = sweep(wp, rr, P["sides"])
    cl = P["claw_length"]
    base = tip - direction * 0.035
    cp = [base, base + direction * 0.05, base + direction * (0.05 + cl * 0.45), base + direction * (0.05 + cl * 0.85)]
    cr = [P["claw_radius"] * rr[-1] * m for m in (1.0, 0.88, 0.60, 0.30)]
    return skin, sweep(cp, cr, 6, end="point"), {"z": z_t, "tip": tuple(round(c, 3) for c in tip)}


def blob(c, r, u=14, v=10, e=2.0):
    g = ob.Geo()
    ob.ellipsoid(g, tuple(c), tuple(r), "x", u=u, v=v, e=e)
    return list(g.verts), [list(f) for f in g.faces]


def palm_geometry(P, pose, span_half, zs, z_t, knuckles):
    """Overlapping solids for the palm: wrist taper loft, rounded back-of-hand dome, knuckle spheres, thenar."""
    rc = pose["rc"]
    t = P["palm_half_thickness"]
    px = rc + t
    pb = span_half + 0.04
    ca, cb = P["collar"]
    dist = P["palm_distal"]
    tilt = math.degrees(TILT)
    rings = [
        {"c": h2g((0, 0.172, 0)), "tau": tilt, "a": ca, "b": cb, "e": 2.0},               # hidden inside the arm
        {"c": h2g((0, 0.100, 0)), "tau": tilt, "a": ca + 0.01, "b": cb + 0.01, "e": 2.0},
        {"c": Vector((px - 0.02, 0.17, 0)), "tau": 10.0, "a": 0.27, "b": cb + 0.09, "e": 2.2},
        {"c": Vector((px + 0.02, 0.09, 0)), "tau": 0.0, "a": t + 0.02, "b": pb * 0.92, "e": 2.2},
        {"c": Vector((px + 0.03, -0.03, 0)), "tau": 0.0, "a": t + 0.02, "b": pb * 0.97, "e": 2.2},
        {"c": Vector((px + 0.03, dist + 0.04, 0)), "tau": 0.0, "a": t, "b": pb * 0.92, "e": 2.2},
    ]
    top = rings[0]["c"] + Vector((0, math.cos(TILT), math.sin(TILT))) * 0.03
    solids = [loft_rings(rings, P["palm_sides"], top, Vector((px + 0.03, dist - 0.02, 0)))]
    # rounded convex back of the hand (x from the channel wall outwards) and the thenar mass at the thumb root
    solids.append(blob((px + 0.04, 0.03, 0), (t + 0.04, 0.22, pb * 0.98), u=20, v=12))
    solids.append(blob((px + 0.02, 0.07, z_t + 0.30), (t + 0.04, 0.2, 0.2), u=14, v=10))
    for k, (pos, r, z) in enumerate(knuckles):      # one dorsal knuckle sphere per finger
        n = pos.normalized()
        solids.append(blob((pos.x + n.x * 0.45 * r, pos.y + n.y * 0.45 * r, z), (r * 1.2, r * 1.15, r * 1.12), u=14, v=10))
    return solids


def build_hand_g(P, pose):
    """All parts in the grip frame: overlapping skin solids + claw islands."""
    radii = P["finger_radii"]
    total = sum(2 * r for r in radii) + P["finger_gap"] * (len(radii) - 1)
    zs, acc = [], -total / 2
    for r in radii:
        zs.append(acc + r)
        acc += 2 * r + P["finger_gap"]
    tubes, claws, info, knuckles = [], [], {"fingers": []}, []
    for i, z in enumerate(zs):
        skin, nail, fi = finger_geometry(P, pose, i, z)
        tubes.append(skin)
        claws.append(nail)
        info["fingers"].append(fi)
        r0 = P["finger_radii"][i]
        th0 = math.radians(pose["theta0"])
        rf = pose["rc"] + r0
        knuckles.append((Vector((rf * math.cos(th0), rf * math.sin(th0))), r0, z))
    z_t = -total / 2 - P["thumb_radius"] - P["finger_gap"]
    skin, nail, ti = thumb_geometry(P, pose, z_t)
    tubes.append(skin)
    claws.append(nail)
    info["thumb"] = ti
    solids = palm_geometry(P, pose, total / 2, zs, z_t, knuckles) + tubes
    return solids, claws, info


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
    return out_v, out_f, {"voxelTris": n0, "droppedIslands": len(comps) - 1}


def hand_geo(P, pose_name):
    """Returns (ob.Geo in the rig hand frame H, info). Skin is ONE island, claws are separate islands."""
    pose = POSES[pose_name]
    solids, claws, info = build_hand_g(P, pose)
    sv, sf, rinfo = remesh_fuse(solids, P["voxel"], P["skin_tris"])
    info["remesh"] = rinfo
    g = ob.Geo()
    g.add([g2h(v) for v in sv], sf, ob.SKIN)
    for c in claws:
        v, f = c
        nm = _mesh_from("c", v, f)
        g.add([g2h(x.co) for x in nm.vertices], [list(p.vertices) for p in nm.polygons], ob.NAIL)
        bpy.data.meshes.remove(nm)
    return g, info


# --------------------------------------------------------------------------- QA
def skin_islands(geo):
    """Connected components of the skin faces by shared vertices (claws excluded)."""
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for f, m in zip(geo.faces, geo.mats):
        if m != ob.SKIN:
            continue
        for a, b in zip(f, f[1:] + f[:1]):
            parent[find(a)] = find(b)
    return len({find(v) for v in list(parent)})


def bbox(verts):
    lo = Vector(tuple(min(v[i] for v in verts) for i in range(3)))
    hi = Vector(tuple(max(v[i] for v in verts) for i in range(3)))
    return lo, hi


def skin_bvh(geo):
    faces = [f for f, m in zip(geo.faces, geo.mats) if m == ob.SKIN]
    return BVHTree.FromPolygons([Vector(v) for v in geo.verts], faces)


def channel_report(geo):
    """Clearance of the handle axis: nearest skin distance along the axis (the hollow channel), plus
    per-handle pierce counts (handle surface samples inside the skin solid)."""
    tree = skin_bvh(geo)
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

    v5 = list(VIEWS)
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


def main_argparse():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="hands.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--render", default=str(REPO / PREVIEW_REL))
    p.add_argument("--report", default=None)
    p.add_argument("--threads", type=int, default=4)
    p.add_argument("--no-render", action="store_true")
    return p.parse_args(argv)


def rnd(v, n=4):
    return [round(float(x) + 0.0, n) for x in v]


def main():
    args = main_argparse()
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.filepath = "//"
    P = ORC
    rig = {}      # pose -> Geo in the rig hand frame (right hand)
    report = {"race": P["race"], "poses": {}, "errors": [], "warnings": [],
              "gripAxisHand": rnd(E_Z, 4), "gripPoint": rnd(GRIP), "handBoxStuds": list(HAND_BOX)}
    for pose in POSES:
        g, info = hand_geo(P, pose)
        g_again, _ = hand_geo(P, pose)
        info["deterministicRepeat"] = (len(g.verts), len(g.faces)) == (len(g_again.verts), len(g_again.faces))
        rig[pose] = g
        cg, c, size = centred(g)
        r = {"info": info, "bboxStuds": rnd(size), "bboxCentreRigFrame": rnd(c),
             "wristAttachmentCompensated": rnd(Vector(WRIST) - c), "gripAttachmentCompensated": rnd(Vector(GRIP) - c),
             "skinIslands": skin_islands(g), "clawIslands": sum(1 for m in g.mats if m == ob.NAIL and False)}
        r["clawIslands"] = len(g.islands) - 1
        r["wristBall"] = wrist_ball(g)
        r["channel"] = channel_report(g)
        report["poses"][pose] = r
    # meshes (right + mirrored left) for QA and the .blend
    library = bpy.data.collections.new("Eldoria | Orc Hands v2")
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
    print(json.dumps(report, indent=1))
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print("SAVED", out)
    if not args.no_render:

        render_all(rig, report, Path(args.render).resolve(), args.threads)


if __name__ == "__main__":
    main()
