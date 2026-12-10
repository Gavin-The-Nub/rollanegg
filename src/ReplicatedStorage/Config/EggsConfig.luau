--!strict
local EggsConfig = {}

EggsConfig.List = {
	{
		Id = "BasicEgg",
		Name = "Basic Egg",
		ModelName = "BasicEgg",
		Price = 25,
		PowerMultiplier = 1.0,
		LuckBonus = 0.0,
		Color = Color3.fromRGB(245, 240, 225),
		AccentColor = Color3.fromRGB(185, 175, 155),
		Description = "Classic mountain-rolling egg.",
	},
	{
		Id = "SpottedEgg",
		Name = "Spotted Egg",
		ModelName = "SpottedEgg",
		Price = 250,
		PowerMultiplier = 1.15,
		LuckBonus = 0.12,
		Color = Color3.fromRGB(180, 235, 165),
		AccentColor = Color3.fromRGB(60, 155, 70),
		Description = "Rolls 15% farther with +12% rarity luck.",
	},
	{
		Id = "GoldenEgg",
		Name = "Golden Egg",
		ModelName = "GoldenEgg",
		Price = 4000,
		PowerMultiplier = 1.35,
		LuckBonus = 0.28,
		Color = Color3.fromRGB(255, 215, 70),
		AccentColor = Color3.fromRGB(215, 140, 10),
		Description = "Heavy gilded shell built for deep slopes.",
	},
	{
		Id = "CrystalEgg",
		Name = "Crystal Egg",
		ModelName = "CrystalEgg",
		Price = 85000,
		PowerMultiplier = 1.6,
		LuckBonus = 0.5,
		Color = Color3.fromRGB(115, 220, 255),
		AccentColor = Color3.fromRGB(45, 120, 245),
		Description = "Aerodynamic prism shell with +50% luck.",
	},
	{
		Id = "ObsidianEgg",
		Name = "Obsidian Egg",
		ModelName = "ObsidianEgg",
		Price = 2500000,
		PowerMultiplier = 1.9,
		LuckBonus = 0.8,
		Color = Color3.fromRGB(60, 40, 85),
		AccentColor = Color3.fromRGB(190, 75, 255),
		Description = "Volcanic core egg that tears into Mythic zones.",
	},
	{
		Id = "DivineEgg",
		Name = "Divine Egg",
		ModelName = "DivineEgg",
		Price = 100000000,
		PowerMultiplier = 2.3,
		LuckBonus = 1.25,
		Color = Color3.fromRGB(255, 248, 190),
		AccentColor = Color3.fromRGB(255, 195, 35),
		Description = "Radiant celestial shell with +125% rarity luck.",
	},
}

EggsConfig.ById = {}
for i, egg in ipairs(EggsConfig.List) do
	egg.Order = i
	EggsConfig.ById[egg.Id] = egg
end

function EggsConfig.Get(eggId: string)
	return EggsConfig.ById[eggId]
end

return EggsConfig
