"""Write assets/specs/env-veg-scatter-guide.json from veg_meta.SCATTER and the generated specs.
Pure python: py -I tools/gen/veg_guide.py"""
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
sys.path.insert(0, str(HERE))
import veg_meta as M  # noqa: E402

SPECS = REPO / "assets" / "specs"


def resolve(name):
    for prefix in ("env-veg-", "env-greenvale-", "env-ashlands-"):
        if (SPECS / f"{prefix}{name}.json").exists():
            return f"{prefix}{name}"
    return None


def main():
    assets = {}
    unresolved = {}
    for id_ in sorted(M.SCATTER):
        sp = SPECS / f"{id_}.json"
        if not sp.exists():
            raise SystemExit(f"missing spec {id_}")
        spec = json.loads(sp.read_text(encoding="utf-8"))
        s = M.SCATTER[id_]
        dims = spec["dimensions"]
        cw, drop = [], []
        for n in s["clusterWith"]:
            r = resolve(n)
            (cw if r else drop).append(r or n)
        if drop:
            unresolved[id_] = drop
        lods = spec.get("lods", {})
        assets[id_] = {
            "group": M.group_of(id_), "sheet": s.get("sheet", "base"), "role": s["role"], "realms": s["realm"], "biome": s["biome"],
            "densityPer100x100": s["densityPer100x100"], "scaleRange": s["scale"], "maxSlopeDeg": s["maxSlopeDeg"],
            "ground": s["ground"], "minSpacingStuds": s["minSpacingStuds"], "clusterWith": cw,
            "baseDimensionsStuds": dims, "baseHeightStuds": dims[2],
            "heightRangeStuds": [round(dims[2] * s["scale"][0], 1), round(dims[2] * s["scale"][1], 1)],
            "trianglesLod0": spec["modules"][0]["triangles"],
            "trianglesLod1": lods.get("lod1", {}).get("triangles"), "trianglesLod2": lods.get("lod2", {}).get("triangles"),
            "collision": "trunk-only separate GLB" if spec.get("collision", {}).get("export") else "none (foliage never collides)",
            "notes": M.META[id_]["notes"],
        }
    out = {
        "version": 1,
        "units": "studs (1 Blender unit = 1 stud)",
        "usage": "Density is instances per 100x100 studs of suitable ground at 'normal' richness; scale by realm richness. "
                 "Use random yaw, scale jitter within scaleRange, and cluster partners at the stated min spacing. Unresolved partners were dropped.",
        "realms": {"human": "Greenvale", "orc": "Ashlands", "elf": "Silverwood", "dwarf": "Ironpeak snow/mountain"},
        "assets": assets,
    }
    (SPECS / "env-veg-scatter-guide.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(len(assets), "assets; unresolved partners:", unresolved)


main()
