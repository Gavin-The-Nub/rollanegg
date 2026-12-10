--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local Boosts = require(Shared:WaitForChild("Boosts"))

local TrainingService = {}
local playerData: any = nil
local lastTrainTime: { [number]: number } = {}

function TrainingService.Init(dataService: any)
	playerData = dataService
end

function TrainingService.ClearPlayer(player: Player)
	if player then
		lastTrainTime[player.UserId] = nil
		if typeof((player :: any).SetAttribute) == "function" then
			player:SetAttribute("IsTraining", false)
		end
	end
end

function TrainingService.SetTrainingState(player: Player, active: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if typeof(active) ~= "boolean" then
		return { ok = false, error = "Invalid training state" }
	end
	if not playerData or not playerData.GetData(player) then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("IsTraining", active)
	end
	return { ok = true, isTraining = active }
end

function TrainingService.TrainRep(player: Player)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	local now = tick()
	local prev = lastTrainTime[player.UserId]
	if prev ~= nil and (now - prev) < GameConfig.TrainCooldown then
		return { ok = false, error = "Training too fast" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	lastTrainTime[player.UserId] = now

	local stand = StandsConfig.Get(data.OwnedBar or 1) or StandsConfig.Get(1)
	local xpMult = Boosts.GetPlayerXpMultiplier(player, data)
	local xpGain = math.max(1, math.floor(stand.XpPerRep * xpMult + 0.5))
	data.Xp += xpGain

	local leveledUp = false
	while data.Level < LevelConfig.MaxLevel do
		local needed = LevelConfig.XpForLevel(data.Level)
		if data.Xp >= needed then
			data.Xp -= needed
			data.Level += 1
			leveledUp = true
		else
			break
		end
	end

	playerData.SyncPlayer(player)
	return {
		ok = true,
		xpGained = xpGain,
		xpMultiplier = xpMult,
		leveledUp = leveledUp,
		newLevel = data.Level,
		newXp = data.Xp,
	}
end

return TrainingService
