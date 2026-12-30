"""Blender headless converter: licence-gated humanoid clips (KayKit, Quaternius UAL2, ...) -> R15 keyframe modules.

Run (from the repo root, after `py -I tools/anim/fetch.py SOURCE`):
  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/anim/convert.py -- [--suggest] [--only harvest.chop]

Steps per clip: import the GLB/FBX (data only, no scripts), sample every pose bone at 30 fps, take the WORLD-space
rotation delta of each mapped bone against its rest orientation, correct the rest pose (T-pose source -> arms-down
R15) with a constant alignment, build joint-local R15 Transforms, strip root motion (in place), reduce keys with a
slerp error tolerance, add the sidecar markers and write src/shared/Eldoria/AnimationClips/<Module>.luau plus
assets/animations/manifest.json. Refuses to write anything unless the archive licence gate passes (CC0).

Loop clips (job `loop: true`): the first and the last pose must agree within `loopTolerance` of jobs.json (rotation of
every part, LowerTorso position); otherwise the run FAILS before anything is written (never overwritten, never widened).
A job with `rmFile` (the root-motion twin of the same pack) also gets a speed in studs per second: horizontal root
travel over the job's frame range in that file x positionScale / duration; its duration must equal the in-place clip.
Nothing is written until every selected job has converted and passed its checks.
"""
import hashlib
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import animmath as am  # noqa: E402
import emit_luau  # noqa: E402
import licence_gate  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))


def load_json(path):
    with open(path, encoding="utf8") as fh:
        return json.load(fh)


def check_sources(jobs, selected):
    """Per source used by the selected jobs: licence gate + integrity. The licence text INSIDE the archive must say
    CC0, the archive must still match its recorded sha256 and the sha256/size of the fetch.py sources table, and the
    files used must lie inside the extraction dir. Returns {source key: record}."""
    import fetch

    records = {}
    for key in sorted({j["source"] for j in selected}):
        spec = jobs["sources"][key]
        rec_path = os.path.join(ROOT, spec["record"])
        if not os.path.isfile(rec_path):
            raise SystemExit("no cache record for source %s - run: py -I tools/anim/fetch.py %s" % (key, key))
        rec = load_json(rec_path)
        table = fetch.SOURCES[key]
        if rec["sha256"] != table["sha256"] or rec["sizeBytes"] != table["sizeBytes"]:
            raise SystemExit("record of %s does not match the sources table - fetch again" % key)
        ok, reason, _chosen = licence_gate.gate_archive({rec.get("licenceFile") or "": rec.get("licenceText") or ""})
        if not ok or rec.get("licenceFile") != table["licenceFile"]:
            raise SystemExit("LICENCE GATE (%s): %s - refusing to write committed files" % (key, reason))
        with open(rec["archivePath"], "rb") as fh:
            if hashlib.sha256(fh.read()).hexdigest() != rec["sha256"]:
                raise SystemExit("archive sha256 differs from the record - fetch again")
        base = os.path.realpath(rec["extractedPath"])
        for job in selected:
            if job["source"] != key:
                continue
            for rel in (job["file"], job.get("rmFile")):
                if rel is None:
                    continue
                target = os.path.realpath(os.path.join(base, table["archiveRoot"], rel))
                if not target.startswith(base + os.sep) or not os.path.isfile(target):
                    raise SystemExit("source file missing or outside the extraction dir: " + rel)
        records[key] = rec
    return records


def source_path(rec, job, key="file"):
    import fetch

    return os.path.join(rec["extractedPath"], fetch.SOURCES[job["source"]]["archiveRoot"], job[key])


COMBAT_MARKERS = ("TrailOn", "Hit", "TrailOff", "End")  # TrailMarkers.MARKERS
STRIKE_MARKERS = COMBAT_MARKERS[:3]


def combo_markers(count):
    """Flat marker names of a combo in time order: TrailOn1, Hit1, TrailOff1, TrailOn2, ... End."""
    return tuple(name + str(i + 1) for i in range(count) for name in STRIKE_MARKERS) + ("End",)


STRIKING_HANDS = ("RightHand", "LeftHand")


def striking_hand(job):
    """R15 part whose most forward sample inside the job's frameRange is Impact; the right hand unless the job names one."""
    return job.get("strikingHand", STRIKING_HANDS[0])


def validate_job(job, tolerance):
    """Pure job rules. Harvest: one-shot with an impact marker. Movement: End marker at the range end; a loop needs
    the jobs.json loopTolerance and a rmFile (speed). Combat: one-shot with a grip and the four trail markers of
    src/shared/Eldoria/TrailMarkers.luau, TrailOn < Hit < TrailOff <= End, TrailOn never at the range start. Combo: see validate_combo_job. Shield: loop or one-shot, no grip, no rmFile,
    markers exactly {End}, a weaponType (the shield kind) is mandatory, a loop needs the jobs.json loopTolerance.
    Reaction and attack: see validate_reaction_job / validate_attack_job.
    Enemy: no grip; a loop follows the movement loop rules (rmFile, loopTolerance, markers exactly {End}); a one-shot has
    {End} or {Impact, End}, an attack (id ends in "attack") must have Impact inside the range. Only an enemy one-shot may
    carry a `recovery` {clip, frameRange}: a second action of the same file, or the rest of the same action, appended after
    the range (see sample_job). An enemy attack may name its `strikingHand` (see striking_hand), or be a `release`: the
    aimed pose is held at the end of the range and the recovery is the shot itself (Impact: the sample before the range end).
    Raises ValueError."""
    lo, hi = job["frameRange"]
    if not lo < hi:
        raise ValueError("%s: empty frame range" % job["id"])
    if "End" not in job["markers"] or job["markers"]["End"] != hi:
        raise ValueError("%s: End marker must be the range end" % job["id"])
    if job.get("recovery") and job["category"] != "enemy":
        raise ValueError("%s: only enemy clips may carry a recovery" % job["id"])
    if job.get("strikingHand") is not None and not (
        job["category"] == "enemy" and "Impact" in job["markers"] and job["strikingHand"] in STRIKING_HANDS
    ):
        raise ValueError("%s: strikingHand is LeftHand or RightHand of an enemy clip with Impact" % job["id"])
    if job.get("release") is not None and not (job["release"] is True and job["category"] == "enemy"
                                               and "Impact" in job["markers"] and job.get("recovery")
                                               and not job.get("strikingHand")):
        raise ValueError("%s: release belongs to an enemy attack with Impact and a recovery, without strikingHand" % job["id"])
    if job["category"] == "harvest":
        if job["loop"]:
            raise ValueError("job %s: harvest clips are one-shots (loop=false)" % job["id"])
        if "GatheringImpact" not in job["markers"]:
            raise ValueError("%s: harvest needs GatheringImpact" % job["id"])
    elif job["category"] == "movement":
        if job["loop"]:
            if not job.get("rmFile"):
                raise ValueError("%s: a loop clip needs rmFile for its speed" % job["id"])
            if not tolerance or tolerance.get("degrees", 0) <= 0 or tolerance.get("studs", 0) <= 0:
                raise ValueError("%s: loopTolerance missing in jobs.json" % job["id"])
        elif job.get("rmFile"):
            raise ValueError("%s: only loop clips carry a speed" % job["id"])
    elif job["category"] == "combat":
        if job["loop"]:
            raise ValueError("%s: combat clips are one-shots (loop=false)" % job["id"])
        if job.get("rmFile"):
            raise ValueError("%s: only loop clips carry a speed" % job["id"])
        if not job.get("grip"):
            raise ValueError("%s: a combat clip needs the grip of its profile" % job["id"])
        marks = job["markers"]
        if set(marks) != set(COMBAT_MARKERS):
            raise ValueError("%s: combat markers must be exactly %s" % (job["id"], ", ".join(COMBAT_MARKERS)))
        check_trail_on_share(job)
        if not lo < marks["TrailOn"] < marks["Hit"] < marks["TrailOff"] <= marks["End"]:
            raise ValueError("%s: markers must keep start < TrailOn < Hit < TrailOff <= End" % job["id"])
    elif job["category"] == "combo":
        validate_combo_job(job)
    elif job["category"] == "shield":
        if not job.get("weaponType"):
            raise ValueError("%s: a shield clip needs a weaponType" % job["id"])
        if job.get("grip"):
            raise ValueError("%s: a shield clip carries no grip" % job["id"])
        if job.get("rmFile"):
            raise ValueError("%s: shield clips are in place, no speed" % job["id"])
        if set(job["markers"]) != {"End"}:
            raise ValueError("%s: shield markers must be exactly End" % job["id"])
        if job["loop"] and (not tolerance or tolerance.get("degrees", 0) <= 0 or tolerance.get("studs", 0) <= 0):
            raise ValueError("%s: loopTolerance missing in jobs.json" % job["id"])
    elif job["category"] == "enemy":
        validate_enemy_job(job, tolerance)
    elif job["category"] == "reaction":
        validate_reaction_job(job)
    elif job["category"] == "attack":
        validate_attack_job(job)
    else:
        raise ValueError("%s: unknown category %r" % (job["id"], job["category"]))


def check_trail_on_share(job):
    share = job.get("trailOnShare")
    if share is not None and not 0 < share < 1:
        raise ValueError("%s: trailOnShare must lie between 0 and 1" % job["id"])


def validate_combo_job(job):
    """Several sword strikes in one clip: a one-shot with a grip, a trailOnShare and `strikes`, one source frame window
    [from, to] per DAMAGING strike (ascending, no overlap; a motion without damage has no window). Markers are flat and
    numbered (combo_markers), those of strike i inside window i. Raises ValueError."""
    lo, hi = job["frameRange"]
    marks = job["markers"]
    if job["loop"] or job.get("rmFile"):
        raise ValueError("%s: combo clips are one-shots without rmFile" % job["id"])
    if not job.get("grip") or job.get("trailOnShare") is None:
        raise ValueError("%s: a combo needs a grip and a trailOnShare" % job["id"])
    check_trail_on_share(job)
    strikes = job.get("strikes") or []
    if len(strikes) < 2:
        raise ValueError("%s: a combo needs at least two strikes" % job["id"])
    if set(marks) != set(combo_markers(len(strikes))):
        raise ValueError("%s: combo markers must be exactly %s" % (job["id"], ", ".join(combo_markers(len(strikes)))))
    previous = lo
    for i, (start, stop) in enumerate(strikes):
        if not previous <= start < stop <= hi:
            raise ValueError("%s: strike windows must ascend inside the frame range" % job["id"])
        on, hit, off = (marks[name + str(i + 1)] for name in STRIKE_MARKERS)
        if not (lo < on and start <= on < hit < off <= stop):
            raise ValueError("%s: strike %d must keep TrailOn < Hit < TrailOff inside its window" % (job["id"], i + 1))
        previous = stop


def validate_reaction_job(job):
    """Player reactions and guards (hit, knockback, get up, shield break, sword block): one-shot, in place, no grip (a
    sword block is not verified against a blade),
    no rmFile, markers {End} or {Impact, End} with Impact inside the range. Raises ValueError."""
    lo, hi = job["frameRange"]
    marks = job["markers"]
    if job["loop"]:
        raise ValueError("%s: reaction clips are one-shots (loop=false)" % job["id"])
    if job.get("grip"):
        raise ValueError("%s: a reaction clip carries no grip" % job["id"])
    if job.get("rmFile"):
        raise ValueError("%s: reaction clips are in place, no speed" % job["id"])
    if job.get("recovery"):
        raise ValueError("%s: a reaction clip has no recovery" % job["id"])
    if set(marks) - {"Impact", "End"}:
        raise ValueError("%s: reaction markers are End and optional Impact only" % job["id"])
    if "Impact" in marks and not lo < marks["Impact"] < hi:
        raise ValueError("%s: Impact must lie inside the frame range" % job["id"])


def validate_attack_job(job):
    """Player sword swings of the UAL without a grip and blade markers (the gripped ones are combat/combo jobs): like a reaction, but a swing needs
    Impact (the right hand furthest forward, a visual cue; damage time stays with the server). A recovery clip (id ends in
    "Rec") has End only. Raises ValueError."""
    marks = job["markers"]
    rec = job["id"].endswith("Rec")
    if rec and "Impact" in marks:
        raise ValueError("%s: a recovery clip has no Impact" % job["id"])
    if not rec and "Impact" not in marks:
        raise ValueError("%s: an attack needs Impact" % job["id"])
    validate_reaction_job(job)


def validate_enemy_job(job, tolerance):
    lo, hi = job["frameRange"]
    marks = job["markers"]
    attack = job["id"].lower().endswith("attack")
    if job.get("grip"):
        raise ValueError("%s: an enemy clip carries no grip" % job["id"])
    if job["loop"]:
        if attack or job.get("recovery"):
            raise ValueError("%s: attacks and clips with a recovery are one-shots (loop=false)" % job["id"])
        if not job.get("rmFile"):
            raise ValueError("%s: a loop clip needs rmFile for its speed" % job["id"])
        if not tolerance or tolerance.get("degrees", 0) <= 0 or tolerance.get("studs", 0) <= 0:
            raise ValueError("%s: loopTolerance missing in jobs.json" % job["id"])
        if set(marks) != {"End"}:
            raise ValueError("%s: enemy loop markers must be exactly End" % job["id"])
        return
    if job.get("rmFile"):
        raise ValueError("%s: only loop clips carry a speed" % job["id"])
    if set(marks) - {"Impact", "End"}:
        raise ValueError("%s: enemy markers are Impact and End only" % job["id"])
    if attack and "Impact" not in marks:
        raise ValueError("%s: an enemy attack needs Impact" % job["id"])
    if "Impact" in marks and not lo < marks["Impact"] < hi:
        raise ValueError("%s: Impact must lie inside the frame range" % job["id"])
    recovery = job.get("recovery")
    if recovery:
        if not recovery.get("clip") or not recovery["frameRange"][0] < recovery["frameRange"][1]:
            raise ValueError("%s: a recovery needs a clip and a frame range" % job["id"])


RELEASE_JOIN_DEGREES = 30.0  # a released string or hand snaps within RELEASE_FRAMES; more than this is another pose
RELEASE_FRAMES = 2


def join_samples(times, samples, more_times, more_samples, gap=0.0):
    """Append a second sampled action; its first sample replaces nothing (it must equal the last one, see check_join).
    With a `gap` (a release, seconds) the first sample is kept that long after the last one: the poses need not be equal."""
    end = times[-1]
    if gap > 0:
        return times + [end + gap + t for t in more_times], {name: samples[name] + more_samples[name] for name in samples}
    joined = {name: samples[name] + more_samples[name][1:] for name in samples}
    return times + [end + t for t in more_times[1:]], joined


def check_join(job_id, samples, more_samples, tolerance, scale):
    """The recovery must start in the pose the main range ends in: world rotation of every sampled bone in degrees and
    bone position in studs. Raises SystemExit beyond the loopTolerance. Pure apart from that."""
    degrees = max(am.quat_angle_deg(am.quat_from_matrix(samples[n][-1][0]), am.quat_from_matrix(more_samples[n][0][0]))
                  for n in samples)
    studs = scale * max(am.norm(tuple(samples[n][-1][1][k] - more_samples[n][0][1][k] for k in range(3))) for n in samples)
    if degrees > tolerance["degrees"] or studs > tolerance["studs"]:
        raise SystemExit("RECOVERY JOIN (%s): poses differ by %.3f deg / %.4f studs - nothing written" % (job_id, degrees, studs))
    return degrees, studs


def loop_seam(keyframes, parts):
    """First vs last key: (max rotation difference of any part in degrees, LowerTorso position difference in studs)."""
    first, last = keyframes[0]["poses"], keyframes[-1]["poses"]

    def quat(pose):
        return am.quat_from_matrix(am.from_euler_yxz(*[pose.get(f, 0.0) for f in ("rx", "ry", "rz")]))

    degrees = max(am.quat_angle_deg(quat(first[p]), quat(last[p])) for p in parts)
    a, b = first["LowerTorso"], last["LowerTorso"]
    studs = am.norm(tuple(b.get(f, 0.0) - a.get(f, 0.0) for f in ("x", "y", "z")))
    return degrees, studs


def check_loop_seam(job_id, keyframes, parts, tolerance):
    """Raises SystemExit when the loop does not close within the tolerance. Pure apart from that."""
    degrees, studs = loop_seam(keyframes, parts)
    if degrees > tolerance["degrees"] or studs > tolerance["studs"]:
        raise SystemExit(
            "LOOP SEAM (%s): first/last pose differ by %.3f deg / %.4f studs, tolerance %.3f deg / %.4f studs - nothing written"
            % (job_id, degrees, studs, tolerance["degrees"], tolerance["studs"])
        )
    return degrees, studs


def loop_speed(first_root, last_root, scale, duration):
    """Studs per second from the root bone at the first/last sample of the root-motion twin (Blender Z is up, so only
    X and Y count). Pure."""
    travel = am.norm((last_root[0] - first_root[0], last_root[1] - first_root[1], 0.0))
    return travel, travel * scale / duration


# ---------------------------------------------------------------- Blender side
def blender_import(path):
    import bpy

    bpy.ops.wm.read_factory_settings(use_empty=True)
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    else:
        raise SystemExit("unsupported source format: " + path)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    if arm.animation_data:
        for track in list(arm.animation_data.nla_tracks):
            arm.animation_data.nla_tracks.remove(track)
    return bpy, arm


def mat3(m):
    return am.orthonormalize(tuple(tuple(m[i][j] for j in range(3)) for i in range(3)))


def sample_source(bpy, arm, action_name, fps_out, bones, frame_range=None):
    """Sample world rotation and head position of `bones` (+ root) at fps_out. Returns (duration, times, per-bone
    list of (rot3x3 world pose, head position world) per sample, rest data, source fps)."""
    action = bpy.data.actions[action_name]
    if arm.animation_data is None:
        arm.animation_data_create()
    arm.animation_data.action = action
    scene = bpy.context.scene
    src_fps = scene.render.fps / scene.render.fps_base
    lo, hi = frame_range if frame_range else action.frame_range
    duration = (hi - lo) / src_fps
    times = am.sample_times(duration, fps_out)
    world = arm.matrix_world
    rest = {}
    for name in bones:
        pb = arm.pose.bones[name]
        rm = world @ pb.bone.matrix_local
        rest[name] = (mat3(rm.to_3x3()), tuple(rm.translation))
    samples = {name: [] for name in bones}
    for t in times:
        frame = lo + t * src_fps
        whole = int(frame // 1)
        scene.frame_set(whole, subframe=frame - whole)
        bpy.context.view_layer.update()
        for name in bones:
            pm = world @ arm.pose.bones[name].matrix
            samples[name].append((mat3(pm.to_3x3()), tuple(pm.translation)))
    return duration, times, samples, rest, src_fps, (lo, hi)


def action_names(bpy):
    return sorted(a.name for a in bpy.data.actions)


# ---------------------------------------------------------------- retarget (pure maths on sampled data)
def job_grip(profile, job):
    """The profile's grip named by the job, or None. A grip replaces the bone of ONE part (the weapon hand) by the bone
    the source weapon hangs on and adds a constant part-local wrist correction, so the held blade points as in the source."""
    return profile["grips"][job["grip"]] if job.get("grip") else None


def retarget(profile, times, samples, rest, tol, grip=None):
    parts = profile["parts"]
    aligns = {k: am.rest_alignment(v["sourceDirBlender"], v["r15DirRoblox"]) for k, v in profile["align"].items()}
    n = len(times)
    world_o = {}
    for part, spec in parts.items():
        bone = spec["bone"]
        m_align = aligns.get(spec.get("align"), am.IDENTITY)
        world_o[part] = [
            am.part_world_orientation(am.world_delta(samples[bone][i][0], rest[bone][0]), m_align) for i in range(n)
        ]
    if grip:
        bone = grip["bone"]
        m_hand = am.mmul(aligns[parts[grip["part"]]["align"]], am.from_euler_yxz(*grip["correctionDeg"]))
        world_o[grip["part"]] = [
            am.part_world_orientation(am.world_delta(samples[bone][i][0], rest[bone][0]), m_hand) for i in range(n)
        ]
    pel = profile["pelvis"]
    src_leg = am.norm(tuple(rest[pel["sourceLegFrom"]][1][k] - rest[pel["sourceLegTo"]][1][k] for k in range(3)))
    scale = pel["r15HipToAnkle"] / src_leg
    root = profile["rootBone"]
    series = {}
    for part, spec in parts.items():
        quats, pos = [], []
        for i in range(n):
            parent = spec["parent"]
            p_o = am.IDENTITY if parent == "HumanoidRootPart" else world_o[parent][i]
            local = am.local_rotation(p_o, world_o[part][i])
            quats.append(am.quat_from_matrix(local))
            if part == pel["part"]:
                # in place: the pelvis position is taken RELATIVE to the root bone, so root travel is dropped
                hip = samples[pel["bone"]][i][1]
                rt = samples[root][i][1]
                rel = tuple(hip[k] - rt[k] for k in range(3))
                rest_rel = tuple(rest[pel["bone"]][1][k] - rest[root][1][k] for k in range(3))
                pos.append(am.position_delta(rel, rest_rel, scale))
            else:
                pos.append((0.0, 0.0, 0.0))
        series[part] = (quats, pos)
    return series, scale


def root_travel(profile, samples):
    root = profile["rootBone"]
    pts = [s[1] for s in samples[root]]
    return max(am.norm(tuple(p[k] - pts[0][k] for k in range(3))) for p in pts)


def build_keys(times, series, tol, markers, fps):
    """Per part reduce, then merge into keyframes {time, poses}. Marker samples are kept for every part."""
    force = [min(range(len(times)), key=lambda i: abs(times[i] - t)) for t in markers.values()]
    per_part = {}
    report = {}
    for part, (quats, pos) in series.items():
        kept = am.decimate(times, quats, pos, tol["degrees"], tol["studs"], force)
        err = am.max_reconstruction_error(times, quats, pos, kept)
        eul = []
        prev = None
        for i in kept:
            e = am.to_euler_yxz(am.quat_to_matrix(quats[i]))
            e = e if prev is None else am.unwrap_euler(prev, e)
            prev = e
            eul.append(e)
        per_part[part] = {i: (eul[k], pos[i]) for k, i in enumerate(kept)}
        report[part] = {"keys": len(kept), "maxErrorDeg": round(err[0], 3), "maxErrorStuds": round(err[1], 4)}
    frames = sorted({i for d in per_part.values() for i in d})
    keyframes = []
    for i in frames:
        poses = {}
        for part, d in per_part.items():
            if i in d:
                e, p = d[i]
                poses[part] = {"rx": e[0], "ry": e[1], "rz": e[2], "x": p[0], "y": p[1], "z": p[2]}
        keyframes.append({"time": round(times[i], 4), "poses": poses})
    return keyframes, report


def reconstruct(keyframes, parts, times):
    """Evaluate the emitted (rounded) keys the way the client does (slerp + lerp per part) at `times`."""
    out = []
    for t in times:
        locals_ = {}
        for part in parts:
            ks = [k for k in keyframes if part in k["poses"]]
            before = max((k for k in ks if k["time"] <= t + 1e-9), key=lambda k: k["time"], default=ks[0])
            after = min((k for k in ks if k["time"] > t + 1e-9), key=lambda k: k["time"], default=before)
            a, b = before["poses"][part], after["poses"][part]
            u = 0.0 if after is before else (t - before["time"]) / (after["time"] - before["time"])
            qa = am.quat_from_matrix(am.from_euler_yxz(a["rx"], a["ry"], a["rz"]))
            qb = am.quat_from_matrix(am.from_euler_yxz(b["rx"], b["ry"], b["rz"]))
            e = am.to_euler_yxz(am.quat_to_matrix(am.quat_slerp(qa, qb, u)))
            locals_[part] = (e[0], e[1], e[2], *(a[f] + (b[f] - a[f]) * u for f in ("x", "y", "z")))
        out.append(locals_)
    return out


# ---------------------------------------------------------------- held blade (pure)
def handle_orientation(hand, grip):
    """World orientation of the Handle: RightHand * Rx(-90) * Grip^-1 (rule of src/shared/Eldoria/WeaponGrips.luau).
    The blade runs along Handle -Z, the forward edge is Handle -Y."""
    return am.mmul(hand, am.mmul(am.rot_x(-90), am.rot_x(-grip["gripPitchDeg"])))


def source_blade(grip, rest_rot, pose_rot):
    """(blade, edge) directions of the SOURCE weapon in Roblox axes for one sampled pose of the grip bone."""
    delta = am.world_delta(pose_rot, rest_rot)
    return tuple(am.mvec(am.BLENDER_TO_ROBLOX, am.mvec(delta, grip[k])) for k in ("restBladeDirBlender", "restEdgeDirBlender"))


def blade_track(profile, grip, keyframes, times):
    """Per time the blade held by the R15 rig: {blade, edge, tip, wrist}; wrist = angle hand vs lower arm in degrees."""
    parents = {p: s["parent"] for p, s in profile["parts"].items()}
    lower = parents[grip["part"]]
    out = []
    for loc in reconstruct(keyframes, list(profile["parts"]), times):
        fk = am.r15_forward(profile["r15Rig"], parents, loc)
        rot, pos = fk[grip["part"]]
        handle = handle_orientation(rot, grip)
        blade = am.mvec(handle, (0.0, 0.0, -1.0))
        out.append({
            "blade": blade, "edge": am.mvec(handle, (0.0, -1.0, 0.0)),
            "tip": tuple(pos[k] + blade[k] * grip["bladeReachStuds"] for k in range(3)),
            "wrist": angle_deg(am.mvec(rot, (0.0, -1.0, 0.0)), am.mvec(fk[lower][0], (0.0, -1.0, 0.0))),
        })
    return out


def angle_deg(a, b):
    return am.quat_angle_deg(am.quat_from_matrix(am.shortest_arc(a, b)), (1.0, 0.0, 0.0, 0.0))


def tip_speeds(times, track):
    """Studs per second of the blade tip between sample i and i + 1."""
    return [am.norm(tuple(b["tip"][k] - a["tip"][k] for k in range(3))) / (t1 - t0)
            for a, b, t0, t1 in zip(track, track[1:], times, times[1:])]


STRIKE_SHARE = 0.15  # of the peak tip speed


def blade_markers(times, track, on_share=None):
    """Marker times from the retargeted blade: the strike is the run of samples around the fastest one in which the tip
    keeps STRIKE_SHARE of the peak speed (TrailOn = its start, TrailOff = its end); Hit = the sample strictly inside
    where the blade points most forward (Roblox -Z), i.e. passes the target in front.
    on_share (trailOnShare of a job) replaces STRIKE_SHARE for the START only, so a fast wind-up is not part of the trail.
    Such a strike may also stop dead at contact: its end sample may be the Hit, TrailOff is then one sample later."""
    speeds = tip_speeds(times, track)
    first = last = max(range(len(speeds)), key=lambda i: speeds[i])
    floor = speeds[first] * STRIKE_SHARE
    on_floor = speeds[first] * (STRIKE_SHARE if on_share is None else on_share)
    while first > 0 and speeds[first - 1] >= on_floor:
        first -= 1
    while last < len(speeds) - 1 and speeds[last + 1] >= floor:
        last += 1
    if last == first:
        raise ValueError("strike shorter than two samples")
    stop = last + 1 if on_share is None else min(last + 2, len(times) - 1)
    hit = min(range(first + 1, stop), key=lambda i: track[i]["blade"][2])
    return {"TrailOn": times[first], "Hit": times[hit], "TrailOff": times[max(last, hit) + 1]}


def job_blade_markers(job, src_fps, times, track):
    """Blade markers (seconds in the clip) of a gripped job: one strike, or one per window of a combo with numbered names."""
    share = job.get("trailOnShare")
    if not job.get("strikes"):
        return blade_markers(times, track, share)
    lo = job["frameRange"][0]
    out = {}
    for n, (start, stop) in enumerate(job["strikes"], 1):
        inside = [i for i, t in enumerate(times) if (start - lo) / src_fps - 1e-4 <= t <= (stop - lo) / src_fps + 1e-4]
        found = blade_markers([times[i] for i in inside], [track[i] for i in inside], share)
        out.update({name + str(n): value for name, value in found.items()})
    return out


def grip_report(profile, grip, keyframes, times, samples, rest):
    """How well the emitted keys hold the blade as the source does (degrees, worst sample)."""
    track = blade_track(profile, grip, keyframes, times)
    bone = grip["bone"]
    src = [source_blade(grip, rest[bone][0], s[0]) for s in samples[bone]]
    speeds = tip_speeds(times, track)
    return {
        "bladeMaxErrorDeg": round(max(angle_deg(t["blade"], s[0]) for t, s in zip(track, src)), 2),
        "edgeMaxErrorDeg": round(max(angle_deg(t["edge"], s[1]) for t, s in zip(track, src)), 2),
        "wristBendMaxDeg": round(max(t["wrist"] for t in track), 1),
        "tipSpeedMaxStudsPerSecond": round(max(speeds), 1),
    }


def ground_report(profile, keyframes, times):
    rig = profile["r15Rig"]
    parents = {p: s["parent"] for p, s in profile["parts"].items()}
    parents["HumanoidRootPart"] = ""
    ground = -rig["HipHeight"]  # HumanoidRootPart at the origin, hip joint level with it
    rest_fk = am.r15_forward(rig, parents, {})
    rest_low = max(am.foot_sole_height(rig, rest_fk, f)[0] for f in ("LeftFoot", "RightFoot"))
    stats = {}
    for foot in ("LeftFoot", "RightFoot"):
        lows, xz = [], []
        for loc in reconstruct(keyframes, list(profile["parts"]), times):
            fk = am.r15_forward(rig, parents, loc)
            low, c = am.foot_sole_height(rig, fk, foot)
            lows.append(low - ground)
            xz.append(c)
        stats[foot] = {
            "soleMinAboveGround": round(min(lows), 3),
            "soleMaxAboveGround": round(max(lows), 3),
            "centreDriftXZ": round(max(am.norm((c[0] - xz[0][0], 0.0, c[1] - xz[0][1])) for c in xz), 3),
        }
    stats["restSoleAboveGround"] = round(rest_low - ground, 4)
    return stats


SOLE_FLOOR = -0.05  # studs: no sole may sink deeper than this below the ground


def clamp_root_height(profile, keyframes, times):
    """Raise the pelvis (every LowerTorso key by the same amount) so that no sole is below SOLE_FLOOR. Returns the raise
    in studs (0 when nothing had to change). Never lowers the clip."""
    stats = ground_report(profile, keyframes, times)
    low = min(stats["LeftFoot"]["soleMinAboveGround"], stats["RightFoot"]["soleMinAboveGround"])
    if low >= SOLE_FLOOR:
        return 0.0
    dy = SOLE_FLOOR - low
    for key in keyframes:
        pose = key["poses"].get("LowerTorso")
        if pose is not None:
            pose["y"] = pose.get("y", 0.0) + dy
    return round(dy, 4)


# ---------------------------------------------------------------- suggestions
def suggest_impact(profile, times, samples):
    """Frame (source-time) of the sharpest hand deceleration: the usual impact candidate."""
    best = None
    for bone in profile["impactBones"]:
        pts = [s[1] for s in samples[bone]]
        speeds = [am.norm(tuple(pts[i + 1][k] - pts[i][k] for k in range(3))) / (times[i + 1] - times[i]) for i in range(len(pts) - 1)]
        for i in range(1, len(speeds)):
            drop = speeds[i - 1] - speeds[i]
            if best is None or drop > best[0]:
                best = (drop, bone, times[i])
    return {"bone": best[1], "timeSeconds": round(best[2], 3), "speedDrop": round(best[0], 3)}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    suggest = "--suggest" in argv
    only = argv[argv.index("--only") + 1] if "--only" in argv else None
    repo = ROOT
    jobs = load_json(os.path.join(repo, "assets", "animations", "jobs.json"))
    wanted = only.split(",") if only else None  # --only a,b,c: these jobs; their manifest entries are merged by id
    selected = [j for j in jobs["clips"] if not wanted or j["id"] in wanted]
    if wanted and sorted(j["id"] for j in selected) != sorted(set(wanted)):
        raise SystemExit("--only names an unknown job id")
    for job in selected:
        try:
            validate_job(job, jobs.get("loopTolerance"))
        except ValueError as err:
            raise SystemExit(str(err))
    records = check_sources(jobs, selected)
    pending = []  # (path, text): written only after every job passed
    fps = jobs["frameRate"]
    tol = jobs["tolerance"]
    manifest_entries = []
    suggestions = {}
    for job in selected:
        rec = records[job["source"]]
        profile = load_json(os.path.join(HERE, "profiles", job["profile"]))
        bpy, arm = blender_import(source_path(rec, job))
        grip = job_grip(profile, job)
        bones = sorted({s["bone"] for s in profile["parts"].values()} | {profile["rootBone"], *profile["impactBones"]}
                       | ({grip["bone"]} if grip else set()))
        frame_range = job.get("frameRange")
        full_range = tuple(bpy.data.actions[job["clip"]].frame_range)
        duration, times, samples, rest, src_fps, (lo, hi) = sample_source(
            bpy, arm, job["clip"], fps, bones, tuple(frame_range) if frame_range else None
        )
        recovery = job.get("recovery")
        join = None
        main_duration = duration
        if recovery:
            more_duration, more_times, more_samples, _r, _f, _rng = sample_source(
                bpy, arm, recovery["clip"], fps, bones, tuple(recovery["frameRange"])
            )
            gap = RELEASE_FRAMES / fps if job.get("release") else 0.0
            tolerance = dict(jobs["loopTolerance"], degrees=RELEASE_JOIN_DEGREES, studs=math.inf) if gap else jobs["loopTolerance"]
            join = check_join(job["id"], samples, more_samples, tolerance, retarget(profile, times, samples, rest, tol)[1])
            times, samples = join_samples(times, samples, more_times, more_samples, gap)
            duration += gap + more_duration
        if suggest:
            suggestions[job["id"]] = suggest_impact(profile, times, samples)
            suggestions[job["id"]]["sourceFps"] = src_fps
            suggestions[job["id"]]["frameRange"] = [lo, hi]
            if grip:
                series, _scale = retarget(profile, times, samples, rest, tol, grip)
                keys, _report = build_keys(times, series, tol, {"End": duration}, fps)
                track = blade_track(profile, grip, keys, times)
                marks = job_blade_markers(job, src_fps, times, track)
                suggestions[job["id"]]["bladeMarkerSeconds"] = {k: round(v, 4) for k, v in marks.items()}
                suggestions[job["id"]]["bladeMarkerFrames"] = {k: round(lo + v * src_fps, 3) for k, v in marks.items()}
                suggestions[job["id"]]["bladeTipSpeed"] = [round(v, 1) for v in tip_speeds(times, track)]
            for bone in profile["impactBones"]:
                pts = [s[1] for s in samples[bone]]
                suggestions[job["id"]]["speed_" + bone] = [
                    [round(lo + times[i] * src_fps, 1), round(am.norm(tuple(pts[i + 1][k] - pts[i][k] for k in range(3))) / (times[i + 1] - times[i]), 2)]
                    for i in range(0, len(times) - 1, 2)
                ]
            continue
        series, scale = retarget(profile, times, samples, rest, tol, grip)
        travel = root_travel(profile, samples)
        marker_times = {}
        for name, frame in job["markers"].items():
            t = (frame - lo) / src_fps
            if recovery and name == "End":  # End is the end of the main range plus the recovery
                t += duration - main_duration
            if t < -1e-6 or t > duration + 1e-6:
                raise SystemExit("marker %s of %s lies outside the frame range" % (name, job["id"]))
            marker_times[name] = round(min(times, key=lambda x: abs(x - t)), 4)
        if "End" not in marker_times:
            raise SystemExit("job %s has no End marker" % job["id"])
        keyframes, key_report = build_keys(times, series, tol, marker_times, fps)
        raised = clamp_root_height(profile, keyframes, times)
        seam, seam_studs = loop_seam(keyframes, profile["parts"])
        if job["loop"]:
            check_loop_seam(job["id"], keyframes, profile["parts"], jobs["loopTolerance"])
        speed_info = None
        if job.get("rmFile"):
            rm_path = source_path(rec, job, "rmFile")
            bpy, rm_arm = blender_import(rm_path)
            rm_full = tuple(bpy.data.actions[job["clip"]].frame_range)
            rm_duration, _t, rm_samples, _r, rm_fps, _rng = sample_source(
                bpy, rm_arm, job["clip"], fps, [profile["rootBone"]], tuple(frame_range)
            )
            if abs(rm_duration - duration) > 1e-6 or abs(rm_fps - src_fps) > 1e-6 or any(
                abs(a - b) > 1e-6 for a, b in zip(rm_full, full_range)
            ):
                raise SystemExit(
                    "%s: root-motion twin differs from the in-place clip (duration %.5f vs %.5f, range %s vs %s) - nothing written"
                    % (job["id"], rm_duration, duration, rm_full, full_range)
                )
            roots = [s[1] for s in rm_samples[profile["rootBone"]]]
            rm_travel, speed = loop_speed(roots[0], roots[-1], scale, duration)
            speed_info = {"rmFile": job["rmFile"], "rmRootTravelMetres": round(rm_travel, 4),
                          "speedStudsPerSecond": round(speed, 3)}
        ground = ground_report(profile, keyframes, times)
        root_motion = "none" if travel < 0.02 else "stripped"
        clip = {
            "id": job["id"], "moduleName": job["module"], "description": job["description"],
            "source": "%s clip %s (%s)" % (rec["sourceName"], " + ".join([job["clip"]] + ([recovery["clip"]] if recovery else [])), job["file"].split("/")[-1]),
            "frameRate": fps, "duration": round(duration, 4), "loop": job["loop"],
            "rootMotion": root_motion, "priority": job["priority"], "markers": marker_times, "keyframes": keyframes,
        }
        text = emit_luau.emit(clip)
        out_path = os.path.join(repo, jobs["outDir"], job["module"] + ".luau")
        pending.append((out_path, text))
        entry = {
            "id": job["id"], "displayName": job["displayName"], "category": job["category"],
            "weaponType": job["weaponType"], "source": job["source"], "sourceUrl": rec["sourceUrl"], "author": rec["author"],
            "license": "CC0-1.0", "redistributable": rec["redistributable"], "sourceVersion": rec["sourceVersion"],
            "sourceSha256": rec["sha256"], "sourceClip": job["clip"], "sourceFile": job["file"],
            "sourceFrameRange": [lo, hi], "sourceFrames": {k: v for k, v in job["markers"].items()},
            "sourceNote": job.get("sourceNote"), "skeletonProfile": profile["id"], "duration": clip["duration"],
            "frameRate": fps, "loop": job["loop"], "rootMotion": root_motion, "priority": job["priority"],
            "markers": marker_times, "characterTypes": job["characterTypes"], "robloxAssetId": None,
            "validation": {
                "toleranceDegrees": tol["degrees"], "toleranceStuds": tol["studs"],
                "keyframes": len(keyframes), "moduleChars": len(text), "rootTravelMetres": round(travel, 4),
                "positionScale": round(scale, 3), "loopSeamDegrees": round(seam, 2), "rootRaisedStuds": raised,
                "parts": key_report, "feet": ground,
                "status": "converted; preview reviewed separately (see docs/ANIMATION-PIPELINE.md)",
            },
            "module": "src/shared/Eldoria/AnimationClips/%s.luau" % job["module"],
        }
        if job["loop"]:
            entry["validation"]["loopSeamStuds"] = round(seam_studs, 4)
            entry["validation"]["loopToleranceDegrees"] = jobs["loopTolerance"]["degrees"]
            entry["validation"]["loopToleranceStuds"] = jobs["loopTolerance"]["studs"]
        if grip:
            entry["grip"] = job["grip"]
            entry["validation"]["grip"] = dict(correctionDeg=grip["correctionDeg"],
                                               **grip_report(profile, grip, keyframes, times, samples, rest))
            for key in ("trailOnShare", "strikes"):
                if key in job:
                    entry[key] = job[key]
        if job.get("strikingHand"):
            entry["strikingHand"] = job["strikingHand"]
        if job.get("release"):
            entry["release"] = True
        if recovery:
            entry["recovery"] = recovery
            entry["validation"]["recoveryJoinDegrees"] = round(join[0], 3)
            entry["validation"]["recoveryJoinStuds"] = round(join[1], 4)
        if speed_info:
            entry.update(speed_info)
        manifest_entries.append(entry)
        print("converted", job["id"], len(text), "chars", len(keyframes), "keyframes", "raised", raised,
              "seam %.3f deg %.4f studs" % (seam, seam_studs), "speed", speed_info and speed_info["speedStudsPerSecond"])
    if suggest:
        print("SUGGEST", json.dumps(suggestions))
        return
    for out_path, text in pending:
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "w", encoding="utf8", newline="\n") as fh:
            fh.write(text)
        print("wrote", out_path)
    manifest_path = os.path.join(repo, "assets", "animations", "manifest.json")
    merged_sources = {}
    if only:  # keep every other entry as committed, replace or append the converted ones (order of jobs.json)
        old = load_json(manifest_path)
        by_id = {e["id"]: e for e in old["clips"]}
        by_id.update({e["id"]: e for e in manifest_entries})
        manifest_entries = [by_id[j["id"]] for j in jobs["clips"] if j["id"] in by_id]
        merged_sources = old["sources"]
    manifest = {
        "schema": 2,
        "sources": {
            **merged_sources, **{
            key: {"name": rec["sourceName"], "url": rec["sourceUrl"], "author": rec["author"], "license": "CC0-1.0",
                  "sourceVersion": rec["sourceVersion"], "sha256": rec["sha256"], "sizeBytes": rec["sizeBytes"],
                  "licenceFileInArchive": rec["licenceFile"], "notice": rec["noticeAnchor"]}
            for key, rec in sorted(records.items())
            },
        },
        "clips": manifest_entries,
    }
    with open(manifest_path, "w", encoding="utf8", newline="\n") as fh:
        json.dump(manifest, fh, indent=2)
        fh.write("\n")


if __name__ == "__main__":
    main()
