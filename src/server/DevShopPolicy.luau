--!strict
-- Studio-only TEST SHOP: per-player cache of the real PolicyService result (docs/PLAYTEST-SHOP.md).
-- Pure: the fetch (PolicyService:GetPolicyInfoForPlayerAsync) and the presence check are injected.
-- Rules: one lookup per player at a time (a second caller is told "busy"); only successful lookups are
-- cached, a failed one is retried on the next request; a result is dropped when the player left while
-- the lookup yielded. The caller feeds the info into PolicyGate, which fails closed on anything else.

export type Deps = {
	fetch: (key: any) -> any,
	isPresent: (key: any) -> boolean,
}
export type Cache = {
	-- Returns (info, "ok") or (nil, reason) with reason "busy" | "lookup failed" | "gone".
	resolve: (self: Cache, key: any) -> (any?, string),
	forget: (self: Cache, key: any) -> (),
}

local DevShopPolicy = {}
DevShopPolicy.__index = DevShopPolicy

function DevShopPolicy.new(deps: Deps): Cache
	local self = {
		_fetch = deps.fetch,
		_isPresent = deps.isPresent,
		_cache = {} :: { [any]: any },
		_locked = {} :: { [any]: boolean },
	}
	return setmetatable(self, DevShopPolicy) :: any
end

function DevShopPolicy.resolve(self: any, key: any): (any?, string)
	local cached = self._cache[key]
	if cached ~= nil then
		return cached, "ok"
	end
	if self._locked[key] then
		return nil, "busy"
	end
	self._locked[key] = true
	local ok, info = pcall(self._fetch, key)
	self._locked[key] = nil
	if not self._isPresent(key) then
		self._cache[key] = nil
		return nil, "gone"
	end
	if not ok or type(info) ~= "table" then
		return nil, "lookup failed"
	end
	self._cache[key] = info
	return info, "ok"
end

function DevShopPolicy.forget(self: any, key: any)
	self._cache[key] = nil
	self._locked[key] = nil
end

return DevShopPolicy
