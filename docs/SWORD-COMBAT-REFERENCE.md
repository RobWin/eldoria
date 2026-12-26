# Sword combat reference and review protocol

[Eldoria #440](https://github.com/RobWin/eldoria/issues/440) owns the scope and acceptance criteria. The references are gameplay video, not animation assets and not authoritative evidence of either game's hitboxes.

## Reference log

| Source | Candidate interval | What to label | Status |
| --- | --- | --- | --- |
| [Katana fight](https://www.youtube.com/watch?v=gea56B6c-J4) | Unknown | Readable light start, heavy wind-up, reaction | Link only |
| [Parry guide](https://www.youtube.com/watch?v=RxNyxQyYiRw) | Unknown | Tap defense, hold defense, attacker versus defender reaction | Link only |
| [Combo short](https://www.youtube.com/watch?v=1SxiPFCi-r8) | Unknown | Stage boundaries, repeated poses, cancel/edit cuts | Link only |
| [Controller highlights](https://www.youtube.com/watch?v=EGHrtLxakGA) | 00:00–02:40 and 04:43–05:40, chapter metadata only | Katana silhouettes in a wider camera view; exclude camera cuts | No frame observations |

The [official game page](https://www.roblox.com/games/94217045453265/Dueling-Grounds) identifies distinct light/heavy attacks, tap parry/held block, dodge and enemy lock. It does not publish phase lengths, cooldowns, damage, input buffering, or how the server decides a hit. No authorized frame-accurate local copy was available. No reference contact sheets, motion measurements, or pose-estimation scores are claimed.

## Capture and label

1. Use a user-provided or otherwise authorized **local** screen recording. Keep third-party frames and measurements outside the Git checkout. Mute audio in any derivative preview. Cut at camera edits, target switches or obscured contacts; annotate one actor and one action per interval.
2. First label anticipation, the active movement, the visible impact cue (if any), follow-through and recovery. Do not equate damage, VFX or a reaction on screen with the start of the active animation. A whiff can have no impact label. Record the last frame the action is unmistakably over. Consecutive animation starts and buffered inputs are separate events; record only the visible evidence.
3. Run the sheet tool twice if necessary: first get frame indices, then mark the hilt and tip on visible frames and regenerate into a new output directory. Coordinates are normalized to the displayed frame (top-left origin), not the game world. Exclude camera moves or transform to a stable screen-space anchor for a comparable segment; even then perspective and foreshortening remain. Position deltas and velocity between adjacent labeled frames are in normalized screen units and units per second, never in studs. Record one-frame boundary uncertainty and wider ranges for occlusion. Do not derive Eldoria marker timing by tracing or recreating a reference motion.

Use FFmpeg/ffprobe with OpenCV in an isolated Python environment. Tested tool versions are FFmpeg 7.1.6 and OpenCV 4.12.0.88; numpy 2.2.6. This is optional research tooling, not a game dependency.

```sh
python3 -m venv /tmp/eldoria-reference
/tmp/eldoria-reference/bin/pip install opencv-python-headless==4.12.0.88 numpy==2.2.6
/tmp/eldoria-reference/bin/python tools/anim/reference_sheets.py /path/to/authorized.mp4 /path/to/action.json /tmp/eldoria-private-sheet
```

Example manifest (synthetic labels, not observed timings):

```json
{
  "source": "Synthetic QA clip",
  "action": "Example review interval",
  "start": 0.1,
  "end": 1.6,
  "count": 12,
  "phases": [
    {"name": "anticipation", "at": 0.1},
    {"name": "active", "at": 0.4},
    {"name": "impact", "at": 0.6},
    {"name": "follow-through", "at": 0.8},
    {"name": "recovery", "at": 1.2}
  ]
}
```

An optional `blade` object keys source-frame indices (from `frames.json`) to `{"hilt": [0.4, 0.6], "tip": [0.7, 0.4]}`. Unknown points are omitted, not interpolated. The tool records presentation timestamps relative to the first presented frame, uses FFmpeg to select decoded frames, and uses OpenCV to annotate them; it does not automatically infer actions, markers, or a blade path.

## Pose estimation: small hold-out before adopting

Start with MediaPipe Pose Landmarker as an experiment, not a production dependency. Its [model documentation](https://ai.google.dev/edge/mediapipe/solutions/vision/pose_landmarker) describes body landmarks, not a Roblox rig or a sword detector. Block proportions, gloves, forearm occlusion, abrupt cuts, another avatar overlapping the crop, and motion blur are hypotheses for errors, not measured outcomes.

Manually label shoulders, elbows, wrists, hips, knees, ankles and occlusion on a stratified holdout spanning races, silhouettes, attack/defense, front/side and obstructed views. Keep hilt and tip labels separate. Compare median and p90 visible-joint error normalized by character height, missed-joint rate, left/right swaps and per-action phase disagreement with a human reviewer. Report per-view and per-rig results, not just averages. Use manual labels if failures hide critical poses; never let the estimator author animation curves or combat rules.

### Pilot on the original Human R15-style proof (not reference footage)

MediaPipe 0.10.32, Pose Landmarker Lite (model SHA-256 `59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a`), IMAGE mode with defaults. Used one static three-quarter camera on the Blender original from `author_sword_proof.py`; frames 1, 4, 7, 10, 11, 15, 19, 24, 29 and 33. Projected the Blender rig's 12 named shoulder/elbow/wrist/hip/knee/ankle pivots into the same image, using the projected body bounds (excluding the sword) for normalization. Compared same-side keypoints at visibility ≥0.5.

- Detections: **10/10 frames**; **119/120** joint outputs met the visibility cutoff.
- Euclidean screen-space offset as a percentage of rendered body height: **16.4% median**, **50.1% p90**.
- Verdict: detection is not tracking accuracy. Keep automated points out of timing and trajectory measurements. This small, non-independent sample has one rig and one view; rig pivots are not identical to anatomical ground truth, so the numbers describe agreement, not isolated model accuracy. The genuine gameplay holdout and manual blade evaluation remain unrun.

## What to borrow at the design level

Use contrast: a compact light start, a deliberately legible heavy start, and different recoil silhouettes for blocks, parries and an unguarded hit. An authored blend should let the sword return to a readable idle without making the next stage look like a restart. Support slower, more deliberate extraction combat independently of this PvP reference. Time each original clip against Eldoria's server rule window with a fake clock and record actual playback separately in Studio.
