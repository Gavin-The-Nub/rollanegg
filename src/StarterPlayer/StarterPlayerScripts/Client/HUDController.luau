--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local AreasConfig = require(Config:WaitForChild("AreasConfig"))
local TrailsConfig = require(Config:WaitForChild("TrailsConfig"))
local IconImages = require(Config:WaitForChild("IconImages"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local PetsConfig = require(Config:WaitForChild("PetsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local SetThrowPowerRF = Remotes:WaitForChild("Player_SetThrowPower") :: RemoteFunction

local HUDController = {}

local function formatMult(mult: number): string
	if mult >= 100 then
		return string.format("%dx", math.floor(mult + 0.5))
	end
	local s = string.format("%.2f", mult):gsub("0+$", ""):gsub("%.$", "")
	return s .. "x"
end

function HUDController.Init(rootGui: ScreenGui, openShopFn: (string?) -> (), openPetsFn: () -> ())
	local hudRoot = Instance.new("Frame")
	hudRoot.Name = "HUDRoot"
	hudRoot.Size = UDim2.fromScale(1, 1)
	hudRoot.BackgroundTransparency = 1
	hudRoot.Parent = rootGui

	ClientState.OnHudVisibilityChanged(function(visible: boolean)
		hudRoot.Visible = visible
	end)

	-- =========================================================================
	-- 1. PET INDEX MODAL (toggled by Left "Index" tile)
	-- =========================================================================
	local indexPanel = UIStyle.ModalPanel(rootGui, "PetIndexModal", 520, 410, "PET INDEX")
	local indexCountLbl = UIStyle.Text({
		Parent = indexPanel,
		Text = "0 / 0 Discovered",
		Size = UDim2.new(1, -24, 0, 26),
		Position = UDim2.fromOffset(12, 62),
		Color = UIStyle.Colors.CyanText,
		StrokeThickness = 2.5,
		ZIndex = 41,
	})

	local indexScroll = Instance.new("ScrollingFrame")
	indexScroll.Size = UDim2.new(1, -24, 1, -104)
	indexScroll.Position = UDim2.fromOffset(12, 94)
	indexScroll.BackgroundTransparency = 1
	indexScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	indexScroll.ScrollBarThickness = 6
	indexScroll.ZIndex = 41
	indexScroll.Parent = indexPanel

	local indexGrid = Instance.new("UIGridLayout")
	indexGrid.CellSize = UDim2.fromOffset(114, 114)
	indexGrid.CellPadding = UDim2.fromOffset(8, 8)
	indexGrid.SortOrder = Enum.SortOrder.LayoutOrder
	indexGrid.Parent = indexScroll

	local function renderIndex()
		for _, ch in ipairs(indexScroll:GetChildren()) do
			if ch:IsA("Frame") then
				ch:Destroy()
			end
		end

		local discovered: { [string]: boolean } = {}
		for k, v in pairs(ClientState.DiscoveredPets or {}) do
			if v then
				discovered[k] = true
			end
		end
		for _, pet in pairs(ClientState.Data.PetInventory or {}) do
			if typeof(pet) == "table" and typeof(pet.petId) == "string" then
				discovered[pet.petId] = true
			end
		end

		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		local total = 0
		local found = 0
		local orderIdx = 0
		for _, area in ipairs(AreasConfig.List) do
			local areaPets = PetsConfig.ByArea[area.Key] or {}
			for _, pet in ipairs(areaPets) do
				total += 1
				orderIdx += 1
				local unlocked = discovered[pet.Id] == true
				if unlocked then
					found += 1
				end

				local rar = RarityConfig.Get(pet.Rarity)
				local card = Instance.new("Frame")
				card.LayoutOrder = orderIdx
				card.BackgroundColor3 = Color3.new(1, 1, 1)
				card.ZIndex = 42
				card.Parent = indexScroll
				UIStyle.Corner(card, 12)
				UIStyle.Stroke(card, 2.5, if unlocked then rar.Color else UIStyle.Colors.StrokeDark)
				UIStyle.Gradient(
					card,
					if unlocked then UIStyle.Colors.CardA else Color3.fromRGB(36, 38, 46),
					if unlocked then UIStyle.Colors.CardB else Color3.fromRGB(24, 26, 32),
					90
				)

				local vp = Instance.new("ViewportFrame")
				vp.Size = UDim2.fromScale(0.76, 0.56)
				vp.Position = UDim2.fromScale(0.5, 0.34)
				vp.AnchorPoint = Vector2.new(0.5, 0.5)
				vp.BackgroundTransparency = 1
				vp.ImageColor3 = if unlocked then Color3.new(1, 1, 1) else Color3.fromRGB(16, 18, 22)
				vp.ZIndex = 43
				vp.Parent = card
				if animalsFolder then
					UIStyle.ShowModelInViewport(vp, animalsFolder:FindFirstChild(pet.ModelName), 25)
				end

				UIStyle.Text({
					Parent = card,
					Text = if unlocked then pet.Name else "???",
					Size = UDim2.fromScale(0.92, 0.2),
					Position = UDim2.fromScale(0.5, 0.72),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Color = if unlocked then rar.Color else Color3.fromRGB(140, 145, 160),
					StrokeThickness = 2,
					ZIndex = 44,
				})
				UIStyle.Text({
					Parent = card,
					Text = if unlocked then ("$" .. NumberFormat.Format(pet.Income) .. "/s") else area.Name,
					Size = UDim2.fromScale(0.9, 0.16),
					Position = UDim2.fromScale(0.5, 0.89),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Color = if unlocked then UIStyle.Colors.MoneyText else Color3.fromRGB(120, 125, 140),
					StrokeThickness = 1.8,
					ZIndex = 44,
				})
			end
		end
		indexCountLbl.Text = ("%d / %d Discovered"):format(found, total)
	end

	-- =========================================================================
	-- 2. LEFT SIDE BUTTONS: Index (top) & Shop (bottom)
	-- =========================================================================
	local leftCol = Instance.new("Frame")
	leftCol.Name = "SideButtons"
	leftCol.Size = UDim2.fromOffset(92, 196)
	leftCol.Position = UDim2.fromScale(0.015, 0.47)
	leftCol.AnchorPoint = Vector2.new(0, 0.5)
	leftCol.BackgroundTransparency = 1
	leftCol.Parent = hudRoot

	local leftLayout = Instance.new("UIListLayout")
	leftLayout.FillDirection = Enum.FillDirection.Vertical
	leftLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	leftLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	leftLayout.SortOrder = Enum.SortOrder.LayoutOrder
	leftLayout.Padding = UDim.new(0, 18)
	leftLayout.Parent = leftCol

	UIStyle.SideTile({
		Parent = leftCol,
		Name = "IndexButton",
		Label = "Index",
		IconImage = IconImages.Index,
		LayoutOrder = 1,
		OnClick = function()
			indexPanel.Visible = not indexPanel.Visible
			if indexPanel.Visible then
				renderIndex()
			end
		end,
	})

	local _, shopBadge = UIStyle.SideTile({
		Parent = leftCol,
		Name = "ShopButton",
		Label = "Shop",
		IconImage = IconImages.Shop,
		LayoutOrder = 2,
		LabelGradient = { Color3.fromRGB(255, 240, 120), Color3.fromRGB(255, 168, 28) },
		EnableShine = true,
		OnClick = function()
			openShopFn(nil)
		end,
	})

	-- =========================================================================
	-- 3. RIGHT SIDE BUTTONS: Animals (top) & Trails (bottom)
	-- =========================================================================
	local rightCol = Instance.new("Frame")
	rightCol.Name = "RightSideButtons"
	rightCol.Size = UDim2.fromOffset(92, 196)
	rightCol.Position = UDim2.fromScale(0.985, 0.47)
	rightCol.AnchorPoint = Vector2.new(1, 0.5)
	rightCol.BackgroundTransparency = 1
	rightCol.Parent = hudRoot

	local rightLayout = Instance.new("UIListLayout")
	rightLayout.FillDirection = Enum.FillDirection.Vertical
	rightLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	rightLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rightLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rightLayout.Padding = UDim.new(0, 18)
	rightLayout.Parent = rightCol

	UIStyle.SideTile({
		Parent = rightCol,
		Name = "AnimalsButton",
		Label = "Animals",
		IconImage = IconImages.Animals,
		LayoutOrder = 1,
		LabelGradient = { Color3.fromRGB(255, 225, 160), Color3.fromRGB(255, 150, 60) },
		OnClick = openPetsFn,
	})

	local _, trailTileBadge = UIStyle.SideTile({
		Parent = rightCol,
		Name = "TrailsButton",
		Label = "Trails",
		IconImage = IconImages.Egg,
		LayoutOrder = 2,
		LabelGradient = { Color3.fromRGB(160, 235, 255), Color3.fromRGB(70, 175, 255) },
		OnClick = function()
			openShopFn("Trails")
		end,
	})
	local trailTileBadgeText = trailTileBadge:FindFirstChild("BadgeText") :: TextLabel?

	-- =========================================================================
	-- 4. BOTTOM-LEFT STATS: Arm + Power + Settings Gear (row 1), Cash + Money (row 2)
	-- =========================================================================
	local statsRoot = Instance.new("Frame")
	statsRoot.Name = "StatsContainer"
	statsRoot.Size = UDim2.fromOffset(300, 96)
	statsRoot.Position = UDim2.fromScale(0.015, 0.975)
	statsRoot.AnchorPoint = Vector2.new(0, 1)
	statsRoot.BackgroundTransparency = 1
	statsRoot.Parent = hudRoot

	-- Row 1: Arm icon + Cyan Power number + Settings Gear button
	local powerRow = Instance.new("Frame")
	powerRow.Name = "ThrowPowerDisplay"
	powerRow.Size = UDim2.new(1, 0, 0, 44)
	powerRow.Position = UDim2.fromOffset(0, 0)
	powerRow.BackgroundTransparency = 1
	powerRow.Parent = statsRoot

	local armIcon = Instance.new("ImageLabel")
	armIcon.Name = "Icon"
	armIcon.Size = UDim2.fromOffset(42, 42)
	armIcon.Position = UDim2.fromOffset(0, 1)
	armIcon.BackgroundTransparency = 1
	armIcon.Image = IconImages.Arm
	armIcon.ScaleType = Enum.ScaleType.Fit
	armIcon.ZIndex = 6
	armIcon.Parent = powerRow

	local powerLbl = UIStyle.Text({
		Parent = powerRow,
		Text = "110",
		Size = UDim2.fromOffset(180, 40),
		Position = UDim2.fromOffset(50, 2),
		Color = UIStyle.Colors.PowerText,
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3.5,
		ZIndex = 6,
	})

	local gearBtn = Instance.new("ImageButton")
	gearBtn.Name = "PowerCog"
	gearBtn.Size = UDim2.fromOffset(28, 28)
	gearBtn.Position = UDim2.fromOffset(120, 8)
	gearBtn.AnchorPoint = Vector2.new(0, 0)
	gearBtn.BackgroundTransparency = 1
	gearBtn.Image = IconImages.Settings
	gearBtn.ScaleType = Enum.ScaleType.Fit
	gearBtn.ZIndex = 7
	gearBtn.Parent = powerRow
	local gearScale = Instance.new("UIScale")
	gearScale.Parent = gearBtn

	local function placeCog()
		local w = math.max(24, powerLbl.TextBounds.X)
		gearBtn.Position = UDim2.fromOffset(50 + w + 8, 8)
	end
	powerLbl:GetPropertyChangedSignal("TextBounds"):Connect(placeCog)

	gearBtn.MouseEnter:Connect(function()
		TweenService:Create(gearScale, TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.18 }):Play()
		TweenService:Create(gearBtn, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { Rotation = 60 }):Play()
	end)
	gearBtn.MouseLeave:Connect(function()
		TweenService:Create(gearScale, TweenInfo.new(0.15, Enum.EasingStyle.Quad), { Scale = 1 }):Play()
		TweenService:Create(gearBtn, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { Rotation = 0 }):Play()
	end)

	-- Compact Roll Power Slider + Preset popover toggled by the gear cog
	local settingsPopup = Instance.new("Frame")
	settingsPopup.Name = "SettingsPopover"
	settingsPopup.Size = UDim2.fromOffset(252, 168)
	settingsPopup.Position = UDim2.fromOffset(0, -176)
	settingsPopup.BackgroundColor3 = Color3.new(1, 1, 1)
	settingsPopup.Visible = false
	settingsPopup.ZIndex = 30
	settingsPopup.Parent = statsRoot
	UIStyle.Corner(settingsPopup, 14)
	UIStyle.Stroke(settingsPopup, 3.5)
	UIStyle.Gradient(settingsPopup, UIStyle.Colors.PanelA, UIStyle.Colors.PanelB, 90)

	local popLevelLbl = UIStyle.Text({
		Parent = settingsPopup,
		Text = "Level 1  •  Reach: Forest",
		Size = UDim2.new(1, -20, 0, 22),
		Position = UDim2.fromOffset(10, 8),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2,
		ZIndex = 31,
	})

	local xpBg = Instance.new("Frame")
	xpBg.Size = UDim2.new(1, -20, 0, 18)
	xpBg.Position = UDim2.fromOffset(10, 34)
	xpBg.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
	xpBg.ZIndex = 31
	xpBg.Parent = settingsPopup
	UIStyle.Corner(xpBg, 7)
	UIStyle.Stroke(xpBg, 2)

	local xpFill = Instance.new("Frame")
	xpFill.Size = UDim2.fromScale(0, 1)
	xpFill.BackgroundColor3 = Color3.new(1, 1, 1)
	xpFill.ZIndex = 32
	xpFill.Parent = xpBg
	UIStyle.Corner(xpFill, 7)
	UIStyle.Gradient(xpFill, UIStyle.Colors.BlueA, UIStyle.Colors.BlueB, 90)

	local xpText = UIStyle.Text({
		Parent = xpBg,
		Text = "0 / 33 XP",
		Size = UDim2.fromScale(1, 1),
		StrokeThickness = 1.8,
		ZIndex = 33,
	})

	local sliderHeaderLbl = UIStyle.Text({
		Parent = settingsPopup,
		Text = "Roll Power: MAX",
		Size = UDim2.new(1, -20, 0, 18),
		Position = UDim2.fromOffset(10, 58),
		Color = UIStyle.Colors.PowerText,
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2,
		ZIndex = 31,
	})

	local sliderTrack = Instance.new("TextButton")
	sliderTrack.Name = "PowerSliderTrack"
	sliderTrack.Text = ""
	sliderTrack.AutoButtonColor = false
	sliderTrack.Size = UDim2.new(1, -20, 0, 18)
	sliderTrack.Position = UDim2.fromOffset(10, 80)
	sliderTrack.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
	sliderTrack.ZIndex = 31
	sliderTrack.Parent = settingsPopup
	UIStyle.Corner(sliderTrack, 8)
	UIStyle.Stroke(sliderTrack, 2)

	local sliderFill = Instance.new("Frame")
	sliderFill.Size = UDim2.fromScale(1, 1)
	sliderFill.BackgroundColor3 = Color3.new(1, 1, 1)
	sliderFill.ZIndex = 32
	sliderFill.Parent = sliderTrack
	UIStyle.Corner(sliderFill, 8)
	UIStyle.Gradient(sliderFill, Color3.fromRGB(80, 210, 255), Color3.fromRGB(40, 140, 240), 90)

	local sliderTargetLbl = UIStyle.Text({
		Parent = settingsPopup,
		Text = "Lands in: Forest",
		Size = UDim2.new(1, -20, 0, 18),
		Position = UDim2.fromOffset(10, 102),
		Color = Color3.fromRGB(220, 230, 245),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 1.8,
		ZIndex = 31,
	})

	local PRESET_ACTIVE_SEQ = ColorSequence.new(UIStyle.Colors.BlueA, UIStyle.Colors.BlueB)
	local PRESET_INACTIVE_SEQ = ColorSequence.new(Color3.fromRGB(48, 52, 64), Color3.fromRGB(32, 36, 46))

	local presetRow = Instance.new("Frame")
	presetRow.Name = "PresetRow"
	presetRow.Position = UDim2.fromOffset(10, 126)
	presetRow.Size = UDim2.new(1, -20, 0, 30)
	presetRow.BackgroundTransparency = 1
	presetRow.ZIndex = 31
	presetRow.Parent = settingsPopup

	local presetLayout = Instance.new("UIListLayout")
	presetLayout.FillDirection = Enum.FillDirection.Horizontal
	presetLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	presetLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	presetLayout.SortOrder = Enum.SortOrder.LayoutOrder
	presetLayout.Padding = UDim.new(0, 6)
	presetLayout.Parent = presetRow

	type PresetEntry = {
		frac: number,
		grad: UIGradient,
	}
	local presetEntries: { PresetEntry } = {}

	local function updatePresetHighlight(lvl: number, chosenPower: number?, effPower: number)
		local maxP = LevelConfig.ThrowPowerForLevel(lvl)
		local minP = math.min(LevelConfig.MinThrowPower, maxP)
		local isMax = (not chosenPower or chosenPower <= 0 or effPower >= maxP)
		local activeFrac: number? = if isMax then 1.0 else nil
		if not isMax then
			local bestDist = math.huge
			for _, p in ipairs(presetEntries) do
				if p.frac < 1 then
					local target = math.floor(minP + p.frac * (maxP - minP) + 0.5)
					local dist = math.abs(effPower - target)
					if dist <= 1 and dist < bestDist then
						bestDist = dist
						activeFrac = p.frac
					end
				end
			end
		end
		for _, p in ipairs(presetEntries) do
			p.grad.Color = if activeFrac ~= nil and p.frac == activeFrac then PRESET_ACTIVE_SEQ else PRESET_INACTIVE_SEQ
		end
	end

	local function applyThrowPowerVisuals(lvl: number, chosenPower: number?)
		local maxP = LevelConfig.ThrowPowerForLevel(lvl)
		local minP = math.min(LevelConfig.MinThrowPower, maxP)
		local eff = LevelConfig.EffectiveThrowPower(lvl, chosenPower)
		local fillFrac = if maxP > minP then math.clamp((eff - minP) / (maxP - minP), 0, 1) else 1
		sliderFill.Size = UDim2.fromScale(fillFrac, 1)
		if not chosenPower or chosenPower <= 0 or eff >= maxP then
			sliderHeaderLbl.Text = ("Roll Power: %s (MAX)"):format(NumberFormat.Format(maxP))
		else
			sliderHeaderLbl.Text = ("Roll Power: %s / %s"):format(NumberFormat.Format(eff), NumberFormat.Format(maxP))
		end
		local zone = SlopeMath.GetZoneAtDistance(SlopeMath.ComputeTargetDistance(eff, 0.9, 0))
		sliderTargetLbl.Text = "Lands in: " .. zone.Name
		updatePresetHighlight(lvl, chosenPower, eff)
	end

	local powerInvokeInFlight = false
	local pendingThrowPower: number? = nil
	local lastSentThrowPower: number? = nil
	local lastThrowInvokeTime = 0
	local function sendThrowPower(chosenPower: number)
		if not powerInvokeInFlight and chosenPower == lastSentThrowPower then
			return
		end
		pendingThrowPower = chosenPower
		if powerInvokeInFlight then
			return
		end
		powerInvokeInFlight = true
		task.spawn(function()
			while pendingThrowPower ~= nil do
				local targetPower = pendingThrowPower :: number
				pendingThrowPower = nil
				if targetPower == lastSentThrowPower then
					continue
				end
				local elapsed = os.clock() - lastThrowInvokeTime
				if elapsed < 0.18 then
					task.wait(0.18 - elapsed)
					if pendingThrowPower ~= nil then
						targetPower = pendingThrowPower :: number
						pendingThrowPower = nil
					end
				end
				local ok, res = pcall(function()
					return SetThrowPowerRF:InvokeServer(targetPower)
				end)
				lastThrowInvokeTime = os.clock()
				if ok and typeof(res) == "table" and res.ok then
					lastSentThrowPower = targetPower
				else
					lastSentThrowPower = nil
					local errMsg = if typeof(res) == "table" and typeof(res.error) == "string"
						then res.error
						else "Failed to update roll power"
					ClientState.Notify(errMsg, Color3.fromRGB(255, 95, 95))
				end
			end
			powerInvokeInFlight = false
		end)
	end

	local sliderDragging = false
	local function applySliderX(screenX: number, commitToServer: boolean)
		local lvl = ClientState.Data.Level or 1
		local maxP = LevelConfig.ThrowPowerForLevel(lvl)
		local minP = math.min(LevelConfig.MinThrowPower, maxP)
		local rel = math.clamp((screenX - sliderTrack.AbsolutePosition.X) / math.max(1, sliderTrack.AbsoluteSize.X), 0, 1)
		local chosenPower = if rel >= 0.96 then 0 else math.floor(minP + rel * (maxP - minP) + 0.5)
		applyThrowPowerVisuals(lvl, chosenPower)
		if commitToServer then
			sendThrowPower(chosenPower)
		end
	end

	sliderTrack.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			sliderDragging = true
			applySliderX(input.Position.X, false)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if sliderDragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			applySliderX(input.Position.X, false)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if sliderDragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			sliderDragging = false
			applySliderX(input.Position.X, true)
		end
	end)

	local PRESET_SPECS = {
		{ label = "25%", frac = 0.25 },
		{ label = "50%", frac = 0.50 },
		{ label = "75%", frac = 0.75 },
		{ label = "100%", frac = 1.00 },
	}
	for idx, spec in ipairs(PRESET_SPECS) do
		local pBtn = UIStyle.GlossButton({
			Parent = presetRow,
			Text = spec.label,
			Size = UDim2.fromOffset(53, 30),
			TopColor = Color3.fromRGB(48, 52, 64),
			BottomColor = Color3.fromRGB(32, 36, 46),
			Corner = 8,
			Stroke = 2,
			TextStroke = 1.8,
			ZIndex = 31,
		})
		pBtn.Name = "Preset_" .. spec.label
		pBtn.LayoutOrder = idx
		local pGrad = pBtn:FindFirstChildOfClass("UIGradient") :: UIGradient
		table.insert(presetEntries, { frac = spec.frac, grad = pGrad })
		pBtn.MouseButton1Click:Connect(function()
			local lvl = ClientState.Data.Level or 1
			local maxP = LevelConfig.ThrowPowerForLevel(lvl)
			local minP = math.min(LevelConfig.MinThrowPower, maxP)
			local chosenPower = if spec.frac >= 1 then 0 else math.floor(minP + spec.frac * (maxP - minP) + 0.5)
			applyThrowPowerVisuals(lvl, chosenPower)
			sendThrowPower(chosenPower)
		end)
	end

	gearBtn.Activated:Connect(function()
		gearBtn.Rotation = 0
		TweenService:Create(gearBtn, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = 180 }):Play()
		settingsPopup.Visible = not settingsPopup.Visible
	end)

	-- Row 2: Cash bundle icon + Green Money text
	local moneyRow = Instance.new("Frame")
	moneyRow.Name = "MoneyDisplay"
	moneyRow.Size = UDim2.new(1, 0, 0, 44)
	moneyRow.Position = UDim2.fromOffset(0, 48)
	moneyRow.BackgroundTransparency = 1
	moneyRow.Parent = statsRoot

	local cashIcon = Instance.new("ImageLabel")
	cashIcon.Name = "Icon"
	cashIcon.Size = UDim2.fromOffset(42, 38)
	cashIcon.Position = UDim2.fromOffset(0, 3)
	cashIcon.BackgroundTransparency = 1
	cashIcon.Image = IconImages.Cash
	cashIcon.ScaleType = Enum.ScaleType.Fit
	cashIcon.ZIndex = 6
	cashIcon.Parent = moneyRow

	local moneyLbl = UIStyle.Text({
		Parent = moneyRow,
		Text = "$0",
		Size = UDim2.fromOffset(240, 42),
		Position = UDim2.fromOffset(50, 1),
		Color = UIStyle.Colors.MoneyText,
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3.5,
		ZIndex = 6,
	})

	-- =========================================================================
	-- 5. BOTTOM-CENTER HOTBAR: [1] & [2] Top Pets
	-- =========================================================================
	local hotbar = Instance.new("Frame")
	hotbar.Name = "Hotbar"
	hotbar.Size = UDim2.fromOffset(148, 66)
	hotbar.Position = UDim2.fromScale(0.5, 0.985)
	hotbar.AnchorPoint = Vector2.new(0.5, 1)
	hotbar.BackgroundTransparency = 1
	hotbar.Parent = hudRoot
	hotbar.Visible = ClientState.HotbarVisible

	ClientState.OnHotbarVisibilityChanged(function(visible: boolean)
		hotbar.Visible = visible
	end)

	local hbLayout = Instance.new("UIListLayout")
	hbLayout.FillDirection = Enum.FillDirection.Horizontal
	hbLayout.Padding = UDim.new(0, 8)
	hbLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	hbLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	hbLayout.Parent = hotbar

	local function makeSlot(slotIndex: string, cb: () -> ()): (TextButton, ViewportFrame, TextLabel, TextLabel)
		local slot = Instance.new("TextButton")
		slot.Size = UDim2.fromOffset(64, 64)
		slot.BackgroundColor3 = Color3.fromRGB(24, 28, 36)
		slot.BackgroundTransparency = 0.2
		slot.AutoButtonColor = false
		slot.Text = ""
		slot.ZIndex = 6
		slot.Parent = hotbar
		UIStyle.Corner(slot, 10)
		UIStyle.Stroke(slot, 2.5, UIStyle.Colors.StrokeDark)
		UIStyle.AddBounce(slot, 1.07, 0.93)
		slot.MouseButton1Click:Connect(cb)

		local vp = Instance.new("ViewportFrame")
		vp.Size = UDim2.fromScale(0.84, 0.84)
		vp.Position = UDim2.fromScale(0.5, 0.54)
		vp.AnchorPoint = Vector2.new(0.5, 0.5)
		vp.BackgroundTransparency = 1
		vp.ZIndex = 7
		vp.Parent = slot

		UIStyle.Text({
			Parent = slot,
			Text = slotIndex,
			Size = UDim2.fromOffset(16, 16),
			Position = UDim2.fromOffset(4, 46),
			AlignX = Enum.TextXAlignment.Left,
			StrokeThickness = 2,
			ZIndex = 9,
		})

		local topLbl = UIStyle.Text({
			Parent = slot,
			Text = "",
			Size = UDim2.new(0.92, 0, 0.24, 0),
			Position = UDim2.fromScale(0.5, 0.04),
			AnchorPoint = Vector2.new(0.5, 0),
			Color = UIStyle.Colors.MoneyText,
			StrokeThickness = 2,
			ZIndex = 9,
		})

		local botRightLbl = UIStyle.Text({
			Parent = slot,
			Text = "",
			Size = UDim2.new(0.66, 0, 0.22, 0),
			Position = UDim2.new(1, -4, 1, -3),
			AnchorPoint = Vector2.new(1, 1),
			Color = UIStyle.Colors.YellowA,
			AlignX = Enum.TextXAlignment.Right,
			StrokeThickness = 2,
			ZIndex = 9,
		})

		return slot, vp, topLbl, botRightLbl
	end

	local slot1Btn, pet1Vp, pet1Top, pet1Mut = makeSlot("1", openPetsFn)
	local slot2Btn, pet2Vp, pet2Top, pet2Mut = makeSlot("2", openPetsFn)

	-- =========================================================================
	-- 6. TOAST BANNER
	-- =========================================================================
	local toast = Instance.new("TextLabel")
	toast.Size = UDim2.fromOffset(440, 42)
	toast.Position = UDim2.new(0.5, 0, 0, 16)
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.BackgroundColor3 = Color3.fromRGB(28, 32, 44)
	toast.BackgroundTransparency = 0.15
	toast.FontFace = UIStyle.Font
	toast.TextScaled = true
	toast.Visible = false
	toast.ZIndex = 50
	toast.Parent = rootGui
	UIStyle.Corner(toast, 12)
	UIStyle.Stroke(toast, 3)

	local toastToken = 0
	local function showToast(msg: string, col: Color3?)
		toastToken += 1
		local myToken = toastToken
		toast.Text = msg
		toast.TextColor3 = col or Color3.new(1, 1, 1)
		toast.Visible = true
		task.delay(2.5, function()
			if toastToken == myToken then
				toast.Visible = false
			end
		end)
	end

	local notifyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notify") :: RemoteEvent
	notifyRemote.OnClientEvent:Connect(showToast)
	ClientState.OnNotify(showToast)

	local lastPet1Model = ""
	local lastPet2Model = ""

	local function refresh(data: any)
		local money = data.Money or 0
		moneyLbl.Text = "$" .. NumberFormat.Format(money)

		local lvl = data.Level or 1
		local effPower = LevelConfig.EffectiveThrowPower(lvl, data.ThrowPower)
		powerLbl.Text = NumberFormat.Format(effPower)
		placeCog()

		local estDist = SlopeMath.ComputeTargetDistance(effPower, 0.9, 0)
		local zone = SlopeMath.GetZoneAtDistance(estDist)
		popLevelLbl.Text = ("Lv.%d  •  %s"):format(lvl, zone.Name)

		if not sliderDragging then
			applyThrowPowerVisuals(lvl, data.ThrowPower)
		end

		local needed = LevelConfig.XpForLevel(lvl)
		local xp = data.Xp or 0
		xpFill.Size = UDim2.fromScale(math.clamp(xp / math.max(1, needed), 0, 1), 1)
		xpText.Text = ("%s / %s XP"):format(NumberFormat.Format(xp), NumberFormat.Format(needed))

		-- Shop badge when player can afford an unowned Trail
		local ownedTrails = data.OwnedTrails or {}
		local canBuyUpgrade = false
		for _, t in ipairs(TrailsConfig.List) do
			if t.Price > 0 and money >= t.Price and ownedTrails[t.Id] ~= true then
				canBuyUpgrade = true
				break
			end
		end
		shopBadge.Visible = canBuyUpgrade
		local sBadgeLbl = shopBadge:FindFirstChild("BadgeText")
		if sBadgeLbl and sBadgeLbl:IsA("TextLabel") then
			sBadgeLbl.Text = "NEW!"
		end

		-- Trail multiplier badge on right-side Trails button
		local trail = TrailsConfig.Get(data.EquippedTrail)
		local multLabel = formatMult(trail.XpMultiplier)
		trailTileBadge.Visible = true
		if trailTileBadgeText then
			trailTileBadgeText.Text = multLabel
		end

		-- Top 2 pets for Hotbar Slots 1 & 2
		local petsList: { any } = {}
		for _, pet in pairs(data.PetInventory or {}) do
			if typeof(pet) == "table" then
				table.insert(petsList, pet)
			end
		end
		table.sort(petsList, function(a, b)
			return (a.finalIncome or 0) > (b.finalIncome or 0)
		end)

		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		local function bindPetSlot(slotBtn: TextButton, vp: ViewportFrame, topLbl: TextLabel, mutLbl: TextLabel, pet: any?, lastRef: string): string
			if pet then
				slotBtn.Visible = true
				topLbl.Text = "$" .. NumberFormat.Format(pet.finalIncome or 0) .. "/s"
				mutLbl.Text = if pet.mutation and pet.mutation ~= "None" then string.upper(pet.mutation) else ""
				local mName = pet.modelName or ""
				if mName ~= lastRef then
					if animalsFolder then
						UIStyle.ShowModelInViewport(vp, animalsFolder:FindFirstChild(mName), 25)
					end
					return mName
				end
				return lastRef
			else
				slotBtn.Visible = false
				if lastRef ~= "" then
					UIStyle.ShowModelInViewport(vp, nil)
				end
				return ""
			end
		end

		lastPet1Model = bindPetSlot(slot1Btn, pet1Vp, pet1Top, pet1Mut, petsList[1], lastPet1Model)
		lastPet2Model = bindPetSlot(slot2Btn, pet2Vp, pet2Top, pet2Mut, petsList[2], lastPet2Model)

		if indexPanel.Visible then
			renderIndex()
		end
	end

	ClientState.OnChanged(refresh)
	ClientState.OnRewardsChanged(function()
		refresh(ClientState.Data)
	end)
	refresh(ClientState.Data)
end

return HUDController
