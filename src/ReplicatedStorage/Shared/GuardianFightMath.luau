--!strict
-- Pure math helpers for the Guardian Boss Fight cinematic:
--   * phase timeline (Approach -> Reveal -> FaceOff -> Clash -> Resolve)
--   * playback time-scale (deceleration into gate + hit-stop)
--   * tap punch impulse (capped shake, FOV punch, shockwave radius, combo flash)
--   * tug-of-war needle fraction
--   * lose swat knockback arc & win boss stagger/dissolve
-- Nothing here touches Instances so it can be unit tested headless.

local GuardianFightMath = {}

-- Tuning constants ------------------------------------------------------------
GuardianFightMath.APPROACH_DURATION = 0.6
GuardianFightMath.REVEAL_DURATION = 1.6
GuardianFightMath.FACEOFF_DURATION = 0.8
GuardianFightMath.RESOLVE_DURATION = 1.8
GuardianFightMath.HITSTOP_DURATION = 0.12
GuardianFightMath.GUARDIAN_TARGET_HEIGHT = 20

GuardianFightMath.MAX_TAP_SHAKE = 0.85
GuardianFightMath.MAX_TAP_FOV_PUNCH = 5.0
GuardianFightMath.MAX_TAP_SHOCKWAVE = 16.0

local function smoothstep(a: number): number
	a = math.clamp(a, 0, 1)
	return a * a * (3 - 2 * a)
end

export type FightPhase = {
	name: string,
	start: number,
	duration: number,
}

-- Ordered phase timeline for a Guardian fight.
-- Rematches omit the Reveal phase.
function GuardianFightMath.Phases(firstEncounter: boolean, clashDuration: number): { FightPhase }
	local cd = math.max(2.5, clashDuration)
	local list: { FightPhase } = {}
	local t = 0

	local function push(name: string, dur: number)
		table.insert(list, { name = name, start = t, duration = dur })
		t += dur
	end

	push("Approach", GuardianFightMath.APPROACH_DURATION)
	if firstEncounter then
		push("Reveal", GuardianFightMath.REVEAL_DURATION)
	end
	push("FaceOff", GuardianFightMath.FACEOFF_DURATION)
	push("Clash", cd)
	push("Resolve", GuardianFightMath.RESOLVE_DURATION)

	return list
end

-- Surf/action playback time-scale multiplier for a phase at alpha in [0, 1].
function GuardianFightMath.TimeScale(phaseName: string, alpha: number): number
	local a = math.clamp(alpha, 0, 1)
	if phaseName == "Approach" then
		return 1.0 - 0.8 * smoothstep(a)
	elseif phaseName == "HitStop" then
		return 0.05
	end
	return 1.0
end

export type TapPunchResult = {
	shake: number,
	fovPunch: number,
	shockwaveRadius: number,
	comboFlash: boolean,
}

-- Per-tap camera & VFX punch, hard-capped so autoclickers cannot blind the camera.
function GuardianFightMath.TapPunch(tapIndex: number, ratio: number): TapPunchResult
	local comboFlash = tapIndex > 0 and (tapIndex % 5 == 0)
	local r = math.clamp(ratio, 0.3, 1.8)
	local comboMult = if comboFlash then 1.35 else 1.0
	local shake = math.min(GuardianFightMath.MAX_TAP_SHAKE, (0.28 + 0.22 * r) * comboMult)
	local fovPunch = math.min(GuardianFightMath.MAX_TAP_FOV_PUNCH, (1.6 + 1.1 * r) * comboMult)
	local shockwaveRadius = math.min(GuardianFightMath.MAX_TAP_SHOCKWAVE, (7.0 + 3.5 * r) * comboMult)
	return {
		shake = shake,
		fovPunch = fovPunch,
		shockwaveRadius = shockwaveRadius,
		comboFlash = comboFlash,
	}
end

-- Maps server clash power ratio to clamped [0.06, 0.94] needle fraction.
function GuardianFightMath.NeedleFraction(finalRatio: number): number
	return math.clamp(0.5 + (finalRatio - 1) * 1.4, 0.06, 0.94)
end

-- Lose swat knockback arc (+Z is uphill/backward from the boss).
-- Returns (offset: Vector3, spinRadians: number).
function GuardianFightMath.Knockback(alpha: number, distance: number, height: number): (Vector3, number)
	local a = math.clamp(alpha, 0, 1)
	local dist = math.max(0, distance)
	local h = math.max(0, height)
	local y = 4 * a * (1 - a) * h
	local z = smoothstep(a) * dist
	local spin = a * math.pi * 4.5
	return Vector3.new(0, y, z), spin
end

export type BossStaggerSample = {
	pushBack: number,
	scale: number,
	dissolve: number,
}

-- Win boss stagger/dissolve curve across alpha in [0, 1].
function GuardianFightMath.BossStagger(alpha: number): BossStaggerSample
	local a = math.clamp(alpha, 0, 1)
	local e = smoothstep(a)
	return {
		pushBack = 6.0 * e,
		scale = 1.0 - 0.85 * e,
		dissolve = e,
	}
end

GuardianFightMath.INTRO_FIRST_DURATION = 2.0
GuardianFightMath.INTRO_REMATCH_DURATION = 1.1
GuardianFightMath.ATTACK_POSE_DURATION = 0.22
GuardianFightMath.BOSS_ATTACK_INTERVAL = 0.85
GuardianFightMath.BOSS_ATTACK_WINDOW = 0.42

function GuardianFightMath.IntroDuration(firstEncounter: boolean): number
	return if firstEncounter then GuardianFightMath.INTRO_FIRST_DURATION else GuardianFightMath.INTRO_REMATCH_DURATION
end

export type BeamGeometry = {
	corePos: Vector3,
	playerMid: Vector3,
	playerLen: number,
	bossMid: Vector3,
	bossLen: number,
}

function GuardianFightMath.ClashBeamGeometry(playerOrigin: Vector3, bossOrigin: Vector3, fraction: number): BeamGeometry
	local f = math.clamp(fraction, 0.06, 0.94)
	local corePos = Vector3.new(
		playerOrigin.X + (bossOrigin.X - playerOrigin.X) * f,
		playerOrigin.Y + (bossOrigin.Y - playerOrigin.Y) * f,
		playerOrigin.Z + (bossOrigin.Z - playerOrigin.Z) * f
	)
	local dxP, dyP, dzP = corePos.X - playerOrigin.X, corePos.Y - playerOrigin.Y, corePos.Z - playerOrigin.Z
	local playerLen = math.max(0.2, math.sqrt(dxP * dxP + dyP * dyP + dzP * dzP))
	local dxB, dyB, dzB = bossOrigin.X - corePos.X, bossOrigin.Y - corePos.Y, bossOrigin.Z - corePos.Z
	local bossLen = math.max(0.2, math.sqrt(dxB * dxB + dyB * dyB + dzB * dzB))
	return {
		corePos = corePos,
		playerMid = Vector3.new((playerOrigin.X + corePos.X) * 0.5, (playerOrigin.Y + corePos.Y) * 0.5, (playerOrigin.Z + corePos.Z) * 0.5),
		playerLen = playerLen,
		bossMid = Vector3.new((corePos.X + bossOrigin.X) * 0.5, (corePos.Y + bossOrigin.Y) * 0.5, (corePos.Z + bossOrigin.Z) * 0.5),
		bossLen = bossLen,
	}
end

function GuardianFightMath.PlayerAttackPose(tapIndex: number, timeSinceTap: number): { side: number, weight: number }
	local side = if tapIndex % 2 == 1 then 1 else -1
	if timeSinceTap < 0 or timeSinceTap >= GuardianFightMath.ATTACK_POSE_DURATION then
		return { side = side, weight = 0 }
	end
	local u = timeSinceTap / GuardianFightMath.ATTACK_POSE_DURATION
	local weight = math.sin(u * math.pi)
	return { side = side, weight = weight }
end

function GuardianFightMath.BossAttackPulse(elapsed: number, interval: number?): { active: boolean, alpha: number, blastProgress: number }
	local step = math.max(0.3, interval or GuardianFightMath.BOSS_ATTACK_INTERVAL)
	local phase = elapsed % step
	local window = GuardianFightMath.BOSS_ATTACK_WINDOW
	if elapsed < step * 0.45 then
		return { active = false, alpha = 0, blastProgress = 0 }
	end
	local distFromEnd = step - phase
	if phase < window * 0.5 or distFromEnd <= window * 0.5 then
		local t = if distFromEnd <= window * 0.5 then (window * 0.5 - distFromEnd) else (window * 0.5 + phase)
		local a = math.clamp(t / window, 0, 1)
		return { active = true, alpha = a, blastProgress = smoothstep(a) }
	end
	return { active = false, alpha = 0, blastProgress = 0 }
end

GuardianFightMath.ARENA_ORIGIN = Vector3.new(0, 4000, 0)
GuardianFightMath.TRANSITION_DURATION = 0.25
GuardianFightMath.CAPTURE_THROW_DURATION = 0.45
GuardianFightMath.CAPTURE_PULL_DURATION = 0.35
GuardianFightMath.CAPTURE_WOBBLE_DURATION = 1.0
GuardianFightMath.CAPTURE_REVEAL_DURATION = 1.15
GuardianFightMath.BUDDY_ASSIST_INTERVAL = 1.2

export type ArenaLayoutResult = {
	origin: Vector3,
	playerPadPos: Vector3,
	bossPadPos: Vector3,
	battleCamPos: Vector3,
	battleCamLook: Vector3,
	introCamPos: Vector3,
	introCamLook: Vector3,
	captureCamPos: Vector3,
	captureCamLook: Vector3,
}

function GuardianFightMath.ArenaLayout(origin: Vector3?): ArenaLayoutResult
	local o = origin or GuardianFightMath.ARENA_ORIGIN
	local playerPadPos = o + Vector3.new(-10, 0.2, 12)
	local bossPadPos = o + Vector3.new(10, 0.2, -12)
	return {
		origin = o,
		playerPadPos = playerPadPos,
		bossPadPos = bossPadPos,
		battleCamPos = o + Vector3.new(-17, 7.5, 25),
		battleCamLook = o + Vector3.new(4, 5.5, -6),
		introCamPos = bossPadPos + Vector3.new(-12, 4.5, 16),
		introCamLook = bossPadPos + Vector3.new(0, 5.5, 0),
		captureCamPos = o + Vector3.new(-3, 6.5, 6),
		captureCamLook = bossPadPos + Vector3.new(0, 3.5, 0),
	}
end

-- Maps live server-authoritative clash ratio + elapsed battle progress [0, 1]
-- into (playerHpFrac, bossHpFrac) for Pokémon-style HP bars.
function GuardianFightMath.BattleHpFractions(finalRatio: number, elapsedFrac: number): (number, number)
	local t = math.clamp(elapsedFrac, 0, 1)
	local ease = smoothstep(t)
	local r = math.clamp(finalRatio, 0.25, 2.0)
	if r >= 1.0 then
		local dominance = math.clamp((r - 1.0) / 0.5, 0, 1)
		local bossTarget = 0.08 - 0.04 * dominance
		local playerTarget = 0.52 + 0.30 * dominance
		local bossHp = math.clamp(1.0 - (1.0 - bossTarget) * ease, 0.04, 1.0)
		local playerHp = math.clamp(1.0 - (1.0 - playerTarget) * ease, 0.04, 1.0)
		return playerHp, bossHp
	else
		local deficit = math.clamp((1.0 - r) / 0.5, 0, 1)
		local playerTarget = 0.12 - 0.08 * deficit
		local bossTarget = 0.32 + 0.45 * deficit
		local playerHp = math.clamp(1.0 - (1.0 - playerTarget) * ease, 0.04, 1.0)
		local bossHp = math.clamp(1.0 - (1.0 - bossTarget) * ease, 0.04, 1.0)
		return playerHp, bossHp
	end
end

function GuardianFightMath.ProjectilePosition(alpha: number, fromPos: Vector3, toPos: Vector3, arcHeight: number?): Vector3
	local a = math.clamp(alpha, 0, 1)
	local h = arcHeight or 2.5
	local x = fromPos.X + (toPos.X - fromPos.X) * a
	local y = fromPos.Y + (toPos.Y - fromPos.Y) * a + 4 * a * (1 - a) * h
	local z = fromPos.Z + (toPos.Z - fromPos.Z) * a
	return Vector3.new(x, y, z)
end

function GuardianFightMath.CaptureEggArc(alpha: number, fromPos: Vector3, toPos: Vector3): Vector3
	return GuardianFightMath.ProjectilePosition(alpha, fromPos, toPos, 11.0)
end

-- 3 dramatic Pokéball-style wobbles across alpha in [0, 1].
function GuardianFightMath.CaptureWobbleAngle(alpha: number): number
	local a = math.clamp(alpha, 0, 1)
	if a <= 0 or a >= 1 then
		return 0
	end
	local wobbleIndex = math.floor(a * 3)
	local localU = (a * 3) - wobbleIndex
	local dir = if wobbleIndex % 2 == 0 then 1 else -1
	local amp = if wobbleIndex == 2 then 0.34 else 0.48
	return dir * amp * math.sin(localU * math.pi)
end

GuardianFightMath.SPLIT_INTRO_FIRST_DURATION = 1.1
GuardianFightMath.SPLIT_INTRO_REMATCH_DURATION = 0.7
GuardianFightMath.CURTAIN_OPEN_DURATION = 0.45
GuardianFightMath.TIMING_BAR_PERIOD = 0.95
GuardianFightMath.TIMING_BAR_TIMEOUT = 5.0
GuardianFightMath.BONUS_RING_DURATION = 1.6
GuardianFightMath.BONUS_RING_RPS = 1.15
GuardianFightMath.BONUS_PERFECT_HALF_DEG = 12
GuardianFightMath.BONUS_GREAT_HALF_DEG = 28
GuardianFightMath.DEFEAT_STAGGER_DURATION = 0.55
GuardianFightMath.DEFEAT_SPIRAL_DURATION = 0.95
GuardianFightMath.REWARD_SHOWCASE_DURATION = 2.4

-- Smooth 0 -> 1 -> 0 oscillation for the vertical power bar.
function GuardianFightMath.TimingBarPosition(elapsed: number, period: number?): number
	local p = math.max(0.2, period or GuardianFightMath.TIMING_BAR_PERIOD)
	local phase = (math.max(0, elapsed) % p) / p
	local tri = if phase <= 0.5 then (phase * 2) else ((1 - phase) * 2)
	return math.clamp(tri, 0, 1)
end

-- Rotating needle angle in degrees [0, 360).
function GuardianFightMath.BonusRingAngle(elapsed: number, startAngleDeg: number?, rps: number?): number
	local speed = rps or GuardianFightMath.BONUS_RING_RPS
	local startDeg = startAngleDeg or 0
	return (startDeg + math.max(0, elapsed) * speed * 360) % 360
end

-- Shortest angular distance check with 0/360 wrap-around.
function GuardianFightMath.EvaluateBonusHit(needleDeg: number, targetDeg: number): "perfect" | "great" | "none"
	local diff = math.abs((needleDeg - targetDeg + 180) % 360 - 180)
	if diff <= GuardianFightMath.BONUS_PERFECT_HALF_DEG then
		return "perfect"
	elseif diff <= GuardianFightMath.BONUS_GREAT_HALF_DEG then
		return "great"
	end
	return "none"
end

export type DefeatSpiral = {
	heightOffset: number,
	yawRad: number,
	scale: number,
	fade: number,
}

function GuardianFightMath.DefeatSpiralSample(alpha: number): DefeatSpiral
	local a = math.clamp(alpha, 0, 1)
	local ease = smoothstep(a)
	return {
		heightOffset = 14.0 * ease,
		yawRad = a * math.pi * 4.0,
		scale = math.max(0.05, 1.0 - 0.95 * ease),
		fade = ease,
	}
end

GuardianFightMath.ORB_DROP_DURATION = 0.75
GuardianFightMath.ORB_HATCH_DURATION = 0.50
GuardianFightMath.PET_POPIN_DURATION = 0.35

export type OrbDropResult = {
	pos: Vector3,
	bounceIndex: number,
}

-- Golden orb arcs from burstPos down onto padPos with 2 diminishing bounces,
-- settling at padPos + (0, 1.5, 0) ready to hatch.
function GuardianFightMath.OrbDropSample(alpha: number, startPos: Vector3, padPos: Vector3): OrbDropResult
	local a = math.clamp(alpha, 0, 1)
	local restPos = padPos + Vector3.new(0, 1.5, 0)
	local horizT = smoothstep(math.min(a / 0.48, 1))
	local horizX = startPos.X + (restPos.X - startPos.X) * horizT
	local horizZ = startPos.Z + (restPos.Z - startPos.Z) * horizT
	local y: number
	local bounceIndex = 0
	if a < 0.48 then
		-- Initial drop onto pad
		local u = a / 0.48
		local fall = u * u
		y = startPos.Y + (padPos.Y + 0.9 - startPos.Y) * fall
		bounceIndex = 0
	elseif a < 0.78 then
		-- First big bounce
		local u = (a - 0.48) / 0.30
		y = (padPos.Y + 0.9) + math.sin(u * math.pi) * 5.2
		bounceIndex = 1
	else
		-- Second smaller hop settling to restPos.Y
		local u = (a - 0.78) / 0.22
		local baseH = (padPos.Y + 0.9) + (restPos.Y - (padPos.Y + 0.9)) * u
		y = baseH + math.sin(u * math.pi) * 2.1
		bounceIndex = 2
	end
	return {
		pos = Vector3.new(horizX, y, horizZ),
		bounceIndex = bounceIndex,
	}
end

-- Squash-and-stretch spring scale curve (0.2 -> 1.18 overshoot -> 1.0).
function GuardianFightMath.PetPopScale(alpha: number): number
	local a = math.clamp(alpha, 0, 1)
	if a <= 0 then
		return 0.2
	elseif a >= 1 then
		return 1.0
	elseif a < 0.65 then
		local u = a / 0.65
		local easeOut = 1 - (1 - u) * (1 - u)
		return 0.2 + 0.98 * easeOut
	else
		local u = (a - 0.65) / 0.35
		return 1.18 - 0.18 * smoothstep(u)
	end
end

-- Gentle +/-18 deg horizontal orbit around padPos, aiming slightly lower so
-- the 3D pet sits in the upper-center viewport above the lower reward card.
function GuardianFightMath.ShowcaseOrbitCamera(elapsed: number, padPos: Vector3, baseCamPos: Vector3): (Vector3, Vector3)
	local t = math.max(0, elapsed)
	local offset = baseCamPos - padPos
	local angle = math.sin(t * 0.95) * math.rad(18)
	local c = math.cos(angle)
	local s = math.sin(angle)
	local rx = offset.X * c - offset.Z * s
	local rz = offset.X * s + offset.Z * c
	local camPos = Vector3.new(padPos.X + rx, baseCamPos.Y + math.sin(t * 1.4) * 0.25, padPos.Z + rz)
	local lookPos = padPos + Vector3.new(0, 1.35, 0)
	return camPos, lookPos
end

return GuardianFightMath
