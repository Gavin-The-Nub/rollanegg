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

function SlopeMath.ComputeTargetDistance(pushPower: number, eggMultiplier: number, meterNormalized: number, variance: number?): number
	local mult = RollMeterMath.EvaluateMultiplier(meterNormalized)
	local var = 1 + math.clamp(variance or 0, -0.03, 0.03)
	local raw = pushPower * math.max(1, eggMultiplier) * mult * var
	return math.clamp(raw, AreasConfig.StartGap, AreasConfig.TotalDistance)
end

function SlopeMath.SampleTrajectory(targetDistance: number, numSteps: number?, lateralOffset: number?): { { pos: Vector3, rotX: number } }
	local steps = math.max(1, math.floor(numSteps or 60))
	local points = table.create(steps + 1)
	local xOff = lateralOffset or 0
	local spin = 0
	for i = 0, steps do
		local t = i / steps
		-- Ease-out deceleration near end of roll
		local eased = 1 - (1 - t) * (1 - t)
		local d = targetDistance * eased
		local basePos, _ = SlopeMath.LogicalToWorld(d, xOff)
		-- Gentle bounce hops early in the roll that settle smoothly into the landing spot
		local hop = math.abs(math.sin(t * math.pi * 6)) * (1 - t) * 4.5
		local pos = basePos + Vector3.new(0, 2.2 + hop, 0)
		spin += (1 - t * 0.7) * 0.9
		points[i + 1] = { pos = pos, rotX = spin }
	end
	return points
end

return SlopeMath
