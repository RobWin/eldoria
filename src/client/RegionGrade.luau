--!strict
-- Client region colour grade (combined place "four" only, FR-002). Owns ONE separate ColorCorrectionEffect (never an
-- existing one; the Underwater FX and ScreenFx keep their own). Every 0.1 s it blends the zone-mood grades by the
-- local position's region weights (MoodBlend.blendGrade), eases toward the result and writes it. While the camera is
-- submerged the effect is disabled (same rule as ScreenFx). stop() disconnects the step and destroys the effect.
-- Nothing is created before start().
--
-- No requires and no engine globals; everything is injected so Lune can test it with fakes:
-- deps = {
--   MoodBlend, zones (ZoneMoodDefs set), defaultId (neutral mood id), gradeOf = ZoneMoodDefs.gradeOf
--   weights     = () -> { [moodId]: number }     mood weights at the local position (shared per tick by the root)
--   isSubmerged = () -> boolean
--   create      = () -> { apply: (Grade) -> (), setEnabled: (boolean) -> (), destroy: () -> () }
--   connectStep = ((dt: number) -> ()) -> () -> ()   per-frame hook, returns a disconnect function
--   warn        = (string) -> ()  optional
-- }
export type Applier = { stop: (self: Applier) -> (), grade: (self: Applier) -> any? }

local RegionGrade = {}

RegionGrade.INTERVAL = 0.1 -- seconds between updates (10 Hz)
RegionGrade.TIME_CONSTANT = 1.5 -- seconds; exponential smoothing toward the target grade

local FIELDS = { "tintR", "tintG", "tintB", "saturation", "contrast" }

function RegionGrade.start(deps: any): Applier
	local warnFn = deps.warn or function(_: string) end
	local running = true
	local sinceUpdate = RegionGrade.INTERVAL -- the first frame updates immediately
	local current: any = nil
	local effect: any = nil
	local enabled: boolean? = nil

	local ok, created = pcall(deps.create)
	if ok and type(created) == "table" then
		effect = created
	else
		warnFn("[Eldoria] RegionGrade could not create its effect")
	end

	local function update(elapsed: number)
		if effect == nil then
			return
		end
		local submerged = deps.isSubmerged() == true
		if enabled ~= not submerged then
			enabled = not submerged
			effect.setEnabled(enabled)
		end
		if submerged then
			return
		end
		local target =
			deps.MoodBlend.blendGrade(deps.zones.byId, deps.weights(), deps.defaultId, deps.gradeOf)
		if current == nil then
			current = target
		else
			local alpha = 1 - math.exp(-elapsed / RegionGrade.TIME_CONSTANT)
			for _, field in ipairs(FIELDS) do
				current[field] += (target[field] - current[field]) * alpha
			end
		end
		effect.apply(current)
	end

	local function step(dt: number)
		if not running then
			return
		end
		sinceUpdate += dt
		if sinceUpdate < RegionGrade.INTERVAL then
			return
		end
		local elapsed = sinceUpdate
		sinceUpdate = 0
		local stepOk, err = pcall(update, elapsed)
		if not stepOk then
			warnFn("[Eldoria] RegionGrade update failed: " .. tostring(err))
		end
	end

	local disconnect = deps.connectStep(step)

	local applier = {} :: Applier
	function applier.stop(_: Applier)
		if running then
			running = false
			disconnect()
			if effect ~= nil then
				local old = effect
				effect = nil
				pcall(old.destroy)
			end
		end
	end
	function applier.grade(_: Applier): any?
		return current
	end
	return applier
end

return table.freeze(RegionGrade)
