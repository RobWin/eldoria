"""Headless tests of the converter maths, the emitter and the licence gate. Run: py -I tools/anim/tests/run.py"""
import math
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import animmath as am  # noqa: E402
import emit_luau  # noqa: E402
import licence_gate as lg  # noqa: E402


def close(a, b, eps=1e-9):
    return all(abs(x - y) < eps for ra, rb in zip(a, b) for x, y in zip(ra, rb))


class Maths(unittest.TestCase):
    def test_euler_roundtrip(self):
        for e in [(10, 20, 30), (-80, 170, -45), (89, 5, 7), (0, 0, 0), (-30, -120, 60)]:
            m = am.from_euler_yxz(*e)
            self.assertTrue(close(m, am.from_euler_yxz(*am.to_euler_yxz(m)), 1e-9))

    def test_euler_convention_ry_is_azimuth(self):
        # ry 90 turns the forward (-Z) vector to -X: CFrame.fromEulerAnglesYXZ(0, 90deg, 0)
        v = am.mvec(am.from_euler_yxz(0, 90, 0), (0, 0, -1))
        self.assertAlmostEqual(v[0], -1.0)

    def test_blender_to_roblox_is_proper_and_maps_forward(self):
        self.assertAlmostEqual(am.det(am.BLENDER_TO_ROBLOX), 1.0)
        self.assertEqual(am.mvec(am.BLENDER_TO_ROBLOX, (0, -1, 0)), (0, 0, -1))  # forward
        self.assertEqual(am.mvec(am.BLENDER_TO_ROBLOX, (0, 0, 1)), (0, 1, 0))  # up
        self.assertEqual(am.mvec(am.BLENDER_TO_ROBLOX, (-1, 0, 0)), (1, 0, 0))  # character right

    def test_rest_alignment_tpose_arm_to_hanging(self):
        m = am.rest_alignment((-1, 0, 0), (0, -1, 0))  # Blender right arm points -X
        v = am.mvec(m, (0, -1, 0))
        self.assertTrue(all(abs(a - b) < 1e-9 for a, b in zip(v, (1, 0, 0))))
        self.assertAlmostEqual(am.rotation_angle(m), 90.0)

    def test_rest_pose_gives_t_pose_locals(self):
        # source in rest: world delta identity -> upper arm local is the pure alignment, forearm local identity
        m = am.rest_alignment((-1, 0, 0), (0, -1, 0))
        up = am.part_world_orientation(am.IDENTITY, m)
        lower = am.part_world_orientation(am.IDENTITY, m)
        self.assertTrue(close(am.local_rotation(up, lower), am.IDENTITY))
        self.assertAlmostEqual(am.rotation_angle(am.local_rotation(am.IDENTITY, up)), 90.0)

    def test_pose_direction_is_preserved(self):
        # a source arm raised 90 deg about the Blender X axis keeps its world direction in the R15 part
        d = am.axis_angle((1, 0, 0), 90)
        m = am.rest_alignment((0, -1, 0), (0, -1, 0))  # identity
        o = am.part_world_orientation(d, m)
        src_dir = am.mvec(am.BLENDER_TO_ROBLOX, am.mvec(d, (0, -1, 0)))
        r15_dir = am.mvec(o, (0, -1, 0))
        self.assertTrue(all(abs(a - b) < 1e-9 for a, b in zip(src_dir, r15_dir)))

    def test_world_delta(self):
        rest = am.from_euler_yxz(10, 20, 30)
        d = am.axis_angle((0, 0, 1), 40)
        self.assertTrue(close(am.world_delta(am.mmul(d, rest), rest), d))

    def test_quat_roundtrip_and_slerp(self):
        a = am.quat_from_matrix(am.from_euler_yxz(0, 0, 0))
        b = am.quat_from_matrix(am.from_euler_yxz(0, 90, 0))
        mid = am.quat_slerp(a, b, 0.5)
        self.assertAlmostEqual(am.rotation_angle(am.quat_to_matrix(mid)), 45.0, places=6)
        self.assertAlmostEqual(am.quat_angle_deg(a, b), 90.0, places=6)

    def test_unwrap_euler_keeps_continuity(self):
        out = am.unwrap_euler((0, 179, 0), (0, -179, 0))
        self.assertAlmostEqual(out[1], 181.0)

    def test_decimate_linear_ramp_keeps_endpoints_only(self):
        n = 31
        times = [i / 30 for i in range(n)]
        quats = [am.quat_from_matrix(am.from_euler_yxz(0, i * 2.0, 0)) for i in range(n)]
        pos = [(0, 0, 0)] * n
        self.assertEqual(am.decimate(times, quats, pos, 0.1, 0.01), [0, n - 1])

    def test_decimate_error_bound_and_force(self):
        n = 61
        times = [i / 30 for i in range(n)]
        quats = [am.quat_from_matrix(am.from_euler_yxz(30 * math.sin(i / 6.0), 0, 0)) for i in range(n)]
        pos = [(0, 0.2 * math.sin(i / 9.0), 0) for i in range(n)]
        kept = am.decimate(times, quats, pos, 0.5, 0.01, force=[17])
        self.assertIn(17, kept)
        self.assertLess(len(kept), n)
        a, p = am.max_reconstruction_error(times, quats, pos, kept)
        self.assertLessEqual(a, 0.5 + 1e-9)
        self.assertLessEqual(p, 0.01 + 1e-9)

    def test_position_delta_scales_and_flips_axes(self):
        d = am.position_delta((0, -0.1, 0.2), (0, 0, 0), 4.0)  # Blender forward is -Y, up is +Z
        self.assertEqual(tuple(round(c, 6) for c in d), (0.0, 0.8, -0.4))

    def test_r15_rest_feet_on_ground(self):
        rig = {
            "LowerTorso": {"c0": [0, 0, 0], "c1": [0, -0.2, 0], "size": [2, 0.4, 1]},
            "RightUpperLeg": {"c0": [0.5, -0.2, 0], "c1": [0, 0.4208, 0], "size": [1, 1.2166, 1]},
            "RightLowerLeg": {"c0": [0, -0.4009, 0], "c1": [0, 0.3792, 0], "size": [1, 1.1931, 1]},
            "RightFoot": {"c0": [0, -0.5472, 0], "c1": [0, 0.1019, 0], "size": [1, 0.3, 1]},
        }
        parents = {"HumanoidRootPart": "", "LowerTorso": "HumanoidRootPart", "RightUpperLeg": "LowerTorso",
                   "RightLowerLeg": "RightUpperLeg", "RightFoot": "RightLowerLeg"}
        fk = am.r15_forward(rig, parents, {})
        low, _ = am.foot_sole_height(rig, fk, "RightFoot")
        self.assertAlmostEqual(low, -2.0, places=3)

    def test_sample_times_end_on_duration(self):
        t = am.sample_times(1.3333, 30)
        self.assertEqual(t[0], 0)
        self.assertAlmostEqual(t[-1], 1.3333)


class Emit(unittest.TestCase):
    clip = {"id": "x.y", "moduleName": "XY", "description": "d", "source": "s", "frameRate": 30, "duration": 0.5,
            "loop": False, "rootMotion": "none", "priority": "Action", "markers": {"GatheringImpact": 0.2},
            "keyframes": [{"time": 0, "poses": {"Head": {"rx": 1.234, "ry": -0.001, "y": 0.5}}},
                          {"time": 0.5, "poses": {"Head": {}}}]}

    def test_format(self):
        text = emu = emit_luau.emit(self.clip)
        self.assertIn("Head = { rx = 1.23, y = 0.5 },", text)
        self.assertIn("Head = {},", emu)
        self.assertIn("GatheringImpact = 0.2,", text)
        self.assertTrue(text.startswith("--!strict"))

    def test_size_limit(self):
        big = dict(self.clip, keyframes=[{"time": i / 1e4, "poses": {"Head": {"rx": 1.5}}} for i in range(20000)])
        with self.assertRaises(ValueError):
            emit_luau.emit(big)


CC0 = "License: (Creative Commons Zero, CC0)\nhttp://creativecommons.org/publicdomain/zero/1.0/\nfree for commercial projects"


class Gate(unittest.TestCase):
    def test_cc0_passes(self):
        ok, _, name = lg.gate_archive({"Pack/License.txt": CC0})
        self.assertTrue(ok)
        self.assertEqual(name, "Pack/License.txt")

    def test_missing_licence_fails(self):
        self.assertFalse(lg.gate_archive({})[0])

    def test_non_cc0_fails(self):
        self.assertFalse(lg.gate_archive({"License.txt": "Free for personal use only. All rights reserved."})[0])

    def test_cc_by_nc_fails_even_if_cc0_word_present(self):
        self.assertFalse(lg.gate_archive({"License.txt": "CC0 sample pack. Extras: CC-BY-NC 4.0 non-commercial."})[0])

    def test_readme_alone_is_not_a_licence_file(self):
        self.assertFalse(lg.gate_archive({"README.txt": CC0})[0])

    def test_contradicting_readme_fails(self):
        self.assertFalse(lg.gate_archive({"License.txt": CC0, "README.txt": "Non-commercial use only"})[0])

    def test_empty_text_fails(self):
        self.assertFalse(lg.check_licence_text("  ")[0])


if __name__ == "__main__":
    unittest.main()
