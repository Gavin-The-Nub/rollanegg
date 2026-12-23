--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local AreasConfig = require(Config:WaitForChild("AreasConfig"))
local TrailsConfig = require(Config:WaitForChild("TrailsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local MutationsConfig = require(Config:WaitForChild("MutationsConfig"))
local AnimalVisuals = require(Shared:WaitForChild("AnimalVisuals"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local PetRoll = require(Shared:WaitForChild("PetRoll"))
local EggHatchMath = require(Shared:WaitForChild("EggHatchMath"))
local RollMeterMath = require(Shared:WaitForChild("RollMeterMath"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local ThrowAnimMath = require(Shared:WaitForChild("ThrowAnimMath"))
local RollFXMath = require(Shared:WaitForChild("RollFXMath"))
local SurfMath = require(Shared:WaitForChild("SurfMath"))
local SurfSteerMath = require(Shared:WaitForChild("SurfSteerMath"))
local GuardianFightMath = require(Shared:WaitForChild("GuardianFightMath"))
local AreaBanner = require(script.Parent:WaitForChild("AreaBanner"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local LuckMeter = require(script.Parent:WaitForChild("LuckMeter"))
local RollVFX = require(script.Parent:WaitForChild("RollVFX"))
local SafeZoneBuddyController = require(script.Parent:WaitForChild("SafeZoneBuddyController"))
local GuardianFightDirector = require(script.Parent:WaitForChild("GuardianFightDirector"))
local GuardianPatrolController = require(script.Parent:WaitForChild("GuardianPatrolController"))
local RollLaunchCutscene = require(script.Parent:WaitForChild("RollLaunchCutscene"))
local HatchRevealDirector = require(script.Parent:WaitForChild("HatchRevealDirector"))
local SurfCourseController = require(script.Parent:WaitForChild("SurfCourseController"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local RollStart = Remotes:WaitForChild("Roll_Start") :: RemoteFunction
local RollFinish = Remotes:WaitForChild("Roll_Finish") :: RemoteFunction

local RollController = {}
local isRolling = false
local isAiming = false

local function playRollSound(name: string, volumeOverride: number?, pitchOverride: number?, startPosition: number?)
	ClientAudio.PlaySound(name, volumeOverride, pitchOverride, startPosition)
end

type CharRig = {
	motorsByPart: { [string]: Motor6D },
	isR6: boolean,
	hrp: BasePart?,
	rightHand: BasePart?,
}

local function getCharRig(char: Model): CharRig
	local motorsByPart: { [string]: Motor6D } = {}
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and desc.Part1 then
			motorsByPart[desc.Part1.Name] = desc
		end
	end
	local lowerTorso = motorsByPart["LowerTorso"]
	local torso = motorsByPart["Torso"]
	local rightHand = (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")) :: BasePart?
	return {
		motorsByPart = motorsByPart,
		isR6 = torso ~= nil and lowerTorso == nil,
		hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?,
		rightHand = rightHand,
	}
end

local function resetCharMotors(char: Model)
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") then
			desc.Transform = CFrame.new()
		end
	end
end

local function applyCharacterThrowPose(rig: CharRig, timePos: number)
	if rig.isR6 then
		for boneName in pairs(ThrowAnimMath.R6_TRACKS) do
			local motor = rig.motorsByPart[boneName]
			if motor and motor.Parent then
				motor.Transform = ThrowAnimMath.SampleR6BoneCFrame(boneName, timePos)
			end
		end
	else
		for r6Bone, r15Part in pairs(ThrowAnimMath.R6_TO_R15_PART) do
			local motor = rig.motorsByPart[r15Part]
			if motor and motor.Parent then
				motor.Transform = ThrowAnimMath.SampleR15BoneCFrame(r6Bone, timePos)
			end
		end
	end
end

local function getHandThrowPosition(rig: CharRig, fallbackPos: Vector3): Vector3
	local hand = rig.rightHand
	if hand and hand.Parent then
		if rig.isR6 then
			return (hand.CFrame * CFrame.new(0, -1.0, -0.35)).Position
		end
		return (hand.CFrame * CFrame.new(0, -0.25, -0.25)).Position
	end
	return fallbackPos + Vector3.new(1.5, 0.5, -1.0)
end

local function attachTrail(targetPart: BasePart, trailCfg: any)
	if not trailCfg then
		return
	end
	local a0 = Instance.new("Attachment")
	a0.Name = "RollTrailA0"
	a0.Position = Vector3.new(0, 1.5, 0)
	a0.Parent = targetPart
	local a1 = Instance.new("Attachment")
	a1.Name = "RollTrailA1"
	a1.Position = Vector3.new(0, -1.5, 0)
	a1.Parent = targetPart

	local trail = Instance.new("Trail")
	trail.Name = "RollTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = if trailCfg then trailCfg.Lifetime else 0.55
	trail.LightEmission = if trailCfg then trailCfg.LightEmission else 0.5
	trail.Color = if trailCfg then ColorSequence.new(trailCfg.ColorA, trailCfg.ColorB) else ColorSequence.new(Color3.new(1, 1, 1))
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.Parent = targetPart
end

local function clearTrails(inst: Instance)
	for _, desc in ipairs(inst:GetDescendants()) do
		if desc:IsA("Trail") then
			desc.Enabled = false
		end
	end
end

local function spawnZoneEggVisual(zone: any, trailCfg: any): Instance
	local style = zone.EggStyle or {}
	local accent = style.Accent or zone.Color or Color3.new(1, 1, 1)
	local eggsFolder = ReplicatedStorage:FindFirstChild("Eggs")
	local modelName = style.BaseModel or "BasicEgg"
	local template = if eggsFolder then eggsFolder:FindFirstChild(modelName) else nil
	if template and template:IsA("Model") then
		local model = template:Clone()
		model.Name = "RollingEgg"
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = false
				desc.CanTouch = false
			end
		end
		if style.Glow then
			local hl = Instance.new("Highlight")
			hl.DepthMode = Enum.HighlightDepthMode.Occluded
			hl.FillColor = accent
			hl.FillTransparency = 0.78
			hl.OutlineColor = accent
			hl.OutlineTransparency = 0.2
			hl.Adornee = model
			hl.Parent = model
		end
		local anchor = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		if anchor then
			if not model.PrimaryPart then
				model.PrimaryPart = anchor
			end
			attachTrail(anchor, trailCfg)
		end
		local _, size = model:GetBoundingBox()
		local maxDim = math.max(0.1, size.X, size.Y, size.Z)
		local baseScale = 4.2 / maxDim
		model:SetAttribute("BaseScale", baseScale)
		model:ScaleTo(baseScale)
		model.Parent = Workspace
		return model
	end

	local part = Instance.new("Part")
	part.Name = "RollingEgg"
	part.Size = Vector3.new(4.2, 5.2, 4.2)
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = if style.Glow then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = zone.Color or Color3.fromRGB(245, 240, 225)
	part.Parent = Workspace
	attachTrail(part, trailCfg)
	return part
end

local function setVisualCFrame(inst: Instance, cf: CFrame)
	if inst:IsA("Model") then
		inst:PivotTo(cf)
	elseif inst:IsA("BasePart") then
		inst.CFrame = cf
	end
end

local function getVisualBounds(inst: Instance): (CFrame, Vector3)
	if inst:IsA("Model") then
		return inst:GetBoundingBox()
	elseif inst:IsA("BasePart") then
		return inst.CFrame, inst.Size
	end
	return CFrame.new(), Vector3.new(4, 5, 4)
end

local function getAnchorPart(inst: Instance): BasePart?
	if inst:IsA("BasePart") then
		return inst
	elseif inst:IsA("Model") then
		return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function setVisualScale(inst: Instance, scale: number)
	if inst:IsA("Model") then
		local baseScale = inst:GetAttribute("BaseScale")
		local mult = if typeof(baseScale) == "number" then baseScale else 1
		inst:ScaleTo(math.max(0.05, scale * mult))
	elseif inst:IsA("BasePart") then
		local base = inst:GetAttribute("BaseSize")
		if typeof(base) ~= "Vector3" then
			base = inst.Size
			inst:SetAttribute("BaseSize", base)
		end
		inst.Size = (base :: Vector3) * scale
	end
end

local emitBurst = RollVFX.EmitBurst
local spawnLandingFX = RollVFX.SpawnLandingFX
local spawnCrackFX = RollVFX.SpawnCrackFX
local spawnExplodeFX = RollVFX.SpawnExplodeFX


local function spawnHatchAnimal(pet: any, spot: Vector3, faceTowards: Vector3, rarityColor: Color3): (Model, number, number, Vector3)
	local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
	local modelName = pet and pet.modelName
	local tpl = if animalsFolder and typeof(modelName) == "string" then animalsFolder:FindFirstChild(modelName) else nil

	local model: Model
	if tpl and tpl:IsA("Model") then
		model = tpl:Clone()
		model.Name = "HatchRevealPet"
		AnimalVisuals.PrepareRigForWorld(model)
		local _, sz = model:GetBoundingBox()
		local maxDim = math.max(sz.X, sz.Y, sz.Z)
		local visualSize = 5.2 * AnimalVisuals.GetVisualSizeMultiplier(pet, "hatch")
		if maxDim > 0.05 then
			model:ScaleTo(model:GetScale() * (visualSize / maxDim))
		end
		local mutName = pet and pet.mutation
		if typeof(mutName) == "string" and mutName ~= "" and mutName ~= "None" then
			local mutCfg = MutationsConfig.Get(mutName)
			AnimalVisuals.ApplyMutation(model, mutName, mutCfg, { addHighlight = false })
		end
	else
		model = Instance.new("Model")
		model.Name = "HatchRevealPet"
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(3.6, 3.6, 3.6)
		body.Shape = Enum.PartType.Ball
		body.Anchored = true
		body.CanCollide = false
		body.Material = Enum.Material.SmoothPlastic
		body.Color = rarityColor
		body.CFrame = CFrame.new(spot + Vector3.new(0, 1.8, 0))
		body.Parent = model
		model.PrimaryPart = body
	end

	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = rarityColor
	hl.FillTransparency = 0.72
	hl.OutlineColor = rarityColor
	hl.OutlineTransparency = 0.05
	hl.Parent = model

	local flatDir = Vector3.new(faceTowards.X - spot.X, 0, faceTowards.Z - spot.Z)
	if flatDir.Magnitude < 0.05 then
		flatDir = Vector3.new(0, 0, 1)
	end
	local lookCf = CFrame.lookAt(spot, spot + flatDir)
	model:PivotTo(lookCf)

	local boxCf, boxSize = model:GetBoundingBox()
	local curPivot = model:GetPivot()
	local bottomOffset = curPivot.Position.Y - (boxCf.Position.Y - boxSize.Y * 0.5)
	local groundedPivot = lookCf + Vector3.new(0, bottomOffset, 0)
	model:PivotTo(groundedPivot)

	local targetScale = model:GetScale()
	model:ScaleTo(math.max(0.01, targetScale * 0.05))
	model.Parent = Workspace
	AnimalVisuals.PlayClip(model, "Spawn")
	return model, targetScale, bottomOffset, boxSize
end

local function punchGui(guiObj: GuiObject, amount: number, duration: number)
	local uiScale = guiObj:FindFirstChildOfClass("UIScale")
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Parent = guiObj
	end
	uiScale.Scale = 1 + amount
	TweenService:Create(uiScale, TweenInfo.new(duration, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()
end

function RollController.Init(rootGui: ScreenGui)
	-- Full-screen tap catcher for vertical "TAP TO THROW!" meter
	local tapCatcher = Instance.new("TextButton")
	tapCatcher.Name = "ThrowTapCatcher"
	tapCatcher.Size = UDim2.fromScale(1, 1)
	tapCatcher.BackgroundTransparency = 1
	tapCatcher.Text = ""
	tapCatcher.AutoButtonColor = false
	tapCatcher.Visible = false
	tapCatcher.ZIndex = 19
	tapCatcher.Parent = rootGui

	-- Vertical pill power meter matching Throw Food For Animals
	local meterFrame = Instance.new("Frame")
	meterFrame.Name = "ThrowMeterContainer"
	meterFrame.Size = UDim2.new(0, 220, 0.56, 0)
	meterFrame.Position = UDim2.fromScale(0.5, 0.49)
	meterFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	meterFrame.BackgroundTransparency = 1
	meterFrame.Visible = false
	meterFrame.ZIndex = 20
	meterFrame.Parent = rootGui

	local meterConstraint = Instance.new("UISizeConstraint")
	meterConstraint.MinSize = Vector2.new(180, 240)
	meterConstraint.MaxSize = Vector2.new(260, 430)
	meterConstraint.Parent = meterFrame

	local barTrack = Instance.new("Frame")
	barTrack.Name = "BarTrack"
	barTrack.Size = UDim2.new(0, 52, 1, -56)
	barTrack.Position = UDim2.fromScale(0.5, 0)
	barTrack.AnchorPoint = Vector2.new(0.5, 0)
	barTrack.BackgroundColor3 = Color3.new(1, 1, 1)
	barTrack.BorderSizePixel = 0
	barTrack.ZIndex = 21
	barTrack.Parent = meterFrame
	UIStyle.Corner(barTrack, 0, 0.5)
	UIStyle.Stroke(barTrack, 4.5, UIStyle.Colors.StrokeDark)

	local barGrad = Instance.new("UIGradient")
	barGrad.Rotation = 90
	barGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(68, 242, 72)),
		ColorSequenceKeypoint.new(0.32, Color3.fromRGB(172, 244, 62)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 218, 52)),
		ColorSequenceKeypoint.new(0.78, Color3.fromRGB(255, 148, 42)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(246, 68, 44)),
	})
	barGrad.Parent = barTrack

	-- 4 horizontal black dividers splitting the bar into 5 equal segments
	for segIdx = 1, 4 do
		local div = Instance.new("Frame")
		div.Name = "SegmentDivider_" .. tostring(segIdx)
		div.Size = UDim2.new(1, 0, 0, 3)
		div.Position = UDim2.fromScale(0, segIdx * 0.2)
		div.AnchorPoint = Vector2.new(0, 0.5)
		div.BackgroundColor3 = UIStyle.Colors.StrokeDark
		div.BorderSizePixel = 0
		div.ZIndex = 22
		div.Parent = barTrack
	end

	-- Horizontal white pill slider indicator
	local sliderPill = Instance.new("Frame")
	sliderPill.Name = "SliderPill"
	sliderPill.Size = UDim2.fromOffset(72, 16)
	sliderPill.Position = UDim2.fromScale(0.5, 0.5)
	sliderPill.AnchorPoint = Vector2.new(0.5, 0.5)
	sliderPill.BackgroundColor3 = Color3.new(1, 1, 1)
	sliderPill.BorderSizePixel = 0
	sliderPill.ZIndex = 24
	sliderPill.Parent = barTrack
	UIStyle.Corner(sliderPill, 0, 0.5)
	UIStyle.Stroke(sliderPill, 3.5, UIStyle.Colors.StrokeDark)

	local meterPowerLbl = UIStyle.Text({
		Parent = sliderPill,
		Text = "+10",
		Size = UDim2.fromOffset(92, 34),
		Position = UDim2.new(1, 12, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		Color = Color3.new(1, 1, 1),
		StrokeThickness = 3.5,
		ZIndex = 25,
	})
	meterPowerLbl.Name = "BonusLabel"

	local tapThrowLbl = UIStyle.Text({
		Parent = meterFrame,
		Text = "TAP TO THROW!",
		Size = UDim2.new(1.55, 0, 0, 44),
		Position = UDim2.new(0.5, 0, 1, 0),
		AnchorPoint = Vector2.new(0.5, 1),
		Color = Color3.new(1, 1, 1),
		StrokeThickness = 4,
		ZIndex = 25,
	})
	tapThrowLbl.Name = "TapToThrowLabel"

	local cancelBtn = UIStyle.GlossButton({
		Parent = rootGui,
		Text = "Cancel",
		Size = UDim2.fromOffset(112, 40),
		Position = UDim2.new(0.97, 0, 0.94, 0),
		AnchorPoint = Vector2.new(1, 1),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 12,
		Stroke = 3,
		ZIndex = 26,
	})
	cancelBtn.Visible = false

	local skipBtn = UIStyle.GlossButton({
		Parent = rootGui,
		Text = "SKIP",
		Size = UDim2.fromOffset(146, 44),
		Position = UDim2.new(0.5, 0, 0.85, 0),
		AnchorPoint = Vector2.new(0.5, 0),
		TopColor = UIStyle.Colors.BlueA,
		BottomColor = UIStyle.Colors.BlueB,
		Corner = 12,
		Stroke = 3.5,
		ZIndex = 30,
	})
	skipBtn.Visible = false

	-- Floating Reveal Overlay (matches clean centered pet reveal with stats above/below)
	local revealFrame = Instance.new("Frame")
	revealFrame.Name = "HatchRevealOverlay"
	revealFrame.Size = UDim2.fromScale(1, 1)
	revealFrame.BackgroundTransparency = 1
	revealFrame.ZIndex = 20
	revealFrame.Visible = false
	revealFrame.Parent = rootGui

	local hatchTitle = Instance.new("TextLabel")
	hatchTitle.Name = "PetNameLabel"
	hatchTitle.Size = UDim2.fromScale(0.76, 0.095)
	hatchTitle.Position = UDim2.fromScale(0.5, 0.13)
	hatchTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	hatchTitle.BackgroundTransparency = 1
	hatchTitle.FontFace = UIStyle.Font
	hatchTitle.TextColor3 = Color3.new(1, 1, 1)
	hatchTitle.TextScaled = true
	hatchTitle.ZIndex = 21
	hatchTitle.Parent = revealFrame
	local hatchTitleStroke = Instance.new("UIStroke")
	hatchTitleStroke.Thickness = 5
	hatchTitleStroke.Color = UIStyle.Colors.StrokeDark
	hatchTitleStroke.Parent = hatchTitle

	local hatchMut = Instance.new("TextLabel")
	hatchMut.Name = "PetRarityLabel"
	hatchMut.Size = UDim2.fromScale(0.65, 0.045)
	hatchMut.Position = UDim2.fromScale(0.5, 0.205)
	hatchMut.AnchorPoint = Vector2.new(0.5, 0.5)
	hatchMut.BackgroundTransparency = 1
	hatchMut.FontFace = UIStyle.Font
	hatchMut.TextScaled = true
	hatchMut.TextColor3 = Color3.fromRGB(255, 220, 95)
	hatchMut.ZIndex = 21
	hatchMut.Parent = revealFrame
	UIStyle.Stroke(hatchMut, 3.5, UIStyle.Colors.StrokeDark)

	local hatchBody = Instance.new("TextLabel")
	hatchBody.Name = "PetIncomeLabel"
	hatchBody.Size = UDim2.fromScale(0.68, 0.068)
	hatchBody.Position = UDim2.fromScale(0.5, 0.745)
	hatchBody.AnchorPoint = Vector2.new(0.5, 0.5)
	hatchBody.BackgroundTransparency = 1
	hatchBody.FontFace = UIStyle.Font
	hatchBody.TextColor3 = UIStyle.Colors.MoneyText
	hatchBody.TextScaled = true
	hatchBody.TextWrapped = true
	hatchBody.ZIndex = 21
	hatchBody.Parent = revealFrame
	local bodyStroke = Instance.new("UIStroke")
	bodyStroke.Thickness = 4
	bodyStroke.Color = UIStyle.Colors.StrokeDark
	bodyStroke.Parent = hatchBody

	local hatchSizeLbl = Instance.new("TextLabel")
	hatchSizeLbl.Name = "PetSizeLabel"
	hatchSizeLbl.Size = UDim2.fromScale(0.55, 0.056)
	hatchSizeLbl.Position = UDim2.fromScale(0.5, 0.815)
	hatchSizeLbl.AnchorPoint = Vector2.new(0.5, 0.5)
	hatchSizeLbl.BackgroundTransparency = 1
	hatchSizeLbl.FontFace = UIStyle.Font
	hatchSizeLbl.TextColor3 = Color3.new(1, 1, 1)
	hatchSizeLbl.TextScaled = true
	hatchSizeLbl.ZIndex = 21
	hatchSizeLbl.Parent = revealFrame
	local sizeLblStroke = Instance.new("UIStroke")
	sizeLblStroke.Thickness = 4
	sizeLblStroke.Color = UIStyle.Colors.StrokeDark
	sizeLblStroke.Parent = hatchSizeLbl

	local continueHint = UIStyle.Text({
		Parent = rootGui,
		Text = "CLICK TO CONTINUE",
		Size = UDim2.fromScale(0.5, 0.038),
		Position = UDim2.new(0.5, 0, 0.945, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 3.5,
		ZIndex = 22,
	})
	continueHint.TextTransparency = 0.05
	continueHint.Visible = false

	local meterVal = 0.5
	local meterStartTime = 0
	local lastMeterStep = -1
	local skipRequested = false
	local requiresExitFromStrip = false
	local stripCooldownUntil = 0

	type AimSession = {
		char: Model,
		rig: CharRig,
		hrp: BasePart,
		humanoid: Humanoid,
		animateScript: LocalScript?,
		prevAnimateDisabled: boolean,
		prevAnchored: boolean,
		prevAutoRotate: boolean,
		prevPlatformStand: boolean,
		prevWalkSpeed: number,
		prevCamType: Enum.CameraType,
		prevFov: number,
		standPos: Vector3,
		exitPos: Vector3,
		previewEgg: Instance?,
		aimInputConn: RBXScriptConnection?,
		diedConn: RBXScriptConnection?,
	}
	local activeAim: AimSession? = nil

	local function restoreAimCharacter(session: AimSession, moveToExit: boolean)
		if session.aimInputConn then
			session.aimInputConn:Disconnect()
			session.aimInputConn = nil
		end
		if session.diedConn then
			session.diedConn:Disconnect()
			session.diedConn = nil
		end
		resetCharMotors(session.char)
		if session.hrp.Parent then
			session.hrp.Anchored = session.prevAnchored
			session.hrp.AssemblyLinearVelocity = Vector3.zero
			session.hrp.AssemblyAngularVelocity = Vector3.zero
			if moveToExit then
				session.hrp.CFrame = CFrame.lookAt(session.exitPos, session.exitPos + Vector3.new(0, 0, -1))
			end
		end
		if session.humanoid.Parent then
			session.humanoid.AutoRotate = session.prevAutoRotate
			session.humanoid.PlatformStand = session.prevPlatformStand
			session.humanoid.WalkSpeed = session.prevWalkSpeed
		end
		if session.animateScript and session.animateScript.Parent then
			session.animateScript.Disabled = session.prevAnimateDisabled
		end
	end

	local function restoreAimCamera(session: AimSession)
		local cam = Workspace.CurrentCamera
		if cam then
			cam.CameraType = session.prevCamType
			cam.FieldOfView = session.prevFov
		end
	end

	local function hideAimUI()
		tapCatcher.Visible = false
		meterFrame.Visible = false
		cancelBtn.Visible = false
	end

	local function cancelAimSession()
		local session = activeAim
		if not session then
			return
		end
		activeAim = nil
		isAiming = false
		hideAimUI()
		if session.previewEgg and session.previewEgg.Parent then
			session.previewEgg:Destroy()
		end
		restoreAimCharacter(session, true)
		restoreAimCamera(session)
		GuardianPatrolController.ExitGateBlockMode()
		ClientAudio.SetMusicTrack("Music")
		ClientState.SetHudVisible(true)
		requiresExitFromStrip = true
		stripCooldownUntil = os.clock() + 0.65
	end

	RunService.RenderStepped:Connect(function()
		if isAiming and activeAim then
			if not activeAim.char.Parent or activeAim.humanoid.Health <= 0 then
				cancelAimSession()
				return
			end
			meterVal = RollMeterMath.Position(os.clock() - meterStartTime)
			local meterStep = math.floor(meterVal * 6)
			if meterStep ~= lastMeterStep then
				lastMeterStep = meterStep
				playRollSound("ThrowMeterTick", 0.25, meterVal * 0.5 + 0.9)
			end
			local yScale = 0.93 - meterVal * 0.86
			sliderPill.Position = UDim2.fromScale(0.5, yScale)
			local bonus = RollMeterMath.BonusStuds(meterVal)
			meterPowerLbl.Text = "+" .. tostring(bonus)
			if activeAim.previewEgg and activeAim.previewEgg.Parent then
				local holdPos = getHandThrowPosition(activeAim.rig, activeAim.standPos)
				setVisualCFrame(activeAim.previewEgg, CFrame.new(holdPos))
			end
		end
	end)

	cancelBtn.MouseButton1Click:Connect(cancelAimSession)

	skipBtn.MouseButton1Click:Connect(function()
		skipRequested = true
	end)

	local function executeRoll()
		if isRolling or not isAiming then
			return
		end
		local session = activeAim
		if not session then
			return
		end
		activeAim = nil
		isAiming = false
		if session.aimInputConn then
			session.aimInputConn:Disconnect()
			session.aimInputConn = nil
		end
		hideAimUI()
		isRolling = true
		skipRequested = false

		local rating = RollMeterMath.RatingFor(meterVal)
		local bonus = RollMeterMath.BonusStuds(meterVal)
		playRollSound("ButtonClick", 0.8, 0.9 + meterVal * 0.5)
		if meterVal >= 0.92 then
			playRollSound("LevelUp", 0.5, 1.3)
		end
		ClientState.Notify(("%s  +%d Power"):format(rating.Text, bonus), rating.Color)

		local char = session.char
		local eggVisual: Instance? = session.previewEgg
		local hatchPetVisual: Model? = nil
		local fxGui: ScreenGui? = nil
		local cineGui: ScreenGui? = nil
		local rollDust: any = nil
		local speedLines: any = nil
		local popDim: any = nil
		local sunbeams: any = nil
		local luckMeter: any = nil
		local areaBanner: any = nil
		local surfMount: RollVFX.SurfMountHandle? = nil
		local surfBuddies: RollVFX.SurfBuddiesHandle? = nil
		local surfCourse: any = nil
		local windLoop: ClientAudio.SoundLoopHandle? = nil
		local inputConn: RBXScriptConnection? = nil
		local animSteppedConn: RBXScriptConnection? = nil
		local charRestored = false
		local cam = Workspace.CurrentCamera
		local prevCamType = session.prevCamType
		local prevFov = session.prevFov

		local function ensureCharRestored()
			if not charRestored then
				charRestored = true
				if animSteppedConn then
					animSteppedConn:Disconnect()
					animSteppedConn = nil
				end
				restoreAimCharacter(session, true)
			end
		end

		local ok, err = pcall(function()
			-- Start server roll resolution immediately while the throw wind-up animation plays
			local rollRes: any = nil
			local rollDone = false
			task.spawn(function()
				local sOk, sRes = pcall(function()
					return RollStart:InvokeServer(meterVal, ClientState.Data.ThrowPower or 0)
				end)
				if sOk then
					rollRes = sRes
				else
					rollRes = { ok = false, error = tostring(sRes) }
				end
				rollDone = true
			end)

			local trailCfg = TrailsConfig.Get(ClientState.Data.EquippedTrail)
			local activeZone = AreasConfig.Get(1)
			if not eggVisual or not eggVisual.Parent then
				eggVisual = spawnZoneEggVisual(activeZone, trailCfg)
			end

			-- Presentation mode: full runs a wind-up cutscene, short skips straight to the throw
			local isShortCutscene = typeof(ClientState.Data.Settings) == "table" and ClientState.Data.Settings.Cutscenes == "Short"
			local standPos = session.standPos
			local windupDur = if isShortCutscene or not cam then 0 else RollFXMath.WINDUP_DURATION
			local releaseTime = ThrowAnimMath.THROW_RELEASE_TIME
			local animLength = ThrowAnimMath.THROW_LENGTH

			-- Cinematic overlay: speed lines live for the roll, while top/bottom black borders
			-- ONLY appear during the pre-roll launch cutscene and slide away before the egg rolls.
			local letterboxBars: { Frame } = {}
			local letterboxDismissed = false
			local function dismissLetterbox()
				if letterboxDismissed then
					return
				end
				letterboxDismissed = true
				for _, bar in ipairs(letterboxBars) do
					if bar.Parent then
						local isTop = bar.Name == "CineTop"
						local outPos = if isTop then UDim2.new(-0.1, 0, -0.11, 0) else UDim2.new(-0.1, 0, 1.11, 0)
						local tw = TweenService:Create(bar, TweenInfo.new(0.46, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
							Position = outPos,
						})
						tw:Play()
						tw.Completed:Once(function()
							if bar.Parent then
								bar:Destroy()
							end
						end)
					end
				end
			end

			do
				local lp = Players.LocalPlayer
				local pg = if lp then lp:FindFirstChildOfClass("PlayerGui") else nil
				local cine = Instance.new("ScreenGui")
				cine.Name = "RollCinematic"
				cine.IgnoreGuiInset = true
				cine.ResetOnSpawn = false
				cine.DisplayOrder = 170
				cine.Parent = pg or rootGui.Parent
				cineGui = cine
				if windupDur > 0 then
					for _, isTop in ipairs({ true, false }) do
						local bar = Instance.new("Frame")
						bar.Name = if isTop then "CineTop" else "CineBottom"
						bar.Size = UDim2.new(1.2, 0, 0.11, 0)
						bar.AnchorPoint = Vector2.new(0, if isTop then 0 else 1)
						bar.Position = if isTop then UDim2.new(-0.1, 0, -0.11, 0) else UDim2.new(-0.1, 0, 1.11, 0)
						bar.BackgroundColor3 = Color3.new(0, 0, 0)
						bar.BorderSizePixel = 0
						bar.ZIndex = 3
						bar.Parent = cine
						table.insert(letterboxBars, bar)
						TweenService:Create(bar, TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
							Position = if isTop then UDim2.new(-0.1, 0, 0, 0) else UDim2.new(-0.1, 0, 1, 0),
						}):Play()
					end
				end
			end

			-- Beat 1: Supercharged Bowling / Push-Off launch cutscene
			local releaseHandPos = RollLaunchCutscene.Run({
				char = char,
				standPos = standPos,
				eggVisual = eggVisual,
				zoneColor = activeZone.Color or Color3.fromRGB(255, 230, 150),
				meterVal = meterVal,
				ratingText = rating.Text,
				ratingColor = rating.Color,
				bonusPower = bonus,
				isShortCutscene = isShortCutscene,
				cam = cam,
				prevFov = prevFov,
				cineGui = cineGui,
				onDismissLetterbox = dismissLetterbox,
			})
			dismissLetterbox()

			while not rollDone do
				RunService.RenderStepped:Wait()
			end

			local res = rollRes
			if not res or not res.ok then
				ClientState.Notify((res and res.error) or "Could not start roll", Color3.fromRGB(255, 95, 95))
				return
			end

			trailCfg = TrailsConfig.Get(res.trailId or ClientState.Data.EquippedTrail)
			local releasePunchStart = os.clock()

			luckMeter = LuckMeter.new(rootGui)
			areaBanner = AreaBanner.new(rootGui)
			areaBanner:SetArea(activeZone)

			if windLoop then
				windLoop:Stop(0.3)
				windLoop = nil
			end

			if cam then
				cam.CameraType = Enum.CameraType.Scriptable
			end

			-- Phase 1: "Strike Bowl" roll down the mountain: lane touchdown, forward spin, cosmetic hook,
			-- landing dust/squash on every contact, speed lines and a lagging chase camera.
			skipBtn.Visible = true
			windLoop = ClientAudio.LoopSound("WindLoop", 0)
			local traj = res.trajectory
			local duration = math.max(0.05, res.duration or 1)
			local stepDt = duration / math.max(1, #traj - 1)
			local startTime = os.clock()
			local prevRollPos: Vector3? = nil
			local lastFrameTime = startTime
			local targetDistance = res.targetDistance or 0
			local hookAmp = RollFXMath.HookAmplitude(targetDistance)
			local hookSign = if math.random() < 0.5 then -1 else 1
			local contactState = RollFXMath.NewContactState()
			local lastImpact = 0
			local lastImpactTime = -10
			local smoothedSpeed = 0
			local sfSmooth = 0
			local camPosSmooth: Vector3? = nil
			local camLookSmooth: Vector3? = nil
			local camFovSmooth: number? = nil
			local tiltSmooth = 0
			local shakeMag = 0
			local bossSmashFovTime = -10
			local appliedScale = 0.22
			local zoneColor: Color3 = activeZone.Color or Color3.new(1, 1, 1)
			local isLowGraphics = typeof(ClientState.Data.Settings) == "table" and ClientState.Data.Settings.Graphics == "Low"
			local startMountCF = if session.rig and session.rig.hrp then session.rig.hrp.CFrame else CFrame.new(standPos)
			surfMount = RollVFX.CreateSurfMount(char, startMountCF, zoneColor, isLowGraphics)
			rollDust = RollVFX.CreateRollDust(zoneColor)
			if cineGui then
				speedLines = RollVFX.CreateSpeedLines(cineGui)
			end
			SafeZoneBuddyController.SetLocalSuppressed(true)
			surfBuddies = RollVFX.SpawnSurfBuddies(ClientState.Data and ClientState.Data.EquippedSurfBuddies, zoneColor, isLowGraphics)
			local initialLateralX = if #traj > 0 then traj[1].pos.X else 0
			surfCourse = SurfCourseController.new(
				res.courseSeed or math.random(1, 2147483640),
				AreasConfig.StartGap,
				res.targetDistance or 0,
				initialLateralX,
				isLowGraphics
			)
			local alreadyFinalized = false
			local activeClash = res.clash
			local totalSurfStart = os.clock()
			local lastSurfDist = AreasConfig.StartGap
			local finalComboCount = 0
			local finalSteerX = initialLateralX

			local function runTrajectorySegment(segTraj: { any }, segDuration: number, startAlphaIdx: number, hasPendingClash: boolean?)
				local segStart = os.clock()
				local segStepDt = segDuration / math.max(1, #segTraj - startAlphaIdx)
				local alpha = 0
				local simElapsed = 0
				local prevSegDist = if segTraj[startAlphaIdx] and segTraj[startAlphaIdx].dist then segTraj[startAlphaIdx].dist else lastSurfDist
				while not skipRequested do
					local now = os.clock()
					local dtF = math.clamp(now - lastFrameTime, 1 / 240, 0.1)
					lastFrameTime = now
					local timeScale = if hasPendingClash and alpha > 0.85
						then GuardianFightMath.TimeScale("Approach", (alpha - 0.85) / 0.15)
						else 1.0
					simElapsed += dtF * timeScale
					local elapsed = now - segStart
					-- Keep character mounted on the egg for the entire surf (do not call ensureCharRestored mid-surf)

					alpha = math.clamp(simElapsed / segDuration, 0, 1)
					local exactIdx = startAlphaIdx + alpha * (#segTraj - startAlphaIdx)
					local i0 = math.floor(exactIdx)
					local i1 = math.min(#segTraj, i0 + 1)
					local frac = exactIdx - i0
					local p0 = segTraj[i0]
					local p1 = segTraj[i1]
					local lanePos = p0.pos:Lerp(p1.pos, frac)
					local dist = if p0.dist and p1.dist then (p0.dist + (p1.dist - p0.dist) * frac) else (res.targetDistance * alpha)

					-- Active Left/Right steering + Clover / Golden Ring pickup detection
					local steerLateralX = lanePos.X + RollFXMath.HookOffset(alpha, hookAmp, hookSign)
					local steerBank = 0
					local ringBoostAlpha = 0
					if surfCourse then
						local steer = surfCourse:Update(dtF, prevSegDist, dist)
						steerLateralX = steer.lateralX
						steerBank = steer.bank
						ringBoostAlpha = steer.ringBoostAlpha
						finalSteerX = steerLateralX
						finalComboCount = steer.combo
						if steer.justGrabbed then
							if luckMeter then
								luckMeter:SetComboMultiplier(steer.luckMult)
							end
							shakeMag = math.max(shakeMag, if steer.justGrabbedRing then 0.65 else 0.25)
							if steer.justGrabbedRing and surfBuddies then
								surfBuddies:RoarAll()
							end
						end
					end
					local beatenMap = if ClientState.Data then ClientState.Data.BeatenGuardians else nil
					local gateImpacts = GuardianPatrolController.UpdateRollProgress(
						prevSegDist,
						dist,
						steerLateralX,
						beatenMap,
						isLowGraphics
					)
					if #gateImpacts > 0 then
						shakeMag = math.max(shakeMag, 0.95)
						bossSmashFovTime = now
						if surfBuddies then
							surfBuddies:RoarAll()
						end
					end
					prevSegDist = dist
					lastSurfDist = dist

					local pos = Vector3.new(steerLateralX, lanePos.Y, lanePos.Z)
					if startAlphaIdx == 1 and elapsed < 0.28 then
						pos = releaseHandPos:Lerp(pos, RollFXMath.Smoothstep(elapsed / 0.28))
					end
					local rot = p0.rotX + (p1.rotX - p0.rotX) * frac
					if luckMeter then
						luckMeter:SetDistance(dist)
					end

					local speed = if prevRollPos then ((pos - prevRollPos).Magnitude / dtF) else ((p1.pos - p0.pos).Magnitude / math.max(0.01, segStepDt))
					prevRollPos = pos
					smoothedSpeed += (speed - smoothedSpeed) * RollFXMath.SmoothAlpha(dtF, 8)
					local sf = math.clamp(RollFXMath.SpeedFactor(smoothedSpeed) + ringBoostAlpha * 0.35, 0, 1)
					sfSmooth += (sf - sfSmooth) * RollFXMath.SmoothAlpha(dtF, 6)
					if windLoop then
						windLoop:SetVolume(math.clamp(smoothedSpeed / 90 + ringBoostAlpha * 0.2, 0.1, 0.8))
						windLoop:SetPitch(math.clamp(smoothedSpeed / 120 + ringBoostAlpha * 0.18, 0, 0.65) + 0.85)
					end

					local groundWorld, slopePitch = SlopeMath.LogicalToWorld(dist, steerLateralX)
					local groundY = groundWorld.Y
					local air = pos.Y - (groundY + 2.2)
					local impact = RollFXMath.StepContact(contactState, air)
					if impact and alpha < 0.96 then
						lastImpact = impact
						lastImpactTime = now
						spawnLandingFX(Vector3.new(pos.X, groundY, pos.Z), 5, zoneColor, impact, slopePitch)
						playRollSound("EggWobble", 0.2 + 0.35 * impact, 0.65 + 0.35 * (1 - impact))
						shakeMag = math.max(shakeMag, impact * 0.55)
					end
					if rollDust then
						rollDust:Update(Vector3.new(pos.X, groundY, pos.Z), if air < 0.8 then (16 + 80 * sfSmooth) else 0)
					end
					if speedLines then
						speedLines:Update(sfSmooth, dtF)
					end

					local curZone = SlopeMath.GetZoneAtDistance(dist)
					if curZone.Key ~= activeZone.Key then
						activeZone = curZone
						zoneColor = activeZone.Color or Color3.new(1, 1, 1)
						if areaBanner then
							areaBanner:SetArea(activeZone)
						end
						if surfMount then
							surfMount:SetZoneColor(zoneColor)
						end
						if eggVisual then
							eggVisual:Destroy()
						end
						eggVisual = spawnZoneEggVisual(activeZone, trailCfg)
						appliedScale = SurfMath.EGG_SURF_SCALE
						setVisualScale(eggVisual, appliedScale)
						emitBurst(pos, {
							Count = 24,
							Color = activeZone.Color,
							Speed = NumberRange.new(8, 18),
							Lifetime = NumberRange.new(0.35, 0.7),
						})
						RollVFX.SpawnShockwave(pos, zoneColor, 24, 0.55)
						if surfBuddies then
							surfBuddies:RoarAll()
						end
						playRollSound("CameraWhoosh", 0.5, 1.1)
						shakeMag = math.max(shakeMag, 0.35)
					end

					local bank = math.clamp(steerBank, -0.55, 0.55)
					local mountElapsed = now - totalSurfStart
					local mountScaleEase = RollFXMath.Smoothstep(mountElapsed / 0.40)
					local baseSurfScale = 0.22 + (SurfMath.EGG_SURF_SCALE - 0.22) * mountScaleEase
					local sc = baseSurfScale * RollFXMath.SquashScale(now - lastImpactTime, lastImpact)
					if eggVisual then
						local wob = RollFXMath.Wobble(elapsed, sfSmooth)
						local noseCF = CFrame.new(pos + Vector3.new(0, -1.55, 0))
							* CFrame.Angles(slopePitch * 0.85, -bank * 0.5, -bank * 0.9 + wob * 0.5)
							* CFrame.new(0, 0.65, -1.65)
						setVisualCFrame(eggVisual, noseCF)
						if math.abs(sc - appliedScale) > 0.003 then
							appliedScale = sc
							setVisualScale(eggVisual, sc)
						end
					end
					if surfMount then
						local justLanded = surfMount:Update(pos, bank, mountElapsed, groundY, slopePitch, sc)
						if justLanded then
							lastImpact = 0.55
							lastImpactTime = now
							spawnLandingFX(Vector3.new(pos.X, groundY, pos.Z), 5, zoneColor, 0.55, slopePitch)
							RollVFX.SpawnGroundRing(Vector3.new(pos.X, groundY, pos.Z), slopePitch, zoneColor, 6.5, 0.4, 0.25)
							playRollSound("EggWobble", 0.35, 0.9)
							playRollSound("BassHit", 0.25, 1.1)
							shakeMag = math.max(shakeMag, 0.25)
						end
					end
					if surfBuddies then
						surfBuddies:Update(pos, now - totalSurfStart, dtF, dist, bank, if cam then cam.CFrame.Position else nil)
					end

					if cam then
						local introAlpha = math.clamp((now - totalSurfStart) / SurfMath.CAMERA_INTRO_DURATION, 0, 1)
						local targetCamPos, targetLook, targetFov = SurfSteerMath.ChaseCamera(pos, slopePitch, bank, sfSmooth, introAlpha)
						if not camPosSmooth or not camLookSmooth or not camFovSmooth then
							camPosSmooth = targetCamPos
							camLookSmooth = targetLook
							camFovSmooth = targetFov
						end
						local camRate = 11.5
						local posAlpha = RollFXMath.SmoothAlpha(dtF, camRate)
						local lookAlpha = RollFXMath.SmoothAlpha(dtF, camRate + 3)
						local fovAlpha = RollFXMath.SmoothAlpha(dtF, 7.0)
						local cp = (camPosSmooth :: Vector3):Lerp(targetCamPos, posAlpha)
						local gap = targetCamPos - cp
						if gap.Magnitude > 16 then
							cp = targetCamPos - gap.Unit * 16
						end
						camPosSmooth = cp
						camLookSmooth = (camLookSmooth :: Vector3):Lerp(targetLook, lookAlpha)

						shakeMag *= math.exp(-dtF * 9)
						local sx = math.noise(now * 38, 1.3) * shakeMag * 0.5
						local sy = math.noise(now * 38, 7.1) * shakeMag * 0.5
						local targetTilt = math.clamp(-bank * 0.11, -0.08, 0.08)
						tiltSmooth += (targetTilt - tiltSmooth) * RollFXMath.SmoothAlpha(dtF, 8)
						local ringFovPunch = ringBoostAlpha * 8.0
						local bossSmashPunch = EggHatchMath.ComputePunchFOV(now - bossSmashFovTime, 5.5, 0.08, 0.42)
						local desiredFov = targetFov + ringFovPunch + bossSmashPunch + EggHatchMath.ComputePunchFOV(now - releasePunchStart, RollFXMath.RELEASE_FOV_PUNCH * 0.45, 0.10, 0.65)
						camFovSmooth = (camFovSmooth :: number) + (desiredFov - (camFovSmooth :: number)) * fovAlpha
						cam.CFrame = CFrame.lookAt(cp, camLookSmooth :: Vector3) * CFrame.Angles(0, 0, tiltSmooth) * CFrame.new(sx, sy, 0)
						cam.FieldOfView = camFovSmooth :: number
					end
					if alpha >= 1 then
						break
					end
					RunService.RenderStepped:Wait()
				end
			end

			-- Disconnect throw-pose loop so MountCharacterOnEgg controls the character for the entire surf
			if animSteppedConn then
				animSteppedConn:Disconnect()
				animSteppedConn = nil
			end
			runTrajectorySegment(traj, duration, 1, activeClash ~= nil)
			while activeClash ~= nil and not skipRequested do
				skipBtn.Visible = false
				if luckMeter and luckMeter.Holder then
					luckMeter.Holder.Visible = false
				end
				if areaBanner and areaBanner.Band then
					areaBanner.Band.Visible = false
				end
				if cineGui then
					cineGui.Enabled = false
				end
				if surfCourse then
					surfCourse:SetVisible(false)
				end
				local gatePos = if #traj > 0 then Vector3.new(finalSteerX, traj[#traj].pos.Y, traj[#traj].pos.Z) else Vector3.new(0, 1450, -65)
				local resolveRes = GuardianFightDirector.Run(
					res.rollId,
					activeClash,
					gatePos,
					eggVisual,
					surfMount,
					surfBuddies,
					cam,
					zoneColor,
					isLowGraphics
				)
				if resolveRes and resolveRes.won and typeof(resolveRes.trajectory) == "table" then
					local wonAreaKey = activeClash.areaKey
					if cineGui then
						cineGui.Enabled = true
					end
					if luckMeter and luckMeter.Holder then
						luckMeter.Holder.Visible = true
					end
					if areaBanner and areaBanner.Band then
						areaBanner.Band.Visible = true
					end
					if typeof(wonAreaKey) == "string" and #wonAreaKey > 0 then
						GuardianPatrolController.TriggerBossKnockback(wonAreaKey, isLowGraphics)
						shakeMag = math.max(shakeMag, 0.95)
						bossSmashFovTime = os.clock()
					end
					RollVFX.SpawnShockwave(gatePos, Color3.fromRGB(120, 255, 130), 30, 0.5)
					playRollSound("BassHit", 0.65, 1.0)
					local prevGateDist = res.targetDistance or lastSurfDist
					traj = resolveRes.trajectory
					res.targetDistance = resolveRes.finalDistance or res.targetDistance
					if surfCourse then
						surfCourse:LoadSegment(
							resolveRes.courseSeed or math.random(1, 2147483640),
							prevGateDist,
							res.targetDistance or prevGateDist,
							finalSteerX
						)
						surfCourse:SetVisible(true)
					end
					if resolveRes.zoneKey then
						res.zoneKey = resolveRes.zoneKey
						res.zoneName = resolveRes.zoneName
					end
					if resolveRes.pet then
						res.pet = resolveRes.pet
					end
					activeClash = resolveRes.nextClash
					skipBtn.Visible = true
					lastFrameTime = os.clock()
					runTrajectorySegment(traj, math.max(0.8, resolveRes.duration or 1.5), 1, activeClash ~= nil)
				else
					activeClash = nil
					alreadyFinalized = true
					if resolveRes and resolveRes.pet then
						res.pet = resolveRes.pet
					end
				end
			end
			if surfCourse then
				finalComboCount = surfCourse:GetCombo()
				finalSteerX = surfCourse:GetLateralX()
				surfCourse:Destroy()
				surfCourse = nil
			end
			if surfMount and not skipRequested and #traj > 0 then
				local finalPt = traj[#traj]
				local landedPos = Vector3.new(finalSteerX, finalPt.pos.Y, finalPt.pos.Z)
				local finalGround, finalPitch = SlopeMath.LogicalToWorld(res.targetDistance or 0, finalSteerX)
				local disStart = os.clock()
				while not skipRequested and (os.clock() - disStart) < SurfMath.DISMOUNT_DURATION do
					local disElapsed = os.clock() - disStart
					surfMount:Update(landedPos, 0, SurfMath.MOUNT_DURATION + 1, finalGround.Y, finalPitch, SurfMath.EGG_SURF_SCALE, disElapsed)
					RunService.RenderStepped:Wait()
				end
			end
			if surfBuddies then
				if skipRequested then
					surfBuddies:Destroy()
				else
					surfBuddies:PoofOut()
				end
				surfBuddies = nil
			end
			if surfMount then
				surfMount:Destroy()
				surfMount = nil
			else
				RollVFX.RestoreCharacterFromEgg(char)
			end

			if rollDust then
				rollDust:Destroy()
				rollDust = nil
			end
			if speedLines then
				speedLines:Destroy()
				speedLines = nil
			end
			if eggVisual then
				setVisualScale(eggVisual, 1)
			end

			if windLoop then
				windLoop:Stop(0.3)
				windLoop = nil
			end
			ClientAudio.StopMusic()

			ensureCharRestored()

			local finalZone = AreasConfig.ByKey[res.zoneKey] or SlopeMath.GetZoneAtDistance(res.targetDistance or 0)
			if luckMeter then
				luckMeter:SetDistance(res.targetDistance or 0)
				luckMeter:Lock()
			end
			if areaBanner and finalZone then
				areaBanner:SetArea(finalZone)
			end
			if finalZone and finalZone.Key ~= activeZone.Key then
				activeZone = finalZone
				if eggVisual then
					eggVisual:Destroy()
				end
				eggVisual = spawnZoneEggVisual(activeZone, trailCfg)
			end

			local finalPos = Vector3.new(0, 1450, -65)
			if #traj > 0 then
				local finalPt = traj[#traj]
				finalPos = Vector3.new(finalSteerX, finalPt.pos.Y, finalPt.pos.Z)
				if eggVisual then
					setVisualCFrame(eggVisual, CFrame.new(finalPos) * CFrame.Angles(-finalPt.rotX, 0, 0))
				end
			end

			if not alreadyFinalized then
				local finishRes = RollFinish:InvokeServer(res.rollId, finalComboCount)
				if not finishRes or not finishRes.ok then
					ClientState.Notify((finishRes and finishRes.error) or "Could not finish roll", Color3.fromRGB(255, 95, 95))
					return
				end
				if finishRes.pet and typeof(finishRes.pet) == "table" then
					res.pet = finishRes.pet
				end
				if finishRes.comboUpgraded == true and (finishRes.comboCount or 0) > 0 then
					ClientState.Notify(
						("CLOVER COMBO x%d UPGRADED YOUR PET!"):format(finishRes.comboCount),
						Color3.fromRGB(125, 255, 140)
					)
				end
			end

			-- Beats 2, 3, and 4: Lightning Escalation -> 3D Silhouette Roulette -> Blackout Slash & Viral Flex Reveal
			if luckMeter then
				luckMeter:FadeOut(0.25)
				luckMeter = nil
			end
			if areaBanner then
				areaBanner:FadeOut(0.25)
				areaBanner = nil
			end
			local handoffEgg = eggVisual
			eggVisual = nil
			local handoffCine = cineGui
			cineGui = nil
			HatchRevealDirector.Run({
				rootGui = rootGui,
				skipBtn = skipBtn,
				cam = cam,
				prevFov = prevFov,
				eggVisual = handoffEgg,
				finalPos = finalPos,
				activeZone = activeZone,
				pet = res.pet,
				zoneName = res.zoneName or activeZone.Name,
				isShortCutscene = isShortCutscene,
				cineGui = handoffCine,
			})
		end)

		if not ok then
			warn("[RollController] Roll error: " .. tostring(err))
			ClientState.Notify("Roll failed", Color3.fromRGB(255, 95, 95))
		end

		if inputConn then
			inputConn:Disconnect()
		end
		skipBtn.Visible = false
		revealFrame.Visible = false
		continueHint.Visible = false
		if sunbeams then
			sunbeams:Destroy()
		end
		if fxGui then
			fxGui:Destroy()
		end
		if cineGui then
			cineGui:Destroy()
		end
		if surfCourse then
			surfCourse:Destroy()
		end
		if rollDust then
			rollDust:Destroy()
		end
		if speedLines then
			speedLines:Destroy()
		end
		if popDim then
			popDim:Destroy(0.4)
		end
		if windLoop then
			windLoop:Stop(0.2)
			windLoop = nil
		end
		if luckMeter then
			luckMeter:Destroy()
		end
		if areaBanner then
			areaBanner:Destroy()
		end
		if surfMount then
			surfMount:Destroy()
			surfMount = nil
		end
		if surfBuddies then
			surfBuddies:Destroy()
			surfBuddies = nil
		end
		GuardianPatrolController.ExitGateBlockMode()
		SafeZoneBuddyController.SetLocalSuppressed(false)
		if eggVisual then
			eggVisual:Destroy()
		end
		if hatchPetVisual then
			hatchPetVisual:Destroy()
		end
		ensureCharRestored()
		if cam then
			cam.CameraType = prevCamType
			cam.FieldOfView = prevFov
		end
		ClientAudio.SetMusicTrack("Music")
		ClientState.SetHudVisible(true)
		requiresExitFromStrip = true
		stripCooldownUntil = os.clock() + 0.8
		isRolling = false
	end

	local function beginAimSession(stripPart: BasePart)
		if isRolling or isAiming then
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

		isAiming = true
		ClientState.SetHudVisible(false)
		ClientAudio.SetMusicTrack("ThrowSequence")

		local animateScript = char:FindFirstChild("Animate") :: LocalScript?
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

		local halfX = math.max(4, stripPart.Size.X * 0.5 - 6)
		local clampedX = math.clamp(hrp.Position.X, -halfX, halfX)
		local standY = stripPart.Position.Y + stripPart.Size.Y * 0.5 + 3.0
		local standPos = Vector3.new(clampedX, standY, stripPart.Position.Z)
		local exitPos = Vector3.new(clampedX, standY + 0.5, stripPart.Position.Z + stripPart.Size.Z * 0.5 + 6.0)
		hrp.CFrame = CFrame.lookAt(standPos, standPos + Vector3.new(0, 0, -1))
		GuardianPatrolController.EnterGateBlockMode(clampedX)

		local rig = getCharRig(char)
		local trailCfg = TrailsConfig.Get(ClientState.Data.EquippedTrail)
		local previewEgg = spawnZoneEggVisual(AreasConfig.Get(1), trailCfg)
		setVisualScale(previewEgg, 0.22)
		setVisualCFrame(previewEgg, CFrame.new(getHandThrowPosition(rig, standPos)))

		local cam = Workspace.CurrentCamera
		local prevCamType = if cam then cam.CameraType else Enum.CameraType.Custom
		local prevFov = if cam then cam.FieldOfView else 70
		if cam then
			cam.CameraType = Enum.CameraType.Scriptable
			cam.CFrame = CFrame.lookAt(
				standPos + Vector3.new(1.8, 2.4, 8.2),
				standPos + Vector3.new(-0.4, 0.2, -32)
			)
		end

		local session: AimSession = {
			char = char,
			rig = rig,
			hrp = hrp,
			humanoid = humanoid,
			animateScript = if animateScript and animateScript:IsA("LocalScript") then animateScript else nil,
			prevAnimateDisabled = prevAnimateDisabled,
			prevAnchored = prevAnchored,
			prevAutoRotate = prevAutoRotate,
			prevPlatformStand = prevPlatformStand,
			prevWalkSpeed = prevWalkSpeed,
			prevCamType = prevCamType,
			prevFov = prevFov,
			standPos = standPos,
			exitPos = exitPos,
			previewEgg = previewEgg,
			aimInputConn = nil,
			diedConn = nil,
		}
		activeAim = session
		session.diedConn = humanoid.Died:Connect(cancelAimSession)

		meterStartTime = os.clock()
		meterVal = 0
		lastMeterStep = -1
		sliderPill.Position = UDim2.fromScale(0.5, 0.93)
		meterPowerLbl.Text = "+0"
		tapCatcher.Visible = true
		meterFrame.Visible = true
		cancelBtn.Visible = true

		session.aimInputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if not isAiming then
				return
			end
			if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.Backspace then
				cancelAimSession()
				return
			end
			if gameProcessed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return then
				executeRoll()
			end
		end)
	end

	tapCatcher.MouseButton1Down:Connect(executeRoll)

	task.spawn(function()
		local ramp = Workspace:WaitForChild("LaunchRamp", 10)
		local strip = if ramp then (ramp:FindFirstChild("RollStrip") or ramp:FindFirstChild("LaunchPad")) else nil
		if not strip or not strip:IsA("BasePart") then
			return
		end
		local halfX = strip.Size.X * 0.5
		local halfZ = strip.Size.Z * 0.5

		RunService.Heartbeat:Connect(function()
			if isRolling or isAiming then
				return
			end
			local localPlayer = Players.LocalPlayer
			local char = if localPlayer then localPlayer.Character else nil
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if not hrp then
				return
			end
			local rel = strip.CFrame:PointToObjectSpace(hrp.Position)
			local onStrip = math.abs(rel.X) <= halfX - 0.5
				and math.abs(rel.Z) <= halfZ - 0.5
				and rel.Y >= -2.5
				and rel.Y <= 12.0
			if not onStrip then
				requiresExitFromStrip = false
				return
			end
			if not requiresExitFromStrip and os.clock() >= stripCooldownUntil then
				beginAimSession(strip)
			end
		end)
	end)
end

return RollController
