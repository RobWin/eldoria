"""Writes src/server/RobeliorRaceFigureManifest.luau from the figure JSONs of export_robelior_race_figure.py.

    py -I tools/gen/characters/export_race_figure_manifest.py <folder with robelior_figure_<elf|orc>-v1-20261228.json and robelior_figure_dwarf-v2-20261228.json>

Plain Python, no Blender. The JSONs hold no joints: the attachments are those of assets/specs/r15-reference-rig.json times
the part scales of the figure, except two:
- the grips are the ones of assets/characters/robelior-fit.json (as in KitManifestRobeliorHumanM), scaled by the hand
  scale of the race over the human one, because the Robelior fists do not fill the hand part;
- the neck joint of the upper torso sits neckDropStuds lower (dwarf), else the head would stand that much too high.
Nothing is written unless the part sizes match and the joints, as written, put every part on its centre in the JSON.
"""
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from export_bandit_manifest import PARTS, RELEASE, ROOT, chunk_keys, close, triple  # noqa: E402

RIG = ROOT / "assets/specs/r15-reference-rig.json"
FIT = ROOT / "assets/characters/robelior-fit.json"
OUT = ROOT / "src/server/RobeliorRaceFigureManifest.luau"
# JSON race name -> manifest race id; the preset id is the race id with _v1.
RELEASES = {"dwarf": "v2-20261228"}  # the others are of RELEASE
RACES = {"orc": "robelior_orc", "dwarf": "robelior_dwarf", "elf": "robelior_elf_m"}
MAX_ID = 32  # PlayerLooks.MAX_LENGTH: a longer preset id could not be chosen
# joint, parent, child: the ones of FigureLibrary, parents first; HumanoidRootPart is not in the JSON
JOINTS = [("Waist", "LowerTorso", "UpperTorso"), ("Neck", "UpperTorso", "Head")]
for _side in ("Left", "Right"):
    JOINTS += [
        (_side + "Shoulder", "UpperTorso", _side + "UpperArm"),
        (_side + "Elbow", _side + "UpperArm", _side + "LowerArm"),
        (_side + "Wrist", _side + "LowerArm", _side + "Hand"),
        (_side + "Hip", "LowerTorso", _side + "UpperLeg"),
        (_side + "Knee", _side + "UpperLeg", _side + "LowerLeg"),
        (_side + "Ankle", _side + "LowerLeg", _side + "Foot"),
    ]


def rounded(values):
    return [round(v, 4) + 0.0 for v in values]


def body_of(data, rig, fit):
    """{ part: (size, { attachment: position }) }, rounded as they are written."""
    body = {}
    for part in PARTS:
        scale, spec = data["partScales"][part], rig["parts"][part]
        size = rounded(a * b for a, b in zip(spec["size"], scale, strict=True))
        assert close(size, data["r15PartSizesStuds"][part]), f"size of {part}"
        attachments = {
            name: rounded(a * b for a, b in zip(position[:3], scale, strict=True))
            for name, position in spec["attachments"].items()
        }
        body[part] = (size, attachments)
    body["UpperTorso"][1]["NeckRigAttachment"][1] -= data.get("neckDropStuds", 0)
    human = fit["races"]["human"]["scales"]["Hand"]
    for side in ("Left", "Right"):
        ratio = [a / b for a, b in zip(data["partScales"][side + "Hand"], human, strict=True)]
        grip = fit["grip"][side.lower() + "HandCentreStuds"]
        body[side + "Hand"][1][side + "GripAttachment"] = rounded(
            a * b for a, b in zip(grip, ratio, strict=True)
        )
    return body


def check_joints(race, data, body):
    """The joint chain from the root joint at hip height must give the part centres of the JSON."""
    root = body["LowerTorso"][1]["RootRigAttachment"]
    centres = {"LowerTorso": [-root[0], data["hipHeightStuds"] - root[1], -root[2]]}
    for joint, parent, child in JOINTS:
        a, b = (body[part][1][joint + "RigAttachment"] for part in (parent, child))
        centres[child] = [c + p - q for c, p, q in zip(centres[parent], a, b, strict=True)]
    assert sorted(centres) == sorted(PARTS) == sorted(data["r15PartCentresStuds"]), race + ": parts"
    for part in PARTS:
        wanted = data["r15PartCentresStuds"][part]
        assert close(centres[part], wanted), f"{race}: centre of {part}: {centres[part]}, not {wanted}"
    # The hip height is measured from the floor, so the lowest mesh must stand on it.
    floor = min(mesh["centreStuds"][1] - mesh["sizeStuds"][1] / 2 for mesh in data["meshes"].values())
    assert abs(floor) <= 1e-3, f"{race}: hip height, the figure stands at {floor}"


def race_lines(race, data, rig, fit):
    race_id, preset_id = RACES[race], RACES[race] + "_v1"
    assert len(preset_id) <= MAX_ID, preset_id
    assert data["race"] == race + "_m", f"{race}: the JSON is of {data['race']}"
    body = body_of(data, rig, fit)
    check_joints(race, data, body)
    lines = ["\t\t{", f'\t\t\tid = "{race_id}",', f'\t\t\tlabel = "Robelior {race}",', "\t\t\tbody = {"]
    for part in PARTS:
        size, attachments = body[part]
        lines += [f"\t\t\t\t{part} = {{", f"\t\t\t\t\tsize = {triple(size)},", "\t\t\t\t\tattachments = {"]
        lines += [f"\t\t\t\t\t\t{name} = {triple(position)}," for name, position in attachments.items()]
        lines += ["\t\t\t\t\t},", "\t\t\t\t},"]
    name = data["label"].split(", ", 1)[1]
    lines += [
        "\t\t\t},",
        "\t\t\tpresets = {",
        "\t\t\t\t{",
        f'\t\t\t\t\tid = "{preset_id}",',
        f'\t\t\t\t\tname = "{name[0].upper() + name[1:]}",',
        f"\t\t\t\t\thipHeight = {data['hipHeightStuds']},",
        "\t\t\t\t\tmesh = {",
    ]
    meshes = data["meshes"]
    for key in chunk_keys(meshes):
        mesh = meshes[key]
        centre = data["r15PartCentresStuds"][mesh["part"]]
        offset = [m - p for m, p in zip(mesh["centreStuds"], centre, strict=True)]
        assert close(offset, mesh["offsetFromPartCentreStuds"]), f"{race}: offset of {key}"
        lines.append(
            f"\t\t\t\t\t\t{key} = {{ {triple(mesh['offsetFromPartCentreStuds'])}, {triple(mesh['sizeStuds'])} }},"
        )
    return lines + ["\t\t\t\t\t},", "\t\t\t\t},", "\t\t\t},", "\t\t},"]


def main(folder):
    rig, fit = (json.loads(path.read_text(encoding="utf-8")) for path in (RIG, FIT))
    lines = []
    for race in RACES:
        path = folder / f"robelior_figure_{race}-{RELEASES.get(race, RELEASE)}.json"
        lines += race_lines(race, json.loads(path.read_text(encoding="utf-8")), rig, fit)
    OUT.write_text(
        "--!strict\n"
        "-- Generated by tools/gen/characters/export_race_figure_manifest.py. Studs, Roblox axes (front -Z, left -X).\n"
        "-- Shape of RosterManifest, one preset per race.\n"
        "-- mesh: { centre relative to the body part, size }; <Part>__2 is a second mesh of the same part.\n"
        "return {\n\traces = {\n" + "\n".join(lines) + "\n\t},\n}\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"wrote {OUT.relative_to(ROOT).as_posix()}: {len(RACES)} figures")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]))
