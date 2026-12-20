--!strict
-- Builds a flat, off-map Pokémon-style 3D Pocket Battle Arena at Y = 4000
-- themed to the active biome so boss fights are level, clean, and cinematic.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local AreasConfig = require(Config:WaitForChild("AreasConfig"))
local GuardianFightMath = require(Shared:WaitForChild("GuardianFightMath"))

local BattleArenaStage = {}

export type BattleArenaHandle = {
	model: Model,
	layout: GuardianFightMath.ArenaLayoutResult,
	themeName: string,
	Destroy: (self: BattleArenaHandle) -> (),
}

type BiomeTheme = {
	name: string,
	groundMaterial: Enum.Material,
	groundColor: Color3,
	padColor: Color3,
	propKind: string,
	propColorA: Color3,
	propColorB: Color3,
}

local THEMES: { [string]: BiomeTheme } = {
	Lush = {
		name = "Lush",
		groundMaterial = Enum.Material.Grass,
		groundColor = Color3.fromRGB(78, 168, 66),
		padColor = Color3.fromRGB(110, 205, 92),
		propKind = "Tree",
		propColorA = Color3.fromRGB(108, 72, 44),
		propColorB = Color3.fromRGB(52, 148, 56),
	},
	Arid = {
		name = "Arid",
		groundMaterial = Enum.Material.Sand,
		groundColor = Color3.fromRGB(228, 184, 102),
		padColor = Color3.fromRGB(245, 208, 128),
		propKind = "Pyramid",
		propColorA = Color3.fromRGB(212, 162, 84),
		propColorB = Color3.fromRGB(184, 134, 62),
	},
	Aquatic = {
		name = "Aquatic",
		groundMaterial = Enum.Material.SmoothPlastic,
		groundColor = Color3.fromRGB(46, 138, 204),
		padColor = Color3.fromRGB(98, 200, 240),
		propKind = "Coral",
		propColorA = Color3.fromRGB(242, 104, 138),
		propColorB = Color3.fromRGB(72, 224, 212),
	},
	Frozen = {
		name = "Frozen",
		groundMaterial = Enum.Material.Snow,
		groundColor = Color3.fromRGB(205, 232, 248),
		padColor = Color3.fromRGB(162, 216, 250),
		propKind = "Spire",
		propColorA = Color3.fromRGB(130, 205, 255),
		propColorB = Color3.fromRGB(220, 242, 255),
	},
	Volcanic = {
		name = "Volcanic",
		groundMaterial = Enum.Material.Slate,
		groundColor = Color3.fromRGB(48, 38, 46),
		padColor = Color3.fromRGB(82, 54, 64),
		propKind = "Pillar",
		propColorA = Color3.fromRGB(38, 32, 40),
		propColorB = Color3.fromRGB(255, 92, 48),
	},
	Celestial = {
		name = "Celestial",
		groundMaterial = Enum.Material.Marble,
		groundColor = Color3.fromRGB(192, 180, 225),
		padColor = Color3.fromRGB(235, 220, 255),
		propKind = "Crystal",
		propColorA = Color3.fromRGB(180, 125, 255),
		propColorB = Color3.fromRGB(255, 224, 120),
	},
}

local AREA_TO_THEME: { [string]: string } = {
	Forest = "Lush",
	Jungle = "Lush",
	HarvestFields = "Lush",
	Savana = "Arid",
	Desert = "Arid",
	AncientRuins = "Arid",
	Ocean = "Aquatic",
	DeepWaters = "Aquatic",
	PhantomHarbor = "Aquatic",
	Taiga = "Frozen",
	Winter = "Frozen",
	Mountains = "Frozen",
	Hell = "Volcanic",
	ShadowRealm = "Volcanic",
	NuclearWasteland = "Volcanic",
	CursedCarnival = "Volcanic",
	PrehistoricForest = "Celestial",
	MythicalParadise = "Celestial",
	EclipseKingdom = "Celestial",
}

local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape or Enum.PartType.Block
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function makeBattlePad(parent: Instance, name: string, center: Vector3, radius: number, padColor: Color3, accentColor: Color3)
	-- Flat circular pad (Cylinder X axis is height, so rotate Z by 90 deg)
	local disc = makePart(
		parent,
		name,
		Vector3.new(0.45, radius * 2, radius * 2),
		CFrame.new(center - Vector3.new(0, 0.22, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		padColor,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	local rim = makePart(
		parent,
		name .. "Rim",
		Vector3.new(0.28, (radius + 0.7) * 2, (radius + 0.7) * 2),
		CFrame.new(center - Vector3.new(0, 0.28, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		accentColor,
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	)
	rim.CastShadow = false
	return disc
end

local function spawnBackdropProp(parent: Instance, theme: BiomeTheme, pos: Vector3, scale: number, accent: Color3, idx: number)
	local kind = theme.propKind
	if kind == "Tree" then
		local trunkH = 9 * scale
		makePart(parent, "Trunk" .. idx, Vector3.new(2.2 * scale, trunkH, 2.2 * scale), CFrame.new(pos + Vector3.new(0, trunkH * 0.5, 0)), theme.propColorA, Enum.Material.Wood)
		makePart(parent, "Crown" .. idx, Vector3.new(8.5 * scale, 6.5 * scale, 8.5 * scale), CFrame.new(pos + Vector3.new(0, trunkH + 2.5 * scale, 0)), theme.propColorB, Enum.Material.Grass)
	elseif kind == "Pyramid" then
		for tier = 0, 2 do
			local w = (12 - tier * 3.5) * scale
			local h = 3.2 * scale
			makePart(parent, ("Step%d_%d"):format(idx, tier), Vector3.new(w, h, w), CFrame.new(pos + Vector3.new(0, tier * h + h * 0.5, 0)), if tier % 2 == 0 then theme.propColorA else theme.propColorB, Enum.Material.Sandstone)
		end
	elseif kind == "Coral" then
		local h = 8 * scale
		makePart(parent, "CoralBase" .. idx, Vector3.new(3.2 * scale, h, 3.2 * scale), CFrame.new(pos + Vector3.new(0, h * 0.5, 0)), if idx % 2 == 0 then theme.propColorA else theme.propColorB, Enum.Material.SmoothPlastic)
		makePart(parent, "CoralArm" .. idx, Vector3.new(6.5 * scale, 2.2 * scale, 2.2 * scale), CFrame.new(pos + Vector3.new(0, h * 0.72, 0)) * CFrame.Angles(0, idx * 0.7, 0.25), accent, Enum.Material.Neon)
	elseif kind == "Spire" then
		local h = 13 * scale
		makePart(parent, "IceSpire" .. idx, Vector3.new(4.2 * scale, h, 4.2 * scale), CFrame.new(pos + Vector3.new(0, h * 0.5, 0)) * CFrame.Angles(0.08, idx * 0.6, -0.08), theme.propColorA, Enum.Material.Ice)
	elseif kind == "Pillar" then
		local h = 14 * scale
		makePart(parent, "Pillar" .. idx, Vector3.new(4.0 * scale, h, 4.0 * scale), CFrame.new(pos + Vector3.new(0, h * 0.5, 0)), theme.propColorA, Enum.Material.Slate)
		local cap = makePart(parent, "PillarGlow" .. idx, Vector3.new(4.4 * scale, 1.4 * scale, 4.4 * scale), CFrame.new(pos + Vector3.new(0, h * 0.75, 0)), accent, Enum.Material.Neon)
		cap.CastShadow = false
	else
		local h = 12 * scale
		local crystal = makePart(parent, "Crystal" .. idx, Vector3.new(3.6 * scale, h, 3.6 * scale), CFrame.new(pos + Vector3.new(0, h * 0.55 + 1.5, 0)) * CFrame.Angles(0.12, idx * 0.5, 0.12), accent, Enum.Material.Neon)
		crystal.CastShadow = false
	end
end

function BattleArenaStage.Spawn(areaKey: string, zoneColor: Color3?, isLowGraphics: boolean?): BattleArenaHandle
	local area = AreasConfig.ByKey[areaKey]
	local accent = zoneColor or (if area then area.Color else Color3.fromRGB(255, 195, 85))
	local themeKey = AREA_TO_THEME[areaKey] or "Lush"
	local theme = THEMES[themeKey] or THEMES.Lush
	local layout = GuardianFightMath.ArenaLayout()
	local origin = layout.origin

	local model = Instance.new("Model")
	model.Name = "GuardianBattleArena"
	model.Parent = Workspace

	-- Main flat circular ground floor (top surface at origin.Y)
	makePart(
		model,
		"ArenaFloor",
		Vector3.new(4, 170, 170),
		CFrame.new(origin - Vector3.new(0, 2, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		theme.groundColor,
		theme.groundMaterial,
		Enum.PartType.Cylinder
	)

	-- Outer horizon ring so the mountain below never peeks into frame
	local horizon = makePart(
		model,
		"HorizonRing",
		Vector3.new(1.5, 220, 220),
		CFrame.new(origin - Vector3.new(0, 2.8, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		theme.groundColor:Lerp(accent, 0.25),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	horizon.CastShadow = false

	-- Opposing circular Pokémon battle pads
	makeBattlePad(model, "PlayerPad", layout.playerPadPos, 7.5, theme.padColor, Color3.fromRGB(115, 245, 120))
	makeBattlePad(model, "BossPad", layout.bossPadPos, 10.5, theme.padColor, accent)

	-- Semi-circular biome backdrop props behind the Boss Pad
	local propCount = if isLowGraphics then 5 else 9
	for i = 1, propCount do
		local frac = (i - 1) / math.max(1, propCount - 1)
		-- Arc behind the boss pad (-Z / +X side)
		local angle = math.rad(-145 + frac * 115)
		local dist = 34 + (i % 3) * 6
		local propPos = origin + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
		local scale = 0.85 + (i % 3) * 0.25
		spawnBackdropProp(model, theme, propPos, scale, accent, i)
	end

	local destroyed = false
	local handle: BattleArenaHandle = {
		model = model,
		layout = layout,
		themeName = theme.name,
		Destroy = function(self: BattleArenaHandle)
			if destroyed then
				return
			end
			destroyed = true
			if self.model and self.model.Parent then
				self.model:Destroy()
			end
		end,
	}
	return handle
end

return BattleArenaStage
