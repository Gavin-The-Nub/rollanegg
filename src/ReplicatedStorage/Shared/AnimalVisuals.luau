--!strict
-- Shared helper for preparing rigged Voxel Pets models, applying mutations
-- (using VoxelAnimalKit's native textures + Highlights / fallback decals),
-- and triggering VoxelAnimalKit animations safely in Studio and Lune tests.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimalVisuals = {}

local cachedKit: any = false
local cachedScaleConfig: any = false
local cachedPetsConfig: any = false
local cachedBoneAnimator: any = false

local function getBoneAnimator(): any
	if cachedBoneAnimator ~= false then
		return cachedBoneAnimator
	end
	if typeof((ReplicatedStorage :: any).FindFirstChild) ~= "function" then
		cachedBoneAnimator = nil
		return nil
	end
	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	local mod = if sharedFolder and typeof((sharedFolder :: any).FindFirstChild) == "function"
		then sharedFolder:FindFirstChild("AnimalAnimator")
		else nil
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok and typeof(res) == "table" then
			cachedBoneAnimator = res
			return res
		end
	end
	cachedBoneAnimator = nil
	return nil
end

local function getScaleConfig(): any
	if cachedScaleConfig ~= false then
		return cachedScaleConfig
	end
	if typeof((ReplicatedStorage :: any).FindFirstChild) ~= "function" then
		cachedScaleConfig = nil
		return nil
	end
	local cfgFolder = ReplicatedStorage:FindFirstChild("Config")
	local mod = if cfgFolder and typeof((cfgFolder :: any).FindFirstChild) == "function"
		then cfgFolder:FindFirstChild("AnimalScaleConfig")
		else nil
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok and typeof(res) == "table" then
			cachedScaleConfig = res
			return res
		end
	end
	cachedScaleConfig = nil
	return nil
end

local function getPetsConfig(): any
	if cachedPetsConfig ~= false then
		return cachedPetsConfig
	end
	if typeof((ReplicatedStorage :: any).FindFirstChild) ~= "function" then
		cachedPetsConfig = nil
		return nil
	end
	local cfgFolder = ReplicatedStorage:FindFirstChild("Config")
	local mod = if cfgFolder and typeof((cfgFolder :: any).FindFirstChild) == "function"
		then cfgFolder:FindFirstChild("PetsConfig")
		else nil
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok and typeof(res) == "table" then
			cachedPetsConfig = res
			return res
		end
	end
	cachedPetsConfig = nil
	return nil
end

local VOXEL_MUTATION_MAP: { [string]: string } = {
	Gold = "Golden",
	Diamond = "Crystal",
	Rainbow = "Rainbow",
}

function AnimalVisuals.GetKit(): any
	if cachedKit ~= false then
		return cachedKit
	end
	if typeof((ReplicatedStorage :: any).FindFirstChild) ~= "function" then
		cachedKit = nil
		return nil
	end
	local kitInst = ReplicatedStorage:FindFirstChild("VoxelAnimalKit")
	if kitInst and kitInst:IsA("ModuleScript") then
		local ok, mod = pcall(require, kitInst)
		if ok and typeof(mod) == "table" then
			cachedKit = mod
			return mod
		end
	end
	cachedKit = nil
	return nil
end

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

function AnimalVisuals.PrepareRigForViewport(model: Model)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
		elseif desc:IsA("AnimationController") or desc:IsA("Trail") or desc:IsA("ParticleEmitter") then
			desc:Destroy()
		end
	end
end

local function canApplyVoxelMutation(model: Model, voxelMut: string): boolean
	if typeof((model :: any).GetAttribute) ~= "function" then
		return false
	end
	if voxelMut == "Golden" then
		return typeof(model:GetAttribute("Tex_Golden")) == "string"
	elseif voxelMut == "Crystal" then
		return typeof(model:GetAttribute("Tex_Crystal")) == "string"
	elseif voxelMut == "Rainbow" then
		local variants = if typeof((model :: any).FindFirstChild) == "function"
			then model:FindFirstChild("Variants")
			else nil
		return variants ~= nil and variants:FindFirstChild("Rainbow") ~= nil
	end
	return false
end

local function clearBiomeTint(model: Model)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("MeshPart") then
			local tint = desc:FindFirstChild("BiomeTint")
			if tint and tint:IsA("SurfaceAppearance") then
				tint:Destroy()
			end
		end
	end
end

function AnimalVisuals.ApplyMutation(
	model: Model,
	mutationName: string?,
	mutCfg: any?,
	opts: { addHighlight: boolean?, lerpColorForFallback: boolean? }?
)
	if not mutationName or mutationName == "None" then
		return
	end

	local addHighlight = opts == nil or opts.addHighlight ~= false
	if addHighlight and mutCfg then
		local hl = Instance.new("Highlight")
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.FillColor = mutCfg.Color
		hl.FillTransparency = 0.72
		hl.OutlineColor = mutCfg.Color
		hl.OutlineTransparency = 0.1
		hl.Parent = model
	end

	local kit = AnimalVisuals.GetKit()
	local voxelMut = VOXEL_MUTATION_MAP[mutationName]
	if kit and voxelMut and typeof(kit.setMutation) == "function" and canApplyVoxelMutation(model, voxelMut) then
		clearBiomeTint(model)
		pcall(kit.setMutation, model, voxelMut)
		return
	end

	if opts and opts.lerpColorForFallback and mutCfg then
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") and desc.Transparency < 0.99 then
				desc.Color = desc.Color:Lerp(mutCfg.Color, 0.45)
			end
		end
	end

	local mutTextures = if typeof((ReplicatedStorage :: any).FindFirstChild) == "function"
		then ReplicatedStorage:FindFirstChild("MutationTextures")
		else nil
	local texName = if mutationName == "Void" then "Ruby" else mutationName
	local texTemplate = if mutTextures and texName then mutTextures:FindFirstChild(texName) else nil
	if texTemplate and texTemplate:IsA("Texture") then
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") and desc.Transparency < 0.99 then
				for _, face in ipairs(Enum.NormalId:GetEnumItems()) do
					local t = texTemplate:Clone()
					t.Face = face
					t.Transparency = 0.55
					t.Parent = desc
				end
			end
		end
	end
end

function AnimalVisuals.PlayClip(model: Model, clipName: string, opts: { looped: boolean?, speed: number? }?)
	local kit = AnimalVisuals.GetKit()
	if not kit or typeof(kit.play) ~= "function" then
		return
	end
	local clips = if typeof((model :: any).FindFirstChild) == "function" then model:FindFirstChild("Clips") else nil
	if clips and clips:FindFirstChild(clipName) then
		pcall(kit.play, model, clipName, opts)
	end
end

function AnimalVisuals.SetMotion(model: Model, mode: string, speed: number?)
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

function AnimalVisuals.StartAnimating()
	local kit = AnimalVisuals.GetKit()
	if not kit or typeof(kit.startAnimating) ~= "function" then
		return
	end
	pcall(kit.startAnimating)

	if typeof(kit.Animator) ~= "table" or typeof(kit.Animator.attach) ~= "function" or typeof(kit.Animator.get) ~= "function" then
		return
	end
	local CollectionService = game:GetService("CollectionService")
	local Workspace = game:GetService("Workspace")
	local tag = kit.Tag or "VoxelAnimal"
	local tracked: { [Model]: boolean } = {}

	local function ensureAttached(inst: Instance)
		if not inst:IsA("Model") or tracked[inst] then
			return
		end
		tracked[inst] = true

		if inst:FindFirstChildWhichIsA("Bone", true) ~= nil then
			local boneAnim = getBoneAnimator()
			if boneAnim and typeof(boneAnim.new) == "function" then
				local ok, handle = pcall(boneAnim.new, inst)
				if ok and handle and typeof(handle.play) == "function" then
					pcall(handle.play, handle, "Idle", 0)
					inst.AncestryChanged:Connect(function()
						if not inst.Parent then
							tracked[inst] = nil
							if typeof(handle.destroy) == "function" then
								pcall(handle.destroy, handle)
							end
						end
					end)
				end
			end
			return
		end

		local descConn: RBXScriptConnection? = nil
		local ancConn: RBXScriptConnection? = nil

		local function disconnectWaiters()
			if descConn then
				descConn:Disconnect()
				descConn = nil
			end
		end

		local function tryAttach()
			if not inst.Parent then
				disconnectWaiters()
				if ancConn then
					ancConn:Disconnect()
					ancConn = nil
				end
				tracked[inst] = nil
				return
			end
			if not inst.PrimaryPart then
				local r = inst:FindFirstChild("Root")
				if r and r:IsA("BasePart") then
					inst.PrimaryPart = r
				end
			end
			if inst:IsDescendantOf(Workspace) and inst.PrimaryPart and kit.Animator.get(inst) == nil then
				pcall(kit.Animator.attach, inst)
				if kit.Animator.get(inst) ~= nil then
					disconnectWaiters()
				end
			end
		end

		tryAttach()
		if kit.Animator.get(inst) == nil then
			descConn = inst.DescendantAdded:Connect(function(d)
				if d:IsA("Motor6D") or d:IsA("BasePart") then
					task.defer(tryAttach)
				end
			end)
			ancConn = inst.AncestryChanged:Connect(function()
				if inst.Parent == nil then
					tryAttach()
				elseif inst:IsDescendantOf(Workspace) then
					task.defer(tryAttach)
				end
			end)
			task.delay(0.5, tryAttach)
			task.delay(2.0, function()
				tryAttach()
				disconnectWaiters()
			end)
		end
	end

	CollectionService:GetInstanceAddedSignal(tag):Connect(ensureAttached)
	for _, inst in ipairs(CollectionService:GetTagged(tag)) do
		ensureAttached(inst)
	end
end

function AnimalVisuals.GetSizeSteps(pet: any): number
	if typeof(pet) ~= "table" then
		return 0
	end
	local steps = tonumber(pet.sizeSteps)
	if steps and steps == steps and steps > 0 then
		return math.max(0, steps)
	end
	local sizeScale = tonumber(pet.size)
	if sizeScale and sizeScale == sizeScale and sizeScale > 1 then
		return math.max(0, math.log(sizeScale) / math.log(1.5))
	end
	return 0
end

function AnimalVisuals.GetRawSizeMultiplier(pet: any): number
	if typeof(pet) ~= "table" then
		return 1
	end
	local sizeScale = tonumber(pet.size)
	if sizeScale and sizeScale == sizeScale and sizeScale > 1 then
		return sizeScale
	end
	local steps = tonumber(pet.sizeSteps)
	if steps and steps == steps and steps > 0 then
		return 1.5 ^ steps
	end
	return 1
end

function AnimalVisuals.SoftCapLongest(longest: number, cap: number, curve: number): number
	if longest <= cap then
		return longest
	end
	return cap * (1 + curve * math.log(longest / cap))
end

function AnimalVisuals.GetSpeciesScale(pet: any): number
	if typeof(pet) ~= "table" then
		return 1
	end
	local scaleCfg = getScaleConfig()
	if not scaleCfg or typeof(scaleCfg.Get) ~= "function" then
		return 1
	end
	local modelName = pet.modelName
	if typeof(modelName) ~= "string" or modelName == "" then
		local petsCfg = getPetsConfig()
		if petsCfg and typeof(petsCfg.Get) == "function" and typeof(pet.petId) == "string" then
			local petCfg = petsCfg.Get(pet.petId)
			if petCfg and typeof(petCfg.ModelName) == "string" then
				modelName = petCfg.ModelName
			end
		end
	end
	return scaleCfg.Get(modelName)
end

function AnimalVisuals.GetTargetLongestSide(baseSize: number, pet: any, context: ("plot" | "held" | "hatch")?): number
	local speciesScale = AnimalVisuals.GetSpeciesScale(pet)
	local rawMult = AnimalVisuals.GetRawSizeMultiplier(pet)
	if speciesScale == 1 and rawMult == 1 then
		return baseSize
	end
	local grown = baseSize * speciesScale * rawMult
	if context == "held" then
		return AnimalVisuals.SoftCapLongest(grown, 7.0, 0.35)
	elseif context == "hatch" then
		return AnimalVisuals.SoftCapLongest(grown, 28.0, 0.3)
	end
	-- Matches Throw Food For Animals: GrownSizeSoftCap = 95, GrownSizeCurve = 0.3
	return AnimalVisuals.SoftCapLongest(grown, 95, 0.3)
end

function AnimalVisuals.ApplyRarityVFX(model: Model, rarCfg: any)
	if not rarCfg or rarCfg.Glow ~= true then
		return
	end
	local root: BasePart? = if model.PrimaryPart and model.PrimaryPart:IsA("BasePart")
		then model.PrimaryPart
		else model:FindFirstChildWhichIsA("BasePart", true)
	if not root then
		return
	end
	if root:FindFirstChild("RarityAuraEmitter") then
		return
	end

	local rarIndex = tonumber(rarCfg.Index) or 5
	local tier = math.max(1, rarIndex - 4)
	local col: Color3 = rarCfg.Color or Color3.fromRGB(255, 200, 80)

	local light = Instance.new("PointLight")
	light.Name = "RarityAuraLight"
	light.Color = col
	light.Brightness = 0.8 + tier * 0.16
	light.Range = 8 + tier * 1.1
	light.Parent = root

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "RarityAuraEmitter"
	emitter.Color = if rarCfg.Gradient then rarCfg.Gradient else ColorSequence.new(col)
	emitter.LightEmission = 0.75
	emitter.LightInfluence = 0
	emitter.Rate = 8 + tier * 2.5
	emitter.Lifetime = NumberRange.new(0.8, 1.4)
	emitter.Speed = NumberRange.new(1.5, 3.5)
	emitter.SpreadAngle = Vector2.new(35, 35)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.5, 0.45),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.7, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = root
end

function AnimalVisuals.GetVisualSizeMultiplier(pet: any, context: ("plot" | "held" | "hatch")?): number
	local baseSize = if context == "held" then 2.2 elseif context == "hatch" then 5.2 else 4.0
	return AnimalVisuals.GetTargetLongestSide(baseSize, pet, context) / baseSize
end

return AnimalVisuals
