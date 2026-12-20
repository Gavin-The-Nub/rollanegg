--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local AreasConfig = require(Config:WaitForChild("AreasConfig"))
local GuardiansConfig = require(Config:WaitForChild("GuardiansConfig"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local PetRoll = require(Shared:WaitForChild("PetRoll"))
local Boosts = require(Shared:WaitForChild("Boosts"))
local GuardianClashMath = require(Shared:WaitForChild("GuardianClashMath"))

local RollService = {}
local playerData: any = nil
local guardianService: any = nil
local activeRolls: { [number]: { rollId: string, petRecord: any, timeoutThread: thread?, pendingClash: any? } } = {}
local rng = Random.new()
local onRollFinished: ((Player, any, boolean) -> ())? = nil

function RollService.Init(dataService: any, gService: any?)
	playerData = dataService
	guardianService = gService
end

function RollService.SetOnRollFinished(fn: ((Player, any, boolean) -> ())?)
	onRollFinished = fn
end

local function finalizeRoll(player: Player, rollId: string)
	if not player or not playerData then
		return nil
	end
	local pending = activeRolls[player.UserId]
	if not pending or pending.rollId ~= rollId then
		return nil
	end
	activeRolls[player.UserId] = nil
	if pending.timeoutThread ~= nil and coroutine.running() ~= pending.timeoutThread then
		pcall(task.cancel, pending.timeoutThread)
	end
	local data = playerData.GetData(player)
	if not data then
		return nil
	end
	local pet = pending.petRecord
	if typeof(data.DiscoveredPets) ~= "table" then
		data.DiscoveredPets = {}
	end
	local alreadyDiscovered = data.DiscoveredPets[pet.petId] == true
	local isUnmutated = (pet.mutation == nil or pet.mutation == "None")
	local autoSellMap = if typeof(data.Settings) == "table" then data.Settings.AutoSell else nil
	local shouldAutoSell = typeof(autoSellMap) == "table"
		and autoSellMap[pet.rarity] == true
		and alreadyDiscovered
		and isUnmutated

	data.DiscoveredPets[pet.petId] = true
	data.TotalEggsRolled = (data.TotalEggsRolled or 0) + 1
	local oneIn = pet.oneIn or 1
	local isNewBestLuck = oneIn > (data.BestLuckOneIn or 0)
	if isNewBestLuck then
		data.BestLuckOneIn = oneIn
		data.BestLuckPetName = pet.name or ""
	end

	if shouldAutoSell then
		local sellMult = if GameConfig.Economy and GameConfig.Economy.SellMultiplier then GameConfig.Economy.SellMultiplier else 20
		local baseVal = math.max(5, math.floor((pet.finalIncome or 0) * sellMult))
		local cashMult = Boosts.GetPlayerCashMultiplier(player, data)
		local sellValue = math.floor(baseVal * cashMult)
		data.Money = (data.Money or 0) + sellValue
		pet.autoSold = true
		pet.autoSellValue = sellValue
	else
		data.PetInventory[pet.uid] = pet
	end

	playerData.SyncPlayer(player)
	if onRollFinished then
		task.spawn(onRollFinished, player, pet, isNewBestLuck)
	end
	return pet
end

function RollService.ClearPlayer(player: Player)
	if not player then
		return
	end
	local pending = activeRolls[player.UserId]
	if pending then
		finalizeRoll(player, pending.rollId)
	end
end

local function isFiniteNonNegative(n: any): boolean
	return typeof(n) == "number" and n == n and math.abs(n) ~= math.huge and n >= 0
end

function RollService.StartRoll(player: Player, meterOrArg: any, requestedPowerOrMeter: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if activeRolls[player.UserId] then
		return { ok = false, error = "Egg is already rolling" }
	end

	local meterNormalized: any = meterOrArg
	local requestedPower: any = requestedPowerOrMeter
	-- Support legacy (eggId, meter) call signature smoothly without requiring eggs
	if typeof(meterOrArg) == "string" then
		meterNormalized = requestedPowerOrMeter
		requestedPower = nil
	end

	if not isFiniteNonNegative(meterNormalized) then
		return { ok = false, error = "Invalid roll parameters" }
	end
	if requestedPower ~= nil and not isFiniteNonNegative(requestedPower) then
		return { ok = false, error = "Invalid power parameter" }
	end

	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end

	local petCount = 0
	for _ in pairs(data.PetInventory or {}) do
		petCount += 1
	end
	local maxPets = GameConfig.MaxPetInventory or 250
	if petCount >= maxPets then
		return { ok = false, error = ("Pet bag is full (%d/%d)! Sell some pets first."):format(petCount, maxPets) }
	end

	local clampedMeter = math.clamp(meterNormalized, 0, 1)
	local pushPower = LevelConfig.EffectiveThrowPower(data.Level or 1, requestedPower or data.ThrowPower)
	local surfBuffs = if guardianService then guardianService.GetSurfBuffs(data) else { SpeedMult = 0, ClashMult = 0, LuckBonus = 0 }
	local variance = math.clamp((rng:NextNumber() * 2 - 1) * 0.02, -0.02, 0.02)
	local rawTargetDistance = SlopeMath.ComputeTargetDistance(pushPower, clampedMeter, variance)

	local luckyThrowTier: string? = nil
	local luckyThrowMult = 1
	if typeof(data.LuckyThrows) == "table" then
		if (data.LuckyThrows.x50 or 0) > 0 then
			data.LuckyThrows.x50 -= 1
			luckyThrowTier = "x50"
			luckyThrowMult = 50
		elseif (data.LuckyThrows.x10 or 0) > 0 then
			data.LuckyThrows.x10 -= 1
			luckyThrowTier = "x10"
			luckyThrowMult = 10
		end
	end
	local minSizeSteps = math.max(0, math.floor(tonumber(data.NextRollSizeSteps) or 0))
	if minSizeSteps > 0 then
		data.NextRollSizeSteps = 0
	end
	local luckRolls = math.min(250, (Boosts.GetLuckRolls(player, data) + (surfBuffs.LuckBonus or 0)) * luckyThrowMult)

	local block = if guardianService
		then GuardianClashMath.FindBlockingBiome(AreasConfig.List, data.BeatenGuardians, rawTargetDistance)
		else { blocked = false }

	local targetDistance = if block.blocked and block.gateDistance then block.gateDistance else rawTargetDistance
	local rollDistanceForPet = if block.blocked then math.max(AreasConfig.StartGap, targetDistance - 1) else targetDistance
	local zone = SlopeMath.GetZoneAtDistance(rollDistanceForPet)
	local rolled = PetRoll.RollForDistance(rollDistanceForPet, luckRolls, rng, data.RecentPets, minSizeSteps)

	-- Track last 3 hatched models for anti-repeat variation
	if typeof(data.RecentPets) ~= "table" then
		data.RecentPets = {}
	end
	table.insert(data.RecentPets, rolled.modelName)
	while #data.RecentPets > 3 do
		table.remove(data.RecentPets, 1)
	end

	local uid = HttpService:GenerateGUID(false)
	local petRecord = {
		uid = uid,
		petId = rolled.petId,
		modelName = rolled.modelName,
		name = rolled.name,
		area = rolled.area,
		areaName = rolled.areaName,
		rank = rolled.rank,
		rarity = rolled.rarity,
		baseIncome = rolled.baseIncome,
		mutation = rolled.mutation,
		multiplier = rolled.multiplier,
		size = rolled.size,
		sizeSteps = rolled.sizeSteps,
		sizeTitle = rolled.sizeTitle,
		finalIncome = rolled.finalIncome,
		isLuckyCatch = rolled.isLuckyCatch,
		luckyTier = rolled.luckyTier,
		luckyScore = rolled.luckyScore,
		oneIn = rolled.oneIn,
	}

	local rollId = HttpService:GenerateGUID(false)
	local speedFactor = 1 + math.max(0, surfBuffs.SpeedMult or 0)
	local duration = math.max(0.8, SlopeMath.ComputeRollDuration(targetDistance) / speedFactor)
	local lateralOffset = (rng:NextNumber() * 2 - 1) * 22
	local trajectory = SlopeMath.SampleTrajectory(targetDistance, 64, lateralOffset)

	local clashPayload: any = nil
	local pendingClash: any = nil
	if block.blocked and block.areaKey and block.gateDistance then
		local g = GuardiansConfig.ByAreaKey[block.areaKey]
		if g then
			local firstEncounter = not (typeof(data.SeenGuardians) == "table" and data.SeenGuardians[block.areaKey] == true)
			if guardianService then
				guardianService.MarkSeen(player, block.areaKey)
			end
			clashPayload = {
				areaKey = g.AreaKey,
				guardianName = g.Name,
				modelName = g.ModelName,
				requiredPower = g.RequiredPower,
				playerPower = pushPower,
				clashDuration = g.ClashDuration,
				clashMult = surfBuffs.ClashMult or 0,
				gateDistance = block.gateDistance,
				firstEncounter = firstEncounter,
			}
			pendingClash = {
				areaKey = g.AreaKey,
				gateDistance = block.gateDistance,
				rawTargetDistance = rawTargetDistance,
				playerPower = pushPower,
				clashMult = surfBuffs.ClashMult or 0,
				speedFactor = speedFactor,
				luckRolls = luckRolls,
				minSizeSteps = minSizeSteps,
				lateralOffset = lateralOffset,
			}
		end
	end

	local rollEntry: { rollId: string, petRecord: any, timeoutThread: thread?, pendingClash: any? } = {
		rollId = rollId,
		petRecord = petRecord,
		timeoutThread = nil,
		pendingClash = pendingClash,
	}
	activeRolls[player.UserId] = rollEntry

	local extraTimeout = if pendingClash then 65 else 3.5
	rollEntry.timeoutThread = task.delay(duration + extraTimeout, function()
		finalizeRoll(player, rollId)
	end)

	if luckyThrowTier ~= nil or minSizeSteps > 0 then
		playerData.SyncPlayer(player)
	end

	return {
		ok = true,
		rollId = rollId,
		trailId = data.EquippedTrail or "",
		targetDistance = targetDistance,
		duration = duration,
		zoneKey = zone.Key,
		zoneName = zone.Name,
		pet = petRecord,
		trajectory = trajectory,
		luckyThrowTier = luckyThrowTier,
		clash = clashPayload,
	}
end

function RollService.ResolveClash(player: Player, rollId: any, turns: any)
	if not player or not playerData then
		return { ok = false, error = "Invalid player" }
	end
	if typeof(rollId) ~= "string" or rollId == "" then
		return { ok = false, error = "Invalid rollId" }
	end
	local entry = activeRolls[player.UserId]
	if not entry or entry.rollId ~= rollId or not entry.pendingClash then
		return { ok = false, error = "No active clash for roll" }
	end
	local pc = entry.pendingClash
	local g = GuardiansConfig.ByAreaKey[pc.areaKey]
	if not g then
		return { ok = false, error = "Unknown guardian" }
	end
	local res = GuardianClashMath.SimulateTurnBattle(pc.playerPower, g.RequiredPower, pc.clashMult, turns)
	if not res.won then
		entry.pendingClash = nil
		local pet = finalizeRoll(player, rollId)
		return {
			ok = true,
			won = false,
			finalDistance = pc.gateDistance,
			pet = pet,
		}
	end

	local markRes = if guardianService
		then guardianService.MarkBeaten(player, pc.areaKey)
		else { newlyDefeated = false, autoEquipped = false }
	local guardianBuff = g.Buff
	local data = playerData.GetData(player)
	local nextBlock = if guardianService and data
		then GuardianClashMath.FindBlockingBiome(AreasConfig.List, data.BeatenGuardians, pc.rawTargetDistance)
		else { blocked = false }

	if nextBlock.blocked and nextBlock.areaKey and nextBlock.gateDistance then
		local ng = GuardiansConfig.ByAreaKey[nextBlock.areaKey]
		if ng then
			local firstEnc = not (typeof(data.SeenGuardians) == "table" and data.SeenGuardians[nextBlock.areaKey] == true)
			if guardianService then
				guardianService.MarkSeen(player, nextBlock.areaKey)
			end
			pc.areaKey = ng.AreaKey
			pc.gateDistance = nextBlock.gateDistance
			local segDist = math.max(AreasConfig.StartGap, nextBlock.gateDistance - 1)
			local rolledNext = PetRoll.RollForDistance(segDist, pc.luckRolls, rng, if data then data.RecentPets else nil, pc.minSizeSteps)
			entry.petRecord.petId = rolledNext.petId
			entry.petRecord.modelName = rolledNext.modelName
			entry.petRecord.name = rolledNext.name
			entry.petRecord.area = rolledNext.area
			entry.petRecord.areaName = rolledNext.areaName
			entry.petRecord.rank = rolledNext.rank
			entry.petRecord.rarity = rolledNext.rarity
			entry.petRecord.baseIncome = rolledNext.baseIncome
			entry.petRecord.mutation = rolledNext.mutation
			entry.petRecord.multiplier = rolledNext.multiplier
			entry.petRecord.size = rolledNext.size
			entry.petRecord.sizeSteps = rolledNext.sizeSteps
			entry.petRecord.sizeTitle = rolledNext.sizeTitle
			entry.petRecord.finalIncome = rolledNext.finalIncome
			entry.petRecord.oneIn = rolledNext.oneIn
			local nextDuration = math.max(0.8, SlopeMath.ComputeRollDuration(nextBlock.gateDistance) / pc.speedFactor)
			if entry.timeoutThread then
				task.cancel(entry.timeoutThread)
			end
			entry.timeoutThread = task.delay(nextDuration + 65, function()
				finalizeRoll(player, rollId)
			end)
			return {
				ok = true,
				won = true,
				newlyDefeated = markRes.newlyDefeated,
				autoEquipped = markRes.autoEquipped,
				guardianBuff = guardianBuff,
				finalDistance = nextBlock.gateDistance,
				duration = nextDuration,
				trajectory = SlopeMath.SampleTrajectory(nextBlock.gateDistance, 64, pc.lateralOffset),
				nextClash = {
					areaKey = ng.AreaKey,
					guardianName = ng.Name,
					modelName = ng.ModelName,
					requiredPower = ng.RequiredPower,
					playerPower = pc.playerPower,
					clashDuration = ng.ClashDuration,
					clashMult = pc.clashMult,
					gateDistance = nextBlock.gateDistance,
					firstEncounter = firstEnc,
				},
			}
		end
	end

	entry.pendingClash = nil
	local finalZone = SlopeMath.GetZoneAtDistance(pc.rawTargetDistance)
	local rolledFinal = PetRoll.RollForDistance(pc.rawTargetDistance, pc.luckRolls, rng, if data then data.RecentPets else nil, pc.minSizeSteps)
	entry.petRecord.petId = rolledFinal.petId
	entry.petRecord.modelName = rolledFinal.modelName
	entry.petRecord.name = rolledFinal.name
	entry.petRecord.area = rolledFinal.area
	entry.petRecord.areaName = rolledFinal.areaName
	entry.petRecord.rank = rolledFinal.rank
	entry.petRecord.rarity = rolledFinal.rarity
	entry.petRecord.baseIncome = rolledFinal.baseIncome
	entry.petRecord.mutation = rolledFinal.mutation
	entry.petRecord.multiplier = rolledFinal.multiplier
	entry.petRecord.size = rolledFinal.size
	entry.petRecord.sizeSteps = rolledFinal.sizeSteps
	entry.petRecord.sizeTitle = rolledFinal.sizeTitle
	entry.petRecord.finalIncome = rolledFinal.finalIncome
	entry.petRecord.oneIn = rolledFinal.oneIn

	return {
		ok = true,
		won = true,
		newlyDefeated = markRes.newlyDefeated,
		autoEquipped = markRes.autoEquipped,
		guardianBuff = guardianBuff,
		finalDistance = pc.rawTargetDistance,
		duration = math.max(0.8, SlopeMath.ComputeRollDuration(pc.rawTargetDistance) / pc.speedFactor),
		trajectory = SlopeMath.SampleTrajectory(pc.rawTargetDistance, 64, pc.lateralOffset),
		zoneKey = finalZone.Key,
		zoneName = finalZone.Name,
		pet = entry.petRecord,
	}
end

function RollService.FinishRoll(player: Player, rollId: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if typeof(rollId) ~= "string" or rollId == "" then
		return { ok = false, error = "Invalid rollId" }
	end
	local pet = finalizeRoll(player, rollId)
	if not pet then
		return { ok = false, error = "No matching active roll" }
	end
	return { ok = true, pet = pet }
end

return RollService
