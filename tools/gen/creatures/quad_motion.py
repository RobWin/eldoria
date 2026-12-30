"""Clips for the six farm and hub quadrupeds (wolf, pig, sheep, goat, cow, horse): graze, rest, stroll and idle variations.

Pure Python, no bpy, same data model and helpers as wildlife_motion.py (Motor6D.Transform XYZ degrees in Roblox axes,
+X swings a hanging limb forward, a NEGATIVE Neck X lowers the head, negative Knee X flexes, a NEGATIVE Tail1 X lifts the
tail, Tail Y swishes it sideways; a NEGATIVE Jaw X opens the wolf's mouth: run pants, pounce gapes and snaps shut at
the contact, death stays slightly open). Importing this module registers the clips in wildlife_motion.CLIPS (side effect), so
the preview, the export and the checks see them. They are ported to src/shared/Eldoria/WildlifeClips.luau; parity rows come
from wildlife_clips_expected.py.

Clip names: the SampleQuad idle and walk of the game stay (the walk is still the fallback); the new gait is called
"stroll" because wildlife_video.py reserves the name "walk" for the SampleQuad motion. "run" is the wolf's gallop and, for
the five farm species, the short run of a startled tame animal (WildlifeBrain state "startle"). No alert or trot clip
exists for these species, and there is no ear or eye joint: the head moves only with the Neck joint (only the wolf has a
Jaw joint).

What each motion is modelled on (general knowledge of the animals, NOT frame analysis of footage; no video was viewed):
  wolf   graze = nose-down scent tracking (head swings low from side to side, a pause and a quick lift), rest = lying
         curled with the head turned back along the flank, stroll = level-headed padding walk with low tail, shake =
         the whole-body shake dogs and wolves do after resting, lookaround = alert head turn.
  pig    graze = rooting (the head works up and down and sideways close to the ground), rest = lying on the belly with
         the legs tucked, stroll = short quick steps with a nodding, low head, tailswish = the curly tail wags,
         headshake = a brisk shake of the head.
  sheep  graze = head down, pulling and chewing tufts with short pauses to look up, rest = lying with the legs tucked
         and the head up (ruminating), stroll = even steps, head level, headshake = shaking off flies.
  goat   graze = browsing: head down, then reaching up, quick restless pauses, rest = lying with legs tucked, stroll =
         brisk light steps with a raised head, tailswish = short tail flicks, headshake.
  cow    graze = long head-down spells with slow sweeps of the head, rest = lying folded with the head up
         (ruminating), stroll = slow heavy walk with the head swinging low, tailswish = swatting flies.
  horse  graze = head to the ground with the front legs placed apart, rest = standing doze (horses sleep standing:
         the head droops, one hind leg is rested), stroll = long walk with the head nodding in time, tailswish,
         headshake = head toss.

Runs of the farm species: textbook footfall orders of asymmetrical gaits (the gallop and half-bound classes described by
Hildebrand), written down from general knowledge. No video was available or analysed and no source was re-read, so timing,
joint angles and which species gets which order are modelling choices, not measurements. Touch-down order in RUNS:
  horse  transverse gallop, right lead: LH, RH, LF, RF, then one gathered suspension; tail carried high, nodding neck.
  cow    transverse gallop, heavy: long ground contacts, hardly any suspension, low rocking head, raised tail.
  pig    transverse gallop with very short quick strides, low head, a small gathered suspension.
  sheep  half-bound: both hind feet nearly together, then the forefeet one shortly after the other; head level.
  goat   half-bound with a springy push: airborne after the hind push and again after the forefeet; head and tail high.
The strides are far shorter than a real gallop, because a startled animal stays inside its small home circle: one stride has
to fit into the shortest straight leg of the run (WildlifeBrain).
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import wildlife_motion as wm  # noqa: E402
from wildlife_motion import TWO_PI, Clip, add, breathing, keyed, osc, scaled, tail_flick, window, wrap  # noqa: E402,F401

# per species: shoulder height of the front legs (studs; assets/specs, it sets the stride), stance sweep of the leg
SPECIES = {
    "wolf": dict(leg=2.62, amp=24, fold=(52, 56), per=1.0, cycles=3),
    "pig": dict(leg=1.75, amp=21, fold=(48, 52), per=0.8, cycles=4),
    "sheep": dict(leg=1.6, amp=22, fold=(50, 54), per=0.9, cycles=3),
    "goat": dict(leg=1.8, amp=25, fold=(52, 56), per=0.8, cycles=4),
    "cow": dict(leg=2.6, amp=20, fold=(46, 50), per=1.4, cycles=2),
    "horse": dict(leg=3.9, amp=26, fold=(56, 60), per=1.3, cycles=2),
}
# the clips lie down (lowest point is not the head): everything else keeps a foot as the lowest point
FLAT = {"wolf": {"rest"}, "pig": {"rest"}, "sheep": {"rest"}, "goat": {"rest"}, "cow": {"rest"}}  # torso near the ground
LYING = {**FLAT, "wolf": {"rest", "death"}}  # the death collapse is down too, without the belly-flat checks of a rest
# wolf one-shots, seconds: the pounce hits POUNCE_CONTACT into the clip (the client pins it to the server's wind-up); the
# death clip reaches its dead pose at DEATH_HOLD and keeps it up to DEATH_RELEASE (the client clamps at DEATH_HOLD)
POUNCE_DURATION, POUNCE_CONTACT = 0.9, 0.4
DEATH_DURATION, DEATH_HOLD, DEATH_RELEASE = 2.4, 0.6, 1.8
MARKS = {"wolf": {"pounce": POUNCE_CONTACT, "death": DEATH_HOLD}}
RUN_PERIOD, RUN_TRAVEL = 0.5, 8.0  # one gallop stride: seconds and studs
# runs of the startled farm species, one stride per loop. per: seconds, travel: studs, duty: share of the stride a foot is on
# the ground, down: touch-down phases LH RH LF RF, gap: longest share without any foot down, hop: studs of lift in it,
# reach: degrees the swinging leg goes beyond its stance sweep, fold: knee front / hind, pitch: rocking of the body,
# head: base angle, nod: share of the body pitch the neck takes back, tail / wag: base lift and bounce of the tail
RUNS = {
    "pig": dict(per=0.36, travel=2.8, duty=0.38, down=(0.0, 0.12, 0.38, 0.50), gap=0.12, hop=0.22, reach=20, fold=(58, 50),
                pitch=5, head=-10, nod=0.7, tail=-14, wag=8),
    "sheep": dict(per=0.38, travel=2.8, duty=0.34, down=(0.0, 0.04, 0.38, 0.46), gap=0.20, hop=0.38, reach=22, fold=(60, 54),
                  pitch=7, head=-4, nod=0.8, tail=-6, wag=10),
    "goat": dict(per=0.38, travel=3.0, duty=0.30, down=(0.0, 0.03, 0.42, 0.50), gap=0.20, hop=0.55, reach=25, fold=(66, 58),
                 pitch=9, head=6, nod=0.7, tail=-34, wag=8),
    "cow": dict(per=0.50, travel=3.2, duty=0.42, down=(0.0, 0.12, 0.36, 0.50), gap=0.08, hop=0.15, reach=18, fold=(54, 48),
                pitch=5, head=-12, nod=0.4, tail=-40, wag=12),
    "horse": dict(per=0.46, travel=3.4, duty=0.34, down=(0.0, 0.10, 0.32, 0.44), gap=0.22, hop=0.50, reach=24, fold=(70, 58),
                  pitch=5, head=2, nod=1.5, tail=-34, wag=10),
}


def _stroll(sp, head, tail, roll, yaw, nod, state="Wander"):
    """Lateral-sequence walk (LH LF RH RF a quarter cycle apart); the stance leg sweeps +amp..-amp at the speed the
    body travels, so the feet do not slide: one cycle travels 2 * leg * sin(amp) studs."""
    d = SPECIES[sp]
    cyc, per, amp = d["cycles"], d["per"], d["amp"]
    fold_f, fold_b = d["fold"]
    dur = per * cyc
    travel = cyc * 2 * d["leg"] * math.sin(math.radians(amp))
    offs = {"BL": 0.0, "FL": 0.25, "BR": 0.5, "FR": 0.75}
    kmax = {"F": fold_f, "B": fold_b}

    def leg(ph, kmax_):
        if ph < 0.75:
            return amp * (1 - 2 * ph / 0.75), -2.0 * math.sin(math.pi * ph / 0.75)
        s = (ph - 0.75) / 0.25
        e = 0.5 - 0.5 * math.cos(math.pi * s)
        return -amp + 2 * amp * e, -kmax_ * math.sin(math.pi * (1 - (1 - s) ** 1.5))

    def fn(t):
        u = (t / dur) % 1.0 if t < dur else 1.0
        c = (u * cyc) % 1.0
        pose = {j: (0.0, 0.0, 0.0) for j in wm.JOINTS}
        for side in "LR":
            for end, joint_h in (("F", "Shoulder"), ("B", "Hip")):
                ph = (c - offs[end + side]) % 1.0
                hip, knee = leg(ph, kmax[end])
                pose[f"{joint_h}_{end}{side}"] = (hip, 0, 0)
                pose[f"Knee_{end}{side}"] = (min(knee, 0.0), 0, 0)
        p = TWO_PI * c
        pose["Neck"] = (head + nod * math.sin(2 * p + 0.5), yaw * math.sin(p + 0.2), 0)
        pose["Tail1"] = (tail, 8 * math.sin(p), 0)
        pose["Tail2"] = (0, 7 * math.sin(p - 0.9), 0)
        root = {"pitch": 0.8 * math.sin(2 * p + 0.3), "yaw": 1.2 * math.sin(p), "roll": roll * math.sin(p + 0.8),
                "lift": 0.03 * math.sin(2 * p + 1.0)}
        pr, rr = wm._round(pose, root)
        return pr, rr, travel * u
    return fn, dur, travel


def _run():
    """Wolf gallop, one stride per loop: hind legs touch down, then the forelegs (left and right slightly apart).
    u = 0 is gathered (hind legs under the belly, forelegs folded back), u = 0.45 extended (forelegs reaching, hind legs
    pushed out behind). The neck counters the body pitch so the head stays level; the tail streams out behind."""
    def fn(t):
        u = (t / RUN_PERIOD) % 1.0 if t < RUN_PERIOD else 1.0
        pose = {j: (0.0, 0.0, 0.0) for j in wm.JOINTS}
        for side, lead in (("L", 0.04), ("R", -0.04)):
            for hip, knee, peak, mid, amp, fold in (
                    (f"Shoulder_F{side}", f"Knee_F{side}", 0.45, 6.0, 40.0, 85.0),
                    (f"Hip_B{side}", f"Knee_B{side}", 0.0, -8.0, 44.0, 62.0)):
                a = TWO_PI * (u - peak - lead)
                pose[hip] = (mid + amp * math.cos(a), 0, 0)
                pose[knee] = (min(-6.0 - fold * max(0.0, -math.sin(a)) ** 1.3, 0.0), 0, 0)  # folded on the way forward
        pitch = 7.0 * math.sin(TWO_PI * u)
        pose["Neck"] = (-4.0 - 0.85 * pitch, 0, 0)
        pose["Tail1"] = (-24.0 + 7.0 * math.sin(TWO_PI * (u - 0.2)), 0, 0)
        pose["Tail2"] = (-6.0 + 9.0 * math.sin(TWO_PI * (u - 0.38)), 0, 0)
        pose["Jaw"] = (-4.0 - 2.5 * math.sin(TWO_PI * u), 0, 0)  # panting
        lift = 0.45 * max(0.0, math.cos(TWO_PI * (u - 0.93))) ** 2 + 0.2 * max(0.0, math.cos(TWO_PI * (u - 0.43))) ** 2
        pr, rr = wm._round(pose, {"pitch": pitch, "yaw": 0.0, "roll": 0.0, "lift": lift})
        return pr, rr, RUN_TRAVEL * u
    return fn


def _farm_run(sp):
    """One gallop or half-bound stride (RUNS). The stance leg sweeps +amp..-amp at the speed the body travels, so a planted
    foot does not slide; the swinging leg follows through behind, folds and reaches ahead. The shoulders and hips take the
    body pitch back, so it does not move the feet. The lift is ballistic: only while no foot is on the ground."""
    d, leg = RUNS[sp], SPECIES[sp]["leg"]
    duty, reach = d["duty"], d["reach"]
    amp = math.degrees(math.asin(d["travel"] * duty / (2 * leg)))
    feet = (("Hip_BL", "Knee_BL", 1), ("Hip_BR", "Knee_BR", 1), ("Shoulder_FL", "Knee_FL", 0), ("Shoulder_FR", "Knee_FR", 0))

    def fn(t):
        u = (t / d["per"]) % 1.0
        pitch = d["pitch"] * math.cos(TWO_PI * (u - 0.18))
        pose = {j: (0.0, 0.0, 0.0) for j in wm.JOINTS}
        since = until = 1.0  # strides since the last lift-off and until the next touch-down; since < 0: a foot is down
        for down, (hip, knee, end) in zip(d["down"], feet):
            ph = (u - down) % 1.0
            since, until = min(since, ph - duty), min(until, 1.0 - ph)
            if ph < duty:
                a, k = amp * (1 - 2 * ph / duty), -4.0 * math.sin(math.pi * ph / duty)
            else:
                s = (ph - duty) / (1 - duty)
                a = -amp * math.cos(math.pi * s) - reach * math.sin(TWO_PI * s)
                k = -d["fold"][end] * math.sin(math.pi * (1 - (1 - s) ** 1.5))
            pose[hip] = (a - pitch, 0, 0)
            pose[knee] = (min(k, 0.0), 0, 0)
        pose["Neck"] = (d["head"] - d["nod"] * pitch, 0, 0)
        pose["Tail1"] = (d["tail"] + d["wag"] * math.sin(TWO_PI * (u - 0.3)), 0, 0)
        pose["Tail2"] = (0.8 * d["wag"] * math.sin(TWO_PI * (u - 0.48)), 0, 0)
        lift = 4 * d["hop"] * max(since, 0.0) * until / d["gap"] ** 2
        pr, rr = wm._round(pose, {"pitch": pitch, "yaw": 0.0, "roll": 0.0, "lift": lift})
        return pr, rr, d["travel"] * (u if t < d["per"] else 1.0)
    return fn


def _pounce():
    """Crouch, spring with the forelegs reaching and the head forward, hit, land, recover. No forward travel."""
    crouch = {"Shoulder_F": 26, "Knee_F": -62, "Hip_B": 30, "Knee_B": -66, "Neck": (-16, 0, 0), "Tail1": (6, 0, 0),
              "Jaw": -8}
    spring = {"Shoulder_F": 46, "Knee_F": -58, "Hip_B": -46, "Knee_B": -6, "Neck": (-14, 0, 0), "Tail1": (-28, 0, 0),
              "Tail2": (-8, 0, 0), "Jaw": -30}  # mouth open, shut again in "hit" (the contact)
    hit = {"Shoulder_F": 68, "Knee_F": -8, "Hip_B": -34, "Knee_B": -30, "Neck": (-10, 0, 0), "Tail1": (-34, 0, 0),
           "Tail2": (-12, 0, 0)}
    land = {"Shoulder_F": 22, "Knee_F": -46, "Hip_B": 14, "Knee_B": -34, "Neck": (-18, 0, 0), "Tail1": (-14, 0, 0)}
    back = {"Shoulder_F": 6, "Knee_F": -16, "Hip_B": 6, "Knee_B": -14, "Neck": (-4, 0, 0), "Tail1": (-4, 0, 0)}
    return keyed(POUNCE_DURATION, [
        (0.0, {}, {}), (0.14, crouch, {"pitch": -4}), (0.27, spring, {"pitch": 15, "lift": 0.55}),
        (POUNCE_CONTACT, hit, {"pitch": 3, "lift": 0.6}), (0.54, land, {"pitch": -10}), (0.72, back, {"pitch": -2}),
    ])


def _death():
    """The legs buckle (front first), the head drops, the tail goes limp; the dead pose is held, then the clip returns
    to the start like every clip (the game clamps at DEATH_HOLD). No roll here: the server rolls the corpse onto its
    side (FigureLibrary.topple), so the legs end stretched loosely to the front and back, not folded under the body."""
    buckle = {"Shoulder_F": 20, "Knee_F": -84, "Hip_B": 8, "Knee_B": -18, "Neck": (8, 0, 0), "Tail1": (-4, 0, 0)}
    sag = {"Shoulder_F": 50, "Knee_F": -60, "Hip_B": 34, "Knee_B": -80, "Neck": (-14, 4, 0), "Tail1": (-22, 0, 0), "Tail2": (-16, 0, 0),
           "Jaw": -7}
    dead = {"Shoulder_FL": 68, "Shoulder_FR": 50, "Knee_FL": -6, "Knee_FR": -30, "Hip_BL": -62, "Hip_BR": -44,
            "Knee_BL": -8, "Knee_BR": -22, "Neck": (-40, 10, 0), "Tail1": (-26, 6, 0), "Tail2": (-22, 6, 0),
            "Jaw": -10}
    half = {k: (tuple(0.45 * x for x in v) if isinstance(v, tuple) else 0.45 * v) for k, v in dead.items()}
    return keyed(DEATH_DURATION, [
        (0.0, {}, {}), (0.18, buckle, {"pitch": -9}), (0.38, sag, {"pitch": 2}), (DEATH_HOLD, dead, {"pitch": 2}),
        (DEATH_RELEASE, dead, {"pitch": 2}), (2.1, half, {}),
    ])


def _graze(dur, down, sweeps, lift_look=(8, 30), front=None, pitch=-6):
    """Head down with `sweeps` = [(seconds, neck (x, y, z))] while down, then a lift to look around and down again."""
    dn = dict(front or {})
    keys = [(0.0, {}, {})]
    t0 = dur * 0.12
    keys.append((t0, {**dn, "Neck": down}, {"pitch": pitch}))
    for sec, neck in sweeps:
        keys.append((sec, {**dn, "Neck": neck}, {"pitch": pitch}))
    look = dur * 0.72
    keys.append((look, {"Neck": (lift_look[0], lift_look[1], 3), "Shoulder_F": 2}, {"yaw": 2}))
    keys.append((look + dur * 0.1, {"Neck": (lift_look[0], -lift_look[1], -3), "Shoulder_F": 2}, {"yaw": -2}))
    keys.append((dur * 0.92, {**dn, "Neck": (down[0] * 0.55, 0, 0)}, {"pitch": pitch * 0.5}))
    return keys


# finished lie per species: duration, (Shoulder_F, Knee_F), (Hip_B, Knee_B), the three resting neck poses, tail layer
# and a fixed tail pose; the folds come from a sweep against the meshes (no leg above the back, belly on the ground)
LIES = {
    "wolf": dict(dur=12.0, fold=((88, -88), (75, 0)), kneel=(-30.0, -50.0), necks=((-10, 0, 0), (-4, 40, 4), (-8, 62, 6)),
                 tail=(6, 5, 3), tail_pose={"Tail1": (-30, 40, 0)}),
    "pig": dict(dur=12.0, fold=((50, -150), (70, -10)), necks=((-10, 0, 0), (-14, 20, 2), (-8, 36, 3)), tail=(14, 10, 3)),
    "sheep": dict(dur=12.0, fold=((50, -135), (78, -20)), necks=((6, 0, 0), (4, 22, 2), (2, -26, -2)), tail=(4, 3, 2)),
    "goat": dict(dur=12.0, fold=((74, -176), (84, 0)), necks=((6, 0, 0), (4, 30, 3), (4, -34, -3)), tail=(6, 5, 3)),
    "cow": dict(dur=14.0, fold=((40, -130), (80, -40)), necks=((8, 0, 0), (6, 24, 2), (4, -28, -2)), tail=(5, 4, 2),
                tail_pose={"Tail1": (-30, 0, 0)}),
}
# root pitch per lie stage (wm.LIE_STAGE_NAMES), solved against the meshes by solve_lie_pitch.py
LIE_PITCH = {
    "wolf": {"m0": 0.5, "k1": 0.1, "m1": -0.3, "k2": -1.1, "m2": -8.9, "front": -17.4, "m3": -17.0, "half": -17.1, "m4": -12.3, "m5": -13.8, "rise": -17.4, "m6": -17.1},
    "pig": {"m0": -0.7, "k1": -3.5, "m1": -10.1, "k2": -10.3, "m2": -12.0, "front": -14.3, "m3": -15.9, "half": -15.8, "m4": -12.5, "m5": -13.5, "rise": -16.0, "m6": -15.7},
    "sheep": {"m0": -0.9, "k1": -4.2, "m1": -11.6, "k2": -11.9, "m2": -13.6, "front": -16.3, "m3": -18.1, "half": -17.4, "m4": -13.3, "m5": -14.6, "rise": -17.8, "m6": -17.8},
    "goat": {"m0": 0.4, "k1": -3.6, "m1": -16.6, "k2": -17.8, "m2": -21.0, "front": -25.9, "m3": -29.2, "half": -29.7, "m4": -23.0, "m5": -25.5, "rise": -29.6, "m6": -28.8},
    "cow": {"m0": -0.2, "k1": -3.5, "m1": -11.6, "k2": -11.5, "m2": -12.7, "front": -14.6, "m3": -15.3, "half": -14.3, "m4": -10.7, "m5": -11.6, "rise": -14.4, "m6": -15.1},
}


def _lie(sp):
    d = LIES[sp]
    return wm.lie_clip(d["dur"], *d["fold"], d["necks"], LIE_PITCH[sp], d["tail"], tail_pose=d.get("tail_pose"),
                       kneel=d.get("kneel", (-60.0, -130.0)))


def _look(dur, a, b):
    k = [(0.0, {}, {}), (dur * 0.30, {"Neck": (3, a, 3)}, {"yaw": 3}), (dur * 0.62, {"Neck": (2, -b, -3)}, {"yaw": -3}),
         (dur * 0.88, {"Neck": (0, 0, 0)}, {})]
    return keyed(dur, k, layers=[wm.breathing(1.0, 0.012, 2), tail_flick(8, 6, 1)])


def _swish(dur, a1, a2, cycles, lift=-8):
    def fn(t):
        u = (t / dur) % 1.0
        w = window(u, 0.1, 0.9, 0.15)
        pose = {j: (0.0, 0.0, 0.0) for j in wm.JOINTS}
        pose["Tail1"] = (lift * w, a1 * w * osc(u, cycles), 0)
        pose["Tail2"] = (0, a2 * w * osc(u, cycles, -0.15), 0)
        pose["Neck"] = (0, 4 * w * osc(u, 1), 0)
        root = {"pitch": 0.0, "yaw": 1.5 * w * osc(u, cycles, 0.25), "roll": 0.0, "lift": 0.0}
        pr, rr = wm._round(pose, root)
        return pr, rr, 0.0
    return fn


def _headshake(dur, x, y, z, cycles, body=0.0):
    def fn(t):
        u = (t / dur) % 1.0
        w = window(u, 0.12, 0.88, 0.14)
        pose = {j: (0.0, 0.0, 0.0) for j in wm.JOINTS}
        pose["Neck"] = (x * w * osc(u, cycles, 0.25), y * w * osc(u, cycles), z * w * osc(u, cycles, 0.25))
        pose["Tail1"] = (0, 6 * w * osc(u, cycles, 0.3), 0)
        root = {"pitch": 0.0, "yaw": body * w * osc(u, cycles, 0.5), "roll": 0.0, "lift": 0.0}
        pr, rr = wm._round(pose, root)
        return pr, rr, 0.0
    return fn


def _body_shake(dur, cycles):
    def fn(t):
        u = (t / dur) % 1.0
        w = window(u, 0.12, 0.88, 0.14)
        pose = {j: (0.0, 0.0, 0.0) for j in wm.JOINTS}
        pose["Neck"] = (-4 * w, 20 * w * osc(u, cycles), 4 * w * osc(u, cycles, 0.25))
        pose["Tail1"] = (-8 * w, 22 * w * osc(u, cycles, 0.5), 0)
        pose["Tail2"] = (0, 16 * w * osc(u, cycles, 0.4), 0)
        pose["Shoulder_FL"] = (3 * w * osc(u, cycles, 0.5), 0, 0)
        pose["Shoulder_FR"] = (-3 * w * osc(u, cycles, 0.5), 0, 0)
        root = {"pitch": 0.0, "yaw": 5 * w * osc(u, cycles, 0.5), "roll": 3.5 * w * osc(u, cycles, 0.25), "lift": 0.0}
        pr, rr = wm._round(pose, root)
        return pr, rr, 0.0
    return fn


def _doze(dur):
    """Standing doze: the head droops and nods very slowly, one hind leg is rested on the toe, slow breathing."""
    k = [(0.0, {}, {}),
         (dur * 0.18, {"Neck": (-26, 6, 0), "Hip_BR": 7, "Knee_BR": -26}, {"pitch": -2, "roll": 1.2}),
         (dur * 0.40, {"Neck": (-34, 8, 0), "Hip_BR": 8, "Knee_BR": -30}, {"pitch": -3, "roll": 1.5}),
         (dur * 0.58, {"Neck": (-28, 4, 0), "Hip_BR": 8, "Knee_BR": -30}, {"pitch": -2, "roll": 1.5}),
         (dur * 0.74, {"Neck": (-36, 8, 0), "Hip_BR": 8, "Knee_BR": -30}, {"pitch": -3, "roll": 1.5}),
         (dur * 0.88, {"Neck": (-14, 0, 0), "Hip_BR": 3, "Knee_BR": -10}, {"pitch": -1})]
    return keyed(dur, k, layers=[wm.breathing(0.8, 0.012, 3), tail_flick(10, 8, 2)])


def _clip(sp, name, state, dur, desc, fn, snap, travel=0.0, view="three-quarter", head=0.8):
    return Clip(name, sp, state, dur, desc, fn, snap, travel, view, head)


def build():
    out = {}

    def put(sp, name, state, dur, desc, fn, snap=False, travel=0.0, view="three-quarter", head=0.8):
        out.setdefault(sp, {})[name] = _clip(sp, name, state, dur, desc, fn, snap, travel, view, head)

    def stroll(sp, **kw):
        fn, dur, travel = _stroll(sp, **kw)
        put(sp, "stroll", "Wander", dur, f"{sp} walk: lateral sequence, feet planted", fn, False, travel, "side", 0.6)

    def run(sp, desc):
        put(sp, "run", "Flee", RUNS[sp]["per"], desc, _farm_run(sp), True, RUNS[sp]["travel"], "side", 0.8)

    # ----------------------------------------------------------------------------------------------- wolf
    sw = [(1.5, (-52, 14, 0)), (2.3, (-48, -16, 0)), (3.2, (-54, 10, 0)), (3.8, (-46, -8, 0)), (4.4, (-52, 0, 0))]
    put("wolf", "graze", "Idle", 6.0, "sniff the ground, head swinging low", keyed(6.0, [
        (t, {"Neck": n, "Tail1": (10, 0, 0)}, {"pitch": -3}) for t, n in [(0.0, (0, 0, 0))] + sw
    ] + [(5.1, {"Neck": (6, 20, 2), "Tail1": (6, 0, 0)}, {"yaw": 2}), (5.6, {"Neck": (-24, 0, 0)}, {"pitch": -1})],
        layers=[wm.breathing(1.0, 0.012, 3), tail_flick(8, 6, 3)]), False, 0.0, "three-quarter", 0.6)
    put("wolf", "rest", "Idle", 12.0, "lie curled, head turned back along the flank, rise",
        _lie("wolf"),
        True)
    put("wolf", "lookaround", "Idle", 2.5, "alert head turn left and right", _look(2.5, 40, 38))
    put("wolf", "shake", "Idle", 2.0, "body shake", _body_shake(2.0, 10))
    stroll("wolf", head=-8, tail=8, roll=1.6, yaw=3, nod=2)
    put("wolf", "run", "Flee", RUN_PERIOD, "gallop: gathered and extended, head level, tail streaming", _run(), True,
        RUN_TRAVEL, "side", 0.8)
    put("wolf", "pounce", "Idle", POUNCE_DURATION, "attack: crouch, spring, hit, land", _pounce(), True, 0.0, "side", 1.2)
    put("wolf", "death", "Idle", DEATH_DURATION, "collapse, hold the dead pose, return", _death(), True, 0.0,
        "three-quarter", 0.6)
    # ------------------------------------------------------------------------------------------------ pig
    sw = [(1.2, (-44, 18, 0)), (1.8, (-38, -14, 0)), (2.4, (-46, 12, 0)), (3.0, (-40, -16, 0)), (3.6, (-46, 6, 0)),
          (4.2, (-38, -6, 0))]
    put("pig", "graze", "Idle", 6.0, "root in the ground: head works up, down and sideways", keyed(6.0, [
        (t, {"Neck": n}, {"pitch": -3}) for t, n in [(0.0, (0, 0, 0))] + sw
    ] + [(5.0, {"Neck": (8, 24, 2)}, {"yaw": 2}), (5.6, {"Neck": (-20, 0, 0)}, {"pitch": -1})],
        layers=[wm.breathing(1.0, 0.012, 3), tail_flick(14, 10, 4)]), False, 0.0, "three-quarter", 0.6)
    put("pig", "rest", "Idle", 12.0, "lie on the belly, head on the ground, rise",
        _lie("pig"), True)
    put("pig", "tailswish", "Idle", 2.0, "the curly tail wags", _swish(2.0, 30, 22, 6, lift=-10))
    put("pig", "headshake", "Idle", 1.5, "brisk head shake", _headshake(1.5, 4, 22, 5, 8, 3))
    stroll("pig", head=-14, tail=-6, roll=2.2, yaw=4, nod=5)
    run("pig", "startled: quick low gallop")
    # ----------------------------------------------------------------------------------------------- sheep
    sw = [(1.3, (-58, 8, 0)), (1.9, (-52, -6, 0)), (2.6, (-60, 6, 0)), (3.2, (-50, 0, 0)), (3.9, (-60, -4, 0))]
    put("sheep", "graze", "Idle", 6.0, "head down, pulling and chewing tufts, a look up", keyed(6.0, [
        (t, {"Neck": n, "Shoulder_FL": 6}, {"pitch": -5}) for t, n in [(0.0, (0, 0, 0))] + sw
    ] + [(4.7, {"Neck": (6, 26, 2)}, {"yaw": 2}), (5.4, {"Neck": (-26, 0, 0)}, {"pitch": -2})],
        layers=[wm.breathing(1.0, 0.012, 3), tail_flick(6, 4, 3)]), False, 0.0, "three-quarter", 0.6)
    put("sheep", "rest", "Idle", 12.0, "lie with the legs tucked, head up, chewing the cud, rise",
        _lie("sheep"), True)
    put("sheep", "headshake", "Idle", 1.5, "shake the head", _headshake(1.5, 3, 20, 6, 7, 2))
    put("sheep", "lookaround", "Idle", 2.5, "look left and right", _look(2.5, 38, 34))
    stroll("sheep", head=-6, tail=0, roll=1.2, yaw=3, nod=3)
    run("sheep", "startled: half-bound, hind feet together")
    # ------------------------------------------------------------------------------------------------ goat
    sw = [(1.0, (-56, 10, 0)), (1.5, (-24, 6, 0)), (2.0, (-56, -10, 0)), (2.6, (-50, 0, 0)), (3.2, (-30, 14, 0)),
          (3.8, (-56, 0, 0))]
    put("goat", "graze", "Idle", 6.0, "browse: head down, reach up, down again", keyed(6.0, [
        (t, {"Neck": n}, {"pitch": -4}) for t, n in [(0.0, (0, 0, 0))] + sw
    ] + [(4.7, {"Neck": (10, 28, 2)}, {"yaw": 2}), (5.4, {"Neck": (-26, 0, 0)}, {"pitch": -2})],
        layers=[wm.breathing(1.0, 0.012, 3), tail_flick(14, 10, 5)]), False, 0.0, "three-quarter", 0.6)
    put("goat", "rest", "Idle", 12.0, "lie with the legs tucked, head up, look around, rise",
        _lie("goat"), True)
    put("goat", "headshake", "Idle", 1.5, "quick head shake", _headshake(1.5, 4, 24, 6, 9, 2))
    put("goat", "tailswish", "Idle", 1.5, "short tail flicks", _swish(1.5, 26, 18, 5, lift=-14))
    stroll("goat", head=4, tail=-12, roll=1.6, yaw=4, nod=3)
    run("goat", "startled: springy half-bound")
    # ------------------------------------------------------------------------------------------------- cow
    sw = [(1.8, (-60, 10, 0)), (3.0, (-56, -12, 0)), (4.2, (-62, 8, 0)), (5.2, (-56, -6, 0)), (6.2, (-60, 4, 0))]
    put("cow", "graze", "Idle", 8.0, "long spells with the head down, slow sweeps", keyed(8.0, [
        (t, {"Neck": n}, {"pitch": -5}) for t, n in [(0.0, (0, 0, 0))] + sw
    ] + [(6.6, {"Neck": (8, 22, 2)}, {"yaw": 2}), (7.3, {"Neck": (-26, 0, 0)}, {"pitch": -2})],
        layers=[wm.breathing(0.8, 0.012, 3), tail_flick(8, 6, 4)]), False, 0.0, "three-quarter", 0.8)
    put("cow", "rest", "Idle", 14.0, "fold down, head up chewing the cud, rise",
        _lie("cow"), True,
        view="three-quarter", head=0.8)
    put("cow", "tailswish", "Idle", 2.5, "swat flies with the tail", _swish(2.5, 34, 26, 4, lift=-6))
    put("cow", "headshake", "Idle", 1.8, "shake the head", _headshake(1.8, 3, 18, 5, 6, 1.5))
    stroll("cow", head=-10, tail=-4, roll=1.0, yaw=7, nod=3)
    run("cow", "startled: heavy gallop, tail up")
    # ----------------------------------------------------------------------------------------------- horse
    sw = [(1.6, (-60, 8, 0)), (2.8, (-56, -8, 0)), (4.0, (-62, 6, 0)), (5.0, (-56, 0, 0))]
    put("horse", "graze", "Idle", 7.0, "head to the ground, front legs apart, ripping grass", keyed(7.0, [
        (t, {"Neck": n, "Shoulder_FL": 10, "Shoulder_FR": -4}, {"pitch": -5}) for t, n in [(0.0, (0, 0, 0))] + sw
    ] + [(5.6, {"Neck": (8, 24, 2)}, {"yaw": 2}), (6.3, {"Neck": (-26, 0, 0)}, {"pitch": -2})],
        layers=[wm.breathing(0.8, 0.012, 3), tail_flick(12, 9, 4)]), False, 0.0, "three-quarter", 0.8)
    put("horse", "rest", "Idle", 10.0, "standing doze: head droops, hind leg rested", _doze(10.0), False)
    put("horse", "tailswish", "Idle", 2.5, "swish the tail", _swish(2.5, 36, 28, 4, lift=-6))
    put("horse", "headshake", "Idle", 1.8, "head toss", _headshake(1.8, 10, 12, 4, 5, 1))
    stroll("horse", head=-4, tail=-6, roll=1.0, yaw=3, nod=7)
    run("horse", "startled: transverse gallop, tail high")
    return out


CLIPS = build()
# clips the game plays per species (the SampleQuad idle and walk are added by the callers), for the parity generator
GAME_SETS = {name.capitalize(): (name, ["graze", "rest", "stroll", *[c for c in CLIPS[name]
             if c not in ("graze", "rest", "stroll")]]) for name in CLIPS}
IDLE_VARIATIONS = {sp: [c for c in byname if c not in ("graze", "rest", "stroll", "run", "pounce", "death")]
                   for sp, byname in CLIPS.items()}
wm.CLIPS.update(CLIPS)
