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
        own = set(joints) if sp == "wolf" else set(joints) - {"Jaw"}  # only the wolf has a jaw
        if want != own:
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
                if sp != "wolf" and tuple(pose.get("Jaw", (0, 0, 0))) != (0, 0, 0):
                    errors.append(f"{tag}: Jaw {pose['Jaw']} on a species without a jaw")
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


def check_wolf_actions(clips, errors):
    """Run, pounce and death of the wolf do what their names say (quad_motion.py)."""
    def need(ok, what):
        if not ok:
            errors.append(f"wolf/{what}")

    def poses(c, a=0.0, b=None, n=96):
        b = c.duration if b is None else b
        return [c.sample(a + (b - a) * i / n)[:2] for i in range(n + 1)]

    def fore(p):
        return min(p["Shoulder_FL"][0], p["Shoulder_FR"][0]), max(p["Shoulder_FL"][0], p["Shoulder_FR"][0])

    def hind(p):
        return min(p["Hip_BL"][0], p["Hip_BR"][0]), max(p["Hip_BL"][0], p["Hip_BR"][0])

    def stands(c, t):
        pose, root, _ = c.sample(t)
        return all(x == 0 for v in pose.values() for x in v) and all(v == 0 for v in root.values())

    run = clips["run"]
    s = poses(run)
    need(run.travel > 0 and run.state == "Flee", "run: travels as flight")
    need(any(fore(p)[0] > 30 and hind(p)[1] < -25 for p, _ in s), "run: no extended phase")
    need(any(fore(p)[1] < -20 and hind(p)[0] > 20 for p, _ in s), "run: no gathered phase")
    pitch = [r["pitch"] for _, r in s]
    head = [r["pitch"] + p["Neck"][0] for p, r in s]
    need(max(pitch) - min(pitch) > 8, "run: the body does not pitch")
    need(max(head) - min(head) < 0.3 * (max(pitch) - min(pitch)), "run: the head is not level")
    need(all(p["Tail1"][0] < -10 for p, _ in s), "run: the tail does not stream")
    need(min(r["lift"] for _, r in s) >= 0 and max(r["lift"] for _, r in s) > 0.3, "run: no suspension")

    for name, c in clips.items():
        jaw = [p["Jaw"] for p, _ in poses(c, n=192)]
        need(all(-40 <= x <= 0 and y == 0 and z == 0 for x, y, z in jaw), f"{name}: jaw out of range")
        if name not in ("run", "pounce", "death"):
            need(all(x == 0 for x, _, _ in jaw), f"{name}: the jaw moves")
    need(any(p["Jaw"][0] < -3 for p, _ in s), "run: the mouth does not open")

    pounce = clips["pounce"]
    hit, hit_root, _ = pounce.sample(qm.POUNCE_CONTACT)
    need(min(p["Jaw"][0] for p, _ in poses(pounce, 0.2, qm.POUNCE_CONTACT)) <= -20, "pounce: mouth not open in the spring")
    need(hit["Jaw"][0] == 0, "pounce: mouth not shut at contact")
    need(0 < qm.POUNCE_CONTACT < pounce.duration and pounce.travel == 0, "pounce: contact time or travel")
    need(fore(hit)[0] > 45 and hit_root["lift"] > 0.2, "pounce: forelegs not reaching in the air at contact")
    need(any(max(p[k][0] for k in KNEES) < -40 and r["lift"] <= 0 for p, r in poses(pounce, 0.0, 0.2)), "pounce: no crouch")
    need(all(r["yaw"] == 0 and r["roll"] == 0 for _, r in poses(pounce)), "pounce: root moves beyond lift and pitch")
    need(stands(pounce, 0.0) and stands(pounce, pounce.duration), "pounce: does not start and end standing")

    death = clips["death"]
    dead = death.sample(qm.DEATH_HOLD)[:2]
    need(0.4 <= qm.DEATH_HOLD <= 0.8 and death.travel == 0, "death: hold time or travel")
    need(all(x == dead for x in poses(death, qm.DEATH_HOLD, qm.DEATH_RELEASE)), "death: the dead pose is not held")
    need(death.sample(qm.DEATH_HOLD - 0.1)[:2] != dead, "death: held before the hold time")
    need(-12 <= dead[0]["Jaw"][0] <= -8, "death: mouth not held slightly open")
    need(dead[0]["Neck"][0] < -20, "death: head not dropped")
    # the legs give way, one end forward and one back (the export checks the meshes against the ground)
    need(fore(dead[0])[0] > 40 and hind(dead[0])[1] < -40, "death: the legs do not give way")
    need(all(r["roll"] == 0 for _, r in poses(death)), "death: rolls (the server does that)")
    need(stands(death, 0.0) and stands(death, death.duration), "death: does not close standing")


def check_startled_runs(errors):
    """Runs of the startled farm animals: a planted foot moves back as fast as the body travels, the lift is only there while
    no foot is down, the hind pair lands before the fore pair (RUNS of quad_motion.py and bird_motion.py)."""
    for sp in (*qm.RUNS, *bm.RUNS):
        bird = sp in bm.RUNS
        d = (bm.RUNS if bird else qm.RUNS)[sp]
        c = (bm.CLIPS if bird else qm.CLIPS)[sp]["run"]
        leg = bm.LEG[sp] if bird else qm.SPECIES[sp]["leg"]
        feet = ({"Hip_L": 0.0, "Hip_R": 0.5} if bird
                else dict(zip(("Hip_BL", "Hip_BR", "Shoulder_FL", "Shoulder_FR"), d["down"])))
        n, air = 200, 0.0
        for i in range(n):
            u = i / n
            pose, root, _ = c.sample(u * c.duration)
            planted = False
            for hip, down in feet.items():
                ph = (u - down) % 1.0
                if ph > d["duty"]:
                    continue
                planted = True
                foot = leg * math.sin(math.radians(pose[hip][0] + root["pitch"]))  # studs in front of the joint
                if abs(foot - c.travel * (d["duty"] / 2 - ph)) > 0.05 * c.travel:
                    errors.append(f"{sp}/run: {hip} slides at {u:.3f}")
            air = max(air, root["lift"])
            if planted and root["lift"] > 1e-6:
                errors.append(f"{sp}/run: lifted at {u:.3f} with a foot down")
        if air <= 0.02:
            errors.append(f"{sp}/run: no suspension")
        if not bird and (list(d["down"]) != sorted(d["down"]) or d["down"][1] - d["down"][0] >= d["down"][2] - d["down"][1]):
            errors.append(f"{sp}/run: not a gallop or half-bound order (hind pair, then fore pair)")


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
    check_wolf_actions(wm.CLIPS["wolf"], errors)
    check_startled_runs(errors)
    for e in errors:
        print("FAIL", e)
    total = sum(len(c) for c in [*clips.values(), *bm.CLIPS.values()])
    print(f"{total} clips checked, {len(errors)} errors")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
