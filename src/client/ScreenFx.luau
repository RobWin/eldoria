--!strict
-- The ONE owner of the shared screen effects (client presentation only): camera shake and a warm colour pulse.
-- One render step ("EldoriaScreenFx") bound after the camera scripts (Camera + 2; MouseAim and the camera use up to
-- Camera + 1), because a Heartbeat write would be overwritten by the camera. The step exists only while a request
-- is active and unbinds itself when idle. Shake is a translation of the camera CFrame only (never FieldOfView or
-- CameraOffset), the strongest request wins (no sum) and is scaled by the distance to its origin. The colour pulse
-- drives ONE separate client-made ColorCorrectionEffect (never an existing one); it is disabled while the camera is
-- submerged (UnderwaterState) and removed when idle. Nothing runs or is created on require.
--
--   ScreenFx.shake(key, peak, duration, origin?, near, far)
--   ScreenFx.pulse(key, look, peak, attack, duration, origin?, near, far)   look = { tint, brightness, contrast, saturation }
--   ScreenFx.cancel(key)   drops every request of that key (idempotent)
--   ScreenFx.stopAll()     drops everything, unbinds, removes the effect
--   ScreenFx.isIdle()      true when nothing is bound or created

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Logic = require(Eldoria:WaitForChild("ScreenFxLogic"))
local UnderwaterState = require(script.Parent:WaitForChild("UnderwaterState"))

export type Look = { tint: Color3, brightness: number, contrast: number, saturation: number }
type Shake = Logic.Request & { key: any }
type Pulse = Logic.Request & { key: any, look: Look }

local RENDER_NAME = "EldoriaScreenFx"
local EFFECT_NAME = "EldoriaScreenFxColor"
local MAX_REQUESTS = 24

local ScreenFx = {
	RENDER_NAME = RENDER_NAME,
	EFFECT_NAME = EFFECT_NAME,
}

local shakes: { Shake } = {}
local pulses: { Pulse } = {}
local bound = false
local effect: ColorCorrectionEffect? = nil

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function toVec(v: Vector3?): Logic.Vec?
	if v == nil then
		return nil
	end
	return { x = v.X, y = v.Y, z = v.Z }
end

local function removeEffect()
	local current = effect
	if current ~= nil then
		effect = nil
		current:Destroy()
	end
end

local function unbind()
	if bound then
		bound = false
		RunService:UnbindFromRenderStep(RENDER_NAME)
	end
end

local function settleIfIdle()
	if #shakes == 0 and #pulses == 0 then
		unbind()
		removeEffect()
	end
end

local function applyPulse(strength: number, look: Look?)
	local current = effect
	if look == nil or strength <= 0 then
		if current ~= nil then
			current.TintColor = Color3.new(1, 1, 1)
			current.Brightness = 0
			current.Contrast = 0
			current.Saturation = 0
		end
		return
	end
	if current == nil then
		local created = Instance.new("ColorCorrectionEffect")
		created.Name = EFFECT_NAME
		created.Parent = Lighting
		effect = created
		current = created
	end
	local cc = current :: ColorCorrectionEffect
	cc.Enabled = not UnderwaterState.isSubmerged()
	cc.TintColor = Color3.new(1, 1, 1):Lerp(look.tint, strength)
	cc.Brightness = look.brightness * strength
	cc.Contrast = look.contrast * strength
	cc.Saturation = look.saturation * strength
end

local function onRender()
	local now = os.clock()
	for index = #shakes, 1, -1 do
		if Logic.expired(shakes[index], now) then
			table.remove(shakes, index)
		end
	end
	for index = #pulses, 1, -1 do
		if Logic.expired(pulses[index], now) then
			table.remove(pulses, index)
		end
	end
	local camera = Workspace.CurrentCamera
	local cameraVec = if camera ~= nil then toVec(camera.CFrame.Position) else nil
	local amplitude = Logic.strongest(shakes, "shake", now, cameraVec)
	if amplitude > 0 and camera ~= nil then
		-- Applied after the camera scripts each frame; the camera recomputes its CFrame, so no drift.
		camera.CFrame = camera.CFrame
			* CFrame.new((math.random() - 0.5) * 2 * amplitude, (math.random() - 0.5) * 2 * amplitude, 0)
	end
	local strength, at = Logic.strongest(pulses, "pulse", now, cameraVec)
	if at ~= nil then
		applyPulse(strength, pulses[at].look)
	elseif #pulses == 0 then
		removeEffect()
	else
		applyPulse(0, nil)
	end
	settleIfIdle()
end

local function ensureBound()
	if not bound then
		bound = true
		RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 2, onRender)
	end
end

local function valid(peak: any, duration: any, near: any, far: any): boolean
	return finite(peak) and peak > 0 and finite(duration) and duration > 0 and finite(near) and finite(far)
end

function ScreenFx.shake(key: any, peak: number, duration: number, origin: Vector3?, near: number, far: number)
	if not valid(peak, duration, near, far) or #shakes >= MAX_REQUESTS then
		return
	end
	table.insert(shakes, {
		key = key,
		peak = peak,
		start = os.clock(),
		duration = duration,
		origin = toVec(origin),
		near = near,
		far = far,
	})
	ensureBound()
end

function ScreenFx.pulse(
	key: any,
	look: Look,
	peak: number,
	attack: number,
	duration: number,
	origin: Vector3?,
	near: number,
	far: number
)
	if not valid(peak, duration, near, far) or #pulses >= MAX_REQUESTS then
		return
	end
	table.insert(pulses, {
		key = key,
		look = look,
		peak = math.min(peak, 1),
		attack = attack,
		start = os.clock(),
		duration = duration,
		origin = toVec(origin),
		near = near,
		far = far,
	})
	ensureBound()
end

function ScreenFx.cancel(key: any)
	for index = #shakes, 1, -1 do
		if shakes[index].key == key then
			table.remove(shakes, index)
		end
	end
	for index = #pulses, 1, -1 do
		if pulses[index].key == key then
			table.remove(pulses, index)
		end
	end
	if #pulses == 0 then
		removeEffect()
	end
	settleIfIdle()
end

function ScreenFx.stopAll()
	table.clear(shakes)
	table.clear(pulses)
	settleIfIdle()
end

function ScreenFx.isIdle(): boolean
	return not bound and effect == nil and #shakes == 0 and #pulses == 0
end

return ScreenFx
