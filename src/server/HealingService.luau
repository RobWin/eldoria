--!strict
-- Server owner of a healing item use: one channel per player with one timer. The item is consumed and the
-- health applied only when the channel completes; every cancel keeps the item. Rules: HealingUse. All world
-- access is injected, nothing here yields.
--
-- deps:
--   rules                                    HealingUse
--   item(itemId) -> definition or nil
--   held(player, itemId) -> number           live inventory
--   body(player) -> { character, health, maxHealth } or nil    nil = no living character
--   canAct(player) -> boolean                false while rolling, recovering, blocking or guard broken
--   consume(player, itemId) -> boolean       removes exactly one unit or answers false
--   setHealth(player, health)
--   completed(player, itemId)                counters, after the heal
--   cancelDraw(player)                       ends an open bow draw
--   watch(player, character, onHealth(health), onCancel(reason)) -> stop    only during a use
--   publish(player, character, itemId?, endsAt?, seconds?)     nil item = no use
--   publishReady(player, readyAt)            end of the cooldown, server time
--   now() -> seconds, serverNow() -> server time, delay(seconds, fn) -> cancel
--   notify(player, text, color)

local HealingService = {}

type Use = {
	itemId: string,
	character: any,
	health: number, -- highest health seen during the use: anything below it is damage
	stopTimer: (() -> ())?,
	stopWatch: (() -> ())?,
}

-- No text: the player sees the reason anyway.
local CANCEL_TEXT: { [string]: string } = {
	damage = "you took damage",
	attack = "you attacked",
	dodge = "you dodged",
	block = "you raised your shield",
	away = "you are leaving",
	full = "you are at full health",
	gone = "the item is gone",
}

function HealingService.new(deps: any): any
	local rules = deps.rules
	local self: any = {}
	local uses: { [any]: Use } = {}
	local readyAt: { [any]: number } = {}
	-- Leaving a run or travelling. Injected by setAwayCheck once those systems exist; closed until then.
	local isAway: (player: any) -> boolean = function(_player)
		return true
	end

	function self.setAwayCheck(fn: (player: any) -> boolean)
		isAway = fn
	end

	function self.isUsing(player: any): boolean
		return uses[player] ~= nil
	end

	local function stop(player: any, use: Use)
		uses[player] = nil
		if use.stopTimer then
			use.stopTimer()
		end
		if use.stopWatch then
			use.stopWatch()
		end
		deps.publish(player, use.character, nil)
	end

	function self.cancel(player: any, reason: string)
		local use = uses[player]
		if use == nil then
			return
		end
		stop(player, use)
		local text = CANCEL_TEXT[reason]
		if text then
			deps.notify(player, "Healing stopped: " .. text .. ".", "yellow")
		end
	end

	-- Why the use may not complete now; every check of the start is repeated.
	local function problem(player: any, use: Use, body: any): string?
		if body == nil then
			return "dead"
		elseif body.character ~= use.character then
			return "respawn"
		elseif isAway(player) then
			return "away"
		elseif rules.isDamage(use.health, body.health) then
			return "damage"
		elseif not deps.canAct(player) then
			return "block"
		elseif rules.isFull(body.health, body.maxHealth) then
			return "full"
		end
		return nil
	end

	local function complete(player: any, use: Use)
		if uses[player] ~= use then
			return -- a stale timer
		end
		use.stopTimer = nil -- it is the one running now
		local body = deps.body(player)
		local reason = problem(player, use, body)
		if reason == nil and deps.held(player, use.itemId) < 1 then
			reason = "gone"
		end
		if reason then
			self.cancel(player, reason)
			return
		end
		stop(player, use)
		if deps.consume(player, use.itemId) ~= true then
			deps.notify(player, "Healing stopped: " .. CANCEL_TEXT.gone .. ".", "yellow")
			return
		end
		local def = deps.item(use.itemId)
		deps.setHealth(player, rules.healed(body.health, body.maxHealth, def.healFraction))
		readyAt[player] = deps.now() + rules.COOLDOWN_SECONDS
		deps.publishReady(player, deps.serverNow() + rules.COOLDOWN_SECONDS)
		deps.completed(player, use.itemId)
		deps.notify(player, "Used " .. def.Name .. ".", "green")
	end

	local function refuse(player: any, text: string, code: string): (boolean, string)
		deps.notify(player, text, "yellow")
		return false, code
	end

	-- Starts a use. Returns true, or false and a code. A request during a running use is ignored.
	function self.use(player: any, itemId: any): (boolean, string?)
		if uses[player] ~= nil then
			return false, "using"
		end
		local def = deps.item(itemId)
		if not rules.isHealing(def) then
			return false, "not_healing"
		end
		if deps.held(player, itemId) < 1 then
			return false, "unowned"
		end
		local body = deps.body(player)
		if body == nil then
			return false, "dead"
		end
		if isAway(player) then
			return refuse(player, "You cannot heal while leaving.", "away")
		end
		local wait = (readyAt[player] or 0) - deps.now()
		if wait > 0 then
			return refuse(player, "You can heal again in " .. math.ceil(wait) .. " s.", "cooldown")
		end
		if rules.isFull(body.health, body.maxHealth) then
			return refuse(player, "You are at full health.", "full")
		end
		if not deps.canAct(player) then
			return refuse(player, "You cannot heal right now.", "busy")
		end
		local use: Use = { itemId = itemId, character = body.character, health = body.health }
		uses[player] = use
		deps.cancelDraw(player)
		use.stopWatch = deps.watch(player, body.character, function(health: number)
			if uses[player] ~= use then
				return
			end
			if health <= 0 then
				self.cancel(player, "dead")
			elseif rules.isDamage(use.health, health) then
				self.cancel(player, "damage")
			else
				use.health = math.max(use.health, health)
			end
		end, function(reason: string)
			if uses[player] == use then
				self.cancel(player, reason)
			end
		end)
		deps.publish(player, body.character, itemId, deps.serverNow() + def.healSeconds, def.healSeconds)
		use.stopTimer = deps.delay(def.healSeconds, function()
			complete(player, use)
		end)
		return true, nil
	end

	function self.leave(player: any)
		self.cancel(player, "left")
		readyAt[player] = nil
	end

	return self
end

return HealingService
