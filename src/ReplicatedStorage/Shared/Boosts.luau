--!strict
local TrailsConfig = require(script.Parent.Parent.Config.TrailsConfig)

local Boosts = {}

local function safeAttrNumber(inst: any, attr: string, defaultVal: number): number
	if inst and typeof(inst.GetAttribute) == "function" then
		local val = inst:GetAttribute(attr)
		if typeof(val) == "number" and val == val and math.abs(val) ~= math.huge then
			return val
		end
	end
	return defaultVal
end

function Boosts.GetTimedMultiplier(data: any, kind: "Luck" | "Money" | "Xp", nowEpoch: number?): number
	if typeof(data) ~= "table" or typeof(data.ActiveBoosts) ~= "table" then
		return 1
	end
	local now = nowEpoch or os.time()
	local boosts = data.ActiveBoosts
	local multKey = kind .. "Mult"
	local expKey = kind .. "ExpiresAt"
	local mult = boosts[multKey]
	local exp = boosts[expKey]
	if typeof(mult) == "number" and typeof(exp) == "number" and exp > now and mult > 1 then
		return mult
	end
	return 1
end

function Boosts.GetTrailMultiplier(trailId: string?): number
	local trail = TrailsConfig.Get(trailId)
	return if trail then math.max(1, trail.XpMultiplier) else 1
end

function Boosts.GetGamepassXpMultiplier(player: any): number
	return math.max(1, safeAttrNumber(player, "GamepassXpMult", 1))
end

function Boosts.GetGamepassCashMultiplier(player: any): number
	return math.max(1, safeAttrNumber(player, "GamepassCashMult", 1))
end

function Boosts.GetPlayerCashMultiplier(player: any, data: any?, nowEpoch: number?): number
	return Boosts.GetGamepassCashMultiplier(player) * Boosts.GetTimedMultiplier(data, "Money", nowEpoch)
end

function Boosts.GetLuckRolls(player: any, data: any?, nowEpoch: number?): number
	local extra = safeAttrNumber(player, "GamepassLuckRolls", 0)
	local luckMult = safeAttrNumber(player, "GamepassLuckMult", 1)
	local base = math.max(1, math.floor(luckMult + extra))
	local timed = Boosts.GetTimedMultiplier(data, "Luck", nowEpoch)
	return math.max(1, math.floor(base * timed))
end

function Boosts.GetPlayerXpMultiplier(player: any, data: any?, nowEpoch: number?): number
	local trailId = if typeof(data) == "table" then data.EquippedTrail else nil
	if not trailId and player and typeof(player.GetAttribute) == "function" then
		trailId = player:GetAttribute("EquippedTrail")
	end
	return Boosts.GetTrailMultiplier(trailId)
		* Boosts.GetGamepassXpMultiplier(player)
		* Boosts.GetTimedMultiplier(data, "Xp", nowEpoch)
end

return Boosts
