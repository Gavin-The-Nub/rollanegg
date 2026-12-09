--!strict
local AreasConfig = require(script.Parent.AreasConfig)
local RarityConfig = require(script.Parent.RarityConfig)

local PetsConfig = {}

-- Named pet templates per area matching the 19 zones of AreasConfig
local AREA_PET_NAMES: { [string]: { string } } = {
	Forest = { "Snail", "Frog", "Bunny", "Owl", "Kookaburra", "Badger", "Cow", "Pony" },
	Savana = { "Ostrich", "Quokka", "Giraffe", "Hyena", "Zebra", "Gazelle", "Rhino", "Lion" },
	Desert = { "Hamster", "DesertHawk", "Emu", "Camel", "Meerkat", "Scorpion", "Vulture", "Kangaroo" },
	Jungle = { "Lizard", "Bat", "Parrot", "Toucan", "Sloth", "Jaguar", "Panther", "Gorilla" },
	Ocean = { "Crab", "Turtle", "Jellyfish", "Dolphin", "Octopus", "Manta", "Orca", "Seal" },
	Mountains = { "Llama", "MountainGoat", "Roc", "Yak", "SnowLeopard", "Eagle", "Yeti", "Griffin" },
	Taiga = { "HoneyBadger", "Cockatrice", "Caracal", "Lynx", "Moose", "Wolverine", "DireWolf", "Fenrir" },
	Winter = { "Husky", "AlpineGoat", "Tanuki", "SnowFox", "Penguin", "PolarBear", "Walrus", "Sabertooth" },
	PrehistoricForest = { "Pterodactyl", "Triceratops", "Dimetrodon", "Stegosaurus", "Ankylosaur", "Spinosaurus", "TRex", "Velociraptor" },
	DeepWaters = { "Anglerfish", "Swordfish", "Shark", "Nautilus", "Moray", "GiantSquid", "Kraken", "Plesiosaur" },
	Hell = { "Mothman", "Bunyip", "GargoyleBat", "Imp", "Hellhound", "MagmaWyrm", "Phoenix", "Cerberus" },
	AncientRuins = { "TripleCobra", "Leviathan", "Microraptor", "Scarab", "Sphinx", "Golem", "Basilisk", "Hydra" },
	MythicalParadise = { "Raiju", "Unicorn", "Pegasus", "Kitsune", "Kirin", "Dragon", "Seraph", "FirePhoenix" },
	ShadowRealm = { "BlackCat", "CursedRaven", "CursedOwl", "ShadowWolf", "WraithHound", "DreadBat", "ShadeWyvern", "Nightmare" },
	HarvestFields = { "Crow", "ZombieCrow", "Scarecrow", "PumpkinBat", "ReaperOwl", "BrambleStag", "HarvestGoose", "Horseman" },
	PhantomHarbor = { "Ghost", "Poltergeist", "Wraith", "Siren", "SeaSpecter", "BoneShark", "DreadKraken", "GhostPirate" },
	NuclearWasteland = { "ReactorHound", "UraniumStag", "BarrelBrute", "GlowRat", "SludgeToad", "RadScorpion", "CobaltMoth", "PlasmaLynx", "CoreGolem", "MeltdownWyrm", "IsotopeDrake", "WasteHarvester" },
	CursedCarnival = { "VampireBat", "HarlequinHyena", "Silverback", "JesterFox", "CursedLion", "PuppetBear", "CircusTiger", "MirrorOwl", "TicketDrake", "CarouselPegasus", "RingmasterPhantom", "DreadBehemoth" },
	EclipseKingdom = { "SunspotJerboa", "CrescentIbis", "LanternPangolin", "UmbraFox", "SolarRam", "MoonOwl", "StarLion", "TwilightStag", "AstralGriffin", "CoronaWyrm", "RoyalLamassu", "EclipseDragon" },
}

PetsConfig.List = {}
PetsConfig.ByArea = {}

for areaIdx, area in ipairs(AreasConfig.List) do
	local names = AREA_PET_NAMES[area.Key]
	local areaList = {}
	PetsConfig.ByArea[area.Key] = areaList
	local baseAreaIncome = 40 ^ (areaIdx - 1)
	if areaIdx == 1 then
		baseAreaIncome = 1
	elseif areaIdx == 2 then
		baseAreaIncome = 40
	elseif areaIdx == 3 then
		baseAreaIncome = 1500
	end

	for rank, petName in ipairs(names) do
		local rarity = area.RarityPattern[rank] or area.RarityPattern[#area.RarityPattern]
		local rarityIdx = RarityConfig.IndexOf(rarity)
		local income = math.max(1, math.floor(baseAreaIncome * (1 + (rank - 1) * 0.65) * (1 + (rarityIdx - 1) * 0.25)))
		local entry = {
			Id = area.Key .. "_" .. petName,
			Name = petName,
			Area = area.Key,
			Rank = rank,
			Rarity = rarity,
			Income = income,
			Color = area.Color,
		}
		PetsConfig.List[entry.Id] = entry
		table.insert(areaList, entry)
	end
end

function PetsConfig.Get(petId: string)
	return PetsConfig.List[petId]
end

function PetsConfig.GetForZoneAndRarity(areaKey: string, rarity: string)
	local areaList = PetsConfig.ByArea[areaKey]
	if not areaList then
		return {}
	end
	local matches = {}
	for _, pet in ipairs(areaList) do
		if pet.Rarity == rarity then
			table.insert(matches, pet)
		end
	end
	if #matches == 0 then
		return areaList
	end
	return matches
end

return PetsConfig
