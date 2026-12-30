"""Wildlife motion clips of the deer and the rabbit (pure Python, no bpy; plain data and math), the source of the game clips.

The clips are ported to src/shared/Eldoria/WildlifeClips.luau (parity rows: wildlife_clips_expected.py, tests in
tests/shared/WildlifeCases.luau); the game plays all of them except "trot" (deer) and picks them in
WildlifeClips.Pick. Idle and walk of the other quadrupeds are the game's CreaturePose.SampleQuad
(wildlife_common.sample_quad); their graze, rest, stroll and idle variations are in quad_motion.py. Studio playback
is not verified.

Data model. A clip is a looping function of time. Joint angles are Motor6D.Transform XYZ degrees in Roblox
axes: +X swings a hanging limb forward (a NEGATIVE Neck X lowers the head, negative Knee X flexes), +Y yaws left
(seen from above, nose toward -X), +Z rolls. Only the Neck joint moves the head (neck, head, ears and antlers
are one mesh). The client applies XYZ to every joint, so Neck and Root use all three axes. Root motion is
separate: pitch (+ = nose up), yaw, roll about the Root joint, lift (studs) and travelled distance (studs).
Group keys expand to both sides (Shoulder_F -> Shoulder_FL/FR, Hip_B, Knee_F, Knee_B); a specific joint name
overrides its group. A scalar joint value means X only, a tuple is (x, y, z).

Keyframes interpolate per channel with a monotone cubic Hermite curve (no overshoot, zero slope on holds and
extrema), cyclic, so every keyed clip closes seamlessly. Layers add integer-cycle oscillations (breathing, tail,
twitches) so they close too. Travelling clips travel a multiple of 4 studs per loop (ground stripe period).
Each clip names the Idle / Wander / Flee state of docs/WILDLIFE-DESIGN.md it belongs to. Not verified in Studio.
"""
import math
from dataclasses import dataclass, field

JOINTS = ["Neck", "Tail1", "Tail2", "Shoulder_FL", "Shoulder_FR", "Hip_BL", "Hip_BR", "Knee_FL", "Knee_FR",
          "Knee_BL", "Knee_BR",
          "Jaw"]  # CreaturePose.QuadJoints without Root; Jaw moves the wolf only and stays last
GROUPS = {"Shoulder_F": ("Shoulder_FL", "Shoulder_FR"), "Hip_B": ("Hip_BL", "Hip_BR"),
          "Knee_F": ("Knee_FL", "Knee_FR"), "Knee_B": ("Knee_BL", "Knee_BR")}
ROOT_KEYS = ("pitch", "yaw", "roll", "lift")
STRIPE_PERIOD = 4.0  # studs: the preview ground repeats every 4 studs
TWO_PI = 2 * math.pi


def osc(u, cycles, phase=0.0):
    """Integer-cycle sine over one loop (u in 0..1): closes seamlessly."""
    return math.sin(TWO_PI * (cycles * u + phase))


def _vec(v):
    return (float(v), 0.0, 0.0) if isinstance(v, (int, float)) else tuple(float(x) for x in v)


def expand_pose(joints):
    """{group_or_joint: scalar|tuple} -> {joint: (x, y, z)} for all non-root joints."""
    out = {j: (0.0, 0.0, 0.0) for j in JOINTS}
    for name in [n for n in joints if n in GROUPS] + [n for n in joints if n not in GROUPS]:
        for j in GROUPS.get(name, (name,)):
            if j not in out:
                raise KeyError(name)
            out[j] = _vec(joints[name])
    return out


def _dense(joints, root):
    p = expand_pose(joints)
    vec = [c for j in JOINTS for c in p[j]]
    vec += [float(root.get(k, 0.0)) for k in ROOT_KEYS]
    return vec


def _tangents(us, vs, cyclic):
    n = len(us)
    ms = []
    for i in range(n):
        if cyclic:
            i0, i1 = (i - 1) % n, (i + 1) % n
            du0 = us[i] - us[i0] + (1.0 if i0 >= i else 0.0)
            du1 = us[i1] - us[i] + (1.0 if i1 <= i else 0.0)
        else:
            i0, i1 = max(i - 1, 0), min(i + 1, n - 1)
            du0, du1 = max(us[i] - us[i0], 1e-9), max(us[i1] - us[i], 1e-9)
        d0 = (vs[i] - vs[i0]) / du0 if i0 != i else 0.0
        d1 = (vs[i1] - vs[i]) / du1 if i1 != i else 0.0
        if d0 * d1 <= 0:
            ms.append(0.0)
        else:
            m = (d0 + d1) / 2
            ms.append(math.copysign(min(abs(m), 3 * min(abs(d0), abs(d1))), m))
    return ms


def _hermite(u0, u1, p0, p1, m0, m1, u):
    h = u1 - u0
    s = (u - u0) / h
    s2, s3 = s * s, s * s * s
    return ((2 * s3 - 3 * s2 + 1) * p0 + (s3 - 2 * s2 + s) * h * m0 + (-2 * s3 + 3 * s2) * p1
            + (s3 - s2) * h * m1)


class Curve:
    """Monotone cubic Hermite over keys (u, value-list); cyclic or clamped."""

    def __init__(self, us, rows, cyclic=True):
        self.us, self.rows, self.cyclic = list(us), rows, cyclic
        self.ms = [_tangents(us, [r[c] for r in rows], cyclic) for c in range(len(rows[0]))]

    def at(self, u):
        us, n = self.us, len(self.us)
        if self.cyclic:
            u = u % 1.0
            i = max(k for k in range(n) if us[k] <= u)
            j = (i + 1) % n
            u0, u1 = us[i], us[j] + (1.0 if j <= i else 0.0)
        else:
            u = min(max(u, us[0]), us[-1])
            i = min(max(k for k in range(n) if us[k] <= u), n - 2)
            j = i + 1
            u0, u1 = us[i], us[j]
        return [_hermite(u0, u1, self.rows[i][c], self.rows[j][c], self.ms[c][i], self.ms[c][j], u)
                for c in range(len(self.rows[0]))]


@dataclass
class Clip:
    name: str
    species: str
    state: str  # Idle / Wander / Flee (docs/WILDLIFE-DESIGN.md)
    duration: float
    desc: str
    fn: object = field(repr=False)  # fn(t) -> (pose {joint: (x, y, z)}, root {pitch, yaw, roll, lift}, dist studs)
    snap: bool = False  # preview renderer pins the lowest vertex to the ground (plus root lift)
    travel: float = 0.0  # studs per loop; 0 or a multiple of 4
    view: str = "three-quarter"
    extra_h: float = 0.2  # extra camera headroom (studs)

    def sample(self, t):
        return self.fn(t)


def _round(pose, root):
    return ({j: tuple(round(x, 3) for x in a) for j, a in pose.items()},
            {k: round(x, 3) for k, x in root.items()})


def keyed(duration, keys, layers=(), dist_keys=None, travel=0.0):
    """keys: [(seconds, joints, root)], first at 0; the loop closes from the last key back to the first.

    dist_keys: optional [(u, fraction 0..1)] non-cyclic travel curve (hops); default constant speed.
    layers: callables layer(u, pose, root) adding oscillations in place (use integer cycles per loop).
    """
    us = [k[0] / duration for k in keys]
    assert us[0] == 0.0 and all(a < b for a, b in zip(us, us[1:])) and us[-1] < 1.0, "keys must be 0 <= t < duration"
    cur = Curve(us, [_dense(k[1], k[2]) for k in keys])
    dcur = Curve([k[0] for k in dist_keys], [[k[1]] for k in dist_keys], cyclic=False) if dist_keys else None

    def fn(t):
        u = (t / duration) % 1.0 if t < duration else 1.0
        v = cur.at(u)
        pose = {j: tuple(v[3 * i:3 * i + 3]) for i, j in enumerate(JOINTS)}
        root = dict(zip(ROOT_KEYS, v[3 * len(JOINTS):]))
        for layer in layers:
            layer(u, pose, root)
        frac = dcur.at(t / duration)[0] if dcur else t / duration
        p, r = _round(pose, root)
        return p, r, travel * frac
    return fn


def wrap(t, per):
    """t modulo per, with float noise at an exact multiple mapped to 0."""
    r = t % per
    return 0.0 if per - r < 1e-9 else r


def scaled(keys, dur):
    """Keys written as loop fractions -> seconds."""
    return [(u * dur, j, r) for u, j, r in keys]


def add(pose, joint, dx=0.0, dy=0.0, dz=0.0):
    x, y, z = pose[joint]
    pose[joint] = (x + dx, y + dy, z + dz)


def breathing(shoulder_deg, lift, cycles):
    def layer(u, pose, root):
        b = osc(u, cycles)
        add(pose, "Shoulder_FL", shoulder_deg * b)
        add(pose, "Shoulder_FR", shoulder_deg * b)
        root["lift"] += lift * b
    return layer


def tail_flick(amp1, amp2, cycles):
    def layer(u, pose, root):
        add(pose, "Tail1", 0, amp1 * osc(u, cycles))
        add(pose, "Tail2", 0, amp2 * osc(u, cycles, -0.12))
    return layer


def window(u, a, b, ramp=0.04):
    """Smooth 0..1 envelope: rises over `ramp` from a, falls over `ramp` to b."""
    def s(x):
        x = min(max(x, 0.0), 1.0)
        return x * x * (3 - 2 * x)
    return s((u - a) / ramp) * s((b - u) / ramp)


# =============================================================================================== deer
def _deer_idle():  # 8 s: look left, look right, lower and sniff, lift
    k = [
        (0.0, {}, {}),
        (0.9, {"Neck": (3, 32, 4)}, {"yaw": 3}),
        (2.1, {"Neck": (5, 35, 5)}, {"yaw": 4}),
        (3.0, {"Neck": (0, 0, 0)}, {}),
        (3.6, {"Neck": (-24, -8, 0), "Shoulder_F": 4}, {"pitch": -2}),
        (3.9, {"Neck": (-28, -8, 0), "Shoulder_F": 4}, {"pitch": -2}),
        (4.2, {"Neck": (-22, -8, 0), "Shoulder_F": 4}, {"pitch": -2}),
        (4.5, {"Neck": (-28, -8, 0), "Shoulder_F": 4}, {"pitch": -2}),
        (4.8, {"Neck": (-22, -8, 0), "Shoulder_F": 4}, {"pitch": -2}),
        (5.4, {"Neck": (8, -32, -4)}, {"yaw": -3}),
        (6.6, {"Neck": (4, -35, -5)}, {"yaw": -4}),
        (7.4, {"Neck": (0, -6, 0)}, {}),
    ]
    return keyed(8.0, k, layers=[breathing(1.2, 0.02, 3), tail_flick(14, 10, 4)])


def _deer_alert():  # 5 s: head low, snaps up, freezes, scans, relaxes
    low = {"Neck": (-34, 0, 0), "Shoulder_F": 8}
    up = {"Neck": (14, 0, 0), "Shoulder_F": -2, "Tail1": (-26, 0, 0)}
    k = [
        (0.0, low, {"pitch": -3}),
        (0.5, low, {"pitch": -3}),
        (0.66, up, {"pitch": 3, "lift": 0.05}),
        (1.7, up, {"pitch": 3}),
        (2.3, {**up, "Neck": (12, 30, 3)}, {"pitch": 3, "yaw": 3}),
        (3.5, {**up, "Neck": (12, -30, -3)}, {"pitch": 3, "yaw": -3}),
        (4.1, {**up, "Neck": (12, 0, 0)}, {"pitch": 3}),
    ]

    def tremble(u, pose, root):
        w = window(u, 0.14, 0.34)
        add(pose, "Shoulder_FL", 1.5 * w * osc(u, 40))
        add(pose, "Shoulder_FR", -1.5 * w * osc(u, 40))
    return keyed(5.0, k, layers=[tremble, tail_flick(5, 4, 5)])


def _deer_graze():  # 9 s: down, bite and tear, chew, lift and look, down again
    dn = {"Neck": (-70, 0, 0), "Shoulder_FL": 14, "Shoulder_FR": -3, "Knee_FL": -10, "Hip_B": 6}
    k = [
        (0.0, {}, {}),
        (1.1, dn, {"pitch": -8}),
        (1.6, {**dn, "Neck": (-60, 4, 0)}, {"pitch": -6}),  # tear
        (1.85, {**dn, "Neck": (-72, 0, 0)}, {"pitch": -8}),
        (2.7, {**dn, "Neck": (-67, 8, 0)}, {"pitch": -8}),
        (3.5, {**dn, "Neck": (-70, -8, 0)}, {"pitch": -8}),
        (3.85, {**dn, "Neck": (-57, -2, 0)}, {"pitch": -5}),  # tear
        (4.15, {**dn, "Neck": (-73, 0, 0)}, {"pitch": -8}),
        (5.0, {"Neck": (-20, 14, 0), "Shoulder_F": 4}, {"pitch": -2}),  # lift, chewing
        (5.7, {"Neck": (8, 28, 3)}, {"yaw": 2}),  # look up and around
        (6.4, {"Neck": (6, -28, -3)}, {"yaw": -2}),
        (7.1, {"Neck": (-22, -6, 0), "Shoulder_F": 4}, {"pitch": -2}),
        (7.9, {**dn, "Neck": (-66, 0, 0)}, {"pitch": -7}),
        (8.4, {**dn, "Neck": (-40, 0, 0)}, {"pitch": -4}),
    ]

    def chew(u, pose, root):
        w = window(u, 0.12, 0.44) + window(u, 0.86, 0.94)
        add(pose, "Neck", 1.8 * w * osc(u, 36), 0.8 * w * osc(u, 18, 0.25))
    return keyed(9.0, k, layers=[chew, breathing(1.0, 0.015, 3), tail_flick(10, 8, 5)])


def _deer_drink():  # 7 s: lower, sip, look up, sip, lift
    dn = {"Neck": (-74, 0, 0), "Shoulder_F": 26, "Knee_F": -6, "Hip_B": 8}
    k = [
        (0.0, {}, {}),
        (1.4, dn, {"pitch": -9}),
        (2.4, {**dn, "Neck": (-70, 0, 0)}, {"pitch": -8}),
        (3.2, dn, {"pitch": -9}),
        (4.0, {**dn, "Neck": (-68, 0, 0)}, {"pitch": -8}),
        (4.9, {**dn, "Neck": (-28, 16, 0), "Shoulder_F": 12, "Hip_B": 4}, {"pitch": -3}),
        (5.6, {**dn, "Neck": (-74, 0, 0)}, {"pitch": -9}),
        (6.3, {"Neck": (-30, 0, 0), "Shoulder_F": 10}, {"pitch": -3}),
    ]

    def lap(u, pose, root):
        w = window(u, 0.2, 0.7)
        add(pose, "Neck", 2.0 * w * osc(u, 28))
    return keyed(7.0, k, layers=[lap, breathing(1.0, 0.015, 2), tail_flick(8, 6, 3)])


def _deer_trot():  # 0.75 s cycle x 3, diagonal pairs, 8 studs per cycle
    cyc, travel = 3, 24.0
    dur = 0.75 * cyc

    def fn(t):
        u = (t / dur) % 1.0 if t < dur else 1.0
        p = TWO_PI * cyc * u
        pa, pb = p, p + math.pi
        knee = lambda ph: -52 * max(0.0, math.cos(ph))  # noqa: E731
        pose = {j: (0.0, 0.0, 0.0) for j in JOINTS}
        pose["Shoulder_FL"] = (34 * math.sin(pa), 0, 0)
        pose["Shoulder_FR"] = (34 * math.sin(pb), 0, 0)
        pose["Hip_BL"] = (30 * math.sin(pb), 0, 0)
        pose["Hip_BR"] = (30 * math.sin(pa), 0, 0)
        pose["Knee_FL"], pose["Knee_FR"] = (knee(pa), 0, 0), (knee(pb), 0, 0)
        pose["Knee_BL"], pose["Knee_BR"] = (knee(pb) * 0.8, 0, 0), (knee(pa) * 0.8, 0, 0)
        pose["Neck"] = (6 * math.sin(2 * p + 0.6) + 4, 3 * math.sin(p), 2 * math.sin(p))
        pose["Tail1"] = (-8, 10 * math.sin(p), 0)
        pose["Tail2"] = (0, 8 * math.sin(p - 0.9), 0)
        root = {"pitch": 1.5 * math.sin(2 * p + 0.4), "yaw": 1.5 * math.sin(p), "roll": 1.5 * math.sin(p + 0.3),
                "lift": 0.07 * math.sin(2 * p) + 0.03}
        pr, rr = _round(pose, root)
        return pr, rr, travel * u
    return fn, dur, travel


def _deer_walk4():  # real-footage lateral-sequence walk: LH, LF, RH, RF a quarter cycle apart, 4 studs per cycle
    cyc, per = 3, 1.1
    dur = per * cyc
    travel = 4.0 * cyc
    offs = {"BL": 0.0, "FL": 0.25, "BR": 0.5, "FR": 0.75}
    amp = {"B": 25.0, "F": 27.0}
    fold = {"B": 48.0, "F": 58.0}

    def leg(ph, a, kmax):
        if ph < 0.75:  # stance: foot fixed on the ground, leg sweeps forward -> back
            return a * (1 - 2 * ph / 0.75), -2.0 * math.sin(math.pi * ph / 0.75)
        s = (ph - 0.75) / 0.25  # swing: fold at the lower joint, hoof trails back, then nearly straight forward
        e = 0.5 - 0.5 * math.cos(math.pi * s)
        return -a + 2 * a * e, -kmax * math.sin(math.pi * (1 - (1 - s) ** 1.5))

    def fn(t):
        u = (t / dur) % 1.0 if t < dur else 1.0
        c = (u * cyc) % 1.0
        pose = {j: (0.0, 0.0, 0.0) for j in JOINTS}
        for side in "LR":
            for end, joint_h, joint_k in (("F", "Shoulder_F", "Knee_F"), ("B", "Hip_B", "Knee_B")):
                ph = (c - offs[end + side]) % 1.0
                hip, knee = leg(ph, amp[end], fold[end])
                pose[f"{joint_h[:-2]}_{end}{side}"] = (hip, 0, 0)
                pose[f"{joint_k[:-2]}_{end}{side}"] = (min(knee, 0.0), 0, 0)
        p = TWO_PI * c
        pose["Neck"] = (3.0 * math.sin(2 * p + 0.5), 4.0 * math.sin(p + 0.2), 0)
        pose["Tail1"] = (-6, 7 * math.sin(p), 0)
        pose["Tail2"] = (0, 6 * math.sin(p - 0.9), 0)
        root = {"pitch": 0.8 * math.sin(2 * p + 0.3), "yaw": 1.2 * math.sin(p), "roll": 1.3 * math.sin(p + 0.8),
                "lift": 0.035 * math.sin(2 * p + 1.0)}
        pr, rr = _round(pose, root)
        return pr, rr, travel * u
    return fn, dur, travel


def _deer_flee():  # bounding leap, 0.8 s x 3, 12 studs per bound
    cyc, travel, per = 3, 36.0, 0.8
    dur = per * cyc
    ext = {"Shoulder_F": 52, "Knee_F": -8, "Hip_B": -58, "Knee_B": -6, "Neck": (14, 0, 0), "Tail1": (-30, 0, 0)}
    gat = {"Shoulder_F": -22, "Knee_F": -68, "Hip_B": 42, "Knee_B": -58, "Neck": (4, 0, 0), "Tail1": (-34, 0, 0)}
    land = {"Shoulder_F": 30, "Knee_F": -14, "Hip_B": 18, "Knee_B": -34, "Neck": (-4, 0, 0), "Tail1": (-26, 0, 0)}
    push = {"Shoulder_F": 8, "Knee_F": -40, "Hip_B": -48, "Knee_B": -10, "Neck": (10, 0, 0), "Tail1": (-30, 0, 0)}
    k = scaled([(0.0, push, {"pitch": 8, "lift": 0.0}), (0.12, ext, {"pitch": 14, "lift": 0.75}),
                (0.3, ext, {"pitch": 6, "lift": 1.6}), (0.5, gat, {"pitch": -4, "lift": 1.7}),
                (0.68, land, {"pitch": -12, "lift": 0.5}),
                (0.84, {**land, "Hip_B": 30, "Knee_B": -30}, {"pitch": -6, "lift": 0.0})], per)
    one = keyed(per, k)

    def fn(t):
        pose, root, _ = one(wrap(t, per))
        return pose, root, travel * (t / dur)
    return fn, dur, travel


def _deer_lookback():  # 6 s: moderate neck yaw plus root yaw, no geometry-breaking angles
    k = [
        (0.0, {}, {}),
        (0.9, {"Neck": (4, 30, 4), "Tail1": (-6, 0, 0)}, {"yaw": 12}),
        (1.8, {"Neck": (6, 52, 7), "Tail1": (-10, 0, 0)}, {"yaw": 20, "roll": -1.5}),
        (3.6, {"Neck": (3, 56, 8), "Tail1": (-12, 0, 0)}, {"yaw": 21, "roll": -1.5}),
        (4.5, {"Neck": (2, 26, 3)}, {"yaw": 9}),
        (5.2, {"Neck": (0, -4, 0)}, {"yaw": -1}),
    ]
    return keyed(6.0, k, layers=[breathing(1.0, 0.015, 2), tail_flick(8, 6, 4)])


def _deer_shake():  # 3 s: body and head shake, fades in and out
    dur = 3.0

    def fn(t):
        u = (t / dur) % 1.0
        w = window(u, 0.12, 0.9, 0.12)
        pose = {j: (0.0, 0.0, 0.0) for j in JOINTS}
        pose["Neck"] = (-6 * w, 24 * w * osc(u, 14), 4 * w * osc(u, 14, 0.25))
        pose["Tail1"] = (-12 * w, 25 * w * osc(u, 14, 0.5), 0)
        pose["Tail2"] = (0, 18 * w * osc(u, 14, 0.4), 0)
        pose["Shoulder_FL"] = (3 * w * osc(u, 14, 0.5), 0, 0)
        pose["Shoulder_FR"] = (-3 * w * osc(u, 14, 0.5), 0, 0)
        root = {"pitch": 0.0, "yaw": 5.5 * w * osc(u, 14, 0.5), "roll": 4 * w * osc(u, 14, 0.25), "lift": 0.0}
        pr, rr = _round(pose, root)
        return pr, rr, 0.0
    return fn


def lie_stages(fold_f, fold_b, kneel=(-60.0, -130.0)):
    """Joint poses (no pitch, no neck) of the stages of a lie-down: the front kneels first, then the hind legs follow.
    fold_f = (Shoulder_F, Knee_F), fold_b = (Hip_B, Knee_B) of the finished lie. m0..m6 are the mean of two neighbours,
    so the root pitch can follow the legs closely (see lie_clip)."""
    (sf, kf), (hb, kb) = fold_f, fold_b
    front = {"Shoulder_F": sf, "Knee_F": kf}
    st = {"stand": {}, "k1": {"Shoulder_F": 0.25 * sf, "Knee_F": kneel[0]}, "k2": {"Shoulder_F": 0.4 * sf, "Knee_F": kneel[1]},
          "front": front, "half": {**front, "Hip_B": 0.5 * hb, "Knee_B": 0.5 * kb},
          "down": {**front, "Hip_B": hb, "Knee_B": kb}, "rise": {**front, "Hip_B": 0.4 * hb, "Knee_B": 0.47 * kb}}

    def mean(x, y):
        return {k: (st[x].get(k, 0.0) + st[y].get(k, 0.0)) / 2 for k in {*st[x], *st[y]}}
    for name, (x, y) in {"m0": ("stand", "k1"), "m1": ("k1", "k2"), "m2": ("k2", "front"), "m3": ("front", "half"),
                         "m4": ("half", "down"), "m5": ("down", "rise"), "m6": ("rise", "front")}.items():
        st[name] = mean(x, y)
    return st


LIE_PITCHED = ("m0", "k1", "m1", "k2", "m2", "front", "m3", "half", "m4", "m5", "rise", "m6")  # stages with a pitch
# the stages in order, with the loop fraction they are reached at (stand at 0 and, closing the loop, at 1)
LIE_DOWN = (("m0", 0.025), ("k1", 0.05), ("m1", 0.075), ("k2", 0.10), ("m2", 0.135), ("front", 0.17), ("m3", 0.20),
            ("half", 0.23), ("m4", 0.26))
LIE_UP = (("m5", 0.815), ("rise", 0.84), ("m6", 0.86), ("front", 0.88), ("m2", 0.90), ("k2", 0.92), ("m1", 0.94),
          ("k1", 0.96), ("m0", 0.98))


def lie_clip(dur, fold_f, fold_b, necks, pitches, tail=(6, 5, 3), breath=(0.8, 0.015, 5), tail_pose=None,
             kneel=(-60.0, -130.0)):
    """Kneel (front first), lie, rest and look (necks a, b, c), rise (hind legs first).

    `pitches` = {stage: root pitch} for LIE_PITCHED: with the hind legs still standing the body is tipped nose down so
    that the front legs (or knees) stay on the ground while the hind hooves do too. The numbers come from the real
    meshes (solve_lie_pitch.py); export_wildlife.py fails if an end of the animal hangs in the air in any sample."""
    st = lie_stages(fold_f, fold_b, kneel)
    tl = dict(tail_pose or {})
    a, b, c = necks
    neck_at = {"k1": (-6, 0, 0), "k2": (-4, 0, 0), "front": (-2, 0, 0), "rise": (8, 0, 0)}

    def d(stage, neck=None):
        joints = {**st[stage], **({"Neck": neck} if neck else {})}
        if stage in ("half", "down", "rise", "m4", "m5", "m6"):
            joints.update(tl)
        return joints
    rows = [(0.0, {}, {})]
    for stage, at in LIE_DOWN:
        rows.append((at, d(stage, neck_at.get(stage)), {"pitch": pitches[stage]}))
    rows += [(0.29, d("down", a), {}), (0.40, d("down", b), {}), (0.56, d("down", c), {"roll": 1}),
             (0.72, d("down", c), {"roll": 1}), (0.76, d("down", a), {})]
    for stage, at in LIE_UP:
        rows.append((at, d(stage, neck_at.get(stage)), {"pitch": pitches[stage]}))
    return keyed(dur, scaled(rows, dur), layers=[breathing(*breath), tail_flick(*tail)])


DEER_FOLD = ((68, -175), (82, 0))
DEER_LIE_PITCH = {"m0": 1.1, "k1": -1.9, "m1": -14.8, "k2": -15.2, "m2": -18.5, "front": -22.4, "m3": -28.1, "half": -32.6, "m4": -31.4, "m5": -32.5, "rise": -31.3, "m6": -26.9}  # solve_lie_pitch.py, then refined over every sample of the clip
ROEDEER_FOLD = ((68, -175), (82, 0))
ROEDEER_LIE_PITCH = {"m0": 0.2, "k1": -3.6, "m1": -18.6, "k2": -19.7, "m2": -21.9, "front": -25.6, "m3": -31.5, "half": -36.2, "m4": -36.9, "m5": -37.1, "rise": -34.9, "m6": -30.4}  # solve_lie_pitch.py, then refined over every sample of the clip


def _deer_lie(fold=DEER_FOLD, pitches=DEER_LIE_PITCH):  # 14 s: kneel, lie, rest and look, rise (hind legs first)
    return lie_clip(14.0, *fold, ((8, 0, 0), (4, 38, 3), (-12, 46, 6)), pitches, tail=(6, 5, 3))


# ============================================================================================== rabbit
def _rabbit_idle():  # 6 s: look left/right, dip, lift; nose twitch
    k = [
        (0.0, {}, {}),
        (0.7, {"Neck": (6, 30, 3)}, {"yaw": 3}),
        (1.6, {"Neck": (5, 36, 4)}, {"yaw": 4}),
        (2.4, {"Neck": (12, 4, 0)}, {}),
        (3.1, {"Neck": (-10, 0, 0), "Shoulder_F": 4}, {"pitch": -2}),
        (3.6, {"Neck": (6, -10, 0)}, {}),
        (4.2, {"Neck": (4, -30, -3)}, {"yaw": -3}),
        (5.1, {"Neck": (5, -34, -4)}, {"yaw": -4}),
        (5.7, {"Neck": (0, -8, 0)}, {}),
    ]

    def twitch(u, pose, root):
        add(pose, "Neck", 2.2 * osc(u, 30), 0.8 * osc(u, 30, 0.2))
    return keyed(6.0, k, layers=[twitch, breathing(1.4, 0.012, 6), tail_flick(8, 6, 3)])


SIT_A = {"Shoulder_F": -12, "Knee_F": -40, "Hip_B": -18, "Knee_B": -6}
SIT_B = {"Shoulder_F": -20, "Knee_F": -70, "Hip_B": -34, "Knee_B": -12}


def _rabbit_sit():  # 7 s: rises on the haunches, looks around, settles
    base = {**SIT_B, "Neck": (-30, 0, 0)}
    k = [
        (0.0, {}, {}),
        (1.2, {**SIT_A, "Neck": (-14, 0, 0)}, {"pitch": 22}),
        (2.0, base, {"pitch": 46}),
        (3.0, {**base, "Neck": (-30, 42, 3)}, {"pitch": 46, "yaw": 4}),
        (4.2, {**base, "Neck": (-30, -42, -3)}, {"pitch": 46, "yaw": -4}),
        (5.0, {**base, "Neck": (-24, 0, 0)}, {"pitch": 46}),
        (5.8, {**SIT_A, "Neck": (-14, 0, 0)}, {"pitch": 22}),
    ]

    def twitch(u, pose, root):
        w = window(u, 0.28, 0.72)
        add(pose, "Neck", 1.8 * w * osc(u, 35))
    return keyed(7.0, k, layers=[twitch, breathing(1.2, 0.01, 6)])


def _rabbit_groom():  # 7 s: sits up, paws stroke the face
    base = {"Shoulder_F": 8, "Knee_F": -110, "Hip_B": -34, "Knee_B": -12, "Neck": (-44, 0, 0)}
    mid = {"Shoulder_F": 0, "Knee_F": -50, "Hip_B": -18, "Knee_B": -6, "Neck": (-24, 0, 0)}
    k = [
        (0.0, {}, {}),
        (1.2, mid, {"pitch": 20}),
        (2.0, base, {"pitch": 34}),
        (5.2, base, {"pitch": 34}),
        (6.0, mid, {"pitch": 20}),
    ]

    def stroke(u, pose, root):
        w = window(u, 0.26, 0.72)
        s2 = osc(u, 12, 0.5)
        add(pose, "Shoulder_FL", 14 * w * osc(u, 12))
        add(pose, "Shoulder_FR", 14 * w * s2)
        add(pose, "Neck", 0, 5 * w * osc(u, 12, 0.25), 3 * w * osc(u, 12, 0.25))
    return keyed(7.0, k, layers=[stroke, breathing(1.0, 0.01, 6)])


def _rabbit_nibble():  # 6 s: two bursts of quick bites with a look up between
    dip = {"Neck": (-30, 0, 0), "Shoulder_F": 8}
    k = [
        (0.0, {"Neck": (4, 0, 0)}, {}),
        (0.5, dip, {"pitch": -5}),
        (2.0, dip, {"pitch": -5}),
        (2.5, {"Neck": (10, 20, 0)}, {}),
        (3.1, {"Neck": (8, -20, 0)}, {}),
        (3.7, dip, {"pitch": -5}),
        (5.2, dip, {"pitch": -5}),
        (5.7, {"Neck": (4, 0, 0)}, {}),
    ]

    def bites(u, pose, root):
        w = window(u, 0.1, 0.33) + window(u, 0.62, 0.87)
        s = max(0.0, osc(u, 24))
        add(pose, "Neck", -9 * w * s)
        add(pose, "Shoulder_FL", 3 * w * s)
        add(pose, "Shoulder_FR", 3 * w * s)
        root["pitch"] -= 2.5 * w * s
    return keyed(6.0, k, layers=[bites, breathing(1.0, 0.01, 6), tail_flick(6, 5, 3)])


def _rabbit_hop():  # real-footage bound (see docstring order), two bounds of 4 studs each
    per = 1.0
    air = {"Neck": (4, 0, 0), "Shoulder_F": 48, "Knee_F": -8, "Hip_B": -72, "Knee_B": -4, "Tail1": (-10, 0, 0)}
    k = scaled([
        (0.00, air, {"pitch": 4, "lift": 1.05}),  # 1 airborne, stretched: forelegs forward-down, hind trail back and up
        (0.20, {**air, "Shoulder_F": 52, "Hip_B": -66}, {"pitch": -8, "lift": 0.55}),
        (0.30, {**air, "Shoulder_FL": 36, "Shoulder_FR": 50, "Hip_B": -44, "Knee_B": -5},
         {"pitch": -14, "lift": 0.0}),  # 2 forelegs touch one after the other, nose down, hind end high
        (0.40, {"Neck": (-10, 0, 0), "Shoulder_F": 10, "Knee_F": -30, "Hip_B": 6, "Knee_B": -52,
                "Tail1": (-25, 0, 0)}, {"pitch": -6, "lift": 0.0}),  # 3 gather: hind swings forward, compact, tail up
        (0.50, {"Neck": (-6, 0, 0), "Shoulder_F": -10, "Knee_F": -45, "Hip_B": 18, "Knee_B": -52,
                "Tail1": (-25, 0, 0)}, {"pitch": 4, "lift": 0.0}),  # 4 hind plant ahead of the forefeet, fore leave
        (0.62, {"Neck": (6, 0, 0), "Shoulder_F": 15, "Knee_F": -25, "Hip_B": -40, "Knee_B": -8,
                "Tail1": (-15, 0, 0)}, {"pitch": 20, "lift": 0.12}),  # 5 push-off, nose up, hind extends back
        (0.73, {"Neck": (6, 0, 0), "Shoulder_F": 30, "Knee_F": -12, "Hip_B": -68, "Knee_B": -2,
                "Tail1": (-12, 0, 0)}, {"pitch": 16, "lift": 0.55}),
        (0.87, {**air, "Shoulder_F": 42}, {"pitch": 8, "lift": 0.95}),
    ], per)
    one = keyed(per, k, dist_keys=[(0.0, 0.0), (0.3, 0.40), (0.70, 0.55), (1.0, 1.0)])

    def fn(t):
        if t >= 2 * per - 1e-9:
            pose, root, _ = one(0.0)
            return pose, root, 8.0
        n = int(t // per)
        pose, root, d = one(t % per)
        return pose, root, 4.0 * n + d * 4.0
    return fn, 2 * per, 8.0


def _rabbit_dash():  # zigzag dash: six quick hops with alternating heading, 12 studs
    per, hops, travel = 0.5, 6, 12.0
    k = scaled([
        (0.0, {"Hip_B": 10, "Knee_B": -12, "Shoulder_F": -4, "Neck": (-4, 0, 0)}, {"pitch": -3}),
        (0.2, {"Neck": (10, 0, 0), "Shoulder_F": 30, "Hip_B": -62, "Knee_B": -2}, {"pitch": 12, "lift": 0.5}),
        (0.42, {"Neck": (6, 0, 0), "Shoulder_F": 50, "Knee_F": -10, "Hip_B": -72, "Knee_B": -6},
         {"pitch": 6, "lift": 0.85}),
        (0.66, {"Shoulder_F": 34, "Knee_F": -14, "Hip_B": -30, "Knee_B": -20}, {"pitch": -8, "lift": 0.2}),
        (0.86, {"Shoulder_F": 6, "Knee_F": -20, "Hip_B": 22, "Knee_B": -28}, {"pitch": -6, "lift": 0.0}),
    ], per)
    one = keyed(per, k)
    dur = per * hops

    def fn(t):
        tt = wrap(t, per)
        n = int(round((t - tt) / per)) % hops
        pose, root, _ = one(tt)
        u = tt / per
        a, b = (-18.0 if (n - 1) % 2 else 18.0), (-18.0 if n % 2 else 18.0)
        s = 0.5 - 0.5 * math.cos(math.pi * min(u * 1.6, 1.0))
        root["yaw"] = round(a + (b - a) * s, 3)
        root["roll"] = round(-0.25 * root["yaw"], 3)
        add(pose, "Neck", 0, root["yaw"] * 0.4)
        return pose, root, travel * (t / dur)
    return fn, dur, travel


def _rabbit_startle():  # 5 s: grazing, jolt up, freeze flat and trembling, relax
    low = {"Neck": (-24, 0, 0), "Shoulder_F": 6}
    frz = {"Neck": (12, 0, 0), "Shoulder_F": 8, "Knee_F": -14, "Hip_B": 16, "Knee_B": -18}
    k = [
        (0.0, low, {"pitch": -4}),
        (0.8, low, {"pitch": -4}),
        (0.92, {"Neck": (18, 0, 0), "Shoulder_F": -10, "Hip_B": -14, "Knee_B": -4}, {"pitch": 8, "lift": 0.3}),
        (1.1, frz, {"pitch": 2, "lift": 0.0}),
        (3.2, frz, {"pitch": 2}),
        (3.8, {"Neck": (4, 14, 0), "Shoulder_F": 6}, {"pitch": -1}),
        (4.4, {"Neck": (-14, 0, 0), "Shoulder_F": 6}, {"pitch": -3}),
    ]

    def tremble(u, pose, root):
        w = window(u, 0.24, 0.62)
        add(pose, "Shoulder_FL", 1.2 * w * osc(u, 60))
        add(pose, "Shoulder_FR", -1.2 * w * osc(u, 60))
        add(pose, "Neck", 0.8 * w * osc(u, 55))
    return keyed(5.0, k, layers=[tremble])


def _rabbit_loaf():  # 9 s: settle into a loaf, breathe, rise
    loaf = {"Shoulder_F": 40, "Knee_F": -75, "Hip_B": 20, "Knee_B": -10, "Neck": (-8, 0, 0)}
    half = {"Shoulder_F": 14, "Knee_F": -30, "Hip_B": 12, "Knee_B": -4, "Neck": (-4, 0, 0)}
    k = [
        (0.0, {}, {}),
        (1.2, half, {"pitch": -2}),
        (2.4, loaf, {"pitch": -3}),
        (4.6, {**loaf, "Neck": (-12, 14, 0)}, {"pitch": -3}),
        (6.2, loaf, {"pitch": -3}),
        (7.0, half, {"pitch": -2}),
    ]
    return keyed(9.0, k, layers=[breathing(1.2, 0.012, 8), tail_flick(4, 3, 2)])


def build_clips():
    d = {}
    # species, name, state, duration, description, sampler, snap, camera view, camera headroom
    reg = [
        ("deer", "idle", "Idle", 8.0, "look left and right, lower and sniff, lift", _deer_idle(), False, "three-quarter", 0.6),
        ("deer", "alert", "Idle", 5.0, "head snaps up, freeze, scan left and right", _deer_alert(), False, "three-quarter", 0.6),
        ("deer", "graze", "Idle", 9.0, "bite, tear, chew, look up and around", _deer_graze(), True, "three-quarter", 0.6),
        ("deer", "drink", "Idle", 7.0, "lower to the water, sip, look up", _deer_drink(), True, "three-quarter", 0.6),
        ("deer", "lookback", "Idle", 6.0, "neck yaw plus root yaw, look over the flank", _deer_lookback(), False, "three-quarter", 0.6),
        ("deer", "shake", "Idle", 3.0, "body and head shake", _deer_shake(), False, "three-quarter", 0.6),
        ("deer", "lie", "Idle", 14.0, "kneel, lie down, rest and look, rise", _deer_lie(), True, "three-quarter", 0.6),
        ("rabbit", "idle", "Idle", 6.0, "look left and right, dip, nose twitch", _rabbit_idle(), False, "three-quarter", 0.4),
        ("rabbit", "sit", "Idle", 7.0, "sit up on the haunches and look around", _rabbit_sit(), True, "three-quarter", 1.0),
        ("rabbit", "groom", "Idle", 7.0, "sit up and wash the face with the forepaws", _rabbit_groom(), True, "three-quarter", 1.0),
        ("rabbit", "nibble", "Idle", 6.0, "two bursts of quick bites, look up between", _rabbit_nibble(), True, "three-quarter", 0.4),
        ("rabbit", "startle", "Idle", 5.0, "jolt, freeze flat and trembling, relax", _rabbit_startle(), True, "three-quarter", 0.6),
        ("rabbit", "loaf", "Idle", 9.0, "settle into a loaf, breathe, rise", _rabbit_loaf(), True, "three-quarter", 0.4),
    ]
    for sp, name, state, dur, desc, fn, snap, view, eh in reg:
        d.setdefault(sp, {})[name] = Clip(name, sp, state, dur, desc, fn, snap, 0.0, view, eh)
    for sp, name, state, desc, built, snap, view, eh in [
            ("deer", "trot", "Wander", "diagonal trot, 8 studs per stride cycle", _deer_trot(), False, "side", 0.6),
            ("deer", "walk4", "Wander", "real-footage lateral-sequence walk LH LF RH RF, 4 studs per cycle", _deer_walk4(), False, "side", 0.6),
            ("deer", "flee", "Flee", "bounding leap flight", _deer_flee(), True, "side", 2.0),
            ("rabbit", "hop", "Wander", "two hops with crouch, airtime, landing and settle", _rabbit_hop(), True, "side", 1.6),
            ("rabbit", "dash", "Flee", "zigzag dash, alternating heading", _rabbit_dash(), True, "side", 1.2)]:
        fn, dur, travel = built
        d.setdefault(sp, {})[name] = Clip(name, sp, state, dur, desc, fn, snap, travel, view, eh)
    return d


CLIPS = build_clips()
# the roe deer shares the deer set (lift and travel are scaled by the renderer) except for its own lie, solved against its mesh
CLIPS["roedeer"] = {**CLIPS["deer"], "lie": Clip(
    "lie", "roedeer", "Idle", 14.0, "kneel, lie down, rest and look, rise", _deer_lie(ROEDEER_FOLD, ROEDEER_LIE_PITCH), True,
    0.0, "three-quarter", 0.6)}
