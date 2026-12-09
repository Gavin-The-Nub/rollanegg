--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TrainRep = Remotes:WaitForChild("Train_Rep") :: RemoteFunction

local TrainingController = {}

function TrainingController.Init(rootGui: ScreenGui)
	local function doRep()
		local res = TrainRep:InvokeServer()
		if res and res.ok then
			local pop = Instance.new("TextLabel")
			pop.Size = UDim2.fromOffset(160, 36)
			pop.Position = UDim2.new(0.5, math.random(-60, 60) - 80, 0.65, 0)
			pop.BackgroundTransparency = 1
			pop.Font = Enum.Font.GothamBlack
			pop.TextScaled = true
			pop.TextColor3 = if res.leveledUp then Color3.fromRGB(255, 225, 70) else Color3.fromRGB(115, 235, 255)
			pop.Text = if res.leveledUp then ("LEVEL UP! Lv.%d"):format(res.newLevel) else ("+%d XP"):format(res.xpGained)
			pop.Parent = rootGui
			task.delay(0.8, function()
				pop:Destroy()
			end)
		end
	end

	task.spawn(function()
		local stationsFolder = Workspace:WaitForChild("TrainingStations", 10)
		if not stationsFolder then
			return
		end
		for _, station in ipairs(stationsFolder:GetDescendants()) do
			if station:IsA("ProximityPrompt") then
				station.Triggered:Connect(doRep)
			end
		end
	end)
end

return TrainingController
