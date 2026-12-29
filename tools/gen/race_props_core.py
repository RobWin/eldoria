"""Race props, bpy-free core (tools/gen/race_props*.py): the item schema, the Blender -> Studio frame, the hinge signs and the Studio data file.

One file per race (race_props_orc.py, later race_props_dwarf.py, race_props_elf.py) only lists items: a Leaf for every moving part with ONE hinge point that
the mesh builder AND tools/studio/race_props_data.luau both read, so mesh and data cannot drift apart. The CLI is tools/gen/race_props.py.

Frames. Blender (authoring): studs, x east, y north, z up, front = -Y. Studio (data): piece frame = the floor point under the middle of the footprint, x right,
y up, studs. FRONT_STUDIO is the direction the front faces after the Studio import. It is ONE constant here.

    UNVERIFIED: "-Z" is what was recorded for the imported Crown props (assets/catalog/roblox-model-ids-crown.md: "the front faces -Z in Studio after import").
    No race prop has been imported yet. Measure one imported prop (front face, a hinge) before trusting it; changing the constant and regenerating the data
    recomputes every position and sign (mirrored hinges included).

Studio mapping for "-Z": glTF is Blender (x, y, z) -> (x, z, -y) with the front on +Z; the observed import turns the model by 180 degrees about Y, so
Studio = (-bx, bz, by). For "+Z" (importer keeps glTF): Studio = (bx, bz, -by).

The client rotates a leaf like src/client/EldoriaDoors.client.luau openedCFrame: pivot = closed * Hinge; a turn is CFrame.Angles(0, rad(angle * sign), 0) about the
attachment's Y axis; a slide is CFrame.new(0, 0, SlideDistance) along its Z axis. Hinge orientation: doors and drawers identity (turn about the piece Y axis, slide
along the piece Z axis); lids Hinge = CFrame.fromMatrix(Vector3.zero, Vector3.yAxis, Vector3.xAxis) (turn about the piece X axis).
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

FRONT_STUDIO = "-Z"   # UNVERIFIED until one imported race prop is measured (see the module docstring)
FRONT_VECTOR = {"-Z": (0.0, 0.0, -1.0), "+Z": (0.0, 0.0, 1.0)}
LID_TURN_AXIS = "x"
DOOR_TURN_AXIS = "y"


def to_studio(p, front=None):
    """Blender point or size-free vector -> Studio piece frame (studs)."""
    bx, by, bz = p
    f = front or FRONT_STUDIO
    if f == "-Z":
        return (-bx, bz, by)
    if f == "+Z":
        return (bx, bz, -by)
    raise ValueError(f)


def size_to_studio(s):
    """Extent (x, y, z) in Blender -> (width, height, depth) in the piece frame."""
    return (s[0], s[2], s[1])


@dataclass(frozen=True)
class Leaf:
    """A moving part. name: the Studio part name (must start with "Leaf"). mesh: the module name in Blender / node name token. mode: lid | door | drawer.
    hinge: Blender point the part turns about (drawer: its face middle). edge: Blender point of the free edge, farthest from the hinge (lid, door; drawer: None).
    open: degrees (lid, door) or studs of travel (drawer)."""
    name: str
    mesh: str
    mode: str
    hinge: tuple
    open: float
    edge: tuple | None = None


@dataclass
class Box:
    """Collision stand-in box (Blender studs): name, size (x, y, z), centre."""
    name: str
    size: tuple
    c: tuple


@dataclass
class Item:
    name: str                      # short name: asset id = race prefix + name
    title: str
    label: str                     # German label (ContainerLabel; for decoration only the German name, not wired)
    kind: str | None               # ContainerKind: chest, barrel, shelf, rack, sacks, ...; None = decoration only (no container tag, no attributes)
    size: tuple                    # target w x d x h in studs (Blender x, y, z)
    summary: str
    front: str                     # what the front shows
    tags: tuple
    placement: dict
    build: object = None           # builder(item) -> Built, or None for a reused asset
    leaves: tuple = ()
    boxes: tuple = ()
    asset: str | None = None       # a reused existing asset id (no build, no spec)
    notes: str = ""
    sheet: str = ""                # the row/drawing of the design sheet, text only


@dataclass
class Built:
    parts: list                    # body Parts (flat colour and glow)
    leaves: dict = field(default_factory=dict)   # Leaf.name -> Part (geometry in the model frame; the origin is moved to the hinge on export)


# ------------------------------------------------------------------ rotation maths (the same convention as CFrame.Angles)
def rot_x(v, deg):
    a = math.radians(deg)
    x, y, z = v
    return (x, y * math.cos(a) - z * math.sin(a), y * math.sin(a) + z * math.cos(a))


def rot_y(v, deg):
    a = math.radians(deg)
    x, y, z = v
    return (x * math.cos(a) + z * math.sin(a), y, -x * math.sin(a) + z * math.cos(a))


def sub(a, b):
    return tuple(i - j for i, j in zip(a, b))


def add(a, b):
    return tuple(i + j for i, j in zip(a, b))


def dot(a, b):
    return sum(i * j for i, j in zip(a, b))


def leaf_row(leaf, front=None):
    """The Studio data row of a leaf. The sign is computed, not typed: the one of +1/-1 for which a lid lifts its front edge and a door swings to the front."""
    f = front or FRONT_STUDIO
    fv = FRONT_VECTOR[f]
    h = to_studio(leaf.hinge, f)
    row = {"name": leaf.name, "mesh": leaf.mesh, "mode": leaf.mode, "hinge": h}
    if leaf.mode == "drawer":
        row["slide"] = round(leaf.open * dot((0.0, 0.0, 1.0), fv), 3)   # along the piece +Z; negative when the front is -Z
        return row
    e = to_studio(leaf.edge, f)
    rel = sub(e, h)
    row["edge"] = e
    rotate = rot_x if leaf.mode == "lid" else rot_y
    row["axis"] = LID_TURN_AXIS if leaf.mode == "lid" else DOOR_TURN_AXIS
    good = []
    for s in (1, -1):
        moved = rotate(rel, s * leaf.open)
        if leaf.mode == "lid":
            ok = moved[1] > rel[1] + 1e-6
        else:
            ok = dot(sub(moved, rel), fv) > 1e-6
        if ok:
            good.append(s)
    if len(good) != 1:
        raise SystemExit(f"{leaf.name}: hinge {leaf.hinge} edge {leaf.edge} gives no unique turn sign ({good})")
    row["sign"] = good[0]
    return row


def check_leaf(leaf, front=None):
    """Reject a leaf that cannot work: a lid hinge must sit on the back (opposite the front), a drawer face on the front side."""
    f = front or FRONT_STUDIO
    fv = FRONT_VECTOR[f]
    h = to_studio(leaf.hinge, f)
    if not leaf.name.startswith("Leaf"):
        raise SystemExit(f"{leaf.name}: a leaf part must be named Leaf*")
    if leaf.mode == "lid" and dot(h, fv) >= 0:
        raise SystemExit(f"{leaf.name}: the lid hinge {h} is not on the side opposite the front {f}")
    if leaf.mode == "drawer" and leaf.open <= 0:
        raise SystemExit(f"{leaf.name}: drawer travel must be positive")


def check_leaves(item):
    """Rules of the wiring tool: one OpenAngle per model is taken from the first leaf, so a model never mixes modes and its turning leaves share one angle; a leaf
    name or mesh token must not contain another one (the tool finds a mesh part by substring)."""
    lv = item.leaves
    if item.kind is None and lv:
        raise SystemExit(f"{item.name}: a decoration (kind None) cannot have leaves (it gets stand-ins only)")
    if len({lf.mode for lf in lv}) > 1:
        raise SystemExit(f"{item.name}: leaves mix modes {sorted({lf.mode for lf in lv})}")
    if len({lf.open for lf in lv}) > 1:
        raise SystemExit(f"{item.name}: leaves have different open values {[lf.open for lf in lv]}")
    names = [x for lf in lv for x in (lf.name, lf.mesh)]
    if len(set(names)) != len(names) or any(a != b and a in b for a in names for b in names):
        raise SystemExit(f"{item.name}: leaf names/meshes {names} are not distinct or contain each other")


def fmt(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(v, (int, float)):
        r = round(float(v), 3)
        if r == 0:
            r = 0.0
        return f"{r:g}"
    if isinstance(v, (tuple, list)):
        return "{ " + ", ".join(fmt(x) for x in v) + " }"
    raise TypeError(v)


def piece_row(key, race, item, asset, bounds, leaf_rows, stands, back_swing):
    """Data text of one piece (a Lua table literal, tab indented once)."""
    o = [f"\t\t[{fmt(key)}] = {{"]
    if item.kind is None:                                                       # decoration: no kind, no label, no container wiring
        o.append(f"\t\t\tasset = {fmt(asset)}, race = {fmt(race)}, container = false, openable = {fmt(bool(leaf_rows))},")
    else:
        o.append(f"\t\t\tasset = {fmt(asset)}, race = {fmt(race)}, container = true, kind = {fmt(item.kind)}, label = {fmt(item.label)}, openable = {fmt(bool(leaf_rows))},")
    o.append(f"\t\t\tbounds = {{ size = {fmt(bounds[0])}, center = {fmt(bounds[1])} }}, backSwing = {fmt(back_swing)},")
    o.append("\t\t\tleaves = {" + ("" if leaf_rows else " },"))
    for r in leaf_rows:
        bits = [f"name = {fmt(r['name'])}", f"mesh = {fmt(r['mesh'])}", f"mode = {fmt(r['mode'])}", f"hinge = {fmt(r['hinge'])}"]
        if r["mode"] == "drawer":
            bits.append(f"slide = {fmt(r['slide'])}")
        else:
            bits += [f"edge = {fmt(r['edge'])}", f"axis = {fmt(r['axis'])}", f"sign = {fmt(r['sign'])}", f"openAngle = {fmt(r['openAngle'])}"]
        o.append("\t\t\t\t{ " + ", ".join(bits) + " },")
    if leaf_rows:
        o.append("\t\t\t},")
    o.append("\t\t\tstand = {")
    for s in stands:
        o.append(f"\t\t\t\t{{ name = {fmt(s['name'])}, size = {fmt(s['size'])}, center = {fmt(s['center'])} }},")
    o.append("\t\t\t},")
    o.append("\t\t},")
    return "\n".join(o)


def data_text(rows, front=None):
    f = front or FRONT_STUDIO
    head = [
        "-- Generated by tools/gen/race_props.py. Do not edit by hand.",
        "-- Piece frame: floor point under the middle of the footprint, x right, y up, studs. `bounds` = the closed piece's bounding box in that frame: size { width, height, depth } and its center.",
        f'-- front = "{f}": the direction the front faces after the Studio import. UNVERIFIED: measure one imported prop first; the constant is FRONT_STUDIO in',
        "-- tools/gen/race_props_core.py, regenerate the file after a change.",
        "-- leaves: Hinge attachment at `hinge` (piece frame). axis \"y\" (doors): Hinge = identity orientation. axis \"x\" (lids): Hinge = CFrame.fromMatrix(Vector3.zero,",
        "-- Vector3.yAxis, Vector3.xAxis). sign = HingeSign, computed so a lid lifts its front edge and a door swings to the front. drawer: SlideDistance = slide",
        "-- (negative = towards a front at -Z). edge = the free edge of the leaf. mesh = the token in the node name of the leaf mesh (`Leaf Lid`).",
        "-- stand: invisible collision stand-in boxes inside the model (piece frame): size, center. backSwing: how far the open lid reaches behind the closed body.",
        "-- A piece without leaves is search-only (no EldoriaOpenable). container = false: decoration only, the tool adds stand-ins and nothing else (no tag, no attribute).",
        "-- stylua: ignore",
        "return {",
        "\tversion = 1,",
        f"\tfront = {fmt(f)},",
        f"\tfrontVector = {fmt(FRONT_VECTOR[f])},",
        "\tpieces = {",
    ]
    return "\n".join(head + rows + ["\t},", "}", ""])
