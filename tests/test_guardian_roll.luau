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
	"GameConfig", "RarityConfig", "AreasConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "GuardiansConfig", "MonetizationConfig", "TrailsConfig", "AurasConfig"
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"SlopeMath", "RollMeterMath", "PetRoll", "Boosts", "GuardianClashMath"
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

local env = {
	game = {
		GetService = function(_, name: string)
			if name == "ReplicatedStorage" then return repStorage end
			if name == "HttpService" then
				local n = 0
				return { GenerateGUID = function() n += 1; return "guid-" .. n end }
			end
			return {}
		end,
	},
	require = customRequire,
}

local GuardianService = Runner.loadLuau("src/ServerScriptService/GuardianService.luau", env)
local RollService = Runner.loadLuau("src/ServerScriptService/RollService.luau", env)

local AreasConfig = customRequire(configFolder.AreasConfig)
local GuardiansConfig = customRequire(configFolder.GuardiansConfig)

local profile: any = {
	Level = 40,
	ThrowPower = 200, -- plenty to pass Forest gate
	Money = 0,
	PetInventory = {},
	DiscoveredPets = {},
	BeatenGuardians = {},
	SeenGuardians = {},
	EquippedSurfBuddies = {},
	RecentPets = {},
	Settings = { AutoSell = {} },
	ActiveBoosts = {},
}
local mockPlayerData = {
	GetData = function() return profile end,
	SyncPlayer = function() end,
}
local player: any = { UserId = 42, Name = "Surfer", GetAttribute = function() return nil end }

GuardianService.Init(mockPlayerData)
RollService.Init(mockPlayerData, GuardianService)

-- 1. First roll into Forest gate triggers clash with firstEncounter = true
local forestReq = GuardiansConfig.ByAreaKey.Forest.RequiredPower
local startRes = RollService.StartRoll(player, 1, forestReq * 0.95) -- underpowered (95% of req; reaches gate >= 173 studs even with -2% variance) -> needs strong timing!
assert(startRes.ok == true, "StartRoll should succeed")
assert(startRes.clash ~= nil, "Expected clash at Forest gate")
assert(startRes.clash.areaKey == "Forest", "Expected Forest clash")
assert(startRes.clash.firstEncounter == true, "Expected firstEncounter = true")

-- 2. Losing the clash (sloppy turns) hatches a Forest pet and does not mark Forest beaten
local loseTurns = {
	{ bar = 0.2, bonus = "none" },
	{ bar = 0.2, bonus = "none" },
	{ bar = 0.2, bonus = "none" },
}
local loseRes = RollService.ResolveClash(player, startRes.rollId, loseTurns)
assert(loseRes.ok == true and loseRes.won == false, "Sloppy turns at 95% power should lose")
assert(profile.BeatenGuardians.Forest ~= true, "Forest should still be unbeaten")
assert(loseRes.pet ~= nil and loseRes.pet.area == "Forest", "Should hatch a Forest pet on loss")

-- 3. Malformed payload is rejected safely
local startResBad = RollService.StartRoll(player, 1, forestReq * 1.2)
assert(startResBad.ok == true and startResBad.clash ~= nil, "Expected clash on rematch")
assert(startResBad.clash.firstEncounter == false, "Expected firstEncounter = false on rematch")
local badRes = RollService.ResolveClash(player, startResBad.rollId, 25)
assert(badRes.ok == true and badRes.won == false, "Non-table legacy payload should be rejected with won=false")

-- 4. Clutching with green bar + perfect bonus rings bridges power gap and wins!
local startRes2 = RollService.StartRoll(player, 1, forestReq * 0.95)
assert(startRes2.ok == true and startRes2.clash ~= nil, "Expected clash on rematch")
local winTurns = {
	{ bar = 0.95, bonus = "perfect" },
	{ bar = 0.92, bonus = "perfect" },
	{ bar = 0.94, bonus = "perfect" },
}
local winRes = RollService.ResolveClash(player, startRes2.rollId, winTurns)
assert(winRes.ok == true and winRes.won == true, "Perfect turns at 95% power should bridge gap and win")
assert(profile.BeatenGuardians.Forest == true, "Forest should now be marked beaten")
assert(winRes.newlyDefeated == true, "First Forest win should return newlyDefeated = true")
assert(winRes.autoEquipped == true, "First Forest win with empty slots should return autoEquipped = true")
assert(typeof(winRes.guardianBuff) == "table" and winRes.guardianBuff.LuckBonus >= 1, "Win should return guardianBuff")
assert(#profile.EquippedSurfBuddies == 1 and profile.EquippedSurfBuddies[1] == "Forest", "Forest buddy should be auto-equipped")

print("ALL GUARDIAN ROLL TESTS PASSED")
