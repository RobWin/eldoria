# Audio

Maps to FR-032 (readable combat feedback) and FR-002, building block BB-074, ADR-0006, ADR-0012; helps steps A5, A6
and A8 of issue #184. Client presentation only: no remote, no server state, no gameplay decision.

## Reuse decision

Native Roblox audio objects (`AudioPlayer`, `Wire`, `AudioEmitter`, `AudioListener`, `AudioDeviceOutput`), which
[Roblox recommends over `Sound`](https://create.roblox.com/docs/audio/objects). Content validation uses the existing
`DefinitionRegistry`. No new dependency.

## Parts

| File | Task |
|---|---|
| `src/shared/Eldoria/SoundDefs.luau` | Cues: bus, volume, pitch spread, rate and voice limits, range, asset ids |
| `src/shared/Eldoria/SoundDirector.luau` | Pure rules: which music, ambience and run cue fits, variant choice |
| `src/client/SoundPlayer.luau` | Limits, variants, loop crossfades; engine part injected |
| `src/client/SoundBackend.luau` | The engine part: creates, reuses and frees audio instances |
| `src/client/SoundHub.luau` | `SoundHub.play("cue", position?, range?)` for other client scripts; silent until audio runs |
| `src/client/EldoriaAudio.client.luau` | Composition root, observes published state |

## Cues

| Cue | Trigger |
|---|---|
| `hitEnemy`, `hitSelf` | observed health drop (`EldoriaHitFeedback`); `hitEnemy` also for an own hit on a player, and for an own arrow or spear at its arrival |
| `<voice>Hurt` | every hit on an enemy or on another player that `EldoriaHitFeedback` shows, with `hitEnemy`; see [Cries and grunts](#cries-and-grunts) |
| `shieldBlock`, `swordBlock`, `shieldBreak` | a hit blocked with a shield, blocked with a sword, or a guard break of any player (`EldoriaHitFeedback`), for attacker and victim alike. Both block cues have volume 1.4, at least 1.5 times `enemyAttack`; 1.7 clipped in Studio |
| `weaponClash` | own melee hit, not blocked, on an armed enemy within 0.8 s of its attack start, there is no parry, this is sound only |
| `swing` | melee request sent (`EldoriaCombat`) |
| `bowRelease`, `arrowHit` | shot sent (`EldoriaBow`), with an empty quiver or in the local cooldown only when the server answers `fired`; end of the arrow path in `CombatResult` when the visible arrow arrives (`ShotLead`), not for a blocked or dodged one; for a thrown spear the end of its shown flight (`EldoriaSpearThrow`), not for a blocked one, heard like every `arrowHit` (silent beyond 120 studs, for the thrower beyond 450, 0.1 s gap, 4 voices), so not by everyone who sees the flight |
| `enemyAttack` | enemy `AttackStamp` changes (wind-up start), heard from its direction |
| `<voice>Attack`, `<voice>Death`, `<voice>Idle` | the same moment, the `Dead` attribute, and every 5 to 12 s one living enemy within 70 studs |
| `chestOpen` | the lid of a loot chest tilts |
| `extractStart`, `extractCancel`, `extractSuccess` | run attributes |
| `heroJump`, `heroRoll`, `heroBump`, `heroHurt`, `heroTaunt` | own character, see below |
| `ambienceDay` (hub), `ambienceForest`, `ambienceNight`, `ambienceRain`, `ambienceStorm` | place, clock 6 to 19, weather |
| `windLight`, `windStrong` | light only in rain, strong in a storm; none in Clear, Cloudy and Fog (the leaf rustle sounded like rain). While the sunny sample mood (`EldoriaSampleMood`) is active the client treats Rain and Storm as dry (`SoundDirector.perceivedWeather`): no rain or storm loop, no thunder |
| `raven`, `hawk`, `wings`, `owl`, `wolfHowl`, `rustle`, `thunderFar`, `thunderNear` | random spots around the player, `SoundDirector.SPOTS` |
| `musicHub` | hub only |

## Start without delay

A new `AudioPlayer` loads its clip first: in Studio hits sounded 0.15 to 0.45 s late. `SoundBackend` therefore keeps one
`AudioPlayer` per clip of the effects bus, created and preloaded at the start, and uses it again. Voices that overlap get
more players of that clip, which are kept too. Attachment, emitter and wire belong to one use. A reused player starts at 0
with its own volume and speed; the 20 s limit and the `Ended` of an earlier use cannot end it. Nature sounds are kept after
their first use but not preloaded; a loop has a player of its own.

## Range of the own attacks

A cue is silent beyond its `range`. The results of an own attack reach 450 studs instead (`SoundDefs.OWN_RANGE`): `hitEnemy`,
the grunt, block and guard break, `arrowHit`, and `<voice>Death` of an own kill. So an archer hears what his shot did. For a
mob `LastDamagerUserId`, read at the health drop, tells whose hit it was. The fights of others keep the range of the cue.

## A run has no music

Owner decision (2026-12-23): music belongs in the hub; a run lives from nature, weather and enemies. The former realm and
fight music is removed. Hunt: Showdown works in a similar way: its
[sounds come from real sources](https://blog.playstation.com/?p=221483), and animals tell players what happens nearby.
So a sound should not lie: a wolf that can attack growls, and only wolves far away howl.

## Voice of the own character (experiment)

What other games do, and what is used here:

| Practice | Here |
|---|---|
| Valve's [response system](https://developer.valvesoftware.com/wiki/Response_System) has odds of silence, a delay before a line repeats, and plays all variants before one repeats | `chance` and `minGap` per cue; never the same variant twice in a row |
| Darktide picks lines [by context](https://forums.fatsharkgames.com/t/darktide-101-voice-over-recording-rules-dev-blog/97582), such as intense combat and the time since the last line | taunt only after an own kill, and only when the fight is over or calm for 4 s |
| [Suggested pauses](https://pulsegeek.com/articles/dialogue-barks-timing-and-cooldown-best-practices/): 4 to 8 s for combat status, 12 to 20 s for flavour lines | bump 6 s, taunt 25 s; the cry of a hit is feedback, not flavour, and comes every time |

| Cue | When | Chance |
|---|---|---|
| `heroJump` | jump | 50 % |
| `heroRoll` | the server accepted a dodge | always |
| `heroBump` | runs into something, or lands from about 9 studs or more | 80 % |
| `heroHurt` | the server reports a landed hit with damage (`IncomingHit`); silent for a block, a dodge, starvation and a lower maximum health | always |
| `heroTaunt`, `heroTauntEnglish`, `heroTauntGerman` | own kill, 0.7 s later: a spoken line in the player's language, one time in four a laugh | 35 %, at most every 25 s |

Only the player hears the own character. All voices are male, whatever the avatar.

### Cries and grunts

A hit is heard every time (issue #344). `heroHurt` has three voices and a gap of 0.05 s, the grunts eight voices and the same
gap. A voice is free again when its clip has ended, or after 20 s when the clip never loads. The clips last 1 to 2 s
(whole seconds as the Creator Store lists them), so 20 hits in a row all sound: the cry down to 0.4 s between hits, the
grunt down to 0.35 s, the fastest weapon. More attackers at once can exceed that; then a cry is left out.

`SoundDefs.hurtCue` picks the grunt by `EnemyType`:

| Character | Grunt |
|---|---|
| Goblin, Kobold, Wolf, WildBoar, GiantRat, Skeleton, CaveSpider | clips of the idle and death voice of that creature |
| Bandit, every player | `banditHurt`, the human clips of `banditDeath` |
| Slime, Mushroom, StoneCreature, FireImp, YoungWyvern, ForestGuardian | none: no catalogued sound fits |

A killing hit has no grunt when the enemy has a death voice; wolf and rat have none and grunt instead. All grunts have volume
0.9, except `ratHurt` with 1.8: its clips were barely audible in Studio.

### Spoken taunts

The two spoken cues have no ids yet, so the character laughs. `Player.LocaleId` starting with `de` picks German, everything
else English, the same rule as the localization slice (#202). Eight lines per language, faster and darker on the owner's request
(2026-12-23):

| | English | German |
|---|---|---|
| 1 | Is that all you had? | War das schon alles? |
| 2 | Next! | Der Nächste! |
| 3 | Stay down. It suits you. | Bleib liegen. Das steht dir. |
| 4 | My grandmother hits harder. | Meine Großmutter schlägt härter zu. |
| 5 | Well. That was quick. | Na, das ging ja schnell. |
| 6 | You should have run. | Du hättest rennen sollen. |
| 7 | Another one for the crows. | Noch einer für die Krähen. |
| 8 | Pathetic. | Erbärmlich. |

- Both languages: Supertonic 3 (sherpa-onnx release `sherpa-onnx-supertonic-3-tts-int8-2026-05-11`), speaker id 9, speed 1.05
  to 1.3. The owner chose this voice on 2026-12-26. It is deep by itself: no pitch effect, only the loudness is matched.
  Earlier versions (Piper in German, Kokoro in English) were pitched down; the owner rejected the German one as distorted
  and too slow.
- Licence of Supertonic 3: [OpenRAIL-M](https://huggingface.co/Supertone/supertonic-3/blob/main/LICENSE). It claims no rights in
  the output, but asks for a notice that the content is machine generated: add it to the game description before a release.

Next: the owner uploads the files ([limits](https://create.roblox.com/docs/audio/assets): 100 free imports per 30 days, 2,000
with a verified ID), then the ids go into the two cues and the catalog as licence `Own` with model, version and text.

## Adding a sound

1. Check the licence. Accepted ones are listed in `assets/catalog/roblox-audio-asset-ids.md`; never non-commercial.
2. Creator Store: copy the id. Own file: the owner uploads it and grants the experience access to it.
3. Add the catalog row, then `"rbxassetid://<id>"` to the `ids` of the cue. Up to 8 variants per cue.
4. `lune run tests/run.luau` fails when an id has no complete row.

A cue without ids is silent. All cues have a first set from the Creator Store, chosen by description and not yet heard.

## Voices (plan, nothing built)

1. Playtest: no spoken lines.
2. Then three test characters (gate guard, merchant, bandit captain) with Qwen3-TTS VoiceDesign on the owner's PC
   (Apache-2.0, German and English, voices from a text description, no cloned person). Clean up in Audacity,
   export as OGG, the owner uploads. Catalog licence `Own`, with model, version and prompt.
3. Lines become cues with `range`, like any other sound; the text stays available as subtitle.
4. Short combat grunts come from recorded packs rather than speech models.

The owner already runs [Speaches](https://github.com/speaches-ai/speaches), a local speech server with an
OpenAI-compatible endpoint (`/v1/audio/speech`). English test lines exist on that PC (2026-12-23), not judged yet:

- Its documented speech engines are Kokoro and Piper. Both pick from fixed voices; neither builds one from a description.
- English: Kokoro offers several male and female British and American voices, enough for the three test characters.
- German: Kokoro has none. Piper has a few, mostly low quality tiers; `thorsten` (CC0 dataset) is the only one with a high tier.
- So Speaches covers English test lines without a new install. Distinct German characters still need step 2.
- Check the model card licence of every Piper voice before a line ships.

## Known gaps

- An earlier version ran in Studio and gave the findings above. The reused players, the 450 studs and the new volumes have not
  run there; the distance curve and crossfades are not judged.
- The first time voices of one clip overlap, the added player still loads its clip and may start late.
- The lid observer relies on `GetPropertyChangedSignal("CFrame")` firing for a replicated change of an anchored part.
- A storm has thunder but no visible lightning yet.
- The forest animals play in every realm; the dwarf and orc realms need their own set.
- No cue for item pickup, interface clicks, drawing a bow or an enemy noticing the player; no volume settings.
- Slime, mushroom, stone creature, forest guardian, fire imp and wyvern have no voice, also no grunt; none stands in a
  realm camp.
- `shieldBlock` has a single clip, varied only in pitch. Block, cry and grunt reuse clips of other cues; the loudness is
  set by number, not by ear.
- Only the attacker hears a swing or bow shot; other players' weapons are silent.
