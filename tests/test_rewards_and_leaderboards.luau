--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local cache: { [string]: any } = {}
local function loadWithEnv(path: string, env: { [string]: any })
	return Runner.loadLuau(path, env)
end

local configNames = {
	"GameConfig",
	"RarityConfig",
	"AreasConfig",
	"EggsConfig",
	"TrailsConfig",
	"PetsConfig",
	"MutationsConfig",
	"LevelConfig",
	"StandsConfig",
	"FenceConfig",
	"RewardsConfig",
}
local configFolder: { [string]: any } = {}
for _, n in ipairs(configNames) do
	configFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Config/" .. n .. ".luau" }
end
function configFolder:WaitForChild(name: string)
	return configFolder[name]
end

local sharedNames = { "Boosts", "SlopeMath", "RollMeterMath", "PetRoll", "NumberFormat" }
local sharedFolder: { [string]: any } = {}
for _, n in ipairs(sharedNames) do
	sharedFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Shared/" .. n .. ".luau" }
end
function sharedFolder:WaitForChild(name: string)
	return sharedFolder[name]
end

local syncLog: { any } = {}
local notifyLog: { any } = {}
local remotesFolder = {
	Data_Sync = { FireClient = function(_, plr, data) table.insert(syncLog, { plr = plr, data = data }) end },
	Notify = { FireClient = function(_, plr, msg, color) table.insert(notifyLog, { plr = plr, msg = msg, color = color }) end },
}
function remotesFolder:WaitForChild(name: string)
	return (remotesFolder :: any)[name]
end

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
		for k, v in pairs(extraDeps) do
			(env :: any)[k] = v
		end
	end
	return loadWithEnv(path, env)
end

local PlayerDataService = loadService("src/ServerScriptService/PlayerDataService.luau")
local RewardService = loadService("src/ServerScriptService/RewardService.luau")

PlayerDataService.Init({})

local fakeNow = 1000000
RewardService.SetTimeProvider(function()
	return fakeNow
end)
RewardService.Init(PlayerDataService, function(_plr, data)
	local perSec = 0
	for _, uid in pairs(data.PlacedPets or {}) do
		local pet = if data.PetInventory then data.PetInventory[uid] else nil
		if pet then
			perSec += pet.finalIncome or 0
		end
	end
	return perSec
end)

local plr = { UserId = 202, Name = "RewardTester" }
local data = PlayerDataService.LoadPlayer(plr)

-- 1. OnPlayerJoined initializes session join time and Slot 1 is ready
RewardService.OnPlayerJoined(plr, 250, 120)
local state0 = RewardService.GetRewardState(plr)
Runner.assertEq(state0.joinTime, fakeNow, "OnPlayerJoined records joinTime")
Runner.assertEq(state0.readyGifts, 1, "Slot 1 is immediately ready")
Runner.assertEq(state0.gifts[1].ready, true, "Gift slot 1 ready flag is true")
Runner.assertEq(state0.gifts[1].claimed, false, "Gift slot 1 not yet claimed")
Runner.assertEq(state0.gifts[2].ready, false, "Gift slot 2 is locked at join")
Runner.assertEq(state0.dailyReady, true, "Daily reward is ready on first join")
Runner.assertEq(state0.claimableCount, 2, "Initial claimableCount includes Slot 1 and Day 1")
Runner.assertEq(state0.offlineEarned.amount, 250, "Records offlineEarned amount")
Runner.assertEq(state0.offlineEarned.seconds, 120, "Records offlineEarned seconds")

-- 2. ClaimFreeGift(plr, 1) credits scaled cash (>= 1000) and rejects duplicate claim
local moneyBefore = data.Money
local gift1 = RewardService.ClaimFreeGift(plr, 1)
Runner.assertEq(gift1.ok, true, "Slot 1 claim succeeds")
Runner.assertTrue(data.Money >= moneyBefore + 1000, "Slot 1 credits at least $1000")
Runner.assertEq(gift1.state.gifts[1].claimed, true, "Slot 1 marked claimed")
Runner.assertEq(gift1.state.readyGifts, 0, "No other gift slots ready yet")

local dupGift1 = RewardService.ClaimFreeGift(plr, 1)
Runner.assertEq(dupGift1.ok, false, "Rejects duplicate claim on Slot 1")

-- Invalid slot checks
Runner.assertEq(RewardService.ClaimFreeGift(plr, 0).ok, false, "Rejects slot 0")
Runner.assertEq(RewardService.ClaimFreeGift(plr, 9).ok, false, "Rejects slot 9")
Runner.assertEq(RewardService.ClaimFreeGift(plr, 1.5).ok, false, "Rejects fractional slot")
Runner.assertEq(RewardService.ClaimFreeGift(plr, "1").ok, false, "Rejects string slot")

-- 3. ClaimFreeGift(plr, 2) rejects before 120s elapsed, succeeds at now + 120
fakeNow = 1000119
local earlyGift2 = RewardService.ClaimFreeGift(plr, 2)
Runner.assertEq(earlyGift2.ok, false, "Rejects Slot 2 before 120s elapsed")

fakeNow = 1000120
local gift2 = RewardService.ClaimFreeGift(plr, 2)
Runner.assertEq(gift2.ok, true, "Slot 2 succeeds at join + 120s")
Runner.assertEq(data.ActiveBoosts.LuckMult, 2, "Slot 2 sets LuckMult = 2")
Runner.assertEq(data.ActiveBoosts.LuckExpiresAt, 1000000 + 120 + 180, "Slot 2 sets LuckExpiresAt = now + 180")

-- 4. ClaimFreeGift(plr, 7) grants LuckyThrows.x10 += 1
fakeNow = 1000000 + 1140
local gift7 = RewardService.ClaimFreeGift(plr, 7)
Runner.assertEq(gift7.ok, true, "Slot 7 succeeds at join + 1140s")
Runner.assertEq(data.LuckyThrows.x10, 1, "Slot 7 grants 1 x10 Lucky Throw")

-- Verify scaled cash reward when income > 0
data.PetInventory["p1"] = { uid = "p1", petId = "Chicken", finalIncome = 100 }
data.PlacedPets["1"] = "p1"
local stateScaled = RewardService.GetRewardState(plr)
Runner.assertEq(stateScaled.gifts[3].cashAmount, 12000, "Slot 3 cash scales with 100/s * 120s = 12000")
local moneyBeforeGift3 = data.Money
local gift3 = RewardService.ClaimFreeGift(plr, 3)
Runner.assertEq(gift3.ok, true, "Slot 3 succeeds at join + 1140s")
Runner.assertEq(data.Money, moneyBeforeGift3 + 12000, "Slot 3 credits scaled cash")

-- Reset income to 0 for deterministic daily checks
data.PlacedPets = {}

-- 5. Daily Reward progression, cooldown, grace reset, and Day 7 wrap
local dailyTime = 2000000
fakeNow = dailyTime
local d1 = RewardService.ClaimDailyReward(plr)
Runner.assertEq(d1.ok, true, "Day 1 claim succeeds")
Runner.assertEq(d1.day, 1, "First claim is Day 1")
Runner.assertEq(data.DailyReward.StreakDay, 1, "StreakDay set to 1")

-- Rejects second claim before 86400s
fakeNow = dailyTime + 86399
local dEarly = RewardService.ClaimDailyReward(plr)
Runner.assertEq(dEarly.ok, false, "Rejects daily claim before 86400s")

-- Advances to Day 2 after 86400s
fakeNow = dailyTime + 86400
local d2 = RewardService.ClaimDailyReward(plr)
Runner.assertEq(d2.ok, true, "Day 2 claim succeeds at +86400s")
Runner.assertEq(d2.day, 2, "Advances to Day 2")
Runner.assertEq(data.DailyReward.StreakDay, 2, "StreakDay set to 2")
Runner.assertEq(data.ActiveBoosts.LuckMult, 2, "Day 2 applies 2x Luck boost")
Runner.assertEq(data.ActiveBoosts.LuckExpiresAt, fakeNow + 300, "Day 2 sets LuckExpiresAt = now + 300")

-- Resets to Day 1 if > 172800s pass
fakeNow = fakeNow + 172801
local dReset = RewardService.ClaimDailyReward(plr)
Runner.assertEq(dReset.ok, true, "Claim after grace expiry succeeds")
Runner.assertEq(dReset.day, 1, "Streak resets to Day 1 when > 172800s pass")
Runner.assertEq(data.DailyReward.StreakDay, 1, "StreakDay resets to 1")

-- Advance days 2..7 and check Day 7 Mega rewards + wrap back to Day 1
for expectedDay = 2, 7 do
	fakeNow += 86400
	local res = RewardService.ClaimDailyReward(plr)
	Runner.assertEq(res.ok, true, ("Day %d claim succeeds"):format(expectedDay))
	Runner.assertEq(res.day, expectedDay, ("Claims Day %d in sequence"):format(expectedDay))
	if expectedDay == 7 then
		Runner.assertEq(data.ActiveBoosts.LuckMult, 5, "Day 7 grants LuckMult = 5")
		Runner.assertEq(data.ActiveBoosts.LuckExpiresAt, fakeNow + 900, "Day 7 Luck lasts 900s")
		Runner.assertEq(data.ActiveBoosts.MoneyMult, 2, "Day 7 grants MoneyMult = 2")
		Runner.assertEq(data.ActiveBoosts.MoneyExpiresAt, fakeNow + 900, "Day 7 Money lasts 900s")
		-- Day 6 gave x50 = 2, Day 7 gives x50 += 3 => total 5
		Runner.assertEq(data.LuckyThrows.x50, 5, "Day 7 grants LuckyThrows.x50 += 3 (total 5 after Day 6)")
	end
end

-- Wrap back to Day 1 on next eligible claim after Day 7
fakeNow += 86400
local dWrap = RewardService.ClaimDailyReward(plr)
Runner.assertEq(dWrap.ok, true, "Claim after Day 7 succeeds")
Runner.assertEq(dWrap.day, 1, "Day 7 wraps back to Day 1")
Runner.assertEq(data.DailyReward.StreakDay, 1, "StreakDay wraps to 1")

-- ClearPlayer cleans up session state and re-join resets gifts
RewardService.ClearPlayer(plr)
fakeNow += 100
RewardService.OnPlayerJoined(plr)
local rejoinState = RewardService.GetRewardState(plr)
Runner.assertEq(rejoinState.gifts[1].claimed, false, "ClearPlayer + OnPlayerJoined resets session claimed gifts")
Runner.assertEq(rejoinState.readyGifts, 1, "Slot 1 is ready again on new session")

-- Boost stacking: same-multiplier extension & stronger-multiplier preservation
local syncCountBefore = #syncLog
fakeNow = 5000000
RewardService.OnPlayerJoined(plr)
data.ActiveBoosts = { LuckMult = 1, LuckExpiresAt = 0, MoneyMult = 1, MoneyExpiresAt = 0, XpMult = 1, XpExpiresAt = 0 }
fakeNow = 5000000 + 1740
local gift4 = RewardService.ClaimFreeGift(plr, 4) -- 2x Money for 300s
Runner.assertEq(gift4.ok, true, "Slot 4 claim succeeds")
Runner.assertEq(data.ActiveBoosts.MoneyMult, 2, "Slot 4 sets MoneyMult = 2")
Runner.assertEq(data.ActiveBoosts.MoneyExpiresAt, fakeNow + 300, "Slot 4 MoneyExpiresAt = now + 300")
local x10Before = data.LuckyThrows.x10
local gift8 = RewardService.ClaimFreeGift(plr, 8) -- 2x Money for 600s + 2 x10 Lucky Throws
Runner.assertEq(gift8.ok, true, "Slot 8 claim succeeds")
Runner.assertEq(data.ActiveBoosts.MoneyExpiresAt, fakeNow + 900, "Slot 8 extends active 2x Money by 600s")
Runner.assertEq(data.LuckyThrows.x10, x10Before + 2, "Slot 8 adds 2 x10 Lucky Throws")

-- Stronger boost preserved and extended proportionally when weaker boost applied
data.ActiveBoosts.LuckMult = 5
data.ActiveBoosts.LuckExpiresAt = fakeNow + 100
local gift2Stack = RewardService.ClaimFreeGift(plr, 2) -- 2x Luck for 180s -> bonus = floor(180 * 2 / 5) = 72s
Runner.assertEq(gift2Stack.ok, true, "Slot 2 claim succeeds while 5x Luck active")
Runner.assertEq(data.ActiveBoosts.LuckMult, 5, "Stronger 5x Luck multiplier is preserved")
Runner.assertEq(data.ActiveBoosts.LuckExpiresAt, fakeNow + 172, "Stronger 5x Luck extended proportionally (+72s)")
Runner.assertTrue(#syncLog > syncCountBefore, "Reward claims trigger PlayerDataService.SyncPlayer")

-- Default income fallback when Init is called without incomeFn
RewardService.Init(PlayerDataService)
data.PlacedPets["1"] = "p1" -- PetInventory["p1"].finalIncome = 100
local fallbackState = RewardService.GetRewardState(plr)
Runner.assertEq(fallbackState.gifts[3].cashAmount, 12000, "Fallback income calculation sums PlacedPets finalIncome")

RewardService.SetTimeProvider(nil)
PlayerDataService.UnloadPlayer(plr)

print("ALL REWARD TESTS PASSED")
