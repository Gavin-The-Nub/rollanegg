--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local AurasConfig = require(Config:WaitForChild("AurasConfig"))
local TrailsConfig = require(Config:WaitForChild("TrailsConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))

local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))
local ShopService = require(script.Parent:WaitForChild("ShopService"))
local TrainingService = require(script.Parent:WaitForChild("TrainingService"))
local RollService = require(script.Parent:WaitForChild("RollService"))
local PlotService = require(script.Parent:WaitForChild("PlotService"))
local RewardService = require(script.Parent:WaitForChild("RewardService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))
local SettingsService = require(script.Parent:WaitForChild("SettingsService"))
local GuardianService = require(script.Parent:WaitForChild("GuardianService"))

ShopService.Init(PlayerDataService)
TrainingService.Init(PlayerDataService)
RollService.Init(PlayerDataService, GuardianService)
PlotService.Init(PlayerDataService)
RewardService.Init(PlayerDataService, PlotService.ComputeBasePlotIncomePerSec)
LeaderboardService.Init(PlayerDataService)
GuardianService.Init(PlayerDataService)

local function applyPlayerAura(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	local data = PlayerDataService.GetData(player)
	local auraId = if data and typeof(data.EquippedAura) == "string" then data.EquippedAura else GameConfig.DefaultAuraId
	local auraCfg = AurasConfig.Get(auraId)

	local oldEmitter = hrp:FindFirstChild("PlayerEquippedAura")
	if oldEmitter then
		oldEmitter:Destroy()
	end
	local oldLight = hrp:FindFirstChild("PlayerEquippedAuraLight")
	if oldLight then
		oldLight:Destroy()
	end
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:GetAttribute("IsEquippedAuraEffect") then
			desc:Destroy()
		end
	end

	local aurasFolder = ReplicatedStorage:FindFirstChild("Auras")
	local vfxFolder = ReplicatedStorage:FindFirstChild("VFX")
	local auraModel: Instance? = nil
	if typeof(auraCfg.Model) == "string" then
		if aurasFolder then
			auraModel = aurasFolder:FindFirstChild(auraCfg.Model)
		end
		if not auraModel and vfxFolder then
			auraModel = vfxFolder:FindFirstChild(auraCfg.Model)
		end
	end

	if auraModel then
		local attachedCount = 0
		local attRemap: { [Attachment]: Attachment } = {}
		for _, part in ipairs(auraModel:GetDescendants()) do
			if part:IsA("BasePart") then
				local cleanName = string.gsub(part.Name, "EffectCarrier$", "")
				local targetPart = char:FindFirstChild(cleanName) or char:FindFirstChild(part.Name)
				local host: BasePart = if targetPart and targetPart:IsA("BasePart") then targetPart else hrp
				for _, child in ipairs(part:GetChildren()) do
					if child:IsA("ParticleEmitter") or child:IsA("PointLight") or child:IsA("SpotLight") or child:IsA("Attachment") then
						local clone = child:Clone()
						clone:SetAttribute("IsEquippedAuraEffect", true)
						clone.Parent = host
						if child:IsA("Attachment") and clone:IsA("Attachment") then
							attRemap[child] = clone
						end
						attachedCount += 1
					end
				end
			end
		end
		for _, desc in ipairs(auraModel:GetDescendants()) do
			if desc:IsA("Beam") or desc:IsA("Trail") then
				local a0 = (desc :: any).Attachment0
				local a1 = (desc :: any).Attachment1
				local new0 = if a0 then attRemap[a0] else nil
				local new1 = if a1 then attRemap[a1] else nil
				if new0 and new1 then
					local clone = desc:Clone()
					;(clone :: any).Attachment0 = new0
					;(clone :: any).Attachment1 = new1
					clone:SetAttribute("IsEquippedAuraEffect", true)
					clone.Parent = hrp
					attachedCount += 1
				end
			end
		end
		if attachedCount > 0 then
			return
		end
	end

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "PlayerEquippedAura"
	emitter.Color = ColorSequence.new(auraCfg.ColorA, auraCfg.ColorB)
	emitter.LightEmission = auraCfg.LightEmission
	emitter.LightInfluence = 0
	emitter.Rate = 18 + math.floor(auraCfg.Order * 1.2)
	emitter.Lifetime = NumberRange.new(0.8, 1.35)
	emitter.Speed = NumberRange.new(2.2, 4.5)
	emitter.SpreadAngle = Vector2.new(25, 25)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.7, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = hrp

	local light = Instance.new("PointLight")
	light.Name = "PlayerEquippedAuraLight"
	light.Color = auraCfg.ColorA
	light.Brightness = 0.7 + auraCfg.LightEmission * 1.2
	light.Range = 10 + auraCfg.Order * 0.25
	light.Parent = hrp
end

local function applyPlayerTrail(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	local old = hrp:FindFirstChild("PlayerEquippedTrail")
	if old then
		old:Destroy()
	end
	local data = PlayerDataService.GetData(player)
	local trailId = if data and typeof(data.EquippedTrail) == "string" then data.EquippedTrail else ""
	if trailId == "" then
		return
	end
	local trailCfg = TrailsConfig.Get(trailId)
	if not trailCfg then
		return
	end

	local a0 = hrp:FindFirstChild("PlayerTrailA0")
	if not a0 then
		local att0 = Instance.new("Attachment")
		att0.Name = "PlayerTrailA0"
		att0.Position = Vector3.new(0, 1.4, 0)
		att0.Parent = hrp
		a0 = att0
	end
	local a1 = hrp:FindFirstChild("PlayerTrailA1")
	if not a1 then
		local att1 = Instance.new("Attachment")
		att1.Name = "PlayerTrailA1"
		att1.Position = Vector3.new(0, -1.4, 0)
		att1.Parent = hrp
		a1 = att1
	end

	local tr = Instance.new("Trail")
	tr.Name = "PlayerEquippedTrail"
	tr.Attachment0 = a0 :: Attachment
	tr.Attachment1 = a1 :: Attachment
	tr.Color = ColorSequence.new(trailCfg.ColorA, trailCfg.ColorB)
	tr.LightEmission = trailCfg.LightEmission
	tr.Lifetime = trailCfg.Lifetime
	tr.MinLength = 0.1
	tr.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	tr.WidthScale = NumberSequence.new(1, 0)
	tr.Parent = hrp
end

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local DEFAULT_RF_COOLDOWN = 0.15
local remoteCooldowns: { [number]: { [string]: number } } = {}

local function getOrCreateRE(name: string): RemoteEvent
	local re: any = if typeof((Remotes :: any).FindFirstChild) == "function"
		then (Remotes :: any):FindFirstChild(name)
		else Remotes:WaitForChild(name)
	if not re then
		local created = Instance.new("RemoteEvent")
		created.Name = name
		created.Parent = Remotes
		re = created
	end
	return re :: RemoteEvent
end

local function bindRF(name: string, fn: (Player, ...any) -> any, cooldownSec: number?)
	local cooldown = if cooldownSec ~= nil then cooldownSec else DEFAULT_RF_COOLDOWN
	local rf: any = if typeof((Remotes :: any).FindFirstChild) == "function"
		then (Remotes :: any):FindFirstChild(name)
		else Remotes:WaitForChild(name)
	if not rf then
		local created = Instance.new("RemoteFunction")
		created.Name = name
		created.Parent = Remotes
		rf = created
	end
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

local rewardsSyncEvent = getOrCreateRE("Rewards_Sync")
local function syncRewards(player: Player)
	local state = RewardService.GetRewardState(player)
	if state and typeof((rewardsSyncEvent :: any).FireClient) == "function" then
		rewardsSyncEvent:FireClient(player, state)
	end
end

SettingsService.Init(PlayerDataService, function(player: Player)
	syncRewards(player)
end)

MonetizationService.Init(PlayerDataService, {
	OnProductGranted = function(player: Player, _spec: any)
		syncRewards(player)
		PlotService.RefreshOwnerBillboard(player)
	end,
	OnPassUpdated = function(player: Player)
		PlotService.RefreshOwnerBillboard(player)
	end,
})
MonetizationService.BindMarketplace()

-- TrainingService enforces GameConfig.TrainCooldown internally; require active training state
bindRF("Train_Rep", function(player)
	if not TrainingService.IsTraining(player) then
		return { ok = false, error = "Not currently training" }
	end
	return TrainingService.TrainRep(player)
end, 0)

local trainingBonusEvent = getOrCreateRE("Training_Bonus")
TrainingService.SetBonusEmitter(function(player: Player, bonusId: number, expiresAt: number)
	trainingBonusEvent:FireClient(player, bonusId, expiresAt)
end)

bindRF("Training_TapBonus", function(player, bonusId)
	return TrainingService.ClaimTapBonus(player, bonusId)
end, 0.05)

bindRF("Roll_Start", function(player, meterOrEgg, reqPower)
	local res = RollService.StartRoll(player, meterOrEgg, reqPower)
	if res and res.ok and res.luckyThrowTier ~= nil then
		syncRewards(player)
	end
	return res
end, 0.2)

bindRF("Roll_Finish", function(player, rollId)
	return RollService.FinishRoll(player, rollId)
end)

bindRF("Roll_ResolveGuardianClash", function(player, rollId, turns)
	return RollService.ResolveClash(player, rollId, turns)
end)

bindRF("Shop_BuyEgg", function(player, eggId, qty)
	return ShopService.BuyEgg(player, eggId, qty)
end)

bindRF("Shop_BuyAura", function(player, auraId)
	local res = ShopService.BuyAura(player, auraId)
	if res.ok then
		applyPlayerAura(player)
	end
	return res
end)

bindRF("Shop_EquipAura", function(player, auraId)
	local res = ShopService.EquipAura(player, auraId)
	if res.ok then
		applyPlayerAura(player)
	end
	return res
end)

bindRF("Guardian_EquipSurfBuddy", function(player, areaKey)
	return GuardianService.EquipSurfBuddy(player, areaKey)
end)

bindRF("Guardian_UnequipSurfBuddy", function(player, areaKey)
	return GuardianService.UnequipSurfBuddy(player, areaKey)
end)

bindRF("Index_EquipTrail", function(player, trailId)
	local res = ShopService.EquipIndexTrail(player, trailId)
	if res.ok then
		applyPlayerTrail(player)
	end
	return res
end)

bindRF("Player_SetThrowPower", function(player, requestedPower)
	return ShopService.SetThrowPower(player, requestedPower)
end)

bindRF("Shop_BuyStand", function(player, standIdx)
	local res = ShopService.BuyStand(player, standIdx)
	if res.ok then
		PlotService.RefreshPlayer(player)
	end
	return res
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

bindRF("Plot_SellAll", function(player)
	return PlotService.SellAllBackpack(player)
end, 0.5)

bindRF("Plot_EquipBest", function(player)
	return PlotService.EquipBest(player)
end, 0.5)

bindRF("Plot_UpgradeFence", function(player)
	local res = ShopService.UpgradeFence(player)
	if res.ok then
		PlotService.RefreshPlayer(player)
	end
	return res
end)

bindRF("Plot_UpgradeStand", function(player)
	local res = ShopService.UpgradeStand(player)
	if res.ok then
		PlotService.RefreshPlayer(player)
	end
	return res
end)

bindRF("Rewards_GetState", function(player)
	return RewardService.GetRewardState(player)
end)

bindRF("Rewards_ClaimGift", function(player, slotIndex)
	local res = RewardService.ClaimFreeGift(player, slotIndex)
	if res and res.ok and typeof((rewardsSyncEvent :: any).FireClient) == "function" then
		rewardsSyncEvent:FireClient(player, res.state or RewardService.GetRewardState(player))
	end
	return res
end)

bindRF("Rewards_ClaimDaily", function(player)
	local res = RewardService.ClaimDailyReward(player)
	if res and res.ok and typeof((rewardsSyncEvent :: any).FireClient) == "function" then
		rewardsSyncEvent:FireClient(player, res.state or RewardService.GetRewardState(player))
	end
	return res
end)

bindRF("Settings_Update", function(player, patch)
	return SettingsService.UpdateSettings(player, patch)
end)

bindRF("Settings_RedeemCode", function(player, rawCode)
	return SettingsService.RedeemCode(player, rawCode)
end)

RollService.SetOnRollFinished(function(player: Player, _pet: any, isNewBestLuck: boolean)
	if isNewBestLuck == true then
		task.spawn(LeaderboardService.UpdatePlayerScores, player, true)
	end
	syncRewards(player)
end)

local trainSetStateEvent = getOrCreateRE("Train_SetState")
local lastTrainToggleByUser: { [number]: number } = {}
trainSetStateEvent.OnServerEvent:Connect(function(player: Player, active: any)
	if not player or not player:IsDescendantOf(game) then
		return
	end
	if typeof(active) ~= "boolean" then
		return
	end
	local now = tick()
	local prev = lastTrainToggleByUser[player.UserId]
	if prev ~= nil and (now - prev) < 0.1 then
		return
	end
	lastTrainToggleByUser[player.UserId] = now
	if active then
		local plotIdx = PlotService.GetPlotIndex(player)
		if not plotIdx then
			return
		end
		local char = player.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		local plots = Workspace:FindFirstChild("Plots")
		local plot = if plots then plots:FindFirstChild("Plot_" .. tostring(plotIdx)) else nil
		local trainingArea = if plot then plot:FindFirstChild("TrainingArea") else nil
		local spot = if trainingArea then trainingArea:FindFirstChild("TrainingSpot") :: BasePart? else nil
		if hrp and spot and (hrp.Position - spot.Position).Magnitude > 32 then
			return
		end
	end
	TrainingService.SetTrainingState(player, active)
end)

local function spawnAtSummit(player: Player, character: Model)
	local hrp = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = SettingsService.GetWalkSpeed(player)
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
				applyPlayerAura(player)
				applyPlayerTrail(player)
				return
			end
		end
		if spawnPad then
			hrp.CFrame = spawnPad.CFrame + Vector3.new(0, 4, 0)
		end
	end
	applyPlayerAura(player)
	applyPlayerTrail(player)
end

local activeBoostMaskByUser: { [number]: number } = {}

local function onPlayerAdded(player: Player)
	PlayerDataService.LoadPlayer(player)
	if not player:IsDescendantOf(game) then
		PlayerDataService.DiscardPlayer(player)
		return
	end
	if typeof((player :: any).GetAttribute) == "function" and player:GetAttribute("DataLoadFailed") == true then
		PlayerDataService.NotifyPlayer(
			player,
			"Warning: Could not load saved data! Progress this session will not overwrite your save.",
			Color3.fromRGB(255, 195, 70)
		)
	end
	local offline = PlotService.ApplyOfflineEarnings(player)
	local plotIdx = PlotService.AssignPlot(player)
	player:SetAttribute("PlotIndex", plotIdx or 0)
	task.spawn(MonetizationService.SyncGamePasses, player)
	RewardService.OnPlayerJoined(player, offline.amount, offline.seconds)
	PlayerDataService.SyncPlayer(player)
	syncRewards(player)
	if offline.amount > 0 then
		PlayerDataService.NotifyPlayer(
			player,
			("Welcome back! Your plot earned $%s while away!"):format(NumberFormat.Format(offline.amount)),
			Color3.fromRGB(120, 245, 130)
		)
	end
	task.spawn(LeaderboardService.UpdatePlayerScores, player, true)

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
	lastTrainToggleByUser[player.UserId] = nil
	activeBoostMaskByUser[player.UserId] = nil
	RollService.ClearPlayer(player)
	TrainingService.ClearPlayer(player)
	RewardService.ClearPlayer(player)
	PlotService.ReleasePlot(player)
	task.spawn(LeaderboardService.UpdatePlayerScores, player, true)
	LeaderboardService.ClearPlayer(player)
	PlayerDataService.UnloadPlayer(player)
end)

game:BindToClose(function()
	for _, p in ipairs(Players:GetPlayers()) do
		RollService.ClearPlayer(p)
		RewardService.ClearPlayer(p)
	end
	PlayerDataService.SaveAllAndWait(25)
end)

task.spawn(LeaderboardService.RefreshBoards)

-- Passive income tick + periodic sync, autosave, and leaderboard refresh
task.spawn(function()
	local elapsedAutoSave = 0
	local elapsedLeaderboard = 0
	local lastTick = os.clock()
	local lbInterval = GameConfig.LeaderboardRefreshInterval or 60
	while true do
		task.wait(GameConfig.PlotTickInterval)
		local now = os.clock()
		local dt = now - lastTick
		lastTick = now
		local nowEpoch = os.time()
		PlotService.TickIncome(dt)
		for _, p in ipairs(Players:GetPlayers()) do
			local pData = PlayerDataService.GetData(p)
			if pData and typeof(pData.ActiveBoosts) == "table" then
				local ab = pData.ActiveBoosts
				local mask = (if (ab.LuckExpiresAt or 0) > nowEpoch then 1 else 0)
					+ (if (ab.MoneyExpiresAt or 0) > nowEpoch then 2 else 0)
					+ (if (ab.XpExpiresAt or 0) > nowEpoch then 4 else 0)
				local prevMask = activeBoostMaskByUser[p.UserId]
				if prevMask ~= nil and bit32.band(prevMask, bit32.bnot(mask)) ~= 0 then
					PlotService.RefreshOwnerBillboard(p)
					syncRewards(p)
				end
				activeBoostMaskByUser[p.UserId] = mask
			end
			PlayerDataService.SyncPlayer(p)
		end
		elapsedAutoSave += dt
		if elapsedAutoSave >= GameConfig.AutoSaveInterval then
			elapsedAutoSave = 0
			for _, p in ipairs(Players:GetPlayers()) do
				task.spawn(PlayerDataService.SavePlayer, p)
			end
		end
		elapsedLeaderboard += dt
		if elapsedLeaderboard >= lbInterval then
			elapsedLeaderboard = 0
			task.spawn(function()
				for _, p in ipairs(Players:GetPlayers()) do
					LeaderboardService.UpdatePlayerScores(p, true)
				end
				LeaderboardService.RefreshBoards()
			end)
		end
	end
end)
