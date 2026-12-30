"""Leather armour of the modular Robelior human man: rigid GLB and manifest fragment, like the knight of export_robelior_kit.py.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \\
    --python tools/gen/characters/export_robelior_leather.py -- [--out DIR] [--manifests DIR] [--upload DIR] [--qa] [--save-blend]

Writes kit_robelior_human_m_leather.glb to --out (default assets/export/robelior-kit, ignored by git) and KitManifestRobeliorHumanMLeather.luau to
--manifests (default src/server); FigureLibrary merges that fragment as outfit option "leather" once the asset is loaded. --upload also writes
the GLB under its dated name (EXPORT_TAG) and never overwrites. Geometry: robelior_leather.py. The cape is in the GLB as two rigid pieces, the
fallback of the skinned one: export_robelior_cloak.py --figure human_m_leather, which also renders the whole figure.
--qa: closed meshes, body inside the clothes, layers that must not cut each other, and how far the armour comes through the cape.
--save-blend writes assets/source/robelior-human-m-leather.blend.
"""
import argparse
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import export_hero as eh  # noqa: E402
import export_robelior_kit as K  # noqa: E402
import lowpoly_build as lb  # noqa: E402
import robelior_human as R  # noqa: E402
import robelior_leather as L  # noqa: E402
from export_bandit_kit import lua  # noqa: E402
from lowpoly_body import RIG  # noqa: E402

RACE, MANIFEST = "robelior_human_m_leather", "KitManifestRobeliorHumanMLeather"
EXPORT_TAG = "v1-20261230"           # suffix of the upload copy (new geometry = new tag)
CAPE_CLOTH_ASSET_ID = 90022314686970              # skinned cape (export_robelior_cloak.py --figure human_m_leather); 0 = not uploaded, the rigid pair is worn
MAX_SET = 30000                      # triangles of the whole outfit
DESC = {"outfit": "brown leather cuirass with crossed chest straps, skirt and thigh flaps over a dark undershirt", "legs": "dark trousers",
        "belt": "wide leather belt with an oval gold buckle", "bracers": "leather bracers with tan bands",
        "footwear": "brown leather boots with lighter toe caps", "cape": "plain brown cape"}
APART = ((("outfit",), ("belt", "legs", "footwear")), (("belt",), ("legs", "bracers")), (("footwear",), ("legs",)))      # layers that must not cut each other
CAPE_GAP = .02                       # studs between the cloth of the cape and the armour at rest


def qa(rig, meshes, report):
    clothes = sorted(n for n, m in meshes.items() if m["key"][0] != "body")
    skin, mat = K.tone_rgb("human_light")["skin"], lb.material()
    problems = K.qa(rig, meshes, skin, None, mat, report)
    figure = K.dress(rig, meshes, sorted(meshes), skin, None, mat)
    for n in clothes:
        bm = bmesh.new()
        bm.from_mesh(figure["objs"][n].data)
        if any(not e.is_manifold for e in bm.edges):
            problems.append(f"{n} is not closed")
        bm.free()
    for pose in ("rest", "bent", "raise-fwd", "raise-side"):
        lb.pose_worn(figure, K.POSES[pose])
        solid = {n: K.bvh_of(figure["objs"][n]) for n in clothes}
        for first, others in APART:
            cuts = {(a, b): len(solid[a].bvh.overlap(solid[b].bvh)) for a in clothes for b in clothes
                    if meshes[a]["key"][0] in first and meshes[b]["key"][0] in others}
            report.append(f"LAYERS {pose}: {'+'.join(first)} against {'+'.join(others)}: {sum(cuts.values())} crossing triangle pairs "
                          f"{[(*k, n) for k, n in cuts.items() if n]}")
            if sum(cuts.values()) and pose != "bent":                # bent: rigid pieces turn into each other at waist and knee, only reported
                problems.append(f"{pose}: {first} cuts {others}")
    K.clear(figure)
    return problems


def cape_clearance(kit, report):
    """The cloth of the cape against every other piece at rest. Its last two components are the rolled collar, which rests on the collar of the cuirass."""
    solid = lambda c: BVHTree.FromPolygons(c.v.tolist(), [list(map(int, q)) for q in c.f])  # noqa: E731
    pieces = [c for (slot, _, part, _), comps in kit.rows.items() if slot == "cape" for c in (comps[:-2] if part == "UpperTorso" else comps)]
    armour = [c for (slot, *_), comps in kit.rows.items() if slot != "cape" for c in comps]
    cape, body = [solid(c) for c in pieces], [solid(c) for c in armour]
    cuts = sum(len(a.overlap(b)) for a in cape for b in body)
    gap = min(min(t.find_nearest(p.tolist())[3] for t in cape for c in armour for p in c.v), min(t.find_nearest(p.tolist())[3] for t in body for c in pieces for p in c.v))
    report.append(f"CAPE rest: {cuts} crossing triangle pairs with the armour, nearest distance {gap:.3f} studs (at least {CAPE_GAP})")
    return ["the cape touches the armour"] if cuts or gap < CAPE_GAP else []


def main():
    ap = argparse.ArgumentParser(prog="export_robelior_leather.py")
    ap.add_argument("--out", default=str(eh.REPO / "assets/export/robelior-kit"))
    ap.add_argument("--manifests", default=str(eh.REPO / "src/server"))
    ap.add_argument("--upload")
    ap.add_argument("--qa", action="store_true")
    ap.add_argument("--save-blend", action="store_true")
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    copy = Path(a.upload).resolve() / f"kit_{RACE}-{EXPORT_TAG}.glb" if a.upload else None
    assert copy is None or not copy.exists(), f"{copy} exists; never overwrite"
    base, rig = R.base_rig(), R.Rig(R.fit_scales("human"))
    f = R.Frame(base, rig)
    kit = L.build(f)
    baked = K.bake_kit(kit, base, rig)                            # places the components of the kit on the race rig
    slots = list(DESC)
    meshes = {n: baked[n] for n in sorted(baked, key=lambda n: (slots.index(baked[n]["key"][0]), eh.PARTS.index(baked[n]["key"][2]), n))}
    triangles = {n: len(m["f"]) for n, m in meshes.items()}
    assert max(triangles.values()) < K.MAX_TRIANGLES and sum(triangles.values()) <= MAX_SET and max(map(len, meshes)) <= 63, triangles
    objs = {n: K.export_object(n, m) for n, m in meshes.items()}
    glb = out / f"kit_{RACE}.glb"
    eh.write_glb(glb, list(objs.values()))
    size, worst, tris = eh.check_glb(glb, {n: len(o.data.loop_triangles) for n, o in objs.items()})
    for o in objs.values():
        bpy.data.meshes.remove(o.data)
    report = [f"GLB {glb.name}: {len(meshes)} meshes, {size} bytes, max {tris} triangles ({worst}), {sum(triangles.values())} triangles in all"]
    root = rig.centre["LowerTorso"].z + eh.mul(RIG["parts"]["LowerTorso"]["attachments"]["RootRigAttachment"][:3], rig.s["LowerTorso"])[1]
    hip = round(float(root - min(m["v"][:, 2].min() for m in meshes.values())), 4)               # over the boot soles, like the knight
    manifest = K.make_outfit_manifest(rig, meshes, glb, hip, RACE, DESC, CAPE_CLOTH_ASSET_ID)
    text = f"{K.HEADER.replace('export_robelior_kit.py', Path(__file__).name)}return {lua(manifest)}\n"
    (Path(a.manifests).resolve() / f"{MANIFEST}.luau").write_text(text, encoding="utf-8", newline="\n")
    report.append(f"MANIFEST {MANIFEST}: {len(meshes)} meshes, {len(text)} characters, hip height {hip}")
    problems = []
    if a.qa or a.save_blend:
        body = R.Kit()
        R.body(body, f)
        dressed = {**K.bake_kit(body, base, rig), **meshes}
        if a.qa:
            problems = qa(rig, dressed, report) + cape_clearance(kit, report)
        if a.save_blend:
            K.save_blend(rig, dressed, eh.REPO / "assets/source/robelior-human-m-leather.blend", "robelior-human-m-leather", {"base"} | L.OPTIONS)
    print("\n".join(report))
    if problems:
        raise SystemExit("QA failed: " + "; ".join(problems))
    if copy:
        with open(copy, "xb") as fh:
            fh.write(glb.read_bytes())
        print(f"UPLOAD COPY {copy}")


if __name__ == "__main__":
    main()
