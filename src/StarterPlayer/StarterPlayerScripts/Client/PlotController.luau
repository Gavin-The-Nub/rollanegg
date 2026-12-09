--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local PlotEquipBest = Remotes:WaitForChild("Plot_EquipBest") :: RemoteFunction
local PlotSellPet = Remotes:WaitForChild("Plot_SellPet") :: RemoteFunction
local PlotClaimIncome = Remotes:WaitForChild("Plot_ClaimIncome") :: RemoteFunction
local PlotUpgradeFence = Remotes:WaitForChild("Plot_UpgradeFence") :: RemoteFunction

local PlotController = {}

function PlotController.Init(rootGui: ScreenGui): () -> ()
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(440, 360)
	panel.Position = UDim2.new(0.5, -220, 0.5, -180)
	panel.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
	panel.Visible = false
	panel.Parent = rootGui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 14)
	pc.Parent = panel

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(0.6, 0, 0, 36)
	title.Position = UDim2.fromOffset(12, 8)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextScaled = true
	title.Text = "MY PETS"
	title.Parent = panel

	local equipBestBtn = Instance.new("TextButton")
	equipBestBtn.Size = UDim2.fromOffset(110, 32)
	equipBestBtn.Position = UDim2.new(1, -162, 0, 10)
	equipBestBtn.BackgroundColor3 = Color3.fromRGB(55, 175, 95)
	equipBestBtn.Font = Enum.Font.GothamBold
	equipBestBtn.TextColor3 = Color3.new(1, 1, 1)
	equipBestBtn.TextScaled = true
	equipBestBtn.Text = "Equip Best"
	equipBestBtn.Parent = panel
	equipBestBtn.MouseButton1Click:Connect(function()
		PlotEquipBest:InvokeServer()
	end)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.fromOffset(36, 32)
	closeBtn.Position = UDim2.new(1, -44, 0, 10)
	closeBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "X"
	closeBtn.Parent = panel
	closeBtn.MouseButton1Click:Connect(function()
		panel.Visible = false
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -60)
	scroll.Position = UDim2.fromOffset(12, 50)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.Parent = scroll

	local function render()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then ch:Destroy() end
		end
		local list = {}
		for uid, pet in pairs(ClientState.Data.PetInventory or {}) do
			table.insert(list, { uid = uid, pet = pet })
		end
		table.sort(list, function(a, b)
			return (a.pet.finalIncome or 0) > (b.pet.finalIncome or 0)
		end)
		for _, item in ipairs(list) do
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 44)
			row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
			row.Parent = scroll

			local rar = RarityConfig.Get(item.pet.rarity)
			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.new(0.72, 0, 1, 0)
			lbl.Position = UDim2.fromOffset(8, 0)
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.TextColor3 = rar.Color
			lbl.TextScaled = true
			lbl.TextXAlignment = Enum.TextXAlignment.Left
			lbl.Text = ("%s [%s] - $%s/s"):format(item.pet.name, item.pet.rarity, NumberFormat.Format(item.pet.finalIncome))
			lbl.Parent = row

			local sellBtn = Instance.new("TextButton")
			sellBtn.Size = UDim2.new(0.24, 0, 0.78, 0)
			sellBtn.Position = UDim2.new(0.74, 0, 0.11, 0)
			sellBtn.BackgroundColor3 = Color3.fromRGB(215, 110, 45)
			sellBtn.Font = Enum.Font.GothamBold
			sellBtn.TextColor3 = Color3.new(1, 1, 1)
			sellBtn.TextScaled = true
			sellBtn.Text = "Sell"
			sellBtn.Parent = row
			sellBtn.MouseButton1Click:Connect(function()
				PlotSellPet:InvokeServer(item.uid)
			end)
		end
	end

	ClientState.OnChanged(function()
		if panel.Visible then render() end
	end)

	-- Bind Claim & Fence prompts on all plots
	local plots = Workspace:WaitForChild("Plots", 10)
	if plots then
		for _, desc in ipairs(plots:GetDescendants()) do
			if desc:IsA("ProximityPrompt") then
				if desc.Name == "ClaimPrompt" then
					desc.Triggered:Connect(function() PlotClaimIncome:InvokeServer() end)
				elseif desc.Name == "FencePrompt" then
					desc.Triggered:Connect(function() PlotUpgradeFence:InvokeServer() end)
				end
			end
		end
	end

	return function()
		panel.Visible = not panel.Visible
		if panel.Visible then render() end
	end
end

return PlotController
