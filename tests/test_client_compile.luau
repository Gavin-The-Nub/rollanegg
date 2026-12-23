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
	"IndexController.luau",
	"HUDController.luau",
	"TrainingController.luau",
	"RollVFX.luau",
	"BossRigAnimator.luau",
	"BossFightSFX.luau",
	"BossFightVFX.luau",
	"BossKnockbackVFX.luau",
	"GuardianClashUI.luau",
	"BattleArenaStage.luau",
	"GuardianFightDirector.luau",
	"GuardianPatrolController.luau",
	"AreaBanner.luau",
	"LuckMeter.luau",
	"MiniMovieDirector.luau",
	"RollLaunchCutscene.luau",
	"MiniMovies/AbyssalDiveScene.luau",
	"MiniMovies/VolcanicTitanScene.luau",
	"MiniMovies/CosmicEclipseScene.luau",
	"MiniMovies/ShadowAmbushScene.luau",
	"MiniMovieDirector.luau",
	"HatchRevealDirector.luau",
	"SurfCourseController.luau",
	"RollController.luau",
	"PlotController.luau",
	"PlotWanderController.luau",
	"ShopController.luau",
	"SellController.luau",
	"RewardsController.luau",
	"SettingsController.luau",
	"SurfBuddyController.luau",
	"SafeZoneBuddyController.luau",
	"AuraRigAnimator.luau",
	"BossDevTester.luau",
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

-- Case A: EquippedAura & OwnedAuras update cleanly
ClientState.Update({
	Money = 250,
	Level = 2,
	Xp = 10,
	OwnedBar = 1,
	FenceLevel = 0,
	OwnedAuras = { StarterAura = true, ForestAura = true },
	EquippedAura = "ForestAura",
	OwnedTrails = {},
	EquippedTrail = "",
	ThrowPower = 0,
	EggInventory = { BasicEgg = 2, SpottedEgg = 1 },
	PetInventory = {},
	PlacedPets = {},
	PendingPlotCash = 0,
})
task.wait()
Runner.assertEq(ClientState.Data.Money, 250, "ClientState.Data updated")
Runner.assertEq(ClientState.Data.EquippedAura, "ForestAura", "EquippedAura updated")
Runner.assertEq(#receivedData, 1, "OnChanged listener fired on Update")
Runner.assertEq(receivedData[1].Money, 250, "Listener received updated data")

-- Case B: Update with ThrowPower slider setting
ClientState.Update({
	Money = 500,
	Level = 3,
	Xp = 5,
	OwnedBar = 2,
	FenceLevel = 1,
	OwnedAuras = { StarterAura = true },
	EquippedAura = "StarterAura",
	OwnedTrails = {},
	EquippedTrail = "",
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
Runner.assertTrue(string.find(plotSrc, '"My Animals"', 1, true) ~= nil, "PlotController must title modal My Animals")
Runner.assertTrue(string.find(plotSrc, "ON YOUR PLOT", 1, true) ~= nil, "PlotController must include ON YOUR PLOT section")
Runner.assertTrue(string.find(plotSrc, "BACKPACK", 1, true) ~= nil, "PlotController must include BACKPACK section")
Runner.assertTrue(string.find(plotSrc, "EQUIP BEST", 1, true) ~= nil, "PlotController must include EQUIP BEST footer button")
Runner.assertTrue(string.find(plotSrc, "HeldAnimalVisual", 1, true) ~= nil, "PlotController must render HeldAnimalVisual")
Runner.assertTrue(string.find(plotSrc, "PetPlacementMarker", 1, true) ~= nil, "PlotController must render PetPlacementMarker")

local hudSrc = fs.readFile(CLIENT_DIR .. "/HUDController.luau")
Runner.assertTrue(string.find(hudSrc, "StandsConfig", 1, true) == nil, "HUDController must not reference StandsConfig")
Runner.assertTrue(string.find(hudSrc, "TrailSwatch", 1, true) == nil, "HUDController must not render trail slot in hotbar")
Runner.assertTrue(string.find(hudSrc, '{ "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" }', 1, true) ~= nil, "HUDController must define 1..0 hotbar slots")
Runner.assertTrue(string.find(hudSrc, "SetHeldPet", 1, true) ~= nil, "HUDController hotbar must hold pets via SetHeldPet")
Runner.assertTrue(string.find(hudSrc, "InventoryDrawer", 1, true) ~= nil, "HUDController must build InventoryDrawer")
Runner.assertTrue(string.find(hudSrc, "SortMenu", 1, true) ~= nil, "HUDController must build SortMenu")
Runner.assertTrue(string.find(hudSrc, "SearchBox", 1, true) ~= nil, "HUDController must build SearchBox")

local sellSrc = fs.readFile(CLIENT_DIR .. "/SellController.luau")
Runner.assertTrue(string.find(sellSrc, "Boosts", 1, true) ~= nil, "SellController must reference Boosts")
Runner.assertTrue(string.find(sellSrc, "GetServerNow", 1, true) ~= nil, "SellController must use ClientState.GetServerNow()")

local rewardsSrc = fs.readFile(CLIENT_DIR .. "/RewardsController.luau")
Runner.assertTrue(string.find(rewardsSrc, "RollAnEggClaimTopbar", 1, true) ~= nil, "RewardsController must target RollAnEggClaimTopbar")
Runner.assertTrue(string.find(rewardsSrc, "IgnoreGuiInset", 1, true) ~= nil, "RewardsController must configure IgnoreGuiInset")
Runner.assertTrue(string.find(rewardsSrc, "sawWelcomeNotify", 1, true) ~= nil, "RewardsController must track sawWelcomeNotify")
Runner.assertTrue(string.find(rewardsSrc, "sawDataWarnNotify", 1, true) ~= nil, "RewardsController must track sawDataWarnNotify")
Runner.assertTrue(string.find(rewardsSrc, "BounceDisabled", 1, true) ~= nil, "RewardsController must guard hover bounce with BounceDisabled")
Runner.assertTrue(string.find(rewardsSrc, "BackpackHudButton", 1, true) ~= nil, "RewardsController must add BackpackHudButton")
Runner.assertTrue(string.find(rewardsSrc, "ToggleBackpack", 1, true) ~= nil, "RewardsController must call ClientState.ToggleBackpack")

local rollSrc = fs.readFile(CLIENT_DIR .. "/RollController.luau")
Runner.assertTrue(string.find(rollSrc, "ThrowAnimMath", 1, true) ~= nil, "RollController must reference ThrowAnimMath")
Runner.assertTrue(string.find(rollSrc, "RollStrip", 1, true) ~= nil, "RollController must reference RollStrip")
Runner.assertTrue(string.find(rollSrc, 'SetMusicTrack("ThrowSequence")', 1, true) ~= nil, "RollController must switch music to ThrowSequence on RollStrip")
Runner.assertTrue(string.find(rollSrc, "StopMusic()", 1, true) ~= nil, "RollController must silence music when egg stops")
Runner.assertTrue(string.find(rollSrc, 'SetMusicTrack("Music")', 1, true) ~= nil, "RollController must restore normal Music after leaving RollStrip")
Runner.assertTrue(string.find(rollSrc, "TAP TO THROW!", 1, true) ~= nil, "RollController must display TAP TO THROW!")
Runner.assertTrue(string.find(rollSrc, "SliderPill", 1, true) ~= nil, "RollController must build vertical SliderPill")
Runner.assertTrue(string.find(rollSrc, "EnterGateBlockMode", 1, true) ~= nil, "RollController must engage GuardianPatrolController.EnterGateBlockMode on RollStrip")
Runner.assertTrue(string.find(rollSrc, "UpdateRollProgress", 1, true) ~= nil, "RollController must feed UpdateRollProgress during surf")
Runner.assertTrue(string.find(rollSrc, "TriggerBossKnockback", 1, true) ~= nil, "RollController must trigger knockback on boss win")
Runner.assertTrue(string.find(rollSrc, "ExitGateBlockMode", 1, true) ~= nil, "RollController must clean up via ExitGateBlockMode")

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
local function makeMockMusicTrack()
	return {
		Volume = 0,
		Looped = false,
		IsPlaying = false,
		IsPaused = false,
		TimePosition = 0,
		IsA = function(_, cls: string)
			return cls == "Sound"
		end,
		Play = function(self: any)
			self.IsPlaying = true
			self.IsPaused = false
		end,
		Pause = function(self: any)
			self.IsPlaying = false
			self.IsPaused = true
		end,
		Resume = function(self: any)
			self.IsPlaying = true
			self.IsPaused = false
		end,
		Stop = function(self: any)
			self.IsPlaying = false
			self.IsPaused = false
		end,
	}
end
local mockBgmSound = makeMockMusicTrack()
local mockThrowMusicSound = makeMockMusicTrack()
local mockMusicFolder = {
	FindFirstChild = function(_, name: string)
		if name == "Music" then
			return mockBgmSound
		elseif name == "ThrowSequence" then
			return mockThrowMusicSound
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

ClientAudio.SetMusicTrack("Music")
Runner.assertEq(ClientAudio.GetActiveMusicTrack(), "Music", "Active music track is Music")
Runner.assertEq(mockBgmSound.IsPlaying, true, "Normal Music plays")
Runner.assertEq(mockBgmSound.Looped, true, "Normal Music is looped")

ClientAudio.SetMusicTrack("ThrowSequence")
Runner.assertEq(ClientAudio.GetActiveMusicTrack(), "ThrowSequence", "Active music track switches to ThrowSequence")
Runner.assertEq(mockBgmSound.IsPaused, true, "Normal Music pauses when entering RollStrip")
Runner.assertEq(mockBgmSound.Volume, 0, "Normal Music volume zeroed when paused")
Runner.assertEq(mockThrowMusicSound.IsPlaying, true, "ThrowSequence plays when entering RollStrip")
Runner.assertEq(mockThrowMusicSound.Looped, true, "ThrowSequence is looped")
Runner.assertNear(mockThrowMusicSound.Volume, 0.11, 1e-4, "ThrowSequence uses Music volume setting")

mockClientState.Data.Settings.MusicVolume = 100
ClientAudio.ApplyMusicVolume()
Runner.assertNear(mockThrowMusicSound.Volume, 0.22, 1e-4, "ApplyMusicVolume updates active ThrowSequence track")

ClientAudio.StopMusic()
Runner.assertEq(ClientAudio.GetActiveMusicTrack(), nil, "Active music track is nil when stopped")
Runner.assertEq(mockThrowMusicSound.IsPlaying, false, "ThrowSequence stops when egg stops")
Runner.assertEq(mockThrowMusicSound.Volume, 0, "ThrowSequence volume zeroed when stopped")
ClientAudio.ApplyMusicVolume()
Runner.assertEq(mockBgmSound.Volume, 0, "Normal Music stays silent while music is stopped")
Runner.assertEq(mockThrowMusicSound.Volume, 0, "ThrowSequence stays silent while music is stopped")

ClientAudio.SetMusicTrack("Music")
Runner.assertEq(ClientAudio.GetActiveMusicTrack(), "Music", "Active music track returns to Music")
Runner.assertEq(mockThrowMusicSound.IsPlaying, false, "ThrowSequence stops when leaving RollStrip")
Runner.assertEq(mockThrowMusicSound.Volume, 0, "ThrowSequence volume zeroed when stopped")
Runner.assertEq(mockBgmSound.IsPlaying, true, "Normal Music resumes when leaving RollStrip")
Runner.assertNear(mockBgmSound.Volume, 0.22, 1e-4, "Normal Music restores Music volume")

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

-- 8. Unit-test ClientState.SetHeldPet / OnHeldPetChanged / auto-clear rules
local heldHistory: { string } = {}
ClientState.OnHeldPetChanged(function(uid: string?)
	table.insert(heldHistory, if uid == nil then "NIL" else uid)
end)

ClientState.Update({
	Money = 700,
	Level = 3,
	PetInventory = {
		bag1 = { uid = "bag1", petId = "Forest_Snail" },
		placed1 = { uid = "placed1", petId = "Summit_Chick" },
	},
	PlacedPets = {
		["1"] = "placed1",
	},
})
task.wait()

ClientState.SetHeldPet("bag1")
task.wait()
Runner.assertEq(ClientState.HeldPetUid, "bag1", "SetHeldPet holds unplaced pet")
Runner.assertEq(heldHistory[#heldHistory], "bag1", "OnHeldPetChanged fired with bag1")

ClientState.SetHeldPet("placed1")
task.wait()
Runner.assertEq(ClientState.HeldPetUid, nil, "SetHeldPet rejects already-placed pet and clears held state")

ClientState.SetHeldPet("bag1")
task.wait()
Runner.assertEq(ClientState.HeldPetUid, "bag1", "Re-held bag1")
ClientState.SetHotbarVisible(false)
task.wait()
Runner.assertEq(ClientState.HeldPetUid, nil, "SetHotbarVisible(false) clears held pet")
ClientState.SetHotbarVisible(true)

ClientState.SetHeldPet("bag1")
task.wait()
ClientState.Update({
	Money = 700,
	Level = 3,
	PetInventory = {
		bag1 = { uid = "bag1", petId = "Forest_Snail" },
		placed1 = { uid = "placed1", petId = "Summit_Chick" },
	},
	PlacedPets = {
		["1"] = "placed1",
		["2"] = "bag1",
	},
})
task.wait()
Runner.assertEq(ClientState.HeldPetUid, nil, "ClientState.Update clears held pet once placed on plot")

-- 9. Unit-test ClientState.ToggleBackpack / SetBackpackOpen
local backpackHistory: { boolean } = {}
ClientState.OnBackpackOpenChanged(function(open: boolean)
	table.insert(backpackHistory, open)
end)
ClientState.ToggleBackpack()
task.wait()
Runner.assertEq(ClientState.BackpackOpen, true, "ToggleBackpack opens backpack")
Runner.assertEq(backpackHistory[#backpackHistory], true, "OnBackpackOpenChanged fired true")
ClientState.SetHotbarVisible(false)
task.wait()
Runner.assertEq(ClientState.BackpackOpen, false, "SetHotbarVisible(false) closes backpack")
ClientState.SetHotbarVisible(true)

-- 10. Unit-test PlotWanderController math, waypoint selection, state machine, and AnimalVisuals.SetMotion
local mainSrc = fs.readFile(CLIENT_DIR .. "/ClientMain.client.luau")
Runner.assertTrue(string.find(mainSrc, "PlotWanderController.Init()", 1, true) ~= nil, "ClientMain must initialize PlotWanderController")

local AnimalAnimator = Runner.loadLuau("src/ReplicatedStorage/Shared/AnimalAnimator.luau", {
	game = {
		GetService = function(_, svc: string)
			if svc == "RunService" then
				return {
					IsRunning = function()
						return false
					end,
				}
			end
			return {}
		end,
	},
})

local motionCalls: { { model: any, mode: string, speed: number? } } = {}
local mockKit = {
	setMotion = function(model: any, mode: string, speed: number?)
		table.insert(motionCalls, { model = model, mode = mode, speed = speed })
	end,
}
local AnimalVisuals = Runner.loadLuau("src/ReplicatedStorage/Shared/AnimalVisuals.luau", {
	game = {
		GetService = function(_, svc: string)
			if svc == "ReplicatedStorage" then
				return {
					FindFirstChild = function(_, name: string)
						if name == "VoxelAnimalKit" then
							return {
								_mod = mockKit,
								IsA = function(_, cls: string)
									return cls == "ModuleScript"
								end,
							}
						elseif name == "Shared" then
							return {
								FindFirstChild = function(_, child: string)
									if child == "AnimalAnimator" then
										return {
											_mod = AnimalAnimator,
											IsA = function(_, cls: string)
												return cls == "ModuleScript"
											end,
										}
									end
									return nil
								end,
							}
						end
						return nil
					end,
				}
			end
			return {}
		end,
	},
	require = function(target: any)
		if typeof(target) == "table" and target._mod ~= nil then
			return target._mod
		end
		return mockKit
	end,
})

local dummyModel = {}
AnimalVisuals.SetMotion(dummyModel, "walk", 5.5)
Runner.assertEq(#motionCalls, 1, "AnimalVisuals.SetMotion forwards to kit.setMotion")
Runner.assertEq(motionCalls[1].mode, "walk", "SetMotion passes walk mode")
Runner.assertNear(motionCalls[1].speed :: number, 5.5, 1e-4, "SetMotion passes walk speed")

-- ResolveMoveKind covers standard, Mesh_*, prefixed biome variants, JointPart flyers/walkers, and all PetsConfig models
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Owl", nil), "Fly", "Owl resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Snail", nil), "Slither", "Snail resolves to Slither")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Shark", nil), "Swim", "Shark resolves to Swim")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Mesh_Kraken", nil), "Drift", "Mesh_Kraken resolves to Drift")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("DemonDragon", nil), "Fly", "DemonDragon suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("DemonWyvern", nil), "Fly", "DemonWyvern suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("ReactorPterodactyl", nil), "Fly", "ReactorPterodactyl suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("CometDragonfly", nil), "Fly", "CometDragonfly suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("AngelGaruda", nil), "Fly", "AngelGaruda suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("BansheeBird", nil), "Fly", "BansheeBird resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("SoulQuetzal", nil), "Fly", "SoulQuetzal resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("VoidPlesiosaur", nil), "Swim", "VoidPlesiosaur suffix resolves to Swim")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("GalaxyMosasaurus", nil), "Swim", "GalaxyMosasaurus suffix resolves to Swim")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Mesh_ToxicHydra", nil), "Slither", "Mesh_ToxicHydra suffix resolves to Slither")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Forest Dragon", nil), "Fly", "Forest Dragon resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Eagle", nil), "Fly", "Eagle resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("GrimReaper", nil), "Fly", "GrimReaper resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Demon", nil), "Fly", "Demon resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Yeti", nil), "Walk", "Yeti resolves to Walk")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Bunny", "Fly"), "Fly", "Explicit Move attribute overrides species kind")

-- Verify every ModelName in PetsConfig resolves to one of the 5 valid move kinds
local cfgCache: { [string]: any } = {}
local cfgParent: { [string]: any } = {}
for _, cfgName in ipairs({ "GameConfig", "RarityConfig", "AreasConfig", "PetsConfig" }) do
	cfgParent[cfgName] = { Name = cfgName, _path = "src/ReplicatedStorage/Config/" .. cfgName .. ".luau" }
end
local function requireCfg(target: any)
	if typeof(target) == "table" and target._path then
		if cfgCache[target.Name] == nil then
			cfgCache[target.Name] = Runner.loadLuau(target._path, {
				script = { Name = target.Name, Parent = cfgParent },
				require = requireCfg,
			})
		end
		return cfgCache[target.Name]
	end
	error("Unexpected config require: " .. tostring(target))
end
local PetsConfig = requireCfg(cfgParent.PetsConfig)
local validKinds: { [string]: boolean } = { Walk = true, Fly = true, Swim = true, Slither = true, Drift = true }
local petsChecked = 0
for _, pet in pairs(PetsConfig.List) do
	local resolved = AnimalVisuals.ResolveMoveKind(pet.ModelName, nil)
	Runner.assertTrue(validKinds[resolved] == true, "PetsConfig ModelName resolves to valid MoveKind: " .. tostring(pet.ModelName) .. " -> " .. tostring(resolved))
	petsChecked += 1
end
Runner.assertTrue(petsChecked >= 112, "Checked at least 112 PetsConfig entries, got " .. tostring(petsChecked))

-- PrepareRigForWorld leaves welded JointPart limbs unanchored & massless while anchoring Root
local jpRoot = { Name = "Root", Anchored = true, CanCollide = true, CanQuery = true, CanTouch = true, Massless = false, IsA = function(_, c) return c == "BasePart" end }
local jpWing = { Name = "JointPart", Anchored = true, CanCollide = true, CanQuery = true, CanTouch = true, Massless = false, IsA = function(_, c) return c == "BasePart" end }
local jpWeld = { Name = "Weld", Part0 = jpRoot, Part1 = jpWing, IsA = function(_, c) return c == "Weld" end }
local jpModel = {
	PrimaryPart = jpRoot,
	GetDescendants = function() return { jpRoot, jpWing, jpWeld } end,
	FindFirstChild = function(_, n) return if n == "Root" then jpRoot else nil end,
}
AnimalVisuals.PrepareRigForWorld(jpModel :: any)
Runner.assertEq(jpRoot.Anchored, true, "JointPart rig Root stays Anchored")
Runner.assertEq(jpWing.Anchored, false, "JointPart rig welded limb stays unanchored for Weld.C0 animation")
Runner.assertEq(jpWing.Massless, true, "JointPart rig welded limb is Massless")
Runner.assertEq(jpWing.CanCollide, false, "JointPart rig welded limb is non-collidable")

-- AttachModel + SetMotion routing for Bone rig, JointPart/Weld rig, and Motor6D fallback
local SurfMath = Runner.loadLuau("src/ReplicatedStorage/Shared/SurfMath.luau")
local boneNewCalls: { { model: any, kind: string? } } = {}
local bonePlayCalls: { { state: string, fade: number? } } = {}
local boneHandleRef: any = nil
local boneDestroyed = false
local mockBoneAnim = {
	Kinds = AnimalAnimator.Kinds,
	MaxDistance = 250,
	new = function(m: any, k: string?)
		table.insert(boneNewCalls, { model = m, kind = k })
		local h = { speed = 1 }
		function h:play(st: string, fade: number?)
			table.insert(bonePlayCalls, { state = st, fade = fade })
		end
		function h:destroy()
			boneDestroyed = true
		end
		boneHandleRef = h
		return h
	end,
}
local unifiedMotionCalls: { { model: any, mode: string, speed: number? } } = {}
local mockUnifiedKit = {
	setMotion = function(model: any, mode: string, speed: number?)
		table.insert(unifiedMotionCalls, { model = model, mode = mode, speed = speed })
	end,
}
local renderSteppedCb: ((number) -> ())? = nil
local function makeTestVec3(x: number, y: number, z: number): any
	local v = { X = x, Y = y, Z = z, Magnitude = math.sqrt(x * x + y * y + z * z) }
	return setmetatable(v, {
		__sub = function(a: any, b: any)
			return makeTestVec3(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
		end,
	})
end
local function makeTestCF(pos: any, rot: any?): any
	local cf = { Position = pos, Rot = rot }
	function cf:PointToObjectSpace(pt: any)
		return makeTestVec3(pt.X - self.Position.X, pt.Y - self.Position.Y, pt.Z - self.Position.Z)
	end
	return setmetatable(cf, {
		__mul = function(a: any, b: any)
			return makeTestCF(a.Position, b.Rot or b)
		end,
	})
end
local testCFrame = {
	new = function(x: any?, y: number?, z: number?)
		if typeof(x) == "table" and x.X ~= nil then
			return makeTestCF(makeTestVec3(x.X, x.Y, x.Z))
		end
		return makeTestCF(makeTestVec3(x or 0, y or 0, z or 0))
	end,
	fromAxisAngle = function(axis: any, angle: number)
		return makeTestCF(makeTestVec3(0, 0, 0), { axis = axis, angle = angle })
	end,
}
local workspaceMock = {
	CurrentCamera = {
		CFrame = makeTestCF(makeTestVec3(0, 0, 0)),
	},
}
local AnimalVisualsUnified = Runner.loadLuau("src/ReplicatedStorage/Shared/AnimalVisuals.luau", {
	CFrame = testCFrame,
	Vector3 = { new = makeTestVec3 },
	game = {
		GetService = function(_, svc: string)
			if svc == "ReplicatedStorage" then
				return {
					FindFirstChild = function(_, name: string)
						if name == "VoxelAnimalKit" then
							return {
								_mod = mockUnifiedKit,
								IsA = function(_, cls: string)
									return cls == "ModuleScript"
								end,
							}
						elseif name == "Shared" then
							return {
								FindFirstChild = function(_, child: string)
									if child == "AnimalAnimator" then
										return {
											_mod = mockBoneAnim,
											IsA = function(_, cls: string)
												return cls == "ModuleScript"
											end,
										}
									elseif child == "SurfMath" then
										return {
											_mod = SurfMath,
											IsA = function(_, cls: string)
												return cls == "ModuleScript"
											end,
										}
									end
									return nil
								end,
							}
						end
						return nil
					end,
				}
			elseif svc == "RunService" then
				return {
					RenderStepped = {
						Connect = function(_, fn: (number) -> ())
							renderSteppedCb = fn
							return { Disconnect = function() renderSteppedCb = nil end }
						end,
					},
				}
			elseif svc == "Workspace" then
				return workspaceMock
			end
			return {}
		end,
	},
	require = function(target: any)
		if typeof(target) == "table" and target._mod ~= nil then
			return target._mod
		end
		error("Unexpected require: " .. tostring(target))
	end,
})

-- 1) Bone rig: idempotent AttachModel, SpeciesModel kind resolution, SetMotion walk/idle, AncestryChanged cleanup
local boneAncestryCb: (() -> ())? = nil
local fakeBone = { IsA = function(_, c: string) return c == "Bone" end }
local bonePetModel = {
	Name = "PetVisual",
	Parent = workspaceMock,
	IsA = function(_, c: string) return c == "Model" end,
	GetAttribute = function(_, k: string) return if k == "SpeciesModel" then "Owl" else nil end,
	FindFirstChildWhichIsA = function(_, c: string) return if c == "Bone" then fakeBone else nil end,
	AncestryChanged = {
		Connect = function(_, fn: () -> ())
			boneAncestryCb = fn
			return { Disconnect = function() end }
		end,
	},
}
AnimalVisualsUnified.AttachModel(bonePetModel :: any)
AnimalVisualsUnified.AttachModel(bonePetModel :: any) -- idempotent
Runner.assertEq(#boneNewCalls, 1, "AttachModel attaches Bone AnimalAnimator once (idempotent)")
Runner.assertEq(boneNewCalls[1].kind, "Fly", "AttachModel passes resolved SpeciesModel kind to AnimalAnimator")
Runner.assertEq(bonePlayCalls[1].state, "Idle", "AttachModel starts Bone rig in Idle")

AnimalVisualsUnified.SetMotion(bonePetModel :: any, "walk", 6.0)
Runner.assertEq(bonePlayCalls[#bonePlayCalls].state, "Move", "SetMotion(walk) plays Move on Bone AnimalAnimator")
Runner.assertEq(#unifiedMotionCalls, 0, "SetMotion on Bone rig does not forward to VoxelAnimalKit.setMotion")
Runner.assertNear(boneHandleRef.speed, 1.2, 1e-4, "SetMotion(walk, 6.0) scales Bone AnimalAnimator speed")

AnimalVisualsUnified.SetMotion(bonePetModel :: any, "idle", 0)
Runner.assertEq(bonePlayCalls[#bonePlayCalls].state, "Idle", "SetMotion(idle) plays Idle on Bone AnimalAnimator")
Runner.assertNear(boneHandleRef.speed, 1.0, 1e-4, "SetMotion(idle) resets Bone AnimalAnimator speed to 1.0")

bonePetModel.Parent = nil
if boneAncestryCb then
	boneAncestryCb()
end
Runner.assertEq(boneDestroyed, true, "Bone AnimalAnimator destroys on AncestryChanged when unparented")

-- 2) JointPart/Weld rig: AttachModel registers lateral welds, SetMotion updates without calling VoxelAnimalKit.setMotion, RenderStepped animates & cleans up
local weldAncestryCb: (() -> ())? = nil
local weldRootPart = {
	Name = "Root",
	Parent = nil :: any,
	CFrame = makeTestCF(makeTestVec3(0, 0, 0)),
	Position = makeTestVec3(0, 0, 0),
	IsA = function(_, c: string) return c == "BasePart" end,
}
local leftWingPart = {
	Name = "JointPart",
	Position = makeTestVec3(-2, 0.5, 0),
	IsA = function(_, c: string) return c == "BasePart" end,
}
local headCenterPart = {
	Name = "JointPart",
	Position = makeTestVec3(0, 1.5, -1),
	IsA = function(_, c: string) return c == "BasePart" end,
}
local baseWingC0 = makeTestCF(makeTestVec3(-1, 0.5, 0))
local baseHeadC0 = makeTestCF(makeTestVec3(0, 1.5, -1))
local leftWingWeld = {
	Name = "WingWeld",
	Parent = weldRootPart,
	Part0 = weldRootPart,
	Part1 = leftWingPart,
	C0 = baseWingC0,
	IsA = function(_, c: string) return c == "Weld" end,
}
local headWeld = {
	Name = "HeadWeld",
	Parent = weldRootPart,
	Part0 = weldRootPart,
	Part1 = headCenterPart,
	C0 = baseHeadC0,
	IsA = function(_, c: string) return c == "Weld" end,
}
local weldPetModel = {
	Name = "PetVisual",
	Parent = workspaceMock,
	PrimaryPart = weldRootPart,
	IsA = function(_, c: string) return c == "Model" end,
	GetAttribute = function(_, k: string) return if k == "SpeciesModel" then "Forest Dragon" else nil end,
	FindFirstChildWhichIsA = function(_, c: string)
		if c == "Weld" then
			return leftWingWeld
		end
		return nil
	end,
	FindFirstChild = function(_, n: string) return if n == "Root" then weldRootPart else nil end,
	GetDescendants = function() return { weldRootPart, leftWingPart, headCenterPart, leftWingWeld, headWeld } end,
	GetBoundingBox = function() return makeTestCF(makeTestVec3(0, 0, 0)), makeTestVec3(6, 4, 6) end,
	AncestryChanged = {
		Connect = function(_, fn: () -> ())
			weldAncestryCb = fn
			return { Disconnect = function() end }
		end,
	},
}
weldRootPart.Parent = weldPetModel

AnimalVisualsUnified.AttachModel(weldPetModel :: any)
AnimalVisualsUnified.AttachModel(weldPetModel :: any) -- idempotent
AnimalVisualsUnified.SetMotion(weldPetModel :: any, "walk", 5.0)
Runner.assertEq(#unifiedMotionCalls, 0, "SetMotion on JointPart/Weld rig does not call VoxelAnimalKit.setMotion")

Runner.assertTrue(renderSteppedCb ~= nil, "AttachModel starts shared RenderStepped loop for JointPart/Weld rigs")
if renderSteppedCb then
	renderSteppedCb(0.05)
	Runner.assertTrue(leftWingWeld.C0 ~= baseWingC0, "RenderStepped animates lateral JointPart Weld.C0")
	Runner.assertEq(headWeld.C0, baseHeadC0, "RenderStepped leaves centerline head Weld.C0 untouched")

	-- Distance culling (> 250 studs skips Weld.C0 update)
	local prevWingC0 = leftWingWeld.C0
	workspaceMock.CurrentCamera.CFrame = makeTestCF(makeTestVec3(0, 0, 300))
	renderSteppedCb(0.05)
	Runner.assertEq(leftWingWeld.C0, prevWingC0, "RenderStepped culls JointPart/Weld rig beyond 250 studs")
	workspaceMock.CurrentCamera.CFrame = makeTestCF(makeTestVec3(0, 0, 0))
end

weldPetModel.Parent = nil
if weldAncestryCb then
	weldAncestryCb()
end
Runner.assertEq(leftWingWeld.C0, baseWingC0, "JointPart/Weld rig restores baseC0 on AncestryChanged cleanup")

-- 3) Motor6D / unregistered model still forwards SetMotion to VoxelAnimalKit.setMotion
local motorFallbackModel = { Name = "PetVisual" }
AnimalVisualsUnified.SetMotion(motorFallbackModel :: any, "walk", 4.5)
Runner.assertEq(#unifiedMotionCalls, 1, "Unregistered/Motor6D model forwards SetMotion to VoxelAnimalKit.setMotion")
Runner.assertEq(unifiedMotionCalls[1].mode, "walk", "Fallback SetMotion passes walk mode")
Runner.assertNear(unifiedMotionCalls[1].speed :: number, 4.5, 1e-4, "Fallback SetMotion passes walk speed")

local PlotWanderController = Runner.loadLuau(CLIENT_DIR .. "/PlotWanderController.luau", {
	game = {
		GetService = function(_, svc: string)
			if svc == "ReplicatedStorage" then
				return {
					WaitForChild = function(_, name: string)
						if name == "Shared" then
							return {
								WaitForChild = function(_, child: string)
									if child == "AnimalVisuals" then
										return { _mod = AnimalVisuals }
									end
									return nil
								end,
							}
						end
						return nil
					end,
				}
			end
			return {}
		end,
	},
	require = function(target: any)
		if typeof(target) == "table" and target._mod ~= nil then
			return target._mod
		end
		error("Unexpected require: " .. tostring(target))
	end,
})

Runner.assertNear(PlotWanderController.NormalizeAngle(math.pi * 2.5), math.pi * 0.5, 1e-4, "NormalizeAngle wraps > pi")
Runner.assertNear(PlotWanderController.NormalizeAngle(-math.pi * 2.5), -math.pi * 0.5, 1e-4, "NormalizeAngle wraps < -pi")
Runner.assertNear(PlotWanderController.YawForDirection(0, -1), 0, 1e-4, "-Z direction has 0 yaw")
Runner.assertNear(PlotWanderController.YawForDirection(1, 0), -math.pi * 0.5, 1e-4, "+X direction has -pi/2 yaw")
Runner.assertNear(PlotWanderController.YawForDirection(-1, 0), math.pi * 0.5, 1e-4, "-X direction has +pi/2 yaw")

local limX, limZ = PlotWanderController.ComputeLocalLimits(Vector3.new(38, 1, 44), Vector3.new(4, 4, 4))
Runner.assertNear(limX, 14.8, 1e-4, "ComputeLocalLimits X insets 38-stud floor by 2.2 + petRadius")
Runner.assertNear(limZ, 17.5, 1e-4, "ComputeLocalLimits Z insets 44-stud floor by 2.5 + petRadius")

local tinyX, tinyZ = PlotWanderController.ComputeLocalLimits(Vector3.new(3, 1, 3), Vector3.new(10, 10, 10))
Runner.assertTrue(tinyX > 0 and tinyX <= 1.5, "Tiny floor ComputeLocalLimits stays positive within floor half-width")
Runner.assertTrue(tinyZ > 0 and tinyZ <= 1.5, "Tiny floor ComputeLocalLimits stays positive within floor half-depth")

local rng = Random.new(42)
for i = 1, 20 do
	local tgt = PlotWanderController.PickTargetLocal(Vector3.new(0, 0, 0), limX, limZ, { Vector3.new(10, 0, 10) }, rng)
	Runner.assertTrue(math.abs(tgt.X) <= limX + 1e-4 and math.abs(tgt.Z) <= limZ + 1e-4, "PickTargetLocal stays inside limits #" .. i)
end

local agent = {
	model = nil,
	plotModel = nil,
	floor = nil,
	groundY = 1450,
	limitX = limX,
	limitZ = limZ,
	localPos = Vector3.new(0, 0, 0),
	localTarget = Vector3.new(0, 0, 0),
	localYaw = 0,
	baseSpeed = 5.0,
	walkSpeed = 5.0,
	state = "idle" :: "idle" | "walk",
	timer = 0.25,
}
local movedIdle, modeIdle = PlotWanderController.StepAgent(agent, 0.1, rng)
Runner.assertEq(movedIdle, false, "Idle pet does not move before timer expires")
Runner.assertEq(modeIdle, nil, "Idle pet does not change motion before timer expires")

local _, modeStartWalk, speedWalk = PlotWanderController.StepAgent(agent, 0.2, rng)
Runner.assertEq(agent.state, "walk", "Pet transitions to walk after idle timer")
Runner.assertEq(modeStartWalk, "walk", "StepAgent signals walk mode on transition")
Runner.assertTrue((speedWalk or 0) > 0, "StepAgent returns positive walk speed")

local arrived = false
for _ = 1, 200 do
	local moved, nextMode = PlotWanderController.StepAgent(agent, 0.05, rng)
	Runner.assertTrue(math.abs(agent.localPos.X) <= limX + 1e-4 and math.abs(agent.localPos.Z) <= limZ + 1e-4, "Walking pet remains inside fence limits")
	if nextMode == "idle" then
		arrived = true
		Runner.assertEq(agent.state, "idle", "Pet returns to idle upon arrival")
		break
	end
	Runner.assertTrue(moved, "Walking pet moves each step until arrival")
end
Runner.assertTrue(arrived, "Walking pet reaches its plot target cleanly")

Runner.assertNear(PlotWanderController.ComputeHoverOffset(false, 1.0, 0), 0, 1e-4, "Non-flyer hover offset is 0")
local hoverY = PlotWanderController.ComputeHoverOffset(true, 0.0, 0)
Runner.assertTrue(hoverY >= 1.2 and hoverY <= 2.0, "Weld flyer hovers smoothly above groundY")
Runner.assertNear(hoverY, 1.6, 1e-4, "Weld flyer base hover offset at sin=0 is 1.6")
Runner.assertNear(PlotWanderController.ComputeHoverOffset(true, 0.0, math.pi * 0.5), 1.95, 1e-4, "Weld flyer peaks at 1.6 + 0.35")
Runner.assertNear(PlotWanderController.ComputeHoverOffset(true, 0.0, -math.pi * 0.5), 1.25, 1e-4, "Weld flyer troughs at 1.6 - 0.35")

-- 11. Unit-test BossFightSFX layered cues & Cancel()
local playedSfx: { { name: string, vol: number?, pitch: number? } } = {}
local scheduledFns: { () -> () } = {}
local mockAudioForBoss = {
	PlaySound = function(name: string, vol: number?, pitch: number?)
		table.insert(playedSfx, { name = name, vol = vol, pitch = pitch })
	end,
}
local BossFightSFX = Runner.loadLuau(CLIENT_DIR .. "/BossFightSFX.luau", {
	task = {
		delay = function(_sec: number, fn: () -> ())
			table.insert(scheduledFns, fn)
		end,
	},
	script = {
		Parent = {
			WaitForChild = function(_, name: string)
				if name == "ClientAudio" then
					return { _mod = mockAudioForBoss }
				end
				return nil
			end,
		},
	},
	require = function(target: any)
		if typeof(target) == "table" and target._mod ~= nil then
			return target._mod
		end
		error("Unexpected require: " .. tostring(target))
	end,
})

local sfx = BossFightSFX.Create()
sfx:PlayKoImpact()
Runner.assertTrue(#playedSfx >= 2, "PlayKoImpact plays layered sounds")

local beforeFanfare = #playedSfx
local beforeScheduled = #scheduledFns
sfx:PlayPetUnlockFanfare()
Runner.assertTrue(#playedSfx > beforeFanfare, "PlayPetUnlockFanfare plays immediate chord")
Runner.assertTrue(#scheduledFns > beforeScheduled, "PlayPetUnlockFanfare schedules ascending chimes")

-- Cancelling must suppress all queued delayed chimes
local countBeforeCancel = #playedSfx
sfx:Cancel()
for _, fn in ipairs(scheduledFns) do
	fn()
end
Runner.assertEq(#playedSfx, countBeforeCancel, "Cancel() suppresses all scheduled delayed chimes")

-- Exercise all remaining BossFightSFX cues, verify uncancelled delays fire, and validate SoundsConfig names
table.clear(playedSfx)
table.clear(scheduledFns)
local sfx2 = BossFightSFX.Create()
sfx2:PlayUiLock(0.5)
sfx2:PlayUiLock(0.95)
sfx2:PlayUiHitBonus("perfect")
sfx2:PlayUiHitBonus("great")
sfx2:PlayUiHitBonus("good")
sfx2:PlayStaggerTick(2)
sfx2:PlaySpiralRiser()
sfx2:PlaySupernovaShatter()
sfx2:PlayOrbBounce(2)
sfx2:PlayPetHatchBurst()
sfx2:PlayGateClearedFanfare()
sfx2:PlayFireworkPop()
local immediateCount = #playedSfx
Runner.assertTrue(#scheduledFns > 0, "Delayed cues scheduled for uncancelled session")
for _, fn in ipairs(scheduledFns) do
	fn()
end
Runner.assertEq(#playedSfx, immediateCount + #scheduledFns, "Uncancelled delayed cues fire when scheduled timers run")
for _, entry in ipairs(playedSfx) do
	Runner.assertTrue(mockSoundsConfig.Get(entry.name) ~= nil, "BossFightSFX sound exists in SoundsConfig: " .. entry.name)
end

-- 12. Static verification for UIStyle-aligned GuardianClashUI
local clashUiSrc = fs.readFile(CLIENT_DIR .. "/GuardianClashUI.luau")
Runner.assertTrue(string.find(clashUiSrc, "FlashScreen", 1, true) ~= nil, "GuardianClashUI must expose FlashScreen")
Runner.assertTrue(string.find(clashUiSrc, "SetComboStreak", 1, true) ~= nil, "GuardianClashUI must expose SetComboStreak")
Runner.assertTrue(string.find(clashUiSrc, "AddSunrays", 1, true) ~= nil, "GuardianClashUI must use UIStyle.AddSunrays")
Runner.assertTrue(string.find(clashUiSrc, "AddStuds", 1, true) ~= nil, "GuardianClashUI must use UIStyle.AddStuds")
Runner.assertTrue(string.find(clashUiSrc, "GlossButton", 1, true) ~= nil, "GuardianClashUI must use UIStyle.GlossButton")
Runner.assertTrue(string.find(clashUiSrc, "ShowPetUnlockBanner", 1, true) ~= nil, "GuardianClashUI must expose ShowPetUnlockBanner")
Runner.assertTrue(string.find(clashUiSrc, "SurfBuddyRewardCard", 1, true) == nil, "GuardianClashUI must not render legacy SurfBuddyRewardCard prompt")
Runner.assertTrue(string.find(clashUiSrc, "BuffPillsRow", 1, true) == nil, "GuardianClashUI must not render legacy 3-buff pills row")

print("ALL CLIENT COMPILE & STATE TESTS PASSED")
