--!strict
local MutationsConfig = {}

MutationsConfig.List = {
	{ Name = "None", Chance = 0.793, Multiplier = 1.0, Rollable = false, Color = Color3.fromRGB(255, 255, 255) },
	{ Name = "Gold", Chance = 0.13, Multiplier = 1.5, Rollable = true, Color = Color3.fromRGB(255, 205, 40) },
	{ Name = "Diamond", Chance = 0.04, Multiplier = 3.0, Rollable = true, Color = Color3.fromRGB(90, 225, 255) },
	{ Name = "Emerald", Chance = 0.02, Multiplier = 5.0, Rollable = true, Color = Color3.fromRGB(80, 255, 120) },
	{ Name = "Ruby", Chance = 0.01, Multiplier = 10.0, Rollable = true, Color = Color3.fromRGB(255, 70, 100) },
	{ Name = "Rainbow", Chance = 0.005, Multiplier = 20.0, Rollable = true, Color = Color3.fromRGB(255, 110, 220) },
	{ Name = "Void", Chance = 0.002, Multiplier = 35.0, Rollable = true, Color = Color3.fromRGB(150, 70, 255) },
}

MutationsConfig.Size = {
	Chance = 0.20,
	ChanceStep = 0.05,
	MaxChance = 0.40,
	Step = 1.5,
	IncomeExponent = 1.8,
	MaxSteps = 40,
	Titles = {
		{ Name = "BIG", Color = Color3.fromRGB(255, 255, 255) },
		{ Name = "LARGE", Color = Color3.fromRGB(255, 255, 255) },
		{ Name = "HUGE", Color = Color3.fromRGB(255, 200, 80) },
		{ Name = "COLOSSAL", Color = Color3.fromRGB(255, 140, 60) },
		{ Name = "GIGANTIC", Color = Color3.fromRGB(255, 90, 70) },
		{ Name = "TITANIC", Color = Color3.fromRGB(255, 70, 140) },
		{ Name = "MONSTROUS", Color = Color3.fromRGB(200, 90, 255) },
		{ Name = "COSMIC", Color = Color3.fromRGB(120, 170, 255) },
		{ Name = "INFINITE", Color = Color3.fromRGB(170, 255, 255) },
	},
}

MutationsConfig.ByName = {}
for _, mut in ipairs(MutationsConfig.List) do
	MutationsConfig.ByName[mut.Name] = mut
end

function MutationsConfig.Get(name: string?)
	if name and MutationsConfig.ByName[name] then
		return MutationsConfig.ByName[name]
	end
	return MutationsConfig.List[1]
end

return MutationsConfig
