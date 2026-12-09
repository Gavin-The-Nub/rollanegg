--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local GameConfig = require(Config:WaitForChild("GameConfig"))

local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))
local ShopService = require(script.Parent:WaitForChild("ShopService"))
local TrainingService = require(script.Parent:WaitForChild("TrainingService"))
local RollService = require(script.Parent:WaitForChild("RollService"))
local PlotService = require(script.Parent:WaitForChild("PlotService"))

ShopService.Init(PlayerDataService)
TrainingService.Init(PlayerDataService)
RollService.Init(PlayerDataService)
PlotService.Init(PlayerDataService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local DEFAULT_RF_COOLDOWN = 0.15
local remoteCooldowns: { [number]: { [string]: number } } = {}

local function bindRF(name: string, fn: (Player, ...any) -> any, cooldownSec: number?)
	local cooldown = if cooldownSec ~= nil then cooldownSec else DEFAULT_RF_COOLDOWN
	local rf = Remotes:WaitForChild(name) :: RemoteFunction
	rf.OnServerInvoke = function(player: Player, ...: any)
		if not player or not player:IsDescendantOf(game) then
			return { ok = false, error = "Invalid player" }
		end
		if cooldown > 0 then
			local now = tick()
			local perPlayer = remoteCooldowns[player.UserId]
			if not perPlayer then
				perPlayer = {}
				remoteCooldowns[player.UserId] = perPlayer
			end
			local prev = perPlayer[name]
			if prev ~= nil and (now - prev) < cooldown then
				return { ok = false, error = "Too many requests" }
			end
			perPlayer[name] = now
		end
		local ok, res = pcall(fn, player, ...)
		if not ok then
			warn(("[Remote %s error for %s]: %s"):format(name, player.Name, tostring(res)))
			return { ok = false, error = "Server error" }
		end
		return res
	end
end

-- TrainingService enforces GameConfig.TrainCooldown internally
bindRF("Train_Rep", function(player)
	return TrainingService.TrainRep(player)
end, 0)

bindRF("Roll_Start", function(player, eggId, meter)
	return RollService.StartRoll(player, eggId, meter)
end)

bindRF("Roll_Finish", function(player, rollId)
	return RollService.FinishRoll(player, rollId)
end)

bindRF("Shop_BuyEgg", function(player, eggId, qty)
	return ShopService.BuyEgg(player, eggId, qty)
end)

bindRF("Shop_BuyStand", function(player, standIdx)
	return ShopService.BuyStand(player, standIdx)
end)

bindRF("Plot_PlacePet", function(player, petUid, padIdx)
	return PlotService.PlacePet(player, petUid, padIdx)
end)

bindRF("Plot_PickUpPet", function(player, padIdx)
	return PlotService.PickUpPet(player, padIdx)
end)

bindRF("Plot_SellPet", function(player, petUid)
	return PlotService.SellPet(player, petUid)
end)

bindRF("Plot_EquipBest", function(player)
	return PlotService.EquipBest(player)
end)

bindRF("Plot_UpgradeFence", function(player)
	local res = ShopService.UpgradeFence(player)
	if res.ok then
		PlotService.RefreshPlayer(player)
	end
	return res
end)

bindRF("Plot_ClaimIncome", function(player)
	return PlotService.ClaimIncome(player)
end)

local function spawnAtSummit(player: Player, character: Model)
	local hrp = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = GameConfig.WalkSpeed
	end
	if hrp then
		local plotIdx = PlotService.GetPlotIndex(player)
		local spawnPad = Workspace:FindFirstChild("SummitSpawn") :: BasePart?
		if plotIdx then
			local plots = Workspace:FindFirstChild("Plots")
			local plot = if plots then plots:FindFirstChild("Plot_" .. tostring(plotIdx)) else nil
			local plotSpawn = if plot then plot:FindFirstChild("SpawnPoint") :: BasePart? else nil
			if plotSpawn then
				hrp.CFrame = plotSpawn.CFrame + Vector3.new(0, 4, 0)
				return
			end
		end
		if spawnPad then
			hrp.CFrame = spawnPad.CFrame + Vector3.new(0, 4, 0)
		end
	end
end

local function onPlayerAdded(player: Player)
	PlayerDataService.LoadPlayer(player)
	if not player:IsDescendantOf(game) then
		PlayerDataService.UnloadPlayer(player)
		return
	end
	local plotIdx = PlotService.AssignPlot(player)
	player:SetAttribute("PlotIndex", plotIdx or 0)
	PlayerDataService.SyncPlayer(player)

	player.CharacterAdded:Connect(function(char)
		task.defer(spawnAtSummit, player, char)
	end)
	if player.Character then
		task.defer(spawnAtSummit, player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, p)
end

Players.PlayerRemoving:Connect(function(player)
	remoteCooldowns[player.UserId] = nil
	RollService.ClearPlayer(player)
	TrainingService.ClearPlayer(player)
	PlotService.ReleasePlot(player)
	PlayerDataService.UnloadPlayer(player)
end)

game:BindToClose(function()
	for _, p in ipairs(Players:GetPlayers()) do
		RollService.ClearPlayer(p)
		PlayerDataService.SavePlayer(p)
	end
end)

-- Passive income tick + periodic sync & autosave
task.spawn(function()
	local elapsedAutoSave = 0
	local lastTick = os.clock()
	while true do
		task.wait(GameConfig.PlotTickInterval)
		local now = os.clock()
		local dt = now - lastTick
		lastTick = now
		PlotService.TickIncome(dt)
		for _, p in ipairs(Players:GetPlayers()) do
			PlayerDataService.SyncPlayer(p)
		end
		elapsedAutoSave += dt
		if elapsedAutoSave >= GameConfig.AutoSaveInterval then
			elapsedAutoSave = 0
			for _, p in ipairs(Players:GetPlayers()) do
				task.spawn(PlayerDataService.SavePlayer, p)
			end
		end
	end
end)
