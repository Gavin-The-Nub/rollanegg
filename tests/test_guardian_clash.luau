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
	"GameConfig", "AreasConfig", "GuardiansConfig"
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"GuardianClashMath"
})
local repStorage = {
	Config = configFolder,
	Shared = sharedFolder,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		if name == "Shared" then return sharedFolder end
		return nil
	end,
}
configFolder.Parent = repStorage
sharedFolder.Parent = repStorage

local function customRequire(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder
			cache[target._path] = Runner.loadLuau(target._path, {
				script = { Name = target.Name, Parent = parent },
				require = customRequire,
			})
		end
		return cache[target._path]
	end
	error("Unexpected require: " .. tostring(target))
end

local AreasConfig = customRequire(configFolder.AreasConfig)
local GuardiansConfig = customRequire(configFolder.GuardiansConfig)
local GuardianClashMath = customRequire(sharedFolder.GuardianClashMath)

-- 1. All 19 biomes have a Guardian entry
assert(#GuardiansConfig.List == #AreasConfig.List, "Expected 19 guardians matching AreasConfig.List")
for _, area in ipairs(AreasConfig.List) do
	local g = GuardiansConfig.ByAreaKey[area.Key]
	assert(g ~= nil, "Missing guardian for area " .. area.Key)
	assert(typeof(g.Name) == "string" and #g.Name > 0, "Missing guardian Name for " .. area.Key)
	assert(typeof(g.ModelName) == "string" and #g.ModelName > 0, "Missing guardian ModelName for " .. area.Key)
	assert(g.RequiredPower > 0, "RequiredPower must be > 0 for " .. area.Key)
	assert(g.ClashDuration >= 3 and g.ClashDuration <= 6, "ClashDuration should be 3-6s")
end

-- 2. FindBlockingBiome stops at first undefeated biome gate
local forestEnd = AreasConfig.List[1].StartDistance + AreasConfig.List[1].Length
local savanaEnd = AreasConfig.List[2].StartDistance + AreasConfig.List[2].Length

local block1 = GuardianClashMath.FindBlockingBiome(AreasConfig.List, {}, forestEnd + 10)
assert(block1.blocked == true, "Should block at Forest gate when Forest not beaten")
assert(block1.areaIndex == 1 and block1.areaKey == "Forest", "Expected Forest gate")
assert(block1.gateDistance == forestEnd, "Expected Forest gateDistance")

local block2 = GuardianClashMath.FindBlockingBiome(AreasConfig.List, { Forest = true }, savanaEnd + 15)
assert(block2.blocked == true, "Should block at Savana gate when Forest beaten")
assert(block2.areaIndex == 2 and block2.areaKey == "Savana", "Expected Savana gate")

local noBlock = GuardianClashMath.FindBlockingBiome(AreasConfig.List, { Forest = true }, forestEnd + 5)
assert(noBlock.blocked == false, "Should not block when Forest beaten and distance < Savana gate")

-- 3. EvaluateClash handles base win, clutch tap win, and anti-exploit tap clamp
local baseWin = GuardianClashMath.EvaluateClash(100, 100, 0, 4, 0)
assert(baseWin.won == true, "Equal power should win with 0 taps")

local underLose = GuardianClashMath.EvaluateClash(85, 100, 0, 4, 0)
assert(underLose.won == false, "85% power with 0 taps should lose")

local clutchWin = GuardianClashMath.EvaluateClash(85, 100, 25, 4, 0)
assert(clutchWin.won == true, "85% power with 25 taps should clutch win")

local exploitLose = GuardianClashMath.EvaluateClash(10, 100, 99999, 4, 0)
assert(exploitLose.clampedTaps == 48, "Taps should clamp to 12 * clashDuration")
assert(exploitLose.won == false, "10% power cannot beat 100 even with max clamped taps")

-- 4. Turn-based combat math: BarMultiplier & BonusMultiplier
assert(math.abs(GuardianClashMath.BarMultiplier(0.0) - 0.45) < 1e-4, "BarMultiplier(0) == 0.45")
assert(math.abs(GuardianClashMath.BarMultiplier(0.85) - 1.0) < 1e-4, "BarMultiplier(0.85) == 1.0")
assert(math.abs(GuardianClashMath.BarMultiplier(1.0) - 1.0) < 1e-4, "BarMultiplier(1.0) == 1.0")
assert(math.abs(GuardianClashMath.BarMultiplier(-5) - 0.45) < 1e-4, "BarMultiplier clamps low")
assert(math.abs(GuardianClashMath.BarMultiplier(5) - 1.0) < 1e-4, "BarMultiplier clamps high")
assert(math.abs(GuardianClashMath.BarMultiplier(0 / 0) - 0.45) < 1e-4, "BarMultiplier guards NaN")

assert(math.abs(GuardianClashMath.BonusMultiplier("none") - 1.0) < 1e-4, "none bonus == 1.0")
assert(math.abs(GuardianClashMath.BonusMultiplier("great") - 1.25) < 1e-4, "great bonus == 1.25")
assert(math.abs(GuardianClashMath.BonusMultiplier("perfect") - 1.50) < 1e-4, "perfect bonus == 1.50")
assert(math.abs(GuardianClashMath.BonusMultiplier("hacked") - 1.0) < 1e-4, "unknown bonus defaults to 1.0")

-- 5. SimulateTurnBattle: Hit 1 is bar-only, Hits 2+ are circular-only;
--    skill bridge (~22% underpower wins with Perfect, 35% underpower loses)
local perfectTurns = {
	{ bar = 0.95, bonus = "none" },
	{ bar = 1.0, bonus = "perfect" },
	{ bar = 1.0, bonus = "perfect" },
}
local sloppyTurns = {
	{ bar = 0.25, bonus = "none" },
	{ bar = 1.0, bonus = "none" },
	{ bar = 1.0, bonus = "none" },
}

local equalPerfect = GuardianClashMath.SimulateTurnBattle(100, 100, 0, perfectTurns)
assert(equalPerfect.won == true, "100% power + green bar + perfect rings should win")
assert(equalPerfect.turnsPlayed == 3, "100% power + bar-only hit 1 + perfect rings should win in 3 turns")
assert(equalPerfect.bossHp == 0 and equalPerfect.playerHp > 0, "Boss HP 0, player alive")

-- Hit 1 must ignore any spoofed bonus; Hits 2+ must ignore any spoofed/low bar
local spoofedFirstBonus = GuardianClashMath.SimulateTurnBattle(100, 100, 0, {
	{ bar = 0.95, bonus = "perfect" },
	{ bar = 0.0, bonus = "perfect" },
})
local cleanTwoTurns = GuardianClashMath.SimulateTurnBattle(100, 100, 0, {
	{ bar = 0.95, bonus = "none" },
	{ bar = 1.0, bonus = "perfect" },
})
assert(
	spoofedFirstBonus.bossHp == cleanTwoTurns.bossHp and spoofedFirstBonus.won == false,
	"Turn 1 must ignore bonus and Turn 2 must ignore bar"
)

local equalSloppy = GuardianClashMath.SimulateTurnBattle(100, 100, 0, sloppyTurns)
assert(equalSloppy.won == false, "100% power + sloppy timing should lose")
assert(equalSloppy.playerHp == 0, "Player HP reaches 0 on boss 3rd attack")

local skillBridgeWin = GuardianClashMath.SimulateTurnBattle(78, 100, 0, perfectTurns)
assert(skillBridgeWin.won == true, "78% power + green bar + perfect rings should bridge the gap and win in 3 turns")
assert(skillBridgeWin.turnsPlayed == 3, "Skill bridge win takes 3 turns")

local tooWeakLose = GuardianClashMath.SimulateTurnBattle(65, 100, 0, perfectTurns)
assert(tooWeakLose.won == false, "65% power cannot win even with perfect timing")

local malformedLose = GuardianClashMath.SimulateTurnBattle(200, 100, 0, "not-a-table")
assert(malformedLose.won == false, "Malformed turn payload must be rejected")

local spoofedTurns = {
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
}
local spoofedLose = GuardianClashMath.SimulateTurnBattle(60, 100, 0, spoofedTurns)
assert(spoofedLose.won == false, "Spoofed out-of-range bar values must clamp and lose at 60% power")

local nanTurns = {
	{ bar = 0 / 0, bonus = "perfect" },
	{ bar = 0 / 0, bonus = "none" },
	{ bar = 0 / 0, bonus = "none" },
}
local nanRes = GuardianClashMath.SimulateTurnBattle(100, 100, 0, nanTurns)
assert(nanRes.won == false, "NaN bar values must clamp to 0 and not produce NaN boss HP")
assert(nanRes.bossHp == nanRes.bossHp and nanRes.bossHp > 0, "Boss HP must remain finite after NaN bar input")

-- 6. Defeat & Pet Showcase math helpers (GuardianFightMath)
local GuardianFightMath = Runner.loadLuau("src/ReplicatedStorage/Shared/GuardianFightMath.luau")

assert(GuardianFightMath.ORB_DROP_DURATION > 0, "ORB_DROP_DURATION should be positive")
assert(GuardianFightMath.ORB_HATCH_DURATION > 0, "ORB_HATCH_DURATION should be positive")
assert(GuardianFightMath.PET_POPIN_DURATION > 0, "PET_POPIN_DURATION should be positive")

local startP = Vector3.new(10, 4014, -12)
local padP = Vector3.new(10, 4000.2, -12)
local orbStart = GuardianFightMath.OrbDropSample(0, startP, padP)
local orbMid = GuardianFightMath.OrbDropSample(0.65, startP, padP)
local orbEnd = GuardianFightMath.OrbDropSample(1, startP, padP)
assert(math.abs(orbStart.pos.Y - startP.Y) < 0.1, "Orb starts at burstPos height")
assert(orbMid.pos.Y > padP.Y + 0.5, "Orb bounces above pad during mid-drop")
assert(orbMid.bounceIndex >= 1, "Orb registers bounce after first impact")
assert(math.abs(orbEnd.pos.Y - (padP.Y + 1.5)) < 0.2, "Orb settles at hover height above pad")
assert(orbEnd.bounceIndex == 2, "Orb completes 2 bounces by alpha = 1")

local pop0 = GuardianFightMath.PetPopScale(0)
local popMid = GuardianFightMath.PetPopScale(0.62)
local popEnd = GuardianFightMath.PetPopScale(1)
assert(pop0 <= 0.25, "PetPopScale starts small")
assert(popMid > 1.05, "PetPopScale overshoots > 1.0 for juicy spring pop")
assert(math.abs(popEnd - 1.0) < 1e-3, "PetPopScale settles at 1.0")

local function vecMag(v: Vector3): number
	return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
end

local baseCam = Vector3.new(-3, 4006.5, 6)
local camPos0, lookPos0 = GuardianFightMath.ShowcaseOrbitCamera(0, padP, baseCam)
local camPos1, lookPos1 = GuardianFightMath.ShowcaseOrbitCamera(1.2, padP, baseCam)
assert(vecMag(camPos0 - baseCam) < 0.5, "Orbit starts near baseCamPos")
assert(vecMag(camPos1 - camPos0) > 1.0, "Orbit moves camera smoothly over time")
assert(lookPos0.Y < padP.Y + 2.5 and lookPos1.Y < padP.Y + 2.5, "Look target frames pet cleanly above lower reward card")

print("ALL GUARDIAN CLASH TESTS PASSED")
