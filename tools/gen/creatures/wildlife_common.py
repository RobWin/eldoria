"""Shared pipeline for the friendly wildlife generators (deer.py, rabbit.py), Blender's bundled Python only.

Same contract as wolf.py: 12 rigid named parts on CreaturePose.QuadJoints (no armature), geometry authored in
Roblox studs (front = -Z) and converted by creature_common to Blender metres (0.28 m per stud, front = Blender
-Y); one empty "ROOT | <Name>", 12 flat mesh children with identity transforms; QA in memory -> save ->
reopen -> re-measure -> spec from the REOPENED measurements -> posed preview copies and renders (never saved).
Every species supplies a Species record (its scaled QA limits) and build_all(); this module holds the
organic helpers (smooth ring splines, zone colouring, branches), the QA, the spec writer, the poses and the
renders. Nothing runs on import. Deterministic, no randomness.
"""
import argparse
import math
import sys
from dataclasses import dataclass, field
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import creature_common as cr  # noqa: E402

cc = cr.cc
REPO = HERE.parents[2]
BBOX_TOL = 0.001
PARTS = ["Torso", "Head", "Tail1", "Tail2", "UpperLeg_FL", "UpperLeg_FR", "UpperLeg_BL", "UpperLeg_BR",
         "LowerLeg_FL", "LowerLeg_FR", "LowerLeg_BL", "LowerLeg_BR"]
QUAD_JOINTS = ["Root", "Neck", "Tail1", "Tail2", "Shoulder_FL", "Shoulder_FR", "Hip_BL", "Hip_BR", "Knee_FL",
               "Knee_FR", "Knee_BL", "Knee_BR"]  # copy of CreaturePose.QuadJoints, checked in QA
BALL_JOINTS = QUAD_JOINTS[1:]
WOLF_PARTS = PARTS + ["Jaw"]  # only the wolf has a movable lower jaw (wolf.py)


@dataclass
class Species:
    """Everything that differs per animal; the QA limits are rescaled to the animal, none are dropped."""
    name: str  # "Deer"
    asset_id: str
    description: str
    generator_rel: str
    min_tris: int
    max_tris: int  # per part (QA) and maxTrianglesPerMesh (spec)
    max_total: int  # maxTriangles (spec)
    max_materials: int
    withers_range: tuple  # top of the body loft (island 0 of the torso), studs
    max_torso_top: float  # neck mane / hump may rise above the withers up to this
    ball_radius: float  # studs, QA ball inside both parts of a rotating joint
    root_pos: tuple
    root_box: dict  # sizeStuds, centreStuds
    hip_height: float
    knee_ratio_range: tuple  # carpus height / shoulder-joint height
    max_tail_drop_deg: float
    shoulder: tuple  # right-side shoulder joint position
    carpus: tuple  # right-side Knee_F joint position
    tail_chain: tuple  # TAIL1, TAIL2, TAIL_TIP
    joints: list
    build_all: object
    colour_zones: dict = field(default_factory=dict)
    extra_poses: dict = field(default_factory=dict)  # preview-only poses (label -> {joint: xyz})
    extra_pose_note: str = ""
    anatomy: dict = field(default_factory=dict)
    head_view_pad: float = 0.05
    tip_checks: list = field(default_factory=list)  # (part, point studs, radius, material) colour QA

    @property
    def prefix(self):
        return self.name + "_"

    @property
    def root_name(self):
        return "ROOT | " + self.name

    @property
    def main_collection(self):
        return "Eldoria | " + self.name

    @property
    def source_rel(self):
        return f"assets/source/{self.asset_id}.blend"

    @property
    def spec_rel(self):
        return f"assets/specs/{self.asset_id}.json"

    @property
    def names(self):
        return [self.prefix + p for p in PARTS]


# --------------------------------------------------------------------------- organic helpers
def V(s, p):
    """Mirror a right-side design point (x >= 0) to side s (+1 right, -1 left)."""
    return Vector((s * p[0], p[1], p[2]))


def _cr(vals, u):
    """Catmull-Rom value at parameter u over the control values."""
    m = len(vals)
    i = min(int(u), m - 2)
    t = u - i
    p0, p1, p2, p3 = vals[max(i - 1, 0)], vals[i], vals[i + 1], vals[min(i + 2, m - 1)]
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def spline_rings(ctrl, n):
    """Resample control rows (any number of floats per row, first = the axis coordinate) to n smooth rows."""
    cols = list(zip(*ctrl))
    out = []
    for i in range(n):
        u = i * (len(ctrl) - 1) / (n - 1)
        out.append(tuple(_cr(list(c), u) for c in cols))
    zs = [r[0] for r in out]
    if any(b <= a for a, b in zip(zs, zs[1:])):
        raise ValueError("spline_rings: axis coordinate is not strictly increasing")
    return out


class Body:
    """Closed body loft along +Z built from smooth rings (z, top_y, bottom_y, half_width)."""

    def __init__(self, ctrl, n=22):
        self.rings = spline_rings(ctrl, n)

    def at(self, z):
        for (za, ta, ba, wa), (zb, tb, bb, wb) in zip(self.rings, self.rings[1:]):
            if za <= z <= zb:
                t = (z - za) / (zb - za)
                return ta + (tb - ta) * t, ba + (bb - ba) * t, wa + (wb - wa) * t
        raise ValueError(z)

    def add(self, g, y0, mat, segs=20, e=2.1, cap0=0.05, cap1=0.05):
        z0, z1 = self.rings[0][0], self.rings[-1][0]
        prof = []
        for z, top, bot, hw in self.rings:
            centre = (top + bot) / 2
            prof.append(((z - z0) / (z1 - z0), hw, (top - bot) / 2, 0.0, y0 - centre))
        cr.tube(g, (0, y0, z0), (0, y0, z1), prof, mat, segs=segs, e=e, cap0=cap0, cap1=cap1)

    def rel(self, c):
        """(0 = belly line .. 1 = back line, signed |x| / half width) of a point on the loft."""
        top, bot, hw = self.at(min(max(c.z, self.rings[0][0]), self.rings[-1][0]))
        return (c.y - bot) / max(top - bot, 1e-6), abs(c.x) / max(hw, 1e-6)


def recolour_rings(g, island, segs, fn):
    """Zone colouring along edge loops: fn(pair, angle_deg) -> material name or None.

    Valid for islands built as ring stacks (Body.add, sweep, tube): the side faces are ordered ring pair by
    ring pair, `segs` faces per pair; angle 0 = +X, 90 = ventral (down for a vertical limb), 270 = dorsal.
    Colour edges therefore follow edge loops and never cut through quads.
    """
    f0, _f1 = g.islands[island]
    pairs = (_f1 - f0 - 2 * segs) // segs
    for p in range(pairs):
        for i in range(segs):
            m = fn(p, 360.0 * (i + 0.5) / segs)
            if m:
                g.mats[f0 + p * segs + i] = m
    # End caps (segs triangles each, after the side faces) take the colour of the adjacent ring pair, per sector.
    for i in range(segs):
        g.mats[f0 + pairs * segs + i] = g.mats[f0 + i]  # first cap <- first pair
        g.mats[f0 + pairs * segs + segs + i] = g.mats[f0 + (pairs - 1) * segs + i]  # last cap <- last pair


def near(ang, centre, half):
    """True when ang (degrees) lies within +-half of centre on the circle."""
    return abs((ang - centre + 180.0) % 360.0 - 180.0) <= half


class Limb:
    """Smooth curve through control points with an elliptical radius (rx sideways, rz depth) per point.

    One Limb describes a whole leg; the rigid parts are cut from it with overlap (sweep s0..s1), so the two
    parts share the same surface at the joint and read as one tapering limb.
    """

    def __init__(self, pts, radii):
        self.m = len(pts)
        self.cols = [list(c) for c in zip(*[tuple(p) for p in pts])]
        self.rcols = [list(c) for c in zip(*radii)]

    def pos(self, s):
        s = min(max(s, 0.0), self.m - 1.0)
        return Vector(tuple(_cr(c, s) for c in self.cols))

    def rad(self, s):
        s = min(max(s, 0.0), self.m - 1.0)
        return tuple(_cr(c, s) for c in self.rcols)

    def tangent(self, s, h=0.02):
        a, b = self.pos(s - h), self.pos(s + h)
        return (b - a).normalized()


def sweep(g, limb, s0, s1, n, mat, segs=12, e=2.0, cap0=None, cap1=None, pole1=None):
    """Closed swept tube along limb between control parameters s0..s1 (n rings). Returns the ring parameters.

    Ring frame: width axis = world X projected off the tangent, depth axis = tangent x width (ventral for a
    limb running down or forward). Poles lie along the end tangents (or at pole1 for the last one).
    """
    verts, faces, loops, ss = [], [], [], []
    ends = []
    for k in range(n):
        s = s0 + (s1 - s0) * k / (n - 1)
        ss.append(s)
        pc = limb.pos(s)
        t = limb.tangent(s)
        w = Vector((1, 0, 0)) - t * t.x
        if w.length < 1e-4:
            w = Vector((0, 0, 1)) - t * t.z
        w.normalize()
        d = t.cross(w)
        rx, rz = limb.rad(s)
        base = len(verts)
        for i in range(segs):
            ang = 2 * math.pi * i / segs
            verts.append(pc + w * (rx * cr._se(math.cos(ang), e)) + d * (rz * cr._se(math.sin(ang), e)))
        loops.append(list(range(base, base + segs)))
        ends.append((pc, t, rx, rz))
    for p, q in zip(loops, loops[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([p[i], p[j], q[j], q[i]])
    (p0, t0, rx0, rz0), (p1, t1, rx1, rz1) = ends[0], ends[-1]
    c0 = 0.7 * min(rx0, rz0) if cap0 is None else cap0
    c1 = 0.7 * min(rx1, rz1) if cap1 is None else cap1
    pv0 = len(verts)
    verts.append(p0 - t0 * c0)
    for i in range(segs):
        faces.append([loops[0][(i + 1) % segs], loops[0][i], pv0])
    pv1 = len(verts)
    verts.append(Vector(pole1) if pole1 is not None else p1 + t1 * c1)
    for i in range(segs):
        faces.append([loops[-1][i], loops[-1][(i + 1) % segs], pv1])
    g.add(verts, faces, mat)
    return ss


def ring_mid(ss):
    """Parameter at the middle of each ring pair, for colour zones: ring_mid(ss)[pair]."""
    return [(a + b) / 2 for a, b in zip(ss, ss[1:])]


def leaf(g, a, b, width, thick, mat, segs=12):
    """Rounded leaf (ear) from a to b: width along local X, thickness along local Z. Returns (island, segs, rings)."""
    ts = [0.0, 0.1, 0.28, 0.48, 0.68, 0.84, 0.95, 1.0]
    ws = [0.42, 0.7, 0.92, 1.0, 0.93, 0.72, 0.42, 0.12]
    th = [1.0, 1.0, 0.98, 0.92, 0.82, 0.68, 0.5, 0.3]
    cr.tube(g, a, b, [(t, width * w, thick * q) for t, w, q in zip(ts, ws, th)], mat, segs=segs,
            cap0=thick * 0.6, cap1=width * 0.12)
    return len(g.islands) - 1, segs, len(ts)


def ear_inner(g, a, b, width, thick, mat, shift, segs=10):
    """Inner ear: the same outline, narrower and shorter, sunk into the front face of the outer ear."""
    a2, b2 = a + (b - a) * 0.1, a + (b - a) * 0.9
    off = cr.frame(b - a).transposed()[2].copy()
    if off.y > 0 or off.z > 0:
        off = -off
    leaf(g, a2 + off * shift, b2 + off * shift, width, thick, mat, segs=segs)


# --------------------------------------------------------------------------- gait (CreaturePose.SampleQuad port)
Q_SHOULDER, Q_HIP, Q_KNEE, Q_NECK_NOD = 28, 30, 38, 5
Q_TAIL1, Q_TAIL2, Q_TAIL_LAG = 14, 10, 0.9


def sample_quad(walk_phase, move_blend, idle_time):
    """Python port of CreaturePose.SampleQuad without attack: Motor6D.Transform XYZ degrees per joint.

    Constants copied from src/shared/Eldoria/CreaturePose.luau (Q_*). Preview only; never read by the game.
    """
    mb = min(max(move_blend, 0.0), 1.0)
    idle = 1 - mb
    p = math.fmod(walk_phase, 2 * math.pi)
    t = idle_time
    pa, pb = p, p + math.pi
    breathe, sway = math.sin(t * 2), math.sin(t * 1.3 + 1)
    sh_fl = Q_SHOULDER * math.sin(pa) * mb + 1.2 * breathe * idle
    sh_fr = Q_SHOULDER * math.sin(pb) * mb + 1.2 * breathe * idle
    hip_bl, hip_br = Q_HIP * math.sin(pb) * mb, Q_HIP * math.sin(pa) * mb
    knee = lambda ph: -Q_KNEE * max(0.0, math.cos(ph)) * mb  # noqa: E731
    neck = Q_NECK_NOD * math.sin(2 * p + 0.6) * mb + 1.0 * sway * idle
    tp = t * 1.6
    tail1 = Q_TAIL1 * (math.sin(p) * mb + math.sin(tp) * idle)
    tail2 = Q_TAIL2 * (math.sin(p - Q_TAIL_LAG) * mb + math.sin(tp - Q_TAIL_LAG) * idle)
    r = lambda v: round(v, 2)  # noqa: E731
    return {"Neck": (r(neck), 0, 0), "Tail1": (0, r(tail1), 0), "Tail2": (0, r(tail2), 0),
            "Shoulder_FL": (r(sh_fl), 0, 0), "Shoulder_FR": (r(sh_fr), 0, 0),
            "Hip_BL": (r(hip_bl), 0, 0), "Hip_BR": (r(hip_br), 0, 0),
            "Knee_FL": (r(knee(pa)), 0, 0), "Knee_FR": (r(knee(pb)), 0, 0),
            "Knee_BL": (r(knee(pb)), 0, 0), "Knee_BR": (r(knee(pa)), 0, 0),
            "Jaw": (0, 0, 0)}


def quad_bob(walk_phase, move_blend, idle_time):
    """Root bob in studs from CreaturePose.SampleQuad (Q_BOB 0.05 walking, 0.02 breathing idle)."""
    mb = min(max(move_blend, 0.0), 1.0)
    p = math.fmod(walk_phase, 2 * math.pi)
    return 0.05 * math.sin(2 * p) * mb + 0.02 * math.sin(idle_time * 2) * (1 - mb)


def standard_poses():
    return {
        "idle": sample_quad(0.0, 0.0, 0.8),  # idleTime 0.8 s, standing: breathing and a tail flick
        "walk-contact": sample_quad(math.pi / 2, 1.0, 0.0),  # walkPhase 90 deg: legs at full swing
        "walk-passing": sample_quad(0.0, 1.0, 0.0),  # walkPhase 0: diagonal pair knees fully flexed
    }


# --------------------------------------------------------------------------- scene
def parse_args(prog, sp):
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog=prog)
    p.add_argument("--out", default=str(REPO / sp.source_rel))
    p.add_argument("--spec", default=str(REPO / sp.spec_rel))
    p.add_argument("--render", default=None)
    p.add_argument("--report", default=None)
    p.add_argument("--threads", type=int, default=4)
    return p.parse_args(argv)


def build_scene(sp):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    geos = sp.build_all()
    col = bpy.data.collections.new(sp.main_collection)
    scene.collection.children.link(col)
    root = bpy.data.objects.new(sp.root_name, None)
    root.empty_display_type = "ARROWS"
    root.empty_display_size = 0.2
    col.objects.link(root)
    objs = {}
    for part in PARTS:
        obj = bpy.data.objects.new(sp.prefix + part, cr.make_mesh(sp.prefix + part, geos[part]))
        col.objects.link(obj)
        obj.parent = root
        obj.matrix_parent_inverse = Matrix.Identity(4)
        objs[part] = obj
    bpy.context.view_layer.update()
    return geos, root, objs


def measure(objs):
    out = {}
    for part in PARTS:
        centre, size, lo, hi = cr.bbox_studs(objs[part])
        out[part] = {"centre": [round(c + 0.0, 4) for c in centre], "size": [round(c + 0.0, 4) for c in size],
                     "lo": [round(c, 4) for c in lo], "hi": [round(c, 4) for c in hi]}
    return out


def overall(meas):
    lo = [min(meas[p]["lo"][i] for p in PARTS) for i in range(3)]
    hi = [max(meas[p]["hi"][i] for p in PARTS) for i in range(3)]
    return {"lo": lo, "hi": hi, "size": [round(hi[i] - lo[i], 4) for i in range(3)]}


def side_of(name):
    """(x sign, z sign) expected for a part or joint name: L = -X, R = +X, F = -Z, B = +Z; 0 = free."""
    xs = zs = 0
    for suffix, x, z in (("_FL", -1, -1), ("_FR", 1, -1), ("_BL", -1, 1), ("_BR", 1, 1)):
        if name.endswith(suffix):
            xs, zs = x, z
    if name in ("Head", "Neck"):
        zs = -1
    if name.startswith("Tail"):
        zs = 1
    return xs, zs


def qa(sp, geos, root, objs):
    report = {"parts": {}, "errors": [], "warnings": []}
    err = report["errors"]
    total = 0
    meas = measure(objs)
    if sorted(o.name for o in bpy.data.objects if o.type == "MESH") != sorted(sp.names):
        err.append("mesh object names differ from the 12 expected part names")
    if [j[0] for j in sp.joints] != QUAD_JOINTS:
        err.append("joint order differs from CreaturePose.QuadJoints")
    for part in PARTS:
        obj = objs[part]
        r = cc.qa_mesh(obj, max_tris=sp.max_tris, max_materials=sp.max_materials)
        r["bbox"] = meas[part]
        report["parts"][part] = r
        err += [f"{part}: {e}" for e in r["errors"]]
        if r["triangles"] < sp.min_tris:
            err.append(f"{part}: {r['triangles']} tris < {sp.min_tris}")
        if obj.parent is not root:
            err.append(f"{part}: not a direct child of {sp.root_name}")
        if obj.name != sp.prefix + part:
            err.append(f"{part}: bad object name {obj.name}")
        cx, cz = meas[part]["centre"][0], meas[part]["centre"][2]
        n = len(obj.data.vertices)
        bx = sum(v.co.x for v in obj.data.vertices) / n
        by = sum(v.co.y for v in obj.data.vertices) / n
        xs, zs = side_of(part)
        if xs and not (cx * xs > 0 and bx * xs < 0):
            err.append(f"{part}: wrong side, Roblox X {cx}, Blender X {bx:.3f}")
        if not xs and abs(cx) > 1e-3:
            err.append(f"{part}: centre part not centred (Roblox X {cx})")
        if zs and not (cz * zs > 0 and by * zs > 0):
            err.append(f"{part}: wrong front/back, Roblox Z {cz}, Blender Y {by:.3f}")
        total += r["triangles"]
    for name, parent, child, pos in sp.joints:
        xs, zs = side_of(name)
        if xs and not pos[0] * xs > 0:
            err.append(f"joint {name}: x {pos[0]} on the wrong side")
        if zs and not pos[2] * zs > 0:
            err.append(f"joint {name}: z {pos[2]} on the wrong end")
        if child != name and side_of(child) != side_of(name) and name != "Root" and xs:
            err.append(f"joint {name}: child {child} on another side")
    if root.parent is not None or any(abs(x) > 1e-9 for x in root.location) or any(
            abs(x) > 1e-9 for x in root.rotation_euler) or any(abs(x - 1) > 1e-9 for x in root.scale):
        err.append("ROOT not at identity")
    report["totalTriangles"] = total
    if total > sp.max_total:
        err.append(f"total {total} tris > {sp.max_total}")
    ov = overall(meas)
    report["bboxStuds"] = ov
    if abs(ov["lo"][1]) > 0.01:
        err.append(f"lowest y {ov['lo'][1]} not at ground")
    for leg in ("FL", "FR", "BL", "BR"):
        if abs(meas["LowerLeg_" + leg]["lo"][1]) > 0.01:
            err.append(f"LowerLeg_{leg}: lowest y {meas['LowerLeg_' + leg]['lo'][1]} not at ground")
    # Withers = top of the body loft (first island of the torso, built in studs).
    tg = geos["Torso"]
    f0, f1 = tg.islands[0]
    withers = round(max(tg.verts[i].y for f in tg.faces[f0:f1] for i in f), 4)
    report["withersStuds"] = withers
    report["torsoTopStuds"] = meas["Torso"]["hi"][1]
    lo_w, hi_w = sp.withers_range
    if not lo_w <= withers <= hi_w:
        err.append(f"withers {withers} outside {sp.withers_range}")
    if meas["Torso"]["hi"][1] > sp.max_torso_top:
        err.append(f"torso top {meas['Torso']['hi'][1]} > {sp.max_torso_top}")
    if abs(sp.root_box["centreStuds"][1] - sp.root_pos[1]) > 1e-9:
        err.append("rootBox centre differs from Root joint")
    if abs((sp.root_box["centreStuds"][1] - sp.root_box["sizeStuds"][1] / 2) - sp.hip_height) > 1e-6:
        err.append("rootBox bottom differs from hipHeightStuds")
    ratio = sp.carpus[1] / sp.shoulder[1]
    report["frontKneeHeightRatio"] = round(ratio, 3)
    if not sp.knee_ratio_range[0] <= ratio <= sp.knee_ratio_range[1]:
        err.append(f"Knee_F height ratio {ratio:.3f} outside {sp.knee_ratio_range}")
    report["tailDropDegrees"] = []
    t1, t2, tip = sp.tail_chain
    for a, b in ((t1, t2), (t2, tip)):
        d = Vector(b) - Vector(a)
        drop = math.degrees(math.atan2(-d.y, math.hypot(d.x, d.z)))
        report["tailDropDegrees"].append(round(drop, 2))
        if d.z <= 0 or drop > sp.max_tail_drop_deg:
            err.append(f"tail segment drops {drop:.1f} deg (> {sp.max_tail_drop_deg}) or does not point to +Z")
    solids = {p: cr.Solid(geos[p]) for p in PARTS}
    by_name = {j[0]: j for j in sp.joints}
    report["jointBalls"] = []
    for jn in BALL_JOINTS:
        _n, parent, child, pos = by_name[jn]
        for part in (parent, child):
            outside, n = cr.ball_outside(solids[part], pos, sp.ball_radius)
            report["jointBalls"].append({"joint": jn, "part": part, "radius": sp.ball_radius, "outside": outside,
                                         "samples": n})
            if outside:
                err.append(f"joint {jn}: ball r={sp.ball_radius} not inside {part} ({outside}/{n} outside)")
    # Colour QA: the faces around a tip point must really carry the claimed material (zone thresholds can miss).
    for part, pt, radius, mat in sp.tip_checks:
        g = geos[part]
        near = [k for k, f in enumerate(g.faces)
                if (sum((g.verts[i] for i in f), Vector()) / len(f) - Vector(pt)).length <= radius]
        hit = sum(1 for k in near if g.mats[k] == mat)
        report.setdefault("tipChecks", []).append({"part": part, "point": list(pt), "material": mat,
                                                   "faces": len(near), "matching": hit})
        if not near or hit < len(near) / 2:
            err.append(f"tip check: {part} faces near {pt} are not {mat} ({hit}/{len(near)})")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        err.append("absolute paths stored")
    return report


def round_up(n, step):
    return int(math.ceil(n / step) * step)


def spec_dict(sp, report, meas, poses):
    mats = []
    for name in sorted({m for p in PARTS for m in report["parts"][p]["material_names"]}):
        rgb, metallic, rough = cc.PALETTE[name]
        mats.append({"name": name, "baseColourLinearRGB": [round(cc.srgb_to_linear(c / 255.0), 5) for c in rgb],
                     "srgb255": list(rgb), "metallic": metallic, "roughness": rough})
    parts = []
    for part in PARTS:
        r = report["parts"][part]
        parts.append({"name": sp.prefix + part, "tris": r["triangles"], "materials": r["material_names"],
                      "bboxCentreStuds": meas[part]["centre"], "bboxSizeStuds": meas[part]["size"]})
    ov = overall(meas)
    total = sum(p["tris"] for p in parts)
    return {
        "id": sp.asset_id,
        "renderReview": "renders reviewed by the implementing agent and the coordinating agent on 2026-12-25; "
                        "owner review pending",
        "category": "creature",
        "creature": sp.name,
        "rigKind": "Quad",
        "status": "draft, not verified in Studio",
        "description": sp.description,
        "source": sp.source_rel,
        "generator": sp.generator_rel,
        "provenance": "procedural, own work (generated by the script above; no external mesh, texture or reference "
                      "mesh was used). Project licence applies; no third-party rights involved",
        "units": {
            "blenderUnit": "metre", "studM": cc.STUD_M,
            "blenderAxes": "Z up, front faces Blender -Y",
            "robloxFromBlender": "Roblox X = -Blender X, Roblox Y = Blender Z, Roblox Z = Blender Y (studs = metres / studM)",
            "robloxAxes": "X right, Y up, Z back, front faces Roblox -Z, ground y = 0",
            "leftRightRule": "_FL/_BL parts at Roblox X < 0 (Blender +X); _FR/_BR parts at Roblox X > 0 (Blender -X); "
                             "F parts at Roblox Z < 0, B parts and tails at Roblox Z > 0",
        },
        "measuredFrom": "reopened .blend (save -> reopen -> measure)",
        "maxTriangles": round_up(total * 1.1, 250),
        "maxTrianglesPerMesh": round_up(max(p["tris"] for p in parts) * 1.1, 250),
        "bboxStuds": ov,
        "withersStuds": report["withersStuds"],
        "torsoTopStuds": meas["Torso"]["hi"][1],
        "withersNote": "withers = top of the body loft (highest point of the back line); torsoTop includes any "
                       "neck mane or fluff above it",
        "meshTransforms": f"all 12 meshes are flat children of '{sp.root_name}' with identity transforms; "
                          "vertices baked in rest-pose space, mesh pivot = world origin; no root mesh",
        "rootBox": {**sp.root_box, "hipHeightStuds": sp.hip_height},
        "budgets": {"minTrisPerPart": sp.min_tris, "maxTrisPerPart": sp.max_tris, "maxTrisTotal": sp.max_total,
                    "maxMaterialsPerPart": sp.max_materials, "note": "project targets, not verified Roblox limits"},
        "totalTriangles": total,
        "parts": parts,
        "joints": [{"name": n, "parentPart": ("HumanoidRootPart" if p == "HumanoidRootPart" else sp.prefix + p),
                    "childPart": sp.prefix + c, "positionStuds": [round(x + 0.0, 4) for x in pos]}
                   for n, p, c, pos in sp.joints],
        "jointPositionNote": "design constants of the rest pose (Roblox axes). Each Motor6D pivot sits at "
                             "positionStuds: C0 = parentPart.CFrame:Inverse() * CFrame.new(positionStuds), "
                             "C1 = childPart.CFrame:Inverse() * CFrame.new(positionStuds) (axis-aligned). QA checks "
                             f"a ball of radius {sp.ball_radius} studs around each rotating joint lies inside both parts",
        "anatomy": {"kneeFlexion": "all four knees flex with negative X (lower leg folds back toward +Z)",
                    "tail": f"rest axis along +Z, Tail1/Tail2 drop {report['tailDropDegrees']} degrees below "
                            "horizontal (negative = rises); sway about Y",
                    "frontKneeHeightRatio": report["frontKneeHeightRatio"], **sp.anatomy},
        "colourZones": sp.colour_zones,
        "materials": mats,
        "vertexColourExport": {
            "why": "Roblox ignores material colours; the colour is carried per corner by an FBX vertex-colour "
                   "attribute",
            "command": "blender --background --factory-startup --disable-autoexec "
                       f"{sp.source_rel} --python tools/gen/export_vertex_colors.py -- "
                       f"assets/export/handoff/{sp.name.lower()}-color {sp.name}",
            "output": f"assets/export/handoff/{sp.name.lower()}-color/{sp.name}.fbx (git-ignored)",
            "verified": "Blender round trip only (export_vertex_colors.py --self-test); how Roblox reads FBX "
                        "vertex colours is UNVERIFIED",
        },
        "previewPosesDegrees": {
            "note": "Motor6D.Transform XYZ degrees, Roblox axes; +X swings a hanging limb forward. idle, "
                    "walk-contact and walk-passing are CreaturePose.SampleQuad values (idleTime 0.8 s; walkPhase "
                    "pi/2 and 0, moveBlend 1) ported in tools/gen/creatures/wildlife_common.py sample_quad"
                    + (". " + sp.extra_pose_note if sp.extra_pose_note else ""),
            **{k: {j: list(a) for j, a in v.items()} for k, v in poses.items()}},
        "unverified": ["Studio import and scale feel", "animation seams", "hitbox and collision",
                       "vertex-colour baking and Roblox reading of FBX vertex colours", "Roblox triangle and "
                       "moderation limits", "Motor6D C0/C1 built from these positions in Studio"],
    }


def posed_copies(sp, label, pose):
    col = bpy.data.collections.new(f"PREVIEW | {label}")
    bpy.context.scene.collection.children.link(col)
    cfs = cr.pose_matrices([(n, p, c, pos) for n, p, c, pos in sp.joints if p != "HumanoidRootPart"], pose,
                           "Torso")
    for part in PARTS:
        src = bpy.data.objects[sp.prefix + part]
        o = bpy.data.objects.new(f"{label} | {src.name}", src.data)
        o.matrix_world = cr.blender_matrix(cfs[part])
        col.objects.link(o)
    return col


def render_all(sp, out_dir, threads, poses):
    out = Path(out_dir)
    if not out.is_absolute():
        out = REPO / out
    files = []
    main = bpy.data.collections[sp.main_collection]
    posed = {k: posed_copies(sp, k, v) for k, v in poses.items()}
    cr.set_visible({sp.main_collection})
    lo, hi = cr.world_bounds(main)
    files += cc.render_views(out, "standing-", lo, hi,
                             views=("front", "side", "back", "three-quarter", "left-three-quarter"),
                             resolution=(900, 700), threads=threads, samples=32)
    head = bpy.data.objects[sp.prefix + "Head"]
    hlo, hhi = cc.bounds(head)
    pad = Vector((sp.head_view_pad,) * 3)
    files += cc.render_views(out, "head-", hlo - pad, hhi + pad, views=("front", "side", "three-quarter"),
                             resolution=(640, 640), threads=threads, samples=32, margin=1.1)
    for label, col in posed.items():
        cr.set_visible({col.name})
        lo, hi = cr.world_bounds(col)
        prefix = f"{label}-PREVIEW-ONLY-" if label in sp.extra_poses else f"{label}-"
        files += cc.render_views(out, prefix, lo, hi, views=("side", "three-quarter"), resolution=(900, 700),
                                 threads=threads, samples=32)
    return files


def run(sp, prog):
    args = parse_args(prog, sp)
    out, spec_path = Path(args.out).resolve(), Path(args.spec).resolve()
    for f in (out, spec_path):
        if f.exists():
            raise SystemExit(f"{f} exists; refusing to overwrite (use a scratch path or remove your own file)")
    print("BLENDER", bpy.app.version_string)
    geos, root, objs = build_scene(sp)
    report = qa(sp, geos, root, objs)
    for part in PARTS:
        r = report["parts"][part]
        print(f"QA {part:12s} tris={r['triangles']:5d} mats={r['materials']} size={r['bbox']['size']} "
              f"centre={r['bbox']['centre']} errors={r['errors']}")
    print(f"TOTAL tris={report['totalTriangles']} bbox={report['bboxStuds']} withers={report['withersStuds']} "
          f"torsoTop={report['torsoTopStuds']} tailDrop={report['tailDropDegrees']} "
          f"kneeRatio={report['frontKneeHeightRatio']}")
    for b in report["jointBalls"]:
        print(f"BALL {b['joint']:12s} {b['part']:12s} outside={b['outside']}/{b['samples']}")
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    bpy.ops.wm.open_mainfile(filepath=str(out))
    objs2 = {p: bpy.data.objects[sp.prefix + p] for p in PARTS}
    meas = measure(objs2)
    bad = []
    for part in PARTS:
        for mk in ("centre", "size"):
            for a, b in zip(report["parts"][part]["bbox"][mk], meas[part][mk]):
                if abs(a - b) > BBOX_TOL:
                    bad.append(f"{part} {mk} {a} vs {b}")
        if not (objs2[part].parent and objs2[part].parent.name == sp.root_name):
            bad.append(f"{part}: parent lost")
        tris = cc.triangle_count(objs2[part])
        if tris != report["parts"][part]["triangles"]:
            bad.append(f"{part}: tris {tris} after reopen")
        if [s.name for s in objs2[part].data.materials if s] != report["parts"][part]["material_names"]:
            bad.append(f"{part}: materials changed after reopen")
    print("REOPEN re-measure mismatches:", bad)
    if bad:
        raise SystemExit("reopen check failed: " + "; ".join(bad))
    poses = {**standard_poses(), **sp.extra_poses}
    spec = spec_dict(sp, report, meas, poses)
    cc.write_json(spec_path, spec)
    print(f"SPEC {spec_path}")
    if args.render:
        for f in render_all(sp, args.render, args.threads, poses):
            print("RENDER", f)
