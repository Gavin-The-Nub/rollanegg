--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))

local PlayerDataService = {}
local profiles: { [number]: any } = {}
local loadSucceeded: { [number]: boolean } = {}
local dataStore: DataStore? = nil

-- Wrap GetService("DataStoreService") inside pcall so offline Lune tests without DataStore API fall back cleanly.
local okStore, storeOrErr = pcall(function()
	local DataStoreService = game:GetService("DataStoreService")
	return DataStoreService:GetDataStore(GameConfig.DataStoreName)
end)
if okStore then
	dataStore = storeOrErr
end

function PlayerDataService.Init(_deps: any?)
end

local function deepCopy(t: any): any
	if typeof(t) ~= "table" then
		return t
	end
	local copy = {}
	for k, v in pairs(t) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function makeDefaultProfile()
	return {
		Money = GameConfig.StartingMoney,
		Level = 1,
		Xp = 0,
		OwnedBar = 1,
		FenceLevel = 0,
		OwnedTrails = {
			[GameConfig.DefaultTrailId] = true,
		},
		EquippedTrail = GameConfig.DefaultTrailId,
		ThrowPower = 0,
		RecentPets = {},
		EggInventory = deepCopy(GameConfig.StartingEggs),
		PetInventory = {}, -- { [uid] = petRecord }
		PlacedPets = {}, -- { [padIndexString] = uid }
		PendingPlotCash = 0,
	}
end

local function reconcile(saved: any)
	local base = makeDefaultProfile()
	if typeof(saved) ~= "table" then
		return base
	end
	for k, defaultVal in pairs(base) do
		if saved[k] == nil or typeof(saved[k]) ~= typeof(defaultVal) then
			saved[k] = deepCopy(defaultVal)
		end
	end
	if saved.OwnedTrails[GameConfig.DefaultTrailId] ~= true then
		saved.OwnedTrails[GameConfig.DefaultTrailId] = true
	end
	if typeof(saved.EquippedTrail) ~= "string" or saved.OwnedTrails[saved.EquippedTrail] ~= true then
		saved.EquippedTrail = GameConfig.DefaultTrailId
	end
	return saved
end

function PlayerDataService.LoadPlayer(player: Player)
	local key = "player_" .. tostring(player.UserId)
	local loaded: any = nil
	local ok = true
	if dataStore then
		ok = false
		for attempt = 1, 3 do
			local callOk, res = pcall(function()
				return (dataStore :: DataStore):GetAsync(key)
			end)
			if callOk then
				loaded = res
				ok = true
				break
			end
			if attempt < 3 then
				task.wait(0.25 * attempt)
			end
		end
	end
	loadSucceeded[player.UserId] = ok
	local profile = reconcile(loaded)
	profiles[player.UserId] = profile
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("EquippedTrail", profile.EquippedTrail)
	end
	return profile
end

function PlayerDataService.GetData(player: Player)
	if not player then
		return nil
	end
	return profiles[player.UserId]
end

function PlayerDataService.SavePlayer(player: Player): boolean
	if not player then
		return false
	end
	local profile = profiles[player.UserId]
	if not profile or not dataStore then
		return false
	end
	if loadSucceeded[player.UserId] == false then
		if typeof(warn) == "function" then
			warn(("[PlayerDataService] Refusing to save DataStore record for UserId %d because initial load failed"):format(player.UserId))
		end
		return false
	end
	local key = "player_" .. tostring(player.UserId)
	local ok = pcall(function()
		(dataStore :: DataStore):SetAsync(key, profile)
	end)
	return ok
end

function PlayerDataService.UnloadPlayer(player: Player)
	if not player then
		return
	end
	PlayerDataService.SavePlayer(player)
	profiles[player.UserId] = nil
	loadSucceeded[player.UserId] = nil
end

function PlayerDataService.SyncPlayer(player: Player)
	local profile = PlayerDataService.GetData(player)
	if not profile then
		return
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local syncRemote = remotes:WaitForChild("Data_Sync") :: RemoteEvent
	syncRemote:FireClient(player, profile)
end

function PlayerDataService.NotifyPlayer(player: Player, message: string, color: Color3?)
	if not player then
		return
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent
	notifyRemote:FireClient(player, message, color or Color3.fromRGB(255, 255, 255))
end

return PlayerDataService
