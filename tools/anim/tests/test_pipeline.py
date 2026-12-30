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
    for m in re.finditer(r'\["((?:harvest|movement|combat|combo|shield|enemy|reaction|attack)\.\w+)"\] = \{(.*?)\n\t\},', text, re.S):
        body = m.group(2)
        speed = re.search(r"speed = (-?[\d.]+),", body)
        found[m.group(1)] = {
            "clip": re.search(r'clip = "(\w+)"', body).group(1),
            "markers": re.findall(r'"(\w+)"', re.search(r"markers = \{(.*?)\}", body, re.S).group(1)),
            "loop": re.search(r"loop = (true|false)", body).group(1) == "true",
            "category": re.search(r'category = "(\w+)"', body).group(1),
            "speed": float(speed.group(1)) if speed else None,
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

    def test_ual1_row_has_the_reviewed_values(self):
        spec = fetch.SOURCES["quaternius-ual1"]
        self.assertEqual(spec["sizeBytes"], 15904933)
        self.assertEqual(spec["sha256"], "cc73fc4e495b82958207316596317a3f40b9fa38065bde1027937452da537724")
        self.assertEqual(spec["page"], "https://quaternius.itch.io/universal-animation-library")
        self.assertEqual(spec["archiveName"], "Universal Animation Library[Standard].zip")
        self.assertEqual(spec["archiveRoot"], "Universal Animation Library[Standard]")
        self.assertEqual(spec["licenceFile"], "Universal Animation Library[Standard]/License.txt")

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
    def test_every_job_is_complete(self):
        self.assertGreaterEqual(len(JOBS["clips"]), 10)
        for job in JOBS["clips"]:
            self.assertIn(job["source"], JOBS["sources"], job["id"])
            self.assertIn(job["source"], fetch.SOURCES, job["id"])
            self.assertTrue(os.path.isfile(os.path.join(TOOLS, "profiles", job["profile"])), job["id"])
            lo, hi = job["frameRange"]
            self.assertLess(lo, hi)
            self.assertIn("End", job["markers"])
            self.assertEqual(job["markers"]["End"], hi, "End is the end of the frame range")
            self.assertTrue(job["file"] and job["clip"])
            cv.validate_job(job, JOBS["loopTolerance"])  # raises on a rule violation
            if job["category"] == "harvest":
                self.assertIs(job["loop"], False, job["id"])
                self.assertTrue(lo < job["markers"]["GatheringImpact"] < hi, job["id"])
            else:
                self.assertIn(job["category"], ("movement", "combat", "combo", "shield", "enemy", "reaction", "attack"))
                self.assertTrue(job["id"].startswith(job["category"] + "."))

    def test_loop_tolerance_is_fixed_in_jobs_json_and_never_widened(self):
        # Reviewed values. A loop that does not close within them fails the conversion; raising the numbers to make a
        # clip pass is a reviewed edit of this test, not a convenience.
        self.assertEqual(JOBS["loopTolerance"], {"degrees": 1.0, "studs": 0.02})
        self.assertIn('jobs["loopTolerance"]', read("tools", "anim", "convert.py"))

    def test_movement_jobs(self):
        by_id = {j["id"]: j for j in JOBS["clips"] if j["category"] == "movement"}
        want = {
            "movement.idle": ("Idle_Loop", True), "movement.walk": ("Walk_Loop", True),
            "movement.jog": ("Jog_Fwd_Loop", True), "movement.sprint": ("Sprint_Loop", True),
            "movement.jumpStart": ("Jump_Start", False), "movement.fall": ("Jump_Loop", True),
            "movement.land": ("Jump_Land", False),
        }
        self.assertEqual(sorted(by_id), sorted(want))
        for id_, (clip, loop) in want.items():
            job = by_id[id_]
            self.assertEqual(job["source"], "quaternius-ual1")
            self.assertEqual(job["clip"], clip)
            self.assertIs(job["loop"], loop)
            self.assertEqual(job["file"], "Unreal-Godot/UAL1_Standard.glb", "in place, no _RM job")
            self.assertEqual(job.get("rmFile"), "Unreal-Godot/UAL1_Standard_RM.glb" if loop else None)
            self.assertEqual(job["frameRange"][0], 0)

    def test_validate_job_rules(self):
        base = {"id": "movement.x", "category": "movement", "loop": True, "frameRange": [0, 10], "markers": {"End": 10},
                "rmFile": "a_RM.glb"}
        tol = {"degrees": 1.0, "studs": 0.02}
        cv.validate_job(base, tol)
        for change in ({"rmFile": None}, {"markers": {"End": 9}}, {"markers": {}}, {"frameRange": [5, 5]},
                       {"category": "nope"}, {"loop": False}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(base, **change), tol)
        with self.assertRaises(ValueError):
            cv.validate_job(base, None)  # a loop without a tolerance
        harvest = {"id": "harvest.x", "category": "harvest", "loop": False, "frameRange": [0, 10],
                   "markers": {"End": 10, "GatheringImpact": 4}}
        cv.validate_job(harvest, None)
        with self.assertRaises(ValueError):
            cv.validate_job(dict(harvest, loop=True), tol)
        with self.assertRaises(ValueError):
            cv.validate_job(dict(harvest, markers={"End": 10}), tol)

    def test_validate_shield_rules(self):
        base = {"id": "shield.x", "category": "shield", "loop": True, "weaponType": "shield", "frameRange": [0, 10],
                "markers": {"End": 10}}
        tol = {"degrees": 1.0, "studs": 0.02}
        cv.validate_job(base, tol)
        cv.validate_job(dict(base, loop=False), None)  # a one-shot needs no tolerance
        for change in ({"grip": "sword"}, {"rmFile": "a_RM.glb"}, {"weaponType": None}, {"weaponType": ""},
                       {"markers": {"End": 9}}, {"markers": {"End": 10, "Hit": 4}}, {"markers": {}},
                       {"frameRange": [5, 5]}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(base, **change), tol)
        no_type = {k: v for k, v in base.items() if k != "weaponType"}
        with self.assertRaises(ValueError):
            cv.validate_job(no_type, tol)
        with self.assertRaises(ValueError):
            cv.validate_job(base, None)  # a loop without a tolerance

    def test_shield_jobs(self):
        by_id = {j["id"]: j for j in JOBS["clips"] if j["category"] == "shield"}
        self.assertEqual({k: (j["clip"], j["loop"]) for k, j in by_id.items()},
                         {"shield.idle": ("Idle_Shield_Loop", True), "shield.hit": ("Shield_OneShot", False)})
        for job in by_id.values():
            self.assertEqual(job["source"], "quaternius-ual2")
            self.assertEqual(job["file"], "Unreal-Godot/UAL2_Standard.glb")
            self.assertEqual(job["profile"], "quaternius_ual_to_r15.json")
            self.assertEqual(job["weaponType"], "shield")
            self.assertNotIn("rmFile", job)
            self.assertNotIn("grip", job)

    def test_enemy_jobs(self):
        by_id = {j["id"]: j for j in JOBS["clips"] if j["category"] == "enemy"}
        want = {
            "enemy.zombieIdle": ("EnemyZombieIdle", "quaternius-ual2", "Zombie_Idle_Loop", True),
            "enemy.zombieWalk": ("EnemyZombieWalk", "quaternius-ual2", "Zombie_Walk_Fwd_Loop", True),
            "enemy.zombieAttack": ("EnemyZombieAttack", "quaternius-ual2", "Zombie_Scratch", False),
            "enemy.attack": ("EnemyAttack", "quaternius-ual2", "Sword_Regular_A", False),
            "enemy.hit": ("EnemyHit", "quaternius-ual1", "Hit_Chest", False),
            "enemy.jabAttack": ("EnemyJabAttack", "quaternius-ual1", "Punch_Jab", False),
            "enemy.crossAttack": ("EnemyCrossAttack", "quaternius-ual1", "Punch_Cross", False),
            "enemy.slashAttack": ("EnemySlashAttack", "quaternius-ual1", "Sword_Attack", False),
            "enemy.hookAttack": ("EnemyHookAttack", "quaternius-ual2", "Melee_Hook", False),
            "enemy.backhandAttack": ("EnemyBackhandAttack", "quaternius-ual2", "Sword_Regular_B", False),
            "enemy.overheadAttack": ("EnemyOverheadAttack", "quaternius-ual2", "Sword_Regular_C", False),
            "enemy.smashAttack": ("EnemySmashAttack", "quaternius-ual2", "Sword_Heavy_Combo", False),
            "enemy.sweepAttack": ("EnemySweepAttack", "quaternius-ual2", "Sword_Heavy_Combo", False),
            "enemy.bowAttack": ("EnemyBowAttack", "kaykit", "Ranged_Bow_Draw", False),
            "enemy.spellAttack": ("EnemySpellAttack", "quaternius-ual1", "Spell_Simple_Enter", False),
        }
        self.assertEqual({k: (j["module"], j["source"], j["clip"], j["loop"]) for k, j in by_id.items()}, want)
        for id_, job in by_id.items():
            self.assertNotIn("_RM", job["file"], "in place")
            self.assertNotIn("grip", job)
            self.assertEqual("Impact" in job["markers"], id_.lower().endswith("attack"), id_)
        self.assertEqual({k: j["recovery"]["clip"] for k, j in by_id.items() if "recovery" in j}, {
            "enemy.attack": "Sword_Regular_A_Rec", "enemy.backhandAttack": "Sword_Regular_B_Rec",
            # the rest of the same action: the strike is searched in frameRange only
            "enemy.crossAttack": "Punch_Cross", "enemy.slashAttack": "Sword_Attack",
            "enemy.overheadAttack": "Sword_Regular_C", "enemy.smashAttack": "Sword_Heavy_Combo",
            "enemy.bowAttack": "Ranged_Bow_Release", "enemy.spellAttack": "Spell_Simple_Shoot"})
        self.assertEqual([k for k, j in by_id.items() if j.get("release")], ["enemy.bowAttack", "enemy.spellAttack"])
        self.assertEqual({k: j["strikingHand"] for k, j in by_id.items() if "strikingHand" in j},
                         {"enemy.jabAttack": "LeftHand"})

    def test_client_loads_every_enemy_clip(self):
        text = read("src", "shared", "Eldoria", "EnemyClipSelector.luau")
        names = re.findall(r'"(\w+)"', re.search(r"EnemyClipSelector\.NAMES = \{(.*?)\n\}", text, re.S).group(1))
        self.assertEqual(sorted(n for n in names if n.startswith("Enemy")),
                         sorted(j["module"] for j in JOBS["clips"] if j["category"] == "enemy"))

    def test_reaction_and_attack_jobs(self):
        want = {
            "reaction.hitChest": ("quaternius-ual1", "Hit_Chest"), "reaction.hitHead": ("quaternius-ual1", "Hit_Head"),
            "reaction.knockback": ("quaternius-ual2", "Hit_Knockback"), "reaction.getUp": ("quaternius-ual2", "LayToIdle"),
            "reaction.shieldBreak": ("quaternius-ual2", "Idle_Shield_Break"),
            "reaction.swordBlock": ("quaternius-ual2", "Sword_Block"),
            "attack.swordA": ("quaternius-ual2", "Sword_Regular_A"), "attack.swordARec": ("quaternius-ual2", "Sword_Regular_A_Rec"),
            "attack.swordB": ("quaternius-ual2", "Sword_Regular_B"), "attack.swordBRec": ("quaternius-ual2", "Sword_Regular_B_Rec"),
            "attack.swordC": ("quaternius-ual2", "Sword_Regular_C"),
        }
        by_id = {j["id"]: j for j in JOBS["clips"] if j["category"] in ("reaction", "attack")}
        self.assertEqual(sorted(by_id), sorted(want))
        for id_, (source, clip) in want.items():
            job = by_id[id_]
            self.assertEqual((job["source"], job["clip"]), (source, clip))
            self.assertIs(job["loop"], False)
            self.assertNotIn("grip", job)  # the gripped cuts of the same source clips are combat.* and combo.* jobs
            self.assertNotIn("rmFile", job)

    def test_validate_reaction_and_attack_rules(self):
        reaction = {"id": "reaction.x", "category": "reaction", "loop": False, "frameRange": [0, 10], "markers": {"End": 10}}
        cv.validate_job(reaction, None)
        cv.validate_job(dict(reaction, markers={"Impact": 4, "End": 10}), None)
        for change in ({"loop": True}, {"grip": "sword"}, {"rmFile": "a_RM.glb"}, {"markers": {"End": 9}},
                       {"markers": {"Hit": 4, "End": 10}}, {"markers": {"Impact": 10, "End": 10}},
                       {"recovery": {"clip": "r", "frameRange": [0, 5]}}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(reaction, **change), None)
        attack = dict(reaction, id="attack.xA", category="attack", markers={"Impact": 4, "End": 10})
        cv.validate_job(attack, None)
        cv.validate_job(dict(attack, id="attack.xARec", markers={"End": 10}), None)
        for bad in (dict(attack, markers={"End": 10}), dict(attack, id="attack.xARec"), dict(attack, grip="sword")):
            with self.assertRaises(ValueError):
                cv.validate_job(bad, None)

    def test_validate_enemy_rules(self):
        tol = {"degrees": 1.0, "studs": 0.02}
        loop = {"id": "enemy.x", "category": "enemy", "loop": True, "frameRange": [0, 10], "markers": {"End": 10},
                "rmFile": "a_RM.glb"}
        cv.validate_job(loop, tol)
        for change in ({"rmFile": None}, {"grip": "sword"}, {"id": "enemy.xAttack"}, {"markers": {"End": 9}},
                       {"markers": {"Impact": 4, "End": 10}}, {"recovery": {"clip": "r", "frameRange": [0, 5]}}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(loop, **change), tol)
        with self.assertRaises(ValueError):
            cv.validate_job(loop, None)  # a loop without a tolerance
        attack = {"id": "enemy.xAttack", "category": "enemy", "loop": False, "frameRange": [0, 10],
                  "markers": {"Impact": 4, "End": 10}}
        cv.validate_job(attack, None)
        cv.validate_job(dict(attack, recovery={"clip": "r", "frameRange": [0, 5]}), None)
        cv.validate_job(dict(attack, id="enemy.hit", markers={"End": 10}), None)  # a reaction needs no impact
        cv.validate_job(dict(attack, strikingHand="LeftHand"), None)
        self.assertEqual(cv.striking_hand(attack), "RightHand")
        self.assertEqual(cv.striking_hand(dict(attack, strikingHand="LeftHand")), "LeftHand")
        release = dict(attack, recovery={"clip": "r", "frameRange": [0, 5]}, release=True)
        cv.validate_job(release, None)
        for bad in (dict(release, release=1), dict(attack, release=True), dict(release, strikingHand="LeftHand"),
                    {"id": "movement.x", "category": "movement", "loop": False, "frameRange": [0, 10],
                     "markers": {"End": 10}, "release": True}):
            with self.assertRaises(ValueError):
                cv.validate_job(bad, None)
        for bad in (dict(attack, strikingHand="LeftFoot"), dict(attack, strikingHand=""),
                    dict(attack, id="enemy.hit", markers={"End": 10}, strikingHand="LeftHand"),
                    dict(attack, id="attack.x", category="attack", strikingHand="LeftHand")):
            with self.assertRaises(ValueError):
                cv.validate_job(bad, None)
        for change in ({"markers": {"End": 10}}, {"markers": {"Impact": 0, "End": 10}}, {"grip": "sword"},
                       {"markers": {"Impact": 10, "End": 10}}, {"markers": {"Hit": 4, "Impact": 4, "End": 10}},
                       {"rmFile": "a_RM.glb"}, {"recovery": {"clip": "", "frameRange": [0, 5]}},
                       {"recovery": {"clip": "r", "frameRange": [5, 5]}}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(attack, **change), tol)
        with self.assertRaises(ValueError):  # no other category gets a recovery
            cv.validate_job({"id": "movement.x", "category": "movement", "loop": False, "frameRange": [0, 10],
                             "markers": {"End": 10}, "recovery": {"clip": "r", "frameRange": [0, 5]}}, tol)

    def test_recovery_is_joined_only_when_the_poses_meet(self):
        tol = JOBS["loopTolerance"]
        a = {"b": [(am.IDENTITY, (0.0, 0.0, 0.0)), (am.rot_x(10), (0.0, 0.0, 1.0))]}
        b = {"b": [(am.rot_x(10.5), (0.0, 0.0, 1.0)), (am.rot_x(40), (0.0, 0.0, 2.0))]}
        cv.check_join("t", a, b, tol, 2.0)
        times, joined = cv.join_samples([0.0, 0.5], a, [0.0, 0.25], b)
        self.assertEqual(times, [0.0, 0.5, 0.75])
        self.assertEqual(joined["b"], a["b"] + b["b"][1:])
        times, joined = cv.join_samples([0.0, 0.5], a, [0.0, 0.25], b, 0.1)  # a release keeps both poses
        self.assertEqual((times, joined["b"]), ([0.0, 0.5, 0.6, 0.85], a["b"] + b["b"]))
        with self.assertRaises(SystemExit):
            cv.check_join("t", a, {"b": [(am.rot_x(12), (0.0, 0.0, 1.0))]}, tol, 2.0)
        with self.assertRaises(SystemExit):
            cv.check_join("t", a, {"b": [(am.rot_x(10), (0.0, 0.0, 1.1))]}, tol, 2.0)

    def test_combat_jobs(self):
        by_id = {j["id"]: j for j in JOBS["clips"] if j["category"] == "combat"}
        want = {
            "combat.chop": ("kaykit", "Melee_1H_Attack_Chop"),
            "combat.sliceDiagonal": ("kaykit", "Melee_1H_Attack_Slice_Diagonal"),
            "combat.sliceHorizontal": ("kaykit", "Melee_1H_Attack_Slice_Horizontal"),
            "combat.swordRight": ("quaternius-ual2", "Sword_Regular_A"),
            "combat.swordLeft": ("quaternius-ual2", "Sword_Regular_B"),
            "combat.swordOverhead": ("quaternius-ual2", "Sword_Heavy_Combo"),
        }
        self.assertEqual({k: (j["source"], j["clip"]) for k, j in by_id.items()}, want)
        for job in by_id.values():
            # the UAL2 cuts swing out of a fast wind-up, so they set their own start share; KayKit keeps STRIKE_SHARE
            self.assertEqual("trailOnShare" in job, job["source"] == "quaternius-ual2", job["id"])
            self.assertNotIn("strikes", job)
            self.assertEqual(job["grip"], "sword")
            self.assertEqual(job["weaponType"], "sword")
            self.assertIs(job["loop"], False)
            self.assertNotIn("rmFile", job)

    def test_combo_job(self):
        by_id = {j["id"]: j for j in JOBS["clips"] if j["category"] == "combo"}
        self.assertEqual(sorted(by_id), ["combo.sword"])
        job = by_id["combo.sword"]
        self.assertEqual((job["source"], job["clip"], job["grip"]), ("quaternius-ual2", "Sword_Regular_Combo", "sword"))
        self.assertEqual(len(job["strikes"]), 3, "the spin before the third strike does no damage")

    def test_validate_combo_rules(self):
        marks = {"TrailOn1": 2, "Hit1": 3, "TrailOff1": 4, "TrailOn2": 7, "Hit2": 8, "TrailOff2": 9, "End": 10}
        base = {"id": "combo.x", "category": "combo", "loop": False, "grip": "sword", "trailOnShare": 0.5,
                "frameRange": [0, 10], "strikes": [[0, 5], [6, 10]], "markers": marks}
        cv.validate_job(base, None)
        for change in ({"loop": True}, {"rmFile": "a_RM.glb"}, {"grip": None}, {"trailOnShare": None}, {"trailOnShare": 1},
                       {"strikes": None}, {"strikes": [[0, 10]]}, {"strikes": [[0, 7], [6, 10]]},
                       {"strikes": [[0, 5], [6, 11]]}, {"strikes": [[0, 5], [8, 10]]},
                       {"strikes": [[0, 3], [4, 5], [6, 10]]}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(base, **change), JOBS["loopTolerance"])
        for change in ({"TrailOn1": 0}, {"Hit1": 2}, {"Hit2": 9}, {"TrailOff1": 6}, {"Hit": 3}, {"End": 9}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(base, markers=dict(marks, **change)), None)
        for name in marks:
            with self.assertRaises(ValueError, msg="without " + name):
                cv.validate_job(dict(base, markers={k: v for k, v in marks.items() if k != name}), None)

    def test_blade_marker_shares(self):
        # tip at x along these positions, one sample per second; the blade is most forward in the last moving sample
        def track(xs, forward):
            return [{"tip": (float(x), 0.0, 0.0), "blade": (0.0, 0.0, -1.0 if i == forward else 0.0)}
                    for i, x in enumerate(xs)]

        xs = [0, 2, 4, 14, 24, 24, 24]  # speeds 2, 2, 10, 10, 0, 0
        times = [float(i) for i in range(len(xs))]
        self.assertEqual(cv.blade_markers(times, track(xs, 3)), {"TrailOn": 0.0, "Hit": 3.0, "TrailOff": 4.0})
        self.assertEqual(cv.blade_markers(times, track(xs, 3), 0.5), {"TrailOn": 2.0, "Hit": 3.0, "TrailOff": 4.0})
        # a strike that stops dead at contact: only a job with its own share may hit in the end sample
        self.assertEqual(cv.blade_markers(times, track(xs, 4))["Hit"], 1.0)
        self.assertEqual(cv.blade_markers(times, track(xs, 4), 0.5), {"TrailOn": 2.0, "Hit": 4.0, "TrailOff": 5.0})

    def test_validate_combat_rules(self):
        base = {"id": "combat.x", "category": "combat", "loop": False, "grip": "sword", "frameRange": [0, 10],
                "markers": {"TrailOn": 2, "Hit": 4, "TrailOff": 6, "End": 10}}
        cv.validate_job(base, None)
        cv.validate_job(dict(base, markers=dict(base["markers"], TrailOff=10)), None)  # TrailOff may be End
        cv.validate_job(dict(base, trailOnShare=0.5), None)
        for change in ({"loop": True}, {"rmFile": "a_RM.glb"}, {"grip": None}, {"trailOnShare": 0}, {"trailOnShare": 1}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(base, **change), JOBS["loopTolerance"])
        for change in ({"Hit": 2}, {"Hit": 6}, {"TrailOn": 5}, {"TrailOn": 0}, {"TrailOn": -1}, {"TrailOff": 11}, {"End": 9},
                       {"GatheringImpact": 4}):
            with self.assertRaises(ValueError, msg=str(change)):
                cv.validate_job(dict(base, markers=dict(base["markers"], **change)), None)
        for name in base["markers"]:
            marks = {k: v for k, v in base["markers"].items() if k != name}
            with self.assertRaises(ValueError, msg="without " + name):
                cv.validate_job(dict(base, markers=marks), None)

    def test_combat_markers_are_the_ones_the_trail_listens_to(self):
        text = read("src", "shared", "Eldoria", "TrailMarkers.luau")
        names = re.findall(r'"(\w+)"', re.search(r"TrailMarkers\.MARKERS = \{(.*?)\}", text).group(1))
        self.assertEqual(tuple(names), cv.COMBAT_MARKERS)

    def test_loop_seam_check_fails_instead_of_passing_a_bad_loop(self):
        zero = {"rx": 0.0, "ry": 0.0, "rz": 0.0, "x": 0.0, "y": 0.0, "z": 0.0}
        parts = ["LowerTorso", "Head"]

        def keys(last_rx=0.0, last_y=0.0):
            first = {p: dict(zero) for p in parts}
            last = {p: dict(zero) for p in parts}
            last["Head"]["rx"] = last_rx
            last["LowerTorso"]["y"] = last_y
            return [{"time": 0.0, "poses": first}, {"time": 1.0, "poses": last}]

        tol = JOBS["loopTolerance"]
        self.assertEqual(cv.check_loop_seam("t", keys(), parts, tol), (0.0, 0.0))
        cv.check_loop_seam("t", keys(0.9, 0.019), parts, tol)  # inside
        with self.assertRaises(SystemExit):
            cv.check_loop_seam("t", keys(1.2), parts, tol)  # rotation seam
        with self.assertRaises(SystemExit):
            cv.check_loop_seam("t", keys(0.0, 0.05), parts, tol)  # LowerTorso position seam
        self.assertAlmostEqual(cv.loop_seam(keys(30.0, 0.0), parts)[0], 30.0, places=3)

    def test_loop_speed_is_horizontal_travel_times_scale_over_duration(self):
        travel, speed = cv.loop_speed((0.0, 0.0, 0.0), (0.0, -1.5, 9.0), 2.0, 1.5)
        self.assertAlmostEqual(travel, 1.5)  # height does not count
        self.assertAlmostEqual(speed, 2.0)
        self.assertEqual(cv.loop_speed((1, 1, 0), (1, 1, 0), 2.0, 1.0)[1], 0.0)

    def test_assigned_sources(self):
        by_id = {j["id"]: j for j in JOBS["clips"]}
        self.assertEqual(by_id["harvest.chop"]["source"], "quaternius-ual2")
        self.assertEqual(by_id["harvest.chop"]["clip"], "TreeChopping_Loop")
        self.assertTrue(by_id["harvest.chop"]["file"].endswith("UAL2_Standard.glb"), "not the _RM root-motion file")
        self.assertEqual(by_id["harvest.gather"]["clip"], "Farm_Harvest")
        self.assertEqual(by_id["harvest.mine"]["source"], "kaykit")
        self.assertEqual(by_id["harvest.mine"]["clip"], "Pickaxing")
        self.assertEqual(by_id["movement.walk"]["source"], "quaternius-ual1")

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

    def test_sword_grip_correction_matches_weapon_grips(self):
        # The hand is turned so that OUR Handle rule puts blade and forward edge where the source weapon has them.
        text = read("src", "shared", "Eldoria", "WeaponGrips.luau")
        pitch = float(re.search(r"^\tsword = \{ gripPitchDeg = (-?[\d.]+)", text, re.M).group(1))
        for name in self.PROFILES:
            self.check_sword_grip(load("tools", "anim", "profiles", name), pitch)

    def check_sword_grip(self, p, pitch):
        grip = p["grips"]["sword"]
        self.assertIn(grip["part"], p["parts"])
        self.assertEqual(grip["gripPitchDeg"], pitch)
        self.assertEqual(grip["correctionDeg"], [pitch + 90, 0, 0])
        align = p["align"][p["parts"][grip["part"]]["align"]]
        m = am.rest_alignment(align["sourceDirBlender"], align["r15DirRoblox"])

        def error(correction):
            handle = cv.handle_orientation(am.mmul(m, am.from_euler_yxz(*correction)), grip)
            blade, edge = cv.source_blade(grip, am.IDENTITY, am.IDENTITY)
            return (cv.angle_deg(am.mvec(handle, (0, 0, -1)), blade), cv.angle_deg(am.mvec(handle, (0, -1, 0)), edge))

        for value in error(grip["correctionDeg"]):
            self.assertAlmostEqual(value, 0.0, places=3)
        for value in error((0, 0, 0)):  # what the plain hand mapping would give
            self.assertAlmostEqual(value, 20.0, places=3)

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
        jobs_by_id = {j["id"]: j for j in JOBS["clips"]}
        for entry in MANIFEST["clips"]:
            job = jobs_by_id[entry["id"]]
            harvest = job["category"] == "harvest"
            module = os.path.join("src", "shared", "Eldoria", "AnimationClips", reg[entry["id"]]["clip"] + ".luau")
            self.assertEqual(entry["module"].replace("/", os.sep), module)
            clip = parse_clip(read(module))
            self.assertEqual(clip["id"], entry["id"])
            self.assertEqual(clip["duration"], entry["duration"])
            self.assertIs(clip["loop"], job["loop"])
            self.assertIs(entry["loop"], job["loop"])
            self.assertIs(reg[entry["id"]]["loop"], job["loop"])
            self.assertEqual(reg[entry["id"]]["category"], job["category"])
            if job["loop"] and job["category"] == "shield":
                self.assertIsNone(reg[entry["id"]]["speed"], entry["id"])
                self.assertNotIn("speedStudsPerSecond", entry)
                self.assertLessEqual(entry["validation"]["loopSeamDegrees"], JOBS["loopTolerance"]["degrees"])
                self.assertLessEqual(entry["validation"]["loopSeamStuds"], JOBS["loopTolerance"]["studs"])
            elif job["loop"]:
                # the registry speed IS the manifest speed (generated, never hand-edited)
                self.assertEqual(reg[entry["id"]]["speed"], entry["speedStudsPerSecond"], entry["id"])
                self.assertEqual(entry["rmFile"], job["rmFile"])
                self.assertLessEqual(entry["validation"]["loopSeamDegrees"], JOBS["loopTolerance"]["degrees"])
                self.assertLessEqual(entry["validation"]["loopSeamStuds"], JOBS["loopTolerance"]["studs"])
                self.assertGreaterEqual(entry["speedStudsPerSecond"], 0)
            else:
                self.assertIsNone(reg[entry["id"]]["speed"], entry["id"])
                self.assertNotIn("speedStudsPerSecond", entry)
            self.assertEqual(clip["markers"], entry["markers"])
            self.assertEqual(len(clip["keyframes"]), entry["validation"]["keyframes"])
            for name in reg[entry["id"]]["markers"]:
                self.assertIn(name, clip["markers"], entry["id"] + " registry marker missing in the module")
            self.assertEqual(clip["markers"]["End"], clip["duration"])
            if harvest:
                self.assertTrue(0 < clip["markers"]["GatheringImpact"] < clip["duration"])
            elif job["category"] == "combat":
                marks = clip["markers"]
                self.assertEqual(sorted(marks), sorted(cv.COMBAT_MARKERS))
                self.assertEqual(reg[entry["id"]]["markers"], list(cv.COMBAT_MARKERS))
                self.assertTrue(0 < marks["TrailOn"] < marks["Hit"] < marks["TrailOff"] <= marks["End"], entry["id"])
            elif job["category"] == "combo":
                names = list(cv.combo_markers(len(job["strikes"])))
                self.assertEqual(sorted(clip["markers"]), sorted(names))
                self.assertEqual(reg[entry["id"]]["markers"], names)
                values = [clip["markers"][n] for n in names]
                self.assertTrue(values[0] > 0 and values == sorted(set(values)), "markers ascend strictly")
            elif "Impact" in job["markers"]:
                self.assertEqual(sorted(clip["markers"]), ["End", "Impact"])
                self.assertEqual(reg[entry["id"]]["markers"], ["Impact", "End"])
                self.assertTrue(0 < clip["markers"]["Impact"] < clip["duration"], entry["id"])
            else:
                self.assertEqual(sorted(clip["markers"]), ["End"])
            self.assertEqual(clip["keyframes"][0]["time"], 0.0)
            self.assertEqual(clip["keyframes"][-1]["time"], clip["duration"])
            times = [k["time"] for k in clip["keyframes"]]
            self.assertEqual(times, sorted(set(times)), "keys strictly ascending")

    def test_combat_markers_and_edge_come_from_the_committed_blade_motion(self):
        seen = 0
        for entry in MANIFEST["clips"]:
            if entry["category"] not in ("combat", "combo"):
                self.assertNotIn("grip", entry)
                continue
            seen += 1
            job = next(j for j in JOBS["clips"] if j["id"] == entry["id"])
            profile = load("tools", "anim", "profiles", job["profile"])
            grip = cv.job_grip(profile, job)
            clip = parse_clip(read(entry["module"]))
            times = am.sample_times(clip["duration"], 30)
            track = cv.blade_track(profile, grip, clip["keyframes"], times)
            found = cv.job_blade_markers(job, 24.0, times, track)  # both packs import at 24 source frames per second
            self.assertEqual(sorted([*found, "End"]), sorted(clip["markers"]), entry["id"])
            for name, value in found.items():
                self.assertAlmostEqual(clip["markers"][name], value, delta=1e-3, msg=entry["id"] + name)
            hits = [value for name, value in clip["markers"].items() if name.startswith("Hit")]
            self.assertEqual(len(hits), len(job.get("strikes", [0])), entry["id"])
            for at in hits:
                hit = min(range(len(times)), key=lambda i: abs(times[i] - at))
                velocity = tuple(track[hit]["tip"][k] - track[hit - 1]["tip"][k] for k in range(3))
                across = am.unit(tuple(velocity[k] - am.dot(velocity, track[hit]["blade"]) * track[hit]["blade"][k] for k in range(3)))
                self.assertLess(cv.angle_deg(track[hit]["edge"], across), 25.0, "%s forward edge leads the cut at %s" % (entry["id"], at))
            if job.get("strikes"):  # no strike is missing: outside the windows the tip stays below half of the weakest one
                speeds = cv.tip_speeds(times, track)
                windows = [[(f - job["frameRange"][0]) / 24.0 for f in w] for w in job["strikes"]]
                peaks = [max(v for v, t in zip(speeds, times) if a - 1e-4 <= t < b - 1e-4) for a, b in windows]
                rest = [v for v, t in zip(speeds, times) if not any(a - 1e-4 <= t < b - 1e-4 for a, b in windows)]
                self.assertLess(max(rest), min(peaks) / 2, entry["id"])
            self.assertEqual(entry.get("trailOnShare"), job.get("trailOnShare"))
            self.assertEqual(entry.get("strikes"), job.get("strikes"))
            report = entry["validation"]["grip"]
            self.assertEqual(entry["grip"], job["grip"])
            self.assertEqual(report["correctionDeg"], grip["correctionDeg"])
            self.assertLessEqual(report["bladeMaxErrorDeg"], 1.5, entry["id"])
            self.assertLessEqual(report["edgeMaxErrorDeg"], 1.5, entry["id"])
        self.assertEqual(seen, 7)

    def test_enemy_impact_is_the_most_forward_striking_hand(self):
        seen = 0
        for entry in MANIFEST["clips"]:
            if entry["category"] not in ("enemy", "attack") or "Impact" not in entry["markers"]:
                continue
            job = next(j for j in JOBS["clips"] if j["id"] == entry["id"])
            if job.get("release"):
                continue  # see test_enemy_release_is_the_end_of_the_aim
            seen += 1
            profile = load("tools", "anim", "profiles", job["profile"])
            parents = {k: s["parent"] for k, s in profile["parts"].items()}
            clip = parse_clip(read(entry["module"]))
            strike = (job["frameRange"][1] - job["frameRange"][0]) / 24.0  # without the recovery; 24 source frames per second
            times = [t for t in am.sample_times(clip["duration"], 30) if t <= strike + 1e-4]
            hands = [am.r15_forward(profile["r15Rig"], parents, loc)[cv.striking_hand(job)][1][2]
                     for loc in cv.reconstruct(clip["keyframes"], list(profile["parts"]), times)]
            self.assertAlmostEqual(times[hands.index(min(hands))], clip["markers"]["Impact"], delta=1e-3, msg=entry["id"])
            self.assertEqual(entry.get("strikingHand"), job.get("strikingHand"))
        self.assertEqual(seen, 13)

    def release_pose(self, id_, at=None):
        """Forward kinematics of a release clip, at its Impact unless a time is given."""
        job = next(j for j in JOBS["clips"] if j["id"] == id_)
        clip = parse_clip(read(next(e for e in MANIFEST["clips"] if e["id"] == id_)["module"]))
        profile = load("tools", "anim", "profiles", job["profile"])
        parents = {k: s["parent"] for k, s in profile["parts"].items()}
        at = clip["markers"]["Impact"] if at is None else at
        loc = cv.reconstruct(clip["keyframes"], list(profile["parts"]), [at])[0]
        return job, clip, am.r15_forward(profile["r15Rig"], parents, loc)

    def test_enemy_release_is_the_end_of_the_aim(self):
        for id_ in ("enemy.bowAttack", "enemy.spellAttack"):
            job, clip, pose = self.release_pose(id_)
            aim_ends = (job["frameRange"][1] - job["frameRange"][0]) / 24.0
            self.assertAlmostEqual(clip["markers"]["Impact"], aim_ends - 1 / 30.0, delta=1e-3, msg=id_)
            impact = pose["LeftHand"][1][2]
            self.assertLess(impact, -1.8, "%s: the left hand points forward" % id_)
            for index in range(int(aim_ends * 30) + 1):
                self.assertLess(impact, self.release_pose(id_, index / 30.0)[2]["LeftHand"][1][2] + 0.15, id_)
        pose = self.release_pose("enemy.bowAttack")[2]
        self.assertGreater(pose["RightHand"][1][2] - pose["LeftHand"][1][2], 2, "the string is drawn")

    def test_enemy_bow_and_staff_are_held_upright(self):
        text = read("src", "server", "EnemyRangedWeapon.luau")

        def turned(pose, hand, pitch, yaw, roll):
            place = am.mmul(am.mmul(am.rot_y(yaw), am.rot_x(pitch)), am.rot_z(roll))
            turn = am.mmul(pose[hand][0], place)
            return am.mvec(turn, (0, 0, -1)), am.mvec(turn, (0, 1, 0))

        hold = re.search(r'item = "Shortbow", hand = "Left", pitch = (-?\d+), yaw = (-?\d+), roll = (-?\d+)', text)
        ahead, up = turned(self.release_pose("enemy.bowAttack")[2], "LeftHand", *map(float, hold.groups()))
        self.assertLess(ahead[2], -0.98, "the arrow direction is forward")
        self.assertGreater(up[1], 0.8, "the upper limb is up")
        hold = re.search(r'hand = "Right", pitch = (-?\d+), yaw = (-?\d+), roll = (-?\d+)', text)
        tip, _ = turned(self.release_pose("enemy.spellAttack")[2], "RightHand", *map(float, hold.groups()))
        self.assertGreater(tip[1], 0.8, "the tip of the staff is up")

    def test_manifest_matches_jobs_and_sources_table(self):
        by_id = {j["id"]: j for j in JOBS["clips"]}
        for entry in MANIFEST["clips"]:
            job = by_id[entry["id"]]
            spec = fetch.SOURCES[job["source"]]
            self.assertEqual(entry["source"], job["source"])
            self.assertEqual(entry["sourceSha256"], spec["sha256"])
            self.assertEqual(entry["sourceClip"], job["clip"])
            self.assertEqual(entry["sourceFile"], job["file"])
            self.assertEqual(entry["sourceFrameRange"], [float(v) for v in job["frameRange"]])
            self.assertEqual(entry["sourceFrames"], job["markers"])
            self.assertEqual(entry.get("recovery"), job.get("recovery"))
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
        modules = ("HarvestMine", "CombatChop", "CombatSliceDiagonal", "CombatSliceHorizontal", "EnemyBowAttack")
        self.assertEqual(sorted(set(re.findall(r"(?:Harvest|Combat|Movement|Enemy)[A-Z]\w+", kay))), sorted(modules))
        for name in ("Melee_1H_Attack_Chop", "Melee_1H_Attack_Slice_Diagonal", "Melee_1H_Attack_Slice_Horizontal",
                     "Ranged_Bow_Draw", "Ranged_Bow_Release"):
            self.assertIn(name, kay)
        self.assertNotIn("HarvestChop", kay)
        self.assertNotIn("HarvestGather", kay)
        q = text[text.index("## Quaternius Universal Animation Library 2"):].split("\n## ")[0]
        spec = fetch.SOURCES["quaternius-ual2"]
        for needle in (spec["page"], spec["sha256"], "License.txt", "CC0", "quaternius.com/license.html", "HarvestChop",
                       "HarvestGather", "EnemyZombieIdle", "EnemyZombieWalk", "EnemyZombieAttack", "EnemyAttack",
                       "EnemyHookAttack", "EnemyBackhandAttack", "EnemyOverheadAttack", "EnemySmashAttack", "EnemySweepAttack"):
            self.assertIn(needle, q)
        for name in ("ReactionKnockback", "ReactionGetUp", "ReactionShieldBreak", "ReactionSwordBlock", "AttackSwordA",
                     "AttackSwordARec", "AttackSwordB", "AttackSwordBRec", "AttackSwordC", "CombatSwordRight",
                     "CombatSwordLeft", "CombatSwordOverhead", "ComboSword", "Sword_Heavy_Combo", "Sword_Regular_Combo"):
            self.assertIn(name, q)
        self.assertNotIn("HarvestMine", q)
        self.assertNotIn("Movement", q)
        for name in ("EnemyHit", "EnemyJabAttack", "EnemyCrossAttack", "EnemySlashAttack"):
            self.assertNotIn(name, q)

    def test_ual1_notice_names_exactly_the_seven_movement_modules(self):
        text = read("THIRD-PARTY-NOTICES.md")
        q = text[text.index("## Quaternius Universal Animation Library [Standard]"):].split("\n## ")[0]
        spec = fetch.SOURCES["quaternius-ual1"]
        for needle in (spec["page"], spec["sha256"], str(spec["sizeBytes"]), "License.txt", "CC0", "UAL1_Standard.glb",
                       "UAL1_Standard_RM.glb"):
            self.assertIn(needle, q)
        modules = ("MovementIdle", "MovementWalk", "MovementJog", "MovementSprint", "MovementJumpStart", "MovementFall",
                   "MovementLand")
        for name in modules:
            self.assertIn(name, q)
        self.assertEqual(sorted(set(re.findall(r"Movement[A-Z]\w+", q))), sorted(modules))
        self.assertEqual(sorted(set(re.findall(r"Enemy[A-Z]\w+", q))),
                         ["EnemyCrossAttack", "EnemyHit", "EnemyJabAttack", "EnemySlashAttack", "EnemySpellAttack"])
        for name in ("ReactionHitChest", "ReactionHitHead"):
            self.assertIn(name, q)
        self.assertNotIn("Harvest", q)
        self.assertEqual(spec["noticeAnchor"], "THIRD-PARTY-NOTICES.md#quaternius-universal-animation-library-standard")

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
