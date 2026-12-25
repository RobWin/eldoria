--!strict
-- Player-facing texts in English and German (first slice of issue #202: race selection and run
-- notifications). The server sends { key = ..., args = ... }; the client turns it into the player's
-- language. Pure: no Roblox services. Another language is one more field per entry.

local Loc = {}

local CATALOG: { [string]: { [string]: string } } = {
	["msg.unknown"] = { en = "(message unavailable)", de = "(Meldung nicht verfügbar)" },

	["race.title"] = { en = "Choose Your Path", de = "Wähle deinen Weg" },
	["race.subtitle"] = {
		en = "Who walks the realms of Eldoria?",
		de = "Wer durchstreift die Reiche von Eldoria?",
	},
	["race.choose"] = { en = "Choose", de = "Wählen" },
	["race.current"] = { en = "Current", de = "Aktuell" },
	["race.keep"] = { en = "Keep {name}", de = "{name} behalten" },
	["race.preview_loading"] = { en = "Loading preview", de = "Vorschau lädt" },
	["race.preview_unavailable"] = { en = "Preview unavailable", de = "Keine Vorschau verfügbar" },
	["race.Elf.name"] = { en = "Elf of Silverwood", de = "Elf aus dem Silberwald" },
	["race.Elf.description"] = {
		en = "Swift and graceful. +25% walk speed, slightly frail.",
		de = "Flink und anmutig. +25 % Lauftempo, etwas zerbrechlich.",
	},
	["race.Dwarf.name"] = { en = "Dwarf of Ironpeak", de = "Zwerg vom Eisengipfel" },
	["race.Dwarf.description"] = {
		en = "Stout and tough. +50% max health, +1 bonus yield when harvesting.",
		de = "Stämmig und zäh. +50 % Leben, +1 Ertrag beim Sammeln.",
	},
	["race.Human.name"] = { en = "Human of Eldoria", de = "Mensch aus Eldoria" },
	["race.Human.description"] = {
		en = "Versatile and adaptable. Balanced stats, +10% harvest speed feel, no penalties.",
		de = "Vielseitig. Ausgewogene Werte, gefühlt +10 % Sammeltempo, keine Nachteile.",
	},
	["race.Orc.name"] = { en = "Orc of the Wastes", de = "Ork aus dem Ödland" },
	["race.Orc.description"] = {
		en = "Fierce and strong. +25% damage with all weapons.",
		de = "Wild und stark. +25 % Schaden mit allen Waffen.",
	},

	["combat.blocked"] = { en = "Blocked", de = "Geblockt" },
	["combat.attack_blocked"] = { en = "Enemy blocked", de = "Gegner blockt" },
	["combat.guard_broken_own"] = { en = "Your guard is broken!", de = "Deine Deckung ist gebrochen!" },
	["combat.guard_broken_target"] = { en = "Guard broken!", de = "Deckung durchbrochen!" },
	["combat.no_arrows"] = { en = "No arrows", de = "Keine Pfeile" },
	["combat.no_bolts"] = { en = "No bolts", de = "Keine Bolzen" },

	["run.started"] = {
		en = "Run started: gather loot, then reach the extraction zone",
		de = "Expedition begonnen: Sammle Beute und erreiche die Extraktionszone",
	},
	["run.extracting"] = { en = "Extracting: stay inside the zone", de = "Extraktion: Bleib in der Zone" },
	["run.extract_cancelled"] = {
		en = "Extraction cancelled: {reason}",
		de = "Extraktion abgebrochen: {reason}",
	},
	["run.extracted_hub"] = {
		en = "Extracted: your loot and gear come with you to the hub (not saved)",
		de = "Extrahiert: Beute und Ausrüstung kommen mit ins Zentrum (nicht gespeichert)",
	},
	["run.extracted_test"] = {
		en = "Extracted to the TEST stash (not saved, lost when you leave)",
		de = "In das TEST-Lager extrahiert (nicht gespeichert, beim Verlassen verloren)",
	},
	["run.extract_failed"] = {
		en = "Extraction failed: your items stay with you",
		de = "Extraktion fehlgeschlagen: Deine Gegenstände bleiben bei dir",
	},
	["run.dead_lost"] = {
		en = "Your run has ended: everything you carried beyond the starter kit is lost",
		de = "Deine Expedition ist vorbei: Alles außer der Startausrüstung ist verloren",
	},
	["run.dead_lost_worn_kept"] = {
		en = "Your run has ended: everything you carried beyond the starter kit is lost, the gear you wear comes home with you",
		de = "Deine Expedition ist vorbei: Alles außer der Startausrüstung ist verloren, angelegte Ausrüstung kommt mit nach Hause",
	},
	["run.dead"] = { en = "Your run has ended", de = "Deine Expedition ist vorbei" },
	["run.leaving"] = { en = "Leaving the run: stay unharmed", de = "Du brichst ab: Lass dich nicht treffen" },
	["run.abort_cancelled"] = { en = "Abort cancelled: {reason}", de = "Abbruch gestoppt: {reason}" },
	["run.aborted"] = {
		en = "Run aborted: your loot and the gear you carried are lost",
		de = "Expedition abgebrochen: Beute und mitgeführte Ausrüstung sind verloren",
	},
	["run.bandages"] = {
		en = "Bandages packed. Press {button} to heal; health does not refill by itself.",
		de = "Verbände eingepackt. Drücke {button} zum Heilen; Leben füllt sich nicht von selbst auf.",
	},

	["cancel.out_of_range"] = { en = "you left the zone", de = "Du hast die Zone verlassen" },
	["cancel.nothing_to_extract"] = {
		en = "you have nothing to extract yet",
		de = "Du hast noch nichts zu sichern",
	},
	["cancel.error"] = { en = "something went wrong", de = "Etwas ist schiefgelaufen" },
	["cancel.retry"] = { en = "try again", de = "Versuche es noch einmal" },
	["cancel.damage"] = { en = "you took damage", de = "Du wurdest getroffen" },
	["cancel.dead"] = { en = "you died", de = "Du bist gestorben" },
	["cancel.stay"] = { en = "you stay in the run", de = "Du bleibst in der Expedition" },

	["refusal.cooldown"] = { en = "Please wait a moment", de = "Bitte warte einen Moment" },
	["refusal.already_running"] = { en = "A run is already active", de = "Eine Expedition läuft bereits" },
	["refusal.not_loaded"] = { en = "Your inventory is still loading", de = "Dein Inventar lädt noch" },
	["refusal.dead"] = { en = "You cannot do that right now", de = "Das geht gerade nicht" },
	["refusal.worn_equipment"] = {
		en = "Take off your equipment before starting a run",
		de = "Lege deine Ausrüstung ab, bevor du eine Expedition beginnst",
	},
	["refusal.not_empty"] = {
		en = "Drop everything except your starter kit before starting a run",
		de = "Lege vor dem Start alles außer der Startausrüstung ab",
	},
	["refusal.no_run"] = { en = "Start a run first", de = "Beginne zuerst eine Expedition" },
	["refusal.channelling"] = { en = "Already extracting", de = "Extraktion läuft bereits" },
	["refusal.out_of_range"] = { en = "Move into the extraction zone", de = "Geh in die Extraktionszone" },
	["refusal.expired"] = { en = "The run time is over", de = "Die Zeit der Expedition ist abgelaufen" },
	["refusal.nothing_to_extract"] = { en = "Nothing to extract yet", de = "Noch nichts zu sichern" },
	["refusal.illegal_state"] = { en = "Not possible right now", de = "Das ist gerade nicht möglich" },
	["refusal.returning"] = {
		en = "You are on your way back to the hub",
		de = "Du bist auf dem Rückweg ins Zentrum",
	},
	["refusal.aborting"] = {
		en = "You are leaving the run; cancel that first",
		de = "Du brichst gerade ab; stoppe das zuerst",
	},
	["refusal.in_combat"] = {
		en = "You took damage a moment ago. Get to safety first",
		de = "Du wurdest gerade getroffen. Bring dich zuerst in Sicherheit",
	},
	["refusal.grant_pending"] = {
		en = "The extraction is not finished yet; use the extraction point again",
		de = "Die Extraktion ist noch nicht fertig; nutze den Extraktionspunkt erneut",
	},
	["refusal.no_markers"] = {
		en = "No run is possible here. You can return to the hub",
		de = "Hier ist keine Expedition möglich. Du kannst ins Zentrum zurück",
	},
	["refusal.no_spawn"] = {
		en = "No start point was found here. You can return to the hub",
		de = "Hier wurde kein Startpunkt gefunden. Du kannst ins Zentrum zurück",
	},

	["hud.extracting"] = {
		en = "Extracting {seconds}s - stay in the zone",
		de = "Extraktion {seconds} s - bleib in der Zone",
	},
	["hud.extraction_point"] = {
		en = "{arrow} Exit {distance} studs",
		de = "{arrow} Ausgang {distance} Studs",
	},
	["hud.reach_zone"] = { en = "Reach an exit", de = "Erreiche einen Ausgang" },
	["hud.time_left"] = { en = "{time} left", de = "noch {time}" },
	["hud.extraction"] = { en = "Extraction", de = "Extraktion" },

	["hideout.title"] = { en = "Hideout", de = "Versteck" },
	["hideout.stage_line"] = {
		en = "Stage: {stage} - stash grid {width} x {height}",
		de = "Stufe: {stage} - Lagerraster {width} x {height}",
	},
	["hideout.no_stage"] = { en = "No hideout yet - stash list", de = "Noch kein Versteck - Lagerliste" },
	["hideout.stage.none"] = { en = "none", de = "keine" },
	["hideout.stage.campfire"] = { en = "Campfire", de = "Lagerfeuer" },
	["hideout.stage.tent"] = { en = "Tent", de = "Zelt" },
	["hideout.stage.house"] = { en = "House", de = "Haus" },
	["hideout.buy"] = { en = "Build {stage} (test purchase)", de = "{stage} bauen (Testkauf)" },
	["hideout.maxed"] = { en = "Highest stage reached", de = "Höchste Stufe erreicht" },
	["hideout.unavailable"] = { en = "Purchases not available", de = "Käufe nicht verfügbar" },
	["hideout.unplaced"] = { en = "Does not fit the grid:", de = "Passt nicht ins Raster:" },
	["hideout.purchased"] = { en = "Land improved!", de = "Land aufgewertet!" },
	["hideout.go"] = { en = "Go to my hideout", de = "Zu meinem Versteck" },
	["hideout.go_refused"] = {
		en = "You cannot go to your hideout right now.",
		de = "Du kannst gerade nicht zu deinem Versteck.",
	},
	["hideout.grid_title"] = { en = "Chest grid ({stacks} stacks)", de = "Truhenraster ({stacks} Stapel)" },
}
Loc.CATALOG = CATALOG

function Loc.language(localeId: any): string
	if type(localeId) == "string" and string.sub(string.lower(localeId), 1, 2) == "de" then
		return "de"
	end
	return "en"
end

-- The text of `key` with its {name} placeholders filled from args, or nil for an unknown key. An arg that
-- is itself { key = ... } is translated too. A missing translation falls back to English.
function Loc.format(key: string, args: any, localeId: any): string?
	local entry = CATALOG[key]
	if entry == nil then
		return nil
	end
	local template = entry[Loc.language(localeId)] or entry.en
	local text = string.gsub(template, "{(%a+)}", function(name: string): string
		local value: any = if type(args) == "table" then args[name] else nil
		if type(value) == "table" then
			value = Loc.format(value.key, value.args, localeId)
		end
		return if value == nil then "?" else tostring(value)
	end)
	return text
end

-- A notification as received: a plain string stays as it is, { key, args } is translated. For anything
-- else or an unknown key: a neutral text, and the offending key as second value so the caller can log it.
function Loc.resolve(message: any, localeId: any): (string, string?)
	if type(message) == "string" then
		return message, nil
	end
	local key = if type(message) == "table" then message.key else nil
	local text = if type(key) == "string" then Loc.format(key, message.args, localeId) else nil
	if text ~= nil then
		return text, nil
	end
	return Loc.format("msg.unknown", nil, localeId) :: string, tostring(key)
end

return Loc
