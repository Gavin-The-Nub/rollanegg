# Plot Animal Animations Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Animate all 163 obtainable egg animals on Summit Plots with species-appropriate movement (`Walk`/`Idle`, `Fly`/`Hover`, `Swim`/`Float`, `Slither`/`Coil`, `Drift`) synced to `PlotWanderController`.

**Architecture:** `PlotService` preserves the template's species name via a `SpeciesModel` attribute on each `PetVisual`. `AnimalVisuals` becomes the single client-side animation registry handling all three rig families (129 Bone rigs via `AnimalAnimator`, 20 JointPart/Weld rigs via lateral `Weld.C0` oscillation, and 14 Motor6D rigs via `VoxelAnimalKit`) and routes `SetMotion` to whichever rig owns the model. `PlotWanderController` calls `AnimalVisuals.AttachModel` on every plot pet, applies `SurfMath.ModelFacesPlusZ` so dragons and flipped `Mesh_*` models walk forward, and adds smooth hover lift + bobbing for flying JointPart models.

**Tech Stack:** Luau (Roblox), Lune test runner (`lune run tests/test_*.luau`).

## Global Constraints

- All 163 obtainable `ModelName` entries in `src/ReplicatedStorage/Config/PetsConfig.luau` must resolve to a valid movement kind (`"Walk"`, `"Fly"`, `"Swim"`, `"Slither"`, or `"Drift"`) and animate on plots without rebuilding `RollAnEggDownAMountain.rbxlx`.
- Never double-animate models that already carry the `VoxelAnimal` CollectionService tag (39 Bone models and 14 Motor6D models).
- Preserve all existing `AnimalVisuals` exports and `PlotWanderController` math/state machine APIs and tests.
- All client animation loops must respect `AnimalAnimator.MaxDistance` (250 studs) camera distance culling and clean up when a `PetVisual` is unparented/destroyed.

---

### Task 1: Preserve `SpeciesModel` Attribute on Spawned Plot Pets

**Files:**
- Modify: `src/ServerScriptService/PlotService.luau:89-125`
- Test: `tests/test_roll_and_plots.luau:650-685`

**Interfaces:**
- Consumes: `modelName` (string) already computed in `PlotService.buildPetVisual`.
- Produces: `PetVisual:GetAttribute("SpeciesModel") -> string` set on every cloned 3D animal `PetVisual` before `model.Parent = pad`.

- [ ] **Step 1: Write the failing test in `tests/test_roll_and_plots.luau`**

In `tests/test_roll_and_plots.luau`, add an assertion right after `Runner.assertTrue(snailVis ~= nil, ...)` (around line 677) verifying `SpeciesModel` is set on the cloned `PetVisual`:

```lua
local snailVis = padsByIndex[1]:FindFirstChild("PetVisual")
Runner.assertTrue(snailVis ~= nil, "PetVisual exists for cloned 3D Animal")
Runner.assertEq(snailVis:GetAttribute("SpeciesModel"), "Snail", "PlotService sets SpeciesModel attribute on cloned PetVisual")
Runner.assertTrue(snailVis:FindFirstChild("Highlight") ~= nil, "Gold mutation added Highlight to cloned 3D Animal")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_roll_and_plots.luau`
Expected: FAIL with `PlotService sets SpeciesModel attribute on cloned PetVisual` (got `nil`, expected `"Snail"`).

- [ ] **Step 3: Implement `SpeciesModel` attribute in `src/ServerScriptService/PlotService.luau`**

In `src/ServerScriptService/PlotService.luau` inside `buildPetVisual`, right after `model.Name = "PetVisual"` (around line 92):

```lua
	if template and template:IsA("Model") then
		model = template:Clone()
		model.Name = "PetVisual"
		if typeof((model :: any).SetAttribute) == "function" and typeof(modelName) == "string" then
			model:SetAttribute("SpeciesModel", modelName)
		end
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_roll_and_plots.luau`
Expected: PASS (all assertions in `test_roll_and_plots.luau` pass).

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/PlotService.luau tests/test_roll_and_plots.luau
git commit -m "feat(plot): preserve SpeciesModel attribute on spawned PetVisual models"
```

---

### Task 2: Add `AnimalVisuals.ResolveMoveKind` and JointPart/Weld Support in `PrepareRigForWorld`

**Files:**
- Modify: `src/ReplicatedStorage/Shared/AnimalVisuals.luau:95-145`
- Test: `tests/test_client_compile.luau:552-600`

**Interfaces:**
- Consumes: `AnimalAnimator.Kinds` (from `src/ReplicatedStorage/Shared/AnimalAnimator.luau`) and `PetsConfig` (in tests).
- Produces:
  - `AnimalVisuals.ResolveMoveKind(modelName: string?, explicitMoveAttr: string?): "Walk" | "Fly" | "Swim" | "Slither" | "Drift"`
  - `AnimalVisuals.PrepareRigForWorld(model: Model)` keeps non-root parts unanchored and `Massless = true` on `Weld`+`JointPart` rigs as well as `Motor6D` rigs.

- [ ] **Step 1: Write the failing tests in `tests/test_client_compile.luau`**

In `tests/test_client_compile.luau` inside section 10 (after loading `AnimalVisuals`, around line 592), add tests for `ResolveMoveKind` (including every `ModelName` in `PetsConfig`) and `PrepareRigForWorld` on a `Weld`+`JointPart` rig:

```lua
-- ResolveMoveKind covers standard, Mesh_*, prefixed biome variants, JointPart flyers/walkers, and all PetsConfig models
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Owl", nil), "Fly", "Owl resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Snail", nil), "Slither", "Snail resolves to Slither")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Shark", nil), "Swim", "Shark resolves to Swim")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Mesh_Kraken", nil), "Drift", "Mesh_Kraken resolves to Drift")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("DemonDragon", nil), "Fly", "DemonDragon suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("DemonWyvern", nil), "Fly", "DemonWyvern suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("ReactorPterodactyl", nil), "Fly", "ReactorPterodactyl suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("CometDragonfly", nil), "Fly", "CometDragonfly suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("AngelGaruda", nil), "Fly", "AngelGaruda suffix resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("BansheeBird", nil), "Fly", "BansheeBird resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("SoulQuetzal", nil), "Fly", "SoulQuetzal resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("VoidPlesiosaur", nil), "Swim", "VoidPlesiosaur suffix resolves to Swim")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("GalaxyMosasaurus", nil), "Swim", "GalaxyMosasaurus suffix resolves to Swim")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Mesh_ToxicHydra", nil), "Slither", "Mesh_ToxicHydra suffix resolves to Slither")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Forest Dragon", nil), "Fly", "Forest Dragon resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Eagle", nil), "Fly", "Eagle resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("GrimReaper", nil), "Fly", "GrimReaper resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Demon", nil), "Fly", "Demon resolves to Fly")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Yeti", nil), "Walk", "Yeti resolves to Walk")
Runner.assertEq(AnimalVisuals.ResolveMoveKind("Bunny", "Fly"), "Fly", "Explicit Move attribute overrides species kind")

-- PrepareRigForWorld leaves welded JointPart limbs unanchored & massless while anchoring Root
local jpRoot = { Name = "Root", Anchored = true, CanCollide = true, CanQuery = true, CanTouch = true, Massless = false, IsA = function(_, c) return c == "BasePart" end }
local jpWing = { Name = "JointPart", Anchored = true, CanCollide = true, CanQuery = true, CanTouch = true, Massless = false, IsA = function(_, c) return c == "BasePart" end }
local jpWeld = { Name = "Weld", Part0 = jpRoot, Part1 = jpWing, IsA = function(_, c) return c == "Weld" end }
local jpModel = {
	PrimaryPart = jpRoot,
	GetDescendants = function() return { jpRoot, jpWing, jpWeld } end,
	FindFirstChild = function(_, n) return if n == "Root" then jpRoot else nil end,
}
AnimalVisuals.PrepareRigForWorld(jpModel :: any)
Runner.assertEq(jpRoot.Anchored, true, "JointPart rig Root stays Anchored")
Runner.assertEq(jpWing.Anchored, false, "JointPart rig welded limb stays unanchored for Weld.C0 animation")
Runner.assertEq(jpWing.Massless, true, "JointPart rig welded limb is Massless")
Runner.assertEq(jpWing.CanCollide, false, "JointPart rig welded limb is non-collidable")
```

Note: Also update the mock `ReplicatedStorage` in section 10 of `tests/test_client_compile.luau` so `FindFirstChild("Shared")` returns a folder whose `FindFirstChild("AnimalAnimator")` returns a mock module exposing `AnimalAnimator.Kinds` (loaded from `src/ReplicatedStorage/Shared/AnimalAnimator.luau` or passing `Kinds`).

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL because `AnimalVisuals.ResolveMoveKind` is nil and `jpWing.Anchored` is `true`.

- [ ] **Step 3: Implement `ResolveMoveKind` and update `PrepareRigForWorld` in `src/ReplicatedStorage/Shared/AnimalVisuals.luau`**

1. In `AnimalVisuals.PrepareRigForWorld(model: Model)`, replace the `hasMotor6D` check with `hasArticulatedJoint`:

```lua
function AnimalVisuals.PrepareRigForWorld(model: Model)
	local hasArticulatedJoint = false
	local rootPart: BasePart? = if model.PrimaryPart and model.PrimaryPart:IsA("BasePart")
		then model.PrimaryPart
		else nil
	if not rootPart and typeof((model :: any).FindFirstChild) == "function" then
		local r = model:FindFirstChild("Root")
		if r and r:IsA("BasePart") then
			rootPart = r
			if not model.PrimaryPart then
				model.PrimaryPart = r
			end
		end
	end

	local descendants = model:GetDescendants()
	for _, desc in ipairs(descendants) do
		if desc:IsA("Motor6D") then
			hasArticulatedJoint = true
			break
		elseif desc:IsA("Weld") and desc.Part0 ~= nil and desc.Part1 ~= nil and desc.Part1.Name == "JointPart" then
			hasArticulatedJoint = true
			break
		end
	end

	for _, desc in ipairs(descendants) do
		if desc:IsA("BasePart") then
			local keepUnanchored = hasArticulatedJoint and rootPart ~= nil and desc ~= rootPart
			desc.Anchored = not keepUnanchored
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
			if keepUnanchored then
				desc.Massless = true
			end
		end
	end
end
```

2. Add `AnimalVisuals.ResolveMoveKind`:

```lua
local VALID_MOVE_KINDS: { [string]: boolean } = {
	Walk = true,
	Fly = true,
	Swim = true,
	Slither = true,
	Drift = true,
}

local cachedSortedKinds: { { suffix: string, kind: string } }? = nil

local function getSortedKindSuffixes(): { { suffix: string, kind: string } }
	if cachedSortedKinds ~= nil then
		return cachedSortedKinds
	end
	local list: { { suffix: string, kind: string } } = {}
	local boneAnim = getBoneAnimator()
	local kinds = if boneAnim and typeof(boneAnim.Kinds) == "table" then boneAnim.Kinds else nil
	if kinds then
		for k, v in pairs(kinds) do
			if typeof(k) == "string" and typeof(v) == "string" and VALID_MOVE_KINDS[v] then
				table.insert(list, { suffix = k, kind = v })
			end
		end
		table.sort(list, function(a, b)
			return #a.suffix > #b.suffix
		end)
	end
	cachedSortedKinds = list
	return list
end

function AnimalVisuals.ResolveMoveKind(modelName: string?, explicitMoveAttr: any?): string
	if typeof(explicitMoveAttr) == "string" and VALID_MOVE_KINDS[explicitMoveAttr] then
		return explicitMoveAttr
	end
	if typeof(modelName) ~= "string" or modelName == "" then
		return "Walk"
	end

	local stripped = string.gsub(modelName, "^Mesh_", "")
	local boneAnim = getBoneAnimator()
	local kinds = if boneAnim and typeof(boneAnim.Kinds) == "table" then boneAnim.Kinds else nil
	if kinds then
		local exact = kinds[modelName] or kinds[stripped]
		if typeof(exact) == "string" and VALID_MOVE_KINDS[exact] then
			return exact
		end
		for _, entry in ipairs(getSortedKindSuffixes()) do
			local sLen = #entry.suffix
			if #stripped >= sLen and string.sub(stripped, -sLen) == entry.suffix then
				return entry.kind
			end
		end
	end

	if
		stripped == "Demon"
		or string.find(stripped, "Dragon", 1, true) ~= nil
		or string.find(stripped, "Eagle", 1, true) ~= nil
		or string.find(stripped, "Bird", 1, true) ~= nil
		or string.find(stripped, "Quetzal", 1, true) ~= nil
		or string.find(stripped, "Reaper", 1, true) ~= nil
	then
		return "Fly"
	end

	return "Walk"
end
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_client_compile.luau`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/AnimalVisuals.luau tests/test_client_compile.luau
git commit -m "feat(anim): add ResolveMoveKind and JointPart weld rig prep in AnimalVisuals"
```

---

### Task 3: Unified Client Animation Registry (`AttachModel` + `SetMotion`) in `AnimalVisuals`

**Files:**
- Modify: `src/ReplicatedStorage/Shared/AnimalVisuals.luau:210-355`
- Test: `tests/test_client_compile.luau:552-630`

**Interfaces:**
- Consumes: `AnimalVisuals.ResolveMoveKind`, `AnimalAnimator` (`new`, `play`, `destroy`, `MaxDistance`), `SurfMath.IsLateralLimbJoint`, `VoxelAnimalKit` (`setMotion`, `startAnimating`, `Animator`).
- Produces:
  - `AnimalVisuals.AttachModel(model: Model): ()` (idempotent; supports Bone, JointPart/Weld, and Motor6D rigs; cleans up on `AncestryChanged`)
  - `AnimalVisuals.SetMotion(model: Model, mode: string, speed: number?): ()` (routes to Bone `AnimalAnimator`, JointPart weld rig, or `VoxelAnimalKit`)

- [ ] **Step 1: Write the failing tests in `tests/test_client_compile.luau`**

Add tests in section 10 of `tests/test_client_compile.luau` verifying:
1. Attaching a Bone model (`SpeciesModel = "Owl"`) calls `boneAnim.new(model, "Fly")`, starts `"Idle"`, calling `AttachModel` a second time does NOT create a duplicate animator, and `SetMotion(model, "walk", 6.0)` calls `handle:play("Move")` while `SetMotion(model, "idle", 0)` calls `handle:play("Idle")`.
2. Attaching a JointPart/Weld model (`SpeciesModel = "Forest Dragon"`) registers lateral welds and `SetMotion(model, "walk", 5.0)` updates its motion without calling `VoxelAnimalKit.setMotion`.
3. A Motor6D/unregistered model still forwards `SetMotion` to `VoxelAnimalKit.setMotion`.

```lua
-- AttachModel + SetMotion routing for Bone rig (idempotent, uses SpeciesModel)
local boneNewCalls: { { model: any, kind: string? } } = {}
local bonePlayCalls: { { state: string, fade: number? } } = {}
local boneDestroyed = false
local mockBoneAnim = {
	Kinds = { Owl = "Fly", Snail = "Slither", Shark = "Swim", Kraken = "Drift", Dragon = "Fly", Wyvern = "Fly", Pterodactyl = "Fly", Dragonfly = "Fly", Garuda = "Fly", Plesiosaur = "Swim", Mosasaurus = "Swim", Hydra = "Slither" },
	MaxDistance = 250,
	new = function(m: any, k: string?)
		table.insert(boneNewCalls, { model = m, kind = k })
		local h = { speed = 1 }
		function h:play(st: string, fade: number?)
			table.insert(bonePlayCalls, { state = st, fade = fade })
		end
		function h:destroy()
			boneDestroyed = true
		end
		return h
	end,
}
-- (Wired via mock ReplicatedStorage.Shared.AnimalAnimator)

local boneAncestryCb: (() -> ())? = nil
local fakeBone = { IsA = function(_, c) return c == "Bone" end }
local bonePetModel = {
	Name = "PetVisual",
	Parent = workspaceMock,
	IsA = function(_, c) return c == "Model" end,
	GetAttribute = function(_, k) return if k == "SpeciesModel" then "Owl" else nil end,
	FindFirstChildWhichIsA = function(_, c) return if c == "Bone" then fakeBone else nil end,
	AncestryChanged = { Connect = function(_, fn) boneAncestryCb = fn return { Disconnect = function() end } end },
}
AnimalVisuals.AttachModel(bonePetModel :: any)
AnimalVisuals.AttachModel(bonePetModel :: any) -- idempotent
Runner.assertEq(#boneNewCalls, 1, "AttachModel attaches Bone AnimalAnimator once (idempotent)")
Runner.assertEq(boneNewCalls[1].kind, "Fly", "AttachModel passes resolved SpeciesModel kind to AnimalAnimator")
Runner.assertEq(bonePlayCalls[1].state, "Idle", "AttachModel starts Bone rig in Idle")

AnimalVisuals.SetMotion(bonePetModel :: any, "walk", 6.0)
Runner.assertEq(bonePlayCalls[#bonePlayCalls].state, "Move", "SetMotion(walk) plays Move on Bone AnimalAnimator")
AnimalVisuals.SetMotion(bonePetModel :: any, "idle", 0)
Runner.assertEq(bonePlayCalls[#bonePlayCalls].state, "Idle", "SetMotion(idle) plays Idle on Bone AnimalAnimator")

bonePetModel.Parent = nil
if boneAncestryCb then boneAncestryCb() end
Runner.assertEq(boneDestroyed, true, "Bone AnimalAnimator destroys on AncestryChanged when unparented")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL because `AnimalVisuals.AttachModel` is nil.

- [ ] **Step 3: Implement `AttachModel`, JointPart weld animator loop, and updated `SetMotion` / `StartAnimating` in `src/ReplicatedStorage/Shared/AnimalVisuals.luau`**

Add `getSurfMath()`, `boneAnimators`, `weldAnimators`, `ensureWeldSteppedLoop()`, `AnimalVisuals.AttachModel(model)`, update `AnimalVisuals.SetMotion`, and have `AnimalVisuals.StartAnimating()` delegate to `AnimalVisuals.AttachModel`:

```lua
type JointWeldRecord = {
	weld: Weld,
	baseC0: CFrame,
	axis: Vector3,
	amp: number,
	freq: number,
	phaseOffset: number,
	isWing: boolean,
}

type WeldRigEntry = {
	model: Model,
	rootPart: BasePart,
	welds: { JointWeldRecord },
	isFlyer: boolean,
	mode: string,
	speed: number,
	phase: number,
	ancConn: RBXScriptConnection?,
}

local cachedSurfMath: any = false
local boneAnimators: { [Model]: any } = {}
local weldAnimators: { [Model]: WeldRigEntry } = {}
local trackedModels: { [Model]: boolean } = {}
local weldStepConn: RBXScriptConnection? = nil

local function getSurfMath(): any
	if cachedSurfMath ~= false then
		return cachedSurfMath
	end
	if typeof((ReplicatedStorage :: any).FindFirstChild) ~= "function" then
		cachedSurfMath = nil
		return nil
	end
	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	local mod = if sharedFolder and typeof((sharedFolder :: any).FindFirstChild) == "function"
		then sharedFolder:FindFirstChild("SurfMath")
		else nil
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok and typeof(res) == "table" then
			cachedSurfMath = res
			return res
		end
	end
	cachedSurfMath = nil
	return nil
end

local function isLateralLimb(relPos: Vector3, bboxSize: Vector3): boolean
	local surfMath = getSurfMath()
	if surfMath and typeof(surfMath.IsLateralLimbJoint) == "function" then
		return surfMath.IsLateralLimbJoint(relPos, bboxSize)
	end
	local minLateralX = math.max(0.15, bboxSize.X * 0.12)
	if math.abs(relPos.X) <= minLateralX then
		return false
	end
	if relPos.Y > bboxSize.Y * 0.34 then
		return false
	end
	return true
end

local function cleanupWeldRig(model: Model)
	local entry = weldAnimators[model]
	if not entry then
		return
	end
	weldAnimators[model] = nil
	trackedModels[model] = nil
	if entry.ancConn then
		entry.ancConn:Disconnect()
		entry.ancConn = nil
	end
	for _, jw in ipairs(entry.welds) do
		if jw.weld.Parent then
			jw.weld.C0 = jw.baseC0
		end
	end
end

local function ensureWeldSteppedLoop()
	if weldStepConn ~= nil then
		return
	end
	local okRS, RunService = pcall(function()
		return game:GetService("RunService")
	end)
	if not okRS or not RunService or typeof((RunService :: any).RenderStepped) ~= "RBXScriptSignal" then
		return
	end
	local Workspace = game:GetService("Workspace")
	weldStepConn = RunService.RenderStepped:Connect(function(rawDt: number)
		local dt = math.min(rawDt, 0.1)
		local cam = Workspace.CurrentCamera
		local camPos = if cam then cam.CFrame.Position else nil
		local boneAnim = getBoneAnimator()
		local maxDist = if boneAnim and typeof(boneAnim.MaxDistance) == "number" then boneAnim.MaxDistance else 250

		for model, entry in pairs(weldAnimators) do
			if not model.Parent or not entry.rootPart.Parent then
				cleanupWeldRig(model)
				continue
			end
			if camPos and (entry.rootPart.Position - camPos).Magnitude > maxDist then
				continue
			end
			local isMoving = entry.mode == "walk" or entry.mode == "move"
			local ampScale: number
			local freqScale: number
			if entry.isFlyer then
				ampScale = if isMoving then 1.0 else 0.65
				freqScale = if isMoving then 1.15 else 0.8
			else
				ampScale = if isMoving then 1.0 else 0.14
				freqScale = if isMoving then math.clamp(entry.speed / 5.0, 0.8, 1.5) else 0.45
			end
			entry.phase += dt * freqScale
			for _, jw in ipairs(entry.welds) do
				if jw.weld.Parent then
					local angle = math.sin(entry.phase * jw.freq + jw.phaseOffset) * jw.amp * ampScale
					jw.weld.C0 = jw.baseC0 * CFrame.fromAxisAngle(jw.axis, angle)
				end
			end
		end
	end)
end

local function collectJointWelds(model: Model, rootPart: BasePart, isFlyer: boolean): { JointWeldRecord }
	local list: { JointWeldRecord } = {}
	if typeof((model :: any).GetDescendants) ~= "function" then
		return list
	end
	local rootCF = rootPart.CFrame
	local _, bboxSize = model:GetBoundingBox()
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Weld") and d.Part0 ~= nil and d.Part1 ~= nil and d.Part1.Name == "JointPart" then
			local rel = rootCF:PointToObjectSpace(d.Part1.Position)
			if isLateralLimb(rel, bboxSize) then
				local isLeft = rel.X < 0
				local isWing = isFlyer and rel.Y > 0.05
				table.insert(list, {
					weld = d,
					baseC0 = d.C0,
					axis = if isWing then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0),
					amp = if isWing then math.rad(34) elseif isFlyer then math.rad(16) else math.rad(24),
					freq = if isWing then 8.5 elseif isFlyer then 4.5 else 5.5,
					phaseOffset = if isLeft then 0 else math.pi,
					isWing = isWing,
				})
			end
		end
	end
	return list
end
```

And `AnimalVisuals.AttachModel(model: Model)`:
- Checks `if boneAnimators[model] or weldAnimators[model] then return end`.
- Resolves `speciesName = (typeof((model :: any).GetAttribute) == "function" and model:GetAttribute("SpeciesModel")) or model.Name` and `moveKind = AnimalVisuals.ResolveMoveKind(speciesName, explicitMoveAttr)`.
- If `model:FindFirstChildWhichIsA("Bone", true) ~= nil`: creates `boneAnim.new(model, moveKind)`, calls `handle:play("Idle", 0)`, stores in `boneAnimators[model]`, hooks `AncestryChanged` for cleanup.
- Else if `model:FindFirstChildWhichIsA("Motor6D", true) ~= nil`: runs the existing `VoxelAnimalKit.Animator.attach` waiter (guarded by `trackedModels[model]`).
- Else checks for `Weld` with `Part1.Name == "JointPart"`, collects welds via `collectJointWelds`, stores in `weldAnimators[model]`, hooks `AncestryChanged` for cleanup, and calls `ensureWeldSteppedLoop()`.

And `AnimalVisuals.SetMotion(model: Model, mode: string, speed: number?)`:

```lua
function AnimalVisuals.SetMotion(model: Model, mode: string, speed: number?)
	local boneHandle = boneAnimators[model]
	if boneHandle then
		local isMoving = mode == "walk" or mode == "move"
		if typeof(boneHandle.play) == "function" then
			pcall(boneHandle.play, boneHandle, if isMoving then "Move" else "Idle")
		end
		if isMoving and typeof(speed) == "number" and speed > 0 then
			boneHandle.speed = math.clamp(speed / 5.0, 0.75, 1.6)
		else
			boneHandle.speed = 1.0
		end
		return
	end

	local weldEntry = weldAnimators[model]
	if weldEntry then
		weldEntry.mode = mode
		if typeof(speed) == "number" then
			weldEntry.speed = speed
		end
		return
	end

	local kit = AnimalVisuals.GetKit()
	if kit and typeof(kit.setMotion) == "function" then
		pcall(kit.setMotion, model, mode, speed)
		return
	end
	if typeof((model :: any).SetAttribute) == "function" then
		model:SetAttribute("Motion", mode)
		if speed ~= nil then
			model:SetAttribute("MotionSpeed", speed)
		end
	end
end
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_client_compile.luau`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/AnimalVisuals.luau tests/test_client_compile.luau
git commit -m "feat(anim): unify Bone, JointPart/Weld, and Motor6D animation in AnimalVisuals"
```

---

### Task 4: Wire `AttachModel`, Facing Orientation, and Flyer Hover Bob into `PlotWanderController`

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/PlotWanderController.luau`
- Test: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `AnimalVisuals.AttachModel`, `AnimalVisuals.ResolveMoveKind`, `AnimalVisuals.SetMotion`, `SurfMath.ModelFacesPlusZ`.
- Produces:
  - `PlotWanderController.ComputeHoverOffset(isWeldFlyer: boolean, elapsed: number, phaseOffset: number): number`
  - Every `PetVisual` on a plot attaches via `AnimalVisuals.AttachModel`, faces forward along its travel direction, and flying JointPart models gently hover/bob above the plot floor.

- [ ] **Step 1: Write the failing tests in `tests/test_client_compile.luau`**

Add tests in section 10 of `tests/test_client_compile.luau` for `PlotWanderController.ComputeHoverOffset`:

```lua
Runner.assertNear(PlotWanderController.ComputeHoverOffset(false, 1.0, 0), 0, 1e-4, "Non-flyer hover offset is 0")
local hoverY = PlotWanderController.ComputeHoverOffset(true, 0.0, 0)
Runner.assertTrue(hoverY >= 1.2 and hoverY <= 2.0, "Weld flyer hovers smoothly above groundY")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL because `PlotWanderController.ComputeHoverOffset` is nil.

- [ ] **Step 3: Implement `ComputeHoverOffset`, `AttachModel`, `facesPlusZ`, and hover bob in `src/StarterPlayer/StarterPlayerScripts/Client/PlotWanderController.luau`**

1. Require `SurfMath` from `Shared` (with safe `FindFirstChild` fallback).
2. Add pure helper:
```lua
local WELD_FLYER_HOVER_HEIGHT = 1.6
local WELD_FLYER_BOB_AMP = 0.35
local WELD_FLYER_BOB_FREQ = 2.8

function PlotWanderController.ComputeHoverOffset(isWeldFlyer: boolean, elapsed: number, phaseOffset: number): number
	if not isWeldFlyer then
		return 0
	end
	return WELD_FLYER_HOVER_HEIGHT + math.sin(elapsed * WELD_FLYER_BOB_FREQ + phaseOffset) * WELD_FLYER_BOB_AMP
end
```
3. Extend `WanderAgent` with `facesPlusZ: boolean?`, `isWeldFlyer: boolean?`, `bobPhase: number?`.
4. In `applyAgentPivot(agent, elapsed)`:
   - Compute `hoverY = PlotWanderController.ComputeHoverOffset(agent.isWeldFlyer == true, elapsed, agent.bobPhase or 0)`.
   - Apply `facingRot = if agent.facesPlusZ then CFrame.Angles(0, math.pi, 0) else CFrame.new()`.
   - Pivot to `CFrame.new(worldXZ.X, agent.groundY + hoverY, worldXZ.Z) * floorRot * CFrame.Angles(0, agent.localYaw, 0) * facingRot`.
5. In `tryInitialize()`:
   - Detect `hasBones = model:FindFirstChildWhichIsA("Bone", true) ~= nil` and `hasMotor6D = model:FindFirstChildWhichIsA("Motor6D", true) ~= nil`.
   - Compute `speciesName = model:GetAttribute("SpeciesModel") or model.Name` and `moveKind = AnimalVisuals.ResolveMoveKind(speciesName, model:GetAttribute("Move"))`.
   - Compute `isWeldFlyer = not hasBones and not hasMotor6D and moveKind == "Fly"`.
   - Compute `facesPlusZ` via `SurfMath.ModelFacesPlusZ(hasBones, rootLook, meshLook)` (only for Bone or JointPart rigs; Motor6D VoxelAnimalKit rigs already face `-Z`).
   - Call `AnimalVisuals.AttachModel(model)` right before `AnimalVisuals.SetMotion(model, "idle", 0)`.
   - If `isWeldFlyer`, apply initial pivot on initialize and re-apply pivot each `Heartbeat` frame so idle flyers bob smoothly.

- [ ] **Step 4: Run all tests to verify everything passes**

Run: `for t in tests/test_*.luau; do echo "=== $t ===" && lune run "$t" || exit 1; done`
Expected: Every test file passes with exit code 0.

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/PlotWanderController.luau tests/test_client_compile.luau
git commit -m "feat(plot): attach unified animations, fix facing, and hover-bob flyers on plots"
```
