# Human R15 sword retarget proof (#440)

**Offline review only.** Uses the free UAL2 Standard archive as verified by
`tools/anim/fetch.py`, CC0 1.0 inside the archive; see [third-party notices](../THIRD-PARTY-NOTICES.md#quaternius-universal-animation-library-2-standard).
The source is `Unreal-Godot/UAL2_Standard.glb`, action `Sword_Regular_A`.
It is the full 0.433-second attack, without appending or substituting `Sword_Regular_A_Rec`.
The two clips do not have interchangeable timing and this clip is not a loop.

```sh
python3 -I tools/anim/fetch.py quaternius-ual2
mise exec -- blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/ual2_sword_proof.py -- builds/ual2-sword --render
ffmpeg -framerate 30 -i builds/ual2-sword/three-quarter/%04d.png \
  -framerate 30 -i builds/ual2-sword/side/%04d.png \
  -filter_complex hstack -an -c:v libx264 -pix_fmt yuv420p \
  builds/ual2-sword/ual2-sword-a-preview.mp4
```

The existing Blender sampler, UAL2→R15 profile, decimation, forward kinematics,
sole report, and Luau emitter produce a `PoseSample`-format candidate in
`builds/`. The standalone Blender file bakes the 15 measured R15 part world
transforms onto Eldoria's existing Human prototype meshes and includes a diagnostic
sword socket. Those meshes are not a pre-existing Blender armature. Use the
joint-local Luau or JSON for engine evaluation, not the Blender part animation as
an FBX claim. The preview is silent and played at half speed.

The generator refuses a wrong archive, action duration, nonfinite keys, static
retarget, excessive decimation error or floor regression. The report distinguishes
whole-clip foot travel from movement between consecutive samples whose soles are
within 0.05 studs of the floor. Neither proves visible foot sliding by itself:
inspect the near-floor intervals and the two camera views. The hard project sole
floor is -0.05 studs; it is not a planted-foot solve.

## Disposable Studio review, not run

Use the existing Rojo code snapshot with a throwaway R15 dummy and a fresh
ModuleScript containing `UAL2SwordRegularAProof.luau`. Do not modify the live
place. The melee pose builder can generate a local `KeyframeSequence` from the
candidate after adapting its marker mapping: this diagnostic file has only
`End`, not the live builder's `TrailOn/Hit/TrailOff/End` contract. Test through
`KeyframeSequenceProvider:RegisterKeyframeSequence` and the dummy Animator
with a temporary local ID only; do not write an asset ID into the registry.
Measure grip/forearm/torso fit, planted-foot motion and the exit to the stock
hold at gameplay speed before proposing an opt-in playback test. Keep any
eventual hit/send or combo timing with existing authority. No native Roblox
import, upload, publication or registry change is part of this proof.

## Observed offline result

Blender 5.2.5 imported the CC0 archive and two independent runs emitted
byte-identical Luau. The retarget's right sole comes within 0.05 studs of the
ground from 0.217–0.433 s; its centre travels 0.482 studs horizontally over that
continuous interval. The left sole never enters that band. This is a candidate
for contact refinement, not a judgment that every step is unintended. The
right-hand world-orientation delta reaches 48.43 degrees across one 60 Hz
interval. Two rendered views show shoulder seams on the Human part assembly
even in the initial pose. Grip and shoulder fit were not measured in native
Studio. These are reasons to keep the candidate out of gameplay until reviewed
on the real rig.
