"""Validate a multi-asset kit .blend against its kit spec (Blender headless).

  blender --background --factory-startup --disable-autoexec \
    assets/source/eldoria-environment-library-v2.blend \
    --python tools/gen/validate_kit.py -- assets/specs/environment-library-v2.json

`npm run assets -- prepare <id>` handles one asset per .blend; kit files with
many ROOT collections are checked here instead. For every asset in the spec it
runs common.check_asset with the spec's budget, origin rule and any listed
waivers, compares dimensions (tolerance 5 % or 2 cm), checks that the library
holds exactly the spec's collections and scans the .blend for absolute user
paths. Exits 1 on any failure.
"""
import json
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if len(argv) != 1:
    raise SystemExit("usage: blender --background <kit.blend> --python tools/gen/validate_kit.py -- <spec.json>")
spec = json.loads(Path(argv[0]).read_text(encoding="utf-8"))
blend = Path(bpy.data.filepath)
errors = []
if not bpy.data.filepath:
    raise SystemExit("open the kit .blend before the script")
if blend.name != Path(spec["source"]).name:
    errors.append(f"opened {blend.name}, spec source is {spec['source']}")
library = bpy.data.collections.get(spec.get("libraryCollection", C.LIBRARY_COLLECTION))
if library is None:
    raise SystemExit(f"library collection {spec.get('libraryCollection')} missing")
if library.name not in bpy.context.scene.collection.children:
    bpy.context.scene.collection.children.link(library)  # in memory only; nothing is saved
bpy.context.view_layer.update()

expected = {f"{a['kind']} | {a['name']}": a for a in spec["assets"]}
present = {c.name for c in library.children}
for name in sorted(present - set(expected)):
    errors.append(f"unexpected collection {name}")
for name in sorted(set(expected) - present):
    errors.append(f"missing collection {name}")

results = []
for name, a in expected.items():
    coll = bpy.data.collections.get(name)
    if coll is None:
        continue
    root = C.find_root(coll)
    if root is not None and a.get("waive"):
        root["eldoria_waive"] = ",".join(a["waive"])  # in memory only
    r = C.check_asset(coll, origin=a["origin"], max_tris=a["maxTriangles"], min_tris=a.get("minTriangles", 0),
                      solid=a.get("solid", True), ground_embed=a.get("groundEmbed"), xy_tol=a.get("xyTol"))
    r["id"] = a["id"]
    if root is not None and root.get("catalog_id", a["id"]) != a["id"]:
        r["issues"].append(f"catalog_id {root.get('catalog_id')} != {a['id']}")
    for got, want, axis in zip(r.get("dims", ()), a["dimensions"], "xyz"):
        if abs(got - want) > max(0.02, 0.05 * want):
            r["issues"].append(f"dimension {axis} {got:.3f} != spec {want:.3f}")
    r["ok"] = not r["issues"]
    results.append(r)

C.print_qa_table(results)
hits = C.scan_blend_for_absolute_paths(blend)
if hits:
    errors.append(f"absolute paths stored in .blend: {hits}")
for lib in bpy.data.libraries:
    errors.append(f"linked library {lib.filepath}")
bad = [r for r in results if not r["ok"]]
for e in errors:
    print("ERROR", e)
waived = sum(1 for r in results if r.get("waived"))
print(f"KIT {spec['kit']}: {len(results) - len(bad)}/{len(expected)} assets pass, {waived} with waivers, "
      f"{len(errors)} kit errors")
if bad or errors:
    sys.exit(1)
