"""Upload-ready GLBs and src/shared/Eldoria/WildlifeManifest.luau for the twelve animals.

Run with Blender's bundled Python (never saves a .blend):

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/export_wildlife.py -- [--out assets/export] [--manifest src/shared/Eldoria/WildlifeManifest.luau]

Input: the .blend named by "source" in assets/specs/<assetId>.json (flat-colour parts: several plain Principled
materials per part, no textures; their PaletteUV layer is not used, its cells are per-part slots).
Output: one <assetId>.glb per species, under Roblox's 20 MB upload limit, glTF +Y up in metres (1 stud = 0.28 m), one
node <assetId>__<Part> per part with an identity transform, flat normals, no vertex colours. All parts share ONE
material with three embedded 256 px palette maps (colour, flat normal, roughness; the game loads them as a
SurfaceAppearance): a 4x4 grid, one cell per source material of the species, sorted by name from the lower left. Every
face samples the middle of its cell. glTF stores roughness in the green channel of the metallicRoughness texture.

Manifest space: studs, Roblox axes (X right, Y up, forward = -Z), origin on the ground under the root. The ground
offsets are the root's total vertical offset (root lift included) at phase i/SAMPLES (64), computed like the snap
of wildlife_video.py: with the clip's root pitch/yaw/roll about the Root joint, -(lowest vertex y) + lift.
Existing nonzero assetIds in the manifest are kept.

Ground checks (an AssertionError fails the export): for every quadruped clip, at four times as many phases as the
manifest stores, (1) a standing clip keeps a foot (LowerLeg) as the lowest point, so a low muzzle never lifts the hooves,
a lying clip (quad_motion.LYING, wildlife_motion.LYING) does not have the head or a tail as the lowest point, and
(2) the linear interpolation between two stored offsets, the way the client reads them, never sinks the lowest
vertex more than PENETRATION studs into the ground. `--check-only --only Wolf,Pig` runs just these checks.
"""
import argparse
import json
import math
import re
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bird_common as bc  # noqa: E402
import bird_motion as bm  # noqa: E402
import quad_motion as qm  # noqa: E402
import wildlife_common as wc  # noqa: E402
import wildlife_motion as wm  # noqa: E402

cr = wc.cr
FLAT = {"deer": {"lie"}, "roedeer": {"lie"}, "rabbit": {"loaf"}, **qm.FLAT}  # lying flat: torso near the ground
SITTING = {"rabbit": {"sit", "groom"}}  # upright on the haunches: legs must still not poke out above the torso
LYING = {"deer": {"lie", "flee"}, "roedeer": {"lie", "flee"}, "rabbit": {"loaf", "sit", "groom", "hop", "dash"}, **qm.LYING}  # clips that lie, sit on the haunches or leap (the feet need not be the lowest point; head and tail must not be)
REPO = HERE.parents[2]
PALETTE_PX = 256  # px of a palette map
PALETTE_GRID = 4  # cells per side
PALETTE_MAX = 14  # materials per species
PALETTE_UV = "UVMap"
MAX_BYTES = 20 * 10**6  # Roblox upload limit
SAMPLES = 64  # ground offsets per clip; a lying clip drops over a second, 16 samples let the body sink into the ground
PENETRATION = 0.1  # studs the lowest vertex may sink between two stored offsets
FOOT_TOLERANCE = 0.02  # studs a head may be lower than the lowest foot before it counts as the lowest point
WALK_CYCLE_S = 1.2  # one gait cycle of the SampleQuad walk, as in wildlife_video.py
IDLE_CYCLE_S = math.pi  # period of the SampleQuad breathing sin(2t), the only idle motion that moves the feet
ROE_SCALE = 0.62  # roe deer root lift relative to the stag clips (wildlife_video.py SPECIES_SCALE)
# spec rigKind -> parts in manifest order (root part first), a front and a rear part, a left and a right part
RIGS = {"Quad": (wc.PARTS, ("Head", "Tail1"), ("UpperLeg_FL", "UpperLeg_FR")),
        "Bird": (bc.PARTS, ("Head", "Tail"), ("Foot_L", "Foot_R"))}
# manifest key, asset id, wildlife_motion (quad_motion) or bird_motion clip set, lift scale
SPECIES = [("Deer", "creatures-deer-v1", "deer", 1.0), ("RoeDeer", "creatures-roedeer-v1", "roedeer", ROE_SCALE),
           ("Rabbit", "creatures-rabbit-v1", "rabbit", 1.0), ("Wolf", "creatures-wolf-v1", "wolf", 1.0),
           ("Pig", "creatures-pig-v1", "pig", 1.0), ("Sheep", "creatures-sheep-v1", "sheep", 1.0),
           ("Goat", "creatures-goat-v1", "goat", 1.0), ("Cow", "creatures-cow-v1", "cow", 1.0),
           ("Horse", "creatures-horse-v1", "horse", 1.0), ("Hen", "creatures-hen-v1", "hen", 1.0),
           ("Rooster", "creatures-rooster-v1", "rooster", 1.0), ("Goose", "creatures-goose-v1", "goose", 1.0)]


def rig_of(spec):
    """The RIGS entry of a spec; the wolf has a 13th part, the movable lower jaw."""
    parts, ends, sides = RIGS[spec["rigKind"]]
    return (wc.WOLF_PARTS if spec["creature"] == "Wolf" else parts), ends, sides


def srgb(c):
    """sRGB transfer function: a linear channel (Blender's colour inputs) as stored in a colour image."""
    c = min(max(c, 0.0), 1.0)
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def face_materials(obj):
    """The material name of every face."""
    slots = obj.data.materials
    names = []
    for p in obj.data.polygons:
        assert p.material_index < len(slots) and slots[p.material_index], f"{obj.name}: a face has no material"
        names.append(slots[p.material_index].name)
    return names


def plain_colour(mat):
    """(linear base colour, roughness) of a flat-colour material."""
    bsdf = [n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"] if mat.node_tree else []
    assert len(bsdf) == 1, f"{mat.name}: expected one Principled BSDF"
    colour, roughness = bsdf[0].inputs["Base Color"], bsdf[0].inputs["Roughness"]
    assert not colour.is_linked and not roughness.is_linked, f"{mat.name}: expected plain values, not textures"
    return tuple(colour.default_value)[:3], roughness.default_value


def palette_image(name, cells, colorspace):
    """Packed PNG; cells = one stored RGB value per palette cell, from the lower left. Unused cells repeat the last one."""
    side = PALETTE_PX // PALETTE_GRID
    cells = cells + [cells[-1]] * (PALETTE_GRID ** 2 - len(cells))
    grid = np.array(cells, dtype=np.float32).reshape(PALETTE_GRID, PALETTE_GRID, 3)
    pixels = np.ones((PALETTE_PX, PALETTE_PX, 4), dtype=np.float32)
    pixels[..., :3] = grid.repeat(side, axis=0).repeat(side, axis=1)
    image = bpy.data.images.new(name, PALETTE_PX, PALETTE_PX, alpha=False)
    image.colorspace_settings.name = colorspace
    image.file_format = "PNG"
    image.pixels.foreach_set(pixels.ravel())
    image.pack()
    return image


def palette_material(objects, asset_id):
    """(the one material of all parts, {source material name: palette cell})."""
    names = sorted({n for o in objects for n in face_materials(o)})
    assert 0 < len(names) <= PALETTE_MAX, f"{asset_id}: {len(names)} materials, at most {PALETTE_MAX} fit"
    values = [plain_colour(bpy.data.materials[n]) for n in names]
    flat = (128 / 255, 128 / 255, 1.0)
    maps = {"color": palette_image(f"{asset_id}_color", [tuple(map(srgb, c)) for c, _r in values], "sRGB"),
            "normal": palette_image(f"{asset_id}_normal", [flat] * len(values), "Non-Color"),
            "roughness": palette_image(f"{asset_id}_roughness", [(r, r, r) for _c, r in values], "Non-Color")}

    # same wiring as fur_texture.make_material: the glTF exporter puts the roughness into the green channel
    mat = bpy.data.materials.new(f"{asset_id}_Palette")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes["Principled BSDF"]
    uv = nodes.new("ShaderNodeUVMap")
    uv.uv_map = PALETTE_UV
    colour_of = {}
    for role, image in maps.items():
        node = nodes.new("ShaderNodeTexImage")
        node.image = image
        links.new(uv.outputs["UV"], node.inputs["Vector"])
        colour_of[role] = node.outputs["Color"]
    normal_map = nodes.new("ShaderNodeNormalMap")
    normal_map.uv_map, normal_map.space = PALETTE_UV, "TANGENT"
    links.new(colour_of["color"], bsdf.inputs["Base Color"])
    links.new(colour_of["normal"], normal_map.inputs["Color"])
    links.new(normal_map.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(colour_of["roughness"], bsdf.inputs["Roughness"])
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat, {n: i for i, n in enumerate(names)}


def upload_copy(source, name, mat, cells):
    """Unparented copy of a part under its upload name, with the palette material and one UV layer: every face is a
    small regular polygon in the middle half of its cell (not a point, a tangent needs a UV area)."""
    assert source.matrix_world == Matrix.Identity(4), f"{source.name}: transform is not identity"
    cell_of_face = [cells[n] for n in face_materials(source)]
    me = source.data.copy()
    me.name = name
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    uv = me.uv_layers.new(name=PALETTE_UV)
    for face, cell in zip(me.polygons, cell_of_face, strict=True):
        row, column = divmod(cell, PALETTE_GRID)
        for k, loop in enumerate(face.loop_indices):
            turn = 2 * math.pi * k / face.loop_total
            uv.data[loop].uv = ((column + 0.5 + 0.2 * math.cos(turn)) / PALETTE_GRID,
                                (row + 0.5 + 0.2 * math.sin(turn)) / PALETTE_GRID)
    me.materials.clear()
    me.materials.append(mat)
    me.polygons.foreach_set("material_index", [0] * len(me.polygons))
    obj = bpy.data.objects.new(name, me)
    assert obj.name == name and me.name == name, f"name {name} already taken"
    bpy.context.scene.collection.objects.link(obj)
    return obj


def write_glb(path, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_apply=False,
                              export_yup=True, export_normals=True, export_texcoords=True,
                              export_materials="EXPORT", export_image_format="AUTO", export_vertex_color="NONE",
                              export_animations=False, export_skins=False, export_cameras=False,
                              export_lights=False)
    size = path.stat().st_size
    assert size < MAX_BYTES, f"{path.name}: {size} bytes are over the upload limit"
    print(f"GLB {path} {size} bytes")


def sample_quad_clip(walk):
    def fn(t):
        phase, blend, idle = (2 * math.pi * t / WALK_CYCLE_S, 1.0, 0.0) if walk else (0.0, 0.0, t)
        root = {"pitch": 0.0, "yaw": 0.0, "roll": 0.0, "lift": wc.quad_bob(phase, blend, idle)}
        return wc.sample_quad(phase, blend, idle), root
    return (WALK_CYCLE_S if walk else IDLE_CYCLE_S), fn


def clips_of(clip_set):
    """{name: (duration s, fn(t) -> (joint pose, root))}; a wildlife_motion "idle" replaces the SampleQuad one."""
    if clip_set in bm.CLIPS:
        return {name: (c.duration, lambda t, c=c: c.sample(t)[:2]) for name, c in bm.CLIPS[clip_set].items()}
    out = {"idle": sample_quad_clip(False), "walk": sample_quad_clip(True)}
    for name, clip in wm.CLIPS.get(clip_set, {}).items():
        out[name] = (clip.duration, lambda t, c=clip: c.sample(t)[:2])
    return out


def lowest(joints, verts, root_part, pivot, pose, root):
    """(y, part) of the lowest vertex of the posed rig, root pitch/yaw/roll applied about the Root joint."""
    turn = Matrix.Translation(pivot) @ cr.rot4((root["pitch"], root["yaw"], root["roll"])) @ Matrix.Translation(-pivot)
    mats = cr.pose_matrices(joints, pose, root_part)
    assert set(mats) == set(verts), "a part is not reached by the joints"
    return min(((turn @ mats[p] @ v).y, p) for p, vs in verts.items() for v in vs)


def offset_at(offsets, u):
    """WildlifeClips.Offset: linear between the evenly spaced samples of one loop, wrapping."""
    n = len(offsets)
    at = (u % 1.0) * n
    i = math.floor(at)
    a, b = offsets[i % n], offsets[(i + 1) % n]
    return a + (b - a) * (at - i)


LEG_TOP_TOLERANCE = 0.05  # studs a leg may rise above the torso top in a lying or sitting clip
TORSO_GAP = 0.45  # studs between the lowest point and the torso bottom of a clip lying flat
SUPPORT = 0.15  # studs the lowest front / hind leg vertex of a lying clip may be above the lowest point, in every sample
LEG_INSIDE = 0.25  # studs a leg vertex may be buried deeper in the torso than in the standing rest pose (a hoof through the flank)
RESTING = (0.35, 0.70)  # the part of a lying or sitting clip in which the animal is fully down


def posed_parts(joints, verts, root_part, pivot, pose, root):
    turn = Matrix.Translation(pivot) @ cr.rot4((root["pitch"], root["yaw"], root["roll"])) @ Matrix.Translation(-pivot)
    mats = cr.pose_matrices(joints, pose, root_part)
    return {p: [turn @ mats[p] @ v for v in vs] for p, vs in verts.items()}


def end_gaps(world):
    """(front, hind) = height of the lowest front-leg / hind-leg vertex above the lowest vertex of the whole animal."""
    low = min(v.y for vs in world.values() for v in vs)

    def end(*prefixes):
        return min(v.y for p, vs in world.items() if p.startswith(prefixes) for v in vs) - low
    return end("UpperLeg_F", "LowerLeg_F"), end("UpperLeg_B", "LowerLeg_B")


# held lying pose of the non-wolf quadrupeds (a wolf keeps its sphinx pose): species -> highest knee above the ground
# (studs) of the front knee; the checks fail on the old "leaping" folds
POSE_KNEE_MAX = {"deer": 0.8, "roedeer": 0.5, "goat": 0.5, "sheep": 0.5, "cow": 0.8, "pig": 0.6}
HOOF_BACK = -0.4  # a hind hoof must stay this many studs in front of the rump line (the rearmost torso vertex)
# belly resting on the ground: lowest torso vertex of the middle and of the rear third above the lowest point (studs);
# the rump rises a little by itself and the cow's belly is deeper
BELLY_MAX = {"cow": (0.32, 0.48)}
BELLY_DEFAULT = (0.2, 0.4)
LEG_CROSS = 0.0  # lower legs of the front and the hind end must not intersect (BVH overlap count)
# share of the body height up to which a hind lower-leg vertex may be outside the torso: the pig's hock otherwise sticks out
# of the flank like a fin (a (90,-40) hind fold measures 0.82); the long deer legs fold above the haunch by design
FIN_MAX = {"pig": 0.7}
FIN_DEFAULT = 1.0
UPPER_DOWN = -0.15  # the front upper leg points downward: y of its unit vector (shoulder -> knee) at most this


def pose_metrics(joints, verts, polys, root_part, pivot, pose, root):
    """Held lying pose: front upper leg direction y, highest front knee above the lowest point, rearmost hind hoof beyond the
    rump line (+Z is back) and the BVH overlaps between the front and the hind lower legs of the same side."""
    from mathutils.bvhtree import BVHTree
    turn = Matrix.Translation(pivot) @ cr.rot4((root["pitch"], root["yaw"], root["roll"])) @ Matrix.Translation(-pivot)
    mats = cr.pose_matrices(joints, pose, root_part)
    world = {p: [turn @ mats[p] @ v for v in vs] for p, vs in verts.items()}
    low = min(v.y for vs in world.values() for v in vs)
    at = {name: (parent, Vector(pos)) for name, parent, _child, pos in joints}
    ups, knees = [], []
    for side in "LR":
        sh, kn = at[f"Shoulder_F{side}"], at[f"Knee_F{side}"]
        a = turn @ mats[sh[0]] @ sh[1]
        k = turn @ mats[kn[0]] @ kn[1]
        ups.append((k - a).normalized().y)
        knees.append(k.y - low)
    rump = max(v.z for v in world[root_part])
    hoof = max(v.z for p, vs in world.items() if p.startswith("LowerLeg_B") for v in vs) - rump
    cross = 0
    for side in "LR":
        trees = [BVHTree.FromPolygons([tuple(v) for v in world[f"LowerLeg_{e}{side}"]], polys[f"LowerLeg_{e}{side}"])
                 for e in "FB"]
        cross += len(trees[0].overlap(trees[1]))
    zs = [v.z for v in world[root_part]]
    z0, third = min(zs), (max(zs) - min(zs)) / 3

    def belly(a, b):
        return min(v.y for v in world[root_part] if z0 + a * third <= v.z <= z0 + b * third) - low
    # a leg poking out of the flank like a fin: how high (share of the torso height above the lowest point) the
    # highest hind lower-leg vertex outside the torso is; a leg lying beside the belly stays low
    top = max(v.y for v in world[root_part])
    tree = BVHTree.FromPolygons([tuple(v) for v in world[root_part]], polys[root_part])
    fin = 0.0
    for p, vs in world.items():
        if not p.startswith("LowerLeg_B"):
            continue
        for v in vs:
            share = (v.y - low) / (top - low)
            if share <= fin:
                continue
            odd, origin = 0, Vector(v)
            while True:
                hit = tree.ray_cast(origin, Vector((1.0, 0.0, 0.0)))
                if hit[0] is None:
                    break
                odd += 1
                origin = hit[0] + Vector((1e-4, 0.0, 0.0))
            if not odd % 2 and tree.find_nearest(v)[3] > 0.02:
                fin = share
    return {"upper_y": max(ups), "knee_h": max(knees), "hoof_back": hoof, "cross": cross, "fin": fin,
            "belly_mid": belly(1, 2), "belly_rear": belly(2, 3)}


def check_pose(tag, clip_set, m):
    print(f"POSE {tag}: front upper leg y {m['upper_y']:.2f}, knee height {m['knee_h']:.2f}, "
          f"hind hoof behind rump {m['hoof_back']:.2f}, lower legs crossing {m['cross']}, hind leg out of the flank up to {m['fin']:.2f} of the body height, "
          f"belly gap mid {m['belly_mid']:.2f} rear {m['belly_rear']:.2f}")
    assert m["upper_y"] <= UPPER_DOWN, f"{tag}: the front upper leg points forward (y {m['upper_y']:.2f}), like a leap"
    assert m["knee_h"] <= POSE_KNEE_MAX[clip_set], f"{tag}: a knee is {m['knee_h']:.2f} studs above the ground"
    assert m["hoof_back"] <= HOOF_BACK, f"{tag}: a hind hoof is only {-m['hoof_back']:.2f} studs in front of the rump line"
    mid, rear = BELLY_MAX.get(clip_set, BELLY_DEFAULT)
    assert m["belly_mid"] <= mid and m["belly_rear"] <= rear, \
        f"{tag}: the belly hovers {m['belly_mid']:.2f} (middle) / {m['belly_rear']:.2f} (rear) studs above the ground"
    assert m["fin"] <= FIN_MAX.get(clip_set, FIN_DEFAULT), f"{tag}: a hind leg sticks out of the flank up to {m['fin']:.2f} of the body height, like a fin"
    assert m["cross"] <= LEG_CROSS, f"{tag}: front and hind lower legs intersect ({m['cross']} faces)"


def lying_report(joints, verts, polys, root_part, pivot, duration, fn, window=RESTING, samples=192, stride=3):
    """Worst values over EVERY sample of the clip: leg rise above the torso top, depth of a leg vertex inside the torso,
    height of the front and of the hind legs above the ground (an end in the air); and over the resting `window` only:
    the gap between the torso bottom and the lowest point."""
    from mathutils.bvhtree import BVHTree
    rise = gap = inside = front = hind = -1e9
    for i in range(samples):
        pose, root = fn(duration * i / samples)
        world = posed_parts(joints, verts, root_part, pivot, pose, root)
        low = min(v.y for vs in world.values() for v in vs)
        torso = world[root_part]
        top, bottom = max(v.y for v in torso), min(v.y for v in torso)
        legs = [v for p, vs in world.items() if p.startswith(("UpperLeg", "LowerLeg")) for v in vs[::stride]]
        rise = max(rise, max(v.y for v in legs) - top)
        f, h = end_gaps(world)
        front, hind = max(front, f), max(hind, h)
        if window[0] <= i / samples <= window[1]:
            gap = max(gap, bottom - low)
        tree = BVHTree.FromPolygons([tuple(v) for v in torso], polys[root_part])
        for v in legs:
            odd = 0
            origin = Vector(v)
            while True:
                hit = tree.ray_cast(origin, Vector((1.0, 0.0, 0.0)))
                if hit[0] is None:
                    break
                odd += 1
                origin = hit[0] + Vector((1e-4, 0.0, 0.0))
            if odd % 2:
                inside = max(inside, tree.find_nearest(v)[3])
    return rise, gap, inside, front, hind


def check_lying(tag, flat, report, baseline):
    rise, gap, inside, front, hind = report
    print(f"LYING {tag}: leg rise {rise:.2f}, torso gap {gap:.2f}, leg inside torso {inside:.2f}, "
          f"front up {front:.2f}, hind up {hind:.2f}")
    assert rise <= LEG_TOP_TOLERANCE, f"{tag}: a leg pokes {rise:.2f} studs above the torso top"
    assert not flat or gap <= TORSO_GAP, f"{tag}: the torso floats {gap:.2f} studs above the lowest point"
    assert inside <= baseline + LEG_INSIDE, f"{tag}: a leg is {inside:.2f} studs inside the torso (through the flank)"
    assert hind <= SUPPORT, f"{tag}: the hind legs hang {hind:.2f} studs in the air in some sample"
    assert not flat or front <= SUPPORT, f"{tag}: the front legs hang {front:.2f} studs in the air in some sample"


def ground_offsets(joints, verts, root_part, pivot, duration, fn, lift_scale, tag=None, lying=False):
    """The SAMPLES stored offsets; with `tag` the clip is also checked (see the module docstring)."""
    out, finer = [], []
    n = SAMPLES * (4 if tag else 1)
    for i in range(n):
        pose, root = fn(duration * i / n)
        low, part = lowest(joints, verts, root_part, pivot, pose, root)
        finer.append((low, part, root["lift"] * lift_scale))
        if i % (n // SAMPLES) == 0:
            out.append(root["lift"] * lift_scale - low)
    if tag:
        for i, (low, part, _lift) in enumerate(finer):
            if lying:
                assert not part.startswith(("Head", "Tail", "Jaw")), f"{tag}: lying, but the {part} is the lowest point at {i}/{n}"
            else:
                assert part.startswith("LowerLeg"), f"{tag}: standing, but the {part} is the lowest point at {i}/{n}"
            sunk = low + offset_at(out, i / n)
            assert sunk > -PENETRATION, f"{tag}: sinks {-sunk:.2f} studs into the ground at {i}/{n} (more samples?)"
    return out


def export_species(asset_id, clip_set, lift_scale, out_dir, check_only=False):
    spec = json.loads((REPO / "assets/specs" / f"{asset_id}.json").read_text(encoding="utf-8"))
    bpy.ops.wm.open_mainfile(filepath=str(REPO / spec["source"]))
    parts, (front, rear), (left, right) = rig_of(spec)
    root_part = parts[0]
    prefix = spec["creature"] + "_"

    def short(name):
        return name if name == "HumanoidRootPart" else name.removeprefix(prefix)

    by_child = {short(j["childPart"]): j for j in spec["joints"]}
    assert sorted(by_child) == sorted(parts), f"{asset_id}: every part needs exactly one joint"
    sources = {p: bpy.data.objects[prefix + p] for p in parts}
    verts, centres = {}, {}
    polys = {}
    for part, obj in sources.items():
        verts[part] = [cr.to_roblox(v.co) for v in obj.data.vertices]
        polys[part] = [tuple(p.vertices) for p in obj.data.polygons]
        centres[part] = [(min(v[i] for v in verts[part]) + max(v[i] for v in verts[part])) / 2 for i in range(3)]
    assert centres[front][2] < centres[rear][2], f"{asset_id}: forward is not -Z"
    assert centres[left][0] < 0 < centres[right][0], f"{asset_id}: left is not -X"

    joints = [(j["name"], short(j["parentPart"]), short(j["childPart"]), tuple(j["positionStuds"]))
              for j in spec["joints"] if j["parentPart"] != "HumanoidRootPart"]
    pivot = Vector(by_child[root_part]["positionStuds"])
    entry = {
        "meshPrefix": asset_id,
        "rigKind": spec["rigKind"],
        "hipHeight": spec["rootBox"]["centreStuds"][1],
        "rootSize": spec["rootBox"]["sizeStuds"],
        "parts": [{"name": p, "parent": short(by_child[p]["parentPart"]), "motor": by_child[p]["name"],
                   "pivot": by_child[p]["positionStuds"], "center": centres[p]} for p in parts],
        "ground": {name: {"duration": duration,
                          "offsets": ground_offsets(
                              joints, verts, root_part, pivot, duration, fn, lift_scale,
                              f"{asset_id}/{name}" if spec["rigKind"] == "Quad" else None,
                              name in LYING.get(clip_set, ()))}
                   for name, (duration, fn) in clips_of(clip_set).items()},
    }
    if spec["rigKind"] == "Quad":
        for name, (duration, fn) in clips_of(clip_set).items():
            if name in FLAT.get(clip_set, ()) or name in SITTING.get(clip_set, ()) or name == "idle":
                if name == "idle":  # standing baseline: how deep the legs sit in the torso in the rest pose
                    baseline = lying_report(joints, verts, polys, root_part, pivot, 1.0, lambda t: fn(0.0), samples=1)[2]
                    print(f"STANDING {asset_id}: leg inside torso {baseline:.2f}")
                else:
                    report = lying_report(joints, verts, polys, root_part, pivot, duration, fn)
                    check_lying(f"{asset_id}/{name}", name in FLAT.get(clip_set, ()), report, baseline)
                    if clip_set in POSE_KNEE_MAX and name in FLAT.get(clip_set, ()):
                        worst = None
                        for i in range(8):  # the held window: the worst value of every metric
                            u = RESTING[0] + (RESTING[1] - RESTING[0]) * i / 7
                            m = pose_metrics(joints, verts, polys, root_part, pivot, *fn(duration * u))
                            worst = m if worst is None else {"upper_y": max(worst["upper_y"], m["upper_y"]),
                                                             "knee_h": max(worst["knee_h"], m["knee_h"]),
                                                             "hoof_back": max(worst["hoof_back"], m["hoof_back"]),
                                                             "cross": max(worst["cross"], m["cross"]),
                                                             "fin": max(worst["fin"], m["fin"]),
                                                             "belly_mid": max(worst["belly_mid"], m["belly_mid"]),
                                                             "belly_rear": max(worst["belly_rear"], m["belly_rear"])}
                        check_pose(f"{asset_id}/{name}", clip_set, worst)
    if check_only:
        return entry
    mat, cells = palette_material(sources.values(), asset_id)
    write_glb(out_dir / f"{asset_id}.glb", [upload_copy(sources[p], f"{asset_id}__{p}", mat, cells) for p in parts])
    return entry


def num(v):
    s = f"{v:.4f}".rstrip("0").rstrip(".")
    return "0" if s == "-0" else s


def vec(v):
    return f"Vector3.new({num(v[0])}, {num(v[1])}, {num(v[2])})"


def luau(entries, ids):
    lines = ["--!strict",
             "-- GENERATED by tools/gen/creatures/export_wildlife.py; only the assetId values are edited by hand",
             "-- (regenerating keeps them). Studs, model space: X right, Y up, forward = -Z, origin on the ground",
             "-- under the root. hipHeight is the height of the root part's centre (not Humanoid.HipHeight).",
             "-- ground.<clip>.offsets: total vertical root offset (lift included) at phase i/64, i = 0..63.",
             "return {"]
    for key, _asset, _set, _scale in SPECIES:
        e = entries[key]
        lines += [f"\t{key} = {{", f"\t\tassetId = {ids.get(key, 0)},", f'\t\tmeshPrefix = "{e["meshPrefix"]}",',
                  f'\t\trigKind = "{e["rigKind"]}",',
                  f"\t\thipHeight = {num(e['hipHeight'])},", f"\t\trootSize = {vec(e['rootSize'])},", "\t\tparts = {"]
        for p in e["parts"]:
            lines += ["\t\t\t{", f'\t\t\t\tname = "{p["name"]}",', f'\t\t\t\tparent = "{p["parent"]}",',
                      f'\t\t\t\tmotor = "{p["motor"]}",', f"\t\t\t\tpivot = {vec(p['pivot'])},",
                      f"\t\t\t\tcenter = {vec(p['center'])},", "\t\t\t},"]
        lines += ["\t\t},", "\t\tground = {"]
        for name, clip in e["ground"].items():
            lines += [f"\t\t\t{name} = {{", f"\t\t\t\tduration = {num(clip['duration'])},", "\t\t\t\toffsets = {"]
            lines += [f"\t\t\t\t\t{num(o)}," for o in clip["offsets"]]
            lines += ["\t\t\t\t},", "\t\t\t},"]
        lines += ["\t\t},", "\t},"]
    return "\n".join(lines + ["}", ""])


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="export_wildlife.py")
    ap.add_argument("--out", default="assets/export")
    ap.add_argument("--manifest", default="src/shared/Eldoria/WildlifeManifest.luau")
    ap.add_argument("--only", default=None, help="comma separated manifest keys (Wolf,Pig); implies no manifest")
    ap.add_argument("--check-only", action="store_true", help="run the ground checks only: no GLB, no manifest")
    args = ap.parse_args(argv)
    out, manifest = (p if p.is_absolute() else REPO / p for p in (Path(args.out), Path(args.manifest)))
    out.mkdir(parents=True, exist_ok=True)
    # ids come from the committed manifest too, so a run into another folder keeps them
    ids = {}
    for f in (REPO / "src/shared/Eldoria/WildlifeManifest.luau", manifest):
        if f.exists():
            found = re.findall(r"(\w+)\s*=\s*\{\s*assetId\s*=\s*(\d+)", f.read_text(encoding="utf-8"))
            ids.update({k: int(v) for k, v in found if int(v)})
    chosen = [x for x in SPECIES if not args.only or x[0] in args.only.split(",")]
    entries = {key: export_species(asset, clip_set, scale, out, args.check_only) for key, asset, clip_set, scale in chosen}
    if args.check_only or args.only:
        print("CHECKED", ", ".join(entries))
        return
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_text(luau(entries, ids), encoding="utf-8", newline="\n")
    print("MANIFEST", manifest)


if __name__ == "__main__":
    main()
