"""Enemy "Skeleton archer" (R15, rigid per-part meshes) in the blocky toy style of the owner's enemy overview sheet (front and back views).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/enemy_skeleton_archer.py -- [--stats] [--list] [--preset ID] [--render DIR] [--views all|front,left,...] [--res N] [--samples N] [--save] [--write-data]
  ... -- --render-presets DIR     (front view of every preset into DIR/<preset>/front.png)

Smooth ivory head, the shared player head (the sheet draws a face, no skull holes) under a dark hood with a gold seam, dark jacket with a diagonal strap, shoulder pads and
bracers with gold bands, ivory forearms, ragged skirt, belt with pouch, brown boots and a quiver with arrows on the back. Hands stay empty (no bow).
Head part top 5.3 studs; the hood reaches higher. Shared body and gear: enemy_toy_common.py. Own procedural work, deterministic.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import enemy_common as EC  # noqa: E402

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
D = EC.load_deps(ARGV)
import enemy_toy_common as TC  # noqa: E402

np = D.np
from toy_lib import Comp, sweep  # noqa: E402

X, REPO = D.X, EC.REPO
ID = "enemy-skeleton-archer-v1"
BLEND_REL = f"assets/source/{ID}.blend"
PARTS_REL, PRESETS_REL = "assets/characters/robelior-skeleton-archer.parts.json", "assets/characters/robelior-skeleton-archer.presets.json"
DEFAULT_PRESET = "skeleton_archer_uncommon"      # the colours of the owner's sheet
TARGET_TOP = 5.3
SCALES = TC.fit_scales(TARGET_TOP)
HEAD_YAW, CLEARANCE = 45, .02           # quiver_clear(): head turn in degrees both ways, free space in studs

BASE = dict(bone="#EBDCBF", ink="#22180f", hood="#5A4C48", hood_in="#2E2624", cloth="#4C403C", cloth_dk="#352C2A", glove="#3A3034", trousers="#383136", leather="#6F4731",
            leather_dk="#4A2F21", strap="#573825", boot="#73492F", cuff="#543624", sole="#35251D", gold="#DCA53D", shaft="#80582F", fletch="#EDE2CA")
TIERS = {"Uncommon": dict(BASE)}
TIERS["Common"] = dict(BASE, bone="#D3C39F", hood="#4F483F", hood_in="#2B2620", cloth="#453F38", cloth_dk="#302B26", gold="#957F52", leather="#5C4A39", leather_dk="#3F3226", boot="#5F4A38", fletch="#C9BFA8")
TIERS["Rare"] = dict(BASE, hood="#2F4A72", hood_in="#1A2A44", cloth="#2D4264", cloth_dk="#1F2F4A", fletch="#9CC4F0")
TIERS["Legendary"] = dict(BASE, hood="#4A2150", hood_in="#26102B", cloth="#35203C", cloth_dk="#231429", gold="#F2C34C", leather="#3A2A30", leather_dk="#261B21", fletch="#E0524A", boot="#43343A", cuff="#2C2227")
P = {}


def body(kit, g, slot, opt):
    TC.body(kit, g, slot, opt, dict(torso=P["cloth_dk"], pelvis=P["trousers"], upper_arm=P["cloth"], lower_arm=P["bone"], hand=P["bone"], hand_r=P["glove"], leg=P["trousers"]))


def head(kit, g, slot, opt):
    TC.head(kit, g, slot, opt, P["bone"])


def eyes(kit, g, slot, opt):
    TC.eyes(kit, g, slot, opt, P["ink"])


def face(kit, g, slot, opt):
    kit.put(slot, opt, "Head", "fixed", TC.brows_mouth(g, P["ink"]))


def arch(half, z_low, z_top, radius, n=7):
    """Inverted U in the XZ plane from (-half, z_low) over the top to (half, z_low)."""
    pts = [(-half, z_low), (-half, (z_low + z_top - radius) / 2), (-half, z_top - radius)]
    for s, a0 in ((-1, 180), (1, 90)):
        for i in range(1, n):
            a = math.radians(a0 - 90 * i / (n - 1))
            pts.append((s * (half - radius) + radius * math.cos(a), z_top - radius + radius * math.sin(a)))
    pts += [(half, (z_low + z_top - radius) / 2), (half, z_low)]
    return np.array(pts)


HOOD_ROWS = ((-.70, .99), (-.45, 1.015), (.10, 1.02), (.42, .975), (.64, .89), (.80, .76), (.90, .59))   # (y, scale): a rounded back


def pinch(z, z0):
    """The hood draws in towards its hem (it is not a box)."""
    return 1 - .10 * float(np.clip((z0 + .60 - z) / .62, 0, 1)) ** 2


def hood_shell(g):
    """Thick hood: arch cross sections swept from the face opening to a rounded, closed back. Returns (component, outer rim, inner rim at the front)."""
    z0, top = g.z0, g.top
    outer = arch(.94, z0 - .02, top + .23, .66, 8)
    inner = arch(.79, z0 - .02, top + .065, .40, 8)
    zc = z0 + .55
    n = len(outer)
    verts, cols = [], []
    o_rows = HOOD_ROWS
    i_rows = ((-.70, .99), (-.45, 1.0), (.20, 1.0), (.50, .89), (.69, .75))

    def ring(pts, y, k, col):
        start = len(verts)
        for x, z in pts:
            verts.append((x * k * pinch(z, z0), y, zc + (z - zc) * (k if z > zc else 1 - (1 - k) * .3)))   # the hem stays low at the back
            cols.append(col)
        return list(range(start, start + n))

    o = [ring(outer, y, k, P["hood"]) for y, k in o_rows]
    i = [ring(inner, y, k, P["hood_in"]) for y, k in i_rows]
    faces = []
    for a, b in zip(o, o[1:]):
        faces += [[a[j], a[j + 1], b[j + 1], b[j]] for j in range(n - 1)]
        faces.append([a[0], b[0], b[-1], a[-1]][::-1])
    for a, b in zip(i, i[1:]):
        faces += [[a[j + 1], a[j], b[j], b[j + 1]] for j in range(n - 1)]
    front_o, front_i = o[0], i[0]
    faces += [[front_o[j + 1], front_o[j], front_i[j], front_i[j + 1]] for j in range(n - 1)]
    faces += [[front_o[0], o[1][0], i[1][0], front_i[0]], [front_o[-1], front_i[-1], i[1][-1], o[1][-1]]]
    back = len(verts)
    verts.append((0, .95, zc + .08))
    cols.append(P["hood"])
    faces += [[o[-1][j], o[-1][j + 1], back] for j in range(n - 1)] + [[o[-1][-1], o[-1][0], back]]
    inback = len(verts)
    verts.append((0, .74, zc + .1))
    cols.append(P["hood_in"])
    faces += [[i[-1][j + 1], i[-1][j], inback] for j in range(n - 1)]
    c = Comp(np.array(verts), faces, "#000000")
    c.c = np.array([[int(h[k:k + 2], 16) / 255 for k in (1, 3, 5)] for h in cols])
    c.outward()
    return c, outer, inner


def hood(kit, g, slot, opt):
    z0, top = g.z0, g.top
    shell, outer, inner = hood_shell(g)
    mid = (outer + inner) / 2
    out = [shell, sweep([(x * pinch(z, z0), -.71, z) for x, z in mid], .040, .035, (0, -1, 0), P["gold"], 6, 30, 2.4)]
    zc = z0 + .55
    seam = [(0, y, zc + (top + .23 - zc) * k + .008) for y, k in HOOD_ROWS] + [(0, .96, zc + .08), (0, .91, z0 + .28)]
    out.append(sweep(seam, .028, .022, [(0, 0, 1), (0, 0, 1), (0, 0, 1), (0, .3, 1), (0, .6, 1), (0, 1, .8), (0, 1, .4), (0, 1, 0), (0, 1, -.2)], P["gold"], 5, 20, 2.4))
    kit.put(slot, opt, "Head", "fixed", out)
    t = np.radians(np.linspace(0, 360, 20, endpoint=False))
    ring = np.stack([.78 * np.sin(t), -.56 * np.cos(t), z0 - .04 - .14 * np.clip(np.cos(t), 0, 1) ** 2], 1)
    kit.put(slot, opt, "UpperTorso", "fixed", [sweep(ring, .12, .11, (0, 0, 1), P["hood"], 8, 20, 2.4, True)])


def jacket(kit, g, slot, opt):
    w, z0 = g.w, g.z0
    out = [TC.jacket(g, P["cloth"])] + TC.neckline(g, P["cloth_dk"], .50, .28) + [TC.collar_edge(g, P["gold"], .50, .28, .032)]
    # front strap from his left shoulder over to his right hip; the rear strap meets it on that shoulder
    out.append(TC.strap(g, (.68, z0 - .22), (-.60, w + .12), P["strap"], -1, off=.085, over=True, back_z=z0 - .26))
    z = w + .78
    x = .10
    out += [TC.diamond((x, g.fy(x, z, .12), z), .17, .17, P["gold"]), TC.diamond((x, g.fy(x, z, .17), z), .075, .075, P["leather_dk"], depth=.025)]
    out.append(TC.strap(g, (.68, z0 - .22), (-.60, w + .12), P["strap"], 1, off=.075))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def pads(kit, g, slot, opt):
    TC.shoulders(kit, g, slot, opt, P["cloth"], P["gold"])


def bracers(kit, g, slot, opt):
    xa, el, wr = g.xa, g.el, g.wr
    top = wr + .42
    out = [TC.blk([(wr + .01, xa, 0, .36, .36, .14), (top, xa, 0, .38, .38, .15)], P["cloth_dk"], bevel=.04, m=1)]
    out += [TC.prism(z, z + .085, xa, 0, hw, hw, .15, P["gold"], bevel=.025, m=1) for z, hw in ((wr + .02, .385), (top - .07, .405))]
    kit.lr(slot, opt, "LowerArm", "fixed", out)


def belt(kit, g, slot, opt):
    TC.belt(kit, g, slot, opt, P["leather_dk"], P["gold"], P["strap"], pouches=((-.56, -1),))


def tasset(kit, g, slot, opt):
    TC.tasset(kit, g, slot, opt, P["cloth"], P["cloth_dk"], depth=.40, jag=.28)


def quiver(kit, g, slot, opt):
    """Leather quiver slung diagonally on the back, mouth over his right shoulder, with arrows sticking out."""
    w, z0 = g.w, g.z0
    a, b = np.array((.34, .73, w - .02)), np.array((-1.16, .82, z0 - .16))      # the mouth sits outside the sweep of the turning hood
    d = (b - a) / np.linalg.norm(b - a)
    side = np.cross(d, (0, 1, 0))
    out = [sweep([a, (a + b) / 2, b], lambda t: .20 + .05 * t, .19, (0, 1, 0), P["leather"], 12, 8, 3.0, ends=.04)]
    for t, grow in ((.08, .025), (.62, .03), (.97, .035)):
        c = a + (b - a) * t
        rr = .20 + .05 * t + grow
        out.append(sweep([c - d * .06, c + d * .06], rr, .19 + grow, (0, 1, 0), P["leather_dk"], 12, 4, 3.0))
    mark = a + (b - a) * .38
    out.append(TC.diamond((mark[0], mark[1] + .19, mark[2]), .09, .12, P["strap"], (0, 1, 0), .04))
    for k, (off, dy, length) in enumerate(((-.19, .02, .66), (-.07, -.08, .90), (.06, .06, .80), (.19, -.04, .62), (.0, .10, .96))):
        aim = d + np.array((-.12, 0, .22))
        aim /= np.linalg.norm(aim)
        base = b + side * off + np.array((0, dy, 0)) - d * .08
        tip = base + aim * (length + .08) + side * off * .5
        out.append(sweep([base, tip], .028, .028, (0, 1, 0), P["shaft"], 5, 4, 2.0))
        back = tip - (tip - base) / np.linalg.norm(tip - base) * .32
        for normal in ((0, 1, 0), side):
            out.append(sweep([back, (back + tip) / 2, tip + d * .02], lambda t: .115 * np.sin(np.pi * np.clip(t, .12, .9)), .014, normal, P["fletch"], 4, 6, 2.0))
    kit.put(slot, opt, "UpperTorso", "fixed", out)


def quiver_clear(rig, meshes):
    """Quiver and arrows stay outside the hood, also with the head turned up to HEAD_YAW degrees to either side. The hood is taken as its convex hull (that
    includes its cavity): no surface of the quiver meshes may cross the hull and no vertex may lie inside it or closer than CLEARANCE to it."""
    import bmesh
    from mathutils import Matrix, Vector
    from mathutils.bvhtree import BVHTree
    hood_v = [v for m in meshes.values() if m["key"][0] == "hood" and m["key"][2] == "Head" for v in m["v"]]
    quiver_meshes = [m for m in meshes.values() if m["key"][0] == "accessory"]
    assert hood_v and quiver_meshes, "no hood or quiver to check"
    bm = bmesh.new()
    for v in hood_v:
        bm.verts.new(v)
    res = bmesh.ops.convex_hull(bm, input=list(bm.verts))
    bmesh.ops.delete(bm, geom=[e for e in res["geom_interior"] if isinstance(e, bmesh.types.BMVert)], context="VERTS")
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.verts.index_update()
    hull_v = [v.co.copy() for v in bm.verts]
    hull_f = [[v.index for v in f.verts] for f in bm.faces]
    planes = [(f.normal.copy(), f.normal.dot(f.verts[0].co)) for f in bm.faces]
    bm.free()
    neck = Vector(rig.pivot["Head"][:])
    for yaw in range(-HEAD_YAW, HEAD_YAW + 1, 5):
        turn = Matrix.Rotation(math.radians(yaw), 3, "Z")
        hull = BVHTree.FromPolygons([turn @ (v - neck) + neck for v in hull_v], hull_f)
        back = turn.inverted()
        for m in quiver_meshes:
            pts = [Vector(v) for v in m["v"].tolist()]
            assert not hull.overlap(BVHTree.FromPolygons(pts, m["f"].tolist())), f"quiver crosses the hood at head yaw {yaw}"
            for q in pts:
                local = back @ (q - neck) + neck
                gap = max(n.dot(local) - d for n, d in planes)
                assert gap > CLEARANCE, f"quiver inside or within {CLEARANCE} of the hood at head yaw {yaw}: {tuple(round(c, 3) for c in q)} (gap {gap:.3f})"


def boots(kit, g, slot, opt):
    TC.boots(kit, g, slot, opt, P["boot"], P["cuff"], P["sole"])


BUILDERS = {
    "body.archer_body": (body, "archer_body"), "head.archer_head": (head, "archer_head"), "eyes.archer_ink": (eyes, "archer_ink"), "face.archer_smirk": (face, "archer_smirk"),
    "hood.archer_hood": (hood, "archer_hood"), "torso.archer_jacket": (jacket, "archer_jacket"), "shoulders.archer_pads": (pads, "archer_pads"),
    "bracers.archer_bands": (bracers, "archer_bands"), "belt.archer_pouch": (belt, "archer_pouch"), "tasset.archer_torn": (tasset, "archer_torn"),
    "accessory.archer_quiver": (quiver, "archer_quiver"), "boots.archer_boots": (boots, "archer_boots"),
}
NOTES = {
    "body.archer_body": "Blocky R15 body: dark sleeves, ivory forearms, ivory left and dark gloved right block fist, dark trousers.", "head.archer_head": "Smooth ivory head in the shape of the player head (shared Robelior form).",
    "eyes.archer_ink": "Black oval eyes.", "face.archer_smirk": "Angry slanted brows and a smirk.", "hood.archer_hood": "Dark hood with gold face trim and back seam, and its collar.",
    "torso.archer_jacket": "Dark jacket with gold V trim, diagonal strap from the left shoulder with a gold buckle, back strap.", "shoulders.archer_pads": "Dark shoulder pads with gold rims.",
    "bracers.archer_bands": "Short dark bracers with gold bands.", "belt.archer_pouch": "Broad belt with square gold buckle and a pouch.",
    "tasset.archer_torn": "Ragged dark skirt over the thighs.", "accessory.archer_quiver": "Leather quiver with arrows on the back (worn gear, no bow).",
    "boots.archer_boots": "Big brown boots with cuffs and dark soles.",
}
_all = ["body.archer_body", "head.archer_head", "eyes.archer_ink", "face.archer_smirk", "hood.archer_hood", "torso.archer_jacket", "shoulders.archer_pads",
        "bracers.archer_bands", "belt.archer_pouch", "tasset.archer_torn", "accessory.archer_quiver", "boots.archer_boots"]
PRESETS = {"skeleton_archer_common": ("Common", [p for p in _all if not p.startswith("shoulders.")]), "skeleton_archer_uncommon": ("Uncommon", _all),
           "skeleton_archer_rare": ("Rare", _all), "skeleton_archer_legendary": ("Legendary", _all)}

MODEL = TC.Model(D, dict(
    name="SKELETON ARCHER", id=ID, script="enemy_skeleton_archer.py", race="skeleton_archer", role="archer", target=TARGET_TOP, scales=SCALES, tiers=TIERS, palette=P, builders=BUILDERS, notes=NOTES,
    presets=PRESETS, default=DEFAULT_PRESET, maxTriangles=12000, extra_check=quiver_clear, parts_rel=PARTS_REL, presets_rel=PRESETS_REL, blend_rel=BLEND_REL, extra_tops=("hood",),
    tier_note="names follow the item rarities (src/shared/Eldoria/UiTheme.luau); palettes are TIERS in the generator. Uncommon is the default and the colours of the sheet; Common is dull without shoulder pads.",
    description="Enemy Skeleton archer in the blocky toy style of the owner's enemy overview sheet: ivory head shaped like the player head with a drawn face under a dark hood with gold trim, dark jacket with diagonal strap, shoulder pads and bracers with gold bands, ivory forearms, ragged skirt, belt with pouch, brown boots and a quiver with arrows. 15 rigid R15 parts plus separate gear meshes; head part top 5.3 studs, the hood reaches higher; hands empty.",
    weapon_note="hands stay empty, no bow is baked. The game has no bows and no weapon entry for an archer; nothing is attached. The quiver is worn gear. This model is not wired into the game.",
))
build_meshes, check = MODEL.build_meshes, MODEL.check

if __name__ == "__main__":
    MODEL.main(ARGV)
