--!strict
local GameConfig = require(script.Parent.GameConfig)

local AreasConfig = {
	SegmentLength = 24,
	SubAreas = 3,
	StartGap = 5,
}

AreasConfig.List = {
	{ Key = "Forest", Name = "Forest", Emoji = "🌳", Segments = 7, Color = Color3.fromRGB(96, 200, 72), BeaconHeight = 0, RarityPattern = { "Common", "Common", "Common", "Uncommon", "Uncommon", "Uncommon", "Rare", "Epic" } },
	{ Key = "Savana", Name = "Savanna", Emoji = "☀️", Segments = 7, Color = Color3.fromRGB(230, 190, 80), BeaconHeight = 0, RarityPattern = { "Common", "Common", "Uncommon", "Uncommon", "Uncommon", "Rare", "Rare", "Epic" } },
	{ Key = "Desert", Name = "Desert", Emoji = "🌵", Segments = 7, Color = Color3.fromRGB(240, 170, 70), BeaconHeight = 0, RarityPattern = { "Common", "Uncommon", "Uncommon", "Uncommon", "Rare", "Rare", "Epic", "Epic" } },
	{ Key = "Jungle", Name = "Jungle", Emoji = "🌴", Segments = 7, Color = Color3.fromRGB(40, 160, 80), BeaconHeight = 40, RarityPattern = { "Uncommon", "Uncommon", "Uncommon", "Rare", "Rare", "Epic", "Epic", "Legendary" } },
	{ Key = "Ocean", Name = "Ocean", Emoji = "🌊", Segments = 7, Color = Color3.fromRGB(60, 170, 240), BeaconHeight = 60, RarityPattern = { "Uncommon", "Uncommon", "Rare", "Rare", "Epic", "Epic", "Legendary", "Legendary" } },
	{ Key = "Mountains", Name = "Mountains", Emoji = "🏔️", Segments = 8, Color = Color3.fromRGB(150, 150, 190), BeaconHeight = 140, RarityPattern = { "Uncommon", "Rare", "Rare", "Epic", "Epic", "Legendary", "Legendary", "Mythic" } },
	{ Key = "Taiga", Name = "Taiga", Emoji = "🌲", Segments = 9, Color = Color3.fromRGB(70, 150, 125), BeaconHeight = 160, RarityPattern = { "Rare", "Rare", "Epic", "Epic", "Legendary", "Legendary", "Mythic", "Mythic" } },
	{ Key = "Winter", Name = "Winter", Emoji = "❄️", Segments = 10, Color = Color3.fromRGB(190, 230, 255), BeaconHeight = 190, RarityPattern = { "Rare", "Epic", "Epic", "Legendary", "Legendary", "Mythic", "Mythic", "Secret" } },
	{ Key = "PrehistoricForest", Name = "Prehistoric Forest", Emoji = "🦖", Segments = 11, Color = Color3.fromRGB(150, 120, 70), BeaconHeight = 220, RarityPattern = { "Epic", "Epic", "Legendary", "Legendary", "Mythic", "Mythic", "Secret", "Secret" } },
	{ Key = "DeepWaters", Name = "Deep Waters", Emoji = "🐙", Segments = 12, Color = Color3.fromRGB(40, 95, 220), BeaconHeight = 280, RarityPattern = { "Epic", "Legendary", "Legendary", "Mythic", "Mythic", "Secret", "Secret", "Divine" } },
	{ Key = "Hell", Name = "Hell", Emoji = "🔥", Segments = 14, Color = Color3.fromRGB(240, 60, 45), BeaconHeight = 340, RarityPattern = { "Legendary", "Legendary", "Mythic", "Mythic", "Secret", "Secret", "Divine", "Divine" } },
	{ Key = "AncientRuins", Name = "Ancient Ruins", Emoji = "🏛️", Segments = 16, Color = Color3.fromRGB(240, 200, 110), BeaconHeight = 380, RarityPattern = { "Legendary", "Mythic", "Mythic", "Secret", "Secret", "Divine", "Divine", "Celestial" } },
	{ Key = "MythicalParadise", Name = "Mythical Paradise", Emoji = "🌈", Segments = 20, Color = Color3.fromRGB(255, 130, 255), BeaconHeight = 450, RarityPattern = { "Mythic", "Mythic", "Secret", "Secret", "Divine", "Divine", "Celestial", "Celestial" } },
	{ Key = "ShadowRealm", Name = "Shadow Realm", Emoji = "🌑", Segments = 35, Color = Color3.fromRGB(160, 100, 255), BeaconHeight = 500, RarityPattern = { "Mythic", "Secret", "Secret", "Divine", "Divine", "Celestial", "Celestial", "Eternal" } },
	{ Key = "HarvestFields", Name = "Harvest Fields", Emoji = "🌾", Segments = 45, Color = Color3.fromRGB(255, 165, 45), BeaconHeight = 540, RarityPattern = { "Secret", "Secret", "Divine", "Divine", "Celestial", "Celestial", "Eternal", "Eternal" } },
	{ Key = "PhantomHarbor", Name = "Phantom Harbor", Emoji = "⚓", Segments = 45, Color = Color3.fromRGB(80, 235, 220), BeaconHeight = 580, RarityPattern = { "Secret", "Divine", "Divine", "Celestial", "Celestial", "Eternal", "Eternal", "Cosmic" } },
	{ Key = "NuclearWasteland", Name = "Nuclear Wasteland", Emoji = "☢️", Segments = 72, Color = Color3.fromRGB(140, 255, 60), BeaconHeight = 640, RarityPattern = { "Divine", "Divine", "Celestial", "Celestial", "Celestial", "Eternal", "Eternal", "Eternal", "Cosmic", "Cosmic", "Supreme", "Supreme" } },
	{ Key = "CursedCarnival", Name = "Cursed Carnival", Emoji = "🎪", Segments = 72, Color = Color3.fromRGB(220, 60, 175), BeaconHeight = 700, RarityPattern = { "Celestial", "Celestial", "Eternal", "Eternal", "Eternal", "Eternal", "Cosmic", "Cosmic", "Supreme", "Supreme", "Supreme", "Supreme" } },
	{ Key = "EclipseKingdom", Name = "Eclipse Kingdom", Emoji = "👑", Segments = 72, Color = Color3.fromRGB(255, 215, 70), BeaconHeight = 780, RarityPattern = { "Eternal", "Eternal", "Cosmic", "Cosmic", "Cosmic", "Cosmic", "Supreme", "Supreme", "Supreme", "Supreme", "Sovereign", "Sovereign" } },
}

AreasConfig.ByKey = {}
AreasConfig.IndexByKey = {}

local startDist = AreasConfig.StartGap
for i, area in ipairs(AreasConfig.List) do
	area.Index = i
	area.Length = area.Segments * AreasConfig.SegmentLength
	area.StartDistance = startDist
	startDist += area.Length
	AreasConfig.ByKey[area.Key] = area
	AreasConfig.IndexByKey[area.Key] = i
end
AreasConfig.TotalDistance = startDist

-- Map each zone onto the visual mountain slope so early zones aren't cramped and deep zones stay visible from summit
local totalVisualZ = GameConfig.SlopeStartZ - GameConfig.SlopeEndZ -- positive magnitude
local totalVisualY = GameConfig.SlopeStartY - GameConfig.SlopeEndY -- positive drop

local weightSum = 0
local weights: { number } = {}
for i, area in ipairs(AreasConfig.List) do
	-- Smooth visual compression: early zones stay roomy, late 72-segment zones compress gracefully
	local w = math.sqrt(area.Segments) + 1.5
	weights[i] = w
	weightSum += w
end

local curZ = GameConfig.SlopeStartZ
local curY = GameConfig.SlopeStartY
for i, area in ipairs(AreasConfig.List) do
	local frac = weights[i] / weightSum
	area.VisualStartZ = curZ
	area.VisualStartY = curY
	curZ -= totalVisualZ * frac
	curY -= totalVisualY * frac
	area.VisualEndZ = curZ
	area.VisualEndY = curY
end

function AreasConfig.ProgressForDistance(distance: number): number
	local list = AreasConfig.List
	if distance <= list[1].StartDistance then
		return 0
	end
	for i = #list, 1, -1 do
		local area = list[i]
		if area.StartDistance <= distance then
			return (i - 1) + math.min((distance - area.StartDistance) / area.Length, 1)
		end
	end
	return 0
end

function AreasConfig.Get(index: number)
	return AreasConfig.List[index]
end

function AreasConfig.Count(): number
	return #AreasConfig.List
end

return AreasConfig
