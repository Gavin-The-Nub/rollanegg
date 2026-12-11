--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))

local PlayerDataService = {}
local profiles: { [number]: any } = {}
local loadSucceeded: { [number]: boolean } = {}
local sessionLost: { [number]: boolean } = {}
local activeSaveUsers: { [number]: boolean } = {}
local inFlightSaves = 0
local dataStore: DataStore? = nil
local dataStoreInitErr: string? = nil
local warnedUnavailable = false

local LEASE_SECONDS = 90
local SESSION_ID = (function()
	local okGuid, guid = pcall(function()
		return game:GetService("HttpService"):GenerateGUID(false)
	end)
	if okGuid and typeof(guid) == "string" and guid ~= "" then
		return guid
	end
	return tostring(os.time()) .. "_" .. tostring(math.random(100000, 999999))
end)()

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

local function isFiniteNumber(v: any): boolean
	return typeof(v) == "number" and v == v and math.abs(v) ~= math.huge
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
		ProcessedReceipts = {}, -- { [purchaseId] = epochSeconds }
		Settings = {
			MusicEnabled = true,
			MusicVolume = 100,
			SoundsEnabled = true,
			SoundsVolume = 100,
			WalkSpeed = GameConfig.WalkSpeed or 24,
			Graphics = "High",
			OtherAnimals = "Show",
			YourAnimals = "Show",
			Cutscenes = "Full",
			AutoSell = {},
		},
		RedeemedCodes = {},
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
	local s = saved.Settings
	local mv = tonumber(s.MusicVolume)
	s.MusicVolume = if isFiniteNumber(mv) then math.clamp(math.floor((mv :: number) + 0.5), 0, 100) else 100
	local sv = tonumber(s.SoundsVolume)
	s.SoundsVolume = if isFiniteNumber(sv) then math.clamp(math.floor((sv :: number) + 0.5), 0, 100) else 100
	local ws = tonumber(s.WalkSpeed)
	local defaultWs = math.clamp(GameConfig.WalkSpeed or 24, 16, 30)
	s.WalkSpeed = if isFiniteNumber(ws) then math.clamp(math.floor((ws :: number) + 0.5), 16, 30) else defaultWs
	if s.Graphics ~= "High" and s.Graphics ~= "Low" then
		s.Graphics = "High"
	end
	if s.OtherAnimals ~= "Show" and s.OtherAnimals ~= "Hide" then
		s.OtherAnimals = "Show"
	end
	if s.YourAnimals ~= "Show" and s.YourAnimals ~= "Hide" then
		s.YourAnimals = "Show"
	end
	if s.Cutscenes ~= "Full" and s.Cutscenes ~= "Short" then
		s.Cutscenes = "Full"
	end
	if typeof(s.AutoSell) ~= "table" then
		s.AutoSell = {}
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
	else
		ok = false
		loadErr = dataStoreInitErr or "DataStore unavailable"
		if not warnedUnavailable and typeof(warn) == "function" then
			warnedUnavailable = true
			warn(("[PlayerDataService] DataStore unavailable (%s). Progress will NOT save! To enable saving in Studio, publish the place to Roblox and enable 'Enable Studio Access to API Services' in Game Settings > Security."):format(
				tostring(loadErr)
			))
		end
	end

	loadSucceeded[player.UserId] = ok
	sessionLost[player.UserId] = false
	if typeof(loaded) == "table" then
		loaded._SessionLock = nil
	end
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

function PlayerDataService.SavePlayer(player: Player, releaseLock: boolean?): boolean
	if not player then
		return false
	end
	local userId = player.UserId
	local profile = profiles[userId]
	if not profile or not dataStore then
		return false
	end
	if loadSucceeded[userId] == false then
		if typeof(warn) == "function" then
			warn(("[PlayerDataService] Refusing to save DataStore record for UserId %d because initial load failed"):format(userId))
		end
		return false
	end
	if sessionLost[userId] == true then
		if typeof(warn) == "function" then
			warn(("[PlayerDataService] Refusing to save DataStore record for UserId %d because another server holds the session lock"):format(userId))
		end
		return false
	end

	if activeSaveUsers[userId] then
		-- Wait briefly if another coroutine is already saving this user (e.g. autosave vs leave)
		local deadline = os.clock() + 5
		while activeSaveUsers[userId] and os.clock() < deadline do
			task.wait(0.05)
		end
	end

	activeSaveUsers[userId] = true
	inFlightSaves += 1

	profile.LastLogoutTime = os.time()
	local key = "User_" .. tostring(userId)
	local snapshot = deepCopy(profile)
	snapshot._SessionLock = if releaseLock
		then nil
		else {
			SessionId = SESSION_ID,
			LeaseUntil = os.time() + LEASE_SECONDS,
		}
	local userIds = if userId and userId > 0 then { userId } else nil

	local ok = false
	local lastErr: string? = nil
	local fencedOut = false
	for attempt = 1, 3 do
		local callOk, err = pcall(function()
			local ds = dataStore :: any
			if typeof(ds.UpdateAsync) == "function" then
				ds:UpdateAsync(key, function(prev: any)
					if typeof(prev) == "table" and typeof(prev._SessionLock) == "table" then
						local lock = prev._SessionLock
						if lock.SessionId ~= nil and lock.SessionId ~= SESSION_ID and (lock.LeaseUntil or 0) > os.time() then
							fencedOut = true
							return nil
						end
					end
					return snapshot, userIds
				end)
			elseif userIds then
				ds:SetAsync(key, snapshot, userIds)
			else
				ds:SetAsync(key, snapshot)
			end
		end)
		if fencedOut then
			sessionLost[userId] = true
			ok = false
			lastErr = "Session lock held by another server"
			break
		end
		if callOk then
			ok = true
			break
		end
		lastErr = tostring(err)
		if attempt < 3 then
			task.wait(0.25 * attempt)
		end
	end

	inFlightSaves -= 1
	activeSaveUsers[userId] = nil

	if not ok and typeof(warn) == "function" then
		warn(("[PlayerDataService] Failed to save DataStore for UserId %d: %s"):format(userId, tostring(lastErr)))
	end
	return ok
end

function PlayerDataService.SaveAllAndWait(timeoutSec: number?)
	local timeout = timeoutSec or 25
	local start = os.clock()
	local Players = game:GetService("Players")
	for _, p in ipairs(Players:GetPlayers()) do
		if profiles[p.UserId] and not activeSaveUsers[p.UserId] then
			task.spawn(PlayerDataService.SavePlayer, p, true)
		end
	end
	while inFlightSaves > 0 and (os.clock() - start) < timeout do
		task.wait(0.05)
	end
end

function PlayerDataService.DiscardPlayer(player: Player)
	if not player then
		return
	end
	profiles[player.UserId] = nil
	loadSucceeded[player.UserId] = nil
	sessionLost[player.UserId] = nil
end

function PlayerDataService.UnloadPlayer(player: Player)
	if not player then
		return
	end
	PlayerDataService.SavePlayer(player, true)
	profiles[player.UserId] = nil
	loadSucceeded[player.UserId] = nil
	sessionLost[player.UserId] = nil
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

function PlayerDataService.HasProcessedReceipt(player: Player, purchaseId: string): boolean
	local profile = PlayerDataService.GetData(player)
	if not profile or typeof(purchaseId) ~= "string" or purchaseId == "" then
		return false
	end
	return typeof(profile.ProcessedReceipts) == "table" and profile.ProcessedReceipts[purchaseId] ~= nil
end

function PlayerDataService.RecordProcessedReceipt(player: Player, purchaseId: string)
	local profile = PlayerDataService.GetData(player)
	if not profile or typeof(purchaseId) ~= "string" or purchaseId == "" then
		return
	end
	if typeof(profile.ProcessedReceipts) ~= "table" then
		profile.ProcessedReceipts = {}
	end
	profile.ProcessedReceipts[purchaseId] = os.time()

	-- Bound receipt history to the newest 100 entries to keep profile size small
	local keys: { { id: string, ts: number } } = {}
	for id, ts in pairs(profile.ProcessedReceipts) do
		table.insert(keys, { id = id, ts = if typeof(ts) == "number" then ts else 0 })
	end
	if #keys > 100 then
		table.sort(keys, function(a, b)
			return a.ts < b.ts
		end)
		for i = 1, #keys - 100 do
			profile.ProcessedReceipts[keys[i].id] = nil
		end
	end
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
