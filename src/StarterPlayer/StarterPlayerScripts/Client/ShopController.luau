--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local ShopBuyEgg = Remotes:WaitForChild("Shop_BuyEgg") :: RemoteFunction
local ShopBuyStand = Remotes:WaitForChild("Shop_BuyStand") :: RemoteFunction
local PlotUpgradeFence = Remotes:WaitForChild("Plot_UpgradeFence") :: RemoteFunction

local ShopController = {}

function ShopController.Init(rootGui: ScreenGui): () -> ()
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(480, 390)
	panel.Position = UDim2.new(0.5, -240, 0.5, -195)
	panel.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
	panel.Visible = false
	panel.Parent = rootGui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 14)
	pc.Parent = panel

	local activeTab = "Eggs"
	local ACTIVE_COLOR = Color3.fromRGB(65, 145, 235)
	local INACTIVE_COLOR = Color3.fromRGB(50, 56, 72)

	local tabEggs = Instance.new("TextButton")
	tabEggs.Size = UDim2.fromOffset(120, 34)
	tabEggs.Position = UDim2.fromOffset(12, 10)
	tabEggs.BackgroundColor3 = ACTIVE_COLOR
	tabEggs.Font = Enum.Font.GothamBlack
	tabEggs.TextColor3 = Color3.new(1, 1, 1)
	tabEggs.Text = "Eggs"
	tabEggs.Parent = panel

	local tabBars = Instance.new("TextButton")
	tabBars.Size = UDim2.fromOffset(140, 34)
	tabBars.Position = UDim2.fromOffset(140, 10)
	tabBars.BackgroundColor3 = INACTIVE_COLOR
	tabBars.Font = Enum.Font.GothamBlack
	tabBars.TextColor3 = Color3.new(1, 1, 1)
	tabBars.Text = "Training Bars"
	tabBars.Parent = panel

	local tabPlot = Instance.new("TextButton")
	tabPlot.Size = UDim2.fromOffset(120, 34)
	tabPlot.Position = UDim2.fromOffset(288, 10)
	tabPlot.BackgroundColor3 = INACTIVE_COLOR
	tabPlot.Font = Enum.Font.GothamBlack
	tabPlot.TextColor3 = Color3.new(1, 1, 1)
	tabPlot.Text = "Plot Slots"
	tabPlot.Parent = panel

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.fromOffset(36, 34)
	closeBtn.Position = UDim2.new(1, -46, 0, 10)
	closeBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "X"
	closeBtn.Parent = panel
	closeBtn.MouseButton1Click:Connect(function() panel.Visible = false end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -64)
	scroll.Position = UDim2.fromOffset(12, 54)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.Parent = scroll

	local function notifyIfError(res: any, fallback: string): boolean
		if res and res.ok then
			return false
		end
		ClientState.Notify((res and res.error) or fallback, Color3.fromRGB(255, 95, 95))
		return true
	end

	local function render()
		tabEggs.BackgroundColor3 = if activeTab == "Eggs" then ACTIVE_COLOR else INACTIVE_COLOR
		tabBars.BackgroundColor3 = if activeTab == "Bars" then ACTIVE_COLOR else INACTIVE_COLOR
		tabPlot.BackgroundColor3 = if activeTab == "Plot" then ACTIVE_COLOR else INACTIVE_COLOR

		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then ch:Destroy() end
		end
		if activeTab == "Eggs" then
			for _, egg in ipairs(EggsConfig.List) do
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -8, 0, 50)
				row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
				row.Parent = scroll

				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.new(0.7, 0, 1, 0)
				lbl.Position = UDim2.fromOffset(8, 0)
				lbl.BackgroundTransparency = 1
				lbl.Font = Enum.Font.GothamBold
				lbl.TextColor3 = egg.Color
				lbl.TextScaled = true
				lbl.TextXAlignment = Enum.TextXAlignment.Left
				lbl.Text = ("%s (%.2fx Dist, +%d%% Luck)"):format(egg.Name, egg.PowerMultiplier, math.floor(egg.LuckBonus * 100))
				lbl.Parent = row

				local buyBtn = Instance.new("TextButton")
				buyBtn.Size = UDim2.new(0.26, 0, 0.78, 0)
				buyBtn.Position = UDim2.new(0.72, 0, 0.11, 0)
				buyBtn.BackgroundColor3 = Color3.fromRGB(55, 175, 95)
				buyBtn.Font = Enum.Font.GothamBlack
				buyBtn.TextColor3 = Color3.new(1, 1, 1)
				buyBtn.TextScaled = true
				buyBtn.Text = "$" .. NumberFormat.Format(egg.Price)
				buyBtn.Parent = row
				buyBtn.MouseButton1Click:Connect(function()
					local res = ShopBuyEgg:InvokeServer(egg.Id, 1)
					if not notifyIfError(res, "Purchase failed") then
						ClientState.SelectEgg(egg.Id)
					end
				end)
			end
		elseif activeTab == "Bars" then
			local owned = ClientState.Data.OwnedBar or 1
			for idx, stand in ipairs(StandsConfig.List) do
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -8, 0, 44)
				row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
				row.Parent = scroll

				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.new(0.7, 0, 1, 0)
				lbl.Position = UDim2.fromOffset(8, 0)
				lbl.BackgroundTransparency = 1
				lbl.Font = Enum.Font.GothamBold
				lbl.TextColor3 = Color3.new(1, 1, 1)
				lbl.TextScaled = true
				lbl.TextXAlignment = Enum.TextXAlignment.Left
				lbl.Text = ("%s (+%s XP/rep)"):format(stand.Name, NumberFormat.Format(stand.XpPerRep))
				lbl.Parent = row

				local buyBtn = Instance.new("TextButton")
				buyBtn.Size = UDim2.new(0.26, 0, 0.78, 0)
				buyBtn.Position = UDim2.new(0.72, 0, 0.11, 0)
				buyBtn.BackgroundColor3 = if owned >= idx then Color3.fromRGB(90, 96, 110) else Color3.fromRGB(55, 175, 95)
				buyBtn.Font = Enum.Font.GothamBlack
				buyBtn.TextColor3 = Color3.new(1, 1, 1)
				buyBtn.TextScaled = true
				buyBtn.Text = if owned >= idx then "OWNED" else ("$" .. NumberFormat.Format(stand.Price))
				buyBtn.Parent = row
				buyBtn.MouseButton1Click:Connect(function()
					if owned >= idx then
						return
					end
					local res = ShopBuyStand:InvokeServer(idx)
					notifyIfError(res, "Purchase failed")
				end)
			end
		else
			local curLvl = ClientState.Data.FenceLevel or 0
			local nextUpg = FenceConfig.Get(curLvl + 1)
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 70)
			row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
			row.Parent = scroll

			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.new(0.68, 0, 1, 0)
			lbl.Position = UDim2.fromOffset(8, 0)
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.TextColor3 = Color3.new(1, 1, 1)
			lbl.TextScaled = true
			lbl.Text = if nextUpg then ("Upgrade Plot to %d Pet Slots"):format(nextUpg.Slots) else "Plot Maxed!"
			lbl.Parent = row

			local buyBtn = Instance.new("TextButton")
			buyBtn.Size = UDim2.new(0.28, 0, 0.72, 0)
			buyBtn.Position = UDim2.new(0.7, 0, 0.14, 0)
			buyBtn.BackgroundColor3 = if nextUpg then Color3.fromRGB(55, 175, 95) else Color3.fromRGB(90, 96, 110)
			buyBtn.Font = Enum.Font.GothamBlack
			buyBtn.TextColor3 = Color3.new(1, 1, 1)
			buyBtn.TextScaled = true
			buyBtn.Text = if nextUpg then ("$" .. NumberFormat.Format(nextUpg.Price)) else "MAX"
			buyBtn.Parent = row
			buyBtn.MouseButton1Click:Connect(function()
				if nextUpg == nil then
					return
				end
				local res = PlotUpgradeFence:InvokeServer()
				notifyIfError(res, "Upgrade failed")
			end)
		end
	end

	tabEggs.MouseButton1Click:Connect(function() activeTab = "Eggs"; render() end)
	tabBars.MouseButton1Click:Connect(function() activeTab = "Bars"; render() end)
	tabPlot.MouseButton1Click:Connect(function() activeTab = "Plot"; render() end)
	ClientState.OnChanged(function() if panel.Visible then render() end end)

	task.spawn(function()
		local shopModel = Workspace:WaitForChild("Shop", 10)
		if shopModel then
			local prompt = shopModel:FindFirstChildWhichIsA("ProximityPrompt", true)
			if prompt then
				prompt.Triggered:Connect(function()
					panel.Visible = true
					render()
				end)
			end
		end
	end)

	return function()
		panel.Visible = not panel.Visible
		if panel.Visible then render() end
	end
end

return ShopController
