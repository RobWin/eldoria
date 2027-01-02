"""Offline fixture for the registered Orc war axe's documented two-hand hold."""
from math import acos, degrees
from mathutils import Matrix, Vector


def model(spec, weapon, spacing):
    """Put source coordinates in the equipped mesh's bounding-box frame."""
    rendered = spec["predictedRenderedCoordinates"]
    point = {name: Vector(data["studs"]) for name, data in rendered["relativeToBboxCentre"].items()}
    assert (point["grip"] - Vector(weapon["gripPosition"])).length < 0.002
    assert (Vector(rendered["sizeStuds"]) - Vector(weapon["size"])).length < 0.002
    target = point["grip"] + Vector((0, 0, -spacing))
    assert point["gripBandHigh"].z <= target.z <= point["gripBandLow"].z
    # Source head sections give the bit-axis stations, lengthwise limits and half-thickness.
    scale = spec["length"]["studs"] / spec["length"]["metres"]
    centre = Vector(rendered["bboxCentre"]["studs"])
    head = spec["scaling"]["headStations"]
    blade = [Vector((x * width, -station, -spec["measure"]["bboxMin"][1] - head["yc"] - z)) * scale - centre
             for station, top, bottom, width in head["stations"]
             for z in (bottom, (top + bottom) / 2, top) for x in (-1, 0, 1)]
    # Sample the real haft radii at the source stations.
    profile = spec["scaling"]["haft"]["profile"]
    haft = [point["buttEnd"] + Vector((x * radius * spec["scaling"]["haft"]["xscale"],
                                         y * radius, -height)) * scale
            for height, radius in profile
            for x, y in ((0, 0), (0, -1), (0, 1), (-1, 0), (1, 0))]
    half = Vector(weapon["size"]) / 2
    if any(abs(v) > extent + 0.002 for point in (*blade, *haft) for v, extent in zip(point, half)):
        raise ValueError("Axe geometry probes lie outside the registered mesh bounds")
    return target, blade, haft


def project(point, centres, radii):
    """Project onto the intersection of both wrist reach spheres."""
    a, b = centres
    ra, rb = radii
    ab = b - a
    distance = ab.length
    if distance >= ra + rb:
        raise ValueError("No common wrist reach with this weapon orientation")

    def on_ball(centre, radius):
        delta = point - centre
        return centre + delta * (radius / max(radius, delta.length))

    first = on_ball(a, ra)
    if (first - b).length <= rb + 1e-6:
        return first
    second = on_ball(b, rb)
    if (second - a).length <= ra + 1e-6:
        return second
    axis = ab / distance
    along = (ra**2 - rb**2 + distance**2) / (2 * distance)
    circle = a + along * axis
    radial = point - circle
    radial -= axis * radial.dot(axis)
    radial.normalize()
    return circle + radial * max(0, ra**2 - along**2) ** 0.5


def solve(fk, rig, grip, target_offset, joint_point, elbow_solution, outward=False, source_fk=None):
    """Keep weapon orientation and move the right hand only as far as both arms require."""
    hands = {}
    torso = Matrix(fk["UpperTorso"][0])
    source_fk = fk if source_fk is None else source_fk
    for side, attachment in grip.items():
        arm = tuple(side + part for part in ("UpperArm", "LowerArm", "Hand"))
        shoulder = joint_point(fk, rig, "UpperTorso", arm[0])
        elbow = joint_point(fk, rig, arm[0], arm[1])
        wrist = joint_point(fk, rig, arm[1], arm[2])
        upper, lower = (Matrix(fk[part][0]) for part in arm[:2])
        hand = Matrix(source_fk[arm[2]][0])
        lengths = (elbow - shoulder).length, (wrist - elbow).length
        offset = hand @ (attachment - Vector(rig[arm[2]]["c1"]))
        hands[side] = arm, shoulder, elbow, wrist, upper, lower, hand, lengths, offset

    _, rsh, _, _, _, _, _, rl, ro = hands["Right"]
    _, lsh, _, _, _, _, _, ll, lo = hands["Left"]
    # Consider a second fit with predictable outward elbow poles and extra front clearance.
    turn, centre = source_fk["RightHand"]
    desired = Vector(centre) + Matrix(turn) @ grip["Right"]
    if outward:
        desired += torso @ Vector((0, 0, -0.38))
    right_palm = project(desired, (rsh + ro, lsh + lo - target_offset),
                         (sum(rl) - 0.025, sum(ll) - 0.025))
    rotations = {}
    for side, (names, shoulder, elbow, wrist, upper, lower, hand, lengths, grip_offset) in hands.items():
        palm = right_palm if side == "Right" else right_palm + target_offset
        pole = elbow
        if outward:
            side_sign = -1 if side == "Left" else 1
            pole = shoulder + torso @ Vector((side_sign, -0.75, 0.35))
        new_elbow, new_wrist = elbow_solution(shoulder, pole, wrist, palm - grip_offset, *lengths)
        upper = (elbow - shoulder).rotation_difference(new_elbow - shoulder).to_matrix() @ upper
        lower = (wrist - elbow).rotation_difference(new_wrist - new_elbow).to_matrix() @ lower
        rotations.update(zip(names, (torso.transposed() @ upper, upper.transposed() @ lower, lower.transposed() @ hand)))
    return rotations


def clearance(fk, rig, handle, origin, points, exclude):
    """Minimum signed distance of sampled weapon points to core R15 part boxes."""
    locations = [origin + handle @ point for point in points]
    minimum = float("inf")
    for part, (rotation, centre) in fk.items():
        if part in exclude:
            continue
        inverse, half = Matrix(rotation).transposed(), Vector(rig[part]["size"]) / 2
        for point in locations:
            local = inverse @ (point - Vector(centre))
            delta = [abs(v) - h for v, h in zip(local, half)]
            distance = sum(max(0, v)**2 for v in delta)**0.5 + min(0, max(delta))
            minimum = min(minimum, distance)
    return minimum


def step_angle(previous, rotation):
    return degrees(2 * acos(min(1, abs(previous.to_quaternion().dot(rotation.to_quaternion())))))
