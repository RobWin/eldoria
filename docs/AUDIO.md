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
| `src/client/SoundBackend.luau` | The engine part: creates and frees audio instances |
| `src/client/SoundHub.luau` | `SoundHub.play("cue", position?)` for other client scripts; silent until audio runs |
| `src/client/EldoriaAudio.client.luau` | Composition root, observes published state |

## Cues

| Cue | Trigger |
|---|---|
| `hitEnemy`, `hitSelf` | observed health drop (`EldoriaHitFeedback`) |
| `swing` | melee request sent (`EldoriaCombat`) |
| `bowRelease` | shot sent (`EldoriaBow`) |
| `enemyAttack` | enemy `AttackStamp` changes (wind-up start), heard from its direction |
| `chestOpen` | the lid of a loot chest tilts |
| `extractStart`, `extractCancel`, `extractSuccess` | run attributes |
| `ambienceDay`, `ambienceNight`, `ambienceRain` | clock 6 to 19, weather |
| `musicHub`, `musicRealm`, `musicCombat` | place; an enemy attack within 60 studs holds fight music for 12 s |

## Adding a sound

1. Check the licence. Accepted ones are listed in `assets/catalog/roblox-audio-asset-ids.md`; never non-commercial.
2. Creator Store: copy the id. Own file: the owner uploads it and grants the experience access to it.
3. Add the catalog row, then `"rbxassetid://<id>"` to the `ids` of the cue. Up to 6 variants per cue.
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
OpenAI-compatible endpoint (`/v1/audio/speech`). Checked on paper only (2026-12-23), nobody has listened yet:

- Its documented speech engines are Kokoro and Piper. Both pick from fixed voices; neither builds one from a description.
- English: Kokoro offers several male and female British and American voices, enough for the three test characters.
- German: Kokoro has none. Piper has a few, mostly low quality tiers; `thorsten` (CC0 dataset) is the only one with a high tier.
- So Speaches covers English test lines without a new install. Distinct German characters still need step 2.
- Check the model card licence of every Piper voice before a line ships.

## Known gaps

- Nothing ran in Studio: wiring, volume, distance curve and crossfades are unheard.
- The lid observer relies on `GetPropertyChangedSignal("CFrame")` firing for a replicated change of an anchored part.
- No cue for item pickup, footsteps, interface clicks, enemy death or an enemy noticing the player; no volume settings.
- Only the attacker hears a swing or bow shot; other players' weapons are silent.
