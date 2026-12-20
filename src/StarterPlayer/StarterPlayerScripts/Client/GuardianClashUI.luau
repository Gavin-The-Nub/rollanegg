--!strict
-- Pokémon-style UI controller for the Guardian Boss Battle & Capture Cutscene:
--   - White double-flash + black shutter bar scene transitions
--   - Top-left Boss HP/Nameplate card & bottom-right Player HP/Nameplate card
--   - Bottom Pokémon dialogue & ATTACK! action box with live combo counter
--   - Floating hit damage/crit popups, danger vignette, skip button, and "GOTCHA!" capture reward card
-- All 3D arena, boss, camera, character, and VFX orchestration lives in GuardianFightDirector.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local GuardianClashUI = {}

local COLOR_NAVY_BG = Color3.fromRGB(20, 26, 44)
local COLOR_NAVY_DARK = Color3.fromRGB(14, 18, 32)
local COLOR_BORDER_WHITE = Color3.fromRGB(245, 248, 255)
local COLOR_HP_GREEN = Color3.fromRGB(95, 235, 95)
local COLOR_HP_YELLOW = Color3.fromRGB(255, 210, 65)
local COLOR_HP_RED = Color3.fromRGB(245, 75, 75)
local COLOR_GOLD = Color3.fromRGB(255, 215, 75)
local COLOR_GOLD_DARK = Color3.fromRGB(235, 155, 25)
local COLOR_PLAYER_PWR = Color3.fromRGB(110, 235, 115)

export type ClashUIHandle = {
	PlayTransitionIn: (self: ClashUIHandle, duration: number?) -> (),
	PlayTransitionOut: (self: ClashUIHandle, duration: number?) -> (),
	ShowIntroBanner: (self: ClashUIHandle, guardianName: string, onSkip: () -> (), powerText: string?) -> (),
	HideIntroBanner: (self: ClashUIHandle) -> (),
	ShowBattleHud: (
		self: ClashUIHandle,
		bossName: string,
		bossPowerText: string,
		playerPowerText: string,
		buddyCount: number,
		onTap: () -> ()
	) -> (),
	SetBossHp: (self: ClashUIHandle, fraction: number) -> (),
	SetPlayerHp: (self: ClashUIHandle, fraction: number) -> (),
	SetDialogue: (self: ClashUIHandle, text: string) -> (),
	SetCombo: (self: ClashUIHandle, count: number) -> (),
	PulseTap: (self: ClashUIHandle) -> (),
	FlashCombo: (self: ClashUIHandle) -> (),
	SpawnHitPopup: (self: ClashUIHandle, text: string, color: Color3?) -> (),
	SetDangerVignette: (self: ClashUIHandle, alpha: number) -> (),
	ShowSkipButton: (self: ClashUIHandle, onSkip: () -> ()) -> (),
	HideSkipButton: (self: ClashUIHandle) -> (),
	ShowCaptureReward: (self: ClashUIHandle, guardianName: string, buffText: string, autoEquipped: boolean) -> (),
	ShowOutcomeBanner: (self: ClashUIHandle, text: string, color: Color3, subText: string?) -> (),
	Destroy: (self: ClashUIHandle) -> (),
}

local function hpColorForFraction(fraction: number): Color3
	if fraction > 0.5 then
		return COLOR_HP_GREEN
	elseif fraction >= 0.2 then
		return COLOR_HP_YELLOW
	else
		return COLOR_HP_RED
	end
end

local function createHpBar(parent: Instance, pos: UDim2, size: UDim2, zIndex: number): Frame
	local holder = Instance.new("Frame")
	holder.Name = "HpRow"
	holder.Size = size
	holder.Position = pos
	holder.BackgroundTransparency = 1
	holder.ZIndex = zIndex
	holder.Parent = parent

	local tag = Instance.new("TextLabel")
	tag.Name = "HpTag"
	tag.Size = UDim2.new(0, 30, 1, 0)
	tag.BackgroundTransparency = 1
	tag.Font = Enum.Font.FredokaOne
	tag.TextSize = 16
	tag.TextColor3 = COLOR_GOLD
	tag.TextXAlignment = Enum.TextXAlignment.Left
	tag.Text = "HP"
	tag.ZIndex = zIndex + 1
	tag.Parent = holder

	local track = Instance.new("Frame")
	track.Name = "HpTrack"
	track.Size = UDim2.new(1, -34, 0, 16)
	track.Position = UDim2.new(0, 34, 0.5, 0)
	track.AnchorPoint = Vector2.new(0, 0.5)
	track.BackgroundColor3 = COLOR_NAVY_DARK
	track.BorderSizePixel = 0
	track.ClipsDescendants = true
	track.ZIndex = zIndex + 1
	track.Parent = holder
	UIStyle.Corner(track, 6)
	UIStyle.Stroke(track, 2, Color3.fromRGB(70, 82, 110))

	local fill = Instance.new("Frame")
	fill.Name = "HpFill"
	fill.Size = UDim2.new(1, 0, 1, 0)
	fill.BackgroundColor3 = COLOR_HP_GREEN
	fill.BorderSizePixel = 0
	fill.ZIndex = zIndex + 2
	fill.Parent = track
	UIStyle.Corner(fill, 5)

	return fill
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
	local inputConn: RBXScriptConnection? = nil

	-- Intro / Skip / Outcome / Capture Reward containers
	local introBanner: TextLabel? = nil
	local introSubBadge: TextLabel? = nil
	local skipBtn: TextButton? = nil
	local outcomeContainer: Frame? = nil
	local captureCard: Frame? = nil

	-- Battle HUD containers & controls
	local battleHudRoot: Frame? = nil
	local bossHpFill: Frame? = nil
	local playerHpFill: Frame? = nil
	local dialogueLbl: TextLabel? = nil
	local attackBtn: TextButton? = nil
	local attackScale: UIScale? = nil
	local comboSubLbl: TextLabel? = nil

	-- Full-screen danger vignette (ZIndex 5)
	local vignette = Instance.new("Frame")
	vignette.Name = "DangerVignette"
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundColor3 = Color3.fromRGB(220, 35, 35)
	vignette.BackgroundTransparency = 1
	vignette.BorderSizePixel = 0
	vignette.ZIndex = 5
	vignette.Parent = gui

	-- Full-screen white flash overlay for combo hits & transition flashes (ZIndex 35)
	local flashFrame = Instance.new("Frame")
	flashFrame.Name = "WhiteFlash"
	flashFrame.Size = UDim2.fromScale(1, 1)
	flashFrame.BackgroundColor3 = Color3.new(1, 1, 1)
	flashFrame.BackgroundTransparency = 1
	flashFrame.BorderSizePixel = 0
	flashFrame.ZIndex = 35
	flashFrame.Parent = gui

	-- Pokémon black shutter bars (ZIndex 40, start offscreen)
	local shutterTop = Instance.new("Frame")
	shutterTop.Name = "ShutterTop"
	shutterTop.Size = UDim2.fromScale(1, 0.52)
	shutterTop.Position = UDim2.fromScale(0, -0.52)
	shutterTop.BackgroundColor3 = Color3.fromRGB(8, 10, 16)
	shutterTop.BorderSizePixel = 0
	shutterTop.ZIndex = 40
	shutterTop.Parent = gui

	local shutterBottom = Instance.new("Frame")
	shutterBottom.Name = "ShutterBottom"
	shutterBottom.Size = UDim2.fromScale(1, 0.52)
	shutterBottom.Position = UDim2.fromScale(0, 1.0)
	shutterBottom.BackgroundColor3 = Color3.fromRGB(8, 10, 16)
	shutterBottom.BorderSizePixel = 0
	shutterBottom.ZIndex = 40
	shutterBottom.Parent = gui

	local handle = {} :: ClashUIHandle

	local function disconnectInput()
		if inputConn then
			inputConn:Disconnect()
			inputConn = nil
		end
	end

	local function hideBattleHud()
		disconnectInput()
		if battleHudRoot then
			battleHudRoot.Visible = false
		end
	end

	local function clearEndCards()
		if outcomeContainer then
			outcomeContainer:Destroy()
			outcomeContainer = nil
		end
		if captureCard then
			captureCard:Destroy()
			captureCard = nil
		end
	end

	function handle:PlayTransitionIn(duration: number?)
		if destroyed then
			return
		end
		local totalDuration = math.max(0.15, duration or 0.55)
		local flashStep = math.min(0.06, totalDuration * 0.14)
		local shutterDuration = math.max(0.1, totalDuration - flashStep * 4)

		-- Crisp white double-flash before shutter bars close
		for _ = 1, 2 do
			if destroyed or not flashFrame.Parent then
				return
			end
			flashFrame.BackgroundTransparency = 0.08
			TweenService:Create(
				flashFrame,
				TweenInfo.new(flashStep, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundTransparency = 1 }
			):Play()
			task.wait(flashStep * 2)
		end

		if destroyed or not shutterTop.Parent or not shutterBottom.Parent then
			return
		end

		shutterTop.Position = UDim2.fromScale(0, -0.52)
		shutterBottom.Position = UDim2.fromScale(0, 1.0)

		local tweenInfo = TweenInfo.new(shutterDuration, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
		TweenService:Create(shutterTop, tweenInfo, { Position = UDim2.fromScale(0, 0) }):Play()
		TweenService:Create(shutterBottom, tweenInfo, { Position = UDim2.fromScale(0, 0.48) }):Play()
		task.wait(shutterDuration)
	end

	function handle:PlayTransitionOut(duration: number?)
		if destroyed then
			return
		end
		local openDuration = math.max(0.1, duration or 0.35)
		if not shutterTop.Parent or not shutterBottom.Parent then
			return
		end

		local tweenInfo = TweenInfo.new(openDuration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		TweenService:Create(shutterTop, tweenInfo, { Position = UDim2.fromScale(0, -0.52) }):Play()
		TweenService:Create(shutterBottom, tweenInfo, { Position = UDim2.fromScale(0, 1.0) }):Play()
		task.wait(openDuration)
	end

	function handle:ShowSkipButton(onSkip: () -> ())
		if destroyed then
			return
		end
		handle:HideSkipButton()

		local btn = Instance.new("TextButton")
		btn.Name = "SkipButton"
		btn.Size = UDim2.fromOffset(120, 42)
		btn.Position = UDim2.new(1, -140, 0, 24)
		btn.BackgroundColor3 = Color3.fromRGB(36, 42, 64)
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.FredokaOne
		btn.TextSize = 20
		btn.Text = "SKIP >>"
		btn.ZIndex = 25
		btn.Parent = gui
		UIStyle.Corner(btn, 10)
		UIStyle.Stroke(btn, 2.5, COLOR_BORDER_WHITE)
		btn.Activated:Connect(onSkip)
		skipBtn = btn
	end

	function handle:HideSkipButton()
		if skipBtn then
			skipBtn:Destroy()
			skipBtn = nil
		end
	end

	function handle:ShowIntroBanner(guardianName: string, onSkip: () -> (), powerText: string?)
		if destroyed then
			return
		end
		handle:HideIntroBanner()
		if battleHudRoot then
			battleHudRoot.Visible = false
		end

		local banner = Instance.new("TextLabel")
		banner.Name = "IntroBanner"
		banner.Size = UDim2.new(0.7, 0, 0, 64)
		banner.Position = UDim2.new(0.15, 0, 0.12, 0)
		banner.BackgroundColor3 = COLOR_NAVY_BG
		banner.BackgroundTransparency = 0.12
		banner.TextColor3 = COLOR_GOLD
		banner.Font = Enum.Font.FredokaOne
		banner.TextScaled = true
		banner.Text = string.format("%s BLOCKS THE PATH!", string.upper(guardianName))
		banner.ZIndex = 18
		banner.Parent = gui
		UIStyle.Corner(banner, 14)
		UIStyle.Stroke(banner, 3, COLOR_BORDER_WHITE)
		introBanner = banner

		local subBadge = Instance.new("TextLabel")
		subBadge.Name = "IntroSubBadge"
		subBadge.Size = UDim2.new(0.38, 0, 0, 34)
		subBadge.Position = UDim2.new(0.31, 0, 0.12, 74)
		subBadge.BackgroundColor3 = Color3.fromRGB(30, 36, 56)
		subBadge.BackgroundTransparency = 0.12
		subBadge.TextColor3 = Color3.fromRGB(255, 240, 180)
		subBadge.Font = Enum.Font.FredokaOne
		subBadge.TextScaled = true
		subBadge.Text = if powerText and #powerText > 0 then string.format("PWR %s", powerText) else "GUARDIAN CLASH!"
		subBadge.ZIndex = 18
		subBadge.Parent = gui
		UIStyle.Corner(subBadge, 10)
		UIStyle.Stroke(subBadge, 2, COLOR_GOLD)
		introSubBadge = subBadge

		handle:ShowSkipButton(onSkip)
	end

	function handle:HideIntroBanner()
		if introBanner then
			introBanner:Destroy()
			introBanner = nil
		end
		if introSubBadge then
			introSubBadge:Destroy()
			introSubBadge = nil
		end
		handle:HideSkipButton()
	end

	function handle:ShowBattleHud(
		bossName: string,
		bossPowerText: string,
		playerPowerText: string,
		buddyCount: number,
		onTap: () -> ()
	)
		if destroyed then
			return
		end
		handle:HideIntroBanner()
		clearEndCards()
		disconnectInput()

		if battleHudRoot then
			battleHudRoot:Destroy()
			battleHudRoot = nil
		end

		local root = Instance.new("Frame")
		root.Name = "BattleHudRoot"
		root.Size = UDim2.fromScale(1, 1)
		root.BackgroundTransparency = 1
		root.ZIndex = 10
		root.Parent = gui
		battleHudRoot = root

		-- 1. Boss Nameplate & HP Card (top-left)
		local bossCard = Instance.new("Frame")
		bossCard.Name = "BossCard"
		bossCard.Size = UDim2.fromOffset(310, 82)
		bossCard.Position = UDim2.new(-0.35, 0, 0.06, 0)
		bossCard.BackgroundColor3 = COLOR_NAVY_BG
		bossCard.BackgroundTransparency = 0.06
		bossCard.BorderSizePixel = 0
		bossCard.ZIndex = 11
		bossCard.Parent = root
		UIStyle.Corner(bossCard, 14)
		UIStyle.Stroke(bossCard, 3, COLOR_BORDER_WHITE)

		local bossNameLbl = Instance.new("TextLabel")
		bossNameLbl.Name = "BossName"
		bossNameLbl.Size = UDim2.new(0.62, 0, 0, 28)
		bossNameLbl.Position = UDim2.fromOffset(14, 10)
		bossNameLbl.BackgroundTransparency = 1
		bossNameLbl.Font = Enum.Font.FredokaOne
		bossNameLbl.TextSize = 21
		bossNameLbl.TextColor3 = Color3.new(1, 1, 1)
		bossNameLbl.TextXAlignment = Enum.TextXAlignment.Left
		bossNameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		bossNameLbl.Text = string.upper(bossName)
		bossNameLbl.ZIndex = 12
		bossNameLbl.Parent = bossCard

		local bossPwrPill = Instance.new("TextLabel")
		bossPwrPill.Name = "BossPowerPill"
		bossPwrPill.Size = UDim2.fromOffset(96, 24)
		bossPwrPill.Position = UDim2.new(1, -12, 0, 12)
		bossPwrPill.AnchorPoint = Vector2.new(1, 0)
		bossPwrPill.BackgroundColor3 = COLOR_GOLD
		bossPwrPill.TextColor3 = Color3.fromRGB(28, 22, 12)
		bossPwrPill.Font = Enum.Font.FredokaOne
		bossPwrPill.TextSize = 14
		bossPwrPill.Text = string.format("PWR %s", bossPowerText)
		bossPwrPill.ZIndex = 12
		bossPwrPill.Parent = bossCard
		UIStyle.Corner(bossPwrPill, 8)
		UIStyle.Stroke(bossPwrPill, 2, Color3.fromRGB(45, 32, 10))

		bossHpFill = createHpBar(bossCard, UDim2.fromOffset(14, 46), UDim2.new(1, -28, 0, 24), 12)

		TweenService:Create(
			bossCard,
			TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Position = UDim2.new(0.04, 0, 0.06, 0) }
		):Play()

		-- 2. Player Nameplate & HP Card (lower-right above dialogue box)
		local playerCard = Instance.new("Frame")
		playerCard.Name = "PlayerCard"
		playerCard.Size = UDim2.fromOffset(290, 82)
		playerCard.AnchorPoint = Vector2.new(1, 1)
		playerCard.Position = UDim2.new(1.35, 0, 0.72, 0)
		playerCard.BackgroundColor3 = COLOR_NAVY_BG
		playerCard.BackgroundTransparency = 0.06
		playerCard.BorderSizePixel = 0
		playerCard.ZIndex = 11
		playerCard.Parent = root
		UIStyle.Corner(playerCard, 14)
		UIStyle.Stroke(playerCard, 3, COLOR_BORDER_WHITE)

		local youNameLbl = Instance.new("TextLabel")
		youNameLbl.Name = "PlayerName"
		youNameLbl.Size = UDim2.new(0.32, 0, 0, 26)
		youNameLbl.Position = UDim2.fromOffset(14, 8)
		youNameLbl.BackgroundTransparency = 1
		youNameLbl.Font = Enum.Font.FredokaOne
		youNameLbl.TextSize = 21
		youNameLbl.TextColor3 = Color3.new(1, 1, 1)
		youNameLbl.TextXAlignment = Enum.TextXAlignment.Left
		youNameLbl.Text = "YOU"
		youNameLbl.ZIndex = 12
		youNameLbl.Parent = playerCard

		local playerPwrPill = Instance.new("TextLabel")
		playerPwrPill.Name = "PlayerPowerPill"
		playerPwrPill.Size = UDim2.fromOffset(96, 24)
		playerPwrPill.Position = UDim2.new(1, -12, 0, 9)
		playerPwrPill.AnchorPoint = Vector2.new(1, 0)
		playerPwrPill.BackgroundColor3 = COLOR_PLAYER_PWR
		playerPwrPill.TextColor3 = Color3.fromRGB(16, 36, 18)
		playerPwrPill.Font = Enum.Font.FredokaOne
		playerPwrPill.TextSize = 14
		playerPwrPill.Text = string.format("PWR %s", playerPowerText)
		playerPwrPill.ZIndex = 12
		playerPwrPill.Parent = playerCard
		UIStyle.Corner(playerPwrPill, 8)
		UIStyle.Stroke(playerPwrPill, 2, Color3.fromRGB(18, 48, 22))

		playerHpFill = createHpBar(playerCard, UDim2.fromOffset(14, 38), UDim2.new(1, -28, 0, 22), 12)

		if buddyCount > 0 then
			local buddyLbl = Instance.new("TextLabel")
			buddyLbl.Name = "BuddyPips"
			buddyLbl.Size = UDim2.new(1, -28, 0, 18)
			buddyLbl.Position = UDim2.fromOffset(14, 60)
			buddyLbl.BackgroundTransparency = 1
			buddyLbl.Font = Enum.Font.FredokaOne
			buddyLbl.TextSize = 14
			buddyLbl.TextColor3 = COLOR_GOLD
			buddyLbl.TextXAlignment = Enum.TextXAlignment.Right
			buddyLbl.Text = string.format("★ %d %s", buddyCount, if buddyCount == 1 then "BUDDY" else "BUDDIES")
			buddyLbl.ZIndex = 12
			buddyLbl.Parent = playerCard
		end

		TweenService:Create(
			playerCard,
			TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Position = UDim2.new(0.96, 0, 0.72, 0) }
		):Play()

		-- 3. Bottom Pokémon Dialogue & ATTACK! Action Box
		local bottomBox = Instance.new("Frame")
		bottomBox.Name = "DialogueActionBox"
		bottomBox.Size = UDim2.new(0.92, 0, 0, 108)
		bottomBox.AnchorPoint = Vector2.new(0, 1)
		bottomBox.Position = UDim2.new(0.04, 0, 1.2, 0)
		bottomBox.BackgroundColor3 = COLOR_NAVY_BG
		bottomBox.BackgroundTransparency = 0.05
		bottomBox.BorderSizePixel = 0
		bottomBox.ZIndex = 11
		bottomBox.Parent = root
		UIStyle.Corner(bottomBox, 16)
		UIStyle.Stroke(bottomBox, 3.5, COLOR_BORDER_WHITE)

		local dLbl = Instance.new("TextLabel")
		dLbl.Name = "DialogueText"
		dLbl.Size = UDim2.new(0.7, -20, 1, -20)
		dLbl.Position = UDim2.fromOffset(18, 10)
		dLbl.BackgroundTransparency = 1
		dLbl.Font = Enum.Font.FredokaOne
		dLbl.TextSize = 23
		dLbl.TextColor3 = Color3.new(1, 1, 1)
		dLbl.TextXAlignment = Enum.TextXAlignment.Left
		dLbl.TextYAlignment = Enum.TextYAlignment.Center
		dLbl.TextWrapped = true
		dLbl.Text = string.format("Wild %s wants to clash! Tap ATTACK!", bossName)
		dLbl.ZIndex = 12
		dLbl.Parent = bottomBox
		dialogueLbl = dLbl

		local atkBtn = Instance.new("TextButton")
		atkBtn.Name = "AttackButton"
		atkBtn.Size = UDim2.new(0.28, -14, 1, -18)
		atkBtn.Position = UDim2.new(1, -10, 0.5, 0)
		atkBtn.AnchorPoint = Vector2.new(1, 0.5)
		atkBtn.BackgroundColor3 = Color3.new(1, 1, 1)
		atkBtn.AutoButtonColor = false
		atkBtn.Text = ""
		atkBtn.ZIndex = 12
		atkBtn.Parent = bottomBox
		UIStyle.Corner(atkBtn, 14)
		UIStyle.Stroke(atkBtn, 3, Color3.fromRGB(48, 30, 8))
		UIStyle.Gradient(atkBtn, COLOR_GOLD, COLOR_GOLD_DARK, 90)
		attackBtn = atkBtn

		local sc = Instance.new("UIScale")
		sc.Scale = 1
		sc.Parent = atkBtn
		attackScale = sc

		local atkTitle = Instance.new("TextLabel")
		atkTitle.Name = "AttackTitle"
		atkTitle.Size = UDim2.new(1, -12, 0.56, 0)
		atkTitle.Position = UDim2.new(0, 6, 0.08, 0)
		atkTitle.BackgroundTransparency = 1
		atkTitle.Font = Enum.Font.FredokaOne
		atkTitle.TextScaled = true
		atkTitle.TextColor3 = Color3.fromRGB(36, 22, 6)
		atkTitle.Text = "ATTACK!"
		atkTitle.ZIndex = 13
		atkTitle.Parent = atkBtn

		local cSub = Instance.new("TextLabel")
		cSub.Name = "ComboSubtitle"
		cSub.Size = UDim2.new(1, -12, 0.32, 0)
		cSub.Position = UDim2.new(0, 6, 0.62, 0)
		cSub.BackgroundTransparency = 1
		cSub.Font = Enum.Font.FredokaOne
		cSub.TextSize = 16
		cSub.TextColor3 = Color3.fromRGB(70, 36, 8)
		cSub.Text = "TAP / SPACE"
		cSub.ZIndex = 13
		cSub.Parent = atkBtn
		comboSubLbl = cSub

		atkBtn.Activated:Connect(onTap)

		TweenService:Create(
			bottomBox,
			TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Position = UDim2.new(0.04, 0, 0.96, 0) }
		):Play()

		inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed or destroyed then
				return
			end
			if
				input.KeyCode == Enum.KeyCode.Space
				or input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				onTap()
			end
		end)
	end

	function handle:SetBossHp(fraction: number)
		if destroyed or not bossHpFill or not bossHpFill.Parent then
			return
		end
		local f = math.clamp(fraction, 0, 1)
		TweenService:Create(
			bossHpFill,
			TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = UDim2.new(f, 0, 1, 0),
				BackgroundColor3 = hpColorForFraction(f),
			}
		):Play()
	end

	function handle:SetPlayerHp(fraction: number)
		if destroyed or not playerHpFill or not playerHpFill.Parent then
			return
		end
		local f = math.clamp(fraction, 0, 1)
		TweenService:Create(
			playerHpFill,
			TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = UDim2.new(f, 0, 1, 0),
				BackgroundColor3 = hpColorForFraction(f),
			}
		):Play()
	end

	function handle:SetDialogue(text: string)
		if destroyed or not dialogueLbl or not dialogueLbl.Parent then
			return
		end
		dialogueLbl.Text = text
	end

	function handle:SetCombo(count: number)
		if destroyed or not comboSubLbl or not comboSubLbl.Parent then
			return
		end
		if count >= 2 then
			comboSubLbl.Text = string.format("x%d COMBO!", count)
			comboSubLbl.TextColor3 = Color3.fromRGB(145, 22, 18)
			comboSubLbl.TextSize = 20
			TweenService:Create(
				comboSubLbl,
				TweenInfo.new(0.1, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ TextSize = 17 }
			):Play()
		else
			comboSubLbl.Text = "TAP / SPACE"
			comboSubLbl.TextColor3 = Color3.fromRGB(70, 36, 8)
			comboSubLbl.TextSize = 16
		end
	end

	function handle:PulseTap()
		if destroyed or not attackBtn or not attackBtn.Parent or not attackScale then
			return
		end
		attackScale.Scale = 1.07
		TweenService:Create(
			attackScale,
			TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		):Play()
	end

	function handle:FlashCombo()
		if destroyed or not flashFrame.Parent then
			return
		end
		flashFrame.BackgroundTransparency = 0.55
		TweenService:Create(
			flashFrame,
			TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		):Play()
	end

	function handle:SpawnHitPopup(text: string, color: Color3?)
		if destroyed or not gui.Parent then
			return
		end
		local jitterX = (math.random() - 0.5) * 0.1
		local jitterY = (math.random() - 0.5) * 0.06
		local startX = 0.72 + jitterX
		local startY = 0.28 + jitterY

		local popup = Instance.new("TextLabel")
		popup.Name = "HitPopup"
		popup.Size = UDim2.fromOffset(220, 44)
		popup.AnchorPoint = Vector2.new(0.5, 0.5)
		popup.Position = UDim2.fromScale(startX, startY)
		popup.BackgroundTransparency = 1
		popup.Font = Enum.Font.FredokaOne
		popup.TextSize = 30
		popup.TextColor3 = color or COLOR_GOLD
		popup.Text = text
		popup.ZIndex = 16
		popup.Parent = gui

		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 3
		stroke.Color = UIStyle.Colors.StrokeDark
		stroke.Parent = popup

		local tweenInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(popup, tweenInfo, {
			Position = UDim2.fromScale(startX, startY - 0.09),
			TextTransparency = 1,
		}):Play()
		TweenService:Create(stroke, tweenInfo, {
			Transparency = 1,
		}):Play()

		task.delay(0.46, function()
			if popup.Parent then
				popup:Destroy()
			end
		end)
	end

	function handle:SetDangerVignette(alpha: number)
		if destroyed or not vignette.Parent then
			return
		end
		vignette.BackgroundTransparency = 1 - math.clamp(alpha, 0, 0.35)
	end

	function handle:ShowCaptureReward(guardianName: string, buffText: string, autoEquipped: boolean)
		if destroyed then
			return
		end
		handle:HideIntroBanner()
		hideBattleHud()
		clearEndCards()
		vignette.BackgroundTransparency = 1

		local card = Instance.new("Frame")
		card.Name = "CaptureRewardCard"
		card.Size = UDim2.fromOffset(500, 154)
		card.AnchorPoint = Vector2.new(0.5, 0)
		card.Position = UDim2.new(0.5, 0, 0.08, 0)
		card.BackgroundColor3 = COLOR_NAVY_BG
		card.BackgroundTransparency = 0.04
		card.BorderSizePixel = 0
		card.ZIndex = 20
		card.Parent = gui
		UIStyle.Corner(card, 18)
		UIStyle.Stroke(card, 4, COLOR_GOLD)
		captureCard = card

		local popScale = Instance.new("UIScale")
		popScale.Scale = 0.78
		popScale.Parent = card
		TweenService:Create(
			popScale,
			TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		):Play()

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "GotchaTitle"
		titleLbl.Size = UDim2.new(1, -28, 0, 44)
		titleLbl.Position = UDim2.fromOffset(14, 14)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.FredokaOne
		titleLbl.TextScaled = true
		titleLbl.TextColor3 = COLOR_GOLD
		titleLbl.Text = string.format("GOTCHA! %s JOINED YOUR TEAM!", string.upper(guardianName))
		titleLbl.ZIndex = 21
		titleLbl.Parent = card
		local titleStroke = Instance.new("UIStroke")
		titleStroke.Thickness = 2.5
		titleStroke.Color = UIStyle.Colors.StrokeDark
		titleStroke.Parent = titleLbl

		local statsLbl = Instance.new("TextLabel")
		statsLbl.Name = "BuffStats"
		statsLbl.Size = UDim2.new(1, -32, 0, 32)
		statsLbl.Position = UDim2.fromOffset(16, 62)
		statsLbl.BackgroundTransparency = 1
		statsLbl.Font = Enum.Font.FredokaOne
		statsLbl.TextScaled = true
		statsLbl.TextColor3 = Color3.fromRGB(220, 240, 255)
		statsLbl.Text = buffText
		statsLbl.ZIndex = 21
		statsLbl.Parent = card

		local badge = Instance.new("TextLabel")
		badge.Name = "EquipBadge"
		badge.Size = UDim2.fromOffset(250, 34)
		badge.AnchorPoint = Vector2.new(0.5, 1)
		badge.Position = UDim2.new(0.5, 0, 1, -14)
		badge.BackgroundColor3 = Color3.new(1, 1, 1)
		badge.Font = Enum.Font.FredokaOne
		badge.TextSize = 18
		badge.TextColor3 = if autoEquipped then Color3.fromRGB(16, 40, 14) else Color3.fromRGB(40, 26, 8)
		badge.Text = if autoEquipped then "AUTO-EQUIPPED!" else "EQUIP IN GUARDIANS MENU"
		badge.ZIndex = 21
		badge.Parent = card
		UIStyle.Corner(badge, 10)
		UIStyle.Stroke(badge, 2.5, UIStyle.Colors.StrokeDark)
		if autoEquipped then
			UIStyle.Gradient(badge, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB, 90)
		else
			UIStyle.Gradient(badge, COLOR_GOLD, COLOR_GOLD_DARK, 90)
		end
	end

	function handle:ShowOutcomeBanner(text: string, color: Color3, subText: string?)
		if destroyed then
			return
		end
		handle:HideIntroBanner()
		hideBattleHud()
		clearEndCards()
		vignette.BackgroundTransparency = 1

		local container = Instance.new("Frame")
		container.Name = "OutcomeContainer"
		container.Size = UDim2.fromScale(1, 1)
		container.BackgroundTransparency = 1
		container.ZIndex = 18
		container.Parent = gui
		outcomeContainer = container

		local banner = Instance.new("TextLabel")
		banner.Name = "OutcomeBanner"
		banner.Size = UDim2.new(0.75, 0, 0, 72)
		banner.Position = UDim2.new(0.125, 0, 0.16, 0)
		banner.BackgroundColor3 = COLOR_NAVY_BG
		banner.BackgroundTransparency = 0.12
		banner.TextColor3 = color
		banner.Font = Enum.Font.FredokaOne
		banner.TextScaled = true
		banner.Text = text
		banner.ZIndex = 19
		banner.Parent = container
		UIStyle.Corner(banner, 16)
		UIStyle.Stroke(banner, 3, color)

		if subText and #subText > 0 then
			local sub = Instance.new("TextLabel")
			sub.Name = "OutcomeSubText"
			sub.Size = UDim2.new(0.55, 0, 0, 40)
			sub.Position = UDim2.new(0.225, 0, 0.27, 0)
			sub.BackgroundColor3 = Color3.fromRGB(25, 32, 46)
			sub.BackgroundTransparency = 0.14
			sub.TextColor3 = Color3.fromRGB(255, 235, 130)
			sub.Font = Enum.Font.FredokaOne
			sub.TextScaled = true
			sub.Text = subText
			sub.ZIndex = 19
			sub.Parent = container
			UIStyle.Corner(sub, 12)
			UIStyle.Stroke(sub, 2, COLOR_BORDER_WHITE)
		end
	end

	function handle:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		disconnectInput()
		if gui.Parent then
			gui:Destroy()
		end
	end

	return handle
end

return GuardianClashUI
