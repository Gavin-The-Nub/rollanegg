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
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "AurasConfig", "TrailsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig", "IconImages", "RewardsConfig", "MonetizationConfig", "CodesConfig", "AnimalScaleConfig", "GuardiansConfig",
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"Boosts", "SlopeMath", "RollMeterMath", "PetRoll", "NumberFormat", "AnimalVisuals", "GuardianClashMath",
})
local remotesFolder: { [string]: any } = {
	Data_Sync = { FireClient = function() end },
	Notify = { FireClient = function() end },
}
function remotesFolder:WaitForChild(name: string)
	if not remotesFolder[name] then
		local remote: { [string]: any } = { Name = name, OnServerInvoke = nil, FireClient = function() end }
		remote.OnServerEvent = {
			Connect = function(_, fn: (...any) -> ())
				remote._serverEventFn = fn
				return { Disconnect = function() end }
			end,
		}
		remotesFolder[name] = remote
	end
	return remotesFolder[name]
end

local animalsFolder = {
	_children = {},
	FindFirstChild = function(self, name: string)
		return self._children[name]
	end,
}
local pullUpStandsFolder = {
	_children = {},
	FindFirstChild = function(self, name: string)
		return self._children[name]
	end,
}
local repStorage = {
	Config = configFolder,
	Shared = sharedFolder,
	Remotes = remotesFolder,
	Animals = animalsFolder,
	PullUpStands = pullUpStandsFolder,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		if name == "Shared" then return sharedFolder end
		if name == "Remotes" then return remotesFolder end
		return nil
	end,
	FindFirstChild = function(self, name: string)
		return (self :: any)[name]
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
	if svc == "RunService" then
		return { IsStudio = function() return false end }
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
Runner.assertEq(RollService.StartRoll(plr, 0 / 0).ok, false, "Rejects NaN meterNormalized")
Runner.assertEq(RollService.StartRoll(plr, math.huge).ok, false, "Rejects +inf meterNormalized")
Runner.assertEq(RollService.StartRoll(plr, -math.huge).ok, false, "Rejects -inf meterNormalized")
Runner.assertEq(RollService.StartRoll(plr, -0.2).ok, false, "Rejects negative meterNormalized")
Runner.assertEq(RollService.StartRoll(plr, 0.5, -5).ok, false, "Rejects negative requestedPower")

-- Roll flow (free unlimited rolls + concurrent block + finish)
local res = RollService.StartRoll(plr, 0.9)
Runner.assertEq(res.ok, true, "Roll starts without needing eggs")
Runner.assertTrue(typeof(res.rollId) == "string" and #res.rollId > 0, "Returns rollId")
Runner.assertEq(res.trailId, "", "Returns empty trailId when no index trail equipped")
Runner.assertTrue(typeof(res.trajectory) == "table" and #res.trajectory > 0, "Returns trajectory")

local dup = RollService.StartRoll(plr, 0.5)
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
local res2 = RollService.StartRoll(plr, 1.5) -- > 1 clamps safely
Runner.assertEq(res2.ok, true, "Meter > 1 clamps safely")
RollService.ClearPlayer(plr)
local countAfterClear = 0
for _ in pairs(data.PetInventory) do countAfterClear += 1 end
Runner.assertEq(countAfterClear, 2, "ClearPlayer finalizes active roll")
Runner.assertEq(#data.RecentPets, 2, "RecentPets tracks rolled models for anti-repeat")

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
local moneyBeforeTick = data.Money
PlotService.TickIncome(3.0)
Runner.assertTrue(data.Money > moneyBeforeTick, "Plot auto-claims passive income directly into Money")
Runner.assertTrue(data.PendingPlotCash < 1, "Only sub-$1 fractional remainder stays in PendingPlotCash")

-- Legacy PendingPlotCash >= 1 auto-flushes on AssignPlot and fractional ticks accumulate to whole dollars
local legacyPlayer = { UserId = 299, Name = "LegacyCash" }
local legacyData = PlayerDataService.LoadPlayer(legacyPlayer)
legacyData.PendingPlotCash = 12.5
local legacyMoneyStart = legacyData.Money
Runner.assertEq(PlotService.AssignPlot(legacyPlayer), 2, "Assigned plot 2 to legacy player")
Runner.assertEq(legacyData.Money, legacyMoneyStart + 12, "AssignPlot auto-claims whole legacy PendingPlotCash")
Runner.assertEq(legacyData.PendingPlotCash, 0.5, "AssignPlot keeps sub-$1 remainder")
legacyData.PetInventory["pet-frac"] = { petId = "Wolf", name = "Wolf", rarity = "Common", mutation = "None", finalIncome = 0.4 }
PlotService.PlacePet(legacyPlayer, "pet-frac", 1)
PlotService.TickIncome(1.0)
Runner.assertEq(legacyData.Money, legacyMoneyStart + 12, "Sub-$1 total (0.9) waits before crediting whole dollar")
PlotService.TickIncome(1.0)
Runner.assertEq(legacyData.Money, legacyMoneyStart + 13, "Fractional income auto-claims once >= $1")
PlotService.ReleasePlot(legacyPlayer)
PlayerDataService.UnloadPlayer(legacyPlayer)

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

-- SellAllBackpack: sells only unplaced backpack pets and keeps placed pets intact
local sellPlr = { UserId = 250, Name = "Seller" }
local sellData = PlayerDataService.LoadPlayer(sellPlr)
Runner.assertEq(PlotService.SellAllBackpack(sellPlr).ok, false, "SellAllBackpack rejects empty backpack")
sellData.PetInventory["pet-placed"] = { petId = "Wolf", name = "Wolf", rarity = "Common", mutation = "None", finalIncome = 10 }
sellData.PetInventory["pet-bag-1"] = { petId = "Wolf", name = "Wolf", rarity = "Common", mutation = "None", finalIncome = 2 }
sellData.PetInventory["pet-bag-2"] = { petId = "Bear", name = "Bear", rarity = "Rare", mutation = "Gold", finalIncome = 5 }
sellData.PlacedPets["1"] = "pet-placed"
local sellMoneyStart = sellData.Money
local sellAllRes = PlotService.SellAllBackpack(sellPlr)
Runner.assertEq(sellAllRes.ok, true, "SellAllBackpack succeeds with backpack pets")
Runner.assertEq(sellAllRes.count, 2, "SellAllBackpack sells exactly 2 unplaced pets")
Runner.assertEq(sellAllRes.earned, 40 + 100, "SellAllBackpack awards 20x income sum")
Runner.assertEq(sellData.Money, sellMoneyStart + 140, "SellAllBackpack credits Money")
Runner.assertTrue(sellData.PetInventory["pet-placed"] ~= nil, "SellAllBackpack keeps placed pet")
Runner.assertEq(sellData.PetInventory["pet-bag-1"], nil, "SellAllBackpack removes bag pet 1")
Runner.assertEq(sellData.PetInventory["pet-bag-2"], nil, "SellAllBackpack removes bag pet 2")
Runner.assertEq(PlotService.SellAllBackpack(sellPlr).ok, false, "SellAllBackpack rejects when only placed pets remain")

-- SellAllBackpack with active 2x Money boost
sellData.PetInventory["pet-bag-3"] = { petId = "Wolf", name = "Wolf", rarity = "Common", mutation = "None", finalIncome = 2 }
sellData.PetInventory["pet-bag-4"] = { petId = "Bear", name = "Bear", rarity = "Rare", mutation = "Gold", finalIncome = 5 }
sellData.ActiveBoosts = {
	LuckMult = 1,
	LuckExpiresAt = 0,
	MoneyMult = 2,
	MoneyExpiresAt = os.time() + 120,
	XpMult = 1,
	XpExpiresAt = 0,
}
local sellBoostAllStart = sellData.Money
local sellAllBoostRes = PlotService.SellAllBackpack(sellPlr)
Runner.assertEq(sellAllBoostRes.ok, true, "SellAllBackpack succeeds with active 2x Money boost")
Runner.assertEq(sellAllBoostRes.count, 2, "SellAllBackpack sells 2 pets with 2x Money boost")
Runner.assertEq(sellAllBoostRes.earned, 280, "SellAllBackpack applies 2x Money boost (40*2 + 100*2 = 280)")
Runner.assertEq(sellData.Money, sellBoostAllStart + 280, "SellAllBackpack credits 2x Money boost")

PlayerDataService.UnloadPlayer(sellPlr)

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
local serverModules = { "PlayerDataService", "ShopService", "TrainingService", "RollService", "PlotService", "RewardService", "LeaderboardService", "MonetizationService", "SettingsService", "GuardianService" }
for _, m in ipairs(serverModules) do
	serverFolder[m] = { Name = m, _path = "src/ServerScriptService/" .. m .. ".luau" }
end
function serverFolder:WaitForChild(name: string)
	return serverFolder[name]
end

local serverModuleCache: { [string]: any } = {}
local bindToCloseCb: (() -> ())? = nil
local mockGame: any
mockGame = {
	GetService = function(_, svc: string)
		if svc == "Players" then return fakePlayersService end
		return fakeServices(svc)
	end,
	BindToClose = function(_, cb) bindToCloseCb = cb end,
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
	function p:GetAttribute(k: string)
		return p._attrs[k]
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

if remotesFolder.Train_SetState and remotesFolder.Train_SetState._serverEventFn then
	remotesFolder.Train_SetState._serverEventFn(livePlayer, true)
end
local trainRes1 = remotesFolder.Train_Rep.OnServerInvoke(livePlayer)
Runner.assertEq(trainRes1.ok, true, "First Train_Rep succeeds via ServerMain")
local trainRes2 = remotesFolder.Train_Rep.OnServerInvoke(livePlayer)
Runner.assertEq(trainRes2.ok, false, "Second Train_Rep blocked by TrainingService cooldown")
Runner.assertEq(trainRes2.error, "Training too fast", "Train_Rep uses TrainingService cooldown rather than RF debounce")

-- BindToClose finalizes active roll before saving
local liveData = srvPDS.GetData(livePlayer)
local petsBeforeBind = 0
for _ in pairs(liveData.PetInventory) do petsBeforeBind += 1 end
local rollStartRes = remotesFolder.Roll_Start.OnServerInvoke(livePlayer, "BasicEgg", 0.5)
Runner.assertEq(rollStartRes.ok, true, "Started roll before BindToClose")
local saveCheckedDuringBind = false
local origSave = srvPDS.SavePlayer
srvPDS.SavePlayer = function(p: any)
	if p == livePlayer then
		local countNow = 0
		for _ in pairs(srvPDS.GetData(p).PetInventory) do countNow += 1 end
		Runner.assertEq(countNow, petsBeforeBind + 1, "BindToClose finalized active roll before SavePlayer")
		saveCheckedDuringBind = true
	end
	origSave(p)
end
Runner.assertTrue(bindToCloseCb ~= nil, "ServerMain registered BindToClose")
if bindToCloseCb then
	bindToCloseCb()
end
srvPDS.SavePlayer = origSave
Runner.assertTrue(saveCheckedDuringBind, "BindToClose invoked SavePlayer for active player")

-- PlayerRemoving clears state and frees plot
livePlayer._inGame = false
for _, cb in ipairs(playerRemovingHandlers) do cb(livePlayer) end
Runner.assertEq(srvPlot.GetPlotIndex(livePlayer), nil, "Plot released on PlayerRemoving")
Runner.assertEq(srvPDS.GetData(livePlayer), nil, "Data unloaded on PlayerRemoving")

-- Cancel background autosave loop thread so Lune exits immediately
for _, t in ipairs(spawnedThreads) do
	pcall(realTask.cancel, t)
end

-- PlotService visual caching (TickIncome does not destroy PetVisual) & ReleasePlot pad transparency reset
local destroyCount = 0
local function makeMockInstance(className: string, name: string)
	local inst: any = {
		ClassName = className,
		Name = name,
		Transparency = 0,
		Text = "",
		CFrame = setmetatable({ Position = Vector3.new(0, 0, 0) }, {
			__add = function(a, b) return a.Position + b end,
		}),
		_children = {},
		_attrs = {},
	}
	function inst:SetAttribute(k: string, v: any)
		inst._attrs[k] = v
	end
	function inst:GetAttribute(k: string)
		return inst._attrs[k]
	end
	function inst:IsA(cls: string): boolean
		if inst.ClassName == cls then return true end
		if cls == "BasePart" and inst.ClassName == "Part" then return true end
		return false
	end
	function inst:GetChildren()
		return inst._children
	end
	function inst:GetDescendants()
		local out = {}
		for _, ch in ipairs(inst._children) do
			table.insert(out, ch)
			for _, d in ipairs(ch:GetDescendants()) do
				table.insert(out, d)
			end
		end
		return out
	end
	function inst:FindFirstChildWhichIsA(cls: string)
		for _, ch in ipairs(inst:GetDescendants()) do
			if ch:IsA(cls) then return ch end
		end
		return nil
	end
	function inst:FindFirstChild(childName: string, recursive: boolean?)
		for _, ch in ipairs(inst._children) do
			if ch.Name == childName then
				return ch
			end
			if recursive then
				local found = ch:FindFirstChild(childName, true)
				if found then return found end
			end
		end
		return nil
	end
	function inst:Destroy()
		destroyCount += 1
		if inst._parent then
			for i, ch in ipairs(inst._parent._children) do
				if ch == inst then
					table.remove(inst._parent._children, i)
					break
				end
			end
			inst._parent = nil
		end
	end
	return setmetatable(inst, {
		__newindex = function(t, k, v)
			if k == "Parent" then
				if t._parent then
					for i, ch in ipairs(t._parent._children) do
						if ch == t then
							table.remove(t._parent._children, i)
							break
						end
					end
				end
				t._parent = v
				if v and v._children then
					table.insert(v._children, t)
				end
			else
				rawset(t, k, v)
			end
		end,
	})
end

local MockInstance = {
	new = function(cls: string)
		return makeMockInstance(cls, cls)
	end,
}
local MockUDim2 = {
	fromOffset = function(x: number, y: number) return { X = x, Y = y } end,
	fromScale = function(x: number, y: number) return { X = x, Y = y } end,
}
local MockEnum = {
	PartType = { Ball = "Ball" },
	Material = { Neon = "Neon", SmoothPlastic = "SmoothPlastic" },
	Font = { GothamBold = "GothamBold" },
	HighlightDepthMode = { Occluded = "Occluded" },
	NormalId = { GetEnumItems = function() return { "Front", "Back" } end },
}

local plotsFolder = makeMockInstance("Folder", "Plots")
local plot1Model = makeMockInstance("Model", "Plot_1")
plot1Model.Parent = plotsFolder
local padsFolder = makeMockInstance("Folder", "Pads")
padsFolder.Parent = plot1Model
local padsByIndex: { [number]: any } = {}
for i = 1, 16 do
	local p = makeMockInstance("Part", "Pad_" .. tostring(i))
	p.Transparency = 1
	p.Parent = padsFolder
	padsByIndex[i] = p
end

local mockWorkspace = {
	FindFirstChild = function(_, name: string)
		if name == "Plots" then return plotsFolder end
		return nil
	end,
}

local function loadWithVisualWorkspace(path: string, envExtra: { [string]: any }?)
	local env: { [string]: any } = {
		script = { Name = path, Parent = {} },
		Instance = MockInstance,
		UDim2 = MockUDim2,
		Enum = MockEnum,
		require = function(target: any)
			if typeof(target) == "table" and target._path then
				return req(target)
			end
			error("Unknown require")
		end,
		game = {
			GetService = function(_, s: string)
				if s == "Workspace" then return mockWorkspace end
				return fakeServices(s)
			end,
			BindToClose = function() end,
		},
	}
	if envExtra then
		for k, v in pairs(envExtra) do env[k] = v end
	end
	return Runner.loadLuau(path, env)
end

local visPDS = loadWithVisualWorkspace("src/ServerScriptService/PlayerDataService.luau")
local visPlotSvc = loadWithVisualWorkspace("src/ServerScriptService/PlotService.luau")
visPlotSvc.Init(visPDS)

local visPlayer = { UserId = 808, Name = "VisTester" }
local visData = visPDS.LoadPlayer(visPlayer)
visData.FenceLevel = 2 -- unlocks extra pads (> BasePetSlots)
visData.PetInventory["pet-vis-1"] = {
	petId = "Wolf",
	name = "Wolf",
	rarity = "Common",
	mutation = "None",
	finalIncome = 5,
}
Runner.assertEq(visPlotSvc.AssignPlot(visPlayer), 1, "Assigned Plot_1 with Workspace visuals")
Runner.assertEq(visPlotSvc.PlacePet(visPlayer, "pet-vis-1", 1).ok, true, "Placed pet on Pad_1")

local petVisualBefore = padsByIndex[1]:FindFirstChild("PetVisual")
Runner.assertTrue(petVisualBefore ~= nil, "PetVisual created on Pad_1 after PlacePet")
Runner.assertEq(petVisualBefore:FindFirstChildWhichIsA("BillboardGui"), nil, "PetVisual has no BillboardGui label")
Runner.assertEq(padsByIndex[9].Transparency, 1, "Pad_9 stays invisible when FenceLevel=2")
Runner.assertEq(padsByIndex[10].Transparency, 1, "Pad_10 stays invisible when FenceLevel=2")

local visMoneyBefore = visData.Money
local destroysBeforeTick = destroyCount
visPlotSvc.TickIncome(2.0)
local petVisualAfter = padsByIndex[1]:FindFirstChild("PetVisual")
Runner.assertEq(petVisualAfter, petVisualBefore, "TickIncome preserves existing PetVisual without recreating it")
Runner.assertEq(destroyCount, destroysBeforeTick, "TickIncome does not destroy PetVisual")
Runner.assertEq(visData.Money, visMoneyBefore + 10, "TickIncome auto-claims $10 directly to Money")

visPlotSvc.ReleasePlot(visPlayer)
Runner.assertEq(padsByIndex[1]:FindFirstChild("PetVisual"), nil, "ReleasePlot destroys PetVisual")
Runner.assertEq(padsByIndex[1].Transparency, 1, "ReleasePlot keeps Pad_1..8 invisible")
Runner.assertEq(padsByIndex[8].Transparency, 1, "ReleasePlot keeps Pad_8 invisible")
Runner.assertEq(padsByIndex[9].Transparency, 1, "ReleasePlot keeps Pad_9 invisible")
Runner.assertEq(padsByIndex[10].Transparency, 1, "ReleasePlot keeps Pad_10 invisible")

-- 3D Animal Model cloning path in PlotService
local clonedModelFlag = false
local scaleCalled = false
local pivotCalled = false
local snailMock: any = makeMockInstance("Model", "Snail")
local snailBody = makeMockInstance("Part", "Shell")
snailBody.Transparency = 0
snailBody.Position = Vector3.new(0, 1, 0)
snailBody.Parent = snailMock
snailMock.PrimaryPart = snailBody
local function attachModelMethods(m: any)
	m._scale = 1
	function m:GetBoundingBox()
		return { Position = Vector3.new(0, 1, 0) }, Vector3.new(2, 2, 2)
	end
	function m:GetScale() return m._scale end
	function m:ScaleTo(s: number) scaleCalled = true; m._scale = s end
	function m:GetPivot()
		local p = Vector3.new(0, 1, 0)
		return setmetatable({ Position = p }, {
			__sub = function(_, b) return { Position = p } end,
		})
	end
	function m:PivotTo(_cf: any) pivotCalled = true end
	function m:Clone()
		clonedModelFlag = true
		local c = makeMockInstance("Model", m.Name)
		local cb = makeMockInstance("Part", "Shell")
		cb.Transparency = 0
		cb.Position = Vector3.new(0, 1, 0)
		cb.Parent = c
		c.PrimaryPart = cb
		attachModelMethods(c)
		return c
	end
end
attachModelMethods(snailMock)
animalsFolder._children["Snail"] = snailMock

padsByIndex[1].Position = Vector3.new(0, 1451.1, 0)
padsByIndex[1].Size = Vector3.new(6, 0.8, 6)
local realModelPlayer = { UserId = 809, Name = "ModelTester" }
local rmData = visPDS.LoadPlayer(realModelPlayer)
rmData.PetInventory["pet-snail-1"] = {
	petId = "Forest_Snail",
	modelName = "Snail",
	name = "Snail",
	rarity = "Common",
	mutation = "Gold",
	finalIncome = 2,
}
Runner.assertEq(visPlotSvc.AssignPlot(realModelPlayer), 1, "Assigned Plot_1 for 3D model test")
Runner.assertEq(visPlotSvc.PlacePet(realModelPlayer, "pet-snail-1", 1).ok, true, "Placed 3D Snail model on Pad_1")
Runner.assertTrue(clonedModelFlag, "PlotService cloned 3D Animal model from ReplicatedStorage.Animals")
Runner.assertTrue(scaleCalled, "PlotService scaled cloned Animal model")
Runner.assertTrue(pivotCalled, "PlotService positioned cloned Animal model via PivotTo")
local snailVis = padsByIndex[1]:FindFirstChild("PetVisual")
Runner.assertTrue(snailVis ~= nil, "PetVisual exists for cloned 3D Animal")
Runner.assertEq(snailVis:GetAttribute("SpeciesModel"), "Snail", "PlotService sets SpeciesModel attribute on cloned PetVisual")
Runner.assertTrue(snailVis:FindFirstChild("Highlight") ~= nil, "Gold mutation added Highlight to cloned 3D Animal")
local normalScale = snailVis:GetScale()

-- Huge pet on plot scales larger than normal pet
rmData.PetInventory["pet-snail-huge"] = {
	petId = "Forest_Snail",
	modelName = "Snail",
	name = "Snail",
	rarity = "Common",
	mutation = "None",
	size = 1.5 ^ 3,
	sizeSteps = 3,
	sizeTitle = "HUGE",
	finalIncome = 10,
}
padsByIndex[2].Position = Vector3.new(7.5, 1451.1, 0)
padsByIndex[2].Size = Vector3.new(6, 0.8, 6)
Runner.assertEq(visPlotSvc.PlacePet(realModelPlayer, "pet-snail-huge", 2).ok, true, "Placed HUGE Snail model on Pad_2")
local hugeSnailVis = padsByIndex[2]:FindFirstChild("PetVisual")
Runner.assertTrue(hugeSnailVis ~= nil, "PetVisual exists for HUGE 3D Animal")
Runner.assertTrue(hugeSnailVis:GetScale() > normalScale, "HUGE pet on plot scales larger than normal pet")
visPlotSvc.ReleasePlot(realModelPlayer)
animalsFolder._children["Snail"] = nil

-- AnimalVisuals size helpers scale monotonically across size tiers for plot, held, and hatch
local AnimalVisuals = req(sharedFolder:WaitForChild("AnimalVisuals"))
Runner.assertEq(AnimalVisuals.GetSizeSteps(nil), 0, "GetSizeSteps(nil) is 0")
Runner.assertEq(AnimalVisuals.GetSizeSteps({ size = 1 }), 0, "GetSizeSteps(size=1) is 0")
Runner.assertNear(AnimalVisuals.GetSizeSteps({ size = 1.5 ^ 3 }), 3, 1e-6, "GetSizeSteps infers steps from size")
Runner.assertEq(AnimalVisuals.GetSizeSteps({ size = 1.5 ^ 3, sizeSteps = 3 }), 3, "GetSizeSteps uses sizeSteps")
Runner.assertEq(AnimalVisuals.GetVisualSizeMultiplier({ size = 1 }, "held"), 1, "Normal held pet multiplier is 1")
Runner.assertTrue(AnimalVisuals.GetVisualSizeMultiplier({ sizeSteps = 1 }, "held") > 1, "BIG held pet > 1x")
Runner.assertTrue(
	AnimalVisuals.GetVisualSizeMultiplier({ sizeSteps = 3 }, "held")
		> AnimalVisuals.GetVisualSizeMultiplier({ sizeSteps = 1 }, "held"),
	"HUGE held pet > BIG held pet"
)
Runner.assertTrue(
	AnimalVisuals.GetVisualSizeMultiplier({ sizeSteps = 8 }, "plot")
		> AnimalVisuals.GetVisualSizeMultiplier({ sizeSteps = 6 }, "plot"),
	"COSMIC plot pet > TITANIC plot pet"
)
local AnimalScaleConfig = req(configFolder:WaitForChild("AnimalScaleConfig"))
Runner.assertTrue(
	AnimalScaleConfig.Get("Sarcosuchus") > AnimalScaleConfig.Get("Frog"),
	"Sarcosuchus base species scale > Frog base species scale"
)

-- Stand rendering, PlotUpgradeGui, PriceBillboard, and ReleasePlot cleanup
local function makeMockLabel(name: string)
	return {
		Name = name,
		Text = "",
		Visible = true,
		TextColor3 = nil,
		BackgroundColor3 = nil,
		FindFirstChild = function() return nil end,
		FindFirstChildOfClass = function() return nil end,
	}
end

local function makeMockPlot(idx: number)
	local attrs: { [string]: any } = {}
	local standModelChildren: { any } = {}
	local standModel: any = {
		Name = "StandModel",
		_children = standModelChildren,
		GetChildren = function() return standModelChildren end,
		FindFirstChild = function(_, n: string)
			for _, c in ipairs(standModelChildren) do if c.Name == n then return c end end
			return nil
		end,
	}
	local curSlotsLbl = makeMockLabel("CurSlots")
	local nextSlotsLbl = makeMockLabel("NextSlots")
	local arrowLbl = makeMockLabel("ArrowLabel")
	local signPriceLbl = makeMockLabel("PriceText")
	local signBtn = {
		Name = "ActionBox",
		BackgroundColor3 = nil,
		FindFirstChild = function(_, n) if n == "PriceText" then return signPriceLbl end return nil end,
	}
	local plotGui: any = {
		Name = "PlotUpgradeGui",
		Enabled = true,
		FindFirstChild = function(_, n)
			if n == "CurSlots" then return curSlotsLbl end
			if n == "NextSlots" then return nextSlotsLbl end
			if n == "ArrowLabel" then return arrowLbl end
			if n == "ActionBox" then return signBtn end
			return nil
		end,
	}
	local face: any = { Name = "Face", FindFirstChild = function(_, n) if n == "PlotUpgradeGui" then return plotGui end return nil end }
	local signModel: any = { Name = "PlotUpgradeSign", FindFirstChild = function(_, n) if n == "Face" then return face end return nil end }

	local bbPrice = makeMockLabel("Price")
	local bbXp = makeMockLabel("Xp")
	local priceHolder = { Name = "PriceHolder", FindFirstChild = function(_, n) if n == "Price" then return bbPrice end return nil end }
	local holder = {
		Name = "Holder",
		FindFirstChild = function(_, n)
			if n == "PriceHolder" then return priceHolder elseif n == "Xp" then return bbXp end
			return nil
		end,
	}
	local priceBb: any = { Name = "PriceBillboard", FindFirstChild = function(_, n) if n == "Holder" then return holder end return nil end }
	local priceAnchor: any = { Name = "PriceAnchor", FindFirstChild = function(_, n) if n == "PriceBillboard" then return priceBb end return nil end }
	local upgBtn: any = { Name = "UpgradeButton", FindFirstChild = function(_, n) if n == "PriceAnchor" then return priceAnchor end return nil end }
	local line1 = makeMockInstance("Part", "Line")
	line1.Transparency = 0
	local line2 = makeMockInstance("Part", "Line")
	line2.Transparency = 0
	local visualFolder = makeMockInstance("Folder", "Visual")
	line1.Parent = visualFolder
	line2.Parent = visualFolder
	local tSpot: any = {
		Name = "TrainingSpot",
		Position = Vector3.new(-8.5, 1450.15, -12.5),
		Size = Vector3.new(0.25, 10, 10),
		FindFirstChild = function(_, n: string)
			if n == "Visual" then return visualFolder end
			return nil
		end,
	}
	local trainArea: any = {
		Name = "TrainingArea",
		FindFirstChild = function(_, n)
			if n == "TrainingSpot" then return tSpot end
			if n == "StandModel" then return standModel end
			if n == "UpgradeButton" then return upgBtn end
			return nil
		end,
	}
	local padsFolderMock: any = { Name = "Pads", GetChildren = function() return {} end }
	local avatarImage = { Name = "AvatarImage", Image = "" }
	local avatarFrame = {
		Name = "AvatarFrame",
		FindFirstChild = function(_, n: string)
			if n == "AvatarImage" then return avatarImage end
			return nil
		end,
	}
	local ownerNameLbl = makeMockLabel("OwnerName")
	local plotIncomeLbl = makeMockLabel("PlotIncome")
	local ownerBillboard: any = {
		Name = "PlotOwnerBillboard",
		Enabled = true,
		FindFirstChild = function(_, n: string)
			if n == "AvatarFrame" then return avatarFrame end
			if n == "OwnerName" then return ownerNameLbl end
			if n == "PlotIncome" then return plotIncomeLbl end
			return nil
		end,
	}
	local ownerBillboardAnchor: any = {
		Name = "OwnerBillboardAnchor",
		FindFirstChild = function(_, n: string)
			if n == "PlotOwnerBillboard" then return ownerBillboard end
			return nil
		end,
	}
	local plot: any = {
		Name = "Plot_" .. tostring(idx),
		_attrs = attrs,
		_curSlotsLbl = curSlotsLbl,
		_nextSlotsLbl = nextSlotsLbl,
		_arrowLbl = arrowLbl,
		_signPriceLbl = signPriceLbl,
		_bbPrice = bbPrice,
		_bbXp = bbXp,
		_standModelChildren = standModelChildren,
		_visualLines = { line1, line2 },
		_ownerBillboard = ownerBillboard,
		_avatarImage = avatarImage,
		_ownerNameLbl = ownerNameLbl,
		_plotIncomeLbl = plotIncomeLbl,
		SetAttribute = function(_, k: string, v: any) attrs[k] = v end,
		GetAttribute = function(_, k: string) return attrs[k] end,
		FindFirstChild = function(_, n: string)
			if n == "Pads" then return padsFolderMock end
			if n == "PlotUpgradeSign" then return signModel end
			if n == "TrainingArea" then return trainArea end
			if n == "OwnerBillboardAnchor" then return ownerBillboardAnchor end
			return nil
		end,
	}
	return plot
end

local function makeMockStandTemplate(standName: string, singlePartBar: boolean?)
	local function buildClone()
		local clone = makeMockInstance("Model", standName)
		local frameFolder = makeMockInstance("Folder", "Frame")
		frameFolder.Parent = clone
		local framePart = makeMockInstance("Part", "Wood")
		framePart.Anchored = false
		framePart.CanCollide = false
		framePart.Parent = frameFolder

		if singlePartBar then
			local barPart = makeMockInstance("Part", "Bar")
			barPart.Anchored = false
			barPart.CanCollide = true
			barPart.Parent = clone
		else
			local barFolder = makeMockInstance("Folder", "Bar")
			barFolder.Parent = clone
			local barPart = makeMockInstance("Part", "Main")
			barPart.Anchored = false
			barPart.CanCollide = true
			barPart.Parent = barFolder
		end

		local prompt = makeMockInstance("ProximityPrompt", "OldPrompt")
		prompt.Parent = clone
		local oldScript = makeMockInstance("Script", "OldScript")
		oldScript.Parent = clone

		clone._scale = 1
		clone._pivotedTo = nil
		function clone:GetBoundingBox()
			return { Position = Vector3.new(0, 2, 0) }, Vector3.new(4, 4, 2)
		end
		function clone:GetScale() return clone._scale end
		function clone:ScaleTo(s: number) clone._scale = s end
		function clone:GetPivot()
			return setmetatable({ Position = Vector3.new(0, 2, 0) }, {
				__sub = function() return { Position = Vector3.new(0, 2, 0) } end,
			})
		end
		function clone:PivotTo(cf: any) clone._pivotedTo = cf end
		return clone
	end

	return {
		Name = standName,
		Clone = function()
			return buildClone()
		end,
	}
end

pullUpStandsFolder._children["1"] = makeMockStandTemplate("1")
pullUpStandsFolder._children["2"] = makeMockStandTemplate("2", true)
pullUpStandsFolder._children["58"] = makeMockStandTemplate("58")

local standPlot1 = makeMockPlot(1)
local bakedDummy = makeMockInstance("Model", "BakedStand")
bakedDummy.Parent = { _children = standPlot1._standModelChildren }
local standPlotsFolder = {
	GetChildren = function() return { standPlot1 } end,
	FindFirstChild = function(_, n: string)
		if n == "Plot_1" then return standPlot1 end
		return nil
	end,
}
local standWorkspace = {
	FindFirstChild = function(_, n: string)
		if n == "Plots" then return standPlotsFolder end
		return nil
	end,
}
local standPDS = Runner.loadLuau("src/ServerScriptService/PlayerDataService.luau", {
	script = { Name = "PlayerDataService", Parent = {} },
	require = req,
	game = {
		GetService = function(_, s: string)
			if s == "Workspace" then return standWorkspace end
			return fakeServices(s)
		end,
		BindToClose = function() end,
	},
})
local standPlotSvc = Runner.loadLuau("src/ServerScriptService/PlotService.luau", {
	script = { Name = "PlotService", Parent = {} },
	Instance = MockInstance,
	UDim2 = MockUDim2,
	Enum = MockEnum,
	require = req,
	game = {
		GetService = function(_, s: string)
			if s == "Workspace" then return standWorkspace end
			return fakeServices(s)
		end,
		BindToClose = function() end,
	},
})
standPlotSvc.Init(standPDS)
Runner.assertEq(standPlot1._ownerBillboard.Enabled, false, "Init disables PlotOwnerBillboard on unowned plots")
Runner.assertEq(#standPlot1._standModelChildren, 0, "Init clears StandModel on unowned plots")
Runner.assertEq(standPlot1._visualLines[1].Transparency, 1, "Init hides TrainingSpot.Visual Line 1 on unowned plots")
Runner.assertEq(standPlot1._visualLines[2].Transparency, 1, "Init hides TrainingSpot.Visual Line 2 on unowned plots")
Runner.assertEq(standPlot1._attrs.OwnerUserId, 0, "Init sets unowned plot OwnerUserId = 0")
Runner.assertEq(standPlot1._attrs.OwnedBar, 1, "Init sets unowned plot OwnedBar = 1")
Runner.assertEq(standPlot1._attrs.FenceLevel, 0, "Init sets unowned plot FenceLevel = 0")

local standPlr = { UserId = 909, Name = "StandTester" }
local standData = standPDS.LoadPlayer(standPlr)

Runner.assertEq(standPlotSvc.AssignPlot(standPlr), 1, "Assigned Plot_1 for stand/sign test")
Runner.assertEq(standPlot1._attrs.OwnerUserId, 909, "AssignPlot sets OwnerUserId attribute")
Runner.assertEq(standPlot1._attrs.OwnedBar, 1, "AssignPlot sets OwnedBar = 1 attribute")
Runner.assertEq(standPlot1._attrs.FenceLevel, 0, "AssignPlot sets FenceLevel = 0 attribute")
Runner.assertEq(#standPlot1._standModelChildren, 1, "StandModel has 1 cloned stand on AssignPlot")
Runner.assertEq(standPlot1._visualLines[1].Transparency, 0, "AssignPlot shows TrainingSpot.Visual Line 1")
Runner.assertEq(standPlot1._visualLines[2].Transparency, 0, "AssignPlot shows TrainingSpot.Visual Line 2")
Runner.assertEq(standPlot1._standModelChildren[1].Name, "1", "StandModel cloned PullUpStands['1']")
Runner.assertNear(standPlot1._standModelChildren[1]._scale, 1.2, 1e-4, "Cloned stand scaled by 1.2")
Runner.assertTrue(standPlot1._standModelChildren[1]._pivotedTo ~= nil, "Cloned stand positioned via PivotTo")
Runner.assertNear(standPlot1._standModelChildren[1]._pivotedTo.Position.Y, 1450.15 + 0.15 + 2.0, 1e-4, "Cloned stand bottom aligned to TrainingSpot.Position + 0.15")
Runner.assertEq(standPlot1._standModelChildren[1]:FindFirstChild("OldPrompt"), nil, "Stripped ProximityPrompt from cloned stand")
Runner.assertEq(standPlot1._standModelChildren[1]:FindFirstChild("OldScript"), nil, "Stripped Script from cloned stand")
local woodPart = standPlot1._standModelChildren[1]:FindFirstChild("Wood", true)
local barMainPart = standPlot1._standModelChildren[1]:FindFirstChild("Main", true)
Runner.assertEq(woodPart.Anchored, true, "Anchored stand frame BasePart")
Runner.assertEq(woodPart.CanCollide, true, "Stand frame BasePart CanCollide = true")
Runner.assertEq(barMainPart.Anchored, true, "Anchored stand bar BasePart")
Runner.assertEq(barMainPart.CanCollide, false, "Stand bar BasePart CanCollide = false")

Runner.assertEq(standPlot1._curSlotsLbl.Text, "8", "PlotUpgradeGui CurSlots shows 8")
Runner.assertEq(standPlot1._nextSlotsLbl.Text, "10", "PlotUpgradeGui NextSlots shows 10")
Runner.assertEq(standPlot1._nextSlotsLbl.Visible, true, "PlotUpgradeGui NextSlots visible")
Runner.assertEq(standPlot1._arrowLbl.Visible, true, "PlotUpgradeGui ArrowLabel visible")
Runner.assertEq(standPlot1._signPriceLbl.Text, "▲ $5K", "PlotUpgradeGui PriceText shows ▲ $5K")
Runner.assertEq(standPlot1._bbPrice.Text, "$50", "PriceBillboard Price shows $50")
Runner.assertEq(standPlot1._bbXp.Text, "+2 XP / rep", "PriceBillboard Xp shows +2 XP / rep")

-- Upgrade stand and fence + RefreshPlayer
standData.OwnedBar = 2
standData.FenceLevel = 1
standPlotSvc.RefreshPlayer(standPlr)
Runner.assertEq(standPlot1._attrs.OwnedBar, 2, "RefreshPlayer updates OwnedBar attribute to 2")
Runner.assertEq(standPlot1._attrs.FenceLevel, 1, "RefreshPlayer updates FenceLevel attribute to 1")
Runner.assertEq(#standPlot1._standModelChildren, 1, "StandModel swaps cleanly without duplicating children")
Runner.assertEq(standPlot1._standModelChildren[1].Name, "2", "StandModel swapped to PullUpStands['2']")
local singleBarPart = standPlot1._standModelChildren[1]:FindFirstChild("Bar", true)
Runner.assertEq(singleBarPart.CanCollide, false, "Single-part Bar BasePart CanCollide = false")
Runner.assertEq(standPlot1._curSlotsLbl.Text, "10", "PlotUpgradeGui CurSlots updated to 10")
Runner.assertEq(standPlot1._nextSlotsLbl.Text, "12", "PlotUpgradeGui NextSlots updated to 12")
Runner.assertEq(standPlot1._signPriceLbl.Text, "▲ $250K", "PlotUpgradeGui PriceText updated to ▲ $250K")
Runner.assertEq(standPlot1._bbPrice.Text, "$2K", "PriceBillboard Price updated to $2K")
Runner.assertEq(standPlot1._bbXp.Text, "+4 XP / rep", "PriceBillboard Xp updated to +4 XP / rep")

-- Max level and max stand formatting
local StandsConfig = req(configFolder.StandsConfig)
local FenceConfig = req(configFolder.FenceConfig)
standData.OwnedBar = StandsConfig.Count()
standData.FenceLevel = FenceConfig.MaxLevel()
standPlotSvc.RefreshPlayer(standPlr)
Runner.assertEq(standPlot1._curSlotsLbl.Text, "16", "Max fence CurSlots shows 16")
Runner.assertEq(standPlot1._nextSlotsLbl.Text, "MAX", "Max fence NextSlots shows MAX")
Runner.assertEq(standPlot1._nextSlotsLbl.Visible, false, "Max fence hides NextSlots")
Runner.assertEq(standPlot1._arrowLbl.Visible, false, "Max fence hides ArrowLabel")
Runner.assertEq(standPlot1._signPriceLbl.Text, "MAXED", "Max fence PriceText shows MAXED")
Runner.assertEq(standPlot1._bbPrice.Text, "MAX", "Max stand Price shows MAX")
Runner.assertEq(standPlot1._bbXp.Text, "MAX STAND", "Max stand Xp shows MAX STAND")

-- ReleasePlot clears StandModel and resets attributes
standPlotSvc.ReleasePlot(standPlr)
Runner.assertEq(#standPlot1._standModelChildren, 0, "ReleasePlot clears StandModel children")
Runner.assertEq(standPlot1._visualLines[1].Transparency, 1, "ReleasePlot hides TrainingSpot.Visual Line 1")
Runner.assertEq(standPlot1._visualLines[2].Transparency, 1, "ReleasePlot hides TrainingSpot.Visual Line 2")
Runner.assertEq(standPlot1._attrs.OwnerUserId, 0, "ReleasePlot resets OwnerUserId to 0")
Runner.assertEq(standPlot1._attrs.OwnedBar, 1, "ReleasePlot resets OwnedBar to 1")
Runner.assertEq(standPlot1._attrs.FenceLevel, 0, "ReleasePlot resets FenceLevel to 0")

pullUpStandsFolder._children = {}

-- Task 4: RollService Lucky Throws, stats, SetOnRollFinished, and oneIn
local rollStatsPlr = { UserId = 1201, Name = "LuckyRoller", DisplayName = "Lucky Roller" }
local rollStatsData = PlayerDataService.LoadPlayer(rollStatsPlr)
rollStatsData.LuckyThrows = { x10 = 1, x50 = 1 }

local rollFinishedCalls: { { player: any, pet: any } } = {}
RollService.SetOnRollFinished(function(p: any, pet: any)
	table.insert(rollFinishedCalls, { player = p, pet = pet })
end)

local r50 = RollService.StartRoll(rollStatsPlr, 0.9)
Runner.assertEq(r50.ok, true, "Lucky throw x50 roll starts")
Runner.assertEq(r50.luckyThrowTier, "x50", "StartRoll consumes x50 LuckyThrow before x10")
Runner.assertEq(rollStatsData.LuckyThrows.x50, 0, "LuckyThrows.x50 decremented to 0")
Runner.assertEq(rollStatsData.LuckyThrows.x10, 1, "LuckyThrows.x10 preserved when x50 consumed")
Runner.assertTrue(typeof(r50.pet.oneIn) == "number" and r50.pet.oneIn >= 1, "petRecord includes oneIn >= 1")
local f50 = RollService.FinishRoll(rollStatsPlr, r50.rollId)
Runner.assertEq(f50.ok, true, "Lucky throw x50 roll finishes")
realTask.wait(0.05)
Runner.assertEq(#rollFinishedCalls, 1, "SetOnRollFinished callback invoked after FinishRoll")
Runner.assertEq(rollFinishedCalls[1].player, rollStatsPlr, "SetOnRollFinished receives player")
Runner.assertEq(rollFinishedCalls[1].pet.uid, r50.pet.uid, "SetOnRollFinished receives pet record")
Runner.assertEq(rollStatsData.TotalEggsRolled, 1, "TotalEggsRolled incremented to 1")
Runner.assertEq(rollStatsData.DiscoveredPets[r50.pet.petId], true, "DiscoveredPets marks rolled petId")
Runner.assertEq(rollStatsData.BestLuckOneIn, r50.pet.oneIn, "BestLuckOneIn updated to rolled oneIn")
Runner.assertEq(rollStatsData.BestLuckPetName, r50.pet.name, "BestLuckPetName updated to rolled pet name")

local r10 = RollService.StartRoll(rollStatsPlr, 0.8)
Runner.assertEq(r10.ok, true, "Lucky throw x10 roll starts")
Runner.assertEq(r10.luckyThrowTier, "x10", "StartRoll consumes x10 LuckyThrow next")
Runner.assertEq(rollStatsData.LuckyThrows.x10, 0, "LuckyThrows.x10 decremented to 0")
local f10 = RollService.FinishRoll(rollStatsPlr, r10.rollId)
Runner.assertEq(f10.ok, true, "Lucky throw x10 roll finishes")
Runner.assertEq(rollStatsData.TotalEggsRolled, 2, "TotalEggsRolled incremented to 2")
Runner.assertEq(rollStatsData.DiscoveredPets[r10.pet.petId], true, "DiscoveredPets marks second rolled petId")

-- Verify BestLuckOneIn does not regress on lower oneIn roll
rollStatsData.BestLuckOneIn = 1000000
rollStatsData.BestLuckPetName = "MythicLegend"
local rNormal = RollService.StartRoll(rollStatsPlr, 0.5)
Runner.assertEq(rNormal.ok, true, "Normal roll without LuckyThrows starts")
Runner.assertEq(rNormal.luckyThrowTier, nil, "luckyThrowTier is nil when no LuckyThrows left")
Runner.assertEq(RollService.FinishRoll(rollStatsPlr, rNormal.rollId).ok, true, "Normal roll finishes")
Runner.assertEq(rollStatsData.TotalEggsRolled, 3, "TotalEggsRolled incremented to 3")
if (rNormal.pet.oneIn or 1) < 1000000 then
	Runner.assertEq(rollStatsData.BestLuckOneIn, 1000000, "BestLuckOneIn preserves higher record")
	Runner.assertEq(rollStatsData.BestLuckPetName, "MythicLegend", "BestLuckPetName preserves higher record")
end
RollService.SetOnRollFinished(nil)
PlayerDataService.UnloadPlayer(rollStatsPlr)

-- RollService luckRolls cap at 250 (e.g. GamepassLuckMult=10 * 2x Luck * 50x LuckyThrow = 1000 -> capped at 250)
local PetRollMod = req(sharedFolder.PetRoll)
local origRollForDistance = PetRollMod.RollForDistance
local capturedLuckRolls = 0
PetRollMod.RollForDistance = function(dist: number, luckRolls: number, rngArg: any, recentArg: any)
	capturedLuckRolls = luckRolls
	return origRollForDistance(dist, luckRolls, rngArg, recentArg)
end
local capPlr = {
	UserId = 1205,
	Name = "CapTester",
	GetAttribute = function(_, attr: string)
		if attr == "GamepassLuckMult" then return 10 end
		return nil
	end,
}
local capData = PlayerDataService.LoadPlayer(capPlr)
capData.ActiveBoosts = {
	LuckMult = 2,
	LuckExpiresAt = os.time() + 120,
	MoneyMult = 1,
	MoneyExpiresAt = 0,
	XpMult = 1,
	XpExpiresAt = 0,
}
capData.LuckyThrows = { x10 = 0, x50 = 1 }
local capRollRes = RollService.StartRoll(capPlr, 0.5)
PetRollMod.RollForDistance = origRollForDistance
Runner.assertEq(capRollRes.ok, true, "StartRoll succeeds with high combined luck")
Runner.assertEq(capturedLuckRolls, 250, "RollService caps luckRolls at 250")
RollService.ClearPlayer(capPlr)
PlayerDataService.UnloadPlayer(capPlr)

-- Task 4: PlotService ComputeBasePlotIncomePerSec, ComputePlotIncomePerSec, SellPet boost, ApplyOfflineEarnings, PlotOwnerBillboard
local boostPlotPlr = {
	UserId = 1202,
	Name = "BoostPlotter",
	DisplayName = "Boost Plotter",
	GetAttribute = function(_, attr: string)
		if attr == "GamepassCashMult" then return 1 end
		return nil
	end,
}
local boostPlotData = standPDS.LoadPlayer(boostPlotPlr)
boostPlotData.PetInventory["pet-b1"] = { petId = "Wolf", name = "Wolf", rarity = "Common", mutation = "None", finalIncome = 10 }
boostPlotData.PetInventory["pet-b2"] = { petId = "Bear", name = "Bear", rarity = "Rare", mutation = "Gold", finalIncome = 5 }

Runner.assertEq(standPlotSvc.AssignPlot(boostPlotPlr), 1, "Assigned Plot_1 to boostPlotPlr")
Runner.assertEq(standPlot1._ownerBillboard.Enabled, true, "AssignPlot enables PlotOwnerBillboard")
Runner.assertEq(standPlot1._ownerNameLbl.Text, "Boost Plotter", "AssignPlot sets OwnerName to DisplayName")
Runner.assertEq(standPlot1._avatarImage.Image, "rbxthumb://type=AvatarHeadShot&id=1202&w=150&h=150", "AssignPlot sets AvatarImage headshot URL")
Runner.assertEq(standPlot1._plotIncomeLbl.Text, "$0/s", "AssignPlot sets initial PlotIncome to $0/s")

Runner.assertEq(standPlotSvc.PlacePet(boostPlotPlr, "pet-b1", 1).ok, true, "Placed pet-b1 on Pad_1")
Runner.assertEq(standPlot1._plotIncomeLbl.Text, "$10/s", "PlacePet updates PlotOwnerBillboard PlotIncome to $10/s")

local nowFixed = 10000
boostPlotData.ActiveBoosts = {
	LuckMult = 1,
	LuckExpiresAt = 0,
	MoneyMult = 2,
	MoneyExpiresAt = nowFixed + 300,
	XpMult = 1,
	XpExpiresAt = 0,
}
Runner.assertEq(standPlotSvc.ComputeBasePlotIncomePerSec(boostPlotPlr, boostPlotData), 10, "ComputeBasePlotIncomePerSec ignores timed 2x Money")
Runner.assertEq(standPlotSvc.ComputePlotIncomePerSec(boostPlotPlr, boostPlotData, nowFixed), 20, "ComputePlotIncomePerSec applies active timed 2x Money")
Runner.assertEq(standPlotSvc.ComputePlotIncomePerSec(boostPlotPlr, boostPlotData, nowFixed + 400), 10, "ComputePlotIncomePerSec drops back to base after expiry")

-- Live timed 2x Money boost in TickIncome updates PlotOwnerBillboard on activation and expiry
local realNow = os.time()
boostPlotData.ActiveBoosts.MoneyMult = 2
boostPlotData.ActiveBoosts.MoneyExpiresAt = realNow + 120
local moneyBoostStart = boostPlotData.Money
standPlotSvc.TickIncome(1.0)
Runner.assertEq(boostPlotData.Money, moneyBoostStart + 20, "TickIncome applies active 2x Money boost ($20/s)")
Runner.assertEq(standPlot1._plotIncomeLbl.Text, "$20/s", "TickIncome updates PlotOwnerBillboard to $20/s when boost active")

boostPlotData.ActiveBoosts.MoneyExpiresAt = realNow - 10
local moneyExpiredStart = boostPlotData.Money
standPlotSvc.TickIncome(1.0)
Runner.assertEq(boostPlotData.Money, moneyExpiredStart + 10, "TickIncome drops to $10/s when timed 2x Money expires")
Runner.assertEq(standPlot1._plotIncomeLbl.Text, "$10/s", "TickIncome updates PlotOwnerBillboard back to $10/s when boost expires")

-- SellPet boosted payout (with active 2x Money boost)
boostPlotData.ActiveBoosts.MoneyExpiresAt = os.time() + 120
local sellBoostStart = boostPlotData.Money
local sellBoostRes = standPlotSvc.SellPet(boostPlotPlr, "pet-b2") -- finalIncome 5 * 20 * 2 = 200
Runner.assertEq(sellBoostRes.ok, true, "SellPet succeeds with active 2x Money boost")
Runner.assertEq(sellBoostRes.earned, 200, "SellPet returns 2x boosted earned value (200)")
Runner.assertEq(boostPlotData.Money, sellBoostStart + 200, "SellPet credits 2x boosted Money")

-- ApplyOfflineEarnings (<60s ignored, normal ignores timed 2x Money, capped at 8h = 28800s, respects gamepass)
boostPlotData.LastLogoutTime = 0
local offZero = standPlotSvc.ApplyOfflineEarnings(boostPlotPlr, 50000)
Runner.assertEq(offZero.amount, 0, "ApplyOfflineEarnings returns 0 when LastLogoutTime == 0")
Runner.assertEq(offZero.seconds, 0, "ApplyOfflineEarnings returns 0 seconds when LastLogoutTime == 0")

boostPlotData.LastLogoutTime = 50000
local offShort = standPlotSvc.ApplyOfflineEarnings(boostPlotPlr, 50059)
Runner.assertEq(offShort.amount, 0, "ApplyOfflineEarnings ignores < 60s elapsed")
Runner.assertEq(offShort.seconds, 0, "ApplyOfflineEarnings returns 0 seconds when < 60s")

-- Active timed 2x Money MUST be ignored by ApplyOfflineEarnings
boostPlotData.ActiveBoosts.MoneyMult = 2
boostPlotData.ActiveBoosts.MoneyExpiresAt = 60000
local offBeforeNorm = boostPlotData.Money
local offNorm = standPlotSvc.ApplyOfflineEarnings(boostPlotPlr, 50120)
Runner.assertEq(offNorm.seconds, 120, "ApplyOfflineEarnings reports 120s elapsed")
Runner.assertEq(offNorm.amount, 1200, "ApplyOfflineEarnings uses base income (ignores timed 2x Money): 10 * 120")
Runner.assertEq(boostPlotData.Money, offBeforeNorm + 1200, "ApplyOfflineEarnings credits Money")

-- Cap at 8 hours (28800s)
local offBeforeCap = boostPlotData.Money
local offCap = standPlotSvc.ApplyOfflineEarnings(boostPlotPlr, 50000 + 12 * 3600)
Runner.assertEq(offCap.seconds, 28800, "ApplyOfflineEarnings caps elapsed at 8h (28800s)")
Runner.assertEq(offCap.amount, 288000, "ApplyOfflineEarnings caps amount at 10 * 28800")
Runner.assertEq(boostPlotData.Money, offBeforeCap + 288000, "ApplyOfflineEarnings credits capped Money")

-- Respects permanent GamepassCashMult
local gpPlotPlr = {
	UserId = 1203,
	Name = "GpPlotter",
	GetAttribute = function(_, attr: string)
		if attr == "GamepassCashMult" then return 2 end
		return nil
	end,
}
local gpData = standPDS.LoadPlayer(gpPlotPlr)
gpData.PetInventory["pet-gp"] = { petId = "Wolf", name = "Wolf", rarity = "Common", mutation = "None", finalIncome = 10 }
gpData.PlacedPets["1"] = "pet-gp"
gpData.LastLogoutTime = 10000
local gpMoneyBefore = gpData.Money
local offGp = standPlotSvc.ApplyOfflineEarnings(gpPlotPlr, 10100)
Runner.assertEq(offGp.seconds, 100, "ApplyOfflineEarnings gamepass test reports 100s")
Runner.assertEq(offGp.amount, 2000, "ApplyOfflineEarnings multiplies base income by GamepassCashMult (10 * 2 * 100)")
Runner.assertEq(gpData.Money, gpMoneyBefore + 2000, "ApplyOfflineEarnings credits gamepass-boosted Money")
standPDS.UnloadPlayer(gpPlotPlr)

-- ReleasePlot disables PlotOwnerBillboard and clears text/image
standPlotSvc.ReleasePlot(boostPlotPlr)
Runner.assertEq(standPlot1._ownerBillboard.Enabled, false, "ReleasePlot disables PlotOwnerBillboard")
Runner.assertEq(standPlot1._ownerNameLbl.Text, "", "ReleasePlot clears PlotOwnerBillboard OwnerName")
Runner.assertEq(standPlot1._plotIncomeLbl.Text, "$0/s", "ReleasePlot resets PlotOwnerBillboard PlotIncome to $0/s")
Runner.assertEq(standPlot1._avatarImage.Image, "", "ReleasePlot clears PlotOwnerBillboard AvatarImage")
standPDS.UnloadPlayer(boostPlotPlr)

-- NextRollSizeSteps (from TITANIC code) guarantees >=6 steps on next egg roll and clears after consumption
local titanicPlr: any = { UserId = 4567, Name = "TitanicTester", SetAttribute = function() end }
local titanicData = PlayerDataService.LoadPlayer(titanicPlr)
titanicData.NextRollSizeSteps = 6
local tRoll = RollService.StartRoll(titanicPlr, 0.8)
Runner.assertTrue(tRoll.ok, "TITANIC-queued egg roll succeeds")
Runner.assertTrue((tRoll.pet.sizeSteps or 0) >= 6, "Rolled egg pet reaches at least 6 size steps (TITANIC)")
Runner.assertTrue(typeof(tRoll.pet.sizeTitle) == "string" and tRoll.pet.sizeTitle ~= "", "Rolled egg pet receives size title")
Runner.assertEq(titanicData.NextRollSizeSteps, 0, "NextRollSizeSteps is consumed after one roll")
RollService.FinishRoll(titanicPlr, tRoll.rollId)
PlayerDataService.UnloadPlayer(titanicPlr)

print("ALL ROLL AND PLOT TESTS PASSED")
