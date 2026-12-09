--!strict
local RollMeterMath = {}

function RollMeterMath.EvaluateMultiplier(meterNormalized: number): number
	local clamped = math.clamp(meterNormalized, 0, 1)
	return 0.65 + 0.60 * clamped
end

return RollMeterMath
