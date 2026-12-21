--!strict
-- Client-side wandering controller for animals placed on Summit Plots.
-- Each PetVisual remains parented to its Pad_* and smoothly roams within its plot's
-- fenced Floor bounds while syncing VoxelAnimalKit's walk/idle motion state.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimalVisuals = require(Shared:WaitForChild("AnimalVisuals"))
local SurfMath: any = nil
if typeof((Shared :: any).FindFirstChild) == "function" then
	local surfMathMod = Shared:FindFirstChild("SurfMath")
	if surfMathMod then
		local ok, mod = pcall(require, surfMathMod)
		if ok and typeof(mod) == "table" then
			SurfMath = mod
		end
	end
end

local PlotWanderController = {}

local MAX_ANIMATE_DISTANCE = 320
local MIN_IDLE_SECONDS = 1.6
local MAX_IDLE_SECONDS = 4.4
local ARRIVAL_THRESHOLD = 0.35
local TURN_SPEED_RAD = 7.5
local SHARP_TURN_RAD = math.rad(85)
local SHARP_TURN_MOVE_SCALE = 0.2
local FENCE_INSET_X = 2.2
local FENCE_INSET_Z = 2.5
local WELD_FLYER_HOVER_HEIGHT = 1.6
local WELD_FLYER_BOB_AMP = 0.35
local WELD_FLYER_BOB_FREQ = 2.8

export type WanderAgent = {
	model: Model?,
	plotModel: Instance?,
	floor: BasePart?,
	groundY: number,
	limitX: number,
	limitZ: number,
	localPos: Vector3,
	localTarget: Vector3,
	localYaw: number,
	baseSpeed: number,
	walkSpeed: number,
	state: "idle" | "walk",
	timer: number,
	facesPlusZ: boolean?,
	isWeldFlyer: boolean?,
	bobPhase: number?,
	rootPart: BasePart?,
	isWeldRig: boolean?,
}

function PlotWanderController.ComputeHoverOffset(isWeldFlyer: boolean, elapsed: number, phaseOffset: number): number
	if not isWeldFlyer then
		return 0
	end
	return WELD_FLYER_HOVER_HEIGHT + math.sin(elapsed * WELD_FLYER_BOB_FREQ + phaseOffset) * WELD_FLYER_BOB_AMP
end

local function xzDistance(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- Wraps an angle in radians into [-pi, pi].
function PlotWanderController.NormalizeAngle(angle: number): number
	local wrapped = (angle + math.pi) % (math.pi * 2)
	if wrapped < 0 then
		wrapped += math.pi * 2
	end
	return wrapped - math.pi
end

-- Returns the Roblox Y-axis yaw (radians) whose -Z LookVector points along (dx, 0, dz).
function PlotWanderController.YawForDirection(dx: number, dz: number): number
	return math.atan2(-dx, -dz)
end

-- Computes safe half-extents inside a plot Floor so pets stay clear of the fence rails.
function PlotWanderController.ComputeLocalLimits(floorSize: Vector3, petSize: Vector3): (number, number)
	local halfX = floorSize.X * 0.5
	local halfZ = floorSize.Z * 0.5
	local petRadius = math.clamp(math.max(petSize.X, petSize.Z) * 0.5, 1.0, 4.5)
	local minHalfX = math.min(2.0, halfX * 0.5)
	local minHalfZ = math.min(2.0, halfZ * 0.5)
	local limitX = math.max(minHalfX, halfX - (FENCE_INSET_X + petRadius))
	local limitZ = math.max(minHalfZ, halfZ - (FENCE_INSET_Z + petRadius))
	return limitX, limitZ
end

-- Picks a spread-out target in plot-local XZ coordinates.
function PlotWanderController.PickTargetLocal(
	curLocal: Vector3,
	limitX: number,
	limitZ: number,
	otherTargets: { Vector3 }?,
	rng: Random
): Vector3
	local minTravel = math.min(4.5, math.min(limitX, limitZ))
	local bestCandidate: Vector3? = nil
	local bestScore = -math.huge

	for _ = 1, 8 do
		local cand = Vector3.new(rng:NextNumber(-limitX, limitX), 0, rng:NextNumber(-limitZ, limitZ))
		local travelDist = xzDistance(cand, curLocal)
		local score = if travelDist >= minTravel then 1000 else travelDist

		if otherTargets and #otherTargets > 0 then
			local nearestOther = math.huge
			for _, other in ipairs(otherTargets) do
				local d = xzDistance(cand, other)
				if d < nearestOther then
					nearestOther = d
				end
			end
			score += math.min(nearestOther, 20)
		end

		if score > bestScore then
			bestScore = score
			bestCandidate = cand
		end
	end

	return bestCandidate or Vector3.new(0, 0, 0)
end

-- Advances one wander agent by dt seconds. Returns true if position/orientation changed and
-- an optional new motion mode ("idle" | "walk") when transitioning states.
function PlotWanderController.StepAgent(
	agent: WanderAgent,
	dt: number,
	rng: Random,
	otherTargets: { Vector3 }?
): (boolean, string?, number?)
	if dt <= 0 then
		return false, nil, nil
	end

	if agent.state == "idle" then
		agent.timer -= dt
		if agent.timer <= 0 then
			local target = PlotWanderController.PickTargetLocal(
				agent.localPos,
				agent.limitX,
				agent.limitZ,
				otherTargets,
				rng
			)
			local dist = xzDistance(target, agent.localPos)
			local speed = agent.baseSpeed * rng:NextNumber(0.9, 1.12)
			agent.localTarget = target
			agent.walkSpeed = speed
			agent.state = "walk"
			agent.timer = (dist / math.max(speed, 0.5)) + 3.0
			return false, "walk", speed
		end
		return false, nil, nil
	end

	agent.timer -= dt
	local dx = agent.localTarget.X - agent.localPos.X
	local dz = agent.localTarget.Z - agent.localPos.Z
	local dist = math.sqrt(dx * dx + dz * dz)

	if dist <= ARRIVAL_THRESHOLD or agent.timer <= 0 then
		if dist <= ARRIVAL_THRESHOLD then
			agent.localPos = Vector3.new(
				math.clamp(agent.localTarget.X, -agent.limitX, agent.limitX),
				0,
				math.clamp(agent.localTarget.Z, -agent.limitZ, agent.limitZ)
			)
		end
		agent.state = "idle"
		agent.timer = rng:NextNumber(MIN_IDLE_SECONDS, MAX_IDLE_SECONDS)
		return dist <= ARRIVAL_THRESHOLD, "idle", 0
	end

	local desiredYaw = PlotWanderController.YawForDirection(dx / dist, dz / dist)
	local diff = PlotWanderController.NormalizeAngle(desiredYaw - agent.localYaw)
	local maxTurn = TURN_SPEED_RAD * dt
	if math.abs(diff) <= maxTurn then
		agent.localYaw = desiredYaw
	else
		agent.localYaw = PlotWanderController.NormalizeAngle(agent.localYaw + math.sign(diff) * maxTurn)
	end

	local moveScale = if math.abs(diff) > SHARP_TURN_RAD then SHARP_TURN_MOVE_SCALE else 1.0
	local step = math.min(dist, agent.walkSpeed * moveScale * dt)
	local nextX = math.clamp(agent.localPos.X - math.sin(agent.localYaw) * step, -agent.limitX, agent.limitX)
	local nextZ = math.clamp(agent.localPos.Z - math.cos(agent.localYaw) * step, -agent.limitZ, agent.limitZ)
	agent.localPos = Vector3.new(nextX, 0, nextZ)
	return true, nil, nil
end

local function findAncestorPlot(inst: Instance, plotsFolder: Instance): Instance?
	local cur: Instance? = inst.Parent
	while cur and cur ~= plotsFolder do
		if cur.Parent == plotsFolder then
			return cur
		end
		cur = cur.Parent
	end
	return nil
end

local function isPetInPad(inst: Instance, plotsFolder: Instance): boolean
	if inst.Name ~= "PetVisual" or not inst:IsA("Model") then
		return false
	end
	local parent = inst.Parent
	if not parent or not parent:IsA("BasePart") then
		return false
	end
	local padsFolder = parent.Parent
	if not padsFolder or padsFolder.Name ~= "Pads" then
		return false
	end
	return findAncestorPlot(inst, plotsFolder) ~= nil
end

function PlotWanderController.Init(): () -> ()
	local rng = Random.new()
	local agents: { [Model]: WanderAgent } = {}
	local trackedModels: { [Model]: boolean } = {}
	local connections: { RBXScriptConnection } = {}
	local stopped = false
	local elapsed = 0

	local function removeAgent(model: Model)
		agents[model] = nil
		trackedModels[model] = nil
	end

	local function applyAgentPivot(agent: WanderAgent, elapsedTime: number)
		local model = agent.model
		local floor = agent.floor
		if not model or not floor or not model.Parent or not floor.Parent then
			return
		end
		local floorCf = floor.CFrame
		local worldXZ = floorCf:PointToWorldSpace(Vector3.new(agent.localPos.X, 0, agent.localPos.Z))
		local floorRot = floorCf - floorCf.Position
		local hoverY = PlotWanderController.ComputeHoverOffset(
			agent.isWeldFlyer == true,
			elapsedTime,
			agent.bobPhase or 0
		)
		local facingRot = if agent.facesPlusZ then CFrame.Angles(0, math.pi, 0) else CFrame.new()
		local worldPivot = CFrame.new(worldXZ.X, agent.groundY + hoverY, worldXZ.Z)
			* floorRot
			* CFrame.Angles(0, agent.localYaw, 0)
			* facingRot
		if agent.isWeldRig and agent.rootPart and agent.rootPart.Parent and model.PrimaryPart == agent.rootPart then
			agent.rootPart.CFrame = worldPivot
		else
			model:PivotTo(worldPivot)
		end
	end

	local function tryAttachPet(model: Model, plotsFolder: Instance)
		if stopped or trackedModels[model] then
			return
		end
		if not isPetInPad(model, plotsFolder) then
			return
		end
		trackedModels[model] = true

		local descConn: RBXScriptConnection? = nil
		local ancConn: RBXScriptConnection? = nil

		local function disconnectWaiters()
			if descConn then
				descConn:Disconnect()
				descConn = nil
			end
		end

		local function cleanup()
			disconnectWaiters()
			if ancConn then
				ancConn:Disconnect()
				ancConn = nil
			end
			removeAgent(model)
		end

		local function tryInitialize()
			if stopped or not model.Parent or not model:IsDescendantOf(Workspace) then
				cleanup()
				return
			end
			if agents[model] then
				disconnectWaiters()
				return
			end

			local plotModel = findAncestorPlot(model, plotsFolder)
			local floor = if plotModel then plotModel:FindFirstChild("Floor") else nil
			if not plotModel or not floor or not floor:IsA("BasePart") then
				return
			end

			if not model.PrimaryPart then
				local root = model:FindFirstChild("Root")
				if root and root:IsA("BasePart") then
					model.PrimaryPart = root
				else
					local anyPart = model:FindFirstChildWhichIsA("BasePart", true)
					if not anyPart then
						return
					end
				end
			end

			local _, petSize = model:GetBoundingBox()
			if math.max(petSize.X, petSize.Y, petSize.Z) < 0.05 then
				return
			end

			local originPivot = model:GetPivot()
			local localStart = floor.CFrame:PointToObjectSpace(originPivot.Position)
			local limitX, limitZ = PlotWanderController.ComputeLocalLimits(floor.Size, petSize)
			local clampedStart = Vector3.new(
				math.clamp(localStart.X, -limitX, limitX),
				0,
				math.clamp(localStart.Z, -limitZ, limitZ)
			)

			local rootInst = model.PrimaryPart or model:FindFirstChild("Root")
			local rootPart: BasePart? = if rootInst and rootInst:IsA("BasePart") then rootInst else nil
			local hasBones = model:FindFirstChildWhichIsA("Bone", true) ~= nil
			local hasMotor6D = model:FindFirstChildWhichIsA("Motor6D", true) ~= nil
			local hasWeld = model:FindFirstChildWhichIsA("Weld", true) ~= nil
			local isWeldRig = not hasBones and not hasMotor6D and hasWeld and rootPart ~= nil
			local speciesAttr = model:GetAttribute("SpeciesModel")
			local speciesName = if typeof(speciesAttr) == "string" and speciesAttr ~= "" then speciesAttr else model.Name
			local moveKind = if typeof((AnimalVisuals :: any).ResolveMoveKind) == "function"
				then AnimalVisuals.ResolveMoveKind(speciesName, model:GetAttribute("Move"))
				else "Walk"
			local isWeldFlyer = not hasBones and not hasMotor6D and moveKind == "Fly"

			local facesPlusZ = false
			if not hasMotor6D and SurfMath and typeof(SurfMath.ModelFacesPlusZ) == "function" then
				local hasJointPartRig = model:FindFirstChild("JointPart", true) ~= nil or hasWeld
				if hasBones or hasJointPartRig then
					local rootLook = if rootPart
						then rootPart.CFrame.LookVector
						else originPivot.LookVector
					local meshPart = model:FindFirstChildWhichIsA("MeshPart", true)
					local meshLook = if meshPart then meshPart.CFrame.LookVector else nil
					facesPlusZ = SurfMath.ModelFacesPlusZ(hasBones, rootLook, meshLook)
				end
			end

			local localLook = floor.CFrame:VectorToObjectSpace(originPivot.LookVector)
			local initialYaw = if (localLook.X * localLook.X + localLook.Z * localLook.Z) > 1e-4
				then (if facesPlusZ
					then PlotWanderController.YawForDirection(-localLook.X, -localLook.Z)
					else PlotWanderController.YawForDirection(localLook.X, localLook.Z))
				else 0

			local baseSpeed = math.clamp(petSize.Y * 1.35, 3.8, 7.2)
			local agent: WanderAgent = {
				model = model,
				plotModel = plotModel,
				floor = floor,
				groundY = originPivot.Position.Y,
				limitX = limitX,
				limitZ = limitZ,
				localPos = clampedStart,
				localTarget = clampedStart,
				localYaw = initialYaw,
				baseSpeed = baseSpeed,
				walkSpeed = baseSpeed,
				state = "idle",
				timer = rng:NextNumber(0.3, 2.2),
				facesPlusZ = facesPlusZ,
				isWeldFlyer = isWeldFlyer,
				bobPhase = rng:NextNumber(0, math.pi * 2),
				rootPart = rootPart,
				isWeldRig = isWeldRig,
			}
			agents[model] = agent
			if typeof((AnimalVisuals :: any).AttachModel) == "function" then
				AnimalVisuals.AttachModel(model)
			end
			AnimalVisuals.SetMotion(model, "idle", 0)
			if isWeldFlyer then
				applyAgentPivot(agent, elapsed)
			end
			disconnectWaiters()
		end

		ancConn = model.AncestryChanged:Connect(function()
			if not model.Parent or not model:IsDescendantOf(Workspace) then
				cleanup()
			elseif not agents[model] then
				task.defer(tryInitialize)
			end
		end)

		tryInitialize()
		if not agents[model] then
			descConn = model.DescendantAdded:Connect(function(d)
				if d:IsA("BasePart") then
					task.defer(tryInitialize)
				end
			end)
			task.delay(0.5, tryInitialize)
			task.delay(2.0, function()
				tryInitialize()
				disconnectWaiters()
			end)
		end
	end

	local function gatherPlotTargets(plotModel: Instance?, excludeModel: Model): { Vector3 }
		local targets: { Vector3 } = {}
		if not plotModel then
			return targets
		end
		for m, other in pairs(agents) do
			if m ~= excludeModel and other.plotModel == plotModel then
				local pt = if other.state == "walk" then other.localTarget else other.localPos
				table.insert(targets, pt)
			end
		end
		return targets
	end

	task.spawn(function()
		local plotsFolder = Workspace:WaitForChild("Plots", 15)
		if stopped or not plotsFolder then
			return
		end

		for _, desc in ipairs(plotsFolder:GetDescendants()) do
			if desc.Name == "PetVisual" and desc:IsA("Model") then
				tryAttachPet(desc, plotsFolder)
			end
		end

		table.insert(
			connections,
			plotsFolder.DescendantAdded:Connect(function(desc)
				if desc.Name == "PetVisual" and desc:IsA("Model") then
					task.defer(tryAttachPet, desc, plotsFolder)
				end
			end)
		)

		table.insert(
			connections,
			plotsFolder.DescendantRemoving:Connect(function(desc)
				if desc:IsA("Model") and trackedModels[desc] then
					removeAgent(desc)
				end
			end)
		)
	end)

	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(rawDt: number)
			local dt = math.min(rawDt, 0.1)
			elapsed += dt
			local cam = Workspace.CurrentCamera
			local camPos = if cam then cam.CFrame.Position else nil

			for model, agent in pairs(agents) do
				if not model.Parent or not agent.floor or not agent.floor.Parent then
					removeAgent(model)
					continue
				end
				if camPos then
					local worldPos = agent.floor.CFrame:PointToWorldSpace(agent.localPos)
					if (worldPos - camPos).Magnitude > MAX_ANIMATE_DISTANCE then
						continue
					end
				end

				local otherTargets = if agent.state == "idle" and agent.timer <= dt
					then gatherPlotTargets(agent.plotModel, model)
					else nil
				local moved, newMotion, newSpeed = PlotWanderController.StepAgent(agent, dt, rng, otherTargets)
				if newMotion then
					AnimalVisuals.SetMotion(model, newMotion, newSpeed)
				end
				if moved or agent.isWeldFlyer then
					applyAgentPivot(agent, elapsed)
				end
			end
		end)
	)

	return function()
		stopped = true
		for _, conn in ipairs(connections) do
			conn:Disconnect()
		end
		table.clear(connections)
		table.clear(agents)
		table.clear(trackedModels)
	end
end

return PlotWanderController
