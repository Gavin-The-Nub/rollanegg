--!strict
local AreasConfig = require(script.Parent.AreasConfig)

local LevelConfig = {
	PowerPerLevel = 5,
	FirstThrowMeter = 15,
}

LevelConfig.BaseThrowPower = AreasConfig.List[1].StartDistance + AreasConfig.List[1].Length / AreasConfig.SubAreas / 2 - LevelConfig.FirstThrowMeter
LevelConfig.BaseXp = 32.5
LevelConfig.XpPerArea = 4
LevelConfig.PaceXp = { 0.15, 0.08, 0.3, 0.36, 0.42, 0.5, 0.62, 0.75, 0.9, 1, 1, 1, 1, 1, 1.6, 38.4, 54, 2000, 90000, 2700000 }

function LevelConfig.ThrowPowerForLevel(level: number): number
	return LevelConfig.BaseThrowPower + LevelConfig.PowerPerLevel * (math.max(1, level) - 1)
end

function LevelConfig.LevelForDistance(distance: number): number
	local lvl = math.ceil((distance - LevelConfig.BaseThrowPower) / LevelConfig.PowerPerLevel) + 1
	return math.max(1, lvl)
end

LevelConfig.MaxLevel = LevelConfig.LevelForDistance(AreasConfig.TotalDistance)
local baseProgress = AreasConfig.ProgressForDistance(LevelConfig.ThrowPowerForLevel(1))

function LevelConfig.PaceForProgress(progress: number): number
	local pace = LevelConfig.PaceXp
	local idx = math.clamp(math.floor(progress) + 1, 1, #pace - 1)
	local frac = math.clamp(progress - (idx - 1), 0, 1)
	local logVal = math.log(pace[idx]) * (1 - frac) + math.log(pace[idx + 1]) * frac
	return math.exp(logVal)
end

function LevelConfig.XpForLevel(level: number): number
	local progress = AreasConfig.ProgressForDistance(LevelConfig.ThrowPowerForLevel(level))
	local raw = LevelConfig.BaseXp * (LevelConfig.XpPerArea ^ (progress - baseProgress)) * LevelConfig.PaceForProgress(progress) + 0.5
	return math.max(1, math.floor(raw))
end

return LevelConfig
