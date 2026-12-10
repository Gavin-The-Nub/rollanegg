--!strict
-- Exact PullUp KeyframeSequence poses, speed synchronization, hand-on-bar lock,
-- and training camera math copied from Throw Food For Animals.

local PullUpAnimMath = {}

PullUpAnimMath.PULL_UP_LENGTH = 0.6666666865348816
PullUpAnimMath.DEFAULT_REP_INTERVAL = 0.5
PullUpAnimMath.CAMERA_FOCUS_OFFSET = Vector3.new(0, -2.2, 0)
PullUpAnimMath.CAMERA_VIEW_OFFSET = Vector3.new(4.648801, 2, 9.969386)

export type PoseKey = {
	t: number,
	cf: { number }, -- { x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 }
}

local IDENTITY_CF = { 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }

PullUpAnimMath.R15_TRACKS = {
	LowerTorso = {
		{ t = 0, cf = { 0, 0.55000973, 0.25, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.1333333403, cf = { 0, 0.85005045, 0.60000229, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.200000003, cf = { 0, 1.1083937, 0.66666794, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.2666666806, cf = { 0, 1.3667345, 0.6333313, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.3333333433, cf = { 0, 1.6250596, 0.5, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.400000006, cf = { 0, 1.3667345, 0.6333313, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.4666666687, cf = { 0, 1.0473943, 0.66667175, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.5333333611, cf = { 0, 0.78745508, 0.58062744, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
		{ t = 0.6666666865, cf = { 0, 0.55000973, 0.25, 1, 0, 0, 0, 1, 0, 0, 0, 1 } },
	},
	UpperTorso = {
		{ t = 0, cf = IDENTITY_CF },
		{ t = 0.3333333433, cf = { 6.1035156e-05, 4.7683716e-07, 0, 1, 0, 0, 0, 0.9848125, -0.17362115, 0, 0.17362115, 0.9848125 } },
		{ t = 0.6666666865, cf = IDENTITY_CF },
	},
	Head = {
		{ t = 0, cf = { 9.1552734e-05, 5.2452087e-06, -3.8146973e-06, 1, 0, 0, 0, 0.64283633, -0.76600355, 0, 0.76600355, 0.64283633 } },
		{ t = 0.3333333433, cf = { 0.00012207031, 1.1444092e-05, 3.8146973e-06, 1, 0, 0, 0, 0.76606125, -0.64276761, 0, 0.64276761, 0.76606125 } },
		{ t = 0.6666666865, cf = { 9.1552734e-05, 5.2452087e-06, -3.8146973e-06, 1, 0, 0, 0, 0.64283633, -0.76600355, 0, 0.76600355, 0.64283633 } },
	},
	LeftUpperArm = {
		{ t = 0, cf = { 0.00012207031, 9.5367432e-07, -3.8146973e-06, 1, 0, 0, 0, -0.96592975, -0.2588048, 0, 0.2588048, -0.96592975 } },
		{ t = 0.3333333433, cf = { 0.00042724609, -3.8146973e-06, -1.9073486e-05, 1, 0, 0, 0, 0.57359874, -0.81913656, 0, 0.81913656, 0.57359874 } },
		{ t = 0.6666666865, cf = { 0.00012207031, 9.5367432e-07, -3.8146973e-06, 1, 0, 0, 0, -0.96592975, -0.2588048, 0, 0.2588048, -0.96592975 } },
	},
	LeftLowerArm = {
		{ t = 0, cf = { -9.1552734e-05, -2.8610229e-06, 2.6702881e-05, 1, 0, 0, 0, 0.96592963, -0.2588048, 0, 0.2588048, 0.96592963 } },
		{ t = 0.3333333433, cf = { -0.00033569336, -0.00017166138, 9.5367432e-05, 1, 0, 0, 0, -0.422593, -0.90631962, 0, 0.90631962, -0.422593 } },
		{ t = 0.6666666865, cf = { -9.1552734e-05, -2.8610229e-06, 2.6702881e-05, 1, 0, 0, 0, 0.96592963, -0.2588048, 0, 0.2588048, 0.96592963 } },
	},
	RightUpperArm = {
		{ t = 0, cf = { 0, -9.5367432e-07, 0, 1, 0, 0, 0, -0.96592975, -0.2588048, 0, 0.2588048, -0.96592975 } },
		{ t = 0.3333333433, cf = { 0.00012207031, -1.335144e-05, -4.9591064e-05, 1, 0, 0, 0, 0.57359874, -0.81913656, 0, 0.81913656, 0.57359874 } },
		{ t = 0.6666666865, cf = { 0, -9.5367432e-07, 0, 1, 0, 0, 0, -0.96592975, -0.2588048, 0, 0.2588048, -0.96592975 } },
	},
	RightLowerArm = {
		{ t = 0, cf = { -6.1035156e-05, 9.5367432e-07, 0, 1, 0, 0, 0, 0.96592963, -0.2588048, 0, 0.2588048, 0.96592963 } },
		{ t = 0.3333333433, cf = { -0.00021362305, -1.1444092e-05, 1.9073486e-06, 1, 0, 0, 0, -0.422593, -0.90631962, 0, 0.90631962, -0.422593 } },
		{ t = 0.6666666865, cf = { -6.1035156e-05, 9.5367432e-07, 0, 1, 0, 0, 0, 0.96592963, -0.2588048, 0, 0.2588048, 0.96592963 } },
	},
	LeftUpperLeg = {
		{ t = 0, cf = { 3.0517578e-05, -1.1920929e-05, -7.6293945e-06, 0.99619442, 0.087158918, 1.2101606e-05, -0.084188461, 0.96227908, -0.25871089, -0.022560608, 0.25772533, 0.96595478 } },
		{ t = 0.3333333433, cf = { 3.0517578e-05, -1.3828278e-05, -1.1444092e-05, 0.99620807, 0.086672932, -0.0075709736, -0.084038198, 0.93608725, -0.34158191, -0.022518814, 0.34092292, 0.93982148 } },
		{ t = 0.6666666865, cf = { 3.0517578e-05, -1.1920929e-05, -7.6293945e-06, 0.99619442, 0.087158918, 1.2101606e-05, -0.084188461, 0.96227908, -0.25871089, -0.022560608, 0.25772533, 0.96595478 } },
	},
	LeftLowerLeg = {
		{ t = 0, cf = { 6.1035156e-05, -1.9073486e-06, -3.8146973e-06, 1, 0, 0, 0, 0.96592963, 0.2588048, 0, -0.2588048, 0.96592963 } },
		{ t = 0.3333333433, cf = { 3.0517578e-05, 1.9073486e-06, -1.1444092e-05, 1, 0, 0, 0, 0.81920767, 0.573497, 0, -0.573497, 0.81920767 } },
		{ t = 0.6666666865, cf = { 6.1035156e-05, -1.9073486e-06, -3.8146973e-06, 1, 0, 0, 0, 0.96592963, 0.2588048, 0, -0.2588048, 0.96592963 } },
	},
	LeftFoot = {
		{ t = 0, cf = { -6.1035156e-05, -7.6293945e-06, 7.6293945e-06, 1, 0, 0, 0, 0.9848125, 0.17362115, 0, -0.17362115, 0.9848125 } },
		{ t = 0.6666666865, cf = { -6.1035156e-05, -7.6293945e-06, 7.6293945e-06, 1, 0, 0, 0, 0.9848125, 0.17362115, 0, -0.17362115, 0.9848125 } },
	},
	RightUpperLeg = {
		{ t = 0, cf = { 9.1552734e-05, -1.4305115e-06, 2.6702881e-05, 0.99619442, -0.087158918, -1.2101606e-05, 0.084188461, 0.96227908, -0.25871089, 0.022560608, 0.25772533, 0.96595478 } },
		{ t = 0.3333333433, cf = { 9.1552734e-05, -2.8610229e-06, 2.6702881e-05, 0.99620807, -0.086673267, 0.0075671701, 0.084039189, 0.93611723, -0.3414996, 0.022515126, 0.34084061, 0.93985146 } },
		{ t = 0.6666666865, cf = { 9.1552734e-05, -1.4305115e-06, 2.6702881e-05, 0.99619442, -0.087158918, -1.2101606e-05, 0.084188461, 0.96227908, -0.25871089, 0.022560608, 0.25772533, 0.96595478 } },
	},
	RightLowerLeg = {
		{ t = 0, cf = { 6.1035156e-05, 1.9073486e-06, -4.5776367e-05, 1, 0, 0, 0, 0.96592963, 0.2588048, 0, -0.2588048, 0.96592963 } },
		{ t = 0.3333333433, cf = { 6.1035156e-05, -3.8146973e-06, -4.196167e-05, 1, 0, 0, 0, 0.81920767, 0.573497, 0, -0.573497, 0.81920767 } },
		{ t = 0.6666666865, cf = { 6.1035156e-05, 1.9073486e-06, -4.5776367e-05, 1, 0, 0, 0, 0.96592963, 0.2588048, 0, -0.2588048, 0.96592963 } },
	},
	RightFoot = {
		{ t = 0, cf = { 3.0517578e-05, 0, 0, 1, 0, 0, 0, 0.9848125, 0.17362115, 0, -0.17362115, 0.9848125 } },
		{ t = 0.6666666865, cf = { 3.0517578e-05, 0, 0, 1, 0, 0, 0, 0.9848125, 0.17362115, 0, -0.17362115, 0.9848125 } },
	},
}

function PullUpAnimMath.ComputeSpeed(repInterval: number?, speedMult: number?): number
	local interval = math.max(0.05, repInterval or PullUpAnimMath.DEFAULT_REP_INTERVAL)
	return (PullUpAnimMath.PULL_UP_LENGTH / interval) * (speedMult or 1)
end

function PullUpAnimMath.SampleTimePosition(elapsed: number, repInterval: number?, speedMult: number?): number
	local speed = PullUpAnimMath.ComputeSpeed(repInterval, speedMult)
	return (elapsed * speed) % PullUpAnimMath.PULL_UP_LENGTH
end

function PullUpAnimMath.StepPhase(timePos: number, dt: number, repInterval: number?, speedMult: number?): number
	local speed = PullUpAnimMath.ComputeSpeed(repInterval, speedMult)
	return (timePos + math.max(0, dt) * speed) % PullUpAnimMath.PULL_UP_LENGTH
end

function PullUpAnimMath.FindSurroundingKeys(keys: { PoseKey }, timePos: number): (PoseKey, PoseKey, number)
	local count = #keys
	if count == 0 then
		return { t = 0, cf = IDENTITY_CF }, { t = 0, cf = IDENTITY_CF }, 0
	end
	if timePos <= keys[1].t or count == 1 then
		return keys[1], keys[1], 0
	end
	for i = 1, count - 1 do
		local a = keys[i]
		local b = keys[i + 1]
		if timePos <= b.t then
			local span = b.t - a.t
			local frac = if span > 1e-6 then math.clamp((timePos - a.t) / span, 0, 1) else 0
			return a, b, frac
		end
	end
	return keys[count], keys[count], 0
end

local function toCFrame(c: { number }): CFrame
	return CFrame.new(
		c[1], c[2], c[3],
		c[4], c[5], c[6],
		c[7], c[8], c[9],
		c[10], c[11], c[12]
	)
end

function PullUpAnimMath.SampleBonePosition(boneName: string, timePos: number): Vector3
	local keys = PullUpAnimMath.R15_TRACKS[boneName]
	if not keys then
		return Vector3.zero
	end
	local a, b, frac = PullUpAnimMath.FindSurroundingKeys(keys, timePos)
	return Vector3.new(
		a.cf[1] + (b.cf[1] - a.cf[1]) * frac,
		a.cf[2] + (b.cf[2] - a.cf[2]) * frac,
		a.cf[3] + (b.cf[3] - a.cf[3]) * frac
	)
end

function PullUpAnimMath.SampleBoneCFrame(boneName: string, timePos: number): CFrame
	local keys = PullUpAnimMath.R15_TRACKS[boneName]
	if not keys then
		return CFrame.new()
	end
	local a, b, frac = PullUpAnimMath.FindSurroundingKeys(keys, timePos)
	local ca = toCFrame(a.cf)
	if frac <= 1e-5 or a == b then
		return ca
	end
	return ca:Lerp(toCFrame(b.cf), frac)
end

function PullUpAnimMath.SampleAllBoneCFrames(timePos: number): { [string]: CFrame }
	local out: { [string]: CFrame } = {}
	for boneName in pairs(PullUpAnimMath.R15_TRACKS) do
		out[boneName] = PullUpAnimMath.SampleBoneCFrame(boneName, timePos)
	end
	return out
end

function PullUpAnimMath.ComputeHandLockOffset(barPos: Vector3, leftHandPos: Vector3, rightHandPos: Vector3): Vector3
	return barPos - (leftHandPos + rightHandPos) * 0.5
end

function PullUpAnimMath.ComputeTrainingCamera(barPos: Vector3): (Vector3, Vector3)
	local focusPos = barPos + PullUpAnimMath.CAMERA_FOCUS_OFFSET
	local camPos = focusPos + PullUpAnimMath.CAMERA_VIEW_OFFSET
	return camPos, focusPos
end

return PullUpAnimMath
