--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local configNames = {
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "TrailsConfig",
	"PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig",
	"MonetizationConfig", "RewardsConfig", "CodesConfig",
}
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
local remotesFolder: { [string]: any } = {
	Data_Sync = { FireClient = function(_, plr, data) table.insert(syncLog, { plr = plr, data = data }) end },
	Notify = { FireClient = function() end },
}
function remotesFolder:WaitForChild(name: string) return remotesFolder[name] end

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

local cache: { [string]: any } = {}
local function fakeRequire(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local env: { [string]: any } = {
				require = fakeRequire,
				script = { Name = target.Name, Parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder },
				game = {
					GetService = function(_, svc)
						if svc == "ReplicatedStorage" then return repStorage end
						if svc == "HttpService" then
							local n = 0
							return { GenerateGUID = function() n += 1; return "guid-" .. tostring(n) end }
						end
						error("Disabled service: " .. svc)
					end,
				},
			}
			cache[target._path] = Runner.loadLuau(target._path, env)
		end
		return cache[target._path]
	end
	error("Unexpected require: " .. tostring(target))
end

local serverEnv = {
	require = fakeRequire,
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "HttpService" then
				local n = 0
				return { GenerateGUID = function() n += 1; return "guid-" .. tostring(n) end }
			end
			if svc == "DataStoreService" then
				error("API disabled")
			end
			error("Disabled: " .. svc)
		end,
	},
}

local PlayerDataService = Runner.loadLuau("src/ServerScriptService/PlayerDataService.luau", serverEnv)
local SettingsService = Runner.loadLuau("src/ServerScriptService/SettingsService.luau", serverEnv)
local RollService = Runner.loadLuau("src/ServerScriptService/RollService.luau", serverEnv)

local rewardSyncCount = 0
SettingsService.Init(PlayerDataService, function()
	rewardSyncCount += 1
end)
RollService.Init(PlayerDataService)

local fakeHumanoid = { WalkSpeed = 24 }
local fakePlayer: any = {
	UserId = 42,
	Name = "TestPlayer",
	Character = {
		FindFirstChildOfClass = function(_, cls)
			return if cls == "Humanoid" then fakeHumanoid else nil
		end,
	},
	GetAttribute = function() return nil end,
	SetAttribute = function() end,
	IsDescendantOf = function() return true end,
}

PlayerDataService.LoadPlayer(fakePlayer)
local data = PlayerDataService.GetData(fakePlayer)
Runner.assertEq(data.Settings.WalkSpeed, 24, "Default WalkSpeed should be 24")
Runner.assertEq(data.Settings.MusicVolume, 100, "Default MusicVolume should be 100")
Runner.assertEq(data.Settings.SoundsVolume, 100, "Default SoundsVolume should be 100")
Runner.assertEq(data.Settings.Graphics, "High", "Default Graphics should be High")
Runner.assertEq(data.Settings.OtherAnimals, "Show", "Default OtherAnimals should be Show")
Runner.assertEq(data.Settings.YourAnimals, "Show", "Default YourAnimals should be Show")
Runner.assertEq(data.Settings.Cutscenes, "Full", "Default Cutscenes should be Full")

-- WalkSpeed clamping & live humanoid update
local resWsHigh = SettingsService.UpdateSettings(fakePlayer, { WalkSpeed = 99 })
Runner.assertTrue(resWsHigh.ok, "UpdateSettings WalkSpeed should succeed")
Runner.assertEq(data.Settings.WalkSpeed, 30, "WalkSpeed should clamp to 30")
Runner.assertEq(fakeHumanoid.WalkSpeed, 30, "Humanoid WalkSpeed should update live")

local resWsLow = SettingsService.UpdateSettings(fakePlayer, { WalkSpeed = 4 })
Runner.assertTrue(resWsLow.ok, "UpdateSettings low WalkSpeed should succeed")
Runner.assertEq(data.Settings.WalkSpeed, 16, "WalkSpeed should clamp to 16")

-- AutoSell toggling & All Off
local resAuto = SettingsService.UpdateSettings(fakePlayer, {
	AutoSellRarity = { rarity = "Common", enabled = true },
})
Runner.assertTrue(resAuto.ok, "AutoSell toggle should succeed")
Runner.assertEq(data.Settings.AutoSell.Common, true, "Common AutoSell should be true")

local resAllOff = SettingsService.UpdateSettings(fakePlayer, { AutoSellAllOff = true })
Runner.assertTrue(resAllOff.ok, "AutoSellAllOff should succeed")
Runner.assertEq(next(data.Settings.AutoSell), nil, "AutoSell should be empty after ALL OFF")

-- Non-WalkSpeed settings updates & validation
local resAudioGfx = SettingsService.UpdateSettings(fakePlayer, {
	MusicEnabled = false,
	MusicVolume = 150,
	SoundsEnabled = false,
	SoundsVolume = -20,
	Graphics = "Low",
	OtherAnimals = "Hide",
	YourAnimals = "Hide",
	Cutscenes = "Short",
})
Runner.assertTrue(resAudioGfx.ok, "Non-WalkSpeed settings update should succeed")
Runner.assertEq(data.Settings.MusicEnabled, false, "MusicEnabled updated to false")
Runner.assertEq(data.Settings.MusicVolume, 100, "MusicVolume clamped to 100")
Runner.assertEq(data.Settings.SoundsEnabled, false, "SoundsEnabled updated to false")
Runner.assertEq(data.Settings.SoundsVolume, 0, "SoundsVolume clamped to 0")
Runner.assertEq(data.Settings.Graphics, "Low", "Graphics updated to Low")
Runner.assertEq(data.Settings.OtherAnimals, "Hide", "OtherAnimals updated to Hide")
Runner.assertEq(data.Settings.YourAnimals, "Hide", "YourAnimals updated to Hide")
Runner.assertEq(data.Settings.Cutscenes, "Short", "Cutscenes updated to Short")

-- Invalid enum / NaN inputs are ignored without corrupting settings
SettingsService.UpdateSettings(fakePlayer, {
	MusicVolume = 0 / 0,
	SoundsVolume = math.huge,
	Graphics = "Ultra",
	OtherAnimals = "All",
	YourAnimals = "None",
	Cutscenes = "Skip",
})
Runner.assertEq(data.Settings.MusicVolume, 100, "NaN MusicVolume ignored")
Runner.assertEq(data.Settings.SoundsVolume, 0, "Inf SoundsVolume ignored")
Runner.assertEq(data.Settings.Graphics, "Low", "Invalid Graphics ignored")
Runner.assertEq(data.Settings.OtherAnimals, "Hide", "Invalid OtherAnimals ignored")
Runner.assertEq(data.Settings.YourAnimals, "Hide", "Invalid YourAnimals ignored")
Runner.assertEq(data.Settings.Cutscenes, "Short", "Invalid Cutscenes ignored")

-- Code redemption
local moneyBefore = data.Money
local codeOk = SettingsService.RedeemCode(fakePlayer, " release ")
Runner.assertTrue(codeOk.ok, "RELEASE code should redeem")
Runner.assertEq(data.Money, moneyBefore + 500, "RELEASE should grant $500")

local codeDup = SettingsService.RedeemCode(fakePlayer, "RELEASE")
Runner.assertTrue(not codeDup.ok, "Duplicate code redemption must fail")

local codeUnknown = SettingsService.RedeemCode(fakePlayer, "NOT_A_REAL_CODE")
Runner.assertTrue(not codeUnknown.ok, "Unknown code must fail")

local codeTooLong = SettingsService.RedeemCode(fakePlayer, string.rep("A", 33))
Runner.assertTrue(not codeTooLong.ok, "Code > 32 chars must fail")

local CodesConfig = cache["src/ReplicatedStorage/Config/CodesConfig.luau"]
CodesConfig.ByCode["EXPIRED_TEST"] = { Code = "EXPIRED_TEST", Active = false, Cash = 999, Label = "Expired" }
local codeExpired = SettingsService.RedeemCode(fakePlayer, "EXPIRED_TEST")
CodesConfig.ByCode["EXPIRED_TEST"] = nil
Runner.assertTrue(not codeExpired.ok, "Expired/inactive code must fail")

local codeLuck = SettingsService.RedeemCode(fakePlayer, "LUCK")
Runner.assertTrue(codeLuck.ok, "LUCK code should redeem")
Runner.assertTrue((data.ActiveBoosts.LuckMult or 1) >= 2, "LUCK should grant 2x Luck")
Runner.assertTrue(rewardSyncCount >= 1, "Code boost should trigger rewards sync callback")

-- Auto Sell on RollService: keeps NEW pet, auto-sells ALREADY DISCOVERED unmutated pet, keeps MUTATED pet
SettingsService.UpdateSettings(fakePlayer, { AutoSellRarity = { rarity = "Common", enabled = true } })
local start1 = RollService.StartRoll(fakePlayer, 0.9)
Runner.assertTrue(start1.ok, "StartRoll 1 should succeed")
-- Force deterministic Common unmutated pet for test
start1.pet.petId = "Test_Bunny"
start1.pet.rarity = "Common"
start1.pet.mutation = "None"
start1.pet.finalIncome = 10
data.DiscoveredPets["Test_Bunny"] = nil
local fin1 = RollService.FinishRoll(fakePlayer, start1.rollId)
Runner.assertTrue(fin1.ok and not fin1.pet.autoSold, "New undiscovered pet must NOT be auto-sold")
Runner.assertTrue(data.PetInventory[fin1.pet.uid] ~= nil, "New pet should be in PetInventory")

-- Second roll: same pet (now discovered), unmutated -> auto-sold!
local moneyPreSell = data.Money
local start2 = RollService.StartRoll(fakePlayer, 0.9)
start2.pet.petId = "Test_Bunny"
start2.pet.rarity = "Common"
start2.pet.mutation = "None"
start2.pet.finalIncome = 10
local fin2 = RollService.FinishRoll(fakePlayer, start2.rollId)
Runner.assertTrue(fin2.ok and fin2.pet.autoSold == true, "Already-discovered unmutated toggled rarity must auto-sell")
Runner.assertEq(data.PetInventory[fin2.pet.uid], nil, "Auto-sold pet must not enter PetInventory")
Runner.assertEq(data.Money, moneyPreSell + 200, "Auto-sold pet should grant 10 * 20 = $200")

-- Auto Sell with active 2x Money boost -> doubles payout
local Boosts = cache["src/ReplicatedStorage/Shared/Boosts.luau"]
Boosts.ApplyTimedBoost(data, { Kind = "Money", Mult = 2, DurationSeconds = 120 }, os.time())
local moneyPreBoostSell = data.Money
local startBoost = RollService.StartRoll(fakePlayer, 0.9)
startBoost.pet.petId = "Test_Bunny"
startBoost.pet.rarity = "Common"
startBoost.pet.mutation = "None"
startBoost.pet.finalIncome = 10
local finBoost = RollService.FinishRoll(fakePlayer, startBoost.rollId)
Runner.assertTrue(finBoost.ok and finBoost.pet.autoSold == true, "Auto-sell succeeds with active 2x Money boost")
Runner.assertEq(finBoost.pet.autoSellValue, 400, "2x Money boost doubles autoSellValue to $400")
Runner.assertEq(data.Money, moneyPreBoostSell + 400, "2x Money boost grants $400 on auto-sell")

-- Third roll: same pet (discovered), MUTATED -> kept!
local start3 = RollService.StartRoll(fakePlayer, 0.9)
start3.pet.petId = "Test_Bunny"
start3.pet.rarity = "Common"
start3.pet.mutation = "Golden"
start3.pet.finalIncome = 20
local fin3 = RollService.FinishRoll(fakePlayer, start3.rollId)
Runner.assertTrue(fin3.ok and not fin3.pet.autoSold, "Mutated pet must NOT be auto-sold")
Runner.assertTrue(data.PetInventory[fin3.pet.uid] ~= nil, "Mutated pet must stay in PetInventory")

-- PlayerDataService.reconcile legacy migration (missing Settings & NaN/Inf volumes)
local savedRecords: { [string]: any } = {
	User_701 = { Money = 321, Level = 2 },
	User_702 = {
		Money = 50,
		Settings = {
			MusicVolume = 0 / 0,
			SoundsVolume = math.huge,
			WalkSpeed = -math.huge,
			Graphics = "Ultra",
			OtherAnimals = "All",
			YourAnimals = "None",
			Cutscenes = "Skip",
			AutoSell = "bad",
		},
	},
}
local mockDsEnv = {
	require = fakeRequire,
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "HttpService" then return { GenerateGUID = function() return "guid-reconcile" end } end
			if svc == "DataStoreService" then
				return {
					GetDataStore = function()
						return {
							GetAsync = function(_, key: string)
								return savedRecords[key]
							end,
						}
					end,
				}
			end
			error("Disabled: " .. svc)
		end,
	},
}
local ReconcileDataService = Runner.loadLuau("src/ServerScriptService/PlayerDataService.luau", mockDsEnv)
local legacyPlayer: any = { UserId = 701, Name = "Legacy", SetAttribute = function() end }
local legacyData = ReconcileDataService.LoadPlayer(legacyPlayer)
Runner.assertEq(legacyData.Money, 321, "Legacy migration preserves Money")
Runner.assertEq(type(legacyData.Settings), "table", "Legacy migration populates missing Settings")
Runner.assertEq(legacyData.Settings.MusicEnabled, true, "Legacy Settings defaults MusicEnabled")
Runner.assertEq(legacyData.Settings.MusicVolume, 100, "Legacy Settings defaults MusicVolume")
Runner.assertEq(legacyData.Settings.WalkSpeed, 24, "Legacy Settings defaults WalkSpeed")
Runner.assertEq(type(legacyData.Settings.AutoSell), "table", "Legacy Settings defaults AutoSell table")

local nanPlayer: any = { UserId = 702, Name = "NanPlayer", SetAttribute = function() end }
local nanData = ReconcileDataService.LoadPlayer(nanPlayer)
Runner.assertEq(nanData.Settings.MusicVolume, 100, "Reconcile guards NaN MusicVolume back to 100")
Runner.assertEq(nanData.Settings.SoundsVolume, 100, "Reconcile guards Inf SoundsVolume back to 100")
Runner.assertEq(nanData.Settings.WalkSpeed, 24, "Reconcile guards -Inf WalkSpeed back to 24")
Runner.assertEq(nanData.Settings.Graphics, "High", "Reconcile resets invalid Graphics")
Runner.assertEq(nanData.Settings.OtherAnimals, "Show", "Reconcile resets invalid OtherAnimals")
Runner.assertEq(nanData.Settings.YourAnimals, "Show", "Reconcile resets invalid YourAnimals")
Runner.assertEq(nanData.Settings.Cutscenes, "Full", "Reconcile resets invalid Cutscenes")
Runner.assertEq(type(nanData.Settings.AutoSell), "table", "Reconcile resets invalid AutoSell to table")

print("ALL SETTINGS TESTS PASSED")
