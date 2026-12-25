"""Adult human base bodies in underwear (male and female): what a player character starts with.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_base.py -- [--out FILE.blend] [--specs DIR] [--render DIR] [--only SHEETS]

SHEETS: body, tones, closeups, poses, dressed (default: all).

The bodies are those of human_people.py (hp.build(), nothing of it is rewritten). Underwear is paint only: faces are
cut along the neckline, armholes and hems with new vertices ON their edges, so size, centre, rig attachments and the
surface stay those of the originals (asserted). Hands, feet, arms, lower legs and heads are the shared meshes,
unchanged. Draft art, nothing verified in Studio.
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
import human_body as hb  # noqa: E402
import human_people as hp  # noqa: E402
import orc_body as orc  # noqa: E402

KIT_ID = "characters-human-base-v1"
REPO = HERE.parents[2]
SOURCE_REL = f"assets/source/eldoria-{KIT_ID}.blend"
LIBRARY = "Eldoria | Human Base Bodies"
SHIRT, PANTS = "Human_Underwear", "Human_Underwear_Dark"
cc.PALETTE[SHIRT] = ((188, 182, 168), 0.0, 0.9)  # undyed, greyed linen
cc.PALETTE[PANTS] = ((98, 100, 104), 0.0, 0.9)
SNAP = 0.06  # a cut closer than this share of an edge to its end goes through the end vertex
SURFACE_TOL = 0.012  # studs a point inside a cut face may leave the original surface (quads are not flat); vertices: 0

# Underwear shape per body_kind, in final studs; h = height above the waist joint, x = distance from the middle.
CUT = {
    "male": {"body": "reference", "family": None, "head": "man", "hair": "crop",
             "waist": -0.105, "leg_hem": 0.093,
             "strap": (0.29, 0.54),  # inner and outer edge of the shoulder strap
             "neck": (1.60, 0.24, 0.10),  # height where the straps turn vertical, depth in front and behind
             "armpit": (0.98, 0.85)},  # height of the armhole's lowest point and half width there
    "female": {"body": "female", "family": "female", "head": "woman", "hair": "bun",
               "waist": -0.07, "leg_hem": 0.187,
               "strap": (0.25, 0.46), "neck": (1.56, 0.22, 0.14), "armpit": (1.05, 0.76)},
}
BODY_KINDS = tuple(CUT)


def original_name(body_kind, part):
    family = CUT[body_kind]["family"]
    if part == "Head":
        return "Human_Head" if body_kind == "male" else hp.head_item("woman")
    if family and not part.endswith(("Hand", "Foot")):
        return f"{hp.PREFIX}{part}_{family}"
    return hb.PREFIX + part


PAINTED = ("UpperTorso", "LowerTorso", "LeftUpperLeg", "RightUpperLeg")


def base_name(body_kind, part):
    return f"Base_{part}_{body_kind}"


# --------------------------------------------------------------------------- painting
def smoothstep(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def torso_fields(body_kind, item):
    """Signed fields on the torso (positive inside): under the neckline, inside the armholes, above the waist."""
    cut, scale = CUT[body_kind], hb.BODY_TYPES[hp.table(CUT[body_kind]["body"])][item["host"]]
    off = hb.att(item["host"], "WaistRigAttachment").y
    inner, outer = cut["strap"]
    top, front, back = cut["neck"]
    low, wide = cut["armpit"]

    def at(v):
        p = v + item["centre"]
        return p.x * scale[0], p.y - off, p.z

    def neck(v):
        x, h, z = at(v)
        depth = front + (back - front) * smoothstep((z + 0.1) / 0.2)
        # superellipse: a round bottom, not a point, under the middle of the neck
        return ((abs(x / inner) ** 2.8 + (max(0.0, top - h) / depth) ** 2.8) ** (1 / 2.8) - 1) * inner

    def arm(v):
        x, h, _z = at(v)
        t = min(1.0, max(0.0, (h - low) / (top - 0.1 - low)))
        limit = outer + (wide - outer) * (1 - math.sqrt(t * (2 - t)))  # quarter ellipse from armpit to strap
        return (limit if t > 0 else 9.0) - abs(x)

    def waist(v):
        return at(v)[1] - cut["waist"]

    return waist, (lambda v: min(neck(v), arm(v)))


def cut_faces(verts, faces, mats, islands, field):
    """Split every face the zero line of `field` crosses. New vertices lie on the face's edges; neighbours share
    them, so the mesh stays closed. Returns faces, mats, islands and, per face, field > 0."""
    verts = list(verts)
    value = [field(v) for v in verts]
    edges = {tuple(sorted(e)) for f in faces for e in zip(f, f[1:] + f[:1])}
    cross = {}

    def root(a, b):
        lo, hi = 0.0, 1.0
        for _ in range(30):
            mid = (lo + hi) / 2
            if (field(verts[a].lerp(verts[b], mid)) > 0) == (value[a] > 0):
                lo = mid
            else:
                hi = mid
        return lo

    for a, b in sorted(edges):  # snap first, so no sliver is cut beside a vertex
        if value[a] * value[b] < 0:
            t = root(a, b)
            if t < SNAP:
                value[a] = 0.0
            elif t > 1 - SNAP:
                value[b] = 0.0
    value = [0.0 if abs(v) < 1e-5 else v for v in value]
    for a, b in sorted(edges):
        if value[a] * value[b] < 0:
            cross[a, b] = len(verts)
            verts.append(verts[a].lerp(verts[b], root(a, b)))
    out_faces, out_mats, inside, spans = [], [], [], []
    for first, end in islands:
        start = len(out_faces)
        for k in range(first, end):
            f = faces[k]
            signs = [value[i] for i in f]
            if not (any(s > 0 for s in signs) and any(s < 0 for s in signs)):
                pieces = [(f, any(s > 0 for s in signs)
                           or (not any(s < 0 for s in signs)
                               and field(sum((verts[i] for i in f), Vector()) / len(f)) > 0))]
            else:
                ring = []  # (vertex, value)
                for a, b in zip(f, f[1:] + f[:1]):
                    ring.append((a, value[a]))
                    key = tuple(sorted((a, b)))
                    if key in cross:
                        ring.append((cross[key], 0.0))
                pieces = [([i for i, s in ring if s >= 0], True), ([i for i, s in ring if s <= 0], False)]
            for poly, positive in pieces:
                while len(poly) > 4:  # no n-gons
                    out_faces.append(poly[:4])
                    out_mats.append(mats[k])
                    inside.append(positive)
                    poly = [poly[0], *poly[3:]]
                if len(poly) < 3:
                    raise ValueError("a cut left a face without area")
                out_faces.append(list(poly))
                out_mats.append(mats[k])
                inside.append(positive)
        spans.append((start, len(out_faces)))
    return verts, out_faces, out_mats, spans, inside


def paint(body_kind, part, item):
    """A copy of one original mesh, unpainted to skin and then given the underwear."""
    src = item["geo"]
    g = orc.Geo()
    g.verts, g.faces, g.islands = [Vector(v) for v in src.verts], [list(f) for f in src.faces], list(src.islands)
    g.mats = [hb.SKIN if m == hb.LINEN else m for m in src.mats]
    if part.endswith("Torso"):
        waist, shirt = torso_fields(body_kind, item)
        g.verts, g.faces, g.mats, g.islands, above = cut_faces(g.verts, g.faces, g.mats, g.islands, waist)
        g.mats = [m if up else PANTS for m, up in zip(g.mats, above)]
        if part == "UpperTorso":
            # the neckline and armholes; faces below the waist keep the pants
            g.verts, g.faces, g.mats, g.islands, worn = cut_faces(
                g.verts, g.faces, g.mats, g.islands, lambda v: shirt(v))
            g.mats = [SHIRT if w and m == hb.SKIN else m for m, w in zip(g.mats, worn)]
        else:
            g.mats = [SHIRT if m == hb.SKIN else m for m in g.mats]
    else:
        hem = CUT[body_kind]["leg_hem"]
        g.verts, g.faces, g.mats, g.islands, above = cut_faces(
            g.verts, g.faces, g.mats, g.islands, lambda v: v.y + item["centre"].y - hem)
        g.mats = [PANTS if up else m for m, up in zip(g.mats, above)]
    return {**item, "geo": g}


def surface_check(old, new):
    """(farthest vertex, farthest face centre or edge middle) of the new mesh from the original surface, studs."""
    tree = orc.BVHTree.FromPolygons(old["geo"].verts, old["geo"].faces)
    verts = new["geo"].verts
    vert = max(tree.find_nearest(v)[3] for v in verts)
    inner = 0.0
    for f in new["geo"].faces:
        points = [sum((verts[i] for i in f), Vector()) / len(f)]
        points += [(verts[a] + verts[b]) / 2 for a, b in zip(f, f[1:] + f[:1])]
        inner = max(inner, max(tree.find_nearest(p)[3] for p in points))
    return vert, inner


def build():
    """(originals and clothes of hp.build(), the same with the painted parts in place, per body_kind)."""
    items, objs = hp.build()
    painted = {}
    for body_kind in BODY_KINDS:
        mine = dict(items)
        for part in PAINTED:
            name = original_name(body_kind, part)
            mine[name] = paint(body_kind, part, items[name])
        painted[body_kind] = mine
    meshes = {}
    for body_kind in BODY_KINDS:
        own = dict(objs)
        for part in PAINTED:
            name = original_name(body_kind, part)
            obj = bpy.data.objects.new(base_name(body_kind, part), hb.make_mesh(base_name(body_kind, part), painted[body_kind][name]))
            own[name] = obj
        meshes[body_kind] = own
    return items, painted, meshes


def mesh_names(body_kind):
    """part -> (original mesh name, name in this kit)."""
    return {p: (original_name(body_kind, p), base_name(body_kind, p) if p in PAINTED else original_name(body_kind, p))
            for p in orc.PARTS}


def person(body_kind, tone="medium", hair=False):
    cut = CUT[body_kind]
    return hp.person(cut["body"], cut["head"], cut["hair"] if hair else None, None, tone,
                     "black" if body_kind == "female" else "brown")


# --------------------------------------------------------------------------- QA
def skin_at_waist(items, body_kind, pose):
    """Rays round the waist, at heights from below the pants' top to above it, whose first torso surface is skin."""
    placed, cf = hp.assemble(items, person(body_kind), pose=pose)
    trees = []
    for name, m, verts, _s in placed:
        if items[name]["host"] in ("UpperTorso", "LowerTorso"):
            trees.append((orc.BVHTree.FromPolygons([m @ v for v in verts], items[name]["geo"].faces),
                          items[name]["geo"].mats))
    joint = cf["LowerTorso"] @ hb.pivot_of(items, original_name(body_kind, "LowerTorso"), "WaistRigAttachment",
                                           hb.BODY_TYPES[hp.table(CUT[body_kind]["body"])])
    bare = total = 0
    for i in range(41):
        for k in range(72):
            d = Vector((math.cos(k * math.pi / 36), 0.0, math.sin(k * math.pi / 36)))
            origin = joint + Vector((0.0, -0.22 + 0.01 * i, 0.0)) + d * 2.0
            hits = [(h[3], mats[h[2]]) for t, mats in trees for h in (t.ray_cast(origin, -d, 2.0),) if h[0] is not None]
            if hits:
                total += 1
                bare += min(hits)[1] == hb.SKIN
    return bare, total


WAIST_POSES = {"standing": None, "bent": orc.BENT_POSE, "waist-forward": {"Waist": (-30, 0, 0)},
               "waist-back": {"Waist": (20, 0, 0)}, "waist-side": {"Waist": (0, 0, 20)}}


def qa(items, painted, meshes):
    errors, report = [], {"meshes": {}, "bodies": {}, "nonVacuity": {}}
    bpy.context.view_layer.update()
    for body_kind in BODY_KINDS:
        mine = painted[body_kind]
        for part in PAINTED:
            name = original_name(body_kind, part)
            old, new = items[name], mine[name]
            obj = meshes[body_kind][name]
            bpy.context.scene.collection.objects.link(obj)
            bpy.context.view_layer.update()
            r = cc.qa_mesh(obj, max_tris=hb.MAX_PART_TRIS)
            errors += [f"{obj.name}: {e}" for e in r["errors"]]
            vert, inner = surface_check(old, new)
            lo, hi = hb.bbox(new["geo"].verts)
            if (hi - lo - old["size"]).length > 1e-6 or (hi + lo).length > 1e-6:
                errors.append(f"{obj.name}: size or centre differ from {name}")
            if hp.mesh_entry(mine, name) != hp.mesh_entry(items, name) or new["limb"] is not True:
                errors.append(f"{obj.name}: rig data differ from {name}")
            if vert > 1e-5 or inner > SURFACE_TOL:
                errors.append(f"{obj.name}: leaves the surface of {name} ({vert:.5f}, {inner:.5f})")
            report["meshes"][obj.name] = {"triangles": r["triangles"], "materials": sorted(set(new["geo"].mats)),
                                          "surfaceVertexStuds": round(vert, 5), "surfaceFaceStuds": round(inner, 5),
                                          "originalTriangles": sum(len(f) - 2 for f in old["geo"].faces)}
            bpy.context.scene.collection.objects.unlink(obj)

        p = person(body_kind)
        res = hp.qa_body(mine, p)
        placed = hp.assemble(mine, p)[0]
        swaps = [n for n, *_ in placed if n != hb.PREFIX + mine[n]["host"]]
        res["sectionSteps"] = hb.section_probe(mine, hp.table(p["body"]), swaps=swaps)
        errors += [f"{body_kind}: section step {j} {v}" for j, v in res["sectionSteps"].items() if v > hb.MAX_SECTION_STEP]
        if res["balls"]["outsideFull"] or not res["balls"]["samples"]:
            errors.append(f"{body_kind}: joint balls {res['balls']['fails']}")
        errors += [f"{body_kind}: seam {j} {row}" for j, row in res["seam"].items() if min(row.values()) < 0.08]
        if res["arm"]["standing"]["depth"] > 0.08:
            errors.append(f"{body_kind}: arm in torso {res['arm']['standing']}")
        res["triangles"] = sum(sum(len(f) - 2 for f in mine[n]["geo"].faces) for n, *_ in placed)
        if res["triangles"] > hb.MAX_BODY_TRIS:
            errors.append(f"{body_kind}: {res['triangles']} tris > {hb.MAX_BODY_TRIS}")
        res["skinAtWaist"] = {}
        for label, pose in WAIST_POSES.items():
            bare, total = skin_at_waist(mine, body_kind, pose)
            res["skinAtWaist"][label] = [bare, total]
            if bare or not total:
                errors.append(f"{body_kind}: {bare}/{total} rays see skin at the waist, {label}")
        # counter-check: with the pelvis left unpainted the same rays must find skin
        name = original_name(body_kind, "LowerTorso")
        bare_pelvis = {**mine[name], "geo": orc.Geo()}
        g = bare_pelvis["geo"]
        g.verts, g.faces, g.islands = mine[name]["geo"].verts, mine[name]["geo"].faces, mine[name]["geo"].islands
        g.mats = [hb.SKIN] * len(g.faces)
        found = skin_at_waist({**mine, name: bare_pelvis}, body_kind, None)[0]
        report["nonVacuity"][f"{body_kind} waist rays on a bare pelvis"] = found
        if not found:
            errors.append(f"{body_kind}: waist rays vacuous")
        report["bodies"][body_kind] = res
    report["errors"] = errors
    return report


def specs(painted, report, folder):
    meshes = {}
    for body_kind in BODY_KINDS:
        mine = painted[body_kind]
        for name, mine_name in mesh_names(body_kind).values():
            materials = sorted(set(mine[name]["geo"].mats))
            meshes[mine_name] = {**hp.mesh_entry(mine, name), "name": mine_name,
                                 "triangles": sum(len(f) - 2 for f in mine[name]["geo"].faces),
                                 "materials": materials, **({"original": name} if mine_name != name else {})}
    bodies = {}
    for body_kind in BODY_KINDS:
        body = CUT[body_kind]["body"]
        bodies[body_kind] = {"bodyType": body, "scaleXYZ": {p: list(hb.BODY_TYPES[hp.table(body)][p]) for p in orc.PARTS},
                       "meshes": {p: n for p, (_o, n) in mesh_names(body_kind).items()},
                       "triangles": report["bodies"][body_kind]["triangles"]}
    cc.write_json(Path(folder) / f"{KIT_ID}.json", {
        "id": KIT_ID, "category": "character-body", "race": "Human",
        "description": "Adult human base bodies, male and female, in underwear (painted material regions, no shell "
                       "geometry): what a player character starts with. Clothes and armour are separate modules. "
                       "DRAFT generator output, not uploaded, not verified in Studio.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/human_base.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "requires": "characters-human-body-v1, characters-human-people-v1 (unpainted meshes)",
        "budgets": {"maxTrianglesPerPart": hb.MAX_PART_TRIS, "maxTrianglesBody": hb.MAX_BODY_TRIS,
                    "maxTrianglesWeatheredHead": hb.MAX_WEATHERED_HEAD_TRIS,
                    "note": "project targets, not verified Roblox limits"},
        "coloursSrgb": {SHIRT: list(cc.PALETTE[SHIRT][0]), PANTS: list(cc.PALETTE[PANTS][0])},
        "skinTonesSrgb": {k: list(v) for k, v in hb.SKIN_TONES.items()},
        "bodies": bodies, "meshes": list(meshes.values()),
        "qa": report["bodies"], "surface": {n: r for n, r in report["meshes"].items()},
        "nonVacuity": report["nonVacuity"],
        "unverified": ["Studio import", "animations", "recolouring in Studio", "clothing fit in motion",
                       "Roblox limits and moderation"],
    })


# --------------------------------------------------------------------------- renders
def character(items, objs, body_kind, label, x=0.0, turn=0, pose=None, tone="medium", addons_hair=True):
    p = person(body_kind, tone, hair=addons_hair)
    col = hb.add_character(objs, hp.assemble(items, p, pose=pose)[0], label, tone=tone)
    move = Matrix.Translation((x, 0, 0)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    hair = cc.material(f"Human_Hair_{p['colour'].title()}")
    for o in col.objects:
        o.matrix_world = move @ o.matrix_world
        for slot in o.material_slots:
            if slot.material and slot.material.name == hb.HAIR:
                slot.link, slot.material = "OBJECT", hair
    return col


def shoot(cols, out, prefix, views, resolution, threads, margin=1.05, box=None):
    """box: (low, high) share of the height, and of the width about the middle, to frame a detail."""
    orc.set_visible({c.name for c in cols})
    bpy.context.view_layer.update()
    boxes = [orc.world_bounds(c) for c in cols]
    lo = Vector(tuple(min(b[0][i] for b in boxes) for i in range(3)))
    hi = Vector(tuple(max(b[1][i] for b in boxes) for i in range(3)))
    if box:
        bottom, top, width = box
        height, mid = hi.z - lo.z, (lo.x + hi.x) / 2
        half = (hi.x - lo.x) * width / 2
        lo, hi = Vector((mid - half, lo.y, lo.z + bottom * height)), Vector((mid + half, hi.y, lo.z + top * height))
    cc.render_views(out, prefix, lo, hi, views=views, resolution=resolution, threads=threads, samples=24,
                    margin=margin)
    for c in cols:
        for o in list(c.objects):
            bpy.data.objects.remove(o)


def render(painted, meshes, out, threads, only):
    out = Path(out)
    for name in ("Eldoria | Human People Modules",):
        bpy.context.scene.collection.children[name].hide_render = True
    for body_kind in BODY_KINDS:
        items, objs = painted[body_kind], meshes[body_kind]
        if "body" in only:
            for view in ("front", "side", "back", "three-quarter"):
                shoot([character(items, objs, body_kind, f"{body_kind}-{view}")], out, f"{body_kind}-", (view,), (900, 1300), threads)
        if "closeups" in only:
            for label, turn, box in (("neck-front", 0, (0.55, 0.86, 0.75)), ("neck-back", 180, (0.55, 0.86, 0.75)),
                                     ("waist-front", 25, (0.34, 0.60, 0.75)), ("waist-back", 155, (0.34, 0.60, 0.75))):
                shoot([character(items, objs, body_kind, f"{body_kind}-{label}", turn=turn)], out, f"closeup-{body_kind}-{label}-",
                      ("front",), (1100, 900), threads, margin=1.0, box=box)
        if "poses" in only:
            for label, pose in (("bent", orc.BENT_POSE), ("waist-forward", WAIST_POSES["waist-forward"]),
                                ("raised", hb.RAISED_POSE)):
                cols = [character(items, objs, body_kind, f"{body_kind}-{label}-{i}", x=i * 1.4, turn=turn, pose=pose)
                        for i, turn in enumerate((25, 90, 155))]
                shoot(cols, out, f"pose-{body_kind}-{label}-", ("front",), (1800, 1000), threads)
    if "tones" in only:
        cols = [character(painted[body_kind], meshes[body_kind], body_kind, f"tone-{body_kind}-{tone}", x=(i * 2 + j) * 1.05, tone=tone)
                for i, tone in enumerate(("fair", "tan", "dark")) for j, body_kind in enumerate(BODY_KINDS)]
        shoot(cols, out, "tones-", ("front",), (2400, 900), threads)
    if "dressed" in only:
        for outfit in ("tunic", "coat"):
            cols = []
            for i, body_kind in enumerate(BODY_KINDS):
                cut = CUT[body_kind]
                desc = hp.combo(body_kind, cut["body"], outfit)
                for j, turn in enumerate((0, 35, 180)):
                    hair = f"{hp.PREFIX}Hair_{cut['hair']}"
                    placed = hb.assemble(painted[body_kind], desc["body"], swaps=desc["swaps"],
                                         addons=[*desc["addons"], hair])[0]
                    col = hb.add_character(meshes[body_kind], placed, f"{outfit}-{body_kind}-{j}", tone="medium")
                    move = (Matrix.Translation(((i * 3 + j) * 1.3, 0, 0))
                            @ Matrix.Rotation(math.radians(turn), 4, "Z"))
                    for o in col.objects:
                        o.matrix_world = move @ o.matrix_world
                        for slot in o.material_slots:
                            if slot.material and slot.material.name == hb.HAIR:
                                slot.link = "OBJECT"
                                slot.material = cc.material(f"Human_Hair_{person(body_kind)['colour'].title()}")
                    cols.append(col)
            shoot(cols, out, f"dressed-{outfit}-", ("front",), (2600, 900), threads)
        cols = [hp.armour_column(painted[body_kind], meshes[body_kind], f"armour-{body_kind}", i * 3 + j, CUT[body_kind]["body"], "medium",
                                 turn=turn)
                for i, body_kind in enumerate(BODY_KINDS) for j, turn in enumerate((0, 35, 180))]
        shoot(cols, out, "dressed-armour-", ("front",), (2600, 900), threads)


# --------------------------------------------------------------------------- blend
def save(painted, meshes, out):
    """Only the two base bodies stay in the file: one collection each, assembled, shared meshes shared."""
    library = bpy.data.collections.new(LIBRARY)
    keep = set()
    for i, body_kind in enumerate(BODY_KINDS):
        p = person(body_kind)
        placed = hp.assemble(painted[body_kind], p)[0]
        col = bpy.data.collections.new(f"BODY | {body_kind}")
        library.children.link(col)
        for name, m, _verts, s in placed:
            part = painted[body_kind][name]["host"]
            mine = mesh_names(body_kind)[part][1]
            data = meshes[body_kind][name].data
            data.name = mine
            obj = bpy.data.objects.new(f"{body_kind} | {mine}", data)
            col.objects.link(obj)
            obj.matrix_world = (Matrix.Translation((i * 1.4, 0, 0)) @ orc.blender_matrix(m)
                                @ Matrix.Diagonal((s[0], s[2], s[1], 1.0)))
            keep.add(obj)
    for obj in list(bpy.data.objects):
        if obj not in keep:
            bpy.data.objects.remove(obj)
    for col in list(bpy.data.collections):
        if col != library and col.name not in {f"BODY | {s}" for s in BODY_KINDS}:
            bpy.data.collections.remove(col)
    bpy.context.scene.collection.children.link(library)
    bpy.context.scene.world = None
    bpy.data.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.scene.render.filepath = "//"
    if cc.qa_paths():
        raise SystemExit("absolute paths stored")
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True, check_existing=False)
    print("SAVED", out.name, sorted(o.name for o in bpy.data.objects))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="human_base.py")
    ap.add_argument("--out", default=str(REPO / SOURCE_REL))
    ap.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    ap.add_argument("--render", default=None)
    ap.add_argument("--only", default="body,tones,closeups,poses,dressed")
    ap.add_argument("--no-save", action="store_true", help="QA and renders only")
    ap.add_argument("--threads", type=int, default=8)
    args = ap.parse_args(argv)
    items, painted, meshes = build()
    report = qa(items, painted, meshes)
    for name, r in report["meshes"].items():
        print("MESH", name, r)
    for body_kind, r in report["bodies"].items():
        print("BODY", body_kind, "tris", r["triangles"], "steps", r["sectionSteps"], "waist skin", r["skinAtWaist"])
        print("SEAM", body_kind, " ".join(f"{j}={'/'.join(str(v) for v in row.values())}" for j, row in r["seam"].items()))
        print("BALLS", body_kind, r["balls"], "ARM", r["arm"])
    print("NONVACUITY", report["nonVacuity"])
    print(f"ERRORS {len(report['errors'])}", "; ".join(report["errors"]))
    if args.render:
        render(painted, meshes, Path(args.render).resolve(), args.threads, args.only.split(","))
    if report["errors"]:
        raise SystemExit("QA failed")
    if not args.no_save:
        specs(painted, report, args.specs)
        save(painted, meshes, Path(args.out).resolve())


if __name__ == "__main__":
    main()
