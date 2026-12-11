--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local CodesConfig = require(Config:WaitForChild("CodesConfig"))
local Boosts = require(Shared:WaitForChild("Boosts"))

local SettingsService = {}
SettingsService.MIN_WALK_SPEED = 16
SettingsService.MAX_WALK_SPEED = 30

local playerData: any = nil
local onRewardsChanged: ((Player) -> ())? = nil

function SettingsService.Init(dataService: any, rewardsChangedFn: ((Player) -> ())?)
	playerData = dataService
	onRewardsChanged = rewardsChangedFn
end

local function isFiniteNumber(v: any): boolean
	return typeof(v) == "number" and v == v and math.abs(v) ~= math.huge
end

function SettingsService.GetWalkSpeed(player: Player): number
	local fallback = math.clamp(GameConfig.WalkSpeed or 24, SettingsService.MIN_WALK_SPEED, SettingsService.MAX_WALK_SPEED)
	if not playerData or not player then
		return fallback
	end
	local data = playerData.GetData(player)
	local ws = if data and typeof(data.Settings) == "table" then data.Settings.WalkSpeed else nil
	if isFiniteNumber(ws) then
		return math.clamp(math.floor(ws + 0.5), SettingsService.MIN_WALK_SPEED, SettingsService.MAX_WALK_SPEED)
	end
	return fallback
end

function SettingsService.ApplyWalkSpeed(player: Player)
	if not player then
		return
	end
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and humanoid.WalkSpeed > 0 then
		humanoid.WalkSpeed = SettingsService.GetWalkSpeed(player)
	end
end

function SettingsService.UpdateSettings(player: Player, patch: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(patch) ~= "table" then
		return { ok = false, error = "Invalid settings payload" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof(data.Settings) ~= "table" then
		return { ok = false, error = "Settings missing" }
	end
	local s = data.Settings

	if typeof(patch.MusicEnabled) == "boolean" then
		s.MusicEnabled = patch.MusicEnabled
	end
	if isFiniteNumber(patch.MusicVolume) then
		s.MusicVolume = math.clamp(math.floor(patch.MusicVolume + 0.5), 0, 100)
	end
	if typeof(patch.SoundsEnabled) == "boolean" then
		s.SoundsEnabled = patch.SoundsEnabled
	end
	if isFiniteNumber(patch.SoundsVolume) then
		s.SoundsVolume = math.clamp(math.floor(patch.SoundsVolume + 0.5), 0, 100)
	end
	if isFiniteNumber(patch.WalkSpeed) then
		s.WalkSpeed = math.clamp(math.floor(patch.WalkSpeed + 0.5), SettingsService.MIN_WALK_SPEED, SettingsService.MAX_WALK_SPEED)
		SettingsService.ApplyWalkSpeed(player)
	end
	if patch.Graphics == "High" or patch.Graphics == "Low" then
		s.Graphics = patch.Graphics
	end
	if patch.OtherAnimals == "Show" or patch.OtherAnimals == "Hide" then
		s.OtherAnimals = patch.OtherAnimals
	end
	if patch.YourAnimals == "Show" or patch.YourAnimals == "Hide" then
		s.YourAnimals = patch.YourAnimals
	end
	if patch.Cutscenes == "Full" or patch.Cutscenes == "Short" then
		s.Cutscenes = patch.Cutscenes
	end
	if patch.AutoSellAllOff == true then
		s.AutoSell = {}
	elseif typeof(patch.AutoSellRarity) == "table" then
		local rName = patch.AutoSellRarity.rarity
		local enabled = patch.AutoSellRarity.enabled
		if typeof(rName) == "string" and RarityConfig.ByName[rName] ~= nil and typeof(enabled) == "boolean" then
			if typeof(s.AutoSell) ~= "table" then
				s.AutoSell = {}
			end
			if enabled then
				s.AutoSell[rName] = true
			else
				s.AutoSell[rName] = nil
			end
		end
	end

	playerData.SyncPlayer(player)
	return { ok = true, settings = s }
end

function SettingsService.RedeemCode(player: Player, rawCode: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(rawCode) ~= "string" or #rawCode > 32 then
		return { ok = false, error = "Invalid code" }
	end
	local entry = CodesConfig.Get(rawCode)
	if not entry or entry.Active ~= true then
		return { ok = false, error = "Invalid or expired code" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof(data.RedeemedCodes) ~= "table" then
		data.RedeemedCodes = {}
	end
	if data.RedeemedCodes[entry.Code] == true then
		return { ok = false, error = "Code already redeemed!" }
	end

	data.RedeemedCodes[entry.Code] = true
	if typeof(entry.Cash) == "number" and entry.Cash > 0 then
		data.Money = (data.Money or 0) + math.floor(entry.Cash)
	end
	if entry.Boost ~= nil then
		Boosts.ApplyTimedBoost(data, entry.Boost, os.time())
	end

	playerData.SyncPlayer(player)
	if entry.Boost ~= nil and onRewardsChanged then
		onRewardsChanged(player)
	end
	return { ok = true, summary = entry.Label }
end

return SettingsService
