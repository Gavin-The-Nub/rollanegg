--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Runner = require("./luau_test_runner")
Runner.installShims()

local CLIENT_DIR = "src/StarterPlayer/StarterPlayerScripts/Client"
local CLIENT_FILES = {
	"ClientState.luau",
	"UIStyle.luau",
	"HUDController.luau",
	"TrainingController.luau",
	"RollController.luau",
	"PlotController.luau",
	"ShopController.luau",
	"SellController.luau",
	"RewardsController.luau",
	"ClientMain.client.luau",
}

-- 1. Verify all 7 client scripts exist, compile cleanly with @lune/luau, and use zero external rbxassetid://
for _, fileName in ipairs(CLIENT_FILES) do
	local path = CLIENT_DIR .. "/" .. fileName
	Runner.assertTrue(fs.isFile(path), "Missing client file: " .. path)
	local src = fs.readFile(path)
	local okCompile, errOrBytecode = pcall(luau.compile, src)
	Runner.assertTrue(okCompile, ("Luau compile failed for %s: %s"):format(path, tostring(errOrBytecode)))
	Runner.assertTrue(string.find(src, "rbxassetid://", 1, true) == nil, "Must not use external rbxassetid:// in " .. path)
end

-- 2. Unit-test ClientState.Update / OnChanged / SelectedEggId auto-selection logic
local ClientState = Runner.loadLuau(CLIENT_DIR .. "/ClientState.luau", {
	task = task,
})

Runner.assertEq(ClientState.SelectedEggId, "BasicEgg", "Default SelectedEggId should be BasicEgg")
Runner.assertEq(ClientState.Data.Money, 0, "Default Money should be 0")
Runner.assertEq(ClientState.Data.Level, 1, "Default Level should be 1")

local receivedData: { any } = {}
ClientState.OnChanged(function(data: any)
	table.insert(receivedData, data)
end)

-- Case A: EquippedTrail & OwnedTrails update cleanly
ClientState.Update({
	Money = 250,
	Level = 2,
	Xp = 10,
	OwnedBar = 1,
	FenceLevel = 0,
	OwnedTrails = { StarterTrail = true, ForestTrail = true },
	EquippedTrail = "ForestTrail",
	ThrowPower = 0,
	EggInventory = { BasicEgg = 2, SpottedEgg = 1 },
	PetInventory = {},
	PlacedPets = {},
	PendingPlotCash = 0,
})
task.wait()
Runner.assertEq(ClientState.Data.Money, 250, "ClientState.Data updated")
Runner.assertEq(ClientState.Data.EquippedTrail, "ForestTrail", "EquippedTrail updated")
Runner.assertEq(#receivedData, 1, "OnChanged listener fired on Update")
Runner.assertEq(receivedData[1].Money, 250, "Listener received updated data")

-- Case B: Update with ThrowPower slider setting
ClientState.Update({
	Money = 500,
	Level = 3,
	Xp = 5,
	OwnedBar = 2,
	FenceLevel = 1,
	OwnedTrails = { StarterTrail = true },
	EquippedTrail = "StarterTrail",
	ThrowPower = 45,
	PetInventory = {},
	PlacedPets = {},
	PendingPlotCash = 25,
})
task.wait()
Runner.assertEq(ClientState.Data.ThrowPower, 45, "ThrowPower updated on ClientState")
Runner.assertEq(#receivedData, 2, "OnChanged listener fired on second Update")

-- Case C: Partial update handled safely
ClientState.Update({
	Money = 500,
	Level = 3,
	Xp = 5,
})
task.wait()
Runner.assertEq(ClientState.Data.Money, 500, "Partial update retains Money")
Runner.assertEq(#receivedData, 3, "OnChanged listener fired on third Update")

-- Case D: Missing EggInventory field -> handled safely
ClientState.Update({
	Money = 600,
	Level = 3,
})
task.wait()
Runner.assertEq(ClientState.Data.Money, 600, "Handles update without EggInventory field")
Runner.assertEq(#receivedData, 4, "OnChanged listener fired on fourth Update")

-- 3. Test ClientState.SelectEgg
ClientState.SelectEgg("SpottedEgg")
task.wait()
Runner.assertEq(ClientState.SelectedEggId, "SpottedEgg", "SelectEgg updates SelectedEggId")
Runner.assertEq(#receivedData, 5, "SelectEgg fires OnChanged listeners")

-- 4. Test ClientState.OnNotify and ClientState.Notify
local notifications: { { msg: string, color: any } } = {}
ClientState.OnNotify(function(msg: string, color: any)
	table.insert(notifications, { msg = msg, color = color })
end)
local errColor = Color3.fromRGB(255, 95, 95)
ClientState.Notify("Not enough cash!", errColor)
task.wait()
Runner.assertEq(#notifications, 1, "OnNotify listener receives notification")
Runner.assertEq(notifications[1].msg, "Not enough cash!", "Notification message matches")
Runner.assertEq(notifications[1].color, errColor, "Notification color matches")

-- 5. Test ClientState HUD visibility and DiscoveredPets tracking
local hudStates: { boolean } = {}
ClientState.OnHudVisibilityChanged(function(vis: boolean)
	table.insert(hudStates, vis)
end)
ClientState.SetHudVisible(false)
ClientState.SetHudVisible(true)
task.wait()
Runner.assertEq(#hudStates, 2, "OnHudVisibilityChanged fired twice")
Runner.assertEq(hudStates[1], false, "SetHudVisible(false) recorded")
Runner.assertEq(hudStates[2], true, "SetHudVisible(true) recorded")

local hotbarStates: { boolean } = {}
ClientState.OnHotbarVisibilityChanged(function(vis: boolean)
	table.insert(hotbarStates, vis)
end)
ClientState.SetHotbarVisible(false)
ClientState.SetHotbarVisible(true)
task.wait()
Runner.assertEq(#hotbarStates, 2, "OnHotbarVisibilityChanged fired twice")
Runner.assertEq(hotbarStates[1], false, "SetHotbarVisible(false) recorded")
Runner.assertEq(hotbarStates[2], true, "SetHotbarVisible(true) recorded")
Runner.assertEq(ClientState.HotbarVisible, true, "HotbarVisible restored to true")

ClientState.Update({
	Money = 700,
	Level = 3,
	PetInventory = {
		u1 = { uid = "u1", petId = "Forest_Snail" },
	},
	DiscoveredPets = {
		Summit_Chick = true,
	},
})
Runner.assertTrue(ClientState.DiscoveredPets["Forest_Snail"] == true, "DiscoveredPets tracks seen petId")
Runner.assertTrue(ClientState.DiscoveredPets["Summit_Chick"] == true, "DiscoveredPets merges newData.DiscoveredPets")

-- 5b. Test ClientState.UpdateRewards / OnRewardsChanged / GetServerNow
local receivedRewards: { any } = {}
ClientState.OnRewardsChanged(function(state: any)
	table.insert(receivedRewards, state)
end)
local localBeforeUpdate = os.time()
ClientState.UpdateRewards({
	serverNow = localBeforeUpdate + 3600,
	claimableCount = 2,
	dailyReady = true,
})
task.wait()
Runner.assertEq(#receivedRewards, 1, "OnRewardsChanged listener fired on UpdateRewards")
Runner.assertEq(ClientState.RewardState.claimableCount, 2, "ClientState.RewardState updated")
Runner.assertEq(receivedRewards[1].dailyReady, true, "OnRewardsChanged listener received reward state")
Runner.assertTrue(math.abs(ClientState.ServerOffset - 3600) <= 2, "UpdateRewards tracks server clock offset")
Runner.assertTrue(math.abs(ClientState.GetServerNow() - (os.time() + 3600)) <= 2, "GetServerNow applies server clock offset")

-- 6. Static checks for on-plot training, owner-only plot visibility, and streamlined trail-only shop
local trainingSrc = fs.readFile(CLIENT_DIR .. "/TrainingController.luau")
Runner.assertTrue(string.find(trainingSrc, "Plots", 1, true) ~= nil, "TrainingController must reference Plots")
Runner.assertTrue(string.find(trainingSrc, "Train_SetState", 1, true) ~= nil, "TrainingController must reference Train_SetState")
Runner.assertTrue(string.find(trainingSrc, "TrainingStations", 1, true) == nil, "TrainingController must not reference TrainingStations")
Runner.assertTrue(string.find(trainingSrc, "TrainPrompt", 1, true) == nil, "TrainingController must not reference TrainPrompt")
Runner.assertTrue(string.find(trainingSrc, "Training_Bonus", 1, true) ~= nil, "TrainingController must reference Training_Bonus")
Runner.assertTrue(string.find(trainingSrc, "Training_TapBonus", 1, true) ~= nil, "TrainingController must reference Training_TapBonus")
Runner.assertTrue(string.find(trainingSrc, "SetHotbarVisible", 1, true) ~= nil, "TrainingController must reference SetHotbarVisible")
Runner.assertTrue(string.find(trainingSrc, "TrainingSpot", 1, true) ~= nil, "TrainingController must reference TrainingSpot proximity")

local shopSrc = fs.readFile(CLIENT_DIR .. "/ShopController.luau")
Runner.assertTrue(string.find(shopSrc, "Training Bars", 1, true) == nil, "ShopController must not reference Training Bars")
Runner.assertTrue(string.find(shopSrc, "Plot Slots", 1, true) == nil, "ShopController must not reference Plot Slots")

local plotSrc = fs.readFile(CLIENT_DIR .. "/PlotController.luau")
Runner.assertTrue(string.find(plotSrc, "Plot_UpgradeStand", 1, true) ~= nil, "PlotController must reference Plot_UpgradeStand")
Runner.assertTrue(string.find(plotSrc, "LocalTransparencyModifier", 1, true) ~= nil, "PlotController must reference LocalTransparencyModifier")
Runner.assertTrue(string.find(plotSrc, "TrainPrompt", 1, true) == nil, "PlotController must not reference TrainPrompt")

local hudSrc = fs.readFile(CLIENT_DIR .. "/HUDController.luau")
Runner.assertTrue(string.find(hudSrc, "StandsConfig", 1, true) == nil, "HUDController must not reference StandsConfig")
Runner.assertTrue(string.find(hudSrc, "TrailSwatch", 1, true) == nil, "HUDController must not render trail slot in hotbar")
Runner.assertTrue(string.find(hudSrc, "GetServerNow", 1, true) ~= nil, "HUDController must use ClientState.GetServerNow()")

local sellSrc = fs.readFile(CLIENT_DIR .. "/SellController.luau")
Runner.assertTrue(string.find(sellSrc, "Boosts", 1, true) ~= nil, "SellController must reference Boosts")
Runner.assertTrue(string.find(sellSrc, "GetServerNow", 1, true) ~= nil, "SellController must use ClientState.GetServerNow()")

local rewardsSrc = fs.readFile(CLIENT_DIR .. "/RewardsController.luau")
Runner.assertTrue(string.find(rewardsSrc, "RollAnEggClaimTopbar", 1, true) ~= nil, "RewardsController must target RollAnEggClaimTopbar")
Runner.assertTrue(string.find(rewardsSrc, "IgnoreGuiInset", 1, true) ~= nil, "RewardsController must configure IgnoreGuiInset")
Runner.assertTrue(string.find(rewardsSrc, "sawWelcomeNotify", 1, true) ~= nil, "RewardsController must track sawWelcomeNotify")
Runner.assertTrue(string.find(rewardsSrc, "sawDataWarnNotify", 1, true) ~= nil, "RewardsController must track sawDataWarnNotify")
Runner.assertTrue(string.find(rewardsSrc, "BounceDisabled", 1, true) ~= nil, "RewardsController must guard hover bounce with BounceDisabled")

local rollSrc = fs.readFile(CLIENT_DIR .. "/RollController.luau")
Runner.assertTrue(string.find(rollSrc, "ThrowAnimMath", 1, true) ~= nil, "RollController must reference ThrowAnimMath")
Runner.assertTrue(string.find(rollSrc, "RollStrip", 1, true) ~= nil, "RollController must reference RollStrip")
Runner.assertTrue(string.find(rollSrc, "TAP TO THROW!", 1, true) ~= nil, "RollController must display TAP TO THROW!")
Runner.assertTrue(string.find(rollSrc, "SliderPill", 1, true) ~= nil, "RollController must build vertical SliderPill")

print("ALL CLIENT COMPILE & STATE TESTS PASSED")
