"""Pipeline tests. Cache-free classes run everywhere (CI included); RealSource* need the git-ignored .cache and are
skipped with a visible notice without it. tests/run.py fails when too few cache-free tests ran."""
import hashlib
import json
import os
import re
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.join(HERE, "..")
ROOT = os.path.abspath(os.path.join(TOOLS, "..", ".."))
sys.path.insert(0, TOOLS)
import animmath as am  # noqa: E402
import convert as cv  # noqa: E402
import fetch  # noqa: E402
import licence_gate as lg  # noqa: E402

CACHE = os.path.join(ROOT, ".cache", "anim")
NO_CACHE = "NOTICE: no .cache/anim record for %s - real-source test skipped (run: py -I tools/anim/fetch.py %s)"


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding="utf8") as fh:
        return fh.read()


def load(*parts):
    return json.loads(read(*parts))


JOBS = load("assets", "animations", "jobs.json")
MANIFEST = load("assets", "animations", "manifest.json")
FIELDS = ("rx", "ry", "rz", "x", "y", "z")


def parse_clip(text):
    """Parse a generated AnimationClips module (format of emit_luau) into a dict."""
    out = {"markers": {}, "keyframes": []}
    out["id"] = re.search(r'^\tid = "([^"]+)",', text, re.M).group(1)
    out["duration"] = float(re.search(r"^\tduration = ([\d.]+),", text, re.M).group(1))
    out["loop"] = re.search(r"^\tloop = (true|false),", text, re.M).group(1) == "true"
    block = re.search(r"^\tmarkers = \{\n(.*?)^\t\},", text, re.M | re.S).group(1)
    for name, value in re.findall(r"(\w+) = ([\d.]+),", block):
        out["markers"][name] = float(value)
    current = None
    for line in text.split("\n"):
        t = re.match(r"^\t\t\ttime = ([\d.]+),", line)
        if t:
            current = {"time": float(t.group(1)), "poses": {}}
            out["keyframes"].append(current)
            continue
        p = re.match(r"^\t\t\t\t(\w+) = \{(.*)\},$", line)
        if p and current is not None:
            pose = dict.fromkeys(FIELDS, 0.0)
            for key, value in re.findall(r"(\w+) = (-?[\d.]+)", p.group(2)):
                pose[key] = float(value)
            current["poses"][p.group(1)] = pose
    return out


def registry_entries():
    text = read("src", "shared", "Eldoria", "AnimationRegistry.luau")
    found = {}
    for m in re.finditer(r'\["(harvest\.\w+)"\] = \{(.*?)\n\t\},', text, re.S):
        body = m.group(2)
        found[m.group(1)] = {
            "clip": re.search(r'clip = "(\w+)"', body).group(1),
            "markers": re.findall(r'"(\w+)"', re.search(r"markers = \{(.*?)\}", body).group(1)),
            "loop": re.search(r"loop = (true|false)", body).group(1) == "true",
        }
    return found


class FetchTable(unittest.TestCase):
    def test_table_rows_are_complete_and_sha_shaped(self):
        for key, spec in fetch.SOURCES.items():
            for field in ("name", "author", "page", "archiveName", "sizeBytes", "sha256", "licenceFile", "archiveRoot",
                          "noticeAnchor", "sourceVersion"):
                self.assertIn(field, spec, key + "." + field)
            self.assertRegex(spec["sha256"], r"^[0-9a-f]{64}$")
            self.assertTrue(spec["licenceFile"].startswith(spec["archiveRoot"] + "/"))

    def test_kaykit_row_keeps_the_reviewed_values(self):
        spec = fetch.SOURCES["kaykit"]
        self.assertEqual(spec["sizeBytes"], 14858957)
        self.assertEqual(spec["sha256"], "65882f31f905ad2e953819648a59287cdeab8f623908d5ef701971d3758be20f")
        self.assertEqual(spec["archiveName"], "KayKit_Character_Animations_1.1.zip")

    def test_quaternius_row_has_the_reviewed_values(self):
        spec = fetch.SOURCES["quaternius-ual2"]
        self.assertEqual(spec["sizeBytes"], 18735003)
        self.assertEqual(spec["sha256"], "4008ea208a604773a2b2177d965f0f5d3195498b5bf838c3f5785d68e95f2a68")
        self.assertEqual(spec["page"], "https://quaternius.itch.io/universal-animation-library-2")

    def test_verify_blob_accepts_only_exact_bytes(self):
        blob = b"abc"
        spec = {"sizeBytes": 3, "sha256": hashlib.sha256(blob).hexdigest()}
        self.assertTrue(fetch.verify_blob(spec, blob)[0])
        self.assertFalse(fetch.verify_blob(spec, b"abd")[0])  # same size, other hash
        self.assertFalse(fetch.verify_blob(spec, b"abcd")[0])  # other size
        self.assertFalse(fetch.verify_blob(spec, b"")[0])

    def test_pick_upload_by_expected_name(self):
        self.assertEqual(fetch.pick_upload([("1", "x.zip")], "y.zip"), ("1", "x.zip"))  # one: hash decides later
        many = [("1", "a.zip"), ("2", "b.zip"), ("3", "c.zip")]
        self.assertEqual(fetch.pick_upload(many, "b.zip"), ("2", "b.zip"))
        with self.assertRaises(RuntimeError):
            fetch.pick_upload(many, "none.zip")
        with self.assertRaises(RuntimeError):
            fetch.pick_upload([("1", "a.zip"), ("2", "a.zip")], "a.zip")
        with self.assertRaises(RuntimeError):
            fetch.pick_upload([], "a.zip")

    def test_parse_uploads(self):
        html = '<div data-upload_id="11"><span class="name" title="A.zip"></span></div><div data-upload_id="12"></div>'
        self.assertEqual(fetch.parse_uploads(html), [("11", "A.zip"), ("12", "")])

    def test_licence_must_be_the_expected_file_and_cc0(self):
        spec = {"licenceFile": "Pack/License.txt"}
        cc0 = "CC0 1.0 Universal (CC0 1.0) Public Domain Dedication"
        self.assertTrue(fetch.licence_for(spec, {"Pack/License.txt": cc0})[0])
        self.assertFalse(fetch.licence_for(spec, {"Other/License.txt": cc0})[0])  # expected file missing
        self.assertFalse(fetch.licence_for(spec, {"Pack/License.txt": "All rights reserved"})[0])
        self.assertTrue(lg.check_licence_text(cc0)[0])


class Jobs(unittest.TestCase):
    def test_every_job_is_complete_and_a_one_shot(self):
        self.assertGreaterEqual(len(JOBS["clips"]), 3)
        for job in JOBS["clips"]:
            self.assertIn(job["source"], JOBS["sources"], job["id"])
            self.assertIn(job["source"], fetch.SOURCES, job["id"])
            self.assertTrue(os.path.isfile(os.path.join(TOOLS, "profiles", job["profile"])), job["id"])
            self.assertIs(job["loop"], False, job["id"])
            lo, hi = job["frameRange"]
            self.assertLess(lo, hi)
            self.assertIn("GatheringImpact", job["markers"])
            self.assertIn("End", job["markers"])
            self.assertEqual(job["markers"]["End"], hi, "End is the end of the frame range")
            self.assertTrue(lo < job["markers"]["GatheringImpact"] < hi, job["id"])
            self.assertTrue(job["file"] and job["clip"])

    def test_assigned_sources(self):
        by_id = {j["id"]: j for j in JOBS["clips"]}
        self.assertEqual(by_id["harvest.chop"]["source"], "quaternius-ual2")
        self.assertEqual(by_id["harvest.chop"]["clip"], "TreeChopping_Loop")
        self.assertTrue(by_id["harvest.chop"]["file"].endswith("UAL2_Standard.glb"), "not the _RM root-motion file")
        self.assertEqual(by_id["harvest.gather"]["clip"], "Farm_Harvest")
        self.assertEqual(by_id["harvest.mine"]["source"], "kaykit")
        self.assertEqual(by_id["harvest.mine"]["clip"], "Pickaxing")

    def test_converter_is_not_hardcoded_to_one_pack(self):
        for name in ("convert.py", "preview.py"):
            text = read("tools", "anim", name)
            self.assertNotIn("hand.r", text, name)
            self.assertNotIn("hand.l", text, name)
            self.assertNotIn("kaykit", text.lower().replace("kaykit, quaternius", ""), name)


class Profiles(unittest.TestCase):
    PROFILES = sorted(f for f in os.listdir(os.path.join(TOOLS, "profiles")) if f.endswith(".json"))

    def test_profiles_are_complete(self):
        self.assertIn("quaternius_ual_to_r15.json", self.PROFILES)
        for name in self.PROFILES:
            p = load("tools", "anim", "profiles", name)
            self.assertEqual(len(p["parts"]), 15, name)
            self.assertIn("rootBone", p)
            self.assertTrue(p["impactBones"], name)
            self.assertIn("bone", p["pelvis"], name)
            self.assertIn("r15HipToAnkle", p["pelvis"], name)
            bones = [s["bone"] for s in p["parts"].values()]
            self.assertEqual(len(bones), len(set(bones)), name + ": a bone drives two parts")
            self.assertEqual(p["pelvis"]["bone"], p["parts"][p["pelvis"]["part"]]["bone"], name)
            for part, spec in p["parts"].items():
                self.assertIn(part, p["r15Rig"], name)
                self.assertTrue(spec["parent"] == "HumanoidRootPart" or spec["parent"] in p["parts"], name)
                if "align" in spec:
                    self.assertIn(spec["align"], p["align"], name)
            self.assertIn("HipHeight", p["r15Rig"], name)

    def test_arm_alignment_maps_the_measured_rest_to_hanging(self):
        # UAL2 rest measured in Blender (UAL2_Standard.glb): left arm +X, right arm -X, legs down. Both profiles must turn
        # those directions into R15 "down" (0,-1,0) in the part's own frame.
        for name in self.PROFILES:
            p = load("tools", "anim", "profiles", name)
            for side, direction in (("armLeft", (1, 0, 0)), ("armRight", (-1, 0, 0))):
                a = p["align"][side]
                self.assertEqual(tuple(a["sourceDirBlender"]), direction, name + side)
                m = am.rest_alignment(a["sourceDirBlender"], a["r15DirRoblox"])
                v = am.mvec(m, (0, -1, 0))
                self.assertAlmostEqual(am.norm(v), 1.0)
                self.assertAlmostEqual(am.rotation_angle(m), 90.0, places=4)

    def test_rest_pose_of_every_profile_stands_on_the_ground(self):
        for name in self.PROFILES:
            p = load("tools", "anim", "profiles", name)
            stats = cv.ground_report(p, [{"time": 0.0, "poses": {k: dict.fromkeys(FIELDS, 0.0) for k in p["parts"]}}], [0.0])
            self.assertAlmostEqual(stats["restSoleAboveGround"], 0.0, delta=0.01, msg=name)


class CommittedClips(unittest.TestCase):
    def test_manifest_registry_and_modules_agree(self):
        reg = registry_entries()
        self.assertEqual(sorted(reg), sorted(c["id"] for c in MANIFEST["clips"]))
        self.assertEqual(sorted(reg), sorted(j["id"] for j in JOBS["clips"]))
        for entry in MANIFEST["clips"]:
            module = os.path.join("src", "shared", "Eldoria", "AnimationClips", reg[entry["id"]]["clip"] + ".luau")
            self.assertEqual(entry["module"].replace("/", os.sep), module)
            clip = parse_clip(read(module))
            self.assertEqual(clip["id"], entry["id"])
            self.assertEqual(clip["duration"], entry["duration"])
            self.assertIs(clip["loop"], False)
            self.assertIs(entry["loop"], False)
            self.assertIs(reg[entry["id"]]["loop"], False)
            self.assertEqual(clip["markers"], entry["markers"])
            self.assertEqual(len(clip["keyframes"]), entry["validation"]["keyframes"])
            for name in reg[entry["id"]]["markers"]:
                self.assertIn(name, clip["markers"], entry["id"] + " registry marker missing in the module")
            self.assertEqual(clip["markers"]["End"], clip["duration"])
            self.assertTrue(0 < clip["markers"]["GatheringImpact"] < clip["duration"])
            self.assertEqual(clip["keyframes"][0]["time"], 0.0)
            self.assertEqual(clip["keyframes"][-1]["time"], clip["duration"])
            times = [k["time"] for k in clip["keyframes"]]
            self.assertEqual(times, sorted(set(times)), "keys strictly ascending")

    def test_manifest_matches_jobs_and_sources_table(self):
        by_id = {j["id"]: j for j in JOBS["clips"]}
        for entry in MANIFEST["clips"]:
            job = by_id[entry["id"]]
            spec = fetch.SOURCES[job["source"]]
            self.assertEqual(entry["source"], job["source"])
            self.assertEqual(entry["sourceSha256"], spec["sha256"])
            self.assertEqual(entry["sourceClip"], job["clip"])
            self.assertEqual(entry["sourceFile"], job["file"])
            self.assertEqual(entry["sourceFrameRange"], job["frameRange"])
            self.assertEqual(entry["sourceFrames"], job["markers"])
            self.assertEqual(entry["license"], "CC0-1.0")
            self.assertIs(entry["redistributable"], True)
            self.assertIsNone(entry["robloxAssetId"])
            self.assertEqual(MANIFEST["sources"][job["source"]]["sha256"], spec["sha256"])
            self.assertEqual(MANIFEST["sources"][job["source"]]["notice"], spec["noticeAnchor"])

    def test_soles_stay_above_minus_005_and_root_stays_in_place(self):
        for entry in MANIFEST["clips"]:
            job = next(j for j in JOBS["clips"] if j["id"] == entry["id"])
            profile = load("tools", "anim", "profiles", job["profile"])
            clip = parse_clip(read(entry["module"]))
            times = am.sample_times(clip["duration"], 30)
            stats = cv.ground_report(profile, clip["keyframes"], times)
            for foot in ("LeftFoot", "RightFoot"):
                self.assertGreaterEqual(stats[foot]["soleMinAboveGround"], cv.SOLE_FLOOR - 1e-3, entry["id"] + foot)
                self.assertGreaterEqual(entry["validation"]["feet"][foot]["soleMinAboveGround"], cv.SOLE_FLOOR - 1e-3)
            self.assertEqual(entry["rootMotion"], "none")

    def test_pose_values_are_finite_and_modules_small(self):
        for entry in MANIFEST["clips"]:
            text = read(entry["module"])
            self.assertLess(len(text), 200000)
            self.assertTrue(text.startswith("--!strict"))
            for k in parse_clip(text)["keyframes"]:
                for pose in k["poses"].values():
                    for v in pose.values():
                        self.assertTrue(abs(v) < 1e4)

    def test_notices_name_the_sources_correctly(self):
        text = read("THIRD-PARTY-NOTICES.md")
        kay = text[text.index("## KayKit Character Animations"):]
        kay = kay.split("\n## ")[0]
        self.assertIn("HarvestMine", kay)
        self.assertNotIn("HarvestChop", kay)
        self.assertNotIn("HarvestGather", kay)
        q = text[text.index("## Quaternius Universal Animation Library 2"):].split("\n## ")[0]
        spec = fetch.SOURCES["quaternius-ual2"]
        for needle in (spec["page"], spec["sha256"], "License.txt", "CC0", "quaternius.com/license.html", "HarvestChop",
                       "HarvestGather"):
            self.assertIn(needle, q)
        self.assertNotIn("HarvestMine", q)

    def test_docs_and_wiring_exist(self):
        doc = read("docs", "ANIMATION-PIPELINE.md")
        for needle in ("fetch.py", "convert.py", "EldoriaHarvestAnims", "Unverified", "Coverage"):
            self.assertIn(needle, doc)
        self.assertIn("tools/anim/tests/run.py", read(".github", "workflows", "ci.yml"))
        self.assertIn("tools/anim/tests/run.py", read("AGENTS.md"))
        self.assertIn('"test:anim"', read("mise.toml"))


class RealSource(unittest.TestCase):
    """Needs .cache/anim/<source>/source.json written by fetch.py; skipped with a notice otherwise."""

    def record(self, key):
        path = os.path.join(CACHE, key, "source.json")
        if not os.path.isfile(path):
            print(NO_CACHE % (key, key), file=sys.stderr)
            self.skipTest(NO_CACHE % (key, key))
        with open(path, encoding="utf8") as fh:
            return json.load(fh)

    def test_records_match_the_sources_table_and_the_archive(self):
        for key, spec in fetch.SOURCES.items():
            rec = self.record(key)
            self.assertEqual(rec["sha256"], spec["sha256"])
            self.assertEqual(rec["sizeBytes"], spec["sizeBytes"])
            self.assertTrue(rec["redistributable"])
            self.assertEqual(rec["licenceFile"], spec["licenceFile"])
            self.assertTrue(lg.check_licence_text(rec["licenceText"])[0])
            with open(rec["archivePath"], "rb") as fh:
                self.assertEqual(hashlib.sha256(fh.read()).hexdigest(), spec["sha256"])

    def test_job_files_exist_and_are_binary_gltf(self):
        for job in JOBS["clips"]:
            rec = self.record(job["source"])
            self.assertEqual(rec["sha256"], fetch.SOURCES[job["source"]]["sha256"])
            path = cv.source_path(rec, job)
            self.assertTrue(os.path.isfile(path), path)
            with open(path, "rb") as fh:
                self.assertEqual(fh.read(4), b"glTF", job["id"])

    def test_check_sources_passes_for_all_jobs(self):
        for key in JOBS["sources"]:
            self.record(key)
        self.assertEqual(sorted(cv.check_sources(JOBS, JOBS["clips"])), sorted({j["source"] for j in JOBS["clips"]}))


if __name__ == "__main__":
    unittest.main()
