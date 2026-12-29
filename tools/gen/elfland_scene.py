"""Sample elf giant-tree settlement: writes the layout data and renders preview views. Nothing is saved into the repo
except tools/gen/elfland_layout.json (with --write-layout); the scene .blend is never saved; renders go outside the repo.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/elfland_scene.py -- [--write-layout] [--render hero,ground,top,dusk] [--compare] \
      [--mountains DIR] [--toy DIR] [--out DIR] [--samples N]     (or env ELFLAND_MOUNTAINS, ELFLAND_TOY)
  ... elfland_scene.py -- --layout tools/gen/elfland_city_baum1.json --render top,oblique,ground,canopy     (tree cities)

The layout (module id, position in studs, yaw in degrees, joints between sockets) is data in tools/gen/elfland_layout.json.
External pieces (`external: true`) come from other worktrees' exported GLBs given as --mountains (ENV-602 cliff wall,
ENV-608 waterfall, already in studs) and --toy (env-toy-oak-a, env-toy-spruce-a); without a folder, or when a
file is missing, they are skipped with a warning.
--layout renders another layout file (default: the sample). A tree city (it has a `city` key, see elfland_city.py) gets its cameras
from its bounds and markers, a stepped ground proxy from its planned heights and pads, and stand-ins for huts and forest; its
pictures are called city-<name>-<view>.png. --write-layout only ever writes the sample.
"""
from __future__ import annotations

import json
import math
import os
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import elfland_city as C  # noqa: E402
import elfland_geo as G  # noqa: E402
import elfland_kit as K  # noqa: E402
import elfland_render as R  # noqa: E402

REPO = R.REPO
LAYOUT = REPO / "tools" / "gen" / "elfland_layout.json"
P = "env-elfland-"
GZ = 0.5
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
arg = lambda k, d=None: argv[argv.index(k) + 1] if k in argv else d
MOUNT = arg("--mountains", os.environ.get("ELFLAND_MOUNTAINS"))       # folder with the exported GLBs of the mountains kit
TOY = arg("--toy", os.environ.get("ELFLAND_TOY"))                     # folder with the exported GLBs of the toy nature kit
OUT = Path(arg("--out", str(R.OUT_DEFAULT)))
SAMPLES = int(arg("--samples", "28"))
SOURCE = Path(arg("--layout", str(LAYOUT)))                         # layout to render


def rzm(deg):
    return Matrix.Rotation(math.radians(deg), 3, "Z")


def specs():
    return {p.stem: json.loads(p.read_text(encoding="utf-8")) for p in (REPO / "assets" / "specs").glob("env-elfland-*.json")}


def build_layout():
    sp = specs()
    sock = lambda aid, name: next(s for s in sp[aid]["sockets"] if s["name"] == name)
    items, joints, ext = [], [], []

    def add(name, aid, pos, yaw, **kw):
        items.append({"name": name, "id": P + aid if not aid.startswith(("env-", "scene-")) else aid, "pos": [round(v, 3) for v in pos], "yaw": round(yaw, 3), **kw})

    def sock_list(aid, typ):
        return [s for s in sp[P + aid]["sockets"] if s["type"] == typ]

    def J(a, sa, b, sb):
        joints.append([a, sa, b, sb])

    def world(name, sname):
        it = next(i for i in items if i["name"] == name)
        s = sock(it["id"], sname)
        v = Matrix.Translation(it["pos"]) @ Matrix.Rotation(math.radians(it["yaw"]), 4, "Z") @ Vector(s["position"])
        return v

    trees = {"A": (0.0, 0.0, 4), "B": (58.69, 58.69, 4), "D": (-58.69, 58.69, 3), "C": (0.0, 117.38, 4)}
    for tn, (x, y, n) in trees.items():
        its, js = K.giant_tree_items(tn, x, y, GZ, n, yaw=0.0, crown=("green", "gold", "blossom", "green")["ABCD".index(tn)], seed=ord(tn))
        byn = {i["name"]: i for i in its}
        for it in its:
            if it["pos"] is None:
                ln = byn[it["onLimb"]]
                m = Matrix.Translation(ln["pos"]) @ Matrix.Rotation(math.radians(ln["yaw"]), 4, "Z")
                it["pos"] = [round(v, 3) for v in (m @ Vector((K.LIMB_B_LEN, 0, K.LIMB_B_RISE + 0.8)))]
                del it["onLimb"]
            items.append(it)
        joints.extend(js)
    # ring helper
    def ring(tree, tname, zrel_mount, z, yaws, tag):
        names = []
        for yw in yaws:
            nm = f"{tree}.ring{tag}{yw}"
            add(nm, "platform-ring-quarter", (trees[tree][0], trees[tree][1], z), yw)
            J(tname, f"mount-{zrel_mount}", nm, "mount")
            names.append((yw, nm))
        for (y0, n0) in names:
            for (y1, n1) in names:
                if y1 == (y0 + 90) % 360:
                    J(n0, "end", n1, "start")
        return dict(names)

    def stairs(tree, z0, tname_for):
        x, y, _ = trees[tree]
        out = []
        for k in range(4):
            nm = f"{tree}.stair{int(z0)}_{k}"
            add(nm, "stair-spiral-quarter", (x, y, z0 + 8 * k), 90 * k, **({"grounded": True} if (k == 0 and z0 == GZ) else {}))
            tn, mnt = tname_for(k)
            if tn:
                J(tn, f"mount-{mnt}", nm, "mount")
            if out:
                J(out[-1], "end", nm, "start")
            out.append(nm)
        return out

    # A: stair from the ground (4 quarters) to ring at 32.5
    sA = stairs("A", GZ, lambda k: (("A.t0", 0) if k == 3 else (None, 0)))
    rA = ring("A", "A.t0", 8, GZ + 32, (0, 90, 180), "")
    J(sA[3], "end", rA[0], "start")
    # railings across the open end of A's ring (radial edge at 270 degrees)
    # bolted to the outside of the deck end, so the full deck stays walkable; the inner posts disappear in the trunk
    pos = Matrix.Rotation(math.radians(270), 3, "Z") @ Vector((17.2, 0.6, 0))
    add("A.endrail", "platform-railing-16", (pos.x, pos.y, GZ + 32 - 0.4), 90)
    # B: ring at 32.5 (yaw 90,180,270) + stair up to ring at 64.5
    rB = ring("B", "B.t0", 8, GZ + 32, (90, 180, 270), "L")
    sB = stairs("B", GZ + 32, lambda k: ((("B.t0", 8 * (k + 1)) if k < 3 else ("B.t1", 0))))
    J(rB[270], "end", sB[0], "start")
    rB2 = ring("B", "B.t1", 8, GZ + 64, (0, 90, 180), "U")
    J(sB[3], "end", rB2[0], "start")
    # C: full ring at 64.5, D: full ring at 32.5
    rC = ring("C", "C.t1", 8, GZ + 64, (0, 90, 180, 270), "")
    rD = ring("D", "D.t0", 8, GZ + 32, (0, 90, 180, 270), "")
    # bridges
    def bridge(nm, aid, a_ring, b_ring, ang, z):
        ax, ay = [(i["pos"][0], i["pos"][1]) for i in items if i["name"] == a_ring][0]
        c = Vector((ax, ay, z)) + Vector((math.cos(math.radians(ang)), math.sin(math.radians(ang)), 0)) * (K.RING_OUT + 16)
        add(nm, aid, tuple(c), ang - 90)
        J(a_ring, "out", nm, "s")
        J(nm, "n", b_ring, "out")
    bridge("brAB", "bridge-arched-32", rA[0], rB[180], 45, GZ + 32)
    bridge("brBC", "bridge-arched-32", rB2[90], rC[270], 135, GZ + 64)
    bridge("brAD", "bridge-rope-32", rA[90], rD[270], 135, GZ + 32)
    # walkway + deck-32 on two limbs, with a scene-only placeholder hut, railings, banners and lanterns
    def hut_deck(tree, tag, ring_name, phi, zc, tname, mount):
        cx, cy, _ = trees[tree]
        d = Vector((math.cos(math.radians(phi)), math.sin(math.radians(phi)), 0))
        add("wk" + tag, "walkway-straight-16", (cx + d.x * (K.RING_OUT + 8), cy + d.y * (K.RING_OUT + 8), zc), phi - 90)
        J(ring_name, "out", "wk" + tag, "s")
        dc = Vector((cx, cy, zc)) + d * K.DECK_D
        at = lambda x, y: Vector((dc.x, dc.y, 0)) + rzm(phi - 90) @ Vector((x, y, 0))
        add("deck" + tag, "platform-deck-32", tuple(dc), phi - 90)
        J("wk" + tag, "n", "deck" + tag, "walk-s")
        for lab, sx in (("L", -1), ("R", 1)):
            v = at(sx * K.DECK_SUP[0], K.DECK_SUP[1]) - Vector((cx, cy, 0))
            ln = f"limb{tag}{lab}"
            add(ln, "tree-limb-a", (cx, cy, zc - 8), math.degrees(math.atan2(v.y, v.x)))
            J(tname, f"mount-{mount}", ln, "mount")
            J(ln, "tip", "deck" + tag, "support" + lab)
            it = items[-1]
            m = Matrix.Translation(it["pos"]) @ Matrix.Rotation(math.radians(it["yaw"]), 4, "Z")
            for lx in (20, 32):
                add(f"hang{tag}{lab}{lx}", "lantern-hanging", tuple(m @ Vector((lx, 0, -2.8))), 0)
            q = at(sx * 13.7, 2)
            add(f"lamp{tag}{sx}", "lantern-post", (q.x, q.y, zc), phi - 90)
            for sy in (-1, 1):
                q = at(sx * 13.6, sy * 13.6)
                add(f"ban{tag}{sx}{sy}", "banner-leaf", (q.x, q.y, zc), phi - 90)
        add("hut" + tag, "scene-placeholder-hut", (dc.x, dc.y, zc + 0.14), phi - 90, placeholder=True)
        h = K.DECK32 / 2 - 0.6
        for en, (cxl, cyl, yw) in {"s": (0, -h, 0), "n": (0, h, 0), "e": (h, 0, 90), "w": (-h, 0, 90)}.items():
            for o in ((-12, -4, 4, 12) if en != "s" else (-12, 12)):      # the edge with the walkway stays open
                lx, ly = (o, cyl) if yw == 0 else (cxl, o)
                q = at(lx, ly)
                add(f"rail{tag}{en}{o}", "platform-railing-8", (q.x, q.y, zc), phi - 90 + yw)

    hut_deck("C", "C", rC[90], 135.0, GZ + 64, "C.t1", 0)
    hut_deck("D", "D", rD[180], 225.0, GZ + 32, "D.t0", 0)
    hut_deck("B", "B", rB[270], 315.0, GZ + 32, "B.t0", 0)
    # lanterns under the ring edges, only where no stair turn passes below
    for tree, names, yaws, z in (("A", rA, (0, 90), 32), ("B", rB, (90, 180, 270), 32), ("B", rB2, (0, 90), 64), ("C", rC, (0, 90, 180, 270), 64), ("D", rD, (0, 90, 180, 270), 32)):
        for yw in yaws:
            for da in (22, 68):
                q = rzm(yw + da) @ Vector((K.RING_OUT - 0.5, 0, 0))
                add(f"{names[yw]}.lamp{da}", "lantern-hanging", (trees[tree][0] + q.x, trees[tree][1] + q.y, GZ + z - 2.6), 0)
    # doors, steps, banners, lamps at A's foot
    for sx in (-1, 1):
        add(f"banA{sx}", "banner-leaf", (sx * 10, -29, GZ), 0)
        add(f"lampA{sx}", "lantern-post", (sx * 16, -34, GZ), 0)
    # path, spring, pool, arch, props
    props = [("signpost", "signpost", (12, -34), 200), ("spring", "spring-spout", (36, -58), 0), ("pool", "moon-pool", (-40, -62), 0), ("arch", "root-arch", (0, -108), 0),
             ("rune", "rune-stone", (27, -78), 15), ("lampP1", "lantern-post", (-9, -52), 0), ("lampP2", "lantern-post", (9, -76), 0), ("lampP3", "lantern-post", (-9, -92), 0),
             ("banP", "banner-leaf", (9, -52), 0)]
    for nm, aid, (x, y), yw in props:
        add(nm, aid, (x, y, GZ), yw)
    r = random.Random(11)
    for i in range(14):
        a = r.uniform(0, 360)
        t = list(trees.values())[i % 4][:2]
        rr = r.uniform(30, 46)
        x, y = t[0] + math.cos(math.radians(a)) * rr, t[1] + math.sin(math.radians(a)) * rr
        if abs(x) < 14 and y < 0:
            continue
        aid = ("mushroom-glow-a", "mushroom-glow-b", "fern-giant", "fern-giant")[i % 4]
        add(f"plant{i}", aid, (x, y, GZ), r.uniform(0, 360))
    for i in range(6):
        t = list(trees.values())[i % 4]
        a = r.uniform(110, 250)
        add(f"rg{i}", ("root-ground-a", "root-ground-b")[i % 2], (t[0] + math.cos(math.radians(a)) * 44, t[1] + math.sin(math.radians(a)) * 44, GZ), r.uniform(0, 360))
    # ground tiles on the 8 stud grid
    tt = [(v[0], v[1]) for v in trees.values()]
    spots = [(36, -58), (-40, -62), (0, -108)]
    for i in range(-14, 15):
        for j in range(-18, 25):
            cx_, cy_ = 8 * i + 4, 8 * j + 4
            d_t = min(math.hypot(cx_ - a, cy_ - b) for a, b in tt)
            d_s = min(math.hypot(cx_ - a, cy_ - b) for a, b in spots)
            path = (abs(cx_) < 5 and -100 < cy_ < -22) or (abs(cy_ + 60) < 5 and -52 < cx_ < 44)
            if path:
                aid = "ground-paving-ivory"
            elif d_t < 20:
                aid = "ground-roots" if (i + j) % 3 == 0 else "ground-leaf-litter"
            elif d_t < 54 or d_s < 22 or (abs(cx_) < 60 and -124 < cy_ < 0):
                aid = "ground-moss" if ((i * 73856093) ^ (j * 19349663)) % 6 else "ground-leaf-litter"
            else:
                continue
            add(f"tile{i}_{j}", aid, (cx_, cy_, 0.0), 90 * ((i * 3 + j * 5) % 4) if aid != "ground-paving-ivory" else 0)
    # dense forest: far giant trees (modules) and normal toy trees (external)
    far = [(-230, -150, 3), (230, -120, 4), (-250, 80, 4), (260, 100, 3), (-150, 260, 4), (160, 280, 3), (110, -260, 3), (-120, -250, 4), (300, 260, 4), (-300, 10, 3)]
    for k, (x, y, n) in enumerate(far):
        its, js = K.giant_tree_items(f"F{k}", x, y, GZ, n, yaw=40 * k, crown=("green", "gold", "blossom")[k % 3], seed=100 + k)
        byn = {i["name"]: i for i in its}
        for it in its:
            if it["pos"] is None:
                ln = byn[it["onLimb"]]
                m = Matrix.Translation(ln["pos"]) @ Matrix.Rotation(math.radians(ln["yaw"]), 4, "Z")
                it["pos"] = [round(v, 3) for v in (m @ Vector((K.LIMB_B_LEN, 0, K.LIMB_B_RISE + 0.8)))]
                del it["onLimb"]
            it["scenery"] = True
            items.append(it)
        joints.extend(js)
    allx = [(v[0], v[1]) for v in trees.values()] + [(f[0], f[1]) for f in far]
    r2 = random.Random(77)
    decks = [(i["pos"][0], i["pos"][1]) for i in items if i["id"].endswith("platform-deck-32")]
    for i in range(160):
        x, y = r2.uniform(-260, 260), r2.uniform(-170, 300)
        if min(math.hypot(x - a, y - b) for a, b in allx) < 48 or (abs(x) < 16 and -125 < y < -10) or (abs(y + 60) < 8 and -56 < x < 48):
            continue
        if min(math.hypot(x - a, y - b) for a, b in decks) < 42 or y < 60 and abs(x) < 60 + (y + 190) * 0.45:          # clearing in front of the settlement (hero view)
            continue
        ext.append({"name": f"oak{i}" if r2.random() < 0.4 else f"spruce{i}", "kind": "toy", "file": "env-toy-oak-a.glb" if r2.random() < 0.4 else "env-toy-spruce-a.glb",
                    "pos": [round(x, 2), round(y, 2), 0.0], "yaw": round(r2.uniform(0, 360), 1), "scale": round(r2.uniform(1.6, 2.6), 2), "external": True})
    for k, x in enumerate((-160, -80, 0, 80, 160)):
        ext.append({"name": f"cliff{k}", "kind": "mountains", "file": "ENV-602-cliff_wall.glb", "pos": [x, 330, 0.0], "yaw": 0, "scale": 5.0, "external": True})
    ext.append({"name": "waterfall", "kind": "mountains", "file": "ENV-608-waterfall.glb", "pos": [0, 320, 0.0], "yaw": 0, "scale": 4.0, "external": True})
    # batch 2 modules (compose proof): portal, landings with a stair, hanger with lanterns, door, gate, beds and free standing pieces
    ax, ay = trees["A"][:2]
    pc = Vector((ax, ay, GZ + 32)) + Vector((math.cos(math.radians(225)), math.sin(math.radians(225)), 0)) * (K.RING_OUT + 4)
    add("A.portal", "bridge-portal", tuple(pc), 225 - 90)
    J(rA[180], "out", "A.portal", "s")
    add("foot.landing", "stair-landing-end", (60, -30, GZ), 90, grounded=True)
    add("foot.stair", "stair-straight", (63, -30, GZ), -90)
    J("foot.landing", "in", "foot.stair", "bottom")
    add("top.landing", "stair-landing-end", (82, -30, GZ + 8), -90)
    J("foot.stair", "top", "top.landing", "in")
    add("A.hanger", "hanger", (ax, ay, GZ + 48), 300)
    J("A.t0", "mount-24", "A.hanger", "mount")
    for s in sock_list("hanger", "hang-seat"):
        w = world("A.hanger", s["name"])
        add("A.hl" + s["name"], "lantern-hanging", tuple(w), 0)
        J("A.hanger", s["name"], "A.hl" + s["name"], "hang")
    dx, dy = trees["D"][:2]
    add("D.door", "hollow-door", (dx, dy, GZ + 32), 300)
    J("D.t0", "mount-8", "D.door", "mount")
    add("gateP", "gate-arch", (0, -46, GZ), 0)
    add("bed1", "garden-bed", (-40, -44, GZ), 0)
    add("bed2", "garden-bed", (-24, -44, GZ), 0)
    J("bed1", "end-e", "bed2", "end-w")
    add("mound1", "mound", (90, 0, GZ), 0, grounded=True)
    for nm, aid, (x, y), yw in (("totem", "spirit-totem", (-56, -22), 20), ("shrine", "moon-shrine", (-72, -62), 0), ("ruin", "moon-ruin-arch", (-64, -96), 15),
                                ("fairy", "fairy-ring", (56, -96), 0), ("warden", "statue-warden", (-14, -72), 0)):
        add(nm, aid, (x, y, GZ), yw)
    return {"version": 1, "groundZ": GZ, "note": "Sample elf giant-tree settlement. items: kit modules (pos in studs, yaw in degrees about Z, applied as translate x Rz); joints: [itemA, socketA, itemB, socketB] that must coincide; external: pieces from other worktrees (skipped with a warning when the file is missing).",
            "items": items, "joints": joints, "external": ext}


# ------------------------------------------------------------------ rendering
def hut(sc, loc, yaw):
    """Scene-only stand-in for another team's house: walls, corner posts, lit windows, stepped green roof."""
    ivory, wood, green, green2, gold = "#EFE8D2", "#8D5E34", "#37901F", "#58B52A", "#E0AE22"
    parts = [((0, 0, 0.5), (19, 19, 1.0), wood), ((0, 0, 5.5), (17, 17, 9.0), ivory), ((0, 0, 10.2), (18, 18, 0.6), gold)]
    parts += [((sx * 8.5, sy * 8.5, 5.5), (1.4, 1.4, 9.2), wood) for sx in (-1, 1) for sy in (-1, 1)]
    parts += [((0, 0, 11.4 + 2.0 * k), (22 - 3.8 * k, 22 - 3.8 * k, 2.2), (green, green2)[k % 2]) for k in range(6)] + [((0, 0, 23.2), (0.8, 0.8, 2.4), gold)]
    glow = []
    for c, sn in ((1, 0), (0, 1), (-1, 0), (0, -1)):       # the same front on all four sides: door or two windows
        r4 = lambda x, y, z: (x * c - y * sn, x * sn + y * c, z)
        sz = lambda w, t, h: (w, t, h) if c else (t, w, h)
        for x in ((0,) if c == 1 else (-3.8, 3.8)):
            hgt, zc = (7.0, 4.5) if c == 1 else (4.2, 6.0)
            parts.append((r4(x, -8.6, zc), sz(4.0, 0.5, hgt + 0.9), wood))
            (parts if c == 1 else glow).append((r4(x, -8.75, zc), sz(3.0, 0.5, hgt), "#4F8F2E" if c == 1 else "#FFC94A"))
    m = Matrix.Translation(loc) @ Matrix.Rotation(math.radians(yaw), 4, "Z")
    for kind, group in (("body", parts), ("neon", glow)):
        part = G.Part()
        for (x, y, z), (w, t, h), col in group:
            G.box(part, x - w / 2, y - t / 2, z - h / 2, x + w / 2, y + t / 2, z + h / 2, col)
        o = G._mesh_object("scene-hut-" + kind, part, "scene-hut-" + kind, kind)
        o.data.materials.clear()
        o.data.materials.append(R._mat(kind))
        o.matrix_world = m


def placeholder_water(spec, loc, yaw):
    """Scene-only stand-in for the real Studio water of a module: a slab filling the spec water volume and, where the spec has one, the
    fall as a short ribbon. Never part of a module, never exported, never saved."""
    w = spec.get("water")
    if not w:
        return
    v, part = w["volume"], G.Part()
    cx, cy = v["centreStuds"]
    r = v["circumradiusStuds"] - 0.05
    K.column(part, cx, cy, v["floorZ"] + 0.05, v["surfaceZ"], r, r, 8, K.WATER, yaw=math.radians(v["yawDeg"]))
    f = w.get("fall")
    if f:
        (x0, y0, z0), (y1, z1), n = f["startStuds"], f["endStuds"][1:], 8
        for i in range(n):
            ts = (i / n, (i + 1) / n)
            ys = [y0 + (y1 - y0) * t for t in ts]
            zs = [z0 + (z1 - z0) * t ** 1.8 for t in ts]
            hw = f["halfWidthStartStuds"] + (f["halfWidthEndStuds"] - f["halfWidthStartStuds"]) * ts[1]
            part.solid([Vector((x0 - hw, ys[0], zs[0] - 0.3)), Vector((x0 + hw, ys[0], zs[0] - 0.3)), Vector((x0 + hw, ys[1], zs[1] - 0.3)), Vector((x0 - hw, ys[1], zs[1] - 0.3))],
                       [Vector((x0 - hw, ys[0], zs[0])), Vector((x0 + hw, ys[0], zs[0])), Vector((x0 + hw, ys[1], zs[1])), Vector((x0 - hw, ys[1], zs[1]))], K.WATER)
    o = G._mesh_object("scene-water", part, "scene-water", "water")
    o.data.materials.clear()
    o.data.materials.append(R._mat("water"))
    o.matrix_world = Matrix.Translation(loc) @ Matrix.Rotation(math.radians(yaw), 4, "Z")


def scene_mesh(name, part, kind="body", m=None):
    o = G._mesh_object("scene-" + name, part, "scene-" + name, kind)
    o.data.materials.clear()
    o.data.materials.append(R._mat(kind))
    if m is not None:
        o.matrix_world = m
    return o


def ground_proxy(lay):
    """Scene-only stepped ground of a tree city: one block per 8 stud cell, top at the requested ground (pads flat, 1 stud steps)."""
    t, part = lay["terrain"], G.Part()
    c, o, n = t["cellStuds"], t["originStuds"], t["count"]
    greens = ("#4E9A2E", "#5AAB36", "#468C2A")
    for j in range(n):
        for i in range(n):
            x, y = o + c * i, o + c * j
            flat = any(math.hypot(x - p["pos"][0], y - p["pos"][1]) <= p["radius"] + 3 for p in lay["pads"])
            g = C.ground_at(lay, x, y)
            z = g - 0.04 if flat else math.floor(g)
            G.box(part, x - c / 2, y - c / 2, z - 14, x + c / 2, y + c / 2, z, greens[(i * 7 + j * 13 + i * j) % 3])
    scene_mesh("ground", part)


def forest_proxy(lay):
    """Scene-only blocky stand-ins for the forest trees of the vegetation kit (not part of any module)."""
    part = G.Part()
    for f in lay["forest"]:
        (x, y, z), h = f["pos"], f["heightStuds"]
        G.box(part, x - 1.6, y - 1.6, z - 3, x + 1.6, y + 1.6, z + h * 0.5, "#7A4A28")
        if f["kind"] == "spruce":
            for k in range(5):
                w = 9.0 - 1.7 * k
                G.box(part, x - w, y - w, z + h * (0.2 + 0.16 * k), x + w, y + w, z + h * (0.33 + 0.16 * k), ("#2C7A2C", "#37902F")[k % 2])
        else:
            for dx, dy, dz, w, col in ((0, 0, 0.42, 8.5, "#4FA52C"), (4, 3, 0.55, 6.0, "#6AB835"), (-4, -2, 0.6, 5.5, "#58B52A"), (0, 0, 0.72, 5.5, "#74CC38")):
                G.box(part, x + dx - w, y + dy - w, z + h * dz, x + dx + w, y + dy + w, z + h * (dz + 0.26), col)
    scene_mesh("forest", part)


def build_scene(lay, dusk=False):
    sc = R.reset(SAMPLES)
    sc.view_settings.view_transform = R.TONE
    if dusk:
        R.world(sc, (0.16, 0.22, 0.45), 1.5)
        R.sun(sc, 1.0, (math.radians(60), 0, math.radians(-30)), (0.6, 0.7, 1.0))
        R.sun(sc, 0.5, (math.radians(78), 0, math.radians(14)), (0.6, 0.7, 1.0), shadow=False)
    else:
        R.world(sc, (0.50, 0.74, 1.0), 1.15)
        R.sun(sc, 5.0, (math.radians(42), 0, math.radians(-32)), (1.0, 0.93, 0.78))
        R.sun(sc, 1.3, (math.radians(78), 0, math.radians(14)), (1.0, 0.96, 0.9), shadow=False)      # soft fill below the canopy
    if "terrain" in lay:
        ground_proxy(lay)
        forest_proxy(lay)
        R.floor(sc, 3000, (0.07, 0.24, 0.04), min(map(min, lay["terrain"]["plannedZ"])) - 6)
    else:
        R.floor(sc, 3000, (0.07, 0.24, 0.04), -0.05)
    for h in lay.get("huts", []):
        hut(sc, h["pos"], h["yaw"])
    sp = specs()
    for it in lay["items"]:
        if it["id"] == "scene-placeholder-hut":
            hut(sc, it["pos"], it["yaw"])
            continue
        R.instance(sc, it["id"], it["pos"], it["yaw"])
        placeholder_water(sp[it["id"]], it["pos"], it["yaw"])
        if dusk:
            for l in sp[it["id"]].get("lights", []):
                w = Matrix.Translation(it["pos"]) @ Matrix.Rotation(math.radians(it["yaw"]), 4, "Z") @ Vector(l["position"])
                R.point_light(sc, w, l["color"], 12000 * l["brightness"] * (l["rangeStuds"] / 30) ** 2)
    missing = {}
    for e in lay["external"]:
        base = MOUNT if e["kind"] == "mountains" else TOY
        f = Path(base) / e["file"] if base else None
        if f is None or not f.exists():
            missing[(e["kind"], e["file"])] = missing.get((e["kind"], e["file"]), 0) + 1
            continue
        R.instance_external(sc, e["file"], f, e["pos"], e["yaw"], e["scale"])
    for (kind, name), n in missing.items():
        print(f"WARNING external piece missing, {n} x {name} skipped: give the folder with --{kind} or ELFLAND_{kind.upper()}")
    return sc


def city_views(lay, which):
    """Cameras of a tree city: top from zone and bounds, oblique from the bounds, two views at player height (5 studs above ground or deck)."""
    lo, hi = lay["bounds"]["min"], lay["bounds"]["max"]
    cx, cy, half = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, max(hi[0] - lo[0], hi[1] - lo[1]) / 2
    lv = lay["levels"]
    eye = lay["playerViews"]
    for v in which:
        sc = build_scene(lay, v == "dusk")
        cut = v in ("top", "plan")
        if v == "plan":                                       # canopy hidden, so the platforms can be read
            for o in list(sc.objects):
                if not o.hide_render and any(k in o.name for k in ("crown", "limb-b", "tree-fork")):
                    o.hide_render = True
        if cut:
            R.camera(sc, (0, 0, hi[2] + 400), (0, 0, 0), ortho=1.06 * max(lay["zone"]["w"], lay["zone"]["d"], hi[0] * 2, hi[1] * 2, -lo[0] * 2, -lo[1] * 2))
            sc.camera.rotation_euler = (0, 0, 0)
        elif v == "oblique":
            R.camera(sc, (cx + 0.55 * half, cy - 2.5 * half, lv[-1] + 1.15 * half), (cx, cy, lv[-1] - 10), lens=34)
        else:
            e = eye["ground" if v == "dusk" else v]
            R.camera(sc, e["eye"], e["target"], lens=22)
        w, h = (1400, 1400) if cut else (1600, 900)
        R.render(sc, OUT / f"city-{lay['city']}-{v}.png", w, h)
        print("view", lay["city"], v)


def views(lay, which):
    if "city" in lay:
        return city_views(lay, which)
    cams = {"hero": ((-12, -240, 76), (0, 40, 52), 27), "ground": ((-1, -89, 8), (-1, 0, 31), 21), "top": ((0, 60, 560), (0, 60, 0), 30), "dusk": ((-1, -89, 8), (-1, 0, 31), 21)}
    for v in which:
        sc = build_scene(lay, v == "dusk")
        loc, tgt, lens = cams[v]
        R.camera(sc, loc, tgt, lens=lens)
        if v == "top":
            sc.camera.rotation_euler = (0, 0, 0)
        R.render(sc, OUT / f"szene-{v}.png", 1600, 900)
        print("view", v)


def compare():
    sheet = R.SHEET
    for v, ref, nm in (("hero", sheet, "hero"), ("ground", sheet, "spielersicht"), ("dusk", sheet, "daemmerung")):
        r = OUT / f"szene-{v}.png"
        if r.exists():
            R.side_by_side(ref, r, OUT / f"vergleich-{nm}.png")
    t = R.HOME / "Documents" / "EldoriaBackup" / "map-target-images" / "map-target-38.webp"
    if t.exists() and (OUT / "szene-ground.png").exists():
        R.side_by_side(t, OUT / "szene-ground.png", OUT / "vergleich-kartenlook.png", title_l="Ziel-Kartenlook (map-target-38)")


if __name__ == "__main__":
    if "--write-layout" in argv:
        lay = build_layout()
        LAYOUT.write_text(json.dumps(lay, indent=1) + "\n", encoding="utf-8")
        print("layout written:", len(lay["items"]), "items,", len(lay["joints"]), "joints,", len(lay["external"]), "external")
    if "--render" in argv or "--compare" in argv:
        OUT.mkdir(parents=True, exist_ok=True)
        lay = json.loads(SOURCE.read_text(encoding="utf-8"))
        if "--render" in argv:
            views(lay, arg("--render").split(","))
        if "--compare" in argv:
            compare()
