--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local HUDController = {}

local function makeCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

function HUDController.Init(rootGui: ScreenGui, openShopFn: () -> (), openPetsFn: () -> ())
	local topBar = Instance.new("Frame")
	topBar.Name = "TopHUD"
	topBar.Size = UDim2.fromOffset(640, 74)
	topBar.Position = UDim2.new(0.5, -320, 0, 12)
	topBar.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
	topBar.BackgroundTransparency = 0.15
	topBar.Parent = rootGui
	makeCorner(topBar, 14)

	local moneyLbl = Instance.new("TextLabel")
	moneyLbl.Size = UDim2.fromScale(0.22, 0.55)
	moneyLbl.Position = UDim2.fromScale(0.02, 0.06)
	moneyLbl.BackgroundTransparency = 1
	moneyLbl.Font = Enum.Font.GothamBlack
	moneyLbl.TextColor3 = Color3.fromRGB(115, 255, 130)
	moneyLbl.TextScaled = true
	moneyLbl.Text = "$0"
	moneyLbl.Parent = topBar

	local plotCashLbl = Instance.new("TextLabel")
	plotCashLbl.Size = UDim2.fromScale(0.22, 0.55)
	plotCashLbl.Position = UDim2.fromScale(0.25, 0.06)
	plotCashLbl.BackgroundTransparency = 1
	plotCashLbl.Font = Enum.Font.GothamBold
	plotCashLbl.TextColor3 = Color3.fromRGB(165, 255, 195)
	plotCashLbl.TextScaled = true
	plotCashLbl.Text = "Plot: $0"
	plotCashLbl.Parent = topBar

	local powerLbl = Instance.new("TextLabel")
	powerLbl.Size = UDim2.fromScale(0.24, 0.55)
	powerLbl.Position = UDim2.fromScale(0.48, 0.06)
	powerLbl.BackgroundTransparency = 1
	powerLbl.Font = Enum.Font.GothamBold
	powerLbl.TextColor3 = Color3.fromRGB(255, 210, 85)
	powerLbl.TextScaled = true
	powerLbl.Text = "Lv.1 Power"
	powerLbl.Parent = topBar

	local zoneLbl = Instance.new("TextLabel")
	zoneLbl.Size = UDim2.fromScale(0.25, 0.55)
	zoneLbl.Position = UDim2.fromScale(0.73, 0.06)
	zoneLbl.BackgroundTransparency = 1
	zoneLbl.Font = Enum.Font.GothamBold
	zoneLbl.TextColor3 = Color3.fromRGB(140, 215, 255)
	zoneLbl.TextScaled = true
	zoneLbl.Text = "Reach: Forest"
	zoneLbl.Parent = topBar

	local xpBg = Instance.new("Frame")
	xpBg.Size = UDim2.fromScale(0.94, 0.24)
	xpBg.Position = UDim2.fromScale(0.03, 0.68)
	xpBg.BackgroundColor3 = Color3.fromRGB(40, 46, 60)
	xpBg.Parent = topBar
	makeCorner(xpBg, 6)

	local xpFill = Instance.new("Frame")
	xpFill.Size = UDim2.fromScale(0, 1)
	xpFill.BackgroundColor3 = Color3.fromRGB(70, 185, 255)
	xpFill.Parent = xpBg
	makeCorner(xpFill, 6)

	local xpText = Instance.new("TextLabel")
	xpText.Size = UDim2.fromScale(1, 1)
	xpText.BackgroundTransparency = 1
	xpText.Font = Enum.Font.GothamBold
	xpText.TextColor3 = Color3.new(1, 1, 1)
	xpText.TextScaled = true
	xpText.Text = "0 / 33 XP"
	xpText.Parent = xpBg

	-- Left action buttons (Shop / Pets / Egg Selector)
	local leftStack = Instance.new("Frame")
	leftStack.Size = UDim2.fromOffset(148, 232)
	leftStack.Position = UDim2.new(0, 14, 0.5, -116)
	leftStack.BackgroundTransparency = 1
	leftStack.Parent = rootGui

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.Parent = leftStack

	local function makeBtn(text: string, color: Color3, cb: () -> ()): TextButton
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.fromOffset(148, 48)
		btn.BackgroundColor3 = color
		btn.Font = Enum.Font.GothamBlack
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.TextScaled = true
		btn.Text = text
		btn.Parent = leftStack
		makeCorner(btn, 10)
		btn.MouseButton1Click:Connect(cb)
		return btn
	end

	makeBtn("SHOP", Color3.fromRGB(45, 165, 95), openShopFn)
	makeBtn("PETS", Color3.fromRGB(65, 125, 235), openPetsFn)
	local eggCycleBtn = makeBtn("EGG: Basic", Color3.fromRGB(220, 145, 45), function()
		local order = EggsConfig.List
		local idx = 1
		for i, e in ipairs(order) do
			if e.Id == ClientState.SelectedEggId then idx = i break end
		end
		local inv = ClientState.Data.EggInventory or {}
		for step = 1, #order do
			local candidate = order[((idx - 1 + step) % #order) + 1]
			if (inv[candidate.Id] or 0) > 0 then
				ClientState.SelectEgg(candidate.Id)
				return
			end
		end
	end)

	local musicMuted = false
	local muteBtn: TextButton
	muteBtn = makeBtn("MUSIC: ON", Color3.fromRGB(70, 80, 105), function()
		musicMuted = not musicMuted
		muteBtn.Text = if musicMuted then "MUSIC: OFF" else "MUSIC: ON"
		local musicFolder = ReplicatedStorage:FindFirstChild("Music")
		local bgm = if musicFolder then musicFolder:FindFirstChild("Music") else nil
		if bgm and bgm:IsA("Sound") then
			bgm.Volume = if musicMuted then 0 else 0.22
		end
	end)

	-- Toast banner
	local toast = Instance.new("TextLabel")
	toast.Size = UDim2.fromOffset(420, 42)
	toast.Position = UDim2.new(0.5, -210, 0, 94)
	toast.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	toast.BackgroundTransparency = 0.2
	toast.Font = Enum.Font.GothamBold
	toast.TextScaled = true
	toast.Visible = false
	toast.Parent = rootGui
	makeCorner(toast, 10)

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
		moneyLbl.Text = "$" .. NumberFormat.Format(data.Money or 0)
		plotCashLbl.Text = "Plot: $" .. NumberFormat.Format(data.PendingPlotCash or 0)
		local lvl = data.Level or 1
		local power = LevelConfig.ThrowPowerForLevel(lvl)
		powerLbl.Text = ("Lv.%d (%s)"):format(lvl, NumberFormat.Format(power))
		local egg = EggsConfig.Get(ClientState.SelectedEggId)
		local mult = if egg then egg.PowerMultiplier else 1
		local estDist = SlopeMath.ComputeTargetDistance(power, mult, 0.9, 0)
		local zone = SlopeMath.GetZoneAtDistance(estDist)
		zoneLbl.Text = zone.Emoji .. " " .. zone.Name
		zoneLbl.TextColor3 = zone.Color

		local needed = LevelConfig.XpForLevel(lvl)
		local xp = data.Xp or 0
		xpFill.Size = UDim2.fromScale(math.clamp(xp / math.max(1, needed), 0, 1), 1)
		xpText.Text = ("%s / %s XP"):format(NumberFormat.Format(xp), NumberFormat.Format(needed))

		local count = (data.EggInventory and data.EggInventory[ClientState.SelectedEggId]) or 0
		local eggName = if egg then egg.Name else ClientState.SelectedEggId
		eggCycleBtn.Text = ("%s (x%d)"):format(eggName, count)
	end

	ClientState.OnChanged(refresh)
	refresh(ClientState.Data)
end

return HUDController
