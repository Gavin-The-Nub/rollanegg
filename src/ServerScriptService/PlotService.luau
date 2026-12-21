--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local PetsConfig = require(Config:WaitForChild("PetsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local MutationsConfig = require(Config:WaitForChild("MutationsConfig"))
local animalScaleMod = if Config.FindFirstChild then Config:FindFirstChild("AnimalScaleConfig") else nil
local AnimalScaleConfig: any = if animalScaleMod and animalScaleMod:IsA("ModuleScript") then require(animalScaleMod) else nil
local Boosts = require(Shared:WaitForChild("Boosts"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local animalVisualsMod = if Shared.FindFirstChild then Shared:FindFirstChild("AnimalVisuals") else nil
local AnimalVisuals: any = if animalVisualsMod and animalVisualsMod:IsA("ModuleScript") then require(animalVisualsMod) else nil

local PlotService = {}
local playerData: any = nil
local plotOwners: { [number]: Player? } = {} -- [plotIndex] = Player
local playerPlots: { [number]: number } = {} -- [userId] = plotIndex
local lastDisplayedIncome: { [number]: number } = {} -- [plotIndex] = last rendered $/s

local function applyMutationVisuals(model: Model, mutation: string, mutCfg: any)
	if mutation == "None" then
		return
	end
	if AnimalVisuals then
		AnimalVisuals.ApplyMutation(model, mutation, mutCfg, { addHighlight = true })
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

	local sizeMult: number
	if AnimalVisuals and typeof(AnimalVisuals.GetVisualSizeMultiplier) == "function" then
		sizeMult = AnimalVisuals.GetVisualSizeMultiplier(pet, "plot")
	else
		local speciesScale = if AnimalScaleConfig and typeof(AnimalScaleConfig.Get) == "function"
			then AnimalScaleConfig.Get(modelName)
			else 1
		local rawMult = tonumber(pet and pet.size) or 1
		if rawMult <= 1 then
			local steps = tonumber(pet and pet.sizeSteps) or 0
			if steps > 0 then
				rawMult = 1.5 ^ steps
			end
		end
		if speciesScale == 1 and rawMult <= 1 then
			sizeMult = 1
		else
			local grown = 4.0 * speciesScale * rawMult
			local capped = if grown <= 95 then grown else 95 * (1 + 0.3 * math.log(grown / 95))
			sizeMult = capped / 4.0
		end
	end
	local model: Model

	if template and template:IsA("Model") then
		model = template:Clone()
		model.Name = "PetVisual"
		if typeof((model :: any).SetAttribute) == "function" and typeof(modelName) == "string" then
			model:SetAttribute("SpeciesModel", modelName)
		end
		if AnimalVisuals then
			AnimalVisuals.PrepareRigForWorld(model)
		else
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
		end
		local _, rawSize = model:GetBoundingBox()
		local maxDim = math.max(rawSize.X, rawSize.Y, rawSize.Z)
		local visualSize = 4.0 * sizeMult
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
		if AnimalVisuals and typeof(AnimalVisuals.ApplyRarityVFX) == "function" then
			AnimalVisuals.ApplyRarityVFX(model, rarCfg)
		end
	else
		model = Instance.new("Model")
		model.Name = "PetVisual"

		local fallbackDim = 3.2 * sizeMult
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(fallbackDim, fallbackDim, fallbackDim)
		body.Shape = Enum.PartType.Ball
		body.Anchored = true
		body.CanCollide = false
		body.Material = if pet.mutation ~= "None" then Enum.Material.Neon else Enum.Material.SmoothPlastic
		body.Color = if pet.mutation ~= "None" then mutCfg.Color elseif petCfg then petCfg.Color else rarCfg.Color
		body.CFrame = pad.CFrame + Vector3.new(0, 0.4 + fallbackDim * 0.5, 0)
		body.Parent = model
	end

	model.Parent = pad
	return model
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

local function setPlotAttributes(plotModel: Instance, ownerUserId: number, ownedBar: number, fenceLevel: number)
	local anyPlot = plotModel :: any
	if typeof(anyPlot.SetAttribute) == "function" then
		anyPlot:SetAttribute("OwnerUserId", ownerUserId)
		anyPlot:SetAttribute("OwnedBar", ownedBar)
		anyPlot:SetAttribute("FenceLevel", fenceLevel)
	end
end

local function isDescendantOfFolder(inst: any, ancestor: any): boolean
	if not ancestor then
		return false
	end
	if inst == ancestor then
		return true
	end
	if typeof(inst.IsDescendantOf) == "function" then
		return inst:IsDescendantOf(ancestor)
	end
	local cur = inst._parent or inst.Parent
	while cur do
		if cur == ancestor then
			return true
		end
		cur = cur._parent or cur.Parent
	end
	return false
end

local function setTrainingSpotVisualVisible(trainingArea: Instance, visible: boolean)
	local trainingSpot = trainingArea:FindFirstChild("TrainingSpot")
	if not trainingSpot or typeof((trainingSpot :: any).FindFirstChild) ~= "function" then
		return
	end
	local visual = trainingSpot:FindFirstChild("Visual")
	if not visual then
		return
	end
	local targetTransparency = if visible then 0 else 1
	local items = if typeof((visual :: any).GetDescendants) == "function"
		then visual:GetDescendants()
		else visual:GetChildren()
	for _, item in ipairs(items) do
		if item:IsA("BasePart") then
			item.Transparency = targetTransparency
		end
	end
end

local function findStandTemplate(standsFolder: Instance?, ownedBar: number): Instance?
	if not standsFolder or typeof((standsFolder :: any).FindFirstChild) ~= "function" then
		return nil
	end
	local exact = standsFolder:FindFirstChild(tostring(ownedBar))
	if exact and typeof((exact :: any).Clone) == "function" then
		return exact
	end
	for idx = ownedBar - 1, 1, -1 do
		local cand = standsFolder:FindFirstChild(tostring(idx))
		if cand and typeof((cand :: any).Clone) == "function" then
			return cand
		end
	end
	return nil
end

local function hasAnyBasePart(inst: Instance): boolean
	if typeof((inst :: any).GetDescendants) ~= "function" then
		return false
	end
	for _, desc in ipairs(inst:GetDescendants()) do
		if desc.IsA and desc:IsA("BasePart") then
			return true
		end
	end
	return false
end

local FALLBACK_ACCENT_COLORS = {
	Color3.fromRGB(115, 210, 255),
	Color3.fromRGB(145, 245, 110),
	Color3.fromRGB(255, 200, 75),
	Color3.fromRGB(210, 125, 255),
	Color3.fromRGB(255, 105, 130),
}

local function buildFallbackStand(ownedBar: number): Model
	local model = Instance.new("Model")
	model.Name = "FallbackStand_" .. tostring(ownedBar)

	local accent = FALLBACK_ACCENT_COLORS[((ownedBar - 1) % #FALLBACK_ACCENT_COLORS) + 1]
	local frameColor = Color3.fromRGB(58, 64, 78)

	local base = Instance.new("Part")
	base.Name = "Base"
	base.Size = Vector3.new(7.2, 0.5, 4.2)
	base.Position = Vector3.new(0, 0.25, 0)
	base.Anchored = true
	base.CanCollide = true
	base.Color = frameColor
	base.Material = Enum.Material.SmoothPlastic
	base.Parent = model

	for _, side in ipairs({ { name = "LeftPillar", x = -2.9 }, { name = "RightPillar", x = 2.9 } }) do
		local pillar = Instance.new("Part")
		pillar.Name = side.name
		pillar.Size = Vector3.new(0.7, 9.6, 0.7)
		pillar.Position = Vector3.new(side.x, 5.05, 0)
		pillar.Anchored = true
		pillar.CanCollide = true
		pillar.Color = frameColor
		pillar.Material = Enum.Material.SmoothPlastic
		pillar.Parent = model
	end

	local barFolder = Instance.new("Folder")
	barFolder.Name = "Bar"
	barFolder.Parent = model

	local mainBar = Instance.new("Part")
	mainBar.Name = "Main"
	mainBar.Size = Vector3.new(6.5, 0.45, 0.45)
	mainBar.Position = Vector3.new(0, 9.6, 0)
	mainBar.Anchored = true
	mainBar.CanCollide = false
	mainBar.Color = accent
	mainBar.Material = Enum.Material.Neon
	mainBar.Parent = barFolder

	model.PrimaryPart = base
	return model
end

local function refreshStandModel(plotModel: Instance, ownedBar: number?)
	local trainingArea = plotModel:FindFirstChild("TrainingArea")
	if not trainingArea then
		return
	end
	local standModel = trainingArea:FindFirstChild("StandModel")
	if not standModel then
		setTrainingSpotVisualVisible(trainingArea, false)
		return
	end

	local existing: { Instance } = {}
	for _, child in ipairs(standModel:GetChildren()) do
		table.insert(existing, child)
	end
	for _, child in ipairs(existing) do
		child:Destroy()
	end

	if not ownedBar or ownedBar <= 0 then
		setTrainingSpotVisualVisible(trainingArea, false)
		return
	end

	local standsFolder = if ReplicatedStorage.FindFirstChild then ReplicatedStorage:FindFirstChild("PullUpStands") else nil
	local template = findStandTemplate(standsFolder, ownedBar)
	local clone: any = if template then template:Clone() else nil
	if not clone then
		local ok, fallback = pcall(buildFallbackStand, ownedBar)
		if not ok or not fallback then
			setTrainingSpotVisualVisible(trainingArea, false)
			return
		end
		clone = fallback
	elseif typeof((clone :: any).GetDescendants) == "function" and #clone:GetDescendants() > 0 and not hasAnyBasePart(clone) then
		clone:Destroy()
		local ok, fallback = pcall(buildFallbackStand, ownedBar)
		if not ok or not fallback then
			setTrainingSpotVisualVisible(trainingArea, false)
			return
		end
		clone = fallback
	end
	local barFolder = if typeof(clone.FindFirstChild) == "function" then clone:FindFirstChild("Bar") else nil
	if typeof(clone.GetDescendants) == "function" then
		local toDestroy: { any } = {}
		for _, desc in ipairs(clone:GetDescendants()) do
			if desc.IsA and (desc:IsA("ProximityPrompt") or desc:IsA("LuaSourceContainer") or desc:IsA("Script")) then
				table.insert(toDestroy, desc)
			elseif desc.IsA and desc:IsA("BasePart") then
				desc.Anchored = true
				-- Keep bar parts non-collidable so training avatar snaps cleanly without physics interference
				desc.CanCollide = not isDescendantOfFolder(desc, barFolder)
			end
		end
		for _, item in ipairs(toDestroy) do
			item:Destroy()
		end
	end

	if typeof(clone.GetScale) == "function" and typeof(clone.ScaleTo) == "function" then
		clone:ScaleTo(clone:GetScale() * 1.2)
	end

	local trainingSpot = trainingArea:FindFirstChild("TrainingSpot") :: any
	if trainingSpot
		and trainingSpot.Position
		and typeof(clone.GetBoundingBox) == "function"
		and typeof(clone.GetPivot) == "function"
		and typeof(clone.PivotTo) == "function"
	then
		local boxCf, boxSize = clone:GetBoundingBox()
		local curPivot = clone:GetPivot()
		local targetCenter = trainingSpot.Position + Vector3.new(0, 0.15, 0)
		local bottomY = boxCf.Position.Y - boxSize.Y * 0.5
		local delta = Vector3.new(
			targetCenter.X - boxCf.Position.X,
			targetCenter.Y - bottomY,
			targetCenter.Z - boxCf.Position.Z
		)
		local rot = (curPivot :: any).Rotation
		local targetCf = if rot ~= nil
			then CFrame.new(curPivot.Position + delta) * rot
			else CFrame.new(curPivot.Position + delta)
		clone:PivotTo(targetCf)
	end

	clone.Parent = standModel
	setTrainingSpotVisualVisible(trainingArea, true)
end

local function refreshOwnerBillboard(plotModel: Instance, player: Player?, data: any?, perSecOverride: number?)
	local anchor = plotModel:FindFirstChild("OwnerBillboardAnchor")
	if not anchor or typeof((anchor :: any).FindFirstChild) ~= "function" then
		return
	end
	local bb = anchor:FindFirstChild("PlotOwnerBillboard") :: any
	if not bb then
		return
	end
	if not player then
		bb.Enabled = false
		if typeof(bb.FindFirstChild) == "function" then
			local avatarFrame = bb:FindFirstChild("AvatarFrame")
			local avatarImg = if avatarFrame and typeof((avatarFrame :: any).FindFirstChild) == "function"
				then avatarFrame:FindFirstChild("AvatarImage")
				else nil
			if avatarImg then
				(avatarImg :: any).Image = ""
			end
			local ownerName = bb:FindFirstChild("OwnerName")
			if ownerName then
				(ownerName :: any).Text = ""
			end
			local plotIncome = bb:FindFirstChild("PlotIncome")
			if plotIncome then
				(plotIncome :: any).Text = "$0/s"
			end
		end
		return
	end
	bb.Enabled = true
	if typeof(bb.FindFirstChild) ~= "function" then
		return
	end
	local avatarFrame = bb:FindFirstChild("AvatarFrame")
	local avatarImg = if avatarFrame and typeof((avatarFrame :: any).FindFirstChild) == "function"
		then avatarFrame:FindFirstChild("AvatarImage")
		else nil
	if avatarImg then
		(avatarImg :: any).Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(player.UserId)
	end
	local ownerName = bb:FindFirstChild("OwnerName")
	if ownerName then
		(ownerName :: any).Text = (player :: any).DisplayName or player.Name
	end
	local plotIncome = bb:FindFirstChild("PlotIncome")
	if plotIncome then
		local perSec = if perSecOverride ~= nil
			then perSecOverride
			elseif data then PlotService.ComputePlotIncomePerSec(player, data)
			else 0
		;(plotIncome :: any).Text = "$" .. NumberFormat.Format(perSec) .. "/s"
	end
end

function PlotService.ComputeBasePlotIncomePerSec(_player: Player?, data: any): number
	if typeof(data) ~= "table" or typeof(data.PlacedPets) ~= "table" or typeof(data.PetInventory) ~= "table" then
		return 0
	end
	local perSec = 0
	for _, uid in pairs(data.PlacedPets) do
		local pet = data.PetInventory[uid]
		if pet then
			perSec += pet.finalIncome or 0
		end
	end
	return perSec
end

function PlotService.ComputePlotIncomePerSec(player: Player?, data: any, nowEpoch: number?): number
	local base = PlotService.ComputeBasePlotIncomePerSec(player, data)
	if base <= 0 then
		return 0
	end
	return base * Boosts.GetPlayerCashMultiplier(player, data, nowEpoch)
end

function PlotService.Init(dataService: any)
	playerData = dataService
	local plotsFolder = Workspace:FindFirstChild("Plots")
	if plotsFolder and typeof((plotsFolder :: any).GetChildren) == "function" then
		for _, plotModel in ipairs(plotsFolder:GetChildren()) do
			local idx = tonumber(string.match(plotModel.Name, "^Plot_(%d+)$"))
			if idx and plotOwners[idx] == nil then
				lastDisplayedIncome[idx] = nil
				setPlotAttributes(plotModel, 0, 1, 0)
				refreshStandModel(plotModel, nil)
				refreshOwnerBillboard(plotModel, nil, nil)
			end
		end
	end
end

local function refreshUpgradeDisplays(plotModel: Instance, data: any)
	local signModel = plotModel:FindFirstChild("PlotUpgradeSign")
	local face = if signModel then signModel:FindFirstChild("Face") else nil
	local plotGui = if face then face:FindFirstChild("PlotUpgradeGui") else nil
	if plotGui then
		local fenceLevel = data.FenceLevel or 0
		local curSlots = FenceConfig.SlotsFor(fenceLevel)
		local nextUpgrade = FenceConfig.Get(fenceLevel + 1)

		local curSlotsLbl = plotGui:FindFirstChild("CurSlots", true)
		local nextSlotsLbl = plotGui:FindFirstChild("NextSlots", true)
		local arrowLbl = plotGui:FindFirstChild("ArrowLabel", true) or plotGui:FindFirstChild("Arrow", true)
		local actionBox = plotGui:FindFirstChild("ActionBox", true)
		local priceTextLbl = if actionBox
			then actionBox:FindFirstChild("PriceText", true)
			else plotGui:FindFirstChild("PriceText", true)

		if curSlotsLbl then
			(curSlotsLbl :: any).Text = tostring(curSlots)
		end
		if nextSlotsLbl then
			(nextSlotsLbl :: any).Text = if nextUpgrade then tostring(nextUpgrade.Slots) else "MAX"
			(nextSlotsLbl :: any).Visible = nextUpgrade ~= nil
		end
		if arrowLbl then
			(arrowLbl :: any).Visible = nextUpgrade ~= nil
		end
		if priceTextLbl then
			(priceTextLbl :: any).Text = if nextUpgrade then ("▲ $" .. NumberFormat.Format(nextUpgrade.Price)) else "MAXED"
		end
	end

	local trainingArea = plotModel:FindFirstChild("TrainingArea")
	local upgradeBtn = if trainingArea then trainingArea:FindFirstChild("UpgradeButton") else nil
	local priceAnchor = if upgradeBtn then upgradeBtn:FindFirstChild("PriceAnchor") else nil
	local priceBb = if priceAnchor then priceAnchor:FindFirstChild("PriceBillboard") else nil
	local holder = if priceBb then priceBb:FindFirstChild("Holder") else nil
	if holder then
		local nextStand = StandsConfig.Get((data.OwnedBar or 1) + 1)
		local priceHolder = holder:FindFirstChild("PriceHolder")
		local priceLbl = if priceHolder then priceHolder:FindFirstChild("Price") else nil
		local xpLbl = holder:FindFirstChild("Xp")
		if priceLbl then
			(priceLbl :: any).Text = if nextStand then ("$" .. NumberFormat.Format(nextStand.Price)) else "MAX"
		end
		if xpLbl then
			(xpLbl :: any).Text = if nextStand then ("+" .. NumberFormat.Format(nextStand.XpPerRep) .. " XP / rep") else "MAX STAND"
		end
	end
end

local function refreshPlotVisuals(player: Player)
	local plotModel, data = getPlayerPlotModel(player)
	if not plotModel or not data then
		return
	end

	local perSec = PlotService.ComputePlotIncomePerSec(player, data)
	setPlotAttributes(plotModel, player.UserId, data.OwnedBar or 1, data.FenceLevel or 0)
	refreshStandModel(plotModel, data.OwnedBar or 1)
	refreshUpgradeDisplays(plotModel, data)
	refreshOwnerBillboard(plotModel, player, data, perSec)
	local plotIdx = playerPlots[player.UserId]
	if plotIdx then
		lastDisplayedIncome[plotIdx] = perSec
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
		lastDisplayedIncome[idx] = nil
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
			setPlotAttributes(plotModel, 0, 1, 0)
			refreshStandModel(plotModel, nil)
			refreshOwnerBillboard(plotModel, nil, nil)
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

local function getPetSellValue(pet: any): number
	local sellMult = if GameConfig.Economy and GameConfig.Economy.SellMultiplier then GameConfig.Economy.SellMultiplier else 20
	return math.max(5, math.floor((pet.finalIncome or 0) * sellMult))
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
	local cashMult = Boosts.GetPlayerCashMultiplier(player, data)
	local sellValue = math.floor(getPetSellValue(pet) * cashMult)
	data.PetInventory[petUid] = nil
	data.Money += sellValue
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true, earned = sellValue }
end

function PlotService.SellAllBackpack(player: Player)
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local placedByUid: { [string]: boolean } = {}
	for _, uid in pairs(data.PlacedPets or {}) do
		placedByUid[uid] = true
	end
	local cashMult = Boosts.GetPlayerCashMultiplier(player, data)
	local toSell: { string } = {}
	local totalEarned = 0
	for uid, pet in pairs(data.PetInventory or {}) do
		if not placedByUid[uid] then
			table.insert(toSell, uid)
			totalEarned += math.floor(getPetSellValue(pet) * cashMult)
		end
	end
	if #toSell == 0 then
		return { ok = false, error = "No pets in your backpack!" }
	end
	for _, uid in ipairs(toSell) do
		data.PetInventory[uid] = nil
	end
	data.Money += totalEarned
	playerData.SyncPlayer(player)
	return { ok = true, count = #toSell, earned = totalEarned }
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
	local now = os.time()
	for plotIdx, player in pairs(plotOwners) do
		if player then
			local data = playerData.GetData(player)
			if data then
				local effectivePerSec = PlotService.ComputePlotIncomePerSec(player, data, now)
				if effectivePerSec > 0 then
					data.PendingPlotCash = (data.PendingPlotCash or 0) + effectivePerSec * dt
				end
				flushPendingPlotCash(data)
				if lastDisplayedIncome[plotIdx] ~= effectivePerSec then
					lastDisplayedIncome[plotIdx] = effectivePerSec
					local plotsFolder = Workspace:FindFirstChild("Plots")
					local plotModel = if plotsFolder then plotsFolder:FindFirstChild("Plot_" .. tostring(plotIdx)) else nil
					if plotModel then
						refreshOwnerBillboard(plotModel, player, data, effectivePerSec)
					end
				end
			end
		end
	end
end

function PlotService.ApplyOfflineEarnings(player: Player, nowEpoch: number?): { amount: number, seconds: number }
	local data = if player and playerData then playerData.GetData(player) else nil
	if not data then
		return { amount = 0, seconds = 0 }
	end
	local lastLogout = data.LastLogoutTime or 0
	if lastLogout <= 0 then
		return { amount = 0, seconds = 0 }
	end
	local now = nowEpoch or os.time()
	local maxSec = GameConfig.OfflineEarningsMaxSeconds or (8 * 3600)
	local elapsed = math.clamp(now - lastLogout, 0, maxSec)
	if elapsed < 60 then
		return { amount = 0, seconds = 0 }
	end
	local basePerSec = PlotService.ComputeBasePlotIncomePerSec(player, data)
	if basePerSec <= 0 then
		return { amount = 0, seconds = 0 }
	end
	local earned = math.floor(basePerSec * Boosts.GetGamepassCashMultiplier(player) * elapsed)
	if earned <= 0 then
		return { amount = 0, seconds = 0 }
	end
	data.Money = (data.Money or 0) + earned
	return { amount = earned, seconds = elapsed }
end

function PlotService.RefreshOwnerBillboard(player: Player)
	if not player then
		return
	end
	local plotModel, data = getPlayerPlotModel(player)
	if not plotModel or not data then
		return
	end
	local perSec = PlotService.ComputePlotIncomePerSec(player, data)
	refreshOwnerBillboard(plotModel, player, data, perSec)
	local plotIdx = playerPlots[player.UserId]
	if plotIdx then
		lastDisplayedIncome[plotIdx] = perSec
	end
end

function PlotService.RefreshPlayer(player: Player)
	if not player then
		return
	end
	refreshPlotVisuals(player)
end

return PlotService
