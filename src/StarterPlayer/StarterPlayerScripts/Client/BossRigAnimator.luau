--!strict
-- Unified boss rig spawner + animator for Guardian fights.
-- Handles BOTH Smash Eggs rig families in ReplicatedStorage.ZoneBosses:
--   1. Bone MeshParts (Mesh_*): faces -Z locally, animated via AnimalAnimator.
--   2. JointPart Weld models (Bee, Eagle, Yeti, Demon, Phoenix, Pegasus, Reaper, Pumpking, Zorvex):
--      faces +Z locally, animated via Weld.C0 rotation on JointParts (only Root anchored).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimalAnimator = require(Shared:WaitForChild("AnimalAnimator"))

local BossRigAnimator = {}

type JointWeldAnim = {
	weld: Weld,
	baseC0: CFrame,
	axis: Vector3,
	amp: number,
	freq: number,
	phaseOffset: number,
	isWing: boolean,
}

export type BossHandle = {
	model: Model,
	baseScale: number,
	isFlyer: boolean,
	facesPlusZ: boolean,
	SetTransform: (self: BossHandle, pos: Vector3, lookAtPos: Vector3, extraPitch: number?, extraYaw: number?, extraRoll: number?) -> (),
	Update: (self: BossHandle, dt: number, elapsed: number) -> (),
	TriggerGesture: (self: BossHandle, name: string, duration: number?) -> (),
	FlashHit: (self: BossHandle, color: Color3, duration: number?) -> (),
	SetScaleAndFade: (self: BossHandle, scaleMult: number, transparencyAlpha: number) -> (),
	GetMouthPos: (self: BossHandle) -> Vector3,
	Destroy: (self: BossHandle) -> (),
}

local FLYER_NAMES: { [string]: boolean } = {
	Bee = true,
	Eagle = true,
	Phoenix = true,
	Pegasus = true,
	Demon = true,
	Reaper = true,
	Mesh_Dragon = true,
	Mesh_RockCandyDragon = true,
}

local function isFlyerModel(modelName: string): boolean
	if FLYER_NAMES[modelName] then
		return true
	end
	local stripped = string.gsub(modelName, "^Mesh_", "")
	local kind = AnimalAnimator.Kinds[modelName] or AnimalAnimator.Kinds[stripped]
	return kind == "Fly"
end

local function setupJointWelds(model: Model, rootPart: BasePart, isFlyer: boolean): { JointWeldAnim }
	local rootCF = rootPart.CFrame
	local list: { JointWeldAnim } = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Weld") and d.Part0 and d.Part1 and d.Part1.Name == "JointPart" then
			local rel = rootCF:PointToObjectSpace(d.Part1.Position)
			if math.abs(rel.X) > 0.6 or rel.Y > 0.2 then
				local isLeft = rel.X < 0
				local isWing = isFlyer and rel.Y > 0.1
				table.insert(list, {
					weld = d,
					baseC0 = d.C0,
					axis = if isWing then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0),
					amp = if isWing then math.rad(42) else math.rad(28),
					freq = if isWing then 11.0 else 4.5,
					phaseOffset = if isLeft then 0 else math.pi,
					isWing = isWing,
				})
			end
		end
	end
	return list
end

function BossRigAnimator.Spawn(modelName: string, basePos: Vector3, targetHeight: number, lookAtPos: Vector3): BossHandle?
	local bossesFolder = ReplicatedStorage:FindFirstChild("ZoneBosses")
	local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
	local tpl = (if bossesFolder then bossesFolder:FindFirstChild(modelName) else nil)
		or (if animalsFolder then animalsFolder:FindFirstChild(modelName) else nil)
	if not tpl or not tpl:IsA("Model") then
		return nil
	end

	local clone = tpl:Clone()
	clone.Name = "ActiveBiomeGuardian"
	local hasBones = clone:FindFirstChildWhichIsA("Bone", true) ~= nil
	local rootPart = clone.PrimaryPart or clone:FindFirstChild("Root") :: BasePart? or clone:FindFirstChildWhichIsA("BasePart", true)
	if rootPart and not clone.PrimaryPart then
		clone.PrimaryPart = rootPart
	end

	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BasePart") then
			-- Bone meshes anchor everything; JointWeld models anchor ONLY Root so Welds remain live.
			d.Anchored = if hasBones then true else (d == rootPart)
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end

	local _, size = clone:GetBoundingBox()
	local maxDim = math.max(size.X, size.Y, size.Z, 1)
	local currentScale = clone:GetScale()
	local baseScale = math.max(0.1, currentScale * (targetHeight / maxDim))
	clone:ScaleTo(baseScale)
	clone.Parent = Workspace

	local flyer = isFlyerModel(modelName)
	local stripped = string.gsub(modelName, "^Mesh_", "")
	local resolvedKind = AnimalAnimator.Kinds[modelName] or AnimalAnimator.Kinds[stripped] or (if flyer then "Fly" else "Walk")
	local anim: any = nil
	local jointWelds: { JointWeldAnim } = {}
	if hasBones then
		local okAnim, resAnim = pcall(function()
			return AnimalAnimator.new(clone, resolvedKind)
		end)
		if okAnim and resAnim then
			anim = resAnim
			pcall(function()
				anim:play(if resolvedKind == "Fly" then "Fly" elseif resolvedKind == "Swim" then "Swim" else "Idle", 0)
			end)
		end
	elseif rootPart then
		jointWelds = setupJointWelds(clone, rootPart, flyer)
	end

	-- Smash Eggs JointPart models face +Z locally; Bone Mesh_* models face -Z locally.
	local facesPlusZ = not hasBones
	local currentPos = basePos
	local currentLookAt = lookAtPos
	local currentScaleMult = 1
	local gestureName: string? = nil
	local gestureEnd = 0
	local gestureDur = 0.5
	local hitFlashEnd = 0
	local hitFlashDur = 0.12

	local hitHighlight = Instance.new("Highlight")
	hitHighlight.Name = "BossHitFlash"
	hitHighlight.DepthMode = Enum.HighlightDepthMode.Occluded
	hitHighlight.FillColor = Color3.new(1, 1, 1)
	hitHighlight.OutlineColor = Color3.fromRGB(255, 110, 80)
	hitHighlight.FillTransparency = 1
	hitHighlight.OutlineTransparency = 1
	hitHighlight.Adornee = clone
	hitHighlight.Parent = clone

	local destroyed = false
	local handle = {} :: BossHandle
	handle.model = clone
	handle.baseScale = baseScale
	handle.isFlyer = flyer
	handle.facesPlusZ = facesPlusZ

	local function buildFacingCF(pos: Vector3, target: Vector3, pitch: number, yaw: number, roll: number): CFrame
		local flatTarget = Vector3.new(target.X, pos.Y, target.Z)
		local dir = flatTarget - pos
		local lookCF: CFrame
		if dir.Magnitude < 0.05 then
			lookCF = CFrame.new(pos)
		elseif facesPlusZ then
			-- Flip look target so local +Z points at target
			lookCF = CFrame.lookAt(pos, pos - dir)
		else
			lookCF = CFrame.lookAt(pos, flatTarget)
		end
		return lookCF * CFrame.Angles(pitch, yaw, roll)
	end

	function handle:SetTransform(pos: Vector3, lookAt: Vector3, extraPitch: number?, extraYaw: number?, extraRoll: number?)
		if destroyed or not clone.Parent then
			return
		end
		currentPos = pos
		currentLookAt = lookAt
		local p = extraPitch or 0
		local y = extraYaw or 0
		local r = extraRoll or 0
		-- Apply active gesture body motion on top of base transform
		if gestureName and os.clock() < gestureEnd then
			local u = math.clamp(1 - (gestureEnd - os.clock()) / math.max(0.05, gestureDur), 0, 1)
			local wave = math.sin(u * math.pi)
			if gestureName == "Roar" then
				p += (if facesPlusZ then -0.28 else 0.28) * wave
			elseif gestureName == "Attack" or gestureName == "Stomp" then
				local thrust = math.sin(u * math.pi) * 2.5
				local fwd = (lookAt - pos)
				if fwd.Magnitude > 0.1 then
					pos += fwd.Unit * thrust
				end
				p += (if facesPlusZ then 0.24 else -0.24) * wave
			elseif gestureName == "Recoil" then
				local back = (pos - lookAt)
				if back.Magnitude > 0.1 then
					pos += back.Unit * (1.8 * wave)
				end
				p += (if facesPlusZ then -0.22 else 0.22) * wave
			elseif gestureName == "Thrash" then
				r += math.sin(u * math.pi * 6) * 0.22
			end
		end

		local cf = buildFacingCF(pos, lookAt, p, y, r)
		if #jointWelds > 0 and rootPart and rootPart.Parent then
			rootPart.CFrame = cf
		else
			clone:PivotTo(cf)
		end
	end

	function handle:Update(_dt: number, elapsed: number)
		if destroyed or not clone.Parent then
			return
		end
		local now = os.clock()
		if hitHighlight.Parent then
			if now < hitFlashEnd then
				local a = math.clamp((hitFlashEnd - now) / hitFlashDur, 0, 1)
				hitHighlight.FillTransparency = 1 - 0.55 * a
				hitHighlight.OutlineTransparency = 1 - 0.85 * a
			else
				hitHighlight.FillTransparency = 1
				hitHighlight.OutlineTransparency = 1
			end
		end

		if #jointWelds > 0 then
			local speedBoost = if gestureName == "Roar" or gestureName == "Attack" then 1.65 else 1.0
			local ampBoost = if gestureName == "Roar" then 1.45 elseif gestureName == "Attack" then 1.35 else 1.0
			for _, jw in ipairs(jointWelds) do
				if jw.weld.Parent then
					local phase = elapsed * jw.freq * speedBoost + jw.phaseOffset
					local angle = math.sin(phase) * jw.amp * ampBoost
					local scaledBase = CFrame.new(jw.baseC0.Position * currentScaleMult) * jw.baseC0.Rotation
					jw.weld.C0 = scaledBase * CFrame.fromAxisAngle(jw.axis, angle)
				end
			end
		end
	end

	function handle:TriggerGesture(name: string, duration: number?)
		if destroyed then
			return
		end
		local dur = duration or 0.65
		gestureName = name
		gestureDur = dur
		gestureEnd = os.clock() + dur
		if anim and typeof(anim.gesture) == "function" then
			local mapped = if name == "Attack" then "Pounce" elseif name == "Recoil" then "Shake" else name
			pcall(function()
				anim:gesture(mapped, dur)
			end)
		end
	end

	function handle:FlashHit(color: Color3, duration: number?)
		if destroyed or not hitHighlight.Parent then
			return
		end
		hitFlashDur = math.max(0.05, duration or 0.12)
		hitHighlight.FillColor = color
		hitHighlight.OutlineColor = color
		hitFlashEnd = os.clock() + hitFlashDur
	end

	function handle:SetScaleAndFade(scaleMult: number, transparencyAlpha: number)
		if destroyed or not clone.Parent then
			return
		end
		currentScaleMult = scaleMult
		clone:ScaleTo(math.max(0.05, baseScale * scaleMult))
		local t = math.clamp(transparencyAlpha, 0, 1)
		for _, d in ipairs(clone:GetDescendants()) do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = t
			end
		end
	end

	function handle:GetMouthPos(): Vector3
		local flatDir = Vector3.new(currentLookAt.X - currentPos.X, 0, currentLookAt.Z - currentPos.Z)
		local fwd = if flatDir.Magnitude > 0.1 then flatDir.Unit else Vector3.new(0, 0, 1)
		return currentPos + Vector3.new(0, targetHeight * 0.22, 0) + fwd * 4.2
	end

	function handle:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		if anim and typeof(anim.destroy) == "function" then
			pcall(function()
				anim:destroy()
			end)
		end
		for _, jw in ipairs(jointWelds) do
			if jw.weld.Parent then
				jw.weld.C0 = jw.baseC0
			end
		end
		table.clear(jointWelds)
		if hitHighlight and hitHighlight.Parent then
			hitHighlight:Destroy()
		end
		if clone and clone.Parent then
			clone:Destroy()
		end
	end

	handle:SetTransform(basePos, lookAtPos)
	return handle
end

return BossRigAnimator
