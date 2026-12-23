--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local AreasConfig: any = if Config then require(Config:WaitForChild("AreasConfig")) else nil
local AnimalAnimator = require(Shared:WaitForChild("AnimalAnimator"))
local AnimalVisuals = require(Shared:WaitForChild("AnimalVisuals"))
local GuardianGateMath = require(Shared:WaitForChild("GuardianGateMath"))
local SurfMath = require(Shared:WaitForChild("SurfMath"))

local parentContainer: any = if script then script.Parent else nil
local BossKnockbackVFX: any = if parentContainer and typeof(parentContainer.WaitForChild) == "function"
	then require(parentContainer:WaitForChild("BossKnockbackVFX"))
	else nil

local GuardianPatrolController = {}

export type GateImpactEvent = {
	areaKey: string,
	worldPos: Vector3,
	zoneColor: Color3,
}

type BossState = "Patrol" | "GateBlock" | "KnockedOut"

type JointWeldAnim = {
	weld: Weld,
	baseC0: CFrame,
	axis: Vector3,
	amp: number,
	freq: number,
	phaseOffset: number,
}

type PatrolEntry = {
	model: Model,
	rootPart: BasePart?,
	slopeFloor: BasePart?,
	areaKey: string?,
	gateDistance: number?,
	triggerDistance: number?,
	isFinalBiome: boolean,
	zoneColor: Color3,
	originCF: CFrame,
	originRot: CFrame,
	currentPos: Vector3,
	targetPos: Vector3,
	localPosX: number,
	localPosZ: number,
	targetLocalX: number,
	targetLocalZ: number,
	rearLocalZ: number,
	limitX: number,
	limitZ: number,
	currentYaw: number,
	moveSpeed: number,
	heightAboveSurface: number,
	pivotToBottom: number,
	localHeight: number,
	bobAmp: number,
	phase: number,
	anim: any?,
	isFlyer: boolean,
	isUprightHover: boolean,
	facesPlusZ: boolean,
	stationary: boolean,
	jointWelds: { JointWeldAnim },
	state: BossState,
	knockbackStartTime: number,
	knockbackSide: number,
	knockbackOriginX: number,
	knockbackOriginZ: number,
	knockbackTriggered: boolean,
	knockbackBounceFxFired: boolean,
	knockbackLowGfx: boolean,
}

local MAX_ANIMATE_DIST = 360
local GATE_ANIMATE_DIST = 1400
local GUARDIAN_TARGET_HEIGHT = 22
local HOVER_BOB_AMP = 1.1

local entries: { PatrolEntry } = {}
local tracked: { [Model]: boolean } = {}
local gateModeActive = false
local rollTargetX = 0
local initialized = false

local function resolveMoveInfo(model: Model): (string, string, boolean, boolean, boolean)
	local tag = model:GetAttribute("GuardianModelName")
	local rawName = if typeof(tag) == "string" and #tag > 0 then tag else model.Name
	local moveKind = AnimalVisuals.ResolveMoveKind(rawName, model:GetAttribute("Move"))
	local isFlyer = SurfMath.IsFlyerModel(rawName, moveKind)
	local isSwimmer = moveKind == "Swim"
	local isDrifter = moveKind == "Drift"
	local animState = if isFlyer
		then "Fly"
		elseif isSwimmer then "Swim"
		elseif isDrifter then "Drift"
		elseif moveKind == "Slither" then "Slither"
		else "Walk"
	return moveKind, animState, isFlyer, isSwimmer, isDrifter
end

local function setupJointWelds(model: Model, rootPart: BasePart?, isFlyer: boolean, bboxSize: Vector3): { JointWeldAnim }
	if not rootPart then
		return {}
	end
	local hasJointParts = false
	for _, d in ipairs(model:GetDescendants()) do
		if d.Name == "JointPart" then
			hasJointParts = true
			break
		end
	end
	if not hasJointParts then
		return {}
	end

	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			local isRoot = (d == rootPart)
			d.Anchored = isRoot
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = not isRoot
		end
	end

	local rootCF = rootPart.CFrame
	local list: { JointWeldAnim } = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Weld") and d.Part0 and d.Part1 and d.Part1.Name == "JointPart" then
			local rel = rootCF:PointToObjectSpace(d.Part1.Position)
			if SurfMath.IsLateralLimbJoint(rel, bboxSize) then
				local isLeft = rel.X < 0
				if isFlyer and rel.Y > 0.05 then
					table.insert(list, {
						weld = d,
						baseC0 = d.C0,
						axis = Vector3.new(0, 0, 1),
						amp = math.rad(34),
						freq = 6.5,
						phaseOffset = if isLeft then 0 else math.pi,
					})
				else
					table.insert(list, {
						weld = d,
						baseC0 = d.C0,
						axis = Vector3.new(1, 0, 0),
						amp = math.rad(25),
						freq = 3.6,
						phaseOffset = if isLeft then 0 else math.pi,
					})
				end
			end
		end
	end
	return list
end

local function pickLocalWaypoint(limitX: number, limitZ: number): (number, number)
	local rx = (math.random() * 2 - 1) * limitX
	local rz = (math.random() * 2 - 1) * limitZ
	return rx, rz
end

local function pickFallbackWaypoint(fallbackPos: Vector3): Vector3
	return fallbackPos + Vector3.new((math.random() * 2 - 1) * 28, 0, (math.random() * 2 - 1) * 28)
end

local function applyModelCFrame(e: PatrolEntry, targetCF: CFrame, now: number, jointSpeedMult: number?)
	local speedMult = jointSpeedMult or 1.0
	if #e.jointWelds > 0 and e.rootPart and e.rootPart.Parent then
		e.rootPart.CFrame = targetCF
		for _, jw in ipairs(e.jointWelds) do
			if jw.weld.Parent then
				local angle = math.sin(now * jw.freq * speedMult + e.phase + jw.phaseOffset) * jw.amp
				jw.weld.C0 = jw.baseC0 * CFrame.fromAxisAngle(jw.axis, angle)
			end
		end
	else
		e.model:PivotTo(targetCF)
	end
end

local function applyEntryTransform(e: PatrolEntry, now: number)
	local bobOffset = if e.bobAmp > 0 then math.sin(now * 2.6 + e.phase) * e.bobAmp else 0
	local facingRot = if e.facesPlusZ then CFrame.Angles(0, math.pi, 0) else CFrame.new()
	local targetCF: CFrame

	if e.stationary then
		targetCF = CFrame.new(e.currentPos + Vector3.new(0, bobOffset, 0)) * e.originRot
	elseif e.slopeFloor and e.slopeFloor.Parent then
		local sf = e.slopeFloor
		local topSurfY = sf.Size.Y * 0.5
		local floorLocalY = topSurfY + e.heightAboveSurface + bobOffset
		local localCF = CFrame.new(e.localPosX, floorLocalY, e.localPosZ)
		if e.isUprightHover then
			local worldPos = (sf.CFrame * localCF).Position
			e.currentPos = worldPos
			targetCF = CFrame.new(worldPos) * CFrame.Angles(0, e.currentYaw, 0) * facingRot
		else
			local slopeCF = sf.CFrame * localCF
			e.currentPos = slopeCF.Position
			targetCF = slopeCF * CFrame.Angles(0, e.currentYaw, 0) * facingRot
		end
	else
		targetCF = CFrame.new(e.currentPos + Vector3.new(0, bobOffset, 0)) * CFrame.Angles(0, e.currentYaw, 0) * facingRot
	end

	applyModelCFrame(e, targetCF, now, 1.0)
end

local function applyKnockedTransform(e: PatrolEntry, now: number)
	local sf = e.slopeFloor
	if not (sf and sf.Parent) then
		return
	end
	local elapsed = math.max(0, now - e.knockbackStartTime)
	local flopHeight = math.max(2.6, e.pivotToBottom * 0.48)
	local sample = GuardianGateMath.SampleKnockback(elapsed, e.knockbackSide, e.heightAboveSurface, flopHeight)

	local halfFloorX = math.max(8, sf.Size.X * 0.5 - 8)
	local lx = math.clamp(e.knockbackOriginX + sample.offsetX, -halfFloorX, halfFloorX)
	local lz = e.knockbackOriginZ + sample.offsetZ
	if e.isFinalBiome then
		lz = math.max(lz, -sf.Size.Z * 0.5 + 10)
	end
	local topSurfY = sf.Size.Y * 0.5
	local ly = topSurfY + sample.offsetY

	local baseCF = sf.CFrame * CFrame.new(lx, ly, lz)
	local facingRot = if e.facesPlusZ then CFrame.Angles(0, math.pi, 0) else CFrame.new()
	-- Apply tumble pitch/roll first so the boss lies parallel to the slope floor, then spin yaw around slope normal
	local yawRot = CFrame.Angles(0, GuardianGateMath.FACE_UPHILL_YAW + sample.yawOffsetRad, 0)
	local tumbleRot = CFrame.Angles(sample.pitchRad, 0, sample.rollRad)
	local targetCF = baseCF * yawRot * tumbleRot * facingRot
	e.currentPos = baseCF.Position

	if not e.knockbackBounceFxFired and sample.phase ~= "Launch" then
		e.knockbackBounceFxFired = true
		if BossKnockbackVFX then
			local groundPos = (sf.CFrame * CFrame.new(lx, topSurfY + 0.5, lz)).Position
			BossKnockbackVFX.SpawnBounceDust(groundPos, e.zoneColor, e.knockbackLowGfx)
		end
	end

	if e.anim and typeof(e.anim.speed) == "number" then
		e.anim.speed = if sample.phase == "Dizzy" then 0.25 else 1.5
	end
	local jointSpeed = if sample.phase == "Dizzy" then 0.3 else 1.5
	applyModelCFrame(e, targetCF, now, jointSpeed)

	if BossKnockbackVFX and e.areaKey and sample.starsAlpha > 0.01 then
		local headLift = math.max(5.5, e.localHeight * 0.34)
		local headPos = baseCF.Position + sf.CFrame.UpVector * headLift
		local crownRadius = math.clamp(e.localHeight * 0.28, 3.2, 7.2)
		BossKnockbackVFX.UpdateDizzyCrown(
			e.areaKey,
			headPos,
			crownRadius,
			sample.starOrbitAngle,
			sample.starsAlpha,
			e.knockbackLowGfx
		)
	end
end

local function startEntryKnockback(e: PatrolEntry, now: number, isLowGraphics: boolean?): GateImpactEvent?
	if e.stationary or not (e.slopeFloor and e.slopeFloor.Parent) then
		return nil
	end
	e.state = "KnockedOut"
	e.knockbackTriggered = true
	e.knockbackBounceFxFired = false
	e.knockbackStartTime = now
	e.knockbackLowGfx = isLowGraphics == true
	e.localPosZ = e.rearLocalZ
	e.knockbackOriginX = e.localPosX
	e.knockbackOriginZ = e.localPosZ
	e.knockbackSide = GuardianGateMath.ChooseKnockbackSide(e.localPosX)

	local sf = e.slopeFloor
	local topSurfY = sf.Size.Y * 0.5
	local impactBasePos = (sf.CFrame * CFrame.new(e.knockbackOriginX, topSurfY + e.heightAboveSurface, e.knockbackOriginZ)).Position
	e.currentPos = impactBasePos
	local hitWorldPos = impactBasePos + Vector3.new(0, math.max(3.5, e.localHeight * 0.22), 0)

	if BossKnockbackVFX then
		BossKnockbackVFX.SpawnImpactBurst(hitWorldPos, e.zoneColor, isLowGraphics)
	end
	applyKnockedTransform(e, now)

	return {
		areaKey = e.areaKey or "",
		worldPos = hitWorldPos,
		zoneColor = e.zoneColor,
	}
end

function GuardianPatrolController.EnterGateBlockMode(initialLateralX: number?)
	gateModeActive = true
	rollTargetX = if typeof(initialLateralX) == "number" then initialLateralX else 0
	if BossKnockbackVFX then
		BossKnockbackVFX.ClearAll()
	end
	for _, e in ipairs(entries) do
		if not e.stationary and e.slopeFloor and e.slopeFloor.Parent then
			e.state = "GateBlock"
			e.knockbackTriggered = false
			e.knockbackBounceFxFired = false
			e.knockbackStartTime = 0
			if e.anim and typeof(e.anim.speed) == "number" then
				e.anim.speed = 1.0
			end
		end
	end
end

function GuardianPatrolController.UpdateRollProgress(
	prevDist: number,
	curDist: number,
	lateralX: number,
	beatenGuardians: { [string]: boolean }?,
	isLowGraphics: boolean?
): { GateImpactEvent }
	if not gateModeActive then
		GuardianPatrolController.EnterGateBlockMode(lateralX)
	end
	rollTargetX = lateralX
	local impacts: { GateImpactEvent } = {}
	if typeof(beatenGuardians) ~= "table" then
		return impacts
	end

	local now = os.clock()
	for _, e in ipairs(entries) do
		if e.stationary or e.state ~= "GateBlock" or not e.areaKey or not e.gateDistance then
			continue
		end
		if beatenGuardians[e.areaKey] == true then
			local checkDist = e.triggerDistance or e.gateDistance
			local leadOverride: number? = if e.triggerDistance ~= nil then 0 else nil
			if GuardianGateMath.ShouldTriggerGatePass(prevDist, curDist, checkDist, e.knockbackTriggered, leadOverride) then
				local ev = startEntryKnockback(e, now, isLowGraphics)
				if ev then
					table.insert(impacts, ev)
				end
			end
		end
	end
	return impacts
end

function GuardianPatrolController.TriggerBossKnockback(areaKey: string, isLowGraphics: boolean?): GateImpactEvent?
	if typeof(areaKey) ~= "string" or #areaKey == 0 then
		return nil
	end
	local now = os.clock()
	for _, e in ipairs(entries) do
		if not e.stationary and e.areaKey == areaKey and e.state ~= "KnockedOut" then
			return startEntryKnockback(e, now, isLowGraphics)
		end
	end
	return nil
end

function GuardianPatrolController.ExitGateBlockMode()
	gateModeActive = false
	if BossKnockbackVFX then
		BossKnockbackVFX.ClearAll()
	end
	local now = os.clock()
	for _, e in ipairs(entries) do
		if not e.stationary then
			e.state = "Patrol"
			e.knockbackTriggered = false
			e.knockbackStartTime = 0
			if e.anim and typeof(e.anim.speed) == "number" then
				e.anim.speed = 1.0
			end
			if e.slopeFloor and e.slopeFloor.Parent then
				e.localPosX = math.clamp(e.localPosX, -e.limitX, e.limitX)
				e.localPosZ = math.clamp(e.localPosZ, -e.limitZ, e.limitZ)
				e.targetLocalX, e.targetLocalZ = pickLocalWaypoint(e.limitX, e.limitZ)
			end
			applyEntryTransform(e, now)
		end
	end
end

function GuardianPatrolController.Init()
	if initialized then
		return
	end
	initialized = true
	entries = {}
	tracked = {}
	gateModeActive = false

	local function registerStatue(inst: Instance)
		if not inst:IsA("Model") or tracked[inst] then
			return
		end
		if inst.Name ~= "GuardianStatue" and inst:GetAttribute("AnimatedGuardian") ~= true then
			return
		end
		tracked[inst] = true

		local stationary = inst:GetAttribute("StationaryShowcase") == true
		local targetH = inst:GetAttribute("ShowcaseTargetHeight")
		local goalH = if typeof(targetH) == "number" and targetH > 0 then targetH else GUARDIAN_TARGET_HEIGHT

		local rootPart = inst.PrimaryPart
			or inst:FindFirstChild("Root") :: BasePart?
			or inst:FindFirstChildWhichIsA("BasePart", true)
		if rootPart then
			if not inst.PrimaryPart then
				inst.PrimaryPart = rootPart
			end
			-- Sync WorldPivot & PivotOffset to Root so PivotTo NEVER shifts bosses using a stale pivot!
			pcall(function()
				rootPart.PivotOffset = CFrame.identity
				inst.WorldPivot = rootPart.CFrame
			end)
		end

		local prePivotCF = if rootPart then rootPart.CFrame else inst:GetPivot()
		local preMin, preMax = AnimalVisuals.MeasureLocalBounds(inst, prePivotCF)
		local preSize = preMax - preMin
		local originBottomY = prePivotCF.Position.Y + preMin.Y

		pcall(function()
			local maxDim = math.max(preSize.X, preSize.Y, preSize.Z, 0.1)
			if stationary or maxDim < goalH then
				inst:ScaleTo(inst:GetScale() * (goalH / maxDim))
			end
		end)

		if rootPart then
			pcall(function()
				inst.WorldPivot = rootPart.CFrame
			end)
		end

		local postPivotCF = if rootPart then rootPart.CFrame else inst:GetPivot()
		local postMin, postMax = AnimalVisuals.MeasureLocalBounds(inst, postPivotCF)
		local localSize = postMax - postMin
		local pivotToBottom = math.max(0, -postMin.Y)
		local localHeight = math.max(0.1, localSize.Y)
		local extX = math.max(math.abs(postMin.X), math.abs(postMax.X))
		local extZ = math.max(math.abs(postMin.Z), math.abs(postMax.Z))
		local horizCornerRadius = math.sqrt(extX * extX + extZ * extZ)

		for _, d in ipairs(inst:GetDescendants()) do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
			end
		end

		local zoneModel = if inst.Parent and inst.Parent.Parent then inst.Parent.Parent else nil
		local slopeFloor = if not stationary and zoneModel
			then zoneModel:FindFirstChild("SlopeFloor") :: BasePart?
			else nil
		local areaKey: string? = if not stationary and zoneModel then zoneModel.Name else nil
		local areaCfg: any = if areaKey and AreasConfig and AreasConfig.ByKey then AreasConfig.ByKey[areaKey] else nil
		local gateDistance: number? = if areaCfg then (areaCfg.StartDistance + areaCfg.Length) else nil
		local totalAreas = if AreasConfig and typeof(AreasConfig.List) == "table" then #AreasConfig.List else 0
		local isFinalBiome = if areaCfg and totalAreas > 0 then (areaCfg.Index == totalAreas) else false
		local zoneColor: Color3 = if areaCfg and areaCfg.Color then areaCfg.Color else Color3.fromRGB(255, 210, 65)

		local originCF = postPivotCF
		local originRot = originCF - originCF.Position

		local moveKind, animState, isFlyer = resolveMoveInfo(inst)
		-- On mountain SlopeFloors, keep winged bosses grounded right on the floor just like
		-- non-winged bosses so surfing eggs collide cleanly into them instead of sliding underneath.
		local onSlopeFloor = (not stationary) and slopeFloor ~= nil and slopeFloor.Parent ~= nil
		local isHoverer = isFlyer and not onSlopeFloor
		local isUprightHover = isFlyer and not onSlopeFloor
		local bobAmp = if isHoverer then HOVER_BOB_AMP else 0

		local hasBones = inst:FindFirstChildWhichIsA("Bone", true) ~= nil
		-- Slight tuck on bone meshes whose bounding box extends ~0.4-0.9 studs past actual feet
		local footTuck = if hasBones then math.min(0.6, localHeight * 0.03) else 0.05

		local heightAboveSurface: number
		if onSlopeFloor then
			-- Plant every biome boss (winged or not) directly on the slope floor at surfer height
			heightAboveSurface = math.max(0.5, pivotToBottom - footTuck)
		else
			heightAboveSurface = if isFlyer then (pivotToBottom + 3.0 + bobAmp) else math.max(0.5, pivotToBottom - footTuck)
		end

		local limitX, limitZ = 28, 28
		local localPosX, localPosZ = 0, 0
		local targetLocalX, targetLocalZ = 0, 0
		local startPos: Vector3
		local targetPos: Vector3

		if stationary then
			-- Raycast to the real ground below stationary showcase statues so none float in mid-air
			local rayParams = RaycastParams.new()
			rayParams.FilterType = Enum.RaycastFilterType.Exclude
			local sbpFolder = Workspace:FindFirstChild("SafezoneBossPreview")
			rayParams.FilterDescendantsInstances = if sbpFolder then { sbpFolder } else { inst }
			local rayRes = Workspace:Raycast(Vector3.new(originCF.Position.X, originCF.Position.Y + 15, originCF.Position.Z), Vector3.new(0, -60, 0), rayParams)
			local floorY = if rayRes then rayRes.Position.Y else originBottomY
			local groundedY = floorY + (if isFlyer then (pivotToBottom + 0.6 + bobAmp) else math.max(0.2, pivotToBottom - footTuck))
			startPos = Vector3.new(originCF.Position.X, groundedY, originCF.Position.Z)
			targetPos = startPos
		elseif slopeFloor and slopeFloor.Parent then
			limitX, limitZ = SurfMath.BiomePatrolBounds(slopeFloor.Size, localSize.X, localSize.Z)
			localPosX, localPosZ = pickLocalWaypoint(limitX, limitZ)
			targetLocalX, targetLocalZ = pickLocalWaypoint(limitX, limitZ)
			local topSurfY = slopeFloor.Size.Y * 0.5
			startPos = (slopeFloor.CFrame * CFrame.new(localPosX, topSurfY + heightAboveSurface, localPosZ)).Position
			targetPos = (slopeFloor.CFrame * CFrame.new(targetLocalX, topSurfY + heightAboveSurface, targetLocalZ)).Position
		else
			startPos = pickFallbackWaypoint(originCF.Position)
			targetPos = pickFallbackWaypoint(originCF.Position)
		end

		local okAnim, anim = false, nil
		if hasBones then
			okAnim, anim = pcall(function()
				return AnimalAnimator.new(inst, moveKind)
			end)
		end
		local jointWelds = if hasBones and okAnim and anim then {} else setupJointWelds(inst, rootPart, isFlyer, localSize)
		if okAnim and anim and typeof(anim.play) == "function" then
			anim.headCalm = 0.12
			anim.headSteady = 0.85
			anim.gestureHead = 0.35
			if onSlopeFloor then
				-- Keep winged bone bosses planted on the slope floor (no +0.3*H air hover) so surfers hit them head-on
				anim.hoverScale = 0
			end
			pcall(function()
				anim:play(animState)
			end)
		end

		local meshPart = inst:FindFirstChildWhichIsA("MeshPart", true)
		local facesPlusZ = SurfMath.ModelFacesPlusZ(
			hasBones,
			if rootPart then rootPart.CFrame.LookVector else nil,
			if meshPart then meshPart.CFrame.LookVector else nil
		)

		local rearLocalZ = GuardianGateMath.RearGateLocalZ(limitZ)
		local triggerDistance: number? = if areaCfg and slopeFloor
			then GuardianGateMath.BossGateTriggerDistance(
				areaCfg.StartDistance,
				areaCfg.Length,
				slopeFloor.Size.Z,
				rearLocalZ
			)
			else gateDistance
		local initialState: BossState = if gateModeActive and not stationary and slopeFloor then "GateBlock" else "Patrol"

		local entry: PatrolEntry = {
			model = inst,
			rootPart = rootPart,
			slopeFloor = slopeFloor,
			areaKey = areaKey,
			gateDistance = gateDistance,
			triggerDistance = triggerDistance,
			isFinalBiome = isFinalBiome,
			zoneColor = zoneColor,
			originCF = originCF,
			originRot = originRot,
			currentPos = startPos,
			targetPos = targetPos,
			localPosX = localPosX,
			localPosZ = localPosZ,
			targetLocalX = targetLocalX,
			targetLocalZ = targetLocalZ,
			rearLocalZ = rearLocalZ,
			limitX = limitX,
			limitZ = limitZ,
			currentYaw = 0,
			moveSpeed = if isHoverer then 18 else 13,
			heightAboveSurface = heightAboveSurface,
			pivotToBottom = pivotToBottom,
			localHeight = localHeight,
			bobAmp = bobAmp,
			phase = math.random() * math.pi * 2,
			anim = if okAnim then anim else nil,
			isFlyer = isFlyer,
			isUprightHover = isUprightHover,
			facesPlusZ = facesPlusZ,
			stationary = stationary,
			jointWelds = jointWelds,
			state = initialState,
			knockbackStartTime = 0,
			knockbackSide = -1,
			knockbackOriginX = 0,
			knockbackOriginZ = rearLocalZ,
			knockbackTriggered = false,
			knockbackBounceFxFired = false,
			knockbackLowGfx = false,
		}
		table.insert(entries, entry)

		-- Immediately place at the grounded position so bosses never sit buried before camera approaches
		applyEntryTransform(entry, os.clock())
	end

	for _, folderName in ipairs({ "MountainZones", "SafezoneBossPreview" }) do
		local folder = Workspace:FindFirstChild(folderName)
		if folder then
			for _, desc in ipairs(folder:GetDescendants()) do
				if desc:IsA("Model") then
					registerStatue(desc)
				end
			end
			folder.DescendantAdded:Connect(function(desc)
				if desc:IsA("Model") then
					registerStatue(desc)
				end
			end)
		end
	end

	local lastT = os.clock()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local dt = math.clamp(now - lastT, 1 / 240, 0.1)
		lastT = now

		local cam = Workspace.CurrentCamera
		local camPos = if cam then cam.CFrame.Position else nil
		for i = #entries, 1, -1 do
			local e = entries[i]
			if not e.model.Parent then
				if e.anim and typeof(e.anim.destroy) == "function" then
					pcall(function()
						e.anim:destroy()
					end)
				end
				if BossKnockbackVFX and e.areaKey then
					BossKnockbackVFX.ClearBoss(e.areaKey)
				end
				table.remove(entries, i)
				continue
			end

			if e.state == "KnockedOut" then
				if not camPos or (e.currentPos - camPos).Magnitude <= GATE_ANIMATE_DIST then
					applyKnockedTransform(e, now)
				end
				continue
			end

			if e.state == "GateBlock" and not e.stationary and e.slopeFloor and e.slopeFloor.Parent then
				e.localPosZ = GuardianGateMath.StepRearApproachZ(e.localPosZ, e.rearLocalZ, dt)
				local newX, velX, aimYaw = GuardianGateMath.StepGateTrack(e.localPosX, rollTargetX, e.limitX, dt)
				e.localPosX = newX
				local yawDiff = math.atan2(math.sin(aimYaw - e.currentYaw), math.cos(aimYaw - e.currentYaw))
				e.currentYaw += yawDiff * math.clamp(dt * 12.0, 0, 1)
				if e.anim and typeof(e.anim.speed) == "number" then
					e.anim.speed = math.clamp(1.0 + math.abs(velX) / 55, 1.0, 2.2)
				end
				if not camPos or (e.currentPos - camPos).Magnitude <= GATE_ANIMATE_DIST then
					applyEntryTransform(e, now)
				else
					-- Keep currentPos synced in world space so distance culling re-engages accurately
					local sf = e.slopeFloor
					e.currentPos = (sf.CFrame * CFrame.new(e.localPosX, sf.Size.Y * 0.5 + e.heightAboveSurface, e.localPosZ)).Position
				end
				continue
			end

			if camPos and (e.currentPos - camPos).Magnitude > MAX_ANIMATE_DIST then
				continue
			end

			if not e.stationary then
				if e.slopeFloor and e.slopeFloor.Parent then
					local dx = e.targetLocalX - e.localPosX
					local dz = e.targetLocalZ - e.localPosZ
					local dist = math.sqrt(dx * dx + dz * dz)
					if dist < 3 then
						e.targetLocalX, e.targetLocalZ = pickLocalWaypoint(e.limitX, e.limitZ)
						dx = e.targetLocalX - e.localPosX
						dz = e.targetLocalZ - e.localPosZ
						dist = math.sqrt(dx * dx + dz * dz)
					end
					if dist > 0.05 then
						local targetYaw: number
						if e.isUprightHover then
							local sf = e.slopeFloor
							local topSurfY = sf.Size.Y * 0.5
							local curWorld = (sf.CFrame * CFrame.new(e.localPosX, topSurfY + e.heightAboveSurface, e.localPosZ)).Position
							local tgtWorld = (sf.CFrame * CFrame.new(e.targetLocalX, topSurfY + e.heightAboveSurface, e.targetLocalZ)).Position
							local wdx = tgtWorld.X - curWorld.X
							local wdz = tgtWorld.Z - curWorld.Z
							targetYaw = math.atan2(-wdx, -wdz)
						else
							targetYaw = math.atan2(-dx, -dz)
						end
						local yawDiff = math.atan2(math.sin(targetYaw - e.currentYaw), math.cos(targetYaw - e.currentYaw))
						e.currentYaw += yawDiff * math.clamp(dt * 5.5, 0, 1)
						-- Only move forward once facing the target direction (never slide backward)
						if math.abs(yawDiff) < math.rad(25) then
							local step = math.min(dist, e.moveSpeed * dt)
							e.localPosX = math.clamp(e.localPosX + (dx / dist) * step, -e.limitX, e.limitX)
							e.localPosZ = math.clamp(e.localPosZ + (dz / dist) * step, -e.limitZ, e.limitZ)
						end
					end
				else
					local delta = e.targetPos - e.currentPos
					local dist = delta.Magnitude
					if dist < 3 then
						e.targetPos = pickFallbackWaypoint(e.originCF.Position)
						delta = e.targetPos - e.currentPos
						dist = delta.Magnitude
					end
					if dist > 0.05 then
						local targetYaw = math.atan2(-delta.X, -delta.Z)
						local yawDiff = math.atan2(math.sin(targetYaw - e.currentYaw), math.cos(targetYaw - e.currentYaw))
						e.currentYaw += yawDiff * math.clamp(dt * 5.5, 0, 1)
						if math.abs(yawDiff) < math.rad(25) then
							local step = math.min(dist, e.moveSpeed * dt)
							e.currentPos += (delta / dist) * step
						end
					end
				end
			end

			applyEntryTransform(e, now)
		end
	end)
end

return GuardianPatrolController