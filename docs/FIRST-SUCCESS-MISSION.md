# Starter mission "Erster Erfolg" (issue #443, first slice)

## Flags

`src/shared/Eldoria/FirstSuccessConfig.luau`: `STUDIO_ENABLED = true`, `LIVE_ENABLED = false`. The mission runs only in a
realm place (`role == "realm"`); on a published server it creates nothing until `LIVE_ENABLED` is set by the owner.
With the mission off, `FirstSuccessWorld.start` returns an inert handle.

## Flow

1. A run starts (`ExpeditionWorld` calls `onRunStarted`, pcall wrapped). The start point is read, then a short wait for the
   bandit figures (at most `FIGURE_WAIT_SECONDS`), then `FirstSuccessPlacement.plan` runs once. The chest, cart and guard
   circles are reserved on the encounter at once so other encounters avoid them; `close` releases them.
2. A cart, a weak bandit guard (sentry, 30 health) and a chest are built 30 to 36 studs from the start. The chest stays
   locked (`CampGuards.hold`) and is bound to its owner.
3. The guard is gone when it dies, is removed, or `FirstSuccessGuardWatch` finds it a husk (check once per second, per
   encounter, cancelled in `close`). A husk is a parented model without `HumanoidRootPart` or `Humanoid` (parts lost
   below `FallenPartsDestroyHeight`); it is destroyed. A guard with `Health <= 0` that is not yet marked `Dead` is left to
   `makeEnemy`'s Died handler (loot first, `Dead` last). The chest unlocks exactly once (`FirstSuccessRules.guardGone`).
4. Opening the chest gives the fixed reward (`LeatherCap`, no roll, no refill). The step attribute `EldoriaMissionStep`
   ("guard" | "chest" | "done") is what the client reads.
5. Run end, death or leaving removes everything of the encounter and re-arms an unfinished mission.
   A finished mission is remembered by `UserId` for the server session; unfinished state is per player object.

## Test

`lune run tests/run.luau` (cases in `tests/shared/FirstSuccessCases.luau`: rules, placement with fake probes, the guard
watch with a fake scheduler and the real `FirstSuccessRules`, source pins). In Studio: run a realm place directly, start a
run, kill the bandit, open the chest.

## Unverified

Nothing here has run in Studio or a live server. Not checked: the real placement on terrain and trees, guard AI and
loot on a real `makeEnemy` guard, the husk case after a real fall, chest and prompt behaviour, the client banner,
rejoin with two real `Player` objects, several players starting at once, persistence (saves are off).
