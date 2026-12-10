--!strict
local AreasConfig = require(script.Parent.Parent.Config.AreasConfig)
local GameConfig = require(script.Parent.Parent.Config.GameConfig)
local RollMeterMath = require(script.Parent.RollMeterMath)

local SlopeMath = {}

function SlopeMath.GetZoneAtDistance(logicalDistance: number)
	local list = AreasConfig.List
	if logicalDistance <= list[1].StartDistance then
		return list[1]
	end
	for i = #list, 1, -1 do
		local area = list[i]
		if logicalDistance >= area.StartDistance then
			return area
		end
	end
	return list[#list]
end

function SlopeMath.LogicalToWorld(logicalDistance: number, lateralOffset: number?): (Vector3, number)
	local clamped = math.clamp(logicalDistance, 0, AreasConfig.TotalDistance)
	local x = math.clamp(lateralOffset or 0, -GameConfig.TrackHalfWidth + 6, GameConfig.TrackHalfWidth - 6)

	if clamped <= AreasConfig.StartGap then
		local t = clamped / math.max(1, AreasConfig.StartGap)
		local z = GameConfig.LaunchZ + (GameConfig.SlopeStartZ - GameConfig.LaunchZ) * t
		local y = GameConfig.SummitY + (GameConfig.SlopeStartY - GameConfig.SummitY) * t
		return Vector3.new(x, y, z), -0.35
	end

	local area = SlopeMath.GetZoneAtDistance(clamped)
	local alpha = math.clamp((clamped - area.StartDistance) / area.Length, 0, 1)
	local z = area.VisualStartZ + (area.VisualEndZ - area.VisualStartZ) * alpha
	local y = area.VisualStartY + (area.VisualEndY - area.VisualStartY) * alpha
	local dz = area.VisualStartZ - area.VisualEndZ
	local dy = area.VisualStartY - area.VisualEndY
	local pitch = -math.atan2(dy, dz)
	return Vector3.new(x, y, z), pitch
end

-- Purely Strength + Timing Meter bonus studs (matching Throw Food For Animals)
function SlopeMath.ComputeTargetDistance(pushPower: number, meterNormalized: number, variance: number?): number
	local bonus = RollMeterMath.BonusStuds(meterNormalized)
	local var = 1 + math.clamp(variance or 0, -0.02, 0.02)
	local raw = (pushPower + bonus) * var
	return math.clamp(raw, AreasConfig.StartGap, AreasConfig.TotalDistance)
end

-- Sub-linear flight/roll time curve from ProjectileMath: fast early rolls, max 6s down full mountain
function SlopeMath.ComputeRollDuration(targetDistance: number): number
	local throwCfg = GameConfig.Throw
	local ratio = math.max(targetDistance, 1) / (throwCfg.FirstThrowDistance or 55)
	local t = (throwCfg.BaseFlightTime or 1.6) * (ratio ^ (throwCfg.FlightTimeExponent or 0.585))
	return math.clamp(t, 1.0, throwCfg.MaxFlightTime or 6.0)
end

function SlopeMath.SampleTrajectory(targetDistance: number, numSteps: number?, lateralOffset: number?): { { pos: Vector3, rotX: number, dist: number } }
	local steps = math.max(1, math.floor(numSteps or 64))
	local points = table.create(steps + 1)
	local xOff = lateralOffset or 0
	local spin = 0
	for i = 0, steps do
		local t = i / steps
		-- Smooth deceleration along the slope
		local eased = 1 - (1 - t) * (1 - t)
		local d = targetDistance * eased
		local basePos, _ = SlopeMath.LogicalToWorld(d, xOff)
		-- Initial launch arc off summit ramp + damped slope bounces
		local launchArc = if t < 0.16 then math.sin((t / 0.16) * math.pi) * 6.0 else 0
		local bounce = math.abs(math.sin(t * math.pi * 5)) * ((1 - t) ^ 1.4) * 3.8
		local pos = basePos + Vector3.new(0, 2.2 + launchArc + bounce, 0)
		spin += (1 - t * 0.65) * 0.95
		points[i + 1] = { pos = pos, rotX = spin, dist = d }
	end
	return points
end

return SlopeMath
