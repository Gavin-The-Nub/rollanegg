--!strict
local ClientState = {
	Data = {
		Money = 0,
		Level = 1,
		Xp = 0,
		OwnedBar = 1,
		FenceLevel = 0,
		EggInventory = {},
		PetInventory = {},
		PlacedPets = {},
		PendingPlotCash = 0,
	},
	SelectedEggId = "BasicEgg",
	Listeners = {} :: { (any) -> () },
	NotifyListeners = {} :: { (string, Color3?) -> () },
}

local function emitChanged()
	for _, fn in ipairs(ClientState.Listeners) do
		task.spawn(fn, ClientState.Data)
	end
end

function ClientState.Update(newData: any)
	ClientState.Data = newData
	local inv = newData.EggInventory or {}
	if (inv[ClientState.SelectedEggId] or 0) <= 0 then
		for eggId, count in pairs(inv) do
			if count > 0 then
				ClientState.SelectedEggId = eggId
				break
			end
		end
	end
	emitChanged()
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

return ClientState
