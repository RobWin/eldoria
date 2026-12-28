-- Catalog of player-facing texts (issue #202): English and German for every key, the fallbacks, and that
-- every key the sources use exists.
local SOURCES = {
	"src/server/ExpeditionWorld.luau",
	"src/client/EldoriaExpedition.client.luau",
	"src/client/EldoriaRaceUI.client.luau",
	"src/client/EldoriaHitFeedback.client.luau",
	"src/client/EldoriaRealmExit.client.luau",
	"src/server/LootContainerService.luau",
	"src/server/RealmReturn.luau",
	"src/server/TravelRules.luau",
}
local PREFIXES = {
	run = true,
	cancel = true,
	refusal = true,
	hud = true,
	race = true,
	msg = true,
	combat = true,
	exit = true,
	loot = true,
	travel = true,
}

local function placeholders(text: string): string
	local names = {}
	for name in string.gmatch(text, "{(%a+)}") do
		table.insert(names, name)
	end
	table.sort(names)
	return table.concat(names, ",")
end

local cases = {
	{
		name = "loc: every catalog key has English and German with the same placeholders",
		run = function(s)
			for key, entry in pairs(s.loc.CATALOG) do
				assert(type(entry.en) == "string" and entry.en ~= "", key .. " en")
				assert(type(entry.de) == "string" and entry.de ~= "", key .. " de")
				assert(placeholders(entry.en) == placeholders(entry.de), key .. " placeholders")
			end
		end,
	},
	{
		name = "loc: locale choice, values filled by name, nested reasons and fallbacks",
		run = function(s)
			local L = s.loc
			assert(L.language("de-de") == "de" and L.language("DE") == "de", "German")
			assert(
				L.language("en-us") == "en" and L.language("fr-fr") == "en" and L.language(nil) == "en",
				"else"
			)
			assert(
				L.format("look.race_chosen", { name = "Elf" }, "en-us")
					== "You are now: Elf! To change your look, press K, then Look.",
				"value by name"
			)
			local message = { key = "run.abort_cancelled", args = { reason = { key = "cancel.damage" } } }
			assert(L.resolve(message, "de-de") == "Abbruch gestoppt: Du wurdest getroffen", "nested")
			assert(L.resolve("plain text", "de-de") == "plain text", "a string passes through")
			local text, unknown = L.resolve({ key = "run.nope" }, "de-de")
			assert(text == "(Meldung nicht verfügbar)" and unknown == "run.nope", "unknown key")
			assert(select(2, L.resolve(5, "en-us")) ~= nil, "bad shape is reported")
			L.CATALOG["test.only_english"] = { en = "Only English" }
			assert(L.format("test.only_english", nil, "de-de") == "Only English", "missing German")
			L.CATALOG["test.only_english"] = nil
		end,
	},
	{
		name = "loc: every key used in the sources exists; run texts are keys",
		run = function(s)
			local used = 0
			for _, path in ipairs(SOURCES) do
				for key in string.gmatch(s.read(path), '"([%a]+%.[%a_]+)"') do
					if PREFIXES[string.match(key, "^%a+") :: string] then
						assert(s.loc.CATALOG[key] ~= nil, path .. ": " .. key)
						used += 1
					end
				end
			end
			assert(used > 70, "the scan found the keys, got " .. used)
			for _, raceId in ipairs({ "Elf", "Human", "Dwarf", "Orc" }) do
				assert(s.loc.CATALOG["race." .. raceId .. ".name"], raceId .. " name")
				assert(s.loc.CATALOG["race." .. raceId .. ".description"], raceId .. " description")
			end
			-- The scan above only sees two-segment literals; the travel rules are checked by value.
			for code, message in pairs(s.travel.MESSAGES) do
				assert(s.loc.CATALOG[message.key] ~= nil, "travel message " .. code .. ": " .. message.key)
				assert(s.loc.format(message.key, message.args, "de-de") ~= nil, code .. " de")
			end
			for _, code in ipairs({
				"no_destination",
				"not_loaded",
				"dead",
				"out_of_range",
				"no_race",
				"not_removed",
				"travelling",
				"arriving",
				"busy",
				"cooldown",
				"studio",
				"not_ready",
				"invalid",
			}) do
				assert(s.travel.MESSAGES[code] ~= nil, "message for " .. code)
			end
			for _, message in ipairs({ s.travel.CONFIRM_MESSAGE, s.travel.FALLBACK_MESSAGE }) do
				assert(s.loc.CATALOG[message.key] ~= nil, "travel message " .. message.key)
			end
			assert(s.loc.CATALOG["travel.returning"] and s.loc.CATALOG["travel.no_way_back"], "realm return")
			assert(s.loc.CATALOG["loot.found"], "loot")
			local world = s.read("src/server/ExpeditionWorld.luau")
			assert(not string.find(world, "Extraction cancelled: ", 1, true), "no English sentence sent")
			assert(not string.find(world, "Run started", 1, true), "no English sentence sent")
			local exit = s.read("src/client/EldoriaRealmExit.client.luau")
			exit = string.sub(exit, string.find(exit, "]]", 1, true) :: number) -- after the header comment
			for _, sentence in ipairs({
				"Leave the realm",
				"Abort run",
				"Return to hub",
				"Cancel [H]",
			}) do
				assert(
					not string.find(exit, '"' .. sentence .. '"', 1, true),
					"no English literal: " .. sentence
				)
			end
			assert(not string.find(s.read("src/server/RealmReturn.luau"), '"Returning', 1, true), "key sent")
			assert(not string.find(s.read("src/server/HubGates.luau"), '"Not possible', 1, true), "key sent")
		end,
	},
}

return cases
