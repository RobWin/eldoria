"""Bird motion clips for the farm birds (pure Python, no bpy): idle, walk, peck, flap, run.

Same data model as wildlife_motion.py: looping functions of time, Motor6D.Transform XYZ degrees in Roblox axes (+X
swings a hanging leg forward, negative Neck X lowers the head, negative Ankle X folds the foot back, Wing_R opens with
+Y/+Z and Wing_L mirrored). A body pitch is cancelled in the hips, so the legs stay upright. Ported to
src/shared/Eldoria/WildlifeClips.luau (parity test: tests/shared/WildlifeFarmClipsExpected.luau). Not verified in Studio.

"run" is the short scurry of a startled bird (WildlifeBrain state "startle"): alternating steps like the walk, but each foot
is down for less than half of the stride, so both feet are off the ground for a moment between two steps. Hen and rooster
lean forward with the neck stretched and the wings held slightly off the body; the goose waddles, stretches its neck out and
beats its wings once per step. Modelled on general knowledge of the birds; no video was available or analysed.
"""
import math

from wildlife_motion import Clip, osc, window

JOINTS = ["Neck", "Head", "Tail", "Wing_L", "Wing_R", "Hip_L", "Hip_R", "Ankle_L", "Ankle_R"]  # bird_common, no Root
# Hip joint height in studs (assets/specs), it sets the stride
LEG = {"hen": 0.55, "rooster": 0.6875, "goose": 0.92}
WALK_HIP = 24
WALK_ANKLE = 40
# per: seconds of a stride of two steps, travel: studs, duty: share of the stride a foot is down (below 0.5: airborne steps),
# reach: degrees the swinging leg goes beyond its stance sweep, hop: studs of lift between two steps, lean: body pitch,
# neck / head: angles, bob: neck bob once per step, waddle: body roll, wing: (opened outward, raised), beat: raise per step
RUNS = {
    "hen": dict(per=0.32, travel=1.6, duty=0.42, reach=8, ankle=62, hop=0.05, lean=-10, neck=-16, head=22, bob=5, waddle=3,
                wing=(8, 14), beat=5),
    "rooster": dict(per=0.34, travel=1.9, duty=0.42, reach=8, ankle=62, hop=0.06, lean=-8, neck=-14, head=18, bob=5, waddle=3,
                    wing=(8, 12), beat=4),
    "goose": dict(per=0.36, travel=2.2, duty=0.44, reach=6, ankle=65, hop=0.06, lean=-4, neck=-34, head=30, bob=3, waddle=7,
                  wing=(28, 48), beat=26),
}


def _pose(neck=(0, 0), head=(0, 0), tail=(0, 0), wing=(0, 0), hips=(0, 0), ankles=(0, 0)):
    return {"Neck": (neck[0], neck[1], 0), "Head": (head[0], head[1], 0), "Tail": (tail[0], tail[1], 0),
            "Wing_L": (0, -wing[0], -wing[1]), "Wing_R": (0, wing[0], wing[1]),
            "Hip_L": (hips[0], 0, 0), "Hip_R": (hips[1], 0, 0), "Ankle_L": (ankles[0], 0, 0),
            "Ankle_R": (ankles[1], 0, 0)}


def _root(pitch=0.0, yaw=0.0, roll=0.0, lift=0.0):
    return {"pitch": pitch, "yaw": yaw, "roll": roll, "lift": lift}


def _idle(u):  # 4 s: two breaths, quick looks to either side
    look = window(u, 0.08, 0.42) - window(u, 0.55, 0.9)
    breath = osc(u, 2)
    return _pose(neck=(2 * breath, 10 * look), head=(-2 * breath, 28 * look), tail=(2 * breath, 0)), _root()


def _walk(u):  # one stride of two steps; the head bobs once per step
    p = 2 * math.pi * u
    bob = math.sin(2 * p + 0.5)
    swing = WALK_HIP * math.sin(p)
    return (_pose(neck=(6 * bob, 0), head=(-6 * bob, 0), tail=(0, 4 * math.sin(p)), hips=(swing, -swing),
                  ankles=(-WALK_ANKLE * max(0.0, math.cos(p)), -WALK_ANKLE * max(0.0, -math.cos(p)))),
            _root(roll=2 * math.sin(p)))


def _peck(u):  # 3 s: bow, three pecks, up again
    bow = window(u, 0.08, 0.8, 0.12)
    tap = window(u, 0.2, 0.7) * osc(u, 6)
    pitch = -27 * bow
    return (_pose(neck=(-72 * bow - 7 * tap, 0), head=(-24 * bow - 5 * tap, 0), tail=(6 * bow, 0),
                  hips=(-pitch, -pitch)), _root(pitch=pitch))


def _flap(u):  # 2 s: rises, beats the wings, folds them
    opened = window(u, 0.05, 0.9, 0.12)
    beat = osc(u, 7)
    pitch = 10 * opened
    return (_pose(neck=(10 * opened, 0), tail=(-6 * opened, 0), wing=(30 * opened, opened * (50 + 28 * beat)),
                  hips=(-pitch, -pitch)), _root(pitch=pitch))


def _run(sp):
    """One stride of two steps; the stance leg sweeps at the speed the body travels, so the planted foot does not slide."""
    d = RUNS[sp]
    duty = d["duty"]
    amp = math.degrees(math.asin(d["travel"] * duty / (2 * LEG[sp])))

    def leg(ph):
        if ph < duty:
            return amp * (1 - 2 * ph / duty), 0.0
        s = (ph - duty) / (1 - duty)
        return (-amp * math.cos(math.pi * s) - d["reach"] * math.sin(2 * math.pi * s),
                -d["ankle"] * math.sin(math.pi * (1 - (1 - s) ** 1.5)))

    def fn(u):
        left, right = leg(u % 1.0), leg((u + 0.5) % 1.0)
        step, air = u % 0.5, 0.5 - duty
        lift = 4 * d["hop"] * max(step - duty, 0.0) * (0.5 - step) / air ** 2
        beat, roll = osc(u, 2), d["waddle"] * osc(u, 1)
        return (_pose(neck=(d["neck"] + d["bob"] * beat, 0), head=(d["head"] - d["bob"] * beat, 0),
                      tail=(4 * beat, 5 * osc(u, 1)), wing=(d["wing"][0], d["wing"][1] + d["beat"] * beat),
                      hips=(left[0] - d["lean"], right[0] - d["lean"]), ankles=(min(left[1], 0.0), min(right[1], 0.0))),
                _root(pitch=d["lean"], roll=roll, lift=lift))
    return fn


def build_clips():
    out = {}
    for sp, leg in LEG.items():
        travel = 4 * leg * math.sin(math.radians(WALK_HIP))
        out[sp] = {}
        for name, state, dur, fn, dist in (("idle", "Idle", 4.0, _idle, 0.0), ("walk", "Wander", 0.8, _walk, travel),
                                           ("peck", "Idle", 3.0, _peck, 0.0), ("flap", "Idle", 2.0, _flap, 0.0),
                                           ("run", "Flee", RUNS[sp]["per"], _run(sp), RUNS[sp]["travel"])):
            out[sp][name] = Clip(name, sp, state, dur, name,
                                 lambda t, f=fn, d=dur, k=dist: (*f((t / d) % 1.0), k * t / d), True, dist)
    return out


CLIPS = build_clips()
