--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local rootGui = Instance.new("ScreenGui")
rootGui.Name = "RollAnEggHUD"
rootGui.ResetOnSpawn = false
rootGui.Parent = playerGui

local ClientState = require(script.Parent:WaitForChild("ClientState"))
local HUDController = require(script.Parent:WaitForChild("HUDController"))
local TrainingController = require(script.Parent:WaitForChild("TrainingController"))
local RollController = require(script.Parent:WaitForChild("RollController"))
local PlotController = require(script.Parent:WaitForChild("PlotController"))
local ShopController = require(script.Parent:WaitForChild("ShopController"))
local SellController = require(script.Parent:WaitForChild("SellController"))

local DataSync = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Data_Sync") :: RemoteEvent
DataSync.OnClientEvent:Connect(function(newData)
	ClientState.Update(newData)
end)

local toggleShop = ShopController.Init(rootGui)
local togglePets = PlotController.Init(rootGui)
SellController.Init(rootGui)
HUDController.Init(rootGui, toggleShop, togglePets)
TrainingController.Init(rootGui)
RollController.Init(rootGui)

local musicFolder = ReplicatedStorage:FindFirstChild("Music")
local bgm = if musicFolder then musicFolder:FindFirstChild("Music") else nil
if bgm and bgm:IsA("Sound") then
	bgm.Looped = true
	bgm.Volume = 0.22
	if not bgm.IsPlaying then
		bgm:Play()
	end
end
