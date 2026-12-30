# -*- coding: utf-8 -*-
"""Tests of masterplan_terrain.py on small synthetic grids: py -I tools/design/test_masterplan_terrain.py"""
import array
import math
import os
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import compact_generator as CG  # noqa: E402
import masterplan as M  # noqa: E402
import masterplan_terrain as T  # noqa: E402

SIZE = 129  # 1024 x 1024 studs


class Small(unittest.TestCase):
    def setUp(self):
        for mod in (CG, M):
            for name, val in (("N", SIZE), ("EXT", (SIZE - 1) * CG.STEP / 2)):
                p = mock.patch.object(mod, name, val)
                p.start()
                self.addCleanup(p.stop)

    def ground(self, fn):
        xs = [i * CG.STEP - CG.EXT for i in range(SIZE)]
        return T.ground([array.array("f", [fn(x, z) for x in xs]) for z in xs], bytearray(SIZE * SIZE))

    def copy(self, t):
        return T.ground([array.array("f", row) for row in t.H], t.lava)

    def mats(self):
        return [bytearray(SIZE) for _ in range(SIZE)]


def road(y, stub=False, z=0.0, deck=(), rid="r"):
    pts = [(-400.0 + 8 * i, z) for i in range(len(y))]
    return dict(id=rid, kind="path", pts=pts, y=list(y), deck=set(deck), span=set(sorted(deck)[1:-1]), stub=stub)


def pad(x, z, want, flat=70.0, pid="p"):
    return dict(id=pid, x=x, z=z, flat=flat, paint=60.0, want=want)


class SolveTest(unittest.TestCase):
    def chain(self, n, length=8.0):
        adj = [[] for _ in range(n)]
        for i in range(n - 1):
            adj[i].append((i + 1, length))
            adj[i + 1].append((i, length))
        return adj

    def test_fixed_nodes_keep_their_height_and_the_grade_holds(self):
        want = [10.0] + [90.0] * 9 + [12.0]
        y, clash = T.solve(want, [True] + [False] * 9 + [True], self.chain(11))
        self.assertEqual((y[0], y[-1], clash), (10.0, 12.0, []))
        self.assertLessEqual(max(abs(a - b) for a, b in zip(y, y[1:])), T.GRADE * 8 + 1e-6)

    def test_impossible_fixed_nodes_are_reported(self):  # negative
        y, clash = T.solve([0.0, 0.0, 100.0], [True, False, True], self.chain(3))
        self.assertEqual((y[0], y[2], clash), (0.0, 100.0, [1]))


class JointHeightsTest(Small):
    def test_far_samples_and_bridge_stay_and_the_pad_follows(self):
        r = road([20.0] * 101, deck=range(40, 45))
        p = pad(0.0, 0.0, 80.0)
        T.solve_all([r], [p], [], bytearray(SIZE * SIZE))
        self.assertEqual([r["y"][i] for i in range(40, 45)], [20.0] * 5)
        self.assertLess(p["y"], 80.0)  # the bridge end lies at the pad edge
        self.assertLessEqual(max(abs(a - b) for a, b in zip(r["y"], r["y"][1:])), T.GRADE * 8 + 1e-6)

    def test_base_road_without_pull_does_not_move_even_when_too_steep(self):
        r = road([20.0 + 4 * (i > 50) for i in range(101)])
        T.solve_all([r], [pad(0.0, 300.0, 50.0)], [], bytearray(SIZE * SIZE))
        self.assertEqual(r["y"], r["y0"])

    def test_new_pad_is_not_dragged_by_a_fixed_neighbour(self):
        p = pad(100.0, 0.0, 100.0)
        T.solve_all([], [p], [("old", -60.0, 0.0, 70.0, 20.0)], bytearray(SIZE * SIZE))
        self.assertEqual(p["y"], 100.0)


class StampTest(Small):
    def run_pads(self, t, roads, pads, old):
        pinned = T.disc_mask(t, [o[1:4] for o in old])
        newpad = T.disc_mask(t, [(a["x"], a["z"], a["flat"]) for a in pads])
        T.solve_all(roads, pads, old, pinned)
        T.stamp_pads_and_roads(t, roads, pads, old, pinned, newpad)
        return pinned

    def test_pad_flat_base_pad_and_water_untouched(self):
        t0 = self.ground(lambda x, z: -5.0 if x > 200 else 60.0 + 0.4 * z)
        old = [("old", 0.0, 200.0, 70.0, 140.0)]
        for r, c, _ in t0.disc(0.0, 200.0, 70.0):
            t0.H[r][c] = 140.0
        t, p = self.copy(t0), pad(0.0, 0.0, 60.0)
        pinned = self.run_pads(t, [], [p], old)
        self.assertEqual({t.H[r][c] for r, c, _ in t.disc(0.0, 0.0, 70.0)}, {60.0})
        same = [k for k in range(SIZE * SIZE) if pinned[k] or t0.wet_px(k // SIZE, k % SIZE)]
        self.assertTrue(all(t.H[k // SIZE][k % SIZE] == t0.H[k // SIZE][k % SIZE] for k in same))

    def test_road_ground_follows_the_solved_height(self):
        t0 = self.ground(lambda x, z: 30.0)
        t, p, r = self.copy(t0), pad(0.0, 0.0, 60.0), road([30.0] * 101)
        self.run_pads(t, [r], [p], [])
        bad, before, worst = T.steep_segments(t0, t, [r])
        self.assertEqual((bad, before), ([], 0))
        self.assertGreater(worst, 0.1)
        self.assertAlmostEqual(t.at(0.0, 0.0), p["y"], 3)

    def test_worse_segment_is_found_and_an_old_one_is_not(self):  # negative
        t0 = self.ground(lambda x, z: 30.0 if x < 0 else 34.0)
        r = road([30.0 if i < 50 else 34.0 for i in range(101)])
        r["y0"] = r["y"]
        self.assertEqual(T.steep_segments(t0, t0, [r])[:2], ([], 1))
        t = self.copy(t0)
        for row in t.H:
            row[80] += 9.0
        self.assertTrue(T.steep_segments(t0, t, [r])[0])


    def test_ramp_to_a_base_pad_stays_between_ground_and_batter(self):
        # a high slope behind the new pad, the base pad far below on the other side: the batter hardly cuts the slope, the ramp must not cut deeper
        t0 = self.ground(lambda x, z: 200.0 + max(0.0, 1.05 * (x - 70.0)))
        old = [("old", -180.0, 0.0, 70.0, 20.0)]
        for r, c, _ in t0.disc(-180.0, 0.0, 70.0):
            t0.H[r][c] = 20.0
        t, p = self.copy(t0), pad(0.0, 0.0, 200.0)
        self.run_pads(t, [], [p], old)
        cut = 0
        for r, c, d in t0.disc(0.0, 0.0, 70.0 + T.ZONE - 1):
            if d > 70.0 and c * CG.STEP - CG.EXT > 0:
                was, e = t0.H[r][c], d - 70.0
                clamp = min(p["y"] + T.batter(e), max(p["y"] - T.batter(e), was))
                self.assertGreaterEqual(t.H[r][c], min(was, clamp) - 1e-3)
                self.assertLessEqual(t.H[r][c], max(was, clamp) + 1e-3)
                cut += t.H[r][c] < was - 0.05
        self.assertGreater(cut, 50)

    def test_no_wall_where_roads_of_different_height_compete(self):
        t0 = self.ground(lambda x, z: 26.0 if z < -40 else 146.0 if z > 40 else 86.0 + 1.5 * z)
        low, high = road([26.0] * 101, z=-40.0, rid="low"), road([146.0] * 101, z=40.0, rid="high")
        for rd, y0 in ((low, 30.0), (high, 140.0)):  # both moved
            rd["y0"] = [y0] * 101
        t, none = self.copy(t0), bytearray(SIZE * SIZE)
        _, duty = T.stamp_pads_and_roads(t, [low, high], [], [], none, none)
        col = [t.H[r][SIZE // 2] for r in range(SIZE)]
        self.assertLess(max(abs(a - b) for a, b in zip(col, col[1:])), 40.0)  # a hard switch between the two batters: 60 and more
        self.assertAlmostEqual(t.at(0.0, 40.0), 146.0, 2)
        self.assertTrue(duty)
        self.assertEqual(T.broken_steps(t.H, t.H, duty, ()), [])


class BlendTest(unittest.TestCase):
    LOW, HIGH = (75.0, 26.0, False, 138.0), (75.0, 205.0, True, 138.0)

    def test_swapping_the_nearest_road_makes_no_jump(self):
        a = T.blend_roads(90.0, 90.0, [(74.99, 26.0, True, 138.0), (75.01, 205.0, True, 138.0)])
        b = T.blend_roads(90.0, 90.0, [(75.01, 26.0, True, 138.0), (74.99, 205.0, True, 138.0)])
        self.assertAlmostEqual(a, b, 1)

    def test_result_lies_between_ground_and_clamps(self):
        for h in (0.0, 90.0, 300.0):
            clamps = [min(y + T.road_batter(e), max(y - T.road_batter(e), h)) for e, y, _, _ in (self.LOW, self.HIGH)]
            got = T.blend_roads(h, h, [self.LOW, self.HIGH])
            self.assertTrue(min(clamps + [h]) <= got <= max(clamps + [h]))

    def test_the_nearest_road_wins_at_its_edge(self):
        for e in (4.0, 1.0, 0.1):
            got = T.blend_roads(300.0, 300.0, [(e, 26.0, True, 138.0), (60.0, 205.0, True, 138.0)])
            self.assertLess(abs(got - 26.0), T.road_batter(e) + 0.1 * e * e + 0.1)

    def test_a_road_that_did_not_move_keeps_the_base_ground(self):
        self.assertEqual(T.blend_roads(190.0, 190.0, [(5.0, 26.0, False, 138.0)]), 190.0)
        self.assertLess(T.blend_roads(190.0, 40.0, [(5.0, 26.0, False, 138.0)]), 41.0)  # but a new fill beside it is cut

    def test_a_road_at_its_reach_has_no_weight(self):
        near = (20.0, 50.0, True, 138.0)
        self.assertAlmostEqual(T.blend_roads(90.0, 90.0, [near, (137.99, 900.0, True, 138.0)]), T.blend_roads(90.0, 90.0, [near]), 3)


class SmoothTest(Small):
    def cliff(self, kind):
        """A new step of 30 studs in the middle of the grid; the 8 columns on both sides were built by kind."""
        t0 = self.ground(lambda x, z: 100.0)
        t, mid = self.copy(t0), SIZE // 2
        for row in t.H:
            for c in range(mid, SIZE):
                row[c] = 130.0
        duty = {r * SIZE + c: [(kind, 5.0)] for r in range(SIZE) for c in range(mid - 8, SIZE)}
        for r in range(SIZE):  # the high side joins the base height again outside of the test columns
            for c in range(mid + 8, SIZE):
                t0.H[r][c] = 130.0
        return t0, t, duty

    def test_road_slope_is_relaxed_within_the_limit(self):
        t0, t, duty = self.cliff("road")
        self.assertTrue(T.broken_steps(t0.H, t.H, duty, ()))
        self.assertTrue(T.smooth_roads(t0.H, t.H, duty, bytearray(SIZE * SIZE)))
        self.assertEqual(T.broken_steps(t0.H, t.H, duty, ()), [])

    def test_fixed_pixels_and_pad_slopes_do_not_move(self):  # negative
        t0, t, duty = self.cliff("pad")
        before = [list(row) for row in t.H]
        self.assertEqual(T.smooth_roads(t0.H, t.H, duty, bytearray(SIZE * SIZE)), set())
        self.assertEqual([list(row) for row in t.H], before)
        t0, t, duty = self.cliff("road")
        fixed = bytearray(SIZE * SIZE)
        for r in range(SIZE):
            fixed[r * SIZE + SIZE // 2] = 1
        T.smooth_roads(t0.H, t.H, duty, fixed)
        self.assertEqual({row[SIZE // 2] for row in t.H}, {130.0})

    def test_road_strip_covers_what_a_road_height_is_read_from(self):
        t, rd = self.ground(lambda x, z: 0.0), road([0.0] * 101, z=3.0)
        strip = T.road_strip(t, [rd])
        for x, z in rd["pts"]:
            r, c = int((z + CG.EXT) // CG.STEP), int((x + CG.EXT) // CG.STEP)
            self.assertTrue(all(strip[(r + i) * SIZE + c + j] for i in (0, 1) for j in (0, 1)))


class StepCheckTest(Small):
    def test_pit_is_found_and_a_batter_is_not(self):
        t0 = self.ground(lambda x, z: 100.0)
        t, duty = self.copy(t0), {}
        for r, c, d in t.disc(0.0, 0.0, 150.0):  # a correct pad cut
            t.H[r][c] = min(100.0, 60.0 + T.batter(max(0.0, d - 70.0)))
            duty[r * SIZE + c] = [("pad", max(0.0, d - 70.0))]
        self.assertEqual(T.broken_steps(t0.H, t.H, duty, ()), [])
        k = CG.px_of((104.0, 0.0))
        t.H[k // SIZE][k % SIZE] -= 60.0  # negative
        bad = T.broken_steps(t0.H, t.H, duty, ())
        self.assertIn(k, {q[0] for q in bad})
        self.assertGreater(max(q[2] - q[3] for q in bad), 40.0)
        self.assertEqual(T.broken_steps(t0.H, t.H, duty, {q[0] for q in bad}), [])  # chain pixels are left out

    def test_step_of_the_base_map_is_allowed_and_a_larger_one_is_not(self):
        t0 = self.ground(lambda x, z: 100.0 if x < 0 else 140.0)
        t = self.copy(t0)
        for row in t.H:
            row[SIZE // 2] -= 5.0
        self.assertEqual(len(T.broken_steps(t0.H, t.H, {}, ())), 3 * SIZE - 2)  # towards the untouched side only
        for row in t.H:
            row[SIZE // 2] += 5.0
            row[SIZE // 2 - 1] += 5.0
        self.assertTrue(all(q[1] % SIZE == SIZE // 2 - 2 for q in T.broken_steps(t0.H, t.H, {}, ())))

    def test_exemption_covers_only_its_box_and_neighbour_kind(self):
        a, b = CG.px_of((0.0, 0.0)), CG.px_of((80.0, 0.0))
        bad = [(a, a + 1, 30.0, 8.0), (a, a - 1, 30.0, 8.0), (b, b + 1, 30.0, 8.0)]
        left, used = T.split_exempt(bad, lambda k: k == a + 1, bytearray(SIZE * SIZE), [("shore", -8, -8, 8, 8, "wet", "why")])
        self.assertEqual((left, used), (bad[1:], {"shore": bad[:1]}))

    def test_zone_change_counts_the_reserve(self):
        t0 = self.ground(lambda x, z: 100.0)
        t = self.copy(t0)
        t.H[SIZE // 2][SIZE // 2] += 7.0
        t.H[0][0] += 50.0  # outside
        self.assertEqual(T.zone_change(t0.H, t.H, dict(x=0, z=0, w=80, d=40, reserve=None)), (11 * 5, 1, 7.0))


class ChainTest(Small):
    CHAIN = dict(id="c", width=60, points=[[0, -512], [0, 512]], passes=[dict(x=0, z=0, width=200)])

    def build(self, fn, keep=None):
        t0 = self.ground(fn)
        t, mats = self.copy(t0), self.mats()
        foot, st = T.raise_chains(t, mats, [self.CHAIN], keep or bytearray(SIZE * SIZE), 1149.0)
        return t0, t, mats, foot, st

    def leaks(self, t):
        return [T.leaks(CG.Walk(t.H, t.lava, set()), t, seg) for seg in M.chain_segments(self.CHAIN)]

    def test_blocks_on_flat_and_sloping_ground(self):
        for fn in (lambda x, z: 20.0, lambda x, z: 300.0 + 0.5 * x, lambda x, z: 300.0 + 0.9 * z, lambda x, z: 400.0 + 0.7 * x + 0.7 * z):
            t0, t, mats, foot, st = self.build(fn)
            self.assertTrue(all(self.leaks(t0)))
            self.assertEqual(self.leaks(t), [0, 0])
            self.assertGreaterEqual(st["rise_min"], T.RIDGE_EDGE)

    def test_a_gentle_ridge_would_leak(self):  # negative: the check sees a slope of 0.9 per stud as walkable
        t = self.ground(lambda x, z: 20.0 + max(0.0, 0.9 * (30.0 - abs(x))))
        self.assertTrue(all(self.leaks(t)))

    def test_pass_stays_open_and_full_height_reaches_the_cut(self):
        _, t, mats, foot, _ = self.build(lambda x, z: 20.0)
        walk = CG.Walk(t.H, t.lava, set())
        got, far = T.pass_open(walk, t, self.CHAIN, self.CHAIN["passes"][0])
        self.assertEqual(got, far)
        self.assertGreater(far, 0)
        last = min(foot, key=lambda k: abs((k // SIZE) * CG.STEP - CG.EXT))
        self.assertGreaterEqual(t.H[last // SIZE][last % SIZE], 20.0 + T.RIDGE_EDGE)
        self.assertEqual(mats[last // SIZE][last % SIZE], CG.MID["Rock"])

    def test_closed_pass_is_found(self):  # negative
        t = self.ground(lambda x, z: 80.0 if abs(x) < 30 else 20.0)
        self.assertEqual(T.pass_open(CG.Walk(t.H, t.lava, set()), t, self.CHAIN, self.CHAIN["passes"][0])[0], 0)

    def test_water_and_kept_pixels_do_not_rise(self):
        keep = bytearray(SIZE * SIZE)
        for c in range(SIZE):
            keep[20 * SIZE + c] = 1
        t0, t, _, foot, st = self.build(lambda x, z: -5.0 if 300 < z < 350 else 20.0, keep)
        same = [k for k in foot if keep[k] or t0.H[k // SIZE][k % SIZE] < 0.3]
        self.assertTrue(same)
        self.assertEqual(st["skipped"], len(same))
        self.assertTrue(all(t.H[k // SIZE][k % SIZE] == t0.H[k // SIZE][k % SIZE] for k in same))


class FilesTest(Small):
    def test_roundtrip_keeps_every_value_and_the_edges(self):
        half = (SIZE + 1) // 2
        info = dict(y_min=-100.0, y_max=1150.0, tiles=[dict(name="tile_%d%d" % (a, b), heightmap="tile_%d%d_heightmap.png" % (a, b),
                    colormap="tile_%d%d_colormap_import.png" % (a, b), pixel_window=dict(col0=b * (half - 1), row0=a * (half - 1), width=half, height=half))
                    for a in (0, 1) for b in (0, 1)])
        t, mats = self.ground(lambda x, z: 500.0 + 300 * math.sin(x / 90.0) * math.cos(z / 70.0)), self.mats()
        mats[64][64] = CG.MID["Rock"]
        Q = T.quantize(t.H, info)
        with tempfile.TemporaryDirectory() as d, mock.patch.object(CG, "TILE", half):
            T.write_all(d, Q, mats, info, {"realm": "x"}, {}, t.H)
            self.assertTrue(T.edges_shared(d, info))
            self.assertEqual(M.verify_sums(d), [])
            H, _ = M.load_heights(d)
            self.assertEqual(T.quantize(H, info), Q)
            self.assertEqual(T.load_colours(d, info), mats)

    def test_output_inside_the_plan_folder_is_refused(self):  # negative
        with self.assertRaises(SystemExit):
            T.build(M.BASE)

    def test_foreign_map_folder_is_refused_and_an_earlier_output_is_not(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertIsNone(T.refuse_out(d))
            self.assertIsNone(T.refuse_out(os.path.join(d, "new")))
            open(os.path.join(d, "world.json"), "w").close()
            with self.assertRaises(SystemExit):  # negative
                T.build(d)
            self.assertEqual(os.listdir(d), ["world.json"])
            open(os.path.join(d, T.EXTRA_FILE), "w").close()
            self.assertIsNone(T.refuse_out(d))

    def test_crashed_run_leaves_a_folder_that_is_accepted(self):
        info = dict(y_min=-100.0, y_max=1150.0, tiles=[dict(heightmap="a.png", colormap="b.png", pixel_window=dict(row0=0, col0=0, width=2, height=2))])
        t = self.ground(lambda x, z: 1.0)
        with tempfile.TemporaryDirectory() as d, mock.patch.object(CG, "write_png", side_effect=OSError("disk full")):
            with self.assertRaises(OSError):
                T.write_all(d, T.quantize(t.H, info), self.mats(), info, {}, {}, t.H)
            open(os.path.join(d, "world.json"), "w").close()
            self.assertIsNone(T.refuse_out(d))


if __name__ == "__main__":
    unittest.main()
