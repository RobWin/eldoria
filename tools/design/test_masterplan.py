# -*- coding: utf-8 -*-
"""Tests of the check functions of masterplan.py (no terrain needed): py -I tools/design/test_masterplan.py"""
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import masterplan as M  # noqa: E402


class Fake:
    """A flat plan: height 10 everywhere, optional wet strip x0 < x < x1 and a wall of height 100 at x > wall."""

    def __init__(self, strip=None, wall=None):
        self.strip, self.wall = strip, wall
        self.pois, self.starts, self.exits, self.roads, self.chains, self.zones, self.missions = {}, {}, {}, [], [], [], []
        self.volcano = {"x": 5000.0, "z": 5000.0, "radius": 100.0}

    def wet(self, x, z, walls=True):
        return bool(self.strip and self.strip[0] < x < self.strip[1])

    def height(self, x, z):
        return 100.0 if self.wall is not None and x > self.wall else 10.0


class WalkableTest(unittest.TestCase):
    def test_flat_ground_is_walkable(self):
        self.assertTrue(M.walkable(Fake(), (0, 0), (1500, 0)))

    def test_narrow_water_one_sample_passes(self):
        self.assertTrue(M.walkable(Fake(strip=(700, 720)), (0, 0), (1500, 0)))  # step 31 studs: one sample

    def test_wide_water_fails(self):  # negative: more than one water sample
        self.assertFalse(M.walkable(Fake(strip=(500, 900)), (0, 0), (1500, 0)))

    def test_wall_fails(self):  # negative: a jump over slope 1 per step
        self.assertFalse(M.walkable(Fake(wall=700), (0, 0), (1500, 0)))

    def test_start_on_water_fails(self):
        self.assertFalse(M.walkable(Fake(strip=(-10, 10)), (0, 0), (1500, 0)))


class ChainWalkTest(unittest.TestCase):
    def plan(self, passes):
        P = Fake()
        P.chains = [{"id": "c", "width": 60, "points": [[700, -1000], [700, 1000]], "passes": passes}]
        return P

    def test_line_across_a_chain_fails(self):  # negative: thin chain (one sample at most) still blocks
        self.assertFalse(M.walkable(self.plan([{"x": 700, "z": 900, "width": 100}]), (0, 0), (1500, 0)))

    def test_line_through_a_pass_passes(self):
        self.assertTrue(M.walkable(self.plan([{"x": 700, "z": 0, "width": 200}]), (0, 0), (1500, 0)))

    def test_line_beside_the_chain_passes(self):
        self.assertTrue(M.walkable(self.plan([{"x": 700, "z": 900, "width": 100}]), (0, 1200), (1500, 1200)))


class CountedExitTest(unittest.TestCase):
    def test_window(self):
        P = Fake()
        P.starts = {"s": {"x": 0, "z": 0}}
        P.exits = {"near": {"x": 1000, "z": 0}, "ok1": {"x": 1200, "z": 0}, "ok2": {"x": 2500, "z": 0}, "far": {"x": 2600, "z": 0}}
        self.assertEqual(M.counted_exits(P, "s"), ["ok1", "ok2"])


class MissionTest(unittest.TestCase):
    def plan(self, spots):
        P = Fake()
        P.pois = {"p%d" % i: {"x": x, "z": z, "radius": 40} for i, (x, z) in enumerate(spots)}
        P.missions = [{"id": "m%d" % i, "site": "p%d" % i, "type": "clear", "realm": "human"} for i in range(len(spots))]
        return P

    ROUTE = [(0.0, 0.0), (2000.0, 0.0)]

    def test_two_missions_apart_pass(self):
        hits = M.route_hits(self.plan([(500, 50), (1200, -100)]), self.ROUTE)
        self.assertTrue(M.enough_missions(hits))

    def test_too_close_together_fails(self):  # negative: 100 studs apart
        hits = M.route_hits(self.plan([(1000, 0), (1100, 0)]), self.ROUTE)
        self.assertEqual(len(hits), 2)
        self.assertFalse(M.enough_missions(hits))

    def test_too_far_from_route_or_near_end_fails(self):  # negative
        hits = M.route_hits(self.plan([(500, 400), (100, 0), (1950, 0)]), self.ROUTE)
        self.assertEqual(hits, [])

    def test_engine_types_do_not_count(self):
        P = self.plan([(500, 0), (1200, 0)])
        for m in P.missions:
            m["type"] = "rescue"
        self.assertEqual(M.route_hits(P, self.ROUTE), [])


class ZoneTest(unittest.TestCase):
    def plan(self):
        P = Fake()
        P.pois = {"site": {"x": 0.0, "z": 0.0, "radius": 100.0}}
        P.roads = [{"id": "r", "kind": "main", "points": [[-500, 300], [500, 300]]}]
        return P

    def test_free_zone(self):
        z = {"id": "z", "x": 1500.0, "z": 1500.0, "w": 100, "d": 100}
        self.assertEqual(M.zone_problems(self.plan(), z), [])

    def test_overlapping_a_site_fails(self):  # negative
        z = {"id": "z", "x": 50.0, "z": 50.0, "w": 100, "d": 100}
        self.assertTrue(any("site" in p for p in M.zone_problems(self.plan(), z)))

    def test_reserve_is_checked_not_only_the_kit(self):  # negative: the kit is free, its reserve touches the road
        z = {"id": "z", "x": 0.0, "z": 600.0, "w": 100, "d": 100, "reserve": [400, 700]}
        self.assertTrue(any("road" in p for p in M.zone_problems(self.plan(), z)))

    def test_overlapping_zone_fails(self):  # negative
        a = {"id": "a", "x": 1500.0, "z": 1500.0, "w": 100, "d": 100}
        b = {"id": "b", "x": 1560.0, "z": 1500.0, "w": 100, "d": 100}
        self.assertTrue(any("zone" in p for p in M.zone_problems(self.plan(), b, [a, b])))


class ChainTest(unittest.TestCase):
    def test_pass_cuts_the_chain(self):
        ch = {"points": [[0, 0], [1000, 0]], "width": 60, "passes": [{"x": 500, "z": 0, "width": 200}]}
        segs = M.chain_segments(ch)
        self.assertEqual(len(segs), 2)
        self.assertTrue(all(abs(p[0] - 500) > 99 for s in segs for p in s))

    def test_three_passes_is_a_problem(self):  # negative
        P = Fake()
        P.chains = [{"id": "c", "width": 60, "points": [[0, 0], [1000, 0]], "passes": [{"x": i * 200, "z": 0, "width": 50} for i in range(1, 4)]}]
        self.assertTrue(M.chain_problems(P))


class OverlayTest(unittest.TestCase):
    BASE = os.path.join(M.BASE)

    def test_missing_reference_fails(self):  # negative: the overlay points at a site that does not exist
        P = M.Plan(ov={"missions": [{"id": "x", "site": "camp_does_not_exist", "type": "clear", "realm": "human"}]})
        self.assertTrue(any("camp_does_not_exist" in e for e in P.errors))

    def test_existing_reference_passes(self):
        P = M.Plan(ov={"missions": [{"id": "x", "site": "camp_01", "type": "clear", "realm": "dwarf"}]})
        self.assertEqual(P.errors, [])

    def test_base_hashes_match(self):
        self.assertEqual(M.verify_sums(), [])


class PngTest(unittest.TestCase):
    def test_roundtrip(self):
        rows = [bytes([i, 0, 0, 0, i, 0] * 2) for i in range(4)]
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "t.png")
            M.write_png(p, 4, 4, rows, 2, 8)
            w, h, bits, ct, back = M.read_png(p)
        self.assertEqual((w, h, bits, ct), (4, 4, 8, 2))
        self.assertEqual([bytes(r) for r in back], rows)


if __name__ == "__main__":
    unittest.main(verbosity=2)
