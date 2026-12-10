--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local PetRoll = require(Shared:WaitForChild("PetRoll"))

local RollService = {}
local playerData: any = nil
local activeRolls: { [number]: { rollId: string, petRecord: any, timeoutThread: thread? } } = {}
local rng = Random.new()

function RollService.Init(dataService: any)
	playerData = dataService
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
	data.PetInventory[pet.uid] = pet
	playerData.SyncPlayer(player)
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

function RollService.StartRoll(player: Player, eggId: any, meterNormalized: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if activeRolls[player.UserId] then
		return { ok = false, error = "Egg is already rolling" }
	end
	if typeof(eggId) ~= "string"
		or typeof(meterNormalized) ~= "number"
		or meterNormalized ~= meterNormalized
		or math.abs(meterNormalized) == math.huge
		or meterNormalized < 0 then
		return { ok = false, error = "Invalid roll parameters" }
	end
	local egg = EggsConfig.Get(eggId)
	if not egg then
		return { ok = false, error = "Unknown egg" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local count = data.EggInventory[eggId] or 0
	if count < 1 then
		return { ok = false, error = "No eggs of this type" }
	end

	-- Deduct egg atomically before rolling
	data.EggInventory[eggId] = count - 1
	local clampedMeter = math.clamp(meterNormalized, 0, 1)
	local pushPower = LevelConfig.ThrowPowerForLevel(data.Level or 1)
	local variance = math.clamp((rng:NextNumber() * 2 - 1) * 0.03, -0.03, 0.03)
	local targetDistance = SlopeMath.ComputeTargetDistance(pushPower, egg.PowerMultiplier, clampedMeter, variance)
	local zone = SlopeMath.GetZoneAtDistance(targetDistance)

	local rolled = PetRoll.RollForDistance(targetDistance, egg.LuckBonus, rng)
	local uid = HttpService:GenerateGUID(false)
	local petRecord = {
		uid = uid,
		petId = rolled.petId,
		modelName = rolled.modelName,
		name = rolled.name,
		area = rolled.area,
		areaName = rolled.areaName,
		rarity = rolled.rarity,
		baseIncome = rolled.baseIncome,
		mutation = rolled.mutation,
		multiplier = rolled.multiplier,
		finalIncome = rolled.finalIncome,
	}

	local rollId = HttpService:GenerateGUID(false)
	local duration = math.clamp(2.2 + (targetDistance / 3500) * 3.8, 2.2, 6.5)
	local lateralOffset = (rng:NextNumber() * 2 - 1) * 24
	local trajectory = SlopeMath.SampleTrajectory(targetDistance, 64, lateralOffset)

	local rollEntry: { rollId: string, petRecord: any, timeoutThread: thread? } = {
		rollId = rollId,
		petRecord = petRecord,
		timeoutThread = nil,
	}
	activeRolls[player.UserId] = rollEntry
	playerData.SyncPlayer(player)

	-- Auto-finalize safeguard if client disconnects or stalls
	rollEntry.timeoutThread = task.delay(duration + 3.5, function()
		finalizeRoll(player, rollId)
	end)

	return {
		ok = true,
		rollId = rollId,
		eggId = eggId,
		targetDistance = targetDistance,
		duration = duration,
		zoneKey = zone.Key,
		zoneName = zone.Name,
		pet = petRecord,
		trajectory = trajectory,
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
