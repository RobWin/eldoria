--!strict
-- Slice 3a: draw/release hardening of the REAL vendor systems/Combat.luau (SC-03 stays open: Lune only, fake
-- clock, fake characters, Tools, signals and ledger; nothing here ran in Studio).
-- `silent` changes the fake state WITHOUT firing the engine signals: the release must refuse on state alone.
-- Subject: { newCombat, newArcher, config = BowConfig, Vector3 }.
type Case = { name: string, run: (any) -> () }

local BOW = "TestBow"
local OTHER_BOW = "OtherBow"
local AMMO = "TestAmmo"
local ATTRIBUTE = "EldoriaBowDrawStart"
local DRAW_TIME = 0.2
local COOLDOWN = 5
local MAX_AGE = 10

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function bowDef(id: string): any
	return {
		id = id,
		weaponKind = "bow",
		weaponDamage = 10,
		weaponDrawTime = DRAW_TIME,
		weaponCooldown = COOLDOWN,
		weaponMaxRange = 40,
		weaponAmmo = AMMO,
	}
end

-- A started Combat plus an archer holding the bow, with shorthands for the remotes.
local function setup(s: any, options: any?): any
	local rec = s.newCombat({ [BOW] = bowDef(BOW), [OTHER_BOW] = bowDef(OTHER_BOW), [AMMO] = { id = AMMO } })
	rec.module.start(options or { bow = true })
	local archer = s.newArcher()
	local t = { rec = rec, archer = archer, player = archer.player, tool = archer.hold(BOW) }
	function t.draw()
		rec.handlers.BowDraw[1](archer.player)
	end
	function t.release()
		rec.handlers.BowRelease[1](archer.player, s.Vector3.new(0, 3, -30), 1)
	end
	-- The BowState payloads, in order, as "state" or "state:reason".
	function t.states(): { string }
		local out = {}
		for _, entry in ipairs(rec.fired) do
			if entry.name == "BowState" then
				expect(entry.player == archer.player, "BowState goes to the owner")
				local reason = entry.payload.reason
				table.insert(out, entry.payload.state .. (if reason then ":" .. reason else ""))
			end
		end
		return out
	end
	function t.count(state: string): number
		local n = 0
		for _, value in ipairs(t.states()) do
			if value == state then
				n += 1
			end
		end
		return n
	end
	function t.attribute(): any
		return archer.player.Character:GetAttribute(ATTRIBUTE)
	end
	return t
end

local function expectNoShot(t: any, label: string)
	expect(#t.rec.removed == 0, label .. ": no ammo spent")
	expect(t.rec.raycasts == 0, label .. ": no arrow simulated, so no damage")
	expect(t.count("fired") == 0, label .. ": nothing fired")
end

-- Positive control: a full draw and release from the current state fires and spends exactly one.
-- Runs well inside COOLDOWN, so it also proves that the refusals before it did not start the cooldown.
local function expectShot(t: any, label: string)
	local spent, fired = #t.rec.removed, t.count("fired")
	t.rec.advance(0.3)
	t.draw()
	expect(t.attribute() == t.rec.now + 5000, label .. ": the attribute holds the server time of the draw")
	t.rec.advance(DRAW_TIME)
	t.release()
	expect(#t.rec.removed == spent + 1, label .. ": control shot spends exactly one")
	local last = t.rec.removed[#t.rec.removed]
	expect(last.itemId == AMMO and last.qty == 1 and last.player == t.player, label .. ": one unit of ammo")
	expect(t.count("fired") == fired + 1, label .. ": control shot fired")
	expect(t.rec.raycasts > 0, label .. ": control shot simulated")
	expect(t.attribute() == nil, label .. ": attribute cleared by the shot")
	expect(#t.rec.timers == 0, label .. ": no timer left")
end

-- One row per way a draw ends early. `act` runs while drawing; `restore` makes the archer able to shoot again.
type End = { label: string, reason: string, act: (t: any, silent: boolean) -> (), restore: (t: any) -> () }
local ENDS: { End } = {
	{
		label = "death",
		reason = "died",
		act = function(t, silent)
			t.archer.die(silent)
		end,
		restore = function(t)
			t.archer.respawn()
			t.archer.hold(BOW)
		end,
	},
	{
		label = "respawn",
		reason = "respawned",
		act = function(t, silent)
			t.archer.respawn(silent)
			t.archer.hold(BOW)
		end,
		restore = function() end,
	},
	{
		label = "unequip",
		reason = "unequipped",
		act = function(t, silent)
			t.archer.hold(nil, silent)
		end,
		restore = function(t)
			t.archer.hold(BOW)
		end,
	},
	{
		label = "swap to another Tool of the same bow item",
		reason = "unequipped",
		act = function(t, silent)
			t.archer.hold(BOW, silent)
		end,
		restore = function() end,
	},
	{
		label = "swap to another bow item",
		reason = "unequipped",
		act = function(t, silent)
			t.archer.hold(OTHER_BOW, silent)
		end,
		restore = function() end,
	},
}

local cases: { Case } = {
	{
		name = "Bow draw: production config creates no bow remote, Studio config creates all four",
		run = function(s)
			local names = { "BowDraw", "BowRelease", "BowState", "BowShot" }
			local live = s.newCombat({})
			live.module.start({ bow = s.config.isEnabled(false) })
			local studio = s.newCombat({})
			studio.module.start({ bow = s.config.isEnabled(true) })
			for _, name in ipairs(names) do
				expect(table.find(live.created, name) == nil, "live server: no " .. name)
				expect(table.find(studio.created, name) ~= nil, "Studio: " .. name .. " exists")
			end
		end,
	},
	{
		name = "Bow draw: happy path sends drawing then fired, spends one, replayed release spends nothing",
		run = function(s)
			local t = setup(s)
			t.draw()
			expect(t.attribute() == t.rec.now + 5000, "attribute = server time, not os.clock")
			t.rec.advance(DRAW_TIME)
			t.release()
			t.release()
			t.rec.advance(COOLDOWN + 1) -- the cooldown is not what stops the replay
			t.release()
			expect(#t.rec.removed == 1, "exactly one spend")
			expect(t.count("fired") == 1, "exactly one shot")
			expect(
				table.concat(t.states(), ",") == "drawing,fired,rejected:no_draw,rejected:no_draw",
				table.concat(t.states(), ",")
			)
			expect(t.attribute() == nil, "attribute cleared")
			expectShot(t, "after the replay")
		end,
	},
	{
		name = "Bow draw: a release re-entering from the ammo spend finds no draw",
		run = function(s)
			local t = setup(s)
			t.draw()
			t.rec.advance(DRAW_TIME)
			local entered = 0
			t.rec.onRemove = function()
				entered += 1
				if entered < 5 then
					t.release()
				end
			end
			t.release()
			expect(entered == 1, "the re-entrant release did not reach the spend")
			expect(t.count("rejected:no_draw") == 1, "the re-entrant release was refused")
			expect(#t.rec.removed == 1, "one spend despite re-entry")
			expect(t.count("fired") == 1, "one shot despite re-entry")
		end,
	},
	{
		name = "Bow draw: death, respawn, unequip and tool swap clear draw and attribute eagerly",
		run = function(s)
			for _, row in ipairs(ENDS) do
				local t = setup(s)
				local character = t.player.Character
				t.draw()
				expect(character:GetAttribute(ATTRIBUTE) ~= nil, row.label .. ": drawing")
				t.rec.advance(DRAW_TIME)
				row.act(t, false)
				expect(
					character:GetAttribute(ATTRIBUTE) == nil,
					row.label .. ": attribute cleared by the signal"
				)
				expect(t.count("cancelled:" .. row.reason) == 1, row.label .. ": owner told once")
				expect(#t.rec.timers == 0, row.label .. ": timer cancelled")
				t.release()
				expectNoShot(t, row.label)
				row.restore(t)
				t.release()
				expectNoShot(t, row.label .. ", release after recovery")
				expectShot(t, row.label)
			end
		end,
	},
	{
		name = "Bow draw: the release refuses a stale draw without any engine signal",
		run = function(s)
			for _, row in ipairs(ENDS) do
				local t = setup(s)
				local character = t.player.Character
				t.draw()
				t.rec.advance(DRAW_TIME)
				row.act(t, true)
				expect(character:GetAttribute(ATTRIBUTE) ~= nil, row.label .. ": no signal, still marked")
				t.release()
				expectNoShot(t, row.label)
				expect(character:GetAttribute(ATTRIBUTE) == nil, row.label .. ": refused release clears it")
				expect(#t.rec.timers == 0, row.label .. ": timer cancelled")
				row.restore(t)
				expectShot(t, row.label)
			end
		end,
	},
	{
		name = "Bow draw: a BowDraw replaces a stale draw instead of refusing it",
		run = function(s)
			local t = setup(s)
			t.draw()
			t.rec.advance(DRAW_TIME)
			t.archer.hold(BOW, true) -- a new Tool instance, no signal
			t.draw()
			expect(t.count("cancelled:unequipped") == 1, "old draw cancelled")
			expect(t.count("drawing") == 2, "new draw accepted")
			t.rec.advance(DRAW_TIME)
			t.release()
			expect(#t.rec.removed == 1 and t.count("fired") == 1, "the new draw fires once")
		end,
	},
	{
		name = "Bow draw: disconnect clears draw, attribute, timer and listeners",
		run = function(s)
			local t = setup(s)
			t.draw()
			t.rec.playerRemoving:Fire(t.player)
			expect(t.attribute() == nil, "attribute cleared")
			expect(#t.rec.timers == 0, "timer cancelled")
			expect(t.player.CharacterAdded.count() == 0, "CharacterAdded disconnected")
			expect(t.player.Character.humanoid.Died.count() == 0, "Died disconnected")
			expect(t.tool.Unequipped.count() == 0, "Unequipped disconnected")
			expect(t.tool.AncestryChanged.count() == 0, "AncestryChanged disconnected")
			t.rec.advance(DRAW_TIME)
			t.release()
			expectNoShot(t, "after disconnect")
			expectShot(t, "disconnect")
		end,
	},
	{
		name = "Bow draw: a lost release expires by timer; a late release is refused",
		run = function(s)
			local t = setup(s)
			t.draw()
			t.rec.advance(MAX_AGE - 0.1)
			expect(t.attribute() ~= nil, "a held draw stays open before the limit")
			t.rec.advance(0.1)
			expect(t.attribute() == nil, "the timer cleared the attribute")
			expect(t.count("cancelled:expired") == 1, "owner told")
			t.release()
			expectNoShot(t, "expired by timer")

			-- Timer late: only the clock moves. The release itself must see the age.
			t.rec.advance(0.3)
			t.draw()
			t.rec.now += MAX_AGE
			expect(t.attribute() ~= nil, "the timer has not run")
			t.release()
			expectNoShot(t, "expired at release")
			expect(t.attribute() == nil, "the refused release cleared the attribute")

			-- Same for the next BowDraw: it replaces the expired draw.
			t.rec.advance(0.3)
			t.draw()
			t.rec.now += MAX_AGE
			t.draw()
			expect(t.count("cancelled:expired") == 3, "expired draw cancelled by the next draw")
			t.rec.advance(DRAW_TIME)
			t.release()
			expect(#t.rec.removed == 1, "the replacing draw fires")
		end,
	},
	{
		name = "Bow draw: a bow missing from the ledger is refused at draw and at release",
		run = function(s)
			local t = setup(s)
			t.rec.notOwned[BOW] = true
			t.draw()
			expect(t.attribute() == nil, "no draw without ownership")
			expect(t.count("rejected:not_owned") == 1, "draw refused")
			t.rec.advance(DRAW_TIME)
			t.release()
			expectNoShot(t, "not owned at draw")

			t.rec.notOwned[BOW] = nil
			t.rec.advance(0.3)
			t.draw()
			expect(t.attribute() ~= nil, "owned again: draw accepted")
			t.rec.notOwned[BOW] = true
			t.rec.advance(DRAW_TIME)
			t.release()
			expectNoShot(t, "ownership lost while drawing")
			expect(t.attribute() == nil, "draw cleared")
			expect(t.count("cancelled:not_owned") == 1, "owner told")

			t.rec.notOwned[BOW] = nil
			expectShot(t, "ownership")
		end,
	},
	{
		name = "Bow draw: the held Tool must carry _ItemId; its name alone is not an identity",
		run = function(s)
			local t = setup(s)
			t.tool:SetAttribute("_ItemId", nil) -- tool.Name still names the bow
			t.draw()
			expect(t.count("rejected:not_owned") == 1 and t.attribute() == nil, "refused at draw")
			t.tool:SetAttribute("_ItemId", BOW)
			t.rec.advance(0.3)
			t.draw()
			t.rec.advance(DRAW_TIME)
			t.tool:SetAttribute("_ItemId", OTHER_BOW)
			t.release()
			expectNoShot(t, "identity changed while drawing")
			t.tool:SetAttribute("_ItemId", BOW)
			expectShot(t, "identity")
		end,
	},
	{
		name = "Bow draw: the injected owns option decides; an error or a non-true answer refuses",
		run = function(s)
			local answer: any = nil
			local asked: { any } = {}
			local t = setup(s, {
				bow = true,
				owns = function(player: any, itemId: string): any
					table.insert(asked, { player = player, itemId = itemId })
					if answer == "raise" then
						error("ledger down")
					end
					return answer
				end,
			})
			for _, value in ipairs({ false, "raise", 1, "yes" } :: { any }) do
				answer = value
				t.rec.advance(0.3)
				t.draw()
				expect(t.attribute() == nil, "refused for " .. tostring(value))
			end
			expect(asked[1].player == t.player and asked[1].itemId == BOW, "asked for the held bow")
			answer = true
			t.rec.notOwned[BOW] = true -- the default ledger is not consulted
			expectShot(t, "owns")
			local other = s.newCombat({})
			expect(not pcall(other.module.start, { bow = true, owns = "yes" }), "owns must be a function")
		end,
	},
	{
		name = "Bow draw: a closed attack gate refuses draw and release with attack_locked, at no cost",
		run = function(s)
			local t = setup(s)
			local open = false
			t.rec.module.setAttackGate(function(player: any): any
				return open and player == t.player
			end)
			t.draw()
			expect(t.count("drawing") == 0 and t.attribute() == nil, "no draw behind the closed gate")
			expect(t.count("rejected:attack_locked") == 1, "draw refused with a reason")
			open = true
			t.rec.advance(0.3)
			t.draw()
			expect(t.count("drawing") == 1, "draw accepted with the gate open")
			t.rec.advance(DRAW_TIME)
			open = false
			t.release()
			expectNoShot(t, "gate closed at release")
			expect(t.count("cancelled:attack_locked") == 1, "the refused release ends the draw")
			expect(t.count("rejected:attack_locked") == 2, "release refused with a reason")
			expect(t.attribute() == nil and #t.rec.timers == 0, "nothing left of the draw")
			open = true
			t.release()
			expectNoShot(t, "the ended draw cannot be released later")
			expectShot(t, "gate open again")
		end,
	},
	{
		name = "Bow draw: cancelDraw (accepted dodge) ends the draw; the charge does not survive the roll",
		run = function(s)
			local t = setup(s)
			t.rec.module.cancelDraw(t.player, "dodged")
			expect(#t.states() == 0, "no draw: no effect")
			t.draw()
			t.rec.advance(DRAW_TIME)
			t.rec.module.cancelDraw(t.player, "dodged")
			expect(t.count("cancelled:dodged") == 1, "owner told")
			expect(t.attribute() == nil and #t.rec.timers == 0, "attribute and timer cleared")
			t.rec.advance(1)
			t.release()
			expectNoShot(t, "release after the roll")
			expectShot(t, "a new draw after the roll")
		end,
	},
	{
		name = "Bow draw: BowDraw is rate-bounded and refused while already drawing",
		run = function(s)
			local t = setup(s)
			t.draw()
			t.rec.advance(DRAW_TIME)
			local stamped = t.attribute()
			t.draw()
			expect(t.count("rejected:already_drawing") == 1, "second draw refused")
			expect(t.attribute() == stamped, "the first draw keeps its start")
			t.release()
			expect(#t.rec.removed == 1, "the first draw still fires")

			-- Draw, unequip, re-equip and draw again within 0.1 s: refused; after it: accepted.
			local u = setup(s)
			u.draw()
			u.archer.hold(BOW)
			u.rec.advance(0.05)
			u.draw()
			expect(u.count("drawing") == 1 and u.attribute() == nil, "draw inside 0.1 s refused")
			expect(u.count("rejected:rate_limited") == 1, "with a reason")
			u.rec.advance(0.06)
			u.draw()
			expect(u.count("drawing") == 2 and u.attribute() ~= nil, "draw after 0.1 s accepted")
		end,
	},
	{
		name = "Bow draw: refused shots do not start the cooldown, an accepted one does",
		run = function(s)
			local t = setup(s)
			t.rec.removeResult = false
			t.draw()
			t.rec.advance(DRAW_TIME)
			t.release()
			expect(#t.rec.removed == 1 and t.count("fired") == 0, "out of ammo: asked once, not fired")
			expect(t.count("cancelled:ammo") == 1 and t.count("rejected:ammo") == 1, "ammo reported")
			expect(t.attribute() == nil and t.rec.raycasts == 0, "no arrow, attribute cleared")
			t.rec.removeResult = true

			t.rec.loaded = false
			t.rec.advance(0.3)
			t.draw()
			t.rec.advance(DRAW_TIME)
			t.release()
			expect(#t.rec.removed == 1, "profile not loaded: the ledger is not touched")
			expect(t.count("cancelled:unavailable") == 1 and t.attribute() == nil, "load gate reported")
			t.rec.loaded = true

			expectShot(t, "inside the cooldown of the refused shots")
			t.rec.advance(0.3)
			t.draw()
			t.rec.advance(DRAW_TIME)
			t.release()
			expect(t.count("fired") == 1 and #t.rec.removed == 2, "the accepted shot started the cooldown")
			expect(
				t.count("cancelled:cooldown") == 1 and t.attribute() == nil,
				"cooldown refusal clears the draw"
			)
			t.rec.advance(COOLDOWN)
			expectShot(t, "after the cooldown")
		end,
	},
	{
		name = "Bow draw: rejects are bounded to one BowState per 0.25 s and player",
		run = function(s)
			local t = setup(s)
			for _ = 1, 50 do
				t.release()
				t.draw()
				t.archer.hold(nil)
			end
			local function rejects(): number
				local n = 0
				for _, value in ipairs(t.states()) do
					if string.sub(value, 1, 8) == "rejected" then
						n += 1
					end
				end
				return n
			end
			expect(rejects() == 1, "one reject for 100 requests, got " .. rejects())
			t.rec.advance(0.24)
			t.release()
			expect(rejects() == 1, "still inside the window")
			t.rec.advance(0.02)
			t.release()
			expect(rejects() == 2, "the next window reports again")
			t.archer.hold(BOW)
			expectShot(t, "reject bound")
		end,
	},
	{
		name = "Bow ammo resolver: decides the arrow that is spent and shown; junk and errors keep the bow's own",
		run = function(s)
			local answer: any = nil
			local function shot(resolver: any): (string, any)
				local rec = s.newCombat({
					[BOW] = bowDef(BOW),
					[AMMO] = { id = AMMO, ammoDamage = 1 },
					Heavy = { id = "Heavy", ammoDamage = 2 },
					Stone = { id = "Stone" },
				})
				rec.module.start({ bow = true })
				rec.module.setAmmoResolver(resolver)
				local archer = s.newArcher()
				archer.hold(BOW)
				rec.players = { archer.player }
				rec.handlers.BowDraw[1](archer.player)
				rec.advance(DRAW_TIME)
				rec.handlers.BowRelease[1](archer.player, s.Vector3.new(0, 3, -30), 1)
				expect(#rec.removed == 1, "one unit spent")
				return rec.removed[1].itemId, rec
			end
			local function resolver(_player: any, itemId: any): any
				expect(itemId == BOW, "asked for the drawn bow")
				return answer
			end
			expect(shot(nil) == AMMO, "no resolver")
			answer = "Heavy"
			local spent, rec = shot(resolver)
			expect(spent == "Heavy", "the chosen arrow")
			local shown = 0
			for _, entry in ipairs(rec.fired) do
				if entry.name == "BowShot" then
					shown += 1
					expect(entry.payload.ammoId == "Heavy", "the clients learn which")
				end
			end
			expect(shown >= 1, "BowShot sent")
			for _, bad in ipairs({ "Stone", "Unknown", "", 5, {} } :: { any }) do
				answer = bad
				expect(shot(resolver) == AMMO, "junk: " .. tostring(bad))
			end
			expect(shot(function()
				error("x")
			end) == AMMO, "an error")
			expect(not pcall(s.newCombat({}).module.setAmmoResolver, true), "only a function or nil")
		end,
	},
}

return cases
