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
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig"
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"SlopeMath", "RollMeterMath", "PetRoll", "NumberFormat"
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

local distMin = SlopeMath.ComputeTargetDistance(1, 0, 0, -1)
Runner.assertNear(distMin, AreasConfig.StartGap, 1e-4, "ComputeTargetDistance clamps to StartGap")
local distMax = SlopeMath.ComputeTargetDistance(1e9, 10, 1, 1)
Runner.assertNear(distMax, AreasConfig.TotalDistance, 1e-4, "ComputeTargetDistance clamps to TotalDistance")
local distExact = SlopeMath.ComputeTargetDistance(100, 2, 1, 0)
Runner.assertNear(distExact, 100 * 2 * 1.25, 1e-4, "ComputeTargetDistance matches formula")

local traj = SlopeMath.SampleTrajectory(500, 20, 0)
Runner.assertEq(#traj, 21, "Trajectory has numSteps + 1 points")
Runner.assertTrue(traj[1].pos.Y > traj[#traj].pos.Y, "Trajectory descends")
Runner.assertTrue(traj[#traj].rotX > traj[1].rotX, "Spin increases along trajectory")
local trajDefault = SlopeMath.SampleTrajectory(500)
Runner.assertEq(#trajDefault, 61, "Default SampleTrajectory has 61 points")
local trajZero = SlopeMath.SampleTrajectory(500, 0)
Runner.assertEq(#trajZero, 2, "SampleTrajectory(500, 0) clamps steps to 1 (2 points)")
for idx, pt in ipairs(trajZero) do
	Runner.assertTrue(pt.pos.X == pt.pos.X and pt.pos.Y == pt.pos.Y and pt.pos.Z == pt.pos.Z, "Trajectory point " .. idx .. " pos has no NaN")
	Runner.assertTrue(pt.rotX == pt.rotX, "Trajectory point " .. idx .. " rotX has no NaN")
end

-- RollMeterMath tests
Runner.assertNear(RollMeterMath.EvaluateMultiplier(0), 0.65, 1e-4, "0 meter -> 0.65")
Runner.assertNear(RollMeterMath.EvaluateMultiplier(0.5), 0.95, 1e-4, "0.5 meter -> 0.95")
Runner.assertNear(RollMeterMath.EvaluateMultiplier(1), 1.25, 1e-4, "1 meter -> 1.25")
Runner.assertNear(RollMeterMath.EvaluateMultiplier(-2), 0.65, 1e-4, "clamps < 0")
Runner.assertNear(RollMeterMath.EvaluateMultiplier(5), 1.25, 1e-4, "clamps > 1")

-- PetRoll tests
local rng = Random.new(42)
local rolled = PetRoll.RollForDistance(AreasConfig.TotalDistance, 1.25, rng)
Runner.assertEq(rolled.area, "EclipseKingdom", "Rolled in EclipseKingdom")
Runner.assertEq(rolled.areaName, "Eclipse Kingdom", "Rolled areaName matches")
Runner.assertTrue(typeof(rolled.petId) == "string" and #rolled.petId > 0, "petId present")
Runner.assertTrue(typeof(rolled.modelName) == "string" and #rolled.modelName > 0, "modelName present")
Runner.assertTrue(typeof(rolled.name) == "string" and #rolled.name > 0, "name present")
Runner.assertTrue(typeof(rolled.rarity) == "string" and #rolled.rarity > 0, "rarity present")
Runner.assertTrue(typeof(rolled.mutation) == "string" and #rolled.mutation > 0, "mutation present")
Runner.assertTrue(rolled.multiplier >= 1.0, "multiplier >= 1.0")
Runner.assertTrue(rolled.finalIncome >= rolled.baseIncome, "Final income >= base income")

local rolledForest = PetRoll.RollForDistance(AreasConfig.StartGap, 0, Random.new(7))
Runner.assertEq(rolledForest.area, "Forest", "Rolled in Forest")
Runner.assertTrue(rolledForest.finalIncome >= 1, "Forest finalIncome >= 1")

-- Determinism with same seed
local r1 = PetRoll.RollForDistance(500, 0.5, Random.new(123))
local r2 = PetRoll.RollForDistance(500, 0.5, Random.new(123))
Runner.assertEq(r1.petId, r2.petId, "Deterministic petId for same seed")
Runner.assertEq(r1.mutation, r2.mutation, "Deterministic mutation for same seed")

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

print("ALL SHARED TESTS PASSED")
