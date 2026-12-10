--!strict
-- Pure math & schedule helpers for egg hatching and pet spawning,
-- matching the reference Throw Food For Animals EggController / CameraRig / RevealSequence.

local EggHatchMath = {}

EggHatchMath.BURST_FRACS = {
	0.14, 0.27, 0.38, 0.47, 0.55, 0.62, 0.68, 0.73, 0.775, 0.81, 0.84, 0.865, 0.885,
}

EggHatchMath.CRACK_BURSTS = {
	[4] = true,
	[7] = true,
	[9] = true,
	[11] = true,
	[13] = true,
}

EggHatchMath.BURST_WINDOW = 0.3
EggHatchMath.DEFAULT_DURATION = 4.6
EggHatchMath.DEFAULT_SHOW_TIME = 4.5
EggHatchMath.DEFAULT_SKIP_DELAY = 0.8
EggHatchMath.PET_POP_DURATION = 0.42

EggHatchMath.RAINBOW_PALETTE = {
	Color3.fromRGB(255, 70, 70),
	Color3.fromRGB(255, 160, 40),
	Color3.fromRGB(255, 235, 60),
	Color3.fromRGB(80, 230, 90),
	Color3.fromRGB(60, 200, 255),
	Color3.fromRGB(120, 110, 255),
	Color3.fromRGB(220, 90, 255),
}

function EggHatchMath.RainbowAt(t: number): Color3
	local palette = EggHatchMath.RAINBOW_PALETTE
	local count = #palette
	local pos = (t * 2.2) % count
	local idx = math.floor(pos) + 1
	local nextIdx = (idx % count) + 1
	local frac = pos - math.floor(pos)
	local a = palette[idx]
	local b = palette[nextIdx]
	return Color3.new(
		a.R + (b.R - a.R) * frac,
		a.G + (b.G - a.G) * frac,
		a.B + (b.B - a.B) * frac
	)
end

function EggHatchMath.SineInOut(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return 0.5 * (1 - math.cos(math.pi * clamped))
end

function EggHatchMath.QuadOut(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return 1 - (1 - clamped) * (1 - clamped)
end

function EggHatchMath.BackOut(t: number): number
	local clamped = math.clamp(t, 0, 1)
	local s = 1.70158
	local u = clamped - 1
	return 1 + (s + 1) * (u * u * u) + s * (u * u)
end

export type HatchStepResult = {
	alpha: number,
	liftY: number,
	wobbleAngle: number,
	burstIndex: number,
	isNewBurst: boolean,
	isCrack: boolean,
	isFinalShake: boolean,
	shakeAxisX: number,
	shakeAxisZ: number,
	lightBrightness: number,
	lightRange: number,
	sparkleRate: number,
	fillTransparency: number,
	outlineTransparency: number,
	shouldExplode: boolean,
}

function EggHatchMath.StepHatch(
	elapsed: number,
	duration: number,
	height: number,
	lastBurst: number,
	includeDrop: boolean?
): HatchStepResult
	local dur = math.max(0.1, duration)
	local h = math.max(0.5, height)
	local alpha = math.clamp(elapsed / dur, 0, 1)

	local liftY = 0
	if includeDrop then
		if elapsed < 0.35 then
			local u = math.clamp(elapsed / 0.35, 0, 1)
			liftY = h * 1.4 * (1 - u * u)
		elseif elapsed < 0.6 then
			liftY = math.sin(((elapsed - 0.35) / 0.25) * math.pi) * h * 0.12
		end
	else
		-- Post-roll landing settle hop
		if elapsed < 0.28 then
			liftY = math.sin((elapsed / 0.28) * math.pi) * h * 0.12
		end
	end

	local wobbleAngle = 0
	local burstIndex = lastBurst
	local isNewBurst = false
	local isCrack = false

	for i, frac in ipairs(EggHatchMath.BURST_FRACS) do
		local u = (elapsed - frac * dur) / EggHatchMath.BURST_WINDOW
		if u >= 0 and u <= 1 then
			if i > burstIndex then
				burstIndex = i
				isNewBurst = true
				isCrack = EggHatchMath.CRACK_BURSTS[i] == true
			end
			local maxAngle = math.rad(alpha * 17 + 5)
			wobbleAngle = math.sin(u * math.pi * 3) * maxAngle * (1 - u)
		end
	end

	local isFinalShake = false
	local shakeAxisX = 1
	local shakeAxisZ = 0
	if alpha >= 0.9 and alpha < 1 then
		isFinalShake = true
		local rapid = (alpha - 0.9) / 0.1
		wobbleAngle = math.sin(elapsed * 55) * math.rad(rapid * 10 + 4)
		local sx = math.sin(elapsed * 7)
		local sz = math.cos(elapsed * 7)
		local mag = math.sqrt(sx * sx + sz * sz)
		if mag > 1e-6 then
			shakeAxisX = sx / mag
			shakeAxisZ = sz / mag
		end
		liftY = liftY + rapid * h * 0.08
	end

	return {
		alpha = alpha,
		liftY = liftY,
		wobbleAngle = wobbleAngle,
		burstIndex = burstIndex,
		isNewBurst = isNewBurst,
		isCrack = isCrack,
		isFinalShake = isFinalShake,
		shakeAxisX = shakeAxisX,
		shakeAxisZ = shakeAxisZ,
		lightBrightness = alpha * 6 * alpha + 0.5,
		lightRange = h * (alpha * 2.5 + 1.5),
		sparkleRate = alpha * 50 * alpha + 2,
		fillTransparency = 1 - math.clamp((alpha - 0.6) / 0.4, 0, 1) * 0.8,
		outlineTransparency = 1 - math.clamp((alpha - 0.3) / 0.7, 0, 1),
		shouldExplode = elapsed >= dur - 0.03,
	}
end

function EggHatchMath.ComputeHatchCameraParams(
	center: Vector3,
	height: number,
	baseAngle: number,
	alpha: number
): { camPos: Vector3, focusPos: Vector3, fov: number }
	local ease = EggHatchMath.SineInOut(alpha)
	local orbitAngle = baseAngle + math.rad(-20 + 40 * ease)
	local dist = height * (3.1 - 1.3 * ease)
	local focusPos = center + Vector3.new(0, height * 0.05, 0)
	local camPos = focusPos + Vector3.new(
		math.sin(orbitAngle) * dist,
		height * (0.95 - 0.35 * ease),
		math.cos(orbitAngle) * dist
	)
	local fov = 62 - 12 * ease
	return {
		camPos = camPos,
		focusPos = focusPos,
		fov = fov,
	}
end

function EggHatchMath.ComputeRevealCameraParams(
	lookX: number,
	lookZ: number,
	boxPos: Vector3,
	boxSize: Vector3,
	viewportX: number,
	viewportY: number,
	timeSinceReveal: number
): { camPos: Vector3, focusPos: Vector3, fov: number, camDist: number }
	local flatMag = math.sqrt(lookX * lookX + lookZ * lookZ)
	local fx = if flatMag > 1e-4 then lookX / flatMag else 0
	local fz = if flatMag > 1e-4 then lookZ / flatMag else -1
	local rx = -fz
	local rz = fx

	local dx = fx * 0.8 + rx * 0.45
	local dz = fz * 0.8 + rz * 0.45
	local dMag = math.sqrt(dx * dx + dz * dz)
	local ux = if dMag > 1e-4 then dx / dMag else 0
	local uz = if dMag > 1e-4 then dz / dMag else 1

	local aspect = viewportX / math.max(viewportY, 1)
	local horizHalfTan = math.max(aspect, 0.3) * 0.5205670505517462 -- tan(55deg/2) * aspect
	local horizFov = math.atan(horizHalfTan) * 2
	local sizeMag = math.sqrt(boxSize.X * boxSize.X + boxSize.Y * boxSize.Y + boxSize.Z * boxSize.Z)
	local radius = math.max(0.5, sizeMag / 2)
	local halfMinFov = math.min(0.9599310885968813, horizFov) / 2
	local camDist = radius / math.tan(halfMinFov) * 1.25

	local focusPos = boxPos - Vector3.new(0, radius * 0.15, 0)
	local yaw = math.sin(timeSinceReveal * 0.3) * 0.12
	local cy = math.cos(yaw)
	local sy = math.sin(yaw)

	local baseOffsetX = ux * camDist
	local baseOffsetY = camDist * 0.28
	local baseOffsetZ = uz * camDist

	local rotX = baseOffsetX * cy + baseOffsetZ * sy
	local rotZ = -baseOffsetX * sy + baseOffsetZ * cy

	return {
		camPos = focusPos + Vector3.new(rotX, baseOffsetY, rotZ),
		focusPos = focusPos,
		fov = 55,
		camDist = camDist,
	}
end

function EggHatchMath.ComputePetPopScale(elapsed: number, duration: number?): (number, number)
	local dur = math.max(0.05, duration or EggHatchMath.PET_POP_DURATION)
	local t = math.clamp(elapsed / dur, 0, 1)
	local scaleFactor = math.max(0.05, 0.05 + 0.95 * EggHatchMath.BackOut(t))
	local hopY = math.sin(t * math.pi) * 1.6
	return scaleFactor, hopY
end

function EggHatchMath.ComputePunchFOV(elapsed: number, peak: number, riseTime: number?, decayTime: number?): number
	local rise = math.max(0.005, riseTime or 0.08)
	local decay = math.max(0.01, decayTime or 0.45)
	if elapsed < 0 then
		return 0
	elseif elapsed < rise then
		return peak * (elapsed / rise)
	elseif elapsed < rise + decay then
		return peak * (1 - EggHatchMath.QuadOut((elapsed - rise) / decay))
	end
	return 0
end

function EggHatchMath.MakeLetterReveal(text: string): (number) -> string?
	local chars: { string } = {}
	local wordIndices: { number } = {}
	for i = 1, #text do
		local ch = string.sub(text, i, i)
		chars[i] = ch
		if string.match(ch, "%w") then
			table.insert(wordIndices, i)
		end
	end

	for i = #wordIndices, 2, -1 do
		local j = math.random(1, i)
		wordIndices[i], wordIndices[j] = wordIndices[j], wordIndices[i]
	end

	local lastCount = -1
	return function(progress: number): string?
		local count = math.floor(math.clamp(progress, 0, 1) * #wordIndices + 1e-6)
		if count == lastCount then
			return nil
		end
		lastCount = count
		local shown: { [number]: boolean } = {}
		for i = 1, count do
			shown[wordIndices[i]] = true
		end
		local out: { string } = table.create(#chars)
		for i, ch in ipairs(chars) do
			if string.match(ch, "%w") and not shown[i] then
				out[i] = "_"
			else
				out[i] = ch
			end
		end
		return table.concat(out)
	end
end

return EggHatchMath
