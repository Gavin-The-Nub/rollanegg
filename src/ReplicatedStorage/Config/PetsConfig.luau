--!strict
local AreasConfig = require(script.Parent.AreasConfig)
local RarityConfig = require(script.Parent.RarityConfig)

local PetsConfig = {}

export type PetTemplate = {
	Name: string,
	ModelName: string,
	Income: number,
	Weight: number,
}

-- Named pet templates aligned 1:1 with ReplicatedStorage.Animals across all 19 zones
local AREA_PETS: { [string]: { PetTemplate } } = {
	Forest = {
		{ Name = "Snail", ModelName = "Snail", Income = 1, Weight = 0.025 },
		{ Name = "Frog", ModelName = "Frog", Income = 2, Weight = 0.03 },
		{ Name = "Bunny", ModelName = "Bunny", Income = 3, Weight = 1.8 },
		{ Name = "Owl", ModelName = "Owl", Income = 5, Weight = 1.4 },
		{ Name = "Kookaburra", ModelName = "Kookaburra", Income = 8, Weight = 0.35 },
		{ Name = "Badger", ModelName = "Badger", Income = 12, Weight = 12 },
		{ Name = "Cow", ModelName = "Cow", Income = 18, Weight = 700 },
		{ Name = "Pony", ModelName = "Pony", Income = 25, Weight = 300 },
	},
	Savana = {
		{ Name = "Ostrich", ModelName = "Ostrich", Income = 40, Weight = 110 },
		{ Name = "Quokka", ModelName = "Quokka", Income = 80, Weight = 3 },
		{ Name = "Giraffe", ModelName = "Giraffee", Income = 120, Weight = 1100 },
		{ Name = "Hyena", ModelName = "Hyena", Income = 200, Weight = 60 },
		{ Name = "Zebra", ModelName = "Zebra", Income = 320, Weight = 350 },
		{ Name = "Aardvark", ModelName = "Aardvark", Income = 480, Weight = 60 },
		{ Name = "Elephant", ModelName = "Elephant", Income = 720, Weight = 5000 },
		{ Name = "Lion", ModelName = "Lion", Income = 1000, Weight = 190 },
	},
	Desert = {
		{ Name = "Hamster", ModelName = "Hamster", Income = 1500, Weight = 0.12 },
		{ Name = "Vulture", ModelName = "StymphalianBird", Income = 3000, Weight = 4 },
		{ Name = "Emu", ModelName = "Emu", Income = 4500, Weight = 40 },
		{ Name = "Snake", ModelName = "Snake", Income = 7500, Weight = 2.5 },
		{ Name = "Dingo", ModelName = "Dingo", Income = 12000, Weight = 16 },
		{ Name = "Jackal", ModelName = "Jackal", Income = 18000, Weight = 10 },
		{ Name = "Horse", ModelName = "Horse", Income = 27000, Weight = 500 },
		{ Name = "Kangaroo", ModelName = "Kangaroo", Income = 38000, Weight = 60 },
	},
	Jungle = {
		{ Name = "Lizard", ModelName = "Lizard", Income = 60000, Weight = 0.3 },
		{ Name = "Bat", ModelName = "Bat", Income = 120000, Weight = 0.05 },
		{ Name = "Parrot", ModelName = "Parrot", Income = 180000, Weight = 0.9 },
		{ Name = "Koala", ModelName = "Koala", Income = 300000, Weight = 9 },
		{ Name = "Cobra", ModelName = "Cobra", Income = 480000, Weight = 6 },
		{ Name = "Crocodile", ModelName = "Crocodile", Income = 720000, Weight = 500 },
		{ Name = "Tiger", ModelName = "Tiger", Income = 1100000, Weight = 220 },
		{ Name = "Gorilla", ModelName = "Gorilla", Income = 1500000, Weight = 160 },
	},
	Ocean = {
		{ Name = "Crab", ModelName = "Crab", Income = 2500000, Weight = 0.5 },
		{ Name = "Turtle", ModelName = "Turtle", Income = 5000000, Weight = 150 },
		{ Name = "Jellyfish", ModelName = "Jellyfish", Income = 7500000, Weight = 2 },
		{ Name = "Goblin Shark", ModelName = "GoblinShark", Income = 12000000, Weight = 200 },
		{ Name = "Seahorse", ModelName = "Seahorse", Income = 20000000, Weight = 0.008 },
		{ Name = "Mantis Shrimp", ModelName = "MantisShrimp", Income = 30000000, Weight = 0.1 },
		{ Name = "Leafy Sea Dragon", ModelName = "LeafySeaDragon", Income = 45000000, Weight = 0.08 },
		{ Name = "Seal", ModelName = "Seal", Income = 62000000, Weight = 120 },
	},
	Mountains = {
		{ Name = "Llama", ModelName = "Llama", Income = 100000000, Weight = 130 },
		{ Name = "Guinea Pig", ModelName = "GuiennaPig", Income = 200000000, Weight = 1 },
		{ Name = "Roc", ModelName = "Roc", Income = 300000000, Weight = 1500 },
		{ Name = "Capybara", ModelName = "Capybara", Income = 500000000, Weight = 50 },
		{ Name = "Thunderbird", ModelName = "Thunderbird", Income = 800000000, Weight = 400 },
		{ Name = "Bull", ModelName = "Bull", Income = 1200000000, Weight = 900 },
		{ Name = "Yak", ModelName = "Yak", Income = 1800000000, Weight = 700 },
		{ Name = "Griffin", ModelName = "Griffin", Income = 2500000000, Weight = 600 },
	},
	Taiga = {
		{ Name = "Honey Badger", ModelName = "HoneyBadger", Income = 4000000000, Weight = 10 },
		{ Name = "Cockatrice", ModelName = "Cockatrice", Income = 8000000000, Weight = 30 },
		{ Name = "Caracal", ModelName = "Caracal", Income = 12000000000, Weight = 14 },
		{ Name = "Wolf", ModelName = "Wolf", Income = 20000000000, Weight = 45 },
		{ Name = "Jackalope", ModelName = "Jackalope", Income = 32000000000, Weight = 3 },
		{ Name = "Bear", ModelName = "Bear", Income = 48000000000, Weight = 300 },
		{ Name = "Kitsune", ModelName = "Kitsune", Income = 72000000000, Weight = 8 },
		{ Name = "Fenrir", ModelName = "Fenrir", Income = 100000000000, Weight = 800 },
	},
	Winter = {
		{ Name = "Husky", ModelName = "GoldenRetriver", Income = 150000000000, Weight = 32 },
		{ Name = "Goat", ModelName = "Goat", Income = 300000000000, Weight = 60 },
		{ Name = "Tanuki", ModelName = "Tanuki", Income = 450000000000, Weight = 6 },
		{ Name = "Caladrius", ModelName = "Caladrius", Income = 750000000000, Weight = 2 },
		{ Name = "Polar Bear", ModelName = "Polar Bear", Income = 1200000000000, Weight = 450 },
		{ Name = "Mammoth", ModelName = "Mamoth", Income = 1800000000000, Weight = 6000 },
		{ Name = "Lindworm", ModelName = "Lindworm", Income = 2700000000000, Weight = 900 },
		{ Name = "Sabertooth Tiger", ModelName = "SaberToothedTiger", Income = 3800000000000, Weight = 300 },
	},
	PrehistoricForest = {
		{ Name = "Pterodactyl", ModelName = "Pterodactyl", Income = 6000000000000, Weight = 20 },
		{ Name = "Triceratops", ModelName = "Triceratops", Income = 12000000000000, Weight = 8000 },
		{ Name = "Dimetrodon", ModelName = "Dimetrodon", Income = 18000000000000, Weight = 200 },
		{ Name = "Gallimimus", ModelName = "Gallimimus", Income = 30000000000000, Weight = 450 },
		{ Name = "Brachiosaurus", ModelName = "Brachiosaurus", Income = 48000000000000, Weight = 40000 },
		{ Name = "Spinosaurus", ModelName = "Spinosaurus", Income = 72000000000000, Weight = 7000 },
		{ Name = "T-Rex", ModelName = "T-Rex", Income = 110000000000000, Weight = 8000 },
		{ Name = "Velociraptor", ModelName = "Velicoraptor", Income = 150000000000000, Weight = 15 },
	},
	DeepWaters = {
		{ Name = "Anglerfish", ModelName = "Anglerfish", Income = 250000000000000, Weight = 25 },
		{ Name = "Swordfish", ModelName = "Swordfish", Income = 500000000000000, Weight = 200 },
		{ Name = "Shark", ModelName = "Shark", Income = 750000000000000, Weight = 1000 },
		{ Name = "Whale", ModelName = "Whale", Income = 1200000000000000, Weight = 40000 },
		{ Name = "Megalodon", ModelName = "Megalodon", Income = 2000000000000000, Weight = 50000 },
		{ Name = "Mosasaurus", ModelName = "Mosasaurus", Income = 3000000000000000, Weight = 15000 },
		{ Name = "Kraken", ModelName = "Kraken", Income = 4500000000000000, Weight = 20000 },
		{ Name = "Plesiosaur", ModelName = "Plesiosaur", Income = 6200000000000000, Weight = 700 },
	},
	Hell = {
		{ Name = "Mothman", ModelName = "Mothman", Income = 1e16, Weight = 80 },
		{ Name = "Bunyip", ModelName = "Bunyip", Income = 2e16, Weight = 250 },
		{ Name = "Gargoyle Bat", ModelName = "GargoyleBat", Income = 3e16, Weight = 60 },
		{ Name = "Winged Imp", ModelName = "WingedImp", Income = 5e16, Weight = 25 },
		{ Name = "Manticore", ModelName = "Manticore", Income = 8e16, Weight = 300 },
		{ Name = "Chupacabra", ModelName = "Chupacabra", Income = 1.2e17, Weight = 30 },
		{ Name = "Dullahan", ModelName = "Dullahan", Income = 1.8e17, Weight = 650 },
		{ Name = "Cerberus", ModelName = "Cerberus", Income = 2.5e17, Weight = 200 },
	},
	AncientRuins = {
		{ Name = "Triple Cobra", ModelName = "TripleCobra", Income = 4e17, Weight = 25 },
		{ Name = "Leviathan", ModelName = "Leviathan", Income = 8e17, Weight = 80000 },
		{ Name = "Microraptor", ModelName = "Microraptor", Income = 1.2e18, Weight = 1 },
		{ Name = "Archaeopteryx", ModelName = "Archaeopteryx", Income = 2e18, Weight = 0.8 },
		{ Name = "Qilin", ModelName = "Qilin", Income = 3.2e18, Weight = 350 },
		{ Name = "Sphinx", ModelName = "Sphinx", Income = 4.8e18, Weight = 400 },
		{ Name = "Minotaur", ModelName = "Minotaur", Income = 7.2e18, Weight = 350 },
		{ Name = "Hydra", ModelName = "Hydra", Income = 1e19, Weight = 6000 },
	},
	MythicalParadise = {
		{ Name = "Raiju", ModelName = "Raiju", Income = 1.5e19, Weight = 20 },
		{ Name = "Unicorn", ModelName = "Unicorn", Income = 3e19, Weight = 450 },
		{ Name = "Pegasus", ModelName = "Pegasus", Income = 4.5e19, Weight = 500 },
		{ Name = "Simurgh", ModelName = "Simurgh", Income = 7.5e19, Weight = 900 },
		{ Name = "Amphiptere", ModelName = "Amphiptere", Income = 1.2e20, Weight = 150 },
		{ Name = "Wyvern", ModelName = "Wyvern", Income = 1.8e20, Weight = 1200 },
		{ Name = "Dragon", ModelName = "ClassicDragon", Income = 2.7e20, Weight = 5000 },
		{ Name = "Phoenix", ModelName = "FirePhoenix", Income = 3.8e20, Weight = 25 },
	},
	ShadowRealm = {
		{ Name = "Black Cat", ModelName = "BlackCat", Income = 2.5e23, Weight = 4.5 },
		{ Name = "Cursed Raven", ModelName = "CursedRaven", Income = 5e23, Weight = 1.5 },
		{ Name = "Cursed Owl", ModelName = "CursedOwl", Income = 1e24, Weight = 2.5 },
		{ Name = "Shadow Wolf", ModelName = "ShadowWolf", Income = 2e24, Weight = 70 },
		{ Name = "Phantom Dog", ModelName = "PhantomDog", Income = 4e24, Weight = 35 },
		{ Name = "Hellhound", ModelName = "Hellhound", Income = 8e24, Weight = 350 },
		{ Name = "Shadow Demon", ModelName = "ShadowDemon", Income = 1.6e25, Weight = 300 },
		{ Name = "Nightmare", ModelName = "Nightmare", Income = 3.2e25, Weight = 700 },
	},
	HarvestFields = {
		{ Name = "Raven", ModelName = "RavenHalloween", Income = 2.5000000000000002e28, Weight = 1.5 },
		{ Name = "Zombie Crow", ModelName = "ZombieCrow", Income = 5.0000000000000005e28, Weight = 1.2 },
		{ Name = "Scarecrow", ModelName = "Scarecrow", Income = 1.0000000000000001e29, Weight = 25 },
		{ Name = "Witch's Cat", ModelName = "WitchFamiliarCat", Income = 2.0000000000000002e29, Weight = 4.5 },
		{ Name = "Jack-o'-Lantern", ModelName = "JackOLantern", Income = 4.0000000000000004e29, Weight = 60 },
		{ Name = "Witch", ModelName = "Witch", Income = 8.000000000000001e29, Weight = 60 },
		{ Name = "Pumpkin Golem", ModelName = "Golem", Income = 1.6000000000000001e30, Weight = 900 },
		{ Name = "Headless Horseman", ModelName = "Horseman", Income = 3.2000000000000003e30, Weight = 650 },
	},
	PhantomHarbor = {
		{ Name = "Ghost", ModelName = "Ghost", Income = 2e33, Weight = 0.5 },
		{ Name = "Poltergeist", ModelName = "Poltergeist", Income = 4e33, Weight = 0.8 },
		{ Name = "Wraith", ModelName = "Wraith", Income = 8e33, Weight = 1 },
		{ Name = "Specter", ModelName = "Specter", Income = 1.6e34, Weight = 1.2 },
		{ Name = "Banshee", ModelName = "Banshee", Income = 3.2e34, Weight = 2 },
		{ Name = "Ghostly Horse", ModelName = "GhostlyHorse", Income = 6.4e34, Weight = 300 },
		{ Name = "Lich", ModelName = "Lich", Income = 1.28e35, Weight = 80 },
		{ Name = "Ghost Pirate", ModelName = "GhostPirate", Income = 2.56e35, Weight = 90 },
	},
	NuclearWasteland = {
		{ Name = "Reactor Hound", ModelName = "ReactorHound", Income = 2e38, Weight = 420 },
		{ Name = "Uranium Stag", ModelName = "UraniumStag", Income = 4e38, Weight = 650 },
		{ Name = "Barrel Brute", ModelName = "BarrelBrute", Income = 8e38, Weight = 1600 },
		{ Name = "Sludge Mimic", ModelName = "SludgeMimic", Income = 1.6e39, Weight = 900 },
		{ Name = "Reactor Golem", ModelName = "ReactorGolem", Income = 3.2e39, Weight = 8000 },
		{ Name = "Siren Spire", ModelName = "SirenSpire", Income = 6.4e39, Weight = 2500 },
		{ Name = "Glassback Colossus", ModelName = "GlassbackColossus", Income = 1.28e40, Weight = 12000 },
		{ Name = "Isotope Angel", ModelName = "IsotopeAngel", Income = 2.56e40, Weight = 300 },
		{ Name = "Ferro Wyrm", ModelName = "FerroWyrm", Income = 5.12e40, Weight = 5000 },
		{ Name = "Rad Scarecrow", ModelName = "RadScarecrow", Income = 1.024e41, Weight = 120 },
		{ Name = "Meltdown Idol", ModelName = "MeltdownIdol", Income = 2.048e41, Weight = 9000 },
		{ Name = "Waste Harvester", ModelName = "WasteHarvester", Income = 4.096e41, Weight = 3000 },
	},
	CursedCarnival = {
		{ Name = "Vampire Bat", ModelName = "VampireBat", Income = 3.2e44, Weight = 40 },
		{ Name = "Harlequin Hyena", ModelName = "HarlequinHyena", Income = 6.4e44, Weight = 90 },
		{ Name = "Silverback Gorilla", ModelName = "SilverbackGorilla", Income = 1.2799999999999999e45, Weight = 260 },
		{ Name = "Black Panther", ModelName = "BlackPanther", Income = 2.5599999999999997e45, Weight = 110 },
		{ Name = "Marionette Mantis", ModelName = "MarionetteMantis", Income = 5.1199999999999994e45, Weight = 180 },
		{ Name = "Ironhide Rhino", ModelName = "IronhideRhino", Income = 1.0239999999999999e46, Weight = 3200 },
		{ Name = "Phantom Tiger", ModelName = "PhantomTiger", Income = 2.0479999999999998e46, Weight = 280 },
		{ Name = "Spectral Mammoth", ModelName = "SpectralMammoth", Income = 4.0959999999999996e46, Weight = 7000 },
		{ Name = "Nightmare Griffin", ModelName = "NightmareGriffin", Income = 8.191999999999999e46, Weight = 600 },
		{ Name = "Circus Chimera", ModelName = "CircusChimera", Income = 1.6383999999999998e47, Weight = 900 },
		{ Name = "Ringmaster Revenant", ModelName = "RingmasterRevenant", Income = 3.2767999999999996e47, Weight = 150 },
		{ Name = "Dreadmane Behemoth", ModelName = "DreadmaneBehemoth", Income = 6.553599999999999e47, Weight = 14000 },
	},
	EclipseKingdom = {
		{ Name = "Sunspot Jerboa", ModelName = "SunspotJerboa", Income = 5.12e50, Weight = 6 },
		{ Name = "Crescent Ibis", ModelName = "CrescentIbis", Income = 1.024e51, Weight = 14 },
		{ Name = "Lantern Pangolin", ModelName = "LanternPangolin", Income = 2.048e51, Weight = 120 },
		{ Name = "Crown Ibex", ModelName = "CrownIbex", Income = 4.096e51, Weight = 140 },
		{ Name = "Moondial Ram", ModelName = "MoondialRam", Income = 8.192e51, Weight = 320 },
		{ Name = "Orrery Crane", ModelName = "OrreryCrane", Income = 1.6384e52, Weight = 40 },
		{ Name = "Veilwing Lynx", ModelName = "VeilwingLynx", Income = 3.2768e52, Weight = 160 },
		{ Name = "Gilded Hippocampus", ModelName = "GildedHippocampus", Income = 6.5536e52, Weight = 900 },
		{ Name = "Corona Salamander", ModelName = "CoronaSalamander", Income = 1.31072e53, Weight = 260 },
		{ Name = "Royal Lamassu", ModelName = "RoyalLamassu", Income = 2.62144e53, Weight = 4200 },
		{ Name = "Crownbreaker Aurochs", ModelName = "CrownbreakerAurochs", Income = 5.24288e53, Weight = 6500 },
		{ Name = "Eclipse Dragon", ModelName = "EclipseDragon", Income = 1.048576e54, Weight = 12000 },
	},
}

PetsConfig.List = {}
PetsConfig.ByArea = {}

for _, area in ipairs(AreasConfig.List) do
	local templates = AREA_PETS[area.Key]
	local areaList = {}
	PetsConfig.ByArea[area.Key] = areaList
	for rank, petTpl in ipairs(templates) do
		local rarity = area.RarityPattern[rank] or area.RarityPattern[#area.RarityPattern]
		local income = petTpl.Income
		local entry = {
			Id = area.Key .. "_" .. petTpl.ModelName,
			Name = petTpl.Name,
			ModelName = petTpl.ModelName,
			Area = area.Key,
			Rank = rank,
			Rarity = rarity,
			Income = income,
			Weight = petTpl.Weight,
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