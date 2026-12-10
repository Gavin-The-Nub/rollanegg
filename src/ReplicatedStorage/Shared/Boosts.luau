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

function Boosts.GetLuckRolls(player: any): number
	local extra = safeAttrNumber(player, "GamepassLuckRolls", 0)
	local luckMult = safeAttrNumber(player, "GamepassLuckMult", 1)
	return math.max(1, math.floor(luckMult + extra))
end

function Boosts.GetPlayerXpMultiplier(player: any, data: any?): number
	local trailId = if typeof(data) == "table" then data.EquippedTrail else nil
	if not trailId and player and typeof(player.GetAttribute) == "function" then
		trailId = player:GetAttribute("EquippedTrail")
	end
	return Boosts.GetTrailMultiplier(trailId) * Boosts.GetGamepassXpMultiplier(player)
end

return Boosts
