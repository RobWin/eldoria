"""Exporter ground checks and lying limits for a toy animal blend, all failures collected (Blender, read-only: nothing is saved).

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/toy/toy_check.py -- --species deer --blend FILE.blend [--spec FILE.json] [--clips lie,idle]

--species is the clip set of export_wildlife.SPECIES (deer, roedeer, rabbit, wolf, pig, ..., hen, goose). --blend is the toy
blend (parts named <Creature>_<Part> as in the spec); the committed toy blends are the export sources of export_wildlife.py
("source" in the specs). --spec defaults to assets/specs/creatures-<species>-v1.json; a draft spec in a scratch folder works
too (same joints).

For every clip it runs what export_wildlife.export_species runs, but does not stop at the first failing assertion:
(1) the standing / lying ground checks of ground_offsets (lowest point, sinking between two stored offsets),
(2) lying_report + the check_lying limits (leg rise, torso gap, leg inside torso, front / hind legs in the air),
(3) the held-pose metrics of the lying clips (pose_metrics + the check_pose limits: knee height, hoof behind rump, belly gap, fin, leg
crossings). The limits are the constants of export_wildlife (the comparison code is repeated here to collect every failure
instead of stopping at the first assertion). Numbers are printed first; then every failure; "CHECK RESULT: n failures" and exit code 1 when there are any.
Birds (rigKind Bird) get the ground checks only, as in the exporter.
"""
import argparse
import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
CREATURES = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(CREATURES))
import export_wildlife as ew  # noqa: E402


def guarded(failures, label, fn, *args):
    """Run fn; an AssertionError becomes a collected failure line and the check goes on."""
    try:
        return fn(*args)
    except AssertionError as e:
        failures.append(str(e))
        print(f"FAIL {label}: {e}")
    return None


def lying_failures(tag, flat, report, baseline):
    """check_lying without stopping at the first limit (same limits, read from export_wildlife)."""
    rise, gap, inside, front, hind = report
    print(f"LYING {tag}: leg rise {rise:.2f}, torso gap {gap:.2f}, leg inside torso {inside:.2f}, "
          f"front up {front:.2f}, hind up {hind:.2f}")
    out = []
    if rise > ew.LEG_TOP_TOLERANCE:
        out.append(f"{tag}: a leg pokes {rise:.2f} studs above the torso top")
    if flat and gap > ew.TORSO_GAP:
        out.append(f"{tag}: the torso floats {gap:.2f} studs above the lowest point (max {ew.TORSO_GAP})")
    if inside > baseline + ew.LEG_INSIDE:
        out.append(f"{tag}: a leg is {inside:.2f} studs inside the torso (through the flank)")
    if hind > ew.SUPPORT:
        out.append(f"{tag}: the hind legs hang {hind:.2f} studs in the air in some sample (max {ew.SUPPORT})")
    if flat and front > ew.SUPPORT:
        out.append(f"{tag}: the front legs hang {front:.2f} studs in the air in some sample (max {ew.SUPPORT})")
    return out


def pose_failures(tag, clip_set, m):
    """check_pose without stopping at the first limit."""
    print(f"POSE {tag}: front upper leg y {m['upper_y']:.2f}, knee height {m['knee_h']:.2f}, "
          f"hind hoof behind rump {m['hoof_back']:.2f}, lower legs crossing {m['cross']}, hind leg out of the flank up to "
          f"{m['fin']:.2f} of the body height, belly gap mid {m['belly_mid']:.2f} rear {m['belly_rear']:.2f}")
    out = []
    if m["upper_y"] > ew.UPPER_DOWN:
        out.append(f"{tag}: the front upper leg points forward (y {m['upper_y']:.2f}, max {ew.UPPER_DOWN})")
    if m["knee_h"] > ew.POSE_KNEE_MAX[clip_set]:
        out.append(f"{tag}: a knee is {m['knee_h']:.2f} studs above the ground (max {ew.POSE_KNEE_MAX[clip_set]})")
    if m["hoof_back"] > ew.HOOF_BACK:
        out.append(f"{tag}: a hind hoof is only {-m['hoof_back']:.2f} studs in front of the rump line (min {-ew.HOOF_BACK})")
    mid, rear = ew.BELLY_MAX.get(clip_set, ew.BELLY_DEFAULT)
    if m["belly_mid"] > mid:
        out.append(f"{tag}: the belly hovers {m['belly_mid']:.2f} studs above the ground in the middle (max {mid})")
    if m["belly_rear"] > rear:
        out.append(f"{tag}: the belly hovers {m['belly_rear']:.2f} studs above the ground at the rear (max {rear})")
    if m["fin"] > ew.FIN_MAX.get(clip_set, ew.FIN_DEFAULT):
        out.append(f"{tag}: a hind leg sticks out of the flank up to {m['fin']:.2f} of the body height, like a fin")
    if m["cross"] > ew.LEG_CROSS:
        out.append(f"{tag}: front and hind lower legs intersect ({m['cross']} faces, max {ew.LEG_CROSS})")
    return out


def check_species(species, blend, spec_path, only=None):
    entry = next((x for x in ew.SPECIES if x[2] == species), None)
    if entry is None:
        raise SystemExit(f"unknown species {species}; choose from {', '.join(x[2] for x in ew.SPECIES)}")
    _key, asset_id, clip_set, lift_scale = entry
    spec = json.loads(Path(spec_path or ew.REPO / "assets/specs" / f"{asset_id}.json").read_text(encoding="utf-8"))
    bpy.ops.wm.open_mainfile(filepath=str(Path(blend).resolve()))
    parts, (front, rear), (left, right) = ew.RIGS[spec["rigKind"]]
    root_part, prefix = parts[0], spec["creature"] + "_"

    def short(name):
        return name if name == "HumanoidRootPart" else name.removeprefix(prefix)

    by_child = {short(j["childPart"]): j for j in spec["joints"]}
    failures = []
    if sorted(by_child) != sorted(parts):
        raise SystemExit(f"{asset_id}: every part needs exactly one joint")
    missing = [prefix + p for p in parts if prefix + p not in bpy.data.objects]
    if missing:
        raise SystemExit(f"{blend}: objects missing: {missing}")
    verts = {p: [ew.cr.to_roblox(v.co) for v in bpy.data.objects[prefix + p].data.vertices] for p in parts}
    polys = {p: [tuple(q.vertices) for q in bpy.data.objects[prefix + p].data.polygons] for p in parts}
    centre = {p: [(min(v[i] for v in verts[p]) + max(v[i] for v in verts[p])) / 2 for i in range(3)] for p in parts}
    if not centre[front][2] < centre[rear][2]:
        failures.append(f"{asset_id}: forward is not -Z")
    if not centre[left][0] < 0 < centre[right][0]:
        failures.append(f"{asset_id}: left is not -X")
    joints = [(j["name"], short(j["parentPart"]), short(j["childPart"]), tuple(j["positionStuds"]))
              for j in spec["joints"] if j["parentPart"] != "HumanoidRootPart"]
    pivot = Vector(by_child[root_part]["positionStuds"])
    clips = ew.clips_of(clip_set)
    baseline = 0.0
    for name, (duration, fn) in clips.items():
        if only and name not in only:
            continue
        tag = f"{asset_id}/{name}"
        guarded(failures, tag, ew.ground_offsets, joints, verts, root_part, pivot, duration, fn, lift_scale,
                tag if spec["rigKind"] == "Quad" else None, name in ew.LYING.get(clip_set, ()))
        if spec["rigKind"] != "Quad":
            continue
        flat = name in ew.FLAT.get(clip_set, ())
        if name == "idle":
            baseline = ew.lying_report(joints, verts, polys, root_part, pivot, 1.0, lambda t: fn(0.0), samples=1)[2]
            print(f"STANDING {asset_id}: leg inside torso {baseline:.2f}")
        elif flat or name in ew.SITTING.get(clip_set, ()):
            report = ew.lying_report(joints, verts, polys, root_part, pivot, duration, fn)
            failures += lying_failures(tag, flat, report, baseline)
            if clip_set in ew.POSE_KNEE_MAX and flat:
                worst = None
                for i in range(8):
                    u = ew.RESTING[0] + (ew.RESTING[1] - ew.RESTING[0]) * i / 7
                    m = ew.pose_metrics(joints, verts, polys, root_part, pivot, *fn(duration * u))
                    worst = m if worst is None else {k: max(worst[k], m[k]) for k in m}
                failures += pose_failures(tag, clip_set, worst)
    print(f"CHECK RESULT {asset_id}: {len(failures)} failures")
    for f in failures:
        print(f"  - {f}")
    return failures


def main():
    ap = argparse.ArgumentParser(prog="toy_check.py")
    ap.add_argument("--species", required=True)
    ap.add_argument("--blend", required=True)
    ap.add_argument("--spec", default=None)
    ap.add_argument("--clips", default=None, help="comma separated clip names; default all")
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    failures = check_species(a.species, a.blend, a.spec, set(a.clips.split(",")) if a.clips else None)
    if failures:
        raise SystemExit(1)


main()
