--!strict
-- UI-only controller for the Guardian Boss Fight (banners, tug-of-war bar, TAP buttons, flashes).
-- All 3D boss, camera, character, and VFX orchestration lives in GuardianFightDirector.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local GuardianClashUI = {}

export type ClashUIHandle = {
	ShowIntroBanner: (self: ClashUIHandle, guardianName: string, onSkip: () -> (), powerText: string?) -> (),
	HideIntroBanner: (self: ClashUIHandle) -> (),
	ShowClashBar: (self: ClashUIHandle, guardianName: string, onTap: () -> ()) -> (),
	SetProgress: (self: ClashUIHandle, fraction: number) -> (),
	SetCombo: (self: ClashUIHandle, count: number) -> (),
	PulseTap: (self: ClashUIHandle) -> (),
	FlashCombo: (self: ClashUIHandle) -> (),
	SetDangerVignette: (self: ClashUIHandle, alpha: number) -> (),
	ShowOutcomeBanner: (self: ClashUIHandle, text: string, color: Color3, subText: string?) -> (),
	Destroy: (self: ClashUIHandle) -> (),
}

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

	local introBanner: TextLabel? = nil
	local introSubBadge: TextLabel? = nil
	local skipBtn: TextButton? = nil
	local container: Frame? = nil
	local greenFill: Frame? = nil
	local needle: Frame? = nil
	local comboLbl: TextLabel? = nil
	local inputConn: RBXScriptConnection? = nil

	local flashFrame = Instance.new("Frame")
	flashFrame.Name = "ComboFlash"
	flashFrame.Size = UDim2.fromScale(1, 1)
	flashFrame.BackgroundColor3 = Color3.new(1, 1, 1)
	flashFrame.BackgroundTransparency = 1
	flashFrame.BorderSizePixel = 0
	flashFrame.ZIndex = 20
	flashFrame.Parent = gui

	local vignette = Instance.new("Frame")
	vignette.Name = "DangerVignette"
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundColor3 = Color3.fromRGB(220, 35, 35)
	vignette.BackgroundTransparency = 1
	vignette.BorderSizePixel = 0
	vignette.ZIndex = 5
	vignette.Parent = gui

	local destroyed = false
	local handle = {} :: ClashUIHandle

	function handle:ShowIntroBanner(guardianName: string, onSkip: () -> (), powerText: string?)
		if destroyed then
			return
		end
		handle:HideIntroBanner()
		if container then
			container.Visible = false
		end

		local banner = Instance.new("TextLabel")
		banner.Size = UDim2.new(0.7, 0, 0, 64)
		banner.Position = UDim2.new(0.15, 0, 0.12, 0)
		banner.BackgroundColor3 = Color3.fromRGB(20, 22, 32)
		banner.BackgroundTransparency = 0.2
		banner.TextColor3 = Color3.fromRGB(255, 215, 90)
		banner.Font = Enum.Font.FredokaOne
		banner.TextScaled = true
		banner.Text = string.format("%s BLOCKS THE PATH!", string.upper(guardianName))
		banner.Parent = gui
		UIStyle.Corner(banner, 14)
		introBanner = banner

		local subBadge = Instance.new("TextLabel")
		subBadge.Size = UDim2.new(0.38, 0, 0, 32)
		subBadge.Position = UDim2.new(0.31, 0, 0.12, 72)
		subBadge.BackgroundColor3 = Color3.fromRGB(30, 34, 50)
		subBadge.BackgroundTransparency = 0.2
		subBadge.TextColor3 = Color3.fromRGB(255, 240, 180)
		subBadge.Font = Enum.Font.FredokaOne
		subBadge.TextScaled = true
		subBadge.Text = if powerText and #powerText > 0 then string.format("POWER: %s", powerText) else "GUARDIAN CLASH!"
		subBadge.Parent = gui
		UIStyle.Corner(subBadge, 10)
		UIStyle.Stroke(subBadge, 2, Color3.fromRGB(255, 195, 75))
		introSubBadge = subBadge

		local btn = Instance.new("TextButton")
		btn.Size = UDim2.fromOffset(120, 42)
		btn.Position = UDim2.new(1, -140, 0, 24)
		btn.BackgroundColor3 = Color3.fromRGB(45, 50, 68)
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.FredokaOne
		btn.TextSize = 20
		btn.Text = "SKIP >>"
		btn.Parent = gui
		UIStyle.Corner(btn, 10)
		btn.Activated:Connect(onSkip)
		skipBtn = btn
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
		if skipBtn then
			skipBtn:Destroy()
			skipBtn = nil
		end
	end

	function handle:ShowClashBar(guardianName: string, onTap: () -> ())
		if destroyed or container then
			return
		end
		local c = Instance.new("Frame")
		c.Size = UDim2.new(0.56, 0, 0, 92)
		c.Position = UDim2.new(0.22, 0, 1.05, 0)
		c.BackgroundTransparency = 1
		c.Parent = gui
		container = c

		TweenService:Create(c, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.new(0.22, 0, 0.84, 0),
		}):Play()

		local cLbl = Instance.new("TextLabel")
		cLbl.Name = "ComboLabel"
		cLbl.Size = UDim2.new(0.45, 0, 0, 26)
		cLbl.Position = UDim2.new(0.275, 0, 0, -28)
		cLbl.BackgroundTransparency = 1
		cLbl.Font = Enum.Font.FredokaOne
		cLbl.TextSize = 22
		cLbl.TextColor3 = Color3.fromRGB(255, 225, 75)
		cLbl.Text = ""
		cLbl.Visible = false
		cLbl.Parent = c
		UIStyle.Stroke(cLbl, 2, Color3.fromRGB(30, 20, 10))
		comboLbl = cLbl

		local youLbl = Instance.new("TextLabel")
		youLbl.Size = UDim2.new(0.4, 0, 0, 24)
		youLbl.BackgroundTransparency = 1
		youLbl.TextXAlignment = Enum.TextXAlignment.Left
		youLbl.Font = Enum.Font.FredokaOne
		youLbl.TextSize = 20
		youLbl.TextColor3 = Color3.fromRGB(130, 255, 115)
		youLbl.Text = "You"
		youLbl.Parent = c

		local bossLbl = Instance.new("TextLabel")
		bossLbl.Size = UDim2.new(0.55, 0, 0, 24)
		bossLbl.Position = UDim2.new(0.45, 0, 0, 0)
		bossLbl.BackgroundTransparency = 1
		bossLbl.TextXAlignment = Enum.TextXAlignment.Right
		bossLbl.Font = Enum.Font.FredokaOne
		bossLbl.TextSize = 20
		bossLbl.TextColor3 = Color3.fromRGB(255, 145, 75)
		bossLbl.Text = guardianName
		bossLbl.Parent = c

		local barBg = Instance.new("Frame")
		barBg.Size = UDim2.new(1, 0, 0, 30)
		barBg.Position = UDim2.new(0, 0, 0, 28)
		barBg.BackgroundColor3 = Color3.fromRGB(245, 95, 35)
		barBg.ClipsDescendants = true
		barBg.Parent = c
		UIStyle.Corner(barBg, 8)
		UIStyle.Stroke(barBg, 3, Color3.fromRGB(20, 20, 25))

		local fill = Instance.new("Frame")
		fill.Size = UDim2.new(0.5, 0, 1, 0)
		fill.BackgroundColor3 = Color3.fromRGB(115, 245, 70)
		fill.BorderSizePixel = 0
		fill.Parent = barBg
		greenFill = fill

		local nd = Instance.new("Frame")
		nd.Size = UDim2.new(0, 10, 1.24, 0)
		nd.AnchorPoint = Vector2.new(0.5, 0.5)
		nd.Position = UDim2.new(0.5, 0, 0.5, 0)
		nd.BackgroundColor3 = Color3.new(1, 1, 1)
		nd.Parent = barBg
		UIStyle.Corner(nd, 4)
		needle = nd

		local promptLbl = Instance.new("TextLabel")
		promptLbl.Size = UDim2.new(1, 0, 0, 24)
		promptLbl.Position = UDim2.new(0, 0, 0, 64)
		promptLbl.BackgroundTransparency = 1
		promptLbl.Font = Enum.Font.FredokaOne
		promptLbl.TextSize = 20
		promptLbl.TextColor3 = Color3.new(1, 1, 1)
		promptLbl.Text = "TAP TO CLASH!"
		promptLbl.Parent = c

		local function makeTapSide(posX: number)
			local btn = Instance.new("TextButton")
			btn.Size = UDim2.fromOffset(82, 82)
			btn.Position = UDim2.new(posX, if posX < 0.5 then -94 else 12, 0, 5)
			btn.BackgroundColor3 = Color3.fromRGB(255, 220, 75)
			btn.Font = Enum.Font.FredokaOne
			btn.TextSize = 22
			btn.TextColor3 = Color3.fromRGB(30, 25, 20)
			btn.Text = "TAP!"
			btn.Parent = c
			UIStyle.Corner(btn, 16)
			UIStyle.Stroke(btn, 3, Color3.fromRGB(40, 30, 10))
			btn.Activated:Connect(onTap)
		end
		makeTapSide(0)
		makeTapSide(1)

		inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed then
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

	function handle:SetProgress(fraction: number)
		local f = math.clamp(fraction, 0.04, 0.96)
		if greenFill and greenFill.Parent then
			greenFill.Size = UDim2.new(f, 0, 1, 0)
		end
		if needle and needle.Parent then
			needle.Position = UDim2.new(f, 0, 0.5, 0)
		end
	end

	function handle:SetCombo(count: number)
		if destroyed or not comboLbl or not comboLbl.Parent then
			return
		end
		if count >= 2 then
			comboLbl.Text = string.format("x%d COMBO!", count)
			comboLbl.Visible = true
			comboLbl.TextSize = 26
			TweenService:Create(comboLbl, TweenInfo.new(0.1, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				TextSize = 22,
			}):Play()
		else
			comboLbl.Visible = false
		end
	end

	function handle:PulseTap()
		if container and container.Parent then
			TweenService:Create(container, TweenInfo.new(0.05), { Size = UDim2.new(0.58, 0, 0, 96) }):Play()
			task.delay(0.06, function()
				if container and container.Parent then
					container.Size = UDim2.new(0.56, 0, 0, 92)
				end
			end)
		end
	end

	function handle:FlashCombo()
		if destroyed or not flashFrame.Parent then
			return
		end
		flashFrame.BackgroundTransparency = 0.55
		TweenService:Create(flashFrame, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
		}):Play()
	end

	function handle:SetDangerVignette(alpha: number)
		if vignette.Parent then
			vignette.BackgroundTransparency = 1 - math.clamp(alpha, 0, 0.35)
		end
	end

	function handle:ShowOutcomeBanner(text: string, color: Color3, subText: string?)
		if destroyed then
			return
		end
		if container then
			container.Visible = false
		end
		vignette.BackgroundTransparency = 1

		local banner = Instance.new("TextLabel")
		banner.Size = UDim2.new(0.75, 0, 0, 72)
		banner.Position = UDim2.new(0.125, 0, 0.16, 0)
		banner.BackgroundColor3 = Color3.fromRGB(20, 22, 32)
		banner.BackgroundTransparency = 0.18
		banner.TextColor3 = color
		banner.Font = Enum.Font.FredokaOne
		banner.TextScaled = true
		banner.Text = text
		banner.Parent = gui
		UIStyle.Corner(banner, 16)
		UIStyle.Stroke(banner, 3, color)

		if subText and #subText > 0 then
			local sub = Instance.new("TextLabel")
			sub.Size = UDim2.new(0.55, 0, 0, 40)
			sub.Position = UDim2.new(0.225, 0, 0.27, 0)
			sub.BackgroundColor3 = Color3.fromRGB(25, 32, 46)
			sub.BackgroundTransparency = 0.2
			sub.TextColor3 = Color3.fromRGB(255, 235, 130)
			sub.Font = Enum.Font.FredokaOne
			sub.TextScaled = true
			sub.Text = subText
			sub.Parent = gui
			UIStyle.Corner(sub, 12)
		end
	end

	function handle:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		if inputConn then
			inputConn:Disconnect()
			inputConn = nil
		end
		if gui.Parent then
			gui:Destroy()
		end
	end

	return handle
end

return GuardianClashUI
