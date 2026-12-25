"""Bird motion clips for the farm birds (pure Python, no bpy): idle, walk, peck, flap.

Same data model as wildlife_motion.py: looping functions of time, Motor6D.Transform XYZ degrees in Roblox axes (+X
swings a hanging leg forward, negative Neck X lowers the head, negative Ankle X folds the foot back, Wing_R opens with
+Y/+Z and Wing_L mirrored). A body pitch is cancelled in the hips, so the legs stay upright. Ported to
src/shared/Eldoria/WildlifeClips.luau (parity test: tests/shared/WildlifeClipsExpected.luau). Not verified in Studio.
"""
import math

from wildlife_motion import Clip, osc, window

JOINTS = ["Neck", "Head", "Tail", "Wing_L", "Wing_R", "Hip_L", "Hip_R", "Ankle_L", "Ankle_R"]  # bird_common, no Root
# Hip joint height in studs (assets/specs), it sets the stride
LEG = {"hen": 0.55, "rooster": 0.6875, "goose": 0.92}
WALK_HIP = 24
WALK_ANKLE = 40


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


def build_clips():
    out = {}
    for sp, leg in LEG.items():
        travel = 4 * leg * math.sin(math.radians(WALK_HIP))
        out[sp] = {}
        for name, state, dur, fn, dist in (("idle", "Idle", 4.0, _idle, 0.0), ("walk", "Wander", 0.8, _walk, travel),
                                           ("peck", "Idle", 3.0, _peck, 0.0), ("flap", "Idle", 2.0, _flap, 0.0)):
            out[sp][name] = Clip(name, sp, state, dur, name,
                                 lambda t, f=fn, d=dur, k=dist: (*f((t / d) % 1.0), k * t / d), True, dist)
    return out


CLIPS = build_clips()
