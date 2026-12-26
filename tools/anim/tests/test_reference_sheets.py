import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_sheets import phase_at, samples


class ReferenceSheetTests(unittest.TestCase):
    def test_irregular_sampling_preserves_unique_endpoints_and_phase_anchors(self):
        pts = [0, .03, .06, .12, .13, .14, .2, .5, .6, .7, .8, .9, 1.]
        got = samples(pts, .03, .9, 8, (4, 5))
        self.assertEqual(len(got), 8)
        self.assertEqual(got, sorted(set(got)))
        self.assertEqual((got[0], got[-1]), (1, 11))
        self.assertTrue({4, 5}.issubset(got))

    def test_rejects_insufficient_frames_and_outside_anchor(self):
        with self.assertRaisesRegex(ValueError, "Only"):
            samples(list(range(20)), 12, 16, 8)
        with self.assertRaisesRegex(ValueError, "anchors"):
            samples(list(range(20)), 2, 17, 8, (18,))

    def test_unknown_impact_is_not_inferred(self):
        phases = [(.2, "anticipation"), (.4, "active"), (.8, "recovery")]
        self.assertEqual(phase_at(.1, phases), "unlabeled")
        self.assertEqual(phase_at(.7, phases), "active")
        self.assertEqual(phase_at(.8, phases), "recovery")
