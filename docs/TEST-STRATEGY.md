# Test strategy

## Executable baseline (PR #23)
The pinned Rokit toolchain drives CI on PRs and main. [CI run 50600016855](https://github.com/RobWin/eldoria/actions/runs/50600016855) passed format, lint, compilation, portable strict type analysis, real-source catalog tests, both Rojo builds and source inventory. The initial Lune suite has three test cases; this is not full gameplay coverage.

| Layer | Command / facility | Scope and evidence |
| --- | --- | --- |
| Format | `stylua --check src tests scripts` | All source, tests and scripts; failure blocks CI |
| Lint | `selene src tests/shared tests/engine` | Roblox code and shared/engine tests; warnings fixed, not suppressed |
| Compile | `lune run scripts/compile-source.luau` | All Luau in src/tests compiles without executing gameplay |
| Type | `luau-lsp analyze --platform=standard tests/shared` | Strict portable test contract now; expand to pure gameplay modules, then full Studio-aware source baseline in #39 |
| Unit | `lune run tests/run.luau` | Real ItemData loaded with Lune Color3; catalog IDs, item values and recipe references/quantities; nonzero exit on failure/zero tests |
| Melee pose data (unit) | `lune run tests/run.luau` (`tests/shared/MeleePoseDataCases.luau`, 14 cases; `tests/shared/MeleeDriverCases.luau`, 12 cases) | All five R15 swing animations in `MeleePoseData.luau` validate against the real `MeleeAnimations` hitDelay/duration (parts, monotonic times, first keyframe at 0, finite numbers, Linear/CubicV2 easing only, marker keyframes and order, Hit == hitDelay, Hit < TrailOff, End == last keyframe, length < 0.6, neutral first/last pose), negative cases, the linear sampler and the `TrailMarkers` state machine. The procedural driver `MeleePoseDriver` equals the sampler at keyframe times, is neutral at the ends, continuous at 60 fps, NaN-free, has a monotone blend weight and matching markers; `procedural` flags match the pose data; authored id wins; source guards for the client driver, combat contract and server grip/blade weld. The suite totals 203 cases. Static only: the look of the poses and the live procedural swing was observed in one Studio round (docs/MELEE-ANIMATION.md), not iterated visually |
| Race motion data and race jump (unit) | `lune run tests/run.luau` (`tests/shared/RaceMotionCases.luau`, 7 cases; race jump cases in `tests/shared/MovementCases.luau`; source guards in `tests/shared/SurvivorCoreGuardCases.luau`) | Pure `RaceMotion` profiles validate (finite, bounded, all four races, Human neutral, fallback to Human); `RaceData.JumpMult` per race (57.5 / 42.5 / 47.5 / 50 JumpPower at base 50), factor clamp and fallback, and the one-helper/two-attribute-write source guards. Static and Lune only: no Humanoid, no client animation. Studio evidence is limited to a manual jump-height measurement at commit 0ae9524 (docs/RACE-MOTION.md); sprint, Energy and the readback tolerance are unverified. A string `JumpMult` yields factor 1 (vendor helper source guard mirrors `Adapter.jumpFactor`). |
| Build | `rojo build default.project.json --output builds/code-snapshot.rbxl` | Mapped code only, not a full playable world |
| Engine test artifact | `rojo build tests.project.json --output builds/engine-tests.rbxl` | Separate native Roblox TestService suite using the same assertions; build passed, native execution not yet run |
| Candidate PoC | Separate reuse-poc.yml workflow | Pinned SurvivorCore demo artifact build; runtime evaluation pending #40 |
| Requirements | Systems42 specification and Pages workflow | Native schema lint, project trace validation, static dashboard export |
| Melee integration scenario | Manual Studio tools `tools/studio/melee-integration-*.luau` (scratch place at a pinned SHA, PlaceId 0 + nonce guard; not CI, not mapped) | Real SurvivorCore melee cooldown drops, buffered clicks, mob damage, `CombatResult` and hit-feedback reaction for sword and axe with placeholder animations; observed at commit 405e866 (58/49 require race, 107/0 with the fix patched in the scratch copy, 104/3 under one 100 ms +/-40 ms latency profile) and re-run on the committed content 2026-12-20 unpatched (106/1 without latency, 104/0 twice with latency; the one FAIL was the strict buffered-gap check, since removed and not re-run; buffered-gap margin about 32 ms to the 0.6 s cooldown is an open risk, cause unknown); the require-race fallback branch was not exercised; single player, no real input, no packet loss, see docs/MELEE-ANIMATION.md |

## Fake-environment behaviour tests (Lune only)

Some server modules touch `game`, `script`, `workspace` and Instances, so they cannot be loaded as pure modules. `tests/shared/RobloxFakes.luau` is a minimal reusable fake environment for loading the REAL source in Lune via `luau.load(source, { environment = ..., injectGlobals = true })`: fake signals (Connect/Disconnect/Fire), a controllable clock injected as `os.clock`, `game:GetService` with Players (PlayerAdded/PlayerRemoving/GetPlayers plus join/spawn/leave helpers), RunService (Heartbeat fired manually with `step(dt)`), Workspace (`GetServerTimeNow`), fake Player/Character/Humanoid with attributes, a fake RemoteEvent (`OnServerEvent`, `:Fire(player, ...)` simulates a client send), `Enum.HumanoidStateType` stand-ins, `typeof` and a non-yielding `task` stub, and `script.Parent` path nodes with a require that serves fakes by path and fails on unknown modules.

Status:
- Vendor `systems/Movement.luau` has behaviour tests (`tests/shared/MovementBehaviourCases.luau`, 17 cases): the real Movement plus the real LoadGate, SpeedModifier, DodgeProvider, DodgeRules and MovementConfig (fake foundation Config), a fake SurvivalStats Energy store. Covered: spawn speed/stance/dodge reset, SprintIntent/StanceIntent boolean-only, sprint drain and the sprintAllowed gate, exhaustion and jump gate, regen delay, sneak refusals (dead, unspawned, LoadGate), dodge accept/refusals/cooldown spam/i-frames/attributes, cleanup on respawn and PlayerRemoving, jump cost throttle, SpeedModifier fail-open in the tick. The SurvivorCoreGuardCases source-text guards stay in place.
- Vendor Inventory/Crafting (`tests/run.luau` `newVendor`) and the client joint writer (`CharacterJointWriterCases`) use older inline fakes; they were not migrated to RobloxFakes (duplication accepted to avoid changing passing tests).
- Limits: the fakes model only the members the modules use. No replication, physics, property-changed signals on plain writes, yielding, network ownership or real Humanoid state machine. This is not Studio TestService evidence and does not replace a Studio playtest. Lune 0.11.2 provides no line coverage, so coverage is not measured.

## Local and engine workflow

**Rojo trap for scratch Studio places.** A fresh scratch Studio's Rojo plugin can auto-connect to another session's running `rojo serve` and overwrite scripts with older code. Before measuring, verify the script sources and sizes in the scratch place (for example the vendor Movement script) against the commit under test.

Run `rokit install`, create builds directory, then run the checks above. For engine tests, open **builds/engine-tests.rbxl** in Roblox Studio (not the original game), start a Studio playtest and inspect the TestService result. The test place contains only the catalog and test scripts, with no production persistence or live shop. The native runner asserts passed count and zero failures; do not treat a successful build as native test execution. Extend shared cases whenever possible.

For multiplayer/E2E use StudioTestService with an isolated place and synthetic players: prepare, gather, craft, equip, fight, loot, extract, stash, trade, reconnect; add disconnect and competing operations. Record screenshots/device and exact results. Evaluate StudioTestService automation and [Open Cloud Luau Execution](https://create.roblox.com/docs/cloud/reference/features/luau-execution) in #39; actual cloud execution requires a dedicated test universe/version and scoped credentials. No automatic production publication. Jest Roblox is optional if advanced mocking/test features justify it; native TestService and Lune are the initial test framework, not three overlapping test stacks.

## Rules for every gameplay story

- Write deterministic tests before implementation: seeded PRNG, controlled clock and injected persistence/engine adapters where useful.
- Grid/equipment: overlap/bounds/rotation/stack conservation, stale IDs/revisions, bag replacement and swap atomicity.
- Crafting/combat/magic: rejected action leaves inventory unchanged; exact once consumption, cooldowns, recipe conservation and finite charges.
- Persistence/trade/purchases: migration fixtures, replay and failure after each durable transition, concurrent operations, restart/reconnect and zero duplicate grants.
- Settlement/extraction: ownership, unauthorized access, secure-state changes, defeat and resume.
- UI/visuals: supported inputs and four-race screenshot matrix; frame/memory/latency baseline before setting numerical targets.
- Security: validate server-side every remote; tests must not use production player data or real purchases.
- Keep CI blocking on mandatory checks, no blanket lint suppression or `continue-on-error`. Link actual evidence, commit and remaining gaps in the issue checklist; do not equate unit tests or candidate builds with E2E proof.

See [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40), [reuse strategy](REUSE-STRATEGY.md) and [quality goals](QUALITY-GOALS.md).


## Architecture regression gates (target)

For new/changed behavior, cover QR-022–025: deterministic lifecycle teardown (100 repetitions), invalid/valid content fixtures, bounded scheduler work under large delta and stale cancellation, and owner-scoped state reconciliation. Add tests for command validation, ability activation versus hit resolution, rejected costs, replay and interruption; persist critical confirmations with injected failure/restart tests. Run real pure rules via Lune; run engine/streaming, rig/animation, device and multiplayer scenarios in disposable Studio. Capture actual server/frame profiles before optimization. See [ADR-0015](adr/0015-use-deterministic-gameplay-tests-and-isolated-engine-verification.md) and [game architecture guide](GAME-ARCHITECTURE-PATTERNS.md). These are required applicable coverage goals, not a claim that the current tests implement them.
