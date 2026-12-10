--!strict
local AreasConfig = require(script.Parent.AreasConfig)
local RarityConfig = require(script.Parent.RarityConfig)

local PetsConfig = {}

export type PetTemplate = {
	Name: string,
	ModelName: string,
}

-- Named pet templates aligned 1:1 with ReplicatedStorage.Animals across all 19 zones
local AREA_PETS: { [string]: { PetTemplate } } = {
	Forest = {
		{ Name = "Snail", ModelName = "Snail" },
		{ Name = "Frog", ModelName = "Frog" },
		{ Name = "Bunny", ModelName = "Bunny" },
		{ Name = "Owl", ModelName = "Owl" },
		{ Name = "Kookaburra", ModelName = "Kookaburra" },
		{ Name = "Badger", ModelName = "Badger" },
		{ Name = "Cow", ModelName = "Cow" },
		{ Name = "Pony", ModelName = "Pony" },
	},
	Savana = {
		{ Name = "Ostrich", ModelName = "Ostrich" },
		{ Name = "Quokka", ModelName = "Quokka" },
		{ Name = "Giraffe", ModelName = "Giraffee" },
		{ Name = "Hyena", ModelName = "Hyena" },
		{ Name = "Zebra", ModelName = "Zebra" },
		{ Name = "Aardvark", ModelName = "Aardvark" },
		{ Name = "Elephant", ModelName = "Elephant" },
		{ Name = "Lion", ModelName = "Lion" },
	},
	Desert = {
		{ Name = "Hamster", ModelName = "Hamster" },
		{ Name = "Vulture", ModelName = "StymphalianBird" },
		{ Name = "Emu", ModelName = "Emu" },
		{ Name = "Snake", ModelName = "Snake" },
		{ Name = "Dingo", ModelName = "Dingo" },
		{ Name = "Jackal", ModelName = "Jackal" },
		{ Name = "Horse", ModelName = "Horse" },
		{ Name = "Kangaroo", ModelName = "Kangaroo" },
	},
	Jungle = {
		{ Name = "Lizard", ModelName = "Lizard" },
		{ Name = "Bat", ModelName = "Bat" },
		{ Name = "Parrot", ModelName = "Parrot" },
		{ Name = "Koala", ModelName = "Koala" },
		{ Name = "Cobra", ModelName = "Cobra" },
		{ Name = "Crocodile", ModelName = "Crocodile" },
		{ Name = "Tiger", ModelName = "Tiger" },
		{ Name = "Gorilla", ModelName = "Gorilla" },
	},
	Ocean = {
		{ Name = "Crab", ModelName = "Crab" },
		{ Name = "Turtle", ModelName = "Turtle" },
		{ Name = "Jellyfish", ModelName = "Jellyfish" },
		{ Name = "Goblin Shark", ModelName = "GoblinShark" },
		{ Name = "Seahorse", ModelName = "Seahorse" },
		{ Name = "Mantis Shrimp", ModelName = "MantisShrimp" },
		{ Name = "Leafy Sea Dragon", ModelName = "LeafySeaDragon" },
		{ Name = "Seal", ModelName = "Seal" },
	},
	Mountains = {
		{ Name = "Llama", ModelName = "Llama" },
		{ Name = "Guinea Pig", ModelName = "GuiennaPig" },
		{ Name = "Roc", ModelName = "Roc" },
		{ Name = "Capybara", ModelName = "Capybara" },
		{ Name = "Thunderbird", ModelName = "Thunderbird" },
		{ Name = "Bull", ModelName = "Bull" },
		{ Name = "Yak", ModelName = "Yak" },
		{ Name = "Griffin", ModelName = "Griffin" },
	},
	Taiga = {
		{ Name = "Honey Badger", ModelName = "HoneyBadger" },
		{ Name = "Cockatrice", ModelName = "Cockatrice" },
		{ Name = "Caracal", ModelName = "Caracal" },
		{ Name = "Wolf", ModelName = "Wolf" },
		{ Name = "Jackalope", ModelName = "Jackalope" },
		{ Name = "Bear", ModelName = "Bear" },
		{ Name = "Kitsune", ModelName = "Kitsune" },
		{ Name = "Fenrir", ModelName = "Fenrir" },
	},
	Winter = {
		{ Name = "Husky", ModelName = "GoldenRetriver" },
		{ Name = "Goat", ModelName = "Goat" },
		{ Name = "Tanuki", ModelName = "Tanuki" },
		{ Name = "Caladrius", ModelName = "Caladrius" },
		{ Name = "Polar Bear", ModelName = "Polar Bear" },
		{ Name = "Mammoth", ModelName = "Mamoth" },
		{ Name = "Lindworm", ModelName = "Lindworm" },
		{ Name = "Sabertooth Tiger", ModelName = "SaberToothedTiger" },
	},
	PrehistoricForest = {
		{ Name = "Pterodactyl", ModelName = "Pterodactyl" },
		{ Name = "Triceratops", ModelName = "Triceratops" },
		{ Name = "Dimetrodon", ModelName = "Dimetrodon" },
		{ Name = "Gallimimus", ModelName = "Gallimimus" },
		{ Name = "Brachiosaurus", ModelName = "Brachiosaurus" },
		{ Name = "Spinosaurus", ModelName = "Spinosaurus" },
		{ Name = "T-Rex", ModelName = "T-Rex" },
		{ Name = "Velociraptor", ModelName = "Velicoraptor" },
	},
	DeepWaters = {
		{ Name = "Anglerfish", ModelName = "Anglerfish" },
		{ Name = "Swordfish", ModelName = "Swordfish" },
		{ Name = "Shark", ModelName = "Shark" },
		{ Name = "Whale", ModelName = "Whale" },
		{ Name = "Megalodon", ModelName = "Megalodon" },
		{ Name = "Mosasaurus", ModelName = "Mosasaurus" },
		{ Name = "Kraken", ModelName = "Kraken" },
		{ Name = "Plesiosaur", ModelName = "Plesiosaur" },
	},
	Hell = {
		{ Name = "Mothman", ModelName = "Mothman" },
		{ Name = "Bunyip", ModelName = "Bunyip" },
		{ Name = "Gargoyle Bat", ModelName = "GargoyleBat" },
		{ Name = "Winged Imp", ModelName = "WingedImp" },
		{ Name = "Manticore", ModelName = "Manticore" },
		{ Name = "Chupacabra", ModelName = "Chupacabra" },
		{ Name = "Dullahan", ModelName = "Dullahan" },
		{ Name = "Cerberus", ModelName = "Cerberus" },
	},
	AncientRuins = {
		{ Name = "Triple Cobra", ModelName = "TripleCobra" },
		{ Name = "Leviathan", ModelName = "Leviathan" },
		{ Name = "Microraptor", ModelName = "Microraptor" },
		{ Name = "Archaeopteryx", ModelName = "Archaeopteryx" },
		{ Name = "Qilin", ModelName = "Qilin" },
		{ Name = "Sphinx", ModelName = "Sphinx" },
		{ Name = "Minotaur", ModelName = "Minotaur" },
		{ Name = "Hydra", ModelName = "Hydra" },
	},
	MythicalParadise = {
		{ Name = "Raiju", ModelName = "Raiju" },
		{ Name = "Unicorn", ModelName = "Unicorn" },
		{ Name = "Pegasus", ModelName = "Pegasus" },
		{ Name = "Simurgh", ModelName = "Simurgh" },
		{ Name = "Amphiptere", ModelName = "Amphiptere" },
		{ Name = "Wyvern", ModelName = "Wyvern" },
		{ Name = "Dragon", ModelName = "ClassicDragon" },
		{ Name = "Phoenix", ModelName = "FirePhoenix" },
	},
	ShadowRealm = {
		{ Name = "Black Cat", ModelName = "BlackCat" },
		{ Name = "Cursed Raven", ModelName = "CursedRaven" },
		{ Name = "Cursed Owl", ModelName = "CursedOwl" },
		{ Name = "Shadow Wolf", ModelName = "ShadowWolf" },
		{ Name = "Phantom Dog", ModelName = "PhantomDog" },
		{ Name = "Hellhound", ModelName = "Hellhound" },
		{ Name = "Shadow Demon", ModelName = "ShadowDemon" },
		{ Name = "Nightmare", ModelName = "Nightmare" },
	},
	HarvestFields = {
		{ Name = "Raven", ModelName = "RavenHalloween" },
		{ Name = "Zombie Crow", ModelName = "ZombieCrow" },
		{ Name = "Scarecrow", ModelName = "Scarecrow" },
		{ Name = "Witch's Cat", ModelName = "WitchFamiliarCat" },
		{ Name = "Jack-o'-Lantern", ModelName = "JackOLantern" },
		{ Name = "Witch", ModelName = "Witch" },
		{ Name = "Pumpkin Golem", ModelName = "Golem" },
		{ Name = "Headless Horseman", ModelName = "Horseman" },
	},
	PhantomHarbor = {
		{ Name = "Ghost", ModelName = "Ghost" },
		{ Name = "Poltergeist", ModelName = "Poltergeist" },
		{ Name = "Wraith", ModelName = "Wraith" },
		{ Name = "Specter", ModelName = "Specter" },
		{ Name = "Banshee", ModelName = "Banshee" },
		{ Name = "Ghostly Horse", ModelName = "GhostlyHorse" },
		{ Name = "Lich", ModelName = "Lich" },
		{ Name = "Ghost Pirate", ModelName = "GhostPirate" },
	},
	NuclearWasteland = {
		{ Name = "Reactor Hound", ModelName = "ReactorHound" },
		{ Name = "Uranium Stag", ModelName = "UraniumStag" },
		{ Name = "Barrel Brute", ModelName = "BarrelBrute" },
		{ Name = "Sludge Mimic", ModelName = "SludgeMimic" },
		{ Name = "Reactor Golem", ModelName = "ReactorGolem" },
		{ Name = "Siren Spire", ModelName = "SirenSpire" },
		{ Name = "Glassback Colossus", ModelName = "GlassbackColossus" },
		{ Name = "Isotope Angel", ModelName = "IsotopeAngel" },
		{ Name = "Ferro Wyrm", ModelName = "FerroWyrm" },
		{ Name = "Rad Scarecrow", ModelName = "RadScarecrow" },
		{ Name = "Meltdown Idol", ModelName = "MeltdownIdol" },
		{ Name = "Waste Harvester", ModelName = "WasteHarvester" },
	},
	CursedCarnival = {
		{ Name = "Vampire Bat", ModelName = "VampireBat" },
		{ Name = "Harlequin Hyena", ModelName = "HarlequinHyena" },
		{ Name = "Silverback Gorilla", ModelName = "SilverbackGorilla" },
		{ Name = "Black Panther", ModelName = "BlackPanther" },
		{ Name = "Marionette Mantis", ModelName = "MarionetteMantis" },
		{ Name = "Ironhide Rhino", ModelName = "IronhideRhino" },
		{ Name = "Phantom Tiger", ModelName = "PhantomTiger" },
		{ Name = "Spectral Mammoth", ModelName = "SpectralMammoth" },
		{ Name = "Nightmare Griffin", ModelName = "NightmareGriffin" },
		{ Name = "Circus Chimera", ModelName = "CircusChimera" },
		{ Name = "Ringmaster Revenant", ModelName = "RingmasterRevenant" },
		{ Name = "Dreadmane Behemoth", ModelName = "DreadmaneBehemoth" },
	},
	EclipseKingdom = {
		{ Name = "Sunspot Jerboa", ModelName = "SunspotJerboa" },
		{ Name = "Crescent Ibis", ModelName = "CrescentIbis" },
		{ Name = "Lantern Pangolin", ModelName = "LanternPangolin" },
		{ Name = "Crown Ibex", ModelName = "CrownIbex" },
		{ Name = "Moondial Ram", ModelName = "MoondialRam" },
		{ Name = "Orrery Crane", ModelName = "OrreryCrane" },
		{ Name = "Veilwing Lynx", ModelName = "VeilwingLynx" },
		{ Name = "Gilded Hippocampus", ModelName = "GildedHippocampus" },
		{ Name = "Corona Salamander", ModelName = "CoronaSalamander" },
		{ Name = "Royal Lamassu", ModelName = "RoyalLamassu" },
		{ Name = "Crownbreaker Aurochs", ModelName = "CrownbreakerAurochs" },
		{ Name = "Eclipse Dragon", ModelName = "EclipseDragon" },
	},
}

PetsConfig.List = {}
PetsConfig.ByArea = {}

for areaIdx, area in ipairs(AreasConfig.List) do
	local templates = AREA_PETS[area.Key]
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

	for rank, petTpl in ipairs(templates) do
		local rarity = area.RarityPattern[rank] or area.RarityPattern[#area.RarityPattern]
		local rarityIdx = RarityConfig.IndexOf(rarity)
		local income = math.max(1, math.floor(baseAreaIncome * (1 + (rank - 1) * 0.65) * (1 + (rarityIdx - 1) * 0.25)))
		local entry = {
			Id = area.Key .. "_" .. petTpl.ModelName,
			Name = petTpl.Name,
			ModelName = petTpl.ModelName,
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