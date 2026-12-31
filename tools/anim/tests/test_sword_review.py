"""Mutation checks for the offline #440 gate."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_sword_review import check


class SwordReview(unittest.TestCase):
    def setUp(self):
        self.rows = [{"time": i / 60, "tip": [4 if i == 16 else 0, 0, 0], "overlaps": [],
                      "feet": {foot: [-2, [0, 0]] for foot in ("LeftFoot", "RightFoot")}}
                     for i in range(85)]
        self.report = {"frames": self.rows, "grip": {"bladeMaxErrorDeg": 0, "edgeMaxErrorDeg": 0}}
        self.clip = {"duration": 1.4, "frameRate": 60,
                     "keyframes": [{"time": round(row["time"], 4)} for row in self.rows],
                     "markers": {"TrailOn": .2, "Hit": .2667, "TrailOff": .3, "End": 1.4}}
        self.assertEqual(check(self.report, self.clip), 0)

    def test_intersection(self):
        self.rows[19]["overlaps"].append("Head.headgear")
        self.assertRaisesRegex(ValueError, "intersects", check, self.report, self.clip)

    def test_slip(self):
        self.rows[28]["feet"]["RightFoot"][1][0] = .02
        self.assertRaisesRegex(ValueError, "support", check, self.report, self.clip)

    def test_exit(self):
        self.rows[-1]["tip"][0] = .11
        self.assertRaisesRegex(ValueError, "Recovery", check, self.report, self.clip)

    def test_marker(self):
        self.clip["markers"]["Hit"] = .3
        self.assertRaisesRegex(ValueError, "Event", check, self.report, self.clip)
