# -*- coding: utf-8 -*-
"""Tests of crown_sites.py on the real map and plan (10 to 30 s): py -I tools/design/test_crown_sites.py"""
import copy
import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import crown_sites as C  # noqa: E402

P = C.M.Plan()
P.load_terrain()
PLAN = C.S.PLANS[C.PLAN]()
KITS, SIZES = C.read_kits(), C.read_sizes()
SITES = {s["id"]: s for s in C.build(P, PLAN)}
SLOTS = {b["id"]: b for b in PLAN.b}


def distance(h, p):
    """From the footprint, with its corners written out here: does not use the helpers of the generator."""
    w, d, _ = SIZES[h["kind"]]
    a = math.radians(h["yaw"])
    dx, dz = p[0] - h["x"], p[1] - h["z"]
    right, front = dx * math.cos(a) - dz * math.sin(a), dx * math.sin(a) + dz * math.cos(a)
    return math.hypot(max(abs(right) - w / 2, 0), max(abs(front) - d / 2, 0))


class ListTest(unittest.TestCase):
    def test_sizes_and_kits_are_read(self):
        self.assertEqual(SIZES["hut"], (17.6, 17.6, 0.0))
        self.assertEqual(SIZES["smithy"], (25.6, 17.6, -4.0))
        self.assertEqual(KITS["env-hum-long-house"], ["barn", "barn_small", "hut"])
        self.assertEqual(len(KITS), 7)

    def test_turns(self):
        for name, turn in (("village_koenigsbruecke", 124.6), ("village_muehlfurt", 164.0), ("village_aehrenfeld", 212.9)):
            self.assertAlmostEqual(SITES[name]["turn"], turn, delta=0.2)
            entry = C.to_world(P.pois[name], SITES[name]["turn"], PLAN.entry)
            self.assertLess(math.dist(entry, P.pois[name]["gate"]), 7)  # entry radius 264, gate radius 270

    def test_a_wrong_yaw_of_the_map_is_refused(self):
        Q = copy.copy(P)
        Q.pois = dict(P.pois, village_muehlfurt=dict(P.pois["village_muehlfurt"], yawDeg=164.4))
        with self.assertRaisesRegex(RuntimeError, "yawDeg"):
            C.build_site(Q, PLAN, "village_muehlfurt", KITS, SIZES)

    def test_every_slot_is_placed_or_skipped_with_a_reason(self):
        for s in SITES.values():
            self.assertEqual(sorted(x["slot"] for x in s["houses"] + s["skipped"]), sorted(SLOTS))
            self.assertTrue(all(x["why"] for x in s["skipped"]))
            for h in s["houses"]:
                self.assertIn(h["kind"], KITS[SLOTS[h["slot"]]["kit"]])

    def test_houses_stay_in_their_slots(self):
        for name, s in SITES.items():
            for h in s["houses"]:
                slot, (w, d, _) = SLOTS[h["slot"]], SIZES[h["kind"]]
                o = C.S.OBB(slot["x"], slot["y"], slot["w"], slot["d"], slot["rot"])
                for lx, lz in ((-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)):
                    x, z = C.house_point(h, lx, lz)
                    site = P.pois[name]
                    p = C.S.rot((x - site["x"], site["z"] - z), -C.turn_of(site))
                    self.assertTrue(o.contains(p, 0.05), (name, h, p))

    def test_smithy_door_is_as_near_as_the_slot_allows(self):  # its door is off centre: a wrong sign shows
        for name, s in SITES.items():
            h = next(x for x in s["houses"] if x["kind"] == "smithy")
            slot = SLOTS[h["slot"]]
            old = C.to_world(P.pois[name], C.turn_of(P.pois[name]), (slot["door"]["x"], slot["door"]["y"]))
            self.assertAlmostEqual(math.dist(C.house_point(h, -4.0, 8.8), old), 2.8, delta=0.1)

    def test_seat_falls_back_only_for_size(self):
        slot = dict(id="t", x=0.0, y=0.0, w=28.0, d=20.0, rot=0.0, door=dict(x=0.0, y=-10.0))
        self.assertEqual(C.seat(slot, ["barn", "barn_small", "hut"], SIZES)[0]["kind"], "barn_small")
        seated, why = C.seat(dict(slot, w=16.0), ["barn", "barn_small", "hut"], SIZES)
        self.assertIsNone(seated)
        self.assertEqual(why.count("does not fit"), 3)


class MirrorTest(unittest.TestCase):
    def test_a_mirrored_village_is_found(self):
        for name, s in SITES.items():
            site, t = P.pois[name], C.turn_of(P.pois[name])
            flipped = []
            for h in s["houses"]:
                slot = SLOTS[h["slot"]]
                x, z = C.to_world(site, t, (-slot["x"], slot["y"]))
                flipped.append(dict(h, x=x, z=z, yaw=(t - slot["rot"]) % 360))
            self.assertEqual(C.mirror_problems(site, PLAN, s["houses"], SIZES), [])
            self.assertGreater(len(C.mirror_problems(site, PLAN, flipped, SIZES)), len(flipped))

    def test_a_house_with_its_back_to_the_lane_is_found(self):
        s = SITES["village_aehrenfeld"]
        turned = [dict(s["houses"][5], yaw=(s["houses"][5]["yaw"] + 180) % 360)]
        self.assertTrue(C.mirror_problems(P.pois["village_aehrenfeld"], PLAN, turned, SIZES))


class MapTest(unittest.TestCase):
    def test_missions_starts_exits_and_ground(self):
        for s in SITES.values():
            for h in s["houses"]:
                for m in P.missions:
                    self.assertGreaterEqual(distance(h, C.M.mission_spot(P, m)), C.MISSION_CLEAR - 0.05, (h, m["id"]))
                for place in list(P.starts.values()) + list(P.exits.values()):
                    self.assertGreater(distance(h, (place["x"], place["z"])), place["radius"])
                self.assertFalse(P.wet(h["x"], h["z"]))
                self.assertAlmostEqual(P.height(h["x"], h["z"]), s["padY"], delta=0.1)

    def test_the_torfestung_costs_houses_in_muehlfurt_only(self):
        why = {k: [x for x in s["skipped"] if "m_torfestung" in x["why"]] for k, s in SITES.items()}
        self.assertEqual([k for k, v in why.items() if v], ["village_muehlfurt"])

    def test_obstacles_and_ground_are_found(self):
        s, h = SITES["village_aehrenfeld"], SITES["village_aehrenfeld"]["houses"][0]
        Q = copy.copy(P)
        x, z = h["x"], h["z"]
        for field, thing, word in (
                ("missions", [dict(id="m", at=[x + 60, z])], "mission"),
                ("roads", [dict(id="r", width=14, points=[[x - 200, z], [x + 200, z]])], "road"),
                ("exits", {"E": dict(x=x + 50, z=z, radius=40)}, "in E"),
                ("zones", [dict(id="z", x=x, z=z, w=10, d=10)], "zone")):
            Q = copy.copy(P)
            Q.missions, Q.roads, Q.exits, Q.zones = [], [], {}, []
            self.assertIsNone(C.obstacle_problem(Q, s["id"], h, 17.6, 17.6))
            setattr(Q, field, thing)
            self.assertIn(word, C.obstacle_problem(Q, s["id"], h, 17.6, 17.6))

        class Ground:
            wet = staticmethod(lambda x, z: False)
            height = staticmethod(lambda px, pz: (px - x) * 0.2)
        self.assertIn("differs", C.ground_problem(Ground, h, 17.6, 17.6))
        Ground.wet = staticmethod(lambda x, z: True)
        self.assertIn("wet", C.ground_problem(Ground, h, 17.6, 17.6))

    def test_overlaps_are_found(self):
        a = dict(slot="a", kind="hut", x=0.0, z=0.0, yaw=0.0)
        self.assertEqual(C.overlap_problems([a, dict(a, slot="b", x=20.0)], SIZES), [])
        self.assertIn("a and b overlap", C.overlap_problems([a, dict(a, slot="b", x=19.0)], SIZES))
        self.assertEqual(C.overlap_problems([a, dict(a, slot="b", z=22.0, yaw=180.0)], SIZES),
                         ["b stands in front of the door of a", "a stands in front of the door of b"])


class FileTest(unittest.TestCase):
    def test_the_file_is_up_to_date(self):
        with open(C.OUT, encoding="utf-8") as fh:
            self.assertEqual(fh.read(), C.render(list(SITES.values())))


if __name__ == "__main__":
    unittest.main()
