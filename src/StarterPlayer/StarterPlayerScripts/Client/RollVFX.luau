--!strict
-- Client-side VFX helpers for the roll / hatch presentation (RollController).
-- Everything here is cosmetic, local and self-cleaning (parts are destroyed on timers).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local IconImages = require(Config:WaitForChild("IconImages"))
local GuardiansConfig = require(Config:WaitForChild("GuardiansConfig"))
local AnimalAnimator = require(Shared:WaitForChild("AnimalAnimator"))
local RollFXMath = require(Shared:WaitForChild("RollFXMath"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local SurfMath = require(Shared:WaitForChild("SurfMath"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local RollVFX = {}

local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLES = "rbxasset://textures/particles/sparkles_main.dds"

local function destroyLater(inst: Instance, delaySeconds: number)
	task.delay(delaySeconds, function()
		if inst.Parent then
			inst:Destroy()
		end
	end)
end

local function makeFxPart(name: string, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	if shape then
		part.Shape = shape
	end
	return part
end

export type BurstOptions = {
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
	Drag: number?,
	Orientation: Enum.ParticleOrientation?,
	Rotation: NumberRange?,
}

function RollVFX.EmitBurst(pos: Vector3, opts: BurstOptions)
	local part = makeFxPart("HatchBurst")
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, 1)
	part.Position = pos
	part.Parent = Workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = opts.Texture or SPARKLES
	if typeof(opts.Color) == "ColorSequence" then
		emitter.Color = opts.Color
	else
		emitter.Color = ColorSequence.new(opts.Color or Color3.new(1, 1, 1))
	end
	emitter.Size = opts.Size
		or NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.2, 1.2),
			NumberSequenceKeypoint.new(1, 0),
		})
	emitter.Transparency = opts.Transparency or NumberSequence.new(0.1)
	emitter.Lifetime = opts.Lifetime or NumberRange.new(0.6, 1.2)
	emitter.Speed = opts.Speed or NumberRange.new(8, 16)
	emitter.SpreadAngle = opts.Spread or Vector2.new(180, 180)
	emitter.Acceleration = opts.Acceleration or Vector3.zero
	emitter.Drag = opts.Drag or 0
	emitter.LightEmission = if opts.LightEmission ~= nil then opts.LightEmission else 1
	emitter.Rotation = opts.Rotation or NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-120, 120)
	if opts.Orientation then
		emitter.Orientation = opts.Orientation
	end
	emitter.Rate = 0
	emitter.Parent = part
	emitter:Emit(opts.Count or 30)

	destroyLater(part, 3)
end

-- Flat glowing ring on the ground (tilted to the slope by `pitch`, as returned by SlopeMath.LogicalToWorld)
function RollVFX.SpawnGroundRing(spot: Vector3, pitch: number, color: Color3, radius: number, duration: number, startTransparency: number?)
	local ring = makeFxPart("EggGroundRing", Enum.PartType.Cylinder)
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = startTransparency or 0.25
	ring.Size = Vector3.new(0.15, 1, 1)
	local base = CFrame.new(spot + Vector3.new(0, 0.12, 0)) * CFrame.Angles(-pitch, 0, 0) * CFrame.Angles(0, 0, math.pi * 0.5)
	ring.CFrame = base
	ring.Parent = Workspace
	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.15, radius * 2, radius * 2),
	}):Play()
	destroyLater(ring, duration + 0.1)
end

-- Vertical ring perpendicular to the direction of travel (-Z), used for zone crossings.
function RollVFX.SpawnShockwave(pos: Vector3, color: Color3, radius: number, duration: number)
	local ring = makeFxPart("RollShockwave", Enum.PartType.Cylinder)
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.15
	ring.Size = Vector3.new(0.3, 2, 2)
	ring.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.pi * 0.5, 0)
	ring.Parent = Workspace
	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.3, radius * 2, radius * 2),
	}):Play()
	destroyLater(ring, duration + 0.1)
end

-- Ring that closes in on `center` and faces `towards` (the camera). Used during the wind-up charge.
function RollVFX.SpawnChargeRing(center: Vector3, towards: Vector3, color: Color3, duration: number, startSize: number, endSize: number)
	local ring = makeFxPart("ThrowChargeRing", Enum.PartType.Cylinder)
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.85
	ring.Size = Vector3.new(0.12, startSize, startSize)
	local function face(): CFrame
		if (towards - center).Magnitude < 0.01 then
			return CFrame.new(center)
		end
		return CFrame.lookAt(center, towards) * CFrame.Angles(0, math.pi * 0.5, 0)
	end
	ring.CFrame = face()
	ring.Parent = Workspace
	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Transparency = 0.2,
		Size = Vector3.new(0.12, endSize, endSize),
	}):Play()
	task.delay(duration, function()
		if ring.Parent then
			TweenService:Create(ring, TweenInfo.new(0.12), { Transparency = 1 }):Play()
		end
	end)
	destroyLater(ring, duration + 0.2)
end

-- Landing dust + ring. intensity 0..1 scales how big the touchdown reads.
function RollVFX.SpawnLandingFX(spot: Vector3, eggHeight: number, glowColor: Color3, intensity: number?, pitch: number?)
	local k = math.clamp(intensity or 1, 0.2, 1)
	RollVFX.EmitBurst(spot + Vector3.new(0, 0.3, 0), {
		Texture = SMOKE,
		Count = math.floor(8 + 10 * k),
		LightEmission = 0,
		Color = Color3.fromRGB(235, 230, 220),
		Speed = NumberRange.new(5 * k + 1, 12 * k + 2),
		Spread = Vector2.new(10, 180),
		Lifetime = NumberRange.new(0.5, 0.9),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(1, 2 + 2 * k),
		}),
	})
	RollVFX.SpawnGroundRing(spot, pitch or 0, glowColor, eggHeight * (1.2 + 1.8 * k), 0.35 + 0.3 * k, 0.3)
end

-- Persistent dust/spray that follows the egg while it is in contact with the slope.
export type RollDust = {
	Update: (RollDust, groundPos: Vector3, rate: number) -> (),
	Destroy: (RollDust) -> (),
	_part: Part,
	_smoke: ParticleEmitter,
	_spray: ParticleEmitter,
}

function RollVFX.CreateRollDust(zoneColor: Color3): RollDust
	local part = makeFxPart("RollDust")
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, 1)
	part.Parent = Workspace

	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = SMOKE
	smoke.Color = ColorSequence.new(Color3.fromRGB(240, 236, 228):Lerp(zoneColor, 0.2))
	smoke.LightEmission = 0.05
	smoke.Lifetime = NumberRange.new(0.5, 0.9)
	smoke.Speed = NumberRange.new(4, 9)
	smoke.SpreadAngle = Vector2.new(40, 40)
	smoke.Acceleration = Vector3.new(0, 4, 0)
	smoke.Rotation = NumberRange.new(0, 360)
	smoke.RotSpeed = NumberRange.new(-60, 60)
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.2),
		NumberSequenceKeypoint.new(1, 4.5),
	})
	smoke.Rate = 0
	smoke.Parent = part

	local spray = Instance.new("ParticleEmitter")
	spray.Texture = SPARKLES
	spray.Color = ColorSequence.new(Color3.new(1, 1, 1), zoneColor)
	spray.LightEmission = 1
	spray.Lifetime = NumberRange.new(0.3, 0.6)
	spray.Speed = NumberRange.new(8, 18)
	spray.SpreadAngle = Vector2.new(55, 55)
	spray.Acceleration = Vector3.new(0, -26, 0)
	spray.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.7),
		NumberSequenceKeypoint.new(1, 0),
	})
	spray.Rate = 0
	spray.Parent = part

	local dust = {} :: any
	dust._part = part
	dust._smoke = smoke
	dust._spray = spray
	function dust.Update(self: RollDust, groundPos: Vector3, rate: number)
		self._part.Position = groundPos + Vector3.new(0, 0.4, 0)
		self._smoke.Rate = rate
		self._spray.Rate = rate * 0.55
	end
	function dust.Destroy(self: RollDust)
		self._smoke.Rate = 0
		self._spray.Rate = 0
		destroyLater(self._part, 1.2)
	end
	return dust :: RollDust
end

-- Radial speed lines overlay. Create once under a ScreenGui, call Update every frame.
export type SpeedLines = {
	Update: (SpeedLines, speedFactor: number, dt: number) -> (),
	Destroy: (SpeedLines) -> (),
	_container: Frame,
	_lines: { { frame: Frame, angle: number, phase: number, rate: number } },
}

function RollVFX.CreateSpeedLines(parent: Instance): SpeedLines
	local container = Instance.new("Frame")
	container.Name = "SpeedLines"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.ClipsDescendants = true
	container.ZIndex = 2
	container.Parent = parent

	local lines = {}
	local count = 24
	for i = 1, count do
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.BackgroundColor3 = Color3.new(1, 1, 1)
		f.BackgroundTransparency = 1
		f.BorderSizePixel = 0
		f.ZIndex = 2
		f.Size = UDim2.fromOffset(60, 3)
		f.Parent = container
		table.insert(lines, {
			frame = f,
			angle = (i / count) * math.pi * 2 + (math.random() - 0.5) * 0.18,
			phase = math.random(),
			rate = 0.8 + math.random() * 0.7,
		})
	end

	local sl = {} :: any
	sl._container = container
	sl._lines = lines
	function sl.Update(self: SpeedLines, speedFactor: number, dt: number)
		local sf = math.clamp(speedFactor, 0, 1)
		local visible = sf > 0.06
		for _, line in ipairs(self._lines) do
			if not visible then
				line.frame.BackgroundTransparency = 1
			else
				line.phase = (line.phase + dt * line.rate * (0.9 + 2.4 * sf)) % 1
				local r = 0.3 + 0.62 * line.phase
				line.frame.Position = UDim2.fromScale(0.5 + math.cos(line.angle) * r * 0.78, 0.5 + math.sin(line.angle) * r * 0.62)
				line.frame.Rotation = math.deg(line.angle)
				line.frame.Size = UDim2.fromOffset(30 + 190 * sf * line.phase, 3)
				line.frame.BackgroundTransparency = 1 - sf * 0.55 * math.sin(math.pi * line.phase)
			end
		end
	end
	function sl.Destroy(self: SpeedLines)
		self._container:Destroy()
	end
	return sl :: SpeedLines
end

-- ===== Hatch / pop ==========================================================

function RollVFX.SpawnShard(pos: Vector3, eggHeight: number, mainColor: Color3, accentColor: Color3, speed: number, lifetime: number)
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
			destroyLater(part, 0.55)
		end
	end)
end

-- A glowing crack line stuck to the egg shell. Parented into the egg Model so it follows every wobble.
-- Returns nil for non-Model eggs (single-part fallback).
function RollVFX.AddCrackLine(eggVisual: Instance, eggCenter: Vector3, eggHeight: number, facingAngle: number, color: Color3): Part?
	if not eggVisual:IsA("Model") then
		return nil
	end
	local az = facingAngle + (math.random() - 0.5) * 1.5
	local radius = eggHeight * 0.4
	local yOff = (math.random() - 0.5) * eggHeight * 0.55
	local dir = Vector3.new(math.sin(az), 0, math.cos(az))
	local pos = eggCenter + dir * radius + Vector3.new(0, yOff, 0)
	local len = eggHeight * (0.22 + math.random() * 0.2)
	local line = makeFxPart("EggCrackLine")
	line.Material = Enum.Material.Neon
	line.Color = color
	line.Size = Vector3.new(eggHeight * 0.05, len, eggHeight * 0.05)
	-- tilt randomly around the surface normal so lines do not all point straight up
	line.CFrame = CFrame.lookAt(pos, pos + dir) * CFrame.Angles(0, 0, (math.random() - 0.5) * 1.6)
	line.Transparency = 0.6
	line.Parent = eggVisual
	TweenService:Create(line, TweenInfo.new(0.15), { Transparency = 0 }):Play()
	return line
end

function RollVFX.SpawnCrackFX(center: Vector3, eggHeight: number, mainColor: Color3, accentColor: Color3)
	local crackPos = center + Vector3.new(0, eggHeight * 0.1, 0)
	for _ = 1, 2 do
		local off = Vector3.new((math.random() - 0.5) * eggHeight * 0.4, eggHeight * 0.2, (math.random() - 0.5) * eggHeight * 0.4)
		RollVFX.SpawnShard(crackPos + off, eggHeight, mainColor, accentColor, 10 + math.random() * 6, 1.2)
	end
	RollVFX.EmitBurst(crackPos, {
		Count = 10,
		Color = accentColor,
		Speed = NumberRange.new(4, 9),
		Lifetime = NumberRange.new(0.4, 0.8),
	})
end

-- Radial rays that flash outwards, billboarded to the camera.
function RollVFX.SpawnRays(center: Vector3, towards: Vector3, color: Color3, count: number, length: number, duration: number)
	local look = CFrame.lookAt(center, towards)
	for i = 1, count do
		local a = (i / count) * math.pi * 2 + (math.random() - 0.5) * 0.15
		local ray = makeFxPart("EggRay")
		ray.Material = Enum.Material.Neon
		ray.Color = color
		ray.Transparency = 0.25
		local w = length * (0.012 + math.random() * 0.01)
		ray.Size = Vector3.new(w, w, length * 0.15)
		local dir = look:VectorToWorldSpace(Vector3.new(math.cos(a), math.sin(a), 0))
		ray.CFrame = CFrame.lookAt(center + dir * length * 0.1, center + dir)
		ray.Parent = Workspace
		local endLen = length * (0.8 + math.random() * 0.5)
		TweenService:Create(ray, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Transparency = 1,
			Size = Vector3.new(w * 0.4, w * 0.4, endLen),
			CFrame = CFrame.lookAt(center + dir * endLen * 0.55, center + dir * endLen),
		}):Play()
		destroyLater(ray, duration + 0.1)
	end
end

-- Two dome halves: the top cap pops off and tumbles away, the bottom cup stays and fades.
function RollVFX.SpawnShellHalves(center: Vector3, spot: Vector3, eggHeight: number, mainColor: Color3, accentColor: Color3)
	local w = eggHeight * 0.8
	local top = Instance.new("Part")
	top.Name = "EggShellTop"
	top.Shape = Enum.PartType.Ball
	top.Size = Vector3.new(w, eggHeight * 0.5, w)
	top.Material = Enum.Material.SmoothPlastic
	top.Color = mainColor
	top.CanCollide = false
	top.CanQuery = false
	top.CanTouch = false
	top.CastShadow = false
	top.CFrame = CFrame.new(center + Vector3.new(0, eggHeight * 0.24, 0))
	top.Parent = Workspace
	top.AssemblyLinearVelocity = Vector3.new((math.random() - 0.5) * 10, 30 + math.random() * 8, (math.random() - 0.5) * 10)
	top.AssemblyAngularVelocity = Vector3.new(math.random(-9, 9), math.random(-9, 9), math.random(-9, 9))
	task.delay(0.9, function()
		if top.Parent then
			TweenService:Create(top, TweenInfo.new(0.5), { Transparency = 1 }):Play()
			destroyLater(top, 0.6)
		end
	end)

	local cup = makeFxPart("EggShellCup", Enum.PartType.Ball)
	cup.Size = Vector3.new(w, eggHeight * 0.42, w)
	cup.Material = Enum.Material.SmoothPlastic
	cup.Color = mainColor:Lerp(accentColor, 0.25)
	cup.CFrame = CFrame.new(spot + Vector3.new(0, eggHeight * 0.1, 0))
	cup.Parent = Workspace
	task.delay(1.1, function()
		if cup.Parent then
			TweenService:Create(cup, TweenInfo.new(0.6), { Transparency = 1, Size = cup.Size * 0.6 }):Play()
			destroyLater(cup, 0.7)
		end
	end)
end

function RollVFX.SpawnConfetti(center: Vector3, color: Color3, accent: Color3, count: number)
	RollVFX.EmitBurst(center, {
		Texture = SPARKLES,
		Count = count,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, color),
			ColorSequenceKeypoint.new(0.5, accent),
			ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
		}),
		Speed = NumberRange.new(18, 42),
		Lifetime = NumberRange.new(1.2, 2.2),
		Acceleration = Vector3.new(0, -28, 0),
		Drag = 1.2,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.1, 1.1),
			NumberSequenceKeypoint.new(1, 0.5),
		}),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.8, 0.1),
			NumberSequenceKeypoint.new(1, 1),
		}),
	})
end

-- tier: 1 common/uncommon, 2 rare, 3 epic, 4 legendary+ (see RollFXMath.PopTier).
-- Each tier adds layers rather than just getting longer or louder.
function RollVFX.SpawnExplodeFX(
	center: Vector3,
	spot: Vector3,
	eggHeight: number,
	mainColor: Color3,
	accentColor: Color3,
	tier: number,
	rarityColor: Color3,
	camPos: Vector3,
	pitch: number?
)
	RollVFX.SpawnShellHalves(center, spot, eggHeight, mainColor, accentColor)

	for _ = 1, 10 + tier * 2 do
		local off = Vector3.new(
			(math.random() - 0.5) * eggHeight * 0.5,
			(math.random() - 0.3) * eggHeight * 0.5,
			(math.random() - 0.5) * eggHeight * 0.5
		)
		RollVFX.SpawnShard(center + off, eggHeight, mainColor, accentColor, 18 + math.random() * 16, 1.6 + math.random() * 0.6)
	end

	RollVFX.EmitBurst(center, {
		Count = 60 + tier * 10,
		Color = ColorSequence.new(accentColor, Color3.new(1, 1, 1)),
		Speed = NumberRange.new(14, 30),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.15, 1.8),
			NumberSequenceKeypoint.new(1, 0),
		}),
	})
	RollVFX.EmitBurst(center, {
		Texture = SMOKE,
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

	local flashBall = makeFxPart("EggExplodeFlash", Enum.PartType.Ball)
	flashBall.Material = Enum.Material.Neon
	flashBall.Color = Color3.new(1, 1, 1):Lerp(accentColor, 0.3)
	flashBall.Size = Vector3.new(1, 1, 1) * eggHeight
	flashBall.Position = center
	flashBall.Parent = Workspace
	TweenService:Create(flashBall, TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(1, 1, 1) * eggHeight * 3.2,
	}):Play()

	local pointLight = Instance.new("PointLight")
	pointLight.Color = accentColor
	pointLight.Range = eggHeight * 6
	pointLight.Brightness = 10
	pointLight.Parent = flashBall
	TweenService:Create(pointLight, TweenInfo.new(1, Enum.EasingStyle.Quad), { Brightness = 0 }):Play()
	destroyLater(flashBall, 1.2)

	RollVFX.SpawnGroundRing(spot, pitch or 0, accentColor, eggHeight * 4, 0.8, 0.1)
	if tier >= 2 then
		RollVFX.SpawnGroundRing(spot, pitch or 0, rarityColor, eggHeight * 6, 1.0, 0.2)
		RollVFX.SpawnConfetti(center, rarityColor, accentColor, 30 * tier)
	end
	if tier >= 3 then
		RollVFX.SpawnRays(center, camPos, rarityColor, 14, eggHeight * 5, 0.7)
	end
	if tier >= 4 then
		RollVFX.SpawnRays(center, camPos, Color3.new(1, 1, 1), 10, eggHeight * 7.5, 1.0)
		RollVFX.SpawnGroundRing(spot, pitch or 0, Color3.new(1, 1, 1), eggHeight * 9, 1.3, 0.35)
	end
end

-- Dims the world for top-tier reveals (vault: reserve this channel for the highest tiers).
export type WorldDim = { Destroy: (WorldDim, fadeSeconds: number?) -> () }

function RollVFX.CreateWorldDim(strength: number): WorldDim
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "RollPopDim"
	cc.Brightness = 0
	cc.Saturation = 0
	cc.Parent = Lighting
	TweenService:Create(cc, TweenInfo.new(0.25, Enum.EasingStyle.Quad), {
		Brightness = -0.2 * strength,
		Saturation = -0.25 * strength,
	}):Play()
	local dim = {} :: any
	function dim.Destroy(_self: WorldDim, fadeSeconds: number?)
		local fade = fadeSeconds or 0.3
		if cc.Parent then
			TweenService:Create(cc, TweenInfo.new(fade), { Brightness = 0, Saturation = 0 }):Play()
			destroyLater(cc, fade + 0.05)
		end
	end
	return dim :: WorldDim
end

-- Rotating sunbeam rays rendered in 3D just behind the egg or hatched pet relative to the camera.
export type Sunbeams = {
	Update: (Sunbeams, center: Vector3, camPos: Vector3, sizeStuds: number, color: Color3?, dt: number) -> (),
	SetEnabled: (Sunbeams, enabled: boolean) -> (),
	Destroy: (Sunbeams) -> (),
}

function RollVFX.CreateSunbeams(color: Color3?): Sunbeams
	local part = makeFxPart("RollSunbeams")
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Parent = Workspace

	local bb = Instance.new("BillboardGui")
	bb.Name = "SunbeamBillboard"
	bb.Adornee = part
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.ResetOnSpawn = false
	bb.Size = UDim2.fromScale(16, 16)
	bb.Parent = part

	local rayTint = Instance.new("ImageLabel")
	rayTint.Name = "RayTint"
	rayTint.Size = UDim2.fromScale(1.12, 1.12)
	rayTint.Position = UDim2.fromScale(0.5, 0.5)
	rayTint.AnchorPoint = Vector2.new(0.5, 0.5)
	rayTint.BackgroundTransparency = 1
	rayTint.Image = IconImages.SunrayGlow
	rayTint.ImageColor3 = color or Color3.new(1, 1, 1)
	rayTint.ImageTransparency = 0.5
	rayTint.ScaleType = Enum.ScaleType.Fit
	rayTint.ZIndex = 1
	rayTint.Parent = bb

	local rayMain = Instance.new("ImageLabel")
	rayMain.Name = "RayMain"
	rayMain.Size = UDim2.fromScale(1, 1)
	rayMain.Position = UDim2.fromScale(0.5, 0.5)
	rayMain.AnchorPoint = Vector2.new(0.5, 0.5)
	rayMain.BackgroundTransparency = 1
	rayMain.Image = IconImages.SunrayGlow
	rayMain.ImageColor3 = Color3.new(1, 1, 1)
	rayMain.ImageTransparency = 0.22
	rayMain.ScaleType = Enum.ScaleType.Fit
	rayMain.ZIndex = 2
	rayMain.Parent = bb

	local rotA = 0
	local rotB = 18
	local sb = {} :: any
	function sb.Update(_self: Sunbeams, center: Vector3, camPos: Vector3, sizeStuds: number, newColor: Color3?, dt: number)
		local flat = Vector3.new(center.X - camPos.X, 0, center.Z - camPos.Z)
		local dir = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
		part.Position = center + dir * math.max(2.2, sizeStuds * 0.26)
		bb.Size = UDim2.fromScale(sizeStuds, sizeStuds)
		if newColor then
			rayTint.ImageColor3 = newColor
		end
		rotA = (rotA + dt * 18) % 360
		rotB = (rotB - dt * 11) % 360
		rayMain.Rotation = rotA
		rayTint.Rotation = rotB
	end
	function sb.SetEnabled(_self: Sunbeams, enabled: boolean)
		bb.Enabled = enabled
	end
	function sb.Destroy(_self: Sunbeams)
		if part.Parent then
			part:Destroy()
		end
	end
	return sb :: Sunbeams
end

-- Disappearing side callout ("BIG!", "LARGE!", "HUGE!") that pops out beside the egg and fades.
function RollVFX.SpawnFloatingCallout(parent: Instance, anchorPx: Vector2, viewportSize: Vector2, text: string, color: Color3, index: number)
	local minDim = math.max(400, math.min(viewportSize.X, viewportSize.Y))
	local distScale = minDim / 720
	local slots = {
		{ dx = 185, dy = -12, rot = -10 },
		{ dx = -185, dy = -48, rot = 11 },
		{ dx = 148, dy = -105, rot = -6 },
	}
	local slot = slots[((index - 1) % #slots) + 1]
	local startX = anchorPx.X + slot.dx * distScale
	local startY = anchorPx.Y + slot.dy * distScale
	local driftX = math.sign(slot.dx) * 34 * distScale
	local driftY = -28 * distScale

	local lbl = Instance.new("TextLabel")
	lbl.Name = "SizeCalloutPop"
	lbl.AnchorPoint = Vector2.new(0.5, 0.5)
	lbl.Position = UDim2.fromOffset(startX, startY)
	lbl.Size = UDim2.fromOffset(math.floor(240 * distScale), math.floor(64 * distScale))
	lbl.BackgroundTransparency = 1
	lbl.FontFace = UIStyle.Font
	lbl.Text = text
	lbl.TextScaled = true
	lbl.TextColor3 = Color3.new(1, 1, 1)
	lbl.TextTransparency = 0.08
	lbl.Rotation = slot.rot
	lbl.ZIndex = 12
	lbl.Parent = parent

	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	grad.Rotation = 90
	grad.Parent = lbl

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = Color3.fromRGB(16, 26, 44)
	stroke.Transparency = 0.1
	stroke.Parent = lbl

	local sc = Instance.new("UIScale")
	sc.Scale = 0.35
	sc.Parent = lbl

	TweenService:Create(sc, TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.08,
	}):Play()
	TweenService:Create(lbl, TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromOffset(startX + driftX, startY + driftY),
		TextTransparency = 1,
	}):Play()
	TweenService:Create(stroke, TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = 1,
	}):Play()
	destroyLater(lbl, 1.0)
end

function RollVFX.SpawnSizeBurst(center: Vector3, spot: Vector3, eggHeight: number, color: Color3, step: number, pitch: number?)
	RollVFX.EmitBurst(center, {
		Count = 18 + math.min(step, 5) * 6,
		Color = ColorSequence.new(Color3.new(1, 1, 1), color),
		Speed = NumberRange.new(10, 22),
		Lifetime = NumberRange.new(0.45, 0.85),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.2, 1.4),
			NumberSequenceKeypoint.new(1, 0),
		}),
	})
	RollVFX.SpawnGroundRing(spot, pitch or 0, color, eggHeight * (1.8 + math.min(step, 5) * 0.45), 0.55, 0.18)
end

export type SurfMountHandle = {
	Update: (
		self: SurfMountHandle,
		eggPos: Vector3,
		bank: number,
		elapsed: number,
		groundY: number,
		slopePitch: number,
		eggScale: number,
		dismountElapsed: number?
	) -> boolean,
	SetZoneColor: (self: SurfMountHandle, color: Color3) -> (),
	SetCombatPose: (self: SurfMountHandle, mode: string, strikeSide: number?, strikeWeight: number?) -> (),
	Destroy: (self: SurfMountHandle) -> (),
}

local function computeHipToRoot(char: Model, hrp: BasePart, hum: Humanoid?): number
	if hum and hum.RigType == Enum.HumanoidRigType.R15 and hum.HipHeight > 0 then
		return hum.HipHeight + hrp.Size.Y * 0.5
	end
	local leg = char:FindFirstChild("Left Leg") or char:FindFirstChild("LeftLowerLeg")
	local legH = if leg and leg:IsA("BasePart") then leg.Size.Y else 2.0
	return hrp.Size.Y * 0.5 + legH
end

local function applySurfMotorPose(char: Model, sway: number, weight: number, crouchAmount: number)
	local w = math.clamp(weight, 0, 1)
	local c = math.clamp(crouchAmount, 0, 1)
	local identity = CFrame.new()
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and desc.Part1 then
			local pName = desc.Part1.Name
			local target: CFrame? = nil
			if pName == "Left Arm" or pName == "LeftUpperArm" then
				target = CFrame.Angles(0, 0, math.rad(-58) - sway * 1.4)
			elseif pName == "Right Arm" or pName == "RightUpperArm" then
				target = CFrame.Angles(0, 0, math.rad(58) + sway * 1.4)
			elseif pName == "Left Leg" or pName == "LeftUpperLeg" then
				target = CFrame.Angles(math.rad(16 + c * 28), 0, math.rad(-14))
			elseif pName == "Right Leg" or pName == "RightUpperLeg" then
				target = CFrame.Angles(math.rad(-12 + c * 28), 0, math.rad(14))
			elseif pName == "LeftLowerLeg" or pName == "RightLowerLeg" then
				target = CFrame.Angles(math.rad(-22 - c * 36), 0, 0)
			elseif pName == "Torso" or pName == "UpperTorso" then
				target = CFrame.Angles(math.rad(8 + c * 14), math.rad(-15), sway * 0.6)
			end
			if target then
				desc.Transform = identity:Lerp(target, w)
			end
		end
	end
end

local function applyCombatMotorPose(char: Model, mode: string, strikeSide: number, strikeWeight: number, sway: number)
	local w = math.clamp(strikeWeight, 0, 1)
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and desc.Part1 then
			local pName = desc.Part1.Name
			if pName == "Left Arm" or pName == "LeftUpperArm" then
				local ready = CFrame.Angles(math.rad(68), 0, math.rad(-18))
				local punch = CFrame.Angles(math.rad(108), 0, math.rad(8))
				desc.Transform = if mode == "Strike" and strikeSide < 0 then ready:Lerp(punch, w) else ready
			elseif pName == "Right Arm" or pName == "RightUpperArm" then
				local ready = CFrame.Angles(math.rad(68), 0, math.rad(18))
				local punch = CFrame.Angles(math.rad(108), 0, math.rad(-8))
				desc.Transform = if mode == "Strike" and strikeSide > 0 then ready:Lerp(punch, w) else ready
			elseif pName == "Left Leg" or pName == "LeftUpperLeg" then
				desc.Transform = CFrame.Angles(math.rad(22), 0, math.rad(-12))
			elseif pName == "Right Leg" or pName == "RightUpperLeg" then
				desc.Transform = CFrame.Angles(math.rad(-18), 0, math.rad(12))
			elseif pName == "LeftLowerLeg" or pName == "RightLowerLeg" then
				desc.Transform = CFrame.Angles(math.rad(-26), 0, 0)
			elseif pName == "Torso" or pName == "UpperTorso" then
				local twist = if mode == "Strike" then math.rad(22) * strikeSide * w else 0
				desc.Transform = CFrame.Angles(math.rad(14), twist, sway * 0.4)
			end
		end
	end
end

function RollVFX.CreateSurfMount(char: Model?, startCF: CFrame, zoneColor: Color3, isLowGraphics: boolean?): SurfMountHandle
	local highlight: Highlight? = nil
	if char and not isLowGraphics then
		local hl = Instance.new("Highlight")
		hl.Name = "SurfRimHighlight"
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.FillTransparency = 1
		hl.OutlineColor = zoneColor
		hl.OutlineTransparency = 0.35
		hl.Adornee = char
		hl.Parent = char
		highlight = hl
	end

	local shadowDisc = makeFxPart("EggShadowDisc", Enum.PartType.Cylinder)
	shadowDisc.Material = Enum.Material.SmoothPlastic
	shadowDisc.Color = Color3.fromRGB(15, 18, 28)
	shadowDisc.Transparency = 0.6
	shadowDisc.Size = Vector3.new(0.08, 5.8, 5.8)
	shadowDisc.Parent = Workspace

	-- Egg-shell surfboard deck so the player has a flat, grounded board to surf on
	local boardModel = Instance.new("Model")
	boardModel.Name = "EggSurfBoard"

	local deck = makeFxPart("Deck")
	deck.Material = Enum.Material.SmoothPlastic
	deck.Color = Color3.fromRGB(248, 244, 232)
	deck.Size = Vector3.new(3.8, SurfMath.BOARD_THICKNESS, 7.8)
	local deckMesh = Instance.new("SpecialMesh")
	deckMesh.MeshType = Enum.MeshType.Sphere
	deckMesh.Parent = deck
	deck.Parent = boardModel

	local trim = makeFxPart("TrimRing")
	trim.Material = Enum.Material.Neon
	trim.Color = zoneColor
	trim.Transparency = 0.2
	trim.Size = Vector3.new(4.1, SurfMath.BOARD_THICKNESS * 0.45, 8.1)
	local trimMesh = Instance.new("SpecialMesh")
	trimMesh.MeshType = Enum.MeshType.Sphere
	trimMesh.Parent = trim
	trim.Parent = boardModel

	boardModel.PrimaryPart = deck
	boardModel.Parent = Workspace

	local landed = false
	local destroyed = false
	local combatMode = "Surf"
	local combatStrikeSide = 1
	local combatStrikeWeight = 0
	local handle = {} :: SurfMountHandle

	function handle:SetZoneColor(color: Color3)
		if highlight and highlight.Parent then
			highlight.OutlineColor = color
		end
		if trim and trim.Parent then
			trim.Color = color
		end
	end

	function handle:SetCombatPose(mode: string, strikeSide: number?, strikeWeight: number?)
		combatMode = mode
		combatStrikeSide = strikeSide or 1
		combatStrikeWeight = strikeWeight or 0
	end

	function handle:Update(
		eggPos: Vector3,
		bank: number,
		elapsed: number,
		groundY: number,
		slopePitch: number,
		eggScale: number,
		dismountElapsed: number?
	): boolean
		if destroyed then
			return false
		end
		local justLanded = false
		if shadowDisc.Parent then
			local air = math.max(0, eggPos.Y - (groundY + 1.4))
			local diam = 5.6 + math.clamp(air, 0, 8) * 0.25
			shadowDisc.Size = Vector3.new(0.08, diam, diam)
			shadowDisc.Transparency = math.clamp(0.58 + air * 0.04, 0.58, 0.92)
			shadowDisc.CFrame = CFrame.new(eggPos.X, groundY + 0.08, eggPos.Z)
				* CFrame.Angles(-slopePitch, 0, 0)
				* CFrame.Angles(0, 0, math.pi * 0.5)
		end

		local sway = math.sin(elapsed * 5.2) * 0.07
		local boardScaleEase = math.clamp(elapsed / 0.2, 0, 1)
		local boardCF = CFrame.new(eggPos + Vector3.new(0, -1.55, 0))
			* CFrame.Angles(slopePitch * 0.85, -bank * 0.5, -bank * 0.9 + sway * 0.5)

		if boardModel.Parent then
			deck.Size = Vector3.new(3.8, SurfMath.BOARD_THICKNESS, 7.8) * (0.2 + 0.8 * boardScaleEase)
			trim.Size = Vector3.new(4.1, SurfMath.BOARD_THICKNESS * 0.45, 8.1) * (0.2 + 0.8 * boardScaleEase)
			deck.CFrame = boardCF
			trim.CFrame = boardCF * CFrame.new(0, -0.04, 0)
		end

		if not char or not char.Parent then
			return false
		end
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.PlatformStand = true
		end

		local hopAlpha = math.clamp(elapsed / SurfMath.MOUNT_DURATION, 0, 1)
		local hop = SurfMath.MountHop(hopAlpha)
		if not landed and hopAlpha >= 0.8 then
			landed = true
			justLanded = true
		end

		if hrp then
			hrp.Anchored = true
			local hipToRoot = computeHipToRoot(char, hrp, hum)
			-- Subtract 0.35 to compensate for the bent-knee surf pose so feet touch the deck
			local deckTop = SurfMath.BOARD_THICKNESS * 0.5 + math.max(1.2, hipToRoot - 0.35)
			local yawAngle = if combatMode ~= "Surf" then 0 else math.rad(55)
			local targetSurfCF = boardCF
				* CFrame.new(0, deckTop, 0.35)
				* CFrame.Angles(0, yawAngle, 0)
			if hopAlpha < 1 then
				local baseCF = startCF:Lerp(targetSurfCF, hop.forward)
				hrp.CFrame = baseCF + Vector3.new(0, hop.lift, 0)
			elseif dismountElapsed ~= nil then
				local disAlpha = math.clamp(dismountElapsed / SurfMath.DISMOUNT_DURATION, 0, 1)
				local disArc = 4 * disAlpha * (1 - disAlpha) * 2.2
				hrp.CFrame = targetSurfCF + Vector3.new(0, disArc, disAlpha * 4.5)
			else
				hrp.CFrame = targetSurfCF
			end
		end

		if combatMode ~= "Surf" then
			applyCombatMotorPose(char, combatMode, combatStrikeSide, combatStrikeWeight, sway)
		else
			local poseW = SurfMath.PoseWeight(elapsed) * hop.pose
			if dismountElapsed ~= nil then
				poseW *= SurfMath.DismountWeight(dismountElapsed)
			end
			local crouchAmount = if hopAlpha < 0.2 then (1 - hop.squash) / 0.15 else 0
			applySurfMotorPose(char, sway, poseW, crouchAmount)
		end

		return justLanded
	end

	function handle:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		if highlight and highlight.Parent then
			highlight:Destroy()
		end
		highlight = nil
		if shadowDisc and shadowDisc.Parent then
			shadowDisc:Destroy()
		end
		if boardModel and boardModel.Parent then
			boardModel:Destroy()
		end
		RollVFX.RestoreCharacterFromEgg(char)
	end

	return handle
end

function RollVFX.MountCharacterOnEgg(char: Model?, eggPos: Vector3, bank: number, elapsed: number?)
	if not char then
		return
	end
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.PlatformStand = true
	end
	local t = elapsed or 0
	local sway = math.sin(t * 5.2) * 0.08
	if hrp then
		hrp.Anchored = true
		local hipToRoot = computeHipToRoot(char, hrp, hum)
		local stanceY = SurfMath.StanceHeight(SurfMath.BASE_EGG_HEIGHT, SurfMath.EGG_SURF_SCALE, hipToRoot)
		local surfCF = CFrame.new(eggPos + Vector3.new(0, stanceY, 0))
			* CFrame.Angles(0, math.rad(55), -bank * 0.9 + sway)
			* CFrame.Angles(math.rad(-8), 0, 0)
		hrp.CFrame = surfCF
	end
	applySurfMotorPose(char, sway, 1, 0)
end

function RollVFX.RestoreCharacterFromEgg(char: Model?)
	if not char then
		return
	end
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char:FindFirstChildOfClass("Humanoid")
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") then
			desc.Transform = CFrame.new()
		end
	end
	if hrp then
		hrp.Anchored = false
	end
	if hum then
		hum.PlatformStand = false
	end
end

export type SurfBuddiesHandle = {
	Begin: (self: SurfBuddiesHandle, eggPos: Vector3, startTime: number) -> (),
	Update: (
		self: SurfBuddiesHandle,
		eggPos: Vector3,
		elapsed: number,
		dt: number?,
		dist: number?,
		bank: number?,
		camPos: Vector3?
	) -> (),
	SetFlankMode: (self: SurfBuddiesHandle, enabled: boolean) -> (),
	RoarAll: (self: SurfBuddiesHandle) -> (),
	PoofOut: (self: SurfBuddiesHandle) -> (),
	Destroy: (self: SurfBuddiesHandle) -> (),
}

local function isBuddyFlyer(modelName: string): boolean
	local stripped = string.gsub(modelName, "^Mesh_", "")
	local kind = AnimalAnimator.Kinds[modelName] or AnimalAnimator.Kinds[stripped]
	return kind == "Fly"
		or modelName == "Bee"
		or modelName == "Eagle"
		or modelName == "Phoenix"
		or modelName == "Pegasus"
		or modelName == "Demon"
end

function RollVFX.SpawnSurfBuddies(
	equippedAreaKeys: { string }?,
	zoneColor: Color3?,
	isLowGraphics: boolean?
): SurfBuddiesHandle
	local buddies: {
		{
			model: Model,
			anim: any?,
			slotOffset: Vector3,
			baseScale: number,
			isFlyer: boolean,
			moveState: string,
			delaySec: number,
			entered: boolean,
			landed: boolean,
			settled: boolean,
			smoothPos: Vector3?,
			poofing: boolean,
			poofStart: number,
		}
	} = {}
	local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
	local bossesFolder = ReplicatedStorage:FindFirstChild("ZoneBosses")
	local color = zoneColor or Color3.fromRGB(120, 210, 255)
	if typeof(equippedAreaKeys) == "table" then
		for idx, areaKey in ipairs(equippedAreaKeys) do
			if idx > (GuardiansConfig.MaxSurfBuddies or 2) then
				break
			end
			local g = GuardiansConfig.ByAreaKey[areaKey]
			if g then
				local tpl = (if bossesFolder then bossesFolder:FindFirstChild(g.ModelName) else nil)
					or (if animalsFolder then animalsFolder:FindFirstChild(g.ModelName) else nil)
				if tpl and tpl:IsA("Model") then
					local clone = tpl:Clone()
					clone.Name = "SurfBuddy_" .. areaKey
					for _, d in ipairs(clone:GetDescendants()) do
						if d:IsA("BasePart") then
							d.Anchored = true
							d.CanCollide = false
							d.CanQuery = false
							d.CanTouch = false
							d.CastShadow = false
						end
					end
					local _, size = clone:GetBoundingBox()
					local flyer = isBuddyFlyer(g.ModelName)
					local targetH = SurfMath.BuddyTargetHeight(flyer)
					local refDim = math.max(size.Y, size.X * 0.6, 1)
					local baseScale = targetH / refDim
					clone:ScaleTo(math.max(0.02, baseScale * 0.2))
					-- Keep hidden outside Workspace until its staggered entrance begins
					clone.Parent = nil
					local okAnim, anim = pcall(function()
						return AnimalAnimator.new(clone)
					end)
					local stripped = string.gsub(g.ModelName, "^Mesh_", "")
					local kind = AnimalAnimator.Kinds[g.ModelName] or AnimalAnimator.Kinds[stripped]
					local moveState = if flyer then "Fly" elseif kind == "Swim" or kind == "Drift" then "Swim" else "Run"
					table.insert(buddies, {
						model = clone,
						anim = if okAnim then anim else nil,
						slotOffset = SurfMath.BuddySlot(idx, flyer),
						baseScale = baseScale,
						isFlyer = flyer,
						moveState = moveState,
						delaySec = 0.15 + (idx - 1) * 0.25,
						entered = false,
						landed = false,
						settled = false,
						smoothPos = nil,
						poofing = false,
						poofStart = 0,
					})
				end
			end
		end
	end

	local flankMode = false
	local destroyed = false
	local handle = {} :: SurfBuddiesHandle

	function handle:Begin(_eggPos: Vector3, _startTime: number)
		-- Staggered timing is driven by `elapsed` in Update; kept for explicit lifecycle hook.
	end

	function handle:SetFlankMode(enabled: boolean)
		flankMode = enabled
	end

	function handle:RoarAll()
		for _, b in ipairs(buddies) do
			if b.anim and typeof(b.anim.gesture) == "function" then
				pcall(function()
					b.anim:gesture(if b.isFlyer then "Flap" else "Roar", 0.75)
				end)
			end
		end
	end

	function handle:PoofOut()
		if destroyed then
			return
		end
		local now = os.clock()
		for _, b in ipairs(buddies) do
			if b.model.Parent and not b.poofing then
				b.poofing = true
				b.poofStart = now
				local pivot = b.model:GetPivot().Position
				RollVFX.EmitBurst(pivot, {
					Count = if isLowGraphics then 6 else 14,
					Color = ColorSequence.new(Color3.new(1, 1, 1), color),
					Speed = NumberRange.new(6, 14),
					Lifetime = NumberRange.new(0.25, 0.5),
				})
			end
		end
		task.delay(0.32, function()
			handle:Destroy()
		end)
	end

	function handle:Update(
		eggPos: Vector3,
		elapsed: number,
		dt: number?,
		dist: number?,
		bank: number?,
		camPos: Vector3?
	)
		if destroyed then
			return
		end
		local dtF = math.clamp(dt or (1 / 60), 1 / 240, 0.1)
		local playerFocus = eggPos + Vector3.new(0, 3.2, 0)
		local followAlpha = RollFXMath.SmoothAlpha(dtF, 6)

		for i, b in ipairs(buddies) do
			if b.poofing then
				local pAlpha = math.clamp((os.clock() - b.poofStart) / 0.3, 0, 1)
				if b.model.Parent then
					b.model:ScaleTo(math.max(0.01, b.baseScale * (1 - pAlpha)))
					local cur = b.model:GetPivot()
					b.model:PivotTo(cur + Vector3.new(0, dtF * 4, 0))
				end
				continue
			end

			if elapsed < b.delaySec then
				continue
			end

			local localT = elapsed - b.delaySec
			local entAlpha = math.clamp(localT / SurfMath.BUDDY_ENTRANCE_DURATION, 0, 1)
			local activeSlot = if flankMode
				then Vector3.new(if b.slotOffset.X < 0 then -6.5 else 6.5, b.slotOffset.Y, 3.0)
				else b.slotOffset

			if not b.entered then
				b.entered = true
				b.model.Parent = Workspace
				local ent0 = SurfMath.BuddyEntrance(0, activeSlot)
				local startWorld = eggPos + ent0.offset
				b.smoothPos = startWorld
				if b.anim and typeof(b.anim.play) == "function" then
					pcall(function()
						b.anim:play(if b.isFlyer then "Fly" else "Leap", 0.08)
					end)
				end
				if not isLowGraphics then
					RollVFX.SpawnShockwave(startWorld, color, 5.5, 0.35)
				end
				RollVFX.EmitBurst(startWorld, {
					Count = if isLowGraphics then 6 else 16,
					Color = ColorSequence.new(Color3.new(1, 1, 1), color),
					Speed = NumberRange.new(6, 14),
					Lifetime = NumberRange.new(0.25, 0.55),
				})
			end

			if not b.model.Parent then
				continue
			end

			local targetPos: Vector3
			local desiredScale = b.baseScale
			if entAlpha < 1 then
				local ent = SurfMath.BuddyEntrance(entAlpha, activeSlot)
				targetPos = eggPos + ent.offset
				desiredScale = b.baseScale * ent.scale
				b.smoothPos = targetPos
			else
				if not b.landed then
					b.landed = true
					desiredScale = b.baseScale
					b.model:ScaleTo(math.max(0.02, desiredScale))
					RollVFX.EmitBurst(eggPos + activeSlot, {
						Count = if isLowGraphics then 4 else 10,
						Color = color,
						Speed = NumberRange.new(4, 9),
						Lifetime = NumberRange.new(0.2, 0.45),
					})
					if b.anim and typeof(b.anim.gesture) == "function" then
						pcall(function()
							b.anim:gesture(if b.isFlyer then "Flap" else "Roar", 0.6)
						end)
					end
				elseif not b.settled and localT >= SurfMath.BUDDY_ENTRANCE_DURATION + 0.6 then
					b.settled = true
					if b.anim and typeof(b.anim.play) == "function" then
						pcall(function()
							b.anim:play(b.moveState, 0.2)
						end)
					end
				end

				local bob = math.sin(elapsed * 4.5 + i * 1.7) * (if b.isFlyer then 0.7 else 0.25)
				local desired = eggPos + activeSlot + Vector3.new(0, bob, 0)
				if not b.isFlyer and dist ~= nil then
					local groundWorld = SlopeMath.LogicalToWorld(math.max(0, dist - activeSlot.Z), eggPos.X + activeSlot.X)
					desired = Vector3.new(desired.X, groundWorld.Y + activeSlot.Y + math.max(0, bob * 0.5), desired.Z)
				end
				if b.smoothPos then
					targetPos = (b.smoothPos :: Vector3):Lerp(desired, followAlpha)
				else
					targetPos = desired
				end
				b.smoothPos = targetPos
			end

			if entAlpha < 1 then
				b.model:ScaleTo(math.max(0.02, desiredScale))
			end
			local yawBank = (bank or 0) * 0.6
			local targetCF = CFrame.new(targetPos) * CFrame.Angles(0, -yawBank, -(bank or 0) * 0.4)
			b.model:PivotTo(targetCF)

			if camPos then
				local camToPlayer = playerFocus - camPos
				local camDist = camToPlayer.Magnitude
				if b.anim then
					b.anim.enabled = camDist <= AnimalAnimator.MaxDistance
				end
				local occluded = false
				if camDist > 1 then
					local dir = camToPlayer / camDist
					local camToBuddy = targetPos - camPos
					local proj = camToBuddy:Dot(dir)
					if proj > 0.5 and proj < camDist - 0.5 then
						local perp = (camToBuddy - dir * proj).Magnitude
						if perp < 3.5 then
							occluded = true
						end
					end
				end
				local targetMod = if occluded then 0.6 else 0
				for _, d in ipairs(b.model:GetDescendants()) do
					if d:IsA("BasePart") and d.LocalTransparencyModifier ~= targetMod then
						d.LocalTransparencyModifier = targetMod
					end
				end
			end
		end
	end

	function handle:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		for _, b in ipairs(buddies) do
			if b.anim and typeof(b.anim.destroy) == "function" then
				pcall(function()
					b.anim:destroy()
				end)
			end
			if b.model.Parent then
				b.model:Destroy()
			end
		end
		table.clear(buddies)
	end
	return handle
end

return RollVFX
