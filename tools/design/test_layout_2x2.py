#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Tests for tools/design/layout_2x2.py.   py -I tools/design/test_layout_2x2.py

The build (about 4 minutes, mostly the start/exit search) runs once. Every layout rule is a hard assertion, there are no numeric ratchets.
Zone conflicts with sites, chains, water and other zones are not rules of this generator: they are listed per item in meta.open_findings.
"""
import io
import json
import math
import os
import pathlib
import sys
import unittest
from contextlib import redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import layout_2x2 as L  # noqa: E402
import masterplan as MP  # noqa: E402

_STATE = {}


def built():
    if "out" not in _STATE:
        with redirect_stdout(io.StringIO()) as buf:
            out = L.build()
            fails, res, extra = L.run_checks(out, out["_input"]["plan"])
        _STATE.update(out=out, fails=fails, res=res, text=buf.getvalue(), log=out["_log"])
    return _STATE


class Geometry(unittest.TestCase):
    def test_in_poly_and_raster_agree(self):
        plan = MP.Plan()
        geo = L.Geo(plan)
        for realm in L.REALMS:
            poly = geo.poly[realm]
            cx = sum(p[0] for p in poly) / len(poly)
            cz = sum(p[1] for p in poly) / len(poly)
            self.assertEqual(geo.realm_at(cx, cz) == realm, MP.in_poly((cx, cz), poly))

    def test_quadrants(self):
        plan = MP.Plan()
        geo = L.Geo(plan)
        self.assertEqual(geo.realm_at(-3000, -3000), "dwarf")
        self.assertEqual(geo.realm_at(3000, -3000), "orc")
        self.assertEqual(geo.realm_at(-3000, 3000), "human")
        self.assertEqual(geo.realm_at(3000, 3000), "elf")
        self.assertEqual(geo.realm_at(0, 0), "war")

    def test_coast_inside_map_and_deterministic(self):
        a, b = L.Geo(MP.Plan()), L.Geo(MP.Plan())
        self.assertEqual(a.coast, b.coast)
        self.assertEqual(a.poly["orc"], b.poly["orc"])
        self.assertLessEqual(max(abs(c) for p in a.coast for c in p), 6656)
        self.assertGreaterEqual(min(math.hypot(*p) for p in a.coast), 3500)

    def test_chains_have_one_or_two_passes(self):
        geo = L.Geo(MP.Plan())
        for ch in geo.chains:
            self.assertIn(len(ch["passes"]), (1, 2))
            for ps in ch["passes"]:
                self.assertGreaterEqual(ps["width"], 170)


class Layout(unittest.TestCase):
    def test_nothing_dropped_except_removed_exits_are_reported(self):
        st = built()
        out, plan = st["out"], st["out"]["_input"]["plan"]
        self.assertEqual({p["id"] for p in out["pois"]}, set(plan.pois))
        self.assertEqual({s["id"] for s in out["spawns"]}, set(plan.starts))
        removed = st["res"]["_removed_exits"]
        self.assertEqual({e["tag"] for e in out["extractions"]}, set(plan.exits) - set(removed))
        self.assertEqual(len(out["extractions"]), 30)
        self.assertEqual({m["id"] for m in out["missions"]}, {m["id"] for m in plan.missions})
        self.assertEqual({z["id"] for z in out["zones"]}, {z["id"] for z in plan.zones})
        self.assertEqual(len(out["loot_zones"]), len(plan.world["loot_zones"]))

    def test_every_check_passes(self):
        st = built()
        for name, r in st["res"].items():
            if not name.startswith("_"):
                self.assertTrue(r["ok"], "%s: %s" % (name, r["detail"]))
        self.assertEqual(st["fails"], [])

    def test_names_ids_and_race_kept(self):
        st = built()
        plan = st["out"]["_input"]["plan"]
        for p in st["out"]["pois"]:
            o = plan.pois[p["id"]]
            self.assertEqual((p["name"], p["race"], p["kind"], p["radius"]), (o["name"], o["race"], o["kind"], o["radius"]))

    def test_bandits_keep_realm_of_old_polygon(self):
        st = built()
        plan = st["out"]["_input"]["plan"]
        for p in st["out"]["pois"]:
            o = plan.pois[p["id"]]
            if o["race"] == "bandit":
                want = "war" if L.in_belt(plan, o["x"], o["z"]) else L.old_realm(plan, o["x"], o["z"])
                self.assertEqual(p["realm"], want, p["id"])

    def test_moved_by_the_same_offset(self):
        st = built()
        out, plan = st["out"], st["out"]["_input"]["plan"]
        pois = {p["id"]: p for p in out["pois"]}
        for lz in out["loot_zones"]:
            self.assertAlmostEqual(lz["x"], pois[lz["poi"]]["x"], delta=0.2)
        for p in out["pois"]:
            if p.get("gate"):
                o = plan.pois[p["id"]]
                self.assertAlmostEqual(p["gate"][0] - p["x"], o["gate"][0] - o["x"], delta=0.3)
        v, ov = out["volcano"], plan.ov["volcano"]
        for sn, so in zip(v["spots"], ov["spots"]):
            self.assertAlmostEqual(sn["at"][0] - v["x"], so["at"][0] - ov["x"], delta=0.3)
        self.assertEqual(len(out["missions"]), 120)
        for m in out["missions"]:
            self.assertEqual(len(m["spot"]), 2)

    def test_no_stale_coordinates(self):
        st = built()
        self.assertTrue(st["res"][[k for k in st["res"] if k.startswith("nothing stale")][0]]["ok"])

    def test_output_schema_keys(self):
        out = built()["out"]
        for key in ("realm", "extents", "spawns", "extractions", "pois", "loot_zones", "roads", "rivers", "regions", "lava", "lakes", "bridges", "chains",
                    "zones", "missions", "volcano", "coast", "islets", "war_zone", "meta"):
            self.assertIn(key, out)
        ids = {r["id"] for r in out["regions"]}
        self.assertTrue({"dwarf", "elf", "human", "orc", "war", "front", "moor", "volcano"} <= ids)
        self.assertIn("NOT run", out["meta"]["not_run"])
        json.dumps({k: v for k, v in out.items() if not k.startswith("_")})



def pts(out):
    starts = {x["id"]: (x["x"], x["z"]) for x in out["spawns"]}
    exits = {e["tag"]: (e["x"], e["z"]) for e in out["extractions"]}
    return starts, exits


class Rules(unittest.TestCase):
    """Computed here from the output data, independent of the checks in the generator."""

    def test_start_exit_pairs(self):
        out = built()["out"]
        starts, exits = pts(out)
        self.assertEqual(len(exits), 30)
        served = set()
        net = L.Net(out["roads"])
        counted = [(m["id"], tuple(m["spot"])) for m in out["missions"] if MP.is_counted(m)]
        longest, bad = 0.0, []
        for sid, s in starts.items():
            cost, prev = net.tree(s)
            good = 0
            for tag, e in exits.items():
                d = MP.dist(s, e)
                self.assertGreaterEqual(d, MP.COUNT_MIN, sid + " " + tag)
                if d > MP.COUNT_MAX:
                    continue
                self.assertIn(MP.rkey(e), cost, sid + " " + tag)
                path = net.path(prev, s, e)
                length = MP.polyline_length(path)
                longest = max(longest, length)
                if length <= 4000.0 and L.route_ok(L.count_hits(counted, path)):
                    good += 1
                    served.add(tag)
                else:
                    bad.append((sid, tag, round(length)))
            self.assertGreaterEqual(good, 2, sid)
        self.assertEqual(bad, [])
        self.assertEqual(sorted(set(exits) - served), [], "exits that serve no start")
        self.assertLessEqual(longest, 4000.0)

    def test_starts_and_exits_spread_over_the_realms(self):
        out = built()["out"]
        for r in ("elf", "human", "dwarf", "orc"):
            self.assertEqual(sum(1 for s in out["spawns"] if s["region"] == r), 4, r)
            self.assertIn(sum(1 for e in out["extractions"] if e["homeRealm"] == r), (7, 8), r)
        self.assertEqual(len(out["extractions"]), 30)

    def test_camps_spacing_and_realms(self):
        out = built()["out"]
        starts, exits = pts(out)
        camps = [(p["x"], p["z"]) for p in out["pois"] if p["kind"] == "camp"]
        for sid, s in starts.items():
            self.assertGreaterEqual(sum(1 for c in camps if MP.dist(s, c) <= 900.0), 2, sid)
            self.assertTrue(all(MP.dist(s, t) >= 1100.0 for o, t in starts.items() if o != sid), sid)
        poly = {r["id"]: [tuple(p) for p in r["polygon"]] for r in out["regions"] if r["id"] in L.REALMS}
        for e in out["extractions"]:
            self.assertTrue(MP.in_poly((e["x"], e["z"]), poly[e["homeRealm"]]), e["tag"])

    def test_no_forced_placement(self):
        text = "\n".join(built()["log"])
        self.assertNotIn("FORCED", text)
        self.assertNotIn("zones were ignored", text)

    def test_no_unjoined_crossings(self):
        out = built()["out"]
        self.assertEqual(L.unjoined_crossings(out["roads"], out["bridges"]), [])

    def test_no_junction_slivers(self):
        for rd in built()["out"]["roads"]:
            for a, b in zip(rd["points"], rd["points"][1:]):
                self.assertGreaterEqual(MP.dist(a, b), 5.0, rd["id"])

    def test_zones_and_open_findings(self):
        st = built()
        out = st["out"]
        found = L.zone_conflicts(out)
        self.assertEqual([x for x in found if " overlaps start/exit " in x or " overlaps road " in x], [])
        self.assertEqual(st["res"]["_zone_conflicts"], found)
        if os.path.exists(L.OUT_FILE):
            data = json.loads(pathlib.Path(L.OUT_FILE).read_bytes())
            self.assertEqual(data["meta"]["open_findings"]["zone_conflicts"], L.zone_conflicts(data))
            self.assertEqual(data["meta"]["open_findings"]["zone_conflicts"], found)


class BuildFlags(unittest.TestCase):
    def test_every_road_and_bridge_is_flagged_and_bridges_follow(self):
        out = built()["out"]
        flags = {r["id"]: r["build"] for r in out["roads"]}
        self.assertTrue(all(isinstance(v, bool) for v in flags.values()))
        self.assertIn(False, flags.values())
        for b in out["bridges"]:
            self.assertIs(b["build"], flags[b["road"]], b["road"])

    def test_a_road_with_any_selected_edge_is_built_whole(self):
        out = built()["out"]
        edges = L.select_build_edges(out)
        for r in out["roads"]:
            self.assertEqual(r["build"], any(L.edge_key(a, b) in edges for a, b in zip(r["points"], r["points"][1:])), r["id"])

    def test_sites_without_a_built_trail_are_listed(self):
        st = built()
        out = st["out"]
        net = L.Net([r for r in out["roads"] if r["build"]])
        cost, _ = net.tree((out["spawns"][0]["x"], out["spawns"][0]["z"]))
        lost = sorted(p["id"] for p in out["pois"] if p["id"] != "res_wasserstadt" and MP.rkey((p["x"], p["z"])) not in cost)
        self.assertTrue(lost)
        self.assertEqual(st["res"]["_sites_without_build_trail"], lost)
        self.assertEqual({p["kind"] for p in out["pois"] if p["id"] in lost} - set(L.MINOR_KINDS), set())
        data = json.loads(pathlib.Path(L.OUT_FILE).read_bytes())
        self.assertEqual(data["meta"]["open_findings"]["sites_without_build_trail"], lost)

    def test_start_exit_routes_hold_on_built_roads_alone(self):
        out = built()["out"]
        starts, exits = pts(out)
        net = L.Net([r for r in out["roads"] if r["build"]])
        counted = [(m["id"], tuple(m["spot"])) for m in out["missions"] if MP.is_counted(m)]
        for sid, s in starts.items():
            cost, prev = net.tree(s)
            for tag, e in exits.items():
                self.assertIn(MP.rkey(e), cost, sid + " " + tag)
                if MP.dist(s, e) <= MP.COUNT_MAX:
                    path = net.path(prev, s, e)
                    self.assertLessEqual(MP.polyline_length(path), 4000.0, sid + " " + tag)
                    self.assertTrue(L.route_ok(L.count_hits(counted, path)), sid + " " + tag)


class Files(unittest.TestCase):
    def test_connectivity_every_start_exit_settlement(self):
        res = built()["res"]["_connectivity"]
        self.assertEqual(res["unreached"], 0)
        self.assertEqual(res["starts_without_trail"], 0)
        self.assertTrue(res["exceptions"])  # declared, not hidden

    def test_every_river_has_source_and_mouth(self):
        rep = built()["res"]["_rivers"]
        self.assertEqual(len(rep), 7)
        for rid, r in rep.items():
            self.assertTrue(r["source"] and r["end"], rid)

    def test_world_json_is_lf_and_has_open_findings(self):
        path = L.OUT_FILE
        if not os.path.exists(path):
            self.skipTest("world.json not written")
        raw = open(path, "rb").read()
        self.assertNotIn(b"\r\n", raw)
        self.assertIn("open_findings", json.loads(raw)["meta"])

    def test_world_json_is_the_current_build(self):
        data = json.loads(pathlib.Path(L.OUT_FILE).read_bytes())
        out = json.loads(json.dumps({k: v for k, v in built()["out"].items() if not k.startswith("_")}))
        for key in out:
            if key != "meta":
                self.assertTrue(data[key] == out[key], key + " differs from a fresh build")


if __name__ == "__main__":
    unittest.main(verbosity=2)
