# SurvivorCore playtest protocol (#40 T02)

Status: prepared, **not executed**. Nothing below is a result. Record outcomes in the table at the end, then update the #40 plan comment.

## Setup
- Candidate: SurvivorCore v0.10.0 pre-release, pin `a0133473e3ce93fc805c9faf872cb750df1e11f5`, MIT. Source in `.evaluation/SurvivorCore` (gitignored).
- Artifact: `builds/survivorcore-demo.rbxl`, built locally with `rojo build .evaluation/SurvivorCore/demo.project.json --output builds/survivorcore-demo.rbxl`. CI builds the same file (run 50600016874).
- Open it in its **own** Studio window as a disposable place. Do not open it in, or copy anything into, `Eldoria-original.rbxl`. Do not publish. Do not use real player data.
- Demo test stations: `demo/server/InventoryTestStation`, `StatTestStation`, `TradeTestStation`.

## Scenarios (combat focus first)
| # | Scenario | Look for |
| --- | --- | --- |
| 1 | Pick up / spawn a melee weapon and pin it to hotbar slots 1-3 | Does pinning need the SurvivorCore inventory? Is Backpack hidden? |
| 2 | Switch weapons with keys 1-9, click and touch (device emulator) | Switch latency, visual feedback, mobile usability |
| 3 | Swing at a mob: cooldown, range, line of sight, spam clicking | Server rejects too-fast or out-of-range swings; no client-side damage |
| 4 | Equip armor / backpack, observe weight and capacity | Slot rules, capacity change |
| 5 | Die and recover the loot bag; second player tries to take it | Owner tagging only? Exploitable by others? |
| 6 | Trade test station with two clients | Consent, item conservation, failure paths |
| 7 | Rejoin after leaving | Confirm nothing persists (expected: no persistence) |
| 8 | Two to four players in a local server | Replication, hotbar desync, console errors |

Also record: console errors/warnings, rebinding of Backpack, instance identity of items (type id vs. unique), and any character selection (expected: none).

## Results (fill in)
| # | Result (pass / fail / n.a.) | Evidence (console excerpt, screenshot path) | Notes |
| --- | --- | --- | --- |
| 1 | | | |
| 2 | | | |
| 3 | | | |
| 4 | | | |
| 5 | | | |
| 6 | | | |
| 7 | | | |
| 8 | | | |
