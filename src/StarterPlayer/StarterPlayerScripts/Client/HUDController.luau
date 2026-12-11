--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local AreasConfig = require(Config:WaitForChild("AreasConfig"))
local AurasConfig = require(Config:WaitForChild("AurasConfig"))
local IconImages = require(Config:WaitForChild("IconImages"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local PetsConfig = require(Config:WaitForChild("PetsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local MutationsConfig = require(Config:WaitForChild("MutationsConfig"))
local GameConfig = require(Config:WaitForChild("GameConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local IndexController = require(script.Parent:WaitForChild("IndexController"))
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
	local indexModal = IndexController.Create(rootGui)
	local indexPanel = indexModal.Panel
	local renderIndex = indexModal.Render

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
	-- 3. RIGHT SIDE BUTTONS: Animals (top) & Auras (bottom)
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

	local auraTile, auraTileBadge = UIStyle.SideTile({
		Parent = rightCol,
		Name = "AurasButton",
		Label = "Auras",
		IconImage = "",
		LayoutOrder = 2,
		LabelGradient = { Color3.fromRGB(160, 235, 255), Color3.fromRGB(70, 175, 255) },
		OnClick = function()
			openShopFn("Auras")
		end,
	})
	local auraDefaultIcon = auraTile:FindFirstChild("Icon")
	if auraDefaultIcon and auraDefaultIcon:IsA("ImageLabel") then
		auraDefaultIcon.Visible = false
	end
	UIStyle.AuraIcon(auraTile, UDim2.fromScale(0.74, 0.74), UDim2.fromScale(0.5, 0.44), Vector2.new(0.5, 0.5), 7)
	local auraTileBadgeText = auraTileBadge:FindFirstChild("BadgeText") :: TextLabel?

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
	-- 5. BOTTOM-CENTER HOTBAR: [1]..[0] Holdable Backpack Animals
	-- =========================================================================
	local HOTBAR_LABELS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" }
	local hotbar = Instance.new("Frame")
	hotbar.Name = "Hotbar"
	hotbar.Size = UDim2.fromOffset(608, 60)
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
	hbLayout.Padding = UDim.new(0, 5)
	hbLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	hbLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	hbLayout.SortOrder = Enum.SortOrder.LayoutOrder
	hbLayout.Parent = hotbar

	type HotbarSlot = {
		btn: TextButton,
		stroke: UIStroke,
		vp: ViewportFrame,
		numLbl: TextLabel,
		topLbl: TextLabel,
		mutLbl: TextLabel,
		petUid: string?,
		lastRenderKey: string,
	}
	local hotbarSlots: { HotbarSlot } = {}

	local function toggleSlotHold(slotIdx: number)
		local s = hotbarSlots[slotIdx]
		if not s then
			return
		end
		if s.petUid then
			local nextUid: string? = if ClientState.HeldPetUid == s.petUid then nil else s.petUid
			ClientState.SetHeldPet(nextUid)
		else
			ClientState.SetHeldPet(nil)
		end
	end

	local function updateHotbarSelection()
		local heldUid = ClientState.HeldPetUid
		for _, s in ipairs(hotbarSlots) do
			local hasPet = s.petUid ~= nil
			local isHeld = hasPet and heldUid ~= nil and s.petUid == heldUid
			if isHeld then
				s.stroke.Color = Color3.new(1, 1, 1)
				s.stroke.Thickness = 3.5
				s.btn.BackgroundTransparency = 0.08
			elseif hasPet then
				s.stroke.Color = UIStyle.Colors.StrokeDark
				s.stroke.Thickness = 2.5
				s.btn.BackgroundTransparency = 0.2
			else
				s.stroke.Color = UIStyle.Colors.StrokeDark
				s.stroke.Thickness = 2.0
				s.btn.BackgroundTransparency = 0.48
			end
			s.numLbl.TextTransparency = if hasPet then 0 else 0.35
		end
	end

	for idx, slotLabel in ipairs(HOTBAR_LABELS) do
		local slot = Instance.new("TextButton")
		slot.Name = "Slot_" .. slotLabel
		slot.LayoutOrder = idx
		slot.Size = UDim2.fromOffset(56, 56)
		slot.BackgroundColor3 = Color3.fromRGB(24, 28, 36)
		slot.BackgroundTransparency = 0.48
		slot.AutoButtonColor = false
		slot.Text = ""
		slot.ZIndex = 6
		slot.Parent = hotbar
		UIStyle.Corner(slot, 10)
		local stroke = UIStyle.Stroke(slot, 2.0, UIStyle.Colors.StrokeDark)
		UIStyle.AddBounce(slot, 1.07, 0.93)
		slot.MouseButton1Click:Connect(function()
			toggleSlotHold(idx)
		end)

		local vp = Instance.new("ViewportFrame")
		vp.Size = UDim2.fromScale(0.84, 0.8)
		vp.Position = UDim2.fromScale(0.5, 0.56)
		vp.AnchorPoint = Vector2.new(0.5, 0.5)
		vp.BackgroundTransparency = 1
		vp.ZIndex = 7
		vp.Parent = slot

		local numLbl = UIStyle.Text({
			Parent = slot,
			Text = slotLabel,
			Size = UDim2.fromOffset(15, 15),
			Position = UDim2.fromOffset(4, 38),
			AlignX = Enum.TextXAlignment.Left,
			StrokeThickness = 2,
			ZIndex = 9,
		})

		local topLbl = UIStyle.Text({
			Parent = slot,
			Text = "",
			Size = UDim2.new(0.92, 0, 0.25, 0),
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

		hotbarSlots[idx] = {
			btn = slot,
			stroke = stroke,
			vp = vp,
			numLbl = numLbl,
			topLbl = topLbl,
			mutLbl = botRightLbl,
			petUid = nil,
			lastRenderKey = "",
		}
	end

	local HOTBAR_KEY_MAP: { [Enum.KeyCode]: number } = {
		[Enum.KeyCode.One] = 1,
		[Enum.KeyCode.Two] = 2,
		[Enum.KeyCode.Three] = 3,
		[Enum.KeyCode.Four] = 4,
		[Enum.KeyCode.Five] = 5,
		[Enum.KeyCode.Six] = 6,
		[Enum.KeyCode.Seven] = 7,
		[Enum.KeyCode.Eight] = 8,
		[Enum.KeyCode.Nine] = 9,
		[Enum.KeyCode.Zero] = 10,
	}
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		if not (ClientState.HudVisible and ClientState.HotbarVisible) then
			return
		end
		local slotIdx = HOTBAR_KEY_MAP[input.KeyCode]
		if not slotIdx then
			return
		end
		for _, child in ipairs(rootGui:GetChildren()) do
			if child:IsA("Frame") and child.Visible and string.sub(child.Name, -5) == "Modal" then
				return
			end
		end
		toggleSlotHold(slotIdx)
	end)

	ClientState.OnHeldPetChanged(function()
		updateHotbarSelection()
	end)

	-- =========================================================================
	-- 5b. BACKPACK / INVENTORY DRAWER (toggled by topbar icon or ` key)
	-- =========================================================================
	local invDrawer = Instance.new("Frame")
	invDrawer.Name = "InventoryDrawer"
	invDrawer.Size = UDim2.fromOffset(608, 250)
	invDrawer.Position = UDim2.new(0.5, 0, 0.985, -66)
	invDrawer.AnchorPoint = Vector2.new(0.5, 1)
	invDrawer.BackgroundColor3 = Color3.fromRGB(22, 26, 32)
	invDrawer.BackgroundTransparency = 0.14
	invDrawer.Visible = false
	invDrawer.ZIndex = 12
	invDrawer.Parent = hudRoot
	UIStyle.Corner(invDrawer, 14)
	UIStyle.Stroke(invDrawer, 2.5, UIStyle.Colors.StrokeDark)

	UIStyle.Text({
		Parent = invDrawer,
		Text = "Inventory",
		Size = UDim2.fromOffset(102, 28),
		Position = UDim2.fromOffset(14, 9),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 14,
	})

	local invCountLbl = UIStyle.Text({
		Parent = invDrawer,
		Text = "0/250",
		Size = UDim2.fromOffset(100, 22),
		Position = UDim2.fromOffset(118, 13),
		Color = Color3.fromRGB(225, 232, 245),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2,
		ZIndex = 14,
	})

	local searchFrame = Instance.new("Frame")
	searchFrame.Name = "SearchFrame"
	searchFrame.Size = UDim2.fromOffset(204, 30)
	searchFrame.Position = UDim2.new(1, -162, 0, 9)
	searchFrame.AnchorPoint = Vector2.new(1, 0)
	searchFrame.BackgroundColor3 = Color3.fromRGB(44, 48, 58)
	searchFrame.BackgroundTransparency = 0.1
	searchFrame.ZIndex = 14
	searchFrame.Parent = invDrawer
	UIStyle.Corner(searchFrame, 8)
	UIStyle.Stroke(searchFrame, 1.8, UIStyle.Colors.StrokeDark)

	local searchBox = Instance.new("TextBox")
	searchBox.Name = "SearchBox"
	searchBox.Size = UDim2.new(1, -16, 1, -6)
	searchBox.Position = UDim2.fromScale(0.5, 0.5)
	searchBox.AnchorPoint = Vector2.new(0.5, 0.5)
	searchBox.BackgroundTransparency = 1
	searchBox.FontFace = UIStyle.Font
	searchBox.TextScaled = true
	searchBox.TextColor3 = Color3.new(1, 1, 1)
	searchBox.PlaceholderText = "Search"
	searchBox.PlaceholderColor3 = Color3.fromRGB(145, 152, 168)
	searchBox.Text = ""
	searchBox.ClearTextOnFocus = false
	searchBox.TextXAlignment = Enum.TextXAlignment.Left
	searchBox.ZIndex = 15
	searchBox.Parent = searchFrame

	local sortBtn = Instance.new("TextButton")
	sortBtn.Name = "SortButton"
	sortBtn.Text = ""
	sortBtn.AutoButtonColor = false
	sortBtn.Size = UDim2.fromOffset(104, 30)
	sortBtn.Position = UDim2.new(1, -50, 0, 9)
	sortBtn.AnchorPoint = Vector2.new(1, 0)
	sortBtn.BackgroundColor3 = Color3.fromRGB(36, 40, 48)
	sortBtn.ZIndex = 14
	sortBtn.Parent = invDrawer
	UIStyle.Corner(sortBtn, 8)
	UIStyle.Stroke(sortBtn, 2, UIStyle.Colors.StrokeDark)
	UIStyle.AddBounce(sortBtn, 1.05, 0.95)

	local sortBtnLbl = UIStyle.Text({
		Parent = sortBtn,
		Text = "Sort ▼",
		Size = UDim2.fromScale(0.86, 0.78),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 2,
		ZIndex = 15,
	})

	local invCloseBtn = UIStyle.GlossButton({
		Parent = invDrawer,
		Text = "",
		Size = UDim2.fromOffset(30, 30),
		Position = UDim2.new(1, -12, 0, 9),
		AnchorPoint = Vector2.new(1, 0),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 8,
		Stroke = 2.5,
		ZIndex = 14,
	})
	local invCloseIcon = Instance.new("ImageLabel")
	invCloseIcon.Size = UDim2.fromScale(0.58, 0.58)
	invCloseIcon.Position = UDim2.fromScale(0.5, 0.5)
	invCloseIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	invCloseIcon.BackgroundTransparency = 1
	invCloseIcon.Image = IconImages.Close
	invCloseIcon.ScaleType = Enum.ScaleType.Fit
	invCloseIcon.ZIndex = 15
	invCloseIcon.Parent = invCloseBtn
	invCloseBtn.MouseButton1Click:Connect(function()
		ClientState.SetBackpackOpen(false)
	end)

	local invScroll = Instance.new("ScrollingFrame")
	invScroll.Name = "BackpackGrid"
	invScroll.Size = UDim2.new(1, -24, 1, -56)
	invScroll.Position = UDim2.fromOffset(12, 46)
	invScroll.BackgroundTransparency = 1
	invScroll.BorderSizePixel = 0
	invScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	invScroll.ScrollBarThickness = 5
	invScroll.ScrollBarImageColor3 = Color3.fromRGB(185, 192, 208)
	invScroll.ZIndex = 13
	invScroll.Parent = invDrawer

	local invGrid = Instance.new("UIGridLayout")
	invGrid.CellSize = UDim2.fromOffset(52, 52)
	invGrid.CellPadding = UDim2.fromOffset(5, 5)
	invGrid.SortOrder = Enum.SortOrder.LayoutOrder
	invGrid.Parent = invScroll

	local invEmptyLbl = UIStyle.Text({
		Parent = invDrawer,
		Text = "No animals in backpack",
		Size = UDim2.new(0.8, 0, 0, 32),
		Position = UDim2.fromScale(0.5, 0.58),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Color = Color3.fromRGB(175, 182, 198),
		StrokeThickness = 2.2,
		ZIndex = 14,
	})
	invEmptyLbl.Visible = false

	-- Sort dropdown menu floating over grid
	local sortMenu = Instance.new("Frame")
	sortMenu.Name = "SortMenu"
	sortMenu.Size = UDim2.fromOffset(168, 114)
	sortMenu.Position = UDim2.new(1, -50, 0, 43)
	sortMenu.AnchorPoint = Vector2.new(1, 0)
	sortMenu.BackgroundColor3 = Color3.fromRGB(20, 24, 30)
	sortMenu.BackgroundTransparency = 0.06
	sortMenu.Visible = false
	sortMenu.ZIndex = 28
	sortMenu.Parent = invDrawer
	UIStyle.Corner(sortMenu, 10)
	UIStyle.Stroke(sortMenu, 2.5, UIStyle.Colors.StrokeDark)

	local sortMenuPad = Instance.new("UIPadding")
	sortMenuPad.PaddingTop = UDim.new(0, 6)
	sortMenuPad.PaddingBottom = UDim.new(0, 6)
	sortMenuPad.PaddingLeft = UDim.new(0, 6)
	sortMenuPad.PaddingRight = UDim.new(0, 6)
	sortMenuPad.Parent = sortMenu

	local sortMenuLayout = Instance.new("UIListLayout")
	sortMenuLayout.FillDirection = Enum.FillDirection.Vertical
	sortMenuLayout.Padding = UDim.new(0, 4)
	sortMenuLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sortMenuLayout.Parent = sortMenu

	local currentSortKey = "Income"
	local currentSortDesc = true
	local currentBagList: { { uid: string, pet: any } } = {}
	type InvSlotRef = { uid: string, btn: TextButton, stroke: UIStroke }
	local invSlotRefs: { InvSlotRef } = {}

	local SORT_OPTIONS = {
		{ key = "Income", label = "$/s", icon = "cash" },
		{ key = "Rarity", label = "Rarity", icon = "star" },
		{ key = "Mutation", label = "Mutation", icon = "sparkle" },
	}
	type SortOptRow = { key: string, stroke: UIStroke, arrowLbl: TextLabel }
	local sortOptRows: { SortOptRow } = {}

	local function updateSortUI()
		local arrow = if currentSortDesc then "▼" else "▲"
		sortBtnLbl.Text = "Sort " .. arrow
		for _, optRow in ipairs(sortOptRows) do
			local active = optRow.key == currentSortKey
			optRow.stroke.Color = if active then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark
			optRow.stroke.Thickness = if active then 2 else 1.5
			optRow.arrowLbl.Visible = active
			optRow.arrowLbl.Text = arrow
		end
	end

	local function updateInventorySelection()
		local heldUid = ClientState.HeldPetUid
		for _, s in ipairs(invSlotRefs) do
			local isHeld = heldUid ~= nil and s.uid == heldUid
			s.stroke.Color = if isHeld then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark
			s.stroke.Thickness = if isHeld then 3 else 2
			s.btn.BackgroundTransparency = if isHeld then 0.08 else 0.2
		end
	end

	local function renderInventoryDrawer()
		if not invDrawer.Visible then
			return
		end
		for _, ch in ipairs(invScroll:GetChildren()) do
			if ch:IsA("TextButton") then
				ch:Destroy()
			end
		end
		table.clear(invSlotRefs)

		local maxPets = GameConfig.MaxPetInventory or 250
		invCountLbl.Text = ("%d/%d"):format(#currentBagList, maxPets)

		local query = string.lower((searchBox.Text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
		local filtered: { { uid: string, pet: any } } = {}
		for _, entry in ipairs(currentBagList) do
			local pet = entry.pet
			if query == "" then
				table.insert(filtered, entry)
			else
				local nameL = string.lower(tostring(pet.name or ""))
				local rarL = string.lower(tostring(pet.rarity or ""))
				local mutL = string.lower(tostring(pet.mutation or ""))
				if string.find(nameL, query, 1, true)
					or string.find(rarL, query, 1, true)
					or (mutL ~= "none" and string.find(mutL, query, 1, true))
				then
					table.insert(filtered, entry)
				end
			end
		end

		table.sort(filtered, function(a, b)
			local pa = a.pet
			local pb = b.pet
			local va: number
			local vb: number
			if currentSortKey == "Rarity" then
				va = RarityConfig.IndexOf(pa.rarity or "Common")
				vb = RarityConfig.IndexOf(pb.rarity or "Common")
			elseif currentSortKey == "Mutation" then
				va = MutationsConfig.Get(pa.mutation).Multiplier or 1
				vb = MutationsConfig.Get(pb.mutation).Multiplier or 1
			else
				va = pa.finalIncome or 0
				vb = pb.finalIncome or 0
			end
			if va == vb then
				local incA = pa.finalIncome or 0
				local incB = pb.finalIncome or 0
				if incA == incB then
					return tostring(a.uid) < tostring(b.uid)
				end
				return if currentSortDesc then incA > incB else incA < incB
			end
			return if currentSortDesc then va > vb else va < vb
		end)

		invEmptyLbl.Visible = #filtered == 0
		if #filtered == 0 then
			invEmptyLbl.Text = if #currentBagList == 0 then "No animals in backpack" else "Nothing found"
		end

		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		for idx, entry in ipairs(filtered) do
			local pet = entry.pet
			local slot = Instance.new("TextButton")
			slot.Name = "BagSlot_" .. entry.uid
			slot.LayoutOrder = idx
			slot.BackgroundColor3 = Color3.fromRGB(24, 28, 36)
			slot.BackgroundTransparency = 0.2
			slot.AutoButtonColor = false
			slot.Text = ""
			slot.ZIndex = 14
			slot.Parent = invScroll
			UIStyle.Corner(slot, 9)
			local stroke = UIStyle.Stroke(slot, 2, UIStyle.Colors.StrokeDark)
			UIStyle.AddBounce(slot, 1.07, 0.93)

			local mut = if typeof(pet.mutation) == "string" and pet.mutation ~= "None" then pet.mutation else ""
			local vp = Instance.new("ViewportFrame")
			vp.Size = UDim2.fromScale(0.84, 0.78)
			vp.Position = UDim2.fromScale(0.5, 0.55)
			vp.AnchorPoint = Vector2.new(0.5, 0.5)
			vp.BackgroundTransparency = 1
			vp.ZIndex = 15
			vp.Parent = slot
			local petCfg = if typeof(pet.petId) == "string" then PetsConfig.Get(pet.petId) else nil
			local mName = pet.modelName or (if petCfg then petCfg.ModelName else "")
			local modelTpl = if animalsFolder and mName ~= "" then animalsFolder:FindFirstChild(mName) else nil
			if modelTpl then
				UIStyle.ShowModelInViewport(vp, modelTpl, 25, mut)
			end

			UIStyle.Text({
				Parent = slot,
				Text = "$" .. NumberFormat.Format(pet.finalIncome or 0) .. "/s",
				Size = UDim2.new(0.92, 0, 0.24, 0),
				Position = UDim2.fromScale(0.5, 0.04),
				AnchorPoint = Vector2.new(0.5, 0),
				Color = UIStyle.Colors.MoneyText,
				StrokeThickness = 1.8,
				ZIndex = 16,
			})

			if mut ~= "" then
				local mutCfg = MutationsConfig.Get(mut)
				UIStyle.Text({
					Parent = slot,
					Text = string.upper(mut),
					Size = UDim2.new(0.92, 0, 0.21, 0),
					Position = UDim2.fromScale(0.5, 0.96),
					AnchorPoint = Vector2.new(0.5, 1),
					Color = mutCfg.Color,
					StrokeThickness = 1.8,
					ZIndex = 16,
				})
			end

			slot.MouseButton1Click:Connect(function()
				sortMenu.Visible = false
				local nextUid: string? = if ClientState.HeldPetUid == entry.uid then nil else entry.uid
				ClientState.SetHeldPet(nextUid)
			end)

			table.insert(invSlotRefs, { uid = entry.uid, btn = slot, stroke = stroke })
		end

		updateInventorySelection()
	end

	for idx, opt in ipairs(SORT_OPTIONS) do
		local optBtn = Instance.new("TextButton")
		optBtn.Name = "Sort_" .. opt.key
		optBtn.LayoutOrder = idx
		optBtn.Text = ""
		optBtn.AutoButtonColor = false
		optBtn.Size = UDim2.new(1, 0, 0, 31)
		optBtn.BackgroundColor3 = Color3.fromRGB(36, 40, 48)
		optBtn.ZIndex = 29
		optBtn.Parent = sortMenu
		UIStyle.Corner(optBtn, 8)
		local optStroke = UIStyle.Stroke(optBtn, 1.5, UIStyle.Colors.StrokeDark)

		if opt.icon == "cash" then
			local ic = Instance.new("ImageLabel")
			ic.Size = UDim2.fromOffset(20, 20)
			ic.Position = UDim2.new(0, 8, 0.5, 0)
			ic.AnchorPoint = Vector2.new(0, 0.5)
			ic.BackgroundTransparency = 1
			ic.Image = IconImages.Cash
			ic.ScaleType = Enum.ScaleType.Fit
			ic.ZIndex = 30
			ic.Parent = optBtn
		else
			UIStyle.Text({
				Parent = optBtn,
				Text = if opt.icon == "star" then "★" else "✦",
				Size = UDim2.fromOffset(20, 20),
				Position = UDim2.new(0, 8, 0.5, 0),
				AnchorPoint = Vector2.new(0, 0.5),
				Color = if opt.icon == "star" then UIStyle.Colors.YellowA else Color3.fromRGB(255, 225, 120),
				StrokeThickness = 1.5,
				ZIndex = 30,
			})
		end

		UIStyle.Text({
			Parent = optBtn,
			Text = opt.label,
			Size = UDim2.new(1, -60, 0.78, 0),
			Position = UDim2.new(0, 34, 0.5, 0),
			AnchorPoint = Vector2.new(0, 0.5),
			AlignX = Enum.TextXAlignment.Left,
			StrokeThickness = 1.8,
			ZIndex = 30,
		})

		local arrowLbl = UIStyle.Text({
			Parent = optBtn,
			Text = "▼",
			Size = UDim2.fromOffset(18, 18),
			Position = UDim2.new(1, -8, 0.5, 0),
			AnchorPoint = Vector2.new(1, 0.5),
			Color = Color3.new(1, 1, 1),
			StrokeThickness = 1.5,
			ZIndex = 30,
		})

		table.insert(sortOptRows, { key = opt.key, stroke = optStroke, arrowLbl = arrowLbl })

		optBtn.MouseButton1Click:Connect(function()
			if currentSortKey == opt.key then
				currentSortDesc = not currentSortDesc
			else
				currentSortKey = opt.key
				currentSortDesc = true
			end
			updateSortUI()
			renderInventoryDrawer()
		end)
	end
	updateSortUI()

	sortBtn.MouseButton1Click:Connect(function()
		sortMenu.Visible = not sortMenu.Visible
	end)

	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		renderInventoryDrawer()
	end)

	ClientState.OnHeldPetChanged(function()
		updateInventorySelection()
	end)

	ClientState.OnBackpackOpenChanged(function(open: boolean)
		invDrawer.Visible = open
		if not open then
			sortMenu.Visible = false
		else
			for _, child in ipairs(rootGui:GetChildren()) do
				if child:IsA("Frame") and child.Visible and string.sub(child.Name, -5) == "Modal" then
					child.Visible = false
				end
			end
			renderInventoryDrawer()
		end
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Backquote and ClientState.HudVisible and ClientState.HotbarVisible then
			for _, child in ipairs(rootGui:GetChildren()) do
				if child:IsA("Frame") and child.Visible and string.sub(child.Name, -5) == "Modal" then
					return
				end
			end
			ClientState.ToggleBackpack()
		end
	end)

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

		-- Shop button now opens the Gamepasses / Robux Shop (Trails have their own button)
		shopBadge.Visible = false

		-- Aura multiplier badge on right-side Auras button
		local aura = AurasConfig.Get(data.EquippedAura)
		local multLabel = formatMult(aura.XpMultiplier)
		auraTileBadge.Visible = true
		if auraTileBadgeText then
			auraTileBadgeText.Text = multLabel
		end

		-- Top 10 unplaced backpack pets for Hotbar Slots 1..0
		local placedByUid: { [string]: boolean } = {}
		for _, placedUid in pairs(data.PlacedPets or {}) do
			if typeof(placedUid) == "string" then
				placedByUid[placedUid] = true
			end
		end

		local petsList: { { uid: string, pet: any } } = {}
		for uid, pet in pairs(data.PetInventory or {}) do
			if typeof(pet) == "table" and not placedByUid[uid] then
				table.insert(petsList, { uid = uid, pet = pet })
			end
		end
		table.sort(petsList, function(a, b)
			local incA = a.pet.finalIncome or 0
			local incB = b.pet.finalIncome or 0
			if incA == incB then
				return tostring(a.uid) < tostring(b.uid)
			end
			return incA > incB
		end)
		currentBagList = petsList

		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		for idx, s in ipairs(hotbarSlots) do
			local entry = petsList[idx]
			if entry then
				local pet = entry.pet
				s.petUid = entry.uid
				s.topLbl.Text = "$" .. NumberFormat.Format(pet.finalIncome or 0) .. "/s"
				local mut = if typeof(pet.mutation) == "string" and pet.mutation ~= "None" then pet.mutation else ""
				s.mutLbl.Text = if mut ~= "" then string.upper(mut) else ""
				local petCfg = if typeof(pet.petId) == "string" then PetsConfig.Get(pet.petId) else nil
				local mName = pet.modelName or (if petCfg then petCfg.ModelName else "")
				local renderKey = mName .. "|" .. mut
				if renderKey ~= s.lastRenderKey then
					local modelTpl = if animalsFolder and mName ~= "" then animalsFolder:FindFirstChild(mName) else nil
					if modelTpl then
						UIStyle.ShowModelInViewport(s.vp, modelTpl, 25, mut)
						s.lastRenderKey = renderKey
					else
						UIStyle.ShowModelInViewport(s.vp, nil)
						s.lastRenderKey = ""
					end
				end
			else
				s.petUid = nil
				s.topLbl.Text = ""
				s.mutLbl.Text = ""
				if s.lastRenderKey ~= "" then
					UIStyle.ShowModelInViewport(s.vp, nil)
					s.lastRenderKey = ""
				end
			end
		end
		updateHotbarSelection()

		if invDrawer.Visible then
			renderInventoryDrawer()
		end

		if indexPanel.Visible then
			renderIndex()
		end
	end

	ReplicatedStorage.ChildAdded:Connect(function(child)
		if child.Name == "Animals" then
			refresh(ClientState.Data)
		end
	end)

	ClientState.OnChanged(refresh)
	ClientState.OnRewardsChanged(function()
		refresh(ClientState.Data)
	end)
	refresh(ClientState.Data)
end

return HUDController
