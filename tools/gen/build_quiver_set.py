"""Human / bandit quiver set: one body with strap, three fill levels (empty, few, full).

Local build only: no upload, no Studio, no src/ edits, not wired into the character kits. Runs inside Blender's bundled
Python:

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_quiver_set.py -- --only eldoria-accessory-quiver-human-empty-v1 [--force]

  --force          overwrite an existing .blend and spec (refused otherwise); needs --only
  --hash-only      build in memory, compare the mesh hashes with the spec, write nothing
  --lineup [FBX]   only render the owner lineup; FBX = optional export of the old human Quiver to compare with

Frames (this is the accessory convention of tools/gen/characters, NOT the weapon convention of build_bow_set.py)
  design    studs, character frame of chars_common: Z up, face -Y, character left +X, feet at z = 0.
  .blend    metres, same axes, origin = BodyBackAttachment.
  FBX       as chars_common.export_fbx: vertices in metres plus the exporter's -90 degree X rotation and scale 100 on
            the model; the effective file coordinates are (x, z, -y) in cm.
  Roblox    chars_common.blender_to_roblox: (-x, z, y), character faces -Z. PREDICTED, not measured in Studio.

The body (tube, trim, strap, buckle) comes from one shared builder and is joined first, so its vertices, faces and colours
are bit-identical in all three meshes. The arrows only move the bounding box, and a MeshPart pivots on the centre of its
box: handleAttachmentPositionStuds in each spec compensates for that.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "characters"))
import build_bow_set as B  # noqa: E402  (read-only helpers and the colours of the plain arrow)
import chars_common as cc  # noqa: E402
import common as C  # noqa: E402

REPO = B.REPO
STUD = C.STUD
ATTACHMENT = "BodyBackAttachment"
BODY_PART, ORIGIN = cc.R15_ATTACHMENTS[ATTACHMENT][0], Vector(cc.R15_ATTACHMENTS[ATTACHMENT][1])
CLOTH_M = 0.01  # cloth margin kept free around the UpperTorso
PLAIN = B.PARAMS["eldoria-weapon-arrow-plain-v1"]
PRED = "PREDICTED - not measured in Studio"
OLD_QUIVER = {"accessory": "Quiver", "assetId": "rbxassetid://76198985993728", "kitId": "CHR-HUM-023",
              "source": "assets/catalog/roblox-asset-ids.md"}

# Shared body. Studs; "t" runs along the tube axis, 0 = tube centre, positive toward the opening.
BODY = {
    "seed": 31,
    "sides": 10,
    "centre": (-0.30, 0.935, 3.25),
    "leanDeg": 20.0,  # toward the character's right shoulder (-X)
    "bottom": (-0.73, 0.205), "mouth": (0.74, 0.278), "inner": (0.74, 0.240), "floor": (0.28, 0.222),  # t, radius
    "rim": [(0.234, 0.680), (0.300, 0.680), (0.306, 0.770), (0.234, 0.770)],  # radius, t
    "base": [(-0.765, 0.150), (-0.725, 0.236), (-0.600, 0.240)],  # t, radius
    "upperBand": [(0.250, 0.430), (0.300, 0.500), (0.250, 0.570)],  # radius, t
    "cord": [(-0.530, 0.244), (-0.430, 0.249)],  # t, radius: turns of cord that hold the lower lug
    "knot": ((0.10, 0.245, -0.480), (0.09, 0.06, 0.12)),  # tube frame: position, size
    "lugs": {"upper": ((-0.475, 0.658, 3.725), (0.21, 0.076, 0.20)), "lower": ((-0.125, 0.690, 2.775), (0.19, 0.12, 0.17))},
    "strapWidth": 0.15, "strapThick": 0.045,
    # inner face of the strap and its outward normal: from the upper lug over the right shoulder, down across the
    # chest, round the left side under the arm and back up to the lower lug
    "strap": [
        ((-0.475, 0.632, 3.725), (0, 1, 0)), ((-0.660, 0.622, 3.920), (0, 1, 0.35)),
        ((-0.745, 0.540, 4.060), (0, 0.5, 0.87)), ((-0.815, -0.545, 4.060), (0, -0.5, 0.87)),
        ((-0.760, -0.625, 3.920), (0, -1, 0.35)), ((-0.250, -0.640, 3.510), (0, -1, 0)),
        ((0.350, -0.640, 3.060), (0, -1, 0)), ((0.930, -0.620, 2.670), (0.25, -1, 0)),
        ((1.062, -0.530, 2.600), (0.87, -0.5, 0)), ((1.062, 0.530, 2.480), (0.87, 0.5, 0)),
        ((0.930, 0.620, 2.480), (0.25, 1, 0)), ((0.400, 0.632, 2.600), (0, 1, 0)),
        ((-0.125, 0.645, 2.775), (0, 1, 0)),
    ],
    "buckleSegment": (5, 0.42),  # strap segment and position on it
    "buckle": {"outer": (0.115, 0.105), "inner": (0.083, 0.070), "sink": 0.012, "rise": 0.034},  # half width, half length
}
# Upper 35-38 % of the plain arrow: nock end up, no head, the lower part does not exist. Metres, z = 0 at the nock seat.
ARROW = {
    "topLengthM": 0.2850,
    "nockEnd": -0.0055, "nockCollar": 0.0140, "radius": 0.0042, "nockRadius": 0.0052,
    "vane": [(0.0190, 0.0012), (0.0235, 0.0182), (0.0700, 0.0150), (0.1130, 0.0012)],  # plain outline, 4 points
    "vaneHalf": 0.0008,
    "wallMarginStuds": 0.008,
}
# Each arrow: floor radius, floor angle, opening radius, opening angle, roll (degrees), depth below the floor (studs)
SETS = {
    "eldoria-accessory-quiver-human-empty-v1": {"fill": "empty", "maxTris": 500, "arrows": []},
    "eldoria-accessory-quiver-human-few-v1": {"fill": "few", "maxTris": 800, "arrows": [
        (0.08, 200, 0.185, 172, 20, 0.020), (0.10, 120, 0.165, 108, 75, 0.060), (0.06, 330, 0.185, 20, 45, 0.030),
        (0.10, 250, 0.170, 262, 5, 0.050), (0.03, 60, 0.060, 330, 100, 0.090)]},
    "eldoria-accessory-quiver-human-full-v1": {"fill": "full", "maxTris": 1200, "arrows": [
        (0.150, 0, 0.190, 4, 8, 0.030), (0.150, 45, 0.188, 46, -10, 0.080), (0.140, 90, 0.190, 92, 14, 0.020),
        (0.150, 135, 0.186, 134, -6, 0.060), (0.150, 180, 0.190, 184, 10, 0.035), (0.140, 225, 0.188, 226, -14, 0.095),
        (0.150, 270, 0.190, 268, 6, 0.025), (0.150, 315, 0.186, 318, -9, 0.070), (0.055, 20, 0.075, 30, 18, 0.045),
        (0.055, 110, 0.080, 118, -16, 0.100), (0.055, 200, 0.075, 212, 12, 0.055), (0.055, 290, 0.080, 296, -8, 0.085)]},
}
ARROW_COUNT = {"empty": 0, "few": 5, "full": 12}  # required number, checked against the finished parts
KNOWN_CUTS = {
    "status": "known, not fixed; measured once on the exported FBX of the existing human accessories, not checked by the build",
    "Jerkin_Leather": "skirt, one crossed chest strap and brass ring (see jerkinFit.notCovered)",
    "Mantle_Ranger": "capelet and cloak cut the tube, rim, upper band and arrows; the capelet also the strap, buckle and upper "
                     "lug, the cloak also the cord and base cap",
    "Hood_Ranger": "cuts the tube, rim and strap, in the full variant also the arrows",
    "note": "all three belong to the Waldlaeufer set, so this quiver does not fit that set as it is",
}
FILL_RULE = {
    "unit": "absolute number of arrows the character carries, not a share of maxStack",
    "rule": [{"minArrows": 0, "maxArrows": 0, "fill": "empty", "id": "eldoria-accessory-quiver-human-empty-v1"},
             {"minArrows": 1, "maxArrows": 9, "fill": "few", "id": "eldoria-accessory-quiver-human-few-v1"},
             {"minArrows": 10, "maxArrows": None, "fill": "full", "id": "eldoria-accessory-quiver-human-full-v1"}],
    "note": "maxStack 99 of Arrow in ItemData is only a placeholder, so the limits do not depend on it. Used by slice 3e "
            "(docs/RANGED-ANIMATION.md section 9); nothing reads it yet.",
}
MATERIALS = {
    "leather": ("Quiver | brown leather", "#80532F", 0.75), "dark": ("Quiver | dark leather", "#4A2E1C", 0.8),
    "brass": ("Quiver | brass", "#C9A043", 0.45, 1.0),
    "wood": ("Quiver | ash wood and cord", PLAIN["materials"]["wood"][1], 0.75),
    "vane": ("Quiver | goose feather", PLAIN["materials"]["vane"][1], 0.85),
}
r, vec, both = B.r, B.vec, B.both


# ---------------------------------------------------------------- frames
def tube_matrix():
    """Tube frame (studs, z along the axis toward the opening) -> design frame (studs)."""
    return Matrix.Translation(Vector(BODY["centre"])) @ Matrix.Rotation(-math.radians(BODY["leanDeg"]), 4, "Y")


def to_build(p):
    """Design studs -> .blend metres (origin = attachment)."""
    return (Vector(p) - ORIGIN) * STUD


def to_design(p):
    return Vector(p) / STUD + ORIGIN


def handle_offset(lo, hi):
    """Attachment position in the Handle (studs, Roblox axes): the attachment relative to the bbox centre."""
    return Vector(cc.blender_to_roblox(tuple(-(lo + hi) / 2 / STUD)))


def bounds(points):
    return Vector([min(p[i] for p in points) for i in range(3)]), Vector([max(p[i] for p in points) for i in range(3)])


# ---------------------------------------------------------------- solids
def ring(t, radius, sides=None):
    n = sides or BODY["sides"]
    return [Vector((radius * math.cos(a), radius * math.sin(a), t)) for a in
            (2 * math.pi * (k + 0.5) / n for k in range(n))]


def closed_loops(loops):
    """Closed solid through equally sized loops that end where they start (a ring)."""
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in lo] for lo in loops]
    n = len(loops[0])
    for a, b in zip(vr, vr[1:] + vr[:1]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    return bm


def lathe_ring(profile):
    """(radius, t) section turned round the tube axis."""
    n = BODY["sides"]
    return closed_loops([[Vector((q * math.cos(a), q * math.sin(a), t)) for q, t in profile] for a in
                         (2 * math.pi * (k + 0.5) / n for k in range(n))])


def strap_frames():
    """(inner point, tangent, width direction, normal) for every strap station."""
    pts = [Vector(p) for p, _ in BODY["strap"]]
    out = []
    for i, (p, n) in enumerate(BODY["strap"]):
        n = Vector(n).normalized()
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        b = t.cross(n).normalized()
        out.append((Vector(p), t, b, b.cross(t).normalized()))
    return out


def frame_box(o, axes, half):
    """Rings of a box for B.skin: along axes[2]."""
    x, y, z = axes
    return [[o + x * sx * half[0] + y * sy * half[1] + z * sz * half[2] for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            for sz in (-1, 1)]


class Build:
    """Emits parts in metres and remembers name, colour rule and group of each one in join order."""

    def __init__(self, aid):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.aid, self.P = aid, SETS[aid]
        self.asset = C.begin_asset(
            C.new_library(), aid, f"Human quiver {self.P['fill']} v1", kind="ITEM", origin="grip", max_tris=self.P["maxTris"],
            props={"roblox_import": "accessory convention, see tools/gen/build_quiver_set.py; 1 stud = 0.28 m",
                   "attachment_point": f"{ATTACHMENT} (0, 0, 0)", "eldoria_origin": "grip", "eldoria_attachment": ATTACHMENT,
                   "eldoria_body_part": BODY_PART, "eldoria_fill": self.P["fill"]})
        self.mats = {k: C.material(*v) for k, v in MATERIALS.items()}
        self.parts = []  # (name, object, matrix part -> .blend)

    def add(self, name, bm, mats, matrix, smooth=True, angle=40.0):
        """matrix: part frame -> design studs."""
        world = Matrix.Scale(STUD, 4) @ Matrix.Translation(-ORIGIN) @ matrix
        keys = mats if isinstance(mats, tuple) else (mats,)
        o = C.emit(self.asset, name, bm, [self.mats[k] for k in keys], world, smooth=smooth, angle=angle)
        self.parts.append((name, o, world))
        return o


def build_body(b):
    """The part every variant shares."""
    T, I, P = tube_matrix(), Matrix.Identity(4), BODY
    rings = [ring(*P[k]) for k in ("bottom", "mouth", "inner", "floor")]
    b.add("tube", B.skin(rings, lambda i, k: 0 if i < 2 else 1), ("leather", "dark"), T)
    b.add("rim", lathe_ring(P["rim"]), "brass", T, angle=50)
    b.add("base cap", B.skin([ring(*q) for q in P["base"]]), "brass", T, angle=50)
    b.add("upper band", lathe_ring(P["upperBand"]), "dark", T, angle=70)
    b.add("cord", B.skin([ring(*q) for q in P["cord"]]), "wood", T, angle=50)
    at, size = P["knot"]
    axes = [Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))]
    b.add("cord knot", B.skin(frame_box(Vector(at), axes, [s / 2 for s in size])), "wood", T, smooth=False)
    for key, (at, size) in P["lugs"].items():
        b.add(f"lug {key}", B.skin(frame_box(Vector(at), axes, [s / 2 for s in size])), "dark", I, smooth=False)

    w, h = P["strapWidth"] / 2, P["strapThick"]
    fr = strap_frames()
    b.add("strap", B.skin([[p - d * w, p + d * w, p + d * w + n * h, p - d * w + n * h] for p, _, d, n in fr]), "dark", I,
          angle=35)

    seg, f = P["buckleSegment"]
    p0, p1 = fr[seg][0], fr[seg + 1][0]
    o, t = p0.lerp(p1, f), (p1 - p0).normalized()
    n = fr[seg][3].lerp(fr[seg + 1][3], f)
    d = t.cross(n).normalized()
    n = d.cross(t).normalized()
    q = P["buckle"]
    lo, hi = h - q["sink"], h + q["rise"]
    loops = []
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        a, c = [o + d * sx * s[0] + t * sy * s[1] for s in (q["inner"], q["outer"])]
        loops.append([a + n * lo, c + n * lo, c + n * hi, a + n * hi])
    b.add("buckle", closed_loops(loops), "brass", I, smooth=False)
    mid = o + n * (h + 0.018)
    b.add("buckle tongue", B.skin(frame_box(mid + t * 0.004, [d, n, t], (0.013, 0.022, 0.092))), "brass", I, smooth=False)
    # loose end of the strap: tucked under the lower bar, lies on the strap and tapers
    tail = [(0.040, 0.050, 0.0), (0.330, 0.028, 0.006)]
    b.add("strap end", B.skin([[o + t * s + d * x * hw + n * (h - 0.012 + lift + y) for x, y in
                                ((-1, 0), (1, 0), (1, 0.034), (-1, 0.034))] for s, hw, lift in tail]), "dark", I, smooth=False)


def arrow_matrix(row):
    """Arrow frame (metres, z from the nock down the shaft, as the plain arrow) -> design studs."""
    fr, fa, mr, ma, roll, sink = row
    t0, t1 = BODY["floor"][0], BODY["mouth"][0]
    a = Vector((fr * math.cos(math.radians(fa)), fr * math.sin(math.radians(fa)), t0))
    c = Vector((mr * math.cos(math.radians(ma)), mr * math.sin(math.radians(ma)), t1))
    up = (c - a).normalized()
    nock = a - up * sink + up * (ARROW["topLengthM"] / STUD)
    x = Vector((1, 0, 0))
    x = (x - up * x.dot(up)).normalized()
    turn = Matrix((x, (-up).cross(x), -up)).transposed().to_4x4()  # arrow +z points down into the tube
    return tube_matrix() @ Matrix.Translation(nock) @ turn @ Matrix.Rotation(math.radians(roll), 4, "Z") @ Matrix.Scale(1 / STUD, 4)


def build_arrow(b, i, row):
    A, M = ARROW, arrow_matrix(row)
    shaft = [(A["nockEnd"], A["nockRadius"]), (A["nockCollar"], A["radius"]), (A["topLengthM"], A["radius"])]
    b.add(f"arrow {i} shaft", B.skin([B.polar(z, q, 4) for z, q in shaft]), "wood", M, angle=100)
    for k in range(3):
        a = 0.5 * math.pi + 2 * math.pi * k / 3
        u, v = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        b.add(f"arrow {i} vane {k}", B.skin([[u * q + v * s * A["vaneHalf"] + Vector((0, 0, z)) for z, q in A["vane"]]
                                             for s in (-1, 1)]), "vane", M, smooth=False)


# ---------------------------------------------------------------- colour
def colour_of(name, kind, p, mid):
    """Linear factor (r, g, b) on the material colour; p = corner, mid = face centre, both in the part's own frame."""
    seed = BODY["seed"]
    f = Vector((1, 1, 1))
    if name.startswith("arrow"):
        g = 0.95 + 0.25 * noise.noise(Vector((p.x * 90, p.y * 90, p.z * 60 + seed)))
        if kind == "wood":
            f *= 0.38 if mid.z < ARROW["nockCollar"] else (0.45 if p.z > 0.2 else 1.05)  # dark nock, shaded in the tube
        else:
            if name.endswith("vane 0"):
                f = Vector(PLAIN["cockTint"])
            f *= 1.08 if math.hypot(p.x, p.y) > 0.0084 else 0.72
        return f * g
    g = 1.0 + 0.30 * noise.noise(Vector((p.x * 5 + seed, p.y * 5, p.z * 4)))
    if name == "tube":
        if kind == "leather":
            g *= 0.72 if p.z < -0.5 else 1.0
        else:  # liner: darker with depth, so the opening reads as a hole
            g = 0.10 if p.z < BODY["floor"][0] + 0.01 else 0.42
    elif kind == "wood":  # cord
        f, g = Vector((0.80, 0.78, 0.74)), g * 0.95
    elif kind == "brass":
        g = 0.95 + 0.25 * noise.noise(Vector((p.x * 14, p.y * 14, p.z * 9 + seed)))
        if name == "rim":
            g *= 1.1 if p.z > 0.74 else 0.75
    elif name == "strap end":
        g *= 1.55
    elif name.startswith("lug") or name == "upper band":
        g *= 0.85
    return f * g


def paint(me, spans):
    ca = me.color_attributes.new(B.COLOR_ATTR, "BYTE_COLOR", "CORNER")
    keys = {v[0]: k for k, v in MATERIALS.items()}
    kinds = [keys[m.name] for m in me.materials]
    base = [Vector(C.rgb(MATERIALS[k][1])) for k in kinds]
    data = []
    for name, faces, back in spans:
        for i in faces:
            p = me.polygons[i]
            for vi in p.vertices:
                f = colour_of(name, kinds[p.material_index], back @ me.vertices[vi].co, back @ p.center)
                data += [min(1.0, max(0.0, a * c)) for a, c in zip(base[p.material_index], f)] + [1.0]
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0


# ---------------------------------------------------------------- geometry checks (on the separate parts)
def accessory_name(aid):
    """Object, mesh and FBX model name: the accessory name, as in the existing kits (Quiver.fbx holds 'Quiver')."""
    return f"Quiver_Human_{SETS[aid]['fill'].capitalize()}"


def solids_of(b):
    """{part: (vertices in design studs, faces)}"""
    return {n: ([to_design(v.co) for v in o.data.vertices], [tuple(p.vertices) for p in o.data.polygons]) for n, o, _ in b.parts}


def inside(tree, p):
    """Majority of three ray parities: a single ray that meets an edge can be counted wrongly."""
    votes = 0
    for d in ((0.5377, 0.2113, 0.8162), (-0.3319, 0.8437, 0.4219), (0.2741, -0.4653, -0.8416)):
        d, q, hits = Vector(d).normalized(), p.copy(), 0
        while True:
            co = tree.ray_cast(q, d)[0]
            if co is None:
                break
            hits += 1
            q = co + d * 1e-6
        votes += hits % 2
    return votes >= 2


def touching(a, c):
    """Surfaces cut each other, or one closed solid lies inside the other."""
    ta, tc = BVHTree.FromPolygons(*a), BVHTree.FromPolygons(*c)
    return bool(ta.overlap(tc)) or any(inside(tc, p) for p in a[0]) or any(inside(ta, p) for p in c[0])


def check_connected(S):
    """Every solid of the body hangs on the tube; the strap is held at both ends."""
    err = []
    need = [("strap", "lug upper"), ("strap", "lug lower"), ("lug upper", "tube"), ("lug lower", "tube"),
            ("buckle", "strap"), ("strap end", "strap")]
    err += [f"{a} does not touch {c}" for a, c in need if not touching(S[a], S[c])]
    body = [n for n in S if not n.startswith("arrow")]
    seen, todo = {"tube"}, ["tube"]
    while todo:
        cur = todo.pop()
        for n in body:
            if n not in seen and touching(S[cur], S[n]):
                seen.add(n)
                todo.append(n)
    err += [f"{n} is not connected to the tube" for n in body if n not in seen]
    back = tube_matrix().inverted()
    t0, t1 = BODY["floor"][0], BODY["mouth"][0]
    limit = BODY["floor"][1] * math.cos(math.pi / BODY["sides"])
    for n in body:
        if n != "tube" and any(t0 < q.z < t1 and math.hypot(q.x, q.y) < limit for q in (back @ p for p in S[n][0])):
            err.append(f"{n} reaches into the interior of the tube")
    return err, {"pass": not err, "bodySolids": len(body), "requiredContacts": [f"{a} / {c}" for a, c in need]}


def check_arrows(S, want):
    """Count, contact and wall distance of the arrow tops, measured on the mesh."""
    err, back = [], tube_matrix().inverted()
    shafts = [n for n in S if n.startswith("arrow") and n.endswith("shaft")]
    if len(shafts) != want:
        err.append(f"{len(shafts)} arrows, expected {want}")
    t0, t1 = BODY["floor"][0], BODY["rim"][2][1]
    c = math.cos(math.pi / BODY["sides"])
    wall = min(BODY["rim"][0][0], BODY["inner"][1]) * c
    worst, leans, rise = 1e9, [], []
    for n in shafts:
        own = n.removesuffix(" shaft")
        for k in range(3):
            v = f"{own} vane {k}"
            if v not in S or not touching(S[v], S[n]):
                err.append(f"{v} is missing or not on its shaft")
        q = [back @ p for p in S[n][0]]
        low, top = min(q, key=lambda p: p.z), max(q, key=lambda p: p.z)
        if low.z >= t0 or math.hypot(low.x, low.y) > BODY["floor"][1] * c or not touching(S[n], S["tube"]):
            err.append(f"{own} does not stand in the floor of the tube (lowest point {low.z - t0:+.3f} studs)")
        if top.z < t1 + 0.3:
            err.append(f"{own} does not stick out of the opening")
        rise.append(top.z - t1)
        ends = [sum((p for p in q if (p.z > 0.5 * (low.z + top.z)) == up), Vector()) for up in (False, True)]
        cnt = [sum(1 for p in q if (p.z > 0.5 * (low.z + top.z)) == up) for up in (False, True)]
        d = ends[1] / cnt[1] - ends[0] / cnt[0]
        leans.append(math.degrees(math.atan2(math.hypot(d.x, d.y), d.z)))
        for f in S[n][1]:
            for i, j in zip(f, f[1:] + f[:1]):
                a, e = sorted((q[i], q[j]), key=lambda p: p.z)
                if a.z > t1 or e.z < t0:
                    continue
                for t in (max(a.z, t0), min(e.z, t1)):
                    p = a.lerp(e, (t - a.z) / (e.z - a.z)) if e.z - a.z > 1e-9 else a
                    # the wall narrows from the opening to the floor
                    lim = min(wall, c * (BODY["floor"][1] + (BODY["inner"][1] - BODY["floor"][1])
                                         * min(1.0, (t - t0) / (BODY["inner"][0] - t0))))
                    worst = min(worst, lim - math.hypot(p.x, p.y))
    if shafts and worst < ARROW["wallMarginStuds"]:
        err.append(f"an arrow is only {worst:.4f} studs from the wall")
    names = [n for n in S if n.startswith("arrow")]
    trees = {n: BVHTree.FromPolygons(*S[n]) for n in names}
    cross = [(a, e) for i, a in enumerate(names) for e in names[i + 1:]
             if a.split()[1] != e.split()[1] and trees[a].overlap(trees[e])]
    if any(a.endswith("shaft") and e.endswith("shaft") for a, e in cross):
        err.append("two arrow shafts cut each other")
    vane_rim = sum(1 for n in names if "vane" in n and (trees[n].overlap(BVHTree.FromPolygons(*S["rim"]))
                                                        or trees[n].overlap(BVHTree.FromPolygons(*S["tube"]))))
    if vane_rim:
        err.append(f"{vane_rim} vanes cut the rim or the tube")
    out = {"pass": not err, "count": len(shafts)}
    if shafts:
        out.update(minWallGapStuds=r(worst), leanDegMinMax=[r(min(leans), 1), r(max(leans), 1)],
                   aboveRimStudsMinMax=[r(min(rise), 3), r(max(rise), 3)], vaneContactsBetweenArrows=len(cross))
    return err, out


def box_solid(centre, size, grow=0.0):
    c, h = Vector(centre), [s / 2 + grow for s in size]
    vs = [c + Vector((sx * h[0], sy * h[1], sz * h[2])) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    return vs, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]


def box_distance(p, centre, size):
    return math.sqrt(sum(max(0.0, abs(p[i] - centre[i]) - size[i] / 2) ** 2 for i in range(3)))


def dense(solid, step=0.02):
    """Points on every face at most step apart (studs)."""
    vs, faces = solid
    out = []
    for f in faces:
        for k in range(1, len(f) - 1):
            a, b, c = vs[f[0]], vs[f[k]], vs[f[k + 1]]
            n = max(1, math.ceil(max((b - a).length, (c - a).length, (c - b).length) / step))
            out += [a + (b - a) * (i / n) + (c - a) * (j / n) for i in range(n + 1) for j in range(n + 1 - i)]
    return out


def check_torso(S):
    """No part cuts or enters the UpperTorso box grown by the cloth margin (exact face test); distances are sampled."""
    err, near = [], {}
    centre, size = cc.R15_PARTS[BODY_PART]
    grown = box_solid(centre, size, CLOTH_M / STUD)
    for n, s in S.items():
        if touching(s, grown):
            err.append(f"{n} cuts the {BODY_PART} box plus {CLOTH_M * 1000:.0f} mm cloth")
        pts = dense(s)
        near[n] = min(box_distance(p, centre, size) for p in pts)
        for other in ("LowerTorso", "Head"):
            q = cc.R15_PARTS[other]
            if touching(s, box_solid(*q)):
                err.append(f"{n} cuts the {other} box")
    if len(near) != len(S) or not near:
        err.append("not every part was measured")
    # sides of the strap loop: the loop really goes round the torso
    c, h = Vector(centre), [q / 2 for q in size]
    pts = dense(S["strap"])
    sides = {"midChest": min((-p.y - h[1]) for p in pts if p.y < -h[1] and abs(p.x) < 0.3),
             "front": min((-p.y - h[1]) for p in pts if p.y < -h[1] and abs(p.x) < h[0] and abs(p.z - c.z) < h[2]),
             "back": min((p.y - h[1]) for p in pts if p.y > h[1] and abs(p.x) < h[0] and abs(p.z - c.z) < h[2]),
             "overRightShoulder": min((p.z - c.z - h[2]) for p in pts if p.z > c.z + h[2] and p.x < 0 and abs(p.y) < h[1]),
             "leftSide": min((p.x - h[0]) for p in pts if p.x > h[0] and abs(p.y) < h[1])}
    body = {n: q for n, q in near.items() if not n.startswith("arrow")}
    out = {
        "pass": not err, "box": {"part": BODY_PART, "centreStuds": vec(centre), "sizeStuds": vec(size),
                                 "source": "chars_common.R15_PARTS (approximate block R15, not measured in Studio)"},
        "clothMarginM": CLOTH_M, "clothMarginStuds": r(CLOTH_M / STUD), "minDistance": both_mm(min(near.values())),
        "nearestPart": min(near, key=near.get), "strapGap": {k: both_mm(v) for k, v in sides.items()},
        "quiverGap": both_mm(min(q for n, q in body.items() if n in ("tube", "rim", "base cap", "upper band", "cord"))),
        "alsoFree": ["LowerTorso box", "Head box (without hair or hat)"],
        "note": "the gap is meant for a jerkin; without one the strap stands off the bare torso by strapGap"}
    return err, out


def both_mm(studs):
    return {"studs": r(studs), "mm": r(studs * STUD * 1000, 1)}


def jerkin_check(S):
    """Against the bevelled body box of the existing human jerkin (size from human.py jerkin_leather); report only
    the distance, abort on a cut. Its skirt, crossed chest straps and ring are not part of this proxy: they are cut."""
    o = cc.box("QA jerkin", (2.06, 1.16, 1.58), (0, 0, 3.2), None, bevel=0.12, segments=2)
    cc._apply_modifiers(o)
    proxy = ([v.co / STUD for v in o.data.vertices], [tuple(p.vertices) for p in o.data.polygons])
    cc._PARTS.remove(o)
    me = o.data
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)
    bpy.data.collections.remove(bpy.data.collections["_build_scratch"])
    tree = BVHTree.FromPolygons(*proxy)
    err = [f"{n} cuts the jerkin" for n, s in S.items() if touching(s, proxy)]
    near = min((tree.find_nearest(p)[3], n) for n in ("strap", "lug upper", "lug lower", "rim", "tube", "base cap")
               for p in dense(S[n]))
    return err, {"pass": not err, "minDistance": both_mm(near[0]), "nearestPart": near[1],
                 "notCovered": "KNOWN CUTS, not fixed: this check covers only the body box of Jerkin_Leather. The quiver strap "
                               "also cuts its skirt (20 face pairs), one of the crossed chest straps and the brass ring; the "
                               "buckle and the loose strap end cut the ring too. Measured once on the exported old FBX, not "
                               "checked by the build"}


# ---------------------------------------------------------------- build
def build(aid, hook=None):
    """Fresh scene -> (asset, Handle, info). hook(Build) may change the parts before the checks (negative tests)."""
    b = Build(aid)
    build_body(b)
    body_parts = len(b.parts)
    for i, row in enumerate(b.P["arrows"]):
        build_arrow(b, i, row)
    if hook:
        hook(b)
        body_parts = sum(1 for n, _, _ in b.parts if not n.startswith("arrow"))
    S = solids_of(b)
    fit = {}
    for key, fn in (("contacts", check_connected), ("arrows", lambda s: check_arrows(s, ARROW_COUNT[b.P["fill"]])),
                    ("torso", check_torso), ("jerkin", jerkin_check)):
        err, fit[key] = fn(S)
        if err:
            raise SystemExit(f"{aid} {key}: " + "; ".join(err))
    strap = ("strap", "strap end", "buckle", "buckle tongue", "lug upper", "lug lower")
    zs = [p.z for n, (vs, _) in S.items() if n not in strap for p in vs]
    spans, nv, nf = [], 0, 0
    for k, (name, o, world) in enumerate(b.parts):
        spans.append((name, range(nf, nf + len(o.data.polygons)), world.inverted()))
        nv, nf = nv + len(o.data.vertices), nf + len(o.data.polygons)
        if k == body_parts - 1:
            body = (nv, nf)
    handle = C.join(b.asset, [o for _, o, _ in b.parts], "Handle")
    handle.name = handle.data.name = accessory_name(aid)
    paint(handle.data, spans)
    qa = C.check_asset(b.asset.collection)
    more = cc.qa_mesh(handle, max_tris=b.P["maxTris"], max_materials=B.MAX_MATERIALS)
    qa["issues"] += [e for e in more["errors"] if e not in qa["issues"]]
    qa["ok"] = not qa["issues"]
    lo, hi = bounds([v.co for v in handle.data.vertices])
    return b.asset, handle, {"qa": qa, "fit": fit, "body": body, "bodyBytes": body_bytes(handle.data, body), "lo": lo, "hi": hi,
                             "offset": vec(handle_offset(lo, hi)), "quiver": max(zs) - min(zs), "hash": B.mesh_hash(handle.data), "tris": B.tris_of(handle.data)}


def body_bytes(me, body):
    """Raw float32 vertices, faces, material names and colours of the shared part."""
    nv, nf = body
    out = b"".join(struct.pack("<3f", *v.co) for v in me.vertices[:nv])
    ca, loops = me.color_attributes[B.COLOR_ATTR], 0
    for p in me.polygons[:nf]:
        out += struct.pack(f"<{len(p.vertices)}I", *p.vertices) + me.materials[p.material_index].name.encode()
        loops += len(p.vertices)
    return out + b"".join(struct.pack("<4f", *ca.data[i].color) for i in range(loops))


def check_shared(infos):
    """Body bit-identical and in the same place after the importer has centred each mesh on its own box."""
    err, ids = [], sorted(infos)
    ref = infos[ids[0]]
    for aid in ids[1:]:
        if infos[aid]["bodyBytes"] != ref["bodyBytes"] or infos[aid]["body"] != ref["body"]:
            err.append(f"the body of {aid} differs from {ids[0]}")
    place, points = {}, {}
    for aid in ids:
        d = infos[aid]
        nv = d["body"][0]
        vs = [Vector(q) for q in struct.iter_unpack("<3f", d["bodyBytes"][:12 * nv])]
        centre, offset = (d["lo"] + d["hi"]) / 2, Vector(d["offset"])
        # part-local position as the importer would leave it, minus the attachment -> position on the character
        points[aid] = [Vector(cc.blender_to_roblox(tuple((v - centre) / STUD))) - offset for v in vs]
        place[aid] = vec(offset)
    # compared with the design position as well, so a common shift would also show
    worst = 0.0
    for aid in ids:
        vs = struct.iter_unpack("<3f", infos[aid]["bodyBytes"][:12 * infos[aid]["body"][0]])
        worst = max(worst, max((p - Vector(cc.blender_to_roblox(tuple(Vector(q) / STUD)))).length for p, q in zip(points[aid], vs)))
    if worst > 1.5e-4:
        err.append(f"the body jumps by {worst:.5f} studs between the variants")
    jump = max((Vector(place[a]) - Vector(place[c])).length for a in ids for c in ids)
    return err, {"pass": not err, "variants": ids, "bodySha256": hashlib.sha256(ref["bodyBytes"]).hexdigest(),
                 "bodyVertices": ref["body"][0], "bodyFaces": ref["body"][1], "maxBodyShiftStuds": float(f"{worst:.1e}"),
                 "jumpWithoutOffsetStuds": r(jump, 3), "handleAttachmentPositionStuds": place}


# ---------------------------------------------------------------- FBX
def export_fbx(handle, path, body_nv):
    me = handle.data
    B.triangulate(me)
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    handle.select_set(True)
    bpy.context.view_layer.objects.active = handle
    res = bpy.ops.export_scene.fbx(  # same arguments as chars_common.export_fbx, plus the vertex colours
        filepath=str(path), use_selection=True, apply_unit_scale=True, global_scale=1.0, axis_forward="-Z", axis_up="Y",
        add_leaf_bones=False, object_types={"MESH"}, path_mode="STRIP", embed_textures=False, use_mesh_modifiers=True,
        colors_type="SRGB")
    if "FINISHED" not in res:
        raise SystemExit("FBX export failed")
    return check_fbx(path, me, body_nv, handle.name)


def check_fbx(path, me, body_nv, name):
    """Assert the raw file content, including the transform every existing character accessory carries."""
    info, err = B.read_fbx(path), []
    if [m[:2] for m in info["models"]] != [(name, "Mesh")] or len(info["geoms"]) != 1:
        raise SystemExit(f"FBX must hold one mesh Model {name!r}, got {[m[:2] for m in info['models']]}")
    lcl = {k: v for k, v in info["models"][0][2].items() if k.startswith("Lcl ")}
    want = {"Lcl Rotation": (-90, 0, 0), "Lcl Scaling": (100, 100, 100), "Lcl Translation": (0, 0, 0)}
    for k, w in want.items():
        got = lcl.get(k, (0, 0, 0))
        if any(abs(a - c) > 1e-4 for a, c in zip(got, w)):
            err.append(f"{k} {got} != {w}")
    g = info["geoms"][0]
    file_cm = [Vector((v[0], v[2], -v[1])) * 100 for v in g["verts"]]  # model transform applied
    lo, hi = bounds(file_cm)
    elo, ehi = bounds([Vector((v.co.x, v.co.z, -v.co.y)) * 100 for v in me.vertices])
    worst = max(abs(a - c) for a, c in zip([*lo, *hi], [*elo, *ehi])) / 100
    if worst > 1e-4:
        err.append(f"bbox deviates by {worst} m")
    if info["unit"] != 1.0:
        err.append(f"UnitScaleFactor {info['unit']} != 1")
    if len(g["faces"]) != len(me.polygons) or any(len(f) != 3 for f in g["faces"]):
        err.append(f"triangles {len(g['faces'])} != {len(me.polygons)}")
    if info["materials"] != [m.name for m in me.materials]:
        err.append(f"materials {info['materials']}")
    if g["colorLayers"] != 1 or len(g["colors"]) != 3 * len(g["faces"]):
        err.append("vertex colour layer missing or incomplete")
    ca = me.color_attributes[B.COLOR_ATTR]
    mean = [sum(c[i] for c in g["colors"]) / max(1, len(g["colors"])) for i in range(3)]
    if max(abs(m - sum(d.color_srgb[i] for d in ca.data) / len(ca.data)) for i, m in enumerate(mean)) > 0.004:
        err.append(f"mean vertex colour {mean}")
    if err:
        raise SystemExit("FBX read-back failed: " + "; ".join(err))
    return {"pass": True, "models": [name], "geometries": 1, "lclTransforms": {k: vec(v, 3) for k, v in lcl.items()},
            "unitScaleFactor": info["unit"], "fbxVersion": info["version"], "fileBboxMinCm": vec(lo, 3), "fileBboxMaxCm": vec(hi, 3),
            "bboxWorstDeviationM": float(f"{worst:.2e}"), "triangles": len(g["faces"]), "rawVertexCount": len(g["verts"]),
            "materials": info["materials"], "colourLayers": g["colorLayers"], "meanVertexColourSrgb": vec(mean),
            "bodyVertexSha256": hashlib.sha256(struct.pack(f"<{3 * body_nv}d", *[c for v in g["verts"][:body_nv] for c in v])).hexdigest()}


# ---------------------------------------------------------------- previews
def flat_colour(o, rgb=None):
    """Vertex colours for preview objects that have none: rgb or the base colour of each material."""
    me = o.data
    ca = me.color_attributes.new(B.COLOR_ATTR, "BYTE_COLOR", "CORNER")
    data = []
    for p in me.polygons:
        c = rgb or (me.materials[p.material_index].diffuse_color[:3] if me.materials else (0.5, 0.5, 0.5))
        data += [*c, 1.0] * len(p.vertices)
    ca.data.foreach_set("color", data)
    me.color_attributes.active_color = ca


def dummy_objects():
    """R15 block dummy of chars_common in the .blend frame. Preview scene only, never saved or exported."""
    col = cc.build_r15_dummy(bpy.context.scene.collection)
    out = [o for o in col.objects if o.type == "MESH"]
    for o in out:
        o.data.transform(Matrix.Translation(-ORIGIN * STUD))
        flat_colour(o, (0.30, 0.25, 0.21) if "Head" in o.name or "Hand" in o.name else (0.15, 0.17, 0.20))
    return out


def label(text, at, size=0.06):
    cu = bpy.data.curves.new(text, "FONT")
    cu.body, cu.size, cu.align_x = text, size, "CENTER"
    o = bpy.data.objects.new(f"QA | {text}", cu)
    o.location, o.rotation_euler = at, (math.radians(90), 0, math.radians(180))
    return o


def shoot(objects, shots, outdir):
    """shots: (file name, direction to the camera, target, ortho scale, up or None, resolution, hidden objects)."""
    outdir.mkdir(parents=True, exist_ok=True)
    scene = bpy.data.scenes.new("QA | render")
    world = bpy.data.worlds.new("QA | world")
    world.color = (0.33, 0.34, 0.36)
    cam = bpy.data.objects.new("QA | camera", bpy.data.cameras.new("QA | camera"))
    for o in [*objects, cam]:
        scene.collection.objects.link(o)
    scene.world, scene.camera = world, cam
    rd = scene.render
    rd.engine = "BLENDER_WORKBENCH"
    rd.threads_mode, rd.threads = "FIXED", C.RENDER_THREADS
    rd.image_settings.file_format, rd.image_settings.color_mode = "PNG", "RGB"
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type, sh.show_cavity, sh.cavity_type = "STUDIO", "VERTEX", True, "BOTH"
    sh.show_specular_highlight = False  # the highlight greys the dark interior and the strap
    scene.display.render_aa = "16"
    cam.data.type, cam.data.clip_start, cam.data.clip_end = "ORTHO", 0.01, 20
    out = []
    for name, d, target, scale, up, res, hidden in shots:
        for o in objects:
            o.hide_render = o in hidden
        d = Vector(d).normalized()
        right = Vector(up or (0, 0, 1)).cross(d).normalized()
        cam.location = Vector(target) + d * 4
        cam.rotation_euler = Matrix((right, d.cross(right), d)).transposed().to_euler()
        cam.data.ortho_scale = scale
        rd.resolution_x, rd.resolution_y, rd.resolution_percentage = *res, 100
        rd.filepath = str(outdir / f"{name}.png")
        bpy.ops.render.render(write_still=True, scene=scene.name)
        out.append(B.rel(outdir / f"{name}.png"))
    bpy.data.scenes.remove(scene)
    return out


def render(handle, outdir, lo, hi):
    dummy = dummy_objects()
    mid, axis = (lo + hi) / 2, (tube_matrix().to_3x3() @ Vector((0, 0, 1))).normalized()
    tube = to_build(tube_matrix() @ Vector((0, 0, 0.35)))
    mouth = to_build(tube_matrix() @ Vector((0, 0, BODY["mouth"][0])))
    chest = to_build((0.0, -0.6, 3.3))
    sq = (900, 900)
    limbs = [o for o in dummy if BODY_PART not in o.name]
    return shoot([handle, *dummy], [
        ("back", (0, 1, 0), mid, 0.68, None, sq, dummy),
        ("side", (-1, 0, 0), mid, 0.68, None, sq, dummy),
        ("three-quarter", (-0.65, 1, 0.45), mid, 0.68, None, sq, dummy),
        ("top-down", axis + Vector((0, 0.12, 0)), mouth, 0.30, (0, -1, 0), sq, dummy),
        ("detail-opening", (-0.35, 1, 0.9), tube, 0.36, None, sq, dummy),
        ("strap-loop", (0.75, -1, 0.5), mid, 0.72, None, sq, dummy),
        ("detail-buckle", (0.15, -1, 0.15), chest, 0.26, None, sq, dummy),
        ("torso-fit-front", (0.9, -1, 0.55), mid, 0.80, None, sq, limbs),
        ("torso-fit-side", (1, 0, 0), mid, 0.68, None, sq, limbs),
        ("worn-back", (0.0, 1, 0.1), to_build((0, 0, 3.6)), 1.02, None, sq, []),
        ("worn-three-quarter", (-0.7, 1, 0.4), to_build((0, 0, 3.6)), 1.02, None, sq, []),
        ("worn-front", (0.3, -1, 0.15), to_build((0, 0, 3.6)), 1.02, None, sq, [])], outdir)


def lineup(old):
    """empty | few | full (| old Quiver) from behind, alone and on the dummy, all placed by the same attachment."""
    if old and not Path(old).is_file():
        raise SystemExit("the FBX given to --lineup does not exist")
    meshes = []
    for aid in SETS:
        _, h, _ = build(aid)
        meshes.append((SETS[aid]["fill"], [list(v.co) for v in h.data.vertices], [list(p.vertices) for p in h.data.polygons],
                       [list(d.color) for d in h.data.color_attributes[B.COLOR_ATTR].data]))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    base = []
    for name, vs, fs, cols in meshes:
        me = bpy.data.meshes.new(name)
        me.from_pydata(vs, [], fs)
        ca = me.color_attributes.new(B.COLOR_ATTR, "BYTE_COLOR", "CORNER")
        ca.data.foreach_set("color", [c for q in cols for c in q])
        me.color_attributes.active_color = ca
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(40))
        base.append(bpy.data.objects.new(name, me))
    if old:
        bpy.ops.import_scene.fbx(filepath=str(Path(old).resolve()))
        o = next(q for q in bpy.context.scene.objects if q.type == "MESH")
        o.data.transform(o.matrix_world)
        o.matrix_world = Matrix.Identity(4)
        flat_colour(o)
        o.name = "old Quiver"
        base.append(o)
    dummy, out = dummy_objects(), REPO / "assets/previews/eldoria-accessory-quiver-human"

    def stage(step, worn):
        objects, bodies = [], []
        for i, o in enumerate(base):  # seen from behind +X is on the left, so the first one goes there
            o.location = (((len(base) - 1) / 2 - i) * step, 0, 0)
            objects.append(o)
            for q in dummy if worn else ():
                c = bpy.data.objects.new(f"{q.name} {i}", q.data)
                c.location = o.location
                bodies.append(c)
        return objects, bodies

    objects, _ = stage(0.72, False)
    labels = [label(o.name, o.location + Vector((0, 0.4, -0.36)), 0.055) for o in objects]
    wide = len(base) * 0.72 * 1.02
    files = shoot([*objects, *labels], [("lineup-back", (0, 1, 0.12), (0, 0, 0.02), wide, None, (2000, 760), []),
                                        ("lineup-above", (0, 1, 0.8), (0, 0, 0.04), wide, None, (2000, 700), labels)], out)
    objects, bodies = stage(1.22, True)
    files += shoot([*objects, *bodies], [("lineup-worn", (0, 1, 0.12), (0, 0, 0.12), len(base) * 1.22, None, (2000, 620), [])], out)
    for f in files:
        print(f"LINEUP {f}")


# ---------------------------------------------------------------- spec
def write_spec(path, aid, d):
    P, lo, hi = SETS[aid], d["lo"], d["hi"]
    size, centre = hi - lo, (lo + hi) / 2
    axis = tube_matrix().to_3x3() @ Vector((0, 0, 1))
    pcentre = Vector(cc.R15_PARTS[BODY_PART][0])
    to_rbx = lambda v: Vector(cc.blender_to_roblox(tuple(v)))  # noqa: E731
    size_rbx = vec([abs(c) for c in to_rbx(size / STUD)], 3)
    rows = [q for q in FILL_RULE["rule"] if q["id"] == aid]
    spec = {
        "id": aid, "kind": "ACCESSORY", "name": f"Human quiver, {P['fill']} v1", "category": "character-accessory",
        "accessoryName": accessory_name(aid), "race": "human, bandit", "fill": P["fill"], "arrowsInMesh": len(P["arrows"]),
        "status": "wip - model built locally, not uploaded, not imported in Studio, not wired into the character kits",
        "approval": "candidate - not uploaded",
        "scope": "procedural build + vertex colours + local FBX export; no Studio import, no upload, no src/ edits",
        "source": B.rel(d["blend"]), "sourceSha256": B.sha256(d["blend"]), "generator": "tools/gen/build_quiver_set.py",
        "generatorParams": f"BODY, ARROW and SETS['{aid}'] in the generator",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
        "provenance": "procedural, own design, no concept pixels; arrow colours and vane outline from "
                      "eldoria-weapon-arrow-plain-v1",
        "blenderVersion": bpy.app.version_string.split(" ")[0],
        "blenderVersionNote": "mise.toml pins 5.2.5; this asset was generated with the version above",
        "triangles": d["tris"], "vertexCount": d["verts"], "maxTriangles": P["maxTris"],
        "budgetNote": "project target per accessory: 4000 triangles (docs/CHARACTER-PIPELINE.md, PC decision of 2026-12-20). "
                      "human.py still enforces the older 800 on its own kit; the full quiver is above that number and is not "
                      "part of that kit.",
        "meshSha256": d["hash"], "geometryDeterministic": True,
        "geometryDeterministicNote": "all three variants are built twice per run and compared (vertices, faces, material "
                                     "indices, colours); --hash-only repeats it in a separate process. File hashes of the "
                                     ".blend and FBX are not claimed to be reproducible.",
        "attachment": ATTACHMENT, "bodyPart": BODY_PART, "origin": f"{ATTACHMENT} (Blender origin of all three variants)",
        "handleAttachmentPositionStuds": d["offset"],
        "handleAttachmentNote": "Position of the Attachment 'BodyBackAttachment' inside the Handle, Roblox axes: the attachment "
                                "relative to the centre of THIS mesh's bounding box. A MeshPart pivots on that centre and the "
                                "arrows move it, so every variant has its own value; with it the body stays in place when the "
                                f"variant is swapped. {PRED}",
        "approxBodyAttachmentPositionStuds": vec(to_rbx(ORIGIN - pcentre)),
        "sharedBody": d["shared"],
        "bbox": {"buildMinM": vec(lo), "buildMaxM": vec(hi), "sizeM": vec(size), "centreM": vec(centre)},
        "expectedMeshSizeStuds": {"robloxAxes": size_rbx, "axisOrder": "X = character width, Y = up, Z = depth",
                                  "blenderAxes": vec(size / STUD, 3)},
        "quiverHeightStuds": {"thisVariant": r(d["quiver"], 3), "oldQuiver": 1.899, "note": "tube and arrow tops, without the "
                              "strap; the old value is measured on its exported FBX"},
        "frames": {
            "build": "metres, Z up, character faces -Y, character left +X, origin = BodyBackAttachment",
            "file": "vertices in metres with Lcl Rotation (-90, 0, 0) and Lcl Scaling 100, as every existing character "
                    "accessory; effective (x, z, -y) in cm (asserted on the file)",
            "predictedRoblox": f"(-x, z, y): up +Y, character faces -Z, character left -X. {PRED}",
            "orientation": "identity rotation between Handle and attachment, like the existing Quiver",
            "studioImport": "3D Importer, Mesh Scale Unit = Meter, as docs/CHARACTER-PIPELINE.md; if the import is turned by "
                            "180 degrees, negate x and z of the offset"},
        "side": {"leansToward": "character's right shoulder", "leanDeg": BODY["leanDeg"], "buildAxis": vec(axis),
                 "predictedRobloxAxis": vec(to_rbx(axis)),
                 "reason": "a right-handed archer reaches over the right shoulder",
                 "differsFrom": "the existing human Quiver leans 20 degrees toward the LEFT shoulder (human.py quiver); the "
                                "Elf_Quiver leans right like this one"},
        "torsoFit": d["fit"]["torso"], "jerkinFit": d["fit"]["jerkin"], "knownAccessoryCuts": KNOWN_CUTS, "contacts": d["fit"]["contacts"],
        "armNote": "on the left side the strap runs under the arm, where the block R15 has no gap between arm and torso, so it "
                   "lies inside the arm box and is covered while the arm hangs down",
        "arrows": {**d["fit"]["arrows"], "topLengthM": ARROW["topLengthM"], "shareOfPlainArrow": r(ARROW["topLengthM"] / 0.756, 2),
                   "trianglesEach": 56, "note": "only the top with nock and vanes exists; it stands in the floor of the opening. No "
                                               "arrow head and no lower shaft are modelled"},
        "fillRule": {**FILL_RULE, "thisVariant": {k: rows[0][k] for k in ("minArrows", "maxArrows")}},
        "fallback": {**OLD_QUIVER, "note": "stays in the game unchanged until these models are uploaded and approved; it has one "
                                           "fill level and leans to the other side"},
        "materials": [{"name": m[0], "baseColour": m[1], "roughness": m[2], "metalness": m[3] if len(m) > 3 else 0.0}
                      for m in MATERIALS.values() if m[0] in d["check"]["materials"]],
        "vertexColours": {"attribute": B.COLOR_ATTR, "type": "BYTE_COLOR, face corner", "exportEncoding": "sRGB"},
        "qa": {"ok": d["qa"]["ok"], "issues": d["qa"]["issues"]},
        "exports": {"vertexColourFbx": {"path": B.rel(d["fbx"]), "sha256": B.sha256(d["fbx"]), "readBack": d["check"]},
                    "tracked": False},
        "previews": {"paths": d["previews"], "tracked": False, "renderer": "Workbench, vertex colours (local preview, not Roblox "
                                                                        "rendering); worn-* show the approximate block dummy"},
        "notDone": ["UV map", "texture bake", "textured FBX", "icon", "upload", "Studio import", "wiring into characters or HUD "
                    "(slice 3e)", "arrow models for war or fire arrows in the quiver"],
        "notVerified": ["scale, orientation, pivot and offset in Studio", "vertex colours in Roblox",
                        "the real R15 rig (the torso box is approximate)", "fit during animation or with raised arms, hair and "
                        "chest armor (known cuts: knownAccessoryCuts)", "readability at game distance"],
    }
    path.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- main
def build_all():
    """All variants in memory -> infos; checks QA and the shared body."""
    infos = {aid: build(aid)[2] for aid in SETS}
    bad = {aid: d["qa"]["issues"] for aid, d in infos.items() if not d["qa"]["ok"]}
    if bad:
        raise SystemExit(f"QA failed; nothing saved: {bad}")
    err, shared = check_shared(infos)
    if err:
        raise SystemExit("shared body: " + "; ".join(err))
    return infos, shared


def run(aid, infos, shared, hash_only):
    blend, spec = B.targets(aid)
    asset, handle, d = build(aid)
    if d["hash"] != infos[aid]["hash"] or d["bodyBytes"] != infos[aid]["bodyBytes"]:
        raise SystemExit(f"geometry is not deterministic: {d['hash']} != {infos[aid]['hash']}")
    if hash_only:
        want = json.loads(spec.read_text(encoding="utf-8"))
        if want["meshSha256"] != d["hash"] or want["sharedBody"]["bodySha256"] != shared["bodySha256"]:
            raise SystemExit(f"{aid}: mesh hash {d['hash']} or the body hash differs from the spec")
        print(f"HASH OK {aid} {d['hash']}")
        return
    C.print_qa_table([d["qa"]])
    me = handle.data
    d.update(blend=blend, shared=shared, verts=len(me.vertices))
    C.save_blend(blend)
    hits = C.scan_blend_for_absolute_paths(blend)
    if hits:
        blend.unlink()
        raise SystemExit("absolute paths in the .blend, file removed")
    d["previews"] = render(handle, REPO / f"assets/previews/{aid}", d["lo"], d["hi"])
    d["fbx"] = REPO / f"assets/export/handoff/{aid}/{aid}.fbx"
    d["check"] = export_fbx(handle, d["fbx"], d["body"][0])
    write_spec(spec, aid, d)
    print(f"DONE {aid} tris={d['tris']}/{SETS[aid]['maxTris']} verts={d['verts']} hash={d['hash']}")
    print("FIT " + json.dumps(d["fit"]))
    print("READBACK " + json.dumps(d["check"]))


def main():
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_quiver_set.py --")
    ap.add_argument("--only", choices=sorted(SETS), action="append", help="asset id (default: all)")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--hash-only", action="store_true")
    ap.add_argument("--lineup", nargs="?", const="", metavar="FBX")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.force and not args.only:
        ap.error("--force needs --only <asset id>")
    if args.lineup is not None:
        lineup(args.lineup)
        return
    ids = args.only or list(SETS)
    if not args.hash_only and not args.force:
        there = [B.rel(p) for aid in ids for p in B.targets(aid) if p.exists()]
        if there:
            raise SystemExit(f"refusing to overwrite without --only <asset id> --force: {', '.join(there)}")
    infos, shared = build_all()
    print("SHARED " + json.dumps(shared))
    for aid in ids:
        run(aid, infos, shared, args.hash_only)


if __name__ == "__main__":
    main()
