--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local GuardiansConfig = require(Config:WaitForChild("GuardiansConfig"))

local GuardianService = {}
local playerData: any = nil

function GuardianService.Init(dataService: any)
	playerData = dataService
end

local function ensureTables(data: any)
	if typeof(data.BeatenGuardians) ~= "table" then
		data.BeatenGuardians = {}
	end
	if typeof(data.SeenGuardians) ~= "table" then
		data.SeenGuardians = {}
	end
	if typeof(data.EquippedSurfBuddies) ~= "table" then
		data.EquippedSurfBuddies = {}
	end
end

function GuardianService.MarkSeen(player: Player, areaKey: string)
	if not playerData then
		return
	end
	local data = playerData.GetData(player)
	if not data then
		return
	end
	ensureTables(data)
	data.SeenGuardians[areaKey] = true
end

function GuardianService.MarkBeaten(player: Player, areaKey: string): { newlyDefeated: boolean, autoEquipped: boolean }
	if not playerData then
		return { newlyDefeated = false, autoEquipped = false }
	end
	local data = playerData.GetData(player)
	if not data then
		return { newlyDefeated = false, autoEquipped = false }
	end
	ensureTables(data)
	local newlyDefeated = data.BeatenGuardians[areaKey] ~= true
	data.BeatenGuardians[areaKey] = true
	data.SeenGuardians[areaKey] = true

	local autoEquipped = false
	if newlyDefeated and GuardiansConfig.ByAreaKey[areaKey] ~= nil then
		local alreadyEquipped = false
		for _, eq in ipairs(data.EquippedSurfBuddies) do
			if eq == areaKey then
				alreadyEquipped = true
				break
			end
		end
		local maxSlots = GuardiansConfig.MaxSurfBuddies or 2
		if not alreadyEquipped and #data.EquippedSurfBuddies < maxSlots then
			table.insert(data.EquippedSurfBuddies, areaKey)
			autoEquipped = true
		end
	end

	playerData.SyncPlayer(player)
	return {
		newlyDefeated = newlyDefeated,
		autoEquipped = autoEquipped,
	}
end

function GuardianService.EquipSurfBuddy(player: Player, areaKey: any)
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(areaKey) ~= "string" or GuardiansConfig.ByAreaKey[areaKey] == nil then
		return { ok = false, error = "Invalid guardian" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	ensureTables(data)
	if data.BeatenGuardians[areaKey] ~= true then
		return { ok = false, error = "Defeat this Guardian first!" }
	end
	for _, eq in ipairs(data.EquippedSurfBuddies) do
		if eq == areaKey then
			return { ok = true }
		end
	end
	local maxSlots = GuardiansConfig.MaxSurfBuddies or 2
	if #data.EquippedSurfBuddies >= maxSlots then
		return { ok = false, error = ("Max %d Surf Buddies equipped! Unequip one first."):format(maxSlots) }
	end
	table.insert(data.EquippedSurfBuddies, areaKey)
	playerData.SyncPlayer(player)
	return { ok = true }
end

function GuardianService.UnequipSurfBuddy(player: Player, areaKey: any)
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(areaKey) ~= "string" then
		return { ok = false, error = "Invalid guardian" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	ensureTables(data)
	for i = #data.EquippedSurfBuddies, 1, -1 do
		if data.EquippedSurfBuddies[i] == areaKey then
			table.remove(data.EquippedSurfBuddies, i)
		end
	end
	playerData.SyncPlayer(player)
	return { ok = true }
end

function GuardianService.GetSurfBuffs(data: any): { SpeedMult: number, ClashMult: number, LuckBonus: number }
	local speedMult = 0
	local clashMult = 0
	local luckBonus = 0
	if typeof(data) ~= "table" or typeof(data.EquippedSurfBuddies) ~= "table" then
		return { SpeedMult = 0, ClashMult = 0, LuckBonus = 0 }
	end
	for _, areaKey in ipairs(data.EquippedSurfBuddies) do
		local g = GuardiansConfig.ByAreaKey[areaKey]
		if g and g.Buff then
			speedMult += g.Buff.SpeedMult or 0
			clashMult += g.Buff.ClashMult or 0
			luckBonus += g.Buff.LuckBonus or 0
		end
	end
	return {
		SpeedMult = speedMult,
		ClashMult = clashMult,
		LuckBonus = luckBonus,
	}
end

return GuardianService
