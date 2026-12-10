--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))

local PlayerDataService = {}
local profiles: { [number]: any } = {}
local loadSucceeded: { [number]: boolean } = {}
local dataStore: DataStore? = nil
local dataStoreInitErr: string? = nil

-- Wrap GetService("DataStoreService") inside pcall so offline Lune tests without DataStore API fall back cleanly.
local okStore, storeOrErr = pcall(function()
	local DataStoreService = game:GetService("DataStoreService")
	return DataStoreService:GetDataStore(GameConfig.DataStoreName)
end)
if okStore then
	dataStore = storeOrErr
else
	dataStoreInitErr = tostring(storeOrErr)
end

function PlayerDataService.Init(_deps: any?)
end

function PlayerDataService.IsDataStoreAvailable(): boolean
	return dataStore ~= nil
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
		DiscoveredPets = {}, -- { [petId] = true }
		TotalEggsRolled = 0,
		BestLuckOneIn = 0,
		BestLuckPetName = "",
		LastLogoutTime = 0,
		DailyReward = {
			StreakDay = 0,
			LastClaimTime = 0,
		},
		ActiveBoosts = {
			LuckMult = 1,
			LuckExpiresAt = 0,
			MoneyMult = 1,
			MoneyExpiresAt = 0,
			XpMult = 1,
			XpExpiresAt = 0,
		},
		LuckyThrows = {
			x10 = 0,
			x50 = 0,
		},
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
		elseif typeof(defaultVal) == "table" then
			for subK, subDef in pairs(defaultVal :: { [string]: any }) do
				if saved[k][subK] == nil or typeof(saved[k][subK]) ~= typeof(subDef) then
					saved[k][subK] = deepCopy(subDef)
				end
			end
		end
	end
	if saved.OwnedTrails[GameConfig.DefaultTrailId] ~= true then
		saved.OwnedTrails[GameConfig.DefaultTrailId] = true
	end
	if typeof(saved.EquippedTrail) ~= "string" or saved.OwnedTrails[saved.EquippedTrail] ~= true then
		saved.EquippedTrail = GameConfig.DefaultTrailId
	end
	for _, pet in pairs(saved.PetInventory) do
		if typeof(pet) == "table" and typeof(pet.petId) == "string" then
			saved.DiscoveredPets[pet.petId] = true
		end
	end
	return saved
end

local function readWithRetries(key: string): (boolean, any, string?)
	if not dataStore then
		return false, nil, dataStoreInitErr or "DataStore unavailable"
	end
	local lastErr: string? = nil
	for attempt = 1, 3 do
		local callOk, res = pcall(function()
			return (dataStore :: DataStore):GetAsync(key)
		end)
		if callOk then
			return true, res, nil
		end
		lastErr = tostring(res)
		if attempt < 3 then
			task.wait(0.25 * attempt)
		end
	end
	return false, nil, lastErr
end

function PlayerDataService.LoadPlayer(player: Player)
	local primaryKey = "User_" .. tostring(player.UserId)
	local legacyKey = "player_" .. tostring(player.UserId)
	local loaded: any = nil
	local ok = true
	local loadErr: string? = nil

	if dataStore then
		ok, loaded, loadErr = readWithRetries(primaryKey)
		if ok and loaded == nil then
			local legacyOk, legacyData, legacyErr = readWithRetries(legacyKey)
			if legacyOk then
				loaded = legacyData
			else
				ok = false
				loadErr = legacyErr
			end
		end
		if not ok and typeof(warn) == "function" then
			warn(("[PlayerDataService] Failed to load DataStore for UserId %d (%s). If testing in Studio, publish the place to Roblox and enable 'Enable Studio Access to API Services' in Game Settings > Security."):format(
				player.UserId,
				tostring(loadErr)
			))
		end
	end

	loadSucceeded[player.UserId] = ok
	local profile = reconcile(loaded)
	profiles[player.UserId] = profile
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("EquippedTrail", profile.EquippedTrail)
		player:SetAttribute("DataLoadFailed", not ok)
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
	profile.LastLogoutTime = os.time()
	local key = "User_" .. tostring(player.UserId)
	local snapshot = deepCopy(profile)
	local userIds = if player.UserId and player.UserId > 0 then { player.UserId } else nil
	local ok, err = pcall(function()
		local ds = dataStore :: any
		if typeof(ds.UpdateAsync) == "function" then
			ds:UpdateAsync(key, function(_prev: any)
				return snapshot, userIds
			end)
		elseif userIds then
			ds:SetAsync(key, snapshot, userIds)
		else
			ds:SetAsync(key, snapshot)
		end
	end)
	if not ok and typeof(warn) == "function" then
		warn(("[PlayerDataService] Failed to save DataStore for UserId %d: %s"):format(player.UserId, tostring(err)))
	end
	return ok
end

function PlayerDataService.DiscardPlayer(player: Player)
	if not player then
		return
	end
	profiles[player.UserId] = nil
	loadSucceeded[player.UserId] = nil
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
