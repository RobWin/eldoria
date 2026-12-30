--!strict
-- Issue #338 slice 1: the look catalogue (pure), the per-player choice state on the real CooldownGate with a fake
-- clock, and source pins for the client. The server wiring runs in RaceRespawnCases.
-- Subject: { manifests, data, looks, gate, loc, read }.
type Case = { name: string, run: (any) -> () }

local RACES = { "Human", "Elf", "Dwarf", "Orc" }

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function context(overrides: any?): any
	local result: any = {
		ready = true,
		race = "Human",
		alive = true,
		hasTemplates = function(): boolean
			return true
		end,
	}
	for key, value in (overrides or {}) :: any do
		result[key] = value
	end
	return result
end

local function newLooks(s: any): (any, any)
	local clock = { now = 0 }
	local looks = s.looks.new({
		data = s.data,
		gate = s.gate,
		clock = function(): number
			return clock.now
		end,
	})
	return looks, clock
end

local cases: { Case } = {
	{
		name = "look catalogue: unique ids, both languages, only uploaded pieces, frozen",
		run = function(s)
			local ids = s.read("assets/catalog/roblox-asset-ids.md")
			local function translated(key: string)
				local entry = s.loc.CATALOG[key]
				assert(entry and entry.en ~= "" and entry.de ~= "", "missing text " .. key)
			end
			for _, slot in s.data.SLOTS do
				translated("look.slot." .. slot)
				assert(s.data.ATTRIBUTES[slot], "attribute of " .. slot)
			end
			translated("look.button")
			translated("look.title")
			translated("look.race_chosen")
			for _, raceId in RACES do
				local race = s.data.RACES[raceId]
				assert(race and race.hair and race.skin, raceId .. " has hair and skin")
				assert(table.isfrozen(race.hair.options), "frozen")
				for slot, entry in race do
					local seen = {}
					for _, option in entry.options do
						assert(not seen[option.id], raceId .. " " .. slot .. " duplicate " .. option.id)
						seen[option.id] = true
						assert(
							#option.id <= 32 and s.data.option(raceId, slot, option.id) == option,
							"lookup"
						)
						translated(option.locKey)
						for _, piece in option.pieces do
							assert(
								has(ids, "| " .. piece.folder .. "/" .. piece.name .. " |"),
								"not uploaded: " .. piece.folder .. "/" .. piece.name
							)
						end
					end
				end
			end
			assert(s.data.RACES.Elf.face == nil, "elves have no face slot")
			assert(s.data.option("Orc", "nope", "none") == nil, "unknown slot")
		end,
	},
	{
		name = "look catalogue: the first tone and the hair colours are today's, no tone is brighter",
		run = function(s)
			local factory = s.read("src/shared/Eldoria/CreatureFactory.luau")
			for _, raceId in RACES do
				local tones = s.data.RACES[raceId].skin.options
				assert(#tones >= 3 and #tones <= 4, "3-4 tones")
				local r, g, b = string.match(
					factory,
					"\n\t" .. raceId .. " = {%s*Skin = Color3%.fromRGB%((%d+), (%d+), (%d+)%)"
				)
				local default = tones[1].color
				assert(
					default[1] == tonumber(r) and default[2] == tonumber(g) and default[3] == tonumber(b),
					raceId
				)
				for _, option in tones do
					for i = 1, 3 do
						assert(option.color[i] <= default[i], raceId .. " " .. option.id .. " is brighter")
					end
				end
			end
			for id, name in { brown = "Brown", red = "Red", grey = "Gray" } :: any do
				local r, g, b =
					string.match(factory, "\n\t" .. name .. " = Color3%.fromRGB%((%d+), (%d+), (%d+)%)")
				local c = s.data.option("Dwarf", "hair", id).procedural
				assert(
					c[1] == tonumber(r) and c[2] == tonumber(g) and c[3] == tonumber(b),
					"hair colour " .. id
				)
			end
		end,
	},
	{
		name = "PlayerLooks.seed: only catalogue options, only unchosen slots, no cooldown or ready check",
		run = function(s)
			local looks, clock = newLooks(s)
			local player = {}
			assert(looks.select(player, "Human", "hair", "braid", context()), "own choice")
			assert(looks.seed(player, "Human", { hair = "short", skin = "deep", face = "nope", legs = "x" }))
			local stored = looks.get(player, "Human")
			assert(stored.hair == "braid", "the player's own choice wins")
			assert(stored.skin == "deep" and stored.face == nil and stored.legs == nil, "validated")
			assert(not looks.seed(player, "Human", { hair = "short", skin = "tanned" }), "nothing new")
			local bad: { any } = {
				{ 1, { hair = "short" } } :: { any },
				{ "Nope", { hair = "short" } } :: { any },
				{ "Elf", "long" } :: { any },
				{ "Elf", { hair = 5 } } :: { any },
				{ "Elf", { hair = "short" } } :: { any },
				{ "Elf", { hair = string.rep("a", 33) } } :: { any },
			}
			for index, entry in bad do
				assert(not looks.seed(player, entry[1], entry[2]), "refused " .. index)
			end
			assert(looks.get(player, "Elf") == nil, "nothing stored")
			assert(looks.seed(player, "Elf", { hair = "long" }), "a second race")
			clock.now += 1
			assert(looks.select(player, "Human", "hair", "short", context()), "the choice stays changeable")
		end,
	},
	{
		name = "PlayerLooks: every refusal leaves the choice unchanged; forget clears it",
		run = function(s)
			local looks, clock = newLooks(s)
			local player = {}
			assert(looks.get(player, "Human") == nil, "never chose")
			assert(looks.select(player, "Human", "hair", "short", context()), "accepted")
			local function refused(reason: string, raceId: any, slot: any, id: any, overrides: any?)
				clock.now += 1
				local ok, why = looks.select(player, raceId, slot, id, context(overrides))
				assert(not ok and why == reason, reason .. " expected, got " .. tostring(why))
				local stored = looks.get(player, "Human")
				assert(
					stored.hair == "short" and stored.face == nil and stored.skin == nil,
					reason .. " changed"
				)
			end
			refused("invalid", nil, "hair", "none")
			refused("invalid", "Human", 5, "none")
			refused("invalid", "Human", "hair", {})
			refused("invalid", "Human", "hair", string.rep("a", 33))
			refused("not_ready", "Human", "hair", "none", { ready = false })
			refused("race", "Elf", "hair", "long")
			refused("dead", "Human", "hair", "none", { alive = false })
			refused("option", "Human", "hair", "long")
			refused("option", "Human", "legs", "none")
			refused("templates", "Human", "hair", "braid", {
				hasTemplates = function(): boolean
					return false
				end,
			})
			local ok, why = looks.select(player, "Human", "hair", "none", context())
			assert(not ok and why == "rate", "second request inside the cooldown")
			assert(looks.get(player, "Human").hair == "short", "rate limited unchanged")
			clock.now += 0.3
			assert(looks.select(player, "Human", "hair", "none", context()), "ready again")
			looks.get(player, "Human").hair = "braid"
			assert(looks.get(player, "Human").hair == "none", "get returns a copy")
			looks.forget(player)
			assert(looks.get(player, "Human") == nil, "forgotten")
			assert(
				looks.select(player, "Human", "hair", "short", context()),
				"forget also clears the cooldown"
			)
		end,
	},
	{
		name = "look catalogue: figures are the manifest presets of the race, in order; none for humans",
		run = function(s)
			local groups: any = {
				Elf = { "robelior_elf_m", "elf_f" },
				Dwarf = { "robelior_dwarf" },
				Orc = { "robelior_orc" },
			}
			assert(s.data.SLOTS[1] == "figure" and s.data.ATTRIBUTES.figure == "EldoriaLookFigure", "slot")
			assert(s.data.RACES.Human.figure == nil, "no human figures")
			for raceId, raceIds in groups do
				local ids = {}
				for _, wanted in raceIds do
					for _, manifest in s.manifests do
						for _, race in manifest.races do
							for _, preset in if race.id == wanted then race.presets else {} do
								table.insert(ids, preset.id)
							end
						end
					end
				end
				local options = s.data.RACES[raceId].figure.options
				assert(#options == #ids and #ids == (if raceId == "Elf" then 9 else 1), raceId .. " count")
				for i, option in options do
					assert(option.id == ids[i], raceId .. " order: " .. option.id)
					assert(option.figure == true and #option.pieces == 0, option.id)
					local text = s.loc.CATALOG[option.locKey]
					assert(text and text.en ~= "" and text.de ~= "", "missing text " .. option.locKey)
					if raceId == "Elf" then
						local female = string.sub(option.id, 1, 5) == "elf_f"
						assert(has(text.en, if female then "(f)" else "(m)"), option.id .. " en")
						assert(has(text.de, if female then "(w)" else "(m)"), option.id .. " de")
					end
				end
			end
			for slot in s.data.RACES.Dwarf do
				assert(not has(slot, "kit"), "no dwarf kit slot: " .. slot)
			end
		end,
	},
	{
		name = "PlayerLooks.seed: ids of figures and dwarf kit parts that are gone fall back, the rest of the look stays",
		run = function(s)
			local looks = newLooks(s)
			local player = {}
			assert(not looks.seed(player, "Orc", { figure = "orc_scout_v1" }), "nothing to take over")
			assert(looks.get(player, "Orc") == nil, "unchosen: the default figure")
			local arrived = { figure = "elf_m_dawnblade_v1", skin = "deep" }
			assert(looks.seed(player, "Elf", arrived), "taken over without an error")
			local elf = looks.get(player, "Elf")
			assert(elf.figure == nil and elf.skin == "deep", "only the old figure is dropped")
			assert(arrived.figure == "elf_m_dawnblade_v1", "the record is not rewritten")
			assert(looks.seed(player, "Elf", { figure = "elf_f_ivyguard_v1" }), "a woman is still an option")
			assert(looks.get(player, "Elf").figure == "elf_f_ivyguard_v1", "kept")
			assert(
				looks.seed(player, "Dwarf", { kitSkin = "dwarf_tan", kitOutfit = "elder", hair = "red" }),
				"dwarf kit look"
			)
			local dwarf = looks.get(player, "Dwarf")
			assert(dwarf.kitSkin == nil and dwarf.kitOutfit == nil and dwarf.hair == "red", "kit parts gone")
			assert(s.data.kitChoice("Dwarf", dwarf) == nil, "no kit")
			assert(
				s.data.current("Dwarf", "figure", { figure = "dwarf_elder_v1" }).id == "robelior_dwarf_v1",
				"default figure"
			)
		end,
	},
	{
		name = "look catalogue: the worn figure is marked, also while its modular kit is worn",
		run = function(s)
			local data = s.data
			local orc, elves = data.RACES.Orc.figure.options[1], data.RACES.Elf.figure.options
			assert(data.showsFigure("Orc", orc, "robelior_orc_v1", nil), "figure")
			assert(data.showsFigure("Orc", orc, "kit_robelior_orc", nil), "kit")
			assert(not data.showsFigure("Orc", orc, nil, nil), "nothing worn")
			assert(data.showsFigure("Elf", elves[2], elves[2].id, nil), "the worn one, not the default")
			assert(not data.showsFigure("Elf", elves[1], elves[2].id, nil), "only that one")
			local marked = 0
			for _, option in elves do
				marked += if data.showsFigure("Elf", option, "kit_robelior_elf_m", nil) then 1 else 0
			end
			assert(marked == 1, "one option per kit")
		end,
	},
	{
		name = "look client: figure slot only on a figure, wrapped rows, redrawn when the figure changes",
		run = function(s)
			local panel = s.read("src/client/EldoriaLookPanel.luau")
			assert(has(panel, "(LookData.ON_FIGURE[slot] == true) ~= figure"), "one kind of slot")
			assert(
				has(panel, "return LookData.showsFigure(")
					and has(panel, 'player.Character:GetAttribute("EldoriaFigure"),'),
				"marks the worn figure"
			)
			assert(has(panel, "(index - 1) // COLUMNS"), "wraps")
			assert(has(panel, '{ "RaceId", "EldoriaFigure" }'), "redraws")
			assert(
				has(panel, "LookData.optionsFor(raceId, slot, body)"),
				"only the options of the chosen body"
			)
			assert(has(panel, "LookData.current(raceId, slot, chosen)"), "marks what the kit wears")
		end,
	},
	{
		name = "look client: the longest figure name (de and en) fits one button, the panel fits the screen",
		run = function(s)
			local panel = s.read("src/client/EldoriaLookPanel.luau")
			local width, height, gap, margin =
				string.match(panel, "BUTTON_WIDTH, BUTTON_HEIGHT, GAP, MARGIN = (%d+), (%d+), (%d+), (%d+)")
			local columns = tonumber(string.match(panel, "local COLUMNS = (%d+)")) :: number
			-- Estimate, not a Studio measurement: at most 7 px per character at text size 12, 4 px padding.
			for raceId, race in s.data.RACES do
				for _, option in if race.figure then race.figure.options else {} do
					local text = s.loc.CATALOG[option.locKey]
					for _, name in { text.de, text.en } do
						assert(
							(utf8.len(name) :: number) * 7 <= tonumber(width) :: number - 4,
							raceId .. " too long: " .. name
						)
					end
				end
			end
			local total = columns * tonumber(width) :: number
				+ (columns - 1) * tonumber(gap) :: number
				+ 2 * tonumber(margin) :: number
				+ 12
			local rows = math.ceil(#s.data.RACES.Elf.figure.options / columns)
			local tall = 44
				+ 20
				+ tonumber(height) :: number
				+ 10
				+ (rows - 1) * (tonumber(height) :: number + 6)
			assert(total <= 800 and tall <= 360, `panel {total}x{tall}`)
			-- The six kit slots are taller than that: the rows scroll and the panel never leaves the screen.
			assert(has(panel, 'Instance.new("ScrollingFrame")'), "scrolls")
			assert(has(panel, "math.min(height, view.Y)"), "capped to the screen")
		end,
	},
	{
		name = "look client: the panel owns no remote or ScreenGui; the sheet watches the appearance revision",
		run = function(s)
			local panel = s.read("src/client/EldoriaLookPanel.luau")
			assert(
				not has(panel, "FireServer") and not has(panel, 'Instance.new("ScreenGui")'),
				"presentation only"
			)
			assert(has(panel, '"EldoriaCursorPanel"'), "frees the cursor")
			assert(
				has(panel, "player:GetAttribute(LookData.ATTRIBUTES[slot])"),
				"marks what the server holds"
			)
			local sheet = s.read("src/client/EldoriaCharacterSheet.luau")
			assert(has(sheet, '"EldoriaAppearanceRev"'), "preview follows a look change")
		end,
	},
}

return cases
