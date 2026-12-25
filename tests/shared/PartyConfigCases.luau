--!strict
-- Tests for Eldoria.PartyConfig (pure defaults, validation, majority rule). Subject: { config, read }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "party config: defaults are the epic #162 recommendations and resolve(nil) returns a copy",
		run = function(s)
			local c, problems = s.config.resolve(nil)
			assert(#problems == 0, "no problems")
			assert(
				c.partySize == 3 and c.fillDefault == true and c.minMembersToDeploy == 1,
				"size, fill, minimum"
			)
			assert(
				c.rejoinWindowSeconds == 300 and c.voteTimeoutSeconds == 30 and c.kickCooldownSeconds == 600,
				"timings"
			)
			assert(c.leaderUnilateralKick == false and c.leaderVoluntaryTransfer == true, "leader powers")
			assert(
				c.inviteFriends
					and c.importRobloxParty
					and c.joinCode
					and c.joinCodeSeconds == 600
					and c.pingIntervalSeconds == 2
					and c.pingLifetimeSeconds == 300,
				"invite paths"
			)
			assert(
				c.markRangeStuds == 120 and c.markIntervalSeconds == 0.5 and c.markLifetimeSeconds == 600,
				"enemy marks"
			)
			c.partySize = 1
			assert(s.config.DEFAULTS.partySize == 3, "mutating the result must not change the defaults")
		end,
	},
	{
		name = "party config: valid overrides apply, invalid ones fall back per key and are reported",
		run = function(s)
			local c, problems =
				s.config.resolve({ partySize = 4, fillDefault = false, rejoinWindowSeconds = 120 })
			assert(
				#problems == 0
					and c.partySize == 4
					and c.fillDefault == false
					and c.rejoinWindowSeconds == 120,
				"applied"
			)
			c, problems = s.config.resolve({
				partySize = 2.5,
				voteTimeoutSeconds = 0 / 0,
				kickCooldownSeconds = -1,
				fillDefault = "yes",
				joinCodeSeconds = math.huge,
				bogus = 1,
				readyCountdownSeconds = 10,
			})
			assert(
				c.partySize == 3 and c.voteTimeoutSeconds == 30 and c.kickCooldownSeconds == 600,
				"fallbacks"
			)
			assert(not not c.fillDefault and c.joinCodeSeconds == 600, "fallbacks 2")
			assert(c.readyCountdownSeconds == 10, "valid key next to bad ones still applies")
			assert(#problems == 6, "six problems reported, got " .. #problems)
			local _, p2 = s.config.resolve("nope")
			assert(p2[1] == "overrides_not_a_table", "non-table overrides")
		end,
	},
	{
		name = "party config: minMembersToDeploy cannot exceed partySize; majority is more than half",
		run = function(s)
			local c, problems = s.config.resolve({ partySize = 2, minMembersToDeploy = 4 })
			assert(c.minMembersToDeploy == 2 and #problems == 1, "clamped and reported")
			local m = s.config.majority
			assert(
				m(1) == 1 and m(2) == 2 and m(3) == 2 and m(4) == 3 and m(0) == 1,
				"majority of 1..4 voters"
			)
		end,
	},
	{
		name = "party config guard: the party server takes the size from the config, not a literal",
		run = function(s)
			local server = s.read("src/server/NavigationPartyServer.server.luau")
			assert(string.find(server, "PartyConfig", 1, true) ~= nil, "server requires PartyConfig")
			assert(string.find(server, "maxSize = config.partySize", 1, true) ~= nil, "size from the config")
		end,
	},
}

return cases
