--!strict
-- Self-cleaning procedural 3D cartoon knockback VFX & SFX for already-defeated biome bosses.
-- All temporary Parts, Billboards, and ParticleEmitters live inside Workspace.BossKnockbackVFXTemp
-- so ClearAll() is guaranteed to leave zero orphan instances on finish, skip, cancel, or error.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GuardianGateMath = require(Shared:WaitForChild("GuardianGateMath"))

local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local BossKnockbackVFX = {}

local SPARKLES = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local COLOR_STAR_GOLD = Color3.fromRGB(255, 224, 52)
local COLOR_STAR_BRIGHT = Color3.fromRGB(255, 248, 175)
local COLOR_COMIC_ORANGE = Color3.fromRGB(255, 148, 38)
local COLOR_WHITE = Color3.new(1, 1, 1)
local COMIC_WORDS = { "BONK!", "POW!", "SMASH!", "WHAM!" }

type StarNode = {
	a: Part,
	b: Part,
	core: Part,
}

type DizzyCrown = {
	folder: Folder,
	haloRing: Part,
	stars: { StarNode },
	starCount: number,
	baseStarSize: number,
}

local rootFolder: Folder? = nil
local activeCrowns: { [string]: DizzyCrown } = {}
local comicWordIndex = 0

local function ensureRootFolder(): Folder
	if rootFolder and rootFolder.Parent then
		return rootFolder
	end
	local existing = Workspace:FindFirstChild("BossKnockbackVFXTemp")
	if existing and existing:IsA("Folder") then
		rootFolder = existing
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "BossKnockbackVFXTemp"
	f.Parent = Workspace
	rootFolder = f
	return f
end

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

local function emitBurst(
	parent: Instance,
	pos: Vector3,
	count: number,
	colorSeq: ColorSequence,
	speed: NumberRange,
	lifetime: NumberRange,
	sizeSeq: NumberSequence,
	texture: string,
	accel: Vector3,
	drag: number,
	lightEmission: number
)
	local host = makeFxPart(parent, "CartoonBurstHost")
	host.Transparency = 1
	host.Size = Vector3.new(1, 1, 1)
	host.Position = pos

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = texture
	emitter.Color = colorSeq
	emitter.Size = sizeSeq
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = lifetime
	emitter.Speed = speed
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = accel
	emitter.Drag = drag
	emitter.LightEmission = lightEmission
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-220, 220)
	emitter.Rate = 0
	emitter.Parent = host
	emitter:Emit(count)

	destroyLater(host, lifetime.Max + 0.35)
end

function BossKnockbackVFX.SpawnImpactBurst(hitPos: Vector3, zoneColor: Color3?, isLowGraphics: boolean?)
	local parent = ensureRootFolder()
	local lowGfx = isLowGraphics == true
	local accent = zoneColor or COLOR_COMIC_ORANGE

	-- Layered cartoon bonk + dizzy chime SFX (reuses verified SoundsConfig entries)
	ClientAudio.PlaySound("LandingHard", 0.85, 1.18)
	ClientAudio.PlaySound("BassHit", 0.55, 1.25)
	ClientAudio.PlaySound("TapBonusClaim", 0.65, 1.55)
	task.delay(0.12, function()
		ClientAudio.PlaySound("XpTick", 0.42, 1.65)
	end)
	task.delay(0.24, function()
		ClientAudio.PlaySound("XpTick", 0.38, 1.9)
	end)

	-- 1. Bright comic starburst flash core
	local flash = makeFxPart(parent, "ComicImpactFlash", Enum.PartType.Ball)
	flash.Material = Enum.Material.Neon
	flash.Color = COLOR_STAR_BRIGHT
	flash.Transparency = 0.08
	flash.Size = Vector3.new(4, 4, 4)
	flash.Position = hitPos
	TweenService:Create(flash, TweenInfo.new(0.28, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(20, 20, 20),
		Transparency = 1,
	}):Play()
	destroyLater(flash, 0.35)

	-- 2. Expanding cartoon impact shockwave ring facing uphill toward player
	local ring = makeFxPart(parent, "ComicImpactRing", Enum.PartType.Cylinder)
	ring.Material = Enum.Material.Neon
	ring.Color = COLOR_STAR_GOLD
	ring.Transparency = 0.08
	ring.Size = Vector3.new(0.45, 4, 4)
	ring.CFrame = CFrame.new(hitPos) * CFrame.Angles(0, math.pi * 0.5, 0)
	TweenService:Create(ring, TweenInfo.new(0.42, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.45, 34, 34),
		Transparency = 1,
	}):Play()
	destroyLater(ring, 0.48)

	-- 3. Radial comic spikes bursting outward around the hit point
	local spikeCount = if lowGfx then 5 else 10
	for i = 1, spikeCount do
		local ang = (i / spikeCount) * math.pi * 2
		local spike = makeFxPart(parent, "ComicSpike")
		spike.Material = Enum.Material.Neon
		spike.Color = if i % 2 == 0 then COLOR_STAR_GOLD else COLOR_WHITE
		spike.Transparency = 0.05
		spike.Size = Vector3.new(0.85, 1.4, 0.45)
		local cf = CFrame.new(hitPos) * CFrame.Angles(0, 0, ang)
		spike.CFrame = cf * CFrame.new(0, 2.2, 0)
		TweenService:Create(spike, TweenInfo.new(0.36, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.35, 12.5, 0.35),
			CFrame = cf * CFrame.new(0, 11.5, 0),
			Transparency = 1,
		}):Play()
		destroyLater(spike, 0.42)
	end

	-- 4. Star sparks + puffy cartoon smoke cloud
	emitBurst(
		parent,
		hitPos,
		if lowGfx then 10 else 28,
		ColorSequence.new({
			ColorSequenceKeypoint.new(0, COLOR_WHITE),
			ColorSequenceKeypoint.new(0.45, COLOR_STAR_GOLD),
			ColorSequenceKeypoint.new(1, COLOR_COMIC_ORANGE),
		}),
		NumberRange.new(16, 36),
		NumberRange.new(0.38, 0.78),
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(0.25, 2.1),
			NumberSequenceKeypoint.new(1, 0),
		}),
		SPARKLES,
		Vector3.new(0, -18, 0),
		1.4,
		1
	)

	emitBurst(
		parent,
		hitPos,
		if lowGfx then 6 else 14,
		ColorSequence.new(COLOR_WHITE, accent:Lerp(COLOR_WHITE, 0.65)),
		NumberRange.new(8, 18),
		NumberRange.new(0.4, 0.8),
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.4),
			NumberSequenceKeypoint.new(0.5, 3.6),
			NumberSequenceKeypoint.new(1, 0.5),
		}),
		SMOKE,
		Vector3.new(0, 8, 0),
		2.2,
		0.15
	)

	-- 5. Floating cartoon comic word callout ("BONK!", "POW!", "SMASH!", "WHAM!")
	comicWordIndex = (comicWordIndex % #COMIC_WORDS) + 1
	local word = COMIC_WORDS[comicWordIndex]
	local anchor = makeFxPart(parent, "ComicCalloutAnchor")
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.Position = hitPos + Vector3.new(0, 6.5, 0)

	local bb = Instance.new("BillboardGui")
	bb.Name = "ComicWordPop"
	bb.Adornee = anchor
	bb.Size = UDim2.fromOffset(220, 96)
	bb.StudsOffset = Vector3.new(0, 2, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 420
	bb.Parent = anchor

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.Position = UDim2.fromScale(0.5, 0.5)
	lbl.AnchorPoint = Vector2.new(0.5, 0.5)
	lbl.BackgroundTransparency = 1
	lbl.FontFace = UIStyle.Font
	lbl.Text = word
	lbl.TextColor3 = COLOR_STAR_GOLD
	lbl.TextScaled = true
	lbl.Rotation = if comicWordIndex % 2 == 0 then -8 else 8
	lbl.Parent = bb
	UIStyle.Stroke(lbl, 5, UIStyle.Colors.StrokeDark)

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.25
	uiScale.Parent = lbl

	TweenService:Create(uiScale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.15,
	}):Play()
	TweenService:Create(anchor, TweenInfo.new(0.68, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = hitPos + Vector3.new(0, 18.0, 0),
	}):Play()
	task.delay(0.36, function()
		if lbl.Parent then
			TweenService:Create(lbl, TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				TextTransparency = 1,
			}):Play()
		end
	end)
	destroyLater(anchor, 0.72)
end

function BossKnockbackVFX.SpawnBounceDust(hitPos: Vector3, zoneColor: Color3?, isLowGraphics: boolean?)
	local parent = ensureRootFolder()
	local lowGfx = isLowGraphics == true
	local accent = zoneColor or COLOR_COMIC_ORANGE

	ClientAudio.PlaySound("EggWobble", 0.55, 0.85)

	local ring = makeFxPart(parent, "CartoonBounceRing", Enum.PartType.Cylinder)
	ring.Material = Enum.Material.Neon
	ring.Color = COLOR_WHITE
	ring.Transparency = 0.25
	ring.Size = Vector3.new(0.3, 4, 4)
	ring.CFrame = CFrame.new(hitPos) * CFrame.Angles(0, 0, math.pi * 0.5)
	TweenService:Create(ring, TweenInfo.new(0.34, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.3, 24, 24),
		Transparency = 1,
	}):Play()
	destroyLater(ring, 0.4)

	emitBurst(
		parent,
		hitPos + Vector3.new(0, 1.2, 0),
		if lowGfx then 5 else 12,
		ColorSequence.new(COLOR_WHITE, accent:Lerp(COLOR_WHITE, 0.7)),
		NumberRange.new(8, 18),
		NumberRange.new(0.3, 0.65),
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.2),
			NumberSequenceKeypoint.new(0.45, 3.0),
			NumberSequenceKeypoint.new(1, 0.3),
		}),
		SMOKE,
		Vector3.new(0, 7, 0),
		2.0,
		0.1
	)
end

local function createDizzyCrown(key: string, starCount: number, baseStarSize: number): DizzyCrown
	local parent = ensureRootFolder()
	local f = Instance.new("Folder")
	f.Name = "DizzyCrown_" .. key
	f.Parent = parent

	-- Tilted glowing cartoon dizzy ring connecting the orbiting stars
	local halo = makeFxPart(f, "DizzySwirlRing", Enum.PartType.Cylinder)
	halo.Material = Enum.Material.Neon
	halo.Color = COLOR_STAR_BRIGHT
	halo.Transparency = 1
	halo.Size = Vector3.new(0.18, 1.0, 1.0)

	-- Sculpted 3D golden cartoon stars (pair of crossed bevelled diamonds + glowing white core)
	local stars: { StarNode } = {}
	for i = 1, starCount do
		local a = makeFxPart(f, "StarSpikeA_" .. tostring(i))
		a.Material = Enum.Material.Neon
		a.Color = COLOR_STAR_GOLD
		a.Transparency = 1
		a.Size = Vector3.new(baseStarSize, baseStarSize * 0.42, baseStarSize * 0.42)

		local b = makeFxPart(f, "StarSpikeB_" .. tostring(i))
		b.Material = Enum.Material.Neon
		b.Color = COLOR_STAR_GOLD
		b.Transparency = 1
		b.Size = Vector3.new(baseStarSize * 0.42, baseStarSize, baseStarSize * 0.42)

		local core = makeFxPart(f, "StarCore_" .. tostring(i), Enum.PartType.Ball)
		core.Material = Enum.Material.Neon
		core.Color = COLOR_WHITE
		core.Transparency = 1
		core.Size = Vector3.new(baseStarSize * 0.52, baseStarSize * 0.52, baseStarSize * 0.52)

		table.insert(stars, { a = a, b = b, core = core })
	end

	local crown: DizzyCrown = {
		folder = f,
		haloRing = halo,
		stars = stars,
		starCount = starCount,
		baseStarSize = baseStarSize,
	}
	activeCrowns[key] = crown
	return crown
end

function BossKnockbackVFX.UpdateDizzyCrown(
	key: string,
	headPos: Vector3,
	radius: number,
	orbitAngle: number,
	alpha: number,
	isLowGraphics: boolean?
)
	local a = math.clamp(alpha, 0, 1)
	if a <= 0.01 then
		return
	end
	local crown = activeCrowns[key]
	if not crown or not crown.folder.Parent then
		local count = if isLowGraphics == true then 3 else 5
		local starSize = math.clamp(radius * 0.42, 1.5, 3.0)
		crown = createDizzyCrown(key, count, starSize)
	end

	local r = math.max(2.4, radius)
	local tilt = math.rad(14) * math.sin(orbitAngle * 0.7)
	local haloDia = r * 2.02
	crown.haloRing.Size = Vector3.new(0.18, haloDia * a, haloDia * a)
	crown.haloRing.Transparency = 1 - 0.52 * a
	crown.haloRing.CFrame = CFrame.new(headPos)
		* CFrame.Angles(tilt, orbitAngle * 0.5, math.pi * 0.5)

	local scale = 0.25 + 0.75 * a
	local s = crown.baseStarSize * scale
	local starTrans = 1 - 0.94 * a
	local coreTrans = 1 - 0.98 * a

	for i, node in ipairs(crown.stars) do
		local localOff = GuardianGateMath.DizzyStarLocalOffset(i, crown.starCount, orbitAngle, r * a, i * 0.9)
		local starPos = headPos + localOff
		local twinkle = 0.88 + 0.22 * math.sin(orbitAngle * 3.1 + i * 1.4)
		local curS = s * twinkle
		local spinCF = CFrame.new(starPos) * CFrame.Angles(orbitAngle * 1.4 + i, orbitAngle * 1.9, math.pi * 0.25)

		node.a.Size = Vector3.new(curS, curS * 0.4, curS * 0.4)
		node.a.CFrame = spinCF
		node.a.Transparency = starTrans

		node.b.Size = Vector3.new(curS * 0.4, curS, curS * 0.4)
		node.b.CFrame = spinCF
		node.b.Transparency = starTrans

		node.core.Size = Vector3.new(curS * 0.5, curS * 0.5, curS * 0.5)
		node.core.Position = starPos
		node.core.Transparency = coreTrans
	end
end

function BossKnockbackVFX.ClearBoss(key: string)
	local crown = activeCrowns[key]
	if crown then
		activeCrowns[key] = nil
		if crown.folder.Parent then
			crown.folder:Destroy()
		end
	end
end

function BossKnockbackVFX.ClearAll()
	for key, crown in pairs(activeCrowns) do
		activeCrowns[key] = nil
		if crown.folder.Parent then
			crown.folder:Destroy()
		end
	end
	if rootFolder and rootFolder.Parent then
		rootFolder:Destroy()
	end
	rootFolder = nil
end

return BossKnockbackVFX