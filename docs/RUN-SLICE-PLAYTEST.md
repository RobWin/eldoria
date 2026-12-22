# Playtest plan: gated extraction-run test slice

Status: **prepared, NOT yet run.** Nothing in this document is evidence. It tells a human (or an agent with a Studio instance) how to produce evidence for the slice described in [EXPEDITION-DESIGN.md](EXPEDITION-DESIGN.md) section 5a (interim, non-durable, test place only). It does not close #1 or #3.

## Rules

- Scratch place only. Never the persisted `Eldoria`, `Zentrum`, `Reich-*` places, never a production universe, never publish. No player data.
- The shipped flag stays `ENABLED = false` in git. The setup tool turns it on in the scratch copy only.
- Watch the Rojo trap in [TEST-STRATEGY.md](TEST-STRATEGY.md): before measuring, compare the script sources in the scratch place with the commit under test. Another session's `rojo serve` can overwrite scripts with older code.

## Preparation

1. Copy the baseline: `copy Eldoria-original.rbxl builds\run-slice-scratch.rbxl` (never open or edit the original file; `builds/` is git-ignored). A place opened from a file has `PlaceId 0`, which the setup tool requires.
2. In the worktree of the commit under test run `rojo serve default.project.json`, open `builds\run-slice-scratch.rbxl` in Studio and connect the Rojo plugin. Rojo manages code only; the world and the Studio-authored remotes come from the baseline copy.
3. Compare `ReplicatedStorage.Eldoria.ExpeditionConfig`, `ServerScriptService` `RunController`, `ExpeditionWorld`, `ExpeditionStash` and the client `EldoriaExpedition` with the commit (sizes and a few lines).
4. In the Studio command bar, in Edit mode, run `tools/studio/run-slice-setup.luau`. It sets the flag on (scratch copy only) and creates `ExpeditionStart` (blue) and `ExpeditionExtract` (green) near the spawn.

## Checks, one client (Play)

Record screenshots and the exact output lines. Mark each as PASS, FAIL or NOT RUN.

| # | Step | Expected |
|---|------|----------|
| 1 | Join. Output shows no error from `ExpeditionWorld`, `RunController` or `EldoriaExpedition`. | No warning like "staying off" |
| 2 | Walk to the blue part, use "Start run" while holding Wood/Herb/HealingSalve. | Refused: "Drop everything except your starter kit", no run |
| 3 | Drop or use the extras, start again. | "Run started"; HUD shows run time and "test stash, not saved" |
| 4 | Collect loot (chest or pickup). Start the extract prompt away from the green part. | "Move into the extraction zone" |
| 5 | Stand in the green zone, extract; leave the zone after 2 s. | "Extraction cancelled: you left the zone", loot unchanged |
| 6 | Extract again and stay 5 s. | "Extracted to the TEST stash", loot gone from the grid, starter tools still there, HUD gone |
| 7 | Start a second run, collect loot, die. | Ground bag as today, "Your run has ended", no second drop or stash entry |
| 8 | Start a run, press the prompt twice quickly. | Second press refused (cooldown or channelling), one extraction at most |
| 9 | Start a run and wait or fast-forward 60 minutes (temporarily lower `RUN_TIMEOUT_SECONDS` in the scratch copy only). | Character dies, same ground-bag path, run ends |
| 10 | Leave the game during a channel (Studio Stop). | No error; nothing persisted (saves are OFF) |

## Checks, two clients (Local Server, 2 players)

Needed for any claim about concurrency; a single client cannot close #3.

| # | Step | Expected |
|---|------|----------|
| 11 | Both players start runs at the same time. | Two independent runs, two run ids |
| 12 | Both extract in the zone at once. | Each stash holds only that player's loot; no item appears twice |
| 13 | Player A dies while B extracts. | A's death does not affect B |
| 14 | A disconnects during the channel. | B unaffected; A's run and stash entry are gone |

## What a result may and may not claim

- A pass means: the listed behaviour was observed once in this scratch place at this commit.
- It does not mean: durable, saved, exactly-once across servers or restarts, crash recovery (#12), or anything about the live game.
- Item loss paths that are known limits: worn equipment is not extracted, the stash has no withdrawal and is lost on leave, a fresh player must drop the join-default items before a start.

## Record

Commit under test, date, Studio build, which table rows were run, screenshots, output excerpts, deviations. Update the implementation-plan comments of #1 and #3 only with what was actually observed.
