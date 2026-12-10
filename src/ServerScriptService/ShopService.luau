--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local TrailsConfig = require(Config:WaitForChild("TrailsConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))

local ShopService = {}
local playerData: any = nil

function ShopService.Init(dataService: any)
	playerData = dataService
end

local function isValidPositiveInt(n: any, maxVal: number): boolean
	return typeof(n) == "number"
		and n == n
		and n ~= math.huge
		and n ~= -math.huge
		and n >= 1
		and n <= maxVal
		and math.floor(n) == n
end

local function isValidFiniteNumber(n: any): boolean
	return typeof(n) == "number" and n == n and math.abs(n) ~= math.huge
end

local function getLoadedProfile(player: Player): (any, string?)
	if not playerData then
		return nil, "Service not initialized"
	end
	local data = playerData.GetData(player)
	if not data then
		return nil, "Profile not loaded"
	end
	return data, nil
end

function ShopService.BuyTrail(player: Player, trailId: any)
	if typeof(trailId) ~= "string" then
		return { ok = false, error = "Invalid trail" }
	end
	local trail = TrailsConfig.ById[trailId]
	if not trail then
		return { ok = false, error = "Unknown trail" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	if data.OwnedTrails[trailId] == true then
		return { ok = false, error = "Already owned" }
	end
	if data.Money < trail.Price then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= trail.Price
	data.OwnedTrails[trailId] = true
	data.EquippedTrail = trailId
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("EquippedTrail", trailId)
	end
	playerData.SyncPlayer(player)
	return { ok = true, equippedTrail = trailId }
end

function ShopService.EquipTrail(player: Player, trailId: any)
	if typeof(trailId) ~= "string" then
		return { ok = false, error = "Invalid trail" }
	end
	local trail = TrailsConfig.ById[trailId]
	if not trail then
		return { ok = false, error = "Unknown trail" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	if data.OwnedTrails[trailId] ~= true then
		return { ok = false, error = "Trail not owned" }
	end
	data.EquippedTrail = trailId
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("EquippedTrail", trailId)
	end
	playerData.SyncPlayer(player)
	return { ok = true, equippedTrail = trailId }
end

function ShopService.SetThrowPower(player: Player, requestedPower: any)
	if not isValidFiniteNumber(requestedPower) or requestedPower < 0 then
		return { ok = false, error = "Invalid throw power" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local maxPower = LevelConfig.ThrowPowerForLevel(data.Level or 1)
	if requestedPower == 0 or requestedPower >= maxPower then
		data.ThrowPower = 0
	else
		data.ThrowPower = math.floor(LevelConfig.EffectiveThrowPower(data.Level or 1, requestedPower) + 0.5)
	end
	playerData.SyncPlayer(player)
	return { ok = true, throwPower = data.ThrowPower }
end

function ShopService.BuyEgg(player: Player, eggId: any, quantity: any)
	if typeof(eggId) ~= "string" or not isValidPositiveInt(quantity, 99) then
		return { ok = false, error = "Invalid egg purchase request" }
	end
	local egg = EggsConfig.Get(eggId)
	if not egg then
		return { ok = false, error = "Unknown egg" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local totalCost = egg.Price * quantity
	if data.Money < totalCost then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= totalCost
	data.EggInventory[eggId] = (data.EggInventory[eggId] or 0) + quantity
	playerData.SyncPlayer(player)
	return { ok = true }
end

function ShopService.BuyStand(player: Player, standIndex: any)
	if not isValidPositiveInt(standIndex, StandsConfig.Count()) then
		return { ok = false, error = "Invalid training bar" }
	end
	local stand = StandsConfig.Get(standIndex)
	if not stand then
		return { ok = false, error = "Unknown training bar" }
	end
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	if data.OwnedBar >= standIndex then
		return { ok = false, error = "Already owned" }
	end
	if data.Money < stand.Price then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= stand.Price
	data.OwnedBar = standIndex
	playerData.SyncPlayer(player)
	return { ok = true }
end

function ShopService.UpgradeStand(player: Player)
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local nextIndex = (data.OwnedBar or 1) + 1
	local stand = StandsConfig.Get(nextIndex)
	if not stand then
		return { ok = false, error = "Training stand already max level" }
	end
	if data.Money < stand.Price then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= stand.Price
	data.OwnedBar = nextIndex
	playerData.SyncPlayer(player)
	return { ok = true, newBar = nextIndex, xpPerRep = stand.XpPerRep }
end

function ShopService.UpgradeFence(player: Player)
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local nextLevel = (data.FenceLevel or 0) + 1
	local upgrade = FenceConfig.Get(nextLevel)
	if not upgrade then
		return { ok = false, error = "Plot already max level" }
	end
	if data.Money < upgrade.Price then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= upgrade.Price
	data.FenceLevel = nextLevel
	playerData.SyncPlayer(player)
	return { ok = true, newLevel = nextLevel, slots = upgrade.Slots }
end

return ShopService
