--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local cache: { [string]: any } = {}
local function makeFolder(dir: string, names: { string })
	local folder: { [string]: any } = {}
	for _, n in ipairs(names) do
		folder[n] = { Name = n, _path = dir .. "/" .. n .. ".luau" }
	end
	function folder:WaitForChild(name: string)
		return folder[name]
	end
	return folder
end

local configFolder = makeFolder("src/ReplicatedStorage/Config", {
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig",
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"SlopeMath", "RollMeterMath", "PetRoll", "NumberFormat",
})
local remotesFolder: { [string]: any } = {
	Data_Sync = { FireClient = function() end },
	Notify = { FireClient = function() end },
}
function remotesFolder:WaitForChild(name: string)
	if not remotesFolder[name] then
		remotesFolder[name] = { Name = name, OnServerInvoke = nil }
	end
	return remotesFolder[name]
end

local repStorage = {
	Config = configFolder,
	Shared = sharedFolder,
	Remotes = remotesFolder,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		if name == "Shared" then return sharedFolder end
		if name == "Remotes" then return remotesFolder end
		return nil
	end,
}
configFolder.Parent = repStorage
sharedFolder.Parent = repStorage

local guidSeq = 0
local function fakeServices(svc: string)
	if svc == "ReplicatedStorage" then return repStorage end
	if svc == "DataStoreService" then error("Disabled") end
	if svc == "HttpService" then
		return { GenerateGUID = function() guidSeq += 1; return "pet-" .. tostring(guidSeq) end }
	end
	if svc == "Workspace" then
		return { FindFirstChild = function() return nil end }
	end
	return {}
end

local function req(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder
			cache[target._path] = Runner.loadLuau(target._path, {
				script = { Name = target.Name, Parent = parent },
				require = req,
				game = { GetService = function(_, s) return fakeServices(s) end, BindToClose = function() end },
			})
		end
		return cache[target._path]
	end
	error("Unknown require")
end

local function loadSrv(path: string)
	return Runner.loadLuau(path, {
		script = { Name = path, Parent = {} },
		require = req,
		game = { GetService = function(_, s) return fakeServices(s) end, BindToClose = function() end },
	})
end

local PlayerDataService = loadSrv("src/ServerScriptService/PlayerDataService.luau")
local RollService = loadSrv("src/ServerScriptService/RollService.luau")
local PlotService = loadSrv("src/ServerScriptService/PlotService.luau")

RollService.Init(PlayerDataService)
PlotService.Init(PlayerDataService)

local plr = { UserId = 202, Name = "Roller" }
local data = PlayerDataService.LoadPlayer(plr)

-- Roll flow (invalid inputs)
Runner.assertEq(RollService.StartRoll(plr, 123, 0.5).ok, false, "Rejects non-string eggId")
Runner.assertEq(RollService.StartRoll(plr, "FakeEgg", 0.5).ok, false, "Rejects unknown eggId")
Runner.assertEq(RollService.StartRoll(plr, "BasicEgg", 0 / 0).ok, false, "Rejects NaN meterNormalized")
Runner.assertEq(RollService.StartRoll(plr, "BasicEgg", math.huge).ok, false, "Rejects +inf meterNormalized")
Runner.assertEq(RollService.StartRoll(plr, "BasicEgg", -math.huge).ok, false, "Rejects -inf meterNormalized")
Runner.assertEq(RollService.StartRoll(plr, "BasicEgg", -0.2).ok, false, "Rejects negative meterNormalized")
Runner.assertEq(data.EggInventory.BasicEgg, 1, "Failed StartRoll does not deduct egg")

-- Roll flow (happy path + concurrent block + finish)
local res = RollService.StartRoll(plr, "BasicEgg", 0.9)
Runner.assertEq(res.ok, true, "Roll starts")
Runner.assertTrue(typeof(res.rollId) == "string" and #res.rollId > 0, "Returns rollId")
Runner.assertTrue(typeof(res.trajectory) == "table" and #res.trajectory > 0, "Returns trajectory")
Runner.assertEq(data.EggInventory.BasicEgg, 0, "Egg deducted atomically")

local dup = RollService.StartRoll(plr, "BasicEgg", 0.5)
Runner.assertEq(dup.ok, false, "Concurrent roll blocked")

Runner.assertEq(RollService.FinishRoll(plr, 999).ok, false, "Rejects non-string rollId")
Runner.assertEq(RollService.FinishRoll(plr, "wrong-roll-id").ok, false, "Rejects mismatched rollId")

local fin = RollService.FinishRoll(plr, res.rollId)
Runner.assertEq(fin.ok, true, "Roll finishes cleanly")
Runner.assertEq(RollService.FinishRoll(plr, res.rollId).ok, false, "Double FinishRoll rejected cleanly")

local countPets = 0
local uid = ""
for k, _ in pairs(data.PetInventory) do countPets += 1; uid = k end
Runner.assertEq(countPets, 1, "Hatched 1 pet into inventory")

-- ClearPlayer auto-finalizes active roll
data.EggInventory.BasicEgg = 1
local res2 = RollService.StartRoll(plr, "BasicEgg", 1.5) -- > 1 clamps safely
Runner.assertEq(res2.ok, true, "Meter > 1 clamps safely")
RollService.ClearPlayer(plr)
local countAfterClear = 0
for _ in pairs(data.PetInventory) do countAfterClear += 1 end
Runner.assertEq(countAfterClear, 2, "ClearPlayer finalizes active roll")

-- Plot flow
local plotIdx = PlotService.AssignPlot(plr)
Runner.assertEq(plotIdx, 1, "Assigned plot 1")

-- PlacePet & PickUpPet validation
Runner.assertEq(PlotService.PlacePet(plr, uid, 0 / 0).ok, false, "PlacePet rejects NaN padIndex")
Runner.assertEq(PlotService.PlacePet(plr, uid, math.huge).ok, false, "PlacePet rejects +inf padIndex")
Runner.assertEq(PlotService.PlacePet(plr, uid, -math.huge).ok, false, "PlacePet rejects -inf padIndex")
Runner.assertEq(PlotService.PlacePet(plr, uid, 1.5).ok, false, "PlacePet rejects fractional padIndex")
Runner.assertEq(PlotService.PlacePet(plr, uid, 0).ok, false, "PlacePet rejects pad 0")
Runner.assertEq(PlotService.PlacePet(plr, uid, 99).ok, false, "PlacePet rejects locked pad")
Runner.assertEq(PlotService.PlacePet(plr, "missing-uid", 1).ok, false, "PlacePet rejects missing pet")

Runner.assertEq(PlotService.PickUpPet(plr, 0 / 0).ok, false, "PickUpPet rejects NaN padIndex")
Runner.assertEq(PlotService.PickUpPet(plr, math.huge).ok, false, "PickUpPet rejects +inf padIndex")
Runner.assertEq(PlotService.PickUpPet(plr, -math.huge).ok, false, "PickUpPet rejects -inf padIndex")
Runner.assertEq(PlotService.PickUpPet(plr, 0).ok, false, "PickUpPet rejects pad 0")

local placeRes = PlotService.PlacePet(plr, uid, 1)
Runner.assertEq(placeRes.ok, true, "Placed pet on pad 1")
PlotService.TickIncome(3.0)
Runner.assertTrue(data.PendingPlotCash > 0, "Plot generates passive income")
local claimRes = PlotService.ClaimIncome(plr)
Runner.assertEq(claimRes.ok, true, "Claims pending plot cash")
Runner.assertTrue(data.Money > 100, "Money increased from claimed income")
Runner.assertEq(data.PendingPlotCash, 0, "Pending cash reset after claim")

-- Move pet to pad 2, PickUpPet, EquipBest, SellPet
local moveRes = PlotService.PlacePet(plr, uid, 2)
Runner.assertEq(moveRes.ok, true, "Moves pet to pad 2")
Runner.assertEq(data.PlacedPets["1"], nil, "Previous pad cleared when moving pet")
Runner.assertEq(data.PlacedPets["2"], uid, "New pad holds moved pet")

Runner.assertEq(PlotService.PickUpPet(plr, 2).ok, true, "PickUpPet succeeds")
Runner.assertEq(data.PlacedPets["2"], nil, "Pad cleared after PickUpPet")

Runner.assertEq(PlotService.EquipBest(plr).ok, true, "EquipBest succeeds")
Runner.assertTrue(data.PlacedPets["1"] ~= nil and data.PlacedPets["2"] ~= nil, "EquipBest fills pads with owned pets")

local moneyBeforeSell = data.Money
local sellRes = PlotService.SellPet(plr, uid)
Runner.assertEq(sellRes.ok, true, "SellPet succeeds")
Runner.assertTrue(data.Money > moneyBeforeSell, "SellPet grants money")
Runner.assertEq(data.PetInventory[uid], nil, "Sold pet removed from PetInventory")

-- Plot full & release
local GameConfig = req(configFolder.GameConfig)
local extraPlayers = {}
for i = 2, GameConfig.PlotCount do
	local ep = { UserId = 300 + i, Name = "P" .. tostring(i) }
	table.insert(extraPlayers, ep)
	Runner.assertEq(PlotService.AssignPlot(ep), i, "Assigns plot " .. tostring(i))
end
Runner.assertEq(PlotService.AssignPlot({ UserId = 999, Name = "Overflow" }), nil, "Returns nil when all plots occupied")
PlotService.ReleasePlot(plr)
Runner.assertEq(PlotService.AssignPlot({ UserId = 999, Name = "Newcomer" }), 1, "Reuses released plot 1")

-- ServerMain integration tests (RF debounce cooldown, PlayerRemoving cleanup, disconnect-during-load guard)
local realTask = require("@lune/task")
local spawnedThreads: { thread } = {}
local wrappedTask = {
	spawn = function(fn: any, ...: any)
		local t = realTask.spawn(fn, ...)
		table.insert(spawnedThreads, t)
		return t
	end,
	defer = realTask.defer,
	delay = realTask.delay,
	wait = realTask.wait,
	cancel = realTask.cancel,
}

local playerAddedHandlers: { (any) -> () } = {}
local playerRemovingHandlers: { (any) -> () } = {}
local activePlayers: { any } = {}
local fakePlayersService = {
	PlayerAdded = {
		Connect = function(_, cb) table.insert(playerAddedHandlers, cb) end,
	},
	PlayerRemoving = {
		Connect = function(_, cb) table.insert(playerRemovingHandlers, cb) end,
	},
	GetPlayers = function() return activePlayers end,
}

local serverFolder: { [string]: any } = {}
local serverModules = { "PlayerDataService", "ShopService", "TrainingService", "RollService", "PlotService" }
for _, m in ipairs(serverModules) do
	serverFolder[m] = { Name = m, _path = "src/ServerScriptService/" .. m .. ".luau" }
end
function serverFolder:WaitForChild(name: string)
	return serverFolder[name]
end

local serverModuleCache: { [string]: any } = {}
local mockGame: any
mockGame = {
	GetService = function(_, svc: string)
		if svc == "Players" then return fakePlayersService end
		return fakeServices(svc)
	end,
	BindToClose = function() end,
}

local function serverReq(target: any)
	if typeof(target) == "table" and target._path then
		if string.find(target._path, "ServerScriptService") then
			if serverModuleCache[target._path] == nil then
				serverModuleCache[target._path] = Runner.loadLuau(target._path, {
					script = { Name = target.Name, Parent = serverFolder },
					require = serverReq,
					game = mockGame,
					task = wrappedTask,
				})
			end
			return serverModuleCache[target._path]
		end
		return req(target)
	end
	error("Unknown server require: " .. tostring(target))
end

-- Wrap PlayerDataService.LoadPlayer to optionally simulate disconnect during DataStore load
local srvPDS = serverReq(serverFolder.PlayerDataService)
local origLoad = srvPDS.LoadPlayer
local simulateDisconnectOnLoad = false
srvPDS.LoadPlayer = function(p: any)
	local prof = origLoad(p)
	if simulateDisconnectOnLoad then
		p._inGame = false
	end
	return prof
end

Runner.loadLuau("src/ServerScriptService/ServerMain.server.luau", {
	script = { Name = "ServerMain", Parent = serverFolder },
	require = serverReq,
	game = mockGame,
	task = wrappedTask,
})

local function makeMockPlayer(userId: number, name: string)
	local p: any = {
		UserId = userId,
		Name = name,
		_inGame = true,
		_attrs = {},
		CharacterAdded = { Connect = function() end },
	}
	function p:IsDescendantOf(target: any)
		return target == mockGame and p._inGame == true
	end
	function p:SetAttribute(k: string, v: any)
		p._attrs[k] = v
	end
	return p
end

-- Test disconnect during LoadPlayer does not leak plot
local srvPlot = serverReq(serverFolder.PlotService)
local ghostPlayer = makeMockPlayer(701, "GhostDisconnect")
simulateDisconnectOnLoad = true
for _, cb in ipairs(playerAddedHandlers) do cb(ghostPlayer) end
simulateDisconnectOnLoad = false
Runner.assertEq(srvPlot.GetPlotIndex(ghostPlayer), nil, "Disconnected player during load does not receive a plot")
Runner.assertEq(srvPDS.GetData(ghostPlayer), nil, "Disconnected player during load is unloaded")

-- Test normal player join, RF cooldown, and PlayerRemoving cleanup
local livePlayer = makeMockPlayer(702, "LivePlayer")
table.insert(activePlayers, livePlayer)
for _, cb in ipairs(playerAddedHandlers) do cb(livePlayer) end
Runner.assertEq(srvPlot.GetPlotIndex(livePlayer), 1, "Live player assigned plot 1")
Runner.assertEq(livePlayer._attrs.PlotIndex, 1, "PlotIndex attribute set")

local buyRes1 = remotesFolder.Shop_BuyEgg.OnServerInvoke(livePlayer, "BasicEgg", 1)
Runner.assertEq(buyRes1.ok, true, "First Shop_BuyEgg succeeds")
local buyRes2 = remotesFolder.Shop_BuyEgg.OnServerInvoke(livePlayer, "BasicEgg", 1)
Runner.assertEq(buyRes2.ok, false, "Immediate second Shop_BuyEgg blocked by RF cooldown")

local trainRes1 = remotesFolder.Train_Rep.OnServerInvoke(livePlayer)
Runner.assertEq(trainRes1.ok, true, "First Train_Rep succeeds via ServerMain")
local trainRes2 = remotesFolder.Train_Rep.OnServerInvoke(livePlayer)
Runner.assertEq(trainRes2.ok, false, "Second Train_Rep blocked by TrainingService cooldown")
Runner.assertEq(trainRes2.error, "Training too fast", "Train_Rep uses TrainingService cooldown rather than RF debounce")

-- PlayerRemoving clears state and frees plot
livePlayer._inGame = false
for _, cb in ipairs(playerRemovingHandlers) do cb(livePlayer) end
Runner.assertEq(srvPlot.GetPlotIndex(livePlayer), nil, "Plot released on PlayerRemoving")
Runner.assertEq(srvPDS.GetData(livePlayer), nil, "Data unloaded on PlayerRemoving")

-- Cancel background autosave loop thread so Lune exits immediately
for _, t in ipairs(spawnedThreads) do
	pcall(realTask.cancel, t)
end

print("ALL ROLL AND PLOT TESTS PASSED")
