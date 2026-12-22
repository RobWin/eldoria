"""Write assets/upload/dagger-set-manifest.json from the 20 dagger specs and optionally stage the files (plain Python).

  py -I tools/gen/make_dagger_upload_manifest.py
  py -I tools/gen/make_dagger_upload_manifest.py --stage "C:/Users/<you>/Documents/EldoriaUpload/weapons/daggers"

Reads assets/specs/eldoria-weapon-dagger-*-v1.json and the files they point to (FBX, textures, icons). Nothing is
uploaded or sent anywhere. --stage only copies local files into a NEW folder (one subfolder per asset plus
first-test/); it refuses to write into an existing target. Every referenced file must exist; SHA-256 and size are recorded.
"""
import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SPECS = sorted((REPO / "assets" / "specs").glob("eldoria-weapon-dagger-*-v1.json"))
OUT = REPO / "assets" / "upload" / "dagger-set-manifest.json"
STUD_M = 0.28
FIRST_TEST = "eldoria-weapon-dagger-human-short-v1"


def digest(rel):
    p = REPO / rel
    if not p.is_file():
        sys.exit(f"missing file: {rel}")
    return {"path": rel.replace("\\", "/"), "sha256": hashlib.sha256(p.read_bytes()).hexdigest(), "bytes": p.stat().st_size}


def item(s):
    aid = s["id"]
    ex = s["expectedMeshSize"]
    icons = {n: digest(f"assets/previews/icons/{aid}/icon-{aid}-{n}.png") for n in (256, 128, 64)}
    grip_z = s["gripOffsetStuds"][2]
    return {
        "id": aid, "name": s["name"], "arsenalId": s["arsenalId"],
        "weaponType": "dagger",
        "weaponTypeNote": "key in WeaponGrips.byType on main (src/shared/Eldoria/WeaponGrips.luau): dagger = gripPitchDeg -70, gripPos 0/0/0",
        "variantNote": s.get("variantNote"), "ownerPending": s.get("ownerPending"),
        "meshImport": {
            "texturedFbx": digest(s["exports"]["texturedFbx"]["path"]),
            "vertexColourFbx": digest(s["exports"]["vertexColourFbx"]["path"]),
            "glb": None,
            "glbNote": "no GLB is produced by this generator; FBX is the handoff format",
            "importScaleNote": "FBX is in cm: the importer reads cm as studs, so an unscaled import is 28x too large; use scale 1/28 (0.0357) so the result matches expectedMeshSizeStuds",
        },
        "textures": {t["role"]: digest(t["path"]) | {"robloxSlot": t["robloxSlot"], "colourSpace": t["colourSpace"]}
                     for t in s["textures"]},
        "expectedMeshSizeStuds": {"x_thickness": ex["targetStuds"][0], "y_guardAxis": ex["targetStuds"][1],
                                  "z_length": ex["targetStuds"][2], "tolerance": 0.05,
                                  "unscaledImportWouldBeStuds": ex["rawImporterStuds"]},
        "lengthStuds": s["totalLengthStuds"], "lengthM": s["totalLengthM"],
        "vertexCount": s["vertexCount"], "triangles": s["triangles"],
        "orientation": "tip toward part-local -Z, flats +/-X, guard/edge axis +/-Y, pommel +Z, identity rotation (PREDICTED, NOT verified in Studio)",
        "grip": {
            "gripOffsetFromBboxCentreStuds": s["gripOffsetStuds"],
            "authoredToolGripCandidate": {
                "gripPitchDeg": -70, "gripPosX": 0, "gripPosY": 0, "gripPosZ": grip_z,
                "note": "pitch from main's WeaponGrips.dagger (-70); gripPosZ = grip middle offset of THIS mesh from its bbox centre toward the pommel (main's default is 0). Applies once the MeshPart is the Handle. UNVERIFIED in Studio.",
            },
        },
        "icons": icons,
        "status": "not uploaded, not imported in Studio; no Roblox asset id",
    }


def stage(items, target):
    t = Path(target)
    if t.exists():
        sys.exit(f"refusing to write into existing folder: {t}")
    for it in items:
        d = t / it["id"]
        d.mkdir(parents=True)
        files = [it["meshImport"]["texturedFbx"], it["meshImport"]["vertexColourFbx"], *it["textures"].values(),
                 *it["icons"].values()]
        for f in files:
            shutil.copy2(REPO / f["path"], d / Path(f["path"]).name)
    ft = t / "first-test"
    ft.mkdir()
    first = next(i for i in items if i["id"] == FIRST_TEST)
    for f in [first["meshImport"]["texturedFbx"], *first["textures"].values()]:
        shutil.copy2(REPO / f["path"], ft / Path(f["path"]).name)
    shutil.copy2(OUT, t / OUT.name)
    print(f"staged {len(items)} assets + first-test into {t}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stage")
    a = ap.parse_args()
    if len(SPECS) != 20:
        sys.exit(f"expected 20 dagger specs, found {len(SPECS)}")
    items = [item(json.loads(p.read_text(encoding="utf-8"))) for p in SPECS]
    manifest = {
        "set": "eldoria-weapon-dagger-set-v1", "generatedBy": "tools/gen/make_dagger_upload_manifest.py",
        "studMeters": STUD_M, "uploaded": False, "firstTest": FIRST_TEST,
        "ownerDecision": {
            "lengths": "orient to the arsenal rows; human-v1 (H16) and bandit-v1 (B11) at 2.2 studs stay as long variants, shortened variants H17/B12 exist",
            "open": "goblin-hook (G04) hooked-blade shape; the +/-0.30 studs tolerance is a builder interpretation",
        },
        "items": items,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(REPO)} with {len(items)} items")
    if a.stage:
        stage(items, a.stage)


if __name__ == "__main__":
    main()
