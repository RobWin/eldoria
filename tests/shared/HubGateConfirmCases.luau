--!strict
-- Hub gate departure confirmation (TravelRules.confirmStep, fake clock) plus the HubGates wiring guard.
-- Subject: { rules (TravelRules), loc (Loc), read }.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(message .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local cases: { Case } = {
	{
		name = "hub gate: a departure needs a second trigger on the same gate within the expiry",
		run = function(s)
			local T = s.rules
			local pending: any = {}
			local p, q = { name = "p" }, { name = "q" }
			eq(T.confirmStep(pending, p, "gateA", 0), "ask", "first trigger asks")
			eq(T.confirmStep(pending, p, "gateA", 3), "depart", "second trigger departs")
			eq(T.confirmStep(pending, p, "gateA", 4), "ask", "one-shot: the next trigger asks again")
			eq(T.confirmStep(pending, p, "gateA", 4 + T.CONFIRM_SECONDS + 0.1), "ask", "expired: asks again")
			eq(T.confirmStep(pending, p, "gateB", 13), "ask", "another gate asks")
			eq(T.confirmStep(pending, p, "gateA", 14), "ask", "the gate switch dropped the first request")
			eq(T.confirmStep(pending, q, "gateA", 14), "ask", "per player")
			eq(T.confirmStep(pending, p, "gateA", 15), "depart", "p confirms, q still pending")
			T.clearConfirm(pending, q)
			eq(T.confirmStep(pending, q, "gateA", 15), "ask", "cleared on leave")
			eq(T.CONFIRM_SECONDS, 8, "expiry")
			-- The text a player reads, in both languages: it names what travels.
			for language, words in
				pairs({ ["en-us"] = { "stash", "gear" }, ["de-de"] = { "Gepäck", "Ausrüstung" } } :: any)
			do
				local text, unknown = s.loc.resolve(T.CONFIRM_MESSAGE, language)
				check(unknown == nil, "the confirmation is a catalog key")
				for _, word in ipairs(words) do
					check(string.find(text, word, 1, true), language .. ": the message names " .. word)
				end
				check(string.find(text, tostring(T.CONFIRM_SECONDS), 1, true), language .. ": the expiry")
			end
		end,
	},
	{
		name = "hub gate wiring: checks, then confirmation, then departure; cleared on leave; no new remote",
		run = function(s)
			local gates = s.read("src/server/HubGates.luau")
			local checkAt = string.find(gates, "TravelRules.departureRefusal(", 1, true)
			local confirmAt = string.find(gates, "TravelRules.confirmStep(", 1, true)
			local departAt = string.find(gates, "transit.depart(", 1, true)
			check(checkAt and confirmAt and departAt, "steps present")
			check(
				(checkAt :: number) < (confirmAt :: number) and (confirmAt :: number) < (departAt :: number),
				"order"
			)
			check(string.find(gates, "Players.PlayerRemoving:Connect", 1, true), "cleared on leave")
			check(not string.find(gates, "RemoteEvent", 1, true), "no new remote")
		end,
	},
}

return cases
