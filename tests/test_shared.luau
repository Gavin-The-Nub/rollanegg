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
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "TrailsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig"
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"SlopeMath", "RollMeterMath", "PetRoll", "Boosts", "NumberFormat", "EggHatchMath", "PullUpAnimMath", "ThrowAnimMath"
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
Runner.assertEq(zLast.Key, "EclipseKingdom", "TotalDistance is EclipseKingdom")
local zBeyond = SlopeMath.GetZoneAtDistance(AreasConfig.TotalDistance + 5000)
Runner.assertEq(zBeyond.Key, "EclipseKingdom", "Beyond TotalDistance maps to EclipseKingdom")

local distMin = SlopeMath.ComputeTargetDistance(1, 0, -1)
Runner.assertNear(distMin, AreasConfig.StartGap, 1e-4, "ComputeTargetDistance clamps to StartGap")
local distMax = SlopeMath.ComputeTargetDistance(1e9, 1, 1)
Runner.assertNear(distMax, AreasConfig.TotalDistance, 1e-4, "ComputeTargetDistance clamps to TotalDistance")
local distExact = SlopeMath.ComputeTargetDistance(100, 1, 0)
Runner.assertNear(distExact, 100 + GameConfig.Throw.MeterBonusStuds, 1e-4, "ComputeTargetDistance uses PushPower + BonusStuds")
Runner.assertNear(SlopeMath.ComputeRollDuration(55), 1.6, 1e-4, "RollDuration at FirstThrowDistance is 1.6s")
Runner.assertNear(SlopeMath.ComputeRollDuration(1e6), 6.0, 1e-4, "RollDuration caps at 6.0s")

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

-- Boosts tests (Trail + future Gamepass hooks)
local Boosts = customRequire(sharedFolder.Boosts)
Runner.assertNear(Boosts.GetTrailMultiplier("StarterTrail"), 1.0, 1e-4, "StarterTrail 1x")
Runner.assertNear(Boosts.GetTrailMultiplier("ForestTrail"), 1.25, 1e-4, "ForestTrail 1.25x")
local mockPlr = {
	GetAttribute = function(_, attr: string)
		if attr == "GamepassXpMult" then return 2 end
		if attr == "GamepassCashMult" then return 3 end
		if attr == "GamepassLuckRolls" then return 2 end
		return nil
	end,
}
Runner.assertNear(Boosts.GetPlayerXpMultiplier(mockPlr, { EquippedTrail = "DesertTrail" }), 4.0, 1e-4, "DesertTrail 2x * GamepassXpMult 2x = 4x")
Runner.assertNear(Boosts.GetGamepassCashMultiplier(mockPlr), 3.0, 1e-4, "GamepassCashMult 3x")
Runner.assertEq(Boosts.GetLuckRolls(mockPlr), 3, "LuckRolls = 1 + 2")

-- PetRoll tests (SubArea ceilings, Gaussian weights, anti-repeat, luck rolls)
local rng = Random.new(42)
local rolled = PetRoll.RollForDistance(AreasConfig.TotalDistance, 1, rng)
Runner.assertEq(rolled.area, "EclipseKingdom", "Rolled in EclipseKingdom")
Runner.assertEq(rolled.areaName, "Eclipse Kingdom", "Rolled areaName matches")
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
Runner.assertEq(NumberFormat.Format(1e40), "10000000Dc", "Format very large float without %d overflow")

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

print("ALL SHARED TESTS PASSED")
