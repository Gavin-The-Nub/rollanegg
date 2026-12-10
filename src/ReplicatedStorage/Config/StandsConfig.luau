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
	{ Name = "Crimson Bar", XpPerRep = 32768, Price = 170000000000000 },
	{ Name = "Emerald Bar", XpPerRep = 65536, Price = 1200000000000000 },
	{ Name = "Sapphire Bar", XpPerRep = 131072, Price = 7000000000000000 },
	{ Name = "Amethyst Bar", XpPerRep = 262144, Price = 5e16 },
	{ Name = "Inferno Bar", XpPerRep = 524288, Price = 3e17 },
	{ Name = "Blue Flame Bar", XpPerRep = 1048576, Price = 2e18 },
	{ Name = "Holy Bar", XpPerRep = 2097152, Price = 1.2e19 },
	{ Name = "Celestial Bar", XpPerRep = 4194304, Price = 8e19 },
	{ Name = "Void Bar", XpPerRep = 8388608, Price = 5e20 },
	{ Name = "Dragon Bar", XpPerRep = 16777216, Price = 3e21 },
	{ Name = "Aurora Bar", XpPerRep = 33554432, Price = 1.8e22 },
	{ Name = "Galaxy Bar", XpPerRep = 67108864, Price = 1.2e23 },
	{ Name = "Infinity Bar", XpPerRep = 134217728, Price = 7e23 },
	{ Name = "Eclipse Bar", XpPerRep = 268435456, Price = 3e24 },
	{ Name = "Omega Bar", XpPerRep = 536870912, Price = 3e26 },
	{ Name = "Phantom Bar", XpPerRep = 1073741824, Price = 6e27 },
	{ Name = "Nightfall Bar", XpPerRep = 2147483648, Price = 6e28 },
	{ Name = "Eternal Bar", XpPerRep = 4294967296, Price = 5e29 },
	{ Name = "Abyss Bar", XpPerRep = 8589934592, Price = 2.5e30 },
	{ Name = "Scarecrow Bar", XpPerRep = 17179869184, Price = 9e31 },
	{ Name = "Pumpkin Bar", XpPerRep = 34359738368, Price = 1.8e33 },
	{ Name = "Harvest Moon Bar", XpPerRep = 68719476736, Price = 1.8e34 },
	{ Name = "Anchor Bar", XpPerRep = 137438953472, Price = 2.2e36 },
	{ Name = "Ghost Ship Bar", XpPerRep = 274877906944, Price = 4.5e37 },
	{ Name = "Lighthouse Bar", XpPerRep = 549755813888, Price = 4.5e38 },
	{ Name = "Hazard Bar", XpPerRep = 1099511627776, Price = 1.5e41 },
	{ Name = "Toxic Barrel Bar", XpPerRep = 2199023255552, Price = 6e42 },
	{ Name = "Scaffold Bar", XpPerRep = 4398046511104, Price = 6e43 },
	{ Name = "Siren Bar", XpPerRep = 8796093022208, Price = 2.2e44 },
	{ Name = "Cooling Tower Bar", XpPerRep = 17592186044416, Price = 6e44 },
	{ Name = "Reactor Core Bar", XpPerRep = 35184372088832, Price = 2.4e45 },
	{ Name = "Ticket Booth Bar", XpPerRep = 140737488355328, Price = 3.5e47 },
	{ Name = "Balloon Bar", XpPerRep = 281474976710656, Price = 2.2e49 },
	{ Name = "Carousel Bar", XpPerRep = 562949953421312, Price = 1.5e50 },
	{ Name = "Ferris Wheel Bar", XpPerRep = 1125899906842624, Price = 5e50 },
	{ Name = "Big Top Bar", XpPerRep = 2251799813685248, Price = 1.5e51 },
	{ Name = "Ringmaster Bar", XpPerRep = 4503599627370496, Price = 6e51 },
	{ Name = "Castle Gate Bar", XpPerRep = 2.251799813685248e16, Price = 6e53 },
	{ Name = "Sundial Bar", XpPerRep = 4.503599627370496e16, Price = 7.2e55 },
	{ Name = "Moonstone Bar", XpPerRep = 9.007199254740992e16, Price = 7.3e56 },
	{ Name = "Orrery Bar", XpPerRep = 1.8014398509481984e17, Price = 2.1e57 },
	{ Name = "Royal Crest Bar", XpPerRep = 3.602879701896397e17, Price = 7.4e57 },
	{ Name = "Eclipse Throne Bar", XpPerRep = 7.205759403792794e17, Price = 1.9e58 },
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
