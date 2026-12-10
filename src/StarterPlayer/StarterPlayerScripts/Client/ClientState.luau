--!strict
local ClientState = {
	Data = {
		Money = 0,
		Level = 1,
		Xp = 0,
		OwnedBar = 1,
		FenceLevel = 0,
		OwnedTrails = { StarterTrail = true },
		EquippedTrail = "StarterTrail",
		ThrowPower = 0,
		EggInventory = {},
		PetInventory = {},
		PlacedPets = {},
		PendingPlotCash = 0,
	},
	SelectedEggId = "BasicEgg",
	HudVisible = true,
	HotbarVisible = true,
	DiscoveredPets = {} :: { [string]: boolean },
	RewardState = nil :: any,
	ServerOffset = 0,
	Listeners = {} :: { (any) -> () },
	RewardListeners = {} :: { (any) -> () },
	NotifyListeners = {} :: { (string, Color3?) -> () },
	HudListeners = {} :: { (boolean) -> () },
	HotbarListeners = {} :: { (boolean) -> () },
}

local function emitChanged()
	for _, fn in ipairs(ClientState.Listeners) do
		task.spawn(fn, ClientState.Data)
	end
end

function ClientState.Update(newData: any)
	ClientState.Data = newData
	if typeof(newData.DiscoveredPets) == "table" then
		for petId, unlocked in pairs(newData.DiscoveredPets) do
			if unlocked and typeof(petId) == "string" then
				ClientState.DiscoveredPets[petId] = true
			end
		end
	end
	for _, pet in pairs(newData.PetInventory or {}) do
		if typeof(pet) == "table" and typeof(pet.petId) == "string" then
			ClientState.DiscoveredPets[pet.petId] = true
		end
	end
	emitChanged()
end

function ClientState.UpdateRewards(state: any)
	ClientState.RewardState = state
	if typeof(state) == "table" and typeof(state.serverNow) == "number" then
		ClientState.ServerOffset = state.serverNow - os.time()
	end
	for _, fn in ipairs(ClientState.RewardListeners) do
		task.spawn(fn, state)
	end
end

function ClientState.GetServerNow(): number
	return os.time() + ClientState.ServerOffset
end

function ClientState.OnRewardsChanged(fn: (any) -> ())
	table.insert(ClientState.RewardListeners, fn)
end

function ClientState.SelectEgg(eggId: string)
	if typeof(eggId) == "string" and eggId ~= "" then
		ClientState.SelectedEggId = eggId
		emitChanged()
	end
end

function ClientState.OnChanged(fn: (any) -> ())
	table.insert(ClientState.Listeners, fn)
end

function ClientState.OnNotify(fn: (string, Color3?) -> ())
	table.insert(ClientState.NotifyListeners, fn)
end

function ClientState.Notify(msg: string, color: Color3?)
	for _, fn in ipairs(ClientState.NotifyListeners) do
		task.spawn(fn, msg, color)
	end
end

function ClientState.OnHudVisibilityChanged(fn: (boolean) -> ())
	table.insert(ClientState.HudListeners, fn)
end

function ClientState.SetHudVisible(visible: boolean)
	ClientState.HudVisible = visible
	for _, fn in ipairs(ClientState.HudListeners) do
		task.spawn(fn, visible)
	end
end

function ClientState.OnHotbarVisibilityChanged(fn: (boolean) -> ())
	table.insert(ClientState.HotbarListeners, fn)
end

function ClientState.SetHotbarVisible(visible: boolean)
	ClientState.HotbarVisible = visible
	for _, fn in ipairs(ClientState.HotbarListeners) do
		task.spawn(fn, visible)
	end
end

return ClientState
