--!strict
local AreasConfig = require(script.Parent.Parent.Config.AreasConfig)
local GameConfig = require(script.Parent.Parent.Config.GameConfig)
local PetsConfig = require(script.Parent.Parent.Config.PetsConfig)
local MutationsConfig = require(script.Parent.Parent.Config.MutationsConfig)
local SlopeMath = require(script.Parent.SlopeMath)

local PetRoll = {}

local ROLL_CFG = {
	SubCenters = { 2, 5, 7.7 },
	SubSlide = 1.2,
	SubCeilings = { 4, 6, 8 },
	CeilingOvershoot = 0.5,
	Sigma = 0.85,
	RecentDivisors = { 200, 2.5, 1.9 },
	TipAnimals = {
		{ Area = "ShadowRealm", Rank = 8, From = 0.9, To = 0.97 },
		{ Area = "PhantomHarbor", Rank = 8, From = 0.9, To = 0.97 },
		{ Area = "NuclearWasteland", Rank = 12, From = 0.9, To = 0.97 },
		{ Area = "CursedCarnival", Rank = 12, From = 0.9, To = 0.97 },
		{ Area = "EclipseKingdom", Rank = 12, From = 0.9, To = 0.97 },
	},
}

local ROLLABLE_MUTATIONS = {}
for _, mut in ipairs(MutationsConfig.List) do
	if mut.Rollable ~= false then
		table.insert(ROLLABLE_MUTATIONS, mut)
	end
end
table.sort(ROLLABLE_MUTATIONS, function(a, b)
	return a.Chance < b.Chance
end)

function PetRoll.SubAreaForDepth(depthInArea: number): (number, number)
	local subAreas = AreasConfig.SubAreas
	local scaled = math.clamp(depthInArea or 0, 0, 0.999999) * subAreas
	local subIdx = math.floor(scaled) + 1
	return subIdx, scaled - (subIdx - 1)
end

local function tipFactor(areaKey: string, rank: number, depthInArea: number): number
	for _, tip in ipairs(ROLL_CFG.TipAnimals) do
		if tip.Area == areaKey and tip.Rank == rank then
			return math.clamp((depthInArea - tip.From) / math.max(tip.To - tip.From, 1e-6), 0, 1)
		end
	end
	return 1
end

function PetRoll.WeightsForDepth(area: any, depthInArea: number): ({ number }, number)
	local subIdx, subFrac = PetRoll.SubAreaForDepth(depthInArea)
	local spec = area.Roll
	local animalCount = if spec then spec.Animals else #PetsConfig.ByArea[area.Key]

	local poolCenter: number
	local ceiling: number
	local sigma: number

	if spec then
		poolCenter = spec.SubStarts[subIdx] + spec.SubSlides[subIdx] * subFrac
		ceiling = spec.SubCeilings[subIdx]
		poolCenter = math.min(poolCenter, ceiling + ROLL_CFG.CeilingOvershoot)
		local s = spec.Sigma
		sigma = if typeof(s) == "table" then (s[subIdx] or s[#s]) else s
	else
		poolCenter = ROLL_CFG.SubCenters[subIdx] + ROLL_CFG.SubSlide * subFrac
		ceiling = ROLL_CFG.SubCeilings[subIdx]
		poolCenter = math.min(poolCenter, ceiling + ROLL_CFG.CeilingOvershoot)
		sigma = ROLL_CFG.Sigma
	end

	local weights = table.create(animalCount)
	local total = 0
	for rank = 1, animalCount do
		local w = 0
		if rank <= ceiling then
			local z = (rank - poolCenter) / sigma
			w = math.exp(-z * z) * tipFactor(area.Key, rank, depthInArea)
		end
		weights[rank] = w
		total += w
	end

	if total <= 0 then
		weights[1] = 1
		return weights, poolCenter
	end
	for rank = 1, animalCount do
		weights[rank] = weights[rank] / total
	end
	return weights, poolCenter
end

function PetRoll.ApplyVariation(weights: { number }, areaPets: { any }, recentModels: { string }?): { number }
	if not recentModels or #recentModels == 0 then
		return weights
	end
	local divisors: { [string]: number } = {}
	for i, div in ipairs(ROLL_CFG.RecentDivisors) do
		local recent = recentModels[#recentModels - i + 1]
		if recent then
			divisors[recent] = (divisors[recent] or 1) * div
		end
	end
	local adjusted = table.create(#areaPets)
	local total = 0
	for i, pet in ipairs(areaPets) do
		local w = weights[i] or 0
		if divisors[pet.ModelName] then
			w = w / divisors[pet.ModelName]
		end
		adjusted[i] = w
		total += w
	end
	if total <= 0 then
		return weights
	end
	for i = 1, #areaPets do
		adjusted[i] = adjusted[i] / total
	end
	return adjusted
end

local function rollSingleMutation(rng: Random)
	local r = rng:NextNumber()
	local accum = 0
	for _, mut in ipairs(ROLLABLE_MUTATIONS) do
		accum += mut.Chance
		if r < accum then
			return mut
		end
	end
	return MutationsConfig.List[1]
end

function PetRoll.RollMutation(luckRolls: number?, rng: Random?)
	local gen = rng or Random.new()
	local rolls = math.max(1, math.floor(luckRolls or 1))
	local best = MutationsConfig.List[1]
	for _ = 1, rolls do
		local candidate = rollSingleMutation(gen)
		if candidate.Multiplier > best.Multiplier then
			best = candidate
		end
	end
	return best
end

function PetRoll.GrowChance(stepIdx: number): number
	local sz = MutationsConfig.Size
	if stepIdx >= sz.MaxSteps then
		return 0
	end
	return math.min(sz.Chance + sz.ChanceStep * stepIdx, sz.MaxChance)
end

local function rollSingleSize(rng: Random): (number, number)
	local sz = MutationsConfig.Size
	local steps = 0
	local scale = 1
	while rng:NextNumber() < PetRoll.GrowChance(steps) do
		scale *= sz.Step
		steps += 1
	end
	return scale, steps
end

function PetRoll.SizeTitleForSteps(steps: number): string?
	if steps <= 0 then
		return nil
	end
	local titles = MutationsConfig.Size.Titles
	return titles[math.min(steps, #titles)].Name
end

function PetRoll.RollSize(luckRolls: number?, rng: Random?): (number, number, string?)
	local gen = rng or Random.new()
	local rolls = math.max(1, math.floor(luckRolls or 1))
	local bestScale = 1
	local bestSteps = 0
	for _ = 1, rolls do
		local scale, steps = rollSingleSize(gen)
		if scale > bestScale then
			bestScale = scale
			bestSteps = steps
		end
	end
	return bestScale, bestSteps, PetRoll.SizeTitleForSteps(bestSteps)
end

local function computeLuckyOdds(mut: any, sizeSteps: number): (boolean, string?, number?, number)
	local sz = MutationsConfig.Size
	local pSize = 1
	for s = 0, sizeSteps - 1 do
		pSize *= PetRoll.GrowChance(s)
	end
	if sizeSteps < sz.MaxSteps then
		pSize *= (1 - PetRoll.GrowChance(sizeSteps))
	end

	local pMut: number
	if mut.Name == "None" then
		local sumRollable = 0
		for _, m in ipairs(ROLLABLE_MUTATIONS) do
			sumRollable += m.Chance
		end
		pMut = math.max(1 - sumRollable, 0)
	else
		pMut = mut.Chance
	end

	local combined = pMut * pSize
	local oneIn = if combined > 0 then math.max(1, math.floor(1 / combined + 0.5)) else 1
	local luckyCfg = GameConfig.LuckyCatch
	if combined <= 0 or combined > luckyCfg.MaxChance * 1.000000001 then
		return false, nil, nil, oneIn
	end
	local tierName = luckyCfg.Tiers[1].Name
	for _, tier in ipairs(luckyCfg.Tiers) do
		if combined <= tier.Chance * 1.000000001 then
			tierName = tier.Name
		end
	end
	local score = oneIn ^ (luckyCfg.Exponent or 2)
	return true, tierName, score, oneIn
end

function PetRoll.RollForDistance(logicalDistance: number, luckRolls: number?, rng: Random?, recentModels: { string }?)
	local generator = rng or Random.new()
	local area = SlopeMath.GetZoneAtDistance(logicalDistance)
	local depthInArea = math.clamp((logicalDistance - area.StartDistance) / area.Length, 0, 1)
	local areaPets = PetsConfig.ByArea[area.Key]

	local baseWeights = PetRoll.WeightsForDepth(area, depthInArea)
	local weights = PetRoll.ApplyVariation(baseWeights, areaPets, recentModels)

	local r = generator:NextNumber()
	local accum = 0
	local chosen = areaPets[#areaPets]
	for i, pet in ipairs(areaPets) do
		accum += weights[i] or 0
		if r <= accum then
			chosen = pet
			break
		end
	end

	local mut = PetRoll.RollMutation(luckRolls, generator)
	local sizeScale, sizeSteps, sizeTitle = PetRoll.RollSize(luckRolls, generator)
	local sizeIncomeMult = sizeScale ^ MutationsConfig.Size.IncomeExponent
	local totalMult = mut.Multiplier * sizeIncomeMult
	local finalIncome = math.max(1, math.floor(chosen.Income * totalMult))
	local isLucky, luckyTier, luckyScore, oneIn = computeLuckyOdds(mut, sizeSteps)

	return {
		petId = chosen.Id,
		modelName = chosen.ModelName,
		name = chosen.Name,
		area = area.Key,
		areaName = area.Name,
		rank = chosen.Rank,
		rarity = chosen.Rarity,
		baseIncome = chosen.Income,
		mutation = mut.Name,
		multiplier = mut.Multiplier,
		size = sizeScale,
		sizeSteps = sizeSteps,
		sizeTitle = sizeTitle,
		finalIncome = finalIncome,
		isLuckyCatch = isLucky,
		luckyTier = luckyTier,
		luckyScore = luckyScore,
		oneIn = oneIn,
	}
end

return PetRoll
