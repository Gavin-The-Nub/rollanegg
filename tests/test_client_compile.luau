--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Runner = require("./luau_test_runner")
Runner.installShims()

local CLIENT_DIR = "src/StarterPlayer/StarterPlayerScripts/Client"
local CLIENT_FILES = {
	"ClientState.luau",
	"ClientAudio.luau",
	"UIStyle.luau",
	"HUDController.luau",
	"TrainingController.luau",
	"RollController.luau",
	"PlotController.luau",
	"ShopController.luau",
	"SellController.luau",
	"RewardsController.luau",
	"SettingsController.luau",
	"ClientMain.client.luau",
}

-- 1. Verify all 12 client scripts exist, compile cleanly with @lune/luau, and use zero external rbxassetid://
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

local settingsSrc = fs.readFile(CLIENT_DIR .. "/SettingsController.luau")
Runner.assertTrue(string.find(settingsSrc, "Settings_Update", 1, true) ~= nil, "SettingsController must reference Settings_Update")
Runner.assertTrue(string.find(settingsSrc, "Settings_RedeemCode", 1, true) ~= nil, "SettingsController must reference Settings_RedeemCode")
Runner.assertTrue(string.find(settingsSrc, "ApplyMusicVolume", 1, true) ~= nil, "SettingsController must call ClientAudio.ApplyMusicVolume")
Runner.assertTrue(string.find(settingsSrc, "GlobalShadows", 1, true) ~= nil, "SettingsController must update Lighting.GlobalShadows")
Runner.assertTrue(string.find(settingsSrc, "LocalTransparencyModifier", 1, true) ~= nil, "SettingsController must toggle plot animal LocalTransparencyModifier")
Runner.assertTrue(string.find(settingsSrc, "RarityConfig", 1, true) ~= nil, "SettingsController must render Auto Sell from RarityConfig")
Runner.assertTrue(string.find(settingsSrc, "ALL OFF", 1, true) ~= nil, "SettingsController must provide ALL OFF Auto Sell button")

-- 7. Unit-test ClientAudio.GetMusicVolume / GetSoundsMultiplier / ApplyMusicVolume with mocked ClientState & SoundsConfig
local mockSoundsConfig = Runner.loadLuau("src/ReplicatedStorage/Config/SoundsConfig.luau")
local mockClientState = {
	Data = {
		Settings = {
			MusicEnabled = true,
			MusicVolume = 100,
			SoundsEnabled = true,
			SoundsVolume = 100,
			Cutscenes = "Full",
		},
	},
}
local mockBgmSound = {
	Volume = 0,
	IsA = function(_, cls: string)
		return cls == "Sound"
	end,
}
local mockMusicFolder = {
	FindFirstChild = function(_, name: string)
		if name == "Music" then
			return mockBgmSound
		end
		return nil
	end,
}
local mockConfigFolder = {
	WaitForChild = function(_, name: string)
		if name == "SoundsConfig" then
			return { _mod = mockSoundsConfig }
		end
		return nil
	end,
}
local mockRepStorage = {
	WaitForChild = function(_, name: string)
		if name == "Config" then
			return mockConfigFolder
		end
		return nil
	end,
	FindFirstChild = function(_, name: string)
		if name == "Music" then
			return mockMusicFolder
		end
		return nil
	end,
}
local mockClientFolder = {
	WaitForChild = function(_, name: string)
		if name == "ClientState" then
			return { _mod = mockClientState }
		end
		return nil
	end,
}
local mockSoundService = {}
local createdSounds: { any } = {}
local ClientAudio = Runner.loadLuau(CLIENT_DIR .. "/ClientAudio.luau", {
	game = {
		GetService = function(_, svc: string)
			if svc == "ReplicatedStorage" then
				return mockRepStorage
			elseif svc == "SoundService" then
				return mockSoundService
			end
			return {}
		end,
	},
	Instance = {
		new = function(cls: string)
			assert(cls == "Sound", "Expected Sound instance")
			local s = {
				Name = "",
				SoundId = "",
				Volume = 0,
				PlaybackSpeed = 1,
				Parent = nil :: any,
				Played = false,
				Ended = {
					Once = function(_, _fn) end,
				},
				Play = function(self: any)
					self.Played = true
				end,
				Destroy = function(self: any)
					self.Parent = nil
				end,
			}
			table.insert(createdSounds, s)
			return s
		end,
	},
	task = {
		delay = function(_sec: number, _fn: () -> ()) end,
	},
	script = { Parent = mockClientFolder },
	require = function(target: any)
		if typeof(target) == "table" and target._mod ~= nil then
			return target._mod
		end
		error("Unexpected require: " .. tostring(target))
	end,
})

Runner.assertNear(ClientAudio.GetMusicVolume(), 0.22, 1e-4, "Default music volume at 100% is 0.22")
Runner.assertNear(ClientAudio.GetSoundsMultiplier(), 1.0, 1e-4, "Default sounds multiplier at 100% is 1.0")

mockClientState.Data.Settings.MusicVolume = 50
mockClientState.Data.Settings.SoundsVolume = 40
Runner.assertNear(ClientAudio.GetMusicVolume(), 0.11, 1e-4, "Music volume at 50% is 0.11")
Runner.assertNear(ClientAudio.GetSoundsMultiplier(), 0.4, 1e-4, "Sounds multiplier at 40% is 0.4")

mockClientState.Data.Settings.MusicEnabled = false
mockClientState.Data.Settings.SoundsEnabled = false
Runner.assertEq(ClientAudio.GetMusicVolume(), 0, "Music volume is 0 when MusicEnabled is false")
Runner.assertEq(ClientAudio.GetSoundsMultiplier(), 0, "Sounds multiplier is 0 when SoundsEnabled is false")

mockClientState.Data.Settings.MusicEnabled = true
mockClientState.Data.Settings.MusicVolume = 200
mockClientState.Data.Settings.SoundsEnabled = true
mockClientState.Data.Settings.SoundsVolume = -10
Runner.assertNear(ClientAudio.GetMusicVolume(), 0.22, 1e-4, "Music volume clamps to 100%")
Runner.assertEq(ClientAudio.GetSoundsMultiplier(), 0, "Sounds multiplier clamps to 0%")

mockClientState.Data.Settings = nil :: any
Runner.assertNear(ClientAudio.GetMusicVolume(), 0.22, 1e-4, "Fallback music volume when Settings missing")
Runner.assertEq(ClientAudio.GetSoundsMultiplier(), 1, "Fallback sounds multiplier when Settings missing")

mockClientState.Data.Settings = {
	MusicEnabled = true,
	MusicVolume = 50,
	SoundsEnabled = true,
	SoundsVolume = 100,
	Cutscenes = "Full",
}
ClientAudio.ApplyMusicVolume()
Runner.assertNear(mockBgmSound.Volume, 0.11, 1e-4, "ApplyMusicVolume sets Music.Music.Volume")

mockClientState.Data.Settings.SoundsVolume = 50
ClientAudio.PlaySound("LevelUp", 0.8, 1.2)
Runner.assertEq(#createdSounds, 1, "PlaySound creates Sound when enabled")
Runner.assertNear(createdSounds[1].Volume, 0.4, 1e-4, "PlaySound scales volume by SoundsMultiplier")
Runner.assertNear(createdSounds[1].PlaybackSpeed, 1.2, 1e-4, "PlaySound applies pitchOverride")
Runner.assertEq(createdSounds[1].Played, true, "PlaySound calls Play()")

mockClientState.Data.Settings.SoundsEnabled = false
ClientAudio.PlaySound("LevelUp")
Runner.assertEq(#createdSounds, 1, "PlaySound skips when SoundsEnabled is false")

mockClientState.Data.Settings.SoundsEnabled = true
mockClientState.Data.Settings.SoundsVolume = 50
ClientAudio.PlaySound("CameraWhoosh")
Runner.assertEq(#createdSounds, 2, "PlaySound creates Sound for table Pitch range entry")
Runner.assertNear(createdSounds[2].Volume, 0.3, 1e-4, "PlaySound scales CameraWhoosh volume by SoundsMultiplier")
Runner.assertTrue(
	createdSounds[2].PlaybackSpeed >= 0.95 and createdSounds[2].PlaybackSpeed <= 1.05,
	"PlaySound picks Pitch inside CameraWhoosh range [0.95, 1.05]"
)
Runner.assertEq(createdSounds[2].Played, true, "PlaySound plays CameraWhoosh")

ClientAudio.PlaySound("UnknownSoundName")
Runner.assertEq(#createdSounds, 2, "PlaySound ignores unknown sound name")

print("ALL CLIENT COMPILE & STATE TESTS PASSED")
