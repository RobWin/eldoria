--!strict
--[[
	Bounded watch over the guard of the starter mission "Erster Erfolg" (issue #443). A guard that falls below
	FallenPartsDestroyHeight loses its parts but its model can stay parented, so neither Died nor AncestryChanged
	fires and the chest would stay locked. This check runs once per `interval` for one encounter and fires `onGone`
	for a guard that can no longer fight:

	  alive (isAlive)                                  keep watching
	  not parented, or marked Dead                     onGone
	  parented, HumanoidRootPart or Humanoid missing   the model is destroyed, onGone (a husk)
	  parts present, Health <= 0, not yet marked Dead  left alone: makeEnemy's Died handler grants the loot first
	                                                   and sets Dead last; the Died connection fires onGone

	No Roblox service is used: the scheduler and the liveness check are injected (EldoriaServer's isAliveEnemy), so
	the production code runs in Lune with fakes. `stop` cancels the pending check; nothing runs afterwards.

	options:
	  guard        the enemy model
	  isAlive(model) -> boolean
	  schedule(seconds, fn) -> cancel         one pending call at a time
	  onGone()
	  interval?    seconds, default 1
]]

local FirstSuccessGuardWatch = {}

FirstSuccessGuardWatch.INTERVAL = 1

export type Options = {
	guard: any,
	isAlive: (model: any) -> boolean,
	schedule: (seconds: number, fn: () -> ()) -> () -> (),
	onGone: () -> (),
	interval: number?,
}

function FirstSuccessGuardWatch.start(options: Options): () -> ()
	local guard = options.guard
	local interval = options.interval or FirstSuccessGuardWatch.INTERVAL
	local stopped = false
	local cancel: (() -> ())? = nil

	local function stop()
		stopped = true
		if cancel then
			cancel()
			cancel = nil
		end
	end

	local function arm()
		cancel = options.schedule(interval, function()
			cancel = nil
			if stopped then
				return
			end
			if options.isAlive(guard) then
				arm()
				return
			end
			local parented = guard.Parent ~= nil
			local hasParts = parented
				and guard:FindFirstChild("HumanoidRootPart") ~= nil
				and guard:FindFirstChildOfClass("Humanoid") ~= nil
			if parented and hasParts and guard:GetAttribute("Dead") ~= true then
				-- Dying right now (Health <= 0, Dead not set yet): the Died handler finishes it.
				arm()
				return
			end
			stop()
			if parented and not hasParts then
				guard:Destroy()
			end
			options.onGone()
		end)
	end
	arm()
	return stop
end

return FirstSuccessGuardWatch
