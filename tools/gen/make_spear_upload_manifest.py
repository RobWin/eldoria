"""Write assets/upload/spear-set-manifest.json from the ten spear specs (plain Python, no Blender).

  py -I tools/gen/make_spear_upload_manifest.py [--copy-to <dir>] [--only <asset id> ...]

--only: build and (with --copy-to) copy just these ids and merge them into the existing manifest; every other item stays
verbatim (use it when the build outputs of the other specs are not on this machine). Without --only all specs are rebuilt.

Reads assets/specs/eldoria-weapon-spear-*-v1.json and the files they point to (FBX, textures, icons). Nothing is uploaded or
sent anywhere; the manifest lists what an owner-approved import would use and records SHA-256 and size of each file.
--copy-to copies the per-asset files (both FBX, the maps incl. an emissive mask where the spec has one, icons 256/128/64)
into <dir>/<id>/ for a durable local copy; an existing file is never overwritten.
"""
import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SPECS = sorted((REPO / "assets" / "specs").glob("eldoria-weapon-spear-*-v1.json"))
OUT = REPO / "assets" / "upload" / "spear-set-manifest.json"
STUD_M = 0.28


def digest(rel):
    p = REPO / rel
    if not p.is_file():
        sys.exit(f"missing file: {rel}")
    return {"path": rel.replace("\\", "/"), "sha256": hashlib.sha256(p.read_bytes()).hexdigest(), "bytes": p.stat().st_size}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--copy-to")
    ap.add_argument("--only", action="append", help="asset id to (re)build and merge into the existing manifest")
    args = ap.parse_args()
    if len(SPECS) != 10:
        sys.exit(f"expected 10 spear specs, found {len(SPECS)}")
    old_items = {}
    if args.only:
        if not OUT.is_file():
            sys.exit("--only needs an existing manifest to merge into")
        old_items = {i["id"]: i for i in json.loads(OUT.read_text(encoding="utf-8"))["items"]}
        unknown = [a for a in args.only if not any(sp.stem == a for sp in SPECS)]
        if unknown:
            sys.exit(f"no spec for {unknown}")
    items = []
    for sp in SPECS:
        s = json.loads(sp.read_text(encoding="utf-8"))
        aid = s["id"]
        if args.only and aid not in args.only:
            if aid not in old_items:
                sys.exit(f"{aid} is neither in --only nor in the existing manifest")
            items.append(old_items[aid])
            continue
        ex = s["expectedMeshSize"]
        size = ex["studsRenderedPartLocalXYZ"]
        g = s["grip"]
        icons = {n: digest(f"assets/previews/icons/{aid}/icon-{aid}-{n}.png") for n in (256, 128, 64)}
        item = {
            "id": aid, "name": s["name"], "people": s["people"], "arsenalId": s["arsenalId"], "arsenalNote": s["arsenalNote"],
            "weaponType": "spear",
            "weaponTypeNote": "key in WeaponGrips.byType on open PR #100 (claude/weapon-spear-21ef83); not yet on main",
            "meshImport": {
                "texturedFbx": digest(s["exports"]["texturedFbx"]["path"]),
                "vertexColourFbx": digest(s["exports"]["vertexColourFbx"]["path"]),
                "glb": None,
                "glbNote": "no GLB is produced by this generator; FBX is the handoff format (as the longsword/cleaver/dagger/hammer sets)",
                "importScaleNote": "FBX is in cm: use the importer's unit/scale so the result matches expectedMeshSizeStuds; an unscaled import is 28x too large",
            },
            "textures": {t["role"]: digest(t["path"]) | {"robloxSlot": t["robloxSlot"], "colourSpace": t["colourSpace"]}
                         for t in s["textures"]},
            "expectedMeshSizeStuds": {"x_thickness": size[0], "y_widthAxis": size[1], "z_length": size[2], "tolerance": 0.05,
                                      "unscaledImportWouldBeStuds": ex["wrongScale28x"]},
            "lengthStuds": s["length"]["lengthStuds"], "lengthM": s["length"]["lengthM"],
            "vertexCount": s["vertices"], "triangles": s["triangles"],
            "orientation": "spear tip toward part-local -Z, flats +/-X, width axis Y, butt +Z, identity rotation "
                           "(predicted from the v1 Studio measurement; NOT verified in Studio)",
            "grip": {
                "gripFromButtStuds": g["gripFromButtStuds"],
                "gripOffsetFromBboxCentreStuds": g["gripOffsetFromCentreStuds"],
                "authoredToolGripCandidate": {
                    "gripPitchDeg": -20, "gripPosX": 0, "gripPosY": 0, "gripPosZ": g["gripOffsetFromCentreStuds"][2],
                    "note": "pitch and gripPosZ 2.0 from open PR #100 (WeaponGrips.byType.spear, assumed 4.8-stud shaft); the "
                            "mesh was built to those numbers (hand 0.4 stud from the butt). Applies once the MeshPart is the "
                            "Handle (the importer centres it on the bbox). UNVERIFIED in Studio.",
                } if "recommendedItemGrip" not in g else {
                    **g["recommendedItemGrip"], "gripPosZNote": "model value; the bbox-centre offset of the build is "
                                                               f"{g['gripOffsetFromCentreStuds'][2]}",
                    "note": g["pr100"] + " Applies once the MeshPart is the Handle (the importer centres it on the bbox).",
                    "perItemOverrideNeeded": True,
                },
            },
            "icons": icons,
            "status": "not uploaded, not imported in Studio; no Roblox asset id",
        }
        items.append(item)
        if args.copy_to:  # only reached for the ids that were (re)built here
            dst = Path(args.copy_to) / aid
            dst.mkdir(parents=True, exist_ok=True)
            files = [item["meshImport"]["texturedFbx"], item["meshImport"]["vertexColourFbx"], *item["textures"].values(),
                     *item["icons"].values()]
            for f in files:
                target = dst / Path(f["path"]).name
                if target.exists():
                    print(f"kept existing {target}")
                    continue
                shutil.copyfile(REPO / f["path"], target)
    manifest = {
        "set": "eldoria-weapon-spear-set-v1", "generatedBy": "tools/gen/make_spear_upload_manifest.py", "studMeters": STUD_M,
        "uploaded": False,
        "ownerDecision": {"status": "not yet decided", "lengths": "the first eight are 4.8 studs = the PR #100 assumption (arsenal "
                          "lengths 4.0-6.3 overridden); ogre (T05, 9.0) and stormcaller (L04, 6.3) keep their arsenal "
                          "length and need a per-item grip override"},
        "items": items,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(REPO)} with {len(items)} items")


if __name__ == "__main__":
    main()
