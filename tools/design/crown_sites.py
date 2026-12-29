# -*- coding: utf-8 -*-
"""Where the houses of the Crown kit stand in the three human villages of the compact map (standard library only).

  py -I tools/design/crown_sites.py            writes tools/studio/crown_sites_data.luau (10 to 30 s)
  py -I tools/design/crown_sites.py --check    exit 1 when that file is stale or a rule is broken

Tests: py -I tools/design/test_crown_sites.py. Studio tool: tools/studio/vr_crownsites.luau. Text: docs/CROWN-HOUSE-KIT.md.

Input   plan `kirchdorf` (settlement_plans.py), map (masterplan.py), kinds (KITS and SMALLER in vr_crownswap.luau), sizes
        (crown_house_data.luau).
Frames  plan: x east, y north, angles counter-clockwise, front of a slot = local -y, entry in the south.
        world: x east, z SOUTH (z = -y), CFrame.new(pos) * CFrame.Angles(0, rad(yaw), 0), front of a house = local +Z. Hence
        yaw = plan rotation + turn (as in parse() of vr_villages.luau) and the entry of an unturned plan looks to +Z.
Turn    one rotation per village that brings the entry to the `gate` of the map. Never a mirror: mirror_problems().
"""
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import masterplan as M  # noqa: E402
import settlement_plans as S  # noqa: E402

STUDIO = os.path.join(os.path.dirname(HERE), "studio")
OUT = os.path.join(STUDIO, "crown_sites_data.luau")
PLAN = "kirchdorf"
SITES = ("village_koenigsbruecke", "village_muehlfurt", "village_aehrenfeld")

TURN_TOLERANCE = 0.2  # degrees between the turn and yawDeg of the map
# Studs between a mission point and the nearest edge of a house. The gate line of the Torfestung is 96 long with the point in its
# middle (docs/QUEST-TORFESTUNG.md): 48, plus 32 for the bandits, their spawn points and the fight.
MISSION_CLEAR = 80.0
ROAD_CLEAR = 4.0  # studs between the edge of a road of the map and a house
MARKER_CLEAR = 10.0  # studs beyond the radius of a start, an exit or another place
MAX_SPREAD = 3.0  # height difference of the ground under a house, as in vr_villages.luau
ROOF = 1.6  # the roof makes a house this much wider and deeper (bounds - footprint)
SWING = 9.0  # studs in front of the house that the door leaf needs, as in vr_crownswap.luau


def read(name):
    with open(os.path.join(STUDIO, name), encoding="utf-8") as fh:
        return fh.read()


def table(text, name):
    found = re.search(r"^local %s = \{\n(.*?)^\}" % name, text, re.M | re.S)
    if not found:
        raise RuntimeError("vr_crownswap.luau has no table " + name)
    return found.group(1)


def read_kits():
    """old kit -> kinds to try, from the swap tool: the same old house becomes the same new house in both tools."""
    text = read("vr_crownswap.luau")
    kits = dict(re.findall(r'\["([\w-]+)"\] = "(\w+)"', table(text, "KITS")))
    smaller = {k: re.findall(r'"(\w+)"', v) for k, v in re.findall(r"(\w+) = \{([^}]*)\}", table(text, "SMALLER"))}
    return {kit: [kind] + smaller.get(kind, []) for kit, kind in kits.items()}


def read_sizes():
    """kind -> width, depth, x of the door (front = +Z)."""
    text = read("crown_house_data.luau")
    text = text[text.index("\n\thouses = {"):]
    out = {}
    for kind, body in re.findall(r"^\t\t(?:\[\")?(\w+)(?:\"\])? = \{\n(.*?)^\t\t\}", text, re.M | re.S):
        w, d = re.search(r"footprint = \{ ([\d.]+), ([\d.]+) \}", body).groups()
        door = re.search(r"doorPoint = \{ (-?[\d.]+)", body).group(1)
        out[kind] = (float(w), float(d), float(door))
    return out


def turn_of(site):
    """Degrees that bring the entry (plan south = world +Z) to the gate: the yaw of the direction centre -> gate."""
    return math.degrees(math.atan2(site["gate"][0] - site["x"], site["gate"][1] - site["z"])) % 360


def to_world(site, turn, p):
    x, y = S.rot(p, turn)
    return (site["x"] + x, site["z"] - y)


def house_point(h, lx, lz):
    """World point of a point in the frame of the house: CFrame.new(x, 0, z) * CFrame.Angles(0, rad(yaw), 0) * (lx, 0, lz)."""
    c, s = math.cos(math.radians(h["yaw"])), math.sin(math.radians(h["yaw"]))
    return (h["x"] + lx * c + lz * s, h["z"] - lx * s + lz * c)


def local_point(h, p):
    c, s = math.cos(math.radians(h["yaw"])), math.sin(math.radians(h["yaw"]))
    dx, dz = p[0] - h["x"], p[1] - h["z"]
    return (dx * c - dz * s, dx * s + dz * c)


def box(h, w, d, lz=0.0, lx=0.0):
    """OBB in the plane (x, z); its angles run from x to z, so against the yaw."""
    x, z = house_point(h, lx, lz)
    return S.OBB(x, z, w, d, -h["yaw"])


def seat(slot, kinds, sizes):
    """The first kind that fits into the slot, front on front, door as near to the old door as the slot allows. In the plan."""
    why = []
    for kind in kinds:
        w, d, door = sizes[kind]
        if w > slot["w"] or d > slot["d"]:
            why.append("%s (%g x %g) does not fit into %g x %g" % (kind, w, d, slot["w"], slot["d"]))
            continue
        # local x of the plan is local x of the house (both to the right of somebody inside who looks to the back)
        old = S.rot((slot["door"]["x"] - slot["x"], slot["door"]["y"] - slot["y"]), -slot["rot"])[0]
        room = (slot["w"] - w) / 2
        lx = max(-room, min(room, old - door))
        ox, oy = S.rot((lx, -(slot["d"] - d) / 2), slot["rot"])
        return dict(kind=kind, at=(slot["x"] + ox, slot["y"] + oy)), None
    return None, "; ".join(why)


def ground_problem(P, h, w, d):
    heights = []
    for i in range(-2, 3):
        for k in range(-2, 3):
            p = house_point(h, i / 4 * w, k / 4 * d)
            if P.wet(*p):
                return "wet, lava or a planned mountain"
            heights.append(P.height(*p))
    if max(heights) - min(heights) > MAX_SPREAD:
        return "ground differs by %.1f studs" % (max(heights) - min(heights))
    return None


def obstacle_problem(P, site_id, h, w, d):
    """What of the map is in the way. Not the loot_zones: they are the whole village circle."""
    here = (0.0, 0.0, w, d)
    for m in P.missions:
        gap = M.rect_circle_gap(here, local_point(h, M.mission_spot(P, m)), MISSION_CLEAR)
        if gap < 0:
            return "%.0f studs from the mission point %s (%.0f are kept free)" % (gap + MISSION_CLEAR, m["id"], MISSION_CLEAR)
    for road in P.roads:
        line = [local_point(h, p) for p in road["points"]]
        if M.rect_polyline_gap(here, line) > road["width"] / 2 + ROAD_CLEAR + 25:
            continue  # far away
        line = M.dense(line, 2.0)  # the gap is measured at the points
        if M.rect_polyline_gap(here, line) < road["width"] / 2 + ROAD_CLEAR:
            return "on the road " + road["id"]
    places = [(k, v) for k, v in P.pois.items() if k != site_id] + list(P.starts.items()) + list(P.exits.items())
    for name, place in places:
        if M.rect_circle_gap(here, local_point(h, (place["x"], place["z"])), place["radius"] + MARKER_CLEAR) < 0:
            return "in " + name
    for zone in P.zones:
        x, z, zw, zd = M.zone_rect(zone)
        if box(h, w, d).overlaps(S.OBB(x, z, zw, zd, 0)):
            return "in the zone " + zone["id"]
    return None


def cross(o, a, b):
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])


def mirror_problems(site, plan, houses, sizes):
    """The plan must arrive turned, not mirrored. Seen from the entry every house must keep its side of the village axis, and
    the door of the NEW house, taken from the frame Studio uses, must be at the front of the slot and on the door's side."""
    out = []
    slots = {b["id"]: b for b in plan.b}
    centre, gate = (site["x"], site["z"]), tuple(site["gate"])
    for h in houses:
        slot = slots[h["slot"]]
        planned = cross((0, 0), plan.entry, (slot["x"], slot["y"]))
        built = -cross(centre, gate, (h["x"], h["z"]))  # y north -> z south turns the sign once
        if abs(planned) > 264 * 20 and planned * built <= 0:
            out.append("%s is on the other side of the village axis" % h["slot"])
        w, d, door = sizes[h["kind"]]
        c = (slot["x"], slot["y"])
        way = (slot["door"]["x"] - c[0], slot["door"]["y"] - c[1])
        # Door of the new house, turned back into the plan by hand (inverse of the map: angle against the gate direction).
        p = house_point(h, door, d / 2)
        back = S.rot((p[0] - centre[0], centre[1] - p[1]), -turn_of(site))
        now = (back[0] - c[0], back[1] - c[1])
        ahead = (now[0] * way[0] + now[1] * way[1]) / math.hypot(*way)
        if ahead < slot["d"] / 2 - 1.5:
            out.append("%s: the door does not look the way of the plan" % h["slot"])
        if S.dist(now, way) > (slot["w"] - w) / 2 + abs(door) + 0.5:
            out.append("%s: the door is %.1f studs from the door of the plan" % (h["slot"], S.dist(now, way)))
    return out


def overlap_problems(houses, sizes):
    """Two houses with their roofs, or a house in the swing of a door."""
    out = []
    for i, a in enumerate(houses):
        wa, da, door = sizes[a["kind"]]
        swing = box(a, SWING, SWING, da / 2 + SWING / 2, door)
        for k, b in enumerate(houses):
            wb, db, _ = sizes[b["kind"]]
            if k > i and box(a, wa + ROOF, da + ROOF).overlaps(box(b, wb + ROOF, db + ROOF)):
                out.append("%s and %s overlap" % (a["slot"], b["slot"]))
            if k != i and swing.overlaps(box(b, wb, db)):
                out.append("%s stands in front of the door of %s" % (b["slot"], a["slot"]))
    return out


def build_site(P, plan, site_id, kits, sizes):
    site = P.pois[site_id]
    turn = turn_of(site)
    off = abs((turn - site["yawDeg"] + 180) % 360 - 180)
    if off > TURN_TOLERANCE:
        raise RuntimeError("%s: turn %.2f, but yawDeg %.2f" % (site_id, turn, site["yawDeg"]))
    houses, skipped = [], []
    for slot in plan.b:
        def skip(why):
            skipped.append(dict(slot=slot["id"], kit=slot["kit"], why=why))
        if slot["kit"] not in kits:
            skip("no Crown house for this kit")
            continue
        seated, why = seat(slot, kits[slot["kit"]], sizes)
        if seated is None:
            skip(why)
            continue
        x, z = to_world(site, turn, seated["at"])
        h = dict(slot=slot["id"], kind=seated["kind"], x=round(x, 2), z=round(z, 2), yaw=round((slot["rot"] + turn) % 360, 2))
        w, d, _ = sizes[h["kind"]]
        why = obstacle_problem(P, site_id, h, w, d) or ground_problem(P, h, w, d)
        if why:
            skip(why)
        else:
            houses.append(h)
    problems = mirror_problems(site, plan, houses, sizes) + overlap_problems(houses, sizes)
    if problems:
        raise RuntimeError("%s: %s" % (site_id, "; ".join(problems[:5])))
    return dict(id=site_id, x=site["x"], z=site["z"], padY=site["padY"], turn=round(turn, 2), houses=houses, skipped=skipped)


def build(P=None, plan=None):
    if P is None:
        P = M.Plan()
        P.load_terrain()
    if P.errors:
        raise RuntimeError("the map has errors: " + "; ".join(P.errors))
    plan = plan or S.PLANS[PLAN]()
    kits, sizes = read_kits(), read_sizes()
    return [build_site(P, plan, i, kits, sizes) for i in SITES]


def render(sites):
    def num(v):
        return "%.10g" % (v + 0.0)

    out = [
        "-- GENERATED by tools/design/crown_sites.py; do not edit by hand. Read by tools/studio/vr_crownsites.luau.",
        "-- Places of the Crown houses in the human villages of the COMPACT map (13312 studs), not of the old 16000 map.",
        "-- x, z = middle of the footprint, yaw in degrees: CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw), 0), front = +Z",
        "-- (frame of crown_house_data.luau). turn = degrees the plan was turned so that its entry looks to the gate.",
        "-- GROUND: there is no y per house. The village pads of the map are flat; padY is their planned height, for comparison",
        "-- only. The tool looks for the ground under every house with rays and refuses more than %g studs of difference." % MAX_SPREAD,
        "-- Every house keeps %g studs from a mission point. skipped: slots of the plan without a house, with the reason." % MISSION_CLEAR,
        "-- stylua: ignore",
        "return {",
        "\tversion = 1,",
        '\tplan = "%s",' % PLAN,
        "\tmissionClear = %g," % MISSION_CLEAR,
        "\tsites = {",
    ]
    for s in sites:
        out += ["\t\t%s = {" % s["id"],
                "\t\t\tx = %s, z = %s, padY = %s, turn = %s," % tuple(num(s[k]) for k in ("x", "z", "padY", "turn")),
                "\t\t\thouses = {"]
        out += ['\t\t\t\t{ slot = "%s", kind = "%s", x = %s, z = %s, yaw = %s },' % (
            h["slot"], h["kind"], num(h["x"]), num(h["z"]), num(h["yaw"])) for h in s["houses"]]
        out += ["\t\t\t},", "\t\t\tskipped = {"]
        out += ['\t\t\t\t{ slot = "%s", kit = "%s", why = "%s" },' % (k["slot"], k["kit"], k["why"]) for k in s["skipped"]]
        out += ["\t\t\t},", "\t\t},"]
    return "\n".join(out + ["\t},", "}", ""])


def main(argv):
    if [a for a in argv if a != "--check"]:
        print(__doc__)
        return 2
    sites = build()
    text = render(sites)
    for s in sites:
        kinds = [h["kind"] for h in s["houses"]]
        print("%s: turn %.2f, %d houses (%s), %d skipped" % (
            s["id"], s["turn"], len(kinds), ", ".join("%d %s" % (kinds.count(k), k) for k in sorted(set(kinds))), len(s["skipped"])))
        for k in s["skipped"]:
            print("   %s %s: %s" % (k["slot"], k["kit"], k["why"]))
    if "--check" in argv:
        try:
            with open(OUT, encoding="utf-8", newline="") as fh:
                old = fh.read().replace("\r\n", "\n")
        except FileNotFoundError:
            old = None
        if old != text:
            print("STALE: run py -I tools/design/crown_sites.py")
            return 1
        print("crown_sites_data.luau is up to date")
        return 0
    with open(OUT, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    print("wrote", OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
