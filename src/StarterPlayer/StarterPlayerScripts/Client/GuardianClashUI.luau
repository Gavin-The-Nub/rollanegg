--!strict
-- Rebuilt Boss Fight UI controller for the Guardian Turn-Based Timing Clash:
--   - Blue/Red diagonal split intro ("Curtain Reveal") with Player & Boss ViewportFrames
--   - Top VS HP Bar HUD anchored safely below Roblox's topbar inset (Y = 64px) with white damage trails
--   - Vertical moving power timing bar (5-segment Red -> Bright Green) with live damage preview
--   - Circular bonus timing ring with perimeter target ticks, rotating needle, countdown bar & STRIKE! button
--   - Floating hit/bonus popups, red danger vignette, skip button, outcome banner, and Surf Buddy reward card
-- All 3D arena, boss, camera, character, and VFX orchestration lives in GuardianFightDirector.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local GuardianClashUI = {}

local COLOR_BORDER_WHITE = Color3.fromRGB(245, 248, 255)
local COLOR_GOLD = Color3.fromRGB(255, 215, 65)
local COLOR_TIMER_ORANGE = Color3.fromRGB(255, 178, 42)

local TIMING_SEGMENTS: { Color3 } = {
	Color3.fromRGB(54, 236, 86), -- Top: Bright Green
	Color3.fromRGB(152, 234, 72), -- Light Green
	Color3.fromRGB(255, 222, 64), -- Yellow
	Color3.fromRGB(255, 140, 44), -- Orange
	Color3.fromRGB(235, 56, 56), -- Bottom: Red
}

local TIMING_BAR_HEIGHT = 260

export type ClashUIHandle = {
	ShowSplitIntro: (
		self: ClashUIHandle,
		playerName: string,
		bossName: string,
		modelName: string,
		recommendedText: string,
		onSkip: () -> ()
	) -> (),
	OpenCurtain: (self: ClashUIHandle, duration: number) -> (),
	ShowBattleHud: (
		self: ClashUIHandle,
		playerName: string,
		playerMaxHp: number,
		bossName: string,
		bossMaxHp: number,
		modelName: string?,
		zoneColor: Color3?
	) -> (),
	SetPlayerHp: (self: ClashUIHandle, current: number, maxHp: number) -> (),
	SetBossHp: (self: ClashUIHandle, current: number, maxHp: number) -> (),
	SetComboStreak: (self: ClashUIHandle, streak: number, label: string?) -> (),
	ShowTimingBar: (self: ClashUIHandle, onLock: () -> ()) -> (),
	UpdateTimingBar: (self: ClashUIHandle, barPos: number, previewDamage: number) -> (),
	HideTimingBar: (self: ClashUIHandle) -> (),
	ShowBonusRing: (self: ClashUIHandle, targetDeg: number, onStrike: () -> ()) -> (),
	UpdateBonusRing: (self: ClashUIHandle, needleDeg: number, remainingSec: number, maxSec: number) -> (),
	HideBonusRing: (self: ClashUIHandle) -> (),
	SpawnHitPopup: (self: ClashUIHandle, text: string, color: Color3?, isBig: boolean?) -> (),
	FlashScreen: (self: ClashUIHandle, color: Color3, peakAlpha: number, duration: number) -> (),
	SetDangerVignette: (self: ClashUIHandle, alpha: number) -> (),
	ShowSkipButton: (self: ClashUIHandle, onSkip: () -> ()) -> (),
	HideSkipButton: (self: ClashUIHandle) -> (),
	ShowRewardCard: (
		self: ClashUIHandle,
		bossName: string,
		buffText: string,
		autoEquipped: boolean,
		onContinue: () -> ()
	) -> (),
	ShowOutcomeBanner: (self: ClashUIHandle, text: string, color: Color3, subText: string?) -> (),
	Destroy: (self: ClashUIHandle) -> (),
}

local function addTextStroke(label: GuiObject, thickness: number, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = thickness
	stroke.Color = color or UIStyle.Colors.StrokeDark
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.Parent = label
	return stroke
end

local function findBossTemplate(modelName: string): Model?
	if modelName == "" then
		return nil
	end
	local zoneBosses = ReplicatedStorage:FindFirstChild("ZoneBosses")
	if zoneBosses then
		local found = zoneBosses:FindFirstChild(modelName)
		if found and found:IsA("Model") then
			return found
		end
	end
	local animals = ReplicatedStorage:FindFirstChild("Animals")
	if animals then
		local found = animals:FindFirstChild(modelName)
		if found and found:IsA("Model") then
			return found
		end
	end
	return nil
end

local function populatePlayerAvatarViewport(vp: ViewportFrame)
	for _, child in ipairs(vp:GetChildren()) do
		child:Destroy()
	end
	local player = Players.LocalPlayer
	local char = if player then player.Character else nil
	if not (char and char:IsA("Model")) then
		return
	end

	local prevArchivable = char.Archivable
	char.Archivable = true
	local okClone, cloned = pcall(function()
		return char:Clone()
	end)
	char.Archivable = prevArchivable
	if not (okClone and cloned and cloned:IsA("Model")) then
		return
	end

	for _, desc in ipairs(cloned:GetDescendants()) do
		if
			desc:IsA("Script")
			or desc:IsA("LocalScript")
			or desc:IsA("ModuleScript")
			or desc:IsA("Sound")
			or desc:IsA("ForceField")
			or desc:IsA("ParticleEmitter")
			or desc:IsA("Trail")
			or desc:IsA("Beam")
			or desc:IsA("BillboardGui")
			or desc:IsA("SurfaceGui")
			or desc:IsA("Highlight")
		then
			desc:Destroy()
		elseif desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
		end
	end

	local worldModel = Instance.new("WorldModel")
	worldModel.Parent = vp

	-- Face slightly toward the center VS divider
	cloned:PivotTo(CFrame.Angles(0, math.rad(-18), 0))
	cloned.Parent = worldModel

	local boxCf, boxSize = cloned:GetBoundingBox()
	local center = boxCf.Position + Vector3.new(0, boxSize.Y * 0.06, 0)
	local radius = math.max(1.2, boxSize.Magnitude * 0.45)
	local fov = 28
	local dist = radius / math.sin(math.rad(fov * 0.5)) * 0.92

	local cam = Instance.new("Camera")
	cam.FieldOfView = fov
	cam.CFrame = CFrame.lookAt(center + Vector3.new(0.18, 0.14, -1).Unit * dist, center)
	cam.Parent = vp
	vp.CurrentCamera = cam
	vp.Ambient = Color3.fromRGB(205, 210, 226)
	vp.LightColor = Color3.fromRGB(255, 252, 246)
	vp.LightDirection = Vector3.new(-0.4, -0.8, 0.7)
end

local function populateBossViewport(vp: ViewportFrame, modelName: string)
	for _, child in ipairs(vp:GetChildren()) do
		child:Destroy()
	end
	local tpl = findBossTemplate(modelName)
	if not tpl then
		return
	end

	local okClone, clone = pcall(function()
		return tpl:Clone()
	end)
	if not (okClone and clone and clone:IsA("Model")) then
		return
	end

	-- Smash Eggs JointPart bosses face +Z locally; Bone Mesh_* bosses face -Z locally.
	local hasBones = clone:FindFirstChildWhichIsA("Bone", true) ~= nil

	for _, desc in ipairs(clone:GetDescendants()) do
		if
			desc:IsA("Script")
			or desc:IsA("LocalScript")
			or desc:IsA("ModuleScript")
			or desc:IsA("Sound")
			or desc:IsA("ForceField")
			or desc:IsA("ParticleEmitter")
			or desc:IsA("Trail")
			or desc:IsA("Beam")
			or desc:IsA("PointLight")
			or desc:IsA("SpotLight")
			or desc:IsA("BillboardGui")
			or desc:IsA("SurfaceGui")
			or desc:IsA("Highlight")
		then
			desc:Destroy()
		elseif desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
		end
	end

	local worldModel = Instance.new("WorldModel")
	worldModel.Parent = vp

	-- Rotate Bone models (-Z) by pi so BOTH families face +Z toward the camera,
	-- with a slight -18 deg turn toward the center VS divider on the left.
	local baseYaw = if hasBones then math.pi else 0
	clone:PivotTo(CFrame.Angles(0, baseYaw + math.rad(-18), 0))
	clone.Parent = worldModel

	local boxCf, boxSize = clone:GetBoundingBox()
	local center = boxCf.Position
	local radius = math.max(1.0, boxSize.Magnitude * 0.5)
	local fov = 26
	local dist = radius / math.sin(math.rad(fov * 0.5)) * 0.9

	local cam = Instance.new("Camera")
	cam.FieldOfView = fov
	cam.CFrame = CFrame.lookAt(center + Vector3.new(-0.18, 0.14, 1).Unit * dist, center)
	cam.Parent = vp
	vp.CurrentCamera = cam
	vp.Ambient = Color3.fromRGB(205, 210, 226)
	vp.LightColor = Color3.fromRGB(255, 252, 246)
	vp.LightDirection = Vector3.new(0.4, -0.8, -0.7)
end

local function applyCompactScale(frame: Frame, contentHeight: number)
	local cam = Workspace.CurrentCamera
	local vpH = if cam then cam.ViewportSize.Y else 720
	if vpH <= 0 then
		return
	end
	-- TopVsBattleHud occupies Y = 64..120; keep a 4px buffer below it when anchored at 0.56
	local maxHalfH = math.max(60, vpH * 0.56 - 124)
	local maxH = math.min(maxHalfH * 2, vpH - 136)
	if maxH < contentHeight then
		local sc = Instance.new("UIScale")
		sc.Scale = math.clamp(maxH / contentHeight, 0.55, 1.0)
		sc.Parent = frame
	end
end

local function previewColorForBarPos(barPos: number): Color3
	if barPos >= 0.85 then
		return Color3.fromRGB(80, 255, 110)
	elseif barPos >= 0.6 then
		return Color3.fromRGB(185, 248, 88)
	elseif barPos >= 0.4 then
		return COLOR_GOLD
	elseif barPos >= 0.2 then
		return Color3.fromRGB(255, 155, 60)
	else
		return Color3.fromRGB(255, 95, 95)
	end
end

local function splitBuffPills(buffText: string): { string }
	local pills: { string } = {}
	local normalized = string.gsub(buffText, "•", "|")
	for part in string.gmatch(normalized, "[^|,]+") do
		local trimmed = string.match(part, "^%s*(.-)%s*$")
		if trimmed and #trimmed > 0 then
			table.insert(pills, trimmed)
		end
	end
	if #pills == 0 and #buffText > 0 then
		table.insert(pills, buffText)
	end
	return pills
end

local function buffPillColors(pillText: string): (Color3, Color3)
	local lower = string.lower(pillText)
	if string.find(lower, "speed", 1, true) or string.find(lower, "surf", 1, true) then
		return UIStyle.Colors.BlueA, UIStyle.Colors.BlueB
	elseif
		string.find(lower, "clash", 1, true)
		or string.find(lower, "power", 1, true)
		or string.find(lower, "dmg", 1, true)
		or string.find(lower, "damage", 1, true)
		or string.find(lower, "atk", 1, true)
	then
		return UIStyle.Colors.RedA, UIStyle.Colors.RedB
	elseif
		string.find(lower, "luck", 1, true)
		or string.find(lower, "coin", 1, true)
		or string.find(lower, "cash", 1, true)
		or string.find(lower, "gold", 1, true)
	then
		return UIStyle.Colors.YellowA, UIStyle.Colors.YellowB
	end
	return UIStyle.Colors.BlueA, UIStyle.Colors.BlueB
end

function GuardianClashUI.Create(): ClashUIHandle
	local player = Players.LocalPlayer
	local playerGui = player and player:FindFirstChildOfClass("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "GuardianClashGui"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	if playerGui then
		gui.Parent = playerGui
	end

	local destroyed = false

	-- Input connections
	local introInputConn: RBXScriptConnection? = nil
	local timingInputConn: RBXScriptConnection? = nil
	local bonusInputConn: RBXScriptConnection? = nil

	-- Split intro state
	local splitIntroRoot: Frame? = nil
	local leftCurtain: Frame? = nil
	local rightCurtain: Frame? = nil
	local slashDivider: Frame? = nil
	local vsBadgeLbl: TextLabel? = nil
	local vsBadgeStroke: UIStroke? = nil
	local vsSunrayGlow: ImageLabel? = nil
	local vsPulseToken = 0

	-- Top VS Battle HUD state
	local battleHudRoot: Frame? = nil
	local playerHpFill: Frame? = nil
	local playerHpTrail: Frame? = nil
	local playerHpText: TextLabel? = nil
	local playerTrackScale: UIScale? = nil
	local playerTrailToken = 0
	local lastPlayerFrac = 1

	local bossHpFill: Frame? = nil
	local bossHpTrail: Frame? = nil
	local bossHpText: TextLabel? = nil
	local bossTrackScale: UIScale? = nil
	local bossTrailToken = 0
	local lastBossFrac = 1

	local comboBadge: Frame? = nil
	local comboLabel: TextLabel? = nil
	local comboScale: UIScale? = nil

	-- Vertical Timing Bar state
	local timingBarRoot: Frame? = nil
	local timingClickCatcher: TextButton? = nil
	local timingCursor: Frame? = nil
	local timingPreviewLbl: TextLabel? = nil
	local timingPulseToken = 0

	-- Circular Bonus Ring state
	local bonusRingRoot: Frame? = nil
	local bonusClickCatcher: TextButton? = nil
	local bonusStrikeBtn: TextButton? = nil
	local bonusNeedleHolder: Frame? = nil
	local bonusTimerFill: Frame? = nil
	local bonusTimerLbl: TextLabel? = nil

	-- Skip / Outcome / Reward / Impact Flash state
	local skipBtn: TextButton? = nil
	local outcomeContainer: Frame? = nil
	local rewardCard: Frame? = nil
	local impactFlashTween: Tween? = nil

	-- Full-screen red danger vignette (ZIndex 5)
	local vignette = Instance.new("Frame")
	vignette.Name = "DangerVignette"
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundColor3 = Color3.fromRGB(220, 32, 32)
	vignette.BackgroundTransparency = 1
	vignette.BorderSizePixel = 0
	vignette.ZIndex = 5
	vignette.Parent = gui

	-- Full-screen impact flash overlay (ZIndex 190)
	local impactFlash = Instance.new("Frame")
	impactFlash.Name = "ImpactFlash"
	impactFlash.Size = UDim2.fromScale(1, 1)
	impactFlash.BackgroundColor3 = Color3.new(1, 1, 1)
	impactFlash.BackgroundTransparency = 1
	impactFlash.BorderSizePixel = 0
	impactFlash.ZIndex = 190
	impactFlash.Parent = gui

	local handle = {} :: ClashUIHandle

	local function disconnectIntroInput()
		if introInputConn then
			introInputConn:Disconnect()
			introInputConn = nil
		end
	end

	local function disconnectTimingInput()
		if timingInputConn then
			timingInputConn:Disconnect()
			timingInputConn = nil
		end
	end

	local function disconnectBonusInput()
		if bonusInputConn then
			bonusInputConn:Disconnect()
			bonusInputConn = nil
		end
	end

	local function clearEndCards()
		if outcomeContainer then
			outcomeContainer:Destroy()
			outcomeContainer = nil
		end
		if rewardCard then
			rewardCard:Destroy()
			rewardCard = nil
		end
	end

	-- 1. Blue/Red Diagonal Split Intro & Curtain Reveal
	function handle:ShowSplitIntro(
		playerName: string,
		bossName: string,
		modelName: string,
		recommendedText: string,
		onSkip: () -> ()
	)
		if destroyed then
			return
		end
		disconnectIntroInput()
		vsPulseToken += 1
		local myPulseToken = vsPulseToken

		if splitIntroRoot then
			splitIntroRoot:Destroy()
			splitIntroRoot = nil
		end

		local root = Instance.new("Frame")
		root.Name = "SplitIntro"
		root.Size = UDim2.fromScale(1, 1)
		root.BackgroundTransparency = 1
		root.ClipsDescendants = true
		root.ZIndex = 200
		root.Parent = gui
		splitIntroRoot = root

		-- Left Blue Curtain Panel
		local leftPanel = Instance.new("Frame")
		leftPanel.Name = "LeftCurtain"
		leftPanel.Size = UDim2.fromScale(0.5, 1)
		leftPanel.Position = UDim2.fromScale(0, 0)
		leftPanel.BackgroundTransparency = 1
		leftPanel.BorderSizePixel = 0
		leftPanel.ZIndex = 201
		leftPanel.Parent = root
		leftCurtain = leftPanel

		local leftBg = Instance.new("Frame")
		leftBg.Name = "BlueDiagonalBg"
		leftBg.Size = UDim2.fromScale(1.6, 1.65)
		leftBg.AnchorPoint = Vector2.new(1, 0.5)
		leftBg.Position = UDim2.fromScale(1, 0.5)
		leftBg.Rotation = 10
		leftBg.BackgroundColor3 = Color3.new(1, 1, 1)
		leftBg.BorderSizePixel = 0
		leftBg.ZIndex = 201
		leftBg.Parent = leftPanel
		UIStyle.Gradient(leftBg, UIStyle.Colors.BlueA, UIStyle.Colors.BlueB, 110)
		UIStyle.AddStuds(leftBg, { TileSize = 64, Transparency = 0.86, ZIndex = 202 })
		UIStyle.AddStripes(leftBg, { Rotation = 20, Transparency = 0.92, ZIndex = 203 })

		local playerVp = Instance.new("ViewportFrame")
		playerVp.Name = "PlayerViewport"
		playerVp.Size = UDim2.fromScale(0.76, 0.66)
		playerVp.Position = UDim2.fromScale(0.46, 0.44)
		playerVp.AnchorPoint = Vector2.new(0.5, 0.5)
		playerVp.BackgroundTransparency = 1
		playerVp.ZIndex = 204
		playerVp.Parent = leftPanel
		pcall(populatePlayerAvatarViewport, playerVp)

		local playerLbl = Instance.new("TextLabel")
		playerLbl.Name = "PlayerDisplayName"
		playerLbl.Size = UDim2.new(0.84, 0, 0, 52)
		playerLbl.Position = UDim2.new(0.06, 0, 1, -86)
		playerLbl.BackgroundTransparency = 1
		playerLbl.Font = Enum.Font.FredokaOne
		playerLbl.TextScaled = true
		playerLbl.TextColor3 = Color3.new(1, 1, 1)
		playerLbl.TextXAlignment = Enum.TextXAlignment.Left
		playerLbl.Text = playerName
		playerLbl.ZIndex = 205
		playerLbl.Parent = leftPanel
		addTextStroke(playerLbl, 4)

		-- Right Red Curtain Panel
		local rightPanel = Instance.new("Frame")
		rightPanel.Name = "RightCurtain"
		rightPanel.Size = UDim2.fromScale(0.5, 1)
		rightPanel.Position = UDim2.fromScale(0.5, 0)
		rightPanel.BackgroundTransparency = 1
		rightPanel.BorderSizePixel = 0
		rightPanel.ZIndex = 202
		rightPanel.Parent = root
		rightCurtain = rightPanel

		local rightBg = Instance.new("Frame")
		rightBg.Name = "RedDiagonalBg"
		rightBg.Size = UDim2.fromScale(1.6, 1.65)
		rightBg.AnchorPoint = Vector2.new(0, 0.5)
		rightBg.Position = UDim2.fromScale(0, 0.5)
		rightBg.Rotation = 10
		rightBg.BackgroundColor3 = Color3.new(1, 1, 1)
		rightBg.BorderSizePixel = 0
		rightBg.ZIndex = 202
		rightBg.Parent = rightPanel
		UIStyle.Gradient(rightBg, UIStyle.Colors.RedA, UIStyle.Colors.RedB, 110)
		UIStyle.AddStuds(rightBg, { TileSize = 64, Transparency = 0.86, ZIndex = 202 })
		UIStyle.AddStripes(rightBg, { Rotation = 20, Transparency = 0.92, ZIndex = 203 })

		local bossVp = Instance.new("ViewportFrame")
		bossVp.Name = "BossViewport"
		bossVp.Size = UDim2.fromScale(0.76, 0.66)
		bossVp.Position = UDim2.fromScale(0.54, 0.44)
		bossVp.AnchorPoint = Vector2.new(0.5, 0.5)
		bossVp.BackgroundTransparency = 1
		bossVp.ZIndex = 204
		bossVp.Parent = rightPanel
		pcall(populateBossViewport, bossVp, modelName)

		local bossLbl = Instance.new("TextLabel")
		bossLbl.Name = "BossDisplayName"
		bossLbl.Size = UDim2.new(0.84, 0, 0, 50)
		bossLbl.Position = UDim2.new(0.94, 0, 1, -110)
		bossLbl.AnchorPoint = Vector2.new(1, 0)
		bossLbl.BackgroundTransparency = 1
		bossLbl.Font = Enum.Font.FredokaOne
		bossLbl.TextScaled = true
		bossLbl.TextColor3 = Color3.new(1, 1, 1)
		bossLbl.TextXAlignment = Enum.TextXAlignment.Right
		bossLbl.Text = string.upper(bossName)
		bossLbl.ZIndex = 205
		bossLbl.Parent = rightPanel
		addTextStroke(bossLbl, 4)

		local recBadge = Instance.new("TextLabel")
		recBadge.Name = "RecommendedBadge"
		recBadge.Size = UDim2.new(0.84, 0, 0, 34)
		recBadge.Position = UDim2.new(0.94, 0, 1, -54)
		recBadge.AnchorPoint = Vector2.new(1, 0)
		recBadge.BackgroundColor3 = Color3.new(1, 1, 1)
		recBadge.Font = Enum.Font.FredokaOne
		recBadge.TextScaled = true
		recBadge.TextColor3 = Color3.fromRGB(38, 24, 6)
		local hasRecPrefix = string.find(string.lower(recommendedText), "recommended", 1, true) ~= nil
		recBadge.Text = if hasRecPrefix then recommendedText else ("Recommended " .. recommendedText)
		recBadge.ZIndex = 205
		recBadge.ClipsDescendants = true
		recBadge.Parent = rightPanel
		local recConstraint = Instance.new("UISizeConstraint")
		recConstraint.MaxSize = Vector2.new(250, 34)
		recConstraint.Parent = recBadge
		local recTextConstraint = Instance.new("UITextSizeConstraint")
		recTextConstraint.MaxTextSize = 18
		recTextConstraint.Parent = recBadge
		UIStyle.Corner(recBadge, 10)
		UIStyle.Stroke(recBadge, 3, UIStyle.Colors.StrokeDark)
		UIStyle.Gradient(recBadge, UIStyle.Colors.YellowA, UIStyle.Colors.YellowB, 90)
		UIStyle.AddShine(recBadge, { Corner = 10, ZIndex = 206, Interval = 2.8, Duration = 0.75, PeakTransparency = 0.68 })

		-- Center Angled White Slash Divider
		local slash = Instance.new("Frame")
		slash.Name = "CenterSlash"
		slash.Size = UDim2.new(0, 18, 1.5, 0)
		slash.Position = UDim2.fromScale(0.5, 0.5)
		slash.AnchorPoint = Vector2.new(0.5, 0.5)
		slash.Rotation = 10
		slash.BackgroundColor3 = Color3.new(1, 1, 1)
		slash.BorderSizePixel = 0
		slash.ZIndex = 206
		slash.Parent = root
		UIStyle.Stroke(slash, 3, UIStyle.Colors.StrokeDark)
		slashDivider = slash

		-- Rotating Golden Sunrays behind VS Emblem
		local vsSunrayHolder = Instance.new("Frame")
		vsSunrayHolder.Name = "VsSunrayHolder"
		vsSunrayHolder.Size = UDim2.fromOffset(180, 180)
		vsSunrayHolder.Position = UDim2.fromScale(0.5, 0.5)
		vsSunrayHolder.AnchorPoint = Vector2.new(0.5, 0.5)
		vsSunrayHolder.BackgroundTransparency = 1
		vsSunrayHolder.ZIndex = 207
		vsSunrayHolder.Parent = root
		vsSunrayGlow = UIStyle.AddSunrays(vsSunrayHolder, {
			Color = UIStyle.Colors.YellowA,
			Transparency = 0.3,
			SpeedDegPerSec = 28,
			Scale = 1.45,
			ZIndex = 207,
		})

		-- Pulsing Gold VS Emblem
		local vsLbl = Instance.new("TextLabel")
		vsLbl.Name = "VsEmblem"
		vsLbl.Size = UDim2.fromOffset(132, 110)
		vsLbl.Position = UDim2.fromScale(0.5, 0.5)
		vsLbl.AnchorPoint = Vector2.new(0.5, 0.5)
		vsLbl.BackgroundTransparency = 1
		vsLbl.Font = Enum.Font.FredokaOne
		vsLbl.TextScaled = true
		vsLbl.TextColor3 = COLOR_GOLD
		vsLbl.Text = "VS"
		vsLbl.ZIndex = 208
		vsLbl.Parent = root
		vsBadgeStroke = addTextStroke(vsLbl, 6, UIStyle.Colors.StrokeDark)
		vsBadgeLbl = vsLbl

		local vsScale = Instance.new("UIScale")
		vsScale.Scale = 1
		vsScale.Parent = vsLbl

		task.spawn(function()
			while not destroyed and vsPulseToken == myPulseToken and vsLbl.Parent do
				TweenService:Create(
					vsScale,
					TweenInfo.new(0.38, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
					{ Scale = 1.14 }
				):Play()
				task.wait(0.38)
				if destroyed or vsPulseToken ~= myPulseToken or not vsLbl.Parent then
					break
				end
				TweenService:Create(
					vsScale,
					TweenInfo.new(0.38, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
					{ Scale = 0.98 }
				):Play()
				task.wait(0.38)
			end
		end)

		-- Click anywhere or Space to skip intro hold
		local skipped = false
		local function triggerSkip()
			if skipped or destroyed then
				return
			end
			skipped = true
			disconnectIntroInput()
			onSkip()
		end

		local skipCatcher = Instance.new("TextButton")
		skipCatcher.Name = "IntroSkipCatcher"
		skipCatcher.Size = UDim2.fromScale(1, 1)
		skipCatcher.BackgroundTransparency = 1
		skipCatcher.Text = ""
		skipCatcher.ZIndex = 210
		skipCatcher.Parent = root
		skipCatcher.Activated:Connect(triggerSkip)

		introInputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed or destroyed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space then
				triggerSkip()
			end
		end)
	end

	function handle:OpenCurtain(duration: number)
		if destroyed then
			return
		end
		disconnectIntroInput()
		vsPulseToken += 1

		local openDuration = math.max(0.15, duration)
		local slideInfo = TweenInfo.new(openDuration, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		local fadeInfo = TweenInfo.new(math.min(0.22, openDuration * 0.6), Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

		if leftCurtain and leftCurtain.Parent then
			TweenService:Create(leftCurtain, slideInfo, {
				Position = UDim2.fromScale(-1.1, 0),
			}):Play()
		end
		if rightCurtain and rightCurtain.Parent then
			TweenService:Create(rightCurtain, slideInfo, {
				Position = UDim2.fromScale(1.15, 0),
			}):Play()
		end
		if slashDivider and slashDivider.Parent then
			TweenService:Create(slashDivider, fadeInfo, {
				BackgroundTransparency = 1,
			}):Play()
			local slashStroke = slashDivider:FindFirstChildOfClass("UIStroke")
			if slashStroke then
				TweenService:Create(slashStroke, fadeInfo, { Transparency = 1 }):Play()
			end
		end
		if vsBadgeLbl and vsBadgeLbl.Parent then
			TweenService:Create(vsBadgeLbl, fadeInfo, {
				TextTransparency = 1,
			}):Play()
			local sc = vsBadgeLbl:FindFirstChildOfClass("UIScale")
			if sc then
				TweenService:Create(sc, fadeInfo, { Scale = 1.4 }):Play()
			end
		end
		if vsBadgeStroke and vsBadgeStroke.Parent then
			TweenService:Create(vsBadgeStroke, fadeInfo, {
				Transparency = 1,
			}):Play()
		end
		if vsSunrayGlow and vsSunrayGlow.Parent then
			TweenService:Create(vsSunrayGlow, fadeInfo, {
				ImageTransparency = 1,
			}):Play()
		end

		local rootToClean = splitIntroRoot
		splitIntroRoot = nil
		leftCurtain = nil
		rightCurtain = nil
		slashDivider = nil
		vsBadgeLbl = nil
		vsBadgeStroke = nil
		vsSunrayGlow = nil

		if rootToClean then
			task.delay(openDuration + 0.06, function()
				if rootToClean.Parent then
					rootToClean:Destroy()
				end
			end)
		end
	end

	-- 2. Top VS HP Bar HUD (anchored at Y = 64px below Roblox topbar inset)
	function handle:ShowBattleHud(
		playerName: string,
		playerMaxHp: number,
		bossName: string,
		bossMaxHp: number,
		modelName: string?,
		zoneColor: Color3?
	)
		if destroyed then
			return
		end
		clearEndCards()

		if battleHudRoot then
			battleHudRoot:Destroy()
			battleHudRoot = nil
		end

		local root = Instance.new("Frame")
		root.Name = "TopVsBattleHud"
		root.Size = UDim2.new(0.94, 0, 0, 68)
		root.Position = UDim2.new(0.5, 0, 0, 64)
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.BackgroundTransparency = 1
		root.ZIndex = 20
		root.Parent = gui
		local hudConstraint = Instance.new("UISizeConstraint")
		hudConstraint.MaxSize = Vector2.new(720, 68)
		hudConstraint.Parent = root
		battleHudRoot = root

		local function buildPortraitMedallion(
			name: string,
			pos: UDim2,
			anchor: Vector2,
			accentColor: Color3
		): ViewportFrame
			local medallion = Instance.new("Frame")
			medallion.Name = name
			medallion.Size = UDim2.fromOffset(52, 52)
			medallion.Position = pos
			medallion.AnchorPoint = anchor
			medallion.BackgroundColor3 = Color3.new(1, 1, 1)
			medallion.BorderSizePixel = 0
			medallion.ClipsDescendants = true
			medallion.ZIndex = 22
			medallion.Parent = root
			UIStyle.Corner(medallion, 0, 1)
			UIStyle.Stroke(medallion, 3.5, UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(medallion, UIStyle.Colors.TileTop, UIStyle.Colors.TileBottom, 90)

			local ring = Instance.new("Frame")
			ring.Name = "AccentRing"
			ring.Size = UDim2.fromScale(0.88, 0.88)
			ring.Position = UDim2.fromScale(0.5, 0.5)
			ring.AnchorPoint = Vector2.new(0.5, 0.5)
			ring.BackgroundTransparency = 1
			ring.ZIndex = 24
			ring.Parent = medallion
			UIStyle.Corner(ring, 0, 1)
			UIStyle.Stroke(ring, 2.5, accentColor, 0.15)

			local vp = Instance.new("ViewportFrame")
			vp.Name = "PortraitViewport"
			vp.Size = UDim2.fromScale(0.92, 0.92)
			vp.Position = UDim2.fromScale(0.5, 0.5)
			vp.AnchorPoint = Vector2.new(0.5, 0.5)
			vp.BackgroundTransparency = 1
			vp.ZIndex = 23
			vp.Parent = medallion
			UIStyle.Corner(vp, 0, 1)

			return vp
		end

		local playerMedallionVp = buildPortraitMedallion(
			"PlayerPortraitMedallion",
			UDim2.new(0, 0, 0.5, 0),
			Vector2.new(0, 0.5),
			UIStyle.Colors.BlueA
		)
		pcall(populatePlayerAvatarViewport, playerMedallionVp)

		local bossMedallionVp = buildPortraitMedallion(
			"BossPortraitMedallion",
			UDim2.new(1, 0, 0.5, 0),
			Vector2.new(1, 0.5),
			zoneColor or UIStyle.Colors.RedA
		)
		if modelName and modelName ~= "" then
			pcall(populateBossViewport, bossMedallionVp, modelName)
		end

		local function buildSideBar(
			name: string,
			displayName: string,
			pos: UDim2,
			size: UDim2,
			alignRight: boolean,
			fillTop: Color3,
			fillBottom: Color3,
			maxHp: number
		): (Frame, Frame, TextLabel, UIScale)
			local side = Instance.new("Frame")
			side.Name = name
			side.Size = size
			side.Position = pos
			side.BackgroundTransparency = 1
			side.ZIndex = 21
			side.Parent = root

			local nameLbl = Instance.new("TextLabel")
			nameLbl.Name = "NameLabel"
			nameLbl.Size = UDim2.new(1, 0, 0, 22)
			nameLbl.Position = UDim2.fromOffset(0, 0)
			nameLbl.BackgroundTransparency = 1
			nameLbl.Font = Enum.Font.FredokaOne
			nameLbl.TextSize = 19
			nameLbl.TextColor3 = Color3.new(1, 1, 1)
			nameLbl.TextXAlignment = if alignRight then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left
			nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
			nameLbl.Text = displayName
			nameLbl.ZIndex = 22
			nameLbl.Parent = side
			addTextStroke(nameLbl, 2.5)

			local track = Instance.new("Frame")
			track.Name = "HpTrack"
			track.Size = UDim2.new(1, 0, 0, 30)
			track.Position = UDim2.fromOffset(0, 26)
			track.BackgroundColor3 = Color3.new(1, 1, 1)
			track.BorderSizePixel = 0
			track.ClipsDescendants = true
			track.ZIndex = 21
			track.Parent = side
			UIStyle.Corner(track, 9)
			UIStyle.Stroke(track, 3, UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(track, UIStyle.Colors.TileTop, UIStyle.Colors.TileBottom, 90)

			local trackScale = Instance.new("UIScale")
			trackScale.Scale = 1
			trackScale.Parent = track

			local trail = Instance.new("Frame")
			trail.Name = "HpTrail"
			trail.Size = UDim2.fromScale(1, 1)
			trail.BackgroundColor3 = Color3.new(1, 1, 1)
			trail.BorderSizePixel = 0
			trail.ZIndex = 22
			trail.Parent = track
			UIStyle.Corner(trail, 7)

			local fill = Instance.new("Frame")
			fill.Name = "HpFill"
			fill.Size = UDim2.fromScale(1, 1)
			fill.BackgroundColor3 = Color3.new(1, 1, 1)
			fill.BorderSizePixel = 0
			fill.ClipsDescendants = true
			fill.ZIndex = 23
			fill.Parent = track
			UIStyle.Corner(fill, 7)
			UIStyle.Gradient(fill, fillTop, fillBottom, 90)

			local gloss = Instance.new("Frame")
			gloss.Name = "GlossHighlight"
			gloss.Size = UDim2.fromScale(1, 0.45)
			gloss.Position = UDim2.fromScale(0, 0)
			gloss.BackgroundColor3 = Color3.new(1, 1, 1)
			gloss.BackgroundTransparency = 0.72
			gloss.BorderSizePixel = 0
			gloss.ZIndex = 24
			gloss.Parent = fill
			UIStyle.Corner(gloss, 6)

			local safeMax = math.max(1, math.floor(maxHp + 0.5))
			local hpLbl = Instance.new("TextLabel")
			hpLbl.Name = "HpValue"
			hpLbl.Size = UDim2.fromScale(1, 1)
			hpLbl.BackgroundTransparency = 1
			hpLbl.Font = Enum.Font.FredokaOne
			hpLbl.TextSize = 16
			hpLbl.TextColor3 = Color3.new(1, 1, 1)
			hpLbl.Text = string.format("%d / %d", safeMax, safeMax)
			hpLbl.ZIndex = 25
			hpLbl.Parent = track
			addTextStroke(hpLbl, 2)

			return fill, trail, hpLbl, trackScale
		end

		playerHpFill, playerHpTrail, playerHpText, playerTrackScale = buildSideBar(
			"PlayerHpSide",
			playerName,
			UDim2.new(0, 60, 0, 4),
			UDim2.new(0.5, -98, 0, 58),
			false,
			UIStyle.Colors.GreenA,
			UIStyle.Colors.GreenB,
			playerMaxHp
		)
		lastPlayerFrac = 1
		playerTrailToken += 1

		-- Center gold VS
		local vsCenter = Instance.new("TextLabel")
		vsCenter.Name = "HudVsLabel"
		vsCenter.Size = UDim2.fromOffset(68, 42)
		vsCenter.Position = UDim2.new(0.5, 0, 0, 10)
		vsCenter.AnchorPoint = Vector2.new(0.5, 0)
		vsCenter.BackgroundTransparency = 1
		vsCenter.Font = Enum.Font.FredokaOne
		vsCenter.TextScaled = true
		vsCenter.TextColor3 = UIStyle.Colors.YellowA
		vsCenter.Text = "VS"
		vsCenter.ZIndex = 24
		vsCenter.Parent = root
		addTextStroke(vsCenter, 3.5)

		-- Combo / Streak pill right below VS badge
		local combo = Instance.new("Frame")
		combo.Name = "ComboBadge"
		combo.Size = UDim2.fromOffset(128, 24)
		combo.Position = UDim2.new(0.5, 0, 0, 54)
		combo.AnchorPoint = Vector2.new(0.5, 0)
		combo.BackgroundColor3 = Color3.new(1, 1, 1)
		combo.BorderSizePixel = 0
		combo.Visible = false
		combo.ZIndex = 26
		combo.Parent = root
		UIStyle.Corner(combo, 10)
		UIStyle.Stroke(combo, 2.5, UIStyle.Colors.StrokeDark)
		UIStyle.Gradient(combo, UIStyle.Colors.YellowA, UIStyle.Colors.YellowB, 90)
		comboBadge = combo

		local cScale = Instance.new("UIScale")
		cScale.Scale = 1
		cScale.Parent = combo
		comboScale = cScale

		local cLbl = Instance.new("TextLabel")
		cLbl.Name = "ComboLabel"
		cLbl.Size = UDim2.new(1, -10, 1, -2)
		cLbl.Position = UDim2.fromScale(0.5, 0.5)
		cLbl.AnchorPoint = Vector2.new(0.5, 0.5)
		cLbl.BackgroundTransparency = 1
		cLbl.Font = Enum.Font.FredokaOne
		cLbl.TextScaled = true
		cLbl.TextColor3 = Color3.new(1, 1, 1)
		cLbl.Text = ""
		cLbl.ZIndex = 27
		cLbl.Parent = combo
		addTextStroke(cLbl, 2.5)
		comboLabel = cLbl

		bossHpFill, bossHpTrail, bossHpText, bossTrackScale = buildSideBar(
			"BossHpSide",
			string.upper(bossName),
			UDim2.new(0.5, 38, 0, 4),
			UDim2.new(0.5, -98, 0, 58),
			true,
			UIStyle.Colors.RedA,
			UIStyle.Colors.RedB,
			bossMaxHp
		)
		lastBossFrac = 1
		bossTrailToken += 1
	end

	local function pulseTrackScale(scaleObj: UIScale?)
		if not scaleObj or not scaleObj.Parent then
			return
		end
		scaleObj.Scale = 1.05
		TweenService:Create(
			scaleObj,
			TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		):Play()
	end

	function handle:SetPlayerHp(current: number, maxHp: number)
		if destroyed or not playerHpFill or not playerHpFill.Parent then
			return
		end
		local safeMax = math.max(1, math.floor(maxHp + 0.5))
		local safeCur = math.clamp(math.floor(current + 0.5), 0, safeMax)
		local frac = safeCur / safeMax

		if playerHpText and playerHpText.Parent then
			playerHpText.Text = string.format("%d / %d", safeCur, safeMax)
		end

		TweenService:Create(
			playerHpFill,
			TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(frac, 1) }
		):Play()

		if frac < lastPlayerFrac then
			pulseTrackScale(playerTrackScale)
		end

		playerTrailToken += 1
		local myToken = playerTrailToken
		if playerHpTrail and playerHpTrail.Parent then
			if frac >= lastPlayerFrac then
				playerHpTrail.Size = UDim2.fromScale(frac, 1)
			else
				task.delay(0.22, function()
					if destroyed or myToken ~= playerTrailToken or not playerHpTrail or not playerHpTrail.Parent then
						return
					end
					TweenService:Create(
						playerHpTrail,
						TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ Size = UDim2.fromScale(frac, 1) }
					):Play()
				end)
			end
		end
		lastPlayerFrac = frac
	end

	function handle:SetBossHp(current: number, maxHp: number)
		if destroyed or not bossHpFill or not bossHpFill.Parent then
			return
		end
		local safeMax = math.max(1, math.floor(maxHp + 0.5))
		local safeCur = math.clamp(math.floor(current + 0.5), 0, safeMax)
		local frac = safeCur / safeMax

		if bossHpText and bossHpText.Parent then
			bossHpText.Text = string.format("%d / %d", safeCur, safeMax)
		end

		TweenService:Create(
			bossHpFill,
			TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(frac, 1) }
		):Play()

		if frac < lastBossFrac then
			pulseTrackScale(bossTrackScale)
		end

		bossTrailToken += 1
		local myToken = bossTrailToken
		if bossHpTrail and bossHpTrail.Parent then
			if frac >= lastBossFrac then
				bossHpTrail.Size = UDim2.fromScale(frac, 1)
			else
				task.delay(0.22, function()
					if destroyed or myToken ~= bossTrailToken or not bossHpTrail or not bossHpTrail.Parent then
						return
					end
					TweenService:Create(
						bossHpTrail,
						TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ Size = UDim2.fromScale(frac, 1) }
					):Play()
				end)
			end
		end
		lastBossFrac = frac
	end

	function handle:SetComboStreak(streak: number, label: string?)
		if destroyed or not comboBadge or not comboBadge.Parent then
			return
		end
		if streak < 2 then
			comboBadge.Visible = false
			return
		end
		comboBadge.Visible = true
		if comboLabel and comboLabel.Parent then
			if label and #label > 0 then
				comboLabel.Text = string.format("x%d %s", math.floor(streak), string.upper(label))
			else
				comboLabel.Text = string.format("x%d STREAK!", math.floor(streak))
			end
		end
		if comboScale and comboScale.Parent then
			comboScale.Scale = 0.72
			TweenService:Create(
				comboScale,
				TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1.0 }
			):Play()
		end
	end

	-- 3. Vertical Moving Timing Bar (Right-Center)
	function handle:ShowTimingBar(onLock: () -> ())
		if destroyed then
			return
		end
		handle:HideTimingBar()
		handle:HideBonusRing()

		local locked = false
		local function triggerLock()
			if locked or destroyed then
				return
			end
			locked = true
			disconnectTimingInput()
			onLock()
		end

		local catcher = Instance.new("TextButton")
		catcher.Name = "TimingClickCatcher"
		catcher.Size = UDim2.fromScale(1, 1)
		catcher.BackgroundTransparency = 1
		catcher.Text = ""
		catcher.ZIndex = 28
		catcher.Parent = gui
		catcher.Activated:Connect(triggerLock)
		timingClickCatcher = catcher

		local root = Instance.new("Frame")
		root.Name = "VerticalTimingBar"
		root.Size = UDim2.fromOffset(180, TIMING_BAR_HEIGHT + 54)
		root.Position = UDim2.new(1, -110, 0.56, 0)
		root.AnchorPoint = Vector2.new(0.5, 0.5)
		root.BackgroundTransparency = 1
		root.ZIndex = 30
		root.Parent = gui
		applyCompactScale(root, TIMING_BAR_HEIGHT + 54)
		timingBarRoot = root

		timingPulseToken += 1
		local myPulseToken = timingPulseToken

		local backing = Instance.new("Frame")
		backing.Name = "MeterBacking"
		backing.Size = UDim2.new(0, 72, 0, TIMING_BAR_HEIGHT + 18)
		backing.Position = UDim2.new(0.5, 0, 0, -9)
		backing.AnchorPoint = Vector2.new(0.5, 0)
		backing.BackgroundColor3 = Color3.new(1, 1, 1)
		backing.BorderSizePixel = 0
		backing.ClipsDescendants = true
		backing.ZIndex = 30
		backing.Parent = root
		UIStyle.Corner(backing, 34)
		UIStyle.Stroke(backing, 4, UIStyle.Colors.StrokeDark)
		UIStyle.Gradient(backing, UIStyle.Colors.TileTop, UIStyle.Colors.TileBottom, 90)
		UIStyle.AddStuds(backing, { Corner = 34, TileSize = 48, Transparency = 0.85, ZIndex = 30 })

		local pill = Instance.new("Frame")
		pill.Name = "MeterPill"
		pill.Size = UDim2.new(0, 54, 0, TIMING_BAR_HEIGHT)
		pill.Position = UDim2.new(0.5, 0, 0, 0)
		pill.AnchorPoint = Vector2.new(0.5, 0)
		pill.BackgroundColor3 = Color3.new(1, 1, 1)
		pill.BorderSizePixel = 0
		pill.ClipsDescendants = true
		pill.ZIndex = 31
		pill.Parent = root
		UIStyle.Corner(pill, 27)
		UIStyle.Stroke(pill, 4, UIStyle.Colors.StrokeDark)

		local meterGrad = Instance.new("UIGradient")
		meterGrad.Rotation = 90
		meterGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, TIMING_SEGMENTS[1]),
			ColorSequenceKeypoint.new(0.199, TIMING_SEGMENTS[1]),
			ColorSequenceKeypoint.new(0.201, TIMING_SEGMENTS[2]),
			ColorSequenceKeypoint.new(0.399, TIMING_SEGMENTS[2]),
			ColorSequenceKeypoint.new(0.401, TIMING_SEGMENTS[3]),
			ColorSequenceKeypoint.new(0.599, TIMING_SEGMENTS[3]),
			ColorSequenceKeypoint.new(0.601, TIMING_SEGMENTS[4]),
			ColorSequenceKeypoint.new(0.799, TIMING_SEGMENTS[4]),
			ColorSequenceKeypoint.new(0.801, TIMING_SEGMENTS[5]),
			ColorSequenceKeypoint.new(1.0, TIMING_SEGMENTS[5]),
		})
		meterGrad.Parent = pill

		for idx, yFrac in ipairs({ 0.2, 0.4, 0.6, 0.8 }) do
			local divider = Instance.new("Frame")
			divider.Name = "SegmentDivider_" .. tostring(idx)
			divider.Size = UDim2.new(1, 0, 0, 2)
			divider.Position = UDim2.fromScale(0, yFrac)
			divider.AnchorPoint = Vector2.new(0, 0.5)
			divider.BackgroundColor3 = UIStyle.Colors.StrokeDark
			divider.BackgroundTransparency = 0.25
			divider.BorderSizePixel = 0
			divider.ZIndex = 32
			divider.Parent = pill
		end

		-- Pulsing gold sweet-spot cap highlight at top 15% (barPos >= 0.85)
		local sweetCap = Instance.new("Frame")
		sweetCap.Name = "SweetSpotCap"
		sweetCap.Size = UDim2.fromScale(1, 0.15)
		sweetCap.Position = UDim2.fromScale(0, 0)
		sweetCap.BackgroundColor3 = UIStyle.Colors.YellowA
		sweetCap.BackgroundTransparency = 0.58
		sweetCap.BorderSizePixel = 0
		sweetCap.ZIndex = 33
		sweetCap.Parent = pill

		task.spawn(function()
			while not destroyed and timingPulseToken == myPulseToken and sweetCap.Parent do
				TweenService:Create(
					sweetCap,
					TweenInfo.new(0.36, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
					{ BackgroundTransparency = 0.35 }
				):Play()
				task.wait(0.36)
				if destroyed or timingPulseToken ~= myPulseToken or not sweetCap.Parent then
					break
				end
				TweenService:Create(
					sweetCap,
					TweenInfo.new(0.36, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
					{ BackgroundTransparency = 0.72 }
				):Play()
				task.wait(0.36)
			end
		end)

		-- Subtle sweet-spot line at top 15% (barPos = 0.85)
		local sweetLine = Instance.new("Frame")
		sweetLine.Name = "SweetSpotLine"
		sweetLine.Size = UDim2.new(1, 0, 0, 3)
		sweetLine.Position = UDim2.fromScale(0, 0.15)
		sweetLine.BackgroundColor3 = UIStyle.Colors.YellowA
		sweetLine.BackgroundTransparency = 0.15
		sweetLine.BorderSizePixel = 0
		sweetLine.ZIndex = 34
		sweetLine.Parent = pill

		-- White horizontal cursor pill
		local cursor = Instance.new("Frame")
		cursor.Name = "TimingCursor"
		cursor.Size = UDim2.new(0, 74, 0, 18)
		cursor.Position = UDim2.new(0.5, 0, 0, TIMING_BAR_HEIGHT * 0.5)
		cursor.AnchorPoint = Vector2.new(0.5, 0.5)
		cursor.BackgroundColor3 = Color3.new(1, 1, 1)
		cursor.BorderSizePixel = 0
		cursor.ZIndex = 35
		cursor.Parent = root
		UIStyle.Corner(cursor, 9)
		UIStyle.Stroke(cursor, 3, UIStyle.Colors.StrokeDark)
		timingCursor = cursor

		-- Floating live damage preview beside cursor
		local preview = Instance.new("TextLabel")
		preview.Name = "PreviewDamage"
		preview.Size = UDim2.fromOffset(110, 34)
		preview.Position = UDim2.new(0.5, -46, 0, TIMING_BAR_HEIGHT * 0.5)
		preview.AnchorPoint = Vector2.new(1, 0.5)
		preview.BackgroundTransparency = 1
		preview.Font = Enum.Font.FredokaOne
		preview.TextSize = 26
		preview.TextColor3 = COLOR_GOLD
		preview.TextXAlignment = Enum.TextXAlignment.Right
		preview.Text = "+0"
		preview.ZIndex = 35
		preview.Parent = root
		addTextStroke(preview, 3)
		timingPreviewLbl = preview

		-- Prompt below meter
		local prompt = Instance.new("TextLabel")
		prompt.Name = "TapPrompt"
		prompt.Size = UDim2.fromOffset(190, 36)
		prompt.Position = UDim2.new(0.5, 0, 0, TIMING_BAR_HEIGHT + 12)
		prompt.AnchorPoint = Vector2.new(0.5, 0)
		prompt.BackgroundTransparency = 1
		prompt.Font = Enum.Font.FredokaOne
		prompt.TextSize = 22
		prompt.TextColor3 = Color3.new(1, 1, 1)
		prompt.Text = "TAP TO ATTACK!"
		prompt.ZIndex = 35
		prompt.Parent = root
		addTextStroke(prompt, 3)

		timingInputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed or destroyed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space then
				triggerLock()
			end
		end)
	end

	function handle:UpdateTimingBar(barPos: number, previewDamage: number)
		if destroyed then
			return
		end
		local clamped = math.clamp(barPos, 0, 1)
		local yPx = math.clamp((1 - clamped) * TIMING_BAR_HEIGHT, 9, TIMING_BAR_HEIGHT - 9)

		if timingCursor and timingCursor.Parent then
			timingCursor.Position = UDim2.new(0.5, 0, 0, yPx)
		end
		if timingPreviewLbl and timingPreviewLbl.Parent then
			timingPreviewLbl.Position = UDim2.new(0.5, -46, 0, yPx)
			timingPreviewLbl.Text = string.format("+%d", math.max(0, math.floor(previewDamage + 0.5)))
			timingPreviewLbl.TextColor3 = previewColorForBarPos(clamped)
		end
	end

	function handle:HideTimingBar()
		timingPulseToken += 1
		disconnectTimingInput()
		if timingClickCatcher then
			timingClickCatcher:Destroy()
			timingClickCatcher = nil
		end
		if timingBarRoot then
			timingBarRoot:Destroy()
			timingBarRoot = nil
		end
		timingCursor = nil
		timingPreviewLbl = nil
	end

	-- 4. Circular Bonus Timing Ring (Right-Center + Bottom STRIKE! Button)
	function handle:ShowBonusRing(targetDeg: number, onStrike: () -> ())
		if destroyed then
			return
		end
		handle:HideTimingBar()
		handle:HideBonusRing()

		local struck = false
		local function triggerStrike()
			if struck or destroyed then
				return
			end
			struck = true
			disconnectBonusInput()
			onStrike()
		end

		local catcher = Instance.new("TextButton")
		catcher.Name = "BonusClickCatcher"
		catcher.Size = UDim2.fromScale(1, 1)
		catcher.BackgroundTransparency = 1
		catcher.Text = ""
		catcher.ZIndex = 28
		catcher.Parent = gui
		catcher.Activated:Connect(triggerStrike)
		bonusClickCatcher = catcher

		local root = Instance.new("Frame")
		root.Name = "CircularBonusRing"
		root.Size = UDim2.fromOffset(176, 206)
		root.Position = UDim2.new(1, -135, 0.56, 0)
		root.AnchorPoint = Vector2.new(0.5, 0.5)
		root.BackgroundTransparency = 1
		root.ZIndex = 30
		root.Parent = gui
		applyCompactScale(root, 206)
		bonusRingRoot = root

		-- Outer glossy dark circular bezel (148x148)
		local ringOuter = Instance.new("Frame")
		ringOuter.Name = "RingOuter"
		ringOuter.Size = UDim2.fromOffset(148, 148)
		ringOuter.Position = UDim2.new(0.5, 0, 0, 0)
		ringOuter.AnchorPoint = Vector2.new(0.5, 0)
		ringOuter.BackgroundColor3 = Color3.new(1, 1, 1)
		ringOuter.BorderSizePixel = 0
		ringOuter.ZIndex = 31
		ringOuter.Parent = root
		UIStyle.Corner(ringOuter, 0, 1)
		UIStyle.Stroke(ringOuter, 5, UIStyle.Colors.StrokeDark)
		UIStyle.Gradient(ringOuter, UIStyle.Colors.TileTop, UIStyle.Colors.TileBottom, 90)

		-- Perimeter target zone ticks around targetDeg:
		-- Outer white zone (±28°) and bright gold center zone (±12°)
		local function addRingTick(angleDeg: number, widthPx: number, heightPx: number, color: Color3, zIdx: number)
			local holder = Instance.new("Frame")
			holder.Size = UDim2.fromScale(1, 1)
			holder.Position = UDim2.fromScale(0.5, 0.5)
			holder.AnchorPoint = Vector2.new(0.5, 0.5)
			holder.BackgroundTransparency = 1
			holder.Rotation = angleDeg
			holder.ZIndex = zIdx
			holder.Parent = ringOuter

			local tick = Instance.new("Frame")
			tick.Size = UDim2.fromOffset(widthPx, heightPx)
			tick.Position = UDim2.new(0.5, 0, 0, 3)
			tick.AnchorPoint = Vector2.new(0.5, 0)
			tick.BackgroundColor3 = color
			tick.BorderSizePixel = 0
			tick.ZIndex = zIdx
			tick.Parent = holder
			UIStyle.Corner(tick, 3)
		end

		for _, offset in ipairs({ -28, -22, -16, 16, 22, 28 }) do
			addRingTick(targetDeg + offset, 8, 24, COLOR_BORDER_WHITE, 32)
		end
		for _, offset in ipairs({ -11, -5.5, 0, 5.5, 11 }) do
			addRingTick(targetDeg + offset, 9, 26, COLOR_GOLD, 33)
		end

		-- Inner dark circle cutout
		local ringInner = Instance.new("Frame")
		ringInner.Name = "RingInner"
		ringInner.Size = UDim2.fromOffset(90, 90)
		ringInner.Position = UDim2.fromScale(0.5, 0.5)
		ringInner.AnchorPoint = Vector2.new(0.5, 0.5)
		ringInner.BackgroundColor3 = Color3.new(1, 1, 1)
		ringInner.BorderSizePixel = 0
		ringInner.ZIndex = 34
		ringInner.Parent = ringOuter
		UIStyle.Corner(ringInner, 0, 1)
		UIStyle.Stroke(ringInner, 3, UIStyle.Colors.StrokeDark)
		UIStyle.Gradient(ringInner, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

		-- Stylized center impact emblem
		local centerIcon = Instance.new("TextLabel")
		centerIcon.Name = "CenterEmblem"
		centerIcon.Size = UDim2.fromScale(0.7, 0.7)
		centerIcon.Position = UDim2.fromScale(0.5, 0.5)
		centerIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		centerIcon.BackgroundTransparency = 1
		centerIcon.Font = Enum.Font.FredokaOne
		centerIcon.TextScaled = true
		centerIcon.TextColor3 = COLOR_GOLD
		centerIcon.Text = "★"
		centerIcon.ZIndex = 35
		centerIcon.Parent = ringInner
		addTextStroke(centerIcon, 2.5)

		-- Rotating white pointer needle
		local needleHolder = Instance.new("Frame")
		needleHolder.Name = "NeedleHolder"
		needleHolder.Size = UDim2.fromScale(1, 1)
		needleHolder.Position = UDim2.fromScale(0.5, 0.5)
		needleHolder.AnchorPoint = Vector2.new(0.5, 0.5)
		needleHolder.BackgroundTransparency = 1
		needleHolder.Rotation = 0
		needleHolder.ZIndex = 36
		needleHolder.Parent = ringOuter
		bonusNeedleHolder = needleHolder

		local needleBar = Instance.new("Frame")
		needleBar.Name = "NeedlePointer"
		needleBar.Size = UDim2.fromOffset(8, 34)
		needleBar.Position = UDim2.new(0.5, 0, 0, -5)
		needleBar.AnchorPoint = Vector2.new(0.5, 0)
		needleBar.BackgroundColor3 = Color3.new(1, 1, 1)
		needleBar.BorderSizePixel = 0
		needleBar.ZIndex = 37
		needleBar.Parent = needleHolder
		UIStyle.Corner(needleBar, 4)
		UIStyle.Stroke(needleBar, 2.5, UIStyle.Colors.StrokeDark)

		-- Countdown bar underneath
		local timerTrack = Instance.new("Frame")
		timerTrack.Name = "CountdownTrack"
		timerTrack.Size = UDim2.fromOffset(148, 16)
		timerTrack.Position = UDim2.new(0.5, 0, 0, 158)
		timerTrack.AnchorPoint = Vector2.new(0.5, 0)
		timerTrack.BackgroundColor3 = Color3.new(1, 1, 1)
		timerTrack.BorderSizePixel = 0
		timerTrack.ClipsDescendants = true
		timerTrack.ZIndex = 32
		timerTrack.Parent = root
		UIStyle.Corner(timerTrack, 8)
		UIStyle.Stroke(timerTrack, 2.5, UIStyle.Colors.StrokeDark)
		UIStyle.Gradient(timerTrack, UIStyle.Colors.TileTop, UIStyle.Colors.TileBottom, 90)

		local timerFill = Instance.new("Frame")
		timerFill.Name = "CountdownFill"
		timerFill.Size = UDim2.fromScale(1, 1)
		timerFill.BackgroundColor3 = Color3.new(1, 1, 1)
		timerFill.BorderSizePixel = 0
		timerFill.ZIndex = 33
		timerFill.Parent = timerTrack
		UIStyle.Corner(timerFill, 7)
		UIStyle.Gradient(timerFill, UIStyle.Colors.YellowA, COLOR_TIMER_ORANGE, 90)
		bonusTimerFill = timerFill

		local timerLbl = Instance.new("TextLabel")
		timerLbl.Name = "CountdownLabel"
		timerLbl.Size = UDim2.fromOffset(148, 24)
		timerLbl.Position = UDim2.new(0.5, 0, 0, 178)
		timerLbl.AnchorPoint = Vector2.new(0.5, 0)
		timerLbl.BackgroundTransparency = 1
		timerLbl.Font = Enum.Font.FredokaOne
		timerLbl.TextSize = 18
		timerLbl.TextColor3 = UIStyle.Colors.YellowA
		timerLbl.Text = "1.6s"
		timerLbl.ZIndex = 33
		timerLbl.Parent = root
		addTextStroke(timerLbl, 2.5)
		bonusTimerLbl = timerLbl

		-- Bottom-center green STRIKE! GlossButton with shine
		local strikeBtn = UIStyle.GlossButton({
			Parent = gui,
			Text = "STRIKE!",
			Size = UDim2.new(0, 220, 0, 64),
			Position = UDim2.new(0.5, 0, 1, -86),
			AnchorPoint = Vector2.new(0.5, 0.5),
			TopColor = UIStyle.Colors.GreenA,
			BottomColor = UIStyle.Colors.GreenB,
			Corner = 16,
			Stroke = 4,
			TextStroke = 3,
			ZIndex = 35,
			PadX = 16,
			PadY = 8,
		})
		strikeBtn.Name = "StrikeButton"
		strikeBtn.ClipsDescendants = true
		UIStyle.AddShine(strikeBtn, { Corner = 16, ZIndex = 36, Interval = 2.4, Duration = 0.7, PeakTransparency = 0.68 })
		strikeBtn.Activated:Connect(triggerStrike)
		bonusStrikeBtn = strikeBtn

		bonusInputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed or destroyed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space then
				triggerStrike()
			end
		end)
	end

	function handle:UpdateBonusRing(needleDeg: number, remainingSec: number, maxSec: number)
		if destroyed then
			return
		end
		if bonusNeedleHolder and bonusNeedleHolder.Parent then
			bonusNeedleHolder.Rotation = needleDeg
		end
		local safeMax = math.max(0.01, maxSec)
		local frac = math.clamp(remainingSec / safeMax, 0, 1)
		if bonusTimerFill and bonusTimerFill.Parent then
			bonusTimerFill.Size = UDim2.fromScale(frac, 1)
		end
		if bonusTimerLbl and bonusTimerLbl.Parent then
			bonusTimerLbl.Text = string.format("%.1fs", math.max(0, remainingSec))
		end
	end

	function handle:HideBonusRing()
		disconnectBonusInput()
		if bonusClickCatcher then
			bonusClickCatcher:Destroy()
			bonusClickCatcher = nil
		end
		if bonusRingRoot then
			bonusRingRoot:Destroy()
			bonusRingRoot = nil
		end
		if bonusStrikeBtn then
			bonusStrikeBtn:Destroy()
			bonusStrikeBtn = nil
		end
		bonusNeedleHolder = nil
		bonusTimerFill = nil
		bonusTimerLbl = nil
	end

	-- 5. Floating Hit / Bonus Popups
	function handle:SpawnHitPopup(text: string, color: Color3?, isBig: boolean?)
		if destroyed or not gui.Parent then
			return
		end
		local big = isBig == true
		local jitterX = (math.random() - 0.5) * 0.14
		local jitterY = (math.random() - 0.5) * 0.06
		local startX = 0.5 + jitterX
		local startY = (if big then 0.34 else 0.40) + jitterY

		local popup = Instance.new("TextLabel")
		popup.Name = "HitPopup"
		popup.Size = if big then UDim2.fromOffset(360, 62) else UDim2.fromOffset(260, 46)
		popup.AnchorPoint = Vector2.new(0.5, 0.5)
		popup.Position = UDim2.fromScale(startX, startY)
		popup.BackgroundTransparency = 1
		popup.Font = Enum.Font.FredokaOne
		popup.TextSize = if big then 44 else 30
		popup.TextColor3 = color or COLOR_GOLD
		popup.Text = text
		popup.ZIndex = 40
		popup.Parent = gui

		local stroke = addTextStroke(popup, if big then 4 else 3)

		if big then
			local sc = Instance.new("UIScale")
			sc.Scale = 0.65
			sc.Parent = popup
			TweenService:Create(
				sc,
				TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1.05 }
			):Play()
		end

		local lifetime = if big then 0.8 else 0.6
		local tweenInfo = TweenInfo.new(lifetime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(popup, tweenInfo, {
			Position = UDim2.fromScale(startX, startY - (if big then 0.11 else 0.09)),
			TextTransparency = 1,
		}):Play()
		TweenService:Create(stroke, tweenInfo, {
			Transparency = 1,
		}):Play()

		task.delay(lifetime + 0.02, function()
			if popup.Parent then
				popup:Destroy()
			end
		end)
	end

	-- 6. Screen Impact Flash & Red Danger Vignette
	function handle:FlashScreen(color: Color3, peakAlpha: number, duration: number)
		if destroyed or not impactFlash.Parent then
			return
		end
		if impactFlashTween then
			impactFlashTween:Cancel()
			impactFlashTween = nil
		end
		local clampedAlpha = math.clamp(peakAlpha, 0, 0.65)
		local safeDuration = math.max(0.05, duration)
		impactFlash.BackgroundColor3 = color
		impactFlash.BackgroundTransparency = 1 - clampedAlpha
		local tw = TweenService:Create(
			impactFlash,
			TweenInfo.new(safeDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		)
		impactFlashTween = tw
		tw:Play()
	end

	function handle:SetDangerVignette(alpha: number)
		if destroyed or not vignette.Parent then
			return
		end
		vignette.BackgroundTransparency = 1 - math.clamp(alpha, 0, 0.4)
	end

	-- 7. Skip Button
	function handle:ShowSkipButton(onSkip: () -> ())
		if destroyed then
			return
		end
		handle:HideSkipButton()

		local btn = UIStyle.GlossButton({
			Parent = gui,
			Text = "SKIP >>",
			Size = UDim2.fromOffset(124, 42),
			Position = UDim2.new(1, -144, 0, 64),
			TopColor = UIStyle.Colors.TileTop,
			BottomColor = UIStyle.Colors.TileBottom,
			Corner = 10,
			Stroke = 3,
			TextStroke = 2.5,
			ZIndex = 220,
			PadX = 10,
			PadY = 6,
		})
		btn.Name = "SkipButton"
		btn.Activated:Connect(onSkip)
		skipBtn = btn
	end

	function handle:HideSkipButton()
		if skipBtn then
			skipBtn:Destroy()
			skipBtn = nil
		end
	end

	-- 8. Lower-Screen Surf Buddy Reward UI (keeps viewport center Y = 0.22..0.64 completely unobstructed)
	function handle:ShowRewardCard(
		bossName: string,
		buffText: string,
		autoEquipped: boolean,
		onContinue: () -> ()
	)
		if destroyed then
			return
		end
		handle:HideTimingBar()
		handle:HideBonusRing()
		clearEndCards()
		if battleHudRoot then
			battleHudRoot.Visible = false
		end
		vignette.BackgroundTransparency = 1

		local overlay = Instance.new("Frame")
		overlay.Name = "SurfBuddyRewardOverlay"
		overlay.Size = UDim2.fromScale(1, 1)
		overlay.BackgroundTransparency = 1
		overlay.ZIndex = 45
		overlay.Parent = gui
		rewardCard = overlay

		-- Top Celebratory Header Ribbon (Y = 0.12) with rotating golden sunrays
		local ribbon = Instance.new("Frame")
		ribbon.Name = "RewardHeaderRibbon"
		ribbon.Size = UDim2.new(0.84, 0, 0, 64)
		ribbon.Position = UDim2.fromScale(0.5, 0.12)
		ribbon.AnchorPoint = Vector2.new(0.5, 0.5)
		ribbon.BackgroundTransparency = 1
		ribbon.ZIndex = 46
		ribbon.Parent = overlay
		local ribbonConstraint = Instance.new("UISizeConstraint")
		ribbonConstraint.MaxSize = Vector2.new(520, 64)
		ribbonConstraint.Parent = ribbon

		local ribbonSunrays = Instance.new("Frame")
		ribbonSunrays.Name = "RibbonSunrays"
		ribbonSunrays.Size = UDim2.fromOffset(220, 220)
		ribbonSunrays.Position = UDim2.fromScale(0.5, 0.5)
		ribbonSunrays.AnchorPoint = Vector2.new(0.5, 0.5)
		ribbonSunrays.BackgroundTransparency = 1
		ribbonSunrays.ZIndex = 45
		ribbonSunrays.Parent = ribbon
		UIStyle.AddSunrays(ribbonSunrays, {
			Color = UIStyle.Colors.YellowA,
			Transparency = 0.28,
			SpeedDegPerSec = 24,
			Scale = 1.45,
			ZIndex = 45,
		})

		local headerLbl = Instance.new("TextLabel")
		headerLbl.Name = "RewardHeader"
		headerLbl.Size = UDim2.fromScale(1, 1)
		headerLbl.BackgroundTransparency = 1
		headerLbl.Font = Enum.Font.FredokaOne
		headerLbl.TextScaled = true
		headerLbl.TextColor3 = UIStyle.Colors.YellowA
		headerLbl.Text = "NEW SURF BUDDY!"
		headerLbl.ZIndex = 47
		headerLbl.Parent = ribbon
		addTextStroke(headerLbl, 4.5, UIStyle.Colors.StrokeDark)

		local ribbonScale = Instance.new("UIScale")
		ribbonScale.Scale = 0.65
		ribbonScale.Parent = ribbon
		TweenService:Create(
			ribbonScale,
			TweenInfo.new(0.36, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		):Play()

		-- Lower-Third Glossy Card (Y = 0.80, max size 520 x 188)
		local card = Instance.new("Frame")
		card.Name = "SurfBuddyRewardCard"
		card.Size = UDim2.new(0.92, 0, 0, 188)
		card.AnchorPoint = Vector2.new(0.5, 0.5)
		card.Position = UDim2.fromScale(0.5, 0.80)
		card.BackgroundColor3 = Color3.new(1, 1, 1)
		card.BorderSizePixel = 0
		card.ClipsDescendants = true
		card.ZIndex = 46
		card.Parent = overlay
		local cardConstraint = Instance.new("UISizeConstraint")
		cardConstraint.MaxSize = Vector2.new(520, 188)
		cardConstraint.Parent = card
		UIStyle.Corner(card, 20)
		UIStyle.Stroke(card, 4, UIStyle.Colors.YellowA)
		UIStyle.Gradient(card, UIStyle.Colors.PanelA, UIStyle.Colors.PanelB, 90)
		UIStyle.AddStuds(card, { Corner = 20, TileSize = 56, Transparency = 0.84, ZIndex = 46 })
		UIStyle.AddShine(card, { Corner = 20, ZIndex = 47, Interval = 3.2, Duration = 0.8, PeakTransparency = 0.74 })

		local popScale = Instance.new("UIScale")
		popScale.Scale = 0.78
		popScale.Parent = card
		TweenService:Create(
			popScale,
			TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		):Play()

		local bossLbl = Instance.new("TextLabel")
		bossLbl.Name = "RewardBossName"
		bossLbl.Size = UDim2.new(1, -28, 0, 34)
		bossLbl.Position = UDim2.fromOffset(14, 10)
		bossLbl.BackgroundTransparency = 1
		bossLbl.Font = Enum.Font.FredokaOne
		bossLbl.TextScaled = true
		bossLbl.TextColor3 = Color3.new(1, 1, 1)
		bossLbl.Text = string.upper(bossName)
		bossLbl.ZIndex = 48
		bossLbl.Parent = card
		addTextStroke(bossLbl, 3)

		-- Color-coded stat buff pills row
		local pillsRow = Instance.new("Frame")
		pillsRow.Name = "BuffPillsRow"
		pillsRow.Size = UDim2.new(1, -32, 0, 34)
		pillsRow.Position = UDim2.fromOffset(16, 48)
		pillsRow.BackgroundTransparency = 1
		pillsRow.ZIndex = 48
		pillsRow.Parent = card

		local pillsLayout = Instance.new("UIListLayout")
		pillsLayout.FillDirection = Enum.FillDirection.Horizontal
		pillsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		pillsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		pillsLayout.Padding = UDim.new(0, 8)
		pillsLayout.Parent = pillsRow

		local pills = splitBuffPills(buffText)
		local pillWidth = math.clamp(math.floor(460 / math.max(1, #pills)), 108, 250)
		for idx, pillText in ipairs(pills) do
			local topCol, botCol = buffPillColors(pillText)
			local pill = Instance.new("TextLabel")
			pill.Name = "BuffPill_" .. tostring(idx)
			pill.Size = UDim2.fromOffset(pillWidth, 30)
			pill.BackgroundColor3 = Color3.new(1, 1, 1)
			pill.Font = Enum.Font.FredokaOne
			pill.TextSize = 15
			pill.TextColor3 = Color3.new(1, 1, 1)
			pill.Text = pillText
			pill.ZIndex = 49
			pill.Parent = pillsRow
			UIStyle.Corner(pill, 10)
			UIStyle.Stroke(pill, 2.5, UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(pill, topCol, botCol, 90)
			addTextStroke(pill, 2)
		end

		-- Optional glossy green AUTO-EQUIPPED! badge
		if autoEquipped then
			local badge = Instance.new("TextLabel")
			badge.Name = "AutoEquippedBadge"
			badge.Size = UDim2.fromOffset(196, 26)
			badge.AnchorPoint = Vector2.new(0.5, 0)
			badge.Position = UDim2.new(0.5, 0, 0, 88)
			badge.BackgroundColor3 = Color3.new(1, 1, 1)
			badge.Font = Enum.Font.FredokaOne
			badge.TextSize = 15
			badge.TextColor3 = Color3.new(1, 1, 1)
			badge.Text = "AUTO-EQUIPPED!"
			badge.ZIndex = 48
			badge.Parent = card
			UIStyle.Corner(badge, 10)
			UIStyle.Stroke(badge, 2.5, UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(badge, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB, 90)
			addTextStroke(badge, 2)
		end

		-- Bouncy AWESOME! GlossButton with shine
		local continued = false
		local contBtn = UIStyle.GlossButton({
			Parent = card,
			Text = "AWESOME!",
			Size = UDim2.fromOffset(220, 46),
			Position = UDim2.new(0.5, 0, 1, -12),
			AnchorPoint = Vector2.new(0.5, 1),
			TopColor = UIStyle.Colors.GreenA,
			BottomColor = UIStyle.Colors.GreenB,
			Corner = 14,
			Stroke = 3.5,
			TextStroke = 2.5,
			ZIndex = 49,
			PadX = 16,
			PadY = 6,
		})
		contBtn.Name = "ContinueButton"
		contBtn.ClipsDescendants = true
		UIStyle.AddShine(contBtn, { Corner = 14, ZIndex = 50, Interval = 2.6, Duration = 0.75, PeakTransparency = 0.68 })
		contBtn.Activated:Connect(function()
			if continued or destroyed then
				return
			end
			continued = true
			onContinue()
		end)
	end

	-- 9. Outcome Banner (KO!, GATE CLEARED!, DEFEATED!)
	function handle:ShowOutcomeBanner(text: string, color: Color3, subText: string?)
		if destroyed then
			return
		end
		handle:HideTimingBar()
		handle:HideBonusRing()
		clearEndCards()
		vignette.BackgroundTransparency = 1

		local container = Instance.new("Frame")
		container.Name = "OutcomeContainer"
		container.Size = UDim2.fromScale(1, 1)
		container.BackgroundTransparency = 1
		container.ZIndex = 42
		container.Parent = gui
		outcomeContainer = container

		-- Rotating sunrays behind KO! / GATE CLEARED! banner
		local sunrayHolder = Instance.new("Frame")
		sunrayHolder.Name = "OutcomeSunrays"
		sunrayHolder.Size = UDim2.fromOffset(280, 280)
		sunrayHolder.Position = UDim2.fromScale(0.5, 0.24)
		sunrayHolder.AnchorPoint = Vector2.new(0.5, 0.5)
		sunrayHolder.BackgroundTransparency = 1
		sunrayHolder.ZIndex = 42
		sunrayHolder.Parent = container
		UIStyle.AddSunrays(sunrayHolder, {
			Color = color,
			Transparency = 0.32,
			SpeedDegPerSec = 26,
			Scale = 1.45,
			ZIndex = 42,
		})

		local bannerFrame = Instance.new("Frame")
		bannerFrame.Name = "OutcomeBannerFrame"
		bannerFrame.Size = UDim2.new(0.68, 0, 0, 78)
		bannerFrame.Position = UDim2.fromScale(0.5, 0.24)
		bannerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
		bannerFrame.BackgroundColor3 = Color3.new(1, 1, 1)
		bannerFrame.BorderSizePixel = 0
		bannerFrame.ClipsDescendants = true
		bannerFrame.ZIndex = 43
		bannerFrame.Parent = container
		local bannerConstraint = Instance.new("UISizeConstraint")
		bannerConstraint.MaxSize = Vector2.new(540, 78)
		bannerConstraint.Parent = bannerFrame
		UIStyle.Corner(bannerFrame, 18)
		UIStyle.Stroke(bannerFrame, 4, color)
		UIStyle.Gradient(bannerFrame, UIStyle.Colors.PanelA, UIStyle.Colors.PanelB, 90)
		UIStyle.AddStuds(bannerFrame, { Corner = 18, TileSize = 56, Transparency = 0.84, ZIndex = 43 })
		UIStyle.AddShine(bannerFrame, { Corner = 18, ZIndex = 44, Interval = 2.8, Duration = 0.75, PeakTransparency = 0.7 })

		local banner = Instance.new("TextLabel")
		banner.Name = "OutcomeBanner"
		banner.Size = UDim2.new(1, -24, 1, -12)
		banner.Position = UDim2.fromScale(0.5, 0.5)
		banner.AnchorPoint = Vector2.new(0.5, 0.5)
		banner.BackgroundTransparency = 1
		banner.TextColor3 = color
		banner.Font = Enum.Font.FredokaOne
		banner.TextScaled = true
		banner.Text = text
		banner.ZIndex = 45
		banner.Parent = bannerFrame
		addTextStroke(banner, 3.5)

		local sc = Instance.new("UIScale")
		sc.Scale = 0.72
		sc.Parent = bannerFrame
		TweenService:Create(
			sc,
			TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		):Play()

		if subText and #subText > 0 then
			local sub = Instance.new("TextLabel")
			sub.Name = "OutcomeSubText"
			sub.Size = UDim2.new(0.52, 0, 0, 40)
			sub.Position = UDim2.new(0.5, 0, 0.24, 66)
			sub.AnchorPoint = Vector2.new(0.5, 0.5)
			sub.BackgroundColor3 = Color3.new(1, 1, 1)
			sub.TextColor3 = Color3.fromRGB(255, 235, 130)
			sub.Font = Enum.Font.FredokaOne
			sub.TextScaled = true
			sub.Text = subText
			sub.ZIndex = 43
			sub.Parent = container
			local subConstraint = Instance.new("UISizeConstraint")
			subConstraint.MaxSize = Vector2.new(420, 40)
			subConstraint.Parent = sub
			UIStyle.Corner(sub, 12)
			UIStyle.Stroke(sub, 3, UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(sub, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)
			addTextStroke(sub, 2)
		end
	end

	-- 10. Clean Destroy
	function handle:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		vsPulseToken += 1
		timingPulseToken += 1
		playerTrailToken += 1
		bossTrailToken += 1
		if impactFlashTween then
			impactFlashTween:Cancel()
			impactFlashTween = nil
		end
		disconnectIntroInput()
		disconnectTimingInput()
		disconnectBonusInput()
		if gui.Parent then
			gui:Destroy()
		end
	end

	return handle
end

return GuardianClashUI
