--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local IconImages = require(Config:WaitForChild("IconImages"))
local RewardsConfig = require(Config:WaitForChild("RewardsConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local RewardsClaimGift = Remotes:WaitForChild("Rewards_ClaimGift") :: RemoteFunction
local RewardsClaimDaily = Remotes:WaitForChild("Rewards_ClaimDaily") :: RemoteFunction

local RewardsController = {}

local function formatMMSS(sec: number): string
	local s = math.max(0, math.floor(sec))
	local mins = math.floor(s / 60)
	local rem = s % 60
	return string.format("%02d:%02d", mins, rem)
end

local function formatDailyCooldown(sec: number): string
	local s = math.max(0, math.floor(sec))
	local hours = math.floor(s / 3600)
	local mins = math.floor((s % 3600) / 60)
	if hours == 0 and mins == 0 then
		return string.format("NEXT IN %ds", s)
	end
	return string.format("NEXT IN %dh %dm", hours, mins)
end

local function addSunburstRays(parent: Instance, rayColor: Color3, baseZ: number)
	local clip = Instance.new("Frame")
	clip.Name = "Sunburst"
	clip.Size = UDim2.fromScale(1, 1)
	clip.BackgroundTransparency = 1
	clip.ClipsDescendants = true
	clip.ZIndex = baseZ
	clip.Parent = parent
	UIStyle.Corner(clip, 12)

	for i = 0, 5 do
		local ray = Instance.new("Frame")
		ray.Size = UDim2.fromScale(0.18, 1.8)
		ray.Position = UDim2.fromScale(0.5, 0.44)
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Rotation = i * 30
		ray.BackgroundColor3 = rayColor
		ray.BackgroundTransparency = 0.86
		ray.BorderSizePixel = 0
		ray.ZIndex = baseZ
		ray.Parent = clip
	end
end

local function makePotionIcon(
	parent: Instance,
	liquidTop: Color3,
	liquidBot: Color3,
	tagText: string,
	baseZ: number
)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.fromScale(0.52, 0.46)
	holder.Position = UDim2.fromScale(0.5, 0.37)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.BackgroundTransparency = 1
	holder.ZIndex = baseZ
	holder.Parent = parent

	-- Cork
	local cork = Instance.new("Frame")
	cork.Size = UDim2.fromScale(0.26, 0.16)
	cork.Position = UDim2.fromScale(0.5, 0.08)
	cork.AnchorPoint = Vector2.new(0.5, 0.5)
	cork.BackgroundColor3 = Color3.fromRGB(196, 140, 82)
	cork.ZIndex = baseZ + 1
	cork.Parent = holder
	UIStyle.Corner(cork, 4)
	UIStyle.Stroke(cork, 2)

	-- Bottle neck
	local neck = Instance.new("Frame")
	neck.Size = UDim2.fromScale(0.32, 0.18)
	neck.Position = UDim2.fromScale(0.5, 0.23)
	neck.AnchorPoint = Vector2.new(0.5, 0.5)
	neck.BackgroundColor3 = Color3.fromRGB(220, 238, 255)
	neck.ZIndex = baseZ + 1
	neck.Parent = holder
	UIStyle.Corner(neck, 4)
	UIStyle.Stroke(neck, 2)

	-- Bottle body
	local body = Instance.new("Frame")
	body.Size = UDim2.fromScale(0.66, 0.68)
	body.Position = UDim2.fromScale(0.5, 0.64)
	body.AnchorPoint = Vector2.new(0.5, 0.5)
	body.BackgroundColor3 = Color3.new(1, 1, 1)
	body.ZIndex = baseZ + 2
	body.Parent = holder
	UIStyle.Corner(body, 0, 0.5)
	UIStyle.Stroke(body, 2.5)
	UIStyle.Gradient(body, liquidTop, liquidBot, 90)

	-- Gloss highlight dot
	local gloss = Instance.new("Frame")
	gloss.Size = UDim2.fromScale(0.22, 0.22)
	gloss.Position = UDim2.fromScale(0.28, 0.3)
	gloss.AnchorPoint = Vector2.new(0.5, 0.5)
	gloss.BackgroundColor3 = Color3.new(1, 1, 1)
	gloss.BackgroundTransparency = 0.35
	gloss.BorderSizePixel = 0
	gloss.ZIndex = baseZ + 3
	gloss.Parent = body
	UIStyle.Corner(gloss, 0, 0.5)

	if tagText ~= "" then
		UIStyle.Text({
			Parent = body,
			Text = tagText,
			Size = UDim2.fromScale(0.84, 0.56),
			Position = UDim2.fromScale(0.5, 0.52),
			AnchorPoint = Vector2.new(0.5, 0.5),
			StrokeThickness = 2,
			ZIndex = baseZ + 4,
		})
	end
end

local function makeDieIcon(parent: Instance, tagText: string, isHighTier: boolean, baseZ: number)
	local die = Instance.new("Frame")
	die.Size = UDim2.fromOffset(48, 48)
	die.Position = UDim2.fromScale(0.5, 0.38)
	die.AnchorPoint = Vector2.new(0.5, 0.5)
	die.Rotation = -10
	die.BackgroundColor3 = Color3.new(1, 1, 1)
	die.ZIndex = baseZ + 1
	die.Parent = parent
	UIStyle.Corner(die, 10)
	UIStyle.Stroke(die, 2.5)
	if isHighTier then
		UIStyle.Gradient(die, Color3.fromRGB(255, 225, 95), Color3.fromRGB(240, 120, 30), 135)
	else
		UIStyle.Gradient(die, Color3.fromRGB(210, 120, 255), Color3.fromRGB(130, 55, 225), 135)
	end

	-- Corner pips
	local pipPositions = {
		UDim2.fromScale(0.24, 0.24),
		UDim2.fromScale(0.76, 0.24),
		UDim2.fromScale(0.24, 0.76),
		UDim2.fromScale(0.76, 0.76),
	}
	for _, pos in ipairs(pipPositions) do
		local pip = Instance.new("Frame")
		pip.Size = UDim2.fromOffset(6, 6)
		pip.Position = pos
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.BackgroundColor3 = Color3.new(1, 1, 1)
		pip.BorderSizePixel = 0
		pip.ZIndex = baseZ + 2
		pip.Parent = die
		UIStyle.Corner(pip, 0, 0.5)
	end

	UIStyle.Text({
		Parent = die,
		Text = tagText,
		Size = UDim2.fromScale(0.82, 0.46),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Color = Color3.fromRGB(255, 245, 160),
		StrokeThickness = 2.2,
		ZIndex = baseZ + 3,
	})
end

local function buildRewardIcon(parent: Instance, iconType: string, labelHint: string, baseZ: number)
	if iconType == "Cash" then
		local img = Instance.new("ImageLabel")
		img.Size = UDim2.fromScale(0.56, 0.44)
		img.Position = UDim2.fromScale(0.5, 0.37)
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.BackgroundTransparency = 1
		img.Image = IconImages.Cash
		img.ScaleType = Enum.ScaleType.Fit
		img.ZIndex = baseZ + 1
		img.Parent = parent
	elseif iconType == "Luck" then
		local multTag = if string.find(labelHint, "5x", 1, true) then "5x" else "2x"
		makePotionIcon(parent, Color3.fromRGB(130, 250, 120), Color3.fromRGB(35, 185, 75), multTag, baseZ)
	elseif iconType == "Money" then
		makePotionIcon(parent, Color3.fromRGB(255, 232, 95), Color3.fromRGB(70, 200, 75), "$", baseZ)
	elseif iconType == "Xp" then
		makePotionIcon(parent, Color3.fromRGB(115, 225, 255), Color3.fromRGB(40, 125, 240), "XP", baseZ)
	elseif iconType == "LuckyThrow" then
		local is50 = string.find(labelHint, "50x", 1, true) ~= nil
		makeDieIcon(parent, if is50 then "50x" else "10x", is50, baseZ)
	elseif iconType == "Mega" then
		local img = Instance.new("ImageLabel")
		img.Size = UDim2.fromScale(0.58, 0.38)
		img.Position = UDim2.fromScale(0.5, 0.35)
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.BackgroundTransparency = 1
		img.Image = IconImages.Cash
		img.ScaleType = Enum.ScaleType.Fit
		img.ZIndex = baseZ + 1
		img.Parent = parent

		local starBadge = Instance.new("Frame")
		starBadge.Size = UDim2.fromOffset(30, 22)
		starBadge.Position = UDim2.fromScale(0.76, 0.46)
		starBadge.AnchorPoint = Vector2.new(0.5, 0.5)
		starBadge.Rotation = 12
		starBadge.BackgroundColor3 = Color3.new(1, 1, 1)
		starBadge.ZIndex = baseZ + 2
		starBadge.Parent = parent
		UIStyle.Corner(starBadge, 6)
		UIStyle.Stroke(starBadge, 2)
		UIStyle.Gradient(starBadge, UIStyle.Colors.YellowA, UIStyle.Colors.YellowB, 90)
		UIStyle.Text({
			Parent = starBadge,
			Text = "MEGA",
			Size = UDim2.fromScale(0.9, 0.85),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			StrokeThickness = 1.6,
			ZIndex = baseZ + 3,
		})
	end
end

local function formatGiftLabel(cfg: any, slotState: any?): string
	if cfg.Cash and slotState and typeof(slotState.cashAmount) == "number" and slotState.cashAmount > 0 then
		return "$" .. NumberFormat.Format(slotState.cashAmount)
	end
	return cfg.Label
end

local function formatDailyLabel(cfg: any, cashAmount: number?): string
	if cfg.Cash and typeof(cashAmount) == "number" and cashAmount > 0 then
		local formatted = "$" .. NumberFormat.Format(cashAmount)
		local replaced = string.gsub(cfg.Label, "^%$[^\n]+", formatted, 1)
		return replaced
	end
	return cfg.Label
end

function RewardsController.Init(rootGui: ScreenGui, optionalTopbarGui: ScreenGui?, openSettingsFn: (() -> ())?)
	local claimTopbar = optionalTopbarGui
	if not claimTopbar then
		claimTopbar = Instance.new("ScreenGui")
		claimTopbar.Name = "RollAnEggClaimTopbar"
		claimTopbar.IgnoreGuiInset = true
		claimTopbar.ResetOnSpawn = false
		claimTopbar.DisplayOrder = rootGui.DisplayOrder
		claimTopbar.Parent = rootGui.Parent or Players.LocalPlayer:WaitForChild("PlayerGui")
	end

	-- HUD root respecting ClientState.OnHudVisibilityChanged (mounted in topbar ScreenGui)
	local rewardsHudRoot = Instance.new("Frame")
	rewardsHudRoot.Name = "RewardsHUDRoot"
	rewardsHudRoot.Size = UDim2.fromScale(1, 1)
	rewardsHudRoot.BackgroundTransparency = 1
	rewardsHudRoot.Visible = ClientState.HudVisible
	rewardsHudRoot.Parent = claimTopbar

	ClientState.OnHudVisibilityChanged(function(visible: boolean)
		rewardsHudRoot.Visible = visible
	end)

	-- =========================================================================
	-- 1. TOPBAR CLAIM! PILL BUTTON + SETTINGS GEAR + ACTIVE BOOST STRIP
	-- =========================================================================
	local claimBtn = Instance.new("TextButton")
	claimBtn.Name = "ClaimHudButton"
	claimBtn.Text = ""
	claimBtn.AutoButtonColor = false
	claimBtn.Size = UDim2.fromOffset(122, 44)
	claimBtn.Position = UDim2.fromOffset(172, 12)
	claimBtn.BackgroundColor3 = Color3.fromRGB(18, 19, 22)
	claimBtn.BackgroundTransparency = 0.14
	claimBtn.BorderSizePixel = 0
	claimBtn.ZIndex = 12
	claimBtn.Parent = rewardsHudRoot
	UIStyle.Corner(claimBtn, 0, 0.5)
	UIStyle.Stroke(claimBtn, 1.5, Color3.fromRGB(255, 255, 255), 0.88)
	UIStyle.AddBounce(claimBtn, 1.06, 0.94)

	local giftIcon = Instance.new("ImageLabel")
	giftIcon.Name = "GiftIcon"
	giftIcon.Size = UDim2.fromOffset(26, 26)
	giftIcon.Position = UDim2.fromOffset(12, 9)
	giftIcon.BackgroundTransparency = 1
	giftIcon.Image = IconImages.Gift
	giftIcon.ScaleType = Enum.ScaleType.Fit
	giftIcon.ZIndex = 13
	giftIcon.Parent = claimBtn

	UIStyle.Text({
		Parent = claimBtn,
		Text = "CLAIM!",
		Size = UDim2.new(1, -56, 0.72, 0),
		Position = UDim2.fromOffset(44, 6),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.2,
		ZIndex = 13,
	})

	local claimBadge = Instance.new("Frame")
	claimBadge.Name = "ClaimBadge"
	claimBadge.Size = UDim2.fromOffset(24, 24)
	claimBadge.Position = UDim2.new(1, 6, 0, -4)
	claimBadge.AnchorPoint = Vector2.new(1, 0)
	claimBadge.BackgroundColor3 = Color3.fromRGB(242, 248, 242)
	claimBadge.Visible = false
	claimBadge.ZIndex = 15
	claimBadge.Parent = claimBtn
	UIStyle.Corner(claimBadge, 0, 0.5)
	UIStyle.Stroke(claimBadge, 2, UIStyle.Colors.StrokeDark)

	local claimBadgeLbl = UIStyle.Text({
		Parent = claimBadge,
		Text = "1",
		Size = UDim2.fromScale(0.84, 0.84),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Color = Color3.fromRGB(18, 22, 26),
		StrokeThickness = 0,
		ZIndex = 16,
	})

	local settingsBtn = Instance.new("TextButton")
	settingsBtn.Name = "SettingsHudButton"
	settingsBtn.Text = ""
	settingsBtn.AutoButtonColor = false
	settingsBtn.Size = UDim2.fromOffset(44, 44)
	settingsBtn.Position = UDim2.fromOffset(302, 12)
	settingsBtn.BackgroundColor3 = Color3.fromRGB(18, 19, 22)
	settingsBtn.BackgroundTransparency = 0.14
	settingsBtn.BorderSizePixel = 0
	settingsBtn.ZIndex = 12
	settingsBtn.Parent = rewardsHudRoot
	UIStyle.Corner(settingsBtn, 0, 0.5)
	UIStyle.Stroke(settingsBtn, 1.5, Color3.fromRGB(255, 255, 255), 0.88)
	UIStyle.AddBounce(settingsBtn, 1.08, 0.92)

	local settingsIcon = Instance.new("ImageLabel")
	settingsIcon.Name = "SettingsIcon"
	settingsIcon.Size = UDim2.fromOffset(26, 26)
	settingsIcon.Position = UDim2.fromScale(0.5, 0.5)
	settingsIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	settingsIcon.BackgroundTransparency = 1
	settingsIcon.Image = IconImages.Settings
	settingsIcon.ImageColor3 = Color3.new(1, 1, 1)
	settingsIcon.ScaleType = Enum.ScaleType.Fit
	settingsIcon.ZIndex = 13
	settingsIcon.Parent = settingsBtn

	settingsBtn.MouseButton1Click:Connect(function()
		if openSettingsFn then
			openSettingsFn()
		end
	end)

	local boostStrip = Instance.new("Frame")
	boostStrip.Name = "ActiveBoostStrip"
	boostStrip.Size = UDim2.fromOffset(720, 26)
	boostStrip.Position = UDim2.fromOffset(356, 22)
	boostStrip.BackgroundTransparency = 1
	boostStrip.Parent = rewardsHudRoot

	local boostLayout = Instance.new("UIListLayout")
	boostLayout.FillDirection = Enum.FillDirection.Horizontal
	boostLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	boostLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	boostLayout.SortOrder = Enum.SortOrder.LayoutOrder
	boostLayout.Padding = UDim.new(0, 6)
	boostLayout.Parent = boostStrip

	local function makeBoostPill(name: string, width: number, order: number, topCol: Color3, botCol: Color3): (Frame, TextLabel)
		local pill = Instance.new("Frame")
		pill.Name = name
		pill.LayoutOrder = order
		pill.Size = UDim2.fromOffset(width, 24)
		pill.BackgroundColor3 = Color3.new(1, 1, 1)
		pill.Visible = false
		pill.ZIndex = 11
		pill.Parent = boostStrip
		UIStyle.Corner(pill, 8)
		UIStyle.Stroke(pill, 2.2)
		UIStyle.Gradient(pill, topCol, botCol, 90)

		local lbl = UIStyle.Text({
			Parent = pill,
			Text = "",
			Size = UDim2.new(1, -10, 0.85, 0),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			StrokeThickness = 1.8,
			ZIndex = 12,
		})
		return pill, lbl
	end

	local luckPill, luckPillLbl = makeBoostPill("LuckBoostPill", 116, 1, Color3.fromRGB(115, 235, 110), Color3.fromRGB(45, 165, 65))
	local moneyPill, moneyPillLbl = makeBoostPill("MoneyBoostPill", 124, 2, UIStyle.Colors.YellowA, UIStyle.Colors.YellowB)
	local xpPill, xpPillLbl = makeBoostPill("XpBoostPill", 108, 3, UIStyle.Colors.BlueA, UIStyle.Colors.BlueB)
	local lt10Pill, lt10PillLbl = makeBoostPill("LuckyThrow10Pill", 146, 4, Color3.fromRGB(205, 115, 255), Color3.fromRGB(130, 55, 220))
	local lt50Pill, lt50PillLbl = makeBoostPill("LuckyThrow50Pill", 146, 5, Color3.fromRGB(255, 165, 65), Color3.fromRGB(220, 75, 45))

	-- =========================================================================
	-- 2. FREE GIFTS MODAL (580x410)
	-- =========================================================================
	local freeGiftsPanel, freeGiftsHeader = UIStyle.ModalPanel(
		rootGui,
		"FreeGiftsModal",
		580,
		410,
		"FREE GIFTS",
		{ UIStyle.Colors.GreenA, UIStyle.Colors.GreenB }
	)

	local dailyNavBtn = UIStyle.GlossButton({
		Parent = freeGiftsHeader,
		Text = "Daily Reward",
		Size = UDim2.fromOffset(146, 34),
		Position = UDim2.new(1, -52, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.YellowA,
		BottomColor = UIStyle.Colors.YellowB,
		Corner = 9,
		Stroke = 2.8,
		TextStroke = 2,
		ZIndex = 43,
		PadX = 10,
		PadY = 5,
	})
	dailyNavBtn.Name = "DailyRewardButton"

	local dailyNavBadge = Instance.new("Frame")
	dailyNavBadge.Name = "AlertBadge"
	dailyNavBadge.Size = UDim2.fromOffset(20, 20)
	-- Compensate for dailyNavBtn's UIPadding (10px X, 5px Y) so the badge sits cleanly on its top-right corner
	dailyNavBadge.Position = UDim2.new(1, 10, 0, -11)
	dailyNavBadge.AnchorPoint = Vector2.new(0.5, 0)
	dailyNavBadge.BackgroundColor3 = Color3.new(1, 1, 1)
	dailyNavBadge.Visible = false
	dailyNavBadge.ZIndex = 45
	dailyNavBadge.Parent = dailyNavBtn
	UIStyle.Corner(dailyNavBadge, 0, 0.5)
	UIStyle.Stroke(dailyNavBadge, 2)
	UIStyle.Gradient(dailyNavBadge, UIStyle.Colors.RedA, UIStyle.Colors.RedB, 90)
	UIStyle.Text({
		Parent = dailyNavBadge,
		Text = "!",
		Size = UDim2.fromScale(0.8, 0.9),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 1.8,
		ZIndex = 46,
	})

	UIStyle.Text({
		Parent = freeGiftsPanel,
		Text = "Play to unlock free gifts!",
		Size = UDim2.new(1, -24, 0, 24),
		Position = UDim2.fromOffset(12, 62),
		Color = Color3.fromRGB(220, 245, 220),
		StrokeThickness = 2.2,
		ZIndex = 41,
	})

	local giftGridContainer = Instance.new("Frame")
	giftGridContainer.Name = "GiftGrid"
	giftGridContainer.Size = UDim2.new(1, -24, 1, -98)
	giftGridContainer.Position = UDim2.fromOffset(12, 90)
	giftGridContainer.BackgroundTransparency = 1
	giftGridContainer.ZIndex = 41
	giftGridContainer.Parent = freeGiftsPanel

	local giftGridLayout = Instance.new("UIGridLayout")
	giftGridLayout.CellSize = UDim2.fromOffset(132, 144)
	giftGridLayout.CellPadding = UDim2.fromOffset(8, 8)
	giftGridLayout.FillDirectionMaxCells = 4
	giftGridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	giftGridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	giftGridLayout.Parent = giftGridContainer

	type GiftCardRef = {
		slot: number,
		cfg: any,
		button: TextButton,
		stroke: UIStroke,
		grad: UIGradient,
		label: TextLabel,
		statusBg: Frame,
		statusGrad: UIGradient,
		statusLbl: TextLabel,
		ready: boolean,
	}
	local giftCards: { GiftCardRef } = {}
	local claimingGiftSlots: { [number]: boolean } = {}

	for _, giftCfg in ipairs(RewardsConfig.FreeGifts) do
		local cardBtn = Instance.new("TextButton")
		cardBtn.Name = "GiftCard_" .. tostring(giftCfg.Slot)
		cardBtn.LayoutOrder = giftCfg.Slot
		cardBtn.Text = ""
		cardBtn.AutoButtonColor = false
		cardBtn.BackgroundColor3 = Color3.new(1, 1, 1)
		cardBtn.ZIndex = 42
		cardBtn.Parent = giftGridContainer
		cardBtn:SetAttribute("BounceDisabled", true)
		UIStyle.Corner(cardBtn, 12)
		local cardStroke = UIStyle.Stroke(cardBtn, 2.8, UIStyle.Colors.StrokeDark)
		local cardGrad = UIStyle.Gradient(cardBtn, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

		addSunburstRays(cardBtn, Color3.fromRGB(255, 245, 190), 42)
		buildRewardIcon(cardBtn, giftCfg.IconType, giftCfg.Label, 43)

		local rewardLbl = UIStyle.Text({
			Parent = cardBtn,
			Text = giftCfg.Label,
			Size = UDim2.new(0.92, 0, 0.22, 0),
			Position = UDim2.fromScale(0.5, 0.68),
			AnchorPoint = Vector2.new(0.5, 0.5),
			StrokeThickness = 1.8,
			ZIndex = 45,
		})

		local statusBg = Instance.new("Frame")
		statusBg.Name = "StatusBadge"
		statusBg.Size = UDim2.new(0.88, 0, 0, 24)
		statusBg.Position = UDim2.new(0.5, 0, 1, -6)
		statusBg.AnchorPoint = Vector2.new(0.5, 1)
		statusBg.BackgroundColor3 = Color3.new(1, 1, 1)
		statusBg.ZIndex = 46
		statusBg.Parent = cardBtn
		UIStyle.Corner(statusBg, 8)
		UIStyle.Stroke(statusBg, 2)
		local statusGrad = UIStyle.Gradient(statusBg, Color3.fromRGB(48, 52, 64), Color3.fromRGB(30, 32, 40), 90)

		local statusLbl = UIStyle.Text({
			Parent = statusBg,
			Text = formatMMSS(giftCfg.UnlockSeconds),
			Size = UDim2.fromScale(0.9, 0.85),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			StrokeThickness = 1.8,
			ZIndex = 47,
		})

		local ref: GiftCardRef = {
			slot = giftCfg.Slot,
			cfg = giftCfg,
			button = cardBtn,
			stroke = cardStroke,
			grad = cardGrad,
			label = rewardLbl,
			statusBg = statusBg,
			statusGrad = statusGrad,
			statusLbl = statusLbl,
			ready = false,
		}
		UIStyle.AddBounce(cardBtn, 1.04, 0.96, function()
			return ref.ready
		end)
		table.insert(giftCards, ref)

		cardBtn.MouseButton1Click:Connect(function()
			if not ref.ready or claimingGiftSlots[ref.slot] then
				return
			end
			claimingGiftSlots[ref.slot] = true
			task.spawn(function()
				local ok, res = pcall(function()
					return RewardsClaimGift:InvokeServer(ref.slot)
				end)
				claimingGiftSlots[ref.slot] = nil
				if ok and typeof(res) == "table" and res.ok then
					if res.state then
						ClientState.UpdateRewards(res.state)
					end
					ClientState.Notify("Claimed: " .. (res.summary or ref.cfg.Label), UIStyle.Colors.MoneyText)
				else
					local errMsg = if ok and typeof(res) == "table" and res.error
						then res.error
						else "Could not claim gift"
					ClientState.Notify(errMsg, Color3.fromRGB(255, 95, 95))
				end
			end)
		end)
	end

	-- =========================================================================
	-- 3. DAILY REWARD MODAL (680x400)
	-- =========================================================================
	local dailyPanel, dailyHeader = UIStyle.ModalPanel(
		rootGui,
		"DailyRewardModal",
		680,
		400,
		"DAILY REWARD",
		{ UIStyle.Colors.YellowA, UIStyle.Colors.YellowB }
	)

	local giftsNavBtn = UIStyle.GlossButton({
		Parent = dailyHeader,
		Text = "Free Gifts",
		Size = UDim2.fromOffset(128, 34),
		Position = UDim2.new(1, -52, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.GreenA,
		BottomColor = UIStyle.Colors.GreenB,
		Corner = 9,
		Stroke = 2.8,
		TextStroke = 2,
		ZIndex = 43,
		PadX = 10,
		PadY = 5,
	})
	giftsNavBtn.Name = "FreeGiftsButton"

	local giftsNavBadge = Instance.new("Frame")
	giftsNavBadge.Name = "ReadyBadge"
	giftsNavBadge.Size = UDim2.fromOffset(20, 20)
	-- Compensate for giftsNavBtn's UIPadding (10px X, 5px Y) so the badge sits cleanly on its top-right corner
	giftsNavBadge.Position = UDim2.new(1, 10, 0, -11)
	giftsNavBadge.AnchorPoint = Vector2.new(0.5, 0)
	giftsNavBadge.BackgroundColor3 = Color3.new(1, 1, 1)
	giftsNavBadge.Visible = false
	giftsNavBadge.ZIndex = 45
	giftsNavBadge.Parent = giftsNavBtn
	UIStyle.Corner(giftsNavBadge, 0, 0.5)
	UIStyle.Stroke(giftsNavBadge, 2)
	UIStyle.Gradient(giftsNavBadge, UIStyle.Colors.RedA, UIStyle.Colors.RedB, 90)
	local giftsNavBadgeLbl = UIStyle.Text({
		Parent = giftsNavBadge,
		Text = "1",
		Size = UDim2.fromScale(0.8, 0.85),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 1.8,
		ZIndex = 46,
	})

	local dailyRow = Instance.new("Frame")
	dailyRow.Name = "DailyCardsRow"
	dailyRow.Size = UDim2.new(1, -24, 0, 222)
	dailyRow.Position = UDim2.fromOffset(12, 66)
	dailyRow.BackgroundTransparency = 1
	dailyRow.ZIndex = 41
	dailyRow.Parent = dailyPanel

	local dailyRowLayout = Instance.new("UIListLayout")
	dailyRowLayout.FillDirection = Enum.FillDirection.Horizontal
	dailyRowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	dailyRowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	dailyRowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	dailyRowLayout.Padding = UDim.new(0, 6)
	dailyRowLayout.Parent = dailyRow

	type DailyCardRef = {
		day: number,
		cfg: any,
		frame: Frame,
		stroke: UIStroke,
		grad: UIGradient,
		label: TextLabel,
		checkBadge: Frame,
		checkLbl: TextLabel,
	}
	local dailyCards: { DailyCardRef } = {}

	for _, dayCfg in ipairs(RewardsConfig.DailyRewards) do
		local card = Instance.new("Frame")
		card.Name = "DayCard_" .. tostring(dayCfg.Day)
		card.LayoutOrder = dayCfg.Day
		card.Size = UDim2.fromOffset(88, 218)
		card.BackgroundColor3 = Color3.new(1, 1, 1)
		card.ZIndex = 42
		card.Parent = dailyRow
		UIStyle.Corner(card, 12)
		local stroke = UIStyle.Stroke(card, 2.8, UIStyle.Colors.StrokeDark)
		local grad = UIStyle.Gradient(card, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

		addSunburstRays(card, Color3.fromRGB(255, 230, 150), 42)

		local dayBanner = Instance.new("Frame")
		dayBanner.Size = UDim2.new(1, -10, 0, 24)
		dayBanner.Position = UDim2.fromOffset(5, 5)
		dayBanner.BackgroundColor3 = Color3.new(1, 1, 1)
		dayBanner.ZIndex = 44
		dayBanner.Parent = card
		UIStyle.Corner(dayBanner, 8)
		UIStyle.Stroke(dayBanner, 2)
		UIStyle.Gradient(dayBanner, UIStyle.Colors.BlueA, UIStyle.Colors.BlueB, 90)
		UIStyle.Text({
			Parent = dayBanner,
			Text = "Day " .. tostring(dayCfg.Day),
			Size = UDim2.fromScale(0.9, 0.85),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			StrokeThickness = 1.8,
			ZIndex = 45,
		})

		buildRewardIcon(card, dayCfg.IconType, dayCfg.Label, 43)

		local descLbl = UIStyle.Text({
			Parent = card,
			Text = dayCfg.Label,
			Size = if dayCfg.Day == 7 then UDim2.new(1, -8, 0, 56) else UDim2.new(0.92, 0, 0.34, 0),
			Position = if dayCfg.Day == 7 then UDim2.fromOffset(4, 124) else UDim2.fromScale(0.5, 0.74),
			AnchorPoint = if dayCfg.Day == 7 then Vector2.zero else Vector2.new(0.5, 0.5),
			StrokeThickness = 1.6,
			ZIndex = 45,
		})

		local checkBadge = Instance.new("Frame")
		checkBadge.Name = "CheckBadge"
		checkBadge.Size = UDim2.new(0.86, 0, 0, 22)
		checkBadge.Position = UDim2.new(0.5, 0, 1, -6)
		checkBadge.AnchorPoint = Vector2.new(0.5, 1)
		checkBadge.BackgroundColor3 = Color3.new(1, 1, 1)
		checkBadge.Visible = false
		checkBadge.ZIndex = 46
		checkBadge.Parent = card
		UIStyle.Corner(checkBadge, 7)
		UIStyle.Stroke(checkBadge, 2)
		UIStyle.Gradient(checkBadge, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB, 90)
		local checkLbl = UIStyle.Text({
			Parent = checkBadge,
			Text = "CLAIMED",
			Size = UDim2.fromScale(0.9, 0.85),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			StrokeThickness = 1.6,
			ZIndex = 47,
		})

		table.insert(dailyCards, {
			day = dayCfg.Day,
			cfg = dayCfg,
			frame = card,
			stroke = stroke,
			grad = grad,
			label = descLbl,
			checkBadge = checkBadge,
			checkLbl = checkLbl,
		})
	end

	local dailyClaimBtn = UIStyle.GlossButton({
		Parent = dailyPanel,
		Text = "CLAIM!",
		Size = UDim2.fromOffset(260, 46),
		Position = UDim2.new(0.5, 0, 0, 300),
		AnchorPoint = Vector2.new(0.5, 0),
		TopColor = UIStyle.Colors.GreenA,
		BottomColor = UIStyle.Colors.GreenB,
		Corner = 12,
		Stroke = 3.2,
		TextStroke = 2.6,
		ZIndex = 43,
		PadX = 16,
		PadY = 7,
	})
	dailyClaimBtn.Name = "DailyClaimButton"
	dailyClaimBtn:SetAttribute("BounceDisabled", true)
	local dailyClaimGrad = dailyClaimBtn:FindFirstChildOfClass("UIGradient") :: UIGradient

	local dailyFooterLbl = UIStyle.Text({
		Parent = dailyPanel,
		Text = "Come back tomorrow for Day 2! Your plot keeps earning while you're away (up to 8 hours).",
		Size = UDim2.new(1, -28, 0, 28),
		Position = UDim2.new(0.5, 0, 1, -12),
		AnchorPoint = Vector2.new(0.5, 1),
		Color = Color3.fromRGB(235, 240, 250),
		StrokeThickness = 2,
		ZIndex = 42,
	})

	local claimingDaily = false
	local currentDailyReady = false

	dailyClaimBtn.MouseButton1Click:Connect(function()
		if not currentDailyReady or claimingDaily then
			return
		end
		claimingDaily = true
		task.spawn(function()
			local ok, res = pcall(function()
				return RewardsClaimDaily:InvokeServer()
			end)
			claimingDaily = false
			if ok and typeof(res) == "table" and res.ok then
				if res.state then
					ClientState.UpdateRewards(res.state)
				end
				ClientState.Notify(
					"Daily Day " .. tostring(res.day or 1) .. ": " .. (res.summary or "Claimed!"),
					UIStyle.Colors.MoneyText
				)
			else
				local errMsg = if ok and typeof(res) == "table" and res.error
					then res.error
					else "Daily reward unavailable"
				ClientState.Notify(errMsg, Color3.fromRGB(255, 95, 95))
			end
		end)
	end)

	-- =========================================================================
	-- 4. LIVE REFRESH & MODAL NAVIGATION
	-- =========================================================================
	local function refreshUI()
		local state = ClientState.RewardState
		local now = ClientState.GetServerNow()

		if typeof(state) ~= "table" then
			claimBadge.Visible = false
			luckPill.Visible = false
			moneyPill.Visible = false
			xpPill.Visible = false
			lt10Pill.Visible = false
			lt50Pill.Visible = false
			dailyNavBadge.Visible = false
			giftsNavBadge.Visible = false
			return
		end

		-- Compute live gift readiness & count
		local giftBySlot: { [number]: any } = {}
		for _, gs in ipairs(state.gifts or {}) do
			if typeof(gs) == "table" and typeof(gs.slot) == "number" then
				giftBySlot[gs.slot] = gs
			end
		end

		local liveReadyGifts = 0
		for _, ref in ipairs(giftCards) do
			local gs = giftBySlot[ref.slot]
			local isClaimed = gs ~= nil and gs.claimed == true
			local unlockAt = if gs and typeof(gs.unlockAt) == "number" then gs.unlockAt else 0
			local isReady = if gs
				then ((not isClaimed) and (gs.ready == true or (unlockAt > 0 and now >= unlockAt)))
				else false
			local remaining = if gs and unlockAt > 0
				then math.max(0, unlockAt - now)
				else (if gs and typeof(gs.remainingSeconds) == "number" then math.max(0, gs.remainingSeconds) else 0)

			ref.ready = isReady
			ref.button:SetAttribute("BounceDisabled", not isReady)
			if not isReady then
				local sc = ref.button:FindFirstChildOfClass("UIScale")
				if sc then
					sc.Scale = 1
				end
			end
			ref.label.Text = formatGiftLabel(ref.cfg, gs)

			if isReady then
				liveReadyGifts += 1
				ref.stroke.Color = Color3.fromRGB(115, 255, 115)
				ref.stroke.Thickness = 3.2
				ref.grad.Color = ColorSequence.new(Color3.fromRGB(72, 92, 74), Color3.fromRGB(44, 62, 48))
				ref.statusGrad.Color = ColorSequence.new(UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
				ref.statusLbl.Text = "CLAIM!"
				ref.statusLbl.TextColor3 = Color3.new(1, 1, 1)
			elseif isClaimed then
				ref.stroke.Color = UIStyle.Colors.StrokeDark
				ref.stroke.Thickness = 2.5
				ref.grad.Color = ColorSequence.new(Color3.fromRGB(40, 42, 48), Color3.fromRGB(26, 28, 34))
				ref.statusGrad.Color = ColorSequence.new(UIStyle.Colors.GrayA, UIStyle.Colors.GrayB)
				ref.statusLbl.Text = "CLAIMED"
				ref.statusLbl.TextColor3 = Color3.fromRGB(225, 230, 235)
			else
				ref.stroke.Color = UIStyle.Colors.StrokeDark
				ref.stroke.Thickness = 2.5
				ref.grad.Color = ColorSequence.new(UIStyle.Colors.CardA, UIStyle.Colors.CardB)
				ref.statusGrad.Color = ColorSequence.new(Color3.fromRGB(48, 52, 64), Color3.fromRGB(30, 32, 40))
				ref.statusLbl.Text = formatMMSS(remaining)
				ref.statusLbl.TextColor3 = UIStyle.Colors.YellowA
			end
		end

		-- Compute live daily readiness
		local nextDailyAt = if typeof(state.nextDailyAt) == "number" then state.nextDailyAt else 0
		local liveDailyReady = state.dailyReady == true or (nextDailyAt > 0 and now >= nextDailyAt)
		local dailyRemaining = if liveDailyReady
			then 0
			else (if nextDailyAt > 0 then math.max(0, nextDailyAt - now) else (state.dailyRemainingSeconds or 0))
		currentDailyReady = liveDailyReady

		local liveClaimable = liveReadyGifts + (if liveDailyReady then 1 else 0)
		claimBadge.Visible = liveClaimable > 0
		claimBadgeLbl.Text = tostring(liveClaimable)

		dailyNavBadge.Visible = liveDailyReady
		giftsNavBadge.Visible = liveReadyGifts > 0
		giftsNavBadgeLbl.Text = tostring(liveReadyGifts)

		-- Active boosts & lucky throws strip
		local ab = (if typeof(ClientState.Data) == "table" and typeof(ClientState.Data.ActiveBoosts) == "table"
			then ClientState.Data.ActiveBoosts
			else nil) or state.activeBoosts
		if typeof(ab) == "table" then
			local luckRem = (ab.LuckExpiresAt or 0) - now
			local luckMult = ab.LuckMult or 1
			if luckRem > 0 and luckMult > 1 then
				luckPill.Visible = true
				luckPillLbl.Text = ("%dx Luck %s"):format(math.floor(luckMult), formatMMSS(luckRem))
			else
				luckPill.Visible = false
			end

			local moneyRem = (ab.MoneyExpiresAt or 0) - now
			local moneyMult = ab.MoneyMult or 1
			if moneyRem > 0 and moneyMult > 1 then
				moneyPill.Visible = true
				moneyPillLbl.Text = ("%dx Money %s"):format(math.floor(moneyMult), formatMMSS(moneyRem))
			else
				moneyPill.Visible = false
			end

			local xpRem = (ab.XpExpiresAt or 0) - now
			local xpMult = ab.XpMult or 1
			if xpRem > 0 and xpMult > 1 then
				xpPill.Visible = true
				xpPillLbl.Text = ("%dx XP %s"):format(math.floor(xpMult), formatMMSS(xpRem))
			else
				xpPill.Visible = false
			end
		else
			luckPill.Visible = false
			moneyPill.Visible = false
			xpPill.Visible = false
		end

		local lt = (if typeof(ClientState.Data) == "table" and typeof(ClientState.Data.LuckyThrows) == "table"
			then ClientState.Data.LuckyThrows
			else nil) or state.luckyThrows
		if typeof(lt) == "table" then
			local c10 = math.max(0, math.floor(lt.x10 or 0))
			local c50 = math.max(0, math.floor(lt.x50 or 0))
			lt10Pill.Visible = c10 > 0
			lt10PillLbl.Text = ("10x Lucky Throw x%d"):format(c10)
			lt50Pill.Visible = c50 > 0
			lt50PillLbl.Text = ("50x Lucky Throw x%d"):format(c50)
		else
			lt10Pill.Visible = false
			lt50Pill.Visible = false
		end

		-- Daily Reward cards & button
		local nextDay = math.clamp(tonumber(state.nextDailyDay) or 1, 1, #RewardsConfig.DailyRewards)
		local streak = tonumber(state.dailyStreak) or 0
		local allSevenClaimedCooldown = (streak >= #RewardsConfig.DailyRewards) and (not liveDailyReady) and (nextDay == 1)
		local cashByDay = state.dailyCashByDay or {}

		for _, dRef in ipairs(dailyCards) do
			local cashAmt = cashByDay[dRef.day] or cashByDay[tostring(dRef.day)]
			dRef.label.Text = formatDailyLabel(dRef.cfg, tonumber(cashAmt))

			local isClaimed = if allSevenClaimedCooldown then true else (dRef.day < nextDay)
			local isCurrentTarget = (dRef.day == nextDay) and (not allSevenClaimedCooldown)

			if isClaimed then
				dRef.stroke.Color = Color3.fromRGB(95, 220, 105)
				dRef.stroke.Thickness = 2.6
				dRef.grad.Color = ColorSequence.new(Color3.fromRGB(48, 66, 52), Color3.fromRGB(32, 46, 36))
				dRef.checkBadge.Visible = true
				dRef.checkLbl.Text = "CLAIMED"
			elseif isCurrentTarget then
				dRef.stroke.Color = if liveDailyReady then Color3.fromRGB(115, 255, 115) else UIStyle.Colors.YellowA
				dRef.stroke.Thickness = 3.5
				dRef.grad.Color = ColorSequence.new(Color3.fromRGB(92, 88, 64), Color3.fromRGB(58, 54, 42))
				dRef.checkBadge.Visible = liveDailyReady
				dRef.checkLbl.Text = "TODAY!"
			else
				dRef.stroke.Color = UIStyle.Colors.StrokeDark
				dRef.stroke.Thickness = 2.5
				dRef.grad.Color = ColorSequence.new(UIStyle.Colors.CardA, UIStyle.Colors.CardB)
				dRef.checkBadge.Visible = false
			end
		end

		dailyClaimBtn:SetAttribute("BounceDisabled", not liveDailyReady)
		if not liveDailyReady then
			local sc = dailyClaimBtn:FindFirstChildOfClass("UIScale")
			if sc then
				sc.Scale = 1
			end
		end
		if liveDailyReady then
			dailyClaimBtn.Text = "CLAIM!"
			dailyClaimGrad.Color = ColorSequence.new(UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
		else
			dailyClaimBtn.Text = formatDailyCooldown(dailyRemaining)
			dailyClaimGrad.Color = ColorSequence.new(UIStyle.Colors.GrayA, UIStyle.Colors.GrayB)
		end

		local tomorrowDay = if liveDailyReady then ((nextDay % #RewardsConfig.DailyRewards) + 1) else nextDay
		dailyFooterLbl.Text = string.format(
			"Come back tomorrow for Day %d! Your plot keeps earning while you're away (up to 8 hours).",
			tomorrowDay
		)
	end

	claimBtn.MouseButton1Click:Connect(function()
		if freeGiftsPanel.Visible then
			freeGiftsPanel.Visible = false
		else
			dailyPanel.Visible = false
			freeGiftsPanel.Visible = true
			refreshUI()
		end
	end)

	dailyNavBtn.MouseButton1Click:Connect(function()
		freeGiftsPanel.Visible = false
		dailyPanel.Visible = true
		refreshUI()
	end)

	giftsNavBtn.MouseButton1Click:Connect(function()
		dailyPanel.Visible = false
		freeGiftsPanel.Visible = true
		refreshUI()
	end)

	local sawWelcomeNotify = false
	local sawDataWarnNotify = false
	local checkedJoinToasts = false
	local notifyRemote = Remotes:WaitForChild("Notify") :: RemoteEvent
	notifyRemote.OnClientEvent:Connect(function(msg: any)
		if typeof(msg) == "string" then
			if string.find(msg, "Welcome back!", 1, true) then
				sawWelcomeNotify = true
			elseif string.find(msg, "Could not load saved data", 1, true) then
				sawDataWarnNotify = true
			end
		end
	end)

	local function maybeShowJoinToasts(state: any)
		if checkedJoinToasts or typeof(state) ~= "table" then
			return
		end
		checkedJoinToasts = true
		local localPlr = Players.LocalPlayer
		if not sawDataWarnNotify and localPlr and localPlr:GetAttribute("DataLoadFailed") == true then
			sawDataWarnNotify = true
			ClientState.Notify(
				"Warning: Could not load saved data! Progress this session will not overwrite your save.",
				Color3.fromRGB(255, 195, 70)
			)
		end
		if not sawWelcomeNotify and typeof(state.offlineEarned) == "table" and (state.offlineEarned.amount or 0) > 0 then
			sawWelcomeNotify = true
			ClientState.Notify(
				("Welcome back! Your plot earned $%s while away!"):format(NumberFormat.Format(state.offlineEarned.amount)),
				Color3.fromRGB(120, 245, 130)
			)
		end
	end

	ClientState.OnRewardsChanged(function(state: any)
		maybeShowJoinToasts(state)
		refreshUI()
	end)

	ClientState.OnChanged(function()
		refreshUI()
	end)

	maybeShowJoinToasts(ClientState.RewardState)
	refreshUI()

	task.spawn(function()
		while rootGui.Parent do
			task.wait(1)
			refreshUI()
		end
	end)
end

return RewardsController
