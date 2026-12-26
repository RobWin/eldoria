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
