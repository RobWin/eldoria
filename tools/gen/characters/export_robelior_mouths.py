"""Mouths of the speaking Robelior heads (human, elf, dwarf, orc): one small GLB + JSON per race, checks and pictures.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_robelior_mouths.py -- --race human|elf|dwarf|orc [--out DIR] [--pack] [--render DIR] [--views front,34] [--res N] [--samples N]

The kits hold eyes, brows and mouth of a face in one mesh (face__<face>__Head__fixed). To speak, that mesh is replaced by two:
  features__<face>__Head__fixed            everything but the mouth
  mouth__<face>__Head__fixed               the mouth of the face at rest
and while speaking the rest mouth gives way to exactly one of the shapes shared by all faces of the race (robelior_head.TALK):
  mouth__<race>_m_talk_<shape>__Head__fixed
features + rest mouth are compared with the mesh of the kit, so the resting face looks as before. JSON offsets are those of the kit
manifests: mesh centre relative to the Head part centre, Roblox axes, studs. Nothing is uploaded here.
The elf, dwarf and orc wear ready-made figures whose head is merged into Head, Head__2, ... (export_robelior_race_figure.py). --pack writes
robelior_mouthpack_<race>.glb/.json for them: the merged piece that holds the mouth, without it (figure__Head__N), the mouth cut out of it
(figure__mouth) and the talk mouths. For the human and for a race kit (export_robelior_race_kit.py) the pack is the file above;
--tag vN-YYYYMMDD names it robelior_mouths_<race>-<tag> for the upload and never overwrites. export_mouth_manifest.py turns the JSONs into
src/server/MouthManifest.luau.
One race per Blender process: importing a draft changes shared module globals.
"""
import argparse
import importlib
import json
import sys
from pathlib import Path

import bpy
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_hero as eh  # noqa: E402
import export_robelior_kit as K  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_head as HD  # noqa: E402
import robelior_human as R  # noqa: E402

ANGLES = {"front": 0, "34": -28, "side": 90}
HUMAN_LOOK = {"face": "human_m_smirk", "ears": "standard", "hairstyle": "human_m_tousled"}


# ---------------------------------------------------------------- races: base rig, race rig, kit with the faces alone, head form, own talk mouths
def human():
    base, rig = R.base_rig(), R.Rig(R.fit_scales("human"))
    kit, f = R.Kit(), R.Frame(base, rig)
    for o in R.FACES:
        R.face(kit, f, o)
    return base, rig, kit, R.head_form(f), None


def elf():
    E = importlib.import_module("robelior_elf")
    base, rig, kit = R.base_rig(), R.Rig(E.elf_scales()), R.Kit()
    E.set_head_fit(base, rig)
    for o in E.FACES:
        E.elf_face(kit, o)
    return base, rig, kit, E.HEAD, None


def dwarf():
    D = importlib.import_module("robelior_dwarf")
    D.setup()
    base, rig, kit = R.base_rig(), D.drop_head(R.Rig(D.dwarf_scales()), D.HEAD_DROP), R.Kit()
    D.CTX["base"], D.CTX["rig"] = base, rig
    f = R.Frame(base)
    for o in D.FACES:
        D.face(kit, f, o)
    return base, rig, kit, D.head_form(f), D.talk_mouths


def orc():
    O = importlib.import_module("robelior_orc")
    base, rig, kit = R.base_rig(), R.Rig(dict(O.ORC_SCALES)), R.Kit()
    if O.HEAD_DROP:
        for d in (rig.pivot, rig.centre):
            d["Head"] = d["Head"].copy()
            d["Head"].z -= O.HEAD_DROP
    O.CTX.update(base=base, rig=rig)
    f = R.Frame(base)
    for o in O.FACES:
        O.orc_face(kit, f, o)
    return base, rig, kit, O.head_form(f), None


RACES = {"human": human, "elf": elf, "dwarf": dwarf, "orc": orc}


def sorted_rows(*meshes):
    v = np.round(np.vstack([np.hstack([m["v"], m["c"]]) for m in meshes]), 5)
    return v[np.lexsort(v.T[::-1])]


def build(race):
    """(rig, new meshes) of a race."""
    base, rig, kit, hd, talk = RACES[race]()
    parts = R.Kit()
    faces = [key for key in kit.rows if key[3] == "fixed"]
    for key in faces:
        rest, mouth = HD.split_mouth(kit.rows[key])
        assert rest and mouth, (key, "face without features or mouth")
        # own copies: baking moves the components
        for slot, comps in (("features", rest), ("mouth", mouth)):
            parts.put(slot, key[1], "Head", "fixed", [copy_of(c) for c in comps])
    for name, comps in (talk or HD.talk)(hd).items():
        parts.put("mouth", f"{race}_m_talk_{name}", "Head", "fixed", comps)
    whole, new = K.bake_kit(kit, base, rig), K.bake_kit(parts, base, rig)
    for key in faces:
        old = whole[f"face__{key[1]}__Head__fixed"]
        a, b = sorted_rows(old), sorted_rows(new[f"features__{key[1]}__Head__fixed"], new[f"mouth__{key[1]}__Head__fixed"])
        assert a.shape == b.shape and np.abs(a[:, :3] - b[:, :3]).max() < 1e-4, (key[1], "features + mouth differ from the kit face")
        print(f"SPLIT {key[1]}: {len(old['f'])} triangles, same points, largest colour difference {np.abs(a[:, 3:] - b[:, 3:]).max():.3f}")
    return rig, new


def copy_of(c):
    q = type(c).__new__(type(c))
    q.__dict__.update(c.__dict__)
    q.v, q.c = c.v.copy(), c.c.copy()
    return q


def write(race, rig, meshes, out, tag=None):
    out.mkdir(parents=True, exist_ok=True)
    stem = f"robelior_mouths_{race}{'-' + tag if tag else ''}"
    glb, js = out / f"{stem}.glb", out / f"{stem}.json"
    assert not tag or not (glb.exists() or js.exists()), f"{glb} exists already; an upload copy is never overwritten"
    objs = {n: K.export_object(n, m) for n, m in meshes.items()}
    eh.write_glb(glb, list(objs.values()))
    size, worst, tris = eh.check_glb(glb, {n: len(m["f"]) for n, m in meshes.items()})
    for o in objs.values():
        bpy.data.meshes.remove(o.data)
    rows = {n: K.part_info(rig, m, n) for n, m in sorted(meshes.items())}
    js.write_text(json.dumps({"race": race, "glb": glb.name, "talk": list(HD.TALK), "meshes": rows}, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(f"MOUTHS {race}: {len(rows)} meshes, {size} bytes, largest {tris} triangles ({worst})")


# ---------------------------------------------------------------- pack for a ready-made figure
def figure_pack(race, mouths, out):
    XR = importlib.import_module("export_robelior_race_figure")
    F = XR.F
    q = XR.RACES[race]()
    face = q["look"]["face"]
    ref = lambda _slot, option: (K.T.rgb(q["hairs"][option][2]),) * 2  # noqa: E731
    # merged and chunked exactly as in the uploaded figure
    meshes = XR.bake_colours(XR.pick(q["meshes"], q["look"], q["worn"]), q["skin"], ref)
    floor = float(min(m["v"][:, 2].min() for m in meshes.values()))
    chunks = {n: m for n, m in F.merge({n: dict(m, v=m["v"] - np.array([0, 0, floor])) for n, m in meshes.items()}, None).items() if m["part"] == "Head"}
    mouth = mouths[f"mouth__{face}__Head__fixed"]
    spot = {tuple(p) for p in np.round(mouth["v"] - np.array([0, 0, floor]), 4) + 0.0}
    pieces, cut = {}, None
    for name, m in chunks.items():
        known = np.array([tuple(p) in spot for p in np.round(m["v"], 4) + 0.0])
        hit = known[m["f"]].all(1)
        if hit.any():
            assert cut is None, (race, "the mouth lies in two merged pieces", cut, name)
            assert hit.sum() == len(mouth["f"]), (race, name, int(hit.sum()), "triangles found, the mouth has", len(mouth["f"]))
            cut = name
            pieces[f"figure__{name}"], pieces["figure__mouth"] = sub(m, ~hit), sub(m, hit)
    assert cut, (race, "no mouth in the figure")
    table = F.table_of(chunks, q["rig"], floor)
    for shape in HD.TALK:
        m = mouths[f"mouth__{race}_m_talk_{shape}__Head__fixed"]
        pieces[f"mouth__{race}_m_talk_{shape}__Head__fixed"] = dict(part="Head", v=m["v"] - np.array([0, 0, floor]), c=m["c"], f=m["f"], loops=np.asarray(m["loops"]))
    out.mkdir(parents=True, exist_ok=True)
    glb = out / f"robelior_mouthpack_{race}.glb"
    objs = {n: F.make_object(n, m) for n, m in pieces.items()}
    eh.write_glb(glb, list(objs.values()))
    size, worst, tris = eh.check_glb(glb, {n: len(m["f"]) for n, m in pieces.items()})
    rows = {n: {"offset": r["offsetFromPartCentreStuds"], "size": r["sizeStuds"], "triangles": r["triangles"]} for n, r in F.table_of(pieces, q["rig"], floor).items()}
    # original: the whole merged piece as built now; export_mouth_manifest.py compares it with the manifest of the uploaded figure
    doc = {"race": race, "glb": glb.name, "talk": list(HD.TALK), "cut": cut,
           "original": {"offset": table[cut]["offsetFromPartCentreStuds"], "size": table[cut]["sizeStuds"]}, "meshes": rows}
    glb.with_suffix(".json").write_text(json.dumps(doc, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(f"PACK {race}: mouth cut out of {cut}, {len(rows)} meshes, {size} bytes, largest {tris} triangles ({worst})")


def sub(m, keep):
    idx, inv = np.unique(m["f"][keep], return_inverse=True)
    return dict(part=m["part"], v=m["v"][idx], c=m["c"][idx], f=inv.reshape(-1, 3), loops=np.asarray(m["loops"]).reshape(-1, 3, 3)[keep].reshape(-1, 3))


# ---------------------------------------------------------------- pictures: the default look with every mouth
def render(race, mouths, out, views, res, samples, beard=None, shapes_wanted=None):
    if race == "human":
        base, rig = R.base_rig(), R.Rig(R.fit_scales("human"))
        f = R.Frame(base, rig)
        meshes = {**K.bake_kit(R.build_base(f), base, rig), **K.bake_kit(R.build_knight(f), base, rig)}
        clothes = {m["key"][1] for m in meshes.values() if m["key"][0] not in ("body", "face", "ears", "hairstyle", "beard", "headgear")}
        q = dict(rig=rig, meshes=meshes, look=HUMAN_LOOK, worn=clothes, skin=R.FIT["skin"]["neutralTint"], hairs=R.HAIRS)
    else:
        q = importlib.import_module("export_robelior_race_figure").RACES[race]()
    XR = importlib.import_module("export_robelior_race_figure")
    if beard:
        q["look"] = {**q["look"], "beard": beard}
    face = q["look"]["face"]
    chosen = XR.pick(q["meshes"], q["look"], q["worn"])
    del chosen[f"face__{face}__Head__fixed"]
    chosen[f"features__{face}__Head__fixed"] = mouths[f"features__{face}__Head__fixed"]
    shapes = {"rest": f"mouth__{face}__Head__fixed", **{s: f"mouth__{race}_m_talk_{s}__Head__fixed" for s in HD.TALK}}
    chosen.update({n: mouths[n] for n in shapes.values()})
    # beards of the human and the orc hold their own colour, everything else is a ratio to the colour of the style
    ref = lambda _slot, option: (K.T.rgb(q["hairs"][option][2]) if option in q["hairs"] else np.ones(3),) * 2  # noqa: E731
    chosen = XR.bake_colours(chosen, q["skin"], ref)
    out.mkdir(parents=True, exist_ok=True)
    mat = lb.material()
    cam, tt = lb.stage(1, samples)
    F = K.dress(q["rig"], chosen, list(chosen), None, None, mat)
    lb.pose_worn(F, dict(K.BASE_POSE))
    for shape, name in shapes.items():
        if shapes_wanted and shape not in shapes_wanted:
            continue
        for n in shapes.values():
            F["objs"][n].hide_render = n != name
        for view in views:
            K.shot_figure(F, cam, tt, out / f"{race}{'-' + beard if beard else ''}-{shape}-{view}.png", ANGLES[view], 3, res, q["rig"], True)


def main():
    ap = argparse.ArgumentParser(prog="export_robelior_mouths.py")
    ap.add_argument("--race", choices=sorted(RACES), required=True)
    ap.add_argument("--out", default=str(eh.REPO / "assets/export/robelior-mouths"))
    ap.add_argument("--tag", help="version of an upload copy, for example v1-20261229")
    ap.add_argument("--render")
    ap.add_argument("--pack", action="store_true", help="also the pack for the ready-made figure (elf, dwarf, orc)")
    ap.add_argument("--views", default="front,34,side")
    ap.add_argument("--beard", help="beard option for --render instead of the default look")
    ap.add_argument("--shapes", help="only these shapes for --render, comma separated")
    ap.add_argument("--res", type=int, default=640)
    ap.add_argument("--samples", type=int, default=32)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rig, meshes = build(a.race)
    write(a.race, rig, meshes, Path(a.out).resolve(), a.tag)
    if a.pack and a.race != "human":
        figure_pack(a.race, meshes, Path(a.out).resolve())
    if a.render:
        render(a.race, meshes, Path(a.render).resolve(), a.views.split(","), a.res, a.samples, a.beard, a.shapes and a.shapes.split(","))


if __name__ == "__main__":
    main()
