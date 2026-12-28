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


if __name__ == "__main__":
    unittest.main()
