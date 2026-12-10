--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local SoundsConfig = require(Config:WaitForChild("SoundsConfig"))
local EggHatchMath = require(Shared:WaitForChild("EggHatchMath"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local PullUpAnimMath = require(Shared:WaitForChild("PullUpAnimMath"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local TrainRep: RemoteFunction
local TrainSetState: RemoteEvent
local TrainingBonus: RemoteEvent
local TrainingTapBonus: RemoteFunction

local TrainingController = {}
local isTraining = false
local TAP_BONUS_COLOR = (GameConfig.Training and GameConfig.Training.TapBonus and GameConfig.Training.TapBonus.Color) or Color3.fromRGB(196, 72, 255)
local TAP_BONUS_LIGHT = Color3.fromRGB(236, 190, 255)

type CharRig = {
	motorsByPart: { [string]: any },
	isR15: boolean,
	hrp: BasePart?,
	leftHand: BasePart?,
	rightHand: BasePart?,
}

local rigCache: { [Model]: CharRig } = {}

local function playSound(name: string, volumeOverride: number?, pitchOverride: number?)
	local entry = SoundsConfig.Get(name)
	if not entry then
		return
	end
	local snd = Instance.new("Sound")
	snd.Name = "TrainSFX_" .. name
	snd.SoundId = entry.SoundId
	snd.Volume = volumeOverride or entry.Volume
	local pitch = pitchOverride
	if not pitch then
		if typeof(entry.Pitch) == "table" then
			local lo = entry.Pitch[1] or 1
			local hi = entry.Pitch[2] or lo
			pitch = lo + math.random() * (hi - lo)
		elseif typeof(entry.Pitch) == "number" then
			pitch = entry.Pitch
		else
			pitch = 1
		end
	end
	snd.PlaybackSpeed = pitch :: number
	snd.Parent = SoundService
	snd:Play()
	snd.Ended:Once(function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
	task.delay(6, function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
end

local function getCharRig(char: Model): CharRig
	local cached = rigCache[char]
	if cached then
		return cached
	end
	local motorsByPart: { [string]: any } = {}
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and desc.Part1 then
			motorsByPart[desc.Part1.Name] = desc
		elseif desc:IsA("AnimationConstraint") and desc.Attachment1 and desc.Attachment1.Parent then
			motorsByPart[desc.Attachment1.Parent.Name] = desc
		end
	end
	local leftHand = char:FindFirstChild("LeftHand") :: BasePart?
	local rightHand = char:FindFirstChild("RightHand") :: BasePart?
	local rig: CharRig = {
		motorsByPart = motorsByPart,
		isR15 = leftHand ~= nil and rightHand ~= nil and motorsByPart["LowerTorso"] ~= nil,
		hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?,
		leftHand = leftHand,
		rightHand = rightHand,
	}
	if next(motorsByPart) ~= nil then
		rigCache[char] = rig
	end
	return rig
end

local function resetCharMotors(char: Model)
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") or desc:IsA("AnimationConstraint") then
			(desc :: any).Transform = CFrame.new()
		end
	end
end

local function applyCharacterPullUpPose(char: Model, barPos: Vector3, timePos: number, snapHands: boolean, isRemote: boolean)
	local rig = getCharRig(char)

	local function withRemoteBarShift(joint: any, baseTransform: CFrame): CFrame
		if not isRemote or not rig.hrp or not rig.hrp.Parent then
			return baseTransform
		end
		local targetRootPos = barPos - Vector3.new(0, 3.2, 0)
		local deltaWorld = targetRootPos - rig.hrp.Position
		if deltaWorld.Magnitude > 0.25 and deltaWorld.Magnitude < 25 then
			local c0 = if joint:IsA("Motor6D")
				then joint.C0
				elseif joint:IsA("AnimationConstraint") and joint.Attachment0 then joint.Attachment0.CFrame
				else CFrame.new()
			local localShift = (rig.hrp.CFrame * c0):VectorToObjectSpace(deltaWorld)
			return CFrame.new(localShift) * baseTransform
		end
		return baseTransform
	end

	if rig.isR15 then
		for boneName, motor in pairs(rig.motorsByPart) do
			if PullUpAnimMath.R15_TRACKS[boneName] and motor.Parent then
				local cf = PullUpAnimMath.SampleBoneCFrame(boneName, timePos)
				if boneName == "LowerTorso" then
					cf = withRemoteBarShift(motor, cf)
				end
				motor.Transform = cf
			end
		end
	else
		local ltPos = PullUpAnimMath.SampleBonePosition("LowerTorso", timePos)
		local phase = math.clamp((ltPos.Y - 0.55) / (1.625 - 0.55), 0, 1)
		local rootJoint = rig.motorsByPart["Torso"]
		if rootJoint and rootJoint.Parent then
			rootJoint.Transform = withRemoteBarShift(rootJoint, CFrame.new(0, 0, ltPos.Y - 0.55))
		end
		local lShoulder = rig.motorsByPart["Left Arm"]
		if lShoulder and lShoulder.Parent then
			lShoulder.Transform = CFrame.Angles(0, 0, -math.rad(165 - 65 * phase))
		end
		local rShoulder = rig.motorsByPart["Right Arm"]
		if rShoulder and rShoulder.Parent then
			rShoulder.Transform = CFrame.Angles(0, 0, math.rad(165 - 65 * phase))
		end
	end

	if snapHands and rig.hrp and rig.hrp.Parent then
		if rig.isR15 and rig.leftHand and rig.rightHand and rig.leftHand.Parent and rig.rightHand.Parent then
			local offset = PullUpAnimMath.ComputeHandLockOffset(barPos, rig.leftHand.Position, rig.rightHand.Position)
			if offset.Magnitude > 0.001 then
				rig.hrp.CFrame = rig.hrp.CFrame + offset
			end
		elseif not rig.isR15 then
			local lArm = char:FindFirstChild("Left Arm") :: BasePart?
			local rArm = char:FindFirstChild("Right Arm") :: BasePart?
			if lArm and rArm then
				local midTop = (lArm.Position + rArm.Position) * 0.5 + Vector3.new(0, 0.9, 0)
				local offset = barPos - midTop
				if offset.Magnitude > 0.001 then
					rig.hrp.CFrame = rig.hrp.CFrame + offset
				end
			end
		end
	end
end

local function getStationBarPosition(trainingArea: Instance?, fallbackPart: Instance?): Vector3
	if trainingArea then
		local standModel = trainingArea:FindFirstChild("StandModel")
		if standModel then
			local barFolder = standModel:FindFirstChild("Bar", true)
			if barFolder then
				local mainBar = barFolder:FindFirstChild("Main")
				if mainBar and mainBar:IsA("BasePart") then
					return mainBar.Position
				end
				local sum = Vector3.zero
				local count = 0
				for _, desc in ipairs(barFolder:GetDescendants()) do
					if desc:IsA("BasePart") then
						sum += desc.Position
						count += 1
					end
				end
				if count > 0 then
					return sum / count
				end
			end
		end
	end
	if fallbackPart and fallbackPart:IsA("BasePart") then
		return fallbackPart.Position + Vector3.new(0, 9.9, 0)
	end
	return Vector3.new(62, 1460.5, -42)
end

local function isPlotOwnedBy(plotModel: Instance, player: Player?): boolean
	if not player then
		return false
	end
	local ownerId = plotModel:GetAttribute("OwnerUserId")
	if ownerId ~= nil then
		return ownerId == player.UserId
	end
	local myIdx = player:GetAttribute("PlotIndex")
	return typeof(myIdx) == "number" and myIdx > 0 and plotModel.Name == ("Plot_" .. tostring(myIdx))
end

local function findPlotForPlayer(player: Player): Instance?
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	local plotIdx = player:GetAttribute("PlotIndex")
	if typeof(plotIdx) == "number" and plotIdx > 0 then
		local direct = plots:FindFirstChild("Plot_" .. tostring(plotIdx))
		if direct then
			return direct
		end
	end
	for _, plotModel in ipairs(plots:GetChildren()) do
		if plotModel:GetAttribute("OwnerUserId") == player.UserId then
			return plotModel
		end
	end
	return nil
end

local function anyModalVisible(rootGui: ScreenGui): boolean
	for _, child in ipairs(rootGui:GetChildren()) do
		if child:IsA("Frame") and child.Visible and string.sub(child.Name, -5) == "Modal" then
			return true
		end
	end
	return false
end

local function isInsideSpot(hrpPos: Vector3, spot: BasePart): boolean
	local radius = math.min(spot.Size.Y, spot.Size.Z) / 2 * 0.64
	local delta = hrpPos - spot.Position
	return Vector3.new(delta.X, 0, delta.Z).Magnitude <= radius and delta.Y > -2 and delta.Y < 8
end

local function worldPopup(adornee: BasePart, text: string, opts: {
	Width: number?,
	Height: number?,
	Offset: Vector3?,
	Rise: number?,
	Direction: Vector3?,
	Duration: number?,
	Color: Color3?,
	Gradient: { Color3 }?,
	Rich: boolean?,
}?)
	if not adornee.Parent then
		return
	end
	local cfg = opts or {}
	local bb = Instance.new("BillboardGui")
	bb.Name = "TrainingPopup"
	bb.Size = UDim2.fromScale(cfg.Width or 4.6, cfg.Height or 1.25)
	bb.LightInfluence = 0
	bb.MaxDistance = 400
	bb.AlwaysOnTop = true
	bb.Adornee = adornee
	local startOffset = cfg.Offset or Vector3.zero
	bb.StudsOffsetWorldSpace = startOffset

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Text"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.FontFace = UIStyle.Font
	lbl.TextScaled = true
	lbl.RichText = cfg.Rich == true
	lbl.Text = text
	lbl.TextColor3 = cfg.Color or Color3.new(1, 1, 1)
	lbl.Parent = bb

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = UIStyle.Colors.StrokeDark
	stroke.Parent = lbl

	if cfg.Gradient and #cfg.Gradient >= 2 then
		UIStyle.Gradient(lbl, cfg.Gradient[1], cfg.Gradient[2], 90)
	end

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.3
	uiScale.Parent = lbl

	bb.Parent = adornee
	local dur = cfg.Duration or 0.9
	TweenService:Create(uiScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()
	local dir = cfg.Direction or Vector3.new(0, cfg.Rise or 2, 0)
	TweenService:Create(bb, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		StudsOffsetWorldSpace = startOffset + dir,
	}):Play()
	task.delay(dur * 0.55, function()
		if not lbl.Parent then
			return
		end
		TweenService:Create(lbl, TweenInfo.new(dur * 0.45), { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, TweenInfo.new(dur * 0.45), { Transparency = 1 }):Play()
	end)
	task.delay(dur + 0.2, function()
		if bb.Parent then
			bb:Destroy()
		end
	end)
end

local function spawnConfetti(parent: Instance, origin: UDim2, count: number)
	local palette = {
		UIStyle.Colors.GreenA,
		UIStyle.Colors.BlueA,
		UIStyle.Colors.YellowA,
		UIStyle.Colors.HeaderA,
		UIStyle.Colors.RedA,
		Color3.new(1, 1, 1),
	}
	for _ = 1, count do
		local chip = Instance.new("Frame")
		chip.Size = UDim2.fromOffset(math.random(8, 14), math.random(8, 14))
		chip.Position = origin
		chip.AnchorPoint = Vector2.new(0.5, 0.5)
		chip.BackgroundColor3 = palette[math.random(1, #palette)]
		chip.BorderSizePixel = 0
		chip.Rotation = math.random(0, 360)
		chip.ZIndex = 60
		UIStyle.Corner(chip, 3)
		chip.Parent = parent

		local angle = math.rad(math.random(200, 340))
		local dist = math.random(120, 320)
		local target = origin + UDim2.fromOffset(math.cos(angle) * dist, math.sin(angle) * dist + 120)
		local dur = 0.9 + math.random() * 0.5
		TweenService:Create(chip, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
			Position = target,
			Rotation = chip.Rotation + math.random(-360, 360),
		}):Play()
		task.delay(dur + 0.1, function()
			if chip.Parent then
				chip:Destroy()
			end
		end)
	end
end

local function tapRing(parent: Instance, centerPx: Vector2, sizePx: number)
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromOffset(centerPx.X, centerPx.Y)
	ring.Size = UDim2.fromOffset(sizePx, sizePx)
	ring.BackgroundTransparency = 1
	ring.ZIndex = 24
	UIStyle.Corner(ring, 0, 0.5)
	local stroke = UIStyle.Stroke(ring, 5, TAP_BONUS_LIGHT)
	ring.Parent = parent
	local ti = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(ring, ti, { Size = UDim2.fromOffset(sizePx * 2.4, sizePx * 2.4) }):Play()
	TweenService:Create(stroke, ti, { Transparency = 1, Thickness = 1 }):Play()
	task.delay(0.5, function()
		if ring.Parent then
			ring:Destroy()
		end
	end)
end

local function tapSparks(parent: Instance, centerPx: Vector2, count: number, radiusPx: number)
	local palette = { TAP_BONUS_COLOR, TAP_BONUS_LIGHT, Color3.fromRGB(255, 120, 230), Color3.new(1, 1, 1) }
	for i = 1, count do
		local spark = Instance.new("Frame")
		local sz = math.random(7, 13)
		spark.Size = UDim2.fromOffset(sz, sz)
		spark.AnchorPoint = Vector2.new(0.5, 0.5)
		spark.Position = UDim2.fromOffset(centerPx.X, centerPx.Y)
		spark.BackgroundColor3 = palette[math.random(1, #palette)]
		spark.BorderSizePixel = 0
		spark.Rotation = 45
		spark.ZIndex = 25
		if i % 2 == 0 then
			UIStyle.Corner(spark, 0, 0.5)
		end
		spark.Parent = parent

		local angle = (i / count) * math.pi * 2 + math.random() * 0.5
		local dist = radiusPx * (0.55 + math.random() * 0.6)
		local target = UDim2.fromOffset(centerPx.X + math.cos(angle) * dist, centerPx.Y + math.sin(angle) * dist)
		local dur = 0.45 + math.random() * 0.3
		TweenService:Create(spark, TweenInfo.new(dur, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
			Position = target,
			Rotation = 45 + math.random(-180, 180),
			Size = UDim2.fromOffset(sz * 0.3, sz * 0.3),
		}):Play()
		task.delay(dur + 0.05, function()
			if spark.Parent then
				spark:Destroy()
			end
		end)
	end
end

local function tapHighlight(char: Model, duration: number): (number) -> ()
	local hl = Instance.new("Highlight")
	hl.Name = "TapBonusHighlight"
	hl.FillColor = TAP_BONUS_COLOR
	hl.OutlineColor = TAP_BONUS_LIGHT
	hl.FillTransparency = 1
	hl.OutlineTransparency = 1
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Adornee = char
	hl.Parent = char
	TweenService:Create(hl, TweenInfo.new(0.08), {
		FillTransparency = 0.2,
		OutlineTransparency = 0,
	}):Play()

	local faded = false
	local function fade(fadeDur: number)
		if faded or not hl.Parent then
			return
		end
		faded = true
		local tw = TweenService:Create(hl, TweenInfo.new(fadeDur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			FillTransparency = 1,
			OutlineTransparency = 1,
		})
		tw:Play()
		tw.Completed:Once(function()
			if hl.Parent then
				hl:Destroy()
			end
		end)
	end

	task.delay(duration, fade, 0.5)
	return fade
end

local function makeTapButton(parent: Instance): (ImageButton, UIScale)
	local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
	local btnSize = (tapCfg and tapCfg.Size) or 0.2
	local btnImage = (tapCfg and tapCfg.Image) or ""

	local btn = Instance.new("ImageButton")
	btn.Name = "TapBonus"
	btn.AnchorPoint = Vector2.new(0.5, 0.5)
	btn.SizeConstraint = Enum.SizeConstraint.RelativeYY
	btn.Size = UDim2.fromScale(btnSize, btnSize)
	btn.BackgroundTransparency = 1
	btn.AutoButtonColor = false
	btn.Image = btnImage
	btn.ZIndex = 20

	if btnImage == "" then
		local disc = Instance.new("Frame")
		disc.Name = "Disc"
		disc.AnchorPoint = Vector2.new(0.5, 0.5)
		disc.Position = UDim2.fromScale(0.46, 0.46)
		disc.Size = UDim2.fromScale(0.86, 0.86)
		disc.BackgroundColor3 = Color3.new(1, 1, 1)
		disc.ZIndex = 20
		UIStyle.Corner(disc, 0, 0.5)
		UIStyle.Gradient(disc, Color3.fromRGB(240, 165, 255), Color3.fromRGB(165, 40, 225), 90)
		UIStyle.Stroke(disc, 4, Color3.fromRGB(35, 10, 50))
		disc.Parent = btn

		local handLbl = Instance.new("TextLabel")
		handLbl.Name = "HandIcon"
		handLbl.BackgroundTransparency = 1
		handLbl.AnchorPoint = Vector2.new(0.5, 0.5)
		handLbl.Position = UDim2.fromScale(0.5, 0.52)
		handLbl.Size = UDim2.fromScale(0.62, 0.62)
		handLbl.Text = utf8.char(128070)
		handLbl.TextScaled = true
		handLbl.ZIndex = 21
		handLbl.Parent = disc

		local multLbl = UIStyle.Text({
			Parent = btn,
			Text = "x2",
			Size = UDim2.fromScale(0.5, 0.36),
			Position = UDim2.fromScale(1, 1),
			AnchorPoint = Vector2.new(1, 1),
			StrokeThickness = 3,
			ZIndex = 22,
		})
		multLbl.Name = "MultLabel"
		local mStroke = multLbl:FindFirstChildOfClass("UIStroke")
		if mStroke then
			mStroke.Color = Color3.fromRGB(35, 10, 50)
		end
	end

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0
	uiScale.Parent = btn
	btn.Parent = parent
	return btn, uiScale
end

local function setTapButtonTransparency(btn: ImageButton, alpha: number, tweenInfo: TweenInfo?)
	local function applyProp(inst: Instance, prop: string)
		if tweenInfo then
			TweenService:Create(inst, tweenInfo, { [prop] = alpha }):Play()
		else
			(inst :: any)[prop] = alpha
		end
	end
	applyProp(btn, "ImageTransparency")
	for _, desc in ipairs(btn:GetDescendants()) do
		if desc:IsA("Frame") then
			applyProp(desc, "BackgroundTransparency")
		elseif desc:IsA("TextLabel") then
			applyProp(desc, "TextTransparency")
		elseif desc:IsA("UIStroke") then
			applyProp(desc, "Transparency")
		end
	end
end

function TrainingController.Init(rootGui: ScreenGui)
	TrainRep = Remotes:WaitForChild("Train_Rep") :: RemoteFunction
	TrainSetState = Remotes:WaitForChild("Train_SetState") :: RemoteEvent
	TrainingBonus = Remotes:WaitForChild("Training_Bonus") :: RemoteEvent
	TrainingTapBonus = Remotes:WaitForChild("Training_TapBonus") :: RemoteFunction
	local stopBtn = UIStyle.GlossButton({
		Parent = rootGui,
		Text = "STOP",
		Size = UDim2.fromOffset(156, 46),
		Position = UDim2.fromScale(0.5, 0.86),
		AnchorPoint = Vector2.new(0.5, 1),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 12,
		Stroke = 3.5,
		ZIndex = 25,
	})
	stopBtn.Name = "StopTrainingBtn"
	stopBtn.Visible = false

	-- Bottom-center glossy Level + XP bar matching Throw Food For Animals TrainingGui.XPBar
	local xpBar = Instance.new("Frame")
	xpBar.Name = "TrainingXPBar"
	xpBar.AnchorPoint = Vector2.new(0.5, 1)
	xpBar.Position = UDim2.fromScale(0.5, 0.965)
	xpBar.Size = UDim2.fromScale(0.46, 0.075)
	xpBar.BackgroundColor3 = Color3.fromRGB(42, 82, 18)
	xpBar.BorderSizePixel = 0
	xpBar.Visible = false
	xpBar.ZIndex = 24
	xpBar.Parent = rootGui
	local xpAspect = Instance.new("UIAspectRatioConstraint")
	xpAspect.AspectRatio = 12.3
	xpAspect.Parent = xpBar
	UIStyle.Corner(xpBar, 12)
	UIStyle.Stroke(xpBar, 2.5, UIStyle.Colors.StrokeDark)

	local xpTrack = Instance.new("Frame")
	xpTrack.Name = "Track"
	xpTrack.Position = UDim2.fromOffset(5, 5)
	xpTrack.Size = UDim2.new(1, -10, 1, -10)
	xpTrack.BackgroundColor3 = Color3.fromRGB(66, 118, 28)
	xpTrack.BorderSizePixel = 0
	xpTrack.ZIndex = 25
	xpTrack.Parent = xpBar
	UIStyle.Corner(xpTrack, 9)
	UIStyle.Gradient(xpTrack, Color3.fromRGB(76, 134, 32), Color3.fromRGB(54, 100, 22), 90)

	local xpFill = Instance.new("Frame")
	xpFill.Name = "Fill"
	xpFill.Size = UDim2.fromScale(0, 1)
	xpFill.BackgroundColor3 = Color3.new(1, 1, 1)
	xpFill.BorderSizePixel = 0
	xpFill.ZIndex = 26
	xpFill.Parent = xpTrack
	UIStyle.Corner(xpFill, 9)
	UIStyle.Gradient(xpFill, Color3.fromRGB(80, 225, 255), Color3.fromRGB(28, 132, 235), 90)

	local xpShine = Instance.new("Frame")
	xpShine.Name = "Shine"
	xpShine.Size = UDim2.fromScale(1, 0.45)
	xpShine.BackgroundColor3 = Color3.new(1, 1, 1)
	xpShine.BackgroundTransparency = 0.72
	xpShine.BorderSizePixel = 0
	xpShine.ZIndex = 27
	xpShine.Parent = xpFill
	UIStyle.Corner(xpShine, 7)

	local xpLevelLbl = UIStyle.Text({
		Parent = xpBar,
		Text = "Level 1",
		Size = UDim2.new(0.45, 0, 0.78, 0),
		Position = UDim2.new(0.025, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3,
		ZIndex = 28,
	})

	local xpAmountLbl = UIStyle.Text({
		Parent = xpBar,
		Text = "0/33",
		Size = UDim2.new(0.5, 0, 0.78, 0),
		Position = UDim2.new(0.975, 0, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		AlignX = Enum.TextXAlignment.Right,
		StrokeThickness = 3,
		ZIndex = 28,
	})

	local xpBarScale = Instance.new("UIScale")
	xpBarScale.Parent = xpBar

	local function punchXpBar(amount: number, dur: number)
		xpBarScale.Scale = 1 + amount
		TweenService:Create(xpBarScale, TweenInfo.new(dur, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1,
		}):Play()
	end

	local function refreshXpBar(instant: boolean)
		local lvl = ClientState.Data.Level or 1
		local xp = ClientState.Data.Xp or 0
		local needed = math.max(1, LevelConfig.XpForLevel(lvl))
		xpLevelLbl.Text = "Level " .. tostring(lvl)
		xpAmountLbl.Text = NumberFormat.Format(xp) .. "/" .. NumberFormat.Format(needed)
		local targetSize = UDim2.fromScale(math.clamp(xp / needed, 0, 1), 1)
		if instant then
			xpFill.Size = targetSize
		else
			TweenService:Create(xpFill, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = targetSize,
			}):Play()
		end
	end

	ClientState.OnChanged(function()
		if isTraining then
			refreshXpBar(false)
		end
	end)

	local justExited = false

	local function getOwnedSpotAndArea(): (BasePart?, Instance?)
		local localPlayer = Players.LocalPlayer
		if not localPlayer then
			return nil, nil
		end
		local plotModel = findPlotForPlayer(localPlayer)
		if not plotModel or not isPlotOwnedBy(plotModel, localPlayer) then
			return nil, nil
		end
		local trainingArea = plotModel:FindFirstChild("TrainingArea")
		local spot = if trainingArea then trainingArea:FindFirstChild("TrainingSpot") else nil
		if spot and spot:IsA("BasePart") then
			return spot, trainingArea
		end
		return nil, nil
	end

	local function startTrainingSession(spot: BasePart, stationModel: Instance?)
		if isTraining then
			return
		end
		local localPlayer = Players.LocalPlayer
		local char = if localPlayer then localPlayer.Character else nil
		if not char then
			return
		end
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if not hrp or not humanoid or humanoid.Health <= 0 then
			return
		end

		isTraining = true
		ClientState.SetHotbarVisible(false)
		TrainSetState:FireServer(true)
		playSound("CameraWhoosh", 0.45)

		local stopRequested = false
		local barPos = getStationBarPosition(stationModel, spot)

		local animateScript = char:FindFirstChild("Animate")
		local prevAnimateDisabled = if animateScript and animateScript:IsA("LocalScript") then animateScript.Disabled else false
		if animateScript and animateScript:IsA("LocalScript") then
			animateScript.Disabled = true
		end

		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				track:Stop(0)
			end
		end

		local prevAnchored = hrp.Anchored
		local prevAutoRotate = humanoid.AutoRotate
		local prevPlatformStand = humanoid.PlatformStand
		local prevWalkSpeed = humanoid.WalkSpeed

		hrp.Anchored = true
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		humanoid.AutoRotate = false
		humanoid.PlatformStand = true
		humanoid.WalkSpeed = 0

		local initialRootPos = barPos - Vector3.new(0, 3.2, 0)
		hrp.CFrame = CFrame.lookAt(initialRootPos, initialRootPos + Vector3.new(0, 0, 1))

		rigCache[char] = nil
		getCharRig(char)

		local camFocus = Instance.new("Part")
		camFocus.Name = "TrainingCameraFocus"
		camFocus.Anchored = true
		camFocus.CanCollide = false
		camFocus.CanQuery = false
		camFocus.CanTouch = false
		camFocus.Transparency = 1
		camFocus.Size = Vector3.new(0.2, 0.2, 0.2)
		camFocus.CFrame = CFrame.new(barPos + PullUpAnimMath.CAMERA_FOCUS_OFFSET)
		camFocus.Parent = Workspace

		local popupAnchor = Instance.new("Part")
		popupAnchor.Name = "TrainingPopupAnchor"
		popupAnchor.Anchored = true
		popupAnchor.CanCollide = false
		popupAnchor.CanQuery = false
		popupAnchor.CanTouch = false
		popupAnchor.Transparency = 1
		popupAnchor.Size = Vector3.new(0.2, 0.2, 0.2)
		popupAnchor.CFrame = CFrame.new(barPos - Vector3.new(0, 1.6, 0))
		popupAnchor.Parent = Workspace

		local cam = Workspace.CurrentCamera
		local prevCamType = if cam then cam.CameraType else Enum.CameraType.Custom
		local prevCamSubject = if cam then cam.CameraSubject else humanoid
		local prevFov = if cam then cam.FieldOfView else 70
		local prevMinZoom = localPlayer.CameraMinZoomDistance
		local prevMaxZoom = localPlayer.CameraMaxZoomDistance
		if cam then
			local camPos, focusPos = PullUpAnimMath.ComputeTrainingCamera(barPos)
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = camFocus
			cam.CFrame = CFrame.lookAt(camPos, focusPos)
			localPlayer.CameraMaxZoomDistance = math.max(11, prevMinZoom)
			localPlayer.CameraMinZoomDistance = 11
			task.delay(0.15, function()
				if isTraining and camFocus.Parent and localPlayer.Parent then
					localPlayer.CameraMinZoomDistance = prevMinZoom
					localPlayer.CameraMaxZoomDistance = prevMaxZoom
				end
			end)
		end

		local tapLayer = Instance.new("Frame")
		tapLayer.Name = "TapBonusLayer"
		tapLayer.Size = UDim2.fromScale(1, 1)
		tapLayer.BackgroundTransparency = 1
		tapLayer.ZIndex = 20
		tapLayer.Parent = rootGui

		refreshXpBar(true)
		stopBtn.Visible = true
		xpBar.Visible = true

		local fovPunchStart = -100
		local repInterval = math.max(GameConfig.TrainCooldown or 0.45, (GameConfig.Training and GameConfig.Training.RepInterval) or PullUpAnimMath.DEFAULT_REP_INTERVAL)
		local extraReps = (GameConfig.Training and GameConfig.Training.TapBonus and GameConfig.Training.TapBonus.ExtraReps) or 1
		local keepHands = if GameConfig.Training and GameConfig.Training.KeepHandsOnBar ~= nil then GameConfig.Training.KeepHandsOnBar else true
		local trainStart = os.clock()
		local animPhase = 0
		local localDoubleUntil = -1
		local lastRepIdx = -1
		local repInFlight = false
		local activeTapEntry: { id: number, btn: ImageButton, scale: UIScale, conn: RBXScriptConnection? }? = nil

		local function flashLevelUp()
			fovPunchStart = os.clock()
			local f = Instance.new("Frame")
			f.Size = UDim2.fromScale(1, 1)
			f.BackgroundColor3 = Color3.fromRGB(70, 185, 255)
			f.BackgroundTransparency = 0.75
			f.BorderSizePixel = 0
			f.ZIndex = 20
			f.Parent = rootGui
			local tw = TweenService:Create(f, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
			})
			tw:Play()
			tw.Completed:Once(function()
				if f.Parent then
					f:Destroy()
				end
			end)
		end

		local function handleLevelUpFX(newLevel: number)
			playSound("LevelUp")
			flashLevelUp()
			punchXpBar(0.12, 0.5)
			local center = xpBar.AbsolutePosition + xpBar.AbsoluteSize * 0.5
			spawnConfetti(rootGui, UDim2.fromOffset(center.X, center.Y), 26)
			worldPopup(popupAnchor, "LEVEL UP!", {
				Width = 6.8,
				Height = 1.7,
				Offset = Vector3.new(0, 4.2, 0),
				Rise = 1.3,
				Duration = 1.6,
				Color = Color3.new(1, 1, 1),
				Gradient = { UIStyle.Colors.YellowA, UIStyle.Colors.YellowB },
			})
			worldPopup(popupAnchor, "Throw Power +" .. tostring(LevelConfig.PowerPerLevel), {
				Width = 5.2,
				Height = 0.9,
				Offset = Vector3.new(0, 3.1, 0),
				Rise = 1.3,
				Duration = 1.6,
				Color = UIStyle.Colors.PowerText,
			})
			ClientState.Notify(("LEVEL UP! Lv.%d (+%d Throw Power)"):format(newLevel, LevelConfig.PowerPerLevel), Color3.fromRGB(255, 225, 70))
		end

		local function clearActiveTap(immediate: boolean)
			local cur = activeTapEntry
			activeTapEntry = nil
			if not cur then
				return
			end
			if cur.conn then
				cur.conn:Disconnect()
			end
			if immediate or not cur.btn.Parent then
				cur.btn:Destroy()
				return
			end
			local tw = TweenService:Create(cur.scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
				Scale = 0,
			})
			tw:Play()
			tw.Completed:Once(function()
				if cur.btn.Parent then
					cur.btn:Destroy()
				end
			end)
		end

		local function claimActiveTap(entry: { id: number, btn: ImageButton, scale: UIScale, conn: RBXScriptConnection? })
			if activeTapEntry ~= entry then
				return
			end
			activeTapEntry = nil
			if entry.conn then
				entry.conn:Disconnect()
			end
			local btn = entry.btn
			local scale = entry.scale
			btn.Active = false
			setTapButtonTransparency(btn, 0)
			local centerPx = btn.AbsolutePosition + btn.AbsoluteSize * 0.5 - tapLayer.AbsolutePosition
			playSound("TapBonusClaim")
			playSound("TapBonusBurst")
			tapRing(tapLayer, centerPx, btn.AbsoluteSize.Y * 0.8)
			tapSparks(tapLayer, centerPx, 22, btn.AbsoluteSize.Y * 1.3)
			fovPunchStart = os.clock()

			TweenService:Create(scale, TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Scale = 1.3,
			}):Play()
			task.delay(0.09, function()
				if not btn.Parent then
					return
				end
				TweenService:Create(scale, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
					Scale = 0,
				}):Play()
				setTapButtonTransparency(btn, 1, TweenInfo.new(0.16))
				task.delay(0.2, function()
					if btn.Parent then
						btn:Destroy()
					end
				end)
			end)

			local fadeHighlight = tapHighlight(char, repInterval + 0.2)
			localDoubleUntil = os.clock() + repInterval
			worldPopup(popupAnchor, "x2!", {
				Width = 3.6,
				Height = 1.5,
				Offset = Vector3.new(0, 2.4, 0),
				Rise = 1.4,
				Duration = 1.1,
				Color = Color3.new(1, 1, 1),
				Gradient = { TAP_BONUS_LIGHT, TAP_BONUS_COLOR },
			})

			task.spawn(function()
				local ok, res = pcall(function()
					return TrainingTapBonus:InvokeServer(entry.id)
				end)
				if not ok or not res or not res.ok then
					localDoubleUntil = -1
					fadeHighlight(0.2)
					return
				end
				if not popupAnchor.Parent then
					return
				end
				local camCf = if cam then cam.CFrame else CFrame.new()
				local angle = math.random() * math.pi * 2
				local radial = camCf.RightVector * math.cos(angle) + camCf.UpVector * math.sin(angle)
				local multTag = if (res.xpMultiplier or 1) > 1
					then string.format(' <font color="#FFD84A">(x%s)</font>', tostring(res.xpMultiplier))
					else ""
				worldPopup(popupAnchor, "+" .. NumberFormat.Format(res.xpGained or 0) .. " XP" .. multTag, {
					Height = 0.95,
					Duration = 0.95,
					Rich = true,
					Width = if multTag ~= "" then 4.8 else 3.6,
					Offset = radial * 0.6,
					Direction = radial * 3,
					Color = TAP_BONUS_LIGHT,
				})
				playSound("TapBonusXp")
				if res.leveledUp then
					handleLevelUpFX(res.newLevel)
				end
			end)
		end

		local bonusConn = TrainingBonus.OnClientEvent:Connect(function(bonusId: number, expiresAt: number)
			if stopRequested or not tapLayer.Parent then
				return
			end
			local remain = (expiresAt or 0) - Workspace:GetServerTimeNow()
			if remain < 0.5 then
				return
			end
			clearActiveTap(true)
			local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
			local spreadX = (tapCfg and tapCfg.SpreadX) or 0.2
			local spreadY = (tapCfg and tapCfg.SpreadY) or 0.16
			local btn, uiScale = makeTapButton(tapLayer)
			btn.Position = UDim2.fromScale(
				0.5 + (math.random() * 2 - 1) * spreadX,
				0.5 + (math.random() * 2 - 1) * spreadY
			)
			btn.Rotation = -14
			local entry = { id = bonusId, btn = btn, scale = uiScale, conn = nil :: RBXScriptConnection? }
			activeTapEntry = entry
			playSound("TapBonusAppear")
			TweenService:Create(btn, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Rotation = 0,
			}):Play()

			local spawnClock = os.clock()
			local expireClock = spawnClock + remain
			entry.conn = RunService.RenderStepped:Connect(function()
				local now = os.clock()
				local age = now - spawnClock
				local left = expireClock - now
				if left <= 0 then
					if activeTapEntry == entry then
						clearActiveTap(false)
					end
					return
				end
				local popScale = 1
				if age < 0.35 then
					local t = age / 0.35 - 1
					popScale = t * t * (2.70158 * t + 1.70158) + 1
				end
				uiScale.Scale = popScale * (math.sin(age * 8) * 0.06 + 1)
				local blinkAlpha = if left < 1.5 and math.floor(left * 8) % 2 == 0 then 0.45 else 0
				setTapButtonTransparency(btn, blinkAlpha)
			end)
			btn.Activated:Connect(function()
				claimActiveTap(entry)
			end)
		end)

		local stopClickConn = stopBtn.MouseButton1Click:Connect(function()
			stopRequested = true
		end)
		local inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Escape then
				stopRequested = true
			elseif input.KeyCode == Enum.KeyCode.ButtonX and activeTapEntry then
				claimActiveTap(activeTapEntry)
			end
		end)
		local diedConn = humanoid.Died:Connect(function()
			stopRequested = true
		end)

		local function currentSpeedMult(): number
			if os.clock() < localDoubleUntil then
				return 1 + extraReps
			end
			local doubleAt = localPlayer:GetAttribute("DoubleRepAt")
			if typeof(doubleAt) == "number" and (Workspace:GetServerTimeNow() - doubleAt) < repInterval then
				return 1 + extraReps
			end
			return 1
		end

		local steppedConn = RunService.Stepped:Connect(function()
			applyCharacterPullUpPose(char, barPos, animPhase, false, false)
		end)
		local renderConn = RunService.RenderStepped:Connect(function(dt: number)
			animPhase = PullUpAnimMath.StepPhase(animPhase, dt, repInterval, currentSpeedMult())
			applyCharacterPullUpPose(char, barPos, animPhase, false, false)
			if cam then
				local punch = EggHatchMath.ComputePunchFOV(os.clock() - fovPunchStart, 7, 0.06, 0.5)
				cam.FieldOfView = prevFov + punch
			end
			local modalOpen = anyModalVisible(rootGui)
			stopBtn.Visible = not modalOpen
			xpBar.Visible = not modalOpen
			tapLayer.Visible = not modalOpen
		end)
		local heartbeatConn = RunService.Heartbeat:Connect(function()
			applyCharacterPullUpPose(char, barPos, animPhase, keepHands, false)
		end)

		while not stopRequested do
			if not char.Parent or not hrp.Parent or humanoid.Health <= 0 then
				break
			end
			local elapsed = os.clock() - trainStart
			local repIdx = math.floor(elapsed / repInterval)
			if repIdx > lastRepIdx and not repInFlight then
				lastRepIdx = repIdx
				repInFlight = true
				task.spawn(function()
					local ok, res = pcall(function()
						return TrainRep:InvokeServer()
					end)
					repInFlight = false
					if not ok or not res or not res.ok or not popupAnchor.Parent then
						return
					end
					local camCf = if cam then cam.CFrame else CFrame.new()
					local angle = math.random() * math.pi * 2
					local radial = camCf.RightVector * math.cos(angle) + camCf.UpVector * math.sin(angle)
					local dist = 2.2 + math.random() * 1.2
					local multTag = if (res.xpMultiplier or 1) > 1
						then string.format(' <font color="#FFD84A">(x%s)</font>', tostring(res.xpMultiplier))
						else ""
					worldPopup(popupAnchor, "+" .. NumberFormat.Format(res.xpGained or 0) .. " XP" .. multTag, {
						Height = 0.85,
						Duration = 0.85,
						Rich = true,
						Width = if multTag ~= "" then 4.4 else 3.2,
						Offset = radial * 0.6,
						Direction = radial * dist,
						Color = UIStyle.Colors.CyanText,
					})
					playSound("XpTick")
					punchXpBar(0.03, 0.25)

					if res.leveledUp then
						handleLevelUpFX(res.newLevel)
					end
				end)
			end
			task.wait(0.05)
		end

		steppedConn:Disconnect()
		renderConn:Disconnect()
		heartbeatConn:Disconnect()
		stopClickConn:Disconnect()
		inputConn:Disconnect()
		diedConn:Disconnect()
		bonusConn:Disconnect()
		clearActiveTap(true)
		if tapLayer.Parent then
			tapLayer:Destroy()
		end
		stopBtn.Visible = false
		xpBar.Visible = false

		playSound("CameraWhoosh", 0.45, 1.1)
		resetCharMotors(char)
		rigCache[char] = nil

		if camFocus.Parent then
			camFocus:Destroy()
		end
		if popupAnchor.Parent then
			popupAnchor:Destroy()
		end

		if hrp.Parent then
			hrp.Anchored = prevAnchored
			hrp.AssemblyLinearVelocity = Vector3.zero
			if spot.Parent then
				hrp.CFrame = CFrame.new(spot.Position + Vector3.new(0, 3.2, 0))
				justExited = isInsideSpot(hrp.Position, spot)
			end
		end
		if humanoid.Parent then
			humanoid.AutoRotate = prevAutoRotate
			humanoid.PlatformStand = prevPlatformStand
			humanoid.WalkSpeed = prevWalkSpeed
		end
		if animateScript and animateScript:IsA("LocalScript") and animateScript.Parent then
			animateScript.Disabled = prevAnimateDisabled
		end
		if cam then
			cam.CameraType = prevCamType
			cam.CameraSubject = prevCamSubject or humanoid
			cam.FieldOfView = prevFov
		end
		localPlayer.CameraMinZoomDistance = prevMinZoom
		localPlayer.CameraMaxZoomDistance = prevMaxZoom

		TrainSetState:FireServer(false)
		ClientState.SetHotbarVisible(true)
		isTraining = false
	end

	-- Proximity auto-train loop on player's own TrainingSpot circle
	RunService.Heartbeat:Connect(function()
		if isTraining then
			return
		end
		local localPlayer = Players.LocalPlayer
		local char = if localPlayer then localPlayer.Character else nil
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
		local spot, trainingArea = getOwnedSpotAndArea()
		if not (hrp and hrp:IsA("BasePart") and humanoid and humanoid.Health > 0 and spot) then
			justExited = false
			return
		end
		local inside = isInsideSpot(hrp.Position, spot)
		if not inside then
			justExited = false
			return
		end
		if justExited or not ClientState.HudVisible or anyModalVisible(rootGui) then
			return
		end
		task.spawn(startTrainingSession, spot, trainingArea)
	end)

	-- Animate other players who are training on their own plots
	local remoteTrainers: { [Player]: { phase: number, char: Model? } } = {}
	local function stopRemoteTrainer(otherPlayer: Player)
		local entry = remoteTrainers[otherPlayer]
		if entry then
			if entry.char then
				if entry.char.Parent then
					resetCharMotors(entry.char)
				end
				rigCache[entry.char] = nil
			end
			remoteTrainers[otherPlayer] = nil
		end
	end

	local function watchPlayerTrainingAttr(p: Player)
		if p == Players.LocalPlayer then
			return
		end
		p:GetAttributeChangedSignal("IsTraining"):Connect(function()
			if p:GetAttribute("IsTraining") ~= true then
				stopRemoteTrainer(p)
			end
		end)
	end

	for _, p in ipairs(Players:GetPlayers()) do
		watchPlayerTrainingAttr(p)
	end
	Players.PlayerAdded:Connect(watchPlayerTrainingAttr)
	Players.PlayerRemoving:Connect(stopRemoteTrainer)

	RunService.RenderStepped:Connect(function(dt: number)
		local repInterval = math.max(GameConfig.TrainCooldown or 0.45, (GameConfig.Training and GameConfig.Training.RepInterval) or PullUpAnimMath.DEFAULT_REP_INTERVAL)
		local extraReps = (GameConfig.Training and GameConfig.Training.TapBonus and GameConfig.Training.TapBonus.ExtraReps) or 1
		local localPlayer = Players.LocalPlayer
		local nowServer = Workspace:GetServerTimeNow()
		for _, otherPlayer in ipairs(Players:GetPlayers()) do
			if otherPlayer ~= localPlayer then
				local active = otherPlayer:GetAttribute("IsTraining") == true
				local char = otherPlayer.Character
				if active and char and char.Parent then
					local plotModel = findPlotForPlayer(otherPlayer)
					if not plotModel then
						stopRemoteTrainer(otherPlayer)
						continue
					end
					local entry = remoteTrainers[otherPlayer]
					if not entry then
						entry = { phase = 0, char = char }
						remoteTrainers[otherPlayer] = entry
					elseif entry.char ~= char then
						if entry.char then
							if entry.char.Parent then
								resetCharMotors(entry.char)
							end
							rigCache[entry.char] = nil
						end
						entry.char = char
						entry.phase = 0
					end
					local doubleAt = otherPlayer:GetAttribute("DoubleRepAt")
					local speedMult = if typeof(doubleAt) == "number" and (nowServer - doubleAt) < repInterval then (1 + extraReps) else 1
					entry.phase = PullUpAnimMath.StepPhase(entry.phase, dt, repInterval, speedMult)
					local trainingArea = plotModel:FindFirstChild("TrainingArea")
					local trainingSpot = if trainingArea then trainingArea:FindFirstChild("TrainingSpot") else nil
					local barPos = getStationBarPosition(trainingArea, trainingSpot or (char :: Instance))
					applyCharacterPullUpPose(char, barPos, entry.phase, false, true)
				else
					stopRemoteTrainer(otherPlayer)
				end
			end
		end
	end)
end

return TrainingController
