"""Preview-only wildlife motion data (pure Python, no bpy), ported-by-hand friendly for a later game slice.

Idle and walk are NOT here: they use the game's CreaturePose.SampleQuad (wildlife_common.sample_quad). This module
holds the NEW motions that the game does not have yet: deer graze, rabbit hop and rabbit nibble. All angles are
Motor6D.Transform XYZ degrees in Roblox axes (+X swings a hanging limb forward; a NEGATIVE Neck X lowers the head),
single-axis like CreaturePose. Group keys expand to both sides: Shoulder_F -> Shoulder_FL/FR, Hip_B -> Hip_BL/BR,
Knee_F, Knee_B likewise. Root motion is separate: pitch (degrees about X, + = nose up, pivot = Root joint),
lift (studs, only for the hop arc; ground contact is otherwise snapped by the preview renderer) and progress
(0..1 forward travel per cycle). Keyframes interpolate with a cosine ease. Not verified in Studio.
"""
import math

GROUPS = {"Shoulder_F": ("Shoulder_FL", "Shoulder_FR"), "Hip_B": ("Hip_BL", "Hip_BR"),
          "Knee_F": ("Knee_FL", "Knee_FR"), "Knee_B": ("Knee_BL", "Knee_BR")}


def ease(t):
    return 0.5 - 0.5 * math.cos(math.pi * min(max(t, 0.0), 1.0))


def sample_keys(keys, u):
    """keys: [(u, {group_or_joint: deg}, pitch)], first u = 0, last u = 1 (same as the first for a loop)."""
    u = u % 1.0 if u != 1.0 else 1.0
    for (u0, p0, r0), (u1, p1, r1) in zip(keys, keys[1:]):
        if u0 <= u <= u1:
            t = ease((u - u0) / (u1 - u0)) if u1 > u0 else 1.0
            names = set(p0) | set(p1)
            joints = {n: p0.get(n, 0.0) + (p1.get(n, 0.0) - p0.get(n, 0.0)) * t for n in names}
            return joints, r0 + (r1 - r0) * t
    raise ValueError(u)


def expand(joints):
    out = {}
    for n, a in joints.items():
        for j in GROUPS.get(n, (n,)):
            out[j] = (round(a, 3), 0, 0)
    return out


# ---- rabbit hop: crouch, push off, airtime arc, land on the forelegs, settle. Cycle 1.2 s.
HOP_CYCLE_S = 1.2
HOP_TRAVEL_STUDS = 4.0  # forward travel per hop
HOP_HEIGHT_STUDS = 1.3  # peak of the airtime arc above the grounded pose
HOP_AIR = (0.30, 0.62)  # airtime window (fraction of the cycle)
HOP_KEYS = [
    (0.00, {}, 0.0),
    (0.12, {"Neck": -6, "Shoulder_F": -8, "Hip_B": 14, "Knee_B": -10}, -4.0),  # crouch / load
    (0.28, {"Neck": 8, "Shoulder_F": 20, "Hip_B": -40, "Knee_B": 10}, 10.0),  # push off
    (0.42, {"Neck": 6, "Shoulder_F": 45, "Knee_F": -10, "Hip_B": -70, "Knee_B": 20}, 12.0),  # peak
    (0.58, {"Neck": 0, "Shoulder_F": 40, "Knee_F": -6, "Hip_B": -45, "Knee_B": 10}, -8.0),  # reach for landing
    (0.64, {"Shoulder_F": 30, "Knee_F": -20, "Hip_B": -30, "Knee_B": 5}, -10.0),  # forelegs touch down
    (0.80, {"Shoulder_F": 5, "Knee_F": -6, "Hip_B": 10, "Knee_B": -8}, -2.0),  # haunches swing forward
    (1.00, {}, 0.0),
]


def hop(u):
    """-> (joint pose, root dict) at cycle fraction u."""
    j, pitch = sample_keys(HOP_KEYS, u)
    a0, a1 = HOP_AIR
    air = (u - a0) / (a1 - a0)
    lift = HOP_HEIGHT_STUDS * math.sin(math.pi * air) if 0.0 < air < 1.0 else 0.0
    prog = ease(min(max(air, 0.0), 1.0))
    return expand(j), {"pitch": pitch, "lift": lift, "progress": prog}


# ---- rabbit nibble: quick small head dips, front paws still. Cycle 1.0 s (3 dips).
def nibble(t):
    dip = max(0.0, math.sin(2 * math.pi * 3.0 * t))
    j = {"Neck": -26 * dip + 4, "Shoulder_F": 6 * dip, "Tail1": 0}
    pose = expand({k: v for k, v in j.items() if k != "Tail1"})
    pose["Tail1"] = (0, 6 * math.sin(2 * math.pi * 1.0 * t), 0)
    return pose, {"pitch": -4.0 * dip, "lift": 0.0, "progress": 0.0}


# ---- deer graze: lower the neck, front legs reach forward, chew, raise. Cycle 3.6 s.
GRAZE_CYCLE_S = 3.6
GRAZE_KEYS = [
    (0.00, {}, 0.0),
    (0.25, {"Neck": -70, "Shoulder_F": 22, "Knee_F": -24, "Hip_B": 10}, -10.0),  # head down
    (0.45, {"Neck": -74, "Shoulder_F": 22, "Knee_F": -24, "Hip_B": 10}, -10.0),  # chewing hold
    (0.65, {"Neck": -70, "Shoulder_F": 22, "Knee_F": -24, "Hip_B": 10}, -10.0),
    (0.90, {"Neck": 6}, 0.0),  # head up, alert
    (1.00, {}, 0.0),
]


def graze(t):
    u = (t / GRAZE_CYCLE_S) % 1.0
    j, pitch = sample_keys(GRAZE_KEYS, u)
    pose = expand(j)
    if 0.25 <= u <= 0.65:  # chewing: tiny neck jitter
        n = pose["Neck"][0] + 2.5 * math.sin(2 * math.pi * 2.5 * t)
        pose["Neck"] = (round(n, 3), 0, 0)
    return pose, {"pitch": pitch, "lift": 0.0, "progress": 0.0}
