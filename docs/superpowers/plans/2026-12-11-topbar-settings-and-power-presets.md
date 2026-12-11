# Topbar CLAIM! & Settings Gear, Full Settings Modal & PowerCog Presets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restyle the topbar `CLAIM!` button to match Roblox's native topbar pill with an adjacent circular Settings gear button, add a full server-persisted Settings modal (Music, Sounds, Walk Speed, Graphics, Other Animals, Your Animals, Cutscenes, Auto Sell, Codes), and streamline the bottom-left `PowerCog` popover with `25%`/`50%`/`75%`/`100%` Roll Power presets.

**Architecture:** Server persistence and validation live in `PlayerDataService`, `SettingsService`, `CodesConfig`, and `RollService` (for Auto Sell), wired via `Settings_Update` and `Settings_RedeemCode` remotes in `ServerMain` and `build_place.py`. On the client, `ClientAudio` centralizes Music/Sounds scaling, `SettingsController` renders the Settings modal and applies live Graphics/Plot-Animal visibility effects, `RewardsController` hosts the restyled topbar `CLAIM!` pill and gear button, and `HUDController` updates the `PowerCog` popover with presets.

**Tech Stack:** Roblox Luau (`--!strict`), Lune (`@lune/fs`, `@lune/luau`) for headless unit/compile tests, Python 3 (`build_place.py`, `tests/verify_place.py`) for `.rbxlx` generation and verification.

## Global Constraints
- Never embed external `rbxassetid://` strings inside `src/StarterPlayer/StarterPlayerScripts/Client/*` scripts (use `IconImages` from `ReplicatedStorage/Config/IconImages.luau` or UI frame/vector shapes); `tests/test_client_compile.luau` enforces this.
- Keep `PlayerDataService` DataStore safety intact (do not overwrite failed loads; preserve `reconcile(saved)` backward-compatibility for existing profiles and offline Lune tests).
- Walk Speed range is clamped strictly to `16`–`30` (default `24`).
- Auto Sell covers all 13 rarities in `RarityConfig.List` (`Common` through `Sovereign`) plus `ALL OFF`, and **never** auto-sells newly discovered pets or mutated pets (`mutation ~= "None"`).
- Verify changes with all Lune test scripts (`lune run tests/...`), `python3 build_place.py`, and `python3 tests/verify_place.py`.

---

### Task 1: Shared `Boosts.ApplyTimedBoost` Helper & `CodesConfig`

**Files:**
- Modify: `src/ReplicatedStorage/Shared/Boosts.luau:16-31`
- Modify: `src/ServerScriptService/RewardService.luau:1-10, 68-91`
- Create: `src/ReplicatedStorage/Config/CodesConfig.luau`
- Modify: `tests/test_configs.luau`
- Modify: `tests/test_shared.luau`

**Interfaces:**
- Produces:
  - `Boosts.ApplyTimedBoost(data: any, boostSpec: { Kind: string, Mult: number, DurationSeconds: number }?, nowEpoch: number?)`
  - `CodesConfig.Get(rawCode: any): CodeEntry?`

- [ ] **Step 1: Add failing tests for `Boosts.ApplyTimedBoost` and `CodesConfig` in `tests/test_shared.luau` and `tests/test_configs.luau`**

Append to `tests/test_shared.luau` (right before the final print line — read end of `tests/test_shared.luau` first if needed; let's inspect lines 360-440 or just add cleanly after the existing `Boosts` assertions):

Let's read the tail of `tests/test_shared.luau` and `tests/test_configs.luau`? No, let's keep the exact test snippet self-contained and clean:
In `tests/test_shared.luau`:
```lua
-- Boosts.ApplyTimedBoost stacking & replacement
local boostProfile: { [string]: any } = { ActiveBoosts = {} }
Boosts.ApplyTimedBoost(boostProfile, { Kind = "Luck", Mult = 2, DurationSeconds = 300 }, 1000)
Runner.assertEq(boostProfile.ActiveBoosts.LuckMult, 2, "Should set initial 2x Luck multiplier")
Runner.assertEq(boostProfile.ActiveBoosts.LuckExpiresAt, 1300, "Should set LuckExpiresAt to 1300")
Boosts.ApplyTimedBoost(boostProfile, { Kind = "Luck", Mult = 2, DurationSeconds = 120 }, 1050)
Runner.assertEq(boostProfile.ActiveBoosts.LuckExpiresAt, 1420, "Same-tier boost should extend expiry")
Boosts.ApplyTimedBoost(boostProfile, { Kind = "Luck", Mult = 5, DurationSeconds = 60 }, 1050)
Runner.assertEq(boostProfile.ActiveBoosts.LuckMult, 5, "Higher-tier boost should upgrade multiplier")
Runner.assertEq(boostProfile.ActiveBoosts.LuckExpiresAt, 1110, "Higher-tier boost should reset expiry to now + DurationSeconds")
```

In `tests/test_configs.luau`, add `"CodesConfig"` to the config `order` list and verify:
```lua
local CodesConfig = cfg.CodesConfig
Runner.assertTrue(typeof(CodesConfig.List) == "table" and #CodesConfig.List >= 2, "CodesConfig.List should contain starter codes")
for _, entry in ipairs(CodesConfig.List) do
	Runner.assertTrue(typeof(entry.Code) == "string" and entry.Code == string.upper(entry.Code), "Code must be uppercase")
	Runner.assertTrue(typeof(entry.Label) == "string" and entry.Label ~= "", "Code must have non-empty Label")
	Runner.assertTrue((entry.Cash or 0) > 0 or entry.Boost ~= nil, "Code must grant Cash or a Boost")
end
Runner.assertTrue(CodesConfig.Get(" release ") ~= nil, "CodesConfig.Get should trim and uppercase")
Runner.assertEq(CodesConfig.Get("DOES_NOT_EXIST_999"), nil, "Unknown code should return nil")
```

- [ ] **Step 2: Run `lune run tests/test_shared.luau` and `lune run tests/test_configs.luau` to verify failure**

Run: `lune run tests/test_shared.luau && lune run tests/test_configs.luau`
Expected: FAIL (`ApplyTimedBoost` is nil / `CodesConfig` not found).

- [ ] **Step 3: Implement `Boosts.ApplyTimedBoost`, reuse it in `RewardService`, and create `CodesConfig.luau`**

In `src/ReplicatedStorage/Shared/Boosts.luau`, add after `Boosts.GetTimedMultiplier`:
```lua
function Boosts.ApplyTimedBoost(
	data: any,
	boostSpec: { Kind: string, Mult: number, DurationSeconds: number }?,
	nowEpoch: number?
)
	if typeof(data) ~= "table" or typeof(boostSpec) ~= "table" then
		return
	end
	if typeof(data.ActiveBoosts) ~= "table" then
		data.ActiveBoosts = { LuckMult = 1, LuckExpiresAt = 0, MoneyMult = 1, MoneyExpiresAt = 0, XpMult = 1, XpExpiresAt = 0 }
	end
	local now = nowEpoch or os.time()
	local multKey = boostSpec.Kind .. "Mult"
	local expKey = boostSpec.Kind .. "ExpiresAt"
	local curMult = data.ActiveBoosts[multKey] or 1
	local curExp = data.ActiveBoosts[expKey] or 0
	if curExp > now and curMult == boostSpec.Mult then
		data.ActiveBoosts[expKey] = curExp + boostSpec.DurationSeconds
	elseif curExp > now and curMult > boostSpec.Mult then
		local rem = curExp - now
		local bonus = math.floor(boostSpec.DurationSeconds * (boostSpec.Mult / curMult))
		data.ActiveBoosts[expKey] = now + rem + math.max(1, bonus)
	else
		data.ActiveBoosts[multKey] = boostSpec.Mult
		data.ActiveBoosts[expKey] = now + boostSpec.DurationSeconds
	end
end
```

In `src/ServerScriptService/RewardService.luau`, require `Boosts` (`local Shared = ReplicatedStorage:WaitForChild("Shared")`, `local Boosts = require(Shared:WaitForChild("Boosts"))`) and simplify `applyBoost` to:
```lua
local function applyBoost(data: any, boostSpec: any, now: number)
	Boosts.ApplyTimedBoost(data, boostSpec, now)
end
```

Create `src/ReplicatedStorage/Config/CodesConfig.luau`:
```lua
--!strict
export type CodeEntry = {
	Code: string,
	Active: boolean,
	Cash: number?,
	Boost: { Kind: "Luck" | "Money" | "Xp", Mult: number, DurationSeconds: number }?,
	Label: string,
}

local CodesConfig = {}

CodesConfig.List = {
	{
		Code = "RELEASE",
		Active = true,
		Cash = 500,
		Label = "$500 Cash",
	},
	{
		Code = "LUCK",
		Active = true,
		Boost = { Kind = "Luck", Mult = 2, DurationSeconds = 300 },
		Label = "2x Luck (5m)",
	},
	{
		Code = "SPEEDY",
		Active = true,
		Boost = { Kind = "Xp", Mult = 2, DurationSeconds = 300 },
		Label = "2x XP (5m)",
	},
} :: { CodeEntry }

CodesConfig.ByCode = {} :: { [string]: CodeEntry }
for _, entry in ipairs(CodesConfig.List) do
	CodesConfig.ByCode[string.upper(entry.Code)] = entry
end

function CodesConfig.Get(rawCode: any): CodeEntry?
	if typeof(rawCode) ~= "string" then
		return nil
	end
	local trimmed = string.upper((string.gsub(rawCode, "^%s*(.-)%s*$", "%1")))
	if trimmed == "" then
		return nil
	end
	return CodesConfig.ByCode[trimmed]
end

return CodesConfig
```

- [ ] **Step 4: Run tests to verify pass**

Run: `lune run tests/test_shared.luau && lune run tests/test_configs.luau && lune run tests/test_rewards_and_leaderboards.luau`
Expected: ALL SHARED TESTS PASSED, ALL CONFIG TESTS PASSED, ALL REWARD TESTS PASSED.

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/Boosts.luau src/ServerScriptService/RewardService.luau src/ReplicatedStorage/Config/CodesConfig.luau tests/test_shared.luau tests/test_configs.luau
git commit -m "feat: add shared Boosts.ApplyTimedBoost and CodesConfig"
```

---

### Task 2: `PlayerDataService` Settings Schema, `SettingsService` & `RollService` Auto Sell

**Files:**
- Modify: `src/ServerScriptService/PlayerDataService.luau:56-126`
- Create: `src/ServerScriptService/SettingsService.luau`
- Modify: `src/ServerScriptService/RollService.luau:1-62`
- Create: `tests/test_settings.luau`

**Interfaces:**
- Consumes: `PlayerDataService`, `GameConfig`, `RarityConfig`, `CodesConfig`, `Boosts`
- Produces:
  - `SettingsService.Init(dataService: any, onRewardsChangedFn: ((Player) -> ())?)`
  - `SettingsService.GetWalkSpeed(player: Player): number`
  - `SettingsService.ApplyWalkSpeed(player: Player)`
  - `SettingsService.UpdateSettings(player: Player, patch: any): { ok: boolean, settings: any?, error: string? }`
  - `SettingsService.RedeemCode(player: Player, rawCode: any): { ok: boolean, summary: string?, error: string? }`
  - `RollService` `pet.autoSold: boolean?`, `pet.autoSellValue: number?`

- [ ] **Step 1: Write `tests/test_settings.luau` covering Settings persistence, clamping, codes, and Auto Sell**

Create `tests/test_settings.luau`:
```lua
--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local configNames = {
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "TrailsConfig",
	"PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig",
	"MonetizationConfig", "RewardsConfig", "CodesConfig",
}
local configFolder: { [string]: any } = {}
for _, n in ipairs(configNames) do
	configFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Config/" .. n .. ".luau" }
end
function configFolder:WaitForChild(name: string) return configFolder[name] end

local sharedNames = { "Boosts", "SlopeMath", "RollMeterMath", "PetRoll", "NumberFormat" }
local sharedFolder: { [string]: any } = {}
for _, n in ipairs(sharedNames) do
	sharedFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Shared/" .. n .. ".luau" }
end
function sharedFolder:WaitForChild(name: string) return sharedFolder[name] end

local syncLog: { any } = {}
local remotesFolder: { [string]: any } = {
	Data_Sync = { FireClient = function(_, plr, data) table.insert(syncLog, { plr = plr, data = data }) end },
	Notify = { FireClient = function() end },
}
function remotesFolder:WaitForChild(name: string) return remotesFolder[name] end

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

local cache: { [string]: any } = {}
local function fakeRequire(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local env: { [string]: any } = {
				require = fakeRequire,
				script = { Name = target.Name, Parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder },
				game = {
					GetService = function(_, svc)
						if svc == "ReplicatedStorage" then return repStorage end
						if svc == "HttpService" then
							local n = 0
							return { GenerateGUID = function() n += 1; return "guid-" .. tostring(n) end }
						end
						error("Disabled service: " .. svc)
					end,
				},
			}
			cache[target._path] = Runner.loadLuau(target._path, env)
		end
		return cache[target._path]
	end
	error("Unexpected require: " .. tostring(target))
end

local serverEnv = {
	require = fakeRequire,
	game = {
		GetService = function(_, svc)
			if svc == "ReplicatedStorage" then return repStorage end
			if svc == "HttpService" then
				local n = 0
				return { GenerateGUID = function() n += 1; return "guid-" .. tostring(n) end }
			end
			if svc == "DataStoreService" then
				error("API disabled")
			end
			error("Disabled: " .. svc)
		end,
	},
}

local PlayerDataService = Runner.loadLuau("src/ServerScriptService/PlayerDataService.luau", serverEnv)
local SettingsService = Runner.loadLuau("src/ServerScriptService/SettingsService.luau", serverEnv)
local RollService = Runner.loadLuau("src/ServerScriptService/RollService.luau", serverEnv)

local rewardSyncCount = 0
SettingsService.Init(PlayerDataService, function()
	rewardSyncCount += 1
end)
RollService.Init(PlayerDataService)

local fakeHumanoid = { WalkSpeed = 24 }
local fakePlayer: any = {
	UserId = 42,
	Name = "TestPlayer",
	Character = {
		FindFirstChildOfClass = function(_, cls)
			return if cls == "Humanoid" then fakeHumanoid else nil
		end,
	},
	GetAttribute = function() return nil end,
	SetAttribute = function() end,
	IsDescendantOf = function() return true end,
}

PlayerDataService.LoadPlayer(fakePlayer)
local data = PlayerDataService.GetData(fakePlayer)
Runner.assertEq(data.Settings.WalkSpeed, 24, "Default WalkSpeed should be 24")
Runner.assertEq(data.Settings.MusicVolume, 100, "Default MusicVolume should be 100")
Runner.assertEq(data.Settings.SoundsVolume, 100, "Default SoundsVolume should be 100")
Runner.assertEq(data.Settings.Graphics, "High", "Default Graphics should be High")
Runner.assertEq(data.Settings.OtherAnimals, "Show", "Default OtherAnimals should be Show")
Runner.assertEq(data.Settings.YourAnimals, "Show", "Default YourAnimals should be Show")
Runner.assertEq(data.Settings.Cutscenes, "Full", "Default Cutscenes should be Full")

-- WalkSpeed clamping & live humanoid update
local resWsHigh = SettingsService.UpdateSettings(fakePlayer, { WalkSpeed = 99 })
Runner.assertTrue(resWsHigh.ok, "UpdateSettings WalkSpeed should succeed")
Runner.assertEq(data.Settings.WalkSpeed, 30, "WalkSpeed should clamp to 30")
Runner.assertEq(fakeHumanoid.WalkSpeed, 30, "Humanoid WalkSpeed should update live")

local resWsLow = SettingsService.UpdateSettings(fakePlayer, { WalkSpeed = 4 })
Runner.assertTrue(resWsLow.ok, "UpdateSettings low WalkSpeed should succeed")
Runner.assertEq(data.Settings.WalkSpeed, 16, "WalkSpeed should clamp to 16")

-- AutoSell toggling & All Off
local resAuto = SettingsService.UpdateSettings(fakePlayer, {
	AutoSellRarity = { rarity = "Common", enabled = true },
})
Runner.assertTrue(resAuto.ok, "AutoSell toggle should succeed")
Runner.assertEq(data.Settings.AutoSell.Common, true, "Common AutoSell should be true")

local resAllOff = SettingsService.UpdateSettings(fakePlayer, { AutoSellAllOff = true })
Runner.assertTrue(resAllOff.ok, "AutoSellAllOff should succeed")
Runner.assertEq(next(data.Settings.AutoSell), nil, "AutoSell should be empty after ALL OFF")

-- Code redemption
local moneyBefore = data.Money
local codeOk = SettingsService.RedeemCode(fakePlayer, " release ")
Runner.assertTrue(codeOk.ok, "RELEASE code should redeem")
Runner.assertEq(data.Money, moneyBefore + 500, "RELEASE should grant $500")

local codeDup = SettingsService.RedeemCode(fakePlayer, "RELEASE")
Runner.assertTrue(not codeDup.ok, "Duplicate code redemption must fail")

local codeLuck = SettingsService.RedeemCode(fakePlayer, "LUCK")
Runner.assertTrue(codeLuck.ok, "LUCK code should redeem")
Runner.assertTrue((data.ActiveBoosts.LuckMult or 1) >= 2, "LUCK should grant 2x Luck")
Runner.assertTrue(rewardSyncCount >= 1, "Code boost should trigger rewards sync callback")

-- Auto Sell on RollService: keeps NEW pet, auto-sells ALREADY DISCOVERED unmutated pet, keeps MUTATED pet
SettingsService.UpdateSettings(fakePlayer, { AutoSellRarity = { rarity = "Common", enabled = true } })
local start1 = RollService.StartRoll(fakePlayer, 0.9)
Runner.assertTrue(start1.ok, "StartRoll 1 should succeed")
-- Force deterministic Common unmutated pet for test
start1.pet.petId = "Test_Bunny"
start1.pet.rarity = "Common"
start1.pet.mutation = "None"
start1.pet.finalIncome = 10
data.DiscoveredPets["Test_Bunny"] = nil
local fin1 = RollService.FinishRoll(fakePlayer, start1.rollId)
Runner.assertTrue(fin1.ok and not fin1.pet.autoSold, "New undiscovered pet must NOT be auto-sold")
Runner.assertTrue(data.PetInventory[fin1.pet.uid] ~= nil, "New pet should be in PetInventory")

-- Second roll: same pet (now discovered), unmutated -> auto-sold!
local moneyPreSell = data.Money
local start2 = RollService.StartRoll(fakePlayer, 0.9)
start2.pet.petId = "Test_Bunny"
start2.pet.rarity = "Common"
start2.pet.mutation = "None"
start2.pet.finalIncome = 10
local fin2 = RollService.FinishRoll(fakePlayer, start2.rollId)
Runner.assertTrue(fin2.ok and fin2.pet.autoSold == true, "Already-discovered unmutated toggled rarity must auto-sell")
Runner.assertEq(data.PetInventory[fin2.pet.uid], nil, "Auto-sold pet must not enter PetInventory")
Runner.assertEq(data.Money, moneyPreSell + 200, "Auto-sold pet should grant 10 * 20 = $200")

-- Third roll: same pet (discovered), MUTATED -> kept!
local start3 = RollService.StartRoll(fakePlayer, 0.9)
start3.pet.petId = "Test_Bunny"
start3.pet.rarity = "Common"
start3.pet.mutation = "Golden"
start3.pet.finalIncome = 20
local fin3 = RollService.FinishRoll(fakePlayer, start3.rollId)
Runner.assertTrue(fin3.ok and not fin3.pet.autoSold, "Mutated pet must NOT be auto-sold")
Runner.assertTrue(data.PetInventory[fin3.pet.uid] ~= nil, "Mutated pet must stay in PetInventory")

print("ALL SETTINGS TESTS PASSED")
```

- [ ] **Step 2: Run `lune run tests/test_settings.luau` to verify failure**

Run: `lune run tests/test_settings.luau`
Expected: FAIL (`SettingsService.luau` does not exist).

- [ ] **Step 3: Update `PlayerDataService.luau`, create `SettingsService.luau`, and update `RollService.luau`**

In `src/ServerScriptService/PlayerDataService.luau`:
Add `Settings` and `RedeemedCodes` to `makeDefaultProfile()`:
```lua
		Settings = {
			MusicEnabled = true,
			MusicVolume = 100,
			SoundsEnabled = true,
			SoundsVolume = 100,
			WalkSpeed = GameConfig.WalkSpeed or 24,
			Graphics = "High",
			OtherAnimals = "Show",
			YourAnimals = "Show",
			Cutscenes = "Full",
			AutoSell = {},
		},
		RedeemedCodes = {},
```
And in `reconcile(saved)` (before `return saved`), clamp/sanitize `saved.Settings`:
```lua
	local s = saved.Settings
	s.MusicVolume = math.clamp(math.floor((tonumber(s.MusicVolume) or 100) + 0.5), 0, 100)
	s.SoundsVolume = math.clamp(math.floor((tonumber(s.SoundsVolume) or 100) + 0.5), 0, 100)
	s.WalkSpeed = math.clamp(math.floor((tonumber(s.WalkSpeed) or (GameConfig.WalkSpeed or 24)) + 0.5), 16, 30)
	if s.Graphics ~= "High" and s.Graphics ~= "Low" then
		s.Graphics = "High"
	end
	if s.OtherAnimals ~= "Show" and s.OtherAnimals ~= "Hide" then
		s.OtherAnimals = "Show"
	end
	if s.YourAnimals ~= "Show" and s.YourAnimals ~= "Hide" then
		s.YourAnimals = "Show"
	end
	if s.Cutscenes ~= "Full" and s.Cutscenes ~= "Short" then
		s.Cutscenes = "Full"
	end
	if typeof(s.AutoSell) ~= "table" then
		s.AutoSell = {}
	end
```

Create `src/ServerScriptService/SettingsService.luau`:
```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local CodesConfig = require(Config:WaitForChild("CodesConfig"))
local Boosts = require(Shared:WaitForChild("Boosts"))

local SettingsService = {}
SettingsService.MIN_WALK_SPEED = 16
SettingsService.MAX_WALK_SPEED = 30

local playerData: any = nil
local onRewardsChanged: ((Player) -> ())? = nil

function SettingsService.Init(dataService: any, rewardsChangedFn: ((Player) -> ())?)
	playerData = dataService
	onRewardsChanged = rewardsChangedFn
end

local function isFiniteNumber(v: any): boolean
	return typeof(v) == "number" and v == v and math.abs(v) ~= math.huge
end

function SettingsService.GetWalkSpeed(player: Player): number
	local fallback = math.clamp(GameConfig.WalkSpeed or 24, SettingsService.MIN_WALK_SPEED, SettingsService.MAX_WALK_SPEED)
	if not playerData or not player then
		return fallback
	end
	local data = playerData.GetData(player)
	local ws = if data and typeof(data.Settings) == "table" then data.Settings.WalkSpeed else nil
	if isFiniteNumber(ws) then
		return math.clamp(math.floor(ws + 0.5), SettingsService.MIN_WALK_SPEED, SettingsService.MAX_WALK_SPEED)
	end
	return fallback
end

function SettingsService.ApplyWalkSpeed(player: Player)
	if not player then
		return
	end
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and humanoid.WalkSpeed > 0 then
		humanoid.WalkSpeed = SettingsService.GetWalkSpeed(player)
	end
end

function SettingsService.UpdateSettings(player: Player, patch: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(patch) ~= "table" then
		return { ok = false, error = "Invalid settings payload" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof(data.Settings) ~= "table" then
		return { ok = false, error = "Settings missing" }
	end
	local s = data.Settings

	if typeof(patch.MusicEnabled) == "boolean" then
		s.MusicEnabled = patch.MusicEnabled
	end
	if isFiniteNumber(patch.MusicVolume) then
		s.MusicVolume = math.clamp(math.floor(patch.MusicVolume + 0.5), 0, 100)
	end
	if typeof(patch.SoundsEnabled) == "boolean" then
		s.SoundsEnabled = patch.SoundsEnabled
	end
	if isFiniteNumber(patch.SoundsVolume) then
		s.SoundsVolume = math.clamp(math.floor(patch.SoundsVolume + 0.5), 0, 100)
	end
	if isFiniteNumber(patch.WalkSpeed) then
		s.WalkSpeed = math.clamp(math.floor(patch.WalkSpeed + 0.5), SettingsService.MIN_WALK_SPEED, SettingsService.MAX_WALK_SPEED)
		SettingsService.ApplyWalkSpeed(player)
	end
	if patch.Graphics == "High" or patch.Graphics == "Low" then
		s.Graphics = patch.Graphics
	end
	if patch.OtherAnimals == "Show" or patch.OtherAnimals == "Hide" then
		s.OtherAnimals = patch.OtherAnimals
	end
	if patch.YourAnimals == "Show" or patch.YourAnimals == "Hide" then
		s.YourAnimals = patch.YourAnimals
	end
	if patch.Cutscenes == "Full" or patch.Cutscenes == "Short" then
		s.Cutscenes = patch.Cutscenes
	end
	if patch.AutoSellAllOff == true then
		s.AutoSell = {}
	elseif typeof(patch.AutoSellRarity) == "table" then
		local rName = patch.AutoSellRarity.rarity
		local enabled = patch.AutoSellRarity.enabled
		if typeof(rName) == "string" and RarityConfig.ByName[rName] ~= nil and typeof(enabled) == "boolean" then
			if typeof(s.AutoSell) ~= "table" then
				s.AutoSell = {}
			end
			if enabled then
				s.AutoSell[rName] = true
			else
				s.AutoSell[rName] = nil
			end
		end
	end

	playerData.SyncPlayer(player)
	return { ok = true, settings = s }
end

function SettingsService.RedeemCode(player: Player, rawCode: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(rawCode) ~= "string" or #rawCode > 32 then
		return { ok = false, error = "Invalid code" }
	end
	local entry = CodesConfig.Get(rawCode)
	if not entry or entry.Active ~= true then
		return { ok = false, error = "Invalid or expired code" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof(data.RedeemedCodes) ~= "table" then
		data.RedeemedCodes = {}
	end
	if data.RedeemedCodes[entry.Code] == true then
		return { ok = false, error = "Code already redeemed!" }
	end

	data.RedeemedCodes[entry.Code] = true
	if typeof(entry.Cash) == "number" and entry.Cash > 0 then
		data.Money = (data.Money or 0) + math.floor(entry.Cash)
	end
	if entry.Boost ~= nil then
		Boosts.ApplyTimedBoost(data, entry.Boost, os.time())
	end

	playerData.SyncPlayer(player)
	if entry.Boost ~= nil and onRewardsChanged then
		onRewardsChanged(player)
	end
	return { ok = true, summary = entry.Label }
end

return SettingsService
```

In `src/ServerScriptService/RollService.luau` inside `finalizeRoll(player, rollId)`:
Replace lines 43-56 with:
```lua
	local pet = pending.petRecord
	if typeof(data.DiscoveredPets) ~= "table" then
		data.DiscoveredPets = {}
	end
	local alreadyDiscovered = data.DiscoveredPets[pet.petId] == true
	local isUnmutated = (pet.mutation == nil or pet.mutation == "None")
	local autoSellMap = if typeof(data.Settings) == "table" then data.Settings.AutoSell else nil
	local shouldAutoSell = typeof(autoSellMap) == "table"
		and autoSellMap[pet.rarity] == true
		and alreadyDiscovered
		and isUnmutated

	data.DiscoveredPets[pet.petId] = true
	data.TotalEggsRolled = (data.TotalEggsRolled or 0) + 1
	local oneIn = pet.oneIn or 1
	local isNewBestLuck = oneIn > (data.BestLuckOneIn or 0)
	if isNewBestLuck then
		data.BestLuckOneIn = oneIn
		data.BestLuckPetName = pet.name or ""
	end

	if shouldAutoSell then
		local sellMult = if GameConfig.Economy and GameConfig.Economy.SellMultiplier then GameConfig.Economy.SellMultiplier else 20
		local baseVal = math.max(5, math.floor((pet.finalIncome or 0) * sellMult))
		local cashMult = Boosts.GetPlayerCashMultiplier(player, data)
		local sellValue = math.floor(baseVal * cashMult)
		data.Money = (data.Money or 0) + sellValue
		pet.autoSold = true
		pet.autoSellValue = sellValue
	else
		data.PetInventory[pet.uid] = pet
	end

	playerData.SyncPlayer(player)
```

- [ ] **Step 4: Run `tests/test_settings.luau` and existing server tests**

Run: `lune run tests/test_settings.luau && lune run tests/test_server_core.luau && lune run tests/test_roll_and_plots.luau`
Expected: ALL SETTINGS TESTS PASSED, ALL SERVER CORE TESTS PASSED, ALL ROLL AND PLOT TESTS PASSED.

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/PlayerDataService.luau src/ServerScriptService/SettingsService.luau src/ServerScriptService/RollService.luau tests/test_settings.luau
git commit -m "feat: add SettingsService, settings persistence, codes, and RollService auto-sell"
```

---

### Task 3: Wire `SettingsService` Remotes & `WalkSpeed` in `ServerMain.server.luau` and `build_place.py`

**Files:**
- Modify: `src/ServerScriptService/ServerMain.server.luau:12-27, 248-274, 308-333`
- Modify: `build_place.py:1682-1691`

**Interfaces:**
- Consumes: `SettingsService.Init`, `SettingsService.UpdateSettings`, `SettingsService.RedeemCode`, `SettingsService.GetWalkSpeed`
- Produces: RemoteFunctions `Settings_Update`, `Settings_RedeemCode`

- [ ] **Step 1: Update `src/ServerScriptService/ServerMain.server.luau`**

1. Require and initialize `SettingsService`:
```lua
local SettingsService = require(script.Parent:WaitForChild("SettingsService"))
```
And after `LeaderboardService.Init(PlayerDataService)` (once `syncRewards` is declared or passing a forward wrapper `function(p) syncRewards(p) end`):
```lua
SettingsService.Init(PlayerDataService, function(player: Player)
	syncRewards(player)
end)
```
2. Bind remotes next to `Rewards_*` (`bindRF`):
```lua
bindRF("Settings_Update", function(player, patch)
	return SettingsService.UpdateSettings(player, patch)
end)

bindRF("Settings_RedeemCode", function(player, rawCode)
	return SettingsService.RedeemCode(player, rawCode)
end)
```
3. In `spawnAtSummit`, replace `humanoid.WalkSpeed = GameConfig.WalkSpeed` with:
```lua
	if humanoid then
		humanoid.WalkSpeed = SettingsService.GetWalkSpeed(player)
	end
```

- [ ] **Step 2: Add `Settings_Update` and `Settings_RedeemCode` to `build_place.py`**

In `build_place.py` inside `Remotes` `RemoteFunction` tuple (around line 1687):
```python
        "Rewards_GetState", "Rewards_ClaimGift", "Rewards_ClaimDaily",
        "Settings_Update", "Settings_RedeemCode",
```

- [ ] **Step 3: Check `build_place.py` syntax**

Run: `python3 -m py_compile build_place.py`
Expected: exits 0 cleanly.

- [ ] **Step 4: Commit**

```bash
git add src/ServerScriptService/ServerMain.server.luau build_place.py
git commit -m "feat: wire Settings remotes and persisted WalkSpeed in ServerMain and build_place"
```

---

### Task 4: `ClientAudio` Helper & `RollController` / `TrainingController` Integration

**Files:**
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/ClientAudio.luau`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau:32-60, 929-935, 1122-1127, 1376-1580`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau:42-70`
- Modify: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `ClientState.Data.Settings`, `SoundsConfig`
- Produces:
  - `ClientAudio.GetMusicVolume(): number`
  - `ClientAudio.GetSoundsMultiplier(): number`
  - `ClientAudio.ApplyMusicVolume()`
  - `ClientAudio.PlaySound(name: string, volumeOverride: number?, pitchOverride: number?)`

- [ ] **Step 1: Add `ClientAudio.luau` to `tests/test_client_compile.luau` `CLIENT_FILES`**

In `tests/test_client_compile.luau`, add `"ClientAudio.luau"` to `CLIENT_FILES` (right after `"ClientState.luau"`).

- [ ] **Step 2: Run `lune run tests/test_client_compile.luau` to verify failure**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL (`Missing client file: .../ClientAudio.luau`).

- [ ] **Step 3: Create `ClientAudio.luau` and wire it into `RollController.luau` & `TrainingController.luau`**

Create `src/StarterPlayer/StarterPlayerScripts/Client/ClientAudio.luau`:
```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Config = ReplicatedStorage:WaitForChild("Config")
local SoundsConfig = require(Config:WaitForChild("SoundsConfig"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local BASE_BGM_VOLUME = 0.22

local ClientAudio = {}

local function getSettings(): { [string]: any }?
	local data = ClientState.Data
	if typeof(data) == "table" and typeof(data.Settings) == "table" then
		return data.Settings
	end
	return nil
end

function ClientAudio.GetMusicVolume(): number
	local s = getSettings()
	if not s then
		return BASE_BGM_VOLUME
	end
	if s.MusicEnabled == false then
		return 0
	end
	local pct = math.clamp(tonumber(s.MusicVolume) or 100, 0, 100) / 100
	return BASE_BGM_VOLUME * pct
end

function ClientAudio.GetSoundsMultiplier(): number
	local s = getSettings()
	if not s then
		return 1
	end
	if s.SoundsEnabled == false then
		return 0
	end
	return math.clamp(tonumber(s.SoundsVolume) or 100, 0, 100) / 100
end

function ClientAudio.ApplyMusicVolume()
	local musicFolder = ReplicatedStorage:FindFirstChild("Music")
	local bgm = if musicFolder then musicFolder:FindFirstChild("Music") else nil
	if bgm and bgm:IsA("Sound") then
		bgm.Volume = ClientAudio.GetMusicVolume()
	end
end

function ClientAudio.PlaySound(name: string, volumeOverride: number?, pitchOverride: number?)
	local mult = ClientAudio.GetSoundsMultiplier()
	if mult <= 0 then
		return
	end
	local entry = SoundsConfig.Get(name)
	if not entry then
		return
	end
	local snd = Instance.new("Sound")
	snd.Name = "SFX_" .. name
	snd.SoundId = entry.SoundId
	snd.Volume = (volumeOverride or entry.Volume) * mult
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
	snd.Ended:Once(function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
	snd:Play()
	task.delay(6, function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
end

return ClientAudio
```

Update `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau`:
- Require `local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))` (and remove unused `SoundService`/`SoundsConfig` if unused elsewhere).
- Replace `playSound(...)` body with `ClientAudio.PlaySound(name, volumeOverride, pitchOverride)`.

Update `src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau`:
- Require `local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))`.
- Replace `playRollSound(...)` body with `ClientAudio.PlaySound(name, volumeOverride, pitchOverride)`.
- At line 932 (`throwSfx.Volume = 0.45`): scale by `ClientAudio.GetSoundsMultiplier()`:
  ```lua
  local sfxMult = ClientAudio.GetSoundsMultiplier()
  if throwSfx and throwSfx:IsA("Sound") and sfxMult > 0 then
      throwSfx.Volume = 0.45 * sfxMult
      throwSfx:Play()
  end
  ```
- At line 1122 (`local finishRes = RollFinish:InvokeServer(res.rollId)`): merge `autoSold` / `autoSellValue` onto `res.pet`:
  ```lua
  if finishRes.pet and typeof(finishRes.pet) == "table" then
      res.pet.autoSold = finishRes.pet.autoSold
      res.pet.autoSellValue = finishRes.pet.autoSellValue
  end
  ```
- Support `Short` cutscene mode (`local isShortCutscene = typeof(ClientState.Data.Settings) == "table" and ClientState.Data.Settings.Cutscenes == "Short"`):
  - Before Phase 2 loop (`if not skipRequested then`): if `isShortCutscene`, set `skipRequested = true` so the wobble/crack loop is skipped immediately!
  - In Phase 3 Reveal Card:
    - Set `hatchBody.Text = ("Zone: %s  |  $%s/s"):format(res.zoneName, NumberFormat.Format(res.pet.finalIncome)) .. (if res.pet.autoSold then ("  •  AUTO-SOLD +$" .. NumberFormat.Format(res.pet.autoSellValue or 0)) else "")`
    - When `isShortCutscene` is true, skip the 1.1s mystery letter-by-letter animation by setting `revealStart = os.clock() - 1.1` (or initializing `t = 1.1` on first frame) so `lockedIn` triggers immediately on frame 1, showing the animal right away while still allowing click-to-continue after `EggHatchMath.DEFAULT_SKIP_DELAY` (or auto-closing after `2.2s`), and firing `ClientState.Notify("Auto-sold for $" .. NumberFormat.Format(res.pet.autoSellValue or 0), UIStyle.Colors.MoneyText)` if `res.pet.autoSold`.

- [ ] **Step 4: Run `lune run tests/test_client_compile.luau`**

Run: `lune run tests/test_client_compile.luau`
Expected: ALL CLIENT COMPILE & STATE TESTS PASSED.

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/ClientAudio.luau src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau tests/test_client_compile.luau
git commit -m "feat: add ClientAudio, short cutscene mode, and auto-sell reveal banner"
```

---

### Task 5: `SettingsController` Modal & Live Client Effects

**Files:**
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/SettingsController.luau`
- Modify: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `ClientState`, `ClientAudio`, `UIStyle`, `IconImages`, `RarityConfig`, `Remotes.Settings_Update`, `Remotes.Settings_RedeemCode`
- Produces: `SettingsController.Init(rootGui: ScreenGui): () -> ()` (returns `toggleSettings`)

- [ ] **Step 1: Add `"SettingsController.luau"` to `tests/test_client_compile.luau`**

Add `"SettingsController.luau"` to `CLIENT_FILES` in `tests/test_client_compile.luau`.

- [ ] **Step 2: Run `lune run tests/test_client_compile.luau` to verify failure**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL (`Missing client file: .../SettingsController.luau`).

- [ ] **Step 3: Implement `SettingsController.luau`**

Create `src/StarterPlayer/StarterPlayerScripts/Client/SettingsController.luau` with:
- Header matching the reference screenshots: `580x440` centered modal, blue-gray gradient header (`Color3.fromRGB(145, 166, 206)` -> `Color3.fromRGB(108, 128, 172)`), `IconImages.Settings` gear on the left (`44x44`), `"Settings"` title, glossy red `[X]` button on the right.
- `ScrollingFrame` (`AutomaticCanvasSize = Y`, `UIListLayout` with `Padding = UDim.new(0, 8)`) containing the 9 bordered setting cards (`Color3.fromRGB(32, 38, 46)` -> `Color3.fromRGB(22, 26, 32)`):
  1. **Music**: Vector pink note icon (drawn with Frames/Corners, zero inline `rbxassetid://`), `"Music"`, yellow `%` readout, `ON`/`OFF` button, `[-]` green-filled slider `[+]` (`0–100%`, `5%` step on `-/+`).
  2. **Sounds**: Vector speaker icon, `"Sounds"`, yellow `%` readout, `ON`/`OFF` button, `[-]` green-filled slider `[+]` (`0–100%`, `5%` step on `-/+`).
  3. **Walk Speed**: Vector sneaker icon, `"Walk Speed"`, yellow integer readout (`16–30`), `[-]` green-filled slider `[+]` (`1` step on `-/+`).
  4. **Graphics**: Vector lightning bolt icon, `"Graphics"` + `"Pick LOW if the game lags: no shadows or particles."`, `[HIGH]` `[LOW]` toggle buttons.
  5. **Other Animals**: Vector green leaf/animal icon, `"Other Animals"` + `"Hide other players' animals if the game lags."`, `[SHOW]` `[HIDE]` toggle buttons.
  6. **Your Animals**: Vector green leaf/animal icon, `"Your Animals"` + `"Hide the animals in your own plot. They still earn money."`, `[SHOW]` `[HIDE]` toggle buttons.
  7. **Cutscenes**: Vector fast-forward icon, `"Cutscenes"` + `"SHORT: no 1 in X count, your animal shows right away."`, `[FULL]` `[SHORT]` toggle buttons.
  8. **Auto Sell**: `IconImages.Cash` icon, `"Auto Sell"` + `"Rolls of the rarities you pick sell straight away. New and mutated animals are kept."`, `5`-column `UIGridLayout` of all 13 `RarityConfig.List` buttons + red `[ALL OFF]` button.
  9. **Codes**: Vector golden ticket icon, `"Codes"`, dark `TextBox` (`PlaceholderText = "Enter code"`), green `[REDEEM]` button calling `Settings_RedeemCode` and notifying result via `ClientState.Notify`.
- Live effects applied on `ClientState.OnChanged` and `Workspace` `DescendantAdded`:
  - `ClientAudio.ApplyMusicVolume()`
  - `Lighting.GlobalShadows = (graphics == "High")`; when `"Low"`, track & disable `ParticleEmitter` and `Trail` instances in `Workspace` (restoring previous `Enabled` state when switched back to `"High"`).
  - For `Workspace.Plots`: check each `Plot_*`'s `OwnerUserId` attribute against `Players.LocalPlayer.UserId`. Hide/show `PetVisual` `BasePart.LocalTransparencyModifier`, `Highlight.Enabled`, and pad `BillboardGui.Enabled` according to `YourAnimals` / `OtherAnimals`.
- Return `function() panel.Visible = not panel.Visible end`.

- [ ] **Step 4: Run `lune run tests/test_client_compile.luau`**

Run: `lune run tests/test_client_compile.luau`
Expected: ALL CLIENT COMPILE & STATE TESTS PASSED.

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/SettingsController.luau tests/test_client_compile.luau
git commit -m "feat: add SettingsController modal and live Graphics/Animal-visibility effects"
```

---

### Task 6: Topbar `CLAIM!` + Gear (`RewardsController`), `PowerCog` Presets (`HUDController`), `ClientMain` Wiring & Full Place Build

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/RewardsController.luau:253-350`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau:315-485, 650-665`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau:20-74`

**Interfaces:**
- Consumes: `SettingsController.Init`, `ClientAudio.ApplyMusicVolume`
- Produces: Restyled topbar `CLAIM!` pill + adjacent `SettingsHudButton`; streamlined `PowerCog` popover with `25%`/`50%`/`75%`/`100%` preset buttons.

- [ ] **Step 1: Restyle `ClaimHudButton` & add `SettingsHudButton` in `RewardsController.luau`**

Update `RewardsController.Init(rootGui: ScreenGui, optionalTopbarGui: ScreenGui?, openSettingsFn: (() -> ())?)`:
- Restyle `ClaimHudButton`:
  - `Size = UDim2.fromOffset(122, 44)`, `Position = UDim2.fromOffset(172, 12)`
  - `BackgroundColor3 = Color3.fromRGB(18, 19, 22)`, `BackgroundTransparency = 0.14`, `AutoButtonColor = false`
  - `UIStyle.Corner(claimBtn, 0, 0.5)` (capsule), `UIStyle.Stroke(claimBtn, 1.5, Color3.fromRGB(255, 255, 255), 0.88)`
  - `UIStyle.AddBounce(claimBtn, 1.06, 0.94)`
  - `GiftIcon` (`26x26`, `Position = UDim2.fromOffset(12, 9)`) + white `"CLAIM!"` text (`Position = UDim2.fromOffset(44, 6)`, `Size = UDim2.new(1, -56, 0.72, 0)`)
  - `ClaimBadge`: `24x24` light off-white circle (`Color3.fromRGB(242, 248, 242)`), `Position = UDim2.new(1, 6, 0, -4)`, `UIStyle.Stroke(claimBadge, 2, UIStyle.Colors.StrokeDark)`, dark label (`Color3.fromRGB(18, 22, 26)`).
- Add `SettingsHudButton`:
  - `Size = UDim2.fromOffset(44, 44)`, `Position = UDim2.fromOffset(302, 12)`
  - `BackgroundColor3 = Color3.fromRGB(18, 19, 22)`, `BackgroundTransparency = 0.14`, `AutoButtonColor = false`, `Text = ""`
  - `UIStyle.Corner(settingsBtn, 0, 0.5)`, `UIStyle.Stroke(settingsBtn, 1.5, Color3.fromRGB(255, 255, 255), 0.88)`
  - Centered white gear `ImageLabel` (`IconImages.Settings`, `Size = UDim2.fromOffset(26, 26)`, `ImageColor3 = Color3.new(1, 1, 1)`)
  - `UIStyle.AddBounce(settingsBtn, 1.08, 0.92)`
  - `settingsBtn.MouseButton1Click:Connect(function() if openSettingsFn then openSettingsFn() end end)`
- Shift `boostStrip.Position = UDim2.fromOffset(356, 22)`.

- [ ] **Step 2: Update `HUDController.luau` `PowerCog` popover with `25%`/`50%`/`75%`/`100%` presets**

In `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau`:
- Remove `popPlotLbl` and `muteBtn` from `SettingsPopover` (and adjust `settingsPopup.Size = UDim2.fromOffset(252, 168)`, `Position = UDim2.fromOffset(0, -176)`).
- Replace lines 447-478 with a preset button row (`PresetRow`, `Position = UDim2.fromOffset(10, 126)`, `Size = UDim2.new(1, -20, 0, 30)`) using `UIListLayout` (`FillDirection = Horizontal`, `Padding = UDim.new(0, 6)`), containing 4 buttons (`25%`, `50%`, `75%`, `100%`):
  - `frac = 0.25, 0.50, 0.75, 1.00`.
  - Clicking a preset computes `chosenPower = if frac >= 1 then 0 else math.floor(minP + frac * (maxP - minP) + 0.5)`, updates `sliderFill`, `sliderHeaderLbl`, `sliderTargetLbl`, highlights the active preset gradient (`BlueA/BlueB` vs dark slate `Color3.fromRGB(48, 52, 64)`/`Color3.fromRGB(32, 36, 46)`), and calls `SetThrowPowerRF:InvokeServer(chosenPower)`.
  - Update preset highlight inside `refresh(data)` and `applySliderX`.

- [ ] **Step 3: Wire `SettingsController` and `ClientAudio` in `ClientMain.client.luau`**

In `src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau`:
- Require `ClientAudio` and `SettingsController`.
- `local toggleSettings = SettingsController.Init(rootGui)`
- `RewardsController.Init(rootGui, claimTopbarGui, toggleSettings)`
- Update `bgm.Volume = ClientAudio.GetMusicVolume()` on startup and subscribe `ClientState.OnChanged(ClientAudio.ApplyMusicVolume)`.

- [ ] **Step 4: Run all Lune tests, rebuild `.rbxlx`, and run `verify_place.py`**

Run:
```bash
lune run tests/test_configs.luau && lune run tests/test_shared.luau && lune run tests/test_client_compile.luau && lune run tests/test_settings.luau && lune run tests/test_server_core.luau && lune run tests/test_roll_and_plots.luau && lune run tests/test_rewards_and_leaderboards.luau && python3 build_place.py && python3 tests/verify_place.py
```
Expected: All Lune test suites pass, `RollAnEggDownAMountain.rbxlx` builds cleanly, and `verify_place.py` passes.

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/RewardsController.luau src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau RollAnEggDownAMountain.rbxlx
git commit -m "feat: restyle topbar CLAIM! + Settings gear and add PowerCog presets"
```
