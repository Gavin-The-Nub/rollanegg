--!strict
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local IconImages = require(Config:WaitForChild("IconImages"))
local MonetizationConfig = require(Config:WaitForChild("MonetizationConfig"))
local AurasConfig = require(Config:WaitForChild("AurasConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local ShopBuyAura = Remotes:WaitForChild("Shop_BuyAura") :: RemoteFunction
local ShopEquipAura = Remotes:WaitForChild("Shop_EquipAura") :: RemoteFunction

local ShopController = {}

local function formatMult(mult: number): string
	if mult >= 100 then
		return string.format("%dx", math.floor(mult + 0.5))
	end
	local s = string.format("%.2f", mult):gsub("0+$", ""):gsub("%.$", "")
	return s .. "x"
end

local function addDiagonalGloss(parent: Frame, stripeCount: number, transparency: number)
	for i = 1, stripeCount do
		local stripe = Instance.new("Frame")
		stripe.Size = UDim2.new(0.24, 0, 2.4, 0)
		stripe.Position = UDim2.fromScale((i - 1) * 0.36 - 0.1, -0.7)
		stripe.Rotation = 22
		stripe.BackgroundColor3 = Color3.new(1, 1, 1)
		stripe.BackgroundTransparency = transparency
		stripe.BorderSizePixel = 0
		stripe.ZIndex = parent.ZIndex + 1
		stripe.Parent = parent
	end
end

local function createSectionDivider(parent: Instance, titleText: string, layoutOrder: number, zIndex: number): Frame
	local wrap = Instance.new("Frame")
	wrap.Name = "Section_" .. titleText
	wrap.Size = UDim2.new(1, -8, 0, 34)
	wrap.BackgroundTransparency = 1
	wrap.LayoutOrder = layoutOrder
	wrap.ZIndex = zIndex
	wrap.Parent = parent

	local line = Instance.new("Frame")
	line.Size = UDim2.new(1, -12, 0, 2)
	line.Position = UDim2.fromScale(0.5, 0.5)
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.BackgroundColor3 = Color3.fromRGB(58, 66, 88)
	line.BorderSizePixel = 0
	line.ZIndex = zIndex
	line.Parent = wrap

	local pill = Instance.new("Frame")
	pill.Size = UDim2.fromOffset(186, 28)
	pill.Position = UDim2.fromScale(0.5, 0.5)
	pill.AnchorPoint = Vector2.new(0.5, 0.5)
	pill.BackgroundColor3 = Color3.fromRGB(36, 42, 58)
	pill.ZIndex = zIndex + 1
	pill.Parent = wrap
	UIStyle.Corner(pill, 14)
	UIStyle.Stroke(pill, 2.5, UIStyle.Colors.StrokeDark)

	UIStyle.Text({
		Parent = pill,
		Text = titleText,
		Size = UDim2.fromScale(0.88, 0.78),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 2.5,
		ZIndex = zIndex + 2,
	})

	return wrap
end

local function applyValueBadge(parent: Frame, badgeText: string, zIndex: number)
	local badge = Instance.new("Frame")
	badge.Name = "ValueBadge"
	badge.Size = UDim2.fromOffset(124, 24)
	badge.Position = UDim2.new(0.5, 0, 0, 6)
	badge.AnchorPoint = Vector2.new(0.5, 0)
	badge.BackgroundColor3 = Color3.new(1, 1, 1)
	badge.ZIndex = zIndex
	badge.Parent = parent
	UIStyle.Corner(badge, 12)
	UIStyle.Stroke(badge, 2.5, UIStyle.Colors.StrokeDark)

	local grad = Instance.new("UIGradient")
	if badgeText == "Most Value" then
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 95, 110)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 220, 75)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(95, 240, 155)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 185, 255)),
		})
	elseif badgeText == "Great Value" then
		grad.Color = ColorSequence.new(Color3.fromRGB(255, 205, 72), Color3.fromRGB(245, 132, 24))
	else
		grad.Color = ColorSequence.new(Color3.fromRGB(108, 212, 255), Color3.fromRGB(38, 138, 242))
	end
	grad.Rotation = 0
	grad.Parent = badge

	UIStyle.Text({
		Parent = badge,
		Text = badgeText,
		Size = UDim2.fromScale(0.9, 0.78),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 2.2,
		ZIndex = zIndex + 1,
	})
end

local function buildGamepassShopModal(rootGui: ScreenGui): (Frame, () -> ())
	local localPlayer = Players.LocalPlayer

	local panel = Instance.new("Frame")
	panel.Name = "GamepassShopModal"
	panel.Size = UDim2.fromOffset(660, 470)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.BackgroundColor3 = Color3.new(1, 1, 1)
	panel.Visible = false
	panel.ZIndex = 40
	panel.Parent = rootGui
	UIStyle.Corner(panel, 18)
	UIStyle.Stroke(panel, 4.5)
	UIStyle.Gradient(panel, Color3.fromRGB(24, 28, 42), Color3.fromRGB(15, 18, 28), 90)

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, -16, 0, 50)
	header.Position = UDim2.fromOffset(8, 8)
	header.BackgroundColor3 = Color3.new(1, 1, 1)
	header.ClipsDescendants = true
	header.ZIndex = 41
	header.Parent = panel
	UIStyle.Corner(header, 12)
	UIStyle.Stroke(header, 3)
	UIStyle.Gradient(header, Color3.fromRGB(116, 76, 255), Color3.fromRGB(82, 50, 210), 90)
	UIStyle.AddStuds(header, {
		Corner = 12,
		Transparency = 0.6,
		ZIndex = 41,
	})
	addDiagonalGloss(header, 4, 0.91)

	UIStyle.Text({
		Parent = header,
		Text = "Shop",
		Size = UDim2.new(0.6, 0, 0.82, 0),
		Position = UDim2.fromOffset(16, 4),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3.5,
		ZIndex = 43,
	})

	local closeBtn = UIStyle.GlossButton({
		Parent = header,
		Text = "",
		Size = UDim2.fromOffset(38, 36),
		Position = UDim2.new(1, -6, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 9,
		Stroke = 3,
		ZIndex = 44,
	})
	local closeIcon = Instance.new("ImageLabel")
	closeIcon.Size = UDim2.fromScale(0.62, 0.62)
	closeIcon.Position = UDim2.fromScale(0.5, 0.5)
	closeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	closeIcon.BackgroundTransparency = 1
	closeIcon.Image = IconImages.Close
	closeIcon.ScaleType = Enum.ScaleType.Fit
	closeIcon.ZIndex = 45
	closeIcon.Parent = closeBtn

	closeBtn.MouseButton1Click:Connect(function()
		panel.Visible = false
	end)

	panel:GetPropertyChangedSignal("Visible"):Connect(function()
		if panel.Visible then
			for _, child in ipairs(rootGui:GetChildren()) do
				if child ~= panel and child:IsA("Frame") and string.sub(child.Name, -5) == "Modal" then
					child.Visible = false
				end
			end
		end
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -74)
	scroll.Position = UDim2.fromOffset(12, 64)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.ScrollBarThickness = 6
	scroll.ScrollBarImageColor3 = Color3.fromRGB(116, 76, 255)
	scroll.BorderSizePixel = 0
	scroll.ZIndex = 41
	scroll.Parent = panel

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.Padding = UDim.new(0, 10)
	listLayout.Parent = scroll

	local scrollPad = Instance.new("UIPadding")
	scrollPad.PaddingTop = UDim.new(0, 2)
	scrollPad.PaddingBottom = UDim.new(0, 12)
	scrollPad.Parent = scroll

	local livePrices: { [string]: number } = {}
	local refreshGamepassButtons: { () -> () } = {}

	-- Section 1: Gamepasses (2-column wide cards)
	createSectionDivider(scroll, "Gamepasses", 1, 42)

	local passGridFrame = Instance.new("Frame")
	passGridFrame.Name = "GamepassesGrid"
	passGridFrame.Size = UDim2.new(1, -8, 0, 0)
	passGridFrame.AutomaticSize = Enum.AutomaticSize.Y
	passGridFrame.BackgroundTransparency = 1
	passGridFrame.LayoutOrder = 2
	passGridFrame.ZIndex = 42
	passGridFrame.Parent = scroll

	local passGrid = Instance.new("UIGridLayout")
	passGrid.CellSize = UDim2.fromOffset(304, 140)
	passGrid.CellPadding = UDim2.fromOffset(14, 14)
	passGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	passGrid.SortOrder = Enum.SortOrder.LayoutOrder
	passGrid.Parent = passGridFrame

	for idx, pass in ipairs(MonetizationConfig.GamePasses) do
		local card = Instance.new("Frame")
		card.Name = "Pass_" .. pass.Key
		card.BackgroundColor3 = Color3.new(1, 1, 1)
		card.ClipsDescendants = true
		card.LayoutOrder = idx
		card.ZIndex = 42
		card.Parent = passGridFrame
		UIStyle.Corner(card, 14)
		UIStyle.Stroke(card, 3, UIStyle.Colors.StrokeDark)
		UIStyle.Gradient(card, pass.TopColor, pass.BottomColor, 90)
		addDiagonalGloss(card, 3, 0.90)

		UIStyle.Text({
			Parent = card,
			Text = pass.DisplayName,
			Size = UDim2.new(0.9, 0, 0, 30),
			Position = UDim2.fromOffset(14, 8),
			AlignX = Enum.TextXAlignment.Left,
			StrokeThickness = 3,
			ZIndex = 44,
		})

		local iconShadow = Instance.new("ImageLabel")
		iconShadow.Size = UDim2.fromOffset(78, 78)
		iconShadow.Position = UDim2.fromOffset(18, 48)
		iconShadow.BackgroundTransparency = 1
		iconShadow.Image = IconImages[pass.IconKey] or IconImages.Shop
		iconShadow.ImageColor3 = Color3.new(0, 0, 0)
		iconShadow.ImageTransparency = 0.65
		iconShadow.ScaleType = Enum.ScaleType.Fit
		iconShadow.ZIndex = 44
		iconShadow.Parent = card

		local icon = Instance.new("ImageLabel")
		icon.Size = UDim2.fromOffset(78, 78)
		icon.Position = UDim2.fromOffset(15, 45)
		icon.BackgroundTransparency = 1
		icon.Image = IconImages[pass.IconKey] or IconImages.Shop
		icon.ScaleType = Enum.ScaleType.Fit
		icon.ZIndex = 45
		icon.Parent = card

		local desc = UIStyle.Text({
			Parent = card,
			Text = pass.Description,
			Size = UDim2.new(1, -112, 0, 44),
			Position = UDim2.fromOffset(102, 42),
			AlignX = Enum.TextXAlignment.Left,
			StrokeThickness = 2.2,
			ZIndex = 44,
		})
		desc.TextWrapped = true

		local buyBtn = UIStyle.GlossButton({
			Parent = card,
			Text = ("R$ %d"):format(pass.PriceRobux),
			Size = UDim2.new(1, -112, 0, 38),
			Position = UDim2.fromOffset(102, 92),
			TopColor = UIStyle.Colors.GreenA,
			BottomColor = UIStyle.Colors.GreenB,
			Corner = 10,
			Stroke = 2.5,
			ZIndex = 45,
		})
		buyBtn.ClipsDescendants = true
		UIStyle.AddStuds(buyBtn, {
			Corner = 10,
			Transparency = 0.6,
			ZIndex = 45,
		})

		local function isOwned(): boolean
			local val = localPlayer:GetAttribute(pass.Attr)
			return typeof(val) == "number" and val >= pass.Value
		end

		local function updatePassBtn()
			if isOwned() then
				buyBtn.Text = "OWNED"
				local grad = buyBtn:FindFirstChildOfClass("UIGradient")
				if grad then
					grad.Color = ColorSequence.new(UIStyle.Colors.GrayA, UIStyle.Colors.GrayB)
				end
				buyBtn:SetAttribute("BounceDisabled", true)
			else
				local price = livePrices[pass.Key] or pass.PriceRobux
				buyBtn.Text = ("R$ %d"):format(price)
				local grad = buyBtn:FindFirstChildOfClass("UIGradient")
				if grad then
					grad.Color = ColorSequence.new(UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
				end
				buyBtn:SetAttribute("BounceDisabled", false)
			end
		end

		table.insert(refreshGamepassButtons, updatePassBtn)
		localPlayer:GetAttributeChangedSignal(pass.Attr):Connect(updatePassBtn)

		if pass.Id > 0 then
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfoAsync(pass.Id, Enum.InfoType.GamePass)
				end)
				if ok and typeof(info) == "table" and typeof(info.PriceInRobux) == "number" and info.PriceInRobux > 0 then
					livePrices[pass.Key] = info.PriceInRobux
					updatePassBtn()
				end
			end)
		end

		buyBtn.MouseButton1Click:Connect(function()
			if isOwned() then
				return
			end
			if pass.Id <= 0 then
				ClientState.Notify("GamePass ID not configured yet!", Color3.fromRGB(255, 195, 75))
				return
			end
			local ok, err = pcall(function()
				MarketplaceService:PromptGamePassPurchase(localPlayer, pass.Id)
			end)
			if not ok then
				ClientState.Notify("Purchase unavailable: " .. tostring(err), Color3.fromRGB(255, 95, 95))
			end
		end)

		updatePassBtn()
	end

	-- Collect & sort Developer Products into Lucky Throws and Boosts
	local luckyProducts: { MonetizationConfig.DevProductEntry } = {}
	local boostProducts: { MonetizationConfig.DevProductEntry } = {}
	for _, prod in pairs(MonetizationConfig.DeveloperProducts) do
		if prod.Kind == "LuckyThrow" then
			table.insert(luckyProducts, prod)
		elseif prod.Kind == "Boost" then
			table.insert(boostProducts, prod)
		end
	end
	table.sort(luckyProducts, function(a, b)
		return (a.Order or 0) < (b.Order or 0)
	end)
	table.sort(boostProducts, function(a, b)
		return (a.Order or 0) < (b.Order or 0)
	end)

	local function buildProductSection(title: string, items: { MonetizationConfig.DevProductEntry }, baseOrder: number)
		if #items == 0 then
			return
		end
		createSectionDivider(scroll, title, baseOrder, 42)

		local gridFrame = Instance.new("Frame")
		gridFrame.Name = "Grid_" .. title
		gridFrame.Size = UDim2.new(1, -8, 0, 0)
		gridFrame.AutomaticSize = Enum.AutomaticSize.Y
		gridFrame.BackgroundTransparency = 1
		gridFrame.LayoutOrder = baseOrder + 1
		gridFrame.ZIndex = 42
		gridFrame.Parent = scroll

		local cols = math.min(3, #items)
		local cellW = if cols <= 2 then 240 else 196
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.fromOffset(cellW, 184)
		grid.CellPadding = UDim2.fromOffset(14, 14)
		grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = gridFrame

		for idx, prod in ipairs(items) do
			local card = Instance.new("Frame")
			card.Name = "Prod_" .. prod.Key
			card.BackgroundColor3 = Color3.new(1, 1, 1)
			card.ClipsDescendants = true
			card.LayoutOrder = idx
			card.ZIndex = 42
			card.Parent = gridFrame
			UIStyle.Corner(card, 14)
			UIStyle.Stroke(card, 3, UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(card, prod.TopColor, prod.BottomColor, 90)
			addDiagonalGloss(card, 3, 0.90)

			if prod.BadgeText and prod.BadgeText ~= "" then
				applyValueBadge(card, prod.BadgeText, 45)
			end

			local iconTop = if prod.BadgeText then 34 else 16
			local icon = Instance.new("ImageLabel")
			icon.Size = UDim2.fromOffset(66, 66)
			icon.Position = UDim2.new(0.5, 0, 0, iconTop)
			icon.AnchorPoint = Vector2.new(0.5, 0)
			icon.BackgroundTransparency = 1
			icon.Image = IconImages[prod.IconKey] or IconImages.Shop
			icon.ScaleType = Enum.ScaleType.Fit
			icon.ZIndex = 44
			icon.Parent = card

			UIStyle.Text({
				Parent = card,
				Text = prod.DisplayName,
				Size = UDim2.new(0.9, 0, 0, 24),
				Position = UDim2.new(0.5, 0, 0, 102),
				AnchorPoint = Vector2.new(0.5, 0),
				StrokeThickness = 2.5,
				ZIndex = 44,
			})

			UIStyle.Text({
				Parent = card,
				Text = prod.Subtitle,
				Size = UDim2.new(0.9, 0, 0, 18),
				Position = UDim2.new(0.5, 0, 0, 124),
				AnchorPoint = Vector2.new(0.5, 0),
				Color = Color3.fromRGB(235, 245, 255),
				StrokeThickness = 2,
				ZIndex = 44,
			})

			local buyBtn = UIStyle.GlossButton({
				Parent = card,
				Text = ("R$ %d"):format(prod.PriceRobux),
				Size = UDim2.new(1, -20, 0, 34),
				Position = UDim2.new(0.5, 0, 1, -8),
				AnchorPoint = Vector2.new(0.5, 1),
				TopColor = UIStyle.Colors.GreenA,
				BottomColor = UIStyle.Colors.GreenB,
				Corner = 10,
				Stroke = 2.5,
				ZIndex = 45,
			})
			buyBtn.ClipsDescendants = true
			UIStyle.AddStuds(buyBtn, {
				Corner = 10,
				Transparency = 0.6,
				ZIndex = 45,
			})

			if prod.Id > 0 then
				task.spawn(function()
					local ok, info = pcall(function()
						return MarketplaceService:GetProductInfoAsync(prod.Id, Enum.InfoType.Product)
					end)
					if ok and typeof(info) == "table" and typeof(info.PriceInRobux) == "number" and info.PriceInRobux > 0 then
						buyBtn.Text = ("R$ %d"):format(info.PriceInRobux)
					end
				end)
			end

			buyBtn.MouseButton1Click:Connect(function()
				if prod.Id <= 0 then
					ClientState.Notify("Product ID not configured yet!", Color3.fromRGB(255, 195, 75))
					return
				end
				local ok, err = pcall(function()
					MarketplaceService:PromptProductPurchase(localPlayer, prod.Id)
				end)
				if not ok then
					ClientState.Notify("Purchase unavailable: " .. tostring(err), Color3.fromRGB(255, 95, 95))
				end
			end)
		end
	end

	buildProductSection("Lucky Throws", luckyProducts, 3)
	buildProductSection("Boosts", boostProducts, 5)

	local function refreshAll()
		for _, fn in ipairs(refreshGamepassButtons) do
			fn()
		end
	end

	return panel, refreshAll
end

function ShopController.Init(rootGui: ScreenGui): (string?) -> ()
	local gamepassPanel, refreshGamepassShop = buildGamepassShopModal(rootGui)
	local panel, header = UIStyle.ModalPanel(rootGui, "ShopModal", 520, 420, "AURA SHOP")
	header.ClipsDescendants = true
	UIStyle.AddStuds(header, {
		Corner = 12,
		Transparency = 0.6,
		ZIndex = 41,
	})

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -28, 1, -76)
	scroll.Position = UDim2.fromOffset(14, 64)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ZIndex = 41
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.Parent = scroll

	local function notifyIfError(res: any, fallback: string): boolean
		if res and res.ok then
			return false
		end
		ClientState.Notify((res and res.error) or fallback, Color3.fromRGB(255, 95, 95))
		return true
	end

	local function renderAuras()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then
				ch:Destroy()
			end
		end

		local ownedMap = ClientState.Data.OwnedAuras or {}
		local equippedId = ClientState.Data.EquippedAura or "StarterAura"
		local money = ClientState.Data.Money or 0
		for _, aura in ipairs(AurasConfig.List) do
			local isOwned = ownedMap[aura.Id] == true
			local isEquipped = equippedId == aura.Id

			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -10, 0, 62)
			row.BackgroundColor3 = Color3.new(1, 1, 1)
			row.ZIndex = 42
			row.Parent = scroll
			UIStyle.Corner(row, 12)
			UIStyle.Stroke(row, if isEquipped then 3.5 else 2.5, if isEquipped then Color3.fromRGB(115, 255, 115) else UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(row, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

			-- Aura color preview
			local swatch = Instance.new("Frame")
			swatch.Size = UDim2.fromOffset(48, 48)
			swatch.Position = UDim2.fromOffset(8, 7)
			swatch.BackgroundColor3 = Color3.new(1, 1, 1)
			swatch.ZIndex = 43
			swatch.Parent = row
			UIStyle.Corner(swatch, 10)
			UIStyle.Stroke(swatch, 2)
			UIStyle.Gradient(swatch, aura.ColorA, aura.ColorB, 45)

			UIStyle.Text({
				Parent = row,
				Text = aura.Name,
				Size = UDim2.new(0.54, 0, 0.44, 0),
				Position = UDim2.fromOffset(66, 6),
				Color = aura.ColorA,
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2.5,
				ZIndex = 43,
			})
			UIStyle.Text({
				Parent = row,
				Text = ("%s Training XP"):format(formatMult(aura.XpMultiplier)),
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
			elseif money >= aura.Price then
				btnText = "$" .. NumberFormat.Format(aura.Price)
				topCol = UIStyle.Colors.GreenA
				botCol = UIStyle.Colors.GreenB
			else
				btnText = "$" .. NumberFormat.Format(aura.Price)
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
			actionBtn.ClipsDescendants = true
			UIStyle.AddStuds(actionBtn, {
				Corner = 10,
				Transparency = 0.6,
				ZIndex = 43,
			})
			actionBtn.MouseButton1Click:Connect(function()
				if isEquipped then
					return
				end
				if isOwned then
					local res = ShopEquipAura:InvokeServer(aura.Id)
					notifyIfError(res, "Could not equip aura")
				else
					local res = ShopBuyAura:InvokeServer(aura.Id)
					notifyIfError(res, "Purchase failed")
				end
			end)
		end
	end

	ClientState.OnChanged(function()
		if panel.Visible then
			renderAuras()
		end
	end)

	task.spawn(function()
		local shopModel = Workspace:WaitForChild("Shop", 10)
		if shopModel then
			UIStyle.BindStallZone(shopModel, panel, renderAuras, function()
				return ClientState.HudVisible
			end)
		end
	end)

	return function(forceTab: string?)
		if forceTab == "Auras" or forceTab == "Trails" then
			panel.Visible = not panel.Visible
			if panel.Visible then
				renderAuras()
			end
			return
		end
		gamepassPanel.Visible = not gamepassPanel.Visible
		if gamepassPanel.Visible then
			refreshGamepassShop()
		end
	end
end

return ShopController
