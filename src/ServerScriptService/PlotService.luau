--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local PetsConfig = require(Config:WaitForChild("PetsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local MutationsConfig = require(Config:WaitForChild("MutationsConfig"))
local Boosts = require(Shared:WaitForChild("Boosts"))

local PlotService = {}
local playerData: any = nil
local plotOwners: { [number]: Player? } = {} -- [plotIndex] = Player
local playerPlots: { [number]: number } = {} -- [userId] = plotIndex

local function applyMutationVisuals(model: Model, mutation: string, mutCfg: any)
	if mutation == "None" then
		return
	end
	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = mutCfg.Color
	hl.FillTransparency = 0.72
	hl.OutlineColor = mutCfg.Color
	hl.OutlineTransparency = 0.1
	hl.Parent = model

	local mutTextures = if ReplicatedStorage.FindFirstChild then ReplicatedStorage:FindFirstChild("MutationTextures") else nil
	local texName = if mutation == "Void" then "Ruby" else mutation
	local texTemplate = if mutTextures then mutTextures:FindFirstChild(texName) else nil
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

local function buildPetVisual(pad: BasePart, pet: any): Model
	local petCfg = PetsConfig.Get(pet.petId)
	local rarCfg = RarityConfig.Get(pet.rarity)
	local mutCfg = MutationsConfig.Get(pet.mutation)
	local modelName = pet.modelName or (if petCfg then petCfg.ModelName else nil)
	local animalsFolder = if ReplicatedStorage.FindFirstChild then ReplicatedStorage:FindFirstChild("Animals") else nil
	local template = if animalsFolder and typeof(modelName) == "string" then animalsFolder:FindFirstChild(modelName) else nil

	local model: Model

	if template and template:IsA("Model") then
		model = template:Clone()
		model.Name = "PetVisual"
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = false
				desc.CanTouch = false
			elseif desc:IsA("AnimationController") then
				desc:Destroy()
			end
		end
		local _, rawSize = model:GetBoundingBox()
		local maxDim = math.max(rawSize.X, rawSize.Y, rawSize.Z)
		local sizeScale = math.max(1, pet.size or 1)
		local visualSize = 4.0 * (1 + math.min(math.log(sizeScale) / math.log(1.5), 6) * 0.28)
		if maxDim > 0.05 then
			model:ScaleTo(model:GetScale() * (visualSize / maxDim))
		end
		local boxCf, boxSize = model:GetBoundingBox()
		local curPivot = model:GetPivot()
		local bottomY = boxCf.Position.Y - boxSize.Y * 0.5
		local targetBottomY = pad.Position.Y + (pad.Size.Y * 0.5)
		local delta = Vector3.new(pad.Position.X - boxCf.Position.X, targetBottomY - bottomY, pad.Position.Z - boxCf.Position.Z)
		model:PivotTo(CFrame.new(curPivot.Position + delta) * (curPivot - curPivot.Position))
		applyMutationVisuals(model, pet.mutation or "None", mutCfg)
	else
		model = Instance.new("Model")
		model.Name = "PetVisual"

		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(3.2, 3.2, 3.2)
		body.Shape = Enum.PartType.Ball
		body.Anchored = true
		body.CanCollide = false
		body.Material = if pet.mutation ~= "None" then Enum.Material.Neon else Enum.Material.SmoothPlastic
		body.Color = if pet.mutation ~= "None" then mutCfg.Color elseif petCfg then petCfg.Color else rarCfg.Color
		body.CFrame = pad.CFrame + Vector3.new(0, 2.2, 0)
		body.Parent = model
	end

	model.Parent = pad
	return model
end

function PlotService.Init(dataService: any)
	playerData = dataService
end

local function isValidPadIndex(padIndex: any): boolean
	return typeof(padIndex) == "number"
		and padIndex == padIndex
		and math.abs(padIndex) ~= math.huge
		and math.floor(padIndex) == padIndex
		and padIndex >= 1
end

local function getLoadedProfile(player: Player): (any, string?)
	if not player then
		return nil, "Invalid player"
	end
	if not playerData then
		return nil, "Service not initialized"
	end
	local data = playerData.GetData(player)
	if not data then
		return nil, "Profile not loaded"
	end
	return data, nil
end

local function getPlayerPlotModel(player: Player): (Instance?, any)
	local plotIdx = playerPlots[player.UserId]
	if not plotIdx then
		return nil, nil
	end
	local plotsFolder = Workspace:FindFirstChild("Plots")
	if not plotsFolder then
		return nil, nil
	end
	local plotModel = plotsFolder:FindFirstChild("Plot_" .. tostring(plotIdx))
	if not plotModel then
		return nil, nil
	end
	local data = playerData.GetData(player)
	if not data then
		return nil, nil
	end
	return plotModel, data
end

local function flushPendingPlotCash(data: any)
	local pending = data.PendingPlotCash or 0
	if pending >= 1 then
		local whole = math.floor(pending)
		data.Money = (data.Money or 0) + whole
		data.PendingPlotCash = pending - whole
	end
end

local function refreshPlotVisuals(player: Player)
	local plotModel, data = getPlayerPlotModel(player)
	if not plotModel or not data then
		return
	end

	local maxSlots = FenceConfig.SlotsFor(data.FenceLevel or 0)
	local padsFolder = plotModel:FindFirstChild("Pads")
	if not padsFolder then
		return
	end

	for _, pad in ipairs(padsFolder:GetChildren()) do
		if pad:IsA("BasePart") then
			local idx = tonumber(string.match(pad.Name, "Pad_(%d+)")) or 0
			local unlocked = idx >= 1 and idx <= maxSlots
			pad.Transparency = 1
			local existing = pad:FindFirstChild("PetVisual")
			if existing then
				existing:Destroy()
			end
			local uid = data.PlacedPets[tostring(idx)]
			local pet = if uid then data.PetInventory[uid] else nil
			if unlocked and pet then
				buildPetVisual(pad, pet)
			end
		end
	end
end

function PlotService.AssignPlot(player: Player): number?
	if not player then
		return nil
	end
	if playerPlots[player.UserId] then
		return playerPlots[player.UserId]
	end
	for i = 1, GameConfig.PlotCount do
		if plotOwners[i] == nil then
			plotOwners[i] = player
			playerPlots[player.UserId] = i
			local data = if playerData then playerData.GetData(player) else nil
			if data then
				flushPendingPlotCash(data)
			end
			refreshPlotVisuals(player)
			return i
		end
	end
	return nil
end

function PlotService.ReleasePlot(player: Player)
	if not player then
		return
	end
	local idx = playerPlots[player.UserId]
	if idx then
		plotOwners[idx] = nil
		playerPlots[player.UserId] = nil
		local plotsFolder = Workspace:FindFirstChild("Plots")
		local plotModel = if plotsFolder then plotsFolder:FindFirstChild("Plot_" .. tostring(idx)) else nil
		if plotModel then
			local padsFolder = plotModel:FindFirstChild("Pads")
			if padsFolder then
				for _, pad in ipairs(padsFolder:GetChildren()) do
					if pad:IsA("BasePart") then
						pad.Transparency = 1
					end
					local vis = pad:FindFirstChild("PetVisual")
					if vis then vis:Destroy() end
				end
			end
		end
	end
end

function PlotService.GetPlotIndex(player: Player): number?
	if not player then
		return nil
	end
	return playerPlots[player.UserId]
end

function PlotService.PlacePet(player: Player, petUid: any, padIndex: any)
	if typeof(petUid) ~= "string" or not isValidPadIndex(padIndex) then
		return { ok = false, error = "Invalid placement arguments" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local maxSlots = FenceConfig.SlotsFor(data.FenceLevel or 0)
	if padIndex > maxSlots then
		return { ok = false, error = "Pad is locked" }
	end
	if not data.PetInventory[petUid] then
		return { ok = false, error = "Pet not found" }
	end
	-- Remove pet from any previous pad
	for k, existingUid in pairs(data.PlacedPets) do
		if existingUid == petUid then
			data.PlacedPets[k] = nil
		end
	end
	data.PlacedPets[tostring(padIndex)] = petUid
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true }
end

function PlotService.PickUpPet(player: Player, padIndex: any)
	if not isValidPadIndex(padIndex) then
		return { ok = false, error = "Invalid pad index" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	data.PlacedPets[tostring(padIndex)] = nil
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true }
end

function PlotService.SellPet(player: Player, petUid: any)
	if typeof(petUid) ~= "string" then
		return { ok = false, error = "Invalid petUid" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local pet = data.PetInventory[petUid]
	if not pet then
		return { ok = false, error = "Pet not found" }
	end
	for k, uid in pairs(data.PlacedPets) do
		if uid == petUid then
			data.PlacedPets[k] = nil
		end
	end
	local sellMult = if GameConfig.Economy and GameConfig.Economy.SellMultiplier then GameConfig.Economy.SellMultiplier else 20
	local sellValue = math.max(5, math.floor((pet.finalIncome or 0) * sellMult))
	data.PetInventory[petUid] = nil
	data.Money += sellValue
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true, earned = sellValue }
end

function PlotService.EquipBest(player: Player)
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local list = {}
	for uid, pet in pairs(data.PetInventory) do
		table.insert(list, { uid = uid, income = pet.finalIncome or 0 })
	end
	table.sort(list, function(a, b)
		return a.income > b.income
	end)
	data.PlacedPets = {}
	local maxSlots = FenceConfig.SlotsFor(data.FenceLevel or 0)
	for i = 1, math.min(maxSlots, #list) do
		data.PlacedPets[tostring(i)] = list[i].uid
	end
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true }
end

function PlotService.TickIncome(dt: number)
	if typeof(dt) ~= "number" or dt ~= dt or math.abs(dt) == math.huge or dt <= 0 or not playerData then
		return
	end
	for _, player in pairs(plotOwners) do
		if player then
			local data = playerData.GetData(player)
			if data then
				local perSec = 0
				for _, uid in pairs(data.PlacedPets) do
					local pet = data.PetInventory[uid]
					if pet then
						perSec += pet.finalIncome or 0
					end
				end
				if perSec > 0 then
					local cashMult = Boosts.GetGamepassCashMultiplier(player)
					data.PendingPlotCash = (data.PendingPlotCash or 0) + perSec * cashMult * dt
				end
				flushPendingPlotCash(data)
			end
		end
	end
end

function PlotService.RefreshPlayer(player: Player)
	if not player then
		return
	end
	refreshPlotVisuals(player)
end

return PlotService
