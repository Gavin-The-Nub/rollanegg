--!strict
-- Pure math for Biome Boss Gate-Blocking, Lock-On Lane Tracking, Swept Pass-Through
-- Detection, and Cartoon Tumble Knockback + Dizzy Flop + Orbiting Stars.
-- Zero Instance dependencies so every curve & edge case can be unit tested headless in Lune.

local GuardianGateMath = {}

GuardianGateMath.FACE_UPHILL_YAW = math.pi
GuardianGateMath.TRACK_RESPONSE_RATE = 14.0
GuardianGateMath.REAR_APPROACH_RATE = 8.5
GuardianGateMath.REAR_APPROACH_MIN_SPEED = 120.0
GuardianGateMath.MAX_TRACK_BANK_YAW = math.rad(28)
GuardianGateMath.IMPACT_LEAD_STUDS = 8.0
GuardianGateMath.MAX_PASSED_OVERSHOOT = 24.0

GuardianGateMath.KNOCKBACK_ARC_DURATION = 0.78
GuardianGateMath.KNOCKBACK_BOUNCE_DURATION = 0.32
GuardianGateMath.KNOCKBACK_TOTAL_FLIGHT = GuardianGateMath.KNOCKBACK_ARC_DURATION
	+ GuardianGateMath.KNOCKBACK_BOUNCE_DURATION
GuardianGateMath.KNOCKBACK_BACK_STUDS = 220.0
GuardianGateMath.KNOCKBACK_SIDE_STUDS = 20.0
GuardianGateMath.KNOCKBACK_PEAK_HEIGHT = 20.0
GuardianGateMath.KNOCKBACK_BOUNCE_HEIGHT = 6.0
GuardianGateMath.STAR_ORBIT_SPEED = 4.6
GuardianGateMath.IMPACT_LEAD_VISUAL_STUDS = 12.0

export type KnockbackPhase = "Launch" | "Bounce" | "Dizzy"

export type KnockbackSample = {
	offsetX: number,
	offsetY: number,
	offsetZ: number,
	pitchRad: number,
	rollRad: number,
	yawOffsetRad: number,
	squash: number,
	phase: KnockbackPhase,
	starsAlpha: number,
	starOrbitAngle: number,
}

-- Rear (downhill) local Z position on SlopeFloor within the biome's safe patrol bounds.
-- In SlopeFloor local coordinates, +Z points uphill toward summit and -Z points downhill toward the gate.
function GuardianGateMath.RearGateLocalZ(limitZ: number): number
	return -math.max(0, limitZ)
end

-- Rapidly moves a boss from its current patrol localZ back to rearLocalZ when entering GateBlock mode.
function GuardianGateMath.StepRearApproachZ(curZ: number, rearZ: number, dt: number): number
	local clampedDt = math.clamp(dt, 0, 0.1)
	local diff = rearZ - curZ
	if math.abs(diff) <= 0.05 then
		return rearZ
	end
	local expStep = diff * (1 - math.exp(-GuardianGateMath.REAR_APPROACH_RATE * clampedDt))
	local minStep = GuardianGateMath.REAR_APPROACH_MIN_SPEED * clampedDt
	local stepMag = math.min(math.abs(diff), math.max(math.abs(expStep), minStep))
	return curZ + (if diff >= 0 then stepMag else -stepMag)
end

-- Lock-on lateral mirror tracking: boss stays lined up with the player's steering X inside [-limitX, +limitX].
-- Returns (newX, velX, aimYawRad) where aimYaw faces uphill (+Z) with a dynamic lean into strafe velocity.
function GuardianGateMath.StepGateTrack(curX: number, targetX: number, limitX: number, dt: number): (number, number, number)
	local clampedLimit = math.max(0, limitX)
	local goalX = math.clamp(targetX, -clampedLimit, clampedLimit)
	local clampedDt = math.clamp(dt, 0, 0.1)
	local alpha = 1 - math.exp(-GuardianGateMath.TRACK_RESPONSE_RATE * clampedDt)
	local newX = math.clamp(curX + (goalX - curX) * alpha, -clampedLimit, clampedLimit)
	local velX = if clampedDt > 1e-4 then (newX - curX) / clampedDt else 0
	local lean = math.clamp(
		(velX / 65) * GuardianGateMath.MAX_TRACK_BANK_YAW,
		-GuardianGateMath.MAX_TRACK_BANK_YAW,
		GuardianGateMath.MAX_TRACK_BANK_YAW
	)
	local aimYaw = GuardianGateMath.FACE_UPHILL_YAW + lean
	return newX, velX, aimYaw
end

-- Picks sideways knockback direction away from the closer canyon wall so tumbled bosses stay cleanly visible.
function GuardianGateMath.ChooseKnockbackSide(bossX: number): number
	return if bossX >= 0 then -1 else 1
end

-- Exact logical distance where the surfing egg visually hits a boss standing at rearLocalZ on SlopeFloor.
function GuardianGateMath.BossGateTriggerDistance(
	areaStart: number,
	areaLength: number,
	floorLengthZ: number,
	rearLocalZ: number,
	leadVisualStuds: number?
): number
	local safeFloorLen = math.max(1, floorLengthZ)
	local bossAlpha = math.clamp(0.5 - (rearLocalZ / safeFloorLen), 0.5, 0.99)
	local leadVis = math.max(0, if leadVisualStuds ~= nil then leadVisualStuds else GuardianGateMath.IMPACT_LEAD_VISUAL_STUDS)
	local leadAlpha = math.clamp(leadVis / safeFloorLen, 0, 0.35)
	local triggerAlpha = math.clamp(bossAlpha - leadAlpha, 0.1, 0.99)
	return areaStart + areaLength * triggerAlpha
end

-- Swept pass-through impact detection for beaten bosses: prevents high-speed tunneling and avoids
-- re-triggering earlier biomes when resuming downhill from a later gate.
function GuardianGateMath.ShouldTriggerGatePass(
	prevDist: number,
	curDist: number,
	gateDistance: number,
	alreadyTriggered: boolean,
	leadStudsOverride: number?
): boolean
	if alreadyTriggered then
		return false
	end
	if curDist < prevDist then
		return false
	end
	local lead = if leadStudsOverride ~= nil then leadStudsOverride else GuardianGateMath.IMPACT_LEAD_STUDS
	local triggerDist = gateDistance - lead
	return curDist >= triggerDist and prevDist <= gateDistance + GuardianGateMath.MAX_PASSED_OVERSHOOT
end

-- Deterministic 3-phase cartoon knockback + dizzy flop curve:
--   Launch (0..0.78s): spinning parabolic blast backward & sideways
--   Bounce (0.78..1.10s): cartoon rebound hop onto back/side on the slope
--   Dizzy  (> 1.10s): grounded dazed flop with woozy wobble & orbiting golden stars
function GuardianGateMath.SampleKnockback(
	elapsed: number,
	sideSign: number,
	restHeightOffset: number,
	flopHeightOffset: number
): KnockbackSample
	local t = math.max(0, elapsed)
	local sign = if sideSign < 0 then -1 else 1
	local arcDur = GuardianGateMath.KNOCKBACK_ARC_DURATION
	local bounceDur = GuardianGateMath.KNOCKBACK_BOUNCE_DURATION
	local totalFlight = GuardianGateMath.KNOCKBACK_TOTAL_FLIGHT

	local offsetX: number
	local offsetY: number
	local offsetZ: number
	local pitchRad: number
	local rollRad: number
	local yawOffsetRad: number
	local squash = 1.0
	local phase: KnockbackPhase

	if t < arcDur then
		phase = "Launch"
		local u = t / arcDur
		local easeOut = 1 - (1 - u) * (1 - u)
		offsetX = sign * GuardianGateMath.KNOCKBACK_SIDE_STUDS * (0.78 * easeOut)
		offsetZ = -GuardianGateMath.KNOCKBACK_BACK_STUDS * (0.78 * easeOut)
		local baseY = restHeightOffset + (flopHeightOffset - restHeightOffset) * u
		offsetY = baseY + 4 * u * (1 - u) * GuardianGateMath.KNOCKBACK_PEAK_HEIGHT
		pitchRad = -math.pi * 2.5 * easeOut
		rollRad = sign * math.rad(16) * easeOut + math.sin(u * math.pi * 2) * math.rad(18)
		yawOffsetRad = sign * math.rad(140) * easeOut
		if u < 0.14 then
			squash = 1 - 0.24 * math.sin((u / 0.14) * math.pi)
		end
	elseif t < totalFlight then
		phase = "Bounce"
		local u = (t - arcDur) / bounceDur
		local easeOut = 1 - (1 - u) * (1 - u)
		offsetX = sign * GuardianGateMath.KNOCKBACK_SIDE_STUDS * (0.78 + 0.22 * easeOut)
		offsetZ = -GuardianGateMath.KNOCKBACK_BACK_STUDS * (0.78 + 0.22 * easeOut)
		offsetY = flopHeightOffset + 4 * u * (1 - u) * GuardianGateMath.KNOCKBACK_BOUNCE_HEIGHT
		pitchRad = -math.pi * 2.5 + math.sin(u * math.pi) * math.rad(18)
		rollRad = sign * math.rad(16) + math.sin(u * math.pi) * sign * math.rad(10)
		yawOffsetRad = sign * (math.rad(140) + math.rad(25) * easeOut)
		if u < 0.25 then
			squash = 1 - 0.18 * math.sin((u / 0.25) * math.pi)
		end
	else
		phase = "Dizzy"
		local dizzyT = t - totalFlight
		offsetX = sign * GuardianGateMath.KNOCKBACK_SIDE_STUDS
		offsetZ = -GuardianGateMath.KNOCKBACK_BACK_STUDS
		offsetY = flopHeightOffset
		pitchRad = -math.pi * 0.5 + math.sin(dizzyT * 3.8) * math.rad(3.5)
		rollRad = sign * math.rad(16) + math.sin(dizzyT * 4.6) * math.rad(6.5)
		yawOffsetRad = sign * math.rad(165) + math.cos(dizzyT * 2.8) * math.rad(5.0)
	end

	local starsAlpha = math.clamp((t - 0.18) / 0.28, 0, 1)
	local starOrbitAngle = t * GuardianGateMath.STAR_ORBIT_SPEED

	return {
		offsetX = offsetX,
		offsetY = offsetY,
		offsetZ = offsetZ,
		pitchRad = pitchRad,
		rollRad = rollRad,
		yawOffsetRad = yawOffsetRad,
		squash = squash,
		phase = phase,
		starsAlpha = starsAlpha,
		starOrbitAngle = starOrbitAngle,
	}
end

-- Local-space 3D orbit offset for each cartoon dizzy star circling above a knocked-out boss's head.
function GuardianGateMath.DizzyStarLocalOffset(
	starIndex: number,
	starCount: number,
	orbitAngle: number,
	radius: number,
	bobPhase: number?
): Vector3
	local n = math.max(1, math.floor(starCount))
	local angle = orbitAngle + ((starIndex - 1) / n) * math.pi * 2
	local r = math.max(0.5, radius)
	local x = math.cos(angle) * r
	local z = math.sin(angle) * r
	local y = math.sin(angle * 2 + (bobPhase or 0)) * (r * 0.16)
	return Vector3.new(x, y, z)
end

return GuardianGateMath