--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

-- Build minimal loader for Config + Server services
local cache: { [string]: any } = {}
local function loadWithEnv(path: string, env: { [string]: any })
	return Runner.loadLuau(path, env)
end

local configNames = { "GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "TrailsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig", "MonetizationConfig" }
local configFolder: { [string]: any } = {}
for _, n in ipairs(configNames) do
	configFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Config/" .. n .. ".luau" }
end
function configFolder:WaitForChild(name: string) return configFolder[name] end

local sharedNames = { "Boosts", "SlopeMath", "RollMeterMath", "PetRoll", "NumberFormat" }
local sharedFolder: { [string]: any } = {}
for _, n in ipairs(sharedNames) do
	sharedFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Shared/" .. n .. ".luau" }
end
function sharedFolder:WaitForChild(name: string) return sharedFolder[name] end

local syncLog: { any } = {}
local notifyLog: { any } = {}
local remotesFolder = {
	Data_Sync = { FireClient = function(_, plr, data) table.insert(syncLog, { plr = plr, data = data }) end },
	Notify = { FireClient = function(_, plr, msg, color) table.insert(notifyLog, { plr = plr, msg = msg, color = color }) end },
}
function remotesFolder:WaitForChild(name: string) return (remotesFolder :: any)[name] end

local repStorage = {
	Config = configFolder,
	Shared = sharedFolder,
	Remotes = remotesFolder,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		if name == "Shared" then return sharedFolder end
		if name == "Remotes" then return remotesFolder end
		return nil
	end,
}
configFolder.Parent = repStorage
sharedFolder.Parent = repStorage

local function req(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder
			cache[target._path] = loadWithEnv(target._path, {
				script = { Name = target.Name, Parent = parent },
				require = req,
				game = {
					GetService = function(_, svc)
						if svc == "ReplicatedStorage" then return repStorage end
						if svc == "DataStoreService" then error("Disabled in offline test") end
						if svc == "HttpService" then return { GenerateGUID = function() return "uid-1" end } end
						return {}
					end,
					BindToClose = function() end,
				},
			})
		end
		return cache[target._path]
	end
	error("Bad require: " .. tostring(target))
end

local function loadService(path: string, extraDeps: { [string]: any }?)
	local env = {
		script = { Name = path, Parent = {} },
		require = req,
		game = {
			GetService = function(_, svc)
				if svc == "ReplicatedStorage" then return repStorage end
				if svc == "DataStoreService" then error("API disabled") end
				if svc == "HttpService" then return { GenerateGUID = function() return "uid-1" end } end
				return {}
			end,
			BindToClose = function() end,
		},
	}
	if extraDeps then
		for k, v in pairs(extraDeps) do (env :: any)[k] = v end
	end
	return loadWithEnv(path, env)
end

local PlayerDataService = loadService("src/ServerScriptService/PlayerDataService.luau")
local ShopService = loadService("src/ServerScriptService/ShopService.luau")
local TrainingService = loadService("src/ServerScriptService/TrainingService.luau")

PlayerDataService.Init({})
ShopService.Init(PlayerDataService)
TrainingService.Init(PlayerDataService)

local fakePlayer = { UserId = 101, Name = "Tester" }
local data = PlayerDataService.LoadPlayer(fakePlayer)
Runner.assertEq(data.Money, 100, "Starts with 100 money")
Runner.assertEq(data.EggInventory.BasicEgg, 1, "Starts with 1 BasicEgg")
Runner.assertEq(PlayerDataService.GetData(fakePlayer), data, "GetData returns loaded profile")
Runner.assertEq(PlayerDataService.IsDataStoreAvailable(), false, "Offline PlayerDataService reports DataStore unavailable")

-- Verify new profile fields exist by default
Runner.assertEq(type(data.DiscoveredPets), "table", "Default DiscoveredPets table exists")
Runner.assertEq(data.TotalEggsRolled, 0, "Default TotalEggsRolled is 0")
Runner.assertEq(data.BestLuckOneIn, 0, "Default BestLuckOneIn is 0")
Runner.assertEq(data.BestLuckPetName, "", "Default BestLuckPetName is empty string")
Runner.assertEq(data.LastLogoutTime, 0, "Default LastLogoutTime is 0")
Runner.assertEq(data.DailyReward.StreakDay, 0, "Default DailyReward.StreakDay is 0")
Runner.assertEq(data.ActiveBoosts.LuckMult, 1, "Default ActiveBoosts.LuckMult is 1")
Runner.assertEq(data.LuckyThrows.x10, 0, "Default LuckyThrows.x10 is 0")
Runner.assertEq(data.LuckyThrows.x50, 0, "Default LuckyThrows.x50 is 0")

-- BuyEgg validations
local badQty = ShopService.BuyEgg(fakePlayer, "BasicEgg", -5)
Runner.assertEq(badQty.ok, false, "Rejects negative quantity")
local badZero = ShopService.BuyEgg(fakePlayer, "BasicEgg", 0)
Runner.assertEq(badZero.ok, false, "Rejects zero quantity")
local badFloat = ShopService.BuyEgg(fakePlayer, "BasicEgg", 1.5)
Runner.assertEq(badFloat.ok, false, "Rejects fractional quantity")
local badNan = ShopService.BuyEgg(fakePlayer, "BasicEgg", 0 / 0)
Runner.assertEq(badNan.ok, false, "Rejects NaN quantity")
local badInf = ShopService.BuyEgg(fakePlayer, "BasicEgg", math.huge)
Runner.assertEq(badInf.ok, false, "Rejects Inf quantity")
local badOverMax = ShopService.BuyEgg(fakePlayer, "BasicEgg", 100)
Runner.assertEq(badOverMax.ok, false, "Rejects quantity > 99")
local badEggId = ShopService.BuyEgg(fakePlayer, "NonExistentEgg", 1)
Runner.assertEq(badEggId.ok, false, "Rejects unknown eggId")
local badEggType = ShopService.BuyEgg(fakePlayer, 123, 1)
Runner.assertEq(badEggType.ok, false, "Rejects non-string eggId")

local syncBefore = #syncLog
local okBuy = ShopService.BuyEgg(fakePlayer, "BasicEgg", 2)
Runner.assertEq(okBuy.ok, true, "Buys 2 BasicEggs for 50")
Runner.assertEq(data.Money, 50, "Money deducted atomically")
Runner.assertEq(data.EggInventory.BasicEgg, 3, "Eggs incremented")
Runner.assertEq(#syncLog, syncBefore + 1, "SyncPlayer called on BuyEgg")

local tooExpensiveEgg = ShopService.BuyEgg(fakePlayer, "SpottedEgg", 1)
Runner.assertEq(tooExpensiveEgg.ok, false, "Rejects BuyEgg when insufficient money")
Runner.assertEq(data.Money, 50, "Money unchanged after failed BuyEgg")

-- BuyStand test
local badStand = ShopService.BuyStand(fakePlayer, 0)
Runner.assertEq(badStand.ok, false, "Rejects standIndex 0")
local badStandNan = ShopService.BuyStand(fakePlayer, 0 / 0)
Runner.assertEq(badStandNan.ok, false, "Rejects NaN standIndex")
local badStandOwned = ShopService.BuyStand(fakePlayer, 1)
Runner.assertEq(badStandOwned.ok, false, "Rejects already-owned Wooden Bar")

local okStand = ShopService.BuyStand(fakePlayer, 2) -- Steel Bar costs 50
Runner.assertEq(okStand.ok, true, "Buys Steel Bar")
Runner.assertEq(data.Money, 0, "Money 0 after bar")
Runner.assertEq(data.OwnedBar, 2, "OwnedBar = 2")

local tooExpensiveStand = ShopService.BuyStand(fakePlayer, 3)
Runner.assertEq(tooExpensiveStand.ok, false, "Rejects BuyStand when insufficient money")

-- TrainingService test (Steel Bar gives 2 XP/rep; Trail multiplies XP)
local rep1 = TrainingService.TrainRep(fakePlayer)
Runner.assertEq(rep1.ok, true, "First rep succeeds")
Runner.assertEq(rep1.xpGained, 2, "Steel Bar with StarterTrail gives 2 XP")
local repCooldown = TrainingService.TrainRep(fakePlayer)
Runner.assertEq(repCooldown.ok, false, "Immediate second rep blocked by cooldown")

-- BuyTrail & EquipTrail & SetThrowPower tests
data.Money = 5000
local badTrail = ShopService.BuyTrail(fakePlayer, "FakeTrail")
Runner.assertEq(badTrail.ok, false, "Rejects unknown trail")
local dupStarter = ShopService.BuyTrail(fakePlayer, "StarterTrail")
Runner.assertEq(dupStarter.ok, false, "Rejects already-owned StarterTrail")
local buyForestTrail = ShopService.BuyTrail(fakePlayer, "ForestTrail") -- costs 100, 1.25x
Runner.assertEq(buyForestTrail.ok, true, "Buys ForestTrail")
Runner.assertEq(data.EquippedTrail, "ForestTrail", "Auto-equips purchased trail")
local buySavannaTrail = ShopService.BuyTrail(fakePlayer, "SavannaTrail") -- costs 1200, 1.6x
Runner.assertEq(buySavannaTrail.ok, true, "Buys SavannaTrail")
Runner.assertEq(data.EquippedTrail, "SavannaTrail", "Equips SavannaTrail")
local equipBack = ShopService.EquipTrail(fakePlayer, "ForestTrail")
Runner.assertEq(equipBack.ok, true, "Can re-equip owned ForestTrail")
Runner.assertEq(data.EquippedTrail, "ForestTrail", "EquippedTrail updated to ForestTrail")

TrainingService.ClearPlayer(fakePlayer)
data.OwnedBar = 3 -- 4 XP/rep * 1.25x ForestTrail = 5 XP
local repTrail = TrainingService.TrainRep(fakePlayer)
Runner.assertEq(repTrail.ok, true, "Rep with ForestTrail succeeds")
Runner.assertEq(repTrail.xpGained, 5, "4 * 1.25 = 5 XP with ForestTrail")

local badPow = ShopService.SetThrowPower(fakePlayer, -10)
Runner.assertEq(badPow.ok, false, "Rejects negative ThrowPower")
local setPow = ShopService.SetThrowPower(fakePlayer, 10)
Runner.assertEq(setPow.ok, true, "SetThrowPower clamps valid number")
data.Money = 0

-- UpgradeFence test
local failFence = ShopService.UpgradeFence(fakePlayer)
Runner.assertEq(failFence.ok, false, "Rejects fence upgrade with 0 money")

data.Money = 1e12
local upg1 = ShopService.UpgradeFence(fakePlayer)
Runner.assertEq(upg1.ok, true, "Upgrades fence to level 1")
Runner.assertEq(upg1.newLevel, 1, "Fence level 1")
Runner.assertEq(upg1.slots, 10, "Fence level 1 gives 10 slots")
Runner.assertEq(data.FenceLevel, 1, "Profile FenceLevel updated")

local upg2 = ShopService.UpgradeFence(fakePlayer)
Runner.assertEq(upg2.ok, true, "Upgrades fence to level 2")
local upg3 = ShopService.UpgradeFence(fakePlayer)
Runner.assertEq(upg3.ok, true, "Upgrades fence to level 3")
local upg4 = ShopService.UpgradeFence(fakePlayer)
Runner.assertEq(upg4.ok, true, "Upgrades fence to level 4 (max)")
Runner.assertEq(upg4.slots, 16, "Fence level 4 gives 16 slots")
local upgMax = ShopService.UpgradeFence(fakePlayer)
Runner.assertEq(upgMax.ok, false, "Rejects fence upgrade beyond max level")

-- Training level-up & ClearPlayer test
TrainingService.ClearPlayer(fakePlayer)
local LevelConfig = req(configFolder.LevelConfig)
data.OwnedBar = 10 -- Aqua Neon Bar gives 512 XP/rep
local repLvl = TrainingService.TrainRep(fakePlayer)
Runner.assertEq(repLvl.ok, true, "Rep after ClearPlayer succeeds")
Runner.assertEq(repLvl.xpGained, 640, "Aqua Neon Bar with ForestTrail (1.25x) gives 640 XP")
Runner.assertEq(repLvl.leveledUp, true, "512 XP levels up from level 1")
Runner.assertTrue((repLvl.newLevel :: number) > 1, "Level increased above 1")
Runner.assertTrue((repLvl.newXp :: number) < LevelConfig.XpForLevel(repLvl.newLevel :: number), "Remaining XP < next level requirement")

-- NotifyPlayer & UnloadPlayer & offline SavePlayer
PlayerDataService.NotifyPlayer(fakePlayer, "Hello!")
Runner.assertEq(#notifyLog, 1, "NotifyPlayer fired Notify remote")
Runner.assertEq(notifyLog[1].msg, "Hello!", "NotifyPlayer message matches")
Runner.assertEq(PlayerDataService.SavePlayer(fakePlayer), false, "Offline SavePlayer returns false without DataStore")

PlayerDataService.UnloadPlayer(fakePlayer)
Runner.assertEq(PlayerDataService.GetData(fakePlayer), nil, "UnloadPlayer clears profile")
local unloadedBuy = ShopService.BuyEgg(fakePlayer, "BasicEgg", 1)
Runner.assertEq(unloadedBuy.ok, false, "ShopService rejects unloaded player")
local unloadedTrain = TrainingService.TrainRep(fakePlayer)
Runner.assertEq(unloadedTrain.ok, false, "TrainingService rejects unloaded player")

-- Mock DataStore persistence, legacy player_ migration, and UpdateAsync userIds
local dsStorage: { [string]: any } = {
	player_202 = {
		Money = 777,
		Level = 3,
		PetInventory = {
			["pet-abc"] = { uid = "pet-abc", petId = "Forest_Frog" },
		},
	},
	User_204 = {
		Money = 4321,
		Level = 7,
	},
	player_204 = {
		Money = 111,
		Level = 2,
	},
	User_203 = {
		Money = 1500,
		LastLogoutTime = 12345,
	},
}
local function cloneValue(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local copy: { [any]: any } = {}
	for k, val in pairs(v) do
		copy[k] = cloneValue(val)
	end
	return copy
end
local lastUserIds: { number }? = nil
local dsWriteCalls = 0
local mockDs = {
	GetAsync = function(_self, k: string)
		return cloneValue(dsStorage[k])
	end,
	UpdateAsync = function(_self, k: string, cb: (any) -> (any, { number }?))
		dsWriteCalls += 1
		local nextVal, userIds = cb(dsStorage[k])
		dsStorage[k] = nextVal
		lastUserIds = userIds
		return nextVal
	end,
	SetAsync = function(_self, k: string, v: any)
		dsWriteCalls += 1
		dsStorage[k] = v
	end,
}
local DsPlayerDataService = loadService("src/ServerScriptService/PlayerDataService.luau", {
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "DataStoreService" then
				return {
					GetDataStore = function() return mockDs end,
				}
			end
			return {}
		end,
		BindToClose = function() end,
	},
})
Runner.assertEq(DsPlayerDataService.IsDataStoreAvailable(), true, "Mock DS PlayerDataService reports DataStore available")
local p202 = { UserId = 202, Name = "SavedUser" }
local d202 = DsPlayerDataService.LoadPlayer(p202)
Runner.assertEq(d202.Money, 777, "Restores saved Money from DataStore")
Runner.assertEq(d202.Level, 3, "Restores saved Level from DataStore")
Runner.assertEq(d202.EggInventory.BasicEgg, 1, "Reconciles missing EggInventory from defaults")
Runner.assertEq(d202.DiscoveredPets.Forest_Frog, true, "Reconcile backfills DiscoveredPets from PetInventory")
d202.Money = 999
Runner.assertEq(DsPlayerDataService.SavePlayer(p202), true, "SavePlayer returns true with DataStore")
Runner.assertEq(dsStorage.User_202.Money, 999, "DataStore persisted updated Money under User_202")
Runner.assertTrue(dsStorage.User_202.LastLogoutTime > 0, "SavePlayer sets LastLogoutTime")
Runner.assertEq(lastUserIds and lastUserIds[1], 202, "UpdateAsync tags {player.UserId}")

-- User_<uid> takes precedence when both User_<uid> and player_<uid> exist
local p204 = { UserId = 204, Name = "DualKeyUser" }
local d204 = DsPlayerDataService.LoadPlayer(p204)
Runner.assertEq(d204.Money, 4321, "User_<uid> takes precedence over player_<uid> for Money")
Runner.assertEq(d204.Level, 7, "User_<uid> takes precedence over player_<uid> for Level")
DsPlayerDataService.DiscardPlayer(p204)

-- DiscardPlayer clears session profile without calling DataStore save or stamping LastLogoutTime
local p203 = { UserId = 203, Name = "AbortedJoinUser" }
local d203 = DsPlayerDataService.LoadPlayer(p203)
Runner.assertEq(d203.Money, 1500, "Loads User_203 Money")
d203.Money = 999
local writesBeforeDiscard = dsWriteCalls
DsPlayerDataService.DiscardPlayer(p203)
Runner.assertEq(dsWriteCalls, writesBeforeDiscard, "DiscardPlayer does not call DataStore save")
Runner.assertEq(DsPlayerDataService.GetData(p203), nil, "DiscardPlayer clears active session profile")
Runner.assertEq(dsStorage.User_203.Money, 1500, "DiscardPlayer preserves existing DataStore Money")
Runner.assertEq(dsStorage.User_203.LastLogoutTime, 12345, "DiscardPlayer does not stamp LastLogoutTime")

-- Nil player guards
PlayerDataService.NotifyPlayer(nil :: any, "Should ignore")
Runner.assertEq(#notifyLog, 1, "NotifyPlayer(nil) does not fire Notify remote")
local nilTrain = TrainingService.TrainRep(nil :: any)
Runner.assertEq(nilTrain.ok, false, "TrainingService.TrainRep(nil) returns ok=false")

-- Failed GetAsync load must still return playable session profile, and SavePlayer/UnloadPlayer must NOT overwrite DataStore
local preservedRecord = { Money = 5000, Level = 9 }
local setAsyncCalls = 0
local failingDsStorage: { [string]: any } = {
	player_303 = preservedRecord,
}
local failingMockDs = {
	GetAsync = function(_self, _k: string)
		error("Transient DataStore read failure")
	end,
	SetAsync = function(_self, k: string, v: any)
		setAsyncCalls += 1
		failingDsStorage[k] = v
	end,
}
local FailingDsPlayerDataService = loadService("src/ServerScriptService/PlayerDataService.luau", {
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "DataStoreService" then
				return {
					GetDataStore = function() return failingMockDs end,
				}
			end
			return {}
		end,
		BindToClose = function() end,
	},
})
local p303 = { UserId = 303, Name = "TransientFailUser" }
local d303 = FailingDsPlayerDataService.LoadPlayer(p303)
Runner.assertEq(d303.Money, 100, "Failed GetAsync still returns playable default Money")
Runner.assertEq(d303.EggInventory.BasicEgg, 1, "Failed GetAsync still returns playable default BasicEgg")
Runner.assertEq(FailingDsPlayerDataService.GetData(p303), d303, "Failed GetAsync still registers session profile")
d303.Money = 250
Runner.assertEq(FailingDsPlayerDataService.SavePlayer(p303), false, "SavePlayer refuses to overwrite DataStore when GetAsync failed")
Runner.assertEq(setAsyncCalls, 0, "SetAsync was never called after failed load")
Runner.assertEq(failingDsStorage.player_303.Money, 5000, "Existing DataStore Money preserved")
FailingDsPlayerDataService.UnloadPlayer(p303)
Runner.assertEq(setAsyncCalls, 0, "UnloadPlayer does not call SetAsync after failed load")
Runner.assertEq(failingDsStorage.player_303.Money, 5000, "Existing DataStore Money still preserved after UnloadPlayer")
Runner.assertEq(FailingDsPlayerDataService.GetData(p303), nil, "UnloadPlayer still clears session profile")

-- UpgradeStand tests
local attrState: { [string]: any } = {}
local trainPlr: any = {
	UserId = 404,
	Name = "Tester",
	SetAttribute = function(_, k: string, v: any)
		attrState[k] = v
	end,
	GetAttribute = function(_, k: string)
		return attrState[k]
	end,
}
local trainData = PlayerDataService.LoadPlayer(trainPlr)
trainData.OwnedBar = 2
local prevMoney = trainData.Money
trainData.Money = 1999
local failUpgrade = ShopService.UpgradeStand(trainPlr)
Runner.assertEq(failUpgrade.ok, false, "UpgradeStand rejects insufficient money for Gold Bar (2000)")
Runner.assertEq(trainData.OwnedBar, 2, "OwnedBar stays 2 on failed UpgradeStand")

trainData.Money = 2000
local okUpgrade = ShopService.UpgradeStand(trainPlr)
Runner.assertEq(okUpgrade.ok, true, "UpgradeStand advances OwnedBar 2 -> 3")
Runner.assertEq(okUpgrade.newBar, 3, "UpgradeStand returns newBar = 3")
Runner.assertEq(okUpgrade.xpPerRep, 4, "UpgradeStand returns Gold Bar xpPerRep = 4")
Runner.assertEq(trainData.OwnedBar, 3, "OwnedBar incremented to 3")
Runner.assertEq(trainData.Money, 0, "Money deducted for Gold Bar")

-- Max stand rejection
local StandsCfg = req(configFolder.StandsConfig)
trainData.OwnedBar = StandsCfg.Count()
trainData.Money = 1e60
local maxUpgrade = ShopService.UpgradeStand(trainPlr)
Runner.assertEq(maxUpgrade.ok, false, "UpgradeStand rejects when already at max stand")
trainData.Money = prevMoney

-- TrainingService.SetTrainingState tests
Runner.assertEq(TrainingService.SetTrainingState(trainPlr, "bad").ok, false, "SetTrainingState rejects non-boolean")
local onRes = TrainingService.SetTrainingState(trainPlr, true)
Runner.assertEq(onRes.ok, true, "SetTrainingState(true) succeeds")
Runner.assertEq(onRes.isTraining, true, "SetTrainingState(true) returns isTraining = true")
Runner.assertEq(attrState.IsTraining, true, "Sets IsTraining attribute true")
local offRes = TrainingService.SetTrainingState(trainPlr, false)
Runner.assertEq(offRes.ok, true, "SetTrainingState(false) succeeds")
Runner.assertEq(offRes.isTraining, false, "SetTrainingState(false) returns isTraining = false")
Runner.assertEq(attrState.IsTraining, false, "Sets IsTraining attribute false")
TrainingService.SetTrainingState(trainPlr, true)
TrainingService.ClearPlayer(trainPlr)
Runner.assertEq(attrState.IsTraining, false, "ClearPlayer resets IsTraining attribute false")

-- TrainingService x2 TapBonus tests
local emittedBonuses: { { player: any, id: number, expiresAt: number } } = {}
local fakeNow = 1000
TrainingService.SetTimeProvider(function()
	return fakeNow
end)
TrainingService.SetBonusEmitter(function(plr, id, expiresAt)
	table.insert(emittedBonuses, { player = plr, id = id, expiresAt = expiresAt })
end)

-- Cannot spawn or claim while not training
TrainingService.SetTrainingState(trainPlr, false)
Runner.assertEq(TrainingService.SpawnTapBonusForPlayer(trainPlr).ok, false, "SpawnTapBonusForPlayer fails when not training")
Runner.assertEq(TrainingService.ClaimTapBonus(trainPlr, 1).ok, false, "ClaimTapBonus fails when not training")

-- Start training, spawn bonus, claim valid bonus
trainData.OwnedBar = 3 -- 4 XP/rep
trainData.Level = 1
trainData.Xp = 0
trainData.EquippedTrail = "StarterTrail"
TrainingService.SetTrainingState(trainPlr, true)
local spawnRes = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(spawnRes.ok, true, "SpawnTapBonusForPlayer succeeds while training")
Runner.assertEq(#emittedBonuses, 1, "Bonus emitter fired once")
Runner.assertEq(emittedBonuses[1].id, spawnRes.id, "Emitted id matches returned id")
Runner.assertNear(emittedBonuses[1].expiresAt, fakeNow + 5, 1e-4, "Bonus expires in Lifetime (5s)")

-- Repeated SetTrainingState(true) while already active preserves pending bonus
local repeatOnRes = TrainingService.SetTrainingState(trainPlr, true)
Runner.assertEq(repeatOnRes.ok, true, "Repeated SetTrainingState(true) succeeds")
Runner.assertEq(repeatOnRes.isTraining, true, "Repeated SetTrainingState(true) returns isTraining = true")
Runner.assertEq(attrState.IsTraining, true, "Repeated SetTrainingState(true) keeps IsTraining true")

-- Wrong bonusId rejected
local wrongIdRes = TrainingService.ClaimTapBonus(trainPlr, (spawnRes.id :: number) + 99)
Runner.assertEq(wrongIdRes.ok, false, "Rejects mismatched bonusId")

-- Valid claim grants ExtraReps (1) * XpPerRep (4) = 4 XP and sets DoubleRepAt
local claimRes = TrainingService.ClaimTapBonus(trainPlr, spawnRes.id)
Runner.assertEq(claimRes.ok, true, "ClaimTapBonus succeeds with valid id even after repeated SetTrainingState(true)")
Runner.assertEq(claimRes.extraReps, 1, "Returns ExtraReps = 1")
Runner.assertEq(claimRes.xpGained, 4, "Grants 4 bonus XP for bar 3")
Runner.assertEq(attrState.DoubleRepAt, fakeNow, "Sets DoubleRepAt attribute to server time")

-- ClaimTapBonus leveling up when XP crosses level threshold
trainData.Level = 1
trainData.Xp = LevelConfig.XpForLevel(1) - 1
local lvlSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(lvlSpawn.ok, true, "Spawns bonus for level-up test")
local lvlClaim = TrainingService.ClaimTapBonus(trainPlr, lvlSpawn.id)
Runner.assertEq(lvlClaim.ok, true, "ClaimTapBonus succeeds on level-up")
Runner.assertEq(lvlClaim.leveledUp, true, "ClaimTapBonus sets leveledUp = true when crossing threshold")
Runner.assertTrue((lvlClaim.newLevel :: number) > 1, "ClaimTapBonus increments newLevel > 1")

-- Duplicate claim rejected
local dupClaim = TrainingService.ClaimTapBonus(trainPlr, spawnRes.id)
Runner.assertEq(dupClaim.ok, false, "Rejects duplicate claim of same bonusId")

-- Expired bonus rejected
fakeNow = 2000
local expSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(expSpawn.ok, true, "Spawns second bonus")
fakeNow = 2006
local expClaim = TrainingService.ClaimTapBonus(trainPlr, expSpawn.id)
Runner.assertEq(expClaim.ok, false, "Rejects expired bonus claim")

-- Stop training resets DoubleRepAt and invalidates active bonus
local stopSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(stopSpawn.ok, true, "Spawns third bonus")
TrainingService.SetTrainingState(trainPlr, false)
Runner.assertEq(attrState.DoubleRepAt, nil, "Stopping training clears DoubleRepAt")
Runner.assertEq(TrainingService.ClaimTapBonus(trainPlr, stopSpawn.id).ok, false, "Stopping training invalidates pending bonus")

-- ClearPlayer invalidates active bonus and resets DoubleRepAt to nil
TrainingService.SetTrainingState(trainPlr, true)
local clearClaimSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(clearClaimSpawn.ok, true, "Spawns bonus before ClearPlayer test")
local clearClaimRes = TrainingService.ClaimTapBonus(trainPlr, clearClaimSpawn.id)
Runner.assertEq(clearClaimRes.ok, true, "Claims bonus to populate DoubleRepAt")
Runner.assertTrue(attrState.DoubleRepAt ~= nil, "DoubleRepAt is non-nil before ClearPlayer")
local clearPendingSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(clearPendingSpawn.ok, true, "Spawns pending bonus before ClearPlayer")
TrainingService.ClearPlayer(trainPlr)
Runner.assertEq(attrState.DoubleRepAt, nil, "ClearPlayer resets DoubleRepAt to nil")
Runner.assertEq(attrState.IsTraining, false, "ClearPlayer resets IsTraining to false")
Runner.assertEq(TrainingService.ClaimTapBonus(trainPlr, clearPendingSpawn.id).ok, false, "ClearPlayer invalidates active bonus")

TrainingService.SetTimeProvider(nil)
TrainingService.SetBonusEmitter(nil)

-- TrainingService applies timed 2x XP boost on both TrainRep and ClaimTapBonus
TrainingService.ClearPlayer(trainPlr)
trainData.OwnedBar = 3 -- 4 XP/rep
trainData.Level = 1
trainData.Xp = 0
trainData.EquippedTrail = "StarterTrail"
trainData.ActiveBoosts = {
	LuckMult = 1,
	LuckExpiresAt = 0,
	MoneyMult = 1,
	MoneyExpiresAt = 0,
	XpMult = 2,
	XpExpiresAt = os.time() + 120,
}
TrainingService.SetTrainingState(trainPlr, true)
local boostRepRes = TrainingService.TrainRep(trainPlr)
Runner.assertEq(boostRepRes.ok, true, "TrainRep with 2x XP boost succeeds")
Runner.assertEq(boostRepRes.xpGained, 8, "TrainRep applies 2x XP boost (4 * 2 = 8)")
local boostBonusSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(boostBonusSpawn.ok, true, "Spawns bonus with 2x XP active")
local boostBonusClaim = TrainingService.ClaimTapBonus(trainPlr, boostBonusSpawn.id)
Runner.assertEq(boostBonusClaim.ok, true, "ClaimTapBonus with 2x XP boost succeeds")
Runner.assertEq(boostBonusClaim.xpGained, 8, "ClaimTapBonus applies 2x XP boost (4 * 2 = 8)")
trainData.ActiveBoosts.XpMult = 1
trainData.ActiveBoosts.XpExpiresAt = 0
TrainingService.ClearPlayer(trainPlr)

PlayerDataService.UnloadPlayer(trainPlr)
Runner.assertEq(ShopService.UpgradeStand(trainPlr).ok, false, "UpgradeStand rejects unloaded player")
Runner.assertEq(TrainingService.SetTrainingState(trainPlr, true).ok, false, "SetTrainingState rejects unloaded player")

-- Offline LoadPlayer marks DataLoadFailed=true so the player is warned in Studio without API access
Runner.assertEq(attrState.DataLoadFailed, true, "Offline LoadPlayer sets DataLoadFailed=true when DataStore is unavailable")

-- SavePlayer retries transient write errors and fences out when another server holds _SessionLock
local retryAttempts = 0
local fencedStorage: { [string]: any } = {
	User_505 = { Money = 100 },
	User_506 = {
		Money = 888,
		_SessionLock = { SessionId = "other-server-guid", LeaseUntil = os.time() + 120 },
	},
}
local retryMockDs = {
	GetAsync = function(_self, k: string)
		return cloneValue(fencedStorage[k])
	end,
	UpdateAsync = function(_self, k: string, cb: (any) -> (any, { number }?))
		retryAttempts += 1
		if k == "User_505" and retryAttempts < 2 then
			error("Transient write throttle")
		end
		local nextVal = cb(fencedStorage[k])
		if nextVal ~= nil then
			fencedStorage[k] = nextVal
		end
		return fencedStorage[k]
	end,
}
local RetryPlayerDataService = loadService("src/ServerScriptService/PlayerDataService.luau", {
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "DataStoreService" then
				return {
					GetDataStore = function() return retryMockDs end,
				}
			end
			return {}
		end,
		BindToClose = function() end,
	},
})
local p505 = { UserId = 505, Name = "RetryUser" }
local d505 = RetryPlayerDataService.LoadPlayer(p505)
d505.Money = 450
Runner.assertEq(RetryPlayerDataService.SavePlayer(p505), true, "SavePlayer retries transient UpdateAsync error and succeeds")
Runner.assertEq(retryAttempts, 2, "SavePlayer retried once after transient error")
Runner.assertEq(fencedStorage.User_505.Money, 450, "Persisted Money after retry")

local p506 = { UserId = 506, Name = "FencedUser" }
local d506 = RetryPlayerDataService.LoadPlayer(p506)
d506.Money = 1
Runner.assertEq(RetryPlayerDataService.SavePlayer(p506), false, "SavePlayer refuses to overwrite when another server holds active _SessionLock")
Runner.assertEq(fencedStorage.User_506.Money, 888, "Newer server Money preserved when fenced out")

-- MonetizationService: idempotent ProcessReceipt, rollback on failed save, and DataLoadFailed safety
local receiptStorage: { [string]: any } = {
	User_701 = { Money = 100 },
}
local failNextSave = false
local receiptMockDs = {
	GetAsync = function(_self, k: string)
		return cloneValue(receiptStorage[k])
	end,
	UpdateAsync = function(_self, k: string, cb: (any) -> (any, { number }?))
		if failNextSave then
			error("Simulated DataStore write failure")
		end
		local nextVal = cb(receiptStorage[k])
		if nextVal ~= nil then
			receiptStorage[k] = nextVal
		end
		return receiptStorage[k]
	end,
}
local p701Attrs: { [string]: any } = {}
local p701: any = {
	UserId = 701,
	Name = "Buyer",
	SetAttribute = function(_, k: string, v: any) p701Attrs[k] = v end,
	GetAttribute = function(_, k: string) return p701Attrs[k] end,
}
local ReceiptPDS = loadService("src/ServerScriptService/PlayerDataService.luau", {
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "DataStoreService" then
				return { GetDataStore = function() return receiptMockDs end }
			end
			return {}
		end,
		BindToClose = function() end,
	},
})
local ReceiptMonetization = loadService("src/ServerScriptService/MonetizationService.luau", {
	Enum = {
		ProductPurchaseDecision = {
			PurchaseGranted = "PurchaseGranted",
			NotProcessedYet = "NotProcessedYet",
		},
	},
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "Players" then
				return {
					GetPlayerByUserId = function(_, uid: number)
						return if uid == 701 then p701 else nil
					end,
				}
			end
			if svc == "MarketplaceService" then
				return {}
			end
			return {}
		end,
	},
})
ReceiptMonetization.Init(ReceiptPDS)
ReceiptMonetization.SetProductLookup(function(pid: number)
	if pid == 9001 then
		return { Key = "LuckyThrow10", Id = 9001, Kind = "LuckyThrow", Tier = "x10", Count = 3 }
	end
	return nil
end)

local d701 = ReceiptPDS.LoadPlayer(p701)
-- Unknown product -> NotProcessedYet
Runner.assertEq(
	ReceiptMonetization.ProcessReceipt({ PlayerId = 701, ProductId = 9999, PurchaseId = "rcpt-bad" }),
	"NotProcessedYet",
	"Unknown product returns NotProcessedYet"
)
-- Save failure -> rolls back grant and returns NotProcessedYet
failNextSave = true
Runner.assertEq(
	ReceiptMonetization.ProcessReceipt({ PlayerId = 701, ProductId = 9001, PurchaseId = "rcpt-1" }),
	"NotProcessedYet",
	"Failed SavePlayer returns NotProcessedYet"
)
Runner.assertEq(d701.LuckyThrows.x10, 0, "Failed save rolls back LuckyThrows grant")
Runner.assertEq(ReceiptPDS.HasProcessedReceipt(p701, "rcpt-1"), false, "Failed save rolls back ProcessedReceipts")

-- Successful save -> grants once, saves, and replay is idempotent
failNextSave = false
Runner.assertEq(
	ReceiptMonetization.ProcessReceipt({ PlayerId = 701, ProductId = 9001, PurchaseId = "rcpt-1" }),
	"PurchaseGranted",
	"Valid receipt saves and returns PurchaseGranted"
)
Runner.assertEq(d701.LuckyThrows.x10, 3, "Grants 3 x10 Lucky Throws")
Runner.assertEq(receiptStorage.User_701.LuckyThrows.x10, 3, "Persists LuckyThrows in DataStore")
Runner.assertEq(
	ReceiptMonetization.ProcessReceipt({ PlayerId = 701, ProductId = 9001, PurchaseId = "rcpt-1" }),
	"PurchaseGranted",
	"Replayed PurchaseId returns PurchaseGranted without double grant"
)
Runner.assertEq(d701.LuckyThrows.x10, 3, "Replayed receipt does not double grant")

print("ALL SERVER CORE TESTS PASSED")
