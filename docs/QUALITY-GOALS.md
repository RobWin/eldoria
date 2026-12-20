# Quality goals

Proposed scenarios, derived from PRD. Numeric performance targets are pending a measured baseline.

| ID | Source / stimulus | Environment | Response | Measure |
| --- | --- | --- | --- | --- |
| QR-001 | Concurrent players or retrying operations: Claim, consume or trade value | Isolated inventory, extraction, crafting and trade tests | Only documented sources and sinks change total value | Zero unexplained item/gold creation or loss |
| QR-002 | Server or persistence adapter: Fail after each durable transition | Fresh process with isolated durable fixtures | Resume to one committed or compensated outcome | Zero double-spend or unauthorized balance changes across the fault matrix |
| QR-003 | Roblox or mock provider: Repeat receipt or fail a persistence write | Isolated profile and payment mocks | Grant only after verified durable processing; retry safely | Zero duplicate or unverified grants across replay scenarios |
| QR-004 | Non-paying player: Complete the core loop or enter optional PvP | Greenvale playtest | Allow earnable equipment and competitive opportunities | Core loop completes without a purchase; zero exclusive paid competitive advantages |
| QR-005 | Untrusted client: Send forged item IDs, quantities or stale confirmations | Server remote and transaction tests | Reject invalid request without state changes | Zero unauthorized mutations in negative and concurrency tests |
| QR-006 | Players on desktop, touch, gamepad and multiple clients: Complete the core loop | Representative devices and disposable Studio place | Support intended controls and record performance | Core scenario succeeds per supported input; record frame/memory/latency baseline; numeric targets pending |
| QR-007 | Contributor or CI: Restore from a clean checkout | Pinned toolchain and isolated Studio copy | Restore managed source, run checks, document world boundary | All configured build/lint/source checks pass; no claim that code snapshot restores whole world |
| QR-008 | Config service or operator: Supply invalid config, unavailable config or rollback | Isolated server and deterministic simulation | Use safe defaults and compatible versions | Zero item/transaction corruption across validation and rollback cases |
| QR-009 | Test runner, telemetry or publisher: Process test data or export public documentation | Isolated CI and reviewed publication | Exclude credentials, player data and unlicensed assets; no sensitive analytics | Zero such data in reviewed public artifacts; isolated test stores |

| QR-010 | Player or retrying command: Move, rotate, split, claim or replace equipment/container | Full and fragmented grids, concurrent/stale commands and migration fixtures | Validate before commit; reject without mutation; retain ownership and quantities | Zero overlap, out-of-bounds, duplicate identity, unintended loss or partial swap across deterministic and seeded tests |
| QR-011 | Player changes gear, respawns or activates quick slot: Equip, unequip, swap, respawn or cast | All four playable races and two-client Studio test | Render only authoritative equipment, enforce hand/slot rules and invalidate stale references | All required armor/weapon/backpack examples match state across four races; zero duplicate visuals and invalid actions; screenshot matrix reviewed |
| QR-012 | Player on supported input device: Loot, compare, rotate, equip, transfer or use item | Desktop, touch and gamepad in isolated Greenvale playtest | Offer non-drag actions, readable feedback and reconcile rejected operations | All essential scenarios completable without drag/hover; record device performance and task completion baseline; no paid-only capacity requirement |
