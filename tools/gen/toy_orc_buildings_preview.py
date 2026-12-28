"""Renders of the toy orc building kit (reads assets/source/*.blend; writes images only). Same conventions as toy_orc_landscape_preview.py.

  B="blender --background --factory-startup --python-exit-code 1 --python tools/gen/toy_orc_buildings_preview.py --"
  $B --views [--only id,id] [--res 520]        front, side, rear, three-quarter (doors closed) -> assets/previews/<id>/ (git-ignored)
  $B --contact NAME --only id,id               the four views as one sheet -> <out>/buildings-NAME.png
  $B --inside [--only id,id]                   houses without roof (from above) and cut open at the front, doors open -> <out>/buildings-inside.png
  $B --open                                    furniture closed and open -> <out>/buildings-furniture-open.png
  $B --oldnew                                  old model | new model -> <out>/buildings-old-new-*.png
  $B --village [--shots over,street,gate]      composed village with the landscape kit -> <out>/buildings-village-*.png
  $B --compare FILE:x0,y0,x1,y1 --only id      private sheet crop | render, only below --out
  Common: --out DIR (default <home>/Documents/EldoriaBackup/toyorc, never inside the repository), --samples N
"""
from __future__ import annotations

import atexit
import math
import shutil
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_buildings_layout as LAY  # noqa: E402
import toy_orc_landscape_preview as PV  # noqa: E402

V, T = Vector, Matrix.Translation
REPO, P = LAY.REPO, LAY.PREFIX
GND = (0.40, 0.42, 0.40)
TMP = Path(tempfile.mkdtemp(prefix="toyorc-"))                              # Blender empties its own temp folder on every reset
atexit.register(shutil.rmtree, TMP, True)


def Rz(d):
    return Matrix.Rotation(math.radians(d), 4, "Z")


def short(aid):
    return aid[len(P):]


def house(aid):
    return next((h for h in LAY.houses().values() if h["id"] == aid), None)


def place(sc, lib, aid, m, angle=0.0, skip=()):
    """House with its leaves turned by `angle` (share of the open angle); skip: part names left out."""
    rows = [r for r in lib[short(aid)] if not any(f"MOD {s}" in r[0].name for s in skip)]
    obs = PV.put(sc, rows, m)
    h = house(aid)
    if h:
        for op, lf, p, _w, _ht, side in LAY.leaves_of(h):
            obs += PV.put(sc, lib[short(lf["asset"])], m @ T(p) @ Rz(-side * op["openAngle"] * angle))
    return obs


def lib_for(ids):
    keys = {short(i) for i in ids}
    for i in ids:
        h = house(i)
        if h:
            keys |= {short(lf["asset"]) for _o, lf, *_ in LAY.leaves_of(h)}
    return PV.load(sorted(keys))


def job_views(ids, res, samples):
    for aid in ids:
        sc = PV.reset(samples)
        obs = place(sc, lib_for([aid]), aid, Matrix.Identity(4))
        PV.sky(sc)
        pts = PV.corners(obs)
        PV.ground(sc, 400, GND)
        for v, (az, el) in PV.VIEWS.items():
            PV.camera(sc, pts, az, el, (res, res))
            PV.shoot(sc, REPO / "assets/previews" / aid / f"{v}.png")


def job_contact(ids, out, name, cell):
    PV.reset(1)
    PV.grid([(REPO / "assets/previews" / i / f"{v}.png", f"{short(i)}: {v}") for i in ids for v in PV.VIEWS], 4, out / f"buildings-{name}.png", cell, cap=22)


def shot(sc, name):
    f = TMP / f"{name}.png"
    PV.shoot(sc, f)
    return f


def lamp(sc, h):
    for b in h["boxes"]:
        if b.name == "hearth":
            d = bpy.data.lights.new("fire", "POINT")
            d.energy, d.color, d.shadow_soft_size = 2500, (1.0, 0.62, 0.28), 0.8
            o = bpy.data.objects.new("fire", d)
            o.location = (b.c[0], b.c[1], 3.2)
            sc.collection.objects.link(o)


def job_inside(ids, out, res, samples):
    cells = []
    for aid in ids:
        h = house(aid)
        need = [aid] + [P + f"furn-{k}" for k in ("chest", "cupboard", "drawers") if (REPO / "assets/source" / f"{P}furn-{k}.blend").exists()]
        for mode in ("roofless", "cutaway", "from the door"):
            sc = PV.reset(samples)                                                  # frees every mesh: load afterwards
            lib = lib_for(need)
            cut = ("roof", "porch", "bone", "cloth") if mode == "roofless" else ()
            obs = place(sc, lib, aid, Matrix.Identity(4), 1.0, cut)
            for i, (nm, p, yaw) in enumerate(LAY.spots(h)):                       # searchable pieces on the loot spots
                k = ("furn-chest", "furn-cupboard", "furn-drawers")[i % 3]
                if k in lib:
                    PV.put(sc, lib[k], T(p) @ Rz(yaw))
            PV.sky(sc, amb=1.3 if mode == "roofless" else 1.6)
            PV.ground(sc, 400, GND)
            lamp(sc, h)
            x0, x1, y0, y1 = h["walls"]
            if mode == "roofless":
                PV.camera(sc, [V((x, y, z)) for x in (x0 - 1, x1 + 1) for y in (y0 - 5, y1 + 1) for z in (0, 9)], -22, 56, (res, res))
            elif mode == "cutaway":
                PV.camera(sc, [V((x, y, z)) for x in (x0, x1) for y in (0, y1) for z in (0, h["roofs"][0].ridge()[1])], 0, 7, (res, res), lens=40)
                sc.camera.data.clip_start = max(1.0, (sc.camera.location - V((0, y0 + 2.2, 0))).dot(V((0, -1, 0))))
            else:
                d = LAY.b3(h["c"]["doorPoint"])
                PV.look(sc, (d[0], d[1] + 2, 5.6), (d[0] + (2.5 if h["key"] == "long-hut" else 0), y1, 5.0), (res, res), lens=20)
            cells.append((shot(sc, f"in-{h['key']}-{mode[:4]}"), f"{h['key']}: {mode}"))
            del obs
    PV.grid(cells, 3, out / "buildings-inside.png", res)


def job_open(out, res, samples):
    ps = LAY.pieces()
    cells = []
    for share in (0.0, 1.0):
        for k, p in ps.items():
            sc = PV.reset(samples)
            lib = PV.load([f"furn-{k}"])
            hg = {lf["name"]: lf for lf in p["leaves"]}
            obs = []
            for me, loc in lib[f"furn-{k}"]:
                lf = hg.get(me.name.split("MOD ")[-1].split(".")[0])
                m = loc
                if lf and "slide" in lf:
                    m = T((0, -lf["slide"] * share, 0)) @ loc
                elif lf and lf["axis"] == "y":
                    m = loc @ Rz(lf["sign"] * p["openAngle"] * share)
                elif lf:
                    m = loc @ Matrix.Rotation(math.radians(-p["openAngle"] * share), 4, "X")
                obs += PV.put(sc, [(me, Matrix.Identity(4))], m)
            PV.sky(sc)
            PV.ground(sc, 60, GND)
            w, ht, d = p["size"]
            PV.camera(sc, [V((x, y, z)) for x in (-w * 0.75, w * 0.75) for y in (-d, d / 2) for z in (0, ht * 1.9)], -26, 24, (res, res))
            cells.append((shot(sc, f"furn-{k}-{share}"), f"{k} {'open' if share else 'closed'}"))
    PV.grid(cells, len(ps), out / "buildings-furniture-open.png", res)


def render_old(aid, res, samples, az, el):
    """The old .blend as it is (own textures), scaled view like the new one."""
    f = REPO / "assets/source" / f"{aid}.blend"
    bpy.ops.wm.open_mainfile(filepath=str(f))
    sc = bpy.context.scene
    for o in list(sc.objects):
        if o.type in ("LIGHT", "CAMERA"):
            bpy.data.objects.remove(o)
    sc.render.engine, sc.cycles.device, sc.cycles.samples, sc.cycles.use_denoising = "CYCLES", "CPU", samples, True
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    obs = [o for o in sc.objects if o.type == "MESH" and not o.hide_render]
    PV.sky(sc)
    pts = PV.corners(obs)
    PV.ground(sc, 400, GND)
    PV.camera(sc, pts, az, el, (res, res))
    return shot(sc, "old-" + aid)


def job_oldnew(ids, out, res, samples):
    cells = []
    for old, new, _n in LAY.mapping():
        if new not in ids:
            continue
        a = render_old(old, res, samples, -36, 24)
        sc = PV.reset(samples)
        obs = PV.put(sc, PV.load([short(new)])[short(new)], Matrix.Identity(4))
        PV.sky(sc)
        pts = PV.corners(obs)
        PV.ground(sc, 400, GND)
        PV.camera(sc, pts, -36, 24, (res, res))
        cells += [(a, "old " + old[4:]), (shot(sc, "new-" + new), "new " + short(new))]
    for i in range(0, len(cells), 24):
        PV.grid(cells[i:i + 24], 6, out / f"buildings-old-new-{i // 24 + 1}.png", res, cap=20)


VILLAGE = [  # id, x, y, yaw, open share of the leaves
    ("house-palisade-gate", 0, -86, 0, 1), ("house-chief-hall", 0, 44, 0, 1), ("house-long-hut", -50, 2, 90, 0), ("house-loot-hut", 46, 22, -90, 0), ("house-hut-ribs", 40, -20, -90, 1), ("house-hut-steep", -36, -46, 60, 0),
    ("house-hut-scrap", 36, -56, -60, 0), ("house-watchtower", -28, -72, 0, 0), ("campfire", 14, -12, 0, 0), ("clan-banner", -14, 22, 0, 0), ("clan-banner", 14, 22, 0, 0), ("war-drum", 12, 8, 0, 0), ("market-stall", -20, -18, 60, 0),
    ("weapon-rack", 18, -36, -40, 0), ("fire-basket", -9, -72, 0, 0), ("fire-basket", 9, -72, 0, 0), ("crate-stack", 30, 6, 10, 0), ("barrel", 24, 2, 0, 0), ("totem", -24, 26, 0, 0), ("cauldron", -12, -30, 0, 0), ("tree-dead-a", -66, 40, 0, 0),
    ("tree-dead-b", 62, 48, 90, 0), ("rock-spikes", 66, -30, 0, 0), ("skull-post", -11, -46, 0, 0), ("skull-post", 13, -50, 0, 0), ("tent-small", -30, 40, 30, 0), ("log-fallen", 58, 4, 60, 0), ("anvil", 22, -10, -90, 0)]


def job_village(out, shots, samples, width):
    rows = [(P + k, x, y, yaw, s) for k, x, y, yaw, s in VILLAGE] + [(P + "palisade-straight", sg * (24.6 + 16 * i), -84.5, 0, 0) for sg in (-1, 1) for i in range(4)]
    rows += [(P + "ground-path", 0, -72 + 16 * i, 0, 0) for i in range(6)]
    sc = PV.reset(samples)
    lib = lib_for(sorted({r[0] for r in rows}))
    n = 0
    for aid, x, y, yaw, s in rows:
        obs = place(sc, lib, aid, T((x, y, 0)) @ Rz(yaw), s)
        n += sum(len(o.data.polygons) for o in obs)
    print("VILLAGE", len(rows), "models", n, "triangles")
    PV.sky(sc, top=(0.30, 0.42, 0.66), low=(0.90, 0.72, 0.55), amb=0.9, sun=3.9, rot=(52, 0, -38), warm=(1.0, 0.90, 0.75))
    PV.ground(sc, 600, (0.40, 0.36, 0.335))
    cams = {"over": ((-78, -176, 104), (0, -16, 4), 34), "street": ((1, -66, 7), (-3, 30, 13), 24), "gate": ((-14, -134, 9), (2, -60, 12), 30), "square": ((26, -40, 15), (-18, 34, 9), 24)}
    for s in shots:
        e, t, lens = cams[s]
        PV.look(sc, e, t, (width, round(width * 9 / 16)), lens)
        PV.shoot(sc, out / f"buildings-village-{s}.png")


def job_compare(items, ids, out, res, samples):
    for aid, it in zip(ids, items):
        path, _, box = it.rpartition(":")
        x0, y0, x1, y1 = (int(v) for v in box.split(","))
        im = PV.read(path)[y0:y1, x0:x1]
        t = bpy.data.images.new("t", im.shape[1], im.shape[0])
        t.pixels = np.concatenate([im[::-1], np.ones((*im.shape[:2], 1), dtype=np.float32)], axis=2).astype(np.float32).ravel().tolist()
        w = round(im.shape[1] * res / im.shape[0])
        t.scale(w, res)
        left = np.array(t.pixels[:], dtype=np.float32).reshape(res, w, 4)[::-1][..., :3].copy()
        sc = PV.reset(samples)
        obs = place(sc, lib_for([aid]), aid, Matrix.Identity(4))
        PV.sky(sc)
        pts = PV.corners(obs)
        PV.ground(sc, 400, (0.33, 0.42, 0.22))
        cells = [left]
        for az, el in ((-14, 7), (-40, 20)):
            PV.camera(sc, pts, az, el, (res, res))
            cells.append(PV.read(shot(sc, "cmp")))
        PV.save(np.concatenate(cells, axis=1), out / f"buildings-compare-{short(aid)}.png")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def opt(n, d):
        return argv[argv.index(n) + 1] if n in argv else d
    out = Path(opt("--out", str(Path.home() / "Documents" / "EldoriaBackup" / "toyorc")))
    if REPO in out.resolve().parents:
        raise SystemExit("--out must be outside the repository")
    out.mkdir(parents=True, exist_ok=True)
    ids = [i if i.startswith(P) else P + i for i in opt("--only", ",".join(LAY.ids())).split(",")]
    houses = [i for i in ids if house(i) and house(i)["kind"] == "house"]
    n, res = int(opt("--samples", "20")), int(opt("--res", "520"))
    if "--views" in argv:
        job_views(ids, res, n)
    if "--contact" in argv:
        job_contact(ids, out, opt("--contact", "sheet"), int(opt("--cell", "400")))
    if "--inside" in argv:
        job_inside(houses, out, res, n)
    if "--open" in argv:
        job_open(out, int(opt("--res", "380")), n)
    if "--compare" in argv:
        job_compare([a for a in argv[argv.index("--compare") + 1:] if ":" in a and "," in a], ids, out, res, n)
    if "--village" in argv:
        job_village(out, opt("--shots", "over,street,gate,square").split(","), n, int(opt("--width", "1600")))
    if "--oldnew" in argv:
        job_oldnew(ids, out, int(opt("--res", "340")), n)


if __name__ == "__main__":
    main()
