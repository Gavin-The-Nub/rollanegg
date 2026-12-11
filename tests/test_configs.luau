--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local function loadConfigTree()
	local configCache: { [string]: any } = {}
	local order = {
		"GameConfig",
		"RarityConfig",
		"AreasConfig",
		"EggsConfig",
		"TrailsConfig",
		"PetsConfig",
		"MutationsConfig",
		"LevelConfig",
		"StandsConfig",
		"FenceConfig",
		"SoundsConfig",
		"RewardsConfig",
		"MonetizationConfig",
		"CodesConfig",
	}
	local fakeParent: { [string]: any } = {}
	for _, name in ipairs(order) do
		fakeParent[name] = { Name = name, _path = "src/ReplicatedStorage/Config/" .. name .. ".luau" }
	end
	function fakeParent:WaitForChild(childName: string)
		return fakeParent[childName]
	end
	local function customRequire(target: any)
		if typeof(target) == "table" and target._path then
			if configCache[target.Name] == nil then
				local scriptStub = { Name = target.Name, Parent = fakeParent }
				configCache[target.Name] = Runner.loadLuau(target._path, {
					script = scriptStub,
					require = customRequire,
				})
			end
			return configCache[target.Name]
		end
		error("Unexpected require target: " .. tostring(target))
	end
	for _, name in ipairs(order) do
		customRequire(fakeParent[name])
	end
	return configCache
end

local cfg = loadConfigTree()

-- 0. GameConfig geometry & core defaults
Runner.assertEq(cfg.GameConfig.SummitY, 1450, "SummitY must be 1450")
Runner.assertEq(cfg.GameConfig.LaunchZ, -65, "LaunchZ must be -65")
Runner.assertEq(cfg.GameConfig.SlopeStartZ, -75, "SlopeStartZ must be -75")
Runner.assertEq(cfg.GameConfig.SlopeStartY, 1448, "SlopeStartY must be 1448")
Runner.assertEq(cfg.GameConfig.SlopeEndZ, -3200, "SlopeEndZ must be -3200")
Runner.assertEq(cfg.GameConfig.SlopeEndY, 50, "SlopeEndY must be 50")
Runner.assertEq(cfg.GameConfig.TrackHalfWidth, 70, "TrackHalfWidth must be 70")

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

-- 1. AreasConfig has all 19 areas with continuous distances & visual slope
Runner.assertEq(cfg.AreasConfig.Count(), 19, "Expected 19 zones")
local prevDist = cfg.AreasConfig.StartGap
local prevZ = cfg.AreasConfig.List[1].VisualStartZ
local prevY = cfg.AreasConfig.List[1].VisualStartY
Runner.assertNear(prevZ, cfg.GameConfig.SlopeStartZ, 1e-4, "First zone starts at SlopeStartZ")
Runner.assertNear(prevY, cfg.GameConfig.SlopeStartY, 1e-4, "First zone starts at SlopeStartY")
for i, area in ipairs(cfg.AreasConfig.List) do
	Runner.assertNear(area.StartDistance, prevDist, 1e-4, "Distance continuity at " .. area.Key)
	prevDist += area.Length
	Runner.assertTrue(area.VisualEndZ < area.VisualStartZ, "Visual slope must go down -Z at " .. area.Key)
	Runner.assertTrue(area.VisualEndY < area.VisualStartY, "Visual slope must drop in Y at " .. area.Key)
	if i > 1 then
		Runner.assertNear(area.VisualStartZ, prevZ, 1e-4, "Visual Z continuity at " .. area.Key)
		Runner.assertNear(area.VisualStartY, prevY, 1e-4, "Visual Y continuity at " .. area.Key)
	end
	prevZ = area.VisualEndZ
	prevY = area.VisualEndY

	Runner.assertEq(cfg.AreasConfig.Get(i).Key, area.Key, "AreasConfig.Get matches index")
	Runner.assertEq(cfg.AreasConfig.IndexByKey[area.Key], i, "IndexByKey matches index")
	Runner.assertEq(cfg.AreasConfig.ByKey[area.Key].Key, area.Key, "ByKey matches key")

	-- Every rarity in RarityPattern must have at least one pet in PetsConfig for this area
	for _, rar in ipairs(area.RarityPattern) do
		local matches = cfg.PetsConfig.GetForZoneAndRarity(area.Key, rar)
		Runner.assertTrue(#matches >= 1, ("Missing pet for %s/%s"):format(area.Key, rar))
		Runner.assertEq(cfg.RarityConfig.Get(rar).Name, rar, "Rarity exists in RarityConfig: " .. rar)
	end
end
Runner.assertNear(prevZ, cfg.GameConfig.SlopeEndZ, 1e-4, "Last zone ends at SlopeEndZ")
Runner.assertNear(prevY, cfg.GameConfig.SlopeEndY, 1e-4, "Last zone ends at SlopeEndY")
Runner.assertNear(cfg.AreasConfig.TotalDistance, prevDist, 1e-4, "TotalDistance matches cumulative zone lengths")
Runner.assertEq(cfg.AreasConfig.ProgressForDistance(0), 0, "Progress at 0 is 0")
Runner.assertTrue(cfg.AreasConfig.ProgressForDistance(cfg.AreasConfig.TotalDistance) > 18, "Progress at end covers all 19 areas")

-- 2. RarityConfig & MutationsConfig lookups
Runner.assertEq(#cfg.RarityConfig.List, 13, "Expected 13 rarities")
Runner.assertEq(cfg.RarityConfig.IndexOf("Common"), 1, "Common index is 1")
Runner.assertEq(cfg.RarityConfig.IndexOf("Sovereign"), 13, "Sovereign index is 13")
Runner.assertEq(cfg.RarityConfig.Get("NonExistent").Name, "Common", "Rarity fallback returns Common")

Runner.assertEq(#cfg.MutationsConfig.List, 7, "Expected 7 mutations")
Runner.assertEq(cfg.MutationsConfig.Get("Void").Multiplier, 35.0, "Void multiplier is 35x")
Runner.assertEq(cfg.MutationsConfig.Get("Rainbow").Multiplier, 20.0, "Rainbow multiplier is 20x")
Runner.assertEq(cfg.MutationsConfig.Get("Unknown").Name, "None", "Mutation fallback returns None")
Runner.assertEq(cfg.MutationsConfig.Size.Step, 1.5, "Size step is 1.5x")
Runner.assertEq(cfg.MutationsConfig.Size.IncomeExponent, 1.8, "Size income exponent is 1.8")

-- 2b. TrailsConfig has 20 ordered trails with monotonic prices & XP multipliers
Runner.assertEq(cfg.TrailsConfig.Count(), 20, "Expected 20 trails")
Runner.assertEq(cfg.TrailsConfig.Get("StarterTrail").XpMultiplier, 1.0, "StarterTrail is 1.0x")
local prevTrailPrice = -1
local prevTrailMult = 0
for idx, trail in ipairs(cfg.TrailsConfig.List) do
	Runner.assertEq(trail.Order, idx, "Trail order matches index")
	Runner.assertTrue(trail.Price > prevTrailPrice, "Trail prices strictly increase")
	Runner.assertTrue(trail.XpMultiplier > prevTrailMult, "Trail XP multipliers strictly increase")
	prevTrailPrice = trail.Price
	prevTrailMult = trail.XpMultiplier
end

-- 3. LevelConfig monotonically increases throw power and XP
Runner.assertTrue(cfg.LevelConfig.ThrowPowerForLevel(10) > cfg.LevelConfig.ThrowPowerForLevel(1), "Power increases")
Runner.assertTrue(cfg.LevelConfig.XpForLevel(10) > cfg.LevelConfig.XpForLevel(1), "XP increases")
Runner.assertTrue(cfg.LevelConfig.MaxLevel > 100, "MaxLevel covers full mountain")
Runner.assertEq(cfg.LevelConfig.LevelForDistance(cfg.LevelConfig.ThrowPowerForLevel(1)), 1, "LevelForDistance(L1) == 1")
Runner.assertEq(cfg.LevelConfig.LevelForDistance(cfg.LevelConfig.ThrowPowerForLevel(25)), 25, "LevelForDistance(L25) == 25")
Runner.assertEq(cfg.LevelConfig.EffectiveThrowPower(20, 0), cfg.LevelConfig.ThrowPowerForLevel(20), "EffectiveThrowPower(0) returns max")
Runner.assertEq(cfg.LevelConfig.EffectiveThrowPower(20, 1), cfg.LevelConfig.MinThrowPower, "EffectiveThrowPower clamps below MinThrowPower")

-- 4. Eggs, Stands, Fence, Pets configs valid
Runner.assertTrue(#cfg.EggsConfig.List >= 6, "At least 6 eggs")
Runner.assertEq(cfg.EggsConfig.Get("BasicEgg").Price, 25, "BasicEgg price is 25")
for _, egg in ipairs(cfg.EggsConfig.List) do
	Runner.assertTrue(typeof(egg.ModelName) == "string" and #egg.ModelName > 0, "Egg has ModelName: " .. tostring(egg.Id))
end
Runner.assertTrue(cfg.StandsConfig.Count() >= 50, "At least 50 stands")
Runner.assertEq(cfg.StandsConfig.Get(1).Name, "Wooden Bar", "First stand is Wooden Bar")
Runner.assertEq(cfg.FenceConfig.SlotsFor(0), cfg.GameConfig.BasePetSlots, "Base slots match GameConfig")
Runner.assertTrue(cfg.FenceConfig.SlotsFor(1) > cfg.GameConfig.BasePetSlots, "Upgrade 1 increases slots")
Runner.assertEq(cfg.FenceConfig.MaxLevel(), #cfg.FenceConfig.Upgrades, "MaxLevel matches Upgrades length")
Runner.assertEq(cfg.FenceConfig.Get(1).Slots, 10, "Fence level 1 has 10 slots")
Runner.assertTrue(cfg.PetsConfig.Get("Forest_Snail") ~= nil, "Forest_Snail exists")
for petId, pet in pairs(cfg.PetsConfig.List) do
	Runner.assertTrue(typeof(pet.ModelName) == "string" and #pet.ModelName > 0, "Pet has ModelName: " .. tostring(petId))
end

-- 8. Offline/Leaderboard GameConfig & RewardsConfig
Runner.assertEq(cfg.GameConfig.OfflineEarningsMaxSeconds, 28800, "OfflineEarningsMaxSeconds is 8 hours")
Runner.assertEq(cfg.GameConfig.LeaderboardRefreshInterval, 60, "LeaderboardRefreshInterval is 60s")
Runner.assertEq(#cfg.RewardsConfig.FreeGifts, 8, "Expected 8 FreeGifts")
Runner.assertEq(cfg.RewardsConfig.FreeGifts[1].UnlockSeconds, 0, "FreeGift 1 unlocks immediately")
Runner.assertEq(cfg.RewardsConfig.FreeGifts[8].UnlockSeconds, 1740, "FreeGift 8 unlocks at 29m")
Runner.assertEq(#cfg.RewardsConfig.DailyRewards, 7, "Expected 7 DailyRewards")
Runner.assertEq(cfg.RewardsConfig.ComputeCashReward({ BaseMin = 1000, IncomeSeconds = 60 }, 5), 1000, "Cash reward respects BaseMin")
Runner.assertEq(cfg.RewardsConfig.ComputeCashReward({ BaseMin = 1000, IncomeSeconds = 60 }, 100), 6000, "Cash reward scales with plot $/s")

-- 9. CodesConfig
local CodesConfig = cfg.CodesConfig
Runner.assertTrue(typeof(CodesConfig.List) == "table" and #CodesConfig.List >= 2, "CodesConfig.List should contain starter codes")
for _, entry in ipairs(CodesConfig.List) do
	Runner.assertTrue(typeof(entry.Code) == "string" and entry.Code == string.upper(entry.Code), "Code must be uppercase")
	Runner.assertTrue(typeof(entry.Label) == "string" and entry.Label ~= "", "Code must have non-empty Label")
	Runner.assertTrue((entry.Cash or 0) > 0 or entry.Boost ~= nil, "Code must grant Cash or a Boost")
end
Runner.assertTrue(CodesConfig.Get(" release ") ~= nil, "CodesConfig.Get should trim and uppercase")
Runner.assertEq(CodesConfig.Get("DOES_NOT_EXIST_999"), nil, "Unknown code should return nil")

print("ALL CONFIG TESTS PASSED")
