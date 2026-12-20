--!strict
-- Self-cleaning procedural 3D VFX helper for Guardian Boss Defeat & Pet Reveal.
-- Every temporary Part/Emitter lives inside a single Workspace Folder so
-- Cleanup() is guaranteed to leave zero orphan instances on skip, exit, or error.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local BossFightVFX = {}

local SPARKLES = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local COLOR_GOLD = Color3.fromRGB(255, 215, 65)
local COLOR_WHITE = Color3.new(1, 1, 1)
local CONFETTI_COLORS: { Color3 } = {
	Color3.fromRGB(255, 220, 65),
	Color3.fromRGB(96, 205, 255),
	Color3.fromRGB(152, 246, 72),
	Color3.fromRGB(255, 110, 210),
	Color3.fromRGB(255, 145, 55),
}

export type BossVfxHandle = {
	SpawnKoStaggerSparks: (self: BossVfxHandle, pos: Vector3, zoneColor: Color3) -> (),
	UpdateImplosionCore: (self: BossVfxHandle, pos: Vector3, alpha: number, zoneColor: Color3) -> (),
	ClearImplosionCore: (self: BossVfxHandle) -> (),
	SpawnSupernovaShatter: (self: BossVfxHandle, pos: Vector3, camPos: Vector3?, zoneColor: Color3) -> (),
	UpdateRewardOrb: (self: BossVfxHandle, pos: Vector3, scale: number, glowAlpha: number) -> (),
	ClearRewardOrb: (self: BossVfxHandle) -> (),
	SpawnOrbBounceRing: (self: BossVfxHandle, padPos: Vector3) -> (),
	StartPedestalSpotlight: (self: BossVfxHandle, padPos: Vector3, zoneColor: Color3) -> (),
	StepPedestalSpotlight: (self: BossVfxHandle, elapsed: number) -> (),
	SpawnPetHatchBurst: (self: BossVfxHandle, pos: Vector3, camPos: Vector3?, zoneColor: Color3) -> (),
	SpawnCelebrationFirework: (self: BossVfxHandle, padPos: Vector3, zoneColor: Color3) -> (),
	Cleanup: (self: BossVfxHandle) -> (),
}

local function makeFxPart(parent: Instance, name: string, shape: Enum.PartType?): Part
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
	part.Parent = parent
	return part
end

local function destroyLater(inst: Instance, sec: number)
	task.delay(sec, function()
		if inst.Parent then
			inst:Destroy()
		end
	end)
end

function BossFightVFX.Create(isLowGraphics: boolean?): BossVfxHandle
	local lowGfx = isLowGraphics == true
	local cleaned = false

	local folder = Instance.new("Folder")
	folder.Name = "BossFightVFXTemp"
	folder.Parent = Workspace

	local implosionCore: Part? = nil
	local rewardOrb: Part? = nil
	local rewardOrbHalo: Part? = nil
	local pedestalBeam: Part? = nil
	local pedestalRingInner: Part? = nil
	local pedestalRingOuter: Part? = nil
	local pedestalPadPos: Vector3? = nil

	local function scaledCount(baseCount: number): number
		if lowGfx then
			return math.max(4, math.floor(baseCount * 0.35 + 0.5))
		end
		return baseCount
	end

	local function emitBurst(
		pos: Vector3,
		count: number,
		colorSeq: ColorSequence,
		speed: NumberRange,
		lifetime: NumberRange,
		sizeSeq: NumberSequence?,
		texture: string?,
		accel: Vector3?,
		drag: number?,
		lightEmission: number?
	)
		if cleaned or not folder.Parent then
			return
		end
		local host = makeFxPart(folder, "BurstHost")
		host.Transparency = 1
		host.Size = Vector3.new(1, 1, 1)
		host.Position = pos

		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = texture or SPARKLES
		emitter.Color = colorSeq
		emitter.Size = sizeSeq
			or NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.2),
				NumberSequenceKeypoint.new(0.25, 1.35),
				NumberSequenceKeypoint.new(1, 0),
			})
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.75, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.Lifetime = lifetime
		emitter.Speed = speed
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Acceleration = accel or Vector3.zero
		emitter.Drag = drag or 1.2
		emitter.LightEmission = if lightEmission ~= nil then lightEmission else 1
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-160, 160)
		emitter.Rate = 0
		emitter.Parent = host
		emitter:Emit(scaledCount(count))

		destroyLater(host, lifetime.Max + 0.4)
	end

	local function spawnShockwave(pos: Vector3, color: Color3, radius: number, duration: number, flatGround: boolean?)
		if cleaned or not folder.Parent then
			return
		end
		local ring = makeFxPart(folder, "ShockwaveRing", Enum.PartType.Cylinder)
		ring.Material = Enum.Material.Neon
		ring.Color = color
		ring.Transparency = 0.12
		ring.Size = Vector3.new(0.26, 2, 2)
		if flatGround then
			ring.CFrame = CFrame.new(pos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
		else
			ring.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.pi * 0.5, 0)
		end
		TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Transparency = 1,
			Size = Vector3.new(0.26, radius * 2, radius * 2),
		}):Play()
		destroyLater(ring, duration + 0.1)
	end

	local function spawnRays(pos: Vector3, camPos: Vector3?, color: Color3, rayCount: number, length: number, duration: number)
		if cleaned or not folder.Parent then
			return
		end
		local count = if lowGfx then math.max(5, math.floor(rayCount * 0.5)) else rayCount
		local lookTarget = camPos or (pos + Vector3.new(0, 0, 10))
		local baseCF = CFrame.lookAt(pos, lookTarget)
		for i = 1, count do
			local angle = (i / count) * math.pi * 2
			local ray = makeFxPart(folder, "GodRay")
			ray.Material = Enum.Material.Neon
			ray.Color = if i % 2 == 0 then COLOR_WHITE else color
			ray.Transparency = 0.18
			ray.Size = Vector3.new(0.42, 0.5, 0.16)
			local rayCF = baseCF * CFrame.Angles(0, 0, angle)
			ray.CFrame = rayCF * CFrame.new(0, 1.0, 0)
			TweenService:Create(ray, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
				Size = Vector3.new(0.18, length, 0.12),
				CFrame = rayCF * CFrame.new(0, length * 0.55, 0),
				Transparency = 1,
			}):Play()
			destroyLater(ray, duration + 0.1)
		end
	end

	local handle = {} :: BossVfxHandle

	function handle:SpawnKoStaggerSparks(pos: Vector3, zoneColor: Color3)
		emitBurst(
			pos,
			22,
			ColorSequence.new(COLOR_WHITE, COLOR_GOLD),
			NumberRange.new(10, 22),
			NumberRange.new(0.3, 0.65),
			nil,
			SPARKLES,
			Vector3.new(0, 6, 0),
			1.5,
			1
		)
		emitBurst(
			pos,
			14,
			ColorSequence.new(Color3.fromRGB(245, 245, 250), zoneColor),
			NumberRange.new(5, 13),
			NumberRange.new(0.35, 0.7),
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.6),
				NumberSequenceKeypoint.new(0.5, 1.8),
				NumberSequenceKeypoint.new(1, 0.2),
			}),
			SMOKE,
			Vector3.new(0, 5, 0),
			2,
			0.2
		)
	end

	function handle:UpdateImplosionCore(pos: Vector3, alpha: number, zoneColor: Color3)
		if cleaned or not folder.Parent then
			return
		end
		if not (implosionCore and implosionCore.Parent) then
			local core = makeFxPart(folder, "ImplosionCore", Enum.PartType.Ball)
			core.Material = Enum.Material.Neon
			core.Color = COLOR_GOLD
			core.Transparency = 0.35
			implosionCore = core
		end
		local core = implosionCore :: Part
		local a = math.clamp(alpha, 0, 1)
		-- Swells to peak around 0.72 then compresses tightly right before supernova
		local dia = if a < 0.75
			then (1.2 + 4.8 * (a / 0.75))
			else (6.0 - 4.2 * ((a - 0.75) / 0.25))
		core.Size = Vector3.new(dia, dia, dia)
		core.Position = pos
		core.Color = zoneColor:Lerp(COLOR_WHITE, a)
		core.Transparency = 0.45 * (1 - a)
	end

	function handle:ClearImplosionCore()
		if implosionCore and implosionCore.Parent then
			implosionCore:Destroy()
		end
		implosionCore = nil
	end

	function handle:SpawnSupernovaShatter(pos: Vector3, camPos: Vector3?, zoneColor: Color3)
		handle:ClearImplosionCore()
		spawnShockwave(pos, COLOR_GOLD, 32, 0.58, false)
		spawnShockwave(pos, zoneColor, 24, 0.46, true)
		spawnRays(pos, camPos, COLOR_GOLD, 16, 22, 0.62)
		emitBurst(
			pos,
			46,
			ColorSequence.new({
				ColorSequenceKeypoint.new(0, COLOR_WHITE),
				ColorSequenceKeypoint.new(0.4, COLOR_GOLD),
				ColorSequenceKeypoint.new(1, zoneColor),
			}),
			NumberRange.new(14, 34),
			NumberRange.new(0.5, 1.05),
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.4),
				NumberSequenceKeypoint.new(0.2, 1.8),
				NumberSequenceKeypoint.new(1, 0),
			}),
			SPARKLES,
			Vector3.new(0, -14, 0),
			1.0,
			1
		)
	end

	function handle:UpdateRewardOrb(pos: Vector3, scale: number, glowAlpha: number)
		if cleaned or not folder.Parent then
			return
		end
		if not (rewardOrb and rewardOrb.Parent) then
			local orb = makeFxPart(folder, "RewardOrb", Enum.PartType.Ball)
			orb.Material = Enum.Material.Neon
			orb.Color = COLOR_GOLD
			orb.Transparency = 0.05

			local trailEmitter = Instance.new("ParticleEmitter")
			trailEmitter.Texture = SPARKLES
			trailEmitter.Color = ColorSequence.new(COLOR_WHITE, COLOR_GOLD)
			trailEmitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.9),
				NumberSequenceKeypoint.new(1, 0),
			})
			trailEmitter.Lifetime = NumberRange.new(0.25, 0.45)
			trailEmitter.Speed = NumberRange.new(1, 4)
			trailEmitter.SpreadAngle = Vector2.new(180, 180)
			trailEmitter.LightEmission = 1
			trailEmitter.Rate = if lowGfx then 14 else 36
			trailEmitter.Parent = orb
			rewardOrb = orb

			local halo = makeFxPart(folder, "RewardOrbHalo", Enum.PartType.Ball)
			halo.Material = Enum.Material.Neon
			halo.Color = COLOR_WHITE
			halo.Transparency = 0.72
			rewardOrbHalo = halo
		end
		local s = math.max(0.4, scale)
		local orb = rewardOrb :: Part
		orb.Position = pos
		orb.Size = Vector3.new(2.2 * s, 2.2 * s, 2.2 * s)
		orb.Color = COLOR_GOLD:Lerp(COLOR_WHITE, math.clamp(glowAlpha, 0, 1))
		if rewardOrbHalo and rewardOrbHalo.Parent then
			rewardOrbHalo.Position = pos
			rewardOrbHalo.Size = Vector3.new(3.2 * s, 3.2 * s, 3.2 * s)
			rewardOrbHalo.Transparency = 0.78 - 0.35 * math.clamp(glowAlpha, 0, 1)
		end
	end

	function handle:ClearRewardOrb()
		if rewardOrb and rewardOrb.Parent then
			rewardOrb:Destroy()
		end
		rewardOrb = nil
		if rewardOrbHalo and rewardOrbHalo.Parent then
			rewardOrbHalo:Destroy()
		end
		rewardOrbHalo = nil
	end

	function handle:SpawnOrbBounceRing(padPos: Vector3)
		spawnShockwave(padPos, COLOR_GOLD, 9.5, 0.35, true)
		emitBurst(
			padPos + Vector3.new(0, 0.6, 0),
			14,
			ColorSequence.new(COLOR_WHITE, COLOR_GOLD),
			NumberRange.new(6, 14),
			NumberRange.new(0.25, 0.5),
			nil,
			SPARKLES,
			Vector3.new(0, -10, 0),
			1.5,
			1
		)
	end

	function handle:StartPedestalSpotlight(padPos: Vector3, zoneColor: Color3)
		if cleaned or not folder.Parent then
			return
		end
		pedestalPadPos = padPos
		if not (pedestalBeam and pedestalBeam.Parent) then
			local beam = makeFxPart(folder, "PedestalSpotlightBeam", Enum.PartType.Cylinder)
			beam.Material = Enum.Material.Neon
			beam.Color = COLOR_GOLD
			beam.Transparency = 0.96
			beam.Size = Vector3.new(26, 8.5, 8.5)
			beam.CFrame = CFrame.new(padPos + Vector3.new(0, 13, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
			TweenService:Create(beam, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Transparency = 0.84,
			}):Play()
			pedestalBeam = beam
		end
		if not (pedestalRingInner and pedestalRingInner.Parent) then
			local inner = makeFxPart(folder, "PedestalHaloInner", Enum.PartType.Cylinder)
			inner.Material = Enum.Material.Neon
			inner.Color = COLOR_GOLD
			inner.Transparency = 0.28
			inner.Size = Vector3.new(0.16, 7.5, 7.5)
			inner.CFrame = CFrame.new(padPos + Vector3.new(0, 0.16, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
			pedestalRingInner = inner
		end
		if not (pedestalRingOuter and pedestalRingOuter.Parent) then
			local outer = makeFxPart(folder, "PedestalHaloOuter", Enum.PartType.Cylinder)
			outer.Material = Enum.Material.Neon
			outer.Color = zoneColor
			outer.Transparency = 0.45
			outer.Size = Vector3.new(0.12, 11.0, 11.0)
			outer.CFrame = CFrame.new(padPos + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
			pedestalRingOuter = outer
		end
	end

	function handle:StepPedestalSpotlight(elapsed: number)
		if cleaned or not pedestalPadPos then
			return
		end
		local pulse = 0.5 + 0.5 * math.sin(elapsed * 4.5)
		if pedestalRingInner and pedestalRingInner.Parent then
			local d = 7.4 + 0.7 * pulse
			pedestalRingInner.Size = Vector3.new(0.16, d, d)
		end
		if pedestalRingOuter and pedestalRingOuter.Parent then
			local d = 10.6 + 1.1 * (1 - pulse)
			pedestalRingOuter.Size = Vector3.new(0.12, d, d)
		end
		if pedestalBeam and pedestalBeam.Parent then
			pedestalBeam.Transparency = 0.82 + 0.06 * pulse
		end
	end

	function handle:SpawnPetHatchBurst(pos: Vector3, camPos: Vector3?, zoneColor: Color3)
		handle:ClearRewardOrb()
		spawnShockwave(pos, COLOR_GOLD, 22, 0.55, false)
		spawnShockwave(pos - Vector3.new(0, 1.2, 0), zoneColor, 18, 0.5, true)
		spawnRays(pos, camPos, COLOR_GOLD, 16, 18, 0.85)

		-- Golden core burst
		emitBurst(
			pos,
			34,
			ColorSequence.new(COLOR_WHITE, COLOR_GOLD),
			NumberRange.new(10, 24),
			NumberRange.new(0.5, 1.0),
			nil,
			SPARKLES,
			Vector3.new(0, -10, 0),
			1.2,
			1
		)

		-- Multi-color celebratory confetti/starburst fountain
		for i, col in ipairs(CONFETTI_COLORS) do
			if lowGfx and i > 2 then
				break
			end
			emitBurst(
				pos + Vector3.new(0, 0.8, 0),
				14,
				ColorSequence.new(col, COLOR_WHITE),
				NumberRange.new(12, 26),
				NumberRange.new(0.75, 1.35),
				NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.85),
					NumberSequenceKeypoint.new(0.7, 0.85),
					NumberSequenceKeypoint.new(1, 0),
				}),
				SPARKLES,
				Vector3.new(0, -20, 0),
				1.6,
				0.8
			)
		end
	end

	function handle:SpawnCelebrationFirework(padPos: Vector3, zoneColor: Color3)
		if cleaned or lowGfx or not folder.Parent then
			return
		end
		local side = if math.random() < 0.5 then -1 else 1
		local fwPos = padPos + Vector3.new(side * (4 + math.random() * 4.5), 5.5 + math.random() * 4.0, -2 - math.random() * 3.5)
		local col = CONFETTI_COLORS[math.random(1, #CONFETTI_COLORS)]
		spawnShockwave(fwPos, col, 7.5, 0.4, false)
		emitBurst(
			fwPos,
			22,
			ColorSequence.new(col, zoneColor),
			NumberRange.new(8, 18),
			NumberRange.new(0.55, 1.0),
			nil,
			SPARKLES,
			Vector3.new(0, -14, 0),
			1.8,
			1
		)
	end

	function handle:Cleanup()
		if cleaned then
			return
		end
		cleaned = true
		implosionCore = nil
		rewardOrb = nil
		rewardOrbHalo = nil
		pedestalBeam = nil
		pedestalRingInner = nil
		pedestalRingOuter = nil
		pedestalPadPos = nil
		if folder.Parent then
			folder:Destroy()
		end
	end

	return handle
end

return BossFightVFX
