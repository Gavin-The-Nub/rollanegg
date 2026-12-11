--!strict
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local IconImages = require(Config:WaitForChild("IconImages"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local SettingsUpdate = Remotes:WaitForChild("Settings_Update") :: RemoteFunction
local SettingsRedeemCode = Remotes:WaitForChild("Settings_RedeemCode") :: RemoteFunction

local SettingsController = {}

local MIN_WALK_SPEED = 16
local MAX_WALK_SPEED = 30
local INVOKE_COOLDOWN = 0.18

local HEADER_TOP = Color3.fromRGB(145, 166, 206)
local HEADER_BOT = Color3.fromRGB(108, 128, 172)
local CARD_TOP = Color3.fromRGB(32, 38, 46)
local CARD_BOT = Color3.fromRGB(22, 26, 32)
local OFF_TOP = Color3.fromRGB(72, 78, 92)
local OFF_BOT = Color3.fromRGB(48, 52, 62)

local DEFAULT_SETTINGS = {
	MusicEnabled = true,
	MusicVolume = 100,
	SoundsEnabled = true,
	SoundsVolume = 100,
	WalkSpeed = 24,
	Graphics = "High",
	OtherAnimals = "Show",
	YourAnimals = "Show",
	Cutscenes = "Full",
	AutoSell = {},
}

local function copyDefaultSettings(): { [string]: any }
	local copy: { [string]: any } = {}
	for k, v in pairs(DEFAULT_SETTINGS) do
		copy[k] = if typeof(v) == "table" then {} else v
	end
	return copy
end

local function ensureSettings(): { [string]: any }
	local data = ClientState.Data
	if typeof(data) ~= "table" then
		return copyDefaultSettings()
	end
	if typeof(data.Settings) ~= "table" then
		data.Settings = copyDefaultSettings()
	end
	return data.Settings
end

local function readSetting(key: string): any
	local s = if typeof(ClientState.Data) == "table" and typeof(ClientState.Data.Settings) == "table"
		then ClientState.Data.Settings
		else nil
	if s and s[key] ~= nil then
		return s[key]
	end
	return (DEFAULT_SETTINGS :: { [string]: any })[key]
end

-- =========================================================================
-- Coalescing Remote Sender (respects 0.15s server cooldown)
-- =========================================================================
local function createSettingsSender()
	local pendingScalars: { [string]: any } = {}
	local pendingAutoSell: { [string]: boolean } = {}
	local pendingAllOff = false
	local scalarOverrides: { [string]: any } = {}
	local autoSellOverrides: { [string]: boolean } = {}
	local allOffOverride = false
	local isFlushing = false
	local lastInvokeTime = 0

	local function hasWork(): boolean
		return pendingAllOff or next(pendingAutoSell) ~= nil or next(pendingScalars) ~= nil
	end

	local function takeNextBatch(): ({ [string]: any }?, string?, boolean?)
		if not hasWork() then
			return nil, nil, nil
		end
		local patch: { [string]: any } = {}
		for k, v in pairs(pendingScalars) do
			patch[k] = v
			pendingScalars[k] = nil
		end
		local sentRarity: string? = nil
		local sentRarityEnabled: boolean? = nil

		if pendingAllOff then
			pendingAllOff = false
			patch.AutoSellAllOff = true
		elseif next(pendingAutoSell) ~= nil then
			local rName, enabled = next(pendingAutoSell)
			if rName ~= nil then
				pendingAutoSell[rName] = nil
				sentRarity = rName
				sentRarityEnabled = enabled
				patch.AutoSellRarity = { rarity = rName, enabled = enabled }
			end
		end
		return patch, sentRarity, sentRarityEnabled
	end

	local function flushLoop()
		while hasWork() do
			local elapsed = os.clock() - lastInvokeTime
			if elapsed < INVOKE_COOLDOWN then
				task.wait(INVOKE_COOLDOWN - elapsed)
			else
				-- Small coalescing window for burst clicks
				task.wait(0.03)
			end
			local patch, sentRarity, sentRarityEnabled = takeNextBatch()
			if not patch then
				break
			end
			local ok, res = pcall(function()
				return SettingsUpdate:InvokeServer(patch)
			end)
			lastInvokeTime = os.clock()
			if not ok or not (typeof(res) == "table" and res.ok) then
				local errMsg = if typeof(res) == "table" and typeof(res.error) == "string"
					then res.error
					else "Failed to save setting"
				ClientState.Notify(errMsg, Color3.fromRGB(255, 95, 95))
			end
			-- Clear overrides only if newer edits haven't overwritten them while in flight
			for k, sentVal in pairs(patch) do
				if k ~= "AutoSellAllOff" and k ~= "AutoSellRarity" and scalarOverrides[k] == sentVal then
					scalarOverrides[k] = nil
				end
			end
			if not pendingAllOff and next(pendingAutoSell) == nil then
				allOffOverride = false
			end
			if sentRarity ~= nil and pendingAutoSell[sentRarity] == nil and autoSellOverrides[sentRarity] == sentRarityEnabled then
				autoSellOverrides[sentRarity] = nil
			end
		end
		isFlushing = false
	end

	local function ensureFlush()
		if not isFlushing then
			isFlushing = true
			task.spawn(flushLoop)
		end
	end

	return {
		SetPreviewOverride = function(key: string, value: any)
			scalarOverrides[key] = value
		end,
		QueueScalar = function(key: string, value: any)
			pendingScalars[key] = value
			scalarOverrides[key] = value
			ensureFlush()
		end,
		QueueAutoSellRarity = function(rarity: string, enabled: boolean)
			pendingAutoSell[rarity] = enabled
			autoSellOverrides[rarity] = enabled
			ensureFlush()
		end,
		QueueAutoSellAllOff = function()
			pendingAllOff = true
			table.clear(pendingAutoSell)
			allOffOverride = true
			table.clear(autoSellOverrides)
			ensureFlush()
		end,
		ApplyOverridesToSettings = function(s: { [string]: any })
			for k, v in pairs(scalarOverrides) do
				s[k] = v
			end
			if allOffOverride then
				s.AutoSell = {}
			end
			if next(autoSellOverrides) ~= nil then
				if typeof(s.AutoSell) ~= "table" then
					s.AutoSell = {}
				end
				for rName, enabled in pairs(autoSellOverrides) do
					s.AutoSell[rName] = if enabled then true else nil
				end
			end
		end,
	}
end

-- =========================================================================
-- Live Client Effects (Audio, WalkSpeed, Graphics, Plot Animal Visibility)
-- =========================================================================
local savedEffectEnabled: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local lastAppliedGraphics: string? = nil

local function applyWalkSpeed(speed: number)
	local lp = Players.LocalPlayer
	local char = if lp then lp.Character else nil
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and humanoid.WalkSpeed > 0 then
		humanoid.WalkSpeed = math.clamp(math.floor(speed + 0.5), MIN_WALK_SPEED, MAX_WALK_SPEED)
	end
end

local function suppressEffectInstance(inst: Instance)
	if inst:IsA("ParticleEmitter") or inst:IsA("Trail") then
		if savedEffectEnabled[inst] == nil then
			savedEffectEnabled[inst] = inst.Enabled
		end
		inst.Enabled = false
	end
end

local function applyGraphics(mode: string)
	local isHigh = mode ~= "Low"
	Lighting.GlobalShadows = isHigh
	if mode == lastAppliedGraphics then
		return
	end
	lastAppliedGraphics = mode
	if not isHigh then
		for _, desc in ipairs(Workspace:GetDescendants()) do
			suppressEffectInstance(desc)
		end
	else
		for inst, prevEnabled in pairs(savedEffectEnabled) do
			if inst.Parent ~= nil and (inst:IsA("ParticleEmitter") or inst:IsA("Trail")) then
				inst.Enabled = prevEnabled
			end
		end
		table.clear(savedEffectEnabled)
	end
end

local function applyPetLeafHidden(desc: Instance, hidden: boolean)
	if desc:IsA("BasePart") then
		desc.LocalTransparencyModifier = if hidden then 1 else 0
	elseif desc:IsA("Highlight") or desc:IsA("BillboardGui") then
		desc.Enabled = not hidden
	elseif desc:IsA("Texture") or desc:IsA("Decal") then
		if hidden then
			if desc:GetAttribute("OrigTransparency") == nil then
				desc:SetAttribute("OrigTransparency", desc.Transparency)
			end
			desc.Transparency = 1
		else
			local orig = desc:GetAttribute("OrigTransparency")
			if typeof(orig) == "number" then
				desc.Transparency = orig
			end
		end
	end
end

local function setPetVisualHidden(petVisual: Instance, hidden: boolean)
	for _, desc in ipairs(petVisual:GetDescendants()) do
		applyPetLeafHidden(desc, hidden)
	end
end

local function applyPadHidden(pad: Instance, hidden: boolean)
	for _, child in ipairs(pad:GetChildren()) do
		if child.Name == "PetVisual" then
			setPetVisualHidden(child, hidden)
		elseif child:IsA("Highlight") or child:IsA("BillboardGui") then
			child.Enabled = not hidden
		end
	end
end

local function isOwnPlot(plotModel: Instance, localPlayer: Player?): boolean
	if not localPlayer then
		return false
	end
	local ownerId = plotModel:GetAttribute("OwnerUserId")
	if typeof(ownerId) == "number" and ownerId ~= 0 then
		return ownerId == localPlayer.UserId
	end
	local myIdx = localPlayer:GetAttribute("PlotIndex")
	return typeof(myIdx) == "number" and myIdx > 0 and plotModel.Name == ("Plot_" .. tostring(myIdx))
end

local function applyPlotAnimalVisibility(plotModel: Instance, yourAnimals: string, otherAnimals: string)
	local hidden = if isOwnPlot(plotModel, Players.LocalPlayer)
		then (yourAnimals == "Hide")
		else (otherAnimals == "Hide")

	local padsFolder = plotModel:FindFirstChild("Pads")
	if padsFolder then
		for _, pad in ipairs(padsFolder:GetChildren()) do
			applyPadHidden(pad, hidden)
		end
	end
	for _, child in ipairs(plotModel:GetChildren()) do
		if string.sub(child.Name, 1, 6) == "Stand_" then
			applyPadHidden(child, hidden)
		end
	end
end

local function applyAllPlotsAnimalVisibility(yourAnimals: string, otherAnimals: string)
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then
		return
	end
	for _, plotModel in ipairs(plots:GetChildren()) do
		applyPlotAnimalVisibility(plotModel, yourAnimals, otherAnimals)
	end
end

-- =========================================================================
-- Vector Icon Builders (zero external image strings)
-- =========================================================================
local function makeBar(
	parent: Instance,
	size: UDim2,
	pos: UDim2,
	color: Color3,
	z: number,
	rotation: number?,
	corner: number?,
	stroke: number?
): Frame
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Rotation = rotation or 0
	f.ZIndex = z
	f.Parent = parent
	if corner and corner > 0 then
		UIStyle.Corner(f, corner)
	end
	if stroke and stroke > 0 then
		UIStyle.Stroke(f, stroke)
	end
	return f
end

local function buildMusicIcon(slot: Frame)
	local pink = Color3.fromRGB(255, 110, 195)
	makeBar(slot, UDim2.fromOffset(12, 9), UDim2.fromOffset(14, 32), pink, 44, -15, 6, 2)
	makeBar(slot, UDim2.fromOffset(12, 9), UDim2.fromOffset(30, 29), pink, 44, -15, 6, 2)
	makeBar(slot, UDim2.fromOffset(4, 21), UDim2.fromOffset(18, 21), pink, 43, 0, 2, 2)
	makeBar(slot, UDim2.fromOffset(4, 21), UDim2.fromOffset(34, 18), pink, 43, 0, 2, 2)
	makeBar(slot, UDim2.fromOffset(21, 6), UDim2.fromOffset(26, 10), pink, 45, -10, 3, 2)
end

local function buildSoundsIcon(slot: Frame)
	local bodyCol = Color3.fromRGB(165, 220, 255)
	local waveCol = Color3.fromRGB(115, 240, 255)
	makeBar(slot, UDim2.fromOffset(10, 14), UDim2.fromOffset(11, 22), bodyCol, 44, 0, 3, 2)
	makeBar(slot, UDim2.fromOffset(12, 24), UDim2.fromOffset(19, 22), bodyCol, 43, 0, 4, 2)
	makeBar(slot, UDim2.fromOffset(4, 13), UDim2.fromOffset(30, 22), waveCol, 44, 0, 2, 1.5)
	makeBar(slot, UDim2.fromOffset(4, 22), UDim2.fromOffset(37, 22), waveCol, 44, 0, 2, 1.5)
end

local function buildWalkSpeedIcon(slot: Frame)
	local shoeBlue = Color3.fromRGB(85, 200, 255)
	local soleWhite = Color3.fromRGB(240, 245, 255)
	makeBar(slot, UDim2.fromOffset(10, 3), UDim2.fromOffset(8, 17), Color3.fromRGB(255, 230, 95), 43, 0, 2, 1.5)
	makeBar(slot, UDim2.fromOffset(7, 3), UDim2.fromOffset(9, 24), Color3.fromRGB(255, 230, 95), 43, 0, 2, 1.5)
	makeBar(slot, UDim2.fromOffset(12, 12), UDim2.fromOffset(21, 17), shoeBlue, 43, 0, 4, 2)
	makeBar(slot, UDim2.fromOffset(24, 11), UDim2.fromOffset(26, 23), shoeBlue, 44, 0, 5, 2)
	makeBar(slot, UDim2.fromOffset(26, 6), UDim2.fromOffset(26, 29), soleWhite, 45, 0, 3, 2)
end

local function buildGraphicsIcon(slot: Frame)
	local gold = Color3.fromRGB(255, 220, 55)
	makeBar(slot, UDim2.fromOffset(10, 20), UDim2.fromOffset(24, 14), gold, 44, 26, 3, 2)
	makeBar(slot, UDim2.fromOffset(16, 6), UDim2.fromOffset(23, 22), gold, 45, 0, 2, 0)
	makeBar(slot, UDim2.fromOffset(10, 20), UDim2.fromOffset(21, 30), gold, 44, 26, 3, 2)
end

local function buildLeafIcon(slot: Frame)
	local green = Color3.fromRGB(95, 235, 95)
	local darkGreen = Color3.fromRGB(40, 145, 50)
	makeBar(slot, UDim2.fromOffset(28, 18), UDim2.fromOffset(23, 21), green, 43, -28, 10, 2)
	makeBar(slot, UDim2.fromOffset(22, 3), UDim2.fromOffset(20, 24), darkGreen, 44, -28, 2, 0)
	makeBar(slot, UDim2.fromOffset(8, 3), UDim2.fromOffset(10, 32), darkGreen, 43, -38, 2, 1.5)
end

local function buildCutscenesIcon(slot: Frame)
	local orange = Color3.fromRGB(255, 195, 65)
	makeBar(slot, UDim2.fromOffset(13, 5), UDim2.fromOffset(14, 17), orange, 44, 34, 2, 1.5)
	makeBar(slot, UDim2.fromOffset(13, 5), UDim2.fromOffset(14, 25), orange, 44, -34, 2, 1.5)
	makeBar(slot, UDim2.fromOffset(13, 5), UDim2.fromOffset(29, 17), orange, 44, 34, 2, 1.5)
	makeBar(slot, UDim2.fromOffset(13, 5), UDim2.fromOffset(29, 25), orange, 44, -34, 2, 1.5)
end

local function buildTicketIcon(slot: Frame)
	local ticket = makeBar(slot, UDim2.fromOffset(34, 22), UDim2.fromOffset(22, 22), Color3.new(1, 1, 1), 43, -12, 5, 2.2)
	UIStyle.Gradient(ticket, UIStyle.Colors.YellowA, UIStyle.Colors.YellowB, 90)
	local inner = Instance.new("Frame")
	inner.Size = UDim2.new(1, -8, 1, -8)
	inner.Position = UDim2.fromScale(0.5, 0.5)
	inner.AnchorPoint = Vector2.new(0.5, 0.5)
	inner.BackgroundTransparency = 1
	inner.ZIndex = 44
	inner.Parent = ticket
	UIStyle.Corner(inner, 3)
	UIStyle.Stroke(inner, 1.5, Color3.fromRGB(165, 95, 10))
end

local VECTOR_ICON_BUILDERS: { [string]: (Frame) -> () } = {
	Music = buildMusicIcon,
	Sounds = buildSoundsIcon,
	WalkSpeed = buildWalkSpeedIcon,
	Graphics = buildGraphicsIcon,
	Leaf = buildLeafIcon,
	Cutscenes = buildCutscenesIcon,
	Ticket = buildTicketIcon,
}

-- =========================================================================
-- Setting Card & Control Builders
-- =========================================================================
local function createSettingCard(parent: Instance, order: number, height: number): Frame
	local card = Instance.new("Frame")
	card.Name = "SettingCard_" .. tostring(order)
	card.Size = UDim2.new(1, -10, 0, height)
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.LayoutOrder = order
	card.ZIndex = 42
	card.Parent = parent
	UIStyle.Corner(card, 12)
	UIStyle.Stroke(card, 2.5, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(card, CARD_TOP, CARD_BOT, 90)
	return card
end

local function createIconContainer(card: Frame, pos: UDim2, anchor: Vector2, vectorKind: string?, imageAsset: string?): Frame
	local slot = Instance.new("Frame")
	slot.Size = UDim2.fromOffset(44, 44)
	slot.Position = pos
	slot.AnchorPoint = anchor
	slot.BackgroundTransparency = 1
	slot.ZIndex = 43
	slot.Parent = card
	if vectorKind and VECTOR_ICON_BUILDERS[vectorKind] then
		VECTOR_ICON_BUILDERS[vectorKind](slot)
	elseif imageAsset then
		local img = Instance.new("ImageLabel")
		img.Size = UDim2.fromScale(1, 1)
		img.BackgroundTransparency = 1
		img.Image = imageAsset
		img.ScaleType = Enum.ScaleType.Fit
		img.ZIndex = 44
		img.Parent = slot
	end
	return slot
end

local function setGlossButtonColors(btn: TextButton, topCol: Color3, botCol: Color3)
	local grad = btn:FindFirstChildOfClass("UIGradient")
	if grad then
		grad.Color = ColorSequence.new(topCol, botCol)
	end
end

local function createTogglePair(
	card: Frame,
	leftLabel: string,
	rightLabel: string,
	onPickLeft: (boolean) -> ()
): (boolean) -> ()
	local holder = Instance.new("Frame")
	holder.Size = UDim2.fromOffset(162, 36)
	holder.Position = UDim2.new(1, -12, 0.5, 0)
	holder.AnchorPoint = Vector2.new(1, 0.5)
	holder.BackgroundTransparency = 1
	holder.ZIndex = 43
	holder.Parent = card

	local leftBtn = UIStyle.GlossButton({
		Parent = holder,
		Text = leftLabel,
		Size = UDim2.fromOffset(77, 34),
		Position = UDim2.fromOffset(0, 1),
		TopColor = UIStyle.Colors.GreenA,
		BottomColor = UIStyle.Colors.GreenB,
		Corner = 9,
		Stroke = 2.5,
		TextStroke = 2,
		ZIndex = 44,
	})
	local rightBtn = UIStyle.GlossButton({
		Parent = holder,
		Text = rightLabel,
		Size = UDim2.fromOffset(77, 34),
		Position = UDim2.fromOffset(85, 1),
		TopColor = OFF_TOP,
		BottomColor = OFF_BOT,
		Corner = 9,
		Stroke = 2.5,
		TextStroke = 2,
		ZIndex = 44,
	})

	leftBtn.MouseButton1Click:Connect(function()
		onPickLeft(true)
	end)
	rightBtn.MouseButton1Click:Connect(function()
		onPickLeft(false)
	end)

	return function(isLeftActive: boolean)
		if isLeftActive then
			setGlossButtonColors(leftBtn, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
			setGlossButtonColors(rightBtn, OFF_TOP, OFF_BOT)
		else
			setGlossButtonColors(leftBtn, OFF_TOP, OFF_BOT)
			setGlossButtonColors(rightBtn, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
		end
	end
end

local function createToggleCard(props: {
	Parent: Instance,
	Order: number,
	IconKind: string,
	Title: string,
	Subtitle: string,
	LeftLabel: string,
	RightLabel: string,
	OnSelect: (boolean) -> (),
}): (boolean) -> ()
	local card = createSettingCard(props.Parent, props.Order, 74)
	createIconContainer(card, UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5), props.IconKind, nil)

	UIStyle.Text({
		Parent = card,
		Text = props.Title,
		Size = UDim2.new(1, -252, 0, 26),
		Position = UDim2.fromOffset(66, 8),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local sub = UIStyle.Text({
		Parent = card,
		Text = props.Subtitle,
		Size = UDim2.new(1, -252, 0, 32),
		Position = UDim2.fromOffset(66, 35),
		Color = Color3.fromRGB(190, 202, 220),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 1.8,
		ZIndex = 43,
	})
	sub.TextWrapped = true

	return createTogglePair(card, props.LeftLabel, props.RightLabel, props.OnSelect)
end

local function createSliderCard(props: {
	Parent: Instance,
	Order: number,
	IconKind: string,
	Title: string,
	Min: number,
	Max: number,
	Step: number,
	FormatValue: (number) -> string,
	HasOnOff: boolean,
	OnToggleEnabled: (() -> ())?,
	OnPreview: (number) -> (),
	OnCommit: (number) -> (),
}): (number, boolean?) -> ()
	local card = createSettingCard(props.Parent, props.Order, 90)
	createIconContainer(card, UDim2.fromOffset(12, 6), Vector2.zero, props.IconKind, nil)

	UIStyle.Text({
		Parent = card,
		Text = props.Title,
		Size = UDim2.fromOffset(160, 28),
		Position = UDim2.fromOffset(64, 10),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local readoutLbl = UIStyle.Text({
		Parent = card,
		Text = props.FormatValue(props.Max),
		Size = UDim2.fromOffset(74, 28),
		Position = UDim2.new(1, if props.HasOnOff then -102 else -14, 0, 10),
		AnchorPoint = Vector2.new(1, 0),
		Color = UIStyle.Colors.YellowA,
		AlignX = Enum.TextXAlignment.Right,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local toggleBtn: TextButton? = nil
	if props.HasOnOff then
		local btn = UIStyle.GlossButton({
			Parent = card,
			Text = "ON",
			Size = UDim2.fromOffset(76, 30),
			Position = UDim2.new(1, -14, 0, 9),
			AnchorPoint = Vector2.new(1, 0),
			TopColor = UIStyle.Colors.GreenA,
			BottomColor = UIStyle.Colors.GreenB,
			Corner = 9,
			Stroke = 2.5,
			TextStroke = 2,
			ZIndex = 44,
		})
		btn.MouseButton1Click:Connect(function()
			if props.OnToggleEnabled then
				props.OnToggleEnabled()
			end
		end)
		toggleBtn = btn
	end

	local minusBtn = UIStyle.GlossButton({
		Parent = card,
		Text = "-",
		Size = UDim2.fromOffset(32, 28),
		Position = UDim2.fromOffset(64, 51),
		TopColor = OFF_TOP,
		BottomColor = OFF_BOT,
		Corner = 8,
		Stroke = 2,
		TextStroke = 2,
		ZIndex = 44,
	})

	local track = Instance.new("TextButton")
	track.Name = "SliderTrack"
	track.Text = ""
	track.AutoButtonColor = false
	track.Size = UDim2.new(1, -158, 0, 22)
	track.Position = UDim2.fromOffset(104, 54)
	track.BackgroundColor3 = Color3.fromRGB(18, 22, 28)
	track.ZIndex = 43
	track.Parent = card
	UIStyle.Corner(track, 9)
	UIStyle.Stroke(track, 2.2)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.ZIndex = 44
	fill.Parent = track
	UIStyle.Corner(fill, 9)
	UIStyle.Gradient(fill, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB, 90)

	local plusBtn = UIStyle.GlossButton({
		Parent = card,
		Text = "+",
		Size = UDim2.fromOffset(32, 28),
		Position = UDim2.new(1, -14, 0, 51),
		AnchorPoint = Vector2.new(1, 0),
		TopColor = OFF_TOP,
		BottomColor = OFF_BOT,
		Corner = 8,
		Stroke = 2,
		TextStroke = 2,
		ZIndex = 44,
	})

	local currentVal = props.Max
	local dragging = false

	local function applyVisual(val: number)
		currentVal = math.clamp(math.floor(val + 0.5), props.Min, props.Max)
		local span = math.max(1, props.Max - props.Min)
		local frac = math.clamp((currentVal - props.Min) / span, 0, 1)
		fill.Size = UDim2.fromScale(frac, 1)
		readoutLbl.Text = props.FormatValue(currentVal)
	end

	local function valFromX(screenX: number): number
		local rel = math.clamp((screenX - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
		return math.clamp(math.floor(props.Min + rel * (props.Max - props.Min) + 0.5), props.Min, props.Max)
	end

	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			local v = valFromX(input.Position.X)
			applyVisual(v)
			props.OnPreview(v)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local v = valFromX(input.Position.X)
			applyVisual(v)
			props.OnPreview(v)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			local v = valFromX(input.Position.X)
			applyVisual(v)
			props.OnCommit(v)
		end
	end)

	minusBtn.MouseButton1Click:Connect(function()
		local v = math.clamp(currentVal - props.Step, props.Min, props.Max)
		if v == currentVal then
			return
		end
		applyVisual(v)
		props.OnPreview(v)
		props.OnCommit(v)
	end)
	plusBtn.MouseButton1Click:Connect(function()
		local v = math.clamp(currentVal + props.Step, props.Min, props.Max)
		if v == currentVal then
			return
		end
		applyVisual(v)
		props.OnPreview(v)
		props.OnCommit(v)
	end)

	return function(newVal: number, enabled: boolean?)
		if not dragging then
			applyVisual(newVal)
		end
		if toggleBtn and enabled ~= nil then
			toggleBtn.Text = if enabled then "ON" else "OFF"
			if enabled then
				setGlossButtonColors(toggleBtn, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
			else
				setGlossButtonColors(toggleBtn, UIStyle.Colors.RedA, UIStyle.Colors.RedB)
			end
		end
	end
end

local function createAutoSellCard(
	parent: Instance,
	order: number,
	onToggleRarity: (string) -> (),
	onAllOff: () -> ()
): ({ [string]: boolean }) -> ()
	local card = createSettingCard(parent, order, 176)
	createIconContainer(card, UDim2.fromOffset(12, 8), Vector2.zero, nil, IconImages.Cash)

	UIStyle.Text({
		Parent = card,
		Text = "Auto Sell",
		Size = UDim2.new(1, -80, 0, 24),
		Position = UDim2.fromOffset(66, 6),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local sub = UIStyle.Text({
		Parent = card,
		Text = "Rolls of the rarities you pick sell straight away. New and mutated animals are kept.",
		Size = UDim2.new(1, -80, 0, 28),
		Position = UDim2.fromOffset(66, 30),
		Color = Color3.fromRGB(190, 202, 220),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 1.6,
		ZIndex = 43,
	})
	sub.TextWrapped = true

	local gridHolder = Instance.new("Frame")
	gridHolder.Position = UDim2.fromOffset(12, 64)
	gridHolder.Size = UDim2.new(1, -24, 0, 102)
	gridHolder.BackgroundTransparency = 1
	gridHolder.ZIndex = 43
	gridHolder.Parent = card

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(98, 30)
	grid.CellPadding = UDim2.fromOffset(6, 6)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = gridHolder

	local rarityBtns: { [string]: { btn: TextButton, color: Color3 } } = {}
	for idx, r in ipairs(RarityConfig.List) do
		local rBtn = UIStyle.GlossButton({
			Parent = gridHolder,
			Text = r.Name,
			Size = UDim2.fromOffset(98, 30),
			TopColor = OFF_TOP,
			BottomColor = OFF_BOT,
			Corner = 8,
			Stroke = 2,
			TextStroke = 2,
			ZIndex = 44,
		})
		rBtn.LayoutOrder = idx
		rBtn.TextColor3 = r.Color
		rBtn.MouseButton1Click:Connect(function()
			onToggleRarity(r.Name)
		end)
		rarityBtns[r.Name] = { btn = rBtn, color = r.Color }
	end

	local allOffBtn = UIStyle.GlossButton({
		Parent = gridHolder,
		Text = "ALL OFF",
		Size = UDim2.fromOffset(98, 30),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 8,
		Stroke = 2.2,
		TextStroke = 2,
		ZIndex = 44,
	})
	allOffBtn.LayoutOrder = #RarityConfig.List + 1
	allOffBtn.MouseButton1Click:Connect(onAllOff)

	return function(autoSellMap: { [string]: boolean })
		for rName, entry in pairs(rarityBtns) do
			local active = autoSellMap[rName] == true
			local stroke = entry.btn:FindFirstChildOfClass("UIStroke")
			if active then
				setGlossButtonColors(entry.btn, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
				entry.btn.TextColor3 = Color3.new(1, 1, 1)
				if stroke then
					stroke.Color = Color3.fromRGB(35, 120, 20)
				end
			else
				setGlossButtonColors(entry.btn, OFF_TOP, OFF_BOT)
				entry.btn.TextColor3 = entry.color
				if stroke then
					stroke.Color = UIStyle.Colors.StrokeDark
				end
			end
		end
	end
end

local function createCodesCard(parent: Instance, order: number, onRedeem: (string, () -> ()) -> ())
	local card = createSettingCard(parent, order, 68)
	createIconContainer(card, UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5), "Ticket", nil)

	UIStyle.Text({
		Parent = card,
		Text = "Codes",
		Size = UDim2.fromOffset(76, 32),
		Position = UDim2.new(0, 66, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local codeBox = Instance.new("TextBox")
	codeBox.Name = "CodeInput"
	codeBox.Size = UDim2.new(1, -274, 0, 36)
	codeBox.Position = UDim2.new(0, 148, 0.5, 0)
	codeBox.AnchorPoint = Vector2.new(0, 0.5)
	codeBox.BackgroundColor3 = Color3.fromRGB(16, 20, 26)
	codeBox.FontFace = UIStyle.Font
	codeBox.TextScaled = true
	codeBox.Text = ""
	codeBox.PlaceholderText = "Enter code"
	codeBox.PlaceholderColor3 = Color3.fromRGB(140, 150, 170)
	codeBox.TextColor3 = Color3.new(1, 1, 1)
	codeBox.ClearTextOnFocus = false
	codeBox.ZIndex = 43
	codeBox.Parent = card
	UIStyle.Corner(codeBox, 9)
	UIStyle.Stroke(codeBox, 2.2)

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = codeBox

	local redeemBtn = UIStyle.GlossButton({
		Parent = card,
		Text = "REDEEM",
		Size = UDim2.fromOffset(104, 36),
		Position = UDim2.new(1, -12, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.GreenA,
		BottomColor = UIStyle.Colors.GreenB,
		Corner = 9,
		Stroke = 2.5,
		TextStroke = 2,
		ZIndex = 44,
	})

	local function submit()
		onRedeem(codeBox.Text, function()
			codeBox.Text = ""
		end)
	end
	redeemBtn.MouseButton1Click:Connect(submit)
	codeBox.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			submit()
		end
	end)
end

-- =========================================================================
-- Public Init
-- =========================================================================
function SettingsController.Init(rootGui: ScreenGui): () -> ()
	lastAppliedGraphics = nil
	table.clear(savedEffectEnabled)
	local panel, header = UIStyle.ModalPanel(rootGui, "SettingsModal", 580, 440, "Settings", { HEADER_TOP, HEADER_BOT })

	local headerIcon = Instance.new("ImageLabel")
	headerIcon.Name = "SettingsIcon"
	headerIcon.Size = UDim2.fromOffset(44, 44)
	headerIcon.Position = UDim2.new(0, 8, 0.5, 0)
	headerIcon.AnchorPoint = Vector2.new(0, 0.5)
	headerIcon.BackgroundTransparency = 1
	headerIcon.Image = IconImages.Settings
	headerIcon.ScaleType = Enum.ScaleType.Fit
	headerIcon.ZIndex = 42
	headerIcon.Parent = header

	local headerTitle = header:FindFirstChildOfClass("TextLabel")
	if headerTitle then
		headerTitle.Position = UDim2.fromOffset(58, 4)
		headerTitle.Size = UDim2.new(0.65, 0, 0.82, 0)
	end

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -28, 1, -76)
	scroll.Position = UDim2.fromOffset(14, 64)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.ScrollBarThickness = 6
	scroll.ZIndex = 41
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local sender = createSettingsSender()

	-- 1. Music
	local setMusicUI: (number, boolean?) -> ()
	setMusicUI = createSliderCard({
		Parent = scroll,
		Order = 1,
		IconKind = "Music",
		Title = "Music",
		Min = 0,
		Max = 100,
		Step = 5,
		HasOnOff = true,
		FormatValue = function(v: number)
			return tostring(v) .. "%"
		end,
		OnToggleEnabled = function()
			local s = ensureSettings()
			local nextVal = not (s.MusicEnabled ~= false)
			s.MusicEnabled = nextVal
			local vol = math.clamp(math.floor((tonumber(s.MusicVolume) or 100) + 0.5), 0, 100)
			setMusicUI(vol, nextVal)
			ClientAudio.ApplyMusicVolume()
			sender.QueueScalar("MusicEnabled", nextVal)
		end,
		OnPreview = function(v: number)
			local s = ensureSettings()
			s.MusicVolume = v
			sender.SetPreviewOverride("MusicVolume", v)
			ClientAudio.ApplyMusicVolume()
		end,
		OnCommit = function(v: number)
			local s = ensureSettings()
			s.MusicVolume = v
			ClientAudio.ApplyMusicVolume()
			sender.QueueScalar("MusicVolume", v)
		end,
	})

	-- 2. Sounds
	local setSoundsUI: (number, boolean?) -> ()
	setSoundsUI = createSliderCard({
		Parent = scroll,
		Order = 2,
		IconKind = "Sounds",
		Title = "Sounds",
		Min = 0,
		Max = 100,
		Step = 5,
		HasOnOff = true,
		FormatValue = function(v: number)
			return tostring(v) .. "%"
		end,
		OnToggleEnabled = function()
			local s = ensureSettings()
			local nextVal = not (s.SoundsEnabled ~= false)
			s.SoundsEnabled = nextVal
			local vol = math.clamp(math.floor((tonumber(s.SoundsVolume) or 100) + 0.5), 0, 100)
			setSoundsUI(vol, nextVal)
			sender.QueueScalar("SoundsEnabled", nextVal)
		end,
		OnPreview = function(v: number)
			local s = ensureSettings()
			s.SoundsVolume = v
			sender.SetPreviewOverride("SoundsVolume", v)
		end,
		OnCommit = function(v: number)
			local s = ensureSettings()
			s.SoundsVolume = v
			sender.QueueScalar("SoundsVolume", v)
		end,
	})

	-- 3. Walk Speed
	local setWalkSpeedUI = createSliderCard({
		Parent = scroll,
		Order = 3,
		IconKind = "WalkSpeed",
		Title = "Walk Speed",
		Min = MIN_WALK_SPEED,
		Max = MAX_WALK_SPEED,
		Step = 1,
		HasOnOff = false,
		FormatValue = function(v: number)
			return tostring(v)
		end,
		OnPreview = function(v: number)
			local s = ensureSettings()
			s.WalkSpeed = v
			sender.SetPreviewOverride("WalkSpeed", v)
			applyWalkSpeed(v)
		end,
		OnCommit = function(v: number)
			local s = ensureSettings()
			s.WalkSpeed = v
			applyWalkSpeed(v)
			sender.QueueScalar("WalkSpeed", v)
		end,
	})

	-- 4. Graphics
	local setGraphicsUI: (boolean) -> ()
	setGraphicsUI = createToggleCard({
		Parent = scroll,
		Order = 4,
		IconKind = "Graphics",
		Title = "Graphics",
		Subtitle = "Pick LOW if the game lags: no shadows or particles.",
		LeftLabel = "HIGH",
		RightLabel = "LOW",
		OnSelect = function(isHigh: boolean)
			local mode = if isHigh then "High" else "Low"
			ensureSettings().Graphics = mode
			setGraphicsUI(isHigh)
			applyGraphics(mode)
			sender.QueueScalar("Graphics", mode)
		end,
	})

	-- 5. Other Animals
	local setOtherAnimalsUI: (boolean) -> ()
	setOtherAnimalsUI = createToggleCard({
		Parent = scroll,
		Order = 5,
		IconKind = "Leaf",
		Title = "Other Animals",
		Subtitle = "Hide other players' animals if the game lags.",
		LeftLabel = "SHOW",
		RightLabel = "HIDE",
		OnSelect = function(isShow: boolean)
			local mode = if isShow then "Show" else "Hide"
			ensureSettings().OtherAnimals = mode
			setOtherAnimalsUI(isShow)
			applyAllPlotsAnimalVisibility(readSetting("YourAnimals"), mode)
			sender.QueueScalar("OtherAnimals", mode)
		end,
	})

	-- 6. Your Animals
	local setYourAnimalsUI: (boolean) -> ()
	setYourAnimalsUI = createToggleCard({
		Parent = scroll,
		Order = 6,
		IconKind = "Leaf",
		Title = "Your Animals",
		Subtitle = "Hide the animals in your own plot. They still earn money.",
		LeftLabel = "SHOW",
		RightLabel = "HIDE",
		OnSelect = function(isShow: boolean)
			local mode = if isShow then "Show" else "Hide"
			ensureSettings().YourAnimals = mode
			setYourAnimalsUI(isShow)
			applyAllPlotsAnimalVisibility(mode, readSetting("OtherAnimals"))
			sender.QueueScalar("YourAnimals", mode)
		end,
	})

	-- 7. Cutscenes
	local setCutscenesUI: (boolean) -> ()
	setCutscenesUI = createToggleCard({
		Parent = scroll,
		Order = 7,
		IconKind = "Cutscenes",
		Title = "Cutscenes",
		Subtitle = "SHORT: no 1 in X count, your animal shows right away.",
		LeftLabel = "FULL",
		RightLabel = "SHORT",
		OnSelect = function(isFull: boolean)
			local mode = if isFull then "Full" else "Short"
			ensureSettings().Cutscenes = mode
			setCutscenesUI(isFull)
			sender.QueueScalar("Cutscenes", mode)
		end,
	})

	-- 8. Auto Sell
	local setAutoSellUI: ({ [string]: boolean }) -> ()
	setAutoSellUI = createAutoSellCard(scroll, 8, function(rarity: string)
		local s = ensureSettings()
		if typeof(s.AutoSell) ~= "table" then
			s.AutoSell = {}
		end
		local nextEnabled = s.AutoSell[rarity] ~= true
		s.AutoSell[rarity] = if nextEnabled then true else nil
		setAutoSellUI(s.AutoSell)
		sender.QueueAutoSellRarity(rarity, nextEnabled)
	end, function()
		local s = ensureSettings()
		s.AutoSell = {}
		setAutoSellUI(s.AutoSell)
		sender.QueueAutoSellAllOff()
	end)

	-- 9. Codes
	local isRedeeming = false
	createCodesCard(scroll, 9, function(rawCode: string, clearFn: () -> ())
		if isRedeeming then
			return
		end
		local trimmed = string.match(rawCode, "^%s*(.-)%s*$") or ""
		if trimmed == "" then
			ClientState.Notify("Enter a code first!", Color3.fromRGB(255, 195, 75))
			return
		end
		isRedeeming = true
		task.spawn(function()
			local ok, res = pcall(function()
				return SettingsRedeemCode:InvokeServer(trimmed)
			end)
			isRedeeming = false
			if ok and typeof(res) == "table" and res.ok then
				clearFn()
				ClientState.Notify("Redeemed: " .. tostring(res.summary or "Code!"), Color3.fromRGB(115, 255, 130))
			else
				local errMsg = if typeof(res) == "table" and typeof(res.error) == "string"
					then res.error
					else "Invalid or expired code"
				ClientState.Notify(errMsg, Color3.fromRGB(255, 95, 95))
			end
		end)
	end)

	-- Sync UI + live client effects from state
	local function syncAll()
		local s = ensureSettings()
		sender.ApplyOverridesToSettings(s)

		local musicEnabled = s.MusicEnabled ~= false
		local musicVol = math.clamp(math.floor((tonumber(s.MusicVolume) or 100) + 0.5), 0, 100)
		local soundsEnabled = s.SoundsEnabled ~= false
		local soundsVol = math.clamp(math.floor((tonumber(s.SoundsVolume) or 100) + 0.5), 0, 100)
		local walkSpeed = math.clamp(math.floor((tonumber(s.WalkSpeed) or 24) + 0.5), MIN_WALK_SPEED, MAX_WALK_SPEED)
		local graphics = if s.Graphics == "Low" then "Low" else "High"
		local otherAnimals = if s.OtherAnimals == "Hide" then "Hide" else "Show"
		local yourAnimals = if s.YourAnimals == "Hide" then "Hide" else "Show"
		local cutscenes = if s.Cutscenes == "Short" then "Short" else "Full"
		local autoSell = if typeof(s.AutoSell) == "table" then s.AutoSell else {}

		setMusicUI(musicVol, musicEnabled)
		setSoundsUI(soundsVol, soundsEnabled)
		setWalkSpeedUI(walkSpeed, nil)
		setGraphicsUI(graphics == "High")
		setOtherAnimalsUI(otherAnimals == "Show")
		setYourAnimalsUI(yourAnimals == "Show")
		setCutscenesUI(cutscenes == "Full")
		setAutoSellUI(autoSell)

		ClientAudio.ApplyMusicVolume()
		applyWalkSpeed(walkSpeed)
		applyGraphics(graphics)
		applyAllPlotsAnimalVisibility(yourAnimals, otherAnimals)
	end

	-- Re-apply live effects on dynamic Workspace / Plot / Character changes
	Workspace.DescendantAdded:Connect(function(desc: Instance)
		if readSetting("Graphics") == "Low" then
			suppressEffectInstance(desc)
		end
		local plots = Workspace:FindFirstChild("Plots")
		if plots and desc:IsDescendantOf(plots) then
			local cur: Instance? = desc
			local petVisual: Instance? = nil
			local padContainer: Instance? = nil
			local plotModel: Instance? = nil
			while cur and cur ~= plots do
				if petVisual == nil and cur.Name == "PetVisual" then
					petVisual = cur
				end
				if
					padContainer == nil
					and (
						string.sub(cur.Name, 1, 6) == "Stand_"
						or string.sub(cur.Name, 1, 4) == "Pad_"
						or (cur.Parent ~= nil and cur.Parent.Name == "Pads")
					)
				then
					padContainer = cur
				end
				if cur.Parent == plots then
					plotModel = cur
					break
				end
				cur = cur.Parent
			end
			if plotModel then
				local hidden = if isOwnPlot(plotModel, Players.LocalPlayer)
					then (readSetting("YourAnimals") == "Hide")
					else (readSetting("OtherAnimals") == "Hide")
				if petVisual and padContainer then
					if desc == petVisual then
						setPetVisualHidden(desc, hidden)
					else
						applyPetLeafHidden(desc, hidden)
						if desc:IsA("Model") or desc:IsA("Folder") or desc:IsA("BasePart") then
							setPetVisualHidden(desc, hidden)
						end
					end
				elseif padContainer then
					if desc == padContainer then
						applyPadHidden(desc, hidden)
					elseif desc.Parent == padContainer and (desc:IsA("Highlight") or desc:IsA("BillboardGui")) then
						desc.Enabled = not hidden
					end
				elseif desc.Name == "Pads" and desc.Parent == plotModel then
					for _, pad in ipairs(desc:GetChildren()) do
						applyPadHidden(pad, hidden)
					end
				end
			end
		end
	end)

	local localPlayer = Players.LocalPlayer
	if localPlayer then
		localPlayer.CharacterAdded:Connect(function()
			task.defer(function()
				applyWalkSpeed(tonumber(readSetting("WalkSpeed")) or 24)
			end)
		end)
		localPlayer:GetAttributeChangedSignal("PlotIndex"):Connect(function()
			applyAllPlotsAnimalVisibility(readSetting("YourAnimals"), readSetting("OtherAnimals"))
		end)
	end

	task.spawn(function()
		local plots = Workspace:WaitForChild("Plots", 10)
		if not plots then
			return
		end
		local function bindPlot(plotModel: Instance)
			plotModel:GetAttributeChangedSignal("OwnerUserId"):Connect(function()
				applyPlotAnimalVisibility(plotModel, readSetting("YourAnimals"), readSetting("OtherAnimals"))
			end)
		end
		for _, plotModel in ipairs(plots:GetChildren()) do
			bindPlot(plotModel)
		end
		plots.ChildAdded:Connect(function(plotModel: Instance)
			bindPlot(plotModel)
			applyPlotAnimalVisibility(plotModel, readSetting("YourAnimals"), readSetting("OtherAnimals"))
		end)
		applyAllPlotsAnimalVisibility(readSetting("YourAnimals"), readSetting("OtherAnimals"))
	end)

	ClientState.OnChanged(syncAll)
	syncAll()

	return function()
		panel.Visible = not panel.Visible
	end
end

return SettingsController
