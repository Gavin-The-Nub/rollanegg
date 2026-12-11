--!strict
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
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

local PANEL_TOP = Color3.fromRGB(26, 30, 34)
local PANEL_BOT = Color3.fromRGB(18, 21, 25)
local CARD_TOP = Color3.fromRGB(24, 27, 32)
local CARD_BOT = Color3.fromRGB(17, 19, 23)
local CARD_STROKE = Color3.fromRGB(78, 84, 94)
local SLIDER_FILL_TOP = Color3.fromRGB(65, 190, 255)
local SLIDER_FILL_BOT = Color3.fromRGB(12, 118, 240)
local SWITCH_ON_TOP = Color3.fromRGB(108, 244, 24)
local SWITCH_ON_BOT = Color3.fromRGB(52, 188, 12)
local OFF_TOP = Color3.fromRGB(78, 84, 96)
local OFF_BOT = Color3.fromRGB(50, 54, 64)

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
-- Setting Card & Control Builders
-- =========================================================================
local function createSettingsModal(rootGui: ScreenGui): Frame
	local panel = Instance.new("Frame")
	panel.Name = "SettingsModal"
	panel.Size = UDim2.fromOffset(560, 436)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.BackgroundColor3 = Color3.new(1, 1, 1)
	panel.Visible = false
	panel.ZIndex = 40
	panel.Parent = rootGui
	UIStyle.Corner(panel, 14)
	UIStyle.Stroke(panel, 3.5, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(panel, PANEL_TOP, PANEL_BOT, 90)

	local clip = Instance.new("Frame")
	clip.Name = "Clip"
	clip.Size = UDim2.fromScale(1, 1)
	clip.BackgroundTransparency = 1
	clip.ClipsDescendants = true
	clip.ZIndex = 40
	clip.Parent = panel
	UIStyle.Corner(clip, 14)

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 56)
	header.BackgroundColor3 = Color3.new(1, 1, 1)
	header.BorderSizePixel = 0
	header.ZIndex = 41
	header.Parent = clip

	local headerGrad = Instance.new("UIGradient")
	headerGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(40, 44, 50)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(68, 74, 82)),
		ColorSequenceKeypoint.new(0.72, Color3.fromRGB(98, 104, 114)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(48, 52, 60)),
	})
	headerGrad.Rotation = 8
	headerGrad.Parent = header

	for _, stripeInfo in ipairs({ { x = 0.56, w = 44 }, { x = 0.66, w = 22 } }) do
		local stripe = Instance.new("Frame")
		stripe.Size = UDim2.fromOffset(stripeInfo.w, 96)
		stripe.Position = UDim2.fromScale(stripeInfo.x, 0.5)
		stripe.AnchorPoint = Vector2.new(0.5, 0.5)
		stripe.Rotation = 18
		stripe.BackgroundColor3 = Color3.new(1, 1, 1)
		stripe.BackgroundTransparency = 0.91
		stripe.BorderSizePixel = 0
		stripe.ZIndex = 41
		stripe.Parent = header
	end

	local divider = Instance.new("Frame")
	divider.Size = UDim2.new(1, 0, 0, 2.5)
	divider.Position = UDim2.new(0, 0, 1, -2.5)
	divider.BackgroundColor3 = UIStyle.Colors.StrokeDark
	divider.BorderSizePixel = 0
	divider.ZIndex = 42
	divider.Parent = header

	UIStyle.Text({
		Parent = header,
		Text = "Settings",
		Size = UDim2.new(0.6, 0, 0, 36),
		Position = UDim2.new(0, 18, 0.5, -1),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3.5,
		ZIndex = 43,
	})

	local closeBtn = UIStyle.GlossButton({
		Parent = header,
		Text = "X",
		Size = UDim2.fromOffset(40, 38),
		Position = UDim2.new(1, -10, 0.5, -1),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 8,
		Stroke = 2.5,
		TextStroke = 3,
		ZIndex = 43,
		PadX = 8,
		PadY = 6,
	})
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

	return panel
end

local function createSettingCard(parent: Instance, order: number, height: number): Frame
	local card = Instance.new("Frame")
	card.Name = "SettingCard_" .. tostring(order)
	card.Size = UDim2.new(1, 0, 0, height)
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.LayoutOrder = order
	card.ZIndex = 42
	card.Parent = parent
	UIStyle.Corner(card, 10)
	UIStyle.Stroke(card, 1.5, CARD_STROKE, 0.15)
	UIStyle.Gradient(card, CARD_TOP, CARD_BOT, 90)
	return card
end

local function setGlossButtonColors(btn: GuiObject, topCol: Color3, botCol: Color3)
	local grad = btn:FindFirstChildOfClass("UIGradient")
	if grad then
		grad.Color = ColorSequence.new(topCol, botCol)
	end
end

local function createToggleCard(props: {
	Parent: Instance,
	Order: number,
	Title: string,
	ActiveLabel: string,
	InactiveLabel: string,
	OnToggle: () -> (),
}): (boolean) -> ()
	local card = createSettingCard(props.Parent, props.Order, 52)

	UIStyle.Text({
		Parent = card,
		Text = props.Title,
		Size = UDim2.new(1, -210, 0, 24),
		Position = UDim2.new(0, 16, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local statusLbl = UIStyle.Text({
		Parent = card,
		Text = props.ActiveLabel,
		Size = UDim2.fromOffset(72, 22),
		Position = UDim2.new(1, -104, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		AlignX = Enum.TextXAlignment.Right,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local pill = Instance.new("TextButton")
	pill.Name = "TogglePill"
	pill.Text = ""
	pill.AutoButtonColor = false
	pill.Size = UDim2.fromOffset(78, 32)
	pill.Position = UDim2.new(1, -14, 0.5, 0)
	pill.AnchorPoint = Vector2.new(1, 0.5)
	pill.BackgroundColor3 = Color3.new(1, 1, 1)
	pill.ZIndex = 43
	pill.Parent = card
	UIStyle.Corner(pill, 16)
	UIStyle.Stroke(pill, 2.2, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(pill, SWITCH_ON_TOP, SWITCH_ON_BOT, 90)

	local knob = Instance.new("Frame")
	knob.Name = "Knob"
	knob.Size = UDim2.fromOffset(32, 24)
	knob.Position = UDim2.new(1, -20, 0.5, 0)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.ZIndex = 44
	knob.Parent = pill
	UIStyle.Corner(knob, 12)
	UIStyle.Stroke(knob, 1.5, Color3.fromRGB(22, 26, 32), 0.35)
	UIStyle.Gradient(knob, Color3.fromRGB(255, 255, 255), Color3.fromRGB(226, 232, 240), 90)

	pill.MouseButton1Click:Connect(props.OnToggle)

	local firstSync = true
	return function(isActive: boolean)
		statusLbl.Text = if isActive then props.ActiveLabel else props.InactiveLabel
		if isActive then
			setGlossButtonColors(pill, SWITCH_ON_TOP, SWITCH_ON_BOT)
		else
			setGlossButtonColors(pill, OFF_TOP, OFF_BOT)
		end
		local targetPos = if isActive then UDim2.new(1, -20, 0.5, 0) else UDim2.new(0, 20, 0.5, 0)
		if firstSync then
			firstSync = false
			knob.Position = targetPos
		else
			TweenService:Create(knob, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = targetPos,
			}):Play()
		end
	end
end

local function createSliderCard(props: {
	Parent: Instance,
	Order: number,
	Title: string,
	Min: number,
	Max: number,
	FormatValue: (number) -> string,
	OnPreview: (number) -> (),
	OnCommit: (number) -> (),
}): (number) -> ()
	local card = createSettingCard(props.Parent, props.Order, 52)

	UIStyle.Text({
		Parent = card,
		Text = props.Title,
		Size = UDim2.fromOffset(140, 24),
		Position = UDim2.new(0, 16, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local readoutLbl = UIStyle.Text({
		Parent = card,
		Text = props.FormatValue(props.Max),
		Size = UDim2.fromOffset(60, 24),
		Position = UDim2.new(1, -16, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		Color = Color3.new(1, 1, 1),
		AlignX = Enum.TextXAlignment.Right,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local hitbox = Instance.new("TextButton")
	hitbox.Name = "SliderTrack"
	hitbox.Text = ""
	hitbox.AutoButtonColor = false
	hitbox.Size = UDim2.new(1, -252, 0, 32)
	hitbox.Position = UDim2.new(0, 164, 0.5, 0)
	hitbox.AnchorPoint = Vector2.new(0, 0.5)
	hitbox.BackgroundTransparency = 1
	hitbox.ZIndex = 43
	hitbox.Parent = card

	local track = Instance.new("Frame")
	track.Name = "TrackBar"
	track.Size = UDim2.new(1, 0, 0, 12)
	track.Position = UDim2.fromScale(0, 0.5)
	track.AnchorPoint = Vector2.new(0, 0.5)
	track.BackgroundColor3 = Color3.fromRGB(12, 14, 18)
	track.ZIndex = 43
	track.Parent = hitbox
	UIStyle.Corner(track, 6)
	UIStyle.Stroke(track, 1.5, Color3.fromRGB(6, 8, 10))

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.ZIndex = 44
	fill.Parent = track
	UIStyle.Corner(fill, 6)
	UIStyle.Gradient(fill, SLIDER_FILL_TOP, SLIDER_FILL_BOT, 90)

	local knob = Instance.new("Frame")
	knob.Name = "Knob"
	knob.Size = UDim2.fromOffset(22, 22)
	knob.Position = UDim2.fromScale(1, 0.5)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.ZIndex = 45
	knob.Parent = track
	UIStyle.Corner(knob, 11)
	UIStyle.Stroke(knob, 2, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(knob, Color3.fromRGB(255, 255, 255), Color3.fromRGB(220, 228, 238), 90)

	local dragging = false

	local function applyVisual(val: number)
		local clamped = math.clamp(math.floor(val + 0.5), props.Min, props.Max)
		local span = math.max(1, props.Max - props.Min)
		local frac = math.clamp((clamped - props.Min) / span, 0, 1)
		fill.Size = UDim2.fromScale(frac, 1)
		knob.Position = UDim2.fromScale(frac, 0.5)
		readoutLbl.Text = props.FormatValue(clamped)
	end

	local function valFromX(screenX: number): number
		local rel = math.clamp((screenX - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
		return math.clamp(math.floor(props.Min + rel * (props.Max - props.Min) + 0.5), props.Min, props.Max)
	end

	hitbox.InputBegan:Connect(function(input)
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

	return function(newVal: number)
		if not dragging then
			applyVisual(newVal)
		end
	end
end

local function createAutoSellCard(
	parent: Instance,
	order: number,
	onToggleRarity: (string) -> (),
	onAllOff: () -> ()
): ({ [string]: boolean }) -> ()
	local card = createSettingCard(parent, order, 152)

	UIStyle.Text({
		Parent = card,
		Text = "Auto Sell",
		Size = UDim2.fromOffset(120, 24),
		Position = UDim2.fromOffset(16, 10),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	UIStyle.Text({
		Parent = card,
		Text = "Keeps new & mutated animals",
		Size = UDim2.new(1, -156, 0, 18),
		Position = UDim2.new(1, -16, 0, 13),
		AnchorPoint = Vector2.new(1, 0),
		Color = Color3.fromRGB(175, 186, 204),
		AlignX = Enum.TextXAlignment.Right,
		StrokeThickness = 1.6,
		ZIndex = 43,
	})

	local gridHolder = Instance.new("Frame")
	gridHolder.Position = UDim2.fromOffset(14, 42)
	gridHolder.Size = UDim2.new(1, -28, 0, 100)
	gridHolder.BackgroundTransparency = 1
	gridHolder.ZIndex = 43
	gridHolder.Parent = card

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(92, 29)
	grid.CellPadding = UDim2.fromOffset(6, 6)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = gridHolder

	local rarityBtns: { [string]: { btn: TextButton, color: Color3 } } = {}
	for idx, r in ipairs(RarityConfig.List) do
		local rBtn = UIStyle.GlossButton({
			Parent = gridHolder,
			Text = r.Name,
			Size = UDim2.fromOffset(92, 29),
			TopColor = OFF_TOP,
			BottomColor = OFF_BOT,
			Corner = 8,
			Stroke = 2,
			TextStroke = 2,
			ZIndex = 44,
			PadX = 8,
			PadY = 5,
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
		Size = UDim2.fromOffset(92, 29),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 8,
		Stroke = 2.2,
		TextStroke = 2,
		ZIndex = 44,
		PadX = 8,
		PadY = 5,
	})
	allOffBtn.LayoutOrder = #RarityConfig.List + 1
	allOffBtn.MouseButton1Click:Connect(onAllOff)

	return function(autoSellMap: { [string]: boolean })
		for rName, entry in pairs(rarityBtns) do
			local active = autoSellMap[rName] == true
			local stroke = entry.btn:FindFirstChildOfClass("UIStroke")
			if active then
				setGlossButtonColors(entry.btn, SWITCH_ON_TOP, SWITCH_ON_BOT)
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
	local card = createSettingCard(parent, order, 54)

	UIStyle.Text({
		Parent = card,
		Text = "Codes",
		Size = UDim2.fromOffset(78, 24),
		Position = UDim2.new(0, 16, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 43,
	})

	local codeBox = Instance.new("TextBox")
	codeBox.Name = "CodeInput"
	codeBox.Size = UDim2.new(1, -222, 0, 34)
	codeBox.Position = UDim2.new(0, 100, 0.5, 0)
	codeBox.AnchorPoint = Vector2.new(0, 0.5)
	codeBox.BackgroundColor3 = Color3.fromRGB(12, 14, 18)
	codeBox.FontFace = UIStyle.Font
	codeBox.TextScaled = true
	codeBox.Text = ""
	codeBox.PlaceholderText = "Enter code"
	codeBox.PlaceholderColor3 = Color3.fromRGB(130, 140, 158)
	codeBox.TextColor3 = Color3.new(1, 1, 1)
	codeBox.ClearTextOnFocus = false
	codeBox.ZIndex = 43
	codeBox.Parent = card
	UIStyle.Corner(codeBox, 8)
	UIStyle.Stroke(codeBox, 1.8, Color3.fromRGB(58, 64, 74))

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = codeBox

	local redeemBtn = UIStyle.GlossButton({
		Parent = card,
		Text = "REDEEM",
		Size = UDim2.fromOffset(96, 34),
		Position = UDim2.new(1, -14, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = SWITCH_ON_TOP,
		BottomColor = SWITCH_ON_BOT,
		Corner = 8,
		Stroke = 2.2,
		TextStroke = 2,
		ZIndex = 44,
		PadX = 10,
		PadY = 5,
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
	local panel = createSettingsModal(rootGui)
	local clip = panel:WaitForChild("Clip")

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -68)
	scroll.Position = UDim2.fromOffset(12, 62)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.ScrollBarThickness = 5
	scroll.ScrollBarImageColor3 = Color3.fromRGB(120, 130, 145)
	scroll.ZIndex = 41
	scroll.Parent = clip

	local scrollPad = Instance.new("UIPadding")
	scrollPad.PaddingTop = UDim.new(0, 2)
	scrollPad.PaddingBottom = UDim.new(0, 6)
	scrollPad.PaddingLeft = UDim.new(0, 2)
	scrollPad.PaddingRight = UDim.new(0, 6)
	scrollPad.Parent = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local sender = createSettingsSender()

	-- 1. Music
	local setMusicUI = createSliderCard({
		Parent = scroll,
		Order = 1,
		Title = "Music",
		Min = 0,
		Max = 100,
		FormatValue = function(v: number)
			return tostring(v) .. "%"
		end,
		OnPreview = function(v: number)
			local s = ensureSettings()
			s.MusicVolume = v
			s.MusicEnabled = v > 0
			sender.SetPreviewOverride("MusicVolume", v)
			sender.SetPreviewOverride("MusicEnabled", v > 0)
			ClientAudio.ApplyMusicVolume()
		end,
		OnCommit = function(v: number)
			local s = ensureSettings()
			s.MusicVolume = v
			s.MusicEnabled = v > 0
			ClientAudio.ApplyMusicVolume()
			sender.QueueScalar("MusicVolume", v)
			sender.QueueScalar("MusicEnabled", v > 0)
		end,
	})

	-- 2. SFX
	local setSoundsUI = createSliderCard({
		Parent = scroll,
		Order = 2,
		Title = "SFX",
		Min = 0,
		Max = 100,
		FormatValue = function(v: number)
			return tostring(v) .. "%"
		end,
		OnPreview = function(v: number)
			local s = ensureSettings()
			s.SoundsVolume = v
			s.SoundsEnabled = v > 0
			sender.SetPreviewOverride("SoundsVolume", v)
			sender.SetPreviewOverride("SoundsEnabled", v > 0)
		end,
		OnCommit = function(v: number)
			local s = ensureSettings()
			s.SoundsVolume = v
			s.SoundsEnabled = v > 0
			sender.QueueScalar("SoundsVolume", v)
			sender.QueueScalar("SoundsEnabled", v > 0)
		end,
	})

	-- 3. Other Animals
	local setOtherAnimalsUI: (boolean) -> ()
	setOtherAnimalsUI = createToggleCard({
		Parent = scroll,
		Order = 3,
		Title = "Other Animals",
		ActiveLabel = "SHOW",
		InactiveLabel = "HIDE",
		OnToggle = function()
			local isShow = readSetting("OtherAnimals") ~= "Hide"
			local nextShow = not isShow
			local mode = if nextShow then "Show" else "Hide"
			ensureSettings().OtherAnimals = mode
			setOtherAnimalsUI(nextShow)
			applyAllPlotsAnimalVisibility(readSetting("YourAnimals"), mode)
			sender.QueueScalar("OtherAnimals", mode)
		end,
	})

	-- 4. Your Animals
	local setYourAnimalsUI: (boolean) -> ()
	setYourAnimalsUI = createToggleCard({
		Parent = scroll,
		Order = 4,
		Title = "Your Animals",
		ActiveLabel = "SHOW",
		InactiveLabel = "HIDE",
		OnToggle = function()
			local isShow = readSetting("YourAnimals") ~= "Hide"
			local nextShow = not isShow
			local mode = if nextShow then "Show" else "Hide"
			ensureSettings().YourAnimals = mode
			setYourAnimalsUI(nextShow)
			applyAllPlotsAnimalVisibility(mode, readSetting("OtherAnimals"))
			sender.QueueScalar("YourAnimals", mode)
		end,
	})

	-- 5. Graphics
	local setGraphicsUI: (boolean) -> ()
	setGraphicsUI = createToggleCard({
		Parent = scroll,
		Order = 5,
		Title = "Graphics",
		ActiveLabel = "HIGH",
		InactiveLabel = "LOW",
		OnToggle = function()
			local isHigh = readSetting("Graphics") ~= "Low"
			local nextHigh = not isHigh
			local mode = if nextHigh then "High" else "Low"
			ensureSettings().Graphics = mode
			setGraphicsUI(nextHigh)
			applyGraphics(mode)
			sender.QueueScalar("Graphics", mode)
		end,
	})

	-- 6. Cutscenes
	local setCutscenesUI: (boolean) -> ()
	setCutscenesUI = createToggleCard({
		Parent = scroll,
		Order = 6,
		Title = "Cutscenes",
		ActiveLabel = "FULL",
		InactiveLabel = "SHORT",
		OnToggle = function()
			local isFull = readSetting("Cutscenes") ~= "Short"
			local nextFull = not isFull
			local mode = if nextFull then "Full" else "Short"
			ensureSettings().Cutscenes = mode
			setCutscenesUI(nextFull)
			sender.QueueScalar("Cutscenes", mode)
		end,
	})

	-- 7. Walk Speed
	local setWalkSpeedUI = createSliderCard({
		Parent = scroll,
		Order = 7,
		Title = "Walk Speed",
		Min = MIN_WALK_SPEED,
		Max = MAX_WALK_SPEED,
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

		setMusicUI(if musicEnabled then musicVol else 0)
		setSoundsUI(if soundsEnabled then soundsVol else 0)
		setOtherAnimalsUI(otherAnimals == "Show")
		setYourAnimalsUI(yourAnimals == "Show")
		setGraphicsUI(graphics == "High")
		setCutscenesUI(cutscenes == "Full")
		setWalkSpeedUI(walkSpeed)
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
