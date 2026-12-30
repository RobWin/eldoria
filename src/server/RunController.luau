--!strict
-- Pure controller of the gated extraction-run test slice (EXPEDITION-DESIGN section 5a, owner
-- 2026-12-22; INTERIM, non-durable, test place only). Nothing is required here: ExpeditionRun, the
-- stash grantor, the clock, timers and every inventory/player access are injected, so the module
-- has no Roblox services and no import side effects.
--
-- ExpeditionRun stays the only run-state owner; this controller holds one run per player and the
-- timers around it. Rules:
--   * start only with the flag on, a loaded and alive player and no active run. Without CARRY_GEAR (the
--     sandbox) also no worn equipment and an inventory that holds nothing but the starter kit. A realm
--     sets CARRY_GEAR: gear is taken along. Everything held beyond the starter kit and everything worn at
--     extraction goes out.
--   * extraction is a channel (bounded range checks every RANGE_CHECK_INTERVAL_SECONDS, only while
--     channelling) followed by ONE non-yielding step: re-check, beginExtract, addRunLoot per
--     deathDrop entry and worn piece, completeExtract through the stash grantor. The run stays Deployed
--     while channelling.
--   * a grantor "rejected" freezes the payload permanently, so the run is discarded and the items
--     stay in the inventory; the player may start a fresh run once the inventory is clean again.
--   * death: only ExpeditionRun.markDead is called here. The existing death hook stays the sole
--     inventory drain (ground bag, INTERIM); nothing is dropped or removed by this controller.
--   * timeout: the 60-minute clock is executed through the injected `kill` port so that the one
--     existing death path runs. A run with a pending grant is left alone (retried on the next
--     extract request).
--   * abort (realm only): a channel of ABORT_CHANNEL_SECONDS that damage, death, a cancel or a leave
--     ends. It is refused while extracting, with a grant pending or shortly after damage, and it
--     blocks extraction. The commit is ONE non-yielding step: re-check, mark the run Dead, discard it.
--     The run's ledger never reaches the stash; the caller packs what is worn (by the run id of the notice)
--     and destroys what is still carried.
--   * leaving: timers are cancelled and the run and the stash entry are dropped (memory only).
-- Results are described as "test stash" only; nothing here is saved, durable or exactly-once.
--
-- deps = {
--   ExpeditionRun = module (new, isValidRunId),
--   stash = ExpeditionStash instance (its .grantor is used),
--   config = ExpeditionConfig-shaped table,
--   deathDrop = (projection) -> { drop: { [itemId]: count }, totalDropped: number },
--   now = () -> seconds,
--   delay = (seconds, fn) -> cancel,   -- cancel() stops a not yet fired timer, safe to call twice
--   newId = () -> GUID string,         -- fresh per call (run ids and operation ids)
--   ports = {
--     projection(player) -> { [itemId] = count },
--     isLoaded(player) -> boolean, isAlive(player) -> boolean,
--     wornCount(player) -> number,    -- worn equipment is absent from the projection (sandbox start)
--     wornItems(player) -> { [slot] = itemId } or nil when unknown (then nothing is extracted)
--     inRange(player) -> boolean,     -- at the extraction zone
--     runLimits(player) -> { timeoutSeconds, extractChannelSeconds }?  -- optional live tuning, read once at start
--     kill(player) -> (),             -- must throw when it cannot kill (only a throw is retried)
--     notify(player, kind, data) -> (),
--   },
-- }

export type Result = { ok: boolean, code: string? }
export type Info = {
	runId: string,
	state: string,
	endsAt: number?,
	channelEndsAt: number?,
	abortEndsAt: number?,
}
export type Controller = {
	start: (self: Controller, player: any) -> Result,
	requestExtract: (self: Controller, player: any) -> Result,
	requestAbort: (self: Controller, player: any) -> Result,
	cancelAbort: (self: Controller, player: any) -> (),
	noteDamage: (self: Controller, player: any) -> (),
	markDead: (self: Controller, player: any) -> Result,
	onLeave: (self: Controller, player: any) -> (),
	info: (self: Controller, player: any) -> Info?,
	runCount: (self: Controller) -> number,
}

type PlayerRun = {
	run: any,
	runId: string,
	endsAt: number,
	expired: boolean,
	cancelTimeout: (() -> ())?,
	cancelTick: (() -> ())?,
	timeoutSeconds: number, -- captured at start; a live-config change never alters a running run
	extractSeconds: number, -- captured at start
	channel: number?,
	channelEndsAt: number?,
	cancelAbortTimer: (() -> ())?,
	abortEndsAt: number?, -- set = an abort channel is running
}

local RunController = {}

local function refusal(code: string): Result
	return { ok = false, code = code }
end

local OK: Result = { ok = true, code = nil }

function RunController.new(deps: any): Controller
	local runs: { [any]: PlayerRun } = {}
	local lastRequest: { [any]: number } = {}
	local lastDamage: { [any]: number } = {}
	local channelCounter = 0
	local ports = deps.ports
	local config = deps.config

	local function clearAbort(pr: PlayerRun)
		if pr.cancelAbortTimer then
			pr.cancelAbortTimer()
			pr.cancelAbortTimer = nil
		end
		pr.abortEndsAt = nil
	end

	local function cancelTimers(pr: PlayerRun)
		clearAbort(pr)
		if pr.cancelTimeout then
			pr.cancelTimeout()
			pr.cancelTimeout = nil
		end
		if pr.cancelTick then
			pr.cancelTick()
			pr.cancelTick = nil
		end
		pr.channel = nil
		pr.channelEndsAt = nil
	end

	local function discard(player: any)
		local pr = runs[player]
		if pr then
			cancelTimers(pr)
			runs[player] = nil
		end
	end

	local function notify(player: any, kind: string, data: any?)
		pcall(ports.notify, player, kind, data)
	end

	local function cooldownOk(player: any): boolean
		local now = deps.now()
		local last = lastRequest[player]
		if last ~= nil and now - last < config.REQUEST_COOLDOWN_SECONDS then
			return false
		end
		lastRequest[player] = now
		return true
	end

	local function sortedDrop(drop: { [string]: number }): { { itemId: string, qty: number } }
		local list = {}
		for itemId, qty in pairs(drop) do
			table.insert(list, { itemId = itemId, qty = qty })
		end
		table.sort(list, function(a, b)
			return a.itemId < b.itemId
		end)
		return list
	end

	-- The ONE extraction step. No yields between the checks and the commit.
	local function finishExtract(player: any, pr: PlayerRun): Result
		pr.channel = nil
		pr.channelEndsAt = nil
		if pr.cancelTick then
			pr.cancelTick()
			pr.cancelTick = nil
		end
		local run = pr.run
		if run:isGrantPending() then
			local res = run:completeExtract(deps.newId(), deps.stash.grantor)
			if res.ok and res.state == "Extracted" then
				discard(player)
				notify(player, "extracted", { runId = pr.runId, testStash = true, lots = res.granted })
				return OK
			end
			if res.code == "grant_rejected" then
				discard(player)
				notify(player, "extract_rejected", nil)
				return refusal("grant_rejected")
			end
			notify(player, "extract_pending", nil)
			return refusal("grant_pending")
		end
		if pr.expired then
			return refusal("expired")
		end
		if not ports.isAlive(player) then
			return refusal("dead")
		end
		if not ports.inRange(player) then
			notify(player, "extract_cancelled", { reason = "out_of_range" })
			return refusal("out_of_range")
		end
		if run:getState() ~= "Deployed" then
			return refusal("illegal_state")
		end
		local plan = deps.deathDrop(ports.projection(player))
		local worn = ports.wornItems(player)
		if worn == nil then
			notify(player, "extract_cancelled", { reason = "error" })
			return refusal("worn_unknown")
		end
		local drop = table.clone(plan.drop)
		for _, itemId in pairs(worn) do
			drop[itemId] = (drop[itemId] or 0) + 1
		end
		if next(drop) == nil then
			notify(player, "extract_cancelled", { reason = "nothing_to_extract" })
			return refusal("nothing_to_extract")
		end
		local began = run:beginExtract(deps.newId())
		if not began.ok then
			return refusal("illegal_state")
		end
		for _, entry in ipairs(sortedDrop(drop)) do
			local added = run:addRunLoot(deps.newId(), entry.itemId, entry.qty)
			if not added.ok then
				discard(player)
				notify(player, "extract_rejected", nil)
				return refusal("loot_rejected")
			end
		end
		local res = run:completeExtract(deps.newId(), deps.stash.grantor)
		if res.ok and res.state == "Extracted" then
			local lots = res.granted
			discard(player)
			notify(player, "extracted", { runId = pr.runId, testStash = true, lots = lots })
			return OK
		end
		if res.code == "grant_rejected" then
			discard(player)
			notify(player, "extract_rejected", nil)
			return refusal("grant_rejected")
		end
		notify(player, "extract_pending", nil)
		return refusal("grant_pending")
	end

	-- The run clock ran out. From now on no new extraction is accepted; the run ends through the
	-- injected kill port (the one death path). A failing kill is announced and retried, never
	-- swallowed. A pending grant is left to its retry (it may already have landed).
	local function fireTimeout(player: any, pr: PlayerRun)
		pr.cancelTimeout = nil
		if runs[player] ~= pr then
			return
		end
		pr.expired = true
		if pr.run:isGrantPending() then
			return
		end
		local okKill = pcall(ports.kill, player)
		if not okKill and runs[player] == pr then
			notify(player, "timeout_kill_failed", nil)
			pr.cancelTimeout = deps.delay(config.RANGE_CHECK_INTERVAL_SECONDS, function()
				fireTimeout(player, pr)
			end)
		end
	end

	local function scheduleTick(player: any, pr: PlayerRun, token: number)
		pr.cancelTick = deps.delay(config.RANGE_CHECK_INTERVAL_SECONDS, function()
			pr.cancelTick = nil
			if runs[player] ~= pr or pr.channel ~= token then
				return
			end
			local okProbe, alive, near = pcall(function()
				local isAlive = ports.isAlive(player)
				if not isAlive then
					return false, false
				end
				return true, ports.inRange(player)
			end)
			if not okProbe then
				pr.channel = nil
				pr.channelEndsAt = nil
				notify(player, "extract_cancelled", { reason = "error" })
				return
			end
			if not alive then
				-- Death is resolved by markDead from the death hook; just stop channelling.
				pr.channel = nil
				pr.channelEndsAt = nil
				return
			end
			if not near then
				pr.channel = nil
				pr.channelEndsAt = nil
				notify(player, "extract_cancelled", { reason = "out_of_range" })
				return
			end
			if deps.now() >= (pr.channelEndsAt :: number) then
				finishExtract(player, pr)
				return
			end
			scheduleTick(player, pr, token)
		end)
	end

	local function endAbort(player: any, reason: string)
		local pr = runs[player]
		if pr ~= nil and pr.abortEndsAt ~= nil then
			clearAbort(pr)
			notify(player, "abort_cancelled", { reason = reason })
		end
	end

	-- The ONE abort step. No yields between the checks and the discard.
	local function finishAbort(player: any, pr: PlayerRun)
		if runs[player] ~= pr or pr.abortEndsAt == nil then
			return
		end
		pr.cancelAbortTimer = nil
		local okProbe, alive = pcall(ports.isAlive, player)
		if okProbe and not alive then
			endAbort(player, "dead")
			return
		end
		local mayEnd = okProbe and not pr.expired and not pr.run:isGrantPending()
		if not mayEnd or not pr.run:markDead(deps.newId()).ok then
			endAbort(player, "error")
			return
		end
		discard(player)
		notify(player, "aborted", { runId = pr.runId })
	end

	local self: Controller = {} :: any

	function self.start(_: Controller, player: any): Result
		if config.ENABLED ~= true then
			return refusal("disabled")
		end
		if not cooldownOk(player) then
			return refusal("cooldown")
		end
		if runs[player] ~= nil then
			return refusal("already_running")
		end
		if not ports.isLoaded(player) then
			return refusal("not_loaded")
		end
		if not ports.isAlive(player) then
			return refusal("dead")
		end
		if config.CARRY_GEAR ~= true then
			if ports.wornCount(player) > 0 then
				return refusal("worn_equipment")
			end
			if deps.deathDrop(ports.projection(player)).totalDropped > 0 then
				return refusal("not_empty")
			end
		end
		local runId = deps.newId()
		local run = deps.ExpeditionRun.new(runId, player)
		if run == nil then
			return refusal("internal")
		end
		-- Optional live-tuning port (epic #1): per-player run length and extraction channel, read ONCE here
		-- (the exposure moment) and frozen on the run. Never yields; anything unusable keeps the config.
		local timeoutSeconds, extractSeconds = config.RUN_TIMEOUT_SECONDS, config.EXTRACT_CHANNEL_SECONDS
		if ports.runLimits ~= nil then
			local okLimits, limits = pcall(ports.runLimits, player)
			if okLimits and type(limits) == "table" then
				if type(limits.timeoutSeconds) == "number" and limits.timeoutSeconds > 0 then
					timeoutSeconds = limits.timeoutSeconds
				end
				if type(limits.extractChannelSeconds) == "number" and limits.extractChannelSeconds > 0 then
					extractSeconds = limits.extractChannelSeconds
				end
			end
		end
		local pr: PlayerRun = {
			run = run,
			runId = runId,
			endsAt = deps.now() + timeoutSeconds,
			expired = false,
			timeoutSeconds = timeoutSeconds,
			extractSeconds = extractSeconds,
			cancelTimeout = nil,
			cancelTick = nil,
			channel = nil,
			channelEndsAt = nil,
			cancelAbortTimer = nil,
			abortEndsAt = nil,
		}
		runs[player] = pr
		lastDamage[player] = nil
		pr.cancelTimeout = deps.delay(timeoutSeconds, function()
			fireTimeout(player, pr)
		end)
		notify(player, "started", { runId = runId, endsAt = pr.endsAt })
		return OK
	end

	function self.requestExtract(_: Controller, player: any): Result
		if config.ENABLED ~= true then
			return refusal("disabled")
		end
		if not cooldownOk(player) then
			return refusal("cooldown")
		end
		local pr = runs[player]
		if pr == nil then
			return refusal("no_run")
		end
		if pr.abortEndsAt ~= nil then
			return refusal("aborting")
		end
		if pr.run:isGrantPending() then
			return finishExtract(player, pr)
		end
		if pr.expired then
			return refusal("expired")
		end
		if pr.channel ~= nil then
			return refusal("channelling")
		end
		if pr.run:getState() ~= "Deployed" then
			return refusal("illegal_state")
		end
		if not ports.isAlive(player) then
			return refusal("dead")
		end
		if not ports.inRange(player) then
			return refusal("out_of_range")
		end
		channelCounter += 1
		pr.channel = channelCounter
		pr.channelEndsAt = deps.now() + pr.extractSeconds
		notify(player, "extract_started", { channelEndsAt = pr.channelEndsAt })
		scheduleTick(player, pr, channelCounter)
		return OK
	end

	-- Repeating the request while the channel runs changes nothing. The caller limits the rate.
	function self.requestAbort(_: Controller, player: any): Result
		local pr = runs[player]
		if pr == nil then
			return refusal("no_run")
		end
		if pr.abortEndsAt ~= nil then
			return OK
		end
		if pr.run:isGrantPending() then
			return refusal("grant_pending")
		end
		if pr.expired then
			return refusal("expired")
		end
		if pr.channel ~= nil then
			return refusal("channelling")
		end
		if not ports.isAlive(player) then
			return refusal("dead")
		end
		local now = deps.now()
		local damagedAt = lastDamage[player]
		if damagedAt ~= nil and now - damagedAt < config.ABORT_DAMAGE_LOCK_SECONDS then
			return refusal("in_combat")
		end
		pr.abortEndsAt = now + config.ABORT_CHANNEL_SECONDS
		pr.cancelAbortTimer = deps.delay(config.ABORT_CHANNEL_SECONDS, function()
			finishAbort(player, pr)
		end)
		notify(player, "abort_started", { abortEndsAt = pr.abortEndsAt })
		return OK
	end

	function self.cancelAbort(_: Controller, player: any)
		endAbort(player, "cancelled")
	end

	-- Health of the player's character went down.
	function self.noteDamage(_: Controller, player: any)
		if runs[player] ~= nil then
			lastDamage[player] = deps.now()
			endAbort(player, "damage")
		end
	end

	function self.markDead(_: Controller, player: any): Result
		local pr = runs[player]
		if pr == nil then
			return refusal("no_run")
		end
		local res = pr.run:markDead(deps.newId())
		if not res.ok then
			-- grant_pending or similar: keep the run, report the reason.
			return refusal(res.code or "refused")
		end
		if res.state ~= "Dead" then
			-- A terminal replay (for example Extracted): nothing new to announce.
			discard(player)
			return OK
		end
		discard(player)
		if not res.replayed then
			notify(player, "dead", { runId = pr.runId, timedOut = pr.expired })
		end
		return OK
	end

	function self.onLeave(_: Controller, player: any)
		discard(player)
		deps.stash:dropOwner(player)
		lastRequest[player] = nil
		lastDamage[player] = nil
	end

	function self.info(_: Controller, player: any): Info?
		local pr = runs[player]
		if pr == nil then
			return nil
		end
		return {
			runId = pr.runId,
			state = pr.run:getState(),
			endsAt = pr.endsAt,
			channelEndsAt = pr.channelEndsAt,
			abortEndsAt = pr.abortEndsAt,
		}
	end

	function self.runCount(_: Controller): number
		local n = 0
		for _ in pairs(runs) do
			n += 1
		end
		return n
	end

	return self
end

return RunController
