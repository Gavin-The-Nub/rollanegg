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
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "AurasConfig", "TrailsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig"
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"SlopeMath", "RollMeterMath", "PetRoll", "Boosts", "NumberFormat", "EggHatchMath", "PullUpAnimMath", "ThrowAnimMath", "RollFXMath"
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
	error("Unknown require: " .. tostring(target))
end

local AreasConfig = customRequire(configFolder.AreasConfig)
local GameConfig = customRequire(configFolder.GameConfig)
local SlopeMath = customRequire(sharedFolder.SlopeMath)
local RollMeterMath = customRequire(sharedFolder.RollMeterMath)
local PetRoll = customRequire(sharedFolder.PetRoll)
local NumberFormat = customRequire(sharedFolder.NumberFormat)

-- SlopeMath tests
local pLaunch, pitchLaunch = SlopeMath.LogicalToWorld(0, 0)
Runner.assertNear(pLaunch.Y, GameConfig.SummitY, 1e-4, "Distance 0 is at SummitY")
Runner.assertNear(pLaunch.Z, GameConfig.LaunchZ, 1e-4, "Distance 0 is at LaunchZ")
Runner.assertNear(pitchLaunch, -0.35, 1e-4, "Launch pitch is -0.35")

local pStart, pitchStart = SlopeMath.LogicalToWorld(AreasConfig.StartGap, 0)
local pEnd, pitchEnd = SlopeMath.LogicalToWorld(AreasConfig.TotalDistance, 0)
Runner.assertTrue(pStart.Y > 1400, "Start is at summit")
Runner.assertNear(pEnd.Y, 50, 1.0, "End is at bottom of mountain")
Runner.assertTrue(pEnd.Z < -3100, "End is far down -Z")
Runner.assertTrue(pitchStart < 0 and pitchEnd < 0, "Slope pitch is downward")

local pClampedLeft = SlopeMath.LogicalToWorld(100, -999)
local pClampedRight = SlopeMath.LogicalToWorld(100, 999)
Runner.assertNear(pClampedLeft.X, -GameConfig.TrackHalfWidth + 6, 1e-4, "Left lateral offset clamped")
Runner.assertNear(pClampedRight.X, GameConfig.TrackHalfWidth - 6, 1e-4, "Right lateral offset clamped")

local zBefore = SlopeMath.GetZoneAtDistance(0)
Runner.assertEq(zBefore.Key, "Forest", "Distance 0 maps to Forest")
local zFirst = SlopeMath.GetZoneAtDistance(AreasConfig.StartGap)
Runner.assertEq(zFirst.Key, "Forest", "StartGap is Forest")
local zLast = SlopeMath.GetZoneAtDistance(AreasConfig.TotalDistance)
Runner.assertEq(zLast.Key, "ShadowRealm", "TotalDistance is ShadowRealm")
local zBeyond = SlopeMath.GetZoneAtDistance(AreasConfig.TotalDistance + 5000)
Runner.assertEq(zBeyond.Key, "ShadowRealm", "Beyond TotalDistance maps to ShadowRealm")

local distMin = SlopeMath.ComputeTargetDistance(1, 0, -1)
Runner.assertNear(distMin, AreasConfig.StartGap, 1e-4, "ComputeTargetDistance clamps to StartGap")
local distMax = SlopeMath.ComputeTargetDistance(1e9, 1, 1)
Runner.assertNear(distMax, AreasConfig.TotalDistance, 1e-4, "ComputeTargetDistance clamps to TotalDistance")
local distExact = SlopeMath.ComputeTargetDistance(100, 1, 0)
Runner.assertNear(distExact, 100 + GameConfig.Throw.MeterBonusStuds, 1e-4, "ComputeTargetDistance uses PushPower + BonusStuds")

-- Constant visual cruise-speed checks (~160 visual studs/sec, ~1.5s/biome, ~22s full mountain)
Runner.assertTrue(SlopeMath.TOTAL_VISUAL_DISTANCE > 3300 and SlopeMath.TOTAL_VISUAL_DISTANCE < 3600, "Total visual distance matches 14-biome slope")
for _, testDist in ipairs({ 0, AreasConfig.StartGap, 55, 173, 500, 1500, AreasConfig.TotalDistance }) do
	local vis = SlopeMath.LogicalToVisualDistance(testDist)
	local back = SlopeMath.VisualToLogicalDistance(vis)
	Runner.assertNear(back, testDist, 1e-3, "VisualToLogicalDistance round-trips logical distance " .. tostring(testDist))
end

local durShort = SlopeMath.ComputeRollDuration(55)
local durForest = SlopeMath.ComputeRollDuration(173)
local durMid = SlopeMath.ComputeRollDuration(1000)
local durFull = SlopeMath.ComputeRollDuration(AreasConfig.TotalDistance)
Runner.assertTrue(durShort >= 0.85 and durShort <= 1.3, "Short weak throw duration is snappy (~0.85..1.3s), got " .. tostring(durShort))
Runner.assertTrue(durForest > 1.4 and durForest < 2.2, "1-biome Forest duration is ~1.5-2.0s, got " .. tostring(durForest))
Runner.assertTrue(durMid > durForest and durFull > durMid, "Roll duration grows linearly with visual slope distance")
Runner.assertTrue(durFull >= 20.0 and durFull <= 24.0, "Full 14-biome mountain run is ~22s cruise, got " .. tostring(durFull))
Runner.assertNear(SlopeMath.ComputeRollDuration(1e6), durFull, 1e-4, "RollDuration beyond TotalDistance clamps to full mountain duration")

-- Verify weak/mid/strong rolls cruise at the SAME visual world speed (~160 studs/sec)
local function measureCruiseSpeed(dist: number): number
	local dur = SlopeMath.ComputeRollDuration(dist)
	local seg = SlopeMath.SampleTrajectory(dist, 100, 0)
	local iA = 40
	local iB = 60
	local vA = SlopeMath.LogicalToVisualDistance(seg[iA].dist)
	local vB = SlopeMath.LogicalToVisualDistance(seg[iB].dist)
	local dt = ((iB - iA) / 100) * dur
	return (vB - vA) / dt
end
local speedForest = measureCruiseSpeed(260)
local speedMid = measureCruiseSpeed(1200)
local speedMax = measureCruiseSpeed(AreasConfig.TotalDistance)
Runner.assertNear(speedForest, GameConfig.Throw.SurfCruiseSpeed, 6.0, "Early roll cruises at SurfCruiseSpeed")
Runner.assertNear(speedMid, GameConfig.Throw.SurfCruiseSpeed, 4.0, "Mid roll cruises at SurfCruiseSpeed")
Runner.assertNear(speedMax, GameConfig.Throw.SurfCruiseSpeed, 4.0, "Max-strength roll cruises at exact same SurfCruiseSpeed")

-- Segment trajectory starts at startDist and ends at endDist cleanly
local segCont = SlopeMath.SampleTrajectorySegment(173, 500, 40, 0)
Runner.assertNear(segCont[1].dist, 173, 1e-2, "Continuation segment starts at gate distance")
Runner.assertNear(segCont[#segCont].dist, 500, 1e-2, "Continuation segment ends at target distance")
Runner.assertTrue(SlopeMath.ComputeRollDuration(500, 173) < SlopeMath.ComputeRollDuration(500, 0), "Segment duration covers only remaining visual span")

local traj = SlopeMath.SampleTrajectory(500, 20, 0)
Runner.assertEq(#traj, 21, "Trajectory has numSteps + 1 points")
Runner.assertTrue(traj[1].pos.Y > traj[#traj].pos.Y, "Trajectory descends")
Runner.assertTrue(traj[#traj].rotX > traj[1].rotX, "Spin increases along trajectory")
local trajDefault = SlopeMath.SampleTrajectory(500)
Runner.assertEq(#trajDefault, 65, "Default SampleTrajectory has 65 points")
local trajZero = SlopeMath.SampleTrajectory(500, 0)
Runner.assertEq(#trajZero, 2, "SampleTrajectory(500, 0) clamps steps to 1 (2 points)")
for idx, pt in ipairs(trajZero) do
	Runner.assertTrue(pt.pos.X == pt.pos.X and pt.pos.Y == pt.pos.Y and pt.pos.Z == pt.pos.Z, "Trajectory point " .. idx .. " pos has no NaN")
	Runner.assertTrue(pt.rotX == pt.rotX, "Trajectory point " .. idx .. " rotX has no NaN")
end

-- RollMeterMath tests (exponential needle + bonus studs + ratings)
local halfP = RollMeterMath.HalfPeriod()
Runner.assertTrue(halfP > 0.5 and halfP < 2.0, "HalfPeriod in expected range")
Runner.assertNear(RollMeterMath.Position(0), 0, 1e-4, "Position(0) == 0")
Runner.assertNear(RollMeterMath.Position(halfP), 1, 1e-4, "Position(HalfPeriod) == 1")
Runner.assertNear(RollMeterMath.Position(2 * halfP), 0, 1e-4, "Position(2*HalfPeriod) == 0")
-- Exponential acceleration: midpoint in time is strictly below 0.5 in position
Runner.assertTrue(RollMeterMath.Position(halfP * 0.5) < 0.5, "Needle accelerates exponentially toward top")
Runner.assertEq(RollMeterMath.BonusStuds(0), 0, "BonusStuds(0) == 0")
Runner.assertEq(RollMeterMath.BonusStuds(1), GameConfig.Throw.MeterBonusStuds, "BonusStuds(1) == MeterBonusStuds")
Runner.assertEq(RollMeterMath.RatingFor(0.95).Text, "PERFECT!", "0.95 is PERFECT!")
Runner.assertEq(RollMeterMath.RatingFor(0.2).Text, "BAD", "0.2 is BAD")

-- Boosts tests (Aura + Index Trail + Gamepass hooks)
local Boosts = customRequire(sharedFolder.Boosts)
Runner.assertNear(Boosts.GetAuraMultiplier("StarterAura"), 1.0, 1e-4, "StarterAura 1x")
Runner.assertNear(Boosts.GetAuraMultiplier("ForestAura"), 1.25, 1e-4, "ForestAura 1.25x")
Runner.assertNear(Boosts.GetTrailCashMultiplier("ForestIndexTrail"), 1.02, 1e-4, "ForestIndexTrail +2% Money")
Runner.assertNear(Boosts.GetTrailCashMultiplier("MythicalParadiseIndexTrail"), 1.20, 1e-4, "MythicalParadiseIndexTrail +20% Money")
Runner.assertNear(Boosts.GetTrailPowerMultiplier("ShadowRealmIndexTrail"), 1.18, 1e-4, "ShadowRealmIndexTrail +18% Power")
Runner.assertNear(Boosts.GetTrailPowerMultiplier("ForestIndexTrail"), 1.0, 1e-4, "Money trail gives 1x Power")
local mockPlr = {
	GetAttribute = function(_, attr: string)
		if attr == "GamepassXpMult" then return 2 end
		if attr == "GamepassCashMult" then return 3 end
		if attr == "GamepassLuckRolls" then return 2 end
		return nil
	end,
}
Runner.assertNear(Boosts.GetPlayerXpMultiplier(mockPlr, { EquippedAura = "DesertAura" }), 4.0, 1e-4, "DesertAura 2x * GamepassXpMult 2x = 4x")
Runner.assertNear(Boosts.GetPlayerXpMultiplier(mockPlr, { EquippedAura = "DesertAura", EquippedTrail = "ShadowRealmIndexTrail" }), 4.72, 1e-4, "DesertAura 2x * PowerTrail 1.18x * Gamepass 2x = 4.72x")
Runner.assertNear(Boosts.GetPlayerCashMultiplier(mockPlr, { EquippedTrail = "MythicalParadiseIndexTrail" }), 3.60, 1e-4, "GamepassCashMult 3x * MoneyTrail 1.20x = 3.60x")
Runner.assertNear(Boosts.GetGamepassCashMultiplier(mockPlr), 3.0, 1e-4, "GamepassCashMult 3x")
Runner.assertEq(Boosts.GetLuckRolls(mockPlr), 3, "LuckRolls = 1 + 2")

-- PetRoll tests (SubArea ceilings, Gaussian weights, anti-repeat, luck rolls)
local rng = Random.new(42)
local rolled = PetRoll.RollForDistance(AreasConfig.TotalDistance, 1, rng)
Runner.assertEq(rolled.area, "ShadowRealm", "Rolled in ShadowRealm")
Runner.assertEq(rolled.areaName, "Shadow Realm", "Rolled areaName matches")
Runner.assertTrue(typeof(rolled.petId) == "string" and #rolled.petId > 0, "petId present")
Runner.assertTrue(typeof(rolled.modelName) == "string" and #rolled.modelName > 0, "modelName present")
Runner.assertTrue(typeof(rolled.name) == "string" and #rolled.name > 0, "name present")
Runner.assertTrue(typeof(rolled.rarity) == "string" and #rolled.rarity > 0, "rarity present")
Runner.assertTrue(typeof(rolled.mutation) == "string" and #rolled.mutation > 0, "mutation present")
Runner.assertTrue(rolled.multiplier >= 1.0, "multiplier >= 1.0")
Runner.assertTrue(rolled.size >= 1.0, "size >= 1.0")
Runner.assertTrue(rolled.finalIncome >= rolled.baseIncome, "Final income >= base income")

-- SubArea 1 hard ceiling: depth 0.1 in Forest never rolls rank > 4
local forestFrontWeights = PetRoll.WeightsForDepth(AreasConfig.List[1], 0.1)
for rank = 5, 8 do
	Runner.assertNear(forestFrontWeights[rank], 0, 1e-6, "SubArea 1 blocks rank " .. rank)
end

-- Anti-repeat variation slashes weight of most recent model
local varWeights = PetRoll.ApplyVariation(forestFrontWeights, customRequire(configFolder.PetsConfig).ByArea.Forest, { "Frog" })
Runner.assertTrue(varWeights[2] < forestFrontWeights[2] * 0.05, "Anti-repeat strongly suppresses immediate repeat Frog")

local rolledForest = PetRoll.RollForDistance(AreasConfig.StartGap, 1, Random.new(7))
Runner.assertEq(rolledForest.area, "Forest", "Rolled in Forest")
Runner.assertTrue(rolledForest.finalIncome >= 1, "Forest finalIncome >= 1")

-- Determinism with same seed
local r1 = PetRoll.RollForDistance(500, 2, Random.new(123))
local r2 = PetRoll.RollForDistance(500, 2, Random.new(123))
Runner.assertEq(r1.petId, r2.petId, "Deterministic petId for same seed")
Runner.assertEq(r1.mutation, r2.mutation, "Deterministic mutation for same seed")
Runner.assertNear(r1.size, r2.size, 1e-6, "Deterministic size for same seed")

-- NumberFormat tests
Runner.assertEq(NumberFormat.Format(0 / 0), "0", "Format NaN -> 0")
Runner.assertEq(NumberFormat.Format(0), "0", "Format 0")
Runner.assertEq(NumberFormat.Format(950), "950", "Format < 1000")
Runner.assertEq(NumberFormat.Format(1000), "1K", "Format 1000 -> 1K")
Runner.assertEq(NumberFormat.Format(1500), "1.5K", "Format 1.5K")
Runner.assertEq(NumberFormat.Format(2500000), "2.5M", "Format 2.5M")
Runner.assertEq(NumberFormat.Format(3000000000), "3B", "Format 3B")
Runner.assertEq(NumberFormat.Format(999.96), "1K", "Format 999.96 -> 1K")
Runner.assertEq(NumberFormat.Format(999950), "1M", "Format 999950 -> 1M")
Runner.assertEq(NumberFormat.Format(math.huge), "INF", "Format +inf -> INF")
Runner.assertEq(NumberFormat.Format(-math.huge), "-INF", "Format -inf -> -INF")
Runner.assertEq(NumberFormat.Format(1e36), "1Ud", "Format 1e36 -> 1Ud")
Runner.assertEq(NumberFormat.Format(1e39), "1Dd", "Format 1e39 -> 1Dd")
Runner.assertEq(NumberFormat.Format(1e40), "10Dd", "Format 1e40 -> 10Dd")
Runner.assertEq(NumberFormat.Format(1e63), "1Vg", "Format 1e63 -> 1Vg")
Runner.assertEq(NumberFormat.Format(1e303), "1Ce", "Format 1e303 -> 1Ce")
Runner.assertEq(NumberFormat.Format(1e306), "1000Ce", "Format very large float without %d overflow")

-- EggHatchMath tests
local EggHatchMath = customRequire(sharedFolder.EggHatchMath)
Runner.assertEq(#EggHatchMath.BURST_FRACS, 13, "EggHatchMath has 13 burst timings")
local s0 = EggHatchMath.StepHatch(0, 5.0, 4.0, 0, true)
Runner.assertNear(s0.alpha, 0, 1e-4, "StepHatch alpha=0 at t=0")
Runner.assertNear(s0.liftY, 4.0 * 1.4, 1e-4, "StepHatch initial drop height")
Runner.assertTrue(not s0.shouldExplode, "Does not explode at t=0")

local crackCount = 0
local lastB = 0
for stepIdx = 1, 100 do
	local t = (stepIdx / 100) * 4.95
	local st = EggHatchMath.StepHatch(t, 5.0, 4.0, lastB, false)
	lastB = st.burstIndex
	if st.isCrack then
		crackCount += 1
	end
end
Runner.assertEq(crackCount, 5, "StepHatch triggers 5 crack bursts across hatch duration")

local sFinal = EggHatchMath.StepHatch(4.75, 5.0, 4.0, lastB, false)
Runner.assertTrue(sFinal.isFinalShake, "StepHatch enters final frantic shake at alpha >= 0.9")
local sEnd = EggHatchMath.StepHatch(4.98, 5.0, 4.0, lastB, false)
Runner.assertTrue(sEnd.shouldExplode, "StepHatch triggers explosion near end of duration")

local camStart = EggHatchMath.ComputeHatchCameraParams(Vector3.new(0, 10, 0), 4.0, 0, 0)
local camEnd = EggHatchMath.ComputeHatchCameraParams(Vector3.new(0, 10, 0), 4.0, 0, 1)
Runner.assertNear(camStart.fov, 62, 1e-4, "Hatch camera starts at FOV 62")
Runner.assertNear(camEnd.fov, 50, 1e-4, "Hatch camera zooms to FOV 50")

local revCam = EggHatchMath.ComputeRevealCameraParams(0, -1, Vector3.new(0, 5, 0), Vector3.new(4, 4, 4), 1920, 1080, 0)
Runner.assertNear(revCam.fov, 55, 1e-4, "Reveal camera uses FOV 55")
Runner.assertTrue(revCam.camDist > 4, "Reveal camera auto-fits outside pet radius")

local slopeSpot = Vector3.new(0, 800, -1000)
local slopeBoxCenter = slopeSpot + Vector3.new(0, 4, 0)
local slopeCam = EggHatchMath.ComputeSlopedRevealCamera(slopeSpot, slopeBoxCenter, Vector3.new(8, 8, 10), 0.45, 1920, 1080, 0)
local floorAtSlopeCam = slopeSpot.Y + (slopeCam.camPos.Z - slopeSpot.Z) * 0.45
Runner.assertNear(slopeCam.camPos.X, slopeSpot.X, 1e-4, "Sloped reveal camera centers cleanly along Z axis at t=0")
Runner.assertTrue(slopeCam.camPos.Z > slopeSpot.Z + 10, "Sloped reveal camera sits uphill (+Z) looking downhill")
Runner.assertTrue(slopeCam.camPos.Y >= floorAtSlopeCam + 4.4, "Sloped reveal camera stays safely above uphill slope floor")

local pop0 = EggHatchMath.ComputePetPopScale(0, 0.4)
local popMid = EggHatchMath.ComputePetPopScale(0.24, 0.4)
local popDone = EggHatchMath.ComputePetPopScale(0.4, 0.4)
Runner.assertNear(pop0, 0.05, 1e-4, "Pet pop starts at 0.05")
Runner.assertTrue(popMid > 1.0, "Pet pop overshoots 1.0 with BackOut ease")
Runner.assertNear(popDone, 1.0, 1e-4, "Pet pop settles at 1.0")

local fill = EggHatchMath.MakeLetterReveal("DRAGON")
Runner.assertEq(fill(0), "______", "Letter reveal starts masked")
Runner.assertEq(fill(1), "DRAGON", "Letter reveal finishes with full name")

-- PullUpAnimMath tests
local PullUpAnimMath = customRequire(sharedFolder.PullUpAnimMath)
Runner.assertNear(PullUpAnimMath.ComputeSpeed(0.5, 1), PullUpAnimMath.PULL_UP_LENGTH / 0.5, 1e-4, "PullUp speed matches length/repInterval")
local ltStart = PullUpAnimMath.SampleBonePosition("LowerTorso", 0)
local ltPeak = PullUpAnimMath.SampleBonePosition("LowerTorso", 0.3333333433)
local ltEnd = PullUpAnimMath.SampleBonePosition("LowerTorso", PullUpAnimMath.PULL_UP_LENGTH)
Runner.assertNear(ltStart.Y, 0.55000973, 1e-4, "PullUp LowerTorso starts at hang Y")
Runner.assertNear(ltPeak.Y, 1.6250596, 1e-4, "PullUp LowerTorso peaks at top of pull-up")
Runner.assertNear(ltEnd.Y, 0.55000973, 1e-4, "PullUp LowerTorso returns to hang Y")

local lockOff = PullUpAnimMath.ComputeHandLockOffset(Vector3.new(62, 1460.5, -42), Vector3.new(61, 1459.5, -42), Vector3.new(63, 1459.5, -42))
Runner.assertNear(lockOff.X, 0, 1e-4, "Hand lock X offset centered")
Runner.assertNear(lockOff.Y, 1.0, 1e-4, "Hand lock Y offset brings hands onto bar")

local trainCam, trainFocus = PullUpAnimMath.ComputeTrainingCamera(Vector3.new(62, 1460.5, -42))
Runner.assertNear(trainFocus.Y, 1458.3, 1e-4, "Training camera focus is 2.2 below bar")
Runner.assertNear(trainCam.Z, -42 + 9.969386, 1e-4, "Training camera Z offset matches reference")

local p1 = PullUpAnimMath.StepPhase(0, 0.25, 0.5, 1)
Runner.assertNear(p1, PullUpAnimMath.PULL_UP_LENGTH * 0.5, 1e-4, "StepPhase advances half clip in 0.25s at 1x")
local p2 = PullUpAnimMath.StepPhase(p1, 0.125, 0.5, 2)
Runner.assertNear(p2, 0, 1e-4, "StepPhase at 2x speed finishes second half in 0.125s cleanly")

-- ThrowAnimMath tests
local ThrowAnimMath = customRequire(sharedFolder.ThrowAnimMath)
Runner.assertNear(ThrowAnimMath.THROW_LENGTH, 1.23333335, 1e-4, "Throw animation length matches reference")
Runner.assertNear(ThrowAnimMath.THROW_RELEASE_TIME, 0.98333335, 1e-4, "Throw release marker time matches reference")
Runner.assertEq(#ThrowAnimMath.SMASH_TIMES, 2, "Throw animation has 2 Smash markers")
local tPos0 = ThrowAnimMath.SampleBonePosition("Torso", 0)
local tPosRel = ThrowAnimMath.SampleBonePosition("Torso", ThrowAnimMath.THROW_RELEASE_TIME)
local tPosEnd = ThrowAnimMath.SampleBonePosition("Torso", ThrowAnimMath.THROW_LENGTH)
Runner.assertTrue(tPosRel.Z ~= tPos0.Z, "Throw Torso position animates from start to release")
Runner.assertNear(tPosEnd.Y, -1.17, 0.02, "Throw Torso ends in follow-through")
local r6Torso0 = ThrowAnimMath.SampleR6BoneCFrame("Torso", 0)
local r6TorsoEnd = ThrowAnimMath.SampleR6BoneCFrame("Torso", ThrowAnimMath.THROW_LENGTH + 1)
Runner.assertNear(r6Torso0.Position.X, -0.21, 0.02, "SampleR6BoneCFrame start X")
Runner.assertNear(r6TorsoEnd.Position.Y, -1.17, 0.02, "SampleR6BoneCFrame clamps to end keyframe")

-- PetRoll oneIn field on every roll
local oneInSample = PetRoll.RollForDistance(AreasConfig.StartGap, 1, Random.new(17))
Runner.assertTrue(typeof(oneInSample.oneIn) == "number" and oneInSample.oneIn >= 1, "RollForDistance always returns oneIn >= 1")

-- Boosts timed multipliers (backward-compatible with 1-arg calls)
local fakePlr = {
	GetAttribute = function(_, k: string)
		if k == "GamepassXpMult" then return 2 end
		if k == "GamepassCashMult" then return 2 end
		if k == "GamepassLuckMult" then return 2 end
		return nil
	end,
}
local boostData = {
	EquippedAura = "StarterAura",
	EquippedTrail = "",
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
Boosts.ApplyTimedBoost(boostProfile, { Kind = "Luck", Mult = 2, DurationSeconds = 100 }, 1060)
Runner.assertEq(boostProfile.ActiveBoosts.LuckMult, 5, "Lower-tier boost should preserve stronger multiplier")
Runner.assertEq(boostProfile.ActiveBoosts.LuckExpiresAt, 1150, "Lower-tier boost should extend expiry proportionally")

-- RollFXMath tests (Strike Bowl presentation)
local RollFXMath = customRequire(sharedFolder.RollFXMath)
Runner.assertTrue(math.abs(RollFXMath.HookShape(0)) < 1e-9, "Hook starts at zero offset")
Runner.assertTrue(math.abs(RollFXMath.HookShape(1)) < 1e-9, "Hook returns to zero at the server end point")
Runner.assertTrue(math.abs(RollFXMath.HookOffset(1, 5, 1)) < 1e-9, "Hook offset is zero at alpha=1 so the final landing is unchanged")
local hookPeak = 0
local hookPeakAt = 0
for i = 0, 100 do
	local h = RollFXMath.HookShape(i / 100)
	if h > hookPeak then
		hookPeak = h
		hookPeakAt = i / 100
	end
end
Runner.assertTrue(math.abs(hookPeak - 1) < 0.02, "Hook shape is normalised to peak 1")
Runner.assertTrue(hookPeakAt > 0.5 and hookPeakAt < 0.7, "Hook peaks late in the lane like a bowling hook")
Runner.assertEq(RollFXMath.HookOffset(0.6, 4, -1) < 0, true, "Negative sign hooks left")
Runner.assertTrue(RollFXMath.HookAmplitude(10) >= 2 and RollFXMath.HookAmplitude(100000) <= 6, "Hook amplitude is clamped")
Runner.assertTrue(RollFXMath.HookSlope(0.3, 4, 1) > 0 and RollFXMath.HookSlope(0.9, 4, 1) < 0, "Hook slope turns back toward the lane")

local cs = RollFXMath.NewContactState()
Runner.assertEq(RollFXMath.StepContact(cs, 0.1), nil, "No impact when never airborne")
Runner.assertEq(RollFXMath.StepContact(cs, 3.0), nil, "Airborne reports nothing")
Runner.assertEq(RollFXMath.StepContact(cs, 6.0), nil, "Rising reports nothing")
local landing = RollFXMath.StepContact(cs, 0.0)
Runner.assertTrue(landing ~= nil and (landing :: number) > 0.9, "Landing from the apex gives strong impact")
Runner.assertEq(RollFXMath.StepContact(cs, 0.0), nil, "Still grounded -> no repeat impact")
RollFXMath.StepContact(cs, 0.6)
Runner.assertEq(RollFXMath.StepContact(cs, 0.0), nil, "Tiny hop below MIN_AIR_FOR_CONTACT is ignored")
RollFXMath.StepContact(cs, 2.0)
local softLanding = RollFXMath.StepContact(cs, 0.0)
Runner.assertTrue(softLanding ~= nil and (softLanding :: number) >= 0.2 and (softLanding :: number) < 0.5, "Small hop gives soft impact")

Runner.assertTrue(RollFXMath.SquashScale(0, 1) < 0.9, "Squash compresses on impact")
Runner.assertEq(RollFXMath.SquashScale(1, 1), 1, "Squash settles back to 1")
Runner.assertEq(RollFXMath.SquashScale(-0.1, 1), 1, "No squash before contact")
Runner.assertEq(RollFXMath.SpeedFactor(0), 0, "Speed factor floor")
Runner.assertEq(RollFXMath.SpeedFactor(1000), 1, "Speed factor ceiling")
Runner.assertTrue(math.abs(RollFXMath.AngleDelta(0.1, 2 * math.pi - 0.1) + 0.2) < 1e-6, "AngleDelta takes the short way round")

local standP = Vector3.new(0, 100, 0)
local cp0, look0, fov0 = RollFXMath.WindupCamera(standP, 0, 70)
Runner.assertTrue(math.abs(cp0.X - 1.8) < 1e-6 and math.abs(cp0.Z - 8.2) < 1e-6, "Wind-up starts exactly at the aim camera")
Runner.assertEq(fov0, 70, "Wind-up starts at the base FOV")
local _, _, fov1 = RollFXMath.WindupCamera(standP, 1, 70)
Runner.assertTrue(fov1 < 60, "Wind-up tightens FOV for tension")
local tp0 = RollFXMath.ThrowOrbitCamera(standP, 0, 70)
local tp1, _, tfov1 = RollFXMath.ThrowOrbitCamera(standP, 1, 70)
local wp1 = RollFXMath.WindupCamera(standP, 1, 70)
Runner.assertTrue(math.abs(tp0.X - wp1.X) < 1e-6 and math.abs(tp0.Z - wp1.Z) < 1e-6, "Throw orbit starts where the wind-up ended (no camera pop)")
Runner.assertTrue(math.abs(tp1.X - 1.8) < 1e-6 and math.abs(tp1.Z - 8.2) < 1e-6, "Throw orbit ends at the aim camera so the chase cam can take over")
Runner.assertEq(tfov1, 70, "Throw orbit ends at the base FOV")
Runner.assertEq(RollFXMath.PopTier(1, false), 1, "Common is tier 1")
Runner.assertEq(RollFXMath.PopTier(3, false), 2, "Rare is tier 2")
Runner.assertEq(RollFXMath.PopTier(4, false), 3, "Epic is tier 3")
Runner.assertEq(RollFXMath.PopTier(5, false), 4, "Legendary is tier 4")
Runner.assertEq(RollFXMath.PopTier(2, true), 3, "Lucky catches are at least tier 3")

-- Size-ladder & odds escalation tests
Runner.assertEq(RollFXMath.FormatComma(6), "6", "FormatComma single digit")
Runner.assertEq(RollFXMath.FormatComma(170), "170", "FormatComma 3 digits")
Runner.assertEq(RollFXMath.FormatComma(1250), "1,250", "FormatComma thousands")
Runner.assertEq(RollFXMath.FormatComma(2400000), "2.4M", "FormatComma millions")
Runner.assertEq(RollFXMath.OddsText(170), "[1 in 170]", "OddsText formatting")
local cBase = RollFXMath.OddsColor(2)
Runner.assertTrue(cBase.R == 1 and cBase.G == 1 and cBase.B == 1, "Base odds are white")
local cRare = RollFXMath.OddsColor(200)
Runner.assertTrue(cRare.R < 1 or cRare.G < 1 or cRare.B < 1, "Rare+ odds get colored")
Runner.assertTrue(RollFXMath.EggScaleForStep(0) == 1, "Base egg scale is 1")
Runner.assertTrue(RollFXMath.EggScaleForStep(2) > RollFXMath.EggScaleForStep(1), "Egg scale increases with each size step")

local sched0 = RollFXMath.BuildSizeSchedule(0)
Runner.assertEq(#sched0, 1, "Normal size has 1 initial step")
Runner.assertEq(sched0[1].calloutCount, 0, "Normal size has no disappearing callout")

local sched2 = RollFXMath.BuildSizeSchedule(2)
Runner.assertEq(#sched2, 3, "LARGE (2 steps) has 3 beats: base, BIG, LARGE")
Runner.assertEq(sched2[2].step, 1, "Second beat is BIG (step 1)")
Runner.assertEq(sched2[2].calloutCount, 1, "BIG pops 1 disappearing callout")
Runner.assertEq(sched2[3].step, 2, "Third beat is LARGE (step 2)")
Runner.assertEq(sched2[3].calloutCount, 2, "LARGE pops 2 disappearing callouts")

local prevOdds = 0
for s = 0, 5 do
	local odd = PetRoll.ComputeOneIn("None", s)
	Runner.assertTrue(odd > prevOdds, "ComputeOneIn strictly grows per step")
	prevOdds = odd
end
local rolledSample = PetRoll.RollForDistance(100, 1, Random.new(42))
Runner.assertEq(
	PetRoll.ComputeOneIn(rolledSample.mutation, rolledSample.sizeSteps),
	rolledSample.oneIn,
	"ComputeOneIn at final step matches pet.oneIn"
)

print("ALL SHARED TESTS PASSED")
