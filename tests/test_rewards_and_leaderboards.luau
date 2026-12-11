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
	"MonetizationConfig",
	"CodesConfig",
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
Runner.assertTrue(string.find(gift7.summary, "1 Lucky Throw (x10)", 1, true) ~= nil, "Slot 7 singular Lucky Throw summary")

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
Runner.assertTrue(string.find(gift8.summary, "2 Lucky Throws (x10)", 1, true) ~= nil, "Slot 8 plural Lucky Throws summary")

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

-- ============================================================================
-- LeaderboardService Tests
-- ============================================================================

local function makeMockNode(name: string, initialProps: { [string]: any }?)
	local node: { [string]: any } = {
		Name = name,
		_children = {},
	}
	if initialProps then
		for k, v in pairs(initialProps) do
			node[k] = v
		end
	end
	function node:FindFirstChild(childName: string)
		return node._children[childName]
	end
	function node:AddChild(child: any)
		node._children[child.Name] = child
		child.Parent = node
		return child
	end
	return node
end

local function makeMockWorkspace()
	local ws = makeMockNode("Workspace")
	local lbFolder = ws:AddChild(makeMockNode("Leaderboards"))
	local boardNames = { "Leaderboard_TopMoney", "Leaderboard_LuckiestRoll", "Leaderboard_MostEggs" }
	for _, modelName in ipairs(boardNames) do
		local model = lbFolder:AddChild(makeMockNode(modelName))
		local screen = model:AddChild(makeMockNode("BoardScreen"))
		local gui = screen:AddChild(makeMockNode("BoardGui"))
		gui:AddChild(makeMockNode("StatusLabel", { Text = "", Visible = true }))
		local rows = gui:AddChild(makeMockNode("RowsContainer"))
		for r = 1, 10 do
			local row = rows:AddChild(makeMockNode("Row_" .. tostring(r), { Visible = false }))
			row:AddChild(makeMockNode("RankLabel", { Text = "" }))
			row:AddChild(makeMockNode("AvatarImage", { Image = "" }))
			row:AddChild(makeMockNode("PlayerName", { Text = "" }))
			row:AddChild(makeMockNode("ValueLabel", { Text = "" }))
		end
	end
	return ws
end

local function makeMockOrderedStore()
	local entries: { [string]: number } = {}
	local writeCount = 0
	return {
		_entries = entries,
		GetWriteCount = function()
			return writeCount
		end,
		SetAsync = function(_, key: string, value: number)
			writeCount += 1
			entries[key] = value
		end,
		GetSortedAsync = function(_, ascending: boolean, pageSize: number)
			local list = {}
			for k, v in pairs(entries) do
				table.insert(list, { key = k, value = v })
			end
			table.sort(list, function(a, b)
				if ascending then
					return a.value < b.value
				end
				return a.value > b.value
			end)
			local page = {}
			for i = 1, math.min(pageSize, #list) do
				table.insert(page, list[i])
			end
			return {
				GetCurrentPage = function()
					return page
				end,
			}
		end,
	}
end

local mockStores: { [string]: any } = {
	LB_TopMoney_v1 = makeMockOrderedStore(),
	LB_LuckiestRoll_v1 = makeMockOrderedStore(),
	LB_MostEggs_v1 = makeMockOrderedStore(),
}

local mockWorkspace = makeMockWorkspace()
local nameLookupCalls = 0
local failNameLookupFor: { [number]: boolean } = {}
local mockPlayers = {
	GetNameFromUserIdAsync = function(_, uid: number)
		nameLookupCalls += 1
		if failNameLookupFor[uid] then
			error("User not found")
		end
		return "Winner_" .. tostring(uid)
	end,
}

local LeaderboardService = loadService("src/ServerScriptService/LeaderboardService.luau", {
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "Workspace" then return mockWorkspace end
			if svc == "Players" then return mockPlayers end
			if svc == "DataStoreService" then
				return {
					GetOrderedDataStore = function(_, storeName: string)
						return mockStores[storeName]
					end,
				}
			end
			if svc == "HttpService" then return { GenerateGUID = function() return "uid-1" end } end
			return {}
		end,
		BindToClose = function() end,
	},
})

LeaderboardService.Init(PlayerDataService)

-- FormatValue checks
Runner.assertEq(LeaderboardService.FormatValue("TopMoney", 1500), "$1.5K", "FormatValue TopMoney formats with $")
Runner.assertEq(LeaderboardService.FormatValue("LuckiestRoll", 5000), "1 in 5K", "FormatValue LuckiestRoll formats with '1 in '")
Runner.assertEq(LeaderboardService.FormatValue("MostEggs", 42), "42", "FormatValue MostEggs formats integer count")

-- Ignores UserId <= 0
local guestPlr = { UserId = -1, Name = "Guest" }
local guestData = PlayerDataService.LoadPlayer(guestPlr)
guestData.Money = 9999
guestData.BestLuckOneIn = 777
guestData.TotalEggsRolled = 10
LeaderboardService.UpdatePlayerScores(guestPlr, true)
Runner.assertEq(mockStores.LB_TopMoney_v1.GetWriteCount(), 0, "Ignores UserId <= 0 on TopMoney")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1.GetWriteCount(), 0, "Ignores UserId <= 0 on LuckiestRoll")
Runner.assertEq(mockStores.LB_MostEggs_v1.GetWriteCount(), 0, "Ignores UserId <= 0 on MostEggs")
PlayerDataService.UnloadPlayer(guestPlr)

-- Writes integer scores for valid player and skips 0 BestLuckOneIn
local lbPlr = { UserId = 303, Name = "Winner_303" }
local lbData = PlayerDataService.LoadPlayer(lbPlr)
lbData.Money = 1234.9
lbData.BestLuckOneIn = 0
lbData.TotalEggsRolled = 42.7
LeaderboardService.UpdatePlayerScores(lbPlr, true)
Runner.assertEq(mockStores.LB_TopMoney_v1._entries["303"], 1234, "UpdatePlayerScores writes floored integer Money")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1._entries["303"], nil, "UpdatePlayerScores skips BestLuckOneIn == 0")
Runner.assertEq(mockStores.LB_MostEggs_v1._entries["303"], 42, "UpdatePlayerScores writes floored integer TotalEggsRolled")

-- Debounce blocks immediate non-forced update, force=true bypasses debounce
lbData.Money = 2500
lbData.BestLuckOneIn = 5000
LeaderboardService.UpdatePlayerScores(lbPlr, false)
Runner.assertEq(mockStores.LB_TopMoney_v1._entries["303"], 1234, "5s debounce prevents immediate non-forced write")

LeaderboardService.UpdatePlayerScores(lbPlr, true)
Runner.assertEq(mockStores.LB_TopMoney_v1._entries["303"], 2500, "force=true bypasses debounce for TopMoney")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1._entries["303"], 5000, "force=true writes BestLuckOneIn")

-- RefreshBoards populates Row_1 with formatted $, 1 in ..., integer count, and hides StatusLabel
LeaderboardService.RefreshBoards()

local lbFolder = mockWorkspace:FindFirstChild("Leaderboards")
local moneyGui = lbFolder:FindFirstChild("Leaderboard_TopMoney"):FindFirstChild("BoardScreen"):FindFirstChild("BoardGui")
local moneyStatus = moneyGui:FindFirstChild("StatusLabel")
local moneyRow1 = moneyGui:FindFirstChild("RowsContainer"):FindFirstChild("Row_1")
local moneyRow2 = moneyGui:FindFirstChild("RowsContainer"):FindFirstChild("Row_2")
Runner.assertEq(moneyStatus.Visible, false, "TopMoney StatusLabel hidden when OrderedDataStore succeeds")
Runner.assertEq(moneyRow1.Visible, true, "TopMoney Row_1 visible")
Runner.assertEq(moneyRow2.Visible, false, "TopMoney Row_2 hidden when only 1 entry")
Runner.assertEq(moneyRow1:FindFirstChild("RankLabel").Text, "#1", "TopMoney Row_1 RankLabel")
Runner.assertEq(moneyRow1:FindFirstChild("PlayerName").Text, "Winner_303", "TopMoney Row_1 PlayerName")
Runner.assertEq(moneyRow1:FindFirstChild("ValueLabel").Text, "$2.5K", "TopMoney Row_1 ValueLabel formatted with $")
Runner.assertEq(moneyRow1:FindFirstChild("AvatarImage").Image, "rbxthumb://type=AvatarHeadShot&id=303&w=100&h=100", "TopMoney Row_1 AvatarImage")

local luckGui = lbFolder:FindFirstChild("Leaderboard_LuckiestRoll"):FindFirstChild("BoardScreen"):FindFirstChild("BoardGui")
local luckRow1 = luckGui:FindFirstChild("RowsContainer"):FindFirstChild("Row_1")
Runner.assertEq(luckGui:FindFirstChild("StatusLabel").Visible, false, "LuckiestRoll StatusLabel hidden")
Runner.assertEq(luckRow1:FindFirstChild("ValueLabel").Text, "1 in 5K", "LuckiestRoll Row_1 formatted as '1 in ...'")

local eggsGui = lbFolder:FindFirstChild("Leaderboard_MostEggs"):FindFirstChild("BoardScreen"):FindFirstChild("BoardGui")
local eggsRow1 = eggsGui:FindFirstChild("RowsContainer"):FindFirstChild("Row_1")
Runner.assertEq(eggsGui:FindFirstChild("StatusLabel").Visible, false, "MostEggs StatusLabel hidden")
Runner.assertEq(eggsRow1:FindFirstChild("ValueLabel").Text, "42", "MostEggs Row_1 formatted as integer count")

-- Name cache avoids redundant GetNameFromUserIdAsync calls
local callsAfterFirstRefresh = nameLookupCalls
Runner.assertEq(callsAfterFirstRefresh, 1, "GetNameFromUserIdAsync called once across 3 boards due to name cache")
LeaderboardService.RefreshBoards()
Runner.assertEq(nameLookupCalls, callsAfterFirstRefresh, "Second RefreshBoards uses cached name")

-- Name lookup failure falls back cleanly to "Player <uid>"
failNameLookupFor[404] = true
mockStores.LB_TopMoney_v1._entries["404"] = 999999
LeaderboardService.RefreshBoards()
Runner.assertEq(moneyRow1:FindFirstChild("PlayerName").Text, "Player 404", "Name lookup error falls back to 'Player <uid>'")

-- Per-board dirty tracking: unchanged scores do not call SetAsync; single-board change only writes that board
local mWrites0 = mockStores.LB_TopMoney_v1.GetWriteCount()
local lWrites0 = mockStores.LB_LuckiestRoll_v1.GetWriteCount()
local eWrites0 = mockStores.LB_MostEggs_v1.GetWriteCount()
LeaderboardService.UpdatePlayerScores(lbPlr, true)
Runner.assertEq(mockStores.LB_TopMoney_v1.GetWriteCount(), mWrites0, "Unchanged TopMoney does not call SetAsync")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1.GetWriteCount(), lWrites0, "Unchanged LuckiestRoll does not call SetAsync")
Runner.assertEq(mockStores.LB_MostEggs_v1.GetWriteCount(), eWrites0, "Unchanged MostEggs does not call SetAsync")

lbData.Money = 2600
LeaderboardService.UpdatePlayerScores(lbPlr, true)
Runner.assertEq(mockStores.LB_TopMoney_v1.GetWriteCount(), mWrites0 + 1, "Dirty TopMoney writes once")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1.GetWriteCount(), lWrites0, "Unchanged LuckiestRoll still skipped")
Runner.assertEq(mockStores.LB_MostEggs_v1.GetWriteCount(), eWrites0, "Unchanged MostEggs still skipped")

-- ClearPlayer resets debounce & cached scores so subsequent update writes again
LeaderboardService.ClearPlayer(lbPlr)
LeaderboardService.UpdatePlayerScores(lbPlr, false)
Runner.assertEq(mockStores.LB_TopMoney_v1.GetWriteCount(), mWrites0 + 2, "After ClearPlayer, TopMoney writes again without force")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1.GetWriteCount(), lWrites0 + 1, "After ClearPlayer, LuckiestRoll writes again without force")
Runner.assertEq(mockStores.LB_MostEggs_v1.GetWriteCount(), eWrites0 + 1, "After ClearPlayer, MostEggs writes again without force")

PlayerDataService.UnloadPlayer(lbPlr)

-- DataLoadFailed attribute blocks leaderboard writes even with populated data
local failedPlr = {
	UserId = 304,
	Name = "Failed_304",
	GetAttribute = function(_, k: string)
		return if k == "DataLoadFailed" then true else nil
	end,
}
local failedData = PlayerDataService.LoadPlayer(failedPlr)
failedData.Money = 999999
failedData.BestLuckOneIn = 50000
failedData.TotalEggsRolled = 99
LeaderboardService.UpdatePlayerScores(failedPlr, true)
Runner.assertEq(mockStores.LB_TopMoney_v1._entries["304"], nil, "DataLoadFailed blocks TopMoney write")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1._entries["304"], nil, "DataLoadFailed blocks LuckiestRoll write")
Runner.assertEq(mockStores.LB_MostEggs_v1._entries["304"], nil, "DataLoadFailed blocks MostEggs write")
PlayerDataService.UnloadPlayer(failedPlr)

-- Clamps scores to [0, 2^53 - 1]
local clampPlr = { UserId = 305, Name = "Clamp_305" }
local clampData = PlayerDataService.LoadPlayer(clampPlr)
clampData.Money = 1e20
clampData.BestLuckOneIn = -50
clampData.TotalEggsRolled = 9007199254740995
LeaderboardService.UpdatePlayerScores(clampPlr, true)
Runner.assertEq(mockStores.LB_TopMoney_v1._entries["305"], 9007199254740991, "Clamps TopMoney to 2^53 - 1")
Runner.assertEq(mockStores.LB_LuckiestRoll_v1._entries["305"], nil, "Negative BestLuckOneIn clamps to 0 and is skipped")
Runner.assertEq(mockStores.LB_MostEggs_v1._entries["305"], 9007199254740991, "Clamps TotalEggsRolled to 2^53 - 1")
PlayerDataService.UnloadPlayer(clampPlr)

-- Unavailable OrderedDataStore shows StatusLabel message without throwing
local offlineWorkspace = makeMockWorkspace()
local OfflineLeaderboardService = loadService("src/ServerScriptService/LeaderboardService.luau", {
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "Workspace" then return offlineWorkspace end
			if svc == "Players" then return mockPlayers end
			if svc == "DataStoreService" then error("API disabled") end
			return {}
		end,
		BindToClose = function() end,
	},
})
OfflineLeaderboardService.Init(PlayerDataService)
OfflineLeaderboardService.UpdatePlayerScores(lbPlr, true)
OfflineLeaderboardService.RefreshBoards()

local offlineMoneyGui = offlineWorkspace:FindFirstChild("Leaderboards"):FindFirstChild("Leaderboard_TopMoney"):FindFirstChild("BoardScreen"):FindFirstChild("BoardGui")
local offlineStatus = offlineMoneyGui:FindFirstChild("StatusLabel")
Runner.assertEq(offlineStatus.Visible, true, "Offline StatusLabel is visible")
Runner.assertEq(offlineStatus.Text, "Publish place to enable Global Leaderboards", "Offline StatusLabel shows publish prompt")
Runner.assertEq(offlineMoneyGui:FindFirstChild("RowsContainer"):FindFirstChild("Row_1").Visible, false, "Offline Row_1 stays hidden")

-- ============================================================================
-- ServerMain Integration Tests (Rewards remotes, Offline earnings, DataLoadFailed, Roll hook)
-- ============================================================================
local realTask = require("@lune/task")
local srvThreads: { thread } = {}
local srvTask = {
	spawn = function(fn: any, ...: any)
		local t = realTask.spawn(fn, ...)
		table.insert(srvThreads, t)
		return t
	end,
	defer = realTask.defer,
	delay = realTask.delay,
	wait = realTask.wait,
	cancel = realTask.cancel,
}

local srvRemotesLog: { rewardsSync: { any }, notify: { any }, dataSync: { any } } = {
	rewardsSync = {},
	notify = {},
	dataSync = {},
}
local srvRemotes: { [string]: any } = {
	Data_Sync = { FireClient = function(_, p, d) table.insert(srvRemotesLog.dataSync, { player = p, data = d }) end },
	Notify = { FireClient = function(_, p, m, c) table.insert(srvRemotesLog.notify, { player = p, msg = m, color = c }) end },
	Rewards_Sync = { FireClient = function(_, p, s) table.insert(srvRemotesLog.rewardsSync, { player = p, state = s }) end },
}
function srvRemotes:WaitForChild(name: string)
	if not srvRemotes[name] then
		local r: { [string]: any } = { Name = name, OnServerInvoke = nil, FireClient = function() end }
		r.OnServerEvent = { Connect = function() return { Disconnect = function() end } end }
		srvRemotes[name] = r
	end
	return srvRemotes[name]
end

local srvRepStorage = {
	Config = configFolder,
	Shared = sharedFolder,
	Remotes = srvRemotes,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		if name == "Shared" then return sharedFolder end
		if name == "Remotes" then return srvRemotes end
		return nil
	end,
	FindFirstChild = function(self, name: string)
		return (self :: any)[name]
	end,
}

local srvPlayerAdded: { (any) -> () } = {}
local srvPlayerRemoving: { (any) -> () } = {}
local srvPlayersList: { any } = {}
local srvPlayers = {
	PlayerAdded = { Connect = function(_, cb) table.insert(srvPlayerAdded, cb) end },
	PlayerRemoving = { Connect = function(_, cb) table.insert(srvPlayerRemoving, cb) end },
	GetPlayers = function() return srvPlayersList end,
	GetNameFromUserIdAsync = function(_, uid: number) return "User_" .. tostring(uid) end,
}

local srvOrderedStores: { [string]: any } = {
	LB_TopMoney_v1 = makeMockOrderedStore(),
	LB_LuckiestRoll_v1 = makeMockOrderedStore(),
	LB_MostEggs_v1 = makeMockOrderedStore(),
}
local srvProfileDataStore = {
	GetAsync = function(_, key: string)
		if key == "User_801" then
			return {
				Money = 100,
				LastLogoutTime = os.time() - 3600,
				PetInventory = { p1 = { uid = "p1", petId = "Chicken", finalIncome = 10 } },
				PlacedPets = { ["1"] = "p1" },
				BestLuckOneIn = 50,
				TotalEggsRolled = 3,
			}
		elseif key == "User_802" then
			error("Simulated DataStore outage")
		end
		return nil
	end,
	UpdateAsync = function(_, _key: string, fn: (any) -> any)
		return fn(nil)
	end,
}
local srvWorkspace = makeMockWorkspace()
local srvGame: any
srvGame = {
	GetService = function(_, svc: string)
		if svc == "ReplicatedStorage" then return srvRepStorage end
		if svc == "Players" then return srvPlayers end
		if svc == "Workspace" then return srvWorkspace end
		if svc == "HttpService" then return { GenerateGUID = function() return "guid-srv" end } end
		if svc == "DataStoreService" then
			return {
				GetDataStore = function() return srvProfileDataStore end,
				GetOrderedDataStore = function(_, name: string) return srvOrderedStores[name] end,
			}
		end
		return {}
	end,
	BindToClose = function() end,
}

local srvFolder: { [string]: any } = {}
for _, name in ipairs({ "PlayerDataService", "ShopService", "TrainingService", "RollService", "PlotService", "RewardService", "LeaderboardService", "MonetizationService", "SettingsService" }) do
	srvFolder[name] = { Name = name, _path = "src/ServerScriptService/" .. name .. ".luau" }
end
function srvFolder:WaitForChild(name: string)
	return srvFolder[name]
end

local srvCache: { [string]: any } = {}
local function srvReq(target: any)
	if typeof(target) == "table" and target._path then
		if string.find(target._path, "ServerScriptService") then
			if not srvCache[target._path] then
				srvCache[target._path] = Runner.loadLuau(target._path, {
					script = { Name = target.Name, Parent = srvFolder },
					require = srvReq,
					game = srvGame,
					task = srvTask,
				})
			end
			return srvCache[target._path]
		end
		return req(target)
	end
	error("Bad srvReq: " .. tostring(target))
end

Runner.loadLuau("src/ServerScriptService/ServerMain.server.luau", {
	script = { Name = "ServerMain", Parent = srvFolder },
	require = srvReq,
	game = srvGame,
	task = srvTask,
})

local function makeSrvPlayer(uid: number, name: string)
	local p: any = {
		UserId = uid,
		Name = name,
		_attrs = {},
		CharacterAdded = { Connect = function() end },
	}
	function p:IsDescendantOf(target: any)
		return target == srvGame
	end
	function p:SetAttribute(k: string, v: any)
		p._attrs[k] = v
	end
	function p:GetAttribute(k: string)
		return p._attrs[k]
	end
	return p
end

local okSrvTest, srvTestErr = pcall(function()
	-- Join player with offline earnings (10/s * 3600s = $36,000)
	local p801 = makeSrvPlayer(801, "OfflineEarner")
	table.insert(srvPlayersList, p801)
	for _, cb in ipairs(srvPlayerAdded) do cb(p801) end

	Runner.assertTrue(#srvRemotesLog.rewardsSync >= 1, "onPlayerAdded fires Rewards_Sync")
	local initRewardState = srvRemotesLog.rewardsSync[#srvRemotesLog.rewardsSync].state
	Runner.assertEq(initRewardState.offlineEarned.amount, 36000, "Offline earnings applied before AssignPlot and passed to RewardService")
	local foundWelcome = false
	for _, n in ipairs(srvRemotesLog.notify) do
		if n.player == p801 and string.find(n.msg, "Welcome back!") then
			foundWelcome = true
		end
	end
	Runner.assertTrue(foundWelcome, "Welcome back offline earnings toast sent via Notify")
	Runner.assertEq(srvOrderedStores.LB_TopMoney_v1._entries["801"], 36100, "Join pushes initial leaderboard score")

	-- Rewards_GetState, Rewards_ClaimGift, Rewards_ClaimDaily RFs
	local getStateRes = srvRemotes.Rewards_GetState.OnServerInvoke(p801)
	Runner.assertEq(getStateRes.readyGifts, 1, "Rewards_GetState returns live reward state")

	local syncBeforeClaim = #srvRemotesLog.rewardsSync
	local claimGiftRes = srvRemotes.Rewards_ClaimGift.OnServerInvoke(p801, 1)
	Runner.assertEq(claimGiftRes.ok, true, "Rewards_ClaimGift claims slot 1")
	Runner.assertEq(#srvRemotesLog.rewardsSync, syncBeforeClaim + 1, "Rewards_ClaimGift fires Rewards_Sync")

	local claimDailyRes = srvRemotes.Rewards_ClaimDaily.OnServerInvoke(p801)
	Runner.assertEq(claimDailyRes.ok, true, "Rewards_ClaimDaily claims day 1")
	Runner.assertEq(#srvRemotesLog.rewardsSync, syncBeforeClaim + 2, "Rewards_ClaimDaily fires Rewards_Sync")

	-- Roll_Start + Roll_Finish: normal roll (isNewBestLuck == false) fires Rewards_Sync and skips leaderboard writes;
	-- PB roll (isNewBestLuck == true) forces immediate push only for dirty boards;
	-- PlayerRemoving forces UpdatePlayerScores(p801, true) -> writes TotalEggsRolled = 6
	local p801Data = srvCache["src/ServerScriptService/PlayerDataService.luau"].GetData(p801)
	p801Data.BestLuckOneIn = 1e9
	local srvMoneyWritesBefore = srvOrderedStores.LB_TopMoney_v1.GetWriteCount()
	local srvLuckWritesBefore = srvOrderedStores.LB_LuckiestRoll_v1.GetWriteCount()
	local srvEggsWritesBefore = srvOrderedStores.LB_MostEggs_v1.GetWriteCount()

	local syncBeforeRoll = #srvRemotesLog.rewardsSync
	local rollStart = srvRemotes.Roll_Start.OnServerInvoke(p801, 0.5)
	Runner.assertEq(rollStart.ok, true, "Roll_Start succeeds")
	local rollFinish = srvRemotes.Roll_Finish.OnServerInvoke(p801, rollStart.rollId)
	Runner.assertEq(rollFinish.ok, true, "Roll_Finish succeeds")
	realTask.wait(0.05)
	Runner.assertEq(#srvRemotesLog.rewardsSync, syncBeforeRoll + 1, "Roll finished fires Rewards_Sync")
	Runner.assertEq(srvOrderedStores.LB_TopMoney_v1.GetWriteCount(), srvMoneyWritesBefore, "Normal roll does not write TopMoney")
	Runner.assertEq(srvOrderedStores.LB_LuckiestRoll_v1.GetWriteCount(), srvLuckWritesBefore, "Normal roll does not write LuckiestRoll")
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1.GetWriteCount(), srvEggsWritesBefore, "Normal roll does not write MostEggs")
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1._entries["801"], 3, "MostEggs store remains at 3 after normal roll")

	-- Now force a new PB (BestLuckOneIn = 0) -> pushes LuckiestRoll + MostEggs + dirty TopMoney (changed from ClaimGift/Daily),
	-- then a second PB roll with unchanged Money skips TopMoney!
	realTask.wait(0.25)
	p801Data.BestLuckOneIn = 0
	local moneyBeforePB = srvOrderedStores.LB_TopMoney_v1.GetWriteCount()
	local luckBeforePB = srvOrderedStores.LB_LuckiestRoll_v1.GetWriteCount()
	local eggsBeforePB = srvOrderedStores.LB_MostEggs_v1.GetWriteCount()
	local pbStart = srvRemotes.Roll_Start.OnServerInvoke(p801, 0.5)
	Runner.assertEq(pbStart.ok, true, "PB Roll_Start succeeds")
	local pbFinish = srvRemotes.Roll_Finish.OnServerInvoke(p801, pbStart.rollId)
	Runner.assertEq(pbFinish.ok, true, "PB Roll_Finish succeeds")
	realTask.wait(0.25)
	Runner.assertEq(srvOrderedStores.LB_LuckiestRoll_v1.GetWriteCount(), luckBeforePB + 1, "New PB roll pushes LuckiestRoll immediately")
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1.GetWriteCount(), eggsBeforePB + 1, "New PB roll also pushes dirty MostEggs")
	Runner.assertEq(srvOrderedStores.LB_TopMoney_v1.GetWriteCount(), moneyBeforePB + 1, "New PB roll pushes dirty TopMoney once")

	p801Data.BestLuckOneIn = 0
	local moneyBeforePB2 = srvOrderedStores.LB_TopMoney_v1.GetWriteCount()
	local luckBeforePB2 = srvOrderedStores.LB_LuckiestRoll_v1.GetWriteCount()
	local eggsBeforePB2 = srvOrderedStores.LB_MostEggs_v1.GetWriteCount()
	local pbStart2 = srvRemotes.Roll_Start.OnServerInvoke(p801, 0.5)
	Runner.assertEq(pbStart2.ok, true, "Second PB Roll_Start succeeds")
	local pbFinish2 = srvRemotes.Roll_Finish.OnServerInvoke(p801, pbStart2.rollId)
	Runner.assertEq(pbFinish2.ok, true, "Second PB Roll_Finish succeeds")
	realTask.wait(0.25)
	local expectedLuckAfterPB2 = if (pbFinish2.pet.oneIn or 1) ~= (pbFinish.pet.oneIn or 1)
		then luckBeforePB2 + 1
		else luckBeforePB2
	Runner.assertEq(srvOrderedStores.LB_LuckiestRoll_v1.GetWriteCount(), expectedLuckAfterPB2, "Second PB roll writes LuckiestRoll iff score changed")
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1.GetWriteCount(), eggsBeforePB2 + 1, "Second PB roll pushes dirty MostEggs")
	Runner.assertEq(srvOrderedStores.LB_TopMoney_v1.GetWriteCount(), moneyBeforePB2, "Second PB roll skips unchanged TopMoney")

	-- One more normal roll so TotalEggsRolled = 7 is pending until PlayerRemoving
	p801Data.BestLuckOneIn = 1e9
	local thirdStart = srvRemotes.Roll_Start.OnServerInvoke(p801, 0.5)
	Runner.assertEq(thirdStart.ok, true, "Third Roll_Start succeeds")
	Runner.assertEq(srvRemotes.Roll_Finish.OnServerInvoke(p801, thirdStart.rollId).ok, true, "Third Roll_Finish succeeds")
	realTask.wait(0.05)
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1._entries["801"], 6, "Normal roll leaves MostEggs at 6 until PlayerRemoving")

	-- DataLoadFailed player gets warning Notify toast and never overwrites global leaderboards
	local p802 = makeSrvPlayer(802, "FailedLoader")
	table.insert(srvPlayersList, p802)
	for _, cb in ipairs(srvPlayerAdded) do cb(p802) end
	local foundLoadWarn = false
	for _, n in ipairs(srvRemotesLog.notify) do
		if n.player == p802 and string.find(n.msg, "Could not load saved data") then
			foundLoadWarn = true
		end
	end
	Runner.assertTrue(foundLoadWarn, "DataLoadFailed player receives warning toast")
	Runner.assertEq(srvOrderedStores.LB_TopMoney_v1._entries["802"], nil, "DataLoadFailed player does not write TopMoney on join")
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1._entries["802"], nil, "DataLoadFailed player does not write MostEggs on join")

	for _, cb in ipairs(srvPlayerRemoving) do cb(p801) end
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1._entries["801"], 7, "PlayerRemoving forces leaderboard write of TotalEggsRolled = 7")
	for _, cb in ipairs(srvPlayerRemoving) do cb(p802) end
	Runner.assertEq(srvOrderedStores.LB_TopMoney_v1._entries["802"], nil, "DataLoadFailed player does not write TopMoney on PlayerRemoving")
	Runner.assertEq(srvOrderedStores.LB_MostEggs_v1._entries["802"], nil, "DataLoadFailed player does not write MostEggs on PlayerRemoving")
end)

for _, t in ipairs(srvThreads) do
	pcall(realTask.cancel, t)
end
if not okSrvTest then
	error(srvTestErr)
end

-- Snapshot safety: yielding SetAsync still writes all 3 scores even if UnloadPlayer runs immediately
local yieldStores: { [string]: any } = {
	LB_TopMoney_v1 = makeMockOrderedStore(),
	LB_LuckiestRoll_v1 = makeMockOrderedStore(),
	LB_MostEggs_v1 = makeMockOrderedStore(),
}
for _, st in pairs(yieldStores) do
	local origSetAsync = st.SetAsync
	st.SetAsync = function(self, k: string, v: number)
		realTask.wait(0.01)
		return origSetAsync(self, k, v)
	end
end
local YieldLeaderboardService = loadService("src/ServerScriptService/LeaderboardService.luau", {
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "Workspace" then return mockWorkspace end
			if svc == "Players" then return mockPlayers end
			if svc == "DataStoreService" then
				return {
					GetOrderedDataStore = function(_, storeName: string)
						return yieldStores[storeName]
					end,
				}
			end
			return {}
		end,
		BindToClose = function() end,
	},
})
YieldLeaderboardService.Init(PlayerDataService)
local yieldPlr = { UserId = 306, Name = "Yield_306" }
local yieldData = PlayerDataService.LoadPlayer(yieldPlr)
yieldData.Money = 4200
yieldData.BestLuckOneIn = 250
yieldData.TotalEggsRolled = 17
realTask.spawn(YieldLeaderboardService.UpdatePlayerScores, yieldPlr, true)
PlayerDataService.UnloadPlayer(yieldPlr)
realTask.wait(0.08)
Runner.assertEq(yieldStores.LB_TopMoney_v1._entries["306"], 4200, "Yielding SetAsync still writes snapshotted TopMoney after UnloadPlayer")
Runner.assertEq(yieldStores.LB_LuckiestRoll_v1._entries["306"], 250, "Yielding SetAsync still writes snapshotted LuckiestRoll after UnloadPlayer")
Runner.assertEq(yieldStores.LB_MostEggs_v1._entries["306"], 17, "Yielding SetAsync still writes snapshotted MostEggs after UnloadPlayer")

print("ALL LEADERBOARD TESTS PASSED")
