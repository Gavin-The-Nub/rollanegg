--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local PetRoll = require(Shared:WaitForChild("PetRoll"))
local Boosts = require(Shared:WaitForChild("Boosts"))

local RollService = {}
local playerData: any = nil
local activeRolls: { [number]: { rollId: string, petRecord: any, timeoutThread: thread? } } = {}
local rng = Random.new()
local onRollFinished: ((Player, any, boolean) -> ())? = nil

function RollService.Init(dataService: any)
	playerData = dataService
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
	local variance = math.clamp((rng:NextNumber() * 2 - 1) * 0.02, -0.02, 0.02)
	local targetDistance = SlopeMath.ComputeTargetDistance(pushPower, clampedMeter, variance)
	local zone = SlopeMath.GetZoneAtDistance(targetDistance)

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
	local luckRolls = math.min(250, Boosts.GetLuckRolls(player, data) * luckyThrowMult)
	local rolled = PetRoll.RollForDistance(targetDistance, luckRolls, rng, data.RecentPets)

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
	local duration = SlopeMath.ComputeRollDuration(targetDistance)
	local lateralOffset = (rng:NextNumber() * 2 - 1) * 22
	local trajectory = SlopeMath.SampleTrajectory(targetDistance, 64, lateralOffset)

	local rollEntry: { rollId: string, petRecord: any, timeoutThread: thread? } = {
		rollId = rollId,
		petRecord = petRecord,
		timeoutThread = nil,
	}
	activeRolls[player.UserId] = rollEntry

	-- Auto-finalize safeguard if client disconnects or stalls
	rollEntry.timeoutThread = task.delay(duration + 3.5, function()
		finalizeRoll(player, rollId)
	end)

	if luckyThrowTier ~= nil then
		playerData.SyncPlayer(player)
	end

	return {
		ok = true,
		rollId = rollId,
		trailId = data.EquippedTrail or GameConfig.DefaultTrailId,
		targetDistance = targetDistance,
		duration = duration,
		zoneKey = zone.Key,
		zoneName = zone.Name,
		pet = petRecord,
		trajectory = trajectory,
		luckyThrowTier = luckyThrowTier,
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
