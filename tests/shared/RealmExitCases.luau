--!strict
-- Tests for src/server/RealmExit.luau (pure; fake clock and ports).
type Case = { name: string, run: (any) -> () }

local P = "player"

local function newWorld(module: any): any
	local w: any = { t = 0, log = {}, loaded = true, returning = false, run = false, abortCode = nil }
	local function log(text: string)
		table.insert(w.log, text)
	end
	w.exit = module.new({
		now = function(): number
			return w.t
		end,
		isLoaded = function(): boolean
			return w.loaded
		end,
		isReturning = function(): boolean
			return w.returning
		end,
		hasRun = function(): boolean
			return w.run
		end,
		requestAbort = function(): any
			log("abort")
			return { ok = w.abortCode == nil, code = w.abortCode }
		end,
		cancelAbort = function()
			log("cancel")
		end,
		goHome = function()
			log("home")
		end,
		refused = function(_player: any, code: string)
			log("refused " .. code)
		end,
	}, 1)
	-- One intent after the rate limit has passed; returns what happened.
	function w.send(intent: any): string
		w.t += 1
		table.clear(w.log)
		w.exit.handle(P, intent)
		return table.concat(w.log, ",")
	end
	return w
end

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local cases: { Case } = {
	{
		name = "realmexit: only the two known intents do anything",
		run = function(m)
			local w = newWorld(m)
			for _, bad in ipairs({ "Start", "", "home", 1, true, {}, { "start" }, 0 / 0 } :: { any }) do
				eq(w.send(bad), "", "ignored " .. tostring(bad))
			end
			eq(w.send(nil), "", "ignored nil")
		end,
	},
	{
		name = "realmexit: an active run is aborted, without one the player goes home",
		run = function(m)
			local w = newWorld(m)
			eq(w.send("start"), "home", "no run")
			w.run = true
			eq(w.send("start"), "abort", "run")
			w.abortCode = "in_combat"
			eq(w.send("start"), "abort,refused in_combat", "the refusal is shown")
			eq(w.send("cancel"), "cancel", "cancel")
		end,
	},
	{
		name = "realmexit: nothing before the load state is Ready and nothing twice on the way home",
		run = function(m)
			local w = newWorld(m)
			w.loaded = false
			eq(w.send("start"), "refused not_loaded", "loading")
			w.run = true
			eq(w.send("start"), "refused not_loaded", "loading, whatever the run says")
			w.loaded, w.returning = true, true
			eq(w.send("start"), "refused returning", "already on the way")
		end,
	},
	{
		name = "realmexit: the rate limit drops a repeat but never the cancel after a start",
		run = function(m)
			local w = newWorld(m)
			w.run = true
			w.t = 5
			w.exit.handle(P, "start")
			w.exit.handle(P, "start")
			w.exit.handle(P, "cancel")
			w.exit.handle(P, "cancel")
			w.exit.handle("other", "start")
			eq(table.concat(w.log, ","), "abort,cancel,abort", "one per kind and player")
			w.t = 5.9
			w.exit.handle(P, "start")
			eq(#w.log, 3, "still limited")
			w.t = 6
			w.exit.handle(P, "start")
			eq(#w.log, 4, "allowed again")
			w.exit.leave(P)
			w.exit.handle(P, "start")
			eq(#w.log, 5, "a leave forgets the player")
		end,
	},
}

return cases
