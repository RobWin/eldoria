#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Tests for tools/design/render_world_map.py (no rendering).   py -I -B tools/design/test_render_world_map.py"""
import json
import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import render_world_map as R  # noqa: E402


class TransformTests(unittest.TestCase):
    def test_corners_and_centre(self):
        self.assertEqual(R.world_to_px(-R.EXT, -R.EXT), (R.PAD, R.PAD))
        x, y = R.world_to_px(R.EXT, R.EXT)
        self.assertAlmostEqual(x, R.IMG - R.PAD)
        self.assertAlmostEqual(y, R.IMG - R.PAD)
        self.assertEqual(R.world_to_px(0, 0), (R.IMG / 2, R.IMG / 2))

    def test_north_is_up_east_is_right(self):
        self.assertLess(R.world_to_px(0, -100)[1], R.world_to_px(0, 100)[1])
        self.assertLess(R.world_to_px(-100, 0)[0], R.world_to_px(100, 0)[0])

    def test_roundtrip(self):
        for p in ((-4307.3, -780.5), (1730.1, -4282.2), (0, 0)):
            q = R.px_to_world(*R.world_to_px(*p))
            self.assertAlmostEqual(q[0], p[0], 6)
            self.assertAlmostEqual(q[1], p[1], 6)


class StartTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.world = R.load_world()

    def test_sixteen_starts_inside_image(self):
        pts = R.start_points(self.world)
        self.assertEqual(len(pts), 16)
        for s in pts:
            self.assertTrue(40 < s["px"] < R.IMG - 40, s)
            self.assertTrue(80 < s["py"] < R.IMG - 40, s)

    def test_four_per_realm(self):
        realms = [s["realm"] for s in R.start_points(self.world)]
        for r in ("dwarf", "orc", "human", "elf"):
            self.assertEqual(realms.count(r), 4)

    def test_doc_is_json_with_sha(self):
        doc = R.start_points_doc(self.world, R.world_sha256())
        json.dumps(doc)
        self.assertEqual(len(doc["world_sha256"]), 64)
        stored = os.path.join(R.OUT_DIR, "start_points.json")
        if os.path.exists(stored):
            import json as _j
            self.assertEqual(_j.load(open(stored, encoding="utf-8"))["world_sha256"], R.world_sha256(), "start_points.json is stale: re-render")
        self.assertEqual(doc["image"]["width"], 2048)
        self.assertEqual(len(doc["starts"]), 16)

    def test_fix_text(self):
        self.assertEqual(R.fix_text("M\u00fchlfurt"), "M\u00fchlfurt")
        self.assertEqual(R.fix_text("M\u00c3\u00bchlfurt"), "M\u00fchlfurt")
        self.assertEqual(R.fix_text("a\ufffdb"), "ab")


class DrawnRoadTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.world = R.load_world()
        cls.drawn = {R.L2.edge_key(a, b) for r in cls.world["roads"] if r["build"] for a, b in zip(r["points"], r["points"][1:])}

    def test_one_network_with_every_start_and_exit(self):
        adj = {}
        for edge in self.drawn:
            if len(edge) == 2:
                a, b = tuple(edge)
                adj.setdefault(a, []).append(b)
                adj.setdefault(b, []).append(a)
        points = [R.L2.MP.rkey((p["x"], p["z"])) for p in self.world["spawns"] + self.world["extractions"]]
        self.assertEqual(len(points), len(self.world["spawns"]) + len(self.world["extractions"]))
        self.assertEqual(len(self.world["spawns"]), 16)
        self.assertEqual(len(self.world["extractions"]), 30)
        seen, todo = {points[0]}, [points[0]]
        while todo:
            for v in adj.get(todo.pop(), ()):
                if v not in seen:
                    seen.add(v)
                    todo.append(v)
        self.assertEqual([p for p in points if p not in seen], [])
        self.assertEqual(sorted(v for v in adj if v not in seen), [], "drawn pieces outside the network")

    def test_start_exit_band_routes_drawn(self):
        routes = R.L2.band_edges(self.world)
        self.assertTrue(routes)
        self.assertEqual(routes - self.drawn, set())

    def test_local_path_webs_thinned(self):
        selected = R.L2.select_build_edges(self.world)
        zones, R.L2.THIN_ZONES = R.L2.THIN_ZONES, ()
        try:
            full = R.L2.select_build_edges(self.world)
        finally:
            R.L2.THIN_ZONES = zones
        self.assertLess(len(selected), len(full))

    def test_every_stub_and_main_road_drawn(self):
        for r in self.world["roads"]:
            if r["id"].startswith("road2_stub_") or r["kind"] != "path":
                self.assertTrue(r["build"], r["id"])


class BuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.builder = R.MapBuilder(R.load_world())
        cls.svg = cls.builder.build()

    def test_human_rivers_have_a_spring(self):
        for rid in ("river_silberbach", "river_weidenbach"):
            self.assertIn(rid, self.builder.springs)
        self.assertEqual(self.svg.count('class="spring"'), 2)

    def test_stubs_above_decor(self):
        stubs = [r for r in self.builder.w["roads"] if r["id"].startswith("road2_stub_")]
        self.assertTrue(stubs)
        self.assertEqual(len(self.builder.stub_runs), len(stubs))
        self.assertGreater(self.svg.index('<g id="stubs"'), self.svg.index('<g id="decor">'))

    def test_human_realm_is_mostly_farmland(self):
        b = self.builder
        claimed = bytearray(R.GN * R.GN)
        for q in b.field_quads:
            R.fill_poly(claimed, q, 1)
        land = fields = 0
        for y in range(0, R.IMG, 4):
            for x in range(0, R.IMG, 4):
                if b.region(x, y) == "human" and R.gget(b.land, x, y):
                    land += 1
                    fields += bool(R.gget(claimed, x, y))
        self.assertGreater(fields / land, 0.5)

    def test_draws_exactly_the_built_roads(self):
        roads = self.builder.w["roads"]
        self.assertEqual(self.builder.drawn_roads, [r["id"] for r in roads if r["build"]])
        self.assertLess(len(self.builder.drawn_roads), len(roads))

    def test_no_label_covers_a_marker(self):
        self.assertEqual(len(self.builder.marker_rects), 46)
        self.assertIn("Aschenkrone", self.builder.text_rects)  # a free text, like the other chain and lake names
        covered = [(name, m) for name, r in self.builder.text_rects.items() for m in self.builder.marker_rects if R.overlaps(r, m)]
        self.assertEqual(covered, [])

    def _label_and_sites(self, name):
        x0, y0, x1, y1 = self.builder.text_rects[name]
        pois = {p["id"]: R.world_to_px(p["x"], p["z"]) for p in self.builder.w["pois"]}
        return ((x0 + x1) / 2, (y0 + y1) / 2), pois["res_wasserstadt"], pois["res_hafen_spiegelsee"]

    def test_lake_city_name_is_at_the_city_on_the_lake(self):
        c, city, harbour = self._label_and_sites("Seestadt")
        self.assertLess(math.dist(c, city), 60)
        self.assertLess(math.dist(c, city), math.dist(c, harbour))
        lake = next(k for k in self.builder.w["lakes"] if k["id"] == "lake_spiegelsee")
        x, z = R.px_to_world(*c)
        self.assertLess(((x - lake["x"]) / lake["rx"]) ** 2 + ((z - lake["z"]) / lake["rz"]) ** 2, 1.0)

    def test_harbour_name_is_at_the_harbour(self):
        c, city, harbour = self._label_and_sites("Hafen Spiegelsee")
        self.assertLess(math.dist(c, harbour), 90)
        self.assertLess(math.dist(c, harbour), math.dist(c, city))

    def test_every_label_has_room(self):
        self.assertEqual(self.builder.dropped, [])
        for name in ("Schwarzhauer-Feste", "Kapellenruine", "Trollbr\u00fccke", "Hafen Spiegelsee", "Nordwald"):
            self.assertIn(name, self.builder.text_rects)
            self.assertIn(">%s</text>" % name, self.svg)

    def test_forest_name_covers_no_flag(self):
        r = self.builder.text_rects["Nordwald"]
        for s in self.builder.w["spawns"]:
            x, y = R.world_to_px(s["x"], s["z"])
            self.assertFalse(R.overlaps(r, (x - 14, y - 40, x + 26, y + 10)), s["id"])

    def test_scale_bar_clear_of_compass(self):
        self.assertFalse(R.overlaps(self.builder.scale_rect, self.builder.compass_rect))


if __name__ == "__main__":
    unittest.main()
