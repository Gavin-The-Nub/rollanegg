--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local Boosts = require(Shared:WaitForChild("Boosts"))

type BonusState = {
	id: number,
	expiresAt: number,
	claimed: boolean,
}

local TrainingService = {}
local playerData: any = nil
local lastTrainTime: { [number]: number } = {}
local trainingActive: { [number]: boolean } = {}
local activeBonuses: { [number]: BonusState } = {}
local bonusTokens: { [number]: number } = {}
local nextBonusId = 0
local bonusEmitter: ((Player, number, number) -> ())? = nil
local customTimeProvider: (() -> number)? = nil

local function getServerNow(): number
	if customTimeProvider then
		return customTimeProvider()
	end
	if Workspace and typeof((Workspace :: any).GetServerTimeNow) == "function" then
		local ok, t = pcall(function()
			return Workspace:GetServerTimeNow()
		end)
		if ok and typeof(t) == "number" then
			return t
		end
	end
	return os.clock()
end

local function grantTrainingXp(player: Player, data: any, reps: number): (number, number, boolean)
	local stand = StandsConfig.Get(data.OwnedBar or 1) or StandsConfig.Get(1)
	local xpMult = Boosts.GetPlayerXpMultiplier(player, data)
	local xpGain = math.max(1, math.floor(stand.XpPerRep * reps * xpMult + 0.5))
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
	return xpGain, xpMult, leveledUp
end

local function scheduleNextBonus(player: Player)
	if not bonusEmitter or not player then
		return
	end
	local uid = player.UserId
	if not trainingActive[uid] then
		return
	end
	local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
	if not tapCfg then
		return
	end
	local token = (bonusTokens[uid] or 0) + 1
	bonusTokens[uid] = token
	local minMs = math.floor((tapCfg.MinDelay or 4) * 1000)
	local maxMs = math.max(minMs, math.floor((tapCfg.MaxDelay or 6) * 1000))
	local delaySec = math.random(minMs, maxMs) / 1000
	task.delay(delaySec, function()
		if bonusTokens[uid] ~= token or not trainingActive[uid] then
			return
		end
		local res = TrainingService.SpawnTapBonusForPlayer(player)
		if res.ok then
			local lifetime = tapCfg.Lifetime or 5
			task.delay(lifetime + 0.1, function()
				if bonusTokens[uid] ~= token or not trainingActive[uid] then
					return
				end
				local cur = activeBonuses[uid]
				if cur and cur.id == res.id and not cur.claimed then
					activeBonuses[uid] = nil
					scheduleNextBonus(player)
				end
			end)
		end
	end)
end

function TrainingService.Init(dataService: any)
	playerData = dataService
end

function TrainingService.SetBonusEmitter(fn: ((Player, number, number) -> ())?)
	bonusEmitter = fn
end

function TrainingService.SetTimeProvider(fn: (() -> number)?)
	customTimeProvider = fn
end

function TrainingService.IsTraining(player: Player): boolean
	if not player then
		return false
	end
	return trainingActive[player.UserId] == true
end

function TrainingService.ClearPlayer(player: Player)
	if player then
		local uid = player.UserId
		lastTrainTime[uid] = nil
		trainingActive[uid] = nil
		activeBonuses[uid] = nil
		bonusTokens[uid] = (bonusTokens[uid] or 0) + 1
		if typeof((player :: any).SetAttribute) == "function" then
			player:SetAttribute("IsTraining", false)
			player:SetAttribute("DoubleRepAt", nil)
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
	local uid = player.UserId
	if active == true and trainingActive[uid] == true then
		if typeof((player :: any).SetAttribute) == "function" then
			player:SetAttribute("IsTraining", true)
		end
		return { ok = true, isTraining = true }
	end
	trainingActive[uid] = active
	bonusTokens[uid] = (bonusTokens[uid] or 0) + 1
	activeBonuses[uid] = nil
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("IsTraining", active)
		if not active then
			player:SetAttribute("DoubleRepAt", nil)
		end
	end
	if active then
		scheduleNextBonus(player)
	end
	return { ok = true, isTraining = active }
end

function TrainingService.SpawnTapBonusForPlayer(player: Player)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData or not playerData.GetData(player) then
		return { ok = false, error = "Profile not loaded" }
	end
	local uid = player.UserId
	if not trainingActive[uid] then
		return { ok = false, error = "Not training" }
	end
	local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
	local lifetime = (tapCfg and tapCfg.Lifetime) or 5
	nextBonusId += 1
	local id = nextBonusId
	local expiresAt = getServerNow() + lifetime
	activeBonuses[uid] = {
		id = id,
		expiresAt = expiresAt,
		claimed = false,
	}
	if bonusEmitter then
		bonusEmitter(player, id, expiresAt)
	end
	return { ok = true, id = id, expiresAt = expiresAt }
end

function TrainingService.ClaimTapBonus(player: Player, bonusId: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(bonusId) ~= "number" or bonusId ~= bonusId then
		return { ok = false, error = "Invalid bonus id" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local uid = player.UserId
	if not trainingActive[uid] then
		return { ok = false, error = "Not training" }
	end
	local bonus = activeBonuses[uid]
	if not bonus or bonus.claimed or bonus.id ~= bonusId then
		return { ok = false, error = "Invalid or already claimed bonus" }
	end
	local now = getServerNow()
	if now > bonus.expiresAt then
		activeBonuses[uid] = nil
		return { ok = false, error = "Bonus expired" }
	end

	bonus.claimed = true
	activeBonuses[uid] = nil

	local trainCfg = GameConfig.Training
	local tapCfg = if trainCfg then trainCfg.TapBonus else nil
	local extraReps = (tapCfg and tapCfg.ExtraReps) or 1
	local duration = (trainCfg and trainCfg.RepInterval) or 0.5
	local xpGain, xpMult, leveledUp = grantTrainingXp(player, data, extraReps)

	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("DoubleRepAt", now)
	end
	scheduleNextBonus(player)

	return {
		ok = true,
		extraReps = extraReps,
		xpGained = xpGain,
		xpMultiplier = xpMult,
		leveledUp = leveledUp,
		newLevel = data.Level,
		newXp = data.Xp,
		start = now,
		duration = duration,
	}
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

	local xpGain, xpMult, leveledUp = grantTrainingXp(player, data, 1)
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
