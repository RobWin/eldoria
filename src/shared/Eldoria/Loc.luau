--!strict
-- Player-facing texts in English and German (first slice of issue #202: race selection and run
-- notifications). The server sends { key = ..., args = ... }; the client turns it into the player's
-- language. Pure: no Roblox services. Another language is one more field per entry.

local Loc = {}

local CATALOG: { [string]: { [string]: string } } = {
	["msg.unknown"] = { en = "(message unavailable)", de = "(Meldung nicht verfügbar)" },

	-- Studio-only weapon picker (TestPicker).
	["picker.action_attacker"] = { en = "Attacker", de = "Angreifer" },
	["picker.action_clear"] = { en = "Remove enemies", de = "Gegner entfernen" },
	["picker.action_dummy"] = { en = "Training dummy", de = "Übungsziel" },
	["picker.ammo_added"] = { en = "ammunition filled up", de = "Munition aufgefüllt" },
	["picker.closed"] = { en = "not possible right now", de = "gerade nicht möglich" },
	["picker.dead"] = { en = "not while dead", de = "nicht im Tod" },
	["picker.full"] = { en = "the backpack is full", de = "der Rucksack ist voll" },
	["picker.group_ammo"] = { en = "Ammunition", de = "Munition" },
	["picker.group_axe"] = { en = "Axes", de = "Äxte" },
	["picker.group_bow"] = { en = "Bows", de = "Bögen" },
	["picker.group_crossbow"] = { en = "Crossbows", de = "Armbrüste" },
	["picker.group_dagger"] = { en = "Daggers", de = "Dolche" },
	["picker.group_hammer"] = { en = "Hammers", de = "Hämmer" },
	["picker.group_shield"] = { en = "Shields", de = "Schilde" },
	["picker.group_spear"] = { en = "Spears", de = "Speere" },
	["picker.group_staff"] = { en = "Staffs", de = "Stäbe" },
	["picker.group_sword"] = { en = "Swords", de = "Schwerter" },
	["picker.held"] = { en = "equipped", de = "angelegt" },
	["picker.hint"] = { en = "{key}: Test weapons", de = "{key}: Testwaffen" },
	["picker.in_backpack"] = {
		en = "in the backpack, could not be equipped",
		de = "im Rucksack, konnte nicht angelegt werden",
	},
	["picker.limit"] = { en = "enemy limit reached", de = "Gegnerlimit erreicht" },
	["picker.not_loaded"] = { en = "your data is still loading", de = "deine Daten laden noch" },
	["picker.refused"] = { en = "refused by the server", de = "vom Server abgelehnt" },
	["picker.requested"] = { en = "sent", de = "gesendet" },
	["picker.title"] = { en = "Test weapons", de = "Testwaffen" },
	["picker.too_fast"] = { en = "too fast, try again", de = "zu schnell, noch einmal versuchen" },
	["picker.unknown_item"] = { en = "Unknown item", de = "Unbekannter Gegenstand" },
	["picker.unused"] = { en = "(cannot be shot yet)", de = "(noch nicht verschießbar)" },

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
	["combat.miss"] = { en = "Miss", de = "Daneben" },
	["combat.dodged"] = { en = "Dodged", de = "Ausgewichen" },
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
	["hud.objective"] = {
		en = "Loot, then extract at a marked exit",
		de = "Plündere, dann extrahiere an einem markierten Ausgang",
	},
	["hud.extraction"] = { en = "Extraction", de = "Extraktion" },

	-- Leaving a realm (EldoriaRealmExit dialog).
	["exit.title"] = { en = "Leave the realm", de = "Das Reich verlassen" },
	["exit.lost"] = {
		en = "Lost: all you carry or wear beyond the starter kit, also gear you brought, and this run's loot.",
		de = "Verloren: Alles, was du trägst oder angelegt hast, außer der Startausrüstung, auch mitgebrachte Ausrüstung und die Beute dieser Expedition.",
	},
	["exit.kept"] = {
		en = "Kept: your settlement chest, with the loot you extracted. It is not saved: leaving the game loses it.",
		de = "Behalten: Deine Siedlungstruhe samt der extrahierten Beute. Sie wird nicht gespeichert: Wenn du das Spiel verlässt, ist sie verloren.",
	},
	["exit.abort"] = { en = "Abort run", de = "Expedition abbrechen" },
	["exit.return"] = { en = "Return to hub", de = "Zurück ins Zentrum" },
	["exit.stay"] = { en = "Stay", de = "Bleiben" },
	["exit.cancel"] = { en = "Cancel [H]", de = "Stoppen [H]" },
	["exit.rule_run"] = {
		en = "Takes {seconds} seconds. Damage cancels it, and it cannot start within {lock} seconds after damage.",
		de = "Dauert {seconds} Sekunden. Schaden unterbricht es, und nach Schaden kann es {lock} Sekunden lang nicht beginnen.",
	},
	["exit.rule_idle"] = {
		en = "No run is active: you travel back right away.",
		de = "Es läuft keine Expedition: Du reist sofort zurück.",
	},
	["exit.countdown"] = {
		en = "Leaving the run: {seconds}s. Stay unharmed.",
		de = "Du brichst ab: {seconds} s. Lass dich nicht treffen.",
	},

	-- Loot containers and travelling between places.
	-- Starter mission "Erster Erfolg" (#443).
	["mission.first.guard"] = {
		en = "Defeat the bandit by the cart",
		de = "Besiege den Banditen am Wagen",
	},
	["mission.first.chest"] = { en = "Open the chest", de = "Öffne die Truhe" },
	["mission.first.chest_action"] = { en = "Open", de = "Öffnen" },
	["mission.first.chest_object"] = { en = "Treasure chest", de = "Schatztruhe" },
	["mission.first.success"] = { en = "Success!", de = "Erfolg!" },
	["mission.first.success_detail"] = {
		en = "You defeated the bandit and found your first treasure.",
		de = "Du hast den Banditen besiegt und deinen ersten Schatz gefunden.",
	},
	["loot.found"] = { en = "Found {items}!", de = "Gefunden: {items}!" },
	["travel.confirm"] = {
		en = "Your carried stash and worn gear travel with you. Trigger the gate again within {seconds} seconds to depart",
		de = "Dein Gepäck und deine getragene Ausrüstung reisen mit dir. Löse das Tor innerhalb von {seconds} Sekunden noch einmal aus, um aufzubrechen",
	},
	["travel.no_destination"] = {
		en = "This gate leads nowhere yet",
		de = "Dieses Tor führt noch nirgendwohin",
	},
	["travel.not_loaded"] = { en = "Your profile is still loading", de = "Dein Profil lädt noch" },
	["travel.dead"] = { en = "You cannot do that right now", de = "Das geht gerade nicht" },
	["travel.out_of_range"] = { en = "Move closer to the gate", de = "Geh näher an das Tor heran" },
	["travel.no_race"] = {
		en = "Choose your race in front of the gate first",
		de = "Wähle zuerst vor dem Tor dein Volk",
	},
	["travel.not_removed"] = {
		en = "Your backpack and equipment could not be packed; nothing was sent",
		de = "Rucksack und Ausrüstung konnten nicht verpackt werden; es wurde nichts gesendet",
	},
	["travel.travelling"] = { en = "You are already travelling", de = "Du bist bereits unterwegs" },
	["travel.arriving"] = {
		en = "Your settlement chest is still on its way",
		de = "Deine Siedlungstruhe ist noch unterwegs",
	},
	["travel.busy"] = { en = "Please wait a moment", de = "Bitte warte einen Moment" },
	["travel.cooldown"] = { en = "Please wait a moment", de = "Bitte warte einen Moment" },
	["travel.studio"] = {
		en = "This Studio session cannot travel between places; nothing was changed",
		de = "Diese Studio-Sitzung kann nicht zwischen Orten reisen; es wurde nichts verändert",
	},
	["travel.not_ready"] = { en = "The gates are not ready yet", de = "Die Tore sind noch nicht bereit" },
	["travel.invalid"] = {
		en = "Your settlement chest cannot travel; nothing was changed",
		de = "Deine Siedlungstruhe kann nicht reisen; es wurde nichts verändert",
	},
	["travel.returning"] = { en = "Returning to the hub", de = "Du kehrst ins Zentrum zurück" },
	["travel.no_way_back"] = {
		en = "Studio: this realm was not reached through the hub, so there is no way back; your stash is kept.",
		de = "Studio: Dieses Reich wurde nicht über das Zentrum betreten, deshalb gibt es keinen Rückweg; dein Lager bleibt erhalten.",
	},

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
	["hideout.buy"] = { en = "Build {stage}", de = "{stage} bauen" },
	["hideout.cost"] = { en = "Cost: {items}", de = "Kosten: {items}" },
	["hideout.missing"] = { en = "Missing: {items}", de = "Es fehlt: {items}" },
	["craft.needs_level"] = { en = "Needs workbench level {level}", de = "Benötigt Werkbank Stufe {level}" },
	["craft.hub_only"] = {
		en = "Only in the hub (workbench level {level})",
		de = "Nur im Zentrum (Werkbank Stufe {level})",
	},
	["hideout.maxed"] = { en = "Highest stage reached", de = "Höchste Stufe erreicht" },
	["hideout.unavailable"] = { en = "Purchases not available", de = "Käufe nicht verfügbar" },
	["hideout.unplaced"] = { en = "Does not fit the grid:", de = "Passt nicht ins Raster:" },
	["hideout.purchased"] = { en = "Land improved!", de = "Land aufgewertet!" },
	["hideout.go"] = { en = "Go to my hideout", de = "Zu meinem Versteck" },
	["hideout.go_refused"] = {
		en = "You cannot go to your hideout right now.",
		de = "Du kannst gerade nicht zu deinem Versteck.",
	},
	["hideout.stash_weapon_cap"] = {
		en = "The chest holds at most {count} weapons.",
		de = "Die Truhe fasst höchstens {count} Waffen.",
	},
	["hideout.stash_shield_cap"] = {
		en = "The chest holds at most {count} shields.",
		de = "Die Truhe fasst höchstens {count} Schilde.",
	},
	["hideout.grid_title"] = { en = "Chest grid ({stacks} stacks)", de = "Truhenraster ({stacks} Stapel)" },

	-- Character look (EldoriaLookPanel, issue #338).
	["look.button"] = { en = "Look", de = "Aussehen" },
	["look.title"] = { en = "Your look", de = "Dein Aussehen" },
	["look.race_chosen"] = {
		en = "You are now: {name}! To change your look, press K, then Look.",
		de = "Du bist jetzt: {name}! Aussehen ändern: K, dann „Aussehen“.",
	},
	["look.slot.figure"] = { en = "Character", de = "Figur" },
	["look.option.figure_elf_m_dawnblade"] = { en = "Dawn Blade (m)", de = "Morgenklinge (m)" },
	["look.option.figure_elf_m_frostwarden"] = { en = "Frost Warden (m)", de = "Frostwächter (m)" },
	["look.option.figure_elf_m_pathfinder"] = { en = "Pathfinder (m)", de = "Pfadfinder (m)" },
	["look.option.figure_elf_m_foxrunner"] = { en = "Fox Runner (m)", de = "Fuchsläufer (m)" },
	["look.option.figure_elf_m_starseer"] = { en = "Star Seer (m)", de = "Sternseher (m)" },
	["look.option.figure_elf_m_sunscribe"] = { en = "Sun Scribe (m)", de = "Sonnenschreiber (m)" },
	["look.option.figure_elf_m_swanguard"] = { en = "Swan Guard (m)", de = "Schwanenwache (m)" },
	["look.option.figure_elf_m_duskguard"] = { en = "Dusk Guard (m)", de = "Dämmerwache (m)" },
	["look.option.figure_elf_f_moonblade"] = { en = "Moon Blade (f)", de = "Mondklinge (w)" },
	["look.option.figure_elf_f_rosethorn"] = { en = "Rose Thorn (f)", de = "Rosendorn (w)" },
	["look.option.figure_elf_f_wildwalker"] = { en = "Wild Walker (f)", de = "Wildgängerin (w)" },
	["look.option.figure_elf_f_sparrowhawk"] = { en = "Sparrowhawk (f)", de = "Sperber (w)" },
	["look.option.figure_elf_f_tidecaller"] = { en = "Tide Caller (f)", de = "Gezeitenruferin (w)" },
	["look.option.figure_elf_f_embersage"] = { en = "Ember Sage (f)", de = "Glutweise (w)" },
	["look.option.figure_elf_f_doveguard"] = { en = "Dove Guard (f)", de = "Taubenwache (w)" },
	["look.option.figure_elf_f_ivyguard"] = { en = "Ivy Guard (f)", de = "Efeuwache (w)" },
	["look.option.figure_dwarf_forgemaster"] = { en = "Forgemaster", de = "Schmiedemeister" },
	["look.option.figure_dwarf_journeyman"] = { en = "Journeyman Smith", de = "Schmiedegeselle" },
	["look.option.figure_dwarf_prospector"] = { en = "Prospector", de = "Schürfer" },
	["look.option.figure_dwarf_snowranger"] = { en = "Snow Ranger", de = "Schneeläufer" },
	["look.option.figure_dwarf_hearthguard"] = { en = "Hearthguard", de = "Herdwache" },
	["look.option.figure_dwarf_deepwarden"] = { en = "Deep Warden", de = "Tiefenwächter" },
	["look.option.figure_dwarf_elder"] = { en = "Bronze Elder", de = "Bronze-Ältester" },
	["look.option.figure_dwarf_ironwatch"] = { en = "Iron Watch", de = "Eisenwache" },
	["look.option.figure_orc_ironjaw"] = { en = "Ironjaw", de = "Eisenkiefer" },
	["look.option.figure_orc_redcrest"] = { en = "Redcrest", de = "Rotkamm" },
	["look.option.figure_orc_topknot"] = { en = "Knotted Reaver", de = "Knotenräuber" },
	["look.option.figure_orc_pitfighter"] = { en = "Pit Fighter", de = "Grubenkämpfer" },
	["look.option.figure_orc_scout"] = { en = "Trail Scout", de = "Fährtensucher" },
	["look.option.figure_orc_frostfang"] = { en = "Frostfang", de = "Frostzahn" },
	["look.option.figure_orc_bronzeguard"] = { en = "Bronze Guard", de = "Bronzewache" },
	["look.option.figure_orc_brawler"] = { en = "Bronze Brawler", de = "Bronzeschläger" },
	["look.slot.hair"] = { en = "Hair", de = "Haare" },
	["look.slot.face"] = { en = "Face and beard", de = "Gesicht und Bart" },
	["look.slot.skin"] = { en = "Skin tone", de = "Hautton" },
	["look.slot.kitSkin"] = { en = "Skin tone", de = "Hautfarbe" },
	["look.slot.kitFace"] = { en = "Face", de = "Gesicht" },
	["look.slot.kitHeadgear"] = { en = "Headgear and hair", de = "Kopfbedeckung und Haare" },
	["look.slot.kitHairColor"] = { en = "Hair colour", de = "Haarfarbe" },
	["look.slot.kitBeard"] = { en = "Beard", de = "Bart" },
	["look.slot.kitOutfit"] = { en = "Outfit", de = "Kleidung" },
	["look.option.skin_dwarf_ruddy"] = { en = "Ruddy", de = "Rötlich" },
	["look.option.skin_dwarf_fair"] = { en = "Fair", de = "Hell" },
	["look.option.skin_dwarf_tan"] = { en = "Tanned", de = "Gebräunt" },
	["look.option.skin_dwarf_dark"] = { en = "Dark", de = "Dunkel" },
	["look.option.face_dwarf_broadnose"] = { en = "Weathered", de = "Wettergegerbt" },
	["look.option.face_dwarf_young"] = { en = "Young", de = "Jung" },
	["look.option.face_dwarf_browscar"] = { en = "Brow scar", de = "Stirnnarbe" },
	["look.option.face_dwarf_clawed"] = { en = "Claw marks", de = "Krallennarben" },
	["look.option.head_none"] = { en = "Bare head", de = "Ohne" },
	["look.option.head_dwarf_topknot"] = { en = "Topknot", de = "Haarknoten" },
	["look.option.head_dwarf_helm"] = { en = "Helm", de = "Helm" },
	["look.option.head_miner_cap"] = { en = "Miner cap", de = "Grubenkappe" },
	["look.option.haircolor_black"] = { en = "Black", de = "Schwarz" },
	["look.option.haircolor_brown"] = { en = "Brown", de = "Braun" },
	["look.option.haircolor_red"] = { en = "Red", de = "Rot" },
	["look.option.haircolor_blond"] = { en = "Blond", de = "Blond" },
	["look.option.haircolor_grey"] = { en = "Grey", de = "Grau" },
	["look.option.beard_moustache_braids"] = { en = "Moustache braids", de = "Schnurrbartzöpfe" },
	["look.option.beard_dwarf_beard"] = { en = "Braided beard", de = "Zopfbart" },
	["look.option.beard_beard_full"] = { en = "Full beard", de = "Vollbart" },
	["look.slot.kitBody"] = { en = "Body", de = "Körper" },
	["look.slot.kitHair"] = { en = "Hairstyle", de = "Frisur" },
	["look.option.body_m"] = { en = "Man", de = "Mann" },
	["look.option.body_f"] = { en = "Woman", de = "Frau" },
	["look.option.skin_human_fair"] = { en = "Fair", de = "Hell" },
	["look.option.skin_human_medium"] = { en = "Medium", de = "Mittel" },
	["look.option.skin_human_tan"] = { en = "Tanned", de = "Gebräunt" },
	["look.option.skin_human_brown"] = { en = "Brown", de = "Braun" },
	["look.option.skin_human_dark"] = { en = "Dark", de = "Dunkel" },
	["look.option.face_human_plain"] = { en = "Plain", de = "Schlicht" },
	["look.option.face_human_weathered"] = { en = "Weathered", de = "Wettergegerbt" },
	["look.option.face_human_scarred"] = { en = "Scarred", de = "Vernarbt" },
	["look.option.face_human_veteran"] = { en = "Veteran", de = "Veteran" },
	["look.option.face_human_browcut"] = { en = "Cut brow", de = "Brauennarbe" },
	["look.option.hair_human_crop"] = { en = "Cropped", de = "Kurz geschoren" },
	["look.option.hair_human_side_part"] = { en = "Side parting", de = "Seitenscheitel" },
	["look.option.hair_human_swept"] = { en = "Swept back", de = "Zurückgekämmt" },
	["look.option.hair_human_shoulder"] = { en = "Shoulder length", de = "Schulterlang" },
	["look.option.hair_human_braids"] = { en = "Two braids", de = "Zwei Zöpfe" },
	["look.option.hair_human_bun"] = { en = "Bun", de = "Haarknoten" },
	["look.option.hair_human_ponytail"] = { en = "Ponytail", de = "Pferdeschwanz" },
	["look.option.hair_human_wavy"] = { en = "Long and wavy", de = "Lang und wellig" },
	["look.option.haircolor_auburn"] = { en = "Auburn", de = "Kastanienbraun" },
	["look.option.haircolor_ash"] = { en = "Ash blond", de = "Aschblond" },
	["look.option.beard_human_boxed"] = { en = "Short beard", de = "Kurzer Bart" },
	["look.option.beard_human_full"] = { en = "Full beard", de = "Vollbart" },
	["look.option.beard_human_long"] = { en = "Long beard", de = "Langer Bart" },
	["look.option.beard_human_goatee"] = { en = "Goatee", de = "Spitzbart" },
	["look.option.swept"] = { en = "Swept", de = "Zurückgekämmt" },
	["look.option.short"] = { en = "Short", de = "Kurz" },
	["look.option.braid"] = { en = "Braid", de = "Zopf" },
	["look.option.none"] = { en = "None", de = "Ohne" },
	["look.option.stern"] = { en = "Stern brows", de = "Strenge Brauen" },
	["look.option.long"] = { en = "Long", de = "Lang" },
	["look.option.brown"] = { en = "Brown", de = "Braun" },
	["look.option.red"] = { en = "Red", de = "Rot" },
	["look.option.grey"] = { en = "Grey", de = "Grau" },
	["look.option.beard_braids"] = { en = "Braided", de = "Geflochten" },
	["look.option.beard"] = { en = "Beard only", de = "Nur Bart" },
	["look.option.topknot_braid"] = { en = "Knot, braid", de = "Knoten, Zopf" },
	["look.option.topknot"] = { en = "Topknot", de = "Haarknoten" },
	["look.option.tusks"] = { en = "Tusks", de = "Hauer" },
	["look.option.skin_natural"] = { en = "Natural", de = "Natürlich" },
	["look.option.skin_tanned"] = { en = "Tanned", de = "Gebräunt" },
	["look.option.skin_brown"] = { en = "Brown", de = "Braun" },
	["look.option.skin_deep"] = { en = "Deep", de = "Dunkel" },
	["look.option.skin_moss"] = { en = "Moss", de = "Moos" },
	["look.option.skin_ashen"] = { en = "Ashen", de = "Aschfahl" },
	["look.option.skin_swamp"] = { en = "Swamp", de = "Sumpf" },

	-- What enemies say (EldoriaEnemyBarks): enemy.<voice>.<bark><variant>. Barks are sent by EnemyBrain.
	["enemy.human.suspicious1"] = { en = "Did you hear that?", de = "Hast du das gehört?" },
	["enemy.human.suspicious2"] = { en = "Who's there?", de = "Wer ist da?" },
	["enemy.human.alarm1"] = { en = "Intruder! To arms!", de = "Eindringling! Zu den Waffen!" },
	["enemy.human.alarm2"] = { en = "There! Get them!", de = "Da drüben! Schnappt sie euch!" },
	["enemy.human.lost1"] = { en = "Where did they go?", de = "Wo sind sie hin?" },
	["enemy.human.lost2"] = { en = "Spread out and search!", de = "Ausschwärmen und suchen!" },
	["enemy.human.taunt1"] = { en = "Come back if you dare!", de = "Komm doch zurück, wenn du dich traust!" },
	["enemy.human.taunt2"] = { en = "Yes, run!", de = "Ja, lauf nur!" },
	["enemy.human.flee1"] = { en = "Fall back!", de = "Zurück!" },
	["enemy.human.flee2"] = { en = "This isn't worth dying for!", de = "Dafür sterbe ich nicht!" },
	["enemy.human.help1"] = { en = "Over here! Help!", de = "Hierher! Hilfe!" },
	["enemy.human.help2"] = { en = "I need support!", de = "Ich brauche Verstärkung!" },
	["enemy.human.charge1"] = { en = "Out of my way!", de = "Aus dem Weg!" },
	["enemy.human.phase1"] = { en = "All on this one! Now!", de = "Alle auf den einen! Jetzt!" },
	["enemy.human.phase2"] = { en = "Enough games!", de = "Schluss mit den Spielchen!" },
	["enemy.goblin.suspicious1"] = { en = "Hm? What smells?", de = "Hm? Was riecht da?" },
	["enemy.goblin.suspicious2"] = { en = "Something there?", de = "Ist da was?" },
	["enemy.goblin.alarm1"] = { en = "Meat! Meat!", de = "Fleisch! Fleisch!" },
	["enemy.goblin.alarm2"] = { en = "Shinies! Take the shinies!", de = "Glitzer! Holt euch den Glitzer!" },
	["enemy.goblin.lost1"] = { en = "Gone? Where gone?", de = "Weg? Wohin weg?" },
	["enemy.goblin.lost2"] = { en = "Sniff, sniff...", de = "Schnüffel, schnüffel ..." },
	["enemy.goblin.taunt1"] = { en = "Coward! Hihihi!", de = "Feigling! Hihihi!" },
	["enemy.goblin.flee1"] = { en = "No hurt! No hurt!", de = "Nicht hauen! Nicht hauen!" },
	["enemy.goblin.flee2"] = { en = "Run! Ruuun!", de = "Weg hier! Weeeg!" },
	["enemy.goblin.help1"] = { en = "Brothers! Heeelp!", de = "Brüder! Hiiilfe!" },
	["enemy.goblin.charge1"] = { en = "Raaaah!", de = "Raaaah!" },
	["enemy.goblin.phase1"] = { en = "Everybody, at them!", de = "Alle drauf!" },
	["enemy.goblin.phase2"] = { en = "Now me angry!", de = "Jetzt ich wütend!" },
	["enemy.orc.suspicious1"] = { en = "Who sneaks there?", de = "Wer schleicht da?" },
	["enemy.orc.alarm1"] = { en = "Blood! Up, up!", de = "Blut! Auf, auf!" },
	["enemy.orc.lost1"] = { en = "Hiding, little worm?", de = "Versteckst du dich, Würmchen?" },
	["enemy.orc.taunt1"] = { en = "Run! I like the chase!", de = "Lauf! Ich jage gern!" },
	["enemy.orc.charge1"] = { en = "Skull and iron!", de = "Schädel und Eisen!" },
	["enemy.dwarf.suspicious1"] = { en = "I heard boots.", de = "Ich hab Stiefel gehört." },
	["enemy.dwarf.alarm1"] = { en = "Claim jumpers! Stand fast!", de = "Diebe am Stollen! Haltet stand!" },
	["enemy.dwarf.lost1"] = { en = "Slipped off, eh?", de = "Verdrückt, was?" },
	["enemy.dwarf.taunt1"] = { en = "And stay out!", de = "Und bleib draußen!" },
	["enemy.dwarf.flee1"] = { en = "Back to the line!", de = "Zurück in die Reihe!" },
	["enemy.dwarf.help1"] = { en = "Lend me an axe here!", de = "Her mit einer Axt!" },
	["enemy.elf.suspicious1"] = { en = "The leaves moved...", de = "Die Blätter regen sich ..." },
	["enemy.elf.alarm1"] = { en = "I see you.", de = "Ich sehe dich." },
	["enemy.elf.lost1"] = { en = "You cannot hide for long.", de = "Lange bleibst du nicht verborgen." },
	["enemy.elf.taunt1"] = { en = "Too slow.", de = "Zu langsam." },
	["enemy.elf.flee1"] = { en = "Another day.", de = "Ein andermal." },
	["enemy.elf.help1"] = { en = "Cover me!", de = "Deck mich!" },
	["enemy.undead.alarm1"] = { en = "The living... here...", de = "Lebende ... hier ..." },
	["enemy.undead.lost1"] = { en = "I can wait.", de = "Ich kann warten." },
	["enemy.undead.taunt1"] = { en = "You will return.", de = "Du kommst wieder." },
	["enemy.undead.charge1"] = { en = "Kneel.", de = "Knie nieder." },
	["enemy.undead.phase1"] = {
		en = "Death has already failed once.",
		de = "Der Tod ist schon einmal gescheitert.",
	},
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
