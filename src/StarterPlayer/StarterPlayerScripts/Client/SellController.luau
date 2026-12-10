--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local IconImages = require(Config:WaitForChild("IconImages"))
local Boosts = require(Shared:WaitForChild("Boosts"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local PlotSellPet = Remotes:WaitForChild("Plot_SellPet") :: RemoteFunction

local SellController = {}

local function getSellAllRemote(): RemoteFunction?
	local existing = Remotes:FindFirstChild("Plot_SellAll") or Remotes:WaitForChild("Plot_SellAll", 10)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end
	return nil
end

local function getPetSellValue(pet: any, cashMult: number?): number
	local sellMult = if GameConfig.Economy and GameConfig.Economy.SellMultiplier then GameConfig.Economy.SellMultiplier else 20
	local baseVal = math.max(5, math.floor((pet.finalIncome or 0) * sellMult))
	return math.floor(baseVal * (cashMult or 1))
end

local function notifyIfError(res: any, fallback: string): boolean
	if res and res.ok then
		return false
	end
	ClientState.Notify((res and res.error) or fallback, Color3.fromRGB(255, 95, 95))
	return true
end

function SellController.Init(rootGui: ScreenGui): () -> ()
	local panel = UIStyle.ModalPanel(
		rootGui,
		"SellModal",
		540,
		450,
		"Sell Animals",
		{ UIStyle.Colors.RedA, UIStyle.Colors.RedB }
	)

	-- Summary box: BACKPACK VALUE + SELL ALL button
	local summary = Instance.new("Frame")
	summary.Name = "Summary"
	summary.Size = UDim2.new(1, -28, 0, 74)
	summary.Position = UDim2.fromOffset(14, 66)
	summary.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
	summary.ZIndex = 41
	summary.Parent = panel
	UIStyle.Corner(summary, 12)
	UIStyle.Stroke(summary, 3, UIStyle.Colors.StrokeDark)

	UIStyle.Text({
		Parent = summary,
		Text = "BACKPACK VALUE",
		Size = UDim2.new(0.5, 0, 0.3, 0),
		Position = UDim2.fromOffset(14, 8),
		Color = Color3.fromRGB(205, 210, 225),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2,
		ZIndex = 42,
	})

	local cashIcon = Instance.new("ImageLabel")
	cashIcon.Name = "CashIcon"
	cashIcon.Size = UDim2.fromOffset(32, 32)
	cashIcon.Position = UDim2.fromOffset(14, 34)
	cashIcon.BackgroundTransparency = 1
	cashIcon.Image = IconImages.Cash
	cashIcon.ScaleType = Enum.ScaleType.Fit
	cashIcon.ZIndex = 42
	cashIcon.Parent = summary

	local totalLbl = UIStyle.Text({
		Parent = summary,
		Text = "$0",
		Size = UDim2.new(0.42, -52, 0.46, 0),
		Position = UDim2.fromOffset(52, 31),
		Color = UIStyle.Colors.MoneyText,
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3,
		ZIndex = 42,
	})

	local sellAllBtn = UIStyle.GlossButton({
		Parent = summary,
		Text = "SELL ALL",
		Size = UDim2.new(0.44, 0, 0.72, 0),
		Position = UDim2.new(1, -12, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.GreenA,
		BottomColor = UIStyle.Colors.GreenB,
		Corner = 10,
		Stroke = 3,
		ZIndex = 43,
	})
	sellAllBtn.RichText = true
	local sellAllGrad = sellAllBtn:FindFirstChildOfClass("UIGradient")

	local backpackLbl = UIStyle.Text({
		Parent = panel,
		Text = "BACKPACK  0",
		Size = UDim2.new(1, -28, 0, 24),
		Position = UDim2.fromOffset(16, 148),
		Color = Color3.new(1, 1, 1),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 42,
	})
	backpackLbl.RichText = true

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -28, 1, -190)
	scroll.Position = UDim2.fromOffset(14, 176)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ZIndex = 41
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local emptyLbl = UIStyle.Text({
		Parent = panel,
		Text = "NO PETS IN BACKPACK",
		Size = UDim2.new(0.85, 0, 0, 36),
		Position = UDim2.fromScale(0.5, 0.64),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Color = Color3.fromRGB(200, 205, 220),
		StrokeThickness = 3,
		ZIndex = 42,
	})
	emptyLbl.Visible = false

	-- Sell All confirmation overlay
	local confirmOverlay = Instance.new("TextButton")
	confirmOverlay.Name = "SellAllConfirm"
	confirmOverlay.Text = ""
	confirmOverlay.AutoButtonColor = false
	confirmOverlay.Size = UDim2.fromScale(1, 1)
	confirmOverlay.BackgroundColor3 = Color3.new(0, 0, 0)
	confirmOverlay.BackgroundTransparency = 0.45
	confirmOverlay.ZIndex = 50
	confirmOverlay.Visible = false
	confirmOverlay.Parent = panel
	UIStyle.Corner(confirmOverlay, 18)

	local confirmBox = Instance.new("Frame")
	confirmBox.Size = UDim2.fromOffset(360, 170)
	confirmBox.Position = UDim2.fromScale(0.5, 0.5)
	confirmBox.AnchorPoint = Vector2.new(0.5, 0.5)
	confirmBox.BackgroundColor3 = Color3.new(1, 1, 1)
	confirmBox.ZIndex = 51
	confirmBox.Parent = confirmOverlay
	UIStyle.Corner(confirmBox, 14)
	UIStyle.Stroke(confirmBox, 4)
	UIStyle.Gradient(confirmBox, UIStyle.Colors.PanelA, UIStyle.Colors.PanelB, 90)

	local confirmText = UIStyle.Text({
		Parent = confirmBox,
		Text = "Sell all pets?",
		Size = UDim2.new(1, -24, 0, 68),
		Position = UDim2.fromOffset(12, 16),
		StrokeThickness = 3,
		ZIndex = 52,
	})
	confirmText.RichText = true
	confirmText.TextWrapped = true

	local yesBtn = UIStyle.GlossButton({
		Parent = confirmBox,
		Text = "YES",
		Size = UDim2.new(0.42, 0, 0, 48),
		Position = UDim2.fromScale(0.26, 0.74),
		AnchorPoint = Vector2.new(0.5, 0.5),
		TopColor = UIStyle.Colors.GreenA,
		BottomColor = UIStyle.Colors.GreenB,
		Corner = 10,
		Stroke = 3,
		ZIndex = 52,
	})

	local noBtn = UIStyle.GlossButton({
		Parent = confirmBox,
		Text = "NO",
		Size = UDim2.new(0.42, 0, 0, 48),
		Position = UDim2.fromScale(0.74, 0.74),
		AnchorPoint = Vector2.new(0.5, 0.5),
		TopColor = UIStyle.Colors.GrayA,
		BottomColor = UIStyle.Colors.GrayB,
		Corner = 10,
		Stroke = 3,
		ZIndex = 52,
	})

	local isBusy = false
	local backpackCount = 0
	local backpackTotal = 0

	local function render()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then
				ch:Destroy()
			end
		end

		local placedByUid: { [string]: boolean } = {}
		for _, uid in pairs(ClientState.Data.PlacedPets or {}) do
			placedByUid[uid] = true
		end

		local cashMult = Boosts.GetPlayerCashMultiplier(Players.LocalPlayer, ClientState.Data, ClientState.GetServerNow())
		local list = {}
		local totalValue = 0
		for uid, pet in pairs(ClientState.Data.PetInventory or {}) do
			if not placedByUid[uid] then
				local price = getPetSellValue(pet, cashMult)
				totalValue += price
				table.insert(list, { uid = uid, pet = pet, price = price })
			end
		end

		table.sort(list, function(a, b)
			if a.price == b.price then
				return a.uid < b.uid
			end
			return a.price > b.price
		end)

		backpackCount = #list
		backpackTotal = totalValue

		totalLbl.Text = "$" .. NumberFormat.Format(totalValue)
		backpackLbl.Text = ('BACKPACK  <font color="#FFD84A">%d</font>'):format(backpackCount)
		emptyLbl.Visible = backpackCount == 0
		if backpackCount == 0 then
			confirmOverlay.Visible = false
		end

		if backpackCount > 0 then
			sellAllBtn.Text = ('SELL ALL  <font color="#FFF3A0">(%d)</font>'):format(backpackCount)
			if sellAllGrad then
				sellAllGrad.Color = ColorSequence.new(UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
			end
		else
			sellAllBtn.Text = "SELL ALL"
			if sellAllGrad then
				sellAllGrad.Color = ColorSequence.new(UIStyle.Colors.GrayA, UIStyle.Colors.GrayB)
			end
		end

		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		for idx, item in ipairs(list) do
			local rar = RarityConfig.Get(item.pet.rarity)
			local row = Instance.new("Frame")
			row.LayoutOrder = idx
			row.Size = UDim2.new(1, -10, 0, 68)
			row.BackgroundColor3 = Color3.new(1, 1, 1)
			row.ZIndex = 42
			row.Parent = scroll
			UIStyle.Corner(row, 12)
			UIStyle.Stroke(row, 2.5, UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(row, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

			-- Rarity-tinted preview square + 3D pet viewport
			local previewBox = Instance.new("Frame")
			previewBox.Size = UDim2.fromOffset(54, 54)
			previewBox.Position = UDim2.fromOffset(8, 7)
			previewBox.BackgroundColor3 = Color3.new(1, 1, 1)
			previewBox.ZIndex = 43
			previewBox.Parent = row
			UIStyle.Corner(previewBox, 10)
			UIStyle.Stroke(previewBox, 2, UIStyle.Colors.StrokeDark)
			local grad = Instance.new("UIGradient")
			grad.Color = rar.Gradient
			grad.Rotation = 90
			grad.Parent = previewBox

			local vp = Instance.new("ViewportFrame")
			vp.Size = UDim2.fromScale(0.92, 0.92)
			vp.Position = UDim2.fromScale(0.5, 0.5)
			vp.AnchorPoint = Vector2.new(0.5, 0.5)
			vp.BackgroundTransparency = 1
			vp.ZIndex = 44
			vp.Parent = previewBox
			if animalsFolder and typeof(item.pet.modelName) == "string" then
				UIStyle.ShowModelInViewport(vp, animalsFolder:FindFirstChild(item.pet.modelName), 25)
			end

			local mutPrefix = if item.pet.mutation and item.pet.mutation ~= "None" then ("[" .. item.pet.mutation .. "] ") else ""
			UIStyle.Text({
				Parent = row,
				Text = mutPrefix .. (item.pet.name or "Pet"),
				Size = UDim2.new(0.52, -74, 0.42, 0),
				Position = UDim2.fromOffset(72, 8),
				Color = rar.Color,
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2.5,
				ZIndex = 43,
			})

			UIStyle.Text({
				Parent = row,
				Text = ("$%s/s"):format(NumberFormat.Format(item.pet.finalIncome or 0)),
				Size = UDim2.new(0.52, -74, 0.34, 0),
				Position = UDim2.fromOffset(72, 36),
				Color = UIStyle.Colors.MoneyText,
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2,
				ZIndex = 43,
			})

			local side = Instance.new("Frame")
			side.Size = UDim2.fromOffset(128, 56)
			side.Position = UDim2.new(1, -10, 0.5, 0)
			side.AnchorPoint = Vector2.new(1, 0.5)
			side.BackgroundTransparency = 1
			side.ZIndex = 43
			side.Parent = row

			UIStyle.Text({
				Parent = side,
				Text = "$" .. NumberFormat.Format(item.price),
				Size = UDim2.fromScale(1, 0.38),
				Position = UDim2.fromScale(0, 0),
				Color = UIStyle.Colors.MoneyText,
				StrokeThickness = 2.5,
				ZIndex = 44,
			})

			local sellBtn = UIStyle.GlossButton({
				Parent = side,
				Text = "SELL",
				Size = UDim2.fromScale(1, 0.56),
				Position = UDim2.fromScale(0, 0.44),
				TopColor = UIStyle.Colors.RedA,
				BottomColor = UIStyle.Colors.RedB,
				Corner = 9,
				Stroke = 2.5,
				ZIndex = 44,
			})
			sellBtn.MouseButton1Click:Connect(function()
				if isBusy then
					return
				end
				isBusy = true
				local res = PlotSellPet:InvokeServer(item.uid)
				isBusy = false
				if not notifyIfError(res, "Could not sell pet") then
					ClientState.Notify(
						("Sold %s for $%s!"):format(item.pet.name or "pet", NumberFormat.Format(res.earned or item.price)),
						Color3.fromRGB(115, 255, 130)
					)
				end
			end)
		end
	end

	sellAllBtn.MouseButton1Click:Connect(function()
		if isBusy then
			return
		end
		if backpackCount <= 0 then
			ClientState.Notify("No pets in your backpack!", Color3.fromRGB(255, 195, 75))
			return
		end
		confirmText.Text = ('Sell <font color="#FFD84A">%d</font> pet%s for <font color="#8CFF3C">$%s</font>?'):format(
			backpackCount,
			if backpackCount == 1 then "" else "s",
			NumberFormat.Format(backpackTotal)
		)
		confirmOverlay.Visible = true
	end)

	noBtn.MouseButton1Click:Connect(function()
		confirmOverlay.Visible = false
	end)

	yesBtn.MouseButton1Click:Connect(function()
		if isBusy then
			return
		end
		isBusy = true
		confirmOverlay.Visible = false
		local sellAllRF = getSellAllRemote()
		if not sellAllRF then
			isBusy = false
			ClientState.Notify("Sell service is still loading, try again.", Color3.fromRGB(255, 95, 95))
			return
		end
		local res = sellAllRF:InvokeServer()
		isBusy = false
		if not notifyIfError(res, "Could not sell backpack") then
			local count = res.count or backpackCount
			local earned = res.earned or backpackTotal
			ClientState.Notify(
				("Sold %d pet%s for $%s!"):format(count, if count == 1 then "" else "s", NumberFormat.Format(earned)),
				Color3.fromRGB(115, 255, 130)
			)
		end
	end)

	panel:GetPropertyChangedSignal("Visible"):Connect(function()
		if not panel.Visible then
			confirmOverlay.Visible = false
		end
	end)

	ClientState.OnChanged(function()
		if panel.Visible then
			render()
		end
	end)

	ClientState.OnRewardsChanged(function()
		if panel.Visible then
			render()
		end
	end)

	task.spawn(function()
		local sellModel = Workspace:FindFirstChild("SellPlace", true)
		if not sellModel then
			local plaza = Workspace:WaitForChild("SummitPlaza", 10)
			if plaza then
				sellModel = plaza:WaitForChild("SellPlace", 10)
			end
		end
		if sellModel then
			UIStyle.BindStallZone(sellModel, panel, render, function()
				return ClientState.HudVisible
			end)
		end
	end)

	return function()
		panel.Visible = not panel.Visible
		if panel.Visible then
			render()
		end
	end
end

return SellController
