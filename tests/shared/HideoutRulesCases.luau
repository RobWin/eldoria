--!strict
-- Tests for the hideout server decisions (HideoutRules): purchase gate, goto sequence, stash prompt.
-- Subject: { rules = HideoutRules module, read = fs.readFile }.
type Case = { name: string, run: (any) -> () }

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local cases: { Case } = {}

local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "HideoutRules: " .. name, run = run })
end

add("purchase gate: hub or sandbox with a settlement chest, live and in Studio", function(ctx)
	local r = ctx.rules
	eq(r.canPurchase({ role = "hub", settlementChest = true }), true, "hub")
	eq(r.canPurchase({ role = "sandbox", settlementChest = true }), true, "sandbox")
	eq(r.canPurchase({ role = "realm", settlementChest = true }), false, "realm")
	eq(r.canPurchase({ role = "hub", settlementChest = false }), false, "no chest")
	eq(r.canPurchase({ role = "hub" }), false, "chest flag absent")
	eq(r.canPurchase(nil), false, "no boot")
	local wiring = ctx.read("src/server/EldoriaSettlement.server.luau")
	assert(not string.find(wiring, "MarketplaceService", 1, true), "no Robux path")
end)

add("fallback plots: Studio when none fits, live only in a hub without any HomePlot", function(ctx)
	local use = ctx.rules.useFallbackPlots
	local hub, sandbox = { role = "hub" }, { role = "sandbox" }
	eq(use(hub, false, 0, 0), true, "live hub without plots")
	eq(use(hub, false, 3, 0), false, "live hub whose plots are too small keeps its answer: no plot")
	eq(use(hub, false, 3, 2), false, "live hub with plots")
	eq(use(sandbox, false, 0, 0), false, "live sandbox")
	eq(use({ role = "realm" }, false, 0, 0), false, "realm")
	eq(use(nil, false, 0, 0), false, "no boot")
	eq(use(sandbox, true, 0, 0), true, "Studio sandbox")
	eq(use(hub, true, 3, 0), true, "Studio, none fits")
	eq(use(hub, true, 3, 1), false, "Studio with a plot")
	local wiring = ctx.read("src/server/EldoriaSettlement.server.luau")
	assert(
		string.find(
			wiring,
			"HideoutRules.useFallbackPlots(placeBoot, RunService:IsStudio(), #parts, #picked)",
			1,
			true
		),
		"the wiring asks the rule"
	)
end)

add("stash prompt: owner, standing, in range", function(ctx)
	local r = ctx.rules
	local owner = {}
	local function use(patch)
		local info = { user = owner, owner = owner, standing = true, distance = 5, maxDistance = 14 }
		for k, v in pairs(patch) do
			info[k] = v
		end
		return r.canUseStash(info)
	end
	eq(use({}), true, "owner in range")
	eq(use({ distance = 14 }), true, "edge")
	eq(use({ user = {} }), false, "other player")
	eq(use({ standing = false }), false, "building replaced")
	eq(use({ distance = 14.5 }), false, "too far")
	eq(use({ distance = false }), false, "no root part")
	eq(use({ distance = 0 / 0 }), false, "NaN")
	eq(r.canUseStash(nil), false, "nothing")
end)

-- A fake world for the goto sequence.
local function world(rules)
	local w = {
		time = 0,
		alive = true,
		plot = true,
		travelling = false,
		landing = { at = 1 } :: any,
		moved = {},
		refused = 0,
		streamed = 0,
		onStream = nil :: any,
	}
	w.go = rules.newGoto({
		interval = 3,
		clock = function()
			return w.time
		end,
		alive = function()
			return w.alive
		end,
		hasPlot = function()
			return w.plot
		end,
		travelling = function()
			return w.travelling
		end,
		landing = function()
			return w.landing
		end,
		stream = function()
			w.streamed += 1
			if w.onStream then
				w.onStream()
			end
		end,
		teleport = function(_, landing)
			table.insert(w.moved, landing)
		end,
		refuse = function()
			w.refused += 1
		end,
	})
	return w
end

add("goto: moves after streaming and rate limits", function(ctx)
	local w, p = world(ctx.rules), {}
	eq(w.go.request(p), "moved", "first")
	eq(#w.moved, 1, "moved once")
	eq(w.streamed, 1, "streamed")
	w.time = 2
	eq(w.go.request(p), "rate-limited", "inside interval")
	w.time = 3
	eq(w.go.request(p), "moved", "after interval")
	w.go.forget(p)
	eq(w.go.request(p), "moved", "forgotten player starts fresh")
end)

add("goto: refused without plot, dead or travelling", function(ctx)
	for _, key in ipairs({ "plot", "alive", "travelling" }) do
		local w, p = world(ctx.rules), {}
		w[key] = not w[key]
		eq(w.go.request(p), "refused", key)
		eq(w.refused, 1, key .. " told")
		eq(w.streamed, 0, key .. " no streaming")
		eq(#w.moved, 0, key .. " not moved")
	end
	local w = world(ctx.rules)
	w.landing = nil
	eq(w.go.request({}), "no-landing", "no landing point")
end)

add("goto: state is read again after streaming", function(ctx)
	local cases2: { { name: string, apply: (any) -> () } } = {
		{
			name = "plot lost",
			apply = function(w)
				w.plot = false
			end,
		},
		{
			name = "died",
			apply = function(w)
				w.alive = false
			end,
		},
		{
			name = "travel started",
			apply = function(w)
				w.travelling = true
			end,
		},
		{
			name = "landing gone",
			apply = function(w)
				w.landing = nil
			end,
		},
	}
	for _, c in ipairs(cases2) do
		local w, p = world(ctx.rules), {}
		w.onStream = function()
			c.apply(w)
		end
		eq(w.go.request(p), "stale", c.name)
		eq(#w.moved, 0, c.name .. ": not moved")
	end
	-- the new landing point is used when it changed while streaming
	local w, p = world(ctx.rules), {}
	local fresh = { at = 2 }
	w.onStream = function()
		w.landing = fresh
	end
	eq(w.go.request(p), "moved", "moved")
	eq(w.moved[1], fresh, "fresh landing used")
end)

add("goto: a failing stream does not block the move or the next use", function(ctx)
	local w, p = world(ctx.rules), {}
	w.onStream = function()
		error("stream failed")
	end
	eq(w.go.request(p), "moved", "moved anyway")
	w.onStream = nil
	w.time = 10
	eq(w.go.request(p), "moved", "not stuck busy")
end)

-- A fake world for the arrival: the real goto rules (silent path) under the arrival.
local function arrivalWorld(rules)
	local w = {
		time = 0,
		alive = true,
		plot = false,
		stage = "campfire" :: any,
		travelling = false,
		pos = 0,
		char = nil :: any,
		moved = 0,
		notices = 0,
		streamed = 0,
		refused = 0,
		timers = {} :: { any },
		onStream = nil :: any,
	}
	local go = rules.newGoto({
		interval = 3,
		clock = function()
			return w.time
		end,
		alive = function()
			return w.alive
		end,
		hasPlot = function()
			return w.plot
		end,
		travelling = function()
			return w.travelling
		end,
		landing = function()
			return { at = 1 }
		end,
		stream = function()
			w.streamed += 1
			if w.onStream then
				w.onStream()
			end
		end,
		teleport = function()
			w.moved += 1
		end,
		refuse = function()
			w.refused += 1
		end,
	})
	w.arrival = rules.newArrival({
		clock = function()
			return w.time
		end,
		window = 60,
		alive = function()
			return w.alive
		end,
		travelling = function()
			return w.travelling
		end,
		position = function()
			return w.pos
		end,
		character = function()
			return w.char
		end,
		walked = function(_, origin)
			return math.abs(w.pos - origin) > 30
		end,
		stage = function()
			return w.stage
		end,
		hasPlot = function()
			return w.plot
		end,
		go = function(player, guard)
			return go.silent(player, guard)
		end,
		noHideout = function()
			w.notices += 1
		end,
		spawn = function(fn)
			fn()
		end,
		delay = function(seconds, fn)
			local timer = { at = w.time + seconds, fn = fn, live = true }
			table.insert(w.timers, timer)
			return function()
				timer.live = false
			end
		end,
	})
	return w
end

local function advance(w, to)
	w.time = to
	for _, timer: any in ipairs(w.timers) do
		if timer.live and timer.at <= to then
			timer.live = false
			timer.fn()
		end
	end
end

add("arrival: import first, plot later; the move happens once", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.arrival.arm(p)
	eq(w.arrival.poke(p), "waiting", "no character yet")
	w.arrival.characterReady(p)
	eq(w.arrival.poke(p), "waiting", "no plot yet")
	advance(w, 15)
	w.plot = true
	eq(w.arrival.poke(p), "going", "plot arrived")
	eq(w.moved, 1, "moved")
	eq(w.refused, 0, "no refusal notice")
	eq(w.arrival.armed(p), false, "spent")
	eq(w.arrival.poke(p), "idle", "second poke does nothing")
	w.arrival.arm(p)
	w.arrival.characterReady(p)
	w.arrival.poke(p)
	eq(w.moved, 2, "only a new import arms it again")
end)

add("arrival: plot first, import later (the character is ready and the plot exists)", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.plot = true
	eq(w.arrival.poke(p), "idle", "nothing armed: no move")
	w.arrival.arm(p)
	w.arrival.characterReady(p)
	eq(w.arrival.poke(p), "going", "armed and ready")
	eq(w.moved, 1, "moved")
end)

add("arrival: an import buffered before the character exists waits for it", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.plot = true
	w.arrival.arm(p)
	eq(w.arrival.poke(p), "waiting", "no character")
	eq(w.moved, 0, "not moved")
	advance(w, 20)
	w.arrival.characterReady(p) -- the window starts here, not at the import
	eq(w.arrival.poke(p), "going", "inside the window")
end)

add("arrival: armed in the respawn gap, then the new character is ready", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.plot = true
	w.char = "old"
	w.arrival.characterReady(p)
	w.char, w.pos = "new", 500 -- respawned far from the old origin, not ready yet
	w.arrival.arm(p)
	eq(w.arrival.armed(p), true, "armed despite the old record")
	eq(w.arrival.poke(p), "waiting", "old record is not used")
	w.arrival.characterReady(p)
	eq(w.arrival.poke(p), "going", "new character ready")
	eq(w.moved, 1, "moved")
end)

-- A fake player/character for awaitPlaced: drive it by hand.
local function placedWorld(rules)
	local w = {
		parented = false,
		current = true,
		alive = true,
		pos = 0,
		deferred = {} :: { any },
		onParented = nil :: any,
		onGone = nil :: any,
		live = 0,
		timer = nil :: any,
		warned = 0,
		readyCount = 0,
		origin = nil :: any,
	}
	function w.start()
		rules.awaitPlaced({
			parented = function()
				return w.parented
			end,
			onParented = function(fn)
				w.onParented = fn
				w.live += 1
				return function()
					w.onParented = nil
					w.live -= 1
				end
			end,
			current = function()
				return w.current
			end,
			onGone = function(fn)
				w.onGone = fn
				w.live += 1
				return function()
					w.onGone = nil
					w.live -= 1
				end
			end,
			defer = function(fn)
				table.insert(w.deferred, fn)
			end,
			ready = function()
				return w.alive
			end,
			delay = function(_, fn)
				w.timer = fn
				w.live += 1
				return function()
					w.timer = nil
					w.live -= 1
				end
			end,
			cap = 60,
			warn = function()
				w.warned += 1
			end,
		}, function()
			w.readyCount += 1
			w.origin = w.pos
		end)
	end
	function w.step()
		local list = w.deferred
		w.deferred = {}
		for _, fn in ipairs(list) do
			fn()
		end
	end
	return w
end

add("awaitPlaced: unparented at CharacterAdded, then placed at the spawn", function(ctx)
	local w = placedWorld(ctx.rules)
	w.start()
	eq(w.readyCount, 0, "not yet")
	w.parented = true
	w.onParented()
	eq(w.readyCount, 0, "waits one step for the spawn placement")
	w.pos = 77 -- the spawn placement
	w.step()
	eq(w.readyCount, 1, "ready once")
	eq(w.origin, 77, "origin is the spawn position")
	eq(w.live, 0, "every connection and the timer are gone")
end)

add("awaitPlaced: already parented, replaced or left, and the cap", function(ctx)
	local w = placedWorld(ctx.rules)
	w.parented = true
	w.start()
	w.step()
	eq(w.readyCount, 1, "already parented")
	eq(w.live, 0, "clean")

	local r = placedWorld(ctx.rules)
	r.start()
	r.current = false
	r.onGone()
	r.parented = true
	eq(r.onParented, nil, "disconnected on replacement")
	eq(r.readyCount, 0, "no record for the replaced character")
	eq(r.live, 0, "clean")

	local s = placedWorld(ctx.rules)
	s.parented = true
	s.start()
	s.current = false -- replaced during the spawn step
	s.step()
	eq(s.readyCount, 0, "recheck after the step")
	eq(s.live, 0, "clean")

	local c = placedWorld(ctx.rules)
	c.start()
	c.timer()
	eq(c.warned, 1, "cap warns")
	eq(c.readyCount, 0, "no arrival")
	eq(c.live, 0, "clean")

	local d = placedWorld(ctx.rules)
	d.current = false
	d.start()
	eq(d.live, 0, "not current from the start")
end)

add("arrival: no hideout gives a notice, disarms, and a later campfire does not move", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.stage = "none"
	w.arrival.arm(p)
	w.arrival.characterReady(p)
	eq(w.arrival.poke(p), "no-hideout", "answer")
	eq(w.notices, 1, "one notice")
	eq(w.arrival.armed(p), false, "disarmed")
	w.stage, w.plot = "campfire", true
	eq(w.arrival.poke(p), "idle", "campfire later")
	eq(w.moved, 0, "no teleport")
	eq(w.notices, 1, "no second notice")
end)

add("arrival: a fresh join (never armed) is not moved", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.plot = true
	w.arrival.characterReady(p)
	eq(w.arrival.poke(p), "idle", "idle")
	eq(w.moved, 0, "not moved")
	eq(w.notices, 0, "no notice")
	local wiring = ctx.read("src/server/EldoriaSettlement.server.luau")
	local _, arms = string.gsub(wiring, "arrival%.arm%(", "")
	eq(arms, 1, "one arm call site")
	local watchAt = string.find(wiring, "local function watch(player)", 1, true) :: number
	local armAt = string.find(wiring, "arrival.arm(", 1, true) :: number
	local importAt = string.find(wiring, "session.import(player, stash, id, extras)", 1, true) :: number
	assert(armAt > importAt, "armed after the import call")
	assert(armAt > watchAt and importAt > watchAt, "armed in the holder import, not in watch")
	local holderAt = string.find(wiring, ".setHolder({", 1, true) :: number
	local createAt = string.find(wiring, "HideoutRules.newArrival(", 1, true) :: number
	assert(createAt < holderAt, "the arrival state exists before the holder is set")
end)

add("arrival: leave, death and departure before the plot cancel it", function(ctx)
	for _, how in ipairs({ "forget", "cancel", "travelling", "dead" }) do
		local w, p = arrivalWorld(ctx.rules), {}
		w.arrival.arm(p)
		w.arrival.characterReady(p)
		if how == "forget" or how == "cancel" then
			w.arrival[how](p)
		elseif how == "travelling" then
			w.travelling = true
		else
			w.alive = false
			w.arrival.cancel(p)
		end
		w.plot = true
		w.alive = true
		w.arrival.poke(p)
		eq(w.moved, 0, how .. ": not moved")
	end
end)

add("arrival: the window ends; the timer expires it without a poke from outside", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.arrival.arm(p)
	w.arrival.characterReady(p)
	advance(w, 70)
	eq(w.arrival.armed(p), false, "expired by the timer")
	w.plot = true
	eq(w.arrival.poke(p), "idle", "late plot")
	eq(w.moved, 0, "not moved")
	-- without the timer a poke after the window also expires it
	local w2, p2 = arrivalWorld(ctx.rules), {}
	w2.arrival.arm(p2)
	w2.arrival.characterReady(p2)
	w2.time = 61
	w2.plot = true
	eq(w2.arrival.poke(p2), "expired", "poke after the window")
	eq(w2.moved, 0, "not moved")
end)

add("arrival: a player who walked away is not moved, also while streaming", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.arrival.arm(p)
	w.arrival.characterReady(p)
	w.pos = 50
	w.plot = true
	eq(w.arrival.poke(p), "walked", "before")
	eq(w.moved, 0, "not moved")
	local w2, p2 = arrivalWorld(ctx.rules), {}
	w2.plot = true
	w2.arrival.arm(p2)
	w2.arrival.characterReady(p2)
	w2.onStream = function()
		w2.pos = 80
	end
	w2.arrival.poke(p2)
	eq(w2.streamed, 1, "streamed")
	eq(w2.moved, 0, "walked during streaming: not moved")
	local w3, p3 = arrivalWorld(ctx.rules), {}
	w3.plot = true
	w3.arrival.arm(p3)
	w3.arrival.characterReady(p3)
	w3.onStream = function()
		w3.time = 100
	end
	w3.arrival.poke(p3)
	eq(w3.moved, 0, "window ran out during streaming: not moved")
end)

add(
	"arrival: a late arm after a long walk is not moved (the record outlives the unarmed state)",
	function(ctx)
		local w, p = arrivalWorld(ctx.rules), {}
		w.plot = true
		w.arrival.characterReady(p) -- unarmed: only the record is written
		w.pos = 500
		advance(w, 300)
		w.arrival.arm(p)
		eq(w.arrival.armed(p), false, "silently disarmed")
		eq(w.arrival.poke(p), "idle", "idle")
		eq(w.moved, 0, "not moved")
		eq(w.notices, 0, "no notice")
	end
)

add("arrival: a late arm inside the window near the origin moves without a new characterReady", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.plot = true
	w.arrival.characterReady(p)
	advance(w, 20)
	w.pos = 10
	w.arrival.arm(p)
	eq(w.arrival.poke(p), "going", "armed late")
	eq(w.moved, 1, "moved")
end)

add("arrival: ready, death, ready again, late arm after the window is not moved", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.plot = true
	w.arrival.characterReady(p)
	w.arrival.cancel(p)
	advance(w, 50)
	w.arrival.characterReady(p) -- respawn: the window still runs from the first one
	advance(w, 61)
	w.arrival.arm(p)
	eq(w.arrival.armed(p), false, "past the window")
	eq(w.arrival.poke(p), "idle", "idle")
	eq(w.moved, 0, "not moved")
end)

add("arrival: a respawn replaces the origin but not the window", function(ctx)
	local w, p = arrivalWorld(ctx.rules), {}
	w.plot = true
	w.arrival.characterReady(p)
	advance(w, 10)
	w.pos = 400
	w.arrival.characterReady(p) -- new character far away
	w.arrival.arm(p)
	eq(w.arrival.poke(p), "going", "the new origin counts")
	eq(w.moved, 1, "moved")
	local w2, p2 = arrivalWorld(ctx.rules), {}
	w2.plot = true
	w2.arrival.characterReady(p2)
	advance(w2, 59)
	w2.arrival.characterReady(p2)
	advance(w2, 62)
	w2.arrival.arm(p2)
	eq(w2.arrival.armed(p2), false, "window did not restart")
end)

add("arrival: death or a new character during streaming means no move", function(ctx)
	for _, how in ipairs({ "cancel", "characterReady" }) do
		local w, p = arrivalWorld(ctx.rules), {}
		w.plot = true
		w.arrival.arm(p)
		w.arrival.characterReady(p)
		w.onStream = function()
			w.arrival[how](p)
		end
		w.arrival.poke(p)
		eq(w.streamed, 1, how .. ": streamed")
		eq(w.moved, 0, how .. ": not moved")
		eq(w.arrival.armed(p), false, how .. ": disarmed")
	end
end)

add("source pins: watch hooks the existing character and holder.import only arms and pokes", function(ctx)
	local wiring = ctx.read("src/server/EldoriaSettlement.server.luau")
	local watchAt = string.find(wiring, "local function watch(player)", 1, true) :: number
	local holderAt = string.find(wiring, ".setHolder({", 1, true) :: number
	local watchBody = string.sub(wiring, watchAt, holderAt)
	assert(string.find(watchBody, "player.CharacterAdded:Connect", 1, true), "CharacterAdded hooked")
	assert(
		string.find(watchBody, "hookCharacter(player, player.Character)", 1, true),
		"existing character hooked"
	)
	assert(string.find(wiring, "if hooked[player] == character then", 1, true), "repeats ignored")
	local _, hooks = string.gsub(string.sub(wiring, holderAt), "hookCharacter%(", "")
	eq(hooks, 0, "holder.import does not re-hook")
	assert(string.find(wiring, "arrival.arm(player)\n\t\t\t\tarrival.poke(player)", 1, true), "arm then poke")
end)

add("goto.silent: no notice, no rate limit, same checks as the button", function(ctx)
	local w = world(ctx.rules)
	eq(w.go.silent({}), "moved", "moves")
	eq(w.refused, 0, "no notice")
	eq(w.go.request({}), "moved", "the button is not rate limited by it")
	w.plot = false
	eq(w.go.silent({}), "refused", "no plot")
	eq(w.refused, 0, "still no notice")
end)

add("source pins: the arrival reuses the one teleport and the quiet stream is bounded", function(ctx)
	local wiring = ctx.read("src/server/EldoriaSettlement.server.luau")
	local _, teleports = string.gsub(wiring, "teleport = function", "")
	eq(teleports, 1, "one teleport dependency")
	assert(string.find(wiring, "goHome = gotoRules.silent", 1, true), "uses the goto rules")
	assert(string.find(wiring, "task.delay(ARRIVAL_STREAM_TIMEOUT, finish)", 1, true), "stream timeout")
end)

add("source pins: the server scripts call HideoutRules", function(ctx)
	local settlement = ctx.read("src/server/EldoriaSettlement.server.luau")
	assert(string.find(settlement, "HideoutRules", 1, true), "settlement script requires HideoutRules")
	for _, call in ipairs({ "HideoutRules.canPurchase(", "HideoutRules.newGoto(" }) do
		assert(string.find(settlement, call, 1, true), "settlement script calls " .. call)
	end
	local builder = ctx.read("src/server/HideoutBuilder.luau")
	assert(string.find(builder, "HideoutRules.canUseStash(", 1, true), "builder uses canUseStash")
end)

add("source pins: stash caps use the STASH_ constants, not CARRIED_", function(ctx)
	local server = ctx.read("src/server/EldoriaSettlement.server.luau")
	local client = ctx.read("src/client/EldoriaSettlement.client.luau")
	assert(string.find(server, "weapon = Settlement.STASH_WEAPON_CAP", 1, true), "server weapon cap")
	assert(string.find(server, "shield = Settlement.STASH_SHIELD_CAP", 1, true), "server shield cap")
	assert(string.find(client, "{ count = Settlement.STASH_WEAPON_CAP }", 1, true), "client weapon message")
	assert(string.find(client, "{ count = Settlement.STASH_SHIELD_CAP }", 1, true), "client shield message")
	assert(not string.find(server, "Settlement.CARRIED_", 1, true), "server has no CARRIED_ cap")
	assert(not string.find(client, "Settlement.CARRIED_", 1, true), "client has no CARRIED_ cap")
end)
add("source pins: the stash prompt carries its owner and the client hides it for others", function(ctx)
	local builder = ctx.read("src/server/HideoutBuilder.luau")
	assert(
		string.find(builder, "prompt:SetAttribute(HideoutBuilder.OWNER_ATTRIBUTE, player.UserId)", 1, true),
		"owner attribute on the prompt"
	)
	assert(
		string.find(builder, "CollectionService:AddTag(prompt, HideoutBuilder.PROMPT_TAG)", 1, true),
		"tag"
	)
	assert(string.find(builder, "HideoutRules.canUseStash(", 1, true), "server check stays")
	local client = ctx.read("src/client/EldoriaSettlement.client.luau")
	assert(string.find(client, 'STASH_PROMPT_TAG = "EldoriaHideoutStashPrompt"', 1, true), "client tag")
	assert(string.find(client, "== player.UserId", 1, true), "client compares the owner")
	assert(
		string.find(builder, 'PROMPT_TAG = "EldoriaHideoutStashPrompt"', 1, true),
		"same tag on the server"
	)
end)

return cases
