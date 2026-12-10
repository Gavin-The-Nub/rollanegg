# Proximity Auto-Train, Training Visuals & `x2` Tap Bonus Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace `E`-prompt training with automatic walk-in proximity training on each player's plot stand, add the *Throw Food For Animals*-style training HUD (`STOP` + `Level X` XP bar while keeping side buttons and stats visible), free-orbit camera, 3D `+XP`/`LEVEL UP!` popups + sounds, and server-authoritative random `x2` click bonuses (`TapBonus`) with `2x` pull-up speed bursts.

**Architecture:** `TrainingService` tracks active training sessions and schedules/validates random 4–6s `x2` bonus windows (`Training_Bonus` RemoteEvent / `Training_TapBonus` RemoteFunction) synced via `workspace:GetServerTimeNow()`. `ClientState` + `HUDController` support hotbar-only hiding (`SetHotbarVisible`) while `TrainingController` handles circle proximity detection (`justExited` hysteresis), `TrainingGui`-styled XP bar + `STOP` UI, continuous-phase `PullUpAnimMath` animation (`StepPhase`), free-orbit camera, 3D popups, confetti, sounds (`SoundsConfig`), and the purple `x2` tap bonus burst.

**Tech Stack:** Luau (strict), Roblox Studio XML place builder (`build_place.py`), Lune unit/compile tests (`tests/*.luau`), Python place verification (`tests/verify_place.py`).

## Global Constraints

- Do not include literal `"rbxassetid://"` strings in any `src/StarterPlayer/StarterPlayerScripts/Client/*.luau` file (enforced by `tests/test_client_compile.luau`); place all sound/image asset IDs in `src/ReplicatedStorage/Config/*.luau`.
- Remove `TrainPrompt` from `Plot_1..5.TrainingArea.TrainingSpot` in `build_place.py` and `PlotController.luau`.
- Keep `GameConfig.TrainCooldown = 0.45` intact alongside `GameConfig.Training` (`RepInterval = 0.5`, `TapBonus` delays `4..6s`, lifetime `5s`, `ExtraReps = 1`).
- Run all Lune tests with `PATH="$HOME/.rokit/bin:$PATH"` and `python3 tests/verify_place.py` after `python3 build_place.py`.

---

### Task 1: Configs, Training Sounds & Place Remotes / Prompt Removal

**Files:**
- Modify: `src/ReplicatedStorage/Config/GameConfig.luau:1-55`
- Create: `src/ReplicatedStorage/Config/SoundsConfig.luau`
- Modify: `build_place.py:1150-1158,1338-1350`
- Modify: `tests/test_configs.luau:7-19,47-56`
- Modify: `tests/verify_place.py:165-172,319-331`

**Interfaces:**
- Produces:
  - `GameConfig.Training = { RepInterval: number, KeepHandsOnBar: boolean, TapBonus: { Image: string, MinDelay: number, MaxDelay: number, Lifetime: number, ExtraReps: number, SpreadX: number, SpreadY: number, Size: number, Color: Color3 } }`
  - `SoundsConfig.Get(name: string): { SoundId: string, Volume: number, Pitch: number | { number } }?`
  - Place remotes: `ReplicatedStorage.Remotes.Training_Bonus` (`RemoteEvent`), `ReplicatedStorage.Remotes.Training_TapBonus` (`RemoteFunction`)
  - No `TrainPrompt` in `Workspace.Plots.Plot_1..5`

- [ ] **Step 1: Write the failing config & place tests**

In `tests/test_configs.luau`, add `"SoundsConfig"` to `order` (lines 7-18) and add assertions after line 55:
```lua
-- 0b. Training config & SoundsConfig
Runner.assertEq(cfg.GameConfig.Training.RepInterval, 0.5, "Training.RepInterval is 0.5")
Runner.assertEq(cfg.GameConfig.Training.KeepHandsOnBar, true, "Training.KeepHandsOnBar is true")
Runner.assertEq(cfg.GameConfig.Training.TapBonus.MinDelay, 4, "TapBonus.MinDelay is 4")
Runner.assertEq(cfg.GameConfig.Training.TapBonus.MaxDelay, 6, "TapBonus.MaxDelay is 6")
Runner.assertEq(cfg.GameConfig.Training.TapBonus.Lifetime, 5, "TapBonus.Lifetime is 5")
Runner.assertEq(cfg.GameConfig.Training.TapBonus.ExtraReps, 1, "TapBonus.ExtraReps is 1")
for _, sndName in ipairs({ "CameraWhoosh", "LevelUp", "XpTick", "TapBonusAppear", "TapBonusClaim", "TapBonusBurst", "TapBonusXp" }) do
	local snd = cfg.SoundsConfig.Get(sndName)
	Runner.assertTrue(snd ~= nil and string.find(snd.SoundId, "rbxassetid://", 1, true) == 1, "Missing SoundId for " .. sndName)
end
```

In `tests/verify_place.py`, replace line 169 (`assert find_descendant(training_area, "TrainPrompt") is not None...`) with:
```python
        assert find_descendant(training_area, "TrainPrompt") is None, f"Plot_{i}.TrainingArea.TrainPrompt should be removed"
```
And add `"Training_Bonus"` to the `RemoteEvent` loop (line 319) and `"Training_TapBonus"` to the `RemoteFunction` loop (line 324).

- [ ] **Step 2: Run tests to verify they fail**

Run: `PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_configs.luau`
Expected: FAIL because `SoundsConfig.luau` and `GameConfig.Training` do not exist yet.

- [ ] **Step 3: Add `GameConfig.Training`, create `SoundsConfig.luau`, and update `build_place.py`**

In `src/ReplicatedStorage/Config/GameConfig.luau`, add `Training` right after `TrainCooldown = 0.45,`:
```lua
	Training = {
		RepInterval = 0.5,
		KeepHandsOnBar = true,
		TapBonus = {
			Image = "",
			MinDelay = 4,
			MaxDelay = 6,
			Lifetime = 5,
			ExtraReps = 1,
			SpreadX = 0.2,
			SpreadY = 0.16,
			Size = 0.2,
			Color = Color3.fromRGB(196, 72, 255),
		},
	},
```

Create `src/ReplicatedStorage/Config/SoundsConfig.luau`:
```lua
--!strict
-- Sound library entries extracted from Throw Food For Animals.

export type SoundEntry = {
	SoundId: string,
	Volume: number,
	Pitch: number | { number }?,
}

local SoundsConfig = {}

SoundsConfig.Library = {
	CameraWhoosh = {
		SoundId = "rbxassetid://9126233950",
		Volume = 0.6,
		Pitch = { 0.95, 1.05 },
	},
	LevelUp = {
		SoundId = "rbxassetid://112485797063762",
		Volume = 0.9,
		Pitch = 1,
	},
	XpTick = {
		SoundId = "rbxassetid://140323850218372",
		Volume = 0.25,
		Pitch = { 1.1, 1.3 },
	},
	TapBonusAppear = {
		SoundId = "rbxassetid://113397864512278",
		Volume = 0.4,
		Pitch = { 1.6, 1.8 },
	},
	TapBonusClaim = {
		SoundId = "rbxassetid://96102213526905",
		Volume = 0.75,
		Pitch = 1.35,
	},
	TapBonusBurst = {
		SoundId = "rbxassetid://9118614058",
		Volume = 0.6,
		Pitch = { 1.7, 1.9 },
	},
	TapBonusXp = {
		SoundId = "rbxassetid://140323850218372",
		Volume = 0.4,
		Pitch = { 1.55, 1.7 },
	},
} :: { [string]: SoundEntry }

function SoundsConfig.Get(name: string): SoundEntry?
	return SoundsConfig.Library[name]
end

return SoundsConfig
```

In `build_place.py`:
- Remove line 1156 (`training_spot.append(make_prompt("TrainPrompt", "Train", "Training Stand", 12.0))`).
- Update lines 1339–1348 to include `"Training_Bonus"` in RemoteEvents and `"Training_TapBonus"` in RemoteFunctions:
```python
    for ev in ("Data_Sync", "Notify", "Train_SetState", "Training_Bonus"):
        el, _ = make_item("RemoteEvent", ev)
        rem_folder.append(el)
    for fn in (
        "Train_Rep", "Training_TapBonus", "Roll_Start", "Roll_Finish",
        "Shop_BuyEgg", "Shop_BuyTrail", "Shop_EquipTrail", "Shop_BuyStand", "Player_SetThrowPower",
        "Plot_PlacePet", "Plot_PickUpPet", "Plot_SellPet", "Plot_SellAll",
        "Plot_EquipBest", "Plot_UpgradeFence", "Plot_UpgradeStand",
    ):
```

- [ ] **Step 4: Run config tests, rebuild place, and verify place**

Run:
```bash
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_configs.luau
python3 build_place.py
python3 tests/verify_place.py
```
Expected: `ALL CONFIG TESTS PASSED` and `PLACE VERIFICATION PASSED`.

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Config/GameConfig.luau src/ReplicatedStorage/Config/SoundsConfig.luau build_place.py tests/test_configs.luau tests/verify_place.py
git commit -m "feat: add Training config, SoundsConfig, and Training_Bonus remotes; remove TrainPrompt"
```

---

### Task 2: Server-Side `x2` Tap Bonus Logic (`TrainingService` & `ServerMain`)

**Files:**
- Modify: `src/ServerScriptService/TrainingService.luau:1-90`
- Modify: `src/ServerScriptService/ServerMain.server.luau:112-116,193-206`
- Modify: `tests/test_server_core.luau:11-24,342-360`

**Interfaces:**
- Consumes: `GameConfig.Training.TapBonus`, `GameConfig.Training.RepInterval`, `StandsConfig.Get`, `LevelConfig`, `Boosts.GetPlayerXpMultiplier`
- Produces:
  - `TrainingService.SetBonusEmitter(fn: (Player, number, number) -> ())`
  - `TrainingService.SetTimeProvider(fn: () -> number)`
  - `TrainingService.SpawnTapBonusForPlayer(player: Player): { ok: boolean, id: number?, expiresAt: number? }` (usable both by the internal 4–6s scheduler and deterministically by unit tests)
  - `TrainingService.ClaimTapBonus(player: Player, bonusId: any): { ok: boolean, error?: string, extraReps?: number, xpGained?: number, leveledUp?: boolean, newLevel?: number, newXp?: number, start?: number, duration?: number }`
  - `ServerMain`: binds `Training_Bonus:FireClient` emitter and `Training_TapBonus` RemoteFunction.

- [ ] **Step 1: Write the failing server unit tests**

In `tests/test_server_core.luau`, add `"SoundsConfig"` to `configNames` if needed (not required by `TrainingService`) and replace/extend lines 342–359 with tests for `SpawnTapBonusForPlayer` and `ClaimTapBonus`:
```lua
-- TrainingService x2 TapBonus tests
local emittedBonuses: { { player: any, id: number, expiresAt: number } } = {}
local fakeNow = 1000
TrainingService.SetTimeProvider(function()
	return fakeNow
end)
TrainingService.SetBonusEmitter(function(plr, id, expiresAt)
	table.insert(emittedBonuses, { player = plr, id = id, expiresAt = expiresAt })
end)

-- Cannot spawn or claim while not training
TrainingService.SetTrainingState(trainPlr, false)
Runner.assertEq(TrainingService.SpawnTapBonusForPlayer(trainPlr).ok, false, "SpawnTapBonusForPlayer fails when not training")
Runner.assertEq(TrainingService.ClaimTapBonus(trainPlr, 1).ok, false, "ClaimTapBonus fails when not training")

-- Start training, spawn bonus, claim valid bonus
trainData.OwnedBar = 3 -- 4 XP/rep
trainData.Level = 1
trainData.Xp = 0
trainData.EquippedTrail = "StarterTrail"
TrainingService.SetTrainingState(trainPlr, true)
local spawnRes = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(spawnRes.ok, true, "SpawnTapBonusForPlayer succeeds while training")
Runner.assertEq(#emittedBonuses, 1, "Bonus emitter fired once")
Runner.assertEq(emittedBonuses[1].id, spawnRes.id, "Emitted id matches returned id")
Runner.assertNear(emittedBonuses[1].expiresAt, fakeNow + 5, 1e-4, "Bonus expires in Lifetime (5s)")

-- Wrong bonusId rejected
local wrongIdRes = TrainingService.ClaimTapBonus(trainPlr, (spawnRes.id :: number) + 99)
Runner.assertEq(wrongIdRes.ok, false, "Rejects mismatched bonusId")

-- Valid claim grants ExtraReps (1) * XpPerRep (4) = 4 XP and sets DoubleRepAt
local claimRes = TrainingService.ClaimTapBonus(trainPlr, spawnRes.id)
Runner.assertEq(claimRes.ok, true, "ClaimTapBonus succeeds with valid id")
Runner.assertEq(claimRes.extraReps, 1, "Returns ExtraReps = 1")
Runner.assertEq(claimRes.xpGained, 4, "Grants 4 bonus XP for bar 3")
Runner.assertEq(attrState.DoubleRepAt, fakeNow, "Sets DoubleRepAt attribute to server time")

-- Duplicate claim rejected
local dupClaim = TrainingService.ClaimTapBonus(trainPlr, spawnRes.id)
Runner.assertEq(dupClaim.ok, false, "Rejects duplicate claim of same bonusId")

-- Expired bonus rejected
fakeNow = 2000
local expSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(expSpawn.ok, true, "Spawns second bonus")
fakeNow = 2006
local expClaim = TrainingService.ClaimTapBonus(trainPlr, expSpawn.id)
Runner.assertEq(expClaim.ok, false, "Rejects expired bonus claim")

-- Stop training resets DoubleRepAt and invalidates active bonus
local stopSpawn = TrainingService.SpawnTapBonusForPlayer(trainPlr)
Runner.assertEq(stopSpawn.ok, true, "Spawns third bonus")
TrainingService.SetTrainingState(trainPlr, false)
Runner.assertEq(attrState.DoubleRepAt, nil, "Stopping training clears DoubleRepAt")
Runner.assertEq(TrainingService.ClaimTapBonus(trainPlr, stopSpawn.id).ok, false, "Stopping training invalidates pending bonus")

TrainingService.SetTimeProvider(nil)
TrainingService.SetBonusEmitter(nil)
```
Also update the mock `trainPlr` in `tests/test_server_core.luau` (lines 311–317) to support `GetAttribute`:
```lua
local trainPlr: any = {
	UserId = 404,
	Name = "Tester",
	SetAttribute = function(_, k: string, v: any)
		attrState[k] = v
	end,
	GetAttribute = function(_, k: string)
		return attrState[k]
	end,
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_server_core.luau`
Expected: FAIL with attempt to call nil value `SetTimeProvider` / `SpawnTapBonusForPlayer` / `ClaimTapBonus`.

- [ ] **Step 3: Implement `TrainingService.luau` bonus lifecycle and bind in `ServerMain.server.luau`**

Update `src/ServerScriptService/TrainingService.luau`:
```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local Boosts = require(Shared:WaitForChild("Boosts"))

type BonusState = {
	id: number,
	expiresAt: number,
	claimed: boolean,
}

local TrainingService = {}
local playerData: any = nil
local lastTrainTime: { [number]: number } = {}
local trainingActive: { [number]: boolean } = {}
local activeBonuses: { [number]: BonusState } = {}
local bonusTokens: { [number]: number } = {}
local nextBonusId = 0
local bonusEmitter: ((Player, number, number) -> ())? = nil
local customTimeProvider: (() -> number)? = nil

local function getServerNow(): number
	if customTimeProvider then
		return customTimeProvider()
	end
	if Workspace and typeof((Workspace :: any).GetServerTimeNow) == "function" then
		local ok, t = pcall(function()
			return Workspace:GetServerTimeNow()
		end)
		if ok and typeof(t) == "number" then
			return t
		end
	end
	return os.clock()
end

local function grantTrainingXp(player: Player, data: any, reps: number): (number, number, boolean)
	local stand = StandsConfig.Get(data.OwnedBar or 1) or StandsConfig.Get(1)
	local xpMult = Boosts.GetPlayerXpMultiplier(player, data)
	local xpGain = math.max(1, math.floor(stand.XpPerRep * reps * xpMult + 0.5))
	data.Xp += xpGain

	local leveledUp = false
	while data.Level < LevelConfig.MaxLevel do
		local needed = LevelConfig.XpForLevel(data.Level)
		if data.Xp >= needed then
			data.Xp -= needed
			data.Level += 1
			leveledUp = true
		else
			break
		end
	end

	playerData.SyncPlayer(player)
	return xpGain, xpMult, leveledUp
end

local function scheduleNextBonus(player: Player)
	if not bonusEmitter or not player then
		return
	end
	local uid = player.UserId
	if not trainingActive[uid] then
		return
	end
	local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
	if not tapCfg then
		return
	end
	local token = (bonusTokens[uid] or 0) + 1
	bonusTokens[uid] = token
	local minMs = math.floor((tapCfg.MinDelay or 4) * 1000)
	local maxMs = math.max(minMs, math.floor((tapCfg.MaxDelay or 6) * 1000))
	local delaySec = math.random(minMs, maxMs) / 1000
	task.delay(delaySec, function()
		if bonusTokens[uid] ~= token or not trainingActive[uid] then
			return
		end
		local res = TrainingService.SpawnTapBonusForPlayer(player)
		if res.ok then
			local lifetime = tapCfg.Lifetime or 5
			task.delay(lifetime + 0.1, function()
				if bonusTokens[uid] ~= token or not trainingActive[uid] then
					return
				end
				local cur = activeBonuses[uid]
				if cur and cur.id == res.id and not cur.claimed then
					activeBonuses[uid] = nil
					scheduleNextBonus(player)
				end
			end)
		end
	end)
end

function TrainingService.Init(dataService: any)
	playerData = dataService
end

function TrainingService.SetBonusEmitter(fn: ((Player, number, number) -> ())?)
	bonusEmitter = fn
end

function TrainingService.SetTimeProvider(fn: (() -> number)?)
	customTimeProvider = fn
end

function TrainingService.ClearPlayer(player: Player)
	if player then
		local uid = player.UserId
		lastTrainTime[uid] = nil
		trainingActive[uid] = nil
		activeBonuses[uid] = nil
		bonusTokens[uid] = (bonusTokens[uid] or 0) + 1
		if typeof((player :: any).SetAttribute) == "function" then
			player:SetAttribute("IsTraining", false)
			player:SetAttribute("DoubleRepAt", nil)
		end
	end
end

function TrainingService.SetTrainingState(player: Player, active: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if typeof(active) ~= "boolean" then
		return { ok = false, error = "Invalid training state" }
	end
	if not playerData or not playerData.GetData(player) then
		return { ok = false, error = "Profile not loaded" }
	end
	local uid = player.UserId
	trainingActive[uid] = active
	bonusTokens[uid] = (bonusTokens[uid] or 0) + 1
	activeBonuses[uid] = nil
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("IsTraining", active)
		if not active then
			player:SetAttribute("DoubleRepAt", nil)
		end
	end
	if active then
		scheduleNextBonus(player)
	end
	return { ok = true, isTraining = active }
end

function TrainingService.SpawnTapBonusForPlayer(player: Player)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData or not playerData.GetData(player) then
		return { ok = false, error = "Profile not loaded" }
	end
	local uid = player.UserId
	if not trainingActive[uid] then
		return { ok = false, error = "Not training" }
	end
	local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
	local lifetime = if tapCfg then tapCfg.Lifetime else 5
	nextBonusId += 1
	local id = nextBonusId
	local expiresAt = getServerNow() + lifetime
	activeBonuses[uid] = {
		id = id,
		expiresAt = expiresAt,
		claimed = false,
	}
	if bonusEmitter then
		bonusEmitter(player, id, expiresAt)
	end
	return { ok = true, id = id, expiresAt = expiresAt }
end

function TrainingService.ClaimTapBonus(player: Player, bonusId: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(bonusId) ~= "number" or bonusId ~= bonusId then
		return { ok = false, error = "Invalid bonus id" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local uid = player.UserId
	if not trainingActive[uid] then
		return { ok = false, error = "Not training" }
	end
	local bonus = activeBonuses[uid]
	if not bonus or bonus.claimed or bonus.id ~= bonusId then
		return { ok = false, error = "Invalid or already claimed bonus" }
	end
	local now = getServerNow()
	if now > bonus.expiresAt then
		activeBonuses[uid] = nil
		return { ok = false, error = "Bonus expired" }
	end

	bonus.claimed = true
	activeBonuses[uid] = nil

	local trainCfg = GameConfig.Training
	local tapCfg = if trainCfg then trainCfg.TapBonus else nil
	local extraReps = if tapCfg then tapCfg.ExtraReps else 1
	local duration = if trainCfg then trainCfg.RepInterval else 0.5
	local xpGain, xpMult, leveledUp = grantTrainingXp(player, data, extraReps)

	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("DoubleRepAt", now)
	end
	scheduleNextBonus(player)

	return {
		ok = true,
		extraReps = extraReps,
		xpGained = xpGain,
		xpMultiplier = xpMult,
		leveledUp = leveledUp,
		newLevel = data.Level,
		newXp = data.Xp,
		start = now,
		duration = duration,
	}
end

function TrainingService.TrainRep(player: Player)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	local now = tick()
	local prev = lastTrainTime[player.UserId]
	if prev ~= nil and (now - prev) < GameConfig.TrainCooldown then
		return { ok = false, error = "Training too fast" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	lastTrainTime[player.UserId] = now

	local xpGain, xpMult, leveledUp = grantTrainingXp(player, data, 1)
	return {
		ok = true,
		xpGained = xpGain,
		xpMultiplier = xpMult,
		leveledUp = leveledUp,
		newLevel = data.Level,
		newXp = data.Xp,
	}
end

return TrainingService
```

In `src/ServerScriptService/ServerMain.server.luau`, bind `Training_Bonus` and `Training_TapBonus`:
- Right after `local Remotes = ReplicatedStorage:WaitForChild("Remotes")` (line 71) or near line 115:
```lua
local trainingBonusEvent = Remotes:WaitForChild("Training_Bonus") :: RemoteEvent
TrainingService.SetBonusEmitter(function(player: Player, bonusId: number, expiresAt: number)
	trainingBonusEvent:FireClient(player, bonusId, expiresAt)
end)
```
- Right after `bindRF("Train_Rep", ...)`:
```lua
bindRF("Training_TapBonus", function(player, bonusId)
	return TrainingService.ClaimTapBonus(player, bonusId)
end, 0.05)
```

Note: check `tests/test_server_core.luau` line 74–82 (`loadService`): `TrainingService` now calls `game:GetService("Workspace")` (which returns `{}` in `loadService` — safe because `typeof((Workspace :: any).GetServerTimeNow) == "function"` guards it!).

- [ ] **Step 4: Run server core tests**

Run: `PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_server_core.luau`
Expected: `ALL SERVER CORE TESTS PASSED`.

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/TrainingService.luau src/ServerScriptService/ServerMain.server.luau tests/test_server_core.luau
git commit -m "feat: add server-authoritative x2 TapBonus spawning and claiming"
```

---

### Task 3: Hotbar-Only Hiding (`ClientState`, `HUDController`) & `PlotController` Prompt Cleanup

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/ClientState.luau:17-24,62-73`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau:543-550`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau:302-307`
- Modify: `tests/test_client_compile.luau:122-156`

**Interfaces:**
- Produces:
  - `ClientState.HotbarVisible: boolean`
  - `ClientState.SetHotbarVisible(visible: boolean)`
  - `ClientState.OnHotbarVisibilityChanged(fn: (boolean) -> ())`

- [ ] **Step 1: Write the failing tests in `tests/test_client_compile.luau`**

After line 132 in `tests/test_client_compile.luau`:
```lua
local hotbarStates: { boolean } = {}
ClientState.OnHotbarVisibilityChanged(function(vis: boolean)
	table.insert(hotbarStates, vis)
end)
ClientState.SetHotbarVisible(false)
ClientState.SetHotbarVisible(true)
task.wait()
Runner.assertEq(#hotbarStates, 2, "OnHotbarVisibilityChanged fired twice")
Runner.assertEq(hotbarStates[1], false, "SetHotbarVisible(false) recorded")
Runner.assertEq(hotbarStates[2], true, "SetHotbarVisible(true) recorded")
Runner.assertEq(ClientState.HotbarVisible, true, "HotbarVisible restored to true")
```
And in section 6 (after line 155):
```lua
Runner.assertTrue(string.find(plotSrc, "TrainPrompt", 1, true) == nil, "PlotController must not reference TrainPrompt")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_client_compile.luau`
Expected: FAIL because `OnHotbarVisibilityChanged` is nil and `PlotController` still references `TrainPrompt`.

- [ ] **Step 3: Update `ClientState.luau`, `HUDController.luau`, and `PlotController.luau`**

In `src/StarterPlayer/StarterPlayerScripts/Client/ClientState.luau`:
- Add `HotbarVisible = true,` and `HotbarListeners = {} :: { (boolean) -> () },` to `ClientState`.
- Add:
```lua
function ClientState.OnHotbarVisibilityChanged(fn: (boolean) -> ())
	table.insert(ClientState.HotbarListeners, fn)
end

function ClientState.SetHotbarVisible(visible: boolean)
	ClientState.HotbarVisible = visible
	for _, fn in ipairs(ClientState.HotbarListeners) do
		task.spawn(fn, visible)
	end
end
```

In `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau`, right after `hotbar.Parent = hudRoot` (line 549):
```lua
	ClientState.OnHotbarVisibilityChanged(function(visible: boolean)
		hotbar.Visible = visible
	end)
```

In `src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau`, remove lines 302–306 (the `TrainPrompt` lookup & `trainPrompt.Enabled = ...` block inside `applyTrainingAreaVisibilityAndColor`).

- [ ] **Step 4: Run client compile & state tests**

Run: `PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_client_compile.luau`
Expected: `ALL CLIENT COMPILE & STATE TESTS PASSED`.

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/ClientState.luau src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau tests/test_client_compile.luau
git commit -m "feat: add hotbar-only visibility toggle and remove TrainPrompt from PlotController"
```

---

### Task 4: Continuous Phase Pull-Up Animation, Proximity Auto-Train, Training UI, Popups & `x2` Tap Bonus

**Files:**
- Modify: `src/ReplicatedStorage/Shared/PullUpAnimMath.luau:91-100`
- Modify: `tests/test_shared.luau` (append `PullUpAnimMath.StepPhase` test)
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau:1-499`
- Modify: `tests/test_client_compile.luau:143-148`

**Interfaces:**
- Consumes:
  - `GameConfig.Training` (`RepInterval`, `KeepHandsOnBar`, `TapBonus`)
  - `SoundsConfig.Get`
  - `ClientState.SetHotbarVisible`, `ClientState.HudVisible`, `ClientState.Data`, `ClientState.OnChanged`
  - `Remotes.Train_Rep`, `Remotes.Train_SetState`, `Remotes.Training_Bonus`, `Remotes.Training_TapBonus`
  - `UIStyle` (`Colors`, `Font`, `Corner`, `Stroke`, `Gradient`, `Text`, `GlossButton`)
  - `NumberFormat.Format`
- Produces:
  - `PullUpAnimMath.StepPhase(timePos: number, dt: number, repInterval: number?, speedMult: number?): number`

- [ ] **Step 1: Write failing tests in `tests/test_shared.luau` and `tests/test_client_compile.luau`**

In `tests/test_shared.luau`, right after line 244 (`Runner.assertNear(trainCam.Z, ...)`), add:
```lua
local p1 = PullUpAnimMath.StepPhase(0, 0.25, 0.5, 1)
Runner.assertNear(p1, PullUpAnimMath.PULL_UP_LENGTH * 0.5, 1e-4, "StepPhase advances half clip in 0.25s at 1x")
local p2 = PullUpAnimMath.StepPhase(p1, 0.125, 0.5, 2)
Runner.assertNear(p2, 0, 1e-4, "StepPhase at 2x speed finishes second half in 0.125s cleanly")
```

In `tests/test_client_compile.luau` (lines 144–148), add assertions:
```lua
Runner.assertTrue(string.find(trainingSrc, "TrainPrompt", 1, true) == nil, "TrainingController must not reference TrainPrompt")
Runner.assertTrue(string.find(trainingSrc, "Training_Bonus", 1, true) ~= nil, "TrainingController must reference Training_Bonus")
Runner.assertTrue(string.find(trainingSrc, "Training_TapBonus", 1, true) ~= nil, "TrainingController must reference Training_TapBonus")
Runner.assertTrue(string.find(trainingSrc, "SetHotbarVisible", 1, true) ~= nil, "TrainingController must reference SetHotbarVisible")
Runner.assertTrue(string.find(trainingSrc, "TrainingSpot", 1, true) ~= nil, "TrainingController must reference TrainingSpot proximity")
```

- [ ] **Step 2: Run tests to verify they fail**

Run:
```bash
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_shared.luau
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_client_compile.luau
```
Expected: FAIL (`StepPhase` nil and `TrainingController` assertions fail).

- [ ] **Step 3: Add `PullUpAnimMath.StepPhase` and implement `TrainingController.luau`**

In `src/ReplicatedStorage/Shared/PullUpAnimMath.luau`, right after `PullUpAnimMath.SampleTimePosition` (line 99):
```lua
function PullUpAnimMath.StepPhase(timePos: number, dt: number, repInterval: number?, speedMult: number?): number
	local speed = PullUpAnimMath.ComputeSpeed(repInterval, speedMult)
	return (timePos + math.max(0, dt) * speed) % PullUpAnimMath.PULL_UP_LENGTH
end
```

Rewrite `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau`:
```lua
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local SoundsConfig = require(Config:WaitForChild("SoundsConfig"))
local EggHatchMath = require(Shared:WaitForChild("EggHatchMath"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local PullUpAnimMath = require(Shared:WaitForChild("PullUpAnimMath"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local TrainRep = Remotes:WaitForChild("Train_Rep") :: RemoteFunction
local TrainSetState = Remotes:WaitForChild("Train_SetState") :: RemoteEvent
local TrainingBonus = Remotes:WaitForChild("Training_Bonus") :: RemoteEvent
local TrainingTapBonus = Remotes:WaitForChild("Training_TapBonus") :: RemoteFunction

local TrainingController = {}
local isTraining = false
local TAP_BONUS_COLOR = Color3.fromRGB(196, 72, 255)
local TAP_BONUS_LIGHT = Color3.fromRGB(236, 190, 255)

type CharRig = {
	motorsByPart: { [string]: Motor6D },
	isR15: boolean,
	hrp: BasePart?,
	leftHand: BasePart?,
	rightHand: BasePart?,
}

local rigCache: { [Model]: CharRig } = {}

local function playSound(name: string, volumeOverride: number?, pitchOverride: number?)
	local entry = SoundsConfig.Get(name)
	if not entry then
		return
	end
	local snd = Instance.new("Sound")
	snd.Name = "TrainSFX_" .. name
	snd.SoundId = entry.SoundId
	snd.Volume = volumeOverride or entry.Volume
	local pitch = pitchOverride
	if not pitch then
		if typeof(entry.Pitch) == "table" then
			local lo = entry.Pitch[1] or 1
			local hi = entry.Pitch[2] or lo
			pitch = lo + math.random() * (hi - lo)
		elseif typeof(entry.Pitch) == "number" then
			pitch = entry.Pitch
		else
			pitch = 1
		end
	end
	snd.PlaybackSpeed = pitch :: number
	snd.Parent = SoundService
	snd:Play()
	snd.Ended:Once(function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
	task.delay(6, function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
end

local function getCharRig(char: Model): CharRig
	local cached = rigCache[char]
	if cached then
		return cached
	end
	local motorsByPart: { [string]: Motor6D } = {}
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and desc.Part1 then
			motorsByPart[desc.Part1.Name] = desc
		end
	end
	local leftHand = char:FindFirstChild("LeftHand") :: BasePart?
	local rightHand = char:FindFirstChild("RightHand") :: BasePart?
	local rig: CharRig = {
		motorsByPart = motorsByPart,
		isR15 = leftHand ~= nil and rightHand ~= nil and motorsByPart["LowerTorso"] ~= nil,
		hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?,
		leftHand = leftHand,
		rightHand = rightHand,
	}
	rigCache[char] = rig
	return rig
end

local function resetCharMotors(char: Model)
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") then
			desc.Transform = CFrame.new()
		end
	end
end

local function applyCharacterPullUpPose(char: Model, barPos: Vector3, timePos: number, snapHands: boolean, isRemote: boolean)
	local rig = getCharRig(char)

	local function withRemoteBarShift(motor: Motor6D, baseTransform: CFrame): CFrame
		if not isRemote or not rig.hrp or not rig.hrp.Parent then
			return baseTransform
		end
		local targetRootPos = barPos - Vector3.new(0, 3.2, 0)
		local deltaWorld = targetRootPos - rig.hrp.Position
		if deltaWorld.Magnitude > 0.25 and deltaWorld.Magnitude < 25 then
			local localShift = (rig.hrp.CFrame * motor.C0):VectorToObjectSpace(deltaWorld)
			return CFrame.new(localShift) * baseTransform
		end
		return baseTransform
	end

	if rig.isR15 then
		for boneName, motor in pairs(rig.motorsByPart) do
			if PullUpAnimMath.R15_TRACKS[boneName] and motor.Parent then
				local cf = PullUpAnimMath.SampleBoneCFrame(boneName, timePos)
				if boneName == "LowerTorso" then
					cf = withRemoteBarShift(motor, cf)
				end
				motor.Transform = cf
			end
		end
	else
		local ltPos = PullUpAnimMath.SampleBonePosition("LowerTorso", timePos)
		local phase = math.clamp((ltPos.Y - 0.55) / (1.625 - 0.55), 0, 1)
		local rootJoint = rig.motorsByPart["Torso"]
		if rootJoint and rootJoint.Parent then
			rootJoint.Transform = withRemoteBarShift(rootJoint, CFrame.new(0, 0, ltPos.Y - 0.55))
		end
		local lShoulder = rig.motorsByPart["Left Arm"]
		if lShoulder and lShoulder.Parent then
			lShoulder.Transform = CFrame.Angles(0, 0, -math.rad(165 - 65 * phase))
		end
		local rShoulder = rig.motorsByPart["Right Arm"]
		if rShoulder and rShoulder.Parent then
			rShoulder.Transform = CFrame.Angles(0, 0, math.rad(165 - 65 * phase))
		end
	end

	if snapHands and rig.hrp and rig.hrp.Parent then
		if rig.isR15 and rig.leftHand and rig.rightHand and rig.leftHand.Parent and rig.rightHand.Parent then
			local offset = PullUpAnimMath.ComputeHandLockOffset(barPos, rig.leftHand.Position, rig.rightHand.Position)
			if offset.Magnitude > 0.001 then
				rig.hrp.CFrame = rig.hrp.CFrame + offset
			end
		elseif not rig.isR15 then
			local lArm = char:FindFirstChild("Left Arm") :: BasePart?
			local rArm = char:FindFirstChild("Right Arm") :: BasePart?
			if lArm and rArm then
				local midTop = (lArm.Position + rArm.Position) * 0.5 + Vector3.new(0, 0.9, 0)
				local offset = barPos - midTop
				if offset.Magnitude > 0.001 then
					rig.hrp.CFrame = rig.hrp.CFrame + offset
				end
			end
		end
	end
end

local function getStationBarPosition(trainingArea: Instance?, fallbackPart: Instance?): Vector3
	if trainingArea then
		local standModel = trainingArea:FindFirstChild("StandModel")
		if standModel then
			local barFolder = standModel:FindFirstChild("Bar", true)
			if barFolder then
				local mainBar = barFolder:FindFirstChild("Main")
				if mainBar and mainBar:IsA("BasePart") then
					return mainBar.Position
				end
				local sum = Vector3.zero
				local count = 0
				for _, desc in ipairs(barFolder:GetDescendants()) do
					if desc:IsA("BasePart") then
						sum += desc.Position
						count += 1
					end
				end
				if count > 0 then
					return sum / count
				end
			end
		end
	end
	if fallbackPart and fallbackPart:IsA("BasePart") then
		return fallbackPart.Position + Vector3.new(0, 9.9, 0)
	end
	return Vector3.new(62, 1460.5, -42)
end

local function isPlotOwnedBy(plotModel: Instance, player: Player?): boolean
	if not player then
		return false
	end
	local ownerId = plotModel:GetAttribute("OwnerUserId")
	if ownerId ~= nil then
		return ownerId == player.UserId
	end
	local myIdx = player:GetAttribute("PlotIndex")
	return typeof(myIdx) == "number" and myIdx > 0 and plotModel.Name == ("Plot_" .. tostring(myIdx))
end

local function findPlotForPlayer(player: Player): Instance?
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	local plotIdx = player:GetAttribute("PlotIndex")
	if typeof(plotIdx) == "number" and plotIdx > 0 then
		local direct = plots:FindFirstChild("Plot_" .. tostring(plotIdx))
		if direct then
			return direct
		end
	end
	for _, plotModel in ipairs(plots:GetChildren()) do
		if plotModel:GetAttribute("OwnerUserId") == player.UserId then
			return plotModel
		end
	end
	return nil
end

local function anyModalVisible(rootGui: ScreenGui): boolean
	for _, child in ipairs(rootGui:GetChildren()) do
		if child:IsA("Frame") and child.Visible and string.sub(child.Name, -5) == "Modal" then
			return true
		end
	end
	return false
end

local function isInsideSpot(hrpPos: Vector3, spot: BasePart): boolean
	local radius = math.min(spot.Size.Y, spot.Size.Z) / 2 * 0.64
	local delta = hrpPos - spot.Position
	return Vector3.new(delta.X, 0, delta.Z).Magnitude <= radius and delta.Y > -2 and delta.Y < 8
end

local function worldPopup(adornee: BasePart, text: string, opts: {
	Width: number?,
	Height: number?,
	Offset: Vector3?,
	Rise: number?,
	Direction: Vector3?,
	Duration: number?,
	Color: Color3?,
	Gradient: { Color3 }?,
	Rich: boolean?,
}?)
	if not adornee.Parent then
		return
	end
	local cfg = opts or {}
	local bb = Instance.new("BillboardGui")
	bb.Name = "TrainingPopup"
	bb.Size = UDim2.fromScale(cfg.Width or 4.6, cfg.Height or 1.25)
	bb.LightInfluence = 0
	bb.MaxDistance = 400
	bb.AlwaysOnTop = true
	bb.Adornee = adornee
	local startOffset = cfg.Offset or Vector3.zero
	bb.StudsOffsetWorldSpace = startOffset

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Text"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.FontFace = UIStyle.Font
	lbl.TextScaled = true
	lbl.RichText = cfg.Rich == true
	lbl.Text = text
	lbl.TextColor3 = cfg.Color or Color3.new(1, 1, 1)
	lbl.Parent = bb

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = UIStyle.Colors.StrokeDark
	stroke.Parent = lbl

	if cfg.Gradient and #cfg.Gradient >= 2 then
		UIStyle.Gradient(lbl, cfg.Gradient[1], cfg.Gradient[2], 90)
	end

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.3
	uiScale.Parent = lbl

	bb.Parent = adornee
	local dur = cfg.Duration or 0.9
	TweenService:Create(uiScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()
	local dir = cfg.Direction or Vector3.new(0, cfg.Rise or 2, 0)
	TweenService:Create(bb, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		StudsOffsetWorldSpace = startOffset + dir,
	}):Play()
	task.delay(dur * 0.55, function()
		if not lbl.Parent then
			return
		end
		TweenService:Create(lbl, TweenInfo.new(dur * 0.45), { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, TweenInfo.new(dur * 0.45), { Transparency = 1 }):Play()
	end)
	task.delay(dur + 0.2, function()
		if bb.Parent then
			bb:Destroy()
		end
	end)
end

local function spawnConfetti(parent: Instance, origin: UDim2, count: number)
	local palette = {
		UIStyle.Colors.GreenA,
		UIStyle.Colors.BlueA,
		UIStyle.Colors.YellowA,
		UIStyle.Colors.HeaderA,
		UIStyle.Colors.RedA,
		Color3.new(1, 1, 1),
	}
	for _ = 1, count do
		local chip = Instance.new("Frame")
		chip.Size = UDim2.fromOffset(math.random(8, 14), math.random(8, 14))
		chip.Position = origin
		chip.AnchorPoint = Vector2.new(0.5, 0.5)
		chip.BackgroundColor3 = palette[math.random(1, #palette)]
		chip.BorderSizePixel = 0
		chip.Rotation = math.random(0, 360)
		chip.ZIndex = 60
		UIStyle.Corner(chip, 3)
		chip.Parent = parent

		local angle = math.rad(math.random(200, 340))
		local dist = math.random(120, 320)
		local target = origin + UDim2.fromOffset(math.cos(angle) * dist, math.sin(angle) * dist + 120)
		local dur = 0.9 + math.random() * 0.5
		TweenService:Create(chip, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
			Position = target,
			Rotation = chip.Rotation + math.random(-360, 360),
		}):Play()
		task.delay(dur + 0.1, function()
			if chip.Parent then
				chip:Destroy()
			end
		end)
	end
end

local function tapRing(parent: Instance, centerPx: Vector2, sizePx: number)
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromOffset(centerPx.X, centerPx.Y)
	ring.Size = UDim2.fromOffset(sizePx, sizePx)
	ring.BackgroundTransparency = 1
	ring.ZIndex = 24
	UIStyle.Corner(ring, 0, 0.5)
	local stroke = UIStyle.Stroke(ring, 5, TAP_BONUS_LIGHT)
	ring.Parent = parent
	local ti = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(ring, ti, { Size = UDim2.fromOffset(sizePx * 2.4, sizePx * 2.4) }):Play()
	TweenService:Create(stroke, ti, { Transparency = 1, Thickness = 1 }):Play()
	task.delay(0.5, function()
		if ring.Parent then
			ring:Destroy()
		end
	end)
end

local function tapSparks(parent: Instance, centerPx: Vector2, count: number, radiusPx: number)
	local palette = { TAP_BONUS_COLOR, TAP_BONUS_LIGHT, Color3.fromRGB(255, 120, 230), Color3.new(1, 1, 1) }
	for i = 1, count do
		local spark = Instance.new("Frame")
		local sz = math.random(7, 13)
		spark.Size = UDim2.fromOffset(sz, sz)
		spark.AnchorPoint = Vector2.new(0.5, 0.5)
		spark.Position = UDim2.fromOffset(centerPx.X, centerPx.Y)
		spark.BackgroundColor3 = palette[math.random(1, #palette)]
		spark.BorderSizePixel = 0
		spark.Rotation = 45
		spark.ZIndex = 25
		if i % 2 == 0 then
			UIStyle.Corner(spark, 0, 0.5)
		end
		spark.Parent = parent

		local angle = (i / count) * math.pi * 2 + math.random() * 0.5
		local dist = radiusPx * (0.55 + math.random() * 0.6)
		local target = UDim2.fromOffset(centerPx.X + math.cos(angle) * dist, centerPx.Y + math.sin(angle) * dist)
		local dur = 0.45 + math.random() * 0.3
		TweenService:Create(spark, TweenInfo.new(dur, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
			Position = target,
			Rotation = 45 + math.random(-180, 180),
			Size = UDim2.fromOffset(sz * 0.3, sz * 0.3),
		}):Play()
		task.delay(dur + 0.05, function()
			if spark.Parent then
				spark:Destroy()
			end
		end)
	end
end

local function tapHighlight(char: Model, duration: number): (number) -> ()
	local hl = Instance.new("Highlight")
	hl.Name = "TapBonusHighlight"
	hl.FillColor = TAP_BONUS_COLOR
	hl.OutlineColor = TAP_BONUS_LIGHT
	hl.FillTransparency = 1
	hl.OutlineTransparency = 1
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Adornee = char
	hl.Parent = char
	TweenService:Create(hl, TweenInfo.new(0.08), {
		FillTransparency = 0.2,
		OutlineTransparency = 0,
	}):Play()

	local faded = false
	local function fade(fadeDur: number)
		if faded or not hl.Parent then
			return
		end
		faded = true
		local tw = TweenService:Create(hl, TweenInfo.new(fadeDur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			FillTransparency = 1,
			OutlineTransparency = 1,
		})
		tw:Play()
		tw.Completed:Once(function()
			if hl.Parent then
				hl:Destroy()
			end
		end)
	end

	task.delay(duration, fade, 0.5)
	return fade
end

local function makeTapButton(parent: Instance): (ImageButton, UIScale)
	local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
	local btnSize = if tapCfg then tapCfg.Size else 0.2
	local btnImage = if tapCfg then tapCfg.Image else ""

	local btn = Instance.new("ImageButton")
	btn.Name = "TapBonus"
	btn.AnchorPoint = Vector2.new(0.5, 0.5)
	btn.SizeConstraint = Enum.SizeConstraint.RelativeYY
	btn.Size = UDim2.fromScale(btnSize, btnSize)
	btn.BackgroundTransparency = 1
	btn.AutoButtonColor = false
	btn.Image = btnImage
	btn.ZIndex = 20

	if btnImage == "" then
		local disc = Instance.new("Frame")
		disc.Name = "Disc"
		disc.AnchorPoint = Vector2.new(0.5, 0.5)
		disc.Position = UDim2.fromScale(0.46, 0.46)
		disc.Size = UDim2.fromScale(0.86, 0.86)
		disc.BackgroundColor3 = Color3.new(1, 1, 1)
		disc.ZIndex = 20
		UIStyle.Corner(disc, 0, 0.5)
		UIStyle.Gradient(disc, Color3.fromRGB(240, 165, 255), Color3.fromRGB(165, 40, 225), 90)
		UIStyle.Stroke(disc, 4, Color3.fromRGB(35, 10, 50))
		disc.Parent = btn

		local handLbl = Instance.new("TextLabel")
		handLbl.BackgroundTransparency = 1
		handLbl.AnchorPoint = Vector2.new(0.5, 0.5)
		handLbl.Position = UDim2.fromScale(0.5, 0.52)
		handLbl.Size = UDim2.fromScale(0.62, 0.62)
		handLbl.Text = utf8.char(128070)
		handLbl.TextScaled = true
		handLbl.ZIndex = 21
		handLbl.Parent = disc

		local multLbl = UIStyle.Text({
			Parent = btn,
			Text = "x2",
			Size = UDim2.fromScale(0.5, 0.36),
			Position = UDim2.fromScale(1, 1),
			AnchorPoint = Vector2.new(1, 1),
			StrokeThickness = 3,
			ZIndex = 22,
		})
		local mStroke = multLbl:FindFirstChildOfClass("UIStroke")
		if mStroke then
			mStroke.Color = Color3.fromRGB(35, 10, 50)
		end
	end

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0
	uiScale.Parent = btn
	btn.Parent = parent
	return btn, uiScale
end

function TrainingController.Init(rootGui: ScreenGui)
	local stopBtn = UIStyle.GlossButton({
		Parent = rootGui,
		Text = "STOP",
		Size = UDim2.fromOffset(156, 46),
		Position = UDim2.fromScale(0.5, 0.86),
		AnchorPoint = Vector2.new(0.5, 1),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 12,
		Stroke = 3.5,
		ZIndex = 25,
	})
	stopBtn.Name = "StopTrainingBtn"
	stopBtn.Visible = false

	-- Bottom-center glossy Level + XP bar matching Throw Food For Animals TrainingGui.XPBar
	local xpBar = Instance.new("Frame")
	xpBar.Name = "TrainingXPBar"
	xpBar.AnchorPoint = Vector2.new(0.5, 1)
	xpBar.Position = UDim2.fromScale(0.5, 0.965)
	xpBar.Size = UDim2.fromScale(0.46, 0.075)
	xpBar.BackgroundColor3 = Color3.fromRGB(42, 82, 18)
	xpBar.BorderSizePixel = 0
	xpBar.Visible = false
	xpBar.ZIndex = 24
	xpBar.Parent = rootGui
	local xpAspect = Instance.new("UIAspectRatioConstraint")
	xpAspect.AspectRatio = 12.3
	xpAspect.Parent = xpBar
	UIStyle.Corner(xpBar, 12)
	UIStyle.Stroke(xpBar, 2.5, UIStyle.Colors.StrokeDark)

	local xpTrack = Instance.new("Frame")
	xpTrack.Name = "Track"
	xpTrack.Position = UDim2.fromOffset(5, 5)
	xpTrack.Size = UDim2.new(1, -10, 1, -10)
	xpTrack.BackgroundColor3 = Color3.fromRGB(66, 118, 28)
	xpTrack.BorderSizePixel = 0
	xpTrack.ZIndex = 25
	xpTrack.Parent = xpBar
	UIStyle.Corner(xpTrack, 9)
	UIStyle.Gradient(xpTrack, Color3.fromRGB(76, 134, 32), Color3.fromRGB(54, 100, 22), 90)

	local xpFill = Instance.new("Frame")
	xpFill.Name = "Fill"
	xpFill.Size = UDim2.fromScale(0, 1)
	xpFill.BackgroundColor3 = Color3.new(1, 1, 1)
	xpFill.BorderSizePixel = 0
	xpFill.ZIndex = 26
	xpFill.Parent = xpTrack
	UIStyle.Corner(xpFill, 9)
	UIStyle.Gradient(xpFill, Color3.fromRGB(80, 225, 255), Color3.fromRGB(28, 132, 235), 90)

	local xpShine = Instance.new("Frame")
	xpShine.Name = "Shine"
	xpShine.Size = UDim2.fromScale(1, 0.45)
	xpShine.BackgroundColor3 = Color3.new(1, 1, 1)
	xpShine.BackgroundTransparency = 0.72
	xpShine.BorderSizePixel = 0
	xpShine.ZIndex = 27
	xpShine.Parent = xpFill
	UIStyle.Corner(xpShine, 7)

	local xpLevelLbl = UIStyle.Text({
		Parent = xpBar,
		Text = "Level 1",
		Size = UDim2.new(0.45, 0, 0.78, 0),
		Position = UDim2.new(0.025, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3,
		ZIndex = 28,
	})

	local xpAmountLbl = UIStyle.Text({
		Parent = xpBar,
		Text = "0/33",
		Size = UDim2.new(0.5, 0, 0.78, 0),
		Position = UDim2.new(0.975, 0, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		AlignX = Enum.TextXAlignment.Right,
		StrokeThickness = 3,
		ZIndex = 28,
	})

	local xpBarScale = Instance.new("UIScale")
	xpBarScale.Parent = xpBar

	local function punchXpBar(amount: number, dur: number)
		xpBarScale.Scale = 1 + amount
		TweenService:Create(xpBarScale, TweenInfo.new(dur, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1,
		}):Play()
	end

	local function refreshXpBar(instant: boolean)
		local lvl = ClientState.Data.Level or 1
		local xp = ClientState.Data.Xp or 0
		local needed = math.max(1, LevelConfig.XpForLevel(lvl))
		xpLevelLbl.Text = "Level " .. tostring(lvl)
		xpAmountLbl.Text = NumberFormat.Format(xp) .. "/" .. NumberFormat.Format(needed)
		local targetSize = UDim2.fromScale(math.clamp(xp / needed, 0, 1), 1)
		if instant then
			xpFill.Size = targetSize
		else
			TweenService:Create(xpFill, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = targetSize,
			}):Play()
		end
	end

	local justExited = false

	local function getOwnedSpotAndArea(): (BasePart?, Instance?)
		local localPlayer = Players.LocalPlayer
		if not localPlayer then
			return nil, nil
		end
		local plotModel = findPlotForPlayer(localPlayer)
		if not plotModel or not isPlotOwnedBy(plotModel, localPlayer) then
			return nil, nil
		end
		local trainingArea = plotModel:FindFirstChild("TrainingArea")
		local spot = if trainingArea then trainingArea:FindFirstChild("TrainingSpot") else nil
		if spot and spot:IsA("BasePart") then
			return spot, trainingArea
		end
		return nil, nil
	end

	local function startTrainingSession(spot: BasePart, stationModel: Instance?)
		if isTraining then
			return
		end
		local localPlayer = Players.LocalPlayer
		local char = if localPlayer then localPlayer.Character else nil
		if not char then
			return
		end
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if not hrp or not humanoid or humanoid.Health <= 0 then
			return
		end

		isTraining = true
		ClientState.SetHotbarVisible(false)
		TrainSetState:FireServer(true)
		playSound("CameraWhoosh", 0.45)

		local stopRequested = false
		local barPos = getStationBarPosition(stationModel, spot)

		local animateScript = char:FindFirstChild("Animate")
		local prevAnimateDisabled = if animateScript and animateScript:IsA("LocalScript") then animateScript.Disabled else false
		if animateScript and animateScript:IsA("LocalScript") then
			animateScript.Disabled = true
		end

		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				track:Stop(0)
			end
		end

		local prevAnchored = hrp.Anchored
		local prevAutoRotate = humanoid.AutoRotate
		local prevPlatformStand = humanoid.PlatformStand
		local prevWalkSpeed = humanoid.WalkSpeed

		hrp.Anchored = true
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		humanoid.AutoRotate = false
		humanoid.PlatformStand = true
		humanoid.WalkSpeed = 0

		local initialRootPos = barPos - Vector3.new(0, 3.2, 0)
		hrp.CFrame = CFrame.lookAt(initialRootPos, initialRootPos + Vector3.new(0, 0, 1))

		rigCache[char] = nil
		getCharRig(char)

		local camFocus = Instance.new("Part")
		camFocus.Name = "TrainingCameraFocus"
		camFocus.Anchored = true
		camFocus.CanCollide = false
		camFocus.CanQuery = false
		camFocus.CanTouch = false
		camFocus.Transparency = 1
		camFocus.Size = Vector3.new(0.2, 0.2, 0.2)
		camFocus.CFrame = CFrame.new(barPos + PullUpAnimMath.CAMERA_FOCUS_OFFSET)
		camFocus.Parent = Workspace

		local popupAnchor = Instance.new("Part")
		popupAnchor.Name = "TrainingPopupAnchor"
		popupAnchor.Anchored = true
		popupAnchor.CanCollide = false
		popupAnchor.CanQuery = false
		popupAnchor.CanTouch = false
		popupAnchor.Transparency = 1
		popupAnchor.Size = Vector3.new(0.2, 0.2, 0.2)
		popupAnchor.CFrame = CFrame.new(barPos - Vector3.new(0, 1.6, 0))
		popupAnchor.Parent = Workspace

		local cam = Workspace.CurrentCamera
		local prevCamType = if cam then cam.CameraType else Enum.CameraType.Custom
		local prevCamSubject = if cam then cam.CameraSubject else humanoid
		local prevFov = if cam then cam.FieldOfView else 70
		local prevMinZoom = localPlayer.CameraMinZoomDistance
		local prevMaxZoom = localPlayer.CameraMaxZoomDistance
		if cam then
			local camPos, focusPos = PullUpAnimMath.ComputeTrainingCamera(barPos)
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = camFocus
			cam.CFrame = CFrame.lookAt(camPos, focusPos)
			localPlayer.CameraMaxZoomDistance = math.max(11, prevMinZoom)
			localPlayer.CameraMinZoomDistance = 11
			task.delay(0.15, function()
				if localPlayer.Parent then
					localPlayer.CameraMinZoomDistance = prevMinZoom
					localPlayer.CameraMaxZoomDistance = prevMaxZoom
				end
			end)
		end

		local tapLayer = Instance.new("Frame")
		tapLayer.Name = "TapBonusLayer"
		tapLayer.Size = UDim2.fromScale(1, 1)
		tapLayer.BackgroundTransparency = 1
		tapLayer.ZIndex = 20
		tapLayer.Parent = rootGui

		refreshXpBar(true)
		stopBtn.Visible = true
		xpBar.Visible = true

		local fovPunchStart = -100
		local repInterval = math.max(GameConfig.TrainCooldown or 0.45, (GameConfig.Training and GameConfig.Training.RepInterval) or PullUpAnimMath.DEFAULT_REP_INTERVAL)
		local extraReps = if GameConfig.Training and GameConfig.Training.TapBonus then GameConfig.Training.TapBonus.ExtraReps else 1
		local trainStart = os.clock()
		local animPhase = 0
		local localDoubleUntil = -1
		local lastRepIdx = -1
		local repInFlight = false
		local activeTapEntry: { id: number, btn: ImageButton, scale: UIScale, conn: RBXScriptConnection? }? = nil

		local function flashLevelUp()
			fovPunchStart = os.clock()
			local f = Instance.new("Frame")
			f.Size = UDim2.fromScale(1, 1)
			f.BackgroundColor3 = Color3.fromRGB(70, 185, 255)
			f.BackgroundTransparency = 0.75
			f.BorderSizePixel = 0
			f.ZIndex = 20
			f.Parent = rootGui
			local tw = TweenService:Create(f, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
			})
			tw:Play()
			tw.Completed:Once(function()
				if f.Parent then
					f:Destroy()
				end
			end)
		end

		local function handleLevelUpFX(newLevel: number)
			playSound("LevelUp")
			flashLevelUp()
			punchXpBar(0.12, 0.5)
			local center = xpBar.AbsolutePosition + xpBar.AbsoluteSize * 0.5
			spawnConfetti(rootGui, UDim2.fromOffset(center.X, center.Y), 26)
			worldPopup(popupAnchor, "LEVEL UP!", {
				Width = 6.8,
				Height = 1.7,
				Offset = Vector3.new(0, 4.2, 0),
				Rise = 1.3,
				Duration = 1.6,
				Color = Color3.new(1, 1, 1),
				Gradient = { UIStyle.Colors.YellowA, UIStyle.Colors.YellowB },
			})
			worldPopup(popupAnchor, "Throw Power +" .. tostring(LevelConfig.PowerPerLevel), {
				Width = 5.2,
				Height = 0.9,
				Offset = Vector3.new(0, 3.1, 0),
				Rise = 1.3,
				Duration = 1.6,
				Color = UIStyle.Colors.PowerText,
			})
			ClientState.Notify(("LEVEL UP! Lv.%d (+%d Throw Power)"):format(newLevel, LevelConfig.PowerPerLevel), Color3.fromRGB(255, 225, 70))
		end

		local function clearActiveTap(immediate: boolean)
			local cur = activeTapEntry
			activeTapEntry = nil
			if not cur then
				return
			end
			if cur.conn then
				cur.conn:Disconnect()
			end
			if immediate or not cur.btn.Parent then
				cur.btn:Destroy()
				return
			end
			local tw = TweenService:Create(cur.scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
				Scale = 0,
			})
			tw:Play()
			tw.Completed:Once(function()
				if cur.btn.Parent then
					cur.btn:Destroy()
				end
			end)
		end

		local function claimActiveTap(entry: { id: number, btn: ImageButton, scale: UIScale, conn: RBXScriptConnection? })
			if activeTapEntry ~= entry then
				return
			end
			activeTapEntry = nil
			if entry.conn then
				entry.conn:Disconnect()
			end
			local btn = entry.btn
			local scale = entry.scale
			btn.Active = false
			btn.ImageTransparency = 0
			local centerPx = btn.AbsolutePosition + btn.AbsoluteSize * 0.5 - tapLayer.AbsolutePosition
			playSound("TapBonusClaim")
			playSound("TapBonusBurst")
			tapRing(tapLayer, centerPx, btn.AbsoluteSize.Y * 0.8)
			tapSparks(tapLayer, centerPx, 22, btn.AbsoluteSize.Y * 1.3)
			fovPunchStart = os.clock()

			TweenService:Create(scale, TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Scale = 1.3,
			}):Play()
			task.delay(0.09, function()
				if not btn.Parent then
					return
				end
				TweenService:Create(scale, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
					Scale = 0,
				}):Play()
				TweenService:Create(btn, TweenInfo.new(0.16), { ImageTransparency = 1 }):Play()
				task.delay(0.2, function()
					if btn.Parent then
						btn:Destroy()
					end
				end)
			end)

			local fadeHighlight = tapHighlight(char, repInterval + 0.2)
			localDoubleUntil = os.clock() + repInterval
			worldPopup(popupAnchor, "x2!", {
				Width = 3.6,
				Height = 1.5,
				Offset = Vector3.new(0, 2.4, 0),
				Rise = 1.4,
				Duration = 1.1,
				Color = Color3.new(1, 1, 1),
				Gradient = { TAP_BONUS_LIGHT, TAP_BONUS_COLOR },
			})

			task.spawn(function()
				local ok, res = pcall(function()
					return TrainingTapBonus:InvokeServer(entry.id)
				end)
				if not ok or not res or not res.ok then
					localDoubleUntil = -1
					fadeHighlight(0.2)
					return
				end
				if not popupAnchor.Parent then
					return
				end
				local camCf = if cam then cam.CFrame else CFrame.new()
				local angle = math.random() * math.pi * 2
				local radial = camCf.RightVector * math.cos(angle) + camCf.UpVector * math.sin(angle)
				local multTag = if (res.xpMultiplier or 1) > 1
					then string.format(' <font color="#FFD84A">(x%s)</font>', tostring(res.xpMultiplier))
					else ""
				worldPopup(popupAnchor, "+" .. NumberFormat.Format(res.xpGained or 0) .. " XP" .. multTag, {
					Height = 0.95,
					Duration = 0.95,
					Rich = true,
					Width = if multTag ~= "" then 4.8 else 3.6,
					Offset = radial * 0.6,
					Direction = radial * 3,
					Color = TAP_BONUS_LIGHT,
				})
				playSound("TapBonusXp")
				if res.leveledUp then
					handleLevelUpFX(res.newLevel)
				end
			end)
		end

		local bonusConn = TrainingBonus.OnClientEvent:Connect(function(bonusId: number, expiresAt: number)
			if stopRequested or not tapLayer.Parent or anyModalVisible(rootGui) then
				return
			end
			local remain = (expiresAt or 0) - Workspace:GetServerTimeNow()
			if remain < 0.5 then
				return
			end
			clearActiveTap(true)
			local tapCfg = GameConfig.Training and GameConfig.Training.TapBonus
			local spreadX = if tapCfg then tapCfg.SpreadX else 0.2
			local spreadY = if tapCfg then tapCfg.SpreadY else 0.16
			local btn, uiScale = makeTapButton(tapLayer)
			btn.Position = UDim2.fromScale(
				0.5 + (math.random() * 2 - 1) * spreadX,
				0.5 + (math.random() * 2 - 1) * spreadY
			)
			btn.Rotation = -14
			local entry = { id = bonusId, btn = btn, scale = uiScale, conn = nil :: RBXScriptConnection? }
			activeTapEntry = entry
			playSound("TapBonusAppear")
			TweenService:Create(btn, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Rotation = 0,
			}):Play()

			local spawnClock = os.clock()
			local expireClock = spawnClock + remain
			entry.conn = RunService.RenderStepped:Connect(function()
				local now = os.clock()
				local age = now - spawnClock
				local left = expireClock - now
				if left <= 0 then
					if activeTapEntry == entry then
						clearActiveTap(false)
					end
					return
				end
				local popScale = 1
				if age < 0.35 then
					local t = age / 0.35 - 1
					popScale = t * t * (2.70158 * t + 1.70158) + 1
				end
				uiScale.Scale = popScale * (math.sin(age * 8) * 0.06 + 1)
				local blinkAlpha = if left < 1.5 and math.floor(left * 8) % 2 == 0 then 0.45 else 0
				btn.ImageTransparency = blinkAlpha
				local disc = btn:FindFirstChild("Disc")
				if disc and disc:IsA("Frame") then
					disc.BackgroundTransparency = blinkAlpha
				end
			end)
			btn.Activated:Connect(function()
				claimActiveTap(entry)
			end)
		end)

		local dataChangedConn = ClientState.OnChanged(function()
			if isTraining then
				refreshXpBar(false)
			end
		end)

		local stopClickConn = stopBtn.MouseButton1Click:Connect(function()
			stopRequested = true
		end)
		local inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Escape then
				stopRequested = true
			elseif input.KeyCode == Enum.KeyCode.ButtonX and activeTapEntry then
				claimActiveTap(activeTapEntry)
			end
		end)
		local diedConn = humanoid.Died:Connect(function()
			stopRequested = true
		end)

		local function currentSpeedMult(): number
			if os.clock() < localDoubleUntil then
				return 1 + extraReps
			end
			local doubleAt = localPlayer:GetAttribute("DoubleRepAt")
			if typeof(doubleAt) == "number" and (Workspace:GetServerTimeNow() - doubleAt) < repInterval then
				return 1 + extraReps
			end
			return 1
		end

		local steppedConn = RunService.Stepped:Connect(function()
			applyCharacterPullUpPose(char, barPos, animPhase, false, false)
		end)
		local renderConn = RunService.RenderStepped:Connect(function(dt: number)
			animPhase = PullUpAnimMath.StepPhase(animPhase, dt, repInterval, currentSpeedMult())
			applyCharacterPullUpPose(char, barPos, animPhase, false, false)
			if cam then
				local punch = EggHatchMath.ComputePunchFOV(os.clock() - fovPunchStart, 7, 0.06, 0.5)
				cam.FieldOfView = 70 + punch
			end
			local modalOpen = anyModalVisible(rootGui)
			stopBtn.Visible = not modalOpen
			xpBar.Visible = not modalOpen
			tapLayer.Visible = not modalOpen
		end)
		local heartbeatConn = RunService.Heartbeat:Connect(function()
			applyCharacterPullUpPose(char, barPos, animPhase, true, false)
		end)

		while not stopRequested do
			if not char.Parent or not hrp.Parent or humanoid.Health <= 0 then
				break
			end
			local elapsed = os.clock() - trainStart
			local repIdx = math.floor(elapsed / repInterval)
			if repIdx > lastRepIdx and not repInFlight then
				lastRepIdx = repIdx
				repInFlight = true
				task.spawn(function()
					local ok, res = pcall(function()
						return TrainRep:InvokeServer()
					end)
					repInFlight = false
					if not ok or not res or not res.ok or not popupAnchor.Parent then
						return
					end
					local camCf = if cam then cam.CFrame else CFrame.new()
					local angle = math.random() * math.pi * 2
					local radial = camCf.RightVector * math.cos(angle) + camCf.UpVector * math.sin(angle)
					local dist = 2.2 + math.random() * 1.2
					local multTag = if (res.xpMultiplier or 1) > 1
						then string.format(' <font color="#FFD84A">(x%s)</font>', tostring(res.xpMultiplier))
						else ""
					worldPopup(popupAnchor, "+" .. NumberFormat.Format(res.xpGained or 0) .. " XP" .. multTag, {
						Height = 0.85,
						Duration = 0.85,
						Rich = true,
						Width = if multTag ~= "" then 4.4 else 3.2,
						Offset = radial * 0.6,
						Direction = radial * dist,
						Color = UIStyle.Colors.CyanText,
					})
					playSound("XpTick")
					punchXpBar(0.03, 0.25)

					if res.leveledUp then
						handleLevelUpFX(res.newLevel)
					end
				end)
			end
			task.wait(0.05)
		end

		steppedConn:Disconnect()
		renderConn:Disconnect()
		heartbeatConn:Disconnect()
		stopClickConn:Disconnect()
		inputConn:Disconnect()
		diedConn:Disconnect()
		bonusConn:Disconnect()
		dataChangedConn:Disconnect()
		clearActiveTap(true)
		if tapLayer.Parent then
			tapLayer:Destroy()
		end
		stopBtn.Visible = false
		xpBar.Visible = false

		playSound("CameraWhoosh", 0.45, 1.1)
		resetCharMotors(char)
		rigCache[char] = nil

		if camFocus.Parent then
			camFocus:Destroy()
		end
		if popupAnchor.Parent then
			popupAnchor:Destroy()
		end

		if hrp.Parent then
			hrp.Anchored = prevAnchored
			hrp.AssemblyLinearVelocity = Vector3.zero
			if spot.Parent then
				hrp.CFrame = CFrame.new(spot.Position + Vector3.new(0, 3.2, 0))
				justExited = isInsideSpot(hrp.Position, spot)
			end
		end
		if humanoid.Parent then
			humanoid.AutoRotate = prevAutoRotate
			humanoid.PlatformStand = prevPlatformStand
			humanoid.WalkSpeed = prevWalkSpeed
		end
		if animateScript and animateScript:IsA("LocalScript") and animateScript.Parent then
			animateScript.Disabled = prevAnimateDisabled
		end
		if cam then
			cam.CameraType = prevCamType
			cam.CameraSubject = prevCamSubject or humanoid
			cam.FieldOfView = prevFov
		end
		localPlayer.CameraMinZoomDistance = prevMinZoom
		localPlayer.CameraMaxZoomDistance = prevMaxZoom

		TrainSetState:FireServer(false)
		ClientState.SetHotbarVisible(true)
		isTraining = false
	end

	-- Proximity auto-train loop on player's own TrainingSpot circle
	RunService.Heartbeat:Connect(function()
		if isTraining then
			return
		end
		local localPlayer = Players.LocalPlayer
		local char = if localPlayer then localPlayer.Character else nil
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
		local spot, trainingArea = getOwnedSpotAndArea()
		if not (hrp and hrp:IsA("BasePart") and humanoid and humanoid.Health > 0 and spot) then
			justExited = false
			return
		end
		local inside = isInsideSpot(hrp.Position, spot)
		if not inside then
			justExited = false
			return
		end
		if justExited or not ClientState.HudVisible or anyModalVisible(rootGui) then
			return
		end
		task.spawn(startTrainingSession, spot, trainingArea)
	end)

	-- Animate other players who are training on their own plots
	local remoteTrainers: { [Player]: { phase: number, char: Model? } } = {}
	local function stopRemoteTrainer(otherPlayer: Player)
		local entry = remoteTrainers[otherPlayer]
		if entry then
			if entry.char then
				if entry.char.Parent then
					resetCharMotors(entry.char)
				end
				rigCache[entry.char] = nil
			end
			remoteTrainers[otherPlayer] = nil
		end
	end

	local function watchPlayerTrainingAttr(p: Player)
		if p == Players.LocalPlayer then
			return
		end
		p:GetAttributeChangedSignal("IsTraining"):Connect(function()
			if p:GetAttribute("IsTraining") ~= true then
				stopRemoteTrainer(p)
			end
		end)
	end

	for _, p in ipairs(Players:GetPlayers()) do
		watchPlayerTrainingAttr(p)
	end
	Players.PlayerAdded:Connect(watchPlayerTrainingAttr)
	Players.PlayerRemoving:Connect(stopRemoteTrainer)

	RunService.RenderStepped:Connect(function(dt: number)
		local repInterval = math.max(GameConfig.TrainCooldown or 0.45, (GameConfig.Training and GameConfig.Training.RepInterval) or PullUpAnimMath.DEFAULT_REP_INTERVAL)
		local extraReps = if GameConfig.Training and GameConfig.Training.TapBonus then GameConfig.Training.TapBonus.ExtraReps else 1
		local localPlayer = Players.LocalPlayer
		local nowServer = Workspace:GetServerTimeNow()
		for _, otherPlayer in ipairs(Players:GetPlayers()) do
			if otherPlayer ~= localPlayer then
				local active = otherPlayer:GetAttribute("IsTraining") == true
				local char = otherPlayer.Character
				if active and char and char.Parent then
					local plotModel = findPlotForPlayer(otherPlayer)
					if not plotModel then
						stopRemoteTrainer(otherPlayer)
						continue
					end
					local entry = remoteTrainers[otherPlayer]
					if not entry then
						entry = { phase = 0, char = char }
						remoteTrainers[otherPlayer] = entry
					elseif entry.char ~= char then
						if entry.char then
							if entry.char.Parent then
								resetCharMotors(entry.char)
							end
							rigCache[entry.char] = nil
						end
						entry.char = char
						entry.phase = 0
					end
					local doubleAt = otherPlayer:GetAttribute("DoubleRepAt")
					local speedMult = if typeof(doubleAt) == "number" and (nowServer - doubleAt) < repInterval then (1 + extraReps) else 1
					entry.phase = PullUpAnimMath.StepPhase(entry.phase, dt, repInterval, speedMult)
					local trainingArea = plotModel:FindFirstChild("TrainingArea")
					local trainingSpot = if trainingArea then trainingArea:FindFirstChild("TrainingSpot") else nil
					local barPos = getStationBarPosition(trainingArea, trainingSpot or (char :: Instance))
					applyCharacterPullUpPose(char, barPos, entry.phase, false, true)
				else
					stopRemoteTrainer(otherPlayer)
				end
			end
		end
	end)
end

return TrainingController
```

- [ ] **Step 4: Run shared & client compile tests**

Run:
```bash
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_shared.luau
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_client_compile.luau
```
Expected: `ALL SHARED TESTS PASSED` and `ALL CLIENT COMPILE & STATE TESTS PASSED`.

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/PullUpAnimMath.luau src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau tests/test_shared.luau tests/test_client_compile.luau
git commit -m "feat: implement proximity auto-train, training HUD, popups, and x2 TapBonus"
```

---

### Task 5: Full Place Rebuild & Full Test Suite Verification

**Files:**
- Modify (generated): `RollAnEggDownAMountain.rbxlx`

- [ ] **Step 1: Rebuild `RollAnEggDownAMountain.rbxlx`**

Run: `python3 build_place.py`
Expected: Exit code 0, prints build summary.

- [ ] **Step 2: Run place verification and all 5 Lune test suites**

Run:
```bash
python3 tests/verify_place.py
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_configs.luau
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_shared.luau
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_server_core.luau
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_roll_and_plots.luau
PATH="$HOME/.rokit/bin:$PATH" lune run tests/test_client_compile.luau
```
Expected: Every script exits 0 and prints `PASSED`.

- [ ] **Step 3: Commit rebuilt place file**

```bash
git add RollAnEggDownAMountain.rbxlx
git commit -m "build: rebuild place with proximity auto-train and x2 bonus remotes"
```
