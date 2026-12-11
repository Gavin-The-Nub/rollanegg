--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local rootGui = Instance.new("ScreenGui")
rootGui.Name = "RollAnEggHUD"
rootGui.ResetOnSpawn = false
rootGui.Parent = playerGui

local claimTopbarGui = Instance.new("ScreenGui")
claimTopbarGui.Name = "RollAnEggClaimTopbar"
claimTopbarGui.IgnoreGuiInset = true
claimTopbarGui.ResetOnSpawn = false
claimTopbarGui.DisplayOrder = rootGui.DisplayOrder
claimTopbarGui.Parent = playerGui

local ClientState = require(script.Parent:WaitForChild("ClientState"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))
local HUDController = require(script.Parent:WaitForChild("HUDController"))
local TrainingController = require(script.Parent:WaitForChild("TrainingController"))
local RollController = require(script.Parent:WaitForChild("RollController"))
local PlotController = require(script.Parent:WaitForChild("PlotController"))
local ShopController = require(script.Parent:WaitForChild("ShopController"))
local SellController = require(script.Parent:WaitForChild("SellController"))
local RewardsController = require(script.Parent:WaitForChild("RewardsController"))
local SettingsController = require(script.Parent:WaitForChild("SettingsController"))

pcall(function()
	rootGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
end)
UIStyle.AttachResponsiveScale(rootGui, 1150, 680, 0.56, 1.1)
UIStyle.AttachResponsiveScale(claimTopbarGui, 1150, 680, 0.72, 1.0)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local DataSync = Remotes:WaitForChild("Data_Sync") :: RemoteEvent
local RewardsSync = Remotes:WaitForChild("Rewards_Sync") :: RemoteEvent
local RewardsGetState = Remotes:WaitForChild("Rewards_GetState") :: RemoteFunction

local toggleShop = ShopController.Init(rootGui)
local togglePets = PlotController.Init(rootGui)
local toggleSettings = SettingsController.Init(rootGui)
SellController.Init(rootGui)
HUDController.Init(rootGui, toggleShop, togglePets)
RewardsController.Init(rootGui, claimTopbarGui, toggleSettings)
TrainingController.Init(rootGui)
RollController.Init(rootGui)

DataSync.OnClientEvent:Connect(function(newData)
	ClientState.Update(newData)
end)

RewardsSync.OnClientEvent:Connect(function(rewardState)
	ClientState.UpdateRewards(rewardState)
end)

task.spawn(function()
	local ok, initialRewards = pcall(function()
		return RewardsGetState:InvokeServer()
	end)
	if ok and initialRewards then
		ClientState.UpdateRewards(initialRewards)
	end
end)

local musicFolder = ReplicatedStorage:FindFirstChild("Music")
local bgm = if musicFolder then musicFolder:FindFirstChild("Music") else nil
if bgm and bgm:IsA("Sound") then
	bgm.Looped = true
	bgm.Volume = ClientAudio.GetMusicVolume()
	if not bgm.IsPlaying then
		bgm:Play()
	end
end
ClientState.OnChanged(ClientAudio.ApplyMusicVolume)
