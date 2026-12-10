--!strict
local SlopeMath = require(script.Parent.SlopeMath)
local PetsConfig = require(script.Parent.Parent.Config.PetsConfig)
local MutationsConfig = require(script.Parent.Parent.Config.MutationsConfig)

local PetRoll = {}

local function rollMutation(luckBonus: number, rng: Random)
	local boost = 1 + math.max(0, luckBonus)
	local r = rng:NextNumber()
	local accum = 0
	-- Check rare mutations first so luck increases rare mutation odds
	for i = #MutationsConfig.List, 2, -1 do
		local mut = MutationsConfig.List[i]
		accum += mut.Chance * boost
		if r <= accum then
			return mut
		end
	end
	return MutationsConfig.List[1]
end

function PetRoll.RollForDistance(logicalDistance: number, luckBonus: number?, rng: Random?)
	local generator = rng or Random.new()
	local luck = math.max(0, luckBonus or 0)
	local area = SlopeMath.GetZoneAtDistance(logicalDistance)
	local progressInArea = math.clamp((logicalDistance - area.StartDistance) / area.Length, 0, 1)

	-- Deeper in the zone + higher egg luck shifts selection toward higher-rank pets in the zone
	local pattern = area.RarityPattern
	local centerIdx = 1 + progressInArea * (#pattern - 1)
	local luckShift = luck * 1.25
	local jitter = (generator:NextNumber() - 0.35) * 1.6
	local chosenSlot = math.clamp(math.round(centerIdx + luckShift + jitter), 1, #pattern)
	local chosenRarity = pattern[chosenSlot]

	local candidates = PetsConfig.GetForZoneAndRarity(area.Key, chosenRarity)
	local pet = candidates[generator:NextInteger(1, #candidates)]
	local mut = rollMutation(luck, generator)
	local finalIncome = math.max(1, math.floor(pet.Income * mut.Multiplier))

	return {
		petId = pet.Id,
		modelName = pet.ModelName,
		name = pet.Name,
		area = area.Key,
		areaName = area.Name,
		rarity = pet.Rarity,
		baseIncome = pet.Income,
		mutation = mut.Name,
		multiplier = mut.Multiplier,
		finalIncome = finalIncome,
	}
end

return PetRoll
