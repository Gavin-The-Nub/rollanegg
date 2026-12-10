--!strict
local GameConfig = require(script.Parent.Parent.Config.GameConfig)

local RollMeterMath = {}

local function getParams(): (number, number, number)
	local throwCfg = GameConfig.Throw or {}
	local baseSpeed = throwCfg.MeterBaseSpeed or 0.55
	local topFactor = math.max(1, throwCfg.MeterTopSpeedFactor or 2.6)
	local bonusStuds = throwCfg.MeterBonusStuds or 20
	return baseSpeed, topFactor - 1, bonusStuds
end

function RollMeterMath.HalfPeriod(): number
	local baseSpeed, k = getParams()
	if k <= 0 then
		return 1 / baseSpeed
	end
	return math.log(1 + k) / (baseSpeed * k)
end

-- Exponential accelerating needle (starts smooth at bottom, speeds up near 1.0)
function RollMeterMath.Position(elapsedSeconds: number): number
	local baseSpeed, k = getParams()
	local half = RollMeterMath.HalfPeriod()
	local t = math.max(0, elapsedSeconds) % (2 * half)
	local ascending = t <= half
	if not ascending then
		t -= half
	end
	if k <= 0 then
		local linear = baseSpeed * t
		return math.clamp(if ascending then linear else 1 - linear, 0, 1)
	end
	if ascending then
		return math.clamp((math.exp(baseSpeed * k * t) - 1) / k, 0, 1)
	end
	return math.clamp(((1 + k) * math.exp(-baseSpeed * k * t) - 1) / k, 0, 1)
end

function RollMeterMath.BonusStuds(meterNormalized: number): number
	local _, _, bonusStuds = getParams()
	local clamped = math.clamp(meterNormalized, 0, 1)
	return math.floor(bonusStuds * clamped + 0.5)
end

function RollMeterMath.RatingFor(meterNormalized: number)
	local clamped = math.clamp(meterNormalized, 0, 1)
	local ratings = GameConfig.Throw.MeterRatings
	for _, entry in ipairs(ratings) do
		if clamped >= entry.Min then
			return entry
		end
	end
	return ratings[#ratings]
end

return RollMeterMath
