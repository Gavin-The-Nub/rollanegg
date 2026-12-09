--!strict
local GameConfig = require(script.Parent.GameConfig)

local FenceConfig = {
	BaseSlots = GameConfig.BasePetSlots,
	Upgrades = {
		{ Slots = 10, Price = 5000, Style = "Wood" },
		{ Slots = 12, Price = 250000, Style = "Iron" },
		{ Slots = 14, Price = 50000000, Style = "Gold" },
		{ Slots = 16, Price = 10000000000, Style = "Diamond" },
	},
}

function FenceConfig.Get(level: number)
	return FenceConfig.Upgrades[level]
end

function FenceConfig.MaxLevel(): number
	return #FenceConfig.Upgrades
end

function FenceConfig.SlotsFor(level: number?): number
	local upg = FenceConfig.Upgrades[level or 0]
	return if upg then upg.Slots else FenceConfig.BaseSlots
end

return FenceConfig
