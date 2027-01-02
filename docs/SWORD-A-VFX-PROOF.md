# Sword A trail pilot (#630)

## Scope and timing

The pilot uses the same native `proof.ual2SwordRegularA` sequence and
registered IronSword mesh 140629651417842 on the four Robelior R15
bodies. The story is a quiet wind-up, a steel sweep during the active
window, server-confirmed impact or block feedback, and a short decay.
Keep the existing marker and feedback systems. The animation `Hit`
marker is a trail fallback. It does not create a hit effect. The normal
game paths for confirmed hit, blocked, guard break and miss stay in
`EldoriaHitFeedback` and `HitFeedback`. No sound assets changed.

Only the registered IronSword mesh uses the blade-specific attachment
span. Its baseline uses the outer 1.0 stud. The revised span is 3.250
studs from the blade root just ahead of the guard to the tip, with the
old 0.12 s decay and muted steel colour. After reviewing the first
recording, the one effect change was raising initial opacity from
0.50 to 0.66. The existing cancellation path disables and clears
the trail. Finish and TrailOff allow the short decay.

## Native evidence

The verified local `gegner-test_AutoRecovery_0.rbxl` was unpublished
(place and universe IDs zero). All test additions were made in Play
and discarded on stop. Front row in the recordings, left to right:
Orc, Dwarf, Elf and Human. The four used the same sequence, IronSword,
camera and 1× playback. Background figures are pre-existing test
staging. The two final native captures had no capture warnings.

| Sample | Baseline and candidate |
| --- | --- |
| Reported playhead skew across the four tracks | 0 s |
| Marker counts on every track | one each of TrailOn, Hit, TrailOff and End |
| Observed marker times | 0.200, 0.267, 0.300 and 1.400 s |
| Blade collision-box samples | 0 on all four at 84 samples per take |
| Hilt proxy | overlapping on all four. Inspect as a separate region |
| Dwarf right foot | 0.261 studs of support-window drift and −0.012 studs minimum relative to the test floor |

The test-recording matrices exercise native animation and a Roblox
Trail. The recovery file has no scripts in ServerScriptService, so
native combat outcomes, existing audio cue timing, 20 repetitions
through the normal game controls, independent review and the final
quality/mobile comparison remain open. At the group camera distance
the trail is subtle. A closer gameplay view is still needed to judge
readability and armour. The automated presentation checks exercise
the existing marker and outcome code. This is not a gameplay sign-off.

The project skill documents the method with the [free Story Method](https://flare.klerbuilds.com/guides/story-method/)
and the [blade-tracking workflow](https://youtu.be/yKWhr8zvkQg?t=77) as
references. The pilot uses Roblox Trail with the registered mesh and no
external VFX texture, mesh or paid tool.

## Native KayKit weapon playback

The local Studio playtest used KayKit Character Animations 1.1 (CC0).
The four Robelior R15 bodies each played the same sequence for a given
weapon at 1x speed. The fixtures used the registered item geometry.
Foreground order in the recordings is Orc, Dwarf, Elf, Human.

| Item | Clip samples per rig | End per rig | Max playhead skew | Capture |
| --- | ---: | ---: | ---: | --- |
| AxeOrcWar | 97 | 1 | 0 | wob-14680000030 |
| AxeHumanHatchet | 64 | 1 | 0 | wob-14680000031 |
| DaggerHumanHunting | 96 | 1 | 0 | wob-14680000032 |
| SpearHuman | 96 | 1 | 0 | wob-14680000033 |

The AxeOrcWar off-hand missed its intended contact tolerance for all
97 samples on each rig. Peak distance from the 0.80-stud secondary
grip was 2.968, 2.670, 3.077 and 3.490 studs in Human, Elf, Dwarf and
Orc order. Head proximity boxes overlapped character geometry in
29, 28, 5 and 19 samples. Haft boxes overlapped in 35, 41, 55 and
13 samples. These are conservative proximity counts. Geometry and
intended hand contact still require visual review.

The lowest measured foot clearance was -0.235 studs with the battle
axe, -0.057 with the hatchet and -0.171 with both dagger and spear.
Those candidates need pose and foot review before acceptance.
All four runs exercised animation and equip geometry. Production
pickup, melee outcomes, audio and bow input need a disposable copy
with the actual Eldoria client and server scripts. The current
recovery place has no ServerScriptService children.

