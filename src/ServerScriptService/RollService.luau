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
local SurfSteerMath = require(Shared:WaitForChild("SurfSteerMath"))

local RollService = {}
local playerData: any = nil
local guardianService: any = nil
local activeRolls: {
	[number]: {
		rollId: string,
		petRecord: any,
		timeoutThread: thread?,
		pendingClash: any?,
		rollDistance: number,
		luckRolls: number,
		minSizeSteps: number,
		maxCombo: number,
	},
} = {}
local rng = Random.new()
local onRollFinished: ((Player, any, boolean) -> ())? = nil

function RollService.Init(dataService: any, gService: any?)
	playerData = dataService
	guardianService = gService
end

function RollService.SetOnRollFinished(fn: ((Player, any, boolean) -> ())?)
	onRollFinished = fn
end

local function copyRolledIntoRecord(petRecord: any, rolled: any)
	petRecord.petId = rolled.petId
	petRecord.modelName = rolled.modelName
	petRecord.name = rolled.name
	petRecord.area = rolled.area
	petRecord.areaName = rolled.areaName
	petRecord.rank = rolled.rank
	petRecord.rarity = rolled.rarity
	petRecord.baseIncome = rolled.baseIncome
	petRecord.mutation = rolled.mutation
	petRecord.multiplier = rolled.multiplier
	petRecord.size = rolled.size
	petRecord.sizeSteps = rolled.sizeSteps
	petRecord.sizeTitle = rolled.sizeTitle
	petRecord.finalIncome = rolled.finalIncome
	petRecord.isLuckyCatch = rolled.isLuckyCatch
	petRecord.luckyTier = rolled.luckyTier
	petRecord.luckyScore = rolled.luckyScore
	petRecord.oneIn = rolled.oneIn
end

local function finalizeRoll(player: Player, rollId: string, rawComboCount: any?): (any?, number, number, boolean)
	if not player or not playerData then
		return nil, 0, 1, false
	end
	local pending = activeRolls[player.UserId]
	if not pending or pending.rollId ~= rollId then
		return nil, 0, 1, false
	end
	activeRolls[player.UserId] = nil
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("IsSurfing", false)
	end
	if pending.timeoutThread ~= nil and coroutine.running() ~= pending.timeoutThread then
		pcall(task.cancel, pending.timeoutThread)
	end
	local data = playerData.GetData(player)
	if not data then
		return nil, 0, 1, false
	end

	-- Validate & apply mid-roll Clover / Golden Ring steering combo luck bonus
	local clampedCombo = 0
	if typeof(rawComboCount) == "number" and rawComboCount == rawComboCount and math.abs(rawComboCount) ~= math.huge and rawComboCount > 0 then
		local maxAllowed = math.min(SurfSteerMath.MAX_COMBO, math.max(0, pending.maxCombo or 0))
		clampedCombo = math.clamp(math.floor(rawComboCount + 0.5), 0, maxAllowed)
	end
	local comboLuckMult = SurfSteerMath.ComboLuckMultiplier(clampedCombo)
	local comboUpgraded = false

	local pet = pending.petRecord
	if clampedCombo > 0 then
		local extraRolls = SurfSteerMath.BonusLuckRolls(clampedCombo)
		if extraRolls > 0 and pending.rollDistance then
			local bonusCandidate = PetRoll.RollForDistance(
				pending.rollDistance,
				extraRolls,
				rng,
				data.RecentPets,
				pending.minSizeSteps or 0
			)
			local curOneIn = pet.oneIn or 1
			local candOneIn = bonusCandidate.oneIn or 1
			local curIncome = pet.finalIncome or 0
			local candIncome = bonusCandidate.finalIncome or 0
			if candOneIn > curOneIn or (candOneIn == curOneIn and candIncome > curIncome) then
				copyRolledIntoRecord(pet, bonusCandidate)
				comboUpgraded = true
			end
		end
	end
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
	return pet, clampedCombo, comboLuckMult, comboUpgraded
end

function RollService.ClearPlayer(player: Player)
	if not player then
		return
	end
	local pending = activeRolls[player.UserId]
	if pending then
		finalizeRoll(player, pending.rollId)
	elseif typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("IsSurfing", false)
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
	local speedFactor = 1 + math.clamp((surfBuffs.SpeedMult or 0) * 0.35, 0, 0.25)
	local duration = math.max(0.8, SlopeMath.ComputeRollDuration(targetDistance, 0) / speedFactor)
	local lateralOffset = (rng:NextNumber() * 2 - 1) * 22
	local steps = SlopeMath.RecommendedSteps(0, targetDistance)
	local trajectory = SlopeMath.SampleTrajectorySegment(0, targetDistance, steps, lateralOffset)
	local courseSeed = rng:NextInteger(1, 2147483640)
	local initialCourse = SurfSteerMath.GenerateCourse(courseSeed, AreasConfig.StartGap, targetDistance, lateralOffset)
	local maxCombo = SurfSteerMath.MaxPossibleCombo(initialCourse)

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

	local rollEntry = {
		rollId = rollId,
		petRecord = petRecord,
		timeoutThread = nil :: thread?,
		pendingClash = pendingClash,
		rollDistance = rollDistanceForPet,
		luckRolls = luckRolls,
		minSizeSteps = minSizeSteps,
		maxCombo = maxCombo,
	}
	activeRolls[player.UserId] = rollEntry
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("IsSurfing", true)
	end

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
		courseSeed = courseSeed,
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
			local prevGateDist = pc.gateDistance
			pc.areaKey = ng.AreaKey
			pc.gateDistance = nextBlock.gateDistance
			local segDist = math.max(AreasConfig.StartGap, nextBlock.gateDistance - 1)
			local rolledNext = PetRoll.RollForDistance(segDist, pc.luckRolls, rng, if data then data.RecentPets else nil, pc.minSizeSteps)
			copyRolledIntoRecord(entry.petRecord, rolledNext)
			entry.rollDistance = segDist
			local nextCourseSeed = rng:NextInteger(1, 2147483640)
			local nextCourse = SurfSteerMath.GenerateCourse(nextCourseSeed, prevGateDist, nextBlock.gateDistance, pc.lateralOffset)
			entry.maxCombo = math.min(SurfSteerMath.MAX_COMBO, (entry.maxCombo or 0) + SurfSteerMath.MaxPossibleCombo(nextCourse))
			local nextDuration = math.max(0.8, SlopeMath.ComputeRollDuration(nextBlock.gateDistance, prevGateDist) / pc.speedFactor)
			local nextSteps = SlopeMath.RecommendedSteps(prevGateDist, nextBlock.gateDistance)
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
				courseSeed = nextCourseSeed,
				trajectory = SlopeMath.SampleTrajectorySegment(prevGateDist, nextBlock.gateDistance, nextSteps, pc.lateralOffset),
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
	copyRolledIntoRecord(entry.petRecord, rolledFinal)
	entry.rollDistance = pc.rawTargetDistance
	local finalCourseSeed = rng:NextInteger(1, 2147483640)
	local finalCourse = SurfSteerMath.GenerateCourse(finalCourseSeed, pc.gateDistance, pc.rawTargetDistance, pc.lateralOffset)
	entry.maxCombo = math.min(SurfSteerMath.MAX_COMBO, (entry.maxCombo or 0) + SurfSteerMath.MaxPossibleCombo(finalCourse))

	local finalDuration = math.max(0.8, SlopeMath.ComputeRollDuration(pc.rawTargetDistance, pc.gateDistance) / pc.speedFactor)
	local finalSteps = SlopeMath.RecommendedSteps(pc.gateDistance, pc.rawTargetDistance)
	if entry.timeoutThread then
		task.cancel(entry.timeoutThread)
	end
	entry.timeoutThread = task.delay(finalDuration + 4.0, function()
		finalizeRoll(player, rollId)
	end)

	return {
		ok = true,
		won = true,
		newlyDefeated = markRes.newlyDefeated,
		autoEquipped = markRes.autoEquipped,
		guardianBuff = guardianBuff,
		finalDistance = pc.rawTargetDistance,
		duration = finalDuration,
		courseSeed = finalCourseSeed,
		trajectory = SlopeMath.SampleTrajectorySegment(pc.gateDistance, pc.rawTargetDistance, finalSteps, pc.lateralOffset),
		zoneKey = finalZone.Key,
		zoneName = finalZone.Name,
		pet = entry.petRecord,
	}
end

function RollService.FinishRoll(player: Player, rollId: any, comboCount: any?)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if typeof(rollId) ~= "string" or rollId == "" then
		return { ok = false, error = "Invalid rollId" }
	end
	local pet, clampedCombo, comboLuckMult, comboUpgraded = finalizeRoll(player, rollId, comboCount)
	if not pet then
		return { ok = false, error = "No matching active roll" }
	end
	return {
		ok = true,
		pet = pet,
		comboCount = clampedCombo,
		comboLuckMult = comboLuckMult,
		comboUpgraded = comboUpgraded,
	}
end

return RollService
