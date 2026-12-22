"""Write assets/upload/spear-set-manifest.json from the eight spear specs (plain Python, no Blender).

  py -I tools/gen/make_spear_upload_manifest.py [--copy-to <dir>]

Reads assets/specs/eldoria-weapon-spear-*-v1.json and the files they point to (FBX, textures, icons). Nothing is uploaded or
sent anywhere; the manifest lists what an owner-approved import would use and records SHA-256 and size of each file.
--copy-to copies the per-asset files (both FBX, four maps, icons 256/128/64) into <dir>/<id>/ for a durable local copy.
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
    args = ap.parse_args()
    if len(SPECS) != 8:
        sys.exit(f"expected 8 spear specs, found {len(SPECS)}")
    items = []
    for sp in SPECS:
        s = json.loads(sp.read_text(encoding="utf-8"))
        aid = s["id"]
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
                },
            },
            "icons": icons,
            "status": "not uploaded, not imported in Studio; no Roblox asset id",
        }
        items.append(item)
        if args.copy_to:
            dst = Path(args.copy_to) / aid
            dst.mkdir(parents=True, exist_ok=True)
            files = [item["meshImport"]["texturedFbx"], item["meshImport"]["vertexColourFbx"], *item["textures"].values(),
                     *item["icons"].values()]
            for f in files:
                shutil.copyfile(REPO / f["path"], dst / Path(f["path"]).name)
    manifest = {
        "set": "eldoria-weapon-spear-set-v1", "generatedBy": "tools/gen/make_spear_upload_manifest.py", "studMeters": STUD_M,
        "uploaded": False,
        "ownerDecision": {"status": "not yet decided", "lengths": "all 4.8 studs = the PR #100 assumption; the arsenal draft "
                          "lengths 4.0-6.3 are overridden"},
        "items": items,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(REPO)} with {len(items)} items")


if __name__ == "__main__":
    main()
