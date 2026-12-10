--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TrailsConfig = require(Config:WaitForChild("TrailsConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local ShopBuyTrail = Remotes:WaitForChild("Shop_BuyTrail") :: RemoteFunction
local ShopEquipTrail = Remotes:WaitForChild("Shop_EquipTrail") :: RemoteFunction
local ShopBuyStand = Remotes:WaitForChild("Shop_BuyStand") :: RemoteFunction
local PlotUpgradeFence = Remotes:WaitForChild("Plot_UpgradeFence") :: RemoteFunction

local ShopController = {}

local function formatMult(mult: number): string
	if mult >= 100 then
		return string.format("%dx", math.floor(mult + 0.5))
	end
	local s = string.format("%.2f", mult):gsub("0+$", ""):gsub("%.$", "")
	return s .. "x"
end

function ShopController.Init(rootGui: ScreenGui): (string?) -> ()
	local panel = UIStyle.ModalPanel(rootGui, "ShopModal", 520, 420, "SHOP")

	local activeTab = "Trails"

	local function makeTabBtn(text: string, xOffset: number, width: number): (TextButton, UIGradient)
		local btn = UIStyle.GlossButton({
			Parent = panel,
			Text = text,
			Size = UDim2.fromOffset(width, 34),
			Position = UDim2.fromOffset(xOffset, 64),
			TopColor = UIStyle.Colors.BlueA,
			BottomColor = UIStyle.Colors.BlueB,
			Corner = 10,
			Stroke = 3,
			TextStroke = 2,
			ZIndex = 42,
		})
		local grad = btn:FindFirstChildOfClass("UIGradient") :: UIGradient
		return btn, grad
	end

	local tabTrails, gradTrails = makeTabBtn("Trails", 14, 148)
	local tabBars, gradBars = makeTabBtn("Training Bars", 172, 166)
	local tabPlot, gradPlot = makeTabBtn("Plot Slots", 348, 158)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -28, 1, -118)
	scroll.Position = UDim2.fromOffset(14, 106)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ZIndex = 41
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.Parent = scroll

	local function setTabActive(grad: UIGradient, isActive: boolean)
		if isActive then
			grad.Color = ColorSequence.new(UIStyle.Colors.BlueA, UIStyle.Colors.BlueB)
		else
			grad.Color = ColorSequence.new(UIStyle.Colors.GrayA, UIStyle.Colors.GrayB)
		end
	end

	local function notifyIfError(res: any, fallback: string): boolean
		if res and res.ok then
			return false
		end
		ClientState.Notify((res and res.error) or fallback, Color3.fromRGB(255, 95, 95))
		return true
	end

	local function render()
		setTabActive(gradTrails, activeTab == "Trails")
		setTabActive(gradBars, activeTab == "Bars")
		setTabActive(gradPlot, activeTab == "Plot")

		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then
				ch:Destroy()
			end
		end

		if activeTab == "Trails" then
			local ownedMap = ClientState.Data.OwnedTrails or {}
			local equippedId = ClientState.Data.EquippedTrail or "StarterTrail"
			local money = ClientState.Data.Money or 0
			for _, trail in ipairs(TrailsConfig.List) do
				local isOwned = ownedMap[trail.Id] == true
				local isEquipped = equippedId == trail.Id

				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -10, 0, 62)
				row.BackgroundColor3 = Color3.new(1, 1, 1)
				row.ZIndex = 42
				row.Parent = scroll
				UIStyle.Corner(row, 12)
				UIStyle.Stroke(row, if isEquipped then 3.5 else 2.5, if isEquipped then Color3.fromRGB(115, 255, 115) else UIStyle.Colors.StrokeDark)
				UIStyle.Gradient(row, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

				-- Trail color ribbon preview
				local swatch = Instance.new("Frame")
				swatch.Size = UDim2.fromOffset(48, 48)
				swatch.Position = UDim2.fromOffset(8, 7)
				swatch.BackgroundColor3 = Color3.new(1, 1, 1)
				swatch.ZIndex = 43
				swatch.Parent = row
				UIStyle.Corner(swatch, 10)
				UIStyle.Stroke(swatch, 2)
				UIStyle.Gradient(swatch, trail.ColorA, trail.ColorB, 45)

				UIStyle.Text({
					Parent = row,
					Text = trail.Name,
					Size = UDim2.new(0.54, 0, 0.44, 0),
					Position = UDim2.fromOffset(66, 6),
					Color = trail.ColorA,
					AlignX = Enum.TextXAlignment.Left,
					StrokeThickness = 2.5,
					ZIndex = 43,
				})
				UIStyle.Text({
					Parent = row,
					Text = ("%s Training XP"):format(formatMult(trail.XpMultiplier)),
					Size = UDim2.new(0.54, 0, 0.34, 0),
					Position = UDim2.fromOffset(66, 34),
					Color = Color3.fromRGB(120, 235, 255),
					AlignX = Enum.TextXAlignment.Left,
					StrokeThickness = 2,
					ZIndex = 43,
				})

				local btnText: string
				local topCol: Color3
				local botCol: Color3
				if isEquipped then
					btnText = "EQUIPPED"
					topCol = UIStyle.Colors.GrayA
					botCol = UIStyle.Colors.GrayB
				elseif isOwned then
					btnText = "EQUIP"
					topCol = UIStyle.Colors.BlueA
					botCol = UIStyle.Colors.BlueB
				elseif money >= trail.Price then
					btnText = "$" .. NumberFormat.Format(trail.Price)
					topCol = UIStyle.Colors.GreenA
					botCol = UIStyle.Colors.GreenB
				else
					btnText = "$" .. NumberFormat.Format(trail.Price)
					topCol = UIStyle.Colors.RedA
					botCol = UIStyle.Colors.RedB
				end

				local actionBtn = UIStyle.GlossButton({
					Parent = row,
					Text = btnText,
					Size = UDim2.new(0.25, 0, 0.72, 0),
					Position = UDim2.new(0.73, 0, 0.14, 0),
					TopColor = topCol,
					BottomColor = botCol,
					Corner = 10,
					Stroke = 2.5,
					ZIndex = 43,
				})
				actionBtn.MouseButton1Click:Connect(function()
					if isEquipped then
						return
					end
					if isOwned then
						local res = ShopEquipTrail:InvokeServer(trail.Id)
						notifyIfError(res, "Could not equip trail")
					else
						local res = ShopBuyTrail:InvokeServer(trail.Id)
						notifyIfError(res, "Purchase failed")
					end
				end)
			end
		elseif activeTab == "Bars" then
			local owned = ClientState.Data.OwnedBar or 1
			for idx, stand in ipairs(StandsConfig.List) do
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -10, 0, 52)
				row.BackgroundColor3 = Color3.new(1, 1, 1)
				row.ZIndex = 42
				row.Parent = scroll
				UIStyle.Corner(row, 12)
				UIStyle.Stroke(row, 2.5)
				UIStyle.Gradient(row, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

				UIStyle.Text({
					Parent = row,
					Text = ("%s  (+%s XP/rep)"):format(stand.Name, NumberFormat.Format(stand.XpPerRep)),
					Size = UDim2.new(0.68, 0, 0.8, 0),
					Position = UDim2.fromOffset(12, 5),
					AlignX = Enum.TextXAlignment.Left,
					StrokeThickness = 2.5,
					ZIndex = 43,
				})

				local isOwned = owned >= idx
				local buyBtn = UIStyle.GlossButton({
					Parent = row,
					Text = if isOwned then "OWNED" else ("$" .. NumberFormat.Format(stand.Price)),
					Size = UDim2.new(0.25, 0, 0.74, 0),
					Position = UDim2.new(0.73, 0, 0.13, 0),
					TopColor = if isOwned then UIStyle.Colors.GrayA else UIStyle.Colors.GreenA,
					BottomColor = if isOwned then UIStyle.Colors.GrayB else UIStyle.Colors.GreenB,
					Corner = 10,
					Stroke = 2.5,
					ZIndex = 43,
				})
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
			row.Size = UDim2.new(1, -10, 0, 82)
			row.BackgroundColor3 = Color3.new(1, 1, 1)
			row.ZIndex = 42
			row.Parent = scroll
			UIStyle.Corner(row, 12)
			UIStyle.Stroke(row, 2.5)
			UIStyle.Gradient(row, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

			UIStyle.Text({
				Parent = row,
				Text = if nextUpg then ("Upgrade Plot to %d Pet Slots"):format(nextUpg.Slots) else "Plot Slots Maxed!",
				Size = UDim2.new(0.64, 0, 0.78, 0),
				Position = UDim2.fromOffset(14, 9),
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2.5,
				ZIndex = 43,
			})

			local buyBtn = UIStyle.GlossButton({
				Parent = row,
				Text = if nextUpg then ("$" .. NumberFormat.Format(nextUpg.Price)) else "MAX",
				Size = UDim2.new(0.28, 0, 0.68, 0),
				Position = UDim2.new(0.7, 0, 0.16, 0),
				TopColor = if nextUpg then UIStyle.Colors.GreenA else UIStyle.Colors.GrayA,
				BottomColor = if nextUpg then UIStyle.Colors.GreenB else UIStyle.Colors.GrayB,
				Corner = 10,
				Stroke = 2.5,
				ZIndex = 43,
			})
			buyBtn.MouseButton1Click:Connect(function()
				if nextUpg == nil then
					return
				end
				local res = PlotUpgradeFence:InvokeServer()
				notifyIfError(res, "Upgrade failed")
			end)
		end
	end

	tabTrails.MouseButton1Click:Connect(function()
		activeTab = "Trails"
		render()
	end)
	tabBars.MouseButton1Click:Connect(function()
		activeTab = "Bars"
		render()
	end)
	tabPlot.MouseButton1Click:Connect(function()
		activeTab = "Plot"
		render()
	end)
	ClientState.OnChanged(function()
		if panel.Visible then
			render()
		end
	end)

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

	return function(forceTab: string?)
		if forceTab then
			activeTab = forceTab
			panel.Visible = true
			render()
			return
		end
		panel.Visible = not panel.Visible
		if panel.Visible then
			render()
		end
	end
end

return ShopController
