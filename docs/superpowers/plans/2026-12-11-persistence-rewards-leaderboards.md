# Persistence, Plot Owner Card, Free Gifts / Daily Rewards & East-Wall Leaderboards Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Harden cross-session DataStore persistence and 8-hour offline earnings, add a floating Plot Owner Card (`Avatar + Name + $/s`), implement the `CLAIM!` Free Gifts + 7-day Daily Rewards + Boosts/Lucky Throws loop, and mount 3 global OrderedDataStore leaderboards (`Top Money`, `Luckiest Roll`, `Most Eggs Rolled`) on the East wall of Summit Plaza.

**Architecture:** All progression, timers, boosts, offline earnings, and leaderboard scoring remain server-authoritative inside `src/ServerScriptService/*` (`PlayerDataService`, `RewardService`, `LeaderboardService`, `RollService`, `PlotService`, `TrainingService`). Shared math/config modules (`RewardsConfig`, `GameConfig`, `Boosts`, `PetRoll`) keep client and server aligned without duplicating formulas, and `build_place.py` embeds the East-wall leaderboard models, Plot Owner billboards, and new remotes into `RollAnEggDownAMountain.rbxlx` + `build/*.rbxmx`.

**Tech Stack:** Roblox Luau (`--!strict`), Lune (`lune run tests/*.luau`) for headless unit/compile tests, Python 3 (`build_place.py`, `tests/verify_place.py`) for `.rbxlx`/`.rbxmx` generation and structural verification.

## Global Constraints

- Client scripts under `src/StarterPlayer/StarterPlayerScripts/Client/` MUST NOT contain literal `rbxassetid://` strings (enforced by `tests/test_client_compile.luau`); put any image IDs in `src/ReplicatedStorage/Config/IconImages.luau`.
- Primary DataStore keys MUST use `"User_" .. tostring(player.UserId)` with `{ player.UserId }` passed as `userIds` metadata on `UpdateAsync` (and migrate legacy `"player_" .. tostring(player.UserId)` saves on load).
- Never overwrite an existing DataStore record when initial `GetAsync` failed (`loadSucceeded[uid] == false`).
- Offline plot earnings are capped at `8 * 3600` seconds (`GameConfig.OfflineEarningsMaxSeconds`) and use base plot `$/s` (excluding timed `2x Money` potions).
- Free Gift slot unlock cadence is `[0, 120, 240, 420, 660, 840, 1140, 1740]` seconds per session; Daily Rewards use a 24h (`86400s`) cooldown and 48h (`172800s`) streak grace window across Days 1–7.
- Three East-wall global leaderboards (`Leaderboard_TopMoney`, `Leaderboard_LuckiestRoll`, `Leaderboard_MostEggs`) use `OrderedDataStore` keys `LB_TopMoney_v1`, `LB_LuckiestRoll_v1`, `LB_MostEggs_v1` mounted at `X = 117.5`, `Z = -52, -30, -8` facing `-X`.
- All existing test suites (`for f in tests/test_*.luau; do lune run "$f"; done` and `python3 tests/verify_place.py`) must continue passing after every task.

---

### Task 1: Configs (`GameConfig`, `RewardsConfig`), `PetRoll` Odds & `Boosts` Timed Multipliers

**Files:**
- Modify: `src/ReplicatedStorage/Config/GameConfig.luau`
- Create: `src/ReplicatedStorage/Config/RewardsConfig.luau`
- Modify: `src/ReplicatedStorage/Shared/PetRoll.luau`
- Modify: `src/ReplicatedStorage/Shared/Boosts.luau`
- Test: `tests/test_configs.luau`, `tests/test_shared.luau`

**Interfaces:**
- Consumes: `TrailsConfig.Get`, `MutationsConfig`, `PetsConfig`, `AreasConfig`, `SlopeMath`.
- Produces:
  - `GameConfig.OfflineEarningsMaxSeconds = 28800`
  - `GameConfig.LeaderboardRefreshInterval = 60`
  - `RewardsConfig.FreeGifts` (8 entries), `RewardsConfig.DailyRewards` (7 entries), `RewardsConfig.ComputeCashReward(spec, plotIncomePerSec)`
  - `PetRoll.RollForDistance(...)` adds `oneIn: number` to every returned pet table (`>= 1`).
  - `Boosts.GetTimedMultiplier(data, kind, nowEpoch?) -> number`
  - `Boosts.GetPlayerCashMultiplier(player, data?, nowEpoch?) -> number`
  - `Boosts.GetPlayerXpMultiplier(player, data?, nowEpoch?) -> number`
  - `Boosts.GetLuckRolls(player, data?, nowEpoch?) -> number`

- [ ] **Step 1: Write failing tests in `tests/test_configs.luau` and `tests/test_shared.luau`**

Append to `tests/test_configs.luau` (and add `"RewardsConfig"` to `order` in `loadConfigTree()`):
```lua
-- 8. Offline/Leaderboard GameConfig & RewardsConfig
Runner.assertEq(cfg.GameConfig.OfflineEarningsMaxSeconds, 28800, "OfflineEarningsMaxSeconds is 8 hours")
Runner.assertEq(cfg.GameConfig.LeaderboardRefreshInterval, 60, "LeaderboardRefreshInterval is 60s")
Runner.assertEq(#cfg.RewardsConfig.FreeGifts, 8, "Expected 8 FreeGifts")
Runner.assertEq(cfg.RewardsConfig.FreeGifts[1].UnlockSeconds, 0, "FreeGift 1 unlocks immediately")
Runner.assertEq(cfg.RewardsConfig.FreeGifts[8].UnlockSeconds, 1740, "FreeGift 8 unlocks at 29m")
Runner.assertEq(#cfg.RewardsConfig.DailyRewards, 7, "Expected 7 DailyRewards")
Runner.assertEq(cfg.RewardsConfig.ComputeCashReward({ BaseMin = 1000, IncomeSeconds = 60 }, 5), 1000, "Cash reward respects BaseMin")
Runner.assertEq(cfg.RewardsConfig.ComputeCashReward({ BaseMin = 1000, IncomeSeconds = 60 }, 100), 6000, "Cash reward scales with plot $/s")
```

Append to `tests/test_shared.luau`:
```lua
-- PetRoll oneIn field on every roll
local oneInSample = PetRoll.RollForDistance(AreasConfig.StartGap, 1, Random.new(17))
Runner.assertTrue(typeof(oneInSample.oneIn) == "number" and oneInSample.oneIn >= 1, "RollForDistance always returns oneIn >= 1")

-- Boosts timed multipliers (backward-compatible with 1-arg calls)
local Boosts = customRequire(sharedFolder.Boosts)
local fakePlr = {
	GetAttribute = function(_, k: string)
		if k == "GamepassXpMult" then return 2 end
		if k == "GamepassCashMult" then return 2 end
		if k == "GamepassLuckMult" then return 2 end
		return nil
	end,
}
local boostData = {
	EquippedTrail = "StarterTrail",
	ActiveBoosts = {
		LuckMult = 5,
		LuckExpiresAt = 2000,
		MoneyMult = 2,
		MoneyExpiresAt = 2000,
		XpMult = 2,
		XpExpiresAt = 2000,
	},
}
Runner.assertEq(Boosts.GetTimedMultiplier(boostData, "Luck", 1500), 5, "Active timed LuckMult is 5x before expiry")
Runner.assertEq(Boosts.GetTimedMultiplier(boostData, "Luck", 2000), 1, "Expired timed LuckMult returns 1x")
Runner.assertEq(Boosts.GetPlayerCashMultiplier(fakePlr, boostData, 1500), 4, "Cash mult combines gamepass (2x) * timed (2x)")
Runner.assertEq(Boosts.GetPlayerXpMultiplier(fakePlr, boostData, 1500), 4, "XP mult combines gamepass (2x) * timed (2x)")
Runner.assertEq(Boosts.GetLuckRolls(fakePlr, boostData, 1500), 10, "Luck rolls combine gamepass (2x) * timed (5x)")
Runner.assertEq(Boosts.GetLuckRolls(fakePlr), 2, "1-arg GetLuckRolls remains backward compatible")
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `lune run tests/test_configs.luau && lune run tests/test_shared.luau`
Expected: FAIL (`RewardsConfig` not found / `OfflineEarningsMaxSeconds` nil / `GetTimedMultiplier` nil).

- [ ] **Step 3: Update `GameConfig.luau`, create `RewardsConfig.luau`, update `PetRoll.luau` & `Boosts.luau`**

In `src/ReplicatedStorage/Config/GameConfig.luau`, add near the top of the returned table (right after `AutoSaveInterval = 60,`):
```lua
	OfflineEarningsMaxSeconds = 8 * 3600,
	LeaderboardRefreshInterval = 60,
```

Create `src/ReplicatedStorage/Config/RewardsConfig.luau`:
```lua
--!strict
export type CashSpec = {
	BaseMin: number,
	IncomeSeconds: number,
}

export type BoostSpec = {
	Kind: "Luck" | "Money" | "Xp",
	Mult: number,
	DurationSeconds: number,
}

export type LuckyThrowSpec = {
	Tier: "x10" | "x50",
	Count: number,
}

export type GiftEntry = {
	Slot: number,
	UnlockSeconds: number,
	IconType: "Cash" | "Luck" | "Money" | "Xp" | "LuckyThrow",
	Label: string,
	Cash: CashSpec?,
	Boost: BoostSpec?,
	LuckyThrows: LuckyThrowSpec?,
}

export type DailyEntry = {
	Day: number,
	IconType: "Cash" | "Luck" | "Money" | "Xp" | "LuckyThrow" | "Mega",
	Label: string,
	Cash: CashSpec?,
	Boosts: { BoostSpec }?,
	LuckyThrows: LuckyThrowSpec?,
}

local RewardsConfig = {}

RewardsConfig.DAILY_COOLDOWN_SECONDS = 86400
RewardsConfig.DAILY_GRACE_SECONDS = 172800

RewardsConfig.FreeGifts = {
	{
		Slot = 1,
		UnlockSeconds = 0,
		IconType = "Cash",
		Label = "$1K",
		Cash = { BaseMin = 1000, IncomeSeconds = 60 },
	},
	{
		Slot = 2,
		UnlockSeconds = 120,
		IconType = "Luck",
		Label = "2x Luck 3 min",
		Boost = { Kind = "Luck", Mult = 2, DurationSeconds = 180 },
	},
	{
		Slot = 3,
		UnlockSeconds = 240,
		IconType = "Cash",
		Label = "$1.6K",
		Cash = { BaseMin = 1600, IncomeSeconds = 120 },
	},
	{
		Slot = 4,
		UnlockSeconds = 420,
		IconType = "Money",
		Label = "2x Money 5 min",
		Boost = { Kind = "Money", Mult = 2, DurationSeconds = 300 },
	},
	{
		Slot = 5,
		UnlockSeconds = 660,
		IconType = "Xp",
		Label = "2x XP 5 min",
		Boost = { Kind = "Xp", Mult = 2, DurationSeconds = 300 },
	},
	{
		Slot = 6,
		UnlockSeconds = 840,
		IconType = "Cash",
		Label = "$5K",
		Cash = { BaseMin = 5000, IncomeSeconds = 300 },
	},
	{
		Slot = 7,
		UnlockSeconds = 1140,
		IconType = "LuckyThrow",
		Label = "Lucky Throw (10x Luck)",
		LuckyThrows = { Tier = "x10", Count = 1 },
	},
	{
		Slot = 8,
		UnlockSeconds = 1740,
		IconType = "Money",
		Label = "2x Money 10 min\n2 Lucky Throws (10x)",
		Boost = { Kind = "Money", Mult = 2, DurationSeconds = 600 },
		LuckyThrows = { Tier = "x10", Count = 2 },
	},
} :: { GiftEntry }

RewardsConfig.DailyRewards = {
	{
		Day = 1,
		IconType = "Cash",
		Label = "$2.5K",
		Cash = { BaseMin = 2500, IncomeSeconds = 180 },
	},
	{
		Day = 2,
		IconType = "Luck",
		Label = "2x Luck 5 min",
		Boosts = {
			{ Kind = "Luck", Mult = 2, DurationSeconds = 300 },
		},
	},
	{
		Day = 3,
		IconType = "LuckyThrow",
		Label = "$6K\n2 Lucky Throws (10x)",
		Cash = { BaseMin = 6000, IncomeSeconds = 360 },
		LuckyThrows = { Tier = "x10", Count = 2 },
	},
	{
		Day = 4,
		IconType = "Xp",
		Label = "2x XP 10 min",
		Boosts = {
			{ Kind = "Xp", Mult = 2, DurationSeconds = 600 },
		},
	},
	{
		Day = 5,
		IconType = "Luck",
		Label = "5x Luck 5 min",
		Boosts = {
			{ Kind = "Luck", Mult = 5, DurationSeconds = 300 },
		},
	},
	{
		Day = 6,
		IconType = "LuckyThrow",
		Label = "$15K\n2 Lucky Throws (50x)",
		Cash = { BaseMin = 15000, IncomeSeconds = 720 },
		LuckyThrows = { Tier = "x50", Count = 2 },
	},
	{
		Day = 7,
		IconType = "Mega",
		Label = "$40K\n5x Luck 15 min\n2x Money 15 min\n3 Lucky Throws (50x)",
		Cash = { BaseMin = 40000, IncomeSeconds = 1200 },
		Boosts = {
			{ Kind = "Luck", Mult = 5, DurationSeconds = 900 },
			{ Kind = "Money", Mult = 2, DurationSeconds = 900 },
		},
		LuckyThrows = { Tier = "x50", Count = 3 },
	},
} :: { DailyEntry }

function RewardsConfig.ComputeCashReward(spec: CashSpec, plotIncomePerSec: number?): number
	local income = math.max(0, tonumber(plotIncomePerSec) or 0)
	return math.max(spec.BaseMin, math.floor(income * spec.IncomeSeconds + 0.5))
end

return RewardsConfig
```

In `src/ReplicatedStorage/Shared/PetRoll.luau`, update `computeLuckyOdds` (lines 193–228) and `RollForDistance` return table (lines 255–276) so `oneIn` is always returned:
```lua
local function computeLuckyOdds(mut: any, sizeSteps: number): (boolean, string?, number?, number)
	local sz = MutationsConfig.Size
	local pSize = 1
	for s = 0, sizeSteps - 1 do
		pSize *= PetRoll.GrowChance(s)
	end
	if sizeSteps < sz.MaxSteps then
		pSize *= (1 - PetRoll.GrowChance(sizeSteps))
	end

	local pMut: number
	if mut.Name == "None" then
		local sumRollable = 0
		for _, m in ipairs(ROLLABLE_MUTATIONS) do
			sumRollable += m.Chance
		end
		pMut = math.max(1 - sumRollable, 0)
	else
		pMut = mut.Chance
	end

	local combined = pMut * pSize
	local oneIn = if combined > 0 then math.max(1, math.floor(1 / combined + 0.5)) else 1
	local luckyCfg = GameConfig.LuckyCatch
	if combined <= 0 or combined > luckyCfg.MaxChance * 1.000000001 then
		return false, nil, nil, oneIn
	end
	local tierName = luckyCfg.Tiers[1].Name
	for _, tier in ipairs(luckyCfg.Tiers) do
		if combined <= tier.Chance * 1.000000001 then
			tierName = tier.Name
		end
	end
	local score = oneIn ^ (luckyCfg.Exponent or 2)
	return true, tierName, score, oneIn
end
```
And in `RollForDistance`:
```lua
	local isLucky, luckyTier, luckyScore, oneIn = computeLuckyOdds(mut, sizeSteps)

	return {
		petId = chosen.Id,
		modelName = chosen.ModelName,
		name = chosen.Name,
		area = area.Key,
		areaName = area.Name,
		rank = chosen.Rank,
		rarity = chosen.Rarity,
		baseIncome = chosen.Income,
		mutation = mut.Name,
		multiplier = mut.Multiplier,
		size = sizeScale,
		sizeSteps = sizeSteps,
		sizeTitle = sizeTitle,
		finalIncome = finalIncome,
		isLuckyCatch = isLucky,
		luckyTier = luckyTier,
		luckyScore = luckyScore,
		oneIn = oneIn,
	}
```

Replace `src/ReplicatedStorage/Shared/Boosts.luau` with:
```lua
--!strict
local TrailsConfig = require(script.Parent.Parent.Config.TrailsConfig)

local Boosts = {}

local function safeAttrNumber(inst: any, attr: string, defaultVal: number): number
	if inst and typeof(inst.GetAttribute) == "function" then
		local val = inst:GetAttribute(attr)
		if typeof(val) == "number" and val == val and math.abs(val) ~= math.huge then
			return val
		end
	end
	return defaultVal
end

function Boosts.GetTimedMultiplier(data: any, kind: "Luck" | "Money" | "Xp", nowEpoch: number?): number
	if typeof(data) ~= "table" or typeof(data.ActiveBoosts) ~= "table" then
		return 1
	end
	local now = nowEpoch or os.time()
	local boosts = data.ActiveBoosts
	local multKey = kind .. "Mult"
	local expKey = kind .. "ExpiresAt"
	local mult = boosts[multKey]
	local exp = boosts[expKey]
	if typeof(mult) == "number" and typeof(exp) == "number" and exp > now and mult > 1 then
		return mult
	end
	return 1
end

function Boosts.GetTrailMultiplier(trailId: string?): number
	local trail = TrailsConfig.Get(trailId)
	return if trail then math.max(1, trail.XpMultiplier) else 1
end

function Boosts.GetGamepassXpMultiplier(player: any): number
	return math.max(1, safeAttrNumber(player, "GamepassXpMult", 1))
end

function Boosts.GetGamepassCashMultiplier(player: any): number
	return math.max(1, safeAttrNumber(player, "GamepassCashMult", 1))
end

function Boosts.GetPlayerCashMultiplier(player: any, data: any?, nowEpoch: number?): number
	return Boosts.GetGamepassCashMultiplier(player) * Boosts.GetTimedMultiplier(data, "Money", nowEpoch)
end

function Boosts.GetLuckRolls(player: any, data: any?, nowEpoch: number?): number
	local extra = safeAttrNumber(player, "GamepassLuckRolls", 0)
	local luckMult = safeAttrNumber(player, "GamepassLuckMult", 1)
	local base = math.max(1, math.floor(luckMult + extra))
	local timed = Boosts.GetTimedMultiplier(data, "Luck", nowEpoch)
	return math.max(1, math.floor(base * timed))
end

function Boosts.GetPlayerXpMultiplier(player: any, data: any?, nowEpoch: number?): number
	local trailId = if typeof(data) == "table" then data.EquippedTrail else nil
	if not trailId and player and typeof(player.GetAttribute) == "function" then
		trailId = player:GetAttribute("EquippedTrail")
	end
	return Boosts.GetTrailMultiplier(trailId)
		* Boosts.GetGamepassXpMultiplier(player)
		* Boosts.GetTimedMultiplier(data, "Xp", nowEpoch)
end

return Boosts
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `lune run tests/test_configs.luau && lune run tests/test_shared.luau`
Expected: `ALL CONFIG TESTS PASSED` and `ALL SHARED TESTS PASSED`.

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Config/GameConfig.luau src/ReplicatedStorage/Config/RewardsConfig.luau src/ReplicatedStorage/Shared/PetRoll.luau src/ReplicatedStorage/Shared/Boosts.luau tests/test_configs.luau tests/test_shared.luau
git commit -m "feat: add RewardsConfig, timed boosts, and per-roll oneIn odds"
```

---

### Task 2: `PlayerDataService` Hardening, `UpdateAsync` & Legacy Key Migration

**Files:**
- Modify: `src/ServerScriptService/PlayerDataService.luau`
- Modify: `tests/test_server_core.luau`

**Interfaces:**
- Consumes: `GameConfig.DataStoreName`, `GameConfig.StartingMoney`, `GameConfig.StartingEggs`, `GameConfig.DefaultTrailId`.
- Produces:
  - Profile keys: `DiscoveredPets`, `TotalEggsRolled`, `BestLuckOneIn`, `BestLuckPetName`, `LastLogoutTime`, `DailyReward`, `ActiveBoosts`, `LuckyThrows` (alongside all existing keys).
  - `PlayerDataService.LoadPlayer(player) -> profile` (reads `"User_" .. uid` then falls back to `"player_" .. uid`; warns loudly & notifies on failure).
  - `PlayerDataService.SavePlayer(player) -> boolean` (updates `LastLogoutTime = os.time()`, uses `UpdateAsync` with `{ player.UserId }` when available or `SetAsync`, refuses overwrite if load failed).
  - `PlayerDataService.IsDataStoreAvailable() -> boolean`

- [ ] **Step 1: Write failing tests in `tests/test_server_core.luau`**

Update lines 225–285 in `tests/test_server_core.luau` to test `"User_202"` primary key, legacy `"player_202"` migration, `UpdateAsync` `{ 202 }` userIds tagging, and new persisted default fields (`DiscoveredPets`, `TotalEggsRolled`, `BestLuckOneIn`, `DailyReward`, `ActiveBoosts`, `LuckyThrows`):
```lua
-- Verify new profile fields exist by default
Runner.assertEq(type(data.DiscoveredPets), "table", "Default DiscoveredPets table exists")
Runner.assertEq(data.TotalEggsRolled, 0, "Default TotalEggsRolled is 0")
Runner.assertEq(data.BestLuckOneIn, 0, "Default BestLuckOneIn is 0")
Runner.assertEq(data.DailyReward.StreakDay, 0, "Default DailyReward.StreakDay is 0")
Runner.assertEq(data.LuckyThrows.x10, 0, "Default LuckyThrows.x10 is 0")
Runner.assertEq(data.LuckyThrows.x50, 0, "Default LuckyThrows.x50 is 0")

-- Mock DataStore persistence, legacy player_ migration, and UpdateAsync userIds
local dsStorage: { [string]: any } = {
	player_202 = {
		Money = 777,
		Level = 3,
		PetInventory = {
			["pet-abc"] = { uid = "pet-abc", petId = "Forest_Frog" },
		},
	},
}
local lastUserIds: { number }? = nil
local mockDs = {
	GetAsync = function(_self, k: string)
		return dsStorage[k]
	end,
	UpdateAsync = function(_self, k: string, cb: (any) -> (any, { number }?))
		local nextVal, userIds = cb(dsStorage[k])
		dsStorage[k] = nextVal
		lastUserIds = userIds
		return nextVal
	end,
	SetAsync = function(_self, k: string, v: any)
		dsStorage[k] = v
	end,
}
```
And assert after `DsPlayerDataService.SavePlayer(p202)`:
```lua
Runner.assertEq(d202.DiscoveredPets.Forest_Frog, true, "Reconcile backfills DiscoveredPets from PetInventory")
Runner.assertEq(dsStorage.User_202.Money, 999, "DataStore persisted updated Money under User_202")
Runner.assertTrue(dsStorage.User_202.LastLogoutTime > 0, "SavePlayer sets LastLogoutTime")
Runner.assertEq(lastUserIds and lastUserIds[1], 202, "UpdateAsync tags {player.UserId}")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_server_core.luau`
Expected: FAIL (`Default TotalEggsRolled is 0` / `User_202` nil).

- [ ] **Step 3: Update `src/ServerScriptService/PlayerDataService.luau`**

Update `makeDefaultProfile`, `reconcile`, `LoadPlayer`, `SavePlayer`, and add `IsDataStoreAvailable`:
```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))

local PlayerDataService = {}
local profiles: { [number]: any } = {}
local loadSucceeded: { [number]: boolean } = {}
local dataStore: DataStore? = nil
local dataStoreInitErr: string? = nil

-- Wrap GetService("DataStoreService") inside pcall so offline Lune tests without DataStore API fall back cleanly.
local okStore, storeOrErr = pcall(function()
	local DataStoreService = game:GetService("DataStoreService")
	return DataStoreService:GetDataStore(GameConfig.DataStoreName)
end)
if okStore then
	dataStore = storeOrErr
else
	dataStoreInitErr = tostring(storeOrErr)
end

function PlayerDataService.Init(_deps: any?)
end

function PlayerDataService.IsDataStoreAvailable(): boolean
	return dataStore ~= nil
end

local function deepCopy(t: any): any
	if typeof(t) ~= "table" then
		return t
	end
	local copy = {}
	for k, v in pairs(t) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function makeDefaultProfile()
	return {
		Money = GameConfig.StartingMoney,
		Level = 1,
		Xp = 0,
		OwnedBar = 1,
		FenceLevel = 0,
		OwnedTrails = {
			[GameConfig.DefaultTrailId] = true,
		},
		EquippedTrail = GameConfig.DefaultTrailId,
		ThrowPower = 0,
		RecentPets = {},
		EggInventory = deepCopy(GameConfig.StartingEggs),
		PetInventory = {}, -- { [uid] = petRecord }
		PlacedPets = {}, -- { [padIndexString] = uid }
		PendingPlotCash = 0,
		DiscoveredPets = {}, -- { [petId] = true }
		TotalEggsRolled = 0,
		BestLuckOneIn = 0,
		BestLuckPetName = "",
		LastLogoutTime = 0,
		DailyReward = {
			StreakDay = 0,
			LastClaimTime = 0,
		},
		ActiveBoosts = {
			LuckMult = 1,
			LuckExpiresAt = 0,
			MoneyMult = 1,
			MoneyExpiresAt = 0,
			XpMult = 1,
			XpExpiresAt = 0,
		},
		LuckyThrows = {
			x10 = 0,
			x50 = 0,
		},
	}
end

local function reconcile(saved: any)
	local base = makeDefaultProfile()
	if typeof(saved) ~= "table" then
		return base
	end
	for k, defaultVal in pairs(base) do
		if saved[k] == nil or typeof(saved[k]) ~= typeof(defaultVal) then
			saved[k] = deepCopy(defaultVal)
		elseif typeof(defaultVal) == "table" then
			for subK, subDef in pairs(defaultVal :: { [string]: any }) do
				if saved[k][subK] == nil or typeof(saved[k][subK]) ~= typeof(subDef) then
					saved[k][subK] = deepCopy(subDef)
				end
			end
		end
	end
	if saved.OwnedTrails[GameConfig.DefaultTrailId] ~= true then
		saved.OwnedTrails[GameConfig.DefaultTrailId] = true
	end
	if typeof(saved.EquippedTrail) ~= "string" or saved.OwnedTrails[saved.EquippedTrail] ~= true then
		saved.EquippedTrail = GameConfig.DefaultTrailId
	end
	for _, pet in pairs(saved.PetInventory) do
		if typeof(pet) == "table" and typeof(pet.petId) == "string" then
			saved.DiscoveredPets[pet.petId] = true
		end
	end
	return saved
end

local function readWithRetries(key: string): (boolean, any, string?)
	if not dataStore then
		return false, nil, dataStoreInitErr or "DataStore unavailable"
	end
	local lastErr: string? = nil
	for attempt = 1, 3 do
		local callOk, res = pcall(function()
			return (dataStore :: DataStore):GetAsync(key)
		end)
		if callOk then
			return true, res, nil
		end
		lastErr = tostring(res)
		if attempt < 3 then
			task.wait(0.25 * attempt)
		end
	end
	return false, nil, lastErr
end

function PlayerDataService.LoadPlayer(player: Player)
	local primaryKey = "User_" .. tostring(player.UserId)
	local legacyKey = "player_" .. tostring(player.UserId)
	local loaded: any = nil
	local ok = true
	local loadErr: string? = nil

	if dataStore then
		ok, loaded, loadErr = readWithRetries(primaryKey)
		if ok and loaded == nil then
			local legacyOk, legacyData, legacyErr = readWithRetries(legacyKey)
			if legacyOk then
				loaded = legacyData
			else
				ok = false
				loadErr = legacyErr
			end
		end
		if not ok and typeof(warn) == "function" then
			warn(("[PlayerDataService] Failed to load DataStore for UserId %d (%s). If testing in Studio, publish the place to Roblox and enable 'Enable Studio Access to API Services' in Game Settings > Security."):format(
				player.UserId,
				tostring(loadErr)
			))
		end
	end

	loadSucceeded[player.UserId] = ok
	local profile = reconcile(loaded)
	profiles[player.UserId] = profile
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("EquippedTrail", profile.EquippedTrail)
		player:SetAttribute("DataLoadFailed", not ok)
	end
	return profile
end

function PlayerDataService.GetData(player: Player)
	if not player then
		return nil
	end
	return profiles[player.UserId]
end

function PlayerDataService.SavePlayer(player: Player): boolean
	if not player then
		return false
	end
	local profile = profiles[player.UserId]
	if not profile or not dataStore then
		return false
	end
	if loadSucceeded[player.UserId] == false then
		if typeof(warn) == "function" then
			warn(("[PlayerDataService] Refusing to save DataStore record for UserId %d because initial load failed"):format(player.UserId))
		end
		return false
	end
	profile.LastLogoutTime = os.time()
	local key = "User_" .. tostring(player.UserId)
	local snapshot = deepCopy(profile)
	local userIds = if player.UserId and player.UserId > 0 then { player.UserId } else nil
	local ok, err = pcall(function()
		local ds = dataStore :: any
		if typeof(ds.UpdateAsync) == "function" then
			ds:UpdateAsync(key, function(_prev: any)
				return snapshot, userIds
			end)
		elseif userIds then
			ds:SetAsync(key, snapshot, userIds)
		else
			ds:SetAsync(key, snapshot)
		end
	end)
	if not ok and typeof(warn) == "function" then
		warn(("[PlayerDataService] Failed to save DataStore for UserId %d: %s"):format(player.UserId, tostring(err)))
	end
	return ok
end
```
(Keep `UnloadPlayer`, `SyncPlayer`, and `NotifyPlayer` intact.)

- [ ] **Step 4: Run tests to verify they pass**

Run: `lune run tests/test_server_core.luau`
Expected: `ALL SERVER CORE TESTS PASSED`.

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/PlayerDataService.luau tests/test_server_core.luau
git commit -m "feat: harden PlayerDataService with UpdateAsync, User_ keys, and full profile fields"
```

---

### Task 3: `RewardService` (Free Gifts, Daily Rewards, Timed Boosts & Lucky Throws)

**Files:**
- Create: `src/ServerScriptService/RewardService.luau`
- Create: `tests/test_rewards_and_leaderboards.luau`

**Interfaces:**
- Consumes: `PlayerDataService.GetData`, `PlayerDataService.SyncPlayer`, `RewardsConfig`, `PlotService` (optional income fn / callback).
- Produces:
  - `RewardService.Init(dataService, incomeFn?)`
  - `RewardService.SetTimeProvider(fn)`
  - `RewardService.OnPlayerJoined(player, offlineEarned?, offlineSeconds?)`
  - `RewardService.ClearPlayer(player)`
  - `RewardService.GetRewardState(player) -> table`
  - `RewardService.ClaimFreeGift(player, slotIndex) -> { ok, error?, summary?, state? }`
  - `RewardService.ClaimDailyReward(player) -> { ok, error?, day?, summary?, state? }`

- [ ] **Step 1: Write failing tests in `tests/test_rewards_and_leaderboards.luau`**

Create `tests/test_rewards_and_leaderboards.luau` with a clean service loader and test cases covering:
- `OnPlayerJoined` initializes session join time and `GetRewardState` shows Slot 1 ready (`claimableCount == 1`).
- `ClaimFreeGift(plr, 1)` credits scaled cash (`>= 1000`) and rejects duplicate claim on Slot 1.
- `ClaimFreeGift(plr, 2)` rejects before 120s elapsed, succeeds at `now + 120`, and sets `ActiveBoosts.LuckMult = 2`, `LuckExpiresAt = now + 120 + 180`.
- `ClaimFreeGift(plr, 7)` grants `LuckyThrows.x10 += 1`.
- `ClaimDailyReward(plr)` grants Day 1 cash, sets `StreakDay = 1`, rejects second claim before `86400s`, advances to Day 2 after `86400s`, and resets to Day 1 if `> 172800s` pass.
- Day 7 wraps back to Day 1 on the next eligible claim and grants `LuckMult = 5`, `MoneyMult = 2`, and `LuckyThrows.x50 += 3`.

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_rewards_and_leaderboards.luau`
Expected: FAIL (`RewardService.luau` does not exist).

- [ ] **Step 3: Create `src/ServerScriptService/RewardService.luau`**

```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local RewardsConfig = require(Config:WaitForChild("RewardsConfig"))

local RewardService = {}
local playerData: any = nil
local getBaseIncomeFn: ((Player, any) -> number)? = nil
local sessionJoinTimes: { [number]: number } = {}
local sessionClaimedGifts: { [number]: { [number]: boolean } } = {}
local sessionOffline: { [number]: { amount: number, seconds: number } } = {}
local customTimeProvider: (() -> number)? = nil

local function nowEpoch(): number
	if customTimeProvider then
		return customTimeProvider()
	end
	return os.time()
end

function RewardService.Init(dataService: any, incomeFn: ((Player, any) -> number)?)
	playerData = dataService
	getBaseIncomeFn = incomeFn
end

function RewardService.SetTimeProvider(fn: (() -> number)?)
	customTimeProvider = fn
end

function RewardService.OnPlayerJoined(player: Player, offlineAmount: number?, offlineSeconds: number?)
	if not player then
		return
	end
	local uid = player.UserId
	sessionJoinTimes[uid] = nowEpoch()
	sessionClaimedGifts[uid] = {}
	sessionOffline[uid] = {
		amount = math.max(0, math.floor(offlineAmount or 0)),
		seconds = math.max(0, math.floor(offlineSeconds or 0)),
	}
end

function RewardService.ClearPlayer(player: Player)
	if not player then
		return
	end
	local uid = player.UserId
	sessionJoinTimes[uid] = nil
	sessionClaimedGifts[uid] = nil
	sessionOffline[uid] = nil
end

local function getPlotBaseIncome(player: Player, data: any): number
	if getBaseIncomeFn then
		return math.max(0, getBaseIncomeFn(player, data))
	end
	local perSec = 0
	for _, uid in pairs(data.PlacedPets or {}) do
		local pet = if data.PetInventory then data.PetInventory[uid] else nil
		if pet then
			perSec += pet.finalIncome or 0
		end
	end
	return perSec
end

local function applyBoost(data: any, boostSpec: any, now: number)
	if not boostSpec then
		return
	end
	if typeof(data.ActiveBoosts) ~= "table" then
		data.ActiveBoosts = { LuckMult = 1, LuckExpiresAt = 0, MoneyMult = 1, MoneyExpiresAt = 0, XpMult = 1, XpExpiresAt = 0 }
	end
	local multKey = boostSpec.Kind .. "Mult"
	local expKey = boostSpec.Kind .. "ExpiresAt"
	local curMult = data.ActiveBoosts[multKey] or 1
	local curExp = data.ActiveBoosts[expKey] or 0
	if curExp > now and curMult == boostSpec.Mult then
		data.ActiveBoosts[expKey] = curExp + boostSpec.DurationSeconds
	elseif curExp > now and curMult > boostSpec.Mult then
		-- Preserve stronger active multiplier and extend its remaining time proportionally
		local rem = curExp - now
		local bonus = math.floor(boostSpec.DurationSeconds * (boostSpec.Mult / curMult))
		data.ActiveBoosts[expKey] = now + rem + math.max(1, bonus)
	else
		data.ActiveBoosts[multKey] = boostSpec.Mult
		data.ActiveBoosts[expKey] = now + boostSpec.DurationSeconds
	end
end

local function applyLuckyThrows(data: any, ltSpec: any)
	if not ltSpec then
		return
	end
	if typeof(data.LuckyThrows) ~= "table" then
		data.LuckyThrows = { x10 = 0, x50 = 0 }
	end
	local key = ltSpec.Tier
	data.LuckyThrows[key] = (data.LuckyThrows[key] or 0) + ltSpec.Count
end

local function computeNextDailyDay(dailyState: any, now: number): number
	local lastClaim = dailyState.LastClaimTime or 0
	local streak = dailyState.StreakDay or 0
	if lastClaim <= 0 or (now - lastClaim) > RewardsConfig.DAILY_GRACE_SECONDS then
		return 1
	end
	return (streak % #RewardsConfig.DailyRewards) + 1
end

function RewardService.GetRewardState(player: Player): any
	if not player or not playerData then
		return nil
	end
	local data = playerData.GetData(player)
	if not data then
		return nil
	end
	local uid = player.UserId
	if not sessionJoinTimes[uid] then
		RewardService.OnPlayerJoined(player, 0, 0)
	end
	local now = nowEpoch()
	local joinTime = sessionJoinTimes[uid]
	local claimed = sessionClaimedGifts[uid] or {}
	local baseIncome = getPlotBaseIncome(player, data)

	local readyGifts = 0
	local giftSlots = {}
	for _, g in ipairs(RewardsConfig.FreeGifts) do
		local unlockAt = joinTime + g.UnlockSeconds
		local isClaimed = claimed[g.Slot] == true
		local isReady = (not isClaimed) and now >= unlockAt
		if isReady then
			readyGifts += 1
		end
		local cashAmount = if g.Cash then RewardsConfig.ComputeCashReward(g.Cash, baseIncome) else 0
		table.insert(giftSlots, {
			slot = g.Slot,
			unlockAt = unlockAt,
			remainingSeconds = math.max(0, unlockAt - now),
			claimed = isClaimed,
			ready = isReady,
			cashAmount = cashAmount,
		})
	end

	local daily = data.DailyReward or { StreakDay = 0, LastClaimTime = 0 }
	local lastClaim = daily.LastClaimTime or 0
	local nextDailyAt = if lastClaim > 0 then (lastClaim + RewardsConfig.DAILY_COOLDOWN_SECONDS) else 0
	local dailyReady = (lastClaim <= 0) or (now >= nextDailyAt)
	local nextDay = computeNextDailyDay(daily, now)

	local dailyCashByDay: { [number]: number } = {}
	for _, d in ipairs(RewardsConfig.DailyRewards) do
		if d.Cash then
			dailyCashByDay[d.Day] = RewardsConfig.ComputeCashReward(d.Cash, baseIncome)
		end
	end

	local claimableCount = readyGifts + (if dailyReady then 1 else 0)
	return {
		serverNow = now,
		joinTime = joinTime,
		claimableCount = claimableCount,
		readyGifts = readyGifts,
		gifts = giftSlots,
		dailyReady = dailyReady,
		dailyStreak = daily.StreakDay or 0,
		nextDailyDay = nextDay,
		nextDailyAt = nextDailyAt,
		dailyRemainingSeconds = if dailyReady then 0 else math.max(0, nextDailyAt - now),
		dailyCashByDay = dailyCashByDay,
		activeBoosts = data.ActiveBoosts,
		luckyThrows = data.LuckyThrows,
		offlineEarned = sessionOffline[uid] or { amount = 0, seconds = 0 },
	}
end

function RewardService.ClaimFreeGift(player: Player, slotIndex: any)
	if not player or not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(slotIndex) ~= "number" or slotIndex ~= slotIndex or math.floor(slotIndex) ~= slotIndex then
		return { ok = false, error = "Invalid gift slot" }
	end
	local giftCfg = RewardsConfig.FreeGifts[slotIndex]
	if not giftCfg then
		return { ok = false, error = "Unknown gift slot" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local uid = player.UserId
	if not sessionJoinTimes[uid] then
		RewardService.OnPlayerJoined(player, 0, 0)
	end
	local claimed = sessionClaimedGifts[uid]
	if claimed[slotIndex] then
		return { ok = false, error = "Gift already claimed" }
	end
	local now = nowEpoch()
	local unlockAt = sessionJoinTimes[uid] + giftCfg.UnlockSeconds
	if now < unlockAt then
		return { ok = false, error = "Gift is still locked" }
	end

	claimed[slotIndex] = true
	local parts: { string } = {}
	if giftCfg.Cash then
		local cash = RewardsConfig.ComputeCashReward(giftCfg.Cash, getPlotBaseIncome(player, data))
		data.Money = (data.Money or 0) + cash
		table.insert(parts, "$" .. tostring(cash))
	end
	if giftCfg.Boost then
		applyBoost(data, giftCfg.Boost, now)
		table.insert(parts, ("%dx %s"):format(giftCfg.Boost.Mult, giftCfg.Boost.Kind))
	end
	if giftCfg.LuckyThrows then
		applyLuckyThrows(data, giftCfg.LuckyThrows)
		table.insert(parts, ("%d Lucky Throw (%s)"):format(giftCfg.LuckyThrows.Count, giftCfg.LuckyThrows.Tier))
	end

	playerData.SyncPlayer(player)
	return {
		ok = true,
		slot = slotIndex,
		summary = table.concat(parts, " + "),
		state = RewardService.GetRewardState(player),
	}
end

function RewardService.ClaimDailyReward(player: Player)
	if not player or not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof(data.DailyReward) ~= "table" then
		data.DailyReward = { StreakDay = 0, LastClaimTime = 0 }
	end
	local now = nowEpoch()
	local lastClaim = data.DailyReward.LastClaimTime or 0
	if lastClaim > 0 and now < (lastClaim + RewardsConfig.DAILY_COOLDOWN_SECONDS) then
		return { ok = false, error = "Daily reward is on cooldown" }
	end

	local nextDay = computeNextDailyDay(data.DailyReward, now)
	local dayCfg = RewardsConfig.DailyRewards[nextDay]
	data.DailyReward.StreakDay = nextDay
	data.DailyReward.LastClaimTime = now

	local parts: { string } = {}
	if dayCfg.Cash then
		local cash = RewardsConfig.ComputeCashReward(dayCfg.Cash, getPlotBaseIncome(player, data))
		data.Money = (data.Money or 0) + cash
		table.insert(parts, "$" .. tostring(cash))
	end
	if dayCfg.Boosts then
		for _, b in ipairs(dayCfg.Boosts) do
			applyBoost(data, b, now)
			table.insert(parts, ("%dx %s"):format(b.Mult, b.Kind))
		end
	end
	if dayCfg.LuckyThrows then
		applyLuckyThrows(data, dayCfg.LuckyThrows)
		table.insert(parts, ("%d Lucky Throws (%s)"):format(dayCfg.LuckyThrows.Count, dayCfg.LuckyThrows.Tier))
	end

	playerData.SyncPlayer(player)
	return {
		ok = true,
		day = nextDay,
		summary = table.concat(parts, " + "),
		state = RewardService.GetRewardState(player),
	}
end

return RewardService
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `lune run tests/test_rewards_and_leaderboards.luau`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/RewardService.luau tests/test_rewards_and_leaderboards.luau
git commit -m "feat: add RewardService with Free Gifts, Daily Rewards, and timed boosts"
```

---

### Task 4: Wire Boosts, Lucky Throws, Stats, Offline Earnings & Plot Owner Card into `RollService` and `PlotService`

**Files:**
- Modify: `src/ServerScriptService/RollService.luau`
- Modify: `src/ServerScriptService/PlotService.luau`
- Modify: `tests/test_roll_and_plots.luau`

**Interfaces:**
- Consumes: `Boosts`, `PetRoll`, `NumberFormat`, `GameConfig`.
- Produces:
  - `RollService.SetOnRollFinished(fn: ((Player, any) -> ())?)`
  - `RollService.StartRoll(...)` returns `luckyThrowTier` when consumed (`"x10"` / `"x50"` / `nil`), caps `luckRolls` at `250`.
  - `RollService` updates `data.TotalEggsRolled`, `data.DiscoveredPets[pet.petId]`, and `data.BestLuckOneIn` / `data.BestLuckPetName`.
  - `PlotService.ComputeBasePlotIncomePerSec(player, data) -> number`
  - `PlotService.ComputePlotIncomePerSec(player, data, nowEpoch?) -> number`
  - `PlotService.ApplyOfflineEarnings(player, nowEpoch?) -> { amount: number, seconds: number }`
  - `PlotService` updates `Plot_N.OwnerBillboardAnchor.PlotOwnerBillboard` (avatar headshot, name, live `$X/s`, `Enabled = true/false`).

- [ ] **Step 1: Write failing tests in `tests/test_roll_and_plots.luau`**

Append tests verifying:
- `RollService`: consuming `LuckyThrows.x50` then `x10`, updating `TotalEggsRolled`, `DiscoveredPets`, and `BestLuckOneIn`.
- `PlotService.ComputeBasePlotIncomePerSec` vs `ComputePlotIncomePerSec` with timed `2x Money` boost, `SellPet` boosted payout, `ApplyOfflineEarnings` capped at 8 hours (`28800s`), and `PlotOwnerBillboard` updating `OwnerName` + `PlotIncome` + `Enabled` when a mock plot has `OwnerBillboardAnchor.PlotOwnerBillboard`.

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_roll_and_plots.luau`
Expected: FAIL (`ApplyOfflineEarnings` nil / `TotalEggsRolled` stays 0).

- [ ] **Step 3: Update `src/ServerScriptService/RollService.luau` and `src/ServerScriptService/PlotService.luau`**

In `RollService.luau`:
- Add `local onRollFinished: ((Player, any) -> ())? = nil` and `function RollService.SetOnRollFinished(fn)`.
- Inside `finalizeRoll(player, rollId)`:
  ```lua
	local pet = pending.petRecord
	data.PetInventory[pet.uid] = pet
	if typeof(data.DiscoveredPets) ~= "table" then
		data.DiscoveredPets = {}
	end
	data.DiscoveredPets[pet.petId] = true
	data.TotalEggsRolled = (data.TotalEggsRolled or 0) + 1
	local oneIn = pet.oneIn or 1
	if oneIn > (data.BestLuckOneIn or 0) then
		data.BestLuckOneIn = oneIn
		data.BestLuckPetName = pet.name or ""
	end
	playerData.SyncPlayer(player)
	if onRollFinished then
		task.spawn(onRollFinished, player, pet)
	end
	return pet
  ```
- Inside `StartRoll`:
  - Consume `LuckyThrows` (`x50` first, then `x10`):
    ```lua
	local luckyThrowTier: string? = nil
	local luckyThrowMult = 1
	if typeof(data.LuckyThrows) == "table" then
		if (data.LuckyThrows.x50 or 0) > 0 then
			data.LuckyThrows.x50 -= 1
			luckyThrowTier = "x50"
			luckyThrowMult = 50
		elseif (data.LuckyThrows.x10 or 0) > 0 then
			data.LuckyThrows.x10 -= 1
			luckyThrowTier = "x10"
			luckyThrowMult = 10
		end
	end
	local luckRolls = math.min(250, Boosts.GetLuckRolls(player, data) * luckyThrowMult)
    ```
  - Include `oneIn = rolled.oneIn` in `petRecord` and `luckyThrowTier = luckyThrowTier` in `StartRoll` return table.

In `PlotService.luau`:
- Add `ComputeBasePlotIncomePerSec(player, data)` and `ComputePlotIncomePerSec(player, data, nowEpoch?)`.
- Add `refreshOwnerBillboard(plotModel, player?, data?)` updating `OwnerBillboardAnchor.PlotOwnerBillboard` (`AvatarFrame.AvatarImage.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(player.UserId)`, `OwnerName.Text = player.DisplayName or player.Name`, `PlotIncome.Text = "$" .. NumberFormat.Format(perSec) .. "/s"`, `Enabled = true` when claimed or `false` when released).
- Call `refreshOwnerBillboard` from `Init` (disable on unclaimed plots), `refreshPlotVisuals`, `ReleasePlot`, and in `TickIncome` whenever a player's displayed `$/s` changes (e.g. boost expires).
- Update `TickIncome`, `SellPet`, and `SellAllBackpack` to apply `Boosts.GetPlayerCashMultiplier(player, data)` (note: `SellPet` base value still uses `getPetSellValue(pet)` * `Boosts.GetPlayerCashMultiplier(player, data)`).
- Add `PlotService.ApplyOfflineEarnings(player: Player, nowEpoch: number?)`:
  ```lua
function PlotService.ApplyOfflineEarnings(player: Player, nowEpoch: number?): { amount: number, seconds: number }
	local data = if player and playerData then playerData.GetData(player) else nil
	if not data then
		return { amount = 0, seconds = 0 }
	end
	local lastLogout = data.LastLogoutTime or 0
	if lastLogout <= 0 then
		return { amount = 0, seconds = 0 }
	end
	local now = nowEpoch or os.time()
	local maxSec = GameConfig.OfflineEarningsMaxSeconds or (8 * 3600)
	local elapsed = math.clamp(now - lastLogout, 0, maxSec)
	if elapsed < 60 then
		return { amount = 0, seconds = 0 }
	end
	local basePerSec = PlotService.ComputeBasePlotIncomePerSec(player, data)
	if basePerSec <= 0 then
		return { amount = 0, seconds = 0 }
	end
	local earned = math.floor(basePerSec * Boosts.GetGamepassCashMultiplier(player) * elapsed)
	if earned <= 0 then
		return { amount = 0, seconds = 0 }
	end
	data.Money = (data.Money or 0) + earned
	return { amount = earned, seconds = elapsed }
end
  ```

- [ ] **Step 4: Run tests to verify they pass**

Run: `lune run tests/test_roll_and_plots.luau && lune run tests/test_server_core.luau`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/RollService.luau src/ServerScriptService/PlotService.luau tests/test_roll_and_plots.luau
git commit -m "feat: hook boosts, Lucky Throws, offline earnings, and PlotOwnerBillboard into RollService & PlotService"
```

---

### Task 5: `LeaderboardService` & `ServerMain` Integration

**Files:**
- Create: `src/ServerScriptService/LeaderboardService.luau`
- Modify: `src/ServerScriptService/ServerMain.server.luau`
- Modify: `tests/test_rewards_and_leaderboards.luau`

**Interfaces:**
- Consumes: `PlayerDataService`, `RewardService`, `RollService`, `PlotService`, `NumberFormat`, `GameConfig`.
- Produces:
  - `LeaderboardService.Init(dataService)`
  - `LeaderboardService.UpdatePlayerScores(player, force?)`
  - `LeaderboardService.RefreshBoards()`
  - `LeaderboardService.FormatValue(boardKey, value) -> string`
  - `ServerMain` binds `Rewards_Sync`, `Rewards_GetState`, `Rewards_ClaimGift`, `Rewards_ClaimDaily`, applies offline earnings on join, and updates/refreshes leaderboards on the 60s cadence.

- [ ] **Step 1: Write failing tests in `tests/test_rewards_and_leaderboards.luau`**

Add tests for `LeaderboardService`:
- Mock 3 `OrderedDataStore`s (`LB_TopMoney_v1`, `LB_LuckiestRoll_v1`, `LB_MostEggs_v1`) and a mock `Workspace.Leaderboards` hierarchy (`Leaderboard_TopMoney`, `Leaderboard_LuckiestRoll`, `Leaderboard_MostEggs` with `BoardScreen.BoardGui.RowsContainer.Row_1..Row_10` + `StatusLabel`).
- Assert `UpdatePlayerScores` writes integer scores (`Money`, `BestLuckOneIn`, `TotalEggsRolled`), ignores `UserId <= 0`, and `RefreshBoards()` populates `Row_1` with formatted `$`, `1 in ...`, and integer count + hides `StatusLabel`.
- Assert when `OrderedDataStore` is unavailable, `RefreshBoards()` shows `"Publish place to enable Global Leaderboards"` without throwing.

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_rewards_and_leaderboards.luau`
Expected: FAIL (`LeaderboardService.luau` missing).

- [ ] **Step 3: Create `src/ServerScriptService/LeaderboardService.luau` and wire `src/ServerScriptService/ServerMain.server.luau`**

Implement `LeaderboardService.luau` with:
- Three boards:
  - `{ Key = "TopMoney", StoreName = "LB_TopMoney_v1", ModelName = "Leaderboard_TopMoney", Field = "Money" }`
  - `{ Key = "LuckiestRoll", StoreName = "LB_LuckiestRoll_v1", ModelName = "Leaderboard_LuckiestRoll", Field = "BestLuckOneIn" }`
  - `{ Key = "MostEggs", StoreName = "LB_MostEggs_v1", ModelName = "Leaderboard_MostEggs", Field = "TotalEggsRolled" }`
- `DataStoreService:GetOrderedDataStore(storeName)` wrapped in `pcall`.
- Name cache (`Players:GetNameFromUserIdAsync` in `pcall`, falling back to `"Player " .. tostring(uid)`).
- 5-second per-player write debounce (`lastWriteAt[uid]`) bypassed when `force == true`.
- `RefreshBoards()` fetches top 10 (`GetSortedAsync(false, 10)` -> `GetCurrentPage()`), updates `Row_1..Row_10` (`RankLabel`, `AvatarImage`, `PlayerName`, `ValueLabel`, row `Visible = true/false`), and sets `StatusLabel.Visible` appropriately.

In `src/ServerScriptService/ServerMain.server.luau`:
- Require `RewardService` and `LeaderboardService`, call `RewardService.Init(PlayerDataService, PlotService.ComputeBasePlotIncomePerSec)` and `LeaderboardService.Init(PlayerDataService)`.
- Create `rewardsSyncEvent = getOrCreateRE("Rewards_Sync")`.
- Bind `Rewards_GetState`, `Rewards_ClaimGift`, `Rewards_ClaimDaily` via `bindRF`, firing `rewardsSyncEvent:FireClient(player, RewardService.GetRewardState(player))` after claims.
- Set `RollService.SetOnRollFinished` to call `LeaderboardService.UpdatePlayerScores(player, false)` and `rewardsSyncEvent:FireClient(player, RewardService.GetRewardState(player))`.
- In `onPlayerAdded`:
  - After `LoadPlayer`, check `DataLoadFailed` attribute and warn/notify the player once if DataStore failed.
  - Call `local offline = PlotService.ApplyOfflineEarnings(player)` BEFORE `AssignPlot` (so `AssignPlot` doesn't race and `LastLogoutTime` is still intact), then `AssignPlot`, `RewardService.OnPlayerJoined(player, offline.amount, offline.seconds)`, `PlayerDataService.SyncPlayer(player)`, `rewardsSyncEvent:FireClient(player, RewardService.GetRewardState(player))`, and if `offline.amount > 0`, `PlayerDataService.NotifyPlayer(player, ("Welcome back! Your plot earned $%s while away!"):format(NumberFormat.Format(offline.amount)), Color3.fromRGB(120, 245, 130))`.
  - Call `task.spawn(LeaderboardService.UpdatePlayerScores, player, true)`.
- In `PlayerRemoving`: call `RewardService.ClearPlayer(player)` and `LeaderboardService.UpdatePlayerScores(player, true)` before `UnloadPlayer`.
- In the periodic loop: push `LeaderboardService.UpdatePlayerScores` + `LeaderboardService.RefreshBoards()` every `GameConfig.LeaderboardRefreshInterval` (60s), and refresh `PlotService` / `Rewards_Sync` cleanly if timed boosts expire!

- [ ] **Step 4: Run tests to verify they pass**

Run: `lune run tests/test_rewards_and_leaderboards.luau && lune run tests/test_server_core.luau`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/LeaderboardService.luau src/ServerScriptService/ServerMain.server.luau tests/test_rewards_and_leaderboards.luau
git commit -m "feat: add LeaderboardService and wire rewards, offline earnings, and leaderboards in ServerMain"
```

---

### Task 6: Client `ClientState`, `RewardsController` (`CLAIM!`, Free Gifts & Daily Reward Modals) & `ClientMain`

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/ClientState.luau`
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/RewardsController.luau`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau`
- Modify: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `IconImages.Gift`, `IconImages.Cash`, `IconImages.Close`, `UIStyle`, `RewardsConfig`, `Boosts`, `NumberFormat`, `Remotes.Rewards_Sync`, `Remotes.Rewards_GetState`, `Remotes.Rewards_ClaimGift`, `Remotes.Rewards_ClaimDaily`.
- Produces:
  - `ClientState.RewardState`, `ClientState.UpdateRewards(state)`, `ClientState.OnRewardsChanged(fn)`
  - `RewardsController.Init(rootGui)`

- [ ] **Step 1: Write failing tests in `tests/test_client_compile.luau`**

Add `"RewardsController.luau"` to `CLIENT_FILES` in `tests/test_client_compile.luau` and assert `ClientState.Update` merges `newData.DiscoveredPets` into `ClientState.DiscoveredPets` AND `ClientState.UpdateRewards` notifies `OnRewardsChanged` listeners.

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL (`Missing client file: .../RewardsController.luau`).

- [ ] **Step 3: Implement `ClientState.luau`, `RewardsController.luau`, `HUDController.luau` & `ClientMain.client.luau`**

1. In `ClientState.luau`:
   - Merge `newData.DiscoveredPets` in `ClientState.Update(newData)`.
   - Add `RewardState: any = nil`, `RewardListeners = {}`, `UpdateRewards(state)`, `OnRewardsChanged(fn)`.
2. Create `RewardsController.luau`:
   - Zero literal `rbxassetid://` strings (use `IconImages.Gift`, `IconImages.Cash`, `IconImages.Close`).
   - Top-left `CLAIM!` pill button (`ClaimHudButton`) with gift icon, bold `CLAIM!` text, and circular badge showing `claimableCount` (hidden when `0`), plus an active-boost strip underneath showing live countdown pills (`2x Luck 02:45`, `2x Money 04:12`, `2x XP`, `10x Lucky Throw x2`).
   - `FreeGiftsModal` (matching Screenshot 2): green header `"FREE GIFTS"`, top-right orange `Daily Reward` button with `!` badge when `dailyReady`, red `X` button, `"Play to unlock free gifts!"` subtitle, `4×2` grid of 8 gift cards with sunburst rays, pure-Luau stylized potion/die icons (or `IconImages.Cash` for Cash), live `MM:SS` lock countdown / green `CLAIM!` border / `CLAIMED` checkmark.
   - `DailyRewardModal` (matching Screenshot 3): orange/gold header `"DAILY REWARD"`, 7 vertical Day cards (`Day 1`–`Day 7`) with checkmark on claimed days, highlight on `nextDailyDay`, large green `CLAIM!` button or `NEXT IN Xh Ym` countdown, and footer `"Come back tomorrow for Day %d! Your plot keeps earning while you're away (up to 8 hours)."`
   - Live 1-second `task.spawn` heartbeat updating visible countdowns smoothly without waiting for server sync ticks.
3. In `HUDController.luau`:
   - Update `popPlotLbl.Text` to use `Boosts.GetPlayerCashMultiplier(Players.LocalPlayer, data, os.time())` so `Plot Income` reflects active `2x Money` boost.
4. In `ClientMain.client.luau`:
   - Require `RewardsController`, call `RewardsController.Init(rootGui)`, connect `Rewards_Sync.OnClientEvent` to `ClientState.UpdateRewards`, and invoke `Rewards_GetState` on startup so initial state populates immediately even if `ClientMain` loads after `OnPlayerAdded` fired.

- [ ] **Step 4: Run tests to verify they pass**

Run: `lune run tests/test_client_compile.luau`
Expected: `ALL CLIENT COMPILE & STATE TESTS PASSED`.

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/ClientState.luau src/StarterPlayer/StarterPlayerScripts/Client/RewardsController.luau src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau tests/test_client_compile.luau
git commit -m "feat: add RewardsController UI for CLAIM!, Free Gifts, Daily Rewards, and active boosts"
```

---

### Task 7: East-Wall Leaderboards, PlotOwnerBillboard & New Remotes (`build_place.py`, `default.project.json`, `verify_place.py`)

**Files:**
- Modify: `build_place.py`
- Modify: `default.project.json`
- Modify: `tests/verify_place.py`
- Regenerate: `RollAnEggDownAMountain.rbxlx`, `build/Plots.rbxmx`, `build/Leaderboards.rbxmx`

**Interfaces:**
- Produces:
  - `Plot_1..5.OwnerBillboardAnchor.PlotOwnerBillboard` (with `AvatarFrame.AvatarImage`, `OwnerName`, `PlotIncome`)
  - `Workspace.Leaderboards` (`Leaderboard_TopMoney`, `Leaderboard_LuckiestRoll`, `Leaderboard_MostEggs` at `X = 117.5`, `Z = -52, -30, -8`, each with `BoardScreen.BoardGui` containing `TitleLabel`, `StatusLabel`, `RowsContainer.Row_1..Row_10`)
  - `ReplicatedStorage.Remotes`: `Rewards_Sync` (`RemoteEvent`), `Rewards_GetState`, `Rewards_ClaimGift`, `Rewards_ClaimDaily` (`RemoteFunction`)

- [ ] **Step 1: Add failing assertions to `tests/verify_place.py`**

Add checks verifying:
- Every `Plot_1..Plot_5` has `OwnerBillboardAnchor.PlotOwnerBillboard`.
- `Workspace.Leaderboards` exists with `Leaderboard_TopMoney`, `Leaderboard_LuckiestRoll`, `Leaderboard_MostEggs`, each having `BoardScreen.BoardGui.RowsContainer` with 10 rows (`Row_1..Row_10`).
- `ReplicatedStorage.Remotes` contains `Rewards_Sync`, `Rewards_GetState`, `Rewards_ClaimGift`, `Rewards_ClaimDaily`.

- [ ] **Step 2: Run `python3 tests/verify_place.py` to verify it fails**

Run: `python3 tests/verify_place.py`
Expected: FAIL (`OwnerBillboardAnchor missing` / `Leaderboards missing`).

- [ ] **Step 3: Update `build_place.py` and `default.project.json`, then run `python3 build_place.py`**

In `build_place.py`:
- Add helper `make_plot_owner_billboard(px, py, pz)` attached to each `Plot_p_idx`:
  - Invisible anchored `OwnerBillboardAnchor` at `(px, py + 14.0, pz)` with `PlotOwnerBillboard` (`BillboardGui`, `Enabled=false`, `AlwaysOnTop=false`, `MaxDistance=160`, `Size=(180, 140)`): `AvatarFrame` (72×72 circle with white `UIStroke` + `AvatarImage`), `OwnerName`, `PlotIncome`.
- Add helper `build_leaderboards_model()` building `Workspace.Leaderboards`:
  - 3 assemblies (`Leaderboard_TopMoney` at `Z = -52`, `Leaderboard_LuckiestRoll` at `Z = -30`, `Leaderboard_MostEggs` at `Z = -8`, all at `X = 117.5, Y = 1459.0`) rotated `yaw = math.pi * 0.5` (or `Face = Left` on `BoardScreen` at `X = 117.5` facing `-X` directly into Summit Plaza — verify `Face` normal carefully in XML: `Enum.NormalId.Left` = `3` faces `-X` when unrotated, which avoids rotation confusion!).
  - Each `BoardScreen` (`Size = (1.0, 14.0, 18.0)`) has a dark border frame (`Size = (1.2, 15.2, 19.2)` behind it at `X = 118.2`), header sign, and `BoardGui` (`SurfaceGui`, `Face = 3` (`Left` -> `-X`), `CanvasSize = (600, 480)`) with `TitleLabel`, `StatusLabel`, and `RowsContainer` containing `Row_1`..`Row_10` (`RankLabel`, `AvatarImage`, `PlayerName`, `ValueLabel`).
- Add `Rewards_Sync` to `RemoteEvent` list and `Rewards_GetState`, `Rewards_ClaimGift`, `Rewards_ClaimDaily` to `RemoteFunction` list.
- Add `"Leaderboards"` to the `.rbxmx` export loop in `build_place.py`, and add `"Leaderboards": { "$path": "build/Leaderboards.rbxmx" }` to `default.project.json`.

- [ ] **Step 4: Run `build_place.py`, `verify_place.py`, and all Lune tests**

Run:
```bash
python3 build_place.py
python3 tests/verify_place.py
for f in tests/test_*.luau; do echo "=== $f ==="; lune run "$f"; done
```
Expected: `PLACE VERIFICATION PASSED` and all 6 Luau test suites pass!

- [ ] **Step 5: Verify live in Roblox Studio & Commit**

- Check `RollAnEggDownAMountain.rbxlx` in Studio (if Studio is open, stop Play / reload or sync via Rojo / `open_place`, start Play, verify `CLAIM!`, Free Gifts, Daily Reward, Plot Owner Card, East-wall Leaderboards, and zero script errors in `get_console_output`).
- Commit all changes cleanly.
