# Starter mission "Erster Erfolg" (issue #443, first slice)

## Flags

`src/shared/Eldoria/FirstSuccessConfig.luau`: `STUDIO_ENABLED = true`, `LIVE_ENABLED = false`. The mission runs only in a
realm place (`role == "realm"`); on a published server it creates nothing until `LIVE_ENABLED` is set by the owner.
With the mission off, `FirstSuccessWorld.start` returns an inert handle.

## Flow

1. A run starts (`ExpeditionWorld` calls `onRunStarted`, pcall wrapped). The start point is read and
   `FirstSuccessPlacement.plan` runs once. The chest, cart and guard circles are reserved on the encounter at once so
   other encounters avoid them; `close` releases them.
2. Without waiting for figures the cart and the chest are built 30 to 36 studs from the start (the chest locked through
   `CampGuards.hold`, bound to its owner and to a finished UserId via `LootContainerService.attach`). Only then a short wait
   for the bandit figures (at most `FIGURE_WAIT_SECONDS`); after it the closed check and the character check run again, and
   the weak bandit guard (sentry, 30 health) is made. Chest prompt texts come from `Loc` (`mission.first.chest_*`, German
   and English by the player's `LocaleId`); the reward item name and general popups are unchanged.
3. The guard is gone when it dies, is removed, or `FirstSuccessGuardWatch` finds it a husk (check once per second, per
   encounter, cancelled in `close`). A husk is a parented model without `HumanoidRootPart` or `Humanoid` (parts lost
   below `FallenPartsDestroyHeight`); it is destroyed. A guard with `Health <= 0` that is not yet marked `Dead` is left to
   `makeEnemy`'s Died handler (loot first, `Dead` last). The chest unlocks exactly once (`FirstSuccessRules.guardGone`).
4. Opening the chest gives the fixed reward (`LeatherCap`, no roll, no refill). The step attribute `EldoriaMissionStep`
   ("guard" | "chest" | "done") is what the client reads.
   Order in the looted path (after a successful grant, `onEmptied`): first `FirstSuccessRules.finishUser` marks the
   `UserId` finished whatever the encounter id (it writes only the finished set, no entry for a departed player; the
   chest's `allowed` refuses a finished UserId, so an abandoned encounter's chest cannot pay twice), then
   `rules.looted`, the lid and the removal timer, and LAST `equipArrived(player, "head", "LeatherCap")` inside a pcall,
   only while the encounter is open. It fills an empty slot only, never swaps a worn piece, and a refusal changes
   nothing. A refused grant never reaches `onEmptied`, so the mission stays repeatable.
5. Run end, death or leaving removes everything of the encounter and re-arms an unfinished mission.
   A finished mission is remembered by `UserId` for the server session; unfinished state is per player object.

## Test

`lune run tests/run.luau` (cases in `tests/shared/FirstSuccessCases.luau`: rules, placement with fake probes, the guard
watch with a fake scheduler and the real `FirstSuccessRules`, source pins). In Studio: run a realm place directly, start a
run, kill the bandit, open the chest.

## Client layout

Objective line and "Erfolg!" banner sit in the free band `UiLayout.RUN_PANEL_TOP` (52 px high, toasts start below it at
122). Text wraps and scales down inside its box (`TextScaled` with size constraints). On touch devices
`UiLayout.missionLayout` (pure, tested) keeps 206 px plus an 8 px gap clear at the right for the run chip, which uses
`DeviceSafeInsets` while this GUI uses the default insets; the client passes a zero right offset, which only reserves
more room than needed.

## Unverified

Nothing here has run in Studio or a live server. The client layout (cut-off, phone chip clearance) and the real wearing
of the cap in a place are unverified until a Studio run. Not checked: the real placement on terrain and trees, guard AI and
loot on a real `makeEnemy` guard, the husk case after a real fall, chest and prompt behaviour, the client banner,
rejoin with two real `Player` objects, several players starting at once, persistence (saves are off).
