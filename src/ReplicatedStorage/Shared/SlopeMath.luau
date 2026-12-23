--!strict
local AreasConfig = require(script.Parent.Parent.Config.AreasConfig)
local GameConfig = require(script.Parent.Parent.Config.GameConfig)
local RollMeterMath = require(script.Parent.RollMeterMath)

local SlopeMath = {}

type VisualSegment = {
	logStart: number,
	logEnd: number,
	visStart: number,
	visEnd: number,
}

local VISUAL_SEGMENTS: { VisualSegment } = {}
local TOTAL_VISUAL_DISTANCE = 0

do
	local cumVis = 0
	local rampDz = GameConfig.LaunchZ - GameConfig.SlopeStartZ
	local rampDy = GameConfig.SummitY - GameConfig.SlopeStartY
	local rampLen = math.sqrt(rampDz * rampDz + rampDy * rampDy)
	table.insert(VISUAL_SEGMENTS, {
		logStart = 0,
		logEnd = AreasConfig.StartGap,
		visStart = 0,
		visEnd = rampLen,
	})
	cumVis = rampLen

	for _, area in ipairs(AreasConfig.List) do
		local dz = area.VisualStartZ - area.VisualEndZ
		local dy = area.VisualStartY - area.VisualEndY
		local segLen = math.sqrt(dz * dz + dy * dy)
		local logStart = area.StartDistance
		local logEnd = area.StartDistance + area.Length
		table.insert(VISUAL_SEGMENTS, {
			logStart = logStart,
			logEnd = logEnd,
			visStart = cumVis,
			visEnd = cumVis + segLen,
		})
		cumVis += segLen
	end
	TOTAL_VISUAL_DISTANCE = cumVis
end

SlopeMath.TOTAL_VISUAL_DISTANCE = TOTAL_VISUAL_DISTANCE

local CRUISE_V0_FRAC = 0.45
local CRUISE_V1_FRAC = 0.12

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

function SlopeMath.LuckMultiplierForDistance(logicalDistance: number): number
	if logicalDistance <= AreasConfig.StartGap then
		return 1
	end
	local area = SlopeMath.GetZoneAtDistance(logicalDistance)
	local depth = math.clamp((logicalDistance - area.StartDistance) / math.max(1, area.Length), 0, 1)
	local subAreas = AreasConfig.SubAreas or 3
	local steps = ((area.Index or 1) - 1) * subAreas + depth * subAreas
	if steps <= 0.5 then
		return 1
	end
	if steps < 1 then
		return 1 + (steps - 0.5) * 2
	end
	return 1 + steps
end

function SlopeMath.LogicalToVisualDistance(logicalDistance: number): number
	local clamped = math.clamp(logicalDistance, 0, AreasConfig.TotalDistance)
	if clamped <= 0 then
		return 0
	end
	for _, seg in ipairs(VISUAL_SEGMENTS) do
		if clamped <= seg.logEnd then
			local span = math.max(1e-6, seg.logEnd - seg.logStart)
			local alpha = math.clamp((clamped - seg.logStart) / span, 0, 1)
			return seg.visStart + (seg.visEnd - seg.visStart) * alpha
		end
	end
	return TOTAL_VISUAL_DISTANCE
end

function SlopeMath.VisualToLogicalDistance(visualDistance: number): number
	local clamped = math.clamp(visualDistance, 0, TOTAL_VISUAL_DISTANCE)
	if clamped <= 0 then
		return 0
	end
	for _, seg in ipairs(VISUAL_SEGMENTS) do
		if clamped <= seg.visEnd then
			local span = math.max(1e-6, seg.visEnd - seg.visStart)
			local alpha = math.clamp((clamped - seg.visStart) / span, 0, 1)
			return seg.logStart + (seg.logEnd - seg.logStart) * alpha
		end
	end
	return AreasConfig.TotalDistance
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

local function computeCruiseProfile(visualSpan: number): (number, number, number)
	local throwCfg = GameConfig.Throw or {}
	local cruiseSpeed = math.max(20, (throwCfg :: any).SurfCruiseSpeed or 160)
	local tAccelMax = math.max(0.05, (throwCfg :: any).SurfAccelTime or 0.30)
	local tBrakeMax = math.max(0.05, (throwCfg :: any).SurfBrakeTime or 0.65)
	local minDur = math.max(0.2, (throwCfg :: any).MinRollDuration or 0.85)
	local maxDur = math.max(minDur, (throwCfg :: any).MaxRollDuration or 28.0)

	local s = math.max(0, visualSpan)
	local sAccelFull = tAccelMax * cruiseSpeed * 0.5 * (1 + CRUISE_V0_FRAC)
	local sBrakeFull = tBrakeMax * cruiseSpeed * 0.5 * (1 + CRUISE_V1_FRAC)
	local sRampsFull = sAccelFull + sBrakeFull

	local tAccel: number
	local tBrake: number
	local tCruise: number
	if s >= sRampsFull then
		tAccel = tAccelMax
		tBrake = tBrakeMax
		tCruise = (s - sRampsFull) / cruiseSpeed
	else
		local ratio = if sRampsFull > 1e-4 then math.clamp(s / sRampsFull, 0, 1) else 0
		local scale = math.sqrt(ratio)
		tAccel = tAccelMax * scale
		tBrake = tBrakeMax * scale
		tCruise = 0
	end

	local rawTotal = tAccel + tCruise + tBrake
	local duration = math.clamp(rawTotal, minDur, maxDur)
	local denom = math.max(rawTotal, 1e-4)
	local aFrac = math.clamp(tAccel / denom, 0.02, 0.45)
	local bFrac = math.clamp(tBrake / denom, 0.02, 0.55)
	return duration, aFrac, bFrac
end

local function evalTrapezoidProgress(tNorm: number, aFrac: number, bFrac: number): number
	local t = math.clamp(tNorm, 0, 1)
	local cFrac = math.max(0, 1 - aFrac - bFrac)
	local areaAccel = aFrac * 0.5 * (CRUISE_V0_FRAC + 1)
	local areaCruise = cFrac
	local areaBrake = bFrac * 0.5 * (1 + CRUISE_V1_FRAC)
	local totalArea = math.max(1e-6, areaAccel + areaCruise + areaBrake)

	local area: number
	if t <= aFrac and aFrac > 1e-6 then
		local u = t / aFrac
		area = t * (CRUISE_V0_FRAC + 0.5 * (1 - CRUISE_V0_FRAC) * u)
	elseif t <= (1 - bFrac) then
		area = areaAccel + (t - aFrac)
	else
		local dtBrake = t - (1 - bFrac)
		local u = if bFrac > 1e-6 then math.clamp(dtBrake / bFrac, 0, 1) else 1
		area = areaAccel + areaCruise + dtBrake * (1 - 0.5 * (1 - CRUISE_V1_FRAC) * u)
	end
	return math.clamp(area / totalArea, 0, 1)
end

-- Constant visual cruise-speed duration: weak and max-strength rolls surf at the same
-- comfortable ~160 visual studs/sec (~1.5s/biome, ~22s full 14-biome mountain).
function SlopeMath.ComputeRollDuration(targetDistance: number, startDistance: number?): number
	local vStart = SlopeMath.LogicalToVisualDistance(startDistance or 0)
	local vEnd = SlopeMath.LogicalToVisualDistance(targetDistance)
	local visualSpan = math.max(0, vEnd - vStart)
	local duration = computeCruiseProfile(visualSpan)
	return duration
end

-- Adaptive trajectory sample count (~18 visual studs per point) so long runs stay silky smooth.
function SlopeMath.RecommendedSteps(startDistance: number, endDistance: number): number
	local vStart = SlopeMath.LogicalToVisualDistance(startDistance)
	local vEnd = SlopeMath.LogicalToVisualDistance(endDistance)
	local span = math.max(0, vEnd - vStart)
	return math.clamp(math.ceil(span / 18), 48, 220)
end

function SlopeMath.SampleTrajectorySegment(
	startDistance: number,
	endDistance: number,
	numSteps: number?,
	lateralOffset: number?
): { { pos: Vector3, rotX: number, dist: number } }
	local steps = math.max(1, math.floor(numSteps or 64))
	local points = table.create(steps + 1)
	local xOff = lateralOffset or 0
	local vStart = SlopeMath.LogicalToVisualDistance(startDistance)
	local vEnd = math.max(vStart, SlopeMath.LogicalToVisualDistance(endDistance))
	local vSpan = vEnd - vStart
	local _, aFrac, bFrac = computeCruiseProfile(vSpan)
	local isFromSummit = startDistance <= AreasConfig.StartGap
	local launchSpan = math.min(52, math.max(24, vSpan * 0.25))

	for i = 0, steps do
		local t = i / steps
		local frac = evalTrapezoidProgress(t, aFrac, bFrac)
		local vCur = vStart + vSpan * frac
		local vOffset = vCur - vStart
		local d = SlopeMath.VisualToLogicalDistance(vCur)
		local basePos, _ = SlopeMath.LogicalToWorld(d, xOff)

		-- Brief summit launch arc (sized in visual studs so long runs never moon-jump)
		local launchArc = if isFromSummit and vOffset < launchSpan
			then math.sin((vOffset / math.max(1, launchSpan)) * math.pi) * 5.6
			else 0
		-- Subtle early damped slope bounce tied to visual travel
		local bounceDecay = math.exp(-vOffset / 130) * (1 - t)
		local bounce = math.abs(math.sin(vOffset * 0.09)) * bounceDecay * 2.4
		local pos = basePos + Vector3.new(0, 2.2 + launchArc + bounce, 0)
		local spin = vCur * 0.22
		points[i + 1] = { pos = pos, rotX = spin, dist = d }
	end
	return points
end

function SlopeMath.SampleTrajectory(
	targetDistance: number,
	numSteps: number?,
	lateralOffset: number?
): { { pos: Vector3, rotX: number, dist: number } }
	return SlopeMath.SampleTrajectorySegment(0, targetDistance, numSteps, lateralOffset)
end

return SlopeMath