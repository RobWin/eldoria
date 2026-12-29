--!strict
--[[
	Eldoria - JournalProfilePort (UNWIRED; issue #12, task T04).

	The port that the transaction journal expects, for ONE held profile session of the adopted store
	module (contract: header of the journal and docs/evaluation/TRANSACTION-SPEC.md 7.3). Everything is
	injected; this file uses no engine service and loads nothing. No server code uses it, the store
	module is never started and saves stay OFF. This port cannot keep saves off: a started store module
	auto-saves and releases profiles by itself, without asking canSave. Only not starting it does.

	new({ profile, readRecord, loadState, canSave, isClosing, isCritical }) -> port
	  profile      the held session: Data, Key, SessionLoadCount, Session {PlaceId, JobId},
	               IsActive(), Save()
	  readRecord   (key) -> record, nil | nil, errorText. One uncached read of the raw stored record,
	               queued behind the pending saves of the key. nil, nil = the key is empty. May yield.
	  loadState    () -> string    the load gate's state
	  canSave      () -> boolean   the load gate's answer
	  isClosing    () -> boolean   the store module is shutting down
	  isCritical   () -> boolean   the store module is in its critical state

	Failure classes of a read. shutdown: closing, codes 401 and 402. budget-exhausted: 301 to 306.
	retryable: 502 and everything unknown. non-retryable: 1xx, 403, an empty key, a corrupt record.
	outage: the critical state, which overrides retryable only. A failure is never a fence.

	UNVERIFIED: the code is taken from a three-digit number at the START of the error text. The text
	that Roblox really raises has not been checked in Studio. A code in another place is classed as
	retryable.

	Mock mode (the store module keeps the records in server memory) requires canSave false: otherwise
	confirm reports durability that does not exist. The port cannot detect this; the wiring must.

	Size and shape before a save: the port checks neither. The store module runs its injected pre-save
	guard on every save; a refused save stores no data, so confirm does not report it. The port is not
	told about a refusal. Open: the wiring has to inject the envelope's checkSave as that guard.
]]

local JournalProfilePort = {}

local function isInt(value: any): boolean
	return type(value) == "number" and math.floor(value) == value and math.abs(value) <= 2 ^ 52
end

local function classOfError(message: any): string
	local code = if type(message) == "string"
		then tonumber(string.match(message, "^%s*(%d%d%d)%f[%D]"))
		else nil
	if code == nil then
		return "retryable"
	elseif code == 401 or code == 402 then
		return "shutdown"
	elseif code >= 301 and code <= 306 then
		return "budget-exhausted"
	elseif code == 403 or (code >= 100 and code <= 199) then
		return "non-retryable"
	end
	return "retryable"
end

local function failure(class: string): any
	return { ok = false, class = class }
end

function JournalProfilePort.new(deps: any): any
	local profile, readRecord = deps.profile, deps.readRecord
	local loadState, canSave = deps.loadState, deps.canSave
	local isClosing, isCritical = deps.isClosing, deps.isCritical
	assert(type(profile) == "table", "profile is required")
	for _, name in ipairs({ "readRecord", "loadState", "canSave", "isClosing", "isCritical" }) do
		assert(type(deps[name]) == "function", name .. " is required")
	end

	-- Anything but a plain "false" counts as closing.
	local function closing(): boolean
		return isClosing() ~= false
	end

	local function failedCall(message: any): any
		if closing() then
			return failure("shutdown")
		end
		local class = classOfError(message)
		if class == "retryable" and isCritical() == true then
			class = "outage"
		end
		return failure(class)
	end

	local port = {}

	function port.loadState(): any
		return loadState()
	end

	function port.canSave(): any
		return canSave()
	end

	function port.isActive(): boolean
		return profile:IsActive() == true
	end

	function port.heldEpoch(): number
		local count = profile.SessionLoadCount
		assert(isInt(count) and count >= 1, "no session load count")
		return count
	end

	-- Never cached: the holder may replace the table.
	function port.data(): any
		return profile.Data
	end

	-- The journal counts every call that does not raise as "save requested", and an inactive session
	-- only warns on Save(), so every doubt raises here.
	function port.requestSave()
		assert(canSave() == true, "cannot save")
		assert(not closing(), "closing")
		assert(profile:IsActive() == true, "session is not active")
		assert(type(profile.Data) == "table", "no data")
		profile:Save()
	end

	function port.readUncached(): any
		if closing() then
			return failure("shutdown")
		end
		local called, record, message = pcall(readRecord, profile.Key)
		if not called then
			return failedCall(record) -- the raised error
		end
		if message ~= nil then
			return failedCall(message)
		end
		if type(record) ~= "table" then
			return failure("non-retryable") -- empty key or corrupt record
		end
		local data, meta = record.Data, record.MetaData
		if type(data) ~= "table" or type(meta) ~= "table" or not isInt(meta.SessionLoadCount) then
			return failure("non-retryable")
		end
		local owner, session = meta.ActiveSession, profile.Session
		if (owner ~= nil and type(owner) ~= "table") or type(session) ~= "table" then
			return failure("non-retryable")
		end
		return {
			ok = true,
			data = data,
			sessionLoadCount = meta.SessionLoadCount,
			-- No ActiveSession: the record was released, this session does not own it.
			ownerMatches = owner ~= nil and owner[1] == session.PlaceId and owner[2] == session.JobId,
		}
	end

	return table.freeze(port)
end

return JournalProfilePort
