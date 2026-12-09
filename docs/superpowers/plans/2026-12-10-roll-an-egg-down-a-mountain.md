# Roll An Egg Down a Mountain Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a complete, playable standalone Roblox place (`RollAnEggDownAMountain.rbxlx`) where players train Push Power, buy eggs, and roll them from a Summit Plaza straight down a 19-zone glowing mountain slope to hatch rarer pets and earn passive income on summit plots.

**Architecture:** Modular Luau source files under `src/` (`ReplicatedStorage/Config`, `ReplicatedStorage/Shared`, `ServerScriptService`, `StarterPlayer/StarterPlayerScripts/Client`) verified natively via Lune unit tests, plus a deterministic Python builder (`build_place.py`) that generates the 3D mountain world, summit plaza, 19 glowing slope zones, remotes, and embeds all `.luau` scripts into `RollAnEggDownAMountain.rbxlx`.

**Tech Stack:** Roblox Luau, Lune (`0.11.1` via Rokit) for headless Luau unit tests, Python 3 (`xml.etree.ElementTree`) for `.rbxlx` generation and structural verification, Roblox Studio MCP for live Play-mode testing.

## Global Constraints
- Project root: `/Users/macbookairm2/.gemini/antigravity/scratch/roll-an-egg-down-a-mountain`
- Build output: `/Users/macbookairm2/.gemini/antigravity/scratch/roll-an-egg-down-a-mountain/RollAnEggDownAMountain.rbxlx`
- Summit Plaza elevation: `Y = 1450`, facing `-Z` drop-off; 5 Player Plots, Shop, Training Stations, and Launch Ramp all sit at the summit overlooking `-Z` with no view-blocking walls along the front rim.
- All 19 zones from `AreasConfig` (`Forest` through `EclipseKingdom`) run down `-Z` (`VisualStartZ = -75` down to `VisualEndZ = -3200`, `VisualStartY = 1448` down to `VisualEndY = 50`).
- `Workspace.StreamingEnabled = false`, `Lighting.FogEnd = 100000`, `Atmosphere.Density <= 0.12` so glowing Mythic/Divine+ beacons are clearly visible from the summit.
- Zero external/private `rbxassetid://` dependencies—all geometry, eggs, pets, and UI use native Roblox parts, colors, neon materials, billboards, and programmatic `ScreenGui` elements.
- Every `RemoteFunction` validates argument types, rejects `NaN`/infinite/negative numbers, enforces per-player debounce cooldowns, and deducts currency/items atomically.

---

### Task 1: Project Scaffolding & Lune Luau Test Harness

**Files:**
- Create: `rokit.toml`
- Create: `tests/luau_test_runner.luau`

**Interfaces:**
- Produces: `tests/luau_test_runner.luau` providing global Roblox-compatible shims (`Vector3`, `Color3`, `ColorSequence`, `ColorSequenceKeypoint`, `CFrame`, `NumberRange`, `requireModule(path)`) and `assertEq`, `assertTrue`, `assertNear` helpers for Lune tests.

- [ ] **Step 1: Initialize git repo and create `rokit.toml`**

```toml
[tools]
lune = "lune-org/lune@0.11.1"
```

Run in `/Users/macbookairm2/.gemini/antigravity/scratch/roll-an-egg-down-a-mountain`:
`git init && ~/.rokit/tool-storage/lune-org/lune/0.11.1/lune --version`
Expected: `lune 0.11.1` (or similar version output).

- [ ] **Step 2: Write `tests/luau_test_runner.luau` (the test harness with failing smoke test)**

```luau
--!strict
local fs = require("@lune/fs")

local TestRunner = {}
local cachedModules: { [string]: any } = {}

-- Minimal Roblox data type shims for headless Lune testing
local Vector3Shim = {}
Vector3Shim.__index = Vector3Shim
function Vector3Shim.new(x: number?, y: number?, z: number?)
	local self = setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3Shim)
	return self
end
Vector3Shim.zero = Vector3Shim.new(0, 0, 0)
function Vector3Shim:__add(other)
	return Vector3Shim.new(self.X + other.X, self.Y + other.Y, self.Z + other.Z)
end
function Vector3Shim:__sub(other)
	return Vector3Shim.new(self.X - other.X, self.Y - other.Y, self.Z - other.Z)
end
function Vector3Shim:__mul(scale: number)
	return Vector3Shim.new(self.X * scale, self.Y * scale, self.Z * scale)
end
function Vector3Shim:Lerp(goal, alpha: number)
	return Vector3Shim.new(
		self.X + (goal.X - self.X) * alpha,
		self.Y + (goal.Y - self.Y) * alpha,
		self.Z + (goal.Z - self.Z) * alpha
	)
end
function Vector3Shim:Magnitude()
	return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
end

local Color3Shim = {}
function Color3Shim.fromRGB(r: number, g: number, b: number)
	return { R = r / 255, G = g / 255, B = b / 255, _r = r, _g = g, _b = b }
end
function Color3Shim.new(r: number, g: number, b: number)
	return { R = r, G = g, B = b }
end

local ColorSequenceKeypointShim = {}
function ColorSequenceKeypointShim.new(t: number, color: any)
	return { Time = t, Value = color }
end

local ColorSequenceShim = {}
function ColorSequenceShim.new(a: any, b: any?)
	if typeof(a) == "table" and a[1] ~= nil then
		return { Keypoints = a }
	end
	return { Keypoints = { ColorSequenceKeypointShim.new(0, a), ColorSequenceKeypointShim.new(1, b or a) } }
end

local CFrameShim = {}
CFrameShim.__index = CFrameShim
function CFrameShim.new(x: number?, y: number?, z: number?)
	return setmetatable({ Position = Vector3Shim.new(x or 0, y or 0, z or 0) }, CFrameShim)
end
function CFrameShim.lookAt(pos: any, target: any)
	return setmetatable({ Position = pos, Target = target }, CFrameShim)
end

function TestRunner.installShims()
	local g = _G :: any
	g.Vector3 = Vector3Shim
	g.Color3 = Color3Shim
	g.ColorSequence = ColorSequenceShim
	g.ColorSequenceKeypoint = ColorSequenceKeypointShim
	g.CFrame = CFrameShim
	g.tick = os.clock
	g.task = require("@lune/task")
end

function TestRunner.loadLuau(path: string, envOverrides: { [string]: any }?): any
	if not envOverrides and cachedModules[path] ~= nil then
		return cachedModules[path]
	end
	local src = fs.readFile(path)
	local fn, err = loadstring(src, "@" .. path)
	if not fn then
		error(("Failed to compile %s: %s"):format(path, tostring(err)))
	end
	local env = setmetatable({
		Vector3 = Vector3Shim,
		Color3 = Color3Shim,
		ColorSequence = ColorSequenceShim,
		ColorSequenceKeypoint = ColorSequenceKeypointShim,
		CFrame = CFrameShim,
		tick = os.clock,
		task = require("@lune/task"),
	}, { __index = _G })
	if envOverrides then
		for k, v in pairs(envOverrides) do
			(env :: any)[k] = v
		end
	end
	setfenv(fn :: any, env)
	local result = (fn :: any)()
	if not envOverrides then
		cachedModules[path] = result
	end
	return result
end

function TestRunner.assertTrue(cond: boolean, msg: string?)
	if not cond then
		error(msg or "Assertion failed: expected true", 2)
	end
end

function TestRunner.assertEq(actual: any, expected: any, msg: string?)
	if actual ~= expected then
		error(("%s (expected %s, got %s)"):format(msg or "Equality failed", tostring(expected), tostring(actual)), 2)
	end
end

function TestRunner.assertNear(actual: number, expected: number, eps: number?, msg: string?)
	local tol = eps or 1e-4
	if math.abs(actual - expected) > tol then
		error(("%s (expected ~%s, got %s)"):format(msg or "Near check failed", tostring(expected), tostring(actual)), 2)
	end
end

return TestRunner
```

- [ ] **Step 3: Verify harness compiles & commit**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/luau_test_runner.luau`
Expected: Exits with code 0.

```bash
git add rokit.toml tests/luau_test_runner.luau
git commit -m "chore: scaffold project and Lune Luau test runner"
```

---

### Task 2: `ReplicatedStorage/Config` Modules

**Files:**
- Create: `src/ReplicatedStorage/Config/GameConfig.luau`
- Create: `src/ReplicatedStorage/Config/RarityConfig.luau`
- Create: `src/ReplicatedStorage/Config/AreasConfig.luau`
- Create: `src/ReplicatedStorage/Config/EggsConfig.luau`
- Create: `src/ReplicatedStorage/Config/PetsConfig.luau`
- Create: `src/ReplicatedStorage/Config/MutationsConfig.luau`
- Create: `src/ReplicatedStorage/Config/LevelConfig.luau`
- Create: `src/ReplicatedStorage/Config/StandsConfig.luau`
- Create: `src/ReplicatedStorage/Config/FenceConfig.luau`
- Test: `tests/test_configs.luau`

**Interfaces:**
- Consumes: `tests/luau_test_runner.luau` (in test only). Each Config module is standalone or requires only sibling Config modules via a Roblox-compatible `require(script.Parent.X)` shim in Lune or `require(script.Parent:WaitForChild(...))` in Roblox.
- Produces:
  - `GameConfig`: `{ MaxPlayers, PlotCount, AutoSaveInterval, StartingMoney, StartingEggs, WalkSpeed, BasePetSlots, SummitY, LaunchZ, SlopeEndZ, SlopeEndY, TrackHalfWidth }`
  - `RarityConfig`: `List`, `ByName`, `Get(name)`, `IndexOf(name)`
  - `AreasConfig`: `SegmentLength`, `StartGap`, `List` (19 areas with `Key`, `Name`, `Emoji`, `Segments`, `Length`, `StartDistance`, `Color`, `RarityPattern`, `VisualStartZ`, `VisualEndZ`, `VisualStartY`, `VisualEndY`, `BeaconHeight`), `TotalDistance`, `ByKey`, `IndexByKey`, `ProgressForDistance(d)`, `Get(idx)`, `Count()`
  - `EggsConfig`: `List`, `ById`, `Get(eggId)`
  - `PetsConfig`: `List`, `ByArea`, `Get(petId)`, `GetForZoneAndRarity(areaKey, rarity)`
  - `MutationsConfig`: `List`, `ByName`, `Get(name)`
  - `LevelConfig`: `PowerPerLevel`, `BaseThrowPower`, `ThrowPowerForLevel(level)`, `LevelForDistance(dist)`, `XpForLevel(level)`, `MaxLevel`
  - `StandsConfig`: `List`, `Get(index)`, `Count()`
  - `FenceConfig`: `BaseSlots`, `Upgrades`, `Get(level)`, `MaxLevel()`, `SlotsFor(level)`

- [ ] **Step 1: Write the failing test `tests/test_configs.luau`**

```luau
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
		"PetsConfig",
		"MutationsConfig",
		"LevelConfig",
		"StandsConfig",
		"FenceConfig",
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

-- 1. AreasConfig has all 19 areas with continuous distances & visual slope
Runner.assertEq(cfg.AreasConfig.Count(), 19, "Expected 19 zones")
local prevDist = cfg.AreasConfig.StartGap
local prevZ = cfg.AreasConfig.List[1].VisualStartZ
local prevY = cfg.AreasConfig.List[1].VisualStartY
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

	-- Every rarity in RarityPattern must have at least one pet in PetsConfig for this area
	for _, rar in ipairs(area.RarityPattern) do
		local matches = cfg.PetsConfig.GetForZoneAndRarity(area.Key, rar)
		Runner.assertTrue(#matches >= 1, ("Missing pet for %s/%s"):format(area.Key, rar))
	end
end

-- 2. LevelConfig monotonically increases throw power and XP
Runner.assertTrue(cfg.LevelConfig.ThrowPowerForLevel(10) > cfg.LevelConfig.ThrowPowerForLevel(1), "Power increases")
Runner.assertTrue(cfg.LevelConfig.XpForLevel(10) > cfg.LevelConfig.XpForLevel(1), "XP increases")
Runner.assertTrue(cfg.LevelConfig.MaxLevel > 100, "MaxLevel covers full mountain")

-- 3. Eggs, Stands, Fence configs valid
Runner.assertTrue(#cfg.EggsConfig.List >= 6, "At least 6 eggs")
Runner.assertTrue(cfg.StandsConfig.Count() >= 10, "At least 10 stands")
Runner.assertEq(cfg.FenceConfig.SlotsFor(0), cfg.GameConfig.BasePetSlots, "Base slots match GameConfig")
Runner.assertTrue(cfg.FenceConfig.SlotsFor(1) > cfg.GameConfig.BasePetSlots, "Upgrade 1 increases slots")

print("ALL CONFIG TESTS PASSED")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_configs.luau`
Expected: FAIL because `src/ReplicatedStorage/Config/GameConfig.luau` does not exist yet.

- [ ] **Step 3: Implement `GameConfig.luau`, `RarityConfig.luau`, `AreasConfig.luau`, `EggsConfig.luau`, `MutationsConfig.luau`, `LevelConfig.luau`, `StandsConfig.luau`, `FenceConfig.luau`, and `PetsConfig.luau`**

Create `src/ReplicatedStorage/Config/GameConfig.luau`:
```luau
--!strict
return {
	MaxPlayers = 5,
	PlotCount = 5,
	DataStoreName = "RollAnEgg_v1",
	AutoSaveInterval = 60,
	StartingMoney = 100,
	StartingEggs = {
		BasicEgg = 1,
	},
	WalkSpeed = 24,
	BasePetSlots = 8,
	SummitY = 1450,
	LaunchZ = -65,
	SlopeStartZ = -75,
	SlopeStartY = 1448,
	SlopeEndZ = -3200,
	SlopeEndY = 50,
	TrackHalfWidth = 95,
	TrainCooldown = 0.45,
	PlotTickInterval = 1.0,
}
```

Create `src/ReplicatedStorage/Config/RarityConfig.luau`:
```luau
--!strict
local RarityConfig = {}

local function seq(a: Color3, b: Color3, c: Color3?): ColorSequence
	if c then
		return ColorSequence.new({
			ColorSequenceKeypoint.new(0, a),
			ColorSequenceKeypoint.new(0.5, b),
			ColorSequenceKeypoint.new(1, c),
		})
	end
	return ColorSequence.new(a, b)
end

RarityConfig.List = {
	{ Name = "Common", Color = Color3.fromRGB(190, 190, 200), Gradient = seq(Color3.fromRGB(215, 215, 222), Color3.fromRGB(150, 150, 160)), Glow = false },
	{ Name = "Uncommon", Color = Color3.fromRGB(110, 230, 90), Gradient = seq(Color3.fromRGB(150, 255, 120), Color3.fromRGB(50, 180, 50)), Glow = false },
	{ Name = "Rare", Color = Color3.fromRGB(80, 160, 255), Gradient = seq(Color3.fromRGB(120, 190, 255), Color3.fromRGB(30, 90, 230)), Glow = false },
	{ Name = "Epic", Color = Color3.fromRGB(190, 90, 255), Gradient = seq(Color3.fromRGB(215, 130, 255), Color3.fromRGB(120, 40, 220)), Glow = false },
	{ Name = "Legendary", Color = Color3.fromRGB(255, 170, 40), Gradient = seq(Color3.fromRGB(255, 210, 90), Color3.fromRGB(255, 120, 0)), Glow = true },
	{ Name = "Mythic", Color = Color3.fromRGB(255, 70, 110), Gradient = seq(Color3.fromRGB(255, 110, 150), Color3.fromRGB(200, 0, 60)), Glow = true },
	{ Name = "Secret", Color = Color3.fromRGB(110, 110, 140), Gradient = seq(Color3.fromRGB(130, 130, 165), Color3.fromRGB(30, 30, 44)), Glow = true },
	{ Name = "Divine", Color = Color3.fromRGB(255, 235, 120), Gradient = seq(Color3.fromRGB(255, 250, 200), Color3.fromRGB(255, 215, 0)), Glow = true },
	{ Name = "Celestial", Color = Color3.fromRGB(140, 230, 255), Gradient = seq(Color3.fromRGB(120, 245, 255), Color3.fromRGB(190, 130, 255), Color3.fromRGB(255, 150, 220)), Glow = true },
	{ Name = "Eternal", Color = Color3.fromRGB(175, 80, 255), Gradient = seq(Color3.fromRGB(255, 235, 255), Color3.fromRGB(190, 70, 255), Color3.fromRGB(60, 0, 150)), Glow = true },
	{ Name = "Cosmic", Color = Color3.fromRGB(70, 110, 255), Gradient = seq(Color3.fromRGB(120, 255, 250), Color3.fromRGB(60, 90, 255), Color3.fromRGB(20, 0, 90)), Glow = true },
	{ Name = "Supreme", Color = Color3.fromRGB(120, 255, 50), Gradient = seq(Color3.fromRGB(235, 255, 130), Color3.fromRGB(90, 255, 40), Color3.fromRGB(14, 96, 0)), Glow = true },
	{ Name = "Sovereign", Color = Color3.fromRGB(246, 190, 58), Gradient = seq(Color3.fromRGB(255, 246, 200), Color3.fromRGB(242, 180, 40), Color3.fromRGB(52, 26, 128)), Glow = true },
}

RarityConfig.ByName = {}
for i, v in ipairs(RarityConfig.List) do
	v.Index = i
	RarityConfig.ByName[v.Name] = v
end

function RarityConfig.Get(name: string)
	return RarityConfig.ByName[name] or RarityConfig.List[1]
end

function RarityConfig.IndexOf(name: string): number
	local entry = RarityConfig.ByName[name]
	return if entry then entry.Index else 1
end

return RarityConfig
```

Create `src/ReplicatedStorage/Config/AreasConfig.luau`:
```luau
--!strict
local GameConfig = require(script.Parent.GameConfig)

local AreasConfig = {
	SegmentLength = 24,
	SubAreas = 3,
	StartGap = 5,
}

AreasConfig.List = {
	{ Key = "Forest", Name = "Forest", Emoji = "🌳", Segments = 7, Color = Color3.fromRGB(96, 200, 72), BeaconHeight = 0, RarityPattern = { "Common", "Common", "Common", "Uncommon", "Uncommon", "Uncommon", "Rare", "Epic" } },
	{ Key = "Savana", Name = "Savanna", Emoji = "☀️", Segments = 7, Color = Color3.fromRGB(230, 190, 80), BeaconHeight = 0, RarityPattern = { "Common", "Common", "Uncommon", "Uncommon", "Uncommon", "Rare", "Rare", "Epic" } },
	{ Key = "Desert", Name = "Desert", Emoji = "🌵", Segments = 7, Color = Color3.fromRGB(240, 170, 70), BeaconHeight = 0, RarityPattern = { "Common", "Uncommon", "Uncommon", "Uncommon", "Rare", "Rare", "Epic", "Epic" } },
	{ Key = "Jungle", Name = "Jungle", Emoji = "🌴", Segments = 7, Color = Color3.fromRGB(40, 160, 80), BeaconHeight = 40, RarityPattern = { "Uncommon", "Uncommon", "Uncommon", "Rare", "Rare", "Epic", "Epic", "Legendary" } },
	{ Key = "Ocean", Name = "Ocean", Emoji = "🌊", Segments = 7, Color = Color3.fromRGB(60, 170, 240), BeaconHeight = 60, RarityPattern = { "Uncommon", "Uncommon", "Rare", "Rare", "Epic", "Epic", "Legendary", "Legendary" } },
	{ Key = "Mountains", Name = "Mountains", Emoji = "🏔️", Segments = 8, Color = Color3.fromRGB(150, 150, 190), BeaconHeight = 140, RarityPattern = { "Uncommon", "Rare", "Rare", "Epic", "Epic", "Legendary", "Legendary", "Mythic" } },
	{ Key = "Taiga", Name = "Taiga", Emoji = "🌲", Segments = 9, Color = Color3.fromRGB(70, 150, 125), BeaconHeight = 160, RarityPattern = { "Rare", "Rare", "Epic", "Epic", "Legendary", "Legendary", "Mythic", "Mythic" } },
	{ Key = "Winter", Name = "Winter", Emoji = "❄️", Segments = 10, Color = Color3.fromRGB(190, 230, 255), BeaconHeight = 190, RarityPattern = { "Rare", "Epic", "Epic", "Legendary", "Legendary", "Mythic", "Mythic", "Secret" } },
	{ Key = "PrehistoricForest", Name = "Prehistoric Forest", Emoji = "🦖", Segments = 11, Color = Color3.fromRGB(150, 120, 70), BeaconHeight = 220, RarityPattern = { "Epic", "Epic", "Legendary", "Legendary", "Mythic", "Mythic", "Secret", "Secret" } },
	{ Key = "DeepWaters", Name = "Deep Waters", Emoji = "🐙", Segments = 12, Color = Color3.fromRGB(40, 95, 220), BeaconHeight = 280, RarityPattern = { "Epic", "Legendary", "Legendary", "Mythic", "Mythic", "Secret", "Secret", "Divine" } },
	{ Key = "Hell", Name = "Hell", Emoji = "🔥", Segments = 14, Color = Color3.fromRGB(240, 60, 45), BeaconHeight = 340, RarityPattern = { "Legendary", "Legendary", "Mythic", "Mythic", "Secret", "Secret", "Divine", "Divine" } },
	{ Key = "AncientRuins", Name = "Ancient Ruins", Emoji = "🏛️", Segments = 16, Color = Color3.fromRGB(240, 200, 110), BeaconHeight = 380, RarityPattern = { "Legendary", "Mythic", "Mythic", "Secret", "Secret", "Divine", "Divine", "Celestial" } },
	{ Key = "MythicalParadise", Name = "Mythical Paradise", Emoji = "🌈", Segments = 20, Color = Color3.fromRGB(255, 130, 255), BeaconHeight = 450, RarityPattern = { "Mythic", "Mythic", "Secret", "Secret", "Divine", "Divine", "Celestial", "Celestial" } },
	{ Key = "ShadowRealm", Name = "Shadow Realm", Emoji = "🌑", Segments = 35, Color = Color3.fromRGB(160, 100, 255), BeaconHeight = 500, RarityPattern = { "Mythic", "Secret", "Secret", "Divine", "Divine", "Celestial", "Celestial", "Eternal" } },
	{ Key = "HarvestFields", Name = "Harvest Fields", Emoji = "🌾", Segments = 45, Color = Color3.fromRGB(255, 165, 45), BeaconHeight = 540, RarityPattern = { "Secret", "Secret", "Divine", "Divine", "Celestial", "Celestial", "Eternal", "Eternal" } },
	{ Key = "PhantomHarbor", Name = "Phantom Harbor", Emoji = "⚓", Segments = 45, Color = Color3.fromRGB(80, 235, 220), BeaconHeight = 580, RarityPattern = { "Secret", "Divine", "Divine", "Celestial", "Celestial", "Eternal", "Eternal", "Cosmic" } },
	{ Key = "NuclearWasteland", Name = "Nuclear Wasteland", Emoji = "☢️", Segments = 72, Color = Color3.fromRGB(140, 255, 60), BeaconHeight = 640, RarityPattern = { "Divine", "Divine", "Celestial", "Celestial", "Celestial", "Eternal", "Eternal", "Eternal", "Cosmic", "Cosmic", "Supreme", "Supreme" } },
	{ Key = "CursedCarnival", Name = "Cursed Carnival", Emoji = "🎪", Segments = 72, Color = Color3.fromRGB(220, 60, 175), BeaconHeight = 700, RarityPattern = { "Celestial", "Celestial", "Eternal", "Eternal", "Eternal", "Eternal", "Cosmic", "Cosmic", "Supreme", "Supreme", "Supreme", "Supreme" } },
	{ Key = "EclipseKingdom", Name = "Eclipse Kingdom", Emoji = "👑", Segments = 72, Color = Color3.fromRGB(255, 215, 70), BeaconHeight = 780, RarityPattern = { "Eternal", "Eternal", "Cosmic", "Cosmic", "Cosmic", "Cosmic", "Supreme", "Supreme", "Supreme", "Supreme", "Sovereign", "Sovereign" } },
}

AreasConfig.ByKey = {}
AreasConfig.IndexByKey = {}

local startDist = AreasConfig.StartGap
for i, area in ipairs(AreasConfig.List) do
	area.Index = i
	area.Length = area.Segments * AreasConfig.SegmentLength
	area.StartDistance = startDist
	startDist += area.Length
	AreasConfig.ByKey[area.Key] = area
	AreasConfig.IndexByKey[area.Key] = i
end
AreasConfig.TotalDistance = startDist

-- Map each zone onto the visual mountain slope so early zones aren't cramped and deep zones stay visible from summit
local totalVisualZ = GameConfig.SlopeStartZ - GameConfig.SlopeEndZ -- positive magnitude
local totalVisualY = GameConfig.SlopeStartY - GameConfig.SlopeEndY -- positive drop

local weightSum = 0
local weights: { number } = {}
for i, area in ipairs(AreasConfig.List) do
	-- Smooth visual compression: early zones stay roomy, late 72-segment zones compress gracefully
	local w = math.sqrt(area.Segments) + 1.5
	weights[i] = w
	weightSum += w
end

local curZ = GameConfig.SlopeStartZ
local curY = GameConfig.SlopeStartY
for i, area in ipairs(AreasConfig.List) do
	local frac = weights[i] / weightSum
	area.VisualStartZ = curZ
	area.VisualStartY = curY
	curZ -= totalVisualZ * frac
	curY -= totalVisualY * frac
	area.VisualEndZ = curZ
	area.VisualEndY = curY
end

function AreasConfig.ProgressForDistance(distance: number): number
	local list = AreasConfig.List
	if distance <= list[1].StartDistance then
		return 0
	end
	for i = #list, 1, -1 do
		local area = list[i]
		if area.StartDistance <= distance then
			return (i - 1) + math.min((distance - area.StartDistance) / area.Length, 1)
		end
	end
	return 0
end

function AreasConfig.Get(index: number)
	return AreasConfig.List[index]
end

function AreasConfig.Count(): number
	return #AreasConfig.List
end

return AreasConfig
```

Create `src/ReplicatedStorage/Config/EggsConfig.luau`:
```luau
--!strict
local EggsConfig = {}

EggsConfig.List = {
	{
		Id = "BasicEgg",
		Name = "Basic Egg",
		Price = 25,
		PowerMultiplier = 1.0,
		LuckBonus = 0.0,
		Color = Color3.fromRGB(245, 240, 225),
		AccentColor = Color3.fromRGB(185, 175, 155),
		Description = "Classic mountain-rolling egg.",
	},
	{
		Id = "SpottedEgg",
		Name = "Spotted Egg",
		Price = 250,
		PowerMultiplier = 1.15,
		LuckBonus = 0.12,
		Color = Color3.fromRGB(180, 235, 165),
		AccentColor = Color3.fromRGB(60, 155, 70),
		Description = "Rolls 15% farther with +12% rarity luck.",
	},
	{
		Id = "GoldenEgg",
		Name = "Golden Egg",
		Price = 4000,
		PowerMultiplier = 1.35,
		LuckBonus = 0.28,
		Color = Color3.fromRGB(255, 215, 70),
		AccentColor = Color3.fromRGB(215, 140, 10),
		Description = "Heavy gilded shell built for deep slopes.",
	},
	{
		Id = "CrystalEgg",
		Name = "Crystal Egg",
		Price = 85000,
		PowerMultiplier = 1.6,
		LuckBonus = 0.5,
		Color = Color3.fromRGB(115, 220, 255),
		AccentColor = Color3.fromRGB(45, 120, 245),
		Description = "Aerodynamic prism shell with +50% luck.",
	},
	{
		Id = "ObsidianEgg",
		Name = "Obsidian Egg",
		Price = 2500000,
		PowerMultiplier = 1.9,
		LuckBonus = 0.8,
		Color = Color3.fromRGB(60, 40, 85),
		AccentColor = Color3.fromRGB(190, 75, 255),
		Description = "Volcanic core egg that tears into Mythic zones.",
	},
	{
		Id = "DivineEgg",
		Name = "Divine Egg",
		Price = 100000000,
		PowerMultiplier = 2.3,
		LuckBonus = 1.25,
		Color = Color3.fromRGB(255, 248, 190),
		AccentColor = Color3.fromRGB(255, 195, 35),
		Description = "Radiant celestial shell with +125% rarity luck.",
	},
}

EggsConfig.ById = {}
for i, egg in ipairs(EggsConfig.List) do
	egg.Order = i
	EggsConfig.ById[egg.Id] = egg
end

function EggsConfig.Get(eggId: string)
	return EggsConfig.ById[eggId]
end

return EggsConfig
```

Create `src/ReplicatedStorage/Config/MutationsConfig.luau`:
```luau
--!strict
local MutationsConfig = {}

MutationsConfig.List = {
	{ Name = "None", Chance = 0.802, Multiplier = 1.0, Color = Color3.fromRGB(255, 255, 255) },
	{ Name = "Gold", Chance = 0.13, Multiplier = 1.5, Color = Color3.fromRGB(255, 205, 40) },
	{ Name = "Diamond", Chance = 0.05, Multiplier = 2.5, Color = Color3.fromRGB(120, 230, 255) },
	{ Name = "Rainbow", Chance = 0.015, Multiplier = 5.0, Color = Color3.fromRGB(255, 110, 220) },
	{ Name = "Void", Chance = 0.003, Multiplier = 10.0, Color = Color3.fromRGB(150, 70, 255) },
}

MutationsConfig.ByName = {}
for _, mut in ipairs(MutationsConfig.List) do
	MutationsConfig.ByName[mut.Name] = mut
end

function MutationsConfig.Get(name: string)
	return MutationsConfig.ByName[name] or MutationsConfig.List[1]
end

return MutationsConfig
```

Create `src/ReplicatedStorage/Config/LevelConfig.luau`:
```luau
--!strict
local AreasConfig = require(script.Parent.AreasConfig)

local LevelConfig = {
	PowerPerLevel = 5,
	FirstThrowMeter = 15,
}

LevelConfig.BaseThrowPower = AreasConfig.List[1].StartDistance + AreasConfig.List[1].Length / AreasConfig.SubAreas / 2 - LevelConfig.FirstThrowMeter
LevelConfig.BaseXp = 32.5
LevelConfig.XpPerArea = 4
LevelConfig.PaceXp = { 0.15, 0.08, 0.3, 0.36, 0.42, 0.5, 0.62, 0.75, 0.9, 1, 1, 1, 1, 1, 1.6, 38.4, 54, 2000, 90000, 2700000 }

function LevelConfig.ThrowPowerForLevel(level: number): number
	return LevelConfig.BaseThrowPower + LevelConfig.PowerPerLevel * (math.max(1, level) - 1)
end

function LevelConfig.LevelForDistance(distance: number): number
	local lvl = math.ceil((distance - LevelConfig.BaseThrowPower) / LevelConfig.PowerPerLevel) + 1
	return math.max(1, lvl)
end

LevelConfig.MaxLevel = LevelConfig.LevelForDistance(AreasConfig.TotalDistance)
local baseProgress = AreasConfig.ProgressForDistance(LevelConfig.ThrowPowerForLevel(1))

function LevelConfig.PaceForProgress(progress: number): number
	local pace = LevelConfig.PaceXp
	local idx = math.clamp(math.floor(progress) + 1, 1, #pace - 1)
	local frac = math.clamp(progress - (idx - 1), 0, 1)
	local logVal = math.log(pace[idx]) * (1 - frac) + math.log(pace[idx + 1]) * frac
	return math.exp(logVal)
end

function LevelConfig.XpForLevel(level: number): number
	local progress = AreasConfig.ProgressForDistance(LevelConfig.ThrowPowerForLevel(level))
	local raw = LevelConfig.BaseXp * (LevelConfig.XpPerArea ^ (progress - baseProgress)) * LevelConfig.PaceForProgress(progress) + 0.5
	return math.max(1, math.floor(raw))
end

return LevelConfig
```

Create `src/ReplicatedStorage/Config/StandsConfig.luau`:
```luau
--!strict
local StandsConfig = {}

StandsConfig.List = {
	{ Name = "Wooden Bar", XpPerRep = 1, Price = 0 },
	{ Name = "Steel Bar", XpPerRep = 2, Price = 50 },
	{ Name = "Gold Bar", XpPerRep = 4, Price = 2000 },
	{ Name = "Cyan Bar", XpPerRep = 8, Price = 12000 },
	{ Name = "Violet Bar", XpPerRep = 16, Price = 100000 },
	{ Name = "Ruby Bar", XpPerRep = 32, Price = 600000 },
	{ Name = "Amber Bar", XpPerRep = 64, Price = 6000000 },
	{ Name = "Chrome Bar", XpPerRep = 128, Price = 38000000 },
	{ Name = "Obsidian Bar", XpPerRep = 256, Price = 320000000 },
	{ Name = "Aqua Neon Bar", XpPerRep = 512, Price = 2000000000 },
	{ Name = "Pink Neon Bar", XpPerRep = 1024, Price = 15000000000 },
	{ Name = "Lime Neon Bar", XpPerRep = 2048, Price = 90000000000 },
	{ Name = "Solar Bar", XpPerRep = 4096, Price = 680000000000 },
	{ Name = "Frost Bar", XpPerRep = 8192, Price = 4200000000000 },
	{ Name = "Magenta Bar", XpPerRep = 16384, Price = 28000000000000 },
	{ Name = "Mythic Bar", XpPerRep = 65536, Price = 1e16 },
	{ Name = "Divine Bar", XpPerRep = 1048576, Price = 1e20 },
	{ Name = "Celestial Bar", XpPerRep = 16777216, Price = 1e25 },
	{ Name = "Eternal Bar", XpPerRep = 268435456, Price = 1e32 },
	{ Name = "Sovereign Bar", XpPerRep = 1e12, Price = 1e42 },
}

for i, v in ipairs(StandsConfig.List) do
	v.Index = i
end

function StandsConfig.Get(index: number)
	return StandsConfig.List[index]
end

function StandsConfig.Count(): number
	return #StandsConfig.List
end

return StandsConfig
```

Create `src/ReplicatedStorage/Config/FenceConfig.luau`:
```luau
--!strict
local GameConfig = require(script.Parent.GameConfig)

local FenceConfig = {
	BaseSlots = GameConfig.BasePetSlots,
	Upgrades = {
		{ Slots = 10, Price = 5000, Style = "Wood" },
		{ Slots = 12, Price = 250000, Style = "Iron" },
		{ Slots = 14, Price = 50000000, Style = "Gold" },
		{ Slots = 16, Price = 10000000000, Style = "Diamond" },
	},
}

function FenceConfig.Get(level: number)
	return FenceConfig.Upgrades[level]
end

function FenceConfig.MaxLevel(): number
	return #FenceConfig.Upgrades
end

function FenceConfig.SlotsFor(level: number?): number
	local upg = FenceConfig.Upgrades[level or 0]
	return if upg then upg.Slots else FenceConfig.BaseSlots
end

return FenceConfig
```

Create `src/ReplicatedStorage/Config/PetsConfig.luau`:
```luau
--!strict
local AreasConfig = require(script.Parent.AreasConfig)
local RarityConfig = require(script.Parent.RarityConfig)

local PetsConfig = {}

-- Named pet templates per area matching the 19 zones of AreasConfig
local AREA_PET_NAMES: { [string]: { string } } = {
	Forest = { "Snail", "Frog", "Bunny", "Owl", "Kookaburra", "Badger", "Cow", "Pony" },
	Savana = { "Ostrich", "Quokka", "Giraffe", "Hyena", "Zebra", "Gazelle", "Rhino", "Lion" },
	Desert = { "Hamster", "DesertHawk", "Emu", "Camel", "Meerkat", "Scorpion", "Vulture", "Kangaroo" },
	Jungle = { "Lizard", "Bat", "Parrot", "Toucan", "Sloth", "Jaguar", "Panther", "Gorilla" },
	Ocean = { "Crab", "Turtle", "Jellyfish", "Dolphin", "Octopus", "Manta", "Orca", "Seal" },
	Mountains = { "Llama", "MountainGoat", "Roc", "Yak", "SnowLeopard", "Eagle", "Yeti", "Griffin" },
	Taiga = { "HoneyBadger", "Cockatrice", "Caracal", "Lynx", "Moose", "Wolverine", "DireWolf", "Fenrir" },
	Winter = { "Husky", "AlpineGoat", "Tanuki", "SnowFox", "Penguin", "PolarBear", "Walrus", "Sabertooth" },
	PrehistoricForest = { "Pterodactyl", "Triceratops", "Dimetrodon", "Stegosaurus", "Ankylosaur", "Spinosaurus", "TRex", "Velociraptor" },
	DeepWaters = { "Anglerfish", "Swordfish", "Shark", "Nautilus", "Moray", "GiantSquid", "Kraken", "Plesiosaur" },
	Hell = { "Mothman", "Bunyip", "GargoyleBat", "Imp", "Hellhound", "MagmaWyrm", "Phoenix", "Cerberus" },
	AncientRuins = { "TripleCobra", "Leviathan", "Microraptor", "Scarab", "Sphinx", "Golem", "Basilisk", "Hydra" },
	MythicalParadise = { "Raiju", "Unicorn", "Pegasus", "Kitsune", "Kirin", "Dragon", "Seraph", "FirePhoenix" },
	ShadowRealm = { "BlackCat", "CursedRaven", "CursedOwl", "ShadowWolf", "WraithHound", "DreadBat", "ShadeWyvern", "Nightmare" },
	HarvestFields = { "Crow", "ZombieCrow", "Scarecrow", "PumpkinBat", "ReaperOwl", "BrambleStag", "HarvestGoose", "Horseman" },
	PhantomHarbor = { "Ghost", "Poltergeist", "Wraith", "Siren", "SeaSpecter", "BoneShark", "DreadKraken", "GhostPirate" },
	NuclearWasteland = { "ReactorHound", "UraniumStag", "BarrelBrute", "GlowRat", "SludgeToad", "RadScorpion", "CobaltMoth", "PlasmaLynx", "CoreGolem", "MeltdownWyrm", "IsotopeDrake", "WasteHarvester" },
	CursedCarnival = { "VampireBat", "HarlequinHyena", "Silverback", "JesterFox", "CursedLion", "PuppetBear", "CircusTiger", "MirrorOwl", "TicketDrake", "CarouselPegasus", "RingmasterPhantom", "DreadBehemoth" },
	EclipseKingdom = { "SunspotJerboa", "CrescentIbis", "LanternPangolin", "UmbraFox", "SolarRam", "MoonOwl", "StarLion", "TwilightStag", "AstralGriffin", "CoronaWyrm", "RoyalLamassu", "EclipseDragon" },
}

PetsConfig.List = {}
PetsConfig.ByArea = {}

for areaIdx, area in ipairs(AreasConfig.List) do
	local names = AREA_PET_NAMES[area.Key]
	local areaList = {}
	PetsConfig.ByArea[area.Key] = areaList
	local baseAreaIncome = 40 ^ (areaIdx - 1)
	if areaIdx == 1 then
		baseAreaIncome = 1
	elseif areaIdx == 2 then
		baseAreaIncome = 40
	elseif areaIdx == 3 then
		baseAreaIncome = 1500
	end

	for rank, petName in ipairs(names) do
		local rarity = area.RarityPattern[rank] or area.RarityPattern[#area.RarityPattern]
		local rarityIdx = RarityConfig.IndexOf(rarity)
		local income = math.max(1, math.floor(baseAreaIncome * (1 + (rank - 1) * 0.65) * (1 + (rarityIdx - 1) * 0.25)))
		local entry = {
			Id = area.Key .. "_" .. petName,
			Name = petName,
			Area = area.Key,
			Rank = rank,
			Rarity = rarity,
			Income = income,
			Color = area.Color,
		}
		PetsConfig.List[entry.Id] = entry
		table.insert(areaList, entry)
	end
end

function PetsConfig.Get(petId: string)
	return PetsConfig.List[petId]
end

function PetsConfig.GetForZoneAndRarity(areaKey: string, rarity: string)
	local areaList = PetsConfig.ByArea[areaKey]
	if not areaList then
		return {}
	end
	local matches = {}
	for _, pet in ipairs(areaList) do
		if pet.Rarity == rarity then
			table.insert(matches, pet)
		end
	end
	if #matches == 0 then
		return areaList
	end
	return matches
end

return PetsConfig
```

- [ ] **Step 4: Run config tests and verify pass**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_configs.luau`
Expected: `ALL CONFIG TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Config tests/test_configs.luau
git commit -m "feat: add 19-zone Config modules and config verification tests"
```

---

### Task 3: `ReplicatedStorage/Shared` Math & RNG Modules

**Files:**
- Create: `src/ReplicatedStorage/Shared/SlopeMath.luau`
- Create: `src/ReplicatedStorage/Shared/RollMeterMath.luau`
- Create: `src/ReplicatedStorage/Shared/PetRoll.luau`
- Create: `src/ReplicatedStorage/Shared/NumberFormat.luau`
- Test: `tests/test_shared.luau`

**Interfaces:**
- Consumes: `Config.GameConfig`, `Config.AreasConfig`, `Config.PetsConfig`, `Config.MutationsConfig`, `Config.RarityConfig`.
- Produces:
  - `SlopeMath.GetZoneAtDistance(logicalDistance: number)` -> `AreaEntry`
  - `SlopeMath.LogicalToWorld(logicalDistance: number, lateralOffset: number?)` -> `Vector3`, `number` (pitchRadians)
  - `SlopeMath.ComputeTargetDistance(pushPower: number, eggMultiplier: number, meterNormalized: number, variance: number?)` -> `number`
  - `SlopeMath.SampleTrajectory(targetDistance: number, numSteps: number?, lateralOffset: number?)` -> `{ { pos: Vector3, rotX: number } }`
  - `RollMeterMath.EvaluateMultiplier(meterNormalized: number)` -> `number` (range `[0.65, 1.25]`)
  - `PetRoll.RollForDistance(logicalDistance: number, luckBonus: number, rng: Random?)` -> `{ petId: string, name: string, area: string, rarity: string, baseIncome: number, mutation: string, multiplier: number, finalIncome: number }`
  - `NumberFormat.Format(n: number)` -> `string`

- [ ] **Step 1: Write failing test `tests/test_shared.luau`**

```luau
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
local SlopeMath = customRequire(sharedFolder.SlopeMath)
local RollMeterMath = customRequire(sharedFolder.RollMeterMath)
local PetRoll = customRequire(sharedFolder.PetRoll)
local NumberFormat = customRequire(sharedFolder.NumberFormat)

-- SlopeMath tests
local pStart = SlopeMath.LogicalToWorld(AreasConfig.StartGap, 0)
local pEnd = SlopeMath.LogicalToWorld(AreasConfig.TotalDistance, 0)
Runner.assertTrue(pStart.Y > 1400, "Start is at summit")
Runner.assertNear(pEnd.Y, 50, 1.0, "End is at bottom of mountain")
Runner.assertTrue(pEnd.Z < -3100, "End is far down -Z")

local zFirst = SlopeMath.GetZoneAtDistance(AreasConfig.StartGap)
Runner.assertEq(zFirst.Key, "Forest", "StartGap is Forest")
local zLast = SlopeMath.GetZoneAtDistance(AreasConfig.TotalDistance)
Runner.assertEq(zLast.Key, "EclipseKingdom", "TotalDistance is EclipseKingdom")

local traj = SlopeMath.SampleTrajectory(500, 20, 0)
Runner.assertEq(#traj, 21, "Trajectory has numSteps + 1 points")
Runner.assertTrue(traj[1].pos.Y > traj[#traj].pos.Y, "Trajectory descends")

-- RollMeterMath tests
Runner.assertNear(RollMeterMath.EvaluateMultiplier(0), 0.65, 1e-4, "0 meter -> 0.65")
Runner.assertNear(RollMeterMath.EvaluateMultiplier(1), 1.25, 1e-4, "1 meter -> 1.25")
Runner.assertNear(RollMeterMath.EvaluateMultiplier(5), 1.25, 1e-4, "clamps > 1")

-- PetRoll tests
local rng = Random.new(42)
local rolled = PetRoll.RollForDistance(AreasConfig.TotalDistance, 1.25, rng)
Runner.assertEq(rolled.area, "EclipseKingdom", "Rolled in EclipseKingdom")
Runner.assertTrue(rolled.finalIncome >= rolled.baseIncome, "Final income >= base income")

-- NumberFormat tests
Runner.assertEq(NumberFormat.Format(950), "950", "Format < 1000")
Runner.assertEq(NumberFormat.Format(1500), "1.5K", "Format 1.5K")
Runner.assertEq(NumberFormat.Format(2500000), "2.5M", "Format 2.5M")

print("ALL SHARED TESTS PASSED")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_shared.luau`
Expected: FAIL because `SlopeMath.luau` does not exist.

- [ ] **Step 3: Implement `SlopeMath.luau`, `RollMeterMath.luau`, `PetRoll.luau`, `NumberFormat.luau`**

Create `src/ReplicatedStorage/Shared/SlopeMath.luau`:
```luau
--!strict
local AreasConfig = require(script.Parent.Parent.Config.AreasConfig)
local GameConfig = require(script.Parent.Parent.Config.GameConfig)

local SlopeMath = {}

function SlopeMath.GetZoneAtDistance(logicalDistance: number)
	local list = AreasConfig.List
	if logicalDistance <= list[1].StartDistance then
		return list[1]
	end
	for i = #list, 1, -1 do
		local area = list[i]
		if logicalDistance >= area.StartDistance then
			return area
		end
	end
	return list[#list]
end

function SlopeMath.LogicalToWorld(logicalDistance: number, lateralOffset: number?): (Vector3, number)
	local clamped = math.clamp(logicalDistance, 0, AreasConfig.TotalDistance)
	local x = math.clamp(lateralOffset or 0, -GameConfig.TrackHalfWidth + 6, GameConfig.TrackHalfWidth - 6)

	if clamped <= AreasConfig.StartGap then
		local t = clamped / math.max(1, AreasConfig.StartGap)
		local z = GameConfig.LaunchZ + (GameConfig.SlopeStartZ - GameConfig.LaunchZ) * t
		local y = GameConfig.SummitY + (GameConfig.SlopeStartY - GameConfig.SummitY) * t
		return Vector3.new(x, y, z), -0.35
	end

	local area = SlopeMath.GetZoneAtDistance(clamped)
	local alpha = math.clamp((clamped - area.StartDistance) / area.Length, 0, 1)
	local z = area.VisualStartZ + (area.VisualEndZ - area.VisualStartZ) * alpha
	local y = area.VisualStartY + (area.VisualEndY - area.VisualStartY) * alpha
	local dz = area.VisualStartZ - area.VisualEndZ
	local dy = area.VisualStartY - area.VisualEndY
	local pitch = -math.atan2(dy, dz)
	return Vector3.new(x, y, z), pitch
end

function SlopeMath.ComputeTargetDistance(pushPower: number, eggMultiplier: number, meterNormalized: number, variance: number?): number
	local mult = 0.65 + 0.60 * math.clamp(meterNormalized, 0, 1)
	local var = 1 + math.clamp(variance or 0, -0.03, 0.03)
	local raw = pushPower * math.max(1, eggMultiplier) * mult * var
	return math.clamp(raw, AreasConfig.StartGap, AreasConfig.TotalDistance)
end

function SlopeMath.SampleTrajectory(targetDistance: number, numSteps: number?, lateralOffset: number?): { { pos: Vector3, rotX: number } }
	local steps = numSteps or 60
	local points = table.create(steps + 1)
	local xOff = lateralOffset or 0
	local spin = 0
	for i = 0, steps do
		local t = i / steps
		-- Ease-out deceleration near end of roll
		local eased = 1 - (1 - t) * (1 - t)
		local d = targetDistance * eased
		local basePos, _ = SlopeMath.LogicalToWorld(d, xOff)
		-- Gentle bounce hops early in the roll that settle smoothly into the landing spot
		local hop = math.abs(math.sin(t * math.pi * 6)) * (1 - t) * 4.5
		local pos = basePos + Vector3.new(0, 2.2 + hop, 0)
		spin += (1 - t * 0.7) * 0.9
		points[i + 1] = { pos = pos, rotX = spin }
	end
	return points
end

return SlopeMath
```

Create `src/ReplicatedStorage/Shared/RollMeterMath.luau`:
```luau
--!strict
local RollMeterMath = {}

function RollMeterMath.EvaluateMultiplier(meterNormalized: number): number
	local clamped = math.clamp(meterNormalized, 0, 1)
	return 0.65 + 0.60 * clamped
end

return RollMeterMath
```

Create `src/ReplicatedStorage/Shared/PetRoll.luau`:
```luau
--!strict
local SlopeMath = require(script.Parent.SlopeMath)
local PetsConfig = require(script.Parent.Parent.Config.PetsConfig)
local MutationsConfig = require(script.Parent.Parent.Config.MutationsConfig)

local PetRoll = {}

local function rollMutation(luckBonus: number, rng: Random)
	local boost = 1 + math.max(0, luckBonus)
	local r = rng:NextNumber()
	local accum = 0
	-- Check rare mutations first so luck increases rare mutation odds
	for i = #MutationsConfig.List, 2, -1 do
		local mut = MutationsConfig.List[i]
		accum += mut.Chance * boost
		if r <= accum then
			return mut
		end
	end
	return MutationsConfig.List[1]
end

function PetRoll.RollForDistance(logicalDistance: number, luckBonus: number?, rng: Random?)
	local generator = rng or Random.new()
	local luck = math.max(0, luckBonus or 0)
	local area = SlopeMath.GetZoneAtDistance(logicalDistance)
	local progressInArea = math.clamp((logicalDistance - area.StartDistance) / area.Length, 0, 1)

	-- Deeper in the zone + higher egg luck shifts selection toward higher-rank pets in the zone
	local pattern = area.RarityPattern
	local centerIdx = 1 + progressInArea * (#pattern - 1)
	local luckShift = luck * 1.25
	local jitter = (generator:NextNumber() - 0.35) * 1.6
	local chosenSlot = math.clamp(math.round(centerIdx + luckShift + jitter), 1, #pattern)
	local chosenRarity = pattern[chosenSlot]

	local candidates = PetsConfig.GetForZoneAndRarity(area.Key, chosenRarity)
	local pet = candidates[generator:NextInteger(1, #candidates)]
	local mut = rollMutation(luck, generator)
	local finalIncome = math.max(1, math.floor(pet.Income * mut.Multiplier))

	return {
		petId = pet.Id,
		name = pet.Name,
		area = area.Key,
		areaName = area.Name,
		rarity = pet.Rarity,
		baseIncome = pet.Income,
		mutation = mut.Name,
		multiplier = mut.Multiplier,
		finalIncome = finalIncome,
	}
end

return PetRoll
```

Create `src/ReplicatedStorage/Shared/NumberFormat.luau`:
```luau
--!strict
local NumberFormat = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

function NumberFormat.Format(n: number): string
	if n ~= n then
		return "0"
	end
	local absVal = math.abs(n)
	if absVal < 1000 then
		return tostring(math.floor(n + 0.5))
	end
	local tier = math.min(#SUFFIXES, math.floor(math.log10(absVal) / 3) + 1)
	local scale = 10 ^ ((tier - 1) * 3)
	local scaled = n / scale
	local rounded = math.floor(scaled * 10 + 0.5) / 10
	if rounded == math.floor(rounded) then
		return ("%d%s"):format(rounded, SUFFIXES[tier])
	end
	return ("%.1f%s"):format(rounded, SUFFIXES[tier])
end

return NumberFormat
```

- [ ] **Step 4: Run shared tests and verify pass**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_shared.luau`
Expected: `ALL SHARED TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared tests/test_shared.luau
git commit -m "feat: add SlopeMath, RollMeterMath, PetRoll, and NumberFormat modules"
```

---

### Task 4: Server Core (`PlayerDataService`, `ShopService`, `TrainingService`)

**Files:**
- Create: `src/ServerScriptService/PlayerDataService.luau`
- Create: `src/ServerScriptService/ShopService.luau`
- Create: `src/ServerScriptService/TrainingService.luau`
- Test: `tests/test_server_core.luau`

**Interfaces:**
- Consumes: `Config.GameConfig`, `Config.EggsConfig`, `Config.StandsConfig`, `Config.FenceConfig`, `Config.LevelConfig`.
- Produces:
  - `PlayerDataService.Init(deps)` / `LoadPlayer(player)` / `GetData(player)` / `SavePlayer(player)` / `UnloadPlayer(player)` / `SyncPlayer(player)` / `NotifyPlayer(player, msg, color)`
  - `ShopService.BuyEgg(player, eggId, quantity)` -> `{ ok: boolean, error: string? }`
  - `ShopService.BuyStand(player, standIndex)` -> `{ ok: boolean, error: string? }`
  - `ShopService.UpgradeFence(player)` -> `{ ok: boolean, error: string? }`
  - `TrainingService.TrainRep(player)` -> `{ ok: boolean, xpGained: number?, leveledUp: boolean?, newLevel: number?, newXp: number?, error: string? }`

- [ ] **Step 1: Write failing test `tests/test_server_core.luau`**

```luau
--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

-- Build minimal loader for Config + Server services
local cache: { [string]: any } = {}
local function loadWithEnv(path: string, env: { [string]: any })
	return Runner.loadLuau(path, env)
end

local configNames = { "GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig" }
local configFolder: { [string]: any } = {}
for _, n in ipairs(configNames) do
	configFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Config/" .. n .. ".luau" }
end
function configFolder:WaitForChild(name: string) return configFolder[name] end

local syncLog: { any } = {}
local remotesFolder = {
	Data_Sync = { FireClient = function(_, plr, data) table.insert(syncLog, { plr = plr, data = data }) end },
	Notify = { FireClient = function() end },
}
function remotesFolder:WaitForChild(name: string) return (remotesFolder :: any)[name] end

local repStorage = {
	Config = configFolder,
	Remotes = remotesFolder,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		if name == "Remotes" then return remotesFolder end
		return nil
	end,
}

local function req(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local parent = if string.find(target._path, "/Config/") then configFolder else nil
			cache[target._path] = loadWithEnv(target._path, {
				script = { Name = target.Name, Parent = parent },
				require = req,
				game = {
					GetService = function(_, svc)
						if svc == "ReplicatedStorage" then return repStorage end
						if svc == "DataStoreService" then error("Disabled in offline test") end
						if svc == "HttpService" then return { GenerateGUID = function() return "uid-1" end } end
						return {}
					end,
					BindToClose = function() end,
				},
			})
		end
		return cache[target._path]
	end
	error("Bad require: " .. tostring(target))
end

local function loadService(path: string, extraDeps: { [string]: any }?)
	local env = {
		script = { Name = path, Parent = {} },
		require = req,
		game = {
			GetService = function(_, svc)
				if svc == "ReplicatedStorage" then return repStorage end
				if svc == "DataStoreService" then error("API disabled") end
				if svc == "HttpService" then return { GenerateGUID = function() return "uid-1" end } end
				return {}
			end,
			BindToClose = function() end,
		},
	}
	if extraDeps then
		for k, v in pairs(extraDeps) do (env :: any)[k] = v end
	end
	return loadWithEnv(path, env)
end

local PlayerDataService = loadService("src/ServerScriptService/PlayerDataService.luau")
local ShopService = loadService("src/ServerScriptService/ShopService.luau")
local TrainingService = loadService("src/ServerScriptService/TrainingService.luau")

ShopService.Init(PlayerDataService)
TrainingService.Init(PlayerDataService)

local fakePlayer = { UserId = 101, Name = "Tester" }
local data = PlayerDataService.LoadPlayer(fakePlayer)
Runner.assertEq(data.Money, 100, "Starts with 100 money")
Runner.assertEq(data.EggInventory.BasicEgg, 1, "Starts with 1 BasicEgg")

-- BuyEgg validations
local badQty = ShopService.BuyEgg(fakePlayer, "BasicEgg", -5)
Runner.assertEq(badQty.ok, false, "Rejects negative quantity")
local badNan = ShopService.BuyEgg(fakePlayer, "BasicEgg", 0 / 0)
Runner.assertEq(badNan.ok, false, "Rejects NaN quantity")
local okBuy = ShopService.BuyEgg(fakePlayer, "BasicEgg", 2)
Runner.assertEq(okBuy.ok, true, "Buys 2 BasicEggs for 50")
Runner.assertEq(data.Money, 50, "Money deducted atomically")
Runner.assertEq(data.EggInventory.BasicEgg, 3, "Eggs incremented")

-- BuyStand test
local okStand = ShopService.BuyStand(fakePlayer, 2) -- Steel Bar costs 50
Runner.assertEq(okStand.ok, true, "Buys Steel Bar")
Runner.assertEq(data.Money, 0, "Money 0 after bar")
Runner.assertEq(data.OwnedBar, 2, "OwnedBar = 2")

-- TrainingService test (Steel Bar gives 2 XP/rep)
local rep1 = TrainingService.TrainRep(fakePlayer)
Runner.assertEq(rep1.ok, true, "First rep succeeds")
Runner.assertEq(rep1.xpGained, 2, "Steel Bar gives 2 XP")
local repCooldown = TrainingService.TrainRep(fakePlayer)
Runner.assertEq(repCooldown.ok, false, "Immediate second rep blocked by cooldown")

print("ALL SERVER CORE TESTS PASSED")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_server_core.luau`
Expected: FAIL because `PlayerDataService.luau` does not exist.

- [ ] **Step 3: Implement `PlayerDataService.luau`, `ShopService.luau`, `TrainingService.luau`**

Create `src/ServerScriptService/PlayerDataService.luau`:
```luau
--!strict
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))

local PlayerDataService = {}
local profiles: { [number]: any } = {}
local dataStore: DataStore? = nil

local okStore, storeOrErr = pcall(function()
	return DataStoreService:GetDataStore(GameConfig.DataStoreName)
end)
if okStore then
	dataStore = storeOrErr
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
		EggInventory = deepCopy(GameConfig.StartingEggs),
		PetInventory = {}, -- { [uid] = petRecord }
		PlacedPets = {}, -- { [padIndexString] = uid }
		PendingPlotCash = 0,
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
		end
	end
	return saved
end

function PlayerDataService.LoadPlayer(player: Player)
	local key = "player_" .. tostring(player.UserId)
	local loaded: any = nil
	if dataStore then
		for attempt = 1, 3 do
			local ok, res = pcall(function()
				return (dataStore :: DataStore):GetAsync(key)
			end)
			if ok then
				loaded = res
				break
			end
			if attempt < 3 then
				task.wait(0.25 * attempt)
			end
		end
	end
	local profile = reconcile(loaded)
	profiles[player.UserId] = profile
	return profile
end

function PlayerDataService.GetData(player: Player)
	return profiles[player.UserId]
end

function PlayerDataService.SavePlayer(player: Player): boolean
	local profile = profiles[player.UserId]
	if not profile or not dataStore then
		return false
	end
	local key = "player_" .. tostring(player.UserId)
	local ok = pcall(function()
		(dataStore :: DataStore):SetAsync(key, profile)
	end)
	return ok
end

function PlayerDataService.UnloadPlayer(player: Player)
	PlayerDataService.SavePlayer(player)
	profiles[player.UserId] = nil
end

function PlayerDataService.SyncPlayer(player: Player)
	local profile = profiles[player.UserId]
	if not profile then
		return
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local syncRemote = remotes:WaitForChild("Data_Sync") :: RemoteEvent
	syncRemote:FireClient(player, profile)
end

function PlayerDataService.NotifyPlayer(player: Player, message: string, color: Color3?)
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent
	notifyRemote:FireClient(player, message, color or Color3.fromRGB(255, 255, 255))
end

return PlayerDataService
```

Create `src/ServerScriptService/ShopService.luau`:
```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))

local ShopService = {}
local playerData: any = nil

function ShopService.Init(dataService: any)
	playerData = dataService
end

local function isValidPositiveInt(n: any, maxVal: number): boolean
	return typeof(n) == "number" and n == n and n >= 1 and n <= maxVal and math.floor(n) == n
end

function ShopService.BuyEgg(player: Player, eggId: any, quantity: any)
	if typeof(eggId) ~= "string" or not isValidPositiveInt(quantity, 99) then
		return { ok = false, error = "Invalid egg purchase request" }
	end
	local egg = EggsConfig.Get(eggId)
	if not egg then
		return { ok = false, error = "Unknown egg" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local totalCost = egg.Price * quantity
	if data.Money < totalCost then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= totalCost
	data.EggInventory[eggId] = (data.EggInventory[eggId] or 0) + quantity
	playerData.SyncPlayer(player)
	return { ok = true }
end

function ShopService.BuyStand(player: Player, standIndex: any)
	if not isValidPositiveInt(standIndex, StandsConfig.Count()) then
		return { ok = false, error = "Invalid training bar" }
	end
	local stand = StandsConfig.Get(standIndex)
	if not stand then
		return { ok = false, error = "Unknown training bar" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	if data.OwnedBar >= standIndex then
		return { ok = false, error = "Already owned" }
	end
	if data.Money < stand.Price then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= stand.Price
	data.OwnedBar = standIndex
	playerData.SyncPlayer(player)
	return { ok = true }
end

function ShopService.UpgradeFence(player: Player)
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local nextLevel = (data.FenceLevel or 0) + 1
	local upgrade = FenceConfig.Get(nextLevel)
	if not upgrade then
		return { ok = false, error = "Plot already max level" }
	end
	if data.Money < upgrade.Price then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= upgrade.Price
	data.FenceLevel = nextLevel
	playerData.SyncPlayer(player)
	return { ok = true, newLevel = nextLevel, slots = upgrade.Slots }
end

return ShopService
```

Create `src/ServerScriptService/TrainingService.luau`:
```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))

local TrainingService = {}
local playerData: any = nil
local lastTrainTime: { [number]: number } = {}

function TrainingService.Init(dataService: any)
	playerData = dataService
end

function TrainingService.ClearPlayer(player: Player)
	lastTrainTime[player.UserId] = nil
end

function TrainingService.TrainRep(player: Player)
	local now = tick()
	local prev = lastTrainTime[player.UserId] or 0
	if now - prev < GameConfig.TrainCooldown then
		return { ok = false, error = "Training too fast" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	lastTrainTime[player.UserId] = now

	local stand = StandsConfig.Get(data.OwnedBar or 1) or StandsConfig.Get(1)
	local xpGain = stand.XpPerRep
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
	return {
		ok = true,
		xpGained = xpGain,
		leveledUp = leveledUp,
		newLevel = data.Level,
		newXp = data.Xp,
	}
end

return TrainingService
```

- [ ] **Step 4: Run tests and verify pass**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_server_core.luau`
Expected: `ALL SERVER CORE TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/PlayerDataService.luau src/ServerScriptService/ShopService.luau src/ServerScriptService/TrainingService.luau tests/test_server_core.luau
git commit -m "feat: add PlayerDataService, ShopService, and TrainingService"
```

---

### Task 5: Server Gameplay (`RollService`, `PlotService`, `ServerMain.server.luau`)

**Files:**
- Create: `src/ServerScriptService/RollService.luau`
- Create: `src/ServerScriptService/PlotService.luau`
- Create: `src/ServerScriptService/ServerMain.server.luau`
- Test: `tests/test_roll_and_plots.luau`

**Interfaces:**
- Consumes: `PlayerDataService`, `ShopService`, `TrainingService`, `Shared.SlopeMath`, `Shared.PetRoll`, `Config.EggsConfig`, `Config.LevelConfig`, `Config.FenceConfig`, `Config.GameConfig`, `Config.RarityConfig`, `Config.NumberFormat`.
- Produces:
  - `RollService.StartRoll(player, eggId, meterNormalized)` -> `{ ok, rollId, eggId, targetDistance, duration, zoneKey, zoneName, pet, trajectory }`
  - `RollService.FinishRoll(player, rollId)` -> `{ ok, pet }`
  - `RollService.ClearPlayer(player)`
  - `PlotService.AssignPlot(player)` / `ReleasePlot(player)` / `PlacePet(player, petUid, padIndex)` / `PickUpPet(player, padIndex)` / `SellPet(player, petUid)` / `EquipBest(player)` / `ClaimIncome(player)` / `TickIncome(dt)`

- [ ] **Step 1: Write failing test `tests/test_roll_and_plots.luau`**

```luau
--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local cache: { [string]: any } = {}
local function makeFolder(dir: string, names: { string })
	local folder: { [string]: any } = {}
	for _, n in ipairs(names) do
		folder[n] = { Name = n, _path = dir .. "/" .. n .. ".luau" }
	end
	function folder:WaitForChild(name: string) return folder[name] end
	return folder
end

local configFolder = makeFolder("src/ReplicatedStorage/Config", {
	"GameConfig", "RarityConfig", "AreasConfig", "EggsConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "StandsConfig", "FenceConfig"
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"SlopeMath", "RollMeterMath", "PetRoll", "NumberFormat"
})
local remotesFolder = {
	Data_Sync = { FireClient = function() end },
	Notify = { FireClient = function() end },
}
function remotesFolder:WaitForChild(name: string) return (remotesFolder :: any)[name] end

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

local guidSeq = 0
local function fakeServices(svc: string)
	if svc == "ReplicatedStorage" then return repStorage end
	if svc == "DataStoreService" then error("Disabled") end
	if svc == "HttpService" then
		return { GenerateGUID = function() guidSeq += 1; return "pet-" .. tostring(guidSeq) end }
	end
	if svc == "Workspace" then
		return { FindFirstChild = function() return nil end }
	end
	return {}
end

local function req(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder
			cache[target._path] = Runner.loadLuau(target._path, {
				script = { Name = target.Name, Parent = parent },
				require = req,
				game = { GetService = function(_, s) return fakeServices(s) end, BindToClose = function() end },
			})
		end
		return cache[target._path]
	end
	error("Unknown require")
end

local function loadSrv(path: string)
	return Runner.loadLuau(path, {
		script = { Name = path, Parent = {} },
		require = req,
		game = { GetService = function(_, s) return fakeServices(s) end, BindToClose = function() end },
	})
end

local PlayerDataService = loadSrv("src/ServerScriptService/PlayerDataService.luau")
local RollService = loadSrv("src/ServerScriptService/RollService.luau")
local PlotService = loadSrv("src/ServerScriptService/PlotService.luau")

RollService.Init(PlayerDataService)
PlotService.Init(PlayerDataService)

local plr = { UserId = 202, Name = "Roller" }
local data = PlayerDataService.LoadPlayer(plr)

-- Roll flow
local res = RollService.StartRoll(plr, "BasicEgg", 0.9)
Runner.assertEq(res.ok, true, "Roll starts")
Runner.assertEq(data.EggInventory.BasicEgg, 0, "Egg deducted atomically")
local dup = RollService.StartRoll(plr, "BasicEgg", 0.5)
Runner.assertEq(dup.ok, false, "Concurrent roll blocked")

local fin = RollService.FinishRoll(plr, res.rollId)
Runner.assertEq(fin.ok, true, "Roll finishes cleanly")
local countPets = 0
local uid = ""
for k, _ in pairs(data.PetInventory) do countPets += 1; uid = k end
Runner.assertEq(countPets, 1, "Hatched 1 pet into inventory")

-- Plot flow
local plotIdx = PlotService.AssignPlot(plr)
Runner.assertEq(plotIdx, 1, "Assigned plot 1")
local placeRes = PlotService.PlacePet(plr, uid, 1)
Runner.assertEq(placeRes.ok, true, "Placed pet on pad 1")
PlotService.TickIncome(3.0)
Runner.assertTrue(data.PendingPlotCash > 0, "Plot generates passive income")
local claimRes = PlotService.ClaimIncome(plr)
Runner.assertEq(claimRes.ok, true, "Claims pending plot cash")
Runner.assertTrue(data.Money > 100, "Money increased from claimed income")
Runner.assertEq(data.PendingPlotCash, 0, "Pending cash reset after claim")

print("ALL ROLL AND PLOT TESTS PASSED")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_roll_and_plots.luau`
Expected: FAIL because `RollService.luau` does not exist.

- [ ] **Step 3: Implement `RollService.luau`, `PlotService.luau`, and `ServerMain.server.luau`**

Create `src/ServerScriptService/RollService.luau`:
```luau
--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local PetRoll = require(Shared:WaitForChild("PetRoll"))

local RollService = {}
local playerData: any = nil
local activeRolls: { [number]: { rollId: string, petRecord: any } } = {}
local rng = Random.new()

function RollService.Init(dataService: any)
	playerData = dataService
end

local function finalizeRoll(player: Player, rollId: string)
	local pending = activeRolls[player.UserId]
	if not pending or pending.rollId ~= rollId then
		return nil
	end
	activeRolls[player.UserId] = nil
	local data = playerData.GetData(player)
	if not data then
		return nil
	end
	local pet = pending.petRecord
	data.PetInventory[pet.uid] = pet
	playerData.SyncPlayer(player)
	return pet
end

function RollService.ClearPlayer(player: Player)
	local pending = activeRolls[player.UserId]
	if pending then
		finalizeRoll(player, pending.rollId)
	end
end

function RollService.StartRoll(player: Player, eggId: any, meterNormalized: any)
	if activeRolls[player.UserId] then
		return { ok = false, error = "Egg is already rolling" }
	end
	if typeof(eggId) ~= "string" or typeof(meterNormalized) ~= "number" or meterNormalized ~= meterNormalized then
		return { ok = false, error = "Invalid roll parameters" }
	end
	local egg = EggsConfig.Get(eggId)
	if not egg then
		return { ok = false, error = "Unknown egg" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local count = data.EggInventory[eggId] or 0
	if count < 1 then
		return { ok = false, error = "No eggs of this type" }
	end

	-- Deduct egg atomically before rolling
	data.EggInventory[eggId] = count - 1
	local clampedMeter = math.clamp(meterNormalized, 0, 1)
	local pushPower = LevelConfig.ThrowPowerForLevel(data.Level or 1)
	local variance = (rng:NextNumber() * 2 - 1) * 0.03
	local targetDistance = SlopeMath.ComputeTargetDistance(pushPower, egg.PowerMultiplier, clampedMeter, variance)
	local zone = SlopeMath.GetZoneAtDistance(targetDistance)

	local rolled = PetRoll.RollForDistance(targetDistance, egg.LuckBonus, rng)
	local uid = HttpService:GenerateGUID(false)
	local petRecord = {
		uid = uid,
		petId = rolled.petId,
		name = rolled.name,
		area = rolled.area,
		areaName = rolled.areaName,
		rarity = rolled.rarity,
		baseIncome = rolled.baseIncome,
		mutation = rolled.mutation,
		multiplier = rolled.multiplier,
		finalIncome = rolled.finalIncome,
	}

	local rollId = HttpService:GenerateGUID(false)
	local duration = math.clamp(2.2 + (targetDistance / 3500) * 3.8, 2.2, 6.5)
	local lateralOffset = (rng:NextNumber() * 2 - 1) * 24
	local trajectory = SlopeMath.SampleTrajectory(targetDistance, 64, lateralOffset)

	activeRolls[player.UserId] = {
		rollId = rollId,
		petRecord = petRecord,
	}
	playerData.SyncPlayer(player)

	-- Auto-finalize safeguard if client disconnects or stalls
	task.delay(duration + 3.5, function()
		finalizeRoll(player, rollId)
	end)

	return {
		ok = true,
		rollId = rollId,
		eggId = eggId,
		targetDistance = targetDistance,
		duration = duration,
		zoneKey = zone.Key,
		zoneName = zone.Name,
		pet = petRecord,
		trajectory = trajectory,
	}
end

function RollService.FinishRoll(player: Player, rollId: any)
	if typeof(rollId) ~= "string" then
		return { ok = false, error = "Invalid rollId" }
	end
	local pet = finalizeRoll(player, rollId)
	if not pet then
		return { ok = false, error = "No matching active roll" }
	end
	return { ok = true, pet = pet }
end

return RollService
```

Create `src/ServerScriptService/PlotService.luau`:
```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local PetsConfig = require(Config:WaitForChild("PetsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local MutationsConfig = require(Config:WaitForChild("MutationsConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))

local PlotService = {}
local playerData: any = nil
local plotOwners: { [number]: Player? } = {} -- [plotIndex] = Player
local playerPlots: { [number]: number } = {} -- [userId] = plotIndex

function PlotService.Init(dataService: any)
	playerData = dataService
end

local function refreshPlotVisuals(player: Player)
	local plotIdx = playerPlots[player.UserId]
	if not plotIdx then
		return
	end
	local plotsFolder = Workspace:FindFirstChild("Plots")
	if not plotsFolder then
		return
	end
	local plotModel = plotsFolder:FindFirstChild("Plot_" .. tostring(plotIdx))
	if not plotModel then
		return
	end
	local data = playerData.GetData(player)
	if not data then
		return
	end

	local ownerLabel = plotModel:FindFirstChild("OwnerSign", true)
	if ownerLabel and ownerLabel:IsA("TextLabel") then
		ownerLabel.Text = player.Name .. "'s Plot"
	end

	local cashLabel = plotModel:FindFirstChild("CashSign", true)
	if cashLabel and cashLabel:IsA("TextLabel") then
		cashLabel.Text = "$" .. NumberFormat.Format(data.PendingPlotCash or 0)
	end

	local maxSlots = FenceConfig.SlotsFor(data.FenceLevel or 0)
	local padsFolder = plotModel:FindFirstChild("Pads")
	if not padsFolder then
		return
	end

	for _, pad in ipairs(padsFolder:GetChildren()) do
		if pad:IsA("BasePart") then
			local idx = tonumber(string.match(pad.Name, "Pad_(%d+)")) or 0
			local unlocked = idx >= 1 and idx <= maxSlots
			pad.Transparency = if unlocked then 0 else 0.7
			local existing = pad:FindFirstChild("PetVisual")
			if existing then
				existing:Destroy()
			end
			local uid = data.PlacedPets[tostring(idx)]
			local pet = if uid then data.PetInventory[uid] else nil
			if unlocked and pet then
				local petCfg = PetsConfig.Get(pet.petId)
				local rarCfg = RarityConfig.Get(pet.rarity)
				local mutCfg = MutationsConfig.Get(pet.mutation)

				local model = Instance.new("Model")
				model.Name = "PetVisual"

				local body = Instance.new("Part")
				body.Name = "Body"
				body.Size = Vector3.new(3.2, 3.2, 3.2)
				body.Shape = Enum.PartType.Ball
				body.Anchored = true
				body.CanCollide = false
				body.Material = if pet.mutation ~= "None" then Enum.Material.Neon else Enum.Material.SmoothPlastic
				body.Color = if pet.mutation ~= "None" then mutCfg.Color elseif petCfg then petCfg.Color else rarCfg.Color
				body.CFrame = pad.CFrame + Vector3.new(0, 2.2, 0)
				body.Parent = model

				local bb = Instance.new("BillboardGui")
				bb.Size = UDim2.fromOffset(140, 48)
				bb.StudsOffset = Vector3.new(0, 3.2, 0)
				bb.AlwaysOnTop = false
				bb.Parent = body

				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.fromScale(1, 1)
				lbl.BackgroundTransparency = 1
				lbl.TextScaled = true
				lbl.Font = Enum.Font.GothamBold
				lbl.TextColor3 = rarCfg.Color
				lbl.TextStrokeTransparency = 0.2
				local prefix = if pet.mutation ~= "None" then ("[" .. pet.mutation .. "] ") else ""
				lbl.Text = ("%s%s\n$%s/s"):format(prefix, pet.name, NumberFormat.Format(pet.finalIncome))
				lbl.Parent = bb

				model.Parent = pad
			end
		end
	end
end

function PlotService.AssignPlot(player: Player): number?
	for i = 1, GameConfig.PlotCount do
		if plotOwners[i] == nil then
			plotOwners[i] = player
			playerPlots[player.UserId] = i
			refreshPlotVisuals(player)
			return i
		end
	end
	return nil
end

function PlotService.ReleasePlot(player: Player)
	local idx = playerPlots[player.UserId]
	if idx then
		plotOwners[idx] = nil
		playerPlots[player.UserId] = nil
		local plotsFolder = Workspace:FindFirstChild("Plots")
		local plotModel = if plotsFolder then plotsFolder:FindFirstChild("Plot_" .. tostring(idx)) else nil
		if plotModel then
			local ownerLabel = plotModel:FindFirstChild("OwnerSign", true)
			if ownerLabel and ownerLabel:IsA("TextLabel") then
				ownerLabel.Text = "Empty Plot"
			end
			local padsFolder = plotModel:FindFirstChild("Pads")
			if padsFolder then
				for _, pad in ipairs(padsFolder:GetChildren()) do
					local vis = pad:FindFirstChild("PetVisual")
					if vis then vis:Destroy() end
				end
			end
		end
	end
end

function PlotService.GetPlotIndex(player: Player): number?
	return playerPlots[player.UserId]
end

function PlotService.PlacePet(player: Player, petUid: any, padIndex: any)
	if typeof(petUid) ~= "string" or typeof(padIndex) ~= "number" or padIndex ~= padIndex or math.floor(padIndex) ~= padIndex then
		return { ok = false, error = "Invalid placement arguments" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local maxSlots = FenceConfig.SlotsFor(data.FenceLevel or 0)
	if padIndex < 1 or padIndex > maxSlots then
		return { ok = false, error = "Pad is locked" }
	end
	if not data.PetInventory[petUid] then
		return { ok = false, error = "Pet not found" }
	end
	-- Remove pet from any previous pad
	for k, existingUid in pairs(data.PlacedPets) do
		if existingUid == petUid then
			data.PlacedPets[k] = nil
		end
	end
	data.PlacedPets[tostring(padIndex)] = petUid
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true }
end

function PlotService.PickUpPet(player: Player, padIndex: any)
	if typeof(padIndex) ~= "number" or math.floor(padIndex) ~= padIndex then
		return { ok = false, error = "Invalid pad index" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	data.PlacedPets[tostring(padIndex)] = nil
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true }
end

function PlotService.SellPet(player: Player, petUid: any)
	if typeof(petUid) ~= "string" then
		return { ok = false, error = "Invalid petUid" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local pet = data.PetInventory[petUid]
	if not pet then
		return { ok = false, error = "Pet not found" }
	end
	for k, uid in pairs(data.PlacedPets) do
		if uid == petUid then
			data.PlacedPets[k] = nil
		end
	end
	local sellValue = math.max(5, math.floor(pet.finalIncome * 10))
	data.PetInventory[petUid] = nil
	data.Money += sellValue
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true, earned = sellValue }
end

function PlotService.EquipBest(player: Player)
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local list = {}
	for uid, pet in pairs(data.PetInventory) do
		table.insert(list, { uid = uid, income = pet.finalIncome or 0 })
	end
	table.sort(list, function(a, b)
		return a.income > b.income
	end)
	data.PlacedPets = {}
	local maxSlots = FenceConfig.SlotsFor(data.FenceLevel or 0)
	for i = 1, math.min(maxSlots, #list) do
		data.PlacedPets[tostring(i)] = list[i].uid
	end
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true }
end

function PlotService.ClaimIncome(player: Player)
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local pending = math.floor(data.PendingPlotCash or 0)
	if pending <= 0 then
		return { ok = true, claimed = 0 }
	end
	data.PendingPlotCash = 0
	data.Money += pending
	refreshPlotVisuals(player)
	playerData.SyncPlayer(player)
	return { ok = true, claimed = pending }
end

function PlotService.TickIncome(dt: number)
	for _, player in pairs(plotOwners) do
		if player then
			local data = playerData.GetData(player)
			if data then
				local perSec = 0
				for _, uid in pairs(data.PlacedPets) do
					local pet = data.PetInventory[uid]
					if pet then
						perSec += pet.finalIncome or 0
					end
				end
				if perSec > 0 then
					data.PendingPlotCash = (data.PendingPlotCash or 0) + perSec * dt
					refreshPlotVisuals(player)
				end
			end
		end
	end
end

function PlotService.RefreshPlayer(player: Player)
	refreshPlotVisuals(player)
end

return PlotService
```

Create `src/ServerScriptService/ServerMain.server.luau`:
```luau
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

local function bindRF(name: string, fn: (Player, ...any) -> any)
	local rf = Remotes:WaitForChild(name) :: RemoteFunction
	rf.OnServerInvoke = function(player: Player, ...: any)
		local ok, res = pcall(fn, player, ...)
		if not ok then
			warn(("[Remote %s error for %s]: %s"):format(name, player.Name, tostring(res)))
			return { ok = false, error = "Server error" }
		end
		return res
	end
end

bindRF("Train_Rep", function(player)
	return TrainingService.TrainRep(player)
end)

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
	RollService.ClearPlayer(player)
	TrainingService.ClearPlayer(player)
	PlotService.ReleasePlot(player)
	PlayerDataService.UnloadPlayer(player)
end)

game:BindToClose(function()
	for _, p in ipairs(Players:GetPlayers()) do
		PlayerDataService.SavePlayer(p)
	end
end)

-- Passive income tick + periodic sync & autosave
task.spawn(function()
	local elapsedAutoSave = 0
	while true do
		task.wait(GameConfig.PlotTickInterval)
		PlotService.TickIncome(GameConfig.PlotTickInterval)
		for _, p in ipairs(Players:GetPlayers()) do
			PlayerDataService.SyncPlayer(p)
		end
		elapsedAutoSave += GameConfig.PlotTickInterval
		if elapsedAutoSave >= GameConfig.AutoSaveInterval then
			elapsedAutoSave = 0
			for _, p in ipairs(Players:GetPlayers()) do
				PlayerDataService.SavePlayer(p)
			end
		end
	end
end)
```

- [ ] **Step 4: Run tests and verify pass**

Run: `~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_roll_and_plots.luau`
Expected: `ALL ROLL AND PLOT TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/RollService.luau src/ServerScriptService/PlotService.luau src/ServerScriptService/ServerMain.server.luau tests/test_roll_and_plots.luau
git commit -m "feat: add RollService, PlotService, and ServerMain"
```

---

### Task 6: Client Controllers & Programmatic UI (`HUD`, `Training`, `Roll`, `Plot`, `Shop`, `ClientMain`)

**Files:**
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/ClientState.luau`
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau`
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau`
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau`
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau`
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/ShopController.luau`
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau`

**Interfaces:**
- Consumes: `ReplicatedStorage.Config.*`, `ReplicatedStorage.Shared.*`, `ReplicatedStorage.Remotes.*`.
- Produces: Complete playable client loop (HUD + egg selector, summit training prompts + floating `+XP`, launch ramp oscillating meter + 3D tumbling egg down the mountain + camera follow + hatch popup, plot pet inventory & equip best/sell/claim, shop modal).

- [ ] **Step 1: Write `ClientState.luau` and all 5 controllers + `ClientMain.client.luau`**

Create `src/StarterPlayer/StarterPlayerScripts/Client/ClientState.luau`:
```luau
--!strict
local ClientState = {
	Data = {
		Money = 0,
		Level = 1,
		Xp = 0,
		OwnedBar = 1,
		FenceLevel = 0,
		EggInventory = {},
		PetInventory = {},
		PlacedPets = {},
		PendingPlotCash = 0,
	},
	SelectedEggId = "BasicEgg",
	Listeners = {} :: { (any) -> () },
}

function ClientState.Update(newData: any)
	ClientState.Data = newData
	local inv = newData.EggInventory or {}
	if (inv[ClientState.SelectedEggId] or 0) <= 0 then
		for eggId, count in pairs(inv) do
			if count > 0 then
				ClientState.SelectedEggId = eggId
				break
			end
		end
	end
	for _, fn in ipairs(ClientState.Listeners) do
		task.spawn(fn, ClientState.Data)
	end
end

function ClientState.OnChanged(fn: (any) -> ())
	table.insert(ClientState.Listeners, fn)
end

return ClientState
```

Create `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau`:
```luau
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local HUDController = {}

local function makeCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

function HUDController.Init(rootGui: ScreenGui, openShopFn: () -> (), openPetsFn: () -> ())
	local topBar = Instance.new("Frame")
	topBar.Name = "TopHUD"
	topBar.Size = UDim2.fromOffset(560, 74)
	topBar.Position = UDim2.new(0.5, -280, 0, 12)
	topBar.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
	topBar.BackgroundTransparency = 0.15
	topBar.Parent = rootGui
	makeCorner(topBar, 14)

	local moneyLbl = Instance.new("TextLabel")
	moneyLbl.Size = UDim2.fromScale(0.34, 0.55)
	moneyLbl.Position = UDim2.fromScale(0.02, 0.06)
	moneyLbl.BackgroundTransparency = 1
	moneyLbl.Font = Enum.Font.GothamBlack
	moneyLbl.TextColor3 = Color3.fromRGB(115, 255, 130)
	moneyLbl.TextScaled = true
	moneyLbl.Text = "$0"
	moneyLbl.Parent = topBar

	local powerLbl = Instance.new("TextLabel")
	powerLbl.Size = UDim2.fromScale(0.32, 0.55)
	powerLbl.Position = UDim2.fromScale(0.36, 0.06)
	powerLbl.BackgroundTransparency = 1
	powerLbl.Font = Enum.Font.GothamBold
	powerLbl.TextColor3 = Color3.fromRGB(255, 210, 85)
	powerLbl.TextScaled = true
	powerLbl.Text = "Lv.1 Power"
	powerLbl.Parent = topBar

	local zoneLbl = Instance.new("TextLabel")
	zoneLbl.Size = UDim2.fromScale(0.30, 0.55)
	zoneLbl.Position = UDim2.fromScale(0.68, 0.06)
	zoneLbl.BackgroundTransparency = 1
	zoneLbl.Font = Enum.Font.GothamBold
	zoneLbl.TextColor3 = Color3.fromRGB(140, 215, 255)
	zoneLbl.TextScaled = true
	zoneLbl.Text = "Reach: Forest"
	zoneLbl.Parent = topBar

	local xpBg = Instance.new("Frame")
	xpBg.Size = UDim2.fromScale(0.94, 0.24)
	xpBg.Position = UDim2.fromScale(0.03, 0.68)
	xpBg.BackgroundColor3 = Color3.fromRGB(40, 46, 60)
	xpBg.Parent = topBar
	makeCorner(xpBg, 6)

	local xpFill = Instance.new("Frame")
	xpFill.Size = UDim2.fromScale(0, 1)
	xpFill.BackgroundColor3 = Color3.fromRGB(70, 185, 255)
	xpFill.Parent = xpBg
	makeCorner(xpFill, 6)

	local xpText = Instance.new("TextLabel")
	xpText.Size = UDim2.fromScale(1, 1)
	xpText.BackgroundTransparency = 1
	xpText.Font = Enum.Font.GothamBold
	xpText.TextColor3 = Color3.new(1, 1, 1)
	xpText.TextScaled = true
	xpText.Text = "0 / 33 XP"
	xpText.Parent = xpBg

	-- Left action buttons (Shop / Pets / Egg Selector)
	local leftStack = Instance.new("Frame")
	leftStack.Size = UDim2.fromOffset(148, 176)
	leftStack.Position = UDim2.new(0, 14, 0.5, -88)
	leftStack.BackgroundTransparency = 1
	leftStack.Parent = rootGui

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.Parent = leftStack

	local function makeBtn(text: string, color: Color3, cb: () -> ()): TextButton
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.fromOffset(148, 48)
		btn.BackgroundColor3 = color
		btn.Font = Enum.Font.GothamBlack
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.TextScaled = true
		btn.Text = text
		btn.Parent = leftStack
		makeCorner(btn, 10)
		btn.MouseButton1Click:Connect(cb)
		return btn
	end

	makeBtn("SHOP", Color3.fromRGB(45, 165, 95), openShopFn)
	makeBtn("PETS", Color3.fromRGB(65, 125, 235), openPetsFn)
	local eggCycleBtn = makeBtn("EGG: Basic", Color3.fromRGB(220, 145, 45), function()
		local order = EggsConfig.List
		local idx = 1
		for i, e in ipairs(order) do
			if e.Id == ClientState.SelectedEggId then idx = i break end
		end
		for step = 1, #order do
			local candidate = order[((idx - 1 + step) % #order) + 1]
			if (ClientState.Data.EggInventory[candidate.Id] or 0) > 0 then
				ClientState.SelectedEggId = candidate.Id
				ClientState.Update(ClientState.Data)
				return
			end
		end
	end)

	-- Toast banner
	local toast = Instance.new("TextLabel")
	toast.Size = UDim2.fromOffset(420, 42)
	toast.Position = UDim2.new(0.5, -210, 0, 94)
	toast.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	toast.BackgroundTransparency = 0.2
	toast.Font = Enum.Font.GothamBold
	toast.TextScaled = true
	toast.Visible = false
	toast.Parent = rootGui
	makeCorner(toast, 10)

	local notifyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notify") :: RemoteEvent
	notifyRemote.OnClientEvent:Connect(function(msg: string, col: Color3?)
		toast.Text = msg
		toast.TextColor3 = col or Color3.new(1, 1, 1)
		toast.Visible = true
		task.delay(2.5, function()
			toast.Visible = false
		end)
	end)

	local function refresh(data: any)
		moneyLbl.Text = "$" .. NumberFormat.Format(data.Money or 0)
		local lvl = data.Level or 1
		local power = LevelConfig.ThrowPowerForLevel(lvl)
		powerLbl.Text = ("Lv.%d (%s)"):format(lvl, NumberFormat.Format(power))
		local egg = EggsConfig.Get(ClientState.SelectedEggId)
		local mult = if egg then egg.PowerMultiplier else 1
		local estDist = SlopeMath.ComputeTargetDistance(power, mult, 0.9, 0)
		local zone = SlopeMath.GetZoneAtDistance(estDist)
		zoneLbl.Text = zone.Emoji .. " " .. zone.Name
		zoneLbl.TextColor3 = zone.Color

		local needed = LevelConfig.XpForLevel(lvl)
		local xp = data.Xp or 0
		xpFill.Size = UDim2.fromScale(math.clamp(xp / math.max(1, needed), 0, 1), 1)
		xpText.Text = ("%s / %s XP"):format(NumberFormat.Format(xp), NumberFormat.Format(needed))

		local count = (data.EggInventory and data.EggInventory[ClientState.SelectedEggId]) or 0
		local eggName = if egg then egg.Name else ClientState.SelectedEggId
		eggCycleBtn.Text = ("%s (x%d)"):format(eggName, count)
	end

	ClientState.OnChanged(refresh)
	refresh(ClientState.Data)
end

return HUDController
```

Create `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau`:
```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TrainRep = Remotes:WaitForChild("Train_Rep") :: RemoteFunction
local Notify = Remotes:WaitForChild("Notify")

local TrainingController = {}

function TrainingController.Init(rootGui: ScreenGui)
	local stationsFolder = Workspace:WaitForChild("TrainingStations", 10)
	if not stationsFolder then
		return
	end

	local function doRep()
		local res = TrainRep:InvokeServer()
		if res and res.ok then
			local pop = Instance.new("TextLabel")
			pop.Size = UDim2.fromOffset(160, 36)
			pop.Position = UDim2.new(0.5, math.random(-60, 60) - 80, 0.65, 0)
			pop.BackgroundTransparency = 1
			pop.Font = Enum.Font.GothamBlack
			pop.TextScaled = true
			pop.TextColor3 = if res.leveledUp then Color3.fromRGB(255, 225, 70) else Color3.fromRGB(115, 235, 255)
			pop.Text = if res.leveledUp then ("LEVEL UP! Lv.%d"):format(res.newLevel) else ("+%d XP"):format(res.xpGained)
			pop.Parent = rootGui
			task.delay(0.8, function()
				pop:Destroy()
			end)
		end
	end

	for _, station in ipairs(stationsFolder:GetDescendants()) do
		if station:IsA("ProximityPrompt") then
			station.Triggered:Connect(doRep)
		end
	end
end

return TrainingController
```

Create `src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau`:
```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local NumberFormat = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local RollStart = Remotes:WaitForChild("Roll_Start") :: RemoteFunction
local RollFinish = Remotes:WaitForChild("Roll_Finish") :: RemoteFunction

local RollController = {}
local isRolling = false

local function spawnEggVisual(eggId: string): BasePart
	local eggCfg = EggsConfig.Get(eggId)
	local part = Instance.new("Part")
	part.Name = "RollingEgg"
	part.Size = Vector3.new(4.2, 5.2, 4.2)
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = if eggCfg then eggCfg.Color else Color3.fromRGB(245, 240, 225)
	part.Parent = Workspace

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.5, 0)
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.5, 0)
	a1.Parent = part

	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.55
	trail.Color = ColorSequence.new(if eggCfg then eggCfg.AccentColor else Color3.new(1, 1, 1))
	trail.Parent = part

	return part
end

function RollController.Init(rootGui: ScreenGui)
	-- Launch Meter Overlay
	local meterFrame = Instance.new("Frame")
	meterFrame.Size = UDim2.fromOffset(320, 74)
	meterFrame.Position = UDim2.new(0.5, -160, 0.78, 0)
	meterFrame.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	meterFrame.Visible = false
	meterFrame.Parent = rootGui
	local mc = Instance.new("UICorner")
	mc.CornerRadius = UDim.new(0, 12)
	mc.Parent = meterFrame

	local barBg = Instance.new("Frame")
	barBg.Size = UDim2.fromScale(0.9, 0.35)
	barBg.Position = UDim2.fromScale(0.05, 0.14)
	barBg.BackgroundColor3 = Color3.fromRGB(50, 56, 70)
	barBg.Parent = meterFrame

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0.5, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(90, 245, 120)
	barFill.Parent = barBg

	local rollBtn = Instance.new("TextButton")
	rollBtn.Size = UDim2.fromScale(0.9, 0.38)
	rollBtn.Position = UDim2.fromScale(0.05, 0.54)
	rollBtn.BackgroundColor3 = Color3.fromRGB(255, 155, 45)
	rollBtn.Font = Enum.Font.GothamBlack
	rollBtn.TextColor3 = Color3.new(1, 1, 1)
	rollBtn.TextScaled = true
	rollBtn.Text = "RELEASE EGG!"
	rollBtn.Parent = meterFrame

	-- Hatch Reveal Banner
	local hatchCard = Instance.new("Frame")
	hatchCard.Size = UDim2.fromOffset(360, 150)
	hatchCard.Position = UDim2.new(0.5, -180, 0.25, 0)
	hatchCard.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
	hatchCard.Visible = false
	hatchCard.Parent = rootGui
	local hc = Instance.new("UICorner")
	hc.CornerRadius = UDim.new(0, 16)
	hc.Parent = hatchCard

	local hatchTitle = Instance.new("TextLabel")
	hatchTitle.Size = UDim2.fromScale(0.92, 0.32)
	hatchTitle.Position = UDim2.fromScale(0.04, 0.08)
	hatchTitle.BackgroundTransparency = 1
	hatchTitle.Font = Enum.Font.GothamBlack
	hatchTitle.TextScaled = true
	hatchTitle.Parent = hatchCard

	local hatchBody = Instance.new("TextLabel")
	hatchBody.Size = UDim2.fromScale(0.92, 0.48)
	hatchBody.Position = UDim2.fromScale(0.04, 0.44)
	hatchBody.BackgroundTransparency = 1
	hatchBody.Font = Enum.Font.GothamBold
	hatchBody.TextColor3 = Color3.new(1, 1, 1)
	hatchBody.TextScaled = true
	hatchBody.Parent = hatchCard

	local meterVal = 0.5
	local meterActive = false
	RunService.RenderStepped:Connect(function()
		if meterActive then
			meterVal = 0.5 + 0.5 * math.sin(os.clock() * 4.2)
			barFill.Size = UDim2.fromScale(meterVal, 1)
		end
	end)

	local function executeRoll()
		if isRolling then return end
		meterActive = false
		meterFrame.Visible = false
		isRolling = true

		local res = RollStart:InvokeServer(ClientState.SelectedEggId, meterVal)
		if not res or not res.ok then
			isRolling = false
			return
		end

		local eggPart = spawnEggVisual(res.eggId)
		local cam = Workspace.CurrentCamera
		local prevCamType = if cam then cam.CameraType else Enum.CameraType.Custom
		if cam then
			cam.CameraType = Enum.CameraType.Scriptable
		end

		local traj = res.trajectory
		local duration = res.duration
		local startTime = os.clock()
		while true do
			local elapsed = os.clock() - startTime
			local alpha = math.clamp(elapsed / duration, 0, 1)
			local exactIdx = 1 + alpha * (#traj - 1)
			local i0 = math.floor(exactIdx)
			local i1 = math.min(#traj, i0 + 1)
			local frac = exactIdx - i0
			local p0 = traj[i0]
			local p1 = traj[i1]
			local pos = p0.pos:Lerp(p1.pos, frac)
			local rot = p0.rotX + (p1.rotX - p0.rotX) * frac
			eggPart.CFrame = CFrame.new(pos) * CFrame.Angles(-rot, 0, 0)
			if cam then
				local camPos = pos + Vector3.new(14, 10, 20)
				cam.CFrame = CFrame.lookAt(camPos, pos + Vector3.new(0, 0, -12))
			end
			if alpha >= 1 then
				break
			end
			RunService.RenderStepped:Wait()
		end

		RollFinish:InvokeServer(res.rollId)
		local rar = RarityConfig.Get(res.pet.rarity)
		hatchTitle.Text = ("%s (%s)"):format(res.pet.name, res.pet.rarity)
		hatchTitle.TextColor3 = rar.Color
		local mutText = if res.pet.mutation ~= "None" then ("[%s] "):format(res.pet.mutation) else ""
		hatchBody.Text = ("%sZone: %s\nIncome: $%s/s"):format(mutText, res.zoneName, NumberFormat.Format(res.pet.finalIncome))
		hatchCard.Visible = true
		task.wait(2.4)
		hatchCard.Visible = false
		eggPart:Destroy()
		if cam then
			cam.CameraType = prevCamType
		end
		isRolling = false
	end

	rollBtn.MouseButton1Click:Connect(executeRoll)

	local ramp = Workspace:WaitForChild("LaunchRamp", 10)
	if ramp then
		local prompt = ramp:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			prompt.Triggered:Connect(function()
				if isRolling then return end
				if (ClientState.Data.EggInventory[ClientState.SelectedEggId] or 0) <= 0 then
					return
				end
				meterActive = true
				meterFrame.Visible = true
			end)
		end
	end
end

return RollController
```

Create `src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau`:
```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local PlotEquipBest = Remotes:WaitForChild("Plot_EquipBest") :: RemoteFunction
local PlotSellPet = Remotes:WaitForChild("Plot_SellPet") :: RemoteFunction
local PlotClaimIncome = Remotes:WaitForChild("Plot_ClaimIncome") :: RemoteFunction
local PlotUpgradeFence = Remotes:WaitForChild("Plot_UpgradeFence") :: RemoteFunction

local PlotController = {}

function PlotController.Init(rootGui: ScreenGui): () -> ()
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(440, 360)
	panel.Position = UDim2.new(0.5, -220, 0.5, -180)
	panel.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
	panel.Visible = false
	panel.Parent = rootGui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 14)
	pc.Parent = panel

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(0.6, 0, 0, 36)
	title.Position = UDim2.fromOffset(12, 8)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextScaled = true
	title.Text = "MY PETS"
	title.Parent = panel

	local equipBestBtn = Instance.new("TextButton")
	equipBestBtn.Size = UDim2.fromOffset(110, 32)
	equipBestBtn.Position = UDim2.new(1, -162, 0, 10)
	equipBestBtn.BackgroundColor3 = Color3.fromRGB(55, 175, 95)
	equipBestBtn.Font = Enum.Font.GothamBold
	equipBestBtn.TextColor3 = Color3.new(1, 1, 1)
	equipBestBtn.TextScaled = true
	equipBestBtn.Text = "Equip Best"
	equipBestBtn.Parent = panel
	equipBestBtn.MouseButton1Click:Connect(function()
		PlotEquipBest:InvokeServer()
	end)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.fromOffset(36, 32)
	closeBtn.Position = UDim2.new(1, -44, 0, 10)
	closeBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "X"
	closeBtn.Parent = panel
	closeBtn.MouseButton1Click:Connect(function()
		panel.Visible = false
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -60)
	scroll.Position = UDim2.fromOffset(12, 50)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.Parent = scroll

	local function render()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then ch:Destroy() end
		end
		local list = {}
		for uid, pet in pairs(ClientState.Data.PetInventory or {}) do
			table.insert(list, { uid = uid, pet = pet })
		end
		table.sort(list, function(a, b)
			return (a.pet.finalIncome or 0) > (b.pet.finalIncome or 0)
		end)
		for _, item in ipairs(list) do
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 44)
			row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
			row.Parent = scroll

			local rar = RarityConfig.Get(item.pet.rarity)
			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.new(0.72, 0, 1, 0)
			lbl.Position = UDim2.fromOffset(8, 0)
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.TextColor3 = rar.Color
			lbl.TextScaled = true
			lbl.TextXAlignment = Enum.TextXAlignment.Left
			lbl.Text = ("%s [%s] - $%s/s"):format(item.pet.name, item.pet.rarity, NumberFormat.Format(item.pet.finalIncome))
			lbl.Parent = row

			local sellBtn = Instance.new("TextButton")
			sellBtn.Size = UDim2.new(0.24, 0, 0.78, 0)
			sellBtn.Position = UDim2.new(0.74, 0, 0.11, 0)
			sellBtn.BackgroundColor3 = Color3.fromRGB(215, 110, 45)
			sellBtn.Font = Enum.Font.GothamBold
			sellBtn.TextColor3 = Color3.new(1, 1, 1)
			sellBtn.TextScaled = true
			sellBtn.Text = "Sell"
			sellBtn.Parent = row
			sellBtn.MouseButton1Click:Connect(function()
				PlotSellPet:InvokeServer(item.uid)
			end)
		end
	end

	ClientState.OnChanged(render)

	-- Bind Claim & Fence prompts on all plots
	local plots = Workspace:WaitForChild("Plots", 10)
	if plots then
		for _, desc in ipairs(plots:GetDescendants()) do
			if desc:IsA("ProximityPrompt") then
				if desc.Name == "ClaimPrompt" then
					desc.Triggered:Connect(function() PlotClaimIncome:InvokeServer() end)
				elseif desc.Name == "FencePrompt" then
					desc.Triggered:Connect(function() PlotUpgradeFence:InvokeServer() end)
				end
			end
		end
	end

	return function()
		panel.Visible = not panel.Visible
		if panel.Visible then render() end
	end
end

return PlotController
```

Create `src/StarterPlayer/StarterPlayerScripts/Client/ShopController.luau`:
```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local StandsConfig = require(Config:WaitForChild("StandsConfig"))
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local ShopBuyEgg = Remotes:WaitForChild("Shop_BuyEgg") :: RemoteFunction
local ShopBuyStand = Remotes:WaitForChild("Shop_BuyStand") :: RemoteFunction
local PlotUpgradeFence = Remotes:WaitForChild("Plot_UpgradeFence") :: RemoteFunction

local ShopController = {}

function ShopController.Init(rootGui: ScreenGui): () -> ()
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(480, 390)
	panel.Position = UDim2.new(0.5, -240, 0.5, -195)
	panel.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
	panel.Visible = false
	panel.Parent = rootGui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 14)
	pc.Parent = panel

	local activeTab = "Eggs"

	local tabEggs = Instance.new("TextButton")
	tabEggs.Size = UDim2.fromOffset(120, 34)
	tabEggs.Position = UDim2.fromOffset(12, 10)
	tabEggs.BackgroundColor3 = Color3.fromRGB(65, 145, 235)
	tabEggs.Font = Enum.Font.GothamBlack
	tabEggs.TextColor3 = Color3.new(1, 1, 1)
	tabEggs.Text = "Eggs"
	tabEggs.Parent = panel

	local tabBars = Instance.new("TextButton")
	tabBars.Size = UDim2.fromOffset(140, 34)
	tabBars.Position = UDim2.fromOffset(140, 10)
	tabBars.BackgroundColor3 = Color3.fromRGB(50, 56, 72)
	tabBars.Font = Enum.Font.GothamBlack
	tabBars.TextColor3 = Color3.new(1, 1, 1)
	tabBars.Text = "Training Bars"
	tabBars.Parent = panel

	local tabPlot = Instance.new("TextButton")
	tabPlot.Size = UDim2.fromOffset(120, 34)
	tabPlot.Position = UDim2.fromOffset(288, 10)
	tabPlot.BackgroundColor3 = Color3.fromRGB(50, 56, 72)
	tabPlot.Font = Enum.Font.GothamBlack
	tabPlot.TextColor3 = Color3.new(1, 1, 1)
	tabPlot.Text = "Plot Slots"
	tabPlot.Parent = panel

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.fromOffset(36, 34)
	closeBtn.Position = UDim2.new(1, -46, 0, 10)
	closeBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "X"
	closeBtn.Parent = panel
	closeBtn.MouseButton1Click:Connect(function() panel.Visible = false end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -64)
	scroll.Position = UDim2.fromOffset(12, 54)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.Parent = scroll

	local function render()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then ch:Destroy() end
		end
		if activeTab == "Eggs" then
			for _, egg in ipairs(EggsConfig.List) do
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -8, 0, 50)
				row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
				row.Parent = scroll

				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.new(0.7, 0, 1, 0)
				lbl.Position = UDim2.fromOffset(8, 0)
				lbl.BackgroundTransparency = 1
				lbl.Font = Enum.Font.GothamBold
				lbl.TextColor3 = egg.Color
				lbl.TextScaled = true
				lbl.TextXAlignment = Enum.TextXAlignment.Left
				lbl.Text = ("%s (%.2fx Dist, +%d%% Luck)"):format(egg.Name, egg.PowerMultiplier, math.floor(egg.LuckBonus * 100))
				lbl.Parent = row

				local buyBtn = Instance.new("TextButton")
				buyBtn.Size = UDim2.new(0.26, 0, 0.78, 0)
				buyBtn.Position = UDim2.new(0.72, 0, 0.11, 0)
				buyBtn.BackgroundColor3 = Color3.fromRGB(55, 175, 95)
				buyBtn.Font = Enum.Font.GothamBlack
				buyBtn.TextColor3 = Color3.new(1, 1, 1)
				buyBtn.TextScaled = true
				buyBtn.Text = "$" .. NumberFormat.Format(egg.Price)
				buyBtn.Parent = row
				buyBtn.MouseButton1Click:Connect(function()
					local res = ShopBuyEgg:InvokeServer(egg.Id, 1)
					if res and res.ok then
						ClientState.SelectedEggId = egg.Id
					end
				end)
			end
		elseif activeTab == "Bars" then
			local owned = ClientState.Data.OwnedBar or 1
			for idx, stand in ipairs(StandsConfig.List) do
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -8, 0, 44)
				row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
				row.Parent = scroll

				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.new(0.7, 0, 1, 0)
				lbl.Position = UDim2.fromOffset(8, 0)
				lbl.BackgroundTransparency = 1
				lbl.Font = Enum.Font.GothamBold
				lbl.TextColor3 = Color3.new(1, 1, 1)
				lbl.TextScaled = true
				lbl.TextXAlignment = Enum.TextXAlignment.Left
				lbl.Text = ("%s (+%s XP/rep)"):format(stand.Name, NumberFormat.Format(stand.XpPerRep))
				lbl.Parent = row

				local buyBtn = Instance.new("TextButton")
				buyBtn.Size = UDim2.new(0.26, 0, 0.78, 0)
				buyBtn.Position = UDim2.new(0.72, 0, 0.11, 0)
				buyBtn.BackgroundColor3 = if owned >= idx then Color3.fromRGB(90, 96, 110) else Color3.fromRGB(55, 175, 95)
				buyBtn.Font = Enum.Font.GothamBlack
				buyBtn.TextColor3 = Color3.new(1, 1, 1)
				buyBtn.TextScaled = true
				buyBtn.Text = if owned >= idx then "OWNED" else ("$" .. NumberFormat.Format(stand.Price))
				buyBtn.Parent = row
				buyBtn.MouseButton1Click:Connect(function()
					ShopBuyStand:InvokeServer(idx)
				end)
			end
		else
			local curLvl = ClientState.Data.FenceLevel or 0
			local nextUpg = FenceConfig.Get(curLvl + 1)
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 70)
			row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
			row.Parent = scroll

			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.new(0.68, 0, 1, 0)
			lbl.Position = UDim2.fromOffset(8, 0)
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.TextColor3 = Color3.new(1, 1, 1)
			lbl.TextScaled = true
			lbl.Text = if nextUpg then ("Upgrade Plot to %d Pet Slots"):format(nextUpg.Slots) else "Plot Maxed!"
			lbl.Parent = row

			local buyBtn = Instance.new("TextButton")
			buyBtn.Size = UDim2.new(0.28, 0, 0.72, 0)
			buyBtn.Position = UDim2.new(0.7, 0, 0.14, 0)
			buyBtn.BackgroundColor3 = Color3.fromRGB(55, 175, 95)
			buyBtn.Font = Enum.Font.GothamBlack
			buyBtn.TextColor3 = Color3.new(1, 1, 1)
			buyBtn.TextScaled = true
			buyBtn.Text = if nextUpg then ("$" .. NumberFormat.Format(nextUpg.Price)) else "MAX"
			buyBtn.Parent = row
			buyBtn.MouseButton1Click:Connect(function()
				PlotUpgradeFence:InvokeServer()
			end)
		end
	end

	tabEggs.MouseButton1Click:Connect(function() activeTab = "Eggs"; render() end)
	tabBars.MouseButton1Click:Connect(function() activeTab = "Bars"; render() end)
	tabPlot.MouseButton1Click:Connect(function() activeTab = "Plot"; render() end)
	ClientState.OnChanged(function() if panel.Visible then render() end end)

	local shopModel = Workspace:WaitForChild("Shop", 10)
	if shopModel then
		local prompt = shopModel:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			prompt.Triggered:Connect(function()
				panel.Visible = true
				render()
			end)
		end
	end

	return function()
		panel.Visible = not panel.Visible
		if panel.Visible then render() end
	end
end

return ShopController
```

Create `src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau`:
```luau
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local rootGui = Instance.new("ScreenGui")
rootGui.Name = "RollAnEggHUD"
rootGui.ResetOnSpawn = false
rootGui.Parent = playerGui

local ClientState = require(script.Parent:WaitForChild("ClientState"))
local HUDController = require(script.Parent:WaitForChild("HUDController"))
local TrainingController = require(script.Parent:WaitForChild("TrainingController"))
local RollController = require(script.Parent:WaitForChild("RollController"))
local PlotController = require(script.Parent:WaitForChild("PlotController"))
local ShopController = require(script.Parent:WaitForChild("ShopController"))

local DataSync = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Data_Sync") :: RemoteEvent
DataSync.OnClientEvent:Connect(function(newData)
	ClientState.Update(newData)
end)

local toggleShop = ShopController.Init(rootGui)
local togglePets = PlotController.Init(rootGui)
HUDController.Init(rootGui, toggleShop, togglePets)
TrainingController.Init(rootGui)
RollController.Init(rootGui)
```

- [ ] **Step 2: Commit client controllers**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client
git commit -m "feat: add client controllers and programmatic UI"
```

---

### Task 7: Mountain World Builder (`build_place.py`) + Place Verification + Live Studio Test

**Files:**
- Create: `build_place.py`
- Create: `tests/verify_place.py`
- Output: `RollAnEggDownAMountain.rbxlx`

**Interfaces:**
- Consumes: All `.luau` files under `src/ReplicatedStorage/Config`, `src/ReplicatedStorage/Shared`, `src/ServerScriptService`, and `src/StarterPlayer/StarterPlayerScripts/Client`.
- Produces: `RollAnEggDownAMountain.rbxlx` containing:
  - `Workspace` (`StreamingEnabled = false`) with Summit Plaza (`Y=1450`), Launch Ramp at `(0, 1450, -65)` facing `-Z`, 5 Summit Plots (`Plot_1`..`Plot_5`) arranged at the rim facing `-Z`, `Shop` pavilion at `(-75, 1450, -35)` facing `-Z`, `TrainingStations` at `(75, 1450, -35)` facing `-Z`, and the 19-zone mountain slope descending to `(0, 50, -3200)` with glowing neon borders, zone arches, and tall vertical sky beacons for deep zones.
  - `Lighting` with clear high-altitude atmosphere (`FogEnd = 100000`).
  - `ReplicatedStorage` (`Config`, `Shared`, `Remotes`), `ServerScriptService`, `StarterPlayer/StarterPlayerScripts/Client`.

- [ ] **Step 1: Write failing verification test `tests/verify_place.py`**

```python
import xml.etree.ElementTree as ET
from pathlib import Path

PLACE_PATH = Path("RollAnEggDownAMountain.rbxlx")


def get_prop(item: ET.Element, name: str):
    props = item.find("Properties")
    if props is None:
        return None
    for p in props:
        if p.attrib.get("name") == name:
            return p
    return None


def find_child(parent: ET.Element, name: str):
    for child in parent:
        if child.tag == "Item":
            p = get_prop(child, "Name")
            if p is not None and p.text == name:
                return child
    return None


def main():
    assert PLACE_PATH.exists(), f"{PLACE_PATH} missing"
    root = ET.parse(PLACE_PATH).getroot()
    ws = find_child(root, "Workspace")
    assert ws is not None, "Workspace missing"
    se = get_prop(ws, "StreamingEnabled")
    assert se is not None and se.text == "false", "StreamingEnabled must be false"

    plots = find_child(ws, "Plots")
    assert plots is not None, "Plots folder missing"
    plot_items = [c for c in plots if c.tag == "Item"]
    assert len(plot_items) == 5, f"Expected 5 plots, got {len(plot_items)}"

    assert find_child(ws, "Shop") is not None, "Shop missing"
    assert find_child(ws, "TrainingStations") is not None, "TrainingStations missing"
    assert find_child(ws, "LaunchRamp") is not None, "LaunchRamp missing"
    zones = find_child(ws, "MountainZones")
    assert zones is not None and len([c for c in zones if c.tag == "Item"]) == 19, "Expected 19 MountainZones"

    rep = find_child(root, "ReplicatedStorage")
    assert find_child(rep, "Config") is not None
    assert find_child(rep, "Shared") is not None
    assert find_child(rep, "Remotes") is not None
    sss = find_child(root, "ServerScriptService")
    assert find_child(sss, "ServerMain") is not None
    print("PLACE VERIFICATION PASSED")


if __name__ == "__main__":
    main()
```

- [ ] **Step 2: Run verification test to confirm it fails before building**

Run: `python3 tests/verify_place.py`
Expected: FAIL (`AssertionError: RollAnEggDownAMountain.rbxlx missing`)

- [ ] **Step 3: Write `build_place.py` and generate `RollAnEggDownAMountain.rbxlx`**

Create `build_place.py`:
```python
from __future__ import annotations
import math
import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).parent
SRC = ROOT / "src"
OUT = ROOT / "RollAnEggDownAMountain.rbxlx"

_ref_counter = 0


def next_ref() -> str:
    global _ref_counter
    _ref_counter += 1
    return f"RBX{_ref_counter:08X}"


def make_item(cls: str, name: str) -> tuple[ET.Element, ET.Element]:
    item = ET.Element("Item", {"class": cls, "referent": next_ref()})
    props = ET.SubElement(item, "Properties")
    n = ET.SubElement(props, "string", {"name": "Name"})
    n.text = name
    return item, props


def add_bool(props: ET.Element, name: str, val: bool):
    el = ET.SubElement(props, "bool", {"name": name})
    el.text = "true" if val else "false"


def add_int(props: ET.Element, name: str, val: int):
    el = ET.SubElement(props, "int", {"name": name})
    el.text = str(val)


def add_float(props: ET.Element, name: str, val: float):
    el = ET.SubElement(props, "float", {"name": name})
    el.text = f"{val:.6g}"


def add_str(props: ET.Element, name: str, val: str):
    el = ET.SubElement(props, "string", {"name": name})
    el.text = val


def add_color3(props: ET.Element, name: str, r: int, g: int, b: int):
    el = ET.SubElement(props, "Color3", {"name": name})
    ET.SubElement(el, "R").text = f"{r / 255.0:.5f}"
    ET.SubElement(el, "G").text = f"{g / 255.0:.5f}"
    ET.SubElement(el, "B").text = f"{b / 255.0:.5f}"


def add_vec3(props: ET.Element, name: str, x: float, y: float, z: float):
    el = ET.SubElement(props, "Vector3", {"name": name})
    ET.SubElement(el, "X").text = f"{x:.4f}"
    ET.SubElement(el, "Y").text = f"{y:.4f}"
    ET.SubElement(el, "Z").text = f"{z:.4f}"


def add_udim2(props: ET.Element, name: str, xs: float, xo: int, ys: float, yo: int):
    el = ET.SubElement(props, "UDim2", {"name": name})
    ET.SubElement(el, "XS").text = str(xs)
    ET.SubElement(el, "XO").text = str(xo)
    ET.SubElement(el, "YS").text = str(ys)
    ET.SubElement(el, "YO").text = str(yo)


def add_cframe(props: ET.Element, name: str, x: float, y: float, z: float, pitch_rad: float = 0.0, yaw_rad: float = 0.0):
    el = ET.SubElement(props, "CoordinateFrame", {"name": name})
    ET.SubElement(el, "X").text = f"{x:.4f}"
    ET.SubElement(el, "Y").text = f"{y:.4f}"
    ET.SubElement(el, "Z").text = f"{z:.4f}"
    cy, sy = math.cos(yaw_rad), math.sin(yaw_rad)
    cp, sp = math.cos(pitch_rad), math.sin(pitch_rad)
    # R = Ry(yaw) * Rx(pitch)
    ET.SubElement(el, "R00").text = f"{cy:.6f}"
    ET.SubElement(el, "R01").text = f"{sy * sp:.6f}"
    ET.SubElement(el, "R02").text = f"{sy * cp:.6f}"
    ET.SubElement(el, "R10").text = "0"
    ET.SubElement(el, "R11").text = f"{cp:.6f}"
    ET.SubElement(el, "R12").text = f"{-sp:.6f}"
    ET.SubElement(el, "R20").text = f"{-sy:.6f}"
    ET.SubElement(el, "R21").text = f"{cy * sp:.6f}"
    ET.SubElement(el, "R22").text = f"{cy * cp:.6f}"


def make_part(
    name: str,
    size: tuple[float, float, float],
    pos: tuple[float, float, float],
    color: tuple[int, int, int],
    material: int = 256,  # SmoothPlastic=256, Neon=288, Slate=800, Grass=1280
    transparency: float = 0.0,
    can_collide: bool = True,
    pitch_rad: float = 0.0,
    yaw_rad: float = 0.0,
) -> ET.Element:
    part, props = make_item("Part", name)
    add_bool(props, "Anchored", True)
    add_bool(props, "CanCollide", can_collide)
    add_vec3(props, "size", *size)
    add_cframe(props, "CFrame", *pos, pitch_rad=pitch_rad, yaw_rad=yaw_rad)
    add_color3(props, "Color3uint8" if False else "Color", *color)
    ET.SubElement(props, "token", {"name": "Material"}).text = str(material)
    add_float(props, "Transparency", transparency)
    add_float(props, "TopSurface", 0)
    add_float(props, "BottomSurface", 0)
    return part


def make_billboard(text: str, color: tuple[int, int, int], offset_y: float = 6.0, w: int = 220, h: int = 70) -> ET.Element:
    bb, props = make_item("BillboardGui", "Label")
    add_udim2(props, "Size", 0, w, 0, h)
    add_vec3(props, "StudsOffset", 0, offset_y, 0)
    add_float(props, "MaxDistance", 4500.0)
    add_bool(props, "AlwaysOnTop", False)
    lbl, lprops = make_item("TextLabel", "Text")
    add_udim2(lprops, "Size", 1, 0, 1, 0)
    add_float(lprops, "BackgroundTransparency", 1.0)
    add_bool(lprops, "TextScaled", True)
    add_str(lprops, "Text", text)
    add_color3(lprops, "TextColor3", *color)
    add_float(lprops, "TextStrokeTransparency", 0.2)
    ET.SubElement(lprops, "token", {"name": "Font"}).text = "18"  # GothamBold
    bb.append(lbl)
    return bb


def make_prompt(name: str, action: str, obj: str, dist: float = 12.0) -> ET.Element:
    pp, props = make_item("ProximityPrompt", name)
    add_str(props, "ActionText", action)
    add_str(props, "ObjectText", obj)
    add_float(props, "MaxActivationDistance", dist)
    add_bool(props, "RequiresLineOfSight", False)
    return pp


def make_script(cls: str, name: str, path: Path) -> ET.Element:
    item, props = make_item(cls, name)
    src = path.read_text(encoding="utf-8")
    el = ET.SubElement(props, "ProtectedString", {"name": "Source"})
    el.text = src
    return item


def parse_areas_from_luau() -> list[dict]:
    src = (SRC / "ReplicatedStorage/Config/AreasConfig.luau").read_text(encoding="utf-8")
    pattern = re.compile(
        r'\{\s*Key\s*=\s*"(\w+)",\s*Name\s*=\s*"([^"]+)",\s*Emoji\s*=\s*"([^"]+)",\s*Segments\s*=\s*(\d+),\s*Color\s*=\s*Color3\.fromRGB\((\d+),\s*(\d+),\s*(\d+)\),\s*BeaconHeight\s*=\s*(\d+)'
    )
    areas = []
    for m in pattern.finditer(src):
        areas.append({
            "key": m.group(1),
            "name": m.group(2),
            "emoji": m.group(3),
            "segments": int(m.group(4)),
            "color": (int(m.group(5)), int(m.group(6)), int(m.group(7))),
            "beacon": int(m.group(8)),
        })
    assert len(areas) == 19, f"Parsed {len(areas)} areas instead of 19"
    weights = [math.sqrt(a["segments"]) + 1.5 for a in areas]
    wsum = sum(weights)
    cur_z, cur_y = -75.0, 1448.0
    total_dz, total_dy = 3125.0, 1398.0
    for a, w in zip(areas, weights):
        frac = w / wsum
        a["sz"], a["sy"] = cur_z, cur_y
        cur_z -= total_dz * frac
        cur_y -= total_dy * frac
        a["ez"], a["ey"] = cur_z, cur_y
    return areas


def build():
    root = ET.Element("roblox", {"version": "4"})

    # Workspace
    ws, ws_props = make_item("Workspace", "Workspace")
    add_bool(ws_props, "StreamingEnabled", False)
    root.append(ws)

    # Summit Plaza (Y = 1450, Z = -75..85)
    summit, _ = make_item("Model", "SummitPlaza")
    summit.append(make_part("SummitDeck", (240, 12, 160), (0, 1444, 5), (90, 115, 95), material=1280))
    # Mountain base under summit
    summit.append(make_part("MountainCore", (260, 1450, 260), (0, 725, 55), (85, 85, 95), material=800))
    # Low safety curb along drop-off (height 1.5 so view is completely open!)
    summit.append(make_part("CurbWest", (95, 1.5, 2), (-72, 1450.75, -74), (160, 165, 175)))
    summit.append(make_part("CurbEast", (95, 1.5, 2), (72, 1450.75, -74), (160, 165, 175)))
    ws.append(summit)

    spawn = make_part("SummitSpawn", (12, 1, 12), (0, 1450.5, -25), (120, 220, 255), transparency=0.4)
    ws.append(spawn)

    # Launch Ramp dead-center at rim facing -Z
    ramp, _ = make_item("Model", "LaunchRamp")
    pad = make_part("LaunchPad", (26, 2, 24), (0, 1450.5, -65), (255, 165, 45), material=288)
    pad.append(make_prompt("RollPrompt", "Roll Egg", "Launch Ramp", 16.0))
    pad.append(make_billboard("ROLL EGG HERE!", (255, 220, 90), 8.0))
    ramp.append(pad)
    ws.append(ramp)

    # Shop on west summit flank facing -Z
    shop, _ = make_item("Model", "Shop")
    shop_base = make_part("ShopCounter", (28, 5, 14), (-78, 1452.5, -45), (50, 155, 95))
    shop_base.append(make_prompt("ShopPrompt", "Open Shop", "Egg & Gear Shop", 16.0))
    shop_base.append(make_billboard("EGG & GEAR SHOP", (120, 255, 145), 9.0))
    shop.append(shop_base)
    ws.append(shop)

    # Training Stations on east summit flank facing -Z
    train, _ = make_item("Model", "TrainingStations")
    for idx, x in enumerate((62, 82, 102), start=1):
        st = make_part(f"Station_{idx}", (12, 4, 10), (x, 1452, -48), (65, 145, 240))
        st.append(make_prompt("TrainPrompt", "Train Push Power", f"Training Bench #{idx}", 14.0))
        if idx == 2:
            st.append(make_billboard("TRAIN POWER", (120, 215, 255), 8.0))
        train.append(st)
    ws.append(train)

    # 5 Summit Plots arranged along the rim facing -Z
    plots, _ = make_item("Folder", "Plots")
    plot_positions = [(-95, 1450, 18), (-48, 1450, 24), (0, 1450, 36), (48, 1450, 24), (95, 1450, 18)]
    for p_idx, (px, py, pz) in enumerate(plot_positions, start=1):
        pm, _ = make_item("Model", f"Plot_{p_idx}")
        pm.append(make_part("Floor", (38, 1, 44), (px, py + 0.5, pz), (105, 115, 130)))
        sp = make_part("SpawnPoint", (6, 0.5, 6), (px, py + 1.0, pz - 16), (120, 255, 160), transparency=0.6, can_collide=False)
        pm.append(sp)

        # Claim cash pad facing the drop-off
        claim = make_part("ClaimPad", (8, 1.2, 8), (px - 12, py + 1.1, pz - 16), (80, 225, 110), material=288)
        claim.append(make_prompt("ClaimPrompt", "Claim Cash", "Plot Income", 12.0))
        bb_cash = make_billboard("$0", (130, 255, 150), 5.0, 160, 50)
        bb_cash.find("Item").find("Properties").find("string").text = "CashSign"
        claim.append(bb_cash)
        pm.append(claim)

        # Fence upgrade pad
        fence = make_part("FencePad", (8, 1.2, 8), (px + 12, py + 1.1, pz - 16), (255, 195, 60))
        fence.append(make_prompt("FencePrompt", "Upgrade Slots", "Plot Upgrade", 12.0))
        bb_owner = make_billboard("Empty Plot", (255, 255, 255), 5.0, 180, 50)
        bb_owner.find("Item").find("Properties").find("string").text = "OwnerSign"
        fence.append(bb_owner)
        pm.append(fence)

        # 16 Pet Pads (8 unlocked initially)
        pads, _ = make_item("Folder", "Pads")
        for pad_i in range(16):
            row = pad_i // 4
            col = pad_i % 4
            pad = make_part(
                f"Pad_{pad_i + 1}",
                (6, 0.8, 6),
                (px - 11.25 + col * 7.5, py + 1.1, pz - 6 + row * 7.5),
                (170, 180, 200),
                transparency=0.0 if pad_i < 8 else 0.7,
            )
            pads.append(pad)
        pm.append(pads)
        plots.append(pm)
    ws.append(plots)

    # 19-Zone Mountain Slope
    zones_folder, _ = make_item("Folder", "MountainZones")
    areas = parse_areas_from_luau()
    for a in areas:
        zm, _ = make_item("Model", a["key"])
        dz = a["sz"] - a["ez"]
        dy = a["sy"] - a["ey"]
        length = math.hypot(dz, dy)
        pitch = -math.atan2(dy, dz)
        cz = 0.5 * (a["sz"] + a["ez"])
        cy = 0.5 * (a["sy"] + a["ey"])

        # Main sloped floor
        zm.append(make_part("SlopeFloor", (190, 8, length + 2), (0, cy - 4, cz), a["color"], pitch_rad=pitch))
        # Canyon side cliffs & glowing neon guide rails
        zm.append(make_part("CliffWest", (30, 80, length + 2), (-110, cy + 24, cz), (70, 72, 82), material=800, pitch_rad=pitch))
        zm.append(make_part("CliffEast", (30, 80, length + 2), (110, cy + 24, cz), (70, 72, 82), material=800, pitch_rad=pitch))
        rail_mat = 288 if a["beacon"] > 0 else 256
        zm.append(make_part("RailWest", (4, 6, length + 2), (-93, cy + 3, cz), a["color"], material=rail_mat, pitch_rad=pitch))
        zm.append(make_part("RailEast", (4, 6, length + 2), (93, cy + 3, cz), a["color"], material=rail_mat, pitch_rad=pitch))

        # Zone entry arch & vertical light beacons for Mythic/Divine+ visibility from summit
        arch = make_part("ZoneBanner", (180, 4, 4), (0, a["sy"] + 34, a["sz"]), a["color"], material=288, can_collide=False)
        arch.append(make_billboard(f"{a['emoji']} {a['name']}", a["color"], 14.0, 280, 80))
        zm.append(arch)
        if a["beacon"] > 0:
            bh = a["beacon"]
            zm.append(make_part("BeaconWest", (10, bh, 10), (-92, a["sy"] + bh * 0.5, a["sz"]), a["color"], material=288, transparency=0.35, can_collide=False))
            zm.append(make_part("BeaconEast", (10, bh, 10), (92, a["sy"] + bh * 0.5, a["sz"]), a["color"], material=288, transparency=0.35, can_collide=False))
        zones_folder.append(zm)
    ws.append(zones_folder)

    # Lighting
    lighting, l_props = make_item("Lighting", "Lighting")
    add_float(l_props, "FogEnd", 100000.0)
    add_float(l_props, "Brightness", 2.2)
    atmo, a_props = make_item("Atmosphere", "Atmosphere")
    add_float(a_props, "Density", 0.08)
    lighting.append(atmo)
    root.append(lighting)

    # ReplicatedStorage
    rep, _ = make_item("ReplicatedStorage", "ReplicatedStorage")
    cfg_folder, _ = make_item("Folder", "Config")
    for p in sorted((SRC / "ReplicatedStorage/Config").glob("*.luau")):
        cfg_folder.append(make_script("ModuleScript", p.stem, p))
    rep.append(cfg_folder)

    sh_folder, _ = make_item("Folder", "Shared")
    for p in sorted((SRC / "ReplicatedStorage/Shared").glob("*.luau")):
        sh_folder.append(make_script("ModuleScript", p.stem, p))
    rep.append(sh_folder)

    rem_folder, _ = make_item("Folder", "Remotes")
    for ev in ("Data_Sync", "Notify"):
        el, _ = make_item("RemoteEvent", ev)
        rem_folder.append(el)
    for fn in (
        "Train_Rep", "Roll_Start", "Roll_Finish",
        "Shop_BuyEgg", "Shop_BuyStand",
        "Plot_PlacePet", "Plot_PickUpPet", "Plot_SellPet",
        "Plot_EquipBest", "Plot_UpgradeFence", "Plot_ClaimIncome",
    ):
        el, _ = make_item("RemoteFunction", fn)
        rem_folder.append(el)
    rep.append(rem_folder)
    root.append(rep)

    # ServerScriptService
    sss, _ = make_item("ServerScriptService", "ServerScriptService")
    for p in sorted((SRC / "ServerScriptService").glob("*.luau")):
        if p.name.endswith(".server.luau"):
            sss.append(make_script("Script", p.name[:-12], p))
        else:
            sss.append(make_script("ModuleScript", p.stem, p))
    root.append(sss)

    # StarterPlayer -> StarterPlayerScripts -> Client
    sp, _ = make_item("StarterPlayer", "StarterPlayer")
    sps, _ = make_item("StarterPlayerScripts", "StarterPlayerScripts")
    client_folder, _ = make_item("Folder", "Client")
    for p in sorted((SRC / "StarterPlayer/StarterPlayerScripts/Client").glob("*.luau")):
        if p.name.endswith(".client.luau"):
            client_folder.append(make_script("LocalScript", p.name[:-12], p))
        else:
            client_folder.append(make_script("ModuleScript", p.stem, p))
    sps.append(client_folder)
    sp.append(sps)
    root.append(sp)

    tree = ET.ElementTree(root)
    ET.indent(tree, space="  ")
    tree.write(OUT, encoding="utf-8", xml_declaration=False)
    print(f"Built {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    build()
```

- [ ] **Step 4: Build `.rbxlx` and run all verification checks**

Run:
```bash
python3 build_place.py && python3 tests/verify_place.py
~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_configs.luau
~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_shared.luau
~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_server_core.luau
~/.rokit/tool-storage/lune-org/lune/0.11.1/lune run tests/test_roll_and_plots.luau
```
Expected: `PLACE VERIFICATION PASSED` and all 4 Luau test suites pass.

- [ ] **Step 5: Open `RollAnEggDownAMountain.rbxlx` in Roblox Studio and run Play mode**

Run: `open RollAnEggDownAMountain.rbxlx`
Verify in Roblox Studio via MCP (`list_roblox_studios` -> `start_stop_play` -> `get_console_output` -> `screen_capture`):
- Zero Lua script errors in `get_console_output`
- Summit Plaza renders overlooking the drop-off with glowing Mythic/Divine beacons visible far down the slope
- Train a rep, buy an egg, roll it down the mountain, hatch a pet, and equip/claim on the summit plot.

- [ ] **Step 6: Commit**

```bash
git add build_place.py tests/verify_place.py RollAnEggDownAMountain.rbxlx
git commit -m "feat: build RollAnEggDownAMountain.rbxlx and verify in Roblox Studio"
```

---

## Self-Review
1. **Spec coverage:**
   - Summit Plaza with 5 plots, Shop, Training Stations, Launch Ramp facing `-Z` drop-off -> Task 7 (`build_place.py`).
   - All 19 zones from `AreasConfig` (`Forest` -> `EclipseKingdom`) with vista scaling and glowing beacons -> Task 2 (`AreasConfig.luau`), Task 3 (`SlopeMath.luau`), Task 7 (`build_place.py`).
   - `StreamingEnabled = false`, `FogEnd = 100000`, `Atmosphere.Density = 0.08` -> Task 7 (`build_place.py`).
   - All 9 Config modules, 4 Shared modules, 5 Server services + `ServerMain`, 6 Client modules + `ClientMain` -> Tasks 2–6.
   - Lune unit tests + XML verification + Studio Play verification -> Tasks 1–7.
2. **Placeholder scan:** Zero `TBD`/`TODO` or omitted code blocks; every task contains full working code.
3. **Type consistency:** All Remote names (`Data_Sync`, `Notify`, `Train_Rep`, `Roll_Start`, `Roll_Finish`, `Shop_BuyEgg`, `Shop_BuyStand`, `Plot_PlacePet`, `Plot_PickUpPet`, `Plot_SellPet`, `Plot_EquipBest`, `Plot_UpgradeFence`, `Plot_ClaimIncome`) match identically across `build_place.py`, `ServerMain.server.luau`, and all client controllers.
