--!strict
local MutationsConfig = {}

MutationsConfig.List = {
	{ Name = "None", Chance = 0.802, Multiplier = 1.0, Color = Color3.fromRGB(255, 255, 255) },
	{ Name = "Gold", Chance = 0.13, Multiplier = 1.5, Color = Color3.fromRGB(255, 205, 40) },
	{ Name = "Diamond", Chance = 0.05, Multiplier = 2.5, Color = Color3.fromRGB(120, 230, 255) },
	{ Name = "Rainbow", Chance = 0.015, Multiplier = 5.0, Color = Color3.fromRGB(255, 110, 220) },
	{ Name = "Void", Chance = 0.003, Multiplier = 10.0, Color = Color3.fromRGB(150, 70, 255) },
}

MutationsConfig.ByName = {}
for _, mut in ipairs(MutationsConfig.List) do
	MutationsConfig.ByName[mut.Name] = mut
end

function MutationsConfig.Get(name: string)
	return MutationsConfig.ByName[name] or MutationsConfig.List[1]
end

return MutationsConfig
