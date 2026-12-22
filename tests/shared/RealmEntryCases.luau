--!strict
-- Tests for src/server/RealmEntry.luau (pure; fake ports, yields are simulated by callbacks that change
-- the world while a port runs).
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local P = "player"

local function newWorld(module: any): any
	local w: any = {
		log = {},
		character = "c1",
		alive = true,
		loaded = true,
		loadFns = {},
		timers = {},
		results = {},
		starts = 0,
		held = {},
		point = { x = 1, y = 2, z = 3 },
		ground = { x = 0, y = 90, z = 0 },
	}
	local function log(text: string)
		table.insert(w.log, text)
	end
	w.entry = module.new({
		hold = function(_player: any, character: any): boolean
			w.held[character] = true
			if w.onHold then
				w.onHold()
			end
			return w.noRoot ~= true
		end,
		release = function(_player: any, character: any)
			w.held[character] = nil
			log("release " .. character)
		end,
		pickPoint = function(): any
			if w.pickError then
				error("pick exploded")
			end
			return w.point
		end,
		groundBelow = function(character: any): any
			expect(w.held[character], "looked up while the character is held")
			return w.ground
		end,
		stream = function(_player: any, _point: any)
			log("stream")
			if w.onStream then
				w.onStream()
			end
		end,
		isCurrent = function(_player: any, character: any): boolean
			return w.character == character and w.alive
		end,
		place = function(_player: any, character: any, point: any)
			w.held[character] = nil
			w.placedAt = point
			log("place " .. character)
		end,
		whenLoaded = function(_player: any, fn: () -> ()): () -> ()
			local slot = { fn = fn, cancelled = false }
			table.insert(w.loadFns, slot)
			if w.loaded then
				fn()
			end
			return function()
				slot.cancelled = true
			end
		end,
		start = function(_player: any): any
			w.starts += 1
			local code = table.remove(w.results, 1)
			log("start")
			return { ok = code == nil, code = code }
		end,
		delay = function(_seconds: number, fn: () -> ()): () -> ()
			local timer = { fn = fn, cancelled = false }
			table.insert(w.timers, timer)
			return function()
				timer.cancelled = true
			end
		end,
		refused = function(_player: any, code: string)
			log("refused " .. code)
		end,
		warn = function(_message: string)
			log("warn")
		end,
	})
	return w
end

local function eq(w: any, expected: string)
	local actual = table.concat(w.log, ",")
	expect(actual == expected, "expected " .. expected .. ", got " .. actual)
end

local cases: { Case } = {
	{
		name = "realmentry: stream first, then place, then start once",
		run = function(m)
			local w = newWorld(m)
			w.entry.enter(P, "c1")
			eq(w, "stream,place c1,start")
			w.entry.inventoryChanged(P)
			expect(w.starts == 1, "a running run is never restarted by inventory changes")
		end,
	},
	{
		name = "realmentry: the run waits for the load gate; a leave cancels the wait",
		run = function(m)
			local w = newWorld(m)
			w.loaded = false
			w.entry.enter(P, "c1")
			eq(w, "stream,place c1")
			w.loadFns[1].fn()
			expect(w.starts == 1)

			local gone = newWorld(m)
			gone.loaded = false
			gone.entry.enter(P, "c1")
			gone.entry.leave(P)
			expect(gone.loadFns[1].cancelled)
			gone.loadFns[1].fn()
			expect(gone.starts == 0, "nothing starts after a leave")
		end,
	},
	{
		name = "realmentry: leave, death or respawn during a yield abandons the flow and frees the character",
		run = function(m)
			for _, port in ipairs({ "onHold", "onStream" }) do
				for _, change in ipairs({
					function(w: any)
						w.entry.leave(P)
					end,
					function(w: any)
						w.alive = false
					end,
					function(w: any)
						w.character = "c2"
					end,
				}) do
					local w = newWorld(m)
					w[port] = function()
						change(w)
					end
					w.entry.enter(P, "c1")
					expect(w.starts == 0 and w.held.c1 == nil, port .. ": abandoned and released")
					expect(not table.find(w.log, "place c1"), port .. ": a stale character is not moved")
				end
			end
		end,
	},
	{
		name = "realmentry: a respawn during the stream request places and starts only the new character",
		run = function(m)
			local w = newWorld(m)
			w.onStream = function()
				w.onStream = nil
				w.character = "c2"
				w.entry.enter(P, "c2")
			end
			w.entry.enter(P, "c1")
			eq(w, "stream,stream,place c2,start,release c1")
		end,
	},
	{
		name = "realmentry: every respawn is placed and started again",
		run = function(m)
			local w = newWorld(m)
			w.entry.enter(P, "c1")
			w.character = "c2"
			w.entry.enter(P, "c2")
			eq(w, "stream,place c1,start,stream,place c2,start")
			expect(w.loadFns[1].cancelled, "the old wait is dropped")
		end,
	},
	{
		name = "realmentry: without a usable zone the character is lifted to its own ground and no run starts",
		run = function(m)
			for _, broken in ipairs({ false, true }) do
				local w = newWorld(m)
				w.point = nil
				w.pickError = broken
				w.entry.enter(P, "c1")
				eq(w, "warn,stream,place c1,refused no_spawn")
				expect(w.placedAt == w.ground and w.held.c1 == nil, "placed on the ground below itself")
				w.entry.inventoryChanged(P)
				expect(w.starts == 0 and #w.loadFns == 0, "no run from such a place")
			end
			local gone = newWorld(m)
			gone.point = nil
			gone.onStream = function()
				gone.character = "c2"
			end
			gone.entry.enter(P, "c1")
			eq(gone, "warn,stream,release c1")
		end,
	},
	{
		name = "realmentry: no ground or root starts no run and leaves nobody anchored",
		run = function(m)
			local w = newWorld(m)
			w.point = nil
			w.ground = nil
			w.entry.enter(P, "c1")
			eq(w, "warn,release c1,refused no_spawn")
			local rootless = newWorld(m)
			rootless.noRoot = true
			rootless.entry.enter(P, "c1")
			eq(rootless, "release c1")
		end,
	},
	{
		name = "realmentry: a failing stream request still places the character",
		run = function(m)
			local w = newWorld(m)
			w.onStream = function()
				error("stream exploded")
			end
			w.entry.enter(P, "c1")
			eq(w, "stream,warn,place c1,start")
		end,
	},
	{
		name = "realmentry: carried items are named once and the run starts when they are gone",
		run = function(m)
			local w = newWorld(m)
			w.results = { "not_empty", "not_empty" }
			w.entry.enter(P, "c1")
			w.entry.inventoryChanged(P)
			w.entry.inventoryChanged(P)
			w.entry.inventoryChanged(P)
			eq(w, "stream,place c1,start,refused not_empty,start,start")
		end,
	},
	{
		name = "realmentry: a cooldown refusal is retried by one timer, dropped on leave",
		run = function(m)
			local w = newWorld(m)
			w.results = { "cooldown" }
			w.entry.enter(P, "c1")
			expect(#w.timers == 1 and w.starts == 1)
			w.timers[1].fn()
			expect(w.starts == 2 and #w.timers == 1)

			local gone = newWorld(m)
			gone.results = { "cooldown" }
			gone.entry.enter(P, "c1")
			gone.entry.leave(P)
			expect(gone.timers[1].cancelled)
			gone.timers[1].fn()
			expect(gone.starts == 1)
		end,
	},
}

return cases
