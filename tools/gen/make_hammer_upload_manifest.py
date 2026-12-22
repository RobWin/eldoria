"""Write assets/upload/hammer-set-manifest.json from the eight hammer specs (plain Python, no Blender).

  py -I tools/gen/make_hammer_upload_manifest.py

Reads assets/specs/eldoria-weapon-hammer-*-v1.json and the files they point to (FBX, textures, icons). Nothing is
uploaded or sent anywhere; the manifest only lists what an owner-approved import would use. Checks that every
referenced file exists and records its SHA-256 and size.
"""
import hashlib
import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SPECS = sorted((REPO / "assets" / "specs").glob("eldoria-weapon-hammer-*-v1.json"))
OUT = REPO / "assets" / "upload" / "hammer-set-manifest.json"
STUD_M = 0.28


def digest(rel):
    p = REPO / rel
    if not p.is_file():
        sys.exit(f"missing file: {rel}")
    return {"path": rel.replace("\\", "/"), "sha256": hashlib.sha256(p.read_bytes()).hexdigest(), "bytes": p.stat().st_size}


def main():
    if len(SPECS) != 8:
        sys.exit(f"expected 8 hammer specs, found {len(SPECS)}")
    items = []
    for sp in SPECS:
        s = json.loads(sp.read_text(encoding="utf-8"))
        aid = s["id"]
        ex = s["expectedMeshSizeStuds"]
        g = s["grip"]
        icons = {n: digest(f"assets/previews/icons/{aid}/icon-{aid}-{n}.png") for n in (256, 128, 64)}
        items.append({
            "id": aid,
            "name": s["name"],
            "arsenalId": s["arsenalId"],
            "weaponType": "hammer",
            "weaponTypeNote": "key in WeaponGrips.byType on open PR #99 (claude/weapon-hammer-398afc); not yet on main",
            "meshImport": {
                "texturedFbx": digest(s["exports"]["texturedFbx"]["path"]),
                "vertexColourFbx": digest(s["exports"]["vertexColourFbx"]["path"]),
                "glb": None,
                "glbNote": "no GLB is produced by this generator; FBX is the handoff format (as the longsword/cleaver/dagger sets)",
                "importScaleNote": "FBX is in cm: use the importer's unit/scale so the result matches expectedMeshSizeStuds; an unscaled import is 28x too large",
            },
            "textures": {t["role"]: digest(t["path"]) | {"robloxSlot": t["robloxSlot"], "colourSpace": t["colourSpace"]}
                         for t in s["textures"]},
            "expectedMeshSizeStuds": {"x_thickness": ex["exportedAxes"][0], "y_headAxis": ex["exportedAxes"][1],
                                      "z_length": ex["exportedAxes"][2],
                                      "tolerance": 0.05,
                                      "unscaledImportWouldBeStuds": ex["unscaledImportWouldBeStuds"]},
            "lengthStuds": s["lengthStuds"],
            "lengthM": s["lengthM"],
            "vertexCount": s["vertexCount"],
            "triangles": s["triangles"],
            "orientation": "striking head toward part-local -Z, flats +/-X, head axis +/-Y, butt +Z, identity rotation (predicted from the v1 Studio measurement; NOT verified in Studio)",
            "grip": {
                "gripFromButtStuds": g["gripFromButtStuds"],
                "gripRelativeToBboxCentreStuds": g["gripRelativeToBboxCentrePredictedRendered"]["studs"],
                "authoredToolGripCandidate": {
                    "gripPitchDeg": -70, "gripPosX": 0, "gripPosY": 0,
                    "gripPosZ": g["impliedGripPosZEquivalentStuds"],
                    "note": "pitch from open PR #99 (WeaponGrips.hammer); gripPosZ is the measured grip offset of THIS mesh from its bbox centre toward the butt (PR #99 uses 0.55 for its assumed 1.7 prototype haft). Applies once the MeshPart is the Handle (importer centres it on the bbox). UNVERIFIED in Studio.",
                },
            },
            "icons": icons,
            "status": "not uploaded, not imported in Studio; no Roblox asset id",
        })
    manifest = {
        "set": "eldoria-weapon-hammer-set-v1",
        "generatedBy": "tools/gen/make_hammer_upload_manifest.py",
        "studMeters": STUD_M,
        "uploaded": False,
        "ownerDecision": {
            "status": "confirmed for first test",
            "lengths": "built lengths 2.5-3.3 studs (arsenal lists 2.4-3.8 for these rows): OK for now, to be judged in the game",
            "gripLayout": "hand-grip centre 0.55 studs from the butt end (interpretation, see each spec grip.interpretation): OK for now, to be judged in the game",
            "revisit": "if Studio / play testing shows a problem (scale, grip fit, clearance)",
        },
        "items": items,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(REPO)} with {len(items)} items")


if __name__ == "__main__":
    main()
