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

	-- Quest panel of the touch HUD: name and objectives by quest id (QuestDefs).
	["quest.goblin_trouble.name"] = { en = "Goblin Trouble", de = "Goblinplage" },
	["quest.goblin_trouble.goal1"] = { en = "Defeat goblins", de = "Besiege Goblins" },
	["quest.gathering_supplies.name"] = { en = "Gathering Supplies", de = "Vorräte sammeln" },
	["quest.gathering_supplies.goal1"] = { en = "Gather wood", de = "Sammle Holz" },
	["quest.gathering_supplies.goal2"] = { en = "Gather stone", de = "Sammle Stein" },
	["quest.first_blade.name"] = { en = "First Blade", de = "Die erste Klinge" },
	["quest.first_blade.goal1"] = { en = "Craft a wooden sword", de = "Baue ein Holzschwert" },
	["quest.leather_cap.name"] = { en = "Leather Cap", de = "Die Lederkappe" },
	["quest.leather_cap.goal1"] = { en = "Craft a leather cap", de = "Fertige eine Lederkappe" },
	["quest.make_camp.name"] = { en = "Make Camp", de = "Ein Lager errichten" },
	["quest.make_camp.goal1"] = { en = "Build a campfire", de = "Baue ein Lagerfeuer" },
	["quest.torfestung.name"] = { en = "Gate of Bandits", de = "Das Tor der Banditen" },
	["quest.torfestung.goal1"] = { en = "Defeat the bandits", de = "Besiege die Banditen" },

	-- Touch HUD and its menu.
	["touch.attack"] = { en = "Attack", de = "Angriff" },
	["touch.draw"] = { en = "Draw", de = "Spannen" },
	["touch.shoot"] = { en = "Shoot", de = "Schuss" },
	["touch.block"] = { en = "Block", de = "Block" },
	["touch.sprint"] = { en = "Sprint", de = "Sprint" },
	["touch.dodge"] = { en = "Roll", de = "Rolle" },
	["touch.sneak"] = { en = "Sneak", de = "Ducken" },
	["touch.weapon"] = { en = "Weapon", de = "Waffe" },
	["touch.heal"] = { en = "Heal", de = "Heilen" },
	["touch.cast"] = { en = "Cast", de = "Zauber" },
	["touch.throw"] = { en = "Throw", de = "Wurf" },
	["touch.nextSpell"] = { en = "Next", de = "Weiter" },
	["touch.menu"] = { en = "Menu", de = "Menü" },
	["touch.close"] = { en = "Close", de = "Schließen" },
	["touch.inventory"] = { en = "Inventory", de = "Inventar" },
	["touch.crafting"] = { en = "Crafting", de = "Handwerk" },
	["touch.map"] = { en = "Map", de = "Karte" },
	["touch.quests"] = { en = "Quests", de = "Quests" },
	["touch.character"] = { en = "Character", de = "Charakter" },
	["touch.achievements"] = { en = "Achievements", de = "Erfolge" },
	["touch.realmExit"] = { en = "Leave", de = "Verlassen" },

	["race.title"] = { en = "Choose your character", de = "Wähle deine Figur" },
	["race.continue"] = { en = "Continue", de = "Weiter" },
	["race.Human.short"] = { en = "Human", de = "Mensch" },
	["race.Elf.short"] = { en = "Elf", de = "Elf" },
	["race.Dwarf.short"] = { en = "Dwarf", de = "Zwerg" },
	["race.Orc.short"] = { en = "Orc", de = "Ork" },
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
	["mission.first.guard_sub"] = { en = "He guards the chest.", de = "Er bewacht die Truhe." },
	["mission.first.chest_sub"] = { en = "The bandit is gone.", de = "Der Bandit ist weg." },
	["mission.first.exit"] = {
		en = "Bring the cap to Lantern Bridge",
		de = "Bring die Kappe zur Laternenbrücke",
	},
	["mission.first.exit_sub"] = { en = "Follow the lanterns.", de = "Folge den Laternen." },
	["mission.first.exit_far"] = {
		en = "Bring the cap to an extraction point",
		de = "Bring die Kappe zu einem Extraktionspunkt",
	},
	["mission.first.exit_far_sub"] = {
		en = "The run display shows the way.",
		de = "Die Expeditionsanzeige zeigt den Weg.",
	},
	-- Mini tutorial (TutorialRules.locKey; the {names} are filled with the real keys of the device).
	["mission.tutorial.move_mouse"] = {
		en = "{keys}: walk, mouse: look around. Follow the orange line.",
		de = "{keys}: laufen, Maus: umsehen. Folge der orangen Linie.",
	},
	["mission.tutorial.move_touch"] = {
		en = "Left thumb: walk, right thumb: look around. Follow the orange line.",
		de = "Linker Daumen: laufen, rechter Daumen: umsehen. Folge der orangen Linie.",
	},
	["mission.tutorial.move_gamepad"] = {
		en = "Left stick: walk, right stick: look around. Follow the orange line.",
		de = "Linker Stick: laufen, rechter Stick: umsehen. Folge der orangen Linie.",
	},
	["mission.tutorial.follow"] = {
		en = "Follow the orange line.",
		de = "Folge der orangen Linie.",
	},
	["mission.tutorial.attack_mouse"] = {
		en = "Press {weapon} for your weapon, left-click to attack.",
		de = "Taste {weapon}: Waffe ziehen, Linksklick: Angriff.",
	},
	["mission.tutorial.attack_touch"] = {
		en = "Tap your weapon slot, then tap the screen to attack.",
		de = "Tippe auf deine Waffe, dann auf den Bildschirm zum Angriff.",
	},
	["mission.tutorial.attack_gamepad"] = {
		en = "{weapon}: draw your weapon, {attack}: attack.",
		de = "{weapon}: Waffe ziehen, {attack}: Angriff.",
	},
	["mission.tutorial.heal_mouse"] = {
		en = "Low health! Step back, then press {heal} to heal.",
		de = "Wenig Leben! Geh zurück und heile dich mit {heal}.",
	},
	["mission.tutorial.heal_touch"] = {
		en = "Low health! Step back, then tap slot {slot} to heal.",
		de = "Wenig Leben! Geh zurück und tippe zum Heilen auf Platz {slot}.",
	},
	["mission.tutorial.heal_gamepad"] = {
		en = "Low health! Step back, then press {heal} to heal (no button selected).",
		de = "Wenig Leben! Geh zurück und drücke {heal} zum Heilen (keine Taste ausgewählt).",
	},
	["mission.tutorial.open_mouse"] = {
		en = "Hold {use} at the chest.",
		de = "Halte {use} an der Truhe.",
	},
	["mission.tutorial.open_touch"] = {
		en = "Hold the button at the chest.",
		de = "Halte die Taste an der Truhe.",
	},
	["mission.tutorial.open_gamepad"] = {
		en = "Hold {use} at the chest.",
		de = "Halte {use} an der Truhe.",
	},
	["mission.tutorial.inventory_mouse"] = {
		en = "Press {inventory} to see your new cap in the inventory.",
		de = "Drücke {inventory} und sieh dir deine Kappe im Inventar an.",
	},
	["mission.tutorial.inventory_touch"] = {
		en = 'Tap "Inventory" at the bottom to see your new cap.',
		de = 'Tippe unten auf "Inventory" und sieh dir deine Kappe an.',
	},
	["mission.tutorial.inventory_gamepad"] = {
		en = "Press {inventory} to see your new cap in the inventory (no button selected).",
		de = "Drücke {inventory} und sieh dir deine Kappe im Inventar an (keine Taste ausgewählt).",
	},
	["mission.tutorial.bridge"] = {
		en = "Follow the lanterns to the Lantern Bridge.",
		de = "Folge den Laternen zur Laternenbrücke.",
	},
	["mission.tutorial.exit_far"] = {
		en = "The arrow at the top right leads to an extraction point.",
		de = "Der Pfeil oben rechts führt zu einem Extraktionspunkt.",
	},
	["mission.tutorial.extract_mouse"] = {
		en = "Hold {use} here to extract.",
		de = "Halte hier {use}, um zu extrahieren.",
	},
	["mission.tutorial.extract_touch"] = {
		en = "Hold the button here to extract.",
		de = "Halte hier die Taste, um zu extrahieren.",
	},
	["mission.tutorial.extract_gamepad"] = {
		en = "Hold {use} here to extract.",
		de = "Halte hier {use}, um zu extrahieren.",
	},
	["mission.tutorial.stay"] = {
		en = "Stay close until the time is up.",
		de = "Bleib in der Nähe, bis die Zeit abgelaufen ist.",
	},
	["mission.tutorial.switch_on"] = {
		en = "Tutorial: On",
		de = "Tutorial: An",
	},
	["mission.tutorial.switch_off"] = {
		en = "Tutorial: Off",
		de = "Tutorial: Aus",
	},
	["mission.tutorial.switch_gamepad"] = {
		en = "[{select}, then A]",
		de = "[{select}, dann A]",
	},
	["mission.tutorial.target_guard"] = {
		en = "Bandit",
		de = "Bandit",
	},
	["mission.tutorial.target_chest"] = {
		en = "Chest",
		de = "Truhe",
	},
	["mission.first.exit_name"] = { en = "Lantern Bridge", de = "Laternenbrücke" },
	["mission.first.exit_action"] = { en = "Extract", de = "Extrahieren" },
	["mission.first.sign"] = {
		en = "Bandit at the cart. Follow the lanterns home.",
		de = "Bandit am Wagen. Folge den Laternen nach Hause.",
	},
	["mission.first.result"] = { en = "Extracted: {item}", de = "Extrahiert: {item}" },
	["mission.first.result_pending"] = {
		en = "Return to hub pending",
		de = "Rückkehr ins Zentrum steht noch aus",
	},
	["mission.first.result_next"] = {
		en = "Find out what the bandit camp is guarding.",
		de = "Finde heraus, was das Banditenlager bewacht.",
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

	-- Settlement window (EldoriaSettlement, issue #2): tabs, lists, workbench cards, hideout rows.
	["settle.title"] = { en = "Settlement", de = "Siedlung" },
	["settle.tab.stash"] = { en = "Chest", de = "Lager" },
	["settle.tab.bench"] = { en = "Workbench", de = "Werkbank" },
	["settle.tab.hideout"] = { en = "Hideout", de = "Versteck" },
	["settle.close"] = { en = "Close", de = "Schließen" },
	["settle.take"] = { en = "Take", de = "Nehmen" },
	["settle.store"] = { en = "Store", de = "Einlagern" },
	["settle.amount"] = { en = "Amount", de = "Menge" },
	["settle.amount_all"] = { en = "All", de = "Alle" },
	["settle.chest_title"] = {
		en = "Chest ({stacks}/{capacity} stacks)",
		de = "Truhe ({stacks}/{capacity} Stapel)",
	},
	["settle.bag_title"] = { en = "Inventory (can be stored)", de = "Inventar (einlagerbar)" },
	["settle.unavailable"] = { en = "Not available", de = "Nicht verfügbar" },
	["settle.chest_empty"] = { en = "The chest is empty.", de = "Die Truhe ist leer." },
	["settle.bag_empty"] = { en = "Nothing to store.", de = "Nichts zum Einlagern." },
	["settle.store_disabled"] = {
		en = "Storing is disabled outside Studio.",
		de = "Einlagern ist außerhalb von Studio gesperrt.",
	},
	["settle.no_answer"] = {
		en = "No answer from the server. Please reopen the chest.",
		de = "Keine Antwort vom Server. Bitte öffne die Truhe neu.",
	},
	["settle.not_loaded"] = {
		en = "Your inventory is not loaded yet.",
		de = "Dein Inventar ist noch nicht geladen.",
	},
	["settle.level_line"] = { en = "Workbench level {level}/{max}", de = "Werkbank Stufe {level}/{max}" },
	["settle.level_card"] = { en = "Level {level}", de = "Stufe {level}" },
	["settle.level_done"] = { en = "unlocked", de = "freigeschaltet" },
	["settle.level_next"] = { en = "Next", de = "Als Nächstes" },
	["settle.level_locked"] = { en = "Locked", de = "Gesperrt" },
	["settle.basic_recipes"] = { en = "Basic recipes", de = "Grundrezepte" },
	["settle.upgrade_title"] = { en = "Upgrade to level {level}", de = "Ausbau auf Stufe {level}" },
	["settle.upgrade"] = { en = "Upgrade workbench", de = "Werkbank ausbauen" },
	["settle.bench_max"] = { en = "Highest level reached.", de = "Höchste Stufe erreicht." },
	["settle.hideout_header"] = { en = "Your hideout grows", de = "Dein Versteck wächst" },
	["settle.cells"] = { en = "{count} stash cells", de = "{count} Lagerfelder" },
	["settle.stage_built"] = { en = "Stands on your plot", de = "Steht auf deinem Grundstück" },
	["settle.stage_later"] = { en = "Build the previous stage first", de = "Erst die vorige Stufe bauen" },
	["settle.hideout_hint"] = {
		en = "Only you can open your hideout chest. Visitors see your camp, not its contents.",
		de = "Nur du kannst deine Versteck-Truhe öffnen. Besucher sehen dein Lager, aber nicht den Inhalt.",
	},
	["settle.missing"] = { en = "Missing: {items}", de = "Es fehlt: {items}" },
	["settle.msg.deposited"] = { en = "Stored in the chest.", de = "In der Truhe eingelagert." },
	["settle.msg.withdrawn"] = { en = "Taken from the chest.", de = "Aus der Truhe genommen." },
	["settle.msg.upgraded"] = { en = "Workbench upgraded!", de = "Werkbank ausgebaut!" },
	["settle.msg.replayed"] = { en = "Already done.", de = "Schon erledigt." },
	["settle.msg.busy"] = { en = "Please wait a moment.", de = "Bitte einen Moment warten." },
	["settle.msg.rate-limited"] = { en = "Please wait a moment.", de = "Bitte einen Moment warten." },
	["settle.msg.travelling"] = {
		en = "The chest is locked while you are travelling.",
		de = "Die Truhe ist auf Reisen gesperrt.",
	},
	["settle.msg.not-loaded"] = {
		en = "Your inventory is not loaded yet.",
		de = "Dein Inventar ist noch nicht geladen.",
	},
	["settle.msg.dead"] = {
		en = "You cannot do that while dead.",
		de = "Das geht nicht, solange du tot bist.",
	},
	["settle.msg.out-of-range"] = {
		en = "You are too far away from the chest.",
		de = "Du bist zu weit von der Truhe entfernt.",
	},
	["settle.msg.unknown-item"] = {
		en = "That item does not exist.",
		de = "Diesen Gegenstand gibt es nicht.",
	},
	["settle.msg.invalid-quantity"] = { en = "Invalid amount.", de = "Ungültige Menge." },
	["settle.msg.stale-revision"] = {
		en = "The chest has changed. Please try again.",
		de = "Die Truhe hat sich geändert. Bitte versuche es noch einmal.",
	},
	["settle.msg.deposit-not-enabled"] = {
		en = "This item cannot be stored (only secured loot is allowed).",
		de = "Das kann nicht eingelagert werden (nur gesicherte Beute).",
	},
	["settle.msg.insufficient-inventory"] = {
		en = "You do not have enough of that.",
		de = "Du hast nicht genug davon.",
	},
	["settle.msg.insufficient-stash"] = {
		en = "The chest does not hold that many.",
		de = "So viele sind nicht in der Truhe.",
	},
	["settle.msg.insufficient-material"] = {
		en = "You lack the materials for that.",
		de = "Dir fehlen dafür die Materialien.",
	},
	["settle.msg.stash-full"] = { en = "The chest is full.", de = "Die Truhe ist voll." },
	["settle.msg.no-plot"] = {
		en = "No free plot is available right now.",
		de = "Gerade ist kein freies Grundstück verfügbar.",
	},
	["settle.msg.op-id-reused"] = {
		en = "That request was already used.",
		de = "Diese Anfrage wurde schon benutzt.",
	},
	["settle.msg.stage-skip"] = {
		en = "Build the previous stage first.",
		de = "Baue zuerst die vorige Stufe.",
	},
	["settle.msg.stage-duplicate"] = { en = "You already have that.", de = "Das hast du schon." },
	["settle.msg.invalid-stage"] = { en = "That stage does not exist.", de = "Diese Stufe gibt es nicht." },
	["settle.msg.max-level"] = {
		en = "The workbench is already at its highest level.",
		de = "Die Werkbank hat schon die höchste Stufe.",
	},
	["settle.msg.inventory-full"] = {
		en = "Inventory full. Nothing was taken.",
		de = "Inventar voll. Es wurde nichts genommen.",
	},
	["settle.msg.remove-failed"] = {
		en = "The items could not be removed. Nothing was changed.",
		de = "Die Gegenstände konnten nicht entfernt werden. Nichts wurde geändert.",
	},
	["settle.msg.grant-failed"] = {
		en = "The items could not be handed over. Nothing was changed.",
		de = "Die Gegenstände konnten nicht übergeben werden. Nichts wurde geändert.",
	},
	["settle.msg.upgrade-failed"] = {
		en = "Upgrade failed. Nothing was taken.",
		de = "Ausbau fehlgeschlagen. Es wurde nichts abgezogen.",
	},
	["settle.msg.purchase-failed"] = {
		en = "Building failed. Nothing was taken.",
		de = "Bau fehlgeschlagen. Es wurde nichts abgezogen.",
	},
	["settle.msg.unverified"] = {
		en = "The result could not be checked. Please look at your inventory.",
		de = "Das Ergebnis konnte nicht geprüft werden. Bitte sieh in dein Inventar.",
	},

	-- Quest log (EldoriaQuests, issue #2).
	["quests.title"] = { en = "Quests", de = "Aufgaben" },
	["quests.count"] = { en = "Quests ({done}/{total})", de = "Aufgaben ({done}/{total})" },
	["quests.close"] = { en = "Close", de = "Schließen" },
	["quests.empty"] = { en = "No quests yet.", de = "Noch keine Aufgaben." },
	["quests.reward"] = { en = "Reward", de = "Belohnung" },
	["quests.hint"] = { en = "L closes this window", de = "L schließt dieses Fenster" },
	["quests.status.pending"] = { en = "Not started", de = "Nicht begonnen" },
	["quests.status.active"] = { en = "In progress", de = "Läuft" },
	["quests.status.ready"] = { en = "Complete", de = "Abgeschlossen" },
	["quests.status.done"] = { en = "Done", de = "Erledigt" },
	["quests.verb.kill"] = { en = "Defeat {target}", de = "{target} besiegen" },
	["quests.verb.craft"] = { en = "Craft {target}", de = "{target} herstellen" },
	["quests.verb.gather"] = { en = "Gather {target}", de = "{target} sammeln" },
	["quests.verb.use"] = { en = "Use {target}", de = "{target} benutzen" },
	["quests.verb.build"] = { en = "Build {target}", de = "{target} bauen" },
	["quests.verb.clear"] = { en = "Defeat {target}", de = "{target} besiegen" },
	["quests.verb.other"] = { en = "Do {target}", de = "{target} erledigen" },
	["quests.target.Goblin"] = { en = "Goblin", de = "Goblins" },
	["quests.target.Campfire"] = { en = "Campfire", de = "Lagerfeuer" },
	["quests.target.torfestung"] = { en = "Bandits at the gate fortress", de = "Banditen der Torfestung" },
	["quests.goblin_trouble.name"] = { en = "Goblin Trouble", de = "Goblin-Ärger" },
	["quests.goblin_trouble.desc"] = {
		en = "Goblins raid the Greenvale paths. Defeat three of them.",
		de = "Goblins überfallen die Wege von Greenvale. Besiege drei von ihnen.",
	},
	["quests.gathering_supplies.name"] = { en = "Gathering Supplies", de = "Vorräte sammeln" },
	["quests.gathering_supplies.desc"] = {
		en = "Gather wood and stone for the settlement.",
		de = "Sammle Holz und Stein für die Siedlung.",
	},
	["quests.first_blade.name"] = { en = "First Blade", de = "Die erste Klinge" },
	["quests.first_blade.desc"] = {
		en = "Craft a wooden sword from four pieces of wood.",
		de = "Stelle ein Holzschwert aus vier Stück Holz her.",
	},
	["quests.leather_cap.name"] = { en = "Leather Cap", de = "Lederkappe" },
	["quests.leather_cap.desc"] = {
		en = "Craft a leather cap at the workbench. The recipe needs workbench level 2: upgrade it in the settlement chest first.",
		de = "Stelle an der Werkbank eine Lederkappe her. Das Rezept braucht Werkbank Stufe 2: Baue sie zuerst in der Siedlung aus.",
	},
	["quests.make_camp.name"] = { en = "Make Camp", de = "Lager aufschlagen" },
	["quests.make_camp.desc"] = {
		en = "Build a campfire on your hideout plot in the settlement. A tent or a house counts too.",
		de = "Baue ein Lagerfeuer auf deinem Grundstück in der Siedlung. Ein Zelt oder ein Haus zählt auch.",
	},
	["quests.torfestung.name"] = { en = "Gate of Bandits", de = "Die Torfestung" },
	["quests.torfestung.desc"] = {
		en = "Bandits hold the gate fortress in Vier Reiche. Travel there and defeat four of them.",
		de = "Banditen halten die Torfestung in Vier Reiche. Reise dorthin und besiege vier von ihnen.",
	},

	-- Item names (display only; the id stays the key everywhere else). Without an entry the ItemData name is shown.
	["item.Wood"] = { en = "Wood", de = "Holz" },
	["item.Stone"] = { en = "Stone", de = "Stein" },
	["item.IronOre"] = { en = "Iron Ore", de = "Eisenerz" },
	["item.Herb"] = { en = "Glowfern", de = "Leuchtfarn" },
	["item.WolfPelt"] = { en = "Wolf Pelt", de = "Wolfspelz" },
	["item.Elderwood"] = { en = "Elderwood", de = "Ältestenholz" },
	["item.Moonpetal"] = { en = "Moonpetal", de = "Mondblüte" },
	["item.Glowcap"] = { en = "Glowcap", de = "Leuchtkappe" },
	["item.BanditCoin"] = { en = "Gold", de = "Gold" },
	["item.WoodenSword"] = { en = "Wooden Sword", de = "Holzschwert" },
	["item.StoneAxe"] = { en = "Stone Axe", de = "Steinaxt" },
	["item.WoodenShield"] = { en = "Wooden Shield", de = "Holzschild" },
	["item.IronSword"] = { en = "Iron Sword", de = "Eisenschwert" },
	["item.ElderStaff"] = { en = "Elder Staff", de = "Ältestenstab" },
	["item.Bandage"] = { en = "Bandage", de = "Verband" },
	["item.HealingSalve"] = { en = "Healing Salve", de = "Heilsalbe" },
	["item.MoonSalve"] = { en = "Moon Salve", de = "Mondsalbe" },
	["item.RepairKit"] = { en = "Repair Kit", de = "Reparaturset" },
	["item.LeatherCap"] = { en = "Leather Cap", de = "Lederkappe" },
	["item.LeatherJerkin"] = { en = "Leather Jerkin", de = "Lederwams" },
	["item.IronHelm"] = { en = "Iron Helm", de = "Eisenhelm" },
	["item.CopperRing"] = { en = "Copper Ring", de = "Kupferring" },
	["item.WardAmulet"] = { en = "Ward Amulet", de = "Schutzamulett" },

	-- Character look (EldoriaLookPanel, issue #338).
	["loot.takeOne"] = { en = "Take one", de = "Eins nehmen" },
	["loot.touchHint"] = {
		en = "Tap an entry: take the stack. Turn on Take one to take a single unit.",
		de = "Eintrag antippen: Stapel nehmen. Mit Eins nehmen holst du nur eine Einheit.",
	},
	-- Gamepad hint lines (button symbols of a PlayStation pad).
	["grid.padHint"] = {
		en = "□ Use  △ Rotate  L1/R1 Switch  ○ Close",
		de = "□ Benutzen  △ Drehen  L1/R1 Wechseln  ○ Schließen",
	},
	["loot.padHint"] = {
		en = "✕ Take  □ Take one  △ Take all  L1/R1 Switch  ○ Close",
		de = "✕ Nehmen  □ Eins nehmen  △ Alles nehmen  L1/R1 Wechseln  ○ Schließen",
	},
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

-- Display name of an item: the "item.<id>" text in the player's language, else `fallback` (the ItemData name), else the id.
function Loc.itemName(itemId: string, fallback: any, localeId: any): string
	local text = Loc.format("item." .. itemId, nil, localeId)
	if text ~= nil then
		return text
	end
	if type(fallback) == "string" and fallback ~= "" then
		return fallback
	end
	return itemId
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
