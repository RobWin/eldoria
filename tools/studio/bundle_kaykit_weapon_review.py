"""Bundle the project modules and generated clip into a local Studio server task."""
import argparse
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def inline(source):
    return "(function()\n" + source + "\nend)()"


def function_source(path, name):
    text = read(path)
    start = text.index(f"local function {name}(")
    end = text.index("\nend", start) + 4
    return text[start:end]


def make_payload(clip, report):
    weapon = report["weapon"]
    weapon_source = ("local weapon = { itemId = " + json.dumps(weapon["itemId"])
                     + ", meshId = " + json.dumps(weapon["meshId"])
                     + f", pitch = {weapon['pitch']}, hands = {weapon['hands']}")
    if report.get("stageForCapture"):
        weapon_source += ", stageForCapture = true"
    if "offhandSpacingStuds" in report:
        weapon_source += f", offhandSpacing = {report['offhandSpacingStuds']}"
    for field, values in (("size", weapon["size"]), ("position", weapon["gripPosition"])):
        weapon_source += f", {field} = Vector3.new({', '.join(map(str, values))})"
    weapon_source += " }"
    injected = [
        'local modules = {}',
        'local script = { Parent = setmetatable({}, {__index = function(_, name) return name end}) }',
        'local function require(name) return assert(modules[name], tostring(name)) end',
        weapon_source,
    ]
    for name in ("RobeliorRaceFigureManifest", "KitManifestRobeliorOrc", "RosterManifest",
                 "BanditFigureManifest", "KitRules", "KitManifestRobeliorHumanM", "KitManifestRobeliorHumanMKnight"):
        injected.append(f"modules.{name} = " + inline(read(f"src/server/{name}.luau")))
    for name in ("PoseSample", "HumanSwordPoses", "OrcSwordPoses", "RaceSwordPoses"):
        injected.append(f"modules.{name} = " + inline(read(f"src/shared/Eldoria/{name}.luau")))

    paths = {
        "WeaponGrips": "src/shared/Eldoria/WeaponGrips.luau",
        "WeaponDefs": "src/shared/Eldoria/WeaponDefs.luau",
        "FigureLibrary": "src/server/FigureLibrary.luau",
        "CodeWeaponVisual": "src/server/CodeWeaponVisual.luau",
        "CodeWeaponMeshes": "src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau",
        "PoseData": "src/shared/Eldoria/MeleePoseData.luau",
        "TrailMarkers": "src/shared/Eldoria/TrailMarkers.luau",
        "Review": "tools/studio/ual2-race-review.luau",
    }
    for name, path in paths.items():
        injected.append(f"local {name} = " + inline(read(path)))

    builder = read("tools/studio/melee-pose-builder.luau")
    for key, replacement in {
        "MeleePoseData": "PoseData",
        "MeleeAnimations": inline(read("src/shared/Eldoria/MeleeAnimations.luau")),
    }.items():
        reference = f"require(ReplicatedStorage.Eldoria.{key})"
        if builder.count(reference) != 1:
            raise ValueError(f"Sequence builder dependency changed: {key}")
        builder = builder.replace(reference, replacement)
    injected.append("local Builder = " + inline(builder))
    injected.append("local clip = " + inline(clip))

    server = "src/server/EldoriaServer.server.luau"
    injected.append(function_source(server, "gripRotation"))
    injected.append(function_source("src/server/EldoriaRaceSystem.server.luau", "reseatGrip"))
    equip = read(server).split("elseif codeMesh and codeEntry then", 1)[1].split("elseif not weaponTemplate", 1)[0]
    main = read("tools/studio/kaykit-weapon-fixture.luau")
    injected.append(main.replace("-- PRODUCTION_MESH_EQUIP", equip))
    return "\n".join(injected)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip", type=Path)
    parser.add_argument("report", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    output = args.output.resolve()
    if not output.is_relative_to(ROOT / "builds"):
        parser.error("output must be inside builds")
    clip = args.clip.read_text(encoding="utf-8")
    report = json.loads(args.report.read_text(encoding="utf-8"))
    output.write_text(make_payload(clip, report), encoding="utf-8")


if __name__ == "__main__":
    sys.exit(main())
