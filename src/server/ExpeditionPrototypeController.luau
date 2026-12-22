--!strict
--[[
	Studio-only solo expedition prototype: pure controller (docs/EXPEDITION-DESIGN.md 5a, owner-approved
	exception to Q14). No game or service access, no yields, no timers: every effect is injected.
	ExpeditionRun stays the single run-state owner; this module only maps prompt, death and clock events
	to it and publishes a view.

	Loot is DISPLAY ONLY: the difference between the inventory at the start and now. Picked-up items are
	already in the inventory, so addRunLoot is never used and the grantor moves nothing.
	Timeout and death only end the run record; they never touch the character or the inventory.
	Nothing is persisted.

	Prompt events may arrive in either order at the end of a hold:
	  triggered, holdEnded  -> the run is already Extracted, holdEnded is ignored
	  holdEnded, triggered  -> back to Deployed first, triggered then begins and completes again

	deps:
	  now() -> seconds                     same clock as the published endsAt
	  newId() -> GUID string               run id
	  getInventory(userKey) -> { [itemId] = count } | nil   nil = not loaded
	  runModule                            ExpeditionRun
	  lootModule                           ExpeditionLoot
	  notify(userKey, text, color)
	  publish(userKey, view | nil)         nil = no run to show
]]

export type Counts = { [string]: number }
export type View = { state: string, endsAt: number, loot: number }
export type Deps = {
	now: () -> number,
	newId: () -> string,
	getInventory: (userKey: any) -> Counts?,
	runModule: any,
	lootModule: any,
	notify: (userKey: any, text: string, color: string) -> (),
	publish: (userKey: any, view: View?) -> (),
}
type Entry = {
	run: any,
	runId: string,
	baseline: Counts,
	loot: number,
	endsAt: number,
	opCount: number,
	finishedAt: number?,
}

local Controller = {}
Controller.__index = Controller

Controller.RUN_SECONDS = 600 -- test timer, NOT the 60 minutes of Q15
Controller.RESULT_SECONDS = 15 -- how long a finished run stays visible

export type Controller = typeof(setmetatable({} :: { _deps: Deps, _entries: { [any]: Entry } }, Controller))

function Controller.new(deps: Deps): Controller
	return setmetatable({ _deps = deps, _entries = {} :: { [any]: Entry } }, Controller)
end

local function nextOp(entry: Entry): string
	entry.opCount += 1
	return entry.runId .. ":" .. entry.opCount
end

-- Every grant is trivially committed: the items are already in the inventory.
local function alreadyInInventory(): string
	return "committed"
end

local function refreshLoot(self: Controller, userKey: any, entry: Entry)
	local current = self._deps.getInventory(userKey)
	if current then
		local _, total = self._deps.lootModule.gained(entry.baseline, current)
		entry.loot = total
	end
end

local function publish(self: Controller, userKey: any, entry: Entry)
	self._deps.publish(userKey, {
		state = entry.run:getState(),
		endsAt = entry.endsAt,
		loot = entry.loot,
	})
end

local function fail(self: Controller, userKey: any, entry: Entry, message: string)
	if entry.run:markDead(nextOp(entry)).ok then
		entry.finishedAt = self._deps.now()
		self._deps.notify(userKey, message, "red")
		publish(self, userKey, entry)
	end
end

local function expireIfDue(self: Controller, userKey: any, entry: Entry)
	if entry.finishedAt == nil and self._deps.now() >= entry.endsAt then
		fail(self, userKey, entry, "Time over! The expedition has ended.")
	end
end

-- The entry of a run that is still going, after applying a due timeout.
local function activeEntry(self: Controller, userKey: any): Entry?
	local entry = self._entries[userKey]
	if entry == nil then
		return nil
	end
	expireIfDue(self, userKey, entry)
	return if entry.finishedAt == nil then entry else nil
end

function Controller.start(self: Controller, userKey: any): (boolean, string?)
	local deps = self._deps
	if activeEntry(self, userKey) then
		deps.notify(userKey, "You are already on an expedition.", "yellow")
		return false, "active"
	end
	local inventory = deps.getInventory(userKey)
	if inventory == nil then
		deps.notify(userKey, "Your inventory is still loading. Try again in a moment.", "yellow")
		return false, "inventory_unavailable"
	end
	local runId = deps.newId()
	local run, err = deps.runModule.new(runId, userKey)
	if run == nil then
		deps.notify(userKey, "The expedition could not start.", "red")
		return false, err
	end
	local entry: Entry = {
		run = run,
		runId = runId,
		baseline = table.clone(inventory),
		loot = 0,
		endsAt = deps.now() + Controller.RUN_SECONDS,
		opCount = 0,
		finishedAt = nil,
	}
	self._entries[userKey] = entry
	deps.notify(userKey, "Expedition started. Find loot and reach the extraction beam!", "green")
	publish(self, userKey, entry)
	return true, nil
end

function Controller.holdBegan(self: Controller, userKey: any)
	local entry = activeEntry(self, userKey)
	if entry and entry.run:beginExtract(nextOp(entry)).ok then
		publish(self, userKey, entry)
	end
end

function Controller.holdEnded(self: Controller, userKey: any)
	local entry = activeEntry(self, userKey)
	if entry and entry.run:cancelExtract(nextOp(entry)).ok then
		publish(self, userKey, entry)
	end
end

-- distanceOk is the server's own check (alive and in range), never a client claim.
function Controller.triggered(self: Controller, userKey: any, distanceOk: boolean): (boolean, string?)
	local deps = self._deps
	local entry = activeEntry(self, userKey)
	if entry == nil then
		deps.notify(userKey, "You are not on an expedition.", "yellow")
		return false, "no_run"
	end
	if not distanceOk then
		-- Leave the channel here too, in case holdEnded came first or never comes.
		if entry.run:cancelExtract(nextOp(entry)).ok then
			publish(self, userKey, entry)
		end
		deps.notify(userKey, "You are too far from the extraction point.", "yellow")
		return false, "too_far"
	end
	if entry.run:getState() == "Deployed" then
		entry.run:beginExtract(nextOp(entry))
	end
	refreshLoot(self, userKey, entry)
	local result = entry.run:completeExtract(nextOp(entry), alreadyInInventory)
	if not result.ok then
		return false, result.code
	end
	entry.finishedAt = deps.now()
	deps.notify(
		userKey,
		string.format("Loot secured! %d item%s.", entry.loot, if entry.loot == 1 then "" else "s"),
		"green"
	)
	publish(self, userKey, entry)
	return true, nil
end

function Controller.died(self: Controller, userKey: any)
	local entry = activeEntry(self, userKey)
	if entry then
		fail(self, userKey, entry, "You died. The expedition has failed.")
	end
end

function Controller.inventoryChanged(self: Controller, userKey: any)
	local entry = activeEntry(self, userKey)
	if entry then
		local before = entry.loot
		refreshLoot(self, userKey, entry)
		if entry.loot ~= before then
			publish(self, userKey, entry)
		end
	end
end

-- Ends overdue runs and clears finished ones after RESULT_SECONDS. Returns true while entries remain.
function Controller.tick(self: Controller): boolean
	local now = self._deps.now()
	for userKey, entry in pairs(table.clone(self._entries)) do
		expireIfDue(self, userKey, entry)
		local finishedAt = entry.finishedAt
		if finishedAt and now - finishedAt >= Controller.RESULT_SECONDS then
			self._entries[userKey] = nil
			self._deps.publish(userKey, nil)
		end
	end
	return next(self._entries) ~= nil
end

function Controller.leave(self: Controller, userKey: any)
	self._entries[userKey] = nil
end

return Controller
