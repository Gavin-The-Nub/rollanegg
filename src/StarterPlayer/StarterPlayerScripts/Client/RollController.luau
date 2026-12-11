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
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local EggHatchMath = require(Shared:WaitForChild("EggHatchMath"))
local RollMeterMath = require(Shared:WaitForChild("RollMeterMath"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local ThrowAnimMath = require(Shared:WaitForChild("ThrowAnimMath"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local RollStart = Remotes:WaitForChild("Roll_Start") :: RemoteFunction
local RollFinish = Remotes:WaitForChild("Roll_Finish") :: RemoteFunction

local RollController = {}
local isRolling = false
local isAiming = false

local function playRollSound(name: string, volumeOverride: number?, pitchOverride: number?)
	ClientAudio.PlaySound(name, volumeOverride, pitchOverride)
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
				if zone.Index >= 3 and desc.Name ~= "Band" then
					desc.Color = desc.Color:Lerp(zone.Color, 0.55)
				elseif desc.Name == "Band" or desc.Name == "Spot" then
					desc.Color = accent
				end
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

local function emitBurst(pos: Vector3, opts: {
	Texture: string?,
	Color: any?,
	Size: NumberSequence?,
	Transparency: NumberSequence?,
	Lifetime: NumberRange?,
	Speed: NumberRange?,
	Spread: Vector2?,
	Acceleration: Vector3?,
	LightEmission: number?,
	Count: number?,
})
	local part = Instance.new("Part")
	part.Name = "HatchBurst"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, 1)
	part.Position = pos
	part.Parent = Workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = opts.Texture or "rbxasset://textures/particles/sparkles_main.dds"
	if typeof(opts.Color) == "ColorSequence" then
		emitter.Color = opts.Color
	else
		emitter.Color = ColorSequence.new(opts.Color or Color3.new(1, 1, 1))
	end
	emitter.Size = opts.Size or NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.2, 1.2),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = opts.Transparency or NumberSequence.new(0.1)
	emitter.Lifetime = opts.Lifetime or NumberRange.new(0.6, 1.2)
	emitter.Speed = opts.Speed or NumberRange.new(8, 16)
	emitter.SpreadAngle = opts.Spread or Vector2.new(180, 180)
	emitter.Acceleration = opts.Acceleration or Vector3.new(0, 0, 0)
	emitter.LightEmission = if opts.LightEmission ~= nil then opts.LightEmission else 1
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-120, 120)
	emitter.Rate = 0
	emitter.Parent = part
	emitter:Emit(opts.Count or 30)

	task.delay(3, function()
		if part.Parent then
			part:Destroy()
		end
	end)
end

local function spawnShard(pos: Vector3, eggHeight: number, mainColor: Color3, accentColor: Color3, speed: number, lifetime: number)
	local sz = eggHeight * (0.08 + math.random() * 0.07)
	local part = Instance.new("Part")
	part.Name = "EggShard"
	part.Size = Vector3.new(sz, sz * 0.35, sz * (0.7 + math.random() * 0.5))
	part.Material = Enum.Material.SmoothPlastic
	part.Color = mainColor:Lerp(accentColor, math.random() * 0.65)
	part.CanCollide = true
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = CFrame.new(pos) * CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
	part.Parent = Workspace

	local dir = Vector3.new(math.random() - 0.5, 0.6 + math.random() * 0.8, math.random() - 0.5)
	if dir.Magnitude > 1e-4 then
		part.AssemblyLinearVelocity = dir.Unit * speed
	end
	part.AssemblyAngularVelocity = Vector3.new(math.random(-20, 20), math.random(-20, 20), math.random(-20, 20))

	task.delay(lifetime, function()
		if part.Parent then
			TweenService:Create(part, TweenInfo.new(0.5), {
				Transparency = 1,
				Size = part.Size * 0.3,
			}):Play()
			task.delay(0.55, function()
				if part.Parent then
					part:Destroy()
				end
			end)
		end
	end)
end

local function spawnLandingFX(spot: Vector3, eggHeight: number, glowColor: Color3)
	emitBurst(spot + Vector3.new(0, 0.3, 0), {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Count = 16,
		LightEmission = 0,
		Color = Color3.fromRGB(235, 230, 220),
		Speed = NumberRange.new(6, 12),
		Spread = Vector2.new(10, 180),
		Lifetime = NumberRange.new(0.5, 0.9),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(1, 3),
		}),
	})

	local ring = Instance.new("Part")
	ring.Name = "EggLandRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Material = Enum.Material.Neon
	ring.Color = glowColor
	ring.Transparency = 0.3
	ring.Size = Vector3.new(0.15, 1, 1)
	ring.CFrame = CFrame.new(spot + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
	ring.Parent = Workspace
	TweenService:Create(ring, TweenInfo.new(0.6, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.15, eggHeight * 3, eggHeight * 3),
	}):Play()
	task.delay(0.7, function()
		if ring.Parent then
			ring:Destroy()
		end
	end)
end

local function spawnCrackFX(center: Vector3, eggHeight: number, mainColor: Color3, accentColor: Color3)
	local crackPos = center + Vector3.new(0, eggHeight * 0.1, 0)
	for _ = 1, 2 do
		local off = Vector3.new(
			(math.random() - 0.5) * eggHeight * 0.4,
			eggHeight * 0.2,
			(math.random() - 0.5) * eggHeight * 0.4
		)
		spawnShard(crackPos + off, eggHeight, mainColor, accentColor, 10 + math.random() * 6, 1.2)
	end
	emitBurst(crackPos, {
		Count = 10,
		Color = accentColor,
		Speed = NumberRange.new(4, 9),
		Lifetime = NumberRange.new(0.4, 0.8),
	})
end

local function spawnExplodeFX(center: Vector3, spot: Vector3, eggHeight: number, mainColor: Color3, accentColor: Color3)
	for _ = 1, 16 do
		local off = Vector3.new(
			(math.random() - 0.5) * eggHeight * 0.5,
			(math.random() - 0.3) * eggHeight * 0.5,
			(math.random() - 0.5) * eggHeight * 0.5
		)
		spawnShard(center + off, eggHeight, mainColor, accentColor, 18 + math.random() * 16, 1.6 + math.random() * 0.6)
	end

	emitBurst(center, {
		Count = 70,
		Color = ColorSequence.new(accentColor, Color3.new(1, 1, 1)),
		Speed = NumberRange.new(14, 30),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.15, 1.8),
			NumberSequenceKeypoint.new(1, 0),
		}),
	})
	emitBurst(center, {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Count = 20,
		LightEmission = 0.3,
		Color = Color3.fromRGB(255, 250, 240),
		Speed = NumberRange.new(6, 14),
		Lifetime = NumberRange.new(0.7, 1.3),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 2),
			NumberSequenceKeypoint.new(1, 6),
		}),
	})

	local flashBall = Instance.new("Part")
	flashBall.Name = "EggExplodeFlash"
	flashBall.Shape = Enum.PartType.Ball
	flashBall.Anchored = true
	flashBall.CanCollide = false
	flashBall.CanQuery = false
	flashBall.CanTouch = false
	flashBall.Material = Enum.Material.Neon
	flashBall.Color = Color3.new(1, 1, 1):Lerp(accentColor, 0.3)
	flashBall.Size = Vector3.new(1, 1, 1) * eggHeight
	flashBall.Position = center
	flashBall.Parent = Workspace
	TweenService:Create(flashBall, TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(1, 1, 1) * eggHeight * 3.2,
	}):Play()

	local shockRing = Instance.new("Part")
	shockRing.Name = "EggExplodeRing"
	shockRing.Shape = Enum.PartType.Cylinder
	shockRing.Anchored = true
	shockRing.CanCollide = false
	shockRing.CanQuery = false
	shockRing.CanTouch = false
	shockRing.Material = Enum.Material.Neon
	shockRing.Color = accentColor
	shockRing.Transparency = 0.1
	shockRing.Size = Vector3.new(0.2, eggHeight, eggHeight)
	shockRing.CFrame = CFrame.new(spot + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
	shockRing.Parent = Workspace
	TweenService:Create(shockRing, TweenInfo.new(0.8, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.2, eggHeight * 8, eggHeight * 8),
	}):Play()

	local pointLight = Instance.new("PointLight")
	pointLight.Color = accentColor
	pointLight.Range = eggHeight * 6
	pointLight.Brightness = 10
	pointLight.Parent = flashBall
	TweenService:Create(pointLight, TweenInfo.new(1, Enum.EasingStyle.Quad), {
		Brightness = 0,
	}):Play()

	task.delay(1.2, function()
		if flashBall.Parent then
			flashBall:Destroy()
		end
		if shockRing.Parent then
			shockRing:Destroy()
		end
	end)
end

local function spawnHatchAnimal(pet: any, spot: Vector3, faceTowards: Vector3, rarityColor: Color3): (Model, number, number, Vector3)
	local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
	local modelName = pet and pet.modelName
	local tpl = if animalsFolder and typeof(modelName) == "string" then animalsFolder:FindFirstChild(modelName) else nil

	local model: Model
	if tpl and tpl:IsA("Model") then
		model = tpl:Clone()
		model.Name = "HatchRevealPet"
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = false
				desc.CanTouch = false
			elseif desc:IsA("AnimationController") then
				desc:Destroy()
			end
		end
		local _, sz = model:GetBoundingBox()
		local maxDim = math.max(sz.X, sz.Y, sz.Z)
		local sizeScale = math.max(1, (pet and pet.size) or 1)
		local visualSize = 5.2 * (1 + math.min(math.log(sizeScale) / math.log(1.5), 6) * 0.22)
		if maxDim > 0.05 then
			model:ScaleTo(model:GetScale() * (visualSize / maxDim))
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

	-- Hatch Reveal Banner (styled like RevealCard)
	local hatchCard = Instance.new("Frame")
	hatchCard.Size = UDim2.fromOffset(450, 156)
	hatchCard.Position = UDim2.new(0.5, 0, 0.88, 0)
	hatchCard.AnchorPoint = Vector2.new(0.5, 1)
	hatchCard.BackgroundColor3 = Color3.new(1, 1, 1)
	hatchCard.BackgroundTransparency = 0.14
	hatchCard.ZIndex = 20
	hatchCard.Visible = false
	hatchCard.Parent = rootGui
	UIStyle.Corner(hatchCard, 18)
	local hStroke = UIStyle.Stroke(hatchCard, 4, Color3.new(1, 1, 1))
	UIStyle.Gradient(hatchCard, UIStyle.Colors.PanelA, UIStyle.Colors.PanelB, 90)

	local hatchMut = Instance.new("TextLabel")
	hatchMut.Size = UDim2.fromScale(0.92, 0.18)
	hatchMut.Position = UDim2.fromScale(0.04, 0.06)
	hatchMut.BackgroundTransparency = 1
	hatchMut.FontFace = UIStyle.Font
	hatchMut.TextScaled = true
	hatchMut.TextColor3 = Color3.fromRGB(255, 220, 95)
	hatchMut.ZIndex = 21
	hatchMut.Parent = hatchCard
	UIStyle.Stroke(hatchMut, 2.5)

	local hatchTitle = Instance.new("TextLabel")
	hatchTitle.Size = UDim2.fromScale(0.92, 0.34)
	hatchTitle.Position = UDim2.fromScale(0.04, 0.24)
	hatchTitle.BackgroundTransparency = 1
	hatchTitle.FontFace = UIStyle.Font
	hatchTitle.TextScaled = true
	hatchTitle.ZIndex = 21
	hatchTitle.Parent = hatchCard
	local hatchTitleStroke = Instance.new("UIStroke")
	hatchTitleStroke.Thickness = 3.5
	hatchTitleStroke.Color = UIStyle.Colors.StrokeDark
	hatchTitleStroke.Parent = hatchTitle

	local hatchBody = Instance.new("TextLabel")
	hatchBody.Size = UDim2.fromScale(0.92, 0.36)
	hatchBody.Position = UDim2.fromScale(0.04, 0.60)
	hatchBody.BackgroundTransparency = 1
	hatchBody.FontFace = UIStyle.Font
	hatchBody.TextColor3 = UIStyle.Colors.MoneyText
	hatchBody.TextScaled = true
	hatchBody.TextWrapped = true
	hatchBody.ZIndex = 21
	hatchBody.Parent = hatchCard
	local bodyStroke = Instance.new("UIStroke")
	bodyStroke.Thickness = 2.5
	bodyStroke.Color = UIStyle.Colors.StrokeDark
	bodyStroke.Parent = hatchBody

	local continueHint = UIStyle.Text({
		Parent = rootGui,
		Text = "Click or tap to continue",
		Size = UDim2.fromOffset(270, 28),
		Position = UDim2.new(0.5, 0, 0.96, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 2.5,
		ZIndex = 22,
	})
	continueHint.TextTransparency = 0.2
	continueHint.Visible = false

	local meterVal = 0.5
	local meterStartTime = 0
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
		ClientState.Notify(("%s  +%d Power"):format(rating.Text, bonus), rating.Color)

		local eggVisual: Instance? = session.previewEgg
		local hatchPetVisual: Model? = nil
		local fxGui: ScreenGui? = nil
		local rollZoneBanner: TextLabel? = nil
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

			local musicFolder = ReplicatedStorage:FindFirstChild("Music")
			local throwSfx = if musicFolder then musicFolder:FindFirstChild("ThrowSequence") else nil
			local sfxMult = ClientAudio.GetSoundsMultiplier()
			if throwSfx and throwSfx:IsA("Sound") and sfxMult > 0 then
				throwSfx.Volume = 0.45 * sfxMult
				throwSfx:Play()
			end

			local trailCfg = TrailsConfig.Get(ClientState.Data.EquippedTrail)
			local activeZone = AreasConfig.Get(1)
			if not eggVisual or not eggVisual.Parent then
				eggVisual = spawnZoneEggVisual(activeZone, trailCfg)
			end

			-- Phase 0: Play exact Throw animation from Throw Food For Animals until Throw release marker
			local throwStart = os.clock()
			local releaseTime = ThrowAnimMath.THROW_RELEASE_TIME
			local animLength = ThrowAnimMath.THROW_LENGTH
			local nextSmashIdx = 1
			local smashTimes = ThrowAnimMath.SMASH_TIMES
			local aimCamPos = session.standPos + Vector3.new(1.8, 2.4, 8.2)
			local aimLookAt = session.standPos + Vector3.new(-0.4, 0.2, -32)

			animSteppedConn = RunService.Stepped:Connect(function()
				if not charRestored then
					applyCharacterThrowPose(session.rig, math.min(os.clock() - throwStart, animLength))
				end
			end)

			while true do
				local elapsed = os.clock() - throwStart
				applyCharacterThrowPose(session.rig, math.min(elapsed, animLength))

				while nextSmashIdx <= #smashTimes and elapsed >= smashTimes[nextSmashIdx] do
					nextSmashIdx += 1
					emitBurst(session.standPos + Vector3.new(0, -2.5, -1.5), {
						Texture = "rbxasset://textures/particles/smoke_main.dds",
						Count = 10,
						LightEmission = 0,
						Color = Color3.fromRGB(255, 225, 160),
						Speed = NumberRange.new(5, 10),
						Lifetime = NumberRange.new(0.25, 0.5),
					})
				end

				local handPos = getHandThrowPosition(session.rig, session.standPos)
				if eggVisual then
					setVisualCFrame(eggVisual, CFrame.new(handPos) * CFrame.Angles(-elapsed * 4, 0, 0))
				end
				if cam then
					local kick = math.sin(math.clamp(elapsed / releaseTime, 0, 1) * math.pi) * 0.6
					cam.CFrame = CFrame.lookAt(aimCamPos + Vector3.new(0, 0, kick), aimLookAt)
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
			local releaseHandPos = getHandThrowPosition(session.rig, session.standPos)
			playRollSound("CameraWhoosh", 0.55)
			emitBurst(releaseHandPos, {
				Count = 18,
				Color = activeZone.Color,
				Speed = NumberRange.new(8, 16),
				Lifetime = NumberRange.new(0.25, 0.55),
			})

			local zoneBanner = UIStyle.Text({
				Parent = rootGui,
				Text = ("%s %s"):format(activeZone.Emoji, string.upper(activeZone.Name)),
				Size = UDim2.fromOffset(380, 48),
				Position = UDim2.new(0.5, 0, 0.08, 0),
				AnchorPoint = Vector2.new(0.5, 0),
				Color = activeZone.Color,
				StrokeThickness = 3.5,
				ZIndex = 30,
			})
			rollZoneBanner = zoneBanner

			if cam then
				cam.CameraType = Enum.CameraType.Scriptable
			end

			-- Phase 1: Roll down the mountain, evolving egg design as zones change
			skipBtn.Visible = true
			local traj = res.trajectory
			local duration = math.max(0.05, res.duration or 1)
			local startTime = os.clock()
			while not skipRequested do
				local elapsed = os.clock() - startTime
				local animElapsed = releaseTime + elapsed
				if not charRestored then
					if animElapsed <= animLength then
						applyCharacterThrowPose(session.rig, animElapsed)
					else
						ensureCharRestored()
					end
				end

				local alpha = math.clamp(elapsed / duration, 0, 1)
				local exactIdx = 1 + alpha * (#traj - 1)
				local i0 = math.floor(exactIdx)
				local i1 = math.min(#traj, i0 + 1)
				local frac = exactIdx - i0
				local p0 = traj[i0]
				local p1 = traj[i1]
				local pos = p0.pos:Lerp(p1.pos, frac)
				if elapsed < 0.1 then
					pos = releaseHandPos:Lerp(pos, math.clamp(elapsed / 0.1, 0, 1))
				end
				local rot = p0.rotX + (p1.rotX - p0.rotX) * frac
				local dist = if p0.dist and p1.dist then (p0.dist + (p1.dist - p0.dist) * frac) else (res.targetDistance * alpha)

				local curZone = SlopeMath.GetZoneAtDistance(dist)
				if curZone.Key ~= activeZone.Key then
					activeZone = curZone
					zoneBanner.Text = ("%s %s"):format(activeZone.Emoji, string.upper(activeZone.Name))
					zoneBanner.TextColor3 = activeZone.Color
					punchGui(zoneBanner, 0.28, 0.35)
					playRollSound("TapBonusBurst", 0.45, 1.0 + math.min(0.6, (activeZone.Index or 1) * 0.04))
					if eggVisual then
						eggVisual:Destroy()
					end
					eggVisual = spawnZoneEggVisual(activeZone, trailCfg)
					emitBurst(pos, {
						Count = 24,
						Color = activeZone.Color,
						Speed = NumberRange.new(8, 18),
						Lifetime = NumberRange.new(0.35, 0.7),
					})
				end

				if eggVisual then
					setVisualCFrame(eggVisual, CFrame.new(pos) * CFrame.Angles(-rot, 0, 0))
				end
				if cam then
					local targetCamCf = CFrame.lookAt(pos + Vector3.new(14, 10, 20), pos + Vector3.new(0, 0, -12))
					local camBlend = math.clamp(elapsed / 0.28, 0, 1)
					if camBlend < 1 then
						local startFollowCf = CFrame.lookAt(aimCamPos, aimLookAt)
						cam.CFrame = startFollowCf:Lerp(targetCamCf, camBlend)
					else
						cam.CFrame = targetCamCf
					end
					local speedRamp = math.sin(math.clamp(alpha, 0, 1) * math.pi) * 10
					cam.FieldOfView = prevFov + speedRamp
				end
				if alpha >= 1 then
					break
				end
				RunService.RenderStepped:Wait()
			end

			if cam then
				cam.FieldOfView = prevFov
			end

			ensureCharRestored()

			if zoneBanner.Parent then
				zoneBanner:Destroy()
			end

			local finalZone = AreasConfig.ByKey[res.zoneKey] or SlopeMath.GetZoneAtDistance(res.targetDistance or 0)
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
				if cam then
					local camPos = finalPt.pos + Vector3.new(14, 10, 20)
					cam.CFrame = CFrame.lookAt(camPos, finalPt.pos + Vector3.new(0, 0, -12))
				end
			end

			local finishRes = RollFinish:InvokeServer(res.rollId)
			if not finishRes or not finishRes.ok then
				ClientState.Notify((finishRes and finishRes.error) or "Could not finish roll", Color3.fromRGB(255, 95, 95))
				return
			end
			if finishRes.pet and typeof(finishRes.pet) == "table" then
				res.pet.autoSold = finishRes.pet.autoSold
				res.pet.autoSellValue = finishRes.pet.autoSellValue
			end

			-- Setup ScreenFX overlay for hatch & reveal
			local localPlayer = Players.LocalPlayer
			local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
			local screenFxGui = Instance.new("ScreenGui")
			screenFxGui.Name = "EggHatchFX"
			screenFxGui.IgnoreGuiInset = true
			screenFxGui.ResetOnSpawn = false
			screenFxGui.DisplayOrder = 180
			screenFxGui.Parent = playerGui or rootGui.Parent
			fxGui = screenFxGui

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

			local isShortCutscene = typeof(ClientState.Data.Settings) == "table" and ClientState.Data.Settings.Cutscenes == "Short"
			if isShortCutscene then
				eggBanner.Visible = false
				hatchingLbl.Visible = false
			else
				-- Show letterbox bars
				TweenService:Create(topBar, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
					Position = UDim2.new(-0.1, 0, 0, 0),
				}):Play()
				TweenService:Create(bottomBar, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
					Position = UDim2.new(-0.1, 0, 1, 0),
				}):Play()
				punchGui(eggBanner, 0.4, 0.4)
			end

			-- Phase 2: Egg Hatching Wobble & Crack Sequence (copied from EggController)
			local spot = Vector3.new(finalPos.X, finalPos.Y - 2.2, finalPos.Z)
			local eggHeight = 5.0
			if eggVisual then
				clearTrails(eggVisual)
				local _, boxSize = getVisualBounds(eggVisual)
				eggHeight = math.max(2.5, boxSize.Y)
			end
			local basePivot = CFrame.new(spot + Vector3.new(0, eggHeight * 0.5, 0))
			local eggCenter = spot + Vector3.new(0, eggHeight * 0.5, 0)
			if eggVisual then
				setVisualCFrame(eggVisual, basePivot)
			end

			local eggAnchor = if eggVisual then getAnchorPart(eggVisual) else nil
			local hatchLight: PointLight? = nil
			local hatchSparkles: ParticleEmitter? = nil
			local hatchHighlight: Highlight? = nil
			if not isShortCutscene and eggVisual and eggAnchor then
				local pl = Instance.new("PointLight")
				pl.Brightness = 0
				pl.Range = eggHeight * 2
				pl.Shadows = false
				pl.Color = accentColor
				pl.Parent = eggAnchor
				hatchLight = pl

				local sp = Instance.new("ParticleEmitter")
				sp.Texture = "rbxasset://textures/particles/sparkles_main.dds"
				sp.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.3, eggHeight * 0.09),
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

			spawnLandingFX(spot, eggHeight, accentColor)

			local startCamCf = if cam then cam.CFrame else CFrame.lookAt(eggCenter + Vector3.new(10, 6, 14), eggCenter)
			local camDiff = startCamCf.Position - eggCenter
			local baseCamAngle = math.atan2(camDiff.X, camDiff.Z)

			skipRequested = false
			local hatchDuration = EggHatchMath.DEFAULT_DURATION
			local hatchStart = os.clock()
			local lastBurst = 0
			local wobbleAxis = Vector3.new(1, 0, 0)

			if not isShortCutscene and not skipRequested then
				while not skipRequested do
					local elapsed = os.clock() - hatchStart
					local step = EggHatchMath.StepHatch(elapsed, hatchDuration, eggHeight, lastBurst, false)
					lastBurst = step.burstIndex

					if step.isNewBurst then
						wobbleAxis = CFrame.Angles(0, math.random() * math.pi * 2, 0):VectorToWorldSpace(Vector3.new(1, 0, 0))
						addShake(0.25 + step.alpha * 0.9, 0.3, 22)
						punchGui(eggBanner, 0.08 + step.alpha * 0.12, 0.3)
						if step.isCrack then
							spawnCrackFX(eggCenter, eggHeight, mainColor, accentColor)
						end
					end

					if eggVisual then
						local axis = if step.isFinalShake then Vector3.new(step.shakeAxisX, 0, step.shakeAxisZ) else wobbleAxis
						local rotCf = CFrame.fromAxisAngle(axis, step.wobbleAngle)
						setVisualCFrame(eggVisual, CFrame.new(spot + Vector3.new(0, step.liftY, 0)) * rotCf * CFrame.new(-spot) * basePivot)
					end

					if hatchLight then
						hatchLight.Brightness = step.lightBrightness
						hatchLight.Range = step.lightRange
					end
					if hatchSparkles then
						hatchSparkles.Rate = step.sparkleRate
					end
					if hatchHighlight then
						hatchHighlight.FillTransparency = step.fillTransparency
						hatchHighlight.OutlineTransparency = step.outlineTransparency
					end

					hatchingLbl.Text = "HATCHING" .. string.rep(".", math.floor(os.clock() * 3) % 4)

					local camParams = EggHatchMath.ComputeHatchCameraParams(eggCenter, eggHeight, baseCamAngle, step.alpha)
					local targetCamCf = CFrame.lookAt(camParams.camPos, camParams.focusPos)
					local blendAlpha = TweenService:GetValue(math.clamp(elapsed / 0.9, 0, 1), Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
					local blendedCf = startCamCf:Lerp(targetCamCf, blendAlpha)
					local blendedFov = prevFov + (camParams.fov - prevFov) * blendAlpha
					local handheld = if step.alpha > 0.9 then (step.alpha - 0.9) * 14 + 0.5 else 0.5
					applyCameraEffects(blendedCf, blendedFov, handheld)

					if step.shouldExplode then
						break
					end
					RunService.RenderStepped:Wait()
				end
			end

			skipBtn.Visible = false

			-- Phase 3: Egg Explosion & Pet Spawning from Egg
			if eggVisual then
				eggVisual:Destroy()
				eggVisual = nil
			end

			spawnExplodeFX(eggCenter, spot, eggHeight, mainColor, accentColor)
			playRollSound("TapBonusClaim", 0.65, 1.05)
			fxFlash(Color3.new(1, 1, 1), 0.92, 0.8)
			fxRing(accentColor, 0.8, 60)
			task.delay(0.12, function()
				fxRing(Color3.new(1, 1, 1), 0.9, 40)
			end)
			addShake(1.4, 0.7, 16)
			punchFOV(14, 0.05, 0.6)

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

			local rar = RarityConfig.Get(res.pet.rarity)
			local camWorldPos = if cam then cam.CFrame.Position else (spot + Vector3.new(0, 5, 16))
			local petVisual, petTargetScale, petBottomOffset, petBoxSize = spawnHatchAnimal(res.pet, spot, camWorldPos, rar.Color)
			hatchPetVisual = petVisual

			local petBasePivot = petVisual:GetPivot()
			local petLook = petBasePivot.LookVector
			local petBoxCenter = spot + Vector3.new(0, petBoxSize.Y * 0.5, 0)
			local explodeCamCf = if cam then cam.CFrame else CFrame.lookAt(camWorldPos, eggCenter)
			local explodeFov = if cam then cam.FieldOfView else 55

			-- Setup Reveal Card with mystery fill-in
			local fillIn = EggHatchMath.MakeLetterReveal(string.upper(res.pet.name))
			hatchTitle.Text = fillIn(0) or "?????"
			hatchTitle.TextColor3 = Color3.new(1, 1, 1)
			local oldGrad = hatchTitle:FindFirstChildOfClass("UIGradient")
			if oldGrad then
				oldGrad:Destroy()
			end
			hStroke.Color = rar.Color
			local sizePrefix = if res.pet.sizeTitle then (res.pet.sizeTitle .. " ") else ""
			local mutText = if res.pet.mutation ~= "None" then ("[%s] "):format(string.upper(res.pet.mutation)) else ""
			local luckyText = if res.pet.isLuckyCatch and res.pet.luckyTier then ("  •  " .. res.pet.luckyTier) else ""
			hatchMut.Text = sizePrefix .. mutText .. string.upper(res.pet.rarity) .. luckyText
			hatchMut.TextColor3 = rar.Color
			hatchMut.Visible = false
			hatchBody.Text = ("Zone: %s  |  $%s/s"):format(res.zoneName, NumberFormat.Format(res.pet.finalIncome)) .. (if res.pet.autoSold then ("  •  AUTO-SOLD +$" .. NumberFormat.Format(res.pet.autoSellValue or 0)) else "")
			hatchBody.Visible = false
			hatchCard.Visible = true
			punchGui(hatchCard, 0.35, 0.5)

			-- Allow click/tap to continue after skip delay
			local revealTapped = false
			local revealStart = os.clock()
			local lockedIn = false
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

			local totalRevealDuration = if isShortCutscene then 2.2 else (1.1 + EggHatchMath.DEFAULT_SHOW_TIME)
			while not revealTapped do
				local t = os.clock() - revealStart

				-- Pet pop-out scale + hop + gentle showcase breathing
				local popScale, hopY = EggHatchMath.ComputePetPopScale(t, EggHatchMath.PET_POP_DURATION)
				petVisual:ScaleTo(math.max(0.01, petTargetScale * popScale))
				local bob = if t > EggHatchMath.PET_POP_DURATION then math.sin((t - EggHatchMath.PET_POP_DURATION) * 3.2) * 0.14 else 0
				petVisual:PivotTo(petBasePivot + Vector3.new(0, hopY + bob, 0))

				-- Letter-by-letter mystery reveal over 1.1s, then lock in
				if not lockedIn then
					if not isShortCutscene then
						local fillProg = math.clamp(t / 1.1, 0, 1)
						local nextText = fillIn(fillProg)
						if nextText then
							hatchTitle.Text = nextText
						end
					end
					if isShortCutscene or t >= 1.1 then
						lockedIn = true
						hatchTitle.Text = string.upper(res.pet.name)
						hatchTitle.TextColor3 = Color3.new(1, 1, 1)
						local grad = Instance.new("UIGradient")
						grad.Color = rar.Gradient
						grad.Rotation = 90
						grad.Parent = hatchTitle
						hatchMut.Visible = true
						hatchBody.Visible = true
						continueHint.Visible = true
						punchGui(hatchTitle, 0.35, 0.55)
						punchGui(hatchBody, 0.25, 0.45)

						fxFlash(rar.Color, 0.35, 0.6)
						fxRing(rar.Color, 0.8, 60)
						punchFOV(8, 0.06, 0.5)
						if res.pet.isLuckyCatch or rar.Glow then
							playRollSound("LevelUp", 0.85, 1.0)
						else
							playRollSound("TapBonusXp", 0.55, 1.25)
						end
						if res.pet.autoSold then
							ClientState.Notify("Auto-sold for $" .. NumberFormat.Format(res.pet.autoSellValue or 0), UIStyle.Colors.MoneyText)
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

				-- Camera auto-framing & gentle orbit around spawned pet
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
		hatchCard.Visible = false
		continueHint.Visible = false
		if fxGui then
			fxGui:Destroy()
		end
		if rollZoneBanner and rollZoneBanner.Parent then
			rollZoneBanner:Destroy()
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
