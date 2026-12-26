"""Pure maths of the animation converter (no bpy, no third-party imports, runs under `py -I`).

Conventions
- 3x3 matrices are row-major lists of rows; vectors are 3-tuples; quaternions are (w, x, y, z).
- Source world is Blender (Z up, character faces -Y). Roblox world is Y up, character faces -Z, +X is the
  character's right. BLENDER_TO_ROBLOX maps one to the other (a proper rotation, det +1).
- A pose of an R15 part is its joint-local Transform: rotation R = Ry(ry) * Rx(rx) * Rz(rz) (CFrame.fromEulerAnglesYXZ,
  degrees) and a translation in studs. With the default R15 joint C0/C1 rotations (identity) the world orientation of
  every part is the product of the Transforms down the chain, and the rest pose is all identity (arms hang down).
"""
import math

BLENDER_TO_ROBLOX = ((-1.0, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0))
IDENTITY = ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))


# ---------------------------------------------------------------- vectors / matrices
def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(a):
    return math.sqrt(dot(a, a))


def unit(a):
    n = norm(a)
    if n < 1e-12:
        raise ValueError("zero vector")
    return (a[0] / n, a[1] / n, a[2] / n)


def mmul(a, b):
    return tuple(tuple(sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)) for i in range(3))


def transpose(a):
    return tuple(tuple(a[j][i] for j in range(3)) for i in range(3))


def mvec(a, v):
    return tuple(sum(a[i][k] * v[k] for k in range(3)) for i in range(3))


def det(a):
    return dot(a[0], cross(a[1], a[2]))


def orthonormalize(a):
    """Gram-Schmidt on the columns, so matrices read from float32 sources stay rotations."""
    cols = [(a[0][j], a[1][j], a[2][j]) for j in range(3)]
    c0 = unit(cols[0])
    c1 = unit(tuple(cols[1][i] - dot(cols[1], c0) * c0[i] for i in range(3)))
    c2 = cross(c0, c1)
    return tuple(tuple((c0, c1, c2)[j][i] for j in range(3)) for i in range(3))


def rot_x(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return ((1.0, 0.0, 0.0), (0.0, c, -s), (0.0, s, c))


def rot_y(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return ((c, 0.0, s), (0.0, 1.0, 0.0), (-s, 0.0, c))


def rot_z(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return ((c, -s, 0.0), (s, c, 0.0), (0.0, 0.0, 1.0))


def from_euler_yxz(rx, ry, rz):
    """CFrame.fromEulerAnglesYXZ(rad(rx), rad(ry), rad(rz)) as a rotation matrix (degrees in)."""
    return mmul(mmul(rot_y(ry), rot_x(rx)), rot_z(rz))


def to_euler_yxz(m):
    """Inverse of from_euler_yxz (same branch rule as PoseSample.fromQuat: gimbal puts everything into ry)."""
    sin_x = max(-1.0, min(1.0, -m[1][2]))
    if abs(sin_x) > 1 - 1e-12:
        ry = math.atan2(-m[2][0], m[0][0])
        rz = 0.0
    else:
        ry = math.atan2(m[0][2], m[2][2])
        rz = math.atan2(m[1][0], m[1][1])
    return math.degrees(math.asin(sin_x)), math.degrees(ry), math.degrees(rz)


def shortest_arc(a, b):
    """Rotation matrix taking unit vector a to unit vector b by the shortest arc (no roll about the axis)."""
    a, b = unit(a), unit(b)
    c = dot(a, b)
    if c > 1 - 1e-12:
        return IDENTITY
    if c < -1 + 1e-12:
        # opposite: half turn about any axis perpendicular to a
        axis = cross(a, (1.0, 0.0, 0.0))
        if norm(axis) < 1e-6:
            axis = cross(a, (0.0, 1.0, 0.0))
        axis = unit(axis)
        return axis_angle(axis, 180.0)
    v = cross(a, b)
    k = 1.0 / (1.0 + c)
    return (
        (1 - k * (v[1] ** 2 + v[2] ** 2), k * v[0] * v[1] - v[2], k * v[0] * v[2] + v[1]),
        (k * v[0] * v[1] + v[2], 1 - k * (v[0] ** 2 + v[2] ** 2), k * v[1] * v[2] - v[0]),
        (k * v[0] * v[2] - v[1], k * v[1] * v[2] + v[0], 1 - k * (v[0] ** 2 + v[1] ** 2)),
    )


def axis_angle(axis, deg):
    x, y, z = unit(axis)
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    t = 1 - c
    return (
        (t * x * x + c, t * x * y - s * z, t * x * z + s * y),
        (t * x * y + s * z, t * y * y + c, t * y * z - s * x),
        (t * x * z - s * y, t * y * z + s * x, t * z * z + c),
    )


def rotation_angle(m):
    """Angle in degrees of a rotation matrix."""
    return math.degrees(math.acos(max(-1.0, min(1.0, (m[0][0] + m[1][1] + m[2][2] - 1) / 2))))


# ---------------------------------------------------------------- quaternions
def quat_from_matrix(m):
    t = m[0][0] + m[1][1] + m[2][2]
    if t > 0:
        s = math.sqrt(t + 1) * 2
        q = (s / 4, (m[2][1] - m[1][2]) / s, (m[0][2] - m[2][0]) / s, (m[1][0] - m[0][1]) / s)
    elif m[0][0] > m[1][1] and m[0][0] > m[2][2]:
        s = math.sqrt(1 + m[0][0] - m[1][1] - m[2][2]) * 2
        q = ((m[2][1] - m[1][2]) / s, s / 4, (m[0][1] + m[1][0]) / s, (m[0][2] + m[2][0]) / s)
    elif m[1][1] > m[2][2]:
        s = math.sqrt(1 + m[1][1] - m[0][0] - m[2][2]) * 2
        q = ((m[0][2] - m[2][0]) / s, (m[0][1] + m[1][0]) / s, s / 4, (m[1][2] + m[2][1]) / s)
    else:
        s = math.sqrt(1 + m[2][2] - m[0][0] - m[1][1]) * 2
        q = ((m[1][0] - m[0][1]) / s, (m[0][2] + m[2][0]) / s, (m[1][2] + m[2][1]) / s, s / 4)
    n = math.sqrt(sum(c * c for c in q))
    return tuple(c / n for c in q)


def quat_to_matrix(q):
    w, x, y, z = q
    return (
        (1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)),
        (2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)),
        (2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)),
    )


def quat_slerp(a, b, t):
    """Shortest-path slerp, the rotation CFrame:Lerp produces."""
    d = sum(x * y for x, y in zip(a, b))
    if d < 0:
        b = tuple(-c for c in b)
        d = -d
    if d > 0.999999:
        q = tuple(x + (y - x) * t for x, y in zip(a, b))
    else:
        th = math.acos(d)
        wa, wb = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
        q = tuple(wa * x + wb * y for x, y in zip(a, b))
    n = math.sqrt(sum(c * c for c in q))
    return tuple(c / n for c in q)


def quat_angle_deg(a, b):
    d = abs(sum(x * y for x, y in zip(a, b)))
    return math.degrees(2 * math.acos(min(1.0, d)))


# ---------------------------------------------------------------- retargeting
def world_delta(w_pose, w_rest):
    """World-space rotation delta of a bone: the rotation that carries its rest orientation to its pose orientation."""
    return mmul(w_pose, transpose(w_rest))


def to_roblox(m_blender):
    """Conjugate a Blender-world rotation into the Roblox world."""
    return mmul(mmul(BLENDER_TO_ROBLOX, m_blender), transpose(BLENDER_TO_ROBLOX))


def rest_alignment(source_dir_blender, r15_dir_roblox):
    """M such that M * r15_dir = source rest direction (in Roblox axes), shortest arc. Rest-pose correction: the source
    may rest as a T-pose while R15 rests with arms down."""
    return shortest_arc(r15_dir_roblox, mvec(BLENDER_TO_ROBLOX, unit(source_dir_blender)))


def part_world_orientation(delta_blender, alignment):
    """World orientation of the R15 part: O = D_roblox * M (see module doc of the converter)."""
    return mmul(to_roblox(delta_blender), alignment)


def local_rotation(parent_world, child_world):
    return mmul(transpose(parent_world), child_world)


def position_delta(pos_pose, pos_rest, scale):
    """Translation of the pelvis in Roblox axes: Blender metres -> studs, relative to the rest position."""
    d = tuple(pos_pose[i] - pos_rest[i] for i in range(3))
    return tuple(c * scale for c in mvec(BLENDER_TO_ROBLOX, d))


# ---------------------------------------------------------------- key reduction
def unwrap_euler(prev, cur):
    """Pick the equivalent YXZ Euler triple of `cur` closest to `prev` (adds 360 multiples, tries the alternate
    solution (180 - rx, ry + 180, rz + 180))."""
    def near(a, b):
        return a + 360.0 * round((b - a) / 360.0)

    options = [cur, (180.0 - cur[0], cur[1] + 180.0, cur[2] + 180.0)]
    best = None
    for opt in options:
        cand = tuple(near(opt[i], prev[i]) for i in range(3))
        cost = sum(abs(cand[i] - prev[i]) for i in range(3))
        if best is None or cost < best[0]:
            best = (cost, cand)
    return best[1]


def decimate(times, quats, positions, tol_deg, tol_pos, force=()):
    """Indices to keep so that linear-in-time slerp/lerp between kept samples stays within the tolerances at every
    sample. Endpoints and `force` indices are always kept. Greedy split at the worst sample (Ramer-Douglas-Peucker)."""
    n = len(times)
    keep = {0, n - 1} | {i for i in force if 0 <= i < n}
    stack = []
    marks = sorted(keep)
    for a, b in zip(marks, marks[1:]):
        stack.append((a, b))
    while stack:
        a, b = stack.pop()
        if b - a < 2:
            continue
        worst, worst_i = 0.0, -1
        span = times[b] - times[a]
        for i in range(a + 1, b):
            u = (times[i] - times[a]) / span if span > 0 else 0.0
            ang = quat_angle_deg(quat_slerp(quats[a], quats[b], u), quats[i])
            pos = math.sqrt(sum((positions[a][k] + (positions[b][k] - positions[a][k]) * u - positions[i][k]) ** 2 for k in range(3)))
            # normalise both errors by their tolerance so one scale ranks them
            score = max(ang / tol_deg, pos / tol_pos if tol_pos > 0 else 0.0)
            if score > worst:
                worst, worst_i = score, i
        if worst > 1.0:
            keep.add(worst_i)
            stack.append((a, worst_i))
            stack.append((worst_i, b))
    return sorted(keep)


def max_reconstruction_error(times, quats, positions, kept):
    """(max degrees, max studs) of the reduced curve against all samples."""
    max_a = max_p = 0.0
    for a, b in zip(kept, kept[1:]):
        span = times[b] - times[a]
        for i in range(a, b + 1):
            u = (times[i] - times[a]) / span if span > 0 else 0.0
            max_a = max(max_a, quat_angle_deg(quat_slerp(quats[a], quats[b], u), quats[i]))
            max_p = max(max_p, math.sqrt(sum((positions[a][k] + (positions[b][k] - positions[a][k]) * u - positions[i][k]) ** 2 for k in range(3))))
    return max_a, max_p


def sample_times(frame_count_seconds, fps):
    """Sample times 0, 1/fps, ... covering the duration; the last sample lands exactly on the duration."""
    n = int(math.floor(frame_count_seconds * fps + 1e-9))
    times = [i / fps for i in range(n + 1)]
    if frame_count_seconds - times[-1] > 1e-6:
        times.append(frame_count_seconds)
    return times


# ---------------------------------------------------------------- R15 forward kinematics (preview and validation)
def r15_forward(rig, parents, locals_):
    """World (rotation, centre) of every part. rig: profile r15Rig (c0, c1, size per part), parents: part -> parent,
    locals_: part -> (rx, ry, rz, x, y, z). The root is the LowerTorso centre at the origin when unposed:
    Part1 = Part0 * C0 * Transform * C1^-1 with identity C0/C1 rotations."""
    result = {}

    def solve(part):
        if part in result:
            return result[part]
        pose = locals_.get(part, (0, 0, 0, 0, 0, 0))
        rt = from_euler_yxz(pose[0], pose[1], pose[2])
        tp = (pose[3], pose[4], pose[5])
        j = rig[part]
        parent = parents[part]
        if parent == "HumanoidRootPart":
            r0, p0 = IDENTITY, (0.0, 0.0, 0.0)
        else:
            r0, p0 = solve(parent)
        o1 = mmul(r0, rt)
        c0 = tuple(a + b for a, b in zip(j["c0"], tp))
        a = mvec(r0, c0)
        b = mvec(o1, j["c1"])
        pos = tuple(p0[i] + a[i] - b[i] for i in range(3))
        result[part] = (o1, pos)
        return result[part]

    for part in parents:
        if part != "HumanoidRootPart":
            solve(part)
    return result


def foot_sole_height(rig, fk, part):
    """Lowest y of a foot box and its centre (x, z)."""
    rot, pos = fk[part]
    sx, sy, sz = rig[part]["size"]
    low = min(
        pos[1] + rot[1][0] * ix * sx / 2 + rot[1][1] * iy * sy / 2 + rot[1][2] * iz * sz / 2
        for ix in (-1, 1) for iy in (-1, 1) for iz in (-1, 1)
    )
    return low, (pos[0], pos[2])
