--!strict
local StandsConfig = {}

StandsConfig.List = {
	{ Name = "Wooden Bar", XpPerRep = 1, Price = 0 },
	{ Name = "Steel Bar", XpPerRep = 2, Price = 50 },
	{ Name = "Gold Bar", XpPerRep = 4, Price = 2000 },
	{ Name = "Cyan Bar", XpPerRep = 8, Price = 12000 },
	{ Name = "Violet Bar", XpPerRep = 16, Price = 100000 },
	{ Name = "Ruby Bar", XpPerRep = 32, Price = 600000 },
	{ Name = "Amber Bar", XpPerRep = 64, Price = 6000000 },
	{ Name = "Chrome Bar", XpPerRep = 128, Price = 38000000 },
	{ Name = "Obsidian Bar", XpPerRep = 256, Price = 320000000 },
	{ Name = "Aqua Neon Bar", XpPerRep = 512, Price = 2000000000 },
	{ Name = "Pink Neon Bar", XpPerRep = 1024, Price = 15000000000 },
	{ Name = "Lime Neon Bar", XpPerRep = 2048, Price = 90000000000 },
	{ Name = "Solar Bar", XpPerRep = 4096, Price = 680000000000 },
	{ Name = "Frost Bar", XpPerRep = 8192, Price = 4200000000000 },
	{ Name = "Magenta Bar", XpPerRep = 16384, Price = 28000000000000 },
	{ Name = "Mythic Bar", XpPerRep = 65536, Price = 1e16 },
	{ Name = "Divine Bar", XpPerRep = 1048576, Price = 1e20 },
	{ Name = "Celestial Bar", XpPerRep = 16777216, Price = 1e25 },
	{ Name = "Eternal Bar", XpPerRep = 268435456, Price = 1e32 },
	{ Name = "Sovereign Bar", XpPerRep = 1e12, Price = 1e42 },
}

for i, v in ipairs(StandsConfig.List) do
	v.Index = i
end

function StandsConfig.Get(index: number)
	return StandsConfig.List[index]
end

function StandsConfig.Count(): number
	return #StandsConfig.List
end

return StandsConfig
