--!strict
-- State and actions of the Eldoria tools window, without any UI: module selection, parameter values, map input,
-- generate and remove-last. The Studio plugin binds buttons and text boxes to this; Lune tests drive it with fake services.
--
-- services (injected): Terrain, Workspace, makeRegion, newSampler() -> sampleHeight(x, z) (or sampleHeight itself), yield?, ensureSlot?, folderFor?, log?,
--   history? = { begin(name) -> token?, finish(token, commit: boolean) }   (Studio undo: one step per generate/remove)

local Registry = require(script.Parent.Registry)
local InputState = require(script.Parent.InputState)

local Controller = {}
Controller.__index = Controller

export type Entry = { id: string, title: string, record: any, summary: string }

function Controller.new(modules: { Registry.Module }, services: any)
	local self = setmetatable({
		busy = false,
		modules = modules,
		byId = {} :: { [string]: Registry.Module },
		services = services,
		values = {} :: { [string]: { [string]: any } },
		inputs = {} :: { [string]: any },
		stack = {} :: { Entry },
		current = nil :: Registry.Module?,
		status = "",
		listeners = {} :: { () -> () },
	}, Controller)
	for _, def in modules do
		self.byId[def.id] = def
		self.values[def.id] = Registry.defaults(def)
		self.inputs[def.id] = InputState.new(def.inputs)
	end
	self.current = modules[1]
	return self
end

function Controller.onChange(self: any, fn: () -> ())
	table.insert(self.listeners, fn)
end

local function changed(self: any)
	for _, fn in self.listeners do
		fn()
	end
end

local function setStatus(self: any, text: string)
	self.status = text
	changed(self)
end

function Controller.select(self: any, id: string): boolean
	local def = self.byId[id]
	if def == nil then
		return false
	end
	self.current = def
	changed(self)
	return true
end

function Controller.params(self: any): { [string]: any }
	return self.values[self.current.id]
end

-- Sets one parameter from raw input (text, boolean, ...). Returns the value that was actually stored.
function Controller.setParam(self: any, key: string, raw: any): any
	local def = self.current
	local values = self.values[def.id]
	local coerced = Registry.coerce(def, { [key] = raw }, values)
	values[key] = coerced[key]
	changed(self)
	return values[key]
end

function Controller.input(self: any): any
	return self.inputs[self.current.id]
end

function Controller.addPoint(self: any, p: any): boolean
	local ok = self:input():add(p)
	changed(self)
	return ok
end

function Controller.undoPoint(self: any): boolean
	local ok = self:input():undo()
	changed(self)
	return ok
end

function Controller.clearInput(self: any)
	self:input():clear()
	changed(self)
end

function Controller.canGenerate(self: any): (boolean, string)
	if self.busy then
		return false, "Läuft noch: bitte warten"
	end
	if self.current == nil then
		return false, "Kein Modul geladen"
	end
	local input = self:input()
	if not input:isReady() then
		return false, input:describe()
	end
	return true, ""
end

local function step(self: any, name: string, fn: () -> any): (boolean, any)
	local history = self.services.history
	local token = if history then history.begin(name) else nil
	local ok, result = pcall(fn)
	if history then
		history.finish(token, ok)
	end
	return ok, result
end

-- Plans and applies the current module with its parameters and input. Returns (ok, message).
function Controller.generate(self: any): (boolean, string)
	local can, why = self:canGenerate()
	if not can then
		setStatus(self, why)
		return false, why
	end
	local def: Registry.Module = self.current
	local params = Registry.coerce(def, self.values[def.id], nil)
	local input = self:input():value()
	local services = self.services
	-- a fresh ground sampler per run: its cache must not outlive the terrain it read
	local sample = if services.newSampler then services.newSampler() else services.sampleHeight
	-- apply() and remove() yield (terrain chunks, asset loading): a second click must not start another run meanwhile
	self.busy = true
	local before = services.sampleHeight
	services.sampleHeight = sample -- apply() may sample the ground too (door steps etc.)
	changed(self)
	local ok, result = step(self, def.title, function()
		local plan = def.plan(params, input, sample)
		return def.apply(plan, services)
	end)
	services.sampleHeight = before
	self.busy = false
	if not ok then
		local msg = def.title .. ": " .. tostring(result)
		setStatus(self, msg)
		return false, msg
	end
	local summary = if type(result) == "table" and type(result.summary) == "string"
		then result.summary
		else "erzeugt"
	-- optional record.notes (list of strings, e.g. placeholder reasons) are shown under the summary
	if type(result) == "table" and type(result.notes) == "table" then
		local lines = {}
		for i, note in result.notes do
			if i > 6 then
				table.insert(lines, ("… und %d weitere Hinweise"):format(#result.notes - 6))
				break
			end
			table.insert(lines, "- " .. tostring(note))
		end
		if #lines > 0 then
			summary ..= "\n" .. table.concat(lines, "\n")
		end
	end
	table.insert(self.stack, { id = def.id, title = def.title, record = result, summary = summary })
	local msg = def.title .. ": " .. summary
	setStatus(self, msg)
	return true, msg
end

function Controller.canRemove(self: any): boolean
	return #self.stack > 0 and not self.busy
end

-- Removes the most recently generated thing (any module), without touching terrain that existed before.
function Controller.removeLast(self: any): (boolean, string)
	local entry = self.stack[#self.stack]
	if entry == nil then
		setStatus(self, "Nichts zu entfernen")
		return false, "Nichts zu entfernen"
	end
	if self.busy then
		setStatus(self, "Läuft noch: bitte warten")
		return false, "Läuft noch: bitte warten"
	end
	local def = self.byId[entry.id]
	self.busy = true
	changed(self)
	local ok, result = step(self, entry.title .. " entfernen", function()
		return def.remove(entry.record, self.services)
	end)
	self.busy = false
	if not ok then
		local msg = entry.title .. " entfernen fehlgeschlagen: " .. tostring(result)
		setStatus(self, msg)
		return false, msg
	end
	table.remove(self.stack)
	local detail = ""
	if type(result) == "table" and type(result.summary) == "string" then
		detail = " (" .. result.summary .. ")"
	end
	local msg = entry.title .. " entfernt" .. detail
	setStatus(self, msg)
	return true, msg
end

return Controller
