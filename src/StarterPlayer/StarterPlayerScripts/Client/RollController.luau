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
local GuardianFightMath = require(Shared:WaitForChild("GuardianFightMath"))
local AreaBanner = require(script.Parent:WaitForChild("AreaBanner"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local LuckMeter = require(script.Parent:WaitForChild("LuckMeter"))
local RollVFX = require(script.Parent:WaitForChild("RollVFX"))
local GuardianFightDirector = require(script.Parent:WaitForChild("GuardianFightDirector"))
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

			-- Cinematic overlay (letterbox bars + speed lines), lives for the whole roll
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
					if windupDur > 0 then
						TweenService:Create(bar, TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
							Position = if isTop then UDim2.new(-0.1, 0, 0, 0) else UDim2.new(-0.1, 0, 1, 0),
						}):Play()
					end
				end
			end

			-- Phase -1: wind-up cutscene (camera sweeps to a low hero angle while the egg charges)
			local chargeHl: Highlight? = nil
			local chargeLight: PointLight? = nil
			local function clearCharge()
				if chargeHl then
					chargeHl:Destroy()
					chargeHl = nil
				end
				if chargeLight then
					chargeLight:Destroy()
					chargeLight = nil
				end
			end
			if windupDur > 0 and cam then
				local chargeColor = activeZone.Color or Color3.fromRGB(255, 230, 150)
				local meterPower = 0.6 + 0.4 * meterVal
				if eggVisual then
					local hl = Instance.new("Highlight")
					hl.Name = "ChargeGlow"
					hl.DepthMode = Enum.HighlightDepthMode.Occluded
					hl.FillColor = Color3.new(1, 1, 1):Lerp(chargeColor, 0.4)
					hl.OutlineColor = chargeColor
					hl.FillTransparency = 1
					hl.OutlineTransparency = 1
					hl.Adornee = eggVisual
					hl.Parent = eggVisual
					chargeHl = hl
					local anchorPart = getAnchorPart(eggVisual)
					if anchorPart then
						local pl = Instance.new("PointLight")
						pl.Color = chargeColor
						pl.Range = 14
						pl.Brightness = 0
						pl.Shadows = false
						pl.Parent = anchorPart
						chargeLight = pl
					end
				end
				playRollSound("CameraWhoosh", 0.45, 0.8)

				local ringTimes = RollFXMath.WINDUP_RING_TIMES
				local ringIdx = 1
				local windupStart = os.clock()
				while true do
					local w = os.clock() - windupStart
					local a = math.clamp(w / windupDur, 0, 1)
					applyCharacterThrowPose(session.rig, 0)
					local camPos, camLook, camFov = RollFXMath.WindupCamera(standPos, a, prevFov)
					cam.CFrame = CFrame.lookAt(camPos, camLook)
					cam.FieldOfView = camFov

					local handPos = getHandThrowPosition(session.rig, standPos)
					if eggVisual then
						local jitter = a * a * 0.14 * meterPower
						local jx = (math.random() - 0.5) * jitter
						local jy = (math.random() - 0.5) * jitter
						setVisualCFrame(eggVisual, CFrame.new(handPos + Vector3.new(jx, jy, 0)))
					end
					if chargeHl then
						chargeHl.FillTransparency = 1 - 0.55 * a * meterPower
						chargeHl.OutlineTransparency = 1 - 0.9 * math.min(1, a * 2)
					end
					if chargeLight then
						chargeLight.Brightness = 7 * a * meterPower
					end
					while ringIdx <= #ringTimes and w >= ringTimes[ringIdx] do
						RollVFX.SpawnChargeRing(handPos, camPos, chargeColor, 0.34, 6.5 + ringIdx * 0.6, 1.3)
						playRollSound("ThrowMeterTick", 0.45, 0.85 + ringIdx * 0.22)
						ringIdx += 1
					end
					if a >= 1 then
						break
					end
					RunService.RenderStepped:Wait()
				end
			end

			-- Phase 0: Play exact Throw animation from Throw Food For Animals until Throw release marker
			local throwStart = os.clock()
			local nextSmashIdx = 1
			local smashTimes = ThrowAnimMath.SMASH_TIMES
			local aimCamPos = standPos + RollFXMath.AIM_OFFSET
			local aimLookAt = standPos + RollFXMath.AIM_LOOK

			animSteppedConn = RunService.Stepped:Connect(function()
				if not charRestored then
					applyCharacterThrowPose(session.rig, math.min(os.clock() - throwStart, animLength))
				end
			end)

			while true do
				local elapsed = os.clock() - throwStart
				applyCharacterThrowPose(session.rig, math.min(elapsed, animLength))

				while nextSmashIdx <= #smashTimes and elapsed >= smashTimes[nextSmashIdx] do
					local smashIdx = nextSmashIdx
					nextSmashIdx += 1
					if smashIdx == 1 then
						playRollSound("CameraWhoosh", 0.4)
					else
						task.delay(0.05, function()
							playRollSound("SpinWhoosh")
						end)
					end
					emitBurst(standPos + Vector3.new(0, -2.5, -1.5), {
						Texture = "rbxasset://textures/particles/smoke_main.dds",
						Count = 10,
						LightEmission = 0,
						Color = Color3.fromRGB(255, 225, 160),
						Speed = NumberRange.new(5, 10),
						Lifetime = NumberRange.new(0.25, 0.5),
					})
				end

				local handPos = getHandThrowPosition(session.rig, standPos)
				if eggVisual then
					setVisualCFrame(eggVisual, CFrame.new(handPos) * CFrame.Angles(-elapsed * 4, 0, 0))
				end
				if chargeLight then
					chargeLight.Brightness = 7 * (0.6 + 0.4 * meterVal)
				end

				if cam then
					if windupDur > 0 then
						local camPos, camLook, camFov = RollFXMath.ThrowOrbitCamera(standPos, math.clamp(elapsed / releaseTime, 0, 1), prevFov)
						cam.CFrame = CFrame.lookAt(camPos, camLook)
						cam.FieldOfView = camFov
					else
						local kick = math.sin(math.clamp(elapsed / releaseTime, 0, 1) * math.pi) * 0.6
						cam.CFrame = CFrame.lookAt(aimCamPos + Vector3.new(0, 0, kick), aimLookAt)
					end
				end

				if elapsed >= releaseTime then
					break
				end
				RunService.RenderStepped:Wait()
			end

			while not rollDone do
				RunService.RenderStepped:Wait()
			end

			local res = rollRes
			if not res or not res.ok then
				ClientState.Notify((res and res.error) or "Could not start roll", Color3.fromRGB(255, 95, 95))
				return
			end

			trailCfg = TrailsConfig.Get(res.trailId or ClientState.Data.EquippedTrail)
			local releaseHandPos = getHandThrowPosition(session.rig, standPos)
			clearCharge()

			-- Release: one beat of hit-stop, then everything fires at once
			if windupDur > 0 then
				local holdStart = os.clock()
				while os.clock() - holdStart < RollFXMath.HITSTOP_DURATION do
					RunService.RenderStepped:Wait()
				end
				playRollSound("BassHit", 0.5, 1.15)
			end
			local releasePunchStart = os.clock()
			playRollSound("ThrowWhoosh")
			playRollSound("CameraWhoosh", 0.55)
			emitBurst(releaseHandPos, {
				Count = 18,
				Color = activeZone.Color,
				Speed = NumberRange.new(8, 16),
				Lifetime = NumberRange.new(0.25, 0.55),
			})
			RollVFX.SpawnShockwave(releaseHandPos, activeZone.Color or Color3.new(1, 1, 1), 10, 0.4)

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
			local shakeMag = 0
			local appliedScale = 0.22
			local zoneColor: Color3 = activeZone.Color or Color3.new(1, 1, 1)
			local isLowGraphics = typeof(ClientState.Data.Settings) == "table" and ClientState.Data.Settings.Graphics == "Low"
			local startMountCF = if session.rig and session.rig.hrp then session.rig.hrp.CFrame else CFrame.new(standPos)
			surfMount = RollVFX.CreateSurfMount(char, startMountCF, zoneColor, isLowGraphics)
			rollDust = RollVFX.CreateRollDust(zoneColor)
			if cineGui then
				speedLines = RollVFX.CreateSpeedLines(cineGui)
			end
			surfBuddies = RollVFX.SpawnSurfBuddies(ClientState.Data and ClientState.Data.EquippedSurfBuddies, zoneColor, isLowGraphics)
			local alreadyFinalized = false
			local activeClash = res.clash
			local totalSurfStart = os.clock()

			local function runTrajectorySegment(segTraj: { any }, segDuration: number, startAlphaIdx: number, hasPendingClash: boolean?)
				local segStart = os.clock()
				local segStepDt = segDuration / math.max(1, #segTraj - startAlphaIdx)
				local alpha = 0
				local simElapsed = 0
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
					local hookX = RollFXMath.HookOffset(alpha, hookAmp, hookSign)
					local pos = lanePos + Vector3.new(hookX, 0, 0)
					if startAlphaIdx == 1 and elapsed < 0.1 then
						pos = releaseHandPos:Lerp(pos, math.clamp(elapsed / 0.1, 0, 1))
					end
					local rot = p0.rotX + (p1.rotX - p0.rotX) * frac
					local dist = if p0.dist and p1.dist then (p0.dist + (p1.dist - p0.dist) * frac) else (res.targetDistance * alpha)
					if luckMeter then
						luckMeter:SetDistance(dist)
					end

					local speed = if prevRollPos then ((pos - prevRollPos).Magnitude / dtF) else ((p1.pos - p0.pos).Magnitude / math.max(0.01, segStepDt))
					prevRollPos = pos
					smoothedSpeed += (speed - smoothedSpeed) * RollFXMath.SmoothAlpha(dtF, 8)
					local sf = RollFXMath.SpeedFactor(smoothedSpeed)
					sfSmooth += (sf - sfSmooth) * RollFXMath.SmoothAlpha(dtF, 6)
					if windLoop then
						windLoop:SetVolume(math.clamp(smoothedSpeed / 90, 0.1, 0.7))
						windLoop:SetPitch(math.clamp(smoothedSpeed / 120, 0, 0.5) + 0.85)
					end

					local groundWorld, slopePitch = SlopeMath.LogicalToWorld(dist, 0)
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

					local hookSlope = RollFXMath.HookSlope(alpha, hookAmp, hookSign)
					local bank = math.clamp(hookSlope * 0.02, -0.3, 0.3)
					local mountElapsed = now - totalSurfStart
					local mountScaleEase = math.clamp(mountElapsed / 0.22, 0, 1)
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
						local bankCam = RollFXMath.HookSlope(alpha, hookAmp, hookSign)
						local camLane = pos - Vector3.new(hookX * 0.6, 0, 0)
						local introAlpha = math.clamp((now - totalSurfStart) / SurfMath.CAMERA_INTRO_DURATION, 0, 1)
						local targetCamPos, targetLook, targetFov = SurfMath.SurfCamera(camLane, bankCam, sfSmooth, introAlpha)
						if not camPosSmooth or not camLookSmooth then
							camPosSmooth = cam.CFrame.Position
							camLookSmooth = aimLookAt
						end
						local settle = RollFXMath.Smoothstep((alpha - 0.85) / 0.15)
						local camRate = 7 + 9 * settle
						local posAlpha = RollFXMath.SmoothAlpha(dtF, camRate)
						local lookAlpha = RollFXMath.SmoothAlpha(dtF, camRate + 4)
						local cp = (camPosSmooth :: Vector3):Lerp(targetCamPos, posAlpha)
						local gap = targetCamPos - cp
						if gap.Magnitude > 20 then
							cp = targetCamPos - gap.Unit * 20
						end
						camPosSmooth = cp
						camLookSmooth = (camLookSmooth :: Vector3):Lerp(targetLook, lookAlpha)

						shakeMag *= math.exp(-dtF * 9)
						local sx = math.noise(now * 38, 1.3) * shakeMag * 0.6
						local sy = math.noise(now * 38, 7.1) * shakeMag * 0.6
						local tilt = math.clamp(-bankCam * 0.0035, -0.08, 0.08)
						cam.CFrame = CFrame.lookAt(cp, camLookSmooth :: Vector3) * CFrame.Angles(0, 0, tilt) * CFrame.new(sx, sy, 0)
						cam.FieldOfView = targetFov + EggHatchMath.ComputePunchFOV(now - releasePunchStart, RollFXMath.RELEASE_FOV_PUNCH * 0.6, 0.05, 0.45)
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
				local gatePos = if #traj > 0 then traj[#traj].pos else Vector3.new(0, 1450, -65)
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
					if luckMeter and luckMeter.Holder then
						luckMeter.Holder.Visible = true
					end
					if areaBanner and areaBanner.Band then
						areaBanner.Band.Visible = true
					end
					RollVFX.SpawnShockwave(gatePos, Color3.fromRGB(120, 255, 130), 30, 0.5)
					playRollSound("BassHit", 0.65, 1.0)
					traj = resolveRes.trajectory
					res.targetDistance = resolveRes.finalDistance or res.targetDistance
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
					local nextStart = math.max(1, math.floor(#traj * 0.45))
					runTrajectorySegment(traj, math.max(0.8, (resolveRes.duration or 2) * 0.55), nextStart, activeClash ~= nil)
				else
					activeClash = nil
					alreadyFinalized = true
					if resolveRes and resolveRes.pet then
						res.pet = resolveRes.pet
					end
				end
			end
			if surfMount and not skipRequested and #traj > 0 then
				local finalPt = traj[#traj]
				local finalGround, finalPitch = SlopeMath.LogicalToWorld(res.targetDistance or 0, 0)
				local disStart = os.clock()
				while not skipRequested and (os.clock() - disStart) < SurfMath.DISMOUNT_DURATION do
					local disElapsed = os.clock() - disStart
					surfMount:Update(finalPt.pos, 0, SurfMath.MOUNT_DURATION + 1, finalGround.Y, finalPitch, SurfMath.EGG_SURF_SCALE, disElapsed)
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

			if cam then
				cam.FieldOfView = prevFov
			end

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
				finalPos = finalPt.pos
				if eggVisual then
					setVisualCFrame(eggVisual, CFrame.new(finalPt.pos) * CFrame.Angles(-finalPt.rotX, 0, 0))
				end
			end

			if not alreadyFinalized then
				local finishRes = RollFinish:InvokeServer(res.rollId)
				if not finishRes or not finishRes.ok then
					ClientState.Notify((finishRes and finishRes.error) or "Could not finish roll", Color3.fromRGB(255, 95, 95))
					return
				end
				if finishRes.pet and typeof(finishRes.pet) == "table" then
					res.pet.autoSold = finishRes.pet.autoSold
					res.pet.autoSellValue = finishRes.pet.autoSellValue
				end
			end

			-- Setup ScreenFX overlay for hatch & reveal
			if luckMeter then
				luckMeter:FadeOut(0.25)
				luckMeter = nil
			end
			if areaBanner then
				areaBanner:FadeOut(0.25)
				areaBanner = nil
			end
			local localPlayer = Players.LocalPlayer
			local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
			local screenFxGui = Instance.new("ScreenGui")
			screenFxGui.Name = "EggHatchFX"
			screenFxGui.IgnoreGuiInset = true
			screenFxGui.ResetOnSpawn = false
			screenFxGui.DisplayOrder = 180
			screenFxGui.Parent = playerGui or rootGui.Parent
			fxGui = screenFxGui
			if cineGui then
				-- keep the cutscene letterbox bars up until the hatch bars have slid in, then drop them
				local handoffGui = cineGui
				cineGui = nil
				task.delay(if isShortCutscene then 0 else 0.6, function()
					if handoffGui.Parent then
						handoffGui:Destroy()
					end
				end)
			end

			local topBar = Instance.new("Frame")
			topBar.Size = UDim2.new(1.2, 0, 0.11, 0)
			topBar.Position = UDim2.new(-0.1, 0, -0.11, 0)
			topBar.BackgroundColor3 = Color3.new(0, 0, 0)
			topBar.BorderSizePixel = 0
			topBar.ZIndex = 3
			topBar.Parent = screenFxGui

			local bottomBar = Instance.new("Frame")
			bottomBar.Size = UDim2.new(1.2, 0, 0.11, 0)
			bottomBar.AnchorPoint = Vector2.new(0, 1)
			bottomBar.Position = UDim2.new(-0.1, 0, 1.11, 0)
			bottomBar.BackgroundColor3 = Color3.new(0, 0, 0)
			bottomBar.BorderSizePixel = 0
			bottomBar.ZIndex = 3
			bottomBar.Parent = screenFxGui

			local zoneStyle = activeZone.EggStyle or {}
			local mainColor = activeZone.Color or Color3.fromRGB(245, 240, 225)
			local accentColor = zoneStyle.Accent or mainColor

			local eggBanner = Instance.new("TextLabel")
			eggBanner.Size = UDim2.fromScale(0.5, 0.065)
			eggBanner.Position = UDim2.fromScale(0.5, 0.16)
			eggBanner.AnchorPoint = Vector2.new(0.5, 0.5)
			eggBanner.BackgroundTransparency = 1
			eggBanner.Font = Enum.Font.GothamBlack
			eggBanner.TextScaled = true
			eggBanner.Text = string.upper(activeZone.Name .. " EGG")
			eggBanner.TextColor3 = mainColor
			eggBanner.ZIndex = 10
			eggBanner.Parent = screenFxGui
			local ebStroke = Instance.new("UIStroke")
			ebStroke.Thickness = 3
			ebStroke.Color = Color3.new(0, 0, 0)
			ebStroke.Parent = eggBanner

			local hatchingLbl = Instance.new("TextLabel")
			hatchingLbl.Size = UDim2.fromScale(0.32, 0.04)
			hatchingLbl.Position = UDim2.fromScale(0.5, 0.215)
			hatchingLbl.AnchorPoint = Vector2.new(0.5, 0.5)
			hatchingLbl.BackgroundTransparency = 1
			hatchingLbl.Font = Enum.Font.GothamBold
			hatchingLbl.TextScaled = true
			hatchingLbl.Text = "HATCHING"
			hatchingLbl.TextColor3 = Color3.new(1, 1, 1)
			hatchingLbl.TextTransparency = 0.1
			hatchingLbl.ZIndex = 10
			hatchingLbl.Parent = screenFxGui

			local function fxFlash(color: Color3, alpha: number, dur: number)
				if not screenFxGui.Parent then
					return
				end
				local f = Instance.new("Frame")
				f.Size = UDim2.fromScale(1, 1)
				f.BackgroundColor3 = color
				f.BackgroundTransparency = 1 - alpha
				f.BorderSizePixel = 0
				f.ZIndex = 9
				f.Parent = screenFxGui
				local tw = TweenService:Create(f, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					BackgroundTransparency = 1,
				})
				tw:Play()
				tw.Completed:Once(function()
					if f.Parent then
						f:Destroy()
					end
				end)
			end

			local function fxRing(color: Color3, dur: number, startSz: number)
				if not screenFxGui.Parent then
					return
				end
				local r = Instance.new("Frame")
				r.AnchorPoint = Vector2.new(0.5, 0.5)
				r.Position = UDim2.fromScale(0.5, 0.5)
				r.Size = UDim2.fromOffset(startSz, startSz)
				r.BackgroundTransparency = 1
				r.ZIndex = 8
				local rc = Instance.new("UICorner")
				rc.CornerRadius = UDim.new(0.5, 0)
				rc.Parent = r
				local rs = Instance.new("UIStroke")
				rs.Color = color
				rs.Thickness = 10
				rs.Transparency = 0.1
				rs.Parent = r
				r.Parent = screenFxGui

				local abs = screenFxGui.AbsoluteSize
				local targetSz = math.max(abs.X, abs.Y, 800) * 1.6
				local twInfo = TweenInfo.new(dur, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
				TweenService:Create(r, twInfo, { Size = UDim2.fromOffset(targetSz, targetSz) }):Play()
				TweenService:Create(rs, twInfo, { Transparency = 1, Thickness = 2 }):Play()
				task.delay(dur + 0.05, function()
					if r.Parent then
						r:Destroy()
					end
				end)
			end

			local shakes: { { intensity: number, duration: number, frequency: number, start: number, seed: number } } = {}
			local function addShake(intensity: number, dur: number, freq: number)
				table.insert(shakes, {
					intensity = intensity,
					duration = dur,
					frequency = freq,
					start = os.clock(),
					seed = math.random() * 50,
				})
			end

			local fovPunchStart = -100
			local fovPunchPeak = 0
			local fovPunchRise = 0.06
			local fovPunchDecay = 0.5
			local function punchFOV(peak: number, rise: number, decay: number)
				fovPunchStart = os.clock()
				fovPunchPeak = peak
				fovPunchRise = rise
				fovPunchDecay = decay
			end

			local function applyCameraEffects(baseCf: CFrame, baseFov: number, handheldWeight: number)
				if not cam then
					return
				end
				local tNow = os.clock()
				local cf = baseCf
				if handheldWeight > 0 then
					local ht = tNow * 0.35
					local rx = math.noise(ht, 11.7) * 0.02 * handheldWeight
					local ry = math.noise(ht + 10, 11.7) * 0.025 * handheldWeight
					local rz = math.noise(ht + 20, 11.7) * 0.008 * handheldWeight
					local px = math.noise(ht * 0.7 + 30, 11.7) * 0.15 * handheldWeight
					local py = math.noise(ht * 0.7 + 40, 11.7) * 0.12 * handheldWeight
					cf = cf * CFrame.new(px, py, 0) * CFrame.Angles(rx, ry, rz)
				end

				local sx, sy, srx, sry, srz = 0, 0, 0, 0, 0
				for i = #shakes, 1, -1 do
					local sh = shakes[i]
					local dt = tNow - sh.start
					if dt >= sh.duration then
						table.remove(shakes, i)
					else
						local remain = 1 - dt / sh.duration
						local mag = sh.intensity * (remain * remain)
						local f = tNow * sh.frequency
						srx += math.noise(f, sh.seed) * 0.06 * mag
						sry += math.noise(f, sh.seed + 5) * 0.06 * mag
						srz += math.noise(f, sh.seed + 9) * 0.04 * mag
						sx += math.noise(f, sh.seed + 13) * 0.5 * mag
						sy += math.noise(f, sh.seed + 17) * 0.5 * mag
					end
				end
				if sx ~= 0 or sy ~= 0 or srx ~= 0 or sry ~= 0 or srz ~= 0 then
					cf = cf * CFrame.new(sx, sy, 0) * CFrame.Angles(srx, sry, srz)
				end

				local fovOff = EggHatchMath.ComputePunchFOV(tNow - fovPunchStart, fovPunchPeak, fovPunchRise, fovPunchDecay)
				cam.CFrame = cf
				cam.FieldOfView = baseFov + fovOff
			end

			if isShortCutscene then
				eggBanner.Visible = false
				hatchingLbl.Visible = false
			else
				-- Show letterbox bars; keep top banner hidden so [1 in X] sits cleanly above the egg
				TweenService:Create(topBar, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
					Position = UDim2.new(-0.1, 0, 0, 0),
				}):Play()
				TweenService:Create(bottomBar, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
					Position = UDim2.new(-0.1, 0, 1, 0),
				}):Play()
				eggBanner.Visible = false
				hatchingLbl.Visible = false
			end

			-- Phase 2: Step-by-step Size & Odds Escalation ("shake -> [1 in X] -> shake -> BIG -> LARGE...")
			local spot = Vector3.new(finalPos.X, finalPos.Y - 2.2, finalPos.Z)
			local baseEggHeight = 5.0
			if eggVisual then
				clearTrails(eggVisual)
				local _, boxSize = getVisualBounds(eggVisual)
				baseEggHeight = math.max(2.5, boxSize.Y)
			end
			local curEggScale = 1
			local curEggHeight = baseEggHeight
			local eggCenter = spot + Vector3.new(0, curEggHeight * 0.5, 0)
			if eggVisual then
				setVisualScale(eggVisual, 1)
				setVisualCFrame(eggVisual, CFrame.new(eggCenter))
			end

			local eggAnchor = if eggVisual then getAnchorPart(eggVisual) else nil
			local hatchLight: PointLight? = nil
			local hatchSparkles: ParticleEmitter? = nil
			local hatchHighlight: Highlight? = nil
			if not isShortCutscene and eggVisual and eggAnchor then
				local pl = Instance.new("PointLight")
				pl.Brightness = 0
				pl.Range = baseEggHeight * 2.5
				pl.Shadows = false
				pl.Color = accentColor
				pl.Parent = eggAnchor
				hatchLight = pl

				local sp = Instance.new("ParticleEmitter")
				sp.Texture = "rbxasset://textures/particles/sparkles_main.dds"
				sp.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.3, baseEggHeight * 0.09),
					NumberSequenceKeypoint.new(1, 0),
				})
				sp.Lifetime = NumberRange.new(0.6, 1.1)
				sp.Speed = NumberRange.new(1, 3)
				sp.SpreadAngle = Vector2.new(180, 180)
				sp.LightEmission = 1
				sp.Rate = 0
				sp.Color = ColorSequence.new(accentColor, Color3.new(1, 1, 1))
				sp.Parent = eggAnchor
				hatchSparkles = sp

				local hl = Instance.new("Highlight")
				hl.DepthMode = Enum.HighlightDepthMode.Occluded
				hl.FillTransparency = 1
				hl.OutlineTransparency = 1
				hl.FillColor = Color3.new(1, 1, 1):Lerp(accentColor, 0.35)
				hl.OutlineColor = accentColor
				hl.Adornee = eggVisual
				hl.Parent = eggVisual
				hatchHighlight = hl
			end

			spawnLandingFX(spot, baseEggHeight, accentColor)

			-- Floating [1 in X] label above the egg and persistent Size label below the egg
			local oddsLabel = Instance.new("TextLabel")
			oddsLabel.Name = "EggOddsLabel"
			oddsLabel.AnchorPoint = Vector2.new(0.5, 1)
			oddsLabel.Size = UDim2.fromScale(0.46, 0.085)
			oddsLabel.Position = UDim2.fromScale(0.5, 0.27)
			oddsLabel.BackgroundTransparency = 1
			oddsLabel.FontFace = UIStyle.Font
			oddsLabel.TextScaled = true
			oddsLabel.TextColor3 = Color3.new(1, 1, 1)
			oddsLabel.Text = ""
			oddsLabel.Visible = false
			oddsLabel.ZIndex = 11
			oddsLabel.Parent = screenFxGui
			local oddsStroke = Instance.new("UIStroke")
			oddsStroke.Thickness = 5
			oddsStroke.Color = UIStyle.Colors.StrokeDark
			oddsStroke.Parent = oddsLabel

			local sizeLabel = Instance.new("TextLabel")
			sizeLabel.Name = "EggSizeLabel"
			sizeLabel.AnchorPoint = Vector2.new(0.5, 0)
			sizeLabel.Size = UDim2.fromScale(0.42, 0.078)
			sizeLabel.Position = UDim2.fromScale(0.5, 0.72)
			sizeLabel.BackgroundTransparency = 1
			sizeLabel.FontFace = UIStyle.Font
			sizeLabel.TextScaled = true
			sizeLabel.TextColor3 = Color3.new(1, 1, 1)
			sizeLabel.Text = ""
			sizeLabel.Visible = false
			sizeLabel.ZIndex = 11
			sizeLabel.Parent = screenFxGui
			local sizeLabelStroke = Instance.new("UIStroke")
			sizeLabelStroke.Thickness = 5
			sizeLabelStroke.Color = UIStyle.Colors.StrokeDark
			sizeLabelStroke.Parent = sizeLabel

			local startCamCf = if cam then cam.CFrame else CFrame.lookAt(eggCenter + Vector3.new(10, 6, 14), eggCenter)
			local camDiff = startCamCf.Position - eggCenter
			local baseCamAngle = math.atan2(camDiff.X, camDiff.Z)

			sunbeams = RollVFX.CreateSunbeams(accentColor)
			if isShortCutscene and sunbeams then
				sunbeams:SetEnabled(false)
			end

			local targetSizeSteps = math.max(0, tonumber(res.pet.sizeSteps) or 0)
			local sizeSchedule = RollFXMath.BuildSizeSchedule(targetSizeSteps)
			local lastBeamTime = os.clock()
			local curBeamColor = accentColor
			local lastEggScreenCenter = Vector2.new(640, 360)
			local lastViewportSize = Vector2.new(1280, 720)

			local function renderEggFrame(progressAlpha: number, wobbleAxis: Vector3, wobbleAngle: number, liftY: number, scaleVal: number, handheld: number)
				local now = os.clock()
				local dt = math.clamp(now - lastBeamTime, 1 / 240, 0.1)
				lastBeamTime = now

				curEggScale = scaleVal
				curEggHeight = baseEggHeight * scaleVal
				eggCenter = spot + Vector3.new(0, curEggHeight * 0.5 + liftY, 0)

				if eggVisual then
					setVisualScale(eggVisual, scaleVal)
					local rotCf = CFrame.fromAxisAngle(wobbleAxis, wobbleAngle)
					setVisualCFrame(eggVisual, CFrame.new(spot + Vector3.new(0, liftY, 0)) * rotCf * CFrame.new(0, curEggHeight * 0.5, 0))
				end

				local camParams = EggHatchMath.ComputeHatchCameraParams(eggCenter, curEggHeight, baseCamAngle, progressAlpha)
				local targetCamCf = CFrame.lookAt(camParams.camPos, camParams.focusPos)
				local blendAlpha = TweenService:GetValue(math.clamp(progressAlpha * 2.4, 0, 1), Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
				local blendedCf = startCamCf:Lerp(targetCamCf, blendAlpha)
				local blendedFov = prevFov + (camParams.fov - prevFov) * blendAlpha
				applyCameraEffects(blendedCf, blendedFov, handheld)

				if cam then
					local vp = cam.ViewportSize
					lastViewportSize = vp
					if sunbeams then
						sunbeams:Update(eggCenter, cam.CFrame.Position, curEggHeight * 3.8, curBeamColor, dt)
					end
					local topPt = cam:WorldToViewportPoint(eggCenter + Vector3.new(0, curEggHeight * 0.62, 0))
					local midPt = cam:WorldToViewportPoint(eggCenter)
					local botPt = cam:WorldToViewportPoint(spot + Vector3.new(0, -0.35, 0))
					lastEggScreenCenter = Vector2.new(midPt.X, midPt.Y)
					if topPt.Z > 0 then
						oddsLabel.Position = UDim2.fromOffset(midPt.X, math.clamp(topPt.Y - 6, 86, vp.Y * 0.58))
					end
					if botPt.Z > 0 then
						sizeLabel.Position = UDim2.fromOffset(midPt.X, math.clamp(botPt.Y + 6, vp.Y * 0.44, vp.Y - 115))
					end
				end
			end

			skipRequested = false
			local hatchExploded = false
			local totalBeats = #sizeSchedule
			local prevScale = 1

			if not isShortCutscene and not skipRequested then
				skipBtn.Visible = true
				for beatIdx, beat in ipairs(sizeSchedule) do
					if skipRequested then
						break
					end
					local beatProgressBase = (beatIdx - 1) / math.max(1, totalBeats)
					local beatProgressSpan = 1 / math.max(1, totalBeats)

					-- 1) Shake before revealing the current/next odds
					local wobbleAxis = CFrame.Angles(0, math.random() * math.pi * 2, 0):VectorToWorldSpace(Vector3.new(1, 0, 0))
					local shakeStart = os.clock()
					local playedMidWobble = false
					playRollSound("EggWobble", 0.7, 0.9 + beat.step * 0.06)
					addShake(0.24 + beat.step * 0.14, math.min(0.45, beat.shakeDur), 20 + beat.step * 2)
					if beat.step >= 2 then
						playRollSound("EggCrack", 0.75, 0.95 + beat.step * 0.04)
						spawnCrackFX(eggCenter, curEggHeight, mainColor, accentColor)
						if eggVisual then
							RollVFX.AddCrackLine(eggVisual, eggCenter, curEggHeight, baseCamAngle, Color3.new(1, 1, 1):Lerp(accentColor, 0.25))
						end
					end

					while not skipRequested do
						local e = os.clock() - shakeStart
						local u = math.clamp(e / beat.shakeDur, 0, 1)
						if not playedMidWobble and u >= 0.52 then
							playedMidWobble = true
							wobbleAxis = CFrame.Angles(0, math.random() * math.pi * 2, 0):VectorToWorldSpace(Vector3.new(1, 0, 0))
							playRollSound("EggWobble", 0.65, 0.95 + beat.step * 0.06)
						end
						local maxAng = math.rad(10 + beat.step * 4.5)
						local wobbleAngle = math.sin(u * math.pi * 4) * maxAng * (1 - 0.35 * u)
						local liftY = math.abs(math.sin(u * math.pi * 2)) * curEggHeight * 0.05
						local prog = beatProgressBase + beatProgressSpan * (u * 0.5)
						if hatchLight then
							hatchLight.Brightness = 0.8 + prog * 4.5
							hatchLight.Range = curEggHeight * (2.2 + prog * 1.8)
						end
						if hatchSparkles then
							hatchSparkles.Rate = 6 + prog * 36
						end
						if hatchHighlight then
							hatchHighlight.OutlineTransparency = math.clamp(1 - prog * 0.9, 0.1, 1)
							hatchHighlight.FillTransparency = math.clamp(1 - prog * 0.4, 0.45, 1)
						end
						renderEggFrame(prog, wobbleAxis, wobbleAngle, liftY, prevScale, 0.4 + prog * 0.4)
						if u >= 1 then
							break
						end
						RunService.RenderStepped:Wait()
					end

					if skipRequested then
						break
					end

					-- 2) Pop: reveal [1 in X] + size up egg + show persistent size + disappearing callout(s)
					local stepOneIn = if beat.step == targetSizeSteps and res.pet.oneIn
						then res.pet.oneIn
						else PetRoll.ComputeOneIn(res.pet.mutation, beat.step)
					local oddsColor = RollFXMath.OddsColor(stepOneIn)
					oddsLabel.Text = RollFXMath.OddsText(stepOneIn)
					oddsLabel.TextColor3 = oddsColor
					oddsLabel.Visible = true
					punchGui(oddsLabel, 0.34, 0.36)

					local nextScale = RollFXMath.EggScaleForStep(beat.step)
					if beat.step == 0 then
						playRollSound("LetterTick", 0.45, 1.05)
					else
						local sizeTitle = PetRoll.SizeTitleForSteps(beat.step) or "BIG"
						local titles = MutationsConfig.Size.Titles
						local cfgEntry = titles[math.min(beat.step, #titles)]
						local sizeColor = RollFXMath.SizeTitleColor(beat.step, if cfgEntry then cfgEntry.Color else nil)
						curBeamColor = sizeColor

						sizeLabel.Text = sizeTitle
						sizeLabel.TextColor3 = Color3.new(1, 1, 1)
						local oldSizeGrad = sizeLabel:FindFirstChildOfClass("UIGradient")
						if oldSizeGrad then
							oldSizeGrad:Destroy()
						end
						local sGrad = Instance.new("UIGradient")
						sGrad.Color = ColorSequence.new(Color3.new(1, 1, 1), sizeColor)
						sGrad.Rotation = 90
						sGrad.Parent = sizeLabel
						sizeLabel.Visible = true
						punchGui(sizeLabel, 0.42, 0.4)

						RollVFX.SpawnSizeBurst(eggCenter, spot, baseEggHeight * nextScale, sizeColor, beat.step)
						addShake(0.32 + beat.step * 0.14, 0.32, 20)
						punchFOV(4 + math.min(beat.step, 5) * 1.6, 0.05, 0.35)
						playRollSound("LevelUp", 0.65, 0.92 + math.min(beat.step, 8) * 0.08)
						if beat.step >= 2 then
							playRollSound("CoinBurst", 0.45, 1.0 + math.min(beat.step, 5) * 0.05)
						end

						for callIdx = 1, beat.calloutCount do
							task.delay((callIdx - 1) * 0.07, function()
								if screenFxGui.Parent and not hatchExploded and not skipRequested then
									RollVFX.SpawnFloatingCallout(screenFxGui, lastEggScreenCenter, lastViewportSize, sizeTitle .. "!", sizeColor, callIdx)
								end
							end)
						end
					end

					local holdStart = os.clock()
					while not skipRequested do
						local e = os.clock() - holdStart
						local u = math.clamp(e / beat.holdDur, 0, 1)
						local growT = math.clamp(e / 0.28, 0, 1)
						local stepScale = prevScale + (nextScale - prevScale) * EggHatchMath.BackOut(growT)
						local hopY = if beat.step >= 1 and growT < 1 then math.sin(growT * math.pi) * baseEggHeight * 0.1 else 0
						local prog = beatProgressBase + beatProgressSpan * (0.5 + 0.5 * u)
						renderEggFrame(prog, Vector3.new(0, 0, 1), 0, hopY, stepScale, 0.35)
						if u >= 1 then
							break
						end
						RunService.RenderStepped:Wait()
					end
					prevScale = nextScale
				end

				-- 3) Final tense tremor right before the egg hatches
				if not skipRequested then
					playRollSound("EggRiser", 0.7, 1.05, 1.1)
					if eggVisual then
						RollVFX.AddCrackLine(eggVisual, eggCenter, curEggHeight, baseCamAngle, Color3.new(1, 1, 1))
					end
					local finalStart = os.clock()
					local finalDur = 0.65
					while not skipRequested do
						local e = os.clock() - finalStart
						local u = math.clamp(e / finalDur, 0, 1)
						local sx = math.sin(e * 7)
						local sz = math.cos(e * 7)
						local mag = math.max(1e-4, math.sqrt(sx * sx + sz * sz))
						local axis = Vector3.new(sx / mag, 0, sz / mag)
						local wobbleAngle = math.sin(e * 55) * math.rad(4 + u * 11)
						local liftY = u * curEggHeight * 0.08
						if hatchLight then
							hatchLight.Brightness = 5 + u * 5
						end
						if hatchSparkles then
							hatchSparkles.Rate = 45 + u * 45
						end
						if hatchHighlight then
							hatchHighlight.FillTransparency = 0.6 - u * 0.45
							hatchHighlight.OutlineTransparency = 0.1
						end
						renderEggFrame(0.95 + 0.05 * u, axis, wobbleAngle, liftY, prevScale, 0.6 + u * 1.1)
						if u >= 1 then
							break
						end
						RunService.RenderStepped:Wait()
					end
				end
			end

			oddsLabel.Visible = false
			sizeLabel.Visible = false
			local eggHeight = curEggHeight
			skipBtn.Visible = false

			-- Phase 3: Egg Explosion & Pet Spawning from Egg
			local rar = RarityConfig.Get(res.pet.rarity)
			local popTier = RollFXMath.PopTier(RarityConfig.IndexOf(res.pet.rarity), res.pet.isLuckyCatch == true)
			local popCamPos = if cam then cam.CFrame.Position else (spot + Vector3.new(0, 5, 16))

			-- one beat of hit-stop right before the shell goes, so the pop lands harder
			if not isShortCutscene and not skipRequested then
				local holdStart = os.clock()
				while os.clock() - holdStart < RollFXMath.HITSTOP_DURATION do
					RunService.RenderStepped:Wait()
				end
			end

			if eggVisual then
				eggVisual:Destroy()
				eggVisual = nil
			end

			hatchExploded = true
			spawnExplodeFX(eggCenter, spot, eggHeight, mainColor, accentColor, popTier, rar.Color, popCamPos, nil)
			playRollSound("EggBurst")
			do
				local cutAssets = ReplicatedStorage:FindFirstChild("CutsceneAssets")
				if cutAssets then
					local halfA = cutAssets:FindFirstChild("HalfA")
					local halfB = cutAssets:FindFirstChild("HalfB")
					if halfA and halfA:IsA("BasePart") and halfB and halfB:IsA("BasePart") then
						for idx, srcHalf in ipairs({ halfA, halfB }) do
							local dir = if idx == 1 then -1 else 1
							local clone = srcHalf:Clone()
							clone.Anchored = true
							clone.CanCollide = false
							clone.CanQuery = false
							clone.CanTouch = false
							clone.Color = mainColor
							clone.CFrame = CFrame.new(eggCenter)
							clone.Parent = Workspace
							local goalCF = CFrame.new(eggCenter + Vector3.new(dir * eggHeight * 1.35, eggHeight * 0.45, 0))
								* CFrame.Angles(0, 0, dir * math.rad(55))
							TweenService:Create(clone, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
								CFrame = goalCF,
								Transparency = 1,
							}):Play()
							task.delay(0.6, function()
								if clone.Parent then
									clone:Destroy()
								end
							end)
						end
					end
					if popTier >= 2 then
						local boom = cutAssets:FindFirstChild("BoomSound")
						if boom and boom:IsA("Sound") then
							local s = boom:Clone()
							s.Volume = 0.65
							s.Parent = SoundService
							s:Play()
							task.delay(3, function()
								if s.Parent then
									s:Destroy()
								end
							end)
						end
					end
				end
			end
			fxFlash(Color3.new(1, 1, 1), 0.92, 0.8)
			fxRing(accentColor, 0.8, 60)
			task.delay(0.12, function()
				fxRing(if popTier >= 2 then rar.Color else Color3.new(1, 1, 1), 0.9, 40)
			end)
			addShake(1.0 + 0.25 * popTier, 0.7, 16)
			punchFOV(10 + 2 * popTier, 0.05, 0.6)
			if popTier >= 4 and not isShortCutscene then
				-- top tier only: dim the world so the reveal owns the screen
				popDim = RollVFX.CreateWorldDim(1)
			end

			if not isShortCutscene then
				TweenService:Create(topBar, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
					Position = UDim2.new(-0.1, 0, -0.11, 0),
				}):Play()
				TweenService:Create(bottomBar, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
					Position = UDim2.new(-0.1, 0, 1.11, 0),
				}):Play()
			end
			eggBanner.Visible = false
			hatchingLbl.Visible = false

			local camWorldPos = popCamPos
			local petVisual, petTargetScale, petBottomOffset, petBoxSize = spawnHatchAnimal(res.pet, spot, camWorldPos, rar.Color)
			hatchPetVisual = petVisual

			local petBasePivot = petVisual:GetPivot()
			local petLook = petBasePivot.LookVector
			local petBoxCenter = spot + Vector3.new(0, petBoxSize.Y * 0.5, 0)
			local explodeCamCf = if cam then cam.CFrame else CFrame.lookAt(camWorldPos, eggCenter)
			local explodeFov = if cam then cam.FieldOfView else 55
			if sunbeams then
				sunbeams:SetEnabled(true)
			end

			-- Setup floating Pet Reveal UI (Name + Rarity above, +$/s + Final Size below, CLICK TO CONTINUE)
			local fillIn = EggHatchMath.MakeLetterReveal(string.upper(res.pet.name))
			hatchTitle.Text = fillIn(0) or "?????"
			hatchTitle.TextColor3 = Color3.new(1, 1, 1)
			local oldGrad = hatchTitle:FindFirstChildOfClass("UIGradient")
			if oldGrad then
				oldGrad:Destroy()
			end

			local mutText = if res.pet.mutation ~= "None" then ("[%s] "):format(string.upper(res.pet.mutation)) else ""
			local oddsSub = if (res.pet.oneIn or 1) >= 10 then ("  •  " .. RollFXMath.OddsText(res.pet.oneIn)) else ""
			hatchMut.Text = mutText .. res.pet.rarity .. oddsSub
			hatchMut.TextColor3 = rar.Color
			hatchMut.Visible = false

			local autoSoldSuffix = if res.pet.autoSold then ("  •  AUTO-SOLD +$" .. NumberFormat.Format(res.pet.autoSellValue or 0)) else ""
			hatchBody.Text = ("+$%s/s%s"):format(NumberFormat.Format(res.pet.finalIncome), autoSoldSuffix)
			hatchBody.Visible = false

			local finalSizeName = if targetSizeSteps > 0 then (res.pet.sizeTitle or PetRoll.SizeTitleForSteps(targetSizeSteps)) else nil
			local oldPetSizeGrad = hatchSizeLbl:FindFirstChildOfClass("UIGradient")
			if oldPetSizeGrad then
				oldPetSizeGrad:Destroy()
			end
			if finalSizeName and finalSizeName ~= "" then
				local titles = MutationsConfig.Size.Titles
				local cfgEntry = titles[math.min(targetSizeSteps, #titles)]
				local finalSizeColor = RollFXMath.SizeTitleColor(targetSizeSteps, if cfgEntry then cfgEntry.Color else nil)
				hatchSizeLbl.Text = string.upper(finalSizeName)
				hatchSizeLbl.TextColor3 = Color3.new(1, 1, 1)
				local sGrad = Instance.new("UIGradient")
				sGrad.Color = ColorSequence.new(Color3.new(1, 1, 1), finalSizeColor)
				sGrad.Rotation = 90
				sGrad.Parent = hatchSizeLbl
				hatchSizeLbl.Visible = false
			else
				hatchSizeLbl.Text = res.zoneName
				hatchSizeLbl.TextColor3 = Color3.fromRGB(220, 232, 255)
				hatchSizeLbl.Visible = false
			end

			revealFrame.Visible = true
			punchGui(hatchTitle, 0.3, 0.4)

			-- Allow click/tap to continue after skip delay
			local revealTapped = false
			local revealStart = os.clock()
			local lastRevealBeam = revealStart
			local lockedIn = false
			local prevRevealText = hatchTitle.Text
			inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
				if gameProcessed then
					return
				end
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					if os.clock() - revealStart >= EggHatchMath.DEFAULT_SKIP_DELAY then
						revealTapped = true
					end
				end
			end)

			local lockInTime = 0.85
			local totalRevealDuration = if isShortCutscene then 2.2 else (lockInTime + EggHatchMath.DEFAULT_SHOW_TIME)
			while not revealTapped do
				local now = os.clock()
				local t = now - revealStart
				local dt = math.clamp(now - lastRevealBeam, 1 / 240, 0.1)
				lastRevealBeam = now

				-- Pet pop-out scale + hop + gentle showcase breathing
				local popScale, hopY = EggHatchMath.ComputePetPopScale(t, EggHatchMath.PET_POP_DURATION)
				petVisual:ScaleTo(math.max(0.01, petTargetScale * popScale))
				local bob = if t > EggHatchMath.PET_POP_DURATION then math.sin((t - EggHatchMath.PET_POP_DURATION) * 3.2) * 0.14 else 0
				petVisual:PivotTo(petBasePivot + Vector3.new(0, hopY + bob, 0))

				-- Letter-by-letter mystery reveal over lockInTime, then lock in
				if not lockedIn then
					if not isShortCutscene then
						local fillProg = math.clamp(t / lockInTime, 0, 1)
						local nextText = fillIn(fillProg)
						if nextText and nextText ~= prevRevealText then
							prevRevealText = nextText
							hatchTitle.Text = nextText
							playRollSound("LetterTick", 0.22, 1 + fillProg * 0.5)
						end
					end
					if isShortCutscene or t >= lockInTime then
						lockedIn = true
						hatchTitle.Text = string.upper(res.pet.name)
						hatchTitle.TextColor3 = Color3.new(1, 1, 1)
						local grad = Instance.new("UIGradient")
						grad.Color = rar.Gradient
						grad.Rotation = 90
						grad.Parent = hatchTitle
						hatchMut.Visible = true
						hatchBody.Visible = true
						hatchSizeLbl.Visible = true
						continueHint.Visible = true
						punchGui(hatchTitle, 0.35, 0.55)
						punchGui(hatchMut, 0.25, 0.4)
						punchGui(hatchBody, 0.3, 0.45)
						punchGui(hatchSizeLbl, 0.35, 0.5)

						fxFlash(rar.Color, 0.35, 0.6)
						fxRing(rar.Color, 0.8, 60)
						punchFOV(8, 0.06, 0.5)
						playRollSound("BassHit")
						playRollSound("CoinBurst")
						playRollSound("RewardShine")
						if res.pet.isLuckyCatch or rar.Glow then
							playRollSound("RareReveal")
							task.delay(0.1, function()
								playRollSound("LevelUp", 0.6, 1.15)
							end)
						else
							playRollSound("Reveal")
						end
						if res.pet.autoSold then
							ClientState.Notify("Auto-sold for $" .. NumberFormat.Format(res.pet.autoSellValue or 0), UIStyle.Colors.MoneyText)
						end
						RollVFX.SpawnGroundRing(spot, 0, rar.Color, math.max(6, petBoxSize.Magnitude * 1.4), 0.9, 0.2)
						if popTier >= 2 then
							RollVFX.SpawnConfetti(petBoxCenter + Vector3.new(0, petBoxSize.Y * 0.4, 0), rar.Color, accentColor, 18 * popTier)
						end
						emitBurst(petBoxCenter, {
							Count = 70,
							Color = rar.Color,
							Speed = NumberRange.new(10, 22),
							Size = NumberSequence.new({
								NumberSequenceKeypoint.new(0, 0),
								NumberSequenceKeypoint.new(0.2, math.clamp(petBoxSize.Magnitude * 0.1, 0.8, 4.5)),
								NumberSequenceKeypoint.new(1, 0),
							}),
						})
					end
				end

				if cam then
					local vp = cam.ViewportSize
					local camParams = EggHatchMath.ComputeRevealCameraParams(
						petLook.X,
						petLook.Z,
						petBoxCenter,
						petBoxSize,
						vp.X,
						vp.Y,
						t
					)
					local targetCf = CFrame.lookAt(camParams.camPos, camParams.focusPos)
					local blend = TweenService:GetValue(math.clamp(t / 1.1, 0, 1), Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
					local curCf = explodeCamCf:Lerp(targetCf, blend)
					local curFov = explodeFov + (camParams.fov - explodeFov) * blend
					applyCameraEffects(curCf, curFov, 0.4)
					if sunbeams then
						sunbeams:Update(petBoxCenter, cam.CFrame.Position, math.max(12, petBoxSize.Magnitude * 2.8), rar.Color, dt)
					end
				end

				if t >= totalRevealDuration then
					break
				end
				RunService.RenderStepped:Wait()
			end
			local _ = petBottomOffset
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
