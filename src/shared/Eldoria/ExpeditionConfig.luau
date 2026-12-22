--!strict
-- Gated test slice of the first extraction run (EXPEDITION-DESIGN section 5a, owner 2026-12-22).
-- Pure constants, no Roblox services. INTERIM and PROVISIONAL: the slice is non-durable (no saves,
-- everything lives in server memory) and meant for a disposable test place only.
--
-- ENABLED stays false by default: with the flag off the controller creates nothing (no run, no
-- timer, no prompt). Turn it on only locally in a disposable Studio place. Realm places run the slice
-- whatever this constant says (PlaceConfig.runSliceEnabled); the hub never does.
--
-- Not constants on purpose (documented in section 5a instead of dead code): bag lock time 0 and no
-- lock holder (bags have no lock today), friendly fire (CombatConfig.FriendlyFire decides) and the
-- crash/disconnect loss (everything held in memory is lost).

local ExpeditionConfig = table.freeze({
	ENABLED = false,
	-- Run clock; the timeout is executed like a death (design Q15 "Wie Tod").
	RUN_TIMEOUT_SECONDS = 60 * 60,
	-- Standing still in the extraction zone for this long completes the extraction.
	EXTRACT_CHANNEL_SECONDS = 5,
	-- Range check while channelling (bounded work, no per-frame polling).
	RANGE_CHECK_INTERVAL_SECONDS = 0.5,
	-- Distance to the Studio part "ExpeditionExtract" within which a player counts as inside the zone;
	-- in a realm the horizontal distance to a free ExtractionPoint.
	EXTRACT_RADIUS_STUDS = 12,
	-- Aborting a realm run: unharmed for this long, and not within the lock time after taking damage.
	ABORT_CHANNEL_SECONDS = 10,
	ABORT_DAMAGE_LOCK_SECONDS = 10,
	-- Per-player minimum gap between two start or extract requests, and between two realm exit intents
	-- of the same kind.
	REQUEST_COOLDOWN_SECONDS = 1,
})

return ExpeditionConfig
