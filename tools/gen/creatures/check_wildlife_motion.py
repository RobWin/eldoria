"""bpy-free checks for wildlife_motion.py and bird_motion.py: `py -I tools/gen/creatures/check_wildlife_motion.py` (exit 1 on failure).

Checks per clip (deer, rabbit, roe deer, the six quad species of quad_motion.py and the birds): finite values, known joints (equal to the joint names in assets/specs/creatures-*-v1.json),
knees flex only (X <= 0, no Y/Z), loop closure (value and step at the wrap), travel a multiple of the 4-stud
ground stripe period and monotone, state is Idle/Wander/Flee, angles bounded. Preview-only motion; the game's
idle limits (Neck y = 0, |x| <= 3) are not affected because nothing here is game code.
"""
import json
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bird_motion as bm  # noqa: E402
import quad_motion as qm  # noqa: E402
import wildlife_motion as wm  # noqa: E402

REPO = HERE.parents[2]
STEP = 1.0 / 48
KNEES = ("Knee_FL", "Knee_FR", "Knee_BL", "Knee_BR")
MAX_ANGLE = 160.0
MAX_KNEE_F = 176.0  # only the foreleg knee: a lying deer folds it fully (Knee_F -175)
MAX_STEP = 30.0  # degrees per 1/48 s on any joint axis (fastest: the 14-cycle shake)


def vec(pose, root):
    return [c for j in pose for c in pose[j]] + [root[k] for k in wm.ROOT_KEYS]


def check(clips, spec_joints, errors, joints=tuple(wm.JOINTS), hinges=KNEES, stripes=True):
    for sp, byname in clips.items():
        want = {j for j in spec_joints[sp] if j != "Root"}
        if want != set(joints):
            errors.append(f"{sp}: spec joints differ from the clip joints")
        for name, c in byname.items():
            tag = f"{sp}/{name}"
            if c.state not in ("Idle", "Wander", "Flee"):
                errors.append(f"{tag}: state {c.state}")
            n = round(c.duration / STEP)
            prev, steps, dists = None, [], []
            first = None
            for i in range(n + 1):
                pose, root, dist = c.sample(i * STEP if i < n else c.duration)
                if set(pose) != set(joints):
                    errors.append(f"{tag}: unknown or missing joints {set(pose) ^ set(joints)}")
                    break
                v = vec(pose, root)
                if not all(math.isfinite(x) for x in v + [dist]):
                    errors.append(f"{tag}: non-finite at {i}")
                    break
                limits = {k: MAX_KNEE_F if k in ("Knee_FL", "Knee_FR") else MAX_ANGLE for k in joints}
                if any(abs(x) > limits[j] for j in joints for x in pose[j]) or max(abs(root[k]) for k in root) > MAX_ANGLE:
                    errors.append(f"{tag}: angle above its limit ({MAX_ANGLE}, Knee_F {MAX_KNEE_F}) at {i}")
                for kn in hinges:
                    x, y, z = pose[kn]
                    if x > 1e-6 or y != 0 or z != 0:
                        errors.append(f"{tag}: {kn} {pose[kn]} at {i}")
                        break
                if first is None:
                    first = v
                if prev is not None and i < n:
                    steps.append(max(abs(a - b) for a, b in zip(v[:-1], prev[:-1])))
                prev = v
                dists.append(dist)
            else:
                last_step = max(abs(a - b) for a, b in zip(first[:-1], prev[:-1]))  # t = duration vs t = 0
                if last_step > 1e-3:
                    errors.append(f"{tag}: loop does not close ({last_step:.4f} deg between end and start)")
                if steps and max(steps) > MAX_STEP:
                    errors.append(f"{tag}: step {max(steps):.1f} deg per 1/48 s")
                # wrap step: last sample before the end to the first sample must not exceed the inner maximum
                before_end = vec(*c.sample(c.duration - STEP)[:2])
                wrap = max(abs(a - b) for a, b in zip(first[:-1], before_end[:-1]))
                if wrap > 1.25 * max(steps) + 0.5:
                    errors.append(f"{tag}: jump at the wrap ({wrap:.1f} deg vs max inner step {max(steps):.1f})")
                if c.travel:
                    if stripes and c.travel % wm.STRIPE_PERIOD:
                        errors.append(f"{tag}: travel {c.travel} not a multiple of {wm.STRIPE_PERIOD}")
                    if abs(dists[-1] - dists[0] - c.travel) > 1e-6:
                        errors.append(f"{tag}: travelled {dists[-1] - dists[0]} != {c.travel}")
                    if any(b < a - 1e-9 for a, b in zip(dists, dists[1:])):
                        errors.append(f"{tag}: distance goes backwards")
                    if c.state == "Idle":
                        errors.append(f"{tag}: travelling clip in state Idle")
                elif max(dists) != 0:
                    errors.append(f"{tag}: moves but travel is 0")


def main():
    spec_joints = {}
    for sp in ("deer", "rabbit", "roedeer", *qm.CLIPS, *bm.CLIPS):
        p = REPO / "assets/specs" / f"creatures-{sp}-v1.json"
        if p.exists():
            spec_joints[sp] = [j["name"] for j in json.loads(p.read_text(encoding="utf-8"))["joints"]]
    clips = {sp: c for sp, c in wm.CLIPS.items() if sp in spec_joints and sp not in qm.CLIPS}
    errors = []
    check(clips, spec_joints, errors)
    # the new strolls travel what their stance sweep covers (feet planted), not a multiple of the 4-stud ground stripe
    check({sp: c for sp, c in wm.CLIPS.items() if sp in qm.CLIPS}, spec_joints, errors, stripes=False)
    clips = {**clips, **{sp: wm.CLIPS[sp] for sp in qm.CLIPS}}
    missing = {sp for sp in (*qm.CLIPS, "deer", "rabbit", "roedeer") if sp not in spec_joints}
    errors += [f"{sp}: no spec, clips not checked" for sp in sorted(missing)]
    check(bm.CLIPS, spec_joints, errors, bm.JOINTS, ("Ankle_L", "Ankle_R"), stripes=False)
    for e in errors:
        print("FAIL", e)
    total = sum(len(c) for c in [*clips.values(), *bm.CLIPS.values()])
    print(f"{total} clips checked, {len(errors)} errors")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
